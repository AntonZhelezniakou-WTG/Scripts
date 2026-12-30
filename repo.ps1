param(
	[string]$Param1,
	[string]$Param2
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Common\common.ps1")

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
$terminal = Get-TerminalProgram

# ---------------------------------------------------------
# Aliases: name -> path
# ---------------------------------------------------------
$aliases = [ordered]@{
	"cw"             = $CargoWise
	"dev"            = $CargoWise
	"customs"        = "$GITHUB_WTG_BASE\CargoWise.Customs"
	"refdata"        = "$GIT_BASE\wtg\RefDataRepo\RefDataRepo"
	"shared"         = "$GITHUB_WTG_BASE\CargoWise.Shared"
	"devtools"       = "$GITHUB_WTG_BASE\DevTools"
	"db"             = "$GITHUB_WTG_BASE\CargoWise.Database"
	"scripts"        = "$GITHUB_PERSONAL\Scripts"
	"shared.old"     = "$GIT_BASE\wtg\CargoWise\Shared"
	"shared.refdata" = "$GIT_BASE\wtg\RefDataRepo\Shared"
	"review"         = "$GITHUB_BASE\Review\CargoWise"
}

# ---------------------------------------------------------
# Helpers
# ---------------------------------------------------------
function Set-LocationSafe([string]$Path) {
	if (Test-Path $Path) {
		Set-Location $Path
		return $true
	}
	Write-Host "Path not found: $Path" -ForegroundColor Red
	return $false
}

function Show-ActiveBranch {
	$b = git symbolic-ref --short HEAD 2>$null
	if ($b) {
		Write-Host "Active branch: " -ForegroundColor DarkGray -NoNewline
		Write-Host $b -ForegroundColor Cyan
	}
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
$recentConfigPath = Join-Path $PSScriptRoot "Configuration\RecentRepos.json"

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

	$configDir = Join-Path $PSScriptRoot "Configuration"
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
		$escaped = '^' + [regex]::Escape($alias.localPath.TrimEnd('\')) + '(\\|$)'
		if ($cwd -imatch $escaped) {
			$contextKey = ($alias.githubOwner -replace '[^a-zA-Z0-9]', '-').ToLower()
			$folder     = $alias.localPath.TrimEnd('\')
			return @{
				Context    = $contextKey
				RepoBase   = $alias.localPath
				GitHubOrg  = $alias.githubOwner
				GitHubOrgs = @($sorted | Where-Object { $_.localPath.TrimEnd('\') -eq $folder } | ForEach-Object { $_.githubOwner })
			}
		}
	}

	# Check standard paths: {githubBase}\{Owner}. worktreeBase can be in githubBase too, but it is not an owner.
	$inWorktrees = $config.worktreeBase -and (Test-PathUnder $cwd $config.worktreeBase)
	$escaped     = '^' + [regex]::Escape($config.githubBase.TrimEnd('\')) + '\\([^\\]+)(\\|$)'
	if (-not $inWorktrees -and $cwd -imatch $escaped) { return Get-OwnerContext $Matches[1] }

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
	$githubBase = $config.githubBase.TrimEnd('\')

	$matchingAliases = @($config.ownerAliases) | Where-Object {
		$_.PSObject.Properties['alias'] -and $_.alias -ieq $AliasName
	}
	if ($matchingAliases.Count -eq 0) { return $null }

	$entries = [System.Collections.Generic.List[hashtable]]::new()
	# Two owners can have the same folder: list its repositories only once
	$folderPaths = @($matchingAliases | ForEach-Object { $_.localPath.TrimEnd('\') } | Sort-Object -Unique)
	foreach ($folderPath in $folderPaths) {
		if (-not (Test-Path $folderPath)) { continue }
		Get-ChildItem -Path $folderPath -Directory |
			Where-Object { $_.Name -notmatch '^\.' } |
			Where-Object { Test-GitRepo $_.FullName } |
			ForEach-Object {
				$relPath = $_.FullName.Substring($githubBase.Length + 1)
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
		if ($terminal) {
			Open-TerminalTab -Terminal $terminal -Title $entry.RepoName -Directory $entry.FullPath -Command 'pwsh', '-NoLogo'
		}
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
	$defaultPrefix = "$($default.GitHubOrg)\"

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
				& $cloneScript -Repo "https://github.com/$githubOrg/$repoName.git" -Directory $targetDir
				if ($LASTEXITCODE -eq 0) {
					Save-RecentRepo $context $repoName
					if ($terminal) {
						Open-TerminalTab -Terminal $terminal -Title $repoName -Directory $targetDir -Command 'pwsh', '-NoLogo'
					}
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
		if ($terminal) {
			Open-TerminalTab -Terminal $terminal -Title $selected -Directory $targetPath -Command 'pwsh', '-NoLogo'
		}
		exit 0
	}
}

# ---------------------------------------------------------
# 1) Try param1 as alias
# ---------------------------------------------------------
$aliasFolder = $null
$branch      = $null

if ($aliases.Contains($Param1)) {
	$aliasFolder = $aliases[$Param1]
	if (-not (Test-Path $aliasFolder)) {
		Write-Host "Path not found: $aliasFolder" -ForegroundColor Red
		exit 1
	}

	if ($Param2) {
		if (-not (Set-LocationSafe $aliasFolder)) { exit 1 }
		Write-Host "Switching to repo: $aliasFolder"
		$branch = $Param2
	} else {
		if ($terminal) {
			Write-Host "Opening repo: $aliasFolder"
			Open-TerminalTab -Terminal $terminal -Title $Param1 -Directory $aliasFolder -Command 'pwsh', '-NoLogo', '-NoExit', '-Command', 'git symbolic-ref --short HEAD'
		} else {
			if (-not (Set-LocationSafe $aliasFolder)) { exit 1 }
			Write-Host "Switching to repo: $aliasFolder"
			Show-ActiveBranch
		}
		exit 0
	}
}

# ---------------------------------------------------------
# 2) Try param1 as absolute path, repo name, or branch
# ---------------------------------------------------------
if (-not $aliasFolder) {
	if ([System.IO.Path]::IsPathRooted($Param1) -and (Test-Path $Param1)) {
		# Absolute path
		if ($Param2) {
			if (-not (Set-LocationSafe $Param1)) { exit 1 }
			Write-Host "Switching to: $Param1"
			$branch = $Param2
		} else {
			$folderTitle = Split-Path $Param1 -Leaf
			if ($terminal) {
				Write-Host "Opening: $Param1"
				Open-TerminalTab -Terminal $terminal -Title $folderTitle -Directory $Param1 -Command 'pwsh', '-NoLogo', '-NoExit', '-Command', 'git symbolic-ref --short HEAD'
			} else {
				if (-not (Set-LocationSafe $Param1)) { exit 1 }
				Write-Host "Switching to: $Param1"
				Show-ActiveBranch
			}
			exit 0
		}
	} else {
		# Try as repo name in context-appropriate base directory
		$ctx = Get-RepoContext
		$candidatePath = Join-Path $ctx.RepoBase $Param1
		# Try with CargoWise. prefix for WiseTechGlobal repos
		$cwCandidatePath = Join-Path $ctx.RepoBase "CargoWise.$Param1"
		$resolvedName = $null

		if ((Test-Path $candidatePath) -and (Test-GitRepo $candidatePath)) {
			$resolvedName = (Get-Item $candidatePath).Name
		} elseif ($ctx.Context -eq "wtg" -and (Test-Path $cwCandidatePath) -and (Test-GitRepo $cwCandidatePath)) {
			$candidatePath = $cwCandidatePath
			$resolvedName = (Get-Item $cwCandidatePath).Name
		}

		if ($resolvedName) {
			$aliasFolder = $candidatePath
			Save-RecentRepo $ctx.Context $resolvedName

			if ($Param2) {
				if (-not (Set-LocationSafe $aliasFolder)) { exit 1 }
				Write-Host "Switching to repo: $aliasFolder"
				$branch = $Param2
			} else {
				$tabTitle = $resolvedName
				if ($terminal) {
					Write-Host "Opening repo: $aliasFolder"
					Open-TerminalTab -Terminal $terminal -Title $tabTitle -Directory $aliasFolder -Command 'pwsh', '-NoLogo', '-NoExit', '-Command', 'git symbolic-ref --short HEAD'
				} else {
					if (-not (Set-LocationSafe $aliasFolder)) { exit 1 }
					Write-Host "Switching to repo: $aliasFolder"
					Show-ActiveBranch
				}
				exit 0
			}
		} else {
			# Try to find on GitHub and offer to clone
			$ghCmd = Get-Command gh -ErrorAction SilentlyContinue
			$foundRemote = $false
			$remoteRepoName = $null
			$remoteOwner = $ctx.GitHubOrg
			if ($ghCmd) {
				# Try exact name first, for each owner of the folder
				$ErrorActionPreference = "Continue"
				foreach ($org in $ctx.GitHubOrgs) {
					$realName = gh repo view "$org/$Param1" --json name -q ".name" 2>$null
					if ($LASTEXITCODE -eq 0 -and $realName) {
						$foundRemote = $true
						$remoteRepoName = $realName.Trim()
						$remoteOwner = $org
						break
					}
				}
				if (-not $foundRemote -and $ctx.Context -eq "wtg") {
					# Try with CargoWise. prefix
					$realName = gh repo view "$($ctx.GitHubOrg)/CargoWise.$Param1" --json name -q ".name" 2>$null
					if ($LASTEXITCODE -eq 0 -and $realName) {
						$foundRemote = $true
						$remoteRepoName = $realName.Trim()
					}
				}
				$ErrorActionPreference = "Stop"
			}

			if ($foundRemote) {
				$repoUrl = "https://github.com/$remoteOwner/$remoteRepoName.git"
				$targetDir = Join-Path $ctx.RepoBase $remoteRepoName
				if (Confirm-Action "Repository '$remoteRepoName' not found locally. Clone from ${remoteOwner}?") {
					$cloneScript = Join-Path $PSScriptRoot "clone.ps1"
					& $cloneScript -Repo $repoUrl -Directory $targetDir
					if ($LASTEXITCODE -ne 0) {
						Write-Host "Clone failed." -ForegroundColor Red
						Wait-AnyKey
						exit 1
					}
					Save-RecentRepo $ctx.Context $remoteRepoName
					$aliasFolder = $targetDir
					if ($Param2) {
						Set-Location $targetDir
						$branch = $Param2
					} else {
						if ($terminal) {
							Open-TerminalTab -Terminal $terminal -Title $remoteRepoName -Directory $targetDir -Command 'pwsh', '-NoLogo'
						} else {
							Set-Location $targetDir
						}
						exit 0
					}
				} else {
					exit 0
				}
			} else {
				# Treat as branch name
				$branch = $Param1
			}
		}
	}
}

# ---------------------------------------------------------
# 3) Branch switch
# ---------------------------------------------------------
if (-not $branch) {
	Write-Host "You must specify a valid branch name." -ForegroundColor Red
	Wait-AnyKey
	exit 1
}

# Discard uncommitted changes if any
if (Has-UncommittedChanges) {
	Write-Host "Local changes detected:" -ForegroundColor Yellow
	git status --short
	Write-Host ""
	if (-not (Confirm-Action "Discard all uncommitted changes?")) {
		Write-Host "Operation aborted." -ForegroundColor Yellow
		exit 1
	}
	Write-Host "Discarding all uncommitted changes..." -ForegroundColor Cyan
	git reset --hard
	git clean -df
}

# ---------------------------------------------------------
# 4) Switch to branch
# ---------------------------------------------------------
$null = git rev-parse --verify $branch 2>$null
if ($LASTEXITCODE -ne 0) {
	Write-Host "Branch '$branch' does not exist locally. Attempting to check out from remote..." -ForegroundColor Cyan
	$ErrorActionPreference = "Continue"
	git checkout -b $branch origin/$branch
	$checkoutExit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"
	if ($checkoutExit -ne 0) {
		Write-Host "Error while checking out branch '$branch' from remote." -ForegroundColor Red
		Wait-AnyKey
		exit 1
	}
	Write-Host "Successfully checked out branch '$branch' from remote." -ForegroundColor Green
} else {
	$ErrorActionPreference = "Continue"
	git switch $branch --quiet
	if ($LASTEXITCODE -ne 0) {
		git checkout $branch
		if ($LASTEXITCODE -ne 0) {
			Write-Host "Error while switching to branch '$branch'." -ForegroundColor Red
			$ErrorActionPreference = "Stop"
			Wait-AnyKey
			exit 1
		}
	}
	$ErrorActionPreference = "Stop"
	Write-Host "Switched to branch '$branch'." -ForegroundColor Green
}

# ---------------------------------------------------------
# 5) Pull current branch (skip for master)
# ---------------------------------------------------------
if ($branch -ne "master" -and $branch -ne "main") {
	$pullScript = Join-Path $PSScriptRoot "pull.ps1"
	$ErrorActionPreference = "Continue"
	& $pullScript -WorkDir (Get-Location).Path
	$ErrorActionPreference = "Stop"
}

# ---------------------------------------------------------
# 6) Merge master into current branch (skip for master)
# ---------------------------------------------------------
if ($branch -ne "master" -and $branch -ne "main") {
	$mmScript = Join-Path $PSScriptRoot "pump.ps1"
	& $mmScript -WorkDir (Get-Location).Path
}

# ---------------------------------------------------------
# 7) Done — open new tab only
# ---------------------------------------------------------
$targetDir = if ($aliasFolder) { $aliasFolder } else { (Get-Location).Path }
$tabTitle  = if ($aliasFolder) { $Param1 } else { Split-Path $targetDir -Leaf }

Write-Host ""
Write-Host "Switched to branch '$branch'." -ForegroundColor Green
if ($aliasFolder) {
	Write-Host "Working directory: $aliasFolder"
}

if ($terminal) {
	Open-TerminalTab -Terminal $terminal -Title $tabTitle -Directory $targetDir -Command 'pwsh', '-NoLogo'
}
exit 0