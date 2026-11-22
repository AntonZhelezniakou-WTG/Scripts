# GetPR

`GetPR` saves a local copy of a GitHub pull request (PR) to a folder, for a review.
The folder holds the diff of the PR, its changed files at the head, its review threads with their lines, its conversation, and its data.
Agents and scripts use the folder as the input of a review. Then they do not read the PR from GitHub themselves.

The command only reads GitHub. It does not change the PR.
It can fetch two commits into the local clone of the repository: see [Sources](#sources).
With `-Since`, the copy also holds the changes since an earlier head of the PR, such as the head of an earlier review: see [Changes since an earlier head](#changes-since-an-earlier-head).

## Requirements

- PowerShell 7.5 or later.
- The GitHub CLI (`gh`) on `PATH`, with a sign-in that can read the repository. Use `gh auth status` to check it.
- `git` on `PATH` for a local clone. Without `git`, the diff and the files come from GitHub.
- These files in the scripts folder: `GetPR.ps1`, `GetPR.cmd`, and `Common\common.ps1` and the files that it loads.

## Syntax

```text
GetPR <PullRequest> [-Job <job>] [-Since <commit>] [-NoFetch] [-Strict]
GetPR -Help
```

## Arguments

| Argument | Description |
| --- | --- |
| `PullRequest` | The PR: its link, for example `https://github.com/owner/repo/pull/123`, or `owner/repo#123`, or its number. A link can continue after the number, for example with `/files`. A number, also as `#123`, is a PR of the repository of the remote `origin` of the current folder. This argument is positional. |
| `-Job` | The ediProd job of the PR, such as `WI01118777`: a work item, an incident (`CS`), or a project (`PRJ`). The copy goes into the folder of the job. See [Folder](#folder). |
| `-Since` | An earlier head of the PR: the SHA of the commit, 7 to 40 hex digits. The copy then also gets `since\` and the section `## Changes since` of PR.md. A short SHA works only when the clone or GitHub has the commit: the command fetches only a full SHA. |
| `-NoFetch` | Do not fetch the commits of the PR into the local clone. When the clone does not have them, the diff and the files come from GitHub. |
| `-Strict` | When the folder has problems, exit with code 2. The command writes the path before it exits. |
| `-Help`, `-h` | Show the help of the command on standard output. The command then exits with code 0 and writes no folder. |

## Output

- Standard output gets one line: the full path of the folder.
- Standard error gets the progress and the warnings. Each warning starts with `Warning:`.
- An error of the command goes to standard error as `GetPR: <message>`.
- The progress is gray and the warnings are yellow.
  The command does not use colors when standard error goes to a file or a program, or when the environment variable `NO_COLOR` has a value.

## Exit codes

| Code | Meaning | Path on standard output |
| --- | --- | --- |
| 0 | The command wrote the folder. Without `-Strict`, the folder can have problems. | Yes |
| 1 | The command did not write the folder. The folder of an earlier run stays as it was. | No |
| 2 | Only with `-Strict`: the command wrote the folder, and the folder has problems. | Yes |
| 130 | Ctrl+C stopped the command. | No |

A problem is a part that the command could not read, for example the diff of one file.
PR.md and the `problems` list of [pr.json](#prjson) show each problem.

## Folder

The folder is `%TMP%\GitHub.PRs\<owner>\<repository>\<number>`, with the names of the owner and the repository as GitHub gives them.
With `-Job`, the folder is `GitHub.PRs\<repository>\<number>` in the folder of the job, `%TMP%\ediProd.WIs\<job>`.
The command finds the folder of the job by the number, as `GetContext` does. A new folder of the job gets the words of the PR title after the job number, 40 characters at most.
If `TMP` is not set, the command uses `%TEMP%`.

```text
<number>\
  PR.md              The PR: fields, description, the table of the changed files, commits, and problems
  Threads.md         The review threads, with their lines and comments
  Conversation.md    The comments of the PR and the texts of the reviews
  pr.json            The same data for scripts, with the IDs of the threads and comments
  diff\
    PR.diff          The diff of the PR
    <n>-<name>.diff  The diff of one file
  head\
    <n>-<name>       The file at the head of the PR
  since\             Only with -Since
    Since.diff       The changes since the earlier head
    <n>-<name>.diff  The changes of one file since the earlier head
```

`<n>` is the number of the file in the table of PR.md, with at least 3 digits, for example `007`.
`<name>` is the name of the file without its folders.
In `<name>`, a white space character and a character that a Windows file name cannot contain become `_`. `%` and `#` also become `_`.
A name longer than 80 characters loses characters before its extension.
The short names keep the paths below the Windows limit of 260 characters.

A deleted file and a binary file have no head file.
The command writes the head files and the diffs with their bytes from git or GitHub.
It writes the Markdown files and `pr.json` with UTF-8 without a byte order mark, and line feed (LF) line ends.

### PR.md

1. The heading `# <owner>/<repository>#<number>: <title>`.
2. A list of fields: the link, the state and the author, the branches, the commits of the head, the base, and the merge base, the size, the labels, the linked issues, the mergeable state, the reviews, the checks of the head, the counts of the threads and comments, and the source of the diff.
   The reviews give the state of each reviewer as GitHub shows it: the last approval, change request, or dismissal, or else a comment. Then the requested reviewers follow.
3. `## Description`: the description of the PR. Its headings move down two levels, to level 6 at most.
4. `## Files`: a table with the number, the change, the path, the added and removed lines, the open threads, and the links to the diff and the head file.
   The change is `A` (added), `D` (deleted), `M` (modified), `R` (renamed), `C` (copied), or `T` (another type, for example a link).
   With `-Since` and a diff since the earlier head, the column `Since` links the changes of each file since that head.
5. `## Changes since <commit>`: only with `-Since`. See [Changes since an earlier head](#changes-since-an-earlier-head).
6. `## Commits`: the commits of the PR, the oldest first, with the first line of the message.
7. `## Problems`: only when the folder has problems.

### Threads.md

The file has two parts: `## Open threads` and `## Resolved threads`.
In each part, the threads are by file, in the order of the table of PR.md, and then by line.
A heading of level 3 gives the number and the path of the file. A heading of level 4 gives the line of a thread:

- `Line 12` or `Lines 10-12`: the lines of the file at the head.
- `(base)` after the line: the lines of the file before the change.
- `Outdated, line 12`: the code at the line changed after the comment. The line is a line of the commit of the comment.
- `The file`: a comment on the file, not on a line.
- `, resolved by <login>`: in the resolved part.

Under the heading, the thread ID follows. A reply to the thread and a resolve of the thread use this ID.
Then the last lines of the diff at the line follow, 12 lines at most, as GitHub gives them for the first comment.
Then each comment follows, with its author, its time in Coordinated Universal Time (UTC), and its text as a Markdown quote.
A comment of a review that is not submitted yet shows `pending: not submitted yet`.

### Conversation.md

The comments of the PR and the texts of the reviews, the oldest first.
A review without text does not show; PR.md gives the state of each reviewer.
A comment that GitHub hides shows only the reason, for example `Hidden on GitHub: outdated.`

### Diffs

`diff\PR.diff` is the diff from the merge base to the head, as on the **Files changed** page of GitHub.
With a local clone, git makes it with rename detection, 3 lines of context, and the prefixes `a/` and `b/`.
The settings of git, external diff programs, and text conversions of the user do not change it.
The lines of the hunks are the same as on GitHub. The function names after `@@` can be different.

Without a local clone, the diff of each file is the patch that GitHub gives, with the `diff --git`, `---`, and `+++` lines.
GitHub gives no patch for a binary file and for a file with a very large diff. A file with a very large diff is a problem.

### Changes since an earlier head

With `-Since`, the copy holds the changes from the earlier head to the head:

- The status: `same` (the head is that commit), `ahead` (the head has new commits after it), `rewritten` (that commit is not in the history of the head, for example after a rebase or a force push), or `unknown` (the command could not read the changes: see the problems).
- The new commits of the PR: the commits of the head that neither the earlier head nor the base has. A merge of the base branch shows as its merge commit only.
- The diff in `since\`, in the format of `diff\`. A file of the PR keeps its number of the table of PR.md. A file that left the PR, for example after its change was undone, gets a number after the table and shows `(not in the pull request any more)`.
- When the merge base changed after the earlier head, the base branch came into the PR by a merge or a rebase.
  The diff then holds only the files of the PR, at the earlier head and now, and these files can also have changes of the base branch.

The section `## Changes since <commit>` of PR.md gives the status, the merge base, the table of the changed files, and the new commits.
With a `rewritten` status, review the whole PR again: the diff from the local clone goes from the earlier head to the head, and GitHub gives no diff.

## pr.json

All paths in `pr.json` are relative to the folder and use `/`.
A missing value is `null`. A list without items is `[]`.
Times are as GitHub gives them, for example `2026-11-13T02:03:45Z`.

| Property | Description |
| --- | --- |
| `schemaVersion` | The version of the format: `1`. |
| `createdAt` | The time of the run in UTC. |
| `pullRequest` | The PR: `repository`, `number`, `id` (the node ID for GraphQL), `url`, `title`, `body`, `state`, `isDraft`, `author`, the times, `baseRef`, `headRef`, `baseOid`, `headOid`, `mergeBaseOid` (from the local clone, or from the compare API of GitHub; `null` when GitHub does not give it), `isCrossRepository`, `headRepository`, `mergeable`, `reviewDecision`, `additions`, `deletions`, `changedFiles`, `labels`, `reviewRequests`, and `closingIssues`. |
| `source` | `diff`: `local` or `github`. `clone`: the folder of the local clone, or `null`. |
| `files` | Each changed file: `index` (its number), `status`, `path`, `previousPath`, `additions`, `deletions`, `binary`, `diff`, `head`, `openThreads`, and `since` (its diff in `since\`, or `null`). |
| `since` | Only with `-Since`, else `null`: `oid` (the earlier head), `status`, `source` (`local` or `github`), `mergeBase` (the merge base of the earlier head), `mergeBaseChanged` (`true`, `false`, or `null` when it is not known), `commits` (the SHAs of the new commits, the oldest first), `diff` (`since/Since.diff`, or `null`), and `files` with `index`, `status`, `path`, `previousPath`, `additions`, `deletions`, `binary`, `diff`, and `inPullRequest`. |
| `commits` | Each commit: `oid`, `headline`, `message`, `authoredDate`, `author`, `login`, and `isMerge`. |
| `threads` | Each review thread: `id`, `file` (the number of its file, or `null`), `path`, `subjectType` (`LINE` or `FILE`), `line`, `startLine`, `originalLine`, `originalStartLine`, `side` and `startSide` (`RIGHT` for the head, `LEFT` for the base), `isResolved`, `isOutdated`, `resolvedBy`, and `comments`. |
| `threads[].comments` | Each comment: `id`, `databaseId` (the ID for the REST API), `author`, `authorType`, `body`, `createdAt`, `url`, `state`, `commit`, `originalCommit`, and `replyTo` (the `databaseId` of the comment that it answers). |
| `reviews` | Each review: `id`, `databaseId`, `author`, `authorType`, `state`, `body`, `submittedAt`, `url`, and `commit`. |
| `comments` | Each comment of the PR: `id`, `databaseId`, `author`, `authorType`, `body`, `createdAt`, `url`, `isMinimized`, and `minimizedReason`. |
| `checks` | The checks of the head: `state`, and `contexts` with `kind`, `name`, `result`, `url`, and `description`. `null` when the head has no checks. |
| `problems` | Each problem: `part`, `file` (a path, or `null`), and `message`. The part is `diff`, `head`, `commits`, `checks`, `threads`, `since`, or `local`. |

## Behavior

- **Sources**: The data of the PR, its threads, comments, reviews, commits, and checks come from the GraphQL API of GitHub.
  The diff and the head files come from the local clone of the repository: the folder of `Get-RepositoryFolder` in `Common\common.ps1`, with a remote for the repository on GitHub.
  When the clone does not have the head or the base commit of the PR, the command fetches them, unless you give `-NoFetch`.
  The fetch takes only `refs/pull/<number>/head`, which also has the head of a PR from a fork, and the base commit.
  It writes no tags, no refs, and no `FETCH_HEAD`, and it starts no maintenance of the clone.
  Without a clone, with `-NoFetch`, or when the fetch fails, the diff and the files come from the REST API of GitHub.
  A failed fetch is a problem.
- **Changes since an earlier head**: With a diff from the local clone, the changes come from the clone too. When the clone does not have the earlier head, the command fetches that commit, unless you give `-NoFetch`.
  Paths go to git in parts below the limit of the Windows command line.
  Without the commit in the clone, the changes come from the compare API of GitHub. GitHub compares from the common commit of the two heads, and gives 300 files at most.
  Thus, with another merge base, the command compares the files of the PR, at the earlier head and now, by their blobs, downloads the files that changed, and makes their diffs with `git diff --no-index`.
  A renamed file compares by its path now. With a `rewritten` status, GitHub gives no diff.
- **Speed**: The command reads the first page of each list at the same time. A PR of about 60 files takes some seconds.
  Without a local clone, the command downloads 8 head files at a time.
- **Limits**: GitHub gives 250 commits of a PR at most, and, without a local clone, 3,000 changed files. The command reads 100 comments of a thread and 100 checks at most.
  A PR above a limit is a problem.
- **Replacement**: First, the command reads the PR and makes the diff. Then it writes the new copy into `<number>.new` next to the folder.
  At the end, it puts the new copy in the place of the earlier one, and removes the earlier one.
  A run that stops, also when another program ends it, leaves the earlier copy. When it stops between the two renames, the earlier copy is in `<number>.old`, and the next run puts it back first.
  The next run removes the folders that a stopped run left.
- **Open folder**: If a program has the folder or a file in it open, the command stops with exit code 1 and changes nothing.
- **Parallel runs**: A run for a PR that another run writes waits until that run ends. The lock belongs to the folder of the copy: `Read-PullRequestCopy` in `Common\common.ps1` waits for it too, so that a reader does not read a copy while a run replaces it.
  When another run wrote a copy of the same head during this run, and that copy has more, it stays: a copy without `-Since` does not replace a copy with it, and a copy from GitHub does not replace a copy from the local clone, which gives the diffs of all files. This happens when AspectReview and GetContext save the same PR.
  The lock applies only to runs in the same Windows session.

## Use in scripts

```powershell
$folder = GetPR https://github.com/WiseTechGlobal/CargoWise/pull/123 -Strict
if ($LASTEXITCODE -notin 0, 2) { throw "GetPR failed with exit code $LASTEXITCODE." }
$pr = Get-Content -LiteralPath (Join-Path $folder 'pr.json') -Raw | ConvertFrom-Json
```

- Each run reads the PR again.
- The `github-pr-context` skill holds the rules for agents: when to start the command, and how to read the folder.
  Its file is `%USERPROFILE%\.agents\skills\github-pr-context\SKILL.md`.
- In PowerShell, the name `GetPR` starts `GetPR.ps1` in the same process. The command writes its progress directly to the standard error of the console, so `2>$null` does not hide it.
  To capture or hide the progress, start `GetPR.cmd`, or start `pwsh -NoProfile -File` with the path of `GetPR.ps1`.

## Tests

- Before a test run, set `TEMP` and `TMP` to a scratch folder.
- Give `-NoFetch` for a PR of a real local clone, such as a CargoWise repository: a fetch changes the object store of the clone.
- To test the copy from GitHub, use a copy of the scripts folder with a `Configuration\Paths.json` whose `githubBase` is a scratch folder without clones.
  Compare the diffs without their headers and function names, and the head files, with a copy from the local clone.
- To test the fetch, use a scratch clone of a small public repository in that `githubBase`, for example `octocat/Hello-World`, with only `git init` and a remote.
  Its PRs come from forks. Its base commit as `-Since` gives the changes of the PR.
- To test the changes since an earlier head from a clone, load the functions of `GetPR.ps1` from its syntax tree, and give them a scratch repository: a merge of the base branch, a file whose change was undone, another history, and a small path limit.
  To test them from GitHub, give `-NoFetch` and an earlier head of a real PR that the local clone does not have.
