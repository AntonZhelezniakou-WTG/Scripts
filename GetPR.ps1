<#
.SYNOPSIS
Saves a local copy of a GitHub pull request for a review.

.DESCRIPTION
GetPR reads a pull request from GitHub and writes it to GitHub.PRs\<owner>\<repository>\<number> in the temp folder of
the user (%TMP%, or %TEMP% when TMP is not set). With -Job, the folder is GitHub.PRs\<repository>\<number> in the folder of
the job, ediProd.WIs\<number>_<title> in the temp folder, which GetContext and AspectReview use too:

  PR.md            The title, link, state, branches, commits (SHAs), size, labels, reviews, checks, and description of
                   the pull request, the table of the changed files with links to their diffs and head files, the
                   commits, and the problems of the copy.
  Threads.md       The review threads: open threads first, then resolved threads, by file and line. Each thread has
                   its line, its state (outdated, resolved), its ID, a part of the diff at its line, and its comments.
  Conversation.md  The comments of the pull request and the texts of the reviews, the oldest first.
  diff\PR.diff     The diff of the pull request: from the merge base to the head, as GitHub shows it.
  diff\<n>-<name>.diff  The diff of one file. <n> is the number of the file in the table of PR.md.
  head\<n>-<name>  The file at the head of the pull request. A deleted file or a binary file has no head file.
  since\           With -Since: the changes from an earlier head to the head, such as since an earlier review.
                   since\Since.diff has all of them, and since\<n>-<name>.diff the changes of one file. The section
                   "Changes since" of PR.md gives the new commits and the changed files, and the table of the files has
                   their links.
  pr.json          The same data for scripts, with the IDs of the threads and comments (schemaVersion 1).

The diff and the head files come from the local clone of the repository (Get-RepositoryFolder) when it has the
commits of the pull request. When the clone does not have them, GetPR first fetches them: the head of the pull request
(refs/pull/<number>/head) and the commit of its base, with no tags, refs, or FETCH_HEAD. Without a clone, with
-NoFetch, or when the fetch fails, the diff and the files come from GitHub.

The changes since an earlier head come from the clone too, which can fetch that commit the same way. When the base
branch was merged into the pull request after that head, or the pull request was rebased, the changes are only in the
files of the pull request, then and now: these files can also have changes of the base branch. When the history was
rewritten, such as by a force push, GitHub gives no diff from the earlier head: the review then needs the whole pull
request again.

GetPR writes the path of the folder to the output, and its progress to stderr, so that a script can capture the path:
  $folder = GetPR https://github.com/WiseTechGlobal/CargoWise/pull/123

When a part cannot be read, such as the diff of one file, GetPR writes the reason in PR.md, in the problems of pr.json,
and as a warning on stderr, and still writes the folder. It exits with code 0 when it writes the folder, or 2 with
-Strict when the folder has problems; with code 1 and no path when it writes no folder, and the folder of an earlier
run then stays as it was. Ctrl+C stops it with code 130 and no path.

GetPR needs PowerShell 7.5, the GitHub CLI (gh) with a sign-in, and git for a local clone. It only reads GitHub.
GetPR.md, next to this script, gives the details.

.PARAMETER PullRequest
The pull request: its link, such as https://github.com/owner/repo/pull/123, or owner/repo#123, or its number in a
clone of its repository.

.PARAMETER Job
The ediProd job of the pull request, such as WI01118777: the copy goes into the folder of the job. A new folder of the
job gets its title from the title of the pull request, after the number.

.PARAMETER NoFetch
Does not fetch the commits of the pull request into the local clone. When the clone does not have them, the diff and
the files come from GitHub.

.PARAMETER Since
An earlier head of the pull request, such as the head of an earlier review: the SHA of the commit, 7 to 40 hex digits.
The copy then gets the changes since that head in since\ and in PR.md. A short SHA works only when the clone or GitHub
has the commit; GetPR fetches only a full SHA.

.PARAMETER Strict
Exits with code 2 when the folder has problems, after it writes the path.

.PARAMETER Help
Shows this help.

.EXAMPLE
GetPR https://github.com/WiseTechGlobal/CargoWise.Shared/pull/12752
Saves the copy of the pull request and writes the path of its folder.

.EXAMPLE
$folder = GetPR WiseTechGlobal/CargoWise.Shared#12752 -Strict
$pr = Get-Content -LiteralPath (Join-Path $folder 'pr.json') -Raw | ConvertFrom-Json
In a script: saves the copy and reads its pr.json.

.EXAMPLE
GetPR https://github.com/WiseTechGlobal/CargoWise/pull/70128 -Job WI01132137 -Since ed7a8d995934d89ed4e87692d274c0b4fb1e84a9
Saves the copy into the folder of the job, with the changes since the head of an earlier review.
#>

#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0)]
	[string]$PullRequest,
	[string]$Job,
	[string]$Since,
	[switch]$NoFetch,
	[switch]$Strict,
	[Alias('h')]
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
# Typed in pwsh, GetPR runs in the session of the user, whose profile can change these; it expects the defaults.
Set-StrictMode -Off
$PSNativeCommandUseErrorActionPreference = $false
. (Join-Path $PSScriptRoot 'Common\common.ps1')

trap {
	# Ctrl+C stops the pipeline this way; the finally blocks have already cleaned up.
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 130 }
	Write-ErrorLine ("GetPR: $($_.Exception.Message)")
	exit 1
}

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	exit 0
}

$utf8 = [Text.UTF8Encoding]::new($false)
# Latin-1 keeps each byte of a diff as one character: a diff can mix the encodings of its files.
$latin1 = [Text.Encoding]::Latin1
$invariant = [cultureinfo]::InvariantCulture
# The lines of the diff that Threads.md shows at most for a thread.
$contextLines = 12
# GitHub downloads at a time, without a local clone.
$downloadLimit = 8
$problems = [System.Collections.Generic.List[object]]::new()

# ---- Output ----

function Write-Info {
	param([string]$Message)
	$text = if ([Console]::IsErrorRedirected -or $env:NO_COLOR) { $Message } else { "$([char]27)[90m$Message$([char]27)[0m" }
	[Console]::Error.WriteLine($text)
}

function Write-Problem {
	param([string]$Message)
	$text = if ([Console]::IsErrorRedirected -or $env:NO_COLOR) { "Warning: $Message" } else { "$([char]27)[33mWarning: $Message$([char]27)[0m" }
	[Console]::Error.WriteLine($text)
}

# A part of the copy that GetPR could not read: part is diff, head, commits, checks, threads, since, or local.
function Add-Problem {
	param([string]$Part, [string]$File, [string]$Message)
	$problems.Add([pscustomobject][ordered]@{ part = $Part; file = $File; message = $Message })
}

# ---- Programs ----
# Find-Program, Start-Native, Complete-Native, Invoke-Native, and Get-FirstLine are in Common\common.ps1.

# ---- GitHub ----

$mainQuery = @'
query($owner: String!, $name: String!, $number: Int!) {
  repository(owner: $owner, name: $name) {
    nameWithOwner
    pullRequest(number: $number) {
      id number url title body state isDraft createdAt updatedAt closedAt mergedAt
      author { login }
      baseRefName headRefName baseRefOid headRefOid isCrossRepository
      headRepository { nameWithOwner }
      mergeable reviewDecision additions deletions changedFiles
      labels(first: 100) { nodes { name } }
      reviewRequests(first: 100) { nodes { requestedReviewer { __typename ... on User { login } ... on Team { slug } ... on Bot { login } ... on Mannequin { login } } } }
      closingIssuesReferences(first: 50) { nodes { number title url } }
      commits(last: 1) { nodes { commit { oid statusCheckRollup { state contexts(first: 100) { totalCount nodes {
        __typename
        ... on CheckRun { name status conclusion detailsUrl }
        ... on StatusContext { context state targetUrl description }
      } } } } } }
    }
  }
}
'@

# The lists of a pull request that GraphQL gives in pages of 100. A thread gives the diff of its first comment once, as
# hunk: each comment of the thread has the same diff.
$connectionNodes = [ordered]@{
	reviewThreads = 'id isResolved isOutdated path line originalLine startLine originalStartLine diffSide startDiffSide subjectType resolvedBy { login } hunk: comments(first: 1) { nodes { diffHunk } } comments(first: 100) { totalCount nodes { id databaseId author { login __typename } body createdAt url state commit { oid } originalCommit { oid } replyTo { databaseId } } }'
	comments = 'id databaseId author { login __typename } body createdAt url isMinimized minimizedReason'
	reviews = 'id databaseId author { login __typename } state body submittedAt url commit { oid }'
	commits = 'commit { oid messageHeadline message authoredDate author { name user { login } } parents { totalCount } }'
}

function Get-ConnectionQuery {
	param([string]$Name)
	"query(`$owner: String!, `$name: String!, `$number: Int!, `$cursor: String) { repository(owner: `$owner, name: `$name) { pullRequest(number: `$number) { $Name(first: 100, after: `$cursor) { totalCount pageInfo { hasNextPage endCursor } nodes { $($connectionNodes[$Name]) } } } } }"
}

function Start-GraphQL {
	param([string]$Query, [hashtable]$Variables)
	$arguments = [System.Collections.Generic.List[string]]@('api', 'graphql', '-f', "query=$Query")
	foreach ($entry in $Variables.GetEnumerator()) {
		if ($null -eq $entry.Value) { continue }
		# -F gives a number to GraphQL, -f a string.
		$arguments.Add($(if ($entry.Value -is [int]) { '-F' } else { '-f' }))
		$arguments.Add("$($entry.Key)=$($entry.Value)")
	}
	Start-Native $gh $arguments
}

# The JSON of a started gh command. GraphQL errors come in the output.
function Read-GhJson {
	param([object]$Run, [string]$What)
	$result = Complete-Native $Run
	$data = $null
	$text = $utf8.GetString($result.Bytes)
	if ($text.Trim()) { try { $data = $text | ConvertFrom-Json -DateKind String -Depth 100 } catch { } }
	$message = if ($data -isnot [array] -and $data.errors) { @($data.errors)[0].message }
	if ($result.Code -ne 0 -or $message -or $null -eq $data) {
		$reason = @($message, (Get-FirstLine $result.Error), "gh ended with exit code $($result.Code)") | Where-Object { $_ } | Select-Object -First 1
		throw "GitHub could not return $($What): $reason"
	}
	$data
}

