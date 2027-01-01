# The tabs and the panes of Rex, a terminal multiplexer. A session of Rex holds windows, which are its tabs, and a
# window holds blocks, which are its panes. The program rex changes them by their IDs, also while you are in another tab
# or in another program. Thus nothing of Common\TerminalTab.ps1 for Windows Terminal is necessary here: no search for
# the tab, no lock, and no window that comes to the front. Common\TerminalTab.ps1 loads this file, and tt and aa load it
# with Common\Platform.ps1 alone. It does nothing at its load.

# ---- The terminal and its program ----

# Whether this console is a pane of Rex. Rex gives its panes REX_BLOCK, the ID of the pane, and takes WT_SESSION away
# from them: a console with both is a Windows Terminal that a pane of Rex started. VS Code gives its terminals the
# variables of the pane that started it too, with a TERM_PROGRAM of its own.
function Test-RexTerminal {
	[bool]$env:REX_BLOCK -and -not $env:WT_SESSION -and $env:TERM_PROGRAM -ne 'vscode'
}

# Whether this console is the one of the pane. A program in the pane can open another console, such as rboard, which
# starts a command in a new window, or an agent, which starts its commands in hidden ones. Such a console gets the
# variables of the pane too, and a command there must not divide or rename the tab of the pane. The first process of a
# pane is a child of the Rex server (Servers), and only the console of the pane has it. $true without a server or
# without the list of the processes. Linux does not check this.
function Test-RexPaneConsole {
	param([int[]]$Servers = @(Get-Process -Name rex -ErrorAction SilentlyContinue | ForEach-Object Id))
	if ($IsLinux -or -not $Servers.Count) { return $true }
	$ids = try { @(Get-ConsoleProcessIds) } catch { @() }
	if (-not $ids.Count) { return $true }
	@($ids | Where-Object { (Get-Process -Id $_ -ErrorAction SilentlyContinue).Parent.Id -in $Servers }).Count -gt 0
}

# The processes of this console in Windows. The function of Windows comes without Add-Type, whose compiler takes about a
# second at its first use.
function Get-ConsoleProcessIds {
	if (-not $script:rexConsoleType) {
		$module = [Reflection.Emit.AssemblyBuilder]::DefineDynamicAssembly('RexConsole', 'Run').DefineDynamicModule('RexConsole')
		$type = $module.DefineType('RexConsole', 'Public')
		$method = $type.DefinePInvokeMethod('GetConsoleProcessList', 'kernel32.dll', 'Public, Static, PinvokeImpl', 'Standard', [uint32], [Type[]]@([uint32[]], [uint32]), 'Winapi', 'Auto')
		$method.SetImplementationFlags('PreserveSig')
		$script:rexConsoleType = $type.CreateType()
	}
	$ids = [uint32[]]::new(256)
	$count = $script:rexConsoleType::GetConsoleProcessList($ids, $ids.Length)
	if ($count -gt 0 -and $count -le $ids.Length) { $ids[0..($count - 1)] | ForEach-Object { [int]$_ } }
}
$rexConsoleType = $null

# Whether the pane of REX_BLOCK is still open. A console that is not the one of the pane can outlive it.
function Test-RexPaneOpen {
	param([string]$Terminal)
	-not (Invoke-Rex $Terminal @('session', 'inspect', $env:REX_BLOCK, '--json')).Code
}

# The program rex of the server of this pane, or $null outside Rex, without the program, and after the end of the pane.
# With OwnTab, also $null in another console that a program of the pane opened (Test-RexPaneConsole): for a command that
# divides or renames its own tab. A shell of WSL in a pane of Rex for Windows gets REX_BLOCK, but not REX_SERVER and not
# REX_BIN_DIR: the pane is on the server of Windows, which only rex.exe reaches. A server of Linux gives its panes
# REX_BIN_DIR, but not always REX_SERVER.
function Get-RexProgram {
	param([switch]$OwnTab)
	if (-not (Test-RexTerminal)) { return $null }
	$paneConsole = Test-RexPaneConsole
	if ($OwnTab -and -not $paneConsole) { return $null }
	$name = if ($IsLinux -and ($env:REX_SERVER -or $env:REX_BIN_DIR)) { 'rex' } else { 'rex.exe' }
	# The program of the server itself comes first. WSL does not get this folder from Windows.
	$path = if ($env:REX_BIN_DIR) { Join-Path $env:REX_BIN_DIR $name }
	if (-not $path -or -not (Test-Path -LiteralPath $path -PathType Leaf)) {
		$path = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty Source
	}
	# The console of the pane ends with the pane. Linux does not tell whether this console is the one of the pane.
	if ($path -and ($IsLinux -or -not $paneConsole) -and -not (Test-RexPaneOpen $path)) { return $null }
	$path
}

