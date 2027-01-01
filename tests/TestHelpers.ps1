# The shared parts of the tests of the scripts. Each test is a script <name>.Tests.ps1 that runs in a new PowerShell
# (Run-Tests.ps1 starts each one): it dot-sources this file, makes its root folder with New-TestRoot, isolates its
# environment with Set-TestEnvironment, checks with Assert-Test, and ends with Complete-Test. Without a failure,
# Complete-Test removes the root folder; with one, the folder stays for a look, and the exit code is 1.
#
# A test changes only its root folder: scratch copies of the scripts, scratch repositories, and scratch folders for TMP,
# USERPROFILE, Claude, Codex, and the settings of git. It never reaches ediProd, GitHub, the clones of the user, or the
# files of the user, such as ~\ediProd.toml: stubs replace the commands that reach them, and the barrier
# (TestBarrier.ps1 in each wrapper script, and the stopped child scripts of Copy-TestScripts) stops a call that a test did
# not plan. It still reads PATH and the list of processes. A stub replaces the code that finds or starts a program, never
# the program (see test-program-replacements.md of the user instructions).

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
# In a pane of Rex, a script under test would open tabs and panes in the session of the user (Test-RexTerminal of
# Common\Rex.ps1).
Get-ChildItem env: | Where-Object { $_.Name -like 'REX_*' } | ForEach-Object { Remove-Item -LiteralPath "env:$($_.Name)" }

# The folder of the scripts: the parent of this folder. The PowerShell of the test, for its child processes: the same
# version as the test, also when PATH has more of them. The barrier for the wrapper scripts.
$testScripts = Split-Path -Parent $PSScriptRoot
$testPwsh = (Get-Process -Id $PID).Path
$testBarrier = Join-Path $PSScriptRoot 'TestBarrier.ps1'
# The settings of the paths that the scripts read on this system (Get-PathsConfigFile of Common\Platform.ps1).
$testPathsFile = "Configuration\$(if ($IsLinux) { 'Paths.linux.json' } else { 'Paths.json' })"
$script:testFailures = 0
$script:testChecks = 0
$script:testRoot = $null

# Makes the root folder of the test in the temp folder of the system and returns its path.
function New-TestRoot {
	param([Parameter(Mandatory)][string]$Name)
	$script:testRoot = Join-Path ([IO.Path]::GetTempPath()) "scripts-test-$Name-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
	$null = New-Item -ItemType Directory -Force $script:testRoot
	$script:testRoot
}

# A text of the output of a script without its control sequences: a color of the tab (OSC 4), a link (OSC 8), or a
# color of the text would change the terminal that shows a failure.
function ConvertTo-TestText {
	param([string]$Text)
	if (-not $Text) { return $Text }
	$Text = $Text -replace '\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)', '' -replace '\x1b\[[0-9;?]*[A-Za-z]', ''
	$Text.Replace([string][char]27, '␛')
}

# Records a check. Detail tells what the test saw, for a failure.
function Assert-Test {
	param([Parameter(Mandatory)][string]$What, [bool]$Ok, [string]$Detail)
	$script:testChecks++
	if ($Ok) {
		Write-Host "PASS $What" -ForegroundColor Green
		return
	}
	$script:testFailures++
	$shown = ConvertTo-TestText $Detail
	if ($shown -and $shown.Length -gt 2000) { $shown = $shown.Substring(0, 2000) + '…' }
	Write-Host "FAIL $What$(if ($shown) { " :: $shown" })" -ForegroundColor Red
}

