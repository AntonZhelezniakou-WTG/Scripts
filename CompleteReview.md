# CompleteReview and AddQuestionTask

**`CompleteReview`** completes an ediProd review task (a quality containment barrier) with its result, through the API of the Containment Barrier Outcome dialog.
**`AddQuestionTask`** creates a Question task (QUE, 15 minutes, description `Question`) for the developer in the sequence before the review task, with the links of the questions of the review in its notes: a task description has 50 characters at most.

## Pass

- `-Pass` first marks all files of each aspect review of the task as Accepted in Crikey (`saveAspectData`), then completes the task as Passed.
- Crikey lets only a reviewer with the capability of the aspect change its files.
- When Crikey tells that the user does not have it (`HasCapability` false), the plan says so, and the files of that aspect stay as they are.
- A team can keep a capability off the staff record of its reviewers, so that the tasks of the capability do not fill their boards.
- With `-Pass -PullRequest`, the command first approves each pull request on GitHub at its head commit, with the account of `gh`.
- It does not approve a pull request again when the last review of the account is an approval at the head, so it can run again after a problem in Crikey or ediProd.

## Iteration

- `-Iterate` completes the review task as Iteration required: ediProd copies the last closed coding task (CDF or COD), or without one the last cancelled one (CAN), the closed Queue for DAT Test Run tasks (SH0 or SHV) after it, and the review task into the same workflow; then the copy of the coding task gets the title of `-FixTitle` (`Address review comments`).
- A workflow can have no such coding task or no closed test run task: for example, the developer did not close the coding task.
- ediProd then creates the iteration without that task.
- Without the coding task, the iteration starts from the last closed test run task, or else from the review task itself (`SelectedTaskPKs` with only its key).
- Then the command adds the tasks that the iteration does not have, for the developer.
- It adds a coding task (CDF, 30 minutes) with the title of `-FixTitle` before the tasks of the iteration.
- It adds a Queue for DAT Test Run task (SHV, 1 minute) before the copy of the review task.
- It creates each with `POST /cw1api/pave/tasks` and the keys of the tasks around it (`TargetPreviousTaskId`, `TargetNextTaskId`): ediProd then moves the tasks after the new task.
- ediProd gives the copy of the review task to the reviewer: the command removes the assignee (`DELETE /cw1api/pave/tasks/<task>/assignment/staff`), and the copy keeps its capability with the status OPN.
- A copy without a capability first gets the capability of the review task (`PUT .../assignment/capability`, as `edi task assign <task> <capability>` does).
- That PUT changes only the capability: the assignee stays (`TaskService` of `PAVE.Service` in CargoWise).
- Then the tasks of the sequence of the review task that did not start go into the sequence of the new gate.
- When one of these steps fails, the command still does the others, and the message tells what to do in ediProd.
- ediProd does not ask for the capabilities of the reviewer to complete a review task.
- An iteration requests no changes on GitHub, and `-Iterate -PullRequest` stops with an error: the copy of the review task can go to another reviewer, and a request of changes of the user stays until the user approves; `FinishReview` publishes the comments as a review of comments, and refuses an iteration without comments or `-Conflict`.

## Design review and a workflow with only review tasks

- A design review is a review task in a workflow with a design task (DDB or DES) and no coding task before it.
- The design task is then the work under review: ediProd copies the last closed design task and the review task.
- The iteration has no test run task.
- Without such a design task, the command adds a task with the type of the last design task.
- A workflow with only review tasks has no coding, design, or test run task before the review task.
- The work is then in the tasks that ediProd offers of other workflows, the workflows that the review task waits for (`tasks` of the pre-check; `Get-PaveJobTasks` gives their types and statuses).
- ediProd copies them into the workflow of the review task.
- When ediProd offers no such task either, the command adds only the coding task.

## Developer of the review

- The developer is the assignee of the last closed coding task, or else of the last cancelled one.
- Without them, the developer is the assignee of the last coding task that is not closed, or else of the last closed test run task.
- Without these, the developer is the staff member that ediProd suggests, when a closed task of the workflow before the review task is theirs.
- In a design review, the design tasks take the place of the coding tasks.
- For a workflow with only review tasks, the tasks are those that ediProd offers of other workflows.
- ediProd accepts as the developer only a staff member with a closed task in the workflows of the review (`resourcesUnderReview` of the pre-check).
- When it has none, the review names no developer, and `-Developer` gives only the assignee of the new tasks.
- A new task without a developer gets no assignee: it gets the capability of the last task of its types before the review task.
- The actual duration is 14 minutes, and the reason RFF.

## Code, skills, and help

- `Common/Pave.ps1` holds the ediProd requests of the two commands, `Common/Crikey.ps1` the Crikey save, and `Common/GitHub.ps1` the GitHub reviews.
- The `ediprod-review-pass`, `ediprod-review-iteration`, and `ediprod-review-question` skills (`%USERPROFILE%\.agents\skills\<skill>\SKILL.md`) hold the agent usage rules: the review agents propose one of them at the end of a review.
- `-Help` of each command gives its arguments, output, and exit codes.
- When a command changes, update its skills.

## Tests

- The commands change ediProd, Crikey, and GitHub: test them with real tasks only with `-WhatIf` and `-NoLogin`.
- Test the changes with copies of the scripts that define stub `Open-PaveTaskSession`, `Close-GlowSession`, `Get-PaveODataRecords`, `Invoke-Glow`, `Invoke-PaveChange`, `New-CrikeyClient`, `Get-AspectReviewData`, `Save-AspectReviewData`, and `Invoke-GitHubApi` functions after they load `Common/common.ps1`, with a stub `GetAspectTaskPR.ps1` next to them.
