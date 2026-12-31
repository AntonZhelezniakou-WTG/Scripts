# Invoke-OwnTabCommand of Common\TerminalTab.ps1, the division of the tab of a script: the commands of wt with the tab
# and the way back, in the window in front and while another program is in front (the window of the tab comes to the
# front before wt, your window comes back when Windows Terminal knows about it, and it comes back again after Windows
# Terminal takes the command line, also when Windows Terminal brings its window to the front twice, and to a window that
# you went to meanwhile). Your work in another program does not stop a division: it waits for a short pause of your
# input, and runs without one after the limit. The other cases are the waits for a pause in the window of the tab and
# for a window that is not on the screen, a refusal of Windows to bring the window to the front, a failure of wt, and a
# tab that UI Automation does not see. The test changes no window: a fake desktop replaces the windows, the tabs, the
# input time, and the lock, and the terminal is a script that records its arguments. The compiled type is checked only
# with a window that does not exist, in Windows. The last cases are the messages between a script in WSL and the bridge
# to Windows (Common\TerminalTabBridge.ps1).
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'TerminalTab'
$null = Set-TestEnvironment $root
. (Join-Path $testScripts 'Common\TerminalTab.ps1')

# ---- The compiled type ----

$compiled = Add-TerminalTabInput
Assert-Test 'the type compiles' ($compiled -and [bool]('TerminalTab.Native' -as [type])) "$compiled"
# Linux compiles the type, and only Windows can call it.
if (-not $IsLinux) {
Assert-Test 'a window that does not exist is not on the screen, does not come to the front, and has no program that knows it' (-not (Test-WindowShown 0) -and -not (Set-ForegroundWindowHandle 0) -and -not (Wait-WindowActive 0)) ''
Assert-Test 'the input time and the focus of the console' ((Get-InputIdleMilliseconds) -ge 0 -and (Get-ConsoleFocus) -in -1, 0, 1) "idle $(Get-InputIdleMilliseconds), focus $(Get-ConsoleFocus)"
$fine = [System.Diagnostics.Stopwatch]::StartNew()
Set-FineTimer $true
try { 1..50 | ForEach-Object { [System.Threading.Thread]::Sleep(1) } } finally { Set-FineTimer $false }
Assert-Test 'the fine timer: 50 sleeps of 1 millisecond take much less than 50 sleeps of Windows' ($fine.ElapsedMilliseconds -lt 400) "$($fine.ElapsedMilliseconds) ms"

}

# ---- The fake desktop ----

$tabWindow = 7
$yourWindow = 5
$mark = "$([char]0x200B)$([char]0x2060)$([char]0x200B)"
$recorder = Join-Path $root 'wt.ps1'
# The terminal: it records its arguments, and then does what Windows Terminal does in the case.
Set-Content -LiteralPath $recorder -Encoding utf8 -Value @'
$desk.Log.Add("wt $($args -join ' ')")
$desk.WtAt = $desk.Clock.Elapsed.TotalSeconds
if ($desk.AfterWt) { & $desk.AfterWt }
exit $desk.ExitCode
'@
function New-TerminalTabMark { $mark }
# These cases check the part that runs in Windows, also in Linux; the cases of the bridge come at the end.
function Test-TerminalTabBridge { $false }
function Set-TerminalTabTitle { param([string]$Text) $desk.Titles.Add($Text) }
# The windows of Windows Terminal from the top one down: the windows above, the window of the tab, and the windows below.
function Get-TerminalTabs {
	$desk.Reads++
	if ($desk.Missing) { return }
	foreach ($handle in $desk.Above) { [pscustomobject]@{ Handle = [long]$handle; Tabs = @([pscustomobject]@{ Index = 0; Name = 'Other'; Selected = $true }) } }
	[pscustomobject]@{ Handle = [long]$tabWindow; Tabs = @(
		[pscustomobject]@{ Index = 0; Name = 'Start'; Selected = $desk.Selected -eq 0 }
		[pscustomobject]@{ Index = 1; Name = 'Personal board'; Selected = $desk.Selected -eq 1 }
		[pscustomobject]@{ Index = 2; Name = "Work$mark"; Selected = $desk.Selected -eq 2 }
	) }
	foreach ($handle in $desk.Below) { [pscustomobject]@{ Handle = [long]$handle; Tabs = @([pscustomobject]@{ Index = 0; Name = 'Other'; Selected = $true }) } }
}
# Windows Terminal brings its window to the front some reads of the window in front after wt.
function Get-ForegroundWindowHandle {
	if ($desk.SummonIn -gt 0) {
		$desk.SummonIn--
		if (-not $desk.SummonIn) { $desk.Front = $tabWindow }
	}
	[long]$desk.Front
}
function Set-ForegroundWindowHandle {
	param([long]$Handle)
	if ($Handle -eq $tabWindow -and $desk.Refuse -gt 0) {
		$desk.Refuse--
		$desk.Log.Add("front $Handle refused")
		return $false
	}
	$desk.Log.Add("front $Handle")
	$desk.Front = $Handle
	# Windows Terminal brings its window to the front once more, in the same step after wt.
	if ($Handle -ne $tabWindow -and $desk.WtAt -and $desk.Again -gt 0) {
		$desk.Again--
		$desk.SummonIn = 2
	}
	$true
}
function Wait-WindowActive { param([long]$Handle) $desk.Log.Add("known $Handle"); $true }
function Set-FineTimer { param([bool]$On) }
function Test-WindowShown { param([long]$Handle) [bool](& $desk.Shown $Handle) }
function Get-InputIdleMilliseconds { [long](& $desk.Idle) }
function Get-ConsoleFocus { -1 }
function Enter-TerminalTabLock { 'lock' }
function Exit-TerminalTabLock { param($Lock) }

