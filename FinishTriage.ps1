<#
.SYNOPSIS
Puts the result of a triage into the notes of its triage task (TRI) and completes it, or asks its questions in a Question
task (QUE) before it.

.DESCRIPTION
Issue -Task starts the work of Codex and Claude on a triage task of an incident. When they agree on the result, Codex
writes triage.md, the text for ediProd in English, and triage.json (Common\TriageResult.ps1 gives the form) in the folder
of the issue, and Claude checks both. The top pane of Issue shows the result and starts FinishTriage with the action of a
key or a click. FinishTriage shows the plan, and does it after Enter; from the top pane (-Auto), by itself after 5
seconds, unless you press Esc in its pane. A failure in the plan stops it before a change. One FinishTriage at a time
runs for an issue (.triage\Finish.lock).

The actions (the default follows the outcome of the result):
  Finish  For the outcome done: adds the text of triage.md to the notes of the triage task, and completes it with the
          actual duration of 35 minutes. With -CloseInvestigation, it also completes the investigation task (INV), the
          first INV task after the triage task in its workflow that is not cancelled, with 14 minutes, after a note with
          the link of the triage task: the result answers the incident fully. Without such a task, such as after an
          escalation of the incident to a work item, the plan tells it, and Finish does the rest.
  Ask     For the outcome questions: creates a Question task (QUE, "Question", 15 minutes) for the staff member of the
          result, in the sequence of the triage task minus 1, with the questions of triage.md in its notes. When other
          tasks have that sequence, the new task joins their group. The triage task waits for it and stays open: after the
          answers, the agents continue the triage and write the result again.

ediProd completes only a task with an assignee: FinishTriage assigns a task without an assignee to you first, and stops
at a task of another staff member ("staff" in -ConfigFile tells who you are), or at a task whose completion needs an
answer about a containment barrier. A completed task is not completed again, and notes that have the same text already
do not change. The Question task of an earlier run for the same result (in Finish.json) stays, also a completed one, and
so does an open Question task with these questions; such an open task in another sequence, such as after a failed move,
moves before the triage task. Thus FinishTriage can run again after a problem. Ask needs an open triage task.

FinishTriage records what it did in .triage\Finish.json in the folder of the issue, also after an error once it holds
the lock. A plan of -WhatIf, and an error before the lock, such as a problem of the result, leave no record.

-Check checks the result, for the agent that writes it: the exit code is 0 for a good result.

Exit codes:
  0    The action is done, the plan is shown (-WhatIf), the result is good (-Check), or you answered no or canceled.
  1    The result has a problem, or a step failed. The message tells what changed.
  130  Ctrl+C stopped FinishTriage.
With -Pause, the exit code is 0 after the key (see -Pause): Finish.json has the result.

.PARAMETER Folder
The folder of the issue, with triage.json and triage.md.

.PARAMETER Task
The triage task: its key (a GUID) or its ediProd link. Default: task of triage.json. The top pane gives the task of its
Issue: a result of another task is a problem.

.PARAMETER Action
Finish or Ask. Default: Finish for the outcome done, Ask for questions.

.PARAMETER CloseInvestigation
With Finish: completes the investigation task after the triage task too. A workflow without such a task is no problem.

.PARAMETER Check
Only checks the result.

.PARAMETER Yes
Does the plan without a question. With redirected input, such as in the shell of an agent, FinishTriage needs it: an
agent gives it after the user confirms the plan of -WhatIf.

.PARAMETER NoLogin
Does not start EdiLogin when ediProd does not accept the sign-in of the edi CLI.

.PARAMETER Auto
Does the plan by itself after -StartDelay seconds, without a question: the top pane gives it with a button. During the
wait, Esc (or N) cancels the action before a change, also when it came while the plan was built, and Enter starts it at
once. Esc of the top pane cancels it too (-CancelToken). A run without a console stops: an agent gives -Yes after the
user confirms the plan of -WhatIf.

.PARAMETER CancelToken
With -Auto: the token of this start, which the top pane writes into .triage\Finish.cancel when you press Esc there.
.triage\Finish.start gets the token and the end of the time of a cancel (started, canceled, or ended), which the top pane
shows.

.PARAMETER StartDelay
With -Auto: the seconds of the wait before the action, 0 to 60. Default: 5.

