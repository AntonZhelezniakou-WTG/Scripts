# AspectReview, ReviewPR, FinishReview, and FinishAnswers

**`AspectReview`** opens a terminal tab in which Codex and Claude review the pull requests (PRs) of an ediProd task together.
`AspectReview -Help` describes the command, the tables of `~\ediProd.toml`, and the placeholders of the prompts.

## Pull requests under review

For an aspect review task:

- The PRs under review are those of the aspect reviews of the task.
- `GetAspectTaskPR -AllAspects -Format Json` finds them from the last DAT line of each aspect in the task notes.
- When the PRs of a record come from the submission, the row of the PRs in the top pane shows the `warning` of that record.
- The placeholder `{ASPECT_DATA}` gives the agents the files of the data of each aspect.
- `Format-AspectData` in `Common/AspectReviewPrompt.ps1` builds this text from `aspectReviews` of the request. The text has these parts:
  - The link and the target of the aspect review.
  - The first 30 files with their statuses in Crikey. The rows that are not accepted come first.
  - The source of the PRs when Crikey gave none.
- `AspectData.md` in the folder of the review has all files. `tests/AspectPrompt.Tests.ps1` tests this text.

With `-Code`, such as for a code review:

- `GetReviewTaskPR -Format Json` gives the PRs under review.
- The message gives its `otherPullRequests` for information.
- The PRs can come from an SH0 task that is not completed. The review then starts as usual, and the row of the PRs shows the `warning` of that record.

With `-PullRequest`, and an optional `-WorkItem`:

- The PRs that you give are under review, without a task.
- AspectReview reads their titles with `gh` (`Get-GitHubPullRequestInfo` in `Common/GitHub.ps1`).
- It reads the work item from ediProd (`Get-PaveWorkItem`).
- It does not run `TakeTask`.
- The sessions start with `Prompts/PR review.md`. In this template, the action of the result is only a review on GitHub.
- Without a job, the folder of the review is in `ediProd.WIs\PR-<repository>-<number>_<title>`.

For a task, AspectReview takes the task with `TakeTask -NoLogin`. A problem does not stop AspectReview: the row of the task shows the problem.

## Tab and panes

### Division of the tab

- `Common/AspectReviewPane.ps1` shows the top pane, and divides its tab with `Invoke-OwnTabCommand` and `split-pane`, or in Rex with `Split-RexTab`.
- With `-Here`, AspectReview divides the tab in which it runs. An example is the tab of a `[[command]]` table with `mode = "tab"`.
- Such a tab opens at once with the title and the color of the command. The search and the question run in it, and then it divides.
- The tab divides also while you are in another tab.
- A window that a program in a pane of Rex opened has no tab of its own. There, `-Here` opens a new tab.
- Without UI Automation, the pane waits until its tab has the focus. Then `wt` divides the active tab. [Common/TerminalTab.md](Common/TerminalTab.md) describes this wait.
- The focus events come in the input of the console. Before the division, only the question of AspectReview reads that input, up to the key of your answer.

### Top pane

- The pane shows the links of the task, of the aspect reviews (not with `-Code`), and of the PRs. Each link has its own row, in blue.
- The pane reads the mouse: a click opens a link without Ctrl. Shift selects text in the pane.
- For this, `Common/PaneLinks.ps1` turns on the mouse input of the console. It turns off quick edit and virtual terminal input.
- Windows Terminal then sends the clicks in the pane to the script.
- A click on a warning or on a difference shows its full text. `Read-PaneInput` gives the `Action` or the `Detail` of the part that you clicked.
- The row State tells whether each agent works or waits for you. It also gives the State of the exchange file of the agent.
- The data of the row State comes from `run.json` in the folder of the review (`Common/PaneState.ps1`).
- The pane rings the bell when an agent begins to wait for you.

### Title and color