# Runs a division on a desktop with the given state, and returns what happened.
function Invoke-Division {
	param([hashtable]$State = @{})
	$script:desk = @{
		Front = $tabWindow; Selected = 1; Idle = { 5000 }; Shown = { $true }; Above = @(); Below = @(); Missing = $false
		Refuse = 0; SummonIn = 0; Again = 0; AfterWt = $null; WtAt = 0; ExitCode = 0; Reads = 0
		Log = [System.Collections.Generic.List[string]]::new()
		Notices = [System.Collections.Generic.List[string]]::new()
		Titles = [System.Collections.Generic.List[string]]::new()
	}
	foreach ($key in $State.Keys) { $desk[$key] = $State[$key] }
	$desk.Clock = [System.Diagnostics.Stopwatch]::StartNew()
	$result = Invoke-OwnTabCommand -Terminal $recorder -Title 'Work' -Arguments @('split-pane', '-H') -Name 'Check' -Waiting { param($Text) $desk.Notices.Add($Text) }
	[pscustomobject]@{
		Code = $result.Code; Log = ($desk.Log -join ' | '); Notices = @($desk.Notices); Seconds = $desk.Clock.Elapsed.TotalSeconds
		WtAt = $desk.WtAt; Front = $desk.Front; Reads = $desk.Reads; Titles = ($desk.Titles -join ' | ')
	}
}
function Get-Detail { param($Result) "code $($Result.Code); $($Result.Log); notices: $($Result.Notices -join ' / '); front $($Result.Front); wt at $([Math]::Round($Result.WtAt, 1)) s of $([Math]::Round($Result.Seconds, 1)) s; reads $($Result.Reads)" }
$toTab = 'wt --window 0 focus-tab -t 2 ; split-pane -H ; focus-tab -t 1'
# The window of the tab comes to the front, Windows Terminal knows about it, and your window comes back.
$touch = "front $tabWindow | known $tabWindow | front $yourWindow"
$frontNotice = 'Check divides this tab when this window of Windows Terminal is in front: Windows did not let it come to the front.'
# Windows Terminal brings its window to the front two reads of the window in front after wt.
$summon = { $desk.SummonIn = 2 }

# ---- The window of the tab is in front ----

$r = Invoke-Division
Assert-Test 'in front: wt goes to the tab and back, and no window changes' ($r.Code -eq 0 -and $r.Log -eq $toTab -and -not $r.Notices.Count -and $r.Seconds -lt 4) (Get-Detail $r)
Assert-Test 'the title gets the mark for the search, and loses it' ($r.Titles -eq "Work$mark | Work") $r.Titles

$r = Invoke-Division @{ Selected = 2 }
Assert-Test 'in front, in the tab itself: no way back' ($r.Log -eq 'wt --window 0 focus-tab -t 2 ; split-pane -H') (Get-Detail $r)

$r = Invoke-Division @{ Idle = { if ($desk.Clock.Elapsed.TotalSeconds -lt 1) { 300 } else { 5000 } } }
Assert-Test 'in front, while you type: the division waits for the pause, without a notice' ($r.Log -eq $toTab -and -not $r.Notices.Count -and $r.WtAt -ge 1) (Get-Detail $r)

$r = Invoke-Division @{ Idle = { if ($desk.Clock.Elapsed.TotalSeconds -lt 1) { 500 } else { 5000 } } }
Assert-Test 'in front: a pause of 0.5 seconds is not long enough' ($r.Log -eq $toTab -and $r.WtAt -ge 1) (Get-Detail $r)

# ---- Another program is in front ----

