# The Windows side of the token of the edi CLI for the scripts in WSL (Get-EdiTokenSource of Common\Pave.ps1). A program
# of Linux cannot read the Windows Credential Manager: pwsh.exe runs this file, which writes the path of the encrypted
# token file, and in the next line its key in base64, or nothing for a missing key. Only the pipe of the caller gets
# them: [Console]::Out keeps the key out of a transcript of PowerShell. The file writes no token.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Platform.ps1')
. (Join-Path $PSScriptRoot 'Pave.ps1')
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$path = Get-EdiTokenPath
$key = Read-EdiTokenKey $path
[Console]::Out.Write("$path`n$(if ($key) { [Convert]::ToBase64String($key) })")
