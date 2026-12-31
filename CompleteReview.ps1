<#
.SYNOPSIS
Completes an ediProd review task with its result: Passed, or Iteration required.

.DESCRIPTION
CompleteReview completes a review task with a quality containment barrier, such as an aspect review or a code review,
as the Containment Barrier Outcome dialog of ediProd does. It uses the same API as that dialog.

With -Pass, the result is Passed. For an aspect review task, CompleteReview first marks all files of each aspect review
of the task as Accepted on the Crikey page, as Accept All and Save Changes do. It finds the aspect reviews as
GetAspectTaskPR -AllAspects does. Crikey does not change a checked-in file. Then it completes the task.
Crikey lets only a reviewer with the capability of the aspect change its files. A team can keep a capability off the
staff record of its reviewers, so that the tasks of the capability do not fill their boards: they take these tasks from
another section of the board. When Crikey tells that you do not have the capability, the plan says so, and CompleteReview
leaves the files of that aspect as they are and completes the task. A reviewer with the capability can accept them.

With -Iterate, the result is Iteration required. ediProd creates the iteration in the workflow of the task. It copies
these tasks of the workflow, which come before the review task:
  - The last closed coding task (CDF or COD), or without one the last cancelled one (CAN). The iteration starts from it.
  - Each closed Queue for DAT Test Run task (SH0 or SHV) after that coding task.
  - The review task, the gate of the iteration.
A workflow can have no such coding task or no such test run task: for example, the developer did not close the coding
task, or no test run task is closed. ediProd then creates the iteration without that task. Without the coding
task, the iteration starts from the last closed test run task before the review task, or else from the review task
itself. Then CompleteReview adds the tasks that the iteration does not have, for the developer: a coding task (CDF, 30
minutes) with the title of -FixTitle before the tasks of the iteration, and a Queue for DAT Test Run task (SHV, 1
minute) before the copy of the review task.
A design review is a review task in a workflow with a design task (DDB or DES) and no coding task before the review
task. An example is the review of a specification. The design task is then the work under review. ediProd copies the
last closed design task, or else the last cancelled one, and the review task. Without such a design task,
CompleteReview adds a task with the title of -FixTitle and the type of the last design task (30 minutes). The
iteration of a design review has no test run task.
A workflow can have only review tasks: no coding, design, or test run task before the review task. The work under
review is then in the tasks of other workflows that ediProd offers for the iteration. These are the tasks of the
workflows that the review task waits for. The rules above apply to these tasks, and ediProd copies them into the
workflow of the review task. When ediProd offers no such task either, CompleteReview adds only the coding task.
Then the copy of the coding task gets the title of -FixTitle: the copy keeps the title of the work under review, such
as Manually Patch STD. ediProd gives the copy of the review task to you: CompleteReview removes you from it, and the copy
keeps its capability with the status OPN, so that the first free reviewer with the capability reviews the fixes. A copy
without a capability first gets the capability of the review task. A review task without a capability keeps the copy
with you. Then the tasks of the sequence of the review task that did not start (OPN or ASN)
go into the sequence of the new gate.

ediProd does not ask for your capabilities to complete a review task or to create an iteration.

The developer, whose work is under review, is the assignee of the last closed coding task (CDF or COD) before the
review task, or without one of the last cancelled one (CAN). When the developers changed, this is the last one.
Without such a task, the developer is the assignee of the last coding task that is not closed, or else of the last
closed test run task. Without these, the developer is the staff member that ediProd suggests, when a closed task of the
workflow before the review task is theirs. In a design review, the design tasks take the place of the coding tasks. For
a workflow with only review tasks, the tasks are those that ediProd offers of other workflows. -Developer gives another
developer.
ediProd accepts as the developer of a review only a staff member with a closed task in the workflows of the review.
When ediProd has no such staff member, the review names no developer, and -Developer gives only the assignee of the new
tasks of an iteration. Without a developer, a new task gets no assignee: it gets the capability of the last task of its
type before the review task, when the workflow has one.

With -Pass and -PullRequest, CompleteReview also approves each pull request on GitHub at its head commit. It does this
first, before the changes in Crikey and ediProd, with the GitHub CLI (gh) and its account. When your last review of a
pull request is an approval at the head commit, CompleteReview does not approve it again: after a problem, you can run
CompleteReview again. CompleteReview stops before a change when a pull request is closed, when you are its author, or
when you have a pending review of it.

An iteration requests no changes on GitHub: the copy of the review task can go to another reviewer (see above), and
a request of changes of yours stays until you approve. The comments of the review go to the pull requests as a
review of comments, as FinishReview publishes them.

The output tells the plan and the result, one line each. Errors go to stderr. An error after a change tells the changes.
Give -WhatIf to read the task and see the plan: CompleteReview then changes nothing.

Exit codes:
  0    CompleteReview completed the task, or showed the plan with -WhatIf.
  1    The argument is not valid, the task cannot get this result, or a step failed. The message tells what changed.
  130  Ctrl+C stopped CompleteReview.

CompleteReview uses the token of the edi CLI for ediProd, the Windows sign-in of the user for Crikey, and the account of
the GitHub CLI for GitHub. When ediProd does not accept the token, it starts EdiLogin once, unless you give -NoLogin.

.PARAMETER Task
The ediProd review task: its key (a GUID), or its ediProd link, which contains /ProcessTaskForJob/<key>.

.PARAMETER Pass
Completes the task as Passed.

.PARAMETER Iterate
Completes the task as Iteration required, and creates the iteration.

.PARAMETER Reason
The reason of the iteration, such as RFF (General refactor or re-work required). Default: RFF.

.PARAMETER FixTitle
With -Iterate: the title of the copy of the coding or design task, or of the new task, from 20 to 50 characters, as edi
accepts. Default: Address review comments.

.PARAMETER Developer
The staff code of the developer whose work is under review. Default: the assignee of the last closed coding task, or
else of the last cancelled one. The description tells the default of a workflow without them, and of a design review.

