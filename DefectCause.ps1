<#
.SYNOPSIS
Starts Codex on a task "Identify Defect Cause" (IDC): Codex finds the work item, the check-in, and the review that let
the defect of a fix into master, records them in the work item, and completes the task.

.DESCRIPTION
A work item that fixes a defect has a task "Identify Defect Cause" (IDC). Its result is the defect cause in the form of
the work item: Defect Introduced in WI, Defect Introduced in Checkin, and First CB that Missed Defect. ediProd does not
queue the check-in of the fix without them.

DefectCause -Task <that task> divides its tab: this pane stays on the top with the links of the work item, of the task,
and of the pull requests of the fix, and Codex works below it. Codex reads the context of the work item and the pull
requests of the fix. In the history of the changed files, it finds the commit of master that introduced the defect. Then
it finds the work item of that commit, its check-in task, and the review task (containment barrier) that missed the
defect. With a clear cause, Codex runs the publish step (Common\DefectCauseJob.ps1 publish) without a question. With a
doubt, or with a cause that is not a change of a work item, it shows you the candidates and waits. The step records the
cause in the work item, adds a note with the result to the task, and completes the task with the actual duration of 14
minutes.

DefectCause does these steps:
  1. It reads the task, and takes it with TakeTask. GetContext saves the context of the work item at the same time.
  2. It finds the pull requests of the fix: those of the works of Impl of the workflow of the task (or the pull request
     of the branch of a work without one), and those in the notes of the task and of the last closed test run tasks of
     the workflow. Without them, it takes the pull requests on GitHub whose title has the number of the work item.
  3. It starts a Codex session in the folder of the run, <folder of the job>\DefectCause\<name>, with defect.json, and
     divides the tab.
  4. It saves a copy of each pull request that the folder of the job does not have (GetPR -Job), and gives Codex the
     prompt of Prompts\Defect cause.md.

A later DefectCause for the same task continues the Codex session (Prompts\Continue defect cause.md), and -Fresh starts
a new session. After the publish, DefectCause shows the result.

Exit codes:
  0    DefectCause started Codex, showed the plan of -WhatIf, or showed the result of a published cause.
  1    The task is not a task of a work item, another run has the task or its session, or a step failed.
  130  Ctrl+C stopped DefectCause.

.PARAMETER Task
The key or the ediProd link of the task "Identify Defect Cause".

.PARAMETER Fresh
Starts a new Codex session, also when the task has a session or a published cause.

.PARAMETER TabColor
The color of the tab, as #RRGGBB. Default: #808000.

.PARAMETER NoLogin
Does not start EdiLogin when ediProd does not accept the sign-in of the edi CLI, and gives -NoLogin to the steps of
Codex.

.PARAMETER WhatIf
Reads the task, finds the pull requests and the session, shows them, and changes nothing: no TakeTask, no session, and
no division of the tab.

.PARAMETER Help
Shows this help.

.EXAMPLE
DefectCause -Task 7cfec147-e648-437a-bc90-dc3bb7ef739f -WhatIf
Shows what DefectCause would do for the task.

.EXAMPLE
[[command]] in ~\ediProd.toml: name = "Identify defect cause", run = "DefectCause", args = ["-Task", "{TaskKey}"], for = "Task", taskTypes = ["IDC"], mode = "tab", tabColor = "#808000"
The command of board, GetWIs, and rboard for a task "Identify Defect Cause": DefectCause runs in a new tab, which it divides.
#>

#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0)]
	[string]$Task,
	[switch]$Fresh,
	[string]$TabColor = '#808000',
	[switch]$NoLogin,
	[switch]$WhatIf,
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
	Write-ErrorLine ("DefectCause: $($_.Exception.Message)")
	exit 1
}

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	return
}

$dash = [char]0x2014
$stateName = 'defect.json'
$resultName = 'Result.json'
$jobScript = Join-Path $PSScriptRoot 'Common\DefectCauseJob.ps1'
# The type of the tasks for which DefectCause is made. Another task gets a warning.
$defectTaskType = 'IDC'
# The pull requests of the fix that the top pane and the prompt take, and the search of GitHub reads.
$pullRequestLimit = 5
# The minutes of the waits for the context and the copies of the pull requests after the division of the tab: the pane
# of Codex waits 15 minutes for its message.
$preparationMinutes = 12

