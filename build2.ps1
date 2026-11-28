<#
.SYNOPSIS
Builds Build.xml targets with the official QuickGetLatest command line.

.DESCRIPTION
Works like build, but runs QuickGetLatest.exe, the QGL command line that WiseTech DevTools
publishes, instead of the community qgl tool. Without path arguments, a menu lists the last
7 runs started from the current folder, then the Build.xml targets under it. Space checks
items. Ctrl+Enter builds the checked items, or the item under the cursor when none is checked.
A single run from the list repeats with its mode. Other picks build all their targets in one
run, and a menu selects the build mode. Each folder of each worktree keeps its own history.
Build.xml paths skip the target menu, and -Mode skips the mode menu. -Also adds the Build.xml
targets of other folders, such as another repository, to the menu.

The targets of one run must come from one checkout per repository: QuickGetLatest resolves each
repository in the first checkout it meets, so two worktrees of one repository would mix their
builds. A run with such targets stops before it builds. QuickGetLatest takes a dependency from a
local target of another repository only when the two checkouts have the same base branch: the
trunk or release branch that is checked out, or else the branch that the checked-out one was
created from, or else master. Otherwise it builds that target but takes the dependency from DAT.

Like the QGL GUI, it passes -Dependencies:Rebuild: QuickGetLatest also builds locally each
dependency that depends on a target of the run, directly or through other dependencies in the
repositories of the run, so build's prompts about DAT dependencies and stale obj folders are not
needed. It means to build every same-repository dependency locally as well, but it compares the
repository URL in Build.xml case-sensitively with the URL of the first git remote, usually
origin, and misses the dependencies where the case differs, as in DevTools and some CargoWise
targets. So build2 adds the same-repository dependencies of the targets, and theirs in turn, to
the run as targets. It adds only a dependency whose URL names that remote apart from the letter
case, and whose Path names the folder in QuickGetLatest's form, such as Services/Status: for
other forms QuickGetLatest does not use a local build. It does not add a dependency whose folder
holds a selected target or a Build.xml of the run that needs it, or that declares a selected
target as a submodule: as a target, such a dependency would bring all its submodules, such as
the whole of CargoWise, into the run. The history keeps only the selected targets.

QuickGetLatest still adds a dependency that build2 does not add when its URL matches the remote
URL in case too, or when it depends on a target of the run. Other dependencies, including those
from other repositories, come from DAT. DAT gives the latest build of the branch that this branch
was created from, usually master. If that branch changed the files that a dependency puts out,
the copies that this branch's Build.xml asks for can be missing and the run fails: pass such a
dependency as a target too, or merge that branch. QuickGetLatest copies a dependency file only
over an older one, so DAT copies that build left in a bin folder can outlive older local builds:
a FullBuild replaces them. QuickGetLatest stops processes that run from the bin folders of the
targets of the run, the added dependencies too.

QuickGetLatest builds the submodules that a Build.xml declares with it, so a selected target
that another selected target declares as a submodule is left out of the run.

A non-interactive run never waits for input. Use -NonInteractive to start one. A run is also
non-interactive when its input is redirected, for example in an agent or a script. Such a run
has no menus, so give Build.xml paths or -Changed, and -Mode. It does not change the history of
the menu. QuickGetLatest stops the processes that run from the bin folders of the run. Before
the build, a non-interactive run stops with an error when it finds such processes. Give
-StopProcesses to let QuickGetLatest stop them. A non-interactive run also stops when a bin
folder of the run, or a folder directly in it, is a link. QuickGetLatest would write into the
folder of another checkout.

A run keeps build marks in target-builds.json in the Git folder of each checkout of the run. Before
QuickGetLatest starts, it removes the marks of the top targets (the Build.xml folders without a
Build.xml folder above them) whose bin folders the run changes. After a successful Build or
FullBuild run, it marks each top target of the run with the checked-out commit, the configuration,
and whether its inputs had uncommitted changes. In Build mode, QuickGetLatest runs all steps only
when a Build.xml of the run has build definitions; otherwise it runs the steps of the files that
Git shows as changed, and the run keeps a mark only when the mark before it was valid. pump copies
the bin folder of a top target from the main copy to a worktree only with a valid mark.

One run at a time builds a checkout. When another build2 run builds one of its checkouts, a run
waits until that run ends. It also waits while a QuickGetLatest.exe process builds a target in
one of its checkouts, such as one that a stopped build2 run left. The QGL GUI and the qgl runs
of build do not make it wait.

The exit code is the QuickGetLatest exit code: 0 on success, -1 for a failed build, -2 for
invalid dependencies between branches, -3 when its cancel event stops it (Ctrl+C stops this
script as well). It is 1 for an error before the build.