.PARAMETER Pause
Waits for a key at the end, also after an error, but not after the answer no or a cancel: the top pane runs
FinishTriage in a pane of the tab (or in a new tab), which stays open with the result until the key, and closes then.
With -Pause, the exit code is 0 after the key: Windows Terminal keeps a pane open after another exit code, and
Finish.json has the result. Finish.lock ends with the action, before the wait: the top pane shows the result at once.
FinishTriage holds .triage\Finish.pane.lock from its start to its end: meanwhile the top pane grays its buttons, and
starts no other action, which would divide this pane. Ctrl+C still ends FinishTriage at once with exit code 130: then
close the pane yourself, in Rex with a key.

.PARAMETER ConfigFile
The settings file with your staff code (staff). Default: ~\ediProd.toml.

.PARAMETER WhatIf
Shows the plan, and changes nothing in ediProd.

.PARAMETER Help
Shows this help.

.EXAMPLE
FinishTriage 'C:\git\WiseTechGlobal\.Issues\CS02529248' -Check
Checks triage.json and triage.md of the issue.

.EXAMPLE
FinishTriage 'C:\git\WiseTechGlobal\.Issues\CS02529248' -CloseInvestigation -WhatIf
Shows the plan of a result done: the notes and the completion of the triage task, and the completion of the
investigation task.
#>
#Requires -Version 7.5
[CmdletBinding(SupportsShouldProcess)]
param(
	[Parameter(Position = 0)][string]$Folder,
	[string]$Task,
	[ValidateSet('Finish', 'Ask')][string]$Action,
	[switch]$CloseInvestigation,
	[switch]$Check,
	[switch]$Yes,
	[switch]$NoLogin,
	[switch]$Pause,
	[switch]$Auto,
	[ValidateRange(0, 60)][int]$StartDelay = 5,
	[string]$CancelToken,
	[string]$ConfigFile = [IO.Path]::Combine($HOME, 'ediProd.toml'),
	[Alias('h')]
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
if ($Help -or -not $Folder) {
	Get-Help -Name $PSCommandPath -Detailed
	exit $(if ($Help) { 0 } else { 1 })
}
. (Join-Path $PSScriptRoot 'Common\common.ps1')
. (Join-Path $PSScriptRoot 'Common\TriageResult.ps1')

# The actual durations of the triage task and of the investigation task, and the estimate of a Question task, as of
# AddQuestionTask.
$triageMinutes = 35
$investigationMinutes = 14
$questionMinutes = 15
$questionType = 'QUE'
$questionDescription = 'Question'
$openStatuses = 'OPN', 'ASN', 'WRK', 'SUS'
$recordOnError = $null
$lock = $null
$paneLock = $null
$session = $null
$runFolder = $null

# Ends FinishTriage with the exit code, as Exit-Finish of FinishAnswers: with -Pause, the pane stays open with the
# result until a key, and then ends with exit code 0. Close: no wait, such as after the answer no, when nothing changed.
function Exit-Finish {
	param([int]$Code, [switch]$Close)
	Set-FinishStartState 'ended' -IfOpen
	if ($session) { try { Close-GlowSession $session } catch { }; $script:session = $null }
	if ($Pause) {
		if ($lock) { $lock.Dispose(); $script:lock = $null }
		if (-not $Close) {
			Write-Host ''
			Write-Host 'Press a key to close.' -ForegroundColor DarkGray
			# The keys of before, such as the Enter after the answer y, do not close it: also a key that comes a moment late.
			Start-Sleep -Milliseconds 500
			try { while ([Console]::KeyAvailable) { $null = [Console]::ReadKey($true) } } catch { }
			try { $null = [Console]::ReadKey($true) } catch { }
		}
		if ($paneLock) { $paneLock.Dispose(); $script:paneLock = $null }
		exit 0
	}
	if ($lock) { $lock.Dispose(); $script:lock = $null }
	exit $Code
}

trap {
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException] -or $_.Exception -is [System.OperationCanceledException]) { exit 130 }
	Write-Host "FinishTriage: $($_.Exception.Message)" -ForegroundColor Red
	if ($recordOnError) { try { $recordOnError.code = 1; $recordOnError.error = $_.Exception.Message; Add-FinishRecord $recordOnError } catch { } }
	Exit-Finish 1
}

