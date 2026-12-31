# The top pane of a tab with the links of a work: AspectReview (Common\AspectReviewPane.ps1) and Impl load this file.
# It shows the lines, one row for each line, and opens a link with a click, without Ctrl. A line has label, links, note,
# and warn (a note in yellow), or label and parts: each part has Text, and optionally Style (the SGR parameters, such as
# '1;33'), Plain (its text without colors, such as for a button), Url (a link), Action (a name that a click gives back,
# Read-PaneInput), or Detail (a text that a click gives back, such as a long message). The file loads only Platform.ps1:
# AspectReviewPane.ps1 does not load Common\common.ps1, which takes some tenths of a second.

. (Join-Path $PSScriptRoot 'Platform.ps1')

# ---- Text ----

function ConvertTo-PaneText {
	param([object]$Value)
	if ($null -eq $Value) { return '' }
	# A control character could change the terminal.
	(([string]$Value -replace '\p{Cc}', ' ') -replace '\s+', ' ').Trim()
}

# A short caption of a link: repository#number of a pull request on GitHub, "Crikey <id start>" of an aspect review,
# "task" of an ediProd task, or else the address. A click opens the full address.
function Get-PaneLinkCaption {
	param([string]$Url)
	if ($Url -match '^https?://github\.com/[^/]+/([^/]+)/pull/(\d+)') { return "$($Matches[1])#$($Matches[2])" }
	if ($Url -match '/AspectReview/([0-9A-Fa-f]{8})') { return "Crikey $($Matches[1].ToLowerInvariant())" }
	if ($Url -match '/ProcessTaskForJob/') { return 'task' }
	if ($Url -match '/(?:WorkItem|Incident|Project)/') { return 'job' }
	$Url
}

# The parts of the links and the note of a line, as Format-PaneLine shows a line without parts: Caption gives the links
# their short captions (Get-PaneLinkCaption). A warning, the note of a line with warn or the problem of a line, comes
# after the links and the note, cut to Limit characters, with its full text as the Detail of a click.
function ConvertTo-PaneParts {
	param([object]$Line, [switch]$Caption, [int]$Limit = 0)
	$parts = [System.Collections.Generic.List[hashtable]]::new()
	foreach ($link in @($Line.links)) {
		$url = ConvertTo-PaneText $link
		if ($url -notmatch '^https?://\S+$') { continue }
		if ($parts.Count) { $parts.Add(@{ Text = '  ' }) }
		$parts.Add(@{ Text = $(if ($Caption) { Get-PaneLinkCaption $url } else { $url }); Url = $url; Style = '94;4' })
	}
	$note = ConvertTo-PaneText $Line.note
	$warnings = @(if ($note -and $Line.warn) { $note }; if ($Line.problem) { ConvertTo-PaneText $Line.problem })
	if ($note -and -not $Line.warn) {
		if ($parts.Count) { $parts.Add(@{ Text = '  ' }) }
		$parts.Add(@{ Text = $note })
	}
	foreach ($warning in @($warnings | Where-Object { $_ })) {
		if ($parts.Count) { $parts.Add(@{ Text = '   ' }) }
		if ($Limit -gt 0 -and $warning.Length -gt $Limit) {
			$parts.Add(@{ Text = "$([char]0x26A0) $($warning.Substring(0, $Limit).TrimEnd())$([char]0x2026) "; Style = '33'; Detail = $warning })
			$parts.Add(@{ Text = 'details'; Style = '33;4'; Detail = $warning })
		} else {
			$parts.Add(@{ Text = "$([char]0x26A0) $warning"; Style = '33'; Detail = $warning })
		}
	}
	@($parts)
}

# The rows of a long text for the given width, at most Rows of them: the last row ends with an ellipsis when the text is
# longer.
function Split-PaneText {
	param([string]$Text, [int]$Width, [int]$Rows)
	$Width = [Math]::Max(10, $Width)
	$result = [System.Collections.Generic.List[string]]::new()
	foreach ($paragraph in ([string]$Text -split '\r?\n')) {
		$rest = ($paragraph -replace '\p{Cc}', ' ').TrimEnd()
		if (-not $rest) { $result.Add(''); continue }
		while ($rest.Length -gt $Width) {
			$cut = $rest.LastIndexOf(' ', $Width)
			if ($cut -lt $Width / 2) { $cut = $Width }
			$result.Add($rest.Substring(0, $cut).TrimEnd())
			$rest = $rest.Substring($cut).TrimStart()
		}
		$result.Add($rest)
	}
	if ($Rows -gt 0 -and $result.Count -gt $Rows) {
		$last = $result[$Rows - 1]
		$last = if ($last.Length -ge $Width) { $last.Substring(0, $Width - 1) } else { $last }
		$result = [System.Collections.Generic.List[string]]::new([string[]]@($result | Select-Object -First ($Rows - 1)))
		$result.Add("$last$([char]0x2026)")
	}
	@($result)
}

