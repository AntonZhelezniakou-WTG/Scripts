[CmdletBinding()]
param(
	[string]$WorkDir,
	[string]$Target,
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility }
$ErrorActionPreference = 'Stop'
if ($Help) {
	@'
pull [main|master] [-WorkDir <folder>]
With no target, pull the configured upstream of the current branch.
With main or master, confirm a fast-forward of that local branch.
If it advances, run pump on the feature branch without running a build plan.
Use a terminal to answer questions about the base branch or local changes.
'@
	exit 0
}
. (Join-Path $PSScriptRoot 'Common/common.ps1')
$UnattendedRun = [Console]::IsInputRedirected

trap {
	Write-ErrorLine "pull: $($_.Exception.Message)"
	exit 1
}

function Assert-PullReady {
	param([string]$Path)
	$gitDir = Get-CheckoutGitDir $Path
	$operation = Get-PullOperation $gitDir
	if ($operation) { throw "There is $operation in progress in $Path. Finish or abort it first." }
	if (Test-Path -LiteralPath (Join-Path $gitDir 'index.lock')) { throw "The Git index is locked in $Path." }
}

# A branch can track a remote branch with a different name.
function Get-PullSource {
	param([string]$BranchName)
	$ErrorActionPreference = 'Continue'
	$remote = git config --get "branch.$BranchName.remote" 2>$null
	if ($LASTEXITCODE -or -not $remote) { return }
	$merge = git config --get "branch.$BranchName.merge" 2>$null
	if ($LASTEXITCODE) { $merge = "refs/heads/$BranchName" }
	$ErrorActionPreference = 'Stop'
	if ($merge -cnotmatch '^refs/heads/(.+)$') { throw "Invalid upstream of '$BranchName': $merge" }
	$name = $Matches[1]
	$ref = if ($remote -eq '.') { $merge } else { "refs/remotes/$remote/$name" }
	[pscustomobject]@{ Remote = $remote; Branch = $name; Ref = $ref; Label = "$remote/$name" }
}

# All worktrees share the stash list. Restore the exact commit from this checkout.
function Save-PullChanges {
	param([string]$Path, [string]$Label)
	$changes = git -C $Path status --porcelain --untracked-files=no
	if ($LASTEXITCODE) { throw "Cannot check local changes in $Path." }
	if ($changes -and (Invoke-Stash $Path "auto-stash before pull $Label")) {
		$commit = Get-NewestStashCommit $Path
		if (-not $commit) { throw "Cannot locate the saved changes. Check git stash list in $Path." }
		return $commit
	}
}

function Restore-PullChanges {
	param([string]$Path, [string]$Commit)
	if (-not $Commit) { return }
	$entry = Get-StashCommitEntry $Path $Commit
	$operation = Get-PullOperation (Get-CheckoutGitDir $Path)
	if ($operation -or (Get-UnmergedPaths $Path).Count) { throw "Finish the Git operation in $Path before restoring $entry ($Commit)." }
	Write-Host "Restoring local changes in $Path..." -ForegroundColor Cyan
	$result = Restore-StashCommit $Path $Commit
	if ($result -eq 'Applied') { return }
	if ($result -eq 'Conflict' -and -not $UnattendedRun) {
		Push-Location -LiteralPath $Path
		try {
			& (Join-Path $PSScriptRoot 'conflicts.ps1') -Mode stash -StashRef $entry
			if (-not $LASTEXITCODE) { return }
		} finally { Pop-Location }
	}
	throw "Check $Path and stash $entry ($Commit). Restore failed: $result"
}

# Let git pull apply the user's merge or rebase settings. Give it only the
# upstream ref, even in a clone that fetches just one other branch by default.
function Invoke-CurrentPull {
	param($Source)
	$remote = $Source.Remote
	$name = $Source.Branch
	$spec = if ($remote -eq '.') { $Source.Ref } else { "+refs/heads/${name}:$($Source.Ref)" }
	$stash = $null
	try {
		while ($true) {
			Write-Host "Pulling $($Source.Label)..." -ForegroundColor Cyan
			$ErrorActionPreference = 'Continue'
			git pull -- $remote $spec
			$code = $LASTEXITCODE
			$ErrorActionPreference = 'Stop'
			if (-not $code) {
				if ($remote -ceq 'origin') { Ensure-FetchRefspec $name }
				return
			}

			if ((Get-UnmergedPaths $here).Count) {
				$merge = git rev-parse --quiet --verify MERGE_HEAD 2>$null
				if ($UnattendedRun -or -not $merge) { throw 'Resolve the conflicts before continuing. Check git status.' }
				& (Join-Path $PSScriptRoot 'conflicts.ps1') -AbortCommand 'merge --abort' -CommitMessage "Merged $($Source.Label). Conflicts resolved."
				if ($LASTEXITCODE) { throw 'Pull aborted.' }
				return
			}

			if ($stash -or -not (git status --porcelain --untracked-files=no)) { throw 'Pull failed.' }
			if (-not (Confirm-Action 'Stash local changes and retry?' -Unattended No)) { throw 'Pull failed. Check git status.' }
			$stash = Save-PullChanges $here $Source.Label
			if (-not $stash) { throw 'No changes were stashed. Pull stopped.' }
		}
	} finally { Restore-PullChanges $here $stash }
}

