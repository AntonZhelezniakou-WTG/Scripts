# GetReviewTaskPR.ps1: the sequence of the notes without -Ignore (the notes of the task, the SH0 task of the workflow,
# the specifications of a code review for information), and -Ignore (the next notes when all links of the notes are
# ignored, a link that stays, the error text, the forms of the links, a link that is not one, and a code review whose
# ignored implementation leaves only a specification in the notes: the SH0 task gives the implementation). Also the SH0
# tasks of the workflow that are not completed: they give the links with a warning, after the last completed SH0 task,
# the last in the sequence first, and a canceled task does not count.
# A scratch copy of GetReviewTaskPR.ps1 and Common. The copy loads the barrier (TestBarrier.ps1) and then stubs after
# it loads Common\common.ps1: Open-PaveTaskSession (an alias after the barrier's), Close-GlowSession, Get-PaveODataRecords,
# Get-PaveWorkflowJob, and Read-PaveTaskNotes answer from a scratch state file of the tasks (GRT_STATE).
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'GetReviewTaskPR'
$environment = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts') -Paths 'GetReviewTaskPR.ps1', 'Common'
$stubs = @'
function global:Open-TestPaveTaskSession { param([string]$Command, [switch]$NoLogin) [pscustomobject]@{ Test = $true } }
Set-Alias -Name Open-PaveTaskSession -Value Open-TestPaveTaskSession -Scope Global
function Close-GlowSession { param($Session) }
function Read-TestState { [IO.File]::ReadAllText($env:GRT_STATE) | ConvertFrom-Json -AsHashtable }
# The tasks of the state that agree with each part "<field> eq <value>" of the filter, the last completed first.
function Get-PaveODataRecords {
	param([object]$Session, [string]$Path, [string]$Filter, [string[]]$Select, [string]$OrderBy, [int]$Top, [string]$What)
	$state = Read-TestState
	$rows = foreach ($key in $state.tasks.Keys) {
		$task = $state.tasks[$key]
		[pscustomobject]@{ P9_PK = $key; P9_Type = $task.type; P9_Description = $task.title; P9_FH_ProcessHeader = $task.workflow; P9_ParentID = $state.job; P9_Status = $task.status; P9_CompletedTimeUtc = $task.completed; P9_Sequence = [int]$task.seq }
	}
	foreach ($part in ($Filter -split ' and ')) {
		if ($part -notmatch "^(\w+) (eq|ne) '?([^']+)'?$") { throw "unexpected filter $Filter" }
		$field = $Matches[1]
		$same = $Matches[2] -eq 'eq'
		$value = $Matches[3]
		$rows = @($rows | Where-Object { ([string]$_.$field -eq $value) -eq $same })
	}
	$rows = if ($OrderBy -eq 'P9_Sequence desc') { @($rows | Sort-Object P9_Sequence -Descending) } else { @($rows | Sort-Object P9_CompletedTimeUtc -Descending) }
	if ($Top) { $rows = @($rows | Select-Object -First $Top) }
	$rows
}
function Get-PaveWorkflowJob { param([object]$Session, [object]$WorkflowId, [object]$JobId) (Read-TestState).number }
function Read-PaveTaskNotes {
	param([object]$Session, [string]$TaskId, [string]$NotFound, [string]$Command)
	$task = (Read-TestState).tasks[$TaskId]
	if (-not $task) { throw $NotFound }
	[string]$task.notes
}
'@
$script = Join-Path $copy 'GetReviewTaskPR.ps1'
$source = [IO.File]::ReadAllText($script)
$line = ". (Join-Path `$PSScriptRoot 'Common\common.ps1')"
if ($source.IndexOf($line) -lt 0) { throw 'GetReviewTaskPR.ps1 has no line that loads Common\common.ps1.' }
[IO.File]::WriteAllText($script, $source.Replace($line, "$line`n. '$($testBarrier.Replace("'", "''"))'`n$stubs"))
$env:GRT_STATE = Join-Path $root 'state.json'

$task = '11111111-1111-1111-1111-111111111111'
$test = '22222222-2222-2222-2222-222222222222'
$workflow = '33333333-3333-3333-3333-333333333333'
$job = '44444444-4444-4444-4444-444444444444'
$other = 'https://github.com/WiseTechGlobal/WTG.AI.Prompts/pull/990'
$own = 'https://github.com/WiseTechGlobal/CargoWise/pull/21'
$specification = 'https://github.com/WiseTechGlobal/Customs.Specifications/pull/31'
$tested = 'https://github.com/WiseTechGlobal/CargoWise/pull/41'

# Writes the state: the task of the type with its notes, and a completed SH0 task of its workflow with the notes of
# TestNotes, or no SH0 task without them. More gives other tasks of the workflow by their keys, each with type, status,
# seq, and notes.
function Set-State {
	param([string]$Type = 'CDF', [string]$Notes, [string]$TestNotes, [hashtable]$More = @{})
	$tasks = @{ $task = @{ type = $Type; title = 'The task'; workflow = $workflow; status = 'WRK'; completed = $null; seq = 320; notes = $Notes } }
	if ($TestNotes) { $tasks[$test] = @{ type = 'SH0'; title = 'Queue for DAT Test Run'; workflow = $workflow; status = 'CLS'; completed = '2026-11-30T10:00:00Z'; seq = 300; notes = $TestNotes } }
	foreach ($key in $More.Keys) {
		$item = $More[$key]
		$tasks[$key] = @{ type = $item.type; title = 'Queue for DAT Test Run'; workflow = $workflow; status = $item.status; completed = $null; seq = $item.seq; notes = $item.notes }
	}
	[IO.File]::WriteAllText($env:GRT_STATE, (ConvertTo-Json @{ job = $job; number = 'WI01234567'; tasks = $tasks } -Depth 5))
}

# Runs the copy with -Format Json. Returns the exit code, the record, and the output.
function Invoke-GetReviewTaskPR {
	param([string[]]$Arguments = @())
	$r = Invoke-TestScript -Script $script -Arguments (@($task, '-Format', 'Json', '-NoLogin') + $Arguments)
	$json = ($r.Text -split "`n" | Where-Object { $_ -notmatch '^GetReviewTaskPR:' }) -join "`n"
	$record = try { $json | ConvertFrom-Json } catch { $null }
	[pscustomobject]@{ Code = $r.Code; Record = $record; Text = $r.Text }
}
function Get-Urls { param([object[]]$Items) @($Items | ForEach-Object { $_.url }) -join ' ' }

# Without -Ignore: the notes of the task.
Set-State -Notes "Links: $other and $own" -TestNotes "DAT: $tested"
$r = Invoke-GetReviewTaskPR
Assert-Test 'no ignore: the notes of the task' ($r.Code -eq 0 -and $r.Record.source -eq 'task' -and (Get-Urls $r.Record.pullRequests) -eq "$other $own") $r.Text

# One link ignored: the other one stays, from the notes of the task.
$r = Invoke-GetReviewTaskPR @('-Ignore', $other)
Assert-Test 'one ignored: the other stays' ($r.Code -eq 0 -and $r.Record.source -eq 'task' -and (Get-Urls $r.Record.pullRequests) -eq $own) $r.Text
Assert-Test 'one ignored: for information' ((Get-Urls $r.Record.otherPullRequests) -eq $other) $r.Text

# All links of the notes ignored, in other forms (http, www, letter case, /files, a space): the SH0 task gives them.
$r = Invoke-GetReviewTaskPR @('-Ignore', "http://www.github.com/wisetechglobal/wtg.ai.prompts/pull/990/files, $own")
Assert-Test 'all ignored: the SH0 task' ($r.Code -eq 0 -and $r.Record.source -eq 'SH0' -and $r.Record.sourceTask -eq $test -and (Get-Urls $r.Record.pullRequests) -eq $tested) $r.Text

# All links ignored and no SH0 task: the error tells that the ignored ones do not count.
Set-State -Notes "Links: $other"
$r = Invoke-GetReviewTaskPR @('-Ignore', $other)
Assert-Test 'all ignored, no SH0: the error' ($r.Code -eq 1 -and $r.Record.error -eq 'The notes of the task have no link of a pull request other than the ignored ones, and WI01234567 has no completed SH0 task.') "$($r.Record.error) :: $($r.Text)"
$r = Invoke-GetReviewTaskPR
Assert-Test 'no ignore: the link counts' ($r.Code -eq 0 -and $r.Record.error -eq $null) $r.Text
Set-State -Notes 'No links.'
$r = Invoke-GetReviewTaskPR @('-Ignore', $other)
Assert-Test 'ignored link not in the notes: the error as before' ($r.Code -eq 1 -and $r.Record.error -eq 'The notes of the task have no link of a pull request, and WI01234567 has no completed SH0 task.') "$($r.Record.error)"

# A link that is not one.
$r = Invoke-TestScript -Script $script -Arguments @($task, '-NoLogin', '-Ignore', 'see https://github.com/a/b/pull/1')
Assert-Test 'not a link: exit code 1' ($r.Code -eq 1 -and $r.Text -match "'see https://github\.com/a/b/pull/1' of -Ignore is not the link of a pull request on GitHub") $r.Text

# A code review: without -Ignore, the specification is for information.
Set-State -Type 'CBC' -Notes "Code: $other Spec: $specification" -TestNotes "DAT: $tested $specification"
$r = Invoke-GetReviewTaskPR
Assert-Test 'code review: the specification for information' ($r.Code -eq 0 -and (Get-Urls $r.Record.pullRequests) -eq $other -and (Get-Urls $r.Record.otherPullRequests) -eq $specification) $r.Text
# With its implementation ignored, the notes of the task give no implementation: the SH0 task gives it.
$r = Invoke-GetReviewTaskPR @('-Ignore', $other)
Assert-Test 'code review, implementation ignored: the SH0 task' ($r.Code -eq 0 -and $r.Record.source -eq 'SH0' -and (Get-Urls $r.Record.pullRequests) -eq $tested) $r.Text
Assert-Test 'code review, implementation ignored: the specification for information' ((Get-Urls $r.Record.otherPullRequests) -match [regex]::Escape($specification)) $r.Text
# Notes with only a specification and nothing ignored there: the specification is under review, as before.
Set-State -Type 'CBC' -Notes "Spec: $specification" -TestNotes "DAT: $tested"
$r = Invoke-GetReviewTaskPR @('-Ignore', $other)
Assert-Test 'code review, only a specification: under review' ($r.Code -eq 0 -and $r.Record.source -eq 'task' -and (Get-Urls $r.Record.pullRequests) -eq $specification) $r.Text

# An SH0 task that is not completed: the developer gave the links there, and DAT did not complete its test run.
$case = 'an SH0 task that is not completed'
$open = '55555555-5555-5555-5555-555555555555'
$later = '66666666-6666-6666-6666-666666666666'
$canceled = '77777777-7777-7777-7777-777777777777'
$queued = 'https://github.com/WiseTechGlobal/DevTools/pull/51'
$warning = 'The links come from an SH0 task (Queue for DAT Test Run) that is not completed: DAT did not complete its test run.'
Set-State -Type 'CBC' -More @{ $open = @{ type = 'SH0'; status = 'ASN'; seq = 300; notes = "<a href=""$queued"">$queued</a>" } }
$r = Invoke-GetReviewTaskPR
Assert-Test "$case`: it gives the pull request, without a completion time" ($r.Code -eq 0 -and $r.Record.source -eq 'SH0' -and $r.Record.sourceTask -eq $open -and $null -eq $r.Record.completedAt -and (Get-Urls $r.Record.pullRequests) -eq $queued -and $null -eq $r.Record.error) $r.Text
Assert-Test "$case`: the record has the warning" ($r.Record.warning -eq $warning) "$($r.Record.warning)"
# The last completed SH0 task comes first, and its links have no warning.
Set-State -Type 'CBC' -TestNotes "DAT: $tested" -More @{ $open = @{ type = 'SH0'; status = 'ASN'; seq = 340; notes = $queued } }
$r = Invoke-GetReviewTaskPR
Assert-Test "$case`: the completed SH0 task comes first, without a warning" ($r.Code -eq 0 -and $r.Record.sourceTask -eq $test -and (Get-Urls $r.Record.pullRequests) -eq $tested -and $null -eq $r.Record.warning -and $r.Record.completedAt) $r.Text
# A completed SH0 task without a link: the task that is not completed gives the links.
Set-State -Type 'CBC' -TestNotes 'DAT: no links' -More @{ $open = @{ type = 'SH0'; status = 'WRK'; seq = 340; notes = $queued } }
$r = Invoke-GetReviewTaskPR
Assert-Test "$case`: after a completed SH0 task without a link" ($r.Code -eq 0 -and $r.Record.sourceTask -eq $open -and $null -eq $r.Record.completedAt -and (Get-Urls $r.Record.pullRequests) -eq $queued -and $r.Record.warning -eq $warning) $r.Text
# Two such tasks: the last in the sequence first. A specification in its notes is for information in a code review.
Set-State -Type 'CBC' -More @{ $open = @{ type = 'SH0'; status = 'ASN'; seq = 300; notes = $own }; $later = @{ type = 'SH0'; status = 'OPN'; seq = 340; notes = "$queued $specification" } }
$r = Invoke-GetReviewTaskPR
Assert-Test "$case`: the last in the sequence first, and its specification for information" ($r.Code -eq 0 -and $r.Record.sourceTask -eq $later -and (Get-Urls $r.Record.pullRequests) -eq $queued -and (Get-Urls $r.Record.otherPullRequests) -eq $specification) $r.Text
# The links of the last one ignored: the one before it gives the links.
$r = Invoke-GetReviewTaskPR @('-Ignore', $queued)
Assert-Test "$case`: with the links of the last one ignored, the one before it" ($r.Code -eq 0 -and $r.Record.sourceTask -eq $open -and (Get-Urls $r.Record.pullRequests) -eq $own -and $r.Record.warning -eq $warning) $r.Text
# A canceled task does not count, and a task of another type does not count. The error names the tasks without a link.
Set-State -Type 'CBC' -More @{ $open = @{ type = 'SH0'; status = 'ASN'; seq = 300; notes = 'Queue the pull request in DAT.' }; $canceled = @{ type = 'SH0'; status = 'CAN'; seq = 310; notes = $queued }; $later = @{ type = 'CDF'; status = 'ASN'; seq = 260; notes = $own } }
$r = Invoke-GetReviewTaskPR
Assert-Test "$case`: a canceled task and a task of another type do not count" ($r.Code -eq 1 -and -not @($r.Record.pullRequests).Count -and $null -eq $r.Record.warning -and $r.Record.error -eq 'The notes of the task and of the SH0 task of its workflow that is not completed have no link of a pull request, and WI01234567 has no completed SH0 task.') "$($r.Record.error) :: $($r.Text)"
Set-State -Type 'CBC' -TestNotes 'DAT: no links' -More @{ $open = @{ type = 'SH0'; status = 'ASN'; seq = 340; notes = 'None.' }; $later = @{ type = 'SH0'; status = 'SUS'; seq = 360; notes = 'None.' } }
$r = Invoke-GetReviewTaskPR
# The stub reads the time of the state as a date, so the check does not compare its text.
Assert-Test "$case`: the error names the completed task and the tasks that are not completed" ($r.Code -eq 1 -and $r.Record.sourceTask -eq $test -and $r.Record.error -match "^The notes of the task, of the last completed SH0 task $test \([^)]+\), and of the 2 SH0 tasks of its workflow that are not completed have no link of a pull request\.$") "$($r.Record.error)"

Complete-Test
