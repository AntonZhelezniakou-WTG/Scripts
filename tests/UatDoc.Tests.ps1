# UatDoc.ps1 and Common\UatPublish.ps1. UatDoc: a new document with a work of Impl (the fork of the Codex session of the
# development, the short copies of the Claude sessions, the prompt, and uat.json), a document that continues in its
# session, a published document (only the result, and -Update), a changed document after its publish, a task without a
# work, another run of the task, and a task that is not a key. -TestPlan: the plan of the manual tests in the session of
# the document, also of a state without sessions.prompts, its short prompt, a plan that exists, its note in the prompt of
# the document, a published document, -Update, and a plan before the document in a new session. The tab of Windows
# Terminal: the division with the title and the color, the pane of Codex with the session and its message, the rows of the
# top pane, a division that fails, a problem after the division, and the run after a run that stopped before Codex got
# its message; without a terminal, the same rows before Codex in the console. UatPublish: no folder, no document, -WhatIf, a full run (the upload, the link in the notes of the task and of
# the open CBF task, the completion with the standard estimate less one minute, and the phase), a second run, a changed
# document (an update), a problem in the middle and the run after it, and a task without a standard estimate.
# A scratch copy of the scripts, and two wrapper scripts with the barrier and global aliases: for UatDoc, the terminal and
# the division of the tab (only with UAT_TERMINAL), the ediProd session and Read-WorkTask, TakeTask, GetContext, the Codex
# session, the upload folder, the open sessions, and Codex itself, which only records its arguments; for UatPublish, the
# ediProd reads and changes and the edi CLI, which work on a scratch state file (UAT_WORLD) and record each change in its
# log. The pane of Codex does not run.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'UatDoc'
$environment = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
Remove-Item -LiteralPath env:WT_SESSION -ErrorAction SilentlyContinue

$job = 'WI01234567'
$jobKey = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
$workflow = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
$otherWorkflow = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc'
$task = '11111111-1111-4111-8111-111111111111'
$cbf = '22222222-2222-4222-8222-222222222222'
$closedCbf = '33333333-3333-4333-8333-333333333333'
$cbc = '44444444-4444-4444-8444-444444444444'
$otherTask = '55555555-5555-4555-8555-555555555555'
$devClaude = '66666666-6666-4666-8666-666666666666'
$devCodex = '77777777-7777-4777-8777-777777777777'
$jobLink = "https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/WorkItem/$($jobKey)?lang=en-gb"
$pullRequest = 'https://github.com/WiseTechGlobal/Test/pull/7'
$env:UAT_LOG = Join-Path $root 'log.txt'
$env:UAT_TASK = Join-Path $root 'task.json'
$env:UAT_WORLD = Join-Path $root 'world.json'
$env:UAT_DOWNLOADS = Join-Path $root 'downloads'
$env:UAT_CONTEXT = Join-Path $root 'ctx\Context'
$env:UAT_OPEN = ''
$env:UAT_TERMINAL = ''
$env:UAT_TAB_CODE = ''
$null = New-Item -ItemType Directory -Force $env:UAT_CONTEXT
[IO.File]::WriteAllText((Join-Path $env:UAT_CONTEXT 'WI_Description.md'), "The description.`n")

# ---- The wrapper of UatDoc ----

