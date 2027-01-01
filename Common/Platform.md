# Windows and Linux (WSL)

The same scripts run in Windows and in Linux under the Windows Subsystem for Linux (WSL).
In WSL, PowerShell and the agents run in Linux, and Windows Terminal or Rex shows their tabs.
`Platform.ps1` holds the parts that are different. A script tests `$IsLinux` only when `Platform.ps1` has no function for the difference.

## Commands in WSL

- These commands run in WSL: `AspectReview`, `Impl`, `Investigate`, `Issue`, `Patchback`, `UatDoc`, `DefectCause`, `OpenTaskPR`, `ResumeAgent`, and the commands that they and their agents start.
- The Git commands are `branches`, `clone`, `commit`, `create`, `delete`, `DeleteMerged`, `drop`, `fetch`, `get`, `pull`, `pump`, `purge`, `push`, `repo`, and `stash`.
- `board`, `GetWIs` and `ReviewPR` also run in Linux. `aa` needs Rex.
- [PullAll and PullAllSetup](../PullAll.md) update local clones.
- [CWPump](Baseline.md) copies local build output into a linked worktree.
- [sql-browse, sql-connection and sql-database](../sql-connection.md) use the Windows SQL profiles.
- The Git, update, build output and SQL commands accept lowercase names, an optional `.ps1` extension and `--help`.

### Installation and navigation

1. Run `Common/wsl-command.sh --install` from the Linux checkout to install or refresh the links in `~/.local/bin`.
2. Put this folder before the Windows checkout on `PATH`.
3. In Bash, add `source /mnt/work/Personal/Scripts/Common/wsl-navigation.bash` to `~/.bash_aliases`.
4. In Linux PowerShell, add `. '/mnt/work/Personal/Scripts/Common/wsl-navigation.ps1'` to `$PROFILE`.
5. Start a new shell to load the functions for `repo` and `clone`.

- The installer keeps unrelated files and reports a conflict with a command name.
- The shell functions receive the target folder in a temporary file and change the current directory.
- Use `repo cw -Here` to enter CargoWise in this shell even when Windows Terminal or Rex can open a tab.
- `clone owner/name -NonInteractive` enters the clone without further questions.
- Run `pull` to update the current branch from its configured upstream.
- `pull` stops if the checkout has a locked index or an unfinished Git operation.
- After confirmation, `pull main` or `pull master` updates the named branch. If it advances, [pump](../pump.md) merges it into your feature branch.
- `repo` keeps the recent names and the remote cache in `~/.local/state/Scripts/repo` by default.
- Use `Ctrl+J` to accept the selection in the file menus of `commit` and `stash`.
- Both menus use a temporary Git index to preserve the staging of unselected files.
- Use `-NoAI` with either command to skip the Copilot request.

## Linux without Windows

- `Test-WslSystem` tells whether Linux runs under WSL. Without WSL, the scripts do not start a program of Windows.
- `edi` is then a program of Linux. `Get-EdiKeyringSource` reads the key of its token from the Secret Service with `secret-tool`.
- `ConvertTo-WindowsPath` and `ConvertTo-LinuxPath` then return the path without a change.
- The Crikey and SQL commands need Windows. They stop with an error message.

## Settings of one computer

- `wsl-command.sh` and `wsl-pane.sh` load `~/.config/Scripts/env.sh` when this file exists.
- The file can read `$name` and the arguments of the command.
- Use it to select the GitHub account with `GH_CONFIG_DIR`.
- Use it to set `SCRIPTS_PATHS`, the path of a file that replaces `Configuration/Paths.linux.json`.
- Do not put a path through a symbolic link into that file. PowerShell uses the path of the target.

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

- `Get-PaneShell` gives the command line of a pane: `wsl.exe --cd <folder> --exec /bin/bash -l Common/wsl-pane.sh`. The login shell gives the pane the `PATH` of the profile. [Rex.md](Rex.md) gives the difference for Rex of Linux.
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

## Sign-in of Crikey

- Crikey accepts only the Windows sign-in of the user. A program of Linux does not have it and gets HTTP 401.
- `New-CrikeyClient` thus gives a client that sends its requests through `Common/CrikeyBridge.ps1` in `pwsh.exe`.
- The bridge starts at the first request, in 1 to 3 seconds. It serves all requests of the client, one at a time, and ends with it.
- The requests and the answers go only through the pipes of the process. Do not open a port for them: each local program could then use the sign-in.

## Limits in Linux

- There is no `cwsync`: `Patchback` of a CargoWise release makes the worktree without the release binaries, as with `-NoSync`.
- `Patchback` tells the agent to use `build`, which is `build2` of Linux.
- `GetContext` needs pandoc 3.7 or later in Linux.
- Without `micro`, the commands use `nano`.

## Tests in Linux

- `tests/Run-Tests.ps1` runs in Linux too.
- `tests/LinuxCommands.Tests.ps1` checks the links, shell navigation, local Git operations and worktree copies.
- `Set-TestEnvironment` removes the folders of Windows from `PATH`, so that a test starts no program of Windows.
- Use `$testPathsFile`, `Get-TestPaneStart`, and `Start-TestPwsh` of `tests/TestHelpers.ps1` in place of a form of one system.
