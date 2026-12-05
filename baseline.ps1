# No declared parameters: PowerShell would bind the short options of cwsync, such as -s and -d, to
# parameters of this script by their first letters. $args holds all arguments as they are.
param()

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Common\common.ps1")

$SkipCwSync = $false
$Verify = $false
$CwSyncArgs = @(foreach ($argument in $args) {
	if ($argument -ieq '-SkipCwSync') { $SkipCwSync = $true }
	elseif ($argument -ieq '-Verify') { $Verify = $true }
	else { $argument }
})

# baseline [-SkipCwSync] [-Verify] [<other arguments of cwsync run>]
# Updates the baseline of a repository (the baselines section of Paths.json) with `cwsync run --repo
# <baseline>`, marks its commit as ready, and brings the main copy to it:
# - on the branch of the baseline (master), a fast-forward to the baseline commit; the script stashes the
#   changes of tracked files before it and restores them after it;
# - on another branch, the local master moves to the baseline commit, and the files stay as they are;
# - bin becomes a clone copy of the baseline bin, and the tracked files share blocks with the baseline.
# Worktrees get the new commit with pump. -SkipCwSync does the steps after a cwsync run that the user
# started. -Verify compares the clusters of all files of the main copy. Common/Baseline.ps1 has the details.
# First, also with -SkipCwSync, the remote of the baseline becomes narrow (Repair-BaselineRemote): the one refspec of
# its branch, origin/HEAD on it, and no other remote-tracking refs.

# The baseline of the repository of the current folder, of the baseline in the current folder, or the only one.
# An entry without a baseline path, such as DevTools, has no baseline: build2 marks the builds of its main copy.
function Select-Baseline {
	$entry = Get-BaselineConfig
	if ($entry -and -not $entry.baseline) {
		throw "$($entry.repo) has no baseline: its main copy is the source of the build output. Build its targets there with build2, and run pump in the worktrees."
	}
	if (-not $entry) { $entry = Get-BaselineOfPath }
	if ($entry) { return $entry }
	$entries = @(Get-BaselineEntries | Where-Object { $_.baseline })
	if ($entries.Count -eq 1) { return $entries[0] }
	throw 'Run baseline in the main copy of a repository with a baseline (the baselines section of Paths.json).'
}

# Moves the local branch of the baseline in the main copy to the baseline commit. cwsync selects a commit
# that is older than origin, so a pull can put the local branch ahead of it: when origin has all its commits,
# the move back loses nothing. Stops when the local branch has commits that are only local.
function Update-MainCopyBranch {
	param($Baseline, [string]$Commit)
	$main = $Baseline.mainCopy
	$branch = $Baseline.branch
	$short = Get-BaselineShort $Commit
	$ErrorActionPreference = "Continue"
	$current = git -C $main symbolic-ref --short -q HEAD 2>$null
	$local = git -C $main rev-parse --verify -q "refs/heads/$branch" 2>$null
	if ($local) {
		git -C $main merge-base --is-ancestor $local $Commit 2>$null
		$behind = $LASTEXITCODE -eq 0
		git -C $main merge-base --is-ancestor $local "refs/remotes/origin/$branch" 2>$null
		$onOrigin = $LASTEXITCODE -eq 0
	}
	$ErrorActionPreference = "Stop"
	if ($local -eq $Commit) {
		Write-Host "The local '$branch' is at $short already." -ForegroundColor DarkGray
		return
	}
	if ($local -and -not $behind) {
		if (-not $onOrigin) {
			throw "The local '$branch' of the main copy has commits that are not in the baseline commit $short and not on origin. Push or move them, then run 'baseline -SkipCwSync'."
		}
		Write-Host "The local '$branch' is ahead of the baseline commit. origin has its commits: it moves back to $short." -ForegroundColor Yellow
	}
	if ($current -ne $branch) {
		Write-Host "Moving the local '$branch' to $short (the main copy is on '$current')..." -ForegroundColor Cyan
		$ErrorActionPreference = "Continue"
		git -C $main branch -f $branch $Commit
		$branchExit = $LASTEXITCODE
		$ErrorActionPreference = "Stop"
		if ($branchExit -ne 0) { throw "Cannot move the local '$branch'." }
		return
	}

	Write-Host "Moving '$branch' to $short..." -ForegroundColor Cyan
	$ErrorActionPreference = "Continue"
	$changes = @(git -C $main status --porcelain --untracked-files=no 2>$null)
	$ErrorActionPreference = "Stop"
	$stashed = $false
	if ($changes) { $stashed = Invoke-Stash $main "baseline: changes before the move to $short" }
	$ErrorActionPreference = "Continue"
	git -C $main reset --keep --quiet $Commit
	$resetExit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"
	if ($stashed) { Invoke-StashPop $main }
	if ($resetExit -ne 0) { throw "The move of '$branch' to $short failed." }
}

try {
	$baseline = Select-Baseline
	$root = $baseline.baseline
	if (Get-Process -Name cwsync -ErrorAction SilentlyContinue) { throw 'cwsync is running. Wait until it ends.' }
	# Only the branch of the baseline: a plain git fetch would bring thousands of branches of origin.
	Repair-BaselineRemote $baseline

	if (-not $SkipCwSync) {
		# Without the mark, no script uses the baseline while cwsync changes it, or after cwsync fails.
		Remove-Item -LiteralPath (Get-BaselineMarkerPath $baseline) -Force -ErrorAction SilentlyContinue
		Write-Host "== cwsync run --repo $root ==" -ForegroundColor Cyan
		$ErrorActionPreference = "Continue"
		cwsync run --repo $root @CwSyncArgs
		$syncExit = $LASTEXITCODE
		$ErrorActionPreference = "Stop"
		if ($syncExit -ne 0) { throw "cwsync failed (exit code $syncExit). The baseline is not marked as ready." }
	}

	$commit = Get-BaselineCommit $baseline
	Set-Content -LiteralPath (Get-BaselineMarkerPath $baseline) -Value $commit
	$short = Get-BaselineShort $commit
	Write-Host "The baseline commit $short is ready." -ForegroundColor Green

	Write-Host ""
	Write-Host "== Main copy: $($baseline.mainCopy) ==" -ForegroundColor Cyan
	Update-BaselineRef $baseline $commit
	Update-MainCopyBranch $baseline $commit
	$null = Sync-BaselineCheckout -Baseline $baseline -Root $baseline.mainCopy -Commit $commit -Verify:$Verify
	Write-Host "The main copy has the baseline build of $short. Worktrees get it with pump." -ForegroundColor Green
	$ErrorActionPreference = "Continue"
	git -C $baseline.mainCopy merge-base --is-ancestor $commit HEAD 2>$null
	$contains = $LASTEXITCODE -eq 0
	$ErrorActionPreference = "Stop"
	if (-not $contains) {
		Write-Host "The current branch of the main copy does not contain ${short}: bin does not match its code. Run pump in the main copy." -ForegroundColor Yellow
	}
	exit 0
} catch {
	Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
	exit 1
}
