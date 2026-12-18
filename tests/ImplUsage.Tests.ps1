# Common\ImplUsage.ps1 on synthetic transcripts and rollouts: the round of a work (a turn before the round, a turn in two
# rows, and a subagent with its description), the same round with the format of Russia (the numbers keep the point), a
# Codex rollout that another process holds open for writing, a fork of a Claude session (the copies of the rows of the
# earlier session do not count for the fork), a Claude session that continues (more session_id values: all its rows
# count), and a Codex subagent (a rollout whose session_meta names the session as parent_thread_id).
# A scratch copy of ImplUsage.ps1, with CLAUDE_CONFIG_DIR and CODEX_HOME set to scratch folders of the root. The writer of
# the held rollout is a child PowerShell process, so that the script under test reads it from another process, as from a
# running Codex.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'ImplUsage'
$environment = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts') -Paths 'Common\ImplUsage.ps1'
$usage = Join-Path $copy 'Common\ImplUsage.ps1'
$codexDay = Join-Path $environment.Codex 'sessions\2026\11\28'
$null = New-Item -ItemType Directory -Force $codexDay

# The rows of a table of ImplUsage without the header.
function Get-UsageRows { param([string]$Text) @($Text -split "`n" | Where-Object { $_ -match '^\| (Claude|Codex|Gemini)[ ,]' }) }
# Runs ImplUsage. Returns the exit code, the output, and the rows of its table.
function Invoke-Usage {
	param([string[]]$Arguments)
	$run = Invoke-TestScript -Script $usage -Arguments $Arguments
	[pscustomobject]@{ Code = $run.Code; Text = $run.Text; Rows = Get-UsageRows $run.Text }
}
# A row of an assistant turn of a Claude transcript, with more fields at the top, such as requestSessionId.
function New-ClaudeRow {
	param([string]$Id, [string]$At, [long]$Read, [long]$Write, [long]$Out, [string]$Model = 'claude-opus-5-5', [System.Collections.IDictionary]$More)
	$row = [ordered]@{ type = 'assistant'; timestamp = $At; message = [ordered]@{ id = $Id; model = $Model; usage = [ordered]@{ input_tokens = 1; cache_read_input_tokens = $Read; cache_creation_input_tokens = $Write; output_tokens = $Out } } }
	if ($More) { foreach ($key in $More.Keys) { $row[$key] = $More[$key] } }
	ConvertTo-Json -Compress -Depth 5 $row
}
# The first row of a Codex rollout, and a row of the usage of one response of the model. The input includes the cached part.
function New-CodexMeta {
	param([string]$Id, [string]$Parent, [string]$Nickname)
	$payload = [ordered]@{ id = $Id }
	if ($Parent) { $payload.parent_thread_id = $Parent }
	if ($Nickname) { $payload.agent_nickname = $Nickname }
	ConvertTo-Json -Compress -Depth 5 ([ordered]@{ timestamp = '2026-11-28T10:00:00Z'; type = 'session_meta'; payload = $payload })
}
function New-CodexUsage {
	param([string]$At, [long]$Total, [long]$Cached, [long]$Out)
	ConvertTo-Json -Compress -Depth 5 ([ordered]@{ timestamp = $At; type = 'token_usage_record'; payload = [ordered]@{ usage = [ordered]@{ input_tokens = $Total; cached_input_tokens = $Cached; cache_write_input_tokens = 0; output_tokens = $Out } } })
}
function New-CodexModel { param([string]$Model) "{`"timestamp`":`"2026-11-28T10:00:01Z`",`"type`":`"turn_context`",`"payload`":{`"model`":`"$Model`"}}" }
function Write-Lines { param([string]$Path, [string[]]$Lines) $null = New-Item -ItemType Directory -Force (Split-Path -Parent $Path); Set-Content -LiteralPath $Path -Value $Lines -Encoding utf8 }

$case = 'the round of a work'
$id = '11111111-2222-3333-4444-555555555555'
$project = Join-Path $environment.Claude 'projects\D--x'
$work = Join-Path $root 'work'
$null = New-Item -ItemType Directory -Force $work
Set-Content -LiteralPath (Join-Path $work 'impl.json') -Value (ConvertTo-Json @{ round = 2; roundStartedAt = '2026-11-28T10:00:00Z'; sessions = @{ Claude = $id } }) -Encoding utf8
Write-Lines (Join-Path $project "$id.jsonl") @(
	New-ClaudeRow 'm0' '2026-11-28T09:00:00Z' 5000000 0 0
	New-ClaudeRow 'm1' '2026-11-28T10:05:00Z' 1000000 200000 3000
	New-ClaudeRow 'm1' '2026-11-28T10:05:01Z' 1000000 200000 3000
	'{"type":"user","message":{"content":"x"}}'
	New-ClaudeRow 'm2' '2026-11-28T10:30:00Z' 2000000 0 1000
)
Write-Lines (Join-Path $project "$id\subagents\agent-abc.jsonl") @(
	New-ClaudeRow 's1' '2026-11-28T10:10:00Z' 3000000 300000 50000 'claude-fable-5-2'
	New-ClaudeRow 's2' '2026-11-28T10:20:00Z' 4000000 0 40000 'claude-fable-5-2'
)
Set-Content -LiteralPath (Join-Path $project "$id\subagents\agent-abc.meta.json") -Value '{"description":"Приёмка 1","model":"fable"}' -Encoding utf8
$mainRow = '| Claude 11111111 | claude-opus-5-5 | 2 | 3.0M | 200.0K | 0.0K | 4.0K | 11-28 10:05–10:30 |'
$subagentRow = '| Claude 11111111, субагент: Приёмка 1 | claude-fable-5-2 | 2 | 7.0M | 300.0K | 0.0K | 90.0K | 11-28 10:10–10:20 |'
$usageFile = Join-Path $work 'Usage.md'
function Read-UsageFile { if (Test-Path -LiteralPath $usageFile -PathType Leaf) { [IO.File]::ReadAllText($usageFile) } else { '' } }
$r = Invoke-Usage @('-Folder', $work)
Assert-Test "$case`: exit 0" ($r.Code -eq 0) $r.Text
Assert-Test "$case`: the session since the round, each message once" ($r.Rows -contains $mainRow) $r.Text
Assert-Test "$case`: the subagent by its description" ($r.Rows -contains $subagentRow) $r.Text
$written = Read-UsageFile
Assert-Test "$case`: Usage.md" ($written.StartsWith('# Расход раунда 2') -and $written.Contains($mainRow)) $written

# The runs of Gemini of the round, from their status files, in the form of a real run: the total is the input and the
# output, the cache read is beside the input, and the output has the thinking. A run before the round and a run without
# tokens do not count.
$case = 'the runs of Gemini'
$null = New-Item -ItemType Directory -Force (Join-Path $work 'Review')
$runUsage = [ordered]@{ input = 200000; output = 10000; thinking = 8000; cacheRead = 3000000; total = 210000 }
Set-Content -LiteralPath (Join-Path $work 'Review\Check1_Gemini.json') -Value (ConvertTo-Json -Depth 4 ([ordered]@{ state = 'done'; model = 'gemini-4-neon-high'; startedAt = '2026-11-28T10:40:00Z'; endedAt = '2026-11-28T10:52:00Z'; usage = $runUsage })) -Encoding utf8
Set-Content -LiteralPath (Join-Path $work 'Review\Pass1_Gemini.json') -Value (ConvertTo-Json -Depth 4 ([ordered]@{ state = 'skipped'; model = 'gemini-4-neon-high'; startedAt = '2026-11-28T11:00:00Z'; usage = $null })) -Encoding utf8
Set-Content -LiteralPath (Join-Path $work 'Review\Pass9_Gemini.json') -Value (ConvertTo-Json -Depth 4 ([ordered]@{ state = 'done'; model = 'gemini-4-neon-high'; startedAt = '2026-11-28T09:00:00Z'; endedAt = '2026-11-28T09:10:00Z'; usage = $runUsage })) -Encoding utf8
$r = Invoke-Usage @('-Folder', $work)
$geminiRow = '| Gemini, проверка решений 1 | gemini-4-neon-high | 1 | 3.0M | 0.0K | 200.0K | 10.0K | 11-28 10:40–10:52 |'
Assert-Test "$case`: exit 0" ($r.Code -eq 0) $r.Text
Assert-Test "$case`: the run of the round, with its time" ($r.Rows -contains $geminiRow) $r.Text
Assert-Test "$case`: only that run, beside the sessions" ($r.Rows.Count -eq 3 -and $r.Rows -contains $mainRow) $r.Text
Assert-Test "$case`: its input without the cache" ($r.Text.Contains('Вход Gemini — без кэша')) $r.Text
Assert-Test "$case`: its model in the sums" ($r.Text.Contains('- gemini-4-neon-high: вызовов 1, чтение кэша 3.0M, запись кэша 0.0K, вход 200.0K, выход 10.0K.')) $r.Text
Remove-Item -LiteralPath (Join-Path $work 'Review') -Recurse -Force

$case = 'the format of Russia'
# The same round in a child process whose culture is ru-RU, where -f writes a decimal comma: the probe shows that.
Remove-Item -LiteralPath $usageFile
$command = "[cultureinfo]::CurrentCulture = 'ru-RU'; 'probe ' + ('{0:0.0}' -f 3.0); & '$($usage.Replace("'", "''"))' -Folder '$($work.Replace("'", "''"))'; exit `$LASTEXITCODE"
$output = @(& $testPwsh -NoProfile -NonInteractive -Command $command 2>&1 | ForEach-Object { "$_" })
$code = $LASTEXITCODE
$text = ConvertTo-TestText ($output -join "`n")
$rows = Get-UsageRows $text
Assert-Test "$case`: the culture of the child process writes a decimal comma" ($output -contains 'probe 3,0') $text
Assert-Test "$case`: exit 0" ($code -eq 0) $text
Assert-Test "$case`: the rows keep the decimal point" ($rows -contains $mainRow -and $rows -contains $subagentRow) $text
$written = Read-UsageFile
Assert-Test "$case`: Usage.md keeps the decimal point" ($written.Contains($mainRow) -and $written.Contains('- claude-opus-5-5: вызовов 2, чтение кэша 3.0M')) $written

$case = 'a rollout that another process writes'
$id = '01a2aaaa-bbbb-7ccc-8ddd-eeeeeeeeeeee'
$rollout = Join-Path $codexDay "rollout-2026-11-28T10-00-00-$id.jsonl"
Write-Lines $rollout @((New-CodexMeta $id), (New-CodexModel 'gpt-test'), (New-CodexUsage '2026-11-28T10:00:02Z' 1000 800 50))
# The writer holds the file open for writing, with the share mode of a log writer, until the test stops it.
$hold = Join-Path $root 'hold.txt'
$writer = Start-Process $testPwsh -PassThru -WindowStyle Hidden -ArgumentList @('-NoProfile', '-NonInteractive', '-Command', "`$s = [IO.FileStream]::new('$rollout', 'Open', 'Write', 'ReadWrite, Delete'); Set-Content -LiteralPath '$hold' -Value held; Start-Sleep -Seconds 120; `$s.Dispose()")
try {
	$watch = [Diagnostics.Stopwatch]::StartNew()
	while (-not (Test-Path -LiteralPath $hold) -and $watch.Elapsed.TotalSeconds -lt 30) { Start-Sleep -Milliseconds 200 }
	$plain = try { $reader = [IO.StreamReader]::new($rollout); $reader.Dispose(); 'opened' } catch { "failed: $($_.Exception.InnerException.Message)" }
	Assert-Test "$case`: the writer holds the file, and a plain StreamReader cannot open it" ((Test-Path -LiteralPath $hold) -and $plain.StartsWith('failed')) $plain
	$r = Invoke-Usage @('-Codex', $id)
	Assert-Test "$case`: exit 0" ($r.Code -eq 0) $r.Text
	Assert-Test "$case`: 1 call, 0.8K cache read, 0.2K input, 0.1K output" ($r.Rows -contains '| Codex 01a2aaaa | gpt-test | 1 | 0.8K | 0.0K | 0.2K | 0.1K | 11-28 10:00–10:00 |') $r.Text
} finally {
	Stop-Process -Id $writer.Id -ErrorAction SilentlyContinue
	$writer.WaitForExit(10000) | Out-Null
}

$case = 'a fork of a Claude session'
# The fork copies the rows of the earlier session, with the same message IDs and the requestSessionId of that session.
$earlier = 'aaaaaaaa-1111-2222-3333-444444444444'
$fork = 'bbbbbbbb-1111-2222-3333-444444444444'
$project = Join-Path $environment.Claude 'projects\D--fork'
$earlierRows = @(
	New-ClaudeRow 'msg_o1' '2026-11-28T11:00:00Z' 1000000 100000 1000
	New-ClaudeRow 'msg_o2' '2026-11-28T11:10:00Z' 2000000 0 2000
)
Write-Lines (Join-Path $project "$earlier.jsonl") $earlierRows
$copied = [ordered]@{ requestSessionId = $earlier }
Write-Lines (Join-Path $project "$fork.jsonl") @(
	New-ClaudeRow 'msg_o1' '2026-11-28T11:00:00Z' 1000000 100000 1000 -More $copied
	New-ClaudeRow 'msg_o2' '2026-11-28T11:10:00Z' 2000000 0 2000 -More $copied
	New-ClaudeRow 'msg_f1' '2026-11-28T11:20:00Z' 500000 50000 3000
	New-ClaudeRow 'msg_f2' '2026-11-28T11:30:00Z' 600000 0 4000
)
$forkRow = '| Claude bbbbbbbb | claude-opus-5-5 | 2 | 1.1M | 50.0K | 0.0K | 7.0K | 11-28 11:20–11:30 |'
$r = Invoke-Usage @('-Claude', $fork)
Assert-Test "$case`: exit 0" ($r.Code -eq 0) $r.Text
Assert-Test "$case`: only the own rows of the fork count" ($r.Rows.Count -eq 1 -and $r.Rows -contains $forkRow) $r.Text
# The fork first: the copies count once, for the earlier session.
$r = Invoke-Usage @('-Claude', "$fork,$earlier")
Assert-Test "$case`: with the earlier session, exit 0" ($r.Code -eq 0) $r.Text
Assert-Test "$case`: with the earlier session, each session its own rows" ($r.Rows.Count -eq 2 -and $r.Rows -contains $forkRow -and $r.Rows -contains '| Claude aaaaaaaa | claude-opus-5-5 | 2 | 3.0M | 100.0K | 0.0K | 3.0K | 11-28 11:00–11:10 |') $r.Text

$case = 'a Claude session that continues'
# Each run of the session has its own session_id, and the rows have no requestSessionId.
$continued = 'cccccccc-1111-2222-3333-444444444444'
Write-Lines (Join-Path $environment.Claude "projects\D--continued\$continued.jsonl") @(
	New-ClaudeRow 'msg_c1' '2026-11-28T12:00:00Z' 1000000 10000 1000 -More ([ordered]@{ session_id = 'c1c1c1c1-0000-0000-0000-000000000001' })
	New-ClaudeRow 'msg_c2' '2026-11-28T12:30:00Z' 1000000 20000 1000 -More ([ordered]@{ session_id = 'c2c2c2c2-0000-0000-0000-000000000002' })
	New-ClaudeRow 'msg_c3' '2026-11-28T13:00:00Z' 1000000 30000 1000 -More ([ordered]@{ session_id = 'c3c3c3c3-0000-0000-0000-000000000003' })
)
$r = Invoke-Usage @('-Claude', $continued)
Assert-Test "$case`: exit 0" ($r.Code -eq 0) $r.Text
Assert-Test "$case`: all rows count" ($r.Rows.Count -eq 1 -and $r.Rows -contains '| Claude cccccccc | claude-opus-5-5 | 3 | 3.0M | 60.0K | 0.0K | 3.0K | 11-28 12:00–13:00 |') $r.Text

$case = 'a Codex subagent'
# The subagent names the session as parent_thread_id; a subagent of another session does not count.
$session = '01b2bbbb-bbbb-7ccc-8ddd-eeeeeeeeeeee'
$subagent = '01c3cccc-bbbb-7ccc-8ddd-eeeeeeeeeeee'
$stranger = '01d4dddd-bbbb-7ccc-8ddd-eeeeeeeeeeee'
Write-Lines (Join-Path $codexDay "rollout-2026-11-28T10-01-00-$session.jsonl") @((New-CodexMeta $session), (New-CodexModel 'gpt-test'), (New-CodexUsage '2026-11-28T10:01:00Z' 1000 600 100))
Write-Lines (Join-Path $codexDay "rollout-2026-11-28T10-05-00-$subagent.jsonl") @((New-CodexMeta $subagent $session 'Reviewer'), (New-CodexModel 'gpt-sub'), (New-CodexUsage '2026-11-28T10:05:00Z' 2000 1500 200), (New-CodexUsage '2026-11-28T10:06:00Z' 3000 2500 300))
Write-Lines (Join-Path $codexDay "rollout-2026-11-28T10-07-00-$stranger.jsonl") @((New-CodexMeta $stranger '01e5eeee-bbbb-7ccc-8ddd-eeeeeeeeeeee' 'Other'), (New-CodexModel 'gpt-sub'), (New-CodexUsage '2026-11-28T10:07:00Z' 9000 0 900))
$r = Invoke-Usage @('-Codex', $session)
Assert-Test "$case`: exit 0" ($r.Code -eq 0) $r.Text
Assert-Test "$case`: the session" ($r.Rows -contains '| Codex 01b2bbbb | gpt-test | 1 | 0.6K | 0.0K | 0.4K | 0.1K | 11-28 10:01–10:01 |') $r.Text
Assert-Test "$case`: the subagent by its nickname" ($r.Rows -contains '| Codex 01b2bbbb, субагент: Reviewer | gpt-sub | 2 | 4.0K | 0.0K | 1.0K | 0.5K | 11-28 10:05–10:06 |') $r.Text
Assert-Test "$case`: only the session and its subagent" ($r.Rows.Count -eq 2 -and -not $r.Text.Contains('Other')) $r.Text

Complete-Test
