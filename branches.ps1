param(
	[string]$WorkDir,
	[string]$Branch,
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = "Stop"
if ($Help) {
	@'
branches [branch] [-WorkDir <folder>]
Select a branch, open a worktree or fetch one branch from origin.
'@
	exit 0
}
. (Join-Path $PSScriptRoot "Common\common.ps1")
$UnattendedRun = [Console]::IsInputRedirected

$UP   = [char]0x2191  # ↑
$DOWN = [char]0x2193  # ↓
$EQ   = [char]0x2261  # ≡

# Resolve the text typed in the '+' menu to a branch name. A (possibly "dirty") GitHub
# PR URL or a #number resolves to the PR's head branch in the CURRENT repo; anything
# else must be a valid branch name and is returned as is (the caller looks it up
# locally and on origin). Returns $null on any problem.
# Handles trailing junk like ".../pull/50428/changes#diff-abc123".
function Resolve-BranchInput {
	param([string]$Raw)

	$owner = $null; $repo = $null; $num = $null
	if ($Raw -match 'github\.com/([^/]+)/([^/]+)/pull/(\d+)') {
		$owner = $Matches[1]; $repo = $Matches[2]; $num = $Matches[3]
	} elseif ($Raw -match '^#?(\d+)$') {
		$num = $Matches[1]
	} else {
		# Not a PR reference: accept a branch name. git prints the checked name.
		$ErrorActionPreference = "Continue"
		$name = git check-ref-format --branch $Raw 2>$null
		$nameExit = $LASTEXITCODE
		$ErrorActionPreference = "Stop"
		if ($nameExit -eq 0 -and $name) { return "$name".Trim() }
		Write-Host "Not a GitHub PR URL, PR number, or branch name: $Raw" -ForegroundColor Red
		Wait-AnyKey
		return $null
	}

	if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
		Write-Host "Opening a PR needs the GitHub CLI (gh). Install it from https://cli.github.com" -ForegroundColor Red
		Wait-AnyKey
		return $null
	}

	# Only the current repo is supported: its PR's head branch is the one on origin. A URL
	# of a PR elsewhere would name a branch of that repository.
	if ($owner -and $repo) {
		# Current repo slug (same parse as Get-WtPath in common.ps1). An origin URL with an SSH
		# host alias (git@github-work:Owner/Repo) does not name github.com: gh resolves those.
		$ErrorActionPreference = "Continue"
		$remoteUrl = git remote get-url origin 2>$null
		$currentSlug = if ($remoteUrl -match 'github(?:\.com|-work|-personal)[/:](.+?)(?:\.git)?\s*$') { $Matches[1].Trim() } else { $null }
		if (-not $currentSlug) { $currentSlug = "$(gh repo view --json nameWithOwner --jq .nameWithOwner 2>$null)".Trim() }
		$ErrorActionPreference = "Stop"

		if (-not $currentSlug) {
			Write-Host "Cannot tell which GitHub repository this one is, so a PR URL cannot be checked against it." -ForegroundColor Yellow
			Write-Host "If the PR is in this repository, give its number (#$num) or its branch name." -ForegroundColor Yellow
			Wait-AnyKey
			return $null
		}
		if ("$owner/$repo" -ine $currentSlug) {
			Write-Host "PR $owner/$repo#$num is in another repo (you're in $currentSlug)." -ForegroundColor Yellow
			Write-Host "Open that repo first, then use '+' there." -ForegroundColor Yellow
			Wait-AnyKey
			return $null
		}
	}

	Write-Host "Resolving PR #$num..." -ForegroundColor DarkGray
	$ErrorActionPreference = "Continue"
	$repoArgs = if ($owner -and $repo) { @("--repo", "$owner/$repo") } else { @() }
	$json = gh pr view $num @repoArgs --json number,title,headRefName,state,isCrossRepository 2>$null | ConvertFrom-Json
	$ErrorActionPreference = "Stop"

	if (-not $json) {
		Write-Host "PR #$num not found (or gh not authenticated)." -ForegroundColor Red
		Wait-AnyKey
		return $null
	}
	if ($json.isCrossRepository) {
		# Head branch lives on a fork, not on origin — the checkout flow below can't reach it.
		Write-Host "PR #$num comes from a fork; its branch isn't on origin. Not supported." -ForegroundColor Yellow
		Wait-AnyKey
		return $null
	}
	if ($json.state -ne "OPEN") {
		Write-Host "Note: PR #$num is $($json.state)." -ForegroundColor DarkYellow
	}
	return $json.headRefName
}

