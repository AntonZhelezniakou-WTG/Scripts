# The tabs and the panes of Rex (Common\Rex.ps1): which console is a pane of Rex, the names and the color marks of the
# tabs, the command lines, the division of a tab with its sizes, the pane of a finish script, and the failures of rex.
# Also the shared functions of Windows Terminal that take this way in Rex: Open-TerminalTab, Split-AgentTab,
# Open-TerminalFinishPane, Open-TerminalFinishTab, Split-Tab of Common\AspectReviewPane.ps1, and Set-BoardTab of board.
#
# A script rex.ps1 of the scratch folder replaces the program rex. It keeps the windows and the panes of one session in
# this process, records each call, and, as the app of Rex does, makes the panes equal some moments after a new pane. So
# the test reaches no Rex server.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'Rex'
$null = Set-TestEnvironment $root
Remove-Item -LiteralPath env:WT_SESSION, env:TERM_PROGRAM -ErrorAction SilentlyContinue
. (Join-Path $testScripts 'Common\common.ps1')

# ---- The program rex of the test ----

$rex = Join-Path $root 'rex.ps1'
[IO.File]::WriteAllText($rex, @'
$global:rexCalls.Add(@($args))
$command = "$($args[0]) $($args[1])"
if ($global:rexFails -and ($args -join ' ') -like $global:rexFails) { Write-Error "`e[31mError:`e[0m no such pane"; exit 3 }
function Get-Option { param($Names) for ($i = 0; $i -lt $global:rexCalls[-1].Count; $i++) { if ($global:rexCalls[-1][$i] -eq '--') { return }; if ($global:rexCalls[-1][$i] -in $Names) { return $global:rexCalls[-1][$i + 1] } } }
function Find-Window { param($Block) $global:rexWindows | Where-Object { @($_.layers[0].blocks.block_id) -contains $Block } }
function Edit-Node {
	param($Node, $Edit)
	if ($Node.split) { & $Edit $Node; Edit-Node $Node.split.before $Edit; Edit-Node $Node.split.after $Edit } else { & $Edit $Node }
}
switch -Wildcard ($command) {
	'window new' {
		$id = "window-0000000$($global:rexWindows.Count + 1)"
		$block = "block-$((++$global:rexBlocks))"
		$global:rexWindows.Add(@{ window_id = $id; label = $args[2]; layers = @(@{ kind = 'tiled'; layout = @{ block_id = $block }; blocks = @(@{ block_id = $block }) }) })
		$global:rexActive = $id
		ConvertTo-Json @{ window_id = $id; block_ids = @($block) }
	}
	'window rename' { (Find-Window $env:REX_BLOCK).label = $args[3] }
	'split *' {
		$target = Get-Option '--block'
		$block = "block-$((++$global:rexBlocks))"
		$side = ($args -like '--split=*')[0].Substring(8)
		$share = [int](Get-Option '--ratio') / 100
		$window = Find-Window $target
		Edit-Node $window.layers[0].layout {
			param($Node)
			if ($Node.block_id -ne $target) { return }
			$Node.Remove('block_id')
			$first = $side -in 'above', 'left'
			$Node.split = @{
				direction = $(if ($side -in 'above', 'below') { 'vertical' } else { 'horizontal' }); ratio = $(if ($first) { $share } else { 1 - $share })
				before = @{ block_id = $(if ($first) { $block } else { $target }) }; after = @{ block_id = $(if ($first) { $target } else { $block }) }
			}
		}
		$window.layers[0].blocks += @{ block_id = $block; label = (Get-Option '--label') }
		$global:rexBalanceIn = 2
		ConvertTo-Json @{ block_ids = @($block) }
	}
	'session inspect' {
		if ($global:rexBalance -and --$global:rexBalanceIn -eq 0) { foreach ($window in $global:rexWindows) { Edit-Node $window.layers[0].layout { param($Node) if ($Node.split) { $Node.split.ratio = 0.5 } } } }
		ConvertTo-Json -Depth 30 @{ active_window_id = $global:rexActive; windows = @($global:rexWindows) }
	}
	'api call' {
		$request = $args[-1] | ConvertFrom-Json
		function Test-Holds { param($Node, $Block) if ($Node.split) { (Test-Holds $Node.split.before $Block) -or (Test-Holds $Node.split.after $Block) } else { $Node.block_id -eq $Block } }
		Edit-Node (Find-Window $request.before_block_id).layers[0].layout {
			param($Node)
			if ($Node.split -and (Test-Holds $Node.split.before $request.before_block_id) -and (Test-Holds $Node.split.after $request.after_block_id)) { $Node.split.ratio = $request.ratio }
		}
		'{}'
	}
	'block close' { $global:rexClosed += $args[2] }
	'focus *' { $global:rexFocus = $args[1] }
	default { Write-Error "Error: unknown command $command"; exit 2 }
}
exit 0
'@)

# A session with two tabs. The tab of this pane has one pane, block-1, and is the active one.
function Reset-TestRex {
	$global:rexCalls = [Collections.Generic.List[object]]::new()
	$global:rexWindows = [Collections.Generic.List[object]]::new()
	$global:rexWindows.Add(@{ window_id = 'window-00000001'; label = 'Window 00000001'; layers = @(@{ kind = 'tiled'; layout = @{ block_id = 'block-1' }; blocks = @(@{ block_id = 'block-1' }) }) })
	$global:rexWindows.Add(@{ window_id = 'window-00000002'; label = 'Other'; layers = @(@{ kind = 'tiled'; layout = @{ block_id = 'block-2' }; blocks = @(@{ block_id = 'block-2' }) }) })
	$global:rexBlocks = 2
	$global:rexActive = 'window-00000001'
	$global:rexBalance = $true
	$global:rexFails = $null
	$global:rexFocus = $null
	$global:rexClosed = @()
}

# The layout of a tab as a text, such as v0.25[block-1, h0.5[block-3, block-4]].
function Get-TestLayout {
	param([object]$Node = $global:rexWindows[0].layers[0].layout)
	if (-not $Node.split) { return $Node.block_id }
	"$($Node.split.direction[0])$([Math]::Round($Node.split.ratio, 2))[$(Get-TestLayout $Node.split.before), $(Get-TestLayout $Node.split.after)]"
}

# The command that the program of a pane runs: the command itself, or the one in the PowerShell that waits for a key.
function Get-TestPaneCommand {
	param([object[]]$Call)
	$items = @($Call | Select-Object -Skip ([Array]::IndexOf($Call, '--') + 1))
	$at = [Array]::IndexOf($items, '-EncodedCommand')
	if ($at -lt 0) { return $items -join ' ' }
	[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($items[$at + 1]))
}

# The text of functions of a script, from its syntax tree.
function Import-TestFunction {
	param([string]$Path, [string[]]$Name)
	$syntax = [Management.Automation.Language.Parser]::ParseFile((Join-Path $testScripts $Path), [ref]$null, [ref]$null)
	@($syntax.FindAll({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -in $Name }, $true)).Extent.Text -join "`n"
}

$env:REX_BLOCK = 'block-1'
# The console of the test is not the one of a pane. A test below calls the real function.
$paneConsole = ${function:Test-RexPaneConsole}
function Test-RexPaneConsole { $true }
$paneOpen = ${function:Test-RexPaneOpen}
function Test-RexPaneOpen { $true }
# Longer than two reads of the layout: the program of the test makes the panes equal at the second one.
$rexQuietMilliseconds = 700

# ---- The terminal and its program ----

Assert-Test 'terminal: a pane of Rex' (Test-RexTerminal) ''
$env:WT_SESSION = 'x'
Assert-Test 'terminal: not a Windows Terminal that a pane of Rex started' (-not (Test-RexTerminal)) ''
Remove-Item -LiteralPath env:WT_SESSION
$env:TERM_PROGRAM = 'vscode'
Assert-Test 'terminal: not a terminal of VS Code' (-not (Test-RexTerminal) -and $null -eq (Get-RexProgram)) ''
$env:TERM_PROGRAM = 'rex'
$env:REX_SERVER = 'x'
$env:REX_BIN_DIR = Join-Path $root 'rexbin'
$ownProgram = Join-Path $env:REX_BIN_DIR $(if ($IsLinux) { 'rex' } else { 'rex.exe' })
# No file has the name of the program: the stub only tells that the program is there.
function Test-Path { param($LiteralPath, $PathType) $LiteralPath -eq $ownProgram }
$found = Get-TerminalProgram
if ($IsLinux) {
	# A server that runs as a service gives its panes no REX_SERVER.
	Remove-Item -LiteralPath env:REX_SERVER
	Assert-Test 'terminal: rex of Linux also without REX_SERVER' ((Get-RexProgram) -ceq (Join-Path $env:REX_BIN_DIR 'rex')) "$(Get-RexProgram)"
	$env:REX_SERVER = 'x'
}
Remove-Item -LiteralPath function:Test-Path
Assert-Test 'terminal: the program of the server comes first' ($found -eq $ownProgram) "$found"
Remove-Item -LiteralPath env:REX_SERVER, env:REX_BIN_DIR, env:TERM_PROGRAM
$block = $env:REX_BLOCK
Remove-Item -LiteralPath env:REX_BLOCK
Assert-Test 'terminal: no program outside Rex' ($null -eq (Get-RexProgram) -and $null -eq (Get-TerminalProgram)) "$(Get-TerminalProgram)"
$env:REX_BLOCK = $block
Assert-Test 'terminal: rex and wt' ((Test-RexProgram '/mnt/c/x/rex.exe') -and (Test-RexProgram '/home/x/rex') -and -not (Test-RexProgram '/mnt/c/x/wt.exe') -and -not (Test-RexProgram $null)) ''

# The console of a pane: the first process under the server is in it. Here, this test takes the place of the server, and
# each child starts with a console of its own: the first process, which starts a second one in its console or in
# another. A process "orphan" has another console and waits until the first process has ended.
if ($IsWindows) {
	$probe = Join-Path $root 'console.ps1'
	[IO.File]::WriteAllText($probe, @"
param([int]`$Server, [string]`$Answer, [string]`$Next)
. '$((Join-Path $testScripts 'Common\Platform.ps1').Replace("'", "''"))'
. '$((Join-Path $testScripts 'Common\Rex.ps1').Replace("'", "''"))'
if (`$Answer.EndsWith('.orphan')) { while ((Get-Process -Id `$PID).Parent) { Start-Sleep -Milliseconds 50 } }
[IO.File]::WriteAllText("`$Answer.tmp", "`$(Test-RexPaneConsole -Servers `$Server)")
[IO.File]::Move("`$Answer.tmp", `$Answer)
if (-not `$Next) { exit }
`$info = [Diagnostics.ProcessStartInfo]::new((Get-Process -Id `$PID).Path)
foreach (`$argument in '-NoProfile', '-File', `$PSCommandPath, `$Server, "`$Answer.`$Next") { `$info.ArgumentList.Add("`$argument") }
`$info.UseShellExecute = `$false
`$info.CreateNoWindow = `$Next -ne 'same'
`$child = [Diagnostics.Process]::Start(`$info)
if (`$Next -ne 'orphan') { `$child.WaitForExit() }
"@)
	$runs = @(foreach ($next in 'same', 'other', 'orphan') { Start-TestPwsh @('-NoProfile', '-File', $probe, "$PID", (Join-Path $root "console-$next"), $next) })
	$ended = @($runs | ForEach-Object { $_.WaitForExit(30000) })
	$orphan = Join-Path $root 'console-orphan.orphan'
	$watch = [Diagnostics.Stopwatch]::StartNew()
	while (-not (Test-Path -LiteralPath $orphan) -and $watch.Elapsed.TotalSeconds -lt 30) { Start-Sleep -Milliseconds 50 }
	$answers = @('console-same', 'console-same.same', 'console-other', 'console-other.other', 'console-orphan', 'console-orphan.orphan' | ForEach-Object { [IO.File]::ReadAllText((Join-Path $root $_)) }) -join ' '
	Assert-Test 'console: a console that a program of the pane opened is not the pane' ($ended -notcontains $false -and $answers -ceq 'True True True False True False') $answers
}
Assert-Test 'console: the pane when no server runs' (& $paneConsole -Servers @()) ''
function Test-RexPaneConsole { $false }
$env:REX_SERVER = 'x'
$env:REX_BIN_DIR = Join-Path $root 'rexbin'
function Test-Path { param($LiteralPath, $PathType) $true }
$found = @($null -ne (Get-TerminalProgram); $null -ne (Get-TerminalProgram -OwnTab); $null -ne (Get-RexProgram -OwnTab)) -join ' '
function Test-RexPaneOpen { $false }
$closed = Get-TerminalProgram
function Test-RexPaneOpen { $true }
Remove-Item -LiteralPath function:Test-Path, env:REX_SERVER, env:REX_BIN_DIR
function Test-RexPaneConsole { $true }
Assert-Test 'console: another console opens tabs, but has no tab of its own' ($found -ceq 'True False False') $found
Assert-Test 'console: another console opens no tab after the end of the pane' ($null -eq $closed) "$closed"
Reset-TestRex
$found = & $paneOpen $rex
$global:rexFails = 'session inspect block-1*'
Assert-Test 'console: rex tells whether the pane is open' ($found -eq $true -and (& $paneOpen $rex) -eq $false) "$found"

# ---- The name of a tab ----

$expected = [ordered]@{ '#00FF00' = '🟩'; '#FF0000' = '🟥'; '#FF8C00' = '🟧'; '#F1FF00' = '🟨'; '#20B2AA' = '🔵'; '#1E90FF' = '🟦'; '#9370DB' = '🟪'; '#A0522D' = '🟫'; '#111111' = '⬛'; '#EEEEEE' = '⬜'; 'red' = ''; '' = '' }
$wrong = @($expected.Keys | Where-Object { (Get-RexColorMark $_) -cne $expected[$_] } | ForEach-Object { "$_ $(Get-RexColorMark $_)" })
Assert-Test 'name: the mark of each color' (-not $wrong.Count) ($wrong -join ', ')
$marks = @((Read-TabColorSettings $null).PSObject.Properties | Where-Object { "$($_.Value)" -match '^#' } | ForEach-Object { Get-RexColorMark $_.Value })
Assert-Test 'name: each color of the commands has a mark' ($marks.Count -ge 5 -and @($marks | Where-Object { -not $_ }).Count -eq 0) ($marks -join ' ')
Assert-Test 'name: the mark and the title' ((Get-RexTabName 'WI1 — Review' '#00FF00') -ceq '🟩 WI1 — Review' -and (Get-RexTabName 'WI1') -ceq 'WI1') (Get-RexTabName 'WI1 — Review' '#00FF00')
Assert-Test 'name: no control characters, and no option' ((Get-RexTabName "-- a`tb`nc`e ") -ceq 'a b c' -and (Get-RexTabName '' '') -ceq '') (Get-RexTabName "-- a`tb`nc`e ")
$long = Get-RexTabName ('x' * 200) '#00FF00'
$pair = Get-RexTabName (('x' * 126) + '🟩' + ('y' * 9))
Assert-Test 'name: at most 128 characters, and no half of a pair' ($long.Length -eq 128 -and $long.EndsWith('x…') -and $pair.EndsWith('x…') -and $pair.Length -eq 127) "$($long.Length) $($pair.Length)"

Reset-TestRex
Assert-Test 'name: a tab without a name of its own' ((Get-RexCurrentName $rex) -ceq '') (Get-RexCurrentName $rex)
$null = Set-RexTabName $rex 'Mine'
$call = $rexCalls[-1] -join '|'
Assert-Test 'name: rex renames the tab of this pane' ($call -ceq 'window|rename|--|Mine' -and (Get-RexCurrentName $rex) -ceq 'Mine') $call
Initialize-RexTabName $rex 'Repo'
$kept = Get-RexCurrentName $rex
Reset-TestRex
Initialize-RexTabName $rex 'Repo'
Assert-Test 'name: clone names only a tab without a name' ($kept -ceq 'Mine' -and (Get-RexCurrentName $rex) -ceq 'Repo') "$kept $(Get-RexCurrentName $rex)"
$global:rexFails = 'session inspect*'
Assert-Test 'name: $null when rex does not tell it' ($null -eq (Get-RexCurrentName $rex)) ''

# ---- Tabs ----

Reset-TestRex
$directory = Join-Path $root 'a b; c'
$null = New-Item -ItemType Directory -Force $directory
Open-TerminalTab -Terminal $rex -Title 'WI1; x' -TabColor '#00FF00' -Directory $directory -Command $testPwsh, '-NoLogo', '-NoExit', '-Command', 'a; b'
$call = $rexCalls[0] -join '|'
$shell = if ($IsLinux) { "/bin/bash|-l|$(Join-Path $testScripts 'Common/wsl-pane.sh')" } else { $testPwsh }
Assert-Test 'tab: in the session of this pane, with the folder and the command unchanged' ($LASTEXITCODE -eq 0 -and $call -ceq "window|new|🟩 WI1; x|--session|block-1|--cwd|$directory|--shell=none|--json|--|$shell|-NoLogo|-NoExit|-Command|a; b") "$LASTEXITCODE $call"
Open-TerminalTab -Terminal $rex -Title 'T' -Directory $directory -Command 'pwsh', '-NoLogo'
Assert-Test 'tab: a shell without a command runs alone' (($rexCalls[-1] -join '|').EndsWith("|--|$(if ($IsLinux) { $shell } else { 'pwsh' })|-NoLogo")) ($rexCalls[-1] -join '|')
Open-TerminalTab -Terminal $rex -Title 'T' -Directory $directory -Command $testPwsh, '-NoProfile', '-Command', "exit 'it''s'.Length"
$text = Get-TestPaneCommand $rexCalls[-1]
Assert-Test 'tab: a command that ends runs in a PowerShell that waits after a failure' ($text.Contains("`$arguments = @('-NoProfile', '-Command', 'exit ''it''''s''.Length')") -and $text.Contains('if ($code)')) $text
Assert-Test 'tab: the keys of before do not end the wait' ($text -match '(?s)while \(\[Console\]::KeyAvailable\) \{ \$null = \[Console\]::ReadKey\(\$true\) \} \} catch \{ \}\n\$null = \[Console\]::ReadKey\(\$true\)') $text
# That PowerShell for real, with the key of the wait replaced: it gives the arguments and the exit code of the command.
$run = [Text.Encoding]::Unicode.GetBytes($text.Replace("`n`$null = [Console]::ReadKey(`$true)", "`nWrite-Host KEY"))
$output = @(& $testPwsh -NoProfile -NonInteractive -EncodedCommand ([Convert]::ToBase64String($run)) *>&1)
Assert-Test 'tab: it keeps the exit code and waits for a key' ($LASTEXITCODE -eq 4 -and "$output" -match 'exit code 4\. Press a key.*KEY') "$LASTEXITCODE $output"
Open-TerminalTab -Terminal $rex -Title 'T' -Directory $directory -Command (Join-Path $root 'no-program'), '-Command', 'x'
$run = [Text.Encoding]::Unicode.GetBytes((Get-TestPaneCommand $rexCalls[-1]).Replace("`n`$null = [Console]::ReadKey(`$true)", "`nWrite-Host KEY"))
$output = @(& $testPwsh -NoProfile -NonInteractive -EncodedCommand ([Convert]::ToBase64String($run)) *>&1)
Assert-Test 'tab: a program that does not start counts as a failure' ($LASTEXITCODE -eq 1 -and "$output" -match 'KEY') "$LASTEXITCODE $output"
$missing = Join-Path $root 'missing/rex'
$answers = @(Invoke-Rex $missing @('ls'); try { Invoke-Rex $missing @('ls') } catch { 'threw' })
Assert-Test 'rex: a program that does not start gives an exit code' ($answers.Count -eq 2 -and $answers[0].Code -eq -1 -and $answers[1].Code -eq -1 -and $answers[0].Text) ($answers | ConvertTo-Json -Compress)
$global:rexFails = 'window new*'
$errorText = @(Open-TerminalTab -Terminal $rex -Title 'T' -Directory $directory -Command $testPwsh, '-NoExit' 2>&1) -join ' '
Assert-Test 'tab: a failure gives its exit code' ($LASTEXITCODE -eq 3) "$LASTEXITCODE $errorText"
$problem = try { Open-TerminalFinishTab -Terminal $rex -Title 'T' -Directory $directory -Command $testPwsh, '-File', 'x.ps1'; '' } catch { $_.Exception.Message }
Assert-Test 'finish tab: a failure is an error' ($problem -ceq 'rex did not open a tab (exit code 3): no such pane') $problem
$global:LASTEXITCODE = 0

# A shell of WSL in a pane of Rex for Windows: wsl.exe starts the pane in the distribution, and rex.exe gets no folder.
# The functions take their way of Linux also in the test on Windows.
& {
	$functions = (Import-TestFunction 'Common/Platform.ps1' 'Get-PaneShell') + "`n" + (Import-TestFunction 'Common/Rex.ps1' 'Get-RexCommand', 'Get-RexDirectoryOption', 'Test-RexOwnSystem')
	. ([scriptblock]::Create($functions.Replace('$IsLinux', '$true').Replace('$PSScriptRoot', "'$((Join-Path $testScripts 'Common').Replace("'", "''"))'")))
	$env:WSL_DISTRO_NAME = 'Test'
	$windows = @(Get-RexCommand '/mnt/c/x/rex.exe' '/home/a b' @('pwsh', '-NoExit')) -join '|'
	$linux = @(Get-RexCommand '/home/x/rex' '/home/a b' @('pwsh', '-NoExit')) -join '|'
	$login = "/bin/bash|-l|$(Join-Path $testScripts 'Common/wsl-pane.sh')|-NoExit"
	Assert-Test 'wsl: the pane of each server' ($windows -ceq "wsl.exe|--distribution|Test|--cd|/home/a b|--exec|$login" -and $linux -ceq $login) "$windows :: $linux"
	Assert-Test 'wsl: only rex of Linux gets the folder' (-not @(Get-RexDirectoryOption '/mnt/c/x/rex.exe' '/home/a b').Count -and (@(Get-RexDirectoryOption '/home/x/rex' '/home/a b') -join '|') -ceq '--cwd|/home/a b') ''
}

# ---- The division of a tab ----

$share = Get-RexPaneShare 7 76
Assert-Test 'share: the rows with the frame of the pane' ([Math]::Abs($share - 10.6 / 79.6) -lt 0.0001 -and (Get-RexPaneShare 50 40) -eq 0.5) "$share"
# Split-AgentTab asks for the rows of this pane, and a test has no window.
function Get-RexPaneRows { 76 }
function Grant-ClaudeFolderTrust { }
Reset-TestRex
$panes = Split-AgentTab -Terminal $rex -Title 'WI1 — Impl' -Directory $directory -CodexCommand @('codex', '-m', 'x') -ClaudeCommand @('claude', '-n', 'y') -Rows 7 -TabColor '#FF8C00' -Program 'Impl' -Waiting 'the test'
Assert-Test 'agents: this pane on the top, Codex on the left, Claude on the right' ((Get-TestLayout) -ceq "v$([Math]::Round($share, 2))[block-1, h0.5[block-3, block-4]]") (Get-TestLayout)
Assert-Test 'agents: the headers of the panes' (($global:rexWindows[0].layers[0].blocks.label -join '|') -ceq 'Codex|Claude') ($global:rexWindows[0].layers[0].blocks.label -join '|')
Assert-Test 'agents: the name of the tab, and the focus stays' ($rexWindows[0].label -ceq '🟧 WI1 — Impl' -and -not $rexFocus -and @($rexCalls | Where-Object { $_ -contains '--focus=false' }).Count -eq 2) "$($rexWindows[0].label) $rexFocus"
Assert-Test 'agents: the start files' ($panes.Left -and $panes.Right) "$($panes | ConvertTo-Json -Compress)"

Reset-TestRex
$solo = Split-AgentTab -Terminal $rex -Title 'UAT' -Directory $directory -ClaudeCommand @('codex', '-m', 'x') -Rows 7 -TabColor '#A0522D' -Program 'UatDoc' -Waiting 'the test'
Assert-Test 'agents: one agent alone, with its own name' ((Get-TestLayout) -ceq "v$([Math]::Round($share, 2))[block-1, block-3]" -and $rexWindows[0].layers[0].blocks[1].label -eq 'Codex' -and -not $solo.Left) "$(Get-TestLayout) $($rexWindows[0].layers[0].blocks[1].label)"

Reset-TestRex
$global:rexFails = 'split --block block-3*'
$problem = try { $null = Split-AgentTab -Terminal $rex -Title 'T' -Directory $directory -CodexCommand @('codex') -ClaudeCommand @('claude') -Rows 7 -TabColor '#FF8C00' -Program 'Impl' -Waiting 'x'; '' } catch { $_.Exception.Message }
Assert-Test 'agents: no pane stays after a failure' ($problem -ceq 'rex did not divide the tab (exit code 3): no such pane' -and ($rexClosed -join ',') -eq 'block-3') "$problem $($rexClosed -join ',')"

# ---- The pane of a finish script ----

Reset-TestRex
Split-RexTab -Terminal $rex -Title 'T' -TabColor '#00FF00' -Rows 7 -TabRows 76 -Focus -Panes @(
	@{ Label = 'Codex'; Directory = $directory; Command = @($testPwsh, '-NoExit') }
	@{ Label = 'Claude'; Directory = $directory; Command = @($testPwsh, '-NoExit') }
)
Assert-Test 'focus: the left agent in the active tab' ($rexFocus -eq 'block-3') "$rexFocus"
Open-TerminalFinishPane -Terminal $rex -Title 'T' -TabColor '#00FF00' -Directory $directory -Command $testPwsh, '-NoProfile', '-File', 'C:\x; y\FinishReview.ps1', 'a;b' -Name 'FinishReview'
$top = [Math]::Round($share, 2)
Assert-Test 'finish pane: under this pane, over Codex, and the top pane keeps its rows' ((Get-TestLayout) -ceq "v$top[block-1, h0.5[v0.6[block-5, block-3], block-4]]") (Get-TestLayout)
$finishCall = @($rexCalls | Where-Object { $_[0] -eq 'split' })[-1]
Assert-Test 'finish pane: its name, the focus, and the arguments unchanged' (($finishCall -join '|').Contains('--label|FinishReview|--focus=true') -and (Get-TestPaneCommand $finishCall).Contains("'C:\x; y\FinishReview.ps1', 'a;b'")) "$($finishCall -join '|')"
# In another tab, neither the division nor the finish pane brings this tab to you.
Reset-TestRex
$global:rexActive = 'window-00000002'
Split-RexTab -Terminal $rex -Title 'T' -Rows 7 -TabRows 76 -Focus -Panes @{ Label = 'Codex'; Directory = $directory; Command = @($testPwsh, '-NoExit') }
Open-RexFinishPane -Terminal $rex -Label 'FinishReview' -Directory $directory -Command $testPwsh, '-File', 'x.ps1'
Assert-Test 'focus: not from another tab' (-not $rexFocus -and @($rexCalls | Where-Object { $_ -contains '--focus=true' }).Count -eq 0) "$rexFocus"
# The user closed the panes of the agents.
$rexAgentPanes = @('block-90', 'block-91')
$problem = try { Open-RexFinishPane -Terminal $rex -Label 'x' -Directory $directory -Command $testPwsh, '-File', 'x.ps1'; '' } catch { $_.Exception.Message }
Assert-Test 'finish pane: an error without a pane of the agents' ($problem -ceq 'the tab has no panes of the agents') $problem
$global:rexFails = 'session inspect*'
$problem = try { Open-RexFinishPane -Terminal $rex -Label 'x' -Directory $directory -Command $testPwsh, '-File', 'x.ps1'; '' } catch { $_.Exception.Message }
Assert-Test 'finish pane: an error when rex does not show the tab' ($problem -ceq 'rex did not show the panes of the tab') $problem

# ---- The top pane of AspectReview, and board ----

# The top pane of AspectReview.
. ([scriptblock]::Create((Import-TestFunction 'Common\AspectReviewPane.ps1' 'Split-Tab', 'Get-PaneShare')))
function Start-Agents { }
Reset-TestRex
$paneRows = 5
$data = [pscustomobject]@{ terminal = $rex; pwsh = $testPwsh; title = 'WI9 — Aspect review'; tabColor = '#00FF00'; leftLabel = 'Codex'; rightLabel = $null; leftFolder = $directory; rightFolder = $directory; leftArguments = @('-NoExit', '-EncodedCommand', 'L'); rightArguments = @('-NoExit', '-EncodedCommand', 'R') }
Split-Tab $data
Assert-Test 'review: the two sessions under the links' ((Get-TestLayout) -ceq "v$([Math]::Round((Get-RexPaneShare 5 76), 2))[block-1, h0.5[block-3, block-4]]" -and $rexWindows[0].label -ceq '🟩 WI9 — Aspect review' -and $rexFocus -eq 'block-3' -and $script:tabRows -eq 76) "$(Get-TestLayout) $($rexWindows[0].label) $rexFocus"
Assert-Test 'review: a session without an agent has no label' ((@($rexCalls | Where-Object { $_[0] -eq 'split' })[1] -notcontains '--label') -and $rexWindows[0].layers[0].blocks[1].label -eq 'Codex') ''

# The tab of board: the name of the board with the mark of the color, and the earlier name at the end.
. ([scriptblock]::Create((Import-TestFunction 'board.ps1' 'Set-BoardTab', 'Reset-BoardTab')))
function Get-RexProgram { $rex }
Reset-TestRex
$global:rexWindows[0].label = 'My tab'
$boardTabColor = '#F1FF00'
$rexTabName = $null
Set-BoardTab 'Team A'
$first = $rexWindows[0].label
Set-BoardTab 'Team B'
$second = $rexWindows[0].label
Reset-BoardTab
Assert-Test 'board: the tab has the name of the board until board ends' ($first -ceq '🟨 Team A' -and $second -ceq '🟨 Team B' -and $rexWindows[0].label -ceq 'My tab') "$first $second $($rexWindows[0].label)"

# ---- aa ----

Set-Alias Get-RexProgram Get-TestRexProgram -Scope Global
function global:Get-TestRexProgram { $rex }
Reset-TestRex
Push-Location -LiteralPath $directory
try {
	& (Join-Path $testScripts 'aa.ps1') 'Team'
	$tab = $rexWindows[-1]
	$layout = Get-TestLayout $tab.layers[0].layout
	$global:rexFails = 'split --block block-9*'
	$problem = try { & (Join-Path $testScripts 'aa.ps1') 'Team'; '' } catch { $_.Exception.Message }
} finally { Pop-Location }
Remove-Item -LiteralPath alias:Get-RexProgram -Force
Assert-Test 'aa: a tab with three columns and a low pane under them' ($tab.label -ceq '🤖 Team' -and $layout -ceq 'v0.88[h0.33[block-3, h0.5[block-5, block-6]], block-4]') "$($tab.label) $layout"
Assert-Test 'aa: no pane stays after a failure' ($problem -ceq 'rex did not divide the tab (exit code 3): no such pane' -and ($rexClosed -join ',') -ceq 'block-9,block-8,block-7') "$problem $($rexClosed -join ',')"

Complete-Test
