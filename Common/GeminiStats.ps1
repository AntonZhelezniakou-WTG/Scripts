# The use of the Gemini runs of the scripts (Common\Gemini.ps1), for the choice of their roles, models, and limits of
# the quota: the runs of %LOCALAPPDATA%\Scripts\Gemini\runs.jsonl since -Days days, by role and model, and for the
# third reviews of AspectReview (role review) also how many of the findings of Gemini the agents took.
#
#   pwsh -NoProfile -File Common\GeminiStats.ps1 [-Days 30] [-Json]
#
# For each role and model: the runs, done, failed, and skipped (with the reasons of the skips and the failures, the
# most frequent first), the minutes of a done run (median and longest), the tokens of a done run (median), and the part
# of each window of the quota that a done run used (median). For the third reviews: the reviews with findings, the
# findings by weight, and for each agent the findings that it checked and took (the field gemini of its result), and
# the findings that both took. -Json gives the same as JSON.
param(
	[int]$Days = 30,
	[switch]$Json
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
. (Join-Path $PSScriptRoot 'Gemini.ps1')
. (Join-Path $PSScriptRoot 'ReviewResult.ps1')

function Get-Median {
	param([double[]]$Values)
	$sorted = @($Values | Sort-Object)
	if (-not $sorted.Count) { return $null }
	$middle = [int][Math]::Floor($sorted.Count / 2)
	if ($sorted.Count % 2) { $sorted[$middle] } else { ($sorted[$middle - 1] + $sorted[$middle]) / 2 }
}

# The reason without its numbers and times, so that the same reason counts once: "no quota of Gemini: 5-hour".
function Get-ReasonKey {
	param([string]$Reason)
	if (-not $Reason) { return '(no reason)' }
	$text = ($Reason -replace '\d+(\.\d+)?%?', '#' -replace '\s+', ' ').Trim()
	if ($text.Length -gt 100) { $text = $text.Substring(0, 100) + '…' }
	$text
}

$since = [datetime]::UtcNow.AddDays(-[Math]::Max(1, $Days))
$log = Join-Path (Get-GeminiFolder) 'runs.jsonl'
$runs = @(if (Test-Path -LiteralPath $log) {
	foreach ($line in [IO.File]::ReadAllLines($log)) {
		if (-not $line.Trim()) { continue }
		$entry = try { $line | ConvertFrom-Json -DateKind Utc } catch { continue }
		if ($entry.at -is [datetime] -and $entry.at.ToUniversalTime() -ge $since) { $entry }
	}
})

$roles = @(foreach ($group in @($runs | Group-Object { "$($_.role)|$($_.model)" } | Sort-Object Name)) {
	$items = @($group.Group)
	$done = @($items | Where-Object { $_.state -eq 'done' })
	$used = [ordered]@{}
	foreach ($window in '5h', 'weekly') {
		$parts = @(foreach ($item in $done) {
			$before = $item.quotaBefore.$window
			$after = $item.quotaAfter.$window
			# A window that filled again during the run tells nothing.
			if ($null -ne $before -and $null -ne $after -and [double]$after -le [double]$before) { [double]$before - [double]$after }
		})
		$used[$window] = if ($parts.Count) { [Math]::Round((Get-Median $parts) * 100, 1) }
	}
	[ordered]@{
		role = $items[0].role
		model = $items[0].model
		runs = $items.Count
		done = $done.Count
		failed = @($items | Where-Object { $_.state -eq 'failed' }).Count
		skipped = @($items | Where-Object { $_.state -eq 'skipped' }).Count
		reasons = @($items | Where-Object { $_.state -ne 'done' } | Group-Object { "$($_.state): $(Get-ReasonKey $_.reason)" } | Sort-Object Count -Descending | ForEach-Object { [ordered]@{ reason = $_.Name; count = $_.Count } })
		medianMinutes = $(if ($done.Count) { [Math]::Round((Get-Median @($done | ForEach-Object { [double]$_.seconds })) / 60, 1) })
		longestMinutes = $(if ($done.Count) { [Math]::Round((@($done | ForEach-Object { [double]$_.seconds }) | Measure-Object -Maximum).Maximum / 60, 1) })
		medianTokens = $(if ($done.Count) { [long](Get-Median @($done | ForEach-Object { [double]$_.usage.total })) })
		medianQuotaPercent = $used
		refused = @($items | ForEach-Object { @($_.refused) } | Where-Object { $_ } | Group-Object | Sort-Object Count -Descending | ForEach-Object { [ordered]@{ tool = $_.Name; count = $_.Count } })
	}
})

# The third reviews: the folders of the done runs of the role review.
$reviews = [ordered]@{ reviews = 0; withFindings = 0; findings = [ordered]@{ required = 0; optional = 0; question = 0 }; agents = [ordered]@{}; takenByBoth = 0; checkedByBoth = 0 }
foreach ($agent in $reviewAgents) { $reviews.agents[$agent] = [ordered]@{ checked = 0; taken = 0 } }
foreach ($folder in @($runs | Where-Object { $_.role -eq 'review' -and $_.state -eq 'done' -and $_.folder } | ForEach-Object { [string]$_.folder } | Select-Object -Unique)) {
	if (-not (Test-Path -LiteralPath $folder -PathType Container)) { continue }
	$third = Read-ReviewThird $folder
	if ($third.State -ne 'done' -or -not $third.Result.Exists) { continue }
	$reviews.reviews++
	$findings = @($third.Findings)
	if (-not $findings.Count) { continue }
	$reviews.withFindings++
	foreach ($finding in $findings) { if ($reviews.findings.Contains([string]$finding.weight)) { $reviews.findings[[string]$finding.weight]++ } }
	$answers = @{}
	foreach ($agent in $reviewAgents) {
		$result = Read-ReviewResult $folder $agent
		$answer = if ($result.Exists) { Get-ReviewThirdAnswer $result.Data }
		if (-not $answer) { continue }
		$answers[$agent] = $answer
		$reviews.agents[$agent].checked += @($findings | Where-Object { [string]$_.id -in $answer.Accepted -or [string]$_.id -in $answer.Rejected }).Count
		$reviews.agents[$agent].taken += @($findings | Where-Object { [string]$_.id -in $answer.Accepted }).Count
	}
	if ($answers.Count -eq $reviewAgents.Count) {
		$reviews.checkedByBoth += $findings.Count
		$reviews.takenByBoth += @($findings | Where-Object { $id = [string]$_.id; -not @($answers.Values | Where-Object { $id -notin $_.Accepted }).Count }).Count
	}
}

$stats = [ordered]@{ days = $Days; log = $log; roles = $roles; thirdReviews = $reviews }
if ($Json) { ConvertTo-Json -InputObject $stats -Depth 6; exit 0 }

Write-Host "Gemini runs of the last $Days days ($log)"
if (-not $roles.Count) { Write-Host '  No runs.' }
foreach ($role in $roles) {
	Write-Host ''
	Write-Host "$($role.role) · $($role.model): $($role.runs) runs, $($role.done) done, $($role.failed) failed, $($role.skipped) skipped" -ForegroundColor Cyan
	if ($role.done) {
		$quota = @(foreach ($window in '5h', 'weekly') { if ($null -ne $role.medianQuotaPercent[$window]) { "$window $($role.medianQuotaPercent[$window])%" } })
		Write-Host "  A done run: $($role.medianMinutes) min (longest $($role.longestMinutes)), $($role.medianTokens) tokens$(if ($quota.Count) { ", quota $($quota -join ', ')" }) (medians)"
	}
	foreach ($reason in $role.reasons) { Write-Host "  $($reason.count) × $($reason.reason)" -ForegroundColor DarkGray }
	if ($role.refused.Count) { Write-Host "  Refused tools: $(@($role.refused | ForEach-Object { "$($_.tool) $($_.count)" }) -join ', ')" -ForegroundColor DarkGray }
}
if ($reviews.reviews) {
	$total = $reviews.findings.required + $reviews.findings.optional + $reviews.findings.question
	Write-Host ''
	Write-Host "Third reviews: $($reviews.reviews) done, $($reviews.withFindings) with findings; $total findings ($($reviews.findings.required) required, $($reviews.findings.optional) optional, $($reviews.findings.question) question)" -ForegroundColor Cyan
	foreach ($agent in $reviews.agents.Keys) {
		$item = $reviews.agents[$agent]
		Write-Host "  $agent checked $($item.checked) and took $($item.taken)"
	}
	if ($reviews.checkedByBoth) { Write-Host "  Both checked $($reviews.checkedByBoth) and both took $($reviews.takenByBoth)" }
}