# Reads the pull request and all its lists: the first pages at the same time, then the other pages.
function Read-PullRequestData {
	param([string]$Owner, [string]$Name, [int]$Number)
	$what = "$Owner/$Name#$Number"
	$variables = @{ owner = $Owner; name = $Name; number = $Number }
	$main = Start-GraphQL $mainQuery $variables
	$firstPages = [ordered]@{}
	foreach ($connection in $connectionNodes.Keys) { $firstPages[$connection] = Start-GraphQL (Get-ConnectionQuery $connection) $variables }
	$repository = (Read-GhJson $main "the pull request $what").data.repository
	$lists = @{}
	foreach ($connection in $firstPages.Keys) {
		$items = [System.Collections.Generic.List[object]]::new()
		$page = Read-GhJson $firstPages[$connection] "the $connection of $what"
		while ($true) {
			$block = $page.data.repository.pullRequest.$connection
			foreach ($node in @($block.nodes)) { if ($node) { $items.Add($node) } }
			if (-not $block.pageInfo.hasNextPage) { break }
			$page = Read-GhJson (Start-GraphQL (Get-ConnectionQuery $connection) ($variables + @{ cursor = $block.pageInfo.endCursor })) "the $connection of $what"
		}
		$lists[$connection] = [pscustomobject]@{ Items = $items; Total = [int]$block.totalCount }
	}
	# GitHub gives 250 commits of a pull request at most.
	if ($lists.commits.Total -gt $lists.commits.Items.Count) { Add-Problem 'commits' $null "GitHub gives $($lists.commits.Items.Count) of the $($lists.commits.Total) commits." }
	foreach ($thread in $lists.reviewThreads.Items) {
		if ($thread.comments.totalCount -gt @($thread.comments.nodes).Count) { Add-Problem 'threads' $thread.path "A thread at $($thread.path) has $($thread.comments.totalCount) comments; the copy has the first $(@($thread.comments.nodes).Count)." }
	}
	$rollup = @($repository.pullRequest.commits.nodes)[0].commit.statusCheckRollup
	if ($rollup -and $rollup.contexts.totalCount -gt @($rollup.contexts.nodes).Count) { Add-Problem 'checks' $null "The head has $($rollup.contexts.totalCount) checks; the copy has the first $(@($rollup.contexts.nodes).Count)." }
	[pscustomobject]@{
		Repository = $repository.nameWithOwner
		PullRequest = $repository.pullRequest
		Threads = $lists.reviewThreads.Items
		Comments = $lists.comments.Items
		Reviews = $lists.reviews.Items
		Commits = $lists.commits.Items
	}
}

# ---- Changes ----

# A changed file. Status is A (added), D (deleted), M (modified), R (renamed), C (copied), or T (another type).
function New-ChangedFile {
	param([string]$Status, [string]$Path, [string]$PreviousPath)
	[pscustomobject]@{
		Index = 0; Status = $Status; Path = $Path; PreviousPath = $PreviousPath; Additions = 0; Deletions = 0; Binary = $false
		DiffBytes = $null; Blob = $null; DiffFile = $null; HeadName = $null; HeadTarget = $null; HeadFile = $null; OpenThreads = 0
		SinceFile = $null; InPullRequest = $true
	}
}

# The local clone of the repository and the name of its remote for GitHub, or $null.
function Find-Clone {
	param([string]$Owner, [string]$Name)
	if (-not $git) { return $null }
	$folder = Get-RepositoryFolder $Owner $Name
	if (-not $folder) { return $null }
	$result = Invoke-Native $git @('-C', $folder, 'remote', '-v')
	$pattern = "(?i)github(?:\.com|-work|-personal)[:/]+$([regex]::Escape($Owner))/$([regex]::Escape($Name))(?:\.git)?/?$"
	foreach ($line in ($utf8.GetString($result.Bytes) -split "`r?`n")) {
		if ($line -notmatch '^(\S+)\s+(\S+)\s+\(fetch\)$') { continue }
		$remote = $Matches[1]
		if ($Matches[2] -match $pattern) { return [pscustomobject]@{ Folder = $folder; Remote = $remote } }
	}
	Write-Info "$folder has no remote for github.com/$Owner/$Name."
	$null
}

function Invoke-Git {
	param([string]$Folder, [string[]]$Arguments, [string]$What)
	$result = Invoke-Native $git (@('-C', $Folder, '-c', 'core.quotePath=false') + $Arguments)
	if ($result.Code -ne 0) { throw "git could not $($What) in $($Folder): $(Get-FirstLine $result.Error)" }
	# The comma keeps the bytes one array: the output of a function would unroll it.
	, $result.Bytes
}

function Test-Commit {
	param([string]$Folder, [string]$Oid)
	(Invoke-Native $git @('-C', $Folder, 'cat-file', '-e', "$Oid^{commit}")).Code -eq 0
}

# Fetches commits of the pull request into the clone: only these commits, also from a fork. No tags, refs, or FETCH_HEAD
# change, and no maintenance of the clone starts.
function Invoke-CommitFetch {
	param([object]$Clone, [string[]]$Refs, [string]$What)
	Invoke-Git $Clone.Folder (@('fetch', '--no-tags', '--no-write-fetch-head', '--no-auto-maintenance', '--no-recurse-submodules', $Clone.Remote) + $Refs) $What
}

# The options of GitHub for a diff: renames, 3 lines of context, a/ and b/ prefixes; the settings and attributes of the
# user do not change the diff. The paths of a limited diff are literal: a name with * or ? is no pattern.
$diffOptions = @('--literal-pathspecs', '-c', 'diff.noprefix=false', '-c', 'diff.mnemonicPrefix=false', '-c', 'diff.relative=false', 'diff', '--no-color', '--no-ext-diff', '--no-textconv', '-M', '-U3', '--src-prefix=a/', '--dst-prefix=b/')
# The characters of the paths on one command line of git: Windows takes 32767 at most.
$pathLimit = 20000

# The changed files in the output of git diff --name-status -z.
function ConvertFrom-NameStatus {
	param([byte[]]$Bytes)
	$names = $utf8.GetString($Bytes).Split([char]0)
	$files = [System.Collections.Generic.List[object]]::new()
	for ($index = 0; $index -lt $names.Count -and $names[$index]; ) {
		$status = $names[$index].Substring(0, 1)
		if ($status -in 'R', 'C') {
			$files.Add((New-ChangedFile $status $names[$index + 2] $names[$index + 1]))
			$index += 3
		} else {
			$files.Add((New-ChangedFile $status $names[$index + 1] $null))
			$index += 2
		}
	}
	, $files
}

# The diff from one commit to another in the local clone: { Diff; Files }, the files with their counts and diffs. With
# Groups, only the files of these groups of paths, such as the old and the new path of a rename: a long list goes to git
# in parts, each with whole groups. Part names the part of a problem: diff or since.
function Read-LocalDiff {
	param([string]$Folder, [string]$From, [string]$To, [object[]]$Groups, [string]$Part = 'diff')
	$parts = [System.Collections.Generic.List[object]]::new()
	if ($null -eq $Groups) {
		$parts.Add($null)
	} else {
		$paths = [System.Collections.Generic.List[string]]::new()
		$length = 0
		foreach ($group in $Groups) {
			$size = 0
			foreach ($path in @($group)) { $size += $path.Length + 3 }
			if ($paths.Count -and $length + $size -gt $pathLimit) { $parts.Add($paths.ToArray()); $paths.Clear(); $length = 0 }
			foreach ($path in @($group)) { $paths.Add($path) }
			$length += $size
		}
		if ($paths.Count) { $parts.Add($paths.ToArray()) }
	}
	$files = [System.Collections.Generic.List[object]]::new()
	$whole = [IO.MemoryStream]::new()
	foreach ($paths in $parts) {
		$limit = if ($null -ne $paths) { @('--') + $paths } else { @() }
		$partFiles = ConvertFrom-NameStatus (Invoke-Git $Folder ($diffOptions + @('--name-status', '-z', $From, $To) + $limit) 'list the changed files')
		# A numstat entry of a rename has an empty path, and the two paths follow.
		$stats = $utf8.GetString((Invoke-Git $Folder ($diffOptions + @('--numstat', '-z', $From, $To) + $limit) 'count the changed lines')).Split([char]0)
		$fileIndex = 0
		for ($index = 0; $index -lt $stats.Count -and $fileIndex -lt $partFiles.Count; $index++) {
			$fields = $stats[$index].Split("`t", 3)
			if ($fields.Count -lt 3) { continue }
			if (-not $fields[2]) { $index += 2 }
			$file = $partFiles[$fileIndex++]
			if ($fields[0] -eq '-') { $file.Binary = $true } else { $file.Additions = [int]$fields[0]; $file.Deletions = [int]$fields[1] }
		}
		$diff = Invoke-Git $Folder ($diffOptions + @($From, $To) + $limit) 'make the diff'
		# Each file starts with a "diff --git" line, in the order of the list; a line of a hunk starts with a space, + or -.
		$text = $latin1.GetString($diff)
		$starts = @([regex]::Matches($text, '(?m)^diff --git ') | ForEach-Object Index)
		if ($starts.Count -eq $partFiles.Count) {
			for ($index = 0; $index -lt $starts.Count; $index++) {
				$end = if ($index + 1 -lt $starts.Count) { $starts[$index + 1] } else { $text.Length }
				$partFiles[$index].DiffBytes = $latin1.GetBytes($text.Substring($starts[$index], $end - $starts[$index]))
			}
		} else {
			Add-Problem $Part $null "The diff has $($starts.Count) files and the list $($partFiles.Count): the files have no diffs of their own. The whole diff has them."
		}
		$whole.Write($diff, 0, $diff.Length)
		$files.AddRange($partFiles)
	}
	[pscustomobject]@{ Diff = $whole.ToArray(); Files = $files }
}

# The diff of the pull request from the local clone. Returns $null when the clone does not have the commits, and GetPR
# may not fetch them.
function Read-LocalChanges {
	param([object]$Clone, [object]$Pr, [int]$Number)
	$folder = $Clone.Folder
	$missing = @($Pr.headRefOid, $Pr.baseRefOid | Where-Object { -not (Test-Commit $folder $_) })
	if ($missing.Count) {
		if ($NoFetch) {
			Write-Info "The local clone $folder does not have the commits of the pull request; with -NoFetch, the diff comes from GitHub."
			return $null
		}
		# Only the two commits: the head of the pull request and the base.
		Write-Info "Fetching the head and the base of the pull request into $folder..."
		$null = Invoke-CommitFetch $Clone @("refs/pull/$Number/head", $Pr.baseRefOid) 'fetch the commits of the pull request'
		$missing = @($Pr.headRefOid, $Pr.baseRefOid | Where-Object { -not (Test-Commit $folder $_) })
		if ($missing.Count) { throw "The local clone $folder does not have the commit $($missing[0]) after the fetch." }
	}
	Write-Info "Reading the diff from the local clone $folder..."
	$mergeBase = $utf8.GetString((Invoke-Git $folder @('merge-base', $Pr.baseRefOid, $Pr.headRefOid) 'find the merge base')).Trim()
	$diff = Read-LocalDiff $folder $mergeBase $Pr.headRefOid
	[pscustomobject]@{ Source = 'local'; Clone = $folder; Remote = $Clone.Remote; MergeBase = $mergeBase; Diff = $diff.Diff; Files = $diff.Files }
}

