<#
.SYNOPSIS
Divides the current terminal tab into panes in which Codex and Claude investigate an ediProd task together.

.DESCRIPTION
An investigation finds the cause of the problem of an ediProd job, or collects the data for the statement of a job
before its implementation, such as for an Investigation task (INV) on a board. Start it in one of two ways:
  - Investigate -Task <task>: reads the task, its workflow, and its job from ediProd, and starts GetContext. When the
    workflow of the task has an investigation (Investigation\ in the folder of the job), it continues it; else it starts
    a new one. It takes the task with TakeTask, as AspectReview and Impl do.
  - Investigate <folder>: continues an investigation, from its folder or from the folder of its job.

Coverage: when the job has more than one coding workflow (with a CDF, COD, or CDU task), such as the chunks of a
Detailed Build Design, the investigation covers only the part of the statement for the workflow of its task, and the
statement lists the other workflows and the objectives of their chunks. Else it covers the whole job. The report, its
file, and its block in ediProd name the workflow then.

A new investigation gets the statement from the task: its notes, and the goal. Investigate asks whether you want to add
text to it in micro. -Repository prepares repositories before the agents start; the agents prepare others themselves
(Common\InvestigateJob.ps1 repo): a repository without a clone gets a clone in the folder of its owner, each gets a
fetch, and a clean main copy on its main branch gets a fast-forward, but not in a repository with a baseline, such as
CargoWise. A main copy on another branch or with changes stays as it is: Investigate, or the agent, asks you whether the
agents read origin/<main branch> through git, or the working copy as it is.

The folder of the investigation is Investigation\<name> in the folder of the job in %TMP%\ediProd.WIs, next to Context\
of GetContext. It holds Task.md (the statement), investigation.json (the state), Scope.md, the findings and the checks
of each agent, the report Investigation.md, Brief.md, Questions.md, Journal.md, and Artifacts\.

The tab: this pane stays on the top with the links and the phase. Its row State tells whether each agent works or waits
for you, and the pane rings the bell of the terminal when an agent begins to wait for you (bellStyle of the profile of
Windows Terminal sets how). Below it, Codex is on the left and Claude on the right, both in the folder of the
investigation. Claude runs with Claude in Chrome (--chrome): Codex asks it for the browser through a step.
The phases (Common\InvestigateStep.ps1):
  1. Scope: Codex writes the goal, the questions, the part of the statement of this workflow, and the sources; Claude
     agrees or objects.
  2. Investigation: each agent investigates alone, with the code of the clones, Elastic and Kibana, ediProd, GitHub,
     Teams, and the browser, and writes its findings with evidence. The agents read without a question, and change or
     send nothing.
  3. Check: each agent checks the findings of the other.
  4. Report: Codex writes the report in English, its brief, and the drafts of questions to colleagues; Claude agrees or
     objects.
  5. Done: Codex shows you the result. After your yes, Common\InvestigateJob.ps1 publish puts the report into the
     description of the work item and into the notes of the task, and into eDocs as a file when it is long, with the
     artifacts that it names. You send the questions to colleagues yourself.

Rounds: an investigation that is done or published can continue in a new round, such as after the answers of colleagues.
First, Investigate asks whether to start the new round; -NewRound starts it without the question. In a new round,
Investigate asks for the new information in micro, and moves the files of the round into Rounds\<n>. The agents start at
the scope again, in the same sessions. -Continue continues the done or published round without the question. For a task
that is new to the investigation, Investigate asks also with -Continue. Do not give -Continue with -NewRound. A round
that is not finished continues in its sessions with Prompts\Continue investigation.md. The sessions continue whenever
their files exist; -Fresh starts new sessions, which read the files of the investigation.

Impl: an implementation of the same workflow (or of a job with a whole-job investigation) gets the report and the files
of the investigation in its statement, and its first work continues in the sessions of the investigation. A later
investigation of that workflow then continues in forks of those sessions. With Impl -Fresh, the first work starts new
sessions, which read the files of the investigation.

The tab is purple (#9370DB), or has the color "investigate" of the [tabColors] table in ~\ediProd.toml.

Exit codes:
  0    Investigate divided the tab and gave the agents their prompts.
  1    A value is not valid, you stopped Investigate, or it could not divide the tab or prepare the investigation.
       With -Continue, Investigate also stops when another tab of Investigate has the same task.
  130  Ctrl+C stopped Investigate.

.PARAMETER Folder
The folder of an investigation to continue, or the folder of its job.

.PARAMETER Task
The ediProd task of the investigation: its key (a GUID) or its ediProd link, which contains /ProcessTaskForJob/<key>.

.PARAMETER NewRound
Starts a new round of an investigation that continues, also when its round is not finished.

.PARAMETER Continue
Continues the round of an investigation that is done or published, without the question whether to start a new round.
For a task that is new to the investigation, Investigate asks also with -Continue. Do not give it with -NewRound. With
-Task, Investigate stops while another tab of Investigate has the same task.

.PARAMETER Fresh
Starts new sessions of the agents for an investigation that continues.

.PARAMETER Repository
The repositories to prepare before the agents start: names of the default owner, owner/name, or GitHub links.

.PARAMETER Statement
A file with the statement of a new investigation, or with the new information of a new round. Investigate then does not
open the editor.

.PARAMETER ConfigFile
The settings file with the [tabColors] table. Default: ~\ediProd.toml.

.PARAMETER NoLogin
Does not start EdiLogin when ediProd does not accept the sign-in of the edi CLI.

.PARAMETER Help
Shows this help.

.EXAMPLE
Investigate -Task https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/ProcessTaskForJob/61be203e-a35e-431d-9da5-9eb378e3b66c
Starts or continues the investigation of the task, and divides the current tab.

.EXAMPLE
[[command]] in ~\ediProd.toml: name = "Investigate", run = "Investigate", args = ["-Task", "{TaskKey}", "-Continue"], for = "Task", mode = "tab", tabColor = "investigate", key = ["u", "г"], taskTypes = ["INV"]
The command of board, GetWIs, and rboard for the investigation tasks: Investigate runs in a new tab, which it divides.
It continues an investigation without the question about a new round. A second command with -NewRound in place of
-Continue starts a new round with new information. A third command with -Continue -Fresh continues the investigation in
new sessions.

.EXAMPLE
Investigate C:\Users\me\AppData\Local\Temp\ediProd.WIs\WI01234567_Name -NewRound
Continues the investigation of the job in a new round, with the new information that you write in micro.
#>

#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0)]
	[string]$Folder,
	[string]$Task,
	[switch]$NewRound,
	[switch]$Continue,
	[switch]$Fresh,
	[string[]]$Repository,
	[string]$Statement,
	[string]$ConfigFile = [IO.Path]::Combine($HOME, 'ediProd.toml'),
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
	Write-ErrorLine ("Investigate: $($_.Exception.Message)")
	exit 1
}

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	return
}
if ($Continue -and $NewRound) { throw 'Give -Continue or -NewRound, not both.' }

