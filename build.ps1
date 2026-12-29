<#
.SYNOPSIS
Builds Build.xml targets with qgl, or solutions and projects with MSBuild.

.DESCRIPTION
Without path arguments, a menu lists the last 7 runs started from the current folder, then the
Build.xml targets under it. Space checks items. Ctrl+Enter builds the checked items, or the
item under the cursor when none is checked. A single run from the list repeats with its mode.
Other picks build all their targets in one run, and a menu selects the qgl build mode. Each
folder of each worktree keeps its own history. Build.xml paths skip the target menu, and -Mode
skips the mode menu. .sln, .slnx and .csproj paths build with MSBuild. -Also adds the Build.xml
targets of other folders, such as another repository, to the menu.

The targets of one run must come from one checkout per repository: qgl resolves each repository
in the first checkout it meets, so two worktrees of one repository would mix their builds. A run
with such targets stops before any prompt, and before it changes the run history, obj folders or
the records of DAT dependencies. qgl takes a dependency from a local
target of another repository only when the two checkouts have the same base branch: the trunk
or release branch that is checked out, or else the branch that the checked-out one was created
from, or else master. Otherwise it builds that target but takes the dependency from DAT.

The checks of DAT dependencies and stale obj folders (-Intermediates, -StaleObj) cover only the
targets of the current repository: they do not see dependencies between repositories. When a
dependency of this repository switches from DAT to a local build of another repository, delete
the obj folders of the projects that use it, or set Clean in ~\.qgl\userSettings.json for one
run: a FullBuild does not clean obj. With CacheType ArtifactRepository in those settings, qgl
uses that cache when it can reach it, and then adds neither submodules nor the dependencies that
lead to targets of the run.

A non-interactive run never waits for input. Use -NonInteractive to start one. A run is also
non-interactive when its input is redirected, for example in an agent or a script. Such a run
has no menus, so give Build.xml paths and -Mode. Each prompt then takes its preset from
-Intermediates or -StaleObj, or else its default answer, yes. A failed MSBuild build stops the run.

After a failed qgl build, qgl lists the failed steps. Enter on a step shows its output, and Esc
closes that output, of which the console shows only the end when it is long. Continue builds the
steps that are left, Restart repeats the run, and Exit ends it. A non-interactive run, or a run
whose output goes to a file, has no such list: qgl then writes the output of all steps. At the
end, build names all steps that did not build, also those that qgl skipped because they depend
on a failed step.

The exit code is the qgl or MSBuild exit code, or 1 for an error before the build. A negative
exit code of qgl becomes 1: "if errorlevel 1" of cmd takes a negative code as a success.

.PARAMETER Files
Build.xml paths to build with qgl, or .sln, .slnx and .csproj paths to build with MSBuild.
Relative paths start from the working folder. A wildcard pattern, such as
Services\*\Build.xml, selects all its matches. If the first path is in a different
repository, the run moves to the folder of that path.

.PARAMETER WorkDir
The working folder: relative paths start from it. The default is the current folder. The
calling session keeps its own folder.

.PARAMETER Also
More folders whose Build.xml targets the menu lists after those of the current folder, each in
its own block. Separate the values with commas: a comma always separates values, so a path with
a comma in it cannot be a value. A value is:
- A path: absolute, starting with ".", or with "\" or two or more "/" in it. It names a folder,
  or a Build.xml file for its folder, in a git repository.
- A repository: Owner/Name, a short name of the repo command (cw, shared, db, devtools, ...) or
  a repository name. It is looked up in the short names, Configuration\Repositories.json,
  the ownerAliases and githubBase of Configuration\Paths.json, and the owner folder of the
  current repository. The current repository gives its current checkout. Another repository
  gives its worktree on the current branch, if it has one that is not detached, or else its
  main worktree.
A value with at most one "/" is tried both ways, and one that names both a folder and a
repository stops the run: start a folder with ".\". The folder that each value gives is shown.
A target of another repository shows in the menu as "<name>: <folder>": the name is the end of
the repository's Build.json key, or the folder name of its main worktree. Two -Also
repositories with one name show their full keys.
A source in another checkout of the current repository, or two sources in two checkouts of one
repository, stop the run. Without a menu, in a non-interactive run or with path arguments,
-Also stops the run too: pass the Build.xml paths instead.

.PARAMETER NoCache
Scan for Build.xml files again instead of using the cached list. "--no-cache" also works.

.PARAMETER NonInteractive
Do not show menus or prompts, and do not wait for a key.

.PARAMETER Mode
The qgl build mode. FullBuild cleans the output and builds all steps. Build builds the steps
for changed files and missing outputs, and the steps that depend on them. QuickBuild builds
only the steps for changed files and missing outputs. qgl uses FullBuild when a selected
Build.xml uses BuildDefinitions.

.PARAMETER Intermediates
What to do with each unselected dependency that DAT built against a target of this run: Ask
(the default), Add (build it locally too), or Keep (take it from DAT). Ask remembers the
dependencies that you keep from DAT.

.PARAMETER StaleObj
What to do with the obj folders of a target when its dependencies change between DAT and
local builds: Ask (the default), Clean (delete them), or Keep.

.EXAMPLE
build -NonInteractive -Mode Build Database\Build.xml Main\Build.xml

.EXAMPLE
pwsh -NoProfile -File build.ps1 -NonInteractive -Mode FullBuild -StaleObj Keep D:\Repo\Main\Build.xml

