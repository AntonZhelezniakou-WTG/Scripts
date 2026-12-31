# The steps of DefectCause outside the session of Codex. Codex calls them:
#   tasks    Shows the tasks of a work item that the form of the defect cause of ediProd can take. The form takes two
#            closed tasks of the work item that introduced the defect: a check-in task (Defect Introduced in Checkin), and
#            a review task, a containment barrier (First CB that Missed Defect). The step shows the check-ins of the work
#            item on master from Crikey, each with its ediProd task, its pull requests, and its commits, and then the
#            closed check-in and review tasks of each workflow with their keys. The work item WI00001001 of ediProd has
#            the causes that are not a change of a work item, such as a third party: the step shows its tasks.
#   publish  Records the cause that Result.json of the folder of the run gives, as edi workitem defect update does, adds
#            a note with the result to the task Identify Defect Cause, and completes the task with the actual duration of
#            $completionMinutes minutes. A task without an assignee is assigned to you first. A problem of the result stops
#            the step before a change. A run again makes no write twice: the step reads what ediProd has.
#
# Result.json: task (the key of the task of the run), workItem (the work item that introduced the defect), checkinTask and
# reviewTask (the keys of its closed check-in task and review task; for a cause of WI00001001, the same task of its
# list), commit and pullRequest (optional: the commit of master that introduced the defect and its pull request), and
# summary (English, for the notes of the task).
#
#   DefectCauseJob tasks -WorkItem <number> [-NoLogin]
#   DefectCauseJob publish -Folder <folder of the run> [-WhatIf] [-NoLogin]
#
# Exit codes: 0 done, 1 a problem (standard error).
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0)]
	[string]$Step,
	[string]$WorkItem,
	[string]$Folder,
	[switch]$WhatIf,
	[switch]$NoLogin
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
$PSNativeCommandUseErrorActionPreference = $false
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
. (Join-Path $PSScriptRoot 'common.ps1')

trap {
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 130 }
	[Console]::Error.WriteLine("DefectCauseJob: $($_.Exception.Message)")
	exit 1
}

$stateName = 'defect.json'
$resultName = 'Result.json'
# The actual duration of the task Identify Defect Cause.
$completionMinutes = 14
# The work item of ediProd whose closed tasks are the causes that are not a change of a work item: such a task goes into
# both fields of the form.
$reasonsWorkItem = 'WI00001001'
# The types of the check-in tasks: CH0 and CHK on master, and the tasks of DAT for the release rings.
$checkinTypePattern = '^CH[0-9A-Z]$'
# The change types of the work items for which edi records a defect cause.
$defectChangeTypes = 'FIX', 'ISS', 'AMN'
$summaryLimit = 1500

if ($Step -notin 'tasks', 'publish') { throw 'Give a step: tasks or publish.' }

function Write-Line { param([string]$Text) [Console]::Out.WriteLine($Text) }

# The link of a task in ediProd.
function Get-TaskLink {
	param([string]$TaskId)
	"$paveLinkBase/ProcessTaskForJob/$($TaskId)?lang=en-gb"
}

# The type and the title of a task, without its assignee: the text goes into the notes of a task.
function Format-CauseTask {
	param([object]$Record)
	"$($Record.P9_Type) $(ConvertTo-PaveText $Record.P9_Description)"
}

# What the form can take a closed task as: 'check-in', 'review' (a containment barrier), or $null. A review task has a
# type of the review tasks, or a title with "review". A build of an aspect review, such as "Aspect Review Only Build", is
# not a review.
function Get-CauseTaskKind {
	param([object]$Record)
	if ($Record.P9_Status -ne 'CLS') { return $null }
	$type = [string]$Record.P9_Type
	if ($type -match $checkinTypePattern) { return 'check-in' }
	if ($type -match $workReviewTaskPattern) { return 'review' }
	$title = [string](ConvertTo-PaveText $Record.P9_Description)
	if ($title -match '(?i)\breview\b' -and $title -notmatch '(?i)\bbuild\b') { return 'review' }
	$null
}

# ---- tasks ----

