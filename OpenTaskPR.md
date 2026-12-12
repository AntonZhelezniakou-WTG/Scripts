# OpenTaskPR

**`OpenTaskPR`** opens the pull requests of an ediProd task in the browser: the `[[command]]` table "Open pull requests" (key g) of `~\ediProd.toml` runs it in the console of `rboard` or `board`.

## Search

- The PRs are those of `GetReviewTaskPR -Format Json`, without the PRs of other jobs: a PR whose title or head branch on GitHub (one GraphQL request for each result of `GetReviewTaskPR`, through `Invoke-GitHubApi -PartialData`, which gives the other PRs when GitHub does not find one) has job numbers of the kind of the job of the task (WI, CS, or PRJ), but not its number, does not count (a work item can fix an incident whose number names the PR), and when no PR counts, `GetReviewTaskPR -Ignore <links>` goes on with the next notes of its sequence.
- For an aspect review task (CBS, or "aspect review" in the title), they are those of `GetAspectTaskPR -AllAspects -Format Json`, which runs at the same time, or else those of `GetReviewTaskPR`; they also count when `GetReviewTaskPR` cannot read the task.
- The problems of `GetAspectTaskPR`, and its warning about pull requests that come from the submission, show in yellow, and in a console without `-NoOpen` OpenTaskPR then waits for a key: `rboard` and `board` go back to their view at once after exit code 0.
- Both searches run with `-NoLogin`: when ediProd does not accept the sign-in of the edi CLI, OpenTaskPR starts `EdiLogin`, unless `-NoLogin`, with `Invoke-EdiLoginProcess`, so that its messages show (on stderr with redirected output), and searches again.
- When the task has none, OpenTaskPR opens the open PRs on GitHub whose title or description has the job number (`search/issues` through `Invoke-GitHubApi`, in the repositories of `defaultOwner` of `Configuration/Paths.json`), without the PRs of other jobs that the notes gave.
- When the job has none on GitHub either, or the search fails, OpenTaskPR shows the PRs of other jobs and asks, such as those of a related work item.

## Open and help

- `OpenTaskPR` opens 5 PRs or fewer at once, and asks for more (numbers, Enter for all, n for none), after it drops the keys of the search.
- `-All` opens all, and `-NoOpen` writes the links (exit code 1 when the notes give only PRs of other jobs).
- `OpenTaskPR -Help` gives its arguments and exit codes.

## Tests

- `OpenTaskPR` only reads: test it with real tasks with `-NoOpen -NoLogin`, and the other cases with a scratch copy that has stub `GetReviewTaskPR.ps1`, `GetAspectTaskPR.ps1`, and `EdiLogin.ps1` (which the real `Invoke-EdiLoginProcess` starts) and global aliases for `Open-PullRequestPage` and `Invoke-GitHubApi` (`tests/OpenTaskPR.Tests.ps1`).
