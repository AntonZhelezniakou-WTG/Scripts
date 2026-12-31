# The check by Codex in an important implementation of Impl (Impl -Important, see Common\ImplStep.ps1): the decisions
# before the code, each review pass, and each acceptance have two reviewers with a clean context, a new subagent of
# Claude and Codex. Claude starts this script in the background when a step tells it to:
#
#   ImplCheck -Folder <folder of the work>
#
# It finds the check that waits for Codex by the phase of impl.json (the last check of the decisions, review pass, or
# acceptance whose entry has `codex` without a result), and gives Codex its task, Review\<base>_Prompt_Codex.md, in a
# new named session: `codex exec resume <session>` with the model of $codexAgentModel and the reasoning effort of the
# entry (codex.effort). Codex writes Review\<base>_Codex.md. Then the script calls `ImplStep result -Agent Codex`. When
# the step refuses the form of the file, the same session of Codex fixes it, $fixLimit times at most.
# While the script works, Review\<base>_Codex.run names its process, the time of its start, and the Codex session:
# ImplStep reads it to tell Claude that Codex works, and to record the session for ImplUsage.ps1. The messages of Codex
# go to Review\<base>_Codex.log.
# Exit codes: 0 when the steps took the result of Codex, when no check waits, or when another run works on it; 1 when
# Codex gave no result that the steps take (standard error tells why).
[CmdletBinding(PositionalBinding = $false)]
param(
	[string]$Folder
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
$PSNativeCommandUseErrorActionPreference = $false
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
. (Join-Path $PSScriptRoot 'common.ps1')

trap {
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 130 }
	[Console]::Error.WriteLine("ImplCheck: $($_.Exception.Message)")
	exit 1
}

# The longest run of Codex for one task, in minutes: a review at the effort max can take more than an hour.
$checkTimeoutMinutes = 180
# The fixes of the form of the result that the same session of Codex gets, and their reasoning effort.
$fixLimit = 2
$fixEffort = 'medium'

if (-not $Folder) { throw 'Give -Folder: the folder of the work.' }
$Folder = [IO.Path]::GetFullPath($Folder)
$stateFile = Join-Path $Folder 'impl.json'
if (-not (Test-Path -LiteralPath $stateFile -PathType Leaf)) { throw "$Folder is not the folder of a work of Impl: it has no impl.json." }

# The check that waits for Codex: the start of the names of its files in Review (Base), the reasoning effort, and its
# files. $null when no check waits.
function Get-CheckTask {
	param([System.Collections.IDictionary]$State)
	if (-not $State.important -or $State.kind -eq 'design') { return $null }
	$record, $base = switch ($State.phase) {
		'decisions-check' { $entry = @($State.important.checks | Where-Object { $_ })[-1]; $entry, "Check$($entry.n)" }
		'review' { $entry = @($State.passes | Where-Object { $_ -and $null -ne $_.stage })[-1]; $entry, "Pass$($entry.n)" }
		'acceptance' { $entry = @($State.important.acceptances | Where-Object { $_ })[-1]; $entry, "Acceptance$($entry.n)" }
	}
	if (-not $record -or -not $record.codex -or $record.codex.resultAt) { return $null }
	$review = Join-Path $Folder 'Review'
	[pscustomobject]@{
		Base = $base
		Effort = [string]$record.codex.effort
		Prompt = Join-Path $review "$($base)_Prompt_Codex.md"
		Out = Join-Path $review "$($base)_Codex.md"
		Fix = Join-Path $review "$($base)_Fix_Codex.md"
		Run = Join-Path $review "$($base)_Codex.run"
		Log = Join-Path $review "$($base)_Codex.log"
	}
}

