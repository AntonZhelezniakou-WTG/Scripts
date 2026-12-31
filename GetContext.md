# GetContext

`GetContext` saves the context of a job to a folder.
Now the source of the context is an ediProd job: a work item (WI), an incident (CS), or a project (PRJ).
The command can get other sources later, for example Teams threads. Each source gets its own folder and files.
`GetWI-Context` is the earlier name of the command. `GetWI-Context.ps1` and `GetWI-Context.cmd` start `GetContext` with the same arguments.

The folder holds the description, the conversation, and the notes of the job as Markdown.
It also holds the eDocs and Markdown versions of the eDocs.
For the first 5 related work items, incidents, and projects, the folder holds the same files. It lists the other related items.
The folder also holds the workflows of the job, their links to other workflows, also of other jobs, their tasks, the notes of the tasks, and the people of the tasks.
The first 20 pull requests (PRs) that the texts of the job link get a copy in `GitHub.PRs\` in the folder of the job, next to the folder. The folder holds the first 50 files that the texts link on GitHub. The links in the texts lead to these local copies.
Agents and scripts use the folder as the input for work on the job.
The folder does not hold the tags. It holds no workflows or tasks of a related item.

The command only reads ediProd data. It does not change ediProd.

## Requirements

- PowerShell 7.5 or later.
- The edi command-line interface (CLI), npm package `@wtg/mcp-ediprod`, on `PATH`. It must have a sign-in. Use `edi login` or `EdiLogin` to sign in.
- pandoc 3.7 or later on `PATH`. In Linux, it must be pandoc of Linux.
  If pandoc is missing, input and output are not redirected, and winget is available, the command offers to install pandoc with winget.
- For the GitHub links, the GitHub command-line interface (`gh`) on `PATH`, with a sign-in that can read the repositories.
  Without it, the GitHub links stay links. Each PR and file that the command would save is then a problem.
- These files in the scripts folder: `GetContext.ps1`, `GetContext.cmd`, `Common\GetContext.lua`, `GetPR.ps1`, and `Common\common.ps1` and the files that it loads. `EdiLogin.ps1` is necessary only for a sign-in without `-NoLogin`.

## Syntax

```text
GetContext <Source> [-NoLogin] [-Strict]
GetContext -Help
```

## Arguments

| Argument | Description |
| --- | --- |
| `Source` | The ediProd job: its number, its ediProd link, or its key (a globally unique identifier, GUID). This argument is positional. `-WorkItem` and `-Job` are other names of this argument. See [Sources](#sources). |
| `-NoLogin` | When ediProd rejects the sign-in of the edi CLI, do not start `EdiLogin`. The command stops with exit code 1 instead. When no user can sign in in a browser, use this switch. |
| `-Strict`, `-S` | When the folder has problems, exit with code 2. The command writes the path before it exits. |
| `-Help`, `-h` | Show the help of the command on standard output. The command then exits with code 0 and writes no folder. |

### Sources

| Value | Example | Job |
| --- | --- | --- |
| A number | `WI01234567`, `CS01234567`, `PRJ00012345` | The work item, the incident, or the project with this number. The number is not case-sensitive. |
| A link of a work item | `.../link/ShowEditForm/WorkItem/<key>` | The work item with this key. |
| A link of an incident | `.../link/ShowEditForm/SupportIncident/<key>` | The incident whose PAVE incident or row has this key. |
| A link of a project | `.../link/ShowEditForm/Project/<key>` | The project with this key. |
| A key without a link | `4e732ed7-9864-43f7-b5de-f1f0ff7bae3e` | The first of these that has the key: a work item, a project, the PAVE incident of an incident, or the row of an incident. |

For the link of an incident, the command asks PAVE for the job with the key (`/PAVE/jobs/<key>/by-entity-id`).
For a key without a link, it asks PAVE only when no work item and no project has the key.
When PAVE has no job with the key (HTTP 404 or 422), the command looks for the row of an incident with that key.
When the request to PAVE fails with another answer, for example HTTP 503, the command stops with exit code 1.
In the code, `Resolve-ContextSource` finds the job of a source. A new kind of source, such as a Teams thread, gets its own resolver and reader.

An incident has two keys. Its row in the OData set `IncidentRequests` has one key (`INC_PK`).
Its PAVE incident has another key. The ediProd link, the tasks, and the PAVE job of the incident use the key of the PAVE incident.
ediProd shows no PAVE incident for an incident that is not approved (status `NEW`). Then the folder has no link, no workflows, no tasks, and no related items of the incident.
The workflows, the tasks, and the related items are then problems, and their messages say `not approved`. The missing link is not a problem: `link` in `context.json` is `null`.
The source can be the number or the key of the row. Then these problems also come in two other cases:

- PAVE does not have an incident with another status.
- The read of the PAVE incident fails, for example with HTTP 503.

Their messages are the messages of ediProd only, and `link` is `null`.
The source can also be the link of the incident or the key of its PAVE incident. When the PAVE incident does not answer, the command uses that key. Then these parts have no problems, and the fields have no `PAVE state`.

## Output

- Standard output gets one line: the full path of the folder.
- Standard error gets the progress and the warnings. Each warning starts with `Warning:`.
- An error of the command goes to standard error as `GetContext: <message>`. PowerShell reports an error in the arguments in its own format.
- The progress is gray and the warnings are yellow.
  The command does not use colors when standard error goes to a file or a program, or when the environment variable `NO_COLOR` has a value.

## Exit codes

| Code | Meaning | Path on standard output |
| --- | --- | --- |
| 0 | The command wrote the folder. Without `-Strict`, the folder can have problems. | Yes |
| 1 | The command did not write the folder. The folder of an earlier run stays as it was. | No |
| 2 | Only with `-Strict`: the command wrote the folder, and the folder has problems. | Yes |
| 130 | Ctrl+C stopped the command. The folder of an earlier run stays, unless the command already wrote the new folder. | No |

A problem is a part that the command could not read or convert, for example one eDoc.
The [problems list in context.json](#problems) shows each problem.

## Folder

The folder is `%TMP%\ediProd.WIs\<job>\Context`. If `TMP` is not set, the command uses `%TEMP%`.
`<job>` is the folder of the job: its number, `_`, and the words of its title joined by `_`, 40 characters at most. For example: `WI01118777_CCA_Control_Tower_BI_submission_and_EDW` or `CS02520185_SCOM_CORP_WTG_WEB_WebSite_Monitor`.
The command finds the folder of the job by the number. Thus the folder keeps its first name when the title changes.
`GetPR -Job` and `AspectReview` also write into the folder of the job: `GitHub.PRs\` and `Review\`.
The command replaces `Context\`. The `GetPR` runs that it starts replace the copies of the PRs that it saves in `GitHub.PRs\`. `Review\` does not change.
After a run, the command deletes `%TMP%\ediProd.WIs\<key>`, the folder of earlier versions, where `<key>` is the key of the row of the job.

`<kind>` is the kind of the job: `WI`, `CS`, or `PRJ`. For example, the description file of an incident is `CS_Description.md`.

```text
Context\
  <kind>_Description.md      The job: fields, description, eDocs, links to the conversation and notes, and related items
  <kind>_Conversation.md     The conversation of the job, when it has messages
  <kind>_Notes.md            The notes of the job, when it has notes
  <kind>_Workflows.md        The workflows, their links, their tasks, and the people of the tasks, when the job has workflows or tasks
  <kind>_TaskNotes.md        The notes of the tasks of the workflows of the job, when a task has notes
  GitHub\
    <n>-<file>               A file that a text of the job links on GitHub
  context.json               The same data for scripts
  eDocs\
    <file>                   An eDoc as ediProd keeps it
    <file>.md                The Markdown version of the eDoc
    <file>.media\            The images of a .docx, .odt, or .rtf eDoc
    ediprod-images\<id>\     The images that edi extracts from an eDoc; <id> is the ID of the eDoc in ediProd
  Related\
    <number>\                One of the first 5 related work items, incidents, and projects
      <kind>_Description.md  The kind of the related item: for example CS_Description.md for an incident
      <kind>_Conversation.md
      <kind>_Notes.md
      eDocs\