- The title of the tab is the job and the kind of review, such as `WI01118777 — Transformation`.
- The kind comes from the `[[review]]` table of the repository in `~\ediProd.toml`, or else it is the aspect.
- With `-Code`, the kind is `Code review`. With `-Questions`, it is `Questions`.
- All panes keep this title (`--suppressApplicationTitle`).
- The tab is green for an aspect review, blue with `-Code` and `-PullRequest`, and teal with `-Questions`.
- Each pane gets this color with `--tabColor`. The `[tabColors]` table in `~\ediProd.toml` can give other colors.
- In Rex, the name of the tab shows its color ([Common/Rex.md](Common/Rex.md)). The rules below are for Windows Terminal.
- With `-Here`, `wt` can have opened the tab without a color. Thus the top pane also sets the color with OSC 4 (entry 264).
- The top pane writes the color again each second (`Set-PaneColor`). [Common/TerminalTab.md](Common/TerminalTab.md) gives the reason.
- The top pane of `Wait-AgentPaneLinks` (`Impl`, `Investigate`, `Issue`, `Patchback`) does the same with `Set-AgentTabColor` in `Common/AgentWork.ps1`.

### Panes of the agents

- Below the top pane, the left pane starts a new Codex session, and the right pane starts a new Claude session.
- The agents start in the local clone of the repository of the first PR (`Get-RepositoryFolder` in `common.ps1`), or else in the current folder.
- Each agent pane waits for its start file. `Common/AspectReviewPrompt.ps1`, the prompt builder, writes the prompt into that file.
- When the builder fails, the start file is empty.
- Each session gets the title of the tab as its name. Claude gets the name with `-n`.
- `codex` has no option for a name. Thus the prompt builder starts the named session, or its fork, with `Common/CodexSession.ps1`.
- `CodexSession.ps1` sends `thread/start` or `thread/fork`, and then `thread/name/set`, to `codex app-server` over stdio.
- The builder writes the session into `<start file>.session` before it writes the prompt. The left pane then runs `codex resume <session>`.
- Without that session, the pane starts `codex` without a name.
- Do not type `/rename` into the pane. Codex keeps a slash command in the input box until its MCP servers run, which can take more than a minute.
- The pane runs Codex with the model `gpt-6.3-astra` and the reasoning effort `xhigh` (`$codexAgentOptions` in `common.ps1`). It does not use the defaults of the Codex settings.

## Prompts and the folder of the review

### Prompts

- The first message of each session comes from `Prompts/Aspect review.md`, `Prompts/Code review.md`, or `Prompts/PR review.md`.
- The message first tells the agents to load the WTG knowledge, and the knowledge of the local clones for the changes.
- At its end, the message tells the agents to propose the action of the result:
  - Passed, with the approval of the PRs on GitHub.
  - An iteration, with the comments in a review of comments. This action does not request changes on GitHub.
  - A question to the developer.
- A review of PRs without a task requests changes on GitHub in place of the iteration.
- The agents do the action with the skills of `CompleteReview` and `AddQuestionTask`, only after you confirm it.
- The placeholder `{TASK}` gives the agents the link of the review task.

### Prompt builder

- `Common/AspectReviewPrompt.ps1` builds the message in the background, and the panes wait for it.
- The builder gets the context of the job from `GetContext`.
- It gets the other PRs of the task, for information, from `GetReviewTaskPR`. With `-Code`, AspectReview gives them to the builder.
- It saves a copy of each PR under review with `GetPR -Job`, and gives the folder of the copy to the agents.

### Folder of the review

