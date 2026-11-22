# Crikey aspect reviews through the Crikey API, with the Windows sign-in of the user. Used by GetAspectPR and
# GetAspectTaskPR, and by CompleteReview, which sets the status of the files of an aspect review.

$crikeyDefaultUrl = 'https://crikey.wtg.zone'
$crikeyGuidPattern = '[0-9A-Fa-f]{8}-(?:[0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12}'
$crikeyRequestTimeoutSeconds = 120

# The address of a Crikey site as a URI. Throws when the value is not the address of a site.
function Resolve-CrikeyUrl {
	param([string]$CrikeyUrl)
	if ($CrikeyUrl -notmatch '^https?://[^/?#\s]+/?$') { throw "-CrikeyUrl must be the address of the Crikey site, such as $crikeyDefaultUrl." }
	[uri]$CrikeyUrl
}

# The ID of an aspect review, in lower case, and the host of its link (Authority), from its ID or its link. A bare ID has
# no host. Returns $null when the value is neither. The caller compares the host with the Crikey site, which gets the
# Windows sign-in.
function Split-AspectReviewLink {
	param([string]$Value)
	if ($Value -match "^($crikeyGuidPattern)$") { return [pscustomobject]@{ Id = $Matches[1].ToLowerInvariant(); Authority = $null } }
	if ($Value -match "^(https?://[^/?#\s]+)/AspectReview/($crikeyGuidPattern)(?:[/?#]\S*)?$") {
		return [pscustomobject]@{ Id = $Matches[2].ToLowerInvariant(); Authority = ([uri]$Matches[1]).Authority }
	}
	$null
}

function New-CrikeyClient {
	$handler = [System.Net.Http.HttpClientHandler]::new()
	$handler.UseDefaultCredentials = $true
	# A redirect could take the Windows sign-in to another host, so a redirect fails instead.
	$handler.AllowAutoRedirect = $false
	$client = [System.Net.Http.HttpClient]::new($handler)
	$client.Timeout = [timespan]::FromSeconds($crikeyRequestTimeoutSeconds)
	$client
}

function Send-AspectReviewRequest {
	param([System.Net.Http.HttpClient]$Client, [uri]$Crikey, [string]$Id)
	$Client.GetAsync("$($Crikey.GetLeftPart([UriPartial]::Authority))/api/aspectreview?aspectReviewPK=$Id")
}

# Returns the status and text of the answer, or the reason why Crikey did not answer.
function Read-CrikeyResponse {
	param([System.Threading.Tasks.Task]$Task)
	# Short waits keep Ctrl+C responsive.
	while (-not $Task.IsCompleted) { Start-Sleep -Milliseconds 100 }
	if ($Task.IsCanceled) { return [pscustomobject]@{ Status = 0; Error = "Crikey did not answer in $crikeyRequestTimeoutSeconds seconds." } }
	if ($Task.IsFaulted) { return [pscustomobject]@{ Status = 0; Error = "Crikey did not answer: $(Get-InnermostMessage $Task.Exception)" } }
	$response = $Task.Result
	try {
		[pscustomobject]@{
			Status = [int]$response.StatusCode
			Text = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
			Location = [string]$response.Headers.Location
			Error = $null
		}
	} finally {
		$response.Dispose()
	}
}

# The reason in an error answer: the title of a problem, or the start of the text.
function Get-CrikeyAnswerReason {
	param([string]$Text)
	try {
		$data = $Text | ConvertFrom-Json
		# Property names are not case-sensitive: this reads title, Title, message, and Message.
		$reason = $data.title ?? $data.message
		if ($reason) { return ConvertTo-PaveText $reason }
	} catch {
		# Not JSON: show the start of the text.
	}
	ConvertTo-PaveText ([string]$Text).Substring(0, [Math]::Min(200, ([string]$Text).Length))
}

# The data of an aspect review, as its page shows it: AspectInfo, and AspectDataPoints, the rows of the Aspect Data grid,
# each with Id, Key (the file), Status (PEN, ACC, or REJ), Comments, and IsCheckedIn. Throws when Crikey does not return it.
function Get-AspectReviewData {
	param([System.Net.Http.HttpClient]$Client, [uri]$Crikey, [string]$Id)
	$response = Read-CrikeyResponse (Send-AspectReviewRequest $Client $Crikey $Id)
	if ($response.Error) { throw $response.Error }
	if ($response.Status -in 401, 403) { throw "Crikey did not accept the Windows sign-in (HTTP $($response.Status))." }
	if ($response.Status -ne 200) {
		$reason = Get-CrikeyAnswerReason $response.Text
		throw "Crikey could not return the aspect review $Id (HTTP $($response.Status))$(if ($reason) { ": $reason" } else { '.' })"
	}
	ConvertFrom-Json -InputObject $response.Text -Depth 64 -DateKind String
}