function Invoke-Tasks {
	$number = "$WorkItem".Trim().ToUpperInvariant()
	if ($number -notmatch '^WI\d{5,}\z') { throw 'Give -WorkItem: the number of the work item that introduced the defect, such as WI01234567.' }
	$session = Open-PaveTaskSession -Command 'DefectCauseJob' -NoLogin:$NoLogin
	try {
		$item = Get-PaveWorkItem $session $number
		if (-not $item) { throw "ediProd has no work item $number." }
		$records = @(Get-PaveJobTasks $session $item.Key)
		Write-Line "$($item.Number) $($item.Title)"
		Write-Line $item.Link
		Write-Line ''
		if ($number -eq $reasonsWorkItem) {
			Write-Line 'The causes that are not a change of a work item. Give the key of one task as checkinTask and as reviewTask:'
			foreach ($record in @($records | Where-Object { $_.P9_Status -eq 'CLS' })) { Write-Line "  $(([string]$record.P9_PK).ToLowerInvariant())  $(ConvertTo-PaveText $record.P9_Description)" }
			return
		}

		# ---- The check-ins on master ----
		$client = $null
		try {
			$client = New-CrikeyClient
			$crikey = Resolve-CrikeyUrl $crikeyDefaultUrl
			$checkIns = @(Get-CrikeyCheckIns $client $crikey $number)
			if ($checkIns.Count) {
				Write-Line 'Check-ins on master (Crikey), the earliest first:'
				foreach ($checkIn in $checkIns) {
					$repositories = @(try { Get-CrikeyCheckInRepositories $client $crikey $checkIn.HeaderId } catch { @() })
					$changes = if ($repositories.Count) {
						@($repositories | ForEach-Object { "$($_.Url)/pull/$($_.PullRequest) commit $($_.Commit)" })
					} else {
						@($checkIn.PullRequests | ForEach-Object { "https://github.com/$($_.Repository)/pull/$($_.Number)" })
					}
					$date = if ("$($checkIn.Finished)" -match '^\d{4}-\d\d-\d\d') { $Matches[0] } else { 'no date    ' }
					Write-Line "  $date  task $($checkIn.ProcessTask)  $($checkIn.Title)"
					foreach ($change in $changes) { Write-Line "              $change" }
				}
			} else {
				Write-Line 'Crikey has no check-in of this work item on master: take the check-in task from the tasks below.'
			}
		} catch {
			Write-Line "Crikey gave no check-ins ($($_.Exception.Message)): take the check-in task from the tasks below."
		} finally {
			if ($client) { $client.Dispose() }
		}
		Write-Line ''

		# ---- The closed check-in and review tasks of each workflow ----
		$any = $false
		foreach ($group in @($records | Group-Object { ([string]$_.P9_FH_ProcessHeader).ToLowerInvariant() })) {
			$candidates = @($group.Group | ForEach-Object { $kind = Get-CauseTaskKind $_; if ($kind) { [pscustomobject]@{ Kind = $kind; Record = $_ } } })
			if (-not $candidates.Count) { continue }
			$any = $true
			$title = try { ConvertTo-PaveText (Invoke-Glow $session 'GET' "/pave/workflows/$($group.Name)" -What 'the workflow').title } catch [System.UnauthorizedAccessException] { throw } catch { $null }
			Write-Line "Workflow ""$title"" ($($group.Name)), its closed check-in and review tasks:"
			foreach ($candidate in $candidates) {
				$record = $candidate.Record
				Write-Line ("  {0,-8} {1,5} {2,-4} {3}  {4}" -f $candidate.Kind, $record.P9_Sequence, $record.P9_Type, ([string]$record.P9_PK).ToLowerInvariant(), (ConvertTo-PaveText $record.P9_Description))
			}
		}
		if (-not $any) { Write-Line "The work item has no closed check-in or review task: the cause is the task ""Defect caused by WI with no closed causable tasks"" of $reasonsWorkItem (tasks -WorkItem $reasonsWorkItem)." }
	} finally {
		Close-GlowSession $session
	}
}

# ---- publish ----

