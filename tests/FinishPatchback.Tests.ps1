# FinishPatchback.ps1: the check of the files of a run and of the worktree (-Check: a good run, each problem, and the
# warning of a build that did not pass), the plan (-WhatIf) without a change, the stop without an answer, a full run (the
# push to origin, the pull request, the link in the notes of the open review and DAT tasks, the completion of the task,
# patchback.json, Finish.json, and the link as the last line), a second run without a change, the problems that leave the
# other steps done (a containment barrier, a completion that ediProd refuses, notes that edi refuses), an open pull
# request that the run uses, a pull request of an earlier run that is not open now, a branch on origin at another commit,
# and the lock of one run at a time.
# A scratch copy of the scripts, a scratch repository with a local bare origin (a release branch, and a patch branch
# with one commit after the base), and a scratch folder of a run. A wrapper script with the barrier replaces ediProd, the
# edi CLI, and the GitHub CLI with functions that work on a scratch state file (FP_WORLD) and record each change in its
# log. git is the real one: it pushes only to the scratch origin.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'FinishPatchback'
$null = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
$origin = Join-Path $root 'origin.git'
$workflow = '0fe8d29a-bbbf-4f9b-a2fb-afce2318971b'
$env:FP_WORLD = Join-Path $root 'world.json'
$env:FP_ORIGIN = $origin
$env:FP_WORKFLOW = $workflow

