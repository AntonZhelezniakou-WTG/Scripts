<#
.SYNOPSIS
Deletes the merged local branches of a repository, with their worktrees. It also shows the local branches that origin
does not have.

.DESCRIPTION
Run DeleteMerged in the main copy or in a worktree of a repository, or press Alt+D in the list of branches. It works on
all local branches of the repository.
A branch is merged when:
  - GitHub has a merged pull request from the branch, and the pull request has the commit of the local branch. A squash
    merge counts too, and so does a pull request to another branch, such as a patch of Patchback to a release branch.
  - Or the main branch (master or main) has the commit of the branch: origin/<main branch>, which DeleteMerged fetches
    first, or the local one. The branch must have had commits of its own: its commit is not on the first-parent line
    of the main branch (a merge commit), or its reflog has a commit, a cherry-pick, a rebase, a revert, or a merge (a
    fast-forward of the main branch).
A branch with an open pull request is not merged. master, main, and the branch of origin/HEAD are never in the list.

Under the merged branches, a second part of the list shows the other local branches that origin does not have (git
ls-remote): a branch that was never pushed, or a branch that origin deleted, such as after a closed pull request. The
commits of such a branch that the main branch does not have go with it. Each of its lines tells the number of these
commits and the age of the last commit.

The list shows each branch with the reason and its checkout. The lines of worktrees are cyan, and the line of the branch
of the main copy is yellow, as in the list of branches. Space marks or clears a line, - clears all marks, + marks all
lines, Enter deletes the marked branches after one more question, Esc leaves. A line has no mark at the start when:
  - origin does not have the branch (the second part);
  - the checkout of the branch has changes: uncommitted or untracked files;
  - the branch is checked out in the main copy: DeleteMerged switches the main copy to the main branch first;
  - the commit of the branch is on the first-parent line of the main branch, and its reflog has no commit of its own
    ("no own commits"), such as a branch for work that did not start.
A branch is not in the list, with the reason under the list, when the current folder is in its worktree (Windows cannot
delete the folder of a console), when build2 builds in its checkout, or when a run of Patchback uses its release
worktree.

delete deletes each marked branch, as from the list of branches (delete.ps1 -Yes): a worktree in a new tab of Windows
Terminal or Rex, so that this console does not wait, and a branch without a worktree at once. delete still asks before it
deletes uncommitted changes or commits that origin/<branch> does not have. A release worktree stays: the worktree with
the mark of Patchback, or the worktree of a branch whose pull request went to a release branch (releases/...) or whose
name starts with qgl-patcher/. Its bin is of the release, and a new one takes a long sync. DeleteMerged detaches its
HEAD, which changes no file, and deletes only the branch of the patch. The next Patchback switches the worktree to its
release branch.

With -NonInteractive, DeleteMerged shows the list without fzf and asks nothing. It deletes the branches that the list
marks at the start, or the branches of -Branch, in this console (delete.ps1 -NonInteractive). A branch with uncommitted
changes or with commits that origin/<branch> does not have stays, and so does a worktree whose folder a process holds.
A branch that origin does not have stays too: its commits would go without a person.

DeleteMerged changes nothing on origin or GitHub. It does not run in a baseline. Without GitHub (no gh, or origin is not
on GitHub), it finds only the branches that the main branch has.

The exit code is the number of the branches to delete that DeleteMerged did not delete in this console: with
-NonInteractive, also the branches that stay and the names of -Branch that are not in the list. A run without a console
ends with 1, unless it has -NonInteractive or -WhatIf.

.PARAMETER WorkDir
A folder in the repository. Default: the current folder.

.PARAMETER Branch
The branches to mark at the start, instead of the usual marks. With -NonInteractive, the branches to delete. A comma
divides names in one argument, such as -Branch a,b from cmd.

.PARAMETER NonInteractive
Show the list without fzf, ask nothing, and delete the marked branches in this console, without a tab.

.PARAMETER WhatIf
Fetch the main branch, show the list with its marks, and delete nothing.

.PARAMETER Help
Show this help.
#>
param(
	[string]$WorkDir,
	[string[]]$Branch,
	[switch]$NonInteractive,
	[switch]$WhatIf,
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Common\common.ps1")

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	exit 0
}

# ---- The parts that a person does: the tests replace them ----

function Test-DeleteMergedConsole {
	-not [Console]::IsInputRedirected
}

