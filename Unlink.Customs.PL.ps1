#Requires -Version 5.1
<#
.SYNOPSIS
    Temporarily unlink the nuget-sourced CargoWise.Customs.PL message DLLs and replace
    them in Bin with locally built versions from a CargoWise.Customs repo / worktree.

.DESCRIPTION
    Run from the ROOT of a CargoWise repository. The script:
      1. Verifies it is being run from the CargoWise repo root.
      2. Edits Build.xml and Directory.Packages.props IN PLACE (no patch file):
           - comments out the net48 PL MessageContracts/MessageDefinitions <Filename> copy
             entries in Build.xml, and
           - adds CWExcludeFromNetCorePackageCopier="true" to the two PL <PackageVersion>
             entries in Directory.Packages.props.
         The edits are regex-based, version-independent and idempotent, so they keep working
         no matter how often the PL package version changes.
      3. Marks Build.xml and Directory.Packages.props skip-worktree so the override never
         lands in a commit (this does NOT touch .gitignore).
      4. Prompts for the CargoWise.Customs repo whose freshly built DLLs to use.
      5. Rebuilds PL\src\PL.sln in that repo to guarantee current DLLs.
      6. Copies the net48 / net8.0 outputs into Bin, Bin\net10.0 and Bin\winzor,
         backing up each replaced file once as <file>.backup.

    Reverse everything with Relink.Customs.PL.ps1.

.PARAMETER CustomsRepo
    Path to the CargoWise.Customs repository / worktree. Prompted for if omitted.

.PARAMETER Configuration
    Build configuration for PL.sln. Defaults to Debug.

.PARAMETER SkipBuild
    Skip rebuilding PL.sln (use the DLLs already present in the Customs repo bin).

.EXAMPLE
    cd C:\git\GitHub\WiseTechGlobal\CargoWise
    d:\GitHub\WiseTechGlobal\Personal\Scripts\Unlink.Customs.PL.ps1
#>
[CmdletBinding()]
param(
    [string]$CustomsRepo,
    [string]$Configuration = 'Debug',
    [switch]$SkipBuild
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
# Make native-command failure handling deterministic across Windows PowerShell 5.1 and
# PowerShell 7+: this script relies on explicit $LASTEXITCODE checks, so disable PS7's
# automatic throw-on-native-non-zero-exit (default $true since 7.3).
$PSNativeCommandUseErrorActionPreference = $false

# ---- shared file lists ------------------------------------------------------
$mods = @('AESAIS','AESPlus','AIS','Common','DocumentHandlingPort','EMCS','EPUAP','ICS','NCTS','SOAP')

function Get-PLFileSet {
    param([switch]$IncludeDepsJson)
    $files = New-Object System.Collections.Generic.List[string]
    foreach ($asm in @('CargoWise.Customs.PL.MessageContracts','CargoWise.Customs.PL.MessageDefinitions')) {
        $files.Add("$asm.dll")
        $files.Add("$asm.pdb")
        $files.Add("$asm.xml")
        if ($IncludeDepsJson) { $files.Add("$asm.deps.json") }
    }
    foreach ($m in $mods) {
        $files.Add("CargoWise.Customs.PL.MessageDefinitions.$m.XmlSerializers.dll")
        $files.Add("CargoWise.Customs.PL.MessageDefinitions.$m.XmlSerializers.pdb")
    }
    return ,$files.ToArray()
}

# ---- helpers ----------------------------------------------------------------
function Write-Step([string]$m) { Write-Host "`n==> $m" -ForegroundColor Cyan }
function Write-Info([string]$m) { Write-Host "    $m" }

function Invoke-Native {
    param([Parameter(Mandatory)][string]$Exe, [string[]]$Arguments)
    & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) { throw "'$Exe $($Arguments -join ' ')' failed (exit code $LASTEXITCODE)." }
}

# Read text preserving content; write back as UTF-8 with BOM (both files use a BOM).
function Get-FileText([string]$Path) { return [System.IO.File]::ReadAllText($Path) }
function Set-FileText([string]$Path, [string]$Text) {
    [System.IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding($true)))
}

