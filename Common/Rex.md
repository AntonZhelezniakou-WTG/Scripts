# Tabs and panes of Rex

Rex is a terminal multiplexer.
A session of Rex has windows, and a window has blocks. In these documents, a window is a tab, and a block is a pane.
`Common/Rex.ps1` opens the tabs, divides them, and gives them names through the program `rex`.
[TerminalTab.md](TerminalTab.md) describes the same work in Windows Terminal.

## Which functions to use

- Use the shared functions in a script. They select Rex or Windows Terminal from the program of `Get-TerminalProgram`.
- `Open-TerminalTab` opens a tab, and `Split-AgentTab` divides the tab of a command with agents.
- `Open-TerminalFinishPane` and `Open-TerminalFinishTab` open a finish script.
- Give these functions the command without an escaped `;`. Only the code for `wt` escapes it.
- `Test-RexProgram` tells whether a program is `rex`.
- `Invoke-OwnTabCommand` is only for Windows Terminal.
- `tt` and `aa` load only `Platform.ps1` and `Rex.ps1`, and use `Add-RexPane` and `Open-RexTab`.

## Find Rex

- Rex gives each pane `REX_BLOCK`, the ID of the pane.
- `Test-RexTerminal` also checks `WT_SESSION` and `TERM_PROGRAM`. Rex removes `WT_SESSION` from its panes. Thus a console with the two variables is a Windows Terminal that a pane started.
- A program in a pane can open another console, such as `rboard` with a new window. That console also has `REX_BLOCK`.
- Thus a command that divides or renames its own tab gives `-OwnTab` to `Get-TerminalProgram` or `Get-RexProgram`. In such a console, the result is then `$null`.
- `AspectReview -Here` then opens a new tab.
- `Test-RexPaneConsole` finds this from the processes of the console. A pane of `psmux` also has its own console.
- Linux does not have this check.
- A console can have the `REX_BLOCK` of a closed pane. `Get-RexProgram` asks Rex for the pane (`Test-RexPaneOpen`). Without the pane, the commands work as in a console without tabs.
- This is rare in Windows: Rex ends the programs of a pane, also those in other consoles, together with the pane.
- A terminal of VS Code can also get `REX_BLOCK` from the pane that started VS Code. Its `TERM_PROGRAM` is `vscode`.
- A shell of WSL in a pane of Rex for Windows has `REX_BLOCK` but not `REX_SERVER` and not `REX_BIN_DIR`. Only `rex.exe` finds that pane. `Get-RexProgram` gives the correct program.
- A Rex server of Linux that runs as a service gives its panes `REX_BIN_DIR`, but not `REX_SERVER`.
- With `rex` of Linux, `Get-PaneShell -Terminal` starts the pane with `bash`, without `wsl.exe`.

## Tabs

- `rex` finds a tab or a pane by its ID. You can be in another tab or in another program.
- Thus Rex needs no search for the tab, no lock, and no window in front.
- The arguments after `--` go to the program without a change. Use `--shell=none`.
- `window new` goes to the new tab, as Windows Terminal does.
- Rex closes a pane when its program ends, also after an error.
- Thus `Get-RexCommand` starts a command without `-NoExit` in a PowerShell that waits for a key after an error, also after Ctrl+C. A shell without a command starts alone.

### Name and color

- Rex has no color for a tab. `Get-RexTabName` puts a square of the nearest color before the title, such as `🟩 WI01234567 — Aspect review`. Teal gets a blue circle.
- The sequence OSC 4 for entry 264, which colors a tab of Windows Terminal, does nothing in Rex.
- `Set-RexTabName` gives the name. The titles of the programs in the pane do not change it.
- An empty name shows the title of the program again.
- `clone` gives a name only to a tab without one.
- `board` keeps the earlier name of the tab, and gives it back at the end.
- A name has 128 characters at most and no control characters. `rex` refuses other names.

## Sizes of the panes

- `split --ratio` is the part of the new pane, in full percent.
- The app of Rex makes all panes of a visible tab equal some moments after a pane opens (its setting Autobalance Splits).
- It does not change a divider that got another place after that.
- Thus `Set-RexDividers` sets the dividers with `session.resize_pane`, and sets them again until they stay.
- A new pane has 80 columns and 24 rows until the app shows it. `Get-RexPaneRows` waits at most 2 seconds for the real size.
- The header and the padding of a pane take about 3.6 rows (`$rexPaneFrameRows`).

## Panes of the agents

- `Split-RexTab` keeps the pane of the command on the top, and puts the agents below it.
- The headers of the panes show `Codex` and `Claude`.
- When a later pane fails, the function closes the panes that it opened.
- `Open-RexFinishPane` puts a finish script between the top pane and the first agent that is open. The pane gets 60% of that column.
- A finish script needs 20 rows below the top pane, not 14: the frame of a pane is larger than in Windows Terminal (`$rexFinishMoreRows`).
- `rex focus` also goes to the tab of the pane. Thus these functions move the focus only when you are in that tab.

## Tests

- `tests/Rex.Tests.ps1` uses a script `rex.ps1` in place of the program. That script keeps the layout of a session in memory.
- `tests/TestHelpers.ps1` removes the variables `REX_*`. Thus no test reaches the session of the user.
- For a check with the real program, start your own server. Set `REX_RUNTIME_DIR` to a scratch folder, and give `--state-dir` to `rex server start`.
- Stop that server with `rex server stop` and the same `REX_RUNTIME_DIR`.
- CAUTION: Do not stop the server of the user. All programs in its panes end with it.
- The app of Rex makes the panes equal only in a visible tab. Ask the user before a check in the app.
