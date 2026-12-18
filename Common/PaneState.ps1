# The live state of the agents of a tab, for its top pane: whether each agent works or waits for the user, from the end
# of the file of its session, and the state that the work keeps, such as the phase of Impl or the State of a review
# exchange. Wait-AgentPaneLinks (Common\AgentWork.ps1) and Common\AspectReviewPane.ps1 load this file. It loads only
# Common\RunState.ps1: the top pane of AspectReview does not load Common\common.ps1.
#
# The turn of an agent (Get-AgentTurn), with State working, waiting (for the user), or background, and a Reason:
#   Claude  The transcript (<config>\projects\<project>\<session>.jsonl). Its turn ends with a system row turn_duration,
#           which Claude Code writes after the hooks of Stop, or local_command, after a slash command of the user. An
#           assistant row with stop_reason end_turn ends it only after $paneEndTurnSeconds without turn_duration: a hook
#           of Stop can keep Claude working (its answer is a meta row "Stop hook feedback"), and an earlier version of
#           Claude Code writes no turn_duration. A question to the user (the tools AskUserQuestion and ExitPlanMode) and an
#           interrupt of the user ([Request interrupted by user]) wait too. A turn that ended while a background task of
#           Claude runs (a command in the background, an asynchronous subagent, a Monitor; see Get-PaneBackgroundTasks)
#           is background: Claude waits for the notification of the task, not for the user. A tool call, a tool result,
#           or a prompt tell that it works.
#   Codex   The rollout (<home>\sessions\<yyyy>\<MM>\<dd>\rollout-<time>-<session>.jsonl): task_started tells that it
#           works, task_complete and turn_aborted (an interrupt) that it waits.
# An agent that waits in a loop of a step, such as ImplStep wait, or for a long tool, works: its turn has not ended.
#
# New-PaneWatch makes the watch of a tab, and Update-PaneWatch reads the files again, at most every
# $paneWatchRefreshSeconds: Text and Warn are the note of the line State, and Ring tells that an agent that worked began
# to wait for the user (the pane rings the bell), except after an interrupt by the user. A watch of a run with a job or a
# task also writes the state of the run into a file for rboard after each change (Common\RunState.ps1, which this file
# loads); the pane deletes it at its normal end (Remove-RunState).

. (Join-Path $PSScriptRoot 'RunState.ps1')

$paneWatchRefreshSeconds = 2
# The bytes of the end of a session file that one read takes: a row of a tool result can be large.
$paneTailBytes = 2MB
# The rings of the bell of a pane, at most one in this time: both agents of a review end their turns at about the same
# time.
$paneRingSeconds = 20
$paneEndTurnSeconds = 45
# The tools of Claude that ask the user and wait for the answer.
$paneQuestionTools = 'AskUserQuestion', 'ExitPlanMode'

function Get-PaneClaudeProjects { Join-Path $(if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HOME '.claude' }) 'projects' }
function Get-PaneCodexSessions { Join-Path $(if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $HOME '.codex' }) 'sessions' }

