param(
	[string]$WorkDir,
	[switch]$Force,
	[switch]$Verify,
	[switch]$WhatIf,
	[switch]$Rescan
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Common\common.ps1")

# CWPump [-WorkDir <checkout>] [-Force] [-Verify] [-WhatIf] [-Rescan]
# Brings the untracked content of the main copy or a worktree of a repository with an entry in the baselines
# section of Paths.json to the source checkout, without a merge:
# - An entry with a baseline (CargoWise): bin from the baseline for the baseline commit, the content that the
#   main copy owns by its inventory (BuildFlags.props, agent instructions), and shared blocks for the tracked
#   files. -Force replaces bin also when it has the build of the baseline commit already. -Verify compares the
#   clusters of all files, not only of the files that Git wrote after the last pass.
# - An entry without a baseline (DevTools): the bin folders of the top targets of the main copy whose build marks
#   are valid for its commit, and the content of the main copy by its inventory. -Force copies each valid bin
#   folder also when the worktree has its build already.
# -WhatIf shows what CWPump copies and changes nothing. -Rescan makes the inventory of the main copy again.
# Common/Baseline.ps1 has the details. CWPump asks nothing about unknown content: pump asks.

if ($WorkDir) { Set-Location -LiteralPath $WorkDir }
Assert-NotInBaseline
# A release worktree of Patchback has the bin of its release, not of master.
Assert-NotReleaseWorktree 'CWPump'

try {
	$entry = Get-BaselineConfig
	if (-not $entry) { throw 'Run CWPump in the main copy or a worktree of a repository with an entry in the baselines section of Paths.json.' }
	$ErrorActionPreference = "Continue"
	$root = Get-RepoRoot
	$ErrorActionPreference = "Stop"
	if (-not $root) { throw 'Cannot find the root of the worktree.' }
	Write-Host "Checkout: $root" -ForegroundColor Cyan
	$inventory = Get-CheckoutInventory -Source $entry.mainCopy -Entry $entry -Rescan:$Rescan -NoSave:$WhatIf

	if ($entry.baseline) {
		$commit = Get-ReadyBaselineCommit $entry
		if (-not $WhatIf) { Update-BaselineRef $entry $commit }
		$short = Get-BaselineShort $commit

		# bin gets the build of the baseline commit, which matches only a branch that contains this commit.
		$ErrorActionPreference = "Continue"
		git merge-base --is-ancestor $commit HEAD 2>$null
		$contains = $LASTEXITCODE -eq 0
		$ErrorActionPreference = "Stop"
		Write-Host "Baseline: $($entry.baseline) at $short" -ForegroundColor Cyan
		Show-InventoryReport $inventory
		if ($WhatIf) {
			$recorded = Get-CheckoutBaselineCommit $root
			$what = if ($Force -or $recorded -ne $commit) { 'gets the baseline bin' } else { 'has the build of the baseline commit already' }
			Write-Host "What if: bin $what; the content of the main copy and the shared blocks are updated." -ForegroundColor Cyan
			if (-not $contains) { Write-Host "The branch does not contain the baseline commit ${short}: bin would not match the code." -ForegroundColor Yellow }
			exit 0
		}
		if (-not $contains) {
			Write-Host "The branch does not contain the baseline commit $short. Run pump first, or bin does not match the code." -ForegroundColor Yellow
			if (-not (Confirm-Action "Continue anyway?" -Color Yellow)) { exit 1 }
		}
		$null = Sync-BaselineCheckout -Baseline $entry -Root $root -Commit $commit -ForceBin:$Force -Verify:$Verify -Inventory $inventory
		Write-Host "CWPump complete." -ForegroundColor Green
		exit 0
	}

	if ((Get-BaselineNormalizedPath $root) -ieq (Get-BaselineNormalizedPath $entry.mainCopy)) {
		throw 'The main copy is the source of the build output. Run CWPump in one of its worktrees.'
	}
	$source = Get-SourceCheckoutState $entry
	$states = @()
	if ($source.Ready) {
		$states = @(Get-SourceBuildStates $source $inventory.TopTargets)
		Show-SourceReport -State $source -BuildStates $states -Root $root
		# A bin folder matches only a branch that contains the commit of its build.
		$ErrorActionPreference = "Continue"
		git merge-base --is-ancestor $source.Commit HEAD 2>$null
		$contains = $LASTEXITCODE -eq 0
		$ErrorActionPreference = "Stop"
		if (-not $contains) {
			Write-Host "The branch does not contain $(Get-BaselineShort $source.Commit) of the main copy. Run pump first, or the bin folders do not match the code." -ForegroundColor Yellow
			if (-not $WhatIf -and -not (Confirm-Action "Continue anyway?" -Color Yellow)) { exit 1 }
		}
	} else {
		Write-Host "No build output is copied: $($source.Reason)." -ForegroundColor Yellow
	}
	Show-InventoryReport $inventory
	if ($WhatIf) {
		Write-Host "What if: CWPump copies the bin folders marked 'copy' and the content of the main copy." -ForegroundColor Cyan
		exit 0
	}
	$sync = Sync-SourceCheckout -Entry $entry -Root $root -State $source -BuildStates $states -Inventory $inventory -ForceBin:$Force
	$replaced = @($sync.Replaced)
	if (@($sync.Failed).Count -gt 0) {
		Write-Host "These bin folders were not replaced: $(@($sync.Failed) -join ', '). Close the programs that use them, then run CWPump again." -ForegroundColor Yellow
		exit 1
	}
	Write-Host "CWPump complete: $($replaced.Count) bin folders copied." -ForegroundColor Green
	exit 0
} catch {
	Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
	exit 1
}
