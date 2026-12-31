# Windows and Linux (WSL)

The same scripts run in Windows and in Linux under the Windows Subsystem for Linux (WSL).
In WSL, PowerShell and the agents run in Linux, and Windows Terminal shows their tabs.
`Platform.ps1` holds the parts that are different. A script tests `$IsLinux` only when `Platform.ps1` has no function for the difference.

## Commands in WSL

- These commands run in WSL: `AspectReview`, `Impl`, `Investigate`, `Issue`, `Patchback`, `UatDoc`, `DefectCause`, `OpenTaskPR`, `ResumeAgent`, and the commands that they and their agents start.
- Other commands, such as `board`, `build2`, `pump`, and `PullAll`, are not adapted.
- `Common/wsl-command.sh --install` makes a link in `~/.local/bin` for each command. The link starts the script of the same name.
- Run `--install` again after you add a command to the list in this file.
- The folder of the links must come before the folder of the Windows checkout on `PATH`.

## Paths

- Do not put a `\` into a path in text. `Join-Path` accepts it, but `[IO.File]` and a comparison of texts do not.
- Use `[IO.Path]::DirectorySeparatorChar` to compare the start of a path.
- `Configuration/Paths.linux.json` replaces `Paths.json` in Linux (`Get-PathsConfigFile`).
- Linux has no baselines: `create` makes a usual worktree. `wtExtraFolders` gives it the agent files that Git does not track.
- `Get-LocalDataFolder` gives `%LOCALAPPDATA%`, or `~/.local/state` in Linux.
- `Get-WorkDataFolder` gives the folder of `ediProd.WIs`, `GitHub.PRs`, and `Tasks`. In Linux, it is `~/.local/state/Scripts`, because `/tmp` of WSL is in memory.
- A work that started in Windows is in the temp folder of Windows. A command in WSL does not find it.
- In Linux, a name that starts with a dot is hidden. `Get-Item`, `Get-ChildItem`, and `Remove-Item` ignore or refuse such a file without `-Force`. Give `-Force` for `.seen-Codex`, `.Comm_*.md`, `.git`, and the like.
- `Get-InvalidNameChars` gives the characters that Windows does not permit in a name, also in Linux.
- `ConvertTo-WindowsPath` gives a path to a program of Windows, such as `edi.exe`.
- `ConvertTo-PlatformText` changes the Windows paths in the code spans of a prompt or of a step. The templates of `Prompts/` keep the paths of Windows.

## Processes

- Each script that runs as a process imports two modules in its first line. Without this line, PowerShell looks for the first cmdlet of a module in all folders of `PATH`. With the folders of Windows on `PATH`, each start then takes 5 to 10 seconds.
- Put this line into each new script that runs as a process.
- `Get-SharedLockName` gives the name of a mutex. In Linux, `Local\` is only for one terminal.
- `Test-ProcessStart` compares the start time of a process. In Linux, two readers can see times with a small difference.
- `Start-HiddenPwsh` starts a script without a window. `Get-PwshCommand` gives the PowerShell for a hook.
- `Get-ProcessCommandLines` reads the command lines of the processes.
- `ConvertTo-AgentQuoted` puts a value into quotes for a command that an agent runs: in PowerShell in Windows, and in bash in Linux.

## Windows Terminal from WSL

- `Get-PaneShell` gives the command line of a pane: `wsl.exe --cd <folder> --exec /bin/bash -l Common/wsl-pane.sh`. The login shell gives the pane the `PATH` of the profile.
- `Get-PaneDirectoryOption` gives no `--startingDirectory` in Linux: Windows does not know the folder.
- Only a process of Windows can find a tab and read your input. Thus `Invoke-OwnTabCommand` starts `Common/TerminalTabBridge.ps1` in `pwsh.exe`. [TerminalTab.md](TerminalTab.md) gives the details.
- `PaneLinkInput.linux.cs` reads the mouse and the keys of a top pane. It gives the keys the virtual key codes of Windows, also for a Russian layout.
- `Open-UserItem` opens a link or a file in Windows.
- `Set-UserClipboard` uses the sequence OSC 52 of the terminal, and `Get-UserClipboard` uses `powershell.exe`.

## Sign-in of ediProd

- `edi` in WSL starts `edi.exe`. Its token and the key of the token are in Windows.
- `Common/EdiTokenBridge.ps1` runs in `pwsh.exe` and writes the path of the token file and the key to its pipe. `Get-EdiTokenSource` reads them once in a run.
- Do not write the key or the token to a file, a log, or the console.
- `EdiLogin` starts `login-a edi` in Linux.

## Limits in Linux

- There is no `cwsync`: `Patchback` of a CargoWise release makes the worktree without the release binaries, as with `-NoSync`.
- `Patchback` tells the agent to use `build`, which is `build2` of Linux.
- `GetContext` needs pandoc 3.7 or later in Linux.
- Without `micro`, the commands use `nano`.

## Tests in Linux

- `tests/Run-Tests.ps1` runs in Linux too.
- `Set-TestEnvironment` removes the folders of Windows from `PATH`, so that a test starts no program of Windows.
- Use `$testPathsFile`, `Get-TestPaneStart`, and `Start-TestPwsh` of `tests/TestHelpers.ps1` in place of a form of one system.
