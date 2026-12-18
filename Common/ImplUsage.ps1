# The tokens and the time of agent sessions, by model: the turns of Claude sessions and of their subagents, from the
# transcripts of Claude Code, and the turns of Codex sessions and of their subagents, from the rollouts of Codex.
#
#   ImplUsage -Folder <folder of an Impl work>
#       The current round of the work: its Claude and Codex sessions (sessions of impl.json) since the start of the
#       round, and the runs of Gemini of the round (Review\*_Gemini.json). Writes Usage.md into the folder of the work
#       and shows it. An important work (Impl -Important) records it for the summary of the round.
#   ImplUsage -Claude <ID,...> -Codex <ID,...> [-Since <time>] [-Out <file>]
#       Any sessions, such as of AspectReview (run.json) or of a review loop of a pull request: all their turns, or the
#       turns since -Since (ISO 8601, such as 2026-11-28T10:00:00Z). Shows the table; -Out writes it into a file too.
#
# Claude: the rows of the assistant, each message ID once (a turn with more blocks has more rows with the same ID);
# subagents in <project>\<session>\subagents. A session that `claude --resume --fork-session` made, such as a repeat
# review of AspectReview, has copies of the rows of the earlier sessions, with their requestSessionId: they do not count.
# A transcript of an earlier version of Claude Code can lack this field: give -Since for a fork there. Codex: the rows
# token_usage_record (one for each response of the model), which a fork of Codex does not copy; subagents are the
# rollouts whose first row names the session as parent_thread_id, also of the subagents of these.
# Only the given sessions count: an earlier session of the same work, such as before Impl -Fresh, does not.
[CmdletBinding(DefaultParameterSetName = 'Work')]
param(
	[Parameter(Mandatory, ParameterSetName = 'Work')]
	[string]$Folder,
	[Parameter(ParameterSetName = 'Sessions')]
	[string[]]$Claude,
	[Parameter(ParameterSetName = 'Sessions')]
	[string[]]$Codex,
	[Parameter(ParameterSetName = 'Sessions')]
	[string]$Since,
	[Parameter(ParameterSetName = 'Sessions')]
	[string]$Out
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

trap {
	[Console]::Error.WriteLine("ImplUsage: $($_.Exception.Message)")
	exit 1
}

function ConvertTo-UtcTime {
	param([string]$Text)
	[datetime]::Parse($Text, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()
}

$title = 'Расход сессий'
if ($PSCmdlet.ParameterSetName -eq 'Work') {
	$Folder = [IO.Path]::GetFullPath($Folder)
	$stateFile = Join-Path $Folder 'impl.json'
	if (-not (Test-Path -LiteralPath $stateFile -PathType Leaf)) { throw "$Folder is not the folder of a work of Impl: it has no impl.json." }
	$state = [IO.File]::ReadAllText($stateFile) | ConvertFrom-Json -DateKind String
	$Claude = @([string]$state.sessions.Claude | Where-Object { $_ })
	$Codex = @([string]$state.sessions.Codex | Where-Object { $_ })
	if (-not ($Claude.Count + $Codex.Count)) { throw "The work has no sessions in $stateFile." }
	$sinceTime = ConvertTo-UtcTime ([string]$state.roundStartedAt)
	$Out = Join-Path $Folder 'Usage.md'
	$title = "Расход раунда $(if ($state.round) { $state.round } else { 1 })"
} else {
	$Claude = @($Claude | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
	$Codex = @($Codex | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
	$sinceTime = if ($Since) { ConvertTo-UtcTime $Since } else { [datetime]::MinValue.ToUniversalTime() }
	if (-not ($Claude.Count + $Codex.Count)) { throw 'Give the sessions: -Folder of a work, or -Claude and -Codex with their IDs.' }
}
$sessionPattern = '^[0-9A-Fa-f-]{36}$'

$claudeProjects = Join-Path $(if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HOME '.claude' }) 'projects'
$codexSessions = Join-Path $(if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $HOME '.codex' }) 'sessions'

# A reader of a file that its agent writes now, such as the rollout of a running Codex or the transcript of a running
# Claude: the file opens for reading while others write or delete it.
function Open-SharedReader {
	param([string]$Path)
	[IO.StreamReader]::new([IO.FileStream]::new($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
}
# Adds the usage of one call to the entry of its model, with its time.
function Add-Usage {
	param([System.Collections.Specialized.OrderedDictionary]$Models, [string]$Model, [datetime]$At, [long]$Fresh, [long]$Read, [long]$Write, [long]$Output)
	if (-not $Models.Contains($Model)) { $Models[$Model] = [ordered]@{ calls = 0; input = 0L; read = 0L; write = 0L; output = 0L; first = $At; last = $At } }
	$entry = $Models[$Model]
	$entry.calls++
	$entry.input += $Fresh
	$entry.read += $Read
	$entry.write += $Write
	$entry.output += $Output
	if ($At -lt $entry.first) { $entry.first = $At }
	if ($At -gt $entry.last) { $entry.last = $At }
}

# The tokens of the assistant turns of a Claude transcript since the start, by model. Seen holds the message IDs that
# counted already, for the session and all its subagents: a turn with more blocks has more rows with the same ID, and a
# subagent of the type fork repeats the message of the session that started it. In the transcript of a session, Session
# is its ID: a session that `claude --resume --fork-session` made copies the rows of the earlier sessions, and each copy
# has the requestSessionId of its session; the own rows have none. (session_id names the process of a run: a session
# that continues has more of them.) Rows of the model <synthetic> are notes of Claude Code, not calls. A message ID that
# counted already skips the parse of the JSON of its other rows. A StreamReader in try/finally: a foreach over ReadLines
# would keep the file open after an exception.
function Measure-ClaudeTranscript {
	param([string]$Path, [System.Collections.Generic.HashSet[string]]$Seen, [string]$Session)
	$models = [ordered]@{}
	$reader = (Open-SharedReader $Path)
	try {
		while ($null -ne ($line = $reader.ReadLine())) {
			if (-not $line.Contains('"assistant"') -or -not $line.Contains('"usage"')) { continue }
			if ($line -match '"id":"(msg_[^"]+)"' -and $Seen.Contains($Matches[1])) { continue }
			$row = try { $line | ConvertFrom-Json -DateKind String } catch { continue }
			if ($row.type -ne 'assistant' -or -not $row.message.usage -or $row.message.model -eq '<synthetic>') { continue }
			if ($Session -and $row.requestSessionId -and $row.requestSessionId -ne $Session) { continue }
			$at = try { ConvertTo-UtcTime ([string]$row.timestamp) } catch { continue }
			if ($at -lt $sinceTime) { continue }
			if ($row.message.id -and -not $Seen.Add([string]$row.message.id)) { continue }
			$usage = $row.message.usage
			Add-Usage $models $(if ($row.message.model) { [string]$row.message.model } else { '?' }) $at ([long]$usage.input_tokens) ([long]$usage.cache_read_input_tokens) ([long]$usage.cache_creation_input_tokens) ([long]$usage.output_tokens)
		}
	} finally {
		$reader.Dispose()
	}
	$models
}

# The tokens of the responses of a Codex rollout since the start, by model: the rows token_usage_record, with the model
# of the turn_context before them. The input of Codex includes its cached part.
function Measure-CodexRollout {
	param([string]$Path)
	$models = [ordered]@{}
	$model = 'codex'
	$reader = (Open-SharedReader $Path)
	try {
		while ($null -ne ($line = $reader.ReadLine())) {
			if ($line.Contains('"turn_context"') -and $line -match '"model":"([^"]+)"') { $model = $Matches[1]; continue }
			if (-not $line.Contains('"token_usage_record"')) { continue }
			$row = try { $line | ConvertFrom-Json -DateKind String } catch { continue }
			if ($row.type -ne 'token_usage_record' -or -not $row.payload.usage) { continue }
			$at = try { ConvertTo-UtcTime ([string]$row.timestamp) } catch { continue }
			if ($at -lt $sinceTime) { continue }
			$usage = $row.payload.usage
			$cached = [long]$usage.cached_input_tokens
			Add-Usage $models $model $at ([long]$usage.input_tokens - $cached) $cached ([long]$usage.cache_write_input_tokens) ([long]$usage.output_tokens)
		}
	} finally {
		$reader.Dispose()
	}
	$models
}

# The first row of a Codex rollout: its session_meta.
function Read-CodexMeta {
	param([string]$Path)
	$reader = try { Open-SharedReader $Path } catch { return $null }
	try { $first = $reader.ReadLine() } finally { $reader.Dispose() }
	if ($first) { try { ($first | ConvertFrom-Json -DateKind String).payload } catch { $null } }
}

$rows = [System.Collections.Generic.List[object]]::new()
$notes = [System.Collections.Generic.List[string]]::new()
function Add-Rows {
	param([string]$Name, [System.Collections.Specialized.OrderedDictionary]$Models)
	foreach ($model in $Models.Keys) { $rows.Add([pscustomobject]@{ Name = $Name; Model = $model; Usage = $Models[$model] }) }
}

# One set of the message IDs for all sessions and subagents: a copy of a message counts once.
$seen = [System.Collections.Generic.HashSet[string]]::new()
foreach ($id in $Claude) {
	if ($id -notmatch $sessionPattern) { $notes.Add("Claude ``$id``: это не ID сессии."); continue }
	# Claude keeps a session in the project of the folder where it started, also when it continues in another folder.
	$main = Get-ChildItem -Path (Join-Path $claudeProjects "*\$id.jsonl") -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1
	if (-not $main) { $notes.Add("Claude ``$id``: транскрипта нет."); continue }
	$short = $id.Substring(0, 8)
	$models = Measure-ClaudeTranscript $main.FullName $seen $id
	if ($models.Count) { Add-Rows "Claude $short" $models } else { $notes.Add("Claude ``$id``: ходов с начала нет.") }
	foreach ($file in @(Get-ChildItem -Path (Join-Path $claudeProjects "*\$id\subagents\agent-*.jsonl") -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTimeUtc -ge $sinceTime } | Sort-Object LastWriteTimeUtc)) {
		$models = Measure-ClaudeTranscript $file.FullName $seen $null
		if (-not $models.Count) { continue }
		$metaFile = [IO.Path]::ChangeExtension($file.FullName, '.meta.json')
		$meta = if (Test-Path -LiteralPath $metaFile -PathType Leaf) { try { [IO.File]::ReadAllText($metaFile) | ConvertFrom-Json } catch { $null } }
		Add-Rows "Claude $short, субагент: $(if ($meta.description) { $meta.description } else { $file.BaseName })" $models
	}
}

if ($Codex.Count) {
	# The rollouts that changed after the start: the sessions and their subagents, found by the first row.
	$rollouts = @(Get-ChildItem -LiteralPath $codexSessions -Recurse -File -Filter 'rollout-*.jsonl' -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTimeUtc -ge $sinceTime })
	$metas = @{}
	foreach ($file in $rollouts) { $metas[$file.FullName] = Read-CodexMeta $file.FullName }
	foreach ($id in $Codex) {
		if ($id -notmatch $sessionPattern) { $notes.Add("Codex ``$id``: это не ID сессии."); continue }
		$main = @($rollouts | Where-Object { $_.Name.EndsWith("-$id.jsonl", [StringComparison]::OrdinalIgnoreCase) })[0]
		if (-not $main) { $notes.Add("Codex ``$id``: файла сессии нет или он не менялся с начала."); continue }
		$short = $id.Substring(0, 8)
		$models = Measure-CodexRollout $main.FullName
		if ($models.Count) { Add-Rows "Codex $short" $models } else { $notes.Add("Codex ``$id``: ходов с начала нет.") }
		# The subagents of the session and of its subagents.
		$parents = [System.Collections.Generic.List[string]]@($id)
		for ($i = 0; $i -lt $parents.Count; $i++) {
			foreach ($file in $rollouts) {
				$meta = $metas[$file.FullName]
				if (-not $meta -or [string]$meta.parent_thread_id -ne $parents[$i]) { continue }
				$parents.Add([string]$meta.id)
				$models = Measure-CodexRollout $file.FullName
				if (-not $models.Count) { continue }
				$kind = if ($meta.agent_nickname) { $meta.agent_nickname } elseif ($meta.thread_source) { $meta.thread_source } else { ([string]$meta.id).Substring(0, 8) }
				Add-Rows "Codex $short, субагент: $kind" $models
			}
		}
	}
}

# The runs of Gemini of the round of a work (Common\GeminiImpl.ps1): their status files in Review, each run a call, with
# its tokens. In the usage of agy the total is the input and the output: the input has no cache read, and the output
# has the thinking. A run without tokens, such as one without the quota, does not count.
if ($PSCmdlet.ParameterSetName -eq 'Work') {
	foreach ($file in @(Get-ChildItem -Path (Join-Path $Folder 'Review\*_Gemini.json') -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
		$run = try { [IO.File]::ReadAllText($file.FullName) | ConvertFrom-Json -DateKind String } catch { $null }
		if (-not $run.usage -or -not [long]$run.usage.total -or -not $run.startedAt) { continue }
		$at = ConvertTo-UtcTime ([string]$run.startedAt)
		if ($at -lt $sinceTime) { continue }
		$models = [ordered]@{}
		$read = [long]$run.usage.cacheRead
		Add-Usage $models ([string]$run.model) $at ([long]$run.usage.input) $read 0 ([long]$run.usage.output)
		if ($run.endedAt) { $models[[string]$run.model].last = ConvertTo-UtcTime ([string]$run.endedAt) }
		$what = $file.BaseName -replace '_Gemini$', '' -replace '^Check', 'проверка решений ' -replace '^Pass', 'проход ревью '
		Add-Rows "Gemini, $what" $models
	}
}

# Millions, or thousands below a million: the output of a session is often some thousands of tokens.
function Format-Tokens {
	param([long]$Count)
	# The invariant culture: with the format of Russia, -f would give 3,0M.
	if ($Count -ge 1000000) { [string]::Format([cultureinfo]::InvariantCulture, '{0:0.0}M', $Count / 1000000.0) } else { [string]::Format([cultureinfo]::InvariantCulture, '{0:0.0}K', $Count / 1000.0) }
}

$lines = [System.Collections.Generic.List[string]]::new()
$lines.Add("# $title")
$lines.Add('')
$sinceText = if ($sinceTime -gt [datetime]::MinValue.ToUniversalTime().AddYears(1)) { "С $($sinceTime.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture)) UTC." } else { 'За всё время сессий.' }
$names = @(@($Claude | ForEach-Object { 'Claude `' + $_ + '`' }) + @($Codex | ForEach-Object { 'Codex `' + $_ + '`' })) -join ', '
$cached = @(@(if ($Codex.Count) { 'Codex' }) + @(if (@($rows | Where-Object { $_.Name.StartsWith('Gemini') }).Count) { 'Gemini' })) -join ' и '
$lines.Add("$sinceText Сессии: $names.$(if ($cached) { " Вход $cached — без кэша, который стоит в чтении кэша." })")
$lines.Add('')
if ($rows.Count) {
	$lines.Add('| Кто | Модель | Вызовов | Чтение кэша | Запись кэша | Вход | Выход | Время, UTC |')
	$lines.Add('| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |')
	foreach ($row in $rows) {
		# The end has its date when it is another day.
		$endFormat = if ($row.Usage.first.Date -eq $row.Usage.last.Date) { 'HH:mm' } else { 'MM-dd HH:mm' }
		$time = "$($row.Usage.first.ToString('MM-dd HH:mm', [cultureinfo]::InvariantCulture))–$($row.Usage.last.ToString($endFormat, [cultureinfo]::InvariantCulture))"
		$lines.Add("| $($row.Name -replace '\|', '/') | $($row.Model) | $($row.Usage.calls) | $(Format-Tokens $row.Usage.read) | $(Format-Tokens $row.Usage.write) | $(Format-Tokens $row.Usage.input) | $(Format-Tokens $row.Usage.output) | $time |")
	}
	$lines.Add('')
	$lines.Add('Всего по моделям:')
	$lines.Add('')
	foreach ($group in @($rows | Group-Object Model)) {
		$sum = { param($Key) [long](@($group.Group | ForEach-Object { $_.Usage[$Key] }) | Measure-Object -Sum).Sum }
		$lines.Add("- $($group.Name): вызовов $(& $sum 'calls'), чтение кэша $(Format-Tokens (& $sum 'read')), запись кэша $(Format-Tokens (& $sum 'write')), вход $(Format-Tokens (& $sum 'input')), выход $(Format-Tokens (& $sum 'output')).")
	}
} else {
	$lines.Add('Вызовов нет.')
}
foreach ($note in $notes) { $lines.Add(''); $lines.Add($note) }
$text = ($lines -join "`n") + "`n"
if ($Out) { [IO.File]::WriteAllText([IO.Path]::GetFullPath($Out), $text, [Text.UTF8Encoding]::new($false)) }
[Console]::Out.Write($text)
exit 0
