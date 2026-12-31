<#
.SYNOPSIS
Writes the UAT document (Unit Acceptance Testing) of the development of an ediProd task with Codex, and publishes it.

.DESCRIPTION
UatDoc -Task <task> is the command of a test task of a workflow, such as TLT "Developer Functional Review Document" or a
TST task. Codex writes a short Markdown document in English: the essence of the task, what changed and why, the decisions
of the development, and how to test the result by hand (3 scenarios at most in most cases, without SQL queries when
possible). Then Codex publishes it at once, without a question.

UatDoc does these steps:
  1. It reads the task, takes it with TakeTask, and saves the context of the job with GetContext at the same time.
  2. It finds the works of Impl of the job (Get-WorkRecords): the works of the workflow of the task, or else all works of
     implementation of the job. Codex continues in a fork of the Codex session of the last of them: it remembers the
     development, and the session of the work stays as it was. Without that session, Codex starts a new session.
  3. It writes a short copy of each Claude session of the works, the messages without the tools, into the folder of the
     document: <folder of the job>\UAT\<name>, with uat.json.
  4. It divides its tab of Windows Terminal. Its pane stays on the top, with the links of the work item, of the task, and
     of the pull requests of the development, the worktree, the file that Codex writes, and the folder. A click opens a
     link. The line State tells the phase (document, test plan, or published) and whether Codex works or waits for you.
  5. It starts Codex in the pane below, in the worktree of the work, with the prompt of Prompts\UAT document.md. Codex
     reads the context again, because it can have changed after the development, and reads the Claude sessions, the files
     of the works, and the pull requests. It writes the document into <C:\Downloads or ~\Downloads>\<job>\<job> UAT -
     <name>.md: ediProd does not take a file from a system folder, such as the temp folder.
  6. Codex then runs Common\UatPublish.ps1. It uploads the document into eDocs of the job with the type UAT, adds the link
     of the eDoc to the notes of the task and of the open CBF tasks of the workflow, and completes the task with the
     standard estimate less one minute as the actual duration. It writes the path of the file and the link of the eDoc.

Ctrl+C in the top pane ends UatDoc: it shows the document and the link of the eDoc, or tells that the document is not
published, and the shell of the pane continues. Codex stays in its pane. Without Windows Terminal, UatDoc does not divide
a tab: it shows the same lines, and Codex runs in its console.

A later UatDoc for the task continues the Codex session of the document. When the document is published for the task
and has not changed since, UatDoc only shows the path and the link: -Update continues the session for a change of the
document, which the step then publishes as an update.

With -TestPlan, Codex writes only the plan of the manual tests of the development, in English: the scope, the setup, the
test cases with their steps and expected results, and what the manual tests do not cover. The plan is a file beside the
document: <job> Test plan - <name>.md. This run publishes nothing, and the task stays open. It uses the folder and the
Codex session of the document. A later UatDoc for the task continues in that session. It takes the test scenarios of the
document from the plan, and it does not publish the document while a test case of the plan has the result failed.

Exit codes:
  0    The top pane ended, Codex ended in a console without Windows Terminal, or UatDoc showed the published document.
  1    A problem: see the message.
  130  Ctrl+C stopped UatDoc.

.PARAMETER Task
The key or the ediProd link of the task.

.PARAMETER TestPlan
Codex writes only the plan of the manual tests of the development. This run publishes nothing, and does not complete
the task. It does not go with -Update.

.PARAMETER Update
Continues the session of a document that is published for the task, for a change of the document.

.PARAMETER Fresh
Codex starts in a new fork of the Codex session of the development (or in a new session), not in the session of the
document. It reads the document of the earlier session.

.PARAMETER TabColor
The color of the tab in Windows Terminal, as #RRGGBB. Default: #A0522D.

.PARAMETER NoLogin
Does not start EdiLogin when ediProd does not accept the sign-in of the edi CLI.

.PARAMETER Help
Shows this help.

.EXAMPLE
UatDoc -Task https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/ProcessTaskForJob/61be203e-a35e-431d-9da5-9eb378e3b66c
Codex writes the UAT document of the task in the pane below, and publishes it.

.EXAMPLE
[[command]] in ~\ediProd.toml: name = "UAT document", run = "UatDoc", args = ["-Task", "{TaskKey}"], for = "Task", mode = "tab", tabColor = "#A0522D", taskTypes = ["TLT", "TST"]
The command of board, GetWIs, and rboard for the test tasks: UatDoc runs in a new tab.

.EXAMPLE
UatDoc -Task 61be203e-a35e-431d-9da5-9eb378e3b66c -TestPlan
Codex writes only the plan of the manual tests of the development of the task, in the pane below.

