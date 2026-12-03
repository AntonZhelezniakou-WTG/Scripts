<#
.SYNOPSIS
Divides the current terminal tab into panes in which Codex and Claude work on an issue of the issue workspace together.

.DESCRIPTION
An issue is a problem, a question, or a request from any source, such as an ediProd incident (CS) about a SCOM alert, a
work item that you investigate, or a Teams thread. The issue workspace (-Root, by default .Issues in the folder of the
default owner of Configuration\Paths.json) keeps the files of each issue in its own folder, and its AGENTS.md gives the
rules of the work. Issue finds the folder of the issue, or names a new one, and starts the agents. Give the source:
  - Issue <job number | ediProd link | job key>: an ediProd job. GetContext saves its context first, in this pane. The
    folder of a new issue is the job number.
  - Issue <link>: another source, such as a Teams thread. The folder of a new issue gets the name of -Name, or Issue asks
    for it: a short English description, 60 characters at most, without < > : " / \ | ? * and the backtick, and
    without a dot at its start or end.
  - Issue <folder>: the folder of an issue in the workspace, its path or its name.
  - Issue -Name <name> -Text <request>: an issue without a number and a link. The request is the source.
  - Issue: Issue asks for the source. Enter takes the link or the job number in the clipboard.

Put a link in single quotes: PowerShell divides a link without quotes at each &, such as in a Teams link, and runs each
part before an & as a background job. Or start Issue without a source, and paste the link into the answer.

Issue finds an issue by the name of its folder, or by the job number, the job key, or the source link in its issue.md or
.issue.json: a Teams link by its conversation (19:...@thread...) and the message of the thread. When more folders match,
Issue asks which one. A new folder has only .issue.json: Codex writes issue.md, as AGENTS.md tells.

Issue asks what the agents must do (-Text answers): for a new issue, Enter tells them to investigate it; for an issue
that continues, Enter tells them to continue, and a text gives them the new information, such as the answers of
colleagues.

An incident (CS) gets a task in work, so that ediProd shows the work on it: of the open tasks of the context, in the order
of the workflows and of their sequence, your suspended task, else the first task that can start, without an assignee or
with you as the assignee ("staff" in ~\ediProd.toml). TakeTask -Start puts it into work (WRK), and ediProd then suspends
the task that you work on. When a task of the incident is in work already, Issue does not change ediProd. The top pane and
the prompts name the task. -NoStart does not change ediProd.

Triage: Issue -Task <triage task> works on a triage task (TRI) of an incident, in the folder and the sessions of the
issue of its job. TakeTask -Start puts that task into work, as above. Enter at the question tells the agents to do the
triage, also in an issue that continues, unless its last start was this triage. When the agents agree on the result,
Codex writes triage.md, the text for ediProd in English, and triage.json (Common\TriageResult.ps1 gives the form) in the
folder, and Claude checks both. The top pane then shows the result in the line Triage, and the line Action has the
buttons of FinishTriage, which opens in a pane under the top pane:
  F  Finish triage: the text of triage.md goes into the notes of the triage task, which is completed (35 minutes).
  I  The box of the investigation task: Finish also completes the investigation task (INV) after the triage task (14
     minutes), with a note with the link of the triage task. The result turns it on when it answers the incident fully.
  Q  Ask questions: the questions of triage.md go into a Question task (QUE) for the staff member of the result, before
     the triage task, which stays open. After the answers, the agents continue the triage.
  E  Opens triage.md, which you can change before Finish.
A key acts when it comes alone, and Esc cancels the action during its wait. The agents can also propose an escalation of
the incident into a defect, as in any issue of an incident, and changes of knowledge.

The tab: this pane stays on the top with the links. Its row State tells whether each agent works or waits for you, and
the pane rings the bell of Windows Terminal when an agent begins to wait for you (bellStyle of the profile sets how).
Below it, Codex is on the left and Claude on the right, with Claude in Chrome (--chrome). Both run in the workspace
folder, so that both load its AGENTS.md, and Claude keeps the sessions of all issues in one project of the folder
(claude --resume and /resume there list them). The first message gives each agent the folder, the source, the request,
and the files of the partner exchange (.knowledge\partner-exchange.md of the workspace): .Comm_<issue>_Codex.md and
.Comm_<issue>_Claude.md in the folder of the issue, with both session IDs.

Sessions: .issue.json in the folder keeps the sessions of the agents. A later Issue for the same issue continues them,
also a session that the header of an exchange file of an earlier pair names (Client and Session), such as of a pair that
started without Issue: of the sessions of an agent, the one that changed last. -Fresh starts new sessions, which read the
files of the folder. Another tab that runs a session of the issue stops Issue.

