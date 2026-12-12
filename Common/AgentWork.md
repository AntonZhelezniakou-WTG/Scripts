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

## State of a run

- `PaneState.ps1` gives the row State of a top pane: whether each agent works, asks the user, waits for the user, or waits for its own background task, from the end of its session file (the end of a turn of Claude after its Stop hooks, a question tool, an interrupt, or the end of a turn of Codex), with the phase of the work or the State of an exchange file.
- The pane rings the bell when an agent that worked begins to wait for the user, not after an interrupt.
- A Codex session without an ID gets it from the header of its exchange file.
- A watch of a run with a job or a task also writes the state of the run for `rboard` into `%LOCALAPPDATA%\rboard\runs\<pid>.json` (or the folder of `RBOARD_RUNS`, which the tests set) after each change, and the pane deletes it at its normal end; `Common/RunState.ps1` gives the form of the file, a contract with `rboard`, which only reads these files; its `Get-LiveRunStates` gives the runs of the open tabs, and `AspectReview` loads it for the checks of another tab of the same task (`-Questions`, and a review with `-Continue`).
- Its callers give the command, the job, the task key, the title, and the folder of the run.