# Ends the test: the exit code 1 after a failure, else 0 and no root folder. A root folder that stays after a pass gives
# a line LEFT, which Run-Tests shows.
function Complete-Test {
	# A stop of the barrier that a script caught: the test went another way than it planned.
	if ($env:SCRIPTS_TEST_BARRIER_LOG -and (Test-Path -LiteralPath $env:SCRIPTS_TEST_BARRIER_LOG)) {
		$stops = @(Get-Content -LiteralPath $env:SCRIPTS_TEST_BARRIER_LOG | Where-Object { $_ })
		Assert-Test 'the barrier stopped no call' (-not $stops.Count) ($stops -join ', ')
	}
	if ($script:testFailures) {
		Write-Host "$($script:testFailures) of $($script:testChecks) checks failed. The files of the test stay in $($script:testRoot)." -ForegroundColor Red
		exit 1
	}
	if ($script:testRoot -and (Test-Path -LiteralPath $script:testRoot)) {
		# Git makes its object files read-only: -Force removes them too.
		try { Remove-Item -LiteralPath $script:testRoot -Recurse -Force } catch { Write-Host "LEFT $($script:testRoot): $($_.Exception.Message)" -ForegroundColor Yellow }
	}
	Write-Host "All $($script:testChecks) checks passed." -ForegroundColor Green
	exit 0
}

# Runs git, and stops the test when git fails: a step of the preparation of a test that fails would else test another
# case. Returns the output.
function Invoke-TestGit {
	$output = @(& git @args 2>&1 | ForEach-Object { "$_" })
	if ($LASTEXITCODE) { throw "git $($args -join ' ') failed (exit code $LASTEXITCODE): $($output -join ' ')" }
	$output
}

# Makes a scratch repository with one commit of a file, and returns its path. The settings of git come from the scratch
# file of Set-TestEnvironment; the local ones repeat the important ones for a test that has no scratch environment.
function New-TestRepository {
	param([Parameter(Mandatory)][string]$Path, [string]$Branch = 'main', [string]$File = 'a.txt', [string]$Text = 'one')
	$null = New-Item -ItemType Directory -Force $Path
	$null = Invoke-TestGit -C $Path init -q -b $Branch
	Set-TestRepositoryConfig $Path
	Set-Content -LiteralPath (Join-Path $Path $File) -Value $Text -Encoding utf8
	$null = Invoke-TestGit -C $Path add -A
	$null = Invoke-TestGit -C $Path commit -q -m base
	$Path
}

# The local settings of a scratch repository, also of a clone that a test makes.
function Set-TestRepositoryConfig {
	param([Parameter(Mandatory)][string]$Path)
	$null = Invoke-TestGit -C $Path config user.name Test
	$null = Invoke-TestGit -C $Path config user.email test@localhost
	$null = Invoke-TestGit -C $Path config commit.gpgsign false
	$null = Invoke-TestGit -C $Path config core.autocrlf false
	$null = Invoke-TestGit -C $Path config core.hooksPath (Join-Path $Path '.git\no-hooks')
}

# The scripts that a command starts as child processes and that reach ediProd, GitHub, or an agent. A copy of all scripts
# gets a script in their place that stops with an error, unless the test keeps the real one (Keep) or writes its stub.
$testStoppedScripts = 'GetContext.ps1', 'GetPR.ps1', 'TakeTask.ps1', 'EdiLogin.ps1', 'CompleteReview.ps1', 'AddQuestionTask.ps1', 'ReplyPR.ps1', 'GetReviewTaskPR.ps1', 'GetAspectTaskPR.ps1', 'GetAspectPR.ps1', 'Common\CodexSession.ps1', 'Common\ImplSpec.ps1', 'Common\GeminiReview.ps1'

