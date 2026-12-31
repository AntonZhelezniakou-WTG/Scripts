# The part of Invoke-OwnTabCommand that runs in the pwsh.exe of Windows for a script in WSL (Invoke-WslOwnTabCommand of
# Common\TerminalTab.ps1): it finds the tab with the mark through UI Automation and gives wt its commands. The script in
# WSL writes the request to standard input, one line of JSON with mark, title, name, and arguments, and reads one line of
# JSON for each message: waiting (a text for the user), lock (the script answers "locked" or "busy"), unlock, and at the
# end result (code and output of wt) or error (the text of the problem).
$ErrorActionPreference = 'Stop'
[Console]::InputEncoding = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
. (Join-Path $PSScriptRoot 'TerminalTab.ps1')

$request = [Console]::In.ReadLine() | ConvertFrom-Json

function Write-BridgeMessage {
	param([System.Collections.IDictionary]$Message)
	[Console]::Out.WriteLine((ConvertTo-Json -Compress -Depth 5 -InputObject $Message))
	[Console]::Out.Flush()
}

# The script in WSL writes the title with the mark: this process has no console in the tab.
function New-TerminalTabMark { [string]$request.mark }
function Set-TerminalTabTitle { param([string]$Text) }
# Without the tab, wt would divide the tab where the user is: the division stops instead.
function Get-ConsoleFocus { throw 'Windows Terminal shows no tab with the title of this script, such as a tab with a name of your own' }

# The lock of the tabs in Windows, and then the one in WSL.
$enterWindowsLock = ${function:Enter-TerminalTabLock}
$exitWindowsLock = ${function:Exit-TerminalTabLock}
function Enter-TerminalTabLock {
	$lock = & $enterWindowsLock
	if (-not $lock) { return $null }
	Write-BridgeMessage @{ type = 'lock' }
	if ([Console]::In.ReadLine() -eq 'locked') { return $lock }
	& $exitWindowsLock $lock
	$null
}
function Exit-TerminalTabLock {
	param([IDisposable]$Lock)
	if (-not $Lock) { return }
	Write-BridgeMessage @{ type = 'unlock' }
	& $exitWindowsLock $Lock
}

try {
	$wt = (Get-Command wt.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
	$result = Invoke-OwnTabCommand -Terminal $wt -Title $request.title -Arguments @($request.arguments) -Name $request.name -Waiting { param($Text) Write-BridgeMessage @{ type = 'waiting'; text = $Text } }
	Write-BridgeMessage ([ordered]@{ type = 'result'; code = [int]$result.Code; output = @($result.Output) })
} catch {
	Write-BridgeMessage ([ordered]@{ type = 'error'; text = $_.Exception.Message })
	exit 1
}
