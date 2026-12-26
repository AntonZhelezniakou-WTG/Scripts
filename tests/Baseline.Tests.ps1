# The failures of cwsync in baseline (baseline.ps1): a failure of only the database upgrade does not stop baseline, which
# marks the baseline, updates the main copy, and shows the databases and their errors again at its end; another failure
# stops it without the mark. No cwsync runs: a global function of the wrapper replaces it. It gives the scratch folder of
# the logs, writes the run log of the case as cwsync 1.10 does, and ends with the exit code of the case. An alias replaces
# the copy of bin and the block sharing (Sync-BaselineCheckout). The baseline and the main copy are scratch clones.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'Baseline'
$null = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')

$wrapper = Join-Path $root 'run.ps1'
[IO.File]::WriteAllText($wrapper, "`$ErrorActionPreference = 'Stop'`n. '$($testBarrier.Replace("'", "''"))'`n" + @'
# A cwsync of the user that runs now would stop baseline.
function global:Get-Process { }
function global:cwsync {
	if ($args[0] -eq 'dir') { return $env:BASELINE_LOGS }
	[IO.File]::AppendAllText($env:BASELINE_CALLS, "cwsync $($args -join ' ')`n")
	if ($env:BASELINE_RUNLOG) { Copy-Item -LiteralPath $env:BASELINE_RUNLOG -Destination (Join-Path $env:BASELINE_LOGS 'run-2026-12-24_101512.log') }
	$global:LASTEXITCODE = [int]$env:BASELINE_CODE
}
function global:Invoke-TestSync {
	param($Baseline, [string]$Root, [string]$Commit, [switch]$Verify)
	[IO.File]::AppendAllText($env:BASELINE_CALLS, "sync $Root $Commit`n")
	if ($env:BASELINE_SYNC_FAIL) { throw 'test: bin is in use.' }
}
Set-Alias Sync-BaselineCheckout Invoke-TestSync -Scope Global
Set-Location -LiteralPath $env:BASELINE_MAIN
& $env:BASELINE_SCRIPT @args
exit $LASTEXITCODE
'@)

# The baseline is one commit ahead of the main copy, as after a cwsync run.
$origin = Join-Path $root 'origin.git'
$null = Invoke-TestGit init -q --bare -b master $origin
$source = New-TestRepository (Join-Path $root 'source') -Branch master
$null = Invoke-TestGit -C $source push -q $origin master
$main = Join-Path $root 'main'
$null = Invoke-TestGit clone -q --single-branch $origin $main
$first = "$(Invoke-TestGit -C $main rev-parse HEAD)"
Set-Content -LiteralPath (Join-Path $source 'a.txt') -Value 'two'
$null = Invoke-TestGit -C $source commit -q -a -m second
$null = Invoke-TestGit -C $source push -q $origin master
$baseline = Join-Path $root 'baseline'
$null = Invoke-TestGit clone -q --single-branch $origin $baseline
$second = "$(Invoke-TestGit -C $baseline rev-parse HEAD)"
$paths = Join-Path $copy 'Configuration\Paths.json'
$config = Get-Content -LiteralPath $paths -Raw | ConvertFrom-Json
$config.baselines = @([ordered]@{ repo = 'WiseTechGlobal/Test'; baseline = $baseline; mainCopy = $main; branch = 'master' })
[IO.File]::WriteAllText($paths, (ConvertTo-Json $config -Depth 5))

$mark = Join-Path $baseline '.git\baseline-ready'
$env:BASELINE_MAIN = $main
$env:BASELINE_SCRIPT = Join-Path $copy 'baseline.ps1'

$odyssey = 'upgrade-Odyssey-fa77f38b-2026-12-24_102213.log'
$training = 'upgrade-Odyssey-Training_1-fa77f38b-2026-12-24_102213.log'

