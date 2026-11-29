# Investigate.ps1 and the handoff of an investigation to Impl, in four parts that run in this order:
#   A. Common\ImplStep.ps1 and Common\ImplHook.ps1 in an ordinary work without an investigation: the checkpoints, the
#      remarks of Codex through the hook, the reply of Claude, two clean passes of two reviewers, and no guard.
#   B. Investigate -Task: a new investigation of one of three coding workflows, a continuation in new sessions, a resume
#      of the sessions, a new round after the publish, and forks of the sessions after a work of Impl took them.
#   C. The functions of Common\Investigations.ps1 for Impl, with the investigation of part B, and the guard of ImplHook in
#      a work after an investigation. This part loads Common\common.ps1 of the copy and the barrier into the test.
#   D. Impl -Task for the workflow of the investigation: a new work in a worktree of a scratch clone continues the
#      sessions of the investigation, and a second run continues the work.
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
function global:Invoke-TestTakeTask { param([string]$TaskId, [string]$Program) Write-TestLog "TakeTask $TaskId $Program" }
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
Assert-Test "$case`: it takes the task" ($r.Log -match "TakeTask $task Investigate") $r.Log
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

# It continues: no session files yet, so new sessions get the files of the investigation.
$r = Invoke-Investigate @('-Task', $task, '-NoLogin')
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
Write-TabWrapper $implWrapper 'scripts\Impl.ps1' @'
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
function Invoke-Impl { param([string[]]$Answers) Invoke-TabWrapper $implWrapper @('-Task', $implTask, '-NoDispatcher', '-NoLogin') $Answers }
function Get-ImplStartFiles { param([string]$Filter) @(Get-ChildItem -LiteralPath $folders.Tmp -Filter $Filter -File) }

# The answers: the work 1 (the branch of the job), no addition in the editor, no plan.
$r = Invoke-Impl @('1', 'n', 'n')
Assert-Test "$case`: a new work ends with exit 0" ($r.Code -eq 0) $r.Text
Assert-Questions "$case`: the yes-or-no questions of a new work: the editor and the plan" $r.Text @('Add to the statement from the task in the editor? => n', 'Plan first? => n')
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
Assert-Test "$case`: Impl takes the task" ($r.Log -match "TakeTask $implTask Impl") $r.Log
Assert-Test "$case`: the start files of the panes" ((Get-ImplStartFiles 'impl-*.left').Count -eq 1 -and (Get-ImplStartFiles 'impl-*.left.session').Count -eq 1) ''
Get-ImplStartFiles 'impl-*' | Remove-Item

# The same task again: the work continues (the branch has the mark of the workflow), with a new Codex session, because
# Codex did not call a step of the work yet.
$r = Invoke-Impl @('y')
$impl2 = Get-Content -Raw -LiteralPath (Join-Path $workFolder 'impl.json') | ConvertFrom-Json
Assert-Test "$case`: the second run continues the same work" ($r.Code -eq 0 -and $impl2.round -eq 1 -and @($impl2.resumedAt).Count -eq 1) $r.Text
Assert-Questions "$case`: the second run asks only whether to continue the work" $r.Text @("Continue the work ""Capture_Codex_skill_usage"" (round 1, implement) in $($worktree)? => y")
Assert-Test "$case`: Claude resumes the same session" ($r.Log -match "'--resume', '$($state.sessions.Claude)'" -and $impl2.sessions.Claude -eq $state.sessions.Claude) $r.Log
Assert-Test "$case`: a new Codex session in the worktree" ($r.Log -cmatch "(?m)^CodexSession $([regex]::Escape($worktree)) \| .* \| fork= \| id=$([regex]::Escape($impl2.sessions.Codex))$" -and $impl2.sessions.Codex -ne $state.sessions.Codex) $r.Log
$settings = Get-Content -Raw -LiteralPath (Join-Path $workFolder 'claude-settings.json') | ConvertFrom-Json
Assert-Test "$case`: the guard stays" ([bool]$settings.hooks.PreToolUse) ''
Assert-Test "$case`: Claude gets the prompt to continue" ([IO.File]::ReadAllText((Get-ImplStartFiles 'impl-*.right' | Select-Object -First 1).FullName) -match 'Продолжаем работу') ''
Get-ImplStartFiles 'impl-*' | Remove-Item

Complete-Test
