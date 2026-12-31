<#
.SYNOPSIS
Continues the last session of Claude or Codex in the workflow of an ediProd task, in a divided tab: the links on the top,
and the session below them, which reads the new context and the new comments of the pull requests, and waits for you.

.DESCRIPTION
ResumeAgent -Task <task> -Agent Claude|Codex finds the newest session of the agent in the records of the works of the
workflow of the task. The records are in the folder of the job (Find-JobFolder), except the record of Issue:
  Impl           Impl\<name>\impl.json: a work of Impl, an implementation or a design.
  Review         Review\<name>\run.json: a review of AspectReview.
  Investigation  Investigation\<name>\investigation.json: an investigation of Investigate. When its sessions went on in
                 a work of Impl (handedTo with impl.json), the record of that work has them. An investigation of the
                 whole job (coverage job) counts for each workflow.
  UAT            UAT\<name>\uat.json: a UAT document of UatDoc, with Codex only.
  Patchback      Patchback\<name>\patchback.json: a manual patch of Patchback, with Claude only.
  Issue          .issue.json in the folder of the issue workspace of Issue whose name is the job number. The headers of
                 its exchange files (.Comm_*.md) can name a newer session, such as a Codex session without a name.
A record belongs to the workflow by the key of the workflow or by the key of a task of the workflow. An issue without a
triage task of the workflow, and an investigation of the whole job (coverage job) of another workflow, belong to the
whole job: they count only when no record of the workflow has a session of the agent. Another investigation of another
workflow does not count. The newest session is the one whose file (in the projects of Claude, or in the sessions of
Codex) changed last. A Codex session of a work of Impl or of an investigation counts only when Codex got its first
message (.seen-Codex), as Impl and Investigate continue it. -Kind takes only the records of one kind.

ResumeAgent then divides its tab as Impl does, with the color of Impl. This pane stays on the top with the links of the
task, the job, and the pull requests, the session, the session file of the partner, and the folder of the record. The
agent continues its session below it, in the folder where it worked, with the options of its command: the other
worktrees and the hooks of a work of Impl, and Opus in an important implementation; Claude in Chrome and the hooks of
Investigate; Claude in Chrome of Issue; the model and the effort of Patchback; the model and the effort of a deep review
of AspectReview; and the model and the reasoning effort of Codex. The hooks of Claude (claude-settings.json) are written again as their command writes them. A folder that does not
exist gives the folder of the record. So does the release worktree of a manual patch when the patch is finished, when
the worktree is not on the branch of the patch, or when another patch uses it: all patches of a release use that
worktree, one at a time, and Patchback does not count a finished patch as its user. The message tells the agent about
both, and not to change the worktree.

Before the agent starts, GetContext saves the context of the job again, and GetPR copies again each pull request of the
record, of the branches of a work of Impl without one in its record (gh pr view), and of the task (Read-WorkTask). The
waits end after 12 minutes: the agent pane waits 15 minutes for its message. The message of the agent
(Prompts\Resume agent.md) gives the folder of the record and the folder of the work; the heads of a work of Impl that
changed after the last turn of Claude (.head-Claude), such as after a merge by pump; the new context to read again; the
comments of each pull request after the last change of the session file, or after the earlier copy of the pull request
when that copy is older, to read; the file with the path of the session file of its partner, the other agent of the
record, to read only when you ask (.resume-partner-<agent>.txt in the folder of the record: on the command line of the
agent, the session ID of the partner would make the other commands count that session as open); and the request to
tell briefly what changed and to wait for your instructions. For Claude with the hooks of Impl or Investigate, the
message asks also not to act on the remarks or requests that a hook brings, and it is the first message of the command
(.start-Claude.md), which UserPrompts.md does not keep as your message.

Impl tells from the Claude session whether the sessions of a work are out of date (more than 3 days, or a branch that
changed after the last turn of Claude), and starts new sessions then. After this turn of Claude they are not out of
date: when they were, and the work has a Codex session that got its first message (.seen-Codex) and is not an important
implementation, which has no Codex pane, ResumeAgent writes the reason to .stale-Codex in the folder of the work.
The next Impl then starts a new Codex session, which reads the files of the work.

ResumeAgent stops when a process runs the session, such as an agent in another tab, or another ResumeAgent runs it (it
keeps the lock file of the session until its top pane ends, and Get-OpenAgentSessions of the other commands counts that
too). It stops also when the command of the record prepares or runs its sessions: Impl, Investigate, UatDoc, or
AspectReview keeps the lock file of its task (of the record or of the workflow; Impl continues also the sessions of an
investigation), the top pane of a command writes the state of its run for rboard with the folder of the record, and a
run of Patchback marks the release worktree. The lock of any task of the workflow counts, such as of a new iteration
that is not in the record yet: an AspectReview of another task of the workflow also stops a review. It checks again
before the agent starts. -WhatIf shows these checks and does not stop. Two commands keep no lock before their agents
start, and ResumeAgent cannot see them then: Issue, also while it waits for your answers, and Impl without -Task.
ResumeAgent does not take the task (TakeTask): it continues a session, and does not start a work.

Exit codes:
  0    The agent started, or ResumeAgent showed the plan of -WhatIf.
  1    The workflow of the task has no session of the agent, a process runs the session, or a step failed.
  130  Ctrl+C stopped ResumeAgent.

.PARAMETER Task
The key or the ediProd link of the task.

.PARAMETER Agent
The agent whose session continues: Claude or Codex.

.PARAMETER Kind
Only the records of this kind: Impl, Review, Investigation, UAT, Patchback, or Issue. An investigation that went on in a
work of Impl is a record of Impl.

.PARAMETER ConfigFile
The settings file with the colors of the tabs. Default: ~\ediProd.toml.

.PARAMETER NoLogin
Does not start EdiLogin when ediProd does not accept the sign-in of the edi CLI.

.PARAMETER WhatIf
Shows the sessions of the agent in the workflow, the session that would continue, its command, its pull requests, and
whether it is in use, and changes nothing: no GetContext, no GetPR, no hooks, and no division of the tab.

.PARAMETER Help
Shows this help.

.EXAMPLE
ResumeAgent -Task a5013f44-3aa7-45ef-a5d4-491b12f08628 -Agent Codex -WhatIf
Shows the Codex sessions of the workflow of the task, and which one would continue.

.EXAMPLE
[[command]] in ~\ediProd.toml: name = "Resume Claude", run = "ResumeAgent", args = ["-Task", "{TaskKey}", "-Agent", "Claude"], for = "Task", mode = "tab", tabColor = "impl"
The command of board, GetWIs, and rboard for a task: ResumeAgent runs in a new tab, which it divides.
#>

