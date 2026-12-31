# Build plan of pump: the steps that make the build output of a worktree agree with its branch, after its bin folders
# got the build of the ready commit. C:\git\WiseTechGlobal\.Baselines\Pump-plan.md has the design.

$BuildPlanPackageFiles   = @('Directory.Packages.props', 'packages.config', 'dotnet-tools.json', 'nuget.config')
$BuildPlanBuildFiles     = @('Directory.Build.props', 'Directory.Build.targets', 'global.json', 'Build.xml', 'package.json')
$BuildPlanDotNetProjects = @('.csproj', '.vbproj', '.fsproj')
$BuildPlanSkipPattern    = '(^|/)(bin|obj|node_modules)/'
# The most projects that the projects of changed packages and -IncludeDependents add, and the most candidates that
# -IncludeDependents evaluates
$BuildPlanProjectLimit   = 100
$BuildPlanCandidateLimit = 400

# The files that a branch changes since $Base: the commits, the uncommitted changes, and the untracked files that Git
# does not ignore, as paths relative to the root with "/". Files in bin, obj, and node_modules folders do not count.
function Get-BuildPlanChanges {
	param([string]$Root, [string]$Base)
	$ErrorActionPreference = "Continue"
	$diff = @(git -C $Root -c core.quotepath=off diff --name-only --no-renames $Base 2>$null)
	$diffExit = $LASTEXITCODE
	$untracked = @(git -C $Root -c core.quotepath=off ls-files --others --exclude-standard 2>$null)
	$untrackedExit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"
	if ($diffExit -ne 0 -or $untrackedExit -ne 0) { throw "git cannot list the changes of '$Root' since $(Get-BaselineShort $Base)." }
	# A build can write a tracked file again with only another BOM or other line ends, as xsd.exe writes Build.cs of
	# DevTools Definitions: such an uncommitted change is no change
	$ErrorActionPreference = "Continue"
	$modified = @(git -C $Root -c core.quotepath=off diff --name-only --no-renames --diff-filter=M HEAD 2>$null)
	$ErrorActionPreference = "Stop"
	$rewritten = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
	foreach ($file in $modified) {
		if ($file -and $diff -contains $file -and (Test-SameTextContent -Root $Root -Rel $file -Rev $Base)) { $null = $rewritten.Add($file) }
	}
	return @(@($diff) + @($untracked) | Where-Object { $_ -and $_ -notmatch $BuildPlanSkipPattern -and -not $rewritten.Contains($_) } | Select-Object -Unique)
}

# The project files in the nearest folder, at or above a file and not above the folder $Stop, that has project files.
# $Cache keeps the result for each folder.
function Get-ProjectsOfFile {
	param([string]$Root, [string]$Rel, [string]$Stop, [hashtable]$Cache)
	for ($dir = Get-RelativeParent $Rel; ; $dir = Get-RelativeParent $dir) {
		if (-not $Cache.ContainsKey($dir)) {
			$full = if ($dir) { Join-Path $Root $dir.Replace('/', [IO.Path]::DirectorySeparatorChar) } else { $Root }
			$Cache[$dir] = @(if (Test-Path -LiteralPath $full -PathType Container) {
				Get-ChildItem -LiteralPath $full -File -Force -ErrorAction SilentlyContinue |
					Where-Object { $_.Extension -like '.*proj' } | ForEach-Object { $_.FullName }
			})
		}
		if ($Cache[$dir].Count -gt 0) { return $Cache[$dir] }
		if ($dir -eq '' -or $dir -ieq $Stop) { return @() }
	}
}

# The PackageVersion and GlobalPackageReference items of a Directory.Packages.props text, as a hashtable from
# "<item>|<package ID>" to the version. A GlobalPackageReference applies to each project that imports the file.
function Get-PackageVersions {
	param([string]$Text)
	$versions = @{}
	if (-not $Text) { return $versions }
	# git show gives a UTF-8 BOM as U+FEFF, which [xml] does not take
	try { $xml = [xml]$Text.TrimStart([char]0xFEFF) } catch { return $versions }
	foreach ($node in $xml.SelectNodes("//*[local-name()='PackageVersion' or local-name()='GlobalPackageReference']")) {
		$id = $node.GetAttribute('Include')
		if (-not $id) { $id = $node.GetAttribute('Update') }
		if ($id) { $versions["$($node.LocalName)|$id"] = $node.GetAttribute('Version') }
	}
	return $versions
}

# The packages whose version a branch changes in a Directory.Packages.props file: objects with Id, and Global for a
# GlobalPackageReference item.
function Get-ChangedPackageIds {
	param([string]$Root, [string]$Base, [string]$Rel)
	$ErrorActionPreference = "Continue"
	$old = (git -C $Root show "${Base}:$Rel" 2>$null) -join "`n"
	$ErrorActionPreference = "Stop"
	$file = Join-Path $Root $Rel.Replace('/', [IO.Path]::DirectorySeparatorChar)
	$new = if (Test-Path -LiteralPath $file) { Get-Content -LiteralPath $file -Raw } else { '' }
	$before = Get-PackageVersions $old
	$after  = Get-PackageVersions $new
	foreach ($key in @(@($before.Keys) + @($after.Keys) | Select-Object -Unique)) {
		if ($before[$key] -ne $after[$key]) {
			$kind, $id = $key -split '\|', 2
			[pscustomobject]@{ Id = $id; Global = $kind -eq 'GlobalPackageReference' }
		}
	}
}

# The .NET project files that are in a folder or below it, in the Git index.
function Get-TrackedProjectsBelow {
	param([string]$Root, [string]$Dir)
	$specs = @($BuildPlanDotNetProjects | ForEach-Object { if ($Dir) { ":(glob)$Dir/**/*$_" } else { ":(glob)**/*$_" } })
	$ErrorActionPreference = "Continue"
	$files = @(git -C $Root -c core.quotepath=off ls-files -- @specs 2>$null)
	$ErrorActionPreference = "Stop"
	return @($files | Where-Object { $_ } | ForEach-Object { Join-Path $Root $_.Replace('/', [IO.Path]::DirectorySeparatorChar) })
}

# Whether a Directory.Packages.props file imports the one of a folder above it, as with
# $([MSBuild]::GetPathOfFileAbove(Directory.Packages.props, ...)).
function Test-ImportsParentPackages {
	param([string]$File)
	try { $text = Get-Content -LiteralPath $File -Raw } catch { return $false }
	return $text -match '(?is)<Import\b[^>]*Directory\.Packages\.props'
}

