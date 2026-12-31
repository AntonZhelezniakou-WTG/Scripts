<#
.SYNOPSIS
Replies to a review thread of a GitHub pull request and can resolve it, or lists the threads that wait for your answer.

.DESCRIPTION
ReplyPR works with the review threads of a pull request, with the account of the GitHub CLI (gh).

With -Unanswered, it lists the open threads that wait for your answer: the threads that are not resolved and whose last
comment is not yours. It changes nothing.

With -Thread, it replies to a thread with the text of -Body or of -BodyFile, and with -Resolve it then resolves the
thread. -Resolve without a text only resolves the thread. ReplyPR can run again after a problem:
  - It does not reply again when the last comment of the thread is yours and has the same text. With -Once, it does not
    reply when one of the last 100 comments of the thread is yours and has the same text, also when others commented
    after it.
  - It does not resolve a thread that is resolved.
It resolves only a thread that a bot started, such as GitHub Copilot, or that you started. The author of another thread
resolves it: then ReplyPR stops before the reply.
It stops before a change when the pull request is not open, or when you have a pending review of it: GitHub would add
the reply to that review, and nobody would see it.

The output tells what ReplyPR did, one line for each action. With -Unanswered, each thread is one line: its ID, the
file and the line, the author of the first comment, the author of the last comment, and its link. With -Format Json,
the output is one JSON object: login, pullRequest, head, and threads; each thread has id, path, line, outdated,
author, bot (a bot started the thread), lastAuthor, comments, and url.

Exit codes:
  0    ReplyPR listed the threads, or the thread has the reply and the state that you asked for.
  1    An argument is not valid, GitHub did not answer, or ReplyPR must not change the thread.
  130  Ctrl+C stopped ReplyPR.

.PARAMETER PullRequest
The link of the pull request, such as https://github.com/WiseTechGlobal/CargoWise/pull/123.

.PARAMETER Unanswered
Lists the open threads whose last comment is not yours.

.PARAMETER Thread
The ID of the review thread, such as PRRT_kwDO...: Threads.md and pr.json of GetPR give it, and -Unanswered too.

.PARAMETER Body
The text of the reply, in Markdown.

.PARAMETER BodyFile
A file with the text of the reply, in UTF-8. Use it for a text of more lines.

.PARAMETER Resolve
Resolves the thread, after the reply when you give a text.

.PARAMETER Once
With a text: the thread gets this reply once. ReplyPR does not reply when one of the last 100 comments of the thread is
yours and has the same text, also before the comments of others, such as a thanks for the reply. Without it, only your
last comment counts: a loop of fixes can give the same short reply again after a new comment of the reviewer.

.PARAMETER Format
With -Unanswered: Text (the default) or Json.

.PARAMETER WhatIf
Reads the thread and tells what ReplyPR would do. ReplyPR then does not change the pull request.

.PARAMETER Help
Shows this help.

.EXAMPLE
ReplyPR https://github.com/WiseTechGlobal/CargoWise/pull/123 -Unanswered -Format Json
Lists the threads that wait for your answer, for a script or an agent.

.EXAMPLE
ReplyPR https://github.com/WiseTechGlobal/CargoWise/pull/123 -Thread PRRT_kwDOAbCdEf4Abc123 -BodyFile reply.md -Resolve
Replies to a thread of Copilot and resolves it.
#>

#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false, SupportsShouldProcess)]
param(
	[Parameter(Position = 0)]
	[string]$PullRequest,
	[switch]$Unanswered,
	[string]$Thread,
	[string]$Body,
	[string]$BodyFile,
	[switch]$Resolve,
	[switch]$Once,
	[ValidateSet('Text', 'Json')]
	[string]$Format = 'Text',
	[Alias('h')]
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
# Typed in pwsh, ReplyPR runs in the session of the user, whose profile can change this; it expects the default.
Set-StrictMode -Off
. (Join-Path $PSScriptRoot 'Common\common.ps1')

trap {
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 130 }
	Write-ErrorLine ("ReplyPR: $($_.Exception.Message)")
	exit 1
}

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	return
}

