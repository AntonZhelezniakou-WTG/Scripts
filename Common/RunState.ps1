# The state of a run for rboard: the top pane of a tab of a command with agent panes, such as AspectReview or Impl, writes
# whether its agents work or wait for the user into a small file, and rboard (the ediTUI repository) shows it on the
# card of the task. rboard only reads these files: it never writes or deletes them. The form of the file is a contract
# between the scripts and rboard. Common\PaneState.ps1 loads this file; it loads only Platform.ps1.
#
# The folder is %LOCALAPPDATA%\rboard\runs (in Linux ~/.local/state/rboard/runs), or the folder of the environment variable RBOARD_RUNS, which both sides read
# (the tests set it). Each top pane writes <pid>.json, with $PID of the pane process, in UTF-8 without a byte order mark.
# It writes <pid>.json.tmp first, and then moves it over the file in one step: rboard never reads a half-written file.
#
# The content, schema 1 (all times ISO 8601 in UTC with Z; rboard compares the names and the values exactly):
#   schema            Always 1. Another value tells rboard to ignore the file. A change of the meaning of a field needs a
#                     new value.
#   pid               $PID of the pane.
#   processStartedAt  The start time of the pane process: rboard compares it with the process of pid, so that a new
#                     process with the same ID does not keep an old run alive.
#   command           AspectReview, Impl, Investigate, Issue, Patchback, UatDoc, DefectCause, or ResumeAgent.
#   title             The title of the tab, or null.
#   job               The job number, such as WI01234567, CS..., or PRJ..., or null.
#   task              The task key in lowercase, as in ProcessTaskForJob/<key> and task of run.json, or null.
#   folder            The folder of the review or of the work, or null.
#   phase             The phase from the state file of the work, such as impl.json, investigation.json, or uat.json, or
#                     null.
#   attention         The summary for the card: the first of yourTurn (each agent has a session and waits for the user,
#                     the prefix "Your turn:" of the line State), waiting (an agent waits for the user, also for an
#                     answer to a question or after an interrupt), working (an agent works), background (an agent waits
#                     for its background task), and starting (all other cases, such as no agents yet).
#   text              The text of the line State, as the pane shows it.
#   agents            One item for each agent of the watch, in its order: name (Codex or Claude); state (working,
#                     waiting, background, starting when there is no session file yet, or unknown without a session
#                     ID); reason (turn, question, interrupted, or background, or null); since (the time of the turn, or
#                     null); and exchangeState (State of the header of its exchange file, such as DONE, or null).
#   startedAt         The start of the watch.
#   updatedAt         The time of this write.
#
# The pane writes the file at the first read of the files of its watch, also when the agents are not known yet, and then
# only when the content changes (without updatedAt): a pane can stay open for days. It writes the file only for a run
# with a job or a task, which rboard can attach to a card. It deletes the file when it ends in a normal way. A closed
# tab ends the pane without that: thus, at its first write, a pane deletes the files of the folder whose process does
# not run, or runs with another start time (more than 1 second off); a file whose process does not give its start time
# stays. A failure to write or to delete a file does not stop the pane and does not change what it shows.

. (Join-Path $PSScriptRoot 'Platform.ps1')

$runStateSchema = 1

function Get-RunStateFolder {
	if ($env:RBOARD_RUNS) { return $env:RBOARD_RUNS }
	Join-Path (Get-LocalDataFolder) 'rboard\runs'
}

function Format-RunStateTime {
	param([object]$Value, [switch]$Exact)
	if ($null -eq $Value -or $Value -isnot [datetime]) { return $null }
	$utc = $Value.ToUniversalTime()
	if ($Exact) { return $utc.ToString('o', [cultureinfo]::InvariantCulture) }
	$utc.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
}

# The run of a top pane, or $null for a run without a job and a task: rboard cannot attach it to a card.
function New-RunState {
	param([string]$Command, [string]$Job, [string]$Task, [string]$Title, [string]$Folder)
	if (-not $Job -and -not $Task) { return $null }
	$started = try { (Get-Process -Id $PID).StartTime } catch { $null }
	[pscustomobject]@{
		Command = $Command
		Job = $(if ($Job) { $Job })
		Task = $(if ($Task) { $Task.ToLowerInvariant() })
		Title = $(if ($Title) { $Title })
		Folder = $(if ($Folder) { $Folder })
		Pid = $PID
		ProcessStartedAt = $started
		Content = $null
		Cleaned = $false
		Written = $false
	}
}

# The summary of the agents of a watch for the card (see the head of the file).
function Get-RunAttention {
	param([object[]]$Agents)
	# PowerShell names ignore case: no variable here is called like the parameter Agents.
	$list = @($Agents | Where-Object { $_ })
	if ($list.Count -and -not @($list | Where-Object { $_.state -ne 'waiting' }).Count) { return 'yourTurn' }
	foreach ($state in 'waiting', 'working', 'background') { if (@($list | Where-Object { $_.state -eq $state }).Count) { return $state } }
	'starting'
}

