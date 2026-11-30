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
Then the copy of the coding task gets the title of -FixTitle: the copy keeps the title of the work under review, such
as Manually Patch STD. ediProd gives the copy of the review task to you: CompleteReview removes you from it, and the copy
keeps its capability with the status OPN, so that the first free reviewer with the capability reviews the fixes. A copy
without a capability first gets the capability of the review task. A review task without a capability keeps the copy
with you. Then the tasks of the sequence of the review task that did not start (OPN or ASN)
go into the sequence of the new gate.

ediProd does not ask for your capabilities to complete a review task or to create an iteration.

The developer, whose work is under review, is the assignee of the last closed coding task (CDF or COD) before the
review task, or without one of the last cancelled one (CAN). When the developers changed, this is the last one. -Developer gives another developer.

With -PullRequest, CompleteReview also gives each pull request a GitHub review at its head commit: with -Pass an
approval, with -Iterate a request of changes. It does this first, before the changes in Crikey and ediProd, with the
GitHub CLI (gh) and its account. When your last review of a pull request has this result at the head commit,
CompleteReview does not review it again: after a problem, you can run CompleteReview again. CompleteReview stops before
a change when a pull request is closed, when you are its author, or when you have a pending review of it.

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
With -Iterate: the title of the copy of the coding task, from 20 to 50 characters, as edi accepts. Default: Address
review comments.

.PARAMETER Developer
The staff code of the developer whose work is under review. Default: the assignee of the last closed coding task, or else of the last cancelled one.

.PARAMETER Minutes
The actual duration of the review task, in minutes. Default: 14.

.PARAMETER NoAspect
With -Pass: the task has no aspect review, such as a code review. CompleteReview does not change Crikey.

.PARAMETER PullRequest
The links of the pull requests that get a GitHub review, such as https://github.com/WiseTechGlobal/CargoWise/pull/123.
Give one or more, separated with commas: with -Pass, the pull requests under review; with -Iterate, the pull requests
that need changes.

.PARAMETER Comment
With -PullRequest: the text of the GitHub reviews. Default: no text for an approval, and "Please address the review
comments." for a request of changes, which must have a text.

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
	if ($problems.Count) { throw "CompleteReview cannot $(if ($gitHubState -eq 'APPROVED') { 'approve' } else { 'request changes on' }) $($problems -join '; '). Remove it from -PullRequest." }
	foreach ($plan in $plans) { $plan | Add-Member -NotePropertyName Login -NotePropertyValue $login -PassThru }
}

function Format-GitHubPlan {
	param([object]$Plan)
	$head = $Plan.Head.Substring(0, [Math]::Min(7, $Plan.Head.Length))
	if ($Plan.Skip) {
		"GitHub, as $($Plan.Login): $($Plan.Url) already has your $(if ($gitHubState -eq 'APPROVED') { 'approval' } else { 'request of changes' }) at the head $($head): no change."
	} else {
		"GitHub, as $($Plan.Login): $(if ($gitHubState -eq 'APPROVED') { 'approve' } else { 'request changes on' }) $($Plan.Url) at the head $head$(if ($gitHubComment) { ', with the text "' + $gitHubComment + '"' })."
	}
}

# Submits the GitHub reviews of the plans. Returns the changes, for the messages.
function Submit-GitHubReviews {
	param([object[]]$Plans)
	$reviewed = @()
	foreach ($plan in @($Plans | Where-Object { -not $_.Skip })) {
		Invoke-Change $reviewed { Submit-GitHubReview $plan $gitHubState $gitHubComment }
		$reviewed += "$(if ($gitHubState -eq 'APPROVED') { 'approved' } else { 'requested changes on' }) $($plan.Url) on GitHub"
	}
	$reviewed
}

