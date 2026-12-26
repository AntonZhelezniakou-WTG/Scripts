#requires -Version 7.0
<#
.SYNOPSIS
Split the active Windows Terminal pane: Codex on the left, Claude on the right.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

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

if (-not $IsWindows -or -not $env:WT_SESSION) {
	throw 'Run tt from an active Windows Terminal tab.'
}
if ((Get-Location).Provider.Name -ne 'FileSystem') {
	throw 'Run tt from a filesystem directory.'
}

# Resolve everything before changing the layout. Keep the current Codex wrapper.
$terminal = Get-Command wt.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1
$powerShell = Get-Command pwsh.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1
$codex = Get-Command codex -ErrorAction Stop | Select-Object -First 1
$null = Get-Command claude -ErrorAction Stop

Start-ResumeSplit -TerminalPath $terminal.Source -PowerShellPath $powerShell.Source `
	-WorkingDirectory (Get-Location).ProviderPath

& $codex resume
