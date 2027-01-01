# UatDoc

**`UatDoc`** writes the UAT document (Unit Acceptance Testing) of the development of an ediProd task with Codex, and publishes it.

## Start and folder

- `UatDoc -Task <task>` runs in the tab of a `[[command]]` table with `mode = "tab"` and `taskTypes = ["TLT", "TST"]`, such as "Developer Functional Review Document"; another type gets a warning.
- It reads the task with `Read-WorkTask`, runs `TakeTask` and `GetContext`, and keeps the lock file `uatdoc-task-<key>.lock` in the temp folder open until its top pane ends.
- The folder of the document is `UAT\<name>` in the folder of the job.
- Its `uat.json` holds the job and its key, the workflow, the current task and the earlier ones, the path of the document, the works, the Claude sessions, the pull requests, the Codex session and the session that it forked, the phase, the uploads, and the publishes.
- The works are the works of Impl of the workflow of the task (`Get-WorkRecords`, without `design`), or else all works of Impl of the job.

## Codex session

- Codex starts in a fork of the Codex session of the last work that has one (`New-AgentCodexSession` with `ForkFrom`): it remembers the development, and the session of the work stays as it was.
- Without such a session, Codex starts a new session.
- Codex runs as `codex resume` with `$codexAgentOptions` and `-C` the worktree of the work, or else the folder of the document.
- `Write-ClaudeTranscript` writes a short copy of each Claude session of the works into `Claude\<id>.md`: the session of the work and the other sessions in the Claude project of its worktree, 6 at most, each of 4 KB at least.
- A copy has the messages of the user and of Claude and the files that the tools of Claude change, without the answers of the tools, the subagents, and the texts of the system.
- A later run continues the session of the document with `Prompts/Continue UAT document.md`, and `-Fresh` forks the session of the development again.
- When the document is published for the task and has not changed, `UatDoc` only shows the path and the link: `-Update` continues the session for a change.

## Tab and top pane

- In Windows Terminal and Rex, `UatDoc` divides its tab with `Split-AgentTab`: its pane stays on the top, and Codex alone goes below it.
- The division comes after the Codex session and the first write of `uat.json`: the command of the pane of Codex has the session.
- The wait for `GetContext` comes after the division.
- The pane of Codex waits for its start file, which `Start-AgentPanes` writes with the prompt.
- A problem or Ctrl+C after the division stops that pane with `Stop-AgentPanes`.
- `Get-UatPaneLines` gives the rows of the top pane.
- The rows of the work item and of the task have their links, and each pull request of the development has its row.
- The other rows are the workflow, the worktree in which Codex runs, the file that the run writes, and the folder.
- The other file, the document or the plan, has a row when it exists.
- The row State tells the phase of `uat.json` and whether Codex works or waits for the user (`New-AgentPaneWatch`).
- `rboard` shows this state on the card of the task.
- The phase is `document` or `test plan` from the start of a run, and `published` after `UatPublish`.
- Ctrl+C in the top pane ends `UatDoc`: it shows the document and the link of the eDoc, or tells that the document is not published.
- The title of the tab is `<job> — UAT: <name>`, or `<job> — Test plan: <name>` with `-TestPlan`, and `-TabColor` gives its color.
- In another console, the tab does not divide: `UatDoc` shows the same rows, and Codex runs in its console.
- There, a statement of the script starts Codex.
- Output that a variable or a function takes goes into a pipe, and the screen of Codex does not work then.

## Document

- The prompt (`Prompts/UAT document.md`) gives the context, the works, the Claude copies, the pull requests, the worktree, the rules of the document, and the publish step.
- The rules: English; the sections Summary, What changed, Decisions, How to test, and Notes; 3 test scenarios at most for most changes; no SQL query when the test can do without one.
- The document goes into `C:\Downloads\<job>` (`Get-InvestigationUploadFolder`): ediProd does not take a file from a system folder.
- Its name has the job and the name of the work, and a number when the document of another workflow of the job has that name.