.PARAMETER Files
Build.xml paths to build. Relative paths start from the working folder. A wildcard pattern,
such as Services\*\Build.xml, selects all its matches. If the first path is in a different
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
repository, stop the run. A run without a menu stops with -Also too: a non-interactive run, or
a run with Build.xml paths or -Changed. Pass the Build.xml paths instead.

.PARAMETER Changed
Folders of checkouts whose changes give targets of the run, such as . for the current one. The
changes are those of the branch and of the working tree of the checkout. The target of a changed
file is the nearest Build.xml in its folder or above it, in the checkout. The branch changes are
those since its newest merge base with the local master and origin/master (or main). On
master or main, on a detached HEAD, or without a local master or main, only the uncommitted
and the untracked files count. Files in bin, obj, and node_modules
folders do not count. The run shows the targets and the files that have none. Build.xml paths
can add more targets. Separate the values with commas.

.PARAMETER StopProcesses
In a non-interactive run, let QuickGetLatest stop the processes that run from the bin folders of
the run. An interactive run always lets it, as the QGL GUI does, and shows them first.

.PARAMETER WhatIf
Show the QuickGetLatest command of the run, with its targets and the added dependencies. Also
show the processes that it would stop, and the bin folders of the run that are links. Then stop:
nothing builds, and the history does not change.

.PARAMETER NoCache
Scan for Build.xml files again instead of using the cached list. "--no-cache" also works.

.PARAMETER NonInteractive
Do not show menus or prompts, and do not wait for a key.

.PARAMETER Mode
The build mode. FullBuild cleans the projects, as the QGL GUI's Full build does, empties the
bin folders and builds all steps. A target inside the folder of another target, such as a
CargoWise module, shares the bin folder of the topmost one. Build builds the steps for the
files changed on the branch and in the working tree, the steps with missing outputs, and the
steps that depend on them. QuickBuild builds the same
steps without their dependents. When a target of the run has BuildDefinitions, as every
CargoWise one does, Build and QuickBuild run all steps too: MSBuild then skips the projects
that are up to date.

.EXAMPLE
build2 -NonInteractive -Mode Build Database\Build.xml Main\Build.xml

.EXAMPLE
build2 -NonInteractive -Mode Build -Changed D:\wt\CW\WI01234567,D:\wt\CargoWise.Shared\WI01234567
Builds the targets of the changes of a branch in two repositories in one run.

.EXAMPLE
build2 -Also shared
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
	[string[]]$Changed,
	[switch]$StopProcesses,
	[switch]$WhatIf,
	# Position 0: run by bare name from PowerShell, build2.ps1 shadows build2.cmd, so
	# `build2 X\Build.xml` must bind here rather than to $WorkDir.
	[Parameter(Position = 0, ValueFromRemainingArguments)]
	[string[]]$Files
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Common\common.ps1")

# The app execution alias of the QuickGetLatest command line package (MSIX)
$QGL_COMMAND     = "QuickGetLatest"
$QGL_INSTALLER   = "https://devtoolsupdates.wtg.zone/DATProduction/CrikeyClient/QGLCommandLineMSIX/QuickGetLatest.CommandLine.appinstaller"

# Allow --no-cache passed as a plain string argument (e.g. from cmd wrappers)
if ($Files -contains '--no-cache') {
	$NoCache = $true
	$Files   = @($Files | Where-Object { $_ -ne '--no-cache' })
}

# Strip empty/whitespace strings cmd may inject when %* is empty
$Files = @($Files | Where-Object { $_ -and $_.Trim() -ne '' })

# ValidateSet takes any case: keep the history in one spelling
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

# QuickGetLatest builds Build.xml targets only. A file such as TestBuild.xml would make it walk up
# to the nearest folder with a Build.xml.
$otherFiles = @($Files | Where-Object { $_ -notmatch '(?i)(^|[\\/])Build\.xml$' })
if ($otherFiles.Count -gt 0) {
	Exit-WithError "not a Build.xml path: $($otherFiles -join ', ')" "Use build for .sln / .slnx / .csproj paths."
}