# The problems of the form of the result, before a read of ediProd.
function Get-ResultProblems {
	param([object]$Result, [string]$TaskKey, [string]$Job)
	$problems = [System.Collections.Generic.List[string]]::new()
	if ((ConvertTo-WorkGuid $Result.task) -ne $TaskKey) { $problems.Add("task must be the key of the task of this run, $TaskKey.") }
	$number = "$($Result.workItem)".Trim().ToUpperInvariant()
	if ($number -notmatch '^WI\d{5,}\z') { $problems.Add('workItem must be the number of the work item that introduced the defect, such as WI01234567.') }
	elseif ($number -eq $Job) { $problems.Add("workItem is $Job, the work item of the fix: give the work item that introduced the defect.") }
	foreach ($name in 'checkinTask', 'reviewTask') {
		if (-not (ConvertTo-WorkGuid $Result.$name)) { $problems.Add("$name must be the key of a task (a GUID): the step tasks shows the keys.") }
	}
	$summary = "$($Result.summary)".Trim()
	if (-not $summary) { $problems.Add('summary is empty: tell in English what the defect is, which change introduced it, and why this review missed it.') }
	elseif ($summary.Length -gt $summaryLimit) { $problems.Add("summary has $($summary.Length) characters: $summaryLimit at most.") }
	elseif ($summary -match '\p{IsCyrillic}') { $problems.Add('summary must be in English: it goes into the notes of the task.') }
	if ($Result.commit -and "$($Result.commit)" -notmatch '^[0-9A-Fa-f]{7,40}\z') { $problems.Add('commit must be the hash of a commit, or null.') }
	if ($Result.pullRequest -and -not (ConvertTo-GitHubPullRequest ([string]$Result.pullRequest))) { $problems.Add('pullRequest must be the link of a pull request on GitHub, or null.') }
	, $problems
}