# Show a fzf menu of the current user's open PRs (authored, assigned, review-requested).
# Lets the user select a PR, paste an arbitrary GitHub PR URL / #number, or type the
# name of a branch on origin. Returns the branch name to act on, or $null if cancelled.
function Select-PR {
	$authored = $null; $assigned = $null; $review = $null
	if (Get-Command gh -ErrorAction SilentlyContinue) {
		Write-Host "Fetching PRs..." -ForegroundColor DarkGray
		$ErrorActionPreference = "Continue"
		$authored = gh pr list --author "@me"           --state open --json number,title,headRefName,isDraft,comments,isCrossRepository 2>$null | ConvertFrom-Json
		$assigned = gh pr list --assignee "@me"         --state open --json number,title,headRefName,isDraft,comments,isCrossRepository 2>$null | ConvertFrom-Json
		$review   = gh pr list --review-requested "@me" --state open --json number,title,headRefName,isDraft,comments,isCrossRepository 2>$null | ConvertFrom-Json
		$ErrorActionPreference = "Stop"
	} else {
		# A typed branch name still works; only PR lists and links need gh.
		Write-Host "GitHub CLI (gh) is not installed, so PRs are not listed. Install it from https://cli.github.com" -ForegroundColor DarkYellow
	}

	$allPRs = @($authored) + @($assigned) + @($review) |
		Where-Object { $_ -ne $null } |
		Group-Object number |
		ForEach-Object { $_.Group[0] }

	$menuEntries = @()
	if ($allPRs) {
		$maxNumLen = ($allPRs | ForEach-Object { "#$($_.number)".Length } | Measure-Object -Maximum).Maximum
		$menuEntries = $allPRs | ForEach-Object {
			$num      = "#$($_.number)".PadRight($maxNumLen)
			$status   = if ($_.isDraft) { "[draft]" } else { "[open] " }
			# gh gives the comments as a list
			$count    = @($_.comments).Count
			$comments = if ($count -gt 0) { "($count comments)" } else { "              " }
			"$num  $status  $comments  $($_.title)"
		}
	}

	$header = if ($allPRs) {
		"Enter=select a PR, or type/paste a PR URL, #number, or branch name. Ctrl+Enter=use the typed text. Esc=cancel"
	} else {
		"No PRs listed. Type/paste a PR URL, #number, or branch name, then Enter (Esc=cancel):"
	}

	# --print-query lets the user type a PR URL/number or a branch name even when it
	# matches no list entry. Typed text can also fuzzy-match a listed PR (a branch
	# name in a title, #123 in #1234), so Ctrl+Enter (ctrl-j) marks the output to
	# use the typed text instead of the highlighted PR.
	$typedMarker = "@typed"
	$out = @($menuEntries | fzf `
		--print-query `
		--style=minimal --height=50% --no-info --layout=reverse `
		--pointer=">" --gutter=" " `
		--color="pointer:green,fg+:green:bold,bg+:-1" `
		--header=$header `
		--header-first `
		"--bind=ctrl-j:print($typedMarker)+accept")
	$code = $LASTEXITCODE

	# 130 = Esc/Ctrl-C -> cancel; 0 = a list entry was selected; 1 = query typed with no match.
	# Output: [0]=query, then the marker after Ctrl+Enter, then the selected entry.
	if ($code -eq 130) { return $null }
	# With nothing typed, Ctrl+Enter keeps the highlighted PR (Ctrl+Enter confirms elsewhere).
	$useTyped = $out.Count -gt 1 -and $out[1] -ceq $typedMarker -and "$($out[0])".Trim()

	if ($code -eq 0 -and -not $useTyped) {
		$selectedLine = "$($out | Select-Object -Last 1)"
		$prNum = ($selectedLine.Trim() -split "\s+")[0] -replace "^#", ""
		$pr    = $allPRs | Where-Object { $_.number -eq [int]$prNum } | Select-Object -First 1
		if ($pr.isCrossRepository) {
			# Same rule as a pasted fork PR URL: its branch name would point at an unrelated origin branch.
			Write-Host "PR #$($pr.number) comes from a fork; its branch isn't on origin. Not supported." -ForegroundColor Yellow
			Wait-AnyKey
			return $null
		}
		return $pr.headRefName
	}

	# Typed text (URL, number, or branch name) — first output line is always the raw query.
	$query = "$($out | Select-Object -First 1)".Trim()
	if (-not $query) { return $null }
	return (Resolve-BranchInput $query)
}

# Whether a merge is in progress (stopped for conflicts and not committed or aborted yet).
function Test-MergeInProgress {
	$ErrorActionPreference = "Continue"
	git rev-parse -q --verify MERGE_HEAD *> $null
	$inProgress = $LASTEXITCODE -eq 0
	$ErrorActionPreference = "Stop"
	return $inProgress
}

# The files with unresolved conflicts (all kinds: both modified, both added, deleted by one side).
function Get-UnmergedFiles {
	$ErrorActionPreference = "Continue"
	$files = @(git diff --name-only --diff-filter=U 2>$null)
	$ErrorActionPreference = "Stop"
	return $files
}

# Merge $SourceBranch into current branch with conflict resolution via GitExtensions.
function Invoke-MergeWithResolution {
	param([string]$SourceBranch)

	$currentBranch = "$(git symbolic-ref -q HEAD 2>$null)" -replace '^refs/heads/', ''
	if (-not $currentBranch) { $currentBranch = "the detached HEAD" }
	$gitExtensions = "C:\Program Files\GitExtensions\GitExtensions.exe"

	# git refuses a merge while another one is unfinished, and the flow below would then take
	# that one for this one: commit it under this name, or abort it with its resolution
	if (Test-MergeInProgress) {
		Write-Host "A merge is already in progress here. Commit it (git commit) or abort it (git merge --abort) first." -ForegroundColor Red
		return
	}

	Write-Host ""
	if (-not (Confirm-Action "Merge '$SourceBranch' into '$currentBranch'?")) {
		Write-Host "Cancelled." -ForegroundColor Yellow
		return
	}

	Write-Host ""
	Write-Host "== Merging '$SourceBranch' into '$currentBranch' ==" -ForegroundColor Cyan

	# A tag of the same name would win over the branch: then the full ref, although git's merge
	# message shows it as refs/heads/...
	$ErrorActionPreference = "Continue"
	git show-ref --verify --quiet "refs/tags/$SourceBranch"
	$sourceRef = if ($LASTEXITCODE -eq 0) { "refs/heads/$SourceBranch" } else { $SourceBranch }
	git merge $sourceRef --no-edit --quiet --no-stat
	$mergeExit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"

	if ($mergeExit -eq 0) {
		Write-Host "Merge completed successfully." -ForegroundColor Green
		return
	}

	# Without a merge in progress, git stopped before it merged (local changes in the way, an
	# unknown name): its message above tells why, and there is nothing to resolve or commit
	if (-not (Test-MergeInProgress)) {
		Write-Host "Merge failed." -ForegroundColor Red
		return
	}

	# Kept for the commit message: once resolved, the files are no longer unmerged
	$conflicted = Get-UnmergedFiles
	Write-Host ""
	Write-Host "[warn] Merge conflicts in:" -ForegroundColor Yellow
	$conflicted | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }

	if ($IsWindows -and (Test-Path -LiteralPath $gitExtensions)) {
		Write-Host "[info] Launching GitExtensions merge conflicts UI..." -ForegroundColor DarkGray
		& $gitExtensions mergeconflicts
	} else {
		Write-Host "[info] Resolve the conflicts and stage the files (git add)." -ForegroundColor Yellow
	}

	while ($true) {
		Write-Host ""
		Write-Host "Conflicts resolved? [Y=commit / A=abort / N=finish later] " -ForegroundColor Yellow -NoNewline
		$k = [Console]::ReadKey($true)
		Write-Host $k.KeyChar

		# GitExtensions can commit or abort the merge itself: then no key has anything left to do
		if (-not (Test-MergeInProgress)) {
			$ErrorActionPreference = "Continue"
			git merge-base --is-ancestor $sourceRef HEAD 2>$null
			$merged = $LASTEXITCODE -eq 0
			$ErrorActionPreference = "Stop"
			if ($merged) { Write-Host "Merge committed." -ForegroundColor Green }
			else         { Write-Host "The merge was aborted." -ForegroundColor Yellow }
			return
		}

		if ($k.KeyChar -match '^[Aa]$') {
			Write-Host "[info] Aborting merge..." -ForegroundColor Yellow
			$ErrorActionPreference = "Continue"
			git merge --abort
			$ErrorActionPreference = "Stop"
			return
		}
		if ($k.KeyChar -match '^[Nn]$' -or $k.Key -eq 'Escape') {
			Write-Host "The merge stays in progress: finish it with git commit, or abort it with git merge --abort." -ForegroundColor Yellow
			return
		}
		if ($k.KeyChar -notmatch '^[Yy]$' -and $k.Key -ne 'Enter') { continue }

		# A file stays unmerged until it is staged: the commit takes the index as it is, so only
		# the files that the user staged go in, not other local changes
		$unresolved = Get-UnmergedFiles
		if ($unresolved) {
			Write-Host "[warn] Not resolved yet (resolve and stage them):" -ForegroundColor Yellow
			$unresolved | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }
			if ($IsWindows -and (Test-Path -LiteralPath $gitExtensions)) { & $gitExtensions mergeconflicts }
			continue
		}

		# With MERGE_HEAD present git records a merge commit, also when the resolution keeps
		# the current tree unchanged. The message goes through stdin: a long list of files on
		# the command line can exceed what Windows starts a program with. Success is judged by
		# the merge state, as git may not even start.
		$message = "Merged $SourceBranch`n`nConflicts resolved in:`n" + (($conflicted | ForEach-Object { "  $_" }) -join "`n")
		$ErrorActionPreference = "Continue"
		$message | git commit -F - | Out-Host
		$ErrorActionPreference = "Stop"
		if (Test-MergeInProgress) {
			Write-Host "Commit failed. The merge is still in progress." -ForegroundColor Red
			return
		}

		Write-Host "Merge committed successfully." -ForegroundColor Green
		return
	}
}

# Delete a branch by delegating to delete.ps1 which lives next to this script.
function Remove-Branch {
	param([string]$BranchName)

	if ($BranchName -eq "master" -or $BranchName -eq "main") {
		Write-Host "Cannot delete protected branch: $BranchName" -ForegroundColor Red
		Wait-AnyKey
		return
	}

	$ddPs1 = Join-Path $PSScriptRoot "delete.ps1"
	if (-not (Test-Path $ddPs1)) {
		Write-Host "Error: delete.ps1 not found next to branches.ps1" -ForegroundColor Red
		Wait-AnyKey
		return
	}

	& $ddPs1 -WorkDir $WorkDir -Target $BranchName
}

# A repository next to this one named <repo>.<Suffix> (CargoWise.Customs for CargoWise).
function Find-SiblingRepo {
	param([string]$Suffix)
	# Siblings sit next to the main worktree: a linked worktree is a folder somewhere else. A
	# submodule has no main worktree with a .git folder: it is its own root.
	$repoRoot = Get-RepoRoot
	$mainRoot = Get-MainWorktreePath -RepoRoot $repoRoot
	if ($mainRoot) { $repoRoot = $mainRoot }
	if (-not $repoRoot) { return $null }
	$repoName  = Split-Path $repoRoot -Leaf
	$parentDir = Split-Path $repoRoot -Parent
	# A repository at a drive root has no folder for siblings
	if (-not $parentDir) { return $null }
	$candidate = Get-ChildItem -LiteralPath $parentDir -Directory -ErrorAction SilentlyContinue |
		Where-Object { $_.Name -ieq "$repoName.$Suffix" } |
		Select-Object -First 1
	if ($candidate) { return $candidate.FullName }
	return $null
}

function Open-SiblingRepo {
	param([string]$RepoPath, [string]$Label)
	$terminal = Get-TerminalProgram
	if ($terminal) { Open-TerminalTab -Terminal $terminal -Title $Label -Directory $RepoPath -Command 'pwsh', '-NoLogo' }
	if ($terminal -and -not $LASTEXITCODE) {
		Write-Host "Opened tab: $RepoPath" -ForegroundColor Cyan
	} else {
		Write-Host "Found: $RepoPath" -ForegroundColor Cyan
		Write-Host "Run: cd `"$RepoPath`"" -ForegroundColor Cyan
	}
}