# The keys of the lines that the user marks, or $null after Esc. An item has Key, Selected, Group, Kind, and Text.
function Select-MergedBranches {
	param([object[]]$Items)
	if (-not (Ensure-Fzf)) { throw "DeleteMerged needs fzf for its list." }
	$list = Get-MergedListLines $Items
	$start = if ($list.Marks.Count -eq $list.Lines.Count) { 'select-all' } else {
		# fzf marks the lines at the start through their positions, from 1. --sync: the list is there before start.
		(@($list.Marks | ForEach-Object { "pos($_)+select" }) + 'first') -join '+'
	}
	$fzfArgs = @(
		'--multi', '--sync', '--ansi', '--no-sort'
		'--style=minimal', '--height=80%', '--no-info', '--layout=reverse'
		'--pointer=>', '--gutter= ', '--marker=>'
		'--color=pointer:green,fg+:green:bold,bg+:-1'
		'--header=Space=toggle  -=none  +=all  Enter=delete  Esc=cancel'
		'--header-first'
		"--delimiter=`t"
		'--with-nth=1'
		"--bind=start:$start+hide-input"
		'--bind=space:toggle'
		'--bind=-:deselect-all'
		'--bind=+:select-all'
	)
	$ErrorActionPreference = "Continue"
	$lines = @($list.Lines | fzf @fzfArgs)
	$fzfExit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"
	if ($fzfExit -ne 0) { return $null }
	# The line before the second part has no key.
	, @($lines | ForEach-Object { ($_ -split "`t")[-1] } | Where-Object { $_ })
}

# ---- The list ----