function Test-SourcesPresent {
    param([string]$Dir, [string[]]$Files)
    if (-not (Test-Path -LiteralPath $Dir)) { throw "Source folder not found: $Dir (build PL.sln first)" }
    $missing = @()
    foreach ($f in $Files) { if (-not (Test-Path -LiteralPath (Join-Path $Dir $f))) { $missing += $f } }
    if ($missing.Count -gt 0) { throw ("Missing source file(s) in ${Dir}:`n  " + ($missing -join "`n  ")) }
}

function Copy-SetWithBackup {
    param([string]$SourceDir, [string]$DestDir, [string[]]$Files)
    if (-not (Test-Path -LiteralPath $DestDir)) { throw "Destination folder not found: $DestDir" }
    $copied = 0; $backed = 0
    foreach ($f in $Files) {
        $src = Join-Path $SourceDir $f
        $dst = Join-Path $DestDir $f
        if (Test-Path -LiteralPath $dst) {
            $bak = "$dst.backup"
            if (-not (Test-Path -LiteralPath $bak)) { Copy-Item -LiteralPath $dst -Destination $bak -Force; $backed++ }
        }
        Copy-Item -LiteralPath $src -Destination $dst -Force
        $copied++
    }
    Write-Info ("{0}  ->  copied {1}, new backups {2}" -f $DestDir, $copied, $backed)
}

# ---- 1. verify environment and that we are at the CargoWise repo root -------
Write-Step "Verifying environment and current directory"
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw "'git' was not found on PATH."
}
if (-not $SkipBuild -and -not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
    throw "'dotnet' was not found on PATH (needed to rebuild PL.sln; pass -SkipBuild to skip the build)."
}
$RepoRoot = (Get-Location).Path
& git rev-parse --is-inside-work-tree *> $null
if ($LASTEXITCODE -ne 0) { throw "Not inside a git repository. Run this from the CargoWise repo root." }
# Markers that always exist in a CargoWise checkout (Bin is created by the build, so it is
# intentionally NOT a marker - its absence is reported later at copy time instead).
foreach ($marker in @('Build.xml','Directory.Packages.props','Enterprise')) {
    if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot $marker))) {
        throw "'$marker' not found in '$RepoRoot'. This does not look like the CargoWise repo root."
    }
}
Write-Info "Repo root: $RepoRoot"

# ---- 2. edit the two config files in place (version-independent) -----------
Write-Step "Unlinking PL packages in Build.xml and Directory.Packages.props"

$buildXmlPath = Join-Path $RepoRoot 'Build.xml'
$propsPath    = Join-Path $RepoRoot 'Directory.Packages.props'

# 2a. Comment out the net48 PL <Filename> copy entries in Build.xml.
#     (?<!<!-- ) makes it idempotent - already-commented lines are skipped.
$buildText = Get-FileText $buildXmlPath
$buildPattern = '(?<!<!-- )(<Filename\s+CopyFrom="packages\\CargoWise\.Customs\.PL\.(?:MessageContracts|MessageDefinitions)\\lib\\net48">[^<]*</Filename>)'
$buildCount = ([regex]::Matches($buildText, $buildPattern)).Count
if ($buildCount -gt 0) {
    $buildText = [regex]::Replace($buildText, $buildPattern, '<!-- $1 -->')
    Set-FileText $buildXmlPath $buildText
    Write-Info "Build.xml: commented out $buildCount PL net48 <Filename> entr$(if($buildCount -eq 1){'y'}else{'ies'})."
} else {
    Write-Info "Build.xml: already unlinked (no active PL net48 entries)."
}

