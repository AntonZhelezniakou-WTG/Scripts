param(
	[string]$WorkDir,
	[string]$Target,
	[switch]$InNewTab,  # internal: set when relaunched in a separate terminal tab
	[switch]$Yes,       # no final question and no question about the switch to master/main (DeleteMerged asked); the
	                    # questions about uncommitted changes and unpushed commits stay
	[switch]$NonInteractive  # no tab and no question: deletes, but keeps a branch with uncommitted changes or unpushed
	                         # commits (exit code 2), and does not end the processes that hold the worktree folder
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Common\common.ps1")

# Confirm-Action gives the answers of -Unattended, and Wait-AnyKey does not wait.
if ($NonInteractive) { $UnattendedRun = $true }
# A question about a loss that a non-interactive run cannot answer: the branch stays.
$keptCode = if ($NonInteractive) { 2 } else { 0 }

# Switch the repo (or worktree) to master/main before deleting current branch.
function Switch-ToDefault {
	$default = Get-BaseBranch

	if (-not $default) {
		Write-Host "ERROR: Cannot find master or main branch to switch to." -ForegroundColor Red
		return $false
	}

	Write-Host "== Switching to '$default' before deletion =="
	$ErrorActionPreference = "Continue"
	git checkout $default
	$ErrorActionPreference = "Stop"
	return $true
}

$WorkDir, $Target = Resolve-WorkDirArg $WorkDir $Target
if ($WorkDir) { Set-Location $WorkDir }

# Validate git repository
git rev-parse --is-inside-work-tree 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) {
	Write-Host "Error: not a git repository." -ForegroundColor Red
	Wait-AnyKey
	exit 1
}

if (-not $Target) {
	Write-Host "Usage: delete <branch> | <worktree-name> | <worktree-path>" -ForegroundColor Yellow
	exit 1
}

# Resolve target: could be a branch name, worktree folder name, or full worktree path.
$allWorktrees = git worktree list --porcelain 2>$null
$worktreeInfo = @()
$current = @{}
foreach ($line in $allWorktrees) {
	if ($line -match "^worktree (.+)$")   { $current.Path   = ConvertTo-WtBasePath $Matches[1].Trim() }
	if ($line -match "^branch (.+)$")     { $current.Branch = ($Matches[1].Trim() -replace "^refs/heads/", "") }
	if ($line -match "^HEAD (.+)$")       { $current.Head   = $Matches[1].Trim() }
	if ($line -eq "") {
		if ($current.Count -gt 0) { $worktreeInfo += [PSCustomObject]$current }
		$current = @{}
	}
}
if ($current.Count -gt 0) { $worktreeInfo += [PSCustomObject]$current }

# The first entry is the main copy: it is never a worktree to delete. A branch checked out there is only switched to
# master/main and deleted below. The exact branch name goes first: a path that ends with the name can be the worktree of
# another branch.
$linkedWorktrees = @($worktreeInfo | Select-Object -Skip 1)
$matchedWorktree = $linkedWorktrees | Where-Object { $_.Branch -eq $Target } | Select-Object -First 1
if (-not $matchedWorktree) {
	$matchedWorktree = $linkedWorktrees | Where-Object { $_.Path -eq $Target -or $_.Path -like "*$Target" } | Select-Object -First 1
}

$branchName   = $null
$worktreePath = $null
$isWorktree   = $false

if ($matchedWorktree) {
	$branchName   = $matchedWorktree.Branch
	$worktreePath = $matchedWorktree.Path
	$isWorktree   = $true
} else {
	$exists = git branch --list $Target | Where-Object { $_ -ne "" }
	if (-not $exists) {
		Write-Host "Error: '$Target' is not a known branch or worktree." -ForegroundColor Red
		exit 1
	}
	$branchName = $Target

	# A folder at the path the branch would get can be someone else's checkout: short folder names
	# collide, and another clone of the same name shares the worktree folder. Only a folder without
	# .git is this branch's leftover: the branch has no worktree in this repository (matched
	# above), so a checkout there, even of a branch of this name, belongs to something else.
	$wt = Get-WtPath $branchName
	if (Test-Path -LiteralPath (Join-Path $wt.WtPath ".git")) {
		$ErrorActionPreference = "Continue"
		$holder = "$(git -C $wt.WtPath symbolic-ref -q --short HEAD 2>$null)".Trim()
		$ErrorActionPreference = "Stop"
		if (-not $holder) { $holder = "a detached HEAD" }
		Write-Host "'$($wt.WtPath)' is a checkout of '$holder' that this repository does not list for '$branchName': it stays." -ForegroundColor DarkGray
	} elseif (Test-Path -LiteralPath $wt.WtPath) {
		$worktreePath = $wt.WtPath
		$isWorktree   = $true
	}
}

