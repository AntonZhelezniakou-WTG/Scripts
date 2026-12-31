# Baseline images of large repositories, and the main copy as the source of the build output (the baselines
# section of Paths.json).
#
# A baseline is a separate clone that only `cwsync run` changes: its default branch is at a commit with a
# build, and its bin folder holds that build. The main copy and all its worktrees use one Git repository,
# the one of the main copy. Their files share ReFS blocks with the baseline: worktrees start as a clone
# copy of it, bin is a clone copy of the baseline bin, and a block sharing pass (BlockClone.cs) makes the
# tracked files that Git wrote again share blocks with the equal files of the baseline.
# The `baseline` command updates the baseline and the main copy. `create` and `branches` make worktrees
# with New-BaselineWorktree, and `pump` and `CWPump` bring a checkout to the baseline commit.
# C:\git\WiseTechGlobal\.Baselines\Plan.md has the design and the measurements.
#
# An entry without a baseline path, such as DevTools, uses the main copy as the source checkout: build2 marks the
# build of each top target there (Common\Targets.ps1), and pump copies the bin folders whose marks are valid for
# the commit of the main copy. Both kinds copy the untracked content of the main copy by its inventory
# (Common\Inventory.ps1), and pump then builds what the branch changes (Common\BuildPlan.ps1).
# C:\git\WiseTechGlobal\.Baselines\Pump-plan.md has that design.

# The entries of the baselines section.
function Get-BaselineEntries {
	return @((Get-PathsConfig).baselines | Where-Object { $_ })
}

# A full path without a trailing separator, for comparisons.
function Get-BaselineNormalizedPath {
	param([string]$Path)
	return [System.IO.Path]::TrimEndingDirectorySeparator([System.IO.Path]::GetFullPath($Path))
}

# The baselines entry of the Git repository of $Path: the repository of the main copy, which its worktrees
# share. $null for other repositories, and for the baseline itself.
function Get-BaselineConfig {
	param([string]$Path = (Get-Location).Path)
	$entries = Get-BaselineEntries
	if (-not $entries) { return $null }
	$ErrorActionPreference = "Continue"
	$common = git -C $Path rev-parse --path-format=absolute --git-common-dir 2>$null
	$gitExit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"
	if ($gitExit -ne 0 -or -not $common) { return $null }
	$common = Get-BaselineNormalizedPath $common
	foreach ($entry in $entries) {
		if ((Get-BaselineNormalizedPath (Join-Path $entry.mainCopy '.git')) -ieq $common) { return $entry }
	}
	return $null
}