- Each review gets the folder `Review\<time>_<kind>` in the folder of the job. It holds `run.json`, the prompts, and the exchange files `Comm_Codex.md` and `Comm_Claude.md`.
- The agents exchange their results by the protocol of the WTG knowledge (`.knowledge\.agents\review-exchange.md`). The prompt tells them to use this folder for that protocol.
- One pair of exchange files is for all PRs of the review.
- Claude gets its session ID from AspectReview (`--session-id`). Each prompt gives the two session IDs.
- `run.json` (schema 2) holds the kinds, the round, the earlier review, and the sessions with their start (new, fork, or resume).
- At the start, the agents read `Review\Knowledge_Codex.md` and `Review\Knowledge_Claude.md`.
- At the end, each agent writes its own knowledge file again for the next review of the job.
- No script deletes `Review\`.

## Earlier and repeated reviews

### Search for the earlier review

AspectReview looks in `Review\` for the newest review of the same kind. With `-Code`, the type of the task must also be the same.
The review must have one of these:

- The same task.
- Another task of the same type in the same workflow, such as the gate of an iteration. `GetReviewTaskPR -Format Json` gives `workflow` and `type`.
- A PR of this review.

AspectReview then asks whether to continue that review. `-Continue` and `-Fresh` answer without the question.

### Another tab with the same task

- With `-Continue`, AspectReview stops while another tab of AspectReview has the same task (`Assert-NoReviewTab`).
- That tab can still prepare its review, without `run.json`. It can also keep a finished review open for its result and its buttons.
- Each review of a task keeps `aspect-review-task-<task>.lock` in the temp folder open until AspectReview ends (`Close-TaskLocks`).
- With `-Here`, AspectReview ends when its tab closes.
- Without `-Here`, AspectReview ends after it opens the tab. Thus the check also reads the state of the run of that tab for `rboard`.
- Without agents, such as without a PR, AspectReview closes the lock at once.
- The clean-up of the temp files removes these lock files, and the lock files of `-Questions`, only 30 days after their last run.

### Another tab with the sessions of the earlier review

- With `-Continue`, AspectReview also looks for another tab that runs the sessions of the earlier review.
- For an unfinished review of the same task, it stops at any heads.
- For a finished review of the same task, it stops only at the same heads.
- With `-PullRequest`, these rules apply to an earlier review without a task that has one of these PRs.
- For an unfinished review of another task, AspectReview only shows a notice.
- These checks read only the newest related earlier review (`Find-EarlierReview`).

### Continuation and rounds

- An unfinished review of the same task continues in its folder and its sessions, with `Prompts/Continue review.md`. The heads must be the same, and no other tab can run its sessions.
- Else the review is a repeated review in a new folder: round 2, 3, and so on.
- In a repeated review, each agent continues in a fork of its earlier session, with `Prompts/Repeat review.md`.
- The fork of Claude comes from `claude --resume <id> --fork-session --session-id <new>`. The fork of Codex comes from `CodexSession.ps1 -ForkFrom`.
- `GetPR -Since` saves the changes since the earlier heads.
- An agent without its earlier session starts a new session with its usual template. The line `{REPEAT}` of the template gets the section `## Повторное ревью` of `Prompts/Repeat review.md`.
- When a fork fails, the agent gets a new session with the whole template.

## Deep review

- With `-Deep`, the review is a deep review. Claude then runs with the model `fable` and the effort `xhigh`, not with the defaults of its settings (`$deepReviewClaudeOptions` in `common.ps1`).
- Codex runs as in each review.
- The title of the tab and the names of the sessions end with `(deep)`, and `run.json` has `deep`.
- A deep review that continues in its sessions stays deep without `-Deep`.
- `-Deep` makes a review that continues in its sessions deep.
- A repeated review is deep only with `-Deep`.
- You cannot use `-Deep` with `-Questions`.
- `ReviewPR -Deep` starts a deep review of PRs without a task.

## Result and FinishReview

`FinishReview` publishes the comments of the result of a review, and completes the review with the action that you select in the top pane.
`Get-Help FinishReview.ps1 -Detailed` gives its arguments and exit codes.

### Result files

- At the end of the review, each agent writes its result into `Result_<agent>.json` in the folder of the review.
- The agent checks this file with `FinishReview <folder> -Agent <agent> -Check`.
- `Common/ReviewResult.ps1` gives the form of the file: the outcome, the reviewed heads, and the comments.
- Each comment has its path, its line of the diff, its weight, and its English text.
- `Common/ReviewResult.ps1` also checks the file against the copy of `GetPR`.

### Buttons of the top pane

The pane shows the two results, or one verdict when they agree. The row Action has these buttons and boxes, each with its key:

| Key | Button or box |
| --- | --- |
| A | Approve |
| I | Iteration |
| Q | Question |
| M | Asks the author to resolve the conflicts |
| K | Also makes the change of the knowledge |
| N | Also adds a QUE task after the review |
| T | Takes your text |
| E | Opens the result file |
| C, L | Selects the result of Codex or of Claude |

