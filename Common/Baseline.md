# Baselines, build output, inventory, and build plan

**Baselines** (`Common/Baseline.ps1`): for a repository in the `baselines` section of `Paths.json` with a `baseline` path (now CargoWise), a separate clone, the baseline, is the only checkout that `cwsync run` changes.
The main copy and its worktrees share ReFS blocks with it.

## CWPump in Linux

- Build the main checkout before you run `CWPump` in a linked worktree.
- Linux has no `cwsync` baseline or `build2` marks to prove which commit produced the binaries.
- The command warns if the source is off the main branch or its commit is missing from the worktree.
- Use `CWPump -WhatIf -Rescan` to see the paths without saving an inventory or copying files.
- The command copies available `bin` folders of top targets, inventory items and local agent instructions.
- A new `bin` uses `cp --reflink=auto` to share blocks where possible.
- For existing folders, `rsync` keeps newer files and files that exist only in the worktree.
- `-Verify` compares checksums during updates.
- `-Force` also replaces newer build output.
- The command skips tracked destinations and paths through symbolic links.
- The command makes no merge and starts no build.

## Commands with Windows baselines

- `baseline` runs `cwsync run --repo <baseline>`, marks the commit as ready (`.git\baseline-ready` of the baseline), fetches it to `refs/baseline/<branch>` of the main copy, moves the local `master` to it (`reset --keep` with a stash when `master` is checked out; back too when origin has all the commits of `master`, because cwsync selects a commit older than origin), and calls `Sync-BaselineCheckout` for the main copy.
- `-SkipCwSync` does the steps after a `cwsync run` that the user started.
- `cwsync` upgrades the databases in its last step. The baseline does not need these databases.
- If only this step fails, `baseline` completes with exit code 0. At its end, it shows the databases and their errors again. `Get-DatabaseUpgradeFailure` finds this failure in the run log of `cwsync`.
- If another step of `cwsync` fails, `baseline` stops, and the commit stays without the mark.
- First, also with `-SkipCwSync`, `Repair-BaselineRemote` keeps the remote of the baseline narrow: the one refspec of its branch, `origin/HEAD` on that branch (cwsync reads it, and fetches only that branch), and no other remote-tracking refs.
- A full clone of CargoWise has 20 000 of them, and a plain `git fetch` in it, such as of Fork, brings all branches.
- `create` and the worktree option of `branches` call `New-BaselineWorktree`: `git worktree add --no-checkout`, a clone copy of the baseline (`Invoke-BaselineCopy`) and its index, `git switch`, and `Copy-MainCopyContent` (the items of the inventory of the main copy, and its untracked agent files).
- On `master`, `create` starts the branch at the baseline commit.
- `pump` merges the baseline commit, not `origin/master`, then calls `Sync-BaselineCheckout`: a new `bin` from the baseline when the checkout does not have the build of the commit (`baseline-commit` in its Git folder), the content of the main copy, the block sharing pass of `BlockClone.cs`, and an index refresh.
- Then it shows the build plan and runs it without a question (`-NoPlan`: it only shows the plan, copies no package folder, and keeps a `bin` with an own `build2` mark, as `pull` uses it, because the changes of the worktree are stashed during that call).
- `CWPump` runs only the sync.
- All procedures stop when the baseline commit is not marked as ready, or `cwsync` runs.
- `create`, `branches`, `pump`, `CWPump`, and `purge` stop in the baseline (`Assert-NotInBaseline`).
- `Update-BaselineRef` fetches the baseline commit through the ext transport (`ext::git %s <baseline>`, `Get-BaselineFetchUrl`), which starts `git upload-pack` directly.
- Git starts the upload-pack of a local path through `sh.exe`, and the MSYS runtime of `sh.exe` sometimes cannot start (`fatal error - add_item ("\??\C:\Program Files\Git", "/", ...) failed, errno 1`, after a wait of 15 seconds).

## Copy of a folder

- `Invoke-BaselineCopy` copies a folder with `CloneTree.cs`. On this computer, robocopy takes two to three times as long.
- CloneTree must run as an assembly in `%ProgramFiles%\dotnet\dotnet.exe`. In another program, the copy is slow.
- The first call builds the assembly to `%LOCALAPPDATA%\Scripts\CloneTree\<hash of CloneTree.cs>`.
- The build does not run in the folder of the repository, because `global.json` of CargoWise permits only one SDK version.
- robocopy does the copy when there is no .NET SDK, or when CloneTree cannot copy the source. Examples are a link in the source, an unknown option, and a file that fails. The exit code of robocopy then gives the result.
- The options are those of robocopy. For a new option, change `ReadOptions` in `CloneTree.cs`.

## Entry without a baseline path

- **An entry without a `baseline` path** (DevTools): the main copy is the source of the build output (`Get-SourceCheckoutState`).
- It is ready when it is on the branch of the entry, `origin/<branch>` has its commit, and it has a build mark.
- `pump` merges its commit and calls `Sync-SourceCheckout`: for each top target whose mark is valid for that commit (`Get-TargetBuildState`: no uncommitted inputs at the build, `git diff --quiet <mark> <commit> -- <inputs>`, and no file in the `bin` newer than the mark, which `dotnet build` or Visual Studio would write), a clone copy of its `bin` replaces the one of the worktree (`Update-CheckoutFolder`, temporary folders `pump-bin.<hash>.*` in the Git folder), and the worktree gets a mark with `origin: copy`.
- A worktree that has the same build already keeps its `bin`: the same record, and no file newer than the mark (the copy keeps the file times, so a newer file comes from a build in the worktree).
- When the main copy is not ready, `pump` merges `origin/<branch>` as for a repository without an entry.
- `create` and `branches` call `Initialize-SourceWorktree` after `git worktree add`.
- `baseline` stops for such an entry.