#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0)]
	[string]$Task,
	[ValidateSet('Claude', 'Codex')]
	[string]$Agent,
	[ValidateSet('Impl', 'Review', 'Investigation', 'UAT', 'Patchback', 'Issue')]
	[string]$Kind,
	[string]$ConfigFile = [IO.Path]::Combine($HOME, 'ediProd.toml'),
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
# The states of the runs of the top panes (Get-LiveRunStates): a command that runs the record in another tab.
. (Join-Path $PSScriptRoot 'Common\RunState.ps1')

trap {
	if ($script:sessionLock) { $script:sessionLock.Dispose() }
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 130 }
	Write-ErrorLine ("ResumeAgent: $($_.Exception.Message)")
	exit 1
}

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	return
}

$dash = [char]0x2014
# The options of Claude that Patchback gives (Common\Patchback.ps1). Impl gives $importantModel of Common\Works.ps1 in
# an important implementation.
$patchbackClaudeOptions = @('--model', $patchbackClaudeModel, '--effort', $patchbackClaudeEffort)
# The new comments of a pull request that the message lists at most: the files of the copy have all of them.
$commentListLimit = 20
# The agent pane waits 15 minutes for its message (New-PaneArguments), and then starts the agent without it: the waits
# for GetPR and GetContext end before.
$preparationMinutes = 12
# The lock files of the tasks that the commands of the records keep open from their start until they end
# (<prefix>-<task key>.lock in the temp folder), with the names of the commands. Impl continues also the sessions of an
# investigation.
$taskLocks = @{
	Impl = [ordered]@{ 'impl-task' = 'Impl' }
	Review = [ordered]@{ 'aspect-review-task' = 'AspectReview'; 'aspect-review-questions' = 'AspectReview' }
	Investigation = [ordered]@{ 'investigate-task' = 'Investigate'; 'impl-task' = 'Impl' }
	UAT = [ordered]@{ 'uatdoc-task' = 'UatDoc' }
}
# The records in the message of the agent.
$kindTexts = @{
	Impl = 'работа Impl'; Review = 'ревью AspectReview'; Investigation = 'расследование Investigate'
	UAT = 'UAT-документ UatDoc'; Patchback = 'ручной патч Patchback'; Issue = 'issue Issue'
}

# ---- The records ----

# A JSON file as a hashtable (an array as a list of them), or $null.
function Read-ResumeJson {
	param([string]$Path)
	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
	try { [IO.File]::ReadAllText($Path) | ConvertFrom-Json -AsHashtable -DateKind String } catch { $null }
}

# Whether a record belongs to the workflow of the task: by the key of the workflow, or by the key of a task of the
# workflow.
function Test-ResumeWorkflow {
	param([object[]]$Workflows, [object[]]$Tasks)
	[bool](@($Workflows | Where-Object { $_ -and ([string]$_) -eq $workflowKey }).Count -or @($Tasks | Where-Object { $_ -and ([string]$_) -in $workflowTasks }).Count)
}

# The ID of the session in the header of a file of the exchange of a review (Session: <id>), or $null: a run.json of
# schema 1 has no sessions.
function Get-ResumeExchangeSession {
	param([string]$File)
	if (-not (Test-Path -LiteralPath $File -PathType Leaf)) { return $null }
	foreach ($line in @(Get-Content -LiteralPath $File -TotalCount 25 -Encoding utf8 -ErrorAction SilentlyContinue)) { if ($line -match '^Session:\s*([0-9A-Za-z-]{8,})\s*$') { return $Matches[1] } }
	$null
}

# The file of a session of the agent (Claude or Codex), or $null. A Claude session is in the project of the folder where
# it started, or else in another project.
function Find-ResumeSessionFile {
	param([string]$Name, [string]$Id, [string]$Directory)
	if (-not $Id) { return $null }
	if ($Name -eq 'Claude') { Find-ClaudeSessionFile $Id $Directory } else { Find-CodexSessionFile $Id }
}

# The Codex session of a work of Impl or of an investigation, or $null when Codex did not get its first message: the
# step that Codex calls first writes .seen-Codex, and Impl and Investigate continue the session only with it.
function Get-SeenCodexSession {
	param([string]$Folder, [string]$Id)
	if ($Id -and (Test-Path -LiteralPath (Join-Path $Folder '.seen-Codex') -PathType Leaf)) { $Id }
}

# The keys of the tasks of a record, in lowercase.
function Get-ResumeTaskKeys {
	param([object[]]$Keys)
	@($Keys | Where-Object { $_ } | ForEach-Object { ([string]$_).ToLowerInvariant() } | Select-Object -Unique)
}

# A record with the sessions of its agents. Scope: workflow, or job for an issue or an investigation of the whole job.
# Directory: the folder in which the agents worked. Tasks: the keys of its tasks, for the lock files of its command.
# Hooks: the hook script of the Claude session (Script and Guard of Write-ClaudeHookSettings), or $null. Changed: the
# time of the last change of its state file. Branch: the branch of the patch of a manual patch. BranchFolders: the
# worktrees of a work of Impl whose pull request its record does not have. Worktrees and KnownHeads: the worktrees of a
# work of Impl, and their heads after the last turn of Claude.
function New-ResumeRecord {
	param([string]$RecordKind, [string]$Folder, [string]$StateFile, [string]$Title, [string]$Scope = 'workflow', [string]$Directory, [string[]]$AddDirs, [string]$Claude, [string]$Codex, [string[]]$ClaudeOptions, [object[]]$PullRequests, [object[]]$Tasks, [object]$Hooks, [string]$Branch, [string[]]$BranchFolders, [string[]]$Worktrees, [hashtable]$KnownHeads)
	[pscustomobject]@{
		Kind = $RecordKind; Folder = $Folder; StateFile = $StateFile; Title = $Title; Scope = $Scope; Directory = $Directory
		AddDirs = @($AddDirs | Where-Object { $_ })
		Sessions = @{ Claude = $Claude; Codex = $Codex }
		ClaudeOptions = @($ClaudeOptions | Where-Object { $_ })
		PullRequests = @($PullRequests | Where-Object { $_ } | ForEach-Object { [string]$_ })
		Tasks = @(Get-ResumeTaskKeys $Tasks)
		Hooks = $Hooks
		Branch = $Branch
		BranchFolders = @($BranchFolders | Where-Object { $_ })
		Worktrees = @($Worktrees | Where-Object { $_ })
		KnownHeads = $(if ($KnownHeads) { $KnownHeads } else { @{} })
		Changed = $(if (Test-Path -LiteralPath $StateFile -PathType Leaf) { (Get-Item -LiteralPath $StateFile -Force).LastWriteTimeUtc } else { [datetime]::MinValue })
	}
}

