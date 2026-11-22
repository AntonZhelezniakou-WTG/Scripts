# The top pane of the tab of AspectReview. It shows the links of a review task, one row for each line, and divides the
# tab into this pane and two PowerShell panes below it. AspectReview starts it in the new tab, or with -Here in its own
# console, with the path of a temp JSON file, which this script deletes:
#   title           The title of the tab and of its panes.
#   tabColor        The color of the tab, such as #00FF00, for each pane.
#   lines           The rows of the pane, each with label, links, note, and warn (a note in yellow).
#   terminal        The wt program from Get-TerminalProgram.
#   pwsh            The PowerShell program of the two sessions.
#   leftArguments   The arguments of the left session, and rightArguments of the right session. They contain no
#                   spaces and no ";". A session can start an agent.
#   startFiles      The files that the sessions with an agent wait for when they start with a prompt: the agent
#                   starts with the prompt in the file, or without a prompt when the file is empty.
#   promptRequest   $null, or the request file of AspectReviewPrompt.ps1, which this script then starts in the
#                   background to write the prompts into the start files. When it fails, a start file that it did not
#                   write stays empty.
#   here            The pane is in the tab in which AspectReview ran (-Here), and not in a new tab: it gives the tab its
#                   color.
# The pane divides its own tab also while you are in another tab (Invoke-OwnTabCommand in Common\TerminalTab.ps1). The
# script does not load Common\common.ps1, which takes some tenths of a second: the tab divides sooner without it. It
# loads only Common\TerminalTab.ps1.
param(
	[Parameter(Mandatory)]
	[string]$DataFile
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
. (Join-Path $PSScriptRoot 'TerminalTab.ps1')

$esc = [char]27

# ---- Text ----

function ConvertTo-PaneText {
	param([object]$Value)
	if ($null -eq $Value) { return '' }
	# A control character could change the terminal.
	(([string]$Value -replace '\p{Cc}', ' ') -replace '\s+', ' ').Trim()
}

# One line of the pane, cut to the width of the pane: its Text, and its Links with the Start and End columns and the Url,
# for a click. A link is blue and underlined, and an OSC 8 hyperlink, so that a cut link still opens its full address.
function Format-PaneLine {
	param([object]$Line, [int]$LabelWidth, [int]$Width, [bool]$Color)
	$segments = [System.Collections.Generic.List[hashtable]]::new()
	$segments.Add(@{ Text = (ConvertTo-PaneText $Line.label).PadRight($LabelWidth); Style = '90' })
	$parts = [System.Collections.Generic.List[hashtable]]::new()
	foreach ($link in @($Line.links)) {
		$url = ConvertTo-PaneText $link
		if ($url -match '^https?://\S+$') { $parts.Add(@{ Text = $url; Url = $url; Style = '94;4' }) }
	}
	# A problem comes before the links, which can fill the row; another note comes after them.
	$note = ConvertTo-PaneText $Line.note
	if ($note) { $parts.Insert($(if ($Line.warn) { 0 } else { $parts.Count }), @{ Text = $note; Style = $(if ($Line.warn) { '33' }) }) }
	for ($index = 0; $index -lt $parts.Count; $index++) {
		if ($index) { $segments.Add(@{ Text = '  ' }) }
		$segments.Add($parts[$index])
	}
	# Text in the last column of the last row could move the pane one row up.
	$budget = $Width - 1
	$used = 0
	$builder = [System.Text.StringBuilder]::new()
	$links = [System.Collections.Generic.List[hashtable]]::new()
	foreach ($segment in $segments) {
		if ($used -ge $budget) { break }
		$text = $segment.Text
		if ($used + $text.Length -gt $budget) { $text = $text.Substring(0, $budget - $used - 1) + [char]0x2026 }
		if ($segment.Url) { $links.Add(@{ Start = $used; End = $used + $text.Length; Url = $segment.Url }) }
		$used += $text.Length
		$style = if ($Color) { $segment.Style }
		if ($segment.Url) { [void]$builder.Append("$esc]8;;$($segment.Url)$esc\") }
		if ($style) { [void]$builder.Append("$esc[$($style)m") }
		[void]$builder.Append($text)
		if ($style) { [void]$builder.Append("$esc[0m") }
		if ($segment.Url) { [void]$builder.Append("$esc]8;;$esc\") }
	}
	[pscustomobject]@{ Text = $builder.ToString(); Links = $links }
}

# Shows the lines, and a notice below them when the pane has a row for it. Returns the size of the pane.
function Show-Pane {
	param([object[]]$Lines, [string]$Notice)
	$size = $Host.UI.RawUI.WindowSize
	$color = -not $env:NO_COLOR
	$labelWidth = 2 + [int]($Lines | ForEach-Object { (ConvertTo-PaneText $_.label).Length } | Measure-Object -Maximum).Maximum
	$rows = @(foreach ($line in $Lines) { Format-PaneLine $line $labelWidth $size.Width $color })
	if ($Notice) { $rows += Format-PaneLine @{ note = $Notice; warn = $true } 0 $size.Width $color }
	# A line below the last row would move the first line out of the pane.
	$script:shownRows = @($rows | Select-Object -First ([Math]::Max(1, $size.Height)))
	[Console]::Write("$esc[?25l$esc[H$esc[2J$esc[3J" + (($script:shownRows | ForEach-Object Text) -join "`r`n"))
	$size
}

# ---- Clicks ----

# The C# code of the mouse input, compiled once. Returns $false when Add-Type cannot compile it, such as in constrained
# language mode.
function Add-PaneInput {
	if ('AspectReviewPaneInput' -as [type]) { return $true }
	try {
		Add-Type -TypeDefinition @'
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class AspectReviewPaneInput {
	const uint EnableMouseInput = 0x10, EnableQuickEditMode = 0x40, EnableExtendedFlags = 0x80, EnableVirtualTerminalInput = 0x200;
	const ushort MouseEvent = 2;
	const uint FromLeft1stButtonPressed = 1;

	[StructLayout(LayoutKind.Sequential)]
	struct MouseEventRecord { public short X; public short Y; public uint ButtonState; public uint ControlKeyState; public uint EventFlags; }

	[StructLayout(LayoutKind.Explicit, Size = 20)]
	struct InputRecord { [FieldOffset(0)] public ushort EventType; [FieldOffset(4)] public MouseEventRecord Mouse; }

	[DllImport("kernel32.dll")] static extern System.IntPtr GetStdHandle(int handle);
	[DllImport("kernel32.dll")] static extern bool GetConsoleMode(System.IntPtr handle, out uint mode);
	[DllImport("kernel32.dll")] static extern bool SetConsoleMode(System.IntPtr handle, uint mode);
	[DllImport("kernel32.dll")] static extern uint WaitForSingleObject(System.IntPtr handle, uint milliseconds);
	[DllImport("kernel32.dll")] static extern bool GetNumberOfConsoleInputEvents(System.IntPtr handle, out uint count);
	[DllImport("kernel32.dll", EntryPoint = "ReadConsoleInputW")] static extern bool ReadConsoleInput(System.IntPtr handle, [Out] InputRecord[] records, uint length, out uint read);

	static readonly System.IntPtr input = GetStdHandle(-10);

	// Mouse input without quick edit, which would take the mouse for a selection, and without virtual terminal input, in
	// which the mouse comes as text.
	public static bool Enable() {
		uint mode;
		if (!GetConsoleMode(input, out mode)) return false;
		return SetConsoleMode(input, (mode | EnableMouseInput | EnableExtendedFlags) & ~EnableQuickEditMode & ~EnableVirtualTerminalInput);
	}

	// Waits for input at most the given time, reads all of it, and returns the cells (X, Y) of the presses of the left
	// button: a second press of a double click has another event flag, so a double click gives one press.
	public static int[][] ReadClicks(uint milliseconds) {
		var clicks = new List<int[]>();
		uint count, read;
		if (WaitForSingleObject(input, milliseconds) != 0 || !GetNumberOfConsoleInputEvents(input, out count) || count == 0) return clicks.ToArray();
		var records = new InputRecord[count];
		if (!ReadConsoleInput(input, records, count, out read)) return clicks.ToArray();
		for (var index = 0; index < read; index++) {
			var mouse = records[index].Mouse;
			if (records[index].EventType == MouseEvent && mouse.EventFlags == 0 && (mouse.ButtonState & FromLeft1stButtonPressed) != 0) clicks.Add(new int[] { mouse.X, mouse.Y });
		}
		return clicks.ToArray();
	}
}
'@
		$true
	} catch {
		$false
	}
}

# Windows Terminal opens a link only with Ctrl+click. Once this script reads the mouse through the console, the terminal
# sends it the clicks in the pane, and a click opens a link without Ctrl; Shift then selects text in the pane. Returns
# $false when the console cannot give the mouse, for example when the input is not a console.
function Enable-PaneMouse {
	(Add-PaneInput) -and [AspectReviewPaneInput]::Enable()
}

# The color of the tab while this pane is active: entry 264 of the color table (as in board and Impl), for a tab that wt
# opened without a color; a color of wt comes first.
function Set-PaneColor {
	param([string]$Color)
	if ($Color -match '^#([0-9A-Fa-f]{2})([0-9A-Fa-f]{2})([0-9A-Fa-f]{2})$') {
		[Console]::Write("$esc]4;264;rgb:$($Matches[1])/$($Matches[2])/$($Matches[3])$esc\".ToLowerInvariant())
	}
}

# Opens the link at a cell of the pane, if any, in the browser of the user.
function Open-PaneLink {
	param([int]$Column, [int]$Row)
	if ($Row -lt 0 -or $Row -ge $script:shownRows.Count) { return }
	$link = @($script:shownRows[$Row].Links) | Where-Object { $Column -ge $_.Start -and $Column -lt $_.End } | Select-Object -First 1
	# The pane has no row to tell a failure.
	if ($link) { try { Start-Process -FilePath $link.Url } catch { } }
}

# ---- Panes ----

# The part of the tab for a pane of the given rows, as wt reads it.
function Get-PaneShare {
	param([double]$Rows, [int]$TabRows)
	[Math]::Min(0.5, [Math]::Max(0.02, $Rows / [Math]::Max(1, $TabRows)))
}

function Format-PaneShare {
	param([double]$Share)
	$Share.ToString('0.####', [cultureinfo]::InvariantCulture)
}

# Writes an empty start file for each session that still waits for one: its agent starts without a prompt.
function Write-EmptyStartFiles {
	param([object]$Data)
	foreach ($file in @($Data.startFiles)) {
		if (-not (Test-Path -LiteralPath $file)) { [System.IO.File]::WriteAllText($file, '') }
	}
}

# Lets the agents start once (see startFiles): AspectReviewPrompt.ps1 writes their prompts, or the start files stay empty.
function Start-Agents {
	param([object]$Data)
	if ($script:agentsStarted) { return }
	$script:agentsStarted = $true
	if ($Data.promptRequest) {
		try {
			$builder = Join-Path $PSScriptRoot 'AspectReviewPrompt.ps1'
			$script:promptBuilder = Start-Process $Data.pwsh -ArgumentList '-NoProfile', '-NonInteractive', '-File', "`"$builder`"", '-RequestFile', "`"$($Data.promptRequest)`"" -WindowStyle Hidden -PassThru
			# Without the handle, the process object can lose the exit code when the process ends.
			$null = $script:promptBuilder.Handle
			return
		} catch {
			Remove-Item -LiteralPath $Data.promptRequest -ErrorAction SilentlyContinue
		}
	}
	Write-EmptyStartFiles $Data
	$script:startFilesAt = [System.Diagnostics.Stopwatch]::StartNew()
}

# Divides the tab into this pane at the top, one row for each line, and two PowerShell panes below it.
function Split-Tab {
	param([object]$Data)
	$tabRows = $Host.UI.RawUI.WindowSize.Height
	# The padding of the panes and the border between them take about one row. With 1.35 rows more, the border is near
	# the middle of a row. Thus the estimate gives the rows for a padding of 0.35 to 1.35 rows.
	$share = Get-PaneShare ($paneRows + 1.35) $tabRows
	$leftArguments = @($Data.leftArguments)
	$rightArguments = @($Data.rightArguments)
	# The prompt does not wait for the division: a pane that starts later finds its start file.
	Start-Agents $Data
	$shell = $Data.pwsh.Replace(';', '\;')
	# The tab shows the title and the color of its active pane. The agents set titles of their own, which the panes ignore.
	$title = ConvertTo-PaneText $Data.title
	$paneOptions = @(if ($title) { '--title', $title.Replace(';', '\;'), '--suppressApplicationTitle' })
	if ("$($Data.tabColor)" -match '^#[0-9A-Fa-f]{6}$') { $paneOptions += '--tabColor', $Data.tabColor }
	# The division of this pane gives the left pane below it, and the division of that pane gives the right pane. Then
	# the focus goes to the left pane.
	$arguments = @('split-pane', '-H', '-s', (Format-PaneShare (1 - $share))) + $paneOptions + @($shell) + $leftArguments +
		@(';', 'split-pane', '-V', '-s', '0.5') + $paneOptions + @($shell) + $rightArguments + @(';', 'move-focus', 'left')
	$result = Invoke-OwnTabCommand -Terminal $Data.terminal -Title $title -Arguments $arguments -Name 'AspectReview' -Waiting {
		param($Text)
		$null = Show-Pane $lines $Text
	}
	if ($result.Code) { throw "$(Split-Path $Data.terminal -Leaf) ended with exit code $($result.Code): $($result.Output -join ' ')" }
}

# ---- Main ----

$data = [System.IO.File]::ReadAllText($DataFile) | ConvertFrom-Json
Remove-Item -LiteralPath $DataFile -ErrorAction SilentlyContinue
$lines = @($data.lines)
# The rows of this pane: one row for each line.
$paneRows = $lines.Count
$Host.UI.RawUI.WindowTitle = ConvertTo-PaneText $data.title
# The pane only shows the links: a key, also Ctrl+C, does nothing.
[Console]::TreatControlCAsInput = $true
if ($data.here) { Set-PaneColor $data.tabColor }
$null = Show-Pane $lines
$notice = $null
try {
	$null = Split-Tab $data
} catch {
	$notice = "The tab was not divided: $($_.Exception.Message)"
	# A pane can wait for its start file.
	try { Start-Agents $data } catch { }
}
# The panes wait for their start files from the division on.
if ($startFilesAt) { $startFilesAt.Restart() }
# After the division: the C# code of the mouse takes some tenths of a second.
$mouse = Enable-PaneMouse
$shown = $null
while ($true) {
	$size = $Host.UI.RawUI.WindowSize
	if (-not $shown -or $size.Width -ne $shown.Width -or $size.Height -ne $shown.Height) { $shown = Show-Pane $lines $notice }
	if ($mouse) {
		# The cells of the clicks are in the buffer of the console; the pane starts at the top of the window.
		foreach ($click in [AspectReviewPaneInput]::ReadClicks(200)) { Open-PaneLink ($click[0] - [Console]::WindowLeft) ($click[1] - [Console]::WindowTop) }
	} else {
		while ([Console]::KeyAvailable) { $null = [Console]::ReadKey($true) }
	}
	# AspectReviewPrompt.ps1 writes all start files and ends with 0. After a failure, a missing start file stays empty: its
	# agent starts without a prompt. After a success, a missing file has been read already.
	if ($promptBuilder -and $promptBuilder.HasExited) {
		if ($promptBuilder.ExitCode -ne 0) { try { Write-EmptyStartFiles $data } catch { } }
		$promptBuilder = $null
		$startFilesAt = [System.Diagnostics.Stopwatch]::StartNew()
	}
	# A session deletes its start file when it reads it; a file stays when its pane is missing. A pane waits for its file
	# 15 minutes at most, the Codex pane after CodexSession.ps1, which can take a minute.
	if ($startFilesAt -and $startFilesAt.Elapsed.TotalMinutes -ge 17) {
		# With the file of the Codex session, which AspectReviewPrompt.ps1 writes next to the start file.
		foreach ($file in @($data.startFiles)) { Remove-Item -LiteralPath $file, "$file.session" -ErrorAction SilentlyContinue }
		if ($data.promptRequest) { Remove-Item -LiteralPath $data.promptRequest -ErrorAction SilentlyContinue }
		$startFilesAt = $null
	}
	# With the mouse, ReadClicks waits for input instead.
	if (-not $mouse) { Start-Sleep -Milliseconds 200 }
}