## Top targets

- **Top targets** (`Common/Targets.ps1`): a top target is a Build.xml folder without a Build.xml folder above it in the repository; QuickGetLatest writes the output of all targets in it to its `bin`.
- Its inputs are its folder, the folders of the same-repository top targets that it depends on, and the build files (`Directory.Build.props`, `Directory.Build.targets`, `Directory.Packages.props`, `global.json`, `nuget.config`) in the folders above them.
- `build2` writes the marks (`Update-RunTargetBuilds`).

## Inventory

- **Inventory** (`Common/Inventory.ps1`): `git ls-files --others --ignored --exclude-standard --directory` of the main copy, with an action for each item: the `bin` of a top target (`targetBin`), agent instructions, `copy` (`node_modules` next to a tracked `package.json`, Paket folders when `paket.dependencies` is tracked), `copyIfNewer` (`BuildFlags.props` next to a Build.xml), `remains` (package folders without their tool), `skip` (temporary content, project output, the remains of deleted projects), and `ask`.
- `pump` asks one time about each unknown item and saves the answer in `Configuration/Inventory.json`; the `inventory` table of the entry overrides it.
- A scan of more than 2 seconds is saved in `pump-inventory.json` in the Git folder of the main copy; the key is the rules version, the Build.xml and `.gitignore` files of the index, and the exclude files.
- `-Rescan` scans again.

## Build plan

- **Build plan** (`Common/BuildPlan.ps1`): the files that the branch changes since the ready commit, committed, uncommitted, and untracked.
- The plan has these steps, in the order of the dependencies of the top targets: the `PreBuild` items with `cacheable="false"` of a top target whose package files change and of its declared submodules (with the `QGL_*` variables, without a shell, as `CommandBuildStep`), the copy items of the dependencies whose output changes in the run or whose files differ from the bin of the top target (`Test-CopyWanted`: as `FileCopier`, over a missing or older file; also over a different newer file that an earlier plan copied and that did not change since, or that came with the copy of the `bin` from the main copy while the dependency has builds of the worktree), and `dotnet build --no-dependencies` of each changed .NET project in the order of its references, from `dotnet msbuild -getProperty -getItem` (both with `QGL_IS_BUILDING=True`, as QGL; not incremental when pump replaced the `bin`, a copy step copied files into it in this run, or the `obj` assembly of the project is older than the copy of the `bin` in the `copied` time of the mark or the time of `baseline-commit`).
- An evaluation error of a changed project stops the plan.
- A changed `PackageVersion` adds the projects with a `PackageReference` to it, and a changed `GlobalPackageReference` all projects, that import that `Directory.Packages.props`.
- A changed `Build.xml`, `Directory.Build.*`, `global.json`, or `package.json` gives a `build2` step for its top target (`-Mode FullBuild` when the run has no `BuildDefinitions`, so that it writes a mark); pump never starts `build2` for the root target.
- `-IncludeDependents` adds the projects that reference a changed project.
- The `databasePatterns` of an entry give a note: the common test database does not contain those changes.
- The plan skips a top target whose `bin`, or a folder in it, is a link, and one with a current `build2` build of the worktree (`Test-WorktreeOwnBuild`; a mark with uncommitted inputs counts while their `dirtyHash` stays the same), which pump also keeps.
- It builds only projects of the solutions and build definitions of a top target (`Get-TargetBuildProjects`) or referenced by them.
- The plan stops at the first failed step.
- After a successful plan, `pump-plan.json` in the Git folder of the worktree records, for each `bin` that the plan changed, the copy (`Get-BinIdentity`), the end time, the projects built for the branch, and the files of its copy steps: those files do not make `Test-CheckoutHasSourceBuild` false, and the next plan builds the projects again (the branch can have reverted them).

## Code and design

- `BlockClone.cs` is C# that `Import-BlockClone` in `Baseline.ps1` compiles with `Add-Type` when a script needs it.
- `C:\git\WiseTechGlobal\.Baselines\Plan.md` gives the design and the measurements of the baseline.
- `C:\git\WiseTechGlobal\.Baselines\Pump-plan.md` gives those of the inventory, the build marks, and the build plan.

## Tests

- Test these procedures with the copy of the scripts and scratch repositories on a ReFS volume, such as `C:\git` (a source with three top targets, one with a dependency copy item and one with a non-cacheable `PreBuild` command, and a worktree), with `Resolve-Qgl` replaced for `build2`.
- Do not let the plan start `build2` in a test: it runs the installed QuickGetLatest.
- Never run the real `cwsync` in a test: `cwsync run` changes the real baseline and upgrades databases.
- Give `-SkipCwSync` to `baseline`, or replace `cwsync` with a global function, as `tests/Baseline.Tests.ps1` does.
- `tests/BaselineCopy.Tests.ps1` compares the copies of CloneTree and robocopy.
- Test the procedures with a copy of the scripts whose `Paths.json` points at scratch repositories on a ReFS volume (for block cloning), with `Confirm-Action`, `Invoke-Fzf`, `Get-TerminalProgram`, and `Open-TerminalTab` replaced by scripted functions: `$env:WT_SESSION` or `$env:REX_BLOCK` is set in the agent shells, and a real tab takes the focus.