# The run log of cwsync: the summary is one record, and its lines after the first one have an indent of four spaces.
function Get-RunLog {
	param([string[]]$Summary, [string]$Repo = $baseline)
	$record = @('', 'Errors encountered:') + $Summary + @('', 'Completed: Validate Checkout, Merge & Reset, Extract Archive')
	$lines = @(
		"[2026-12-24T09:15:18Z INFO  cwsync::actual] cwsync 1.10.0 · repo $Repo · origin https://github.com/WiseTechGlobal/CargoWise · branch master · commit fa77f38b · Debug · Rename"
		'[2026-12-24T09:22:23Z ERROR cwsync::run_log_file] ❌ Failed after 7m 4s'
	) + @($record | ForEach-Object { "    $_" })
	$lines -join "`n"
}

# Runs baseline with a cwsync that ends with Code and writes RunLog. Earlier: the run log of an earlier run. Each run has
# its own folder of logs.
$script:runs = 0
function Invoke-Baseline {
	param([int]$Code, [string]$RunLog, [string]$Earlier, [switch]$SyncFails)
	$script:runs++
	$logs = Join-Path $root "logs-$($script:runs)"
	$null = New-Item -ItemType Directory -Force $logs
	$env:BASELINE_LOGS = $logs
	$env:BASELINE_CALLS = Join-Path $root "calls-$($script:runs).txt"
	[IO.File]::WriteAllText((Join-Path $logs $odyssey), "Failed to connect to database SERVER\Odyssey. (Error Number: 18456)`r`n`r`nLogin failed for user 'OdysseyLogin'.`r`n")
	[IO.File]::WriteAllText((Join-Path $logs $training), ((1..20 | ForEach-Object { "training line $_" }) -join "`r`n"))
	if ($Earlier) { [IO.File]::WriteAllText((Join-Path $logs 'run-2026-12-23_090000.log'), $Earlier) }
	$env:BASELINE_RUNLOG = $null
	if ($RunLog) {
		$env:BASELINE_RUNLOG = Join-Path $root "runlog-$($script:runs).txt"
		[IO.File]::WriteAllText($env:BASELINE_RUNLOG, $RunLog)
	}
	$env:BASELINE_CODE = "$Code"
	$env:BASELINE_SYNC_FAIL = if ($SyncFails) { '1' } else { $null }
	# The mark of an earlier baseline: a failed run must not leave it.
	[IO.File]::WriteAllText($mark, $first)
	$null = Invoke-TestGit -C $main reset -q --hard $first
	$r = Invoke-TestScript $wrapper
	$end = $r.Text.IndexOf('== Database upgrade failed')
	$copyStart = $r.Text.IndexOf('== Main copy')
	[pscustomobject]@{
		Code  = $r.Code
		Text  = $r.Text
		Logs  = $logs
		# The text from the failure of the databases to the end, and whether the steps of the main copy came before it.
		End   = $(if ($end -ge 0) { $r.Text.Substring($end) } else { '' })
		After = $copyStart -ge 0 -and $end -gt $copyStart
		Calls = [IO.File]::ReadAllText($env:BASELINE_CALLS)
		Mark  = $(if (Test-Path -LiteralPath $mark) { [IO.File]::ReadAllText($mark).Trim() })
		Main  = "$(Invoke-TestGit -C $main rev-parse HEAD)"
	}
}
function Assert-Complete {
	param([string]$What, [object]$R)
	Assert-Test $What ($R.Mark -eq $second -and $R.Main -eq $second -and $R.Calls.Contains("cwsync run --repo $baseline") -and $R.Calls.Contains("sync $main $second")) "exit $($R.Code) :: mark $($R.Mark) :: main $($R.Main) :: $($R.Calls) :: $($R.Text)"
}
function Assert-Stopped {
	param([string]$What, [object]$R)
	Assert-Test $What ($R.Code -eq 1 -and -not $R.Mark -and $R.Main -eq $first -and -not $R.Calls.Contains("sync $main") -and $R.Text -match 'cwsync failed \(exit code 1\)\. The baseline is not marked as ready' -and -not $R.End) "exit $($R.Code) :: mark $($R.Mark) :: main $($R.Main) :: $($R.Calls) :: $($R.Text)"
}

$bothFailed = Get-RunLog @(' • Upgrade 2 DB(s): Database upgrade failed for 2 db(s):', "      exit code -10012: $odyssey", "      exit code -7: $training")

