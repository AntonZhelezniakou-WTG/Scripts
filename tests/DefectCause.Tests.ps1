# DefectCause.ps1 and Common\DefectCauseJob.ps1. DefectCause: a new run with a work of Impl (TakeTask, GetContext, the
# Codex session, the division of the tab, the copy of the pull request, the prompt, and defect.json), a run that
# continues its session, a session that another pane runs, a published cause (only the result, and -Fresh), another run
# of the task, the pull requests of the notes of the task and of the branch of a work, the search of GitHub, a task
# without a pull request, a context that GetContext did not save, -WhatIf, a task of another type, a task of an incident,
# and a text that is not a task. DefectCauseJob tasks: the check-ins of Crikey and the closed check-in and review tasks
# of each workflow, a problem of Crikey, the list of reasons, a work item without such tasks, and wrong numbers.
# DefectCauseJob publish: no folder, no result, the problems of the form and of ediProd, -WhatIf, a full run (the cause,
# the note, the claim, and the completion with 14 minutes), a second run, a problem in the middle and the run after it, a
# cause of the list of reasons, a reason as the review, a task with an assignee, a closed task, and another cause that the
# work item has already.
# A scratch copy of the scripts, and two wrapper scripts with the barrier and global aliases: for DefectCause, the
# terminal and the division of the tab, the ediProd session and Read-WorkTask, TakeTask, the background commands, the
# Codex session, the open sessions, the pull request of a branch, and the search of GitHub, with the data of the JSON file
# of DEFECT_FIXTURE; for DefectCauseJob, the ediProd reads and changes, the edi CLI, and Crikey, which work on a scratch
# state file (DEFECT_WORLD) and record each change in its log. The pane of Codex does not run.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'DefectCause'
$environment = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
$dash = [char]0x2014

$job = 'WI01234567'
$jobKey = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
$workflow = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
$task = '11111111-1111-4111-8111-111111111111'
$secondTask = '11111111-1111-4111-8111-222222222222'
$thirdTask = '11111111-1111-4111-8111-333333333333'
$fourthTask = '11111111-1111-4111-8111-444444444444'
$jobLink = "https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/WorkItem/$($jobKey)?lang=en-gb"
$pullRequest = 'https://github.com/WiseTechGlobal/Test/pull/7'
$notesPullRequest = 'https://github.com/WiseTechGlobal/Other/pull/8'
$branchPullRequest = 'https://github.com/WiseTechGlobal/Test/pull/9'
$env:DEFECT_LOG = Join-Path $root 'log.txt'
$env:DEFECT_FIXTURE = Join-Path $root 'fixture.json'
$env:DEFECT_WORLD = Join-Path $root 'world.json'
$env:DEFECT_JOB = $job

# ---- The wrapper of DefectCause ----

