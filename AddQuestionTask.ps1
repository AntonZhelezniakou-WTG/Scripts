<#
.SYNOPSIS
Adds a Question task (QUE) for the developer before an ediProd review task.

.DESCRIPTION
AddQuestionTask is for a review that needs only answers from the developer, not changes. The reviewer asks the
questions in the pull request on GitHub. Then AddQuestionTask creates a task in the workflow of the review task:
  - Type QUE, description "Question", an estimate of 15 minutes (low, standard, and high).
  - Assigned to the developer: the assignee of the last closed coding task (CDF or COD) before the review task, or
    without one of the last cancelled one (CAN), or -Developer.
  - The sequence of the review task minus 1. When other tasks have that sequence, the new task joins their group.
  - The notes of the task have the links of the questions.
The review task waits for the Question task, which comes before it.

AddQuestionTask does not create a second Question task when the workflow has an open one in that sequence.

The output tells the plan and the result, one line each. Errors go to stderr. Give -WhatIf to see the plan: AddQuestionTask
then changes nothing.

Exit codes:
  0    AddQuestionTask created the task, or showed the plan with -WhatIf.
  1    The argument is not valid, or a step failed. The message tells what changed.
  130  Ctrl+C stopped AddQuestionTask.

AddQuestionTask uses the token of the edi CLI. When ediProd does not accept the token, it starts EdiLogin once, unless
you give -NoLogin.

.PARAMETER Task
The ediProd review task: its key (a GUID), or its ediProd link, which contains /ProcessTaskForJob/<key>.

.PARAMETER Link
The links of the questions on GitHub, such as https://github.com/WiseTechGlobal/CargoWise/pull/123#discussion_r456.
Give one or more, separated with commas.

.PARAMETER Developer
The staff code of the developer. Default: the assignee of the last closed coding task before the review task, or else of the last cancelled one.

.PARAMETER NoLogin
Does not start EdiLogin when ediProd does not accept the sign-in of the edi CLI.

.PARAMETER WhatIf
Reads the task and shows the plan. AddQuestionTask then does not change ediProd.

.PARAMETER Help
Shows this help.

.EXAMPLE
AddQuestionTask 1d32e004-5b7d-4350-902c-0341862d27c3 -Link https://github.com/WiseTechGlobal/CargoWise.Database/pull/2177#discussion_r1 -WhatIf
Shows the plan of the Question task.
#>

#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false, SupportsShouldProcess)]
param(
	[Parameter(Position = 0)]
	[string]$Task,
	[string[]]$Link,
	[string]$Developer,
	[switch]$NoLogin,
	[Alias('h')]
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
# Typed in pwsh, AddQuestionTask runs in the session of the user, whose profile can change this; it expects the default.
Set-StrictMode -Off
. (Join-Path $PSScriptRoot 'Common\common.ps1')

trap {
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 130 }
	Write-ErrorLine ("AddQuestionTask: $($_.Exception.Message)")
	exit 1
}

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	return
}

$questionType = 'QUE'
$questionDescription = 'Question'
$questionMinutes = 15

# The notes of the task: the review task and the links of the questions.
function New-QuestionNotes {
	param([object]$Review, [string[]]$Links)
	$encode = { param($Text) [Net.WebUtility]::HtmlEncode($Text) }
	$items = ($Links | ForEach-Object { "<li><a href=""$(& $encode $_)"">$(& $encode $_)</a></li>" }) -join ''
	"<p>Questions of the review $(& $encode (Format-PaveTask $Review -OmitStatus)). Answer them in the pull request:</p><ul>$items</ul>"
}

