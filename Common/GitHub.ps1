# GitHub reviews of pull requests, with the GitHub CLI (gh) and its account. CompleteReview approves the pull requests
# of a passed review task; an iteration requests no changes, as another reviewer can take its review task. FinishReview
# approves or requests changes on the pull requests of a review without a task.

$gitHubPullRequestPattern = '^https://github\.com/([A-Za-z0-9-]+)/([A-Za-z0-9._-]+)/pull/(\d{1,9})(?:[/?#]\S*)?$'

# Runs "gh api" with the arguments. Returns the parsed JSON, or $null for an empty answer. A problem throws with the
# message of gh. With PartialData, a GraphQL answer with errors, such as for one pull request that GitHub does not find
# among others, gives its data (gh then ends with exit code 1): the fields that failed are null. TimeoutSeconds stops a
# request that GitHub does not answer in time.
function Invoke-GitHubApi {
	param([string[]]$Arguments, [string]$What, [switch]$PartialData, [ValidateRange(1, 600)][int]$TimeoutSeconds = 60)
	$gh = Find-Program 'gh'
	if (-not $gh) { throw 'The GitHub CLI (gh) is not on PATH: winget install --id GitHub.cli' }
	$result = Invoke-Native $gh (@('api') + $Arguments) -TimeoutSeconds $TimeoutSeconds
	$text = [Text.Encoding]::UTF8.GetString($result.Bytes).Trim()
	if ($result.Code) {
		if ($PartialData -and $result.Code -ne -1 -and $text) {
			$answer = try { ConvertFrom-Json -InputObject $text -NoEnumerate -DateKind String } catch { $null }
			if ($null -ne $answer.data) { return $answer }
		}
		$message = ($result.Error -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 1)
		throw "GitHub did not $What$(if ($message) { ": $message" } else { '.' })"
	}
	if ($text) { ConvertFrom-Json -InputObject $text -NoEnumerate -DateKind String }
}

# The parts of the link of a pull request: Url (without the rest of the link, such as /files), Owner, Repository, and
# Number. $null when the text is not the link of a pull request on GitHub.
function ConvertTo-GitHubPullRequest {
	param([string]$Link)
	if ($Link.Trim() -notmatch $gitHubPullRequestPattern) { return $null }
	[pscustomobject]@{ Url = "https://github.com/$($Matches[1])/$($Matches[2])/pull/$($Matches[3])"; Owner = $Matches[1]; Repository = $Matches[2]; Number = [int]$Matches[3] }
}

# The pull requests in a text, such as the notes of an ediProd task, each once, in the order of the text, as { url;
# repository; number }. The url has no rest of the link, such as /files. GetReviewTaskPR and Impl read the notes with it.
function Get-PullRequestLinks {
	param([string]$Text)
	$seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
	foreach ($match in [regex]::Matches($Text, '(?i)\bhttps?://(?:www\.)?github\.com/([A-Za-z0-9-]+)/([A-Za-z0-9._-]+)/pull/(\d{1,9})(?!\d)')) {
		$repository = $match.Groups[2].Value
		$number = [int]$match.Groups[3].Value
		$url = "https://github.com/$($match.Groups[1].Value)/$repository/pull/$number"
		if ($seen.Add($url)) { [ordered]@{ url = $url; repository = $repository; number = $number } }
	}
}

# The title, the head branch, the head commit, and the base branch of a pull request of ConvertTo-GitHubPullRequest, from
# GitHub. A problem throws with the message of gh.
function Get-GitHubPullRequestInfo {
	param([object]$PullRequest)
	$data = Invoke-GitHubApi @("repos/$($PullRequest.Owner)/$($PullRequest.Repository)/pulls/$($PullRequest.Number)") "return the pull request $($PullRequest.Url)"
	[pscustomobject]@{ Title = ConvertTo-PaveText $data.title; Branch = [string]$data.head.ref; Head = [string]$data.head.sha; BaseBranch = [string]$data.base.ref; State = [string]$data.state; Merged = [bool]$data.merged; Author = [string]$data.user.login }
}