# The process of another run of this script that works on the check, from its run file, or 0.
function Get-LiveRun {
	param([string]$Path)
	$run = try { [IO.File]::ReadAllText($Path) | ConvertFrom-Json } catch { return 0 }
	$process = Get-Process -Id ([int]$run.pid) -ErrorAction SilentlyContinue
	if ($process -and (Test-ProcessStart $process $run.started)) { [int]$run.pid } else { 0 }
}

# Makes a named Codex session in a folder (Common\CodexSession.ps1). Returns its ID, or an empty text. Tests replace
# this function.
function New-CheckSession {
	param([string]$Directory, [string]$Name)
	$output = @(& (Get-Process -Id $PID).Path -NoProfile -NonInteractive -File (Join-Path $PSScriptRoot 'CodexSession.ps1') -Directory $Directory -Name $Name 2>$null)
	$session = try { $output | Select-Object -Last 1 | ConvertFrom-Json } catch { $null }
	[string]$session.id
}

# Runs codex with the arguments in a folder, at most TimeoutSeconds. Its messages (standard error) go to the log file as
# they come, and its answer (standard output) after them. Returns the exit code, or -1 when codex did not end in time.
# Tests replace this function.
function Invoke-CheckCodex {
	param([string[]]$Arguments, [string]$Directory, [string]$Log, [int]$TimeoutSeconds)
	$codex = Get-Command codex -CommandType Application -ErrorAction SilentlyContinue | Where-Object { $IsLinux -or $_.Source -match '\.(?:cmd|exe)$' } | Select-Object -First 1 -ExpandProperty Source
	if (-not $codex) { throw 'codex is not on PATH.' }
	$info = [System.Diagnostics.ProcessStartInfo]::new($codex)
	foreach ($argument in $Arguments) { $info.ArgumentList.Add($argument) }
	$info.UseShellExecute = $false
	$info.CreateNoWindow = $true
	$info.WorkingDirectory = $Directory
	$info.RedirectStandardInput = $true
	$info.RedirectStandardOutput = $true
	$info.RedirectStandardError = $true
	$stream = [IO.FileStream]::new($Log, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite)
	try {
		$process = [System.Diagnostics.Process]::Start($info)
		# Codex must not wait for a text on its input.
		$process.StandardInput.Close()
		$answer = [IO.MemoryStream]::new()
		$copies = @($process.StandardError.BaseStream.CopyToAsync($stream), $process.StandardOutput.BaseStream.CopyToAsync($answer))
		$deadline = [datetime]::UtcNow.AddSeconds($TimeoutSeconds)
		$code = $null
		# Short waits keep Ctrl+C responsive.
		while (-not $process.WaitForExit(200)) {
			if ([datetime]::UtcNow -lt $deadline) { continue }
			try { $process.Kill($true) } catch { }
			$code = -1
			break
		}
		foreach ($copy in $copies) { try { $null = $copy.Wait(5000) } catch { } }
		$process.WaitForExit()
		$answer.Position = 0
		$answer.CopyTo($stream)
		$code ?? $process.ExitCode
	} finally {
		$stream.Dispose()
	}
}

# Runs a step of the work for Codex. -Preview: the call is not a step of a Codex session, so that Impl does not take a
# Codex session of the work for one that got its first message. Returns Code and Text.
function Invoke-CheckStep {
	param([string[]]$Arguments)
	$output = @(& (Get-Process -Id $PID).Path -NoProfile -NonInteractive -File (Join-Path $PSScriptRoot 'ImplStep.ps1') @Arguments -Folder $Folder -Agent Codex -Preview 2>&1 | ForEach-Object { "$_" })
	[pscustomobject]@{ Code = $LASTEXITCODE; Text = ($output -join "`n").Trim() }
}

