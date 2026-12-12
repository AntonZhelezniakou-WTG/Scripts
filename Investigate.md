# Investigate

**`Investigate`** divides the terminal tab in which it runs into panes in which Codex and Claude investigate an ediProd task together, such as an Investigation task (INV): the cause of the problem of the job, or the data for its statement before the implementation.

## Start and phases

- `Investigate -Task <task>` reads the task with `Read-WorkTask`, starts `GetContext`, runs `TakeTask`, and continues the investigation of the workflow of the task (`Get-InvestigationRecords` in `Common/Investigations.ps1`) or starts a new one in `Investigation\<name>` of the folder of the job; `Investigate <folder>` continues one.
- When the job has more than one coding workflow (a CDF, COD, or CDU task in `context.json`), the investigation covers only its workflow (`coverage = "workflow"`), and the statement lists the other workflows with the objectives of the chunks of the design works (`Chunks.result.json`).
- `investigation.json` holds the state.
- `Common/InvestigateStep.ps1` holds the phases: `scope` (Codex writes `Scope.md`, Claude agrees or objects), `investigate` (each agent writes `Findings_<agent>.md` alone), `challenge` (each checks the findings of the other), `report` (Codex writes `Investigation.md` in English with a line `Outcome: Answered|Questions|Blocked`, `Brief.md`, and the drafts of questions to colleagues in `Questions.md`; Claude agrees or objects), `done`, and `published`.
- `Investigate -Help` describes the command.

## Agents and hooks

- Both agents start in the folder of the investigation: Codex in the left pane with `$codexAgentOptions`, Claude in the right pane with `--chrome` and `claude --settings <folder>\claude-settings.json`, the hooks of `Common/InvestigateHook.ps1`: `PreToolUse` refuses a change of a file of a prepared clone, `PostToolUse` and `UserPromptSubmit` give Claude the requests of Codex to the browser (`Requests_Codex.md`), and `Stop` keeps Claude working once while a request has no answer (`Answers_Claude.md`).

## Repositories and publish

- `Common/InvestigateJob.ps1 repo` prepares a repository (`Initialize-InvestigationRepository`): a clone into `githubBase\<owner>` when it has none, `git fetch`, and a fast-forward of a clean main copy on its main branch, except in a repository with a `baseline` in `Paths.json`, such as CargoWise.
- A main copy on another branch or with changes of tracked files ends with exit code 2 and a question for the user, and `-Use origin` or `-Use current` gives the answer.
- `Common/InvestigateJob.ps1 publish` runs only after the user agrees: it appends a block to the description of the work item and to the notes of the task with `Invoke-EdiCli`.
- A report of more than 30 lines goes into eDocs as a Markdown file through `C:\Downloads\<job>` (ediProd does not take a file from a system folder), with the files of `Artifacts\` that the report names, and the block has `Brief.md` and the name of the file.
- A text that looks like a password or a token stops it, unless `-Force`, and `publishing` in the state lets a run again after a problem skip the writes that it made.

## Rounds

- A finished round continues in a new round with the new information (`Rounds\<n>`), in the same sessions whenever their files exist: `Find-ClaudeSessionFile` in `Common/AgentWork.ps1` finds a Claude session in any project folder, because Claude keeps a resumed session in the project of the folder where it started.
- For a done or published round, `Investigate` asks whether to start the next round.
- With `-NewRound` or `-Continue`, it does not ask: `-NewRound` starts the next round, and `-Continue` continues the done or published round.
- For a task that is new to the investigation, `Investigate` asks also with `-Continue`.
- `Investigate` stops with an error when you give both switches.
- With `-Task` and `-Continue`, it also stops while another tab of Investigate has the same task (`investigate-task-<task>.lock` in the temp folder).

## Handoff to Impl

- A new work of `Impl -Task` for the same workflow gets `Get-InvestigationSectionText` in its statement and continues in the sessions of the investigation (`Get-InvestigationTakeover`): Claude with `--resume`, and Codex with `codex resume -C <worktree>`, which keeps the folder of the session without `-C`.
- With `Impl -Fresh`, the new work starts new sessions and gets only the files of the investigation.
- `impl.json` gets `investigation`, `Write-ClaudeHookSettings -Guard` (`Common/AgentWork.ps1`) adds a `PreToolUse` hook of `ImplHook.ps1` that refuses a change of the clones of the investigation, and `handedTo` in `investigation.json` makes a later `Investigate` continue in forks of the sessions.

## Tests

- Test `InvestigateStep.ps1` and `InvestigateHook.ps1` with a scratch folder with an `investigation.json`.
- Test `InvestigateJob.ps1` in a child process of a wrapper script with global aliases for `Invoke-EdiCli`, `Get-InvestigationUploadFolder` (the real one writes into `C:\Downloads`), `Get-RepositoryFolder`, and `Test-InvestigationNoPull`, with scratch clones with a local bare origin: it writes its output with `[Console]::Out`.
- Give `-WhatIf` to a publish with the real edi CLI.
- Test `Investigate.ps1` in a wrapper script with global aliases for `Open-PaveTaskSession`, `Close-GlowSession`, `Read-WorkTask`, `Invoke-AgentTakeTask`, `Start-AgentBackground`, `New-AgentCodexSession`, `Invoke-OwnTabCommand`, and `Get-TerminalProgram`, with `TMP`, `TEMP`, `CLAUDE_CONFIG_DIR`, and `CODEX_HOME` set to scratch folders, and with redirected input for the answers; the commands of the panes are in their `-EncodedCommand` arguments.
