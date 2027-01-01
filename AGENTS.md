# Scripts: agent instructions

This repository holds personal PowerShell 7 scripts for Git, worktrees, builds, reviews, and ediProd tasks.
They run in Windows Terminal or Rex, some of them also in Linux under WSL ([Common/Platform.md](Common/Platform.md)), and use `git`, `gh`, `fzf`, MSBuild, QuickGetLatest, Codex, and Claude.
Keep each change small. Obey the conventions of this file.

## Documents of the commands

The table gives the document of each command. The document holds the behavior, the constraints, and the test rules of the command.

- Before you change a command or its library, read its document. Also read it before you test the command.
- Do not read the documents of other commands, unless your change affects these commands.
- In all documents, a path without a drive is relative to the root of this repository.

| Commands and libraries | Document |
| --- | --- |
| `AspectReview`, `ReviewPR`, `FinishReview`, `FinishAnswers`, `Common/AspectReview*.ps1`, `Common/ReviewResult.ps1`, `Common/AnswerResult.ps1`, `Common/Gemini*.ps1`, `Common/AgentQuota.ps1` | [AspectReview.md](AspectReview.md) |
| `Impl`, `Common/Impl*.ps1`, `Common/Works.ps1`, `Common/DesignJob.ps1` | [Impl.md](Impl.md) |
| `Investigate`, `Common/Investigat*.ps1` | [Investigate.md](Investigate.md) |
| `Issue`, `FinishTriage`, `Common/Triage*.ps1` | [Issue.md](Issue.md) |
| `Patchback`, `FinishPatchback`, `Common/Patchback.ps1` | [Patchback.md](Patchback.md) |
| `UatDoc`, `Common/UatPublish.ps1` | [UatDoc.md](UatDoc.md) |
| `DefectCause`, `Common/DefectCauseJob.ps1` | [DefectCause.md](DefectCause.md) |
| `ResumeAgent` | [ResumeAgent.md](ResumeAgent.md) |
| Panes of the agents: `Common/AgentWork.ps1`, `Common/AgentState.ps1`, `Common/PaneState.ps1`, `Common/PaneLinks.ps1`, `Common/RunState.ps1`, `Common/CodexSession.ps1` | [Common/AgentWork.md](Common/AgentWork.md) |
| Tabs of Windows Terminal: `Common/TerminalTab.ps1`, `Open-TerminalTab`, `Invoke-OwnTabCommand` | [Common/TerminalTab.md](Common/TerminalTab.md) |
| Tabs and panes of Rex: `Common/Rex.ps1` | [Common/Rex.md](Common/Rex.md) |
| Windows and Linux under WSL: `Common/Platform.ps1`, `Common/*Bridge.ps1`, `Common/wsl-*.sh` | [Common/Platform.md](Common/Platform.md) |
| `CompleteReview`, `AddQuestionTask` | [CompleteReview.md](CompleteReview.md) |
| `TakeTask` | [TakeTask.md](TakeTask.md) |
| `GetReviewTaskPR` | [GetReviewTaskPR.md](GetReviewTaskPR.md) |
| `OpenTaskPR` | [OpenTaskPR.md](OpenTaskPR.md) |
| `GetAspectPR`, `GetAspectTaskPR`, `Common/Crikey.ps1` | [GetAspectPR.md](GetAspectPR.md) |
| `GetContext`, and its earlier name `GetWI-Context` | [GetContext.md](GetContext.md) |
| `GetPR` | [GetPR.md](GetPR.md) |
| `ReplyPR` | [ReplyPR.md](ReplyPR.md) |
| `EdiLogin`, and the edi token in `Common/Pave.ps1` | [EdiLogin.md](EdiLogin.md) |
| `board`, `GetWIs`, `Common/EdiProdSettings.ps1`, `Common/JobCommands.ps1` | [board.md](board.md) |
| `build`, `build2` | [build.md](build.md) |
| `create` | [create.md](create.md) |
| `pump`, `conflicts`, `Common/ResolveConflicts.ps1`, `Common/Stash.ps1` | [pump.md](pump.md) |
| `baseline`, `CWPump`, `Common/Baseline.ps1`, `Common/Targets.ps1`, `Common/Inventory.ps1`, `Common/BuildPlan.ps1` | [Common/Baseline.md](Common/Baseline.md) |
| `fetch`, `purge`, and the fetch refspecs of a clone | [fetch.md](fetch.md) |
| `PullAll`, `PullAllSetup`, `Common/Clones.ps1` | [PullAll.md](PullAll.md) |
| `DeleteMerged`, `delete` | [DeleteMerged.md](DeleteMerged.md) |
| `sql-connection`, `sql-database`, `sql-browse`, `Common/SqlConnections.ps1` | [sql-connection.md](sql-connection.md) |
| `tests/` | [tests/README.md](tests/README.md) |

