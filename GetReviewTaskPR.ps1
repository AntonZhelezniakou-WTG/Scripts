<#
.SYNOPSIS
Finds the pull requests of an ediProd review task.

.DESCRIPTION
GetReviewTaskPR finds the pull requests that an ediProd review task, such as a code review, reviews. It reads ediProd
through the PAVE API, with the sign-in of the edi CLI:
  1. The notes of the task. The developer can give the links of the pull requests there. The links in the records of
     cw-reviewer reviews in the notes do not count, such as "CW-REVIEWER 06-Nov-26 12:55 UTC : Containment Barrier
     [FAILED]". cw-reviewer adds its record to the first open code or functional review of the job. It does so also
     after a review of the pull requests of another workflow.
  2. The notes of the last completed SH0 task of the workflow of the task. DAT CI/CD tests the pull requests of an SH0
     task (Queue for DAT Test Run), and its notes give their links.
  3. The notes of the SH0 tasks of the workflow that are not completed, the last in the sequence first (5 at most). The
     developer gives the links there before DAT tests the pull requests. A canceled task does not count. The record
     then has a warning: DAT did not complete the test run of these pull requests.
  4. The notes of the earlier closed tasks of the same type in the workflow, the last completed first (5 at most). An
     example is the review before an iteration: the review of the iteration does not get its notes. A design review
     has no SH0 task, and the notes of its first review usually have the links.
  5. When the workflow has no completed SH0 task: the notes of the last completed SH0 task of the job.
GetReviewTaskPR uses the first notes in this sequence that have the link of a pull request. A link of a pull request is
a link such as https://github.com/WiseTechGlobal/CargoWise.Database/pull/1849. Each pull request is in the result once,
in the order of the notes, without the rest of its link, such as /files.

A review of an implementation, a code review (CBC) or a functional review (CBF), reviews only the implementation. The
pull requests of the repositories of specifications and designs, such as Customs.Specifications, eCommerce.Specs, or
ModernPlatform.Designs, are not under review. When the notes give no other pull requests, the task reviews a design, and
they stay under review. The pull requests that are not under review are for information. The other links of the notes
of the task are for information too, also in the records of cw-reviewer reviews. The JSON record gives them in
otherPullRequests.

The output has the link of each pull request on its own line, or with -Format Json a JSON record. Progress, errors,
and warnings go to stderr, so that a script can capture the links:
  $pullRequests = GetReviewTaskPR e4ba4166-d286-4b49-92f8-52eb01cd03ac

Exit codes:
  0    GetReviewTaskPR found one or more pull requests.
  1    GetReviewTaskPR did not find a pull request: the argument is not valid, ediProd could not return the data, or
       none of the notes in the sequence has the link of a pull request.
       With -Format Json, the output has the record also when no notes have a link; when the argument is not valid or
       ediProd could not return the data, the output is empty.
  130  Ctrl+C stopped GetReviewTaskPR.

Typed in pwsh, the name GetReviewTaskPR starts GetReviewTaskPR.ps1 in the same process. It then does not throw an
exception when it fails, so examine $LASTEXITCODE. It writes its errors and warnings directly to the console, so
2>$null does not hide them; to capture them, start GetReviewTaskPR.cmd.

GetReviewTaskPR only reads ediProd. It uses the token of the edi CLI, which edi keeps encrypted in
%USERPROFILE%\.glow\token-encrypted.json with the key in the Windows Credential Manager. When ediProd does not accept
the token, GetReviewTaskPR tries again after 1 second, and then starts EdiLogin once, unless you give -NoLogin.

.PARAMETER Task
The ediProd task: its key (a GUID), or its ediProd link, which contains /ProcessTaskForJob/<key>.