# Deletes the files of the folder of the runs whose process does not run, or runs with another start time: their tabs
# closed without the end of the pane. The file of this pane stays.
function Clear-OldRunStates {
	param([Parameter(Mandatory)][string]$Folder)
	foreach ($file in @(Get-ChildItem -LiteralPath $Folder -File -Filter '*.json' -ErrorAction SilentlyContinue)) {
		if ($file.BaseName -notmatch '^\d+$' -or [int]$file.BaseName -eq $PID) { continue }
		try {
			$process = try { Get-Process -Id ([int]$file.BaseName) -ErrorAction Stop } catch { $null }
			$old = if (-not $process) {
				$true
			} else {
				$started = try { $process.StartTime.ToUniversalTime() } catch { $null }
				if ($null -eq $started) { $false } else {
					$data = try { [IO.File]::ReadAllText($file.FullName) | ConvertFrom-Json -DateKind String } catch { $null }
					$written = try { [datetime]::Parse([string]$data.processStartedAt, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime() } catch { $null }
					$null -eq $written -or [Math]::Abs(($started - $written).TotalSeconds) -gt 1
				}
			}
			if ($old) { [IO.File]::Delete($file.FullName) }
		} catch { }
	}
}

# The runs of the tabs that are open now: the files of the folder of the runs whose process runs with the start time of
# the file. Such as for a check that no other tab works on a task. A file that cannot be read, or of another schema, is
# left out. A process that does not give its start time is also left out, although Clear-OldRunStates keeps its file.
# After the end of a tab, Windows can give its process ID to a system process. Without this rule, a check would stop
# for a tab that is closed. The top pane runs as the pwsh of the user, which gives its start time.
function Get-LiveRunStates {
	param([string]$Folder = (Get-RunStateFolder))
	foreach ($file in @(Get-ChildItem -LiteralPath $Folder -File -Filter '*.json' -ErrorAction SilentlyContinue)) {
		if ($file.BaseName -notmatch '^\d+$') { continue }
		$data = try { [IO.File]::ReadAllText($file.FullName) | ConvertFrom-Json -DateKind String } catch { $null }
		if (-not $data -or $data.schema -ne $runStateSchema) { continue }
		$process = try { Get-Process -Id ([int]$file.BaseName) -ErrorAction Stop } catch { $null }
		if (-not $process) { continue }
		$started = try { $process.StartTime.ToUniversalTime() } catch { $null }
		if ($null -eq $started) { continue }
		$written = try { [datetime]::Parse([string]$data.processStartedAt, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime() } catch { $null }
		if ($null -eq $written -or [Math]::Abs(($started - $written).TotalSeconds) -gt 1) { continue }
		$data
	}
}
# Writes the state of the run of a watch (Update-PaneWatch), when its content changed. Returns whether it wrote the file.
# A failure only returns $false.
function Write-RunState {
	param([Parameter(Mandatory)][object]$Watch)
	$run = $Watch.Run
	if (-not $run) { return $false }
	try {
		$agents = @($Watch.AgentStates | Where-Object { $_ })
		$state = [ordered]@{
			schema = $runStateSchema
			pid = $run.Pid
			processStartedAt = Format-RunStateTime $run.ProcessStartedAt -Exact
			command = $run.Command
			title = $run.Title
			job = $run.Job
			task = $run.Task
			folder = $run.Folder
			phase = $(if ($Watch.Phase) { [string]$Watch.Phase })
			attention = Get-RunAttention $agents
			text = $Watch.Text
			agents = @(foreach ($agent in $agents) { [ordered]@{ name = $agent.name; state = $agent.state; reason = $agent.reason; since = $agent.since; exchangeState = $agent.exchangeState } })
			startedAt = Format-RunStateTime $Watch.StartedAt
		}
		$content = ConvertTo-Json -InputObject $state -Depth 5 -Compress
		if ($run.Written -and $content -eq $run.Content) { return $false }
		$folder = Get-RunStateFolder
		$null = [IO.Directory]::CreateDirectory($folder)
		if (-not $run.Cleaned) { Clear-OldRunStates $folder; $run.Cleaned = $true }
		$state.updatedAt = Format-RunStateTime ([datetime]::UtcNow)
		$file = Join-Path $folder "$($run.Pid).json"
		$temp = "$file.tmp"
		[IO.File]::WriteAllText($temp, (ConvertTo-Json -InputObject $state -Depth 5), [Text.UTF8Encoding]::new($false))
		[IO.File]::Move($temp, $file, $true)
		$run.Content = $content
		$run.Written = $true
		$true
	} catch {
		$false
	}
}

# Deletes the file of the run of a watch, at the normal end of the pane.
function Remove-RunState {
	param([object]$Watch)
	$run = if ($Watch) { $Watch.Run }
	if (-not $run) { return }
	try {
		$file = Join-Path (Get-RunStateFolder) "$($run.Pid).json"
		foreach ($path in $file, "$file.tmp") { if ([IO.File]::Exists($path)) { [IO.File]::Delete($path) } }
		$run.Written = $false
	} catch { }
}