The tab has the color "issue" of the [tabColors] table in ~\ediProd.toml (#C43335 by default).

Exit codes:
  0    Issue divided the tab and gave the agents their prompts.
  1    A value is not valid, you stopped Issue, or it could not divide the tab or prepare the issue.
  130  Ctrl+C stopped Issue.

.PARAMETER Source
The source of the issue: an ediProd job number (WI, CS, or PRJ), an ediProd link or job key, another link such as a
Teams thread, or the folder of an issue in the workspace (its path or its name).

.PARAMETER Task
A triage task (TRI) of an incident, its key or its ediProd link: Issue works on its triage (see Triage above). The job of
the task is the source: give no other source, or its job number.

.PARAMETER Name
The name of the folder of a new issue without a job number: a short English description. Without it, Issue asks.

.PARAMETER Text
What the agents must do, or the new information for an issue that continues. Without it, Issue asks.

.PARAMETER Fresh
Starts new sessions of the agents for an issue that has sessions.

.PARAMETER NoContext
Does not start GetContext for an ediProd job. The agents save the context themselves when they need it.

.PARAMETER NoStart
Does not put a task of an incident into work.

.PARAMETER NoLogin
Gives -NoLogin to GetContext and TakeTask: they do not start EdiLogin when ediProd does not accept the sign-in of the edi
CLI.

.PARAMETER Root
The issue workspace. Default: <githubBase>\<defaultOwner>\.Issues of Configuration\Paths.json.

.PARAMETER ConfigFile
The settings file with the [tabColors] table. Default: ~\ediProd.toml.

.PARAMETER Help
Shows this help.

.EXAMPLE
Issue CS02520185
Starts or continues the work on the incident: GetContext saves its context, a task of the incident goes into work, and
the agents work in its folder.

.EXAMPLE
Issue 'https://teams.microsoft.com/l/message/19:abc@thread.tacv2/1731658867000?tenantId=...&parentMessageId=1731658867000' -Name 'xT builds stuck in DAT queue'
Starts the work on a Teams thread in a new folder with this name, or continues it when a folder has the thread. The link
is in single quotes because of its &.

.EXAMPLE
Issue
Asks for the source: paste a link, or press Enter for the link in the clipboard.

.EXAMPLE
[[command]] in ~\ediProd.toml: name = "Issue", run = "Issue", args = ["{JobNumber}"], for = "Job", mode = "tab", tabColor = "investigate"
The command of board, GetWIs, and rboard for an incident or a work item: Issue runs in a new tab, which it divides.

.EXAMPLE
[[command]] in ~\ediProd.toml: name = "Triage", run = "Issue", args = ["-Task", "{TaskKey}"], for = "Task", mode = "tab", tabColor = "issue", taskTypes = ["TRI"]
The command of rboard for a triage task: Issue works on its triage in a new tab.
#>

#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0)]
	[string]$Source,
	[string]$Task,
	[string]$Name,
	[string]$Text,
	[switch]$Fresh,
	[switch]$NoContext,
	[switch]$NoStart,
	[switch]$NoLogin,
	[string]$Root,
	[string]$ConfigFile = (Join-Path $HOME 'ediProd.toml'),
	[Alias('h')]
	[switch]$Help
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
$PSNativeCommandUseErrorActionPreference = $false
. (Join-Path $PSScriptRoot 'Common\common.ps1')

trap {
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 130 }
	Write-ErrorLine ("Issue: $($_.Exception.Message)")
	exit 1
}

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	return
}

$pwsh = (Get-Process -Id $PID).Path
$dash = [char]0x2014
$tick = [char]96
$stateName = '.issue.json'
$sessionPattern = '^[0-9A-Fa-f]{8}-([0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12}\z'

# ---- The source ----

# A text with the escapes of links decoded, so that a link in issue.md and the same link in another form match.
function ConvertFrom-LinkText {
	param([string]$Value)
	$decoded = try { [Uri]::UnescapeDataString([string]$Value) } catch { [string]$Value }
	$decoded.Replace('&amp;', '&')
}