.PARAMETER Minutes
The actual duration of the review task, in minutes. Default: 14.

.PARAMETER NoAspect
With -Pass: the task has no aspect review, such as a code review. CompleteReview does not change Crikey.

.PARAMETER PullRequest
With -Pass: the links of the pull requests under review, which get your approval on GitHub, such as
https://github.com/WiseTechGlobal/CargoWise/pull/123. Give one or more, separated with commas. Not with -Iterate.

.PARAMETER Comment
With -Pass -PullRequest: the text of the approvals on GitHub. Default: no text.

.PARAMETER CrikeyUrl
The address of the Crikey site. Default: https://crikey.wtg.zone.

.PARAMETER NoLogin
Does not start EdiLogin when ediProd does not accept the sign-in of the edi CLI.

.PARAMETER WhatIf
Reads the task and the pull requests, and shows the plan. CompleteReview then does not change ediProd, Crikey, or
GitHub.

.PARAMETER Help
Shows this help.

.EXAMPLE
CompleteReview 1d32e004-5b7d-4350-902c-0341862d27c3 -Iterate -WhatIf
Shows the plan of the iteration.

.EXAMPLE
CompleteReview 1d32e004-5b7d-4350-902c-0341862d27c3 -Pass
Marks the files of the aspect reviews as Accepted, and completes the task as Passed.

.EXAMPLE
CompleteReview 1d32e004-5b7d-4350-902c-0341862d27c3 -Pass -NoAspect -PullRequest https://github.com/WiseTechGlobal/CargoWise/pull/123
Approves the pull request on GitHub, and completes the task as Passed.
#>

#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false, SupportsShouldProcess)]
param(
	[Parameter(Position = 0)]
	[string]$Task,
	[switch]$Pass,
	[switch]$Iterate,
	[string]$Reason = 'RFF',
	[string]$FixTitle = 'Address review comments',
	[string]$Developer,
	[ValidateRange(0, 1440)]
	[int]$Minutes = 14,
	[switch]$NoAspect,
	[string[]]$PullRequest,
	[string]$Comment,
	[string]$CrikeyUrl = 'https://crikey.wtg.zone',
	[switch]$NoLogin,
	[Alias('h')]
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
# Typed in pwsh, CompleteReview runs in the session of the user, whose profile can change this; it expects the default.
Set-StrictMode -Off
. (Join-Path $PSScriptRoot 'Common\common.ps1')

trap {
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 130 }
	Write-ErrorLine ("CompleteReview: $($_.Exception.Message)")
	exit 1
}

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	return
}

# The types of the tasks that queue the DAT test run: an iteration copies SH0 as SHV.
$testTaskTypes = 'SH0', 'SHV'
# The types of the design tasks: Detailed Build Design (DDB) and Design (DES), such as a specification. A design review
# reviews the work of a design task, as a code review reviews the work of a coding task.
$designTaskTypes = 'DDB', 'DES'
# The tasks that CompleteReview adds to an iteration when ediProd has no task to copy: the type and the low estimate in
# minutes, and for the test run task its title. The task of the work gets the title of -FixTitle, and in a design review
# the type of the last design task. The high estimate is two times the low one, the default of ediProd.
$addedWork = @{ Type = 'CDF'; Minutes = 30 }
$addedTest = @{ Type = 'SHV'; Title = 'Queue for DAT Test Run'; Minutes = 1 }

# The kind of the work in a list of tasks: 'coding' with a coding task, 'design' with a design task and no coding task,
# 'coding' with only a test run task, or $null. A design review has no test run.
function Get-WorkKind {
	param([object[]]$Tasks)
	$types = @($Tasks | ForEach-Object { [string]$_.P9_Type })
	if (@($types | Where-Object { $_ -in $paveCodingTaskTypes }).Count) { return 'coding' }
	if (@($types | Where-Object { $_ -in $designTaskTypes }).Count) { return 'design' }
	if (@($types | Where-Object { $_ -in $testTaskTypes }).Count) { return 'coding' }
}

# The task of the work under review in a list of tasks: the last closed task of the types with an assignee, or else the
# last cancelled one (CAN), such as of a developer who cancelled the task after the work. $null when the list has none.
function Find-WorkTask {
	param([object[]]$Tasks, [string[]]$Types)
	$candidates = @($Tasks | Where-Object { $_.P9_Type -in $Types -and $_.P9_GS_NKAssignedStaffMember })
	$closed = @($candidates | Where-Object { $_.P9_Status -eq 'CLS' }) | Select-Object -Last 1
	if ($closed) { return $closed }
	@($candidates | Where-Object { $_.P9_Status -eq 'CAN' }) | Select-Object -Last 1
}

# Runs a step after a change. A problem tells the changes before it.
function Invoke-Step {
	param([string]$Done, [scriptblock]$Step)
	try { & $Step } catch { throw "CompleteReview $Done, but $($_.Exception.Message)" }
}

# Joins the changes for a message: "a", "a and b", or "a, b, and c".
function Join-Changes {
	param([string[]]$Changes)
	$items = @($Changes | Where-Object { $_ })
	if ($items.Count -le 2) { return $items -join ' and ' }
	"$($items[0..($items.Count - 2)] -join ', '), and $($items[-1])"
}

# Runs a change. After other changes, a problem tells them.
function Invoke-Change {
	param([string[]]$Done, [scriptblock]$Change)
	if (@($Done | Where-Object { $_ }).Count) { Invoke-Step (Join-Changes $Done) $Change } else { & $Change }
}

# ---- GitHub ----

# The plans of the GitHub reviews of -PullRequest. Stops when a pull request cannot get its review.
function Get-GitHubPlans {
	if (-not $pullRequests.Count) { return }
	$login = Get-GitHubLogin
	$plans = @(foreach ($pullRequest in $pullRequests) { Get-GitHubReviewPlan $pullRequest $login $gitHubState })
	$problems = @($plans | Where-Object { $_.Problem } | ForEach-Object { "$($_.Url): $($_.Problem)" })
	if ($problems.Count) { throw "CompleteReview cannot approve $($problems -join '; '). Remove it from -PullRequest." }
	foreach ($plan in $plans) { $plan | Add-Member -NotePropertyName Login -NotePropertyValue $login -PassThru }
}

