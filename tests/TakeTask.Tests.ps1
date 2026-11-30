# TakeTask.ps1: -Start (a task without an assignee, your suspended task, your assigned task, the tasks that it does not
# change, no own staff code, -WhatIf, a start that ediProd refuses) and the take without -Start (the status SUS, and your
# task in work resumes; without other work, the status WRK; -WhatIf with and without a task in work; your ASN task
# into work without other work).
# A scratch copy of the scripts with the real TakeTask.ps1, which loads the barrier (TestBarrier.ps1) and then stubs of
# ediProd after it loads Common\common.ps1: Open-PaveTaskSession (an alias after the barrier's), Close-GlowSession,
# Get-PaveODataRecords, and Invoke-PaveTaskAction work on a scratch state file of the tasks (TT_STATE), which records the
# actions; Read-StaffCodeSetting gives TT_STAFF, not the staff of ~\ediProd.toml. A call to ediProd that the stubs do not
# replace stops TakeTask with an error.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'TakeTask'
$environment = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts') -Keep 'TakeTask.ps1'
$stubs = @'
function Read-TestState { [IO.File]::ReadAllText($env:TT_STATE) | ConvertFrom-Json -AsHashtable }
function Save-TestState { param($State) [IO.File]::WriteAllText($env:TT_STATE, (ConvertTo-Json $State -Depth 6)) }
function global:Open-TestPaveTaskSession { param([string]$Command, [switch]$NoLogin) [pscustomobject]@{ Test = $true } }
Set-Alias -Name Open-PaveTaskSession -Value Open-TestPaveTaskSession -Scope Global
function Close-GlowSession { param($Session) }
function Read-StaffCodeSetting { param([string]$Path) if ($env:TT_STAFF) { $env:TT_STAFF } else { $null } }
function Get-PaveODataRecords {
	param([object]$Session, [string]$Path, [string]$Filter, [string[]]$Select, [string]$OrderBy, [int]$Top, [string]$What)
	$s = Read-TestState
	if ($Filter -match '^P9_PK eq (\S+)$') {
		$t = $s.tasks[$Matches[1]]
		if ($t) { [pscustomobject]@{ P9_PK = $Matches[1]; P9_Status = $t.status; P9_GS_NKAssignedStaffMember = $t.staff } }
		return
	}
	if ($Filter -match "P9_GS_NKAssignedStaffMember eq '(\w+)' and P9_Status eq 'WRK'") {
		$code = $Matches[1]
		foreach ($k in @($s.tasks.Keys)) { if ($s.tasks[$k].staff -eq $code -and $s.tasks[$k].status -eq 'WRK') { [pscustomobject]@{ P9_PK = $k } } }
		return
	}
	throw "unexpected filter $Filter"
}
function Invoke-PaveTaskAction {
	param([object]$Session, [string]$TaskId, [string]$Action)
	$s = Read-TestState
	$s.log = @($s.log) + "$Action $TaskId"
	$t = $s.tasks[$TaskId]
	$suspendOthers = { foreach ($k in @($s.tasks.Keys)) { if ($k -ne $TaskId -and $s.tasks[$k].staff -eq $t.staff -and $s.tasks[$k].status -eq 'WRK') { $s.tasks[$k].status = 'SUS' } } }
	switch ($Action) {
		'claim' { $t.staff = 'AEM'; if ($t.status -eq 'OPN') { $t.status = 'ASN' } }
		'start' { if ($t.nostart -or $t.status -notin 'ASN', 'OPN') { Save-TestState $s; throw "ediProd did not do the action 'start' (HTTP 400): status $($t.status)" }; & $suspendOthers; $t.status = 'WRK' }
		'resume' {
			if ($t.status -ne 'SUS') { Save-TestState $s; throw "ediProd did not do the action 'resume' (HTTP 400)" }
			# As ediProd on 2026-11-30: a concurrency error after the change, or a refusal without it.
			if ($t.resume409) { & $suspendOthers; $t.status = 'WRK'; Save-TestState $s; throw "ediProd did not do the action 'resume' (HTTP 409): A concurrency error has happened." }
			if ($t.noresume) { Save-TestState $s; throw "ediProd did not do the action 'resume' (HTTP 409): A concurrency error has happened." }
			& $suspendOthers; $t.status = 'WRK'
		}
		'suspend' { if ($t.status -ne 'WRK') { Save-TestState $s; throw "ediProd did not do the action 'suspend' (HTTP 400)" }; $t.status = 'SUS' }
	}
	Save-TestState $s
}
'@
$script = Join-Path $copy 'TakeTask.ps1'
$source = [IO.File]::ReadAllText($script)
$line = ". (Join-Path `$PSScriptRoot 'Common\common.ps1')"
if ($source.IndexOf($line) -lt 0) { throw 'TakeTask.ps1 has no line that loads Common\common.ps1.' }
# With -WhatIf, $WhatIfPreference of TakeTask would make Set-Item and Set-Alias of the barrier and of the stubs only tell
# what they would do: the block runs without it, and TakeTask gets it back after.
$block = "`$testWhatIf = `$WhatIfPreference`n`$WhatIfPreference = `$false`n. '$($testBarrier.Replace("'", "''"))'`n$stubs`n`$WhatIfPreference = `$testWhatIf"
[IO.File]::WriteAllText($script, $source.Replace($line, "$line`n$block"))
$env:TT_STATE = Join-Path $root 'state.json'