.PARAMETER Format
Urls (default) writes the link of each pull request under review on its own line.
Json writes a JSON record:
  task         The key of the task.
  type         The type of the task, such as CBC.
  title        The title of the task.
  workflow     The key of the workflow of the task, or null.
  job          The job of the task, such as WI01118777 or CS01234567, or null.
  source       Where the links come from: "task" (the notes of the task), "SH0" (the notes of an SH0 task: the last
               completed one, or one that is not completed), "review" (the notes of an earlier closed task of the same
               type), or null.
  sourceTask   The key of the task whose notes have the links; without links, the completed SH0 task that
               GetReviewTaskPR read, or null when it read none.
  completedAt  When the task of sourceTask was completed (UTC, ISO 8601), or null for the task itself and for an SH0
               task that is not completed.
  pullRequests The pull requests under review, each with url, repository, and number.
  otherPullRequests  The pull requests for information, in the same form: of specifications in a review of an
               implementation, and the other links of the notes of the task.
  warning      null, or a notice about the pull requests: they come from an SH0 task that is not completed.
  error        null, or the reason why GetReviewTaskPR did not find a pull request.
The JSON contains only ASCII characters.

.PARAMETER Ignore
The links of pull requests that do not count, such as the pull requests of other jobs that the notes give: notes with
only these links count as notes without a link, and GetReviewTaskPR goes on with the next notes of the sequence. In a
code or functional review (CBC or CBF), notes whose pull requests of the implementation are all ignored count so too:
their specifications alone would else count as a design under review. Commas can separate the links in one argument.
OpenTaskPR gives the pull requests of other jobs here.

.PARAMETER NoLogin
Does not start EdiLogin when ediProd does not accept the sign-in of the edi CLI. GetReviewTaskPR stops with an error
instead. Use it in scripts that must not open a browser window.

.PARAMETER Help
Shows this help.

.EXAMPLE
GetReviewTaskPR e4ba4166-d286-4b49-92f8-52eb01cd03ac
Writes the links of the pull requests of the task.

.EXAMPLE
GetReviewTaskPR https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/ProcessTaskForJob/e4ba4166-d286-4b49-92f8-52eb01cd03ac -Format Json -NoLogin
Writes the JSON record, without a browser sign-in.
#>

#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0)]
	[string]$Task,
	[ValidateSet('Urls', 'Json')]
	[string]$Format = 'Urls',
	[string[]]$Ignore,
	[switch]$NoLogin,
	[Alias('h')]
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
# Typed in pwsh, GetReviewTaskPR runs in the session of the user, whose profile can change this; it expects the default.
Set-StrictMode -Off
. (Join-Path $PSScriptRoot 'Common\common.ps1')

trap {
	# Ctrl+C stops the pipeline this way; the finally blocks have already closed the session.
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 130 }
	Write-ErrorLine ("GetReviewTaskPR: $($_.Exception.Message)")
	exit 1
}

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	return
}

# The type of the tasks whose notes list the pull requests that DAT CI/CD tests.
$testTaskType = 'SH0'
# The types of the reviews of an implementation: a code review and a functional review. Only the implementation is under
# review; the pull requests of specifications are for information.
$implementationReviewTypes = @('CBC', 'CBF')
# A repository of specifications or designs, such as Customs.Specifications, eCommerce.Specs, or ModernPlatform.Designs:
# a part of its name between dots.
$specificationRepositoryPattern = '(?:^|\.)(?:Specifications?|Specs?|Designs?)(?:\.|$)'
# The first line of a record of a cw-reviewer review, such as "CW-REVIEWER 06-Nov-26 12:55 UTC : Containment Barrier
# [FAILED]", and the first line of a note of ediProd, a staff code and a time, such as "DAT 19-Nov-26 12:48:".
$reviewRecordPattern = '^\W*CW-REVIEWER\s+\d{1,2}-[A-Za-z]{3}-\d{2,4}\s+\d{1,2}:\d{2}\s+UTC\s*:\s*Containment Barrier\b'
$noteStartPattern = '^\s*[A-Z][A-Z0-9]{1,3}\s+\d{1,2}-[A-Za-z]{3}-\d{2,4}\s+\d{1,2}:\d{2}\s*:'
# The number of earlier tasks of the same type whose notes GetReviewTaskPR reads, at most.
$earlierTaskLimit = 5
# The number of SH0 tasks that are not completed whose notes GetReviewTaskPR reads, at most.
$openTaskLimit = 5
$tasksPath = '/odata/BufferManagement/BMWorkflowTasks'