function Format-GitHubPlan {
	param([object]$Plan)
	$head = $Plan.Head.Substring(0, [Math]::Min(7, $Plan.Head.Length))
	if ($Plan.Skip) {
		"GitHub, as $($Plan.Login): $($Plan.Url) already has your approval at the head $($head): no change."
	} else {
		"GitHub, as $($Plan.Login): approve $($Plan.Url) at the head $head$(if ($gitHubComment) { ', with the text "' + $gitHubComment + '"' })."
	}
}

# Submits the GitHub reviews of the plans. Returns the changes, for the messages.
function Submit-GitHubReviews {
	param([object[]]$Plans)
	$reviewed = @()
	foreach ($plan in @($Plans | Where-Object { -not $_.Skip })) {
		Invoke-Change $reviewed { Submit-GitHubReview $plan $gitHubState $gitHubComment }
		$reviewed += "approved $($plan.Url) on GitHub"
	}
	$reviewed
}

# The aspect reviews of the task, from GetAspectTaskPR: their IDs and aspects.
function Get-TaskAspectReviews {
	param([string]$TaskId)
	$script = Join-Path $PSScriptRoot 'GetAspectTaskPR.ps1'
	$output = @(& ((Get-Process -Id $PID).Path) -NoProfile -File $script $TaskId -AllAspects -Format Json -NoLogin)
	if ($LASTEXITCODE -eq 130) { exit 130 }
	$records = if ($output.Count) { try { ($output -join "`n") | ConvertFrom-Json -NoEnumerate } catch { $null } }
	$reviews = @($records | Where-Object { $_.id })
	if (-not $reviews.Count) { throw 'CompleteReview did not find the aspect reviews of the task (see the message of GetAspectTaskPR). For a review without an aspect, give -NoAspect.' }
	$reviews
}

# The changes of the Crikey grid of each aspect review: its rows that are not accepted become Accepted. Crikey lets only a
# reviewer with the capability of the aspect change them: without it (HasCapability false), the plan changes no row.
function Get-CrikeyPlan {
	param([System.Net.Http.HttpClient]$Client, [uri]$Crikey, [object[]]$AspectReviews)
	foreach ($aspectReview in $AspectReviews) {
		$data = Get-AspectReviewData $Client $Crikey $aspectReview.id
		$rows = @($data.AspectDataPoints | Where-Object { $_ })
		$open = @($rows | Where-Object { -not $_.IsCheckedIn -and $_.Status -in 'PEN', 'REJ' })
		# An answer without the field, such as of another version of Crikey, tries the change.
		$noCapability = $data.HasCapability -eq $false
		$change = if ($noCapability) { @() } else { @($open | ForEach-Object { [pscustomobject]@{ Id = $_.Id; Comments = $_.Comments; Status = 'ACC' } }) }
		[pscustomobject]@{
			Id = $aspectReview.id
			Link = "$($Crikey.GetLeftPart([UriPartial]::Authority))/AspectReview/$($aspectReview.id)"
			Aspect = ConvertTo-PaveText $(if ($data.AspectInfo.Name) { $data.AspectInfo.Name } else { $aspectReview.aspect })
			Capability = ConvertTo-PaveText $(if ($data.Capability) { $data.Capability } else { $data.AspectInfo.Capability })
			NoCapability = $noCapability
			Rows = $rows.Count
			Open = $open.Count
			Change = $change
			Accepted = @($rows | Where-Object { $_.Status -eq 'ACC' }).Count
			Other = @($rows | Where-Object { $_.IsCheckedIn -or $_.Status -notin 'PEN', 'REJ', 'ACC' }).Count
		}
	}
}

# The capability of an aspect for a message, such as "the capability DDR".
function Format-CrikeyCapability {
	param([object]$Plan)
	if ($Plan.Capability) { "the capability $($Plan.Capability)" } else { 'the capability of the aspect' }
}

function Format-CrikeyPlan {
	param([object]$Plan)
	if ($Plan.NoCapability) {
		return "Crikey, aspect $($Plan.Aspect) ($($Plan.Link)): you do not have $(Format-CrikeyCapability $Plan), and Crikey lets only a reviewer with it accept the files: CompleteReview does not change them ($($Plan.Open) of $($Plan.Rows) files are not Accepted), and completes the task."
	}
	$parts = @("$($Plan.Change.Count) of $($Plan.Rows) files become Accepted")
	if ($Plan.Accepted) { $parts += "$($Plan.Accepted) are already Accepted" }
	if ($Plan.Other) { $parts += "$($Plan.Other) are checked in or have another status and do not change" }
	"Crikey, aspect $($Plan.Aspect) ($($Plan.Link)): $($parts -join ', ')."
}

function Complete-Task {
	param([object]$Session, [string]$TaskId, [string]$Response, [string]$DeveloperCode, [string]$ReasonCode, [string[]]$Selected)
	$answer = [ordered]@{ Response = $Response; ResourceCodeUnderReview = $(if ($DeveloperCode) { $DeveloperCode }); ReasonCode = $(if ($ReasonCode) { $ReasonCode }); SelectedTaskPKs = @($Selected) }
	$null = Invoke-PaveChange $Session "/cw1api/pave/tasks/$TaskId/complete" ([ordered]@{ ActualDurationInMinutes = $Minutes; ContainmentBarrierAnswer = $answer }) "complete the task as $Response"
}

