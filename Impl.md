# Impl

**`Impl`** divides the terminal tab in which it runs into panes. In these panes, Claude implements a task, and Codex watches the implementation and reviews it.
`Impl -Help` describes the command.

## Start and folder of a work

### Questions of a new work

- Run `Impl` in the worktree of the branch of the work. It asks you to confirm the branch, and stops when you answer no.
- It asks for these values:
  - The work item. `Impl` proposes the job number in the name of the branch.
  - The pull request (PR). `Impl` proposes the PR of the branch.
  - The name of the task.
  - The statement of the task, in `micro`. With `-Statement`, the statement comes from a file.
- `Impl` starts `GetContext` and `GetPR -Job` in the background.
- It does not ask whether the agents plan first. They plan only with `-PlanFirst`, in a new work or a new round.
- The file of `-Plan` becomes `Plan.md`, and the agents then do not plan.
- A design work and an important work have no plans of the agents.

### Folder of the work

- The folder of a work is `Impl\<name>` in the folder of the job (`Get-JobFolder`), or else `%TMP%\Tasks\<name>`.
- `Task.md` holds the statement and the links to the context. `impl.json` holds the state.
- The folder also holds the plans, `Remarks_Codex.md`, `Replies_Claude.md`, and `Review\`.
- `Impl <folder>` continues a work in its sessions, with `Prompts/Continue impl.md`.
- Without arguments in a worktree, `Impl` finds the works of its branch (`Find-WorktreeWorks`).

## Tab

- Directly after the questions, `Impl` divides its tab with `Invoke-OwnTabCommand`, also when you are in another tab.
- The pane of `Impl` stays on the top. At the end, it shows only the links of the work, as the pane of AspectReview does (`Wait-AgentPaneLinks` in `Common/AgentWork.ps1`).
- A click opens a link without Ctrl.
- Ctrl+C ends this view and gives the shell of the pane. The output of `Impl` stays in the scrollback.
- Without a console, such as with redirected input, `Impl` writes the links and ends.
- The panes of Codex and Claude are below the pane of `Impl` (`New-PaneArguments` in `common.ps1`). They wait for their prompts.
- `Impl` writes the prompts when the work is ready, from `Prompts/Impl Claude.md` and `Prompts/Impl Codex.md`.
- The pane of Codex also uses `$codexAgentOptions`.
- When `Impl` stops before it writes the prompts, it writes `<start file>.stop`. The panes then start no agent.

## Phases and review passes

`Common/ImplStep.ps1` holds the order of the phases. The agents call its steps:

1. Planning, only with `-PlanFirst`: each agent writes its own plan alone. Then the agents agree on `Plan.md`.
2. Implementation: Claude sets checkpoints, and Codex reviews the diff of each checkpoint.
3. Review: Codex and a subagent of Claude do review passes (`Prompts/Impl review.md`) until two clean passes in a row.

At the end, Claude proposes the commit, the push, and the PR.

### Checkpoints

- A checkpoint is a snapshot of the working tree as a commit object. `New-Snapshot` makes it with a copy of the index: there is no ref, and the index does not change.
- `New-Snapshot` deletes the git variables that were not set before it.
- In PowerShell, do not use `[Environment]::SetEnvironmentVariable` with `$null` for this. It leaves an empty variable, and git refuses an empty `GIT_INDEX_FILE`.

### Rules of the passes

These rules apply with `passFlow = 2` in `impl.json`, which new works and new rounds have:

- A pass is clean when it has no finding `[блокер]` or `[важно]`. Trifles do not start the count again.
- Each finding needs one weight: `[блокер|важно|мелочь]`.
- The pass after a pass that is not clean checks the fixes first.
- Claude fixes the trifles of the last clean pass before `summary`.
- From the 10th pass, a pass that is not clean stops the round.

A round without `passFlow` keeps its rule: a clean pass has no finding at all, and six passes stop the round.

- The pass after a clean pass is a confirming pass. The two reviewers look from another angle, and Codex does not rely on its conclusion of the clean pass.
- Each result ends with a section `## Проверено`. Without it, `result` refuses the file.

### Hooks of Claude