- The button of the outcome (A, I, or Q) is green.
- C and L come first in the row in these conditions:
  - The results differ, also only in the words of their comments at the same places.
  - You selected a result before.
  - The selected result got a problem.
- A different number of comments at one place is a difference of the results.
- When the results agree, the pane selects the result of Codex by default.
- When only the words differ, the row Result shows "texts differ: C or L". The plan of `FinishReview` and of `FinishAnswers` tells it too.
- A click on that text opens `Texts.md` in the folder of the review. It has the two texts of each place where they differ (`Compare-ReviewTexts`, `Write-ReviewTexts`).

### Start of an action

- A click or a key starts `FinishReview`.
- A key acts only when it comes alone: with a quiet time before and after it, and without Ctrl or Alt. Thus a text that went to the pane does nothing.
- One run at a time is possible for a review (`Finish.lock`). `Finish.fork.lock` also stops another run while the copy of the Codex session runs.

`FinishReview` opens in a pane of the same tab, directly below the top pane:

- `Open-FinishPane` opens this pane with `Open-TerminalFinishPane` of `Common/TerminalTab.ps1`. `TriagePane.ps1` uses that function too.
- The `wt` commands are `move-focus down`, `move-focus left`, `split-pane -H -s 0.4`, and `swap-pane up`.
- The pane thus gets 60% of the column of Codex. `wt` cannot change the size of an existing pane.
- In Rex, `Open-RexFinishPane` gives the pane the same place ([Common/Rex.md](Common/Rex.md)).
- In Windows Terminal, the pane uses a PowerShell profile whose `closeOnExit` closes the pane after its end. The default profile of the user keeps a pane open.
- `Get-TerminalClosingProfile` in `Common/TerminalTab.ps1` finds this profile in the settings of Windows Terminal.

`FinishReview` opens in a new tab (`Open-TerminalFinishTab`) in these conditions:

- Windows Terminal has no such profile. Rex needs none.
- The tab has less than 14 rows below the top pane, or less than 20 rows in Rex.
- `wt` or `rex` fails.
- An earlier action did not start in its pane. The top pane checks this after 12 seconds, because `wt` exits with 0 also when Windows Terminal does not divide the tab.

### Wait before the action

- `FinishReview` shows its plan. A failure of the plan stops it.
- With `-Auto`, the action starts by itself 5 seconds after the plan. `Wait-AgentStart` in `Common/AgentWork.ps1` counts down.
- Enter starts the action at once.
- Esc or N in the pane of the action cancels it before a change, also while `FinishReview` builds the plan.
- Esc or the button Esc Cancel of the top pane cancels it too. The top pane writes the token of the start (`-CancelToken`) into `Finish.cancel`.
- You can press Esc in the top pane again and again until the wait ends.
- `FinishReview` writes the end of its wait into `Finish.start`: started, canceled, asks, or ended. The top pane shows it.
- With `-Auto`, `FinishReview` asks when the action is not the action that the result proposes. A run without a console stops.
- Without `-Auto`, `FinishReview` always asks.
- With redirected input, `FinishReview` needs `-Yes`. An agent gives it after you confirm the plan of `-WhatIf`.

### Publication and completion

- `FinishReview` publishes the comments of each PR in one GitHub review at the reviewed head.
- It does not publish a comment again that it published at that head before.
- The plan checks that each PR with comments is open, and that your account has no pending review of it.
- `FinishReview` stops when a PR changed after the review. It checks this again before the action, and before an approval or a request of changes.
- Then it runs `CompleteReview` (with `-NoAspect` for a code review) or `AddQuestionTask`.
- A review without a task gets only the GitHub review.
- `FinishReview` records the action in `Finish.json`, and the top pane shows it.

### Pane after the action

- With `-Pause`, the pane of the action stays open with the result until you press a key. Thus you see which review is finished.
- The pane closes at once only when nothing changed: after the answer no, after a cancel, or after an empty text of T.
- `Finish.lock` ends with the action, before the wait for the key. Thus the top pane shows the result at once.
- `FinishReview` holds `Finish.pane.lock` from its start to its end. While it holds this lock, the top pane does these things (`Test-ReviewPaneOpen`):
  - It grays its buttons.
  - It adds "its pane waits for a key" to the row Result.
  - It refuses another action, which would divide that pane.
