# Stash helpers.

# Stash changes with a label. Returns $true if something was actually stashed.
function Invoke-Stash([string]$RepoPath, [string]$Label) {
	$before = (git -C $RepoPath stash list 2>$null | Measure-Object).Count
	$ErrorActionPreference = "Continue"
	git -C $RepoPath stash push -m $Label 2>$null | Out-Host
	$exit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"
	if ($exit -ne 0) {
		Write-Host "Stash failed." -ForegroundColor Red
		Wait-AnyKey
		exit 1
	}
	$after = (git -C $RepoPath stash list 2>$null | Measure-Object).Count
	return [bool]($after -gt $before)
}

# Pop the top stash entry, resolving conflicts via conflicts.ps1 if needed.
function Invoke-StashPop([string]$RepoPath) {
	Write-Host "Restoring stashed changes..." -ForegroundColor Cyan

	$stashRef = git -C $RepoPath stash list --max-count=1 --format="%gd" 2>$null

	$ErrorActionPreference = "Continue"
	git -C $RepoPath stash pop | Out-Host
	$exit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"

	if ($exit -ne 0) {
		$conflictsScript = Join-Path (Split-Path $PSScriptRoot -Parent) "conflicts.ps1"
		Push-Location $RepoPath
		& $conflictsScript -Mode stash -StashRef $stashRef
		Pop-Location
	}
}

# ---- Stash commits ----
# pump stashes the uncommitted changes that are in the way of its merge, and puts them back after it. It names them by
# their stash commit, not by their entry: the number of an entry changes with each new entry.

# Runs git in a checkout and takes its output. Lines: the output lines; Message: the first lines of the errors, or else
# of the output.
function Invoke-StashGit {
	param([string]$RepoPath, [string[]]$Arguments)
	$ErrorActionPreference = "Continue"
	$all = @(& git -C $RepoPath @Arguments 2>&1)
	$code = $LASTEXITCODE
	$ErrorActionPreference = "Stop"
	$lines = @($all | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" })
	$errors = @($all | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" })
	$message = (@($errors + $lines) | Where-Object { $_.Trim() } | Select-Object -First 3) -join ' '
	[pscustomobject]@{ Code = $code; Lines = $lines; Message = $message }
}

# The commit of the newest stash entry, or $null.
function Get-NewestStashCommit {
	param([string]$RepoPath)
	(Invoke-StashGit $RepoPath @('rev-parse', '-q', '--verify', 'refs/stash')).Lines | Select-Object -First 1
}

# The stash entry of a stash commit, such as stash@{0}, or $null.
function Get-StashCommitEntry {
	param([string]$RepoPath, [string]$Commit)
	foreach ($line in (Invoke-StashGit $RepoPath @('stash', 'list', '--format=%gd%x09%H')).Lines) {
		$fields = $line.Split("`t")
		if ($fields.Count -eq 2 -and $fields[1] -eq $Commit) { return $fields[0] }
	}
	$null
}

# The unmerged files of a checkout.
function Get-UnmergedPaths {
	param([string]$RepoPath)
	$files = Invoke-StashGit $RepoPath @('-c', 'core.quotePath=false', 'diff', '--name-only', '--diff-filter=U')
	, @($files.Lines | Where-Object { $_ } | Sort-Object -Unique)
}

# Applies a stash commit with its staged state, or without it when git cannot apply the staged state, and drops its
# entry. Returns Applied, Conflict (the conflicts are in the checkout, and the entry stays), or the message of git.
function Restore-StashCommit {
	param([string]$RepoPath, [string]$Commit)
	$apply = Invoke-StashGit $RepoPath @('stash', 'apply', '--quiet', '--index', $Commit)
	if ($apply.Code -and -not (Get-UnmergedPaths $RepoPath).Count) {
		# git stops before a change when the staged state does not apply ("Try without --index").
		$clean = Invoke-StashGit $RepoPath @('diff', '--quiet', 'HEAD')
		if ($clean.Code -eq 0) { $apply = Invoke-StashGit $RepoPath @('stash', 'apply', '--quiet', $Commit) }
	}
	if ($apply.Code) {
		if ((Get-UnmergedPaths $RepoPath).Count) { return 'Conflict' }
		return $apply.Message
	}
	$entry = Get-StashCommitEntry $RepoPath $Commit
	if ($entry) { $null = Invoke-StashGit $RepoPath @('stash', 'drop', '--quiet', $entry) }
	'Applied'
}