# ---- The state ----

function Read-DefectState {
	param([string]$Folder)
	$path = Join-Path $Folder $stateName
	if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
	[IO.File]::ReadAllText($path) | ConvertFrom-Json -AsHashtable -DateKind String
}

function Save-DefectState {
	param([string]$Folder, [System.Collections.IDictionary]$State)
	Write-AgentFile (Join-Path $Folder $stateName) (ConvertTo-Json -InputObject $State -Depth 10)
}

# The folder of the run of a task: the folder in DefectCause\ of the folder of the job whose defect.json has the task,
# or else a new folder with the name of the work.
function Get-DefectFolder {
	param([string]$JobFolder, [string]$TaskKey, [string]$Name)
	$root = Join-Path $JobFolder 'DefectCause'
	foreach ($folder in @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue)) {
		$state = try { Read-DefectState $folder.FullName } catch { $null }
		if ($state -and ([string]$state.task.key) -ieq $TaskKey) { return $folder.FullName }
	}
	$candidate = Join-Path $root $Name
	for ($copy = 2; Test-Path -LiteralPath (Join-Path $candidate $stateName); $copy++) { $candidate = Join-Path $root "$($Name)_$copy" }
	$candidate
}

# ---- The fix ----

# The works of implementation (Impl) of the fix, the last changed first: those of the workflow of the task, or else all
# works of implementation of the job. A design work (DBD) is not the fix.
function Find-DefectWorks {
	param([string]$JobFolder, [string]$WorkflowKey)
	$works = @(Get-WorkRecords $JobFolder | Where-Object { ([string]$_.State.kind) -ne 'design' })
	$own = @($works | Where-Object { $WorkflowKey -in @($_.State.workflows | Where-Object { $_ } | ForEach-Object { ([string]$_.key).ToLowerInvariant() }) })
	if ($own.Count) { $own } else { $works }
}

# The pull requests on GitHub whose title has the number of the job, open or merged: the links. A problem of GitHub gives
# a notice and no link.
function Find-JobPullRequestLinks {
	param([string]$JobNumber)
	$owner = [string](Get-PathsConfig).defaultOwner
	if ($owner -notmatch '^[A-Za-z0-9-]+$') { return @() }
	$found = try {
		Invoke-GitHubApi @('-X', 'GET', 'search/issues', '-f', "q=$JobNumber org:$owner is:pr in:title", '-f', "per_page=$($pullRequestLimit * 2)") "search the pull requests of $JobNumber"
	} catch {
		Write-AgentNotice "GitHub gave no pull requests of $($JobNumber): $($_.Exception.Message)"
		$null
	}
	# The search of GitHub also finds a number in other words.
	$pattern = "(?<![A-Za-z0-9])$([regex]::Escape($JobNumber))(?![A-Za-z0-9])"
	@($found.items | Where-Object { $_ -and "$($_.title)" -match $pattern -and ($_.state -eq 'open' -or $_.pull_request.merged_at) } | ForEach-Object { [string]$_.html_url })
}

# The pull requests of the fix, each once, as the parts of their links (ConvertTo-GitHubPullRequest): those of the works,
# or of the branch of a work without one; those of the task (Read-WorkTask); or else those of GitHub by the number of
# the job.
function Find-FixPullRequests {
	param([object[]]$Works, [object]$TaskInfo, [string]$JobNumber)
	$found = [ordered]@{}
	$add = {
		param($url)
		$link = ConvertTo-GitHubPullRequest ([string]$url)
		if ($link -and -not $found.Contains($link.Url)) { $found[$link.Url] = $link }
	}
	foreach ($work in $Works) {
		foreach ($part in @(@($work.State) + @($work.State.moreRepositories | Where-Object { $_ }))) {
			if ($part.pullRequest) { & $add $part.pullRequest; continue }
			$worktree = [string]$part.worktree
			if ($worktree -and (Test-Path -LiteralPath $worktree -PathType Container)) { & $add (Get-BranchPullRequest $worktree) }
		}
	}
	foreach ($link in @($TaskInfo.PullRequests | Where-Object { $_ })) { & $add $link.Url }
	if (-not $found.Count) { foreach ($url in @(Find-JobPullRequestLinks $JobNumber)) { & $add $url } }
	@($found.Values | Select-Object -First $pullRequestLimit)
}

# ---- The prompt ----