.EXAMPLE
[[command]] in ~\ediProd.toml: name = "Manual test plan", run = "UatDoc", args = ["-Task", "{TaskKey}", "-TestPlan"], for = "Task", mode = "tab", tabColor = "#A0522D", taskTypes = ["TLT", "TST"]
The command of the plan of the manual tests. In rboard, a [[rboard.submenu]] table with main = "UAT document" and
more = ["Manual test plan"] puts it into the submenu of the command "UAT document".
#>

#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0)]
	[string]$Task,
	[switch]$TestPlan,
	[switch]$Update,
	[switch]$Fresh,
	[string]$TabColor = '#A0522D',
	[switch]$NoLogin,
	[Alias('h')]
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
$PSNativeCommandUseErrorActionPreference = $false
. (Join-Path $PSScriptRoot 'Common\common.ps1')

trap {
	# The lock file of the task: a run in the session of the user, such as typed in pwsh, would else keep it open.
	if ($script:taskLock) { $script:taskLock.Dispose() }
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 130 }
	Write-ErrorLine ("UatDoc: $($_.Exception.Message)")
	exit 1
}

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	return
}

$dash = [char]0x2014
$stateName = 'uat.json'
$publishScript = Join-Path $PSScriptRoot 'Common\UatPublish.ps1'
# The types of the test tasks for which UatDoc is made. Another task gets a warning.
$uatTaskTypes = 'TLT', 'TST'
# What a run writes: the UAT document, or with -TestPlan only the plan of the manual tests. Each has the template of its
# first message and of the message that continues it. sessions.prompts of uat.json names the first messages that the
# Codex session got: the document and the plan have one session.
$mode = if ($TestPlan) { 'plan' } else { 'document' }
$promptTemplates = @{
	document = [pscustomobject]@{ First = 'UAT document.md'; Continue = 'Continue UAT document.md'; File = 'Prompt' }
	plan = [pscustomobject]@{ First = 'UAT test plan.md'; Continue = 'Continue UAT test plan.md'; File = 'Prompt_TestPlan' }
}
# The Claude sessions that the prompt gives, the last changed ones, and the size below which a session tells nothing.
$claudeSessionLimit = 6
$claudeSessionMinBytes = 4KB

# ---- The state ----

function Read-UatState {
	param([string]$Folder)
	$path = Join-Path $Folder $stateName
	if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
	[IO.File]::ReadAllText($path) | ConvertFrom-Json -AsHashtable -DateKind String
}

function Save-UatState {
	param([string]$Folder, [System.Collections.IDictionary]$State)
	Write-AgentFile (Join-Path $Folder $stateName) (ConvertTo-Json -InputObject $State -Depth 10)
}

# The SHA-256 of the bytes of the document, as Common\UatPublish.ps1 counts it, or $null without the file.
function Get-UatDocumentHash {
	param([string]$Path)
	if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
	[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($Path))).ToLowerInvariant()
}

# The folder of the document of a workflow: the folder in UAT\ of the folder of the job whose uat.json has the workflow,
# or else a new folder with the name of the work.
function Get-UatFolder {
	param([string]$JobFolder, [string]$WorkflowKey, [string]$Name)
	$root = Join-Path $JobFolder 'UAT'
	foreach ($folder in @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue)) {
		$state = try { Read-UatState $folder.FullName } catch { $null }
		if ($state -and ([string]$state.workflow.key) -ieq $WorkflowKey) { return $folder.FullName }
	}
	$candidate = Join-Path $root $Name
	for ($copy = 2; Test-Path -LiteralPath (Join-Path $candidate $stateName); $copy++) { $candidate = Join-Path $root "$($Name)_$copy" }
	$candidate
}

# The path of a new document in the upload folder of the job: the job and the name of the work, and a number when the
# document of another workflow of the job has this path, such as for two workflows with the title of the job. Field is
# the field of uat.json with the path: document, or testPlan for the plan of the manual tests.
function Get-UatDocumentPath {
	param([string]$JobFolder, [string]$UploadFolder, [string]$Name, [string]$Field = 'document')
	$taken = @(foreach ($folder in @(Get-ChildItem -LiteralPath (Join-Path $JobFolder 'UAT') -Directory -ErrorAction SilentlyContinue)) {
		$state = try { Read-UatState $folder.FullName } catch { $null }
		if ($state -and $state[$Field]) { [string]$state[$Field] }
	})
	$path = Join-Path $UploadFolder "$Name.md"
	for ($copy = 2; $taken -contains $path; $copy++) { $path = Join-Path $UploadFolder "$Name $copy.md" }
	$path
}

# ---- The development ----

# The works of implementation (Impl) for the task, the last changed first: those of the workflow of the task, or else
# all works of implementation of the job. A design work (DBD) is not the development of the workflow.
function Find-UatWorks {
	param([string]$JobFolder, [string]$WorkflowKey)
	$works = @(Get-WorkRecords $JobFolder | Where-Object { ([string]$_.State.kind) -ne 'design' })
	$own = @($works | Where-Object { $WorkflowKey -in @($_.State.workflows | Where-Object { $_ } | ForEach-Object { ([string]$_.key).ToLowerInvariant() }) })
	if ($own.Count) { $own } else { $works }
}

