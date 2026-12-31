# Investigate.ps1 and the handoff of an investigation to Impl, in four parts that run in this order:
#   A. Common\ImplStep.ps1 and Common\ImplHook.ps1 in an ordinary work without an investigation: the checkpoints, the
#      remarks of Codex through the hook, the reply of Claude, two clean passes of two reviewers, and no guard. Also
#      the hook in each state of the last pass, ordinary and important: the fixes wait while the pass runs.
#   B. Investigate -Task: a new investigation of one of three coding workflows, a continuation in new sessions, a resume
#      of the sessions, a new round after the publish, the same round with -Continue, the stop of -Continue with
#      -NewRound, the question about a new round for a new task also with -Continue, the stop of -Continue while another
#      tab holds the lock of the task, forks of the sessions after a work of Impl took them, and new sessions with
#      -Continue -Fresh. The run that takes the task holds that lock. Without -Continue, a run goes on while another tab
#      holds that lock. The clean-up of the start files removes only a lock file older than 30 days.
#   C. The functions of Common\Investigations.ps1 for Impl, with the investigation of part B, and the guard of ImplHook in
#      a work after an investigation. Find-WorkCandidates with two works in one worktree: the branch has the work of
#      the workflow and of the kind. This part loads Common\common.ps1 of the copy and the barrier into the test.
#   D. Impl -Task for the workflow of the investigation: a new work in a worktree of a scratch clone continues the
#      sessions of the investigation and holds the lock of the task, a second run continues the work also while another
#      tab holds the lock of the task, -Continue continues it without the question, and stops while another tab holds
#      the lock of the task, -Continue -Fresh in new sessions, a new task with -Continue goes into the round that is not
#      finished, -Continue -NewRound starts round 2, a new work with -Continue -Fresh takes the branch of the workflow
#      without the question and gets new sessions instead of those of the investigation, and its statement names the
#      investigation, and Impl does not use a work of another kind: a notice, and it is not the default of the list.
#      When the dispatcher chooses it, the rules of Impl give the default. With the design work and one implementation
#      of the workflow, -Continue continues the implementation. When the dispatcher proposes a repository without a
#      clone, Enter clones it (a stub clones the scratch origin), and create makes the branch in a worktree of the
#      clone.
# A full scratch copy of the scripts. The hook ImplHook.ps1 of the copy reports an error with exit code 3 instead of exit
# code 0, so that a check of an empty answer cannot pass after an error. The context of the job (context.json, the
# description, and the chunks of a design work) is a scratch fixture. The wrapper scripts load the barrier
# (TestBarrier.ps1) and replace the read of the task in ediProd, TakeTask, GetContext, the Codex sessions, Windows
# Terminal and the division of the tab (they record its arguments), and for Impl the clones of the user, the
# specifications, the GitHub login, and the pull request of the branch. The answers to the questions come on standard
# input, and each run checks the yes-or-no questions that it asked. The paths of the main copy and the worktrees in part
# C are texts in the root that do not exist. The test reads PATH: Investigate and Impl look for claude and codex there,
# and the end of PATH has a scratch folder with stopped claude.ps1 and codex.ps1 for a computer without them. Investigate
# and Impl also read the list of processes (the sessions that other panes run).
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'Investigate'
$folders = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
# The specifications of a work: none. The real ImplSpec.ps1 reads pull requests of GitHub.
Set-Content -LiteralPath (Join-Path $copy 'Common\ImplSpec.ps1') -Value 'param([string]$Folder)' -Encoding utf8
$case = ''

$implStep = Join-Path $copy 'Common\ImplStep.ps1'
$implHook = Join-Path $copy 'Common\ImplHook.ps1'
Set-TestHookErrors $implHook

# Gives an event to the hook of a work, as Claude does. Returns Code, Out (the answer of the hook, or an empty text), and
# Err.
function Invoke-ImplHook {
	param([hashtable]$Event, [string]$Folder)
	$r = Invoke-TestScript $implHook @('-Folder', $Folder) -InputLines @(ConvertTo-Json $Event -Compress -Depth 4)
	[pscustomobject]@{ Code = $r.Code; Out = $r.Text; Err = $r.Errors }
}
# The yes-or-no questions of a run with their answers, the lines "<question> [y/N] <answer>". Expected has the start of
# each question with its answer, as "<start> => <answer>", in the order of the questions; an empty answer takes the
# default. A question that comes in another place or a new question fails the check, instead of getting an answer that
# was meant for another question.
function Assert-Questions {
	param([string]$What, [string]$Text, [string[]]$Expected)
	$asked = @($Text -split "`n" | Where-Object { $_ -match '\[(?:Y/n|y/N)\]' })
	$ok = $asked.Count -eq @($Expected).Count
	for ($i = 0; $ok -and $i -lt $asked.Count; $i++) {
		$start, $answer = $Expected[$i] -split ' => ', 2
		$ok = $asked[$i].StartsWith($start, [StringComparison]::Ordinal) -and $asked[$i] -match "\[(?:Y/n|y/N)\] ?$([regex]::Escape($answer))$"
	}
	Assert-Test $What $ok "asked:`n$($asked -join "`n")`nexpected:`n$($Expected -join "`n")"
}

# ---- A. ImplStep and ImplHook without an investigation ----
$case = 'A. ImplStep'
$implRepo = New-TestRepository (Join-Path $root 'implstep\repo') -Text 'a'
$implWork = Join-Path $root 'implstep\work'
$null = New-Item -ItemType Directory -Force $implWork
$head = (Invoke-TestGit -C $implRepo rev-parse HEAD).Trim()
$implState = [ordered]@{
	schemaVersion = 2; kind = 'impl'; name = 'Test'; title = 'Test'; job = $null; worktree = $implRepo; branch = 'main'; repository = 'x/y'
	base = [ordered]@{ ref = 'HEAD'; commit = $head }; moreRepositories = @(); planning = 'none'; phase = 'implement'; round = 1; rounds = @(); workflows = @(); tasks = @()
	sessions = [ordered]@{ Claude = 'c'; Codex = 'x' }; plan = [ordered]@{ submitted = [ordered]@{}; revisions = @(); answers = @() }
	checkpoints = @(); reviewed = 0; published = @(); delivered = @(); passes = @(); cleanInRow = 0
}
[IO.File]::WriteAllText((Join-Path $implWork 'impl.json'), (ConvertTo-Json $implState -Depth 6))
Set-Content -LiteralPath (Join-Path $implWork 'Task.md') -Value 'Change a.txt.'

# Runs a step of the work. Returns Code, Text, and Errors.
function Invoke-ImplStep {
	param([string]$Name, [string]$Agent, [string[]]$More)
	Invoke-TestScript $implStep (@($Name, '-Folder', $implWork) + @(if ($Agent) { '-Agent', $Agent }) + @($More | Where-Object { $_ }))
}
function Get-ImplPhase { ([IO.File]::ReadAllText((Join-Path $implWork 'impl.json')) | ConvertFrom-Json).phase }
function Write-ImplFile { param([string]$Name, [string]$Text) $path = Join-Path $implWork $Name; $null = New-Item -ItemType Directory -Force (Split-Path $path); [IO.File]::WriteAllText($path, $Text) }