# A pwsh session that runs build2 by name shares its folder with the script: restore it
$startLocation = Get-Location
try {
	if ($WorkDir) { Set-Location -LiteralPath $WorkDir }
	$xmlFiles = @(Resolve-PathArgs $Files)
	# Through the .cmd shim a comma list arrives as one string
	$changedValues = @($Changed | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
	$changedDirs = @(foreach ($value in $changedValues) {
		$item = Get-Item -LiteralPath $value -Force -ErrorAction SilentlyContinue
		if (-not $item) { Exit-WithError "-Changed $value`: path not found." }
		if ($item.PSIsContainer) { [System.IO.Path]::TrimEndingDirectorySeparator($item.FullName) } else { $item.DirectoryName }
	})

	# The first path picks the repository. A path outside the working folder's repository, e.g.
	# an absolute one from an agent that works elsewhere, moves the run to the path's folder.
	$firstPath = $xmlFiles | Select-Object -First 1
	if (-not $firstPath -and $changedDirs.Count) { $firstPath = Join-Path $changedDirs[0] 'Build.xml' }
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
	if ($alsoValues.Count -gt 0 -and ($unattended -or $xmlFiles.Count -gt 0 -or $changedDirs.Count -gt 0)) {
		Exit-WithError "-Also adds folders to the target menu, and this run has no menu." "Pass the Build.xml paths of the other folders as arguments."
	}

	# Without a console there are no menus: the targets and the mode come from arguments
	if ($unattended) {
		$usage = "Pass Build.xml paths or -Changed, and -Mode. Get-Help $PSCommandPath -Detailed shows all options."
		if ($xmlFiles.Count -eq 0 -and $changedDirs.Count -eq 0) { Exit-WithError "a non-interactive run has no target menu." $usage }
		if (-not $Mode)            { Exit-WithError "a non-interactive run has no mode menu." $usage }
	}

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

	# Build.json is shared with build. Per repository it keeps the cached Build.xml list in "files"
	# and this script's last runs per launch folder in "history2":
	# { "<repo>": { "files": [...], "history2": { "<folder>": [{ "files": [...], "mode": "..." }] } } }.
	# build keeps its own keys in the same entry, so every write keeps the keys it did not change.
	# The cached list holds repo-relative paths, so it serves every worktree of the repository. The
	# history holds absolute paths, so each folder of each worktree has its own.
	$HISTORY_KEY = "history2"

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
		# Drop the former history, which all worktrees of the repository shared
		$Entry.Remove('runs2')
		$config[$Key] = $Entry
		if (-not (Test-Path $configDir)) { New-Item -ItemType Directory -Path $configDir | Out-Null }
		$config | ConvertTo-Json -Depth 10 | Set-Content $configFile -Encoding UTF8
	}

	# Build output folders hold copies of Build.xml files, such as CargoWise's bin\Build.xml
	$SKIP_DIRS        = @('bin', 'obj', 'node_modules')
	$skipDirsPattern  = '(^|\\)(' + ($SKIP_DIRS -join '|') + ')\\'

	function Find-BuildFiles([string]$Dir) {
		foreach ($item in Get-ChildItem -LiteralPath $Dir -Force) {
			if ($item.PSIsContainer) {
				if ($item.Name -notmatch '^\.' -and $item.Name -notin $SKIP_DIRS) { Find-BuildFiles $item.FullName }
			} elseif ($item.Name -eq "Build.xml") {
				$item.FullName
			}
		}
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

	# A run's identity: its mode and its set of Build.xml files. QuickGetLatest works out the build
	# order, so the order of the files does not matter.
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

	# The submodules that a Build.xml declares, and theirs in turn, as absolute Build.xml paths.
	# A submodule folder is relative to the folder of its parent target.
	function Get-Submodules([string]$File) {
		$found   = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
		$pending = [System.Collections.Generic.Queue[string]]::new()
		$pending.Enqueue($File)
		while ($pending.Count -gt 0) {
			$current = $pending.Dequeue()
			# A missing or broken Build.xml is QuickGetLatest's to report
			try { $xml = [xml](Get-Content -LiteralPath $current -Raw) } catch { continue }
			foreach ($node in $xml.SelectNodes("/*[local-name()='Build']/*[local-name()='Submodules']/*[local-name()='Submodule']")) {
				$path = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine((Split-Path $current -Parent), $node.InnerText.Trim(), 'Build.xml'))
				if ((Test-Path -LiteralPath $path) -and $found.Add($path)) { $pending.Enqueue($path) }
			}
		}
		return @($found)
	}

	# QuickGetLatest adds the submodules of a target itself and stops on a target that it gets twice
	# ("Branch ID collision"): drop repeated targets and the submodules of other targets
	function Remove-RedundantTargets([string[]]$Files) {
		$unique = [System.Collections.Generic.List[string]]::new()
		foreach ($file in $Files) {
			if (-not ($unique | Where-Object { $_ -eq $file })) { $unique.Add($file) }
		}
		$submodules = @{}
		foreach ($file in $unique) {
			$set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
			foreach ($submodule in Get-Submodules $file) { $null = $set.Add($submodule) }
			$submodules[$file] = $set
		}
		foreach ($file in $unique) {
			# Targets that declare each other in a cycle both stay: QuickGetLatest cannot load such a
			# cycle anyway
			$parent = $unique | Where-Object {
				$_ -ne $file -and $submodules[$_].Contains($file) -and -not $submodules[$file].Contains($_)
			} | Select-Object -First 1
			if ($parent) {
				Write-Host "Skipping $(Get-TargetLabel $file): QuickGetLatest builds it as a submodule of $(Get-TargetLabel $parent)." -ForegroundColor DarkGray
				continue
			}
			$file
		}
	}

	# Find-GitRoot, Get-RepositoryInfo, Get-SameRepositoryDependencies, Test-PathUnder, and Get-BinFolder are in
	# Common\Targets.ps1: pump uses them too.

	# QuickGetLatest misses the same-repository dependencies whose Build.xml URL differs in case from
	# the remote URL, and takes them from DAT (BuildContextFactory.AddDependenciesInRepositories). Add
	# the same-repository dependencies of the targets, and theirs in turn, to the run as targets: the
	# ones that QuickGetLatest would add itself too, so that the set does not depend on the order in
	# which it meets them. A dependency is not added when its folder holds a selected target or a
	# Build.xml of the run that needs it, or when it declares a selected target as a submodule: as a
	# target, it would bring all its submodules, such as the whole of CargoWise, into the run.
	# QuickGetLatest itself adds a dependency that holds the Build.xml that needs it without its
	# submodules (isAncestorDependency), which a target cannot do.
	function Add-SameRepositoryDependencies([string[]]$Files) {
		# The selected targets and the submodules that QuickGetLatest builds with them
		$selected = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
		foreach ($file in $Files) {
			$null = $selected.Add($file)
			foreach ($submodule in Get-Submodules $file) { $null = $selected.Add($submodule) }
		}
		$dependencyCache = @{}
		$submoduleCache  = @{}
		$excluded        = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
		# Walk again until no added dependency holds a Build.xml of the run that needs it. Each walk
		# finds the same set in any order, and the excluded set only grows, so the loop ends.
		while ($true) {
			$inRun    = [System.Collections.Generic.HashSet[string]]::new([string[]]@($selected), [System.StringComparer]::OrdinalIgnoreCase)
			$notAdded = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
			$held     = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
			$pending  = [System.Collections.Generic.Queue[string]]::new([string[]]@($selected))
			$added    = [System.Collections.Generic.List[string]]::new()
			while ($pending.Count -gt 0) {
				$from = $pending.Dequeue()
				if (-not $dependencyCache.ContainsKey($from)) { $dependencyCache[$from] = @(Get-SameRepositoryDependencies $from) }
				foreach ($file in $dependencyCache[$from]) {
					$dir = Split-Path $file -Parent
					if ($file -ne $from -and (Test-PathUnder (Split-Path $from -Parent) $dir)) { $null = $held.Add($file) }
					if ($inRun.Contains($file) -or $notAdded.Contains($file)) { continue }
					if (-not $submoduleCache.ContainsKey($file)) { $submoduleCache[$file] = @(Get-Submodules $file) }
					$submodules = $submoduleCache[$file]
					$holder     = $excluded.Contains($file) -or [bool]($selected | Where-Object {
						(Test-PathUnder (Split-Path $_ -Parent) $dir) -or $submodules -contains $_
					} | Select-Object -First 1)
					if ($holder) { $null = $notAdded.Add($file); continue }
					$null = $inRun.Add($file)
					$added.Add($file)
					$pending.Enqueue($file)
					foreach ($submodule in $submodules) { if ($inRun.Add($submodule)) { $pending.Enqueue($submodule) } }
				}
			}
			$heldAdded = @($added | Where-Object { $held.Contains($_) })
			if ($heldAdded.Count -eq 0) { break }
			foreach ($file in $heldAdded) { $null = $excluded.Add($file) }
		}
		if ($added.Count -gt 0) {
			Write-Host "Same-repository dependencies added as targets: $(($added | ForEach-Object { Get-TargetLabel $_ }) -join ', ')" -ForegroundColor DarkGray
		}
		if ($notAdded.Count -gt 0) {
			Write-Host "Not added as targets, as they hold a selected target or a Build.xml that needs them: $(($notAdded | ForEach-Object { Get-TargetLabel $_ }) -join ', ')" -ForegroundColor DarkGray
		}
		return @($Files) + @($added)
	}

	# QuickGetLatest.exe, from the command line package (MSIX). Offers to install the package.
	function Resolve-Qgl {
		$command = Get-Command $QGL_COMMAND -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
		if ($command) { return $command.Source }

		$hint = "Install QuickGetLatest CommandLine from Software Centre, or from $QGL_INSTALLER"
		if ($unattended) { Exit-WithError "QuickGetLatest.exe not found." $hint }
		Write-Host "QuickGetLatest.exe (the QGL command line) is not installed." -ForegroundColor Yellow
		if (-not (Confirm-Action "Install it from devtoolsupdates now?")) { Exit-WithError "QuickGetLatest.exe not found." $hint }
		# The Appx module belongs to Windows PowerShell
		& powershell.exe -NoProfile -Command "Add-AppxPackage -AppInstallerFile '$QGL_INSTALLER'"
		$command = Get-Command $QGL_COMMAND -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
		if (-not $command) { Exit-WithError "QuickGetLatest.exe is still not available." $hint }
		return $command.Source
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

	# A repository's identity for "the same repository": the URL that QuickGetLatest gives it, or
	# its main worktree when it has no remote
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

	# Stop when the targets come from more than one checkout of a repository: QuickGetLatest
	# resolves each repository in the first checkout it meets (BuildContextFactory
	# .AddDependenciesInRepositories, QGLBuildContext.FindBranchContext) and would mix their builds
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

	# --- -Changed ---

	# The targets of the changes of the checkout that holds a folder: for each file that its branch or
	# its working tree changes, the nearest Build.xml in the folder of the file or above it, in the
	# checkout. The branch changes are those since the newest merge base with the local master and
	# origin/master (or main).
	# On master or main, on a detached HEAD, or without such a branch, only the working tree counts.
	# Files in output folders do not count.
	function Get-ChangedTargets([string]$Dir) {
		$root = Find-GitRoot $Dir
		if (-not $root) { Exit-WithError "-Changed $Dir is not in a git repository." }
		$root = [System.IO.Path]::TrimEndingDirectorySeparator($root)
		$ErrorActionPreference = "Continue"
		$branch = "$(git -C $root symbolic-ref --short -q HEAD 2>$null)".Trim()
		$base   = @('master', 'main') | Where-Object { git -C $root rev-parse --verify -q "refs/heads/$_" 2>$null } | Select-Object -First 1
		$since  = 'HEAD'
		$sinceLabel = 'the working tree'
		if ($branch -and $base -and $branch -notin 'master', 'main') {
			# pump merges origin/<base> into the branch without a move of the local base branch: the
			# newest common ancestor with either of them
			$bases = @("refs/heads/$base") + @("refs/remotes/origin/$base" | Where-Object { git -C $root rev-parse --verify -q $_ 2>$null })
			$mergeBase = "$(git -C $root merge-base HEAD @bases 2>$null)".Trim()
			if ($mergeBase) {
				$since = $mergeBase
				$sinceLabel = "the branch since its merge base with $base ($($mergeBase.Substring(0, 10))) and the working tree"
			}
		}
		# Compared with the working tree: the commits of the branch and the uncommitted changes. Both
		# sides of a rename count.
		$diff = @(git -C $root -c core.quotepath=off diff --name-only --no-renames $since 2>$null)
		$diffCode = $LASTEXITCODE
		$untracked = @(git -C $root -c core.quotepath=off ls-files --others --exclude-standard 2>$null)
		$untrackedCode = $LASTEXITCODE
		$ErrorActionPreference = "Stop"
		if ($diffCode -ne 0 -or $untrackedCode -ne 0) { Exit-WithError "-Changed: git could not list the changes of $root." }

		$targets = [System.Collections.Generic.List[string]]::new()
		$without = [System.Collections.Generic.List[string]]::new()
		$found   = @{}   # folder -> its nearest Build.xml, or '' for none
		$reasons = @{}   # target -> the changed files that select it
		$files   = @(@($diff) + @($untracked) | Where-Object { $_ } | ForEach-Object { $_.Replace('/', '\') } | Select-Object -Unique)
		foreach ($rel in $files) {
			if ($rel -match $skipDirsPattern) { continue }
			$dir     = Split-Path (Join-Path $root $rel) -Parent
			$visited = [System.Collections.Generic.List[string]]::new()
			$target  = $null
			while ($true) {
				if ($found.ContainsKey($dir)) { $target = $found[$dir]; break }
				$visited.Add($dir)
				# A deleted folder has no Build.xml either
				$candidate = Join-Path $dir 'Build.xml'
				if (Test-Path -LiteralPath $candidate -PathType Leaf) { $target = $candidate; break }
				if ($dir -eq $root -or -not (Test-PathUnder $dir $root)) { $target = ''; break }
				$dir = Split-Path $dir -Parent
			}
			foreach ($folder in $visited) { $found[$folder] = $target }
			if (-not $target) { $without.Add($rel); continue }
			if (-not ($targets | Where-Object { $_ -eq $target })) { $targets.Add($target); $reasons[$target] = [System.Collections.Generic.List[string]]::new() }
			$reasons[$target].Add($rel)
		}
		if ($files.Count -eq 0) {
			Write-Host "-Changed: $root has no changes in $sinceLabel." -ForegroundColor Yellow
		} elseif ($targets.Count -gt 0) {
			# Each target with the first files that select it: a file at the root, such as a note, can
			# select the target of the whole repository
			$labels = foreach ($target in $targets) {
				$list = $reasons[$target]
				$shown = @($list | Select-Object -First 3) -join ', '
				$more  = if ($list.Count -gt 3) { ", and $($list.Count - 3) more" } else { '' }
				"$(Get-TargetLabel $target) ($shown$more)"
			}
			Write-Host "-Changed: the targets of $sinceLabel in $root`: $($labels -join '; ')" -ForegroundColor DarkGray
		}
		if ($without.Count -gt 0) {
			$shown = @($without | Select-Object -First 5) -join ', '
			$more  = if ($without.Count -gt 5) { ", and $($without.Count - 5) more" } else { '' }
			Write-Host "-Changed: no Build.xml target for $shown$more." -ForegroundColor Yellow
		}
		return @($targets)
	}

	# --- Effects of QuickGetLatest on other processes and runs ---

	# The processes that run from the bin folders of the targets of a run: QuickGetLatest stops them
	# before it builds (ProcessKiller.KillProcessesRunningFromDirectories in QuickGetLatestRunner.Run).
	# It does so before it adds the submodules and the dependencies, so only the -GitTarget folders
	# count.
	function Get-BinProcesses([string[]]$Files) {
		$bins = @($Files | ForEach-Object { Get-BinFolder $_ } | Sort-Object -Unique)
		foreach ($process in Get-Process) {
			# Null for a process that this user cannot read, which QuickGetLatest cannot stop either
			$path = $process.Path
			if ($path -and ($bins | Where-Object { Test-PathUnder $path $_ })) { $process }
		}
	}

	# One run at a time for each checkout: two QuickGetLatest runs would build into the same folders.
	# A named mutex per checkout of the run, taken in a fixed order, so that two runs cannot wait for
	# each other. The process releases it when it ends, also after a crash.
	$heldLocks = [System.Collections.Generic.List[System.Threading.Mutex]]::new()
	function Enter-CheckoutLocks([string[]]$Files) {
		$roots = @($Files | ForEach-Object { Find-GitRoot (Split-Path $_ -Parent) } | Where-Object { $_ } |
			ForEach-Object { [System.IO.Path]::TrimEndingDirectorySeparator($_) } | Sort-Object -Unique)
		foreach ($root in $roots) {
			$key   = [System.Text.Encoding]::UTF8.GetBytes($root.ToLowerInvariant())
			$hash  = [Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData($key)).Substring(0, 32)
			# Global: also for the runs of other sessions, such as SSH. A named mutex exists only while a
			# process holds it open: a denied access means that a run of another user, or an elevated
			# run, has it now.
			$mutex   = $null
			$waiting = $false
			while (-not $mutex) {
				try {
					$mutex = [System.Threading.Mutex]::new($false, "Global\build2-$hash")
				} catch [System.UnauthorizedAccessException] {
					if (-not $waiting) {
						Write-Host "Another build2 run builds $root. Waiting until it ends..." -ForegroundColor Yellow
						$waiting = $true
					}
					Start-Sleep -Seconds 1
				}
			}
			# At once, so that Ctrl+C during the wait does not leave the handle open in the session
			$heldLocks.Add($mutex)
			try {
				# A wait in steps keeps Ctrl+C working
				while (-not $mutex.WaitOne(1000)) {
					if (-not $waiting) {
						Write-Host "Another build2 run builds $root. Waiting until it ends..." -ForegroundColor Yellow
						$waiting = $true
					}
				}
			} catch [System.Threading.AbandonedMutexException] {
				# A run that ended without a release: this run owns the mutex now
			}
			# A stopped build2 run can leave its QuickGetLatest running
			$waiting = $false
			while (($runs = @(Get-QglRuns $root)).Count -gt 0) {
				if (-not $waiting) {
					$list = ($runs | ForEach-Object { "PID $($_.ProcessId): $($_.CommandLine)" }) -join '; '
					Write-Host "A QuickGetLatest run still builds $root. Waiting until it ends: $list" -ForegroundColor Yellow
					$waiting = $true
				}
				Start-Sleep -Seconds 2
			}
		}
	}

	# The QuickGetLatest.exe processes with a -GitTarget in a checkout. A path with spaces comes in
	# quotes: around the whole argument, as PowerShell passes it, or around the path.
	function Get-QglRuns([string]$Root) {
		foreach ($process in @(Get-CimInstance Win32_Process -Filter "Name='QuickGetLatest.exe'" -ErrorAction SilentlyContinue)) {
			# QuickGetLatest reads its options in any letter case
			foreach ($match in [regex]::Matches("$($process.CommandLine)", '"-GitTarget:([^"]+)"|-GitTarget:"([^"]+)"|-GitTarget:(\S+)', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)) {
				$target = @($match.Groups[1], $match.Groups[2], $match.Groups[3] | Where-Object Success)[0].Value
				if (Test-PathUnder ([System.IO.Path]::TrimEndingDirectorySeparator($target)) $Root) { $process; break }
			}
		}
	}

	# The bin folders of a run that are links, or that hold a link directly in them, such as
	# Bin\net10.0: QuickGetLatest would write into the folder of another checkout, and FullBuild would
	# empty it. As "<folder> -> <target>".
	function Get-LinkedBinFolders([string[]]$Files) {
		foreach ($bin in @($Files | ForEach-Object { Get-BinFolder $_ } | Sort-Object -Unique)) {
			$item = Get-Item -LiteralPath $bin -Force -ErrorAction SilentlyContinue
			if (-not $item) { continue }
			if ($item.LinkType) { "$bin -> $($item.Target)"; continue }
			foreach ($child in @(Get-ChildItem -LiteralPath $bin -Directory -Force -ErrorAction SilentlyContinue)) {
				if ($child.LinkType) { "$($child.FullName) -> $($child.Target)" }
			}
		}
	}

	function Exit-CheckoutLocks {
		foreach ($mutex in $heldLocks) {
			# A mutex that this run did not get yet throws here
			try { $mutex.ReleaseMutex() } catch { }
			$mutex.Dispose()
		}
		$heldLocks.Clear()
	}

	$repoKey    = Get-RepoKey
	$currentCtx = [pscustomobject]@{
		Root = $repoRoot; MainRoot = $mainRoot; Key = $repoKey; KeyLoaded = $true; Label = $null
		Files = $null; FullScanned = $false
	}
	$contexts[$repoRoot] = $currentCtx
	$sections = [System.Collections.Generic.List[object]]::new()

	$buildFiles = $null    # absolute Build.xml paths
	$buildMode  = $null    # preset when a recent run is repeated

	# -Changed adds the targets of the changes of each checkout that it names
	if ($changedDirs.Count -gt 0) {
		foreach ($dir in $changedDirs) { $xmlFiles = @($xmlFiles) + @(Get-ChangedTargets $dir) }
		if ($xmlFiles.Count -eq 0) { Exit-WithError "-Changed found no Build.xml target to build." "Give the Build.xml paths of the targets instead." }
	}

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

	# Before anything else, so that a refused run asks nothing and saves nothing
	Assert-SingleCheckout $buildFiles

	if ($buildFiles.Count -gt 1) { $buildFiles = @(Remove-RedundantTargets $buildFiles) }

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

	$qgl = if (-not $WhatIf) { Resolve-Qgl }

	# The history serves the menu of a person: an agent or a script does not change it
	if (-not $unattended -and -not $WhatIf) { Save-Run $buildFiles $buildMode }

	# Build is QuickGetLatest's default mode. -BuildCheckedOut, as the GUI's "Build changes": without
	# it QuickGetLatest reads no changes from git and builds only the steps with missing outputs.
	$modeArgs   = switch ($buildMode) {
		# -Clean, as the GUI's Full build: -BuildAll alone empties bin but keeps obj
		'FullBuild'  { @('-BuildAll', '-Clean') }
		'QuickBuild' { @('-QuickBuild', '-BuildCheckedOut') }
		default      { @('-BuildCheckedOut') }
	}
	# Rebuild, as the QGL GUI always does. QuickGetLatest builds locally each dependency that depends
	# on a target of the run: a DAT build of it would use the DAT versions of targets built here, and
	# QuickGetLatest never copies a DAT file over a newer local one. It means to build the other
	# same-repository dependencies locally too, but it finds them by a case-sensitive comparison of
	# the Build.xml URL with the remote URL (BuildContextFactory.AddDependenciesInRepositories): where
	# the case differs, as in DevTools, it would take them from DAT. So the same-repository
	# dependencies become targets of the run. The history keeps the selection only, and the
	# dependencies are found again on each run.
	$runFiles = @(Add-SameRepositoryDependencies $buildFiles)
	if ($runFiles.Count -gt $buildFiles.Count) { $runFiles = @(Remove-RedundantTargets $runFiles) }
	$targetArgs = @($runFiles | ForEach-Object { "-GitTarget:$(Split-Path $_ -Parent)" })
	# -NoGui: without it QuickGetLatest waits for a key after every run
	$qglArgs    = @('-NoGui') + $modeArgs + @('-Dependencies:Rebuild') + $targetArgs

	$linkedBins = @(Get-LinkedBinFolders $runFiles)
	if ($WhatIf) {
		Write-Host "What if: QuickGetLatest $($qglArgs -join ' ')"
		foreach ($process in Get-BinProcesses $runFiles) {
			Write-Host "What if: QuickGetLatest stops $($process.ProcessName) (PID $($process.Id), $($process.Path))."
		}
		foreach ($link in $linkedBins) { Write-Host "What if: a bin folder of the run is a link: $link." }
		exit 0
	}
	if ($linkedBins.Count -gt 0) {
		$list = $linkedBins -join '; '
		if ($unattended) {
			Exit-WithError "a bin folder of the run is a link, and QuickGetLatest would write into its target: $list." "Build from the checkout that owns the target, or replace the link with a folder."
		}
		Write-Host "A bin folder of the run is a link, and QuickGetLatest writes into its target: $list" -ForegroundColor Yellow
	}

	Enter-CheckoutLocks $runFiles
	# QuickGetLatest stops the processes that run from the bin folders of the run. In a run without a
	# person, they can be the user's programs: stop unless -StopProcesses allows it.
	$binProcesses = @(Get-BinProcesses $runFiles)
	if ($binProcesses.Count -gt 0) {
		$list = ($binProcesses | ForEach-Object { "$($_.ProcessName) (PID $($_.Id), $($_.Path))" }) -join '; '
		if ($unattended -and -not $StopProcesses) {
			Exit-WithError "QuickGetLatest would stop the processes that run from the bin folders of the run: $list." "Close them, or give -StopProcesses to let QuickGetLatest stop them."
		}
		Write-Host "QuickGetLatest stops the processes that run from the bin folders of the run: $list" -ForegroundColor Yellow
	}
	# The build marks of the bin folders of the run (Common\Targets.ps1): pump copies a bin folder to a worktree only
	# with a valid mark. A bin folder that the run changes loses its mark until the run succeeds.
	Update-RunTargetBuilds $runFiles $buildMode -Clear
	Write-Host "QuickGetLatest $($qglArgs -join ' ')" -ForegroundColor DarkGray
	# QuickGetLatest asks for the newest major runtime (rollForward LatestMajor). On .NET 11, XmlSerializer splits the
	# text of a Build.xml command into words, and QuickGetLatest joins them without spaces: "dotnet tool restore" becomes
	# "dotnettoolrestore". Major keeps QuickGetLatest on .NET 10 while it is installed. A value of the user stays.
	$rollForward = $env:DOTNET_ROLL_FORWARD
	if (-not $rollForward) { $env:DOTNET_ROLL_FORWARD = 'Major' }
	# A powershell step of a Build.xml must not get the module folders of pwsh (Get-WindowsPowerShellModulePath).
	$modulePath = $env:PSModulePath
	$env:PSModulePath = Get-WindowsPowerShellModulePath
	try {
		& $qgl @qglArgs
		$exitCode = $LASTEXITCODE
	} finally {
		$env:PSModulePath = $modulePath
		if (-not $rollForward) { Remove-Item Env:DOTNET_ROLL_FORWARD -ErrorAction SilentlyContinue }
	}
	if ($exitCode -eq 0) { Update-RunTargetBuilds $runFiles $buildMode }
	switch ($exitCode) {
		0       { }
		-2      { Write-Host "QuickGetLatest: invalid dependencies between branches (exit -2)." -ForegroundColor Red }
		# Cancelled through its cancel event. Ctrl+C stops this script as well, before this point.
		-3      { Write-Host "QuickGetLatest: cancelled (exit -3)." -ForegroundColor Yellow }
		default { Write-Host "QuickGetLatest: build failed (exit $exitCode)." -ForegroundColor Red }
	}
	# Propagate the result; otherwise pwsh -File returns 0 and a failed build looks successful
	exit $exitCode
} finally {
	# Typed in pwsh, build2 runs in the session, which keeps a mutex that it does not release
	if ($null -ne $heldLocks) { Exit-CheckoutLocks }
	Set-Location -LiteralPath $startLocation.Path -ErrorAction SilentlyContinue
}
