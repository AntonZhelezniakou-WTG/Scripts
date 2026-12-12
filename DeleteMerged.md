# DeleteMerged and delete

**`DeleteMerged`** deletes the merged local branches of a repository, with their worktrees.
It also shows the local branches that origin does not have.
Run it in the main copy or in a worktree, or press Alt+D in the list of `branches`.
`branches` runs it in its own process and then shows its list again.

## List of the branches

- A merged branch has a merged pull request on GitHub, and that pull request has the commit of the branch.
- A squash merge and a pull request to a release branch count too.
- One GraphQL request (`Invoke-GitHubApi`) reads the pull requests of 25 branches.
- A branch without such a pull request counts when `origin/<main branch>` (a narrow fetch with `Fetch-Branch`) or the local main branch has its commit.
- The branch must also have had commits of its own, which show in two ways.
- Its commit is not on the first-parent line of the main branch (a merge commit).
- Or its reflog has a commit, a cherry-pick, a rebase, a revert, or a merge (a fast-forward of the main branch).
- A branch with an open pull request does not count, and a pull request from a fork does not count.
- `master`, `main`, and the branch of `origin/HEAD` always stay.
- The second part of the list has the other local branches that origin does not have (`Get-OriginHeads`, one `git ls-remote`).
- Such a branch was never pushed, or origin deleted it, such as after a closed pull request.
- Its commits that the main branch does not have go with it.
- Each of its lines tells the number of these commits (`%(ahead-behind:)` of `for-each-ref`) and the age of the last commit.
- The fzf list marks a merged branch whose checkout has no changes.
- It does not mark a branch of the second part or a branch with changes.
- It does not mark the branch of the main copy or a branch without commits of its own (`no own commits`).
- As in `branches`, the lines of worktrees are cyan, and the line of the main copy is yellow.
- A line without a key comes before the second part.
- The worktree of the current folder, a checkout in which `build2` builds, and a release worktree that a run of `Patchback` uses are not in the list.

## Deletion

- After one more question, `delete.ps1 -Yes` deletes each marked branch.
- It deletes a worktree in a new tab, and a branch without a worktree at once.
- When you mark a branch of the second part, DeleteMerged names its commits in red before the question.
- `delete` asks only about the commits that `origin/<branch>` does not have.
- `-Yes` skips the last question and the question about the switch to master or main.
- The questions about uncommitted changes and about commits that origin does not have stay.
- A release worktree stays.
- It has the mark of `Patchback`, or its branch has a pull request to `releases/...`, or a name that starts with `qgl-patcher/`.
- DeleteMerged detaches its HEAD (`git switch --detach`) and deletes only the branch.
- `delete` never takes the main copy for the worktree of its branch.
- It switches the main copy to master or main, and deletes only the branch.
- The tabs can delete worktrees of one repository at the same time.
- Thus `delete` changes the refs and the config of git under a named mutex for each repository.

## Runs without questions

- `-NonInteractive` shows the list without fzf and asks nothing.
- It deletes the marked branches, or the branches of `-Branch`, in its console with `delete.ps1 -NonInteractive`.
- That run keeps a branch with uncommitted changes or with commits that `origin/<branch>` does not have (exit code 2).
- It also keeps a worktree whose folder a process holds.
- A branch of the second part stays too.
- The exit code is the number of the branches to delete that stay.
- `-WhatIf` fetches the main branch and shows the list.
- Without a console, and without `-NonInteractive` or `-WhatIf`, DeleteMerged shows the list and ends with exit code 1.
- `DeleteMerged -Help` describes the command.

## Tests

- Test it in `tests/DeleteMerged.Tests.ps1`.
- Use a scratch copy of the scripts, a main copy of a local bare origin in the scratch `githubBase`, and its worktrees in the scratch `worktreeBase`.
- The wrapper script loads the barrier and sets global aliases for `Invoke-GitHubApi`, `Get-OriginGitHubName`, `Test-DeleteMergedConsole`, `Select-MergedBranches`, `Confirm-Action`, `Wait-AnyKey`, `Get-TerminalProgram`, and `Open-TerminalTab`.
- The replacement of the list records the lines of `Get-MergedListLines`, with their colors.
- For the list of `branches`, a global alias `fzf` presses Alt+D and then Esc.
- In a run without a person (`$UnattendedRun`), the replacement of `Confirm-Action` gives the answer of `-Unattended`, as the real function does.
- On a real clone, `-WhatIf` only fetches the main branch, lists the branches of origin, and reads GitHub.