# Fast-forward only the requested branch. It can be checked out in another
# worktree or nowhere. Never merge into a different branch of the main copy.
function Update-BaseBranch {
	param([string]$BaseBranch, $Source)
	$remote = $Source.Remote
	$name = $Source.Branch
	Write-Host "Fetching $($Source.Label)..." -ForegroundColor Cyan
	if ($remote -ceq 'origin') {
		Fetch-Branch $name
		if ($LASTEXITCODE) { throw "Cannot fetch $($Source.Label)." }
		Ensure-FetchRefspec $name
	} elseif ($remote -ne '.') {
		git fetch -- $remote "+refs/heads/${name}:$($Source.Ref)" | Out-Host
		if ($LASTEXITCODE) { throw "Cannot fetch $($Source.Label)." }
	}

	$localRef = "refs/heads/$BaseBranch"
	$old = git rev-parse --verify $localRef
	if ($LASTEXITCODE) { throw "Cannot read $localRef." }
	$new = git rev-parse --verify $Source.Ref
	if ($LASTEXITCODE) { throw "Cannot read $($Source.Label)." }
	$ErrorActionPreference = 'Continue'
	git merge-base --is-ancestor $new $old
	$upToDate = $LASTEXITCODE
	$ErrorActionPreference = 'Stop'
	if ($upToDate -eq 0) {
		Write-Host "'$BaseBranch' is already up to date with $($Source.Label)." -ForegroundColor Green
		return $null
	}
	if ($upToDate -ne 1) { throw "Cannot compare '$BaseBranch' with $($Source.Label)." }
	$ErrorActionPreference = 'Continue'
	git merge-base --is-ancestor $old $new
	$ancestry = $LASTEXITCODE
	$ErrorActionPreference = 'Stop'
	if ($ancestry) { throw "Cannot fast-forward '$BaseBranch'. Check its local commits." }

	$path = Get-ExistingWtPath $BaseBranch
	if ($path) {
		if ((git -C $path symbolic-ref --quiet HEAD) -cne $localRef) { throw "Check the branch in $path." }
		$stash = if ($branch -cne $BaseBranch) {
			Assert-PullReady $path
			Save-PullChanges $path "$BaseBranch (base)"
		}
		try {
			git -C $path merge --ff-only --no-autostash $new | Out-Host
			if ($LASTEXITCODE) { throw "Cannot update '$BaseBranch' in $path." }
		} finally { Restore-PullChanges $path $stash }
	} else {
		$commonDir = git rev-parse --path-format=absolute --git-common-dir
		if ($LASTEXITCODE -or -not $commonDir) { throw 'Cannot locate the shared Git directory.' }
		$busy = Get-PullBusyBranch $commonDir $BaseBranch
		if ($busy) { throw "Cannot update '$BaseBranch' while it is $busy." }
		git update-ref -m "pull ${BaseBranch}: fast-forward" $localRef $new $old
		if ($LASTEXITCODE) { throw "Cannot update '$BaseBranch'." }
	}
	return $new
}

$WorkDir, $Target = Resolve-WorkDirArg $WorkDir $Target
if ($WorkDir) { Set-Location -LiteralPath $WorkDir }
if ($Target -and $Target -notin 'main', 'master') { throw 'Use pull, pull main or pull master.' }
$here = Get-RepoRoot
if (-not $here) { throw 'Not a git repository.' }
Set-Location -LiteralPath $here
Assert-PullReady $here
$ErrorActionPreference = 'Continue'
$branchRef = git symbolic-ref --quiet HEAD
$code = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
if ($code -or -not $branchRef) { throw 'Detached HEAD state. No branch to pull.' }
$branch = $branchRef -creplace '^refs/heads/', ''

if (-not $Target) {
	$source = Get-PullSource $branch
	if (-not $source) { throw "No remote tracking branch configured for '$branch'." }
	Invoke-CurrentPull $source
	exit 0
}

Assert-NotReleaseWorktree "pull $Target"
$baseBranch = Get-LocalBranches | Where-Object { $_ -eq $Target } | Select-Object -First 1
if (-not $baseBranch) { throw "Branch '$Target' not found locally." }
$source = Get-PullSource $baseBranch
if (-not $source) { throw "No remote configured for '$baseBranch'." }
if (-not (Confirm-Action "Pull $($source.Label) into local '$baseBranch'?" -Unattended No)) {
	Write-Host 'Cancelled.' -ForegroundColor Yellow
	exit 0
}

$updatedCommit = Update-BaseBranch $baseBranch $source
if ($branch -ceq $baseBranch) { exit 0 }
if ($updatedCommit) {
	$stash = Save-PullChanges $here $baseBranch
	try {
		& (Join-Path $PSScriptRoot 'pump.ps1') -WorkDir $here -Base $baseBranch -BaseCommit $updatedCommit -Force -NoPlan
		$pumpExit = $LASTEXITCODE
	} finally { Restore-PullChanges $here $stash }
	if ($pumpExit) { exit $pumpExit }
}

# As in the Windows command, offer to update the feature branch if its
# remote-tracking ref already shows newer commits.
$current = Get-PullSource $branch
if ($current) {
	$ErrorActionPreference = 'Continue'
	$behind = git rev-list --count "HEAD..$($current.Ref)" 2>$null
	$code = $LASTEXITCODE
	$ErrorActionPreference = 'Stop'
	if (-not $code -and [int]$behind -gt 0 -and (Confirm-Action "'$branch' is $behind commit(s) behind its remote. Pull now?" -Unattended No)) {
		Invoke-CurrentPull $current
	}
}
exit 0