- The hooks of `Common/ImplHook.ps1` give Claude the remarks that Codex published (`PostToolUse`, `UserPromptSubmit`).
- While a remark has no reply, the `Stop` hook keeps Claude working once.
- `claude --settings <folder>\claude-settings.json` adds these hooks to the hooks of the user.
- The hooks use the exec form (`command` and `args`), without a shell.

## Work of an ediProd task

A work is one workflow of a job in one branch. With `-Task <task>`, `Impl` finds the work of an ediProd task with `Common/Works.ps1`.

### Search for the work

- `Read-WorkTask` reads the task, its workflow, and its job. It also reads the PRs in the notes of the task, and of the last closed SH0 and SHV tasks of the workflow.
- `Get-CloneBranches` reads the local branches of the clones in `githubBase\<defaultOwner>`. It runs one `git for-each-ref` for each clone, all at the same time.
- `Get-WorkRecords` reads the works in `Impl\` of the folder of the job.
- `Find-WorkCandidates` puts the branches in order, and you select one.
- `Impl` looks for the works and the marks that have the workflow of the task. It uses only a work of the kind of the task (`Test-OtherKindCandidate`).
- When it finds exactly one, with a worktree, `Impl` only asks to continue it.

### Continuation without a question

- With `-Task`, `-Continue` continues the one work that `Impl` finds, without the question (`Read-WorkContinue`).
- Without `-Task`, `-Continue` also continues the work of the worktree, or the work with the name.
- With `-Task` and `-Continue`, `Impl` stops while another tab of `Impl` has the same task.
- Each `Impl` of a task keeps `impl-task-<task>.lock` in the temp folder open until it ends.
- `Split-AgentTab` removes the lock files of the tasks only 30 days after their last run.

### Works of another kind

- A design work and an implementation can have the same workflow. An example is the design work of a CNK task and the first chunk.
- When a worktree has more than one work, `Find-WorkCandidates` selects the record for its branch. It is the newest work of the kind with the workflow or the task.
- `Impl` shows a notice about a work of another kind.
- The list does not make that work the default, also when the dispatcher selects it.
- The list of the repositories of a new work does not put the repositories of works of another kind first (`Get-PreferredClones`).

## Repositories and branches of a new work

### Selection of the repositories

- For a new work, you select one or more repositories, such as `1,3`, and the name of the branch.
- A repository of the dispatcher without a clone is in the list. When it is first, a notice tells that Enter clones it.
- The dispatcher gives its repositories and their reasons as owner/name, because a repository of another owner can have the name of a clone.
- The same repository with two names counts once, by its path.

`Impl` compares a typed name in this order:

1. A full name in the list.
2. A full name on GitHub: a name of the default owner, owner/name, or a GitHub link.
3. A part of a name in the list.
4. A part of a name in the list of GitHub.
5. A part of a name in the search of GitHub. The search includes the internal repositories of all organizations of the enterprise, and the default owner.

When only a part of its name finds a repository without a clone, `Impl` asks you to confirm it.

### Clones, branches, and the statement

- `Install-WorkClone` clones each selected repository without a clone into `githubBase\<owner>\<name>`. The clone has only its default branch (`Invoke-InvestigationClone`).
- `create -NonInteractive` makes the branch with the same name in each repository (with `-NoPrefix` in the other repositories).
- Then `Impl` runs `TakeTask`.
- The statement comes from the notes of the task. After an iteration, it also comes from the notes of the last closed review task of the workflow.
- The branch gets the marks `branch.<branch>.ediprodJob` and `branch.<branch>.ediprodWorkflow` in the git configuration.
- When `delete` deletes the branch, it also deletes these marks (`Remove-GitBranchConfig`).

## Rounds and sessions

### Rounds

- `impl.json` (schema 2) holds the workflows, the tasks, and the rounds.
- After a finished round, a new task starts the next round. `Start-WorkRound` moves the files of the earlier round into `Rounds\<n>`.
- With `-Continue`, `Impl` adds a new task to the round that is not finished.
- `-NewRound` starts a new round.
- Each checkpoint needs `-Note`, which `ImplStep` adds to `Journal.md`.
- At the end of a round, Claude writes `Summary.md` and runs `ImplStep summary`.

### Sessions

- `ImplHook.ps1` adds the messages of the user to `UserPrompts.md`.
- At each stop, `ImplHook.ps1` writes the heads of the worktrees of the work into `.head-Claude`, as JSON.
- `Get-StaleSessionReason` in `Common/Works.ps1` tells whether the sessions of a work can continue. The two conditions are:
  - The Claude session changed in the last 3 days (`$resumeDays`).
  - No head changed after its last turn (`Get-WorkKnownHeads`).
- Else the agents start new sessions. Their first messages list the files of the work (`{HANDOFF}` in the templates).
- When `ResumeAgent` continues a Claude session that is out of date, it writes the reason to `.stale-Codex`.
- The next `Impl` (without `-Resume`) then starts a new session only for Codex, and removes this mark.

## Dispatcher

The dispatcher (`Invoke-WorkDispatcher` in `Common/Works.ps1`) asks Codex which branch the task continues, or which repositories a new work needs.
It runs when `Get-ExactCandidate` finds no single work or mark of the kind of the task with its workflow and a worktree.

### Data for Codex

- The task file has the task, the candidates, and the fields and the description of the work item (`Get-WorkJobDetails`, with the edi CLI).
- It also has the catalog of the clones (`Get-WorkCatalog`), and the history of the earlier jobs (`Get-WorkHistory`).
- The catalog has the descriptions of GitHub. One GraphQL request reads them, and `%LOCALAPPDATA%\Scripts\RepoCatalog.json` keeps them for 7 days.
- A clone without a description on GitHub gets the first line of text of its `README.md` or `AGENTS.md`.
- The history comes from the folders of the jobs in `%TMP%\ediProd.WIs`.
- The history has the product, the area, and the module from `Context\context.json`. It also has the repositories of `GitHub.PRs` and of the works of `Impl`.
- The task file also names `Repositories.tsv` in the folder of the run. This file lists the repositories of the default owner on GitHub without a clone, the last pushed first.
- Codex searches this file when no clone fits. The prompt tells Codex not to select a clone only because it is local.
- `Get-GitHubRepositories` reads the list with one GraphQL query of all pages, in about 20 seconds. `%LOCALAPPDATA%\Scripts\GitHubRepositories.json` keeps it for 7 days.

### Run and answer

- Codex runs once in `codex exec --ephemeral -s read-only`, with an output schema, for 4 minutes at most. It leaves no session.
- The files of a run are in `Dispatch\<time>` in the folder of the job.
- A name of the answer counts in these conditions (`Resolve-DispatcherRepository`, `Find-GitHubRepositories`):
  - It is a clone.
  - It is a repository of the list.
  - It is an owner/name that GitHub has.
- The answer is the default of the questions of `Impl`, with the mark `← Codex`. You confirm it.
- Without an answer, or with `-NoDispatcher`, `Impl` proposes the work by its rules.

## More than one repository

- A work can change more than one repository.
- The first repository is the main one: `worktree`, `branch`, `base`, and `pullRequest` of `impl.json` are its fields.
- `moreRepositories` holds the other repositories, each with the same fields.
- `-AddRepository <clone>` adds a repository to a new work, or to a work that continues.
- It finds all clones before it makes a branch, and it saves `impl.json` after each repository.
- `Find-WorktreeWorks` finds a work also from the worktree of another repository of it.
- The agents start in the main worktree, and get the others with `--add-dir`. The prompts name the others (`{MORE_WORKTREES}`).
- Each checkpoint saves a snapshot of each worktree (`repos` of the checkpoint), and each repository has its own base.
- The texts of the review give a diff for each repository (`Get-DiffText` in `ImplStep.ps1`).
- At the end, Claude proposes a PR in each repository, with the links of the others.
- `Find-WorkCandidates` makes no candidates of the branches of the other worktrees. They belong to the candidate of their work.
- A design work has one repository.

## Specifications

### Specifications of a job

- An implementation of a job follows its specifications (the section `# ---- Specifications ----` of `Common/Works.ps1`).
- `Find-JobSpecifications` finds two kinds of specifications:
  - The PRs of the job in repositories of documents, from `context.json` of GetContext.
  - The design works of the job.