# A changed file of the files of a pull request or of a comparison on GitHub, with its diff. GitHub leaves out the patch
# of a binary file, and of a file with a large diff. Part names the part of a problem: diff or since.
function ConvertFrom-GitHubFile {
	param([object]$Item, [string]$Part)
	$statuses = @{ added = 'A'; removed = 'D'; modified = 'M'; renamed = 'R'; copied = 'C'; changed = 'T'; unchanged = 'M' }
	$status = $statuses[[string]$Item.status] ?? 'M'
	$file = New-ChangedFile $status $Item.filename $(if ($status -in 'R', 'C') { $Item.previous_filename })
	$file.Additions = [int]$Item.additions
	$file.Deletions = [int]$Item.deletions
	if ($status -ne 'D') { $file.Blob = $Item.sha }
	$old = $file.PreviousPath ?? $file.Path
	$lines = [System.Collections.Generic.List[string]]@("diff --git a/$old b/$($file.Path)")
	if ($status -eq 'R') { $lines.Add("rename from $old"); $lines.Add("rename to $($file.Path)") }
	if ($null -ne $Item.patch) {
		$lines.Add($(if ($status -eq 'A') { '--- /dev/null' } else { "--- a/$old" }))
		$lines.Add($(if ($status -eq 'D') { '+++ /dev/null' } else { "+++ b/$($file.Path)" }))
		$lines.Add(([string]$Item.patch).TrimEnd("`n"))
	} elseif ($Item.changes -gt 0) {
		Add-Problem $Part $file.Path "GitHub gives no diff of $($file.Path): its diff is too large."
	} elseif ($status -notin 'R', 'C') {
		# GitHub gives no patch for a binary file; the head file stays out, as with a local clone.
		$file.Binary = $true
		$file.Blob = $null
		$lines.Add("Binary files a/$old and b/$($file.Path) differ")
	}
	$file.DiffBytes = $utf8.GetBytes(($lines -join "`n") + "`n")
	$file
}

# The whole diff of files with their diffs.
function Join-FileDiffs {
	param([object[]]$Files)
	$whole = [IO.MemoryStream]::new()
	foreach ($file in $Files) { if ($file.DiffBytes) { $whole.Write($file.DiffBytes, 0, $file.DiffBytes.Length) } }
	$whole.ToArray()
}

# The diff of the pull request from GitHub: the files with their patches.
function Read-GitHubChanges {
	param([string]$Owner, [string]$Name, [int]$Number, [object]$Pr)
	Write-Info 'Reading the diff from GitHub...'
	$pages = Read-GhJson (Start-Native $gh @('api', '--paginate', '--slurp', "repos/$Owner/$Name/pulls/$Number/files?per_page=100")) "the files of $Owner/$Name#$Number"
	$files = [System.Collections.Generic.List[object]]::new()
	foreach ($item in @($pages | ForEach-Object { $_ })) { $files.Add((ConvertFrom-GitHubFile $item 'diff')) }
	if ($files.Count -lt $Pr.changedFiles) { Add-Problem 'diff' $null "GitHub gives $($files.Count) of the $($Pr.changedFiles) changed files." }
	# The merge base pins the diff for a review exchange; without it, the copy is complete all the same.
	$compare = Complete-Native (Start-Native $gh @('api', "repos/$Owner/$Name/compare/$($Pr.baseRefOid)...$($Pr.headRefOid)", '--jq', '.merge_base_commit.sha'))
	$mergeBase = if ($compare.Code -eq 0) { $utf8.GetString($compare.Bytes).Trim() }
	[pscustomobject]@{ Source = 'github'; Clone = $null; Remote = $null; MergeBase = $(if ($mergeBase -match '^[0-9a-f]{40}$') { $mergeBase }); Diff = (Join-FileDiffs $files); Files = $files }
}

# The changes from the local clone, or else from GitHub.
function Read-Changes {
	param([string]$Owner, [string]$Name, [int]$Number, [object]$Pr)
	$clone = Find-Clone $Owner $Name
	if ($clone) {
		try {
			$changes = Read-LocalChanges $clone $Pr $Number
			if ($changes) { return $changes }
		} catch [System.Management.Automation.PipelineStoppedException] {
			throw
		} catch {
			Add-Problem 'local' $null "$($_.Exception.Message) The diff and the files come from GitHub."
			Write-Problem $problems[-1].message
		}
	} else {
		Write-Info "No local clone of $Owner/$($Name): the diff and the files come from GitHub."
	}
	Read-GitHubChanges $Owner $Name $Number $Pr
}

# ---- Changes since an earlier head ----

# The changes since an earlier head (Oid). Status is same (the head is that commit), ahead (the head has new commits
# after it), rewritten (it is not in the history of the head, such as after a force push), or unknown. MergeBase is the
# merge base of that head with the base, and MergeBaseChanged tells whether the pull request has another merge base now.
# Commits are the new commits of the pull request, the oldest first. Diff and Files are $null and empty without a diff.
function New-SinceChanges {
	param([string]$Oid, [string]$Source)
	[pscustomobject]@{ Oid = $Oid; Status = 'unknown'; Source = $Source; MergeBase = $null; MergeBaseChanged = $null; Commits = @(); Diff = $null; Files = @() }
}

# The groups of paths of the files of the pull request, for a limited diff: the path, and the old path of a rename.
function Get-PathGroups {
	param([object[]]$Files)
	foreach ($file in $Files) { , @(@($file.Path, $file.PreviousPath) | Where-Object { $_ }) }
}

# The changes since an earlier head from the local clone, or $null when the clone does not have that commit and GetPR
# may not fetch it, or cannot.
function Read-LocalSince {
	param([object]$Changes, [object]$Pr, [string]$Oid)
	$folder = $Changes.Clone
	if (-not (Test-Commit $folder $Oid)) {
		# git fetches a commit only by its full SHA.
		if ($NoFetch -or $Oid.Length -ne 40) {
			Write-Info "The local clone $folder does not have the earlier head $($Oid): the changes since it come from GitHub."
			return $null
		}
		Write-Info "Fetching the earlier head $Oid into $folder..."
		$fetched = try { $null = Invoke-CommitFetch ([pscustomobject]@{ Folder = $folder; Remote = $Changes.Remote }) @($Oid) 'fetch the earlier head'; $true } catch { $false }
		if (-not $fetched -or -not (Test-Commit $folder $Oid)) {
			Write-Info "git could not fetch the earlier head $($Oid): the changes since it come from GitHub."
			return $null
		}
	}
	$full = $utf8.GetString((Invoke-Git $folder @('rev-parse', '--verify', '--quiet', "$Oid^{commit}") 'find the earlier head')).Trim()
	$head = $Pr.headRefOid
	$since = New-SinceChanges $full 'local'
	if ($full -eq $head) { $since.Status = 'same'; return $since }
	Write-Info "Reading the changes since $($full.Substring(0, 10)) from the local clone..."
	$since.Status = if ((Invoke-Native $git @('-C', $folder, 'merge-base', '--is-ancestor', $full, $head)).Code -eq 0) { 'ahead' } else { 'rewritten' }
	$since.MergeBase = $utf8.GetString((Invoke-Git $folder @('merge-base', $Pr.baseRefOid, $full) 'find the merge base of the earlier head')).Trim()
	$since.MergeBaseChanged = $since.MergeBase -ne $Changes.MergeBase
	# The commits of the head that neither the earlier head nor the base has: the base branch can be merged in.
	$list = $utf8.GetString((Invoke-Git $folder @('rev-list', '--reverse', $head, "^$full", "^$($Pr.baseRefOid)") 'list the new commits'))
	$since.Commits = @($list -split "`n" | ForEach-Object Trim | Where-Object { $_ })
	# With another merge base, the diff from the earlier head has the changes of the base branch too: it keeps only the
	# files of the pull request, now and at the earlier head.
	$groups = $null
	if ($since.MergeBaseChanged) {
		$earlier = ConvertFrom-NameStatus (Invoke-Git $folder ($diffOptions + @('--name-status', '-z', $since.MergeBase, $full)) 'list the files at the earlier head')
		$seen = [System.Collections.Generic.HashSet[string]]::new()
		$groups = [object[]]@(@(Get-PathGroups $Changes.Files) + @(Get-PathGroups $earlier) | Where-Object { $seen.Add($_ -join [char]0) })
	}
	$diff = Read-LocalDiff $folder $full $head $groups 'since'
	$since.Diff = $diff.Diff
	$since.Files = $diff.Files
	$since
}

# The changes since an earlier head from GitHub. GitHub compares two commits from their merge base: after a rewrite of
# the history, that is not the earlier head, and the copy has no diff.
function Read-GitHubSince {
	param([string]$Owner, [string]$Name, [object]$Data, [object]$Changes, [string]$Oid)
	$pr = $Data.PullRequest
	$since = New-SinceChanges $Oid 'github'
	Write-Info "Reading the changes since $Oid from GitHub..."
	try {
		$compare = Read-GhJson (Start-Native $gh @('api', "repos/$Owner/$Name/compare/$Oid...$($pr.headRefOid)")) "the comparison of $Oid with the head"
	} catch {
		Add-Problem 'since' $null "$($_.Exception.Message) The copy has no changes since the earlier head."
		return $since
	}
	if ($compare.base_commit.sha -match '^[0-9a-f]{40}$') { $since.Oid = $compare.base_commit.sha }
	$prCommits = @($Data.Commits | ForEach-Object { $_.commit.oid })
	switch ([string]$compare.status) {
		'identical' { $since.Status = 'same'; return $since }
		'ahead' { $since.Status = 'ahead' }
		default {
			$since.Status = 'rewritten'
			$since.Commits = $prCommits
			Add-Problem 'since' $null "The earlier head $($since.Oid) is not in the history of the head, and GitHub gives no diff from it: review the whole pull request."
			return $since
		}
	}
	# The new commits of the pull request follow the earlier head in its list.
	$position = [array]::IndexOf([string[]]$prCommits, $since.Oid)
	$since.Commits = if ($position -ge 0) { @($prCommits | Select-Object -Skip ($position + 1)) } else { $prCommits }
	# The files of the pull request at the earlier head, and its merge base then.
	$earlier = Complete-Native (Start-Native $gh @('api', "repos/$Owner/$Name/compare/$($pr.baseRefOid)...$($since.Oid)", '--jq', '{ mergeBase: .merge_base_commit.sha, files: [.files[] | { filename, sha, status }] }'))
	$earlierData = if ($earlier.Code -eq 0) { try { $utf8.GetString($earlier.Bytes) | ConvertFrom-Json } catch { $null } }
	if ($earlierData.mergeBase -match '^[0-9a-f]{40}$') {
		$since.MergeBase = $earlierData.mergeBase
		if ($Changes.MergeBase) { $since.MergeBaseChanged = $since.MergeBase -ne $Changes.MergeBase }
	}
	if ($since.MergeBaseChanged -eq $false) {
		# The same merge base: the comparison has only the changes of the pull request, 300 files at most.
		if (@($compare.files).Count -ge 300) { Add-Problem 'since' $null 'GitHub gives at most 300 changed files since the earlier head: the copy can miss some.' }
		$since.Files = @($compare.files | ForEach-Object { ConvertFrom-GitHubFile $_ 'since' })
	} else {
		# The comparison has the changes of the base branch too, and its 300 files can leave out the files of the pull
		# request: these files, then and now, compare by their contents.
		if ($earlier.Code -ne 0) { Add-Problem 'since' $null "GitHub could not return the files of the pull request at the earlier head: the copy compares only its files now. $(Get-FirstLine $earlier.Error)" }
		$since.Files = @(Read-GitHubFileChanges $Data.Repository @($Changes.Files) @($earlierData.files) $since.Oid $pr.headRefOid)
	}
	$since.Diff = Join-FileDiffs $since.Files
	$since
}