function Invoke-AddQuestionTask {
	param([object]$Session, [string]$TaskId, [string[]]$Links)
	$review = Get-PaveReviewTask $Session $TaskId
	if (-not $review) { throw "ediProd has no task $TaskId." }
	$tasks = Get-PaveWorkflowTasks $Session $review.P9_FH_ProcessHeader
	$coding = Find-PaveCodingTask $tasks $review
	$developerCode = if ($Developer) { $Developer.Trim().ToUpperInvariant() } elseif ($coding) { [string]$coding.P9_GS_NKAssignedStaffMember } else {
		throw 'The workflow has no closed or cancelled coding task (CDF or COD) with an assignee before the review task: give -Developer.'
	}
	$sequence = [int]$review.P9_Sequence - 1
	if ($sequence -lt 1) { throw "The review task has the sequence $($review.P9_Sequence): no sequence comes before it." }
	$open = @($tasks | Where-Object { $_.P9_Type -eq $questionType -and [int]$_.P9_Sequence -eq $sequence -and $_.P9_Status -in 'OPN', 'ASN', 'WRK', 'SUS' })
	if ($open.Count) { throw "The workflow already has the open Question task $(Format-PaveTask $open[0]). Add the questions to it in ediProd." }
	$group = @($tasks | Where-Object { [int]$_.P9_Sequence -eq $sequence }) | Select-Object -First 1
	"Review task: $(Format-PaveTask $review)."
	"Question task: $questionType $questionDescription, $questionMinutes minutes, for $developerCode$(if (-not $Developer) { ", the assignee of the last coding task $(Format-PaveTask $coding)" }), in the sequence $sequence$(if ($group) { ", with $(Format-PaveTask $group)" })."
	"Questions: $($Links -join ' ')"
	if ($WhatIfPreference) {
		'AddQuestionTask would create this task.'
		return
	}
	if (-not $PSCmdlet.ShouldProcess("the workflow of the task $TaskId", 'Create the Question task')) { return 'AddQuestionTask did not change the workflow.' }

	$request = [ordered]@{
		WorkflowId = [string]$review.P9_FH_ProcessHeader
		Description = $questionDescription
		Type = $questionType
		LowEstimate = $questionMinutes
		# Factor 1: the low, standard, and high estimates are the same.
		EstimateFactor = 1
		StaffId = Find-PaveStaffId $Session $developerCode
		Notes = New-QuestionNotes $review $Links
		TargetTaskGroupId = $(if ($group) { [string]$group.P9_PK })
	}
	$created = Invoke-PaveChange $Session '/cw1api/pave/tasks' $request 'create the Question task'
	$newId = [string]$created.newTaskId
	if (-not $newId) { throw 'ediProd did not return the key of the new task.' }
	$link = "$paveLinkBase/ProcessTaskForJob/$($newId)?lang=en-gb"
	$done = "created the Question task $link"
	if (-not $group) {
		# Without a group, ediProd puts a new task at the end of the workflow.
		$current = Invoke-Step $done { Get-PaveWorkflowTasks $Session $review.P9_FH_ProcessHeader }
		$new = $current | Where-Object { [string]$_.P9_PK -eq $newId } | Select-Object -First 1
		if (-not $new) { throw "AddQuestionTask $done, but it is not in the workflow of the review task." }
		Invoke-Step $done { Move-PaveTaskToGroup $Session $current $new $sequence }
	}
	$final = Invoke-Step $done { Get-PaveReviewTask $Session $newId }
	if ([int]$final.P9_Sequence -ne $sequence -or $final.P9_GS_NKAssignedStaffMember -ne $developerCode) {
		throw "AddQuestionTask $done, but it has the sequence $($final.P9_Sequence) and the assignee $($final.P9_GS_NKAssignedStaffMember)."
	}
	"AddQuestionTask created the task $(Format-PaveTask $final): $link"
}

function Invoke-Step {
	param([string]$Done, [scriptblock]$Step)
	try { & $Step } catch { throw "AddQuestionTask $Done, but $($_.Exception.Message)" }
}

# ---- Main ----

if (-not $Task) { throw 'Give an ediProd review task: its key (a GUID) or its ediProd link. Run "AddQuestionTask -Help" for help.' }
$value = $Task.Trim()
if ($value -match "^(?:https?://\S*?/ProcessTaskForJob/)?($paveGuidPattern)(?:[/?#]\S*)?$") {
	$taskId = $Matches[1].ToLowerInvariant()
} else {
	throw "'$Task' is not the key or the ediProd link of a task. Run ""AddQuestionTask -Help"" for help."
}
$links = @($Link | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -Unique)
if (-not $links.Count) { throw 'Give the links of the questions on GitHub with -Link.' }
foreach ($item in $links) {
	if ($item -notmatch '^https://github\.com/[A-Za-z0-9-]+/[A-Za-z0-9._-]+/pull/\d+\S*$') { throw "'$item' is not the link of a question in a pull request on GitHub." }
}

$session = Open-PaveTaskSession -Command 'AddQuestionTask' -NoLogin:$NoLogin
try {
	Invoke-AddQuestionTask $session $taskId $links
} finally {
	Close-GlowSession $session
}
exit 0