# Ask whether to open a branch in a new worktree or check it out here, then do it.
# A remote-only branch is fetched and created to track origin; a local branch is
# used as it is. Returns the exit code to end with, or $null when cancelled.
function Invoke-WorktreeOrCheckout {
	param([string]$BranchName, [switch]$Local)

	$options = @("Create worktree", "Plain checkout")
	$choice  = Invoke-Fzf -Entries $options -ExtraArgs @(
		"--header=Open '$BranchName' as:", "--header-first",
		"--pointer=>", "--color=pointer:green,fg+:green:bold,bg+:-1")
	if (-not $choice) { return $null }
	$useWorktree = $choice.Trim() -eq $options[0]

	if ($useWorktree) {
		$wt = Get-WtPath $BranchName
		# Short folder names can collide. git would refuse the folder only after it created the
		# branch of a remote-only one.
		if ((Test-Path -LiteralPath $wt.WtPath) -and @(Get-ChildItem -LiteralPath $wt.WtPath -Force).Count -gt 0) {
			Write-Host "Error: the worktree folder already exists and is not empty: $($wt.WtPath)" -ForegroundColor Red
			return 1
		}
	}

	if (-not $Local) {
		# Start from origin's current commit, and register the fetch refspec only for a
		# branch that origin really has: a wrong refspec makes every later plain
		# `git fetch` fail.
		Fetch-Branch $BranchName | Out-Host
		if ($LASTEXITCODE -ne 0) {
			Write-Host "Failed to fetch '$BranchName' from origin. Check with: git fetch origin $BranchName" -ForegroundColor Red
			return 1
		}
		Ensure-FetchRefspec $BranchName | Out-Host
	}

	if (-not $useWorktree) {
		if ($Local) {
			Write-Host "== Checking out '$BranchName' =="
			git checkout $BranchName | Out-Host
		} else {
			Write-Host "== Checking out '$BranchName' from origin =="
			git checkout -b $BranchName "origin/$BranchName" | Out-Host
		}
		return $LASTEXITCODE
	}

	$addArgs = if ($Local) { @($wt.WtPath, $BranchName) }
	           else        { @('--track', '-b', $BranchName, $wt.WtPath, "origin/$BranchName") }
	# A repository with a baseline (Paths.json, baselines) makes the worktree from the baseline. A worktree
	# of an entry without a baseline gets the valid bin folders and the untracked content of the main copy.
	$entry    = Get-BaselineConfig
	$baseline = if ($entry -and $entry.baseline) { $entry } else { $null }
	$mode     = if ($Local) { 'Existing' } else { 'Track' }
	if (-not $baseline) { Write-Host "== Creating worktree at '$($wt.WtPath)' ==" }
	if (-not (Test-Path -LiteralPath $wt.WtRoot)) { New-Item -ItemType Directory -Path $wt.WtRoot | Out-Null }

	# For a remote-only branch, git creates the branch before it can still fail on the folder
	# (a deleted worktree that git still registers there): then the branch is dropped. It did
	# not exist before (checked again in the tab, which runs later).
	$refArg = ConvertTo-PsQuoted "refs/heads/$BranchName"
	$terminal = Get-TerminalProgram
	if ($terminal) {
		$quotedArgs = ($addArgs | ForEach-Object { ConvertTo-PsQuoted $_ }) -join ' '
		$tabScript  = Get-TabScriptPath $BranchName
		$branchArg  = ConvertTo-PsQuoted $BranchName
		$checkNew   = if ($Local) { "" } else { @"
git show-ref --verify --quiet $refArg
if (`$LASTEXITCODE -eq 0) { Write-Host $(ConvertTo-PsQuoted "Branch '$BranchName' already exists locally.") -ForegroundColor Red; Read-Host 'Press Enter to exit'; exit 1 }
"@ }
		$dropNew    = if ($Local) { "" } else { "git show-ref --verify --quiet $refArg; if (`$LASTEXITCODE -eq 0) { git branch -D $branchArg | Out-Null }" }
		$sourceLines = if ($entry -and -not $baseline) { @"
. $(ConvertTo-PsQuoted (Join-Path $PSScriptRoot "Common\common.ps1"))
Initialize-SourceWorktree -Entry (Get-BaselineConfig -Path $(ConvertTo-PsQuoted $wt.WtPath)) -Path $(ConvertTo-PsQuoted $wt.WtPath)
"@ } else { "" }
		$addLines   = if ($baseline) { @"
. $(ConvertTo-PsQuoted (Join-Path $PSScriptRoot "Common\common.ps1"))
try { New-BaselineWorktree -Baseline (Get-BaselineConfig) -Path $(ConvertTo-PsQuoted $wt.WtPath) -BranchName $branchArg -Mode $mode }
catch { Write-Host 'Failed to create the worktree.' -ForegroundColor Red; Read-Host 'Press Enter to exit'; exit 1 }
"@ } else { @"
git worktree add $quotedArgs
if (`$LASTEXITCODE -ne 0) {
	$dropNew
	Write-Host 'git worktree add failed.' -ForegroundColor Red; Read-Host 'Press Enter to exit'; exit 1
}
$(Get-CopyGitHubLine $wt.MainRoot $wt.WtPath)
$sourceLines
"@ }
		@"
$checkNew
$addLines
Set-Location -LiteralPath $(ConvertTo-PsQuoted $wt.WtPath)
Write-Host ''
Write-Host '== Changes relative to master =='
Write-Host ''
changes
"@ | Set-Content -LiteralPath $tabScript -Encoding UTF8
		Open-TerminalTab -Terminal $terminal -Title $BranchName -Directory $wt.RepoRoot -Command 'pwsh', '-NoLogo', '-NoExit', '-File', $tabScript
		if ($LASTEXITCODE) {
			Write-Host "The terminal could not open the tab that makes the worktree." -ForegroundColor Red
			return 1
		}
		# The tab reports its own failures.
		return 0
	}

	if ($baseline) {
		try {
			New-BaselineWorktree -Baseline $baseline -Path $wt.WtPath -BranchName $BranchName -Mode $mode | Out-Host
		} catch {
			Write-Host "Failed to create worktree." -ForegroundColor Red
			return 1
		}
		Write-Host ""
		Write-Host "  Worktree path: $($wt.WtPath)" -ForegroundColor Cyan
		Write-Host "  Run: cd `"$($wt.WtPath)`"" -ForegroundColor Cyan
		Write-Host ""
		return 0
	}

	$ErrorActionPreference = "Continue"
	git show-ref --verify --quiet "refs/heads/$BranchName"
	$existed = $LASTEXITCODE -eq 0
	git worktree add @addArgs | Out-Host
	$addExit = $LASTEXITCODE
	if ($addExit -ne 0 -and -not $Local -and -not $existed) {
		git show-ref --verify --quiet "refs/heads/$BranchName"
		if ($LASTEXITCODE -eq 0) { git branch -D $BranchName | Out-Null }
	}
	$ErrorActionPreference = "Stop"
	if ($addExit -ne 0) {
		Write-Host "Failed to create worktree." -ForegroundColor Red
		return $addExit
	}
	Copy-GitHubFolder $wt.MainRoot $wt.WtPath
	if ($entry) { Initialize-SourceWorktree -Entry $entry -Path $wt.WtPath | Out-Host }
	Write-Host ""
	Write-Host "  Worktree path: $($wt.WtPath)" -ForegroundColor Cyan
	Write-Host "  Run: cd `"$($wt.WtPath)`"" -ForegroundColor Cyan
	Write-Host ""
	return 0
}

# Open the existing worktree of a branch and refresh the branch from origin: in a new
# terminal tab, or print the path and a cd hint. Returns $false when the worktree
# folder is gone.
function Open-ExistingWorktree {
	param([string]$BranchName)
	$wtPath = Get-ExistingWtPath $BranchName
	# git keeps the branch checked out in a worktree whose folder was deleted until a prune
	if (-not $wtPath -or -not (Test-Path -LiteralPath $wtPath -PathType Container)) {
		Write-Host "The worktree folder of '$BranchName' does not exist: $wtPath" -ForegroundColor Red
		Write-Host "Run 'git worktree prune' to release the branch, then open it again." -ForegroundColor Yellow
		return $false
	}
	# Register the refspec only for a branch that origin has: for a branch that was
	# never pushed, it would make every later plain `git fetch` fail.
	$terminal = Get-TerminalProgram
	if ($terminal) {
		$tabScript = Get-TabScriptPath $BranchName
		$branchArg = ConvertTo-PsQuoted $BranchName
		@"
. $(ConvertTo-PsQuoted (Join-Path $PSScriptRoot "Common\common.ps1"))
Set-Location -LiteralPath $(ConvertTo-PsQuoted $wtPath)
Fetch-Branch $branchArg
if (`$LASTEXITCODE -eq 0) { Ensure-FetchRefspec $branchArg }
Write-Host ''
Write-Host $(ConvertTo-PsQuoted "== Worktree: $BranchName ==")
Write-Host ''
"@ | Set-Content -LiteralPath $tabScript -Encoding UTF8
		Open-TerminalTab -Terminal $terminal -Title $BranchName -Directory $wtPath -Command 'pwsh', '-NoLogo', '-NoExit', '-File', $tabScript
		if (-not $LASTEXITCODE) {
			Write-Host "Opened tab for worktree: $BranchName" -ForegroundColor Cyan
			return $true
		}
		# Without the tab: the fetch and the cd hint here.
	}
	Fetch-Branch $BranchName | Out-Host
	if ($LASTEXITCODE -eq 0) { Ensure-FetchRefspec $BranchName | Out-Host }
	Write-Host ""
	Write-Host "  Worktree path: $wtPath" -ForegroundColor Cyan
	Write-Host "  Run: cd `"$wtPath`"" -ForegroundColor Cyan
	Write-Host ""
	return $true
}

# A typed name can differ in case from a local branch; git needs the exact name.
# Returns the local spelling when only a case-insensitive match exists.
function Get-LocalBranchSpelling {
	param([string]$Name, [string[]]$LocalBranches)
	if ($LocalBranches -ccontains $Name) { return $Name }
	$match = $LocalBranches | Where-Object { $_ -ieq $Name } | Select-Object -First 1
	if ($match) { return $match }
	return $Name
}

# The branch names of origin, or $null when they could not be listed (the message is shown
# here). With the list, the refspecs and the origin refs of the branches that origin deleted
# go away (Repair-FetchRefspecs): such a refspec stops each plain `git fetch`.
function Get-OriginBranches {
	$heads = Get-OriginHeads $WorkDir
	if ($null -eq $heads) {
		Write-Host "Error: could not list the branches of origin (exit $LASTEXITCODE)." -ForegroundColor Red
		return $null
	}
	Repair-FetchRefspecs -Path $WorkDir -OriginHeads $heads
	return , $heads
}

# What a name that is not a local branch stands for: origin's branch of that exact name,
# else a sibling repository <repo>.<name>, else origin's branch with the name in another
# case. Returns @{ Branch = <origin's spelling> } or @{ Sibling = <path> }, or $null after
# an error message.
function Resolve-RemoteTarget {
	param([string]$Name)
	$originBranches = Get-OriginBranches
	if ($null -ne $originBranches) {
		$exact = $originBranches | Where-Object { $_ -ceq $Name } | Select-Object -First 1
		if ($exact) { return @{ Branch = $exact } }
	}

	$sibling = Find-SiblingRepo $Name
	if ($sibling) { return @{ Sibling = $sibling } }

	if ($null -eq $originBranches) { return $null }
	$otherCase = $originBranches | Where-Object { $_ -ieq $Name } | Select-Object -First 1
	if ($otherCase) { return @{ Branch = $otherCase } }
	Write-Host "Error: branch '$Name' not found on origin." -ForegroundColor Red
	return $null
}

$WorkDir, $Branch = Resolve-WorkDirArg $WorkDir $Branch
if ($WorkDir) {
	if (-not (Test-Path -LiteralPath $WorkDir -PathType Container)) {
		Write-Host "Error: WorkDir does not exist: $WorkDir" -ForegroundColor Red
		Wait-AnyKey
		exit 1
	}
	Set-Location -LiteralPath (Resolve-Path -LiteralPath $WorkDir).ProviderPath
}

# Validate git repository. Inside .git or a bare repository git answers "false" with exit 0,
# and checkouts there fail.
$ErrorActionPreference = "Continue"
$insideWorkTree = "$(git rev-parse --is-inside-work-tree 2>$null)".Trim()
$ErrorActionPreference = "Stop"
if ($insideWorkTree -ne 'true') {
	Write-Host "Error: not a git repository." -ForegroundColor Red
	Wait-AnyKey
	exit 1
}
Assert-NotInBaseline

# Keep every operation anchored to the repository selected by the caller. This
# is also passed explicitly to parallel runspaces below, whose location must not
# be used to decide which repository Git operates on.
$WorkDir = Get-RepoRoot

# Handle empty repo (no commits yet). HEAD can also be unborn after `git checkout --orphan`
# in a repository with branches, or after `git init` + `git remote add` for a repository
# that has them on origin: neither is empty, and a new initial commit there would start
# a history unrelated to origin's.
$ErrorActionPreference = "Continue"
git rev-parse -q --verify HEAD *> $null
$hasHead = $LASTEXITCODE -eq 0
$ErrorActionPreference = "Stop"
if (-not $hasHead -and -not (Get-LocalBranches)) {
	$ErrorActionPreference = "Continue"
	git remote get-url origin *> $null
	$hasOrigin = $LASTEXITCODE -eq 0
	$ErrorActionPreference = "Stop"
	# The flow pushes the initial commit to origin. Without origin it could not, and the
	# history may live on a remote of another name.
	if (-not $hasOrigin) {
		Write-Host "Error: this repository has no commits, no branches and no 'origin' remote." -ForegroundColor Red
		Wait-AnyKey
		exit 1
	}
	$originBranches = Get-OriginBranches
	# Unknown when origin cannot be listed: do not create anything
	if ($null -eq $originBranches) { Wait-AnyKey; exit 1 }
	$isEmpty = $originBranches.Count -eq 0
} else {
	$isEmpty = $false
}
if ($isEmpty) {
	$branchName = Select-InitialBranch
	if (-not $branchName) { exit 0 }
	$ok = Initialize-EmptyRepoBranch $branchName
	if (-not $ok) { Wait-AnyKey; exit 1 }
	exit 0
}

# If branch was passed as argument — handle it directly without menu
if ($Branch) {
	$localBranches    = Get-LocalBranches
	$worktreeBranches = Get-WorktreeBranches
	$Branch           = Get-LocalBranchSpelling $Branch $localBranches

	$isLocal    = $localBranches -contains $Branch
	$isWorktree = $worktreeBranches -contains $Branch

	if ($isWorktree) {
		if (-not (Open-ExistingWorktree $Branch)) { Wait-AnyKey; exit 1 }
		exit 0
	}

	if ($isLocal) {
		git checkout $Branch
		exit $LASTEXITCODE
	}

	$target = Resolve-RemoteTarget $Branch
	if (-not $target) { Wait-AnyKey; exit 1 }
	if ($target.Sibling) {
		Open-SiblingRepo -RepoPath $target.Sibling -Label $Branch
		exit 0
	}
	$Branch = $target.Branch

	if (-not (Ensure-Fzf)) { Wait-AnyKey; exit 1 }

	$rc = Invoke-WorktreeOrCheckout -BranchName $Branch
	if ($null -eq $rc) { Write-Host "Cancelled." -ForegroundColor Yellow; exit 0 }
	exit $rc
}

# No branch specified — show interactive menu
if (-not (Ensure-Fzf)) { Wait-AnyKey; exit 1 }

while ($true) {
	$localBranches    = Get-LocalBranches
	$worktreeBranches = Get-WorktreeBranches
	$wtSet            = $worktreeBranches
	# The full ref: --short gives heads/<name> when a tag has the same name
	$currentBranch    = "$(git symbolic-ref -q HEAD 2>$null)" -replace '^refs/heads/', ''
	$baseBranch       = Get-BaseBranch

	# Full ref names in the counts too: a tag of the same name would win over the branch.
	# (common.ps1 needs PowerShell 7, so ForEach-Object -Parallel is always there.)
	$rawEntries = @($localBranches | ForEach-Object -Parallel {
		$b         = $_
		$repoRoot  = $using:WorkDir
		$currentB  = $using:currentBranch
		$baseB     = $using:baseBranch
		$UP        = $using:UP
		$DOWN      = $using:DOWN
		$EQ        = $using:EQ
		$isCurrent = $b -eq $currentB
		$isWt      = $using:wtSet -contains $b
		$marker    = if ($isCurrent) { "*" } elseif ($isWt) { "+" } else { " " }

		$ErrorActionPreference = "Continue"

		$syncOrigin = ""
		git -C $repoRoot rev-parse -q --verify "refs/remotes/origin/${b}" *> $null
		if ($LASTEXITCODE -eq 0) {
			$ab = git -C $repoRoot rev-list --left-right --count "refs/remotes/origin/${b}...refs/heads/${b}" 2>$null
			if ($ab -match "^\s*(\d+)\s+(\d+)\s*$") {
				$behind = [int]$Matches[1]; $ahead = [int]$Matches[2]
				$syncOrigin = if ($ahead -gt 0 -and $behind -gt 0) { "ORIGIN: ${UP}${ahead} ${DOWN}${behind}" }
				              elseif ($ahead  -gt 0)               { "ORIGIN: ${UP}${ahead}"                  }
				              elseif ($behind -gt 0)               { "ORIGIN: ${DOWN}${behind}"               }
				              else                                  { "ORIGIN: ${EQ}"                          }
			}
		} else { $syncOrigin = "ORIGIN: n/a" }

		$syncBase = ""
		if ($baseB -and $b -ne $baseB) {
			$ab2 = git -C $repoRoot rev-list --left-right --count "refs/heads/${baseB}...refs/heads/${b}" 2>$null
			if ($ab2 -match "^\s*(\d+)\s+(\d+)\s*$") {
				$behind2 = [int]$Matches[1]; $ahead2 = [int]$Matches[2]
				$syncBase = if ($ahead2 -gt 0 -and $behind2 -gt 0) { "from ${baseB}: ${UP}${ahead2} ${DOWN}${behind2}" }
				            elseif ($ahead2  -gt 0)                { "from ${baseB}: ${UP}${ahead2}"                   }
				            elseif ($behind2 -gt 0)                { "from ${baseB}: ${DOWN}${behind2}"                }
				            else                                   { "from ${baseB}: ${EQ}"                             }
			}
		}

		$dirtyStr = ""
		if ($isCurrent) {
			if (git -C $repoRoot status --porcelain --ignored=no 2>$null) { $dirtyStr = " [dirty]" }
		}

		[PSCustomObject]@{ Marker = $marker; Branch = $b; SyncOrigin = $syncOrigin; SyncBase = $syncBase; Dirty = $dirtyStr }
	} -ThrottleLimit 8)

	$maxLen     = ($rawEntries | ForEach-Object { $_.Branch.Length   } | Measure-Object -Maximum).Maximum
	$maxBaseLen = ($rawEntries | ForEach-Object { $_.SyncBase.Length } | Measure-Object -Maximum).Maximum

	$sortedEntries = $rawEntries | Sort-Object {
		if ($_.Marker -eq "*") { 0 }
		elseif ($_.Branch -eq "master" -or $_.Branch -eq "main") { 1 }
		elseif ($_.Marker -eq "+") { 2 }
		else { 3 }
	}, Branch

	$esc    = [char]27
	$yellow = "$esc[93m"
	$cyan   = "$esc[96m"
	$bold   = "$esc[1m"
	$reset  = "$esc[0m"

	# The name is the first tab-separated field, the only one fzf searches (--nth=1): a typed name
	# must not match a branch through the digits and letters of its status columns
	$menuEntries = $sortedEntries | ForEach-Object {
		$padded  = $_.Branch.PadRight($maxLen)
		$padBase = $_.SyncBase.PadRight($maxBaseLen)
		$line    = "$($_.Marker) $padded  `t$padBase    $($_.SyncOrigin)$($_.Dirty)"
		if ($_.Marker -eq "*")     { "${bold}${yellow}${line}${reset}" }
		elseif ($_.Marker -eq "+") { "${cyan}${line}${reset}" }
		else { $line }
	}

	$lines = @($menuEntries | fzf `
		--style=minimal --height=40% --no-info --layout=reverse `
		--pointer=">" --gutter=" " `
		--color="pointer:green,fg+:green:bold,bg+:-1" `
		--ansi `
		--delimiter="`t" --nth=1 --tabstop=4 `
		--print-query `
		--header="Enter=select, or type a name to fetch from origin. Ctrl+Enter=use the typed name. Del=delete, Alt+D=delete merged, +=PRs/URL, Alt+M=merge, Esc=quit" `
		--header-first `
		--expect="del,+,esc,alt-m,alt-d,ctrl-j")
	$code = $LASTEXITCODE

	# Ctrl-C / Ctrl-G abort (Esc is captured by --expect instead).
	if ($code -eq 130) { exit 0 }
	if (-not $lines) { exit 0 }

	# Output order with --print-query + --expect: [0]=query, [1]=key, [2..]=selection.
	$query          = "$($lines[0])"
	$keyUsed        = if ($lines.Count -gt 1) { "$($lines[1])".Trim() } else { "" }
	$rawLine        = if ($lines.Count -gt 2) { "$($lines[2])" } else { "" }
	$branchSelected = (($rawLine -split "`t", 2)[0] -replace "^[*+ ] ", "").Trim()

	# A typed name can still match a longer listed name ('AEM/WI001' in 'AEM/WI0012345'):
	# Ctrl+Enter (ctrl-j) takes the typed name as it is, like in the '+' menu. With nothing
	# typed, it keeps the highlighted branch.
	if ($keyUsed -eq "ctrl-j") {
		if ($query.Trim()) { $branchSelected = $query.Trim() }
		$keyUsed = ""
	}

	# Nothing in the list matched — act on the typed name so a branch that isn't
	# listed (only on origin) can still be fetched and created locally. Only for
	# Enter: Alt+M and Del must never act on half-typed text. A plain letter key
	# would end the input when typed in a name, so merge is on Alt+M.
	if (-not $branchSelected -and -not $keyUsed -and $query.Trim()) { $branchSelected = $query.Trim() }

	if ($keyUsed -eq "esc") { exit 0 }

	# The merged branches of the repository, and the branches that origin does not have, in the list of DeleteMerged.
	# It deletes a worktree in a new tab; then this list shows the branches again.
	if ($keyUsed -eq "alt-d") {
		$global:LASTEXITCODE = 0
		& (Join-Path $PSScriptRoot "DeleteMerged.ps1") -WorkDir $WorkDir
		# Its messages stay above the list, but a failure needs a look.
		if ($LASTEXITCODE) { Wait-AnyKey }
		continue
	}

	if ($keyUsed -eq "alt-m") {
		if ($branchSelected) {
			Invoke-MergeWithResolution -SourceBranch $branchSelected
			Wait-AnyKey
		}
		continue
	}

	if ($keyUsed -eq "+") {
		$prBranch = Select-PR
		if (-not $prBranch) { continue }
		$branchSelected = $prBranch
	}

	if (-not $branchSelected) { continue }

	if ($keyUsed -eq "del") {
		Remove-Branch -BranchName $branchSelected
		$ErrorActionPreference = "Continue"
		git worktree prune 2>$null
		$ErrorActionPreference = "Stop"
		continue
	}

	# --- Act on selected branch ---
	$branchSelected = Get-LocalBranchSpelling $branchSelected $localBranches
	$isLocal    = $localBranches -contains $branchSelected
	$isWorktree = $worktreeBranches -contains $branchSelected

	if ($isWorktree) {
		if (-not (Open-ExistingWorktree $branchSelected)) { Wait-AnyKey; continue }
		exit 0
	}

	if ($isLocal) {
		# A branch from '+' (a PR or a typed name) can also be opened in a new worktree.
		if ($keyUsed -eq "+" -and $branchSelected -ne $currentBranch) {
			$rc = Invoke-WorktreeOrCheckout -BranchName $branchSelected -Local
			if ($null -eq $rc) { continue }
			exit $rc
		}
		git checkout $branchSelected
		exit $LASTEXITCODE
	}

	# Branch not local — check remote
	$target = Resolve-RemoteTarget $branchSelected
	if (-not $target) { Wait-AnyKey; continue }
	if ($target.Sibling) {
		Open-SiblingRepo -RepoPath $target.Sibling -Label $branchSelected
		exit 0
	}
	$branchSelected = $target.Branch

	Write-Host ""
	Write-Host "Branch '$branchSelected' does not exist locally." -ForegroundColor Cyan
	Write-Host ""

	$rc = Invoke-WorktreeOrCheckout -BranchName $branchSelected
	if ($null -eq $rc) { continue }
	exit $rc
}