# The content of a file on GitHub: by its blob, or by its path at a commit. Returns { Found; Bytes; Error }: Found is
# $false when the commit does not have the file.
function Read-GitHubContent {
	param([string]$Repository, [string]$Blob, [string]$Path, [string]$Ref)
	$target = if ($Blob) { "repos/$Repository/git/blobs/$Blob" } else { "repos/$Repository/contents/$((@($Path -split '/') | ForEach-Object { [uri]::EscapeDataString($_) }) -join '/')?ref=$Ref" }
	$result = Complete-Native (Start-Native $gh @('api', '-H', 'Accept: application/vnd.github.raw+json', $target))
	if ($result.Code -eq 0) { return [pscustomobject]@{ Found = $true; Bytes = $result.Bytes; Error = $null } }
	[pscustomobject]@{ Found = $false; Bytes = $null; Error = $(if ($result.Error -notmatch 'HTTP 404') { Get-FirstLine $result.Error }) }
}

# The diff of two contents of a file, as git gives it, with the path of the file in its headers; or $null without git.
function New-ContentDiff {
	param([string]$Path, [byte[]]$Old, [byte[]]$New)
	if (-not $git) { return $null }
	$folder = Join-Path ([IO.Path]::GetTempPath()) "getpr-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
	$null = New-Item -ItemType Directory -Path $folder
	try {
		[IO.File]::WriteAllBytes((Join-Path $folder 'a'), $Old)
		[IO.File]::WriteAllBytes((Join-Path $folder 'b'), $New)
		$result = Invoke-Native $git @('-C', $folder, '-c', 'core.autocrlf=false', 'diff', '--no-index', '--no-color', '--no-ext-diff', '--no-textconv', '-U3', '--', 'a', 'b')
		# git diff --no-index ends with code 1 for files that differ.
		if ($result.Code -gt 1) { throw "git could not compare the two versions of $($Path): $(Get-FirstLine $result.Error)" }
		$text = $latin1.GetString($result.Bytes)
		$start = [regex]::Match($text, '(?m)^@@ ')
		$header = "diff --git a/$Path b/$Path`n$(if ($Old.Count) { "--- a/$Path" } else { '--- /dev/null' })`n$(if ($New.Count) { "+++ b/$Path" } else { '+++ /dev/null' })`n"
		$bytes = [IO.MemoryStream]::new()
		$headerBytes = $utf8.GetBytes($header)
		$bytes.Write($headerBytes, 0, $headerBytes.Length)
		if ($start.Success) { $hunks = $latin1.GetBytes($text.Substring($start.Index)); $bytes.Write($hunks, 0, $hunks.Length) }
		$hunkText = if ($start.Success) { $text.Substring($start.Index) } else { '' }
		[pscustomobject]@{
			Bytes = $bytes.ToArray()
			Additions = [regex]::Matches($hunkText, '(?m)^\+').Count
			Deletions = [regex]::Matches($hunkText, '(?m)^-').Count
		}
	} finally {
		Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue
	}
}

# The changes of the files of a pull request from an earlier head to the head, from their contents on GitHub: the files
# of the pull request now (Files) and at the earlier head (Earlier: filename, sha, and status). A file with the same blob
# then and now did not change; the other contents come from GitHub, and git makes their diffs. A renamed file compares
# by its path now.
function Read-GitHubFileChanges {
	param([string]$Repository, [object[]]$Files, [object[]]$Earlier, [string]$From, [string]$To)
	Write-Info 'Comparing the files of the pull request with the earlier head on GitHub...'
	$entries = [ordered]@{}
	foreach ($file in $Files) {
		$entries[$file.Path] = [pscustomobject]@{ Path = $file.Path; NewBlob = $file.Blob; NewGone = $file.Status -eq 'D'; NewKnown = $true; OldBlob = $null; OldGone = $false; OldKnown = $false }
	}
	foreach ($item in $Earlier) {
		$path = [string]$item.filename
		if (-not $path) { continue }
		$entry = $entries[$path]
		if (-not $entry) {
			$entry = [pscustomobject]@{ Path = $path; NewBlob = $null; NewGone = $false; NewKnown = $false; OldBlob = $null; OldGone = $false; OldKnown = $false }
			$entries[$path] = $entry
		}
		$entry.OldKnown = $true
		$entry.OldGone = $item.status -eq 'removed'
		if (-not $entry.OldGone) { $entry.OldBlob = [string]$item.sha }
	}
	$noGit = $false
	foreach ($entry in $entries.Values) {
		# Two blobs of the same content are the same file; two deleted versions too.
		if ($entry.OldBlob -and $entry.NewBlob -and $entry.OldBlob -eq $entry.NewBlob) { continue }
		if ($entry.OldGone -and $entry.NewGone) { continue }
		$sides = foreach ($side in 'Old', 'New') {
			if ($entry."$($side)Gone") { [pscustomobject]@{ Found = $false; Bytes = [byte[]]::new(0); Error = $null }; continue }
			$blob = $entry."$($side)Blob"
			Read-GitHubContent $Repository $blob $entry.Path $(if ($side -eq 'Old') { $From } else { $To })
		}
		$old, $new = $sides
		if ($old.Error -or $new.Error) {
			Add-Problem 'since' $entry.Path "GitHub could not return $($entry.Path) at the earlier head or at the head: $(@($old.Error, $new.Error) | Where-Object { $_ } | Select-Object -First 1)"
			continue
		}
		$oldBytes = if ($old.Found) { [byte[]]$old.Bytes } else { [byte[]]::new(0) }
		$newBytes = if ($new.Found) { [byte[]]$new.Bytes } else { [byte[]]::new(0) }
		if ($old.Found -eq $new.Found -and $oldBytes.Length -eq $newBytes.Length -and [Convert]::ToBase64String([Security.Cryptography.SHA256]::HashData($oldBytes)) -eq [Convert]::ToBase64String([Security.Cryptography.SHA256]::HashData($newBytes))) { continue }
		$status = if (-not $old.Found) { 'A' } elseif (-not $new.Found) { 'D' } else { 'M' }
		$file = New-ChangedFile $status $entry.Path $null
		# A NUL byte in the first 8000 bytes makes a file binary, as in git.
		$binary = foreach ($bytes in $oldBytes, $newBytes) { if ([Array]::IndexOf($bytes, [byte]0, 0, [Math]::Min(8000, $bytes.Length)) -ge 0) { $true } }
		if ($binary) {
			$file.Binary = $true
			$file.DiffBytes = $utf8.GetBytes("diff --git a/$($entry.Path) b/$($entry.Path)`nBinary files a/$($entry.Path) and b/$($entry.Path) differ`n")
		} else {
			$diff = try { New-ContentDiff $entry.Path $oldBytes $newBytes } catch { Add-Problem 'since' $entry.Path $_.Exception.Message; $false }
			if ($diff) {
				$file.DiffBytes = $diff.Bytes
				$file.Additions = $diff.Additions
				$file.Deletions = $diff.Deletions
			} elseif ($null -eq $diff) {
				$noGit = $true
			}
		}
		$file
	}
	if ($noGit) { Add-Problem 'since' $null 'Without git on PATH, the files that changed since the earlier head have no diffs.' }
}

# The changes since an earlier head: from the local clone of the diff, or else from GitHub. Each file knows whether it is
# a file of the pull request now.
function Read-SinceChanges {
	param([string]$Owner, [string]$Name, [object]$Data, [object]$Changes, [string]$Oid)
	$since = $null
	if ($Changes.Source -eq 'local') {
		try {
			$since = Read-LocalSince $Changes $Data.PullRequest $Oid
		} catch [System.Management.Automation.PipelineStoppedException] {
			throw
		} catch {
			Add-Problem 'local' $null "$($_.Exception.Message) The changes since the earlier head come from GitHub."
			Write-Problem $problems[-1].message
		}
	}
	if (-not $since) { $since = Read-GitHubSince $Owner $Name $Data $Changes $Oid }
	$paths = [System.Collections.Generic.HashSet[string]]::new([string[]]@($Changes.Files | ForEach-Object Path))
	foreach ($file in $since.Files) { $file.InPullRequest = $paths.Contains($file.Path) }
	$since
}

# ---- Files of the copy ----

# The name of a file in the copy: its number in the list, and its name without the folders, which keeps the paths short.
function Get-CopyName {
	param([int]$Index, [int]$Width, [string]$Path, [string]$Suffix)
	$leaf = (($Path -split '/')[-1] -replace '[\x00-\x1f\s<>:"/\\|?*%#]', '_').TrimEnd('.', ' ')
	if ($leaf.Length -gt 80) {
		$extension = [IO.Path]::GetExtension($leaf)
		if ($extension.Length -gt 20) { $extension = '' }
		$leaf = $leaf.Substring(0, 80 - $extension.Length) + $extension
	}
	if (-not $leaf) { $leaf = 'file' }
	"$($Index.ToString("D$Width"))-$leaf$Suffix"
}