# ---- Helpers ----

# The entries of Finish.json in the folder .triage.
function Read-FinishRecords {
	$file = Join-Path $runFolder 'Finish.json'
	if (-not (Test-Path -LiteralPath $file)) { return @() }
	@(try { [IO.File]::ReadAllText($file) | ConvertFrom-Json -DateKind String } catch { @() }) | Where-Object { $_ }
}

# Adds an entry to Finish.json in the folder .triage.
function Add-FinishRecord {
	param([hashtable]$Entry)
	$Entry.at = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
	Write-AgentFile (Join-Path $runFolder 'Finish.json') (ConvertTo-Json -InputObject @(@(Read-FinishRecords) + [pscustomobject]$Entry) -Depth 8)
}

# Tells the top pane that the time of a cancel of this start (-Auto, -CancelToken) ended before the wait: the end of the
# script (ended). IfOpen: only when no state of this start is there yet.
function Set-FinishStartState {
	param([string]$State, [switch]$IfOpen)
	if (-not $Auto -or -not $CancelToken -or -not $runFolder) { return }
	$path = Join-Path $runFolder $reviewStartName
	if ($IfOpen -and $(try { [IO.File]::ReadAllText($path).StartsWith("$CancelToken ") } catch { $false })) { return }
	try { [IO.File]::WriteAllText($path, "$CancelToken $State") } catch { }
}

# Asks before an action that changes ediProd, as Confirm-FinishPlan of FinishAnswers; with -Auto, it waits.
function Confirm-FinishPlan {
	if ($Yes) { return $true }
	if ([Console]::IsInputRedirected) { throw 'Nobody can answer the question with redirected input: show the plan (-WhatIf) to the user, and give -Yes after the user confirms it.' }
	# A button of the top pane: the plan starts by itself, and Esc in this pane or in the top pane (Finish.cancel with the
	# token of this start) cancels it before a change, also an Esc that came while the plan was built: so the keys stay.
	if ($Auto) { return Wait-AgentStart $StartDelay 'FinishTriage' -CancelFile (Join-Path $runFolder $reviewCancelName) -CancelToken $CancelToken -StateFile (Join-Path $runFolder $reviewStartName) }
	Start-Sleep -Milliseconds 500
	try { while ([Console]::KeyAvailable) { $null = [Console]::ReadKey($true) } } catch { }
	Read-AgentYesNo 'Run it?' $true
}

# Opens a lock file of the folder .triage for this run alone, with a short retry: the top pane opens the lock files for
# a moment every 2 seconds (Test-ReviewFinishRuns). Throws when another process holds the file longer.
function Open-FinishLock {
	param([string]$Name)
	$path = Join-Path $runFolder $Name
	for ($try = 1; ; $try++) {
		try { return [IO.File]::Open($path, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None) } catch [System.IO.IOException] {
			if ($try -ge 6) { throw }
			Start-Sleep -Milliseconds 200
		}
	}
}

# The link of a task in ediProd.
function Get-TaskLink {
	param([string]$TaskId)
	"$paveLinkBase/ProcessTaskForJob/$($TaskId)?lang=en-gb"
}

# Whether the completion of a task needs an answer about a containment barrier, which FinishTriage cannot give. A
# problem of the check does not stop the plan, as in FinishPatchback: the completion tells it.
function Test-TaskBarrier {
	param([string]$TaskId)
	try { [bool](Get-PaveTaskCompletionCheck $session $TaskId).isContainmentBarrierAnswerRequired } catch [System.UnauthorizedAccessException] { throw } catch { $false }
}

