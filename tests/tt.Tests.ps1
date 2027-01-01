# tt: the arguments of the split of Windows Terminal, its failures, the split of Rex, and the checks before them. Stubs
# replace the terminals and the agents.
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
$script:testShell = (Get-Command $(if ($IsWindows) { 'pwsh.exe' } else { 'pwsh' }) -CommandType Application | Select-Object -First 1).Source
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
$script:apps = if ($IsWindows) { 'C:\Apps\' } else { '/apps/' }
$entry = [scriptblock]::Create(($ast.EndBlock.Statements | Where-Object {
	$_ -isnot [System.Management.Automation.Language.FunctionDefinitionAst]
} | ForEach-Object { $_.Extent.Text.Replace('$PSScriptRoot', "'$((Split-Path -Parent $PSScriptRoot).Replace("'", "''"))'") }) -join "`n")

function Get-Location {
	[pscustomobject]@{ Provider = @{ Name = $script:provider }; ProviderPath = 'D:\work\repo' }
}
function Get-Command {
	param($Name, $CommandType, $ErrorAction)
	if ($Name -eq $script:missingCommand) { throw "Missing $Name" }
	if ($Name -eq 'codex') {
		return { $script:events.Add('codex ' + ($args -join ' ')) }
	}
	[pscustomobject]@{ Source = "$script:apps$Name" }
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
$originalRex = @(Get-ChildItem env: | Where-Object { $_.Name -like 'REX_*' -or $_.Name -eq 'TERM_PROGRAM' })
try {
	$originalRex | ForEach-Object { Remove-Item -LiteralPath "env:$($_.Name)" }
	$env:WT_SESSION = 'test-session'
	$script:provider = 'FileSystem'
	$script:events = [Collections.Generic.List[string]]::new()
	$script:missingCommand = ''
	$script:splitFails = $false
	# tt divides a tab of Windows Terminal only in Windows.
	if ($IsWindows) {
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
	}
	$env:WT_SESSION = $null
	try { & $entry; throw 'Expected terminal failure' }
	catch { Assert-Equal $_.Exception.Message 'Run tt from an active tab of Windows Terminal or Rex.' }

	# In a pane of Rex: the real Add-RexPane with a stub of the program rex, and no wt.
	$env:REX_BLOCK = 'block-1'
	$script:provider = 'FileSystem'
	$script:splitFails = $false
	$script:missingCommand = 'wt.exe'
	$script:rexCode = 0
	if ($IsLinux) { $env:REX_SERVER = 'test' }
	$rexProgram = "$script:apps$(if ($IsLinux) { 'rex' } else { 'rex.exe' })"
	$rexShell = if ($IsLinux) { "/bin/bash -l $(Join-Path (Split-Path -Parent $PSScriptRoot) 'Common/wsl-pane.sh')" } else { 'C:\Apps\pwsh.exe' }
	$rexStub = {
		. (Join-Path (Split-Path -Parent $PSScriptRoot) 'Common/Platform.ps1')
		. (Join-Path (Split-Path -Parent $PSScriptRoot) 'Common/Rex.ps1')
		function Test-RexPaneConsole { $true }
		function Test-RexPaneOpen { $true }
		function Invoke-Rex {
			param($Terminal, $Arguments)
			$script:events.Add("$Terminal $($Arguments -join ' ')")
			[pscustomobject]@{ Code = $script:rexCode; Result = [pscustomobject]@{ block_ids = @('block-2') }; Text = 'no such pane' }
		}
	}
	# The entry loads the libraries: the stub of rex comes after them.
	$rexEntry = [scriptblock]::Create($entry.ToString().Replace('$rex = Get-RexProgram', ". `$rexStub`n`$rex = Get-RexProgram"))
	$script:events.Clear()
	& $rexEntry
	Assert-Equal ($script:events -join '|') "$rexProgram split --block block-1 --split=right --ratio 50 --label Claude --focus=false --cwd D:\work\repo --shell=none --json -- $rexShell -NoLogo -NoExit -Command claude /resume|codex resume"
	$script:rexCode = 3
	$script:events.Clear()
	try { & $rexEntry; throw 'Expected rex failure' }
	catch { Assert-Equal $_.Exception.Message 'rex did not divide the tab (exit code 3): no such pane' }
	Assert-Equal $script:events.Count 1
}
finally {
	$env:WT_SESSION = $originalSession
	Remove-Item env:REX_BLOCK, env:REX_SERVER -ErrorAction SilentlyContinue
	$originalRex | ForEach-Object { Set-Item -LiteralPath "env:$($_.Name)" -Value $_.Value }
}

'All tt tests passed.'