function Read-ByteLine {
	param([IO.Stream]$Stream)
	$bytes = [System.Collections.Generic.List[byte]]::new()
	while (($value = $Stream.ReadByte()) -ne -1 -and $value -ne 10) { $bytes.Add([byte]$value) }
	if ($value -eq -1 -and -not $bytes.Count) { return $null }
	$utf8.GetString($bytes.ToArray())
}

# Copies Count bytes of a stream to a file stream, or skips them without a target.
function Copy-StreamBytes {
	param([IO.Stream]$From, [IO.Stream]$To, [long]$Count)
	$buffer = [byte[]]::new(81920)
	while ($Count -gt 0) {
		$read = $From.Read($buffer, 0, [int][Math]::Min($buffer.Length, $Count))
		if ($read -le 0) { throw 'git ended before it gave the whole file.' }
		if ($To) { $To.Write($buffer, 0, $read) }
		$Count -= $read
	}
}

# Writes the head files from the local clone with one git cat-file process: one request, then its answer.
function Save-LocalHeadFiles {
	param([string]$Clone, [string]$Head, [object[]]$Files)
	if (-not $Files.Count) { return }
	$run = Start-Native $git @('-C', $Clone, 'cat-file', '--batch') -Interactive
	$requests = $run.Process.StandardInput
	$output = $run.Process.StandardOutput.BaseStream
	try {
		foreach ($file in $Files) {
			$requests.Write("$($Head):$($file.Path)`n")
			$requests.Flush()
			$header = Read-ByteLine $output
			if ($header -notmatch '^\S+ (\S+) (\d+)$') {
				# A submodule is a commit, which the clone does not have: "missing".
				if ($header -notmatch ' missing$') { Add-Problem 'head' $file.Path "git gives no file for $($file.Path): $header" }
				continue
			}
			$type = $Matches[1]
			$size = [long]$Matches[2]
			$target = if ($type -eq 'blob') { [IO.File]::Create($file.HeadTarget) }
			try { Copy-StreamBytes $output $target $size } finally { if ($target) { $target.Dispose() } }
			$null = $output.ReadByte()
			if ($type -eq 'blob') { $file.HeadFile = $file.HeadName }
		}
	} finally {
		$requests.Close()
		$null = Complete-Native $run
	}
}

# Downloads the head files from GitHub, some at a time.
function Save-GitHubHeadFiles {
	param([string]$Repository, [object[]]$Files)
	$queue = [System.Collections.Generic.Queue[object]]::new([object[]]$Files)
	$running = [System.Collections.Generic.List[object]]::new()
	while ($queue.Count -or $running.Count) {
		while ($queue.Count -and $running.Count -lt $downloadLimit) {
			$file = $queue.Dequeue()
			$running.Add([pscustomobject]@{ File = $file; Run = Start-Native $gh @('api', '-H', 'Accept: application/vnd.github.raw+json', "repos/$Repository/git/blobs/$($file.Blob)") })
		}
		$done = $running[0]
		$running.RemoveAt(0)
		$result = Complete-Native $done.Run
		if ($result.Code -eq 0) {
			[IO.File]::WriteAllBytes($done.File.HeadTarget, $result.Bytes)
			$done.File.HeadFile = $done.File.HeadName
		} else {
			Add-Problem 'head' $done.File.Path "GitHub could not return $($done.File.Path) at the head: $(Get-FirstLine $result.Error)"
		}
	}
}

# ---- Markdown ----

function Format-Utc {
	param([string]$Value)
	if (-not $Value) { return $null }
	$styles = [Globalization.DateTimeStyles]::AssumeUniversal -bor [Globalization.DateTimeStyles]::AdjustToUniversal
	[datetime]::Parse($Value, $invariant, $styles).ToString('yyyy-MM-dd HH:mm', $invariant) + ' UTC'
}

# A text as a Markdown quote: its headings and lists stay inside the quote.
function Format-Quote {
	param([string]$Text)
	$text = (($Text ?? '') -replace "`r`n?", "`n").TrimEnd()
	if (-not $text.Trim()) { return '> No text.' }
	@($text -split "`n" | ForEach-Object { if ($_) { "> $_" } else { '>' } }) -join "`n"
}

# A Markdown text below a heading of level 2: its headings move down two levels, to 6 at most, outside code blocks.
function ConvertTo-SectionMarkdown {
	param([string]$Text)
	$fence = $null
	$lines = foreach ($line in ((($Text ?? '') -replace "`r`n?", "`n") -split "`n")) {
		if ($fence) {
			if ($line -match "^\s{0,3}$([regex]::Escape($fence))") { $fence = $null }
		} elseif ($line -match '^\s{0,3}(```|~~~)') {
			$fence = $Matches[1]
		} elseif ($line -match '^(#{1,6})(\s.*)?$') {
			$line = ('#' * [Math]::Min(6, $Matches[1].Length + 2)) + $Matches[2]
		}
		$line
	}
	($lines -join "`n").Trim()
}

# A code fence that no line of the text closes.
function Get-Fence {
	param([string[]]$Lines)
	$fence = '```'
	while (@($Lines | Where-Object { $_ -match "^\s*$fence" }).Count) { $fence += '`' }
	$fence
}

function Format-Author {
	param([object]$Author)
	if (-not $Author) { return 'ghost' }
	if ($Author.__typename -eq 'Bot') { "$($Author.login) (bot)" } else { $Author.login }
}

function Format-Count {
	param([int]$Count, [string]$Noun)
	"$Count $Noun$(if ($Count -ne 1) { 's' })"
}

function Format-Range {
	param([object]$Start, [object]$End)
	if ($Start -and $End -and $Start -ne $End) { "lines $Start-$End" } else { "line $End" }
}

$reviewStates = @{ APPROVED = 'approved'; CHANGES_REQUESTED = 'changes requested'; COMMENTED = 'commented'; DISMISSED = 'dismissed'; PENDING = 'pending' }

# The state of each reviewer, as GitHub shows it: the last approval, change request, or dismissal, or else a comment.
function Get-ReviewerStates {
	param([object[]]$Reviews)
	$states = [ordered]@{}
	foreach ($review in @($Reviews | Where-Object { $_.state -ne 'PENDING' } | Sort-Object { $_.submittedAt })) {
		$login = Format-Author $review.author
		if ($review.state -ne 'COMMENTED' -or -not $states.Contains($login)) { $states[$login] = $review.state }
	}
	$states
}

function Get-CheckResult {
	param([object]$Context)
	if ($Context.__typename -eq 'CheckRun') {
		if ($Context.status -ne 'COMPLETED') { return 'PENDING' }
		return $Context.conclusion ?? 'PENDING'
	}
	if ($Context.state -in 'PENDING', 'EXPECTED') { 'PENDING' } else { $Context.state }
}

function Format-ChecksLine {
	param([object]$Rollup)
	if (-not $Rollup) { return 'Checks: none.' }
	$contexts = @($Rollup.contexts.nodes)
	$groups = $contexts | Group-Object { Get-CheckResult $_ } | Sort-Object { $_.Name -ne 'SUCCESS' }, Name
	$parts = foreach ($group in $groups) {
		$text = "$($group.Count) $($group.Name.ToLowerInvariant())"
		if ($group.Name -notin 'SUCCESS', 'SKIPPED', 'NEUTRAL') {
			$names = foreach ($context in $group.Group) {
				$name = $context.name ?? $context.context
				$url = $context.detailsUrl ?? $context.targetUrl
				if ($url) { "[$name]($url)" } else { $name }
			}
			$text += " ($($names -join ', '))"
		}
		$text
	}
	"Checks: $($Rollup.state.ToLowerInvariant())$(if ($parts) { " ($($parts -join ', '))" })."
}

# The text of the status of the changes since an earlier head.
function Format-SinceStatus {
	param([object]$Since)
	switch ($Since.Status) {
		'same' { 'The head is the same commit: nothing changed.' }
		'ahead' { "The head has $(Format-Count $Since.Commits.Count 'new commit') after it." }
		'rewritten' {
			$diff = if ($Since.Diff) { ' The diff goes from the earlier head to the head.' } else { ' The copy has no diff from it.' }
			"It is not in the history of the head: the history was rewritten, such as by a rebase or a force push. Review the whole pull request again.$diff"
		}
		default { 'GetPR could not read the changes since it: see the problems.' }
	}
}

# The section of PR.md on the changes since an earlier head.
function Format-SinceMarkdown {
	param([object]$Data, [object]$Since)
	$lines = [System.Collections.Generic.List[string]]::new()
	$lines.Add("## Changes since $($Since.Oid.Substring(0, [Math]::Min(10, $Since.Oid.Length)))")
	$lines.Add('')
	$lines.Add("- Earlier head: $($Since.Oid). $(Format-SinceStatus $Since)")
	if ($Since.MergeBaseChanged) {
		$lines.Add("- Merge base: $($Since.MergeBase) then, another one now: the base branch was merged into the pull request, or the pull request was rebased. The diff has only the files of the pull request, then and now, and these files can also have changes of the base branch.")
	} elseif ($null -eq $Since.MergeBaseChanged -and $Since.Diff) {
		$lines.Add('- Merge base: not known. The diff has only the files of the pull request, then and now.')
	}
	if ($Since.Diff) {
		$from = if ($Since.Source -eq 'local') { 'the local clone' } else { 'GitHub' }
		$lines.Add("- Diff: [since/Since.diff](since/Since.diff), from $from. Each file has its diff since the earlier head in ``since\``.")
		$lines.Add('')
		if (-not @($Since.Files).Count) {
			$lines.Add('No file of the pull request changed.')
		} else {
			$lines.Add('| # | Change | File | Lines | Diff |')
			$lines.Add('| --- | --- | --- | --- | --- |')
			foreach ($file in @($Since.Files | Sort-Object Index)) {
				$path = if ($file.PreviousPath) { "``$($file.PreviousPath)`` -> ``$($file.Path)``" } else { "``$($file.Path)``" }
				if (-not $file.InPullRequest) { $path += ' (not in the pull request any more)' }
				$size = if ($file.Binary) { 'binary' } else { "+$($file.Additions) -$($file.Deletions)" }
				$diff = if ($file.DiffFile) { "[diff]($($file.DiffFile))" } else { '' }
				$lines.Add("| $($file.Index) | $($file.Status) | $path | $size | $diff |")
			}
		}
	}
	if (@($Since.Commits).Count) {
		$lines.Add('')
		$lines.Add('New commits:')
		$lines.Add('')
		$byOid = @{}
		foreach ($item in $Data.Commits) { $byOid[$item.commit.oid] = $item.commit }
		foreach ($oid in $Since.Commits) {
			$commit = $byOid[$oid]
			$lines.Add($(if ($commit) { "- ``$($oid.Substring(0, 10))`` $((Format-Utc $commit.authoredDate) -replace ' UTC$'), $($commit.author.name): $($commit.messageHeadline)" } else { "- ``$($oid.Substring(0, 10))``" }))
		}
	}
	$lines -join "`n"
}