# The lines of the list for fzf: the text in the color of its checkout, as in the list of branches (a worktree cyan, the
# main copy bold yellow), and the key after a tab. A line without a key comes before the branches that origin does not
# have. Returns Lines and Marks: the positions of the marked lines, from 1.
function Get-MergedListLines {
	param([object[]]$Items)
	$esc = [char]27
	$lines = [Collections.Generic.List[string]]::new()
	$marks = [Collections.Generic.List[int]]::new()
	$group = 'merged'
	foreach ($item in $Items) {
		if ($item.Group -ne $group) {
			$group = $item.Group
			$lines.Add("$esc[90m-- $(Get-LocalPartTitle) --$esc[0m`t")
		}
		$color = switch ($item.Kind) {
			'main' { "$esc[1m$esc[93m" }
			{ $_ -in 'worktree', 'release' } { "$esc[96m" }
			default { '' }
		}
		$lines.Add("$color$($item.Text)$(if ($color) { "$esc[0m" })`t$($item.Key)")
		if ($item.Selected) { $marks.Add($lines.Count) }
	}
	[pscustomobject]@{ Lines = $lines.ToArray(); Marks = $marks.ToArray() }
}

function Get-LocalPartTitle { 'Not merged, and origin does not have them: their own commits go with them' }

# The color of the line of an item in the console, or $null.
function Get-ItemColor {
	param([object]$Item)
	switch ($Item.Kind) {
		'main' { 'Yellow' }
		{ $_ -in 'worktree', 'release' } { 'Cyan' }
		default { $null }
	}
}

# Shows the list without fzf, with [x] for a marked line.
function Write-MergedList {
	param([object[]]$Items, [string]$Root)
	$merged = @($Items | Where-Object Group -eq 'merged')
	if ($merged.Count) { Write-Host "Merged branches of $Root (x: marked at the start):" }
	$group = 'merged'
	foreach ($item in $Items) {
		if ($item.Group -ne $group) {
			$group = $item.Group
			if ($merged.Count) { Write-Host "" }
			Write-Host "$(Get-LocalPartTitle) ($Root):"
		}
		$color = Get-ItemColor $item
		$colorArgs = if ($color) { @{ ForegroundColor = $color } } else { @{} }
		Write-Host "  [$(if ($item.Selected) { 'x' } else { ' ' })] $($item.Text)" @colorArgs
	}
}

# The age of a commit at the time (Unix seconds), as text.
function Format-CommitAge {
	param([long]$Time)
	$days = [long][Math]::Floor(([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - $Time) / 86400)
	if ($days -lt 1) { 'last commit today' }
	elseif ($days -lt 60) { "last commit $days day$(if ($days -ne 1) { 's' }) ago" }
	elseif ($days -lt 730) { "last commit $([long][Math]::Floor($days / 30)) months ago" }
	else { "last commit $([long][Math]::Floor($days / 365)) years ago" }
}

# ---- The branches ----

# Runs git in the current folder. Returns Code, Lines, and Text (the first line).
function Invoke-MergedGit {
	param([string[]]$Arguments)
	$ErrorActionPreference = 'Continue'
	$lines = @(git @Arguments 2>$null)
	$code = $LASTEXITCODE
	$ErrorActionPreference = 'Stop'
	[pscustomobject]@{ Code = $code; Lines = $lines; Text = "$($lines | Select-Object -First 1)".Trim() }
}

# The GitHub repository of origin as owner/name, or $null.
function Get-OriginGitHubName {
	$url = (Invoke-MergedGit @('remote', 'get-url', 'origin')).Text
	if ($url -match 'github\.com[:/]([^/]+)/([^/]+?)(?:\.git)?/?$') { return "$($Matches[1])/$($Matches[2])" }
	# An SSH host alias (git@github-work:Owner/Repo) does not name github.com: gh resolves it. A folder is not on GitHub.
	if ($url -notmatch '^(?:[\w.+-]+@[^:/\\]{2,}:|ssh://|https?://)') { return $null }
	$ErrorActionPreference = 'Continue'
	$name = "$(gh repo view --json nameWithOwner --jq .nameWithOwner 2>$null)".Trim()
	$ErrorActionPreference = 'Stop'
	if ($name -match '^[^/\s]+/[^/\s]+$') { $name }
}

# Sends a GraphQL request to GitHub and returns its data. The request goes as a JSON file: a branch name can hold quotes.
function Invoke-MergedGraphQL {
	param([string]$Query, [hashtable]$Variables)
	$file = Join-Path ([IO.Path]::GetTempPath()) "deletemerged-$([guid]::NewGuid().ToString('N')).json"
	try {
		[IO.File]::WriteAllText($file, (ConvertTo-Json -InputObject @{ query = $Query; variables = $Variables } -Depth 6 -Compress), [Text.UTF8Encoding]::new($false))
		$answer = Invoke-GitHubApi @('graphql', '--input', $file) 'return the pull requests of the branches'
	} finally {
		try { [IO.File]::Delete($file) } catch { }
	}
	if ($answer.errors) { throw "GitHub did not return the pull requests of the branches: $(@($answer.errors)[0].message)" }
	$answer.data
}

# The pull requests of the repository from each branch, by the name of the branch, the newest first: Number, State,
# Cross (from a fork), Head, Base, and Commits (the last 20). One request for each 25 branches. Throws when GitHub does
# not answer.
function Get-BranchPullRequests {
	param([string]$Repository, [string[]]$Branches)
	$owner, $name = $Repository -split '/', 2
	$result = [Collections.Generic.Dictionary[string, object[]]]::new([StringComparer]::Ordinal)
	for ($start = 0; $start -lt $Branches.Count; $start += 25) {
		$part = @($Branches[$start..([Math]::Min($start + 25, $Branches.Count) - 1)])
		$variables = @{ owner = $owner; name = $name }
		$definitions = [Collections.Generic.List[string]]::new()
		$definitions.Add('$owner: String!')
		$definitions.Add('$name: String!')
		$fields = for ($i = 0; $i -lt $part.Count; $i++) {
			$variables["h$i"] = $part[$i]
			$definitions.Add("`$h$($i): String!")
			"b$($i): pullRequests(headRefName: `$h$i, first: 5, orderBy: {field: CREATED_AT, direction: DESC}) { nodes { number state isCrossRepository headRefOid baseRefName commits(last: 20) { nodes { commit { oid } } } } }"
		}
		$data = Invoke-MergedGraphQL "query($($definitions -join ', ')) { repository(owner: `$owner, name: `$name) { $($fields -join ' ') } }" $variables
		if (-not $data.repository) { throw "GitHub did not return the repository $Repository." }
		for ($i = 0; $i -lt $part.Count; $i++) {
			$result[$part[$i]] = @($data.repository."b$i".nodes | Where-Object { $_ } | ForEach-Object {
				[pscustomobject]@{
					Number = [int]$_.number; State = [string]$_.state; Cross = [bool]$_.isCrossRepository
					Head = [string]$_.headRefOid; Base = [string]$_.baseRefName
					Commits = @($_.commits.nodes | ForEach-Object { [string]$_.commit.oid })
				}
			})
		}
	}
	, $result
}

# What the pull requests of a branch tell: Open (an open pull request), or Merged (the merged pull request that has the
# commit of the branch), or $null. A pull request from a fork has a branch of the same name in another repository.
function Get-PullRequestState {
	param([object[]]$PullRequests, [string]$Tip)
	$own = @($PullRequests | Where-Object { $_ -and -not $_.Cross })
	$open = $own | Where-Object State -eq 'OPEN' | Select-Object -First 1
	if ($open) { return [pscustomobject]@{ Open = $open; Merged = $null } }
	foreach ($pr in @($own | Where-Object State -eq 'MERGED')) {
		$has = $pr.Head -eq $Tip -or $pr.Commits -contains $Tip
		# A pull request with more commits after the commit of the branch, such as of DAT: the clone can have its head.
		if (-not $has -and $pr.Head -and (Invoke-MergedGit @('cat-file', '-e', "$($pr.Head)^{commit}")).Code -eq 0) {
			$has = (Invoke-MergedGit @('merge-base', '--is-ancestor', $Tip, $pr.Head)).Code -eq 0
		}
		if ($has) { return [pscustomobject]@{ Open = $null; Merged = $pr } }
	}
	$null
}

# Whether the reflog of the branch has a commit of its own: a commit, a cherry-pick, a rebase, a revert, an am, or a
# merge that made a commit. A branch that only moved with its upstream (a fast-forward, a reset) has none.
function Test-ReflogOwnCommit {
	param([string]$Name)
	$messages = (Invoke-MergedGit @('reflog', 'show', '--format=%gs', "refs/heads/$Name")).Lines
	[bool]($messages | Where-Object { $_ -match '^(commit|cherry-pick|rebase|revert|am)\b' -or $_ -match 'Merge made by' } | Select-Object -First 1)
}

# The commits of the first-parent line of the refs since the time (Unix seconds).
function Get-FirstParentCommits {
	param([string[]]$Refs, [long]$Since)
	$date = [DateTimeOffset]::FromUnixTimeSeconds($Since).ToString('yyyy-MM-ddTHH:mm:ssZ')
	$set = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
	foreach ($ref in $Refs) {
		foreach ($commit in (Invoke-MergedGit @('rev-list', '--first-parent', "--since=$date", $ref)).Lines) { $null = $set.Add($commit) }
	}
	, $set
}

# The local branches whose push went to origin under their own name: their upstream (branch.<name>.merge) is the branch
# of the same name.
function Get-PushedBranches {
	$set = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
	foreach ($line in (Invoke-MergedGit @('config', '--get-regexp', '^branch\..*\.merge$')).Lines) {
		if ($line -match '^branch\.(.+)\.merge refs/heads/(.+)$' -and $Matches[1] -ceq $Matches[2]) { $null = $set.Add($Matches[1]) }
	}
	foreach ($name in (Invoke-MergedGit @('for-each-ref', '--format=%(refname:lstrip=3)', 'refs/remotes/origin')).Lines) { $null = $set.Add($name) }
	, $set
}

# Whether the folder is the folder or in it.
function Test-InFolder {
	param([string]$Path, [string]$Folder)
	if (-not $Path -or -not $Folder) { return $false }
	Test-PathUnder $Path $Folder
}

# ---- The run ----

# The run in the folder of the repository. Returns the exit code.
function Invoke-DeleteMergedRun {
	# A comma divides names in one argument: pwsh -File gives -Branch a,b as one string.
	$wanted = @($script:Branch | ForEach-Object { "$_" -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })

	$inside = (Invoke-MergedGit @('rev-parse', '--is-inside-work-tree')).Code -eq 0
	if (-not $inside) {
		Write-Host "Error: not a git repository: $((Get-Location).Path)" -ForegroundColor Red
		return 1
	}
	Assert-NotInBaseline
	$mainRoot = Get-MainWorktreePath (Get-RepoRoot)
	if (-not $mainRoot) {
		Write-Host "Error: git does not tell the main copy of the repository." -ForegroundColor Red
		return 1
	}
	$mainRoot = $mainRoot.TrimEnd('\', '/')
	Set-Location -LiteralPath $mainRoot

	$mainName = Get-BaseBranch
	if (-not $mainName) {
		Write-Host "Error: the repository has no local master or main branch." -ForegroundColor Red
		return 1
	}
	$hasOrigin = (Invoke-MergedGit @('remote', 'get-url', 'origin')).Code -eq 0
	if ($hasOrigin) {
		Write-Host "Fetching origin/$mainName..." -ForegroundColor DarkGray
		Fetch-Branch $mainName | Out-Host
		if ($LASTEXITCODE -ne 0) { Write-Host "git could not fetch $mainName from origin: DeleteMerged compares with the refs that the clone has." -ForegroundColor Yellow }
	}
	$mainRefs = @(@("refs/remotes/origin/$mainName", "refs/heads/$mainName") | Where-Object { (Invoke-MergedGit @('rev-parse', '--verify', '-q', "$_^{commit}")).Code -eq 0 })
	$mainLabel = $mainRefs[0] -replace '^refs/(heads|remotes)/', ''
	$originHead = (Invoke-MergedGit @('symbolic-ref', '-q', 'refs/remotes/origin/HEAD')).Text -replace '^refs/remotes/origin/', ''
	$protected = @('master', 'main', $originHead) | Where-Object { $_ }

	# The main copy as git names it: the first worktree of the list.
	$mainLine = (Invoke-MergedGit @('worktree', 'list', '--porcelain')).Lines | Where-Object { $_ -like 'worktree *' } | Select-Object -First 1
	$mainGitPath = if ($mainLine) { [IO.Path]::GetFullPath($mainLine.Substring(9).Trim().Replace('/', [IO.Path]::DirectorySeparatorChar)).TrimEnd('\', '/') } else { $mainRoot }

	# The worktree path comes last: it can be empty. ahead-behind gives the commits that the main branch does not have.
	$format = "%(refname)%09%(objectname)%09%(committerdate:unix)%09%(ahead-behind:$($mainRefs[0]))%09%(worktreepath)"
	$branches = @((Invoke-MergedGit @('for-each-ref', "--format=$format", 'refs/heads')).Lines | ForEach-Object {
		$fields = $_ -split "`t"
		$name = $fields[0] -replace '^refs/heads/', ''
		if ($name -in $protected) { return }
		[pscustomobject]@{
			Name = $name; Tip = $fields[1]; Time = [long]$fields[2]
			Ahead = if ($fields[3] -match '^(\d+) ') { [int]$Matches[1] } else { 0 }
			GitPath = if ($fields.Count -gt 4 -and $fields[4]) { [IO.Path]::GetFullPath($fields[4].Replace('/', [IO.Path]::DirectorySeparatorChar)).TrimEnd('\', '/') }
		}
	})
	if (-not $branches.Count) {
		Write-Host "The repository has no local branches other than $($protected -join ', ')." -ForegroundColor Green
		return 0
	}

	# The branches whose commit the main branch has, with the ref that has it: origin first.
	$inMain = [Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
	foreach ($ref in $mainRefs) {
		foreach ($line in (Invoke-MergedGit @('for-each-ref', "--merged=$ref", '--format=%(refname)', 'refs/heads')).Lines) {
			$name = $line -replace '^refs/heads/', ''
			if (-not $inMain.ContainsKey($name)) { $inMain[$name] = $ref -replace '^refs/(heads|remotes)/', '' }
		}
	}

	# The branches of origin, for the branches that origin does not have. A narrow clone has no refs of most of them.
	$onOrigin = $null
	if ($hasOrigin) {
		Write-Host "Listing the branches of origin..." -ForegroundColor DarkGray
		$heads = Get-OriginHeads $mainRoot
		if ($null -eq $heads) {
			Write-Host "git could not list the branches of origin: the list has only the merged branches." -ForegroundColor Yellow
		} else {
			$onOrigin = [Collections.Generic.HashSet[string]]::new([string[]]@($heads), [StringComparer]::Ordinal)
		}
	}
	$pushed = Get-PushedBranches

	$pullRequests = $null
	$repository = if ($hasOrigin) { Get-OriginGitHubName }
	if ($repository) {
		Write-Host "Reading the pull requests of $repository..." -ForegroundColor DarkGray
		try {
			$pullRequests = Get-BranchPullRequests $repository @($branches.Name)
		} catch {
			Write-Host "$($_.Exception.Message) DeleteMerged finds only the branches that $mainName has: not a squash merge." -ForegroundColor Yellow
		}
	} else {
		Write-Host "origin is not on GitHub: DeleteMerged finds only the branches that $mainName has." -ForegroundColor DarkGray
	}

	# The merged branches, and the branches that origin does not have.
	$items = [Collections.Generic.List[object]]::new()
	foreach ($entry in $branches) {
		$prs = if ($pullRequests -and $pullRequests.ContainsKey($entry.Name)) { @($pullRequests[$entry.Name]) }
		$state = if ($prs) { Get-PullRequestState $prs $entry.Tip }
		if ($state.Open) { continue }
		$item = [pscustomobject]@{
			Branch = $entry.Name; Tip = $entry.Tip; Time = $entry.Time; Ahead = $entry.Ahead; Group = 'merged'; Reason = $null
			Own = $true; InMain = $false; Kind = 'none'; Path = $null; GitPath = $entry.GitPath; Exists = $false; Changes = 0
			Base = $null; Release = $null; Block = $null; Selected = $false; Text = $null; Key = $entry.Name
		}
		if ($state.Merged) {
			$item.Reason = "PR #$($state.Merged.Number) merged into $($state.Merged.Base)"
			$item.Base = $state.Merged.Base
		} elseif ($inMain.ContainsKey($entry.Name)) {
			$item.Reason = "in $($inMain[$entry.Name])"
			$item.InMain = $true
			$item.Own = Test-ReflogOwnCommit $entry.Name
		} elseif ($null -ne $onOrigin -and -not $onOrigin.Contains($entry.Name)) {
			$item.Group = 'local'
			$last = @($prs | Where-Object { $_ -and -not $_.Cross }) | Select-Object -First 1
			$item.Base = $last.Base
			$item.Reason = if ($last) {
				"PR #$($last.Number) $(if ($last.State -eq 'MERGED') { 'merged without the last commits' } else { $last.State.ToLowerInvariant() })"
			} elseif ($pushed.Contains($entry.Name)) { 'deleted on origin' } else { 'never pushed' }
		} else {
			continue
		}
		$items.Add($item)
	}
	# A commit that is not on the first-parent line of the main branch came with a merge: the branch had commits of its own.
	$unsure = @($items | Where-Object { $_.InMain -and -not $_.Own })
	if ($unsure.Count) {
		$since = ($unsure | Measure-Object -Property Time -Minimum).Minimum - 86400
		$line = Get-FirstParentCommits $mainRefs ([long]$since)
		foreach ($item in $unsure) { $item.Own = -not $line.Contains($item.Tip) }
	}

	# The checkouts.
	foreach ($item in $items) {
		if (-not $item.GitPath) { continue }
		if ($item.GitPath -ieq $mainGitPath) {
			$item.Kind = 'main'
			$item.Path = $mainRoot
			$item.Exists = $true
			if ((Test-CheckoutBuilding $mainRoot) -or (Test-CheckoutBuilding $mainGitPath)) { $item.Block = 'build2 builds in the main copy' }
			continue
		}
		$item.Kind = 'worktree'
		$item.Path = ConvertTo-WtBasePath $item.GitPath
		$item.Exists = Test-Path -LiteralPath $item.Path -PathType Container
		if ((Test-InFolder $startFolder $item.Path) -or (Test-InFolder $startFolder $item.GitPath)) { $item.Block = "the current folder is in its worktree $($item.Path): run DeleteMerged from another folder"; continue }
		if ((Test-CheckoutBuilding $item.Path) -or ($item.GitPath -ine $item.Path -and (Test-CheckoutBuilding $item.GitPath))) { $item.Block = "build2 builds in $($item.Path)"; continue }
		if (-not $item.Exists) { continue }
		$item.Release = Get-ReleaseWorktreeMark $item.Path
		# A worktree of a patch to a release branch without the mark, such as of an earlier Patchback or of the patcher of
		# QuickGetLatest, is a release worktree too: its bin is of the release, and a new one takes a long sync.
		if (-not $item.Release -and ($item.Base -match '^releases?/' -or $item.Branch -like 'qgl-patcher/*')) { $item.Release = if ($item.Base) { $item.Base } else { 'a release' } }
		if ($item.Release) {
			$item.Kind = 'release'
			$user = Get-ReleaseWorktreeUser (Get-CheckoutGitDir $item.Path)
			if ($user) { $item.Block = "a run of Patchback for the task $($user.Task) uses the release worktree $($item.Path)" }
		}
	}

	# The changes of the checkouts, 8 at a time: git status takes seconds in a large worktree.
	$checked = @($items | Where-Object { $_.Kind -in 'main', 'worktree' -and $_.Exists -and -not $_.Block })
	if ($checked.Count) {
		Write-Host "Checking the changes of $($checked.Count) checkouts..." -ForegroundColor DarkGray
		$git = Find-Program git
		$jobs = @($checked | ForEach-Object { [pscustomobject]@{ Key = $_.Branch; Arguments = @('-C', $_.Path, 'status', '--porcelain') } })
		$status = Invoke-NativeBatch $git $jobs -TimeoutSeconds 300
		foreach ($item in $checked) {
			$result = $status[$item.Branch]
			$item.Changes = if ($result.Code) { -1 } else { @([Text.Encoding]::UTF8.GetString($result.Bytes) -split "`r?`n" | Where-Object { $_ }).Count }
		}
	}

	$blocked = @($items | Where-Object Block)
	$listed = @(@($items | Where-Object { -not $_.Block -and $_.Group -eq 'merged' } | Sort-Object Branch) + @($items | Where-Object { -not $_.Block -and $_.Group -eq 'local' } | Sort-Object Branch))
	foreach ($item in $listed) {
		$item.Selected = if ($wanted.Count) { $item.Branch -cin $wanted } else { $item.Group -eq 'merged' -and $item.Own -and $item.Changes -eq 0 -and $item.Kind -ne 'main' }
	}
	$missing = @($wanted | Where-Object { $_ -cnotin @($items.Branch) })
	# The names of -Branch that a run without a person cannot delete: not in the list, or under it.
	$unavailable = if ($NonInteractive) { $missing.Count + @($blocked | Where-Object { $_.Branch -cin $wanted }).Count } else { 0 }

	Write-Host ""
	if ($blocked.Count) {
		Write-Host "Not in the list:" -ForegroundColor Yellow
		foreach ($item in $blocked) { Write-Host "  $($item.Branch): $($item.Block)." -ForegroundColor Yellow }
		Write-Host ""
	}
	if ($missing.Count) {
		Write-Host "-Branch: not merged, and origin has them, or not local branches: $($missing -join ', ')." -ForegroundColor Yellow
		Write-Host ""
	}
	if (-not $listed.Count) {
		Write-Host "No branch to delete in $mainRoot." -ForegroundColor Green
		return $unavailable
	}

	$width = [Math]::Min(60, ($listed | ForEach-Object { $_.Branch.Length } | Measure-Object -Maximum).Maximum)
	$reasonWidth = ($listed | ForEach-Object { $_.Reason.Length } | Measure-Object -Maximum).Maximum
	foreach ($item in $listed) {
		$where = switch ($item.Kind) {
			'main' { "main copy: switches to $mainName" }
			'release' { "release worktree $($item.Path) of $($item.Release): stays, HEAD detached" }
			'worktree' { if ($item.Exists) { $item.Path } else { "$($item.Path) (folder missing)" } }
			default { '' }
		}
		$notes = @(
			if ($item.Group -eq 'local') { "$($item.Ahead) commit$(if ($item.Ahead -ne 1) { 's' }) not in $mainLabel"; Format-CommitAge $item.Time }
			if (-not $item.Own) { 'no own commits' }
			if ($item.Changes -gt 0) { "$($item.Changes) changes" }
			if ($item.Changes -lt 0) { 'git status failed' }
		)
		$item.Text = "$($item.Branch.PadRight($width))  $($item.Reason.PadRight($reasonWidth))  $where$(if ($notes) { "  [$($notes -join ', ')]" })".TrimEnd()
	}

	$deleteArgs = @{ WorkDir = $mainRoot; Yes = $true }
	$notDeleted = 0
	if ($WhatIf -or $NonInteractive -or -not (Test-DeleteMergedConsole)) {
		Write-MergedList $listed $mainRoot
		Write-Host ""
		if ($WhatIf) {
			Write-Host "WhatIf: nothing is deleted." -ForegroundColor DarkGray
			return 0
		}
		if (-not $NonInteractive) {
			Write-Host "DeleteMerged needs a console for its list. -WhatIf shows the list, and -NonInteractive deletes the marked branches." -ForegroundColor Yellow
			return 1
		}
		# Without a person, the commits of a branch that origin does not have stay.
		$chosen = @($listed | Where-Object Selected)
		foreach ($item in @($chosen | Where-Object Group -eq 'local')) {
			Write-Host "$($item.Branch) stays: origin does not have it, and a non-interactive run does not delete its commits. Delete it in the list of DeleteMerged, or with delete." -ForegroundColor Yellow
		}
		$notDeleted = @($chosen | Where-Object Group -eq 'local').Count + $unavailable
		$chosen = @($chosen | Where-Object Group -eq 'merged')
		$deleteArgs.NonInteractive = $true
	} else {
		$keys = Select-MergedBranches $listed
		if (-not $keys -or -not @($keys).Count) {
			Write-Host "Nothing is deleted." -ForegroundColor DarkGray
			return 0
		}
		$chosen = @($listed | Where-Object { $_.Key -cin @($keys) })
		if (-not $chosen.Count) {
			Write-Host "Nothing is deleted." -ForegroundColor DarkGray
			return 0
		}
		Write-Host "Branches to delete:" -ForegroundColor Cyan
		foreach ($item in $chosen) {
			$color = Get-ItemColor $item
			$colorArgs = if ($color) { @{ ForegroundColor = $color } } else { @{} }
			Write-Host "  $($item.Text)" @colorArgs
		}
		$lost = @($chosen | Where-Object Group -eq 'local')
		if ($lost.Count) {
			Write-Host ""
			Write-Host "Origin does not have $($lost.Count) of them. Their commits that $mainLabel does not have go with them:" -ForegroundColor Red
			foreach ($item in $lost) { Write-Host "  $($item.Branch): $($item.Ahead) commit$(if ($item.Ahead -ne 1) { 's' })" -ForegroundColor Red }
		}
		if (-not (Confirm-Action "Delete these $($chosen.Count) branches?" -Color $(if ($lost.Count) { 'Red' } else { 'Yellow' }))) {
			Write-Host "Nothing is deleted." -ForegroundColor DarkGray
			return 0
		}
	}
	if (-not $chosen.Count) {
		Write-Host "Nothing is deleted." -ForegroundColor DarkGray
		return $notDeleted
	}

	# The deletions in this console first: a new tab takes the focus.
	$deleteScript = Join-Path $PSScriptRoot 'delete.ps1'
	$failed = 0
	$kept = 0
	foreach ($item in @($chosen | Sort-Object { if ($_.Kind -eq 'worktree') { 1 } else { 0 } }, Branch)) {
		Write-Host ""
		if ($item.Kind -eq 'release') {
			$detach = Invoke-MergedGit @('-C', $item.Path, 'switch', '--detach', '-q')
			if ($detach.Code) {
				Write-Host "git could not detach the HEAD of the release worktree $($item.Path): $($item.Branch) stays." -ForegroundColor Red
				$failed++
				continue
			}
			Write-Host "The release worktree $($item.Path) of $($item.Release) stays, with a detached HEAD at the commit of $($item.Branch)." -ForegroundColor DarkGray
		}
		$global:LASTEXITCODE = 0
		& $deleteScript @deleteArgs -Target $item.Branch | Out-Host
		# delete.ps1 -NonInteractive ends with 2 when it keeps changes or commits.
		switch ($LASTEXITCODE) { 0 { } 2 { $kept++ } default { $failed++ } }
	}
	Write-Host ""
	if ($kept) { Write-Host "$kept branches stay: delete does not delete their changes or commits without a person." -ForegroundColor Yellow }
	if ($failed) { Write-Host "$failed branches were not deleted." -ForegroundColor Yellow }
	return $notDeleted + $kept + $failed
}

# A run without a console, such as of a script, does not wait for a key (Wait-AnyKey of Assert-NotInBaseline).
$UnattendedRun = $NonInteractive -or -not (Test-DeleteMergedConsole)
$startFolder = (Get-Location).Path
$exitCode = 1
Push-Location -LiteralPath $(if ($WorkDir) { $WorkDir } else { $startFolder })
try {
	# Only the last value is the exit code: a stray line of a command would come before it.
	$exitCode = [int]@(Invoke-DeleteMergedRun)[-1]
} finally {
	# A run by the bare name runs in the console of the user: delete.ps1 changes the folder.
	Pop-Location
}
exit $exitCode