# Sends a GraphQL request to GitHub and returns its data. The request goes as a JSON file: the text of a reply can hold
# quotes and line breaks, which a command line can change.
function Invoke-GraphQL {
	param([string]$Query, [hashtable]$Variables, [string]$What)
	$file = Join-Path ([IO.Path]::GetTempPath()) "replypr-$([guid]::NewGuid().ToString('N')).json"
	try {
		[IO.File]::WriteAllText($file, (ConvertTo-Json -InputObject @{ query = $Query; variables = $Variables } -Depth 6 -Compress), [Text.UTF8Encoding]::new($false))
		$answer = Invoke-GitHubApi @('graphql', '--input', $file) $What
	} finally {
		# Remove-Item would keep the file with -WhatIf.
		try { [IO.File]::Delete($file) } catch { }
	}
	if ($answer.errors) { throw "GitHub did not $($What): $(@($answer.errors)[0].message)" }
	$answer.data
}

# The login of an author with its kind, or a dash for a deleted account.
function Format-Author {
	param([object]$Author)
	if (-not $Author.login) { return '-' }
	if ($Author.__typename -eq 'Bot') { "$($Author.login) (bot)" } else { [string]$Author.login }
}

# The same text, whatever its line breaks and the blanks at its ends.
function ConvertTo-PlainBody {
	param([string]$Text)
	([string]$Text -replace "`r`n?", "`n").Trim()
}

# ---- Main ----

$target = if ($PullRequest) { ConvertTo-GitHubPullRequest $PullRequest }
if (-not $target) { throw "Give the link of a pull request, such as https://github.com/WiseTechGlobal/CargoWise/pull/123. Run ""ReplyPR -Help"" for help." }
if ($Unanswered -and ($Thread -or $Body -or $BodyFile -or $Resolve)) { throw '-Unanswered only lists the threads: do not give -Thread, -Body, -BodyFile, or -Resolve with it.' }

if ($Unanswered) {
	$query = @'
query($owner: String!, $name: String!, $number: Int!, $after: String) {
  viewer { login }
  repository(owner: $owner, name: $name) {
    pullRequest(number: $number) {
      url headRefOid
      reviewThreads(first: 100, after: $after) {
        pageInfo { hasNextPage endCursor }
        nodes {
          id isResolved isOutdated path line originalLine
          first: comments(first: 1) { nodes { author { login __typename } url } }
          last: comments(last: 1) { totalCount nodes { author { login __typename } } }
        }
      }
    }
  }
}
'@
	$threads = [System.Collections.Generic.List[object]]::new()
	$after = $null
	do {
		$data = Invoke-GraphQL $query @{ owner = $target.Owner; name = $target.Repository; number = $target.Number; after = $after } "return the review threads of $($target.Url)"
		$pull = $data.repository.pullRequest
		if (-not $pull) { throw "GitHub has no pull request $($target.Url)." }
		$login = [string]$data.viewer.login
		$threads.AddRange([object[]]@($pull.reviewThreads.nodes | Where-Object { $_ }))
		$after = if ($pull.reviewThreads.pageInfo.hasNextPage) { [string]$pull.reviewThreads.pageInfo.endCursor }
	} while ($after)
	if (-not $login) { throw 'GitHub did not return the account of the GitHub CLI.' }
	$waiting = @(foreach ($item in $threads) {
		$first = @($item.first.nodes)[0]
		$last = @($item.last.nodes)[0]
		if ($item.isResolved -or [string]$last.author.login -eq $login) { continue }
		[ordered]@{
			id = [string]$item.id; path = [string]$item.path; line = $(if ($item.isOutdated) { $item.originalLine } else { $item.line }); outdated = [bool]$item.isOutdated
			author = Format-Author $first.author; bot = $first.author.__typename -eq 'Bot'; lastAuthor = Format-Author $last.author
			comments = [int]$item.last.totalCount; url = [string]$first.url
		}
	})
	if ($Format -eq 'Json') {
		[ordered]@{ login = $login; pullRequest = $target.Url; head = [string]$pull.headRefOid; threads = $waiting } | ConvertTo-Json -Depth 4
	} else {
		"$($waiting.Count) $(if ($waiting.Count -eq 1) { 'thread waits' } else { 'threads wait' }) for the answer of $login in $($target.Url)."
		foreach ($item in $waiting) {
			"$($item.id)  $($item.path)$(if ($item.line) { ":$($item.line)" })$(if ($item.outdated) { ' (outdated)' })  by $($item.author), last $($item.lastAuthor)  $($item.url)"
		}
	}
	exit 0
}