# The first job number in the texts, such as the titles or the branches of pull requests: WI01118777, CS01234567, or
# PRJ12345, also in brackets, after a prefix, or before an underscore, such as "[WI01118777] Name", "Fix: WI01118777 Name",
# or "WI01118777_Name". With IgnoreCase, a number in small letters counts too, as in the name of a branch.
function Find-JobNumber {
	param([string[]]$Texts, [switch]$IgnoreCase)
	foreach ($text in $Texts) {
		$options = if ($IgnoreCase) { 'IgnoreCase' } else { 'None' }
		$match = [regex]::Match([string]$text, '(?<![A-Za-z0-9])(?:WI|CS|PRJ)\d{5,}(?!\d)', $options)
		if ($match.Success) { return $match.Value.ToUpperInvariant() }
	}
	$null
}

# The login of the account of gh.
function Get-GitHubLogin {
	$user = Invoke-GitHubApi @('user') 'return the account of the GitHub CLI'
	if (-not $user.login) { throw 'GitHub did not return the account of the GitHub CLI.' }
	[string]$user.login
}

# The plan of the review of a pull request: the review state that the account of gh gives it (APPROVED,
# CHANGES_REQUESTED, or COMMENTED for a review of comments, which the author can give too). Adds Head (the head commit),
# Author, Skip (the last review of the account has this state at the head), and Problem (why the review cannot be
# submitted, or $null) to the parts of the pull request.
function Get-GitHubReviewPlan {
	param([object]$PullRequest, [string]$Login, [ValidateSet('APPROVED', 'CHANGES_REQUESTED', 'COMMENTED')][string]$State)
	$path = "repos/$($PullRequest.Owner)/$($PullRequest.Repository)/pulls/$($PullRequest.Number)"
	$data = Invoke-GitHubApi @($path) "return the pull request $($PullRequest.Url)"
	$pages = Invoke-GitHubApi @('--paginate', '--slurp', "$path/reviews?per_page=100") "return the reviews of $($PullRequest.Url)"
	$mine = @($pages | ForEach-Object { $_ } | Where-Object { [string]$_.user.login -eq $Login })
	$last = $mine | Where-Object { $_.state -in 'APPROVED', 'CHANGES_REQUESTED', 'DISMISSED' } | Select-Object -Last 1
	$head = [string]$data.head.sha
	$author = [string]$data.user.login
	$problem = if ($data.merged) { 'it is merged' } elseif ($data.state -ne 'open') { 'it is closed' } elseif ($author -eq $Login -and $State -ne 'COMMENTED') {
		'you are its author, and GitHub does not let the author approve a pull request or request changes'
	} elseif (@($mine | Where-Object { $_.state -eq 'PENDING' }).Count) { 'you have a pending review of it: submit or delete that review on GitHub first' }
	$PullRequest | Select-Object *, @{ n = 'Head'; e = { $head } }, @{ n = 'Author'; e = { $author } },
		@{ n = 'Skip'; e = { [bool]($last -and $last.state -eq $State -and [string]$last.commit_id -eq $head) } }, @{ n = 'Problem'; e = { $problem } }
}

# Submits the review of a pull request at the head commit of its plan: an approval, or a request of changes.
function Submit-GitHubReview {
	param([object]$Plan, [ValidateSet('APPROVED', 'CHANGES_REQUESTED')][string]$State, [string]$Body)
	$event = if ($State -eq 'APPROVED') { 'APPROVE' } else { 'REQUEST_CHANGES' }
	$arguments = @('-X', 'POST', "repos/$($Plan.Owner)/$($Plan.Repository)/pulls/$($Plan.Number)/reviews", '-f', "event=$event", '-f', "commit_id=$($Plan.Head)")
	if ($Body) { $arguments += '-f', "body=$Body" }
	$null = Invoke-GitHubApi $arguments "$(if ($State -eq 'APPROVED') { 'approve' } else { 'request changes on' }) $($Plan.Url)"
}