# The note with the result for the task: the cause with its links, the commit, and the summary.
function New-CauseNotes {
	param([object]$Source, [object]$Checkin, [object]$Review, [object]$Result)
	$encode = { param($text) [Net.WebUtility]::HtmlEncode([string]$text) }
	$link = { param($url, $text) "<a href=""$(& $encode $url)"">$(& $encode $text)</a>" }
	$pullRequest = if ($Result.pullRequest) { ConvertTo-GitHubPullRequest ([string]$Result.pullRequest) }
	$commit = "$($Result.commit)".Trim().ToLowerInvariant()
	$origin = @(
		if ($commit) {
			$short = $commit.Substring(0, [Math]::Min(10, $commit.Length))
			if ($pullRequest) { "commit $(& $link "https://github.com/$($pullRequest.Owner)/$($pullRequest.Repository)/commit/$commit" $short)" } else { "commit $short" }
		}
		if ($pullRequest) { "pull request $(& $link $pullRequest.Url $pullRequest.Url)" }
	)
	$cause = "Defect introduced in $(& $link $Source.Link "$($Source.Number) $($Source.Title)"), check-in task $(& $link (Get-TaskLink ([string]$Checkin.P9_PK).ToLowerInvariant()) (Format-CauseTask $Checkin))."
	$barrier = if ([string]$Review.P9_PK -ieq [string]$Checkin.P9_PK) { '' } else { " First containment barrier that missed the defect: $(& $link (Get-TaskLink ([string]$Review.P9_PK).ToLowerInvariant()) (Format-CauseTask $Review))." }
	@(
		'<p><strong>Defect cause</strong></p>'
		"<p>$cause$barrier</p>"
		if ($origin.Count) { "<p>Introduced by $($origin -join ', ').</p>" }
		"<p>$(& $encode "$($Result.summary)".Trim())</p>"
	) -join ''
}

function Invoke-Publish {
	if (-not $Folder) { throw 'Give -Folder: the folder of the run of DefectCause, with defect.json.' }
	$runFolder = [IO.Path]::GetFullPath($Folder)
	$statePath = Join-Path $runFolder $stateName
	if (-not (Test-Path -LiteralPath $statePath -PathType Leaf)) { throw "$runFolder is not the folder of a run of DefectCause: it has no $stateName." }
	$state = [IO.File]::ReadAllText($statePath) | ConvertFrom-Json -AsHashtable -DateKind String
	$job = [string]$state.job
	$taskKey = ConvertTo-WorkGuid $state.task.key
	if ($job -notmatch '^WI\d{5,}\z' -or -not $taskKey) { throw "$stateName has no work item or no task: run DefectCause again." }
	$resultPath = Join-Path $runFolder $resultName
	if (-not (Test-Path -LiteralPath $resultPath -PathType Leaf)) { throw "$resultPath does not exist: write the result first." }
	$result = try { [IO.File]::ReadAllText($resultPath) | ConvertFrom-Json -DateKind String } catch { $null }
	if ($result -isnot [pscustomobject]) { throw "$resultPath is not a JSON object." }
	$problems = Get-ResultProblems $result $taskKey $job
	if ($problems.Count) {
		foreach ($problem in $problems) { [Console]::Error.WriteLine("  - $problem") }
		throw "$resultName has $($problems.Count) problem$(if ($problems.Count -ne 1) { 's' }): see above. The step changed nothing."
	}
	$sourceNumber = "$($result.workItem)".Trim().ToUpperInvariant()
	$checkinKey = ConvertTo-WorkGuid $result.checkinTask
	$reviewKey = ConvertTo-WorkGuid $result.reviewTask
	$taskText = "$($state.task.type) $($state.task.title)"

	# One publish of the task at a time.
	$mutex = [System.Threading.Mutex]::new($false, (Get-SharedLockName "DefectCausePublish-$taskKey"))
	$owned = $false
	$session = $null
	try {
		try { $owned = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $owned = $true }
		if (-not $owned) { throw 'Another publish runs for this task: wait for its end.' }

		$session = Open-PaveTaskSession -Command 'DefectCauseJob' -NoLogin:$NoLogin
		$record = Get-PaveReviewTask $session $taskKey
		if (-not $record) { throw "ediProd has no task $taskKey." }

		# ---- The cause ----
		$source = Get-PaveWorkItem $session $sourceNumber
		$checkin = if ($source) { Get-PaveReviewTask $session $checkinKey }
		$review = if (-not $source) { $null } elseif ($reviewKey -eq $checkinKey) { $checkin } else { Get-PaveReviewTask $session $reviewKey }
		$isReason = $sourceNumber -eq $reasonsWorkItem
		if (-not $source) {
			$problems.Add("ediProd has no work item $sourceNumber.")
		} else {
			$sourceKey = ([string]$source.Key).ToLowerInvariant()
			if (-not $checkin) {
				$problems.Add("ediProd has no task $checkinKey (checkinTask).")
			} elseif (([string]$checkin.P9_ParentID).ToLowerInvariant() -ne $sourceKey) {
				$problems.Add("checkinTask, $(Format-CauseTask $checkin), is not a task of $($sourceNumber): the form takes a task of the work item that introduced the defect.")
			} elseif ($checkin.P9_Status -ne 'CLS') {
				$problems.Add("checkinTask, $(Format-CauseTask $checkin), has the status $($checkin.P9_Status): the form takes a closed task.")
			} elseif ((Get-CauseTaskKind $checkin) -ne 'check-in') {
				$problems.Add("checkinTask, $(Format-CauseTask $checkin), is not a check-in task, such as Queue for DAT Completion.")
			}
			if (-not $review) {
				if ($reviewKey -ne $checkinKey) { $problems.Add("ediProd has no task $reviewKey (reviewTask).") }
			} elseif ($review.P9_Status -ne 'CLS') {
				$problems.Add("reviewTask, $(Format-CauseTask $review), has the status $($review.P9_Status): the form takes a closed task.")
			} elseif (([string]$review.P9_ParentID).ToLowerInvariant() -eq $sourceKey) {
				if (-not $isReason -and $reviewKey -eq $checkinKey) {
					$problems.Add('reviewTask is the check-in task: give the review task (containment barrier) that missed the defect.')
				} elseif (-not $isReason -and (Get-CauseTaskKind $review) -ne 'review') {
					$problems.Add("reviewTask, $(Format-CauseTask $review), is not a review task (containment barrier), such as Code Review of Functionality (with CB).")
				}
			} else {
				# A cause of the list of reasons as the review: nobody could catch the defect, such as after the passage of time.
				$reasons = Get-PaveWorkItem $session $reasonsWorkItem
				if (-not $reasons -or ([string]$review.P9_ParentID).ToLowerInvariant() -ne ([string]$reasons.Key).ToLowerInvariant()) {
					$problems.Add("reviewTask, $(Format-CauseTask $review), is not a task of $sourceNumber or of the list of reasons $reasonsWorkItem.")
				}
			}
		}

		# ---- What the work item has ----
		$details = Invoke-EdiCliChecked @('--format', 'json', '--fields', 'changeType,defectCausedBy', 'workitem', 'get', $job) "read the defect cause of $job" | ConvertFrom-Json
		$current = $details.defectCausedBy
		$currentCheckin = ConvertTo-WorkGuid $current.introducedInCheckin.taskId
		$currentReview = ConvertTo-WorkGuid $current.firstMissedReview.taskId
		$recorded = $currentCheckin -eq $checkinKey -and $currentReview -eq $reviewKey
		if (-not $recorded -and ($currentCheckin -or $currentReview)) {
			$problems.Add("$job has another defect cause already$(if ($current.introducedInWorkitem) { ", of $($current.introducedInWorkitem)" }): edi does not replace it. Change it in the form of the work item in ediProd, or give the same tasks in $resultName.")
		} elseif (-not $recorded -and "$($details.changeType)".ToUpperInvariant() -notin $defectChangeTypes) {
			$problems.Add("$job has the change type $($details.changeType): edi records a defect cause only for $($defectChangeTypes -join ', ') work items. Tell the user.")
		}
		if ($problems.Count) {
			foreach ($problem in $problems) { [Console]::Error.WriteLine("  - $problem") }
			throw "The result has $($problems.Count) problem$(if ($problems.Count -ne 1) { 's' }): see above. The step changed nothing."
		}

		# ---- The plan ----
		$status = [string]$record.P9_Status
		$closed = $status -in 'CLS', 'CAN'
		$claim = -not $closed -and -not (ConvertTo-PaveText $record.P9_GS_NKAssignedStaffMember)
		$html = New-CauseNotes $source $checkin $review $result
		$notes = [string](Invoke-Glow $session 'GET' "/cw1api/pave/tasks/$taskKey/notes" -What "the notes of the task $taskKey").content
		$noted = (ConvertTo-PaveNotesText $notes).Contains((ConvertTo-PaveNotesText $html))
		$causeText = "Defect Introduced in WI = $($source.Number) $($source.Title); Defect Introduced in Checkin = $(Format-CauseTask $checkin); First CB that Missed Defect = $(Format-CauseTask $review)"
		$plan = @(
			if ($recorded) { "$job has this defect cause already: no change." } else { "Record in $($job): $causeText." }
			if ($noted) { "The notes of the task $taskText have the result already: no change." } else { "Add the result to the notes of the task $taskText." }
			if ($closed) { "The task $taskText has the status $($status): the step does not complete it." }
			else { "$(if ($claim) { 'Assign the task to you (it has no assignee), and complete' } else { 'Complete' }) the task $taskText with Actual Duration $completionMinutes min." }
		)
		if ($WhatIf) {
			foreach ($line in $plan) { Write-Line "WhatIf: $line" }
			return
		}

		# ---- The writes ----
		if (-not $recorded) {
			$null = Invoke-EdiCliChecked @('workitem', 'defect', 'update', $job, '--introduced-in-checkin-task-id', $checkinKey, '--first-missed-review-task-id', $reviewKey) "record the defect cause of $job"
			Write-Line "Done: $job has the defect cause: $causeText."
		} else {
			Write-Line "$job has this defect cause already."
		}
		if (-not $noted) {
			$null = Add-PaveTaskNotes $session $taskKey $html
			Write-Line "Done: the notes of the task $taskText have the result."
		}
		$taskLine = "the status $status before the publish: not changed"
		if (-not $closed) {
			if ($claim) { Invoke-PaveTaskAction $session $taskKey 'claim' }
			Complete-PaveTask $session $taskKey $completionMinutes
			$taskLine = "completed with Actual Duration $completionMinutes min"
			Write-Line "Done: the task $taskText is completed with Actual Duration $completionMinutes min."
		}

		$state.phase = 'published'
		$state.published = [ordered]@{
			at = Get-AgentNow
			workItem = $source.Number
			workItemTitle = $source.Title
			workItemLink = $source.Link
			checkinTask = $checkinKey
			checkin = "$(Format-CauseTask $checkin)  $(Get-TaskLink $checkinKey)"
			reviewTask = $reviewKey
			review = "$(Format-CauseTask $review)  $(Get-TaskLink $reviewKey)"
			commit = $(if ($result.commit) { "$($result.commit)".ToLowerInvariant() })
			pullRequest = $(if ($result.pullRequest) { [string]$result.pullRequest })
		}
		Write-AgentFile $statePath (ConvertTo-Json -InputObject $state -Depth 10)
		Write-Line 'Published.'
		Write-Line "Work item: $($state.jobLink)"
		Write-Line "Cause:     $($source.Number) $($source.Title)  $($source.Link)"
		Write-Line "Check-in:  $($state.published.checkin)"
		Write-Line "Review:    $($state.published.review)"
		Write-Line "Task:      $taskLine"
	} finally {
		if ($session) { Close-GlowSession $session }
		if ($owned) { $mutex.ReleaseMutex() }
		$mutex.Dispose()
	}
}

if ($Step -eq 'tasks') { Invoke-Tasks } else { Invoke-Publish }
exit 0
