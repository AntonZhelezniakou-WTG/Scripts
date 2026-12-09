# CompleteReview.ps1: the iteration (the plan with -WhatIf, the title of the copy of the coding task, the copy of the
# review task that goes to its capability without an assignee, a review task without a capability, a copy that has the
# title already, a problem after the iteration that does not stop the other steps, a failed read of the workflow, no
# copy of the review task, a copy of another assignee), an iteration of a workflow without the coding task, without its
# test run task, or without both (the start of the iteration, the developer, the new tasks and their sequences, a refused
# new task, and a failed read after it), and Passed with the aspect reviews of Crikey (with and without the capability
# of the aspect), and the checks of -FixTitle.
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
# The workflow of a task of the state: the workflow of the review task, unless the task names another.
function Get-TestWorkflow { param($Task) if ($Task.workflow) { [string]$Task.workflow } else { 'workflow-1' } }
function ConvertTo-TestTask {
	param([string]$Key, $Task)
	[pscustomobject]@{ P9_PK = $Key; P9_Sequence = $Task.seq; P9_Type = $Task.type; P9_Status = $Task.status; P9_Description = $Task.desc; P9_GS_NKAssignedStaffMember = $Task.staff; P9_SystemCreateTimeUtc = $Task.created; P9_FH_ProcessHeader = (Get-TestWorkflow $Task); P9_ParentID = 'job-1' }
}
function Get-PaveReviewTask { param($Session, [string]$TaskId) $s = Read-TestState; if ($s.tasks[$TaskId]) { ConvertTo-TestTask $TaskId $s.tasks[$TaskId] } }
function Get-PaveWorkflowTasks {
	param($Session, [string]$WorkflowId)
	$s = Read-TestState
	$s.reads = [int]$s.reads + 1
	Save-TestState $s
	if ($s.failReadAt -and $s.reads -eq [int]$s.failReadAt) { throw 'ediProd could not return the tasks of the workflow (HTTP 503): test.' }
	@(foreach ($key in @($s.tasks.Keys)) { if ((Get-TestWorkflow $s.tasks[$key]) -eq $WorkflowId) { ConvertTo-TestTask $key $s.tasks[$key] } }) | Sort-Object { [int]$_.P9_Sequence }, { [string]$_.P9_Description }, { [string]$_.P9_SystemCreateTimeUtc }
}
# The tasks of all workflows of the job. The state counts the reads: CompleteReview reads them only for a workflow
# without the work under review.
function Get-PaveJobTasks {
	param($Session, [string]$JobId)
	$s = Read-TestState
	$s.jobReads = [int]$s.jobReads + 1
	Save-TestState $s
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
		# As ediProd: the tasks of the workflow before the review task and the tasks of the other workflows, by their
		# sequences, and the review task itself last.
		$reviewId = $Matches[1]
		$gate = $s.tasks[$reviewId]
		$offered = @($s.tasks.Keys | Where-Object { $_ -ne $reviewId -and ((Get-TestWorkflow $s.tasks[$_]) -ne (Get-TestWorkflow $gate) -or [int]$s.tasks[$_].seq -lt [int]$gate.seq) } | Sort-Object { [int]$s.tasks[$_].seq }) + $reviewId
		# As ediProd: the staff members with a closed task, or nobody in a workflow without a closed task.
		$resources = if ($s.noResources) { @() } else { @([pscustomobject]@{ code = 'SCW'; name = 'Samuel Wang' }, [pscustomobject]@{ code = 'XYZ'; name = 'Xavier Young' }) }
		return [pscustomobject]@{ isContainmentBarrierAnswerRequired = $true; containmentBarrierDetails = [pscustomobject]@{
			possibleOptions = @('Passed', 'IterationRequired'); resourcesUnderReview = $resources
			reasons = [pscustomobject]@{ RFF = 'General refactor or re-work required' }
			tasks = @($offered | ForEach-Object { [pscustomobject]@{ pk = $_; sequence = $s.tasks[$_].seq; description = $s.tasks[$_].desc; workflowDescription = $s.workflowNames[(Get-TestWorkflow $s.tasks[$_])] } }) } }
	}
	if ($Method -eq 'GET' -and $Path -match '^/PAVE/staffs/search\?query=(.+)$') {
		$code = [uri]::UnescapeDataString($Matches[1]).Trim('(', ')')
		return @([pscustomobject]@{ code = $code; staffId = "staff-$code" })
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
		if (@($answer.SelectedTaskPKs).Count) { Add-TestLog $s "selected $(@($answer.SelectedTaskPKs) -join ',')" }
		$review.status = 'CLS'
		# As ediProd: the copies go into the workflow of the review task, also the copies of the tasks of another workflow, and
		# the open tasks after the review task in that workflow make room for them.
		$following = @($s.tasks.Keys | Where-Object { $s.tasks[$_].status -in 'OPN', 'ASN' -and [int]$s.tasks[$_].seq -gt [int]$review.seq -and (Get-TestWorkflow $s.tasks[$_]) -eq (Get-TestWorkflow $review) })
		$index = 0
		foreach ($pk in @($answer.SelectedTaskPKs)) {
			$source = $s.tasks[$pk]
			$index++
			if ($source -eq $review -and $s.noGateCopy) { continue }
			$staff = if ($source -eq $review -and $s.gateStaff) { $s.gateStaff } else { $source.staff }
			$cap = if ($source -eq $review -and $s.gateNoCap) { $null } else { $source.cap }
			$s.tasks["copy-$index"] = @{ seq = [int]$review.seq + $index; type = $source.type; status = 'ASN'; desc = $source.desc; staff = $staff; cap = $cap; created = "2026-11-29T10:0$index" }
		}
		foreach ($key in $following) { $s.tasks[$key].seq = [int]$s.tasks[$key].seq + $index }
		Save-TestState $s
		return
	}
	if ($Path -eq '/cw1api/pave/tasks') {
		if ($s.failCreate -and $Body.Type -eq $s.failCreate) { throw "ediProd did not $What (HTTP 400): test refusal." }
		$next = $s.tasks[[string]$Body.TargetNextTaskId]
		$previous = $s.tasks[[string]$Body.TargetPreviousTaskId]
		if (-not $next -or -not $previous) { throw 'test: a new task without the two tasks around it.' }
		# As Resequence of the WorkflowService of ediProd: the new task gets the sequence after the previous task. When the
		# next task has that sequence, its group moves by one, and so does each group that follows without a gap.
		$sequence = [int]$previous.seq + 1
		$from = [int]$next.seq
		$workflowKeys = @($s.tasks.Keys | Where-Object { (Get-TestWorkflow $s.tasks[$_]) -eq [string]$Body.WorkflowId })
		if ($sequence -ge $from) {
			$limit = $from
			foreach ($value in @($workflowKeys | ForEach-Object { [int]$s.tasks[$_].seq } | Where-Object { $_ -ge $from } | Sort-Object -Unique)) {
				if ($value -gt $limit) { break }
				$limit = $value + 1
			}
			foreach ($key in $workflowKeys) {
				$value = [int]$s.tasks[$key].seq
				if ($value -ge $from -and $value -lt $limit) { $s.tasks[$key].seq = $value + 1 }
			}
		}
		$key = "added-$(@($s.tasks.Keys | Where-Object { $_ -like 'added-*' }).Count + 1)"
		$owner = if ($Body.StaffId) { $Body.StaffId } elseif ($Body.CapabilityCode) { "cap-$($Body.CapabilityCode)" } else { 'nobody' }
		Add-TestLog $s "create $key $($Body.Type) $($Body.Description) $($Body.LowEstimate)x$($Body.EstimateFactor) $owner after $($Body.TargetPreviousTaskId) before $($Body.TargetNextTaskId)"
		$s.tasks[$key] = @{ seq = $sequence; type = $Body.Type; status = 'ASN'; desc = $Body.Description; staff = $(if ($Body.StaffId) { [string]$Body.StaffId -replace '^staff-', '' }); cap = $Body.CapabilityCode; created = '2026-11-29T11:00' }
		Save-TestState $s
		return [pscustomobject]@{ newTaskId = $key }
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
	param([string]$CodingTitle = 'Coding of Functionality', [string]$ReviewCapability = 'DDR', [switch]$FailDescription, [hashtable]$Aspects = @{}, [int]$FailReadAt, [string]$GateStaff, [switch]$NoGateCopy, [switch]$GateNoCap, [string]$CodingStatus = 'CLS', [switch]$EarlierClosed,
		[switch]$NoCoding, [switch]$NoTest, [string]$Design, [switch]$Following, [string]$FailCreate, [string]$CodingStaff = 'SCW', [switch]$NoResources,
		[string]$DesignStatus = 'CLS', [string]$DesignType = 'DDB', [string]$Other, [ValidateSet('', 'closed', 'open', 'design')][string]$Elsewhere)
	$tasks = @{
		'coding-1' = @{ seq = 260; type = 'CDF'; status = $CodingStatus; desc = $CodingTitle; staff = $(if ($CodingStaff) { $CodingStaff }); cap = 'DDV'; created = '2026-10-20T01:24' }
		'test-1' = @{ seq = 300; type = 'SH0'; status = 'CLS'; desc = 'Queue for DAT Test Run'; staff = 'SCW'; cap = 'DDV'; created = '2026-10-20T01:24' }
		$review = @{ seq = 320; type = 'CBC'; status = 'SUS'; desc = 'Code Review of Functionality (with CB)'; staff = 'AEM'; cap = $(if ($ReviewCapability) { $ReviewCapability }); created = '2026-10-20T01:24' }
		'waiting-1' = @{ seq = 320; type = 'CBL'; status = 'ASN'; desc = 'Test List Review (With CB)'; staff = $null; cap = 'DDV'; created = '2026-10-20T01:24' }
	}
	if ($EarlierClosed) { $tasks['coding-0'] = @{ seq = 250; type = 'COD'; status = 'CLS'; desc = 'Test Driven Development'; staff = 'XYZ'; cap = 'DDV'; created = '2026-10-20T01:24' } }
	# A workflow without the coding task or without its test run, a closed design task of a staff member, and an open task
	# after the review task.
	if ($NoCoding) { $tasks.Remove('coding-1') }
	if ($NoTest) { $tasks.Remove('test-1') }
	if ($Design) { $tasks['design-1'] = @{ seq = 200; type = $DesignType; status = $DesignStatus; desc = 'Detailed Design (Build)'; staff = $Design; cap = 'DDV'; created = '2026-10-20T01:24' } }
	# A closed task of a staff member that is not a coding, design, or test run task.
	if ($Other) { $tasks['other-1'] = @{ seq = 210; type = 'TLT'; status = 'CLS'; desc = 'Developer Functional Review Document'; staff = $Other; cap = 'DDV'; created = '2026-10-20T01:24' } }
	if ($Following) { $tasks['following-1'] = @{ seq = 321; type = 'CHK'; status = 'ASN'; desc = 'Queue for DAT Completion'; staff = $null; cap = 'DDV'; created = '2026-10-20T01:24' } }
	# Another workflow of the job, which the review task waits for: its closed coding task with its test run, the same
	# tasks that nobody took, or a closed design task.
	$names = @{ 'workflow-1' = 'Review'; 'workflow-2' = $(if ($Elsewhere -eq 'design') { 'Design' } else { 'Coding' }) }
	if ($Elsewhere -eq 'closed') {
		$tasks['far-coding'] = @{ seq = 110; type = 'CDF'; status = 'CLS'; desc = 'Coding of Functionality'; staff = 'SCW'; cap = 'DDV'; created = '2026-10-19T01:24'; workflow = 'workflow-2' }
		$tasks['far-test'] = @{ seq = 125; type = 'SH0'; status = 'CLS'; desc = 'Queue for DAT Test Run'; staff = 'SCW'; cap = 'DDV'; created = '2026-10-19T01:24'; workflow = 'workflow-2' }
	} elseif ($Elsewhere -eq 'open') {
		$tasks['far-coding'] = @{ seq = 110; type = 'CDF'; status = 'ASN'; desc = 'Coding of Functionality'; staff = $null; cap = 'DDV'; created = '2026-10-19T01:24'; workflow = 'workflow-2' }
		$tasks['far-test'] = @{ seq = 125; type = 'SHV'; status = 'ASN'; desc = 'Queue for DAT Test Run'; staff = $null; cap = 'DDV'; created = '2026-10-19T01:24'; workflow = 'workflow-2' }
	} elseif ($Elsewhere -eq 'design') {
		$tasks['far-design'] = @{ seq = 10; type = 'DES'; status = 'CLS'; desc = 'Create Specification'; staff = 'XYZ'; cap = 'DDV'; created = '2026-10-19T01:24'; workflow = 'workflow-2' }
	}
	$all = $capabilities.Clone()
	$all.DDV = @{ id = '11111111-0000-4000-8000-000000000001'; name = 'ARC - Dev Tools - Development (DDV)' }
	[IO.File]::WriteAllText($env:CR_STATE, (ConvertTo-Json @{ tasks = $tasks; workflowNames = $names; capabilities = $all; aspects = $Aspects; failDescription = [bool]$FailDescription; failReadAt = $FailReadAt; reads = 0; jobReads = 0; gateStaff = $GateStaff; noGateCopy = [bool]$NoGateCopy; gateNoCap = [bool]$GateNoCap; failCreate = $FailCreate; noResources = [bool]$NoResources; log = @() } -Depth 8))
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

# ---- A workflow without the coding task: the iteration starts from the test run task, and the coding task is new ----
Set-State -NoCoding
$r = Invoke-CompleteReview @('-Iterate', '-WhatIf')
Assert-Test 'no coding task, plan: the developer of the test run task' ($r.Code -eq 0 -and $r.Text.Contains('Developer: SCW (Samuel Wang), the assignee of the last test run task 300 Queue for DAT Test Run (SCW, CLS): the workflow has no closed or cancelled coding task (CDF or COD) with an assignee before the review task.')) $r.Text
Assert-Test 'no coding task, plan: the tasks, the new task, and no change' ($r.Text.Contains('Tasks of the iteration, in the workflow of the task: 300 Queue for DAT Test Run (SCW, CLS); 320 Code Review of Functionality (with CB) (AEM, SUS).') -and $r.Text.Contains('CompleteReview adds the task "Address review comments" (CDF, 30 minutes) for SCW before the tasks of the iteration.') -and -not $r.Text.Contains('Copy of the coding task') -and -not $r.Text.Contains('New test run task') -and $r.Text.Contains('complete the task as Iteration required with these tasks, add the coding task, assign the copy of the review task to the capability DDR, and move the tasks that did not start') -and -not (Get-State).log.Count) "$($r.Text) :: $(Get-Changes)"
Set-State -NoCoding -Following
$r = Invoke-CompleteReview @('-Iterate', '-Confirm:$false')
$state = Get-State
$fix = $state.tasks['added-1']
Assert-Test 'no coding task: the iteration from the test run task, and the new coding task before it' ($r.Code -eq 0 -and (Get-Changes).Contains("selected test-1,$review | create added-1 CDF Address review comments 30x2 staff-SCW after waiting-1 before copy-1") -and $fix.seq -eq 321 -and $fix.staff -eq 'SCW' -and (Get-Copy 322 'SH0') -and (Get-Copy 323 'CBC') -and -not (Get-Changes).Contains('description')) "$($r.Text) :: $(Get-Changes)"
Assert-Test 'no coding task: the copy of the review task and the moves use the sequences of now' ($r.Text.Contains('CompleteReview added to the iteration: 321 Address review comments (SCW, ASN).') -and $r.Text.Contains('The copy 323 of the review task has no assignee') -and $state.tasks['waiting-1'].seq -eq 323 -and $state.tasks['following-1'].seq -eq 324 -and $r.Text.Contains('CompleteReview completed the task as Iteration required.')) "$($r.Text) :: $(Get-Changes)"

# ---- A workflow without the test run task: the new one comes between the copies ----
Set-State -NoTest
$r = Invoke-CompleteReview @('-Iterate', '-Confirm:$false')
$state = Get-State
$test = $state.tasks['added-1']
Assert-Test 'no test run task: the plan tells the new task' ($r.Text.Contains('New test run task: the workflow has no closed Queue for DAT Test Run task (SH0 or SHV) after the coding task. CompleteReview adds the task "Queue for DAT Test Run" (SHV, 1 minute) for SCW before the copy of the review task.')) $r.Text
Assert-Test 'no test run task: the new task between the copy of the coding task and the copy of the review task' ($r.Code -eq 0 -and (Get-Changes).Contains("selected coding-1,$review | create added-1 SHV Queue for DAT Test Run 1x2 staff-SCW after copy-1 before copy-2") -and (Get-Copy 321 'CDF').desc -eq 'Address review comments' -and $test.seq -eq 322 -and $test.staff -eq 'SCW' -and -not (Get-Copy 323 'CBC').staff -and $state.tasks['waiting-1'].seq -eq 323 -and $r.Text.Contains('CompleteReview added to the iteration: 322 Queue for DAT Test Run (SCW, ASN).')) "$($r.Text) :: $(Get-Changes)"
# A failed read after the new task: the moves still read the sequence of the copy of the review task.
Set-State -NoTest -FailReadAt 4
$r = Invoke-CompleteReview @('-Iterate', '-Confirm:$false')
Assert-Test 'no test run task, a failed read after it: the message, and the moves into the sequence of now' ($r.Code -eq 1 -and $r.Text.Contains('(HTTP 503): test. Examine the sequences of the tasks of the iteration in ediProd.') -and (Get-State).tasks['waiting-1'].seq -eq 323 -and $r.Text.Contains('added the task "Queue for DAT Test Run"')) "$($r.Text) :: $(Get-Changes)"
# No copy of the review task: the new test run task has no place.
Set-State -NoTest -NoGateCopy
$r = Invoke-CompleteReview @('-Iterate', '-Confirm:$false')
Assert-Test 'no test run task and no copy of the review task: the message tells the task to add' ($r.Code -eq 1 -and -not (Get-Changes).Contains('create') -and $r.Text.Contains('CompleteReview did not add the test run task without the copy of the review task: in ediProd, add the task "Queue for DAT Test Run" for SCW before the copy of the review task.')) "$($r.Text) :: $(Get-Changes)"

# ---- A coding task that nobody took and no test run task: the iteration is only the copy of the review task, and both tasks are new ----
Set-State -CodingStatus 'ASN' -CodingStaff '' -NoTest
$r = Invoke-CompleteReview @('-Iterate', '-WhatIf')
Assert-Test 'no closed coding and no test run task, no closed task: -Developer is necessary' ($r.Code -eq 1 -and $r.Text.Contains('The developer is not known') -and $r.Text.Contains('Give -Developer: ediProd accepts SCW, XYZ.') -and -not (Get-State).log.Count) $r.Text
$r = Invoke-CompleteReview @('-Iterate', '-Developer', 'scw', '-Confirm:$false')
$state = Get-State
Assert-Test 'no closed coding and no test run task: the iteration from the review task itself' ($r.Code -eq 0 -and (Get-Changes).Contains("complete IterationRequired SCW RFF | selected $review | create added-1 CDF Address review comments 30x2 staff-SCW after waiting-1 before copy-1 | create added-2 SHV Queue for DAT Test Run 1x2 staff-SCW after added-1 before copy-1") -and -not $state.jobReads) "$($r.Text) :: $(Get-Changes)"
Assert-Test 'no closed coding and no test run task: coding, test run, and review in this order' ($state.tasks['added-1'].seq -eq 321 -and $state.tasks['added-2'].seq -eq 322 -and (Get-Copy 323 'CBC') -and $state.tasks['waiting-1'].seq -eq 323 -and $r.Text.Contains('CompleteReview added to the iteration: 321 Address review comments (SCW, ASN); 322 Queue for DAT Test Run (SCW, ASN).')) "$($r.Text) :: $(Get-Changes)"
# ediProd refuses the new coding task: the test run task and the other steps still run.
Set-State -CodingStatus 'ASN' -CodingStaff '' -NoTest -FailCreate 'CDF'
$r = Invoke-CompleteReview @('-Iterate', '-Developer', 'SCW', '-Confirm:$false')
$state = Get-State
Assert-Test 'a refused new coding task: the other steps run, and the message tells the task to add' ($r.Code -eq 1 -and $state.tasks['added-1'].type -eq 'SHV' -and $state.tasks['added-1'].seq -eq 321 -and (Get-Copy 322 'CBC') -and $state.tasks['waiting-1'].seq -eq 322 -and $r.Text.Contains('added the task "Queue for DAT Test Run"') -and $r.Text.Contains('but ediProd did not create the task "Address review comments" (HTTP 400): test refusal. In ediProd, add the coding task "Address review comments" for SCW before the tasks of the iteration.')) "$($r.Text) :: $(Get-Changes)"
# A failed read of the iteration: the message tells the tasks to add.
Set-State -CodingStatus 'ASN' -CodingStaff '' -NoTest -FailReadAt 2
$r = Invoke-CompleteReview @('-Iterate', '-Developer', 'SCW', '-Confirm:$false')
Assert-Test 'a failed read of the iteration: the tasks to add are in the steps that are left' ($r.Code -eq 1 -and $r.Text.Contains('Then in ediProd, add the coding task "Address review comments" for SCW before the tasks of the iteration, add the task "Queue for DAT Test Run" for SCW before the copy of the review task, assign the copy of the review task to the capability DDR, and move the tasks that did not start')) "$($r.Text) :: $(Get-Changes)"

# ---- A workflow without a coding, design, or test run task, also in the tasks that ediProd offers: only the task of the fixes is new ----
# The developer that ediProd suggests counts only with a closed task of theirs before the review task.
Set-State -NoCoding -NoTest -Other 'SCW'
$r = Invoke-CompleteReview @('-Iterate', '-WhatIf')
Assert-Test 'no work task: the developer that ediProd suggests, and no test run task' ($r.Code -eq 0 -and $r.Text.Contains('Developer: SCW (Samuel Wang), whom ediProd suggests from the closed tasks before the review task: the workflow has no coding, design, or test run task before the review task, and ediProd offers none of other workflows.') -and $r.Text.Contains('complete the task as Iteration required with these tasks, add the coding task, assign') -and -not $r.Text.Contains('test run task:') -and -not (Get-State).jobReads) $r.Text
Set-State -NoCoding -NoTest -Other 'XYZ'
$r = Invoke-CompleteReview @('-Iterate', '-WhatIf')
Assert-Test 'the suggestion of ediProd without a closed task of theirs does not count' ($r.Code -eq 1 -and $r.Text.Contains('The developer is not known')) $r.Text
Set-State -NoCoding -NoTest
$r = Invoke-CompleteReview @('-Iterate', '-Developer', 'SCW', '-Confirm:$false')
$state = Get-State
Assert-Test 'no work task: the iteration from the review task, and only the coding task is new' ($r.Code -eq 0 -and (Get-Changes).Contains("complete IterationRequired SCW RFF | selected $review | create added-1 CDF Address review comments 30x2 staff-SCW after waiting-1 before copy-1") -and -not (Get-Changes).Contains('SHV') -and $state.tasks['added-1'].seq -eq 321 -and (Get-Copy 322 'CBC') -and $state.tasks['waiting-1'].seq -eq 322) "$($r.Text) :: $(Get-Changes)"

# ---- A design review: the design task is the work under review, and the iteration has no test run ----
Set-State -NoCoding -NoTest -Design 'XYZ'
$r = Invoke-CompleteReview @('-Iterate', '-WhatIf')
Assert-Test 'design review, plan: the designer, the copy of the design task, and no test run task' ($r.Code -eq 0 -and $r.Text.Contains('Developer: XYZ (Xavier Young), the assignee of the last design task 200 Detailed Design (Build) (XYZ, CLS). ediProd suggests SCW (Samuel Wang).') -and $r.Text.Contains('Tasks of the iteration, in the workflow of the task: 200 Detailed Design (Build) (XYZ, CLS); 320 Code Review of Functionality (with CB) (AEM, SUS).') -and $r.Text.Contains('Copy of the design task: the title "Address review comments" instead of "Detailed Design (Build)".') -and $r.Text.Contains('give the copy of the design task its title') -and -not $r.Text.Contains('New ') -and -not (Get-State).log.Count) "$($r.Text) :: $(Get-Changes)"
$r = Invoke-CompleteReview @('-Iterate', '-Confirm:$false')
$state = Get-State
Assert-Test 'design review: the copy of the design task with the title, and no new task' ($r.Code -eq 0 -and (Get-Changes).Contains("complete IterationRequired XYZ RFF | selected design-1,$review") -and -not (Get-Changes).Contains('create') -and (Get-Copy 321 'DDB').desc -eq 'Address review comments' -and (Get-Copy 322 'CBC') -and $state.tasks['waiting-1'].seq -eq 322 -and $r.Text.Contains('The copy 321 of the design task has the title "Address review comments".')) "$($r.Text) :: $(Get-Changes)"
# A design task that is not closed: the new task has its type, and its assignee is the developer.
Set-State -NoCoding -NoTest -Design 'SCW' -DesignStatus 'SUS' -DesignType 'DES'
$r = Invoke-CompleteReview @('-Iterate', '-Confirm:$false')
$state = Get-State
Assert-Test 'design review, a design task in work: the plan of the new design task' ($r.Text.Contains('Developer: SCW (Samuel Wang), the assignee of the design task 200 Detailed Design (Build) (SCW, SUS), which is not closed.') -and $r.Text.Contains('New design task: the workflow has no closed or cancelled design task (DDB or DES) with an assignee before the review task. CompleteReview adds the task "Address review comments" (DES, 30 minutes) for SCW before the tasks of the iteration.') -and -not $r.Text.Contains('test run task:')) $r.Text
Assert-Test 'design review, a design task in work: a new design task, and no test run task' ($r.Code -eq 0 -and (Get-Changes).Contains("selected $review | create added-1 DES Address review comments 30x2 staff-SCW after waiting-1 before copy-1") -and -not (Get-Changes).Contains('SHV') -and $state.tasks['added-1'].seq -eq 321 -and (Get-Copy 322 'CBC') -and $r.Text.Contains('CompleteReview added to the iteration: 321 Address review comments (SCW, ASN).')) "$($r.Text) :: $(Get-Changes)"
# A coding task comes before a design task: the review is a review of the code.
Set-State -Design 'XYZ'
$r = Invoke-CompleteReview @('-Iterate', '-WhatIf')
Assert-Test 'a workflow with a design task and a coding task: the coding task is the work' ($r.Code -eq 0 -and $r.Text.Contains('the assignee of the last coding task 260 Coding of Functionality (SCW, CLS).') -and $r.Text.Contains('Tasks of the iteration, in the workflow of the task: 260 Coding of Functionality (SCW, CLS); 300 Queue for DAT Test Run (SCW, CLS); 320') -and -not (Get-State).jobReads) $r.Text

# ---- A workflow with only review tasks: the work is in the tasks that ediProd offers of another workflow ----
Set-State -NoCoding -NoTest -Elsewhere 'closed'
$r = Invoke-CompleteReview @('-Iterate', '-WhatIf')
Assert-Test 'the work in another workflow, plan: the developer and the tasks with their workflow' ($r.Code -eq 0 -and $r.Text.Contains('Developer: SCW (Samuel Wang), the assignee of the last coding task 110 Coding of Functionality (SCW, CLS) of the workflow "Coding".') -and $r.Text.Contains('Tasks of the iteration: 110 Coding of Functionality (SCW, CLS) of the workflow "Coding"; 125 Queue for DAT Test Run (SCW, CLS) of the workflow "Coding"; 320 Code Review of Functionality (with CB) (AEM, SUS). ediProd copies them into the workflow of the review task.') -and $r.Text.Contains('Copy of the coding task: the title "Address review comments" instead of "Coding of Functionality".') -and -not $r.Text.Contains('New ') -and (Get-State).jobReads -eq 1 -and -not (Get-State).log.Count) "$($r.Text) :: $(Get-Changes)"
$r = Invoke-CompleteReview @('-Iterate', '-Confirm:$false')
$state = Get-State
Assert-Test 'the work in another workflow: its copies are in the workflow of the review task' ($r.Code -eq 0 -and (Get-Changes).Contains("complete IterationRequired SCW RFF | selected far-coding,far-test,$review") -and -not (Get-Changes).Contains('create') -and (Get-Copy 321 'CDF').desc -eq 'Address review comments' -and (Get-Copy 322 'SH0') -and -not (Get-Copy 323 'CBC').staff -and $state.tasks['waiting-1'].seq -eq 323 -and $state.tasks['far-coding'].desc -eq 'Coding of Functionality' -and $state.tasks['far-coding'].seq -eq 110) "$($r.Text) :: $(Get-Changes)"
# The tasks of the other workflow that nobody took: both tasks are new, with the capabilities of those tasks.
Set-State -NoCoding -NoTest -Elsewhere 'open' -NoResources
$r = Invoke-CompleteReview @('-Iterate', '-Confirm:$false')
$state = Get-State
Assert-Test 'open tasks in another workflow: the plan of the two new tasks' ($r.Text.Contains('Developer: not known: the workflow has no coding task before the review task, and the other workflows that ediProd offers have no closed or cancelled coding task (CDF or COD) with an assignee, and no other task tells the developer.') -and $r.Text.Contains('Tasks of the iteration, in the workflow of the task: 320 Code Review of Functionality (with CB) (AEM, SUS).') -and $r.Text.Contains('(CDF, 30 minutes) for the capability DDV, without an assignee before the tasks of the iteration.') -and $r.Text.Contains('New test run task: the other workflows that ediProd offers have no closed Queue for DAT Test Run task (SH0 or SHV) before the review task. CompleteReview adds the task "Queue for DAT Test Run" (SHV, 1 minute) for the capability DDV, without an assignee before the copy of the review task.')) $r.Text
Assert-Test 'open tasks in another workflow: the new tasks are in the workflow of the review task' ($r.Code -eq 0 -and (Get-Changes).Contains("selected $review | create added-1 CDF Address review comments 30x2 cap-DDV after waiting-1 before copy-1 | create added-2 SHV Queue for DAT Test Run 1x2 cap-DDV after added-1 before copy-1") -and $state.tasks['added-1'].seq -eq 321 -and $state.tasks['added-2'].seq -eq 322 -and (Get-Copy 323 'CBC') -and $state.tasks['far-test'].seq -eq 125) "$($r.Text) :: $(Get-Changes)"
# A design task of another workflow: a design review, without a test run.
Set-State -NoCoding -NoTest -Elsewhere 'design'
$r = Invoke-CompleteReview @('-Iterate', '-WhatIf')
Assert-Test 'a design task in another workflow: the designer, and no test run task' ($r.Code -eq 0 -and $r.Text.Contains('Developer: XYZ (Xavier Young), the assignee of the last design task 10 Create Specification (XYZ, CLS) of the workflow "Design".') -and $r.Text.Contains('Tasks of the iteration: 10 Create Specification (XYZ, CLS) of the workflow "Design"; 320') -and -not $r.Text.Contains('New ')) $r.Text
# Passed takes the developer in the same way.
Set-State -NoCoding -NoTest -Elsewhere 'closed'
$r = Invoke-CompleteReview @('-Pass', '-NoAspect', '-Confirm:$false')
Assert-Test 'the work in another workflow: Passed names its developer' ($r.Code -eq 0 -and (Get-Changes) -eq 'complete Passed SCW ') "$($r.Text) :: $(Get-Changes)"

# ---- A coding task that is not closed: its assignee is the developer, and the iteration gets a new coding task ----
Set-State -CodingStatus 'SUS'
$r = Invoke-CompleteReview @('-Iterate', '-WhatIf')
Assert-Test 'a coding task in work: its assignee is the developer, and the coding task is new' ($r.Code -eq 0 -and $r.Text.Contains('Developer: SCW (Samuel Wang), the assignee of the coding task 260 Coding of Functionality (SCW, SUS), which is not closed.') -and $r.Text.Contains('Tasks of the iteration, in the workflow of the task: 300 Queue for DAT Test Run (SCW, CLS); 320 Code Review') -and $r.Text.Contains('New coding task:')) $r.Text

# The assignee of that coding task has no closed task: ediProd does not accept them, and nothing changes.
Set-State -CodingStatus 'SUS' -CodingStaff 'ABC'
$r = Invoke-CompleteReview @('-Iterate', '-Confirm:$false')
Assert-Test 'a coding task in work of a staff member without a closed task: ediProd does not accept them' ($r.Code -eq 1 -and $r.Text.Contains('ediProd does not accept ABC as the developer of this review. It accepts: SCW, XYZ. It accepts only a staff member with a closed task in the workflows of the review.') -and -not (Get-State).log.Count) "$($r.Text) :: $(Get-Changes)"

# ---- A workflow whose tasks nobody took: ediProd knows no developer, and the review names none ----
Set-State -CodingStatus 'ASN' -CodingStaff '' -NoTest -NoResources
$r = Invoke-CompleteReview @('-Iterate', '-WhatIf')
Assert-Test 'no developer, plan: the review names none, and the new tasks go to the capability' ($r.Code -eq 0 -and $r.Text.Contains('Developer: not known: the workflow has no closed or cancelled coding task (CDF or COD) with an assignee before the review task, and no other task tells the developer. ediProd has no staff member with a closed task in the workflows of the review: the review names no developer.') -and $r.Text.Contains('(CDF, 30 minutes) for the capability DDV, without an assignee before the tasks of the iteration.') -and $r.Text.Contains('(SHV, 1 minute) without an assignee and a capability before the copy of the review task.') -and -not (Get-State).log.Count) "$($r.Text) :: $(Get-Changes)"
$r = Invoke-CompleteReview @('-Iterate', '-Confirm:$false')
$state = Get-State
Assert-Test 'no developer: the iteration without a developer, and the new tasks without an assignee' ($r.Code -eq 0 -and (Get-Changes).Contains("complete IterationRequired  RFF | selected $review | create added-1 CDF Address review comments 30x2 cap-DDV after waiting-1 before copy-1 | create added-2 SHV Queue for DAT Test Run 1x2 nobody after added-1 before copy-1") -and -not $state.tasks['added-1'].staff -and $state.tasks['added-1'].cap -eq 'DDV' -and (Get-Copy 323 'CBC') -and $r.Text.Contains('CompleteReview added to the iteration: 321 Address review comments (ASN); 322 Queue for DAT Test Run (ASN).')) "$($r.Text) :: $(Get-Changes)"
# -Developer gives the assignee of the new tasks. ediProd still gets no developer of the review.
Set-State -CodingStatus 'ASN' -CodingStaff '' -NoTest -NoResources
$r = Invoke-CompleteReview @('-Iterate', '-Developer', 'SCW', '-Confirm:$false')
Assert-Test 'no developer in ediProd, -Developer: the new tasks are theirs' ($r.Code -eq 0 -and $r.Text.Contains('Developer: SCW, given with -Developer. ediProd has no staff member with a closed task in the workflows of the review: the review names no developer.') -and (Get-Changes).Contains("complete IterationRequired  RFF | selected $review | create added-1 CDF Address review comments 30x2 staff-SCW after") -and (Get-State).tasks['added-2'].staff -eq 'SCW') "$($r.Text) :: $(Get-Changes)"
# Passed needs no developer.
Set-State -CodingStatus 'ASN' -CodingStaff '' -NoTest -NoResources
$r = Invoke-CompleteReview @('-Pass', '-NoAspect', '-Confirm:$false')
Assert-Test 'no developer: Passed names none' ($r.Code -eq 0 -and (Get-Changes) -eq 'complete Passed  ' -and $r.Text.Contains('Developer: not known:') -and $r.Text.Contains('CompleteReview completed the task as Passed.')) "$($r.Text) :: $(Get-Changes)"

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
