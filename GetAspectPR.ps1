<#
.SYNOPSIS
Finds the pull request of a Crikey aspect review.

.DESCRIPTION
GetAspectPR reads each aspect review from the Crikey API (/api/aspectreview) with the Windows sign-in of the user,
and writes the link of the pull request that contains the data of the aspect.

An aspect review belongs to a DAT submission, and a submission can test several pull requests, for example one in
CargoWise.Shared and one in CargoWise.Database. Crikey keeps only the pull requests whose targets have data in the
review, so the result is the pull request of the aspect, not every pull request of the submission.

Crikey can match the data of an aspect with no pull request, such as when the rows of the aspect still have the target
of another repository. Then GetAspectPR takes the pull requests from the submission, and a warning tells it: the pull
requests of the target of the aspect, or else of the repository of the target, or else all pull requests of the
submission.

The output has the link of each pull request on its own line, or with -Format Json a JSON array with one record for
each aspect review. Errors and warnings go to stderr, so that a script can capture the links:
  $pr = GetAspectPR https://crikey.wtg.zone/AspectReview/8ecbcd2b-936f-45a5-bb2a-e44177f07d17

Exit codes:
  0    Each aspect review has one pull request.
  1    An aspect review has no pull request, or Crikey could not return it. The output has the pull requests of the
       other aspect reviews. GetAspectPR also stops with 1 when an argument is not valid, before it reads Crikey,
       and when Crikey does not accept the Windows sign-in.
  2    Each aspect review has a pull request, and at least one has several. The output has all of them.
  130  Ctrl+C stopped GetAspectPR.

Typed in pwsh, the name GetAspectPR starts GetAspectPR.ps1 in the same process. It then does not throw an exception
when it fails, so examine $LASTEXITCODE. It writes its errors and warnings directly to the console, so 2>$null does
not hide them; to capture them, start GetAspectPR.cmd.

GetAspectPR only reads Crikey. Crikey accepts only the Windows sign-in of a domain user, so GetAspectPR does not
work in a session without the network credentials of a domain user.

GetAspectPR.md, next to this script, describes GetAspectPR and GetAspectTaskPR. The crikey-aspect-pr skill
(%USERPROFILE%\.agents\skills\crikey-aspect-pr\SKILL.md) holds the rules for agents. When the command changes, update
GetAspectPR.md and the skill too.

.PARAMETER AspectReview
The aspect reviews: their links, such as https://crikey.wtg.zone/AspectReview/<id>, or their IDs (GUIDs). Give
several reviews as separate arguments, or separate them with commas. GetAspectPR reads each review once.

.PARAMETER Format
Urls (default) writes the link of each pull request on its own line, in the order of the aspect reviews. A review
without a pull request writes no line, so to tell which link belongs to which review, use Json.
Json writes a JSON array with one record for each aspect review: aspectReview (its link), id, aspect (the name of the
aspect), target (the target of the aspect: a repository, and a path in it after ?path=), pullRequests (each with url,
title, and sourceCommit, the commit that DAT tested), pullRequestSource (crikey, or target, repository, or submission
when the pull requests come from the submission), warning (null, or the text about such pull requests), files (the rows
of the data of the aspect, each with path, status PEN, ACC, or REJ, and checkedIn), and error (null, or the reason why
GetAspectPR did not find a pull request for the review). The JSON contains only ASCII characters.

.PARAMETER CrikeyUrl
The address of the Crikey site. Default: https://crikey.wtg.zone. GetAspectPR sends the Windows sign-in to this
site, so a link must point to the same host.

.PARAMETER Help
Shows this help.

.EXAMPLE
GetAspectPR https://crikey.wtg.zone/AspectReview/8ecbcd2b-936f-45a5-bb2a-e44177f07d17
Writes the link of the pull request of the aspect review.

.EXAMPLE
GetAspectPR $review1,$review2 -Format Json
Writes a JSON record for each of the two aspect reviews.