$state = Read-AgentState $stateFile
$task = Get-CheckTask $state
if (-not $task) {
	[Console]::Out.WriteLine('Проверки для Codex сейчас нет: итог Codex уже принят, или фаза работы другая. Что делать дальше, скажет `ImplStep status`.')
	exit 0
}
$other = Get-LiveRun $task.Run
if ($other) {
	[Console]::Out.WriteLine("Codex уже проверяет ($($task.Base)): работает процесс $other. Жди его итога: ``ImplStep wait``.")
	exit 0
}
if (-not (Test-Path -LiteralPath $task.Prompt -PathType Leaf)) { throw "The task of Codex is missing: $($task.Prompt)." }

$worktree = [string]$state.worktree
$utf8 = [Text.UTF8Encoding]::new($false)
$started = (Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks
Write-AgentFile $task.Run (ConvertTo-Json -Compress ([ordered]@{ pid = $PID; started = $started; session = $null }))
try {
	$sessionId = New-CheckSession $worktree "$($state.title): Codex $($task.Base)"
	Write-AgentFile $task.Run (ConvertTo-Json -Compress ([ordered]@{ pid = $PID; started = $started; session = $(if ($sessionId) { $sessionId }) }))
	[Console]::Out.WriteLine("Codex ($codexAgentModel, effort $($task.Effort)) проверяет: $($task.Base)$(if ($sessionId) { ", сессия $sessionId" }). Журнал: $($task.Log)")
	# A file of a run that gave no result that the steps took.
	Remove-Item -LiteralPath $task.Out -ErrorAction SilentlyContinue
	# The task goes as a file: a long text with quotes does not pass the command line of codex.cmd.
	$prompt = "Прочитай задание в файле $($task.Prompt) и выполни его целиком."
	$options = @('-m', $codexAgentModel, '-c', "model_reasoning_effort=$($task.Effort)")
	$arguments = if ($sessionId) { @('exec', 'resume', $sessionId) + $options + @($prompt) } else { @('exec') + $options + @('-C', $worktree, '--skip-git-repo-check', $prompt) }
	for ($fix = 0; ; $fix++) {
		[IO.File]::AppendAllText($task.Log, "== $([datetime]::UtcNow.ToString('yyyy-MM-dd HH:mm:ss', [cultureinfo]::InvariantCulture)) UTC: codex $(@($arguments | Select-Object -SkipLast 1) -join ' ') ==`n", $utf8)
		$code = Invoke-CheckCodex $arguments $worktree $task.Log ($checkTimeoutMinutes * 60)
		if ($code -eq -1) { throw "Codex did not end in $checkTimeoutMinutes minutes. Its log: $($task.Log)" }
		$step = Invoke-CheckStep @('result')
		if ($step.Code -eq 0) { break }
		# Only the form of the file is a task for Codex: the step names the file then. Without a named session, no run
		# can continue the session of the check.
		$form = $step.Text.Contains($task.Out)
		if (-not $form -or -not $sessionId -or $fix -ge $fixLimit) { throw "The steps did not take the result of Codex (codex ended with code $code): $($step.Text) The log of Codex: $($task.Log)" }
		Write-AgentFile $task.Fix (@(
			"Шаги работы не приняли твой файл итога ``$($task.Out)``:"
			''
			$step.Text
			''
			"Исправь файл итога. Его форму задаёт раздел «Итог» задания ``$($task.Prompt)``. Суть находок не меняй и новую проверку не делай. Если файла итога нет, запиши его по заданию."
		) -join "`n")
		$arguments = @('exec', 'resume', $sessionId, '-m', $codexAgentModel, '-c', "model_reasoning_effort=$fixEffort", "Прочитай файл $($task.Fix) и исправь по нему свой файл итога.")
	}
} finally {
	Remove-Item -LiteralPath $task.Run -ErrorAction SilentlyContinue
}

$moved = (Read-AgentState $stateFile).phase -ne $state.phase
[Console]::Out.WriteLine("Итог Codex принят: $($task.Out). $(if ($moved) { 'Оба итога есть: следующее действие даст `ImplStep status`.' } else { 'Итога субагента ещё нет: когда субагент закончит, выполни `ImplStep result`.' })")
exit 0