- The PR and the branch of the work itself are not its specification.
- A specification is an own specification when a design work of the job has it, or when the account of `gh` is its author.
- The statement of a new implementation names the specifications (`Get-SpecSectionText`). `Spec.json` in the folder of the work keeps their heads.
- A design work has no `Spec.json`.

### Changes of a specification

- `Impl` checks the heads again at each start of a work that continues. `ImplStep` checks them before each review pass.
- These checks use `Common/ImplSpec.ps1`, outside the lock (`Update-SpecTracking`).
- For a new head, `GetPR -Job -Since <earlier head>` saves the changes.
- The agents get the changes through the placeholder `{SPEC}` and the text of the pass.
- The writer also gets the request to fix the code, and the reviewers get the request to review against the changes.
- A change stays undelivered in `Spec.json` until a review pass starts or the panes of `Impl` start (`Set-SpecChangesDelivered`). Thus a refused step keeps the change for the next step.
- A copy of the diff goes into `SpecChanges\<n>` in the folder of the work, because a later GetContext writes the copy of the PR again.
- A specification that comes during the work also gets a change.
- When `context.json` does not have a specification for a moment, the specification stays.

### Requests for changes

- The agents do not change a specification. They write requests for changes into `SpecRequests.md`, a file of the round.
- At the end of the round, Claude shows these requests (`Get-SpecRequestsText`).
- Claude proposes an action for each request by the rules of `Prompts/Design documents.md` ([Common/AgentWork.md](Common/AgentWork.md)).
- The text of the step gives the owner of each specification and the state of its PR, from `Spec.json`.
- For an open own specification with a design work, the text also gives the command of a new round of that work.
- Claude sends nothing itself.