function Format-PrMarkdown {
	param([object]$Data, [object]$Changes, [object[]]$Files, [object]$Counts, [object]$Since)
	$pr = $Data.PullRequest
	$lines = [System.Collections.Generic.List[string]]::new()
	$lines.Add("# $($Data.Repository)#$($pr.number): $($pr.title)")
	$lines.Add('')
	$lines.Add("- Link: $($pr.url)")
	$state = $pr.state.ToLowerInvariant() + $(if ($pr.isDraft) { ', draft' })
	$times = @("created $(Format-Utc $pr.createdAt)", "updated $(Format-Utc $pr.updatedAt)")
	if ($pr.mergedAt) { $times += "merged $(Format-Utc $pr.mergedAt)" } elseif ($pr.closedAt) { $times += "closed $(Format-Utc $pr.closedAt)" }
	$lines.Add("- State: $state, by $(Format-Author $pr.author), $($times -join ', ')")
	$fork = if ($pr.isCrossRepository) { " of $($pr.headRepository.nameWithOwner ?? 'a deleted fork')" }
	$lines.Add("- Branches: ``$($pr.headRefName)``$fork into ``$($pr.baseRefName)``")
	$lines.Add("- Commits: head $($pr.headRefOid), base $($pr.baseRefOid)$(if ($Changes.MergeBase) { ", merge base $($Changes.MergeBase)" })")
	$lines.Add("- Size: $(Format-Count $pr.changedFiles 'file'), +$($pr.additions) -$($pr.deletions), $(Format-Count $Data.Commits.Count 'commit')")
	$labels = @($pr.labels.nodes | ForEach-Object name)
	if ($labels.Count) { $lines.Add("- Labels: $($labels -join ', ')") }
	$issues = @($pr.closingIssuesReferences.nodes | ForEach-Object { "[#$($_.number)]($($_.url)) $($_.title)" })
	if ($issues.Count) { $lines.Add("- Closes: $($issues -join '; ')") }
	$lines.Add("- Mergeable: $($pr.mergeable.ToLowerInvariant()); review decision: $(if ($pr.reviewDecision) { $pr.reviewDecision.ToLowerInvariant().Replace('_', ' ') } else { 'none' })")
	$states = Get-ReviewerStates $Data.Reviews
	$reviewParts = @(foreach ($state in 'APPROVED', 'CHANGES_REQUESTED', 'COMMENTED', 'DISMISSED') {
		$names = @($states.Keys | Where-Object { $states[$_] -eq $state })
		if ($names.Count) { "$($reviewStates[$state]): $($names -join ', ')" }
	})
	$requested = @($pr.reviewRequests.nodes | ForEach-Object { $_.requestedReviewer.login ?? $_.requestedReviewer.slug } | Where-Object { $_ })
	if ($requested.Count) { $reviewParts += "requested: $($requested -join ', ')" }
	$lines.Add("- Reviews: $(if ($reviewParts.Count) { $reviewParts -join '; ' } else { 'none' })")
	$lines.Add("- $(Format-ChecksLine (@($pr.commits.nodes)[0].commit.statusCheckRollup))")
	$lines.Add("- Review threads: $($Counts.Open) open ($($Counts.OpenOutdated) of them outdated), $($Counts.Resolved) resolved: [Threads.md](Threads.md)")
	$lines.Add("- Conversation: $(Format-Count $Counts.Comments 'comment'), $(Format-Count $Counts.ReviewTexts 'review text'): [Conversation.md](Conversation.md)")
	$from = if ($Changes.Source -eq 'local') { "the local clone ``$($Changes.Clone)``, from the merge base to the head" } else { 'GitHub' }
	$lines.Add("- Diff: [diff/PR.diff](diff/PR.diff), from $from. Each file has its diff in ``diff\``, and its file at the head in ``head\``.")
	if ($Since) {
		$anchor = "changes-since-$($Since.Oid.Substring(0, [Math]::Min(10, $Since.Oid.Length)))"
		$lines.Add("- Since the earlier head $($Since.Oid): $(Format-SinceStatus $Since) [Changes since](#$anchor)")
	}
	$lines.Add('')
	$lines.Add('## Description')
	$lines.Add('')
	$description = ConvertTo-SectionMarkdown $pr.body
	$lines.Add($(if ($description) { $description } else { 'No description.' }))
	$lines.Add('')
	$lines.Add('## Files')
	$lines.Add('')
	$lines.Add('Change: A added, D deleted, M modified, R renamed, C copied, T another type.')
	$lines.Add('')
	# With the changes since an earlier head, the column Since links the diff of each file that changed since then.
	$withSince = [bool]$Since.Diff
	$lines.Add("| # | Change | File | Lines | Open threads | Diff | Head |$(if ($withSince) { ' Since |' })")
	$lines.Add("| --- | --- | --- | --- | --- | --- | --- |$(if ($withSince) { ' --- |' })")
	foreach ($file in $Files) {
		$path = if ($file.PreviousPath) { "``$($file.PreviousPath)`` -> ``$($file.Path)``" } else { "``$($file.Path)``" }
		$size = if ($file.Binary) { 'binary' } else { "+$($file.Additions) -$($file.Deletions)" }
		$diff = if ($file.DiffFile) { "[diff]($($file.DiffFile))" } else { '' }
		$head = if ($file.HeadFile) { "[head]($($file.HeadFile))" } else { '' }
		$sinceCell = if ($withSince) { " $(if ($file.SinceFile) { "[since]($($file.SinceFile))" }) |" }
		$lines.Add("| $($file.Index) | $($file.Status) | $path | $size | $(if ($file.OpenThreads) { $file.OpenThreads }) | $diff | $head |$sinceCell")
	}
	$lines.Add('')
	if ($Since) {
		$lines.Add((Format-SinceMarkdown $Data $Since))
		$lines.Add('')
	}
	$lines.Add('## Commits')
	$lines.Add('')
	if (-not $Data.Commits.Count) { $lines.Add('No commits.') }
	foreach ($item in $Data.Commits) {
		$commit = $item.commit
		$who = $commit.author.name + $(if ($commit.author.user.login) { " ($($commit.author.user.login))" })
		$merge = if ($commit.parents.totalCount -gt 1) { ' (merge)' }
		$lines.Add("- ``$($commit.oid.Substring(0, 10))`` $((Format-Utc $commit.authoredDate) -replace ' UTC$'), $($who): $($commit.messageHeadline)$merge")
	}
	if ($problems.Count) {
		$lines.Add('')
		$lines.Add('## Problems')
		$lines.Add('')
		foreach ($problem in $problems) { $lines.Add("- $($problem.message)") }
	}
	($lines -join "`n") + "`n"
}

function Format-ThreadsMarkdown {
	param([object]$Data, [object[]]$Threads, [object]$Counts)
	$lines = [System.Collections.Generic.List[string]]::new()
	$lines.Add("# Review threads of $($Data.Repository)#$($Data.PullRequest.number)")
	$lines.Add('')
	$lines.Add("$($Counts.Open) open ($($Counts.OpenOutdated) of them outdated), $($Counts.Resolved) resolved.")
	$lines.Add('A line is a line of the file at the head; "base" marks a line of the file before the change.')
	$lines.Add('An outdated thread gives its line in an earlier commit: the code at the line changed after the comment.')
	$lines.Add('The number of a file is its number in the table of PR.md. Reply to a thread, or resolve it, with its ID.')
	foreach ($section in @(@{ Title = 'Open threads'; Resolved = $false }, @{ Title = 'Resolved threads'; Resolved = $true })) {
		$group = @($Threads | Where-Object { [bool]$_.Thread.isResolved -eq $section.Resolved })
		$lines.Add('')
		$lines.Add("## $($section.Title)")
		if (-not $group.Count) {
			$lines.Add('')
			$lines.Add('None.')
			continue
		}
		$path = $null
		foreach ($item in $group) {
			$thread = $item.Thread
			if ($thread.path -ne $path) {
				$path = $thread.path
				$lines.Add('')
				$lines.Add("### $(if ($item.File) { "$($item.File.Index). " })``$path``")
			}
			$where = if ($thread.subjectType -eq 'FILE') {
				'The file'
			} elseif ($thread.isOutdated) {
				"Outdated, $(Format-Range $thread.originalStartLine $thread.originalLine)"
			} else {
				((Format-Range $thread.startLine $thread.line) -creplace '^l', 'L') + $(if ($thread.diffSide -eq 'LEFT') { ' (base)' })
			}
			$state = if ($thread.isResolved) { ", resolved$(if ($thread.resolvedBy) { " by $($thread.resolvedBy.login)" })" }
			$lines.Add('')
			$lines.Add("#### $where$state")
			$lines.Add('')
			$lines.Add("Thread ID: ``$($thread.id)``")
			$context = @(Get-ThreadContext $thread)
			if ($context.Count) {
				$fence = Get-Fence $context
				$lines.Add('')
				$lines.Add("$($fence)diff")
				foreach ($line in $context) { $lines.Add($line) }
				$lines.Add($fence)
			}
			foreach ($comment in @($thread.comments.nodes)) {
				$pending = if ($comment.state -eq 'PENDING') { ', pending: not submitted yet' }
				$lines.Add('')
				$lines.Add("**$(Format-Author $comment.author)**, $(Format-Utc $comment.createdAt)$($pending):")
				$lines.Add('')
				$lines.Add((Format-Quote $comment.body))
			}
		}
	}
	($lines -join "`n") + "`n"
}

# The end of the diff of a thread at its lines: GitHub gives the hunk up to the last line of the comment.
function Get-ThreadContext {
	param([object]$Thread)
	$hunk = @($Thread.hunk.nodes)[0].diffHunk
	if (-not $hunk) { return }
	$lines = @((($hunk -replace "`r`n?", "`n").TrimEnd("`n") -split "`n") | Select-Object -Skip 1)
	$start = if ($Thread.isOutdated) { $Thread.originalStartLine } else { $Thread.startLine }
	$end = if ($Thread.isOutdated) { $Thread.originalLine } else { $Thread.line }
	$range = if ($start -and $end -and $end -ge $start) { $end - $start + 1 } else { 1 }
	$lines | Select-Object -Last ([Math]::Min($contextLines, $range + 3))
}

