<#
.SYNOPSIS
Finds the pull request of an ediProd aspect review task.

.DESCRIPTION
GetAspectTaskPR reads the task notes of an ediProd task through the PAVE API, with the sign-in of the edi CLI. In the
notes of an aspect review task, DAT writes lines such as:
  DAT 22-Oct-26 12:02: Please review "Transformations" Aspect Data: https://crikey.wtg.zone/AspectReview/<id>
The notes keep their lines from the oldest to the newest. GetAspectTaskPR takes the last of these lines, reads its
aspect review from the Crikey API with the Windows sign-in of the user, and writes the link of the pull request that
contains the data of the aspect, as GetAspectPR does. When Crikey matched the data of the aspect with no pull request,
the pull requests come from the submission, and a warning tells it (GetAspectPR -Help).

The notes come from ediProd users. GetAspectTaskPR sends the Windows sign-in only to https://crikey.wtg.zone, so it
stops when the link in the line points to another host; with -AllAspects, the record of that aspect has the problem.

The output has the link of each pull request on its own line, or with -Format Json a JSON record. Errors and warnings
go to stderr, so that a script can capture the links:
  $pr = GetAspectTaskPR 017c2f88-6313-4407-ae28-d32f340fbed8

Exit codes:
  0    The aspect review has one pull request.
  1    GetAspectTaskPR did not find a pull request: the argument is not valid, the task has no such line, ediProd or
       Crikey could not return the data, or the aspect review has no pull request. With -Format Json, the output has
       the record when GetAspectTaskPR read the aspect review, and with -AllAspects the records of all aspects;
       otherwise the output is empty.
  2    The aspect review has several pull requests. The output has all of them.
  130  Ctrl+C stopped GetAspectTaskPR.
With -AllAspects, the exit code is 0 when each aspect review has a pull request, and 1 otherwise; there is no 2.

Typed in pwsh, the name GetAspectTaskPR starts GetAspectTaskPR.ps1 in the same process. It then does not throw an
exception when it fails, so examine $LASTEXITCODE. It writes its errors and warnings directly to the console, so
2>$null does not hide them; to capture them, start GetAspectTaskPR.cmd.

GetAspectTaskPR only reads ediProd and Crikey. It uses the token of the edi CLI, which edi keeps encrypted in
%USERPROFILE%\.glow\token-encrypted.json with the key in the Windows Credential Manager. When ediProd does not accept
the token, GetAspectTaskPR tries again after 1 second, and then starts EdiLogin once, unless you give -NoLogin. Crikey accepts only the Windows sign-in of a domain user, so GetAspectTaskPR does not work in a
session without the network credentials of a domain user.

GetAspectPR.md, next to this script, describes GetAspectPR and GetAspectTaskPR. The ediprod-aspect-task-pr skill
(%USERPROFILE%\.agents\skills\ediprod-aspect-task-pr\SKILL.md) holds the rules for agents. When the command changes,
update GetAspectPR.md and the skill too.

.PARAMETER Task
The ediProd task: its key (a GUID), or its ediProd link, which contains /ProcessTaskForJob/<key>.

.PARAMETER Format
Urls (default) writes the link of each pull request on its own line.
Json writes a JSON record: task (the key of the task), job (the job of the task, such as WI01118777 or CS01234567, or null),
aspectReview (the link of the aspect review), id, aspect (the name of the aspect), target (the target of the aspect: a
repository, and a path in it after ?path=), pullRequests (each with url, title, and sourceCommit, the commit that DAT
tested), pullRequestSource (crikey, or target, repository, or submission when the pull requests come from the
submission), warning (null, or the text about such pull requests), files (the rows of the data of the aspect, each with
path, status PEN, ACC, or REJ, and checkedIn), and error (null, or the reason why GetAspectTaskPR did not find a pull
request). The JSON contains only ASCII characters.

.PARAMETER AllAspects
Reads the aspect review of the last line of each aspect, not only the last line of the notes. A task can review more
aspects; for one aspect, the notes can have a line for each run of DAT, and the last one counts. The aspects keep the
order of their last lines. With -Format Json, the output is a JSON array with a record for each aspect review; the
links are the pull requests of all of them, each once. When the last line of an aspect has no valid aspect review link,
its record has null in aspectReview and id, and the problem in error.

.PARAMETER NoLogin
Does not start EdiLogin when ediProd does not accept the sign-in of the edi CLI. GetAspectTaskPR stops with an error
instead. Use it in scripts that must not open a browser window.