## Design work

A design task (DDB, DES, or CNK) or `-Kind Design` starts a design work (`kind = "design"`) in a repository of documents.
Examples of such repositories are `Customs.Specifications` and `DevTools.Content`. The prompts come from `Prompts/Design Claude.md` and `Prompts/Design Codex.md`.

- In a design work, Codex is the writer and Claude is the watcher. This is the reverse of an implementation.
- `ImplStep.ps1` gives the roles (`Get-Writer`, `Get-Watcher`) and the names of their files, such as `Remarks_Claude.md` and `Replies_Codex.md`.
- The start of a design work approves its commits, pushes, PR, replies, and writes to ediProd.

### Phases of a design work

The phases (`design.flow = 2` in `impl.json`) are `research`, `research-check`, `questions`, `write`, `review`, `publish`, and `chunk`.

1. `research`: Codex writes `Research.md`, and calls `researched`. The file has these parts:
   - The sources.
   - The rule sets of the code of the design. The section "Rules by the code of the design" of the WTG guide `dbd-authoring.md` gives them.
   - The facts with their sources.
   - The approach.
   - The questions.
2. `research-check`: Claude checks the facts, and calls `reviewed`.
   - Codex gets the remarks in the output of its steps, because Codex has no hooks.
   - `ImplHook.ps1` gives no remarks to Claude in this phase.
3. `questions`: Codex answers the remarks, shows you the questions, and waits for your answers. Then it calls `answered -Note`.
   - Without questions, Codex does not wait.
4. `write`: Codex writes the Detailed Build Design (DBD), compact and in STE from the start. Nobody reviews its checkpoints.
5. `review`: new subagents review the DBD (see below).
6. `publish`: Codex commits, pushes, and creates the PR.
   - `Common/DesignJob.ps1 publish` adds the link of the PR to the description of the work item and to the notes of the design task.
   - Claude ends its loop.
7. `chunk`: Codex writes `Chunks.json`, and runs `DesignJob chunk` (see below).

### Review of the design

- Codex starts each pass (`ImplStep pass`).
- Each agent gives its prompt of the pass to a new subagent. The prompt is `Review\Pass<k>_Prompt_<agent>.md`, from `Prompts/Design review.md`.
- Claude uses an Agent subagent, with the findings `S<k>.<n>`. Codex uses its own subagent, with the findings `X<k>.<n>`.
- Each finding needs one weight, `[блокер]` or `[замечание]`. Else `result` refuses the file.
- Codex answers the findings in `Replies_Codex.md`.
- From pass 2, the prompt has the diff since the last pass. The reviewers verify only the changed statements against the sources.