- The check after 12 seconds accepts `Finish.pane.lock` too.
- The end of the pane removes its notices from the top pane.
- Before the wait for the key, `FinishReview` drops the earlier keys, such as the Enter after the answer y.

### Action with K, N, or T

- `FinishReview` first checks the plan of the standard part.
- Then a copy of the Codex session of the review does the action (`codex exec fork --ephemeral` in `agentFolder` of `run.json`).
- The copy runs `FinishReview -Yes`, and does the extras. `FINISH_REVIEW_FORK` marks the record of that run.
- When the standard part fails or does not run, the action fails.

## Questions and FinishAnswers

### Run of -Questions

- With `-Questions`, the agents prepare the answers to the questions of a task, in place of a review. An example is a Question task (QUE) of `AddQuestionTask`.
- The PRs are those of `-Code`.
- The prompt builder reads the notes of the task (`Read-PaveTaskNotes`), and saves their text in `Questions.md` in the folder of the run.
- It gives this text with its links to `Prompts/Answer questions.md`.
- When the notes have no text, the agents look for the questions in the threads and the review texts of the PRs.
- A QUE task without a PR also gets the agents. They start in the current folder, and answer in the notes.
- The agents show each question in Russian, with the answer in Russian and in English.

### Answer files

- Each agent writes `Answers_<agent>.json`. `FinishAnswers <folder> -Agent <agent> -Check` checks this file.
- `Common/AnswerResult.ps1` gives its form. Each answer has `question`, `questionRu`, `answerRu`, the English `body`, and the `source`.
- The `source` is one of these:
  - `thread`, with `pullRequest` and `thread`.
  - `comment`, with `pullRequest`.
  - `notes`.

### Buttons of the answers

The top pane shows the row Answers and these buttons of `FinishAnswers`:

| Key | Button |
| --- | --- |
| P | Publishes the answers, and completes the task with 14 minutes |
| O | Only publishes the answers |
| D | Only completes the task |
| E | Opens the answer file |
| C, L | Selects the answers of Codex or of Claude |

- C and L are there when the agents answer different places or use different words. For different words, the row also shows "texts differ: C or L".

### FinishAnswers

`FinishAnswers` opens in the pane below the top pane as `FinishReview` does (`Script` and `Action` of the step).
It shows its plan, and starts by itself after 5 seconds. Esc cancels it.
Then it does these steps:

1. It replies in each thread with `ReplyPR -Once`, and does not resolve the thread.
2. It posts one comment on each PR. The comment has each quoted question before its answer, with the mentions in code. `FinishAnswers` does not post it when your account has a comment with the same text.
3. It adds the links of the published answers to the end of the notes of the QUE task, once (`Add-PaveTaskNotes`). It also adds the questions of the source `notes`.
4. It completes the task (`Complete-PaveTask`). A closed task needs no more.
5. It records the action in `Finish.json`.

A plan of `-WhatIf` takes no `Finish.lock`, and leaves no record.

### Continuation of -Questions

- Only an unfinished run of the same task at the same heads continues, with `Prompts/Continue questions.md`. Another run of `-Questions` starts new.
- AspectReview stops while another tab answers the same task, because two runs would publish two sets of answers. `-Fresh` starts anyway.
- One of these shows such a tab:
  - The lock file `aspect-review-questions-<task>.lock` in the temp folder. AspectReview keeps it open until it ends, with `-Here` until its tab closes.
  - The run files of `rboard`.
  - The sessions of an unfinished run.

## ReviewPR

- **`ReviewPR`** starts `AspectReview -PullRequest`. It asks for the PRs and the work item when you do not give them.
- It proposes the job number in the titles or the branches of the PRs (`Find-JobNumber`), and checks the work item in ediProd.
- A `[[command]]` table for WI can start it from the menus of `board` and `GetWIs` (`ReviewPR -Help`).

## Third review of Gemini

### Conditions and start