.PARAMETER Help
Shows this help.

.EXAMPLE
GetAspectTaskPR 017c2f88-6313-4407-ae28-d32f340fbed8
Writes the link of the pull request of the aspect review in the notes of the task.

.EXAMPLE
GetAspectTaskPR https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/ProcessTaskForJob/017c2f88-6313-4407-ae28-d32f340fbed8 -Format Json -NoLogin
Writes the JSON record, without a browser sign-in.
#>

#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0)]
	[string]$Task,
	[ValidateSet('Urls', 'Json')]
	[string]$Format = 'Urls',
	[switch]$AllAspects,
	[switch]$NoLogin,
	[Alias('h')]
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
# Typed in pwsh, GetAspectTaskPR runs in the session of the user, whose profile can change this; it expects the default.
Set-StrictMode -Off
. (Join-Path $PSScriptRoot 'Common\common.ps1')

trap {
	# Ctrl+C stops the pipeline this way; the finally blocks have already closed the session and the connection.
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 130 }
	Write-ErrorLine ("GetAspectTaskPR: $($_.Exception.Message)")
	exit 1
}

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	return
}

# The line that DAT writes in the notes of an aspect review task. Its words can have non-breaking spaces between them.
$reviewLinePattern = '(?i)Please[^\S\n]+review[^\S\n]+"(?<aspect>[^"\n]*)"[^\S\n]+Aspect[^\S\n]+Data:(?<rest>[^\n]*)'

# ---- Output ----

function Write-Info {
	param([string]$Message)
	$text = if ($env:NO_COLOR) { $Message } else { "$([char]27)[90m$Message$([char]27)[0m" }
	[Console]::Error.WriteLine($text)
}

function Write-Problem {
	param([string]$Message)
	$text = if ([Console]::IsErrorRedirected -or $env:NO_COLOR) { "Warning: $Message" } else { "$([char]27)[33mWarning: $Message$([char]27)[0m" }
	[Console]::Error.WriteLine($text)
}

# ---- Main ----
# Common\Pave.ps1 opens the ediProd session and reads the notes, and Common\Crikey.ps1 reads the aspect review.

if (-not $Task) { throw 'Give an ediProd task: its key (a GUID) or its ediProd link. Run "GetAspectTaskPR -Help" for help.' }
$value = $Task.Trim()
if ($value -match "^(?:https?://\S*?/ProcessTaskForJob/)?($paveGuidPattern)(?:[/?#]\S*)?$") {
	$taskId = $Matches[1].ToLowerInvariant()
} elseif ($value -match '/AspectReview/') {
	throw "'$Task' is the link of an aspect review, not of a task. Use GetAspectPR."
} else {
	throw "'$Task' is not the key or the ediProd link of a task. Run ""GetAspectTaskPR -Help"" for help."
}
$crikey = [uri]$crikeyDefaultUrl
$showProgress = -not [Console]::IsErrorRedirected

if ($showProgress) { Write-Info 'Reading the notes of the task from ediProd.' }
$notes = $null
$job = $null
for ($attempt = 0; $null -eq $notes; $attempt++) {
	$session = Open-PaveTaskSession -Command 'GetAspectTaskPR' -NoLogin:$NoLogin
	try {
		$notes = Read-PaveTaskNotes $session $taskId -Command 'GetAspectTaskPR' -NotFound "ediProd has no task $taskId. If it is the ID of an aspect review, use GetAspectPR."
		# Only the JSON record has the job, for information: without it, the record has null.
		if ($Format -eq 'Json') { $job = try { $taskRecord = Get-PaveTask $session $taskId; Get-PaveWorkflowJob $session $taskRecord.P9_FH_ProcessHeader $taskRecord.P9_ParentID } catch { $null } }
	} catch [System.UnauthorizedAccessException] {
		# Only an ended session runs again: the read has no effect in ediProd. A denied file access is an error.
		if ($_.Exception.Message -ne $paveSessionEnded) { throw }
		if ($attempt -ge 1) { throw 'ediProd ended two sessions in a row. Try again later.' }
	} finally {
		Close-GlowSession $session
	}
}