# The hooks of a record whose folder has claude-settings.json: the command gave them to its Claude session.
function Get-ResumeHooks {
	param([string]$Folder, [string]$Script, [bool]$Guard)
	if (Test-Path -LiteralPath (Join-Path $Folder 'claude-settings.json') -PathType Leaf) { [pscustomobject]@{ Script = Join-Path $PSScriptRoot $Script; Guard = $Guard } }
}

# The record of a work of Impl: the Claude session with the other worktrees, the hooks of Impl (claude-settings.json,
# which Impl writes at each start), and Opus in an important implementation, which has no Codex pane. The pull
# request of an implementation comes into impl.json only at the next start of Impl: the branch of a worktree without it
# can have one. The heads of the worktrees after the last turn of Claude are as Impl reads them (Get-WorkKnownHeads); a
# design work has none: its agents commit and push also in the middle of a turn.
function ConvertTo-ImplRecord {
	param([string]$Folder, [System.Collections.IDictionary]$State)
	$hooks = Get-ResumeHooks $Folder 'Common\ImplHook.ps1' ([bool]@($State.investigation.clones | Where-Object { $_ }).Count)
	$options = @(if ($State.important -and $State.kind -ne 'design') { '--model', $importantModel }) + @(if ($hooks) { '--settings', (Join-Path $Folder 'claude-settings.json') })
	$more = @($State.moreRepositories | Where-Object { $_ })
	$worktrees = @(@($State.worktree) + @($more | ForEach-Object { $_.worktree }))
	$withoutPullRequest = @(@(if (-not $State.pullRequest) { $State.worktree }) + @($more | Where-Object { -not $_.pullRequest } | ForEach-Object { $_.worktree }))
	New-ResumeRecord -RecordKind 'Impl' -Folder $Folder -StateFile (Join-Path $Folder 'impl.json') -Title $State.title -Directory $State.worktree -AddDirs @($more | ForEach-Object { $_.worktree }) -Claude $State.sessions.Claude -Codex (Get-SeenCodexSession $Folder $State.sessions.Codex) -ClaudeOptions $options -PullRequests (@($State.pullRequest) + @($more | ForEach-Object { $_.pullRequest })) -Tasks @($State.tasks | Where-Object { $_ } | ForEach-Object { $_.key }) -Hooks $hooks -BranchFolders $withoutPullRequest -Worktrees $worktrees -KnownHeads $(if ($State.kind -ne 'design') { Get-WorkKnownHeads $State $Folder })
}

# Of the sessions of an agent of an issue (of .issue.json and of the headers of its exchange files), the one whose file
# changed last, as in Issue.
function Select-IssueSession {
	param([string]$Name, [string[]]$Ids, [string]$Workspace)
	$known = @(foreach ($id in @($Ids | Where-Object { $_ } | Select-Object -Unique)) {
		$file = Find-ResumeSessionFile $Name $id $Workspace
		if ($file) { [pscustomobject]@{ Id = $id; Time = $file.LastWriteTimeUtc } }
	})
	if ($known.Count) { @($known | Sort-Object Time -Descending)[0].Id } else { @($Ids | Where-Object { $_ })[0] }
}

# The records of the workflow of the task, of all kinds.
function Get-ResumeRecords {
	param([string]$JobFolder, [string]$JobNumber)
	$records = [System.Collections.Generic.List[object]]::new()
	if ($JobFolder) {
		foreach ($work in @(Get-WorkRecords $JobFolder)) {
			if (Test-ResumeWorkflow @($work.State.workflows | Where-Object { $_ } | ForEach-Object { $_.key }) @($work.State.tasks | Where-Object { $_ } | ForEach-Object { $_.key })) { $records.Add((ConvertTo-ImplRecord $work.Folder $work.State)) }
		}
		foreach ($folder in @(Get-ChildItem -LiteralPath (Join-Path $JobFolder 'Review') -Directory -ErrorAction SilentlyContinue)) {
			$file = Join-Path $folder.FullName 'run.json'
			$run = Read-ResumeJson $file
			if (-not $run -or -not (Test-ResumeWorkflow @($run.workflow) @($run.task))) { continue }
			$ids = @{}
			foreach ($name in 'Claude', 'Codex') {
				$ids[$name] = @($run.sessions | Where-Object { $_ -and $_.agent -eq $name } | ForEach-Object { [string]$_.session } | Where-Object { $_ })[0]
				if (-not $ids[$name]) { $ids[$name] = Get-ResumeExchangeSession (Join-Path $folder.FullName "Comm_$name.md") }
			}
			# Claude of a deep review (AspectReview -Deep) keeps its model and its effort.
			$records.Add((New-ResumeRecord -RecordKind 'Review' -Folder $folder.FullName -StateFile $file -Title $run.name -Directory $run.agentFolder -Claude $ids.Claude -Codex $ids.Codex -ClaudeOptions @(if ($run.deep) { $deepReviewClaudeOptions }) -PullRequests @($run.pullRequests | Where-Object { $_ } | ForEach-Object { $_.url }) -Tasks @($run.task)))
		}
		foreach ($investigation in @(Get-InvestigationRecords $JobFolder)) {
			$state = $investigation.State
			$taskKeys = @($state.tasks | Where-Object { $_ } | ForEach-Object { $_.key })
			# An investigation of the whole job (coverage job) counts for each workflow, as in Find-WorkInvestigation.
			$ofWorkflow = Test-ResumeWorkflow @($state.workflow.key) $taskKeys
			if (-not $ofWorkflow -and $state.coverage -ne 'job') { continue }
			# The sessions went on in a work of Impl: the record of that work has them, also when the work is of another
			# workflow. Without impl.json, the investigation keeps them, as in Get-InvestigationTakeover.
			$handed = [string]$state.handedTo.folder
			$work = if ($handed) { Read-ResumeJson (Join-Path $handed 'impl.json') }
			if ($work) {
				if ($ofWorkflow) { $records.Add((ConvertTo-ImplRecord $handed $work)) }
				continue
			}
			$hooks = Get-ResumeHooks $investigation.Folder 'Common\InvestigateHook.ps1' $true
			$records.Add((New-ResumeRecord -RecordKind 'Investigation' -Folder $investigation.Folder -StateFile (Join-Path $investigation.Folder 'investigation.json') -Title $state.title -Scope $(if ($ofWorkflow) { 'workflow' } else { 'job' }) -Directory $investigation.Folder -Claude $state.sessions.Claude -Codex (Get-SeenCodexSession $investigation.Folder $state.sessions.Codex) -ClaudeOptions (@('--chrome') + @(if ($hooks) { '--settings', (Join-Path $investigation.Folder 'claude-settings.json') })) -Tasks $taskKeys -Hooks $hooks))
		}
		foreach ($folder in @(Get-ChildItem -LiteralPath (Join-Path $JobFolder 'UAT') -Directory -ErrorAction SilentlyContinue)) {
			$file = Join-Path $folder.FullName 'uat.json'
			$state = Read-ResumeJson $file
			$taskKeys = @($state.tasks | Where-Object { $_ } | ForEach-Object { $_.key })
			if (-not $state -or -not (Test-ResumeWorkflow @($state.workflow.key) $taskKeys)) { continue }
			$records.Add((New-ResumeRecord -RecordKind 'UAT' -Folder $folder.FullName -StateFile $file -Title $state.title -Directory $state.directory -Codex $state.sessions.Codex -PullRequests @($state.pullRequests) -Tasks $taskKeys))
		}
		foreach ($folder in @(Get-ChildItem -LiteralPath (Join-Path $JobFolder 'Patchback') -Directory -ErrorAction SilentlyContinue)) {
			$file = Join-Path $folder.FullName $patchbackStateName
			$state = Read-ResumeJson $file
			if (-not $state -or -not (Test-ResumeWorkflow @($state.workflow) @($state.task))) { continue }
			# The pull request of the patch is in Finish.json of FinishPatchback.
			$finished = @(Read-ResumeJson (Join-Path $folder.FullName 'Finish.json') | Where-Object { $_ } | ForEach-Object { $_.pullRequest })
			$records.Add((New-ResumeRecord -RecordKind 'Patchback' -Folder $folder.FullName -StateFile $file -Title ("$($state.ring) $($state.release)".Trim()) -Directory $state.worktree -Claude $state.claudeSession -ClaudeOptions $patchbackClaudeOptions -PullRequests (@($finished) + @($state.source.url)) -Tasks @($state.task) -Branch $state.branch))
		}
	}
	# The issue of the job: its folder in the issue workspace has the job number as its name.
	$paths = Get-PathsConfig
	if ($JobNumber -and $paths.githubBase -and $paths.defaultOwner) {
		$workspace = Join-Path $paths.githubBase "$($paths.defaultOwner)\.Issues"
		$folder = Join-Path $workspace $JobNumber
		$file = Join-Path $folder '.issue.json'
		$state = Read-ResumeJson $file
		if ($state) {
			$scope = if (Test-ResumeWorkflow @() @($state.starts | Where-Object { $_ } | ForEach-Object { $_.triage })) { 'workflow' } else { 'job' }
			$exchange = Get-ExchangeSessions $folder
			$claudeId = Select-IssueSession 'Claude' @($state.sessions.Claude, $exchange['Claude']) $workspace
			$codexId = Select-IssueSession 'Codex' @($state.sessions.Codex, $exchange['Codex']) $workspace
			$records.Add((New-ResumeRecord -RecordKind 'Issue' -Folder $folder -StateFile $file -Title $state.name -Scope $scope -Directory $workspace -Claude $claudeId -Codex $codexId -ClaudeOptions @('--chrome')))
		}
	}
	# A work of Impl can come twice: of the workflow, and of an investigation that it continued.
	$seen = @{}
	@($records | Where-Object { -not $Kind -or $_.Kind -eq $Kind } | Where-Object { $key = "$($_.Kind)|$($_.Folder)"; if ($seen.ContainsKey($key)) { $false } else { $seen[$key] = $true; $true } })
}

