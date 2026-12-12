# FinishTriage.ps1: the check of the result of a triage, the plan (-WhatIf) and its failures, Finish (the notes and the
# completion of the triage task with 35 minutes, and with -CloseInvestigation the note and the completion of the
# investigation task with 14 minutes, after a claim of a task without an assignee), a run again without a second change,
# a task of another staff member, a containment barrier, a run again with two investigation tasks, Ask (a Question task
# before the triage task, in the group of that sequence or moved there, with the questions in its notes; a run again,
# also after a failed move, with or without its record, and after the answers; a new result after the answers; another
# open Question task; a closed triage task), an action that does not match the outcome, a result of another task, and a
# question without a console. A scratch copy of the scripts: a wrapper script with the barrier replaces ediProd with a
# fake in a JSON file, which gives the notes back in another form of the same HTML, as ediProd does, and records the
# changes in its log.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'FinishTriage'
$null = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
$world = Join-Path $root 'world.json'
$env:TRIAGE_TEST_WORLD = $world
$config = Join-Path $root 'ediProd.toml'
Set-Content -LiteralPath $config -Value 'staff = "AEM"' -Encoding utf8

$wrapper = Join-Path $root 'wrapper.ps1'
(". '$testBarrier'`n" + @'
function global:Read-TestWorld { [IO.File]::ReadAllText($env:TRIAGE_TEST_WORLD) | ConvertFrom-Json -AsHashtable }
function global:Save-TestWorld { param($World) [IO.File]::WriteAllText($env:TRIAGE_TEST_WORLD, (ConvertTo-Json -InputObject $World -Depth 8)) }
function global:Add-TestLog { param($World, [string]$Line) $World.log = @(@($World.log) + $Line) }
function global:ConvertTo-TestRecord { param($Task) [pscustomobject]@{ P9_PK = $Task.key; P9_Sequence = $Task.sequence; P9_Type = $Task.type; P9_Status = $Task.status; P9_Description = $Task.description; P9_GS_NKAssignedStaffMember = $Task.assignee; P9_FH_ProcessHeader = 'b1a6c5a1-0000-4000-8000-000000000001'; P9_ParentID = 'job-1' } }
# The fake ediProd: the tasks of one workflow with their notes, the claim, the completion, the creation of a task, and
# its move into a sequence group. ediProd keeps the notes as RTF, and gives them back in another form of the same HTML:
# the fake gives <br> for <br />, a line break between the tags, and &#39; for '.
function global:ConvertTo-TestStoredNotes { param([string]$Html) ($Html -replace '<br />', '<br>' -replace '><', ">`r`n<") -replace "'", '&#39;' }
function global:Open-TestSession { param([string]$Command, [switch]$NoLogin) [pscustomobject]@{ Test = $true } }
function global:Close-TestSession { param($Session) }
function global:Get-TestTask { param($Session, [string]$TaskId) $task = (Read-TestWorld).tasks[$TaskId]; if ($task) { ConvertTo-TestRecord $task } }
function global:Get-TestWorkflowTasks { param($Session, [string]$WorkflowId) @((Read-TestWorld).tasks.Values | Sort-Object { [int]$_.sequence }, { $_.order } | ForEach-Object { ConvertTo-TestRecord $_ }) }
function global:Read-TestNotes { param($Session, [string]$TaskId, [string]$NotFound, [string]$Command) ConvertTo-TestStoredNotes ([string](Read-TestWorld).tasks[$TaskId].notes) }
function global:Find-TestStaffId { param($Session, [string]$Code) if ($Code -eq 'NOP') { throw "ediProd has no staff member $Code." }; "staff-$Code" }
function global:Invoke-TestTaskAction {
	param($Session, [string]$TaskId, [string]$Action)
	$world = Read-TestWorld
	if ($Action -eq 'claim') { $world.tasks[$TaskId].assignee = 'AEM' }
	Add-TestLog $world "$Action $TaskId"
	Save-TestWorld $world
}
function global:Invoke-TestGlow {
	param($Session, [string]$Method, [string]$Path, [string]$Body, [string]$What)
	$world = Read-TestWorld
	if ($Method -eq 'GET' -and $Path -match '/tasks/([^/]+)/notes$') { return [pscustomobject]@{ hash = "h-$($Matches[1])-$(@($world.log).Count)"; content = (ConvertTo-TestStoredNotes ([string]$world.tasks[$Matches[1]].notes)) } }
	if ($Method -eq 'GET' -and $Path -match '/complete/pre-check$') { return [pscustomobject]@{ isContainmentBarrierAnswerRequired = ($Path -match "/tasks/$([regex]::Escape("$env:TRIAGE_TEST_BARRIER"))/complete/pre-check$" -and [bool]$env:TRIAGE_TEST_BARRIER) } }
	throw "fake ediProd: unknown request $Method $Path"
}
function global:Invoke-TestPaveChange {
	param($Session, [string]$Path, [object]$Body, [string]$What, [string]$Method = 'POST')
	$world = Read-TestWorld
	$result = $null
	if ($Path -match '/tasks/([^/]+)/notes$') {
		$world.tasks[$Matches[1]].notes = $Body.NewNotes
		Add-TestLog $world "notes $($Matches[1])"
	} elseif ($Path -match '/tasks/([^/]+)/complete$') {
		if ($env:TRIAGE_TEST_COMPLETE_FAIL -eq $Matches[1]) { throw "ediProd did not $What (HTTP 422): test refusal." }
		if (-not $world.tasks[$Matches[1]].assignee) { throw "ediProd did not $What (HTTP 422): the task has no assignee." }
		$world.tasks[$Matches[1]].status = 'CLS'
		Add-TestLog $world "complete $($Matches[1]) $($Body.ActualDurationInMinutes)"
	} elseif ($Path -eq '/cw1api/pave/tasks') {
		$key = [guid]::NewGuid().ToString()
		$group = if ($Body.TargetTaskGroupId) { $world.tasks[$Body.TargetTaskGroupId].sequence } else { 1 + [int](@($world.tasks.Values | ForEach-Object { [int]$_.sequence }) | Measure-Object -Maximum).Maximum }
		$world.tasks[$key] = @{ key = $key; sequence = $group; type = $Body.Type; description = $Body.Description; status = 'ASN'; assignee = ($Body.StaffId -replace '^staff-'); notes = $Body.Notes; order = 99; estimate = $Body.LowEstimate }
		Add-TestLog $world "create $($Body.Type) $($Body.LowEstimate) $($Body.StaffId) group=$($Body.TargetTaskGroupId)"
		$result = [pscustomobject]@{ newTaskId = $key }
	} elseif ($Path -match '/groups/(\d+)/tasks/([^/]+)$') {
		if ($env:TRIAGE_TEST_MOVE_FAIL) { throw "ediProd did not $What (HTTP 422): test refusal." }
		$world.tasks[$Matches[2]].sequence = [int]$Matches[1]
		Add-TestLog $world "move $($Matches[2]) $($Matches[1])"
	} else {
		throw "fake ediProd: unknown change $Path"
	}
	Save-TestWorld $world
	$result
}
Set-Alias Open-PaveTaskSession Open-TestSession -Scope Global
Set-Alias Close-GlowSession Close-TestSession -Scope Global
Set-Alias Get-PaveReviewTask Get-TestTask -Scope Global
Set-Alias Get-PaveWorkflowTasks Get-TestWorkflowTasks -Scope Global
Set-Alias Read-PaveTaskNotes Read-TestNotes -Scope Global
Set-Alias Find-PaveStaffId Find-TestStaffId -Scope Global
Set-Alias Invoke-PaveTaskAction Invoke-TestTaskAction -Scope Global
Set-Alias Invoke-Glow Invoke-TestGlow -Scope Global
Set-Alias Invoke-PaveChange Invoke-TestPaveChange -Scope Global
$script = Join-Path (Split-Path $env:TRIAGE_TEST_WORLD) 'scripts\FinishTriage.ps1'
& $script @args
exit $LASTEXITCODE
'@) | Set-Content -LiteralPath $wrapper -Encoding utf8

$tri = 'ef7a4ac5-7ee4-4507-911d-9ba1dd00ee7d'
$inv = 'a938f690-a85b-4aaa-af5e-877768604f30'
$sh0 = '5d1e6f0a-2b3c-4d5e-8f90-a1b2c3d4e5f6'
$inv2 = '7b2c9d40-3e1f-4a5b-9c6d-8e7f60a1b2c3'
$folder = Join-Path $root 'Issues\CS02529248'
$null = New-Item -ItemType Directory -Force $folder
$notes = "## Triage`n`nThe SCOM alert came from a **stuck queue** of the customer's ``EDI`` service.`n`n- Impact: none for customers.`n- Key: ``<Queue id=`"7`">``.`n- Next: none.`n`n``````text`nERROR one`nERROR two`n```````n`n``````json`n{`"a`": 1}`n``````"
# With pandoc, a code block keeps its line breaks as <br />, and has no spans of a highlight, which ediProd drops; the
# simple conversion gives a paragraph for each line.
$pandoc = Get-Command pandoc -CommandType Application -ErrorAction SilentlyContinue
function Write-Result {
	param([string]$Outcome = 'done', [object]$Close = $false, [string]$Staff, [string]$Task = $tri, [string]$Text = $notes, [string]$Summary = 'Очередь EDI застряла, влияния нет.')
	$data = [ordered]@{ task = $Task; outcome = $Outcome; summary = $Summary }
	if ($null -ne $Close) { $data.closeInvestigation = $Close }
	if ($Staff) { $data.staff = $Staff }
	Set-Content -LiteralPath (Join-Path $folder 'triage.json') -Value (ConvertTo-Json $data) -Encoding utf8
	Set-Content -LiteralPath (Join-Path $folder 'triage.md') -Value $Text -Encoding utf8
}
function Reset-World {
	param([string]$TriageStatus = 'WRK', [string]$TriageAssignee = 'AEM', [string]$InvestigationStatus = 'OPN', [string]$InvestigationAssignee, [switch]$NoInvestigation, [string]$SecondInvestigationStatus, [switch]$Group, [string]$QuestionNotes)
	$tasks = @{ $tri = @{ key = $tri; sequence = 5; type = 'TRI'; description = 'Triage'; status = $TriageStatus; assignee = $TriageAssignee; notes = '<p>Earlier note</p>'; order = 1 } }
	if (-not $NoInvestigation) { $tasks[$inv] = @{ key = $inv; sequence = 10; type = 'INV'; description = 'Support Investigation'; status = $InvestigationStatus; assignee = $InvestigationAssignee; notes = ''; order = 2 } }
	if ($SecondInvestigationStatus) { $tasks[$inv2] = @{ key = $inv2; sequence = 20; type = 'INV'; description = 'Second Investigation'; status = $SecondInvestigationStatus; assignee = $null; notes = ''; order = 5 } }
	if ($Group) { $tasks[$sh0] = @{ key = $sh0; sequence = 4; type = 'SH0'; description = 'Handover'; status = 'CLS'; assignee = 'XYZ'; notes = ''; order = 3 } }
	if ($null -ne $QuestionNotes -and $PSBoundParameters.ContainsKey('QuestionNotes')) { $tasks['9c4e2b1d-1111-4222-8333-944455556666'] = @{ key = '9c4e2b1d-1111-4222-8333-944455556666'; sequence = 4; type = 'QUE'; description = 'Question'; status = 'ASN'; assignee = 'ABC'; notes = $QuestionNotes; order = 4 } }
	Set-Content -LiteralPath $world -Value (ConvertTo-Json -Depth 8 @{ tasks = $tasks; log = @() }) -Encoding utf8
	Remove-Item -LiteralPath (Join-Path $folder '.triage') -Recurse -Force -ErrorAction SilentlyContinue
}
function Get-World { [IO.File]::ReadAllText($world) | ConvertFrom-Json -AsHashtable }
function Get-Log { @((Get-World).log) }
function Get-Records { $file = Join-Path $folder '.triage\Finish.json'; if (Test-Path -LiteralPath $file) { @([IO.File]::ReadAllText($file) | ConvertFrom-Json) } else { @() } }
function Invoke-Finish { param([object[]]$Arguments) Invoke-TestScript $wrapper (@($folder) + $Arguments + @('-ConfigFile', $config)) }

# ---- The check ----

Reset-World
Write-Result
$r = Invoke-Finish @('-Check')
Assert-Test 'check: a good result' ($r.Code -eq 0 -and $r.Text -match 'The result of the triage is good: done') $r.Text
Write-Result -Outcome 'questions' -Close $true
$r = Invoke-Finish @('-Check')
Assert-Test 'check: questions without staff and with closeInvestigation' ($r.Code -eq 1 -and $r.Text -match 'outcome questions needs staff' -and $r.Text -match 'closeInvestigation is for the outcome done') $r.Text
Write-Result -Text ''
$r = Invoke-Finish @('-Check')
Assert-Test 'check: an empty triage.md' ($r.Code -eq 1 -and $r.Text -match 'triage\.md is missing or empty') $r.Text
Remove-Item -LiteralPath (Join-Path $folder 'triage.json')
$r = Invoke-Finish @('-Check')
Assert-Test 'check: no triage.json' ($r.Code -eq 1 -and $r.Text -match 'triage\.json is missing') $r.Text
Write-Result -Task $inv
$r = Invoke-Finish @('-Task', $tri, '-WhatIf')
Assert-Test 'a result of another task is a problem' ($r.Code -eq 1 -and $r.Text -match "task is $inv, not the triage task $tri" -and -not @(Get-Log).Count) $r.Text

# ---- Finish ----

Reset-World
Write-Result -Close $true
$r = Invoke-Finish @('-Task', $tri, '-CloseInvestigation', '-WhatIf')
Assert-Test 'finish: the plan changes nothing and leaves no record' ($r.Code -eq 0 -and -not @(Get-Log).Count -and -not @(Get-Records).Count -and $r.Text -match 'Add the result \(triage\.md, \d+ lines\) to the notes of the triage task 5 Triage' -and $r.Text -match 'Assign the investigation task 10 Support Investigation \(OPN\) to you' -and $r.Text -match 'complete it with 14 minutes' -and $r.Text -match 'Complete the triage task with 35 minutes') $r.Text
$r = Invoke-Finish @('-Task', $tri, '-CloseInvestigation')
Assert-Test 'finish: no question without a console' ($r.Code -eq 1 -and $r.Text -match 'Nobody can answer the question with redirected input' -and -not @(Get-Log).Count) $r.Text
$r = Invoke-Finish @('-Task', $tri, '-CloseInvestigation', '-Yes')
$state = Get-World
$log = @(Get-Log)
Assert-Test 'finish: the notes, the investigation task, then the triage task' ($r.Code -eq 0 -and ($log -join ' | ') -eq "notes $tri | claim $inv | notes $inv | complete $inv 14 | complete $tri 35") "$($r.Text)`n$($log -join ' | ')"
Assert-Test 'finish: the notes of the triage task keep the earlier note and get the result as HTML' ($state.tasks[$tri].notes.StartsWith('<p>Earlier note</p>') -and $state.tasks[$tri].notes -match '<strong>stuck queue</strong>' -and $state.tasks[$tri].notes -match '<li>Impact: none for customers.</li>' -and $state.tasks[$tri].notes -match '&lt;Queue id=(&quot;|")7(&quot;|")&gt;' -and $state.tasks[$tri].notes -match $(if ($pandoc) { '<pre><code>ERROR one<br />ERROR two</code></pre><pre><code>\{&quot;a&quot;: 1\}</code></pre>' } else { '<p>ERROR one</p><p>ERROR two</p>' }) -and $state.tasks[$tri].notes -notmatch '<span|href="#') $state.tasks[$tri].notes
Assert-Test 'finish: the investigation task has the link of the triage task' ($state.tasks[$inv].notes -match "ProcessTaskForJob/$tri" -and $state.tasks[$inv].notes -match 'not necessary') $state.tasks[$inv].notes
$records = @(Get-Records)
Assert-Test 'finish: the record, after the record of the refusal without a console' ($records.Count -eq 2 -and $records[0].code -eq 1 -and $records[1].action -eq 'finish' -and $records[1].code -eq 0 -and $records[1].task -eq $tri -and $records[1].investigation -eq $inv -and $records[1].hash -match '^[0-9a-f]{16}$') (ConvertTo-Json $records)
$r = Invoke-Finish @('-Task', $tri, '-CloseInvestigation', '-Yes')
Assert-Test 'finish again: no second change' ($r.Code -eq 0 -and @(Get-Log).Count -eq $log.Count -and $r.Text -match 'have the result already' -and $r.Text -match 'investigation task 10 Support Investigation \(AEM, CLS\) is completed already' -and $r.Text -match 'triage task is completed already') $r.Text

Reset-World
Write-Result
$r = Invoke-Finish @('-Yes')
Assert-Test 'finish without -CloseInvestigation: the investigation task stays, the task comes from the result' ($r.Code -eq 0 -and (@(Get-Log) -join ' | ') -eq "notes $tri | complete $tri 35" -and (Get-World).tasks[$inv].status -eq 'OPN') "$($r.Text)`n$(@(Get-Log) -join ' | ')"

Reset-World -InvestigationAssignee 'XYZ' -InvestigationStatus 'ASN'
$r = Invoke-Finish @('-CloseInvestigation', '-Yes')
$records = @(Get-Records)
Assert-Test 'finish: a task of another staff member stops the plan, with a record' ($r.Code -eq 1 -and $r.Text -match 'has the assignee XYZ: FinishTriage does not complete a task of another staff member' -and -not @(Get-Log).Count -and $records.Count -eq 1 -and $records[0].code -eq 1 -and $records[0].stage -eq 'plan') $r.Text

# No investigation task to complete is no problem: Finish does the rest, and its record names no investigation task.
Reset-World -NoInvestigation
$r = Invoke-Finish @('-CloseInvestigation', '-Yes')
$records = @(Get-Records)
Assert-Test 'finish: no investigation task after the triage task' ($r.Code -eq 0 -and $r.Text -match 'has no investigation task \(INV\) after the triage task: FinishTriage completes no investigation task' -and (@(Get-Log) -join ' | ') -eq "notes $tri | complete $tri 35" -and $records.Count -eq 1 -and $records[0].code -eq 0 -and -not $records[0].investigation) "$($r.Text)`n$(@(Get-Log) -join ' | ')"

# The same for a cancelled investigation task and a completed triage task, as after an escalation of the incident to a
# work item: only the notes of the triage task change.
Reset-World -TriageStatus 'CLS' -InvestigationStatus 'CAN'
$r = Invoke-Finish @('-CloseInvestigation', '-Yes')
Assert-Test 'finish: a cancelled investigation task and a completed triage task' ($r.Code -eq 0 -and $r.Text -match 'investigation task 10 Support Investigation \(CAN\) is cancelled: FinishTriage completes no investigation task' -and $r.Text -match 'triage task is completed already' -and (@(Get-Log) -join ' | ') -eq "notes $tri" -and (Get-World).tasks[$inv].status -eq 'CAN') "$($r.Text)`n$(@(Get-Log) -join ' | ')"

Reset-World -TriageAssignee ''
$env:TRIAGE_TEST_COMPLETE_FAIL = $tri
$r = Invoke-Finish @('-Yes')
$env:TRIAGE_TEST_COMPLETE_FAIL = ''
$records = @(Get-Records)
Assert-Test 'finish: a failure records the stage' ($r.Code -eq 1 -and (@(Get-Log) -join ' | ') -eq "notes $tri | claim $tri" -and $records[-1].code -eq 1 -and $records[-1].stage -eq 'complete' -and $records[-1].error -match 'test refusal') "$($r.Text)`n$(@(Get-Log) -join ' | ')"
$r = Invoke-Finish @('-Yes')
Assert-Test 'finish after the failure: only the completion' ($r.Code -eq 0 -and (@(Get-Log) -join ' | ') -eq "notes $tri | claim $tri | complete $tri 35") "$($r.Text)`n$(@(Get-Log) -join ' | ')"

$r = Invoke-Finish @('-Action', 'Ask', '-WhatIf')
Assert-Test 'an action that does not match the outcome' ($r.Code -eq 1 -and $r.Text -match 'The result has the outcome done: -Action Finish') $r.Text

# ---- Ask ----

Reset-World -Group
Write-Result -Outcome 'questions' -Close $null -Staff 'abc' -Text "- Which queue did you restart?`n- When did the alert stop?"
$r = Invoke-Finish @('-CloseInvestigation', '-WhatIf')
Assert-Test 'ask: -CloseInvestigation goes only with Finish' ($r.Code -eq 1 -and $r.Text -match '-CloseInvestigation goes with -Action Finish') $r.Text
$r = Invoke-Finish @('-WhatIf')
Assert-Test 'ask: the plan' ($r.Code -eq 0 -and -not @(Get-Log).Count -and $r.Text -match 'Create the Question task: QUE Question, 15 minutes, for ABC, in the sequence 4, with 4 Handover \(XYZ, CLS\)' -and $r.Text -match 'waits for it and stays open') $r.Text
$r = Invoke-Finish @('-Yes')
$state = Get-World
$question = @($state.tasks.Values | Where-Object { $_.type -eq 'QUE' })[0]
Assert-Test 'ask: a Question task in the group before the triage task' ($r.Code -eq 0 -and (@(Get-Log) -join ' | ') -eq "create QUE 15 staff-ABC group=$sh0" -and $question.sequence -eq 4 -and $question.assignee -eq 'ABC' -and $state.tasks[$tri].status -eq 'WRK') "$($r.Text)`n$(@(Get-Log) -join ' | ')"
Assert-Test 'ask: the questions and the link of the triage task in its notes' ($question.notes -match "ProcessTaskForJob/$tri" -and $question.notes -match 'Which queue did you restart\?' -and $question.notes -match '<li>') $question.notes
$records = @(Get-Records)
Assert-Test 'ask: the record' ($records.Count -eq 1 -and $records[0].action -eq 'ask' -and $records[0].question -eq $question.key) (ConvertTo-Json $records)
$r = Invoke-Finish @('-Yes')
Assert-Test 'ask again: the Question task has the questions already' ($r.Code -eq 0 -and @(Get-Log).Count -eq 1 -and $r.Text -match 'has these questions already: no change') $r.Text

Reset-World
$r = Invoke-Finish @('-Yes')
$question = @((Get-World).tasks.Values | Where-Object { $_.type -eq 'QUE' })[0]
Assert-Test 'ask: without a group of that sequence, the task moves there' ($r.Code -eq 0 -and (@(Get-Log) -join ' | ') -eq "create QUE 15 staff-ABC group= | move $($question.key) 4" -and $question.sequence -eq 4) "$($r.Text)`n$(@(Get-Log) -join ' | ')"

Reset-World -QuestionNotes '<p>Other questions</p>'
$r = Invoke-Finish @('-Yes')
Assert-Test 'ask: another open Question task stops the plan' ($r.Code -eq 1 -and $r.Text -match 'has the open Question task 4 Question \(ABC, ASN\) already' -and -not @(Get-Log).Count) $r.Text


# ---- Runs again ----

# Two investigation tasks after the triage task: a run again finds the first one completed, and leaves the second one.
Reset-World -SecondInvestigationStatus 'OPN'
Write-Result -Close $true
$r = Invoke-Finish @('-CloseInvestigation', '-Yes')
$first = @(Get-Log) -join ' | '
$r = Invoke-Finish @('-CloseInvestigation', '-Yes')
Assert-Test 'finish again with two investigation tasks: the second one stays' ($r.Code -eq 0 -and $first -eq "notes $tri | claim $inv | notes $inv | complete $inv 14 | complete $tri 35" -and (@(Get-Log) -join ' | ') -eq $first -and (Get-World).tasks[$inv2].status -eq 'OPN') "$($r.Text)`n$(@(Get-Log) -join ' | ')"

# A task that needs an answer about a containment barrier: the plan stops before a change.
Reset-World
$env:TRIAGE_TEST_BARRIER = $tri
$r = Invoke-Finish @('-Yes')
$env:TRIAGE_TEST_BARRIER = ''
Assert-Test 'finish: a containment barrier stops the plan' ($r.Code -eq 1 -and $r.Text -match 'needs an answer about a containment barrier' -and -not @(Get-Log).Count) $r.Text

# Ask: ediProd refuses the move after the creation; a run again moves the same Question task.
Reset-World
Write-Result -Outcome 'questions' -Close $null -Staff 'abc' -Text '- Which queue did you restart?'
$env:TRIAGE_TEST_MOVE_FAIL = '1'
$r = Invoke-Finish @('-Yes')
$env:TRIAGE_TEST_MOVE_FAIL = ''
$question = @((Get-World).tasks.Values | Where-Object { $_.type -eq 'QUE' })
$records = @(Get-Records)
$failed = $r.Code -eq 1 -and $question.Count -eq 1 -and $question[0].sequence -eq 11 -and $records[-1].stage -eq 'question' -and $records[-1].question -eq $question[0].key
$r = Invoke-Finish @('-Yes')
$question = @((Get-World).tasks.Values | Where-Object { $_.type -eq 'QUE' })
Assert-Test 'ask after a failed move: the same Question task moves' ($failed -and $r.Code -eq 0 -and $question.Count -eq 1 -and $question[0].sequence -eq 4 -and $r.Text -match 'Move the Question task 11 Question \(ABC, ASN\) with these questions to the sequence 4' -and (@(Get-Log) -join ' | ') -eq "create QUE 15 staff-ABC group= | move $($question[0].key) 4") "$($r.Text)`n$(@(Get-Log) -join ' | ')"

# Ask: the move fails, and Finish.json has no record of the Question task, such as after a lost answer of the creation:
# a run again finds the open task by its questions, and moves it.
Reset-World
Write-Result -Outcome 'questions' -Close $null -Staff 'abc' -Text "- Which queue did the customer's job use?"
$env:TRIAGE_TEST_MOVE_FAIL = '1'
$r = Invoke-Finish @('-Yes')
$env:TRIAGE_TEST_MOVE_FAIL = ''
Remove-Item -LiteralPath (Join-Path $folder '.triage\Finish.json')
$r = Invoke-Finish @('-Yes')
$question = @((Get-World).tasks.Values | Where-Object { $_.type -eq 'QUE' })
Assert-Test 'ask without a record: the open Question task with these questions moves' ($r.Code -eq 0 -and $question.Count -eq 1 -and $question[0].sequence -eq 4 -and (@(Get-Log) -join ' | ') -eq "create QUE 15 staff-ABC group= | move $($question[0].key) 4") "$($r.Text)`n$(@(Get-Log) -join ' | ')"

# Ask: the staff member completed the Question task before the agents wrote the result again: no second task.
$state = Get-World
$state.tasks[$question[0].key].status = 'CLS'
Set-Content -LiteralPath $world -Value (ConvertTo-Json -Depth 8 $state) -Encoding utf8
$count = @(Get-Log).Count
$r = Invoke-Finish @('-Yes')
Assert-Test 'ask again after the answers: no second Question task' ($r.Code -eq 0 -and @(Get-Log).Count -eq $count -and $r.Text -match 'has these questions already: no change') "$($r.Text)`n$(@(Get-Log) -join ' | ')"
# A new result after the answers asks its questions again, also when the completed task has them in its notes.
Write-Result -Outcome 'questions' -Close $null -Staff 'abc' -Text "- Which queue did the customer's job use?" -Summary 'Очередь не ответила на первый вопрос.'
$r = Invoke-Finish @('-Yes')
$question = @((Get-World).tasks.Values | Where-Object { $_.type -eq 'QUE' })
Assert-Test 'ask with a new result after the answers: a new Question task' ($r.Code -eq 0 -and $question.Count -eq 2 -and @(Get-Log)[-1] -match '^create QUE 15 staff-ABC group=[0-9a-f-]{36}$') "$($r.Text)`n$(@(Get-Log) -join ' | ')"
# The same questions for another staff member: the open Question task of ABC is not the task of this result, and is a
# problem in its sequence.
Write-Result -Outcome 'questions' -Close $null -Staff 'xyz' -Text "- Which queue did the customer's job use?" -Summary 'Очередь не ответила на первый вопрос.'
$count = @(Get-Log).Count
$r = Invoke-Finish @('-Yes')
Assert-Test 'ask the same questions of another staff member: the open Question task stops the plan' ($r.Code -eq 1 -and $r.Text -match 'has the open Question task .*\(ABC, ' -and @(Get-Log).Count -eq $count) "$($r.Text)`n$(@(Get-Log) -join ' | ')"

# Ask before a closed triage task: the plan stops.
Reset-World -TriageStatus 'CLS'
$r = Invoke-Finish @('-Yes')
Assert-Test 'ask: a closed triage task stops the plan' ($r.Code -eq 1 -and $r.Text -match 'The triage task 5 Triage \(AEM, CLS\) is not open' -and -not @(Get-Log).Count) $r.Text

Complete-Test