function Set-Tasks { param([hashtable]$Tasks) [IO.File]::WriteAllText($env:TT_STATE, (ConvertTo-Json @{ tasks = $Tasks; log = @() } -Depth 6)) }
function Get-Tasks { [IO.File]::ReadAllText($env:TT_STATE) | ConvertFrom-Json -AsHashtable }
function Get-Actions { @((Get-Tasks).log) -join ',' }
# Runs the copy of TakeTask. Returns the exit code and the output.
function Invoke-TakeTask {
	param([string[]]$Arguments)
	Invoke-TestScript -Script $script -Arguments $Arguments
}
$a = '11111111-1111-1111-1111-111111111111'
$b = '22222222-2222-2222-2222-222222222222'
$env:TT_STAFF = 'AEM'

# A task without an assignee goes to you and into work; your other task in work is suspended and stays so.
Set-Tasks @{ $a = @{ status = 'ASN'; staff = $null }; $b = @{ status = 'WRK'; staff = 'AEM' } }
$r = Invoke-TakeTask @($a, '-Start', '-NoLogin')
$s = Get-Tasks
Assert-Test 'start: no assignee -> claimed and WRK' ($r.Code -eq 0 -and $s.tasks[$a].status -eq 'WRK' -and $s.tasks[$a].staff -eq 'AEM') $r.Text
Assert-Test 'start: the message' ($r.Text -match 'assigned the task to AEM and started it: the task is in work \(WRK\)' -and $r.Text -match "suspended your task $b") $r.Text
Assert-Test 'start: the other task stays suspended' ($s.tasks[$b].status -eq 'SUS' -and (@($s.log) -join ',') -eq "claim $a,start $a") (@($s.log) -join ',')

# Your suspended task resumes.
Set-Tasks @{ $a = @{ status = 'SUS'; staff = 'AEM' } }
$r = Invoke-TakeTask @($a, '-Start', '-NoLogin')
Assert-Test 'start: own SUS -> resume' ($r.Code -eq 0 -and (Get-Tasks).tasks[$a].status -eq 'WRK' -and (Get-Actions) -eq "resume $a" -and $r.Text -match 'resumed the task of AEM') $r.Text

# Your assigned task that did not start yet starts.
Set-Tasks @{ $a = @{ status = 'ASN'; staff = 'AEM' } }
$r = Invoke-TakeTask @($a, '-Start', '-NoLogin')
Assert-Test 'start: own ASN -> start' ($r.Code -eq 0 -and (Get-Tasks).tasks[$a].status -eq 'WRK' -and (Get-Actions) -eq "start $a" -and $r.Text -match 'started the task of AEM') $r.Text

# No change: another assignee, a task in work, a closed task, and an unknown own code.
Set-Tasks @{ $a = @{ status = 'SUS'; staff = 'XYZ' } }
$r = Invoke-TakeTask @($a, '-Start', '-NoLogin')
Assert-Test 'start: another assignee, unchanged' ($r.Code -eq 0 -and -not (Get-Actions) -and $r.Text -match 'has the assignee XYZ: TakeTask did not change it') $r.Text
Set-Tasks @{ $a = @{ status = 'WRK'; staff = 'XYZ' } }
$r = Invoke-TakeTask @($a, '-Start', '-NoLogin')
Assert-Test 'start: in work, unchanged' ($r.Code -eq 0 -and -not (Get-Actions) -and $r.Text -match 'in work \(WRK\) of XYZ') $r.Text
Set-Tasks @{ $a = @{ status = 'CLS'; staff = 'AEM' } }
$r = Invoke-TakeTask @($a, '-Start', '-NoLogin')
Assert-Test 'start: closed, unchanged' ($r.Code -eq 0 -and -not (Get-Actions) -and $r.Text -match 'closed \(CLS\)') $r.Text
$env:TT_STAFF = ''
Set-Tasks @{ $a = @{ status = 'SUS'; staff = 'AEM' } }
$r = Invoke-TakeTask @($a, '-Start', '-NoLogin')
Assert-Test 'start: no own code, unchanged' ($r.Code -eq 0 -and -not (Get-Actions) -and $r.Text -match 'does not give your staff code') $r.Text
Set-Tasks @{ $a = @{ status = 'ASN'; staff = $null } }
$r = Invoke-TakeTask @($a, '-Start', '-NoLogin')
Assert-Test 'start: no own code, no assignee -> WRK' ($r.Code -eq 0 -and (Get-Tasks).tasks[$a].status -eq 'WRK') $r.Text
$env:TT_STAFF = 'AEM'