# Creates a task right before the task Next of a workflow, as the board of ediProd does for a new task between two tasks
# (TryCreateTask of the TaskService of PAVE.Service in CargoWise): the task gets the sequence after the tasks before
# Next, and ediProd moves Next and the tasks after it when that sequence is theirs. Owner gives the staff member
# (StaffId) or the capability (CapabilityCode) of the task. Returns the key of the new task.
function Add-IterationTask {
	param([object]$Session, [string]$WorkflowId, [string]$NextId, [string]$Type, [string]$Title, [int]$Minutes, [hashtable]$Owner)
	$current = Get-PaveWorkflowTasks $Session $WorkflowId
	$next = $current | Where-Object { [string]$_.P9_PK -eq $NextId } | Select-Object -First 1
	if (-not $next) { throw "The workflow has no task $NextId now." }
	$previous = @($current | Where-Object { [int]$_.P9_Sequence -lt [int]$next.P9_Sequence }) | Select-Object -Last 1
	$request = [ordered]@{
		WorkflowId = $WorkflowId
		Description = $Title
		Type = $Type
		LowEstimate = $Minutes
		EstimateFactor = 2
		StaffId = $Owner.StaffId
		CapabilityCode = $Owner.CapabilityCode
		TargetPreviousTaskId = $(if ($previous) { [string]$previous.P9_PK })
		TargetNextTaskId = [string]$next.P9_PK
	}
	$created = Invoke-PaveChange $Session '/cw1api/pave/tasks' $request "create the task ""$Title"""
	$newId = [string]$created.newTaskId
	if (-not $newId) { throw "ediProd did not return the key of the new task ""$Title""." }
	$newId
}