if ($branchName -eq "master" -or $branchName -eq "main") {
	Write-Host "ERROR: Cannot delete protected branch: $branchName" -ForegroundColor Red
	exit 1
}

# Worktree deletion is slow — do it in a separate terminal tab so the
# current one isn't blocked. Plain branches delete instantly, don't relaunch.
$terminal = if ($isWorktree -and -not $InNewTab -and -not $NonInteractive) { Get-TerminalProgram }
if ($terminal) {
	$mainRoot = Get-MainWorktreePath (Get-RepoRoot)
	if (-not $mainRoot) { $mainRoot = (Get-Location).Path }

	Open-TerminalTab -Terminal $terminal -Title "delete: $branchName" -Directory $mainRoot -Command (@(
		'pwsh', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath,
		'-WorkDir', $mainRoot, '-Target', $branchName, '-InNewTab') + @(if ($Yes) { '-Yes' }))
	if ($LASTEXITCODE) {
		Write-Host "ERROR: The terminal could not open the tab that deletes the worktree: $branchName" -ForegroundColor Red
		exit 1
	}
	Write-Host "Opened tab to delete worktree: $branchName" -ForegroundColor Cyan
	exit 0
}

Write-Host ""
Write-Host "Target branch : $branchName" -ForegroundColor Cyan
if ($isWorktree) {
	Write-Host "Worktree path : $worktreePath" -ForegroundColor Cyan
}
Write-Host ""

$currentBranchHere = git symbolic-ref --short HEAD 2>$null
$repoRoot          = Get-RepoRoot
$currentBranchMain = git -C $repoRoot symbolic-ref --short HEAD 2>$null
$isCurrentBranch   = ($currentBranchHere -eq $branchName) -or ($currentBranchMain -eq $branchName)

$currentDir       = (Get-Location).Path
$isInsideWorktree = $isWorktree -and $currentDir.StartsWith($worktreePath, [System.StringComparison]::OrdinalIgnoreCase)

if ($isInsideWorktree) {
	Write-Host "You are currently inside the worktree being deleted." -ForegroundColor Yellow
	Write-Host "Will switch to main repo root after deletion." -ForegroundColor Yellow
	Write-Host ""
}

if ($isCurrentBranch) {
	Write-Host "WARNING: '$branchName' is the currently active branch." -ForegroundColor Yellow
	if (-not $Yes -and -not (Confirm-Action "Switch to master/main and then delete '$branchName'?" -Color Yellow -Unattended Yes)) {
		Write-Host "Aborted." -ForegroundColor DarkGray
		exit 0
	}
	if (-not (Switch-ToDefault)) { exit 1 }
}

# Check for uncommitted changes in the worktree
if ($isWorktree -and (Test-Path $worktreePath)) {
	$dirty = git -C $worktreePath status --porcelain --ignored=no 2>$null
	if ($dirty) {
		$preview = $dirty | Select-Object -First 20
		Write-Host ""
		Write-Host "WARNING: WORKTREE HAS UNCOMMITTED CHANGES:" -ForegroundColor Red
		$preview | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
		if ($dirty.Count -gt 20) {
			Write-Host "  ... and $($dirty.Count - 20) more." -ForegroundColor Red
		}
		Write-Host ""
		if (-not (Confirm-Action "ARE YOU SURE YOU WANT TO DELETE WITH UNCOMMITTED CHANGES? (first confirmation)" -Color Red -Unattended No)) {
			Write-Host "Aborted." -ForegroundColor DarkGray
			exit $keptCode
		}
		Write-Host ""
		if (-not (Confirm-Action "CONFIRM AGAIN - ALL UNCOMMITTED CHANGES WILL BE LOST PERMANENTLY." -Color Red -Unattended No)) {
			Write-Host "Aborted." -ForegroundColor DarkGray
			exit $keptCode
		}
	}
}

# Check for commits not pushed to origin/<branch>
$hasOriginRef = git rev-parse --verify "refs/remotes/origin/$branchName" 2>$null
$unpushed = if ($hasOriginRef) {
	git log "refs/remotes/origin/${branchName}..${branchName}" --oneline 2>$null
} else {
	$null
}
if ($unpushed) {
	$baseLabel = "origin/$branchName"
	Write-Host ""
	Write-Host "WARNING: BRANCH HAS $($unpushed.Count) COMMIT(S) NOT IN ${baseLabel}:" -ForegroundColor Red
	$unpushed | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
	Write-Host ""
	if (-not (Confirm-Action "ARE YOU SURE YOU WANT TO DELETE WITH COMMITS NOT IN ${baseLabel}? (first confirmation)" -Color Red -Unattended No)) {
		Write-Host "Aborted." -ForegroundColor DarkGray
		exit $keptCode
	}
	Write-Host ""
	if (-not (Confirm-Action "CONFIRM AGAIN - ALL COMMITS NOT IN ${baseLabel} WILL BE LOST PERMANENTLY." -Color Red -Unattended No)) {
		Write-Host "Aborted." -ForegroundColor DarkGray
		exit $keptCode
	}
}

