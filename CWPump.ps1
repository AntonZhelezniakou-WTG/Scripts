param(
	[string]$WorkDir,
	[switch]$Force,
	[switch]$Verify,
	[switch]$WhatIf,
	[switch]$Rescan,
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = "Stop"
if ($Help) {
	@'
CWPump [-WorkDir <checkout>] [-Force] [-Verify] [-WhatIf] [-Rescan]
Synchronize build output and local files without merging or building.
On Linux, run in a linked worktree. Build the main checkout first.
-WhatIf lists the sources and destinations without writing. -Rescan ignores the saved inventory.
-Verify compares file contents on Linux and shared blocks on Windows.
-Force refreshes bin even if the destination has newer output.
'@
	exit 0
}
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

# Linux builds have no cwsync baseline or build2 marks. Only an explicit CWPump
# copies the local output. Never follow a link out of either checkout.
function Test-LinkedPath {
	param([string]$Base, [string]$Relative)
	$path = $Base
	foreach ($part in $Relative.Split('/')) {
		if ($part -in '', '.', '..', '.git' -or $part.Contains('\')) { throw "Invalid inventory path: $Relative" }
		$path = Join-Path $path $part
		if ([IO.FileInfo]::new($path).LinkTarget) { return $true }
	}
	$false
}

function Sync-LinuxWorktree {
	$root = Get-RepoRoot
	if (-not $root) { throw 'Run CWPump in a Git worktree.' }
	$main = Get-MainWorktreePath $root
	if (-not $main -or [IO.Directory]::Exists((Join-Path $root '.git'))) {
		throw 'The main checkout supplies the build output. Run CWPump in a linked worktree.'
	}
	$branch = git -C $main branch --show-current
	$commit = git -C $main rev-parse --verify HEAD
	if ($LASTEXITCODE -or -not $commit) { throw 'Cannot read the main checkout.' }
	Write-Host "Source: $main ($branch at $(Get-BaselineShort $commit))" -ForegroundColor Cyan
	Write-Host "Worktree: $root" -ForegroundColor Cyan
	$ErrorActionPreference = 'Continue'
	git -C $root merge-base --is-ancestor $commit HEAD
	$ancestry = $LASTEXITCODE
	$ErrorActionPreference = 'Stop'
	if ($ancestry -gt 1) { throw 'Cannot compare the two checkouts.' }
	if ($branch -notin 'master', 'main' -or $ancestry) {
		Write-Warning 'The source is off the main branch or its commit is missing from this worktree. Output can be incompatible.'
		if (-not $WhatIf -and -not (Confirm-Action 'Continue anyway?' -Color Yellow -Unattended No)) { throw 'Sync cancelled.' }
	}

	$entry = @{ repo = [IO.Path]::GetRelativePath((Get-PathsConfig).githubBase, $main) }
	$inventory = Get-CheckoutInventory -Source $main -Entry $entry -Rescan:$Rescan -NoSave:$WhatIf
	$bins = @($inventory.TopTargets | ForEach-Object { [IO.Path]::GetRelativePath($main, $_.BinDir) })
	if (-not $bins.Count) { throw 'The main checkout has no tracked Build.xml targets.' }
	$items = @($inventory.Items | Where-Object { $_.Kind -in 'copy', 'copyIfNewer', 'agent' })
	# Agent files can be untracked without a matching ignore rule.
	$paths = @($bins) + @($items | ForEach-Object Path) + $InventoryDefaultAgentFiles + $InventoryDefaultAgentFolders
	$copied = 0
	$readyBins = @()
	foreach ($relative in ($paths | Sort-Object -Unique -CaseSensitive)) {
		$from = Join-Path $main $relative
		$to = Join-Path $root $relative
		$isBin = $relative -cin $bins
		if ((Test-LinkedPath $main $relative) -or (Test-LinkedPath $root $relative) -or
			($isBin -and (Get-LinkedBinPath $to))) {
			Write-Warning "Skipped link at $relative."
			continue
		}
		if (-not (Test-Path -LiteralPath $from) -or -not [IO.Directory]::Exists([IO.Path]::GetDirectoryName($to))) { continue }
		if ($isBin -and -not [IO.Directory]::Exists($from)) { continue }
		$tracked = git -C $root ls-files --cached --with-tree=HEAD -- ":(literal)$relative"
		if ($LASTEXITCODE) { throw "Cannot check tracked files in $relative." }
		if ($tracked) { Write-Warning "Skipped tracked content at $relative."; continue }
		$item = $items | Where-Object { $_.Path -ceq $relative } | Select-Object -First 1
		if ($item) {
			$different = @(Get-InventoryPackageFiles $item | Where-Object {
				-not (Test-SameFileContent (Join-Path $main $_) (Join-Path $root $_))
			})
			if ($different) { Write-Warning "Skipped $relative because the package definitions differ."; continue }
		}
		$directory = [IO.Directory]::Exists($from)
		if ((Test-Path -LiteralPath $to) -and $directory -ne [IO.Directory]::Exists($to)) { throw "File type mismatch at $relative." }
		Write-Host "  $from -> $to"
		if ($isBin) { $readyBins += $relative }
		if ($WhatIf) { continue }
		if ($isBin -and -not [IO.Directory]::Exists($to)) {
			# Btrfs can share the data blocks of a new tree. Publish only a complete copy.
			$temp = Join-Path (Get-CheckoutGitDir $root) "cwpump-$([guid]::NewGuid().ToString('N'))"
			try {
				& /usr/bin/cp -a --reflink=auto -- $from $temp
				if ($LASTEXITCODE) { throw "Cannot copy $relative." }
				[IO.Directory]::Move($temp, $to)
			} finally {
				if ([IO.Directory]::Exists($temp)) { [IO.Directory]::Delete($temp, $true) }
			}
		} else {
			$options = @('-rltp', '--safe-links', '--exclude=.git')
			if ($isBin -and $Force) { $options += '--ignore-times' } else { $options += '--update' }
			if ($Verify) { $options += '--checksum' }
			if (-not $isBin) { $options += '--exclude=worktrees', '--exclude=*.lock' }
			if ($directory) { $from += '/' }
			& rsync @options -- $from $to
			if ($LASTEXITCODE) { throw "rsync failed for $relative." }
		}
		$copied++
	}
	if (-not $readyBins) { Write-Warning 'No build output available to sync. Check the main build and the target paths.' }
	# Some projects refer to Bin and others to bin. Reproduce the local alias only.
	$aliasPath = Join-Path $root 'Bin'
	if ('bin' -cin $readyBins -and [IO.DirectoryInfo]::new((Join-Path $main 'Bin')).LinkTarget -ceq 'bin' -and
		-not (Test-Path -LiteralPath $aliasPath) -and -not [IO.FileInfo]::new($aliasPath).LinkTarget -and
		-not (git -C $root ls-files --with-tree=HEAD -- Bin) -and -not $LASTEXITCODE) {
		Write-Host '  Bin -> bin'
		if (-not $WhatIf -and [IO.Directory]::Exists((Join-Path $root 'bin'))) { $null = [IO.Directory]::CreateSymbolicLink($aliasPath, 'bin') }
	}
	if ($WhatIf) { Write-Host 'What if: no files changed.' }
	else { Write-Host "CWPump complete. Synchronized $copied items." -ForegroundColor Green }
}

$UnattendedRun = [Console]::IsInputRedirected
if ($WorkDir) { Set-Location -LiteralPath $WorkDir }
Assert-NotInBaseline
# A release worktree of Patchback has the bin of its release, not of master.
Assert-NotReleaseWorktree 'CWPump'

try {
	if ($IsLinux) {
		Sync-LinuxWorktree
		exit 0
	}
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
