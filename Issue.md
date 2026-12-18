# Issue and FinishTriage

**`Issue`** divides the terminal tab in which it runs into panes in which Codex and Claude work on an issue of the issue workspace together.
The workspace is `<githubBase>\<defaultOwner>\.Issues` (`-Root`), and its `AGENTS.md` gives the rules of the work.

## Source and folder

- The source is an ediProd job number, an ediProd link or job key, another link such as a Teams thread, or the folder of an issue.
- An issue without them gets `-Name` and `-Text`.
- Without a source, `Issue` asks for it, and Enter takes the link or the job number in the clipboard: PowerShell divides a link without quotes at each `&` and runs each part before an `&` as a background job.
- For an ediProd job, `GetContext` runs first in the pane of `Issue`, and the folder of a new issue is the job number.
- Another source needs `-Name` or the answer to a question.
- `Find-IssueFolders` finds an issue by the name of its folder, or by the job number, the job key, or the source link in `issue.md` or `.issue.json`.
- A Teams link matches by its conversation (`19:...@thread...`) and the message of the thread.
- A new folder gets only `.issue.json`: the prompt tells Codex to write `issue.md`.
- `Issue -Help` describes the command.

## Agents and tab

- Both agents start in the workspace folder, so that both load its `AGENTS.md` and Claude keeps the sessions of all issues in one project.
- Claude runs with `--chrome`, and Codex with `$codexAgentOptions` and `-C <workspace>`.
- The first message (`Prompts/Issue Claude.md`, `Prompts/Issue Codex.md`) gives the folder, the source, the request, and the exchange files of `.knowledge\partner-exchange.md` of the workspace, with both session IDs.
- `.issue.json` keeps the source and the sessions.
- A later run continues the session of each agent with `Prompts/Continue issue.md`: of the sessions in `.issue.json` and in the headers of the exchange files (`Client` and `Session`), the session that changed last.
- `-Fresh` starts new sessions.
- The tab has the color `issue` (`#C43335` by default).

## Incidents

- For an incident (CS), after the questions, `Start-IncidentTask` puts a task of the incident into work with `TakeTask -Start` (`Invoke-TakeTaskStart`), so that ediProd shows the work on it: of the open tasks of `context.json`, a task in work stops the choice; else your suspended task, else the first task that can start, without an assignee or with you as the assignee.
- The top pane (`Task`) and the prompts (`{TASK}`) name the task, and the prompts tell the agents not to run `TakeTask`.
- `-NoStart` does not change ediProd.
- For an incident, the prompts (`{ESCALATION}`) also tell the agents to recommend an escalation to a defect work item when the result needs a fix, as the section "Incident escalation" of the `AGENTS.md` of the workspace tells: Codex writes the escalation note (the reason and the possible solution) in `escalation.md` at once, and Claude examines it.
- You escalate the incident in the CargoWise client and give one agent the number of the new work item.
- That agent makes its title more accurate, writes its description, divides the work into workflows, and tells you the links to make; the other agent examines the result.

## Triage and FinishTriage

- With `-Task <triage task>` (a TRI task, its key or link; the command `Triage` of rboard), `Issue` works on the triage of the task in the issue of its job (`Read-TriageTask` reads the task and its job, and refuses another type and a closed task; `-Name` and a source of another job do not go with it): `Start-IncidentTask` puts that task into work, the title of the tab ends with `Triage`, and the prompts (`{TRIAGE}`, `Format-TriagePrompt`) tell Codex to write `triage.md` (the English text for ediProd) and `triage.json` (`Common/TriageResult.ps1`: `task`, `outcome` `done` or `questions`, the Russian `summary`, `closeInvestigation` when the result answers the incident fully, and `staff` of the questions) when both agree, check them with `FinishTriage <folder> -Task <key> -Check`, and Claude to check them, and offer changes of knowledge.
- With `-Task`, `Issue` does not ask what the agents must do: the request is the triage, also in an issue that continues.
- When the last start of the issue was this triage, a session that continues gets no request.
- `-Text` gives the agents another request, or the new information.
- The top pane (`Common/TriagePane.ps1`, loaded only in a triage) shows the lines Triage and Action: F finishes the triage, the box I (its default is `closeInvestigation`: a new `triage.json` resets it, and a change of `triage.md` with E keeps it) also completes the investigation task, Q asks the questions, and E opens `triage.md`.
- `FinishTriage` opens in a pane under the top pane as `FinishReview` does, with its records in `<issue>\.triage` (`Finish.json`, `Finish.lock`, `Finish.pane.lock`, `Finish.cancel`, `Finish.start`): Finish adds the HTML of `triage.md` (`ConvertTo-EdiHtml` in `Common/Pave.ps1`) to the notes of the triage task once, with `-CloseInvestigation` adds a note with the link of the triage task to the first INV task after it that is not canceled and completes it with 14 minutes, and completes the triage task with 35 minutes; it claims a task without an assignee, and refuses a task of another staff member or a task whose completion needs an answer about a containment barrier.
- A workflow can have no such INV task, such as after an escalation of the incident to a work item.
- This is no problem: the plan tells it, and Finish does the rest.
- Ask creates a Question task (QUE, 15 minutes) for `staff` in the sequence before the triage task (in the group of that sequence, or moved there), with the questions in its notes, and the triage task, which must be open, stays open.
- A run again keeps the QUE task of a record of `Finish.json` for the same result (also a completed one) or an open QUE task with these questions, and moves such an open task in another sequence (after a failed move); another open QUE task in that sequence is a problem.
- A problem stops the plan before a change, and a run again changes nothing more.

## Tests

- Test `Issue.ps1` in a wrapper script with global aliases for `Get-TerminalProgram`, `Invoke-OwnTabCommand`, `New-AgentCodexSession`, `Save-JobContext`, and `Invoke-TakeTaskStart`, and for a triage `Open-PaveTaskSession`, `Close-GlowSession`, `Get-PaveReviewTask`, and `Get-PaveWorkflowJob`.
- Set `TMP`, `TEMP`, `CLAUDE_CONFIG_DIR`, and `CODEX_HOME` to scratch folders, give a scratch workspace with an `AGENTS.md` as `-Root`, and give the answers as redirected input.
- The real `GetContext` only reads ediProd: test it with `-NoLogin`.
