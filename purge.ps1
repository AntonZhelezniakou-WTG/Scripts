param(
	[string]$WorkDir,
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = "Stop"
if ($Help) {
	@'
purge [-WorkDir <folder>]
Switch to the main branch, prune remote refs, narrow fetch settings and run git gc --prune=now.
'@
	exit 0
}
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot "Common\common.ps1")

# purge [<folder>]
# Makes a clone narrow: switches to the main branch, deletes the remote-tracking refs of origin except those of the main
# branch, of the local branches that origin has, and of a local branch with commits that were never pushed (in one
# transaction), gives origin a fetch refspec for the main branch and each local branch that origin has only, collapses
# the duplicate keys of VS Code, and runs git gc --prune=now. It does not run in a baseline.

if ($WorkDir) {
	Set-Location -LiteralPath $WorkDir
}

# The VS Code GitHub Pull Requests extension re-adds branch.<name>.github-pr-owner-number
# (and vscode-merge-base) on every PR association instead of overwriting — a
# long-standing extension bug that piles up duplicates. Collapse each key to its
# latest value.
function Remove-DuplicateVsCodePrKeys {
	param([string]$ConfigFile)
	$ErrorActionPreference = "Continue"
	$keys = git config --file $ConfigFile --name-only --get-regexp '^branch\..*\.(github-pr-owner-number|vscode-merge-base)$' 2>$null | Sort-Object -Unique
	$ErrorActionPreference = "Stop"
	foreach ($key in @($keys | Where-Object { $_ })) {
		$values = @(git config --file $ConfigFile --get-all $key)
		if ($values.Count -gt 1) {
			git config --file $ConfigFile --unset-all $key
			git config --file $ConfigFile $key $values[-1]
			Write-Host "  Deduped: $key ($($values.Count) -> 1)" -ForegroundColor DarkGray
		}
	}
}

# A run with redirected input, such as of a script, does not wait for a key (Wait-AnyKey of Assert-NotInBaseline).
$UnattendedRun = [Console]::IsInputRedirected

$ErrorActionPreference = "Continue"
$null = git rev-parse --is-inside-work-tree 2>$null
$ErrorActionPreference = "Stop"
if ($LASTEXITCODE -ne 0) {
	Write-Host "Error: not a git repository." -ForegroundColor Red
	exit 1
}
# Only cwsync and the baseline command change a baseline: baseline keeps its remote narrow itself (Repair-BaselineRemote).
Assert-NotInBaseline

# Detect the repo's main branch (master / main / anything else origin/HEAD points to)
$ErrorActionPreference = "Continue"
$headRef = git symbolic-ref refs/remotes/origin/HEAD 2>$null
$ErrorActionPreference = "Stop"

$mainBranch = $null
if ($headRef -and "$headRef" -match 'refs/remotes/origin/(.+)') {
	$mainBranch = $Matches[1].Trim()
} else {
	foreach ($candidate in @('master', 'main')) {
		$ErrorActionPreference = "Continue"
		$null = git rev-parse --verify $candidate 2>$null
		$ErrorActionPreference = "Stop"
		if ($LASTEXITCODE -eq 0) { $mainBranch = $candidate; break }
	}
}
if (-not $mainBranch) {
	Write-Host "Error: could not determine main branch." -ForegroundColor Red
	exit 1
}

Write-Host "== Switch to $mainBranch =="
$ErrorActionPreference = "Continue"
git checkout $mainBranch 2>&1 | Out-Null
$ErrorActionPreference = "Stop"
if ($LASTEXITCODE -ne 0) {
	Write-Host "Error: failed to switch to $mainBranch. Is another process locking .git?" -ForegroundColor Red
	exit 1
}

# The full ref names: refname:short gives heads/<name> when a tag has the same name
$localBranches = @(git for-each-ref --format='%(refname)' refs/heads | ForEach-Object { $_ -replace '^refs/heads/' } | Where-Object { $_ })

# A refspec of a branch that origin does not have stops each plain git fetch: the branches of origin decide.
Write-Host "== List the branches of origin =="
$originHeads = Get-OriginHeads
if ($null -eq $originHeads) {
	Write-Host "Error: could not list the branches of origin (exit $LASTEXITCODE). Nothing was changed." -ForegroundColor Red
	exit 1
}
$onOrigin = [Collections.Generic.HashSet[string]]::new([string[]]$originHeads, [StringComparer]::Ordinal)
# The branches to keep: the main branch, and each local branch that origin has, as origin writes its name.
$kept = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
$null = $kept.Add($mainBranch)
foreach ($branch in $localBranches) { if ($onOrigin.Contains($branch)) { $null = $kept.Add($branch) } }

Write-Host "== Delete remote-tracking refs (except the main branch and the local branches on origin) =="
$gone = @(git for-each-ref refs/remotes/origin --format="%(refname)" | Where-Object {
	$_ -ne 'refs/remotes/origin/HEAD' -and -not ($_ -match '^refs/remotes/origin/(.+)$' -and $kept.Contains($Matches[1]))
})
# The origin ref of a local branch with commits that were never pushed stays: delete warns about them by that ref.
$gone = Select-UnneededOriginRefs -Path (Get-Location).Path -Refs $gone -LocalBranches $localBranches
if ($gone.Count) {
	try {
		$count = Remove-RemoteRefs (Get-Location).Path $gone
		Write-Host "  Deleted $count refs." -ForegroundColor DarkGray
	} catch {
		Write-Host "Error: $($_.Exception.Message) Close the programs that use the repository, such as Fork, and run purge again." -ForegroundColor Red
		exit 1
	}
} else {
	Write-Host "  No refs to delete." -ForegroundColor DarkGray
}

Write-Host "== Rebuild fetch refspecs in .git/config =="

$gitCommonDir = git rev-parse --path-format=absolute --git-common-dir
$configFile   = "$gitCommonDir/config"

# Remove all existing fetch refspecs for origin
$ErrorActionPreference = "Continue"
git config --file $configFile --unset-all remote.origin.fetch 2>$null
$ErrorActionPreference = "Stop"

# Add refspec for main branch
git config --file $configFile --add remote.origin.fetch "+refs/heads/${mainBranch}:refs/remotes/origin/${mainBranch}"

# Add refspec for each local branch that origin has, except the main branch
foreach ($branch in $localBranches) {
	if ($branch -eq $mainBranch) { continue }
	if (-not $kept.Contains($branch)) {
		Write-Host "  Not on origin, no refspec: $branch" -ForegroundColor DarkGray
		continue
	}
	git config --file $configFile --add remote.origin.fetch "+refs/heads/${branch}:refs/remotes/origin/${branch}"
	Write-Host "  Added refspec: $branch" -ForegroundColor DarkGray
}

Write-Host "== Dedupe VS Code PR-extension keys =="
Remove-DuplicateVsCodePrKeys $configFile

Write-Host "== Prune + GC =="
$ErrorActionPreference = "Continue"
git gc --prune=now --quiet 2>&1 | Out-Null
$ErrorActionPreference = "Stop"
if ($LASTEXITCODE -ne 0) {
	Write-Host "Warning: gc finished with errors (locked files?)" -ForegroundColor Yellow
}

Apply-GitUser (Get-RepoRoot)

Write-Host "Done"
exit 0