# The kind of the source: Job (a job number), EdiProd (an ediProd link or the key of a job), Link (another link, such as
# a Teams thread), Folder (the folder of an issue in the workspace), or Request (no source: the request is the source).
function Resolve-IssueSource {
	param([string]$Value, [string]$Workspace)
	$value = ([string]$Value).Trim()
	if (-not $value) { return [pscustomobject]@{ Kind = 'Request'; Value = $null } }
	if ($value -match '^(?i:WI|CS|PRJ)\d+\z') { return [pscustomobject]@{ Kind = 'Job'; Value = $value.ToUpperInvariant() } }
	if ($value -match '^(?i)https?://') {
		$uri = $null
		if (-not [Uri]::TryCreate($value, [UriKind]::Absolute, [ref]$uri)) { throw "'$value' is not a valid link." }
		return [pscustomobject]@{ Kind = $(if ($uri.Host -match '(^|\.)ediprod\.') { 'EdiProd' } else { 'Link' }); Value = $value }
	}
	if ($value -match $sessionPattern) { return [pscustomobject]@{ Kind = 'EdiProd'; Value = $value } }
	foreach ($path in @($value, (Join-Path $Workspace $value))) {
		if (-not (Test-Path -LiteralPath $path -PathType Container)) { continue }
		$full = (Resolve-Path -LiteralPath $path).ProviderPath.TrimEnd('\')
		if ((Split-Path $full) -ne $Workspace -or (Split-Path $full -Leaf).StartsWith('.')) { throw "$full is not the folder of an issue in $Workspace." }
		return [pscustomobject]@{ Kind = 'Folder'; Value = $full }
	}
	throw "'$value' is not a job number, a link, or the folder of an issue in $Workspace."
}

# The texts by which issue.md or .issue.json of a folder names the source, in groups: a folder matches when its text has
# each text of a group. A Teams link names its thread by the conversation (19:...@thread...) and the message of the
# thread, the parent message of a reply.
function Get-SourceKeys {
	param([object]$IssueSource, [object]$Job)
	$groups = [System.Collections.Generic.List[object]]::new()
	if ($Job.Number) { $groups.Add(@($Job.Number)) }
	if ($Job.Key) { $groups.Add(@($Job.Key)) }
	if ($IssueSource.Kind -in 'Link', 'EdiProd' -and $IssueSource.Value) {
		$decoded = ConvertFrom-LinkText $IssueSource.Value
		$conversation = [regex]::Match($decoded, '19:[^/?&#\s]+@(?:thread\.[A-Za-z0-9]+|unq\.gbl\.spaces)')
		$key = [regex]::Match($decoded, '[0-9A-Fa-f]{8}-([0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12}')
		if ($conversation.Success) {
			$message = [regex]::Match($decoded, '(?i)[?&]parentMessageId=(\d+)')
			if (-not $message.Success -or $message.Groups[1].Value -eq '0') { $message = [regex]::Match($decoded, "$([regex]::Escape($conversation.Value))/(\d{10,})") }
			$groups.Add(@($conversation.Value) + @(if ($message.Success) { $message.Groups[1].Value }))
		} elseif ($IssueSource.Kind -eq 'EdiProd' -and $key.Success) {
			$groups.Add(@($key.Value))
		} else {
			$groups.Add(@($decoded.Split('#')[0].TrimEnd('/')))
		}
	}
	, $groups.ToArray()
}

# The folders of the workspace whose issue.md or .issue.json names the source. The folder with the name of the job
# number is the only one then: another issue can name the job as a related job.
function Find-IssueFolders {
	param([string]$Workspace, [object[]]$Keys, [string]$Number)
	if ($Number) {
		$direct = Join-Path $Workspace $Number
		if (Test-Path -LiteralPath $direct -PathType Container) { return , @((Get-Item -LiteralPath $direct).FullName) }
	}
	$found = [System.Collections.Generic.List[string]]::new()
	foreach ($folder in @(Get-ChildItem -LiteralPath $Workspace -Directory | Where-Object { -not $_.Name.StartsWith('.') } | Sort-Object Name)) {
		$texts = foreach ($file in 'issue.md', $stateName) {
			$path = Join-Path $folder.FullName $file
			if (Test-Path -LiteralPath $path -PathType Leaf) { [IO.File]::ReadAllText($path) }
		}
		$text = ConvertFrom-LinkText (@($texts) -join "`n")
		if (-not $text.Trim()) { continue }
		foreach ($group in $Keys) {
			if (-not @($group | Where-Object { $text.IndexOf([string]$_, [StringComparison]::OrdinalIgnoreCase) -lt 0 }).Count) {
				$found.Add($folder.FullName)
				break
			}
		}
	}
	, $found.ToArray()
}

# The folder of the issue from the folders that match: one folder, or the folder that you select. 0 gives a new issue,
# such as when the job is only a related job of another issue.
function Select-IssueFolder {
	param([string[]]$Folders)
	if ($Folders.Count -le 1) { return @($Folders)[0] }
	Write-Host 'More issues name this source:' -ForegroundColor Cyan
	for ($index = 0; $index -lt $Folders.Count; $index++) { Write-Host "  $($index + 1). $(Split-Path $Folders[$index] -Leaf)" }
	Write-Host '  0. A new issue'
	while ($true) {
		$answer = Read-AgentAnswer 'Issue [1]'
		if (-not $answer) { $answer = '1' }
		if ($answer -eq '0') { return $null }
		if ($answer -match '^\d+$' -and [int]$answer -ge 1 -and [int]$answer -le $Folders.Count) { return $Folders[[int]$answer - 1] }
		if (Test-AgentNoMoreAnswers $answer) { throw "Give a number from 0 to $($Folders.Count)." }
		Write-AgentNotice "Give a number from 0 to $($Folders.Count)."
	}
}

# Why a name cannot be the name of the folder of a new issue, or $null. Any character of a Windows folder name is good,
# except a backtick: the prompts give the paths of the folder as code in backticks. A name with a leading dot is not an
# issue (Find-IssueFolders skips it), Windows drops a trailing dot, and a device name, such as NUL or COM1, is not a
# folder. A job number or a job key is a source of another kind (Resolve-IssueSource).
function Test-IssueName {
	param([string]$Value)
	$invalid = @([IO.Path]::GetInvalidFileNameChars()) + [char]96
	if ($Value.IndexOfAny([char[]]$invalid) -ge 0) { return 'Do not use the characters < > : " / \ | ? *, the backtick, and control characters, such as a tab.' }
	if ($Value.Length -gt 60) { return 'Use not more than 60 characters.' }
	if ($Value.StartsWith('.') -or $Value.EndsWith('.')) { return 'Do not start or end the name with a dot.' }
	if ($Value -match '^(?i:CON|PRN|AUX|NUL|COM[0-9¹²³]|LPT[0-9¹²³])(\..*)?\z') { return "$Value is a device name of Windows: give another name." }
	if ($Value -match '^(?i:WI|CS|PRJ)\d+\z' -or $Value -match $sessionPattern) { return "$Value names an ediProd job: give it as the source, without -Name." }
	$null
}

# The name of the folder of a new issue without a job number: -Name, or the answer to a question.
function Read-IssueName {
	param([string]$Workspace, [string]$Initial)
	$value = $Initial
	while ($true) {
		if (-not $value) {
			$value = Read-AgentAnswer 'Folder of the new issue (a short English description)'
			if (Test-AgentNoMoreAnswers $value) { throw 'Give the name of the folder of the new issue with -Name.' }
		}
		$value = ([string]$value).Trim()
		$problem = if (-not $value) {
			'Write a short English description of the issue.'
		} elseif ($nameProblem = Test-IssueName $value) {
			$nameProblem
		} elseif (Test-Path -LiteralPath (Join-Path $Workspace $value)) {
			"$(Join-Path $Workspace $value) exists: give another name, or give that folder as the source."
		}
		if (-not $problem) { return $value }
		if ($Initial -or [Console]::IsInputRedirected) { throw $problem }
		Write-AgentNotice $problem
		$value = $null
	}
}

# ---- The context ----

# Saves the context of an ediProd job with GetContext, in this pane, which shows its output. Returns { Folder; Number;
# Key; Title; Link }, or $null.
function Save-JobContext {
	param([string]$Value)
	Write-Host "Saving the context of $Value with GetContext..." -ForegroundColor DarkGray
	$arguments = @($Value) + @(if ($NoLogin) { '-NoLogin' })
	$output = @(& $pwsh -NoProfile -File (Join-Path $PSScriptRoot 'GetContext.ps1') @arguments 2>&1 | ForEach-Object {
		$line = "$_"
		Write-Host $line -ForegroundColor DarkGray
		$line
	})
	$code = $LASTEXITCODE
	if ($code -eq 130) { throw [System.Management.Automation.PipelineStoppedException]::new() }
	$folder = Get-AgentResultFolder ([pscustomobject]@{ Code = $code; Output = $output })
	if (-not $folder) {
		Write-AgentNotice "GetContext gave no context (exit code $code)."
		return $null
	}
	# The job is in "job" of context.json; a context of an earlier GetContext has it in "workItem".
	$json = try { [IO.File]::ReadAllText((Join-Path $folder 'context.json')) | ConvertFrom-Json } catch { $null }
	$item = if ($json.job) { $json.job } else { $json.workItem }
	$number = if ($item.number) { [string]$item.number } elseif ((Split-Path (Split-Path $folder) -Leaf) -match '^((?:WI|CS|PRJ)\d+)') { $Matches[1] }
	[pscustomobject]@{ Folder = $folder; Number = $number; Key = [string]$item.key; Title = [string]$item.title; Link = [string]$item.link }
}

# ---- The task of an incident ----

# The task of an incident to put into work, from context.json of GetContext: of the open tasks, in the order of the
# workflows and of their sequence, a task in work (Working). Else your suspended task, else the first task that can
# start, without an assignee or with you as the assignee. $null when the incident has no such task.
function Select-IncidentTask {
	param([string]$ContextFolder, [string]$Staff)
	$data = try { [IO.File]::ReadAllText((Join-Path $ContextFolder 'context.json')) | ConvertFrom-Json } catch { $null }
	$tasks = @(foreach ($workflow in @($data.workflows.items)) { @($workflow.tasks) | Where-Object { $_ -and $_.status -notin 'CLS', 'CAN' } })
	$working = @($tasks | Where-Object status -eq 'WRK')[0]
	if ($working) { return [pscustomobject]@{ Task = $working; Working = $true } }
	$task = $(if ($Staff) { @($tasks | Where-Object { $_.assignee -eq $Staff -and $_.status -eq 'SUS' })[0] }) ??
		@($tasks | Where-Object { $_.startable -eq $true -and (-not $_.assignee -or $_.assignee -eq $Staff) })[0]
	if ($task) { [pscustomobject]@{ Task = $task; Working = $false } }
}

# Starts TakeTask -Start for a task, in this pane. Returns { Code; Output }.
function Invoke-TakeTaskStart {
	param([string]$TaskId)
	$arguments = @($TaskId, '-Start') + @(if ($NoLogin) { '-NoLogin' })
	$output = @(& $pwsh -NoProfile -File (Join-Path $PSScriptRoot 'TakeTask.ps1') @arguments 2>&1 | ForEach-Object { "$_" })
	[pscustomobject]@{ Code = $LASTEXITCODE; Output = $output }
}

# Puts a task of the incident into work, as the help tells: the triage task of -Task (Triage), or else the task of
# Select-IncidentTask. Returns { Pane; Prompt; Warn }: the note of the top pane and the line of the prompts, or $null
# for a job that is not an incident, without a triage task.
function Start-IncidentTask {
	param([object]$Job, [object]$Context, [object]$Triage)
	if (-not $Triage -and $Job.Number -notmatch '^CS\d+\z') { return $null }
	$agentNote = "TakeTask сам не запускай: Issue уже решил, какая задача инцидента в работе."
	if ($NoStart) { return [pscustomobject]@{ Pane = 'not started: -NoStart'; Prompt = "Задачу инцидента в работу не бери, TakeTask не запускай: я дал $(Format-Code '-NoStart')."; Warn = $false } }
	if ($Triage) {
		$choice = [pscustomobject]@{
			Task = [pscustomobject]@{ key = $Triage.Key; sequence = $Triage.Sequence; description = $Triage.Title; type = $Triage.Type; assignee = $Triage.Assignee }
			Working = $Triage.Status -eq 'WRK'
		}
	} else {
		if (-not $Context) {
			return [pscustomobject]@{
				Pane = 'not started: no context'; Warn = $true
				Prompt = "Issue не взял задачу инцидента в работу: контекста нет. Сохрани контекст и возьми первую задачу, которую можно начать, командой $(Format-Code 'TakeTask <ключ задачи> -Start -NoLogin')."
			}
		}
		$staff = try { Read-StaffCodeSetting $configPath } catch { $null }
		$choice = Select-IncidentTask $Context.Folder $staff
		if (-not $choice) {
			Write-AgentNotice "Issue: $($Job.Number) has no open task that can go into work."
			return [pscustomobject]@{ Pane = 'none can go into work'; Prompt = "Issue не взял задачу инцидента в работу: нет открытой задачи, которую можно начать. $agentNote"; Warn = $true }
		}
	}
	$task = $choice.Task
	$name = "$($task.sequence) $($task.description) ($($task.type))"
	$key = Format-Code $task.key
	if ($choice.Working) {
		Write-Host "The task $name of $($Job.Number) is in work of $($task.assignee)." -ForegroundColor DarkGray
		return [pscustomobject]@{ Pane = "$name, in work of $($task.assignee)"; Prompt = "Задача инцидента $name уже в работе у $($task.assignee), ключ $key. $agentNote"; Warn = $false }
	}
	Write-Host "Putting the task $name of $($Job.Number) into work with TakeTask..." -ForegroundColor DarkGray
	$result = Invoke-TakeTaskStart $task.key
	$message = @($result.Output | Where-Object { $_.Trim() }) -join ' '
	if ($result.Code -eq 130) { throw [System.Management.Automation.PipelineStoppedException]::new() }
	if ($result.Code -ne 0) {
		Write-AgentNotice "TakeTask could not put the task $name into work (exit code $($result.Code)): $message"
		return [pscustomobject]@{ Pane = "$name, not in work: TakeTask failed"; Prompt = "Issue не смог взять в работу задачу инцидента $name (ключ $key): $message Скажи мне об этом. $agentNote"; Warn = $true }
	}
	Write-Host $message -ForegroundColor DarkGray
	$inWork = $message -match '\(WRK\)'
	[pscustomobject]@{
		Pane = "$name$(if ($inWork) { ', in work' } else { ": $message" })"; Warn = -not $inWork
		Prompt = "$(if ($inWork) { "Issue взял в работу задачу инцидента $name, ключ $key." } else { "Issue не взял в работу задачу инцидента $name (ключ $key): $message" }) $agentNote"
	}
}

# ---- The triage task ----

# The triage task of -Task from ediProd: Key, Url, Title, Type, Sequence, Status, Assignee (a staff code, or $null), and
# Job (the job number). Throws for a task of another type, or for a closed one: its triage is over.
function Read-TriageTask {
	param([string]$TaskId)
	Write-Host 'Reading the triage task from ediProd...' -ForegroundColor DarkGray
	$session = $null
	$record = $null
	$number = $null
	try {
		for ($attempt = 0; -not $record; $attempt++) {
			if (-not $session) { $session = Open-PaveTaskSession -Command 'Issue' -NoLogin:$NoLogin }
			try {
				$found = Get-PaveReviewTask $session $TaskId
				if (-not $found) { throw "ediProd has no task $TaskId." }
				$number = Get-PaveWorkflowJob $session $found.P9_FH_ProcessHeader $found.P9_ParentID
				$record = $found
			} catch [System.UnauthorizedAccessException] {
				# ediProd can end the session of edi: once more with a new one.
				if ($_.Exception.Message -ne $paveSessionEnded -or $attempt -ge 1) { throw }
				Close-GlowSession $session
				$session = $null
			}
		}
	} finally {
		if ($session) { Close-GlowSession $session }
	}
	$assignee = ConvertTo-PaveText $record.P9_GS_NKAssignedStaffMember
	$task = [pscustomobject]@{
		Key = $TaskId; Url = "$paveLinkBase/ProcessTaskForJob/$($TaskId)?lang=en-gb"
		Title = ConvertTo-PaveText $record.P9_Description; Type = ConvertTo-PaveText $record.P9_Type; Sequence = [int]($record.P9_Sequence ?? 0)
		Status = ConvertTo-PaveText $record.P9_Status; Assignee = $(if ($assignee) { $assignee }); Job = $(if ($number) { ([string]$number).ToUpperInvariant() })
	}
	$name = "$($task.Sequence) $($task.Title)"
	if ($task.Type -ne 'TRI') { throw "The task $name has the type $($task.Type), not TRI: -Task takes a triage task." }
	if ($task.Job -notmatch '^(?:WI|CS|PRJ)\d+\z') { throw "ediProd did not return the job of the task $name." }
	if ($task.Status -in 'CLS', 'CAN') { throw "The triage task $name is closed ($($task.Status)): continue the work on the incident with Issue $($task.Job)." }
	$task
}

# The line of the prompts for a triage: the result, its files, and the buttons of the top pane (Common\TriageResult.ps1
# gives the form of triage.json).
function Format-TriagePrompt {
	param([object]$Triage, [string]$Agent, [string]$Folder)
	$key = Format-Code $Triage.Key
	$notes = Format-Code (Join-Path $Folder 'triage.md')
	$result = Format-Code (Join-Path $Folder 'triage.json')
	# The folder of an issue can have a ' in its name.
	$check = Format-Code "pwsh -NoProfile -File '$((Join-Path $PSScriptRoot 'FinishTriage.ps1').Replace("'", "''"))' '$($Folder.Replace("'", "''"))' -Task $($Triage.Key) -Check"
	$who = if ($Agent -eq 'Codex') { "Когда вы с Claude согласны с итогом, напиши $notes, затем $result, проверь их командой PowerShell $check и покажи мне итог. Claude проверяет оба файла." } else { "Когда вы с Codex согласны с итогом, Codex пишет $notes и $result, ты проверяешь оба файла, также командой PowerShell (не bash: кавычки) $check." }
	@(
		"Это триаж: задача $($Triage.Sequence) $($Triage.Title) (TRI, ключ $key) ждёт его итог — что случилось, влияние, причина или гипотеза, что сделано и что дальше."
		$who
		"$notes — текст для Task Notes на английском, в Markdown. В $($result): $(Format-Code 'task') — ключ задачи триажа; $(Format-Code 'outcome') — $(Format-Code 'done') или $(Format-Code 'questions'); $(Format-Code 'summary') — итог одной фразой по-русски; $(Format-Code 'closeInvestigation') — $(Format-Code 'true'), когда итог исчерпывающий и следующая задача Investigation (INV) не нужна; $(Format-Code 'staff') — для $(Format-Code 'questions'): код сотрудника, который отвечает."
		"Триаж завершаю я кнопкой в верхней панели: при $(Format-Code 'done') текст $notes уходит в заметки задачи триажа, и она закрывается, а с $(Format-Code 'closeInvestigation') закрывается и INV. При $(Format-Code 'questions') в $notes — вопросы на английском: кнопка создаёт задачу QUE для $(Format-Code 'staff') перед задачей триажа, а та остаётся открытой; когда я передам ответы, обновите итог."
		"Если итог исчерпывающий, предложите закрыть INV; если нужен дефект, предложите эскалацию. Если триаж показал пробел в knowledge (папка $(Format-Code '.knowledge') рабочей папки или knowledge WTG), предложите мне правку и внесите её после моего «да». Задачи триажа, INV и QUE сами в ediProd не меняйте."
	) -join ' '
}

# ---- Sessions ----

function Get-CodexSessionFile {
	param([string]$Id)
	if ($Id -notmatch $sessionPattern) { return $null }
	$sessions = Join-Path $(if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $HOME '.codex' }) 'sessions'
	Get-ChildItem -LiteralPath $sessions -Recurse -File -Filter "rollout-*-$Id.jsonl" -ErrorAction SilentlyContinue | Select-Object -First 1
}

