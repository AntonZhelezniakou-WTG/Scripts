<#
.SYNOPSIS
Takes an ediProd task at the start of the work: a task without an assignee goes to you, into work (WRK) when you have no
other task in work, or else with the status SUS.

.DESCRIPTION
TakeTask prepares an ediProd task, such as a review, for your work. When the task has no assignee, TakeTask assigns the
task to you, the user of the edi sign-in. When you have no other task in work (WRK), TakeTask then starts the task: it is
your work now. When you have a task in work, the new task gets the status SUS (Suspended), and your task in work stays
in work. A capability of the task is not an assignee. Your task that did not start (ASN) also goes into work when you
have no other task in work: you are the staff code of "staff" in ~\ediProd.toml. TakeTask does not change another task
that has an assignee, such as your suspended task or a task of another staff member, or a closed (CLS) or cancelled
(CAN) task.

Run TakeTask when the work on a task starts: AspectReview, Impl, and Investigate run it for their task. When TakeTask
runs again for the same task, the task has an assignee: it goes into work only when it is your task with the status ASN,
and you have no other task in work.

ediProd suspends only a task in work. When ediProd does not suspend the assigned task, TakeTask starts it (WRK) and then
suspends it. When ediProd starts a task, it suspends the task that you work on: TakeTask then resumes that task.

With -Start, the task goes into work (WRK) instead, such as the task of an incident that Issue starts: TakeTask assigns a
task without an assignee to you, and then starts it, or resumes it when it is suspended. Your task with another status
than WRK goes into work too. You are the staff code of "staff" in ~\ediProd.toml. TakeTask does not change a task in work,
a task of another assignee, or a closed or cancelled task. ediProd then suspends the task that you work on, and TakeTask
tells which task it is: it does not resume that task, because the new task is your work now.

The output is one line with the result. Errors go to stderr. After an error, the message tells which steps TakeTask did.

Exit codes:
  0    The task did not need a change, or TakeTask assigned it to you with the status SUS or in work, or with -Start put
       it into work.
  1    The argument is not valid, ediProd could not return the task, or ediProd did not do a step.
  130  Ctrl+C stopped TakeTask.

TakeTask uses the token of the edi CLI, which edi keeps encrypted in %USERPROFILE%\.glow\token-encrypted.json with the
key in the Windows Credential Manager. When ediProd does not accept the token, TakeTask tries again after 1 second, and
then starts EdiLogin once, unless you give -NoLogin.

.PARAMETER Task
The ediProd task: its key (a GUID), or its ediProd link, which contains /ProcessTaskForJob/<key>.

.PARAMETER Start
Puts the task into work (WRK) for you, also when you have another task in work. ediProd then suspends that task.

.PARAMETER NoLogin
Does not start EdiLogin when ediProd does not accept the sign-in of the edi CLI. TakeTask stops with an error instead.
Use it in scripts that must not open a browser window.

.PARAMETER WhatIf
Reads the task and tells what TakeTask would do. TakeTask then does not change ediProd.

.PARAMETER Help
Shows this help.

.EXAMPLE
TakeTask 017c2f88-6313-4407-ae28-d32f340fbed8
Assigns the task to you when it has no assignee: into work when you have no other task in work, or else with the status
SUS.

.EXAMPLE
TakeTask https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/ProcessTaskForJob/017c2f88-6313-4407-ae28-d32f340fbed8 -NoLogin -WhatIf
Tells what TakeTask would do, without a browser sign-in.

.EXAMPLE
TakeTask ef7a4ac5-7ee4-4507-911d-9ba1dd00ee7d -Start -NoLogin
Puts the task into work for you, such as the triage task of an incident.
#>

#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false, SupportsShouldProcess)]
param(
	[Parameter(Position = 0)]
	[string]$Task,
	[switch]$Start,
	[switch]$NoLogin,
	[Alias('h')]
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
# Typed in pwsh, TakeTask runs in the session of the user, whose profile can change this; it expects the default.
Set-StrictMode -Off
. (Join-Path $PSScriptRoot 'Common\common.ps1')

trap {
	# Ctrl+C stops the pipeline this way; the finally blocks have already closed the session.
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 130 }
	Write-ErrorLine ("TakeTask: $($_.Exception.Message)")
	exit 1
}

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	return
}

$tasksPath = '/odata/BufferManagement/BMWorkflowTasks'