## Publish

- Codex runs `Common/UatPublish.ps1 -Folder <folder>` without a question.
- The step uploads the document with `edi file upload --type UAT`, and finds the new eDoc in `GET /api/documents/eDocs/<job type>/<job key>/details`: edi does not give its key, and the list gives `FileName` without the extension and `DataType`.
- When no new UAT eDoc has the name, the step takes the only new one.
- After the upload, `publishing.uploaded` in `uat.json` stops a second upload.
- The step does not publish the documents of an incident (CS): its key in PAVE is not the key of its row, which the API and the link need.
- It adds the link `edient:Command=ShowStorageDoc&BusinessEntityPK=<job>&StorageDocPK=<eDoc>&SourceEntityType=WorkItem&Domain=wtg.zone&Instance=ediProd` to the notes of the task and of the open CBF tasks of the workflow (`Add-PaveTaskNotesLink`).
- The link has no `Hash`: the client checks the hash only when the link has one (`VerifyHashIfProvided` in CargoWise).
- Then the step completes the task with the standard estimate (`standardEstimateInMinutes` of `GET /pave/workflows/<workflow>/tasks`) less one minute as the actual duration (`Complete-PaveTask`).
- A changed document goes as an update, with the time in its name.
- The step keeps its done writes in `uat.json`, and a run again after a problem leaves them out.
- `-WhatIf` only reads ediProd.

## Test plan

- With `-TestPlan`, Codex writes only the plan of the manual tests of the development.
- The command "Manual test plan" in the submenu of "UAT document" in `rboard` starts it.
- The plan is the file `<job> Test plan - <name>.md` beside the document, and `testPlan` of `uat.json` has its path.
- The prompt (`Prompts/UAT test plan.md`) gives the same sources as the prompt of the document, and the rules of the plan.
- The plan is in English.
- Its sections are Scope, Setup, Test cases, and Not covered.
- Each test case has the lines Covers, Preconditions, Steps, Expected, and Result.
- This run publishes nothing, and it does not complete the task.
- It runs `TakeTask` and `GetContext`, and it uses the lock file, the folder, and the Codex session of the document.
- `sessions.prompts` of `uat.json` names the first messages that the session got: `document` and `plan`.
- A state without it has only `document`.
- The list gets the message of a run when Codex gets it: a run that stops before that leaves the list as it was.
- A session without the first message of the run gets the whole template.
- A later run gets the short template (`Prompts/Continue UAT test plan.md`).
- A published document does not stop a run with `-TestPlan`, and `-Update` does not go with `-TestPlan`.
- When the file of the plan exists, the prompt of the document tells Codex to take the test scenarios from the plan.
- It also tells Codex not to publish the document while a test case has the result `failed`.

## Tests

- Test `UatDoc` and `UatPublish` (`tests/UatDoc.Tests.ps1`) in wrapper scripts with the barrier and global aliases: for `UatDoc`, `Get-TerminalProgram`, `Invoke-OwnTabCommand`, `Open-PaveTaskSession`, `Close-GlowSession`, `Read-WorkTask`, `Invoke-AgentTakeTask`, `Start-AgentBackground`, `New-AgentCodexSession`, `Get-InvestigationUploadFolder`, `Get-OpenAgentSessions`, and a function `codex` that records its arguments; for `UatPublish`, `Open-PaveTaskSession`, `Close-GlowSession`, `Get-PaveReviewTask`, `Get-PaveWorkflowTasks`, `Invoke-Glow`, `Invoke-PaveChange`, `Read-PaveTaskNotes`, `Invoke-EdiCli`, and `Invoke-EdiCliChecked`.
- The test terminal is there only with `UAT_TERMINAL`: then the division of the tab only records its arguments, and the pane of Codex does not run.
- Do not divide a real tab in a test.
- With a real task, run `UatPublish` only with `-WhatIf`.
