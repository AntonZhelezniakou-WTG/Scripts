<#
.SYNOPSIS
Opens a terminal tab in which Codex and Claude review pull requests that have no ediProd review task.

.DESCRIPTION
ReviewPR reviews pull requests that are not on a board, such as a pull request that a colleague asks you to look at.
You give the links of the pull requests and their work item. ReviewPR asks for each value that you do not give:
  - The links of the pull requests on GitHub, one or more, separated with commas or spaces.
  - The work item: its number, such as WI01234567, its key, or its ediProd link. ReviewPR proposes the job number in
    the titles of the pull requests, or else in their branches: press Enter to take it. Enter - for a review without a
    work item. The number of an incident (CS) or a project (PRJ) is possible too.
When an answer is not valid, ReviewPR tells why and asks again. An empty answer to the first question stops it.

ReviewPR reads the pull requests from GitHub with gh, and the work item from ediProd with the sign-in of the edi CLI.
When it cannot read ediProd, it keeps a work item number without the check.

Then AspectReview -PullRequest opens the tab, as for a code review task: the links in the top pane, and Codex and
Claude below it, with the context of the job from GetContext and the copies of the pull requests from GetPR.
The first message comes from Prompts\PR review.md. Without a review task, the action of the result is a review on
GitHub: an approval, a request of changes, or questions in comments, which the agents do only after you confirm it.
ReviewPR does not take or change an ediProd task. AspectReview -Help describes the tab, the folder of the review, and
the settings.

A [[command]] table of ~\ediProd.toml can start ReviewPR from the menus of board and GetWIs for a work item. ReviewPR
then asks only for the pull requests:
  [[command]]
  name = "Review a pull request"
  run = "ReviewPR"
  for = "WI"
  args = ["-WorkItem", "{JobNumber}"]
  key = ["p", "з"]

Without a console for the questions, such as with redirected input, ReviewPR asks nothing: give the pull requests. It
then takes the job number in the pull requests as the work item, or no work item.

Exit codes:
  0    AspectReview opened the tab, or wrote the links in another console.
  1    A value is not valid, a question had no answer, or AspectReview could not open the tab. AspectReview can also
       stop, such as with -Continue when another tab runs the same review.
  130  Ctrl+C stopped ReviewPR.

.PARAMETER PullRequest
The links of the pull requests, such as https://github.com/WiseTechGlobal/CargoWise/pull/123. Give one or more,
separated with commas or spaces.

.PARAMETER WorkItem
The work item of the pull requests: its number, its key, or its ediProd link; or the number of an incident (CS) or a
project (PRJ).

.PARAMETER NoWorkItem
Reviews the pull requests without a work item, and does not ask for one.

.PARAMETER Continue
Continues an earlier review of the pull requests without the question, as AspectReview -Continue does.

.PARAMETER Fresh
Starts a new review of the pull requests, without the sessions of an earlier review, as AspectReview -Fresh does.

.PARAMETER Deep
Starts a deep review, as AspectReview -Deep does: Claude runs with the model fable and the effort xhigh.

.PARAMETER ConfigFile
The settings file of AspectReview. Default: ~\ediProd.toml.

.PARAMETER NoLogin
Does not start EdiLogin when ediProd does not accept the sign-in of the edi CLI.

.PARAMETER Help
Shows this help.

.EXAMPLE
ReviewPR
Asks for the pull requests and the work item, and opens the tab.

.EXAMPLE
ReviewPR https://github.com/WiseTechGlobal/CargoWise/pull/123 -WorkItem WI01234567
Opens the tab for the pull request and the work item.
#>

#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0, ValueFromRemainingArguments)]
	[string[]]$PullRequest,
	[string]$WorkItem,
	[switch]$NoWorkItem,
	[switch]$Continue,
	[switch]$Fresh,
	[switch]$Deep,
	[string]$ConfigFile = (Join-Path $HOME 'ediProd.toml'),
	[switch]$NoLogin,
	[Alias('h')]
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
# Typed in pwsh, ReviewPR runs in the session of the user, whose profile can change this; it expects the default.
Set-StrictMode -Off
. (Join-Path $PSScriptRoot 'Common\common.ps1')

trap {
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 130 }
	Write-ErrorLine ("ReviewPR: $($_.Exception.Message)")
	exit 1
}

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	return
}

# The pull requests of texts, each once: the parts of ConvertTo-GitHubPullRequest. Throws for a text that is not the link
# of a pull request.
function ConvertTo-PullRequests {
	param([string[]]$Values)
	$list = [System.Collections.Generic.List[object]]::new()
	foreach ($value in @($Values | ForEach-Object { $_ -split '[,\s]+' } | Where-Object { $_ })) {
		$link = ConvertTo-GitHubPullRequest $value
		if (-not $link) { throw "'$value' is not the link of a pull request on GitHub, such as https://github.com/WiseTechGlobal/CargoWise/pull/123." }
		if (-not @($list | Where-Object Url -EQ $link.Url).Count) { $list.Add($link) }
	}
	$list
}