# -WhatIf tells and does not change.
Set-Tasks @{ $a = @{ status = 'ASN'; staff = $null } }
$r = Invoke-TakeTask @($a, '-Start', '-NoLogin', '-WhatIf')
Assert-Test 'start: -WhatIf' ($r.Code -eq 0 -and -not (Get-Actions) -and $r.Text -match 'would assign the task to you and start it') $r.Text

# A start that ediProd refuses: the message tells what TakeTask did.
Set-Tasks @{ $a = @{ status = 'ASN'; staff = $null; nostart = $true } }
$r = Invoke-TakeTask @($a, '-Start', '-NoLogin')
Assert-Test 'start: refused after the claim' ($r.Code -eq 1 -and $r.Text -match "TakeTask assigned the task to AEM, but ediProd did not do the action 'start'" -and (Get-Tasks).tasks[$a].staff -eq 'AEM') $r.Text
Set-Tasks @{ $a = @{ status = 'ASN'; staff = 'AEM'; nostart = $true } }
$r = Invoke-TakeTask @($a, '-Start', '-NoLogin')
Assert-Test 'start: refused, own task' ($r.Code -eq 1 -and $r.Text -match "TakeTask: ediProd did not do the action 'start'") $r.Text

# Without -Start: the status SUS, and your task in work resumes.
Set-Tasks @{ $a = @{ status = 'ASN'; staff = $null }; $b = @{ status = 'WRK'; staff = 'AEM' } }
$r = Invoke-TakeTask @($a, '-NoLogin')
$s = Get-Tasks
Assert-Test 'take: SUS, and the other task resumes' ($r.Code -eq 0 -and $s.tasks[$a].status -eq 'SUS' -and $s.tasks[$b].status -eq 'WRK' -and $r.Text -match 'with the status SUS' -and $r.Text -match 'resumed it') "$($r.Text) :: $(@($s.log) -join ',')"
Assert-Test 'take: the message names the task in work' ($r.Text -match "because your task $b is in work") $r.Text
# A resume with an error: only a task that is not in work after it is a problem.
Set-Tasks @{ $a = @{ status = 'ASN'; staff = $null }; $b = @{ status = 'WRK'; staff = 'AEM'; resume409 = $true } }
$r = Invoke-TakeTask @($a, '-NoLogin')
$s = Get-Tasks
Assert-Test 'take: HTTP 409 on a resume that happened, no error' ($r.Code -eq 0 -and $s.tasks[$a].status -eq 'SUS' -and $s.tasks[$b].status -eq 'WRK' -and $r.Text -match 'resumed it') "$($r.Text) :: $(@($s.log) -join ',')"
Set-Tasks @{ $a = @{ status = 'ASN'; staff = $null }; $b = @{ status = 'WRK'; staff = 'AEM'; noresume = $true } }
$r = Invoke-TakeTask @($a, '-NoLogin')
Assert-Test 'take: a resume that did not happen, an error' ($r.Code -eq 1 -and $r.Text -match "could not resume it: ediProd did not do the action 'resume' \(HTTP 409\)" -and (Get-Tasks).tasks[$b].status -eq 'SUS') $r.Text
# Your task that did not start (ASN) goes into work only without other work; your suspended task and a task of another
# assignee do not change.
Set-Tasks @{ $a = @{ status = 'ASN'; staff = 'AEM' }; $b = @{ status = 'WRK'; staff = 'AEM' } }
$r = Invoke-TakeTask @($a, '-NoLogin')
Assert-Test 'take: your ASN task with other work, unchanged' ($r.Code -eq 0 -and -not (Get-Actions) -and $r.Text -match "your task $b is in work: TakeTask did not change it") $r.Text
Set-Tasks @{ $a = @{ status = 'ASN'; staff = 'AEM' } }
$r = Invoke-TakeTask @($a, '-NoLogin', '-WhatIf')
Assert-Test 'take: your ASN task, -WhatIf' ($r.Code -eq 0 -and -not (Get-Actions) -and $r.Text -match 'would start it \(WRK\), because you have no task in work') $r.Text
$r = Invoke-TakeTask @($a, '-NoLogin')
Assert-Test 'take: your ASN task without other work -> WRK' ($r.Code -eq 0 -and (Get-Tasks).tasks[$a].status -eq 'WRK' -and (Get-Actions) -eq "start $a" -and $r.Text -match 'started your task: the task is in work \(WRK\)') $r.Text
Set-Tasks @{ $a = @{ status = 'SUS'; staff = 'AEM' } }
$r = Invoke-TakeTask @($a, '-NoLogin')
Assert-Test 'take: your SUS task, unchanged' ($r.Code -eq 0 -and -not (Get-Actions) -and $r.Text -match 'has the assignee AEM: TakeTask did not change it') $r.Text
Set-Tasks @{ $a = @{ status = 'ASN'; staff = 'XYZ' } }
$r = Invoke-TakeTask @($a, '-NoLogin')
Assert-Test 'take: an ASN task of another assignee, unchanged' ($r.Code -eq 0 -and -not (Get-Actions) -and $r.Text -match 'has the assignee XYZ: TakeTask did not change it') $r.Text
$env:TT_STAFF = ''
Set-Tasks @{ $a = @{ status = 'ASN'; staff = 'AEM' } }
$r = Invoke-TakeTask @($a, '-NoLogin')
Assert-Test 'take: an ASN task without an own code, unchanged' ($r.Code -eq 0 -and -not (Get-Actions) -and $r.Text -match 'has the assignee AEM: TakeTask did not change it') $r.Text
$env:TT_STAFF = 'AEM'