$case = 'only the databases failed'
$r = Invoke-Baseline -Code 1 -RunLog $bothFailed
Assert-Complete "$case`: the mark, the main copy, and its bin" $r
Assert-Test "$case`: exit code 0, and the failure comes after the main copy" ($r.Code -eq 0 -and $r.After) "exit $($r.Code) :: $($r.Text)"
Assert-Test "$case`: the names of the databases, their exit codes, and their logs" ($r.End -match '^== Database upgrade failed: Odyssey, Odyssey-Training_1 ==' -and $r.End.Contains('Odyssey: exit code -10012') -and $r.End.Contains('Odyssey-Training_1: exit code -7') -and $r.End.Contains("Log: $(Join-Path $r.Logs $odyssey)")) $r.End
Assert-Test "$case`: the error of the short log, and the last lines of the long one" ($r.End.Contains('Error Number: 18456') -and $r.End.Contains("Login failed for user 'OdysseyLogin'.") -and $r.End.Contains('training line 20') -and $r.End.Contains('training line 13') -and -not $r.End.Contains('training line 12')) $r.End

$case = 'one of two databases, with the path of its log'
$r = Invoke-Baseline -Code 1 -RunLog (Get-RunLog @(' • Upgrade 2 DB(s): Database upgrade failed for 1 db(s):', "      exit code -10012: C:\logs of cwsync\$odyssey"))
Assert-Complete "$case`: baseline completes" $r
Assert-Test "$case`: only that database" ($r.Code -eq 0 -and $r.End -match '^== Database upgrade failed: Odyssey ==' -and $r.End.Contains('Odyssey: exit code -10012') -and $r.End.Contains('Error Number: 18456') -and -not $r.End.Contains('Training')) $r.End

$case = 'the upgrade did not start'
$r = Invoke-Baseline -Code 1 -RunLog (Get-RunLog @(' • Upgrade 2 DB(s): could not launch C:\x\CargoWise.WindowsDesktop.exe: access is denied'))
Assert-Complete "$case`: baseline completes" $r
Assert-Test "$case`: the message of cwsync" ($r.Code -eq 0 -and $r.After -and $r.End.Contains('Upgrade 2 DB(s): could not launch C:\x\CargoWise.WindowsDesktop.exe: access is denied')) $r.End

$case = 'the databases and a later step failed'
$r = Invoke-Baseline -Code 1 -RunLog $bothFailed -SyncFails
Assert-Test "$case`: exit code 1, with both errors at the end" ($r.Code -eq 1 -and $r.After -and $r.End.Contains('Error Number: 18456') -and $r.End.Contains('Error: test: bin is in use.')) "exit $($r.Code) :: $($r.Text)"

$r = Invoke-Baseline -Code 1 -RunLog (Get-RunLog @(' • Upgrade 2 DB(s): Database upgrade failed for 1 db(s):', "      exit code -10012: $odyssey", ' • Delete Old Bin: access is denied'))
Assert-Stopped 'the databases and another step of cwsync failed: baseline stops' $r
$r = Invoke-Baseline -Code 1 -RunLog (Get-RunLog @(' • Download Archive: the connection was reset'))
Assert-Stopped 'another step of cwsync failed: baseline stops' $r
$r = Invoke-Baseline -Code 1 -Earlier $bothFailed
Assert-Stopped 'no log of this run, but one of an earlier run: baseline stops' $r
$r = Invoke-Baseline -Code 1 -RunLog (Get-RunLog @(' • Upgrade 1 DB(s): Database upgrade failed for 1 db(s):', "      exit code -10012: $odyssey") -Repo "$baseline.other")
Assert-Stopped 'only the log of a run of another repository: baseline stops' $r

$case = 'cwsync without a failure'
$r = Invoke-Baseline -Code 0 -Earlier $bothFailed
Assert-Complete "$case`: baseline completes" $r
Assert-Test "$case`: no error of a database" ($r.Code -eq 0 -and $r.Text -notmatch 'database upgrade') $r.Text

Complete-Test