$r = Invoke-Division @{ Front = $yourWindow; AfterWt = $summon }
Assert-Test 'another program in front: the window of the tab comes to the front before wt, and your window comes back both times' ($r.Code -eq 0 -and $r.Log -eq "$touch | $toTab | front $yourWindow" -and $r.Front -eq $yourWindow -and -not $r.Notices.Count -and $r.WtAt -lt 1) (Get-Detail $r)

$r = Invoke-Division @{ Front = $yourWindow; AfterWt = $summon; Again = 1 }
Assert-Test 'Windows Terminal brings its window to the front twice: your window comes back twice' ($r.Log -eq "$touch | $toTab | front $yourWindow | front $yourWindow" -and $r.Front -eq $yourWindow) (Get-Detail $r)

$r = Invoke-Division @{ Front = $yourWindow; AfterWt = { $desk.Front = 9; $desk.SummonIn = 3 } }
Assert-Test 'you go to another window before Windows Terminal takes the command line: that window comes back' ($r.Log -eq "$touch | $toTab | front 9" -and $r.Front -eq 9) (Get-Detail $r)

$r = Invoke-Division @{ Front = $yourWindow; ExitCode = 3 }
Assert-Test 'wt fails: your window is in front, and the division does not wait for Windows Terminal' ($r.Code -eq 3 -and $r.Log -eq "$touch | $toTab" -and $r.Front -eq $yourWindow -and $r.Seconds -lt 2) (Get-Detail $r)

# Your work in another program does not stop a division.
$r = Invoke-Division @{ Front = $yourWindow; AfterWt = $summon; Idle = { if ($desk.Clock.Elapsed.TotalSeconds -lt 1) { 100 } else { 450 } } }
Assert-Test 'another program, while you work there: the division runs at a pause of 0.4 seconds' ($r.Log -eq "$touch | $toTab | front $yourWindow" -and $r.WtAt -ge 1 -and $r.WtAt -lt 2.5 -and -not $r.Notices.Count) (Get-Detail $r)

$r = Invoke-Division @{ Front = $yourWindow; AfterWt = $summon; Idle = { 100 } }
Assert-Test 'another program, without a pause of your input: the division runs after 3 seconds, without a notice' ($r.Code -eq 0 -and $r.Log -eq "$touch | $toTab | front $yourWindow" -and $r.WtAt -ge 3 -and $r.WtAt -lt 4.5 -and $r.Front -eq $yourWindow -and -not $r.Notices.Count) (Get-Detail $r)
Assert-Test 'the wait for the pause reads the tabs only at its start and its end' ($r.Reads -le 4) "reads $($r.Reads)"

# You come to the window of the tab while the division waits for a pause in another program: it goes on as in front.
$r = Invoke-Division @{ Front = $yourWindow; Idle = { if ($desk.Clock.Elapsed.TotalSeconds -lt 1) { 100 } else { $desk.Front = $tabWindow; 5000 } } }
Assert-Test 'you come to the window of the tab during the wait: no window changes' ($r.Log -eq $toTab -and $r.Front -eq $tabWindow -and $r.WtAt -lt 2.5) (Get-Detail $r)

# ---- The window of the tab is not on the screen ----

$r = Invoke-Division @{ Front = $yourWindow; AfterWt = $summon; Shown = { $desk.Clock.Elapsed.TotalSeconds -ge 1.5 } }
Assert-Test 'a window that is not on the screen: the division waits for it, with a notice, and changes no window meanwhile' ($r.Log -eq "$touch | $toTab | front $yourWindow" -and $r.WtAt -ge 1.5 -and $r.Notices.Count -eq 1 -and $r.Notices[0] -eq 'Check divides this tab when this window of Windows Terminal is on the screen: it is minimized or on another desktop.') (Get-Detail $r)

# ---- Windows refuses to bring the window of the tab to the front ----

# Windows Terminal cannot bring its window to the front then either: wt goes to the window that was in front last.
$r = Invoke-Division @{ Front = $yourWindow; Refuse = 1 }
Assert-Test 'a refusal with one window of Windows Terminal: wt runs at once, and no window changes' ($r.Code -eq 0 -and $r.Log -eq "front $tabWindow refused | front $yourWindow | $toTab" -and $r.WtAt -lt 1 -and $r.Front -eq $yourWindow -and -not $r.Notices.Count) (Get-Detail $r)

$r = Invoke-Division @{ Front = $yourWindow; Refuse = 1; Below = @(8) }
Assert-Test 'a refusal with the window of the tab above the other windows: wt runs at once' ($r.Log -eq "front $tabWindow refused | front $yourWindow | $toTab" -and $r.WtAt -lt 1 -and -not $r.Notices.Count) (Get-Detail $r)

