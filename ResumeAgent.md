# ResumeAgent

**`ResumeAgent`** continues the last session of Claude or Codex in the workflow of an ediProd task, and waits for your instructions.
`ResumeAgent -Task <task> -Agent Claude|Codex` runs in the tab of a `[[command]]` table with `mode = "tab"` and `tabColor = "impl"`. Examples are the commands "Resume Claude" and "Resume Codex".
`ResumeAgent -Help` describes the command.

## Records and the newest session

### Records of the workflow

`ResumeAgent` reads the task with `Read-WorkTask`. Its `Tasks` give the keys of the tasks of the workflow.
Then `ResumeAgent` finds the records of the workflow in the folder of the job (`Find-JobFolder`):

| Kind | Record |
| --- | --- |
| Impl | `Impl\*\impl.json` |
| Review | `Review\*\run.json`, or the `Session:` header of `Comm_<agent>.md` |
| Investigation | `Investigation\*\investigation.json` |
| UAT | `UAT\*\uat.json` |
| Patchback | `Patchback\*\patchback.json` |
| Issue | `.issue.json`, in the folder of the job in the issue workspace of `Issue` |

- The headers of the `.Comm_*.md` files of an issue also give sessions (`Get-ExchangeSessions`).
- A record belongs to the workflow by the key of the workflow, or by the key of a task of the workflow.
- When an investigation has `handedTo` with its `impl.json`, a work of Impl continued its sessions. The sessions then belong to the record of that work.
- A Codex session of a work of Impl or of an investigation counts only with `.seen-Codex`.

Two kinds of records belong to the whole job:

- An issue without a triage task of the workflow.
- An investigation of another workflow with `coverage = "job"`.

They count only when no record of the workflow has a session of the agent.

### Selection of the session

- The newest session is the one whose session file changed last (`Find-ClaudeSessionFile`, `Find-CodexSessionFile`).
- A session of two records counts once, in the record whose state changed last.
- `-Kind` uses only the records of one kind.
- `-WhatIf` shows the sessions, the command, and the checks, and changes nothing.

## Checks of open sessions

`ResumeAgent` stops in these conditions:

- `Get-OpenAgentSessions` finds the session. When the lock of another ResumeAgent is the reason, the message tells it.
- Another run keeps the lock file `resumeagent-session-<id>.lock` in the temp folder.
- The command of the record prepares or runs the session.

### Lock of the session

- A run keeps the lock file of the session until its top pane ends, also after Ctrl+C.
- `Get-OpenAgentSessions` of the other commands counts this lock as an open session. With `-OwnLock`, it does not count the lock of this run.
- Another command can hold the lock for a moment (`Test-ResumeAgentLock`). Thus `ResumeAgent` tries the exclusive open three times.

### Command of the record

One of these shows that the command of the record prepares or runs the session:

- The lock file of a task of the record or of the workflow: `impl-task-<key>.lock`, `investigate-task-<key>.lock`, `uatdoc-task-<key>.lock`, `aspect-review-task-<key>.lock`, or `aspect-review-questions-<key>.lock`.
- A run state of `Get-LiveRunStates` with the folder of the record.
- A live run mark of `Patchback` for the patch in its release worktree (`Read-PatchbackRunMark`, `Test-PatchbackRunAlive`).

These rules apply to the checks:

- For an investigation, `ResumeAgent` also checks `impl-task-<key>.lock`, because Impl continues its sessions.
- The lock of each task of the workflow counts. Thus an `AspectReview` of another task of the workflow also stops a review.
- Do not use `Get-ReleaseWorktreeUser` for the run mark. It would count the lock of this run as a process of the session.
- `Issue`, and `Impl` without `-Task`, keep no lock before their agents start. `ResumeAgent` cannot see them then.
- `ResumeAgent` does the checks again before the agent starts. When a check fails then, `Stop-AgentPanes` stops its pane.

## Start of the agent

### Preparation

After the checks, `ResumeAgent` does these steps:

1. It writes the hooks of Claude again (`Write-ClaudeHookSettings`).
2. It starts `GetContext`.
3. It divides the tab with `Split-AgentTab`. The agent is alone below the links, with the color `$tabColors.Impl`.
4. It runs `GetPR <url> -Job <job>` for each PR, one at a time.
5. It gives the agent its message.

The PRs of step 4 come from these sources:

- The record.
- The worktrees of a work of Impl that have no PR in `impl.json` (`Get-BranchPullRequest` in `Common/Works.ps1`).
- The task.

All waits end within 12 minutes, because the agent pane waits 15 minutes for its message.
`ResumeAgent` does not run `TakeTask`.
The state of the run for `rboard` has the command `ResumeAgent`.

### Message of the agent

The message comes from `Prompts/Resume agent.md`. It has these parts:

- The folder of the record, and the folder of the work.
- The heads of a work of Impl that changed after `.head-Claude`. A design work does not get this part.
- The new context.
- The new comments of each PR.
- The file with the path of the session file of the partner, the other agent of the record.
- The request to tell what changed, and to wait.
- For Claude with hooks (`{HOOKS}`), the request not to act on what a hook brings.

The new comments come from `pr.json`:

- They are the comments after the last change of the session file.
- When the earlier copy in `GitHub.PRs` of the job is older than that change, they are the comments after `createdAt` of that copy.
- `ResumeAgent` reads this time before `GetContext` copies the PRs again.
- They include the comments of the threads and of the conversation, and the reviews with a text or a decision. Pending reviews do not count.

The partner has its own file:

- `.resume-partner-<agent>.txt` in the folder of the record has the path of the session file of the partner.
- The agent reads that session file only when you ask.
- Do not put the session ID of the partner on the command line of the agent. The other commands would then count that session as open.

### Marks for the next Impl

- `ResumeAgent` writes the reason of `Get-StaleSessionReason` to `.stale-Codex` before Claude starts, when all these conditions are true:
  - The agent is Claude of a work of Impl, and the sessions of the work are out of date.
  - The work has a Codex session that got its first message (`.seen-Codex`).
  - The work is not an important implementation, in which Claude works alone.
- The next `Impl` then starts a new Codex session.
- For Claude of a work of Impl or of an investigation, the message is also in `.start-Claude.md` of the record. Thus the hooks do not keep it in `UserPrompts.md`.

### Options of the command

The command keeps the options of the record:

| Record | Options |
| --- | --- |
| Work of Impl | `--add-dir` for the other worktrees, and `--settings` with `claude-settings.json` |
| Important implementation of Impl | Also `--model $importantModel` (`Common/Works.ps1`) |
| Deep review of `AspectReview` (`deep` of `run.json`) | `--model $deepReviewClaudeModel --effort $deepReviewClaudeEffort` (`common.ps1`) |
| `Investigate` | `--chrome` and `--settings` |
| `Issue` | `--chrome` |
| `Patchback` | `--model $patchbackClaudeModel --effort $patchbackClaudeEffort` (`Common/Patchback.ps1`) |
| Each Codex session | `codex resume` with `$codexAgentOptions`, `--add-dir`, and `-C <folder>` |

### Folder of the agent

The agent starts in the folder of its session. In these conditions, it starts in the folder of the record, and the message tells the agent about it:

- The folder of the session does not exist.
- The folder is the release worktree of a manual patch that is finished. `Get-ReleaseWorktreeUser` does not count such a patch.
- The release worktree is not on the branch of the patch.
- Another patch uses the release worktree.