# The .NET projects that reference one of the packages with a PackageReference item, in the project or in a .props or
# .targets file above it, and whose central package versions come from the Directory.Packages.props file $PropsRel:
# MSBuild imports the nearest one, which can import the next one above it.
function Find-PackageReferenceProjects {
	param([string]$Root, [string]$PropsRel, [string[]]$Ids, [switch]$All)
	if ($Ids.Count -eq 0 -and -not $All) { return @() }
	$dir = Get-RelativeParent $PropsRel
	$files = @()
	if ($All) {
		# A GlobalPackageReference: each project below the file
		$files = @(Get-TrackedProjectsBelow -Root $Root -Dir $dir | ForEach-Object { [System.IO.Path]::GetRelativePath($Root, $_).Replace('\', '/') })
	} else {
		$names = ($Ids | ForEach-Object { [regex]::Escape($_).Replace('\-', '-') }) -join '|'
		$pattern = "PackageReference[^>]*(Include|Update)[[:space:]]*=[[:space:]]*""($names)"""
		$specs = @(@($BuildPlanDotNetProjects | ForEach-Object { "*$_" }) + @('*.props', '*.targets') | ForEach-Object {
			if ($dir) { ":(glob)$dir/**/$_" } else { ":(glob)**/$_" }
		})
		$ErrorActionPreference = "Continue"
		$files = @(git -C $Root -c core.quotepath=off grep -l -I -i -E -e $pattern -- @specs 2>$null)
		$ErrorActionPreference = "Stop"
	}
	$projects = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
	foreach ($file in $files) {
		if (-not $file) { continue }
		if ([System.IO.Path]::GetExtension($file) -in $BuildPlanDotNetProjects) { $null = $projects.Add((Join-Path $Root $file.Replace('/', [IO.Path]::DirectorySeparatorChar))) }
		else { foreach ($project in Get-TrackedProjectsBelow -Root $Root -Dir (Get-RelativeParent $file)) { $null = $projects.Add($project) } }
	}
	$imports = @{}
	return @($projects | Where-Object {
		$rel = [System.IO.Path]::GetRelativePath($Root, $_).Replace('\', '/')
		for ($folder = Get-RelativeParent $rel; $folder -ne $dir; $folder = Get-RelativeParent $folder) {
			if (-not $imports.ContainsKey($folder)) {
				$file = Join-Path $Root (($folder, 'Directory.Packages.props') -join '/').Replace('/', [IO.Path]::DirectorySeparatorChar)
				$imports[$folder] = if (Test-Path -LiteralPath $file -PathType Leaf) { Test-ImportsParentPackages $file } else { $true }
			}
			if (-not $imports[$folder]) { return $false }
			if ($folder -eq '') { break }
		}
		$true
	})
}

# The project files that name any of the texts, from `git grep`: the project files themselves, and for a .props or
# .targets file, the projects in its folder and below it.
function Find-ProjectCandidates {
	param([string]$Root, [string[]]$Texts)
	if ($Texts.Count -eq 0) { return @() }
	$patterns = @($Texts | ForEach-Object { '-e'; $_ })
	$specs = @($BuildPlanDotNetProjects | ForEach-Object { "*$_" }) + @('*.props', '*.targets')
	$ErrorActionPreference = "Continue"
	$files = @(git -C $Root -c core.quotepath=off grep -l -I -i -F @patterns -- @specs 2>$null)
	$ErrorActionPreference = "Stop"
	$result = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
	foreach ($file in $files) {
		if (-not $file) { continue }
		$extension = [System.IO.Path]::GetExtension($file)
		if ($extension -in $BuildPlanDotNetProjects) {
			$null = $result.Add((Join-Path $Root $file.Replace('/', [IO.Path]::DirectorySeparatorChar)))
		} else {
			foreach ($project in Get-TrackedProjectsBelow -Root $Root -Dir (Get-RelativeParent $file)) { $null = $result.Add($project) }
		}
	}
	return @($result)
}

# Evaluates projects with `dotnet msbuild -getProperty -getItem`, without a build, in parallel. Each result has the
# assembly name, the output files of all target frameworks, the project references, the references, and an error.
function Get-ProjectEvaluations {
	param($Requests)   # objects with Project and Configuration
	if (@($Requests).Count -eq 0) { return @() }
	$throttle = [Math]::Max(1, [Math]::Min(8, [Environment]::ProcessorCount / 2))
	# QuickGetLatest reads the projects with QGL_IS_BUILDING=True (ProjectFileReader), and DevTools adds references for
	# the build order under it (ForQGLDependencyDetectionOnly)
	$saved = $env:QGL_IS_BUILDING
	$savedServer = $env:DOTNET_CLI_USE_MSBUILD_SERVER
	$env:QGL_IS_BUILDING = 'True'
	# Parallel clients of the MSBuild server time out and write a message before the JSON
	$env:DOTNET_CLI_USE_MSBUILD_SERVER = 'false'
	try {
	return @($Requests | ForEach-Object -ThrottleLimit $throttle -Parallel {
		$request = $_
		$projectDir = Split-Path $request.Project -Parent
		function Invoke-Evaluation([string]$Framework) {
			$arguments = @('msbuild', $request.Project, '-nologo', '-getProperty:AssemblyName', '-getProperty:TargetPath',
				'-getProperty:TargetFramework', '-getProperty:TargetFrameworks', '-getProperty:IntermediateOutputPath', '-getProperty:TargetFileName',
				'-getItem:ProjectReference', '-getItem:Reference')
			if ($request.Configuration) { $arguments += "-p:Configuration=$($request.Configuration)" }
			if ($Framework) { $arguments += "-p:TargetFramework=$Framework" }
			$lines = @(& dotnet @arguments 2>$null)
			$exitCode = $LASTEXITCODE
			$text = $lines -join "`n"
			if ($exitCode -ne 0) { return [pscustomobject]@{ Error = ($lines | Select-Object -Last 3) -join ' ' } }
			# The JSON starts at the first line that starts with "{": a message of the SDK can come before it
			$start = -1
			for ($index = 0; $index -lt $lines.Count; $index++) { if ("$($lines[$index])".TrimStart().StartsWith('{')) { $start = $index; break } }
			if ($start -lt 0) { return [pscustomobject]@{ Error = "no JSON from dotnet msbuild: $($text.Substring(0, [Math]::Min(200, $text.Length)))" } }
			try { return ($lines[$start..($lines.Count - 1)] -join "`n") | ConvertFrom-Json } catch { return [pscustomobject]@{ Error = "no JSON from dotnet msbuild: $($text.Substring(0, [Math]::Min(200, $text.Length)))" } }
		}
		$result = [pscustomobject]@{
			Project = $request.Project; Configuration = $request.Configuration; AssemblyName = $null
			TargetPaths = [System.Collections.Generic.List[string]]::new()
			ProjectReferences = [System.Collections.Generic.List[string]]::new()
			HintPaths = [System.Collections.Generic.List[string]]::new()
			HintNames = [System.Collections.Generic.List[string]]::new()
			ReferenceNames = [System.Collections.Generic.List[string]]::new()
			IntermediateAssemblies = [System.Collections.Generic.List[string]]::new()
			Error = $null
		}
		$outer = Invoke-Evaluation $null
		$evaluations = @($outer)
		if (-not $outer.Error -and -not $outer.Properties.TargetFramework -and $outer.Properties.TargetFrameworks) {
			$evaluations = @($outer.Properties.TargetFrameworks -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ } |
				ForEach-Object { Invoke-Evaluation $_ })
		}
		foreach ($evaluation in $evaluations) {
			if ($evaluation.Error) { $result.Error = $evaluation.Error; break }
			if (-not $result.AssemblyName) { $result.AssemblyName = $evaluation.Properties.AssemblyName }
			if ($evaluation.Properties.IntermediateOutputPath -and $evaluation.Properties.TargetFileName) {
				$result.IntermediateAssemblies.Add([System.IO.Path]::GetFullPath(
					(Join-Path $evaluation.Properties.IntermediateOutputPath $evaluation.Properties.TargetFileName), $projectDir))
			}
			if ($evaluation.Properties.TargetPath) { $result.TargetPaths.Add([System.IO.Path]::GetFullPath($evaluation.Properties.TargetPath)) }
			foreach ($item in @($evaluation.Items.ProjectReference)) {
				if ($item.Identity) { $result.ProjectReferences.Add([System.IO.Path]::GetFullPath($item.Identity, $projectDir)) }
			}
			foreach ($item in @($evaluation.Items.Reference)) {
				if (-not $item.Identity) { continue }
				if ($item.HintPath) {
					$hintPath = [System.IO.Path]::GetFullPath($item.HintPath, $projectDir)
					$result.HintPaths.Add($hintPath)
					$result.HintNames.Add([System.IO.Path]::GetFileNameWithoutExtension($hintPath))
				} else {
					$result.ReferenceNames.Add(($item.Identity -split ',')[0].Trim())
				}
			}
		}
		$result
	})
	} finally {
		$env:QGL_IS_BUILDING = $saved
		$env:DOTNET_CLI_USE_MSBUILD_SERVER = $savedServer
	}
}

# Whether project A depends on project B: a project reference, a reference whose HintPath is an output file of B, or a
# reference without a HintPath with the assembly name of B. -Weak also takes a reference whose HintPath file has the
# assembly name of B, such as a copy of the output of B in a bin folder.
function Test-ProjectDependsOn {
	param($A, $B, [switch]$Weak)
	if ($A.ProjectReferences | Where-Object { $_ -eq $B.Project }) { return $true }
	if ($A.HintPaths | Where-Object { $B.TargetPaths -contains $_ }) { return $true }
	if ($B.AssemblyName -and ($A.ReferenceNames -contains $B.AssemblyName)) { return $true }
	if ($Weak -and $B.AssemblyName -and ($A.HintNames -contains $B.AssemblyName)) { return $true }
	return $false
}

# The evaluations in build order: each project after the projects of the list that it depends on. When the weak
# dependencies (Test-ProjectDependsOn -Weak) make a cycle, the order uses only the others. Throws when they make a cycle too.
function Get-ProjectBuildOrder {
	param($Evaluations)
	try { return @(Get-ProjectBuildOrderCore $Evaluations -Weak) } catch { }
	return @(Get-ProjectBuildOrderCore $Evaluations)
}

function Get-ProjectBuildOrderCore {
	param($Evaluations, [switch]$Weak)
	$items = @($Evaluations | Sort-Object Project)
	$dependencies = @{}
	foreach ($a in $items) {
		$dependencies[$a.Project] = @($items | Where-Object { $_.Project -ne $a.Project -and (Test-ProjectDependsOn $a $_ -Weak:$Weak) } | ForEach-Object { $_.Project })
	}
	$done  = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
	$order = [System.Collections.Generic.List[object]]::new()
	while ($order.Count -lt $items.Count) {
		$ready = @($items | Where-Object { -not $done.Contains($_.Project) -and -not ($dependencies[$_.Project] | Where-Object { -not $done.Contains($_) }) })
		if ($ready.Count -eq 0) {
			$left = @($items | Where-Object { -not $done.Contains($_.Project) } | ForEach-Object { Split-Path $_.Project -Leaf })
			throw "the references of these projects make a cycle: $($left -join ', ')."
		}
		foreach ($item in $ready) { $null = $done.Add($item.Project); $order.Add($item) }
	}
	return @($order)
}

# The top targets in the order of their dependencies: each one after the top targets that it depends on.
function Get-TopTargetOrder {
	param([string]$Root, $TopTargets)
	$order = [System.Collections.Generic.List[object]]::new()
	$state = @{}
	function Visit($Target) {
		if ($state[$Target.Rel] -eq 'done') { return }
		if ($state[$Target.Rel] -eq 'visiting') { return }
		$state[$Target.Rel] = 'visiting'
		foreach ($dependency in Get-TopTargetDependencies -Root $Root -Target $Target -TopTargets $TopTargets) { Visit $dependency }
		$state[$Target.Rel] = 'done'
		$order.Add($Target)
	}
	foreach ($top in @($TopTargets | Sort-Object Rel)) { Visit $top }
	return @($order)
}

# The Build.xml files of a target and of the submodules that it declares (<Submodules><Submodule>folder</Submodule>),
# and theirs in turn: the branches that QuickGetLatest loads for the target.
function Get-TargetBuildXmlFiles {
	param([string]$BuildXml)
	$result = [System.Collections.Generic.List[string]]::new()
	$pending = [System.Collections.Generic.Queue[string]]::new()
	$pending.Enqueue([System.IO.Path]::GetFullPath($BuildXml))
	while ($pending.Count -gt 0) {
		$file = $pending.Dequeue()
		if ($result -contains $file -or -not (Test-Path -LiteralPath $file -PathType Leaf)) { continue }
		$result.Add($file)
		try { $xml = [xml](Get-Content -LiteralPath $file -Raw) } catch { continue }
		foreach ($node in $xml.SelectNodes("/*[local-name()='Build']/*[local-name()='Submodules']/*[local-name()='Submodule']")) {
			$folder = $node.InnerText.Trim()
			if ($folder) { $pending.Enqueue([System.IO.Path]::GetFullPath((Join-Path (Join-Path (Split-Path $file -Parent) $folder.Replace('/', [IO.Path]::DirectorySeparatorChar)) 'Build.xml'))) }
		}
	}
	return @($result)
}

# The PreBuild items with cacheable="false" for a configuration of a top target and of its submodules: the items that
# QuickGetLatest runs for each branch of a run when it takes the binaries from a cache
# (CacheHelper.RunNonCacheablePreBuildProcesses). Each item has the folder of its Build.xml.
function Get-NonCacheablePreBuildItems {
	param($Target, [string]$Configuration)
	$top = [System.IO.Path]::GetFullPath($Target.BuildXml)
	foreach ($buildXml in Get-TargetBuildXmlFiles $Target.BuildXml) {
		try { $xml = [xml](Get-Content -LiteralPath $buildXml -Raw) } catch { continue }
		# Each branch has its own configuration (CacheHelper uses branchContext.Configuration)
		$branchConfiguration = if ($buildXml -ieq $top) { $Configuration } else { Get-DefaultBuildConfiguration $buildXml }
		foreach ($node in $xml.SelectNodes("/*[local-name()='Build']/*[local-name()='PreBuild']/*[local-name()='Command' or local-name()='Task']")) {
			# An xs:boolean, true by default (BuildXmlTask.cacheable)
			$cacheable = $node.GetAttribute('cacheable').Trim()
			if (-not $cacheable) { continue }
			try { if ([System.Xml.XmlConvert]::ToBoolean($cacheable)) { continue } } catch { continue }
			$mode = $node.GetAttribute('mode')
			if ($mode -and $mode -ne $branchConfiguration) { continue }
			# BuildXmlTask.Value: the text of a Command element in the item, or else the text of the item
			$command = $node.SelectSingleNode("*[local-name()='Command']")
			$text = if ($command) { $command.InnerText.Trim() } else {
				(@($node.ChildNodes | Where-Object { $_.NodeType -in 'Text', 'CDATA' } | ForEach-Object { $_.Value }) -join '').Trim()
			}
			if (-not $text) { continue }
			[pscustomobject]@{ Command = $text; WorkingDirectory = $node.GetAttribute('WorkingDirectory'); Dir = Split-Path $buildXml -Parent; Configuration = $branchConfiguration }
		}
	}
}

# Replaces $NAME and ${NAME} in a text as QuickGetLatest does (ShellVariableSubstitution): first from the variables, then
# from the environment. \$ is a literal $. Returns $null and the name of an unknown variable.
function Expand-QglVariables {
	param([string]$Text, [hashtable]$Variables)
	$unknown = $null
	$result = [regex]::Replace($Text, '\\\$|\$\{([^}]*)\}|\$([A-Za-z0-9_]+)', {
		param($match)
		if ($match.Value -eq '\$') { return '$' }
		$name = if ($match.Groups[1].Success) { $match.Groups[1].Value } else { $match.Groups[2].Value }
		if ($Variables.ContainsKey($name)) { return $Variables[$name] }
		$value = [Environment]::GetEnvironmentVariable($name)
		if ($null -ne $value) { return $value }
		$script:ExpandUnknownVariable = $name
		return $match.Value
	})
	$unknown = $script:ExpandUnknownVariable
	$script:ExpandUnknownVariable = $null
	if ($unknown) { return @($null, $unknown) }
	return @($result, $null)
}

# The copy items of the Build.xml files of a top target for a dependency on another top target, for a configuration.
function Get-DependencyCopyItems {
	param([string]$Root, $Target, $Dependency, $TopTargets, [string]$Configuration)
	foreach ($file in Get-TrackedBuildXmlFiles $Root | Where-Object { Test-RelUnder (Get-RelativeParent $_) $Target.Rel }) {
		foreach ($item in Get-BuildXmlDependencies -File (Join-Path $Root $file.Replace('/', [IO.Path]::DirectorySeparatorChar)) -Root $Root) {
			if (-not $item.Local) { continue }
			$rel = [System.IO.Path]::GetRelativePath($Root, $item.Dir).Replace('\', '/')
			if ($rel -eq '.') { $rel = '' }
			$top = Get-TopTargetOf $rel $TopTargets
			if (-not $top -or $top.Rel -ne $Dependency.Rel) { continue }
			foreach ($copy in $item.Copies) {
				if ($copy.Configurations.Count -gt 0 -and -not ($copy.Configurations | Where-Object { $_ -eq $Configuration })) { continue }
				$copy
			}
		}
	}
}

# Whether a dependency file should go over the destination file. As QuickGetLatest copies a dependency file
# (FileCopier): the destination is missing, or older than the source. A different destination file that is not older
# also gets the file of the dependency when pump put it there: an earlier plan copied it, and it did not change since
# ($Owned, from the plan record), or it came with the copy of the bin folder from the source checkout (not later than
# $LocalAfter, the time of that copy) while the dependency has builds of the worktree ($DependencyBuilt). Any other
# destination file is the result of a build of the target, such as a copy-local file of its project, and stays.
function Test-CopyWanted {
	param([System.IO.FileInfo]$From, [System.IO.FileInfo]$To, $LocalAfter, [bool]$DependencyBuilt, [hashtable]$Owned)
	if (-not $From.Exists) { return $false }
	if (-not $To.Exists -or $From.LastWriteTimeUtc -gt $To.LastWriteTimeUtc) { return $true }
	if ($To.LastWriteTimeUtc -eq $From.LastWriteTimeUtc -and $To.Length -eq $From.Length) { return $false }
	$entry = if ($Owned) { $Owned[$To.FullName] }
	if ($entry -and [long]$entry['ticks'] -eq $To.LastWriteTimeUtc.Ticks -and [long]$entry['length'] -eq $To.Length) { return $true }
	return [bool]($DependencyBuilt -and $LocalAfter -and $To.LastWriteTimeUtc -le $LocalAfter.AddSeconds(2))
}

# The files of a copy item: pairs of the source file and the destination file. "*" or a folder gives all files of the
# folder; a file gives the file with its related files, as FileCopier finds them.
function Get-DependencyCopyFiles {
	param([string]$Source, [string]$Destination, [switch]$Folder)
	if ($Folder) {
		$options = [System.IO.EnumerationOptions]::new()
		$options.RecurseSubdirectories = $true
		$options.IgnoreInaccessible = $true
		# Hidden and system files too
		$options.AttributesToSkip = [System.IO.FileAttributes]::ReparsePoint
		foreach ($file in [System.IO.DirectoryInfo]::new($Source).EnumerateFiles('*', $options)) {
			[pscustomobject]@{ From = $file.FullName; To = Join-Path $Destination ([System.IO.Path]::GetRelativePath($Source, $file.FullName)) }
		}
		return
	}
	foreach ($file in @($Source, [System.IO.Path]::ChangeExtension($Source, 'pdb'), [System.IO.Path]::ChangeExtension($Source, 'xml'),
			"$Source.config", [System.IO.Path]::ChangeExtension($Source, 'XmlSerializers.dll'))) {
		[pscustomobject]@{ From = $file; To = Join-Path $Destination ([System.IO.Path]::GetFileName($file)) }
	}
	$contracts = Join-Path (Split-Path $Source -Parent) 'CodeContracts'
	if (Test-Path -LiteralPath $contracts -PathType Container) {
		$name = [System.IO.Path]::GetFileName($Source)
		$extension = [System.IO.Path]::GetExtension($name)
		foreach ($file in @([System.IO.Path]::ChangeExtension((Join-Path $contracts $name), "Contracts$extension"),
				[System.IO.Path]::ChangeExtension((Join-Path $contracts $name), 'Contracts.pdb'))) {
			[pscustomobject]@{ From = $file; To = Join-Path (Join-Path $Destination 'CodeContracts') ([System.IO.Path]::GetFileName($file)) }
		}
	}
}

# Does one copy item of a dependency as QuickGetLatest does it (FileCopier.CopyDependencyFilesAsync): "*" copies the
# whole bin folder, a folder its content, and a file the file with its .pdb, .xml, .config, and XmlSerializers files.
# Test-CopyWanted decides for each file. Returns the number of copied files. With -Check, it copies nothing and returns
# whether it would copy a file.
function Invoke-DependencyCopyItem {
	param($Copy, [string]$SourceBin, [string]$TargetBin, $LocalAfter, [bool]$DependencyBuilt, [hashtable]$Owned,
		[System.Collections.Generic.List[object]]$Copied, [switch]$Check)
	$destination = if ($Copy.Target) { Join-Path $TargetBin $Copy.Target.Replace('/', [IO.Path]::DirectorySeparatorChar) } else { $TargetBin }
	$source = if ($Copy.Source -eq '*') { $SourceBin } else { Join-Path $SourceBin $Copy.Source.Replace('/', [IO.Path]::DirectorySeparatorChar) }
	$folder = Test-Path -LiteralPath $source -PathType Container
	if (-not $folder -and ($Copy.Source -eq '*' -or -not (Test-Path -LiteralPath $source -PathType Leaf))) {
		# The step reports the missing source
		if ($Check) { return $true }
		throw "the copy item '$($Copy.Source)' has no source in $SourceBin."
	}
	$count = 0
	foreach ($pair in Get-DependencyCopyFiles -Source $source -Destination $destination -Folder:$folder) {
		$from = [System.IO.FileInfo]::new($pair.From)
		$to = [System.IO.FileInfo]::new($pair.To)
		if (-not (Test-CopyWanted -From $from -To $to -LocalAfter $LocalAfter -DependencyBuilt $DependencyBuilt -Owned $Owned)) { continue }
		if ($Check) { return $true }
		$null = [System.IO.Directory]::CreateDirectory($to.DirectoryName)
		# File.Copy keeps the last write time
		[System.IO.File]::Copy($from.FullName, $to.FullName, $true)
		$count++
		if ($null -ne $Copied) {
			$to.Refresh()
			$Copied.Add([pscustomobject]@{ Path = $to.FullName; Ticks = $to.LastWriteTimeUtc.Ticks; Length = $to.Length })
		}
	}
	if ($Check) { return $false }
	if ($count) { Write-Host "  $($Copy.Source): $count files" -ForegroundColor DarkGray }
	return $count
}

# The folders, relative to the root with "/", from which QuickGetLatest copies other files into the bin folder of a top
# target (<OtherFiles><Filename CopyFrom="folder"> or <Directory CopyFrom="folder">) in its Build.xml files.
function Get-OtherFilesFolders {
	param([string]$Root, $Target)
	foreach ($buildXml in Get-TargetBuildXmlFiles $Target.BuildXml) {
		try { $xml = [xml](Get-Content -LiteralPath $buildXml -Raw) } catch { continue }
		foreach ($node in $xml.SelectNodes("/*[local-name()='Build']/*[local-name()='OtherFiles']/*[local-name()='Filename' or local-name()='Directory']")) {
			$from = $node.GetAttribute('CopyFrom')
			if (-not $from) { continue }
			$full = [System.IO.Path]::GetFullPath((Join-Path (Split-Path $buildXml -Parent) $from))
			$rel = [System.IO.Path]::GetRelativePath($Root, $full).Replace('\', '/')
			if ($rel -ne '.' -and -not $rel.StartsWith('..')) { $rel }
		}
	}
}

# Whether a project file is an SDK-style project: an Sdk attribute on Project or Import, or an Sdk element.
function Test-SdkStyleProject {
	param([string]$Project)
	try { $text = [System.IO.File]::ReadAllText($Project) } catch { return $false }
	return $text -match '(?is)<Project\b[^>]*\sSdk\s*=|<Sdk\s+Name\s*=|<Import\b[^>]*\sSdk\s*='
}

# The project files of a solution (.sln or .slnx), as full paths.
function Get-SolutionProjects {
	param([string]$Solution)
	$dir = Split-Path $Solution -Parent
	$paths = if ($Solution -like '*.slnx') {
		try { @(([xml](Get-Content -LiteralPath $Solution -Raw)).SelectNodes("//*[local-name()='Project']") | ForEach-Object { $_.GetAttribute('Path') }) } catch { @() }
	} else {
		@(Get-Content -LiteralPath $Solution | ForEach-Object { if ($_ -match '^Project\("\{[^}]+\}"\)\s*=\s*"[^"]*",\s*"([^"]+)"') { $Matches[1] } })
	}
	foreach ($path in $paths) {
		if ($path -and [System.IO.Path]::GetExtension($path) -like '.*proj') { [System.IO.Path]::GetFullPath((Join-Path $dir $path)) }
	}
}

# The .NET projects that QuickGetLatest builds for a top target and its declared submodules: the projects of the
# solutions of <Solutions>, and of the folders and solutions of <BuildDefinitions>. $null when a build definition names
# another file, such as a traversal project (build\scope.proj of CargoWise), or when no Build.xml names any: then all
# projects count.
function Get-TargetBuildProjects {
	param([string]$Root, $Target)
	$set = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
	$declared = $false
	foreach ($buildXml in Get-TargetBuildXmlFiles $Target.BuildXml) {
		try { $xml = [xml](Get-Content -LiteralPath $buildXml -Raw) } catch { return $null }
		$dir = Split-Path $buildXml -Parent
		# HybridBuild, a child of Build (BuildXml.HybridBuild), has its own project scope
		if ($xml.SelectSingleNode("/*[local-name()='Build']/*[local-name()='HybridBuild']")) { return $null }
		foreach ($node in $xml.SelectNodes("/*[local-name()='Build']/*[local-name()='Solutions']/*[local-name()='Solution']")) {
			$declared = $true
			$file = Join-Path $dir $node.GetAttribute('Filename')
			if (Test-Path -LiteralPath $file -PathType Leaf) { foreach ($project in Get-SolutionProjects $file) { $null = $set.Add($project) } }
		}
		foreach ($node in $xml.SelectNodes("/*[local-name()='Build']/*[local-name()='BuildDefinitions']/*")) {
			if ($node.LocalName -notin 'DotNet', 'MSBuild') { continue }
			$declared = $true
			# BuildStepLoader.ResolveSolutionOrProjectPath: no value is the folder of the Build.xml
			$path = $node.InnerText.Trim()
			$full = if ($path) { [System.IO.Path]::GetFullPath((Join-Path $dir $path)) } else { $dir }
			if (Test-Path -LiteralPath $full -PathType Container) {
				# MSBuildUtilities.DiscoverSpecificSlnOrProjPath: the one solution of the folder, or else its one project
				$solutions = @(Get-ChildItem -LiteralPath $full -File | Where-Object { $_.Extension -in '.sln', '.slnx' })
				$folderProjects = @(Get-ChildItem -LiteralPath $full -File | Where-Object { $_.Extension -like '.*proj' })
				if ($solutions.Count -eq 1) { $full = $solutions[0].FullName }
				elseif ($solutions.Count -eq 0 -and $folderProjects.Count -eq 1) { $full = $folderProjects[0].FullName }
				else { return $null }
			}
			if ($full -like '*.sln' -or $full -like '*.slnx') {
				if (Test-Path -LiteralPath $full -PathType Leaf) { foreach ($project in Get-SolutionProjects $full) { $null = $set.Add($project) } }
			} elseif ([System.IO.Path]::GetExtension($full) -in $BuildPlanDotNetProjects) {
				$null = $set.Add($full)
			} else {
				# A traversal project, such as build\scope.proj of CargoWise
				return $null
			}
		}
	}
	if (-not $declared) { return $null }
	return , $set
}

# The bin folder of a top target, or a folder directly in it, that is a link, or $null. build2 does not build into such a
# folder, and pump does not write into it: it is the folder of another checkout.
function Get-LinkedBinPath {
	param([string]$BinDir)
	$bin = Get-Item -LiteralPath $BinDir -Force -ErrorAction SilentlyContinue
	if (-not $bin) { return $null }
	if ($bin.LinkType) { return $bin.FullName }
	$child = Get-ChildItem -LiteralPath $BinDir -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.LinkType } | Select-Object -First 1
	if ($child) { return $child.FullName }
	return $null
}

# Makes the build plan of a worktree: the steps for the files that its branch changes since $Base. $Replaced holds the
# Rels of the top targets whose bin folders pump replaced in this run, and $ReadyCommit the commit of their build
# ($Base by default). The plan has the steps, the notes for the user, and an error when it cannot order the projects.
function Get-BuildPlan {
	param([string]$Root, [string]$Base, $Entry, [string[]]$Replaced = @(), [string]$ReadyCommit, [switch]$IncludeDependents, [switch]$Predicted,
		[string]$SourceRoot)
	$Root    = [System.IO.Path]::TrimEndingDirectorySeparator([System.IO.Path]::GetFullPath($Root))
	$tops    = @(Get-TopTargets $Root)
	$records = Read-TargetBuilds $Root
	$changes = @(Get-BuildPlanChanges -Root $Root -Base $Base)
	$notes   = [System.Collections.Generic.List[string]]::new()
	$configuration = @{}
	foreach ($top in $tops) {
		$record = Get-TargetBuildRecord $records $top.Rel
		$configuration[$top.Rel] = if ($record -and $record['configuration']) { $record['configuration'] } else { Get-DefaultBuildConfiguration $top.BuildXml }
	}

	$projectCache   = @{}
	$projects       = [ordered]@{}   # project path -> top target
	$packageTargets = [System.Collections.Generic.List[object]]::new()
	$packageChanges = [System.Collections.Generic.List[object]]::new()   # Directory.Packages.props files and their changed IDs
	$build2Targets  = [System.Collections.Generic.List[object]]::new()
	$build2Files    = @{}
	$databaseFiles  = [System.Collections.Generic.List[string]]::new()
	$unbuilt        = [System.Collections.Generic.List[string]]::new()
	$packagePatterns  = @($Entry.packagePatterns | Where-Object { $_ })
	$databasePatterns = @($Entry.databasePatterns | Where-Object { $_ })
	$addTarget = { param($list, $top) if (-not ($list | Where-Object { $_.Rel -eq $top.Rel })) { $list.Add($top) } }

	# The projects that QuickGetLatest builds for each top target (Get-TargetBuildProjects), and whether a project outside
	# them builds with them through a reference
	$buildSets = @{}
	$referenced = [System.Collections.Hashtable]::new([System.StringComparer]::OrdinalIgnoreCase)
	$inBuild = {
		param($project, $top)
		if (-not $buildSets.ContainsKey($top.Rel)) { $buildSets[$top.Rel] = Get-TargetBuildProjects -Root $Root -Target $top }
		$set = $buildSets[$top.Rel]
		if ($null -eq $set -or $set.Contains($project)) { return $true }
		if (-not $referenced.ContainsKey($project)) {
			$referenced[$project] = @(Find-ProjectCandidates -Root $Root -Texts @((Split-Path $project -Leaf)) | Where-Object { $set.Contains($_) }).Count -gt 0
		}
		return $referenced[$project]
	}
	$otherFolders = @{}
	$unmapped = @{}
	foreach ($rel in $changes) {
		$name = Split-Path $rel -Leaf
		$top  = Get-TopTargetOf $rel $tops
		if ($name -in $BuildPlanPackageFiles -or ($packagePatterns | Where-Object { $rel -like $_ })) {
			foreach ($target in @(if ($top) { $top } else { $tops })) { & $addTarget $packageTargets $target }
			if ($name -eq 'Directory.Packages.props') {
				$ids = @(Get-ChangedPackageIds -Root $Root -Base $Base -Rel $rel)
				if ($ids.Count -gt 0) {
					$packageChanges.Add([pscustomobject]@{
						Rel = $rel; Ids = @($ids | Where-Object { -not $_.Global } | ForEach-Object { $_.Id }); Globals = @($ids | Where-Object { $_.Global } | ForEach-Object { $_.Id })
					})
				}
			}
			# The packages.config file of a project also changes its build
			if ($name -ne 'packages.config') { continue }
		}
		if ($name -in $BuildPlanBuildFiles) {
			if ($top) {
				& $addTarget $build2Targets $top
				if (-not $build2Files.ContainsKey($top.Rel)) { $build2Files[$top.Rel] = [System.Collections.Generic.List[string]]::new() }
				$build2Files[$top.Rel].Add($rel)
			} else {
				$notes.Add("$rel changes the build of all top targets. pump does not build them all: run build2 for the targets that you need.")
			}
			continue
		}
		# A database file can also belong to a project: it gets the note and its build
		if ($databasePatterns | Where-Object { $rel -like $_ }) { $databaseFiles.Add($rel) }
		$fileProjects = @(if ($top) { Get-ProjectsOfFile -Root $Root -Rel $rel -Stop $top.Rel -Cache $projectCache })
		# Projects that QuickGetLatest does not build, such as the test inputs in QuickGetLatest.Tests\UnitTestFiles of
		# DevTools: the file belongs to the project in a folder above them, which can include it as content
		while ($fileProjects.Count -gt 0 -and -not ($fileProjects | Where-Object {
				& $inBuild $_ $top })) {
			$folder = [System.IO.Path]::GetRelativePath($Root, (Split-Path $fileProjects[0] -Parent)).Replace('\', '/')
			if ($folder -eq '.' -or $folder -ieq $top.Rel) { $fileProjects = @(); break }
			$fileProjects = @(Get-ProjectsOfFile -Root $Root -Rel $folder -Stop $top.Rel -Cache $projectCache)
		}
		if ($fileProjects.Count -gt 0) {
			foreach ($project in $fileProjects) {
				if ([System.IO.Path]::GetExtension($project) -in $BuildPlanDotNetProjects) {
					if (-not $projects.Contains($project) -and $top) { $projects[$project] = $top }
				} elseif (-not ($unbuilt | Where-Object { $_ -eq $project })) {
					$unbuilt.Add($project)
				}
			}
			continue
		}
		# A file that QuickGetLatest copies into the bin folder (OtherFiles with CopyFrom) needs a build2 run
		if ($top -and -not ($name -like '*.props' -or $name -like '*.targets')) {
			if (-not $otherFolders.ContainsKey($top.Rel)) { $otherFolders[$top.Rel] = @(Get-OtherFilesFolders -Root $Root -Target $top) }
			if ($otherFolders[$top.Rel] | Where-Object { Test-RelUnder $rel $_ }) {
				$notes.Add("QuickGetLatest copies $rel into the bin folder (OtherFiles of $($top.Label)): build $($top.Label) with build2.")
			} elseif ($name -notlike '*.md') {
				# A build can still use it, as CrikeyWebsite.csproj builds the Vue client in CrikeyWebsite.Client
				if (-not $unmapped.ContainsKey($top.Rel)) { $unmapped[$top.Rel] = [System.Collections.Generic.List[string]]::new() }
				$unmapped[$top.Rel].Add($rel)
			}
			continue
		}
		if ($name -like '*.props' -or $name -like '*.targets') {
			if ($top) {
				& $addTarget $build2Targets $top
				if (-not $build2Files.ContainsKey($top.Rel)) { $build2Files[$top.Rel] = [System.Collections.Generic.List[string]]::new() }
				$build2Files[$top.Rel].Add($rel)
			} else {
				$notes.Add("$rel changes the build of the projects that import it. pump does not find them: build them yourself.")
			}
		}
	}

	foreach ($topRel in @($unmapped.Keys | Sort-Object)) {
		$files = $unmapped[$topRel]
		$label = if ($topRel) { $topRel } else { '(root)' }
		$notes.Add("$($files.Count) changed files of $label belong to no project, such as $($files[0]): when a build uses them, build $label with build2.")
	}

	# The projects that reference a changed package and use the Directory.Packages.props file that changes its version
	if ($packageChanges.Count -gt 0) {
		$found = @(foreach ($change in $packageChanges) {
			Find-PackageReferenceProjects -Root $Root -PropsRel $change.Rel -Ids $change.Ids -All:($change.Globals.Count -gt 0)
		})
		$found = @($found | Select-Object -Unique | Where-Object { -not $projects.Contains($_) })
		$allIds = @($packageChanges | ForEach-Object { @($_.Ids) + @($_.Globals) } | Select-Object -Unique)
		if ($found.Count -gt $BuildPlanProjectLimit) {
			$notes.Add("$($found.Count) projects reference the changed packages $($allIds -join ', '). pump builds only the changed projects; run build2 for the targets that you need.")
		} else {
			foreach ($project in $found) {
				$rel = [System.IO.Path]::GetRelativePath($Root, $project).Replace('\', '/')
				$top = Get-TopTargetOf $rel $tops
				if ($top) { $projects[$project] = $top }
			}
		}
	}

	# A top target with a build2 run gets all its steps from it. pump never starts build2 for the root target.
	$build2Steps = [System.Collections.Generic.List[object]]::new()
	foreach ($top in $build2Targets) {
		if ($top.Rel -eq '') {
			$notes.Add("The changes of $(($build2Files[''] | Select-Object -First 3) -join ', ') need a build2 run of the root target, which builds the whole repository. pump does not start it.")
			continue
		}
		# Without build definitions in the run, a Build run builds only the steps of the files that Git shows as changed
		# and writes no build mark (Update-RunTargetBuilds): a FullBuild run builds all and writes the mark
		$runFiles = @(@($top.BuildXml) + @(Get-TargetDependencyClosure -Root $Root -Target $top -TopTargets $tops | ForEach-Object { $_.BuildXml }) | Select-Object -Unique)
		$mode = if (Test-RunHasBuildDefinitions $runFiles) { 'Build' } else { 'FullBuild' }
		$build2Steps.Add([pscustomobject]@{ Kind = 'build2'; Target = $top; Files = @($build2Files[$top.Rel]); Mode = $mode })
		foreach ($project in @($projects.Keys | Where-Object { $projects[$_].Rel -eq $top.Rel })) { $projects.Remove($project) }
	}
	# A top target with a current build2 build of this worktree (Test-WorktreeOwnBuild), such as from a build2 step of an
	# earlier plan, needs no steps: that run built the changes of the branch
	$ownBuilt = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
	foreach ($top in $tops) {
		if ($Replaced -contains $top.Rel) { continue }
		$record = Get-TargetBuildRecord $records $top.Rel
		if ($record -and $record['origin'] -eq 'build2' -and (Test-WorktreeOwnBuild -Root $Root -Target $top -TopTargets $tops -Record $record -ReadyCommit $ReadyCommit)) {
			$null = $ownBuilt.Add($top.Rel)
			$notes.Add("$($top.Label) has a current build2 build of this worktree, at $(Get-BaselineShort "$($record['commit'])"): the plan has no steps for it.")
		}
	}
	foreach ($step in @($build2Steps | Where-Object { $ownBuilt.Contains($_.Target.Rel) })) { $null = $build2Steps.Remove($step) }
	foreach ($project in @($projects.Keys | Where-Object { $ownBuilt.Contains($projects[$_].Rel) })) { $projects.Remove($project) }
	$build2Rels = @($build2Steps | ForEach-Object { $_.Target.Rel })

	# The projects that an earlier plan built into a bin folder that pump kept: the branch can have reverted their changes
	# since then, and the bin folder still has their builds
	$planRecords = Read-PlanRecords $Root
	$earlier = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
	# The top targets whose bin folders have builds of the worktree: an own build2 build, the builds of an earlier plan,
	# or a build step of this plan. Their output wins over a copy from the main copy in a dependent bin folder.
	$worktreeBuilt = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
	foreach ($rel in $ownBuilt) { $null = $worktreeBuilt.Add($rel) }
	# The files that earlier plans copied into each kept bin folder, by full path
	$ownedByTop = @{}
	foreach ($top in $tops) {
		if ($build2Rels -contains $top.Rel -or $Replaced -contains $top.Rel -or $ownBuilt.Contains($top.Rel)) { continue }
		$planRecord = Get-TargetBuildRecord $planRecords $top.Rel
		if (-not $planRecord) { continue }
		$identity = Get-BinIdentity -Root $Root -Entry $Entry -Rel $top.Rel -Records $records
		if (-not $identity -or $planRecord['bin'] -ne $identity) { continue }
		if (@($planRecord['projects'] | Where-Object { $_ }).Count -gt 0) { $null = $worktreeBuilt.Add($top.Rel) }
		$owned = [System.Collections.Hashtable]::new([System.StringComparer]::OrdinalIgnoreCase)
		foreach ($file in @($planRecord['copies'])) {
			if ($file -and $file['path']) { $owned[[System.IO.Path]::GetFullPath((Join-Path $top.BinDir "$($file['path'])"))] = $file }
		}
		$ownedByTop[$top.Rel] = $owned
		foreach ($rel in @($planRecord['projects'])) {
			if (-not $rel) { continue }
			$full = Join-Path $Root "$rel".Replace('/', [IO.Path]::DirectorySeparatorChar)
			if ((Test-Path -LiteralPath $full -PathType Leaf) -and -not $projects.Contains($full)) {
				$projects[$full] = $top
				$null = $earlier.Add($full)
			}
		}
	}

	# QuickGetLatest builds only the projects of the solutions and build definitions of a target, not test inputs such as
	# the projects in QuickGetLatest.Tests\UnitTestFiles of DevTools
	$outside = [System.Collections.Generic.List[string]]::new()
	foreach ($project in @($projects.Keys)) {
		if (& $inBuild $project $projects[$project]) { continue }
		$projects.Remove($project)
		$outside.Add([System.IO.Path]::GetRelativePath($Root, $project))
	}
	if ($outside.Count -gt 0) {
		$notes.Add("pump does not build $($outside.Count) changed projects that no solution or build definition of their top target contains, such as $($outside[0]).")
	}

	# A project that is not an SDK-style project, such as the VSIX project of CrikeyMonitor, needs the MSBuild of Visual
	# Studio: dotnet msbuild cannot evaluate it, and dotnet build cannot build it
	$legacy = [System.Collections.Generic.List[string]]::new()
	foreach ($project in @($projects.Keys)) {
		if (Test-SdkStyleProject $project) { continue }
		$projects.Remove($project)
		$legacy.Add([System.IO.Path]::GetRelativePath($Root, $project))
	}
	if ($legacy.Count -gt 0) {
		$notes.Add("pump does not build $($legacy.Count) changed projects that are not SDK-style projects, such as $($legacy[0]): build their top targets with build2.")
	}

	$requests = @($projects.Keys | ForEach-Object { [pscustomobject]@{ Project = $_; Configuration = $configuration[$projects[$_].Rel] } })
	$evaluations = @(Get-ProjectEvaluations $requests)

	# -IncludeDependents: the projects that reference a changed project
	if ($IncludeDependents -and $evaluations.Count -gt 0) {
		$texts = [System.Collections.Generic.List[string]]::new()
		foreach ($evaluation in $evaluations) {
			$texts.Add((Split-Path $evaluation.Project -Leaf))
			if ($evaluation.AssemblyName) { $texts.Add("""$($evaluation.AssemblyName)"""); $texts.Add("\$($evaluation.AssemblyName).dll") }
		}
		$candidates = @(Find-ProjectCandidates -Root $Root -Texts @($texts) | Where-Object { -not $projects.Contains($_) })
		if ($candidates.Count -gt $BuildPlanCandidateLimit) {
			$notes.Add("-IncludeDependents found $($candidates.Count) candidate projects, more than $BuildPlanCandidateLimit. pump does not add them: build the targets with build2.")
		} else {
			$candidateRequests = @(foreach ($project in $candidates) {
				$rel = [System.IO.Path]::GetRelativePath($Root, $project).Replace('\', '/')
				$top = Get-TopTargetOf $rel $tops
				if (-not $top -or $build2Rels -contains $top.Rel -or $ownBuilt.Contains($top.Rel)) { continue }
				if (-not $buildSets.ContainsKey($top.Rel)) { $buildSets[$top.Rel] = Get-TargetBuildProjects -Root $Root -Target $top }
				if ($null -ne $buildSets[$top.Rel] -and -not $buildSets[$top.Rel].Contains($project)) { continue }
				if (-not (Test-SdkStyleProject $project)) { continue }
				[pscustomobject]@{ Project = $project; Configuration = $configuration[$top.Rel]; Top = $top }
			})
			$candidateEvaluations = @(Get-ProjectEvaluations $candidateRequests)
			foreach ($candidate in @($candidateEvaluations | Where-Object { $_.Error })) {
				$notes.Add("-IncludeDependents cannot evaluate $(Split-Path $candidate.Project -Leaf): $($candidate.Error)")
			}
			$dependents = @($candidateEvaluations | Where-Object {
				$candidate = $_
				-not $candidate.Error -and ($evaluations | Where-Object { Test-ProjectDependsOn $candidate $_ -Weak })
			})
			if ($dependents.Count -gt $BuildPlanProjectLimit) {
				$notes.Add("$($dependents.Count) projects reference the changed projects, more than $BuildPlanProjectLimit. pump does not add them: build the targets with build2.")
			} else {
				foreach ($dependent in $dependents) {
					$rel = [System.IO.Path]::GetRelativePath($Root, $dependent.Project).Replace('\', '/')
					$projects[$dependent.Project] = Get-TopTargetOf $rel $tops
				}
				$evaluations = @($evaluations) + @($dependents)
			}
		}
	}

	# A changed project that the plan cannot order would build against old output, or not at all
	$evaluationErrors = @($evaluations | Where-Object { $_.Error } | ForEach-Object { "dotnet msbuild cannot evaluate $(Split-Path $_.Project -Leaf): $($_.Error)" })
	foreach ($project in $unbuilt) { $notes.Add("pump does not build $(Split-Path $project -Leaf): only .csproj, .vbproj, and .fsproj projects.") }
	if ($databaseFiles.Count -gt 0) {
		$notes.Add("The branch changes the database: $(($databaseFiles | Select-Object -First 3) -join ', '). The common test database does not contain these changes.")
	}

	$steps = [System.Collections.Generic.List[object]]::new()
	$planError = if ($evaluationErrors.Count -gt 0) { $evaluationErrors -join ' ' } else { $null }
	# The top targets whose output a step of the plan changes. A top target that depends on one gets the new output, as
	# QuickGetLatest copies it before a build. A top target whose bin folder pump kept also gets the output of the
	# dependencies whose bin folders pump replaced; a replaced bin folder already has the copies of its build.
	$stepChanged = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
	$packageRels = @($packageTargets | Where-Object { -not $ownBuilt.Contains($_.Rel) } | ForEach-Object { $_.Rel })
	if (-not $ReadyCommit) { $ReadyCommit = $Base }
	# A bin folder that pump keeps misses the changes of the base branch in its inputs after its build. The plan builds
	# only the changes of the branch. A baseline records the build of its one bin folder in baseline-commit.
	$unmarked = [System.Collections.Generic.List[string]]::new()
	foreach ($top in @(if (-not $Entry.baseline) { $tops })) {
		if ($Replaced -contains $top.Rel -or -not (Test-Path -LiteralPath $top.BinDir -PathType Container)) { continue }
		$record = Get-TargetBuildRecord $records $top.Rel
		if (-not $record) { $unmarked.Add($top.Label); continue }
		$commit = "$($record['commit'])"
		$ErrorActionPreference = "Continue"
		$since = "$(git -C $Root merge-base $commit $ReadyCommit 2>$null)".Trim()
		$diffExit = 0
		if ($since) {
			git -C $Root diff --quiet $since $ReadyCommit -- @(ConvertTo-InputPathspecs (Get-TargetInputs -Root $Root -Target $top -TopTargets $tops)) 2>$null
			$diffExit = $LASTEXITCODE
		}
		$ErrorActionPreference = "Stop"
		$built = "the build of $(Get-BaselineShort $commit) ($($record['origin']))"
		if (-not $since) {
			$notes.Add("The bin folder of $($top.Label) has $built, and Git cannot compare that commit with $(Get-BaselineShort $ReadyCommit). Build it with build2.")
		} elseif ($diffExit -ne 0) {
			$notes.Add("The bin folder of $($top.Label) has $built, and the base branch changed its inputs after it, up to $(Get-BaselineShort $ReadyCommit). The plan builds only the changes of the branch: build it with build2.")
		}
	}
	if ($unmarked.Count -gt 0) {
		$notes.Add("$($unmarked.Count) top targets have bin folders without a build mark, such as $($unmarked[0]): pump cannot tell whether they have the changes of $(Get-BaselineShort $ReadyCommit).")
	}
	try {
		# Each top target after the top targets that it depends on: its PreBuild items, the copies of the new output of
		# its dependencies, and its projects in the order of their references; or its build2 run
		foreach ($top in Get-TopTargetOrder -Root $Root -TopTargets $tops) {
			$own = @($evaluations | Where-Object { -not $_.Error -and $projects[$_.Project].Rel -eq $top.Rel })
			$link = Get-LinkedBinPath $top.BinDir
			if ($link) {
				if ($own.Count -gt 0 -or $packageRels -contains $top.Rel -or $build2Rels -contains $top.Rel) {
					$notes.Add("$link is a link: pump does not build or copy into the bin folder of $($top.Label). Build it in the checkout that owns the folder.")
				}
				continue
			}
			if ($build2Rels -contains $top.Rel) {
				$steps.Add(($build2Steps | Where-Object { $_.Target.Rel -eq $top.Rel } | Select-Object -First 1))
				$null = $stepChanged.Add($top.Rel)
				$null = $worktreeBuilt.Add($top.Rel)
				continue
			}
			if ($ownBuilt.Contains($top.Rel)) { continue }
			if ($packageRels -contains $top.Rel) {
				foreach ($item in Get-NonCacheablePreBuildItems -Target $top -Configuration $configuration[$top.Rel]) {
					$steps.Add([pscustomobject]@{ Kind = 'prebuild'; Target = $top; Item = $item; Configuration = $configuration[$top.Rel] })
					$null = $stepChanged.Add($top.Rel)
				}
			}
			$isReplaced = $Replaced -contains $top.Rel
			# The time when pump copied the bin folder from the source checkout, in an earlier run (CWPump, or a plan that did
			# not run). The copied files have the times of the source build: an obj folder of the worktree from before the
			# copy can look current to MSBuild.
			$copyTime = Get-BinCopyTime -Root $Root -Entry $Entry -Target $top -Record (Get-TargetBuildRecord $records $top.Rel)
			$hasBin   = $isReplaced -or (Test-Path -LiteralPath $top.BinDir -PathType Container)
			# A top target without a bin folder whose projects the plan builds needs the output of all its dependencies
			if (-not $hasBin -and $own.Count -gt 0) {
				$notes.Add("$($top.Label) has no bin folder: pump copies the output of its dependencies and builds only the changed projects. Build it with build2 for the others.")
			}
			if ($hasBin -or $own.Count -gt 0) {
				foreach ($dependency in Get-TopTargetDependencies -Root $Root -Target $top -TopTargets $tops) {
					$new = $stepChanged.Contains($dependency.Rel)
					$dependencyReplaced = $Replaced -contains $dependency.Rel
					$dependencyBin = Test-Path -LiteralPath $dependency.BinDir -PathType Container
					if (-not $new -and -not $dependencyReplaced -and -not $dependencyBin) { continue }
					$copies = @(Get-DependencyCopyItems -Root $Root -Target $top -Dependency $dependency -TopTargets $tops -Configuration $configuration[$top.Rel])
					if ($copies.Count -eq 0) { continue }
					# A copy when a step of the plan changes the output of the dependency, when the bin folder has no output of
					# it yet, or when its files differ from those of the bin folder of the dependency: for example after CWPump
					# replaced one of the two, or after a plan that did not run. -Predicted (pump -WhatIf): the bin folders that
					# pump replaces are not there yet.
					$dependencyBuilt = $worktreeBuilt.Contains($dependency.Rel)
					$owned = $ownedByTop[$top.Rel]
					$needed = $new -or -not $hasBin -or ($dependencyReplaced -and -not $isReplaced)
					# -Predicted (pump -WhatIf): a bin folder that pump replaces is still the old one; its new one is the bin folder
					# of the main copy ($SourceRoot), copied now
					$fromBin = $dependency.BinDir
					$toBin = $top.BinDir
					$localAfter = $copyTime
					$checkOwned = $owned
					if ($Predicted -and $SourceRoot) {
						if ($dependencyReplaced) { $fromBin = Join-Path $SourceRoot ([System.IO.Path]::GetRelativePath($Root, $dependency.BinDir)) }
						if ($isReplaced) {
							$toBin = Join-Path $SourceRoot ([System.IO.Path]::GetRelativePath($Root, $top.BinDir))
							$localAfter = [DateTime]::UtcNow
							$checkOwned = $null
						}
					}
					if (-not $needed -and (Test-Path -LiteralPath $fromBin -PathType Container) -and -not ($Predicted -and -not $SourceRoot -and ($isReplaced -or $dependencyReplaced))) {
						$needed = [bool]($copies | Where-Object {
							Invoke-DependencyCopyItem $_ $fromBin $toBin -LocalAfter $localAfter -DependencyBuilt $dependencyBuilt -Owned $checkOwned -Check
						} | Select-Object -First 1)
					}
					if (-not $needed) { continue }
					$steps.Add([pscustomobject]@{
						Kind = 'copy'; Target = $top; Dependency = $dependency; Copies = $copies
						LocalAfter = $copyTime; DependencyBuilt = $dependencyBuilt; Owned = $owned
					})
					$null = $stepChanged.Add($top.Rel)
				}
			}
			if ($own.Count -eq 0) { continue }
			foreach ($evaluation in Get-ProjectBuildOrder $own) {
				# A replaced bin folder or copied dependency files can be newer than the obj folders of the worktree, or have
				# older times than them: an incremental build could keep an old output
				$steps.Add([pscustomobject]@{
					Kind = 'build'; Target = $top; Project = $evaluation.Project; Configuration = $evaluation.Configuration
					# A copy step that changes files of the bin folder makes the build not incremental too (Invoke-BuildPlan)
					NoIncremental = $isReplaced -or ($copyTime -and (Test-IntermediateOlderThan $evaluation $copyTime))
					Earlier = $earlier.Contains($evaluation.Project)
				})
			}
			$null = $stepChanged.Add($top.Rel)
			$null = $worktreeBuilt.Add($top.Rel)
		}
	} catch {
		$planError = $_.Exception.Message
	}
	return [pscustomobject]@{ Root = $Root; Base = $Base; Changes = $changes.Count; Steps = @($steps); Notes = @($notes); Error = $planError }
}

# ---- Plan records ----
# pump-plan.json in the Git folder of a worktree records, for each top target, what the last successful build plan did
# to its bin folder: { "schema": 1, "targets": { "<Rel or .>": { "bin", "time", "projects" } } }. "bin" names the copy of
# the bin folder from the source checkout (Get-BinIdentity), "time" is the end of the plan, and "projects" are the
# projects that it built for the changes of the branch. A record counts only while the bin folder is the same copy.

function Get-PlanRecordsPath {
	param([string]$Root)
	return Join-Path (Get-CheckoutGitDir $Root) 'pump-plan.json'
}

function Read-PlanRecords {
	param([string]$Root)
	$records = [System.Collections.Hashtable]::new([System.StringComparer]::OrdinalIgnoreCase)
	$file = Get-PlanRecordsPath $Root
	if (-not (Test-Path -LiteralPath $file)) { return $records }
	try { $data = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable } catch { return $records }
	if ($data -and $data['targets'] -is [System.Collections.IDictionary]) {
		foreach ($key in $data['targets'].Keys) { $records[$key] = $data['targets'][$key] }
	}
	return $records
}

# The copy of the bin folder of a top target from the source checkout, as a text, or $null: the baseline commit and the
# time of its record for a baseline, or the "copied" time of a build mark from a copy.
function Get-BinIdentity {
	param([string]$Root, $Entry, [string]$Rel, $Records)
	if ($Entry.baseline) {
		if ($Rel) { return $null }
		$file = Get-Item -LiteralPath (Get-CheckoutBaselinePath $Root) -ErrorAction SilentlyContinue
		if (-not $file) { return $null }
		return "baseline:$((Get-Content -LiteralPath $file.FullName -Raw).Trim())@$($file.LastWriteTimeUtc.Ticks)"
	}
	$record = Get-TargetBuildRecord $Records $Rel
	if (-not $record -or $record['origin'] -ne 'copy') { return $null }
	$copied = Get-TargetBuildTime $record -Key 'copied'
	if (-not $copied) { return $null }
	return "copy:$($copied.Ticks)"
}

# Records the bin folders that a successful build plan changed. A bin folder that is not a copy from the source
# checkout, such as after a build2 step, loses its record.
function Save-PlanRecords {
	param([string]$Root, $Entry, $Plan)
	$planRecords = Read-PlanRecords $Root
	$records = Read-TargetBuilds $Root
	$time = [DateTime]::UtcNow.ToString('o')
	foreach ($group in @($Plan.Steps | Group-Object { $_.Target.Rel })) {
		$rel = $group.Values[0]
		$key = ConvertTo-TargetKey $rel
		$identity = Get-BinIdentity -Root $Root -Entry $Entry -Rel $rel -Records $records
		if (-not $identity) { $planRecords.Remove($key); continue }
		$bin = if ($rel) { Join-Path $Root (Join-Path $rel.Replace('/', [IO.Path]::DirectorySeparatorChar) 'bin') } else { Join-Path $Root 'bin' }
		# The files that plans copied into this copy of the bin folder: those of an earlier record that did not change since,
		# and those of this plan
		$copies = [ordered]@{}
		$previous = $planRecords[$key]
		if ($previous -and $previous['bin'] -eq $identity) {
			foreach ($file in @($previous['copies'])) {
				if (-not $file -or -not $file['path']) { continue }
				$info = [System.IO.FileInfo]::new((Join-Path $bin "$($file['path'])"))
				if ($info.Exists -and $info.LastWriteTimeUtc.Ticks -eq [long]$file['ticks'] -and $info.Length -eq [long]$file['length']) { $copies["$($file['path'])"] = $file }
			}
		}
		if ($Plan.PSObject.Properties['CopiedFiles'] -and $Plan.CopiedFiles.ContainsKey($rel)) {
			foreach ($file in $Plan.CopiedFiles[$rel]) {
				$path = [System.IO.Path]::GetRelativePath($bin, $file.Path)
				$copies[$path] = [ordered]@{ path = $path; ticks = $file.Ticks; length = $file.Length }
			}
		}
		$planRecords[$key] = [ordered]@{
			bin      = $identity
			time     = $time
			files    = (Measure-BinFolder -Path $bin).Count
			copies   = @($copies.Values)
			projects = @($group.Group | Where-Object { $_.Kind -eq 'build' -and -not $_.Earlier } |
				ForEach-Object { [System.IO.Path]::GetRelativePath($Root, $_.Project).Replace('\', '/') })
		}
	}
	$ordered = [ordered]@{}
	foreach ($key in @($planRecords.Keys | Sort-Object)) { $ordered[$key] = $planRecords[$key] }
	$file = Get-PlanRecordsPath $Root
	[ordered]@{ schema = 1; targets = $ordered } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath "$file.tmp" -Encoding UTF8
	Move-Item -LiteralPath "$file.tmp" -Destination $file -Force
}

# The time when pump copied the bin folder of a top target from the source checkout, or $null: the time of the
# baseline-commit record for a baseline, or the "copied" time of a build mark from a copy.
function Get-BinCopyTime {
	param([string]$Root, $Entry, $Target, $Record)
	if ($Entry.baseline) {
		if ($Target.Rel) { return $null }
		$file = Get-Item -LiteralPath (Get-CheckoutBaselinePath $Root) -ErrorAction SilentlyContinue
		if ($file) { return $file.LastWriteTimeUtc }
		return $null
	}
	if (-not $Record -or $Record['origin'] -ne 'copy') { return $null }
	return Get-TargetBuildTime $Record -Key 'copied'
}

# Whether an intermediate assembly of a project, in its obj folder, is missing or older than a time.
function Test-IntermediateOlderThan {
	param($Evaluation, [DateTime]$Time)
	if ($Evaluation.IntermediateAssemblies.Count -eq 0) { return $true }
	foreach ($file in $Evaluation.IntermediateAssemblies) {
		$item = Get-Item -LiteralPath $file -ErrorAction SilentlyContinue
		if (-not $item -or $item.LastWriteTimeUtc -lt $Time) { return $true }
	}
	return $false
}

# Whether the worktree has no obj folder in the folder of a top target: then a build2 run compiles all its projects.
function Test-TargetWithoutObj {
	param([string]$Root, $Target)
	$ErrorActionPreference = "Continue"
	$items = @(git -C $Root -c core.quotepath=off ls-files --others --ignored --exclude-standard --directory -- $Target.Rel 2>$null)
	$ErrorActionPreference = "Stop"
	return -not ($items | Where-Object { $_ -match '(^|/)obj/$' } | Select-Object -First 1)
}

function Format-BuildPlanStep {
	param($Step)
	switch ($Step.Kind) {
		'prebuild' { return "Run the PreBuild item of $($Step.Target.Label): $($Step.Item.Command)" }
		'copy'     { return "Copy the output of $($Step.Dependency.Label) into the bin folder of $($Step.Target.Label) ($($Step.Copies.Count) copy items)" }
		'build'    {
			$mode = if ($Step.NoIncremental) { ', not incremental' } else { '' }
			if ($Step.Earlier) { $mode += ', again: an earlier plan built it' }
			return "Build $([System.IO.Path]::GetRelativePath($Step.Target.Dir, $Step.Project)) of $($Step.Target.Label) ($($Step.Configuration)$mode)"
		}
		'build2'   { return "build2 -Mode $($Step.Mode) for $($Step.Target.Label), for $(($Step.Files | Select-Object -First 3) -join ', ')" }
	}
}

function Show-BuildPlan {
	param($Plan)
	Write-Host ""
	Write-Host "Build plan: $($Plan.Changes) files that the branch changes since $(Get-BaselineShort $Plan.Base)." -ForegroundColor Cyan
	$number = 0
	foreach ($step in $Plan.Steps) {
		$number++
		Write-Host "  $number. $(Format-BuildPlanStep $step)"
		if ($step.Kind -eq 'build2' -and (Test-TargetWithoutObj $Plan.Root $step.Target)) {
			Write-Host "     The worktree has no obj folders in $($step.Target.Label): the run compiles all its projects and its dependencies." -ForegroundColor Yellow
		}
	}
	if ($Plan.Steps.Count -eq 0) { Write-Host "  No steps." }
	foreach ($note in $Plan.Notes) { Write-Host "  Note: $note" -ForegroundColor Yellow }
	if ($Plan.Error) { Write-Host "  Error: $($Plan.Error) pump does not do the steps." -ForegroundColor Red }
}

# Does the steps of a build plan in order, and stops at the first step that fails. Returns $true when all steps pass.
function Invoke-BuildPlan {
	param($Plan)
	if ($Plan.Error) { return $false }
	$build2 = Join-Path $PSScriptRoot '..\build2.ps1'
	$index = 0
	# The top targets whose bin folders a copy step changed in this run, and the files that the copy steps wrote, for
	# the plan records (Save-PlanRecords)
	$copiedTargets = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
	$Plan | Add-Member -NotePropertyName CopiedFiles -NotePropertyValue @{} -Force
	foreach ($step in $Plan.Steps) {
		$index++
		Write-Host ""
		Write-Host "== $index/$($Plan.Steps.Count). $(Format-BuildPlanStep $step) ==" -ForegroundColor Cyan
		$failure = $null
		try {
			switch ($step.Kind) {
				'prebuild' { $failure = Invoke-PreBuildStep $Plan.Root $step }
				'copy' {
					$sourceBin = $step.Dependency.BinDir
					if (-not (Test-Path -LiteralPath $sourceBin -PathType Container)) { $failure = "$($step.Dependency.Label) has no bin folder." }
					else {
						$changedFiles = 0
						if (-not $Plan.CopiedFiles.ContainsKey($step.Target.Rel)) { $Plan.CopiedFiles[$step.Target.Rel] = [System.Collections.Generic.List[object]]::new() }
						foreach ($copy in $step.Copies) {
							$changedFiles += [int](Invoke-DependencyCopyItem $copy $sourceBin $step.Target.BinDir -LocalAfter $step.LocalAfter `
								-DependencyBuilt ([bool]$step.DependencyBuilt) -Owned $step.Owned -Copied $Plan.CopiedFiles[$step.Target.Rel])
						}
						if ($changedFiles -gt 0) { $null = $copiedTargets.Add($step.Target.Rel) }
						else { Write-Host "  The bin folder has this output already." -ForegroundColor DarkGray }
					}
				}
				'build' {
					$arguments = @('build', $step.Project, '--no-dependencies', '-p:CompileUsingReferenceAssemblies=false', '-nologo')
					if ($step.Configuration) { $arguments += @('-c', $step.Configuration) }
					# The copied files can have older times than the obj folder: an incremental build could keep an old output
					if ($step.NoIncremental -or $copiedTargets.Contains($step.Target.Rel)) {
						$arguments += '--no-incremental'
						if (-not $step.NoIncremental) { Write-Host "  Not incremental: a copy step changed the bin folder." -ForegroundColor DarkGray }
					}
					# As in a step of QuickGetLatest (BranchBuildContext.GenerateEnvironmentVariables): the projects read them,
					# for example for the references across submodules (WTG.Dat.Build.Submodules), the build flags of
					# CargoWise, or the version of a package
					$variables = Get-QglBuildVariables $step.Target
					$saved = @{}
					foreach ($name in $variables.Keys) { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
					try {
						foreach ($name in $variables.Keys) { [Environment]::SetEnvironmentVariable($name, $variables[$name]) }
						& dotnet @arguments | Out-Host
						$buildExit = $LASTEXITCODE
					} finally {
						foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
					}
					if ($buildExit -ne 0) { $failure = "dotnet build ended with exit code $buildExit." }
				}
				'build2' {
					& pwsh -NoProfile -File $build2 -WorkDir $Plan.Root -NonInteractive -Mode $step.Mode $step.Target.BuildXml | Out-Host
					if ($LASTEXITCODE -ne 0) { $failure = "build2 ended with exit code $LASTEXITCODE." }
				}
			}
		} catch {
			$failure = $_.Exception.Message
		}
		if ($failure) {
			Write-Host "Step $index failed: $failure" -ForegroundColor Red
			$left = $Plan.Steps.Count - $index
			if ($left -gt 0) { Write-Host "$left steps did not run." -ForegroundColor Yellow }
			return $false
		}
	}
	return $true
}

# The variables of QuickGetLatest that a project build reads: QGL_IS_BUILDING, QGL_VERSION_SUFFIX (prerelease for a
# local run, QGLBuildContext.VersionSuffix), and QGL_BUILD_VERSION from the ReleaseInfo.xml of the top target.
function Get-QglBuildVariables {
	param($Target)
	$variables = @{
		QGL_IS_BUILDING    = 'True'
		QGL_VERSION_SUFFIX = if ($null -ne $env:QGL_VERSION_SUFFIX) { $env:QGL_VERSION_SUFFIX } else { 'prerelease' }
	}
	foreach ($file in @((Join-Path $Target.Dir 'ReleaseInfo.xml'), (Join-Path $Target.Dir 'Enterprise\Product\Main\Enterprise.Main\ReleaseInfo.xml'))) {
		if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { continue }
		try { $version = ([xml](Get-Content -LiteralPath $file -Raw)).SelectSingleNode('//ReleaseInfo/VersionNumber').InnerText.Trim() } catch { $version = $null }
		if ($version) { $variables['QGL_BUILD_VERSION'] = $version }
		break
	}
	return $variables
}

# Runs a PreBuild item in the folder of its target, with the variables of QuickGetLatest. Returns $null, or the cause of
# the failure.
function Invoke-PreBuildStep {
	param([string]$Root, $Step)
	$target = $Step.Target
	# The folder of the Build.xml of the item: the top target or one of its submodules
	$itemDir = if ($Step.Item.Dir) { $Step.Item.Dir } else { $target.Dir }
	$variables = @{
		QGL_GIT_DIR             = $Root
		QGL_ROOT_TARGET_DIR     = $target.Dir
		QGL_TARGET_DIR          = $itemDir
		QGL_OUTPUT_DIR          = $target.BinDir
		QGL_PACKAGE_DIR         = Join-Path $target.Dir 'package'
		QGL_IS_BUILDING         = 'True'
		QGL_BUILD_CONFIGURATION = if ($Step.Item.Configuration) { $Step.Item.Configuration } else { $Step.Configuration }
	}
	$command, $unknown = Expand-QglVariables $Step.Item.Command $variables
	if ($unknown) { return "the command uses the variable $unknown, which pump does not have." }
	$directory = $itemDir
	if ($Step.Item.WorkingDirectory) {
		if ([System.IO.Path]::IsPathRooted($Step.Item.WorkingDirectory)) { return "the working directory '$($Step.Item.WorkingDirectory)' is an absolute path." }
		$expanded, $unknown = Expand-QglVariables $Step.Item.WorkingDirectory $variables
		if ($unknown) { return "the working directory uses the variable $unknown, which pump does not have." }
		$directory = [System.IO.Path]::GetFullPath($expanded, $itemDir)
	}
	# As CommandBuildStep: the first argument names the program, without a shell
	$parts = @(Split-QglCommandLine $command)
	if ($parts.Count -eq 0) { return 'the command is empty.' }
	$program = Resolve-QglProgram -BranchDir $itemDir -Program $parts[0]
	if (-not $program) { return "the program '$($parts[0])' is not in $itemDir or in PATH." }
	$arguments = @(if ($parts.Count -gt 1) { $parts[1..($parts.Count - 1)] })
	$saved = @{}
	foreach ($name in $variables.Keys) { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
	Push-Location -LiteralPath $directory
	try {
		foreach ($name in $variables.Keys) { [Environment]::SetEnvironmentVariable($name, $variables[$name]) }
		& $program @arguments | Out-Host
		$exitCode = $LASTEXITCODE
	} finally {
		Pop-Location
		foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
	}
	if ($exitCode -ne 0) { return "the command ended with exit code $exitCode." }
	return $null
}

# Splits a command line into arguments as QuickGetLatest does (CommandLineParser.SplitCommandLineIntoArguments).
function Split-QglCommandLine {
	param([string]$CommandLine)
	$i = 0
	$length = $CommandLine.Length
	while ($i -lt $length) {
		while ($i -lt $length -and [char]::IsWhiteSpace($CommandLine[$i])) { $i++ }
		if ($i -eq $length) { break }
		$quotes = 0
		$builder = [System.Text.StringBuilder]::new()
		while ($i -lt $length -and (-not [char]::IsWhiteSpace($CommandLine[$i]) -or ($quotes % 2 -ne 0))) {
			$current = $CommandLine[$i]
			if ($current -eq '\') {
				$slashes = 0
				do {
					$null = $builder.Append($CommandLine[$i])
					$i++
					$slashes++
				} while ($i -lt $length -and $CommandLine[$i] -eq '\')
				# An odd number of slashes escapes the quote after them
				if ($i -ge $length -or $CommandLine[$i] -ne '"') { continue }
				if ($slashes % 2 -eq 0) { $quotes++ }
				$null = $builder.Append('"')
				$i++
			} elseif ($current -eq '"') {
				$null = $builder.Append($current)
				$quotes++
				$i++
			} else {
				$null = $builder.Append($current)
				$i++
			}
		}
		# Quotes around an argument without other quotes go away
		if ($quotes -eq 2 -and $builder.Length -ge 2 -and $builder[0] -eq '"' -and $builder[$builder.Length - 1] -eq '"') {
			$null = $builder.Remove(0, 1)
			$null = $builder.Remove($builder.Length - 1, 1)
		}
		if ($builder.Length -gt 0) { $builder.ToString() }
	}
}

# The file of a program as QuickGetLatest finds it (ProcessRunner.ResolveFilePath): a rooted path, or the folder of the
# Build.xml and then PATH, with the extensions of PATHEXT for a name without one. $null when no file exists.
function Resolve-QglProgram {
	param([string]$BranchDir, [string]$Program)
	$extensions = if ([System.IO.Path]::HasExtension($Program)) { @('') } else { @($env:PATHEXT -split ';' | Where-Object { $_ }) }
	$folders = if ([System.IO.Path]::IsPathRooted($Program)) { @('') } else { @(@($BranchDir) + @($env:PATH -split ';' | Where-Object { $_ })) }
	foreach ($folder in $folders) {
		foreach ($extension in $extensions) {
			$candidate = if ($folder) { Join-Path $folder "$Program$extension" } else { "$Program$extension" }
			if (Test-Path -LiteralPath $candidate -PathType Leaf) { return [System.IO.Path]::GetFullPath($candidate) }
		}
	}
	return $null
}
