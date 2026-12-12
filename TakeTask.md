# TakeTask

**`TakeTask`** takes an ediProd task at the start of the work.

## Assignment and start

- When the task has no assignee, it assigns the task to the user of the edi sign-in (AEM).
- When the user has no other task in work (WRK), it then starts the task.
- Otherwise the task gets the status SUS (Suspended), and the task in work stays in work.
- A capability is not an assignee.
- The own task of the user (`staff` of `~\ediProd.toml`) that did not start (ASN) also goes into work when the user has no other task in work.
- It does not change another task with an assignee, or a closed or cancelled task.
- ediProd suspends only a task in work, so TakeTask can start the task first.
- A start suspends the task that the user works on: TakeTask then resumes that task.
- An error of that resume, such as HTTP 409, counts only when the task is not in work after it.
- With `-Start`, the task goes into work (WRK) also when the user has another task in work, as `Issue` does for an incident: TakeTask assigns a task without an assignee to the user and starts it, and starts or resumes a task of the user (`staff` of `~\ediProd.toml`).
- The task that ediProd suspends at the start stays suspended.

## Code and help

- `TakeTask` does the actions through `Invoke-PaveTaskAction` in `Common/Pave.ps1`.
- `AspectReview` runs it for its task, and each new command that starts work on a task must run it too.
- `TakeTask -Help` gives its arguments, output, and exit codes.

## Tests

- `TakeTask` changes ediProd: test it with real tasks only with `-WhatIf` and `-NoLogin`.
- Test the changes with a copy of the script that defines stub `Open-PaveTaskSession`, `Close-GlowSession`, `Get-PaveODataRecords`, and `Invoke-PaveTaskAction` functions after it loads `Common/common.ps1`.