# The sessions that the headers of the exchange files of the folder name (Client and Session), by agent: the newest file
# of an agent wins.
function Get-ExchangeSessions {
	param([string]$Folder)
	$result = @{}
	foreach ($file in @(Get-ChildItem -LiteralPath $Folder -File -Force -Filter '.Comm_*.md' -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc)) {
		$client = $null
		$session = $null
		foreach ($line in [IO.File]::ReadLines($file.FullName)) {
			if (-not $line.Trim()) { break }
			if ($line -match '^Client:\s*(Claude|Codex)\s*$') { $client = (Get-Culture).TextInfo.ToTitleCase($Matches[1].ToLowerInvariant()) }
			elseif ($line -match '^Session:\s*(\S+)') { $session = $Matches[1] }
		}
		if ($client -and $session) { $result[$client] = $session }
	}
	$result
}

# The session of an agent that continues: of the sessions that have a file, the one that changed last, or $null.
function Select-AgentSession {
	param([string]$Agent, [string[]]$Ids, [string]$Workspace)
	$known = @(foreach ($id in @($Ids | Where-Object { $_ -match $sessionPattern } | Select-Object -Unique)) {
		$file = if ($Agent -eq 'Claude') { Find-ClaudeSessionFile $id $Workspace } else { Get-CodexSessionFile $id }
		if ($file) { [pscustomobject]@{ Id = $id; Time = $file.LastWriteTimeUtc } }
	})
	@($known | Sort-Object Time -Descending)[0].Id
}