function Invoke-CompleteReview {
	param([object]$Session, [string]$TaskId)
	$review = Get-PaveReviewTask $Session $TaskId
	if (-not $review) { throw "ediProd has no task $TaskId." }
	if ($review.P9_Status -notin 'ASN', 'WRK', 'SUS') { throw "The task has the status $($review.P9_Status): only an assigned, working, or suspended task can be completed." }
	if (-not $review.P9_GS_NKAssignedStaffMember) { throw 'The task has no assignee: run TakeTask first.' }
	$check = Invoke-Glow $Session 'GET' "/cw1api/pave/tasks/$TaskId/complete/pre-check" -What 'the completion check of the task'
	if (-not $check.isContainmentBarrierAnswerRequired) { throw 'The task is not a review with a quality containment barrier: complete it in another way.' }
	$details = $check.containmentBarrierDetails
	$response = if ($Pass) { 'Passed' } else { 'IterationRequired' }
	$options = @($details.possibleOptions)
	if ($response -notin $options) { throw "ediProd does not offer the result $response for this task. It offers: $($options -join ', ')." }

	$tasks = Get-PaveWorkflowTasks $Session $review.P9_FH_ProcessHeader
	# The work under review is in the tasks of the workflow before the review task. A workflow with only review tasks has
	# none: then it is in the tasks of the other workflows that ediProd offers for the iteration, the prerequisites of the
	# review task (IterateFromProcessTaskCollectionView in CargoWise). ediProd copies their tasks into the workflow of
	# the review task (CommitQualityIteration of ContainmentBarrierViewModel).
	$scope = @($tasks | Where-Object { [int]$_.P9_Sequence -lt [int]$review.P9_Sequence })
	$kind = Get-WorkKind $scope
	$elsewhere = $false
	$workflowNames = @{}
	if (-not $kind) {
		$own = [System.Collections.Generic.HashSet[string]]::new([string[]]@($tasks | ForEach-Object { [string]$_.P9_PK }), [StringComparer]::OrdinalIgnoreCase)
		foreach ($offer in @($details.tasks | Where-Object { $_.pk -and -not $own.Contains([string]$_.pk) })) { $workflowNames[[string]$offer.pk] = ConvertTo-PaveText $offer.workflowDescription }
		if ($workflowNames.Count) {
			$other = @(Get-PaveJobTasks $Session ([string]$review.P9_ParentID) | Where-Object { $workflowNames.ContainsKey([string]$_.P9_PK) })
			$otherKind = Get-WorkKind $other
			if ($otherKind) {
				$scope = $other
				$kind = $otherKind
				$elsewhere = $true
			}
		}
	}
	$design = $kind -eq 'design'
	$workName = if ($design) { 'design' } else { 'coding' }
	$workTypes = if ($design) { $designTaskTypes } else { $paveCodingTaskTypes }
	$work = Find-WorkTask $scope $workTypes
	# A task for a message: a task of another workflow with the name of its workflow.
	$format = {
		param([object]$Item)
		$name = if ($elsewhere) { $workflowNames[[string]$Item.P9_PK] }
		$place = if ($name) { ' of the workflow "' + $name + '"' }
		"$(Format-PaveTask $Item)$place"
	}
	# The closed test run tasks of a coding work: those after the coding task in its workflow, or without a coding task
	# the last one. A design review has no test run.
	$closed = @($scope | Where-Object { $_.P9_Status -eq 'CLS' })
	$tests = @(if (-not $design) { $closed | Where-Object { $_.P9_Type -in $testTaskTypes } })
	$tests = if ($work) {
		@($tests | Where-Object { [string]$_.P9_FH_ProcessHeader -eq [string]$work.P9_FH_ProcessHeader -and [int]$_.P9_Sequence -gt [int]$work.P9_Sequence })
	} else {
		@($tests | Select-Object -Last 1)
	}
	$resources = @($details.resourcesUnderReview | Where-Object { $_.code })
	$reviewer = [string]$review.P9_GS_NKAssignedStaffMember
	$typesText = $workTypes -join ' or '
	$noWork = if (-not $kind) {
		'the workflow has no coding, design, or test run task before the review task, and ediProd offers none of other workflows'
	} elseif ($elsewhere) {
		"the workflow has no $workName task before the review task, and the other workflows that ediProd offers have no closed or cancelled $workName task ($typesText) with an assignee"
	} else {
		"the workflow has no closed or cancelled $workName task ($typesText) with an assignee before the review task"
	}
	# Without that task, the developer is the assignee of the last task of its types that is not closed, such as a task
	# in work, or of the test run task, or else the staff member that ediProd suggests: the one with the most work in the
	# closed tasks before the review task (BestResourceUnderReviewProvider in CargoWise). The first resource of ediProd is
	# that staff member only when ediProd found one, so a closed task of these tasks must be theirs.
	$active = @($scope | Where-Object { $_.P9_Type -in $workTypes -and $_.P9_GS_NKAssignedStaffMember }) | Select-Object -Last 1
	$suggestion = if ($resources.Count) { [string]$resources[0].code }
	$developerCode = $null
	if ($Developer) {
		$developerCode = $Developer.Trim().ToUpperInvariant()
		$source = 'given with -Developer'
	} elseif ($work) {
		$developerCode = [string]$work.P9_GS_NKAssignedStaffMember
		$source = "the assignee of the last $workName task $(& $format $work)"
	} elseif ($active) {
		$developerCode = [string]$active.P9_GS_NKAssignedStaffMember
		$source = "the assignee of the $workName task $(& $format $active), which is not closed"
	} elseif ($tests.Count -and $tests[0].P9_GS_NKAssignedStaffMember) {
		$developerCode = [string]$tests[0].P9_GS_NKAssignedStaffMember
		$source = "the assignee of the last test run task $(& $format $tests[0]): $noWork"
	} elseif ($suggestion -and $suggestion -ne $reviewer -and $suggestion -in @($closed | ForEach-Object { [string]$_.P9_GS_NKAssignedStaffMember })) {
		$developerCode = $suggestion
		$source = "whom ediProd suggests from the closed tasks before the review task: $noWork$(if ($kind -eq 'coding') { ', and no closed test run task (SH0 or SHV) with an assignee' })"
	}
	# ediProd accepts as the developer of a review only a staff member with a closed task in the workflows of the review
	# (ResourceUnderReviewCollection in CargoWise). When ediProd has none, the review names no developer, as its dialog
	# then does.
	$resource = if ($developerCode) { $resources | Where-Object { $_.code -eq $developerCode } | Select-Object -First 1 }
	$codes = ($resources | ForEach-Object { $_.code }) -join ', '
	if ($resources.Count -and -not $developerCode) { throw "The developer is not known: $noWork, and no other task tells the developer. Give -Developer: ediProd accepts $codes." }
	if ($resources.Count -and -not $resource) { throw "ediProd does not accept $developerCode as the developer of this review. It accepts: $codes. It accepts only a staff member with a closed task in the workflows of the review." }
	$underReview = if ($resource) { $developerCode }
	$suggested = if ($resources.Count -and $resources[0].code -ne $developerCode) { " ediProd suggests $($resources[0].code) ($(ConvertTo-PaveText $resources[0].name))." }
	$unnamed = if (-not $resources.Count) { ' ediProd has no staff member with a closed task in the workflows of the review: the review names no developer.' }
	"Task: $(Format-PaveTask $review)."
	if ($developerCode) {
		"Developer: $developerCode$(if ($resource) { " ($(ConvertTo-PaveText $resource.name))" }), $source.$suggested$unnamed"
	} else {
		"Developer: not known: $noWork, and no other task tells the developer.$unnamed"
	}
	"Actual duration: $Minutes minutes."

	if ($Pass) {
		$crikeyPlans = @()
		$client = $null
		if (-not $NoAspect) {
			$crikey = Resolve-CrikeyUrl $CrikeyUrl
			$client = New-CrikeyClient
		}
		try {
			if ($client) {
				$crikeyPlans = @(Get-CrikeyPlan $client $crikey @(Get-TaskAspectReviews $TaskId))
				foreach ($plan in $crikeyPlans) { Format-CrikeyPlan $plan }
			}
			$gitHubPlans = @(Get-GitHubPlans)
			foreach ($plan in $gitHubPlans) { Format-GitHubPlan $plan }
			if ($WhatIfPreference) {
				"CompleteReview would $(Join-Changes @(
					if (@($gitHubPlans | Where-Object { -not $_.Skip }).Count) { 'approve the pull requests on GitHub' }
					if (@($crikeyPlans | Where-Object { $_.Change.Count }).Count) { 'mark these files as Accepted' }
					'complete the task as Passed'
				))."
				return
			}
			if (-not $PSCmdlet.ShouldProcess("the task $TaskId", 'Complete the task as Passed')) { return 'CompleteReview did not change the task.' }
			# GitHub first: after a problem in Crikey or ediProd, CompleteReview can run again.
			$reviewed = @(Submit-GitHubReviews $gitHubPlans)
			foreach ($item in $reviewed) { "CompleteReview $item." }
			$saved = @()
			$accepted = { if ($saved.Count) { "marked the files of the aspect reviews $($saved -join ', ') as Accepted" } }
			foreach ($plan in @($crikeyPlans | Where-Object { $_.Change.Count })) {
				$null = Invoke-Change ($reviewed + (& $accepted)) { Save-AspectReviewData $client $crikey $plan.Id $plan.Change }
				$saved += $plan.Aspect
			}
			if ($saved.Count) { "CompleteReview $(& $accepted)." }
			$null = Invoke-Change ($reviewed + (& $accepted)) { Complete-Task $Session $TaskId 'Passed' $underReview $null @() }
		} finally {
			if ($client) { $client.Dispose() }
		}
		foreach ($plan in @($crikeyPlans | Where-Object { $_.NoCapability -and $_.Open })) {
			"Crikey: CompleteReview did not change the files of the aspect $($plan.Aspect) ($($plan.Link)): a reviewer with $(Format-CrikeyCapability $plan) can accept them."
		}
		"CompleteReview completed the task as Passed."
		return
	}

	# Iteration required.
	$reasonCode = $Reason.Trim().ToUpperInvariant()
	$reasons = $details.reasons
	# ForEach-Object with a member name obeys -WhatIf, so the script blocks read the values.
	$reasonName = $reasons.PSObject.Properties | Where-Object { $_.Name -eq $reasonCode } | ForEach-Object { $_.Value } | Select-Object -First 1
	if (-not $reasonName) { throw "ediProd has no reason $reasonCode for an iteration. The reasons: $(($reasons.PSObject.Properties | ForEach-Object { $_.Name.ToUpperInvariant() }) -join ', ')." }
	# ediProd copies the task of the work (the coding task, or the design task of a design review), its test run tasks,
	# and the review task, and the iteration starts from the first of them. Without a task of the work and a test run
	# task, it starts from the review task itself, which ediProd accepts (CheckIterateFromTaskPK of
	# ContainmentBarrierViewModelValidation in CargoWise). CompleteReview then adds the tasks that ediProd did not have: the
	# task of the work, and for a coding work the test run task.
	$selected = @(@($work) + $tests + @($review) | Where-Object { $_ })
	$start = $selected[0]
	if ([string]$start.P9_PK -ne $TaskId -and -not @($details.tasks | Where-Object { [string]$_.pk -eq [string]$start.P9_PK }).Count) {
		throw "ediProd does not offer the $(if ($work) { $workName } else { 'test run' }) task $(& $format $start) as the start of the iteration."
	}
	$addWork = -not $work
	$addTest = $kind -eq 'coding' -and -not $tests.Count
	$fixTitle = $FixTitle.Trim()
	# The new task of a design work has the type of the last design task, such as DES for a specification.
	$fixType = if ($design) { [string](@($scope | Where-Object { $_.P9_Type -in $designTaskTypes }) | Select-Object -Last 1).P9_Type } else { $addedWork.Type }
	$workflowId = [string]$review.P9_FH_ProcessHeader
	# A new task is for the developer: before a change, a developer that ediProd does not find stops the plan. Without a
	# developer, the new task gets the capability of the last task of its types, such as a coding task that nobody took,
	# so that a staff member with the capability takes it.
	$staffId = if ($developerCode -and ($addWork -or $addTest)) { Find-PaveStaffId $Session $developerCode }
	$owner = {
		param([string[]]$Types)
		if ($developerCode) { return @{ StaffId = $staffId; Text = "for $developerCode" } }
		$like = @($scope | Where-Object { $_.P9_Type -in $Types }) | Select-Object -Last 1
		$code = if ($like) { try { ConvertTo-PaveText (Get-PaveTaskDetails $Session ([string]$like.P9_PK)).capability.code } catch { $null } }
		if ($code) { @{ CapabilityCode = $code; Text = "for the capability $code, without an assignee" } } else { @{ Text = 'without an assignee and a capability' } }
	}
	$workOwner = if ($addWork) { & $owner $workTypes }
	$testOwner = if ($addTest) { & $owner $testTaskTypes }
	$waiting = @($tasks | Where-Object { [int]$_.P9_Sequence -eq [int]$review.P9_Sequence -and $_.P9_Status -in 'OPN', 'ASN' -and [string]$_.P9_PK -ne $TaskId })
	# The tasks of another workflow that the iteration copies.
	$foreign = $elsewhere -and $selected.Count -gt 1
	"Reason: $reasonCode ($(ConvertTo-PaveText $reasonName))."
	"Tasks of the iteration$(if (-not $foreign) { ', in the workflow of the task' }): $(($selected | ForEach-Object { & $format $_ }) -join '; ').$(if ($foreign) { ' ediProd copies them into the workflow of the review task.' })"
	"Tasks that did not start, into the sequence of the new gate: $(if ($waiting.Count) { ($waiting | ForEach-Object { Format-PaveTask $_ }) -join '; ' } else { 'none' })."
	$workTitle = if ($work) { ConvertTo-PaveText $work.P9_Description }
	# ediProd gives the copy of the review task to its assignee: the copy goes to the capability instead.
	$capability = (Get-PaveTaskDetails $Session $TaskId).capability
	$capabilityCode = if ($capability.capabilityId) { ConvertTo-PaveText $capability.code }
	$fixPlan = if ($workTitle -ceq $fixTitle) { "keeps its title `"$fixTitle`"" } else { "the title `"$fixTitle`" instead of `"$workTitle`"" }
	$gatePlan = if ($capabilityCode) {
		"the capability $(if ($capability.displayName) { ConvertTo-PaveText $capability.displayName } else { $capabilityCode }) without an assignee, instead of $($reviewer): the first free reviewer with the capability takes it"
	} else {
		"the review task has no capability: the copy stays with $reviewer"
	}
	$estimate = { param([string]$Type, [int]$Low) "$Type, $Low minute$(if ($Low -ne 1) { 's' })" }
	if ($work) {
		"Copy of the $workName task: $fixPlan."
	} else {
		"New $workName task: $noWork. CompleteReview adds the task `"$fixTitle`" ($(& $estimate $fixType $addedWork.Minutes)) $($workOwner.Text) before the tasks of the iteration."
	}
	if ($addTest) {
		$noTest = if ($elsewhere) { 'the other workflows that ediProd offers have' } else { 'the workflow has' }
		"New test run task: $noTest no closed Queue for DAT Test Run task (SH0 or SHV) $(if ($work) { 'after the coding task' } else { 'before the review task' }). CompleteReview adds the task `"$($addedTest.Title)`" ($(& $estimate $addedTest.Type $addedTest.Minutes)) $($testOwner.Text) before the copy of the review task."
	}
	"Copy of the review task: $gatePlan."
	if ($WhatIfPreference) {
		"CompleteReview would $(Join-Changes @(
			'complete the task as Iteration required with these tasks'
			if ($work -and $workTitle -cne $fixTitle) { "give the copy of the $workName task its title" }
			if ($addWork) { "add the $workName task" }
			if ($addTest) { 'add the test run task' }
			if ($capabilityCode) { "assign the copy of the review task to the capability $capabilityCode" }
			if ($waiting.Count) { 'move the tasks that did not start' }
		))."
		return
	}
	if (-not $PSCmdlet.ShouldProcess("the task $TaskId", 'Complete the task as Iteration required')) { return 'CompleteReview did not change the task.' }

	# An iteration requests no changes on GitHub (see the help): the changes are only in ediProd.
	$before = [System.Collections.Generic.HashSet[string]]::new([string[]]@($tasks | ForEach-Object { [string]$_.P9_PK }), [StringComparer]::OrdinalIgnoreCase)
	$null = Complete-Task $Session $TaskId 'IterationRequired' $underReview $reasonCode @($selected | ForEach-Object { [string]$_.P9_PK })
	$done = 'completed the task as Iteration required'
	# What is left to do in ediProd when CompleteReview cannot read the iteration.
	$addWorkStep = "add the $workName task ""$fixTitle"" $($workOwner.Text) before the tasks of the iteration"
	$addTestStep = "add the task ""$($addedTest.Title)"" $($testOwner.Text) before the copy of the review task"
	$leftSteps = @(
		if ($work -and $workTitle -cne $fixTitle) { "give the copy of the $workName task the title ""$fixTitle""" }
		if ($addWork) { $addWorkStep }
		if ($addTest) { $addTestStep }
		if ($capabilityCode) { "assign the copy of the review task to the capability $capabilityCode" }
		if ($waiting.Count) { 'move the tasks that did not start into the sequence of the copy of the review task' }
	)
	$left = if ($leftSteps.Count) { "Then in ediProd, $(Join-Changes $leftSteps)." }
	$after = try { Get-PaveWorkflowTasks $Session $workflowId } catch { throw "CompleteReview $done, but $($_.Exception.Message) $left" }
	$new = @($after | Where-Object { -not $before.Contains([string]$_.P9_PK) })
	if (-not $new.Count) { throw "CompleteReview $done, but the workflow has no new task: ediProd can have created the iteration in a new workflow. Examine the job in ediProd. $left" }
	"ediProd created the iteration: $(($new | ForEach-Object { Format-PaveTask $_ }) -join '; ')."
	if ($new.Count -ne $selected.Count) { "Warning: ediProd copied $($new.Count) tasks, not $($selected.Count). Compare them with the plan." }

	# The steps after the iteration go on after a problem: the message tells what each problem left to do in ediProd.
	$steps = [System.Collections.Generic.List[string]]::new()
	$problems = @()
	$doneNow = { Join-Changes (@('completed the task as Iteration required') + @($steps)) }
	$gate = @($new | Where-Object { $_.P9_Type -eq $review.P9_Type -and $_.P9_Description -eq $review.P9_Description }) | Select-Object -Last 1
	if (-not $gate) { $problems += "the iteration has no copy of the review task: assign the review task of the iteration to its capability in ediProd, and move the tasks that did not start into its sequence." }

	# The copy of the task of the work: the first new task of its type and title.
	$fix = if ($work) { @($new | Where-Object { $_.P9_Type -eq $work.P9_Type -and $_.P9_Description -eq $work.P9_Description }) | Select-Object -First 1 }

	# The tasks that ediProd did not have, for the developer: the task of the work before the tasks of the iteration, and
	# then the test run task before the copy of the review task.
	$added = @()
	if ($addWork) {
		$first = $new[0]
		try {
			$added += [pscustomobject]@{ Name = $workName; Id = Add-IterationTask $Session $workflowId ([string]$first.P9_PK) $fixType $fixTitle $addedWork.Minutes $workOwner; Next = $first }
			$steps.Add("added the $workName task ""$fixTitle""")
		} catch {
			$problems += "$($_.Exception.Message) In ediProd, $addWorkStep."
		}
	}
	if ($addTest -and $gate) {
		try {
			$added += [pscustomobject]@{ Name = 'test run'; Id = Add-IterationTask $Session $workflowId ([string]$gate.P9_PK) $addedTest.Type $addedTest.Title $addedTest.Minutes $testOwner; Next = $gate }
			$steps.Add("added the task ""$($addedTest.Title)""")
		} catch {
			$problems += "$($_.Exception.Message) In ediProd, $addTestStep."
		}
	} elseif ($addTest) {
		$problems += "CompleteReview did not add the test run task without the copy of the review task: in ediProd, $addTestStep."
	}
	if ($added.Count) {
		# An added task moves the tasks after it: the messages and the moves below need the sequences of now.
		try {
			$after = Get-PaveWorkflowTasks $Session $workflowId
			$find = { param([string]$Id) $after | Where-Object { [string]$_.P9_PK -eq $Id } | Select-Object -First 1 }
			$lines = @(foreach ($item in $added) {
				$task = & $find $item.Id
				$next = & $find ([string]$item.Next.P9_PK)
				if (-not $task) {
					$problems += "the workflow does not have the new $($item.Name) task: examine the workflow in ediProd."
					continue
				}
				if (-not $next -or [int]$task.P9_Sequence -ge [int]$next.P9_Sequence) {
					$problems += "ediProd put the new $($item.Name) task at the sequence $($task.P9_Sequence), not before $(Format-PaveTask $item.Next -OmitStatus): move it in ediProd."
				}
				Format-PaveTask $task
			})
			if ($lines.Count) { "CompleteReview added to the iteration: $($lines -join '; ')." }
			$gateNow = if ($gate) { & $find ([string]$gate.P9_PK) }
			if ($gateNow) { $gate = $gateNow }
			$fixNow = if ($fix) { & $find ([string]$fix.P9_PK) }
			if ($fixNow) { $fix = $fixNow }
		} catch {
			$problems += "$($_.Exception.Message) Examine the sequences of the tasks of the iteration in ediProd."
		}
	}

	if ($work -and -not $fix) {
		$problems += "the iteration has no copy of the $workName task $(Format-PaveTask $work -OmitStatus): give the $workName task of the iteration the title ""$fixTitle"" in ediProd."
	} elseif ($work -and $workTitle -cne $fixTitle) {
		try {
			Set-PaveTaskDescription $Session ([string]$fix.P9_PK) $fixTitle
			"The copy $($fix.P9_Sequence) of the $workName task has the title ""$fixTitle""."
			$steps.Add("gave the copy of the $workName task the title ""$fixTitle""")
		} catch {
			$problems += "$($_.Exception.Message) Give the copy $($fix.P9_Sequence) of the $workName task the title in ediProd."
		}
	}

	# The copy of the review task, when ediProd gave it to the reviewer: to the capability of the copy, or else of the
	# review task.
	if ($gate -and $gate.P9_GS_NKAssignedStaffMember -and [string]$gate.P9_GS_NKAssignedStaffMember -ne $reviewer) {
		"The copy $($gate.P9_Sequence) of the review task has the assignee $($gate.P9_GS_NKAssignedStaffMember), not $($reviewer): CompleteReview did not change it."
	} elseif ($gate -and $gate.P9_GS_NKAssignedStaffMember) {
		try {
			$gateCapability = try { (Get-PaveTaskDetails $Session ([string]$gate.P9_PK)).capability } catch { $null }
			if (-not $gateCapability.capabilityId -and $capability.capabilityId) {
				# Without the capability, the copy would have no assignee and no capability.
				Set-PaveTaskCapability $Session ([string]$gate.P9_PK) ([string]$capability.capabilityId) $capabilityCode
				$gateCapability = $capability
			}
			if ($gateCapability.capabilityId) {
				$code = ConvertTo-PaveText $gateCapability.code
				# A capability does not remove the assignee: the copy loses the assignee and keeps its capability.
				Remove-PaveTaskStaff $Session ([string]$gate.P9_PK)
				"The copy $($gate.P9_Sequence) of the review task has no assignee: the first free reviewer with the capability $code takes it."
				$steps.Add("assigned the copy of the review task to the capability $code")
			} else {
				"The copy $($gate.P9_Sequence) of the review task has no capability: it stays with $reviewer."
			}
		} catch {
			$problems += "$($_.Exception.Message) Assign the copy $($gate.P9_Sequence) of the review task to its capability in ediProd."
		}
	}

	$moved = @()
	foreach ($item in @(if ($gate) { $waiting })) {
		$current = try { Get-PaveWorkflowTasks $Session $workflowId } catch {
			# The pipeline below sets $_ again.
			$message = $_.Exception.Message
			$rest = @(foreach ($waitingTask in $waiting) { "$($waitingTask.P9_Sequence) $(ConvertTo-PaveText $waitingTask.P9_Description)" }) | Where-Object { $_ -notin $moved }
			$problems += "$message Move $(@($rest) -join '; ') into the sequence $($gate.P9_Sequence) in ediProd."
			break
		}
		$task = $current | Where-Object { [string]$_.P9_PK -eq [string]$item.P9_PK } | Select-Object -First 1
		if (-not $task -or [int]$task.P9_Sequence -ne [int]$review.P9_Sequence -or $task.P9_Status -notin 'OPN', 'ASN') { continue }
		# The sequence of the copy of the review task as the workflow has it now: an added task moves the copy.
		$gateNow = $current | Where-Object { [string]$_.P9_PK -eq [string]$gate.P9_PK } | Select-Object -First 1
		if ($gateNow) { $gate = $gateNow }
		try {
			Move-PaveTaskToGroup $Session $current $task ([int]$gate.P9_Sequence)
			$name = "$($task.P9_Sequence) $(ConvertTo-PaveText $task.P9_Description)"
			$moved += $name
			$steps.Add("moved $name")
		} catch {
			$problems += "$($_.Exception.Message) Move the task in ediProd."
		}
	}
	if ($moved.Count) { "Moved into the sequence $($gate.P9_Sequence) of the new gate: $($moved -join '; ')." }
	if ($problems.Count) { throw "CompleteReview $(& $doneNow), but $($problems -join ' ')" }
	"CompleteReview completed the task as Iteration required."
}

