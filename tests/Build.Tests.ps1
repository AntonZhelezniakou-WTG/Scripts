# build with Build.xml targets: the arguments that qgl gets with and without a person, the steps that build names after
# a failed run, and the exit code. A script that records its arguments replaces qgl (Resolve-Qgl), and a function of the
# wrapper replaces the check for a person and a console (Test-QglPrompt): a test has no console.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'Build'
$folders = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')

$repository = New-TestRepository (Join-Path $root 'GitHub\WiseTechGlobal\Sample') -Branch master
$null = Invoke-TestGit -C $repository remote add origin https://github.com/WiseTechGlobal/Sample.git
$target = Join-Path $repository 'Main'
$null = New-Item -ItemType Directory -Force $target
$buildXml = Join-Path $target 'Build.xml'
Set-Content -LiteralPath $buildXml -Value '<Build xmlns="http://wisetechglobal.com/DevTools/Build.xsd"></Build>'

# qgl names the file of the steps that are left by the folder of the target, without the drive.
$stepsFile = Join-Path $folders.Tmp "StepsToExecute_$($target.Substring(3).Replace('\', '_')).txt"
$argsFile = Join-Path $root 'args.txt'
$env:BUILD_TEST_ARGS = $argsFile
$env:BUILD_TEST_STEPS_FILE = $stepsFile

$program = Join-Path $root 'record-args.ps1'
[IO.File]::WriteAllText($program, (@(
	'[IO.File]::WriteAllLines($env:BUILD_TEST_ARGS, [string[]]$args)'
	'if ($env:BUILD_TEST_STEPS) { [IO.File]::WriteAllLines($env:BUILD_TEST_STEPS_FILE, $env:BUILD_TEST_STEPS -split '','') }'
	'exit [int]$env:BUILD_TEST_EXIT'
) -join "`n"))

$runner = Join-Path $root 'run.ps1'
[IO.File]::WriteAllText($runner, (@(
	". '$($testBarrier.Replace("'", "''"))'"
	"function global:Get-TestQgl { '$($program.Replace("'", "''"))' }"
	'Set-Alias Resolve-Qgl Get-TestQgl -Scope Global'
	'if ($env:BUILD_TEST_PERSON) {'
	'	function global:Test-TestPrompt { $true }'
	'	Set-Alias Test-QglPrompt Test-TestPrompt -Scope Global'
	'}'
	"& '$((Join-Path $copy 'build.ps1').Replace("'", "''"))' @args"
	'exit $LASTEXITCODE'
) -join "`n"))

# Runs build with an exit code of qgl and the steps that qgl leaves. Returns the result and the arguments of qgl.
function Invoke-TestBuild {
	param([int]$ExitCode, [string[]]$Steps, [switch]$Person)
	Remove-Item -LiteralPath $argsFile -ErrorAction SilentlyContinue
	$env:BUILD_TEST_EXIT = "$ExitCode"
	$env:BUILD_TEST_STEPS = $Steps -join ','
	$env:BUILD_TEST_PERSON = if ($Person) { '1' } else { '' }
	$result = Invoke-TestScript $runner @('-NonInteractive', '-Mode', 'FullBuild', $buildXml)
	$result | Add-Member Qgl $(if (Test-Path -LiteralPath $argsFile) { (Get-Content -LiteralPath $argsFile) -join ' ' } else { '' })
	$result
}

# The failed steps and those that qgl skipped
$left = 'npm-install', 'Site.dll (net10.0)'

$run = Invoke-TestBuild -ExitCode -1 -Steps $left -Person
Assert-Test 'with a person, qgl asks what to do after a failed build' ($run.Qgl -eq "build -m FullBuild --skip-network-check --interactive true $target") "$($run.Qgl) :: $($run.Text)"
Assert-Test 'build tells the keys of the list of qgl' ($run.Text -match 'Enter shows the output of a step, Esc closes it') $run.Text
Assert-Test 'a failed build names the steps that did not build' ($run.Text.Contains('Not built (2): npm-install, Site.dll (net10.0)')) $run.Text
Assert-Test 'the exit code -1 of qgl becomes 1' ($run.Code -eq 1) "exit $($run.Code)"

$run = Invoke-TestBuild -ExitCode -1 -Steps $left
Assert-Test 'without a person, qgl asks nothing and writes the output of all steps' ($run.Qgl -eq "build -m FullBuild --skip-network-check --interactive false -v $target") "$($run.Qgl) :: $($run.Text)"
Assert-Test 'without a person, build tells no keys' ($run.Text -notmatch 'Esc closes') $run.Text
Assert-Test 'without a person, a failed build names the steps too' ($run.Text.Contains('Not built (2): npm-install, Site.dll (net10.0)') -and $run.Code -eq 1) "exit $($run.Code) :: $($run.Text)"

# The file of an earlier run: this run stopped before qgl wrote its steps
(Get-Item -LiteralPath $stepsFile).LastWriteTime = (Get-Date).AddMinutes(-5)
$run = Invoke-TestBuild -ExitCode -1
Assert-Test 'the steps of an earlier run do not count' ($run.Qgl -and $run.Text -notmatch 'Not built' -and $run.Code -eq 1) "exit $($run.Code) :: $($run.Text)"

$run = Invoke-TestBuild -ExitCode 3
Assert-Test 'a positive exit code of qgl stays' ($run.Qgl -and $run.Code -eq 3) "exit $($run.Code) :: $($run.Text)"

$run = Invoke-TestBuild -ExitCode 0 -Steps $left
Assert-Test 'a successful build gives 0 and names no steps' ($run.Qgl -and $run.Code -eq 0 -and $run.Text -notmatch 'Not built') "exit $($run.Code) :: $($run.Text)"

Complete-Test