# The sessions of the agent in the records, each with its file and the time of its last change, the newest first. A
# session of more than one record counts once, in the record whose state changed last.
function Get-ResumeCandidates {
	param([object[]]$Records)
	$found = @(foreach ($record in $Records) {
		$id = [string]$record.Sessions[$Agent]
		$file = Find-ResumeSessionFile $Agent $id $record.Directory
		if (-not $file) { continue }
		[pscustomobject]@{ Record = $record; Id = $id; File = $file.FullName; Time = $file.LastWriteTimeUtc }
	})
	$unique = @(foreach ($group in @($found | Group-Object Id)) { @($group.Group | Sort-Object { $_.Record.Changed } -Descending)[0] })
	@($unique | Sort-Object Time -Descending)
}

# ---- The pull requests ----

# The comments of the copy of a pull request (pr.json of GetPR) after the time: of the threads, of the conversation, and
# the reviews with a text or a decision, the oldest first. Each has Author, Time, Url, and What.
function Get-NewPullRequestComments {
	param([string]$Folder, [datetime]$Since)
	$data = try { [IO.File]::ReadAllText((Join-Path $Folder 'pr.json')) | ConvertFrom-Json -DateKind String } catch { $null }
	$items = @(
		foreach ($thread in @($data.threads | Where-Object { $_ })) {
			foreach ($comment in @($thread.comments | Where-Object { $_ -and $_.state -ne 'PENDING' })) { [pscustomobject]@{ Author = $comment.author; At = $comment.createdAt; Url = $comment.url; What = "комментарий к $($thread.path)" } }
		}
		foreach ($comment in @($data.comments | Where-Object { $_ })) { [pscustomobject]@{ Author = $comment.author; At = $comment.createdAt; Url = $comment.url; What = 'комментарий PR' } }
		foreach ($review in @($data.reviews | Where-Object { $_ -and $_.state -ne 'PENDING' -and ("$($_.body)".Trim() -or $_.state -in 'APPROVED', 'CHANGES_REQUESTED') })) {
			[pscustomobject]@{ Author = $review.author; At = $review.submittedAt; Url = $review.url; What = "ревью $($review.state)" }
		}
	)
	$new = foreach ($item in $items) {
		$time = [datetimeoffset]::MinValue
		if (-not [datetimeoffset]::TryParse([string]$item.At, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$time)) { continue }
		if ($time.UtcDateTime -le $Since) { continue }
		[pscustomobject]@{ Author = $item.Author; Time = $time.UtcDateTime; Url = $item.Url; What = $item.What }
	}
	@($new | Sort-Object Time)
}

# The time after which the comments of a pull request are new for the agent: the last change of its session file, or
# the time of the earlier copy of the pull request in the folder of the job (createdAt of its pr.json) when that copy is
# older. The agent read the comments of that copy, and could miss the comments after it. Read before GetPR replaces the
# copy.
function Get-CommentsSince {
	param([object]$Link, [datetime]$SessionTime)
	$file = if ($jobFolder) { Join-Path $jobFolder "GitHub.PRs\$($Link.Repository)\$($Link.Number)\pr.json" }
	$data = if ($file -and (Test-Path -LiteralPath $file -PathType Leaf)) { try { [IO.File]::ReadAllText($file) | ConvertFrom-Json -DateKind String } catch { $null } }
	$time = [datetimeoffset]::MinValue
	if ($data -and [datetimeoffset]::TryParse([string]$data.createdAt, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$time) -and $time.UtcDateTime -lt $SessionTime) { return $time.UtcDateTime }
	$SessionTime
}

