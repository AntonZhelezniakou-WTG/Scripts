# The third review of AspectReview: Gemini reviews the pull requests of the review alone, without a pane and without the
# exchange, and only reads (Invoke-GeminiRun of Common\Gemini.ps1). The two agents check its findings after their own
# independent results. AspectReviewPrompt.ps1 starts it in a hidden window with the path of a temp JSON request, which
# this script deletes:
#   runFolder    The folder of the review: its run.json, and Prompt_Gemini.md, the prompt.
#   directory    The folder in which agy runs: the folder of the agents.
#   role         The settings of the role review (Get-GeminiRole of Common\AgentQuota.ps1).
#   schemaFile   The JSON schema of the answer: Prompts\Gemini review.schema.json.
# It writes into the folder of the review:
#   Gemini.json         The state, at each change: state (queued, which the builder writes; waiting, for a free slot;
#                       running; and done, failed, or skipped), reason, role, model, minutes (the time of the role),
#                       startedAt, endedAt, seconds, outcome, findings, weights (the findings of each weight), problems
#                       (of the result against the copies of the pull requests, Test-ReviewResultData), usage,
#                       quotaBefore, quotaAfter, and refused. A state of a run that lasts longer than the wait for a
#                       slot and the run can be (Read-ReviewThird) tells that this script stopped without its end.
#   Result_Gemini.json  The result in the form of Common\ReviewResult.ps1, with id G1, G2, ... for each comment, the
#                       outcome that the weights give, and checked: what Gemini checked. It is there before Gemini.json
#                       tells done. The agents name the findings by their IDs (the field gemini of their results).
param(
	[Parameter(Mandatory)]
	[string]$RequestFile
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
$PSNativeCommandUseErrorActionPreference = $false
# The request first, without the modules: a failure of their load is then a state of Gemini.json. Without the request,
# the state queued of the builder gets stale (Read-ReviewThird).
$request = [IO.File]::ReadAllText($RequestFile) | ConvertFrom-Json
Remove-Item -LiteralPath $RequestFile -ErrorAction SilentlyContinue
$folder = [string]$request.runFolder
$role = $request.role
$statusFile = Join-Path $folder 'Gemini.json'
$status = [ordered]@{
	state = 'waiting'; reason = $null; role = [string]$role.Name; model = [string]$role.Model; minutes = [int]$role.Minutes
	startedAt = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture); endedAt = $null; seconds = 0
	outcome = $null; findings = 0; weights = $null; problems = @()
	usage = $null; quotaBefore = $null; quotaAfter = $null; refused = @()
}
try {
	. (Join-Path $PSScriptRoot 'common.ps1')
	. (Join-Path $PSScriptRoot 'ReviewResult.ps1')
} catch {
	$status.state = 'failed'
	$status.reason = "The runner of Gemini could not load the scripts: $($_.Exception.Message)"
	$status.endedAt = $status.startedAt
	try { [IO.File]::WriteAllText($statusFile, (ConvertTo-Json -InputObject $status -Depth 6)) } catch { }
	exit 1
}

# The fields of the schema that the result needs: an answer of agy can be another JSON object.
function Test-GeminiReviewOutput {
	param([object]$Output)
	"$($Output.outcome)" -in 'pass', 'iteration', 'question' -and 'comments' -in @($Output.PSObject.Properties.Name)
}

# Writes Gemini.json, again for some seconds while a reader holds it without the share of a delete.
function Save-Status {
	for ($try = 1; ; $try++) {
		try { Write-AgentFile $statusFile (ConvertTo-Json -InputObject $status -Depth 6); return } catch { if ($try -ge 5) { throw } }
		Start-Sleep -Seconds 1
	}
}

# The pull request of the review that a link of Gemini names: the same link, or the same repository and number; with
# one pull request, that one.
function Resolve-ReviewPullRequest {
	param([string]$Url, [string[]]$Urls)
	if ($Url -in $Urls) { return $Url }
	if ($Url -match 'github\.com/([^/]+)/([^/]+)/pull/(\d+)') {
		$key = "$($Matches[1])/$($Matches[2])/pull/$($Matches[3])"
		$found = @($Urls | Where-Object { $_ -match [regex]::Escape($key) + '$' })
		if ($found.Count -eq 1) { return $found[0] }
	}
	if ($Urls.Count -eq 1) { return $Urls[0] }
	$Url
}