# ---- Output ----

function Write-Info {
	param([string]$Message)
	$text = if ($env:NO_COLOR) { $Message } else { "$([char]27)[90m$Message$([char]27)[0m" }
	[Console]::Error.WriteLine($text)
}

# ---- Pull requests ----
# Get-PullRequestLinks of Common\GitHub.ps1 finds the links of the pull requests in the notes.

# A GUID of an ediProd record, or $null: a value goes into a query only as a GUID.
function ConvertTo-PaveGuid {
	param([object]$Value)
	$guid = [guid]::Empty
	if ([guid]::TryParse([string]$Value, [ref]$guid)) { $guid.ToString() }
}

# Reads the task, its job, and the pull requests. Returns the record of the output.
function Find-ReviewPullRequests {
	param([object]$Session, [string]$TaskId)
	$task = Get-PaveTask $Session $TaskId
	if (-not $task) { throw "ediProd has no task $TaskId." }
	$record = [ordered]@{
		task = $TaskId
		type = ConvertTo-PaveText $task.P9_Type
		title = ConvertTo-PaveText $task.P9_Description
		workflow = ConvertTo-PaveGuid $task.P9_FH_ProcessHeader
		job = $null
		source = $null
		sourceTask = $null
		completedAt = $null
		pullRequests = @()
		otherPullRequests = @()
		warning = $null
		error = $null
	}
	# Read-NotesLinks needs it for the pull requests of -Ignore.
	$script:implementationReview = $record.type -in $implementationReviewTypes
	# The job is only for information: without it, the record has null. An ended session reads all again.
	$record.job = try { Get-PaveWorkflowJob $Session $task.P9_FH_ProcessHeader $task.P9_ParentID } catch [System.UnauthorizedAccessException] { throw } catch { $null }
	$notes = Read-NotesLinks $Session $TaskId "ediProd has no task $TaskId."
	Find-PullRequestSource $Session $task $record $notes

	# A review of an implementation reviews only the implementation: the pull requests of specifications are for
	# information. When the task has no other pull requests, it reviews a design, and they stay under review.
	$specifications = @()
	if ($record.type -in $implementationReviewTypes) {
		$implementation = @($record.pullRequests | Where-Object { $_.repository -notmatch $specificationRepositoryPattern })
		if ($implementation.Count -and $implementation.Count -lt @($record.pullRequests).Count) {
			$specifications = @($record.pullRequests | Where-Object { $_.repository -match $specificationRepositoryPattern })
			$record.pullRequests = $implementation
		}
	}
	# The other pull requests of the notes of the task, also of the records of cw-reviewer reviews, each once.
	$seen = [System.Collections.Generic.HashSet[string]]::new([string[]]@($record.pullRequests | ForEach-Object { $_.url }), [StringComparer]::OrdinalIgnoreCase)
	$record.otherPullRequests = @(@($specifications) + @($notes.All) | Where-Object { $seen.Add($_.url) })
	if ($record.error -and $notes.All.Count -and -not $notes.Outside.Count) {
		$record.error += ' The links in the records of cw-reviewer reviews in the notes of the task do not count.'
	}
	$record
}