# The status and the assignee (a staff code) of a task, or $null when ediProd has no such task.
function Get-TaskState {
	param([object]$Session, [string]$TaskId)
	$record = @(Get-PaveODataRecords $Session $tasksPath -Filter "P9_PK eq $TaskId" -Select 'P9_PK', 'P9_Status', 'P9_GS_NKAssignedStaffMember' -What 'the task') |
		Where-Object { [string]$_.P9_PK -eq $TaskId } | Select-Object -First 1
	if ($record) { [pscustomobject]@{ Status = ConvertTo-PaveText $record.P9_Status; Staff = ConvertTo-PaveText $record.P9_GS_NKAssignedStaffMember } }
}

# The keys of the other tasks in work (WRK) of a staff member. When ediProd starts a task, it suspends them.
function Get-WorkingTaskIds {
	param([object]$Session, [string]$Staff, [string]$TaskId)
	@(Get-PaveODataRecords $Session $tasksPath -Filter "P9_GS_NKAssignedStaffMember eq '$($Staff.Replace("'", "''"))' and P9_Status eq 'WRK'" -Select 'P9_PK' -Top 20 -What "the tasks in work of $Staff") |
		ForEach-Object { ([string]$_.P9_PK).ToLowerInvariant() } | Where-Object { $_ -and $_ -ne $TaskId }
}

# Your staff code: "staff" in ~\ediProd.toml, or $null.
function Get-OwnStaffCode {
	try { Read-StaffCodeSetting (Join-Path $HOME 'ediProd.toml') } catch { $null }
}

# Runs a step after the first change. A problem tells what TakeTask did before it.
function Invoke-Step {
	param([string]$Done, [scriptblock]$Step)
	try { & $Step } catch { throw "TakeTask $Done, but $($_.Exception.Message)" }
}

# A task with an assignee: your task that did not start (ASN) goes into work when you have no other task in work. You are
# "staff" of ~\ediProd.toml. Another task does not change. Returns the result line.
function Start-OwnAssignedTask {
	param([object]$Session, [string]$TaskId, [object]$State)
	$unchanged = "The task has the assignee $($State.Staff): TakeTask did not change it."
	if ($State.Status -ne 'ASN') { return $unchanged }
	$own = Get-OwnStaffCode
	if (-not $own -or $State.Staff -ne $own) { return $unchanged }
	$working = @(Get-WorkingTaskIds $Session $own $TaskId)
	if ($working.Count) { return "The task is your task (ASN), and your task $($working -join ', ') is in work: TakeTask did not change it." }
	if ($WhatIfPreference) { return "The task is your task (ASN): TakeTask would start it (WRK), because you have no task in work." }
	if (-not $PSCmdlet.ShouldProcess("your task $TaskId (status ASN)", 'Start the task: you have no other task in work')) {
		return 'TakeTask did not change the task.'
	}
	Invoke-PaveTaskAction $Session $TaskId 'start'
	$state = Invoke-Step 'started your task' { Get-TaskState $Session $TaskId }
	if ($state.Staff -ne $own -or $state.Status -ne 'WRK') {
		throw "TakeTask started your task, but now the task has the assignee $(if ($state.Staff) { $state.Staff } else { '(none)' }) and the status $($state.Status)."
	}
	'TakeTask started your task: the task is in work (WRK), because you had no other task in work.'
}

# Assigns the task to the user: into work (WRK) when the user has no other task in work, or else with the status SUS.
# Returns the result line.
function Invoke-TakeTask {
	param([object]$Session, [string]$TaskId)
	$state = Get-TaskState $Session $TaskId
	if (-not $state) { throw "ediProd has no task $TaskId." }
	if ($state.Status -in 'CLS', 'CAN') { return "The task is $(if ($state.Status -eq 'CLS') { 'closed' } else { 'cancelled' }) ($($state.Status)): TakeTask did not change it." }
	if ($state.Staff) { return Start-OwnAssignedTask $Session $TaskId $state }
	# -WhatIf gives only the result line; -Confirm asks before the change. Before the claim, only ~\ediProd.toml gives the
	# staff code of the user, whose tasks in work tell the status.
	if ($WhatIfPreference) {
		$own = Get-OwnStaffCode
		$others = if ($own) { @(Get-WorkingTaskIds $Session $own $TaskId) } else { @() }
		$plan = if (-not $own) {
			'assign it to you, into work (WRK) when you have no other task in work, or else with the status SUS'
		} elseif ($others.Count) {
			"assign it to you with the status SUS: your task $($others -join ', ') is in work"
		} else {
			'assign it to you and put it into work (WRK): you have no task in work'
		}
		return "The task has no assignee, and its status is $($state.Status): TakeTask would $plan."
	}
	if (-not $PSCmdlet.ShouldProcess("the task $TaskId (status $($state.Status), no assignee)", 'Assign the task to you, into work (WRK) when you have no other task in work, or else with the status SUS')) {
		return 'TakeTask did not change the task.'
	}

	Invoke-PaveTaskAction $Session $TaskId 'claim'
	$state = Invoke-Step 'claimed the task' { Get-TaskState $Session $TaskId }
	if (-not $state.Staff) { throw 'TakeTask claimed the task, but ediProd did not assign it.' }
	$staff = $state.Staff
	$done = "assigned the task to $staff"
	# When ediProd starts a task, it suspends the task that the assignee works on.
	$working = @(Invoke-Step $done { Get-WorkingTaskIds $Session $staff $TaskId })
	if (-not $working.Count) {
		# No other work: the task goes into work instead of the status SUS.
		if ($state.Status -ne 'WRK') {
			Invoke-Step $done { Invoke-PaveTaskAction $Session $TaskId $(if ($state.Status -eq 'SUS') { 'resume' } else { 'start' }) }
			$done = "assigned the task to $staff and started it"
		}
		$state = Invoke-Step $done { Get-TaskState $Session $TaskId }
		if ($state.Staff -ne $staff -or $state.Status -ne 'WRK') {
			throw "TakeTask $done, but now the task has the assignee $(if ($state.Staff) { $state.Staff } else { '(none)' }) and the status $($state.Status)."
		}
		return "TakeTask $done`: the task is in work (WRK), because you had no other task in work."
	}
	if ($state.Status -notin 'WRK', 'SUS') {
		# ediProd can refuse to suspend a task that is not in work. Then the task starts first.
		try { Invoke-PaveTaskAction $Session $TaskId 'suspend' } catch { Write-Verbose "ediProd did not suspend the task before its start: $($_.Exception.Message)" }
		$state = Invoke-Step $done { Get-TaskState $Session $TaskId }
	}
	$suspendedByStart = @()
	if ($state.Status -notin 'WRK', 'SUS') {
		# The start suspends the tasks in work of the assignee, which then go back into work.
		Invoke-Step $done { Invoke-PaveTaskAction $Session $TaskId 'start' }
		$done = "assigned the task to $staff and started it"
		$suspendedByStart = @($working)
		$state.Status = 'WRK'
	}
	if ($state.Status -eq 'WRK') { Invoke-Step $done { Invoke-PaveTaskAction $Session $TaskId 'suspend' } }
	$done = "assigned the task to $staff with the status SUS"
	$resumed = @(foreach ($other in $suspendedByStart) {
		$otherState = Invoke-Step $done { Get-TaskState $Session $other }
		if ($otherState.Status -eq 'SUS') {
			try { Invoke-PaveTaskAction $Session $other 'resume' } catch {
				# ediProd can answer with an error, such as HTTP 409 (a concurrency error), and still resume the task: only a task
				# that is not in work after it is a problem.
				$message = $_.Exception.Message
				$again = try { Get-TaskState $Session $other } catch { $null }
				if ($again.Status -ne 'WRK') { throw "TakeTask $done. ediProd suspended your task $other when the task started, and TakeTask could not resume it: $message" }
			}
			$other
		}
	})
	$state = Invoke-Step $done { Get-TaskState $Session $TaskId }
	if ($state.Staff -ne $staff -or $state.Status -ne 'SUS') {
		throw "TakeTask assigned the task to $staff and suspended it, but now the task has the assignee $(if ($state.Staff) { $state.Staff } else { '(none)' }) and the status $($state.Status)."
	}
	$result = "TakeTask assigned the task to $staff with the status SUS, because your task $($working -join ', ') is in work."
	if ($resumed.Count) { $result += " ediProd suspended your task $($resumed -join ', ') when the task started: TakeTask resumed it." }
	$result
}

# Puts the task into work (WRK) for the user (-Start): a task without an assignee goes to the user first, and a suspended
# task resumes. Returns the result line.
function Invoke-StartTask {
	param([object]$Session, [string]$TaskId)
	$state = Get-TaskState $Session $TaskId
	if (-not $state) { throw "ediProd has no task $TaskId." }
	if ($state.Status -in 'CLS', 'CAN') { return "The task is $(if ($state.Status -eq 'CLS') { 'closed' } else { 'cancelled' }) ($($state.Status)): TakeTask did not change it." }
	if ($state.Status -eq 'WRK') { return "The task is in work (WRK) of $(if ($state.Staff) { $state.Staff } else { 'no assignee' }): TakeTask did not change it." }
	$own = $null
	if ($state.Staff) {
		$own = Get-OwnStaffCode
		if (-not $own) { return "The task has the assignee $($state.Staff), and ~\ediProd.toml does not give your staff code (staff = ""ABC""): TakeTask did not change it." }
		if ($state.Staff -ne $own) { return "The task has the assignee $($state.Staff): TakeTask did not change it." }
	}
	$action = if ($state.Status -eq 'SUS') { 'resume' } else { 'start' }
	$change = if ($state.Staff) { "$(if ($action -eq 'resume') { 'Resume' } else { 'Start' }) your task" } else { 'Assign the task to you and start it' }
	if ($WhatIfPreference) { return "The task has $(if ($state.Staff) { "the assignee $($state.Staff)" } else { 'no assignee' }), and its status is $($state.Status): TakeTask would $($change.ToLowerInvariant())." }
	if (-not $PSCmdlet.ShouldProcess("the task $TaskId (status $($state.Status), $(if ($state.Staff) { "assignee $($state.Staff)" } else { 'no assignee' }))", $change)) {
		return 'TakeTask did not change the task.'
	}

	$done = $null
	if (-not $state.Staff) {
		Invoke-PaveTaskAction $Session $TaskId 'claim'
		$state = Invoke-Step 'claimed the task' { Get-TaskState $Session $TaskId }
		if (-not $state.Staff) { throw 'TakeTask claimed the task, but ediProd did not assign it.' }
		$done = "assigned the task to $($state.Staff)"
		$action = if ($state.Status -eq 'SUS') { 'resume' } else { 'start' }
	}
	$staff = $state.Staff
	if ($state.Status -ne 'WRK') {
		$working = if ($done) { Invoke-Step $done { Get-WorkingTaskIds $Session $staff $TaskId } } else { Get-WorkingTaskIds $Session $staff $TaskId }
		if ($done) { Invoke-Step $done { Invoke-PaveTaskAction $Session $TaskId $action } } else { Invoke-PaveTaskAction $Session $TaskId $action }
		$done = if ($done) { "$done and started it" } elseif ($action -eq 'resume') { "resumed the task of $staff" } else { "started the task of $staff" }
	} else {
		$working = @()
	}
	$state = Invoke-Step $done { Get-TaskState $Session $TaskId }
	if ($state.Staff -ne $staff -or $state.Status -ne 'WRK') {
		throw "TakeTask $done, but now the task has the assignee $(if ($state.Staff) { $state.Staff } else { '(none)' }) and the status $($state.Status)."
	}
	$suspended = @(foreach ($other in @($working)) {
		if ((Invoke-Step $done { Get-TaskState $Session $other }).Status -eq 'SUS') { $other }
	})
	$result = "TakeTask $done`: the task is in work (WRK)."
	if ($suspended.Count) { $result += " ediProd suspended your task $($suspended -join ', ') when the task started." }
	$result
}

# ---- Main ----

if (-not $Task) { throw 'Give an ediProd task: its key (a GUID) or its ediProd link. Run "TakeTask -Help" for help.' }
$value = $Task.Trim()
if ($value -match "^(?:https?://\S*?/ProcessTaskForJob/)?($paveGuidPattern)(?:[/?#]\S*)?$") {
	$taskId = $Matches[1].ToLowerInvariant()
} else {
	throw "'$Task' is not the key or the ediProd link of a task. Run ""TakeTask -Help"" for help."
}

# The changes do not run again after an ended session: the message tells what TakeTask did.
$session = Open-PaveTaskSession -Command 'TakeTask' -NoLogin:$NoLogin
try {
	if ($Start) { Invoke-StartTask $session $taskId } else { Invoke-TakeTask $session $taskId }
} finally {
	Close-GlowSession $session
}
# Typed in pwsh, TakeTask runs in the session, where $LASTEXITCODE can keep the code of an earlier command.
exit 0
