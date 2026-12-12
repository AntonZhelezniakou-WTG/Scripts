# ReplyPR

**`ReplyPR`** replies to a review thread of a GitHub pull request with the account of `gh`, and with `-Resolve` it then resolves the thread; `-Unanswered` lists the open threads whose last comment is not of the account.

## Behavior

- `ReplyPR` resolves only a thread that a bot or the account started, and it stops before a change when the pull request is not open or the account has a pending review of it.
- It can run again after a problem: it does not reply again when the last comment of the thread is of the account and has the same text, and with `-Once` (of `FinishAnswers`) when one of the last 100 comments of the thread is, also before comments of others; without `-Once`, a loop of fixes can give the same short reply again after a new comment of the reviewer.
- The requests go to the GraphQL API as a JSON file (`gh api graphql --input`).
- `ReplyPR -Help` gives its arguments, output, and exit codes.
- The `pr-review-fix-loop` skill (`%USERPROFILE%\.agents\skills\pr-review-fix-loop\SKILL.md`) uses it in the review and fix loop of a pull request of the user, and the `github-pr-context` skill names it: when the command changes, update the two skills.

## Tests

- `ReplyPR` changes GitHub: test it with real pull requests only with `-Unanswered` or `-WhatIf`, and test the changes with a copy of the script that defines a stub `Invoke-GitHubApi` function after it loads `Common/common.ps1`.