function Format-ConversationMarkdown {
	param([object]$Data)
	$entries = @(
		foreach ($comment in $Data.Comments) { [pscustomobject]@{ Time = $comment.createdAt; Author = $comment.author; Kind = 'comment'; Body = $comment.body; Hidden = $(if ($comment.isMinimized) { $comment.minimizedReason ?? 'hidden' }) } }
		foreach ($review in $Data.Reviews) {
			if ($review.state -eq 'PENDING' -or -not "$($review.body)".Trim()) { continue }
			[pscustomobject]@{ Time = $review.submittedAt; Author = $review.author; Kind = "review: $($reviewStates[$review.state] ?? $review.state)"; Body = $review.body; Hidden = $null }
		}
	) | Sort-Object Time
	$lines = [System.Collections.Generic.List[string]]::new()
	$lines.Add("# Conversation of $($Data.Repository)#$($Data.PullRequest.number)")
	$lines.Add('')
	$lines.Add('The comments of the pull request and the texts of the reviews. Threads.md has the comments at the lines of the files.')
	if (-not $entries.Count) {
		$lines.Add('')
		$lines.Add('No comments.')
	}
	foreach ($entry in $entries) {
		$lines.Add('')
		$lines.Add("## $(Format-Utc $entry.Time), $(Format-Author $entry.Author), $($entry.Kind)")
		$lines.Add('')
		$lines.Add($(if ($entry.Hidden) { "Hidden on GitHub: $($entry.Hidden.ToLowerInvariant())." } else { Format-Quote $entry.Body }))
	}
	($lines -join "`n") + "`n"
}

# ---- pr.json ----

function Format-PrJson {
	param([object]$Data, [object]$Changes, [object[]]$Files, [object[]]$Threads, [object]$Since)
	$pr = $Data.PullRequest
	$rollup = @($pr.commits.nodes)[0].commit.statusCheckRollup
	$json = [ordered]@{
		schemaVersion = 1
		createdAt = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', $invariant)
		pullRequest = [ordered]@{
			repository = $Data.Repository; number = $pr.number; id = $pr.id; url = $pr.url; title = $pr.title; body = $pr.body
			state = $pr.state; isDraft = $pr.isDraft; author = $pr.author.login
			createdAt = $pr.createdAt; updatedAt = $pr.updatedAt; closedAt = $pr.closedAt; mergedAt = $pr.mergedAt
			baseRef = $pr.baseRefName; headRef = $pr.headRefName; baseOid = $pr.baseRefOid; headOid = $pr.headRefOid; mergeBaseOid = $Changes.MergeBase
			isCrossRepository = $pr.isCrossRepository; headRepository = $pr.headRepository.nameWithOwner
			mergeable = $pr.mergeable; reviewDecision = $pr.reviewDecision; additions = $pr.additions; deletions = $pr.deletions; changedFiles = $pr.changedFiles
			labels = @($pr.labels.nodes | ForEach-Object name)
			reviewRequests = @($pr.reviewRequests.nodes | ForEach-Object { $_.requestedReviewer.login ?? $_.requestedReviewer.slug } | Where-Object { $_ })
			closingIssues = @($pr.closingIssuesReferences.nodes | ForEach-Object { [ordered]@{ number = $_.number; title = $_.title; url = $_.url } })
		}
		source = [ordered]@{ diff = $Changes.Source; clone = $Changes.Clone }
		files = @($Files | ForEach-Object {
			[ordered]@{ index = $_.Index; status = $_.Status; path = $_.Path; previousPath = $_.PreviousPath; additions = $_.Additions; deletions = $_.Deletions; binary = $_.Binary; diff = $_.DiffFile; head = $_.HeadFile; openThreads = $_.OpenThreads; since = $_.SinceFile }
		})
		# The changes since an earlier head, with -Since: status is same, ahead, rewritten, or unknown.
		since = $(if ($Since) {
			[ordered]@{
				oid = $Since.Oid; status = $Since.Status; source = $Since.Source; mergeBase = $Since.MergeBase; mergeBaseChanged = $Since.MergeBaseChanged
				commits = @($Since.Commits); diff = $(if ($Since.Diff) { 'since/Since.diff' })
				files = @($Since.Files | Sort-Object Index | ForEach-Object {
					[ordered]@{ index = $_.Index; status = $_.Status; path = $_.Path; previousPath = $_.PreviousPath; additions = $_.Additions; deletions = $_.Deletions; binary = $_.Binary; diff = $_.DiffFile; inPullRequest = $_.InPullRequest }
				})
			}
		})
		commits = @($Data.Commits | ForEach-Object {
			$commit = $_.commit
			[ordered]@{ oid = $commit.oid; headline = $commit.messageHeadline; message = $commit.message; authoredDate = $commit.authoredDate; author = $commit.author.name; login = $commit.author.user.login; isMerge = $commit.parents.totalCount -gt 1 }
		})
		threads = @($Threads | ForEach-Object {
			$thread = $_.Thread
			[ordered]@{
				id = $thread.id; file = $(if ($_.File) { $_.File.Index }); path = $thread.path; subjectType = $thread.subjectType
				line = $thread.line; startLine = $thread.startLine; originalLine = $thread.originalLine; originalStartLine = $thread.originalStartLine
				side = $thread.diffSide; startSide = $thread.startDiffSide; isResolved = $thread.isResolved; isOutdated = $thread.isOutdated; resolvedBy = $thread.resolvedBy.login
				comments = @($thread.comments.nodes | ForEach-Object {
					[ordered]@{ id = $_.id; databaseId = $_.databaseId; author = $_.author.login; authorType = $_.author.__typename; body = $_.body; createdAt = $_.createdAt; url = $_.url; state = $_.state; commit = $_.commit.oid; originalCommit = $_.originalCommit.oid; replyTo = $_.replyTo.databaseId }
				})
			}
		})
		reviews = @($Data.Reviews | ForEach-Object {
			[ordered]@{ id = $_.id; databaseId = $_.databaseId; author = $_.author.login; authorType = $_.author.__typename; state = $_.state; body = $_.body; submittedAt = $_.submittedAt; url = $_.url; commit = $_.commit.oid }
		})
		comments = @($Data.Comments | ForEach-Object {
			[ordered]@{ id = $_.id; databaseId = $_.databaseId; author = $_.author.login; authorType = $_.author.__typename; body = $_.body; createdAt = $_.createdAt; url = $_.url; isMinimized = $_.isMinimized; minimizedReason = $_.minimizedReason }
		})
		checks = $(if ($rollup) {
			[ordered]@{ state = $rollup.state; contexts = @($rollup.contexts.nodes | ForEach-Object {
				[ordered]@{ kind = $_.__typename; name = $_.name ?? $_.context; result = Get-CheckResult $_; url = $_.detailsUrl ?? $_.targetUrl; description = $_.description }
			}) }
		})
		problems = @($problems)
	}
	(ConvertTo-Json -InputObject $json -Depth 10) + "`n"
}

# ---- Folder ----

# The copy goes into the folder <number>.new next to the folder of the pull request, and replaces that folder only when it
# is complete: a run that stops, also when another program ends it, leaves the earlier copy as it was. The names have a
# random part only when a folder of an earlier run stays, because only one run writes the copy at a time, and the paths
# of the copy stay short.
function Remove-CopyLeftovers {
	param([string]$Path)
	$leaf = Split-Path -Leaf $Path
	$leftovers = @(Get-ChildItem -LiteralPath (Split-Path -Parent $Path) -Directory -Filter "$leaf.*" -ErrorAction SilentlyContinue |
		Where-Object { $_.Name -match "^$([regex]::Escape($leaf))\.(?:new|old)(?:-[0-9a-f]{8})?$" })
	# A run that stopped between its two renames left the earlier copy only as <number>.old: it comes back.
	if (-not (Test-Path -LiteralPath $Path)) {
		$earlier = @($leftovers | Where-Object { $_.Name -match '\.old(?:-[0-9a-f]{8})?$' -and (Test-Path -LiteralPath (Join-Path $_.FullName 'pr.json')) } | Sort-Object LastWriteTimeUtc -Descending) | Select-Object -First 1
		if ($earlier) { try { [IO.Directory]::Move($earlier.FullName, $Path) } catch { } }
	}
	foreach ($leftover in $leftovers) {
		if (Test-Path -LiteralPath $leftover.FullName) { Remove-Item -LiteralPath $leftover.FullName -Recurse -Force -ErrorAction SilentlyContinue }
	}
}

# Renames a folder. A virus scanner or a search indexer can keep a new file open for a moment, so a failed rename comes
# again for 3 seconds. A rename fails with nothing changed.
function Move-CopyDirectory {
	param([string]$From, [string]$To)
	$deadline = [datetime]::UtcNow.AddSeconds(3)
	while ($true) {
		try {
			[IO.Directory]::Move($From, $To)
			return
		} catch {
			if ([datetime]::UtcNow -ge $deadline -or -not ($_.Exception.InnerException -is [IO.IOException] -or $_.Exception.InnerException -is [UnauthorizedAccessException])) { throw }
			Start-Sleep -Milliseconds 200
		}
	}
}

# Puts the new copy in the place of the folder of the pull request. A rename fails while a program has the folder or a
# file in it open.
function Publish-CopyFolder {
	param([string]$Path, [string]$New)
	$earlier = "$Path.old"
	# A folder of an earlier run that a program keeps open stays; the next run deletes it.
	if (Test-Path -LiteralPath $earlier) { $earlier = "$Path.old-$([guid]::NewGuid().ToString('N').Substring(0, 8))" }
	if (Test-Path -LiteralPath $Path -PathType Container) {
		try {
			Move-CopyDirectory $Path $earlier
		} catch {
			throw "Cannot replace $Path, because a program has the folder or a file in it open. Close it, and try again. $(Get-InnermostMessage $_.Exception)"
		}
	}
	try {
		Move-CopyDirectory $New $Path
	} catch {
		if (Test-Path -LiteralPath $earlier) { try { [IO.Directory]::Move($earlier, $Path) } catch { } }
		throw "Cannot put the new copy into $Path. $(Get-InnermostMessage $_.Exception)"
	}
	if (Test-Path -LiteralPath $earlier) {
		Remove-Item -LiteralPath $earlier -Recurse -Force -ErrorAction SilentlyContinue
		if (Test-Path -LiteralPath $earlier) { Write-Problem "GetPR could not delete $earlier, the folder of the earlier run. The next run deletes it." }
	}
}