$utf8 = [Text.UTF8Encoding]::new($false)
$pwsh = (Get-Process -Id $PID).Path
$dash = [char]0x2014
$stepScript = Join-Path $PSScriptRoot 'Common\InvestigateStep.ps1'
$jobScript = Join-Path $PSScriptRoot 'Common\InvestigateJob.ps1'
$hookScript = Join-Path $PSScriptRoot 'Common\InvestigateHook.ps1'
$editorHint = '<!-- Write above this line. Save with Ctrl+S and close with Ctrl+Q. Investigate removes this line; without text, it stops. -->'
# The files of a round: Investigate moves them into Rounds\<n> when the next round starts. Scope.md stays, with a copy in
# Rounds\<n>: the agents change it for the new round.
$roundFiles = 'Task.md', 'ScopeNotes_Claude.md', 'Findings_Codex.md', 'Findings_Claude.md', 'Challenge_Codex.md', 'Challenge_Claude.md', 'Investigation.md', 'Brief.md', 'Questions.md', 'ReportNotes_Claude.md', 'Requests_Codex.md', 'Answers_Claude.md'

# ---- Folders ----

# The folder of an investigation from a path: the folder itself when it has investigation.json, else an investigation in
# its Investigation\ folder, such as of a job. With more investigations, Investigate asks which one.
function Resolve-InvestigationFolder {
	param([string]$Path)
	$full = (Resolve-Path -LiteralPath $Path).ProviderPath.TrimEnd('\', '/')
	if (Test-Path -LiteralPath (Join-Path $full 'investigation.json') -PathType Leaf) { return $full }
	$records = @(Get-InvestigationRecords $full)
	if (-not $records.Count) { throw "$full has no investigation: give the folder of an investigation, with investigation.json, or of its job." }
	if ($records.Count -eq 1) { return $records[0].Folder }
	for ($index = 0; $index -lt $records.Count; $index++) {
		Write-Host "  $($index + 1). $(Split-Path $records[$index].Folder -Leaf)  (round $($records[$index].State.round), $($records[$index].State.phase))"
	}
	while ($true) {
		$answer = Read-AgentAnswer 'Investigation [1]'
		if (-not $answer) { $answer = '1' }
		if ($answer -match '^\d+$' -and [int]$answer -ge 1 -and [int]$answer -le $records.Count) { return $records[[int]$answer - 1].Folder }
		if (Test-AgentNoMoreAnswers $answer) { throw "Give a number from 1 to $($records.Count)." }
		Write-AgentNotice "Give a number from 1 to $($records.Count)."
	}
}

# ---- Statement ----

# The statement of a new investigation from its task: the goal, the task, and its notes. The sections of the coverage and
# of the context come after GetContext (Get-CoverageSection, Get-ContextSection).
function New-InvestigationStatement {
	param([object]$TaskInfo)
	$lines = [System.Collections.Generic.List[string]]::new()
	$lines.Add("Расследуй задачу $($TaskInfo.Job.Number) «$($TaskInfo.Job.Title)», workflow «$($TaskInfo.Workflow.Title)».")
	$lines.Add('')
	$lines.Add("- Задача ediProd: $($TaskInfo.Type) «$($TaskInfo.Title)», $($TaskInfo.Url).")
	$lines.Add('- Цель — одна из двух, определи её по постановке: установить причину проблемы, которая описана в задаче, или собрать данные по постановке задачи перед её реализацией.')
	$lines.Add('- Постановка — в описании, переписке, заметках и eDocs задачи и в спецификации, если она есть: см. раздел «Контекст».')
	if ($TaskInfo.Notes) {
		$lines.Add('')
		$lines.Add('## Заметки задачи')
		$lines.Add('')
		$text = [string]$TaskInfo.Notes
		$lines.Add($(if ($text.Length -gt 8000) { "$($text.Substring(0, 8000).TrimEnd())`n…(дальше — в контексте задачи)" } else { $text }))
	}
	$lines -join "`n"
}

# The text of a statement: the file of -Statement, else the Initial text, which you can add to in micro.
function Read-StatementText {
	param([string]$Path, [string]$Initial, [string]$Question)
	if ($Statement) { return ([IO.File]::ReadAllText((Resolve-Path -LiteralPath $Statement).ProviderPath)).Trim() }
	if ($Initial -and -not (Read-AgentYesNo $Question $false)) { return $Initial.Trim() }
	Read-AgentText $Path $Initial $editorHint
}

# The coverage of the investigation from the coding workflows of the job: Coverage (workflow or job), the workflows, and
# the section "## Границы" of the statement with the objectives of the chunks.
function Get-Coverage {
	param([object]$Workflow, [string]$ContextFolder, [string]$JobFolder)
	$workflows = if ($ContextFolder) { @(Get-JobCodingWorkflows (Join-Path $ContextFolder 'context.json')) } else { @() }
	$key = ([string]$Workflow.Key).ToLowerInvariant()
	$coverage = if ($workflows.Count -gt 1 -and $key -in @($workflows | ForEach-Object Key)) { 'workflow' } else { 'job' }
	$chunks = Get-JobChunks $JobFolder
	$section = if ($coverage -eq 'workflow') {
		@(
			'## Границы'
			''
			"У задачи несколько workflow с реализацией. Это расследование — только для workflow «$($Workflow.Title)»:"
			foreach ($item in $workflows) {
				$chunk = $chunks[$item.Key]
				"- «$($item.Title)»$(if ($item.Key -eq $key) { ' — это расследование' })$(if ($chunk.Objective) { ". Цель чанка: $($chunk.Objective)" })$(if (@($chunk.DependsOn).Count) { " Зависит от: $(@($chunk.DependsOn | ForEach-Object { "«$_»" }) -join ', ')." })"
			}
			''
			"Расследуй только то, что относится к workflow «$($Workflow.Title)». Остальное — работа других workflow: отметь в Scope.md, что к ним относится, и не расследуй."
		) -join "`n"
	} else {
		@('## Границы', '', 'Расследование охватывает всю задачу: у неё один workflow с реализацией или ни одного.') -join "`n"
	}
	[pscustomobject]@{ Coverage = $coverage; Workflows = @($workflows | ForEach-Object { [ordered]@{ key = $_.Key; title = $_.Title } }); Section = $section }
}

# The context note for the prompts and the section "## Контекст" of the statement, from the result of GetContext.
function Get-ContextInfo {
	param([string]$Number, [string]$ContextFolder)
	$file = if ($ContextFolder) { Join-Path $ContextFolder "$($Number -replace '\d+$')_Description.md" }
	$note = if ($file -and (Test-Path -LiteralPath $file -PathType Leaf)) {
		"контекст сохранён: ``$file`` (skill ``ediprod-wi-context``). Копии PR задачи, например спецификации и DBD, — в ``$(Join-Path (Split-Path $ContextFolder) 'GitHub.PRs')``."
	} else {
		"контекст не сохранился: сохрани его командой ``GetContext $Number`` (skill ``ediprod-wi-context``)."
	}
	[pscustomobject]@{ Note = $note; Section = (@('## Контекст', '', "- $($Number): $note") -join "`n") }
}

# ---- Repositories ----

# Prepares the repositories of -Repository before the agents start. A main copy on another branch or with changes stays
# as it is: you choose how the agents read it, or that they prepare it later. Returns the entries of the state.
function Initialize-StartRepositories {
	param([string[]]$Names)
	@(foreach ($name in @($Names | ForEach-Object { $_ -split '[,;\s]+' } | Where-Object { $_ })) {
		$result = Initialize-InvestigationRepository $name
		if ($result.Ask) {
			Write-Host ($result.Ask -replace ' \(-Use \w+\)', '' -replace '3\. Я сам переключу клон, потом снова подготовь репозиторий\.', '3. Пропустить: я переключу клон, а агенты подготовят его потом.') -ForegroundColor Cyan
			$use = $null
			while (-not $use) {
				$typed = Read-AgentAnswer 'How do the agents read it [1]'
				$answer = if ($typed) { $typed } else { '1' }
				$use = switch ($answer) { '1' { 'origin' } '2' { 'current' } '3' { 'skip' } }
				if (-not $use) {
					if (Test-AgentNoMoreAnswers $typed) { throw 'Give 1, 2, or 3.' }
					Write-AgentNotice 'Give 1, 2, or 3.'
				}
			}
			if ($use -eq 'skip') { continue }
			$result = Initialize-InvestigationRepository $name $use
		}
		Write-Host (Format-InvestigationRepository $result.Entry) -ForegroundColor DarkGray
		$result.Entry
	})
}

function Get-RepositoriesText {
	param([System.Collections.IDictionary]$State)
	$entries = @($State.repositories | Where-Object { $_ })
	if (-not $entries.Count) { return 'Репозитории ещё не подготовлены: шаги скажут, как подготовить те, что нужны.' }
	"Подготовленные репозитории (код в них только читай):`n$(@($entries | ForEach-Object { "  - $(Format-InvestigationRepository $_)" }) -join "`n")"
}

# ---- Sessions and prompts ----

function Invoke-Step {
	param([string[]]$Arguments)
	$output = @(& $pwsh -NoProfile -NonInteractive -File $stepScript @Arguments 2>&1 | ForEach-Object { "$_" })
	[pscustomobject]@{ Code = $LASTEXITCODE; Text = ($output -join "`n").Trim() }
}

# The command of the Claude pane: a new named session, the session that continues, or a fork of an earlier session, with
# Claude in Chrome and the hooks of Investigate. The option of claude takes the words after it until the next option:
# --settings comes last, and the prompt after it.
function Get-ClaudeCommand {
	param([string]$Mode, [string]$SessionId, [string]$From, [string]$Title, [string]$SettingsFile)
	switch ($Mode) {
		'resume' { @('claude', '--resume', $SessionId, '--chrome', '--settings', $SettingsFile) }
		'fork' { @('claude', '--resume', $From, '--fork-session', '--session-id', $SessionId, '-n', $Title, '--chrome', '--settings', $SettingsFile) }
		default { @('claude', '--session-id', $SessionId, '-n', $Title, '--chrome', '--settings', $SettingsFile) }
	}
}

# Divides the tab in which Investigate runs (Split-AgentTab): this pane stays on the top; Codex goes below it on the left,
# and Claude on the right, both in the folder of the investigation. Returns the start files, Left and Right.
function Split-InvestigationTab {
	param([string]$Title, [string]$Directory, [string[]]$ClaudeCommand, [int]$Rows)
	Split-AgentTab -Terminal $terminal -Title $Title -Directory $Directory -CodexCommand (@('codex') + $codexAgentOptions) -CodexResume (@('resume') + $codexAgentOptions) -ClaudeCommand $ClaudeCommand -Rows $Rows -TabColor $tabColors.Investigate -Program 'Investigate' -Waiting 'the context of the job'
}

# The rows of the top pane: the work item, the task, the workflow, the repositories, the report, and the folder.
function Get-PaneLines {
	param([System.Collections.IDictionary]$State, [string]$InvestigationFolder)
	$task = @($State.tasks | Where-Object { $_ }) | Select-Object -Last 1
	@(
		if ($State.job) { [ordered]@{ label = 'Work item'; links = @($State.jobLink | Where-Object { $_ }); note = (@($State.job, $State.jobTitle) | Where-Object { $_ }) -join ' '; warn = $false } }
		if ($task) { [ordered]@{ label = 'Task'; links = @($task.url | Where-Object { $_ }); note = "$($task.type) $($task.title)$(if ([int]$State.round -gt 1) { ", round $($State.round)" })"; warn = $false } }
		if ($State.coverage -eq 'workflow') { [ordered]@{ label = 'Workflow'; links = @(); note = $State.workflow.title; warn = $false } }
		foreach ($entry in @($State.repositories | Where-Object { $_ })) { [ordered]@{ label = 'Repository'; links = @(); note = "$($entry.repository)  $($entry.path)  $($entry.ref)"; warn = $false } }
		[ordered]@{ label = 'Report'; links = @(); note = (Join-Path $InvestigationFolder 'Investigation.md'); warn = $false }
		[ordered]@{ label = 'Folder'; links = @(); note = $InvestigationFolder; warn = $false }
	)
}

# The section of the first message of a new session of an investigation that has history.
function Get-HandoffText {
	param([string]$InvestigationFolder, [string]$Extra)
	$files = @(Get-InvestigationFiles $InvestigationFolder)
	if (-not $files.Count -and -not $Extra) { return $null }
	# A fork keeps the memory of the session: Extra tells what it did after the investigation, and the files are a reminder.
	@(
		if ($Extra) { $Extra }
		if ($files.Count) {
			if ($Extra) { 'Файлы расследования, по которым сверь, что изменилось:' } else { 'Это новая сессия для расследования, которое уже шло: памяти прежних сессий у тебя нет. Прежде чем действовать, восстанови картину по файлам папки расследования:' }
			foreach ($file in $files) { "- ``$file``" }
		}
	) -join "`n"
}

# The first message of an agent: the whole template, or Prompts\Continue investigation.md for a session that continues.
function New-AgentPrompt {
	param([System.Collections.IDictionary]$State, [string]$InvestigationFolder, [string]$Agent, [bool]$Continue, [string]$Handoff, [string]$RoundText)
	$status = Invoke-Step @('status', '-Folder', $InvestigationFolder, '-Agent', $Agent, '-Preview')
	$start = if ($status.Code -eq 0) { $status.Text } else { "Выполни ``InvestigateStep status``: $($status.Text)" }
	$coverage = if ($State.coverage -eq 'workflow') { "Только workflow «$($State.workflow.title)»: у задачи несколько workflow с реализацией, границы — в разделе «Границы» постановки." } else { 'Вся задача: у неё один workflow с реализацией или ни одного.' }
	$values = @{
		NAME = $State.name
		FOLDER = $InvestigationFolder
		START = $start
		TASK_FILE = Join-Path $InvestigationFolder 'Task.md'
		WI = $State.job
		WI_CONTEXT = $State.contextNote
		COVERAGE = $coverage
		REPOSITORIES = Get-RepositoriesText $State
		STEP = "pwsh -NoProfile -File '$stepScript' <шаг> -Folder '$InvestigationFolder' -Agent $Agent"
		HANDOFF = $Handoff
		ROUND = $RoundText
	}
	$name = if ($Continue) { 'Continue investigation.md' } else { "Investigate $Agent.md" }
	Format-AgentTemplate ([IO.File]::ReadAllText((Join-Path $PSScriptRoot "Prompts\$name"))) $values
}

function Add-InvestigationTask {
	param([System.Collections.IDictionary]$State, [object]$TaskInfo)
	if (-not $TaskInfo -or $TaskInfo.Key -in @($State.tasks | Where-Object { $_ } | ForEach-Object { $_.key })) { return }
	$State.tasks = @(@($State.tasks | Where-Object { $_ }) + [ordered]@{ key = $TaskInfo.Key; type = $TaskInfo.Type; title = $TaskInfo.Title; url = $TaskInfo.Url; round = $State.round; at = (Get-AgentNow) })
}

# Starts the next round: moves the files of the round into Rounds\<n>, keeps a copy of Scope.md there, and resets the
# phases. The caller writes Task.md.
function Start-InvestigationRound {
	param([System.Collections.IDictionary]$State, [string]$InvestigationFolder)
	$n = [int]$State.round
	$archive = Join-Path $InvestigationFolder "Rounds\$n"
	$null = New-Item -ItemType Directory -Force $archive
	foreach ($name in $roundFiles) {
		$path = Join-Path $InvestigationFolder $name
		if (Test-Path -LiteralPath $path) { Move-Item -LiteralPath $path -Destination (Join-Path $archive $name) -Force }
	}
	$scope = Join-Path $InvestigationFolder 'Scope.md'
	if (Test-Path -LiteralPath $scope -PathType Leaf) { Copy-Item -LiteralPath $scope -Destination (Join-Path $archive 'Scope.md') -Force }
	$State.rounds = @(@($State.rounds | Where-Object { $_ }) + [ordered]@{
		n = $n; startedAt = $State.roundStartedAt; finishedAt = $State.finishedAt; phase = $State.phase; outcome = $State.outcome
		tasks = @($State.tasks | Where-Object { $_ -and [int]$_.round -eq $n } | ForEach-Object { $_.key }); folder = "Rounds\$n"
	})
	$State.round = $n + 1
	$State.roundStartedAt = Get-AgentNow
	$State.phase = 'scope'
	$State.scopeReview = [ordered]@{ revisions = @(); answers = @() }
	$State.reportReview = [ordered]@{ revisions = @(); answers = @() }
	$State.findings = [ordered]@{ submitted = [ordered]@{} }
	$State.challenge = [ordered]@{ submitted = [ordered]@{} }
	$State.requests = [ordered]@{ published = @(); delivered = @(); answered = @() }
	$State.outcome = $null
	$State.finishedAt = $null
}

# The section of the statement of a new round with the files of the earlier rounds.
function Get-EarlierRoundsText {
	param([System.Collections.IDictionary]$State, [string]$InvestigationFolder)
	$earlier = @(foreach ($round in @($State.rounds | Where-Object { $_ })) {
		$folder = Join-Path $InvestigationFolder ([string]$round.folder)
		$files = @(foreach ($name in 'Task.md', 'Investigation.md', 'Questions.md') { $path = Join-Path $folder $name; if (Test-Path -LiteralPath $path -PathType Leaf) { "``$path``" } })
		if ($files.Count) { "- Раунд $($round.n)$(if ($round.outcome) { " (Outcome: $($round.outcome))" }): $($files -join ', ')." }
	})
	if (-not $earlier.Count) { return $null }
	@('## Прошлые раунды', '', "Это раунд $($State.round) того же расследования. Постановки и отчёты прошлых раундов (журнал всех раундов — ``$(Join-Path $InvestigationFolder 'Journal.md')``):") + $earlier -join "`n"
}

# ---- Main ----

$terminal = Get-TerminalProgram -OwnTab
if (-not $terminal) { throw 'Investigate divides the tab in which it runs: run it in Windows Terminal or Rex.' }
foreach ($program in 'claude', 'codex') {
	if (-not (Get-Command $program -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)) { throw "$program is not on PATH: Investigate needs Claude and Codex." }
}
foreach ($template in 'Investigate Claude.md', 'Investigate Codex.md', 'Continue investigation.md') {
	if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot "Prompts\$template") -PathType Leaf)) { throw "The prompt file $(Join-Path $PSScriptRoot "Prompts\$template") does not exist." }
}
if ($Folder -and $Task) { throw 'Give the folder of an investigation or -Task, not both.' }
if (-not $Folder -and -not $Task) { throw 'Give -Task <task> for an investigation of a task, or the folder of an investigation to continue it.' }
if ($Statement -and -not (Test-Path -LiteralPath $Statement -PathType Leaf)) { throw "The statement $Statement does not exist." }
$taskId = if ($Task) { ConvertTo-PaveTaskKey $Task }
if ($Task -and -not $taskId) { throw "'$Task' is not the key or the ediProd link of a task." }
$tabColors = Read-TabColorSettings ($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ConfigFile))