# Whether a program of Get-TerminalProgram is rex, and not wt.
function Test-RexProgram {
	param([string]$Terminal)
	[bool]$Terminal -and [IO.Path]::GetFileNameWithoutExtension($Terminal) -eq 'rex'
}

# Whether the program rex starts the panes in the system of this script: not with rex.exe in WSL, which starts them in
# Windows.
function Test-RexOwnSystem {
	param([string]$Terminal)
	-not $IsLinux -or [IO.Path]::GetExtension($Terminal) -ne '.exe'
}

# Runs rex. Returns its exit code (Code), its result from --json or from an API call (Result), and the first line of its
# error (Text). A rex that does not start, such as during its update, has the exit code -1.
function Invoke-Rex {
	param([string]$Terminal, [string[]]$Arguments)
	$ErrorActionPreference = 'Continue'
	# rex writes UTF-8, and a console can have another encoding for the output of programs.
	$encoding = try { [Console]::OutputEncoding } catch { $null }
	try {
		if ($encoding -and $encoding.CodePage -ne 65001) { try { [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false) } catch { } }
		# Without this, a rex that does not start would leave the exit code of an earlier program.
		$global:LASTEXITCODE = -1
		# An empty input: in WSL, rex.exe would take the keys that you type in the pane during the call.
		$output = @(@() | & $Terminal @Arguments 2>&1)
		$code = $LASTEXITCODE
	} catch {
		$output = @($_)
		$code = -1
	} finally {
		if ($encoding -and $encoding.CodePage -ne 65001) { try { [Console]::OutputEncoding = $encoding } catch { } }
	}
	$lines = @($output | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] })
	$problem = @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | ForEach-Object { ("$_" -replace '\x1B\[[0-9;]*m').Trim() } | Where-Object { $_ })
	$result = if (-not $code -and $lines.Count) { try { ($lines -join "`n") | ConvertFrom-Json } catch { $null } }
	[pscustomobject]@{ Code = $code; Result = $result; Text = $(if ($problem.Count) { $problem[0] -replace '^Error:\s*' } else { '' }) }
}

# ---- The name of a tab ----

# The mark of a color, such as #00FF00, for the name of a tab: a colored square, and
# for teal a blue circle, which differs from the blue of a code review. A tab of Rex has no color of its own.
function Get-RexColorMark {
	param([string]$TabColor)
	if ($TabColor -notmatch '^#[0-9A-Fa-f]{6}\z') { return '' }
	$number = [Convert]::ToInt32($TabColor.Substring(1), 16)
	$color = [System.Drawing.Color]::FromArgb(($number -shr 16) -band 255, ($number -shr 8) -band 255, $number -band 255)
	$hue = $color.GetHue()
	$light = $color.GetBrightness()
	$square = if ($color.GetSaturation() -lt 0.15 -or $light -lt 0.1 -or $light -gt 0.95) {
		if ($light -lt 0.5) { 0x2B1B } else { 0x2B1C } # Black, white
	} elseif ($hue -lt 15 -or $hue -ge 345) {
		0x1F7E5 # Red
	} elseif ($hue -lt 45) {
		if ($light -lt 0.45) { 0x1F7EB } else { 0x1F7E7 } # Brown, orange
	} elseif ($hue -lt 75) {
		0x1F7E8 # Yellow
	} elseif ($hue -lt 165) {
		0x1F7E9 # Green
	} elseif ($hue -lt 190) {
		0x1F535 # Teal: a circle
	} elseif ($hue -lt 255) {
		0x1F7E6 # Blue
	} else {
		0x1F7EA # Purple
	}
	[char]::ConvertFromUtf32($square)
}

# The name of a tab for rex: the mark of the color and the title, without control characters, which rex refuses. A name
# has 128 characters at most, and one that starts with a hyphen would be an option of rex.
function Get-RexTabName {
	param([string]$Title, [string]$TabColor)
	$text = (($Title -replace '[\p{Cc}\p{Zl}\p{Zp}]', ' ') -replace '\s+', ' ').Trim() -replace '^[-\s]+'
	$name = @(Get-RexColorMark $TabColor; $text) | Where-Object { $_ } | Join-String -Separator ' '
	if ($name.Length -le 128) { return $name }
	$length = if ([char]::IsHighSurrogate($name[126])) { 126 } else { 127 }
	"$($name.Substring(0, $length))$([char]0x2026)"
}