$r = Invoke-TestScript $implHook @('-Folder', $implWork) -InputLines @('not json')
Assert-Test "$case`: the hook of the copy reports an error" ($r.Code -eq 3 -and $r.Errors -match 'HOOK ERROR') "exit $($r.Code) :: $($r.Text)"
$r = Invoke-ImplStep begin
Assert-Test "$case`: begin saves checkpoint 0" ($r.Code -eq 0 -and $r.Text -match 'Checkpoint 0') $r.Text
Set-Content -LiteralPath (Join-Path $implRepo 'a.txt') -Value 'b'
$r = Invoke-ImplStep checkpoint Claude @('-Note', 'changed a')
Assert-Test "$case`: checkpoint 1" ($r.Code -eq 0 -and $r.Text -match 'Точка 1 сохранена') $r.Text
$r = Invoke-ImplStep wait Codex @('-Seconds', '1')
Assert-Test "$case`: wait gives Codex the checkpoint, with its diff" ($r.Text -match 'поставил точку 1' -and $r.Text -match 'git -C') $r.Text
Write-ImplFile 'Remarks_Codex.md' "## R1 [важно] a.txt:1 — wrong value`nUse c."
$r = Invoke-ImplStep reviewed Codex @('-Checkpoint', '1')
Assert-Test "$case`: reviewed publishes R1" ($r.Text -match 'Новых замечаний: 1') $r.Text
$h = Invoke-ImplHook @{ hook_event_name = 'PostToolUse'; tool_name = 'Read' } $implWork
Assert-Hook "$case`: the hook gives R1 to Claude" $h ($h.Out -match 'additionalContext' -and $h.Out -match 'wrong value')
$h = Invoke-ImplHook @{ hook_event_name = 'PostToolUse'; tool_name = 'Read' } $implWork
Assert-Hook "$case`: the hook gives a remark once" $h (-not $h.Out)
$h = Invoke-ImplHook @{ hook_event_name = 'Stop'; stop_hook_active = $false } $implWork
Assert-Hook "$case`: a stop without a reply is blocked" $h ($h.Out -match '"decision":"block"' -and $h.Out -match 'R1')
$h = Invoke-ImplHook @{ hook_event_name = 'UserPromptSubmit'; prompt = 'hello there' } $implWork
Assert-Hook "$case`: a message of the user goes into UserPrompts.md" $h ((Get-Content -Raw -LiteralPath (Join-Path $implWork 'UserPrompts.md')) -match 'hello there')
$h = Invoke-ImplHook @{ hook_event_name = 'PreToolUse'; tool_name = 'Write'; tool_input = @{ file_path = (Join-Path $implRepo 'a.txt') } } $implWork
Assert-Hook "$case`: no guard without an investigation" $h (-not $h.Out)
$r = Invoke-ImplStep pass Claude
Assert-Test "$case`: a pass is refused without a reply to R1" ($r.Code -eq 1 -and $r.Text -match 'R1') $r.Text
Write-ImplFile 'Replies_Claude.md' '## R1: принято — now c'
Set-Content -LiteralPath (Join-Path $implRepo 'a.txt') -Value 'c'
# The blocked stop wrote the heads already: only this stop writes them now.
Remove-Item -LiteralPath (Join-Path $implWork '.head-Claude') -ErrorAction SilentlyContinue
$h = Invoke-ImplHook @{ hook_event_name = 'Stop'; stop_hook_active = $false } $implWork
Assert-Hook "$case`: a stop with the reply passes and writes the heads" $h (-not $h.Out -and (Test-Path -LiteralPath (Join-Path $implWork '.head-Claude')))
$r = Invoke-ImplStep checkpoint Claude @('-Note', 'fixed R1')
Assert-Test "$case`: checkpoint 2" ($r.Text -match 'Точка 2') $r.Text
foreach ($k in 1, 2) {
	$r = Invoke-ImplStep pass Claude
	Assert-Test "$case`: pass $k starts" ($r.Code -eq 0 -and (Get-ImplPhase) -eq 'review' -and (Test-Path -LiteralPath (Join-Path $implWork "Review\Pass$($k)_Prompt.md"))) $r.Text
	$prompt = Get-Content -Raw -LiteralPath (Join-Path $implWork "Review\Pass$($k)_Prompt.md")
	Assert-Test "$case`: the task of pass $k has no placeholder and names the worktree" (-not (Test-TestPlaceholders $prompt) -and $prompt.Contains($implRepo)) $prompt
	Write-ImplFile "Review\Pass$($k)_Codex.md" "Находок нет.`n`n## Проверено`n- a.txt"
	Write-ImplFile "Review\Pass$($k)_Claude.md" "Находок нет.`n`n## Проверено`n- a.txt"
	$r = Invoke-ImplStep result Codex
	Assert-Test "$case`: the result of Codex for pass $k" ($r.Code -eq 0) $r.Text
	$r = Invoke-ImplStep result Claude
	Assert-Test "$case`: the result of Claude for pass $k" ($r.Code -eq 0) $r.Text
}
Assert-Test "$case`: two clean passes end the round" ((Get-ImplPhase) -eq 'done') (Get-ImplPhase)
$r = Invoke-ImplStep status Claude
Assert-Test "$case`: the end asks for the summary" ($r.Text -match 'Summary.md') $r.Text
$journal = Get-Content -Raw -LiteralPath (Join-Path $implWork 'Journal.md')
Assert-Test "$case`: the journal has the checkpoints with their notes" ($journal -match 'точка 1' -and $journal -match 'fixed R1') $journal

# The hook while a review pass runs: the code must not change. A work with a remark without a reply, whose stop the
# hook blocks, in each state of the last pass: an ordinary pass has the results of the two agents, and a pass of an
# important implementation has the result of the subagent of Claude, and of Codex when the pass has its part.
$hookWork = Join-Path $root 'implstep\hook'
$null = New-Item -ItemType Directory -Force $hookWork
Set-Content -LiteralPath (Join-Path $hookWork 'Remarks_Codex.md') -Value "## R1 [важно] a.txt:1 — wrong value`nUse c." -Encoding utf8
$claudeResult = [ordered]@{ at = '2026-01-01T00:00:00Z' }
$passStates = @(
	@{ Name = 'no pass yet'; Runs = $false; Phase = 'implement'; Important = $null; Passes = @() }
	@{ Name = 'an ordinary pass without the result of Codex'; Runs = $true; Phase = 'review'; Important = $null; Passes = @([ordered]@{ n = 1; results = [ordered]@{ Claude = $claudeResult } }) }
	@{ Name = 'an ordinary pass with the two results'; Runs = $false; Phase = 'review'; Important = $null; Passes = @([ordered]@{ n = 1; results = [ordered]@{ Claude = $claudeResult; Codex = $claudeResult } }) }
	@{ Name = 'an important pass without a result'; Runs = $true; Phase = 'review'; Important = [ordered]@{ decisions = $true }; Passes = @([ordered]@{ n = 1; results = [ordered]@{}; codex = [ordered]@{ effort = 'xhigh' } }) }
	@{ Name = 'an important pass without the result of Codex'; Runs = $true; Phase = 'review'; Important = [ordered]@{ decisions = $true }; Passes = @([ordered]@{ n = 1; results = [ordered]@{ Claude = $claudeResult }; codex = [ordered]@{ effort = 'xhigh' } }) }
	@{ Name = 'an important pass with the two results'; Runs = $false; Phase = 'review'; Important = [ordered]@{ decisions = $true }; Passes = @([ordered]@{ n = 1; results = [ordered]@{ Claude = $claudeResult }; codex = [ordered]@{ effort = 'xhigh'; resultAt = '2026-01-01T00:00:00Z' } }) }
	@{ Name = 'an important pass of an earlier version, without the part of Codex'; Runs = $false; Phase = 'review'; Important = [ordered]@{ decisions = $true }; Passes = @([ordered]@{ n = 1; results = [ordered]@{ Claude = $claudeResult } }) }
)
foreach ($passState in $passStates) {
	$hookState = [ordered]@{}
	foreach ($key in $implState.Keys) { $hookState[$key] = $implState[$key] }
	$hookState.phase = $passState.Phase; $hookState.important = $passState.Important; $hookState.passes = $passState.Passes
	$hookState.published = @('R1'); $hookState.delivered = @('R1')
	[IO.File]::WriteAllText((Join-Path $hookWork 'impl.json'), (ConvertTo-Json $hookState -Depth 6))
	$h = Invoke-ImplHook @{ hook_event_name = 'Stop'; stop_hook_active = $false } $hookWork
	$waits = $h.Out -match 'Сейчас идёт проход ревью 1, код не меняй'
	Assert-Hook "$case`: the hook, $($passState.Name): $(if ($passState.Runs) { 'the fixes wait for the end of the pass' } else { 'the fixes can start' })" $h ($h.Out -match '"decision":"block"' -and $waits -eq $passState.Runs -and ($passState.Runs -or $h.Out -match 'Принятое исправь'))
}

