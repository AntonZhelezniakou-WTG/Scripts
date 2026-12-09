# The tab of this console in Windows Terminal. wt divides the active pane of its last window and has no option for
# another tab, so a script that divides its own tab would divide the tab where you are now. Invoke-OwnTabCommand finds
# the tab of this console with UI Automation, and gives wt its commands between a focus-tab to this tab and a focus-tab
# back to the tab where you were. Windows Terminal runs the actions of command lines that come close together
# interleaved: the divisions of tabs and the new tabs of Open-TerminalTab and rboard take one lock (Enter-TerminalTabLock)
# until Windows Terminal has run their actions. common.ps1 loads this file; Common\AspectReviewPane.ps1 loads it alone,
# without the time of common.ps1.

# The settings files of Windows Terminal: of the Store package, of its preview, and of an installation without a package.
function Get-TerminalSettingsPaths {
	@(
		Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json'
		Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState\settings.json'
		Join-Path $env:LOCALAPPDATA 'Microsoft\Windows Terminal\settings.json'
	)
}

# A profile of Windows Terminal for a pane or a tab that must close when its command ends with exit code 0: a profile of
# PowerShell (its command line has pwsh or powershell, or Windows Terminal made it for PowerShell) with closeOnExit
# graceful, always, or automatic (also from the defaults), not elevated and not hidden. The default profile comes first.
# Returns Guid and ColorScheme (of the default profile or the defaults, when it is a name: a pane of another profile then
# keeps the colors of the tab), or $null without such a profile or without the settings. Path: the settings file, else
# the first one of Get-TerminalSettingsPaths.
function Get-TerminalClosingProfile {
	param([string]$Path)
	if (-not $Path) { $Path = @(Get-TerminalSettingsPaths | Where-Object { Test-Path -LiteralPath $_ })[0] }
	if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return $null }
	$settings = try { [IO.File]::ReadAllText($Path) | ConvertFrom-Json } catch { return $null }
	$defaults = $settings.profiles.defaults
	# Older settings have the list of the profiles in place of the object with defaults and list.
	$all = if ($settings.profiles.list) { $settings.profiles.list } else { $settings.profiles }
	$list = @($all | Where-Object { $_ -and $_.guid })
	$closes = {
		param($Item)
		$value = if ($null -ne $Item.closeOnExit) { $Item.closeOnExit } elseif ($null -ne $defaults.closeOnExit) { $defaults.closeOnExit } else { 'automatic' }
		$value -eq $true -or "$value" -in 'graceful', 'always', 'automatic'
	}
	$isPowerShell = { param($Item) "$($Item.commandline)" -match '(?i)\b(pwsh|powershell)(\.exe)?\b' -or "$($Item.source)" -eq 'Windows.Terminal.PowershellCore' }
	$default = $list | Where-Object { "$($_.guid)" -eq "$($settings.defaultProfile)" } | Select-Object -First 1
	$candidates = @($default) + @($list | Where-Object { $_ -ne $default }) | Where-Object { $_ -and -not $_.hidden -and -not $_.elevate -and -not $_.connectionType -and (& $isPowerShell $_) -and (& $closes $_) }
	$chosen = $candidates | Select-Object -First 1
	if (-not $chosen) { return $null }
	$scheme = if ($default.colorScheme -is [string]) { $default.colorScheme } elseif ($defaults.colorScheme -is [string]) { $defaults.colorScheme }
	[pscustomobject]@{ Guid = [string]$chosen.guid; Name = [string]$chosen.name; ColorScheme = $scheme }
}

# An invisible mark for the title of this console: zero-width characters, which make the title of its tab unique among
# the tabs that UI Automation reads.
function New-TerminalTabMark {
	-join (1..16 | ForEach-Object { if (Get-Random -Maximum 2) { [char]0x200B } else { [char]0x2060 } })
}

# The windows of Windows Terminal, each with its Handle and its Tabs in the order of the tab row: Index (as focus-tab -t
# reads it), Name (the title), and Selected. The windows come from the window list of Windows (ProcessWindows of
# Add-TerminalTabInput), and UI Automation reads only these windows. A search in the children of the root of UI
# Automation asks each window of the desktop, and waits about 5 seconds for each window of a program that does not
# respond: one such program made each read take 15 seconds, and the division of a tab then waited for minutes. Returns
# nothing without the compiled type. A window that UI Automation cannot read, such as while it closes, is left out.
function Get-TerminalTabs {
	if (-not (Add-TerminalTabInput)) { return }
	$processes = [int[]]@(Get-Process WindowsTerminal -ErrorAction SilentlyContinue | ForEach-Object Id)
	if (-not $processes.Count) { return }
	Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
	$element = [System.Windows.Automation.AutomationElement]
	$tabItem = [System.Windows.Automation.PropertyCondition]::new($element::ControlTypeProperty, [System.Windows.Automation.ControlType]::TabItem)
	$selection = [System.Windows.Automation.SelectionItemPattern]::Pattern
	foreach ($handle in [TerminalTab.Desktop]::ProcessWindows($processes)) {
		try {
			$window = $element::FromHandle([IntPtr]$handle)
			$index = 0
			$tabs = @(foreach ($tab in $window.FindAll([System.Windows.Automation.TreeScope]::Descendants, $tabItem)) {
				[pscustomobject]@{ Index = $index; Name = $tab.Current.Name; Selected = $tab.GetCurrentPattern($selection).Current.IsSelected }
				$index++
			})
			[pscustomobject]@{ Handle = [long]$handle; Tabs = $tabs }
		} catch { }
	}
}