# The baselines entry whose baseline contains $Path, or $null.
function Get-BaselineOfPath {
	param([string]$Path = (Get-Location).Path)
	$full = Get-BaselineNormalizedPath $Path
	foreach ($entry in Get-BaselineEntries) {
		if (-not $entry.baseline) { continue }
		$root = Get-BaselineNormalizedPath $entry.baseline
		if ($full -ieq $root -or $full.StartsWith($root + [IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)) { return $entry }
	}
	return $null
}

# Stops the script when $Path is in a baseline: only cwsync and the baseline command change it.
function Assert-NotInBaseline {
	param([string]$Path = (Get-Location).Path)
	$entry = Get-BaselineOfPath $Path
	if (-not $entry) { return }
	Write-Host "Error: '$($entry.baseline)' is the baseline of $($entry.repo). Only cwsync and the baseline command change it." -ForegroundColor Red
	Write-Host "Use the main copy '$($entry.mainCopy)' or one of its worktrees." -ForegroundColor Yellow
	Wait-AnyKey
	exit 1
}

# The ref of the baseline commit in the repository of the main copy.
function Get-BaselineRef {
	param($Baseline)
	return "refs/baseline/$($Baseline.branch)"
}

# The file in the Git folder of the baseline that holds the commit that the baseline command marked as ready.
function Get-BaselineMarkerPath {
	param($Baseline)
	return Join-Path $Baseline.baseline '.git\baseline-ready'
}

# The Git folder of a checkout: .git of the main copy, or .git\worktrees\<name> of a worktree.
function Get-CheckoutGitDir {
	param([string]$Root)
	return (git -C $Root rev-parse --path-format=absolute --git-dir).Replace('/', [IO.Path]::DirectorySeparatorChar)
}

# The file in the Git folder of a checkout that holds the baseline commit whose build its bin has.
function Get-CheckoutBaselinePath {
	param([string]$Root)
	return Join-Path (Get-CheckoutGitDir $Root) 'baseline-commit'
}

function Get-BaselineShort {
	param([string]$Commit)
	return $Commit.Substring(0, [Math]::Min(10, $Commit.Length))
}

# The commit of the baseline. Throws when cwsync runs, or the baseline is not on its branch, or has changed
# tracked files: a change of the baseline would make bin and the tracked files of the copies different.
function Get-BaselineCommit {
	param($Baseline)
	$root = $Baseline.baseline
	if (Get-Process -Name cwsync -ErrorAction SilentlyContinue) { throw "cwsync is running. Wait until it ends." }
	$ErrorActionPreference = "Continue"
	$branch = git -C $root symbolic-ref --short -q HEAD 2>$null
	$commit = git -C $root rev-parse --verify -q HEAD 2>$null
	$changes = @(git -C $root status --porcelain --untracked-files=no 2>$null)
	$statusExit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"
	if (-not $commit) { throw "Cannot read the commit of the baseline '$root'." }
	if ($branch -ne $Baseline.branch) { throw "The baseline '$root' is not on '$($Baseline.branch)'." }
	if ($statusExit -ne 0 -or $changes) { throw "The baseline '$root' has changed tracked files." }
	return $commit
}

# The commit of the baseline when the baseline command marked it as ready, else throws. A cwsync run
# without the baseline command, or a failed run, leaves the commit without the mark.
function Get-ReadyBaselineCommit {
	param($Baseline)
	$commit = Get-BaselineCommit $Baseline
	$marker = Get-BaselineMarkerPath $Baseline
	$ready = if (Test-Path -LiteralPath $marker) { (Get-Content -LiteralPath $marker -Raw).Trim() }
	if ($ready -ne $commit) {
		throw "The baseline commit $(Get-BaselineShort $commit) is not marked as ready. After a cwsync run, run 'baseline -SkipCwSync'."
	}
	return $commit
}

# Keeps the remote of the baseline narrow: origin has thousands of branches, and cwsync needs only the branch of the
# baseline (it reads refs/remotes/origin/HEAD and fetches that branch). A full clone has a refspec with a wildcard: a plain
# git fetch, such as of Fork, then brings all branches, and each read of the refs reads all of them. The function gives
# origin the one refspec of the branch, points origin/HEAD to it, and deletes the other remote-tracking refs in one
# transaction. Each change shows a yellow line. Call it only while cwsync does not run.
function Repair-BaselineRemote {
	param($Baseline)
	$root = $Baseline.baseline
	$branch = $Baseline.branch
	$refspec = "+refs/heads/${branch}:refs/remotes/origin/${branch}"
	$ErrorActionPreference = "Continue"
	$refspecs = @(git -C $root config --local --get-all remote.origin.fetch 2>$null)
	$head = "$(git -C $root symbolic-ref -q refs/remotes/origin/HEAD 2>$null)".Trim()
	$refs = @(git -C $root for-each-ref --format='%(refname)' refs/remotes 2>$null)
	$ErrorActionPreference = "Stop"
	if ($refspecs.Count -ne 1 -or $refspecs[0] -ne $refspec) {
		# One write of the config: another program cannot leave the baseline without a refspec between two writes. cwsync
		# fetches its branch by name: a failure, such as a lock of the config, does not stop the run.
		$ErrorActionPreference = "Continue"
		git -C $root config --local --replace-all remote.origin.fetch $refspec
		$ErrorActionPreference = "Stop"
		if ($LASTEXITCODE -eq 0) {
			Write-Host "The baseline fetched $(if ($refspecs) { $refspecs -join ', ' } else { 'no branch' }): now only $branch." -ForegroundColor Yellow
		} else {
			Write-Host "Warning: cannot set the fetch refspec of the baseline '$root' to $branch only; the next baseline tries again." -ForegroundColor Yellow
		}
	}
	if ($head -ne "refs/remotes/origin/$branch") {
		git -C $root symbolic-ref refs/remotes/origin/HEAD "refs/remotes/origin/$branch"
		if ($LASTEXITCODE -ne 0) { throw "Cannot point origin/HEAD of the baseline '$root' to $branch." }
		Write-Host "origin/HEAD of the baseline pointed to $(if ($head) { $head -replace '^refs/remotes/' } else { 'nothing' }): now to origin/$branch, for cwsync." -ForegroundColor Yellow
	}
	$other = @($refs | Where-Object { $_ -ne "refs/remotes/origin/$branch" -and $_ -ne 'refs/remotes/origin/HEAD' })
	if ($other.Count) {
		# cwsync needs only the refspec and origin/HEAD: a lock of another program, such as Fork, does not stop the run.
		try {
			$count = Remove-RemoteRefs $root $other
			Write-Host "Deleted $count remote-tracking refs of the baseline that cwsync does not need." -ForegroundColor Yellow
		} catch {
			Write-Host "Warning: the $($other.Count) remote-tracking refs of the baseline that cwsync does not need stay: $($_.Exception.Message) Close the programs that use the baseline, such as Fork; the next baseline deletes them." -ForegroundColor Yellow
		}
	}
}

# The URL of the ext transport that runs `git upload-pack <Path>` directly. Git runs the upload-pack of a local
# path through sh.exe, and the MSYS runtime of sh.exe can fail to start: when another MSYS process holds the
# initialization of the shared memory of the user for more than 15 seconds, for example in an LDAP request to the
# domain controller, each new MSYS process stops with "fatal error - add_item (..., "/", ...) failed, errno 1".
# The ext transport splits its command at the spaces: "% " is a space, and "%%" is a percent sign.
function Get-BaselineFetchUrl {
	param([string]$Path)
	return 'ext::git %s ' + $Path.Replace('%', '%%').Replace(' ', '% ')
}

# Fetches the baseline commit to Get-BaselineRef in the repository of the main copy, without sh.exe.
function Update-BaselineRef {
	param($Baseline, [string]$Commit)
	$ref = Get-BaselineRef $Baseline
	$ErrorActionPreference = "Continue"
	git -C $Baseline.mainCopy -c protocol.ext.allow=always fetch --quiet --no-tags --no-auto-maintenance (Get-BaselineFetchUrl $Baseline.baseline) "+refs/heads/$($Baseline.branch):$ref"
	$fetchExit = $LASTEXITCODE
	$fetched = git -C $Baseline.mainCopy rev-parse --verify -q $ref 2>$null
	$ErrorActionPreference = "Stop"
	if ($fetchExit -ne 0 -or $fetched -ne $Commit) { throw "Cannot fetch the baseline commit to '$ref'." }
}

# The dotnet host that runs CloneTree. On this computer, the copy is fast only in this program, not in robocopy,
# pwsh, or an .exe file that a build makes.
# Linux has no baselines (Configuration\Paths.linux.json).
$CloneTreeHost = if ($env:ProgramFiles) { Join-Path $env:ProgramFiles 'dotnet\dotnet.exe' }

# Returns the path of the CloneTree assembly, or $null when this computer cannot build it. The first call after a
# change of CloneTree.cs builds it, in some seconds, to %LOCALAPPDATA%\Scripts\CloneTree\<hash of the file>.
function Get-CloneTreeAssembly {
	$source = Join-Path $PSScriptRoot 'CloneTree.cs'
	if (-not $CloneTreeHost -or -not (Test-Path -LiteralPath $CloneTreeHost -PathType Leaf)) { return $null }
	$folder = Join-Path $env:LOCALAPPDATA "Scripts\CloneTree\$((Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash.Substring(0, 16))"
	$assembly = Join-Path $folder 'CloneTree.dll'
	if (Test-Path -LiteralPath $assembly -PathType Leaf) { return $assembly }
	$work = "$folder.$PID"
	Write-Host "Building CloneTree, the copy program. This occurs once for each version of it..." -ForegroundColor DarkGray
	try {
		$null = New-Item -ItemType Directory -Force $work
		# dotnet takes the SDK version from the global.json of the current folder, such as of CargoWise.
		Push-Location -LiteralPath $work
		try {
			$ErrorActionPreference = "Continue"
			$version = @(& $CloneTreeHost --version 2>$null) -match '^\d+\.\d+\.' | Select-Object -Last 1
			if (-not $version) { throw "no .NET SDK" }
			$framework = "net$(($version -split '\.')[0..1] -join '.')"
			# No .exe file (UseAppHost), and no build server that stays after the build.
			Set-Content -LiteralPath 'CloneTree.csproj' -Value @"
<Project Sdk="Microsoft.NET.Sdk">
	<PropertyGroup>
		<OutputType>Exe</OutputType>
		<TargetFramework>$framework</TargetFramework>
		<RollForward>Major</RollForward>
		<UseAppHost>false</UseAppHost>
		<InvariantGlobalization>true</InvariantGlobalization>
		<DebugType>none</DebugType>
		<NuGetAudit>false</NuGetAudit>
	</PropertyGroup>
</Project>
"@
			Copy-Item -LiteralPath $source -Destination $work
			$output = & $CloneTreeHost build -c Release -o out --nologo -v q -nodeReuse:false -p:UseSharedCompilation=false 2>&1
			if ($LASTEXITCODE -ne 0) { throw (@($output) -match 'error' | Select-Object -First 1) }
		} finally {
			$ErrorActionPreference = "Stop"
			Pop-Location
		}
		# Another process can make the same folder at the same time.
		try { [System.IO.Directory]::Move((Join-Path $work 'out'), $folder) } catch { if (-not (Test-Path -LiteralPath $assembly -PathType Leaf)) { throw } }
		return $assembly
	} catch {
		Write-Host "Cannot build CloneTree: $($_.Exception.Message)" -ForegroundColor Yellow
		return $null
	} finally {
		Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
	}
}

# Copies a folder and keeps the creation and last write times. On a ReFS volume, the copy shares all whole
# clusters with the source. A file with the same size and times stays as it is. The options are those of robocopy.
# CloneTree does the copy, because robocopy takes two to three times as long. robocopy completes a copy that CloneTree
# cannot do, such as of a folder with links, and its exit code tells the result.
function Invoke-BaselineCopy {
	param([string]$Source, [string]$Destination, [string[]]$Options = @())
	$assembly = Get-CloneTreeAssembly
	if ($assembly) {
		$ErrorActionPreference = "Continue"
		& $CloneTreeHost $assembly $Source $Destination @Options | Out-Host
		$copyExit = $LASTEXITCODE
		$ErrorActionPreference = "Stop"
		if ($copyExit -eq 0) { return }
	}
	Write-Host "Copying with robocopy..." -ForegroundColor DarkGray
	$arguments = @($Source, $Destination, '/E', '/COPY:DAT', '/DCOPY:DAT', '/MT:16', '/R:1', '/W:1', '/NFL', '/NDL', '/NP', '/NJH') + $Options
	$ErrorActionPreference = "Continue"
	robocopy @arguments | Out-Host
	$copyExit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"
	# 0..3: files copied, or extra files in the destination. 4 and more: mismatches or failures.
	if ($copyExit -ge 4) { throw "robocopy failed for '$Source' (exit code $copyExit)." }
}

# Deletes a folder. rd is much faster than Remove-Item for many files.
function Remove-BaselineFolder {
	param([string]$Path)
	if (-not (Test-Path -LiteralPath $Path)) { return }
	if ($IsLinux) { & /bin/rm -rf -- $Path 2>&1 | Out-Null } else { cmd.exe /d /c "rd /s /q `"$Path`"" 2>&1 | Out-Null }
	if (Test-Path -LiteralPath $Path) { Write-Host "Cannot delete all of '$Path'. Delete it later." -ForegroundColor Yellow }
}

# Moves a folder on the same volume; returns $false when the user stops. No folder moves while a program has
# a file in it open: the function shows the programs that Get-BlockingProcesses finds, and asks to try again.
# -Fresh: the folder is a fresh copy. Defender scans its files for some time after the copy, and
# Get-BlockingProcesses does not find it, so the move first tries again for 3 minutes without a question.
function Move-BaselineFolder {
	param([string]$Source, [string]$Destination, [string]$Name, [switch]$Fresh)
	$wait = $null
	while ($true) {
		try {
			[System.IO.Directory]::Move($Source, $Destination)
			return $true
		} catch {
			$reason = $_.Exception.GetBaseException().Message
		}
		$blockers = @(Get-BlockingProcesses -FolderPath $Source)
		if ($Fresh -and -not $blockers) {
			if (-not $wait) {
				$wait = [System.Diagnostics.Stopwatch]::StartNew()
				Write-Host "Cannot move $Name yet ($reason). Waiting for the antivirus scan of the copied files, up to 3 minutes..." -ForegroundColor DarkGray
			}
			if ($wait.Elapsed.TotalSeconds -lt 180) {
				Start-Sleep -Seconds 3
				continue
			}
		}
		Write-Host "Cannot move ${Name}: $reason" -ForegroundColor Yellow
		foreach ($process in $blockers) {
			Write-Host "  [$($process.PID)] $($process.Name)  $($process.Detail)" -ForegroundColor Yellow
		}
		# The build servers of dotnet keep the files of a bin folder open after a build. Without handle.exe,
		# Get-BlockingProcesses does not find them: a running build server is enough for the hint.
		$servers = @(Get-Process -Name 'dotnet', 'MSBuild', 'VBCSCompiler' -ErrorAction SilentlyContinue)
		if ($servers.Count -gt 0 -or ($blockers | Where-Object { "$($_.Name)" -match '^(dotnet|MSBuild|VBCSCompiler)(\.exe)?$' })) {
			Write-Host "  A build server can hold the files: 'dotnet build-server shutdown' stops the build servers." -ForegroundColor Yellow
		}
		# An unattended run cannot close a program: it stops here, and does not ask again in this loop.
		if (-not (Confirm-Action "Close the programs that use $Name, then try again?" -Color Yellow -Unattended No)) { return $false }
		$wait = $null
	}
}

# Replaces a folder of a checkout, such as bin, with a clone copy of a source folder. When a program has a file
# in the folder open, the folder cannot move, and stays as it was. When the new folder cannot move into place,
# the old folder moves back. The temporary folders are $TempName.new and $TempName.old.<time> in $GitDir.
# The function does not replace a link.
function Update-CheckoutFolder {
	param([string]$Source, [string]$Folder, [string]$GitDir, [string]$TempName, [string]$Name, [string]$What, [string[]]$CopyOptions = @())
	$current = Get-Item -LiteralPath $Folder -Force -ErrorAction SilentlyContinue
	if ($current -and $current.LinkType) { throw "$Name is a link to '$($current.Target)'. pump does not replace a link." }
	# The temporary folders are in the Git folder of the checkout, on the same volume: Git does not see them.
	$new = Join-Path $GitDir "$TempName.new"
	# A unique name: a program can keep an old folder that rd cannot delete.
	$old = Join-Path $GitDir "$TempName.old.$([DateTime]::UtcNow.Ticks)"
	# The folders of an interrupted or incomplete replacement.
	foreach ($leftover in @(Get-ChildItem -LiteralPath $GitDir -Directory -Filter "$TempName.*" -ErrorAction SilentlyContinue)) {
		Remove-BaselineFolder $leftover.FullName
	}
	Write-Host "Copying $What..." -ForegroundColor Cyan
	try {
		Invoke-BaselineCopy $Source $new -Options $CopyOptions
	} catch {
		Remove-BaselineFolder $new
		throw
	}
	if ((Test-Path -LiteralPath $Folder) -and -not (Move-BaselineFolder $Folder $old $Name)) {
		Remove-BaselineFolder $new
		throw "$Name is in use. It stays as it was."
	}
	$placed = $false
	try {
		$placed = Move-BaselineFolder $new $Folder "the new $Name" -Fresh
	} finally {
		# Also after Ctrl+C: the checkout does not stay without the folder.
		if (-not $placed -and -not (Test-Path -LiteralPath $Folder) -and (Test-Path -LiteralPath $old)) {
			try { [System.IO.Directory]::Move($old, $Folder) } catch { }
		}
	}
	if (-not $placed) {
		if (-not (Test-Path -LiteralPath $Folder)) {
			throw "The new $Name is in '$new', and the old $Name in '$old'. Move one of them to '$Folder'."
		}
		Remove-BaselineFolder $new
		throw "The new $Name cannot move into place. $Name stays as it was."
	}
	if (Test-Path -LiteralPath $old) {
		Write-Host "Deleting the old $Name..." -ForegroundColor DarkGray
		Remove-BaselineFolder $old
	}
}

# Replaces the bin folder of a checkout with a clone copy of the baseline bin: the build of the baseline
# commit only.
function Update-CheckoutBin {
	param($Baseline, [string]$Root)
	Update-CheckoutFolder -Source (Join-Path $Baseline.baseline 'bin') -Folder (Join-Path $Root 'bin') `
		-GitDir (Get-CheckoutGitDir $Root) -TempName 'baseline-bin' -Name 'bin' -What 'the baseline bin'
}

# Copies the content that the main copy owns and cwsync or a build does not create: the items of its inventory
# that pump copies, such as BuildFlags.props or node_modules; the folders and files of mainCopyFolders and
# mainCopyFiles, when an entry still has them; the agent folders; and the agent files that Git does not track in
# the main copy. A local or agent file replaces a file of the checkout only when it is newer, and files that
# only the checkout has stay. A file that Git tracks in the checkout comes from its branch. Without -Inventory,
# the function makes the inventory and asks nothing: pump asks about unknown content.
function Copy-MainCopyContent {
	param($Baseline, [string]$Root, $Inventory)
	$main = $Baseline.mainCopy
	if ((Get-BaselineNormalizedPath $Root) -ieq (Get-BaselineNormalizedPath $main)) { return }
	if (-not $Inventory) { $Inventory = Get-CheckoutInventory -Source $main -Entry $Baseline }
	Copy-InventoryContent -Inventory $Inventory -Root $Root
	foreach ($folder in @($Baseline.mainCopyFolders | Where-Object { $_ })) {
		$source = Join-Path $main $folder
		if (-not (Test-Path -LiteralPath $source -PathType Container)) { continue }
		Write-Host "Copying $folder..." -ForegroundColor Cyan
		Invoke-BaselineCopy $source (Join-Path $Root $folder)
	}
	# The lists of the inventory when the entry has none
	$agentFolderNames = @(if ($Baseline.agentFolders) { $Baseline.agentFolders | Where-Object { $_ } } else { $InventoryDefaultAgentFolders })
	$agentFileNames   = @(if ($Baseline.agentFiles) { $Baseline.agentFiles | Where-Object { $_ } } else { $InventoryDefaultAgentFiles })
	foreach ($folder in $agentFolderNames) {
		$source = Join-Path $main $folder
		if (-not (Test-Path -LiteralPath $source -PathType Container)) { continue }
		Write-Host "Copying $folder..." -ForegroundColor Cyan
		# Not the state of the agents of the main copy: the worktrees of Claude Code are checkouts.
		Invoke-BaselineCopy $source (Join-Path $Root $folder) -Options '/XO', '/XD', 'worktrees', '/XF', '*.lock'
	}

	$pathspecs = @($agentFileNames | ForEach-Object { $_; ":(glob)**/$_" })
	$agentFiles = @()
	if ($pathspecs.Count -gt 0) {
		$ErrorActionPreference = "Continue"
		$agentFiles = @(git -C $main -c core.quotepath=false ls-files --others -- @pathspecs 2>$null)
		$ErrorActionPreference = "Stop"
	}
	$agentFolders = @($agentFolderNames | ForEach-Object { "$_/" })
	$files = @(@($Baseline.mainCopyFiles) + @($agentFiles | Where-Object {
		$file = $_
		-not ($agentFolders | Where-Object { $file.StartsWith($_, [System.StringComparison]::OrdinalIgnoreCase) })
	}) | Where-Object { $_ })
	if (-not $files) { return }
	$ErrorActionPreference = "Continue"
	$tracked = @(git -C $Root -c core.quotepath=false ls-files -- @files 2>$null)
	$ErrorActionPreference = "Stop"
	$copied = 0
	foreach ($file in $files) {
		if ($tracked -contains $file) { continue }
		$source = Join-Path $main $file
		$target = Join-Path $Root $file
		if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { continue }
		# A folder that the branch does not have.
		if (-not (Test-Path -LiteralPath (Split-Path $target -Parent) -PathType Container)) { continue }
		$targetItem = Get-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue
		if ($targetItem -and $targetItem.LastWriteTimeUtc -ge (Get-Item -LiteralPath $source -Force).LastWriteTimeUtc) { continue }
		Copy-Item -LiteralPath $source -Destination $target -Force
		$copied++
	}
	if ($copied) { Write-Host "Copied $copied local and agent files." -ForegroundColor DarkGray }
}

# Compiles BlockClone.cs one time for the session.
function Import-BlockClone {
	if ('BlockClone' -as [type]) { return }
	Add-Type -Path (Join-Path $PSScriptRoot 'BlockClone.cs')
}

# Makes each tracked file of the checkout that is equal to the file of the baseline share its blocks again.
# Without -Verify, the pass reads only the files whose creation time is not the one of the baseline file:
# the files that Git or cwsync wrote after the last pass. Content and last write times do not change.
function Invoke-BlockSharing {
	param($Baseline, [string]$Root, [switch]$Verify)
	Import-BlockClone
	$what = if ($Verify) { ' (the clusters of all files)' } else { '' }
	Write-Host "Sharing blocks with the baseline$what..." -ForegroundColor Cyan
	$stats = [BlockClone]::ReshareTree($Baseline.baseline, $Root, [string[]]@('.git', 'bin'), [bool]$Verify, 8)
	$seconds = $stats.EnumerateSeconds + $stats.ProcessSeconds
	Write-Host ("Shared {0:n0} files ({1:n1} MB) again in {2:n0} s. Unchanged: {3:n0}, shared already: {4:n0}, different: {5:n0}." -f
		$stats.Reshared, ($stats.ResharedBytes / 1MB), $seconds, $stats.Unchanged, $stats.AlreadyShared, ($stats.ContentDiffers + $stats.SizeDiffers)) -ForegroundColor DarkGray
	if ($stats.Busy) { Write-Host "$($stats.Busy) files are open in other programs. The next pass shares them." -ForegroundColor Yellow }
	if ($stats.Failed) {
		Write-Host "$($stats.Failed) files failed:" -ForegroundColor Yellow
		$stats.Failures | Select-Object -First 5 | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }
	}
}

# The baseline commit whose build the bin folder of a checkout has, from its record, or $null.
function Get-CheckoutBaselineCommit {
	param([string]$Root)
	$recordPath = Get-CheckoutBaselinePath $Root
	if (Test-Path -LiteralPath $recordPath) { return (Get-Content -LiteralPath $recordPath -Raw).Trim() }
	return $null
}

# Brings the untracked content of a checkout to the baseline commit, which the checkout must contain: bin
# from the baseline (when it does not have the build of the commit yet, or with -ForceBin), the content of
# the main copy by its inventory, and shared blocks for the tracked files. Then refreshes the Git index, which
# the changed creation times make stale. Returns whether bin got a new copy.
function Sync-BaselineCheckout {
	param($Baseline, [string]$Root, [string]$Commit, [switch]$ForceBin, [switch]$Verify, $Inventory)
	$ErrorActionPreference = "Stop"
	$recordPath = Get-CheckoutBaselinePath $Root
	$recorded = Get-CheckoutBaselineCommit $Root
	$replaced = $false
	if ($ForceBin -or $recorded -ne $Commit) {
		# A build mark of the worktree (build2) does not describe the new bin
		Update-TargetBuilds -Root $Root -Remove @('') | Out-Null
		Update-CheckoutBin $Baseline $Root | Out-Host
		Set-Content -LiteralPath $recordPath -Value $Commit
		$replaced = $true
	} else {
		Write-Host "bin has the build of $(Get-BaselineShort $Commit) already." -ForegroundColor DarkGray
	}
	Copy-MainCopyContent -Baseline $Baseline -Root $Root -Inventory $Inventory | Out-Host
	$ErrorActionPreference = "Continue"
	$before = @(git -C $Root status --porcelain --untracked-files=no 2>$null) -join "`n"
	$ErrorActionPreference = "Stop"
	Invoke-BlockSharing $Baseline $Root -Verify:$Verify | Out-Host
	$ErrorActionPreference = "Continue"
	git -C $Root update-index -q --refresh 2>$null | Out-Null
	$after = @(git -C $Root status --porcelain --untracked-files=no 2>$null) -join "`n"
	$ErrorActionPreference = "Stop"
	if ($after -ne $before) {
		Write-Host "Warning: 'git status' shows other tracked changes after the block sharing pass. Examine them." -ForegroundColor Red
	}
	return $replaced
}

# ---- The main copy as the source checkout ----

# The state of the main copy of an entry without a baseline: ready as a source when it is on the branch of the
# entry and has a build mark. Its commit is the ready commit that pump merges.
function Get-SourceCheckoutState {
	param($Entry)
	$root = Get-BaselineNormalizedPath $Entry.mainCopy
	$ErrorActionPreference = "Continue"
	$branch = "$(git -C $root symbolic-ref --short -q HEAD 2>$null)".Trim()
	$commit = "$(git -C $root rev-parse --verify -q HEAD 2>$null)".Trim()
	$ErrorActionPreference = "Stop"
	# A commit of the main copy that origin does not have would go into each branch that pump merges it into
	$ErrorActionPreference = "Continue"
	$hasOrigin = [bool](git -C $root rev-parse --verify -q "refs/remotes/origin/$($Entry.branch)" 2>$null)
	$pushed = $true
	if ($hasOrigin -and $commit) {
		git -C $root merge-base --is-ancestor $commit "refs/remotes/origin/$($Entry.branch)" 2>$null
		$pushed = $LASTEXITCODE -eq 0
	}
	$ErrorActionPreference = "Stop"
	$records = Read-TargetBuilds $root
	$reason = $null
	if (-not $commit) { $reason = 'git cannot read the commit of the main copy' }
	elseif ($branch -ne $Entry.branch) { $reason = "the main copy is on '$(if ($branch) { $branch } else { 'a detached HEAD' })', not on '$($Entry.branch)'" }
	elseif (-not $pushed) { $reason = "the '$($Entry.branch)' of the main copy has commits that origin/$($Entry.branch) does not have" }
	elseif ($records.Count -eq 0) { $reason = 'the main copy has no build mark: build its targets with build2' }
	return [pscustomobject]@{ Root = $root; Branch = $branch; Commit = $commit; Records = $records; Ready = -not $reason; Reason = $reason }
}

# Whether a checkout keeps its bin folder for a valid bin folder of the main copy. It keeps it when it has that build
# already: the same build mark, and the bin folder without a file that a later build wrote, such as a dotnet build, and
# without fewer files, as after a clean. The copy keeps the times of the files. A mark can outlive its bin folder, for
# example after `git clean -xdf`. The files of the last successful plan in this copy count as its own (Save-PlanRecords).
# It also keeps a current build2 build of the checkout itself (Test-WorktreeOwnBuild), such as from a build2 step.
function Test-CheckoutHasSourceBuild {
	param([string]$Root, $Records, $BuildState)
	$rel = $BuildState.Target.Rel
	$record = Get-TargetBuildRecord $Records $rel
	if ($record -and $record['origin'] -eq 'build2') {
		$worktreeTop = @(Get-TopTargets $Root) | Where-Object { $_.Rel -eq $rel } | Select-Object -First 1
		# The commit of a valid mark has the inputs of the ready commit: the changes that the merge brings are the same
		return [bool]($worktreeTop -and (Test-WorktreeOwnBuild -Root $Root -Target $worktreeTop -TopTargets @(Get-TopTargets $Root) -Record $record -ReadyCommit "$($BuildState.Record['commit'])"))
	}
	if (-not (Test-SameTargetBuild $record $BuildState.Record)) { return $false }
	$bin = if ($rel) { Join-Path $Root (Join-Path $rel.Replace('/', [IO.Path]::DirectorySeparatorChar) 'bin') } else { Join-Path $Root 'bin' }
	if (-not (Test-Path -LiteralPath $bin -PathType Container)) { return $false }
	$time = Get-TargetBuildTime $BuildState.Record
	$files = $record['files']
	$planRecord = Get-TargetBuildRecord (Read-PlanRecords $Root) $rel
	if ($planRecord -and $planRecord['bin'] -eq (Get-BinIdentity -Root $Root -Entry ([pscustomobject]@{}) -Rel $rel -Records $Records)) {
		$planTime = Get-TargetBuildTime $planRecord
		if ($planTime -and (-not $time -or $planTime -gt $time)) { $time = $planTime }
		if ($null -ne $planRecord['files']) { $files = $planRecord['files'] }
	}
	$state = Measure-BinFolder -Path $bin -Time $time
	if ($state.Newer) { return $false }
	return $null -eq $files -or $state.Count -ge [int]$files
}

# The build state of each top target of the main copy for its commit (Get-TargetBuildState).
function Get-SourceBuildStates {
	param($State, $TopTargets)
	# An uncommitted change of the main copy does not count: a build of it would be in the mark (dirty) or in the times
	# of the files of the bin folder
	foreach ($top in $TopTargets) {
		Get-TargetBuildState -Root $State.Root -Target $top -TopTargets $TopTargets -ReadyCommit $State.Commit `
			-Record (Get-TargetBuildRecord $State.Records $top.Rel) -DirtyFiles @()
	}
}

# Shows the source, and for each top target whether its bin folder is valid and what pump does with it in $Root.
function Show-SourceReport {
	param($State, $BuildStates, [string]$Root, [switch]$KeepOwnBuilds)
	$records = if ($Root) { Read-TargetBuilds $Root } else { @{} }
	Write-Host "Source of the build output: $($State.Root) ($($State.Branch) at $(Get-BaselineShort $State.Commit))" -ForegroundColor Cyan
	$empty = 0
	foreach ($buildState in $BuildStates) {
		$label = $buildState.Target.Label
		if ($buildState.Valid) {
			$own     = Get-TargetBuildRecord $records $buildState.Target.Rel
			$current = $Root -and (Test-CheckoutHasSourceBuild -Root $Root -Records $records -BuildState $buildState)
			$action  = if ($current) { 'the worktree has it already' }
				elseif ($KeepOwnBuilds -and $own -and $own['origin'] -eq 'build2') { 'the worktree keeps its own build2 build now' }
				else { 'copy' }
			Write-Host "  valid  $label  (built at $(Get-BaselineShort $buildState.Record['commit']), $($buildState.Record['configuration'])): $action"
		} elseif (-not $buildState.Record -and -not (Test-Path -LiteralPath $buildState.Target.BinDir)) {
			$empty++
		} else {
			Write-Host "  not copied  $label`: $($buildState.Reason)" -ForegroundColor Yellow
		}
	}
	if ($empty) { Write-Host "  $empty top targets have no build output in the main copy." -ForegroundColor DarkGray }
}

