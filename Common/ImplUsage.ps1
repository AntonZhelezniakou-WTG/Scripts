# The tokens and the time of the current round of a work of Impl: the turns of the Claude session of the work since the
# start of the round, and of its subagents, each with its model, from the transcripts of Claude Code. An important work
# (Impl -Important) records them for the summary of the round. Writes Usage.md into the folder of the work and shows it.
#
#   ImplUsage -Folder <folder of the work>
#
# Only the current Claude session of the work counts (sessions.Claude of impl.json): an earlier session of the same round,
# such as before a restart of Impl with -Fresh, does not. Codex does not count.
[CmdletBinding()]
param(
	[Parameter(Mandatory)]
	[string]$Folder
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

trap {
	[Console]::Error.WriteLine("ImplUsage: $($_.Exception.Message)")
	exit 1
}

$Folder = [IO.Path]::GetFullPath($Folder)
$stateFile = Join-Path $Folder 'impl.json'
if (-not (Test-Path -LiteralPath $stateFile -PathType Leaf)) { throw "$Folder is not the folder of a work of Impl: it has no impl.json." }
$state = [IO.File]::ReadAllText($stateFile) | ConvertFrom-Json -DateKind String
$id = [string]$state.sessions.Claude
if ($id -notmatch '^[0-9A-Fa-f-]{36}$') { throw 'The work has no Claude session.' }
$since = [datetime]::Parse([string]$state.roundStartedAt, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime()
$projects = Join-Path $(if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HOME '.claude' }) 'projects'
# Claude keeps a session in the project of the folder where it started, also when it continues in another folder.
$main = Get-ChildItem -Path (Join-Path $projects "*\$id.jsonl") -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1
if (-not $main) { throw "Claude has no transcript of the session $id in $projects." }

# The tokens of the assistant turns of a transcript since the start of the round, by model. A turn with more blocks has
# more rows with the same message ID: it counts once.
function Measure-Transcript {
	param([string]$Path)
	$seen = [System.Collections.Generic.HashSet[string]]::new()
	$models = [ordered]@{}
	# A StreamReader in try/finally: a foreach over ReadLines would keep the file open after an exception.
	$reader = [IO.StreamReader]::new($Path)
	try {
		while ($null -ne ($line = $reader.ReadLine())) {
			if (-not $line.Contains('"assistant"') -or -not $line.Contains('"usage"')) { continue }
			$row = try { $line | ConvertFrom-Json -DateKind String } catch { continue }
			if ($row.type -ne 'assistant' -or -not $row.message.usage) { continue }
			$at = try { [datetime]::Parse([string]$row.timestamp, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind).ToUniversalTime() } catch { continue }
			if ($at -lt $since) { continue }
			if ($row.message.id -and -not $seen.Add([string]$row.message.id)) { continue }
			$model = if ($row.message.model) { [string]$row.message.model } else { '?' }
			if (-not $models.Contains($model)) { $models[$model] = [ordered]@{ calls = 0; input = 0L; read = 0L; write = 0L; output = 0L; first = $at; last = $at } }
			$entry = $models[$model]
			$usage = $row.message.usage
			$entry.calls++
			$entry.input += [long]$usage.input_tokens
			$entry.read += [long]$usage.cache_read_input_tokens
			$entry.write += [long]$usage.cache_creation_input_tokens
			$entry.output += [long]$usage.output_tokens
			$entry.last = $at
		}
	} finally {
		$reader.Dispose()
	}
	$models
}

function Format-Tokens {
	param([long]$Count)
	'{0:0.0}M' -f ($Count / 1000000.0)
}

$rows = [System.Collections.Generic.List[object]]::new()
$models = Measure-Transcript $main.FullName
foreach ($model in $models.Keys) { $rows.Add([pscustomobject]@{ Name = 'Основная сессия'; Model = $model; Usage = $models[$model] }) }
$subagents = @(Get-ChildItem -Path (Join-Path $projects "*\$id\subagents\agent-*.jsonl") -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc)
foreach ($file in $subagents) {
	$models = Measure-Transcript $file.FullName
	if (-not $models.Count) { continue }
	$metaFile = [IO.Path]::ChangeExtension($file.FullName, '.meta.json')
	$meta = if (Test-Path -LiteralPath $metaFile -PathType Leaf) { try { [IO.File]::ReadAllText($metaFile) | ConvertFrom-Json } catch { $null } }
	$name = if ($meta.description) { "Субагент: $($meta.description)" } else { "Субагент $($file.BaseName)" }
	foreach ($model in $models.Keys) { $rows.Add([pscustomobject]@{ Name = $name; Model = $model; Usage = $models[$model] }) }
}

$lines = [System.Collections.Generic.List[string]]::new()
$lines.Add("# Расход раунда $(if ($state.round) { $state.round } else { 1 })")
$lines.Add('')
$lines.Add("С начала раунда, $($since.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture)) UTC. Сессия Claude ``$id``; Codex не учтён.")
$lines.Add('')
$lines.Add('| Кто | Модель | Вызовов | Чтение кэша | Запись кэша | Вход | Выход | Время, UTC |')
$lines.Add('| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |')
foreach ($row in $rows) {
	$time = "$($row.Usage.first.ToString('MM-dd HH:mm', [cultureinfo]::InvariantCulture))–$($row.Usage.last.ToString('HH:mm', [cultureinfo]::InvariantCulture))"
	$lines.Add("| $($row.Name -replace '\|', '/') | $($row.Model) | $($row.Usage.calls) | $(Format-Tokens $row.Usage.read) | $(Format-Tokens $row.Usage.write) | $(Format-Tokens $row.Usage.input) | $(Format-Tokens $row.Usage.output) | $time |")
}
$lines.Add('')
$lines.Add('Всего по моделям:')
$lines.Add('')
foreach ($group in @($rows | Group-Object Model)) {
	$sum = { param($Key) [long](@($group.Group | ForEach-Object { $_.Usage[$Key] }) | Measure-Object -Sum).Sum }
	$lines.Add("- $($group.Name): чтение кэша $(Format-Tokens (& $sum 'read')), запись кэша $(Format-Tokens (& $sum 'write')), вход $(Format-Tokens (& $sum 'input')), выход $(Format-Tokens (& $sum 'output')).")
}
$text = ($lines -join "`n") + "`n"
$path = Join-Path $Folder 'Usage.md'
[IO.File]::WriteAllText($path, $text, [Text.UTF8Encoding]::new($false))
[Console]::Out.Write($text)
exit 0