# Finds the notes that give the pull requests under review, in the sequence of the help, and writes them into the
# record: the source, the source task, the pull requests, or the error.
function Find-PullRequestSource {
	param([object]$Session, [object]$Task, [System.Collections.IDictionary]$Record, [object]$Notes)
	$TaskId = $Record.task
	if ($Notes.Listed.Count) {
		$Record.source = 'task'
		$Record.sourceTask = $TaskId
		$Record.pullRequests = $Notes.Listed
		return
	}

	$jobId = ConvertTo-PaveGuid $Task.P9_ParentID
	$workflowId = ConvertTo-PaveGuid $Task.P9_FH_ProcessHeader
	$jobName = if ($record.job) { $record.job } else { 'the job of the task' }
	if (-not $jobId -and -not $workflowId) {
		$record.error = "The notes of the task have no link of a pull request$(if ($ignoredSeen) { ' other than the ignored ones' }), and ediProd did not return its job."
		return
	}
	# The type goes into a query only as a code of letters and digits. The SH0 tasks have their own step.
	$type = if ($workflowId -and $record.type -match '^[A-Za-z0-9]{1,3}$' -and $record.type -ne $testTaskType) { $record.type }
	if ($showProgress) { Write-Info "The notes of the task have no link of a pull request$(if ($Notes.Outside.Count) { ' other than the ignored ones' } elseif ($Notes.All.Count) { ' outside the records of cw-reviewer reviews' }). Reading the notes of the $testTaskType tasks$(if ($type) { " and of the earlier $type tasks" }) of $jobName." }

	# A job can have more workflows, such as a patch, each with its own DAT runs: the workflow of the task comes first.
	$testTask = if ($workflowId) { Find-TestTask $Session "P9_FH_ProcessHeader eq $workflowId" "the $testTaskType tasks of $jobName" }
	if ($testTask -and (Set-SourceTask $Session $record $testTask $testTaskType)) { return }

	# The SH0 tasks of the workflow that are not completed, the last in the sequence first: the developer gives the
	# links there before DAT tests the pull requests. A canceled task does not count. The completed SH0 task that
	# GetReviewTaskPR read stays the source task of the error.
	$openTasks = @()
	if ($workflowId) {
		$openTasks = @(@(Get-PaveODataRecords $Session $tasksPath -Filter "P9_FH_ProcessHeader eq $workflowId and P9_Type eq '$testTaskType' and P9_Status ne 'CLS' and P9_Status ne 'CAN'" -Select 'P9_PK', 'P9_Sequence' -OrderBy 'P9_Sequence desc' -Top $openTaskLimit -What "the $testTaskType tasks of $jobName") |
			Where-Object { ConvertTo-PaveGuid $_.P9_PK })
		foreach ($openTask in $openTasks) {
			if (Set-SourceTask $Session $record $openTask $testTaskType -KeepOnFail) {
				$record.warning = "The links come from an $testTaskType task (Queue for DAT Test Run) that is not completed: DAT did not complete its test run."
				return
			}
		}
	}

	# Earlier tasks of the same type, such as the review before an iteration: the review of the iteration does not get
	# its notes. The SH0 task of the job comes after them: for a design review, it tests the code of another workflow.
	$earlierTasks = @()
	if ($type) {
		$earlierTasks = @(Get-PaveODataRecords $Session $tasksPath -Filter "P9_FH_ProcessHeader eq $workflowId and P9_Type eq '$type' and P9_Status eq 'CLS'" -Select 'P9_PK', 'P9_CompletedTimeUtc' -OrderBy 'P9_CompletedTimeUtc desc' -Top ($earlierTaskLimit + 1) -What "the $type tasks of $jobName") |
			Where-Object { (ConvertTo-PaveGuid $_.P9_PK) -notin $null, $TaskId } | Select-Object -First $earlierTaskLimit
		foreach ($earlierTask in $earlierTasks) {
			# The SH0 task that GetReviewTaskPR read stays the source task of the error.
			if (Set-SourceTask $Session $record $earlierTask 'review' -KeepOnFail) { return }
		}
	}

	if (-not $testTask -and $jobId) {
		$testTask = Find-TestTask $Session "P9_ParentID eq $jobId" "the $testTaskType tasks of $jobName"
		if ($testTask -and (Set-SourceTask $Session $record $testTask $testTaskType)) { return }
	}

	$read = @('the task')
	if ($testTask) { $read += "the last completed $testTaskType task $($record.sourceTask) ($($record.completedAt))" }
	if ($openTasks.Count -eq 1) { $read += "the $testTaskType task of its workflow that is not completed" }
	if ($openTasks.Count -gt 1) { $read += "the $($openTasks.Count) $testTaskType tasks of its workflow that are not completed" }
	if ($earlierTasks.Count -eq 1) { $read += "the earlier closed $type task of its workflow" }
	if ($earlierTasks.Count -gt 1) { $read += "the $($earlierTasks.Count) earlier closed $type tasks of its workflow" }
	$list = switch ($read.Count) {
		1 { $read[0] }
		2 { "$($read[0]) and of $($read[1])" }
		default { "$($read[0..($read.Count - 2)] -join ', of '), and of $($read[-1])" }
	}
	$record.error = "The notes of $list have no link of a pull request$(if ($ignoredSeen) { ' other than the ignored ones' })$(if (-not $testTask) { ", and $jobName has no completed $testTaskType task" })."
}