$wrapper = Join-Path $root 'wrapper.ps1'
(". '$testBarrier'`n" + @'
# The state of the fake ediProd and GitHub: the tasks with their notes, the pull requests, the switches of the problems,
# the sessions, and the log of the changes. The functions use the .NET file API: with -WhatIf, a cmdlet would not write.
function global:Read-TestWorld { [IO.File]::ReadAllText($env:FP_WORLD) | ConvertFrom-Json -AsHashtable }
function global:Save-TestWorld { param($World) [IO.File]::WriteAllText($env:FP_WORLD, (ConvertTo-Json -InputObject $World -Depth 8)) }
function global:Add-TestChange { param($World, [string]$Line) $World.log = @($World.log) + $Line }
function global:Open-TestPaveTaskSession {
	param([string]$Command, [switch]$NoLogin)
	$w = Read-TestWorld
	$w.sessions = @($w.sessions) + "$Command NoLogin=$([bool]$NoLogin)"
	Save-TestWorld $w
	if ($w.noSession) { throw "ediProd does not accept the sign-in of the edi CLI. Run EdiLogin or 'edi login', then run $Command again." }
	[pscustomobject]@{ Test = $true }
}
function global:Close-TestGlowSession { param($Session) }
function global:ConvertTo-TestTask {
	param([string]$Key, $Task)
	[pscustomobject]@{ P9_PK = $Key; P9_Sequence = $Task.seq; P9_Type = $Task.type; P9_Status = $Task.status; P9_Description = $Task.desc; P9_GS_NKAssignedStaffMember = $Task.staff; P9_SystemCreateTimeUtc = '2026-11-27T00:08:00Z'; P9_FH_ProcessHeader = $env:FP_WORKFLOW; P9_ParentID = 'job-1' }
}
function global:Get-TestPaveODataRecords {
	param([object]$Session, [string]$Path, [string]$Filter, [string[]]$Select, [string]$OrderBy, [int]$Top, [string]$What)
	$w = Read-TestWorld
	if ($Path -eq '/odata/BufferManagement/BMWorkflowTasks' -and $Filter -match '^P9_PK eq (\S+)$') {
		$t = $w.tasks[$Matches[1]]
		if ($t) { ConvertTo-TestTask $Matches[1] $t }
		return
	}
	throw "test: unexpected query $Path $Filter"
}
function global:Get-TestPaveWorkflowTasks {
	param($Session, [string]$WorkflowId)
	if ($WorkflowId -ne $env:FP_WORKFLOW) { throw "test: unexpected workflow $WorkflowId" }
	$w = Read-TestWorld
	@(foreach ($key in @($w.tasks.Keys)) { ConvertTo-TestTask $key $w.tasks[$key] }) | Sort-Object { [int]$_.P9_Sequence }
}
# The completion check of ediProd, in the form of 2026-11-30.
function global:Invoke-TestGlow {
	param($Session, [string]$Method, [string]$Path, [string]$Body, [string]$What)
	$w = Read-TestWorld
	if ($Method -eq 'GET' -and $Path -match '^/cw1api/pave/tasks/([^/]+)/complete/pre-check$') {
		# barrierFrom: the check tells the barrier only from that call on, such as after the plan.
		$w.checks = [int]$w.checks + 1
		Save-TestWorld $w
		$required = [bool]$w.barrier -or ($w.barrierFrom -and $w.checks -ge [int]$w.barrierFrom)
		return [pscustomobject]@{ isContainmentBarrierAnswerRequired = $required; actualDurationInMinutes = 98; isActualDurationRequired = $false; isResourceUnderReviewRequired = $true; containmentBarrierDetails = $null }
	}
	throw "test: unexpected request $Method $Path"
}
function global:Invoke-TestPaveChange {
	param($Session, [string]$Path, [object]$Body, [string]$What, [string]$Method = 'POST')
	$w = Read-TestWorld
	if ($Method -eq 'POST' -and $Path -match '^/cw1api/pave/tasks/([^/]+)/complete$') {
		if ($w.refuse) { throw "ediProd did not $What (HTTP 400): The task is not in progress" }
		Add-TestChange $w "complete $($Matches[1]) $(ConvertTo-Json -InputObject $Body -Compress)"
		$w.tasks[$Matches[1]].status = 'CLS'
		Save-TestWorld $w
		return
	}
	throw "test: unexpected change $Method $Path"
}
function global:Read-TestPaveTaskNotes {
	param($Session, [string]$TaskId, [string]$NotFound, [string]$Command)
	$t = (Read-TestWorld).tasks[$TaskId]
	if (-not $t) { throw $NotFound }
	[string]$t.notes
}
# The edi CLI: only task notes append, which puts the new block before the notes that the task has.
function global:Invoke-TestEdi {
	param([string[]]$Arguments, [int]$TimeoutSeconds)
	$w = Read-TestWorld
	if ($Arguments.Count -eq 6 -and ($Arguments[0..2] -join ' ') -eq 'task notes append' -and $Arguments[4] -eq '--content') {
		$id = $Arguments[3]
		if ($w.failNotes -eq $id) { return [pscustomobject]@{ Code = 1; Output = ''; Error = 'Error: test refusal of the notes' } }
		Add-TestChange $w "edi task notes append $id $($Arguments[5])"
		$w.tasks[$id].notes = "$($Arguments[5])$($w.tasks[$id].notes)"
		Save-TestWorld $w
		return [pscustomobject]@{ Code = 0; Output = 'Prepended notes.'; Error = '' }
	}
	throw "test: unexpected edi $($Arguments -join ' ')"
}
# As Invoke-EdiCliChecked: the output, or an error with the message of edi.
function global:Invoke-TestEdiChecked {
	param([string[]]$Arguments, [string]$What)
	$result = Invoke-TestEdi $Arguments
	if ($result.Code) { throw "edi could not $What (exit code $($result.Code)): $($result.Error)" }
	$result.Output
}
function global:Get-TestLogin { 'me' }
# The GitHub CLI: pr list of the open pull requests of a branch to a base, and pr create, which records the commit of
# the branch on the scratch origin at that moment.
function global:Invoke-TestGitHubCli {
	param([string[]]$Arguments, [string]$What)
	$w = Read-TestWorld
	$option = { param([string]$Name) $at = [array]::IndexOf($Arguments, $Name); if ($at -ge 0) { $Arguments[$at + 1] } }
	$command = $Arguments[0..1] -join ' '
	if ($command -eq 'pr list') {
		if ((& $option '--json') -ne 'number,url,title' -or (& $option '--state') -ne 'open') { throw "test: unexpected gh $($Arguments -join ' ')" }
		$found = @($w.pulls | Where-Object { $_.repo -eq (& $option '--repo') -and $_.head -eq (& $option '--head') -and $_.base -eq (& $option '--base') -and $_.state -eq 'open' } | ForEach-Object { [ordered]@{ number = $_.number; title = $_.title; url = $_.url } })
		return ConvertTo-Json -InputObject $found -Compress
	}
	if ($command -eq 'pr create') {
		if ($w.failCreate) { throw "GitHub did not $($What): test refusal" }
		$number = 100 + @($w.pulls).Count
		$url = "https://github.com/$(& $option '--repo')/pull/$number"
		$originHead = @(& git --git-dir $env:FP_ORIGIN rev-parse --verify --quiet "refs/heads/$(& $option '--head')" 2>$null)[0]
		$pull = @{ number = $number; url = $url; repo = (& $option '--repo'); head = (& $option '--head'); base = (& $option '--base'); title = (& $option '--title'); body = [IO.File]::ReadAllText((& $option '--body-file')); state = 'open'; originHead = "$originHead" }
		Add-TestChange $w "gh $($Arguments -join ' ')"
		$w.pulls = @($w.pulls) + $pull
		Save-TestWorld $w
		return $url
	}
	throw "test: unexpected gh $($Arguments -join ' ')"
}
Set-Alias Open-PaveTaskSession Open-TestPaveTaskSession -Scope Global
Set-Alias Close-GlowSession Close-TestGlowSession -Scope Global
Set-Alias Get-PaveODataRecords Get-TestPaveODataRecords -Scope Global
Set-Alias Get-PaveWorkflowTasks Get-TestPaveWorkflowTasks -Scope Global
Set-Alias Invoke-Glow Invoke-TestGlow -Scope Global
Set-Alias Invoke-PaveChange Invoke-TestPaveChange -Scope Global
Set-Alias Read-PaveTaskNotes Read-TestPaveTaskNotes -Scope Global
Set-Alias Invoke-EdiCli Invoke-TestEdi -Scope Global
Set-Alias Invoke-EdiCliChecked Invoke-TestEdiChecked -Scope Global
Set-Alias Get-GitHubLogin Get-TestLogin -Scope Global
Set-Alias Invoke-GitHubCli Invoke-TestGitHubCli -Scope Global
& (Join-Path $PSScriptRoot 'scripts\FinishPatchback.ps1') @args
exit $LASTEXITCODE
'@) | Set-Content -LiteralPath $wrapper -Encoding utf8

# ---- The repository, the folder of the run, and the tasks ----

$release = 'releases/CW1'
$branch = 'qgl-patcher/AEM/CW1/WI0112286778875ed'
$repository = 'WiseTechGlobal/Test'
$null = Invoke-TestGit init -q --bare $origin
$repo = New-TestRepository (Join-Path $root 'wt\CW1') -Branch $release
$null = Invoke-TestGit -C $repo remote add origin $origin
$null = Invoke-TestGit -C $repo push -q origin $release
$base = @(Invoke-TestGit -C $repo rev-parse HEAD)[0]
# A commit that is not on the patch branch: another base, and another head of the branch on origin.
$null = Invoke-TestGit -C $repo switch -q -c foreign
Set-Content -LiteralPath (Join-Path $repo 'a.txt') -Value 'foreign' -Encoding utf8
$null = Invoke-TestGit -C $repo commit -q -am foreign
$foreign = @(Invoke-TestGit -C $repo rev-parse HEAD)[0]
$null = Invoke-TestGit -C $repo switch -q -c $branch $base
Set-Content -LiteralPath (Join-Path $repo 'a.txt') -Value 'two' -Encoding utf8
$null = Invoke-TestGit -C $repo commit -q -am patch
$head = @(Invoke-TestGit -C $repo rev-parse HEAD)[0]
$short = $head.Substring(0, 7)

$folder = Join-Path $root 'job\Patchback\STD_78875ed'
$null = New-Item -ItemType Directory -Force $folder
$master = '78875ed' + ('a' * 33)
$task = '11111111-1111-4111-8111-111111111111'
$review = '22222222-2222-4222-8222-222222222222'
$queue = '33333333-3333-4333-8333-333333333333'
$closedReview = '44444444-4444-4444-8444-444444444444'
$cancelledQueue = '55555555-5555-4555-8555-555555555555'
$testRun = '66666666-6666-4666-8666-666666666666'
$title = 'WI01122867 78875ed STD'
$newUrl = "https://github.com/$repository/pull/100"
$stateFile = Join-Path $folder 'patchback.json'
$finishFile = Join-Path $folder 'Finish.json'

# The workflow of the task: the Manually Patch task in work, the open review and DAT tasks after it, a closed review and a
# cancelled DAT task of an earlier iteration, and a task of another type.
function Get-Tasks {
	param([string]$Status = 'WRK')
	@{
		$task = @{ seq = 822; type = 'COD'; status = $Status; desc = 'Manually Patch STD'; staff = 'AEM'; notes = '' }
		$review = @{ seq = 823; type = 'CBC'; status = 'ASN'; desc = 'Code Review'; staff = $null; notes = '' }
		$queue = @{ seq = 824; type = 'CH2'; status = 'ASN'; desc = 'Queue for DAT patchback to STD'; staff = 'AEM'; notes = '<p>Earlier note</p>' }
		$closedReview = @{ seq = 820; type = 'CBC'; status = 'CLS'; desc = 'Code Review'; staff = 'XYZ'; notes = '' }
		$cancelledQueue = @{ seq = 821; type = 'CH2'; status = 'CAN'; desc = 'Queue for DAT patchback to STD'; staff = $null; notes = '' }
		$testRun = @{ seq = 825; type = 'SH0'; status = 'ASN'; desc = 'Queue for DAT Test Run'; staff = $null; notes = '' }
	}
}
# patchback.json as Patchback writes it. Its list of the following tasks is old: it has only the closed review task.
function Write-RunState {
	param([hashtable]$Change = @{})
	$state = [ordered]@{
		schema = 1; phase = 'resolve'; job = 'WI01122867'; jobTitle = 'Detect fees changed in another session'
		task = $task; taskUrl = "https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/ProcessTaskForJob/$($task)?lang=en-gb"; taskDescription = 'Manually Patch STD'
		workflow = $workflow; workflowTitle = 'Patch STD'; ring = 'STD'; repository = $repository; release = $release; worktree = $repo; branch = $branch; base = $base
		source = [ordered]@{ pullRequest = 74064; url = "https://github.com/$repository/pull/74064"; title = 'WI01122867 - Source'; masterCommit = $master; pickCommit = $master; testResults = 'https://crikey.wtg.zone/TestResults/1' }
		conflicts = @('a.txt'); followingTasks = @([ordered]@{ id = $closedReview; type = 'CBC'; description = 'Code Review' })
		claudeSession = '77777777-7777-4777-8777-777777777777'; context = $null; pullRequestCopy = $null; started = '2026-11-30T10:00:00Z'
	}
	foreach ($key in @($Change.Keys)) { if ($null -eq $Change[$key]) { $state.Remove($key) } else { $state[$key] = $Change[$key] } }
	[IO.File]::WriteAllText($stateFile, (ConvertTo-Json -InputObject $state -Depth 6))
}
function Write-Result {
	param([string]$Outcome = 'ready', [string]$Head = $head, [string]$Build = 'passed', [string]$Schema = '1')
	[IO.File]::WriteAllText((Join-Path $folder 'Result.json'), "{`"schema`":$Schema,`"outcome`":`"$Outcome`",`"head`":`"$Head`",`"build`":`"$Build`",`"summary`":`"One conflict in a.txt, resolved.`"}")
}
function Write-World {
	param([hashtable]$Tasks = (Get-Tasks), [object[]]$Pulls = @(), [switch]$Barrier, [int]$BarrierFrom, [switch]$Refuse, [string]$FailNotes, [switch]$NoSession)
	[IO.File]::WriteAllText($env:FP_WORLD, (ConvertTo-Json -Depth 8 -InputObject @{ tasks = $Tasks; pulls = @($Pulls); barrier = [bool]$Barrier; barrierFrom = $BarrierFrom; checks = 0; refuse = [bool]$Refuse; failNotes = $FailNotes; noSession = [bool]$NoSession; sessions = @(); log = @() }))
}
# A new run: the files of the folder as Patchback and the agent leave them, origin without the patch branch, and the
# fake ediProd and GitHub of the arguments.
function Reset-Run {
	$null = & git --git-dir $origin update-ref -d "refs/heads/$branch" 2>&1
	$global:LASTEXITCODE = 0
	Remove-Item -LiteralPath $finishFile, (Join-Path $folder 'Finish.lock') -ErrorAction SilentlyContinue
	Write-RunState
	Write-Result
	[IO.File]::WriteAllText((Join-Path $folder 'PR.md'), "The text of the PR.`n")
	Write-World @args
}
function Get-World { [IO.File]::ReadAllText($env:FP_WORLD) | ConvertFrom-Json -AsHashtable }
function Set-World { param([scriptblock]$Change) $w = Get-World; & $Change $w; [IO.File]::WriteAllText($env:FP_WORLD, (ConvertTo-Json -InputObject $w -Depth 8)) }
function Get-Changes { @((Get-World).log) }
function Get-RunState { [IO.File]::ReadAllText($stateFile) | ConvertFrom-Json -AsHashtable -DateKind String }
function Get-Records { @([IO.File]::ReadAllText($finishFile) | ConvertFrom-Json) }
function Get-OriginHead {
	$output = @(& git --git-dir $origin rev-parse --verify --quiet "refs/heads/$branch" 2>$null)
	$global:LASTEXITCODE = 0
	if ($output.Count) { [string]$output[0] }
}
function Get-LastLine { param([string]$Text) @($Text -split "`r?`n" | Where-Object { $_.Trim() })[-1] }
function Get-Link { param([string]$Url, [string]$Label = $title) "<p><a href=""$Url"">$Label</a></p>" }
function Invoke-Finish { param([object[]]$Arguments) Invoke-TestScript $wrapper (@($folder) + $Arguments) }
# Whether nothing changed: no change of the fake ediProd and GitHub, no branch on origin, and patchback.json as it was.
function Test-NoChange { -not (Get-Changes).Count -and -not (Get-World).pulls.Count -and -not (Get-OriginHead) -and (Get-RunState).phase -eq 'resolve' }

# ---- The check ----

Reset-Run
$r = Invoke-Finish @('-Check')
Assert-Test 'check: a good run gives OK' ($r.Code -eq 0 -and $r.Text.Trim() -eq 'OK') $r.Text

Write-Result -Outcome 'blocked'
$r = Invoke-Finish @('-Check')
Assert-Test 'check: a blocked result cannot be finished' ($r.Code -eq 1 -and $r.Text.Contains('Result.json has the outcome blocked: FinishPatchback cannot finish a blocked result.') -and $r.Text.Contains('One conflict in a.txt') -and $r.Text -notmatch '(?m)^OK$') $r.Text
Write-Result -Outcome 'done'
$r = Invoke-Finish @('-Check')
Assert-Test 'check: an unknown outcome' ($r.Code -eq 1 -and $r.Text.Contains("Result.json has the outcome 'done': it must be ready or blocked.")) $r.Text
Write-Result

$null = Invoke-TestGit -C $repo switch -q $release
$r = Invoke-Finish @('-Check')
$null = Invoke-TestGit -C $repo switch -q $branch
Assert-Test 'check: the worktree on another branch' ($r.Code -eq 1 -and $r.Text.Contains("is on the branch $release, not on the patch branch $branch of patchback.json.")) $r.Text

Set-Content -LiteralPath (Join-Path $repo 'a.txt') -Value 'three' -Encoding utf8
$r = Invoke-Finish @('-Check')
$null = Invoke-TestGit -C $repo checkout -q -- a.txt
Assert-Test 'check: a tracked file with changes that are not committed' ($r.Code -eq 1 -and $r.Text.Contains('The worktree has 1 tracked file with changes that are not committed: a.txt. Commit the changes of the patch, and undo the others')) $r.Text
Set-Content -LiteralPath (Join-Path $repo 'new.txt') -Value 'new' -Encoding utf8
$r = Invoke-Finish @('-Check')
Remove-Item -LiteralPath (Join-Path $repo 'new.txt')
Assert-Test 'check: an untracked file is no problem' ($r.Code -eq 0 -and $r.Text.Trim() -eq 'OK') $r.Text

Write-Result -Head ('c' * 40)
$r = Invoke-Finish @('-Check')
Assert-Test 'check: the head of the result is not the commit of the worktree' ($r.Code -eq 1 -and $r.Text.Contains("Result.json has the head $('c' * 40), and the worktree is at $head")) $r.Text
Write-Result -Head 'abc'
$r = Invoke-Finish @('-Check')
Assert-Test 'check: a head that is not a commit' ($r.Code -eq 1 -and $r.Text.Contains('Result.json has no valid head')) $r.Text
Write-Result

Write-RunState @{ base = $head }
$r = Invoke-Finish @('-Check')
Assert-Test 'check: no commit after the base' ($r.Code -eq 1 -and $r.Text.Contains("The patch branch has no commit after the base $short of patchback.json: commit the patch.")) $r.Text
Write-RunState @{ base = $foreign }
$r = Invoke-Finish @('-Check')
Assert-Test 'check: a base that is not an ancestor of the head' ($r.Code -eq 1 -and $r.Text.Contains("The base $($foreign.Substring(0, 7)) of patchback.json is not an ancestor of the commit $short of the worktree")) $r.Text
Write-RunState

Remove-Item -LiteralPath (Join-Path $folder 'PR.md')
$r = Invoke-Finish @('-Check')
Assert-Test 'check: no PR.md' ($r.Code -eq 1 -and $r.Text.Contains('PR.md is missing or empty')) $r.Text
[IO.File]::WriteAllText((Join-Path $folder 'PR.md'), " `n")
$r = Invoke-Finish @('-Check')
Assert-Test 'check: an empty PR.md' ($r.Code -eq 1 -and $r.Text.Contains('PR.md is missing or empty')) $r.Text

# Each problem has its line.
Write-Result -Head ('c' * 40)
Set-Content -LiteralPath (Join-Path $repo 'a.txt') -Value 'three' -Encoding utf8
$r = Invoke-Finish @('-Check')
$null = Invoke-TestGit -C $repo checkout -q -- a.txt
$lines = @($r.Text -split "`r?`n" | Where-Object { $_.Trim() })
Assert-Test 'check: three problems, one line each' ($r.Code -eq 1 -and $lines.Count -eq 3 -and $lines[0] -like 'The worktree has 1 tracked file*' -and $lines[1] -like 'Result.json has the head*' -and $lines[2] -like 'PR.md is missing or empty*') $r.Text
[IO.File]::WriteAllText((Join-Path $folder 'PR.md'), "The text of the PR.`n")

foreach ($build in 'not run', 'failed') {
	Write-Result -Build $build
	$r = Invoke-Finish @('-Check')
	Assert-Test "check: the build '$build' gives a warning, and the check passes" ($r.Code -eq 0 -and $r.Text.Contains("WARNING: the build of the result is '$build', not passed") -and (Get-LastLine $r.Text) -eq 'OK') $r.Text
}
Write-Result -Build 'green'
$r = Invoke-Finish @('-Check')
Assert-Test 'check: an unknown build' ($r.Code -eq 1 -and $r.Text.Contains("Result.json has the build 'green': it must be passed, failed, or not run.")) $r.Text
Write-Result

# A patch of a repository without cwsync whose change no build reads: the commit after the base changes only a document.
Set-Content -LiteralPath (Join-Path $repo 'notes.md') -Value 'notes' -Encoding utf8
$null = Invoke-TestGit -C $repo add notes.md
$null = Invoke-TestGit -C $repo commit -q -m 'A document'
$docHead = @(Invoke-TestGit -C $repo rev-parse HEAD)[0]
Write-RunState @{ strategy = 'qgl'; buildRequired = $false; base = $head }
Write-Result -Build 'not run' -Head $docHead
$r = Invoke-Finish @('-Check')
Assert-Test 'check: a build that the patch does not need gives a note, not a warning' ($r.Code -eq 0 -and $r.Text.Contains('NOTE: the build did not run, and the patch does not need it') -and $r.Text -notmatch 'WARNING' -and (Get-LastLine $r.Text) -eq 'OK') $r.Text
# The changes since the base also have a.txt, which a build can read: patchback.json is out of date, and the check warns.
Write-RunState @{ strategy = 'qgl'; buildRequired = $false }
$r = Invoke-Finish @('-Check')
Assert-Test 'check: a change that a build reads after the cherry-pick gives a warning' ($r.Code -eq 0 -and $r.Text.Contains("WARNING: the build of the result is 'not run'") -and $r.Text -notmatch 'NOTE' -and (Get-LastLine $r.Text) -eq 'OK') $r.Text
$null = Invoke-TestGit -C $repo reset -q --hard $head
Write-RunState
Write-Result

# An open patch pull request of another person, which the patch replaces: PR.md must name it.
$replacedUrl = "https://github.com/$repository/pull/12"
Write-RunState @{ otherPullRequests = @([ordered]@{ url = $replacedUrl; title = 'WI01122867 78875ed STD Manual'; author = 'someone' }) }
[IO.File]::WriteAllText((Join-Path $folder 'PR.md'), "The text of the PR.`nReplaces $replacedUrl" + "3`n")
$r = Invoke-Finish @('-Check')
Assert-Test 'check: PR.md without the link of the replaced pull request' ($r.Code -eq 1 -and $r.Text.Contains("PR.md does not name the open pull request $replacedUrl")) $r.Text
[IO.File]::WriteAllText((Join-Path $folder 'PR.md'), "The text of the PR.`nReplaces $replacedUrl`n")
$r = Invoke-Finish @('-Check')
Assert-Test 'check: PR.md with the link of the replaced pull request' ($r.Code -eq 0 -and (Get-LastLine $r.Text) -eq 'OK') $r.Text
Write-RunState
[IO.File]::WriteAllText((Join-Path $folder 'PR.md'), "The text of the PR.`n")

# A cherry-pick that stopped: git keeps CHERRY_PICK_HEAD until its end.
[IO.File]::WriteAllText((Join-Path $repo '.git\CHERRY_PICK_HEAD'), "$foreign`n")
$r = Invoke-Finish @('-Check')
Remove-Item -LiteralPath (Join-Path $repo '.git\CHERRY_PICK_HEAD')
Assert-Test 'check: a cherry-pick in progress' ($r.Code -eq 1 -and $r.Text.Contains('The worktree has a cherry-pick in progress')) $r.Text

[IO.File]::WriteAllText((Join-Path $folder 'Result.json'), '{"schema":1,')
$r = Invoke-Finish @('-Check')
Assert-Test 'check: a result that is not JSON' ($r.Code -eq 1 -and $r.Text.Contains('Result.json is not valid JSON')) $r.Text
Write-Result -Schema '2'
$r = Invoke-Finish @('-Check')
Assert-Test 'check: another schema' ($r.Code -eq 1 -and $r.Text.Contains("Result.json has the schema '2': FinishPatchback reads only the schema 1.")) $r.Text
Remove-Item -LiteralPath (Join-Path $folder 'Result.json')
$r = Invoke-Finish @('-Check')
Assert-Test 'check: no result' ($r.Code -eq 1 -and $r.Text.Contains('Result.json is missing') -and $r.Text.Contains('the agent of the patch writes it')) $r.Text
Write-Result
Write-RunState @{ task = 'x'; base = $null }
$r = Invoke-Finish @('-Check')
Assert-Test 'check: a state file without its values' ($r.Code -eq 1 -and $r.Text.Contains('patchback.json has no valid task, base: Patchback writes them.')) $r.Text
Write-RunState @{ worktree = (Join-Path $root 'no-worktree') }
$r = Invoke-Finish @('-Check')
Assert-Test 'check: no worktree' ($r.Code -eq 1 -and $r.Text.Contains('of patchback.json does not exist.')) $r.Text
Write-RunState @{ worktree = $folder }
$r = Invoke-Finish @('-Check')
Assert-Test 'check: a folder that is not a checkout' ($r.Code -eq 1 -and $r.Text.Contains('of patchback.json is not the folder of a checkout.')) $r.Text
Write-RunState
$w = Get-World
Assert-Test 'check: no read of ediProd or GitHub, and no change' (-not @($w.sessions).Count -and (Test-NoChange) -and -not (Test-Path -LiteralPath $finishFile) -and -not (Test-Path -LiteralPath (Join-Path $folder 'Finish.lock'))) (ConvertTo-Json $w -Depth 6)

# A run with a problem changes nothing.
Write-Result -Outcome 'blocked'
$r = Invoke-Finish @('-Yes', '-NoLogin')
Assert-Test 'a run with a problem stops before the plan' ($r.Code -eq 1 -and $r.Text.Contains('FinishPatchback: The run has 1 problem') -and $r.Text.Contains('cannot finish a blocked result') -and (Test-NoChange) -and -not @((Get-World).sessions).Count) $r.Text

# ---- The plan ----

Reset-Run
$r = Invoke-Finish @('-WhatIf', '-NoLogin')
Assert-Test 'plan: the account, the push, and the pull request' ($r.Code -eq 0 -and $r.Text.Contains("GitHub, as me: push the branch $branch to origin, at the commit $short.") -and $r.Text.Contains("Pull request: create ""$title"" to $release in $repository, with the text of PR.md.")) $r.Text
Assert-Test 'plan: the completion of the task with 29 minutes' ($r.Text.Contains('ediProd: complete the task 822 Manually Patch STD (AEM, WRK) with the actual duration of 29 minutes.')) $r.Text
Assert-Test 'plan: the link for the open review and DAT tasks only' ($r.Text.Contains('add the link of the pull request to the notes of the task 823 Code Review (ASN).') -and $r.Text.Contains('add the link of the pull request to the notes of the task 824 Queue for DAT patchback to STD (AEM, ASN).') -and $r.Text -notmatch 'task 82[015] ') $r.Text
Assert-Test 'plan: no change, no record, and no lock' ((Test-NoChange) -and -not (Test-Path -LiteralPath $finishFile) -and -not (Test-Path -LiteralPath (Join-Path $folder 'Finish.lock')) -and (@((Get-World).sessions) -join ',') -eq 'FinishPatchback NoLogin=True') "$($r.Text)`n$((Get-Changes) -join "`n")"
Write-Result -Build 'not run'
$r = Invoke-Finish @('-WhatIf')
Assert-Test 'plan: the warning of the build, and the sign-in without -NoLogin' ($r.Code -eq 0 -and $r.Text.Contains("WARNING: the build of the result is 'not run'") -and $r.Text.Contains('Result: ready, the build not run.') -and @((Get-World).sessions)[-1] -eq 'FinishPatchback NoLogin=False') $r.Text
Write-Result

# With redirected input, nobody can answer.
$r = Invoke-TestScript $wrapper @($folder, '-NoLogin') -InputLines @() -AllowQuestions
Assert-Test 'no answer: redirected input without -Yes stops after the plan' ($r.Code -eq 1 -and $r.Text.Contains('Plan:') -and $r.Text.Contains('Nobody can answer the question with redirected input') -and (Test-NoChange) -and -not (Test-Path -LiteralPath $finishFile)) $r.Text

# ---- A full run ----

Reset-Run
$before = Get-RunState
$r = Invoke-Finish @('-Yes', '-NoLogin')
$w = Get-World
$changes = @($w.log)
$pull = @($w.pulls)[0]
Assert-Test 'full: exit code 0, and the link is the last line' ($r.Code -eq 0 -and (Get-LastLine $r.Text) -eq $newUrl) $r.Text
Assert-Test 'full: the branch is on origin at the head, before the pull request' ((Get-OriginHead) -eq $head -and $pull.originHead -eq $head) "$(Get-OriginHead) :: $($pull.originHead)"
Assert-Test 'full: one pull request with the repository, the base, the head, the title, and the text of PR.md' (@($w.pulls).Count -eq 1 -and $pull.repo -eq $repository -and $pull.base -eq $release -and $pull.head -eq $branch -and $pull.title -eq $title -and $pull.body -eq "The text of the PR.`n" -and $changes[0] -eq "gh pr create --repo $repository --base $release --head $branch --title $title --body-file $(Join-Path $folder 'PR.md')") ($changes -join "`n")
Assert-Test 'full: the link in the notes of the open review and DAT tasks, before their notes' ($w.tasks[$review].notes -eq (Get-Link $newUrl) -and $w.tasks[$queue].notes -eq "$(Get-Link $newUrl)<p>Earlier note</p>") "$($w.tasks[$review].notes) :: $($w.tasks[$queue].notes)"
Assert-Test 'full: no link in the notes of the closed, cancelled, and other tasks' (-not "$($w.tasks[$closedReview].notes)$($w.tasks[$cancelledQueue].notes)$($w.tasks[$testRun].notes)$($w.tasks[$task].notes)" -and @($changes | Where-Object { $_ -like 'edi *' }).Count -eq 2) ($changes -join "`n")
Assert-Test 'full: the task is complete with 29 minutes, after the notes' ($w.tasks[$task].status -eq 'CLS' -and $changes.Count -eq 4 -and $changes[3] -eq "complete $task {""ActualDurationInMinutes"":29}") ($changes -join "`n")
$after = Get-RunState
$stateText = [IO.File]::ReadAllText($stateFile)
$changed = @($before.Keys | Where-Object { $_ -ne 'phase' -and (ConvertTo-Json -InputObject $before[$_] -Depth 6 -Compress) -cne (ConvertTo-Json -InputObject $after[$_] -Depth 6 -Compress) })
Assert-Test 'full: patchback.json has the phase finished and the link' ($after.phase -eq 'finished' -and $after.patchPullRequest -eq $newUrl) $stateText
Assert-Test 'full: the other properties of patchback.json stay, in their order' (-not $changed.Count -and (@($after.Keys) -join ',') -eq (@($before.Keys) + 'patchPullRequest' -join ',') -and $stateText -match '"conflicts":\s*\[\s*"a\.txt"\s*\]' -and $stateText -match '"context":\s*null' -and $stateText -match '"started":\s*"2026-11-30T10:00:00Z"' -and $stateText -match '"pullRequest":\s*74064') $stateText
$records = Get-Records
Assert-Test 'full: the record of the run' ($records.Count -eq 1 -and $records[0].code -eq 0 -and $records[0].stage -eq 'action' -and $records[0].pullRequest -eq $newUrl -and $records[0].pushed -and $records[0].created -and $records[0].task -eq 'completed' -and $records[0].minutes -eq 29 -and $records[0].head -eq $head -and @($records[0].notes).Count -eq 2 -and -not @($records[0].notes | Where-Object { -not $_.added }).Count -and $records[0].at) ([IO.File]::ReadAllText($finishFile))
Assert-Test 'full: the output tells the steps' ($r.Text.Contains("Pushed the branch $branch to origin.") -and $r.Text.Contains("Created the pull request $newUrl.") -and $r.Text.Contains('Added the link of the pull request to the notes of the task 823 Code Review.') -and $r.Text.Contains('Completed the task 822 Manually Patch STD (AEM) with the actual duration of 29 minutes.')) $r.Text

# ---- A second run ----

$r = Invoke-Finish @('-Yes', '-NoLogin')
$w = Get-World
$records = Get-Records
Assert-Test 'again: exit code 0 and the link, without a change' ($r.Code -eq 0 -and (Get-LastLine $r.Text) -eq $newUrl -and @($w.log).Count -eq 4 -and @($w.pulls).Count -eq 1 -and (Get-OriginHead) -eq $head -and [IO.File]::ReadAllText($stateFile) -ceq $stateText) "$($r.Text)`n$(@($w.log) -join "`n")"
Assert-Test 'again: the plan tells what is there already' ($r.Text.Contains("the branch $branch is already on origin at this head ($short): no push") -and $r.Text.Contains("Pull request: $newUrl ($title) of the branch to $release is open: FinishPatchback uses it") -and $r.Text.Contains('the task 822 Manually Patch STD (AEM, CLS) is already closed: no change.') -and $r.Text.Contains('the notes of the task 823 Code Review (ASN) have the link of the pull request already: no change.')) $r.Text
Assert-Test 'again: the record of the second run' ($records.Count -eq 2 -and $records[1].code -eq 0 -and -not $records[1].pushed -and -not $records[1].created -and $records[1].task -eq 'closed before' -and $records[1].pullRequest -eq $newUrl -and -not @($records[1].notes | Where-Object { $_.added }).Count) ([IO.File]::ReadAllText($finishFile))

# The pull request is merged, and origin deleted the branch: no push, and no second pull request.
Set-World { param($w) $w.pulls[0].state = 'merged' }
$null = & git --git-dir $origin update-ref -d "refs/heads/$branch" 2>&1
$r = Invoke-Finish @('-Yes', '-NoLogin')
$w = Get-World
Assert-Test 'a merged pull request of an earlier run: no push, and no new pull request' ($r.Code -eq 0 -and (Get-LastLine $r.Text) -eq $newUrl -and -not (Get-OriginHead) -and @($w.pulls).Count -eq 1 -and @($w.log).Count -eq 4 -and $r.Text.Contains("the pull request $newUrl of an earlier run is not open now")) "$($r.Text)`n$(@($w.log) -join "`n")"
# The pull request of a run that did not finish is closed before the next run: the record of that run gives it.
Reset-Run -Refuse
$null = Invoke-Finish @('-Yes', '-NoLogin')
Set-World { param($w) $w.refuse = $false; $w.pulls[0].state = 'closed' }
$null = & git --git-dir $origin update-ref -d "refs/heads/$branch" 2>&1
$r = Invoke-Finish @('-Yes', '-NoLogin')
$w = Get-World
Assert-Test 'a closed pull request of a run that did not finish: the record gives it, and the run finishes' ($r.Code -eq 0 -and (Get-LastLine $r.Text) -eq $newUrl -and -not (Get-OriginHead) -and @($w.pulls).Count -eq 1 -and $w.tasks[$task].status -eq 'CLS' -and (Get-RunState).patchPullRequest -eq $newUrl -and $r.Text.Contains("the pull request $newUrl of an earlier run is not open now")) "$($r.Text)`n$(@($w.log) -join "`n")"
# A record at another head is of an earlier patch of the folder: this patch gets its own pull request.
Reset-Run
[IO.File]::WriteAllText($finishFile, (ConvertTo-Json -Depth 4 -InputObject @(@{ stage = 'action'; code = 1; head = ('f' * 40); pullRequest = "https://github.com/$repository/pull/5" })))
$r = Invoke-Finish @('-Yes', '-NoLogin')
Assert-Test 'a record at another head does not count: a push and a new pull request' ($r.Code -eq 0 -and (Get-LastLine $r.Text) -eq $newUrl -and (Get-OriginHead) -eq $head -and @((Get-World).pulls).Count -eq 1 -and (Get-Records).Count -eq 2) $r.Text

# ---- A task with a containment barrier ----

Reset-Run -Barrier
$r = Invoke-Finish @('-Yes', '-NoLogin')
$w = Get-World
$records = Get-Records
Assert-Test 'barrier: exit code 1, and the task stays open' ($r.Code -eq 1 -and $w.tasks[$task].status -eq 'WRK' -and -not @($w.log | Where-Object { $_ -like 'complete *' }).Count -and $r.Text.Contains('The task 822 Manually Patch STD (AEM) needs the answer of a containment barrier, which FinishPatchback does not give: complete the task in ediProd.')) $r.Text
Assert-Test 'barrier: the pull request and the notes are done, and the message tells them' ((Get-OriginHead) -eq $head -and @($w.pulls).Count -eq 1 -and $w.tasks[$review].notes -eq (Get-Link $newUrl) -and $w.tasks[$queue].notes.StartsWith((Get-Link $newUrl)) -and $r.Text.Contains("FinishPatchback: FinishPatchback pushed the branch $branch to origin, created the pull request $newUrl, and added its link to the notes of 823 Code Review and 824 Queue for DAT patchback to STD (AEM), but did not finish. The task ") -and $r.Text.Contains('Then run FinishPatchback again')) $r.Text
Assert-Test 'barrier: the run is not finished, and the record has the link and the error' ((Get-RunState).phase -eq 'resolve' -and -not (Get-RunState).Contains('patchPullRequest') -and $records.Count -eq 1 -and $records[0].code -eq 1 -and $records[0].pullRequest -eq $newUrl -and $records[0].task -eq 'not completed' -and $records[0].error -like '*containment barrier*') ([IO.File]::ReadAllText($finishFile))
$r = Invoke-Finish @('-WhatIf', '-NoLogin')
Assert-Test 'barrier: the plan tells that the task stays open' ($r.Code -eq 0 -and $r.Text.Contains('needs the answer of a containment barrier: FinishPatchback does not complete it')) $r.Text
# The user completes the task in ediProd: the next run finishes.
Set-World { param($w) $w.tasks[$task].status = 'CLS' }
$r = Invoke-Finish @('-Yes', '-NoLogin')
$w = Get-World
Assert-Test 'barrier: the next run finishes without a second pull request or link' ($r.Code -eq 0 -and (Get-LastLine $r.Text) -eq $newUrl -and @($w.pulls).Count -eq 1 -and @($w.log).Count -eq 3 -and (Get-RunState).phase -eq 'finished' -and (Get-RunState).patchPullRequest -eq $newUrl) "$($r.Text)`n$(@($w.log) -join "`n")"
# The check of the plan does not tell the barrier, and the check before the completion does: Complete-PaveTask stops.
Reset-Run -BarrierFrom 3
$r = Invoke-Finish @('-Yes', '-NoLogin')
$w = Get-World
Assert-Test 'barrier only at the completion: the task stays open' ($r.Code -eq 1 -and [int]$w.checks -eq 3 -and $w.tasks[$task].status -eq 'WRK' -and -not @($w.log | Where-Object { $_ -like 'complete *' }).Count -and $r.Text.Contains('needs the answer of a containment barrier, which FinishPatchback does not give') -and @($w.log | Where-Object { $_ -like 'edi *' }).Count -eq 2) "$($r.Text)`n$(@($w.log) -join "`n")"

# ---- A completion that ediProd refuses ----

Reset-Run -Tasks (Get-Tasks 'SUS') -Refuse
$r = Invoke-Finish @('-Yes', '-NoLogin')
$w = Get-World
Assert-Test 'refused: exit code 1 with the message of ediProd and the advice to start the task' ($r.Code -eq 1 -and $r.Text.Contains('but did not finish. ediProd did not complete the task (HTTP 400): The task is not in progress. The task 822 Manually Patch STD (AEM) has the status SUS, not WRK: when ediProd needs a task in work, start the task in ediProd') -and $r.Text.Contains("TakeTask $task -Start") -and $w.tasks[$task].status -eq 'SUS') $r.Text
Assert-Test 'refused: the pull request and the notes are done' (@($w.pulls).Count -eq 1 -and $r.Text.Contains("created the pull request $newUrl") -and $w.tasks[$review].notes -eq (Get-Link $newUrl) -and $w.tasks[$queue].notes.StartsWith((Get-Link $newUrl)) -and (Get-RunState).phase -eq 'resolve') $r.Text
$r = Invoke-Finish @('-WhatIf', '-NoLogin')
Assert-Test 'refused: the plan of a suspended task with an assignee has no doubt' ($r.Code -eq 0 -and $r.Text.Contains('complete the task 822 Manually Patch STD (AEM, SUS) with the actual duration of 29 minutes.') -and -not $r.Text.Contains('ediProd can refuse')) $r.Text
# ediProd completes a working, suspended, or assigned task with an assignee: the plan tells the doubt of another task.
Set-World { param($w) $w.tasks[$task].status = 'OPN'; $w.tasks[$task].staff = $null }
$r = Invoke-Finish @('-WhatIf', '-NoLogin')
Assert-Test 'refused: the plan tells that ediProd can refuse a task that is not assigned' ($r.Code -eq 0 -and $r.Text.Contains("complete the task 822 Manually Patch STD (OPN) with the actual duration of 29 minutes. The task has the status OPN and no assignee: ediProd can refuse the completion") -and $r.Text.Contains("Then start the task (TakeTask $task -Start), and run FinishPatchback again.")) $r.Text
Set-World { param($w) $w.refuse = $false; $w.tasks[$task].status = 'WRK'; $w.tasks[$task].staff = 'AEM' }
$r = Invoke-Finish @('-Yes', '-NoLogin', '-Minutes', '12')
$w = Get-World
Assert-Test 'refused: the next run completes the task with -Minutes, and nothing twice' ($r.Code -eq 0 -and (Get-LastLine $r.Text) -eq $newUrl -and @($w.pulls).Count -eq 1 -and @($w.log | Where-Object { $_ -like 'edi *' }).Count -eq 2 -and @($w.log)[-1] -eq "complete $task {""ActualDurationInMinutes"":12}" -and (Get-RunState).phase -eq 'finished') "$($r.Text)`n$(@($w.log) -join "`n")"

# ---- Notes that edi refuses ----

Reset-Run -FailNotes $review
$r = Invoke-Finish @('-Yes', '-NoLogin')
$w = Get-World
Assert-Test 'a refused note: the other steps run, and the message tells what is left' ($r.Code -eq 1 -and -not $w.tasks[$review].notes -and $w.tasks[$queue].notes.StartsWith((Get-Link $newUrl)) -and $w.tasks[$task].status -eq 'CLS' -and $r.Text.Contains('completed the task 822 Manually Patch STD (AEM) with 29 minutes, but did not finish. edi could not add the link') -and $r.Text.Contains("Add the link $newUrl to the notes of the task 823 Code Review in ediProd") -and (Get-RunState).phase -eq 'resolve') $r.Text
Set-World { param($w) $w.failNotes = $null }
$r = Invoke-Finish @('-Yes', '-NoLogin')
$w = Get-World
Assert-Test 'a refused note: the next run adds only that link' ($r.Code -eq 0 -and $w.tasks[$review].notes -eq (Get-Link $newUrl) -and $w.tasks[$queue].notes -eq "$(Get-Link $newUrl)<p>Earlier note</p>" -and @($w.log | Where-Object { $_ -like 'complete *' }).Count -eq 1 -and @($w.pulls).Count -eq 1 -and (Get-RunState).phase -eq 'finished') "$($r.Text)`n$(@($w.log) -join "`n")"

# ---- An open pull request of the branch ----

# The branch is on origin, and GitHub has its pull request. The review task has the link from the user, and the DAT task
# has the link of another pull request, whose number starts with the same digits.
$oldUrl = "https://github.com/$repository/pull/7"
$tasks = Get-Tasks
$tasks[$review].notes = "<p><a href=""$oldUrl"" target=""_blank"">A link of the user</a></p>"
$tasks[$queue].notes = "<p><a href=""$($oldUrl)0"">Another pull request</a></p>"
Reset-Run -Tasks $tasks -Pulls @(@{ number = 7; url = $oldUrl; repo = $repository; head = $branch; base = $release; title = 'Patch A & B'; state = 'open' }, @{ number = 8; url = "$($oldUrl)8"; repo = $repository; head = $branch; base = 'releases/CW2'; title = 'Another base'; state = 'open' })
$null = Invoke-TestGit -C $repo push -q origin $branch
$r = Invoke-Finish @('-Yes', '-NoLogin')
$w = Get-World
$records = Get-Records
Assert-Test 'open pull request: the run uses it, without a push or a new pull request' ($r.Code -eq 0 -and (Get-LastLine $r.Text) -eq $oldUrl -and @($w.pulls).Count -eq 2 -and -not @($w.log | Where-Object { $_ -like 'gh *' }).Count -and -not $records[0].pushed -and -not $records[0].created -and (Get-RunState).patchPullRequest -eq $oldUrl -and $r.Text.Contains("Pull request: $oldUrl (Patch A & B) of the branch to $release is open")) "$($r.Text)`n$(@($w.log) -join "`n")"
Assert-Test 'open pull request: its link with its title once, not for a task that has it' ($w.tasks[$review].notes -eq $tasks[$review].notes -and $w.tasks[$queue].notes -eq "$(Get-Link $oldUrl 'Patch A &amp; B')$($tasks[$queue].notes)" -and @($w.log | Where-Object { $_ -like 'edi *' }).Count -eq 1) "$($w.tasks[$review].notes) :: $($w.tasks[$queue].notes)"

# ---- A branch on origin at another commit ----

Reset-Run
$null = Invoke-TestGit -C $repo push -q origin "$($foreign):refs/heads/$branch"
$r = Invoke-Finish @('-Yes', '-NoLogin')
$w = Get-World
$records = Get-Records
Assert-Test 'another commit on origin: stop before a change, without force' ($r.Code -eq 1 -and $r.Text.Contains("origin has the branch $branch at the commit $($foreign.Substring(0, 7)), and the patch is at $($short): FinishPatchback does not force a push.") -and (Get-OriginHead) -eq $foreign -and -not @($w.log).Count -and -not @($w.pulls).Count -and (Get-RunState).phase -eq 'resolve' -and -not @($w.sessions).Count) "$($r.Text)`n$(@($w.log) -join "`n")"
Assert-Test 'another commit on origin: the record of the stop in the plan' ($records.Count -eq 1 -and $records[0].code -eq 1 -and $records[0].stage -eq 'plan' -and -not $records[0].pullRequest) ([IO.File]::ReadAllText($finishFile))

# ---- ediProd stops the plan ----

Reset-Run -NoSession
$r = Invoke-Finish @('-Yes', '-NoLogin')
Assert-Test 'no sign-in: stop before a change' ($r.Code -eq 1 -and $r.Text.Contains('FinishPatchback: ediProd does not accept the sign-in of the edi CLI.') -and (Test-NoChange)) $r.Text
Reset-Run -Tasks (Get-Tasks 'CAN')
$r = Invoke-Finish @('-Yes', '-NoLogin')
Assert-Test 'a cancelled task: stop before a change' ($r.Code -eq 1 -and $r.Text.Contains('The task 822 Manually Patch STD (AEM, CAN) is cancelled: FinishPatchback cannot complete it.') -and (Test-NoChange)) $r.Text
# A workflow without the tasks after the patch: the task still completes.
Reset-Run -Tasks @{ $task = (Get-Tasks)[$task] }
$r = Invoke-Finish @('-Yes', '-NoLogin')
$w = Get-World
Assert-Test 'no review or DAT task: a line tells it, and the run finishes' ($r.Code -eq 0 -and $r.Text.Contains('has no open Code Review (CBC) or Queue for DAT patchback (CH1, CH2, CHG, CH4) task') -and $w.tasks[$task].status -eq 'CLS' -and (Get-LastLine $r.Text) -eq $newUrl) $r.Text

# ---- One run at a time ----

Reset-Run
$held = [IO.File]::Open((Join-Path $folder 'Finish.lock'), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
$r = Invoke-Finish @('-Yes', '-NoLogin')
$held.Dispose()
Assert-Test 'lock: a second FinishPatchback of the folder stops, without a record' ($r.Code -eq 1 -and $r.Text.Contains('Another FinishPatchback runs for this folder') -and (Test-NoChange) -and -not (Test-Path -LiteralPath $finishFile)) $r.Text

# ---- The arguments ----

$r = Invoke-TestScript $wrapper @()
Assert-Test 'no folder: an error' ($r.Code -eq 1 -and $r.Text.Contains('FinishPatchback: Give the folder of a run of Patchback')) $r.Text
$r = Invoke-TestScript $wrapper @((Join-Path $root 'no-folder'), '-Check')
Assert-Test 'a folder that does not exist: an error' ($r.Code -eq 1 -and $r.Text.Contains('does not exist: give the folder of a run of Patchback.')) $r.Text
$r = Invoke-TestScript $wrapper @('-Help')
Assert-Test '-Help: the help' ($r.Code -eq 0 -and $r.Text.Contains('Finishes a manual patch of Patchback') -and $r.Text.Contains('-Minutes')) $r.Text

Complete-Test
