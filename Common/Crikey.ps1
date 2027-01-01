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

# The client for the requests to Crikey, with the Windows sign-in of the user. In WSL, pwsh.exe of Windows sends them
# (Common\CrikeyBridge.ps1): a program of Linux does not have this sign-in.
function New-CrikeyClient {
	if ($IsLinux) {
		$handler = New-CrikeyBridgeHandler
	} else {
		$handler = [System.Net.Http.HttpClientHandler]::new()
		$handler.UseDefaultCredentials = $true
		# A redirect could take the Windows sign-in to another host, so a redirect fails instead.
		$handler.AllowAutoRedirect = $false
	}
	$client = [System.Net.Http.HttpClient]::new($handler)
	$client.Timeout = [timespan]::FromSeconds($crikeyRequestTimeoutSeconds)
	$client
}

function New-CrikeyBridgeHandler {
	$program = Get-WindowsPwsh
	if (-not $program) { throw 'pwsh.exe of Windows is not on PATH: it sends the requests to Crikey with the Windows sign-in.' }
	if (-not ('CrikeyBridgeHandler' -as [type])) { Add-Type -TypeDefinition ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'CrikeyBridge.linux.cs'))) }
	[CrikeyBridgeHandler]::new($program, @('-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', (ConvertTo-WindowsPath (Join-Path $PSScriptRoot 'CrikeyBridge.ps1'))))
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

