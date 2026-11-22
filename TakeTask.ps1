<#
.SYNOPSIS
Takes an ediProd task at the start of the work: a task without an assignee goes to you, with the status SUS.

.DESCRIPTION
TakeTask prepares an ediProd task, such as a review, for your work. When the task has no assignee, TakeTask assigns the
task to you, the user of the edi sign-in, and sets its status to SUS (Suspended). A capability of the task is not an
assignee. TakeTask does not change a task that has an assignee, also when you are the assignee, or a closed (CLS) or
cancelled (CAN) task.

Run TakeTask when the work on a task starts: AspectReview runs it for its task. When TakeTask runs again for the same
task, the task has an assignee, and TakeTask does not change it.

ediProd suspends only a task in work. When ediProd does not suspend the assigned task, TakeTask starts it (WRK) and then
suspends it. When ediProd starts a task, it suspends the task that you work on: TakeTask then resumes that task.

The output is one line with the result. Errors go to stderr. After an error, the message tells which steps TakeTask did.

Exit codes:
  0    The task did not need a change, or TakeTask assigned it to you with the status SUS.
  1    The argument is not valid, ediProd could not return the task, or ediProd did not do a step.
  130  Ctrl+C stopped TakeTask.

TakeTask uses the token of the edi CLI, which edi keeps encrypted in %USERPROFILE%\.glow\token-encrypted.json with the
key in the Windows Credential Manager. When ediProd does not accept the token, TakeTask tries again after 1 second, and
then starts EdiLogin once, unless you give -NoLogin.

.PARAMETER Task
The ediProd task: its key (a GUID), or its ediProd link, which contains /ProcessTaskForJob/<key>.

.PARAMETER NoLogin
Does not start EdiLogin when ediProd does not accept the sign-in of the edi CLI. TakeTask stops with an error instead.
Use it in scripts that must not open a browser window.

.PARAMETER WhatIf
Reads the task and tells what TakeTask would do. TakeTask then does not change ediProd.

.PARAMETER Help
Shows this help.

.EXAMPLE
TakeTask 017c2f88-6313-4407-ae28-d32f340fbed8
Assigns the task to you with the status SUS, when it has no assignee.

.EXAMPLE
TakeTask https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/ProcessTaskForJob/017c2f88-6313-4407-ae28-d32f340fbed8 -NoLogin -WhatIf
Tells what TakeTask would do, without a browser sign-in.
#>

#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false, SupportsShouldProcess)]
param(
	[Parameter(Position = 0)]
	[string]$Task,
	[switch]$NoLogin,
	[Alias('h')]
	[switch]$Help
)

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

# Runs a step after the first change. A problem tells what TakeTask did before it.
function Invoke-Step {
	param([string]$Done, [scriptblock]$Step)
	try { & $Step } catch { throw "TakeTask $Done, but $($_.Exception.Message)" }
}

# Assigns the task to the user and sets the status SUS. Returns the result line.
function Invoke-TakeTask {
	param([object]$Session, [string]$TaskId)
	$state = Get-TaskState $Session $TaskId
	if (-not $state) { throw "ediProd has no task $TaskId." }
	if ($state.Status -in 'CLS', 'CAN') { return "The task is $(if ($state.Status -eq 'CLS') { 'closed' } else { 'cancelled' }) ($($state.Status)): TakeTask did not change it." }
	if ($state.Staff) { return "The task has the assignee $($state.Staff): TakeTask did not change it." }
	# -WhatIf gives only the result line; -Confirm asks before the change.
	if ($WhatIfPreference) { return "The task has no assignee, and its status is $($state.Status): TakeTask would assign it to you with the status SUS." }
	if (-not $PSCmdlet.ShouldProcess("the task $TaskId (status $($state.Status), no assignee)", 'Assign the task to you with the status SUS')) {
		return 'TakeTask did not change the task.'
	}

	Invoke-PaveTaskAction $Session $TaskId 'claim'
	$state = Invoke-Step 'claimed the task' { Get-TaskState $Session $TaskId }
	if (-not $state.Staff) { throw 'TakeTask claimed the task, but ediProd did not assign it.' }
	$staff = $state.Staff
	$done = "assigned the task to $staff"
	if ($state.Status -notin 'WRK', 'SUS') {
		# ediProd can refuse to suspend a task that is not in work. Then the task starts first.
		try { Invoke-PaveTaskAction $Session $TaskId 'suspend' } catch { Write-Verbose "ediProd did not suspend the task before its start: $($_.Exception.Message)" }
		$state = Invoke-Step $done { Get-TaskState $Session $TaskId }
	}
	$suspendedByStart = @()
	if ($state.Status -notin 'WRK', 'SUS') {
		# When ediProd starts a task, it suspends the task that the assignee works on, which then goes back into work.
		$working = Invoke-Step $done {
			@(Get-PaveODataRecords $Session $tasksPath -Filter "P9_GS_NKAssignedStaffMember eq '$($staff.Replace("'", "''"))' and P9_Status eq 'WRK'" -Select 'P9_PK' -Top 20 -What "the tasks in work of $staff") |
				ForEach-Object { ([string]$_.P9_PK).ToLowerInvariant() } | Where-Object { $_ -and $_ -ne $TaskId }
		}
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
				throw "TakeTask $done. ediProd suspended your task $other when the task started, and TakeTask could not resume it: $($_.Exception.Message)"
			}
			$other
		}
	})
	$state = Invoke-Step $done { Get-TaskState $Session $TaskId }
	if ($state.Staff -ne $staff -or $state.Status -ne 'SUS') {
		throw "TakeTask assigned the task to $staff and suspended it, but now the task has the assignee $(if ($state.Staff) { $state.Staff } else { '(none)' }) and the status $($state.Status)."
	}
	$result = "TakeTask assigned the task to $staff with the status SUS."
	if ($resumed.Count) { $result += " ediProd suspended your task $($resumed -join ', ') when the task started: TakeTask resumed it." }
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
	Invoke-TakeTask $session $taskId
} finally {
	Close-GlowSession $session
}
# Typed in pwsh, TakeTask runs in the session, where $LASTEXITCODE can keep the code of an earlier command.
exit 0