These commands have no document: `branches`, `changes`, `clone`, `commit`, `drop`, `get`, `list`, `pull`, `push`, `repo`, and `stash`. Read their scripts.

These tools also have no document. Read their scripts before you change them.

- **AI clients**: `update-a` updates the clients, and all their installed plugins and skills. Its `$codexSkills` table gives the sources of the skill copies of Codex. It starts `sync-ai-mcp`, `sync-ai-agents`, and `login-a`, which refreshes the sign-ins.
- **Agent sessions**: `cc`, `ff`, `tt`, `aa`, and `Start-PsmuxGrid`. `cc` starts `tg-rc-watch`, which sends the link of the session to Telegram. `dd_old` attaches to a session of Claude by its name.
- **Programs**: `code` opens the workspace of a repository in VS Code, and `tc` opens the folder in Total Commander. `Code/` is a Windows Forms version of `code`.
- **Clipboard**: `ImageSave` saves the image of the clipboard to a file.
- **CargoWise binaries**: `upd`, `UpdateDatabase`, `UpdateNumberFountain`, `UpdatePackages`, `pakets`, `Copy MessageContracts from Packages`, `BuildInterpretations`, `BuildMessaging`, `BuildService`, and `assembly`. Run them from the root of a CargoWise checkout.
- Some of these tools have only a `.ps1` file or only a `.cmd` file. Start a tool without a `.cmd` file from PowerShell.

### Maintain the documents

- When you change the behavior of a command, update its document and its `-Help` in the same task. Also update the skill that the document names.
- Put a fact about one command only into the document of that command. Put only rules for all commands into this file.
- Write one fact in each list item. Do not repeat the code or the `-Help` text.
- Replace or remove a fact that is out of date. Do not add a second version of it.
- For a new command with its own rules, add `<Command>.md` next to the script and a row in the table.
- Do not add rules to `CLAUDE.md` or `.github/copilot-instructions.md`. They only lead to this file.
- `tests/Instructions.Tests.ps1` checks the size of these files, their links, and the list of the commands.

## Layout

- Each command is a pair: `<name>.cmd` starts `<name>.ps1`. The folder is on `PATH`, so a command runs by its name from each folder.
- A `.cmd` file has one line, `pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0<name>.ps1" %*`, and then `exit /b %ERRORLEVEL%`. Keep it minimal. Some also check that the folder is a Git checkout, and give `%CD%` or `%~1` as the first argument.
- Most scripts accept `-WorkDir` as the first argument, for the folder of a repository.
- Each `.ps1` starts with `param(...)`, then the import line for Linux, then `$ErrorActionPreference = "Stop"`, then `. (Join-Path $PSScriptRoot "Common\common.ps1")`.
- `Common/common.ps1` loads the other libraries of `Common/`. Do not load a library directly. [Common/AgentWork.md](Common/AgentWork.md) gives the exceptions. `GetWI-Context.ps1` also loads nothing: it only starts `GetContext.ps1`.
- `Common/repo.completion.ps1` completes the arguments of `repo`. `common.ps1` does not load it.
- `Prompts/` holds the templates of the first messages of the agent sessions.
- `Configuration/` holds JSON settings and caches:
  - `Paths.json`, and `Paths.linux.json` for Linux (`SCRIPTS_PATHS` can replace it): the base folders, `defaultOwner`, `ownerAliases`, `worktreeAliases`, `wtExtraFolders`, and `baselines`.
  - `Build.json`: for each repository, the list of the Build.xml files, the last runs of each folder, and the DAT dependency state of `build`.
  - `Inventory.json`: the answers of `pump` about unknown untracked content of a main copy.
  - `Agents.json` (optional): the settings of the agents, over the defaults of `Common/AgentQuota.ps1`.
  - `Repositories.json`, `RecentRepos.json`, and `RepoCache.json`. The last two are generated data: Git ignores them, because this repository is public. Do not add them to Git. `RepoCache.json` does not expire: `-ForceRefresh` reads it again.