# Asks for the pull requests until the answer is valid. An empty answer throws.
function Read-PullRequestAnswer {
	while ($true) {
		$answer = Read-AgentAnswer 'Pull requests (links, separated with commas)'
		if (-not $answer) { throw 'ReviewPR needs the link of a pull request.' }
		try {
			$found = @(ConvertTo-PullRequests $answer)
			if ($found.Count) { return $found }
		} catch {
			Write-AgentNotice $_.Exception.Message
		}
	}
}

# The work item of a text: Number and Title, as ediProd gives them. An incident or a project keeps its number. When
# ediProd cannot answer, a work item number stays without a check; a key or a link needs the answer. A text that is no
# job, and a work item that ediProd does not have, throw.
function Resolve-WorkItem {
	param([string]$Value)
	$text = ([string]$Value).Trim()
	if ($text -match '^(?:CS|PRJ)\d{5,}$') { return [pscustomobject]@{ Number = $text.ToUpperInvariant(); Title = $null } }
	$isNumber = $text -match '^WI\d{5,}$'
	if (-not $isNumber -and $text -notmatch "^(?:https?://\S*?/WorkItem/)?$paveGuidPattern(?:[/?#]\S*)?$") {
		throw "'$Value' is not the number, the key, or the ediProd link of a work item, or the number of an incident (CS) or a project (PRJ)."
	}
	try {
		if (-not $script:session) { $script:session = Open-PaveTaskSession -Command 'ReviewPR' -NoLogin:$NoLogin }
		$found = Get-PaveWorkItem $script:session $text
	} catch {
		if (-not $isNumber) { throw }
		Write-AgentNotice "ReviewPR could not check the work item in ediProd: $($_.Exception.Message)"
		return [pscustomobject]@{ Number = $text.ToUpperInvariant(); Title = $null }
	}
	if (-not $found) { throw "ediProd has no work item $text." }
	$found
}

# Asks for the work item until the answer is valid. Enter takes the Proposed number; - or Enter without a proposal gives
# no work item ($null).
function Read-WorkItemAnswer {
	param([string]$Proposed)
	while ($true) {
		$answer = Read-AgentAnswer "Work item$(if ($Proposed) { " [$Proposed]" }) (a number, a key, or a link; - for none)"
		if (-not $answer) { $answer = $Proposed }
		if (-not $answer -or $answer -eq '-') { return $null }
		try { return Resolve-WorkItem $answer } catch { Write-AgentNotice $_.Exception.Message }
	}
}

# ---- Main ----

if ($NoWorkItem -and $WorkItem) { throw 'Give -WorkItem or -NoWorkItem, not both.' }
if ($Continue -and $Fresh) { throw 'Give -Continue or -Fresh, not both.' }
# The questions need a console: with redirected input, Read-Host would read the input instead.
$canAsk = -not [Console]::IsInputRedirected
$session = $null
try {
	$pullRequests = @(if ($PullRequest) {
		ConvertTo-PullRequests $PullRequest
	} elseif ($canAsk) {
		Read-PullRequestAnswer
	} else {
		throw 'Give the links of the pull requests: ReviewPR has no console for the question.'
	})
	if (-not $pullRequests.Count) { throw 'Give the links of the pull requests.' }

	# The titles and the branches of the pull requests propose the work item.
	$infos = @(foreach ($link in $pullRequests) {
		try {
			$info = Get-GitHubPullRequestInfo $link
			Write-Host "$($link.Url): $($info.Title)$(if ($info.State -eq 'closed') { " ($(if ($info.Merged) { 'merged' } else { 'closed' }))" })" -ForegroundColor DarkGray
			$info
		} catch {
			Write-AgentNotice $_.Exception.Message
		}
	})
	$proposed = (Find-JobNumber @($infos | ForEach-Object Title)) ?? (Find-JobNumber @($infos | ForEach-Object Branch) -IgnoreCase)

	$job = if ($NoWorkItem) {
		$null
	} elseif ($WorkItem) {
		Resolve-WorkItem $WorkItem
	} elseif ($canAsk) {
		Read-WorkItemAnswer $proposed
	} elseif ($proposed) {
		try { Resolve-WorkItem $proposed } catch { Write-AgentNotice $_.Exception.Message; $null }
	}
	Write-Host $(if ($job) { "Work item: $(@($job.Number, $job.Title | Where-Object { $_ }) -join ' ')" } else { 'No work item.' }) -ForegroundColor DarkGray
} finally {
	if ($session) { Close-GlowSession $session }
}

$arguments = @{ PullRequest = [string[]]@($pullRequests | ForEach-Object Url); ConfigFile = $ConfigFile; NoLogin = $NoLogin; Continue = $Continue; Fresh = $Fresh; Deep = $Deep }
if ($job) { $arguments.WorkItem = $job.Number }
& (Join-Path $PSScriptRoot 'AspectReview.ps1') @arguments
exit $LASTEXITCODE