# ---- The wrappers of Investigate and Impl ----
$env:INV_E2E_LOG = Join-Path $root 'log.txt'
$env:INV_E2E_TASK = Join-Path $root 'task.json'
# Writes a wrapper script that runs a script of the copy with the barrier and the stubs of a command that divides its
# tab: the task of ediProd (the JSON file INV_E2E_TASK), TakeTask, GetContext (it gives INV_E2E_CONTEXT), the Codex
# session, Windows Terminal, and the division of the tab. The stubs record their calls in INV_E2E_LOG, a division with its
# arguments as JSON. More has the stubs of one command.
function Write-TabWrapper {
	param([string]$Path, [string]$Script, [string]$More)
	$stubs = @'
$ErrorActionPreference = 'Stop'
function global:Write-TestLog { param([string]$Text) Add-Content -LiteralPath $env:INV_E2E_LOG -Value $Text }
function global:Open-TestSession { param([string]$Command, [switch]$NoLogin) [pscustomobject]@{ Test = $true } }
function global:Close-TestSession { param([object]$Session) }
function global:Read-TestTask { param([object]$Session, [string]$TaskId) [IO.File]::ReadAllText($env:INV_E2E_TASK) | ConvertFrom-Json }
# TakeTask also logs whether the run holds the lock file of the task, such as impl-task-<key>.lock.
function global:Invoke-TestTakeTask {
	param([string]$TaskId, [string]$Program)
	$lock = Join-Path ([IO.Path]::GetTempPath()) "$($Program.ToLowerInvariant())-task-$($TaskId.ToLowerInvariant()).lock"
	$held = try { [IO.File]::Open($lock, 'OpenOrCreate', 'ReadWrite', 'None').Dispose(); 'False' } catch [IO.IOException] { 'True' }
	Write-TestLog "TakeTask $TaskId $Program lock=$held"
}
function global:Start-TestBackground {
	param([string]$Script, [string[]]$Arguments)
	Write-TestLog "Background $Script $($Arguments -join ' ')"
	$base = Join-Path ([IO.Path]::GetTempPath()) "agent-$([guid]::NewGuid().ToString('N'))"
	$process = Start-Process (Get-Process -Id $PID).Path -ArgumentList '-NoProfile', '-Command', "Write-Output '$env:INV_E2E_CONTEXT'" -RedirectStandardOutput "$base.out" -RedirectStandardError "$base.err" -NoNewWindow -PassThru
	$null = $process.Handle
	[pscustomobject]@{ Process = $process; Output = "$base.out"; Errors = "$base.err" }
}
function global:New-TestCodexSession {
	param([string]$Directory, [string]$Name, [string]$ForkFrom)
	$id = "codex-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
	Write-TestLog "CodexSession $Directory | $Name | fork=$ForkFrom | id=$id"
	[pscustomobject]@{ id = $id; forked = [bool]$ForkFrom; error = $null }
}
function global:Invoke-TestOwnTab { param([string]$Terminal, [string]$Title, [string[]]$Arguments, [string]$Name, [scriptblock]$Waiting) Write-TestLog "Tab $Title :: $(ConvertTo-Json -InputObject @($Arguments) -Compress)"; [pscustomobject]@{ Code = 0; Output = @() } }
function global:Get-TestTerminal { 'C:\test\wt.exe' }
Set-Alias Open-PaveTaskSession Open-TestSession -Scope Global
Set-Alias Close-GlowSession Close-TestSession -Scope Global
Set-Alias Read-WorkTask Read-TestTask -Scope Global
Set-Alias Invoke-AgentTakeTask Invoke-TestTakeTask -Scope Global
Set-Alias Start-AgentBackground Start-TestBackground -Scope Global
Set-Alias New-AgentCodexSession New-TestCodexSession -Scope Global
Set-Alias Invoke-OwnTabCommand Invoke-TestOwnTab -Scope Global
Set-Alias Get-TerminalProgram Get-TestTerminal -Scope Global
'@
	$text = @(". '$($testBarrier.Replace("'", "''"))'", $stubs, $More, "& (Join-Path `$PSScriptRoot '$Script') @args", 'exit $LASTEXITCODE') -join "`n"
	Set-Content -LiteralPath $Path -Value $text -Encoding utf8
}
# The task that the stub of Read-WorkTask gives.
function Set-TestTask {
	param([string]$Key, [string]$Url, [string]$Type, [string]$Title, [int]$Sequence, [string]$Status, [string]$Notes)
	$task = [ordered]@{
		Key = $Key; Url = $Url; Type = $Type; Title = $Title; Sequence = $Sequence; Status = $Status
		Workflow = [ordered]@{ Key = 'e4ada35c-745e-4579-ad6b-a3fbbfe4fc96'; Title = 'Capture Codex skill usage' }
		Job = [ordered]@{ Key = '1829edde-8f6c-46aa-818b-63c74ee12f62'; Number = 'WI01152957'; Title = 'skill-usage-metrics: add Codex CLI support'; Link = 'https://ediprod/WorkItem/1829edde' }
		Notes = $(if ($Notes) { $Notes }); Review = $null; PullRequests = @()
	}
	[IO.File]::WriteAllText($env:INV_E2E_TASK, (ConvertTo-Json $task -Depth 4))
}
# The log of the stubs, with the scripts of the panes after the line of each division of the tab.
function Read-TabLog {
	if (-not (Test-Path -LiteralPath $env:INV_E2E_LOG)) { return '' }
	@(foreach ($line in Get-Content -LiteralPath $env:INV_E2E_LOG -Encoding utf8) {
		$line
		if ($line -match '^Tab .*? :: (\[.*\])$') { Get-TestPaneScripts @($Matches[1] | ConvertFrom-Json) }
	}) -join "`n"
}
# Runs a wrapper with the answers to the questions on standard input: also without answers, so that a question never
# waits for a key. Returns Code, Text, Errors, and the Log of the stubs.
function Invoke-TabWrapper {
	param([string]$Wrapper, [string[]]$Arguments, [string[]]$Answers = @())
	Remove-Item -LiteralPath $env:INV_E2E_LOG -ErrorAction SilentlyContinue
	$r = Invoke-TestScript $Wrapper $Arguments -InputLines $Answers -AllowQuestions
	$r | Add-Member -NotePropertyName Log -NotePropertyValue (Read-TabLog) -PassThru
}

# ---- B. Investigate -Task ----
$case = 'B. Investigate'
# The folder of the job as GetContext writes it: the context, and the chunks of the design work of the job. The job has
# three coding workflows (with a CDF task), one for each chunk.
$jobFolder = Join-Path $folders.Tmp 'ediProd.WIs\WI01152957_skill_usage_metrics_add_Codex_CLI'
$contextFolder = Join-Path $jobFolder 'Context'
$null = New-Item -ItemType Directory -Force $contextFolder, (Join-Path $jobFolder 'Impl\DBD'), (Join-Path $folders.Codex 'sessions\2026\11\24')
$key = [ordered]@{
	Design = '27ed3432-40fa-45d6-af92-adc8c7de88d5'; Capture = 'e4ada35c-745e-4579-ad6b-a3fbbfe4fc96'; Install = 'abdaf75a-78c7-4b5d-b160-c93e12a51087'
	Delivery = 'a89efe16-4701-4a6e-869a-ad4d0ba35e7d'; Review = '8f25e34a-d63b-49d9-bc77-85b08a081c14'
}
function New-ContextTasks { param([string[]]$Types, [string]$Status = 'ASN') @($Types | ForEach-Object { [ordered]@{ type = $_; status = $Status } }) }
$context = [ordered]@{ workflows = [ordered]@{
	items = @(
		[ordered]@{ key = $key.Design; title = 'Technical Design'; status = 'CLS'; tasks = @(New-ContextTasks 'DDB' 'CLS') }
		[ordered]@{ key = $key.Capture; title = 'Capture Codex skill usage'; status = 'OPN'; tasks = @(New-ContextTasks 'INV', 'CDF', 'TST', 'CBC') }
		[ordered]@{ key = $key.Install; title = 'Install Codex hooks and report trust'; status = 'OPN'; tasks = @(New-ContextTasks 'INV', 'CDF', 'TST', 'CBC') }
		[ordered]@{ key = $key.Delivery; title = 'Test delivery and rollout'; status = 'BLK'; tasks = @(New-ContextTasks 'INV', 'CDF', 'TST', 'CBC') }
		[ordered]@{ key = $key.Review; title = 'Review'; status = 'BLK'; tasks = @(New-ContextTasks 'UAT', 'CBF', 'CHK') }
	)
	links = @(
		[ordered]@{ from = $key.Design; to = $key.Capture; type = $null }
		[ordered]@{ from = $key.Design; to = $key.Install; type = $null }
		[ordered]@{ from = $key.Capture; to = $key.Delivery; type = $null }
		[ordered]@{ from = $key.Install; to = $key.Delivery; type = $null }
		[ordered]@{ from = $key.Delivery; to = $key.Review; type = $null }
	)
} }
[IO.File]::WriteAllText((Join-Path $contextFolder 'context.json'), (ConvertTo-Json $context -Depth 8))
[IO.File]::WriteAllText((Join-Path $contextFolder 'WI_Description.md'), "# WI01152957 skill-usage-metrics: add Codex CLI support`n`nCapture the skill usage of Codex.`n")
$chunks = [ordered]@{ chunks = @(
	[ordered]@{ name = 'Capture Codex skill usage'; objective = 'Record one row per session and published skill.'; dependsOn = @(); workflow = $key.Capture }
	[ordered]@{ name = 'Install Codex hooks and report trust'; objective = 'Install the hooks and report their trust.'; dependsOn = @(); workflow = $key.Install }
	[ordered]@{ name = 'Test delivery and rollout'; objective = 'Test the delivery.'; dependsOn = @('Capture Codex skill usage', 'Install Codex hooks and report trust'); workflow = $key.Delivery }
) }
[IO.File]::WriteAllText((Join-Path $jobFolder 'Impl\DBD\Chunks.result.json'), (ConvertTo-Json $chunks -Depth 8))
$env:INV_E2E_CONTEXT = $contextFolder
$task = '0b0b0b0b-1111-2222-3333-444444444444'
Set-TestTask -Key $task -Url "https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/ProcessTaskForJob/$task" -Type 'INV' -Title 'Investigation' -Sequence 90 -Status 'SUS' -Notes 'Check the hook trust first.'
$investigateWrapper = Join-Path $root 'inv-wrapper.ps1'
Write-TabWrapper $investigateWrapper 'scripts\Investigate.ps1'
function Invoke-Investigate { param([string[]]$Arguments, [string[]]$Answers = @()) Invoke-TabWrapper $investigateWrapper $Arguments $Answers }
# The start files of the panes in TMP, the oldest first.
function Get-StartFiles { @(Get-ChildItem -LiteralPath $folders.Tmp -Filter 'investigate-*' -File | Sort-Object LastWriteTime) }
function Read-Investigation { param([switch]$AsHashtable) [IO.File]::ReadAllText((Join-Path $investigation 'investigation.json')) | ConvertFrom-Json -AsHashtable:$AsHashtable }
function Save-Investigation { param([System.Collections.IDictionary]$State) [IO.File]::WriteAllText((Join-Path $investigation 'investigation.json'), (ConvertTo-Json $State -Depth 8)) }

# A new investigation: no addition to the statement in the editor.
$r = Invoke-Investigate @('-Task', $task, '-NoLogin') @('n')
$investigation = Join-Path $jobFolder 'Investigation\Capture_Codex_skill_usage'
Assert-Test "$case`: a new investigation ends with exit 0" ($r.Code -eq 0) $r.Text
Assert-Questions "$case`: it asks only whether to add to the statement" $r.Text @('Add to the statement from the task in the editor? => n')
# The rest of the test continues this investigation.
if ($r.Code) { Complete-Test }
$state = Read-Investigation
Assert-Test "$case`: it covers the workflow of the task, one of 3 coding workflows" ($state.coverage -eq 'workflow' -and @($state.codingWorkflows).Count -eq 3 -and $state.phase -eq 'scope') ($state | ConvertTo-Json -Depth 2 -Compress)
Assert-Test "$case`: it takes the task, and holds the lock of the task" ($r.Log -match "TakeTask $task Investigate lock=True") $r.Log
Assert-Test "$case`: a new Codex session, not a fork, in the folder of the investigation" ($r.Log -cmatch "(?m)^CodexSession $([regex]::Escape($investigation)) \| .* \| fork= \| id=$([regex]::Escape($state.sessions.Codex))$") $r.Log
Assert-Test "$case`: the Claude pane has a new named session, Chrome, and the settings" ($r.Log -match "'--session-id', '$($state.sessions.Claude)', '-n', 'WI01152957 — Investigation: Capture Codex skill usage', '--chrome', '--settings', '[^']+claude-settings.json'" -and $r.Log -match "& 'codex'") $r.Log
$taskText = Get-Content -Raw -LiteralPath (Join-Path $investigation 'Task.md')
Assert-Test "$case`: the statement has the coverage, the objective of the chunk, the notes of the task, and the context" ($taskText -match '## Границы' -and $taskText -match 'это расследование' -and $taskText -match 'Цель чанка' -and $taskText -match 'Check the hook trust first' -and $taskText -match '## Контекст') $taskText
$codexPrompt = Get-Content -Raw -LiteralPath (Join-Path $investigation 'Prompt_Codex.md')
$claudePrompt = Get-Content -Raw -LiteralPath (Join-Path $investigation 'Prompt_Claude.md')
Assert-Test "$case`: the prompts have the first actions and no placeholder" ($codexPrompt -match 'Фаза: границы' -and $claudePrompt -match 'Жди напарника' -and -not (Test-TestPlaceholders $codexPrompt) -and -not (Test-TestPlaceholders $claudePrompt)) "$codexPrompt`n---`n$claudePrompt"
Assert-Test "$case`: the prompt names the coverage of the workflow" ($codexPrompt -match 'Только workflow «Capture Codex skill usage»') $codexPrompt
$starts = Get-StartFiles
Assert-Test "$case`: the start files of both panes, and the Codex session" (@($starts | Where-Object Name -Match '\.left$').Count -eq 1 -and @($starts | Where-Object Name -Match '\.right$').Count -eq 1 -and @($starts | Where-Object Name -Match '\.left\.session$').Count -eq 1) (($starts | ForEach-Object Name) -join ', ')
$settings = Get-Content -Raw -LiteralPath (Join-Path $investigation 'claude-settings.json') | ConvertFrom-Json
Assert-Test "$case`: four hooks, with the guard of the tools that change files" (@($settings.hooks.PSObject.Properties.Name).Count -eq 4 -and $settings.hooks.PreToolUse[0].matcher -eq 'Edit|Write|MultiEdit|NotebookEdit') ''
Assert-Test "$case`: the top pane shows the workflow and the report" ($r.Text -cmatch '(?m)^Workflow +Capture Codex skill usage$' -and $r.Text -cmatch "(?m)^Report +$([regex]::Escape((Join-Path $investigation 'Investigation.md')))$") $r.Text
$starts | Remove-Item

# It continues: no session files yet, so new sessions get the files of the investigation. Without -Continue, it goes on
# while another tab holds the lock file of the task. The clean-up of the start files keeps an old lock file of 3 days,
# and removes one of 40 days.
$oldLocks = @(foreach ($age in 3, 40) {
	$file = Join-Path $folders.Tmp "investigate-task-old-$age.lock"
	[IO.File]::WriteAllBytes($file, [byte[]]@())
	(Get-Item -LiteralPath $file).LastWriteTime = (Get-Date).AddDays(-$age)
	$file
})
$lock = [IO.File]::Open((Join-Path $folders.Tmp "investigate-task-$task.lock"), 'OpenOrCreate', 'ReadWrite', 'None')
try {
	$r = Invoke-Investigate @('-Task', $task, '-NoLogin')
} finally {
	$lock.Dispose()
}
Assert-Test "$case`: without -Continue, no stop while another tab holds the lock" ($r.Code -eq 0 -and $r.Text -notmatch 'Another tab runs') $r.Text
Assert-Test "$case`: the clean-up removes only a lock file older than 30 days" ((Test-Path -LiteralPath $oldLocks[0]) -and -not (Test-Path -LiteralPath $oldLocks[1])) ''
Remove-Item -LiteralPath $oldLocks -ErrorAction SilentlyContinue
$state = Read-Investigation
$claudePrompt = [IO.File]::ReadAllText((Join-Path $investigation 'Prompt_Claude.md'))
Assert-Test "$case`: a continuation without session files has new sessions in the same folder" ($r.Code -eq 0 -and $state.round -eq 1 -and $r.Log -match "& 'claude'" -and $r.Log -match "'--session-id'" -and $r.Log -notmatch "'--resume'" -and $claudePrompt -match 'восстанови картину') ($r.Text + $r.Log)
Assert-Questions "$case`: a continuation asks nothing" $r.Text @()
Get-StartFiles | Remove-Item

# It continues: the sessions have files, so they resume.
$project = Get-TestClaudeProjectFolder -ConfigFolder $folders.Claude -Folder $investigation
$null = New-Item -ItemType Directory -Force $project
Set-Content -LiteralPath (Join-Path $project "$($state.sessions.Claude).jsonl") -Value '{}'
Set-Content -LiteralPath (Join-Path $folders.Codex "sessions\2026\11\24\rollout-2026-11-24T10-00-00-$($state.sessions.Codex).jsonl") -Value '{}'
Set-Content -LiteralPath (Join-Path $investigation '.seen-Codex') -Value 'x'
$r = Invoke-Investigate @('-Task', $task, '-NoLogin')
$prompt = [IO.File]::ReadAllText((Get-StartFiles | Where-Object Name -Match '\.right$').FullName)
Assert-Test "$case`: a resume has claude --resume, the prompt to continue, and no new Codex session" ($r.Code -eq 0 -and $r.Log -match "'--resume', '$($state.sessions.Claude)', '--chrome'" -and $prompt -match 'Продолжаем расследование' -and $r.Log -notmatch 'CodexSession') $r.Log
Assert-Questions "$case`: a resume asks nothing" $r.Text @()
Get-StartFiles | Remove-Item

# A new round after the publish, with the new information in a file.
$state = Read-Investigation -AsHashtable
$state.phase = 'published'
$state.outcome = 'Questions'
Save-Investigation $state
Set-Content -LiteralPath (Join-Path $investigation 'Scope.md') -Value '# Scope'
Set-Content -LiteralPath (Join-Path $investigation 'Investigation.md') -Value "# Investigation`nOutcome: Questions"
$news = Join-Path $root 'news.md'
Set-Content -LiteralPath $news -Value 'Joseph answered: the hooks need managed config.'
$r = Invoke-Investigate @('-Task', $task, '-NoLogin', '-Statement', $news) @('y')
$state = Read-Investigation
$taskText = Get-Content -Raw -LiteralPath (Join-Path $investigation 'Task.md')
$prompt = [IO.File]::ReadAllText((Get-StartFiles | Where-Object Name -Match '\.left$').FullName)
Assert-Questions "$case`: it asks only whether to start round 2" $r.Text @('Round 1 is published. Start round 2 with new information? => y')
Assert-Test "$case`: round 2 starts at the scope, with round 1 in the state" ($r.Code -eq 0 -and $state.round -eq 2 -and $state.phase -eq 'scope' -and @($state.rounds).Count -eq 1 -and $state.rounds[0].outcome -eq 'Questions') $r.Text
Assert-Test "$case`: the files of round 1 move into Rounds\1, and Scope.md stays" ((Test-Path -LiteralPath (Join-Path $investigation 'Rounds\1\Investigation.md')) -and (Test-Path -LiteralPath (Join-Path $investigation 'Rounds\1\Scope.md')) -and (Test-Path -LiteralPath (Join-Path $investigation 'Scope.md')) -and -not (Test-Path -LiteralPath (Join-Path $investigation 'Investigation.md'))) ''
Assert-Test "$case`: the statement of round 2 has the news and the earlier rounds" ($taskText -match '## Новое в раунде 2' -and $taskText -match 'managed config' -and $taskText -match '## Прошлые раунды' -and $taskText -match 'Outcome: Questions') $taskText
Assert-Test "$case`: the prompt to continue tells of the round" ($prompt -match 'Начался раунд 2' -and $prompt -match 'Фаза: границы') $prompt
Get-StartFiles | Remove-Item

# -Continue: a published round continues in its sessions without the question about a new round.
$state = Read-Investigation -AsHashtable
$state.phase = 'published'
Save-Investigation $state
$r = Invoke-Investigate @('-Task', $task, '-NoLogin', '-Continue')
$after = Read-Investigation
Assert-Questions "$case`: -Continue asks nothing" $r.Text @()
Assert-Test "$case`: -Continue continues round 2 in its sessions" ($r.Code -eq 0 -and $after.round -eq 2 -and $after.phase -eq 'published' -and $r.Text -match 'Round 2 is published: the round continues \(-Continue\)\. -NewRound starts round 3\.' -and $r.Log -match "'--resume', '$($state.sessions.Claude)'") ($r.Text + $r.Log)
Get-StartFiles | Remove-Item
$r = Invoke-Investigate @('-Task', $task, '-NoLogin', '-Continue', '-NewRound')
Assert-Test "$case`: -Continue with -NewRound stops" ($r.Code -eq 1 -and $r.Text -match 'Give -Continue or -NewRound, not both') $r.Text
# Another tab of Investigate for the task holds the lock file of the task: -Continue stops before TakeTask.
$lock = [IO.File]::Open((Join-Path $folders.Tmp "investigate-task-$task.lock"), 'OpenOrCreate', 'ReadWrite', 'None')
try {
	$r = Invoke-Investigate @('-Task', $task, '-NoLogin', '-Continue')
} finally {
	$lock.Dispose()
}
Assert-Test "$case`: -Continue stops while another tab runs Investigate for the task" ($r.Code -eq 1 -and $r.Text -match 'Another tab runs Investigate for this task: continue there, or close that tab and start again\.' -and $r.Log -notmatch 'TakeTask') ($r.Text + $r.Log)
# -Continue for a task that is new to the investigation: the question about a new round stays. With no, the round
# continues.
$otherTask = '0e0e0e0e-1111-2222-3333-444444444444'
Set-TestTask -Key $otherTask -Url "https://ediprod/ProcessTaskForJob/$otherTask" -Type 'INV' -Title 'Investigation again' -Sequence 95 -Status 'ASN'
$r = Invoke-Investigate @('-Task', $otherTask, '-NoLogin', '-Continue') @('n')
$after = Read-Investigation
Assert-Questions "$case`: -Continue for a new task asks about the new round" $r.Text @('Round 2 is published. Start round 3 with new information? => n')
Assert-Test "$case`: with no, round 2 continues with the new task" ($r.Code -eq 0 -and $after.round -eq 2 -and @($after.tasks | ForEach-Object key) -contains $otherTask) ($r.Text + $r.Log)
Get-StartFiles | Remove-Item
Set-TestTask -Key $task -Url "https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/ProcessTaskForJob/$task" -Type 'INV' -Title 'Investigation' -Sequence 90 -Status 'SUS' -Notes 'Check the hook trust first.'
# The forks below come in a round that is not done.
$state = Read-Investigation -AsHashtable
$state.phase = 'scope'
Save-Investigation $state

# A work of Impl took the sessions: the investigation continues in their forks.
$state = Read-Investigation -AsHashtable
$oldClaude = $state.sessions.Claude
$oldCodex = $state.sessions.Codex
$state.handedTo = [ordered]@{ folder = (Join-Path $root 'wt\x'); at = 'now' }
Save-Investigation $state
$r = Invoke-Investigate @('-Task', $task, '-NoLogin')
$state = Read-Investigation
$prompt = [IO.File]::ReadAllText((Get-StartFiles | Where-Object Name -Match '\.right$').FullName)
Assert-Test "$case`: forks of the Claude and the Codex sessions" ($r.Code -eq 0 -and $r.Log -match "'--resume', '$oldClaude', '--fork-session', '--session-id', '$($state.sessions.Claude)'" -and $r.Log -match "fork=$oldCodex \| id=$($state.sessions.Codex)") $r.Log
Assert-Test "$case`: handedTo goes, and the state has the fork" (-not $state.handedTo -and $state.forks[0].claudeFrom -eq $oldClaude -and $state.sessions.Claude -ne $oldClaude) ($state | ConvertTo-Json -Depth 3 -Compress)
Assert-Test "$case`: a fork gets the whole template with a note" ($prompt -match 'Это копия сессии' -and $prompt -match 'Проведи расследование') $prompt
Assert-Questions "$case`: a fork asks nothing" $r.Text @()
Get-StartFiles | Remove-Item

# -Continue -Fresh: a done round continues without the question, in new sessions. The sessions of the forks get files,
# so that without -Fresh they would resume.
$state = Read-Investigation -AsHashtable
$oldClaude = $state.sessions.Claude
$oldCodex = $state.sessions.Codex
Set-Content -LiteralPath (Join-Path $project "$oldClaude.jsonl") -Value '{}'
Set-Content -LiteralPath (Join-Path $folders.Codex "sessions\2026\11\24\rollout-2026-11-24T11-00-00-$oldCodex.jsonl") -Value '{}'
Set-Content -LiteralPath (Join-Path $investigation '.seen-Codex') -Value 'x'
$state.phase = 'done'
Save-Investigation $state
$r = Invoke-Investigate @('-Task', $task, '-NoLogin', '-Continue', '-Fresh')
$after = Read-Investigation
Assert-Questions "$case`: -Continue -Fresh asks nothing" $r.Text @()
Assert-Test "$case`: -Continue -Fresh continues round 2 in new sessions" ($r.Code -eq 0 -and $after.round -eq 2 -and $after.sessions.Claude -ne $oldClaude -and $after.sessions.Codex -ne $oldCodex -and $r.Text -match 'The agents start new sessions: you gave -Fresh' -and $r.Log -notmatch "'--resume'" -and $r.Log -match "'--session-id', '$($after.sessions.Claude)'" -and $r.Log -match "fork= \| id=$([regex]::Escape($after.sessions.Codex))") ($r.Text + $r.Log)
Get-StartFiles | Remove-Item
# Part C needs a round that is not done.
$state = Read-Investigation -AsHashtable
$state.phase = 'scope'
Save-Investigation $state

# ---- C. The functions for Impl, and the guard of ImplHook ----
$case = 'C. Handoff'
. (Join-Path $copy 'Common\common.ps1')
. $testBarrier
# The main copy that the investigation read, and the worktrees of a work: texts only.
$mainCopy = Join-Path $root 'GitHub\WiseTechGlobal\CargoWise'
$worktreeMain = Join-Path $root 'wt\CW\01152957'
$worktreeShared = Join-Path $root 'wt\Shared\01152957'
# The Claude file of the investigation is in another project, as after a resume in another folder.
$state = Read-InvestigationState $investigation
$state.repositories = @([ordered]@{ name = 'CargoWise'; repository = 'WiseTechGlobal/CargoWise'; path = $mainCopy; mode = 'main'; ref = 'HEAD' })
Save-InvestigationState $investigation $state
$project = Get-TestClaudeProjectFolder -ConfigFolder $folders.Claude -Folder (Join-Path $root 'elsewhere')
$null = New-Item -ItemType Directory -Force $project
Set-Content -LiteralPath (Join-Path $project "$($state.sessions.Claude).jsonl") -Value '{}'
Set-Content -LiteralPath (Join-Path $folders.Codex "sessions\2026\11\24\rollout-2026-11-24T11-00-00-$($state.sessions.Codex).jsonl") -Value '{}'
Set-Content -LiteralPath (Join-Path $investigation '.seen-Codex') -Value 'x'

$record = Find-WorkInvestigation $jobFolder 'E4ADA35C-745E-4579-AD6B-A3FBBFE4FC96'
Assert-Test "$case`: Find-WorkInvestigation finds the workflow in any case" ($record -and $record.Folder -eq $investigation) ''
Assert-Test "$case`: another workflow has no investigation of a workflow" (-not (Find-WorkInvestigation $jobFolder $key.Install)) ''
Assert-Test "$case`: the Claude file is found in another project" ([bool](Find-ClaudeSessionFile $state.sessions.Claude (Join-Path $root 'wt\CW\x'))) ''
$takeover = Get-InvestigationTakeover $record
Assert-Test "$case`: a work can take both sessions" ($takeover.Claude -eq $state.sessions.Claude -and $takeover.Codex -eq $state.sessions.Codex -and -not $takeover.Reason) ($takeover | ConvertTo-Json -Compress)
$section = Get-InvestigationSectionText $record
Assert-Test "$case`: the section of the statement tells that the investigation is not finished" ($section -match '## Расследование' -and $section -match 'не закончено' -and $section -match 'Journal.md') $section
$handoff = Get-InvestigationHandoffText $record @($worktreeMain, $worktreeShared)
Assert-Test "$case`: the handoff text names the main copy, the worktrees, and the end of the steps" ($handoff.Contains($mainCopy) -and $handoff.Contains($worktreeMain) -and $handoff -match 'InvestigateStep больше не вызывай') $handoff
$work = Join-Path $root 'impl-work'
$null = New-Item -ItemType Directory -Force $work
Set-InvestigationHandedTo $record $work
$after = Read-InvestigationState $investigation
Assert-Test "$case`: handedTo and the journal entry" ($after.handedTo.folder -eq $work -and (Get-Content -Raw -LiteralPath (Join-Path $investigation 'Journal.md')) -match 'передача в реализацию') ''
$free = Get-InvestigationTakeover (Find-WorkInvestigation $jobFolder $state.workflow.key)
Assert-Test "$case`: without impl.json in the work, a work can take the sessions" ($free.Claude -eq $state.sessions.Claude -and $free.Codex -eq $state.sessions.Codex -and -not $free.Reason) ($free | ConvertTo-Json -Compress)
Set-Content -LiteralPath (Join-Path $work 'impl.json') -Value '{}'
$again = Get-InvestigationTakeover (Find-WorkInvestigation $jobFolder $state.workflow.key)
Assert-Test "$case`: when another work has the sessions, a new work gets new sessions" ($again.Reason -match 'continues the sessions' -and -not $again.Claude) ($again | ConvertTo-Json -Compress)
# Two works in one worktree, the newest first as Get-WorkRecords gives them: the branch has the record of the older
# work, which has the workflow of the task, and not of the newer work of another workflow.
$twoTask = [pscustomobject]@{ Key = 'task-a'; Job = [pscustomobject]@{ Number = 'WI01152957' }; Workflow = [pscustomobject]@{ Key = 'wf-a' } }
$twoClone = [pscustomobject]@{ Name = 'CargoWise'; Path = $mainCopy; Repository = 'WiseTechGlobal/CargoWise' }
$twoRecords = @(
	[pscustomobject]@{ Folder = 'Impl\Newer_work'; State = @{ worktree = $worktreeMain; branch = 'AEM/WI01152957-x'; kind = 'impl'; workflows = @(@{ key = 'wf-b'; title = 'B' }); tasks = @() } }
	[pscustomobject]@{ Folder = 'Impl\Older_work'; State = @{ worktree = $worktreeMain; branch = 'AEM/WI01152957-x'; kind = 'impl'; workflows = @(@{ key = 'wf-a'; title = 'A' }); tasks = @(@{ key = 'task-a' }) } }
)
$twoBranches = @([pscustomobject]@{ Clone = $twoClone; Branch = 'AEM/WI01152957-x'; Worktree = $worktreeMain; Workflows = @(); Job = 'WI01152957' })
$two = @(Find-WorkCandidates $twoTask $twoBranches $twoRecords @() @($twoClone))
# A newer design work and an older implementation of the workflow in one worktree: the branch has the record of the
# work of the kind that the task needs.
$kindRecords = @(
	[pscustomobject]@{ Folder = 'Impl\Design_work'; State = @{ worktree = $worktreeMain; branch = 'AEM/WI01152957-x'; kind = 'design'; workflows = @(@{ key = 'wf-a'; title = 'A' }); tasks = @() } }
	[pscustomobject]@{ Folder = 'Impl\Impl_work'; State = @{ worktree = $worktreeMain; branch = 'AEM/WI01152957-x'; kind = 'impl'; workflows = @(@{ key = 'wf-a'; title = 'A' }); tasks = @() } }
)
$forImpl = @(Find-WorkCandidates $twoTask $twoBranches $kindRecords @() @($twoClone) -Kind 'impl')
$forDesign = @(Find-WorkCandidates $twoTask $twoBranches $kindRecords @() @($twoClone) -Kind 'design')
Assert-Test "$case`: of two works of the workflow in a worktree, the branch has the work of the kind" ($forImpl[0].Record.Folder -eq 'Impl\Impl_work' -and $forDesign[0].Record.Folder -eq 'Impl\Design_work') "impl: $($forImpl[0].Record.Folder), design: $($forDesign[0].Record.Folder)"
Assert-Test "$case`: of two works in a worktree, the branch has the work of the workflow" ($two.Count -eq 1 -and $two[0].Exact -and $two[0].Record.Folder -eq 'Impl\Older_work') (@($two | ForEach-Object { "$($_.Branch) Exact=$($_.Exact) Record=$($_.Record.Folder)" }) -join '; ')

# The guard of ImplHook in a work after an investigation.
$impl = [ordered]@{ kind = 'impl'; worktree = $worktreeMain; moreRepositories = @([ordered]@{ worktree = $worktreeShared }); investigation = [ordered]@{ folder = $investigation; clones = @($mainCopy) }; published = @(); delivered = @() }
[IO.File]::WriteAllText((Join-Path $work 'impl.json'), (ConvertTo-Json $impl -Depth 5))
function Invoke-Guard { param([string]$Path) Invoke-ImplHook @{ hook_event_name = 'PreToolUse'; tool_name = 'Edit'; tool_input = @{ file_path = $Path } } $work }
$h = Invoke-Guard (Join-Path $mainCopy 'src\A.cs')
Assert-Hook "$case`: the guard denies a change of the main copy" $h ($h.Out -match '"permissionDecision":"deny"')
$h = Invoke-Guard (Join-Path $worktreeMain 'src\A.cs')
Assert-Hook "$case`: the guard allows the worktree" $h (-not $h.Out)
$h = Invoke-Guard (Join-Path $worktreeShared 'B.cs')
Assert-Hook "$case`: the guard allows the worktree of another repository" $h (-not $h.Out)
$h = Invoke-Guard (Join-Path $work 'Replies_Claude.md')
Assert-Hook "$case`: the guard allows the folder of the work" $h (-not $h.Out)

# ---- D. Impl -Task after the investigation ----
$case = 'D. Impl'
# The investigation is free again: no work continues its sessions.
$state = Read-Investigation -AsHashtable
$state.handedTo = $null
Save-Investigation $state
# A scratch clone with a local bare origin, and the branch of the work in a worktree.
$repos = Join-Path $root 'impl-repos'
$origin = Join-Path $repos 'origin.git'
$clone = Join-Path $repos 'TestRepo'
$worktree = Join-Path $repos 'wt'
$null = New-Item -ItemType Directory -Force $repos
$null = Invoke-TestGit init -q --bare -b master $origin
$null = Invoke-TestGit clone -q $origin $clone
Set-TestRepositoryConfig $clone
Set-Content -LiteralPath (Join-Path $clone 'a.txt') -Value 'a'
$null = Invoke-TestGit -C $clone add a.txt
$null = Invoke-TestGit -C $clone commit -q -m one
$null = Invoke-TestGit -C $clone push -q origin master
$null = Invoke-TestGit -C $clone worktree add -q -b AEM/WI01152957-Capture $worktree
$env:INV_E2E_CLONE = $clone
$env:INV_E2E_LOG = Join-Path $root 'impl-log.txt'
$implTask = '0c0c0c0c-1111-2222-3333-444444444444'
Set-TestTask -Key $implTask -Url "https://ediprod/ProcessTaskForJob/$implTask" -Type 'CDF' -Title 'Test Driven Development' -Sequence 110 -Status 'ASN'
$implWrapper = Join-Path $root 'impl-wrapper.ps1'
$implStubs = @'
# Impl: one scratch clone (INV_E2E_CLONE), no specifications, a GitHub login, and no pull request of the branch.
function global:Get-TestClones { @([pscustomobject]@{ Name = 'TestRepo'; Path = $env:INV_E2E_CLONE; Repository = 'WiseTechGlobal/TestRepo' }) }
function global:Find-TestSpecs { param([string]$JobFolder, [string]$Login, [string[]]$Exclude, [string]$Branch) [pscustomobject]@{ Specs = @(); Readable = $true } }
function global:Get-TestLogin { 'test' }
function global:Get-TestBranchPullRequest { param([string]$Directory) $null }
Set-Alias Get-WorkClones Get-TestClones -Scope Global
Set-Alias Find-JobSpecifications Find-TestSpecs -Scope Global
Set-Alias Get-GitHubLogin Get-TestLogin -Scope Global
Set-Alias Get-BranchPullRequest Get-TestBranchPullRequest -Scope Global
'@
Write-TabWrapper $implWrapper 'scripts\Impl.ps1' $implStubs
# The same wrapper, which also shows the prompt of each answer: Read-Host does not show it with redirected input.
$implPromptWrapper = Join-Path $root 'impl-prompt-wrapper.ps1'
Write-TabWrapper $implPromptWrapper 'scripts\Impl.ps1' ($implStubs + "`n" + @'
function global:Read-TestAnswer { param([string]$Prompt) Write-Host "Prompt: $Prompt"; "$(Read-Host $Prompt)".Trim() }
Set-Alias Read-AgentAnswer Read-TestAnswer -Scope Global
'@)
function Invoke-Impl { param([string[]]$Answers, [string[]]$More = @(), [string]$Wrapper = $implWrapper) Invoke-TabWrapper $Wrapper (@('-Task', $implTask, '-NoDispatcher', '-NoLogin') + $More) $Answers }
function Get-ImplStartFiles { param([string]$Filter) @(Get-ChildItem -LiteralPath $folders.Tmp -Filter $Filter -File) }

# The answers: the work 1 (the branch of the job), and no addition in the editor. Impl does not ask about plans.
$r = Invoke-Impl @('1', 'n')
Assert-Test "$case`: a new work ends with exit 0" ($r.Code -eq 0) $r.Text
Assert-Questions "$case`: the yes-or-no question of a new work: the editor" $r.Text @('Add to the statement from the task in the editor? => n')
# The rest of the test continues this work.
if ($r.Code) { Complete-Test }
$workFolder = Join-Path $jobFolder 'Impl\Capture_Codex_skill_usage'
$impl = if (Test-Path -LiteralPath (Join-Path $workFolder 'impl.json')) { Get-Content -Raw -LiteralPath (Join-Path $workFolder 'impl.json') | ConvertFrom-Json }
Assert-Test "$case`: the work has the investigation, its sessions, and its main copy" ($impl -and $impl.investigation.folder -eq $investigation -and $impl.investigation.sessions -and @($impl.investigation.clones) -contains $mainCopy) ($impl | ConvertTo-Json -Depth 3 -Compress)
Assert-Test "$case`: the work has the sessions of the investigation" ($impl.sessions.Claude -eq $state.sessions.Claude -and $impl.sessions.Codex -eq $state.sessions.Codex -and $r.Log -notmatch 'CodexSession') "$($impl.sessions | ConvertTo-Json -Compress) / $($r.Log)"
Assert-Test "$case`: Claude resumes, and Codex resumes in the worktree" ($r.Log -match "'--resume', '$($state.sessions.Claude)'" -and $r.Log -match ([regex]::Escape("'-C', '$worktree'"))) $r.Log
$after = [IO.File]::ReadAllText((Join-Path $investigation 'investigation.json')) | ConvertFrom-Json
Assert-Test "$case`: the investigation is handed to the work" ($after.handedTo.folder -eq $workFolder) ''
$taskText = Get-Content -Raw -LiteralPath (Join-Path $workFolder 'Task.md')
Assert-Test "$case`: the statement names the investigation" ($taskText -match '## Расследование' -and $taskText.Contains($investigation)) $taskText
$prompt = Get-Content -Raw -LiteralPath (Join-Path $workFolder 'Prompt_Claude.md')
Assert-Test "$case`: the whole template with the handoff" ($prompt -match 'Реализуй задачу' -and $prompt -match 'Ты продолжаешь сессию расследования' -and $prompt.Contains($worktree)) $prompt
$settings = Get-Content -Raw -LiteralPath (Join-Path $workFolder 'claude-settings.json') | ConvertFrom-Json
Assert-Test "$case`: the settings have the guard and the stop hook" ($settings.hooks.PreToolUse[0].matcher -eq 'Edit|Write|MultiEdit|NotebookEdit' -and $settings.hooks.Stop) ''
Assert-Test "$case`: Impl takes the task, and holds the lock of the task" ($r.Log -match "TakeTask $implTask Impl lock=True") $r.Log
Assert-Test "$case`: the start files of the panes" ((Get-ImplStartFiles 'impl-*.left').Count -eq 1 -and (Get-ImplStartFiles 'impl-*.left.session').Count -eq 1) ''
Get-ImplStartFiles 'impl-*' | Remove-Item

# The same task again: the work continues (the branch has the mark of the workflow), with a new Codex session, because
# Codex did not call a step of the work yet. Without -Continue, Impl goes on while another tab holds the lock file of
# the task.
$lock = [IO.File]::Open((Join-Path $folders.Tmp "impl-task-$implTask.lock"), 'OpenOrCreate', 'ReadWrite', 'None')
try {
	$r = Invoke-Impl @('y')
} finally {
	$lock.Dispose()
}
Assert-Test "$case`: without -Continue, no stop while another tab holds the lock" ($r.Code -eq 0 -and $r.Text -notmatch 'Another tab runs') $r.Text
$impl2 = Get-Content -Raw -LiteralPath (Join-Path $workFolder 'impl.json') | ConvertFrom-Json
Assert-Test "$case`: the second run continues the same work" ($r.Code -eq 0 -and $impl2.round -eq 1 -and @($impl2.resumedAt).Count -eq 1) $r.Text
Assert-Questions "$case`: the second run asks only whether to continue the work" $r.Text @("Continue the work ""Capture_Codex_skill_usage"" (round 1, implement) in $($worktree)? => y")
Assert-Test "$case`: Claude resumes the same session" ($r.Log -match "'--resume', '$($state.sessions.Claude)'" -and $impl2.sessions.Claude -eq $state.sessions.Claude) $r.Log
Assert-Test "$case`: a new Codex session in the worktree" ($r.Log -cmatch "(?m)^CodexSession $([regex]::Escape($worktree)) \| .* \| fork= \| id=$([regex]::Escape($impl2.sessions.Codex))$" -and $impl2.sessions.Codex -ne $state.sessions.Codex) $r.Log
$settings = Get-Content -Raw -LiteralPath (Join-Path $workFolder 'claude-settings.json') | ConvertFrom-Json
Assert-Test "$case`: the guard stays" ([bool]$settings.hooks.PreToolUse) ''
Assert-Test "$case`: Claude gets the prompt to continue" ([IO.File]::ReadAllText((Get-ImplStartFiles 'impl-*.right' | Select-Object -First 1).FullName) -match 'Продолжаем работу') ''
Get-ImplStartFiles 'impl-*' | Remove-Item

# -Continue: the work continues without the question.
$r = Invoke-Impl @() @('-Continue')
$impl3 = Get-Content -Raw -LiteralPath (Join-Path $workFolder 'impl.json') | ConvertFrom-Json
Assert-Questions "$case`: -Continue asks nothing" $r.Text @()
Assert-Test "$case`: -Continue continues the same work" ($r.Code -eq 0 -and $impl3.round -eq 1 -and @($impl3.resumedAt).Count -eq 2 -and $r.Text.Contains("Continue the work ""Capture_Codex_skill_usage"" (round 1, implement) in $($worktree)? Yes (-Continue).")) $r.Text
Get-ImplStartFiles 'impl-*' | Remove-Item
# Another tab of Impl for the task holds the lock file of the task: -Continue stops before TakeTask.
$lock = [IO.File]::Open((Join-Path $folders.Tmp "impl-task-$implTask.lock"), 'OpenOrCreate', 'ReadWrite', 'None')
try {
	$r = Invoke-Impl @() @('-Continue')
} finally {
	$lock.Dispose()
}
Assert-Test "$case`: -Continue stops while another tab runs Impl for the task" ($r.Code -eq 1 -and $r.Text -match 'Another tab runs Impl for this task: continue there, or close that tab and start again\.' -and $r.Log -notmatch 'TakeTask') ($r.Text + $r.Log)
Get-ImplStartFiles 'impl-*' | Remove-Item

# -Continue -Fresh: the work continues in new sessions.
$r = Invoke-Impl @() @('-Continue', '-Fresh')
$impl4 = Get-Content -Raw -LiteralPath (Join-Path $workFolder 'impl.json') | ConvertFrom-Json
Assert-Questions "$case`: -Continue -Fresh asks nothing" $r.Text @()
Assert-Test "$case`: -Continue -Fresh continues the same work in new sessions" ($r.Code -eq 0 -and $impl4.round -eq 1 -and $impl4.sessions.Claude -ne $impl3.sessions.Claude -and $r.Log -match "'--session-id', '$($impl4.sessions.Claude)'" -and $r.Text -match 'you gave -Fresh') ($r.Text + $r.Log)
Get-ImplStartFiles 'impl-*' | Remove-Item

# A new task of the workflow with -Continue: round 1 is not finished, so the task joins it without the question.
$nextTask = '0d0d0d0d-1111-2222-3333-444444444444'
Set-TestTask -Key $nextTask -Url "https://ediprod/ProcessTaskForJob/$nextTask" -Type 'CDF' -Title 'Fixes after the review' -Sequence 120 -Status 'ASN'
$r = Invoke-TabWrapper $implWrapper @('-Task', $nextTask, '-NoDispatcher', '-NoLogin', '-Continue') @()
$impl6 = Get-Content -Raw -LiteralPath (Join-Path $workFolder 'impl.json') | ConvertFrom-Json
Assert-Questions "$case`: -Continue for a new task asks nothing" $r.Text @()
Assert-Test "$case`: the new task joins round 1" ($r.Code -eq 0 -and $impl6.round -eq 1 -and @($impl6.tasks | ForEach-Object key) -contains $nextTask -and $r.Text -match 'Round 1 is not finished \(implement\): the task CDF Fixes after the review joins it \(-Continue\)\. -NewRound starts round 2\.') ($r.Text + $r.Log)
Get-ImplStartFiles 'impl-*' | Remove-Item
Set-TestTask -Key $implTask -Url "https://ediprod/ProcessTaskForJob/$implTask" -Type 'CDF' -Title 'Test Driven Development' -Sequence 110 -Status 'ASN'

# -Continue -NewRound: the work continues without the question, in round 2, also when round 1 is not finished.
$r = Invoke-Impl @('n') @('-Continue', '-NewRound')
$impl7 = Get-Content -Raw -LiteralPath (Join-Path $workFolder 'impl.json') | ConvertFrom-Json
Assert-Questions "$case`: -Continue -NewRound asks only about the statement" $r.Text @('Add to the statement from the task in the editor? => n')
Assert-Test "$case`: -Continue -NewRound continues the work in round 2" ($r.Code -eq 0 -and $impl7.round -eq 2 -and $r.Text.Contains("Continue the work ""Capture_Codex_skill_usage"" (round 1, implement) in $($worktree)? Yes (-Continue).") -and $r.Text -match 'Round 2 of the work\.') ($r.Text + $r.Log)
Get-ImplStartFiles 'impl-*' | Remove-Item

# A new work of the workflow with -Continue -Fresh: the branch of the workflow without the question, and new sessions
# with the files of the investigation, not its sessions.
$state = Read-Investigation -AsHashtable
$state.handedTo = $null
Save-Investigation $state
Move-Item -LiteralPath $workFolder -Destination (Join-Path $root 'impl-work-old')
$r = Invoke-Impl @('n') @('-Continue', '-Fresh')
$impl5 = if (Test-Path -LiteralPath (Join-Path $workFolder 'impl.json')) { Get-Content -Raw -LiteralPath (Join-Path $workFolder 'impl.json') | ConvertFrom-Json }
$after = Read-Investigation
Assert-Questions "$case`: a new work with -Continue -Fresh asks only about the editor" $r.Text @('Add to the statement from the task in the editor? => n')
Assert-Test "$case`: the branch of the workflow continues without the question" ($r.Text.Contains("Continue the branch AEM/WI01152957-Capture in $($worktree)? Yes (-Continue).")) $r.Text
Assert-Test "$case`: -Fresh gives a new work new sessions, not those of the investigation" ($r.Code -eq 0 -and $impl5 -and $impl5.sessions.Claude -ne $state.sessions.Claude -and $impl5.sessions.Codex -ne $state.sessions.Codex -and -not $impl5.investigation.sessions -and -not $after.handedTo -and $r.Text -match 'get the files of the investigation: you gave -Fresh' -and $r.Log -match "'--session-id', '$($impl5.sessions.Claude)'") ($r.Text + $r.Log)
Assert-Test "$case`: the statement of the new work names the investigation" ((Get-Content -Raw -LiteralPath (Join-Path $workFolder 'Task.md')) -match '## Расследование') ''
Get-ImplStartFiles 'impl-*' | Remove-Item

# A design work does not count as the work of a coding task: -Continue does not continue it, and nothing asks about it.
# Impl tells it, and the list of the works has a new work as the default; the answer 1 takes the design work.
$implState = Get-Content -Raw -LiteralPath (Join-Path $workFolder 'impl.json') | ConvertFrom-Json -AsHashtable -DateKind String
$implState.kind = 'design'
[IO.File]::WriteAllText((Join-Path $workFolder 'impl.json'), (ConvertTo-Json $implState -Depth 20))
$r = Invoke-Impl @('1') @('-Continue') $implPromptWrapper
Assert-Questions "$case`: a work of another kind gets no yes-or-no question" $r.Text @()
Assert-Test "$case`: a work of another kind gets the notice, and the default of the list is a new work" ($r.Code -eq 0 -and $r.Text -match 'The work "Capture_Codex_skill_usage" has the workflow of the task, but the task needs an implementation: Impl does not propose it\.' -and $r.Text -notmatch 'Yes \(-Continue\)' -and $r.Text -match '(?m)^\s+(\d+)\. New work' -and $r.Text -match "Prompt: Work \[$($Matches[1])\]" -and $r.Text -notmatch 'Prompt: Work \[1\]') $r.Text
Get-ImplStartFiles 'impl-*' | Remove-Item

# Two implementations have the workflow, so no single work has it, and the dispatcher runs. Its stub chooses the design
# work, so the rules of Impl give the default: the first implementation. The stop after the prompt of the list ends the
# run. The implementations are copies of the work with other branches, in scratch folders as their worktrees.
$implCopies = foreach ($name in 'Impl_one', 'Impl_two') {
	$copyFolder = Join-Path $jobFolder "Impl\$name"
	Copy-Item -LiteralPath $workFolder -Destination $copyFolder -Recurse
	$copyState = Get-Content -Raw -LiteralPath (Join-Path $copyFolder 'impl.json') | ConvertFrom-Json -AsHashtable -DateKind String
	$copyState.kind = 'impl'
	$copyState.branch = "AEM/$name"
	$copyState.worktree = (New-Item -ItemType Directory -Force (Join-Path $root "wt-$name")).FullName
	[IO.File]::WriteAllText((Join-Path $copyFolder 'impl.json'), (ConvertTo-Json $copyState -Depth 20))
	$copyFolder
}
$dispatchWrapper = Join-Path $root 'impl-dispatch-wrapper.ps1'
Write-TabWrapper $dispatchWrapper 'scripts\Impl.ps1' ($implStubs + "`n" + @'
function global:Read-TestAnswer { param([string]$Prompt) Write-Host "Prompt: $Prompt"; throw 'test: the prompt is shown.' }
Set-Alias Read-AgentAnswer Read-TestAnswer -Scope Global
function global:Invoke-TestWorkDispatcher {
	param([object]$Task, [object[]]$Candidates, [object[]]$Clones, [string]$Kind, [string]$JobFolder)
	$design = @($Candidates | Where-Object { $_.Record -and $_.Record.State.kind -eq 'design' -and $_.Worktree })[0]
	[pscustomobject]@{ Candidate = $design; CandidateReason = 'its work has this workflow'; Repositories = @(); Summary = 'the branch of the workflow'; Folder = $null; Code = 0 }
}
Set-Alias Invoke-WorkDispatcher Invoke-TestWorkDispatcher -Scope Global
'@)
$r = Invoke-TabWrapper $dispatchWrapper @('-Task', $implTask, '-NoLogin', '-Continue') @()
$implItem = if ($r.Text -match '(?m)^\s+(\d+)\. \S+  AEM/Impl_one  ') { $Matches[1] }
Assert-Test "$case`: the choice of the dispatcher of another kind gets a notice, and the rules give the default: the first implementation" ($r.Text -match 'Codex chose a work of another kind, Capture_Codex_skill_usage: Impl proposes the default by its rules\.' -and $implItem -and $r.Text -match "Prompt: Work \[$implItem\]" -and $r.Text -match 'test: the prompt is shown') $r.Text
Get-ImplStartFiles 'impl-*' | Remove-Item

# The design work and one implementation have the workflow: Impl continues the implementation without the question and
# without the dispatcher. Its worktree is a worktree of the scratch clone.
Remove-Item -LiteralPath $implCopies[1] -Recurse -Force
$oneWorktree = Join-Path $root 'wt-Impl_one'
$null = Invoke-TestGit -C $clone worktree add -q -b AEM/Impl_one $oneWorktree
$r = Invoke-TabWrapper $dispatchWrapper @('-Task', $implTask, '-NoLogin', '-Continue') @()
Assert-Test "$case`: with a design work of the workflow, -Continue continues the one implementation" ($r.Code -eq 0 -and $r.Text.Contains("Continue the work ""Impl_one"" (round 1, implement) in $($oneWorktree)? Yes (-Continue).") -and $r.Text -notmatch 'Codex chose|test: the prompt') ($r.Text + $r.Log)
$implCopies[0] | Remove-Item -Recurse -Force
Get-ImplStartFiles 'impl-*' | Remove-Item

# A new work in a repository without a clone: the dispatcher proposes it, and Enter clones it into the folder of its
# owner in githubBase. The stub of the clone clones the scratch origin. Only the design work has the workflow, so the
# dispatcher runs.
$null = Invoke-TestGit -C $clone worktree remove --force $oneWorktree
$null = Invoke-TestGit -C $clone branch -q -D AEM/Impl_one
$env:INV_E2E_ORIGIN = $origin
$cloneWrapper = Join-Path $root 'impl-clone-wrapper.ps1'
Write-TabWrapper $cloneWrapper 'scripts\Impl.ps1' ($implStubs + "`n" + @'
function global:Read-TestAnswer { param([string]$Prompt) Write-Host "Prompt: $Prompt"; "$(Read-Host $Prompt)".Trim() }
Set-Alias Read-AgentAnswer Read-TestAnswer -Scope Global
function global:Invoke-TestWorkDispatcher {
	param([object]$Task, [object[]]$Candidates, [object[]]$Clones, [string]$Kind, [string]$JobFolder)
	$item = New-GitHubRepositoryItem 'WiseTechGlobal/NewRepo' 'The code of the task'
	[pscustomobject]@{ Candidate = $null; CandidateReason = 'a new work'; Repositories = @([pscustomobject]@{ Name = $item.Name; Reason = 'its code'; Clone = $item }); Summary = 'A new work in NewRepo.'; Folder = $null; Code = 0 }
}
Set-Alias Invoke-WorkDispatcher Invoke-TestWorkDispatcher -Scope Global
function global:Invoke-TestClone {
	param([string]$Owner, [string]$Name)
	Write-TestLog "Clone $Owner/$Name"
	$path = Join-Path (Join-Path (Get-PathsConfig).githubBase $Owner) $Name
	$null = & git clone -q $env:INV_E2E_ORIGIN $path 2>&1
	$path
}
Set-Alias Invoke-InvestigationClone Invoke-TestClone -Scope Global
'@)
$newClone = Join-Path $root 'GitHub\WiseTechGlobal\NewRepo'
# The answers: the default work (a new work), no earlier work, the default repository, the default branch, and no
# addition in the editor.
$r = Invoke-TabWrapper $cloneWrapper @('-Task', $implTask, '-NoLogin') @('', '', '', '', 'n')
$newWork = @(Get-ChildItem -Path (Join-Path $jobFolder 'Impl\*\impl.json') -File | ForEach-Object { [IO.File]::ReadAllText($_.FullName) | ConvertFrom-Json } | Where-Object { $_.repository -eq 'WiseTechGlobal/NewRepo' })[0]
Assert-Test "$case`: the repository of the dispatcher without a clone is the default, and Enter clones it" ($r.Code -eq 0 -and $r.Text.Contains("Codex proposes WiseTechGlobal/NewRepo, which has no clone: Enter clones it into $newClone.") -and $r.Text -match 'Prompt: Repository \[1\]' -and $r.Log -match '(?m)^Clone WiseTechGlobal/NewRepo$' -and (Test-Path -LiteralPath (Join-Path $newClone '.git'))) ($r.Text + $r.Log)
Assert-Test "$case`: the new work has its branch in a worktree of the new clone" ($newWork -and $newWork.worktree -and (Test-Path -LiteralPath $newWork.worktree) -and [IO.Path]::GetFullPath((Invoke-TestGit -C $newWork.worktree rev-parse --git-common-dir).Trim()).StartsWith($newClone, [StringComparison]::OrdinalIgnoreCase)) ($newWork | ConvertTo-Json -Depth 2 -Compress)
Assert-Questions "$case`: the yes-or-no question of the new work: the editor" $r.Text @('Add to the statement from the task in the editor? => n')
Get-ImplStartFiles 'impl-*' | Remove-Item

Complete-Test