# The result file of the answer of Gemini (see the head of this file). A comment without a file or a line is a comment
# of the pull request; the outcome follows the weights.
function ConvertTo-GeminiReviewResult {
	param([Parameter(Mandatory)][object]$Output, [object]$Run)
	$urls = @($Run.pullRequests | Where-Object { $_ -and $_.url } | ForEach-Object { [string]$_.url })
	$number = 0
	$comments = @(foreach ($comment in @($Output.comments | Where-Object { $_ })) {
		$number++
		$entry = [ordered]@{ id = "G$number"; pullRequest = Resolve-ReviewPullRequest ([string]$comment.pullRequest).Trim() $urls }
		$path = "$($comment.path)".Trim().Replace('\', '/').TrimStart('/')
		$line = Get-ReviewInt $comment.line
		if ($path -and $line -gt 0) {
			$entry.path = $path
			$entry.line = $line
			$start = Get-ReviewInt $comment.startLine
			if ($start -gt 0 -and $start -lt $line) { $entry.startLine = $start }
			if ("$($comment.side)".Trim() -eq 'LEFT') { $entry.side = 'LEFT' }
		}
		$entry.weight = "$($comment.weight)".Trim().ToLowerInvariant()
		$entry.body = "$($comment.body)".Trim()
		$entry
	})
	$weights = @($comments | ForEach-Object { $_.weight })
	[ordered]@{
		outcome = $(if ('required' -in $weights) { 'iteration' } elseif ('question' -in $weights) { 'question' } else { 'pass' })
		reason = "$($Output.reason)".Trim()
		pullRequests = @($Run.pullRequests | Where-Object { $_ -and $_.url } | ForEach-Object { [ordered]@{ url = [string]$_.url; head = [string]$_.head } })
		comments = $comments
		checked = "$($Output.checked)".Trim()
		model = [string]$role.Model
	}
}

try {
	Save-Status
	$reviewRun = Read-ReviewRun $folder
	if (-not $reviewRun) { throw "$folder has no run.json." }
	$prompt = [IO.File]::ReadAllText((Join-Path $folder 'Prompt_Gemini.md'))
	$answerCheck = {
		param($Output)
		if (-not (Test-GeminiReviewOutput $Output)) {
			"Gemini gave an answer without outcome or comments: $((ConvertTo-Json -InputObject $Output -Depth 3 -Compress) -replace '^(.{120}).+$', '$1…')"
		}
	}
	$run = Invoke-GeminiRun -Role $role -Prompt $prompt -SchemaFile ([string]$request.schemaFile) -Directory ([string]$request.directory) -Folder $folder -Check $answerCheck -OnState {
		param($State)
		$status.state = $State
		Save-Status
	}
	$status.seconds = $run.Seconds
	$status.usage = $run.Usage
	$status.quotaBefore = $run.QuotaBefore
	$status.quotaAfter = $run.QuotaAfter
	$status.refused = @($run.Refused)
	if ($run.State -eq 'done') {
		$result = ConvertTo-GeminiReviewResult $run.Output $reviewRun
		Write-AgentFile (Get-ReviewResultPath $folder 'Gemini') (ConvertTo-Json -InputObject $result -Depth 6)
		$check = Read-ReviewResult $folder 'Gemini' $reviewRun
		$status.outcome = $result.outcome
		$status.findings = @($result.comments).Count
		$status.weights = [ordered]@{}
		foreach ($weight in $reviewWeights) { $status.weights[$weight] = @($result.comments | Where-Object { $_.weight -eq $weight }).Count }
		$status.problems = @($check.Problems)
	}
	$status.reason = $run.Reason
	$status.state = $run.State
} catch {
	$status.state = 'failed'
	$status.reason = $_.Exception.Message
} finally {
	$status.endedAt = Get-AgentNow
	try { Save-Status } catch { }
}