if (-not $Thread) { throw 'Give -Unanswered, or the thread with -Thread. Run "ReplyPR -Help" for help.' }
if ($Thread -notmatch '^[A-Za-z0-9_=-]{8,}\z') { throw "'$Thread' is not the ID of a review thread, such as PRRT_kwDO..." }
if ($Body -and $BodyFile) { throw 'Give the text with -Body or with -BodyFile, not with the two.' }
$text = if ($BodyFile) {
	$path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($BodyFile)
	if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "There is no file $path." }
	[IO.File]::ReadAllText($path)
} else { $Body }
$text = ([string]$text).Trim()
if (($PSBoundParameters.ContainsKey('Body') -or $BodyFile) -and -not $text) { throw 'The text of the reply is empty.' }
if (-not $text -and -not $Resolve) { throw 'Give the text of the reply with -Body or -BodyFile, or -Resolve.' }

$query = @'
query($id: ID!) {
  viewer { login }
  node(id: $id) {
    ... on PullRequestReviewThread {
      id isResolved
      pullRequest { number state url repository { nameWithOwner } reviews(first: 1, states: PENDING) { nodes { id } } }
      first: comments(first: 1) { nodes { author { login __typename } } }
      recent: comments(last: 100) { nodes { author { login __typename } body url } }
    }
  }
}
'@
$data = Invoke-GraphQL $query @{ id = $Thread } "return the thread $Thread"
$login = [string]$data.viewer.login
$node = $data.node
if (-not $node.id) { throw "GitHub has no review thread $Thread." }
if ("$($node.pullRequest.repository.nameWithOwner)#$($node.pullRequest.number)" -ne "$($target.Owner)/$($target.Repository)#$($target.Number)") {
	throw "The thread $Thread is a thread of $($node.pullRequest.url), not of $($target.Url)."
}
if ($node.pullRequest.state -ne 'OPEN') { throw "The pull request is $(([string]$node.pullRequest.state).ToLowerInvariant()): ReplyPR changes only an open pull request." }
if (@($node.pullRequest.reviews.nodes | Where-Object { $_ }).Count) {
	throw 'You have a pending review of the pull request, and GitHub would add the reply to it: submit or delete that review on GitHub first.'
}
$first = @($node.first.nodes)[0]
if ($Resolve -and -not $node.isResolved -and $first.author.__typename -ne 'Bot' -and [string]$first.author.login -ne $login) {
	throw "$(Format-Author $first.author) started the thread and resolves it: ReplyPR resolves only a thread of a bot or of you. Reply without -Resolve."
}

# Your reply with the same text: your last comment, or with -Once also an earlier one, before the comments of others.
$candidates = @($node.recent.nodes | Where-Object { $_ })
if (-not $Once) { $candidates = @($candidates | Select-Object -Last 1) }
$replied = if ($text) { @($candidates | Where-Object { [string]$_.author.login -eq $login -and (ConvertTo-PlainBody $_.body) -ceq (ConvertTo-PlainBody $text) }) | Select-Object -Last 1 }
if ($text) {
	if ($replied) {
		"The thread has this reply already: $($replied.url)"
	} elseif ($WhatIfPreference) {
		"ReplyPR would reply to the thread of $(Format-Author $first.author) as $login."
	} elseif ($PSCmdlet.ShouldProcess("the thread $Thread of $($target.Url)", 'Reply')) {
		$mutation = 'mutation($thread: ID!, $body: String!) { addPullRequestReviewThreadReply(input: { pullRequestReviewThreadId: $thread, body: $body }) { comment { url } } }'
		$answer = Invoke-GraphQL $mutation @{ thread = $Thread; body = $text } 'add the reply'
		$url = [string]$answer.addPullRequestReviewThreadReply.comment.url
		if (-not $url) { throw 'GitHub returned no comment for the reply. Run the same command again: it does not reply twice.' }
		"Replied to the thread: $url"
	}
}
if ($Resolve) {
	if ($node.isResolved) {
		'The thread is resolved already.'
	} elseif ($WhatIfPreference) {
		'ReplyPR would resolve the thread.'
	} elseif ($PSCmdlet.ShouldProcess("the thread $Thread of $($target.Url)", 'Resolve')) {
		$mutation = 'mutation($thread: ID!) { resolveReviewThread(input: { threadId: $thread }) { thread { isResolved } } }'
		$answer = Invoke-GraphQL $mutation @{ thread = $Thread } 'resolve the thread'
		if (-not $answer.resolveReviewThread.thread.isResolved) { throw 'GitHub did not resolve the thread. Run the same command again: it does not reply twice.' }
		'Resolved the thread.'
	}
}
# Typed in pwsh, ReplyPR runs in the session, where $LASTEXITCODE can keep the code of an earlier command.
exit 0
