# Build targets of a checkout: the folders with a Build.xml file, the top targets, the bin folders of QuickGetLatest,
# the same-repository dependencies, and the build marks of the bin folders. build2 writes the marks; pump, CWPump,
# create, and branches read them. C:\git\WiseTechGlobal\.Baselines\Pump-plan.md has the design.

# Whether a path is the folder itself or lies inside it. A bare prefix check would put CargoWise.Customs inside
# CargoWise.
function Test-PathUnder([string]$Path, [string]$Dir) {
	$Dir = $Dir.TrimEnd('\', '/')
	return $Path.Equals($Dir, [System.StringComparison]::OrdinalIgnoreCase) -or
		$Path.StartsWith($Dir + [IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)
}

# The root folder of the git repository that holds a folder, as QuickGetLatest finds it: the nearest folder with a
# .git entry
function Find-GitRoot([string]$Dir) {
	for ($current = $Dir; $current; $current = Split-Path $current -Parent) {
		if (Test-Path -LiteralPath (Join-Path $current '.git')) { return $current }
	}
	return $null
}

# The name of the named mutex through which build2 builds a checkout one run at a time: Global, also for the runs of
# other sessions, such as SSH, with a hash of the root folder of the checkout in lower case.
function Get-CheckoutBuildMutexName([string]$Root) {
	$key = [System.Text.Encoding]::UTF8.GetBytes([System.IO.Path]::TrimEndingDirectorySeparator($Root).ToLowerInvariant())
	"Global\build2-$([Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData($key)).Substring(0, 32))"
}

# Whether a build2 run builds the checkout now, or waits for it: a named mutex exists only while a process holds it open.
# A denied access means that a run of another user, or an elevated run, has it.
function Test-CheckoutBuilding([string]$Root) {
	$mutex = $null
	try {
		if (-not [System.Threading.Mutex]::TryOpenExisting((Get-CheckoutBuildMutexName $Root), [ref]$mutex)) { return $false }
		$mutex.Dispose()
		return $true
	} catch [System.UnauthorizedAccessException] {
		return $true
	}
}

# The repository as QuickGetLatest sees it (GitRepositoryInfo.GetRepositoryUrlAndPath): the URL of its first remote by
# name, which GitHub URLs turn into https://github.com/<owner>/<name>, and whether its target paths start with "/", as
# they do outside GitHub. build.ps1 has a copy: keep the two in step.
function Get-RepositoryInfo([string]$Root) {
	if ($null -eq $script:TargetRepositoryInfos) { $script:TargetRepositoryInfos = @{} }
	if (-not $script:TargetRepositoryInfos.ContainsKey($Root)) {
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
		$script:TargetRepositoryInfos[$Root] = $info
	}
	return $script:TargetRepositoryInfos[$Root]
}

# The dependencies of a Build.xml file, with the copy items of each. Local: QuickGetLatest can take the dependency from
# a target of the checkout in $Root. It finds the local build by the URL, in any case, and by the Path as written
# (QGLBuildContext.FindBranchContext), so a dependency with another form of either comes from DAT. Dir and BuildXml are
# set only for a local dependency.
function Get-BuildXmlDependencies {
	param([string]$File, [string]$Root)
	$info = Get-RepositoryInfo $Root
	# A missing or broken Build.xml is QuickGetLatest's to report
	try { $xml = [xml](Get-Content -LiteralPath $File -Raw) } catch { return }
	foreach ($node in $xml.SelectNodes("/*[local-name()='Build']/*[local-name()='Dependencies']/*[local-name()='Dependency']")) {
		$repository = $node.GetAttribute('Repository')
		$path       = $node.GetAttribute('Path')
		$copies     = @(foreach ($copy in $node.SelectNodes("*[local-name()='Copy']")) {
			[pscustomobject]@{
				Source         = $copy.GetAttribute('Source')
				Target         = if ($copy.HasAttribute('Target')) { $copy.GetAttribute('Target') } else { $null }
				Configurations = @($copy.GetAttribute('Configurations') -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
			}
		})
		$dependency = [pscustomobject]@{ Repository = $repository; Path = $path; Local = $false; Dir = $null; BuildXml = $null; Copies = $copies }
		if ($info -and -not $path.EndsWith('*') -and $repository.Equals($info.Url, [System.StringComparison]::OrdinalIgnoreCase)) {
			# Without a trailing separator, as QuickGetLatest gets the folder of a -GitTarget
			$dependencyDir = [System.IO.Path]::TrimEndingDirectorySeparator(
				[System.IO.Path]::GetFullPath([System.IO.Path]::Combine($Root, $path.TrimStart('/').Replace('/', [IO.Path]::DirectorySeparatorChar))))
			$buildXml      = Join-Path $dependencyDir 'Build.xml'
			if ((Test-PathUnder $dependencyDir $Root) -and (Test-Path -LiteralPath $buildXml)) {
				# The target path that QuickGetLatest gives the folder (BranchBuildContext.FindGitRepositoryLocation)
				$targetPath = $dependencyDir.Substring($Root.TrimEnd('\', '/').Length).TrimStart('\').Replace('\', '/')
				if ($info.LeadingSlash) { $targetPath = "/$targetPath" }
				if ($path.Equals($targetPath, [System.StringComparison]::OrdinalIgnoreCase)) {
					$dependency.Local    = $true
					$dependency.Dir      = $dependencyDir
					$dependency.BuildXml = $buildXml
				}
			}
		}
		$dependency
	}
}

# The same-repository dependencies of a Build.xml that QuickGetLatest can take from a local build, as absolute
# Build.xml paths. QuickGetLatest resolves the paths of a repository in the first target of it that it meets.
function Get-SameRepositoryDependencies([string]$File) {
	if ($null -eq $script:TargetRepositoryRoots) { $script:TargetRepositoryRoots = @{} }
	$root = Find-GitRoot (Split-Path $File -Parent)
	$info = if ($root) { Get-RepositoryInfo $root }
	if (-not $info) { return }
	if (-not $script:TargetRepositoryRoots.ContainsKey($info.Url)) { $script:TargetRepositoryRoots[$info.Url] = $root }
	Get-BuildXmlDependencies -File $File -Root $script:TargetRepositoryRoots[$info.Url] |
		Where-Object { $_.Local } | ForEach-Object { $_.BuildXml }
}

# The bin folder that QuickGetLatest gives a target (BranchBuildContext.BinariesDirectoryPath): that of the topmost
# folder above it that has a Build.xml, up to the root of the drive, or else its own (SubmoduleAncestors.GetRootTargetPath)
function Get-BinFolder([string]$File) {
	$dir = Split-Path $File -Parent
	$top = $dir
	for ($current = Split-Path $dir -Parent; $current; $current = Split-Path $current -Parent) {
		if (Test-Path -LiteralPath (Join-Path $current 'Build.xml') -PathType Leaf) { $top = $current }
	}
	return Join-Path $top 'bin'
}

# The Build.xml files that the Git index of a checkout has, as paths relative to its root with "/". The list stays in
# a cache: after a change of the index, such as a merge, call Reset-TargetCaches.
function Get-TrackedBuildXmlFiles {
	param([string]$Root)
	if ($null -eq $script:TrackedBuildXmlCache) { $script:TrackedBuildXmlCache = @{} }
	$Root = [System.IO.Path]::TrimEndingDirectorySeparator([System.IO.Path]::GetFullPath($Root))
	if ($script:TrackedBuildXmlCache.ContainsKey($Root)) { return $script:TrackedBuildXmlCache[$Root] }
	$ErrorActionPreference = "Continue"
	$files = @(git -C $Root -c core.quotepath=off ls-files -- ':(icase)Build.xml' ':(icase,glob)**/Build.xml' 2>$null)
	$listExit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"
	if ($listExit -ne 0) { throw "Cannot list the Build.xml files of '$Root'." }
	$script:TrackedBuildXmlCache[$Root] = @($files | Where-Object { $_ })
	return $script:TrackedBuildXmlCache[$Root]
}

# Clears the caches of the Build.xml lists and the dependencies of the top targets.
function Reset-TargetCaches {
	$script:TrackedBuildXmlCache     = @{}
	$script:TopTargetDependencyCache = @{}
}

# The folder of a path relative to a root with "/": '' for a file in the root.
function Get-RelativeParent([string]$Rel) {
	$index = $Rel.LastIndexOf('/')
	if ($index -lt 0) { return '' }
	return $Rel.Substring(0, $index)
}

# Whether $Rel is the folder $Dir or lies inside it. Both are relative to one root with "/"; '' is the root.
function Test-RelUnder([string]$Rel, [string]$Dir) {
	if ($Dir -eq '') { return $true }
	return $Rel.Equals($Dir, [System.StringComparison]::OrdinalIgnoreCase) -or
		$Rel.StartsWith("$Dir/", [System.StringComparison]::OrdinalIgnoreCase)
}

# The top targets of a checkout: each folder with a tracked Build.xml file that has no such folder above it in the
# repository. QuickGetLatest puts the output of a target and of its submodules into the bin folder of its top target.
# Rel is the folder relative to the root with "/", or '' for the root.
function Get-TopTargets {
	param([string]$Root)
	$Root  = [System.IO.Path]::TrimEndingDirectorySeparator([System.IO.Path]::GetFullPath($Root))
	$files = Get-TrackedBuildXmlFiles $Root
	$dirs  = @($files | ForEach-Object { Get-RelativeParent $_ } | Sort-Object -Unique)
	foreach ($dir in $dirs) {
		$above = $dirs | Where-Object { $_ -ne $dir -and (Test-RelUnder $dir $_) } | Select-Object -First 1
		if ($null -ne $above) { continue }
		$file = $files | Where-Object { (Get-RelativeParent $_) -eq $dir } | Select-Object -First 1
		$full = if ($dir) { Join-Path $Root $dir.Replace('/', [IO.Path]::DirectorySeparatorChar) } else { $Root }
		[pscustomobject]@{
			Rel      = $dir
			Dir      = $full
			BuildXml = Join-Path $Root $file.Replace('/', [IO.Path]::DirectorySeparatorChar)
			BinDir   = Join-Path $full 'bin'
			Label    = if ($dir) { $dir } else { '(root)' }
		}
	}
}

# The top target that holds a path relative to the root with "/", or $null.
function Get-TopTargetOf {
	param([string]$Rel, $TopTargets)
	foreach ($top in $TopTargets) {
		if (Test-RelUnder $Rel $top.Rel) { return $top }
	}
	return $null
}

# The build configuration that QuickGetLatest uses without -Configuration (BuildContextFactory.EnsureBranchBuildConfigurations):
# DEBUG, the default of its command line, when the Build.xml file has it, or else the publishable configuration, or else
# the first one. The result has the spelling of the Build.xml file.
function Get-DefaultBuildConfiguration {
	param([string]$BuildXml)
	try { $xml = [xml](Get-Content -LiteralPath $BuildXml -Raw) } catch { return $null }
	$nodes = @($xml.SelectNodes("/*[local-name()='Build']/*[local-name()='BuildConfigurations']/*[local-name()='Configuration']"))
	# Without BuildConfigurations, QuickGetLatest has DEBUG and RELEASE (BuildXmlFile), and builds DEBUG
	if ($nodes.Count -eq 0) { return 'DEBUG' }
	# QuickGetLatest then keeps the spelling of its command line, DEBUG (BuildContextFactory.EnsureBranchBuildConfigurations)
	if ($nodes | Where-Object { $_.InnerText.Trim() -eq 'DEBUG' } | Select-Object -First 1) { return 'DEBUG' }
	$publishable = @($nodes | Where-Object { $_.GetAttribute('Publishable') -eq 'true' })
	if ($publishable.Count -ge 1) { return $publishable[0].InnerText.Trim() }
	return $nodes[0].InnerText.Trim()
}

# ---- Build marks ----
# target-builds.json in the Git folder of a checkout records, for each top target, the build that its bin folder holds:
# { "schema": 1, "targets": { "<Rel or .>": { "commit", "configuration", "dirty", "time", "origin", "source" } } }.
# origin is "build2" for a build in the checkout, and "copy" for a bin folder that pump copied from a source checkout.

function Get-TargetBuildsPath {
	param([string]$Root)
	return Join-Path (Get-CheckoutGitDir $Root) 'target-builds.json'
}

function ConvertTo-TargetKey([string]$Rel) {
	if ($Rel) { return $Rel }
	return '.'
}

# The build records of a checkout, as a hashtable that ignores the letter case of the keys.
function Read-TargetBuilds {
	param([string]$Root)
	$records = @{}
	$file = Get-TargetBuildsPath $Root
	if (-not (Test-Path -LiteralPath $file)) { return $records }
	try {
		$data = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable
	} catch {
		Write-Host "Cannot read '$file': $($_.Exception.Message). The build marks of the checkout are lost." -ForegroundColor Yellow
		return $records
	}
	if ($data -and $data['targets'] -is [System.Collections.IDictionary]) {
		foreach ($key in $data['targets'].Keys) { $records[$key] = $data['targets'][$key] }
	}
	return $records
}

# Changes the build records of a checkout: $Set gives new records by Rel, and $Remove the Rels to delete.
function Update-TargetBuilds {
	param([string]$Root, [hashtable]$Set = @{}, [string[]]$Remove = @())
	$records = Read-TargetBuilds $Root
	foreach ($rel in $Remove) { $records.Remove((ConvertTo-TargetKey $rel)) }
	foreach ($rel in $Set.Keys) { $records[(ConvertTo-TargetKey $rel)] = $Set[$rel] }
	$ordered = [ordered]@{}
	foreach ($key in @($records.Keys | Sort-Object)) { $ordered[$key] = $records[$key] }
	$file = Get-TargetBuildsPath $Root
	$temp = "$file.tmp"
	[ordered]@{ schema = 1; targets = $ordered } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $temp -Encoding UTF8
	Move-Item -LiteralPath $temp -Destination $file -Force
}

# The record of one top target, or $null.
function Get-TargetBuildRecord {
	param([hashtable]$Records, [string]$Rel)
	$key = ConvertTo-TargetKey $Rel
	if ($Records.ContainsKey($key)) { return $Records[$key] }
	return $null
}

# Whether two records describe the same build.
function Test-SameTargetBuild {
	param($Left, $Right)
	if (-not $Left -or -not $Right) { return $false }
	return $Left['commit'] -eq $Right['commit'] -and $Left['configuration'] -eq $Right['configuration'] -and
		$Left['time'] -eq $Right['time']
}

# The build files that MSBuild and the .NET SDK find in the folders above a project.
$TargetBuildFileNames = @('Directory.Build.props', 'Directory.Build.targets', 'Directory.Packages.props', 'global.json', 'nuget.config')

# The top targets that a top target depends on in the same repository, and those that they depend on, with the top
# target itself first. The dependencies of each Build.xml file in the folder of a top target count: its submodules
# share its bin folder.
function Get-TargetDependencyClosure {
	param([string]$Root, $Target, $TopTargets)
	$closure = [System.Collections.Generic.List[object]]::new()
	$seen    = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
	$pending = [System.Collections.Generic.Queue[object]]::new()
	$pending.Enqueue($Target)
	while ($pending.Count -gt 0) {
		$top = $pending.Dequeue()
		if (-not $seen.Add($top.Rel)) { continue }
		$closure.Add($top)
		foreach ($dependency in Get-TopTargetDependencies -Root $Root -Target $top -TopTargets $TopTargets) {
			if (-not $seen.Contains($dependency.Rel)) { $pending.Enqueue($dependency) }
		}
	}
	return @($closure)
}

# The top targets that the Build.xml files in the folder of a top target depend on, apart from the top target itself.
function Get-TopTargetDependencies {
	param([string]$Root, $Target, $TopTargets)
	if ($null -eq $script:TopTargetDependencyCache) { $script:TopTargetDependencyCache = @{} }
	$cacheKey = "$Root|$($Target.Rel)"
	if ($script:TopTargetDependencyCache.ContainsKey($cacheKey)) { return $script:TopTargetDependencyCache[$cacheKey] }
	$result = [System.Collections.Generic.List[object]]::new()
	foreach ($file in Get-TrackedBuildXmlFiles $Root | Where-Object { Test-RelUnder (Get-RelativeParent $_) $Target.Rel }) {
		foreach ($dependency in Get-BuildXmlDependencies -File (Join-Path $Root $file.Replace('/', [IO.Path]::DirectorySeparatorChar)) -Root $Root) {
			if (-not $dependency.Local) { continue }
			$rel = [System.IO.Path]::GetRelativePath($Root, $dependency.Dir).Replace('\', '/')
			if ($rel -eq '.') { $rel = '' }
			$top = Get-TopTargetOf $rel $TopTargets
			if ($top -and $top.Rel -ne $Target.Rel -and -not ($result | Where-Object { $_.Rel -eq $top.Rel })) { $result.Add($top) }
		}
	}
	$script:TopTargetDependencyCache[$cacheKey] = @($result)
	return @($result)
}

# The inputs of the bin folder of a top target, as paths relative to the root with "/": its folder, the folders of the
# top targets that it depends on, and the build files of the folders above them. '' stands for the whole repository.
function Get-TargetInputs {
	param([string]$Root, $Target, $TopTargets)
	if ($Target.Rel -eq '') { return @('') }
	$inputs = [System.Collections.Generic.List[string]]::new()
	foreach ($top in Get-TargetDependencyClosure -Root $Root -Target $Target -TopTargets $TopTargets) {
		if ($top.Rel -eq '') { return @('') }
		if ($inputs -notcontains $top.Rel) { $inputs.Add($top.Rel) }
		$parts = $top.Rel -split '/'
		for ($depth = 0; $depth -lt $parts.Count; $depth++) {
			$folder = ($parts[0..($depth - 1)] -join '/')
			if ($depth -eq 0) { $folder = '' }
			foreach ($name in $TargetBuildFileNames) {
				$file = if ($folder) { "$folder/$name" } else { $name }
				if ($inputs -notcontains $file) { $inputs.Add($file) }
			}
		}
	}
	return @($inputs)
}

# Git pathspecs for inputs: each one literal and in any letter case.
function ConvertTo-InputPathspecs([string[]]$Inputs) {
	if ($Inputs -contains '') { return @('.') }
	return @($Inputs | ForEach-Object { ":(literal,icase)$_" })
}

# Whether the bin folder of a top target in a source checkout holds a build that a worktree at $ReadyCommit can use.
# Returns the inputs and $null as the reason when the build is valid, or the reason when it is not.
function Get-TargetBuildState {
	param([string]$Root, $Target, $TopTargets, [string]$ReadyCommit, $Record, [string[]]$DirtyFiles = @())
	$inputs = Get-TargetInputs -Root $Root -Target $Target -TopTargets $TopTargets
	$reason = $null
	if (-not $Record) {
		$reason = 'no build mark'
	} elseif ($Record['dirty']) {
		$reason = 'built with uncommitted changes'
	} elseif (-not (Test-Path -LiteralPath $Target.BinDir -PathType Container)) {
		$reason = 'no bin folder'
	} else {
		$commit = "$($Record['commit'])"
		$ErrorActionPreference = "Continue"
		git -C $Root cat-file -e "$commit^{commit}" 2>$null
		$known = $LASTEXITCODE -eq 0
		if ($known) {
			git -C $Root diff --quiet $commit $ReadyCommit -- @(ConvertTo-InputPathspecs $inputs) 2>$null
			$diffExit = $LASTEXITCODE
		}
		$ErrorActionPreference = "Stop"
		if (-not $known) {
			$reason = "the commit $(Get-BaselineShort $commit) of the build is unknown"
		} elseif ($diffExit -eq 1) {
			$reason = "the inputs changed after $(Get-BaselineShort $commit)"
		} elseif ($diffExit -ne 0) {
			$reason = "git cannot compare $(Get-BaselineShort $commit) with $(Get-BaselineShort $ReadyCommit)"
		} else {
			# '' stands for the whole repository: Where-Object would take it as false
			$dirty = $null
			foreach ($file in $DirtyFiles) {
				foreach ($inputPath in @($inputs)) {
					if (Test-RelUnder $file $inputPath) { $dirty = $file; break }
				}
				if ($dirty) { break }
			}
			if ($dirty) { $reason = "uncommitted changes in the inputs, such as $dirty" }
			else {
				# dotnet build, Visual Studio, or the QGL GUI change a bin folder and leave the mark as it was; a clean
				# deletes files
				$bin = Measure-BinFolder -Path $Target.BinDir -Time (Get-TargetBuildTime $Record)
				if ($bin.Newer) { $reason = "a build changed the bin folder after the build mark, such as $($bin.Newer)" }
				elseif ($null -ne $Record['files'] -and $bin.Count -lt [int]$Record['files']) { $reason = "the bin folder has fewer files than at the build mark" }
			}
		}
	}
	return [pscustomobject]@{ Target = $Target; Record = $Record; Inputs = $inputs; Valid = -not $reason; Reason = $reason }
}

# A time of a build mark as UTC, or $null: "time" (the build), or "copied" (the copy into a worktree). ConvertFrom-Json
# can give it as a DateTime.
function Get-TargetBuildTime {
	param($Record, [string]$Key = 'time')
	if (-not $Record) { return $null }
	$value = $Record[$Key]
	if ($null -eq $value) { return $null }
	if ($value -is [DateTime]) { return $value.ToUniversalTime() }
	$time = [DateTime]::MinValue
	if ([DateTime]::TryParse("$value", [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind, [ref]$time)) {
		return $time.ToUniversalTime()
	}
	return $null
}

# The number of files in a folder and below it, and the first file whose last write time is later than $Time (relative
# to $Path), or $null as Newer.
function Measure-BinFolder {
	param([string]$Path, $Time)
	$options = [System.IO.EnumerationOptions]::new()
	$options.RecurseSubdirectories = $true
	$options.IgnoreInaccessible = $true
	$options.AttributesToSkip = [System.IO.FileAttributes]::ReparsePoint
	$limit = if ($Time) { $Time.AddSeconds(2) } else { $null }
	$count = 0
	$newer = $null
	try {
		foreach ($file in [System.IO.DirectoryInfo]::new($Path).EnumerateFiles('*', $options)) {
			$count++
			if (-not $newer -and $limit -and $file.LastWriteTimeUtc -gt $limit) { $newer = [System.IO.Path]::GetRelativePath($Path, $file.FullName) }
		}
	} catch [System.IO.DirectoryNotFoundException] { }
	return [pscustomobject]@{ Count = $count; Newer = $newer }
}

# Whether the bin folder of a top target in a worktree has a current build of the worktree itself: a build2 mark
# without uncommitted inputs, at a commit with the same inputs as HEAD (the dependencies of the target are inputs too),
# no uncommitted inputs now, no later file in the bin folder, and no deleted file. pump then keeps the bin folder, and
# the plan has no steps for its top target.
# Before the merge of the ready commit, as for pump -WhatIf, -ReadyCommit adds the changes that the merge brings.
function Test-WorktreeOwnBuild {
	param([string]$Root, $Target, $TopTargets, $Record, [string]$ReadyCommit)
	if (-not $Record -or $Record['origin'] -ne 'build2') { return $false }
	# A build with uncommitted inputs counts while those changes stay the same (dirtyHash of the mark)
	if ($Record['dirty'] -and -not $Record['dirtyHash']) { return $false }
	$bin = if ($Target.Rel) { Join-Path $Root (Join-Path $Target.Rel.Replace('/', [IO.Path]::DirectorySeparatorChar) 'bin') } else { Join-Path $Root 'bin' }
	if (-not (Test-Path -LiteralPath $bin -PathType Container)) { return $false }
	$commit = "$($Record['commit'])"
	$inputs = Get-TargetInputs -Root $Root -Target $Target -TopTargets $TopTargets
	$pathspecs = @(ConvertTo-InputPathspecs $inputs)
	$ErrorActionPreference = "Continue"
	git -C $Root diff --quiet $commit HEAD -- @pathspecs 2>$null
	$same = $LASTEXITCODE -eq 0
	if ($same -and $ReadyCommit) {
		git -C $Root merge-base --is-ancestor $ReadyCommit HEAD 2>$null
		if ($LASTEXITCODE -ne 0) {
			$base = "$(git -C $Root merge-base HEAD $ReadyCommit 2>$null)".Trim()
			if ($base) { git -C $Root diff --quiet $base $ReadyCommit -- @pathspecs 2>$null; $same = $LASTEXITCODE -eq 0 } else { $same = $false }
		}
	}
	$ErrorActionPreference = "Stop"
	if (-not $same) { return $false }
	$changes = @(Get-InputChanges -Root $Root -Inputs $inputs)
	if ($Record['dirty']) {
		if ((Get-InputChangesHash -Root $Root -Changes $changes) -ne "$($Record['dirtyHash'])") { return $false }
	} elseif ($changes.Count -gt 0) {
		return $false
	}
	$state = Measure-BinFolder -Path $bin -Time (Get-TargetBuildTime $Record)
	if ($state.Newer) { return $false }
	if ($null -ne $Record['files'] -and $state.Count -lt [int]$Record['files']) { return $false }
	return $true
}

# A hash of uncommitted changes (lines of Get-InputChanges): the paths and the content of their files in the worktree,
# or that a file is missing. The index does not count: a build reads the files, so git add changes nothing.
function Get-InputChangesHash {
	param([string]$Root, [string[]]$Changes)
	$hash = [System.Security.Cryptography.IncrementalHash]::CreateHash([System.Security.Cryptography.HashAlgorithmName]::SHA256)
	$paths = @($Changes | Where-Object { $_.Length -ge 4 } | ForEach-Object { ($_.Substring(3).Trim('"') -split ' -> ')[-1] } | Sort-Object -Unique)
	foreach ($path in $paths) {
		$hash.AppendData([System.Text.Encoding]::UTF8.GetBytes("$path`n"))
		$file = Join-Path $Root $path.Replace('/', [IO.Path]::DirectorySeparatorChar)
		if (Test-Path -LiteralPath $file -PathType Leaf) { $hash.AppendData([System.IO.File]::ReadAllBytes($file)) }
		else { $hash.AppendData([System.Text.Encoding]::UTF8.GetBytes("missing`n")) }
	}
	return [Convert]::ToHexString($hash.GetHashAndReset())
}

# The path, relative to $Path, of a file in a folder or below it whose last write time is later than $Time, or $null.
# Without a time, the first file. Copies keep the times of their sources; a build writes new times.
function Find-FileWrittenAfter {
	param([string]$Path, $Time)
	$options = [System.IO.EnumerationOptions]::new()
	$options.RecurseSubdirectories = $true
	$options.IgnoreInaccessible = $true
	$options.AttributesToSkip = [System.IO.FileAttributes]::ReparsePoint
	# The times of the file system and of the mark can differ a little
	$limit = if ($Time) { $Time.AddSeconds(2) } else { $null }
	try {
		foreach ($file in [System.IO.DirectoryInfo]::new($Path).EnumerateFiles('*', $options)) {
			if (-not $limit -or $file.LastWriteTimeUtc -gt $limit) { return [System.IO.Path]::GetRelativePath($Path, $file.FullName) }
		}
	} catch [System.IO.DirectoryNotFoundException] { }
	return $null
}

# The bytes of a file of a commit (HEAD by default), or $null.
function Get-GitHeadBytes {
	param([string]$Root, [string]$Rel, [string]$Rev = 'HEAD')
	$info = [System.Diagnostics.ProcessStartInfo]::new('git')
	foreach ($argument in @('-C', $Root, 'cat-file', 'blob', "${Rev}:$Rel")) { $info.ArgumentList.Add($argument) }
	$info.RedirectStandardOutput = $true
	$info.RedirectStandardError = $true
	$info.UseShellExecute = $false
	$process = [System.Diagnostics.Process]::Start($info)
	$null = $process.StandardError.ReadToEndAsync()
	$stream = [System.IO.MemoryStream]::new()
	$process.StandardOutput.BaseStream.CopyTo($stream)
	$process.WaitForExit()
	if ($process.ExitCode -ne 0) { return $null }
	return , $stream.ToArray()
}

# The bytes of a text without a UTF-8 BOM and without CR. A file with a NUL byte is not a text and keeps its bytes.
function ConvertTo-ComparableBytes {
	param([byte[]]$Bytes)
	if ([System.Array]::IndexOf($Bytes, [byte]0) -ge 0) { return , $Bytes }
	$start = if ($Bytes.Length -ge 3 -and $Bytes[0] -eq 0xEF -and $Bytes[1] -eq 0xBB -and $Bytes[2] -eq 0xBF) { 3 } else { 0 }
	# Latin-1 maps each byte to one char, so the round trip keeps all other bytes
	$latin1 = [System.Text.Encoding]::Latin1
	return , $latin1.GetBytes($latin1.GetString($Bytes, $start, $Bytes.Length - $start).Replace("`r", ''))
}

# The lines of `git status --porcelain` for the uncommitted changes in inputs. A modified file whose content differs
# from HEAD only in a UTF-8 BOM or in line ends does not count: a build can write such a file, as xsd.exe writes
# Build.cs of DevTools Definitions.
function Get-InputChanges {
	param([string]$Root, [string[]]$Inputs)
	$ErrorActionPreference = "Continue"
	$lines = @(git -C $Root -c core.quotepath=off status --porcelain --untracked-files=all -- @(ConvertTo-InputPathspecs $Inputs) 2>$null)
	$ErrorActionPreference = "Stop"
	foreach ($line in $lines) {
		if ($line.Length -lt 4) { continue }
		$status = $line.Substring(0, 2)
		$path = $line.Substring(3).Trim('"')
		if ($status -in ' M', 'M ', 'MM' -and (Test-SameTextContent -Root $Root -Rel $path -Rev 'HEAD')) { continue }
		$line
	}
}

# Whether a file of the worktree has the content of a commit, apart from a UTF-8 BOM and line ends.
function Test-SameTextContent {
	param([string]$Root, [string]$Rel, [string]$Rev)
	$file = Join-Path $Root $Rel.Replace('/', [IO.Path]::DirectorySeparatorChar)
	if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { return $false }
	$blob = Get-GitHeadBytes -Root $Root -Rel $Rel -Rev $Rev
	if ($null -eq $blob) { return $false }
	$left = ConvertTo-ComparableBytes $blob
	$right = ConvertTo-ComparableBytes ([System.IO.File]::ReadAllBytes($file))
	return [System.Linq.Enumerable]::SequenceEqual($left, $right)
}

# Whether a Build.xml of a run, or a Build.xml below one, has a BuildDefinitions element. Then QuickGetLatest runs
# all steps in Build mode (BuildStepCalculator.GetStepsToBeExecuted, QGLBuildContext.HasBuildDefinitions). Without one,
# it runs only the steps of the files that Git shows as changed, and the steps without output: a commit that a pull
# brought does not count.
function Test-RunHasBuildDefinitions {
	param([string[]]$RunFiles)
	foreach ($file in $RunFiles) {
		# The branches that QuickGetLatest loads for the target: its Build.xml and the submodules that it declares
		foreach ($buildXml in Get-TargetBuildXmlFiles $file) {
			try { $xml = [xml](Get-Content -LiteralPath $buildXml -Raw) } catch { continue }
			if ($xml.SelectSingleNode("/*[local-name()='Build']/*[local-name()='BuildDefinitions']")) { return $true }
		}
	}
	return $false
}

# The commit, the uncommitted changes, and for a run without build definitions the state of the bin folder of each top
# target of a run at its -Clear call, by "<root>|<Rel>".
$script:RunTargetStatesBefore = @{}

# Writes the build marks of a build2 run in each checkout of its targets. Before the run, -Clear removes the marks of
# the top targets whose bin folders the run changes. After a successful run in Build or FullBuild mode, the marks of
# the top targets of the run record the checked-out commit. A run of a target below its top target writes no mark.
# A Build run without build definitions (Test-RunHasBuildDefinitions) writes a mark only when, before the run, the mark
# was valid for the checked-out commit and no other build had changed the bin folder: QuickGetLatest then saw all
# changes since that build.
function Update-RunTargetBuilds {
	param([string[]]$RunFiles, [string]$Mode, [switch]$Clear)
	$legacy = $Mode -eq 'Build' -and -not (Test-RunHasBuildDefinitions $RunFiles)
	$byRoot = @{}
	foreach ($file in $RunFiles) {
		$root = Find-GitRoot (Split-Path $file -Parent)
		if (-not $root) { continue }
		$root = [System.IO.Path]::TrimEndingDirectorySeparator($root)
		if (-not $byRoot.ContainsKey($root)) { $byRoot[$root] = [System.Collections.Generic.List[string]]::new() }
		$byRoot[$root].Add($file)
	}
	foreach ($root in $byRoot.Keys) {
		try {
			$records = Read-TargetBuilds $root
			$tops = @(Get-TopTargets $root)
			$remove = [System.Collections.Generic.List[string]]::new()
			$set = @{}
			foreach ($file in $byRoot[$root]) {
				$rel = [System.IO.Path]::GetRelativePath($root, (Split-Path $file -Parent)).Replace('\', '/')
				if ($rel -eq '.') { $rel = '' }
				$top = Get-TopTargetOf $rel $tops
				if (-not $top) { continue }
				if ($remove -notcontains $top.Rel) { $remove.Add($top.Rel) }
				if ($top.Rel -ne $rel -or $Mode -notin 'Build', 'FullBuild') { continue }
				$ErrorActionPreference = "Continue"
				$commit = "$(git -C $root rev-parse --verify -q HEAD 2>$null)".Trim()
				$ErrorActionPreference = "Stop"
				if (-not $commit) { continue }
				$key = "$root|$($top.Rel)"
				$inputs = Get-TargetInputs -Root $root -Target $top -TopTargets $tops
				$changes = @(Get-InputChanges -Root $root -Inputs $inputs)
				if ($Clear) {
					# The commit and the uncommitted changes that QuickGetLatest reads at its start
					$before = [pscustomobject]@{ Head = $commit; Dirty = $changes.Count -gt 0; Hash = Get-InputChangesHash -Root $root -Changes $changes; Valid = $true; Reason = $null }
					if ($legacy) {
						# The uncommitted changes do not count: QuickGetLatest builds their steps
						$state = Get-TargetBuildState -Root $root -Target $top -TopTargets $tops -ReadyCommit $commit `
							-Record (Get-TargetBuildRecord $records $top.Rel) -DirtyFiles @()
						$before.Valid = $state.Valid
						$before.Reason = $state.Reason
					}
					$script:RunTargetStatesBefore[$key] = $before
					continue
				}
				$before = $script:RunTargetStatesBefore[$key]
				if (-not $before -or $before.Head -ne $commit) {
					# A pull or a switch during the run: the bin folder has the build of the commit at the start
					Write-Host "No build mark for $($top.Label): the checked-out commit changed during the run." -ForegroundColor Yellow
					continue
				}
				if ($legacy -and -not $before.Valid) {
					Write-Host "No build mark for $($top.Label): its Build.xml has no BuildDefinitions, so QuickGetLatest built only the changed steps, and the mark before the run was not valid ($($before.Reason)). A FullBuild run writes it." -ForegroundColor Yellow
					continue
				}
				$dirty = $before.Dirty -or $changes.Count -gt 0
				$set[$top.Rel] = [ordered]@{
					commit        = $commit
					configuration = Get-DefaultBuildConfiguration $top.BuildXml
					files         = (Measure-BinFolder -Path $top.BinDir).Count
					dirty         = $dirty
					time          = [DateTime]::UtcNow.ToString('o')
					origin        = 'build2'
				}
				# The uncommitted changes that the run built, when they stayed the same during the run (Test-WorktreeOwnBuild)
				if ($dirty) {
					$after = Get-InputChangesHash -Root $root -Changes $changes
					if ($after -eq $before.Hash) { $set[$top.Rel]['dirtyHash'] = $after }
				}
			}
			if ($remove.Count -gt 0 -or $set.Count -gt 0) {
				Update-TargetBuilds -Root $root -Set $set -Remove @($remove)
			}
			foreach ($rel in $set.Keys) {
				$state = if ($set[$rel].dirty) { ', with uncommitted changes in its inputs' } else { '' }
				Write-Host "Build mark: $(if ($rel) { $rel } else { '(root)' }) at $(Get-BaselineShort $set[$rel].commit)$state." -ForegroundColor DarkGray
			}
		} catch {
			Write-Host "Cannot write the build marks of '$root': $($_.Exception.Message)" -ForegroundColor Yellow
		}
	}
}