$session = $null
$panes = $null
$panesStarted = $false
# The main part ended without an error: the top pane keeps the lock file of the task.
$mainDone = $false
$taskInfo = $null
$contextRun = $null
$investigationFolder = $null
$jobFolder = $null
$job = $null
try {
	if ($Folder) {
		$investigationFolder = Resolve-InvestigationFolder $Folder
	} else {
		Write-Host 'Reading the task from ediProd...' -ForegroundColor DarkGray
		for ($attempt = 0; -not $taskInfo; $attempt++) {
			if (-not $session) { $session = Open-PaveTaskSession -Command 'Investigate' -NoLogin:$NoLogin }
			try {
				$taskInfo = Read-WorkTask $session $taskId
			} catch [System.UnauthorizedAccessException] {
				if ($_.Exception.Message -ne $paveSessionEnded -or $attempt -ge 1) { throw }
				Close-GlowSession $session
				$session = $null
			}
		}
		Close-GlowSession $session
		$session = $null
		# Two tabs of Investigate for the same task would work in the same investigation beside each other. Each Investigate
		# of a task keeps the lock file of the task in the temp folder open until it ends. -Continue does not ask, so it stops
		# while another Investigate has the lock. A lock file that a clean-up removes at the same time gives access denied:
		# it also counts as taken.
		$lockPath = Join-Path ([IO.Path]::GetTempPath()) "investigate-task-$(([string]$taskInfo.Key).ToLowerInvariant()).lock"
		$script:taskLock = try { [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None) } catch [IO.IOException], [UnauthorizedAccessException] { $null }
		# An open does not change the time of the file: the clean-up after 30 days counts from the last run.
		if ($script:taskLock) { try { [IO.File]::SetLastWriteTimeUtc($lockPath, [datetime]::UtcNow) } catch { } }
		if (-not $script:taskLock -and $Continue) { throw 'Another tab runs Investigate for this task: continue there, or close that tab and start again.' }
		$job = $taskInfo.Job
		Write-Host "Task:     $($taskInfo.Type) $($taskInfo.Title)"
		Write-Host "Workflow: $($taskInfo.Workflow.Title)"
		Write-Host "Job:      $($job.Number) $($job.Title)"
		$jobFolder = Get-JobFolder $job.Number $job.Title
		$record = @(Get-InvestigationRecords $jobFolder | Where-Object { ([string]$_.State.workflow.key) -ieq $taskInfo.Workflow.Key })[0]
		if ($record) { $investigationFolder = $record.Folder }
	}
	if ($investigationFolder -and -not $job) {
		$known = Read-InvestigationState $investigationFolder
		$job = [pscustomobject]@{ Number = $known.job; Title = $known.jobTitle; Link = $known.jobLink }
		$jobFolder = Split-Path (Split-Path $investigationFolder)
	}
	if ($job.Number -match '^(?:WI|CS|PRJ)\d') { $contextRun = Start-AgentBackground 'GetContext.ps1' @($job.Number, '-NoLogin') }
	if ($taskId) { Invoke-AgentTakeTask $taskId 'Investigate' }

	$handoff = $null
	$roundText = $null
	if (-not $investigationFolder) {
		# ---- A new investigation ----
		$workTitle = Get-WorkTitle $taskInfo
		$baseName = ConvertTo-AgentWorkName $workTitle
		if (-not $baseName) { $baseName = ConvertTo-AgentWorkName "$($taskInfo.Type) $($taskInfo.Title)" }
		$root = Join-Path $jobFolder 'Investigation'
		$candidate = Join-Path $root $baseName
		for ($copy = 2; (Test-Path -LiteralPath (Join-Path $candidate 'investigation.json')); $copy++) { $candidate = Join-Path $root "$($baseName)_$copy" }
		$investigationFolder = $candidate
		$null = New-Item -ItemType Directory -Force $investigationFolder
		$taskFile = Join-Path $investigationFolder 'Task.md'
		$text = Read-StatementText $taskFile (New-InvestigationStatement $taskInfo) 'Add to the statement from the task in the editor?'
		if (-not $text) {
			Remove-Item -LiteralPath $taskFile -ErrorAction SilentlyContinue
			if (-not @(Get-ChildItem -LiteralPath $investigationFolder -Force).Count) { Remove-Item -LiteralPath $investigationFolder }
			throw 'Investigate stopped: the statement is empty.'
		}
		$entries = @(if ($Repository) { Initialize-StartRepositories $Repository })
		$title = "$($job.Number) $dash Investigation: $workTitle"

		# ---- The panes: right after the questions ----
		$claudeId = [guid]::NewGuid().ToString()
		$settingsFile = Write-ClaudeHookSettings $investigationFolder $hookScript -Guard
		$draft = [ordered]@{ job = $job.Number; jobTitle = $job.Title; jobLink = $job.Link; round = 1; coverage = 'workflow'; workflow = @{ title = $taskInfo.Workflow.Title }; repositories = $entries; tasks = @([ordered]@{ type = $taskInfo.Type; title = $taskInfo.Title; url = $taskInfo.Url }) }
		$panes = Split-InvestigationTab $title $investigationFolder (Get-ClaudeCommand 'new' $claudeId $null $title $settingsFile) ((Get-PaneLines $draft $investigationFolder).Count + 3)

		# ---- The context and the coverage ----
		$contextFolder = Get-AgentResultFolder (Wait-AgentBackground $contextRun "GetContext $($job.Number)")
		$contextRun = $null
		$coverage = Get-Coverage $taskInfo.Workflow $contextFolder $jobFolder
		$context = Get-ContextInfo $job.Number $contextFolder

		# ---- The state ----
		$codexSession = New-AgentCodexSession $investigationFolder $title
		if ($codexSession.error) { Write-AgentNotice "Investigate: $($codexSession.error)" }
		$createdAt = Get-AgentNow
		$name = if ($coverage.Coverage -eq 'workflow') { "$($taskInfo.Workflow.Title) ($($job.Number))" } else { "$($job.Title) ($($job.Number))" }
		$state = [ordered]@{
			schemaVersion = 1
			kind = 'investigation'
			createdAt = $createdAt
			name = $name
			title = $title
			reportTitle = "Investigation: $name"
			job = $job.Number
			jobTitle = $job.Title
			jobLink = $job.Link
			workflow = [ordered]@{ key = $taskInfo.Workflow.Key; title = $taskInfo.Workflow.Title }
			coverage = $coverage.Coverage
			codingWorkflows = $coverage.Workflows
			contextNote = $context.Note
			repositories = $entries
			phase = 'scope'
			round = 1
			roundStartedAt = $createdAt
			rounds = @()
			tasks = @()
			sessions = [ordered]@{ Claude = $claudeId; Codex = $codexSession.id }
			scopeReview = [ordered]@{ revisions = @(); answers = @() }
			reportReview = [ordered]@{ revisions = @(); answers = @() }
			findings = [ordered]@{ submitted = [ordered]@{} }
			challenge = [ordered]@{ submitted = [ordered]@{} }
			requests = [ordered]@{ published = @(); delivered = @(); answered = @() }
			outcome = $null
			finishedAt = $null
			published = @()
			handedTo = $null
		}
		Add-InvestigationTask $state $taskInfo
		Save-InvestigationState $investigationFolder $state
		Write-AgentFile $taskFile "$((@($text, $coverage.Section, $context.Section) | Where-Object { $_ }) -join "`n`n")`n"
		$null = New-Item -ItemType Directory -Force (Join-Path $investigationFolder 'Artifacts')
		Add-InvestigationJournal $investigationFolder 1 'начало расследования' (@(
			"Задача $($taskInfo.Type) «$($taskInfo.Title)» ($($taskInfo.Url)), workflow «$($taskInfo.Workflow.Title)»."
			"Охват: $(if ($coverage.Coverage -eq 'workflow') { "только этот workflow, из $($coverage.Workflows.Count) с реализацией" } else { 'вся задача' })."
			foreach ($entry in $entries) { Format-InvestigationRepository $entry }
		) -join "`n")
		$claudeContinues = $false
		$codexContinues = $false
	} else {
		# ---- An investigation that continues ----
		$state = Read-InvestigationState $investigationFolder
		$open = @(Get-OpenAgentSessions @($state.sessions.Claude, $state.sessions.Codex))
		if ($open.Count) { throw "Other panes run the sessions of this investigation ($($open -join ', ')): close them, or continue there." }
		Write-Host "Investigation: $($state.title) (round $($state.round), $($state.phase)) in $investigationFolder" -ForegroundColor DarkGray
		$handed = $state.handedTo -and $state.handedTo.folder

		# ---- The round ----
		$startRound = [bool]$NewRound
		if (-not $startRound -and $state.phase -in 'done', 'published') {
			$ended = if ($state.phase -eq 'published') { 'published' } else { 'done' }
			# A new task of the investigation, such as another INV task of the workflow, usually brings new information:
			# then -Continue does not answer for you.
			$newTask = $taskInfo -and $taskInfo.Key -notin @($state.tasks | Where-Object { $_ } | ForEach-Object { $_.key })
			$startRound = if ($Continue -and -not $newTask) {
				Write-Host "Round $($state.round) is $($ended): the round continues (-Continue). -NewRound starts round $([int]$state.round + 1)." -ForegroundColor Cyan
				$false
			} else {
				Read-AgentYesNo "Round $($state.round) is $($ended). Start round $([int]$state.round + 1) with new information? With no, the round continues in its sessions, such as for a change of the report or its publish." ($state.phase -eq 'published')
			}
		}
		$news = $null
		if ($startRound) {
			$draftFile = Join-Path $investigationFolder 'Task.next.md'
			$news = Read-StatementText $draftFile '' ''
			Remove-Item -LiteralPath $draftFile -ErrorAction SilentlyContinue
			if (-not $news) { throw 'Investigate stopped: write the new information of the round, such as the answers of colleagues.' }
		}
		$added = @(if ($Repository) { Initialize-StartRepositories $Repository })

		# ---- The sessions ----
		$claudeMode = 'new'
		$codexFrom = $null
		$claudeFrom = $null
		if ($Fresh) {
			Write-AgentNotice 'The agents start new sessions: you gave -Fresh. They read the files of the investigation.'
		} elseif ($handed) {
			# The sessions went on in a work of Impl: the investigation continues in their forks, and the work keeps them.
			if (Find-ClaudeSessionFile $state.sessions.Claude $investigationFolder) { $claudeMode = 'fork'; $claudeFrom = $state.sessions.Claude }
			if (Test-CodexSessionFile $state.sessions.Codex) { $codexFrom = $state.sessions.Codex }
			Write-AgentNotice "The sessions of the investigation went on in the work $($state.handedTo.folder): the agents continue in forks of them."
		} else {
			if (Find-ClaudeSessionFile $state.sessions.Claude $investigationFolder) { $claudeMode = 'resume' }
		}
		$claudeContinues = $claudeMode -eq 'resume'
		$codexContinues = -not $Fresh -and -not $handed -and (Test-CodexSessionFile $state.sessions.Codex) -and (Test-Path -LiteralPath (Join-Path $investigationFolder '.seen-Codex'))
		$claudeId = if ($claudeContinues) { $state.sessions.Claude } else { [guid]::NewGuid().ToString() }
		$settingsFile = Write-ClaudeHookSettings $investigationFolder $hookScript -Guard
		$preview = [ordered]@{}
		foreach ($key in @($state.Keys)) { $preview[$key] = $state[$key] }
		$preview.repositories = @(@($state.repositories | Where-Object { $_ }) + $added)
		$panes = Split-InvestigationTab $state.title $investigationFolder (Get-ClaudeCommand $claudeMode $claudeId $claudeFrom $state.title $settingsFile) ((Get-PaneLines $preview $investigationFolder).Count + 3)

		# ---- The context ----
		$contextFolder = if ($contextRun) { Get-AgentResultFolder (Wait-AgentBackground $contextRun "GetContext $($job.Number)") }
		$contextRun = $null
		$context = Get-ContextInfo $state.job $contextFolder
		$codexSession = if ($codexContinues) {
			[pscustomobject]@{ id = $state.sessions.Codex; forked = $false; error = $null }
		} else {
			New-AgentCodexSession $investigationFolder $state.title $codexFrom
		}
		if ($codexSession.error) { Write-AgentNotice "Investigate: $($codexSession.error)" }

		# ---- The state: the files of a new round, Task.md, and the sessions, close together ----
		$state = Read-InvestigationState $investigationFolder
		foreach ($entry in $added) { Add-InvestigationRepository $state $entry }
		if ($contextFolder) { $state.contextNote = $context.Note }
		if ($startRound) {
			Start-InvestigationRound $state $investigationFolder
			$coverage = Get-Coverage ([pscustomobject]@{ Key = $state.workflow.key; Title = $state.workflow.title }) $contextFolder $jobFolder
			# The job can get more coding workflows after the first round, such as the chunks of its design.
			if ($contextFolder) { $state.coverage = $coverage.Coverage; $state.codingWorkflows = $coverage.Workflows }
			$text = (@(
				"Раунд $($state.round) расследования «$($state.name)». Постановка первого раунда — ``$(Join-Path $investigationFolder 'Rounds\1\Task.md')``."
				"## Новое в раунде $($state.round)`n`n$news"
				(Get-EarlierRoundsText $state $investigationFolder)
				$coverage.Section
				$context.Section
			) | Where-Object { $_ }) -join "`n`n"
			Write-AgentFile (Join-Path $investigationFolder 'Task.md') "$text`n"
			$previous = Join-Path $investigationFolder "Rounds\$([int]$state.round - 1)"
			Add-InvestigationJournal $investigationFolder $state.round 'начало раунда' "Новое: $news`n`nФайлы раунда $([int]$state.round - 1) — в ``$previous``."
			$roundText = "Начался раунд $($state.round): новые данные — в постановке ``$(Join-Path $investigationFolder 'Task.md')``. Файлы раунда $([int]$state.round - 1) (постановка, находки, проверки и отчёт) перенесены в ``$previous``. ``Scope.md`` остался: Codex обновит его по новым данным, и шаги пойдут заново, с границ."
		}
		Add-InvestigationTask $state $taskInfo
		$state.sessions = [ordered]@{ Claude = $claudeId; Codex = $codexSession.id }
		if ($handed) {
			$state.forks = @(@($state.forks | Where-Object { $_ }) + [ordered]@{ at = (Get-AgentNow); claudeFrom = $claudeFrom; codexFrom = $codexFrom; work = $state.handedTo.folder })
			$state.handedTo = $null
		}
		$state.resumedAt = @(@($state.resumedAt | Where-Object { $_ }) + (Get-AgentNow))
		Save-InvestigationState $investigationFolder $state
		if (-not $codexContinues) { Remove-Item -LiteralPath (Join-Path $investigationFolder '.seen-Codex') -Force -ErrorAction SilentlyContinue }
		if (-not $claudeContinues) { Remove-Item -LiteralPath (Join-Path $investigationFolder '.seen-Claude') -Force -ErrorAction SilentlyContinue }
		$forkNote = if ($handed) { 'Это копия сессии, которая после расследования вела реализацию этой задачи. Сейчас ты снова в расследовании: правила этого сообщения заменяют правила реализации, рабочая копия реализации не меняется.' }
		$handoff = Get-HandoffText $investigationFolder $forkNote
		if ($added.Count) { $roundText = (@($roundText, "Подготовлены репозитории: $(@($added | ForEach-Object { Format-InvestigationRepository $_ }) -join ' ')") | Where-Object { $_ }) -join "`n`n" }
	}

	# ---- The prompts of the panes ----
	$claudePrompt = New-AgentPrompt $state $investigationFolder 'Claude' $claudeContinues $(if (-not $claudeContinues) { $handoff }) $(if ($claudeContinues) { $roundText })
	$codexPrompt = New-AgentPrompt $state $investigationFolder 'Codex' $codexContinues $(if (-not $codexContinues) { $handoff }) $(if ($codexContinues) { $roundText })
	if (-not $claudeContinues) { Write-AgentFile (Join-Path $investigationFolder 'Prompt_Claude.md') $claudePrompt }
	if (-not $codexContinues) { Write-AgentFile (Join-Path $investigationFolder 'Prompt_Codex.md') $codexPrompt }
	Write-AgentFile (Join-Path $investigationFolder '.start-Claude.md') $claudePrompt
	Start-AgentPanes $panes $claudePrompt $codexPrompt $codexSession
	$panesStarted = $true
	$lines = Get-PaneLines $state $investigationFolder
	$mainDone = $true
} finally {
	if ($session) { Close-GlowSession $session }
	# GetContext that runs still ends on its own: a stop in the middle would leave its folder incomplete.
	if ($panes -and -not $panesStarted) { Stop-AgentPanes $panes 'Investigate' }
	# This closes the lock file of the task after an error or Ctrl+C. A trap does not run after Ctrl+C. A run in the
	# session of the user, such as typed in pwsh, would else keep it open.
	if (-not $mainDone -and $script:taskLock) { $script:taskLock.Dispose(); $script:taskLock = $null }
}

Write-Host 'Investigate: the agents work in the panes below.' -ForegroundColor DarkGray
# The line State of the top pane tells the phase and whether each agent works or waits for you.
# rboard shows the state on the card of the task of the investigation (Common\RunState.ps1): of -Task, or else its last
# task.
$runTask = if ($taskInfo) { $taskInfo.Key } else { @($state.tasks | Where-Object { $_ -and $_.key } | Select-Object -Last 1 | ForEach-Object key)[0] }
# The top pane runs until the tab closes, or until Ctrl+C. Then the lock file of the task closes.
try {
	$watch = New-AgentPaneWatch -ClaudeSession $state.sessions.Claude -CodexSession $state.sessions.Codex -StateFile (Join-Path $investigationFolder 'investigation.json') -Command 'Investigate' -Job $state.job -Task $runTask -Title $state.title -Folder $investigationFolder
	if (-not (Wait-AgentPaneLinks $lines 'Investigate' $watch)) { Show-AgentPaneLines $lines }
} finally {
	if ($script:taskLock) { $script:taskLock.Dispose(); $script:taskLock = $null }
}
exit 0
