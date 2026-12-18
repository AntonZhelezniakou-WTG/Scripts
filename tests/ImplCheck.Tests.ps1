# Common\ImplCheck.ps1, which gives Codex a check of an important work of Impl: the task and the arguments of codex for
# a check of the decisions (effort xhigh) and for an acceptance (effort max), the named session and its record in the
# state, the result that the step takes, the fix of the form by the same session, the end without a valid result or in
# time, a run without a named session, another run that works, a run file of a process that ended, and a work without a
# check for Codex. The wrapper replaces the functions that start codex: no Codex runs.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
. (Join-Path $PSScriptRoot 'ImplStepHelpers.ps1')

$root = New-TestRoot 'ImplCheck'
$null = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
$step = Join-Path $copy 'Common\ImplStep.ps1'
$repo = New-TestRepository (Join-Path $root 'repo')
$base = (Invoke-TestGit -C $repo rev-parse HEAD | Select-Object -First 1).Trim()
$case = ''
# The model of Codex of the scripts: the test does not name it again.
$model = [regex]::Match([IO.File]::ReadAllText((Join-Path $copy 'Common\common.ps1')), "\`$codexAgentModel = '([^']+)'").Groups[1].Value
$session = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
$plan = Join-Path $root 'plan'
$null = New-Item -ItemType Directory -Force $plan
$env:IMPLCHECK_TEST_PLAN = $plan
$env:IMPLCHECK_TEST_LOG = Join-Path $root 'calls.log'