# A repository and a path in it, in a form to compare: lower case, without .git, and without slashes at the ends. The
# root of a repository has an empty path.
function ConvertTo-CrikeyTarget {
	param([string]$Address, [string]$Folder)
	[pscustomobject]@{
		Repository = (("$Address".Trim().TrimEnd('/')) -replace '\.git$', '').ToLowerInvariant()
		Path = "$Folder".Trim().Replace('\', '/').Trim('/').ToLowerInvariant()
	}
}

# The pull requests of the submission for an aspect whose data Crikey matched with no pull request, such as an aspect
# whose rows still have the target of another repository. Target is the target of the aspect, such as
# https://github.com/WiseTechGlobal/CargoWise.Database?path=CargoWise.DbUpgrader: a repository, and a path in it unless
# the target is its root. Returns { Source; PullRequests }, or $null when the submission has no pull request. Source:
#   target      The builds of the submission with the repository and the path of the target have these pull requests. For
#               a target without a path, they are all builds of its repository.
#   repository  No such build has a pull request: the builds of the repository of the target have them. A build of the
#               root of the repository is not a build of a target with a path.
#   submission  The repository of the target has no pull request, or the aspect has no target: all pull requests of the
#               submission.
# A pull request has the title of the submission, which is the title of the build in Crikey.
function Find-SubmissionPullRequests {
	param([object[]]$Builds, [string]$Target)
	$withPullRequest = @($Builds | Where-Object { $_ -and $_.PullRequestId -and $_.TargetRepository })
	if (-not $withPullRequest.Count) { return $null }
	$chosen = $withPullRequest
	$source = 'submission'
	$address, $folder = "$Target".Trim() -split '\?path=', 2
	if ($address) {
		$wanted = ConvertTo-CrikeyTarget $address ([uri]::UnescapeDataString("$folder"))
		$inRepository = @($withPullRequest | Where-Object { (ConvertTo-CrikeyTarget $_.TargetRepository).Repository -eq $wanted.Repository })
		# A target without a path is the repository: each build of the repository is a build of the target.
		$atTarget = @(if ($wanted.Path) { $inRepository | Where-Object { (ConvertTo-CrikeyTarget $_.TargetRepository $_.Path).Path -eq $wanted.Path } } else { $inRepository })
		if ($atTarget.Count) {
			$chosen = $atTarget
			$source = 'target'
		} elseif ($inRepository.Count) {
			$chosen = $inRepository
			$source = 'repository'
		}
	}
	$links = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
	$pullRequests = @(foreach ($build in $chosen) {
		$link = Get-PullRequestLink ("$($build.TargetRepository)".Trim().TrimEnd('/') -replace '\.git$', '') $build.PullRequestId
		if ($link -notmatch '^https?://\S+$' -or -not $links.Add($link)) { continue }
		[ordered]@{ url = $link; title = ConvertTo-PaveText $build.Title; sourceCommit = ConvertTo-PaveText $build.SourceCommit }
	})
	if (-not $pullRequests.Count) { return $null }
	[pscustomobject]@{ Source = $source; PullRequests = $pullRequests }
}

# The warning of a record whose pull requests come from the submission, not from the data of the aspect.
function Get-PullRequestSourceWarning {
	param([string]$Source, [string]$Target, [int]$Count)
	$several = $Count -gt 1
	$start = 'Crikey matched the data of the aspect with no pull request'
	switch ($Source) {
		'target' { "$start. The pull request$(if ($several) { 's come' } else { ' comes' }) from the submission: $(if ($several) { 'they are those' } else { 'it is that' }) of the target of the aspect, $Target." }
		'repository' { "$start, and the target of the aspect, $Target, has no pull request in the submission. The pull request$(if ($several) { 's come' } else { ' comes' }) from the submission: $(if ($several) { 'they are those' } else { 'it is that' }) of the repository of the target." }
		'submission' {
			$reason = if ($Target) { "the repository of the target of the aspect, $Target, has no pull request in the submission" } else { 'the aspect has no target' }
			"$start, and $reason. The pull request$(if ($several) { 's are all the pull requests' } else { ' is the only pull request' }) of the submission."
		}
	}
}

# The record of an aspect review: its link, ID, aspect, target, pull requests, files, and the reason when the command
# finds no pull request for it.
#   pullRequestSource  crikey: Crikey gave the pull requests for the data of the aspect. target, repository, or
#                      submission: Crikey gave none, and they come from the submission (Find-SubmissionPullRequests);
#                      then warning tells it.
#   files              The rows of the grid Aspect Data: path (the key of the row, a file from the root of the
#                      repository of the target), status (PEN, ACC, or REJ), and checkedIn.
# Throws when Crikey does not accept the Windows sign-in, because each other request would fail in the same way.
function ConvertTo-AspectReviewRecord {
	param([uri]$Crikey, [string]$Id, [object]$Response)
	$record = [ordered]@{
		aspectReview = "$($Crikey.GetLeftPart([UriPartial]::Authority))/AspectReview/$Id"; id = $Id; aspect = $null; target = $null
		pullRequests = @(); pullRequestSource = $null; warning = $null; files = @(); error = $null
	}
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
	$record.target = ConvertTo-PaveText $data.AspectInfo.Target
	$record.files = @(foreach ($row in @($data.AspectDataPoints | Where-Object { $_ -and $_.Key })) {
		[ordered]@{ path = ConvertTo-PaveText $row.Key; status = ConvertTo-PaveText $row.Status; checkedIn = [bool]$row.IsCheckedIn }
	})
	$links = @{}
	$record.pullRequests = @(foreach ($pullRequest in @($data.PullRequests | Where-Object { $_ })) {
		$link = [string]$pullRequest.Link
		if ($link -notmatch '^https?://\S+$' -or $links.ContainsKey($link)) { continue }
		$links[$link] = $true
		[ordered]@{ url = $link; title = ConvertTo-PaveText $pullRequest.Title; sourceCommit = ConvertTo-PaveText $pullRequest.UTSourceCommit }
	})
	if ($record.pullRequests.Count) {
		$record.pullRequestSource = 'crikey'
		return $record
	}
	$found = Find-SubmissionPullRequests @($data.Header.UserTests) $record.target
	if (-not $found) {
		$record.error = 'The submission of the aspect review has no pull request.'
		return $record
	}
	$record.pullRequests = @($found.PullRequests)
	$record.pullRequestSource = $found.Source
	$record.warning = Get-PullRequestSourceWarning $found.Source $record.target $found.PullRequests.Count
	$record
}

# ---- Check-ins ----
# Patchback reads the check-ins of a work item on master, the pull requests and the commits of a check-in, and the release
# branches of a repository. These requests only read Crikey.

# The data of a GET request to Crikey, such as api/testresults?pk=<id>. What names the data in errors. Throws when Crikey
# does not return it.
function Get-CrikeyData {
	param([System.Net.Http.HttpClient]$Client, [uri]$Crikey, [string]$PathAndQuery, [string]$What)
	$response = Read-CrikeyResponse ($Client.GetAsync("$($Crikey.GetLeftPart([UriPartial]::Authority))/$PathAndQuery"))
	if ($response.Error) { throw $response.Error }
	if ($response.Status -in 401, 403) { throw "Crikey did not accept the Windows sign-in (HTTP $($response.Status))." }
	if ($response.Status -ne 200) {
		$reason = Get-CrikeyAnswerReason $response.Text
		throw "Crikey could not return $What (HTTP $($response.Status))$(if ($reason) { ": $reason" } else { '.' })"
	}
	try {
		ConvertFrom-Json -InputObject $response.Text -Depth 64 -DateKind String
	} catch {
		throw "Crikey returned $What in a form that is not JSON."
	}
}

# The name of a GitHub repository, such as WiseTechGlobal/CargoWise, from its address in Crikey. Another address comes
# back without .git.
function ConvertTo-CrikeyRepositoryName {
	param([string]$Url)
	$text = "$Url".Trim() -replace '\.git$', ''
	if ($text -match '^https?://github\.com/([A-Za-z0-9-]+/[A-Za-z0-9._-]+)/?$') { $Matches[1] } else { $text }
}

# The check-ins of a work item on master, the earliest first: HeaderId (the key of the test results), ProcessTask (the
# ediProd task of the check-in, a CH0 or CHK task), Finished, Title, TestResults (the link), and PullRequests, each with
# Repository and Number. Crikey gives one build for each target of a check-in: the search has the form that QuickGetLatest
# uses, and other forms of it return nothing.
function Get-CrikeyCheckIns {
	param([System.Net.Http.HttpClient]$Client, [uri]$Crikey, [string]$WorkItem)
	if ($WorkItem -notmatch '^WI\d{5,}\z') { throw "'$WorkItem' is not the number of a work item." }
	$query = [uri]::EscapeDataString("WorkItemNumber:$WorkItem && Type:SCH && Status:Checked In")
	$data = @(Get-CrikeyData $Client $Crikey "api/lucene/search?query=$query&branch=master" "the check-ins of $WorkItem")
	$builds = @($data[0].ProcessedBuilds | Where-Object { $_ -and $_.HeaderId -match "^$crikeyGuidPattern$" })
	$site = $Crikey.GetLeftPart([UriPartial]::Authority)
	$checkIns = @(foreach ($group in @($builds | Group-Object { ([string]$_.HeaderId).ToLowerInvariant() })) {
		$first = $group.Group[0]
		$seen = @{}
		$pullRequests = @(foreach ($build in @($group.Group | Where-Object { $_.PullRequestId -and $_.TargetRepository })) {
			$repository = ConvertTo-CrikeyRepositoryName $build.TargetRepository
			$key = "$repository#$($build.PullRequestId)"
			if ($seen.ContainsKey($key)) { continue }
			$seen[$key] = $true
			[pscustomobject]@{ Repository = $repository; Number = [int]$build.PullRequestId }
		})
		[pscustomobject]@{
			HeaderId = $group.Name
			ProcessTask = ([string]$first.HeaderProcessTask).ToLowerInvariant()
			Finished = [string]($first.HeaderProcessingFinishedUtc ?? $first.HeaderProcessingFinished)
			Title = ConvertTo-PaveText $first.Title
			TestResults = "$site/TestResults/$($group.Name)"
			PullRequests = $pullRequests
		}
	})
	@($checkIns | Sort-Object Finished, HeaderId)
}

# The repositories of a check-in, from its test results: Repository (such as WiseTechGlobal/CargoWise), Url, PullRequest
# (the number), and Commit (the commit of the check-in on master, the squash commit of the pull request). Throws when
# Crikey has no check-in with this key.
function Get-CrikeyCheckInRepositories {
	param([System.Net.Http.HttpClient]$Client, [uri]$Crikey, [string]$HeaderId)
	if ($HeaderId -notmatch "^$crikeyGuidPattern$") { throw "'$HeaderId' is not the key of a check-in." }
	$data = @(Get-CrikeyData $Client $Crikey "api/testresults?pk=$($HeaderId.ToLowerInvariant())" "the check-in $HeaderId")
	$tests = @($data[0].UserTests | Where-Object { $_ -and $_.PullRequestId -and $_.TargetRepository })
	@(foreach ($group in @($tests | Group-Object { ConvertTo-CrikeyRepositoryName $_.TargetRepository })) {
		$first = $group.Group[0]
		[pscustomobject]@{
			Repository = $group.Name
			Url = "$($first.TargetRepository)".Trim() -replace '\.git$', ''
			PullRequest = [int]$first.PullRequestId
			Commit = ([string]$first.Commit).Trim().ToLowerInvariant()
		}
	})
}

# The release branches of a repository: Name (the branch, such as releases/CW20261029) and Ring (DPR, STD, GP1, or GP2).
# A ring moves to another branch at each promotion: take the branch of a ring only from here.
function Get-CrikeyReleaseBranches {
	param([System.Net.Http.HttpClient]$Client, [uri]$Crikey, [string]$RepositoryUrl)
	$data = @(Get-CrikeyData $Client $Crikey "api/Branches/ReleaseBranchesForGitRepository?repositoryUrl=$([uri]::EscapeDataString($RepositoryUrl))" "the release branches of $RepositoryUrl")
	@($data | Where-Object { $_ -and $_.name } | ForEach-Object { [pscustomobject]@{ Name = [string]$_.name; Ring = ([string]$_.description).Trim().ToUpperInvariant() } })
}
