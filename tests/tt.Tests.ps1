# tt: the arguments of the split of Windows Terminal, its failures, and the checks before it. Stubs replace the terminal
# and the agents.
#requires -Version 7.0
$ErrorActionPreference = 'Stop'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile(
	(Join-Path $PSScriptRoot '../tt.ps1'), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors -join "`n") }
foreach ($fn in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
	. ([scriptblock]::Create($fn.Extent.Text))
}

function Assert-Equal($Actual, $Expected) {
	if ($Actual -cne $Expected) { throw "Expected '$Expected', got '$Actual'" }
}

# Decode and execute only the pane's payload, with both commands stubbed.
function Test-PaneCommand {
	param([string]$Directory)
	$info = New-ResumeSplitStartInfo -TerminalPath 'C:\Apps\wt.exe' `
		-PowerShellPath 'C:\Program Files\PowerShell\7\pwsh.exe' -WorkingDirectory $Directory
	Assert-Equal $info.FileName 'C:\Apps\wt.exe'
	Assert-Equal $info.UseShellExecute $false
	$arguments = @($info.ArgumentList)
	Assert-Equal ($arguments[0..5] -join '|') '--window|0|split-pane|--vertical|--size|0.5'
	Assert-Equal $arguments[6] 'C:\Program Files\PowerShell\7\pwsh.exe'
	Assert-Equal ($arguments[7..9] -join '|') '-NoLogo|-NoExit|-EncodedCommand'
	Assert-Equal ($arguments[11..13] -join '|') ';|move-focus|left'
	Assert-Equal $arguments.Count 14
	$payload = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($arguments[10]))
	function Set-Location { param($LiteralPath, $ErrorAction) $script:actualDirectory = $LiteralPath }
	function claude { $script:claudeArguments = @($args) }
	& ([scriptblock]::Create($payload))
	Assert-Equal $script:actualDirectory $Directory
	Assert-Equal ($script:claudeArguments -join '|') '/resume'
}

Test-PaneCommand 'D:\work\repo'
Test-PaneCommand ("D:\space & apostrophe's; [repo]\" + [char]0x0416)
Test-PaneCommand 'D:\'

# Exercise process completion/error handling with harmless, hidden child shells.
$originalBuilder = ${function:New-ResumeSplitStartInfo}
$script:testShell = (Get-Command pwsh.exe -CommandType Application | Select-Object -First 1).Source
try {
	function New-ResumeSplitStartInfo {
		param($TerminalPath, $PowerShellPath, $WorkingDirectory)
		$info = [Diagnostics.ProcessStartInfo]::new()
		$info.FileName = $script:testShell
		$info.UseShellExecute = $false
		$info.CreateNoWindow = $true
		foreach ($argument in @('-NoProfile', '-Command', "exit $script:childExitCode")) {
			$info.ArgumentList.Add($argument)
		}
		return $info
	}
	$script:childExitCode = 0
	Start-ResumeSplit -TerminalPath unused -PowerShellPath unused -WorkingDirectory unused
	$script:childExitCode = 9
	try {
		Start-ResumeSplit -TerminalPath unused -PowerShellPath unused -WorkingDirectory unused
		throw 'Expected process failure'
	}
	catch { Assert-Equal $_.Exception.Message 'Windows Terminal split failed with exit code 9.' }
}
finally { ${function:New-ResumeSplitStartInfo} = $originalBuilder }

# Run the entry point without opening panes or launching agents.
$entry = [scriptblock]::Create(($ast.EndBlock.Statements | Where-Object {
	$_ -isnot [System.Management.Automation.Language.FunctionDefinitionAst]
} | ForEach-Object { $_.Extent.Text }) -join "`n")

function Get-Location {
	[pscustomobject]@{ Provider = @{ Name = $script:provider }; ProviderPath = 'D:\work\repo' }
}
function Get-Command {
	param($Name, $CommandType, $ErrorAction)
	if ($Name -eq $script:missingCommand) { throw "Missing $Name" }
	if ($Name -eq 'codex') {
		return { $script:events.Add('codex ' + ($args -join ' ')) }
	}
	[pscustomobject]@{ Source = "C:\Apps\$Name" }
	[pscustomobject]@{ Source = "C:\Other Apps\$Name" }
}
function Start-ResumeSplit {
	param($TerminalPath, $PowerShellPath, $WorkingDirectory)
	Assert-Equal $WorkingDirectory 'D:\work\repo'
	Assert-Equal $TerminalPath 'C:\Apps\wt.exe'
	Assert-Equal $PowerShellPath 'C:\Apps\pwsh.exe'
	if ($script:splitFails) { throw 'Split failed' }
	$script:events.Add('split')
}

$originalSession = $env:WT_SESSION
try {
	$env:WT_SESSION = 'test-session'
	$script:provider = 'FileSystem'
	$script:events = [Collections.Generic.List[string]]::new()
	$script:missingCommand = ''
	$script:splitFails = $false
	& $entry
	Assert-Equal ($script:events -join '|') 'split|codex resume'

	foreach ($missing in @('wt.exe', 'pwsh.exe', 'codex', 'claude')) {
		$script:missingCommand = $missing
		$script:events.Clear()
		try { & $entry; throw 'Expected preflight failure' }
		catch { Assert-Equal $_.Exception.Message "Missing $missing" }
		Assert-Equal $script:events.Count 0
	}
	$script:missingCommand = ''
	$script:splitFails = $true
	try { & $entry; throw 'Expected split failure' }
	catch { Assert-Equal $_.Exception.Message 'Split failed' }
	Assert-Equal $script:events.Count 0

	$script:provider = 'Registry'
	try { & $entry; throw 'Expected provider failure' }
	catch { Assert-Equal $_.Exception.Message 'Run tt from a filesystem directory.' }
	$env:WT_SESSION = $null
	try { & $entry; throw 'Expected terminal failure' }
	catch { Assert-Equal $_.Exception.Message 'Run tt from an active Windows Terminal tab.' }
}
finally { $env:WT_SESSION = $originalSession }

'All tt tests passed.'