# The name of the tab of this pane, or an empty text for a tab without a name of its own: Rex calls it "Window" with the
# end of its ID, and shows the title of its program. $null when rex does not tell it.
function Get-RexCurrentName {
	param([string]$Terminal)
	$window = Get-RexWindow (Get-RexView $Terminal)
	if (-not $window) { return $null }
	if ("$($window.label)" -match '^Window [0-9a-f]{8}\z' -and "$($window.window_id)".EndsWith($window.label.Substring(7))) { return '' }
	"$($window.label)"
}

# Gives the tab of this pane a name, which stays until the next name: the titles of the programs do not change it. An
# empty name lets Rex show the title of the program again. rex takes the tab of REX_BLOCK.
function Set-RexTabName {
	param([string]$Terminal, [string]$Name)
	Invoke-Rex $Terminal @('window', 'rename', '--', $Name)
}

# Gives the tab of this pane a name when it has none.
function Initialize-RexTabName {
	param([string]$Terminal, [string]$Name)
	if ((Get-RexCurrentName $Terminal) -ceq '') { $null = Set-RexTabName $Terminal $Name }
}

# ---- New tabs and panes ----

# The command line of a tab or a pane. Rex closes a pane when its program ends, also after an error, and Windows
# Terminal keeps it after an error. So a command without -NoExit runs in a PowerShell that waits for a key after an exit
# code other than 0. A shell without a command stays open by itself. The first item of Command is PowerShell, as in
# Open-TerminalTab.
function Get-RexCommand {
	param([string]$Terminal, [string]$Directory, [string[]]$Command)
	$shell = @(Get-PaneShell -Pwsh $Command[0] -Directory $Directory -Terminal $Terminal)
	$arguments = @($Command | Select-Object -Skip 1)
	$ends = @($arguments | Where-Object { $_ -in '-File', '-Command', '-EncodedCommand' }).Count -and $arguments -notcontains '-NoExit'
	if (-not $ends) { return $shell + $arguments }
	$quoted = @($Command | ForEach-Object { "'" + [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($_) + "'" })
	$lines = @(
		# The start in Common\Platform.ps1.
		if ($IsLinux) { 'Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility' }
		"`$arguments = @($(@($quoted | Select-Object -Skip 1) -join ', '))"
		# A command that does not start counts as an error.
		'$global:LASTEXITCODE = 1'
		# Ctrl+C in the command also stops this PowerShell, which then still runs its finally block.
		"try { & $($quoted[0]) @arguments } finally {"
		'$code = $LASTEXITCODE'
		'if ($code) {'
		'Write-Host "The command ended with exit code $code. Press a key to close the pane." -ForegroundColor Yellow'
		# The keys of before, such as the Enter after the answer y, do not close it: also a key that comes a moment late.
		'[Threading.Thread]::Sleep(500)'
		'try { while ([Console]::KeyAvailable) { $null = [Console]::ReadKey($true) } } catch { }'
		'$null = [Console]::ReadKey($true)'
		'}'
		'exit $code'
		'}'
	)
	$shell + @('-NoLogo', '-NoProfile', '-EncodedCommand', [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($lines -join "`n")))
}

# The option of rex for the folder of a tab or a pane. rex.exe does not know the folders of WSL: wsl.exe --cd of
# Get-PaneShell gives the folder there.
function Get-RexDirectoryOption {
	param([string]$Terminal, [string]$Directory)
	if (-not $Directory -or -not (Test-RexOwnSystem $Terminal)) { return @() }
	@('--cwd', $Directory)
}

# Opens a tab in the session of this pane, and goes to it. Returns the answer of Invoke-Rex.
function Open-RexTab {
	param([string]$Terminal, [string]$Title, [string]$TabColor, [string]$Directory, [string[]]$Command)
	$name = Get-RexTabName $Title $TabColor
	Invoke-Rex $Terminal (@('window', 'new') + @(if ($name) { $name }) + @('--session', $env:REX_BLOCK) + @(Get-RexDirectoryOption $Terminal $Directory) +
		@('--shell=none', '--json', '--') + @(Get-RexCommand $Terminal $Directory $Command))
}

# Divides a pane, and gives the new pane the Share of it at a Side: below, above, right, or left. Label is the text in
# the header of the new pane. Without Focus, the focus stays. Returns the ID of the new pane. Throws when rex fails.
function Add-RexPane {
	param([string]$Terminal, [string]$Block, [string]$Side, [double]$Share, [string]$Label, [string]$Directory, [string[]]$Command, [switch]$Focus)
	$percent = [Math]::Min(99, [Math]::Max(1, [int][Math]::Round($Share * 100)))
	$answer = Invoke-Rex $Terminal (@('split', '--block', $Block, "--split=$Side", '--ratio', "$percent") + @(if ($Label) { '--label', $Label }) +
		@("--focus=$(if ($Focus) { 'true' } else { 'false' })") + @(Get-RexDirectoryOption $Terminal $Directory) + @('--shell=none', '--json', '--') + @(Get-RexCommand $Terminal $Directory $Command))
	$pane = @($answer.Result.block_ids)[0]
	if ($answer.Code -or -not $pane) { throw "rex did not divide the tab (exit code $($answer.Code)): $($answer.Text)" }
	[string]$pane
}

# ---- The sizes of the panes ----

# The session of this pane, as session.view of Rex gives it: active_window_id and windows, or $null.
function Get-RexView {
	param([string]$Terminal)
	(Invoke-Rex $Terminal @('session', 'inspect', $env:REX_BLOCK, '--json')).Result
}

# The window of a view that holds a pane, by default this pane.
function Get-RexWindow {
	param([object]$View, [string]$Block = $env:REX_BLOCK)
	@($View.windows | Where-Object { @($_.layers.blocks.block_id) -contains $Block })[0]
}

# The layout of the panes of a window, without the panes that float over it.
function Get-RexLayout {
	param([object]$Window)
	@($Window.layers | Where-Object { $_.kind -eq 'tiled' })[0].layout
}

# The split of a layout that has one pane in its first part and the other pane in its second part, or $null.
function Find-RexSplit {
	param([object]$Node, [string]$Before, [string]$After)
	if (-not $Node.split) { return }
	$holds = { param($Part, $Block) if ($Part.split) { (& $holds $Part.split.before $Block) -or (& $holds $Part.split.after $Block) } else { $Part.block_id -eq $Block } }
	if ((& $holds $Node.split.before $Before) -and (& $holds $Node.split.after $After)) { return $Node.split }
	Find-RexSplit $Node.split.before $Before $After
	Find-RexSplit $Node.split.after $Before $After
}

# Gives the dividers of a tab their places: each has its Direction, as Rex names it (horizontal between a left and a
# right pane, vertical between an upper and a lower one), the panes Before and After it, and the Share of Before. The
# app of Rex makes the panes of a tab on the screen equal some moments after a pane opens (its setting Autobalance
# Splits), and keeps a divider that was set to another place. So the function sets the dividers, and sets them again
# until they stay.
function Set-RexDividers {
	param([string]$Terminal, [object[]]$Dividers)
	$watch = [Diagnostics.Stopwatch]::StartNew()
	$quiet = [Diagnostics.Stopwatch]::StartNew()
	$wrong = $Dividers
	while ($true) {
		foreach ($divider in $wrong) {
			$request = ConvertTo-Json -Compress -InputObject ([ordered]@{ direction = $divider.Direction; before_block_id = $divider.Before; after_block_id = $divider.After; ratio = $divider.Share })
			$null = Invoke-Rex $Terminal @('api', 'call', '--session', $env:REX_BLOCK, 'session.resize_pane', $request)
			$quiet.Restart()
		}
		if ($quiet.ElapsedMilliseconds -ge $rexQuietMilliseconds -or $watch.ElapsedMilliseconds -ge 5000) { return }
		Start-Sleep -Milliseconds 150
		$layout = Get-RexLayout (Get-RexWindow (Get-RexView $Terminal) $Dividers[0].Before)
		$wrong = @(foreach ($divider in $Dividers) {
			$split = Find-RexSplit $layout $divider.Before $divider.After
			if ($split -and [Math]::Abs($split.ratio - $divider.Share) -gt 0.005) { $divider }
		})
	}
}

# The time without a change of the app after which the dividers stay.
$rexQuietMilliseconds = 900

# The rows that the header, the padding, and the border of a pane take, with half a row for the rounding.
$rexPaneFrameRows = 3.6

# The share of a pane with the given rows in the place of a pane with TabRows rows.
function Get-RexPaneShare {
	param([double]$Rows, [int]$TabRows)
	[Math]::Min(0.5, [Math]::Max(0.02, ($Rows + $rexPaneFrameRows) / ([Math]::Max(1, $TabRows) + $rexPaneFrameRows)))
}

# The rows of this pane. A new pane has 80 columns and 24 rows until the app of Rex shows it, some moments later.
# Without an app that shows the tab, the rows are an estimate.
function Get-RexPaneRows {
	$watch = [Diagnostics.Stopwatch]::StartNew()
	while ($true) {
		$size = try { $Host.UI.RawUI.WindowSize } catch { $null }
		if ($size.Height -gt 0 -and ($size.Width -ne 80 -or $size.Height -ne 24)) { return $size.Height }
		if (-not $size.Height -or $watch.ElapsedMilliseconds -ge 2000) { return 40 }
		Start-Sleep -Milliseconds 50
	}
}

# The rows under the top pane that a finish script needs in Rex in addition to those in Windows Terminal: its pane gets
# 60% of these rows, and its frame takes more of them.
$rexFinishMoreRows = 6

# ---- The tab of the agents ----

# The panes of the agents under this pane (Split-RexTab), from left to right.
$rexAgentPanes = @()

# Divides the tab of this pane: this pane stays on the top with its Rows of TabRows, and the Panes go below it, side by
# side. Each pane has Label, Directory, and Command. With Focus, the first of them gets the focus when you are in this
# tab. The tab gets its name from Title and TabColor. Throws when rex fails: no new pane stays then.
function Split-RexTab {
	param([string]$Terminal, [string]$Title, [string]$TabColor, [double]$Rows, [int]$TabRows, [object[]]$Panes, [switch]$Focus)
	$share = Get-RexPaneShare $Rows $TabRows
	$blocks = [System.Collections.Generic.List[string]]::new()
	$dividers = [System.Collections.Generic.List[object]]::new()
	try {
		foreach ($pane in $Panes) {
			$first = -not $blocks.Count
			$anchor = if ($first) { $env:REX_BLOCK } else { $blocks[-1] }
			# The pane and all panes after it have the same width.
			$part = if ($first) { 1 - $share } else { ($Panes.Count - $blocks.Count) / ($Panes.Count - $blocks.Count + 1) }
			$blocks.Add((Add-RexPane -Terminal $Terminal -Block $anchor -Side $(if ($first) { 'below' } else { 'right' }) -Share $part -Label $pane.Label -Directory $pane.Directory -Command $pane.Command))
			$dividers.Add([pscustomobject]@{ Direction = $(if ($first) { 'vertical' } else { 'horizontal' }); Before = $anchor; After = $blocks[-1]; Share = [Math]::Round(1 - $part, 4) })
		}
	} catch {
		foreach ($block in $blocks) { $null = Invoke-Rex $Terminal @('block', 'close', $block) }
		throw
	}
	$script:rexAgentPanes = @($blocks)
	$name = Get-RexTabName $Title $TabColor
	if ($name) { $null = Set-RexTabName $Terminal $name }
	Set-RexDividers $Terminal $dividers
	# The focus of a pane also brings its tab to you: not while you are in another tab.
	if ($Focus) {
		$view = Get-RexView $Terminal
		if ($view -and $view.active_window_id -eq (Get-RexWindow $view).window_id) { $null = Invoke-Rex $Terminal @('focus', $blocks[0], '--session', $env:REX_BLOCK) }
	}
}

# Opens a finish script, such as FinishReview, in a pane under this pane, with 60% of the column of the first pane of
# the agents that is still open (Split-RexTab). Throws without such a pane, or when rex fails.
function Open-RexFinishPane {
	param([string]$Terminal, [string]$Label, [string]$Directory, [string[]]$Command)
	$view = Get-RexView $Terminal
	$window = Get-RexWindow $view
	if (-not $window) { throw 'rex did not show the panes of the tab' }
	$open = @($window.layers.blocks.block_id)
	$below = @($rexAgentPanes | Where-Object { $_ -in $open })[0]
	if (-not $below) { throw 'the tab has no panes of the agents' }
	$top = Find-RexSplit (Get-RexLayout $window) $env:REX_BLOCK $below
	$pane = Add-RexPane -Terminal $Terminal -Block $below -Side 'above' -Share 0.6 -Label $Label -Directory $Directory -Command $Command -Focus:($view.active_window_id -eq $window.window_id)
	# The new pane can change the place of the divider under this pane too.
	Set-RexDividers $Terminal @(
		[pscustomobject]@{ Direction = 'vertical'; Before = $pane; After = $below; Share = 0.6 }
		if ($top) { [pscustomobject]@{ Direction = $top.direction; Before = $env:REX_BLOCK; After = $below; Share = $top.ratio } }
	)
}
