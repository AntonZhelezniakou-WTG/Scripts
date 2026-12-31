# Patchback and FinishPatchback

**`Patchback`** and **`FinishPatchback`**: `Patchback` prepares the manual patch of a check-in of master to a release ring, and starts one Claude agent that completes it.
`FinishPatchback` publishes the result.
DAT patches each check-in of master to the release rings.
When it cannot, it makes a workflow `<title> (Manually Patch <RING> <n>)` with a coding task `Manually Patch <RING>` (COD; the ring is DPR, STD, GP1, or GP2), a code review (CBC), and the task of DAT for the ring (CH1, CH2, CHG, or CH4).

## Check-in and repository

- `Patchback -Task <task>` runs in the tab of a `[[command]]` table with `mode = "tab"`, `taskTypes = ["COD"]`, and `titles = ["Manually Patch *"]`.
- The check-in is the one that a line `Patch: https://crikey.wtg.zone/TestResults/<key>` in the notes of the task of DAT names, or else the check-in of the last closed CH0 or CHK task of the parent workflow.
- The title of the parent workflow is the title of the workflow without ` (Manually Patch <RING> <n>)`.
- Without such a check-in, you select one of the check-ins of the work item.
- The repository of the patch is the repository of the check-in (`Test-PatchbackRepositoryName`: owner/name of `defaultOwner`).
- When the check-in changed more than one, you select one, and you patch the others yourself: the task of the patch is one for all, and `FinishPatchback` completes it.
- A missing clone is cloned with only its default branch (`Invoke-InvestigationClone`), after the checks on GitHub; `-WhatIf` does not clone.
- `Get-PatchbackStrategy` gives the build: `cwsync` for the repositories of `$patchbackCwSyncRepositories` (CargoWise), and `qgl` for the others, which have no release bin.
- `Common/Crikey.ps1` reads the check-ins (`Get-CrikeyCheckIns`, `Get-CrikeyCheckInRepositories`) and the release branch of each ring (`Get-CrikeyReleaseBranches`): no script holds the name of a release branch.

## Checks before the start

- `Patchback` stops when the release branch has the commit of master, or when a pull request to the release branch with the work item and the short commit in its title is merged.
- An open one, of DAT (`Auto`) or of another person, does not stop it: `otherPullRequests` of the state, the row Replaces of the top pane, and the prompt name it, `FinishPatchback -Check` wants its link in `PR.md`, and you close it.
- Without `-WhatIf`, in a clone, the check fetches the release branch into a temporary ref (`refs/patchback/check/<pid>`) and deletes it after the comparison: a run that stops there leaves no `origin/<release>` without a refspec, which no fetch updates and `Repair-FetchRefspecs` does not delete.
- `-WhatIf` and a run without a clone compare on GitHub.
- A work item can have more than one check-in, so the work item alone does not identify a patch.
- Then `Patchback` runs `TakeTask`.

## Release worktree

- The release worktree is the worktree of the release branch at the path of `Get-WtPath`, such as `D:\wt\CW\CW20261029`.
- All patches of a release use it, one at a time.
- After a patch it is on the branch of that patch, so find it by its path, not by its branch.
- `Initialize-ReleaseWorktree` makes a missing worktree as `branches` does.
- It stops for a worktree with changes of tracked files, with an operation of git in progress, or with another run that uses it: `Patchback` does not repair a worktree.
- The file `patchback-run.json` in the Git folder of the worktree names the run.
- A run uses the worktree while its phase is not `finished` and its process or its Claude session runs.
- The file `release-worktree` in the same folder marks the worktree.
- `pump` on master, `CWPump`, and `pull master` refuse a checkout with this mark (`Assert-NotReleaseWorktree`): they bring the commit and the bin of master.
- The release worktree of a repository without a baseline gets no build output of the main copy (`Initialize-SourceWorktree -NoBuildOutput`): its bin folders are builds of master.

## Release bin

- In a repository of `cwsync`, `Sync-ReleaseBin` brings the bin of the release with `cwsync run -r <worktree> --skip-upgrade-dbs`.
- cwsync works only on the default branch of origin.
- Linux has no cwsync. `Patchback` then continues as with `-NoSync`, and the prompt tells Claude the reason. The build command of the other repositories is `build` there ([Common/Platform.md](Common/Platform.md)).
- Thus the function points `refs/remotes/origin/HEAD` to the release branch for the time of the run, and sets it back in `finally`.
- That ref is one for the main copy and all its worktrees: the function holds the mutex `Local\Scripts.ReleaseBinSync`, and first waits for each cwsync that runs.
- A tab that closes during the sync can leave the ref on the release branch: `Repair-ReleaseSyncHead` sets it back at the start of the next `Patchback`.
- cwsync resets the checkout to the commit of the latest build of the release.
- Never upgrade a database from a release bin: the shared databases have the version of master.

## Patch branch and folder of the run

- The patch branch is `qgl-patcher/<staff>/<release>/<work item><short commit>`, as QuickGetLatest names it, and `create -Mode Branch -NoPrefix` makes it.
- `git cherry-pick --no-commit` applies the squash commit of master.
- For a pull request with commits of DAT (`Applying ...SpecialFileHandler...`) and no later commit of the developer, it applies a commit with the change before them (`New-PatchbackPickCommit`).
- The conflicts stay for the agent.
- The folder of the run is `Patchback\<RING>_<short commit>` in the folder of the job.
- Its `patchback.json` (schema 1) holds the task, the ring, the repository, the strategy (a state without it is `cwsync`), the build targets, the release branch, the worktree, the patch branch, its base, the source pull request, the conflicts, the following tasks, the Claude session, and `phase`: `prepare`, `resolve`, or `finished`.