# Without -Start and without other work: the task goes into work (WRK) instead of the status SUS.
Set-Tasks @{ $a = @{ status = 'ASN'; staff = $null }; $b = @{ status = 'SUS'; staff = 'AEM' } }
$r = Invoke-TakeTask @($a, '-NoLogin')
$s = Get-Tasks
Assert-Test 'take: no other work -> WRK' ($r.Code -eq 0 -and $s.tasks[$a].status -eq 'WRK' -and $s.tasks[$a].staff -eq 'AEM' -and $s.tasks[$b].status -eq 'SUS' -and (Get-Actions) -eq "claim $a,start $a" -and $r.Text -match 'assigned the task to AEM and started it: the task is in work \(WRK\), because you had no other task in work') "$($r.Text) :: $(Get-Actions)"
Set-Tasks @{ $a = @{ status = 'ASN'; staff = $null; nostart = $true } }
$r = Invoke-TakeTask @($a, '-NoLogin')
Assert-Test 'take: no other work, a refused start' ($r.Code -eq 1 -and $r.Text -match "TakeTask assigned the task to AEM, but ediProd did not do the action 'start'" -and (Get-Tasks).tasks[$a].staff -eq 'AEM') $r.Text

# -WhatIf without -Start tells the status from your tasks in work, and does not change.
Set-Tasks @{ $a = @{ status = 'ASN'; staff = $null }; $b = @{ status = 'WRK'; staff = 'AEM' } }
$r = Invoke-TakeTask @($a, '-NoLogin', '-WhatIf')
Assert-Test 'take: -WhatIf with a task in work -> SUS' ($r.Code -eq 0 -and -not (Get-Actions) -and $r.Text -match "would assign it to you with the status SUS: your task $b is in work") $r.Text
Set-Tasks @{ $a = @{ status = 'ASN'; staff = $null } }
$r = Invoke-TakeTask @($a, '-NoLogin', '-WhatIf')
Assert-Test 'take: -WhatIf without work -> WRK' ($r.Code -eq 0 -and -not (Get-Actions) -and $r.Text -match 'would assign it to you and put it into work \(WRK\): you have no task in work') $r.Text
$env:TT_STAFF = ''
$r = Invoke-TakeTask @($a, '-NoLogin', '-WhatIf')
Assert-Test 'take: -WhatIf without an own code -> both cases' ($r.Code -eq 0 -and -not (Get-Actions) -and $r.Text -match 'into work \(WRK\) when you have no other task in work, or else with the status SUS') $r.Text
$env:TT_STAFF = 'AEM'

Complete-Test