# The part of the message about the pull requests: for each, the new comments after its time with their links, or that
# it has none, or that GetPR made no copy.
function Format-PullRequestText {
	param([object[]]$Copies)
	if (-not $Copies.Count) { return $null }
	$lines = [System.Collections.Generic.List[string]]::new()
	$lines.Add('Pull requests — новые комментарии:')
	foreach ($copy in $Copies) {
		if (-not $copy.Folder) {
			$lines.Add("  - $($copy.Url): GetPR не сохранил копию ($($copy.Problem)). Если она понадобится, сохрани её сам: ``GetPR $($copy.Url) -Job $($job.Number)`` (skill ``github-pr-context``).")
			continue
		}
		$since = "после $($copy.Since.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture)) UTC"
		$new = @(Get-NewPullRequestComments $copy.Folder $copy.Since)
		if (-not $new.Count) {
			$lines.Add("  - $($copy.Url): новых комментариев $since нет. Свежая копия: ``$($copy.Folder)``.")
			continue
		}
		$lines.Add("  - $($copy.Url): новых $since — $($new.Count). Свежая копия: ``$($copy.Folder)``. Прочитай их в ``Threads.md`` и ``Conversation.md`` (skill ``github-pr-context``):")
		foreach ($item in @($new | Select-Object -First $commentListLimit)) {
			$lines.Add("    - $($item.Author), $($item.Time.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture)) UTC, $($item.What): $($item.Url)")
		}
		if ($new.Count -gt $commentListLimit) { $lines.Add("    - … и ещё $($new.Count - $commentListLimit): все — в файлах копии.") }
	}
	$lines -join "`n"
}

# ---- The folder ----

# Why the session of a manual patch cannot continue in its release worktree, or $null. All patches of a release use that
# worktree, one at a time (Patchback): the session continues there only while the patch is not finished, the worktree is
# on the branch of the patch, and no other patch uses it. Patchback does not count a finished patch as a user of the
# worktree (Get-ReleaseWorktreeUser), so it could switch the branch under the agent. Returns Notice, for you, and Text,
# for the agent.
function Get-PatchWorktreeProblem {
	param([object]$Record)
	$worktree = [string]$Record.Directory
	$patchState = Read-PatchbackState $Record.Folder
	if ($patchState -and $patchState.phase -eq 'finished') {
		return [pscustomobject]@{
			Notice = "The patch is finished, and the release worktree $worktree is free for the next patch: the agent continues in the folder of the record."
			Text = "Патч завершён, и рабочая копия релиза ``$worktree`` свободна для следующего патча: Patchback может в любой момент переключить её ветку. Ты продолжаешь в папке записи: не меняй рабочую копию без моего указания."
		}
	}
	$ErrorActionPreference = 'Continue'
	$branch = "$(git -C $worktree branch --show-current 2>$null)".Trim()
	$gitDir = "$(git -C $worktree rev-parse --absolute-git-dir 2>$null)".Trim()
	$ErrorActionPreference = 'Stop'
	if (-not $branch -or $branch -cne $Record.Branch) {
		$on = if ($branch) { "the branch $branch" } else { 'no branch' }
		$onText = if ($branch) { 'на ветке `' + $branch + '`' } else { 'не на ветке' }
		return [pscustomobject]@{
			Notice = "The release worktree $worktree is on $on, not on the branch of the patch, $($Record.Branch): the agent continues in the folder of the record."
			Text = "Рабочая копия релиза ``$worktree`` сейчас $onText, а не на ветке патча ``$($Record.Branch)``: её мог занять другой патч. Ты продолжаешь в папке записи: не меняй рабочую копию и не переключай её ветку без моего указания."
		}
	}
	$user = if ($gitDir) { Get-ReleaseWorktreeUser $gitDir }
	if ($user -and -not (Test-SameFolder $user.Folder $Record.Folder)) {
		return [pscustomobject]@{
			Notice = "Another patch uses the release worktree $worktree ($($user.Folder)): the agent continues in the folder of the record."
			Text = "Рабочую копию релиза ``$worktree`` сейчас занимает другой патч (``$($user.Folder)``). Ты продолжаешь в папке записи: не меняй рабочую копию без моего указания."
		}
	}
	$null
}