- Gemini makes a third review when all these conditions are true:
  - The review is a new review of the two agents, without `-Questions`.
  - agy (the Antigravity CLI) is installed.
  - The role `review` of Gemini is on.
- `Common/AgentQuota.ps1` gives the roles and the quotas of Gemini, Codex, and Claude. The settings of `Configuration/Agents.json` replace its defaults.
- The prompt builder writes `Prompt_Gemini.md` (from `Prompts/Gemini review.md`) and `Gemini.json` (queued). Then it starts `Common/GeminiReview.ps1` in a hidden window.

### Run

- `Common/GeminiReview.ps1` calls `Invoke-GeminiRun` of `Common/Gemini.ps1`.
- Gemini runs only while the two windows of its quota keep the parts of the role. Else the run is skipped, without a question.
- The run uses one of `maxRuns` slots (named mutexes).
- The session of agy can only read files. It runs as the agent `scripts-reader`, whose only tools are `read_file` and `finish`.
- `Save-GeminiReader` writes this agent into `%LOCALAPPDATA%\Scripts\Gemini\Reader`, and `--add-dir` gives this folder to agy.
- The settings of the session allow `read_file(/)`, and deny writes, commands, URLs, and MCP servers.
- Do not use `toolPermission` strict: agy then refuses each read of a run without a person, also with an allow rule.
- agy has no rule that denies `search_web`. Only the list of tools of the agent keeps the session from the web.
- The answer has the form of `Prompts/Gemini review.schema.json`. After a refused tool, the session gets one more turn.
- The script logs each run to `%LOCALAPPDATA%\Scripts\Gemini\runs.jsonl`, and deletes the conversation.
- It writes `Result_Gemini.json` in the form of `ReviewResult.ps1`, with the IDs `G1`, `G2`, and so on. Then it sets `Gemini.json` to done, failed, or skipped.

### Findings

- The section `{THIRD}` of the prompt tells the agents to check each finding of Gemini after their own results.
- The result files of the agents name the findings in the field `gemini` (`accepted` and `rejected`).
- When Gemini is done, `FinishReview -Check` checks this field (`Test-ReviewThirdAnswer`).
- An action of the pane never waits for Gemini.
- The row Gemini of the top pane shows the state and the findings of Gemini. It also shows how many findings each agent took, and which findings the selected result did not take.
- `Common/GeminiStats.ps1` gives the totals of the runs and of the findings that the agents took.

### Quota of Claude

- The quota of Claude comes from the newest of the files `%LOCALAPPDATA%\Scripts\Quota\claude-statusline-<session>.json`.
- `~\.claude\statusline.sh` writes such a file when the `rate_limits` of its input change.

## Tests

### All tests of AspectReview

- Give `-NoLogin`, and `-ConfigFile` with a scratch file.
- Set `TMP` and `TEMP` to a scratch folder. AspectReview makes the folders of the job and of the review there.
- Use stub `GetAspectTaskPR`, `GetReviewTaskPR`, and `TakeTask` scripts in a scratch scripts root. The real `TakeTask` changes the task.
- With `-PullRequest`, AspectReview reads GitHub with `gh` and the work item from ediProd, and changes nothing.
- When `USERPROFILE` is an empty folder, AspectReview has no edi token, and shows the problem.

### Tab and panes

- Replace `Get-TerminalProgram` with a function that gives a script. That script records the arguments of `wt`. The pane gets the script in `terminal` of its data file.
- Test `-Here` in a hidden console (`Start-Process -WindowStyle Hidden`) with this replacement. Then stop its process tree, because the top pane runs until its tab closes.
- UI Automation finds no tab of that console. Thus the pane uses its way without UI Automation after 5 seconds. That console has no focus events, so the pane divides at once.
- For a test of the wait for the focus, write focus events into the console with `WriteConsoleInput`.
- Test `Invoke-OwnTabCommand` with a fake desktop (`tests/TerminalTab.Tests.ps1`). Give a recording script as `-Terminal`, and use stubs for these functions:
  - `Get-TerminalTabs`
  - `Get-ForegroundWindowHandle` and `Set-ForegroundWindowHandle`
  - `Wait-WindowActive` and `Test-WindowShown`
  - `Get-InputIdleMilliseconds`
  - `Set-TerminalTabTitle`