# What the completion of a task needs: Claim, when it has no assignee, or a Problem, when it has another assignee, when
# you have no staff code, or when it needs an answer about a containment barrier. A completed task needs nothing.
function Test-TaskCompletion {
	param([object]$Record, [string]$Staff)
	$assignee = ConvertTo-PaveText $Record.P9_GS_NKAssignedStaffMember
	$problem = if ($Record.P9_Status -eq 'CAN') {
		"The task $(Format-PaveTask $Record) is cancelled: it cannot be completed."
	} elseif ($Record.P9_Status -ne 'CLS' -and $Record.P9_Status -notin $openStatuses) {
		"The task $(Format-PaveTask $Record) has the status $($Record.P9_Status): it cannot be completed."
	} elseif ($Record.P9_Status -ne 'CLS' -and $assignee -and -not $Staff) {
		"$ConfigFile has no staff code: FinishTriage cannot tell whether the task $(Format-PaveTask $Record) is yours. Write it as: staff = ""ABC"""
	} elseif ($Record.P9_Status -ne 'CLS' -and $assignee -and $assignee -ne $Staff) {
		"The task $(Format-PaveTask $Record) has the assignee $($assignee): FinishTriage does not complete a task of another staff member."
	} elseif ($Record.P9_Status -ne 'CLS' -and (Test-TaskBarrier ([string]$Record.P9_PK))) {
		"The task $(Format-PaveTask $Record) needs an answer about a containment barrier: complete it in ediProd."
	}
	[pscustomobject]@{ Done = $Record.P9_Status -eq 'CLS'; Claim = $Record.P9_Status -ne 'CLS' -and -not $assignee; Problem = $problem }
}

# Whether the notes of a task have the HTML already, also in another form (ConvertTo-PaveNotesText).
function Test-TaskNotes {
	param([string]$TaskId, [string]$Html)
	$current = Read-PaveTaskNotes $session $TaskId "ediProd has no task $TaskId." 'FinishTriage'
	(ConvertTo-PaveNotesText $current).Contains((ConvertTo-PaveNotesText $Html))
}

# Moves a Question task into the sequence $sequence, before the triage task, with the tasks of the workflow now: ediProd
# refuses a move with old neighbours.
function Move-QuestionTask {
	param([string]$TaskId)
	$current = @(Get-PaveWorkflowTasks $session $triage.P9_FH_ProcessHeader)
	$item = $current | Where-Object { [string]$_.P9_PK -eq $TaskId } | Select-Object -First 1
	if (-not $item) { throw "The Question task $(Get-TaskLink $TaskId) is not in the workflow of the triage task." }
	Move-PaveTaskToGroup $session $current $item $sequence
}

# Completes a task with the minutes, after a claim when it has no assignee (Test-TaskCompletion).
function Complete-TriageTask {
	param([object]$Record, [object]$Completion, [int]$Minutes)
	if ($Completion.Done) { return }
	if ($Completion.Claim) { Invoke-PaveTaskAction $session ([string]$Record.P9_PK) 'claim' }
	Complete-PaveTask $session ([string]$Record.P9_PK) $Minutes
	Write-Host "The task $(Format-PaveTask $Record -OmitStatus) is completed with $Minutes minutes." -ForegroundColor Green
}

# ---- Main ----

$Folder = (Resolve-Path -LiteralPath $Folder).ProviderPath.TrimEnd('\', '/')
$runFolder = Get-TriageRunFolder $Folder
# New-Item would make no folder with -WhatIf.
$null = [IO.Directory]::CreateDirectory($runFolder)
# The pane of the top pane is open (-Pause): the top pane starts no other action until the end (Exit-Finish).
if ($Pause) { $paneLock = try { Open-FinishLock $reviewPaneLockName } catch { $null } }
$taskKey = if ($Task) { ConvertTo-PaveTaskKey $Task }
if ($Task -and -not $taskKey) { throw "'$Task' is not the key or the ediProd link of a task." }
$result = Read-TriageResult $Folder $taskKey
if (-not $result.Exists) { throw "$($result.Path) is missing: Codex writes it when the agents agree on the result." }
if ($result.Problems.Count) {
	Write-Host "The result of the triage has $($result.Problems.Count) problem$(if ($result.Problems.Count -ne 1) { 's' }):" -ForegroundColor Red
	foreach ($problem in $result.Problems) { Write-Host "  - $problem" }
	Exit-Finish 1
}
$data = $result.Data
$outcome = [string]$data.outcome
if ($Check) {
	Write-Host "The result of the triage is good: $outcome. $("$($data.summary)".Trim())" -ForegroundColor Green
	Exit-Finish 0
}
if (-not $taskKey) { $taskKey = "$($data.task)".Trim().ToLowerInvariant() }
if ($taskKey -notmatch "^$paveGuidPattern\z") { throw "task of $triageResultName is not the key of a task: '$taskKey'." }
if (-not $Action) { $Action = if ($outcome -eq 'done') { 'Finish' } else { 'Ask' } }
if ($Action -eq 'Finish' -and $outcome -ne 'done') { throw 'The result asks questions: -Action Ask asks them. Finish takes a result with the outcome done.' }
if ($Action -eq 'Ask' -and $outcome -ne 'questions') { throw 'The result has the outcome done: -Action Finish finishes the triage.' }
if ($CloseInvestigation -and $Action -ne 'Finish') { throw '-CloseInvestigation goes with -Action Finish.' }
$configPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ConfigFile)
$staff = Read-StaffCodeSetting $configPath