# The context note, from the result of GetContext.
function Get-DefectContextNote {
	param([string]$Number, [string]$ContextFolder)
	$file = if ($ContextFolder) { Join-Path $ContextFolder 'WI_Description.md' }
	if ($file -and (Test-Path -LiteralPath $file -PathType Leaf)) {
		"Контекст сохранён: ``$ContextFolder``, начни с ``$file`` (skill ``ediprod-wi-context``)."
	} else {
		"Контекст не сохранился: сохрани его командой ``GetContext $Number`` (skill ``ediprod-wi-context``)."
	}
}

# The pull requests of the fix with their copies (Url and Folder), or what Codex does without them.
function Get-DefectPullRequestsText {
	param([object[]]$Copies, [string]$JobNumber)
	if (-not $Copies.Count) {
		return "PR исправления не нашёлся: его нет в работах Impl, в заметках задач и на GitHub по номеру $JobNumber. Найди исправление сам: по веткам с номером work item в локальных клонах и по контексту. Если исправления ещё нет, скажи мне и жди."
	}
	$lines = foreach ($copy in $Copies) {
		if ($copy.Folder) { "- $($copy.Url) — копия: ``$($copy.Folder)`` (skill ``github-pr-context``)." }
		else { "- $($copy.Url) — копии нет: сохрани её командой ``GetPR $($copy.Url) -Job $JobNumber`` (skill ``github-pr-context``)." }
	}
	"PR исправления:`n$($lines -join "`n")"
}

# The works of Impl and the investigations of the job, which often tell the cause of the defect already.
function Get-DefectWorksText {
	param([object[]]$Works, [object[]]$Investigations)
	$lines = @(
		foreach ($work in $Works) {
			$parts = @(
				"«$($work.State.title)»"
				if ($work.State.branch) { "ветка ``$($work.State.branch)``" }
				if ($work.State.worktree) { "рабочая копия ``$($work.State.worktree)``$(if (-not (Test-Path -LiteralPath ([string]$work.State.worktree) -PathType Container)) { ' (её уже нет)' })" }
			)
			"- Работа Impl ``$($work.Folder)``: $($parts -join ', '). Прочитай ``Summary.md`` и ``Task.md``."
		}
		foreach ($record in $Investigations) { "- Расследование: ``$(Join-Path $record.Folder 'Investigation.md')``." }
	)
	if (-not $lines.Count) { return 'Работ Impl и расследований этой задачи нет: опирайся на контекст и PR.' }
	"В этих файлах причина дефекта часто уже описана. Это подсказка, а не доказательство: проверь её по истории кода.`n$($lines -join "`n")"
}

# The local clones of the repositories of the pull requests, in which Codex reads the history.
function Get-DefectRepositoriesText {
	param([object[]]$Links)
	$seen = [ordered]@{}
	foreach ($link in $Links) {
		$name = "$($link.Owner)/$($link.Repository)"
		if ($seen.Contains($name)) { continue }
		$clone = Get-RepositoryFolder $link.Owner $link.Repository
		$seen[$name] = if ($clone) { "- ``$name``: локальный клон ``$clone``." } else { "- ``$name``: локального клона нет. Историю читай через ``gh api`` (``repos/$name/commits?path=<файл>``) или скажи мне: я клонирую репозиторий." }
	}
	if (-not $seen.Count) { return 'Клон репозитория исправления найди сам: локальные клоны лежат рядом друг с другом, в папке владельца на GitHub.' }
	@($seen.Values) -join "`n"
}

# The rows of the top pane: the work item, the task, and the pull requests of the fix.
function Get-DefectPaneLines {
	param([object]$TaskInfo, [object[]]$Links)
	$job = $TaskInfo.Job
	@(
		[ordered]@{ label = 'Work item'; links = @($job.Link | Where-Object { $_ }); note = "$($job.Number) $($job.Title)"; warn = $false }
		[ordered]@{ label = 'Task'; links = @($TaskInfo.Url); note = "$($TaskInfo.Type) $($TaskInfo.Title)"; warn = $false }
		foreach ($link in $Links) { [ordered]@{ label = 'Pull request'; links = @($link.Url); note = ''; warn = $false } }
		if (-not $Links.Count) { [ordered]@{ label = 'Pull request'; links = @(); note = 'none found: Codex looks for the fix'; warn = $true } }
	)
}