# Writes the diffs of the changes since an earlier head into since\. A file of the pull request keeps its number in the
# table of PR.md; a file that is not in the pull request any more gets a number after the table.
function Write-SinceFiles {
	param([string]$Folder, [object[]]$Files, [object]$Since, [int]$Width)
	if (-not $Since.Diff) { return }
	$null = New-Item -ItemType Directory -Path (Join-Path $Folder 'since')
	[IO.File]::WriteAllBytes((Join-Path $Folder 'since\Since.diff'), [byte[]]$Since.Diff)
	$byPath = @{}
	foreach ($file in $Files) { $byPath[$file.Path] = $file }
	$next = $Files.Count
	foreach ($file in @($Since.Files | Sort-Object { if ($byPath[$_.Path]) { $byPath[$_.Path].Index } else { [int]::MaxValue } }, Path)) {
		$match = $byPath[$file.Path]
		$file.Index = if ($match) { $match.Index } else { ++$next }
		if (-not $file.DiffBytes) { continue }
		$name = Get-CopyName $file.Index $Width $file.Path '.diff'
		[IO.File]::WriteAllBytes((Join-Path $Folder "since\$name"), [byte[]]$file.DiffBytes)
		$file.DiffFile = "since/$name"
		if ($match) { $match.SinceFile = $file.DiffFile }
	}
}

# Writes the copy into the folder.
function Write-CopyFiles {
	param([string]$Folder, [object]$Data, [object]$Changes, [object]$Since)
	$files = @($Changes.Files)
	$width = [Math]::Max(3, "$($files.Count)".Length)
	$null = New-Item -ItemType Directory -Path (Join-Path $Folder 'diff'), (Join-Path $Folder 'head')
	[IO.File]::WriteAllBytes((Join-Path $Folder 'diff\PR.diff'), [byte[]]$Changes.Diff)
	for ($index = 0; $index -lt $files.Count; $index++) {
		$file = $files[$index]
		$file.Index = $index + 1
		if ($file.DiffBytes) {
			$name = Get-CopyName $file.Index $width $file.Path '.diff'
			[IO.File]::WriteAllBytes((Join-Path $Folder "diff\$name"), [byte[]]$file.DiffBytes)
			$file.DiffFile = "diff/$name"
		}
		$file.HeadName = "head/$(Get-CopyName $file.Index $width $file.Path '')"
		$file.HeadTarget = Join-Path $Folder ($file.HeadName -replace '/', [IO.Path]::DirectorySeparatorChar)
	}
	if ($Since) { Write-SinceFiles $Folder $files $Since $width }
	# A deleted or binary file has no head file.
	$heads = @($files | Where-Object { $_.Status -ne 'D' -and -not $_.Binary })
	Write-Info "Writing $($heads.Count) files at the head..."
	if ($Changes.Source -eq 'local') {
		Save-LocalHeadFiles $Changes.Clone $Data.PullRequest.headRefOid $heads
	} else {
		Save-GitHubHeadFiles $Data.Repository @($heads | Where-Object Blob)
	}
	# The threads by file, in the order of the table, then by line.
	$byPath = @{}
	foreach ($file in $files) { $byPath[$file.Path] = $file }
	$threads = @($Data.Threads | ForEach-Object {
		$file = $byPath[$_.path]
		if ($file -and -not $_.isResolved) { $file.OpenThreads++ }
		[pscustomobject]@{ Thread = $_; File = $file }
	} | Sort-Object { if ($_.File) { $_.File.Index } else { [int]::MaxValue } }, { $_.Thread.path }, { [int]($_.Thread.line ?? $_.Thread.originalLine ?? 0) })
	$counts = [pscustomobject]@{
		Open = @($threads | Where-Object { -not $_.Thread.isResolved }).Count
		OpenOutdated = @($threads | Where-Object { -not $_.Thread.isResolved -and $_.Thread.isOutdated }).Count
		Resolved = @($threads | Where-Object { $_.Thread.isResolved }).Count
		Comments = @($Data.Comments).Count
		ReviewTexts = @($Data.Reviews | Where-Object { $_.state -ne 'PENDING' -and "$($_.body)".Trim() }).Count
	}
	[IO.File]::WriteAllText((Join-Path $Folder 'Threads.md'), (Format-ThreadsMarkdown $Data $threads $counts), $utf8)
	[IO.File]::WriteAllText((Join-Path $Folder 'Conversation.md'), (Format-ConversationMarkdown $Data), $utf8)
	[IO.File]::WriteAllText((Join-Path $Folder 'PR.md'), (Format-PrMarkdown $Data $Changes $files $counts $Since), $utf8)
	[IO.File]::WriteAllText((Join-Path $Folder 'pr.json'), (Format-PrJson $Data $Changes $files $threads $Since), $utf8)
}

# The start of the run, for Test-KeepEarlierCopy.
$runStarted = [datetime]::UtcNow

# A copy of the same head that another run wrote during this run stays when it has more, such as the copy of AspectReview
# while GetContext saves its copies: the changes since an earlier head, which only AspectReview asks for, or the diffs
# of all files from the local clone, when this copy comes from GitHub.
function Test-KeepEarlierCopy {
	param([string]$Folder, [object]$Data, [object]$Changes, [object]$Since)
	$local = $Changes.Source -eq 'local'
	if ($local -and $Since) { return $false }
	$path = Join-Path $Folder 'pr.json'
	if (-not (Test-Path -LiteralPath $path)) { return $false }
	try { $earlier = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -DateKind String } catch { return $false }
	$created = [datetime]::MinValue
	$recent = $earlier.pullRequest.headOid -eq $Data.PullRequest.headRefOid -and
		[datetime]::TryParse([string]$earlier.createdAt, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal, [ref]$created) -and
		$created -ge $runStarted.AddSeconds(-1)
	if (-not $recent) { return $false }
	$earlierLocal = $earlier.source.diff -eq 'local'
	$earlierSince = [bool]$earlier.since
	($earlierSince -and -not $Since) -or ($earlierLocal -and -not $local -and ($earlierSince -or -not $Since))
}

# Replaces the folder of the pull request with the new copy. A run for a pull request that another run writes waits.
function Save-Copy {
	param([object]$Data, [object]$Changes, [object]$Since)
	$owner, $name = $Data.Repository -split '/', 2
	$folder = if ($Job) {
		# The folder of the job names the repository by its name only: the jobs are of one organization.
		Join-Path (Get-JobFolder $Job (Get-JobTitle $Job $Data.PullRequest.title)) "GitHub.PRs\$name\$($Data.PullRequest.number)"
	} else {
		Join-Path (Get-WorkDataFolder) "GitHub.PRs\$owner\$name\$($Data.PullRequest.number)"
	}
	# The lock of the folder: a reader of the copy waits for it too (Read-PullRequestCopy).
	$lock = Get-PullRequestCopyLock $folder
	$locked = $false
	try {
		try { $locked = $lock.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $locked = $true }
		if (-not $locked) { Write-Info "Waiting for another GetPR run of $($Data.Repository)#$($Data.PullRequest.number) to end..." }
		if (-not $locked) { $locked = Wait-PullRequestCopyLock $lock }
		Remove-CopyLeftovers $folder
		if (Test-KeepEarlierCopy $folder $Data $Changes $Since) {
			Write-Info "Another GetPR run saved a fuller copy of the same head during this run: it stays."
			return $folder
		}
		$new = "$folder.new"
		try {
			$null = New-Item -ItemType Directory -Path $new -Force
			Write-CopyFiles $new $Data $Changes $Since
			Publish-CopyFolder $folder $new
		} finally {
			# A virus scanner can keep a new file open for a moment; the next run deletes what stays.
			if (Test-Path -LiteralPath $new) { Remove-Item -LiteralPath $new -Recurse -Force -ErrorAction SilentlyContinue }
		}
	} finally {
		if ($locked) { $lock.ReleaseMutex() }
		$lock.Dispose()
	}
	$folder
}

# ---- Main ----

# The owner, the repository, and the number of the pull request in the argument.
function Resolve-PullRequestArgument {
	param([string]$Value)
	$value = $Value.Trim()
	if ($value -match '^https?://(?:www\.)?github\.com/([A-Za-z0-9-]+)/([A-Za-z0-9._-]+)/pull/(\d+)(?:[/?#]\S*)?$' -or $value -match '^([A-Za-z0-9-]+)/([A-Za-z0-9._-]+)#(\d+)$') {
		return [pscustomobject]@{ Owner = $Matches[1]; Name = $Matches[2]; Number = [int]$Matches[3] }
	}
	if ($value -match '^#?(\d+)$') {
		$number = [int]$Matches[1]
		# A number belongs to the repository of the current folder, as in gh.
		if ($git) {
			$result = Invoke-Native $git @('-C', (Get-Location -PSProvider FileSystem).ProviderPath, 'remote', 'get-url', 'origin')
			if ($result.Code -eq 0 -and $utf8.GetString($result.Bytes).Trim() -match 'github(?:\.com|-work|-personal)[:/]+([A-Za-z0-9-]+)/([A-Za-z0-9._-]+?)(?:\.git)?/?$') {
				return [pscustomobject]@{ Owner = $Matches[1]; Name = $Matches[2]; Number = $number }
			}
		}
		throw "The current folder is not a clone of a GitHub repository with the remote origin: give the link of the pull request, or owner/repo#$number."
	}
	throw "'$Value' is not a link of a GitHub pull request, owner/repo#123, or the number of a pull request."
}

if (-not $PullRequest) { throw 'Give a pull request: its link, such as https://github.com/owner/repo/pull/123, owner/repo#123, or its number in a clone of its repository. Run "GetPR -Help" for help.' }
$git = Find-Program 'git'
$target = Resolve-PullRequestArgument $PullRequest
if ($target.Number -lt 1) { throw "'$PullRequest' has no valid number of a pull request." }
if ($Job) {
	if ($Job.Trim() -notmatch '^(?:WI|CS|PRJ)\d{5,}$') { throw "'$Job' is not the number of an ediProd job, such as WI01118777." }
	$Job = $Job.Trim().ToUpperInvariant()
}
if ($Since) {
	if ($Since.Trim() -notmatch '^[0-9A-Fa-f]{7,40}$') { throw "'$Since' is not the SHA of a commit: give 7 to 40 hex digits." }
	$Since = $Since.Trim().ToLowerInvariant()
}
$gh = Find-Program 'gh'
if (-not $gh) { throw 'GetPR needs the GitHub CLI (gh) on PATH: https://cli.github.com' }

Write-Info "Reading $($target.Owner)/$($target.Name)#$($target.Number) from GitHub..."
$data = Read-PullRequestData $target.Owner $target.Name $target.Number
$owner, $name = $data.Repository -split '/', 2
$changes = Read-Changes $owner $name $target.Number $data.PullRequest
$sinceChanges = if ($Since) { Read-SinceChanges $owner $name $data $changes $Since }
$folder = Save-Copy $data $changes $sinceChanges
foreach ($problem in $problems) { if ($problem.part -ne 'local') { Write-Problem $problem.message } }
$folder
if ($Strict -and $problems.Count) { exit 2 }
# In the process of a caller, $LASTEXITCODE keeps the code of an earlier command unless the script sets it.
exit 0