# Copies the scripts into the folder: all of them without .git, the tests, and the programs, or only the given paths of
# the folder of the scripts, such as Common\ImplStep.ps1 or Prompts. A copy of all scripts gets Configuration\Paths.json
# with the scratch folders of the root of the test, so that no script finds the clones of the user, no
# Configuration\Agents.json, and the stopped scripts of $testStoppedScripts, except those of Keep.
function Copy-TestScripts {
	param([Parameter(Mandatory)][string]$Destination, [string[]]$Paths, [string[]]$Keep)
	if ($Paths) {
		# The libraries of the scripts load Platform.ps1 by themselves.
		foreach ($path in @($Paths) + 'Common\Platform.ps1') {
			$target = Join-Path $Destination $path
			$null = New-Item -ItemType Directory -Force (Split-Path -Parent $target)
			Copy-Item -LiteralPath (Join-Path $testScripts $path) -Destination $target -Recurse -Force
		}
		return $Destination
	}
	if ($IsLinux) {
		$null = New-Item -ItemType Directory -Force $Destination
		$items = @(Get-ChildItem -LiteralPath $testScripts -Force | Where-Object { $_.Name -notin '.git', 'tests', '.vs', '.claude' -and $_.Extension -notin '.exe', '.pdb' } | ForEach-Object FullName)
		& /bin/cp -r --no-preserve=timestamps -t $Destination -- @items
		if ($LASTEXITCODE) { throw "cp could not copy the scripts (exit code $LASTEXITCODE)." }
	} else {
		$null = robocopy $testScripts $Destination /E /XD .git tests .vs .claude /XF *.exe *.pdb /NFL /NDL /NJH /NJS /NP
		if ($LASTEXITCODE -ge 8) { throw "robocopy could not copy the scripts (exit code $LASTEXITCODE)." }
	}
	$global:LASTEXITCODE = 0
	$scratch = Split-Path -Parent $Destination
	# Not $paths: PowerShell names do not change with the letter case, and the parameter Paths is a list of texts.
	$config = [ordered]@{ githubBase = (Join-Path $scratch 'GitHub'); worktreeBase = (Join-Path $scratch 'wt'); defaultOwner = 'WiseTechGlobal'; ownerAliases = @(); worktreeAliases = @(); wtExtraFolders = @(); baselines = @() }
	[IO.File]::WriteAllText((Join-Path $Destination $testPathsFile), (ConvertTo-Json $config -Depth 5))
	# The settings of the agents of the user would change the roles that the tests expect: the copy has the defaults.
	Remove-Item -LiteralPath (Join-Path $Destination 'Configuration\Agents.json') -ErrorAction SilentlyContinue
	foreach ($name in $testStoppedScripts) {
		if ($name -in $Keep) { continue }
		$quoted = $name.Replace("'", "''")
		[IO.File]::WriteAllText((Join-Path $Destination $name), "if (`$env:SCRIPTS_TEST_BARRIER_LOG) { [IO.File]::AppendAllText(`$env:SCRIPTS_TEST_BARRIER_LOG, 'script $quoted`n') }`nthrow 'test: $quoted must not run in a test: give it a stub.'`n")
	}
	$Destination
}