# The names of the exchange files in the folder: the names of the files that it has, else .Comm_<issue>_<agent>.md with
# a hyphen for each space (.knowledge\partner-exchange.md).
function Get-ExchangeFiles {
	param([string]$Folder)
	$base = (Split-Path $Folder -Leaf) -replace ' ', '-'
	$files = @{}
	foreach ($agent in 'Claude', 'Codex') {
		$existing = Get-ChildItem -LiteralPath $Folder -File -Force -Filter ".Comm_*_$agent.md" -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1
		$files[$agent] = if ($existing) { $existing.FullName } else { Join-Path $Folder ".Comm_$($base)_$agent.md" }
	}
	$files
}

# ---- Prompts ----

function Format-Code {
	param([string]$Value)
	"$tick$Value$tick"
}

# The first message of an agent: the whole template of a new session, or Prompts\Continue issue.md for a session that
# continues.
function New-IssuePrompt {
	param([string]$Agent, [bool]$Continue, [hashtable]$Common, [hashtable]$Own)
	$values = @{}
	foreach ($key in $Common.Keys) { $values[$key] = $Common[$key] }
	foreach ($key in $Own.Keys) { $values[$key] = $Own[$key] }
	$name = if ($Continue) { 'Continue issue.md' } else { "Issue $Agent.md" }
	Format-AgentTemplate ([IO.File]::ReadAllText((Join-Path $PSScriptRoot "Prompts\$name"))) $values
}

