# build and build2

`build.ps1` builds `.sln`, `.slnx`, and `.csproj` paths with MSBuild at `C:\Program Files\Microsoft Visual Studio\18\Professional\MSBuild\Current\Bin\amd64\MSBuild.exe`.
It builds Build.xml targets with `qgl`, a .NET global tool.
It runs only in a git repository.
`build2` builds Build.xml targets with `QuickGetLatest.exe`, the official QGL command line (an app execution alias in `%LOCALAPPDATA%\Microsoft\WindowsApps`), with the options of the QGL GUI.

## build

- Without path arguments, `build` shows a menu: the last 7 runs from the current folder, then the Build.xml files in that folder and below it.
- The file list comes from a cached scan of the main worktree and of the menu folders in other worktrees.
- Each folder of each worktree has its run list.
- `-Also` adds the Build.xml files of more folders to the menu, for example `-Also shared` for the CargoWise.Shared repository.
- A value is a path or a repository name.
- `-Also` needs the menu: in a non-interactive run, give the Build.xml paths of the other folders.
- The targets of a run must come from one checkout per repository.
- If they do not, the script stops before any prompt, and before it changes the run history, obj folders, or the records of DAT dependencies.
- Push Space to select items.
- Push Ctrl+Enter to build the selected items.
- If you select no item, Ctrl+Enter builds the item at the cursor.
- If you build one run from the list alone, it starts again with its mode.
- For other items, a second menu selects the build mode.
- `-Mode` replaces the mode, and the mode menu does not show.
- An agent must always give `-NonInteractive`.
- Some agent terminals have a console, and without this switch the script waits for keys.
- Give `.sln`, `.slnx`, or `.csproj` paths.
- For Build.xml targets, an agent uses `build2` through the `qgl-build` skill, not `build`.
- After a failed qgl build, qgl lists the failed steps, because `build` gives `--interactive true`.
- In this list, Enter shows the output of a step, and Esc closes the output.
- Continue builds the steps that are left, Restart repeats the run, and Exit ends the run.
- The console shows only the end of a long output, because qgl shows it without scrolling. To get all of it, send the output of `build` to a file, for example `build -Mode Build Main\Build.xml > build.log`.
- Without a person, or when the output goes to a file, `build` gives `--interactive false -v`: the output then has the output of each step.
- After a failure, `build` shows the steps that did not build (`Not built`), also the steps that qgl skipped because they depend on a failed step.
- qgl does not show the skipped steps. `build` reads them from the files `StepsToExecute_*.txt` of qgl in the temp folder.
- `build` changes a negative exit code of qgl to 1, because `if errorlevel 1` of cmd takes a negative code as a success.
- In a non-interactive run, a failed MSBuild build stops the run.
- In a non-interactive qgl run, each prompt takes its default answer, yes.
- The run then adds the dependencies that DAT built against its targets, and it deletes stale obj folders.
- Dependencies that the user kept from DAT before stay from DAT.
- To prevent the other changes, give `-Intermediates Keep` and `-StaleObj Keep`.
- Each qgl run writes its history and other state to `Configuration/Build.json`, a tracked file.
- To do a test of the script, use a copy of the scripts folder, a replacement of `Resolve-Qgl`, and a scratch repository.
- `--no-cache` and Ctrl+R scan every repository of the menu for Build.xml files again.

## build2

- `-Changed <checkout folders>` finds the targets of the changes.
- The target of a file is its nearest Build.xml.
- The changes are those of the working tree, and those of the branch since its newest merge base with the local master and origin/master (or main).
- `-WhatIf` shows the QuickGetLatest command and builds nothing.
- A non-interactive run does not change the history in `Configuration/Build.json`.
- One run at a time builds a checkout, through a named mutex for each checkout.
- A run also waits while a `QuickGetLatest.exe` of an earlier run builds in the checkout.
- QuickGetLatest stops the processes that run from the bin folders of the run: a non-interactive run stops before that, unless `-StopProcesses` allows it.
- It also stops when a bin folder of the run is a link.
- A run writes build marks to `target-builds.json` in the Git folder of the checkout (`Update-RunTargetBuilds`, `Common/Targets.ps1`): before QuickGetLatest starts, it removes the marks of the top targets whose bin folders the run changes, and after a successful Build or FullBuild run, it marks each top target of the run with the commit, the configuration, and whether its inputs had uncommitted changes (not counting a change of only a BOM or line ends, which a build can write).
- A Build run without a `BuildDefinitions` element in its Build.xml files keeps a mark only when the mark before it was valid: QuickGetLatest then builds only the steps of the changed files.
- `pump` copies a bin folder from the main copy only with a valid mark.
- `Get-Help build2.ps1 -Detailed` gives its arguments.
- The `qgl-build` skill (`%USERPROFILE%\.agents\skills\qgl-build\SKILL.md`) holds the agent usage rules: when the command changes, update it.

## Tests of build

- `tests\Run-Tests.ps1 Build` tests the run of qgl with replacements of `Resolve-Qgl` and `Test-QglPrompt`.

## Tests of build2

- Test build2 with a copy of the scripts folder, scratch repositories, and a replacement of `Resolve-Qgl`.
- The installed QuickGetLatest builds and stops processes.
- Test the wait for an earlier run with a replacement of `Get-QglRuns`, not with a `QuickGetLatest.exe` process.