# Isolates this process and its child processes: TMP, TEMP, USERPROFILE (an empty folder: no edi token and no
# ~\ediProd.toml), CLAUDE_CONFIG_DIR, CODEX_HOME, and RBOARD_RUNS (Runs) go to scratch folders of the root. Git gets a scratch global
# settings file, no system settings, and no GIT_* variables of a caller, such as of a hook of git, which would point the
# commands of the test to another repository. Returns the folders.
function Set-TestEnvironment {
	param([Parameter(Mandatory)][string]$Root)
	$folders = [ordered]@{}
	foreach ($name in 'Tmp', 'Claude', 'Codex', 'Home') {
		$folders[$name] = Join-Path $Root $name.ToLowerInvariant()
		$null = New-Item -ItemType Directory -Force $folders[$name]
	}
	$null = New-Item -ItemType Directory -Force (Join-Path $folders.Codex 'sessions')
	$env:TMP = $folders.Tmp
	$env:TEMP = $folders.Tmp
	$env:USERPROFILE = $folders.Home
	if ($IsLinux) {
		# PowerShell keeps its list of the commands of the modules in the home folder: a scratch one makes each start slow.
		if (-not $env:PSModuleAnalysisCachePath) { $env:PSModuleAnalysisCachePath = Join-Path $HOME '.cache/powershell/ModuleAnalysisCache-Test' }
		# The programs of Windows are on PATH in WSL: no test starts one.
		$env:PATH = @($env:PATH -split ':' | Where-Object { $_ -notlike '/mnt/*' }) -join ':'
		$env:TMPDIR = $folders.Tmp
		$env:HOME = $folders.Home
		$env:XDG_STATE_HOME = Join-Path $Root 'state'
		# The works are in the temp folder, as in Windows (Get-WorkDataFolder of Common\Platform.ps1).
		$env:SCRIPTS_DATA = $folders.Tmp
		# The paths of this computer: the tests use the file of the scratch copy.
		Remove-Item -LiteralPath env:SCRIPTS_PATHS -ErrorAction SilentlyContinue
		$env:WSL_DISTRO_NAME = 'Test'
	}
	$env:CLAUDE_CONFIG_DIR = $folders.Claude
	$env:CODEX_HOME = $folders.Codex
	# The states of the runs for rboard (Common\RunState.ps1): never the real folder.
	$folders.Runs = Join-Path $Root 'rboard-runs'
	$env:RBOARD_RUNS = $folders.Runs
	# All variables of git: also the settings and the author of a command that ran a hook, which are stronger than the
	# settings files. Remove-Item, not SetEnvironmentVariable with $null: that leaves an empty variable, and an empty
	# GIT_INDEX_FILE breaks git.
	foreach ($variable in @(Get-ChildItem env: | Where-Object { $_.Name -like 'GIT_*' -and $_.Name -notin 'GIT_TERMINAL_PROMPT', 'GIT_LFS_PATH' })) { Remove-Item -LiteralPath "env:$($variable.Name)" }
	$env:SCRIPTS_TEST_BARRIER_LOG = Join-Path $Root 'barrier.log'
	# Impl, Issue, and Investigate stop when claude or codex is not on PATH; the tests never start them. On a computer
	# without them, these stopped scripts at the end of PATH are found instead.
	$bin = Join-Path $Root 'bin'
	$null = New-Item -ItemType Directory -Force $bin
	foreach ($program in 'claude', 'codex') { [IO.File]::WriteAllText((Join-Path $bin "$program.ps1"), "throw 'test: $program must not run in a test.'`n") }
	$env:PATH = "$env:PATH$([IO.Path]::PathSeparator)$bin"
	$gitConfig = Join-Path $Root 'gitconfig'
	$hooks = Join-Path $Root 'no-hooks'
	$text = "[user]`n`tname = Test`n`temail = test@localhost`n[commit]`n`tgpgsign = false`n[core]`n`tautocrlf = false`n`texcludesfile =`n`thooksPath = $($hooks.Replace('\', '/'))`n[init]`n`tdefaultBranch = main`n[advice]`n`tdetachedHead = false`n"
	[IO.File]::WriteAllText($gitConfig, $text)
	$env:GIT_CONFIG_GLOBAL = $gitConfig
	$env:GIT_CONFIG_NOSYSTEM = '1'
	$folders.GitConfig = $gitConfig
	[pscustomobject]$folders
}

# Starts a PowerShell of a test that runs beside it, without a window, such as the holder of a lock. Returns its process.
function Start-TestPwsh {
	param([Parameter(Mandatory)][string[]]$Arguments)
	$info = [Diagnostics.ProcessStartInfo]::new($testPwsh)
	foreach ($argument in $Arguments) { $info.ArgumentList.Add($argument) }
	$info.UseShellExecute = $false
	$info.CreateNoWindow = $true
	# Its own pipes: it would keep the output of the test open, and Run-Tests would wait for it.
	$info.RedirectStandardInput = $true
	$info.RedirectStandardOutput = $true
	$info.RedirectStandardError = $true
	[Diagnostics.Process]::Start($info)
}

# The start of the command line of a pane for wt in a folder: the PowerShell of Windows, or in WSL wsl.exe (Get-PaneShell
# of Common\Platform.ps1), and the option of wt for the folder, which only Windows has.
function Get-TestPaneStart {
	param([Parameter(Mandatory)][string]$Directory, [string]$Pwsh = $testPwsh)
	if ($IsLinux) { return "wsl.exe --distribution Test --cd $Directory --exec /bin/bash -l $(Join-Path $testScripts 'Common/wsl-pane.sh')" }
	"--startingDirectory $Directory $Pwsh"
}

