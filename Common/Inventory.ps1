# Inventory of the untracked content of a source checkout: the content that Git ignores there, with the action of pump
# for each item. pump, CWPump, create, and branches copy content to a worktree by it.
# C:\git\WiseTechGlobal\.Baselines\Pump-plan.md has the design and the measurements.

# Change the version when a rule changes: a saved inventory with another version is made again.
$InventoryRulesVersion    = 3
$InventoryProjectPatterns = @('*.csproj', '*.vbproj', '*.fsproj', '*.vcxproj', '*.sqlproj', '*.wapproj', '*.esproj', '*.njsproj', '*.proj')
$InventorySkipFolders     = @('binlogs', '.vs', '.idea', '.venv', 'TestResults', 'obj')
$InventorySkipFiles       = @('*.binlog', '*.user', '*.suo', '.Comm_*', '.repo.json', 'desktop.ini', '.folder.ico')
$InventoryPaketFolders    = @('packages', 'paket-files', '.paket')
$InventoryDefaultAgentFolders = @('.claude', '.agents', '.knowledge')
$InventoryDefaultAgentFiles   = @('AGENTS.md', 'CLAUDE.md')

# The file in the Git folder of a source checkout that holds its saved inventory.
function Get-InventoryCachePath {
	param([string]$Source)
	return Join-Path (Get-CheckoutGitDir $Source) 'pump-inventory.json'
}

# Configuration\Inventory.json holds the answers about unknown content: { "<repo>": { "<path>": "copy" | "skip" } }.
function Get-InventoryAnswersPath {
	return Join-Path $PSScriptRoot '..\Configuration\Inventory.json'
}

function Read-InventoryAnswers {
	param([string]$Repo)
	$answers = @{}
	$file = Get-InventoryAnswersPath
	if (-not $Repo -or -not (Test-Path -LiteralPath $file)) { return $answers }
	try {
		$data = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable
	} catch {
		Write-Host "Cannot read '$file': $($_.Exception.Message)" -ForegroundColor Yellow
		return $answers
	}
	if ($data -and $data[$Repo] -is [System.Collections.IDictionary]) {
		foreach ($key in $data[$Repo].Keys) { $answers[$key] = $data[$Repo][$key] }
	}
	return $answers
}

function Save-InventoryAnswer {
	param([string]$Repo, [string]$Path, [ValidateSet('copy', 'skip')][string]$Answer)
	$file = Get-InventoryAnswersPath
	$data = [ordered]@{}
	if (Test-Path -LiteralPath $file) { $data = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable }
	if ($data[$Repo] -isnot [System.Collections.IDictionary]) { $data[$Repo] = [ordered]@{} }
	$data[$Repo][$Path] = $Answer
	$data | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $file -Encoding UTF8
}

# The key of a saved inventory: the rules version, the Build.xml and .gitignore files of the Git index, and the
# exclude files of the repository and of the user.
function Get-InventoryKey {
	param([string]$Source)
	$ErrorActionPreference = "Continue"
	$index   = @(git -C $Source -c core.quotepath=off ls-files -s -- ':(icase)Build.xml' ':(icase,glob)**/Build.xml' '.gitignore' ':(glob)**/.gitignore' 2>$null)
	$exclude = "$(git -C $Source rev-parse --path-format=absolute --git-path info/exclude 2>$null)".Trim()
	$global  = "$(git -C $Source config --path --get core.excludesFile 2>$null)".Trim()
	$ErrorActionPreference = "Stop"
	if (-not $global) {
		$configHome = if ($env:XDG_CONFIG_HOME) { $env:XDG_CONFIG_HOME } else { Join-Path $HOME '.config' }
		$global = Join-Path $configHome 'git\ignore'
	}
	$parts = [System.Collections.Generic.List[string]]::new()
	$parts.Add("rules $InventoryRulesVersion")
	foreach ($line in $index) { $parts.Add($line) }
	foreach ($file in @($exclude, $global)) {
		$parts.Add("file $file")
		if ($file -and (Test-Path -LiteralPath $file -PathType Leaf)) { $parts.Add((Get-Content -LiteralPath $file -Raw)) }
	}
	$bytes = [System.Text.Encoding]::UTF8.GetBytes($parts -join "`n")
	return [Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData($bytes))
}