# Saves the Status and the Comments of rows of the Aspect Data grid, as Save Changes of the page does. Crikey saves all
# rows or none: a row that it cannot change, such as a checked-in row, stops the save. Throws with the problems.
function Save-AspectReviewData {
	param([System.Net.Http.HttpClient]$Client, [uri]$Crikey, [string]$Id, [object[]]$Rows)
	$body = [ordered]@{ AspectReviewPK = $Id; ModifiedData = @($Rows | ForEach-Object { [ordered]@{ AspectDataPK = [string]$_.Id; Comments = $_.Comments; Status = $_.Status } }) }
	$content = [System.Net.Http.StringContent]::new((ConvertTo-Json -InputObject $body -Depth 4 -Compress), [Text.Encoding]::UTF8, 'application/json')
	$response = Read-CrikeyResponse ($Client.PostAsync("$($Crikey.GetLeftPart([UriPartial]::Authority))/api/aspectreview/saveAspectData", $content))
	if ($response.Error) { throw $response.Error }
	if ($response.Status -in 401, 403) { throw "Crikey did not let the Windows sign-in change the aspect review (HTTP $($response.Status)): only a reviewer with the capability of the aspect can." }
	if ($response.Status -ne 200) {
		$reason = Get-CrikeyAnswerReason $response.Text
		throw "Crikey did not save the aspect review $Id (HTTP $($response.Status))$(if ($reason) { ": $reason" } else { '.' })"
	}
	$saved = @(try { ConvertFrom-Json -InputObject $response.Text -Depth 8 } catch { })
	$problems = @($saved | Where-Object { $_.ErrorMessage } | ForEach-Object { "$($_.Id): $($_.ErrorMessage)" })
	if ($problems.Count -or $saved.Count -ne @($Rows).Count) {
		throw "Crikey did not save the aspect review $($Id): $(if ($problems.Count) { $problems -join '; ' } else { "it changed $($saved.Count) of $(@($Rows).Count) rows." })"
	}
}

# The link of a pull request, as Crikey makes it: GitHub uses /pull/, Azure DevOps uses /pullrequest/.
function Get-PullRequestLink {
	param([string]$Repository, [object]$Number)
	$path = if ($Repository -match '^https?://github\.com/') { 'pull' } else { 'pullrequest' }
	"$($Repository.TrimEnd('/'))/$path/$Number"
}

# The record of an aspect review: its link, ID, aspect, pull requests, and the reason when the command finds no pull
# request for it.
# Throws when Crikey does not accept the Windows sign-in, because each other request would fail in the same way.
function ConvertTo-AspectReviewRecord {
	param([uri]$Crikey, [string]$Id, [object]$Response)
	$record = [ordered]@{ aspectReview = "$($Crikey.GetLeftPart([UriPartial]::Authority))/AspectReview/$Id"; id = $Id; aspect = $null; pullRequests = @(); error = $null }
	if ($Response.Error) {
		$record.error = $Response.Error
		return $record
	}
	$status = $Response.Status
	if ($status -in 401, 403) { throw "Crikey did not accept the Windows sign-in (HTTP $status). Run the command in the Windows session of a domain user who can open Crikey." }
	if ($status -eq 404) {
		$record.error = 'Crikey has no aspect review with this ID.'
		return $record
	}
	if ($status -ge 300 -and $status -lt 400) {
		$record.error = "Crikey answered with a redirect (HTTP $status)$(if ($Response.Location) { " to $($Response.Location)" })."
		return $record
	}
	if ($status -ne 200) {
		$reason = Get-CrikeyAnswerReason $Response.Text
		$record.error = "Crikey could not return the aspect review (HTTP $status)$(if ($reason) { ": $reason" } else { '.' })"
		return $record
	}
	try {
		$data = ConvertFrom-Json -InputObject $Response.Text -Depth 64
	} catch {
		$record.error = 'Crikey returned an answer that is not JSON.'
		return $record
	}
	$record.aspect = ConvertTo-PaveText $data.AspectInfo.Name
	$links = @{}
	$record.pullRequests = @(foreach ($pullRequest in @($data.PullRequests | Where-Object { $_ })) {
		$link = [string]$pullRequest.Link
		if ($link -notmatch '^https?://\S+$' -or $links.ContainsKey($link)) { continue }
		$links[$link] = $true
		[ordered]@{ url = $link; title = ConvertTo-PaveText $pullRequest.Title; sourceCommit = ConvertTo-PaveText $pullRequest.UTSourceCommit }
	})
	if ($record.pullRequests.Count -eq 0) {
		$submission = @($data.Header.UserTests | Where-Object { $_.PullRequestId -and $_.TargetRepository } |
			ForEach-Object { Get-PullRequestLink $_.TargetRepository $_.PullRequestId } | Sort-Object -Unique)
		$record.error = if ($submission.Count -eq 0) {
			'The submission of the aspect review has no pull request.'
		} else {
			"The data of the aspect matches no pull request of the submission. The pull requests of the submission: $($submission -join ', ')."
		}
	}
	$record
}