# One run at a time for an issue: the top pane does not start another one, and two runs do not change ediProd twice. A
# plan (-WhatIf), such as of an agent, changes nothing: it takes no lock, and leaves no record.
if (-not $WhatIfPreference) {
	try { $lock = Open-FinishLock $reviewLockName } catch { throw 'Another FinishTriage runs for this issue: wait for its end.' }
	# From here on, a failure leaves a record, which the top pane shows.
	$recordOnError = @{ action = $Action.ToLowerInvariant(); task = $taskKey; hash = $result.Hash; stage = 'plan' }
}

$html = ConvertTo-EdiHtml $result.Notes
$lines = @(($result.Notes -split '\r?\n')).Count
Write-Host "Triage: $(Split-Path $Folder -Leaf)" -ForegroundColor Cyan
Write-Host "Result: $outcome. $("$($data.summary)".Trim())"
Write-Host ''
Write-Host 'Plan:' -ForegroundColor Cyan
$session = Open-PaveTaskSession -Command 'FinishTriage' -NoLogin:$NoLogin
$triage = Get-PaveReviewTask $session $taskKey
if (-not $triage) { throw "ediProd has no task $taskKey." }
if ($triage.P9_Type -ne 'TRI') { throw "The task $(Format-PaveTask $triage) is a $($triage.P9_Type) task, not a triage task (TRI)." }
$tasks = @(Get-PaveWorkflowTasks $session $triage.P9_FH_ProcessHeader)
$problems = [System.Collections.Generic.List[string]]::new()
$triageLink = Get-TaskLink $taskKey

