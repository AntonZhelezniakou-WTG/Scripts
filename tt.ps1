#requires -Version 7.0
<#
.SYNOPSIS
Split the active pane of Windows Terminal or Rex: Codex on the left, Claude on the right.
#>
[CmdletBinding()]
param()

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common/Platform.ps1')
. (Join-Path $PSScriptRoot 'Common/Rex.ps1')

function New-ResumeSplitStartInfo {
	param(
		[Parameter(Mandatory)][string]$TerminalPath,
		[Parameter(Mandatory)][string]$PowerShellPath,
		[Parameter(Mandatory)][string]$WorkingDirectory
	)

	# Encode the directory too: wt treats semicolons as action separators.
	$quotedDirectory = $WorkingDirectory.Replace("'", "''")
	$command = "Set-Location -LiteralPath '$quotedDirectory' -ErrorAction Stop; claude /resume"
	$encodedCommand = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
	$startInfo = [Diagnostics.ProcessStartInfo]::new()
	$startInfo.FileName = $TerminalPath
	$startInfo.UseShellExecute = $false
	foreach ($argument in @(
		'--window', '0',
		'split-pane', '--vertical', '--size', '0.5',
		$PowerShellPath, '-NoLogo', '-NoExit', '-EncodedCommand', $encodedCommand,
		';', 'move-focus', 'left'
	)) {
		$startInfo.ArgumentList.Add($argument)
	}
	return $startInfo
}

function Start-ResumeSplit {
	param(
		[Parameter(Mandatory)][string]$TerminalPath,
		[Parameter(Mandatory)][string]$PowerShellPath,
		[Parameter(Mandatory)][string]$WorkingDirectory
	)

	$startInfo = New-ResumeSplitStartInfo @PSBoundParameters
	$process = [Diagnostics.Process]::Start($startInfo)
	try {
		if (-not $process.WaitForExit(10000)) {
			throw 'Windows Terminal did not acknowledge the split within 10 seconds.'
		}
		if ($process.ExitCode -ne 0) {
			throw "Windows Terminal split failed with exit code $($process.ExitCode)."
		}
	}
	finally { $process.Dispose() }
}

# Rex divides the pane of tt itself, which needs no command line of wt (Common/Rex.ps1).
function Start-RexResumeSplit {
	param(
		[Parameter(Mandatory)][string]$TerminalPath,
		[Parameter(Mandatory)][string]$PowerShellPath,
		[Parameter(Mandatory)][string]$WorkingDirectory
	)

	$null = Add-RexPane -Terminal $TerminalPath -Block $env:REX_BLOCK -Side right -Share 0.5 -Label 'Claude' -Directory $WorkingDirectory `
		-Command $PowerShellPath, '-NoLogo', '-NoExit', '-Command', 'claude /resume'
}

$rex = Get-RexProgram -OwnTab
if (-not $rex -and (-not $IsWindows -or -not $env:WT_SESSION)) {
	throw 'Run tt from an active tab of Windows Terminal or Rex.'
}
if ((Get-Location).Provider.Name -ne 'FileSystem') {
	throw 'Run tt from a filesystem directory.'
}

# Resolve everything before changing the layout. Keep the current Codex wrapper.
$terminal = if ($rex) { $rex } else { (Get-Command wt.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source }
$powerShell = (Get-Command $(if ($IsLinux) { 'pwsh' } else { 'pwsh.exe' }) -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$codex = Get-Command codex -ErrorAction Stop | Select-Object -First 1
$null = Get-Command claude -ErrorAction Stop

$split = @{ TerminalPath = $terminal; PowerShellPath = $powerShell; WorkingDirectory = (Get-Location).ProviderPath }
if ($rex) { Start-RexResumeSplit @split } else { Start-ResumeSplit @split }

& $codex resume