# Gives a checkout the valid bin folders of the main copy whose builds it does not have yet (or each valid one with
# -ForceBin), and the untracked content of the main copy by its inventory. Returns Replaced, the Rels of the top
# targets whose bin folders it replaced, and Failed, the labels of those whose replacement failed: a bin folder that
# is in use or that is a link stays as it was, without a build mark.
function Sync-SourceCheckout {
	param($Entry, [string]$Root, $State, $BuildStates, $Inventory, [switch]$ForceBin, [switch]$KeepOwnBuilds)
	$Root = Get-BaselineNormalizedPath $Root
	$gitDir = Get-CheckoutGitDir $Root
	$records = Read-TargetBuilds $Root
	$replaced = [System.Collections.Generic.List[string]]::new()
	$failed = [System.Collections.Generic.List[string]]::new()
	foreach ($buildState in @($BuildStates | Where-Object { $_.Valid })) {
		$rel = $buildState.Target.Rel
		# -KeepOwnBuilds (pump -NoPlan, from pull): the changes of the worktree are stashed, so a build2 build of the
		# worktree with them cannot be checked now
		$own = Get-TargetBuildRecord $records $rel
		if ($KeepOwnBuilds -and $own -and $own['origin'] -eq 'build2') { continue }
		if (-not $ForceBin -and (Test-CheckoutHasSourceBuild -Root $Root -Records $records -BuildState $buildState)) { continue }
		$targetDir = if ($rel) { Join-Path $Root $rel.Replace('/', [IO.Path]::DirectorySeparatorChar) } else { $Root }
		if (-not (Test-Path -LiteralPath $targetDir -PathType Container)) {
			Write-Host "Not copied: the branch has no folder $($buildState.Target.Label)." -ForegroundColor Yellow
			continue
		}
		$link = Get-Item -LiteralPath (Join-Path $targetDir 'bin') -Force -ErrorAction SilentlyContinue
		if ($link -and $link.LinkType) {
			Write-Host "Not copied: the bin folder of $($buildState.Target.Label) is a link to '$($link.Target)'." -ForegroundColor Yellow
			continue
		}
		# A replacement would delete the files that the branch tracks in the bin folder
		$binRel = if ($rel) { "$rel/bin" } else { 'bin' }
		$ErrorActionPreference = "Continue"
		$tracked = @(git -C $Root -c core.quotepath=off ls-files -- ":(literal)$binRel" 2>$null | Select-Object -First 1)
		$ErrorActionPreference = "Stop"
		if ($tracked.Count -gt 0) {
			Write-Host "Not copied: the branch tracks files in the bin folder of $($buildState.Target.Label), such as $($tracked[0])." -ForegroundColor Yellow
			continue
		}
		$hash = [Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($rel.ToLowerInvariant()))).Substring(0, 8)
		# The mark of the old bin goes first: a stop during the copy leaves a bin without a mark, not one with a wrong mark
		Update-TargetBuilds -Root $Root -Remove @($rel) | Out-Null
		try {
			Update-CheckoutFolder -Source $buildState.Target.BinDir -Folder (Join-Path $targetDir 'bin') -GitDir $gitDir `
				-TempName "pump-bin.$hash" -Name "bin of $($buildState.Target.Label)" -What "the bin of $($buildState.Target.Label)" -CopyOptions '/NJS' | Out-Host
		} catch {
			Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
			$failed.Add($buildState.Target.Label)
			continue
		}
		$replaced.Add($rel)
		# A build2 run in the main copy during the copy removes or replaces the mark: the copy can be incomplete
		$now = Get-TargetBuildRecord (Read-TargetBuilds $State.Root) $rel
		if (-not (Test-SameTargetBuild $now $buildState.Record)) {
			Write-Host "The main copy changed the build of $($buildState.Target.Label) during the copy. Its bin folder has no build mark: run pump again after the build." -ForegroundColor Yellow
			Update-TargetBuilds -Root $Root -Remove @($rel) | Out-Null
			continue
		}
		$record = [ordered]@{
			commit        = $buildState.Record['commit']
			configuration = $buildState.Record['configuration']
			dirty         = $false
			time          = $buildState.Record['time']
			origin        = 'copy'
			source        = $State.Root
			copied        = [DateTime]::UtcNow.ToString('o')
			files         = (Measure-BinFolder -Path (Join-Path $targetDir 'bin')).Count
		}
		Update-TargetBuilds -Root $Root -Set @{ $rel = $record } | Out-Null
	}
	Copy-MainCopyContent -Baseline $Entry -Root $Root -Inventory $Inventory | Out-Host
	return [pscustomobject]@{ Replaced = @($replaced); Failed = @($failed) }
}

# Tells that the branch of a new worktree does not contain the commit of the copied bin. The bin then does not match the
# code: pump merges the default branch. A release branch must not get the default branch: its bin comes from cwsync
# (BinBySync, such as of Patchback), or else it stays the bin of the default branch. Fact: such as "'x' does not contain
# the baseline commit abc1234".
function Write-BaselineContainsNote {
	param([string]$Fact, [switch]$ReleaseBranch, [switch]$BinBySync)
	if ($BinBySync) {
		Write-Host "$($Fact): the bin stays the bin of the copy only until cwsync brings the bin of the branch." -ForegroundColor DarkGray
	} elseif ($ReleaseBranch) {
		Write-Host "$($Fact): the bin is the bin of the default branch, not of this release." -ForegroundColor Yellow
	} else {
		Write-Host "$($Fact): bin does not match its code. Run pump to merge it." -ForegroundColor Yellow
	}
}

# Gives a new worktree of an entry without a baseline the valid bin folders and the untracked content of the main
# copy. It asks nothing: pump asks about unknown content. A failure only shows a warning. ReleaseBranch and BinBySync
# as in New-BaselineWorktree. NoBuildOutput copies only the untracked content, such as for the release worktree of
# Patchback: the bin folders of the main copy are builds of the default branch.
function Initialize-SourceWorktree {
	param($Entry, [string]$Path, [switch]$ReleaseBranch, [switch]$BinBySync, [switch]$NoBuildOutput)
	try {
		$state = Get-SourceCheckoutState $Entry
		$inventory = Get-CheckoutInventory -Source $state.Root -Entry $Entry
		$states = @()
		if ($NoBuildOutput) {
			Write-Host 'No build output is copied: the bin folders of the main copy are builds of the default branch.' -ForegroundColor DarkGray
		} elseif ($state.Ready) {
			$states = @(Get-SourceBuildStates $state $inventory.TopTargets)
			Show-SourceReport -State $state -BuildStates $states -Root $Path
		} else {
			Write-Host "No build output is copied: $($state.Reason)." -ForegroundColor Yellow
		}
		$null = Sync-SourceCheckout -Entry $Entry -Root $Path -State $state -BuildStates $states -Inventory $inventory
		$unknown = @($inventory.Items | Where-Object { $_.Kind -eq 'ask' })
		if ($unknown.Count -gt 0) { Write-Host "pump asks about $($unknown.Count) unknown items of the main copy, such as $($unknown[0].Path)." -ForegroundColor DarkGray }
		if ($state.Ready -and -not $NoBuildOutput) {
			$ErrorActionPreference = "Continue"
			git -C $Path merge-base --is-ancestor $state.Commit HEAD 2>$null
			$contains = $LASTEXITCODE -eq 0
			$ErrorActionPreference = "Stop"
			if (-not $contains) { Write-BaselineContainsNote "The branch does not contain $(Get-BaselineShort $state.Commit) of the main copy" -ReleaseBranch:$ReleaseBranch -BinBySync:$BinBySync }
		}
	} catch {
		Write-Host "Warning: the build output and the untracked content of the main copy were not copied: $($_.Exception.Message)" -ForegroundColor Yellow
	}
}

# Creates a worktree of the repository of the main copy at $Path from the baseline: an empty worktree at the
# baseline commit, a clone copy of the baseline with its Git index, and the content of the main copy. Then
# switches to the branch: Git writes only the files that are different from the baseline commit.
# Mode New: a new branch at $StartPoint, or at the baseline commit. Existing: a local branch.
# Track: a new branch that tracks origin/<branch>, which the caller fetched.
# On a failure, offers to delete the worktree and the branch that it created, and throws.
function New-BaselineWorktree {
	param(
		$Baseline,
		[string]$Path,
		[string]$BranchName,
		[ValidateSet('New', 'Existing', 'Track')]
		[string]$Mode,
		[string]$StartPoint,
		# A release branch, such as of Patchback: pump, which merges the default branch, does not fit it.
		[switch]$ReleaseBranch,
		# The caller brings the bin of the branch next, such as Patchback with cwsync.
		[switch]$BinBySync
	)
	$ErrorActionPreference = "Stop"
	try {
		$commit = Get-ReadyBaselineCommit $Baseline
		Update-BaselineRef $Baseline $commit
	} catch {
		Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
		throw
	}
	$repo = $Baseline.mainCopy
	Write-Host "== Creating worktree at '$Path' from the baseline $(Get-BaselineShort $commit) ==" -ForegroundColor Cyan
	$ErrorActionPreference = "Continue"
	git -C $repo worktree add --no-checkout --detach $Path $commit
	$addExit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"
	if ($addExit -ne 0) { throw "git worktree add failed." }
	$state = 'running'
	try {
		Write-Host "Copying the baseline. This takes some minutes..." -ForegroundColor Cyan
		Invoke-BaselineCopy $Baseline.baseline $Path -Options '/XD', (Join-Path $Baseline.baseline '.git')
		Set-Content -LiteralPath (Get-CheckoutBaselinePath $Path) -Value $commit
		# The index of the baseline matches the copied files: Git does not read them again.
		$index = git -C $Path rev-parse --path-format=absolute --git-path index
		Copy-Item -LiteralPath (Join-Path $Baseline.baseline '.git\index') -Destination $index -Force
		$ErrorActionPreference = "Continue"
		$changes = @(git -C $Path status --porcelain --untracked-files=no 2>$null)
		$statusExit = $LASTEXITCODE
		if ($statusExit -ne 0 -or $changes) {
			Write-Host "The index of the baseline does not match. Making the index again..." -ForegroundColor Yellow
			git -C $Path read-tree $commit
			git -C $Path update-index -q --refresh | Out-Null
		}
		$start = if ($StartPoint) { $StartPoint } else { $commit }
		switch ($Mode) {
			'New' { git -C $Path switch -c $BranchName $start }
			'Existing' { git -C $Path switch $BranchName }
			'Track' { git -C $Path switch -c $BranchName --track "origin/$BranchName" }
		}
		$switchExit = $LASTEXITCODE
		$ErrorActionPreference = "Stop"
		if ($switchExit -ne 0) { throw "git switch to '$BranchName' failed." }
		Copy-MainCopyContent $Baseline $Path
		$ErrorActionPreference = "Continue"
		git -C $Path merge-base --is-ancestor $commit HEAD 2>$null
		$contains = $LASTEXITCODE -eq 0
		$ErrorActionPreference = "Stop"
		if (-not $contains) { Write-BaselineContainsNote "'$BranchName' does not contain the baseline commit $(Get-BaselineShort $commit)" -ReleaseBranch:$ReleaseBranch -BinBySync:$BinBySync }
		$state = 'done'
	} catch {
		$state = 'failed'
		Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
		$what = if ($Mode -eq 'Existing') { '' } else { " and the branch '$BranchName'" }
		# An unattended run deletes what it created: its caller cannot use an incomplete worktree.
		# The braces: a "?" can be a part of the name of a variable.
		if (Confirm-Action "Delete the incomplete worktree '$Path'${what}?" -Color Yellow -Unattended Yes) {
			$ErrorActionPreference = "Continue"
			git -C $repo worktree remove --force $Path
			if ($Mode -ne 'Existing') {
				git -C $repo show-ref --verify --quiet "refs/heads/$BranchName"
				if ($LASTEXITCODE -eq 0) { git -C $repo branch -D $BranchName | Out-Null }
			}
			$ErrorActionPreference = "Stop"
		}
		throw
	} finally {
		# Ctrl+C stops the script without the catch block.
		if ($state -eq 'running') {
			Write-Host "Stopped. The worktree '$Path' is incomplete. Delete it with: git worktree remove --force `"$Path`"" -ForegroundColor Yellow
		}
	}
}