# 2b. Add CWExcludeFromNetCorePackageCopier="true" to the two PL <PackageVersion> entries.
#     The negative lookahead makes it idempotent regardless of the package Version value.
$propsText = Get-FileText $propsPath
$propsPattern = '(<PackageVersion\s+Include="CargoWise\.Customs\.PL\.(?:MessageContracts|MessageDefinitions)")(?![^>]*CWExcludeFromNetCorePackageCopier)([^>]*?)(\s*/>)'
$propsCount = ([regex]::Matches($propsText, $propsPattern)).Count
if ($propsCount -gt 0) {
    $propsText = [regex]::Replace($propsText, $propsPattern, '$1$2 CWExcludeFromNetCorePackageCopier="true"$3')
    Set-FileText $propsPath $propsText
    Write-Info "Directory.Packages.props: excluded $propsCount PL package(s) from the NetCore/Winzor PackageCopier."
} else {
    Write-Info "Directory.Packages.props: already excluded."
}

# ---- 3. hide the config edits from git -------------------------------------
Write-Step "Marking Build.xml and Directory.Packages.props as skip-worktree"
Invoke-Native git @('update-index', '--skip-worktree', '--', 'Build.xml', 'Directory.Packages.props')
Write-Info "Edits to these two files will no longer show in 'git status'."

# ---- 4. resolve the CargoWise.Customs repo ---------------------------------
Write-Step "CargoWise.Customs source repository"
if ([string]::IsNullOrWhiteSpace($CustomsRepo)) {
    $CustomsRepo = Read-Host "Enter the path to the CargoWise.Customs repo/worktree to source DLLs from"
}
$CustomsRepo = $CustomsRepo.Trim().Trim('"')
if ([string]::IsNullOrWhiteSpace($CustomsRepo)) { throw "No CargoWise.Customs path provided." }
if (-not (Test-Path -LiteralPath $CustomsRepo)) { throw "CargoWise.Customs path not found: $CustomsRepo" }
$sln = Join-Path $CustomsRepo 'PL\src\PL.sln'
if (-not (Test-Path -LiteralPath $sln)) { throw "PL solution not found: $sln" }
Write-Info "Using: $CustomsRepo"

# ---- 5. rebuild PL.sln ------------------------------------------------------
if ($SkipBuild) {
    Write-Step "Skipping PL.sln rebuild (-SkipBuild)"
} else {
    Write-Step "Rebuilding PL.sln ($Configuration) to ensure current DLLs"
    Invoke-Native dotnet @('build', $sln, '-c', $Configuration, '--nologo')
    Write-Info "Build succeeded."
}

# ---- 6. copy outputs into Bin with backups ---------------------------------
Write-Step "Copying PL DLLs into Bin (backing up replaced files as *.backup)"
$net48Src  = Join-Path $CustomsRepo 'PL\bin\net48'
$net80Src  = Join-Path $CustomsRepo 'PL\bin\net8.0'
$binRoot   = Join-Path $RepoRoot 'Bin'
$binNet10  = Join-Path $binRoot 'net10.0'
$binWinzor = Join-Path $binRoot 'winzor'

$net48Files = Get-PLFileSet
$net80Files = Get-PLFileSet -IncludeDepsJson

Test-SourcesPresent -Dir $net48Src -Files $net48Files
Test-SourcesPresent -Dir $net80Src -Files $net80Files
foreach ($d in @($binRoot, $binNet10, $binWinzor)) {
    if (-not (Test-Path -LiteralPath $d)) { throw "Destination folder not found: $d" }
}

Copy-SetWithBackup -SourceDir $net48Src -DestDir $binRoot   -Files $net48Files   # net48  -> Bin
Copy-SetWithBackup -SourceDir $net80Src -DestDir $binNet10  -Files $net80Files   # net8.0 -> Bin\net10.0
Copy-SetWithBackup -SourceDir $net80Src -DestDir $binWinzor -Files $net80Files   # net8.0 -> Bin\winzor

Write-Host "`nDone. Local CargoWise.Customs.PL DLLs are in place and protected from nuget/PackageCopier." -ForegroundColor Green
Write-Host "Run Relink.Customs.PL.ps1 to revert." -ForegroundColor Green