## Conventions

- **Style**: Use tabs for indentation in `.ps1` files. Use `PascalCase` for functions and `camelCase` for local variables. Return objects. Use `Write-Host` only for colored text for the user.
- **Expected failures**: A `git` or `gh` call can fail as a usual answer, for example when it looks for a branch or a PR. Set `$ErrorActionPreference = "Continue"` before such a call. Then check `$LASTEXITCODE`, and set `"Stop"` again. Do this for each program whose failure you expect.
- **Error lines**: Write them with `Write-ErrorLine`. Do not use `$Host.UI.WriteErrorLine`: in a console, it writes to stdout when stdout is redirected, and the caller gets the error in the output.
- **Questions**: Use the helpers of `common.ps1`: `Confirm-Action` (Y/n, default Y), `Read-KeyChoice` (more than two answers, also in the Russian layout), and `Wait-AnyKey`. Do not write new ones.
- **Runs without a person**: Such a run sets `$UnattendedRun`, as `create -NonInteractive` does. Then `Wait-AnyKey` does not wait, and `Confirm-Action` returns the answer of its `-Unattended Yes|No` argument. A question without this argument stops the run. Give `-Unattended` to each question that such a run can show.
- **fzf**: Use `Ensure-Fzf` and `Invoke-Fzf`. A new list uses this style: `--style=minimal --height=50% --no-info --layout=reverse --pointer=">" --gutter=" " --color="pointer:green,fg+:green:bold,bg+:-1"`.
- **Terminal tabs**: Open a tab only with `Open-TerminalTab` and the program of `Get-TerminalProgram`. Outside Windows Terminal and Rex, this program is `$null`: the script then shows a `cd` hint or works in the current console. Keep the two branches. Divide the tab of a script only with `Split-AgentTab` or `Invoke-OwnTabCommand`, and in Rex with the functions of [Common/Rex.md](Common/Rex.md).
- **Design documents**: A Detailed Build Design (DBD), a High Level Design (HLD), or a Product Requirements Document (PRD) can need a change or an answer from its author. `Prompts/Design documents.md` tells an agent what to do then. The template of the first message of each agent pane has the line `{DESIGN_DOCS}`, which gets this text. Put this line into each new template of a first message. Do not write these rules into a template. [Common/AgentWork.md](Common/AgentWork.md) gives the details.
- **Linux**: Use the functions of `Common/Platform.ps1` for a path of data, a mutex, a hidden process, a pane, a link, or the clipboard.
- **Paths**: Do not write a path such as `D:\GitHub` into a script. Use `Get-PathsConfig`, `Get-RepoRoot`, `Get-MainWorktreePath`, `Get-WtPath`, and `Get-ExistingWtPath`. Do not use `git rev-parse --show-toplevel` for the working root: it does not keep symbolic links.
- **Worktrees**: They are in `{worktreeBase}\{repo}\{branch}`. `worktreeAliases` can change the folder and permits short names of 30 characters or fewer.
- **Links in worktree paths**: `worktreeBase` can be a link, such as a junction. On this computer, `C:\git\wt` is a usual folder. For a link, git gives the folder of its target. Give each worktree path that comes from git to `ConvertTo-WtBasePath`, which gives the path below `worktreeBase`. `Configuration/Build.json` and the sessions of the agents use that path. Test a change of the worktree paths also with a junction as `worktreeBase`.
- **Owner of a repository**: Use `Get-RepoContext`. It finds the GitHub owner of the current folder by the longest prefix in `ownerAliases`, or else gives `defaultOwner`. More than one owner can have the same folder: `GitHubOrgs` holds all of them.
- **Lists of branches and repositories**: Use `Get-LocalBranches`, `Get-WorktreeBranches`, and `Get-BaseBranch` of `Common/Git.ps1`. Use `Get-RecentRepos` and `Save-RecentRepo` for recent repositories: 10 at most for each context.
- **Main branches**: Always check the two names: `$branch -in @('main','master')`. Do not delete these branches. The creation of a PR and the choice of the base branch have special cases for them.
- **Fetch**: Do not run a plain `git fetch` in a script, and do not add a refspec with a wildcard: origin of CargoWise has about 25 000 branches. Use `Fetch-Branch` and `Ensure-FetchRefspec`. [fetch.md](fetch.md) gives the rules.
- **Pull requests**: After a push, call `Invoke-PrCreate`. It does nothing for `main`, `master`, and a branch that has a PR.
- **Credentials**: `Apply-GitUser` applies the `.gituser` files of the parent folders. With a `[github] user`, `gh auth git-credential` gives the sign-in. Keep this call in each new clone or init procedure.
- **PowerShell traps**:
  - The letter case does not make a different variable. A loop variable `$pullRequest` is the parameter `$PullRequest`, whose type then converts each item. Give a loop variable a name that no parameter has.
  - A variable that gets an `if` or a `switch` without a value holds no value, and a pipeline leaves it out. Write the cells of a table row in a `foreach` loop, as `Format-Row` in `GetContext.ps1` does.
  - The comma binds more strongly than `+` and `??`. Write `@(($a ?? $b), $c)`.