# The aspect reviews of the task, from GetAspectTaskPR: their IDs and aspects.
function Get-TaskAspectReviews {
	param([string]$TaskId)
	$script = Join-Path $PSScriptRoot 'GetAspectTaskPR.ps1'
	$output = @(& (Join-Path $PSHOME 'pwsh.exe') -NoProfile -File $script $TaskId -AllAspects -Format Json -NoLogin)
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
	$answer = [ordered]@{ Response = $Response; ResourceCodeUnderReview = $DeveloperCode; ReasonCode = $(if ($ReasonCode) { $ReasonCode }); SelectedTaskPKs = @($Selected) }
	$null = Invoke-PaveChange $Session "/cw1api/pave/tasks/$TaskId/complete" ([ordered]@{ ActualDurationInMinutes = $Minutes; ContainmentBarrierAnswer = $answer }) "complete the task as $Response"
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
	$coding = Find-PaveCodingTask $tasks $review
	$resources = @($details.resourcesUnderReview | Where-Object { $_.code })
	$developerCode = if ($Developer) { $Developer.Trim().ToUpperInvariant() } elseif ($coding) { [string]$coding.P9_GS_NKAssignedStaffMember } else {
		throw 'The workflow has no closed or cancelled coding task (CDF or COD) with an assignee before the review task: give -Developer.'
	}
	$resource = $resources | Where-Object { $_.code -eq $developerCode } | Select-Object -First 1
	if (-not $resource) { throw "ediProd does not accept $developerCode as the developer of this review. It accepts: $(($resources | ForEach-Object { $_.code }) -join ', ')." }
	$source = if ($Developer) { 'given with -Developer' } else { "the assignee of the last coding task $(Format-PaveTask $coding)" }
	$suggested = if ($resources.Count -and $resources[0].code -ne $developerCode) { " ediProd suggests $($resources[0].code) ($(ConvertTo-PaveText $resources[0].name))." }
	"Task: $(Format-PaveTask $review)."
	"Developer: $developerCode ($(ConvertTo-PaveText $resource.name)), $source.$suggested"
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
			$null = Invoke-Change ($reviewed + (& $accepted)) { Complete-Task $Session $TaskId 'Passed' $developerCode $null @() }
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
	if (-not $coding) { throw 'The workflow has no closed or cancelled coding task (CDF or COD) with an assignee before the review task: the iteration has no start.' }
	if (-not @($details.tasks | Where-Object { [string]$_.pk -eq [string]$coding.P9_PK }).Count) { throw "ediProd does not offer the coding task $(Format-PaveTask $coding) as the start of the iteration." }
	$tests = @($tasks | Where-Object { $_.P9_Type -in $testTaskTypes -and $_.P9_Status -eq 'CLS' -and [int]$_.P9_Sequence -gt [int]$coding.P9_Sequence -and [int]$_.P9_Sequence -lt [int]$review.P9_Sequence })
	$selected = @($coding) + $tests + @($review)
	$waiting = @($tasks | Where-Object { [int]$_.P9_Sequence -eq [int]$review.P9_Sequence -and $_.P9_Status -in 'OPN', 'ASN' -and [string]$_.P9_PK -ne $TaskId })
	"Reason: $reasonCode ($(ConvertTo-PaveText $reasonName))."
	"Tasks of the iteration, in the workflow of the task: $(($selected | ForEach-Object { Format-PaveTask $_ }) -join '; ')."
	"Tasks that did not start, into the sequence of the new gate: $(if ($waiting.Count) { ($waiting | ForEach-Object { Format-PaveTask $_ }) -join '; ' } else { 'none' })."
	$fixTitle = $FixTitle.Trim()
	$codingTitle = ConvertTo-PaveText $coding.P9_Description
	$reviewer = [string]$review.P9_GS_NKAssignedStaffMember
	# ediProd gives the copy of the review task to its assignee: the copy goes to the capability instead.
	$capability = (Get-PaveTaskDetails $Session $TaskId).capability
	$capabilityCode = if ($capability.capabilityId) { ConvertTo-PaveText $capability.code }
	$fixPlan = if ($codingTitle -ceq $fixTitle) { "keeps its title `"$fixTitle`"" } else { "the title `"$fixTitle`" instead of `"$codingTitle`"" }
	$gatePlan = if ($capabilityCode) {
		"the capability $(if ($capability.displayName) { ConvertTo-PaveText $capability.displayName } else { $capabilityCode }) without an assignee, instead of $($reviewer): the first free reviewer with the capability takes it"
	} else {
		"the review task has no capability: the copy stays with $reviewer"
	}
	"Copy of the coding task: $fixPlan."
	"Copy of the review task: $gatePlan."
	$gitHubPlans = @(Get-GitHubPlans)
	foreach ($plan in $gitHubPlans) { Format-GitHubPlan $plan }
	if ($WhatIfPreference) {
		"CompleteReview would $(Join-Changes @(
			if (@($gitHubPlans | Where-Object { -not $_.Skip }).Count) { 'request changes on the pull requests on GitHub' }
			'complete the task as Iteration required with these tasks'
			if ($codingTitle -cne $fixTitle) { 'give the copy of the coding task its title' }
			if ($capabilityCode) { "assign the copy of the review task to the capability $capabilityCode" }
			if ($waiting.Count) { 'move the tasks that did not start' }
		))."
		return
	}
	if (-not $PSCmdlet.ShouldProcess("the task $TaskId", 'Complete the task as Iteration required')) { return 'CompleteReview did not change the task.' }

	# GitHub first: after a problem in ediProd, CompleteReview can run again.
	$reviewed = @(Submit-GitHubReviews $gitHubPlans)
	foreach ($item in $reviewed) { "CompleteReview $item." }
	$before = [System.Collections.Generic.HashSet[string]]::new([string[]]@($tasks | ForEach-Object { [string]$_.P9_PK }), [StringComparer]::OrdinalIgnoreCase)
	$null = Invoke-Change $reviewed { Complete-Task $Session $TaskId 'IterationRequired' $developerCode $reasonCode @($selected | ForEach-Object { [string]$_.P9_PK }) }
	$done = Join-Changes ($reviewed + 'completed the task as Iteration required')
	# What is left to do in ediProd when CompleteReview cannot read the iteration.
	$leftSteps = @(
		if ($codingTitle -cne $fixTitle) { 'give the copy of the coding task the title "' + $fixTitle + '"' }
		if ($capabilityCode) { "assign the copy of the review task to the capability $capabilityCode" }
		if ($waiting.Count) { 'move the tasks that did not start into the sequence of the copy of the review task' }
	)
	$left = if ($leftSteps.Count) { "Then in ediProd, $(Join-Changes $leftSteps)." }
	$after = try { Get-PaveWorkflowTasks $Session $review.P9_FH_ProcessHeader } catch { throw "CompleteReview $done, but $($_.Exception.Message) $left" }
	$new = @($after | Where-Object { -not $before.Contains([string]$_.P9_PK) })
	if (-not $new.Count) { throw "CompleteReview $done, but the workflow has no new task: ediProd can have created the iteration in a new workflow. Examine the job in ediProd. $left" }
	"ediProd created the iteration: $(($new | ForEach-Object { Format-PaveTask $_ }) -join '; ')."
	if ($new.Count -ne $selected.Count) { "Warning: ediProd copied $($new.Count) tasks, not $($selected.Count). Compare them with the plan." }

	# The steps after the iteration go on after a problem: the message tells what each problem left to do in ediProd.
	$steps = [System.Collections.Generic.List[string]]::new()
	$problems = @()
	$doneNow = { Join-Changes (@($reviewed) + 'completed the task as Iteration required' + @($steps)) }
	$gate = @($new | Where-Object { $_.P9_Type -eq $review.P9_Type -and $_.P9_Description -eq $review.P9_Description }) | Select-Object -Last 1
	if (-not $gate) { $problems += "the iteration has no copy of the review task: assign the review task of the iteration to its capability in ediProd, and move the tasks that did not start into its sequence." }

	# The copy of the coding task: the first new task of its type and title.
	$fix = @($new | Where-Object { $_.P9_Type -eq $coding.P9_Type -and $_.P9_Description -eq $coding.P9_Description }) | Select-Object -First 1
	if (-not $fix) {
		$problems += "the iteration has no copy of the coding task $(Format-PaveTask $coding -OmitStatus): give the coding task of the iteration the title ""$fixTitle"" in ediProd."
	} elseif ($codingTitle -cne $fixTitle) {
		try {
			Set-PaveTaskDescription $Session ([string]$fix.P9_PK) $fixTitle
			"The copy $($fix.P9_Sequence) of the coding task has the title ""$fixTitle""."
			$steps.Add("gave the copy of the coding task the title ""$fixTitle""")
		} catch {
			$problems += "$($_.Exception.Message) Give the copy $($fix.P9_Sequence) of the coding task the title in ediProd."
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
		$current = try { Get-PaveWorkflowTasks $Session $review.P9_FH_ProcessHeader } catch {
			# The pipeline below sets $_ again.
			$message = $_.Exception.Message
			$rest = @(foreach ($waitingTask in $waiting) { "$($waitingTask.P9_Sequence) $(ConvertTo-PaveText $waitingTask.P9_Description)" }) | Where-Object { $_ -notin $moved }
			$problems += "$message Move $(@($rest) -join '; ') into the sequence $($gate.P9_Sequence) in ediProd."
			break
		}
		$task = $current | Where-Object { [string]$_.P9_PK -eq [string]$item.P9_PK } | Select-Object -First 1
		if (-not $task -or [int]$task.P9_Sequence -ne [int]$review.P9_Sequence -or $task.P9_Status -notin 'OPN', 'ASN') { continue }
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
$seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
$pullRequests = @(foreach ($item in @($PullRequest | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })) {
	$parsed = ConvertTo-GitHubPullRequest $item
	if (-not $parsed) { throw "'$item' is not the link of a pull request on GitHub." }
	if ($seen.Add($parsed.Url)) { $parsed }
})
if ($Comment -and -not $pullRequests.Count) { throw '-Comment goes only with -PullRequest.' }
$gitHubState = if ($Pass) { 'APPROVED' } else { 'CHANGES_REQUESTED' }
# GitHub requires a text for a request of changes.
$gitHubComment = if ($Comment.Trim()) { $Comment.Trim() } elseif ($Iterate) { 'Please address the review comments.' }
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
