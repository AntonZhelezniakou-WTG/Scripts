#Requires -Version 5.1
<#
.SYNOPSIS
    Revert Unlink.Customs.PL.ps1: re-link the nuget-sourced CargoWise.Customs.PL DLLs.

.DESCRIPTION
    Run from the ROOT of a CargoWise repository. The script:
      1. Verifies it is being run from the CargoWise repo root.
      2. Runs 'git update-index --no-skip-worktree' on Build.xml and Directory.Packages.props
         so those files are tracked normally again.
      3. Restores Build.xml and Directory.Packages.props to their committed content with
         'git checkout' (discards the local unlink edits - version-independent).
      4. Restores every replaced DLL/PDB/XML/deps.json in Bin, Bin\net10.0 and Bin\winzor
         from its <file>.backup, removing the backup afterwards.

.EXAMPLE
    cd C:\git\GitHub\WiseTechGlobal\CargoWise
    d:\GitHub\WiseTechGlobal\Personal\Scripts\Relink.Customs.PL.ps1
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
# Deterministic native-command handling across Windows PowerShell 5.1 and PowerShell 7+.
$PSNativeCommandUseErrorActionPreference = $false

# ---- shared file lists (must match Unlink.Customs.PL.ps1) -------------------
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

function Restore-SetFromBackup {
    param([string]$DestDir, [string[]]$Files)
    if (-not (Test-Path -LiteralPath $DestDir)) { Write-Info "skip (folder missing): $DestDir"; return }
    $restored = 0; $noBackup = 0
    foreach ($f in $Files) {
        $dst = Join-Path $DestDir $f
        $bak = "$dst.backup"
        if (Test-Path -LiteralPath $bak) {
            Move-Item -LiteralPath $bak -Destination $dst -Force
            $restored++
        } elseif (Test-Path -LiteralPath $dst) {
            $noBackup++
        }
    }
    Write-Info ("{0}  ->  restored {1}, without backup {2}" -f $DestDir, $restored, $noBackup)
}

# ---- 1. verify environment and that we are at the CargoWise repo root -------
Write-Step "Verifying environment and current directory"
if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw "'git' was not found on PATH."
}
$RepoRoot = (Get-Location).Path
& git rev-parse --is-inside-work-tree *> $null
if ($LASTEXITCODE -ne 0) { throw "Not inside a git repository. Run this from the CargoWise repo root." }
foreach ($marker in @('Build.xml','Directory.Packages.props','Enterprise')) {
    if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot $marker))) {
        throw "'$marker' not found in '$RepoRoot'. This does not look like the CargoWise repo root."
    }
}
Write-Info "Repo root: $RepoRoot"

# ---- 2. stop skipping the config files -------------------------------------
Write-Step "Clearing skip-worktree on Build.xml and Directory.Packages.props"
Invoke-Native git @('update-index', '--no-skip-worktree', '--', 'Build.xml', 'Directory.Packages.props')
Write-Info "Both files are tracked normally again."

# ---- 3. restore config files to committed content --------------------------
Write-Step "Restoring Build.xml / Directory.Packages.props to committed content"
Invoke-Native git @('checkout', '--', 'Build.xml', 'Directory.Packages.props')
Write-Info "Local unlink edits discarded."

# ---- 4. restore replaced DLLs from backups ---------------------------------
Write-Step "Restoring replaced DLLs from *.backup"
$binRoot   = Join-Path $RepoRoot 'Bin'
$binNet10  = Join-Path $binRoot 'net10.0'
$binWinzor = Join-Path $binRoot 'winzor'

$net48Files = Get-PLFileSet
$net80Files = Get-PLFileSet -IncludeDepsJson

Restore-SetFromBackup -DestDir $binRoot   -Files $net48Files
Restore-SetFromBackup -DestDir $binNet10  -Files $net80Files
Restore-SetFromBackup -DestDir $binWinzor -Files $net80Files

Write-Host "`nDone. The nuget-sourced CargoWise.Customs.PL DLLs are re-linked and the local override is removed." -ForegroundColor Green