# Final confirmation
if (-not $Yes -and -not (Confirm-Action "Delete branch '$branchName'$(if ($isWorktree) { " and its worktree" })?" -Color Yellow -Unattended Yes)) {
	Write-Host "Aborted." -ForegroundColor DarkGray
	exit 0
}

Write-Host ""

# Step 1: Remove worktree
if ($isWorktree) {
	if (Test-Path $worktreePath) {
		Write-Host "== Removing worktree at '$worktreePath' =="

		# Delete the folder directly — avoids git worktree remove hanging on locked paths.
		# Git registration is cleaned up via 'git worktree prune' after the folder is gone.
		$folderRemoved = $false
		try {
			$ProgressPreference = 'SilentlyContinue'
			Remove-Item -LiteralPath $worktreePath -Recurse -Force -ErrorAction Stop
			$ProgressPreference = 'Continue'
			$folderRemoved = $true
		} catch {
			# A run without a person ends no process: the branch stays, and delete can run again.
			if ($NonInteractive) {
				Write-Host "ERROR: a process holds a file of '$worktreePath': $($_.Exception.Message)" -ForegroundColor Red
				Write-Host "Some files of the worktree can be gone. The branch stays: run delete again when the folder is free." -ForegroundColor Yellow
				exit 1
			}
			# Folder locked — show interactive process-kill menu
			$folderRemoved = Invoke-BlockingProcessMenu -FolderPath $worktreePath
			if (-not $folderRemoved) {
				Write-Host "Aborted: worktree folder was not removed." -ForegroundColor Yellow
				Write-Host "Branch deletion cancelled." -ForegroundColor Yellow
				exit 0
			}
		}
		Write-Host "Worktree folder removed." -ForegroundColor Green
	} else {
		Write-Host "== Pruning stale worktree registration for '$worktreePath' =="
	}
}

# The tabs of DeleteMerged delete the worktrees of one repository at the same time. git refuses to change the config or
# packed-refs while another git holds its lock file, so the steps that change them run one at a time.
$ErrorActionPreference = "Continue"
$commonDir = "$(git rev-parse --path-format=absolute --git-common-dir 2>$null)".Trim()
$ErrorActionPreference = "Stop"
$lockKey = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($commonDir.Replace('/', '\').ToLowerInvariant()))).Substring(0, 16)
$gitLock = [System.Threading.Mutex]::new($false, (Get-SharedLockName "Scripts.Delete.$lockKey"))
$branchDeleted = $false
try {
	# After 2 minutes, the steps run anyway: git then tells which lock file stopped it.
	try { $null = $gitLock.WaitOne([TimeSpan]::FromMinutes(2)) } catch [System.Threading.AbandonedMutexException] { }

	if ($isWorktree) {
		$ErrorActionPreference = "Continue"
		git worktree prune
		$ErrorActionPreference = "Stop"
		Write-Host "Worktree registration pruned." -ForegroundColor Green
	}

	# Step 2: Remove local branch
	Write-Host "== Deleting local branch '$branchName' =="
	$ErrorActionPreference = "Continue"
	git branch -D $branchName
	$branchDeleted = $LASTEXITCODE -eq 0
	$ErrorActionPreference = "Stop"

	# Step 3: Clean up git config
	if ($branchDeleted) {
		Write-Host "Branch deleted." -ForegroundColor Green
		Remove-GitBranchConfig -BranchName $branchName
	}
} finally {
	try { $gitLock.ReleaseMutex() } catch { }
	$gitLock.Dispose()
}

Write-Host ""
if ($branchDeleted) {
	Write-Host "Done: '$branchName' deleted." -ForegroundColor Green
} else {
	Write-Host "ERROR: git did not delete the branch '$branchName'." -ForegroundColor Red
}

# Step 4: If we were inside the deleted worktree, show main repo path
if ($isInsideWorktree) {
	if ($repoRoot) {
		Write-Host ""
		Write-Host "  Left worktree. Main repo: $repoRoot" -ForegroundColor Cyan
		Write-Host "  Run: cd `"$repoRoot`"" -ForegroundColor Cyan
	}
}

# If we were relaunched in a separate terminal tab, wait for keypress then close
if ($InNewTab) {
	Wait-AnyKey
}
# An explicit code: the last git command, such as the removal of a missing config section, would give its own.
if (-not $branchDeleted) { exit 1 }
exit 0