## Agent

- The tab gets the top pane with the links and one Claude pane in the worktree (`Split-AgentTab` without `CodexCommand`).
- Claude runs with `--model opus --effort xhigh` and the prompt of `Prompts/Patchback Claude.md`.
- The prompt tells Claude to load the knowledge on the paths of the pull request, and to do steps 5 to 8 of the `core-patchback` skill: commit 1 is the change of the source pull request as it is, and commit 2 holds each difference with its reason.
- Claude asks you before each other difference from the source pull request, such as a fix that changes the behavior; a fix that follows from the code of the release, such as a `using` or a renamed member, needs no question.
- Before such a question, Claude examines how the other rings and repositories of the job got the same change: the patches, their reverts, and the pull requests that the release does not have.
- A decision that a reviewer can question, such as a package version, is a separate question.
- The prompt also tells Claude to read the notes of the implementation of the source pull request (`Impl\<work>\Summary.md` in the folder of the job), and not to start a build again after a failure that has no clear cause in the code.
- A later `Patchback` for the task continues the patch while the worktree is on its branch, with `Prompts/Continue patchback.md`.

## Build

- With `cwsync`, the prompt also tells Claude to build the projects that the patch changes against the release bin, each with `dotnet build` in the order of their dependencies (`myBuildChangedProjects.ps1` of `build-changed-projects`, with `-IncludeDependents` when the patch changes what other projects compile against; never QGL, `build2`, or `build.ps1`, which take about an hour in CargoWise), and to fix the errors in commit 2 until the build passes.
- With `qgl`, `Get-PatchbackBuildPlan` finds the targets after the cherry-pick: the `Build.xml` nearest above each changed file that a build reads (`buildTargets`, and `buildLoose` for a file without one; a document does not add its target).
- The build is needed (`buildRequired`) when the patch changes a file that a build can read (not of `$patchbackNoBuildExtensions` or `$patchbackNoBuildNames`: documents, pictures, and git files), and the prompt gives the `build2 -NonInteractive -Mode FullBuild` command of the targets: FullBuild, because the release worktree can keep the build of an earlier patch, and not `-Changed`, which compares with master; QuickGetLatest takes their dependencies from DAT of the release (the branch that the patch branch started from).
- The command gives absolute paths and the approval of FullBuild, which the `qgl-build` skill asks for.
- A changed file without a target that a build reads, such as a root `Directory.Packages.props`, gets a line that asks Claude to add the targets that it changes.
- Claude restores the version files of the `Versioning` lists of `Build.xml`, which QuickGetLatest writes, after each build.
- Without a needed build, `Result.json` can be `ready` with the build `not run`, and `FinishPatchback` shows a line NOTE instead of WARNING.
- `Result.json` is `ready` only with the build `passed`, unless the build is not needed.

## FinishPatchback

- At the end, Claude writes `PR.md` and `Result.json` (`outcome`, `head`, `build`, and `summary`) into the folder, and checks them with `FinishPatchback <folder> -Check`.
- After you confirm the plan of `-WhatIf`, `FinishPatchback <folder> -Yes` does these steps.
- It pushes the branch without force.
- It creates the pull request to the release branch with the title `<job> <short commit> <RING>`, or uses the open pull request of the branch.
- It adds the link to the notes of the open CBC and CH1, CH2, CHG, or CH4 tasks of the workflow (`Add-PaveTaskNotesLink` in `Common/Pave.ps1`).
- It completes the task with the actual duration of `-Minutes`, 29 by default (`Complete-PaveTask`: `POST /cw1api/pave/tasks/<task>/complete` after the pre-check; a task that needs the answer of a containment barrier stays open).
- Then it sets `phase` to `finished`, and records the run in `Finish.json`.
- It leaves out a step whose result is there, so it can run again after a problem.
- `-Help` of each command gives its arguments and exit codes.

## Tests

- Never run the real cwsync in a test.
- Test `Patchback` (`tests/Patchback.Tests.ps1`) with scratch clones with a local bare origin, and a wrapper script with the barrier and global aliases for `Get-TerminalProgram`, `Invoke-OwnTabCommand`, `Open-PaveTaskSession`, `Close-GlowSession`, `Read-WorkTask`, `Get-PaveODataRecords`, `Get-PaveWorkflowTasks`, `Read-PaveTaskNotes`, `New-CrikeyClient`, the three Crikey functions, `Get-GitHubPullRequestInfo`, `Invoke-GitHubApi`, `Invoke-AgentTakeTask`, `Start-AgentBackground`, `Invoke-InvestigationClone` (a clone of a bare origin of the test), and `Sync-ReleaseBin`, or `Resolve-CwSync` and `Wait-CwSyncEnd` for the sync itself.
- `Patchback -WhatIf` only reads ediProd, Crikey, and GitHub: it is safe with a real task.
- `FinishPatchback` changes GitHub and ediProd: with a real folder, give only `-Check`, or `-WhatIf` with `-NoLogin`.
- Test its changes (`tests/FinishPatchback.Tests.ps1`) with a scratch repository with a local bare origin and global aliases for `Open-PaveTaskSession`, `Close-GlowSession`, `Get-PaveODataRecords`, `Get-PaveWorkflowTasks`, `Read-PaveTaskNotes`, `Invoke-Glow`, `Invoke-PaveChange`, `Invoke-EdiCli`, `Invoke-EdiCliChecked`, `Get-GitHubLogin`, and `Invoke-GitHubCli`.
