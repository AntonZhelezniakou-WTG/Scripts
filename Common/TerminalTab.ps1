# The tab of this console in Windows Terminal. wt divides the active pane of its last window and has no option for
# another tab, so a script that divides its own tab would divide the tab where you are now. Invoke-OwnTabCommand finds
# the tab of this console with UI Automation, and gives wt its commands between a focus-tab to this tab and a focus-tab
# back to the tab where you were. It does so also while you work in another program: then the window of the tab comes to
# the front only for a moment. Windows Terminal runs the actions of command lines that come close together
# interleaved: the divisions of tabs and the new tabs of Open-TerminalTab and rboard take one lock (Enter-TerminalTabLock)
# until Windows Terminal has run their actions. In a pane of Rex, Common\Rex.ps1 does this work, without these steps.
# common.ps1 loads this file; Common\AspectReviewPane.ps1 loads it alone, without the time of common.ps1.

. (Join-Path $PSScriptRoot 'Platform.ps1')
. (Join-Path $PSScriptRoot 'Rex.ps1')

# The settings files of Windows Terminal: of the Store package, of its preview, and of an installation without a package.
function Get-TerminalSettingsPaths {
	$base = Get-WindowsLocalDataFolder
	if (-not $base) { return }
	@(
		Join-Path $base 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json'
		Join-Path $base 'Packages\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState\settings.json'
		Join-Path $base 'Microsoft\Windows Terminal\settings.json'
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
	foreach ($handle in [TerminalTab.Native]::ProcessWindows($processes)) {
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

# The window in front and the way to bring a window there, the time since your last key or mouse input, the focus of
# this console, and the windows of processes. Compiling the type takes some tenths of a second: Invoke-OwnTabCommand
# does it before the search. Returns $false when Add-Type cannot compile it, such as in constrained language mode. A
# PowerShell session keeps a compiled type until it ends, and a command that you type by its name runs in your session:
# give the type a new name when its members change (the earlier names are TerminalTab.WindowInput,
# TerminalTab.Desktop, and TerminalTab.Windows).
function Add-TerminalTabInput {
	if ('TerminalTab.Native' -as [type]) { return $true }
	try {
		Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;

namespace TerminalTab {
	public static class Native {
		[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();

		delegate bool WindowCallback(IntPtr window, IntPtr parameter);
		[DllImport("user32.dll")] static extern bool EnumWindows(WindowCallback callback, IntPtr parameter);
		[DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint processId);
		[DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr window);
		[DllImport("user32.dll")] static extern bool IsWindow(IntPtr window);
		[DllImport("user32.dll")] static extern bool IsIconic(IntPtr window);
		[DllImport("user32.dll")] static extern bool IsHungAppWindow(IntPtr window);
		[DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr window);
		[DllImport("user32.dll")] static extern bool AttachThreadInput(uint thread, uint other, bool attach);
		[DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
		[DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr window, int attribute, out int value, int size);
		[DllImport("winmm.dll")] static extern uint timeBeginPeriod(uint period);
		[DllImport("winmm.dll")] static extern uint timeEndPeriod(uint period);

		[StructLayout(LayoutKind.Sequential)]
		struct Rectangle { public int Left, Top, Right, Bottom; }

		[StructLayout(LayoutKind.Sequential)]
		struct ThreadWindows { public int Size; public int Flags; public IntPtr Active, Focus, Capture, MenuOwner, MoveSize, Caret; public Rectangle CaretPlace; }

		[DllImport("user32.dll")] static extern bool GetGUIThreadInfo(uint thread, ref ThreadWindows info);

		// Whether you can see the window when it comes to the front: it is not minimized, and it is on this virtual
		// desktop (Windows cloaks the windows of the other desktops).
		public static bool IsShown(long handle) {
			var window = new IntPtr(handle);
			if (!IsWindow(window) || !IsWindowVisible(window) || IsIconic(window)) return false;
			int cloaked;
			return DwmGetWindowAttribute(window, 14, out cloaked, 4) != 0 || cloaked == 0;
		}

		// Brings a window to the front, and returns whether it is there then. Windows lets a program do this only from
		// the thread of the window in front: the input of this thread joins that thread for the call, as Windows
		// Terminal does for its own windows. A window in front that does not respond is left alone: the call would wait.
		public static bool Activate(long handle) {
			var window = new IntPtr(handle);
			if (!IsWindow(window)) return false;
			var front = GetForegroundWindow();
			if (front == window) return true;
			uint process;
			var own = GetCurrentThreadId();
			var other = front == IntPtr.Zero || IsHungAppWindow(front) ? 0 : GetWindowThreadProcessId(front, out process);
			var joined = other != 0 && other != own && AttachThreadInput(own, other, true);
			try {
				SetForegroundWindow(window);
			} finally {
				if (joined) AttachThreadInput(own, other, false);
			}
			for (var tries = 0; tries < 20; tries++) {
				if (GetForegroundWindow() == window) return true;
				Thread.Sleep(10);
			}
			return false;
		}

		// Waits until the thread of a window that came to the front has it as its active window: its program then got the
		// message about it, which a program reads later than Windows changes the window in front. Returns the
		// milliseconds of the wait, or -1 when the limit ends it.
		public static int WaitActive(long handle, int limit) {
			var window = new IntPtr(handle);
			uint process;
			var thread = GetWindowThreadProcessId(window, out process);
			if (thread == 0) return -1;
			var watch = Stopwatch.StartNew();
			FineTimer(true);
			try {
				while (watch.ElapsedMilliseconds < limit) {
					var info = new ThreadWindows { Size = Marshal.SizeOf(typeof(ThreadWindows)) };
					if (GetGUIThreadInfo(thread, ref info) && info.Active == window) return (int)watch.ElapsedMilliseconds;
					Thread.Sleep(1);
				}
			} finally {
				FineTimer(false);
			}
			return -1;
		}

		// Windows gives a sleep of about 16 milliseconds: with the fine timer, a sleep of 1 millisecond takes 1 to 2.
		public static void FineTimer(bool on) {
			if (on) timeBeginPeriod(1); else timeEndPeriod(1);
		}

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
	[long][TerminalTab.Native]::GetForegroundWindow()
}

# Brings the window to the front: $true when it is there then.
function Set-ForegroundWindowHandle {
	param([long]$Handle)
	[TerminalTab.Native]::Activate($Handle)
}

# Whether the window is on the screen: not minimized, and on this virtual desktop.
function Test-WindowShown {
	param([long]$Handle)
	[TerminalTab.Native]::IsShown($Handle)
}

# Waits until the program of a window that came to the front knows it, for at most 300 milliseconds: $true when it does.
function Wait-WindowActive {
	param([long]$Handle)
	[TerminalTab.Native]::WaitActive($Handle, 300) -ge 0
}

# The fine timer of Windows, for sleeps of about 1 millisecond: each start needs its stop.
function Set-FineTimer {
	param([bool]$On)
	[TerminalTab.Native]::FineTimer($On)
}

function Get-InputIdleMilliseconds {
	[long][TerminalTab.Native]::IdleMilliseconds()
}

function Get-ConsoleFocus {
	[TerminalTab.Native]::ConsoleFocus()
}

# The title of this console, which is the title of its tab while its pane is the active one.
function Set-TerminalTabTitle {
	param([string]$Text)
	$Host.UI.RawUI.WindowTitle = $Text
}

# The pause of your input before a division, in milliseconds. In the window of the tab, the division waits for the
# pause. In another program, where the window of the tab takes the front only for a moment, your work must not stop a
# division: it waits for a shorter pause, and after the limit it runs without one.
$terminalTabPause = 700
$terminalTabAwayPause = 400
$terminalTabAwayLimit = 3000
# The lock of the changes of the tabs, for at most 5 seconds: a holder keeps it only while Windows Terminal runs its
# actions. Returns the lock, or $null without it; Exit-TerminalTabLock gives it back. The lock of a process that ended,
# such as with its closed tab, passes on.
function Enter-TerminalTabLock {
	if ($IsLinux) { return Enter-WslTabLock }
	$lock = [System.Threading.Mutex]::new($false, (Get-SharedLockName 'Scripts.OwnTabCommand'))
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
	param([IDisposable]$Lock)
	if (-not $Lock) { return }
	if ($Lock -is [System.Threading.Mutex]) { try { $Lock.ReleaseMutex() } catch { } }
	$Lock.Dispose()
}

# The lock in WSL: an open file without sharing, which .NET locks with flock, as rboard does for its tabs. The system
# gives the lock of a process that ended to the next one.
function Get-WslTabLockPath {
	Join-Path (Get-LocalDataFolder) 'rboard/tabs.lock'
}

function Enter-WslTabLock {
	$path = Get-WslTabLockPath
	$null = [IO.Directory]::CreateDirectory((Split-Path -Parent $path))
	$watch = [System.Diagnostics.Stopwatch]::StartNew()
	while ($true) {
		try { return [IO.File]::Open($path, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None) } catch [IO.IOException] { }
		if ($watch.Elapsed.TotalSeconds -ge 5) { return $null }
		Start-Sleep -Milliseconds 100
	}
}

# The place of the tab whose title has the mark: the Handle of its window, whether that window is in Front, the Index of
# the tab, and the Index of the selected tab of that window (-1 without one). Returns $null without the tab. The State
# tells what a division can do now:
#   ready   The window is in front, and your input paused: wt does not undo a change of the tab that you make at that
#           moment, and your keys do not go into the tab of the commands.
#   away    Another program is in front, and the window is on the screen: the division brings the window to the front
#           for a moment (Invoke-OwnTabCommand). Your input paused for a short time, or Now tells not to wait for that.
#   busy    You work now, in the window or in another program: the division waits for the pause.
#   hidden  The window is minimized or on another virtual desktop, where a division would bring it into your view: the
#           division waits for you.
# Top tells that the window is probably the window of Windows Terminal that was in front last: Windows gives its windows
# from the top one down, the window is the first of them, and each other one is on the screen (a minimized window goes
# to the end of that order).
function Find-TerminalTab {
	param([string]$Mark, [switch]$Now)
	$windows = @(Get-TerminalTabs)
	foreach ($window in $windows) {
		$own = @($window.Tabs | Where-Object { $_.Name.Contains($Mark) }) | Select-Object -First 1
		if (-not $own) { continue }
		$selected = @($window.Tabs | Where-Object Selected) | Select-Object -First 1
		$front = (Get-ForegroundWindowHandle) -eq $window.Handle
		$state = if ($front) {
			if ((Get-InputIdleMilliseconds) -lt $terminalTabPause) { 'busy' } else { 'ready' }
		} elseif (-not (Test-WindowShown $window.Handle)) {
			'hidden'
		} elseif (-not $Now -and (Get-InputIdleMilliseconds) -lt $terminalTabAwayPause) {
			'busy'
		} else {
			'away'
		}
		$top = $windows[0].Handle -eq $window.Handle -and -not @($windows | Where-Object { $_.Handle -ne $window.Handle -and -not (Test-WindowShown $_.Handle) }).Count
		return [pscustomobject]@{ State = $state; Front = $front; Top = $top; Handle = $window.Handle; Index = $own.Index; Selected = $(if ($selected) { $selected.Index } else { -1 }) }
	}
	$null
}
# Runs commands of wt in the tab of this console, also while you are in another tab or in another program: wt goes to
# this tab, runs them, and goes back to the tab where you were, all in one command line. Arguments are the commands, such
# as split-pane and move-focus, separated with ';'. The tab is the tab whose active pane is this console: Title is the
# title of this console, which gets the mark for the search and then stays. In the window of the tab, the commands wait
# for a pause of your input (Find-TerminalTab).
#
# Your work in another program does not stop the commands: they wait for a pause of 0.4 seconds in your input for at most
# 3 seconds, and then run without one. Windows Terminal gives a command line of `wt --window 0` to its window that was in
# front last, and brings that window to the front (the source of Windows Terminal: WindowEmperor::_dispatchCommandline
# and AppHost::DispatchCommandline). So the division does two things around wt. Before wt, it brings the window of the
# tab to the front, which makes it the last window, and brings your window back when Windows Terminal knows about it.
# After wt, it waits until Windows Terminal brings the window of the tab to the front, which tells that Windows Terminal
# took the command line, and brings your window back again. Each time, the window of the tab is in front for some
# milliseconds: a key that you press in that time goes to Windows Terminal, and a menu that is open in your program can
# close. Windows can refuse the first step, such as while a window of an administrator is in front or the screen is
# locked. Then the division runs wt when the window of the tab is probably the last one (Top of Find-TerminalTab), and
# else it tries again each 3 seconds.
#
# When UI Automation does not see the tab for 5 seconds, such as in a renamed tab or outside Windows Terminal, wt runs the
# commands in the active tab, once this console has the focus by the focus events in its input (without them, it has the
# focus). Waiting gets a text for you, such as "Impl divides this tab when you come back to it.", at the start of each
# kind of wait; Name is the name of the script in it. Returns { Code; Output } of wt.
function Invoke-OwnTabCommand {
	param([string]$Terminal, [string]$Title, [object[]]$Arguments, [string]$Name, [scriptblock]$Waiting)
	if (Test-TerminalTabBridge) { return Invoke-WslOwnTabCommand -Title $Title -Arguments $Arguments -Name $Name -Waiting $Waiting }
	$known = Add-TerminalTabInput
	$mark = New-TerminalTabMark
	if ($known) { try { Set-TerminalTabTitle "$Title$mark" } catch { $known = $false } }
	# PowerShell names ignore case, so no variable here is called like the parameter Waiting.
	$told = @{}
	$retryDelay = 0
	# The time since which another program is in front with the window of the tab on the screen.
	$away = $null
	try {
		while ($true) {
			if ($retryDelay) {
				Start-Sleep -Milliseconds $retryDelay
				$retryDelay = 0
			}
			# The title reaches Windows Terminal through the console host, which can take a moment. A read of UI Automation
			# can fail, such as while a tab closes: the search goes on, and the 5 seconds count from the last time that it saw
			# the tab.
			$place = $null
			if ($known) {
				$watch = [System.Diagnostics.Stopwatch]::StartNew()
				$hidden = $null
				while ($true) {
					# A window that is not on the screen can stay so for long: only the window in front and that window are
					# checked, because a read of UI Automation costs much more.
					if ($hidden) {
						if ((Get-ForegroundWindowHandle) -ne $hidden -and -not (Test-WindowShown $hidden)) {
							$watch.Restart()
							Start-Sleep -Milliseconds 200
							continue
						}
						$hidden = $null
					}
					$found = try { Find-TerminalTab $mark -Now:([bool]$away -and $away.ElapsedMilliseconds -ge $terminalTabAwayLimit) } catch { $null }
					$state = if ($found) { $found.State }
					if ($state -in 'ready', 'away') {
						$place = $found
						break
					}
					if ($state -eq 'hidden') {
						if (-not $told['window'] -and $Waiting) { & $Waiting "$Name divides this tab when this window of Windows Terminal is on the screen: it is minimized or on another desktop." }
						$told['window'] = $true
						$hidden = $found.Handle
						$away = $null
						$watch.Restart()
					} elseif ($state -eq 'busy') {
						$watch.Restart()
						if ($found.Front) {
							$away = $null
						} else {
							# You work in another program: the short pause of your input or the limit ends the wait, which reads
							# no tabs.
							if (-not $away) { $away = [System.Diagnostics.Stopwatch]::StartNew() }
							while ($away.ElapsedMilliseconds -lt $terminalTabAwayLimit -and (Get-InputIdleMilliseconds) -lt $terminalTabAwayPause -and (Get-ForegroundWindowHandle) -ne $found.Handle) {
								Start-Sleep -Milliseconds 30
							}
							continue
						}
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
				$window = $null
				$yours = $null
				if ($place) {
					# The place again under the lock: another tab can have changed the tabs, or you can have gone to another
					# tab or program. The wait for the pause in another program is over.
					$found = try { Find-TerminalTab $mark -Now:($place.State -eq 'away') } catch { $null }
					if (-not $found -or $found.State -notin 'ready', 'away') { continue }
					$commands = @('focus-tab', '-t', $found.Index, ';') + $commands
					if ($found.Selected -ge 0 -and $found.Selected -ne $found.Index) { $commands += @(';', 'focus-tab', '-t', $found.Selected) }
					if ($found.State -eq 'away') {
						# The window of the tab becomes the last window of Windows Terminal that was in front. Windows Terminal
						# notes the time when it gets the message about it: your window comes back right after that.
						$window = $found.Handle
						$yours = Get-ForegroundWindowHandle
						$fronted = Set-ForegroundWindowHandle $window
						if ($fronted) { $null = Wait-WindowActive $window }
						# Also after a refusal: the window of the tab can come to the front a moment later.
						if ($yours) { $null = Set-ForegroundWindowHandle $yours }
						if (-not $fronted -and -not $found.Top) {
							if (-not $told['front'] -and $Waiting) { & $Waiting "$Name divides this tab when this window of Windows Terminal is in front: Windows did not let it come to the front." }
							$told['front'] = $true
							$retryDelay = 3000
							continue
						}
					}
				}
				$ErrorActionPreference = 'Continue'
				$output = @(& $Terminal --window 0 @commands 2>&1 | ForEach-Object { "$_" })
				$code = $LASTEXITCODE
				if ($window -and -not $code) {
					# Windows Terminal brings the window of the tab to the front when it takes the command line: the window
					# where you work comes back at once, so the watch reads the window in front each millisecond. Windows
					# Terminal can bring its window to the front once more in the same step, so the watch goes on for a
					# moment. A window that you went to meanwhile is your window then.
					$summon = [System.Diagnostics.Stopwatch]::StartNew()
					$until = 3000
					$summoned = $false
					Set-FineTimer $true
					try {
						while ($summon.ElapsedMilliseconds -lt $until) {
							$front = Get-ForegroundWindowHandle
							if ($front -eq $window) {
								if ($yours) { $null = Set-ForegroundWindowHandle $yours }
								if (-not $summoned) {
									$summoned = $true
									$until = $summon.ElapsedMilliseconds + 400
								}
							} elseif ($front) {
								$yours = $front
							}
							[System.Threading.Thread]::Sleep(1)
						}
					} finally {
						Set-FineTimer $false
					}
				}
				# Windows Terminal runs the actions after wt ends, one by one.
				if (-not $code) { Start-Sleep -Milliseconds 1500 }
				return [pscustomobject]@{ Code = $code; Output = $output }
			} finally {
				Exit-TerminalTabLock $lock
			}
		}
	} finally {
		try { Set-TerminalTabTitle $Title } catch { }
	}
}

# ---- The tab in WSL ----

# Whether a process of Windows must divide the tab: this one runs in Linux. The tests replace this function.
function Test-TerminalTabBridge { $IsLinux }

# Invoke-OwnTabCommand in WSL. Only a process of Windows can read the tabs, the window in front, and your input: pwsh.exe
# runs the same Invoke-OwnTabCommand there (Common\TerminalTabBridge.ps1). This side gives the title its mark, because
# only this console belongs to the tab, shows the texts of the waits, and holds the lock of the tabs in Linux while the
# bridge changes them. The two sides write one line of JSON for each message.
function Invoke-WslOwnTabCommand {
	param([string]$Title, [object[]]$Arguments, [string]$Name, [scriptblock]$Waiting)
	$program = Get-WindowsPwsh
	if (-not $program) { throw 'pwsh.exe of Windows is not on PATH: it divides the tab of Windows Terminal.' }
	$mark = New-TerminalTabMark
	$info = [System.Diagnostics.ProcessStartInfo]::new($program)
	foreach ($argument in '-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', (ConvertTo-WindowsPath (Join-Path $PSScriptRoot 'TerminalTabBridge.ps1'))) { $info.ArgumentList.Add($argument) }
	$info.UseShellExecute = $false
	$info.RedirectStandardInput = $true
	$info.RedirectStandardOutput = $true
	$info.RedirectStandardError = $true
	$utf8 = [Text.UTF8Encoding]::new($false)
	$info.StandardInputEncoding = $utf8
	$info.StandardOutputEncoding = $utf8
	$info.StandardErrorEncoding = $utf8
	$lock = $null
	$process = $null
	try {
		Set-TerminalTabTitle "$Title$mark"
		$process = [System.Diagnostics.Process]::Start($info)
		$problem = $process.StandardError.ReadToEndAsync()
		$process.StandardInput.WriteLine((ConvertTo-Json -Compress -Depth 5 -InputObject ([ordered]@{ mark = $mark; title = $Title; name = $Name; arguments = @($Arguments | ForEach-Object { "$_" }) })))
		$process.StandardInput.Flush()
		$result = $null
		while ($true) {
			# Short waits keep Ctrl+C responsive.
			$read = $process.StandardOutput.ReadLineAsync()
			while (-not $read.Wait(200)) { }
			$line = $read.Result
			if ($null -eq $line) { break }
			$message = try { $line | ConvertFrom-Json } catch { $null }
			switch ("$($message.type)") {
				'waiting' { if ($Waiting) { & $Waiting ([string]$message.text) } }
				'lock' {
					$lock = Enter-TerminalTabLock
					$process.StandardInput.WriteLine($(if ($lock) { 'locked' } else { 'busy' }))
					$process.StandardInput.Flush()
				}
				'unlock' { Exit-TerminalTabLock $lock; $lock = $null }
				'error' { throw [string]$message.text }
				'result' { $result = [pscustomobject]@{ Code = [int]$message.code; Output = @($message.output) } }
			}
		}
		$process.WaitForExit()
		if ($result) { return $result }
		$text = @($problem.Result -split '\r?\n' | Where-Object { $_.Trim() })[0]
		throw "the bridge to Windows Terminal gave no result (exit code $($process.ExitCode))$(if ($text) { ": $text" })"
	} finally {
		Exit-TerminalTabLock $lock
		if ($process) {
			try { if (-not $process.HasExited) { $process.Kill($true) } } catch { }
			$process.Dispose()
		}
		try { Set-TerminalTabTitle $Title } catch { }
	}
}

# ---- The pane of a finish script ----

# The command line of a finish script for wt, each value with an escaped ';'.
function Get-FinishCommandLine {
	param([string]$Directory, [string[]]$Command)
	@(Get-PaneShell -Pwsh $Command[0] -Directory $Directory) + @($Command | Select-Object -Skip 1) | ForEach-Object { $_.Replace(';', '\;') }
}

# Opens a finish script, such as FinishReview, FinishAnswers, or FinishTriage, in a pane of this tab right under its top
# pane: wt goes from the top pane to the pane below it in the left column (the pane of Codex), divides it, and gives the
# lower 40% to the script, which then swaps with the upper part. Thus the script has 60% of the column, under the lines
# of the top pane. Command is PowerShell with the arguments of the script, and Directory is the folder of the pane. Rex
# gives the script the same place (Open-RexFinishPane). In Windows Terminal, the pane takes a profile of PowerShell that
# closes a pane after its end (Get-TerminalClosingProfile), with the colors of the default profile: a pane of a profile
# with closeOnExit never would stay after the script. Waiting gets the texts of Invoke-OwnTabCommand, and Name names the
# script in them. Throws without such a profile, or when wt or rex fails.
function Open-TerminalFinishPane {
	param([string]$Terminal, [string]$Title, [string]$TabColor, [string]$Directory, [string[]]$Command, [string]$Name, [scriptblock]$Waiting)
	if (Test-RexProgram $Terminal) {
		Open-RexFinishPane -Terminal $Terminal -Label $Name -Directory $Directory -Command $Command
		return
	}
	$closing = Get-TerminalClosingProfile
	if (-not $closing) { throw 'Windows Terminal has no profile of PowerShell that closes its pane after its end: give one closeOnExit graceful in the settings of Windows Terminal' }
	$options = @('-p', $closing.Guid) + @(if ($closing.ColorScheme) { '--colorScheme', $closing.ColorScheme.Replace(';', '\;') }) +
		@('--title', "$Title — finish".Replace(';', '\;'), '--suppressApplicationTitle') +
		@(if ("$TabColor" -match '^#[0-9A-Fa-f]{6}$') { '--tabColor', $TabColor }) +
		@(Get-PaneDirectoryOption $Directory)
	$commands = @('move-focus', 'down', ';', 'move-focus', 'left', ';', 'split-pane', '-H', '-s', '0.4') + $options + @(Get-FinishCommandLine $Directory $Command) + @(';', 'swap-pane', 'up')
	$result = Invoke-OwnTabCommand -Terminal $Terminal -Title $Title -Arguments $commands -Name $Name -Waiting $Waiting
	if ($result.Code) { throw "$(Split-Path $Terminal -Leaf) ended with exit code $($result.Code): $($result.Output -join ' ')" }
}

# Opens a finish script in a new tab with the title and the color of the top pane, when the tab cannot divide. A
# profile that closes a tab after its end comes first (Get-TerminalClosingProfile); else the tab stays after the end of
# the script. Command and Directory: as in Open-TerminalFinishPane. Throws when Rex does not open the tab.
function Open-TerminalFinishTab {
	param([string]$Terminal, [string]$Title, [string]$TabColor, [string]$Directory, [string[]]$Command)
	if (Test-RexProgram $Terminal) {
		$answer = Open-RexTab -Terminal $Terminal -Title "$Title — finish" -TabColor $TabColor -Directory $Directory -Command $Command
		if ($answer.Code) { throw "rex did not open a tab (exit code $($answer.Code)): $($answer.Text)" }
		return
	}
	$closing = Get-TerminalClosingProfile
	$arguments = @('--window', '0', 'new-tab') + @(if ($closing) { '-p', $closing.Guid; if ($closing.ColorScheme) { '--colorScheme', $closing.ColorScheme.Replace(';', '\;') } }) +
		@('--title', "$Title — finish".Replace(';', '\;')) +
		@(if ("$TabColor" -match '^#[0-9A-Fa-f]{6}$') { '--tabColor', $TabColor }) +
		@(Get-PaneDirectoryOption $Directory) + @(Get-FinishCommandLine $Directory $Command)
	$lock = Enter-TerminalTabLock
	try { & $Terminal @arguments } finally { Exit-TerminalTabLock $lock }
}