# The pull requests in the notes of a task: Outside the records of cw-reviewer reviews, Listed as Outside without the
# pull requests of -Ignore, and All with all of them.
function Read-NotesLinks {
	param([object]$Session, [string]$TaskId, [string]$NotFound = "ediProd has no task $TaskId.")
	$text = ConvertFrom-PaveNotesHtml (Read-PaveTaskNotes $Session $TaskId -NotFound $NotFound -Command 'GetReviewTaskPR')
	$outside = @(Get-PullRequestLinks (Remove-ReviewRecords $text))
	$listed = @($outside | Where-Object { -not ($ignoredPullRequests -and $ignoredPullRequests.Contains($_.url)) })
	if ($listed.Count -lt $outside.Count) {
		$script:ignoredSeen = $true
		# In a review of an implementation, notes whose implementation pull requests are all ignored give no
		# implementation: their specifications alone would count as a design under review, so the sequence goes on.
		$implementation = { param($links) @($links | Where-Object { $_.repository -notmatch $specificationRepositoryPattern }).Count }
		if ($script:implementationReview -and (& $implementation $outside) -and -not (& $implementation $listed)) { $listed = @() }
	}
	[pscustomobject]@{ Outside = $outside; Listed = $listed; All = @(Get-PullRequestLinks $text) }
}

# The text of the notes without the records of cw-reviewer reviews. cw-reviewer adds its record to the notes of the open
# code or functional review (CBC or CBF) of the job with the lowest sequence, also after a review of the pull requests of
# another workflow, such as a review of the developer before the commit: the links of a record are not a list of the
# pull requests of the task. A record starts with its line of $reviewRecordPattern and ends before the next record,
# before a note of ediProd, or at the end of the notes.
function Remove-ReviewRecords {
	param([string]$Text)
	$inRecord = $false
	$lines = foreach ($line in ($Text -split '\r?\n')) {
		if ($line -match $reviewRecordPattern) { $inRecord = $true; continue }
		# A staff code has capital letters.
		if ($inRecord -and $line -cmatch $noteStartPattern) { $inRecord = $false }
		if (-not $inRecord) { $line }
	}
	@($lines) -join "`n"
}

# The last completed SH0 task of a scope (an OData filter), or $null.
function Find-TestTask {
	param([object]$Session, [string]$Scope, [string]$What)
	@(Get-PaveODataRecords $Session $tasksPath -Filter "$Scope and P9_Type eq '$testTaskType' and P9_Status eq 'CLS'" -Select 'P9_PK', 'P9_CompletedTimeUtc' -OrderBy 'P9_CompletedTimeUtc desc' -Top 1 -What $What) |
		Where-Object { ConvertTo-PaveGuid $_.P9_PK } | Select-Object -First 1
}