The review ends in one of these conditions:

- A pass has no finding `[блокер]`.
- Codex rejects each blocker of a pass (`## <id>: отклонено — ...`), and calls `ImplStep ready`. There is no new pass.
- The third pass is complete, also with blocking findings. Codex fixes these findings without a new pass.

### Chunks

- `DesignJob chunk` makes a workflow for each chunk after the first, with a copy of the tasks of the coding workflow.
- It writes the decision into the notes of the CNK task.
- PAVE has no API for the prerequisite links of workflows yet (WI01109810). Thus `DesignJob chunk` lists the missing links.
- Codex shows you the missing links, and does not wait.
- When a new implementation starts, `Impl` tells you the missing links of its workflow again. The statement has them too.
- `Get-MissingChunkLinks` finds them from `Chunks.result.json` and the links of `context.json`. `DesignJob links` reads them again.
- `Chunks.result.json` in the folder of the work keeps the workflows and the tasks that `DesignJob` made. Thus a second run makes nothing again.
- `DesignJob` writes with the edi CLI through `Invoke-EdiCli` in `Common/Pave.ps1`. This function starts node with the entry point of the package, because `cmd.exe` would read the HTML of an argument.
- A CNK task of a finished design work starts a new round at `chunk`.

### Wait, and earlier versions

- In a design work, each call of `ImplStep wait` is a turn that reads the full context. Thus the wait without `-Seconds` is long: up to 540 seconds for Claude, and 280 seconds for Codex.
- A design work without `design.flow` keeps the phases of its version until its next round. `Start-WorkRound` then gives it the current phases.
- The phases of that version are `implement`, `loop-claude`, `polish`, `loop-codex`, and `chunk`. In `implement`, Claude reviews the checkpoints. In `chunk`, Codex waits for the links.

## Important work

`Impl -Important` starts an important work (`important` in `impl.json`).
In an important implementation, Claude writes the code alone with `--model opus` (`$importantModel`).
The tab has no Codex pane (`Split-AgentTab` without `CodexCommand`).

### Reviewers of an important implementation

- Two reviewers do each check, each with a clean context: a new Agent subagent of Claude, and Codex.
- The checks are the check of the decisions, each review pass, and each acceptance.
- Neither reviewer gets the result of the other.
- The step gives the subagent its model, and the effort `xhigh` (`$subagentEffort`).
- Codex uses the model of `$codexAgentModel`.
- The effort of Codex is `xhigh` for the decisions and for a pass (`$codexCheckEffort`).
- The effort of Codex is `max` for an acceptance (`$codexAcceptanceEffort`).
- The entry of a check in `impl.json` holds the part of Codex in `codex`: the effort, and then the result.
- An entry without `codex` is of an earlier version. Only the subagent checked it.
- Codex gets the same task as the subagent, in `Review\<base>_Prompt_Codex.md`. It writes `Review\<base>_Codex.md`.
- `<base>` is `Check<n>`, `Pass<k>`, or `Acceptance<n>`.
- The findings of Codex have their own IDs: `DX<n>.<m>`, `X<k>.<n>`, and `AX<n>.<m>`.
- A phase moves when the subagent and Codex gave their results. Claude answers the findings of the two reviewers.

### Check by Codex

- The step tells Claude to start `Common/ImplCheck.ps1 -Folder <work>` in the background.
- `ImplCheck` makes a new named Codex session in the worktree, and runs `codex exec resume` in it.
- Then it calls `ImplStep result -Agent Codex -Preview`.
- When the step refuses the form of the file, the same session corrects it, 2 times at most.
- While `ImplCheck` runs, `Review\<base>_Codex.run` holds its process, the time of its start, and the session.
- From this file, `ImplStep` tells Claude whether Codex works. The step also records the session in `codex.session`.
- The messages of Codex go to `Review\<base>_Codex.log`.
- A run of Codex has a limit of 180 minutes.
- When Codex gives no result, the step tells Claude to start it again, and then to ask you.
- `ImplStep nocodex -Note` lets the check continue without Codex. Claude calls it only after your decision.