$docWrapper = Join-Path $root 'doc-wrapper.ps1'
$docStubs = @'
$ErrorActionPreference = 'Stop'
function global:Write-TestLog { param([string]$Text) Add-Content -LiteralPath $env:UAT_LOG -Value $Text -Encoding utf8 }
# The terminal: only with UAT_TERMINAL. The division of the tab records its arguments, and UAT_TAB_CODE is its exit code.
function global:Get-TestTerminal { if ($env:UAT_TERMINAL) { 'C:\test\wt.exe' } }
function global:Invoke-TestOwnTab { param([string]$Terminal, [string]$Title, [string[]]$Arguments, [string]$Name, [scriptblock]$Waiting) Write-TestLog "Tab $Title :: $(ConvertTo-Json -InputObject @($Arguments) -Compress)"; [pscustomobject]@{ Code = [int]$env:UAT_TAB_CODE; Output = @('test refusal') } }
function global:Open-TestSession { param([string]$Command, [switch]$NoLogin) [pscustomobject]@{ Test = $true } }
function global:Close-TestSession { param([object]$Session) }
function global:Read-TestTask { param([object]$Session, [string]$TaskId) Write-TestLog "ReadTask $TaskId"; [IO.File]::ReadAllText($env:UAT_TASK) | ConvertFrom-Json }
function global:Invoke-TestTakeTask { param([string]$TaskId, [string]$Program) Write-TestLog "TakeTask $TaskId $Program" }
function global:Start-TestBackground {
	param([string]$Script, [string[]]$Arguments)
	Write-TestLog "Background $Script $($Arguments -join ' ')"
	$base = Join-Path ([IO.Path]::GetTempPath()) "agent-$([guid]::NewGuid().ToString('N'))"
	$process = Start-Process (Get-Process -Id $PID).Path -ArgumentList '-NoProfile', '-Command', "Write-Output '$env:UAT_CONTEXT'" -RedirectStandardOutput "$base.out" -RedirectStandardError "$base.err" -NoNewWindow -PassThru
	$null = $process.Handle
	[pscustomobject]@{ Process = $process; Output = "$base.out"; Errors = "$base.err" }
}
# A new Codex session gets its file, so that a later run finds it.
function global:New-TestCodexSession {
	param([string]$Directory, [string]$Name, [string]$ForkFrom)
	$id = [guid]::NewGuid().ToString()
	Write-TestLog "CodexSession $Directory | $Name | $ForkFrom | $id"
	[IO.File]::WriteAllText((Join-Path $env:CODEX_HOME "sessions\rollout-2026-12-02T00-00-00-$id.jsonl"), "{}`n")
	[pscustomobject]@{ id = $id; forked = [bool]$ForkFrom; error = $null }
}
function global:Get-TestUploadFolder { param([string]$Job) $folder = Join-Path $env:UAT_DOWNLOADS $Job; $null = New-Item -ItemType Directory -Force $folder; $folder }
function global:Get-TestOpenSessions { param([string[]]$Ids) @($Ids | Where-Object { $_ -and $env:UAT_OPEN -and $env:UAT_OPEN.Contains($_) }) }
# Codex: without a terminal, UatDoc runs it in a statement of the script, so a function named codex takes its place.
function global:codex { Write-TestLog "Codex $(ConvertTo-Json -InputObject @($args) -Compress)" }
Set-Alias Get-TerminalProgram Get-TestTerminal -Scope Global
Set-Alias Invoke-OwnTabCommand Invoke-TestOwnTab -Scope Global
Set-Alias Open-PaveTaskSession Open-TestSession -Scope Global
Set-Alias Close-GlowSession Close-TestSession -Scope Global
Set-Alias Read-WorkTask Read-TestTask -Scope Global
Set-Alias Invoke-AgentTakeTask Invoke-TestTakeTask -Scope Global
Set-Alias Start-AgentBackground Start-TestBackground -Scope Global
Set-Alias New-AgentCodexSession New-TestCodexSession -Scope Global
Set-Alias Get-InvestigationUploadFolder Get-TestUploadFolder -Scope Global
Set-Alias Get-OpenAgentSessions Get-TestOpenSessions -Scope Global
'@
Set-Content -LiteralPath $docWrapper -Encoding utf8 -Value (@(". '$($testBarrier.Replace("'", "''"))'", $docStubs, "& (Join-Path `$PSScriptRoot 'scripts\UatDoc.ps1') @args", 'exit $LASTEXITCODE') -join "`n")

# ---- The wrapper of UatPublish ----

$publishWrapper = Join-Path $root 'publish-wrapper.ps1'
$publishStubs = @'
$ErrorActionPreference = 'Stop'
function global:Read-TestWorld { [IO.File]::ReadAllText($env:UAT_WORLD) | ConvertFrom-Json -AsHashtable }
function global:Save-TestWorld { param($World) [IO.File]::WriteAllText($env:UAT_WORLD, (ConvertTo-Json -InputObject $World -Depth 8)) }
function global:Add-TestChange { param($World, [string]$Line) $World.log = @($World.log) + $Line }
function global:Open-TestSession { param([string]$Command, [switch]$NoLogin) [pscustomobject]@{ Test = $true } }
function global:Close-TestSession { param([object]$Session) }
function global:ConvertTo-TestTask {
	param([string]$Key, $Task)
	[pscustomobject]@{ P9_PK = $Key; P9_Sequence = $Task.seq; P9_Type = $Task.type; P9_Status = $Task.status; P9_Description = $Task.desc; P9_GS_NKAssignedStaffMember = $Task.staff; P9_SystemCreateTimeUtc = '2026-12-01T00:00:00Z'; P9_FH_ProcessHeader = $Task.workflow; P9_ParentID = $env:UAT_JOB_KEY }
}
function global:Get-TestReviewTask { param($Session, [string]$TaskId) $t = (Read-TestWorld).tasks[$TaskId]; if ($t) { ConvertTo-TestTask $TaskId $t } }
function global:Get-TestWorkflowTasks {
	param($Session, [string]$WorkflowId)
	$w = Read-TestWorld
	@(foreach ($key in @($w.tasks.Keys)) { if ($w.tasks[$key].workflow -eq $WorkflowId) { ConvertTo-TestTask $key $w.tasks[$key] } }) | Sort-Object { [int]$_.P9_Sequence }
}
# The eDocs of the job, the tasks of the workflow with their estimates, and the completion check.
function global:Invoke-TestGlow {
	param($Session, [string]$Method, [string]$Path, [string]$Body, [string]$What)
	$w = Read-TestWorld
	if ($Method -eq 'GET' -and $Path -eq "/api/documents/eDocs/IWorkItem/$($env:UAT_JOB_KEY)/details?includeDeleted=false") {
		$w.edocReads = [int]$w.edocReads + 1
		Save-TestWorld $w
		return , @($w.edocs | Where-Object { -not $_.hidden } | ForEach-Object { [pscustomobject]$_ })
	}
	if ($Method -eq 'GET' -and $Path -match '^/pave/workflows/([^/]+)/tasks$') {
		$workflow = $Matches[1]
		return , @(foreach ($key in @($w.tasks.Keys)) { if ($w.tasks[$key].workflow -eq $workflow) { [pscustomobject]@{ taskId = $key; standardEstimateInMinutes = $w.tasks[$key].std } } })
	}
	if ($Method -eq 'GET' -and $Path -match '^/cw1api/pave/tasks/([^/]+)/complete/pre-check$') {
		return [pscustomobject]@{ isContainmentBarrierAnswerRequired = $false; actualDurationInMinutes = 5; isActualDurationRequired = $true }
	}
	throw "test: unexpected request $Method $Path"
}
function global:Invoke-TestPaveChange {
	param($Session, [string]$Path, [object]$Body, [string]$What, [string]$Method = 'POST')
	$w = Read-TestWorld
	if ($Method -eq 'POST' -and $Path -match '^/cw1api/pave/tasks/([^/]+)/complete$') {
		Add-TestChange $w "complete $($Matches[1]) $(ConvertTo-Json -InputObject $Body -Compress)"
		$w.tasks[$Matches[1]].status = 'CLS'
		Save-TestWorld $w
		return
	}
	throw "test: unexpected change $Method $Path"
}
function global:Read-TestNotes {
	param($Session, [string]$TaskId, [string]$NotFound, [string]$Command)
	$t = (Read-TestWorld).tasks[$TaskId]
	if (-not $t) { throw $NotFound }
	[string]$t.notes
}
# The edi CLI: file upload, which adds an eDoc with a new key, and task notes append, which puts the block before the
# notes of the task.
function global:Invoke-TestEdi {
	param([string[]]$Arguments, [int]$TimeoutSeconds)
	$w = Read-TestWorld
	if ($Arguments.Count -eq 8 -and ($Arguments[0..1] -join ' ') -eq 'file upload' -and $Arguments[4] -eq '--type' -and $Arguments[6] -eq '--description') {
		# edi.exe gets the path of Windows of a file of WSL: \\wsl.localhost\Test\tmp\...
		$path = $Arguments[3] -replace '^\\\\wsl\.localhost\\Test' -replace '\\', [IO.Path]::DirectorySeparatorChar
		if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return [pscustomobject]@{ Code = 1; Output = ''; Error = "Error: no file $path" } }
		Add-TestChange $w "upload $($Arguments[2]) $(Split-Path $path -Leaf) $($Arguments[5]) $($Arguments[7]) :: $([IO.File]::ReadAllText($path).Trim())"
		$w.edocs = @($w.edocs) + @{ Id = [guid]::NewGuid().ToString().ToUpperInvariant(); FileName = $(if ($w.renameUploads) { 'Renamed by ediProd' } else { [IO.Path]::GetFileNameWithoutExtension($path) }); hidden = [bool]$w.hideUploads; DataType = [IO.Path]::GetExtension($path).TrimStart('.').ToUpperInvariant(); DocumentTypeCode = $Arguments[5]; IsDeleted = $false; DateAdded = (Get-Date).ToUniversalTime().ToString('o') }
		Save-TestWorld $w
		return [pscustomobject]@{ Code = 0; Output = '{"uploaded":true}'; Error = '' }
	}
	if ($Arguments.Count -eq 6 -and ($Arguments[0..2] -join ' ') -eq 'task notes append' -and $Arguments[4] -eq '--content') {
		$id = $Arguments[3]
		if ($w.failNotes -eq $id) { return [pscustomobject]@{ Code = 1; Output = ''; Error = 'Error: test refusal of the notes' } }
		Add-TestChange $w "notes $id $($Arguments[5])"
		$w.tasks[$id].notes = "$($Arguments[5])$($w.tasks[$id].notes)"
		Save-TestWorld $w
		return [pscustomobject]@{ Code = 0; Output = 'Prepended notes.'; Error = '' }
	}
	throw "test: unexpected edi $($Arguments -join ' ')"
}
function global:Invoke-TestEdiChecked {
	param([string[]]$Arguments, [string]$What)
	$result = Invoke-TestEdi $Arguments
	if ($result.Code) { throw "edi could not $What (exit code $($result.Code)): $($result.Error)" }
	$result.Output
}
Set-Alias Open-PaveTaskSession Open-TestSession -Scope Global
Set-Alias Close-GlowSession Close-TestSession -Scope Global
Set-Alias Get-PaveReviewTask Get-TestReviewTask -Scope Global
Set-Alias Get-PaveWorkflowTasks Get-TestWorkflowTasks -Scope Global
Set-Alias Invoke-Glow Invoke-TestGlow -Scope Global
Set-Alias Invoke-PaveChange Invoke-TestPaveChange -Scope Global
Set-Alias Read-PaveTaskNotes Read-TestNotes -Scope Global
Set-Alias Invoke-EdiCli Invoke-TestEdi -Scope Global
Set-Alias Invoke-EdiCliChecked Invoke-TestEdiChecked -Scope Global
'@
Set-Content -LiteralPath $publishWrapper -Encoding utf8 -Value (@(". '$($testBarrier.Replace("'", "''"))'", $publishStubs, "& (Join-Path `$PSScriptRoot 'scripts\Common\UatPublish.ps1') @args", 'exit $LASTEXITCODE') -join "`n")
$env:UAT_JOB_KEY = $jobKey

# ---- The data of UatDoc ----

$jobFolder = Join-Path $environment.Tmp "ediProd.WIs\$($job)_Test_job"
$worktree = Join-Path $root 'wt\Test\AEM_WI01234567-Sort'
$null = New-Item -ItemType Directory -Force $worktree
$workFolder = Join-Path $jobFolder 'Impl\Sort_the_build_definitions'
$null = New-Item -ItemType Directory -Force $workFolder
$work = [ordered]@{
	schemaVersion = 1; kind = 'impl'; title = "$job — Sort the build definitions"; job = $job; workflows = @([ordered]@{ key = $workflow; title = 'Sort the build definitions' })
	worktree = $worktree; branch = 'AEM/WI01234567-Sort'; base = 'abc1234'; pullRequest = $pullRequest; moreRepositories = @(); sessions = [ordered]@{ Claude = $devClaude; Codex = $devCodex }
}
[IO.File]::WriteAllText((Join-Path $workFolder 'impl.json'), (ConvertTo-Json -InputObject $work -Depth 5))
[IO.File]::WriteAllText((Join-Path $environment.Codex "sessions\rollout-2026-11-30T00-00-00-$devCodex.jsonl"), "{}`n")
# The Claude session of the work: a prompt, a message of Claude with a change of a file, the answer of the tool, a
# message of a subagent, and a message of the system; and a short session that tells nothing.
$project = Get-TestClaudeProjectFolder $environment.Claude $worktree
$null = New-Item -ItemType Directory -Force $project
$sessionLines = @(
	(ConvertTo-Json -Compress -Depth 8 @{ type = 'user'; timestamp = '2026-11-30T10:00:00Z'; message = @{ role = 'user'; content = 'Implement the sort of the build definitions.' } })
	(ConvertTo-Json -Compress -Depth 8 @{ type = 'assistant'; timestamp = '2026-11-30T10:01:00Z'; message = @{ role = 'assistant'; content = @(@{ type = 'text'; text = 'I sort them by name, not by date: the user asked for it.' }, @{ type = 'tool_use'; name = 'Edit'; input = @{ file_path = 'D:\wt\Sorter.cs'; old_string = 'a'; new_string = 'b' } }) } })
	(ConvertTo-Json -Compress -Depth 8 @{ type = 'user'; timestamp = '2026-11-30T10:02:00Z'; message = @{ role = 'user'; content = @(@{ type = 'tool_result'; content = 'SECRET TOOL OUTPUT' }) } })
	(ConvertTo-Json -Compress -Depth 8 @{ type = 'assistant'; isSidechain = $true; timestamp = '2026-11-30T10:03:00Z'; message = @{ role = 'assistant'; content = @(@{ type = 'text'; text = 'SUBAGENT TEXT' }) } })
	(ConvertTo-Json -Compress -Depth 8 @{ type = 'user'; timestamp = '2026-11-30T10:04:00Z'; message = @{ role = 'user'; content = '<local-command-stdout>SYSTEM TEXT</local-command-stdout>' } })
	(ConvertTo-Json -Compress -Depth 8 @{ type = 'summary'; summary = 'x' * 5000 })
)
[IO.File]::WriteAllText((Join-Path $project "$devClaude.jsonl"), ($sessionLines -join "`n") + "`n")
[IO.File]::WriteAllText((Join-Path $project 'short-session.jsonl'), "{}`n")

function Write-Task {
	param([string]$Key = $task, [string]$Type = 'TLT', [string]$Workflow = $workflow, [string]$WorkflowTitle = 'Sort the build definitions')
	$value = [ordered]@{
		Key = $Key; Url = "https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/ProcessTaskForJob/$($Key)?lang=en-gb"; Type = $Type; Title = 'Developer Functional Review Document'; Sequence = 300; Status = 'ASN'
		Workflow = [ordered]@{ Key = $Workflow; Title = $WorkflowTitle }; Job = [ordered]@{ Key = $jobKey; Number = $job; Title = 'Test job'; Link = $jobLink }; Notes = $null; PullRequests = @()
	}
	[IO.File]::WriteAllText($env:UAT_TASK, (ConvertTo-Json -InputObject $value -Depth 5))
}
function Get-Log { @(Get-Content -LiteralPath $env:UAT_LOG -ErrorAction SilentlyContinue) }
function Clear-Log { Remove-Item -LiteralPath $env:UAT_LOG -ErrorAction SilentlyContinue }
# The arguments of the last run of Codex.
function Get-CodexArguments { $line = @(Get-Log | Where-Object { $_.StartsWith('Codex ') })[-1]; if ($line) { @($line.Substring(6) | ConvertFrom-Json) } }
function Invoke-Doc { param([object[]]$Arguments) Clear-Log; Invoke-TestScript $docWrapper $Arguments }
# Runs UatDoc in a test terminal. Returns the exit code, the output, the arguments of the division of the tab, the script
# of the pane of Codex, the message of Codex (the start file .right), and whether the pane got the stop file.
function Invoke-TabDoc {
	param([object[]]$Arguments, [int]$TabCode = 0)
	Get-ChildItem -LiteralPath $environment.Tmp -Filter 'uatdoc-*' -File | Where-Object { $_.Extension -ne '.lock' } | Remove-Item -ErrorAction SilentlyContinue
	$env:UAT_TERMINAL = '1'
	$env:UAT_TAB_CODE = "$TabCode"
	try { $run = Invoke-Doc $Arguments } finally { $env:UAT_TERMINAL = ''; $env:UAT_TAB_CODE = '' }
	$divisions = @(Get-Log | Where-Object { $_ -match '^Tab .*? :: (\[.*\])$' } | ForEach-Object { $null = $_ -match '^Tab (.*?) :: (\[.*\])$'; [pscustomobject]@{ Title = $Matches[1]; Arguments = @(ConvertFrom-Json $Matches[2]) } })
	$right = Get-ChildItem -LiteralPath $environment.Tmp -Filter 'uatdoc-*.right' -File | Select-Object -First 1
	[pscustomobject]@{
		Code = $run.Code; Text = $run.Text; Divisions = $divisions
		Scripts = @(if ($divisions.Count) { Get-TestPaneScripts $divisions[0].Arguments })
		Prompt = $(if ($right) { [IO.File]::ReadAllText($right.FullName) } else { '' })
		Stopped = [bool](Get-ChildItem -LiteralPath $environment.Tmp -Filter 'uatdoc-*.right.stop' -File | Select-Object -First 1)
	}
}
# Whether no run keeps the lock file of the task.
function Test-LockFree {
	param([string]$Key = $task)
	try { $stream = [IO.File]::Open((Join-Path $environment.Tmp "uatdoc-task-$Key.lock"), [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None); $stream.Dispose(); $true } catch { $false }
}
$uatFolder = Join-Path $jobFolder 'UAT\Sort_the_build_definitions'
$document = Join-Path $env:UAT_DOWNLOADS "$job\$job UAT - Sort the build definitions.md"
function Get-UatState { [IO.File]::ReadAllText((Join-Path $uatFolder 'uat.json')) | ConvertFrom-Json -AsHashtable -DateKind String }
function Set-UatState { param([scriptblock]$Change) $s = Get-UatState; & $Change $s; [IO.File]::WriteAllText((Join-Path $uatFolder 'uat.json'), (ConvertTo-Json -InputObject $s -Depth 10)) }
function Get-TestHash { param([string]$Path) [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($Path))).ToLowerInvariant() }

# ---- UatDoc: a new document with a work ----

Write-Task
$r = Invoke-Doc @('-Task', $task)
$log = Get-Log
$codex = Get-CodexArguments
$state = Get-UatState
$newId = [string]$state.sessions.Codex
Assert-Test 'new: UatDoc ends without an error' ($r.Code -eq 0) $r.Text
Assert-Test 'new: TakeTask and GetContext run' ($log -contains "TakeTask $task UatDoc" -and $log -contains "Background GetContext.ps1 $job -NoLogin") ($log -join "`n")
$fork = @($log | Where-Object { $_.StartsWith('CodexSession ') })
Assert-Test 'new: the Codex session is a fork of the session of the development, in the worktree' ($fork.Count -eq 1 -and $fork[0].StartsWith("CodexSession $worktree | $job — UAT: Sort the build definitions | $devCodex | ")) ($fork -join "`n")
Assert-Test 'new: Codex resumes the new session in the worktree' ($codex.Count -ge 8 -and $codex[0] -eq 'resume' -and $codex[$codex.Count - 2] -eq $newId -and $codex[[array]::IndexOf($codex, '-C') + 1] -eq $worktree) ($codex -join ' | ')
$prompt = [string]$codex[-1]
Assert-Test 'new: the prompt has the document, the publish step, the work, the Claude copy, and the pull request' (
	$prompt.Contains("Документ: ``$document``") -and $prompt.Contains("UatPublish.ps1' -Folder '$uatFolder'") -and $prompt.Contains("``$workFolder``") -and
	$prompt.Contains((Join-Path $uatFolder "Claude\$devClaude.md")) -and $prompt.Contains("- $pullRequest") -and $prompt.Contains('Это копия твоей сессии') -and
	$prompt.Contains('Документа ещё нет.') -and $prompt.Contains((Join-Path $env:UAT_CONTEXT 'WI_Description.md')) -and $prompt.Contains("ветка ``AEM/WI01234567-Sort``, база ``abc1234``")) $prompt
Assert-Test 'new: the prompt has no placeholder' (-not (Test-TestPlaceholders $prompt)) $prompt
Assert-Test 'new: the prompt has no copy of the short session' (-not $prompt.Contains('short-session')) $prompt
$transcript = [IO.File]::ReadAllText((Join-Path $uatFolder "Claude\$devClaude.md"))
Assert-Test 'new: the copy of the Claude session has the messages and the changed file, without the tools, the subagents, and the system' (
	$transcript.Contains('Implement the sort of the build definitions.') -and $transcript.Contains('I sort them by name, not by date') -and $transcript.Contains('_Edit: `D:\wt\Sorter.cs`_') -and
	$transcript.Contains('## User (2026-11-30 10:00 UTC)') -and -not $transcript.Contains('SECRET TOOL OUTPUT') -and -not $transcript.Contains('SUBAGENT TEXT') -and -not $transcript.Contains('SYSTEM TEXT')) $transcript
Assert-Test 'new: uat.json has the task, the document, and the sessions' (
	$state.task.key -eq $task -and $state.document -eq $document -and $state.sessions.from -eq $devCodex -and $newId -and $state.jobKey -eq $jobKey -and
	$state.workflow.key -eq $workflow -and @($state.tasks).Count -eq 1 -and @($state.works)[0] -eq $workFolder) (ConvertTo-Json $state -Depth 5)
Assert-Test 'new: the folder of the document exists, without the document' ((Test-Path -LiteralPath (Split-Path $document)) -and -not (Test-Path -LiteralPath $document)) $document
$taskLink = "https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/ProcessTaskForJob/$task"
Assert-Test 'new: without a terminal, the rows of the top pane come before Codex, and the tab does not divide' (
	$r.Text.Contains($jobLink) -and $r.Text.Contains("$job Test job") -and $r.Text.Contains($taskLink) -and $r.Text.Contains('TLT Developer Functional Review Document') -and
	$r.Text -match "Workflow\s+Sort the build definitions" -and $r.Text -match "Pull request\s+\S*$([regex]::Escape($pullRequest))" -and $r.Text -match "Worktree\s+\S*$([regex]::Escape($worktree))" -and
	$r.Text -match "Document\s+\S*$([regex]::Escape($document))" -and $r.Text -match "Folder\s+\S*$([regex]::Escape($uatFolder))" -and $r.Text -notmatch 'Plan\s+\S*' + [regex]::Escape((Split-Path $document)) -and
	-not @($log | Where-Object { $_.StartsWith('Tab ') }).Count) $r.Text
Assert-Test 'new: uat.json has the phase of the document' ($state.phase -eq 'document') ([string]$state.phase)
Assert-Test 'new: the lock file of the task is free after the run' (Test-LockFree) ''

# ---- UatDoc: the session of the document continues ----

$r = Invoke-Doc @('-Task', $task)
$codex = Get-CodexArguments
Assert-Test 'continue: Codex resumes the session of the document without a new session' ($r.Code -eq 0 -and $codex[0] -eq 'resume' -and $codex[$codex.Count - 2] -eq $newId -and -not @(Get-Log | Where-Object { $_.StartsWith('CodexSession ') }).Count) (@(Get-Log) -join "`n")
Assert-Test 'continue: the short prompt continues the document' (([string]$codex[-1]).StartsWith('Продолжаем документ UAT «Sort the build definitions»') -and ([string]$codex[-1]).Contains('Документа ещё нет.') -and -not (Test-TestPlaceholders ([string]$codex[-1]))) ([string]$codex[-1])
Assert-Test 'continue: uat.json records the resume' (@((Get-UatState).resumedAt).Count -eq 1 -and (Get-UatState).sessions.from -eq $devCodex) ''

# ---- UatDoc: the tab of Windows Terminal ----

$r = Invoke-TabDoc @('-Task', $task)
Assert-Test 'tab: the tab divides once, with the title and the color' (
	$r.Code -eq 0 -and $r.Divisions.Count -eq 1 -and $r.Divisions[0].Title -eq "$job — UAT: Sort the build definitions" -and ($r.Divisions[0].Arguments -contains '--tabColor') -and
	($r.Divisions[0].Arguments -contains '#A0522D') -and @($r.Divisions[0].Arguments | Where-Object { $_ -eq 'split-pane' }).Count -eq 1) "$($r.Text)`n$(ConvertTo-Json $r.Divisions -Depth 4)"
$paneScript = [string]$r.Scripts[0]
Assert-Test 'tab: the pane runs Codex alone, in the worktree, with the session of the document' (
	$r.Scripts.Count -eq 1 -and -not (Get-TestParseErrors $paneScript).Count -and $paneScript.Contains('codex') -and $paneScript.Contains('resume') -and $paneScript.Contains($newId) -and
	$paneScript.Contains($worktree) -and $paneScript.Contains('UatDoc prepares the prompt: the context of the job') -and -not $paneScript.Contains('claude')) $paneScript
Assert-Test 'tab: the pane gets the message, and Codex does not run in the console of UatDoc' (
	$r.Prompt.StartsWith('Продолжаем документ UAT «Sort the build definitions»') -and $r.Prompt -eq [IO.File]::ReadAllText((Join-Path $uatFolder 'Prompt_Continue.md')) -and -not (Test-TestPlaceholders $r.Prompt) -and
	-not (Get-CodexArguments) -and -not $r.Stopped -and $r.Text.Contains('UatDoc: Codex works in the pane below.')) "$($r.Text)`n$($r.Prompt)"
Assert-Test 'tab: the top pane has the links of the work item, of the task, and of the pull request, the worktree, the document, and the folder' (
	$r.Text.Contains($jobLink) -and $r.Text.Contains("$job Test job") -and $r.Text.Contains($taskLink) -and $r.Text -match "Pull request\s+\S*$([regex]::Escape($pullRequest))" -and
	$r.Text -match "Worktree\s+\S*$([regex]::Escape($worktree))" -and $r.Text -match "Document\s+\S*$([regex]::Escape($document))" -and $r.Text -match "Folder\s+\S*$([regex]::Escape($uatFolder))") $r.Text
Assert-Test 'tab: the result comes after the top pane, and the lock file is free' ($r.Text.Contains('The document is not published for this task') -and (Test-LockFree)) $r.Text

$r = Invoke-TabDoc @('-Task', $task) -TabCode 1
Assert-Test 'tab: a division that fails stops UatDoc, without a pane and without Codex' (
	$r.Code -eq 1 -and $r.Text.Contains('did not divide the tab (exit code 1): test refusal') -and -not $r.Prompt -and -not $r.Stopped -and -not (Get-CodexArguments) -and (Test-LockFree)) $r.Text

# A problem after the division: the file of the prompt is open in another program. The pane must not start Codex. Linux
# replaces an open file: there, a folder without the permission to write has the name of the file.
$promptPath = Join-Path $uatFolder 'Prompt_Continue.md'
if ($IsLinux) {
	Move-Item -LiteralPath $promptPath -Destination "$promptPath.kept"
	$null = [IO.Directory]::CreateDirectory($promptPath, [IO.UnixFileMode]'UserRead, UserExecute')
	try { $r = Invoke-TabDoc @('-Task', $task) } finally { [IO.Directory]::Delete($promptPath); Move-Item -LiteralPath "$promptPath.kept" -Destination $promptPath }
} else {
	$busy = [IO.File]::Open($promptPath, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
	try { $r = Invoke-TabDoc @('-Task', $task) } finally { $busy.Dispose() }
}
Assert-Test 'tab: a problem after the division stops the pane of Codex' ($r.Code -eq 1 -and $r.Divisions.Count -eq 1 -and $r.Stopped -and -not $r.Prompt -and (Test-LockFree)) $r.Text
Get-ChildItem -LiteralPath $uatFolder -Filter '*.tmp' -File | Remove-Item -ErrorAction SilentlyContinue

$env:UAT_OPEN = $newId
$r = Invoke-Doc @('-Task', $task)
$env:UAT_OPEN = ''
Assert-Test 'continue: another pane runs the session' ($r.Code -eq 1 -and $r.Text.Contains("Another pane runs the Codex session of this document ($newId)") -and -not (Get-CodexArguments)) $r.Text

# ---- UatDoc -TestPlan: the plan of the manual tests in the session of the document ----

$plan = Join-Path $env:UAT_DOWNLOADS "$job\$job Test plan - Sort the build definitions.md"
Assert-Test 'plan: uat.json of a document names the plan and the first message of the session' ((Get-UatState).testPlan -eq $plan -and (@((Get-UatState).sessions.prompts) -join ',') -eq 'document') (ConvertTo-Json (Get-UatState) -Depth 5)
# A state of an earlier version of UatDoc has no plan and no list of the first messages.
Set-UatState { param($s) $s.Remove('testPlan'); $s.sessions.Remove('prompts') }
$r = Invoke-Doc @('-Task', $task, '-TestPlan')
$log = Get-Log
$codex = Get-CodexArguments
$prompt = [string]$codex[-1]
$state = Get-UatState
Assert-Test 'plan: UatDoc takes the task, saves the context, and continues the session of the document' (
	$r.Code -eq 0 -and $log -contains "TakeTask $task UatDoc" -and $log -contains "Background GetContext.ps1 $job -NoLogin" -and -not @($log | Where-Object { $_.StartsWith('CodexSession ') }).Count -and
	$codex[0] -eq 'resume' -and $codex[$codex.Count - 2] -eq $newId) "$($r.Text)`n$($log -join "`n")"
Assert-Test 'plan: the session gets the whole prompt of the plan, without the publish step' (
	$prompt.StartsWith('Напиши план ручного тестирования разработки «Sort the build definitions»') -and $prompt.Contains("План: ``$plan``") -and $prompt.Contains('Плана ещё нет.') -and
	$prompt.Contains('В этой сессии ты уже писал документ UAT этой разработки.') -and $prompt.Contains('Теперь задача другая — план ручного тестирования:') -and $prompt.Contains("``$workFolder``") -and
	$prompt.Contains("- $pullRequest") -and -not $prompt.Contains('UatPublish.ps1') -and -not (Test-TestPlaceholders $prompt)) $prompt
Assert-Test 'plan: uat.json has the plan beside the document, and both first messages' ($state.testPlan -eq $plan -and $state.document -eq $document -and (@($state.sessions.prompts) -join ',') -eq 'document,plan' -and $state.sessions.Codex -eq $newId) (ConvertTo-Json $state -Depth 5)
Assert-Test 'plan: the output tells that the plan is not written and that nothing is published' ($r.Text.Contains('The plan of the manual tests is not written') -and $r.Text.Contains('This run publishes nothing and does not complete the task')) $r.Text
Assert-Test 'plan: the rows have the plan without a document that does not exist, and uat.json has the phase' (
	$r.Text -match "Plan\s+\S*$([regex]::Escape($plan))" -and $r.Text -notmatch "Document\s+\S*$([regex]::Escape($document))" -and $state.phase -eq 'test plan') "$($r.Text)`n$($state.phase)"
Assert-Test 'plan: the prompt is in its own file' ((Test-Path -LiteralPath (Join-Path $uatFolder 'Prompt_TestPlan.md')) -and [IO.File]::ReadAllText((Join-Path $uatFolder 'Prompt.md')).StartsWith('Напиши документ UAT')) ''

[IO.File]::WriteAllText($plan, "# Manual test plan: $job`n")
$r = Invoke-Doc @('-Task', $task, '-TestPlan')
$prompt = [string](Get-CodexArguments)[-1]
Assert-Test 'plan: a later run continues the plan with the short prompt' (
	$r.Code -eq 0 -and $prompt.StartsWith('Продолжаем план ручного тестирования «Sort the build definitions»') -and $prompt.Contains("План: ``$plan``") -and $prompt.Contains('Файл плана уже есть от прежнего запуска') -and
	-not $prompt.Contains('UatPublish.ps1') -and -not (Test-TestPlaceholders $prompt) -and $r.Text.Contains("Plan:     $plan") -and (Test-Path -LiteralPath (Join-Path $uatFolder 'Prompt_TestPlan_Continue.md'))) "$($r.Text)`n$prompt"
$r = Invoke-TabDoc @('-Task', $task, '-TestPlan', '-TabColor', '#112233')
Assert-Test 'plan: the tab of the plan has its title and the given color, and the pane gets the short message' (
	$r.Code -eq 0 -and $r.Divisions.Count -eq 1 -and $r.Divisions[0].Title -eq "$job — Test plan: Sort the build definitions" -and ($r.Divisions[0].Arguments -contains '#112233') -and
	$r.Prompt.StartsWith('Продолжаем план ручного тестирования') -and ([string]$r.Scripts[0]).Contains($newId) -and $r.Text -match "Plan\s+\S*$([regex]::Escape($plan))" -and -not (Get-CodexArguments)) "$($r.Text)`n$($r.Prompt)"
$r = Invoke-Doc @('-Task', $task)
$prompt = [string](Get-CodexArguments)[-1]
Assert-Test 'plan: the rows of the document have the plan that exists' ($r.Text -match "Document\s+\S*$([regex]::Escape($document))" -and $r.Text -match "Plan\s+\S*$([regex]::Escape($plan))" -and (Get-UatState).phase -eq 'document') $r.Text
Assert-Test 'plan: the prompt of the document names the plan' (
	$r.Code -eq 0 -and $prompt.StartsWith('Продолжаем документ UAT') -and $prompt.Contains('Документа ещё нет.') -and $prompt.Contains("План ручного тестирования этой разработки: ``$plan``.") -and
	$prompt.Contains('не публикуй документ')) $prompt
$r = Invoke-Doc @('-Task', $task, '-TestPlan', '-Update')
Assert-Test 'plan: -Update does not go with -TestPlan' ($r.Code -eq 1 -and $r.Text.Contains('-Update is for a published UAT document: it does not go with -TestPlan.') -and -not (Get-CodexArguments)) $r.Text

# ---- UatDoc: a published document ----

$null = New-Item -ItemType Directory -Force (Split-Path $document)
[IO.File]::WriteAllText($document, "# UAT: $job`n")
$docHash = Get-TestHash $document
Set-UatState { param($s) $s.published = @([ordered]@{ task = $task; hash = $docHash; link = 'edient:Command=ShowStorageDoc&StorageDocPK=x'; at = '2026-12-02T10:00:00Z' }) }
$r = Invoke-Doc @('-Task', $task)
Assert-Test 'published: UatDoc shows the document and the link, and does not start Codex' ($r.Code -eq 0 -and $r.Text.Contains('The UAT document is published for this task') -and $r.Text.Contains("Document: $document") -and $r.Text.Contains('eDoc:     edient:Command=ShowStorageDoc&StorageDocPK=x') -and -not (Get-CodexArguments) -and -not (@(Get-Log) -match '^TakeTask')) $r.Text
$r = Invoke-Doc @('-Task', $task, '-TestPlan')
$prompt = [string](Get-CodexArguments)[-1]
Assert-Test 'published: -TestPlan still continues the plan, which follows the document' ($r.Code -eq 0 -and $prompt.StartsWith('Продолжаем план ручного тестирования') -and $prompt.Contains("Документ UAT этой разработки уже есть: ``$document``.") -and -not $r.Text.Contains('The UAT document is published for this task')) "$($r.Text)`n$prompt"
$r = Invoke-Doc @('-Task', $task, '-Update')
Assert-Test 'published: -Update continues the session for a change' ($r.Code -eq 0 -and ([string](Get-CodexArguments)[-1]).Contains('Я хочу изменить документ: жди моих указаний.')) $r.Text
[IO.File]::WriteAllText($document, "# UAT: $job, changed`n")
$r = Invoke-Doc @('-Task', $task)
Assert-Test 'published: a changed document after the publish continues the session for an update' ($r.Code -eq 0 -and ([string](Get-CodexArguments)[-1]).Contains('Документ изменился после публикации 2026-12-02T10:00:00Z')) $r.Text
$r = Invoke-Doc @('-Task', $task, '-Fresh')
$fork = @(Get-Log | Where-Object { $_.StartsWith('CodexSession ') })
Assert-Test '-Fresh: a new fork of the session of the development, with the whole prompt' ($r.Code -eq 0 -and $fork.Count -eq 1 -and $fork[0].Contains("| $devCodex |") -and ([string](Get-CodexArguments)[-1]).StartsWith('Напиши документ UAT')) ($fork -join "`n")

# ---- UatDoc: the lock, a task without a work, and a wrong task ----

$lock = [IO.File]::Open((Join-Path $environment.Tmp "uatdoc-task-$task.lock"), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
try { $r = Invoke-Doc @('-Task', $task) } finally { $lock.Dispose() }
Assert-Test 'lock: another run for the task stops' ($r.Code -eq 1 -and $r.Text.Contains('Another UatDoc runs for this task') -and -not (Get-CodexArguments)) $r.Text

Write-Task -Key $otherTask -Type 'CDF' -Workflow $otherWorkflow -WorkflowTitle 'Coding'
Remove-Item -LiteralPath $workFolder -Recurse -Force
$r = Invoke-Doc @('-Task', $otherTask)
$codex = Get-CodexArguments
$otherFolder = Join-Path $jobFolder 'UAT\Test_job'
$fork = @(Get-Log | Where-Object { $_.StartsWith('CodexSession ') })
Assert-Test 'no work: a warning for the type, a new session in the folder of the document' (
	$r.Code -eq 0 -and $r.Text.Contains('UatDoc is for the test tasks TLT and TST: this task is CDF') -and $fork.Count -eq 1 -and $fork[0].StartsWith("CodexSession $otherFolder | $job — UAT: Test job |  | ") -and
	$codex[[array]::IndexOf($codex, '-C') + 1] -eq $otherFolder) "$($r.Text)`n$($fork -join "`n")"
Assert-Test 'no work: the rows have no worktree and no pull request' ($r.Text -notmatch '(?m)^\S*(Worktree|Pull request)\s' -and $r.Text -match "Folder\s+\S*$([regex]::Escape($otherFolder))") $r.Text
Assert-Test 'no work: the prompt tells it' (([string]$codex[-1]).Contains('Работ Impl для этой задачи нет') -and ([string]$codex[-1]).Contains('Это новая сессия') -and ([string]$codex[-1]).Contains("$job UAT - Test job.md") -and -not (Test-TestPlaceholders ([string]$codex[-1]))) ([string]$codex[-1])

# Another workflow whose title is short gets the name of the job too: its own folder and its own document.
$thirdTask = '88888888-8888-4888-8888-888888888888'
Write-Task -Key $thirdTask -Workflow '99999999-9999-4999-8999-999999999999' -WorkflowTitle 'Coding 2'
$r = Invoke-Doc @('-Task', $thirdTask, '-NoLogin')
$third = [IO.File]::ReadAllText((Join-Path $jobFolder 'UAT\Test_job_2\uat.json')) | ConvertFrom-Json
$second = [IO.File]::ReadAllText((Join-Path $otherFolder 'uat.json')) | ConvertFrom-Json
Assert-Test 'two workflows with the name of the job: two folders and two documents' (
	$r.Code -eq 0 -and $second.document -eq (Join-Path $env:UAT_DOWNLOADS "$job\$job UAT - Test job.md") -and $third.document -eq (Join-Path $env:UAT_DOWNLOADS "$job\$job UAT - Test job 2.md")) "$($second.document)`n$($third.document)"
Assert-Test 'two workflows with the name of the job: two plans' (
	$second.testPlan -eq (Join-Path $env:UAT_DOWNLOADS "$job\$job Test plan - Test job.md") -and $third.testPlan -eq (Join-Path $env:UAT_DOWNLOADS "$job\$job Test plan - Test job 2.md")) "$($second.testPlan)`n$($third.testPlan)"
Assert-Test '-NoLogin goes to the publish step' (([string](Get-CodexArguments)[-1]).Contains("-Folder '$(Join-Path $jobFolder 'UAT\Test_job_2')' -NoLogin``")) ([string](Get-CodexArguments)[-1])

# ---- UatDoc -TestPlan: the plan before the document, in a new session ----

$fourthTask = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee'
$fourthFolder = Join-Path $jobFolder 'UAT\Test_job_3'
Write-Task -Key $fourthTask -Workflow 'ffffffff-ffff-4fff-8fff-ffffffffffff' -WorkflowTitle 'Coding 3'
$r = Invoke-Doc @('-Task', $fourthTask, '-TestPlan')
$fork = @(Get-Log | Where-Object { $_.StartsWith('CodexSession ') })
$codex = Get-CodexArguments
$prompt = [string]$codex[-1]
$fourth = [IO.File]::ReadAllText((Join-Path $fourthFolder 'uat.json')) | ConvertFrom-Json
Assert-Test 'plan first: a new session with the whole prompt of the plan' (
	$r.Code -eq 0 -and $fork.Count -eq 1 -and $fork[0].StartsWith("CodexSession $fourthFolder | $job — UAT: Test job |  | ") -and (@(Get-Log) -contains "TakeTask $fourthTask UatDoc") -and
	$prompt.StartsWith('Напиши план ручного тестирования разработки «Test job»') -and $prompt.Contains('Это новая сессия') -and $prompt.Contains('Плана ещё нет.') -and -not (Test-TestPlaceholders $prompt)) "$($r.Text)`n$prompt"
Assert-Test 'plan first: uat.json has the document, the plan, and the first message of the plan' (
	$fourth.document -eq (Join-Path $env:UAT_DOWNLOADS "$job\$job UAT - Test job 3.md") -and $fourth.testPlan -eq (Join-Path $env:UAT_DOWNLOADS "$job\$job Test plan - Test job 3.md") -and
	(@($fourth.sessions.prompts) -join ',') -eq 'plan' -and $fourth.sessions.Codex -and -not @($fourth.published).Count) (ConvertTo-Json $fourth -Depth 5)
$r = Invoke-Doc @('-Task', $fourthTask)
$codex = Get-CodexArguments
$prompt = [string]$codex[-1]
$after = [IO.File]::ReadAllText((Join-Path $fourthFolder 'uat.json')) | ConvertFrom-Json
Assert-Test 'plan first: the document continues in the session of the plan, with the whole prompt of the document' (
	$r.Code -eq 0 -and -not @(Get-Log | Where-Object { $_.StartsWith('CodexSession ') }).Count -and $codex[0] -eq 'resume' -and $codex[$codex.Count - 2] -eq $fourth.sessions.Codex -and
	$prompt.StartsWith('Напиши документ UAT') -and $prompt.Contains('В этой сессии ты уже писал план ручного тестирования этой разработки.') -and $prompt.Contains("UatPublish.ps1' -Folder '$fourthFolder'") -and
	-not (Test-TestPlaceholders $prompt) -and (@($after.sessions.prompts) -join ',') -eq 'plan,document') "$($r.Text)`n$prompt"

# ---- UatDoc: a run that stops before Codex gets its message ----

$fifthTask = 'abababab-abab-4bab-8bab-abababababab'
$fifthFolder = Join-Path $jobFolder 'UAT\Test_job_4'
Write-Task -Key $fifthTask -Workflow 'cdcdcdcd-cdcd-4dcd-8dcd-cdcdcdcdcdcd' -WorkflowTitle 'Coding 4'
$r = Invoke-TabDoc @('-Task', $fifthTask) -TabCode 1
$fifth = [IO.File]::ReadAllText((Join-Path $fifthFolder 'uat.json')) | ConvertFrom-Json -AsHashtable
Assert-Test 'stopped: uat.json keeps the new session, without a first message' (
	$r.Code -eq 1 -and $fifth.sessions.Codex -and $fifth.sessions.Contains('prompts') -and -not @($fifth.sessions.prompts).Count -and (Test-LockFree $fifthTask)) "$($r.Text)`n$(ConvertTo-Json $fifth -Depth 5)"
$r = Invoke-TabDoc @('-Task', $fifthTask)
$after = [IO.File]::ReadAllText((Join-Path $fifthFolder 'uat.json')) | ConvertFrom-Json -AsHashtable
Assert-Test 'stopped: the run after it gives the whole message to the same session' (
	$r.Code -eq 0 -and -not @(Get-Log | Where-Object { $_.StartsWith('CodexSession ') }).Count -and ([string]$r.Scripts[0]).Contains([string]$fifth.sessions.Codex) -and $r.Prompt.StartsWith('Напиши документ UAT') -and
	$r.Prompt.Contains('Это новая сессия') -and -not $r.Prompt.Contains('В этой сессии ты уже писал') -and -not (Test-TestPlaceholders $r.Prompt) -and (@($after.sessions.prompts) -join ',') -eq 'document' -and
	$after.contextNote) "$($r.Text)`n$($r.Prompt)"

$r = Invoke-Doc @('-Task', 'not-a-task')
Assert-Test 'a text that is not a task stops' ($r.Code -eq 1 -and $r.Text.Contains("'not-a-task' is not the key or the ediProd link of a task.")) $r.Text

# ---- UatPublish ----

$publishFolder = Join-Path $root 'publish'
$publishDocument = Join-Path $env:UAT_DOWNLOADS "$job\$job UAT - Publish.md"
$publishState = Join-Path $publishFolder 'uat.json'
function Write-PublishState {
	param([string]$TaskKey = $task, [string]$JobNumber = $job)
	$null = New-Item -ItemType Directory -Force $publishFolder
	$value = [ordered]@{
		schemaVersion = 1; kind = 'uat'; job = $JobNumber; jobKey = $jobKey; jobTitle = 'Test job'; jobLink = $jobLink; workflow = [ordered]@{ key = $workflow; title = 'Publish' }
		task = [ordered]@{ key = $TaskKey; type = 'TLT'; title = 'Developer Functional Review Document'; url = 'https://x'; sequence = 300 }; document = $publishDocument; tasks = @(); uploads = @(); published = @()
	}
	[IO.File]::WriteAllText($publishState, (ConvertTo-Json -InputObject $value -Depth 6))
}
function Write-World {
	param([int]$Std = 30, [string]$FailNotes)
	$tasks = [ordered]@{
		$task = [ordered]@{ seq = 300; type = 'TLT'; status = 'SUS'; desc = 'Developer Functional Review Document'; staff = 'AEM'; notes = ''; workflow = $workflow; std = $Std }
		$cbf = [ordered]@{ seq = 335; type = 'CBF'; status = 'ASN'; desc = 'Functional Review (with CB)'; staff = 'DXT'; notes = '<p>Earlier</p>'; workflow = $workflow; std = 90 }
		$closedCbf = [ordered]@{ seq = 310; type = 'CBF'; status = 'CLS'; desc = 'Functional Review (with CB)'; staff = 'DXT'; notes = ''; workflow = $workflow; std = 90 }
		$cbc = [ordered]@{ seq = 340; type = 'CBC'; status = 'ASN'; desc = 'Code Review'; staff = $null; notes = ''; workflow = $workflow; std = 60 }
	}
	[IO.File]::WriteAllText($env:UAT_WORLD, (ConvertTo-Json -Depth 8 -InputObject ([ordered]@{ tasks = $tasks; edocs = @(@{ Id = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd'; FileName = 'Other'; DataType = 'PNG'; DocumentTypeCode = 'UAT'; IsDeleted = $false; DateAdded = '2026-11-30T10:00:00Z' }); failNotes = $FailNotes; edocReads = 0; log = @() })))
}
function Get-World { [IO.File]::ReadAllText($env:UAT_WORLD) | ConvertFrom-Json -AsHashtable }
function Set-World { param([scriptblock]$Change) $w = Get-World; & $Change $w; [IO.File]::WriteAllText($env:UAT_WORLD, (ConvertTo-Json -InputObject $w -Depth 8)) }
function Get-Changes { @((Get-World).log) }
function Get-PublishState { [IO.File]::ReadAllText($publishState) | ConvertFrom-Json -AsHashtable -DateKind String }
function Invoke-Publish { param([object[]]$Arguments) Invoke-TestScript $publishWrapper (@('-Folder', $publishFolder) + $Arguments) }

$r = Invoke-TestScript $publishWrapper @('-Folder', (Join-Path $root 'nothing'))
Assert-Test 'publish: a folder without uat.json' ($r.Code -eq 1 -and $r.Text.Contains('is not the folder of a UAT document: it has no uat.json.')) $r.Text

Write-PublishState
Write-World
Remove-Item -LiteralPath $publishDocument -ErrorAction SilentlyContinue
$r = Invoke-Publish
Assert-Test 'publish: no document' ($r.Code -eq 1 -and $r.Text.Contains("The document $publishDocument does not exist: write it first.") -and -not (Get-Changes).Count) $r.Text

[IO.File]::WriteAllText($publishDocument, "# UAT: one`n")
$r = Invoke-Publish @('-WhatIf')
Assert-Test 'publish: -WhatIf shows the writes and changes nothing' (
	$r.Code -eq 0 -and $r.Text.Contains("WhatIf: upload $job UAT - Publish.md into eDocs of $job with the type UAT.") -and $r.Text.Contains('WhatIf: add the link of the eDoc to the notes of the task TLT Developer Functional Review Document.') -and
	$r.Text.Contains('WhatIf: add the link of the eDoc to the notes of the task CBF 335 Functional Review (with CB) (DXT, ASN).') -and $r.Text.Contains('Actual Duration 29 min (Std Est 30 min)') -and
	-not $r.Text.Contains('CBF 310') -and -not $r.Text.Contains('Code Review') -and -not (Get-Changes).Count -and -not (Get-PublishState).publishing) $r.Text

$r = Invoke-Publish
$changes = Get-Changes
$state = Get-PublishState
$entry = @($state.published)[0]
$docId = [string]$entry.docId
$expectedLink = "edient:Command=ShowStorageDoc&BusinessEntityPK=$jobKey&StorageDocPK=$docId&SourceEntityType=WorkItem&Domain=wtg.zone&Instance=ediProd"
$encodedLink = [Net.WebUtility]::HtmlEncode($expectedLink)
Assert-Test 'publish: the upload, the notes of the task and of the open CBF task, and the completion, in this order' (
	$r.Code -eq 0 -and $changes.Count -eq 4 -and $changes[0] -eq "upload $job $job UAT - Publish.md UAT UAT document: Publish :: # UAT: one" -and
	$changes[1] -eq "notes $task <p><a href=""$encodedLink"">File $job UAT - Publish.md (Unit Acceptance Testing)</a></p>" -and $changes[2].StartsWith("notes $cbf <p><a href=""$encodedLink""") -and
	$changes[3] -eq "complete $task {""ActualDurationInMinutes"":29}") ($changes -join "`n")
Assert-Test 'publish: the key of the eDoc is the new one, in lowercase' ($docId -match '^[0-9a-f-]{36}$' -and $docId -ne 'dddddddd-dddd-4ddd-8ddd-dddddddddddd') $docId
Assert-Test 'publish: uat.json has the upload and the publish, without the pending writes' (
	@($state.uploads).Count -eq 1 -and @($state.published).Count -eq 1 -and $entry.task -eq $task -and $entry.link -eq $expectedLink -and $entry.minutes -eq 29 -and
	$entry.hash -eq (Get-TestHash $publishDocument) -and -not $state.Contains('publishing') -and @($entry.notes).Count -eq 2 -and $state.phase -eq 'published') (ConvertTo-Json $state -Depth 5)
Assert-Test 'publish: the output has the path, the link, the job, and the task' ($r.Text.Contains("Document: $publishDocument") -and $r.Text.Contains("eDoc:     $expectedLink") -and $r.Text.Contains("Job:      $jobLink") -and $r.Text.Contains('Task:     completed with Actual Duration 29 min (Std Est 30 min)')) $r.Text

$r = Invoke-Publish
Assert-Test 'publish: a second run changes nothing' ($r.Code -eq 0 -and $r.Text.Contains('This document is published for this task already') -and (Get-Changes).Count -eq 4 -and $r.Text.Contains("eDoc:     $expectedLink")) $r.Text

[IO.File]::WriteAllText($publishDocument, "# UAT: two`n")
$r = Invoke-Publish
$changes = Get-Changes
$state = Get-PublishState
$update = @($state.uploads)[-1]
Assert-Test 'publish: a changed document goes as an update, and the closed task stays' (
	$r.Code -eq 0 -and $changes.Count -eq 7 -and $changes[4] -match "^upload $job $job UAT - Publish \(update \d{4}-\d\d-\d\d \d{4}\)\.md UAT .* :: # UAT: two$" -and
	$changes[5].StartsWith("notes $task <p><a href=""edient:Command=ShowStorageDoc&amp;BusinessEntityPK=$jobKey&amp;StorageDocPK=$($update.docId)&amp;") -and $changes[6].StartsWith("notes $cbf ") -and
	@($state.uploads).Count -eq 2 -and @($state.published).Count -eq 2 -and $update.fileName -like '* (update *).md' -and $r.Text.Contains('Task:     the status CLS before the publish: not changed')) ($changes -join "`n")
Assert-Test 'publish: the update is a copy beside the document' (Test-Path -LiteralPath (Join-Path (Split-Path $publishDocument) $update.fileName)) $update.fileName

# A problem in the middle: the notes of the CBF task fail. The run after it does only the rest.
Write-PublishState
Write-World -FailNotes $cbf
[IO.File]::WriteAllText($publishDocument, "# UAT: three`n")
$r = Invoke-Publish
$state = Get-PublishState
Assert-Test 'problem: the step stops, and the done writes stay' ($r.Code -eq 1 -and $r.Text.Contains('test refusal of the notes') -and (Get-Changes).Count -eq 2 -and $state.publishing -and @($state.publishing.done).Count -eq 2 -and -not @($state.published).Count -and $state.phase -ne 'published') "$($r.Text)`n$((Get-Changes) -join "`n")"
Set-World { param($w) $w.failNotes = $null }
$r = Invoke-Publish
$changes = Get-Changes
Assert-Test 'problem: the run after it does only the rest' ($r.Code -eq 0 -and $changes.Count -eq 4 -and $changes[2].StartsWith("notes $cbf ") -and $changes[3] -eq "complete $task {""ActualDurationInMinutes"":29}" -and $r.Text.Contains('Done before: add the link of the eDoc to the notes of the task TLT') -and @((Get-PublishState).uploads).Count -eq 1) "$($r.Text)`n$($changes -join "`n")"

# A task without a standard estimate: the step stops before the completion.
Write-PublishState
Write-World -Std 0
[IO.File]::WriteAllText($publishDocument, "# UAT: four`n")
$r = Invoke-Publish
Assert-Test 'no estimate: the step stops at the completion' ($r.Code -eq 1 -and $r.Text.Contains('PAVE gives no standard estimate of the task TLT Developer Functional Review Document: complete it in ediProd yourself.') -and (Get-Changes).Count -eq 3 -and -not @((Get-Changes) -match '^complete').Count) "$($r.Text)`n$((Get-Changes) -join "`n")"

# ediProd shows the upload with another name: the step takes the only new UAT eDoc.
Write-PublishState
Write-World
Set-World { param($w) $w.renameUploads = $true }
[IO.File]::WriteAllText($publishDocument, "# UAT: five`n")
$r = Invoke-Publish
$renamed = @((Get-World).edocs | Where-Object { $_.FileName -eq 'Renamed by ediProd' })
Assert-Test 'renamed: the step takes the only new UAT eDoc' ($r.Code -eq 0 -and (Get-Changes).Count -eq 4 -and $renamed.Count -eq 1 -and @((Get-PublishState).published)[0].docId -eq $renamed[0].Id.ToLowerInvariant()) "$($r.Text)`n$((Get-Changes) -join "`n")"

# The list does not show the upload yet: the step stops, and the run after it does not upload again.
Write-PublishState
Write-World
Set-World { param($w) $w.hideUploads = $true }
[IO.File]::WriteAllText($publishDocument, "# UAT: six`n")
$r = Invoke-Publish
Assert-Test 'not shown: the step stops after the upload' ($r.Code -eq 1 -and $r.Text.Contains('do not show it as the only new UAT eDoc') -and (Get-Changes).Count -eq 1 -and (Get-PublishState).publishing.uploaded) "$($r.Text)`n$((Get-Changes) -join "`n")"
Set-World { param($w) $w.hideUploads = $false; foreach ($doc in $w.edocs) { $doc.hidden = $false } }
$r = Invoke-Publish
Assert-Test 'not shown: the run after it finds the upload, and does not upload again' ($r.Code -eq 0 -and (Get-Changes).Count -eq 4 -and @((Get-Changes) -match '^upload').Count -eq 1 -and @((Get-PublishState).uploads).Count -eq 1) "$($r.Text)`n$((Get-Changes) -join "`n")"

# An incident: the step stops before a write.
Write-PublishState -JobNumber 'CS01234567'
Write-World
$r = Invoke-Publish @('-WhatIf')
Assert-Test 'incident: the step does not publish' ($r.Code -eq 1 -and $r.Text.Contains('The step publishes the documents of work items and projects only.') -and -not (Get-Changes).Count) $r.Text

Complete-Test