# Reads the notes of a task. When they have the links of pull requests, the record gets them and the source; returns
# whether it did. Without links, the record gets the task as its source task, unless KeepOnFail.
function Set-SourceTask {
	param([object]$Session, [System.Collections.IDictionary]$Record, [object]$SourceTask, [string]$Source, [switch]$KeepOnFail)
	$id = ConvertTo-PaveGuid $SourceTask.P9_PK
	$completedAt = ConvertTo-PaveText $SourceTask.P9_CompletedTimeUtc
	$pullRequests = @((Read-NotesLinks $Session $id).Listed)
	if ($pullRequests.Count -or -not $KeepOnFail) {
		$Record.sourceTask = $id
		$Record.completedAt = $completedAt
	}
	if (-not $pullRequests.Count) { return $false }
	$Record.source = $Source
	$Record.pullRequests = $pullRequests
	$true
}

# ---- Main ----
# Common\Pave.ps1 opens the ediProd session, reads the tasks through OData, and reads their notes.

if (-not $Task) { throw 'Give an ediProd task: its key (a GUID) or its ediProd link. Run "GetReviewTaskPR -Help" for help.' }
$value = $Task.Trim()
if ($value -match "^(?:https?://\S*?/ProcessTaskForJob/)?($paveGuidPattern)(?:[/?#]\S*)?$") {
	$taskId = $Matches[1].ToLowerInvariant()
} else {
	throw "'$Task' is not the key or the ediProd link of a task. Run ""GetReviewTaskPR -Help"" for help."
}
# The pull requests of -Ignore, by their links in the form of Get-PullRequestLinks, as the notes give them; and whether
# the notes that GetReviewTaskPR read gave one of them.
$ignoredPullRequests = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
$ignoredSeen = $false
# Whether the task reviews an implementation (Find-ReviewPullRequests sets it).
$implementationReview = $false
foreach ($link in @($Ignore | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })) {
	$found = @(Get-PullRequestLinks $link)
	if ($found.Count -ne 1 -or $link -notmatch '^https?://(?:www\.)?github\.com/\S+$') { throw "'$link' of -Ignore is not the link of a pull request on GitHub." }
	$null = $ignoredPullRequests.Add($found[0].url)
}
$showProgress = -not [Console]::IsErrorRedirected

if ($showProgress) { Write-Info 'Reading the task and its notes from ediProd.' }
$record = $null
for ($attempt = 0; $null -eq $record; $attempt++) {
	$session = Open-PaveTaskSession -Command 'GetReviewTaskPR' -NoLogin:$NoLogin
	try {
		$record = Find-ReviewPullRequests $session $taskId
	} catch [System.UnauthorizedAccessException] {
		# Only an ended session runs again: the reads have no effect in ediProd. A denied file access is an error.
		if ($_.Exception.Message -ne $paveSessionEnded) { throw }
		if ($attempt -ge 1) { throw 'ediProd ended two sessions in a row. Try again later.' }
	} finally {
		Close-GlowSession $session
	}
}

if ($record.error) {
	Write-ErrorLine ("GetReviewTaskPR: $($record.error)")
} elseif ($showProgress -and $record.source -in $testTaskType, 'review') {
	Write-Info "The pull requests come from the notes of the $(if ($record.source -eq 'review') { "earlier $($record.type)" } else { $testTaskType }) task $($record.sourceTask), $(if ($record.completedAt) { "completed $($record.completedAt)" } else { 'which is not completed' })."
}
if ($showProgress -and $record.otherPullRequests.Count) {
	Write-Info "Not under review, for information: $(@($record.otherPullRequests | ForEach-Object { $_.url }) -join ', ')."
}
if ($Format -eq 'Json') {
	ConvertTo-Json -InputObject $record -Depth 4 -EscapeHandling EscapeNonAscii
} else {
	foreach ($pullRequest in $record.pullRequests) { $pullRequest.url }
}
if ($record.error) { exit 1 }
# Typed in pwsh, GetReviewTaskPR runs in the session, where $LASTEXITCODE can keep the code of an earlier command.
exit 0