$text = ConvertFrom-PaveNotesHtml $notes
if (-not $text.Trim()) { throw "Task $taskId has no notes. Give the task of an aspect review." }
$lines = [regex]::Matches($text, $reviewLinePattern)
if ($lines.Count -eq 0) { throw "The notes of task $taskId have no line 'Please review ""<aspect>"" Aspect Data: <link>'. Give the task of an aspect review." }
# The lines to read: the last one, or with -AllAspects the last one of each aspect, in the order of these lines.
$chosen = if ($AllAspects) {
	$last = [ordered]@{}
	foreach ($line in $lines) {
		$key = [string](ConvertTo-PaveText $line.Groups['aspect'].Value)
		$key = $key.ToLowerInvariant()
		if ($last.Contains($key)) { $last.Remove($key) }
		$last[$key] = $line
	}
	@($last.Values)
} else {
	@($lines[$lines.Count - 1])
}
# A line without a valid link stops GetAspectTaskPR; with -AllAspects, its aspect gets a record with the problem.
$reads = @(foreach ($line in $chosen) {
	# Only the characters of a host name: the notes come from users, and a control character must not reach the console.
	$link = if ($line.Groups['rest'].Value -match "https?://[A-Za-z0-9.-]+(?::\d+)?/AspectReview/$crikeyGuidPattern") { $Matches[0] }
	$review = if ($link) { Split-AspectReviewLink $link }
	$problem = if (-not $link) {
		"The last aspect review line$(if ($AllAspects) { ' of an aspect' }) of the notes of task $taskId has no aspect review link: $(ConvertTo-PaveText $line.Value)"
	} elseif ($review.Authority -ne $crikey.Authority) {
		"The aspect review link $link in the notes of task $taskId does not point to $($crikey.Authority). GetAspectTaskPR sends the Windows sign-in only to $($crikey.Authority)."
	}
	if ($problem -and -not $AllAspects) { throw $problem }
	[pscustomobject]@{ Link = $link; Id = $(if (-not $problem) { $review.Id }); Aspect = ConvertTo-PaveText $line.Groups['aspect'].Value; Problem = $problem }
})

if ($showProgress -and $lines.Count -gt $reads.Count) {
	Write-Info "The notes have $($lines.Count) aspect review lines. GetAspectTaskPR uses the last one$(if ($AllAspects) { ' of each aspect' })."
}
$client = New-CrikeyClient
try {
	$records = @(foreach ($read in $reads) {
		if ($read.Problem) {
			[ordered]@{
				task = $taskId; job = $job; aspectReview = $null; id = $null; aspect = $read.Aspect; target = $null
				pullRequests = @(); pullRequestSource = $null; warning = $null; files = @(); error = $read.Problem
			}
			continue
		}
		if ($showProgress) { Write-Info "Reading the aspect review $($read.Link) from Crikey." }
		$found = ConvertTo-AspectReviewRecord $crikey $read.Id (Read-CrikeyResponse (Send-AspectReviewRequest $client $crikey $read.Id))
		[ordered]@{
			task = $taskId; job = $job; aspectReview = $found.aspectReview; id = $found.id; aspect = $found.aspect ?? $read.Aspect; target = $found.target
			pullRequests = $found.pullRequests; pullRequestSource = $found.pullRequestSource; warning = $found.warning; files = $found.files; error = $found.error
		}
	})
} finally {
	$client.Dispose()
}

foreach ($record in $records) {
	if ($record.error) {
		Write-ErrorLine ("GetAspectTaskPR: $(if ($record.aspectReview) { "$($record.aspectReview): " })$($record.error)")
		continue
	}
	if ($record.warning) { Write-Problem "$($record.aspectReview): $($record.warning)" }
	if (-not $AllAspects -and $record.pullRequests.Count -gt 1) {
		Write-Problem "$($record.aspectReview) has $($record.pullRequests.Count) pull requests."
	}
}
if ($Format -eq 'Json') {
	if ($AllAspects) {
		ConvertTo-Json -InputObject @($records) -Depth 4 -EscapeHandling EscapeNonAscii
	} else {
		ConvertTo-Json -InputObject $records[0] -Depth 4 -EscapeHandling EscapeNonAscii
	}
} else {
	$seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
	foreach ($pullRequest in @($records | ForEach-Object { $_.pullRequests })) {
		if ($pullRequest -and $seen.Add([string]$pullRequest.url)) { $pullRequest.url }
	}
}
if (@($records | Where-Object { $_.error }).Count) { exit 1 }
if (-not $AllAspects -and $records[0].pullRequests.Count -gt 1) { exit 2 }
# Typed in pwsh, GetAspectTaskPR runs in the session, where $LASTEXITCODE can keep the code of an earlier command.
exit 0