function Test-SameFolder {
	param([string]$One, [string]$Two)
	[bool]($One -and $Two -and $One.TrimEnd('\', '/') -eq $Two.TrimEnd('\', '/'))
}

# The heads of the worktrees of a work of Impl that changed after the last turn of Claude, such as after a merge by
# pump or a commit of another session: Worktree, Earlier, and Head. The message tells the agent: after its turn, the
# Stop hook of Impl writes the new heads into .head-Claude, and Impl then continues the sessions.
function Get-ImplBranchChanges {
	param([object]$Record)
	if ($Record.Kind -ne 'Impl') { return @() }
	$ErrorActionPreference = 'Continue'
	$changes = @(foreach ($worktree in $Record.Worktrees) {
		$earlier = [string]$Record.KnownHeads[$worktree]
		if (-not $earlier -or -not (Test-Path -LiteralPath $worktree -PathType Container)) { continue }
		$head = "$(git -C $worktree rev-parse --verify HEAD 2>$null)".Trim()
		if ($head -and $head -ne $earlier) { [pscustomobject]@{ Worktree = $worktree; Earlier = $earlier; Head = $head } }
	})
	$ErrorActionPreference = 'Stop'
	$changes
}

# Why the session cannot continue now, or $null: a process runs it, such as an agent in another tab; or the command of
# the record prepares or runs the sessions of the record, such as Impl in another tab before its agents start (their
# panes have the session ID only in their encoded commands). The command keeps the lock file of its task, its top pane
# writes the state of its run for rboard with the folder of the record, and a manual patch marks its release worktree.
function Get-ResumeObstacle {
	if (@(Get-OpenAgentSessions @($chosen.Id) -OwnLock $script:sessionLock).Count) {
		$who = if (Test-ResumeAgentLock $chosen.Id $script:sessionLock) { 'Another ResumeAgent' } else { 'Another process' }
		return "$who runs this $Agent session ($($chosen.Id))"
	}
	# Also a task of the workflow that is not in the record yet, such as a new iteration that the command starts.
	$keys = @(@($record.Tasks) + $workflowTasks | Where-Object { $_ } | Select-Object -Unique)
	$locks = $taskLocks[$record.Kind]
	foreach ($prefix in @(if ($locks) { $locks.Keys })) {
		foreach ($key in $keys) {
			$path = Join-Path ([IO.Path]::GetTempPath()) "$prefix-$key.lock"
			if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { continue }
			# The open does not change the file; the command keeps it open without sharing.
			try { [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite).Dispose() } catch [IO.FileNotFoundException] { } catch [IO.IOException] { return "$($locks[$prefix]) runs for the task $key in another tab" } catch { }
		}
	}
	$other = @(Get-LiveRunStates | Where-Object { $_.command -ne 'ResumeAgent' -and (Test-SameFolder ([string]$_.folder) $record.Folder) })[0]
	if ($other) { return "$($other.command) runs this record in another tab$(if ($other.title) { " ($($other.title))" })" }
	if ($record.Kind -eq 'Patchback' -and $record.Directory -and (Test-Path -LiteralPath $record.Directory -PathType Container)) {
		$ErrorActionPreference = 'Continue'
		$gitDir = "$(git -C $record.Directory rev-parse --absolute-git-dir 2>$null)".Trim()
		$ErrorActionPreference = 'Stop'
		# The mark of the run alone: Get-ReleaseWorktreeUser counts also a process of the session, such as this
		# ResumeAgent after it took the lock of the session, and the first check of this function covers the session.
		$mark = if ($gitDir) { Read-PatchbackRunMark $gitDir }
		if ($mark -and (Test-SameFolder ([string]$mark.folder) $record.Folder) -and (Test-PatchbackRunAlive $mark)) {
			$patchState = Read-PatchbackState $record.Folder
			if ($patchState -and $patchState.phase -ne 'finished') { return 'Patchback runs this patch in another tab' }
		}
	}
	$null
}

# The seconds that are left for the waits of the preparation, at least 0.
function Get-PreparationSeconds {
	[int][Math]::Max(0, ($preparationEnd - [datetime]::UtcNow).TotalSeconds)
}

# ---- The tab ----

# The rows of the top pane: the task, the job, the pull requests, the session, the session file of the partner, and the
# folder of the record.
function Get-ResumePaneLines {
	@(
		[ordered]@{ label = 'Task'; links = @($taskInfo.Url); note = "$($taskInfo.Type) $($taskInfo.Title)"; warn = $false }
		[ordered]@{ label = 'Job'; links = @($job.Link | Where-Object { $_ }); note = "$($job.Number) $($job.Title)"; warn = $false }
		foreach ($link in $pullRequestLinks) { [ordered]@{ label = 'Pull request'; links = @($link.Url); note = ''; warn = $false } }
		[ordered]@{ label = 'Session'; links = @(); note = "$Agent, $($chosen.Record.Kind): $($chosen.Id)"; warn = $false }
		if ($partnerFile) { [ordered]@{ label = 'Partner'; links = @(); note = "$($partnerAgent): $partnerFile"; warn = $false } }
		[ordered]@{ label = 'Folder'; links = @(); note = $chosen.Record.Folder; warn = $false }
	)
}

# ---- Main ----

if (-not $Task) { throw 'Give the task and the agent: ResumeAgent -Task <the key or the ediProd link of a task> -Agent Claude|Codex.' }
if (-not $Agent) { throw 'Give the agent: -Agent Claude or -Agent Codex.' }
$taskId = ConvertTo-PaveTaskKey $Task
if (-not $taskId) { throw "'$Task' is not the key or the ediProd link of a task." }
$program = $Agent.ToLowerInvariant()
$terminal = if ($WhatIf) { $null } else { Get-TerminalProgram }
if (-not $WhatIf -and -not $terminal) { throw 'ResumeAgent divides the tab of Windows Terminal in which it runs: run it in Windows Terminal.' }
if (-not (Get-Command $program -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)) { throw "$program is not on PATH: ResumeAgent needs $Agent." }
$templateFile = Join-Path $PSScriptRoot 'Prompts\Resume agent.md'
if (-not (Test-Path -LiteralPath $templateFile -PathType Leaf)) { throw "The prompt file $templateFile does not exist." }
$configPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ConfigFile)
$tabColors = Read-TabColorSettings $configPath

# ---- The task ----
$session = $null
$taskInfo = $null
try {
	Write-Host 'Reading the task from ediProd...' -ForegroundColor DarkGray
	for ($attempt = 0; -not $taskInfo; $attempt++) {
		if (-not $session) { $session = Open-PaveTaskSession -Command 'ResumeAgent' -NoLogin:$NoLogin }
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
$workflowKey = [string]$taskInfo.Workflow.Key
$workflowTasks = @(@($taskId) + @($taskInfo.Tasks | Where-Object { $_ } | ForEach-Object { $_.Key }) | Where-Object { $_ } | ForEach-Object { ([string]$_).ToLowerInvariant() } | Select-Object -Unique)
Write-Host "Task:      $($taskInfo.Type) $($taskInfo.Title)$(if ($taskInfo.Status) { " ($($taskInfo.Status))" })"
Write-Host "Workflow:  $($taskInfo.Workflow.Title)"
Write-Host "Job:       $($job.Number) $($job.Title)"

# ---- The session ----
$jobFolder = Find-JobFolder $job.Number
$records = @(Get-ResumeRecords $jobFolder $job.Number)
$candidates = @(Get-ResumeCandidates $records)
$ofWorkflow = @($candidates | Where-Object { $_.Record.Scope -eq 'workflow' })
$chosen = if ($ofWorkflow.Count) { $ofWorkflow[0] } else { @($candidates)[0] }
if (-not $chosen) {
	$which = if ($Kind) { "$Kind records" } else { 'works' }
	$withoutFile = @($records | Where-Object { $_.Sessions[$Agent] }).Count
	throw "The $which of the workflow ""$($taskInfo.Workflow.Title)"" have no $Agent session with a session file$(if ($withoutFile) { " ($withoutFile $Agent sessions have no file)" }). Start the work with its command, such as Implement, Investigate, or a review."
}
Write-Host "$Agent sessions of the workflow, the newest first:"
foreach ($candidate in $candidates) {
	# After Get-ResumeCandidates, a session is in one candidate.
	$isChosen = $candidate.Id -eq $chosen.Id
	$scope = if ($candidate.Record.Scope -eq 'job') { ' (the whole job)' } else { '' }
	Write-Host ("  $(if ($isChosen) { '>' } else { ' ' }) {0,-13} {1} UTC  {2}  {3}{4}" -f $candidate.Record.Kind, $candidate.Time.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture), $candidate.Id, $candidate.Record.Folder, $scope) -ForegroundColor $(if ($isChosen) { 'White' } else { 'DarkGray' })
}
$record = $chosen.Record
$partnerAgent = if ($Agent -eq 'Claude') { 'Codex' } else { 'Claude' }
$partnerId = [string]$record.Sessions[$partnerAgent]
$partnerFile = @(Find-ResumeSessionFile $partnerAgent $partnerId $record.Directory | ForEach-Object FullName)[0]
$directory = [string]$record.Directory
$folderNote = $null
if (-not $directory -or -not (Test-Path -LiteralPath $directory -PathType Container)) {
	Write-AgentNotice "The folder of the session$(if ($directory) { ", $directory," }) does not exist: the agent continues in the folder of the record."
	if ($directory) { $folderNote = "Папки ``$directory``, в которой ты работал, больше нет: ты продолжаешь в папке записи. Не создавай её заново без моего указания." }
	$directory = $record.Folder
} elseif ($record.Kind -eq 'Patchback') {
	$problem = Get-PatchWorktreeProblem $record
	if ($problem) {
		Write-AgentNotice $problem.Notice
		$folderNote = $problem.Text
		$directory = $record.Folder
	}
}
$branchChanges = @(Get-ImplBranchChanges $record)
# Impl tells from the Claude session whether the sessions of a work are out of date, and after this turn of Claude they
# are not: when they are now, the Codex session of the work gets the reason (.stale-Codex), and the next Impl starts a
# new Codex session, which reads the files of the work. An important implementation has no Codex pane.
$codexStale = if ($Agent -eq 'Claude' -and $record.Kind -eq 'Impl' -and $record.Sessions.Codex) {
	$implState = Read-ResumeJson $record.StateFile
	if ($implState -and -not ($implState.important -and $implState.kind -ne 'design')) { Get-StaleSessionReason $implState $record.Folder }
}
$addDirs = @($record.AddDirs | Where-Object { Test-Path -LiteralPath $_ -PathType Container })
$moreDirs = @(foreach ($folder in $addDirs) { '--add-dir', $folder })
# The prompt comes after the last option: an option of claude takes the words after it until the next option.
$command = if ($Agent -eq 'Claude') { @('claude') + $moreDirs + @('--resume', $chosen.Id) + @($record.ClaudeOptions) } else { @('codex', 'resume') + $codexAgentOptions + $moreDirs + @('-C', $directory, $chosen.Id) }
# The pull requests of the record, of the branches of a work of Impl without one in its record, and of the task
# (Read-WorkTask), each once.
$branchPullRequests = @(foreach ($folder in $record.BranchFolders) { if (Test-Path -LiteralPath $folder -PathType Container) { Get-BranchPullRequest $folder } })
$found = [ordered]@{}
foreach ($url in @(@($record.PullRequests) + $branchPullRequests + @($taskInfo.PullRequests | Where-Object { $_ } | ForEach-Object { $_.Url }))) {
	$link = ConvertTo-GitHubPullRequest ([string]$url)
	if ($link -and -not $found.Contains($link.Url)) { $found[$link.Url] = $link }
}
$pullRequestLinks = @($found.Values)
# Before GetContext: it saves the copies of the pull requests of the texts of the job into the same folders.
$commentsSince = @{}
foreach ($link in $pullRequestLinks) { $commentsSince[$link.Url] = Get-CommentsSince $link $chosen.Time }
$obstacle = Get-ResumeObstacle

if ($WhatIf) {
	$recordTitle = if ($record.Title) { " `"$($record.Title)`"" } else { '' }
	Write-Host "Session:   $Agent $($chosen.Id) of $($record.Kind)$recordTitle, last turn $($chosen.Time.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture)) UTC"
	Write-Host "Folder:    $directory"
	Write-Host "Command:   $($command -join ' ') <message>"
	Write-Host "Partner:   $(if ($partnerFile) { "$partnerAgent $partnerFile" } else { 'none' })"
	foreach ($change in $branchChanges) { Write-Host "Branch:    $($change.Worktree) changed after the last turn of Claude: $($change.Earlier.Substring(0, 10)) -> $($change.Head.Substring(0, 10))" }
	if ($codexStale) { Write-Host "Codex:     $codexStale. The next Impl starts a new Codex session (.stale-Codex)." }
	foreach ($link in $pullRequestLinks) { Write-Host "PR:        $($link.Url), comments after $($commentsSince[$link.Url].ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture)) UTC" }
	if ($obstacle) { Write-Host "In use:    $obstacle. Without -WhatIf, ResumeAgent stops." -ForegroundColor Yellow }
	Write-Host 'WhatIf: ResumeAgent changed nothing. Without -WhatIf, GetContext and GetPR save the context and the pull requests again, and the agent continues below this pane.' -ForegroundColor DarkGray
	exit 0
}

# A second agent in the same session would mix their turns.
if ($obstacle) { throw "$($obstacle): go on there, or close it and start again." }
# Two runs for the same session would start two agents in it: each run keeps the lock file of the session in the temp
# folder open until it ends. Split-AgentTab removes the lock files 30 days after their last run.
$lockPath = Get-ResumeAgentLockPath $chosen.Id
# Another command can hold the file for a moment, when it checks whether a ResumeAgent keeps it (Test-ResumeAgentLock).
foreach ($lockAttempt in 1..3) {
	$script:sessionLock = try { [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None) } catch [IO.IOException], [UnauthorizedAccessException] { $null }
	if ($script:sessionLock -or $lockAttempt -eq 3) { break }
	Start-Sleep -Milliseconds 300
}
if (-not $script:sessionLock) { throw "Another ResumeAgent runs this $Agent session ($($chosen.Id)): go on there." }
try { [IO.File]::SetLastWriteTimeUtc($lockPath, [datetime]::UtcNow) } catch { }

try {
	# The hooks of the session as its command writes them at each start, such as with the path of pwsh now.
	if ($Agent -eq 'Claude' -and $record.Hooks) { $null = Write-ClaudeHookSettings $record.Folder $record.Hooks.Script -Guard:$record.Hooks.Guard }
	$contextRun = Start-AgentBackground 'GetContext.ps1' @($job.Number, '-NoLogin')
	$title = "$($job.Number) $dash $($Agent): $($record.Kind)"
	$lines = @(Get-ResumePaneLines)
	$panes = $null
	$panesStarted = $false
	try {
		# Without a Codex command, the agent alone goes below this pane: Claude or Codex.
		$panes = Split-AgentTab -Terminal $terminal -Title $title -Directory $directory -ClaudeCommand $command -Rows ($lines.Count + 3) -TabColor $tabColors.Impl -Program 'ResumeAgent' -Waiting 'the context of the job and the pull requests'
		$preparationEnd = [datetime]::UtcNow.AddMinutes($preparationMinutes)

		# ---- The context and the pull requests ----
		# One GetPR at a time: two copies of pull requests of one repository would fetch into its clone at the same
		# time.
		$copies = @(foreach ($link in $pullRequestLinks) {
			$seconds = Get-PreparationSeconds
			$result = if ($seconds -ge 5) { Wait-AgentBackground (Start-AgentBackground 'GetPR.ps1' @($link.Url, '-Job', $job.Number)) "GetPR $($link.Url)" $seconds }
			$copyFolder = Get-AgentResultFolder $result
			$problem = if (-not $copyFolder) { if ($result) { Get-AgentResultProblem $result } else { 'the time of the preparation ran out' } }
			if ($problem) { Write-AgentNotice "GetPR gave no copy of $($link.Url): $problem." }
			[pscustomobject]@{ Url = $link.Url; Folder = $copyFolder; Problem = $problem; Since = $commentsSince[$link.Url] }
		})
		$contextResult = Wait-AgentBackground $contextRun "GetContext $($job.Number)" ([Math]::Max(1, (Get-PreparationSeconds)))
		$contextFolder = Get-AgentResultFolder $contextResult
		$contextText = if ($contextFolder) {
			"Контекст задания сохранён заново: ``$contextFolder`` (skill ``ediprod-wi-context``). Перечитай его: описание, переписка, заметки и задачи workflow могли измениться."
		} else {
			Write-AgentNotice "GetContext gave no context of the job: $(Get-AgentResultProblem $contextResult). The agent saves it."
			"GetContext не сохранил контекст задания заново ($(Get-AgentResultProblem $contextResult)). Сохрани его сам: ``GetContext $($job.Number)`` (skill ``ediprod-wi-context``), и перечитай."
		}

		# ---- The message ----
		$branchText = if ($branchChanges.Count) {
			$items = @($branchChanges | ForEach-Object { "``$($_.Worktree)``: ``$($_.Earlier.Substring(0, 10))`` → ``$($_.Head.Substring(0, 10))`` (``git -C ""$($_.Worktree)"" log --oneline $($_.Earlier)..$($_.Head)``)" })
			$after = if ($Agent -eq 'Claude') { 'После твоего последнего хода' } else { 'После последнего хода Claude, твоего напарника, в этой работе' }
			"$after ветка изменилась, например после merge в pump или коммита другой сессии: $($items -join '; '). Учти это, когда рассказываешь о состоянии работы."
		}
		# The path of the session file of the partner is in a file: on the command line of the agent, the session ID in
		# it would make Get-OpenAgentSessions of the other commands count the session of the partner as open.
		$partnerPointer = $null
		if ($partnerFile) {
			$partnerPointer = Join-Path $record.Folder ".resume-partner-$Agent.txt"
			try { Write-AgentFile $partnerPointer $partnerFile } catch { Write-AgentNotice "ResumeAgent could not write $($partnerPointer): $($_.Exception.Message)"; $partnerPointer = $null }
		}
		$values = @{
			WORK = "$($kindTexts[$record.Kind])$(if ($record.Title) { " «$($record.Title)»" })"
			FOLDERS = $(if (Test-SameFolder $record.Folder $directory) { "Папка записи и твоя рабочая папка: ``$directory``." } else { "Файлы записи — в папке ``$($record.Folder)``, а работаешь ты в ``$directory``." })
			TASK = "$($taskInfo.Type) «$($taskInfo.Title)» ($($taskInfo.Url))"
			WORKFLOW = $taskInfo.Workflow.Title
			JOB = "$($job.Number) «$($job.Title)» ($($job.Link))"
			SINCE = "$($chosen.Time.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture)) UTC"
			FOLDER_NOTE = $folderNote
			BRANCH = $branchText
			CONTEXT = $contextText
			PULL_REQUESTS = Format-PullRequestText $copies
			PARTNER = $partnerAgent
			PARTNER_LOG = $partnerPointer
			# The hooks of Impl and Investigate bring the remarks and the questions of the partner to Claude.
			HOOKS = $(if ($Agent -eq 'Claude' -and $record.Hooks) { 'Если хук пришлёт замечания, запросы или вопросы без ответа, ничего не исправляй и не отвечай на них сам: перечисли их и жди моих указаний.' })
		}
		$prompt = Format-AgentTemplate ([IO.File]::ReadAllText($templateFile)) $values
		# A command that started while this one waited, such as Impl in another tab.
		$obstacle = Get-ResumeObstacle
		if ($obstacle) { throw "$obstacle, which started while ResumeAgent prepared the message: go on there." }
		# The hooks of Impl and Investigate do not keep the first message of the command (.start-Claude.md) in
		# UserPrompts.md as your message, which a later session of the work reads.
		if ($Agent -eq 'Claude' -and $record.Kind -in 'Impl', 'Investigation') { Write-AgentFile (Join-Path $record.Folder '.start-Claude.md') $prompt }
		if ($codexStale) { Write-AgentFile (Join-Path $record.Folder '.stale-Codex') $codexStale }
		Start-AgentPanes $panes $prompt $null $null
		$panesStarted = $true
	} finally {
		# An error or Ctrl+C after the division: the pane of the agent must not start without its message.
		if ($panes -and -not $panesStarted) { Stop-AgentPanes $panes 'ResumeAgent' }
	}

	Write-Host "ResumeAgent: $Agent continues its session in the pane below." -ForegroundColor DarkGray
	# The line State of the top pane tells whether the agent works or waits for you, and rboard shows it on the card of
	# the task (Common\RunState.ps1). The phase comes from impl.json or investigation.json.
	$stateFile = if ($record.Kind -in 'Impl', 'Investigation') { $record.StateFile }
	$watch = if ($Agent -eq 'Claude') {
		New-AgentPaneWatch -ClaudeSession $chosen.Id -NoCodex -StateFile $stateFile -Command 'ResumeAgent' -Job $job.Number -Task $taskId -Title $title -Folder $record.Folder
	} else {
		New-AgentPaneWatch -CodexSession $chosen.Id -StateFile $stateFile -Command 'ResumeAgent' -Job $job.Number -Task $taskId -Title $title -Folder $record.Folder
	}
	if (-not (Wait-AgentPaneLinks $lines 'ResumeAgent' $watch)) { Show-AgentPaneLines $lines }
} finally {
	# Also after Ctrl+C, which runs no trap: ResumeAgent typed in a shell would keep the lock until the shell ends.
	$script:sessionLock.Dispose()
	$script:sessionLock = $null
}
# The shell of the pane stays in the folder of the agent.
Set-Location -LiteralPath $directory
exit 0