# The content that Git ignores in a checkout, as items with a path relative to the root with "/". A folder in which Git
# ignores all content is one item, and an item in a listed folder does not count.
function Get-IgnoredContent {
	param([string]$Source)
	$ErrorActionPreference = "Continue"
	$lines = @(git -C $Source -c core.quotepath=off ls-files --others --ignored --exclude-standard --directory 2>$null)
	$listExit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"
	if ($listExit -ne 0) { throw "git cannot list the ignored content of '$Source'." }
	$items = @(foreach ($line in $lines) {
		if (-not $line) { continue }
		$line = $line.Trim('"')
		[pscustomobject]@{ Path = $line.TrimEnd('/'); IsDir = $line.EndsWith('/'); Leftover = $null }
	})
	$dirs = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
	$kept = foreach ($item in @($items | Sort-Object { $_.Path.Length })) {
		$parts = $item.Path -split '/'
		$under = $false
		for ($i = 1; $i -lt $parts.Count; $i++) {
			if ($dirs.Contains(($parts[0..($i - 1)] -join '/'))) { $under = $true; break }
		}
		if ($under) { continue }
		if ($item.IsDir) { $null = $dirs.Add($item.Path) }
		$item
	}
	return @($kept | Sort-Object Path)
}

# Whether a folder holds no file outside its bin and obj folders: the remains of a project that the branch deleted.
function Test-InventoryLeftover {
	param([string]$Path)
	$pending = [System.Collections.Generic.Stack[string]]::new()
	$pending.Push($Path)
	while ($pending.Count -gt 0) {
		$dir = $pending.Pop()
		try { $entries = [System.IO.Directory]::GetFileSystemEntries($dir) } catch { return $false }
		foreach ($entry in $entries) {
			if (-not [System.IO.Directory]::Exists($entry)) { return $false }
			$name = [System.IO.Path]::GetFileName($entry)
			if ($name -eq 'bin' -or $name -eq 'obj' -or $name -like '*-obj') { continue }
			# The walk does not follow a link
			if (([System.IO.File]::GetAttributes($entry) -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { return $false }
			$pending.Push($entry)
		}
	}
	return $true
}

# Whether a saved inventory misses an ignored item directly in the root or in the folder of a top target.
function Test-InventoryOutdated {
	param([string]$Source, $Items, $TopTargets)
	$known = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
	foreach ($item in $Items) { $null = $known.Add($item.Path) }
	# The bin folder of a top target is in each inventory, also before its first build
	foreach ($top in $TopTargets) { $null = $known.Add($(if ($top.Rel) { "$($top.Rel)/bin" } else { 'bin' })) }
	$names = [System.Collections.Generic.List[string]]::new()
	$dirs  = @(@('') + @($TopTargets | Where-Object { $_.Rel } | ForEach-Object { $_.Rel }))
	foreach ($dir in $dirs) {
		$full = if ($dir) { Join-Path $Source $dir.Replace('/', [IO.Path]::DirectorySeparatorChar) } else { $Source }
		foreach ($child in @(Get-ChildItem -LiteralPath $full -Force -Name -ErrorAction SilentlyContinue)) {
			if (-not $dir -and $child -eq '.git') { continue }
			$rel = if ($dir) { "$dir/$child" } else { $child }
			if (-not $known.Contains($rel)) { $names.Add($rel) }
		}
	}
	if ($names.Count -eq 0) { return $false }
	# As arguments: PowerShell ends each line of the input of a program with CRLF, and git check-ignore --stdin keeps the
	# CR in the path
	for ($start = 0; $start -lt $names.Count; $start += 200) {
		$chunk = @($names[$start..([Math]::Min($start + 199, $names.Count - 1))])
		$ErrorActionPreference = "Continue"
		$ignored = @(git -C $Source check-ignore -- @chunk 2>$null)
		$ErrorActionPreference = "Stop"
		if ($ignored.Count -gt 0) { return $true }
	}
	return $false
}

# The facts that the rules of the inventory need about a checkout.
function New-InventoryContext {
	param([string]$Source, $Entry, $TopTargets)
	$ErrorActionPreference = "Continue"
	$projects = @(git -C $Source -c core.quotepath=off ls-files -- @($InventoryProjectPatterns) 'package.json' ':(glob)**/package.json' 2>$null)
	$paket    = @(git -C $Source ls-files -- 'paket.dependencies' ':(glob)**/paket.dependencies' 2>$null)
	$ErrorActionPreference = "Stop"
	$comparer = [System.StringComparer]::OrdinalIgnoreCase
	$projectDirs = [System.Collections.Generic.HashSet[string]]::new($comparer)
	$packageJsonDirs = [System.Collections.Generic.HashSet[string]]::new($comparer)
	foreach ($file in $projects) {
		$dir = Get-RelativeParent $file
		$null = $projectDirs.Add($dir)
		if ((Split-Path $file -Leaf) -eq 'package.json') { $null = $packageJsonDirs.Add($dir) }
	}
	$buildXmlDirs = [System.Collections.Generic.HashSet[string]]::new($comparer)
	foreach ($file in Get-TrackedBuildXmlFiles $Source) { $null = $buildXmlDirs.Add((Get-RelativeParent $file)) }
	$topDirs = [System.Collections.Generic.HashSet[string]]::new($comparer)
	foreach ($top in $TopTargets) { $null = $topDirs.Add($top.Rel) }
	# The answers of the user, and the inventory table of the Paths.json entry, which wins
	$overrides = Read-InventoryAnswers $Entry.repo
	if ($Entry.inventory) {
		foreach ($property in $Entry.inventory.PSObject.Properties) { $overrides[$property.Name] = "$($property.Value)" }
	}
	return [pscustomobject]@{
		Source          = $Source
		ProjectDirs     = $projectDirs
		PackageJsonDirs = $packageJsonDirs
		PaketTracked    = $paket.Count -gt 0
		BuildXmlDirs    = $buildXmlDirs
		TopDirs         = $topDirs
		Overrides       = $overrides
		AgentFolders    = @(if ($Entry.agentFolders) { $Entry.agentFolders } else { $InventoryDefaultAgentFolders })
		AgentFiles      = @(if ($Entry.agentFiles) { $Entry.agentFiles } else { $InventoryDefaultAgentFiles })
	}
}

# The action for an item: targetBin (the bin folder of a top target), agent, copy, copyIfNewer, remains, skip, or ask.
# The first rule that agrees with the item gives it. Pump-plan.md has the table.
function Get-InventoryAction {
	param($Item, $Context)
	$path   = $Item.Path
	$name   = Split-Path $path -Leaf
	$parent = Get-RelativeParent $path
	if ($Context.Overrides.ContainsKey($path)) {
		$answer = $Context.Overrides[$path]
		if ($answer -in 'copy', 'skip') { return @($answer, 'your answer') }
	}
	if ($Item.IsDir -and $name -eq 'bin' -and $Context.TopDirs.Contains($parent)) { return @('targetBin', 'the bin folder of a top target') }
	# QuickGetLatest writes the packages of a top target into its package folder (BranchBuildContext.PackagesDirectoryPath)
	if ($Item.IsDir -and $name -eq 'package' -and $Context.TopDirs.Contains($parent)) { return @('skip', 'the package output of a top target') }
	if (($Item.IsDir -and $name -in $Context.AgentFolders) -or (-not $Item.IsDir -and $name -in $Context.AgentFiles)) {
		return @('agent', 'agent instructions')
	}
	if ($Item.IsDir -and $name -in $InventorySkipFolders) { return @('skip', 'temporary or personal content') }
	if (-not $Item.IsDir -and ($InventorySkipFiles | Where-Object { $name -like $_ })) { return @('skip', 'temporary or personal content') }
	if ($Item.IsDir -and $name -eq 'node_modules') {
		if ($Context.PackageJsonDirs.Contains($parent)) { return @('copy', 'the packages of a tracked package.json') }
		return @('remains', 'no tracked package.json next to it')
	}
	if ($Item.IsDir -and $name -in $InventoryPaketFolders) {
		if ($Context.PaketTracked) { return @('copy', 'the packages of Paket') }
		return @('remains', 'the repository has no paket.dependencies')
	}
	if (-not $Item.IsDir -and $name -eq 'BuildFlags.props' -and $Context.BuildXmlDirs.Contains($parent)) {
		return @('copyIfNewer', 'the build flags of a target')
	}
	# The bin and obj folders of a project, at any depth below its folder
	if ($Item.IsDir -and ($name -in 'bin', 'obj' -or $name -like '*-obj')) {
		for ($dir = $parent; ; $dir = Get-RelativeParent $dir) {
			if ($Context.ProjectDirs.Contains($dir)) { return @('skip', 'the output of a project') }
			if ($dir -eq '') { break }
		}
	}
	if ($Item.IsDir) {
		if ($null -eq $Item.Leftover) { $Item.Leftover = Test-InventoryLeftover (Join-Path $Context.Source $path.Replace('/', [IO.Path]::DirectorySeparatorChar)) }
		if ($Item.Leftover) { return @('skip', 'the remains of a deleted project') }
		if ($name -eq 'bin') { return @('ask', 'build output outside the top targets') }
	}
	return @('ask', 'unknown content')
}

# The inventory of a source checkout. A scan that takes more than 2 seconds is saved in the Git folder of the checkout,
# and later calls use it while its key stays the same and no new ignored item appears in the root or in the folder of a
# top target. -Rescan makes a new scan. -NoSave writes nothing, as for -WhatIf.
function Get-CheckoutInventory {
	param([string]$Source, $Entry, [switch]$Rescan, [switch]$NoSave)
	$Source = [System.IO.Path]::TrimEndingDirectorySeparator([System.IO.Path]::GetFullPath($Source))
	$watch  = [System.Diagnostics.Stopwatch]::StartNew()
	$tops   = @(Get-TopTargets $Source)
	$cachePath = Get-InventoryCachePath $Source
	$key    = Get-InventoryKey $Source
	$items  = $null
	$fromCache = $false
	if (-not $Rescan -and (Test-Path -LiteralPath $cachePath)) {
		try { $cache = Get-Content -LiteralPath $cachePath -Raw | ConvertFrom-Json } catch { $cache = $null }
		if ($cache -and $cache.key -eq $key) {
			$items = @($cache.items | ForEach-Object { [pscustomobject]@{ Path = $_.path; IsDir = [bool]$_.dir; Leftover = $_.leftover } })
			if (Test-InventoryOutdated -Source $Source -Items $items -TopTargets $tops) { $items = $null } else { $fromCache = $true }
		}
	}
	if ($null -eq $items) { $items = @(Get-IgnoredContent $Source) }
	$leftoversBefore = @($items | Where-Object { $null -ne $_.Leftover }).Count
	$context = New-InventoryContext -Source $Source -Entry $Entry -TopTargets $tops
	$classified = [System.Collections.Generic.List[object]]::new()
	foreach ($item in $items) {
		$kind, $reason = Get-InventoryAction $item $context
		$classified.Add([pscustomobject]@{ Path = $item.Path; IsDir = $item.IsDir; Kind = $kind; Reason = $reason; Exists = $true })
	}
	# The bin folder of a top target that has none yet: its build can come later
	foreach ($top in $tops) {
		$binRel = if ($top.Rel) { "$($top.Rel)/bin" } else { 'bin' }
		if (-not ($classified | Where-Object { $_.Path -eq $binRel })) {
			$classified.Add([pscustomobject]@{ Path = $binRel; IsDir = $true; Kind = 'targetBin'; Reason = 'the bin folder of a top target'; Exists = $false })
		}
	}
	$seconds = $watch.Elapsed.TotalSeconds
	$leftoversAfter = @($items | Where-Object { $null -ne $_.Leftover }).Count
	# A new scan replaces a saved inventory also when it is fast, such as after -Rescan
	$save = -not $NoSave -and (($fromCache -and $leftoversAfter -ne $leftoversBefore) -or (-not $fromCache -and ($seconds -gt 2 -or (Test-Path -LiteralPath $cachePath))))
	if ($save) {
		$data = [ordered]@{
			key   = $key
			time  = [DateTime]::UtcNow.ToString('o')
			items = @($items | ForEach-Object { [ordered]@{ path = $_.Path; dir = $_.IsDir; leftover = $_.Leftover } })
		}
		$temp = "$cachePath.tmp"
		$data | ConvertTo-Json -Depth 4 -Compress | Set-Content -LiteralPath $temp -Encoding UTF8
		Move-Item -LiteralPath $temp -Destination $cachePath -Force
	}
	return [pscustomobject]@{
		Source     = $Source
		Repo       = $Entry.repo
		TopTargets = $tops
		Items      = @($classified)
		FromCache  = $fromCache
		Seconds    = $seconds
	}
}

# Asks the user about each unknown item, one time: the answer goes into Configuration\Inventory.json. With
# -NoQuestions, the items stay unknown, and pump does not copy them in this run.
function Resolve-InventoryQuestions {
	param($Inventory, [switch]$NoQuestions)
	$asks = @($Inventory.Items | Where-Object { $_.Kind -eq 'ask' })
	if ($asks.Count -eq 0 -or $NoQuestions) { return }
	Write-Host ""
	Write-Host "Git ignores this content of the main copy, and pump does not know if a worktree needs it:" -ForegroundColor Cyan
	foreach ($item in $asks) {
		$what = if ($item.IsDir) { 'folder' } else { 'file' }
		$copy = Confirm-Action "Copy the $what '$($item.Path)' ($($item.Reason)) to the worktrees? No: never copy it."
		$answer = if ($copy) { 'copy' } else { 'skip' }
		Save-InventoryAnswer -Repo $Inventory.Repo -Path $item.Path -Answer $answer
		$item.Kind = $answer
		$item.Reason = 'your answer'
	}
}

# Shows the items of an inventory that pump copies or reports, and the number of the others.
function Show-InventoryReport {
	param($Inventory)
	$source = if ($Inventory.FromCache) { 'saved inventory' } else { "scan of $([Math]::Round($Inventory.Seconds, 1)) s" }
	Write-Host "Untracked content of $($Inventory.Source) ($source):" -ForegroundColor Cyan
	foreach ($item in @($Inventory.Items | Where-Object { $_.Kind -in 'copy', 'copyIfNewer' })) {
		$when = if ($item.Kind -eq 'copyIfNewer') { 'copy when newer' } else { 'copy' }
		Write-Host "  $when  $($item.Path)  ($($item.Reason))"
	}
	$agents = @($Inventory.Items | Where-Object { $_.Kind -eq 'agent' })
	if ($agents.Count -gt 0) { Write-Host "  copy when newer  $($agents.Count) agent instruction items" }
	foreach ($item in @($Inventory.Items | Where-Object { $_.Kind -eq 'ask' })) {
		Write-Host "  unknown  $($item.Path)  ($($item.Reason))" -ForegroundColor Yellow
	}
	foreach ($item in @($Inventory.Items | Where-Object { $_.Kind -eq 'remains' })) {
		Write-Host "  not copied  $($item.Path)  (remains of a package tool: $($item.Reason))" -ForegroundColor DarkGray
	}
	$skipped = @($Inventory.Items | Where-Object { $_.Kind -eq 'skip' })
	if ($skipped.Count -gt 0) {
		$reasons = ($skipped | Group-Object Reason | Sort-Object Count -Descending | ForEach-Object { "$($_.Count) $($_.Name)" }) -join ', '
		Write-Host "  not copied  $($skipped.Count) items: $reasons" -ForegroundColor DarkGray
	}
}

# The files whose content must be the same in the source and in a checkout before the packages of a folder go there:
# the files of the package tool that selected them. Relative paths with "/".
function Get-InventoryPackageFiles {
	param($Item)
	$name   = Split-Path $Item.Path -Leaf
	$parent = Get-RelativeParent $Item.Path
	$prefix = if ($parent) { "$parent/" } else { '' }
	if ($name -eq 'node_modules') { return @("${prefix}package.json", "${prefix}package-lock.json", "${prefix}npm-shrinkwrap.json", "${prefix}yarn.lock", "${prefix}pnpm-lock.yaml") }
	if ($name -in $InventoryPaketFolders) { return @('paket.dependencies', 'paket.lock') }
	return @()
}

# Whether a file has the same content in two checkouts, or is missing in both.
function Test-SameFileContent {
	param([string]$Left, [string]$Right)
	$leftExists = Test-Path -LiteralPath $Left -PathType Leaf
	$rightExists = Test-Path -LiteralPath $Right -PathType Leaf
	if ($leftExists -ne $rightExists) { return $false }
	if (-not $leftExists) { return $true }
	return (Get-FileHash -LiteralPath $Left -Algorithm SHA256).Hash -eq (Get-FileHash -LiteralPath $Right -Algorithm SHA256).Hash
}

# Copies the items of an inventory with the actions copy, copyIfNewer, and agent (for agent folders below the root) to
# a checkout. No item replaces a file that the branch of the checkout tracks, goes into a link, or goes into a folder
# that the branch does not have. The packages of a folder, such as node_modules, go to the checkout only when the files
# of their package tool are the same there: a branch that changes them needs its own restore.
function Copy-InventoryContent {
	param($Inventory, [string]$Root)
	$copied = 0
	foreach ($item in @($Inventory.Items | Where-Object { $_.Kind -in 'copy', 'copyIfNewer' -or ($_.Kind -eq 'agent' -and $_.IsDir -and $_.Path.Contains('/')) })) {
		$from = Join-Path $Inventory.Source $item.Path.Replace('/', [IO.Path]::DirectorySeparatorChar)
		$to   = Join-Path $Root $item.Path.Replace('/', [IO.Path]::DirectorySeparatorChar)
		$fromItem = Get-Item -LiteralPath $from -Force -ErrorAction SilentlyContinue
		if (-not $fromItem) { continue }
		if (-not (Test-Path -LiteralPath (Split-Path $to -Parent) -PathType Container)) { continue }
		$toItem = Get-Item -LiteralPath $to -Force -ErrorAction SilentlyContinue
		if ($toItem -and $toItem.LinkType) {
			Write-Host "Not copied: $($item.Path) is a link in the worktree." -ForegroundColor Yellow
			continue
		}
		$ErrorActionPreference = "Continue"
		$tracked = @(git -C $Root -c core.quotepath=off ls-files -- ":(literal)$($item.Path)" 2>$null | Select-Object -First 1)
		$ErrorActionPreference = "Stop"
		if ($tracked.Count -gt 0) {
			Write-Host "Not copied: the branch tracks content of $($item.Path)." -ForegroundColor Yellow
			continue
		}
		$different = @(Get-InventoryPackageFiles $item | Where-Object {
			-not (Test-SameFileContent (Join-Path $Inventory.Source $_.Replace('/', [IO.Path]::DirectorySeparatorChar)) (Join-Path $Root $_.Replace('/', [IO.Path]::DirectorySeparatorChar)))
		} | Select-Object -First 1)
		if ($different.Count -gt 0) {
			Write-Host "Not copied: $($item.Path), because the branch changes $($different[0]). Restore its packages in the worktree." -ForegroundColor Yellow
			continue
		}
		if ($item.IsDir) {
			Write-Host "Copying $($item.Path)..." -ForegroundColor Cyan
			# A newer file of the worktree stays: the user can change it there. The packages of a package tool come from the
			# source, whose package files are the same (Get-InventoryPackageFiles)
			$options = if ($item.Kind -eq 'agent') { @('/NJS', '/XO', '/XD', 'worktrees', '/XF', '*.lock') }
				elseif (@(Get-InventoryPackageFiles $item).Count -gt 0) { @('/NJS') }
				else { @('/NJS', '/XO') }
			Invoke-BaselineCopy $from $to -Options $options
			$copied++
			continue
		}
		if ($toItem -and $toItem.LastWriteTimeUtc -ge $fromItem.LastWriteTimeUtc) { continue }
		Copy-Item -LiteralPath $from -Destination $to -Force
		$copied++
	}
	if ($copied) { Write-Host "Copied $copied items of the untracked content." -ForegroundColor DarkGray }
}
