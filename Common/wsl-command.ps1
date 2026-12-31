#!/usr/bin/env -S pwsh -NoProfile -File
# The .ps1 links must work as scripts in PowerShell and as executables in Bash.
# The extensionless command beside each link handles the platform and arguments.
if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility }
$ErrorActionPreference = 'Stop'
$command = $PSCommandPath -replace '\.ps1$', ''
& $command @args
exit $LASTEXITCODE
