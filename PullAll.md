# PullAll and PullAllSetup

**`PullAll`** and **`PullAllSetup`** bring the main branch (master or main) of the local clones up to date.

## List of the clones

- `PullAllSetup` shows the local clones in fzf.
- Windows keeps the selection in `%LOCALAPPDATA%\Scripts\PullAll\Repositories.json`.
- Linux keeps it in `~/.local/state/Scripts/PullAll/Repositories.json` or under `$XDG_STATE_HOME` if set.
- The Linux search skips symbolic links and the `tmp` folder directly under `githubBase`.
- The list marks a new clone, with `(new)`.
- `Get-LocalClones` (`Common/Clones.ps1`) finds the clones in `githubBase` and in the folders of `ownerAliases`, three folders deep, also dot folders such as `.knowledge`.
- A worktree and a baseline are not clones.
- The main copy of a `baselines` entry with a `baseline` path, such as CargoWise, is not in the list: `baseline` and `pump` update it.

## Update

- `PullAll` shows the clones of the list, all marked.
- It fetches the main branch of each selected clone with a refspec in the command, 8 at a time (`Invoke-NativeBatch` in `common.ps1`).
- The fetch runs without the automatic maintenance of git (`--no-auto-maintenance`): a long `gc` would reach the time limit of 300 seconds.
- Then it updates the clones one at a time.
- The scripts folder comes last, after the questions about the conflicts: the resolvers run from it, so PullAll resolves no conflict there.
- It never switches a branch.
- A branch that no checkout has moves with `git update-ref`.
- For a checked-out branch, PullAll runs `git merge --ff-only --no-autostash` in its checkout, the main copy or a worktree.
- When the local changes touch the files of the update, `git stash create` and `git merge-tree` find whether they can come back.
- Without a conflict, PullAll stashes them, updates the checkout, and applies the stash commit again with its staged state.
- A conflict keeps the clone as it is until the end of the run.
- Choose Codex (`Common/ResolveConflicts.ps1 -Stash`), manual resolution (`conflicts.ps1`) or leave the clone as it is.
- For manual resolution, use GitExtensions on Windows or resolve and stage the files in another terminal on Linux.
- The undo of a started restore resets the branch to its earlier commit and applies the stash commit again.
- When the checkout of a started restore has changes of other files, PullAll asks no question: an undo would discard them.
- The user can change the files of a restore of an earlier run after its conflicts.
- Then PullAll saves the checkout as a stash entry before an action on it.
- The entry stays, and PullAll names it, unless the checkout has the same files after the action.
- PullAll checks again after manual resolution, including conflicts of deleted files.
- `pullall-stash.json` in the Git folder of the checkout marks stashed changes until they come back.
- The next run offers to restore them, unless the checkout is on another branch or commit, or has other changes then.
- PullAll does not change a branch with own commits.
- It does not change a checkout with an operation of git in progress, an `index.lock`, or a build of `build2` (`Test-CheckoutBuilding` in `Common/Targets.ps1`).
- An update of the main copy of a `baselines` entry without a `baseline` path, such as DevTools, makes its build marks out of date.
- PullAll tells it.

## Runs without questions

- With `-NonInteractive` or redirected input, PullAll shows no list and asks nothing.
- It leaves a clone whose changes touch the update as it is.
- `LastRun.json` keeps the result, and the next run with questions shows it.
- `-WhatIf` only fetches.
- The exit code is the number of the clones that need a look.
- `PullAll -Help` and `PullAllSetup -Help` describe the commands.
- `Start-Native` (`common.ps1`) sets `GCM_INTERACTIVE=never`: Git Credential Manager opens no sign-in window in a run without a person.

## Tests

- Test the two commands in `tests/PullAll.Tests.ps1`.
- Use a scratch copy of the scripts, and set `LOCALAPPDATA` to a scratch folder.
- Put scratch clones of a local bare origin in the scratch `githubBase`.
- The wrapper script loads the barrier and sets global aliases for `Test-PullAllConsole`, `Select-PullAllClones`, `Select-PullAllSetup`, `Read-PullConflictChoice`, `Confirm-Action`, `Invoke-PullStashResolver`, and `Invoke-PullManualResolution`.
- Never run PullAll on the real clones in a test: it fetches and changes them.
