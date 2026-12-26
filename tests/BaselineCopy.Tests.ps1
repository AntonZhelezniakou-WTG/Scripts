# The copy of a folder tree (Invoke-BaselineCopy in Common\Baseline.ps1): CloneTree gives the same tree as robocopy
# with the same options, and robocopy does the copies that CloneTree cannot do. The temp folder can be on NTFS, so
# the test does not check the shared blocks.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'BaselineCopy'
$null = Set-TestEnvironment $root
# The build of CloneTree goes to the folder of the test.
$env:LOCALAPPDATA = Join-Path $root 'local'
$copy = Copy-TestScripts (Join-Path $root 'scripts')
. (Join-Path $copy 'Common\common.ps1')

$oldTime = [datetime]::new(2020, 1, 2, 3, 4, 5, [DateTimeKind]::Utc)
function New-File {
	param([string]$Path, [string]$Text, [datetime]$Time = $oldTime, [IO.FileAttributes]$Attributes = 'Archive')
	$null = New-Item -ItemType Directory -Force (Split-Path -Parent $Path)
	[IO.File]::WriteAllText($Path, $Text)
	# On this computer, the first read of a new file sets its archive attribute. A copy would thus change the source.
	$null = [IO.File]::ReadAllText($Path)
	[IO.File]::SetCreationTimeUtc($Path, $Time.AddDays(-1))
	[IO.File]::SetLastWriteTimeUtc($Path, $Time)
	[IO.File]::SetAttributes($Path, $Attributes)
}
# One line for each entry of a tree: the path, the attributes, the times, and the content of a file.
function Get-Tree {
	param([string]$Path)
	@(Get-ChildItem -LiteralPath $Path -Recurse -Force | Sort-Object FullName | ForEach-Object {
		$content = if ($_.PSIsContainer) { 'folder' } else { (Get-FileHash -LiteralPath $_.FullName).Hash }
		"$([IO.Path]::GetRelativePath($Path, $_.FullName))|$($_.Attributes)|$($_.CreationTimeUtc.Ticks)|$($_.LastWriteTimeUtc.Ticks)|$content"
	})
}
# Copies with Invoke-BaselineCopy and with robocopy alone to two equal destinations, and compares the trees.
function Assert-SameCopy {
	param([string]$What, [string]$Name, [string[]]$Options = @(), [scriptblock]$Prepare = {})
	$mine = Join-Path $root "$Name.clone"
	$expected = Join-Path $root "$Name.robocopy"
	foreach ($folder in $mine, $expected) { $null = New-Item -ItemType Directory -Force $folder; & $Prepare $folder }
	$output = Invoke-BaselineCopy $source $mine -Options $Options 6>&1 | Out-String
	$null = robocopy $source $expected /E /COPY:DAT /DCOPY:DAT /MT:16 /R:1 /W:1 @Options
	$difference = @(Compare-Object (Get-Tree $expected) (Get-Tree $mine) | ForEach-Object { "$($_.SideIndicator) $($_.InputObject)" })
	Assert-Test $What (-not $difference.Count -and $output -notmatch 'with robocopy' -and @(Get-Tree $mine).Count) "$($difference -join "`n") $output"
}

$source = Join-Path $root 'source'
New-File (Join-Path $source 'a.txt') 'a'
New-File (Join-Path $source 'empty.txt') ''
New-File (Join-Path $source 'large.bin') ('0123456789abcdef' * 20000)
New-File (Join-Path $source 'read-only.txt') 'read-only' -Attributes 'ReadOnly, Archive'
New-File (Join-Path $source 'hidden.txt') 'hidden' -Attributes 'Hidden'
New-File (Join-Path $source 'x.lock') 'lock'
New-File (Join-Path $source "one\two\$([char]0x0444) b.txt") 'b'
New-File (Join-Path $source 'one\worktrees\c.txt') 'c'
New-File (Join-Path $source '.git\config') 'config'
$null = New-Item -ItemType Directory -Force (Join-Path $source 'no files')
foreach ($folder in @(Get-ChildItem -LiteralPath $source -Recurse -Directory -Force)) {
	$folder.CreationTimeUtc = $oldTime.AddDays(-2)
	$folder.LastWriteTimeUtc = $oldTime.AddDays(1)
}

$assembly = Get-CloneTreeAssembly
Assert-Test 'the first call builds CloneTree' ($assembly -and (Test-Path -LiteralPath $assembly)) "$assembly"
Assert-Test 'the build leaves only the folder of the version' (@(Get-ChildItem -LiteralPath (Join-Path $env:LOCALAPPDATA 'Scripts\CloneTree')).Count -eq 1)

Assert-SameCopy 'a copy to a new folder' 'new'
Assert-SameCopy 'a copy without a folder that a full path excludes' 'path' -Options '/XD', (Join-Path $source '.git')
# The destination has files with the same time, newer and older ones, a read-only one, and one that the source does not have.
$existing = {
	param($folder)
	New-File (Join-Path $folder 'a.txt') 'newer' -Time $oldTime.AddDays(5)
	New-File (Join-Path $folder 'large.bin') 'older' -Time $oldTime.AddDays(-5)
	New-File (Join-Path $folder 'read-only.txt') 'older' -Time $oldTime.AddDays(-5) -Attributes 'ReadOnly'
	New-File (Join-Path $folder 'hidden.txt') 'HIDDEN' -Attributes 'Hidden'
	New-File (Join-Path $folder 'one\extra.txt') 'extra'
}
Assert-SameCopy 'a copy over other files' 'over' -Prepare $existing
Assert-SameCopy 'a copy of an agent folder keeps newer files' 'agent' -Options '/NJS', '/XO', '/XD', 'worktrees', '/XF', '*.lock' -Prepare $existing

# A link: CloneTree changes nothing, and robocopy copies the content of its target.
$linked = Join-Path $root 'linked'
New-File (Join-Path $linked 'file.txt') 'file'
$null = New-Item -ItemType Junction -Path (Join-Path $linked 'link') -Target (Join-Path $source 'one')
$target = Join-Path $root 'linked.direct'
$null = & $CloneTreeHost $assembly $linked $target
Assert-Test 'CloneTree does not start a copy with a link' ($LASTEXITCODE -eq 2 -and -not (Test-Path -LiteralPath $target)) "exit $LASTEXITCODE"
$target = Join-Path $root 'linked.copy'
$output = Invoke-BaselineCopy $linked $target 6>&1 | Out-String
Assert-Test 'robocopy copies a folder with a link' ((Test-Path -LiteralPath (Join-Path $target 'link\worktrees\c.txt')) -and $output -match 'with robocopy') $output
$null = & $CloneTreeHost $assembly $source (Join-Path $root 'option') /MIR
Assert-Test 'CloneTree stops at an option that it does not know' ($LASTEXITCODE -eq 2) "exit $LASTEXITCODE"

# A file in use: CloneTree copies the others, and the exit code of robocopy stops the caller.
$target = Join-Path $root 'busy.copy'
$lock = [IO.File]::Open((Join-Path $source 'a.txt'), 'Open', 'Read', 'None')
try {
	$message = ''
	try { $null = Invoke-BaselineCopy $source $target 6>&1 } catch { $message = $_.Exception.Message }
	Assert-Test 'a file in use stops the copy with an error' ($message -match 'robocopy failed' -and (Test-Path -LiteralPath (Join-Path $target 'large.bin'))) $message
} finally { $lock.Dispose() }

$CloneTreeHost = Join-Path $root 'no-dotnet.exe'
$target = Join-Path $root 'fallback.copy'
$null = Invoke-BaselineCopy $source $target 6>&1
Assert-Test 'without dotnet, robocopy does the copy' (-not (Compare-Object (Get-Tree $source) (Get-Tree $target)))

Complete-Test
