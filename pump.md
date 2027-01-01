# pump: merge, conflicts, and local changes

**Merge conflicts of `pump`** (`Common/ResolveConflicts.ps1`, `Prompts/Resolve conflicts.md`): when the merge of `pump` stops with conflicts, Codex resolves them.

## Merge conflicts

- The resolver saves the context of the job in the branch name (`GetContext`) and of the PR of the branch (`GetPR -Job`).
- It lists the WTG knowledge and the `AGENTS.md` files and `.knowledge` folders on the paths from the root to the files that the branch changed or that have conflicts, checked on the disk: CargoWise does not track them in the root.
- It writes the task to `<git dir>\pump-merge`, with `session.json`, which a later run uses.
- Codex (`gpt-6.3-astra`, high reasoning) first runs without the user: `codex exec resume` of a session that `Common/CodexSession.ps1` names, with an output schema (`status`, `summary`, `question`).
- When it reports `resolved` and no conflicted file is unmerged or has a conflict marker, the resolver commits the merge without a question: the subject of `MERGE_MSG` and the list of the conflicted files.
- Otherwise the resolver opens the session for the user (`codex resume`), checks the merge when the user leaves Codex, and asks before the commit.
- With conflicts left, the user runs Codex again, aborts the merge, or leaves it in progress.
- No hook can close the interactive Codex: only the run without the user ends by itself.
- `pump` on a merge in progress finishes it, and then syncs `bin` with a baseline.
- The exit codes of the resolver: 0 committed, 1 aborted, 3 left in progress.
- `pull` and `stash` use `conflicts.ps1` for manual resolution.
- On Windows it opens GitExtensions if available. On Linux, resolve and stage the files in another terminal before you continue.

## Uncommitted changes in the way of the merge

- git starts no merge that changes a file with uncommitted changes.
- It also starts no merge with staged changes, unless the merge is a fast-forward.
- Before the merge, `pump` finds these files (`Get-MergeBlockers`), tells the cause, lists the files, and asks.
- S stashes all uncommitted changes, merges, and puts them back with their staged state (`Restore-StashCommit` in `Common/Stash.ps1`).
- D moves the changes of only these files to a stash entry, and the merge runs without them.
- V shows the changes, and C or Esc cancels.
- With `-Force`, as from `pull`, and without a console, `pump` tells the files and ends with exit code 1.
- `pull` stashes the changes itself before it runs `pump`.
- Without a baseline entry, `pull` gives `pump` the commit that advanced the local base branch.
- `pump` checks that the branch still points to this commit and merges it without a second fetch.
- `pull` restores each checkout's own stash by commit, including its staged changes when Git can apply them.
- `pump-stash.json` in the Git folder of the checkout names the stash commit until the changes are back.
- The next `pump` on the branch puts them back first, such as after a merge that stayed in progress.
- Codex resolves the conflicts of the changes with the merge: `Common/ResolveConflicts.ps1 -Stash <commit> -Tool pump`.
- Its abort resets the branch to the commit before the merge.
- Thus `pump` starts it only while the branch is where `pump` put it (`Test-PumpStashPlace`).
- When the branch has other commits, `pump` leaves the restore to you.
- git tells the cause of another failure of the merge, such as an untracked file in the way, and the stashed changes come back.

## Restore of stashed changes

- With `-Stash <commit>`, the resolver does the restore of local changes of `PullAll` and of `pump`, with `Prompts/Resolve stash conflicts.md` and the folder `<git dir>\stash-merge`.
- `-Tool` names the command in its texts.
- Ours is the new commit (HEAD), theirs the stash commit, and its first parent the base.
- It reads no job and no PR.
- When no conflict remains, it unstages the changes and drops the stash entry, without a commit.
- Its abort undoes the update: `git reset --hard` to the parent of the stash commit, and the stash commit again.
- The abort keeps the staged state when git can apply it.
- The exit codes: 0 restored, 1 undone, 3 left.

## Tests

- Test the merge conflicts with a copy of the scripts, fakes of `codex` and `gh` first on `PATH`, stub `CodexSession.ps1`, `GetContext.ps1`, and `GetPR.ps1`, and a scripted `Read-NextStep` in the copy of the resolver: the overrides of `common.ps1` do not replace a function of the resolver.
- Make the fake `codex` a `.cmd` like its npm shim, so that the arguments pass through cmd.exe.
- The real `codex` makes real sessions: delete them with `codex delete --force <id>`.
- Test the uncommitted changes in the way in `tests/Pump.Tests.ps1`.
- Use a scratch copy of the scripts with a stub `Common/ResolveConflicts.ps1`, and a clone of a local bare origin for each case.
- The wrapper script loads the barrier and sets global aliases for `Test-PumpConsole`, `Read-KeyChoice`, `Confirm-Action`, and `Wait-AnyKey`.
- Test the stash mode with a fake `codex.cmd` first on `PATH`, a stub `Common/CodexSession.ps1`, and global aliases for `Read-NextStep`, `Confirm-Action`, and `Wait-AnyKey` in a wrapper script (`tests/StashResolver.Tests.ps1`).
- An alias comes before a function of the resolver.
