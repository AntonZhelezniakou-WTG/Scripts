# DefectCause

**`DefectCause`** finds the cause of the defect that a work item fixes, with Codex, and records it in ediProd.
A work item of a fix has a task "Identify Defect Cause" (IDC).
Its result is the defect cause in the form of the work item.
The form has three fields: Defect Introduced in WI, Defect Introduced in Checkin, and First CB that Missed Defect.
ediProd does not queue the check-in of the fix without them.

## Start and folder

- `DefectCause -Task <task>` runs in the tab of a `[[command]]` table with `mode = "tab"` and `taskTypes = ["IDC"]`.
- Another type gets a notice, and a task of an incident or a project stops the command.
- It reads the task with `Read-WorkTask`, runs `TakeTask` and `GetContext`, and keeps the lock file `defectcause-task-<key>.lock` in the temp folder open while it runs.
- The folder of the run is `DefectCause\<name>` in the folder of the job.
- Its `defect.json` holds the job, the workflow, the task, the pull requests of the fix, the works, and the Codex session.
- Its `phase` is `research` or `published`.
- A later `DefectCause` for the task continues the Codex session with `Prompts/Continue defect cause.md`.
- After the publish, it only shows the result, and `-Fresh` starts a new session.
- `DefectCause -WhatIf` shows the task, the pull requests, the folder, and the session, and changes nothing.
- `DefectCause -Help` describes the command.

## Pull requests of the fix

- The pull requests of the fix are those of the works of Impl of the workflow of the task.
- Without such a work, all works of implementation of the job count.
- A work without a pull request in `impl.json` gives the pull request of its branch (`Get-BranchPullRequest`).
- The pull requests of `Read-WorkTask` count too.
- Without all of these, `DefectCause` takes the open and the merged pull requests on GitHub whose title has the job number (`search/issues`).
- It takes 5 pull requests at most.

## Tab and context

- `DefectCause` divides its tab with `Split-AgentTab` without `CodexCommand`.
- Its pane stays on the top with the links of the work item, of the task, and of each pull request (`Wait-AgentPaneLinks`).
- Codex runs alone below it, with `codex resume`, `$codexAgentOptions`, and `-C` the folder of the run: it only reads the clones.
- After the division, `DefectCause` waits for `GetContext`.
- Then it runs `GetPR -Job` for each pull request without a copy in `GitHub.PRs` of the folder of the job, one at a time.
- All waits end within 12 minutes.

## Search of the cause

- The prompt (`Prompts/Defect cause.md`) gives the context, the copies of the pull requests, the works of Impl, the investigations of the job, and the local clones.
- It also gives the rules of the search, the form of the result, and the two steps of `Common/DefectCauseJob.ps1`.
- Codex finds the commit of master that introduced the defect, in the history of the files of the fix before its merge base.
- Then it finds the work item of that commit, its check-in task, and the review task that missed the defect.
- That review is the last closed code review (CBC) before the check-in, or an earlier review that approved a wrong design or test list.
- `DefectCauseJob tasks -WorkItem <number>` shows the check-ins of a work item on master from Crikey (`Get-CrikeyCheckIns`, `Get-CrikeyCheckInRepositories`), each with its ediProd task, its pull requests, and its commits.
- Below them, it shows the closed check-in tasks (the types `CH` with one more character) and the closed review tasks of each workflow, with their keys (`Get-PaveJobTasks`).
- A check-in task and its review task can be in different workflows.
- A problem of Crikey is only a notice.
- The work item `WI00001001` of ediProd has the causes that are not a change of a work item, such as a third party.
- Its closed tasks are these causes, and one of them goes into both fields of the form.

## Result and publish

- Codex writes `Result.json`: `task`, `workItem`, `checkinTask`, `reviewTask`, `commit`, `pullRequest`, and an English `summary`.
- With a clear cause, Codex runs `DefectCauseJob publish -Folder <folder>` without a question.
- With a doubt, or with a cause of `WI00001001`, it shows you the candidates and waits.
- The step first checks the result.
- The check-in task must be a closed check-in task of the work item of the cause.
- The review task must be a closed review task of that work item, or a task of `WI00001001`.
- edi records a cause only for a FIX, ISS, or AMN work item.
- It does not replace a cause: another cause in the work item is a problem.
- A problem stops the step before a change.
- Then the step records the cause with `edi workitem defect update <job> --introduced-in-checkin-task-id <task> --first-missed-review-task-id <task>`.
- ediProd stores only the two tasks, and shows the work item of the check-in task as Defect Introduced in WI.
- The step adds a note to the end of the notes of the task once (`Add-PaveTaskNotes`).
- The note has the cause, the commit, the pull request, and the summary.
- It assigns a task without an assignee to you (`Invoke-PaveTaskAction` with `claim`), and completes the task with the actual duration of 14 minutes (`Complete-PaveTask`).
- It leaves out a write whose result ediProd has, so it can run again after a problem.
- Then `defect.json` gets the `phase` `published` and the record `published`.
- `-WhatIf` of the publish step shows its plan.

## Tests

- Test `DefectCause` and `DefectCauseJob` (`tests/DefectCause.Tests.ps1`) in wrapper scripts with the barrier and global aliases.
- For `DefectCause`, they are `Get-TerminalProgram`, `Invoke-OwnTabCommand`, `Open-PaveTaskSession`, `Close-GlowSession`, `Read-WorkTask`, `Invoke-AgentTakeTask`, `Start-AgentBackground`, `New-AgentCodexSession`, `Get-OpenAgentSessions`, `Get-BranchPullRequest`, and `Invoke-GitHubApi`.
- For `DefectCauseJob`, they are `Open-PaveTaskSession`, `Close-GlowSession`, `Get-PaveReviewTask`, `Get-PaveWorkItem`, `Get-PaveJobTasks`, `Invoke-Glow`, `Invoke-PaveChange`, `Invoke-PaveTaskAction`, `Invoke-EdiCli`, `Invoke-EdiCliChecked`, `New-CrikeyClient`, `Get-CrikeyCheckIns`, and `Get-CrikeyCheckInRepositories`.
- With a real task, run `DefectCause` and the publish step only with `-WhatIf`.
- `DefectCauseJob tasks` only reads ediProd and Crikey.