### Phases of an important implementation

`ImplStep.ps1` gives these phases:

1. `decisions`: Claude writes `Decisions.md` by `Prompts/Important decisions.md`, and calls `decided`.
2. `decisions-check`: an Opus subagent and Codex each write their own approach first, and then check the decisions. Then Claude calls `result`.
   - The prompt is `Review\Check<n>_Prompt.md`, from `Prompts/Important check.md`. The findings are `D<n>.<m>`.
3. `confirm`: Claude answers the findings, shows you the decisions, and waits. Then it calls `confirmed -Note`, or `recheck [-Model fable]` for one more check.
   - There are 3 checks at most.
4. `implement`: Claude sets checkpoints without a review.
5. `review`: in each pass, an Opus subagent and Codex review the changes (see below).
6. `acceptance`: a Fable subagent and Codex check the result by `Prompts/Important acceptance.md`.
   - The findings are `A<n>.<m>`, with the weights `[подход|стоит изменить|мелочь]` and the line «Видно в решениях».
7. `rework`: Claude fixes the findings, and brings you the decisions whose cost is outside the code.
   - Then it starts a pass over the changes since the acceptance. Without changes, it calls `ready`.
   - A finding `[подход]` gives a second acceptance.

When a result has another form, the same subagent must correct it (SendMessage). A new check costs much more.

### Review of an important implementation

- The subagent and Codex get `Prompts/Impl review.md`. `Get-DecisionsLine` gives the text of its line `{DECISIONS}`.
- A pass without `[блокер]` or `[важно]` of the two reviewers is clean.
- The passes repeat while important findings remain. From the 10th pass of the round, a pass that is not clean stops the round.
- Claude fixes the remaining findings without a new pass, and calls `ready`, after one of these passes:
  - A clean pass.
  - A pass whose blockers and important findings Claude rejected.
  - A pass after which the code did not change.

### Rounds and works that become important

- A new round of an important work asks whether it adds behavior. With yes, the round starts at `decisions`.
- `-Important` makes a work that continues important (`Enable-ImportantWork`). The value of `important.retro` is then one of these:
  - `finished`, after a finished round. The acceptance comes directly after `decided`.
  - `partial`, when an unfinished round has code.

### Works that become ordinary again

- The top pane of an important work has the line `Mode`. The line names `-Ordinary`.
- `-Ordinary` makes an important work that continues ordinary again (`Disable-ImportantWork`). An example is a start with `-Important` by mistake.
- `-Ordinary` does not change a new work, or a work that is not important.
- In an implementation, Codex gets its pane again, and the agents start new sessions. The Claude session has the rules of an important work.
- In `decisions`, `decisions-check`, and `confirm`, the round continues at `implement`. `Decisions.md` stays for the agents.
- In `review`, `acceptance`, and `rework`, `Impl` stops. Finish the round first, or give `-NewRound` with `-Ordinary`.
- In a design work, the sessions continue, and Claude checks the research.

### Important design work

- In a design work, `-Important` makes `researched` write `Review\ResearchCheck_Prompt.md`, from `Prompts/Design research check.md`.
- Claude gives this prompt to a Fable subagent, and does not do its own check.

### Cost of a round

- At the end, `Common/ImplUsage.ps1 -Folder` writes the tokens and the time of the round by model into `Usage.md`. The data comes from the Claude and Codex sessions of the work, and their subagents.
- For an important implementation, the data also comes from the Codex sessions of the checks (`codex.session`).
- `ImplUsage -Claude <IDs> -Codex <IDs> [-Since <time>]` measures other sessions, such as those of `AspectReview` or of `pr-review-fix-loop`.
- For Claude, it reads the transcript and its `subagents`.
- For Codex, it reads the rollout (`token_usage_record` rows), and the rollouts whose `parent_thread_id` names that rollout.

## Tests

### Scratch copy for Impl

Test `Impl` with a scratch copy of the scripts:

- Use stub `GetContext`, `GetPR`, and `Common/CodexSession.ps1` scripts.
- Replace `Get-TerminalProgram` in a wrapper script.
- Set `TMP`, `TEMP`, `CLAUDE_CONFIG_DIR`, and `CODEX_HOME` to scratch folders.
- Set `USERPROFILE` to an empty folder. Without an edi token, `Impl` keeps the number of the work item.
- Use a scratch repository as the worktree.
- Give the answers with redirected input, and the statement with `-Statement`.

For `Impl -Task`, also do these steps:

- Set global aliases in the wrapper script for `Open-PaveTaskSession`, `Close-GlowSession`, and `Read-WorkTask`.
- Use a stub `TakeTask.ps1`. The real `TakeTask` changes the task.
- Give the `Paths.json` of the copy a scratch `githubBase`, a scratch `worktreeBase`, and no baselines. `Get-WorkClones` lists the clones there, and `create` makes the worktree there.
- Give each scratch clone a local bare origin.

For other parts of `Impl`:

- For the tab of an important work, set a global alias for `Invoke-OwnTabCommand` in the wrapper script. Decode the `-EncodedCommand` of each pane.
- For a work with more repositories, use two scratch clones. Give `1,2` as the answer to the question of the repositories.
- You can test `Read-WorkTask`, `Get-CloneBranches`, and `Find-WorkCandidates` with real tasks. They only read ediProd and the clones.
- A test with real agents makes real sessions. Delete them.
- Do not start the tests from a command whose text contains a session ID of a test, such as `codex-stub`. `Get-OpenAgentSessions` reads the command lines of all processes, and `Impl` then stops with "Other panes run the sessions of this work".

### Steps and hooks

- Test `ImplStep.ps1` and `ImplHook.ps1` with a scratch repository and a scratch folder of a work.
- For `ImplStep.ps1` of a design work, use a scratch copy of `Common/ImplStep.ps1`, `Common/AgentState.ps1`, and `Prompts`. Use a scratch repository, and scratch folders of works of the two versions.
- For the steps of an important work, give the result of Codex with `result -Agent Codex`. For a Codex that works, write `Review\<base>_Codex.run` with a live process.
- Test `Common/ImplCheck.ps1` with a wrapper script that sets global aliases for `Invoke-CheckCodex` and `New-CheckSession`. The barrier stops these functions.
- Do not run `ImplCheck.ps1` without these aliases: it starts a real Codex session.

### Specifications

- Set global aliases for `Get-GitHubPullRequestInfo` and `Get-GitHubLogin`.
- Use a stub `GetPR.ps1` that accepts `-Since`.
- Use a stub GetContext that writes `context.json` with a PR in a repository of documents.
- `ImplStep.ps1` runs `ImplSpec.ps1` in a child process, which does not get the aliases. Thus give the scratch copy a stub `Common/ImplSpec.ps1`, and test `Update-SpecTracking` through `Impl`.

### Dispatcher

- Set global aliases in the wrapper script for `Invoke-DispatcherCodex`, `Get-WorkCatalog`, and `Get-WorkJobDetails`.
- The replacement of `Invoke-DispatcherCodex` copies a prepared answer to the file of its `-o` argument.
- A run with the real Codex only reads, but it costs a request. Give `-NoDispatcher` to the other tests.

### Repositories without a clone

`tests/WorkRepositories.Tests.ps1` tests these repositories:

- It loads `Select-WorkClone` and `Install-WorkClone` from the syntax tree of `Impl.ps1`.
- It first runs the real `Invoke-InvestigationClone`. The scratch settings of git give the links of GitHub to a bare repository of the test. They give the other links to a folder that does not exist.
- Then it replaces `Read-GitHubOwnerRepositories`, `Invoke-GitHubApi`, and `Invoke-InvestigationClone` with global aliases.
- It sets `LOCALAPPDATA` to a scratch folder.
- The barrier stops `Get-GitHubRepositories`, which reads the file of the user in `LOCALAPPDATA`. This test removes that alias.

### DesignJob

- Test `DesignJob.ps1` with a wrapper script that sets global aliases for `Invoke-EdiCli`, `Read-JobContext`, and `Get-GitHubPullRequestInfo`.
- Use a scratch folder of a work and a scratch `context.json`.
- Give `-WhatIf` to a run with the real edi CLI. Then it only reads.