# Opens a file for reading with shared access: its agent or its command writes it now, or replaces it (Move-Item).
function Open-PaneFile {
	param([Parameter(Mandatory)][string]$Path)
	[IO.FileStream]::new($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
}

# The whole text of a small file, such as impl.json, or $null.
function Read-PaneText {
	param([Parameter(Mandatory)][string]$Path)
	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
	try {
		$stream = Open-PaneFile $Path
		try { [IO.StreamReader]::new($stream, [Text.UTF8Encoding]::new($false)).ReadToEnd() } finally { $stream.Dispose() }
	} catch { $null }
}

# The complete lines at the end of a file, without the first one, which can be a part of a line.
function Read-PaneFileTail {
	param([Parameter(Mandatory)][string]$Path, [int]$Bytes = $paneTailBytes)
	$stream = Open-PaneFile $Path
	try {
		$start = [Math]::Max(0, $stream.Length - $Bytes)
		$null = $stream.Seek($start, [IO.SeekOrigin]::Begin)
		$reader = [IO.StreamReader]::new($stream, [Text.UTF8Encoding]::new($false))
		$lines = $reader.ReadToEnd() -split "`n"
	} finally {
		$stream.Dispose()
	}
	@($lines | Select-Object -Skip $(if ($start -gt 0) { 1 } else { 0 }) | Where-Object { $_.Trim() })
}

# The file of the session of an agent, or $null while there is none. Claude makes its transcript when the session gets its
# first message; Codex keeps a rollout in the folder of its day, of today or of an earlier day for a session that
# continues.
function Find-AgentSessionFile {
	param([Parameter(Mandatory)][string]$Agent, [Parameter(Mandatory)][string]$Session)
	if ($Session -notmatch '^[0-9A-Fa-f-]{36}$') { return $null }
	if ($Agent -eq 'Claude') {
		return @(Get-ChildItem -Path (Join-Path (Get-PaneClaudeProjects) "*\$Session.jsonl") -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1 | ForEach-Object FullName)[0]
	}
	$root = Get-PaneCodexSessions
	foreach ($day in (Get-Date), (Get-Date).AddDays(-1)) {
		$folder = Join-Path $root $day.ToString('yyyy\\MM\\dd', [cultureinfo]::InvariantCulture)
		$found = @(Get-ChildItem -LiteralPath $folder -File -Filter "rollout-*-$Session.jsonl" -ErrorAction SilentlyContinue)[0]
		if ($found) { return $found.FullName }
	}
	@(Get-ChildItem -LiteralPath $root -Recurse -File -Filter "rollout-*-$Session.jsonl" -ErrorAction SilentlyContinue | Select-Object -First 1 | ForEach-Object FullName)[0]
}

# The time of a row of a session file, as local time, or $null.
function ConvertFrom-PaneTime {
	param([object]$Value)
	if (-not $Value) { return $null }
	if ($Value -is [datetime]) { return $Value.ToLocalTime() }
	try { [datetime]::Parse([string]$Value, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind).ToLocalTime() } catch { $null }
}

function New-PaneTurn {
	param([string]$State, [object]$Since, [string]$Reason)
	[pscustomobject]@{ State = $State; Since = $Since; Reason = $Reason }
}

# The background tasks of Claude in the lines that still run: a command with run_in_background or after its timeout
# (backgroundTaskId), an asynchronous subagent (async_launched with its agentId), a subagent that SendMessage resumed
# (resumedAgentId), and a Monitor that is not persistent (taskId with timeoutMs; a persistent one runs to the end of the
# session, and Claude waits for the user beside it). A task ends with:
#   - a notification: a row with the origin task-notification, whose head (before <summary> or <result>, which can name
#     other tasks) has the task-ids and a status completed, failed, killed, or stopped, or the event of a Monitor
#     "[Monitor expired after ...]"; an event of a Monitor without a status does not end it;
#   - the result of TaskStop ("Successfully stopped task", task_id), which gives no notification;
#   - the end of its time, for a Monitor (timeoutMs from its start);
#   - the end of the process of Claude Code that started it: its session_id differs from that of the last row, such as
#     after claude --resume or in a fork.
# A task that stopped in the interface of Claude Code leaves no mark: it counts as running.
function Get-PaneBackgroundTasks {
	param([string[]]$Lines)
	$pending = @{}
	$current = $null
	foreach ($line in $Lines) {
		$process = if ($line -match '"session_id":"([\w-]+)"') { $Matches[1] }
		if ($process) { $current = $process }
		if ($line.Contains('"kind":"task-notification"')) {
			$head = $line
			foreach ($mark in '<summary>', '<result>') { $at = $head.IndexOf($mark); if ($at -ge 0) { $head = $head.Substring(0, $at) } }
			if ($head -match '<status>(completed|failed|killed|stopped)</status>' -or $line.Contains('[Monitor expired after')) {
				foreach ($match in [regex]::Matches($head, '<task-id>([\w-]+)</task-id>')) { $pending.Remove($match.Groups[1].Value) }
			}
			continue
		}
		if ($line.Contains('Successfully stopped task') -and $line -match '"task_id":"([\w-]+)","task_type"') { $pending.Remove($Matches[1]); continue }
		$started = [ordered]@{ Process = $process; Until = $null }
		if ($line -match '"backgroundTaskId":"([\w-]+)"') { $pending[$Matches[1]] = $started }
		if ($line.Contains('"status":"async_launched"') -and $line -match '"agentId":"([\w-]+)"') { $pending[$Matches[1]] = $started }
		if ($line -match '"resumedAgentId":"([\w-]+)"') { $pending[$Matches[1]] = $started }
		if ($line -match '"toolUseResult":\{"taskId":"([\w-]+)","timeoutMs":(\d+),"persistent":false') {
			$id = $Matches[1]
			$timeout = [double]$Matches[2]
			$at = if ($line -match '"timestamp":"([^"]+)"') { ConvertFrom-PaneTime $Matches[1] }
			$pending[$id] = [ordered]@{ Process = $process; Until = $(if ($at) { $at.AddMilliseconds($timeout) }) }
		}
	}
	$now = Get-Date
	@($pending.Keys | Where-Object {
		$task = $pending[$_]
		(-not $task.Until -or $task.Until -gt $now) -and (-not $task.Process -or -not $current -or $task.Process -eq $current)
	})
}

# The turn of an agent from the end of the file of its session (see the head of the file), or $null when the end of the
# file tells nothing, such as a file without a row of a turn yet.
function Get-AgentTurn {
	param([Parameter(Mandatory)][string]$Agent, [Parameter(Mandatory)][string]$Path)
	# @(): a file of one line gives a string, not an array.
	$lines = @(Read-PaneFileTail $Path)
	for ($i = $lines.Count - 1; $i -ge 0; $i--) {
		$line = $lines[$i]
		if ($Agent -eq 'Codex') {
			if ($line -notmatch '"type":"event_msg","payload":\{"type":"(task_started|task_complete|turn_aborted)"') { continue }
			$kind = $Matches[1]
			$at = if ($line -match '^\{"timestamp":"([^"]+)"') { ConvertFrom-PaneTime $Matches[1] }
			switch ($kind) {
				'task_started' { return New-PaneTurn 'working' $at 'turn' }
				'task_complete' { return New-PaneTurn 'waiting' $at 'turn' }
				default { return New-PaneTurn 'waiting' $at 'interrupted' }
			}
		}
		# Claude: a row of the conversation; the transcript has rows of other kinds too, such as of the cost.
		if (-not ($line.Contains('"type":"assistant"') -or $line.Contains('"type":"user"') -or $line.Contains('"type":"system"'))) { continue }
		$row = try { $line | ConvertFrom-Json -Depth 64 } catch { continue }
		if ($row.isSidechain) { continue }
		$at = ConvertFrom-PaneTime $row.timestamp
		$ended = $null
		switch ($row.type) {
			'system' {
				if ($row.subtype -in 'turn_duration', 'local_command') { $ended = New-PaneTurn 'waiting' $at 'turn' }
			}
			'assistant' {
				$tools = @($row.message.content | Where-Object { $_.type -eq 'tool_use' } | ForEach-Object name)
				if ($tools.Count -and @($tools | Where-Object { $_ -in $paneQuestionTools }).Count) { return New-PaneTurn 'waiting' $at 'question' }
				if ($row.message.stop_reason -notin 'end_turn', 'stop_sequence', 'max_tokens') { return New-PaneTurn 'working' $at 'turn' }
				# Without turn_duration after it, the turn can still go on: a hook of Stop runs, or it keeps Claude working.
				if ($at -and ((Get-Date) - $at).TotalSeconds -lt $paneEndTurnSeconds) { return New-PaneTurn 'working' $at 'turn' }
				$ended = New-PaneTurn 'waiting' $at 'turn'
			}
			'user' {
				$content = $row.message.content
				$text = if ($content -is [string]) { $content } else { @($content | Where-Object { $_.type -eq 'text' } | ForEach-Object text) -join "`n" }
				# A hook of Stop that keeps Claude working answers with a meta row.
				if ($row.isMeta -and $text -match 'Stop hook feedback') { return New-PaneTurn 'working' $at 'turn' }
				if ($row.isMeta -or $row.isCompactSummary) { break }
				if ($text -match '^\s*\[Request interrupted by user') { return New-PaneTurn 'waiting' $at 'interrupted' }
				# The output of a slash command of the user, such as /model: the turn of Claude does not start.
				if ($text -match '^\s*<(local-command-|command-name)') { break }
				return New-PaneTurn 'working' $at 'turn'
			}
		}
		if ($ended) {
			# A turn that ended while a background task runs: Claude wakes up with the notification of the task.
			if (@(Get-PaneBackgroundTasks $lines).Count) { return New-PaneTurn 'background' $ended.Since 'background' }
			return $ended
		}
	}
	$null
}

# The fields of the header of an exchange file of the protocol external-pair-v2, such as State, Session, and
# OpenDisagreements: the lines "Name: value" up to the first empty line.
function Read-ExchangeHeader {
	param([Parameter(Mandatory)][string]$Path)
	$fields = @{}
	$text = Read-PaneText $Path
	if (-not $text) { return $fields }
	foreach ($line in @($text -split '\r?\n' | Select-Object -First 40)) {
		if (-not $line.Trim()) { break }
		if ($line -match '^([A-Za-z]+):\s*(.*)$') { $fields[$Matches[1]] = $Matches[2].Trim() }
	}
	$fields
}

# The watch of the agents of a tab. Agents: the agents with Name (Claude or Codex), Session (or $null when the command did
# not get the ID, such as of a Codex session without a name), and Exchange, the exchange file of a review or an issue,
# or $null. StateFile: impl.json or investigation.json, whose phase the note shows. RunFolder: the folder of a review of
# AspectReview, whose run.json gives the agents once the prompt builder writes it. Command, Job, Task, Title, and Folder
# tell the run to rboard (Common\RunState.ps1): a watch with a job or a task writes the state of its run.
function New-PaneWatch {
	param([object[]]$Agents, [string]$StateFile, [string]$RunFolder, [string]$Command, [string]$Job, [string]$Task, [string]$Title, [string]$Folder)
	[pscustomobject]@{
		Agents = @(New-PaneAgents $Agents)
		StartedAt = [datetime]::UtcNow
		StateFile = $StateFile
		RunFolder = $RunFolder
		Files = @{}
		Searched = @{}
		Turns = @{}
		Text = $null
		Warn = $false
		Checked = $null
		RangAt = $null
		Phase = $null
		AgentStates = @()
		Run = New-RunState -Command $Command -Job $Job -Task $Task -Title $Title -Folder $(if ($Folder) { $Folder } else { $RunFolder })
	}
}

# The agents of a watch: Name, Session, Exchange, and Given, whether the command gave the session. An agent without it
# takes the session from the header of its exchange file (Update-PaneWatch).
function New-PaneAgents {
	param([object[]]$Agents)
	@(foreach ($agent in @($Agents | Where-Object { $_ -and $_.Name })) {
		$session = if ("$($agent.Session)" -match '^[0-9A-Fa-f-]{36}$') { [string]$agent.Session }
		[pscustomobject]@{ Name = [string]$agent.Name; Session = $session; Exchange = $(if ($agent.Exchange) { [string]$agent.Exchange }); Given = [bool]$session }
	})
}

# The agents of a review from the run.json of its folder.
function Read-PaneRunAgents {
	param([string]$RunFolder)
	$text = Read-PaneText (Join-Path $RunFolder 'run.json')
	if (-not $text) { return @() }
	$run = try { $text | ConvertFrom-Json } catch { return @() }
	New-PaneAgents @(foreach ($session in @($run.sessions | Where-Object { $_ -and $_.agent })) { [pscustomobject]@{ Name = [string]$session.agent; Session = $session.session; Exchange = $session.exchangeFile } })
}

# The session of an agent that the command did not give: from the header of its exchange file, but only after the file
# changed since the start of the watch, so that the header of an earlier pair in the same folder does not count. A new
# session in the header starts the watch of the agent again.
function Update-PaneAgentSession {
	param([object]$Watch, [object]$Agent, [hashtable]$Exchange)
	if ($Agent.Given -or -not $Exchange -or $Exchange.Session -notmatch '^[0-9A-Fa-f-]{36}$' -or $Exchange.Session -eq $Agent.Session) { return }
	$written = try { [IO.File]::GetLastWriteTimeUtc($Agent.Exchange) } catch { [datetime]::MinValue }
	if ($written -lt $Watch.StartedAt.AddSeconds(-5)) { return }
	$Agent.Session = $Exchange.Session
	foreach ($table in $Watch.Files, $Watch.Searched, $Watch.Turns) { $table.Remove($Agent.Name) }
}

# The note of one agent, such as "Codex works" or "Claude waits for you (12:04)", with the State of its exchange file.
function Format-PaneAgent {
	param([string]$Name, [object]$Turn, [hashtable]$Exchange, [bool]$Found, [bool]$Known)
	$state = if ($Exchange -and $Exchange.State) { " $($Exchange.State)" }
	if (-not $Known) { return "$Name$state ?" }
	if (-not $Found) { return "$Name$state starts" }
	if (-not $Turn) { return "$Name$state" }
	$time = if ($Turn.Since) { " ($($Turn.Since.ToString('HH:mm', [cultureinfo]::InvariantCulture)))" }
	switch ($Turn.State) {
		'waiting' { if ($Turn.Reason -eq 'question') { return "$Name$state asks you$time" }; return "$Name$state waits for you$time" }
		'background' { return "$Name$state waits for its background task" }
	}
	"$Name$state works"
}

# The parts of the line State for a pane with parts (Common\PaneLinks.ps1): "Your turn" when each agent waits for you,
# then a cell for each agent, such as "Codex waits for you 09:35 · DONE", in the color of its state. Uses AgentStates of
# the last Update-PaneWatch.
function Get-PaneStateParts {
	param([Parameter(Mandatory)][object]$Watch)
	$parts = [System.Collections.Generic.List[hashtable]]::new()
	$agents = @($Watch.AgentStates | Where-Object { $_ })
	if (-not $agents.Count) { $parts.Add(@{ Text = 'The agents start.'; Style = '90' }); return @($parts) }
	if ("$($Watch.Text)".StartsWith('Your turn: ')) {
		$parts.Add(@{ Text = ' Your turn '; Style = '1;38;5;16;43'; Plain = '[Your turn]' })
		$parts.Add(@{ Text = '   ' })
	}
	$first = $true
	foreach ($agent in $agents) {
		if (-not $first) { $parts.Add(@{ Text = '     ' }) }
		$first = $false
		$time = if ($agent.since) {
			try { ' ' + [datetime]::Parse([string]$agent.since, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind).ToLocalTime().ToString('HH:mm', [cultureinfo]::InvariantCulture) } catch { '' }
		}
		$state = switch ($agent.state) {
			'working' { @{ Text = 'works'; Style = '36' } }
			'waiting' {
				if ($agent.reason -eq 'question') { @{ Text = "asks you$time"; Style = '1;33' } } else { @{ Text = "waits for you$time"; Style = '33' } }
			}
			'background' { @{ Text = 'waits for its background task'; Style = '2;36' } }
			'starting' { @{ Text = 'starts'; Style = '90' } }
			default { @{ Text = '?'; Style = '90' } }
		}
		$parts.Add(@{ Text = "$($agent.name) "; Style = '1' })
		$parts.Add($state)
		if ($agent.exchangeState) { $parts.Add(@{ Text = " $([char]0x00B7) $($agent.exchangeState)"; Style = '90' }) }
	}
	@($parts)
}

# The run of Gemini of a work of Impl (Common\ImplStep.ps1) for the note, in the phases that wait for it: of the check
# of the decisions of an important work, or of a design pass. Its state while it runs (Review\<check or
# pass>_Gemini.json), or its end with the reason when it gave no result, such as no quota; $null without a run.
function Get-PaneGeminiText {
	param([string]$StateFile, [object]$Data)
	$item = $null
	$base = $null
	if ($Data.important -and $Data.kind -ne 'design' -and $Data.phase -in 'decisions-check', 'confirm') {
		$item = @($Data.important.checks | Where-Object { $_ }) | Select-Object -Last 1
		$base = "Check$($item.n)"
	} elseif ($Data.kind -eq 'design' -and $Data.phase -eq 'review') {
		$item = @($Data.passes | Where-Object { $_ }) | Select-Object -Last 1
		$base = "Pass$($item.n)"
	}
	$entry = $item.gemini
	if (-not $entry -or $entry.state -eq 'dropped') { return $null }
	$state = [string]$entry.state
	$reason = [string]$entry.reason
	if ($state -eq 'started') {
		$text = Read-PaneText (Join-Path (Split-Path -Parent $StateFile) "Review\$($base)_Gemini.json")
		$status = if ($text) { try { $text | ConvertFrom-Json -DateKind String } catch { $null } }
		$state = if ($status.state) { [string]$status.state } else { 'queued' }
		$reason = [string]$status.reason
	}
	$line = "Gemini $state"
	if ($state -in 'failed', 'skipped', 'stale' -and $reason) { $line += ": $(if ($reason.Length -gt 60) { $reason.Substring(0, 59) + '…' } else { $reason })" }
	$line
}

# Reads the files of the watch again, at most every $paneWatchRefreshSeconds. Returns Changed (the note changed) and Ring
# (an agent that worked began to wait for the user, not after an interrupt).
function Update-PaneWatch {
	param([Parameter(Mandatory)][object]$Watch, [switch]$Now)
	$result = [pscustomobject]@{ Changed = $false; Ring = $false }
	if (-not $Now -and $Watch.Checked -and $Watch.Checked.Elapsed.TotalSeconds -lt $paneWatchRefreshSeconds) { return $result }
	$Watch.Checked = [Diagnostics.Stopwatch]::StartNew()
	if ($Watch.RunFolder -and -not $Watch.Agents.Count) { $Watch.Agents = @(Read-PaneRunAgents $Watch.RunFolder) }
	$parts = [System.Collections.Generic.List[string]]::new()
	$Watch.Phase = $null
	if ($Watch.StateFile) {
		$text = Read-PaneText $Watch.StateFile
		$data = if ($text) { try { $text | ConvertFrom-Json -DateKind String } catch { $null } }
		$phase = $data.phase
		if ($phase) { $parts.Add("Phase $phase"); $Watch.Phase = [string]$phase }
		$gemini = Get-PaneGeminiText $Watch.StateFile $data
		if ($gemini) { $parts.Add($gemini) }
	}
	$waiting = 0
	$unknown = 0
	$states = [System.Collections.Generic.List[object]]::new()
	foreach ($agent in $Watch.Agents) {
		$name = $agent.Name
		$exchange = if ($agent.Exchange) { Read-ExchangeHeader $agent.Exchange }
		# A command without the ID of a session, such as of Codex without a name: the agent writes it into the header of
		# its exchange file.
		Update-PaneAgentSession $Watch $agent $exchange
		# A missing file is searched again at most every 10 seconds: a Codex session can be in an earlier folder.
		if (-not $Watch.Files[$name] -and $agent.Session -and (-not $Watch.Searched[$name] -or $Watch.Searched[$name].Elapsed.TotalSeconds -ge 10)) {
			$Watch.Searched[$name] = [Diagnostics.Stopwatch]::StartNew()
			$Watch.Files[$name] = Find-AgentSessionFile $name $agent.Session
		}
		$file = $Watch.Files[$name]
		$turn = if ($file) { try { Get-AgentTurn $name $file } catch { $null } }
		$before = $Watch.Turns[$name]
		if ($turn) {
			# A ring only after the pane saw the agent work: a session that continues starts with the end of its last turn.
			if ($turn.State -eq 'waiting' -and $turn.Reason -ne 'interrupted' -and $before -and $before.State -ne 'waiting') { $result.Ring = $true }
			$Watch.Turns[$name] = $turn
		}
		$shown = $Watch.Turns[$name]
		if (-not $agent.Session) { $unknown++ } elseif ($shown -and $shown.State -eq 'waiting') { $waiting++ }
		$parts.Add((Format-PaneAgent $name $shown $exchange ([bool]$file) ([bool]$agent.Session)))
		# The agent for the state of the run (Common\RunState.ps1).
		$states.Add([ordered]@{
			name = $name
			state = $(if (-not $agent.Session) { 'unknown' } elseif (-not $file -or -not $shown) { 'starting' } else { $shown.State })
			reason = $(if ($agent.Session -and $file -and $shown) { $shown.Reason })
			since = $(if ($agent.Session -and $file -and $shown) { Format-RunStateTime $shown.Since })
			exchangeState = $(if ($exchange -and $exchange.State) { [string]$exchange.State })
		})
	}
	if (-not $Watch.Agents.Count) { $parts.Add('The agents start.') }
	$text = $parts -join ' · '
	if ($Watch.Agents.Count -and -not $unknown -and $waiting -eq $Watch.Agents.Count) { $text = "Your turn: $text" }
	$warn = $waiting -gt 0
	if ($text -ne $Watch.Text -or $warn -ne $Watch.Warn) { $result.Changed = $true }
	$Watch.Text = $text
	$Watch.Warn = $warn
	$Watch.AgentStates = @($states)
	# For rboard: only after a change of the content.
	$null = Write-RunState $Watch
	if ($result.Ring) {
		if ($Watch.RangAt -and $Watch.RangAt.Elapsed.TotalSeconds -lt $paneRingSeconds) { $result.Ring = $false } else { $Watch.RangAt = [Diagnostics.Stopwatch]::StartNew() }
	}
	$result
}
