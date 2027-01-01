# create

`create` makes a new branch: in a new worktree, or in the current checkout with `-Mode Branch`.

## Behavior

- An interactive run shows its questions and, in Windows Terminal or Rex, makes the worktree in a new tab.
- `-NoPrefix`, `-Mode`, and `-Push` answer the questions about the prefix `AEM/`, the worktree, and the push.
- A non-interactive run never waits for input: `-NonInteractive`, or redirected input.
- It shows no menu and no question, opens no terminal tab, and does not wait for a key.
- Such a run adds the prefix `AEM/` unless `-NoPrefix`, makes a worktree unless `-Mode Branch`, and pushes only with `-Push`.
- When the local repository or origin has the branch, the run stops with exit code 2 and changes nothing.
- It stops with exit code 1 when origin does not give the list of its branches.
- A repository without origin has no such check.
- When `New-BaselineWorktree` cannot make the worktree, the run deletes the incomplete worktree and the new branch (`Confirm-Action -Unattended Yes`).
- `Move-BaselineFolder` does not try again for a folder in use (`-Unattended No`).
- The last line of the output is the result as one line of JSON: `status`, `branch`, `mode`, `path`, `commit`, and `pushed`, or `where` and `path` for a branch that the repository has.
- Exit code 3 tells that the branch is there, but git did not push it.
- `Get-Help create.ps1 -Detailed` gives the arguments, the result, and the exit codes.
- The `create-branch` skill (`%USERPROFILE%\.agents\skills\create-branch\SKILL.md`) holds the agent usage rules.
- When the command changes, update both.
- An agent must always give `-NonInteractive`, and must start `create.ps1` with `pwsh -NoProfile -File`: `create.cmd` takes only the branch name.

## Tests

- Test `create` with a copy of the scripts folder and scratch repositories with a local bare origin.
- In the copy, `Paths.json` must have a scratch `worktreeBase` and only scratch `baselines`.
- A run in an agent shell is non-interactive, because its input is redirected.
- Test an interactive run in a hidden console (`Start-Process -WindowStyle Hidden`), with `-Mode` and `-Push`, and with an empty `$env:WT_SESSION` and `$env:REX_BLOCK`, or a replacement of `Get-TerminalProgram`.
- Without a tab, that run waits for a key at its end: stop its process then.
