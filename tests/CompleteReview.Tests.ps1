# CompleteReview.ps1: the iteration (the plan with -WhatIf, the title of the copy of the coding task, the copy of the
# review task that goes to its capability without an assignee, a review task without a capability, a copy that has the
# title already, a problem after the iteration that does not stop the other steps, a failed read of the workflow, no
# copy of the review task, a copy of another assignee), and Passed with the aspect reviews of Crikey (with and without
# the capability of the aspect), and the checks of -FixTitle.
# A scratch copy of the scripts with the real CompleteReview.ps1, which loads the barrier (TestBarrier.ps1) and then stubs
# of ediProd and Crikey after it loads Common\common.ps1: they work on a scratch state file of the tasks and the aspect
# reviews (CR_STATE), which records the changes. GetAspectTaskPR.ps1 of the copy prints the aspect reviews of the state.
# A call to ediProd, Crikey, or GitHub that the stubs do not replace stops CompleteReview with an error.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'CompleteReview'
$environment = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts') -Keep 'CompleteReview.ps1', 'GetAspectTaskPR.ps1'
$env:CR_STATE = Join-Path $root 'state.json'
[IO.File]::WriteAllText((Join-Path $copy 'GetAspectTaskPR.ps1'), @'
$state = [IO.File]::ReadAllText($env:CR_STATE) | ConvertFrom-Json -AsHashtable
ConvertTo-Json -InputObject @(foreach ($id in @($state.aspects.Keys)) { [ordered]@{ id = $id; aspect = $state.aspects[$id].name } }) -Depth 4 -AsArray
'@)
$stubs = @'
function Read-TestState { [IO.File]::ReadAllText($env:CR_STATE) | ConvertFrom-Json -AsHashtable }
function Save-TestState { param($State) [IO.File]::WriteAllText($env:CR_STATE, (ConvertTo-Json $State -Depth 8)) }
function Add-TestLog { param($State, [string]$Line) $State.log = @($State.log) + $Line }
function global:Open-TestPaveTaskSession { param([string]$Command, [switch]$NoLogin) [pscustomobject]@{ Test = $true } }
Set-Alias -Name Open-PaveTaskSession -Value Open-TestPaveTaskSession -Scope Global
function Close-GlowSession { param($Session) }
function ConvertTo-TestTask {
	param([string]$Key, $Task)
	[pscustomobject]@{ P9_PK = $Key; P9_Sequence = $Task.seq; P9_Type = $Task.type; P9_Status = $Task.status; P9_Description = $Task.desc; P9_GS_NKAssignedStaffMember = $Task.staff; P9_SystemCreateTimeUtc = $Task.created; P9_FH_ProcessHeader = 'workflow-1'; P9_ParentID = 'job-1' }
}
function Get-PaveReviewTask { param($Session, [string]$TaskId) $s = Read-TestState; if ($s.tasks[$TaskId]) { ConvertTo-TestTask $TaskId $s.tasks[$TaskId] } }
function Get-PaveWorkflowTasks {
	param($Session, [string]$WorkflowId)
	$s = Read-TestState
	$s.reads = [int]$s.reads + 1
	Save-TestState $s
	if ($s.failReadAt -and $s.reads -eq [int]$s.failReadAt) { throw 'ediProd could not return the tasks of the workflow (HTTP 503): test.' }
	@(foreach ($key in @($s.tasks.Keys)) { ConvertTo-TestTask $key $s.tasks[$key] }) | Sort-Object { [int]$_.P9_Sequence }, { [string]$_.P9_Description }, { [string]$_.P9_SystemCreateTimeUtc }
}
function Get-TestCapability {
	param($State, [string]$Code)
	if (-not $Code) { return $null }
	[pscustomobject]@{ capabilityId = $State.capabilities[$Code].id; code = $Code; displayName = $State.capabilities[$Code].name }
}
function Invoke-Glow {
	param($Session, [string]$Method, [string]$Path, [string]$Body, [string]$What)
	$s = Read-TestState
	if ($Method -eq 'GET' -and $Path -match '^/cw1api/pave/tasks/([^/]+)/complete/pre-check$') {
		$coding = @($s.tasks.Keys | Where-Object { $s.tasks[$_].type -in 'CDF', 'COD' })
		return [pscustomobject]@{ isContainmentBarrierAnswerRequired = $true; containmentBarrierDetails = [pscustomobject]@{
			possibleOptions = @('Passed', 'IterationRequired'); resourcesUnderReview = @([pscustomobject]@{ code = 'SCW'; name = 'Samuel Wang' }, [pscustomobject]@{ code = 'XYZ'; name = 'Xavier Young' })
			reasons = [pscustomobject]@{ RFF = 'General refactor or re-work required' }; tasks = @($coding | ForEach-Object { [pscustomobject]@{ pk = $_ } }) } }
	}
	if ($Method -eq 'GET' -and $Path -match '^/pave/tasks/([^/]+)/description$') {
		$t = $s.tasks[$Matches[1]]
		return [pscustomobject]@{ hash = "hash-$($t.desc)"; value = $t.desc }
	}
	if ($Method -eq 'GET' -and $Path -match '^/pave/tasks/([^/]+)$') {
		$t = $s.tasks[$Matches[1]]
		return [pscustomobject]@{ description = $t.desc; capability = (Get-TestCapability $s $t.cap); staff = $(if ($t.staff) { [pscustomobject]@{ code = $t.staff } }) }
	}
	throw "test: unexpected request $Method $Path"
}
function Invoke-PaveChange {
	param($Session, [string]$Path, [object]$Body, [string]$What, [string]$Method = 'POST')
	$s = Read-TestState
	if ($Path -match '^/cw1api/pave/tasks/([^/]+)/complete$') {
		$review = $s.tasks[$Matches[1]]
		$answer = $Body.ContainmentBarrierAnswer
		Add-TestLog $s "complete $($answer.Response) $($answer.ResourceCodeUnderReview) $($answer.ReasonCode)"
		$review.status = 'CLS'
		$index = 0
		foreach ($pk in @($answer.SelectedTaskPKs)) {
			$source = $s.tasks[$pk]
			$index++
			if ($source -eq $review -and $s.noGateCopy) { continue }
			$staff = if ($source -eq $review -and $s.gateStaff) { $s.gateStaff } else { $source.staff }
			$cap = if ($source -eq $review -and $s.gateNoCap) { $null } else { $source.cap }
			$s.tasks["copy-$index"] = @{ seq = [int]$review.seq + $index; type = $source.type; status = 'ASN'; desc = $source.desc; staff = $staff; cap = $cap; created = "2026-11-29T10:0$index" }
		}
		Save-TestState $s
		return
	}
	if ($Path -match '^/cw1api/pave/tasks/([^/]+)/description$') {
		$t = $s.tasks[$Matches[1]]
		if ($s.failDescription) { throw "ediProd did not $What (HTTP 400): test refusal." }
		if ($Body.PreviousHash -ne "hash-$($t.desc)") { throw "test: the description of $($Matches[1]) changed." }
		Add-TestLog $s "$Method description $($Matches[1]) $($Body.NewDescription)"
		$t.desc = $Body.NewDescription
		Save-TestState $s
		return
	}
	if ($Path -match '^/cw1api/pave/tasks/([^/]+)/assignment/capability$') {
		$t = $s.tasks[$Matches[1]]
		$code = @($s.capabilities.Keys | Where-Object { $s.capabilities[$_].id -eq $Body.CapabilityId })[0]
		Add-TestLog $s "$Method capability $($Matches[1]) $code"
		# As TryAssignToCapability of ediProd: only the capability changes, the assignee stays.
		$t.cap = $code
		Save-TestState $s
		return
	}
	if ($Method -eq 'DELETE' -and $Path -match '^/cw1api/pave/tasks/([^/]+)/assignment/staff$') {
		if ($null -ne $Body) { throw 'test: a DELETE with a body.' }
		$t = $s.tasks[$Matches[1]]
		Add-TestLog $s "DELETE staff $($Matches[1])"
		$t.staff = $null
		$t.status = 'OPN'
		Save-TestState $s
		return
	}
	throw "test: unexpected change $Method $Path"
}
function Move-PaveTaskToGroup {
	param($Session, [object[]]$Tasks, [object]$Task, [int]$Sequence)
	$s = Read-TestState
	Add-TestLog $s "move $($Task.P9_PK) $Sequence"
	$s.tasks[[string]$Task.P9_PK].seq = $Sequence
	Save-TestState $s
}
function Resolve-CrikeyUrl { param([string]$Url) [uri]$Url }
function New-CrikeyClient { [System.Net.Http.HttpClient]::new() }
function Get-AspectReviewData {
	param($Client, [uri]$Crikey, [string]$Id)
	$a = (Read-TestState).aspects[$Id]
	$data = [ordered]@{ AspectInfo = [pscustomobject]@{ Name = $a.name; Capability = $a.cap }; Capability = $a.cap; AspectDataPoints = @($a.rows | ForEach-Object { [pscustomobject]@{ Id = $_.id; Status = $_.status; Comments = $null; IsCheckedIn = $false } }) }
	if ($null -ne $a.hasCapability) { $data.HasCapability = [bool]$a.hasCapability }
	[pscustomobject]$data
}
function Save-AspectReviewData {
	param($Client, [uri]$Crikey, [string]$Id, [object[]]$Rows)
	$s = Read-TestState
	Add-TestLog $s "crikey $Id $(@($Rows | ForEach-Object { "$($_.Id)=$($_.Status)" }) -join ',')"
	Save-TestState $s
}
'@
$script = Join-Path $copy 'CompleteReview.ps1'
$source = [IO.File]::ReadAllText($script)
$line = ". (Join-Path `$PSScriptRoot 'Common\common.ps1')"
if ($source.IndexOf($line) -lt 0) { throw 'CompleteReview.ps1 has no line that loads Common\common.ps1.' }
# With -WhatIf, $WhatIfPreference of CompleteReview would make Set-Item and Set-Alias of the barrier and of the stubs only
# tell what they would do: the block runs without it, and CompleteReview gets it back after.
$block = "`$testWhatIf = `$WhatIfPreference`n`$WhatIfPreference = `$false`n. '$($testBarrier.Replace("'", "''"))'`n$stubs`n`$WhatIfPreference = `$testWhatIf"
[IO.File]::WriteAllText($script, $source.Replace($line, "$line`n$block"))

$review = '33333333-3333-4333-8333-333333333333'
$capabilities = @{ DDR = @{ id = '5479fd02-4a5f-46bf-8af8-a49054cda4ad'; name = 'ARC - Dev Tools - Development Review (DDR)' } }
# The workflow of WI01143304 before its iteration: the coding task, its test run, the review task of AEM with the
# capability DDR, and a review task of the same sequence that did not start.
function Set-State {
	param([string]$CodingTitle = 'Coding of Functionality', [string]$ReviewCapability = 'DDR', [switch]$FailDescription, [hashtable]$Aspects = @{}, [int]$FailReadAt, [string]$GateStaff, [switch]$NoGateCopy, [switch]$GateNoCap, [string]$CodingStatus = 'CLS', [switch]$EarlierClosed)
	$tasks = @{
		'coding-1' = @{ seq = 260; type = 'CDF'; status = $CodingStatus; desc = $CodingTitle; staff = 'SCW'; cap = 'DDV'; created = '2026-10-20T01:24' }
		'test-1' = @{ seq = 300; type = 'SH0'; status = 'CLS'; desc = 'Queue for DAT Test Run'; staff = 'SCW'; cap = 'DDV'; created = '2026-10-20T01:24' }
		$review = @{ seq = 320; type = 'CBC'; status = 'SUS'; desc = 'Code Review of Functionality (with CB)'; staff = 'AEM'; cap = $(if ($ReviewCapability) { $ReviewCapability }); created = '2026-10-20T01:24' }
		'waiting-1' = @{ seq = 320; type = 'CBL'; status = 'ASN'; desc = 'Test List Review (With CB)'; staff = $null; cap = 'DDV'; created = '2026-10-20T01:24' }
	}
	if ($EarlierClosed) { $tasks['coding-0'] = @{ seq = 250; type = 'COD'; status = 'CLS'; desc = 'Test Driven Development'; staff = 'XYZ'; cap = 'DDV'; created = '2026-10-20T01:24' } }
	$all = $capabilities.Clone()
	$all.DDV = @{ id = '11111111-0000-4000-8000-000000000001'; name = 'ARC - Dev Tools - Development (DDV)' }
	[IO.File]::WriteAllText($env:CR_STATE, (ConvertTo-Json @{ tasks = $tasks; capabilities = $all; aspects = $Aspects; failDescription = [bool]$FailDescription; failReadAt = $FailReadAt; reads = 0; gateStaff = $GateStaff; noGateCopy = [bool]$NoGateCopy; gateNoCap = [bool]$GateNoCap; log = @() } -Depth 8))
}
function Get-State { [IO.File]::ReadAllText($env:CR_STATE) | ConvertFrom-Json -AsHashtable }
function Get-Changes { @((Get-State).log) -join ' | ' }
function Invoke-CompleteReview { param([string[]]$Arguments) Invoke-TestScript -Script $script -Arguments (@($review) + $Arguments + '-NoLogin') }
# The copy of a task of the state, by its sequence and type.
function Get-Copy { param([int]$Sequence, [string]$Type) $s = Get-State; @($s.tasks.Keys | Where-Object { $_ -like 'copy-*' -and $s.tasks[$_].seq -eq $Sequence -and $s.tasks[$_].type -eq $Type } | ForEach-Object { $s.tasks[$_] })[0] }

# ---- The plan of an iteration ----
Set-State
$r = Invoke-CompleteReview @('-Iterate', '-WhatIf')
Assert-Test 'iteration plan: the title and the capability of the copies' ($r.Code -eq 0 -and $r.Text.Contains('Copy of the coding task: the title "Address review comments" instead of "Coding of Functionality".') -and $r.Text.Contains('Copy of the review task: the capability ARC - Dev Tools - Development Review (DDR) without an assignee, instead of AEM')) $r.Text
Assert-Test 'iteration plan: the summary, and no change' ($r.Text.Contains('give the copy of the coding task its title, assign the copy of the review task to the capability DDR, and move the tasks that did not start') -and -not (Get-State).log.Count) "$($r.Text) :: $(Get-Changes)"

# ---- An iteration ----
Set-State
$r = Invoke-CompleteReview @('-Iterate', '-Confirm:$false')
$fix = Get-Copy 321 'CDF'
$gate = Get-Copy 323 'CBC'
$waiting = (Get-State).tasks['waiting-1']
Assert-Test 'iteration: completed, and the copy of the coding task has the title' ($r.Code -eq 0 -and $fix.desc -eq 'Address review comments' -and $fix.staff -eq 'SCW' -and $r.Text.Contains('The copy 321 of the coding task has the title "Address review comments".')) "$($r.Text) :: $(Get-Changes)"
Assert-Test 'iteration: the copy of the review task goes to DDR without an assignee' (-not $gate.staff -and $gate.cap -eq 'DDR' -and $gate.status -eq 'OPN' -and (Get-Changes).Contains('DELETE staff copy-3') -and -not (Get-Changes).Contains('PUT capability') -and $r.Text.Contains('the first free reviewer with the capability DDR takes it')) "$($r.Text) :: $(Get-Changes)"
Assert-Test 'iteration: the waiting task moves into the sequence of the new gate' ($waiting.seq -eq 323 -and $r.Text.Contains('CompleteReview completed the task as Iteration required.')) "$($r.Text) :: $(Get-Changes)"

# ---- A copy with the title already, and -FixTitle ----
Set-State -CodingTitle 'Address review comments'
$r = Invoke-CompleteReview @('-Iterate', '-Confirm:$false')
Assert-Test 'a second iteration: the copy keeps the title, no change of the title' ($r.Code -eq 0 -and $r.Text.Contains('keeps its title "Address review comments"') -and -not (Get-Changes).Contains('description')) "$($r.Text) :: $(Get-Changes)"
Set-State
$r = Invoke-CompleteReview @('-Iterate', '-FixTitle', 'Fix the comments of the code review', '-Confirm:$false')
Assert-Test '-FixTitle: the copy gets the given title' ($r.Code -eq 0 -and (Get-Copy 321 'CDF').desc -eq 'Fix the comments of the code review') "$($r.Text) :: $(Get-Changes)"

# ---- A review task without a capability ----
Set-State -ReviewCapability ''
$r = Invoke-CompleteReview @('-Iterate', '-Confirm:$false')
Assert-Test 'no capability: the copy of the review task stays with AEM' ($r.Code -eq 0 -and (Get-Copy 323 'CBC').staff -eq 'AEM' -and -not (Get-Changes).Contains('capability') -and -not (Get-Changes).Contains('DELETE staff') -and $r.Text.Contains('the review task has no capability: the copy stays with AEM') -and $r.Text.Contains('has no capability: it stays with AEM')) "$($r.Text) :: $(Get-Changes)"

# ---- A problem after the iteration ----
Set-State -FailDescription
$r = Invoke-CompleteReview @('-Iterate', '-Confirm:$false')
Assert-Test 'a refused title: the other steps run, and the message tells what to do' ($r.Code -eq 1 -and -not (Get-Copy 323 'CBC').staff -and (Get-State).tasks['waiting-1'].seq -eq 323 -and $r.Text.Contains('completed the task as Iteration required, assigned the copy of the review task to the capability DDR, and moved 320 Test List Review (With CB), but ediProd did not give the task copy-1 the title') -and $r.Text.Contains('Give the copy 321 of the coding task the title in ediProd.')) "$($r.Text) :: $(Get-Changes)"

# A failed read of the workflow in the moves: the earlier problem and the task to move are both in the message.
Set-State -FailDescription -FailReadAt 3
$r = Invoke-CompleteReview @('-Iterate', '-Confirm:$false')
Assert-Test 'a failed read in the moves: all problems, and the task left to move' ($r.Code -eq 1 -and $r.Text.Contains('Give the copy 321 of the coding task the title in ediProd.') -and $r.Text.Contains('(HTTP 503): test. Move 320 Test List Review (With CB) into the sequence 323 in ediProd.') -and $r.Text.Contains('assigned the copy of the review task to the capability DDR')) "$($r.Text) :: $(Get-Changes)"
# A failed read of the iteration: the message tells all steps that are left.
Set-State -FailReadAt 2
$r = Invoke-CompleteReview @('-Iterate', '-Confirm:$false')
Assert-Test 'a failed read of the iteration: the steps that are left' ($r.Code -eq 1 -and $r.Text.Contains('Then in ediProd, give the copy of the coding task the title "Address review comments", assign the copy of the review task to the capability DDR, and move the tasks that did not start')) "$($r.Text) :: $(Get-Changes)"
# No copy of the review task: the title still changes; the moves and the capability wait for the user.
Set-State -NoGateCopy
$r = Invoke-CompleteReview @('-Iterate', '-Confirm:$false')
Assert-Test 'no copy of the review task: the title changes, the message tells the rest' ($r.Code -eq 1 -and (Get-Copy 321 'CDF').desc -eq 'Address review comments' -and (Get-State).tasks['waiting-1'].seq -eq 320 -and $r.Text.Contains('the iteration has no copy of the review task: assign the review task of the iteration to its capability in ediProd')) "$($r.Text) :: $(Get-Changes)"
# A copy of the review task with another assignee stays.
Set-State -GateStaff 'XYZ'
$r = Invoke-CompleteReview @('-Iterate', '-Confirm:$false')
Assert-Test 'a copy of the review task of another assignee: no change, and a line tells it' ($r.Code -eq 0 -and (Get-Copy 323 'CBC').staff -eq 'XYZ' -and -not (Get-Changes).Contains('capability') -and -not (Get-Changes).Contains('DELETE staff') -and $r.Text.Contains('has the assignee XYZ, not AEM: CompleteReview did not change it.')) "$($r.Text) :: $(Get-Changes)"
# A copy of the review task without a capability gets the capability of the review task first, then loses its assignee.
Set-State -GateNoCap
$r = Invoke-CompleteReview @('-Iterate', '-Confirm:$false')
$gate = Get-Copy 323 'CBC'
Assert-Test 'a copy without a capability: the capability of the review task, then no assignee' ($r.Code -eq 0 -and $gate.cap -eq 'DDR' -and -not $gate.staff -and (Get-Changes).Contains('PUT capability copy-3 DDR | DELETE staff copy-3')) "$($r.Text) :: $(Get-Changes)"

# ---- Passed with an aspect review ----
$rows = @(@{ id = 'row-1'; status = 'PEN' }, @{ id = 'row-2'; status = 'ACC' })
Set-State -Aspects @{ 'aspect-1' = @{ name = 'DevTools (CW integration)'; cap = 'DDR'; hasCapability = $false; rows = $rows } }
$r = Invoke-CompleteReview @('-Pass', '-WhatIf')
Assert-Test 'pass plan without the capability: the files stay, the task completes' ($r.Code -eq 0 -and $r.Text.Contains('you do not have the capability DDR, and Crikey lets only a reviewer with it accept the files: CompleteReview does not change them (1 of 2 files are not Accepted)') -and $r.Text.Contains('CompleteReview would complete the task as Passed.') -and -not (Get-State).log.Count) "$($r.Text) :: $(Get-Changes)"
$r = Invoke-CompleteReview @('-Pass', '-Confirm:$false')
Assert-Test 'pass without the capability: no change in Crikey, the task completes' ($r.Code -eq 0 -and (Get-Changes) -eq 'complete Passed SCW ' -and $r.Text.Contains('a reviewer with the capability DDR can accept them') -and $r.Text.Contains('CompleteReview completed the task as Passed.')) "$($r.Text) :: $(Get-Changes)"
Set-State -Aspects @{ 'aspect-1' = @{ name = 'DevTools (CW integration)'; cap = 'DDR'; hasCapability = $true; rows = $rows } }
$r = Invoke-CompleteReview @('-Pass', '-Confirm:$false')
Assert-Test 'pass with the capability: the files become Accepted, then the task completes' ($r.Code -eq 0 -and (Get-Changes) -eq 'crikey aspect-1 row-1=ACC | complete Passed SCW ' -and -not $r.Text.Contains('can accept them')) "$($r.Text) :: $(Get-Changes)"

# ---- A cancelled coding task: the work under review without a closed one (WI01137989, 2026-11-30) ----
Set-State -CodingStatus 'CAN'
$r = Invoke-CompleteReview @('-Iterate', '-WhatIf')
Assert-Test 'cancelled coding task: the developer and the start of the iteration' ($r.Code -eq 0 -and $r.Text.Contains('Developer: SCW (Samuel Wang), the assignee of the last coding task 260 Coding of Functionality (SCW, CAN).') -and $r.Text.Contains('Tasks of the iteration, in the workflow of the task: 260 Coding of Functionality (SCW, CAN)')) $r.Text
Set-State -CodingStatus 'CAN' -EarlierClosed
$r = Invoke-CompleteReview @('-Iterate', '-WhatIf')
Assert-Test 'a closed coding task comes before a later cancelled one' ($r.Code -eq 0 -and $r.Text.Contains('Developer: XYZ (Xavier Young), the assignee of the last coding task 250 Test Driven Development (XYZ, CLS).')) $r.Text

# ---- The checks of -FixTitle ----
Set-State
$r = Invoke-CompleteReview @('-Iterate', '-FixTitle', 'Fix', '-WhatIf')
Assert-Test '-FixTitle: a short title stops CompleteReview' ($r.Code -eq 1 -and $r.Text.Contains('-FixTitle must have 20 to 50 characters') -and -not (Get-State).log.Count) $r.Text
$r = Invoke-CompleteReview @('-Pass', '-FixTitle', 'Address all review comments', '-WhatIf')
Assert-Test '-FixTitle: only with -Iterate' ($r.Code -eq 1 -and $r.Text.Contains('-FixTitle goes only with -Iterate.')) $r.Text

# ---- An iteration requests no changes on GitHub ----
$r = Invoke-CompleteReview @('-Iterate', '-PullRequest', 'https://github.com/WiseTechGlobal/CargoWise/pull/123', '-WhatIf')
Assert-Test 'iteration: -PullRequest stops it, before a change' ($r.Code -eq 1 -and $r.Text.Contains('-PullRequest goes only with -Pass') -and -not (Get-State).log.Count) $r.Text
$r = Invoke-CompleteReview @('-Iterate', '-PullRequest', 'foo', '-WhatIf')
Assert-Test 'iteration: -PullRequest stops it before the check of its links' ($r.Code -eq 1 -and $r.Text.Contains('-PullRequest goes only with -Pass')) $r.Text
$r = Invoke-CompleteReview @('-Iterate', '-Comment', 'Fix it.', '-WhatIf')
Assert-Test 'iteration: -Comment goes only with -Pass -PullRequest' ($r.Code -eq 1 -and $r.Text.Contains('-Comment goes only with -Pass -PullRequest.')) $r.Text

Complete-Test
