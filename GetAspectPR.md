# GetAspectPR and GetAspectTaskPR

These two commands find the pull request (PR) that contains the data of a Crikey aspect review.

- `GetAspectPR` gets the aspect review as its link, such as `https://crikey.wtg.zone/AspectReview/<id>`, or as its ID.
- `GetAspectTaskPR` gets the key (PK) of an ediProd aspect review task, or the ediProd link of the task.
  It finds the aspect review link in the task notes. Then it finds the PR as `GetAspectPR` does.

The two commands only read data. They do not change ediProd, Crikey, or GitHub.

## Where the pull request comes from

An aspect review is part of a DAT submission, and one submission can contain more than one PR.
For example, one submission can contain a PR in CargoWise.Shared and a PR in CargoWise.Database.
The Crikey API `GET /api/aspectreview?aspectReviewPK=<id>` gives the aspect review.
Its `PullRequests` list contains only the PRs of the targets that have data in the aspect review.
The two commands give the PRs of this list.

Crikey can match the data of an aspect with no PR. Then the `PullRequests` list is empty, but the submission has PRs.
For example, the data of an aspect can have the address of the repository that had its folder before.
In this case, the commands find the PRs in the builds of the submission, in `Header.UserTests` of the same answer.
They use the first of these steps that gives a PR:

1. The PRs of the builds that have the repository and the folder of the target of the aspect (`AspectInfo.Target`).
   For a target without a folder, these are all builds of its repository.
2. The PRs of the builds in the repository of the target.
3. All PRs of the submission.

The comparison ignores the letter case, a `.git` suffix, and the slashes at the ends.
The record has the step in `pullRequestSource`, and a warning on standard error tells where the PRs come from.
Such a PR has the title of the submission.

## Requirements

- PowerShell 7.1 or higher for `GetAspectPR`, and PowerShell 7.5 or higher for `GetAspectTaskPR`.
- A Windows session that has the network credentials of a domain user who can open Crikey.
  Crikey accepts only this Windows sign-in. In WSL, `pwsh.exe` of Windows sends the requests ([Common/Platform.md](Common/Platform.md)).
- For `GetAspectTaskPR` only: the edi CLI (npm package `@wtg/mcp-ediprod`) with a valid sign-in.
  Use `edi login` or `EdiLogin` to sign in.
- These files in the scripts folder:
  - `GetAspectPR.ps1` and `GetAspectPR.cmd`.
  - `GetAspectTaskPR.ps1` and `GetAspectTaskPR.cmd`.
  - `Common\common.ps1` and all files that it loads. The two commands use `Common\Crikey.ps1` and `Common\Pave.ps1` of these files.
  - `EdiLogin.ps1`, for the sign-in of `GetAspectTaskPR`.

## Syntax

```text
GetAspectPR <AspectReview>... [-Format Urls|Json] [-CrikeyUrl <address>]
GetAspectPR -Help
GetAspectTaskPR <Task> [-Format Urls|Json] [-AllAspects] [-NoLogin]
GetAspectTaskPR -Help
```

## Arguments

### GetAspectPR