.EXAMPLE
build -Also shared
#>
param(
	[string]$WorkDir,
	# -n stays a short form of -NoCache next to -NonInteractive
	[Alias('n', 'no')]
	[switch]$NoCache,
	[switch]$NonInteractive,
	[ValidateSet('FullBuild', 'Build', 'QuickBuild')]
	[string]$Mode,
	[string[]]$Also,
	[ValidateSet('Ask', 'Add', 'Keep')]
	[string]$Intermediates = 'Ask',
	[ValidateSet('Ask', 'Clean', 'Keep')]
	[string]$StaleObj = 'Ask',
	# Position 0: run by bare name from PowerShell, build.ps1 shadows build.cmd, so
	# `build X.sln` must bind here rather than to $WorkDir.
	[Parameter(Position = 0, ValueFromRemainingArguments)]
	[string[]]$Files
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Common\common.ps1")

# MSBuild tool paths
$msbuildPath = "C:\Program Files\Microsoft Visual Studio\18\Professional\MSBuild\Current\Bin\amd64\MSBuild.exe"
$devenvPath  = "C:\Program Files\Microsoft Visual Studio\18\Professional\Common7\IDE\devenv.exe"

# Allow --no-cache passed as a plain string argument (e.g. from cmd wrappers)
if ($Files -contains '--no-cache') {
	$NoCache = $true
	$Files   = @($Files | Where-Object { $_ -ne '--no-cache' })
}

# Strip empty/whitespace strings cmd may inject when %* is empty
$Files = @($Files | Where-Object { $_ -and $_.Trim() -ne '' })

# ValidateSet takes any case, but qgl reads the mode case-sensitively
if ($Mode) { $Mode = @('FullBuild', 'Build', 'QuickBuild') | Where-Object { $_ -eq $Mode } }

# An agent or a script runs the build: nothing may wait for input
$unattended = $NonInteractive -or [Console]::IsInputRedirected

# Report an error and exit. A person gets a pause first, as the window may close.
function Exit-WithError([string]$Message, [string]$Hint) {
	Write-Host "Error: $Message" -ForegroundColor Red
	if ($Hint) { Write-Host $Hint -ForegroundColor Yellow }
	if (-not $unattended) { Wait-AnyKey }
	exit 1
}

# Absolute paths for path arguments: relative ones start from the working folder. A wildcard
# pattern that names no file literally expands to all its matches.
function Resolve-PathArgs([string[]]$Paths) {
	foreach ($path in $Paths) {
		$items = @(Resolve-Path -LiteralPath $path -ErrorAction SilentlyContinue)
		if ($items.Count -eq 0 -and [WildcardPattern]::ContainsWildcardCharacters($path)) {
			$items = @(Resolve-Path -Path $path -ErrorAction SilentlyContinue)
		}
		if ($items.Count -eq 0) { Exit-WithError "path not found: $path" }
		$items.ProviderPath
	}
}

# Whether a path is the folder itself or lies inside it. A bare prefix check would put
# CargoWise.Customs inside CargoWise.
function Test-PathUnder([string]$Path, [string]$Dir) {
	$Dir = $Dir.TrimEnd('\')
	return $Path.Equals($Dir, [System.StringComparison]::OrdinalIgnoreCase) -or
		$Path.StartsWith("$Dir\", [System.StringComparison]::OrdinalIgnoreCase)
}

# Dispatch based on file extensions passed as arguments. A file such as TestBuild.xml is no
# target: qgl would walk up to the nearest folder with a Build.xml.
$solutionFiles = @($Files | Where-Object { $_ -match '\.(sln|slnx|csproj)$' })
$xmlFiles      = @($Files | Where-Object { $_ -match '(?i)(^|[\\/])Build\.xml$' })
$unknownFiles  = @($Files | Where-Object { $_ -notmatch '\.(sln|slnx|csproj)$' -and $_ -notmatch '(?i)(^|[\\/])Build\.xml$' })

if ($unknownFiles.Count -gt 0) {
	Exit-WithError "unrecognized file type(s): $($unknownFiles -join ', ')" "Pass .sln / .slnx / .csproj for MSBuild, or Build.xml for qgl build."
}
# MSBuild would build the solutions and silently skip the Build.xml targets
if ($solutionFiles.Count -gt 0 -and $xmlFiles.Count -gt 0) {
	Exit-WithError "Build.xml paths and .sln / .slnx / .csproj paths cannot be mixed." "Run build once for each kind."
}

# A pwsh session that runs build by name shares its folder with the script: restore it
$startLocation = Get-Location
try {
	if ($WorkDir) { Set-Location -LiteralPath $WorkDir }
	$solutionFiles = @(Resolve-PathArgs $solutionFiles)
	$xmlFiles      = @(Resolve-PathArgs $xmlFiles)

	# The first path picks the repository. A path outside the working folder's repository, e.g.
	# an absolute one from an agent that works elsewhere, moves the run to the path's folder.
	$firstPath = @($solutionFiles) + @($xmlFiles) | Select-Object -First 1
	if ($firstPath) {
		$firstDir = Split-Path $firstPath -Parent
		$ErrorActionPreference = "Continue"
		$hereRoot = git rev-parse --show-toplevel 2>$null
		$pathRoot = git -C $firstDir rev-parse --show-toplevel 2>$null
		$ErrorActionPreference = "Stop"
		if ($pathRoot -and $pathRoot -ne $hereRoot) { Set-Location -LiteralPath $firstDir }
	}

	$ErrorActionPreference = "Continue"
	$null = git rev-parse --is-inside-work-tree 2>$null
	$ErrorActionPreference = "Stop"
	if ($LASTEXITCODE -ne 0) { Exit-WithError "not a git repository." }

	# Through the .cmd shim a comma list arrives as one string
	$alsoValues = @($Also | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
	if ($alsoValues.Count -gt 0 -and ($unattended -or $xmlFiles.Count -gt 0 -or $solutionFiles.Count -gt 0)) {
		Exit-WithError "-Also adds folders to the target menu, and this run has no menu." "Pass the Build.xml paths of the other folders as arguments."
	}

	# Without a console there are no menus: the targets and the mode come from arguments
	if ($unattended -and $solutionFiles.Count -eq 0) {
		$usage = "Pass Build.xml paths and -Mode. Get-Help $PSCommandPath -Detailed shows all options."
		if ($xmlFiles.Count -eq 0) { Exit-WithError "a non-interactive run has no target menu." $usage }
		if (-not $Mode)            { Exit-WithError "a non-interactive run has no mode menu." $usage }
	}

	# =============================================================================
	# MSBuild logic — triggered by .sln / .slnx / .csproj arguments
	# =============================================================================
	if ($solutionFiles.Count -gt 0) {
		if (-not (Test-Path $msbuildPath)) { Exit-WithError "MSBuild not found at: $msbuildPath" }

		Write-Host ""
		Write-Host "Starting build of $($solutionFiles.Count) solution(s)..." -ForegroundColor Cyan

		foreach ($sln in $solutionFiles) {
			$name  = Split-Path $sln -Leaf
			$built = $false

			while (-not $built) {
				Write-Host ""
				Write-Host "Building: $name" -ForegroundColor Cyan
				Write-Host "Path    : $sln"  -ForegroundColor DarkGray

				$ErrorActionPreference = "Continue"
				& $msbuildPath $sln /restore /p:RestorePackagesConfig=true /p:Configuration=Debug
				$rc = $LASTEXITCODE
				$ErrorActionPreference = "Stop"

				if ($rc -eq 0) {
					Write-Host "Built successfully: $name" -ForegroundColor Green
					$built = $true
				} else {
					Write-Host "Build failed: $name (exit $rc)" -ForegroundColor Red
					# Nobody can open Visual Studio or ask for a retry
					if ($unattended) { exit $rc }

					if ((Test-Path $devenvPath) -and (Confirm-Action "Open '$name' in Visual Studio?")) {
						Start-Process $devenvPath $sln
					}

					if (-not (Confirm-Action "Retry build?")) {
						exit $rc
					}
				}
			}
		}

		Write-Host ""
		Write-Host "All solutions built successfully." -ForegroundColor Green
		exit 0
	}

	# =============================================================================
	# qgl build logic — triggered by Build.xml argument or no arguments
	# =============================================================================
	$repoRoot   = Get-RepoRoot
	$mainRoot   = Get-MainWorktreePath -RepoRoot $repoRoot
	if (-not $mainRoot) { $mainRoot = $repoRoot }
	$currentDir = (Get-Location).Path
	$configDir  = Join-Path $PSScriptRoot "Configuration"
	$configFile = Join-Path $configDir "Build.json"
	$MAX_RUNS   = 7

	# The Build.json key of the repository whose main worktree is $Main
	function Get-RepoKey([string]$Main = $mainRoot) {
		# pwsh, not Windows PowerShell: common.ps1 uses PowerShell 7 syntax
		$key = & pwsh -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "get.ps1") `
			-WorkDir $Main -Command repository -AsKey 2>$null
		# get.ps1 reports errors with Write-Host, which would read as a key
		if ($LASTEXITCODE -ne 0) { return $null }
		$last = $key | Select-Object -Last 1
		if ($last) { return $last.Trim() }
		return $null
	}

	# Build.json keeps per repository the cached Build.xml list, the last runs per launch folder,
	# the dependencies kept from DAT and, per worktree root, the dependencies each target last took
	# from local builds: { "<repo>": { "files": [...], "history": { "<folder>": [{ "files": [...], "mode": "..." }] },
	# "keepFromDat": [...], "localDeps": { "<worktree>": { "<Build.xml>": [...] } } }.
	# Paths are repo-relative, so one entry serves every worktree. The history holds absolute paths,
	# so each folder of each worktree has its own; localDeps is per worktree, as obj is. build2 keeps
	# its own keys in the same entry.
	$HISTORY_KEY = "history"

	# The Build.json entry of a repository: the current one unless a key is given
	function Read-BuildConfig([string]$Key = $repoKey) {
		if (-not $Key -or -not (Test-Path $configFile)) { return $null }
		$entry = (Get-Content $configFile -Raw | ConvertFrom-Json -AsHashtable)[$Key]
		if ($entry -is [System.Collections.IDictionary]) { return $entry }
		return $null
	}

	function Write-BuildConfig([System.Collections.IDictionary]$Entry, [string]$Key = $repoKey) {
		if (-not $Key) { return }
		$config = if (Test-Path $configFile) { Get-Content $configFile -Raw | ConvertFrom-Json -AsHashtable } else { [ordered]@{} }
		# Drop the former histories, which all worktrees of the repository shared
		foreach ($obsolete in 'recent', 'recentMulti', 'runs') { $Entry.Remove($obsolete) }
		$config[$Key] = $Entry
		if (-not (Test-Path $configDir)) { New-Item -ItemType Directory -Path $configDir | Out-Null }
		$config | ConvertTo-Json -Depth 10 | Set-Content $configFile -Encoding UTF8
	}

	# Build output folders hold copies of Build.xml files, such as CargoWise's bin\Build.xml
	$SKIP_DIRS       = @('bin', 'obj', 'node_modules')
	$skipDirsPattern = '(^|\\)(' + ($SKIP_DIRS -join '|') + ')\\'

	function Find-BuildFiles([string]$Dir) {
		foreach ($item in Get-ChildItem -LiteralPath $Dir -Force) {
			if ($item.PSIsContainer) {
				if ($item.Name -notmatch '^\.' -and $item.Name -notin $SKIP_DIRS) { Find-BuildFiles $item.FullName }
			} elseif ($item.Name -eq "Build.xml") {
				$item.FullName
			}
		}
	}

	# Convert an absolute Build.xml path to a display label (directory relative to repo root)
	function ConvertTo-RelEntry([string]$FilePath) {
		$dir = Split-Path $FilePath -Parent
		if (Test-PathUnder $dir $repoRoot) {
			$rel = $dir.Substring($repoRoot.Length).TrimStart('\')
			return ($rel -eq "") ? "." : $rel
		}
		return $dir
	}

	# Convert an absolute path to a repo-relative path for storage in the cache: relative to the
	# checkout of the repository context, or else to its main worktree, so that the same relative
	# path works in any worktree. Without a context, the current repository.
	function ConvertTo-CacheRelPath([string]$AbsPath, $Ctx) {
		$root = if ($Ctx) { $Ctx.Root } else { $repoRoot }
		$main = if ($Ctx) { $Ctx.MainRoot } else { $mainRoot }
		if (Test-PathUnder $AbsPath $root) {
			return $AbsPath.Substring($root.TrimEnd('\').Length).TrimStart('\')
		}
		if (Test-PathUnder $AbsPath $main) {
			return $AbsPath.Substring($main.TrimEnd('\').Length).TrimStart('\')
		}
		return $AbsPath
	}

	# The root folder of the git repository that holds a folder: the nearest folder with a .git entry
	function Find-GitRoot([string]$Dir) {
		for ($current = $Dir; $current; $current = Split-Path $current -Parent) {
			if (Test-Path -LiteralPath (Join-Path $current '.git')) { return $current }
		}
		return $null
	}

	$repositoryInfos = @{}   # repository root -> Get-RepositoryInfo result

	# The repository as qgl sees it (GitRepositoryInfo.GetRepositoryUrlAndPath): the URL of its first
	# remote by name, which GitHub URLs turn into https://github.com/<owner>/<name>. A copy of the
	# function in build2.ps1: keep the two in step.
	function Get-RepositoryInfo([string]$Root) {
		if (-not $repositoryInfos.ContainsKey($Root)) {
			$ErrorActionPreference = "Continue"
			[string[]]$names = @(git -C $Root remote 2>$null)
			# libgit2 lists the remotes in ordinal order
			[Array]::Sort($names, [System.StringComparer]::Ordinal)
			$url = if ($names.Count -gt 0) { "$(git -C $Root remote get-url $names[0] 2>$null)" }
			$ErrorActionPreference = "Stop"
			$info = $null
			if ($url) {
				$prefix = @('https://github.com/', 'git@github.com:', 'ssh://git@github.com/') |
					Where-Object { $url.StartsWith($_, [System.StringComparison]::Ordinal) } | Select-Object -First 1
				if ($prefix) {
					$body = $url.Substring($prefix.Length)
					if ($body.EndsWith('.git', [System.StringComparison]::Ordinal)) { $body = $body.Substring(0, $body.Length - 4) }
					$info = [pscustomobject]@{ Url = "https://github.com/$body"; LeadingSlash = $false }
				} else {
					$info = [pscustomobject]@{ Url = $url; LeadingSlash = $true }
				}
			}
			$repositoryInfos[$Root] = $info
		}
		return $repositoryInfos[$Root]
	}

	# --- Repository contexts: the current checkout and those of the -Also sources ---

	$contexts = @{}   # checkout root -> context

	# The checkout that holds a folder, as a context: Root, the checkout with its symlinks kept;
	# MainRoot, its main worktree; Files, its cached Build.xml list once read; FullScanned, whether
	# this run scanned the whole repository. Get-RepoRoot and Get-MainWorktreePath work on the
	# current location. Null outside a git repository.
	function Get-CheckoutContext([string]$Dir) {
		Push-Location -LiteralPath $Dir
		try {
			$root = Get-RepoRoot
			if (-not $root) { return $null }
			if ($contexts.ContainsKey($root)) { return $contexts[$root] }
			Set-Location -LiteralPath $root
			$main = Get-MainWorktreePath -RepoRoot $root
		} finally {
			Pop-Location
		}
		if (-not $main) { $main = $root }
		$ctx = [pscustomobject]@{
			Root = $root; MainRoot = $main; Key = $null; KeyLoaded = $false; Label = $null
			Files = $null; FullScanned = $false
		}
		$contexts[$root] = $ctx
		return $ctx
	}

	# The Build.json key of a context's repository, from get.ps1 once per repository
	function Get-ContextKey($Ctx) {
		if (-not $Ctx.KeyLoaded) {
			$Ctx.Key       = Get-RepoKey $Ctx.MainRoot
			$Ctx.KeyLoaded = $true
		}
		return $Ctx.Key
	}

	# The short name of a context's repository in labels: the end of its key, or the folder name of
	# its main worktree
	function Get-ContextLabel($Ctx) {
		if (-not $Ctx.Label) {
			$key = Get-ContextKey $Ctx
			$Ctx.Label = if ($key) { ($key -split '/')[-1] } else { Split-Path $Ctx.MainRoot -Leaf }
		}
		return $Ctx.Label
	}

	# A target's label in menus and messages: its folder relative to its checkout, after the short
	# name of its repository outside the current one. The context comes from the known checkouts,
	# which avoids a git call per target.
	function Get-TargetLabel([string]$File) {
		$dir = Split-Path $File -Parent
		$ctx = $contexts.Values | Where-Object { Test-PathUnder $dir $_.Root } |
			Sort-Object { $_.Root.Length } -Descending | Select-Object -First 1
		if (-not $ctx) {
			$root = Find-GitRoot $dir
			$ctx  = if ($root) { Get-CheckoutContext $root }
		}
		if (-not $ctx) { return $dir }
		$rel = $dir.Substring($ctx.Root.TrimEnd('\').Length).TrimStart('\')
		if (-not $rel) { $rel = "." }
		if ($ctx -eq $currentCtx) { return $rel }
		return "$(Get-ContextLabel $ctx): $rel"
	}

	# A repository context's cached Build.xml list, relative to its root, or $null without a cache.
	# A saved empty list is a cache; the old format with absolute paths is not.
	function Get-CachedFiles($Ctx) {
		$entry = Read-BuildConfig (Get-ContextKey $Ctx)
		if (-not $entry -or -not $entry.Contains('files')) { return $null }
		$relFiles = @($entry['files'] | Where-Object { $_ })
		if ($relFiles.Count -gt 0 -and [System.IO.Path]::IsPathRooted($relFiles[0])) { return $null }
		return ,$relFiles
	}

	function Save-RepositoryFiles($Ctx, [string[]]$RelFiles) {
		$Ctx.Files = @($RelFiles)
		$key = Get-ContextKey $Ctx
		if (-not $key) { return }
		# Read again: another run may have saved Build.json during the scan
		$entry = Read-BuildConfig $key
		if (-not $entry) { $entry = [ordered]@{} }
		$entry['files'] = @($RelFiles)
		Write-BuildConfig $entry $key
	}

	# Load a repository's Build.xml list, relative to its root, into $Ctx.Files: from the cache, or
	# scanned and cached. A full scan walks the main worktree, as one list serves every worktree,
	# and the menu folders of the repository that this walk does not reach: those in other
	# worktrees, whose branches can hold Build.xml files that the main one lacks, and those below a
	# skipped folder. Replacing the list with the main worktree's files alone would drop them.
	function Initialize-RepositoryFiles($Ctx, [switch]$Rescan) {
		if (-not $Rescan) {
			if ($null -ne $Ctx.Files) { return }
			$cached = Get-CachedFiles $Ctx
			if ($null -ne $cached) {
				$Ctx.Files = @($cached)
				return
			}
		}
		Write-Host "Scanning for Build.xml files..." -ForegroundColor DarkGray
		$Ctx.FullScanned = $true
		$dirs  = @($Ctx.MainRoot) + @($sections | Where-Object { $_.Context -eq $Ctx -and -not (Test-ReachedByScan $_.Dir $Ctx.MainRoot) } |
			ForEach-Object { $_.Dir })
		$found = [System.Collections.Generic.List[string]]::new()
		foreach ($dir in $dirs) {
			foreach ($file in Find-BuildFiles $dir) {
				$rel = ConvertTo-CacheRelPath $file $Ctx
				if (-not ($found -contains $rel)) { $found.Add($rel) }
			}
		}
		Save-RepositoryFiles $Ctx @($found)
	}

	# Whether a scan of $Root walks $Dir: Find-BuildFiles skips dot folders and $SKIP_DIRS, and a
	# folder outside $Root, such as one in another worktree, is not walked at all
	function Test-ReachedByScan([string]$Dir, [string]$Root) {
		if (-not (Test-PathUnder $Dir $Root)) { return $false }
		$rel = $Dir.Substring($Root.TrimEnd('\').Length).TrimStart('\')
		foreach ($segment in $rel -split '\\') {
			if ($segment -and ($segment -match '^\.' -or $segment -in $SKIP_DIRS)) { return $false }
		}
		return $true
	}

	# Scan only a menu section's folder, which costs far less than the whole repository, and add
	# the Build.xml files it finds to the repository's list
	function Invoke-SectionScan($Section) {
		Write-Host "Scanning $($Section.Dir) for Build.xml files..." -ForegroundColor DarkGray
		$ctx   = $Section.Context
		Initialize-RepositoryFiles $ctx
		$list  = [System.Collections.Generic.List[string]]::new([string[]]@($ctx.Files))
		$added = $false
		foreach ($file in Find-BuildFiles $Section.Dir) {
			$rel = ConvertTo-CacheRelPath $file $ctx
			if (-not ($list -contains $rel)) { $list.Add($rel); $added = $true }
		}
		if ($added) { Save-RepositoryFiles $ctx @($list) }
	}

	# A menu section's Build.xml files: those of its repository's list that exist in its checkout
	# below its folder. Skips the output folder copies that an earlier scan listed.
	function Get-SectionFiles($Section) {
		$ctx = $Section.Context
		Initialize-RepositoryFiles $ctx
		return @($ctx.Files | Where-Object { $_ -notmatch $skipDirsPattern } |
			ForEach-Object { Join-Path $ctx.Root $_ } |
			Where-Object { (Test-PathUnder $_ $Section.Dir) -and (Test-Path -LiteralPath $_) })
	}

	# The current folder's runs in a history: Build.json keys are case-sensitive, and a folder can
	# be entered in another case
	function Get-FolderRuns($History) {
		if ($History -isnot [System.Collections.IDictionary]) { return @() }
		foreach ($folder in $History.Keys) {
			if ($folder -eq $currentDir) { return @($History[$folder] | Where-Object { $_ -is [System.Collections.IDictionary] }) }
		}
		return @()
	}

	# Last runs started from the current folder whose Build.xml files all still exist
	function Get-Runs {
		$entry = Read-BuildConfig
		$runs  = @(if ($entry) { Get-FolderRuns $entry[$HISTORY_KEY] })
		return @($runs | Where-Object { @($_['files']).Count -gt 0 } | Where-Object {
			-not ($_['files'] | Where-Object { -not (Test-Path -LiteralPath $_) })
		})
	}

	# A run's identity: its mode and its set of Build.xml files. qgl works out the build order, so
	# the order of the files does not matter.
	function Get-RunKey([string]$Mode, $Files) {
		return "$Mode|$((@($Files) | Sort-Object) -join '|')"
	}

	# Put the run first in the current folder's history, dropping its older duplicate and the
	# history of folders that no longer exist, such as removed worktrees
	function Save-Run([string[]]$Files, [string]$Mode) {
		if (-not $repoKey) { return }
		$runKey  = Get-RunKey $Mode $Files
		$entry   = Read-BuildConfig
		if (-not $entry) { $entry = [ordered]@{} }
		$saved   = $entry[$HISTORY_KEY]
		$older   = @(Get-FolderRuns $saved | Where-Object { (Get-RunKey $_['mode'] $_['files']) -ne $runKey })
		$history = [ordered]@{}
		$history[$currentDir] = @(@([ordered]@{ files = @($Files); mode = $Mode }) + $older | Select-Object -First $MAX_RUNS)
		if ($saved -is [System.Collections.IDictionary]) {
			foreach ($folder in $saved.Keys) {
				if ($folder -ne $currentDir -and (Test-Path -LiteralPath $folder)) { $history[$folder] = $saved[$folder] }
			}
		}
		$entry[$HISTORY_KEY] = $history
		Write-BuildConfig $entry
	}

	function Format-Run($Run) {
		$entries = @($Run['files'] | ForEach-Object { Get-TargetLabel $_ })
		return "{0,-10}  {1}" -f $Run['mode'], ($entries -join ", ")
	}

	# Build.xml names a dependency's repository by URL, compared by owner/name; none means this one
	function Test-SameRepository([string]$Url) {
		if (-not $Url) { return $true }
		$id = (($Url.Trim().TrimEnd('/') -replace '\.git$', '') -split '[/:]' | Select-Object -Last 2) -join '/'
		return [bool]$repoKey -and $id -eq $repoKey
	}

	# A dependency's Path is its target folder; the Build.xml path is repo-relative like the cache
	function ConvertTo-DependencyFile([string]$Path) {
		$dir = $Path.Replace('/', '\').Trim('\')
		return $dir ? "$dir\Build.xml" : "Build.xml"
	}

	$targetInfo = @{}   # Get-TargetInfo results by Build.xml

	# What a target's Build.xml says about other targets, as repo-relative Build.xml paths.
	# Dependencies: the same-repository ones it copies files from. qgl copies them from the local
	# bin of a target in the same run, otherwise from DAT. CopyFiles: per dependency, the copied
	# files that qgl checks in this target's bin before it fetches the dependency again. Copies of
	# "*", copies that the build requires, and copies for some configurations only are left out.
	# FolderCopies: dependencies with a folder copy, which qgl fetches again on every run, as the
	# folder never exists as a file. Submodules: the targets that qgl builds in the same run.
	function Get-TargetInfo([string]$RelFile) {
		if (-not $targetInfo.ContainsKey($RelFile)) {
			# A missing or broken Build.xml is qgl's to report
			try { $xml = [xml](Get-Content -LiteralPath (Join-Path $repoRoot $RelFile) -Raw) } catch { $xml = $null }
			$dependencies = @()
			$copyFiles    = @{}
			$folderCopies = @()
			if ($xml) {
				foreach ($dependency in $xml.SelectNodes("/*[local-name()='Build']/*[local-name()='Dependencies']/*[local-name()='Dependency']")) {
					$copies = @($dependency.SelectNodes("*[local-name()='Copy']"))
					if ($copies.Count -eq 0 -or $dependency.GetAttribute('Path') -match '\*' -or
						-not (Test-SameRepository $dependency.GetAttribute('Repository'))) { continue }
					$file = ConvertTo-DependencyFile $dependency.GetAttribute('Path')
					if ($file -eq $RelFile) { continue }
					$dependencies += $file
					if (-not $copyFiles.ContainsKey($file)) { $copyFiles[$file] = @() }
					$checked = $copies | Where-Object {
						$_.GetAttribute('Source') -ne '*' -and $_.GetAttribute('RequiredForBuild') -ne 'true' -and -not $_.GetAttribute('Configurations')
					}
					foreach ($copy in $checked) {
						$source = $copy.GetAttribute('Source').Replace('/', '\').TrimEnd('\')
						$subdir = $copy.GetAttribute('Target').Replace('/', '\').Trim('\')
						$name   = [IO.Path]::GetFileName($source)
						# The dependency's own output tells a folder from a file. Without that output, a
						# name without an extension is taken as a folder.
						$sourcePath = Join-Path (Get-OutputBin $file) $source
						if ((Test-Path -LiteralPath $sourcePath -PathType Container) -or
							(-not (Test-Path -LiteralPath $sourcePath -PathType Leaf) -and -not [IO.Path]::GetExtension($name))) {
							$folderCopies += $file
						} else {
							$copyFiles[$file] += $subdir ? "$subdir\$name" : $name
						}
					}
				}
			}
			$targetInfo[$RelFile] = [pscustomobject]@{
				Dependencies = @($dependencies | Select-Object -Unique)
				CopyFiles    = $copyFiles
				FolderCopies = @($folderCopies | Select-Object -Unique)
				# A submodule folder is relative to the folder of its parent target
				Submodules   = @(if ($xml) {
					$xml.SelectNodes("/*[local-name()='Build']/*[local-name()='Submodules']/*[local-name()='Submodule']") | ForEach-Object {
						$path = [IO.Path]::GetFullPath([IO.Path]::Combine($repoRoot, (Split-Path $RelFile -Parent), $_.InnerText.Trim(), 'Build.xml'))
						if (Test-Path -LiteralPath $path) { ConvertTo-CacheRelPath $path }
					}
				})
			}
		}
		return $targetInfo[$RelFile]
	}

	# Targets that qgl builds in this run: the given ones and their submodules, recursively
	function Get-RunTargets([string[]]$Files) {
		$targets = [System.Collections.Generic.List[string]]::new()
		$pending = [System.Collections.Generic.Queue[string]]::new()
		foreach ($file in $Files) { $pending.Enqueue((ConvertTo-CacheRelPath $file)) }
		while ($pending.Count -gt 0) {
			$target = $pending.Dequeue()
			if ($targets -contains $target) { continue }
			$targets.Add($target)
			foreach ($submodule in (Get-TargetInfo $target).Submodules) { $pending.Enqueue($submodule) }
		}
		return $targets
	}

	# The bin folder that qgl uses for a target selected on its own: the bin of its topmost ancestor
	# folder with a Build.xml, if there is one, otherwise its own bin
	function Get-OutputBin([string]$RelFile) {
		$dir  = Split-Path (Join-Path $repoRoot $RelFile) -Parent
		$root = $dir
		for ($parent = Split-Path $dir -Parent; $parent; $parent = Split-Path $parent -Parent) {
			if (Test-Path -LiteralPath (Join-Path $parent 'Build.xml')) { $root = $parent }
		}
		return Join-Path $root 'bin'
	}

	# The bin folder of each target of the run, as qgl picks it. Submodules use the bin of the
	# selected target's own folder.
	function Get-RunBinDirs([string[]]$Files) {
		$bins = @{}
		foreach ($file in $Files) {
			$dir     = Split-Path $file -Parent
			$targets = @(Get-RunTargets @($file))
			$bins[$targets[0]] = Get-OutputBin $targets[0]
			foreach ($submodule in $targets | Select-Object -Skip 1) {
				if (-not $bins.ContainsKey($submodule)) { $bins[$submodule] = Join-Path $dir 'bin' }
			}
		}
		return $bins
	}

	# Whether the shared bin folder of some targets keeps its earlier copy of a dependency in a run
	# without a full clean. qgl fetches the dependency again only when a copied file is missing. A
	# folder copy always counts as missing, but qgl then replaces only older files, so the outcome
	# is not known here: the earlier copy is taken to stay. A FullBuild settles every copy.
	function Test-CopiedFiles([string[]]$Targets, [string]$Dependency, [string]$BinDir) {
		if ($Targets | Where-Object { (Get-TargetInfo $_).FolderCopies -contains $Dependency }) { return $true }
		foreach ($target in $Targets) {
			foreach ($file in (Get-TargetInfo $target).CopyFiles[$Dependency]) {
				if (-not (Test-Path -LiteralPath (Join-Path $BinDir $file) -PathType Leaf)) { return $false }
			}
		}
		return $true
	}

	# Menu labels of repo-relative Build.xml paths
	function Format-Targets([string[]]$RelFiles) {
		return ($RelFiles | ForEach-Object { ConvertTo-RelEntry (Join-Path $repoRoot $_) }) -join ', '
	}

	# Confirm-Action, unless a parameter preset the answer or a non-interactive run cannot ask.
	# Then it shows the preset, or else the prompt's default answer (yes), and returns it.
	function Confirm-Choice([string]$Message, $Preset, [string]$Option) {
		if ($null -eq $Preset -and -not $unattended) { return Confirm-Action $Message }
		$answer = ($null -eq $Preset) ? $true : [bool]$Preset
		$reason = ($null -eq $Preset) ? 'default: non-interactive' : $Option
		Write-Host "$Message [Y/n] $($answer ? 'y' : 'n') ($reason)" -ForegroundColor Cyan
		return $answer
	}

	# obj folders of the projects under a target. Skips the folders of its submodules, which are
	# targets of their own, and bin, node_modules, dot folders and reparse points, which may lead
	# outside the target.
	function Find-ObjDirs([string]$Dir, [string[]]$SkipDirs) {
		$options = [System.IO.EnumerationOptions]@{ AttributesToSkip = 'ReparsePoint'; IgnoreInaccessible = $true }
		$pending = [System.Collections.Generic.Stack[System.IO.DirectoryInfo]]::new()
		$pending.Push([System.IO.DirectoryInfo]::new($Dir))
		while ($pending.Count -gt 0) {
			$current = $pending.Pop()
			foreach ($sub in $current.GetDirectories('*', $options)) {
				if ($sub.Name -match '^\.' -or $sub.Name -in 'bin', 'node_modules' -or $SkipDirs -contains $sub.FullName) { continue }
				if ($sub.Name -ne 'obj') { $pending.Push($sub); continue }
				# A project's obj sits next to its project file
				if ($current.GetFiles('*.*proj', $options).Count -gt 0) { $sub.FullName }
			}
		}
	}

	# Unselected dependencies whose DAT build used a target of this run: a consumer would mix that
	# DAT build with the local one (MSB3277 when versions differ). Offers to build them locally
	# too; the ones kept from DAT are remembered and only listed afterwards.
	function Add-IntermediateTargets([string[]]$Files) {
		$entry    = Read-BuildConfig
		$preset   = switch ($Intermediates) { 'Add' { $true } 'Keep' { $false } default { $null } }
		# Remembered choices apply only when the prompt decides
		$kept     = @(if ($null -eq $preset -and $entry -and $entry['keepFromDat']) { $entry['keepFromDat'] })
		$keptHits = @()
		$added    = @()
		$declined = @()
		# Rounds: a target added locally may expose DAT dependencies of its own
		while ($true) {
			$local = @(Get-RunTargets (@($Files) + @($added | ForEach-Object { Join-Path $repoRoot $_ })))
			$found = [ordered]@{}   # Build.xml -> the local targets its DAT build used, and one consumer
			foreach ($consumer in $local) {
				foreach ($dependency in (Get-TargetInfo $consumer).Dependencies) {
					if ($local -contains $dependency -or $found.Contains($dependency) -or $keptHits -contains $dependency -or $declined -contains $dependency) { continue }
					$uses = @((Get-TargetInfo $dependency).Dependencies | Where-Object { $local -contains $_ })
					if ($uses.Count -eq 0) { continue }
					if ($kept -contains $dependency) { $keptHits += $dependency; continue }
					$found[$dependency] = [pscustomobject]@{ Uses = $uses; Consumer = $consumer }
				}
			}
			if ($found.Count -eq 0) { break }

			Write-Host ""
			Write-Host "Taken from DAT, but built there against targets you build locally:" -ForegroundColor Yellow
			foreach ($dependency in $found.Keys) {
				$info = $found[$dependency]
				Write-Host "  $(Format-Targets $dependency) (for $(Format-Targets $info.Consumer)): $(Format-Targets $info.Uses)" -ForegroundColor DarkGray
			}
			Write-Host "Their consumers would mix these DAT builds with the local ones." -ForegroundColor DarkGray
			foreach ($dependency in $found.Keys) {
				if (Confirm-Choice "Build $(Format-Targets $dependency) locally too?" $preset "-Intermediates $Intermediates") {
					$added += $dependency
				} else {
					$declined += $dependency
				}
			}
		}

		if ($keptHits.Count -gt 0) {
			Write-Host "Kept from DAT as chosen before: $(Format-Targets $keptHits)" -ForegroundColor DarkGray
		}
		# Only answers given at the prompt are remembered: a preset applies to this run only. Read
		# Build.json again, as another run may have saved it while the prompt waited.
		if ($declined.Count -gt 0 -and $null -eq $preset -and $repoKey) {
			$entry = Read-BuildConfig
			if (-not $entry) { $entry = [ordered]@{} }
			$entry['keepFromDat'] = @(@(if ($entry['keepFromDat']) { $entry['keepFromDat'] }) + $declined | Select-Object -Unique)
			Write-BuildConfig $entry
			Write-Host "Kept from DAT from now on; select them in the menu to build them locally." -ForegroundColor DarkGray
		}
		return @($Files) + @($added | ForEach-Object { Join-Path $repoRoot $_ })
	}

	# qgl empties the output folders, so every dependency comes from its current source, on a
	# FullBuild. It forces one when a selected Build.xml mentions BuildDefinitions, and its user
	# settings can ask for a clean. Other runs leave earlier dependency copies in place.
	function Test-FullRun([string[]]$Files, [string]$BuildMode) {
		if ($BuildMode -eq 'FullBuild') { return $true }
		foreach ($file in $Files) {
			if ((Get-Content -LiteralPath $file -Raw).Contains('BuildDefinitions')) { return $true }
		}
		try {
			$settings = Get-Content -LiteralPath (Join-Path $env:USERPROFILE '.qgl\userSettings.json') -Raw | ConvertFrom-Json
		} catch {
			return $false
		}
		return [bool]$settings.Clean -or $settings.CacheType -eq 'ArtifactRepository'
	}

	# qgl copies dependency files with their original timestamps. When a dependency switches between
	# DAT and a local build, a consumer's obj outputs stay newer and MSBuild keeps them: the build
	# mixes versions (MSB3277) or misses local changes. Deleting obj forces a recompile. The switch
	# is found against this script's last run of the target in this worktree.
	function Invoke-ObjCleanup([string[]]$Files, [bool]$FullRun) {
		$selected = @(Get-RunTargets $Files)
		$bins     = Get-RunBinDirs $Files
		$entry    = Read-BuildConfig
		$state    = [ordered]@{}   # this worktree's localDeps
		if ($entry -and $entry['localDeps'] -and $entry['localDeps'][$repoRoot]) {
			foreach ($target in $entry['localDeps'][$repoRoot].Keys) { $state[$target] = @($entry['localDeps'][$repoRoot][$target]) }
		}

		$changes = @()
		foreach ($target in $selected) {
			# Targets that share a bin folder, such as a target and its submodules, can reference every
			# dependency copy in it, so they share their dependencies
			$group   = @($selected | Where-Object { $bins[$_] -eq $bins[$target] })
			# A target does not compile against copies of its own outputs
			$deps    = @($group | ForEach-Object { (Get-TargetInfo $_).Dependencies } | Where-Object { $_ -ne $target } | Sort-Object -Unique)
			$before  = @(if ($state.Contains($target)) { $state[$target] | Where-Object { $_ -ne $target } })
			# Without a full run, qgl fetches a dependency outside the run again only when its files
			# are missing from the bin. Otherwise the earlier local copy stays, also for a dependency
			# that no target of the group copies in this run.
			$now     = @(@($deps) + @($before) | Sort-Object -Unique | Where-Object {
				$selected -contains $_ -or
					(-not $FullRun -and $before -contains $_ -and (Test-CopiedFiles $group $_ $bins[$target]))
			})
			$toLocal = @($now | Where-Object { $before -notcontains $_ })
			$toDat   = @($before | Where-Object { $now -notcontains $_ })
			if ($toLocal.Count -eq 0 -and $toDat.Count -eq 0) { continue }
			$changes += [pscustomobject]@{ Target = $target; Now = $now; ToLocal = $toLocal; ToDat = $toDat }
		}
		if ($changes.Count -eq 0) { return }

		$objDirs = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
		foreach ($change in $changes) {
			$targetDir = Split-Path (Join-Path $repoRoot $change.Target) -Parent
			$skipDirs  = @((Get-TargetInfo $change.Target).Submodules | ForEach-Object { Split-Path (Join-Path $repoRoot $_) -Parent })
			foreach ($dir in Find-ObjDirs $targetDir $skipDirs) { $null = $objDirs.Add($dir) }
		}
		if ($objDirs.Count -gt 0) {
			# Keep a versioned folder that is merely named obj
			$ErrorActionPreference = "Continue"
			$trackedFiles = @(git -C $repoRoot ls-files -- ':(glob)**/obj/**' 2>$null)
			$ErrorActionPreference = "Stop"
			foreach ($file in $trackedFiles) {
				$null = $objDirs.Remove((Join-Path $repoRoot ($file -replace '(^|/)obj/.*$', '$1obj')).Replace('/', '\'))
			}
		}

		if ($objDirs.Count -gt 0) {
			Write-Host ""
			Write-Host "Dependencies switching between DAT and local builds since the last run here:" -ForegroundColor Cyan
			foreach ($change in $changes) {
				$switches = @()
				if ($change.ToLocal.Count -gt 0) { $switches += "DAT $([char]0x2192) local $(Format-Targets $change.ToLocal)" }
				if ($change.ToDat.Count -gt 0)   { $switches += "local $([char]0x2192) DAT $(Format-Targets $change.ToDat)" }
				Write-Host "  $(Format-Targets $change.Target): $($switches -join '; ')" -ForegroundColor DarkGray
			}
			Write-Host "qgl copies their files with the original timestamps, so MSBuild may keep obj outputs" -ForegroundColor DarkGray
			Write-Host "compiled against the previous builds." -ForegroundColor DarkGray
			$preset = switch ($StaleObj) { 'Clean' { $true } 'Keep' { $false } default { $null } }
			if (Confirm-Choice "Delete $($objDirs.Count) obj folder(s) of these targets to recompile them?" $preset "-StaleObj $StaleObj") {
				$failed = @(foreach ($dir in $objDirs) {
					try { Remove-Item -LiteralPath $dir -Recurse -Force } catch { $dir }
				})
				if ($failed.Count -gt 0) {
					Write-Host "Could not delete $($failed.Count) obj folder(s), e.g. $($failed[0])" -ForegroundColor Yellow
				} else {
					Write-Host "Deleted $($objDirs.Count) obj folder(s)." -ForegroundColor DarkGray
				}
			}
		}

		# Saved whatever the answer, so each switch is offered once. Only this run's changes go into
		# a fresh read, as another run may have saved Build.json while the prompt waited. Removed
		# worktrees are dropped.
		if (-not $repoKey) { return }
		$entry = Read-BuildConfig
		if (-not $entry) { $entry = [ordered]@{} }
		$worktrees = [ordered]@{}
		if ($entry['localDeps']) {
			foreach ($root in $entry['localDeps'].Keys) {
				if ($root -eq $repoRoot -or (Test-Path -LiteralPath $root)) { $worktrees[$root] = $entry['localDeps'][$root] }
			}
		}
		$record = [ordered]@{}
		if ($worktrees.Contains($repoRoot)) {
			foreach ($target in $worktrees[$repoRoot].Keys) { $record[$target] = $worktrees[$repoRoot][$target] }
		}
		foreach ($change in $changes) {
			# No record means all from DAT, so only local dependencies are stored
			if ($change.Now.Count -gt 0) { $record[$change.Target] = $change.Now } else { $record.Remove($change.Target) }
		}
		if ($record.Count -gt 0) { $worktrees[$repoRoot] = $record } else { $worktrees.Remove($repoRoot) }
		if ($worktrees.Count -gt 0) { $entry['localDeps'] = $worktrees } else { $entry.Remove('localDeps') }
		Write-BuildConfig $entry
	}

	# --- -Also sources ---

	# The folders that the short names of the repo command open: a copy of its $aliases table, to
	# keep in step with repo.ps1
	function Get-ShortNameFolders {
		$githubBase = (Get-PathsConfig).githubBase
		$gitBase    = Split-Path $githubBase -Parent
		$wtgBase    = Join-Path $githubBase "WiseTechGlobal"
		$cargoWise  = Join-Path $wtgBase "CargoWise"
		return [ordered]@{
			"cw"             = $cargoWise
			"dev"            = $cargoWise
			"customs"        = "$wtgBase\CargoWise.Customs"
			"refdata"        = "$gitBase\wtg\RefDataRepo\RefDataRepo"
			"shared"         = "$wtgBase\CargoWise.Shared"
			"devtools"       = "$wtgBase\DevTools"
			"db"             = "$wtgBase\CargoWise.Database"
			"scripts"        = "$wtgBase\Personal\Scripts"
			"shared.old"     = "$gitBase\wtg\CargoWise\Shared"
			"shared.refdata" = "$gitBase\wtg\RefDataRepo\Shared"
			"review"         = "$githubBase\Review\CargoWise"
		}
	}

	# The folder that holds the repositories of a main worktree's owner, as Get-RepoContext in
	# repo.ps1 finds it for a folder: copied, to keep in step. From the main worktree, as linked
	# worktrees lie outside githubBase.
	function Get-OwnerBase([string]$Main) {
		$config = Get-PathsConfig
		$alias  = @($config.ownerAliases) | Where-Object { $_.localPath -and (Test-PathUnder $Main $_.localPath) } |
			Sort-Object { $_.localPath.Length } -Descending | Select-Object -First 1
		if ($alias) { return $alias.localPath }
		$base = $config.githubBase.TrimEnd('\')
		if ($Main -match ('^' + [regex]::Escape($base) + '\\([^\\]+)(\\|$)')) { return Join-Path $base $Matches[1] }
		$owner = if ($config.defaultOwner) { $config.defaultOwner } else { "WiseTechGlobal" }
		return Join-Path $base $owner
	}

	# The repositories that a name can mean, merged by main worktree, as @{ Context; SubDir }:
	# SubDir is the folder below the checkout that the name points to, as for some short names
	function Find-RepositoryFolders([string]$Value) {
		$config  = Get-PathsConfig
		$folders = [System.Collections.Generic.List[string]]::new()
		$short   = Get-ShortNameFolders
		if ($short.Contains($Value)) { $folders.Add($short[$Value]) }
		$isOwnerName = $Value -match '^([^/\\:]+)/([^/\\:]+)$'
		$owner, $name = if ($isOwnerName) { $Matches[1], $Matches[2] } else { $null, $null }
		$reposFile = Join-Path $configDir "Repositories.json"
		if (Test-Path $reposFile) {
			foreach ($repo in @(Get-Content $reposFile -Raw | ConvertFrom-Json)) {
				if (-not $repo.Name -or -not $repo.Path) { continue }
				$match = if ($isOwnerName) { $repo.Name -eq $Value } else { $repo.Name.EndsWith("/$Value", [System.StringComparison]::OrdinalIgnoreCase) }
				if ($match) { $folders.Add($repo.Path) }
			}
		}
		if ($isOwnerName) {
			foreach ($alias in @($config.ownerAliases)) {
				if ($alias.localPath -and $alias.githubOwner -eq $owner) { $folders.Add((Join-Path $alias.localPath $name)) }
			}
			$folders.Add((Join-Path (Join-Path $config.githubBase $owner) $name))
		} else {
			$folders.Add((Join-Path (Get-OwnerBase $currentCtx.MainRoot) $Value))
		}
		$found = [ordered]@{}
		foreach ($folder in $folders) {
			if (-not (Test-Path -LiteralPath $folder -PathType Container)) { continue }
			$ctx = Get-CheckoutContext $folder
			if (-not $ctx -or $found.Contains($ctx.MainRoot)) { continue }
			$sub = (Resolve-Path -LiteralPath $folder).ProviderPath.Substring($ctx.Root.TrimEnd('\').Length).TrimStart('\')
			$found[$ctx.MainRoot] = [pscustomobject]@{ Context = $ctx; SubDir = $sub }
		}
		return @($found.Values)
	}

	# A repository's identity for "the same repository": the URL that qgl gives it, or its main
	# worktree when it has no remote
	function Get-RepositoryIdentity([string]$Root) {
		$info = Get-RepositoryInfo $Root
		if ($info) { return "url:$($info.Url)".ToLowerInvariant() }
		$ctx  = Get-CheckoutContext $Root
		$main = if ($ctx) { $ctx.MainRoot } else { $Root }
		return "main:$main".ToLowerInvariant()
	}

	# The checkout to take for a repository found by name: the current one for the current
	# repository; otherwise its worktree on the current branch, if it has one that is not
	# detached; otherwise its main worktree
	function Select-Checkout($Ctx) {
		if ((Get-RepositoryIdentity $Ctx.Root) -eq (Get-RepositoryIdentity $currentCtx.Root)) { return $currentCtx.Root }
		$ErrorActionPreference = "Continue"
		$branch = "$(git -C $currentCtx.Root symbolic-ref --short -q HEAD 2>$null)".Trim()
		$lines  = if ($branch) { @(git -C $Ctx.MainRoot worktree list --porcelain 2>$null) } else { @() }
		$ErrorActionPreference = "Stop"
		$path = $null
		foreach ($line in $lines) {
			if ($line -match '^worktree (.+)$') { $path = $Matches[1].Trim().Replace('/', '\') }
			# A detached worktree has a "detached" line instead of a branch. A worktree whose folder was
			# deleted without git worktree prune stays listed.
			elseif ($path -and $line -ceq "branch refs/heads/$branch" -and (Test-Path -LiteralPath $path -PathType Container)) { return ConvertTo-WtBasePath $path }
		}
		return $Ctx.MainRoot
	}

	# The folder that a path value names: a folder, or the folder of a Build.xml; $null otherwise
	function Resolve-SourcePath([string]$Value) {
		# -Force: a hidden folder is still a folder
		$item = Get-Item -LiteralPath $Value -Force -ErrorAction SilentlyContinue
		if (-not $item) { return $null }
		if ($item.PSIsContainer) { return [System.IO.Path]::TrimEndingDirectorySeparator($item.FullName) }
		if ($item.Name -eq "Build.xml") { return $item.DirectoryName }
		return $null
	}

	# The -Also values as menu sections after the current folder's
	function Resolve-AlsoSources([string[]]$Values) {
		$sources = [System.Collections.Generic.List[object]]::new()
		foreach ($value in $Values) {
			$isPath  = [System.IO.Path]::IsPathRooted($value) -or $value.StartsWith('.') -or $value.Contains('\') -or
				$value.Split('/').Count -gt 2
			$pathDir = Resolve-SourcePath $value
			$repos   = if ($isPath) { @() } else { @(Find-RepositoryFolders $value) }
			if ($pathDir -and $repos.Count -gt 0) {
				$hint = if ($value.Contains('/')) { "Start a folder with .\, or give the path of the repository." } else { "Start a folder with .\, or name the repository as Owner/Name." }
				Exit-WithError "-Also $value names both a folder and a repository." $hint
			}
			if ($repos.Count -gt 1) {
				$hint = if ($value.Contains('/')) { "Give the path of the repository instead." } else { "Name the repository as Owner/Name, or give its path." }
				Exit-WithError "-Also $value names more than one repository: $(($repos | ForEach-Object { $_.Context.MainRoot }) -join ', ')." $hint
			}
			if ($pathDir) {
				$dir = $pathDir
			} elseif ($repos.Count -eq 1) {
				$checkout = Select-Checkout $repos[0].Context
				$dir      = if ($repos[0].SubDir) { Join-Path $checkout $repos[0].SubDir } else { $checkout }
				if (-not (Test-Path -LiteralPath $dir -PathType Container)) { Exit-WithError "-Also $value`: $dir does not exist." }
			} elseif ($isPath -and (Test-Path -LiteralPath $value)) {
				Exit-WithError "-Also $value is neither a folder nor a Build.xml file."
			} elseif ($isPath) {
				Exit-WithError "-Also source not found: $value"
			} else {
				Exit-WithError "-Also source not found: $value" "Start a folder path with .\"
			}
			$ctx = Get-CheckoutContext $dir
			if (-not $ctx) { Exit-WithError "-Also $value`: $dir is not in a git repository." }
			Write-Host "-Also $value`: $dir" -ForegroundColor DarkGray
			$sources.Add([pscustomobject]@{ Dir = $dir; Context = $ctx; IsCurrent = $false; Scanned = $false })
		}

		# One checkout per repository: the menu would offer targets that the run then refuses
		$currentId = Get-RepositoryIdentity $currentCtx.Root
		$seen      = @{}
		foreach ($source in $sources) {
			$id = Get-RepositoryIdentity $source.Context.Root
			if ($id -eq $currentId -and $source.Context.Root -ne $currentCtx.Root) {
				Exit-WithError "-Also $($source.Dir) is in another checkout of the current repository: $($source.Context.Root)." "Use folders of $($currentCtx.Root)."
			}
			if ($seen.ContainsKey($id) -and $seen[$id] -ne $source.Context.Root) {
				Exit-WithError "two -Also sources are in different checkouts of one repository: $($seen[$id]), $($source.Context.Root)."
			}
			$seen[$id] = $source.Context.Root
		}

		# Repositories of the menu with the same short name show their full keys. The short names come
		# first: renaming one twin before the other is compared would hide the second.
		$others = @($sources | ForEach-Object { $_.Context } | Where-Object { $_ -ne $currentCtx } | Sort-Object MainRoot -Unique)
		$shortNames = @{}
		foreach ($ctx in $others) { $shortNames[$ctx.MainRoot] = Get-ContextLabel $ctx }
		foreach ($ctx in $others) {
			$twin = $others | Where-Object { $_ -ne $ctx -and $shortNames[$_.MainRoot] -eq $shortNames[$ctx.MainRoot] }
			if ($twin) {
				$key = Get-ContextKey $ctx
				$ctx.Label = if ($key) { $key } else { $ctx.MainRoot }
			}
		}
		return $sources
	}

	# Stop when the targets come from more than one checkout of a repository: qgl resolves each
	# repository in the first checkout it meets (BuildContextFactory.AddDependenciesInRepositories,
	# QGLBuildContext.FindBranchContext) and would mix their builds
	function Assert-SingleCheckout([string[]]$Files) {
		$roots = @{}
		foreach ($file in $Files) {
			$root = Find-GitRoot (Split-Path $file -Parent)
			if (-not $root) { continue }
			$id = Get-RepositoryIdentity $root
			if (-not $roots.ContainsKey($id)) {
				$roots[$id] = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
			}
			$null = $roots[$id].Add([System.IO.Path]::TrimEndingDirectorySeparator($root))
		}
		foreach ($set in $roots.Values) {
			if ($set.Count -gt 1) {
				Exit-WithError "the targets come from more than one checkout of a repository: $(@($set) -join ', ')." "Select the targets of one checkout per repository."
			}
		}
	}

	$repoKey    = Get-RepoKey
	$currentCtx = [pscustomobject]@{
		Root = $repoRoot; MainRoot = $mainRoot; Key = $repoKey; KeyLoaded = $true; Label = $null
		Files = $null; FullScanned = $false
	}
	$contexts[$repoRoot] = $currentCtx
	$sections = [System.Collections.Generic.List[object]]::new()

	$buildFiles = $null    # absolute Build.xml paths; qgl works out the build order
	$buildMode  = $null    # preset when a recent run is repeated

	# If specific Build.xml files were passed, skip scanning and go straight to mode selection
	if ($xmlFiles.Count -gt 0) {
		$buildFiles = $xmlFiles
	} else {
		# The current folder first, then the -Also sources
		$sections.Add([pscustomobject]@{ Dir = $currentDir; Context = $currentCtx; IsCurrent = $true; Scanned = $false })
		foreach ($source in Resolve-AlsoSources $alsoValues) { $sections.Add($source) }
		$rescan   = [bool]$NoCache
		$reported = $false

		while ($true) {
			if ($rescan) {
				# Group by root: Select-Object -Unique takes different objects with the same properties as one
				foreach ($group in @($sections | ForEach-Object { $_.Context } | Group-Object Root)) {
					Initialize-RepositoryFiles $group.Group[0] -Rescan
				}
				$rescan = $false
			}
			$runs = @(Get-Runs)

			# A section without files scans its folder once, unless this run scanned its whole
			# repository. The current folder does so only without a history, as before. A source at
			# the root of its checkout does not: that would walk the whole repository on every run,
			# and Ctrl+R or --no-cache refresh it.
			$scanned = $false
			foreach ($section in $sections) {
				# First the files: without a cache, reading them scans the whole repository
				$count = @(Get-SectionFiles $section).Count
				if ($count -gt 0 -or $section.Scanned -or $section.Context.FullScanned) { continue }
				$atRoot = $section.Dir.TrimEnd('\') -eq $section.Context.Root.TrimEnd('\')
				if (($section.IsCurrent -and $runs.Count -eq 0) -or (-not $section.IsCurrent -and -not $atRoot)) {
					$section.Scanned = $true
					Invoke-SectionScan $section
					$scanned = $true
				}
			}
			if ($scanned) { continue }

			# Each file once, in the first section that holds it
			$listed    = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
			$groups    = [System.Collections.Generic.List[object]]::new()
			$menuFiles = [System.Collections.Generic.List[string]]::new()
			foreach ($section in $sections) {
				$files = @(Get-SectionFiles $section)
				if ($files.Count -eq 0 -and -not $section.IsCurrent -and -not $reported) {
					Write-Host "No Build.xml files under $($section.Dir)" -ForegroundColor Yellow
				}
				$groups.Add(@($files | Where-Object { $listed.Add($_) }))
			}
			$reported = $true
			foreach ($group in $groups) { foreach ($file in $group) { $menuFiles.Add($file) } }
			if ($menuFiles.Count -eq 0 -and $runs.Count -eq 0) {
				$where = if ($sections.Count -gt 1) { "the current directory or the -Also sources" } else { "current directory" }
				Write-Host "No Build.xml files found under $where." -ForegroundColor Yellow
				Wait-AnyKey
				exit 0
			}

			# Recent runs first, then the Build.xml files of each section, with a separator between
			# sections that are not empty. The id before the tab is hidden and survives the console
			# code page, which may not round-trip the labels.
			$menuLines = @(for ($i = 0; $i -lt $runs.Count; $i++) { "run:$i`t$(Format-Run $runs[$i])" })
			$index     = 0
			foreach ($group in $groups) {
				if ($group.Count -eq 0) { continue }
				if ($menuLines.Count -gt 0) { $menuLines += "sep`t" }
				foreach ($file in $group) { $menuLines += "file:$index`t$(Get-TargetLabel $file)"; $index++ }
			}

			# Ctrl+Enter builds the checked items, or the item under the cursor when none is checked
			$output = $menuLines | fzf `
				--multi `
				--style=minimal --no-input --disabled --height=50% --no-info --layout=reverse `
				--pointer=">" --gutter=" " --marker=">" `
				--color="pointer:green,marker:green,fg+:green:bold,bg+:-1" `
				--header="Select runs or Build.xml (Space=toggle, -=none, +=all, Ctrl+Enter=build, Ctrl+R=rescan):" `
				--header-first `
				--delimiter="`t" --with-nth=2 `
				--expect="ctrl-r" `
				--bind="space:toggle" `
				--bind="-:deselect-all" `
				--bind="+:select-all" `
				--bind="enter:ignore" `
				--bind="ctrl-j:accept"

			if (-not $output) { exit 0 }

			$lines = @($output)
			if ($lines[0] -eq "ctrl-r") {
				Write-Host "Rescanning for Build.xml files..." -ForegroundColor Cyan
				$rescan = $true
				continue
			}

			$ids = @($lines | Select-Object -Skip 1 | ForEach-Object { ($_ -split "`t")[0] } | Where-Object { $_ -match '^(run|file):\d+$' })
			# Only the separator was picked: show the menu again
			if ($ids.Count -eq 0) { continue }

			# One run repeats with its mode
			if ($ids.Count -eq 1 -and $ids[0] -match '^run:(\d+)$') {
				$run        = $runs[[int]$Matches[1]]
				$buildFiles = @($run['files'])
				$buildMode  = $run['mode']
				break
			}

			# Other picks build their Build.xml files, each once, in menu order rather than in the order
			# fzf returns checked items, which is the order they were checked
			$picked = [System.Collections.Generic.List[string]]::new()
			foreach ($line in $menuLines) {
				$id = ($line -split "`t")[0]
				if ($ids -notcontains $id) { continue }
				$files = if ($id -match '^run:(\d+)$') { $runs[[int]$Matches[1]]['files'] } else { $menuFiles[[int]($id -replace '^file:')] }
				foreach ($file in $files) {
					# -eq, not Contains: a run may spell a path in another case than the disk
					if (-not ($picked | Where-Object { $_ -eq $file })) { $picked.Add($file) }
				}
			}
			$buildFiles = @($picked)
			break
		}
	}

	# Before anything else, so that a refused run asks nothing and changes nothing
	Assert-SingleCheckout $buildFiles

	# The DAT and obj checks know this repository's targets only. Targets of other repositories go
	# to qgl as they are.
	$repoFiles  = @($buildFiles | Where-Object { Test-PathUnder $_ $repoRoot })
	$otherFiles = @($buildFiles | Where-Object { -not (Test-PathUnder $_ $repoRoot) })
	if ($otherFiles.Count -gt 0) {
		Write-Host "The DAT and obj checks skip the targets of other repositories: $(($otherFiles | ForEach-Object { Get-TargetLabel $_ }) -join ', ')." -ForegroundColor DarkGray
		Write-Host "If a dependency switches from DAT to their local build, delete the obj folders of its users or set Clean in ~\.qgl\userSettings.json for one run." -ForegroundColor DarkGray
	}

	# Offer local builds of the DAT dependencies that would mix with targets of this run. A single
	# target can need it too: its submodules are targets of the run.
	if ($repoFiles.Count -gt 0) { $repoFiles = @(Add-IntermediateTargets $repoFiles) }
	$buildFiles = @($repoFiles) + @($otherFiles)

	# Select build mode: -Mode wins over the mode of a repeated run
	if ($Mode) { $buildMode = $Mode }
	if (-not $buildMode) {
		$buildMode = @("FullBuild", "Build", "QuickBuild") | fzf `
			--style=minimal --no-input --disabled --height=~5 --no-info --layout=reverse `
			--pointer=">" --gutter=" " `
			--color="pointer:green,fg+:green:bold,bg+:-1" `
			--header="Select build mode:" `
			--header-first

		if (-not $buildMode) { exit 0 }
	}

	# Resolve qgl: it is a dotnet global tool, but its tools dir is only on PATH via the
	# user's profile — which the -NoProfile shim skips. Check PATH first, then fall back. A test
	# replaces this function, and so it does not need a stub of qgl.
	function Resolve-Qgl {
		$qgl = (Get-Command qgl -ErrorAction SilentlyContinue).Source
		if ($qgl) { return $qgl }
		$fallback = Join-Path $env:USERPROFILE ".dotnet\tools\qgl.exe"
		if (Test-Path $fallback) { return $fallback }
		$null
	}
	# Whether qgl can ask what to do after a failed build: it needs a person, and a console for its
	# list. A test replaces this function.
	function Test-QglPrompt { return -not $unattended -and -not [Console]::IsOutputRedirected }

	# The steps that the run did not build: the failed ones and those that depend on them, which
	# qgl does not show. For each target, qgl keeps the list in a temp file for the next Build run,
	# and deletes the file after a success. A file from before the run does not count.
	function Get-UnbuiltSteps([string[]]$Dirs, [DateTime]$Since) {
		$steps = foreach ($dir in $Dirs) {
			$name = (Split-Path $dir -NoQualifier).Trim('\').Replace('\', '_')
			$file = Get-Item -LiteralPath (Join-Path ([System.IO.Path]::GetTempPath()) "StepsToExecute_$name.txt") -ErrorAction SilentlyContinue
			if ($file -and $file.LastWriteTime -ge $Since) { Get-Content -LiteralPath $file.FullName }
		}
		return @($steps | Where-Object { $_ } | Select-Object -Unique)
	}

	$qgl = Resolve-Qgl
	if (-not $qgl) {
		Exit-WithError "qgl not found on PATH or in $env:USERPROFILE\.dotnet\tools." "Install it with: dotnet tool install --global <qgl-package>"
	}

	# A dependency switching between DAT and a local build leaves obj that MSBuild keeps. A full run
	# depends on every target: BuildDefinitions in any of them makes qgl build all steps.
	if ($repoFiles.Count -gt 0) { Invoke-ObjCleanup $repoFiles (Test-FullRun $buildFiles $buildMode) }

	Save-Run $buildFiles $buildMode

	$buildDirs = @($buildFiles | ForEach-Object { Split-Path $_ -Parent })
	$pathArgs  = ($buildDirs | ForEach-Object { "`"$_`"" }) -join " "
	# qgl keeps the output of the steps to itself: only its list after a failed build shows it, or
	# -v, which writes all of it. The arguments win over the user settings of qgl.
	$canPrompt = Test-QglPrompt
	$qglArgs   = @('build', '-m', $buildMode, '--skip-network-check') + @(if ($canPrompt) { '--interactive', 'true' } else { '--interactive', 'false', '-v' })
	Write-Host "qgl $($qglArgs -join ' ') $pathArgs" -ForegroundColor DarkGray
	# qgl itself does not tell which key closes the output of a step
	if ($canPrompt) { Write-Host "If steps fail, qgl lists them: Enter shows the output of a step, Esc closes it." -ForegroundColor DarkGray }
	$startTime = Get-Date
	# A powershell step of a Build.xml must not get the module folders of pwsh (Get-WindowsPowerShellModulePath).
	$modulePath = $env:PSModulePath
	$env:PSModulePath = Get-WindowsPowerShellModulePath
	try {
		& $qgl @qglArgs @buildDirs
		$exitCode = $LASTEXITCODE
	} finally {
		$env:PSModulePath = $modulePath
	}
	if ($exitCode -ne 0) {
		$unbuilt = @(Get-UnbuiltSteps $buildDirs $startTime)
		if ($unbuilt.Count -gt 0) { Write-Host "Not built ($($unbuilt.Count)): $($unbuilt -join ', ')" -ForegroundColor Red }
	}
	# Propagate qgl's result; otherwise pwsh -File returns 0 and a failed build looks successful.
	# qgl fails with -1, which "if errorlevel 1" of cmd takes as a success.
	if ($exitCode -lt 0) { $exitCode = 1 }
	exit $exitCode
} finally {
	Set-Location -LiteralPath $startLocation.Path -ErrorAction SilentlyContinue
}