# Runs a script in a new PowerShell, as the commands run their scripts: with -NonInteractive, unless the script reads
# answers from its input (AllowQuestions). Input goes to its standard input. Returns the exit code, the whole output
# (Text, without control sequences), and the lines of the error output (Errors).
function Invoke-TestScript {
	param([Parameter(Mandatory)][string]$Script, [object[]]$Arguments = @(), [object[]]$InputLines, [switch]$AllowQuestions)
	$options = @('-NoProfile') + @(if (-not $AllowQuestions) { '-NonInteractive' }) + @('-File', $Script)
	$output = if ($PSBoundParameters.ContainsKey('InputLines')) { @($InputLines | & $testPwsh @options @Arguments 2>&1) } else { @(& $testPwsh @options @Arguments 2>&1) }
	$code = $LASTEXITCODE
	$errors = @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" })
	[pscustomobject]@{ Code = $code; Text = ConvertTo-TestText (@($output | ForEach-Object { "$_" }) -join "`n"); Errors = $errors -join "`n" }
}

# A hook ends with exit code 0 after any error, so that a broken hook never stops Claude: the copy of a hook in a test
# reports the error with exit code 3 instead. Stops the test when the hook has no such final catch block.
function Set-TestHookErrors {
	param([Parameter(Mandatory)][string]$Path)
	$source = [IO.File]::ReadAllText($Path)
	$found = @([regex]::Matches($source, '(?m)^\} catch \{\r?\n(?:\t#[^\r\n]*\r?\n)?\texit 0\r?\n\}'))
	if ($found.Count -ne 1) { throw "$Path has no final catch block with exit 0: the test cannot see the errors of the hook." }
	$report = '} catch { [Console]::Error.WriteLine("HOOK ERROR: $_"); exit 3 }'
	[IO.File]::WriteAllText($Path, $source.Substring(0, $found[0].Index) + $report + $source.Substring($found[0].Index + $found[0].Length))
}

# Records a check of an answer of a hook (Code, Out, and Err): the hook ended without an error, and the condition holds.
function Assert-Hook {
	param([string]$What, [object]$Answer, [bool]$Ok)
	Assert-Test $What ($Answer.Code -eq 0 -and -not $Answer.Err -and $Ok) "exit $($Answer.Code) :: $($Answer.Out) :: $($Answer.Err)"
}

# The folder of the Claude project of a working folder in a Claude configuration folder: Claude names it by the path
# with each character other than a letter or a digit as a hyphen.
function Get-TestClaudeProjectFolder {
	param([Parameter(Mandatory)][string]$ConfigFolder, [Parameter(Mandatory)][string]$Folder)
	Join-Path $ConfigFolder "projects\$($Folder.TrimEnd('\', '/') -replace '[^A-Za-z0-9]', '-')"
}

# The PowerShell scripts of the panes in the arguments of a division of a tab: the values of -EncodedCommand.
function Get-TestPaneScripts {
	param([object[]]$Arguments)
	@(for ($i = 0; $i -lt $Arguments.Count - 1; $i++) {
		if ($Arguments[$i] -eq '-EncodedCommand') { [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String([string]$Arguments[$i + 1])) }
	})
}

# The errors of the parser for a PowerShell text, such as the script of a pane.
function Get-TestParseErrors {
	param([string]$Text)
	$errors = $null
	$null = [Management.Automation.Language.Parser]::ParseInput($Text, [ref]$null, [ref]$errors)
	@($errors)
}

# Whether a text still has a placeholder of a template, such as {FOLDER}. The placeholders are upper case: the match
# takes the case into account.
function Test-TestPlaceholders {
	param([string]$Text)
	$Text -cmatch '\{[A-Z_]+\}'
}
