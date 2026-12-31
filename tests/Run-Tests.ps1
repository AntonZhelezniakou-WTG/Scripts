<#
.SYNOPSIS
Runs the tests of the scripts: each tests\<name>.Tests.ps1 in a new PowerShell, some of them at a time.

.DESCRIPTION
A test works only in scratch folders of the temp folder (see TestHelpers.ps1). Run-Tests shows the failures of each test
when it ends, and a summary at the end. The exit code is the number of tests that failed. A test that runs longer than
the time limit fails: Run-Tests stops it with its child processes. At the start, Run-Tests removes the root folders of
tests older than 7 days, such as of tests that failed (scripts-test-* in the temp folder).

.PARAMETER Name
Only the tests whose name matches one of these wildcards, such as Impl* or Issue. The name of a test is the name of its
file without .Tests.ps1.

.PARAMETER Throttle
The tests that run at a time. Each test starts PowerShell processes of its own.

.PARAMETER TimeoutMinutes
The time limit of one test.

.PARAMETER Full
Show the whole output of each test, also of the checks that passed.

.EXAMPLE
Run-Tests
Runs all tests.

.EXAMPLE
Run-Tests ImplStep*, Issue -Full
Runs the tests of ImplStep and of Issue, with all their output.
#>
param(
	[ValidateRange(1, 16)][int]$Throttle = 4,
	[ValidateRange(1, 120)][int]$TimeoutMinutes = 15,
	[switch]$Full,
	# The names come also as separate arguments with commas, such as from pwsh -File Run-Tests.ps1 Impl, Issue.
	[Parameter(Position = 0, ValueFromRemainingArguments)][string[]]$Name
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$Name = @($Name | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
if (-not $Name.Count) { $Name = @('*') }
$tests = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.Tests.ps1' -File | Where-Object {
	$base = $_.Name -replace '\.Tests\.ps1$'
	@($Name | Where-Object { $base -like $_ }).Count
} | Sort-Object Name)
if (-not $tests.Count) { throw "No test matches $($Name -join ', ')." }

$temp = [IO.Path]::GetTempPath()
foreach ($old in @(Get-ChildItem -LiteralPath $temp -Directory -Filter 'scripts-test-*' -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-7) })) {
	try { Remove-Item -LiteralPath $old.FullName -Recurse -Force } catch { Write-Host "LEFT $($old.FullName): $($_.Exception.Message)" -ForegroundColor Yellow }
}
# The files of the output of a run that stopped before its end, such as after Ctrl+C.
Get-ChildItem -LiteralPath $temp -File -Filter 'scripts-run-*' -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-1) } | Remove-Item -ErrorAction SilentlyContinue

$pwsh = (Get-Process -Id $PID).Path
$limit = $TimeoutMinutes * 60000
# The files of this run start with its mark.
$run = "scripts-run-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
$watch = [Diagnostics.Stopwatch]::StartNew()
Write-Host "Running $($tests.Count) tests, $Throttle at a time..." -ForegroundColor DarkGray
try {
$results = $tests | ForEach-Object -ThrottleLimit $Throttle -Parallel {
	$test = $_
	$start = [Diagnostics.Stopwatch]::StartNew()
	# The output goes into files: a pipe that nobody reads could block the test. The input is an empty file: a question
	# that a test did not plan gets the end of the input at once, instead of a key of the console of the user.
	$base = Join-Path ([IO.Path]::GetTempPath()) "$($using:run)-$($test.BaseName)"
	[IO.File]::WriteAllText("$base.in", '')
	$command = @{ FilePath = $using:pwsh; ArgumentList = @('-NoProfile', '-NonInteractive', '-File', "`"$($test.FullName)`""); RedirectStandardInput = "$base.in" }
	# In Linux, Start-Process adds an empty line to the input, which answers a question as Enter does.
	if ($IsLinux) { $command = @{ FilePath = '/bin/sh'; ArgumentList = @('-c', '"exec \"$@\" < /dev/null"', 'sh', "`"$($using:pwsh)`"") + $command.ArgumentList } }
	$process = Start-Process @command -RedirectStandardOutput "$base.out" -RedirectStandardError "$base.err" -NoNewWindow -PassThru
	$null = $process.Handle
	$timedOut = -not $process.WaitForExit($using:limit)
	if ($timedOut) {
		try { $process.Kill($true) } catch { }
		$null = $process.WaitForExit(10000)
	}
	# A test that starts later inherits the handles of these files: Run-Tests removes them at its end.
	$output = @(foreach ($file in "$base.out", "$base.err") { if (Test-Path -LiteralPath $file) { Get-Content -LiteralPath $file -Encoding utf8 } })
	if ($timedOut) { $output += "FAIL the test ran longer than $($using:TimeoutMinutes) minutes: Run-Tests stopped it." }
	[pscustomobject]@{ Name = $test.Name -replace '\.Tests\.ps1$'; Code = $(if ($timedOut) { -1 } else { $process.ExitCode }); Seconds = $start.Elapsed.TotalSeconds; Output = $output }
} | ForEach-Object {
	# The result of each test as it ends.
	$failed = $_.Code -ne 0
	Write-Host ('{0} {1} ({2:0} s)' -f $(if ($failed) { 'FAIL' } else { 'ok  ' }), $_.Name, $_.Seconds) -ForegroundColor $(if ($failed) { 'Red' } else { 'Green' })
	$shown = if ($Full) { $_.Output } elseif ($failed) { @($_.Output | Where-Object { $_ -notmatch '^PASS ' }) | Select-Object -Last 40 } else { @($_.Output | Where-Object { $_ -match '^LEFT ' }) }
	foreach ($line in $shown) { Write-Host "    $line" }
	$_
}
} finally {
	# After all tests, also after Ctrl+C or an error: no test holds the files then.
	Get-ChildItem -LiteralPath $temp -File -Filter "$run-*" -ErrorAction SilentlyContinue | Remove-Item -ErrorAction SilentlyContinue
}
$failures = @($results | Where-Object Code -ne 0)
Write-Host ''
Write-Host ('{0} of {1} tests passed in {2:0} s.' -f ($results.Count - $failures.Count), $results.Count, $watch.Elapsed.TotalSeconds) -ForegroundColor $(if ($failures.Count) { 'Red' } else { 'Green' })
if ($failures.Count) { Write-Host "Failed: $(@($failures | ForEach-Object Name) -join ', '). Run-Tests <name> -Full shows all of their output." -ForegroundColor Red }
exit $failures.Count