if ($Action -eq 'Finish') {
	$notesThere = Test-TaskNotes $taskKey $html
	Write-Host "  - $(if ($notesThere) { 'The notes of the triage task have the result already.' } else { "Add the result ($triageNotesName, $lines line$(if ($lines -ne 1) { 's' })) to the notes of the triage task $(Format-PaveTask $triage)." })"
	$investigation = $null
	$investigationCompletion = $null
	$investigationNote = $null
	if ($CloseInvestigation) {
		# The next investigation task, also a completed one: a run again finds it completed, and leaves a later one.
		$later = @($tasks | Where-Object { $_.P9_Type -eq 'INV' -and [int]$_.P9_Sequence -gt [int]$triage.P9_Sequence } | Sort-Object -Stable { [int]$_.P9_Sequence })
		$investigation = @($later | Where-Object { $_.P9_Status -ne 'CAN' })[0]
		if (-not $investigation) {
			# No problem: the rest of the plan stays good. The task can be cancelled, such as after an escalation of the
			# incident to a work item, while the result of the agents still asks for its completion.
			Write-Host "  - $(if ($later.Count) { "The investigation task $(Format-PaveTask $later[0]) is cancelled" } else { 'The workflow has no investigation task (INV) after the triage task' }): FinishTriage completes no investigation task." -ForegroundColor Yellow
		} else {
			$investigationCompletion = Test-TaskCompletion $investigation $staff
			$investigationNote = "<p>The triage answered the incident fully: this investigation is not necessary. The result is in the notes of the triage task <a href=""$([Net.WebUtility]::HtmlEncode($triageLink))"">$([Net.WebUtility]::HtmlEncode((Format-PaveTask $triage -OmitStatus)))</a>.</p>"
			if ($investigationCompletion.Problem) { $problems.Add($investigationCompletion.Problem) }
			elseif ($investigationCompletion.Done) { Write-Host "  - The investigation task $(Format-PaveTask $investigation) is completed already: no change." }
			else { Write-Host "  - $(if ($investigationCompletion.Claim) { "Assign the investigation task $(Format-PaveTask $investigation) to you (it has no assignee), add" } else { "Add to the investigation task $(Format-PaveTask $investigation)" }) a note with the link of the triage task, and complete it with $investigationMinutes minutes." }
		}
	}
	$triageCompletion = Test-TaskCompletion $triage $staff
	if ($triageCompletion.Problem) { $problems.Add($triageCompletion.Problem) }
	elseif ($triageCompletion.Done) { Write-Host '  - The triage task is completed already: no change.' }
	else { Write-Host "  - $(if ($triageCompletion.Claim) { 'Assign the triage task to you (it has no assignee), and complete' } else { 'Complete' }) the triage task with $triageMinutes minutes." }
} else {
	$code = "$($data.staff)".Trim().ToUpperInvariant()
	$sequence = [int]$triage.P9_Sequence - 1
	$existing = $null
	$moveExisting = $false
	$staffId = $null
	$group = $null
	$questionNotes = "<p>Questions of the triage task <a href=""$([Net.WebUtility]::HtmlEncode($triageLink))"">$([Net.WebUtility]::HtmlEncode((Format-PaveTask $triage -OmitStatus)))</a>:</p>$html"
	if ($triage.P9_Status -notin $openStatuses) {
		$problems.Add("The triage task $(Format-PaveTask $triage) is not open: no Question task can come before it.")
	} elseif ($sequence -lt 1) {
		$problems.Add("The triage task has the sequence $($triage.P9_Sequence): no sequence comes before it.")
	} else {
		# A run again finds its Question task: the task of a record of Finish.json for this result, in any sequence and
		# status (an earlier run can fail after the creation, before the move, and the staff member can complete the task
		# before the agents write the result again), or an open task of the staff member whose notes have these questions.
		# A completed task with other questions, of which these are a part, does not count: the agents ask them again. An
		# open task of another staff member with these questions does not count either: in that sequence, it is a problem.
		$asked = @(Read-FinishRecords | Where-Object { $_.action -eq 'ask' -and $_.hash -eq $result.Hash -and $_.question } | ForEach-Object { ([string]$_.question).ToLowerInvariant() })
		$questions = @($tasks | Where-Object { $_.P9_Type -eq $questionType -and $_.P9_Status -ne 'CAN' })
		$existing = @($questions | Where-Object { ([string]$_.P9_PK).ToLowerInvariant() -in $asked })[0] ?? @($questions | Where-Object { $_.P9_Status -in $openStatuses -and (ConvertTo-PaveText $_.P9_GS_NKAssignedStaffMember) -eq $code -and (Test-TaskNotes ([string]$_.P9_PK) $html) })[0]
		$open = @($questions | Where-Object { [int]$_.P9_Sequence -eq $sequence -and $_.P9_Status -in $openStatuses })
		if ($existing -and $existing.P9_Status -in $openStatuses -and [int]$existing.P9_Sequence -ne $sequence) {
			$moveExisting = $true
			Write-Host "  - Move the Question task $(Format-PaveTask $existing) with these questions to the sequence $sequence, before the triage task. $(Get-TaskLink ([string]$existing.P9_PK))"
		} elseif ($existing) {
			Write-Host "  - The Question task $(Format-PaveTask $existing) has these questions already: no change. $(Get-TaskLink ([string]$existing.P9_PK))"
		} elseif ($open.Count) {
			$problems.Add("The workflow has the open Question task $(Format-PaveTask $open[0]) already. Add the questions to it in ediProd, or complete it first.")
		} else {
			$staffId = Find-PaveStaffId $session $code
			$group = @($tasks | Where-Object { [int]$_.P9_Sequence -eq $sequence }) | Select-Object -First 1
			Write-Host "  - Create the Question task: $questionType $questionDescription, $questionMinutes minutes, for $code, in the sequence $sequence$(if ($group) { ", with $(Format-PaveTask $group)" }), with the questions of $triageNotesName ($lines line$(if ($lines -ne 1) { 's' })) in its notes."
			Write-Host "  - The triage task $(Format-PaveTask $triage) waits for it and stays open."
		}
	}
}
foreach ($problem in $problems) { Write-Host "  - $problem" -ForegroundColor Red }
# A failed plan leaves a record, as any failure after the lock, which the top pane shows; a plan of -WhatIf none.
if ($problems.Count) { throw 'The plan failed: see above. FinishTriage changes nothing.' }
if ($WhatIfPreference) { $recordOnError = $null; Exit-Finish 0 }
if (-not (Confirm-FinishPlan)) { $recordOnError = $null; Exit-Finish 0 -Close }