# The wrapper: Codex is a function that writes the next text of the plan into the file of the result, or does not end
# in time (a file .timeout). The session is the text of IMPLCHECK_TEST_SESSION, or none.
$wrapper = Join-Path $root 'check-wrapper.ps1'
$stubs = @'
function global:New-TestCheckSession {
	param([string]$Directory, [string]$Name)
	[IO.File]::AppendAllText($env:IMPLCHECK_TEST_LOG, "session|$Directory|$Name`n")
	$env:IMPLCHECK_TEST_SESSION
}
function global:Invoke-TestCheckCodex {
	param([string[]]$Arguments, [string]$Directory, [string]$Log, [int]$TimeoutSeconds)
	[IO.File]::AppendAllText($env:IMPLCHECK_TEST_LOG, "codex|$Directory|$($Arguments -join ' ')`n")
	[IO.File]::AppendAllText($Log, "the messages of Codex`n")
	$next = Get-ChildItem -LiteralPath $env:IMPLCHECK_TEST_PLAN -File | Sort-Object Name | Select-Object -First 1
	if (-not $next) { return 0 }
	$text = [IO.File]::ReadAllText($next.FullName)
	Remove-Item -LiteralPath $next.FullName
	if ($next.Extension -eq '.timeout') { return -1 }
	[IO.File]::WriteAllText($env:IMPLCHECK_TEST_OUT, $text)
	0
}
Set-Alias New-CheckSession New-TestCheckSession -Scope Global
Set-Alias Invoke-CheckCodex Invoke-TestCheckCodex -Scope Global
'@
Set-Content -LiteralPath $wrapper -Encoding utf8 -Value (@(". '$($testBarrier.Replace("'", "''"))'", $stubs, "& (Join-Path `$PSScriptRoot 'scripts\Common\ImplCheck.ps1') @args", 'exit $LASTEXITCODE') -join "`n")

# Runs ImplCheck for a work. Plan: the texts that Codex writes into its result, one for each of its runs, or '<timeout>'
# for a run that does not end in time. Returns Code, Text, the calls of codex (Calls), and the named sessions (Sessions).
function Invoke-Check {
	param([string]$Work, [string]$Base, [string[]]$Plan = @(), [string]$Session = $script:session)
	Get-ChildItem -LiteralPath $script:plan -File | Remove-Item
	$i = 0
	foreach ($text in $Plan) {
		$i++
		if ($text -eq '<timeout>') { Set-Content -LiteralPath (Join-Path $script:plan "$i.timeout") -Value '' } else { Set-Content -LiteralPath (Join-Path $script:plan "$i.md") -Value $text -Encoding utf8 }
	}
	$env:IMPLCHECK_TEST_SESSION = $Session
	$env:IMPLCHECK_TEST_OUT = Join-Path $Work "Review\$($Base)_Codex.md"
	[IO.File]::WriteAllText($env:IMPLCHECK_TEST_LOG, '')
	$result = Invoke-TestScript -Script $script:wrapper -Arguments @('-Folder', $Work)
	$lines = @(Get-Content -LiteralPath $env:IMPLCHECK_TEST_LOG -Encoding utf8)
	[pscustomobject]@{ Code = $result.Code; Text = $result.Text; Calls = @($lines | Where-Object { $_ -like 'codex|*' }); Sessions = @($lines | Where-Object { $_ -like 'session|*' }) }
}

# A work whose decisions wait for their check.
function New-CheckWork {
	param([string]$Name, [hashtable]$Extra)
	$work = Write-Work $Name $Extra
	Set-Content -LiteralPath (Join-Path $work 'Decisions.md') -Value $sections -Encoding utf8
	$null = Invoke-Step $work @('decided')
	$work
}

$valid = "## Мой подход`nX`n`n## DX1.1 [стоит изменить] Подход — иначе`nТекст`n`n## Вопросы к пользователю`nВопросов нет.`n`n## Проверено`nВсё"
$bad = "## Мой подход`nX`n`nНаходок нет."

$case = 'A. Codex checks the decisions'
$work = New-CheckWork 'A'
$task = "Прочитай задание в файле $(Join-Path $work 'Review\Check1_Prompt_Codex.md') и выполни его целиком."
$r = Invoke-Check $work 'Check1' @($valid)
Assert-Test "$case`: the result of Codex is taken, and the subagent is still due" ($r.Code -eq 0 -and $r.Text.Contains("Codex ($model, effort xhigh) проверяет: Check1, сессия $session") -and $r.Text.Contains('Итог Codex принят') -and $r.Text.Contains('Итога субагента ещё нет')) "exit $($r.Code) :: $($r.Text)"
Assert-Test "$case`: the named session in the worktree" ($r.Sessions.Count -eq 1 -and $r.Sessions[0] -eq "session|$repo|A: Codex Check1") ($r.Sessions -join ' | ')
Assert-Test "$case`: codex continues that session with the model and the effort xhigh" ($r.Calls.Count -eq 1 -and $r.Calls[0] -eq "codex|$repo|exec resume $session -m $model -c model_reasoning_effort=xhigh $task") ($r.Calls -join ' | ')
$check = (Read-WorkState $work).important.checks[-1]
Assert-Test "$case`: the state has the result and the session of Codex" ($check.codex.findings -eq 1 -and $check.codex.change -eq 1 -and $check.codex.session -eq $session -and $check.codex.resultAt -and (Read-WorkState $work).phase -eq 'decisions-check') (ConvertTo-Json -Compress -Depth 4 $check)
Assert-Test "$case`: the run file is gone, and the log has the run" (-not (Test-Path -LiteralPath (Join-Path $work 'Review\Check1_Codex.run')) -and (Get-Content -Raw -LiteralPath (Join-Path $work 'Review\Check1_Codex.log')) -match '(?s)== .* UTC: codex exec resume .*the messages of Codex') ''
Assert-Test "$case`: no mark of a Codex session that got its first message" (-not (Test-Path -LiteralPath (Join-Path $work '.seen-Codex'))) ''
$r = Invoke-Check $work 'Check1' @($valid)
Assert-Test "$case`: a second run finds no check" ($r.Code -eq 0 -and $r.Text.Contains('Проверки для Codex сейчас нет') -and $r.Calls.Count -eq 0) "exit $($r.Code) :: $($r.Text)"

$case = 'B. Codex fixes the form of its result'
$work = New-CheckWork 'B'
$r = Invoke-Check $work 'Check1' @($bad, $valid)
$fixFile = Join-Path $work 'Review\Check1_Fix_Codex.md'
Assert-Test "$case`: the second run of the same session fixes the file" ($r.Code -eq 0 -and $r.Calls.Count -eq 2 -and $r.Sessions.Count -eq 1 -and $r.Calls[1] -eq "codex|$repo|exec resume $session -m $model -c model_reasoning_effort=medium Прочитай файл $fixFile и исправь по нему свой файл итога.") "exit $($r.Code) :: $($r.Text) :: $($r.Calls -join ' | ')"
$fix = Get-Content -Raw -LiteralPath $fixFile
Assert-Test "$case`: the task of the fix has the reason and the task of the check" ($fix.Contains('has no section "## Проверено"') -and $fix.Contains((Join-Path $work 'Review\Check1_Prompt_Codex.md'))) $fix
Assert-Test "$case`: the state has the result" ((Read-WorkState $work).important.checks[-1].codex.findings -eq 1) ''

$case = 'C. Codex gives no valid result'
$work = New-CheckWork 'C'
$r = Invoke-Check $work 'Check1' @($bad, $bad, $bad)
Assert-Test "$case`: two fixes, then exit 1 with the reason and the log" ($r.Code -eq 1 -and $r.Calls.Count -eq 3 -and $r.Text.Contains('did not take the result of Codex') -and $r.Text.Contains('has no section') -and $r.Text.Contains('Check1_Codex.log')) "exit $($r.Code) :: $($r.Text)"
Assert-Test "$case`: no result in the state, and no run file" (-not (Read-WorkState $work).important.checks[-1].codex.resultAt -and -not (Test-Path -LiteralPath (Join-Path $work 'Review\Check1_Codex.run'))) ''
$r = Invoke-Check $work 'Check1' @('<timeout>')
Assert-Test "$case`: a run that does not end in time" ($r.Code -eq 1 -and $r.Calls.Count -eq 1 -and $r.Text.Contains('did not end in 180 minutes')) "exit $($r.Code) :: $($r.Text)"
$r = Invoke-Check $work 'Check1' @($bad) -Session ''
Assert-Test "$case`: without a named session, a new codex exec in the worktree, and no fix" ($r.Code -eq 1 -and $r.Calls.Count -eq 1 -and $r.Calls[0] -eq "codex|$repo|exec -m $model -c model_reasoning_effort=xhigh -C $repo --skip-git-repo-check Прочитай задание в файле $(Join-Path $work 'Review\Check1_Prompt_Codex.md') и выполни его целиком.") "exit $($r.Code) :: $($r.Calls -join ' | ')"
$run = Set-CodexRun $work 'Check1' $session
$r = Invoke-Check $work 'Check1' @($valid)
Assert-Test "$case`: another run works on the check" ($r.Code -eq 0 -and $r.Calls.Count -eq 0 -and $r.Text.Contains("работает процесс $PID")) "exit $($r.Code) :: $($r.Text)"
# The run file of a process that ended: its process has another time of the start.
Set-Content -LiteralPath $run -Value (ConvertTo-Json -Compress ([ordered]@{ pid = $PID; started = 1; session = $session })) -Encoding utf8
$r = Invoke-Check $work 'Check1' @($valid)
Assert-Test "$case`: a run file of an ended run does not stop a new run" ($r.Code -eq 0 -and $r.Calls.Count -eq 1 -and (Read-WorkState $work).important.checks[-1].codex.findings -eq 1 -and -not (Test-Path -LiteralPath $run)) "exit $($r.Code) :: $($r.Text)"

$case = 'D. Codex accepts with the effort max'
$work = New-CheckWork 'D' @{ important = [ordered]@{ flow = 1; decisions = $true; retro = 'finished'; checks = @(); acceptances = @() } }
Write-Result $work 'Acceptance1_Fable.md' $noFindings
$null = Invoke-Step $work @('result') -Contains 'итога Codex нет, и его команда не работает'
$r = Invoke-Check $work 'Acceptance1' @($noFindings)
Assert-Test "$case`: the effort max, and the task of the acceptance" ($r.Code -eq 0 -and $r.Calls.Count -eq 1 -and $r.Calls[0].Contains("-m $model -c model_reasoning_effort=max ") -and $r.Calls[0].Contains('Acceptance1_Prompt_Codex.md')) "exit $($r.Code) :: $($r.Calls -join ' | ')"
Assert-Test "$case`: the two results end the acceptance" ($r.Text.Contains('Оба итога есть') -and (Read-WorkState $work).phase -eq 'done') "$($r.Text) :: $((Read-WorkState $work).phase)"

$case = 'E. no check for Codex'
$work = Write-Work 'E' @{ phase = 'implement'; important = $null; sessions = [ordered]@{ Claude = 'x'; Codex = 'y' } }
$r = Invoke-Check $work 'Pass1'
Assert-Test "$case`: a work that is not important" ($r.Code -eq 0 -and $r.Calls.Count -eq 0 -and $r.Sessions.Count -eq 0 -and $r.Text.Contains('Проверки для Codex сейчас нет')) "exit $($r.Code) :: $($r.Text)"
$r = Invoke-Check $root 'Pass1'
Assert-Test "$case`: a folder that is not a work" ($r.Code -eq 1 -and $r.Text.Contains('is not the folder of a work of Impl')) "exit $($r.Code) :: $($r.Text)"

Complete-Test