# The result of a published cause, from defect.json.
function Show-DefectResult {
	param([System.Collections.IDictionary]$State)
	$published = $State.published
	Write-Host 'The defect cause is published for this task.' -ForegroundColor Green
	Write-Host "Work item: $($State.jobLink)"
	Write-Host "Cause:     $($published.workItem) $($published.workItemTitle)  $($published.workItemLink)"
	Write-Host "Check-in:  $($published.checkin)"
	Write-Host "Review:    $($published.review)"
	if ($published.commit) { Write-Host "Commit:    $($published.commit)" }
	if ($published.pullRequest) { Write-Host "Source PR: $($published.pullRequest)" }
	Write-Host 'DefectCause -Task <task> -Fresh starts a new session for the task.' -ForegroundColor DarkGray
}

function Get-PreparationSeconds {
	[int][Math]::Max(0, ($preparationEnd - [datetime]::UtcNow).TotalSeconds)
}

# ---- Main ----

$terminal = if ($WhatIf) { $null } else { Get-TerminalProgram }
if (-not $WhatIf -and -not $terminal) { throw 'DefectCause divides the tab of Windows Terminal in which it runs: run it in Windows Terminal.' }
if (-not (Get-Command codex -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)) { throw 'codex is not on PATH: DefectCause needs Codex.' }
foreach ($template in 'Defect cause.md', 'Continue defect cause.md') {
	if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot "Prompts\$template") -PathType Leaf)) { throw "The prompt file $(Join-Path $PSScriptRoot "Prompts\$template") does not exist." }
}
if (-not $Task) { throw 'Give the task: DefectCause -Task <the key or the ediProd link of a task "Identify Defect Cause">.' }
$taskId = ConvertTo-PaveTaskKey $Task
if (-not $taskId) { throw "'$Task' is not the key or the ediProd link of a task." }
if ($TabColor -notmatch '^#[0-9A-Fa-f]{6}\z') { throw '-TabColor must be a color as #RRGGBB, such as #808000.' }