# ---- Main ----

$terminal = Get-TerminalProgram
if (-not $terminal) { throw 'Issue divides the tab of Windows Terminal in which it runs: run it in Windows Terminal.' }
foreach ($program in 'claude', 'codex') {
	if (-not (Get-Command $program -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)) { throw "$program is not on PATH: Issue needs Claude and Codex." }
}
foreach ($template in 'Issue Claude.md', 'Issue Codex.md', 'Continue issue.md') {
	if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot "Prompts\$template") -PathType Leaf)) { throw "The prompt file $(Join-Path $PSScriptRoot "Prompts\$template") does not exist." }
}
if (-not $Root) {
	$paths = Get-PathsConfig
	$Root = Join-Path $paths.githubBase "$($paths.defaultOwner)\.Issues"
}
if (-not (Test-Path -LiteralPath (Join-Path $Root 'AGENTS.md') -PathType Leaf)) { throw "$Root is not the issue workspace: it has no AGENTS.md." }
$workspace = (Resolve-Path -LiteralPath $Root).ProviderPath.TrimEnd('\')
# A triage: the job of the triage task is the source.
$triageTask = $null
if ($Task) {
	$taskKey = ConvertTo-PaveTaskKey $Task
	if (-not $taskKey) { throw "'$Task' is not the key or the ediProd link of a task." }
	if ($Name) { throw '-Task works on the issue of the job of the task, whose folder is the job number: give no -Name.' }
	. (Join-Path $PSScriptRoot 'Common\TriagePane.ps1')
	$triageTask = Read-TriageTask $taskKey
	if ($Source -and $Source.Trim() -ne $triageTask.Job) { throw "The triage task is a task of $($triageTask.Job), not of $($Source.Trim()): give no source with -Task." }
	$Source = $triageTask.Job
}
# PowerShell divides a link without quotes at each &, and runs each part before an & as a background job. Without a
# source, Issue asks for it: a link that you paste into the answer stays whole. Enter takes the link or the job number in
# the clipboard.
if (-not $Source -and -not $Name) {
	$clip = ([string]$(try { Get-Clipboard -Raw -ErrorAction Stop } catch { $null })).Trim()
	$suggested = if ($clip -match '^(?i)https?://\S+\z' -or $clip -match '^(?i:WI|CS|PRJ)\d+\z') { $clip }
	$shown = if ($suggested.Length -gt 70) { "$($suggested.Substring(0, 70))…" } else { $suggested }
	$Source = Read-AgentAnswer $(if ($suggested) { "Source of the issue (Enter: $shown)" } else { 'Source of the issue: a job number, a link, or a folder' })
	if (-not $Source) { $Source = $suggested }
	if (-not $Source) { throw 'Give the source of the issue: a job number, a link in quotes, or a folder. For an issue without them, give -Name and -Text with the request.' }
}
$issueSource = Resolve-IssueSource $Source $workspace
if ($Name -and $issueSource.Kind -in 'Job', 'EdiProd', 'Folder') { throw '-Name names a new issue without a job number: the folder of a job is its number.' }
if ($issueSource.Kind -eq 'Request' -and -not $Text) { throw 'Give the source of the issue: a job number, a link, or a folder. For an issue without them, give -Name and -Text with the request.' }
$configPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ConfigFile)
$tabColors = Read-TabColorSettings $configPath

