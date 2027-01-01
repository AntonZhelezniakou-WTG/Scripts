# Agent panes and their helpers

`AgentWork.ps1` holds the helpers of the commands with agent panes: the questions, the background commands, the sessions, `Split-AgentTab`, and the top pane.

## Files of the agent commands

- `ReviewResult.ps1` reads and checks the result files of a review for `FinishReview` and the top pane of AspectReview, and `AnswerResult.ps1` the answer files of `AspectReview -Questions` for `FinishAnswers` and that pane.
- `TriageResult.ps1` reads and checks the result of a triage (`triage.md` and `triage.json` of an issue) for `FinishTriage` and the top pane of `Issue -Task`, which `TriagePane.ps1` gives.
- `AspectReviewPane.ps1`, `AspectReviewPrompt.ps1`, and `CodexSession.ps1` are not libraries: `AspectReview` runs them as scripts.
- The steps and the hooks of the agents of Impl and Investigate (`ImplStep.ps1`, `InvestigateStep.ps1`, `ImplHook.ps1`, `InvestigateHook.ps1`) load only `AgentState.ps1` (the state file, the lock, the entries of the files of the agents, the journal, and the templates), because the agents and Claude call them often.
- `PaneLinks.ps1` shows the links of a top pane and opens a link with a click: `AspectReviewPane.ps1` and `Impl` load it, `common.ps1` does not.
- `pump` and `PullAll` run `ResolveConflicts.ps1` as a script too, and the resolver runs `CodexSession.ps1`.
- `FinishReview`, `FinishAnswers`, and `FinishTriage` load their result file (`ReviewResult.ps1`, `AnswerResult.ps1`, `TriageResult.ps1`) after `common.ps1`, and `Issue -Task` loads `TriagePane.ps1` (with `TriageResult.ps1` and `ReviewResult.ps1`).
- `Common/AspectReviewPane.ps1` loads only `TerminalTab.ps1`, `PaneLinks.ps1`, `PaneState.ps1` (with `RunState.ps1`), and `AnswerResult.ps1` (with `ReviewResult.ps1`), so that its tab divides sooner.
- `tt` and `aa` load only `Platform.ps1` and `Rex.ps1`.

## Rules for design documents in the first messages

- `Prompts/Design documents.md` is a section for the first message of an agent.
- It tells what the agent does when a design document needs a change or an answer from its author.
- A design document is a DBD, an HLD, or a Product Requirements Document (PRD).
- The agent only proposes a change of a document: the user decides.
- For an answer from another author, the agent chooses one of two ways itself, and acts.
- The first way is a comment in the open pull request and a Question task (QUE) for the author.
- The second way is a message for Teams, which the agent gives to the user.
- The agent asks the user only when it is not sure.
- A command can forbid a change in GitHub or ediProd without the approval of the user. That rule stays in force: the agent then prepares the action, and waits.
- The section is in Russian, as the templates are, and has no placeholders.
- A template gets the section at the line `{DESIGN_DOCS}`.
- `Format-AgentTemplate` of `AgentState.ps1` fills this placeholder without a value from its caller (`Get-DesignDocumentRules`).
- `AspectReviewPrompt.ps1` has its own `Format-Prompt`, and gives the section as the value `DESIGN_DOCS`.
- Without the file, the two functions leave out the line of the placeholder.
- The templates of the first messages of the panes of `Impl`, `Investigate`, `Issue`, `AspectReview`, `ReviewPR`, `UatDoc`, `DefectCause`, and `Patchback` have the placeholder.
- The templates of a session that continues, of a task of a subagent, of Gemini, and of the conflict resolvers do not have it.
- At the end of an implementation, `ImplStep` names the section and the path of its file for the requests of `SpecRequests.md` ([Impl.md](../Impl.md)).
- `tests/Prompts.Tests.ps1` checks the section and which templates have the placeholder.

## State of a run

- `PaneState.ps1` gives the row State of a top pane: whether each agent works, asks the user, waits for the user, or waits for its own background task, from the end of its session file (the end of a turn of Claude after its Stop hooks, a question tool, an interrupt, or the end of a turn of Codex), with the phase of the work or the State of an exchange file.
- The pane rings the bell when an agent that worked begins to wait for the user, not after an interrupt.
- A Codex session without an ID gets it from the header of its exchange file.
- A watch of a run with a job or a task also writes the state of the run for `rboard` into `%LOCALAPPDATA%\rboard\runs\<pid>.json` (or the folder of `RBOARD_RUNS`, which the tests set) after each change, and the pane deletes it at its normal end; `Common/RunState.ps1` gives the form of the file, a contract with `rboard`, which only reads these files; its `Get-LiveRunStates` gives the runs of the open tabs, and `AspectReview` loads it for the checks of another tab of the same task (`-Questions`, and a review with `-Continue`).
- Its callers give the command, the job, the task key, the title, and the folder of the run.