$causeWrapper = Join-Path $root 'cause-wrapper.ps1'
$causeStubs = @'
$ErrorActionPreference = 'Stop'
function global:Write-TestLog { param([string]$Text) Add-Content -LiteralPath $env:DEFECT_LOG -Value $Text -Encoding utf8 }
function global:Get-TestFixture { [IO.File]::ReadAllText($env:DEFECT_FIXTURE) | ConvertFrom-Json -DateKind String }
function global:Get-TestTerminal { 'C:\test\wt.exe' }
function global:Invoke-TestOwnTab { param([string]$Terminal, [string]$Title, [string[]]$Arguments, [string]$Name, [scriptblock]$Waiting) Write-TestLog "Tab $Title :: $(ConvertTo-Json -InputObject @($Arguments) -Compress)"; [pscustomobject]@{ Code = 0; Output = @() } }
function global:Open-TestSession { param([string]$Command, [switch]$NoLogin) [pscustomobject]@{ Test = $true } }
function global:Close-TestSession { param([object]$Session) }
function global:Read-TestTask { param([object]$Session, [string]$TaskId) Write-TestLog "ReadTask $TaskId"; (Get-TestFixture).task }
function global:Invoke-TestTakeTask { param([string]$TaskId, [string]$Program) Write-TestLog "TakeTask $TaskId $Program" }
# GetContext gives the folder of the fixture, GetPR the folder of the copy of its pull request; without one, the command
# fails.
function global:Start-TestBackground {
	param([string]$Script, [string[]]$Arguments)
	Write-TestLog "Background $Script $($Arguments -join ' ')"
	$fixture = Get-TestFixture
	$folder = if ($Script -eq 'GetContext.ps1') { $fixture.context } else { $fixture.copies.($Arguments[0]) }
	$command = if ($folder) { "Write-Output '$folder'" } else { "[Console]::Error.WriteLine('test: the command failed'); exit 1" }
	$base = Join-Path ([IO.Path]::GetTempPath()) "agent-$([guid]::NewGuid().ToString('N'))"
	$process = Start-Process (Get-Process -Id $PID).Path -ArgumentList '-NoProfile', '-Command', $command -RedirectStandardOutput "$base.out" -RedirectStandardError "$base.err" -NoNewWindow -PassThru
	$null = $process.Handle
	[pscustomobject]@{ Process = $process; Output = "$base.out"; Errors = "$base.err" }
}
# A new Codex session gets its file, so that a later run finds it.
function global:New-TestCodexSession {
	param([string]$Directory, [string]$Name, [string]$ForkFrom)
	$id = [guid]::NewGuid().ToString()
	Write-TestLog "CodexSession $Directory | $Name | $ForkFrom | $id"
	[IO.File]::WriteAllText((Join-Path $env:CODEX_HOME "sessions\rollout-2026-12-02T00-00-00-$id.jsonl"), "{}`n")
	[pscustomobject]@{ id = $id; forked = $false; error = $null }
}
function global:Get-TestOpenSessions { param([string[]]$Ids, [object]$OwnLock) $open = @((Get-TestFixture).open); @($Ids | Where-Object { $_ -and $_ -in $open }) }
function global:Get-TestBranchPullRequest { param([string]$Directory) Write-TestLog "BranchPR $Directory"; (Get-TestFixture).branches.$Directory }
function global:Invoke-TestGitHubApi {
	param([string[]]$Arguments, [string]$What, [switch]$PartialData, [int]$TimeoutSeconds)
	Write-TestLog "GitHub $($Arguments -join ' ')"
	$fixture = Get-TestFixture
	if ($fixture.searchFails) { throw 'GitHub did not search the pull requests: test' }
	[pscustomobject]@{ items = @($fixture.search) }
}
Set-Alias Get-TerminalProgram Get-TestTerminal -Scope Global
Set-Alias Invoke-OwnTabCommand Invoke-TestOwnTab -Scope Global
Set-Alias Open-PaveTaskSession Open-TestSession -Scope Global
Set-Alias Close-GlowSession Close-TestSession -Scope Global
Set-Alias Read-WorkTask Read-TestTask -Scope Global
Set-Alias Invoke-AgentTakeTask Invoke-TestTakeTask -Scope Global
Set-Alias Start-AgentBackground Start-TestBackground -Scope Global
Set-Alias New-AgentCodexSession New-TestCodexSession -Scope Global
Set-Alias Get-OpenAgentSessions Get-TestOpenSessions -Scope Global
Set-Alias Get-BranchPullRequest Get-TestBranchPullRequest -Scope Global
Set-Alias Invoke-GitHubApi Invoke-TestGitHubApi -Scope Global
'@
Set-Content -LiteralPath $causeWrapper -Encoding utf8 -Value (@(". '$($testBarrier.Replace("'", "''"))'", $causeStubs, "& (Join-Path `$PSScriptRoot 'scripts\DefectCause.ps1') @args", 'exit $LASTEXITCODE') -join "`n")

# ---- The wrapper of DefectCauseJob ----

$jobWrapper = Join-Path $root 'job-wrapper.ps1'
$jobStubs = @'
$ErrorActionPreference = 'Stop'
function global:Read-TestWorld { [IO.File]::ReadAllText($env:DEFECT_WORLD) | ConvertFrom-Json -AsHashtable -DateKind String }
function global:Save-TestWorld { param($World) [IO.File]::WriteAllText($env:DEFECT_WORLD, (ConvertTo-Json -InputObject $World -Depth 8)) }
function global:Add-TestChange { param($World, [string]$Line) $World.log = @($World.log) + $Line }
function global:Open-TestSession { param([string]$Command, [switch]$NoLogin) [pscustomobject]@{ Test = $true } }
function global:Close-TestSession { param([object]$Session) }
function global:ConvertTo-TestTask {
	param([string]$Key, $Task)
	[pscustomobject]@{ P9_PK = $Key; P9_Sequence = $Task.seq; P9_Type = $Task.type; P9_Status = $Task.status; P9_Description = $Task.desc; P9_GS_NKAssignedStaffMember = $Task.staff; P9_SystemCreateTimeUtc = '2026-12-01T00:00:00Z'; P9_FH_ProcessHeader = $Task.workflow; P9_ParentID = $Task.parent }
}
function global:Get-TestReviewTask { param($Session, [string]$TaskId) $t = (Read-TestWorld).tasks[$TaskId]; if ($t) { ConvertTo-TestTask $TaskId $t } }
function global:Get-TestWorkItem {
	param($Session, [string]$Value)
	$number = $Value.Trim().ToUpperInvariant()
	$item = (Read-TestWorld).workItems[$number]
	if ($item) { [pscustomobject]@{ Key = $item.key; Number = $number; Title = $item.title; Link = "https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/WorkItem/$($item.key)?lang=en-gb" } }
}
function global:Get-TestJobTasks {
	param($Session, [string]$JobId)
	$w = Read-TestWorld
	@(foreach ($key in @($w.tasks.Keys)) { if ($w.tasks[$key].parent -eq $JobId) { ConvertTo-TestTask $key $w.tasks[$key] } }) | Sort-Object { [int]$_.P9_Sequence }
}
# The title of a workflow, the notes of a task with their hash, and the completion check.
function global:Invoke-TestGlow {
	param($Session, [string]$Method, [string]$Path, [string]$Body, [string]$What)
	$w = Read-TestWorld
	if ($Method -eq 'GET' -and $Path -match '^/pave/workflows/([^/]+)$') { return [pscustomobject]@{ title = $w.workflows[$Matches[1]] } }
	if ($Method -eq 'GET' -and $Path -match '^/cw1api/pave/tasks/([^/]+)/notes$') {
		$notes = [string]$w.tasks[$Matches[1]].notes
		return [pscustomobject]@{ content = $notes; hash = "hash-$($notes.Length)" }
	}
	if ($Method -eq 'GET' -and $Path -match '^/cw1api/pave/tasks/([^/]+)/complete/pre-check$') {
		return [pscustomobject]@{ isContainmentBarrierAnswerRequired = $false; actualDurationInMinutes = 0; isActualDurationRequired = $true }
	}
	throw "test: unexpected request $Method $Path"
}
# The notes of a task, and its completion: ediProd completes only a task with an assignee.
function global:Invoke-TestPaveChange {
	param($Session, [string]$Path, [object]$Body, [string]$What, [string]$Method = 'POST')
	$w = Read-TestWorld
	if ($Method -eq 'POST' -and $Path -match '^/cw1api/pave/tasks/([^/]+)/notes$') {
		$id = $Matches[1]
		if ($w.failNotes) { throw 'ediProd did not add to the notes: test refusal of the notes' }
		if ($Body.PreviousHash -ne "hash-$(([string]$w.tasks[$id].notes).Length)") { throw 'test: the notes changed' }
		Add-TestChange $w "notes $id $($Body.NewNotes)"
		$w.tasks[$id].notes = [string]$Body.NewNotes
		Save-TestWorld $w
		return
	}
	if ($Method -eq 'POST' -and $Path -match '^/cw1api/pave/tasks/([^/]+)/complete$') {
		$id = $Matches[1]
		if (-not $w.tasks[$id].staff) { throw 'ediProd did not complete the task: test: the task has no assignee' }
		Add-TestChange $w "complete $id $(ConvertTo-Json -InputObject $Body -Compress)"
		$w.tasks[$id].status = 'CLS'
		Save-TestWorld $w
		return
	}
	throw "test: unexpected change $Method $Path"
}
function global:Invoke-TestTaskAction {
	param($Session, [string]$TaskId, [string]$Action)
	$w = Read-TestWorld
	Add-TestChange $w "$Action $TaskId"
	if ($Action -eq 'claim') { $w.tasks[$TaskId].staff = 'AEM' }
	Save-TestWorld $w
}
# The edi CLI: the read of the defect cause of the work item, and the update, which sets both tasks.
function global:Invoke-TestEdi {
	param([string[]]$Arguments, [int]$TimeoutSeconds)
	$w = Read-TestWorld
	$line = $Arguments -join ' '
	if ($line -eq "--format json --fields changeType,defectCausedBy workitem get $($env:DEFECT_JOB)") {
		$d = $w.defect
		$caused = if ($d.checkin -or $d.review) { [ordered]@{ introducedInWorkitem = $d.wi; introducedInCheckin = [ordered]@{ taskId = $d.checkin; description = 'x' }; firstMissedReview = [ordered]@{ taskId = $d.review; description = 'y' } } } else { [ordered]@{} }
		return [pscustomobject]@{ Code = 0; Output = (ConvertTo-Json -InputObject ([ordered]@{ changeType = $d.changeType; defectCausedBy = $caused }) -Depth 5); Error = '' }
	}
	if ($Arguments.Count -eq 8 -and ($Arguments[0..3] -join ' ') -eq "workitem defect update $($env:DEFECT_JOB)" -and $Arguments[4] -eq '--introduced-in-checkin-task-id' -and $Arguments[6] -eq '--first-missed-review-task-id') {
		if ($w.failDefect) { return [pscustomobject]@{ Code = 1; Output = ''; Error = 'Error: test refusal of the defect details' } }
		Add-TestChange $w "defect $($Arguments[5]) $($Arguments[7])"
		$w.defect.checkin = $Arguments[5]
		$w.defect.review = $Arguments[7]
		$w.defect.wi = 'recorded'
		Save-TestWorld $w
		return [pscustomobject]@{ Code = 0; Output = 'Updated.'; Error = '' }
	}
	throw "test: unexpected edi $line"
}
function global:Invoke-TestEdiChecked {
	param([string[]]$Arguments, [string]$What)
	$result = Invoke-TestEdi $Arguments
	if ($result.Code) { throw "edi could not $What (exit code $($result.Code)): $($result.Error)" }
	$result.Output
}
# Crikey: the check-ins of a work item, and the repositories of a check-in.
function global:New-TestCrikeyClient { $client = [pscustomobject]@{}; $client | Add-Member -MemberType ScriptMethod -Name Dispose -Value { } -PassThru }
function global:Get-TestCheckIns {
	param($Client, $Crikey, [string]$WorkItem)
	$w = Read-TestWorld
	if ($w.crikeyFails) { throw 'Crikey did not answer: test' }
	@($w.checkIns | Where-Object { $_.workItem -eq $WorkItem } | ForEach-Object { [pscustomobject]@{ HeaderId = $_.header; ProcessTask = $_.task; Finished = $_.finished; Title = $_.title; TestResults = 'https://crikey.test/x'; PullRequests = @($_.pullRequests | ForEach-Object { [pscustomobject]$_ }) } })
}
function global:Get-TestCheckInRepositories {
	param($Client, $Crikey, [string]$HeaderId)
	$w = Read-TestWorld
	@($w.checkIns | Where-Object { $_.header -eq $HeaderId } | ForEach-Object { $_.repositories } | Where-Object { $_ } | ForEach-Object { [pscustomobject]$_ })
}
Set-Alias Open-PaveTaskSession Open-TestSession -Scope Global
Set-Alias Close-GlowSession Close-TestSession -Scope Global
Set-Alias Get-PaveReviewTask Get-TestReviewTask -Scope Global
Set-Alias Get-PaveWorkItem Get-TestWorkItem -Scope Global
Set-Alias Get-PaveJobTasks Get-TestJobTasks -Scope Global
Set-Alias Invoke-Glow Invoke-TestGlow -Scope Global
Set-Alias Invoke-PaveChange Invoke-TestPaveChange -Scope Global
Set-Alias Invoke-PaveTaskAction Invoke-TestTaskAction -Scope Global
Set-Alias Invoke-EdiCli Invoke-TestEdi -Scope Global
Set-Alias Invoke-EdiCliChecked Invoke-TestEdiChecked -Scope Global
Set-Alias New-CrikeyClient New-TestCrikeyClient -Scope Global
Set-Alias Get-CrikeyCheckIns Get-TestCheckIns -Scope Global
Set-Alias Get-CrikeyCheckInRepositories Get-TestCheckInRepositories -Scope Global
'@
Set-Content -LiteralPath $jobWrapper -Encoding utf8 -Value (@(". '$($testBarrier.Replace("'", "''"))'", $jobStubs, "& (Join-Path `$PSScriptRoot 'scripts\Common\DefectCauseJob.ps1') @args", 'exit $LASTEXITCODE') -join "`n")

# ---- The data of DefectCause ----

$jobFolder = Join-Path $environment.Tmp "ediProd.WIs\$($job)_Test_job"
$contextFolder = Join-Path $root 'ctx\Context'
$null = New-Item -ItemType Directory -Force $contextFolder
[IO.File]::WriteAllText((Join-Path $contextFolder 'WI_Description.md'), "The description.`n")
$copyFolder = Join-Path $root 'copies\Test\7'
$null = New-Item -ItemType Directory -Force $copyFolder
# The local clone of the repository of the fix.
$clone = Join-Path $root 'GitHub\WiseTechGlobal\Test'
$null = New-Item -ItemType Directory -Force (Join-Path $clone '.git')
$worktree = Join-Path $root 'wt\Test\AEM_WI01234567-Fix'
$null = New-Item -ItemType Directory -Force $worktree
$workFolder = Join-Path $jobFolder 'Impl\Fix_the_sort_of_the_definitions'
function Write-Work {
	param([string]$PullRequest = $pullRequest)
	$null = New-Item -ItemType Directory -Force $workFolder
	$work = [ordered]@{
		schemaVersion = 2; kind = 'impl'; title = "$job $dash Fix the sort of the definitions"; job = $job; workflows = @([ordered]@{ key = $workflow; title = 'Fix the sort of the definitions' })
		worktree = $worktree; branch = 'AEM/WI01234567-Fix'; base = 'abc1234'; pullRequest = $(if ($PullRequest) { $PullRequest }); moreRepositories = @(); sessions = [ordered]@{ Claude = 'c'; Codex = 'x' }
	}
	[IO.File]::WriteAllText((Join-Path $workFolder 'impl.json'), (ConvertTo-Json -InputObject $work -Depth 5))
}
$investigationFolder = Join-Path $jobFolder 'Investigation\Sort'
$null = New-Item -ItemType Directory -Force $investigationFolder
[IO.File]::WriteAllText((Join-Path $investigationFolder 'investigation.json'), (ConvertTo-Json -InputObject ([ordered]@{ title = 'Sort'; workflow = [ordered]@{ key = $workflow } })))
[IO.File]::WriteAllText((Join-Path $investigationFolder 'Investigation.md'), "# Investigation`n")

# The fixture of a run: the task, and what the stubs give.
function Write-Fixture {
	param(
		[string]$Key = $task, [string]$Type = 'IDC', [string]$WorkflowTitle = 'Fix the sort of the definitions', [string]$JobNumber = $job, [object[]]$TaskPullRequests = @(),
		[string]$Context = $contextFolder, [hashtable]$Copies = @{ $pullRequest = $copyFolder }, [string[]]$Open = @(), [hashtable]$Branches = @{}, [object[]]$Search = @(), [switch]$SearchFails
	)
	$value = [ordered]@{
		task = [ordered]@{
			Key = $Key; Url = "https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/ProcessTaskForJob/$($Key)?lang=en-gb"; Type = $Type; Title = 'Identify Defect Cause'; Sequence = 280; Status = 'ASN'
			Workflow = [ordered]@{ Key = $workflow; Title = $WorkflowTitle }; Job = [ordered]@{ Key = $jobKey; Number = $JobNumber; Title = 'Test job'; Link = $jobLink }; Notes = $null
			PullRequests = @($TaskPullRequests | ForEach-Object { [ordered]@{ Url = $_; Source = 'the notes of the task' } })
		}
		context = $(if ($Context) { $Context }); copies = $Copies; open = @($Open); branches = $Branches; search = @($Search); searchFails = [bool]$SearchFails
	}
	[IO.File]::WriteAllText($env:DEFECT_FIXTURE, (ConvertTo-Json -InputObject $value -Depth 6))
}
# Runs DefectCause. Returns the exit code, the output, the log of the stubs, the arguments of the division of the tab, the
# script of the pane of Codex, the message of Codex (the start file .right), and whether the pane got the stop file.
function Invoke-Cause {
	param([object[]]$Arguments)
	Remove-Item -LiteralPath $env:DEFECT_LOG -ErrorAction SilentlyContinue
	Get-ChildItem -LiteralPath $environment.Tmp -Filter 'defectcause-*' -File | Where-Object { $_.Extension -ne '.lock' } | Remove-Item -ErrorAction SilentlyContinue
	$run = Invoke-TestScript $causeWrapper $Arguments
	$lines = @(if (Test-Path -LiteralPath $env:DEFECT_LOG) { [IO.File]::ReadAllLines($env:DEFECT_LOG) })
	$divisions = @($lines | Where-Object { $_ -match '^Tab .*? :: (\[.*\])$' } | ForEach-Object { $null = $_ -match '^Tab (.*?) :: (\[.*\])$'; [pscustomobject]@{ Title = $Matches[1]; Arguments = @(ConvertFrom-Json $Matches[2]) } })
	$right = Get-ChildItem -LiteralPath $environment.Tmp -Filter 'defectcause-*.right' -File | Select-Object -First 1
	[pscustomobject]@{
		Code = $run.Code; Text = $run.Text; Log = $lines; Divisions = $divisions
		Scripts = @(if ($divisions.Count) { Get-TestPaneScripts $divisions[0].Arguments })
		Prompt = $(if ($right) { [IO.File]::ReadAllText($right.FullName) } else { '' })
		Stopped = [bool](Get-ChildItem -LiteralPath $environment.Tmp -Filter 'defectcause-*.right.stop' -File | Select-Object -First 1)
	}
}
# Whether a run started nothing: no TakeTask, no background command, no session, and no division of the tab.
function Test-NoStart {
	param([object]$Run)
	-not @($Run.Log | Where-Object { $_ -match '^(Tab|Background|TakeTask|CodexSession) ' }).Count
}
function Get-Sessions { param([object]$Run) @($Run.Log | Where-Object { $_.StartsWith('CodexSession ') }) }
$causeFolder = Join-Path $jobFolder 'DefectCause\Fix_the_sort_of_the_definitions'
$stateFile = Join-Path $causeFolder 'defect.json'
function Get-CauseState { param([string]$Path = $stateFile) [IO.File]::ReadAllText($Path) | ConvertFrom-Json -AsHashtable -DateKind String }
function Set-CauseState { param([scriptblock]$Change) $s = Get-CauseState; & $Change $s; [IO.File]::WriteAllText($stateFile, (ConvertTo-Json -InputObject $s -Depth 10)) }
$stepScript = Join-Path $copy 'Common\DefectCauseJob.ps1'

# ---- DefectCause: -WhatIf ----

Write-Work
Write-Fixture
$r = Invoke-Cause @('-Task', $task, '-WhatIf')
Assert-Test '-WhatIf: the plan shows the task, the fix, and a new session, and starts nothing' (
	$r.Code -eq 0 -and $r.Text.Contains('Task:      IDC Identify Defect Cause (ASN)') -and $r.Text.Contains("Fix:       $pullRequest") -and $r.Text.Contains('Session:   a new Codex session') -and
	$r.Text.Contains('WhatIf: DefectCause changed nothing.') -and (Test-NoStart $r) -and -not (Test-Path -LiteralPath $causeFolder)) "$($r.Text)`n$($r.Log -join "`n")"

# ---- DefectCause: a new run with a work of Impl ----

$r = Invoke-Cause @('-Task', $task)
$state = Get-CauseState
$sessionId = [string]$state.sessions.Codex
$sessions = @(Get-Sessions $r)
Assert-Test 'new: DefectCause ends without an error' ($r.Code -eq 0) $r.Text
Assert-Test 'new: TakeTask and GetContext run, and GetPR saves the pull request without a copy' (
	$r.Log -contains "TakeTask $task DefectCause" -and $r.Log -contains "Background GetContext.ps1 $job -NoLogin" -and $r.Log -contains "Background GetPR.ps1 $pullRequest -Job $job") ($r.Log -join "`n")
Assert-Test 'new: the Codex session is new, in the folder of the run, with the title of the tab' ($sessions.Count -eq 1 -and $sessions[0] -eq "CodexSession $causeFolder | $job $dash Defect cause |  | $sessionId") ($sessions -join "`n")
Assert-Test 'new: the tab divides once, with the title and the color' (
	$r.Divisions.Count -eq 1 -and $r.Divisions[0].Title -eq "$job $dash Defect cause" -and ($r.Divisions[0].Arguments -contains '--tabColor') -and ($r.Divisions[0].Arguments -contains '#808000') -and
	@($r.Divisions[0].Arguments | Where-Object { $_ -eq 'split-pane' }).Count -eq 1) (ConvertTo-Json $r.Divisions -Depth 4)
$paneScript = [string]$r.Scripts[0]
Assert-Test 'new: the pane runs Codex alone, in the folder of the run, with the session' (
	$r.Scripts.Count -eq 1 -and -not (Get-TestParseErrors $paneScript).Count -and $paneScript.Contains('codex') -and $paneScript.Contains('resume') -and $paneScript.Contains('gpt-6.3-astra') -and
	$paneScript.Contains($sessionId) -and $paneScript.Contains($causeFolder) -and -not $paneScript.Contains('claude')) $paneScript
$prompt = $r.Prompt
Assert-Test 'new: the prompt has the job, the task, the folder, the result file, and the steps' (
	$prompt.StartsWith("Установи причину дефекта, который исправляет work item $job") -and $prompt.Contains("IDC «Identify Defect Cause», https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/ProcessTaskForJob/$task") -and
	$prompt.Contains("$job «Test job», $jobLink") -and $prompt.Contains("Папка этой работы: ``$causeFolder``") -and $prompt.Contains("``$(Join-Path $causeFolder 'Result.json')``") -and
	$prompt.Contains("pwsh -NoProfile -File '$stepScript' tasks -WorkItem <номер WI>") -and $prompt.Contains("pwsh -NoProfile -File '$stepScript' tasks -WorkItem WI00001001") -and
	$prompt.Contains("pwsh -NoProfile -File '$stepScript' publish -Folder '$causeFolder'``") -and $prompt.Contains("""task"": ""$task""")) $prompt
Assert-Test 'new: the prompt has the context, the copy of the pull request, the work, the investigation, and the clone' (
	$prompt.Contains((Join-Path $contextFolder 'WI_Description.md')) -and $prompt.Contains("- $pullRequest $dash копия: ``$copyFolder``") -and $prompt.Contains("Работа Impl ``$workFolder``") -and
	$prompt.Contains("ветка ``AEM/WI01234567-Fix``") -and $prompt.Contains((Join-Path $investigationFolder 'Investigation.md')) -and $prompt.Contains("``WiseTechGlobal/Test``: локальный клон ``$clone``")) $prompt
Assert-Test 'new: the prompt has no placeholder, and is in the folder of the run' (-not (Test-TestPlaceholders $prompt) -and [IO.File]::ReadAllText((Join-Path $causeFolder 'Prompt.md')) -eq $prompt) $prompt
Assert-Test 'new: defect.json has the job, the task, the pull request, the work, the session, and the phase' (
	$state.kind -eq 'defectCause' -and $state.job -eq $job -and $state.jobKey -eq $jobKey -and $state.jobLink -eq $jobLink -and $state.task.key -eq $task -and $state.task.type -eq 'IDC' -and
	$state.workflow.key -eq $workflow -and @($state.pullRequests)[0] -eq $pullRequest -and @($state.works)[0] -eq $workFolder -and $sessionId -and $state.phase -eq 'research' -and
	$state.title -eq "$job $dash Defect cause") (ConvertTo-Json $state -Depth 5)
Assert-Test 'new: the top pane has the links of the work item, of the task, and of the pull request' (
	$r.Text.Contains("Work item") -and $r.Text.Contains($jobLink) -and $r.Text.Contains("https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/ProcessTaskForJob/$task") -and
	$r.Text.Contains("$job Test job") -and $r.Text -match "Pull request\s+$([regex]::Escape($pullRequest))" -and -not $r.Stopped) $r.Text
$lockPath = Join-Path $environment.Tmp "defectcause-task-$task.lock"
$free = try { $stream = [IO.File]::Open($lockPath, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None); $stream.Dispose(); $true } catch { $false }
Assert-Test 'new: the lock file of the task is free after the run' $free $lockPath

# ---- DefectCause: the session continues ----

# The copy of the pull request is in the folder of the job now: GetPR does not run again.
$jobCopy = Join-Path $jobFolder 'GitHub.PRs\Test\7'
$null = New-Item -ItemType Directory -Force $jobCopy
[IO.File]::WriteAllText((Join-Path $jobCopy 'pr.json'), '{}')
$r = Invoke-Cause @('-Task', $task, '-NoLogin')
Assert-Test 'continue: Codex continues its session without a new one, and GetPR does not run' (
	$r.Code -eq 0 -and -not (Get-Sessions $r).Count -and ([string]$r.Scripts[0]).Contains($sessionId) -and -not @($r.Log | Where-Object { $_.StartsWith('Background GetPR.ps1') }).Count -and
	$r.Text.Contains("Codex continues the session of the task: $sessionId")) "$($r.Text)`n$($r.Log -join "`n")"
Assert-Test 'continue: the short prompt has the folder and the steps, with -NoLogin' (
	$r.Prompt.StartsWith("Продолжаем поиск причины дефекта work item $job") -and $r.Prompt.Contains("``$causeFolder``") -and $r.Prompt.Contains("' tasks -NoLogin -WorkItem <номер WI>") -and
	$r.Prompt.Contains("publish -Folder '$causeFolder' -NoLogin``") -and -not (Test-TestPlaceholders $r.Prompt) -and (Test-Path -LiteralPath (Join-Path $causeFolder 'Prompt_Continue.md'))) $r.Prompt
Assert-Test 'continue: defect.json records the resume and keeps the session' (@((Get-CauseState).resumedAt).Count -eq 1 -and (Get-CauseState).sessions.Codex -eq $sessionId) (ConvertTo-Json (Get-CauseState) -Depth 5)

Write-Fixture -Open @($sessionId)
$r = Invoke-Cause @('-Task', $task)
Assert-Test 'continue: another pane runs the session' ($r.Code -eq 1 -and $r.Text.Contains("Another pane runs the Codex session of this task ($sessionId)") -and (Test-NoStart $r)) $r.Text
Write-Fixture

$lock = [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
try { $r = Invoke-Cause @('-Task', $task) } finally { $lock.Dispose() }
Assert-Test 'lock: another run for the task stops' ($r.Code -eq 1 -and $r.Text.Contains('Another DefectCause runs for this task') -and (Test-NoStart $r)) $r.Text

# ---- DefectCause: a published cause ----

Set-CauseState {
	param($s)
	$s.phase = 'published'
	$s.published = [ordered]@{
		at = '2026-12-02T10:00:00Z'; workItem = 'WI01000001'; workItemTitle = 'Add the sort'; workItemLink = 'https://ediprod.test/source'
		checkin = 'CHK Queue for DAT Completion  https://ediprod.test/checkin'; review = 'CBC Code Review of Functionality (with CB)  https://ediprod.test/review'
		commit = 'abcdef0123456789abcdef0123456789abcdef01'; pullRequest = 'https://github.com/WiseTechGlobal/Test/pull/3'
	}
}
$r = Invoke-Cause @('-Task', $task)
Assert-Test 'published: DefectCause shows the result, and starts nothing' (
	$r.Code -eq 0 -and $r.Text.Contains('The defect cause is published for this task.') -and $r.Text.Contains('Cause:     WI01000001 Add the sort  https://ediprod.test/source') -and
	$r.Text.Contains('Check-in:  CHK Queue for DAT Completion') -and $r.Text.Contains('Review:    CBC Code Review of Functionality (with CB)') -and $r.Text.Contains('Commit:    abcdef0123456789abcdef0123456789abcdef01') -and
	$r.Text.Contains('Source PR: https://github.com/WiseTechGlobal/Test/pull/3') -and (Test-NoStart $r)) "$($r.Text)`n$($r.Log -join "`n")"
$r = Invoke-Cause @('-Task', $task, '-Fresh')
$fresh = Get-CauseState
Assert-Test '-Fresh: a new session with the whole prompt, and the record of the publish is gone' (
	$r.Code -eq 0 -and (Get-Sessions $r).Count -eq 1 -and $fresh.sessions.Codex -ne $sessionId -and $fresh.phase -eq 'research' -and -not $fresh.Contains('published') -and
	$r.Prompt.StartsWith('Установи причину дефекта') -and ([string]$r.Scripts[0]).Contains([string]$fresh.sessions.Codex)) "$($r.Text)`n$(ConvertTo-Json $fresh -Depth 5)"

# ---- DefectCause: the pull requests of the notes and of the branch, and a context that is not saved ----

# The work has no pull request in its record: the branch has one. The notes of the task have one more, with a copy that
# GetPR does not give.
Write-Work -PullRequest ''
Write-Fixture -Key $secondTask -WorkflowTitle 'Coding' -TaskPullRequests @($notesPullRequest) -Branches @{ $worktree = $branchPullRequest } -Context '' -Copies @{ $branchPullRequest = $copyFolder }
$r = Invoke-Cause @('-Task', $secondTask)
$secondFolder = Join-Path $jobFolder 'DefectCause\Test_job'
Assert-Test 'branch: the pull request of the branch and of the notes, in a folder with the name of the job' (
	$r.Code -eq 0 -and $r.Log -contains "BranchPR $worktree" -and (Test-Path -LiteralPath (Join-Path $secondFolder 'defect.json')) -and
	(@((Get-CauseState (Join-Path $secondFolder 'defect.json')).pullRequests) -join ' ') -eq "$branchPullRequest $notesPullRequest") "$($r.Text)`n$($r.Log -join "`n")"
Assert-Test 'branch: the prompt tells the copy that GetPR did not give, the repository without a clone, and the context that is not saved' (
	$r.Prompt.Contains("- $branchPullRequest $dash копия: ``$copyFolder``") -and $r.Prompt.Contains("- $notesPullRequest $dash копии нет: сохрани её командой ``GetPR $notesPullRequest -Job $job``") -and
	$r.Prompt.Contains('`WiseTechGlobal/Other`: локального клона нет.') -and $r.Prompt.Contains("Контекст не сохранился: сохрани его командой ``GetContext $job``") -and
	$r.Text.Contains('GetContext did not save the context') -and $r.Text.Contains("GetPR gave no copy of $notesPullRequest") -and -not (Test-TestPlaceholders $r.Prompt)) "$($r.Text)`n$($r.Prompt)"

# ---- DefectCause: the search of GitHub, and a task without a pull request ----

Remove-Item -LiteralPath $workFolder -Recurse -Force
Remove-Item -LiteralPath $investigationFolder -Recurse -Force
$found = 'https://github.com/WiseTechGlobal/Test/pull/21'
$search = @(
	[ordered]@{ title = "$job Fix the sort"; state = 'closed'; html_url = $found; pull_request = [ordered]@{ merged_at = '2026-12-01T10:00:00Z' } }
	[ordered]@{ title = "$($job)9 Another job"; state = 'open'; html_url = 'https://github.com/WiseTechGlobal/Test/pull/22'; pull_request = [ordered]@{ merged_at = $null } }
	[ordered]@{ title = "$job Closed without a merge"; state = 'closed'; html_url = 'https://github.com/WiseTechGlobal/Test/pull/23'; pull_request = [ordered]@{ merged_at = $null } }
)
Write-Fixture -Key $thirdTask -Type 'CDF' -WorkflowTitle 'Coding 2' -Search $search -Copies @{ $found = $copyFolder }
$r = Invoke-Cause @('-Task', $thirdTask)
$thirdFolder = Join-Path $jobFolder 'DefectCause\Test_job_2'
Assert-Test 'search: GitHub gives the pull request with the number of the job, open or merged' (
	$r.Code -eq 0 -and @($r.Log | Where-Object { $_.StartsWith('GitHub -X GET search/issues -f q=WI01234567 org:WiseTechGlobal is:pr in:title') }).Count -eq 1 -and
	(@((Get-CauseState (Join-Path $thirdFolder 'defect.json')).pullRequests) -join ' ') -eq $found -and $r.Prompt.Contains("- $found $dash копия")) "$($r.Text)`n$($r.Log -join "`n")"
Assert-Test 'search: a task of another type gets a notice, and the prompt tells that the job has no works' (
	$r.Text.Contains('DefectCause is for the tasks Identify Defect Cause (IDC): this task is CDF.') -and $r.Prompt.Contains('Работ Impl и расследований этой задачи нет') -and -not (Test-TestPlaceholders $r.Prompt)) "$($r.Text)`n$($r.Prompt)"

Write-Fixture -Key $fourthTask -WorkflowTitle 'Coding 3' -SearchFails
$r = Invoke-Cause @('-Task', $fourthTask)
Assert-Test 'no pull request: a notice, a row of the top pane, and the prompt tells Codex to look for the fix' (
	$r.Code -eq 0 -and $r.Text.Contains("GitHub gave no pull requests of $($job)") -and $r.Text.Contains('DefectCause found no pull request of the fix: Codex looks for it.') -and
	$r.Text.Contains('none found: Codex looks for the fix') -and $r.Prompt.Contains('PR исправления не нашёлся') -and $r.Prompt.Contains('Клон репозитория исправления найди сам') -and
	-not (Test-TestPlaceholders $r.Prompt)) "$($r.Text)`n$($r.Prompt)"

# ---- DefectCause: wrong tasks ----

Write-Fixture -JobNumber 'CS01234567'
$r = Invoke-Cause @('-Task', $task)
Assert-Test 'incident: only a work item has the form' ($r.Code -eq 1 -and $r.Text.Contains('The task is a task of CS01234567: only a work item has the form of the defect cause.') -and (Test-NoStart $r)) $r.Text
$r = Invoke-Cause @('-Task', 'not-a-task')
Assert-Test 'a text that is not a task stops' ($r.Code -eq 1 -and $r.Text.Contains("'not-a-task' is not the key or the ediProd link of a task.")) $r.Text
$r = Invoke-Cause @('-Task', $task, '-TabColor', 'green')
Assert-Test 'a wrong color stops' ($r.Code -eq 1 -and $r.Text.Contains('-TabColor must be a color as #RRGGBB')) $r.Text

# ---- The data of DefectCauseJob ----

$sourceJob = 'WI01000001'
$sourceKey = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc'
$otherJob = 'WI01000002'
$otherKey = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd'
$emptyJob = 'WI01000003'
$emptyKey = 'dddddddd-dddd-4ddd-8ddd-eeeeeeeeeeee'
$reasonsKey = 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee'
$codingFlow = 'ffffffff-ffff-4fff-8fff-000000000001'
$reviewFlow = 'ffffffff-ffff-4fff-8fff-000000000002'
$reasonFlow = 'ffffffff-ffff-4fff-8fff-000000000003'
$checkin = '22222222-2222-4222-8222-000000000001'
$review = '22222222-2222-4222-8222-000000000002'
$firstReview = '22222222-2222-4222-8222-000000000003'
$openReview = '22222222-2222-4222-8222-000000000004'
$coding = '22222222-2222-4222-8222-000000000005'
$build = '22222222-2222-4222-8222-000000000006'
$openCheckin = '22222222-2222-4222-8222-000000000007'
$otherCheckin = '22222222-2222-4222-8222-000000000008'
$otherReview = '22222222-2222-4222-8222-000000000009'
$reason = '22222222-2222-4222-8222-00000000000a'
$sourceCommit = 'abcdef0123456789abcdef0123456789abcdef01'
$sourcePullRequest = 'https://github.com/WiseTechGlobal/Test/pull/3'
$sourceLink = "https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/WorkItem/$($sourceKey)?lang=en-gb"
function Get-TaskLink { param([string]$Key) "https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/ProcessTaskForJob/$($Key)?lang=en-gb" }

function Write-World {
	param([string]$Staff = '', [string]$Status = 'ASN', [string]$ChangeType = 'FIX', [switch]$FailNotes, [switch]$CrikeyFails)
	$tasks = [ordered]@{
		$task = [ordered]@{ seq = 280; type = 'IDC'; status = $Status; desc = 'Identify Defect Cause'; staff = $Staff; notes = '<p>Earlier</p>'; workflow = $workflow; parent = $jobKey }
		$coding = [ordered]@{ seq = 260; type = 'CDF'; status = 'CLS'; desc = 'Coding of Functionality'; staff = 'DEV'; notes = ''; workflow = $codingFlow; parent = $sourceKey }
		$firstReview = [ordered]@{ seq = 300; type = 'CBC'; status = 'CLS'; desc = 'Code Review of Functionality (with CB)'; staff = 'REV'; notes = ''; workflow = $codingFlow; parent = $sourceKey }
		$review = [ordered]@{ seq = 320; type = 'CBC'; status = 'CLS'; desc = 'Code Review of Functionality (with CB)'; staff = 'REV'; notes = ''; workflow = $codingFlow; parent = $sourceKey }
		$build = [ordered]@{ seq = 330; type = 'AS0'; status = 'CLS'; desc = 'Aspect Review Only Build'; staff = 'DAT'; notes = ''; workflow = $codingFlow; parent = $sourceKey }
		$openReview = [ordered]@{ seq = 400; type = 'CBF'; status = 'ASN'; desc = 'Functional Review (with CB)'; staff = 'REV'; notes = ''; workflow = $codingFlow; parent = $sourceKey }
		$checkin = [ordered]@{ seq = 500; type = 'CHK'; status = 'CLS'; desc = 'Queue for DAT Completion'; staff = 'DAT'; notes = ''; workflow = $reviewFlow; parent = $sourceKey }
		$openCheckin = [ordered]@{ seq = 510; type = 'CH0'; status = 'ASN'; desc = 'Queue for DAT Completion'; staff = 'DAT'; notes = ''; workflow = $reviewFlow; parent = $sourceKey }
		$otherCheckin = [ordered]@{ seq = 500; type = 'CHK'; status = 'CLS'; desc = 'Queue for DAT Completion'; staff = 'DAT'; notes = ''; workflow = $reasonFlow; parent = $otherKey }
		$otherReview = [ordered]@{ seq = 320; type = 'CBC'; status = 'CLS'; desc = 'Code Review of Functionality (with CB)'; staff = 'REV'; notes = ''; workflow = $reasonFlow; parent = $otherKey }
		$reason = [ordered]@{ seq = 30; type = 'CH0'; status = 'CLS'; desc = 'Defect caused by third party'; staff = 'SYS'; notes = ''; workflow = $reasonFlow; parent = $reasonsKey }
	}
	$world = [ordered]@{
		workItems = [ordered]@{
			$job = [ordered]@{ key = $jobKey; title = 'Test job' }; $sourceJob = [ordered]@{ key = $sourceKey; title = 'Add the sort' }; $otherJob = [ordered]@{ key = $otherKey; title = 'Another job' }
			$emptyJob = [ordered]@{ key = $emptyKey; title = 'A job without closed tasks' }; 'WI00001001' = [ordered]@{ key = $reasonsKey; title = 'PLACEHOLDER FOR OLD DEFECT CONTAINMENT WORK ITEMS' }
		}
		tasks = $tasks
		workflows = [ordered]@{ $codingFlow = 'Coding'; $reviewFlow = 'Review'; $reasonFlow = 'List of reasons' }
		defect = [ordered]@{ changeType = $ChangeType; checkin = $null; review = $null; wi = $null }
		checkIns = @([ordered]@{
			workItem = $sourceJob; header = '99999999-9999-4999-8999-999999999999'; task = $checkin; finished = '2026-10-05T08:00:00Z'; title = "$sourceJob Add the sort"
			pullRequests = @([ordered]@{ Repository = 'WiseTechGlobal/Test'; Number = 3 })
			repositories = @([ordered]@{ Repository = 'WiseTechGlobal/Test'; Url = 'https://github.com/WiseTechGlobal/Test'; PullRequest = 3; Commit = $sourceCommit })
		})
		crikeyFails = [bool]$CrikeyFails; failNotes = [bool]$FailNotes; failDefect = $false; log = @()
	}
	[IO.File]::WriteAllText($env:DEFECT_WORLD, (ConvertTo-Json -InputObject $world -Depth 8))
}
function Get-World { [IO.File]::ReadAllText($env:DEFECT_WORLD) | ConvertFrom-Json -AsHashtable -DateKind String }
function Set-World { param([scriptblock]$Change) $w = Get-World; & $Change $w; [IO.File]::WriteAllText($env:DEFECT_WORLD, (ConvertTo-Json -InputObject $w -Depth 8)) }
function Get-Changes { @((Get-World).log) }

$publishFolder = Join-Path $root 'publish'
$publishState = Join-Path $publishFolder 'defect.json'
function Write-PublishState {
	$null = New-Item -ItemType Directory -Force $publishFolder
	$value = [ordered]@{
		schemaVersion = 1; kind = 'defectCause'; title = "$job $dash Defect cause"; job = $job; jobKey = $jobKey; jobTitle = 'Test job'; jobLink = $jobLink; workflow = [ordered]@{ key = $workflow; title = 'Fix' }
		task = [ordered]@{ key = $task; type = 'IDC'; title = 'Identify Defect Cause'; url = (Get-TaskLink $task) }; pullRequests = @($pullRequest); sessions = [ordered]@{ Codex = 'x' }; phase = 'research'
	}
	[IO.File]::WriteAllText($publishState, (ConvertTo-Json -InputObject $value -Depth 6))
}
function Write-Result {
	param([hashtable]$Change = @{})
	$value = [ordered]@{
		task = $task; workItem = $sourceJob; checkinTask = $checkin; reviewTask = $review; commit = $sourceCommit; pullRequest = $sourcePullRequest
		summary = 'The sort compared the names with the current culture. WI01000001 added it, and the code review did not ask for an ordinal comparison.'
	}
	foreach ($name in $Change.Keys) { $value[$name] = $Change[$name] }
	[IO.File]::WriteAllText((Join-Path $publishFolder 'Result.json'), (ConvertTo-Json -InputObject $value))
}
function Get-PublishState { [IO.File]::ReadAllText($publishState) | ConvertFrom-Json -AsHashtable -DateKind String }
function Invoke-Publish { param([object[]]$Arguments) Invoke-TestScript $jobWrapper (@('publish', '-Folder', $publishFolder) + $Arguments) }
function Invoke-Tasks { param([string]$Number) Invoke-TestScript $jobWrapper @('tasks', '-WorkItem', $Number) }
# A run with a problem of the result: exit code 1, the texts, and no change.
function Assert-Refusal {
	param([string]$What, [hashtable]$Change, [string[]]$Texts)
	Write-PublishState
	Write-Result $Change
	$run = Invoke-Publish
	$missing = @($Texts | Where-Object { -not $run.Text.Contains($_) })
	Assert-Test "refusal: $What" ($run.Code -eq 1 -and -not $missing.Count -and $run.Text.Contains('The step changed nothing.') -and -not (Get-Changes).Count -and (Get-PublishState).phase -eq 'research') "$($run.Text)`nmissing: $($missing -join ' | ')"
}

# ---- DefectCauseJob tasks ----

Write-World
$r = Invoke-Tasks $sourceJob
Assert-Test 'tasks: the work item, and its check-in of Crikey with the task, the pull request, and the commit' (
	$r.Code -eq 0 -and $r.Text.Contains("$sourceJob Add the sort") -and $r.Text.Contains($sourceLink) -and $r.Text.Contains("2026-10-05  task $checkin  $sourceJob Add the sort") -and
	$r.Text.Contains("https://github.com/WiseTechGlobal/Test/pull/3 commit $sourceCommit")) $r.Text
Assert-Test 'tasks: the closed check-in and review tasks of each workflow, without the open tasks, the coding task, and the build' (
	$r.Text.Contains("Workflow ""Coding"" ($codingFlow)") -and $r.Text.Contains("Workflow ""Review"" ($reviewFlow)") -and $r.Text -match "review\s+300 CBC\s+$firstReview  Code Review of Functionality \(with CB\)" -and
	$r.Text -match "review\s+320 CBC\s+$review" -and $r.Text -match "check-in\s+500 CHK\s+$checkin  Queue for DAT Completion" -and
	-not $r.Text.Contains($openReview) -and -not $r.Text.Contains($openCheckin) -and -not $r.Text.Contains($coding) -and -not $r.Text.Contains($build)) $r.Text

Set-World { param($w) $w.crikeyFails = $true }
$r = Invoke-Tasks $sourceJob.ToLowerInvariant()
Assert-Test 'tasks: a problem of Crikey is a notice, and the tasks show' ($r.Code -eq 0 -and $r.Text.Contains('Crikey gave no check-ins (Crikey did not answer: test)') -and $r.Text -match "check-in\s+500 CHK\s+$checkin") $r.Text
Set-World { param($w) $w.crikeyFails = $false }
$r = Invoke-Tasks $otherJob
Assert-Test 'tasks: a work item without a check-in in Crikey' ($r.Code -eq 0 -and $r.Text.Contains('Crikey has no check-in of this work item on master') -and $r.Text.Contains($otherCheckin)) $r.Text
$r = Invoke-Tasks 'WI00001001'
Assert-Test 'tasks: the list of reasons' ($r.Code -eq 0 -and $r.Text.Contains('Give the key of one task as checkinTask and as reviewTask:') -and $r.Text.Contains("  $reason  Defect caused by third party") -and -not $r.Text.Contains('Crikey')) $r.Text
$r = Invoke-Tasks $emptyJob
Assert-Test 'tasks: a work item without closed check-in and review tasks' ($r.Code -eq 0 -and $r.Text.Contains('The work item has no closed check-in or review task') -and $r.Text.Contains('Defect caused by WI with no closed causable tasks')) $r.Text
$r = Invoke-Tasks 'WI09999999'
Assert-Test 'tasks: an unknown work item' ($r.Code -eq 1 -and $r.Text.Contains('ediProd has no work item WI09999999.')) $r.Text
$r = Invoke-Tasks 'CS01234567'
Assert-Test 'tasks: a number that is not of a work item' ($r.Code -eq 1 -and $r.Text.Contains('Give -WorkItem: the number of the work item that introduced the defect')) $r.Text
$r = Invoke-TestScript $jobWrapper @('other')
Assert-Test 'a step that is not a step' ($r.Code -eq 1 -and $r.Text.Contains('Give a step: tasks or publish.')) $r.Text

# ---- DefectCauseJob publish: the problems ----

$r = Invoke-TestScript $jobWrapper @('publish', '-Folder', (Join-Path $root 'nothing'))
Assert-Test 'publish: a folder without defect.json' ($r.Code -eq 1 -and $r.Text.Contains('is not the folder of a run of DefectCause: it has no defect.json.')) $r.Text
Write-PublishState
Remove-Item -LiteralPath (Join-Path $publishFolder 'Result.json') -ErrorAction SilentlyContinue
$r = Invoke-Publish
Assert-Test 'publish: no result' ($r.Code -eq 1 -and $r.Text.Contains('Result.json does not exist: write the result first.') -and -not (Get-Changes).Count) $r.Text

Assert-Refusal 'the form of the result' @{ task = $secondTask; workItem = $job; checkinTask = 'x'; summary = ''; commit = 'not a hash'; pullRequest = 'https://example.com/pull/1' } @(
	"task must be the key of the task of this run, $task.", "workItem is $job, the work item of the fix", 'checkinTask must be the key of a task (a GUID)', 'summary is empty',
	'commit must be the hash of a commit, or null.', 'pullRequest must be the link of a pull request on GitHub, or null.', 'Result.json has 6 problems')
Assert-Refusal 'a summary in Russian' @{ summary = 'Сортировка сравнивала имена.' } @('summary must be in English', 'Result.json has 1 problem:')
Assert-Refusal 'an unknown work item' @{ workItem = 'WI09999999' } @('ediProd has no work item WI09999999.')
Assert-Refusal 'a check-in task of another work item' @{ checkinTask = $otherCheckin } @("checkinTask, CHK Queue for DAT Completion, is not a task of $($sourceJob)")
Assert-Refusal 'a check-in task that is not closed' @{ checkinTask = $openCheckin } @('checkinTask, CH0 Queue for DAT Completion, has the status ASN: the form takes a closed task.')
Assert-Refusal 'a check-in task that is not a check-in' @{ checkinTask = $coding } @('checkinTask, CDF Coding of Functionality, is not a check-in task')
Assert-Refusal 'an unknown review task' @{ reviewTask = '22222222-2222-4222-8222-0000000000ff' } @('ediProd has no task 22222222-2222-4222-8222-0000000000ff (reviewTask).')
Assert-Refusal 'a review task that is not closed' @{ reviewTask = $openReview } @('reviewTask, CBF Functional Review (with CB), has the status ASN: the form takes a closed task.')
Assert-Refusal 'the check-in task as the review' @{ reviewTask = $checkin } @('reviewTask is the check-in task: give the review task (containment barrier) that missed the defect.')
Assert-Refusal 'a review task that is not a review' @{ reviewTask = $build } @('reviewTask, AS0 Aspect Review Only Build, is not a review task (containment barrier)')
Assert-Refusal 'a review task of a third work item' @{ reviewTask = $otherReview } @("reviewTask, CBC Code Review of Functionality (with CB), is not a task of $sourceJob or of the list of reasons WI00001001.")

Write-World -ChangeType 'NEW'
Assert-Refusal 'a work item that is not a fix' @{} @("$job has the change type NEW: edi records a defect cause only for FIX, ISS, AMN work items.")
Write-World
Set-World { param($w) $w.defect.checkin = $otherCheckin; $w.defect.review = $otherReview; $w.defect.wi = $otherJob }
Assert-Refusal 'another cause that the work item has' @{} @("$job has another defect cause already, of $($otherJob): edi does not replace it.")

# ---- DefectCauseJob publish: a full run ----

Write-World
Write-PublishState
Write-Result
$r = Invoke-Publish @('-WhatIf')
Assert-Test 'publish: -WhatIf shows the plan and changes nothing' (
	$r.Code -eq 0 -and $r.Text.Contains("WhatIf: Record in $($job): Defect Introduced in WI = $sourceJob Add the sort; Defect Introduced in Checkin = CHK Queue for DAT Completion; First CB that Missed Defect = CBC Code Review of Functionality (with CB).") -and
	$r.Text.Contains('WhatIf: Add the result to the notes of the task IDC Identify Defect Cause.') -and $r.Text.Contains('WhatIf: Assign the task to you (it has no assignee), and complete the task IDC Identify Defect Cause with Actual Duration 14 min.') -and
	-not (Get-Changes).Count -and (Get-PublishState).phase -eq 'research') $r.Text

$r = Invoke-Publish
$changes = @(Get-Changes)
$state = Get-PublishState
$notes = [string](Get-World).tasks[$task].notes
Assert-Test 'publish: the cause, the note, the claim, and the completion with 14 minutes, in this order' (
	$r.Code -eq 0 -and $changes.Count -eq 4 -and $changes[0] -eq "defect $checkin $review" -and $changes[1].StartsWith("notes $task <p>Earlier</p><p><strong>Defect cause</strong></p>") -and
	$changes[2] -eq "claim $task" -and $changes[3] -eq "complete $task {""ActualDurationInMinutes"":14}") "$($r.Text)`n$($changes -join "`n")"
Assert-Test 'publish: the note has the work item, both tasks, the commit, the pull request, and the summary' (
	$notes.Contains("<a href=""$([Net.WebUtility]::HtmlEncode($sourceLink))"">$sourceJob Add the sort</a>") -and $notes.Contains("<a href=""$([Net.WebUtility]::HtmlEncode((Get-TaskLink $checkin)))"">CHK Queue for DAT Completion</a>") -and
	$notes.Contains("<a href=""$([Net.WebUtility]::HtmlEncode((Get-TaskLink $review)))"">CBC Code Review of Functionality (with CB)</a>") -and
	$notes.Contains("commit <a href=""https://github.com/WiseTechGlobal/Test/commit/$sourceCommit"">abcdef0123</a>") -and $notes.Contains("pull request <a href=""$sourcePullRequest"">$sourcePullRequest</a>") -and
	$notes.Contains('The sort compared the names with the current culture.')) $notes
Assert-Test 'publish: defect.json has the phase and the record' (
	$state.phase -eq 'published' -and $state.published.workItem -eq $sourceJob -and $state.published.checkinTask -eq $checkin -and $state.published.reviewTask -eq $review -and
	$state.published.commit -eq $sourceCommit -and $state.published.pullRequest -eq $sourcePullRequest -and $state.published.workItemLink -eq $sourceLink -and
	$state.published.review -eq "CBC Code Review of Functionality (with CB)  $(Get-TaskLink $review)") (ConvertTo-Json $state -Depth 5)
Assert-Test 'publish: the output has the cause and the task' (
	$r.Text.Contains('Published.') -and $r.Text.Contains("Work item: $jobLink") -and $r.Text.Contains("Cause:     $sourceJob Add the sort  $sourceLink") -and
	$r.Text.Contains("Check-in:  CHK Queue for DAT Completion  $(Get-TaskLink $checkin)") -and $r.Text.Contains('Task:      completed with Actual Duration 14 min')) $r.Text

# edi gives the keys in upper case: they are the same tasks.
Set-World { param($w) $w.defect.checkin = $checkin.ToUpperInvariant(); $w.defect.review = $review.ToUpperInvariant() }
$r = Invoke-Publish
Assert-Test 'publish: a second run changes nothing' (
	$r.Code -eq 0 -and (Get-Changes).Count -eq 4 -and $r.Text.Contains("$job has this defect cause already.") -and $r.Text.Contains('Task:      the status CLS before the publish: not changed')) "$($r.Text)`n$((Get-Changes) -join "`n")"
$r = Invoke-Publish @('-WhatIf')
Assert-Test 'publish: the plan after the publish has no change' (
	$r.Code -eq 0 -and $r.Text.Contains("WhatIf: $job has this defect cause already: no change.") -and $r.Text.Contains('have the result already: no change.') -and $r.Text.Contains('has the status CLS: the step does not complete it.')) $r.Text

# The published cause shows in DefectCause.
Write-Fixture
[IO.File]::WriteAllText($stateFile, (ConvertTo-Json -InputObject (Get-PublishState) -Depth 10))
$r = Invoke-Cause @('-Task', $task)
Assert-Test 'published: DefectCause shows the record of the publish step' (
	$r.Code -eq 0 -and $r.Text.Contains("Cause:     $sourceJob Add the sort  $sourceLink") -and $r.Text.Contains("Review:    CBC Code Review of Functionality (with CB)  $(Get-TaskLink $review)") -and
	$r.Text.Contains("Commit:    $sourceCommit") -and (Test-NoStart $r)) $r.Text

# ---- DefectCauseJob publish: a problem in the middle, and the run after it ----

Write-World -Staff 'AEM' -Status 'SUS' -FailNotes
Write-PublishState
Write-Result
$r = Invoke-Publish
Assert-Test 'problem: the step stops at the notes, and the cause stays' ($r.Code -eq 1 -and $r.Text.Contains('test refusal of the notes') -and (Get-Changes).Count -eq 1 -and @(Get-Changes)[0] -eq "defect $checkin $review" -and (Get-PublishState).phase -eq 'research') "$($r.Text)`n$((Get-Changes) -join "`n")"
Set-World { param($w) $w.failNotes = $false }
$r = Invoke-Publish
$changes = @(Get-Changes)
Assert-Test 'problem: the run after it does only the rest, without a claim of a task with an assignee' (
	$r.Code -eq 0 -and $changes.Count -eq 3 -and $changes[1].StartsWith("notes $task ") -and $changes[2] -eq "complete $task {""ActualDurationInMinutes"":14}" -and
	$r.Text.Contains("$job has this defect cause already.") -and (Get-PublishState).phase -eq 'published') "$($r.Text)`n$($changes -join "`n")"

Write-World -Staff 'AEM'
Write-PublishState
Write-Result
Set-World { param($w) $w.failDefect = $true }
$r = Invoke-Publish
Assert-Test 'problem: edi refuses the cause, and nothing changes' ($r.Code -eq 1 -and $r.Text.Contains("edi could not record the defect cause of $job") -and $r.Text.Contains('test refusal of the defect details') -and -not (Get-Changes).Count) $r.Text

# ---- DefectCauseJob publish: the list of reasons, and a closed task ----

Write-World -Staff 'AEM'
Write-PublishState
Write-Result @{ workItem = 'WI00001001'; checkinTask = $reason; reviewTask = $reason; commit = $null; pullRequest = $null }
$r = Invoke-Publish
$changes = @(Get-Changes)
$notes = [string](Get-World).tasks[$task].notes
Assert-Test 'reason: one task of the list of reasons goes into both fields' (
	$r.Code -eq 0 -and $changes.Count -eq 3 -and $changes[0] -eq "defect $reason $reason" -and $notes.Contains('CH0 Defect caused by third party</a>.</p>') -and
	-not $notes.Contains('First containment barrier') -and -not $notes.Contains('Introduced by')) "$($r.Text)`n$notes"

# A check-in of a work item with a reason as the review: nobody could catch the defect.
Write-World -Status 'CLS' -Staff 'AEM'
Write-PublishState
Write-Result @{ reviewTask = $reason; commit = 'ABCDEF0'; pullRequest = $null }
$r = Invoke-Publish
$changes = @(Get-Changes)
$notes = [string](Get-World).tasks[$task].notes
Assert-Test 'reason as the review: the cause and the note, and a closed task stays' (
	$r.Code -eq 0 -and $changes.Count -eq 2 -and $changes[0] -eq "defect $checkin $reason" -and $notes.Contains('First containment barrier that missed the defect:') -and
	$notes.Contains('<p>Introduced by commit abcdef0.</p>') -and $r.Text.Contains('Task:      the status CLS before the publish: not changed')) "$($r.Text)`n$notes"

Complete-Test