- Test a click on the top pane in a `conhost.exe` window. Another process writes the mouse events into that console with `WriteConsoleInput`.
- In that test, a copy of the pane writes the links that it opens to a file, not to the browser.

### Real tab

- Ask the user before a test with a real tab. Such a tab takes the focus, and no script can close it.
- `wt` has no command to close a pane, and the profiles of the user keep a pane after its process ends (`closeOnExit`).
- To test `Invoke-OwnTabCommand` in a real tab, do these steps:
  1. Open a tab with stub scripts.
  2. Go back with `wt -w 0 focus-tab -t <your tab>`.
  3. Check with UI Automation that your tab stays selected with one pane. The `TermControl` elements of the selected tab are its panes.
  4. Check that the other tab has its panes.

### ReviewPR and the prompt builder

- Test the questions of `ReviewPR` with its functions and a scripted `Read-AgentAnswer`.
- Test the runs of `ReviewPR` with a stub `AspectReview.ps1` and redirected input. `ReviewPR` then asks nothing.
- Test the builder with stub `GetReviewTaskPR`, `GetContext`, and `GetPR` scripts in a scratch scripts root.
- Test the builder of `-Questions` with stub notes (`tests/AnswerPrompt.Tests.ps1`).

### Sessions of the agents

- A test that starts agents makes real sessions. Delete these sessions after the test:
  - Delete a Codex session with `codex delete --force <id>`. Also delete its subthreads, such as `Guardian review`.
  - Delete the file of a Claude session. Claude saves the file when the session gets a message.
- A test that sends a prompt to real agents must use a harmless scratch template. The templates in `Prompts/` tell the agents to resolve threads in the real PR.
- Test `Common/CodexSession.ps1` with a fake `codex.cmd` first on `PATH`, which answers JSON-RPC over stdio. The real `codex` makes a real session.
- Test the continuation of an earlier review with earlier `run.json` files in the scratch folder of the job. Put the files of the sessions into a scratch `CLAUDE_CONFIG_DIR` and `CODEX_HOME`. A fork of a real session makes a real session.

### Plan of the sessions

`tests/AspectReview.Tests.ps1` tests the plan of the sessions without a tab:

- A wrapper script loads the barrier first.
- Global aliases in that script replace `Get-GitHubPullRequestInfo`, `Get-TerminalProgram`, `Get-OpenAgentSessions`, and `New-PaneArguments`.
- The replacement of `New-PaneArguments` stops `AspectReview` after the plan. Read the plan in the request file of the prompt builder.
- The cases of a task use stub `GetReviewTaskPR.ps1` and `TakeTask.ps1` in the scratch copy.
- To simulate another tab of the same task, hold a lock file of the task in the test.
- The state of a run for `rboard`, with the `$PID` of the test in the scratch `RBOARD_RUNS`, also simulates such a tab.

### FinishReview and FinishAnswers

- These scripts change GitHub and ediProd. Test them with a scratch copy of the scripts, and a wrapper script with the barrier of `tests/` and global aliases.
- For `FinishReview` (`tests/FinishReview.Tests.ps1`):
  - Set aliases for `Invoke-GitHubApi`, `Get-GitHubLogin`, `Get-GitHubPullRequestInfo`, and `Invoke-ReviewFork`.
  - Use stub `CompleteReview.ps1` and `AddQuestionTask.ps1`.
- For `FinishAnswers` (`tests/FinishAnswers.Tests.ps1`):
  - Set aliases for `Invoke-GitHubApi` and `Get-GitHubLogin`.
  - Set aliases for `Open-PaveTaskSession`, `Close-GlowSession`, `Get-PaveReviewTask`, `Invoke-Glow`, and `Invoke-PaveChange`.
  - Use a stub `ReplyPR.ps1`.

### Gemini

- In tests, the barrier replaces `Invoke-AgyProcess` and `Invoke-CodexRateLimitsRead`.
- A copy of the scripts stops `Common/GeminiReview.ps1`.
- A test that runs Gemini code sets `LOCALAPPDATA` to a scratch folder.