# ---- Main ----

if (-not $Task) { throw 'Give an ediProd review task: its key (a GUID) or its ediProd link. Run "CompleteReview -Help" for help.' }
if ($Pass -eq $Iterate) { throw 'Give -Pass or -Iterate.' }
if ($NoAspect -and -not $Pass) { throw '-NoAspect goes only with -Pass.' }
if ($PSBoundParameters.ContainsKey('FixTitle') -and -not $Iterate) { throw '-FixTitle goes only with -Iterate.' }
$fixLength = "$FixTitle".Trim().Length
if ($Iterate -and ($fixLength -lt 20 -or $fixLength -gt 50)) { throw "-FixTitle must have 20 to 50 characters, as edi accepts. '$("$FixTitle".Trim())' has $fixLength." }
if ($Iterate -and $PSBoundParameters.ContainsKey('PullRequest')) { throw '-PullRequest goes only with -Pass: an iteration requests no changes on GitHub, as another reviewer can take the copy of the review task. Publish the comments of the review as a review of comments, and run CompleteReview -Iterate without -PullRequest.' }
$seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
$pullRequests = @(foreach ($item in @($PullRequest | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })) {
	$parsed = ConvertTo-GitHubPullRequest $item
	if (-not $parsed) { throw "'$item' is not the link of a pull request on GitHub." }
	if ($seen.Add($parsed.Url)) { $parsed }
})
if ($Comment -and -not ($Pass -and $pullRequests.Count)) { throw '-Comment goes only with -Pass -PullRequest.' }
$gitHubState = 'APPROVED'
$gitHubComment = if ($Comment.Trim()) { $Comment.Trim() }
$value = $Task.Trim()
if ($value -match "^(?:https?://\S*?/ProcessTaskForJob/)?($paveGuidPattern)(?:[/?#]\S*)?$") {
	$taskId = $Matches[1].ToLowerInvariant()
} else {
	throw "'$Task' is not the key or the ediProd link of a task. Run ""CompleteReview -Help"" for help."
}

# The changes do not run again after an ended session: the message tells what CompleteReview did.
$session = Open-PaveTaskSession -Command 'CompleteReview' -NoLogin:$NoLogin
try {
	Invoke-CompleteReview $session $taskId
} finally {
	Close-GlowSession $session
}
exit 0