## Git workflow of this repository

- Work on `main`, and push to `main`. Do not make feature branches or pull requests for this repository.
- This rule replaces general rules such as "branch first". It does not apply to the repositories that the scripts work on.

## Tests

There is no build, no linter, and no CI. Read [tests/README.md](tests/README.md) before you write or change a test.

- `tests\Run-Tests.ps1 [<name>, ...]` runs `tests\<name>.Tests.ps1`. Its exit code is the number of the failed tests.
- After a change of a command with tests, run its tests, and add a check for the new behavior.
- For another command, run its `.cmd` on a scratch clone with `-WorkDir`.
- A test must not reach ediProd, GitHub, the clones, or the files of the user.
- CAUTION: Do not delete, move, copy, or change the name of a program, such as `qgl.exe` or `wt.exe`. Do not build a test `.exe` file with the name of a program. This causes an alert of the security team. Replace the function that finds or starts the program.

## Requirements

- `#Requires` in each script gives its PowerShell version: 7.5 for the ediProd, GitHub, and agent commands, and 7.1 for the SQL commands and `GetAspectPR`. `build2`, `PullAll`, `PullAllSetup`, `delete`, and `DeleteMerged` also need 7.1.
- All commands: `git`, `gh`, and `fzf`. Windows Terminal and Rex are optional.
- `build`: MSBuild for `.sln`, `.slnx`, and `.csproj` paths, and `qgl` for Build.xml targets. `build2`: `QuickGetLatest.exe`.
- `baseline`, and the worktrees of a baseline: a .NET SDK is optional, for the faster copy of `CloneTree.cs`.
- The ediProd commands: the edi command-line interface (CLI) with a sign-in.
- `GetContext`: pandoc 3.7 or later. `ConvertTo-EdiHtml` uses pandoc when it is there.
- `AspectReview`: agy, the Antigravity CLI, for the optional third review.