# ---- The action ----

# ediProd ends a session after a time: the plan can wait long for its answer, so the action opens its own session.
try { Close-GlowSession $session } catch { }
$session = Open-PaveTaskSession -Command 'FinishTriage' -NoLogin:$NoLogin
$record = @{ action = $Action.ToLowerInvariant(); task = $taskKey; hash = $result.Hash; code = 0; stage = 'done' }
if ($Action -eq 'Finish') {
	$recordOnError.stage = 'notes'
	$added = Add-PaveTaskNotes $session $taskKey $html
	Write-Host $(if ($added) { 'The notes of the triage task have the result now.' } else { 'The notes of the triage task have the result already.' }) -ForegroundColor Green
	if ($investigation -and -not $investigationCompletion.Done) {
		$recordOnError.stage = 'investigation'
		if ($investigationCompletion.Claim) { Invoke-PaveTaskAction $session ([string]$investigation.P9_PK) 'claim'; $investigationCompletion.Claim = $false }
		$null = Add-PaveTaskNotes $session ([string]$investigation.P9_PK) $investigationNote
		Complete-TriageTask $investigation $investigationCompletion $investigationMinutes
	}
	if ($investigation) { $record.investigation = [string]$investigation.P9_PK }
	$recordOnError.stage = 'complete'
	Complete-TriageTask $triage $triageCompletion $triageMinutes
} else {
	if (-not $existing) {
		$recordOnError.stage = 'question'
		$request = [ordered]@{
			WorkflowId = [string]$triage.P9_FH_ProcessHeader
			Description = $questionDescription
			Type = $questionType
			LowEstimate = $questionMinutes
			# Factor 1: the low, standard, and high estimates are the same.
			EstimateFactor = 1
			StaffId = $staffId
			Notes = $questionNotes
			TargetTaskGroupId = $(if ($group) { [string]$group.P9_PK })
		}
		$created = Invoke-PaveChange $session '/cw1api/pave/tasks' $request 'create the Question task'
		$newId = [string]$created.newTaskId
		if (-not $newId) { throw 'ediProd did not return the key of the new task.' }
		$record.question = $newId
		$recordOnError.question = $newId
		$link = Get-TaskLink $newId
		# Without a group, ediProd puts a new task at the end of the workflow.
		if (-not $group) { Move-QuestionTask $newId }
		$final = Get-PaveReviewTask $session $newId
		if ([int]$final.P9_Sequence -ne $sequence -or $final.P9_GS_NKAssignedStaffMember -ne $code) {
			throw "FinishTriage created the Question task $link, but it has the sequence $($final.P9_Sequence) and the assignee $($final.P9_GS_NKAssignedStaffMember)."
		}
		Write-Host "FinishTriage created the Question task $(Format-PaveTask $final): $link" -ForegroundColor Green
	} else {
		$record.question = [string]$existing.P9_PK
		if ($moveExisting) {
			$recordOnError.stage = 'question'
			$recordOnError.question = $record.question
			Move-QuestionTask $record.question
			$final = Get-PaveReviewTask $session $record.question
			if ([int]$final.P9_Sequence -ne $sequence) { throw "FinishTriage moved the Question task $(Get-TaskLink $record.question), but it has the sequence $($final.P9_Sequence)." }
			Write-Host "The Question task $(Format-PaveTask $final) is in the sequence $sequence now: $(Get-TaskLink $record.question)" -ForegroundColor Green
		}
	}
}
$recordOnError = $null
Add-FinishRecord $record
Write-Host "$([char]0x2714) Done: $(if ($Action -eq 'Finish') { 'the triage is finished' } else { 'the questions are asked' })." -ForegroundColor Green
Exit-Finish 0