```

The files that the command writes use UTF-8 without a byte order mark, and line feed (LF) line ends.
These files are the description, conversation, notes, workflows, and task notes files, `context.json`, and the Markdown versions of the eDocs.

The `eDocs` folder exists only when the job has eDocs.
The `Related` folder exists only when the list of related items contains a work item, an incident, or a project.

### Description file

The file has these parts:

1. The heading `# <number> <title>`, the ediProd link, the status, and the fields that have a value.
   A work item shows Product, Area, Module, and Change type. An incident shows Criticality, Product, Area, Module, and `PAVE state`: the state of its PAVE incident, for example `Working` or `Closed`. This state is no name of the status code of the incident, so the status of an incident shows its code only, as ediProd shows it. A project shows Stage and Priority.
2. `## Description`: the description of the job as GitHub Markdown.
   The text `No description.` shows when the job has no description.
   When the command could not read or convert the description, this part gives the reason.
3. `## eDocs`: a table with the columns File, Markdown, Type, Added, and By.
   The text `No eDocs.` shows when the job has no eDocs.
   When the command could not read the eDoc list, this part gives the reason.
   When the command could not download or convert an eDoc, its row shows the reason.
   In the link targets of the table, `%` is `%25` and `#` is `%23`.
4. `## Conversation`: a link to the conversation file with the number of messages.
   The text `No messages.` shows when the conversation has no messages.
   When the command could read only a part of the conversation, the reason comes before the link.
   When the command could read no message, this part gives only the reason.
5. `## Notes`: a link to the notes file with the number and the titles of the notes.
   The text `No notes.` shows when the job has no notes.