| Argument | Description |
| --- | --- |
| `AspectReview` | The aspect reviews: their links or their IDs (GUIDs). Give each aspect review as an argument, or separate them with commas. The command reads each aspect review one time. This argument is positional. |
| `-Format` | `Urls` (default) or `Json`. See [Output](#output). |
| `-CrikeyUrl` | The address of the Crikey site. The default is `https://crikey.wtg.zone`. The command sends the Windows sign-in to this address, so each link must point to the same host. |
| `-Help`, `-h` | Show the help of the command. |

### GetAspectTaskPR

| Argument | Description |
| --- | --- |
| `Task` | The ediProd task: its key (a GUID), or its ediProd link, which contains `/ProcessTaskForJob/<key>`. Give one task. This argument is positional. |
| `-Format` | `Urls` (default) or `Json`. See [Output](#output). |
| `-AllAspects` | Read the last line of each aspect in the notes, not only the last line. A task can review more than one aspect. The aspects keep the order of their last lines. With `-Format Json`, the output is a JSON array with one record for each aspect review. With `-Format Urls`, the output has each PR of all aspect reviews once. When the last line of an aspect has no valid aspect review link, its record has `null` in `aspectReview` and `id`, and the cause in `error`. |
| `-NoLogin` | Do not start `EdiLogin` when ediProd does not accept the sign-in of the edi CLI. Then the command stops with exit code 1. When no user can sign in in a browser, use this switch. |
| `-Help`, `-h` | Show the help of the command. |

`GetAspectTaskPR` has no `-CrikeyUrl`: it always uses `https://crikey.wtg.zone`.

## The task notes

In the notes of an aspect review task, DAT writes lines such as this line:

```text
DAT 22-Oct-26 12:02: Please review "Transformations" Aspect Data: https://crikey.wtg.zone/AspectReview/<id>
```

Each new line comes after the other lines of the notes, and one task can have more than one of these lines.
`GetAspectTaskPR` uses the last line. It reads the notes as follows:

1. It gets the notes as HTML from the PAVE API: `GET https://webservices.wisetechglobal.com/Glow/cw1api/pave/tasks/<key>/notes`.
2. It changes the HTML to text. A link becomes the address in its `href`.
   A paragraph or a line break ends a line. The command removes the other tags and changes the HTML entities to their characters.
3. It finds the lines with the text `Please review "<aspect>" Aspect Data:`.
   The words can have spaces or non-breaking spaces between them. Uppercase and lowercase letters are the same.
4. It takes the aspect review link from the last of these lines.
   The host of the link can contain only letters, digits, dots, and hyphens, and it can have a port.
5. When the host is not `crikey.wtg.zone`, the command stops; with `-AllAspects`, the record of that aspect has the cause. The notes come from ediProd users, and the command sends the Windows sign-in only to Crikey.

## Output

- Standard output gets the result:
  - With `-Format Urls`, it gets the link of each PR on its own line.
    `GetAspectPR` writes the links in the sequence of the aspect reviews.
    An aspect review without a PR writes no line. Thus, `-Format Urls` does not show the aspect review of each link.
  - With `-Format Json`, `GetAspectPR` writes a JSON array with one record for each aspect review.
    It writes an array also when you give one aspect review. `GetAspectTaskPR` writes one JSON record, not an array.
    With `-AllAspects`, `GetAspectTaskPR` writes an array too, with a record for each aspect.
- Standard error gets the errors, the warnings, and the progress.
  - An error starts with `GetAspectPR:` or `GetAspectTaskPR:`. An error about one aspect review contains its link.
  - A warning starts with `Warning:`. The commands write a warning in these conditions:
    - An aspect review has more than one PR (not with `-AllAspects`).
    - The PRs of an aspect review come from the submission.
    - The command starts `EdiLogin`.
  - The progress shows only when standard error goes to a console.
- The progress is gray and the warnings are yellow.
  The commands do not use these colors when the environment variable `NO_COLOR` has a value.
  The warnings also have no color when standard error goes to a file or a program.

### JSON record

| Field | Description |
| --- | --- |
| `task` | Only `GetAspectTaskPR`: the key of the task, in lowercase. |
| `job` | Only `GetAspectTaskPR`: the job of the task, such as `WI01118777` or `CS01234567`, from ediProd. It is `null` when ediProd did not return it. |
| `aspectReview` | The link of the aspect review. |
| `id` | The ID of the aspect review, in lowercase. |
| `aspect` | The name of the aspect. It is `null` when the command could not read the aspect review. `GetAspectTaskPR` then uses the name from the line in the notes. |
| `target` | The target of the aspect: the address of its repository, and its folder after `?path=`. It is `null` when Crikey gave none. |
| `pullRequests` | The PRs. Each PR has `url`, `title`, and `sourceCommit`. The list is `[]` when the command found no PR. |
| `pullRequestSource` | Where the PRs come from: `crikey` (the `PullRequests` list), or `target`, `repository`, or `submission` (a step of [Where the pull request comes from](#where-the-pull-request-comes-from)). It is `null` without a PR. |
| `warning` | `null`, or the text of the warning when the PRs come from the submission. |
| `files` | The rows of the data of the aspect that have a key. Each row has `path`, `status` (`PEN`, `ACC`, or `REJ`), and `checkedIn`. The list is `[]` when the command could not read the aspect review. |
| `error` | `null`, or the cause when the command did not find a PR for the aspect review. |

- `sourceCommit` is the commit that DAT used for its tests. The PR can contain commits after it.
- `path` is the key of the row in Crikey. For an aspect of files, it is the path of a file from the root of the repository of the target, with `/` at its start.
- The JSON contains only ASCII characters. The commands write the other characters as `\uXXXX`.

This record is an example of `GetAspectTaskPR -Format Json`. It shows one of the 15 files of the aspect:

```json
{
  "task": "017c2f88-6313-4407-ae28-d32f340fbed8",
  "job": "WI01118777",
  "aspectReview": "https://crikey.wtg.zone/AspectReview/8ecbcd2b-936f-45a5-bb2a-e44177f07d17",
  "id": "8ecbcd2b-936f-45a5-bb2a-e44177f07d17",
  "aspect": "BI EDW Aspect",
  "target": "https://github.com/WiseTechGlobal/CargoWise.Database?path=Database",
  "pullRequests": [
    {
      "url": "https://github.com/WiseTechGlobal/CargoWise.Database/pull/1849",
      "title": "WI01118777 - CCA Control Tower EDW Foundation",
      "sourceCommit": "4fb1659184a865afcbbbb9481a7e9e15b9c62572"
    }
  ],
  "pullRequestSource": "crikey",
  "warning": null,
  "files": [
    {
      "path": "/Database/src/BusinessIntelligence/ConfigLoader/ConfigLoader/Config/EdwTableConfig/InternationalLogistics_BAS__CarrierContract.xml",
      "status": "ACC",
      "checkedIn": true
    }
  ],
  "error": null
}
```

## Exit codes

| Code | Meaning |
| --- | --- |
| 0 | Each aspect review has one PR. Standard output has the links or the JSON. |
| 1 | The command did not find a PR for an aspect review, or it stopped. Standard error has the cause. |
| 2 | Each aspect review has a PR, and at least one aspect review has more than one PR. The output has all of them. |
| 130 | Ctrl+C stopped the command. |

With `-AllAspects`, `GetAspectTaskPR` exits with 0 when each aspect review has a PR, and with 1 otherwise. It does not use code 2.

Exit code 1 has these effects on the output:

- `GetAspectPR` writes the PRs of the other aspect reviews. With `-Format Json`, the record of each aspect review has its `error`.
- `GetAspectPR` writes nothing when an argument is not valid. It stops before it reads Crikey.
- When Crikey does not accept the Windows sign-in, `GetAspectPR` stops. It does not read the other aspect reviews.
- `GetAspectTaskPR` writes the JSON record only when it read the aspect review from Crikey.
  For a problem with the task or its notes, the output is empty.
  With `-AllAspects`, it writes the records of all aspects when it read the notes; a problem with the line of one aspect is in its record.

## Errors

| Message on standard error | Cause |
| --- | --- |
| `Crikey did not accept the Windows sign-in` | The session has no network credentials of a domain user, or the user cannot open Crikey. The command stops. |
| `pwsh.exe of Windows is not on PATH` | Only in WSL: the command needs PowerShell 7 of Windows for the sign-in. The command stops. |
| `Crikey has no aspect review with this ID` | Crikey does not know the ID. |
| `The submission of the aspect review has no pull request` | DAT did not use a PR in the submission of the aspect review. |
| `Crikey did not answer` | The request did not complete in 120 seconds, or the command could not connect to Crikey. |
| `Crikey answered with a redirect` | The commands do not go to the address of a redirect, because a redirect could send the Windows sign-in to a different host. |
| `does not point to` | A link points to a host other than the Crikey site. |
| `is not the link or the ID of an aspect review` | `GetAspectPR` cannot use the argument. |
| `-CrikeyUrl must be the address of the Crikey site` | The value of `-CrikeyUrl` is not the address of a site, such as `https://crikey.wtg.zone`. |
| `is not the key or the ediProd link of a task` | `GetAspectTaskPR` cannot use the argument. |
| `is the link of an aspect review, not of a task` | `GetAspectTaskPR` got an aspect review link. Use `GetAspectPR`. |
| `ediProd has no task` | ediProd does not know the key. It can be the ID of an aspect review. |
| `has no notes` or `have no line` | The task is not an aspect review task, or DAT did not write the line. |
| `has no aspect review link` | The last line has no aspect review link in a form that the command can read. The message shows the line. |
| `does not accept the sign-in of the edi CLI` | The token of the edi CLI is missing or not valid. Start `EdiLogin` or `edi login`. |
| `ediProd ended two sessions in a row` or `ediProd did not answer` | ediProd did not complete the request. Start the command again after some minutes. |

## Behavior

- **Crikey sign-in**: The commands use the Windows sign-in of the user. They send it only to the Crikey site, and they do not go to the address of a redirect.
- **ediProd sign-in**: `GetAspectTaskPR` uses the token of the edi CLI. edi keeps it encrypted in `%USERPROFILE%\.glow\token-encrypted.json`, with the key in the Windows Credential Manager.
  If ediProd does not accept the token, the command tries again after 1 second.
  Then it starts `EdiLogin` one time, unless you give `-NoLogin`.
  When standard output goes to a file or a program, the messages of `EdiLogin` go to standard error.
- **Ended session**: If ediProd ends the session when the command reads the notes, the command reads them again in a new session, one time.
- **Limits**: `GetAspectPR` reads 4 aspect reviews at the same time.
  The commands stop each request to Crikey or to ediProd that does not complete in 120 seconds.
  Usually, a command completes in some seconds.
- **Shared code**: `Common\Crikey.ps1` holds the Crikey requests of the two commands. `Find-SubmissionPullRequests` takes the PRs from the builds of the submission.
  `Common\Pave.ps1` holds the ediProd session of `GetAspectTaskPR`.

## Use in scripts

```powershell
$pr = pwsh -NoProfile -File 'C:\git\Personal\Scripts\GetAspectTaskPR.ps1' $taskKey -NoLogin
switch ($LASTEXITCODE) {
	0 { "The PR is $pr." }
	2 { "The aspect review has more than one PR: $($pr -join ', ')." }
	default { throw "GetAspectTaskPR failed with exit code $LASTEXITCODE." }
}
```

```powershell
$json = pwsh -NoProfile -File 'C:\git\Personal\Scripts\GetAspectPR.ps1' $review1 $review2 -Format Json
$records = ($json -join "`n") | ConvertFrom-Json
```

- When no user can sign in in a browser, give `-NoLogin` to `GetAspectTaskPR`.
- In PowerShell, the names `GetAspectPR` and `GetAspectTaskPR` start the `.ps1` file in the same process. In this case:
  - The command does not throw an exception when it fails. Examine `$LASTEXITCODE`.
  - The command writes its errors and warnings directly to the console, so `2>$null` does not remove them from the console.
    To read them in a script, start the `.cmd` file, or start `pwsh -NoProfile -File` with the path of the `.ps1` file.

`AspectReview` starts `GetAspectTaskPR -AllAspects -Format Json` in this way, without `-NoLogin` unless you give it.
It opens a terminal tab with the links of the task, of its aspect reviews, and of their PRs. `AspectReview -Help` describes it.
The row of the PRs shows the `warning` of each record, and the agents get `target`, `pullRequestSource`, and `files`.
When the JSON record changes, update `AspectReview` too.

The `crikey-aspect-pr` skill and the `ediprod-aspect-task-pr` skill hold the rules for agents.
Their files are `%USERPROFILE%\.agents\skills\crikey-aspect-pr\SKILL.md` and `%USERPROFILE%\.agents\skills\ediprod-aspect-task-pr\SKILL.md`.
When a command changes, update this file and its skill too.

## Tests

- The two commands only read data. Test them with real aspect reviews and real aspect review tasks.
- Give `-NoLogin` to `GetAspectTaskPR` in each test. Do not start `EdiLogin` or `edi login` in tests.
- `tests\AspectRecord.Tests.ps1` tests the record of an answer of Crikey.
  Its cases are the PRs of Crikey, each step of the PRs of the submission with its warning, no PR, and the files.
  It gives answers that the test makes to `ConvertTo-AspectReviewRecord` of `Common\Crikey.ps1`, and it sends no request.
  After a change of the record, run it and add a check for a new behavior.
- `tests\CrikeyBridge.Tests.ps1` tests the requests from WSL through Windows, with a local HTTP server.
- Real data does not usually give some Crikey answers.
  These answers are more than one PR, no PR, a redirect, an HTTP error, a text that is not JSON, and HTTP 401.
  To test them, start a local HTTP server, for example with `System.Net.HttpListener`.
  Then give `-CrikeyUrl http://localhost:<port>` to `GetAspectPR`.
- To test the notes in `GetAspectTaskPR`, make a copy of the script.
  In the copy, after the line that loads `Common\common.ps1`, define a `Read-PaveTaskNotes` function that gives test HTML.
  Put the copy in a scratch folder with a `Common\common.ps1` file that dot-sources the real `Common\common.ps1`.
  To test the copy with a local HTTP server, also change the `$crikey` value in the copy.