$panes = $null
$panesStarted = $false
try {
	# ---- The job and the folder ----
	# Only an ediProd link or key needs GetContext before the search: the context gives the number of its job.
	$folder = if ($issueSource.Kind -eq 'Folder') { $issueSource.Value }
	$job = if ($issueSource.Kind -eq 'Job') { [pscustomobject]@{ Number = $issueSource.Value } }
	$context = $null
	if ($issueSource.Kind -eq 'EdiProd') {
		if ($NoContext) { throw '-NoContext needs the job number: Issue reads the job of an ediProd link with GetContext.' }
		$context = Save-JobContext $issueSource.Value
		if (-not $context.Number) { throw "Issue could not read the job of $($issueSource.Value): give its number, such as CS01234567." }
		$job = [pscustomobject]@{ Number = $context.Number; Key = $context.Key; Title = $context.Title; Link = $context.Link }
	}
	if (-not $folder) { $folder = Select-IssueFolder (Find-IssueFolders $workspace (Get-SourceKeys $issueSource $job) $job.Number) }
	$state = if ($folder -and (Test-Path -LiteralPath (Join-Path $folder $stateName) -PathType Leaf)) { [IO.File]::ReadAllText((Join-Path $folder $stateName)) | ConvertFrom-Json -AsHashtable }
	# The job of an issue that continues: of its state, or the name of its folder, such as of a folder without .issue.json.
	if (-not $job.Number -and $state.source.job) { $job = [pscustomobject]@{ Number = [string]$state.source.job; Key = $state.source.jobKey; Title = $state.source.jobTitle; Link = $state.source.jobLink } }
	if (-not $job.Number -and $folder -and (Split-Path $folder -Leaf) -match '^(?:WI|CS|PRJ)\d+\z') { $job = [pscustomobject]@{ Number = (Split-Path $folder -Leaf).ToUpperInvariant() } }
	if ($job.Number -and -not $context -and -not $NoContext) {
		$context = Save-JobContext $job.Number
		if ($context) { $job = [pscustomobject]@{ Number = $job.Number; Key = $context.Key; Title = $context.Title; Link = $context.Link } }
	}
	$isNew = -not $folder
	if ($isNew) {
		$folderName = if ($job.Number) {
			if (Test-Path -LiteralPath (Join-Path $workspace $job.Number)) { throw "$(Join-Path $workspace $job.Number) exists, but it is not a folder." }
			$job.Number
		} else {
			Read-IssueName $workspace $Name
		}
		$folder = Join-Path $workspace $folderName
	}
	$folderName = Split-Path $folder -Leaf
	$history = -not $isNew -and @(Get-ChildItem -LiteralPath $folder -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne $stateName }).Count -gt 0
	$title = "$folderName $dash $(if ($triageTask) { 'Triage' } else { 'Issue' })"
	$displayName = if ($job.Title -and $folderName -eq $job.Number) { "$folderName $dash $($job.Title)" } else { $folderName }
	Write-Host "Issue: $displayName in $folder$(if ($isNew) { ' (new)' })" -ForegroundColor DarkGray

	# ---- The sessions ----
	$exchange = if ($isNew) { @{} } else { Get-ExchangeSessions $folder }
	$claudeId = $null
	$codexId = $null
	if ($Fresh) {
		Write-AgentNotice 'The agents start new sessions: you gave -Fresh. They read the files of the folder.'
	} elseif (-not $isNew) {
		$claudeId = Select-AgentSession 'Claude' @($state.sessions.Claude, $exchange['Claude']) $workspace
		$codexId = Select-AgentSession 'Codex' @($state.sessions.Codex, $exchange['Codex']) $workspace
		$open = @(Get-OpenAgentSessions @($claudeId, $codexId))
		if ($open.Count) { throw "Other panes run the sessions of this issue ($($open -join ', ')): close them, or continue there." }
	}
	$claudeContinues = [bool]$claudeId
	$codexContinues = [bool]$codexId
	if (-not $claudeId) { $claudeId = [guid]::NewGuid().ToString() }

	# ---- The request ----
	# A triage after another work on the issue: the sessions that continue get the request of the triage too.
	$triageNews = $triageTask -and @($state.starts | Where-Object { $_ })[-1].triage -ne $triageTask.Key
	$request = if ($PSBoundParameters.ContainsKey('Text')) { $Text.Trim() } else {
		Read-AgentAnswer $(if (($claudeContinues -or $codexContinues -or $history) -and -not $triageNews) { 'New information for the agents (Enter: they continue)' } elseif ($triageTask) { 'What must the agents do (Enter: the triage)' } else { 'What must the agents do (Enter: investigate the issue)' })
	}

	# ---- The task of an incident ----
	# After the questions, so that a stop before the panes does not change ediProd.
	$incidentTask = Start-IncidentTask $job $context $triageTask

	# ---- The panes ----
	$claudeCommand = if ($claudeContinues) { @('claude', '--chrome', '--resume', $claudeId) } else { @('claude', '--chrome', '--session-id', $claudeId, '-n', $title) }
	$sourceLink = if ($state.source.kind -eq 'Link') { [string]$state.source.value } elseif ($issueSource.Kind -eq 'Link') { $issueSource.Value }
	# A triage has the lines Triage and Action of its buttons (Common\TriagePane.ps1).
	$rows = 4 + [int][bool]$job.Link + [int][bool]$sourceLink + [int][bool]$incidentTask + 3 + $(if ($triageTask) { 2 } else { 0 })
	# The rows of the tab before its division: a pane of FinishTriage needs some of them under the top pane.
	$tabRows = try { $Host.UI.RawUI.WindowSize.Height } catch { 0 }
	$panes = Split-AgentTab -Terminal $terminal -Title $title -Directory $workspace -CodexCommand (@('codex', '-C', $workspace) + $codexAgentOptions) -CodexResume (@('resume', '-C', $workspace) + $codexAgentOptions) -ClaudeCommand $claudeCommand -Rows $rows -TabColor $tabColors.Issue -Program 'Issue' -Waiting 'the sessions of the issue'
	$codexSession = if ($codexContinues) {
		[pscustomobject]@{ id = $codexId; forked = $false; error = $null }
	} else {
		New-AgentCodexSession $workspace $title
	}
	if ($codexSession.error) { Write-AgentNotice "Issue: $($codexSession.error)" }

	# ---- The state ----
	$null = New-Item -ItemType Directory -Force $folder
	$now = Get-AgentNow
	# The first source stays: a later start can come from another form of it, such as a link to a reply of the thread.
	$sourceState = if ($state.source.kind) {
		[ordered]@{ kind = $state.source.kind; value = $state.source.value }
	} elseif ($issueSource.Kind -eq 'Folder') {
		[ordered]@{ kind = $(if ($job.Number) { 'Job' } else { 'Folder' }); value = $(if ($job.Number) { $job.Number }) }
	} else {
		[ordered]@{ kind = $issueSource.Kind; value = $(if ($issueSource.Kind -eq 'Request') { $request } else { $issueSource.Value }) }
	}
	$sourceState.job = $job.Number
	$sourceState.jobKey = $job.Key
	$sourceState.jobTitle = $job.Title
	$sourceState.jobLink = $job.Link
	$newState = [ordered]@{
		schemaVersion = 1
		name = $folderName
		createdAt = $(if ($state.createdAt) { $state.createdAt } else { $now })
		source = $sourceState
		sessions = [ordered]@{ Claude = $claudeId; Codex = $codexSession.id }
		starts = @(@($state.starts | Where-Object { $_ }) + [ordered]@{
			at = $now
			claude = $(if ($claudeContinues) { 'resume' } else { 'new' })
			codex = $(if ($codexContinues) { 'resume' } elseif ($codexSession.id) { 'new' } else { 'unnamed' })
			request = $request
			triage = $(if ($triageTask) { $triageTask.Key })
		})
	}
	Write-AgentFile (Join-Path $folder $stateName) (ConvertTo-Json -InputObject $newState -Depth 8)

	# ---- The prompts ----
	$files = Get-ExchangeFiles $folder
	$contextNote = if ($job.Number) {
		if ($context) { "Контекст задачи сохранён: $(Format-Code $context.Folder) (skill $(Format-Code 'ediprod-wi-context'))." } else { "Контекст задачи не сохранён: сохрани его командой $(Format-Code "GetContext $($job.Number)") (skill $(Format-Code 'ediprod-wi-context'))." }
	}
	$sourceText = if ($job.Number) {
		"задача ediProd $($job.Number)$(if ($job.Title) { " «$($job.Title)»" })$(if ($job.Link) { ": $($job.Link)" })"
	} elseif ($sourceLink) {
		"ссылка $sourceLink"
	} elseif ($sourceState.kind -eq 'Request' -and $sourceState.value) {
		"мой запрос, без номера и ссылки: «$($sourceState.value)»"
	} else {
		"см. $(Format-Code (Join-Path $folder 'issue.md'))"
	}
	$common = @{
		NAME = $displayName
		ROOT = $workspace
		FOLDER = $folder
		SOURCE = $sourceText
		CONTEXT = $contextNote
		TASK = $incidentTask.Prompt
		HISTORY =$(if ($history) { "По issue уже шла работа, но памяти о ней у тебя нет. Начни с $(Format-Code 'issue.md') и других файлов папки: что сделано, что выяснено, какие сообщения отправлены." })
	}
	$sessionText = @{
		Claude = Format-Code $claudeId
		Codex = $(if ($codexSession.id) { Format-Code $codexSession.id } else { 'ID — в заголовке его файла обмена' })
	}
	$prompts = @{}
	foreach ($agent in 'Claude', 'Codex') {
		$peer = if ($agent -eq 'Claude') { 'Codex' } else { 'Claude' }
		$continues = if ($agent -eq 'Claude') { $claudeContinues } else { $codexContinues }
		$peerContinues = if ($agent -eq 'Claude') { $codexContinues } else { $claudeContinues }
		# The request of an issue without a source is its source already. A session that continues gets only the news.
		$requestText = if ($issueSource.Kind -eq 'Request') { $null } elseif ($request) { $request } elseif ($continues -and -not $triageNews) { $null } elseif ($triageTask) { 'проведи триаж инцидента и подготовь его итог.' } elseif ($history) { 'продолжи работу по issue и доведи её до итога.' } else { 'разберись в issue: найди причину или ответ и предложи, что сделать.' }
		$own = @{
			PEER = $peer
			TRIAGE = $(if ($triageTask) { Format-TriagePrompt $triageTask $agent $folder })
			REQUEST = $requestText
			COMM_SELF = Format-Code $files[$agent]
			COMM_PEER = Format-Code $files[$peer]
			SESSION = $sessionText[$agent]
			PEER_SESSION = $sessionText[$peer]
			PEER_NEW = $(if ($continues -and -not $peerContinues) { "У $peer новая сессия: привяжи её в своём файле обмена ($(Format-Code 'PeerSession')) по протоколу." })
			ESCALATION = $(if ($job.Number -match '^CS\d+\z') {
				$note = Format-Code (Join-Path $folder 'escalation.md')
				$guide = "раздел «Incident escalation» в $(Format-Code (Join-Path $workspace 'AGENTS.md'))"
				$who = if ($agent -eq 'Codex') { "Заметку пиши в $note и сразу покажи мне, Claude её проверяет." } else { "Заметку пишет Codex в $note, ты её проверяешь." }
				"Если итог показывает дефект, который нужно исправить отдельной работой, сразу предложите мне эскалацию инцидента в дефект вместе с заметкой для эскалации: причина эскалации и примерное решение. $who Эскалирую я и дам номер нового WI одному из вас. Кто его получил, тот уточняет название WI, пишет описание, разбивает работу на workflow и говорит мне, какие связи создать: номер WI — моё «да» на эти изменения в нём. Второй проверяет. Подробно: $guide."
			})
			ISSUE_NEW = $(if ($isNew -or -not (Test-Path -LiteralPath (Join-Path $folder 'issue.md') -PathType Leaf)) {
				if ($agent -eq 'Codex') { "$(Format-Code 'issue.md') в папке ещё нет: создай его первым, по разделу «Issue file» в AGENTS.md. Claude его не создаёт." } else { "$(Format-Code 'issue.md') в папке ещё нет: его создаёт Codex. Ты дополняешь его новыми источниками и связанными задачами." }
			})
		}
		$prompts[$agent] = New-IssuePrompt $agent $continues $common $own
	}
	Start-AgentPanes $panes $prompts['Claude'] $prompts['Codex'] $codexSession
	$panesStarted = $true
	$lines = @(
		[ordered]@{ label = 'Issue'; links = @(); note = $displayName; warn = $false }
		if ($job.Link) { [ordered]@{ label = 'ediProd'; links = @($job.Link); note = $null; warn = $false } }
		if ($incidentTask) {
			$taskLine = [ordered]@{ label = 'Task'; links = @(if ($triageTask) { $triageTask.Url }); note = $incidentTask.Pane; warn = $incidentTask.Warn }
			# The top pane shows the note of a triage task before its link, which has a short caption: the full address
			# would push the note out of a narrow pane. The rows without a console (Show-AgentPaneLines) take the links and
			# the note.
			if ($triageTask) { $taskLine.parts = @(@{ Text = $incidentTask.Pane; Style = $(if ($incidentTask.Warn) { '33' }) }, @{ Text = '  ' }, @{ Text = 'task'; Url = $triageTask.Url; Style = '94;4' }) }
			$taskLine
		}
		if ($sourceLink) { [ordered]@{ label = 'Source'; links = @($sourceLink); note = $null; warn = $false } }
		[ordered]@{ label = 'Folder'; links = @(); note = $folder; warn = $false }
		[ordered]@{ label = 'Claude'; links = @(); note = "$claudeId$(if ($claudeContinues) { ' (continues)' })"; warn = $false }
		[ordered]@{ label = 'Codex'; links = @(); note = $(if ($codexSession.id) { "$($codexSession.id)$(if ($codexContinues) { ' (continues)' })" } else { 'a session without a name' }); warn = [bool]$codexSession.error }
	)
} finally {
	if ($panes -and -not $panesStarted) { Stop-AgentPanes $panes 'Issue' }
}

Write-Host 'Issue: the agents work in the panes below.' -ForegroundColor DarkGray
# The line State of the top pane tells whether each agent works or waits for you, with the State of its exchange file.
# rboard shows the state on the cards of the job of the issue, when its source is an ediProd job, and of the triage task
# (Common\RunState.ps1).
$watch = New-AgentPaneWatch -ClaudeSession $claudeId -CodexSession $codexSession.id -Exchange $files -Command 'Issue' -Job $(if ($job.Number -match '^(?:WI|CS|PRJ)\d+\z') { $job.Number }) -Task $(if ($triageTask) { $triageTask.Key }) -Title $title -Folder $folder
# A triage: the lines Triage and Action with the buttons of FinishTriage.
$triagePane = if ($triageTask) { New-TriagePane -Folder $folder -Task $triageTask.Key -ConfigFile $configPath -Terminal $terminal -Title $title -TabColor $tabColors.Issue -TabRows $tabRows -PaneRows $rows }
if (-not (Wait-AgentPaneLinks $lines 'Issue' $watch $triagePane)) { Show-AgentPaneLines $lines }
exit 0