6. `## Workflows`: a link to the workflows file with the number of the workflows and the tasks, and each workflow with its status and its board.
   The number of the workflows of other jobs that the workflows link to follows.
   The text `No workflows.` shows when the job has no workflows and no tasks. A reason comes before the link for each part that the command could not read.
7. `## Task notes`: a link to the task notes file with the number of the tasks with notes and their types.
   The text `No task notes.` shows when no task has notes. When the command could not read the tasks, this part gives the reason.
8. `## GitHub links`: each PR and each file that the texts of the job link on GitHub. Each item has a link to its copy and names the texts that mention it.
   A link that has no copy shows the reason. See [GitHub links](#github-links).
   The text `No links to pull requests or files on GitHub.` shows when the texts have no such links.
9. `## Related items`: lists of the related work items, incidents, and projects, with links to their files.
   An item after the first 5 links to ediProd instead and shows `Not saved`.
   The lists of related issues and diagrams follow. A diagram links to ediProd.
   When the command could not read the related items, this part gives the reason.
   The text `No related items.` shows when the job has no related items.

In these parts, a reason is a Markdown quote of one line, for example `> ediProd could not return the eDoc list of WI01234567 (HTTP 503).`

The description file of a related item has the same parts, but no workflows, task notes, GitHub links, or related items.
It also shows the relation to the job. A field without a value does not show.
When the command could not find a related item in ediProd, its file gives the reason under the fields, and each part shows `Not read.`

The command converts the description as follows:

- It removes most text that the ediProd editor shows struck through. These elements lose their text when their `text-decoration` or `text-decoration-line` style contains `line-through`: `span`, `p`, `li`, `blockquote`, `div`, `pre`, `code`, headings, tables, table rows, table cells, links, and images.
  For `p`, `li`, and `blockquote`, the style value must be in quotes. The `s`, `strike`, and `del` elements also lose their text. Struck-through text in other elements, for example `strong`, stays.
- It moves the headings of the description down two levels, to level 6 at most, below `## Description`.
- It replaces an embedded image with the text `[image: <alternative text>]`, or with `[image]` when the image has no alternative text.
  In the description file, each bracket has a backslash before it, for example `\[image\]`.
- When GitHub Markdown cannot show a table, the command keeps the table as HyperText Markup Language (HTML).
- If the description does not start with a known HTML tag, for example `<p>`, `<div>`, or `<html>`, the command reads it as plain text.
  Plain text keeps its line breaks. Extensible Markup Language (XML) text, for example `<Table>`, stays plain text. Most incidents keep plain text.

The command converts the conversation messages and the notes with the same rules.

### Conversation and notes files

The conversation file starts with the heading `# <number> conversation`. Then it has one part for each message, the oldest message first.
The heading of a part gives the time to the minute in Coordinated Universal Time (UTC), the sender, and `public` or `internal`.
For example: `## 2026-01-04 10:00 UTC, Ann Smith, public`.
A public message is one that the customer can see. The sender is `Unknown` when ediProd gives no sender.
The file leaves out the log entries of the system.
It also leaves out the internal messages without a sender that tell that a person joined, left, subscribed to, or unsubscribed from the conversation.
When the command could read only a part of the conversation, the reason comes under the heading of the file, as a Markdown quote.

The notes file starts with the heading `# <number> notes`. Then it has one part for each note, the oldest note first.
The heading of a part is the title of the note, or `Note` when the note has no title.
A line under the heading gives the time when a person added the note, and the staff code of that person, when ediProd gives them.
For example: `- Added: 2026-01-02 03:04 UTC, by ABC`.

In both files, the text `No text.` shows for a message or a note without text.
When the command could not read or convert a message or a note, its part gives the reason.

ediProd keeps the text of a note as text, or as Rich Text Format (RTF). pandoc converts both.
pandoc decodes the bytes of an RTF text with code page 1252, or with the character set `\mac`, `\pc`, or `\pca` of the document.
pandoc does not use the code page of the document (`\ansicpg`) or the character sets of the fonts.
Thai, Cyrillic, Chinese, and other text can use a different code page.
For this text, the command first decodes the bytes with the code page of their font, or of the document.
An image in an RTF text becomes `[image]`. In the notes file, the text is `\[image\]`.

### Workflows file

`<kind>_Workflows.md` starts with the heading `# <number> workflows`. Times in it are in UTC. It has these parts:

1. `## Workflows`: a table of the workflows of the job with the columns Workflow, Status, Board, Tasks, Released, and Completed.
   A workflow comes after the workflows that it waits for. The order of creation decides the rest; for an incident, the sequence of PAVE decides it.
   The Tasks column gives the number of the tasks, closed, cancelled, and open.
   The facts of the header of the job follow: its key, status, times, planned and remaining duration, the lowest open sequence, and the release group.
   The header of the job is the workflow of the job in ediProd that holds its links to other jobs.
2. `## Links`: the links between workflows. A link leads from a workflow to the workflow that waits for it: from its prerequisite (`DEP`) or from its child (`PCH`).
   ediProd gives the type of a link only between headers of jobs. Then the type follows the link, for example `- WI01080085 (the job) → WI01086256 (the job) (DEP)`.
   - `### In the work item`, `### In the incident`, or `### In the project`: the links between the workflows of the job and its header, in the order of the workflows, for example `- Design → Delivery`.
   - `### With other jobs`: the links from a workflow or the header of the job to a workflow of another job, or back.
     A table gives each workflow of another job at the other end: the job with its ediProd link, the title of the job, the title of the workflow or `(the job)` for its header, the status, and the board.
   - `### After the other jobs`: the links between other workflows that these links lead to, or come from, the first 30.
   The text `No links.` shows when the workflows have no links.
3. `## Tasks`: one part for each workflow, with the title of the workflow as its heading.
   The facts of the workflow come first: its key and type, its state (status, board, constraint, time until a task is ready), its times, and its plan.
   A table of its tasks follows, in the order of ediProd: the sequence, the description, and the time of creation.
   The columns are Seq, Type, Task (the description), Status, Assignee (a staff code), Capability (a code), Estimate (low / standard / high), Actual (the duration), Created (the date), Completed, and Notes.
   The Status column adds `can start` to an open task that PAVE can start. The Notes column links the part of the task in the task notes file.
   The tasks without a workflow of the job are in the part `### Other tasks of the job`.
   Under the tables, two lines give the names of the task types and of the capabilities in the tables.
4. `## People`: the assignees and the authors of the tasks and the workflows, and the authors of the notes of the job.
   A table gives the staff code, the name, the key of the staff member in ediProd, and whether the staff member is active.
   The key is the `staffId` of the PAVE API and the `GS_PK` of the staff record. A code that ediProd does not know has no name.

A duration has the form `1h 30m`. When the command could not read a part of the workflows, its reason is a Markdown quote under the heading of the file. The reason of one workflow also shows under its facts, and the reason of the people under `## People`.
`context.json` holds the same data, with the keys of the tasks.

The workflows of an incident, for example `Support`, are not in the OData set `BMWorkflows`.
PAVE lists them by the PAVE job of the incident, also the workflows without tasks, and gives their title, type, board, and time of creation.
An incident workflow has no release group, release time, completion time, or plan. Its status comes from its link tree.
The header of the job of an incident is its PAVE job, which has no OData row. Thus the workflows file of an incident shows no facts of the header.

### Task notes file

`<kind>_TaskNotes.md` starts with the heading `# <number> task notes`. Then it has one part for each task of the workflows of the job that has notes.
The completed tasks come first, the oldest first, and then the other tasks.
The heading of a part is the sequence, the type, and the description of the task, for example `## 586 SH0 Queue for DAT Test Run`.
Two tasks with the same heading get anchors as GitHub makes them: the second one gets `-1` at the end of its anchor. The workflows file links these anchors.
A line under the heading gives the workflow, the status, the assignee, and the time when the task ended, for example `- Task: workflow Delivery, status Closed, assignee OMR, completed 2026-09-13 08:00 UTC`.
The text of the notes follows, converted with the same rules as the notes of the job.

### GitHub links

The command reads the GitHub links to pull requests and to files in the texts of the job.
These texts are the description, the notes, the task notes, the conversation, and the eDocs, in this order.
For an eDoc, it reads the Markdown version, or the eDoc itself when the eDoc is text, for example a `.md`, `.txt`, `.html`, `.json`, `.xml`, or `.sql` file.
It does not read the texts of the related items.

- A link to a PR has the form `https://github.com/<owner>/<repository>/pull/<number>`, also with more after the number, for example `/files`.
  For the first 20 PRs, the command starts `GetPR <link> -Job <number> -NoFetch`, 4 at a time.
  The copy goes into the folder of the job: `%TMP%\ediProd.WIs\<job>\GitHub.PRs\<repository>\<number>`. [GetPR.md](GetPR.md) describes the copy.
  When another `GetPR` run writes the same copy, the command waits for that run, 60 seconds at most.
  When its own run fails or takes too long, a copy that the other run wrote during this step counts as saved.
  With `-NoFetch`, the copy comes from a local clone that already has the commits of the PR, or else from GitHub. The command does not change a clone.
- A link to a file has the form `https://github.com/<owner>/<repository>/blob/<reference>/<path>`, or `https://raw.githubusercontent.com/<owner>/<repository>/<reference>/<path>`.
  The command downloads the first 50 files with `gh` to `GitHub\<n>-<file>`, where `<n>` is the number of the file.
  A reference can contain `/`: the command uses the shortest start of the path that GitHub knows as the reference, of 9 parts at most.
- A link to a folder (`/tree/`) or to another page of GitHub stays a link.

Then the command replaces each link that has a local target.
It does this in the description, the notes, the task notes, the conversation, and the Markdown versions of the eDocs:

- A link to a PR leads to the `PR.md` file of its copy, for example `../GitHub.PRs/CargoWise.Shared/12752/PR.md`.
- A link to a file leads to the downloaded file, for example `GitHub/01-UserTestBuild.cs`.
- A link to an eDoc in the form of the CargoWise client, `edient:Command=ShowStorageDoc&...&StorageDocPK=<key>&...`, leads to the downloaded eDoc. When the eDoc has a Markdown version, the link leads to the Markdown version.
  The eDoc can belong to the job or to a related item that has a folder.
- A replaced GitHub link keeps its address as the title of the link, also with a part such as `#L10-L20` or `#discussion_r123`. For example: `[text](<../GitHub.PRs/CargoWise.Shared/12752/PR.md> "https://github.com/WiseTechGlobal/CargoWise.Shared/pull/12752")`.
- In an HTML block, for example a table that pandoc keeps as HTML, only the addresses of `href` and `src` change. They get the path with HTML escapes.
- A link in a code block or in a code span, and a link without a local target, does not change. The eDocs themselves do not change.
  A code block is a fenced block, or a block of lines indented by 4 spaces or a tab after an empty line, as pandoc writes code without a language. An indented paragraph of a list item also keeps its links.
- A link that the command cannot read, for example a link with a title that has quotes in it, does not change. A line that takes more than 2 seconds to read does not change.

### eDocs

The command changes the name of an eDoc as follows:

- Each group of white space characters becomes one space. The name loses the spaces at its start and at its end.
- In the file name, a character that a Windows file name cannot contain becomes `_`.
- The file name loses the dots and spaces at its end. A name that Windows reserves, for example `CON`, gets `_` at its start.
- The command cuts the file name without its extension to 100 characters. The extension is in lower case.
- When two eDocs have the same file name, the second file name gets ` (2)`.

Next to some eDocs, the command writes a Markdown version, `<file>.md`:

| Extensions | Converter | Images |
| --- | --- | --- |
| `.docx`, `.odt`, `.rtf` | pandoc, on this computer | `<file>.media\`, with subfolders that pandoc makes, for example `media\` for `.docx` and `Pictures\` for `.odt` |
| `.xlsx`, `.xlsm`, `.pdf`, `.eml` | `edi file read`, which downloads the eDoc again | `ediprod-images\<id>\`, where `<id>` is the identifier (ID) of the eDoc in ediProd. edi extracts no images from a `.pdf` file. |

- The Markdown links its images by paths relative to the `eDocs` folder.
- In the Markdown version from pandoc, struck-through text shows as `~~text~~`. In the Markdown version from `edi file read`, struck-through text can show as `~text~` or as normal text.
- Other formats, for example `.doc`, `.xls`, `.msg`, `.pptx`, and images, get no Markdown version.
  edi 2.2.2 cannot read the binary `.doc` and `.xls` formats or `.msg` files.
- The Markdown version of a `.pdf` file holds only its text.
- edi leaves out the worksheets of an Excel file that have the name `Version` or a cell that contains `template version`.
- For an `.rtf` eDoc, the command decodes the bytes with the code page of their font, or of the document, as for the notes. Then it gives the result to pandoc.
  A file that is valid UTF-8 keeps its characters.
- In the name of a `.media` folder, `#` and `%` become `_`, because they break the image links.
- A Markdown version or image folder never replaces an eDoc. If an eDoc has the same name, the generated name gets ` (2)`.

## context.json

`context.json` holds the data of `<kind>_Description.md` for scripts.
All paths in it are relative to the folder and use `/`.
A missing value is `null`. A list without items is `[]`. The `fields` object holds only the fields that have a value.

### Top level

| Property | Type | Description |
| --- | --- | --- |
| `schemaVersion` | number | The version of the format: `2`. Version `1` had the work item in `workItem` instead of `job`, and no `source`. In version `1`, a related incident had the state of its PAVE incident in `statusName`. Version `2` has it in `fields."PAVE state"`, and `statusName` is `null`. |
| `createdAt` | string | The time of the run in UTC, as `yyyy-MM-ddTHH:mm:ssZ`. |
| `source` | string | The source of the context: `ediProd`. |
| `job` | [job](#job) | The job: a work item, an incident, or a project. |
| `workflows` | [workflows](#workflows) | The workflows of the job, their tasks, and their links. |
| `staff` | list | The people of the workflows file, each with `code`, `name`, `key` (the key of the staff member), and `active`. A value that ediProd does not give is `null`. |
| `related` | [job](#job) list | The related work items, incidents, and projects. |
| `issues` | list | The related issues, each with `number` and `title`. |
| `diagrams` | list | The related diagrams, each with `title` and `link`. |
| `gitHub` | object | The GitHub links of the job: `pullRequests` and `files`. See [GitHub link](#github-link). |
| `problems` | [problem](#problems) list | All problems. The list is empty when the folder is complete. |

### Job

| Property | Description |
| --- | --- |
| `kind` | `WI`, `CS` (incident), or `PRJ` (project). |
| `number` | The number, for example `WI01234567`. |
| `key` | The key of the row of the job in ediProd. It is `null` when the command could not find a related item in ediProd, or when `saved` is `false`. For an incident, it is the key of its row in `IncidentRequests`, not the key of its link. |
| `title` | The title. |
| `link` | The ediProd link. It is `null` when the command has no key of the PAVE incident of an incident: the incident is not approved, or the read of its PAVE incident failed. |
| `status` | The status code, for example `WRK`. |
| `statusName` | The status name, for example `Working`. A work item gets the names of its codes from the command, and a project from the status list of PAVE (`/pave/projects/status/lookup-list`). A related work item or project gets its name from the related-items list of PAVE (`status.name`). For an incident it is `null`: see `PAVE state` in `fields`. It is `null` when the name is not known, and that is no problem. |
| `fields` | The other fields that have a value, by their names in `<kind>_Description.md`. An incident can have `PAVE state`, also as a related item. |
| `relation` | The relation to the job. It is `null` for the job itself. |
| `saved` | `true` when the folder holds the files of the job. It is `false` for a related item after the first 5. |
| `descriptionFile` | The path of the description file. It is `null` when `saved` is `false`. |
| `lookupError` | The reason why the command could not find a related item in ediProd. |
| `descriptionError` | The reason why the command could not read or convert the description. |
| `eDocsError` | The reason why the command could not read the eDoc list. |
| `conversationFile` | The path of the conversation file. It is `null` when the conversation has no messages, or when `saved` is `false`. |
| `conversationMessages` | The number of messages in the conversation file. It is `null` when the command could not find a related item in ediProd, or when `saved` is `false`. |
| `conversationError` | The reason why the command could not read the conversation, or read only a part of it. |
| `notesFile` | The path of the notes file. It is `null` when the job has no notes, or when `saved` is `false`. |
| `taskNotesFile` | The path of the task notes file. It is `null` when no task has notes, and for a related item. |
| `taskNotesCount` | The number of tasks with notes. It is `null` for a related item: the command reads the task notes of the job only. |
| `taskNotesError` | The reason why the command could not read the tasks of the job, or read only a part of them. |
| `workflowsFile` | The path of the workflows file. It is `null` when the job has no workflows and no tasks, and for a related item. |
| `notesCount` | The number of notes. It is `null` when the command could not find a related item in ediProd, or when `saved` is `false`. |
| `eDocs` | The [eDocs](#edoc). |

### eDoc

| Property | Description |
| --- | --- |
| `id` | The key of the eDoc in ediProd: `StorageDocPK` in a link of the CargoWise client. |
| `name` | The name of the eDoc in ediProd, with the white space changes and the extension in lower case, as [eDocs](#edocs) shows. |
| `file` | The path of the downloaded file. It is `null` when the download failed. |
| `markdown` | The path of the Markdown version. It is `null` when there is no Markdown version. |
| `type`, `typeName` | The document type code and name, for example `SPE` and `Specification`. |
| `description` | The description of the eDoc in ediProd. |
| `added` | The time when a person added the eDoc, as ediProd gives it. When ediProd does not give this time, the time of the last change. |
| `by` | The staff code of the person who added the eDoc. |
| `error` | The reason why the download failed. |
| `markdownError` | The reason why the conversion failed. |

An eDoc without a converter, for example a `.png` or `.msg` file, has `markdown` and `markdownError` both `null`.
This is not a problem.

### Workflows

| Property | Description |
| --- | --- |
| `job` | The header of the job, as a [workflow](#workflow) without `tasks`. |
| `items` | The [workflows](#workflow) of the job, in the order of the workflows file. |
| `otherTasks` | The [tasks](#task) without a workflow of the job. |
| `links` | The links, each with `from` and `to`, the keys of the workflows, and `type`: `DEP`, `PCH`, or `null` when ediProd does not give it. A link leads from a workflow to the workflow that waits for it. |
| `otherWorkflows` | The workflows of other jobs in the links. Each has `key`, `job` (its number), `jobTitle`, `jobLink`, `isJob` (`true` for the header of a job, `null` when it is not known), `title`, `status`, `board`, `direct` (`true` when a link connects it with the job), `depth` (its distance in the link tree that ediProd gives), and `error`. |

The value is `null` for a run that did not read the workflows.

### Workflow

| Property | Description |
| --- | --- |
| `key` | The key of the workflow in ediProd. |
| `title`, `type` | The title of the workflow, for example `Delivery`, and its type, for example `WKI`. |
| `status`, `statusName` | The status code and name: `OPN` Open, `CLS` Closed, `BLK` Blocked, or `COP` Closed With Open Prerequisites. |
| `board` | The component of the board that the workflow is in, for example `Buffer (9 day)` or `Done`. |
| `constraint`, `readyFor` | The constraint of the workflow, when it has one, and the time until a task is ready, as PAVE gives them. |
| `active`, `standby` | Whether the workflow is active, and whether it is on standby. |
| `releaseGroup`, `releaseGroupName` | The release group, for example `CUSPLRG` and `Customs Poland`. |
| `created`, `createdBy`, `released`, `completed`, `earliestStart`, `agreedDelivery`, `due` | The times as ediProd gives them, and the staff code of the person who created the workflow. `released` is the time of the last transfer. |
| `plannedMinutes`, `remainingMinutes`, `lowestOpenSequence` | The planned and remaining duration in minutes, and the lowest sequence of an open task. |
| `errors` | The reasons why the command could not read the details, the tasks, or the links of the workflow. |
| `tasks` | The [tasks](#task) of the workflow, in the order of ediProd. |

### Task

| Property | Description |
| --- | --- |
| `key`, `workflow` | The keys of the task and of its workflow. |
| `sequence`, `type`, `typeName`, `description` | The sequence, the type code and name, and the description of the task. |
| `status`, `statusName`, `startable` | The status code and name, for example `ASN` and `Assigned`, and whether PAVE can start the task. |
| `assignee`, `capability`, `capabilityName` | The staff code of the assignee, and the code and name of the capability. |
| `lowEstimateMinutes`, `standardEstimateMinutes`, `highEstimateMinutes`, `estimateFactor`, `actualMinutes` | The estimates and the actual duration in minutes, and the estimate factor. |
| `created`, `createdBy`, `completed` | The times of creation and completion, and the staff code of the person who created the task. |
| `hasNotes`, `notesAnchor`, `notesError` | Whether the task has notes, the anchor of its part in the task notes file, and the reason why the command could not read its notes. |

### GitHub link

Each item of `gitHub.pullRequests` and `gitHub.files` has these properties:

| Property | Description |
| --- | --- |
| `url` | The address of the PR or of the file, in a standard form. |
| `repository` | The owner and the name of the repository, for example `WiseTechGlobal/CargoWise`. |
| `number` | For a PR: its number. |
| `title` | For a PR: its title, from the copy. |
| `folder` | For a PR: the path of its copy, for example `../GitHub.PRs/CargoWise/123`. `null` without a copy. |
| `ref`, `path` | For a file: the reference and the path of the file in the repository. |
| `file` | For a file: the path of the downloaded file. `null` without a download. |
| `saved` | `true` when the copy or the file exists. |
| `sources` | The texts that mention the link, for example `description` or `eDoc Design.docx`. |
| `error` | The reason why the command could not save the copy or the file. Each error is also a problem. |
| `notSaved` | The reason when the link is after the limit of 20 PRs or 50 files. This is not a problem. |

### Problems

| Property | Description |
| --- | --- |
| `item` | The number of the job or of the related item that the problem belongs to. |
| `part` | The part that failed: `relatedItems`, `lookup`, `description`, `eDocList`, `eDocDownload`, `eDocMarkdown`, `conversation`, `notes`, `taskNotes`, `workflows`, `staff`, `pullRequest`, or `gitHubFile`. |
| `eDoc` | For `eDocDownload`, the `name` of the eDoc. For `eDocMarkdown`, the file name of the eDoc. Otherwise `null`. |
| `message` | The reason. |

## Behavior

- **Replacement**: First, the command reads the job, the related items, the descriptions, the conversations, the notes, the workflows and their tasks, the people, and the eDoc lists.
  Then it moves the earlier folder aside, downloads the eDocs into the new folder, and writes the other files.
  At the end, it removes the earlier folder.
  If the run fails, the earlier folder comes back.
- **Forced stop**: If another program stops the process, the folder can be incomplete. The earlier folder then stays as `Context.old-<id>`.
  After a forced stop, do not read the folder. The next complete run removes the earlier folder.
- **Open folder**: If a program has the folder or a file in it open, the command stops with exit code 1 and changes nothing.
  A shell whose current folder is in the folder also blocks the replacement.
- **Parallel runs**: A run for a job that another run writes waits until that run ends.
  The lock applies only to runs in the same Windows session, for example one Remote Desktop session.
- **Sign-in**: The command uses the token of the edi CLI. edi keeps it encrypted in `%USERPROFILE%\.glow\token-encrypted.json`, with the key in the Windows Credential Manager.
  If ediProd rejects the token, the command tries again after 1 second.
  Then it starts `EdiLogin` once, unless you give `-NoLogin`.
- **Ended session**: If ediProd ends the session during the run, the command reads the job again in a new session, once.
- **Related items**: The command reads one level of related items only. It does not read their related items.
  It saves the first 5 related work items, incidents, and projects, in the order of `<kind>_Description.md`: work items, incidents, then projects.
  A related item that the command could not find in ediProd is one of these 5 too.
  `<kind>_Description.md` and `context.json` list the other related items without their files.
- **Workflows**: The command reads the workflows of a work item or a project and the header of its job from the OData sets `BMWorkflows` and `ProcessHeaders`.
  For an incident, it reads the list of the workflows of the PAVE job of the incident (`/cw1api/pave/workflows/<key>/children/select-list`). The PAVE job of the incident is the header of its job.
  The workflows of an incident come in the order of their links, and then in the sequence of this list.
  For each workflow, it reads its PAVE details (`/pave/workflows/<key>`), its task list (`/pave/workflows/<key>/tasks`), and its link tree (`/PAVE/jobs/<key>/related-items/workflows/tree`).
  The tree gives the direction of each link, but not its type. The header of the job also gets its prerequisites, dependents, parents, and children, which give the type of a link between two headers of jobs.
  ediProd answers `Workflow not found.` for the PAVE details of the header of a job. For a workflow of another job, this answer means that it is the header of its job, and it is not a problem.
  A cycle in the links is a problem: ediProd then gives no tree.
  The command reads the notes only of the tasks that the task lists do not show without notes. Each OData task also gets its row of the task list.
  It reads the names and the keys of the people from the OData set `GlbStaffInfos`. A name that PAVE gives fills the name of a code that the set does not have.
- **Limits**: The command reads 500 tasks of the workflows at most, in pages of 50.
  It reads 50 workflows of the job at most. 20 workflows of other jobs at most get their titles, the nearest first. The workflows file lists 30 links after the other jobs at most.
  It reads the people in queries of 20 staff codes.
  It saves the copies of the first 20 PRs of the GitHub links, 4 at a time. Each copy has a limit of 120 seconds from its start.
  A copy that has not started after 180 seconds is not saved, and it is a problem.
  It saves the first 50 files of the GitHub links, with a limit of 90 seconds for all files. A file that it did not download in this time is a problem.
  A stopped `GetPR` run leaves the earlier copy of its PR, which the next run of `GetPR` keeps until it has a new copy.
  The command downloads 8 eDocs at a time. A download stops when no data arrives for 120 seconds.
  The command converts 4 eDocs at a time, with a limit of 180 seconds for each.
  ediProd gives a conversation in pages of 20 messages. The command reads 100 pages at most.
  For a longer conversation, the file holds only the newest messages, and `conversationError` gives the reason.
  When 20 or more messages have the same time, some of them can be missing. `conversationError` then gives that time to the minute.
  With `-Strict`, the exit code of such a job is then 2 on each run.

## Use in scripts

```powershell
$folder = GetContext WI01234567 -NoLogin -Strict
switch ($LASTEXITCODE) {
	0 { 'complete' }
	2 { 'written, with problems' }
	default { throw "GetContext failed with exit code $LASTEXITCODE." }
}
$context = Get-Content -LiteralPath (Join-Path $folder 'context.json') -Raw | ConvertFrom-Json
```

- Each run downloads all data again.
- In PowerShell, the name `GetContext` starts `GetContext.ps1` in the same process. In this case:
  - With valid arguments, the command does not throw an exception when it fails. Examine `$LASTEXITCODE`.
  - The command writes its progress directly to the standard error of the console, so `2>$null` does not hide it.
    To capture or hide the progress, start `GetContext.cmd`, or start `pwsh -NoProfile -File` with the path of `GetContext.ps1`.

The `ediprod-wi-context` skill holds the rules for agents: when to start the command, and how to read the folder.
Its file is `%USERPROFILE%\.agents\skills\ediprod-wi-context\SKILL.md`. The skill keeps its earlier name, but it applies to work items, incidents, and projects.

## Tests

- Give `-NoLogin` in each test run, except the sign-in test below. Do not start `EdiLogin` or `edi login` in tests.
- To test the sign-in path without `-NoLogin`, use a copy of the scripts folder without `EdiLogin.ps1` or with a stub `EdiLogin.ps1`.
  Set `USERPROFILE` to an empty scratch folder for that run.
- Before a test run, set `TEMP` and `TMP` to a scratch folder.
- Do not install or upgrade pandoc in tests.
- To test the workflows, the links, and the people without ediProd, load the functions of `GetContext.ps1` from its syntax tree after `Common\common.ps1`.
  Also run the settings at the top of the script, from `$jobSources` to `$downloadIdleSeconds`: the functions use these tables, for example `$workflowStatusCodes`.
  Then define stub `Invoke-GlowBatch` and `Invoke-Glow` functions that give the answers by the path of the request. As the real `Invoke-Glow` does, a stub `Invoke-Glow` must give a JSON array as one object (`ConvertFrom-Json -NoEnumerate`, or `,$array`); a stub that gives the items one by one hides errors of the pipeline.
- A run starts `GetPR -NoFetch` for the PRs of the GitHub links. `GetPR` reads GitHub and writes the copies into the folder of the job in `TMP`.
- Test each kind of job: a work item, an incident with tasks, and a project. Test the sources too: a number, the link of each kind, and a key without a link.
  The key of the row of an incident and the key of its link are different keys: test both.
- To test a missing or old pandoc, copy the complete scripts folder. In the copy, change the `Find-Pandoc` function or the `$pandocMinimum` value.
  Redirect the standard input and the standard output of the test run. Then the command does not offer to install pandoc.