# The Claude sessions of the works, the last changed first: the session of each work, and the other sessions in the
# project of its worktree, such as of an earlier round or of the fixes after a review.
function Find-UatClaudeSessions {
	param([object[]]$Works)
	$projects = Join-Path $(if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HOME '.claude' }) 'projects'
	$files = [ordered]@{}
	foreach ($work in $Works) {
		$worktree = [string]$work.State.worktree
		$own = Find-ClaudeSessionFile ([string]$work.State.sessions.Claude) $worktree
		if ($own) { $files[$own.FullName] = $own }
		if (-not $worktree) { continue }
		$project = Join-Path $projects ($worktree.TrimEnd('\', '/') -replace '[^A-Za-z0-9]', '-')
		foreach ($file in @(Get-ChildItem -LiteralPath $project -File -Filter '*.jsonl' -ErrorAction SilentlyContinue)) { $files[$file.FullName] = $file }
	}
	@($files.Values | Where-Object { $_.Length -ge $claudeSessionMinBytes } | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First $claudeSessionLimit)
}

# The text of a message of a Claude session: its text blocks, and in a message of Claude the files that its tools
# change.
function Get-ClaudeMessageText {
	param([object]$Content, [switch]$Edits)
	if ($Content -is [string]) { return $Content }
	@(foreach ($block in @($Content)) {
		if ($block.type -eq 'text' -and $block.text) { $block.text }
		elseif ($Edits -and $block.type -eq 'tool_use' -and $block.name -in 'Edit', 'Write', 'MultiEdit', 'NotebookEdit' -and $block.input.file_path) { "_$($block.name): ``$($block.input.file_path)``_" }
	}) -join "`n`n"
}

# Writes a short copy of a Claude session in Markdown: the messages of the user and of Claude without the tools, the
# answers of the tools, the messages of subagents, and the texts of the system. A session of some megabytes becomes some
# hundred kilobytes, which an agent can read.
function Write-ClaudeTranscript {
	param([IO.FileInfo]$Source, [string]$Target)
	$builder = [Text.StringBuilder]::new()
	$null = $builder.Append("# Claude session $($Source.BaseName)`n`nThe messages without the tools. The whole session: ``$($Source.FullName)``.`n")
	# Claude can write the file at the same time.
	$stream = [IO.FileStream]::new($Source.FullName, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
	try {
		$reader = [IO.StreamReader]::new($stream, [Text.Encoding]::UTF8)
		$last = $null
		while ($null -ne ($line = $reader.ReadLine())) {
			if (-not ($line.Contains('"type":"user"') -or $line.Contains('"type":"assistant"'))) { continue }
			if ($line.Contains('"type":"tool_result"') -or $line.Contains('"isSidechain":true') -or $line.Contains('"isMeta":true')) { continue }
			$entry = try { $line | ConvertFrom-Json -Depth 100 } catch { $null }
			if (-not $entry -or $entry.type -notin 'user', 'assistant' -or -not $entry.message) { continue }
			$text = ([string](Get-ClaudeMessageText $entry.message.content -Edits:($entry.type -eq 'assistant'))).Trim()
			# A text of the system, such as the output of a command of the user, starts with a tag.
			if (-not $text -or ($entry.type -eq 'user' -and $text.StartsWith('<'))) { continue }
			if ($entry.type -ne $last) {
				$time = try { ([datetime]$entry.timestamp).ToUniversalTime().ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture) } catch { $null }
				$null = $builder.Append("`n## $(if ($entry.type -eq 'user') { 'User' } else { 'Claude' })$(if ($time) { " ($time UTC)" })`n`n")
				$last = $entry.type
			}
			$null = $builder.Append("$text`n`n")
		}
	} finally {
		$stream.Dispose()
	}
	$null = New-Item -ItemType Directory -Force (Split-Path $Target)
	Write-AgentFile $Target $builder.ToString()
}

# ---- The prompt ----

# The context note, from the result of GetContext.
function Get-UatContextNote {
	param([string]$Number, [string]$ContextFolder)
	$file = if ($ContextFolder) { Join-Path $ContextFolder "$($Number -replace '\d+$')_Description.md" }
	if ($file -and (Test-Path -LiteralPath $file -PathType Leaf)) {
		"Контекст сохранён: ``$file`` (skill ``ediprod-wi-context``). Копии PR задачи, например спецификации и DBD, — в ``$(Join-Path (Split-Path $ContextFolder) 'GitHub.PRs')``."
	} else {
		"Контекст не сохранился: сохрани его командой ``GetContext $Number`` (skill ``ediprod-wi-context``)."
	}
}

function Get-UatWorksText {
	param([object[]]$Works, [object[]]$Investigations)
	$lines = @(
		foreach ($work in $Works) {
			$parts = @(
				"«$($work.State.title)»"
				if ($work.State.branch) { "ветка ``$($work.State.branch)``" }
				if ($work.State.worktree) { "рабочая копия ``$($work.State.worktree)``$(if (-not (Test-Path -LiteralPath ([string]$work.State.worktree) -PathType Container)) { ' (её уже нет)' })" }
			)
			"- ``$($work.Folder)``: $($parts -join ', ')."
		}
		foreach ($record in $Investigations) { "- Расследование задачи: ``$(Join-Path $record.Folder 'Investigation.md')``." }
	)
	if (-not $Works.Count) { $lines = @('Работ Impl для этой задачи нет: разработка шла без Impl. Найди её по PR задачи и по веткам с номером задачи.') + $lines }
	$lines -join "`n"
}

function Get-UatClaudeText {
	param([object[]]$Sessions)
	if (-not $Sessions.Count) { return 'Сессий Claude этой разработки не нашлось: опирайся на файлы работ и на PR.' }
	@(foreach ($session in $Sessions) { "- ``$($session.transcript)`` (сессия ``$($session.id)``, изменена $($session.changed) UTC)." }) -join "`n"
}

function Get-UatPullRequestsText {
	param([string[]]$Urls)
	if (-not $Urls.Count) { return 'В работах и в заметках задачи PR нет: найди их по контексту задачи или по веткам с номером задачи.' }
	"PR разработки:`n$(@($Urls | ForEach-Object { "- $_" }) -join "`n")"
}

function Get-UatWorktreeText {
	param([object]$Work)
	if (-not $Work) { return $null }
	$worktree = [string]$Work.State.worktree
	if (-not $worktree -or -not (Test-Path -LiteralPath $worktree -PathType Container)) { return 'Рабочей копии разработки уже нет: изменения смотри в PR (`gh pr diff`).' }
	$base = if ($Work.State.base) { ", база ``$($Work.State.base)``" }
	"Рабочая копия разработки: ``$worktree``, ветка ``$($Work.State.branch)``$base. Её ``git log`` и ``git diff`` от базы показывают изменения."
}

# What the document of the task has: no file, a file that is not published for the task, a changed file after its
# publish, or a published file that you change (-Update).
function Get-UatStatusText {
	param([System.Collections.IDictionary]$State, [string]$Hash, [string]$TaskKey)
	if (-not $Hash) { return 'Документа ещё нет.' }
	$own = @($State.published | Where-Object { $_ -and $_.task -eq $TaskKey }) | Select-Object -Last 1
	if (-not $own) {
		$earlier = @($State.published | Where-Object { $_ }) | Select-Object -Last 1
		if ($earlier) { return "Документ уже опубликован $($earlier.at) для прошлой задачи этого workflow. Это новая задача: сверь документ с изменениями после той публикации, обнови его и опубликуй для этой задачи." }
		return 'Файл документа уже есть от прежней сессии: прочитай его и доработай. Для этой задачи он ещё не опубликован.'
	}
	if ($own.hash -ne $Hash) { return "Документ изменился после публикации $($own.at): проверь его и опубликуй обновление." }
	"Документ опубликован $($own.at) (eDoc: $($own.link)), задача завершена. Я хочу изменить документ: жди моих указаний. После правки опубликуй обновление шагом публикации."
}

# What the plan of the manual tests has: no file, or a file of an earlier run. The plan follows a document that exists.
function Get-UatPlanStatusText {
	param([string]$Plan, [string]$Document)
	$text = if (Test-Path -LiteralPath $Plan -PathType Leaf) {
		'Файл плана уже есть от прежнего запуска: прочитай его и сверь с текущим состоянием разработки и задачи. Исправь то, что устарело, и скажи мне, что изменил. Затем жди моих указаний.'
	} else {
		'Плана ещё нет.'
	}
	if ($Document -and (Test-Path -LiteralPath $Document -PathType Leaf)) { $text += " Документ UAT этой разработки уже есть: ``$Document``. План должен покрывать сценарии его раздела How to test. Сам документ не меняй." }
	$text
}

# The note of the plan of the manual tests in the prompt of the document, or $null without the file of the plan.
function Get-UatPlanNote {
	param([string]$Plan)
	if (-not $Plan -or -not (Test-Path -LiteralPath $Plan -PathType Leaf)) { return $null }
	"План ручного тестирования этой разработки: ``$Plan``. Сценарии раздела How to test возьми из него: самые важные, по правилу о числе сценариев. Если в плане есть кейс с результатом ``failed``, не публикуй документ: сначала скажи мне."
}

function New-UatPrompt {
	param([string]$Name, [hashtable]$Values)
	Format-AgentTemplate ([IO.File]::ReadAllText((Join-Path $PSScriptRoot "Prompts\$Name"))) $Values
}

# ---- The top pane ----

# The rows of the top pane: the work item, the task, the workflow, the pull requests of the development, the worktree in
# which Codex runs, the file that the run writes, the other file when it exists, and the folder.
function Get-UatPaneLines {
	param([System.Collections.IDictionary]$State, [string]$Folder, [string]$Worktree, [switch]$Plan)
	$files = @(
		[pscustomobject]@{ Label = 'Document'; Path = [string]$State.document; Own = -not $Plan }
		[pscustomobject]@{ Label = 'Plan'; Path = [string]$State.testPlan; Own = [bool]$Plan }
	)
	@(
		[ordered]@{ label = 'Work item'; links = @($State.jobLink | Where-Object { $_ }); note = (@($State.job, $State.jobTitle) | Where-Object { $_ }) -join ' '; warn = $false }
		[ordered]@{ label = 'Task'; links = @($State.task.url | Where-Object { $_ }); note = "$($State.task.type) $($State.task.title)"; warn = $false }
		[ordered]@{ label = 'Workflow'; links = @(); note = [string]$State.workflow.title; warn = $false }
		foreach ($url in @($State.pullRequests | Where-Object { $_ })) { [ordered]@{ label = 'Pull request'; links = @([string]$url); note = ''; warn = $false } }
		if ($Worktree) { [ordered]@{ label = 'Worktree'; links = @(); note = $Worktree; warn = $false } }
		foreach ($file in $files) {
			if ($file.Own -or ($file.Path -and (Test-Path -LiteralPath $file.Path -PathType Leaf))) { [ordered]@{ label = $file.Label; links = @(); note = $file.Path; warn = $false } }
		}
		[ordered]@{ label = 'Folder'; links = @(); note = $Folder; warn = $false }
	)
}

# ---- Main ----

# Without Windows Terminal, the tab is not divided: Codex then runs in the console of UatDoc.
$terminal = Get-TerminalProgram
if (-not (Get-Command codex -ErrorAction SilentlyContinue)) { throw 'codex is not on PATH: UatDoc needs Codex.' }
foreach ($template in @($promptTemplates.Values | ForEach-Object { $_.First, $_.Continue })) {
	if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot "Prompts\$template") -PathType Leaf)) { throw "The prompt file $(Join-Path $PSScriptRoot "Prompts\$template") does not exist." }
}
if ($TestPlan -and $Update) { throw '-Update is for a published UAT document: it does not go with -TestPlan.' }
if (-not $Task) { throw 'Give the task: UatDoc -Task <the key or the ediProd link of a task>.' }
$taskId = ConvertTo-PaveTaskKey $Task
if (-not $taskId) { throw "'$Task' is not the key or the ediProd link of a task." }
if ($TabColor -notmatch '^#[0-9A-Fa-f]{6}\z') { throw '-TabColor must be a color as #RRGGBB, such as #A0522D.' }

$session = $null
$taskInfo = $null
try {
	Write-Host 'Reading the task from ediProd...' -ForegroundColor DarkGray
	for ($attempt = 0; -not $taskInfo; $attempt++) {
		if (-not $session) { $session = Open-PaveTaskSession -Command 'UatDoc' -NoLogin:$NoLogin }
		try {
			$taskInfo = Read-WorkTask $session $taskId
		} catch [System.UnauthorizedAccessException] {
			if ($_.Exception.Message -ne $paveSessionEnded -or $attempt -ge 1) { throw }
			Close-GlowSession $session
			$session = $null
		}
	}
} finally {
	if ($session) { Close-GlowSession $session }
}
$job = $taskInfo.Job
Write-Host "Task:     $($taskInfo.Type) $($taskInfo.Title)$(if ($taskInfo.Status) { " ($($taskInfo.Status))" })"
Write-Host "Workflow: $($taskInfo.Workflow.Title)"
Write-Host "Job:      $($job.Number) $($job.Title)"
if ($taskInfo.Type -notin $uatTaskTypes) { Write-AgentNotice "UatDoc is for the test tasks $($uatTaskTypes -join ' and '): this task is $($taskInfo.Type). UatDoc goes on." }

# Two runs for the same task would write the same document beside each other: each run keeps the lock file of the task
# in the temp folder open until it ends. A lock file that a clean-up removes at the same time gives access denied: it
# also counts as taken. The clean-up removes the lock files of earlier runs 30 days after their last run, as Split-AgentTab
# does in a tab that it divides.
Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -File -Filter 'uatdoc-task-*.lock' -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-30) } | Remove-Item -ErrorAction SilentlyContinue
$lockPath = Join-Path ([IO.Path]::GetTempPath()) "uatdoc-task-$taskId.lock"
$script:taskLock = try { [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None) } catch [IO.IOException], [UnauthorizedAccessException] { $null }
if (-not $script:taskLock) { throw 'Another UatDoc runs for this task: continue there, or close it and start again.' }
try { [IO.File]::SetLastWriteTimeUtc($lockPath, [datetime]::UtcNow) } catch { }

$lines = $null
$panes = $null
$prepared = $false
try {
	$jobFolder = Get-JobFolder $job.Number $job.Title
	$workTitle = Get-WorkTitle $taskInfo
	$folderName = ConvertTo-AgentWorkName $workTitle
	if (-not $folderName) { $folderName = ConvertTo-AgentWorkName "$($taskInfo.Type) $($taskInfo.Title)" }
	$folder = Get-UatFolder $jobFolder $taskInfo.Workflow.Key $folderName
	$state = Read-UatState $folder
	$hash = Get-UatDocumentHash $(if ($state) { [string]$state.document })

	# ---- A published document ----
	# The plan of the manual tests can change also after the publish of the document.
	$published = if ($state -and $hash -and -not $TestPlan) { @($state.published | Where-Object { $_ -and $_.task -eq $taskId -and $_.hash -eq $hash }) | Select-Object -Last 1 }
	if ($published -and -not $Update) {
		Write-Host 'The UAT document is published for this task, and has not changed since.' -ForegroundColor Green
		Write-Host "Document: $($state.document)"
		Write-Host "eDoc:     $($published.link)"
		Write-Host "Job:      $($state.jobLink)"
		Write-Host 'UatDoc -Task <task> -Update continues the session for a change of the document.' -ForegroundColor DarkGray
		$script:taskLock.Dispose()
		$script:taskLock = $null
		exit 0
	}
	if ($state) {
		$open = @(Get-OpenAgentSessions @([string]$state.sessions.Codex))
		if ($open.Count) { throw "Another pane runs the Codex session of this document ($($open -join ', ')): continue there, or close it." }
	}

	$contextRun = Start-AgentBackground 'GetContext.ps1' @($job.Number, '-NoLogin')
	Invoke-AgentTakeTask $taskId 'UatDoc'

	# ---- The development ----
	$works = @(Find-UatWorks $jobFolder $taskInfo.Workflow.Key)
	$work = $works | Select-Object -First 1
	$worktreeWork = $works | Where-Object { $_.State.worktree -and (Test-Path -LiteralPath ([string]$_.State.worktree) -PathType Container) } | Select-Object -First 1
	$null = New-Item -ItemType Directory -Force $folder
	$directory = if ($worktreeWork) { [string]$worktreeWork.State.worktree } else { $folder }
	$investigations = @(Get-InvestigationRecords $jobFolder | Where-Object { $_.State.coverage -ne 'workflow' -or ([string]$_.State.workflow.key) -ieq $taskInfo.Workflow.Key } | Where-Object { Test-Path -LiteralPath (Join-Path $_.Folder 'Investigation.md') -PathType Leaf })
	$claudeSessions = @(foreach ($file in @(Find-UatClaudeSessions $works)) {
		$transcript = Join-Path $folder "Claude\$($file.BaseName).md"
		Write-ClaudeTranscript $file $transcript
		[ordered]@{ id = $file.BaseName; file = $file.FullName; transcript = $transcript; changed = $file.LastWriteTimeUtc.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture) }
	})
	$pullRequests = @(@(
		foreach ($item in $works) {
			$item.State.pullRequest
			foreach ($more in @($item.State.moreRepositories | Where-Object { $_ })) { $more.pullRequest }
		}
		foreach ($link in @($taskInfo.PullRequests)) { $link.Url }
	) | Where-Object { $_ } | ForEach-Object { [string]$_ } | Select-Object -Unique)

	# ---- The session of Codex ----
	# Before the wait for the context: the pane of Codex gets the session when the tab divides.
	$title = "$($job.Number) $dash UAT: $workTitle"
	$continues = $state -and -not $Fresh -and (Test-CodexSessionFile ([string]$state.sessions.Codex))
	# The first messages that the session got. A state of an earlier version of UatDoc has no list: its session got only
	# the document. An empty list is of a run that stopped before Codex got its message.
	$prompts = @(if ($continues) { $state.sessions.prompts | Where-Object { $_ } | ForEach-Object { [string]$_ } })
	if ($continues -and -not $state.sessions.Contains('prompts')) { $prompts = @('document') }
	$knows = $mode -in $prompts
	$from = $null
	if ($continues) {
		$codexSession = [pscustomobject]@{ id = [string]$state.sessions.Codex; forked = $false; error = $null }
		Write-Host "Codex continues the session of the document: $($codexSession.id)" -ForegroundColor DarkGray
	} else {
		$development = @($works | ForEach-Object { [string]$_.State.sessions.Codex } | Where-Object { $_ -and (Test-CodexSessionFile $_) })[0]
		$codexSession = New-AgentCodexSession $directory $title $development
		if ($codexSession.error) { Write-AgentNotice "UatDoc: $($codexSession.error)" }
		if ($codexSession.forked) { $from = $development }
		Write-Host $(if ($from) { "Codex continues in a fork of the session of the development: $from" } else { 'Codex starts a new session.' }) -ForegroundColor DarkGray
	}

	# ---- The state ----
	$now = Get-AgentNow
	$uploadFolder = Get-InvestigationUploadFolder $job.Number
	if (-not $state) {
		$document = Get-UatDocumentPath $jobFolder $uploadFolder (ConvertTo-InvestigationFileName "$($job.Number) UAT - $workTitle")
		$state = [ordered]@{
			schemaVersion = 1
			kind = 'uat'
			createdAt = $now
			title = $title
			job = $job.Number
			jobKey = $job.Key
			jobTitle = $job.Title
			jobLink = $job.Link
			workflow = [ordered]@{ key = $taskInfo.Workflow.Key; title = $taskInfo.Workflow.Title }
			document = $document
			tasks = @()
			uploads = @()
			published = @()
			resumedAt = @()
		}
	}
	# The plan of the manual tests is beside the document. A state of an earlier version of UatDoc gets its path here.
	if (-not $state.testPlan) { $state.testPlan = Get-UatDocumentPath $jobFolder $uploadFolder (ConvertTo-InvestigationFileName "$($job.Number) Test plan - $workTitle") 'testPlan' }
	$state.task =[ordered]@{ key = $taskId; type = $taskInfo.Type; title = $taskInfo.Title; url = $taskInfo.Url; sequence = $taskInfo.Sequence }
	if ($taskId -notin @($state.tasks | Where-Object { $_ } | ForEach-Object { $_.key })) {
		$state.tasks = @(@($state.tasks | Where-Object { $_ }) + [ordered]@{ key = $taskId; type = $taskInfo.Type; title = $taskInfo.Title; url = $taskInfo.Url; at = $now })
	}
	$state.directory = $directory
	$state.works = @($works | ForEach-Object { $_.Folder })
	$state.claudeSessions = $claudeSessions
	$state.pullRequests = $pullRequests
	# The line State of the top pane and rboard show the phase: Common\UatPublish.ps1 sets published.
	$state.phase = if ($TestPlan) { 'test plan' } else { 'document' }
	# The list of the first messages gets the message of this run when Codex gets it: a run can stop before that.
	$state.sessions = [ordered]@{ Codex = $codexSession.id; from = $(if ($continues) { $state.sessions.from } else { $from }); prompts = @($prompts) }
	if ($continues) { $state.resumedAt = @(@($state.resumedAt | Where-Object { $_ }) + $now) }
	Save-UatState $folder $state

	# ---- The tab ----
	# Codex alone goes below this pane, in the worktree of the work, or else in the folder of the document.
	$tabTitle = if ($TestPlan) { "$($job.Number) $dash Test plan: $workTitle" } else { $title }
	$lines = @(Get-UatPaneLines $state $folder $(if ($worktreeWork) { $directory }) -Plan:$TestPlan)
	$codexArguments = if ($codexSession.id) { @('resume') + $codexAgentOptions + @('-C', $directory, $codexSession.id) } else { $codexAgentOptions + @('-C', $directory) }
	if ($terminal) {
		$panes = Split-AgentTab -Terminal $terminal -Title $tabTitle -Directory $directory -ClaudeCommand (@('codex') + $codexArguments) -Rows ($lines.Count + 3) -TabColor $TabColor -Program 'UatDoc' -Waiting 'the context of the job'
	}

	# ---- The context ----
	$contextFolder = Get-AgentResultFolder (Wait-AgentBackground $contextRun "GetContext $($job.Number)")
	if (-not $contextFolder) { Write-AgentNotice 'GetContext did not save the context: Codex saves it.' }
	$state.contextNote = Get-UatContextNote $job.Number $contextFolder

	# ---- The prompt ----
	# A new state can find a file of an earlier folder at the path of the document.
	$hash = Get-UatDocumentHash $state.document
	$values = @{
		NAME = $workTitle
		TASK = "$($taskInfo.Type) «$($taskInfo.Title)», $($taskInfo.Url)"
		JOB = "$($job.Number) «$($job.Title)», $($job.Link)"
		WORKFLOW = $taskInfo.Workflow.Title
		DOCUMENT = $state.document
		PLAN = $state.testPlan
		STATUS = if ($TestPlan) { Get-UatPlanStatusText $state.testPlan $state.document } else { @(@(Get-UatStatusText $state $hash $taskId) + @(Get-UatPlanNote $state.testPlan) | Where-Object { $_ }) -join ' ' }
		CONTEXT = $state.contextNote
		PUBLISH = "pwsh -NoProfile -File $(ConvertTo-AgentQuoted $publishScript) -Folder $(ConvertTo-AgentQuoted $folder)$(if ($NoLogin) { ' -NoLogin' })"
	}
	$templates = $promptTemplates[$mode]
	$prompt = if ($knows) {
		New-UatPrompt $templates.Continue $values
	} else {
		$writes = if ($TestPlan) { 'план ручного тестирования' } else { 'документ UAT' }
		$values.SESSION = if ($prompts.Count) {
			# The session of the other file of this folder: the plan after the document, or the document after the plan.
			"В этой сессии ты уже писал $(if ($TestPlan) { 'документ UAT' } else { 'план ручного тестирования' }) этой разработки. Источники ниже ты уже читал: перечитай то, что изменилось. Теперь задача другая — ${writes}: для неё действуют правила этого сообщения."
		} elseif ($state.sessions.from) {
			"Это копия твоей сессии, в которой ты участвовал в разработке этой задачи: её история — твоя память о разработке. Сейчас ты пишешь ${writes}: правила этого сообщения заменяют правила разработки, код и ветки не меняются."
		} else {
			'Это новая сессия: памяти о разработке у тебя нет. Восстанови картину по источникам ниже.'
		}
		$values.WORKS = Get-UatWorksText $works $investigations
		$values.CLAUDE = Get-UatClaudeText $claudeSessions
		$values.PULL_REQUESTS = Get-UatPullRequestsText $pullRequests
		$values.WORKTREE = Get-UatWorktreeText $(if ($worktreeWork) { $worktreeWork } else { $work })
		New-UatPrompt $templates.First $values
	}
	Write-AgentFile (Join-Path $folder "$($templates.File)$(if ($knows) { '_Continue' }).md") $prompt
	if ($panes) { Start-AgentPanes $panes $prompt $null $null }
	$state.sessions.prompts = @(@($prompts) + $mode | Select-Object -Unique)
	Save-UatState $folder $state
	$prepared = $true
} finally {
	# A problem or Ctrl+C before Codex: Ctrl+C runs no catch block and no trap. The pane of Codex must not start without
	# its message, and the lock must not stay.
	if (-not $prepared) {
		if ($panes) { Stop-AgentPanes $panes 'UatDoc' }
		if ($script:taskLock) { $script:taskLock.Dispose(); $script:taskLock = $null }
	}
}

# ---- Codex ----
try {
	if ($panes) {
		Write-Host 'UatDoc: Codex works in the pane below.' -ForegroundColor DarkGray
		# The line State of the top pane tells the phase and whether Codex works or waits for you. rboard shows the state on
		# the card of the task (Common\RunState.ps1).
		$watch = New-AgentPaneWatch -CodexSession $codexSession.id -StateFile (Join-Path $folder $stateName) -Command 'UatDoc' -Job $job.Number -Task $taskId -Title $tabTitle -Folder $folder
		if (-not (Wait-AgentPaneLinks $lines 'UatDoc' $watch)) { Show-AgentPaneLines $lines }
	} else {
		# A Windows Terminal without wt on PATH: the title and the color of the tab, as Split-AgentTab sets them.
		if ($env:WT_SESSION) {
			try { $Host.UI.RawUI.WindowTitle = $tabTitle } catch { }
			Set-AgentTabColor $TabColor
		}
		Show-AgentPaneLines $lines
		# Codex runs in this console, in a statement of the script: output that a variable or a function takes would go into
		# a pipe, and the screen of Codex would not work.
		$arguments = @($codexArguments) + @($prompt)
		& codex @arguments
	}
} finally {
	# Also after Ctrl+C, which runs no trap: UatDoc typed in a shell would keep the lock until the shell ends.
	if ($script:taskLock) { $script:taskLock.Dispose(); $script:taskLock = $null }
}

# ---- The result ----
$state = Read-UatState $folder
Write-Host ''
if ($TestPlan) {
	if (Test-Path -LiteralPath ([string]$state.testPlan) -PathType Leaf) {
		Write-Host "Plan:     $($state.testPlan)"
	} else {
		Write-Host 'The plan of the manual tests is not written: UatDoc -Task <task> -TestPlan continues the session.' -ForegroundColor Yellow
	}
	Write-Host 'This run publishes nothing and does not complete the task: UatDoc -Task <task> writes and publishes the UAT document.' -ForegroundColor DarkGray
	exit 0
}
$last = @($state.published | Where-Object { $_ -and $_.task -eq $taskId }) | Select-Object -Last 1
Write-Host "Document: $($state.document)"
if ($last) {
	Write-Host "eDoc:     $($last.link)"
	Write-Host "Job:      $($state.jobLink)"
} else {
	Write-Host 'The document is not published for this task: UatDoc -Task <task> continues the session.' -ForegroundColor Yellow
}
exit 0
