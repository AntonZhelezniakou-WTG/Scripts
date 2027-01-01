param(
	[string]$Param1,
	[string]$Param2,
	[string]$CdFile,
	[switch]$Here,
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = "Stop"
if ($Help) {
	@'
repo [alias|name|folder] [branch] [-Here]
Choose a repository with fzf or use cw, customs, shared, db, devtools, scripts or Personal.
-Here selects the current shell even in Windows Terminal and Rex. A branch argument switches and updates the branch.
'@
	exit 0
}
. (Join-Path $PSScriptRoot "Common\common.ps1")
$UnattendedRun = [Console]::IsInputRedirected

# ---------------------------------------------------------
# Paths (derived from Paths.json config)
# ---------------------------------------------------------
$_pathsCfg           = Get-PathsConfig
$GITHUB_BASE         = $_pathsCfg.githubBase
$GIT_BASE            = Split-Path $GITHUB_BASE -Parent
$GITHUB_WTG_BASE     = Join-Path $GITHUB_BASE "WiseTechGlobal"
$GITHUB_PERSONAL     = Join-Path $GITHUB_BASE "Personal"
$CargoWise           = Join-Path $GITHUB_WTG_BASE "CargoWise"

# The program that opens repositories in new tabs, or $null outside a terminal that can open them
$terminal = if (-not $Here -and -not $UnattendedRun) { Get-TerminalProgram }

# ---------------------------------------------------------
# Aliases: name -> path
# ---------------------------------------------------------
$aliases = [ordered]@{
	"cw"             = $CargoWise
	"dev"            = $CargoWise
	"customs"        = (Join-Path $GITHUB_WTG_BASE 'CargoWise.Customs')
	"refdata"        = (Join-Path $GIT_BASE 'wtg/RefDataRepo/RefDataRepo')
	"shared"         = (Join-Path $GITHUB_WTG_BASE 'CargoWise.Shared')
	"devtools"       = (Join-Path $GITHUB_WTG_BASE 'DevTools')
	"db"             = (Join-Path $GITHUB_WTG_BASE 'CargoWise.Database')
	"scripts"        = (Join-Path $GITHUB_PERSONAL 'Scripts')
	"shared.old"     = (Join-Path $GIT_BASE 'wtg/CargoWise/Shared')
	"shared.refdata" = (Join-Path $GIT_BASE 'wtg/RefDataRepo/Shared')
	"review"         = (Join-Path $GITHUB_BASE 'Review/CargoWise')
}

# ---------------------------------------------------------
# Helpers
# ---------------------------------------------------------
function Set-LocationSafe([string]$Path) {
	if (Test-Path -LiteralPath $Path -PathType Container) {
		Set-Location -LiteralPath $Path
		return $true
	}
	Write-Host "Path not found: $Path" -ForegroundColor Red
	return $false
}

function Open-RepoLocation {
	param([string]$Path, [string]$Title)
	$fullPath = (Resolve-Path -LiteralPath $Path).ProviderPath
	if ($terminal) {
		Open-TerminalTab -Terminal $terminal -Title $Title -Directory $fullPath -Command 'pwsh', '-NoLogo', '-NoExit', '-Command', 'git symbolic-ref --short HEAD'
		if ($LASTEXITCODE) { throw 'The terminal could not open the repository.' }
		return
	}
	Set-Location -LiteralPath $fullPath
	if ($CdFile) { [IO.File]::WriteAllText($CdFile, $fullPath) }
	Write-Output $fullPath
}

function Has-UncommittedChanges {
	$status = git status --porcelain 2>$null
	return ($null -ne $status -and $status.Trim() -ne "")
}

function Test-GitRepo([string]$Path) {
	$gitPath = Join-Path $Path ".git"
	return ([System.IO.File]::Exists($gitPath) -or [System.IO.Directory]::Exists($gitPath))
}

# ---------------------------------------------------------
# Recent repos config
# ---------------------------------------------------------
$recentConfigPath = Get-RepoDataPath 'RecentRepos.json'

function Get-RecentRepos([string]$Context) {
	if (-not (Test-Path $recentConfigPath)) { return @() }
	$map = Get-Content $recentConfigPath -Raw | ConvertFrom-Json -AsHashtable
	if ($map.ContainsKey($Context)) { return @($map[$Context]) }
	return @()
}

function Save-RecentRepo([string]$Context, [string]$RepoName) {
	$map = @{}
	if (Test-Path $recentConfigPath) {
		$map = Get-Content $recentConfigPath -Raw | ConvertFrom-Json -AsHashtable
	}
	$list = @($RepoName)
	if ($map.ContainsKey($Context)) {
		$list += @($map[$Context]) | Where-Object { $_ -ne $RepoName }
	}
	if ($list.Count -gt 10) { $list = $list[0..9] }
	$map[$Context] = $list

	$configDir = Split-Path -Parent $recentConfigPath
	if (-not (Test-Path $configDir)) { New-Item -ItemType Directory -Path $configDir -Force | Out-Null }
	$map | ConvertTo-Json -Depth 3 | Set-Content $recentConfigPath -Encoding UTF8
}

# ---------------------------------------------------------
# Context detection
# ---------------------------------------------------------
# The context of an owner whose folder is {githubBase}\{Owner}. Without an owner, the context of the default owner.
function Get-OwnerContext([string]$Owner) {
	$config = Get-PathsConfig
	if (-not $Owner) { $Owner = if ($config.defaultOwner) { $config.defaultOwner } else { "WiseTechGlobal" } }
	return @{
		Context    = $Owner.ToLower()
		RepoBase   = Join-Path $config.githubBase $Owner
		GitHubOrg  = $Owner
		GitHubOrgs = @($Owner)
	}
}

# GitHubOrgs holds all GitHub owners of the folder: more than one item of ownerAliases can have the same localPath.
# The first of them is GitHubOrg, and gives the key of the recent repositories.
function Get-RepoContext {
	$config = Get-PathsConfig
	$cwd    = (Get-Location).Path

	# Check owner aliases first, longest path wins (most specific)
	$sorted = @($config.ownerAliases) | Sort-Object { $_.localPath.Length } -Descending -Stable
	foreach ($alias in $sorted) {
		if (Test-PathUnder $cwd $alias.localPath) {
			$contextKey = ($alias.githubOwner -replace '[^a-zA-Z0-9]', '-').ToLower()
			$folder     = $alias.localPath.TrimEnd('\', '/')
			return @{
				Context    = $contextKey
				RepoBase   = $alias.localPath
				GitHubOrg  = $alias.githubOwner
				GitHubOrgs = @($sorted | Where-Object { $_.localPath.TrimEnd('\', '/') -eq $folder } | ForEach-Object { $_.githubOwner })
			}
		}
	}

	# Check standard paths: {githubBase}\{Owner}. worktreeBase can be in githubBase too, but it is not an owner.
	$inWorktrees = $config.worktreeBase -and (Test-PathUnder $cwd $config.worktreeBase)
	if (-not $inWorktrees -and (Test-PathUnder $cwd $config.githubBase)) {
		$owner = [IO.Path]::GetRelativePath($config.githubBase, $cwd).Split([IO.Path]::DirectorySeparatorChar)[0]
		if ($owner -notin '.', 'tmp') { return Get-OwnerContext $owner }
	}

	# Default
	return Get-OwnerContext
}

# ---------------------------------------------------------
# Scan local repos
# ---------------------------------------------------------
function Get-LocalRepos([string]$RepoBase) {
	if (-not (Test-Path $RepoBase)) { return @() }
	Get-ChildItem -Path $RepoBase -Directory |
		Where-Object { $_.Name -notmatch '^\.' -and $_.Name -ne 'Personal' } |
		Where-Object { Test-GitRepo $_.FullName } |
		ForEach-Object { $_.Name } |
		Sort-Object
}

# ---------------------------------------------------------
# Folder-alias repo scan
# ---------------------------------------------------------
function Get-FolderAliasRepos([string]$AliasName) {
	$config     = Get-PathsConfig
	$githubBase = $config.githubBase.TrimEnd('\', '/')

	$matchingAliases = @($config.ownerAliases) | Where-Object {
		$_.PSObject.Properties['alias'] -and $_.alias -ieq $AliasName
	}
	if ($matchingAliases.Count -eq 0) { return $null }

	$entries = [System.Collections.Generic.List[hashtable]]::new()
	# Two owners can have the same folder: list its repositories only once
	$folderPaths = @($matchingAliases | ForEach-Object { $_.localPath.TrimEnd('\', '/') } | Sort-Object -Unique)
	foreach ($folderPath in $folderPaths) {
		if (-not (Test-Path $folderPath)) { continue }
		Get-ChildItem -Path $folderPath -Directory |
			Where-Object { $_.Name -notmatch '^\.' } |
			Where-Object { Test-GitRepo $_.FullName } |
			ForEach-Object {
				$relPath = [IO.Path]::GetRelativePath($githubBase, $_.FullName)
				$entries.Add(@{
					RepoName    = $_.Name
					FullPath    = $_.FullName
					DisplayName = $relPath
				})
			}
	}

	return $entries
}

# ---------------------------------------------------------
# No-param mode or folder-alias mode: interactive repo selector
# ---------------------------------------------------------
$_folderAliasName = $null
$_faRepos         = $null
if ($Param1) {
	$_faRepos = Get-FolderAliasRepos $Param1
	if ($null -ne $_faRepos) { $_folderAliasName = $Param1 }
}

if (-not $Param1 -or $_folderAliasName) {
	if (-not (Ensure-Fzf)) { exit 1 }
	$separator = [string][char]0x2500 * 30
	[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

	if ($_folderAliasName) {
		# Folder-alias mode: show all repos from matching paths with relative paths as display names
		$aliasContext    = "alias:$($_folderAliasName.ToLower())"
		$allEntries      = @($_faRepos | Sort-Object { $_.DisplayName })
		$allDisplayNames = @($allEntries | ForEach-Object { $_.DisplayName })
		$recent          = @(Get-RecentRepos $aliasContext | Where-Object { $allDisplayNames -contains $_ })
		$nonRecent       = @($allDisplayNames | Where-Object { $recent -notcontains $_ })

		$fzfInput = @()
		if ($recent.Count -gt 0) {
			$fzfInput += $recent
			$fzfInput += $separator
		}
		$fzfInput += $nonRecent

		$selected = $fzfInput | fzf `
			--style=minimal --height=50% --no-info --layout=reverse `
			--pointer=">" --gutter=" " `
			--color="pointer:green,fg+:green:bold,bg+:-1" `
			"--header=Select repository [$_folderAliasName]:" `
			--header-first

		if (-not $selected -or $selected -match "^$([char]0x2500)+$") { exit 0 }

		$entry = $allEntries | Where-Object { $_.DisplayName -eq $selected } | Select-Object -First 1
		if (-not $entry) { exit 0 }

		Save-RecentRepo $aliasContext $selected
		Open-RepoLocation $entry.FullPath $entry.RepoName
		exit 0
	}

	$ctx        = Get-RepoContext
	$context    = $ctx.Context
	$repoBase   = $ctx.RepoBase
	$githubOrgs = $ctx.GitHubOrgs
	$ghPrefix   = "[↓] "
	# In the folder of another owner, the list also gives the local repositories of the default owner, such as
	# WiseTechGlobal\CargoWise
	$default       = Get-OwnerContext
	$defaultPrefix = $default.GitHubOrg + [IO.Path]::DirectorySeparatorChar

	while ($true) {
		$allRepos    = Get-LocalRepos $repoBase
		# With more than one owner, the line also gives the owner: two owners can have a repository of the same name
		$remoteOnly  = @(foreach ($org in $githubOrgs) {
			foreach ($remoteRepo in @(Get-CachedRemoteRepos -Owner $org)) {
				if ($allRepos -contains $remoteRepo) { continue }
				$label = if ($githubOrgs.Count -gt 1) { "$org/$remoteRepo" } else { $remoteRepo }
				[pscustomobject]@{ Owner = $org; Name = $remoteRepo; Line = "$ghPrefix$label" }
			}
		})
		$recent      = @(Get-RecentRepos $context | Where-Object { $allRepos -contains $_ })
		$nonRecent   = $allRepos | Where-Object { $recent -notcontains $_ }

		$fzfInput = @()
		if ($recent.Count -gt 0) {
			$fzfInput += $recent
			$fzfInput += $separator
		}
		$fzfInput += $nonRecent
		$defaultLines = @(if ($default.RepoBase -ne $repoBase) {
			$defaultRepos  = @(Get-LocalRepos $default.RepoBase)
			$defaultRecent = @(Get-RecentRepos $default.Context | Where-Object { $defaultRepos -contains $_ })
			$defaultRecent + @($defaultRepos | Where-Object { $defaultRecent -notcontains $_ }) | ForEach-Object { "$defaultPrefix$_" }
		})
		if ($defaultLines.Count -gt 0) {
			$fzfInput += $separator
			$fzfInput += $defaultLines
		}
		if ($remoteOnly.Count -gt 0) {
			$fzfInput += $separator
			$fzfInput += $remoteOnly.Line
		}

		$output = $fzfInput | fzf `
			--style=minimal --height=50% --no-info --layout=reverse `
			--pointer=">" --gutter=" " `
			--color="pointer:green,fg+:green:bold,bg+:-1" `
			--header="Select repository (Ctrl+R: refresh):" `
			--header-first `
			--expect="ctrl-r"

		$lines    = @($output -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" })
		$key      = if ($lines.Count -ge 2) { $lines[0] } else { "" }
		$selected = if ($lines.Count -ge 2) { $lines[1] } elseif ($lines.Count -eq 1 -and $key -ne "ctrl-r") { $lines[0] } else { "" }

		# Ctrl+R: refresh remote cache and redraw
		if ($key -eq "ctrl-r") {
			Write-Host "Refreshing repository list for $($githubOrgs -join ', ')..." -ForegroundColor Cyan
			foreach ($org in $githubOrgs) { Get-CachedRemoteRepos -Owner $org -ForceRefresh | Out-Null }
			continue
		}

		# Ignore separator or empty
		if (-not $selected -or $selected -match "^$([char]0x2500)+$") {
			exit 0
		}

		# Remote-only repo selected: offer to clone
		if ($selected.StartsWith($ghPrefix)) {
			$remote    = $remoteOnly | Where-Object { $_.Line -eq $selected } | Select-Object -First 1
			$repoName  = $remote.Name
			$githubOrg = $remote.Owner
			$targetDir = Join-Path $repoBase $repoName
			if (Confirm-Action "Clone '$repoName' from ${githubOrg}?") {
				$cloneScript = Join-Path $PSScriptRoot "clone.ps1"
				& $cloneScript -Repo "https://github.com/$githubOrg/$repoName.git" -Directory $targetDir -KeepTabName:([bool]$terminal)
				if ($LASTEXITCODE) { exit $LASTEXITCODE }
				if (Test-GitRepo $targetDir) {
					Save-RecentRepo $context $repoName
					Open-RepoLocation $targetDir $repoName
				}
			}
			exit 0
		}

		# Local repo selected
		if ($defaultLines -contains $selected) {
			$context  = $default.Context
			$repoBase = $default.RepoBase
			$selected = $selected.Substring($defaultPrefix.Length)
		}
		$targetPath = Join-Path $repoBase $selected
		if (-not (Test-Path $targetPath)) {
			Write-Host "Path not found: $targetPath" -ForegroundColor Red
			exit 1
		}

		Save-RecentRepo $context $selected
		Open-RepoLocation $targetPath $selected
		exit 0
	}
}

# ---------------------------------------------------------
# Resolve a name before treating it as a branch of the current repository.
# ---------------------------------------------------------
$aliasFolder = $null
$branch = $Param2
if ($aliases.Contains($Param1)) {
	$aliasFolder = $aliases[$Param1]
} elseif ([IO.Path]::IsPathRooted($Param1) -or $Param1 -match '^\.\.?([\\/]|$)') {
	$aliasFolder = (Resolve-Path -LiteralPath $Param1).ProviderPath
} else {
	$ctx = Get-RepoContext
	$names = @($Param1)
	if ($ctx.GitHubOrg -eq 'WiseTechGlobal') { $names += "CargoWise.$Param1" }
	$local = @(Get-LocalRepos $ctx.RepoBase)
	foreach ($name in $names) {
		$found = @($local | Where-Object { $_ -ieq $name })
		if (-not $found.Count) { continue }
		$resolved = if ($name -cin $found) { $name } elseif ($found.Count -eq 1) { $found[0] } else { throw 'Give the exact letter case of the repository.' }
		$aliasFolder = Join-Path $ctx.RepoBase $resolved
		Save-RecentRepo $ctx.Context $resolved
		break
	}

	if (-not $aliasFolder -and $Param1 -match '^[\w.-]+$' -and -not $UnattendedRun -and (Get-Command gh -ErrorAction SilentlyContinue)) {
		:lookup foreach ($name in $names) {
			foreach ($org in $ctx.GitHubOrgs) {
				$ErrorActionPreference = 'Continue'
				$remoteName = gh repo view "$org/$name" --json name -q ".name" 2>$null
				$found = $LASTEXITCODE -eq 0 -and $remoteName
				$ErrorActionPreference = 'Stop'
				if (-not $found) { continue }
				if (-not (Confirm-Action "Clone '$remoteName' from $org?")) { exit 0 }
				$aliasFolder = Join-Path $ctx.RepoBase $remoteName
				& (Join-Path $PSScriptRoot 'clone.ps1') -Repo "https://github.com/$org/$remoteName.git" -Directory $aliasFolder -KeepTabName:([bool]$terminal)
				if ($LASTEXITCODE) { exit $LASTEXITCODE }
				if (-not (Test-GitRepo $aliasFolder)) { exit 0 }
				Save-RecentRepo $ctx.Context $remoteName
				break lookup
			}
		}
	}
}

if ($aliasFolder) {
	if (-not (Set-LocationSafe $aliasFolder)) { exit 1 }
	if (-not $branch) {
		Open-RepoLocation $aliasFolder (Split-Path $aliasFolder -Leaf)
		exit 0
	}
} elseif ($Param2) {
	throw "Repository not found: $Param1"
} else {
	$branch = $Param1
}

# ---------------------------------------------------------
# 3) Branch switch
# ---------------------------------------------------------
if (-not (Get-RepoRoot)) { throw "Repository not found: $Param1" }
git check-ref-format --branch $branch > $null
if ($LASTEXITCODE) { throw 'Invalid branch name.' }
$ErrorActionPreference = 'Continue'
git show-ref --verify --quiet "refs/heads/$branch"
$localBranch = $LASTEXITCODE -eq 0
$ErrorActionPreference = 'Stop'
if (-not $localBranch) {
	Fetch-Branch $branch
	if ($LASTEXITCODE) { throw "Cannot fetch origin/$branch." }
	Ensure-FetchRefspec $branch
}

# Discard uncommitted changes if any
if (Has-UncommittedChanges) {
	Write-Host "Local changes detected:" -ForegroundColor Yellow
	git status --short
	Write-Host ""
	if (-not (Confirm-Action "Discard all uncommitted changes?" -Unattended No)) {
		Write-Host "Operation aborted." -ForegroundColor Yellow
		exit 1
	}
	Write-Host "Discarding all uncommitted changes..." -ForegroundColor Cyan
	git reset --hard
	if ($LASTEXITCODE) { throw 'Cannot reset this checkout.' }
	git clean -df
	if ($LASTEXITCODE) { throw 'Cannot clean this checkout.' }
}

# ---------------------------------------------------------
# 4) Switch to branch
# ---------------------------------------------------------
if ($localBranch) { git switch --quiet -- $branch }
else { git switch --track -c $branch "origin/$branch" }
if ($LASTEXITCODE) { throw "Cannot switch to $branch." }

# ---------------------------------------------------------
# 5) Pull current branch (skip for master)
# ---------------------------------------------------------
if ($branch -ne "master" -and $branch -ne "main") {
	$pullScript = Join-Path $PSScriptRoot "pull.ps1"
	$ErrorActionPreference = "Continue"
	& $pullScript -WorkDir (Get-Location).Path
	if ($LASTEXITCODE) { exit $LASTEXITCODE }
	$ErrorActionPreference = "Stop"
}

# ---------------------------------------------------------
# 6) Merge master into current branch (skip for master)
# ---------------------------------------------------------
if ($branch -ne "master" -and $branch -ne "main") {
	$mmScript = Join-Path $PSScriptRoot "pump.ps1"
	& $mmScript -WorkDir (Get-Location).Path
	if ($LASTEXITCODE) { exit $LASTEXITCODE }
}

# ---------------------------------------------------------
# Open the checkout in a tab or return it to the caller.
$targetDir = (Get-Location).Path
Open-RepoLocation $targetDir (Split-Path $targetDir -Leaf)
exit 0
