# Terminal tabs

**Terminal tabs**: `Get-TerminalProgram` in `common.ps1` gives the program that opens tabs: `wt` in Windows Terminal, or `rex` in Rex.
This document describes Windows Terminal. [Rex.md](Rex.md) describes Rex.

## Open a tab

- Windows Terminal sets `$env:WT_SESSION`.
- Outside Windows Terminal and Rex, or when the program is not on `PATH`, the result is `$null`.
- Open a tab with `Open-TerminalTab -Terminal <program> -Title <t> -Directory <d> -Command 'pwsh', '-NoLogo'`.
- To keep the tab open after its command, add `'-NoExit'` and `'-Command'` or `'-File'` with a value.
- Each item of `-Command` is one argument.
- In Windows Terminal, `Open-TerminalTab` runs `wt --window 0 new-tab`.
- `wt` divides its command line at `;`.
- Thus `Open-TerminalTab` puts a `\` before each `;` in all values.
- Windows Terminal switches to the new tab: it cannot open a tab in the background.
- Without a program, the script shows a `cd` hint or does the work in the current console.
- Keep the two branches in any UX change.
- Worktree creation writes a temp `pwsh` script to `$env:TEMP` and runs it in the new tab.

## Divide the tab of a script

- `wt` divides the active pane of the most recent window, not the tab of the script, and has no option for another tab.
- Divide the tab of a script only with `Invoke-OwnTabCommand` (`Common/TerminalTab.ps1`).
- Get the program for this work with `Get-TerminalProgram -OwnTab`.
- It gives the console a title with an invisible mark (zero-width characters), finds the tab with this mark and the selected tab through UI Automation (the `TabItem` elements of the window, in the order of `focus-tab -t`), and sends one `wt --window 0` command line: `focus-tab -t <tab>`, the commands, and `focus-tab -t <your tab>`.
- `Get-TerminalTabs` takes the windows of Windows Terminal from the window list of Windows (`EnumWindows`), and UI Automation reads only these windows.
- Do not search from the root of UI Automation: it waits about 5 seconds for each window of a program that does not respond.
- It waits for a pause of 0.7 seconds in your key and mouse input (`GetLastInputInfo`), and reads the tabs again: the return to your tab must not undo a change of the tab that you make at that moment, and your keys must not go into the tab of the commands.
- `Find-TerminalTab` gives the state: `ready`, `away`, `busy`, or `hidden`.
- A division must also run while you work in another program.
- A wait for the window of the tab stops the agents for the time that you are away.
- Windows Terminal gives a command line of `wt --window 0` to its window that was in front last, and brings that window to the front (`WindowEmperor::_dispatchCommandline` and `AppHost::DispatchCommandline` in its source).
- So with another program in front (`away`), the division waits for a pause of 0.4 seconds for at most 3 seconds, and then runs without one (`$terminalTabAwayPause`, `$terminalTabAwayLimit`).
- It does two steps around `wt`.
- Before `wt`, it brings the window of the tab to the front (`Set-ForegroundWindowHandle`), which makes it the last window.
- It brings your window back when Windows Terminal knows about its window (`Wait-WindowActive`).
- After `wt`, Windows Terminal brings the window of the tab to the front, usually two times: the division brings your window back each time.
- Each time, the window of the tab is in front for about 30 milliseconds.
- A key that you press in that time goes to Windows Terminal, and an open menu of your program can close.
- Windows lets a program bring a window to the front only from the thread of the window in front.
- Thus `Activate` of the compiled type joins the input of its thread to that thread for the call (`AttachThreadInput`), as Windows Terminal does.
- Windows can refuse, such as with a window of an administrator in front.
- Then the division runs `wt` when the window of the tab is probably the last one (`Top` of `Find-TerminalTab`).
- That window is the first window of Windows Terminal in the order of Windows, and the other ones are on the screen.
- Else the division tries again each 3 seconds.
- A window that is minimized or on another virtual desktop (`hidden`, `Test-WindowShown`) waits for you: a division would bring it into your view.
- The waits for the pause and for such a window read only the window in front and the input time, not the tabs.
- Windows Terminal runs the actions of command lines that come close together interleaved: two tabs that wait for the same moment, such as for your return to the window, would mix their commands, and a new tab could come between the actions of a division.
- So the last step of a division takes the named mutex `Local\Scripts.OwnTabCommand` (`Enter-TerminalTabLock`, at most 5 seconds), reads the tabs again under it, and keeps it until 1.5 seconds after `wt`; `Open-TerminalTab` and rboard keep it for their `new-tab` until 0.5 seconds after `wt`.
- The wait for the window and for the pause is outside the mutex, so that a waiting division does not block a new tab.
- When UI Automation does not see the tab for 5 seconds, such as in a renamed tab, the function waits until its console has the focus by the last focus event in the console input (without focus events, it has the focus), and `wt` divides the active tab.
- The `-Waiting` scriptblock gets the text for the user at the start of each kind of wait.

## Divide the tab of a script in WSL

- A process of Linux cannot use UI Automation. `Invoke-WslOwnTabCommand` writes the title with the mark, and starts `Common/TerminalTabBridge.ps1` in `pwsh.exe`.
- The bridge runs the same `Invoke-OwnTabCommand` in Windows. The rules above apply to it.
- The two sides write one line of JSON for each message: the request, `waiting`, `lock`, `unlock`, `result`, and `error`.
- The bridge takes the mutex of Windows. Then the side of Linux takes the lock file `~/.local/state/rboard/tabs.lock` (`Enter-WslTabLock`), which rboard in WSL also uses.
- When the bridge does not see the tab, the division stops with an error. It does not divide the active tab.
- The start of `pwsh.exe` and its compiled type take about 4 seconds.

## Color, title, and links

- In Windows Terminal, only `$env:WT_SESSION` controls the features of Windows Terminal: the tab title (OSC 0) in `clone.ps1` and `board.ps1`, the tab color in `board.ps1`, and hyperlinks in `GetWIs.ps1`.
- Windows Terminal shows entry 264 of the color table, the frame background, as the tab color, unless the profile or `--tabColor` gives one: OSC 4 sets that entry, and OSC 104 restores it.
- Windows Terminal reads its settings again after each change of the keyboard layout or of its settings file, and then gives that entry the color of the profile: the top panes of `Wait-AgentPaneLinks` (`Common\AgentWork.ps1`) and `Common\AspectReviewPane.ps1` write their color again each second, as rboard does.
