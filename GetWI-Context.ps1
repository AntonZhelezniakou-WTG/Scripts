<#
.SYNOPSIS
GetWI-Context is the earlier name of GetContext: it starts GetContext with the same arguments.

.DESCRIPTION
The callers of the earlier name keep working. GetContext -Help describes the command.
#>

#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0)]
	[Alias('WorkItem', 'Job')]
	[string]$Source,
	[switch]$NoLogin,
	[Alias('S')]
	[switch]$Strict,
	[Alias('h')]
	[switch]$Help
)

$ErrorActionPreference = 'Stop'
# Only a forwarder: GetContext.ps1 loads Common\common.ps1 itself, so this script does not load it.
& (Join-Path $PSScriptRoot 'GetContext.ps1') @PSBoundParameters
exit $LASTEXITCODE