$r = Invoke-Division @{ Front = $yourWindow; AfterWt = $summon; Refuse = 1; Above = @(8) }
Assert-Test 'a refusal with another window of Windows Terminal above: a notice, and the next try 3 seconds later' ($r.Log -eq "front $tabWindow refused | front $yourWindow | $touch | $toTab | front $yourWindow" -and $r.WtAt -ge 3 -and $r.Notices.Count -eq 1 -and $r.Notices[0] -eq $frontNotice) (Get-Detail $r)

# A minimized window goes below the other windows, but Windows Terminal can have had it in front last.
$r = Invoke-Division @{ Front = $yourWindow; AfterWt = $summon; Refuse = 1; Below = @(8); Shown = { param($Handle) $Handle -ne 8 } }
Assert-Test 'a refusal with another window of Windows Terminal that is not on the screen: a notice, and the next try' ($r.Log -eq "front $tabWindow refused | front $yourWindow | $touch | $toTab | front $yourWindow" -and $r.WtAt -ge 3 -and $r.Notices.Count -eq 1 -and $r.Notices[0] -eq $frontNotice) (Get-Detail $r)

# ---- UI Automation does not see the tab ----

$r = Invoke-Division @{ Missing = $true; Front = $yourWindow }
Assert-Test 'no tab with the mark for 5 seconds: wt divides the active tab, and no window changes' ($r.Code -eq 0 -and $r.Log -eq 'wt --window 0 split-pane -H' -and $r.WtAt -ge 5 -and $r.WtAt -lt 9 -and -not $r.Notices.Count) (Get-Detail $r)

# ---- The bridge from WSL to Windows ----
# A script in place of Common\TerminalTabBridge.ps1 speaks its protocol with this side.

function ConvertTo-WindowsPath { param([string]$Path) $script:bridge }
function Get-WindowsPwsh { $testPwsh }
function Test-TerminalTabBridge { $true }
$script:locks = [System.Collections.Generic.List[string]]::new()
function Enter-TerminalTabLock { if ($script:lockBusy) { $script:locks.Add('busy'); $script:lockBusy = $false; return $null }; $script:locks.Add('enter'); [IO.MemoryStream]::new() }
function Exit-TerminalTabLock { param($Lock) if ($Lock) { $script:locks.Add('exit') } }
$script:bridge = Join-Path $root 'bridge.ps1'
$received = Join-Path $root 'bridge-request.json'
Set-Content -LiteralPath $script:bridge -Encoding utf8 -Value @"
[Console]::InputEncoding = [Console]::OutputEncoding = [Text.UTF8Encoding]::new(`$false)
[IO.File]::WriteAllText('$received', [Console]::In.ReadLine())
[Console]::Out.WriteLine('{"type":"waiting","text":"Check waits — ждёт"}')
do { [Console]::Out.WriteLine('{"type":"lock"}') } until ([Console]::In.ReadLine() -eq 'locked')
[Console]::Out.WriteLine('{"type":"unlock"}')
[Console]::Out.WriteLine('{"type":"result","code":4,"output":["one"]}')
"@
$script:lockBusy = $true
$r = Invoke-Division
$request = [IO.File]::ReadAllText($received) | ConvertFrom-Json
Assert-Test 'bridge: the request has the mark, the title, the name, and the commands' ($request.mark -eq $mark -and $request.title -eq 'Work' -and $request.name -eq 'Check' -and ($request.arguments -join ' ') -eq 'split-pane -H') ([IO.File]::ReadAllText($received))
Assert-Test 'bridge: the result, the notice, and the title with the mark and without it' ($r.Code -eq 4 -and ($r.Notices -join '|') -eq 'Check waits — ждёт' -and $r.Titles -eq "Work$mark | Work") (Get-Detail $r)
Assert-Test 'bridge: a lock that is not free gives the answer busy, and the next one is held until unlock' (($script:locks -join ' ') -eq 'busy enter exit') ($script:locks -join ' ')
Set-Content -LiteralPath $script:bridge -Encoding utf8 -Value "[Console]::Out.WriteLine('{""type"":""error"",""text"":""no tab""}'); exit 1"
$problem = try { $null = Invoke-Division; 'no error' } catch { $_.Exception.Message }
Assert-Test 'bridge: a problem of the bridge is an error with its text' ($problem -eq 'no tab') $problem
Set-Content -LiteralPath $script:bridge -Encoding utf8 -Value 'exit 3'
$problem = try { $null = Invoke-Division; 'no error' } catch { $_.Exception.Message }
Assert-Test 'bridge: a bridge without a result is an error with its exit code' ($problem -match 'gave no result \(exit code 3\)') $problem

Complete-Test