# One line of the pane, cut to the width of the pane: its Text, and its Links with the Start and End columns and the Url,
# the Action, or the Detail, for a click. A link is blue and underlined, and an OSC 8 hyperlink, so that a cut link still
# opens its full address.
function Format-PaneLine {
	param([object]$Line, [int]$LabelWidth, [int]$Width, [bool]$Color)
	$esc = [char]27
	$segments = [System.Collections.Generic.List[hashtable]]::new()
	$segments.Add(@{ Text = (ConvertTo-PaneText $Line.label).PadRight($LabelWidth); Style = '90' })
	if ($null -ne $Line.parts) {
		foreach ($part in @($Line.parts | Where-Object { $_ })) {
			$segments.Add(@{ Text = [string]$part.Text; Style = $part.Style; Plain = $part.Plain; Url = $part.Url; Action = $part.Action; Detail = $part.Detail })
		}
	} else {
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
	}
	# Text in the last column of the last row could move the pane one row up.
	$budget = $Width - 1
	$used = 0
	$builder = [System.Text.StringBuilder]::new()
	$links = [System.Collections.Generic.List[hashtable]]::new()
	foreach ($segment in $segments) {
		if ($used -ge $budget) { break }
		$text = if (-not $Color -and $null -ne $segment.Plain) { [string]$segment.Plain } else { [string]$segment.Text }
		# A control character could change the terminal.
		$text = $text -replace '\p{Cc}', ' '
		if (-not $text) { continue }
		if ($used + $text.Length -gt $budget) { $text = $text.Substring(0, [Math]::Max(0, $budget - $used - 1)) + [char]0x2026 }
		if ($segment.Url -or $segment.Action -or $segment.Detail) { $links.Add(@{ Start = $used; End = $used + $text.Length; Url = $segment.Url; Action = $segment.Action; Detail = $segment.Detail }) }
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

# Shows the lines from the top of the pane, and a notice below them when the pane has a row for it. Returns the size of
# the pane. Without -KeepScrollback, the scrollback is cleared too: the pane of AspectReview has only its lines. Impl
# keeps its output in the scrollback.
function Show-Pane {
	param([object[]]$Lines, [string]$Notice, [switch]$KeepScrollback)
	$esc = [char]27
	$size = $Host.UI.RawUI.WindowSize
	$color = -not $env:NO_COLOR
	$labelWidth = 2 + [int]($Lines | ForEach-Object { (ConvertTo-PaneText $_.label).Length } | Measure-Object -Maximum).Maximum
	$rows = @(foreach ($line in $Lines) { Format-PaneLine $line $labelWidth $size.Width $color })
	if ($Notice) { $rows += Format-PaneLine @{ note = $Notice; warn = $true } 0 $size.Width $color }
	# A line below the last row would move the first line out of the pane.
	$script:shownRows = @($rows | Select-Object -First ([Math]::Max(1, $size.Height)))
	$clear = if ($KeepScrollback) { "$esc[H$esc[J" } else { "$esc[H$esc[2J$esc[3J" }
	[Console]::Write("$esc[?25l$clear" + (($script:shownRows | ForEach-Object Text) -join "`r`n"))
	$size
}

# ---- Clicks ----

# The C# code of the mouse input, compiled once. Returns $false when Add-Type cannot compile it, such as in constrained
# language mode.
function Add-PaneInput {
	if ('PaneLinkInput' -as [type]) { return $true }
	# The console of Linux has no records of the mouse: its terminal sends them as text.
	if ($IsLinux) { try { Add-Type -TypeDefinition ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'PaneLinkInput.linux.cs'))); return $true } catch { return $false } }
	try {
		Add-Type -TypeDefinition @'
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class PaneLinkInput {
	const uint EnableMouseInput = 0x10, EnableQuickEditMode = 0x40, EnableExtendedFlags = 0x80, EnableVirtualTerminalInput = 0x200;
	const ushort KeyEvent = 1, MouseEvent = 2;
	const uint FromLeft1stButtonPressed = 1;

	[StructLayout(LayoutKind.Sequential)]
	struct KeyEventRecord { public int KeyDown; public ushort RepeatCount; public ushort VirtualKeyCode; public ushort VirtualScanCode; public ushort UnicodeChar; public uint ControlKeyState; }

	[StructLayout(LayoutKind.Sequential)]
	struct MouseEventRecord { public short X; public short Y; public uint ButtonState; public uint ControlKeyState; public uint EventFlags; }

	[StructLayout(LayoutKind.Explicit, Size = 20)]
	struct InputRecord { [FieldOffset(0)] public ushort EventType; [FieldOffset(4)] public KeyEventRecord Key; [FieldOffset(4)] public MouseEventRecord Mouse; }

	[DllImport("kernel32.dll")] static extern System.IntPtr GetStdHandle(int handle);
	[DllImport("kernel32.dll")] static extern bool GetConsoleMode(System.IntPtr handle, out uint mode);
	[DllImport("kernel32.dll")] static extern bool SetConsoleMode(System.IntPtr handle, uint mode);
	[DllImport("kernel32.dll")] static extern uint WaitForSingleObject(System.IntPtr handle, uint milliseconds);
	[DllImport("kernel32.dll")] static extern bool GetNumberOfConsoleInputEvents(System.IntPtr handle, out uint count);
	[DllImport("kernel32.dll", EntryPoint = "ReadConsoleInputW")] static extern bool ReadConsoleInput(System.IntPtr handle, [Out] InputRecord[] records, uint length, out uint read);

	static readonly System.IntPtr input = GetStdHandle(-10);
	static uint savedMode;
	static bool saved;

	// True after a press of Ctrl+C, which comes as a key when Console.TreatControlCAsInput is true.
	public static bool Stopped;

	// The virtual key codes of the other keys that ReadClicks read, such as 0x41 for A in any layout, at most 32: TakeKeys
	// gives them and forgets them. A key with Ctrl or Alt gets 0x10000 more.
	static readonly List<int> keys = new List<int>();
	public static int[] TakeKeys() { var taken = keys.ToArray(); keys.Clear(); return taken; }

	// Mouse input without quick edit, which would take the mouse for a selection, and without virtual terminal input, in
	// which the mouse comes as text. Restore gives the console the mode of before.
	public static bool Enable() {
		uint mode;
		if (!GetConsoleMode(input, out mode)) return false;
		if (!saved) { savedMode = mode; saved = true; }
		return SetConsoleMode(input, (mode | EnableMouseInput | EnableExtendedFlags) & ~EnableQuickEditMode & ~EnableVirtualTerminalInput);
	}

	public static void Restore() {
		if (saved) { SetConsoleMode(input, savedMode); saved = false; }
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
			if (records[index].EventType == KeyEvent && records[index].Key.KeyDown != 0) {
				if (records[index].Key.UnicodeChar == 3) Stopped = true;
				else if (keys.Count < 32) keys.Add(records[index].Key.VirtualKeyCode | ((records[index].Key.ControlKeyState & 0x0F) != 0 ? 0x10000 : 0));
			}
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
	(Add-PaneInput) -and [PaneLinkInput]::Enable()
}

# The click at a cell of the pane: opens a link in the browser of the user, and returns the part with an Action or a
# Detail (Action and Detail), or $null.
function Invoke-PaneClick {
	param([int]$Column, [int]$Row)
	if ($Row -lt 0 -or $Row -ge $script:shownRows.Count) { return }
	$link = @($script:shownRows[$Row].Links) | Where-Object { $Column -ge $_.Start -and $Column -lt $_.End } | Select-Object -First 1
	if (-not $link) { return }
	# The pane has no row to tell a failure.
	if ($link.Url) { try { Open-UserItem $link.Url } catch { }; return }
	[pscustomobject]@{ Action = $link.Action; Detail = $link.Detail }
}

# Opens the link at a cell of the pane, if any, in the browser of the user.
function Open-PaneLink {
	param([int]$Column, [int]$Row)
	$null = Invoke-PaneClick $Column $Row
}

# The input of the last wait of ReadClicks (at most the given time): Keys, the virtual key codes of the keys that came,
# such as 0x41 for A, and Clicks, the parts with an Action or a Detail that you clicked (Invoke-PaneClick). A click on a
# link opens it. The cells of the clicks are in the buffer of the console; the pane starts at the top of the window.
function Read-PaneInput {
	param([uint32]$Milliseconds = 200)
	$clicks = @(foreach ($click in [PaneLinkInput]::ReadClicks($Milliseconds)) { Invoke-PaneClick ($click[0] - [Console]::WindowLeft) ($click[1] - [Console]::WindowTop) })
	[pscustomobject]@{ Keys = [int[]]@([PaneLinkInput]::TakeKeys()); Clicks = @($clicks | Where-Object { $_ }) }
}

# Opens the links of the clicks of the last wait of ReadClicks (at most the given time). Returns the virtual key codes
# of the keys that came, such as 0x41 for A: a pane without keys does nothing with them.
function Read-PaneClicks {
	param([uint32]$Milliseconds = 200)
	, (Read-PaneInput $Milliseconds).Keys
}