# ---- The task ----
$session = $null
$taskInfo = $null
try {
	Write-Host 'Reading the task from ediProd...' -ForegroundColor DarkGray
	for ($attempt = 0; -not $taskInfo; $attempt++) {
		if (-not $session) { $session = Open-PaveTaskSession -Command 'DefectCause' -NoLogin:$NoLogin }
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
Write-Host "Task:      $($taskInfo.Type) $($taskInfo.Title)$(if ($taskInfo.Status) { " ($($taskInfo.Status))" })"
Write-Host "Workflow:  $($taskInfo.Workflow.Title)"
Write-Host "Job:       $($job.Number) $($job.Title)"
if ($job.Number -notmatch '^WI\d') { throw "The task is a task of $($job.Number): only a work item has the form of the defect cause." }
if ($taskInfo.Type -ne $defectTaskType) { Write-AgentNotice "DefectCause is for the tasks Identify Defect Cause ($defectTaskType): this task is $($taskInfo.Type). DefectCause goes on." }

# Two runs for the same task would start two agents that publish one cause: each run keeps the lock file of the task in
# the temp folder open until it ends. A lock file that a clean-up removes at the same time gives access denied: it also
# counts as taken. Split-AgentTab removes the lock files 30 days after their last run. A plan (-WhatIf) takes no lock.
if (-not $WhatIf) {
	$lockPath = Join-Path ([IO.Path]::GetTempPath()) "defectcause-task-$taskId.lock"
	$script:taskLock = try { [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None) } catch [IO.IOException], [UnauthorizedAccessException] { $null }
	if (-not $script:taskLock) { throw 'Another DefectCause runs for this task: continue there, or close it and start again.' }
	try { [IO.File]::SetLastWriteTimeUtc($lockPath, [datetime]::UtcNow) } catch { }
}

$lines = $null
$watch = $null
$folder = $null
try {
	# A plan makes no folder.
	$jobFolder = if ($WhatIf) { Find-JobFolder $job.Number } else { Get-JobFolder $job.Number $job.Title }
	$workTitle = Get-WorkTitle $taskInfo
	$folderName = ConvertTo-AgentWorkName $workTitle
	if (-not $folderName) { $folderName = 'IDC' }
	$folder = if ($jobFolder) { Get-DefectFolder $jobFolder $taskId $folderName }
	$state = if ($folder) { Read-DefectState $folder }

	# ---- A published cause ----
	if ($state -and $state.phase -eq 'published' -and $state.published -and -not $Fresh) {
		Show-DefectResult $state
		exit 0
	}
	if ($state) {
		$open = @(Get-OpenAgentSessions @([string]$state.sessions.Codex))
		if ($open.Count) { throw "Another pane runs the Codex session of this task ($($open -join ', ')): continue there, or close it." }
	}
	$continues = $state -and -not $Fresh -and (Test-CodexSessionFile ([string]$state.sessions.Codex))

	# ---- The fix ----
	$works = @(if ($jobFolder) { Find-DefectWorks $jobFolder $taskInfo.Workflow.Key })
	$investigations = @(if ($jobFolder) { Get-InvestigationRecords $jobFolder | Where-Object { Test-Path -LiteralPath (Join-Path $_.Folder 'Investigation.md') -PathType Leaf } })
	$links = @(Find-FixPullRequests $works $taskInfo $job.Number)
	foreach ($link in $links) { Write-Host "Fix:       $($link.Url)" }
	if (-not $links.Count) { Write-AgentNotice 'DefectCause found no pull request of the fix: Codex looks for it.' }

	if ($WhatIf) {
		Write-Host "Folder:    $(if ($folder) { $folder } else { 'a new folder in DefectCause\ of the folder of the job' })"
		Write-Host "Session:   $(if ($continues) { "Codex continues $($state.sessions.Codex)" } else { 'a new Codex session' })"
		Write-Host 'WhatIf: DefectCause changed nothing. Without -WhatIf, it takes the task, saves the context and the pull requests, and starts Codex below this pane.' -ForegroundColor DarkGray
		exit 0
	}

	$contextRun = Start-AgentBackground 'GetContext.ps1' @($job.Number, '-NoLogin')
	Invoke-AgentTakeTask $taskId 'DefectCause'
	$null = New-Item -ItemType Directory -Force $folder

	# ---- The session of Codex ----
	$title = "$($job.Number) $dash Defect cause"
	if ($continues) {
		$codexSession = [pscustomobject]@{ id = [string]$state.sessions.Codex; error = $null }
		Write-Host "Codex continues the session of the task: $($codexSession.id)" -ForegroundColor DarkGray
	} else {
		$codexSession = New-AgentCodexSession $folder $title
		if ($codexSession.error) { Write-AgentNotice "DefectCause: $($codexSession.error)" }
		Write-Host 'Codex starts a new session.' -ForegroundColor DarkGray
	}

	# ---- The state ----
	$now = Get-AgentNow
	if (-not $state) {
		$state = [ordered]@{
			schemaVersion = 1
			kind = 'defectCause'
			createdAt = $now
			resumedAt = @()
		}
	}
	$state.title = $title
	$state.job = $job.Number
	$state.jobKey = $job.Key
	$state.jobTitle = $job.Title
	$state.jobLink = $job.Link
	$state.workflow = [ordered]@{ key = $taskInfo.Workflow.Key; title = $taskInfo.Workflow.Title }
	$state.task = [ordered]@{ key = $taskId; type = $taskInfo.Type; title = $taskInfo.Title; url = $taskInfo.Url }
	$state.pullRequests = @($links | ForEach-Object { $_.Url })
	$state.works = @($works | ForEach-Object { $_.Folder })
	$state.sessions = [ordered]@{ Codex = $codexSession.id }
	$state.phase = 'research'
	# A new session after a publish: the publish of its result is a new one.
	if ($Fresh) { $state.Remove('published') }
	if ($continues) { $state.resumedAt = @(@($state.resumedAt | Where-Object { $_ }) + $now) }
	Save-DefectState $folder $state

	# ---- The tab ----
	# Codex alone goes below this pane, in the folder of the run: it only reads the clones.
	$command = if ($codexSession.id) { @('codex', 'resume') + $codexAgentOptions + @('-C', $folder, $codexSession.id) } else { @('codex') + $codexAgentOptions + @('-C', $folder) }
	$lines = @(Get-DefectPaneLines $taskInfo $links)
	$panes = $null
	$panesStarted = $false
	try {
		$panes = Split-AgentTab -Terminal $terminal -Title $title -Directory $folder -ClaudeCommand $command -Rows ($lines.Count + 3) -TabColor $TabColor -Program 'DefectCause' -Waiting 'the context of the work item and the pull requests'
		$preparationEnd = [datetime]::UtcNow.AddMinutes($preparationMinutes)

		# ---- The context and the pull requests ----
		$contextFolder = Get-AgentResultFolder (Wait-AgentBackground $contextRun "GetContext $($job.Number)" ([Math]::Max(1, (Get-PreparationSeconds))))
		if (-not $contextFolder) { Write-AgentNotice 'GetContext did not save the context: Codex saves it.' }
		# GetContext copies the pull requests that the texts of the job link. One GetPR at a time for the others: two
		# copies of pull requests of one repository would fetch into its clone at the same time.
		$copies = @(foreach ($link in $links) {
			$copyFolder = Join-Path $jobFolder "GitHub.PRs\$($link.Repository)\$($link.Number)"
			if (-not (Test-Path -LiteralPath (Join-Path $copyFolder 'pr.json') -PathType Leaf)) {
				$seconds = Get-PreparationSeconds
				$copyFolder = if ($seconds -ge 5) { Get-AgentResultFolder (Wait-AgentBackground (Start-AgentBackground 'GetPR.ps1' @($link.Url, '-Job', $job.Number)) "GetPR $($link.Url)" $seconds) }
				if (-not $copyFolder) { Write-AgentNotice "GetPR gave no copy of $($link.Url): Codex saves it." }
			}
			[pscustomobject]@{ Url = $link.Url; Folder = $copyFolder }
		})

		# ---- The prompt ----
		$stepLine = "pwsh -NoProfile -File $(ConvertTo-AgentQuoted $jobScript)"
		$values = @{
			JOB_NUMBER = $job.Number
			TASK = "$($taskInfo.Type) «$($taskInfo.Title)», $($taskInfo.Url)"
			TASK_KEY = $taskId
			JOB = "$($job.Number) «$($job.Title)», $($job.Link)"
			WORKFLOW = $taskInfo.Workflow.Title
			FOLDER = $folder
			RESULT = Join-Path $folder $resultName
			CONTEXT = Get-DefectContextNote $job.Number $contextFolder
			TASKS = "$stepLine tasks$(if ($NoLogin) { ' -NoLogin' }) -WorkItem"
			PUBLISH = "$stepLine publish -Folder $(ConvertTo-AgentQuoted $folder)$(if ($NoLogin) { ' -NoLogin' })"
		}
		$prompt = if ($continues) {
			Format-AgentTemplate ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Prompts\Continue defect cause.md'))) $values
		} else {
			$values.PULL_REQUESTS = Get-DefectPullRequestsText $copies $job.Number
			$values.WORKS = Get-DefectWorksText $works $investigations
			$values.REPOSITORIES = Get-DefectRepositoriesText $links
			Format-AgentTemplate ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Prompts\Defect cause.md'))) $values
		}
		Write-AgentFile (Join-Path $folder $(if ($continues) { 'Prompt_Continue.md' } else { 'Prompt.md' })) $prompt
		Start-AgentPanes $panes $prompt $null $null
		$panesStarted = $true
	} finally {
		# An error or Ctrl+C after the division: the pane of Codex must not start without its message.
		if ($panes -and -not $panesStarted) { Stop-AgentPanes $panes 'DefectCause' }
	}

	Write-Host 'DefectCause: Codex works in the pane below.' -ForegroundColor DarkGray
	# The line State of the top pane tells the phase and whether Codex works or waits for you. rboard shows the state on
	# the card of the task (Common\RunState.ps1).
	$watch = New-AgentPaneWatch -CodexSession $codexSession.id -StateFile (Join-Path $folder $stateName) -Command 'DefectCause' -Job $job.Number -Task $taskId -Title $title -Folder $folder
	if (-not (Wait-AgentPaneLinks $lines 'DefectCause' $watch)) { Show-AgentPaneLines $lines }
} finally {
	# Also after Ctrl+C, which runs no trap: DefectCause typed in a shell would keep the lock until the shell ends.
	if ($script:taskLock) { $script:taskLock.Dispose(); $script:taskLock = $null }
}
# The shell of the pane stays in the folder of the run.
if ($folder -and (Test-Path -LiteralPath $folder -PathType Container)) { Set-Location -LiteralPath $folder }
exit 0