.EXAMPLE
$pr = GetAspectPR $link
if ($LASTEXITCODE -eq 0) { gh pr view $pr }
In a script: finds the pull request, and shows it when the review has exactly one.
#>

#Requires -Version 7.1
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0, ValueFromRemainingArguments)]
	[string[]]$AspectReview,
	[ValidateSet('Urls', 'Json')]
	[string]$Format = 'Urls',
	[string]$CrikeyUrl = 'https://crikey.wtg.zone',
	[Alias('h')]
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
# Typed in pwsh, GetAspectPR runs in the session of the user, whose profile can change this; it expects the default.
Set-StrictMode -Off
. (Join-Path $PSScriptRoot 'Common\common.ps1')

trap {
	# Ctrl+C stops the pipeline this way; the finally block has already closed the connections.
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 130 }
	Write-ErrorLine ("GetAspectPR: $($_.Exception.Message)")
	exit 1
}

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	return
}

$parallelRequests = 4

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
# Common\Crikey.ps1 reads the aspect reviews.

$crikey = Resolve-CrikeyUrl $CrikeyUrl

$ids = [System.Collections.Generic.List[string]]::new()
foreach ($value in @($AspectReview | ForEach-Object { $_ -split '[\s,;]+' } | Where-Object { $_ })) {
	$review = Split-AspectReviewLink $value
	if (-not $review) { throw "'$value' is not the link or the ID of an aspect review. Run ""GetAspectPR -Help"" for help." }
	if ($review.Authority -and $review.Authority -ne $crikey.Authority) { throw "'$value' does not point to $($crikey.Authority). For another Crikey site, give its address in -CrikeyUrl." }
	if (-not $ids.Contains($review.Id)) { $ids.Add($review.Id) }
}
if ($ids.Count -eq 0) { throw 'Give an aspect review: its link, such as https://crikey.wtg.zone/AspectReview/<id>, or its ID. Run "GetAspectPR -Help" for help.' }

if (-not [Console]::IsErrorRedirected) {
	Write-Info $(if ($ids.Count -eq 1) { 'Reading the aspect review from Crikey.' } else { "Reading $($ids.Count) aspect reviews from Crikey." })
}

$client = New-CrikeyClient
$records = [System.Collections.Generic.List[object]]::new()
$failed = $false
$several = $false
try {
	$tasks = @{}
	for ($index = 0; $index -lt $ids.Count; $index++) {
		for ($next = $index; $next -lt [Math]::Min($ids.Count, $index + $parallelRequests); $next++) {
			if (-not $tasks.ContainsKey($next)) { $tasks[$next] = Send-AspectReviewRequest $client $crikey $ids[$next] }
		}
		$response = Read-CrikeyResponse $tasks[$index]
		$tasks.Remove($index)
		$record = ConvertTo-AspectReviewRecord $crikey $ids[$index] $response
		$records.Add($record)
		if ($record.error) {
			$failed = $true
			Write-ErrorLine ("GetAspectPR: $($record.aspectReview): $($record.error)")
		} else {
			if ($record.warning) { Write-Problem "$($record.aspectReview): $($record.warning)" }
			if ($record.pullRequests.Count -gt 1) {
				$several = $true
				Write-Problem "$($record.aspectReview) has $($record.pullRequests.Count) pull requests."
			}
		}
		if ($Format -eq 'Urls') {
			foreach ($pullRequest in $record.pullRequests) { $pullRequest.url }
		}
	}
} finally {
	# The dispose also cancels the requests that are still running.
	$client.Dispose()
}

if ($Format -eq 'Json') {
	ConvertTo-Json -InputObject @($records) -Depth 5 -EscapeHandling EscapeNonAscii
}
if ($failed) { exit 1 }
if ($several) { exit 2 }
# Typed in pwsh, GetAspectPR runs in the session, where $LASTEXITCODE can keep the code of an earlier command.
exit 0