# The window in front, the time since your last key or mouse input, the focus of this console, and the windows of
# processes. Compiling the type takes some tenths of a second: Invoke-OwnTabCommand does it before the search. Returns
# $false when Add-Type cannot compile it, such as in constrained language mode. A PowerShell session keeps a compiled
# type until it ends, and a command that you type by its name runs in your session: give the type a new name when its
# members change (the earlier name is TerminalTab.WindowInput).
function Add-TerminalTabInput {
	if ('TerminalTab.Desktop' -as [type]) { return $true }
	try {
		Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

namespace TerminalTab {
	public static class Desktop {
		[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();

		delegate bool WindowCallback(IntPtr window, IntPtr parameter);
		[DllImport("user32.dll")] static extern bool EnumWindows(WindowCallback callback, IntPtr parameter);
		[DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint processId);
		[DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr window);

		// The handles of the visible top-level windows of the processes, in the order of Windows. These calls send no
		// message to a window, so a window that does not respond does not stop them.
		public static long[] ProcessWindows(int[] processIds) {
			var ids = new HashSet<uint>();
			foreach (var id in processIds) ids.Add(unchecked((uint)id));
			var found = new List<long>();
			WindowCallback callback = (window, parameter) => {
				uint processId;
				GetWindowThreadProcessId(window, out processId);
				if (ids.Contains(processId) && IsWindowVisible(window)) found.Add(window.ToInt64());
				return true;
			};
			EnumWindows(callback, IntPtr.Zero);
			return found.ToArray();
		}

		[StructLayout(LayoutKind.Sequential)]
		struct LastInputInfo { public uint Size; public uint Time; }

		[DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LastInputInfo info);

		public static uint IdleMilliseconds() {
			var info = new LastInputInfo { Size = 8 };
			return GetLastInputInfo(ref info) ? unchecked((uint)Environment.TickCount - info.Time) : uint.MaxValue;
		}

		// A focus event has its flag where the other events of the input have their data.
		[StructLayout(LayoutKind.Explicit, Size = 20)]
		struct InputRecord { [FieldOffset(0)] public ushort EventType; [FieldOffset(4)] public int SetFocus; }

		[DllImport("kernel32.dll")] static extern IntPtr GetStdHandle(int handle);
		[DllImport("kernel32.dll")] static extern bool GetNumberOfConsoleInputEvents(IntPtr handle, out uint count);
		[DllImport("kernel32.dll", EntryPoint = "PeekConsoleInputW")] static extern bool PeekConsoleInput(IntPtr handle, [Out] InputRecord[] records, uint length, out uint read);

		// The focus of this console from the last focus event in its input, which stays there: 1 with the focus, 0
		// without it, and -1 when the input has no focus event or is not a console.
		public static int ConsoleFocus() {
			var input = GetStdHandle(-10);
			uint count, read;
			if (!GetNumberOfConsoleInputEvents(input, out count) || count == 0) return -1;
			var records = new InputRecord[count];
			if (!PeekConsoleInput(input, records, count, out read)) return -1;
			for (var index = (int)read - 1; index >= 0; index--) {
				if (records[index].EventType == 0x10) return records[index].SetFocus != 0 ? 1 : 0;
			}
			return -1;
		}
	}
}
'@
		$true
	} catch {
		$false
	}
}

function Get-ForegroundWindowHandle {
	[long][TerminalTab.Desktop]::GetForegroundWindow()
}

function Get-InputIdleMilliseconds {
	[long][TerminalTab.Desktop]::IdleMilliseconds()
}

function Get-ConsoleFocus {
	[TerminalTab.Desktop]::ConsoleFocus()
}

# The lock of the changes of the tabs, for at most 5 seconds: a holder keeps it only while Windows Terminal runs its
# actions. Returns the lock, or $null without it; Exit-TerminalTabLock gives it back. The lock of a process that ended,
# such as with its closed tab, passes on.
function Enter-TerminalTabLock {
	$lock = [System.Threading.Mutex]::new($false, 'Local\Scripts.OwnTabCommand')
	$watch = [System.Diagnostics.Stopwatch]::StartNew()
	try {
		while (-not $lock.WaitOne(200)) {
			if ($watch.Elapsed.TotalSeconds -ge 5) {
				$lock.Dispose()
				return $null
			}
		}
	} catch [System.Threading.AbandonedMutexException] { }
	$lock
}

function Exit-TerminalTabLock {
	param([System.Threading.Mutex]$Lock)
	if (-not $Lock) { return }
	try { $Lock.ReleaseMutex() } catch { }
	$Lock.Dispose()
}

# The place of the tab whose title has the mark: the Handle of its window, its Index, and the Index of the selected tab
# of that window (-1 without one). The place counts only while that window is in front: wt brings its window to the
# front for each command line, which would take the keys that you type in another program, and with more than one
# window, wt gives its commands to the last window that you used, and names no window. It counts also only after a
# pause of your input, so that wt does not undo a change of the tab that you make at that moment, and your keys do not
# go into the tab of the commands. Returns $null without the tab, or the State with the Handle: elsewhere while another
# window is in front, busy while you work in the window, and else ready with Index and Selected.
function Find-TerminalTab {
	param([string]$Mark)
	foreach ($window in @(Get-TerminalTabs)) {
		$own = @($window.Tabs | Where-Object { $_.Name.Contains($Mark) }) | Select-Object -First 1
		if (-not $own) { continue }
		if ((Get-ForegroundWindowHandle) -ne $window.Handle) { return [pscustomobject]@{ State = 'elsewhere'; Handle = $window.Handle } }
		if ((Get-InputIdleMilliseconds) -lt 700) { return [pscustomobject]@{ State = 'busy'; Handle = $window.Handle } }
		$selected = @($window.Tabs | Where-Object Selected) | Select-Object -First 1
		return [pscustomobject]@{ State = 'ready'; Handle = $window.Handle; Index = $own.Index; Selected = $(if ($selected) { $selected.Index } else { -1 }) }
	}
	$null
}

# Runs commands of wt in the tab of this console, also while you are in another tab: wt goes to this tab, runs them, and
# goes back to the tab where you were, all in one command line. Arguments are the commands, such as split-pane and
# move-focus, separated with ';'. The tab is the tab whose active pane is this console: Title is the title of this
# console, which gets the mark for the search and then stays. The commands wait until the window of this tab is in
# front and your input pauses (Find-TerminalTab). When UI Automation does not see the tab for 5 seconds, such as in a
# renamed tab or outside Windows Terminal, wt runs the commands in the active tab, once this console has the focus by the
# focus events in its input (without them, it has the focus). Waiting gets a text for you, such as "Impl divides this
# tab when you come back to it.", at the start of each kind of wait; Name is the name of the script in it. Returns
# { Code; Output } of wt.
function Invoke-OwnTabCommand {
	param([string]$Terminal, [string]$Title, [object[]]$Arguments, [string]$Name, [scriptblock]$Waiting)
	$known = Add-TerminalTabInput
	$mark = New-TerminalTabMark
	if ($known) { try { $Host.UI.RawUI.WindowTitle = "$Title$mark" } catch { $known = $false } }
	# PowerShell names ignore case, so no variable here is called like the parameter Waiting.
	$told = @{}
	try {
		while ($true) {
			# The title reaches Windows Terminal through the console host, which can take a moment. A read of UI Automation
			# can fail, such as while a tab closes: the search goes on, and the 5 seconds count from the last time that it saw
			# the tab. While the window of the tab is behind another program, only the window in front is checked: a read of
			# UI Automation costs much more, and you can be away for long.
			$place = $null
			if ($known) {
				$watch = [System.Diagnostics.Stopwatch]::StartNew()
				$behind = $null
				while ($true) {
					if ($behind) {
						if ((Get-ForegroundWindowHandle) -ne $behind) {
							$watch.Restart()
							Start-Sleep -Milliseconds 300
							continue
						}
						$behind = $null
					}
					$found = try { Find-TerminalTab $mark } catch { $null }
					$state = if ($found) { $found.State }
					if ($state -eq 'ready') {
						$place = $found
						break
					}
					if ($state -eq 'elsewhere') {
						if (-not $told['window'] -and $Waiting) { & $Waiting "$Name divides this tab when this window of Windows Terminal is in front." }
						$told['window'] = $true
						$behind = $found.Handle
						$watch.Restart()
					} elseif ($state -eq 'busy') {
						$watch.Restart()
					} elseif ($watch.Elapsed.TotalSeconds -ge 5) {
						break
					}
					Start-Sleep -Milliseconds 150
				}
			}
			if (-not $place -and $known -and (Get-ConsoleFocus) -eq 0) {
				if (-not $told['focus'] -and $Waiting) { & $Waiting "$Name divides this tab when you come back to it." }
				$told['focus'] = $true
				while ((Get-ConsoleFocus) -eq 0) { Start-Sleep -Milliseconds 100 }
			}
			# A division never runs without the lock: more tabs can wait for it, each for some seconds, and the 5 seconds of
			# Enter-TerminalTabLock end only this try.
			$lock = Enter-TerminalTabLock
			if (-not $lock) { continue }
			try {
				$commands = @($Arguments)
				if ($place) {
					# The place again under the lock: another tab can have changed the tabs, or you can have gone to another
					# tab or program.
					$found = try { Find-TerminalTab $mark } catch { $null }
					if (-not $found -or $found.State -ne 'ready') { continue }
					$commands = @('focus-tab', '-t', $found.Index, ';') + $commands
					if ($found.Selected -ge 0 -and $found.Selected -ne $found.Index) { $commands += @(';', 'focus-tab', '-t', $found.Selected) }
				}
				$ErrorActionPreference = 'Continue'
				$output = @(& $Terminal --window 0 @commands 2>&1 | ForEach-Object { "$_" })
				$code = $LASTEXITCODE
				# Windows Terminal runs the actions after wt ends, one by one.
				if (-not $code) { Start-Sleep -Milliseconds 1500 }
				return [pscustomobject]@{ Code = $code; Output = $output }
			} finally {
				Exit-TerminalTabLock $lock
			}
		}
	} finally {
		try { $Host.UI.RawUI.WindowTitle = $Title } catch { }
	}
}

# ---- The pane of a finish script ----

# Opens a finish script, such as FinishReview, FinishAnswers, or FinishTriage, in a pane of this tab right under its top
# pane: wt goes from the top pane to the pane below it in the left column (the pane of Codex), divides it, and gives the
# lower 40% to the script, which then swaps with the upper part. Thus the script has 60% of the column, under the lines
# of the top pane. Command is the command line of the script, each value with an escaped ';' for wt; Directory is the
# folder of the pane. The pane takes a profile of PowerShell that closes a pane after its end
# (Get-TerminalClosingProfile), with the colors of the default profile: a pane of a profile with closeOnExit never would
# stay after the script. Waiting gets the texts of Invoke-OwnTabCommand, and Name names the script in them. Throws
# without such a profile, or when wt fails.
function Open-TerminalFinishPane {
	param([string]$Terminal, [string]$Title, [string]$TabColor, [string]$Directory, [string[]]$Command, [string]$Name, [scriptblock]$Waiting)
	$closing = Get-TerminalClosingProfile
	if (-not $closing) { throw 'Windows Terminal has no profile of PowerShell that closes its pane after its end: give one closeOnExit graceful in the settings of Windows Terminal' }
	$options = @('-p', $closing.Guid) + @(if ($closing.ColorScheme) { '--colorScheme', $closing.ColorScheme.Replace(';', '\;') }) +
		@('--title', "$Title — finish".Replace(';', '\;'), '--suppressApplicationTitle') +
		@(if ("$TabColor" -match '^#[0-9A-Fa-f]{6}$') { '--tabColor', $TabColor }) +
		@('--startingDirectory', $Directory.Replace(';', '\;'))
	$commands = @('move-focus', 'down', ';', 'move-focus', 'left', ';', 'split-pane', '-H', '-s', '0.4') + $options + @($Command) + @(';', 'swap-pane', 'up')
	$result = Invoke-OwnTabCommand -Terminal $Terminal -Title $Title -Arguments $commands -Name $Name -Waiting $Waiting
	if ($result.Code) { throw "$(Split-Path $Terminal -Leaf) ended with exit code $($result.Code): $($result.Output -join ' ')" }
}

# Opens a finish script in a new tab with the title and the color of the top pane, when wt cannot divide the tab. A
# profile that closes a tab after its end comes first (Get-TerminalClosingProfile); else the tab stays after the end of
# the script. Command and Directory: as in Open-TerminalFinishPane.
function Open-TerminalFinishTab {
	param([string]$Terminal, [string]$Title, [string]$TabColor, [string]$Directory, [string[]]$Command)
	$closing = Get-TerminalClosingProfile
	$arguments = @('--window', '0', 'new-tab') + @(if ($closing) { '-p', $closing.Guid; if ($closing.ColorScheme) { '--colorScheme', $closing.ColorScheme.Replace(';', '\;') } }) +
		@('--title', "$Title — finish".Replace(';', '\;')) +
		@(if ("$TabColor" -match '^#[0-9A-Fa-f]{6}$') { '--tabColor', $TabColor }) +
		@('--startingDirectory', $Directory.Replace(';', '\;')) + @($Command)
	$lock = Enter-TerminalTabLock
	try { & $Terminal @arguments } finally { Exit-TerminalTabLock $lock }
}
