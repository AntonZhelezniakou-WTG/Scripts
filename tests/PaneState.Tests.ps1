# Common\PaneState.ps1: the turn of an agent from the end of its session file (Claude transcripts and Codex rollouts),
# the search of the session files, and the watch of a tab (the note of the line State, Your turn, the phase of a work,
# the State of an exchange file, the agents of a review from run.json, and the ring of the bell). Synthetic session
# files in scratch CLAUDE_CONFIG_DIR and CODEX_HOME; the test loads the script into its own process.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'PaneState'
$folders = Set-TestEnvironment $root
. (Join-Path $testScripts 'Common\PaneState.ps1')

$claudeId = '11111111-1111-4111-8111-111111111111'
$codexId = '01a20000-2222-7333-8444-555555555555'
$project = Join-Path $folders.Claude 'projects\D--work'
$null = New-Item -ItemType Directory -Force $project
$transcript = Join-Path $project "$claudeId.jsonl"
$day = Join-Path $folders.Codex "sessions\$((Get-Date).ToString('yyyy\\MM\\dd', [cultureinfo]::InvariantCulture))"
$null = New-Item -ItemType Directory -Force $day
$rollout = Join-Path $day "rollout-2026-11-29T10-00-00-$codexId.jsonl"

function Write-Rows { param([string]$Path, [object[]]$Rows) [IO.File]::WriteAllText($Path, ((@($Rows | ForEach-Object { if ($_ -is [string]) { $_ } else { ConvertTo-Json -Compress -Depth 8 $_ } })) -join "`n") + "`n") }
function Add-Rows { param([string]$Path, [object[]]$Rows) [IO.File]::AppendAllText($Path, ((@($Rows | ForEach-Object { if ($_ -is [string]) { $_ } else { ConvertTo-Json -Compress -Depth 8 $_ } })) -join "`n") + "`n") }
# Rows of a Claude transcript.
function Get-ClaudeRow {
	param([string]$Type, [string]$Stop, [object]$Content, [string]$Subtype, [string]$At = '2026-11-29T10:00:00Z', [switch]$Sidechain, [switch]$Meta, [switch]$Summary)
	$row = [ordered]@{ parentUuid = 'p'; isSidechain = [bool]$Sidechain; type = $Type; timestamp = $At; uuid = [guid]::NewGuid().ToString() }
	if ($Type -eq 'system') { $row.subtype = $Subtype }
	if ($Type -eq 'assistant') { $row.message = [ordered]@{ id = "msg_$([guid]::NewGuid().ToString('N'))"; role = 'assistant'; stop_reason = $Stop; content = @($Content) } }
	if ($Type -eq 'user') { $row.message = [ordered]@{ role = 'user'; content = $Content } }
	if ($Meta) { $row.isMeta = $true }
	if ($Summary) { $row.isCompactSummary = $true }
	$row
}
function Get-ToolUse { [ordered]@{ type = 'tool_use'; id = 'toolu_1'; name = 'Bash'; input = @{ command = 'x' } } }
function Get-CodexRow { param([string]$Type, [string]$At = '2026-11-29T10:00:00.000Z') "{`"timestamp`":`"$At`",`"type`":`"event_msg`",`"payload`":{`"type`":`"$Type`",`"turn_id`":`"t`"}}" }
$cost = '{"type":"cost-state","sessionId":"x","total":1}'
$now = (Get-Date).ToUniversalTime().ToString('o', [cultureinfo]::InvariantCulture)
# The result of a tool that started a background task, as Claude Code writes it: a command with run_in_background, and
# an asynchronous subagent.
$background = '{"type":"user","isSidechain":false,"timestamp":"2026-11-29T10:00:00Z","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"toolu_1","content":"running"}]},"toolUseResult":{"stdout":"","interrupted":false,"backgroundTaskId":"bg1"}}'
$subagent = '{"type":"user","isSidechain":false,"timestamp":"2026-11-29T10:00:00Z","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"toolu_1","content":"launched"}]},"toolUseResult":{"isAsync":true,"status":"async_launched","agentId":"agent1"}}'
# The row that tells the end of a background task, or an event of a Monitor (Status empty, Event its text). Result: the
# result of a subagent, which can name other tasks.
function Get-Notification {
	param([string[]]$Id, [string]$Status = 'completed', [string]$Event, [string]$Result)
	$head = (@($Id | ForEach-Object { "<task-id>$_</task-id>" }) -join '') + $(if ($Status) { "`n<status>$Status</status>" }) + $(if ($Event) { "`n<event>$Event</event>" })
	$text = "<task-notification>`n$head`n<summary>s</summary>$(if ($Result) { "`n<result>$Result</result>" })`n</task-notification>"
	ConvertTo-Json -Compress -Depth 6 ([ordered]@{ type = 'user'; isSidechain = $false; timestamp = '2026-11-29T10:01:00Z'; origin = [ordered]@{ kind = 'task-notification'; producer = 'session-task' }; message = [ordered]@{ role = 'user'; content = $text } })
}
# The result of TaskStop, which gives no notification.
$stopped = '{"type":"user","isSidechain":false,"timestamp":"2026-11-29T10:00:30Z","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"toolu_s","content":"stopped"}]},"toolUseResult":{"message":"Successfully stopped task: bg1 (sleep)","task_id":"bg1","task_type":"local_bash"}}'
# The start of a Monitor: Timeout in milliseconds from Start.
function Get-MonitorStart {
	param([string]$Start = $now, [long]$Timeout = 1800000, [string]$Persistent = 'false')
	"{`"type`":`"user`",`"isSidechain`":false,`"timestamp`":`"$Start`",`"message`":{`"role`":`"user`",`"content`":[{`"type`":`"tool_result`",`"tool_use_id`":`"toolu_m`",`"content`":`"watching`"}]},`"toolUseResult`":{`"taskId`":`"mon1`",`"timeoutMs`":$Timeout,`"persistent`":$Persistent}}"
}
# The end of a turn in the process of Claude Code with this session_id.
function Get-ProcessEnd {
	param([string]$Process)
	"{`"type`":`"assistant`",`"isSidechain`":false,`"timestamp`":`"2026-11-29T10:00:00Z`",`"session_id`":`"$Process`",`"message`":{`"role`":`"assistant`",`"stop_reason`":`"end_turn`",`"content`":[{`"type`":`"text`",`"text`":`"x`"}]}}"
	"{`"type`":`"system`",`"subtype`":`"turn_duration`",`"isSidechain`":false,`"timestamp`":`"2026-11-29T10:00:00Z`",`"session_id`":`"$Process`"}"
}
$backgroundOfProcess = '{"type":"user","isSidechain":false,"timestamp":"2026-11-29T10:00:00Z","session_id":"proc-a","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"toolu_1","content":"running"}]},"toolUseResult":{"stdout":"","interrupted":false,"backgroundTaskId":"bg2"}}'
$turnEnd = @((Get-ClaudeRow assistant 'end_turn' @{ type = 'text'; text = 'I wait' }), (Get-ClaudeRow system -Subtype 'turn_duration'))

# ---- The turn of Claude ----
$cases = @(
	@{ What = 'a tool call works'; Rows = @((Get-ClaudeRow user -Content 'do it'), (Get-ClaudeRow assistant 'tool_use' (Get-ToolUse))); State = 'working' }
	@{ What = 'a tool result works'; Rows = @((Get-ClaudeRow assistant 'tool_use' (Get-ToolUse)), (Get-ClaudeRow user -Content @(@{ type = 'tool_result'; tool_use_id = 'toolu_1'; content = 'ok' }))); State = 'working' }
	@{ What = 'turn_duration waits, also with rows of the cost after it'; Rows = @((Get-ClaudeRow assistant 'end_turn' @{ type = 'text'; text = 'done' }), (Get-ClaudeRow system -Subtype 'turn_duration' -At '2026-11-29T10:05:00Z'), $cost); State = 'waiting'; Since = '2026-11-29T10:05:00Z' }
	@{ What = 'an old end_turn waits without turn_duration'; Rows = @((Get-ClaudeRow user -Content 'q'), (Get-ClaudeRow assistant 'end_turn' @{ type = 'text'; text = 'a' })); State = 'waiting' }
	@{ What = 'a new end_turn without turn_duration works: the hooks of Stop run'; Rows = @((Get-ClaudeRow user -Content 'q'), (Get-ClaudeRow assistant 'end_turn' @{ type = 'text'; text = 'a' } -At $now)); State = 'working' }
	@{ What = 'a hook of Stop that keeps Claude working'; Rows = @((Get-ClaudeRow assistant 'end_turn' @{ type = 'text'; text = 'a' }), (Get-ClaudeRow user -Content 'Stop hook feedback: answer the remarks' -Meta)); State = 'working' }
	@{ What = 'a question to the user waits'; Rows = @((Get-ClaudeRow user -Content 'q'), (Get-ClaudeRow assistant 'tool_use' @([ordered]@{ type = 'text'; text = 'which?' }, [ordered]@{ type = 'tool_use'; id = 'toolu_q'; name = 'AskUserQuestion'; input = @{} }))); State = 'waiting'; Reason = 'question' }
	@{ What = 'the answer to a question works'; Rows = @((Get-ClaudeRow assistant 'tool_use' @{ type = 'tool_use'; id = 'toolu_q'; name = 'AskUserQuestion'; input = @{} }), (Get-ClaudeRow user -Content @(@{ type = 'tool_result'; tool_use_id = 'toolu_q'; content = 'a' }))); State = 'working' }
	@{ What = 'the end of a turn with a background command waits for the task'; Rows = @((Get-ClaudeRow assistant 'tool_use' (Get-ToolUse)), $background, (Get-ClaudeRow assistant 'end_turn' @{ type = 'text'; text = 'I wait' }), (Get-ClaudeRow system -Subtype 'turn_duration')); State = 'background' }
	@{ What = 'the end of a turn with an asynchronous subagent waits for the task'; Rows = @((Get-ClaudeRow assistant 'tool_use' (Get-ToolUse)), $subagent, (Get-ClaudeRow assistant 'end_turn' @{ type = 'text'; text = 'I wait' }), (Get-ClaudeRow system -Subtype 'turn_duration')); State = 'background' }
	@{ What = 'the notification of the task works'; Rows = @($background, (Get-ClaudeRow system -Subtype 'turn_duration'), (Get-Notification 'bg1')); State = 'working' }
	@{ What = 'the end of a turn after the notification waits for the user'; Rows = @($background, $subagent, (Get-ClaudeRow system -Subtype 'turn_duration'), (Get-Notification 'bg1'), (Get-Notification 'agent1' 'failed'), (Get-ClaudeRow assistant 'end_turn' @{ type = 'text'; text = 'done' }), (Get-ClaudeRow system -Subtype 'turn_duration')); State = 'waiting' }
	@{ What = 'a task that TaskStop stopped does not run'; Rows = @($background, $stopped) + $turnEnd; State = 'waiting' }
	@{ What = 'a notification stopped with two tasks ends both'; Rows = @($background, $subagent, (Get-Notification 'bg1', 'agent1' 'stopped')) + $turnEnd; State = 'waiting' }
	@{ What = 'a task named in the result of a subagent still runs'; Rows = @($background, $subagent, (Get-Notification 'agent1' -Result '<task-id>bg1</task-id> done')) + $turnEnd; State = 'background' }
	@{ What = 'a Monitor runs'; Rows = @((Get-MonitorStart)) + $turnEnd; State = 'background' }
	@{ What = 'an event of a Monitor does not end it'; Rows = @((Get-MonitorStart), (Get-Notification 'mon1' -Status '' -Event 'State: DONE')) + $turnEnd; State = 'background' }
	@{ What = 'a Monitor that expired does not run'; Rows = @((Get-MonitorStart), (Get-Notification 'mon1' -Status '' -Event '[Monitor expired after 30m]')) + $turnEnd; State = 'waiting' }
	@{ What = 'a Monitor after its time does not run'; Rows = @((Get-MonitorStart '2026-11-29T09:00:00Z' 60000)) + $turnEnd; State = 'waiting' }
	@{ What = 'a persistent Monitor does not count'; Rows = @((Get-MonitorStart -Persistent 'true')) + $turnEnd; State = 'waiting' }
	@{ What = 'a task of an earlier process does not run'; Rows = @($backgroundOfProcess) + @(Get-ProcessEnd 'proc-b'); State = 'waiting' }
	@{ What = 'a task of the same process runs'; Rows = @($backgroundOfProcess) + @(Get-ProcessEnd 'proc-a'); State = 'background' }
	@{ What = 'a prompt after the end of a turn works'; Rows = @((Get-ClaudeRow system -Subtype 'turn_duration'), (Get-ClaudeRow user -Content 'next')); State = 'working' }
	@{ What = 'an interrupt waits'; Rows = @((Get-ClaudeRow assistant 'tool_use' (Get-ToolUse)), (Get-ClaudeRow user -Content @(@{ type = 'text'; text = '[Request interrupted by user for tool use]' }))); State = 'waiting'; Reason = 'interrupted' }
	@{ What = 'a slash command of the user waits'; Rows = @((Get-ClaudeRow system -Subtype 'turn_duration'), (Get-ClaudeRow user -Content '<command-name>/model</command-name>'), (Get-ClaudeRow system -Subtype 'local_command')); State = 'waiting' }
	@{ What = 'rows of a subagent, a meta row, a compact summary, and other system rows do not count'; Rows = @((Get-ClaudeRow assistant 'tool_use' (Get-ToolUse)), (Get-ClaudeRow assistant 'end_turn' @{ type = 'text'; text = 'sub' } -Sidechain), (Get-ClaudeRow user -Content 'meta' -Meta), (Get-ClaudeRow user -Content 'summary' -Summary), (Get-ClaudeRow system -Subtype 'away_summary')); State = 'working' }
	@{ What = 'a broken last row does not count'; Rows = @((Get-ClaudeRow system -Subtype 'turn_duration'), '{"type":"user","message":'); State = 'waiting' }
)
foreach ($case in $cases) {
	Write-Rows $transcript $case.Rows
	$turn = Get-AgentTurn 'Claude' $transcript
	$ok = $turn -and $turn.State -eq $case.State -and (-not $case.Since -or $turn.Since -eq (ConvertFrom-PaneTime $case.Since)) -and (-not $case.Reason -or $turn.Reason -eq $case.Reason)
	Assert-Test "Claude: $($case.What)" $ok "$($turn.State) $($turn.Reason) $($turn.Since)"
}
Write-Rows $transcript @($cost)
Assert-Test 'Claude: a file without a turn tells nothing' ($null -eq (Get-AgentTurn 'Claude' $transcript)) ''
# A row larger than the end that one read takes: the end tells nothing, and the watch keeps the turn that it saw before.
Write-Rows $transcript @((Get-ClaudeRow system -Subtype 'turn_duration'))
$large = New-PaneWatch -Agents @([pscustomobject]@{ Name = 'Claude'; Session = $claudeId })
$null = Update-PaneWatch $large -Now
Add-Rows $transcript @((Get-ClaudeRow user -Content @(@{ type = 'tool_result'; tool_use_id = 't'; content = ('x' * 3MB) })))
$turn = Get-AgentTurn 'Claude' $transcript
$null = Update-PaneWatch $large -Now
Assert-Test 'Claude: a row larger than the read tells nothing, and the watch keeps the turn' ($null -eq $turn -and $large.Turns['Claude'].State -eq 'waiting') "$($turn.State) / $($large.Turns['Claude'].State)"

# ---- The turn of Codex ----
foreach ($case in @(@('task_started', 'working'), @('task_complete', 'waiting'), @('turn_aborted', 'waiting'))) {
	Write-Rows $rollout @((Get-CodexRow 'task_started'), '{"timestamp":"2026-11-29T10:00:01.000Z","type":"event_msg","payload":{"type":"token_count"}}', (Get-CodexRow $case[0] '2026-11-29T10:02:00.000Z'), '{"timestamp":"2026-11-29T10:02:01.000Z","type":"event_msg","payload":{"type":"token_count"}}')
	$turn = Get-AgentTurn 'Codex' $rollout
	Assert-Test "Codex: $($case[0]) -> $($case[1])" ($turn.State -eq $case[1] -and $turn.Since -eq (ConvertFrom-PaneTime '2026-11-29T10:02:00.000Z')) "$($turn.State) $($turn.Since)"
}

# ---- The session files ----
Assert-Test 'the transcript of Claude is found' ((Find-AgentSessionFile 'Claude' $claudeId) -eq $transcript) ''
Assert-Test 'the rollout of Codex of today is found' ((Find-AgentSessionFile 'Codex' $codexId) -eq $rollout) ''
$oldId = '01a20000-9999-7333-8444-555555555555'
$old = Join-Path $folders.Codex 'sessions\2026\01\05'
$null = New-Item -ItemType Directory -Force $old
Set-Content -LiteralPath (Join-Path $old "rollout-2026-01-05T10-00-00-$oldId.jsonl") -Value '' -Encoding utf8
Assert-Test 'the rollout of an earlier day is found' ((Find-AgentSessionFile 'Codex' $oldId) -eq (Join-Path $old "rollout-2026-01-05T10-00-00-$oldId.jsonl")) ''
Assert-Test 'a session without a file' ($null -eq (Find-AgentSessionFile 'Claude' '22222222-2222-4222-8222-222222222222')) ''
Assert-Test 'a session that is no ID' ($null -eq (Find-AgentSessionFile 'Codex' '*')) ''

# ---- The watch ----
$stateFile = Join-Path $root 'impl.json'
Set-Content -LiteralPath $stateFile -Value '{"phase":"review"}' -Encoding utf8
$exchange = Join-Path $root 'Comm_Codex.md'
Set-Content -LiteralPath $exchange -Value "Protocol: external-pair-v2`nState: READY`nOpenDisagreements: none`n`nState: DONE in the text" -Encoding utf8
Write-Rows $transcript @((Get-ClaudeRow assistant 'tool_use' (Get-ToolUse)))
Write-Rows $rollout @((Get-CodexRow 'task_started'))
$watch = New-PaneWatch -Agents @([pscustomobject]@{ Name = 'Codex'; Session = $codexId; Exchange = $exchange }, [pscustomobject]@{ Name = 'Claude'; Session = $claudeId; Exchange = $null }) -StateFile $stateFile
$update = Update-PaneWatch $watch -Now
Assert-Test 'watch: both work' ($watch.Text -eq 'Phase review · Codex READY works · Claude works' -and -not $watch.Warn -and -not $update.Ring -and $update.Changed) $watch.Text
$update = Update-PaneWatch $watch
Assert-Test 'watch: no read within the refresh time' (-not $update.Changed -and -not $update.Ring) ''
Add-Rows $transcript @((Get-ClaudeRow assistant 'end_turn' @{ type = 'text'; text = 'q' } -At '2026-11-29T11:15:00Z'), (Get-ClaudeRow system -Subtype 'turn_duration' -At '2026-11-29T11:15:00Z'))
$update = Update-PaneWatch $watch -Now
$at = (ConvertFrom-PaneTime '2026-11-29T11:15:00Z').ToString('HH:mm', [cultureinfo]::InvariantCulture)
Assert-Test 'watch: Claude waits, the bell rings' ($watch.Text -eq "Phase review · Codex READY works · Claude waits for you ($at)" -and $watch.Warn -and $update.Ring) $watch.Text
Add-Rows $rollout @((Get-CodexRow 'task_complete' '2026-11-29T11:16:00.000Z'))
$update = Update-PaneWatch $watch -Now
Assert-Test 'watch: both wait, your turn, no second bell within 20 seconds' ($watch.Text.StartsWith('Your turn: Phase review · Codex READY waits for you') -and -not $update.Ring -and $update.Changed) $watch.Text
$update = Update-PaneWatch $watch -Now
Assert-Test 'watch: nothing new' (-not $update.Changed -and -not $update.Ring) ''
Add-Rows $transcript @((Get-ClaudeRow user -Content 'go on'))
$null = Update-PaneWatch $watch -Now
Add-Rows $transcript @((Get-ClaudeRow system -Subtype 'turn_duration'))
$watch.RangAt = $null
$update = Update-PaneWatch $watch -Now
Assert-Test 'watch: the bell after the rate limit, when an agent waits again' ($update.Ring) $watch.Text

# The run of Gemini of a work of Impl: its state while it runs, its end without a result with the reason, and nothing in
# another phase or after the user did not wait for it.
$geminiFolder = Join-Path $root 'gemini-work'
$null = New-Item -ItemType Directory -Force (Join-Path $geminiFolder 'Review')
$geminiState = Join-Path $geminiFolder 'impl.json'
function Get-TestGeminiNote {
	param([string]$Json)
	Set-Content -LiteralPath $geminiState -Value $Json -Encoding utf8
	Get-PaneGeminiText $geminiState (Get-Content -Raw -LiteralPath $geminiState | ConvertFrom-Json)
}
Set-Content -LiteralPath (Join-Path $geminiFolder 'Review\Check2_Gemini.json') -Value '{"state":"running"}' -Encoding utf8
$note = Get-TestGeminiNote '{"phase":"confirm","kind":"impl","important":{"checks":[{"n":1},{"n":2,"gemini":{"state":"started"}}]}}'
Assert-Test 'gemini: the state of a run that goes on, from its status file' ($note -eq 'Gemini running') "$note"
Set-Content -LiteralPath (Join-Path $geminiFolder 'Review\Check2_Gemini.json') -Value '{"state":' -Encoding utf8
$note = Get-TestGeminiNote '{"phase":"confirm","kind":"impl","important":{"checks":[{"n":1},{"n":2,"gemini":{"state":"started"}}]}}'
Assert-Test 'gemini: a broken status file' ($note -eq 'Gemini queued') "$note"
Remove-Item -LiteralPath (Join-Path $geminiFolder 'Review\Check2_Gemini.json')
$note = Get-TestGeminiNote '{"phase":"confirm","kind":"impl","important":{"checks":[{"n":1},{"n":2,"gemini":{"state":"started"}}]}}'
Assert-Test 'gemini: no status file yet' ($note -eq 'Gemini queued') "$note"
$note = Get-TestGeminiNote '{"phase":"confirm","kind":"impl","important":{"checks":[{"n":1,"gemini":{"state":"skipped","reason":"no quota of Gemini: weekly 5% left, needs 10%, until 2026-12-08 10:00 UTC."}}]}}'
Assert-Test 'gemini: a skip with its reason, cut' ($note -eq 'Gemini skipped: no quota of Gemini: weekly 5% left, needs 10%, until 2026-1…') "$note"
$note = Get-TestGeminiNote '{"phase":"review","kind":"design","passes":[{"n":1,"gemini":{"state":"failed","reason":"agy gave no answer."}}]}'
Assert-Test 'gemini: a design pass whose Gemini failed' ($note -eq 'Gemini failed: agy gave no answer.') "$note"
$note = Get-TestGeminiNote '{"phase":"implement","kind":"impl","important":{"checks":[{"n":1,"gemini":{"state":"done"}}]}}'
Assert-Test 'gemini: nothing after the confirmation' ($null -eq $note) "$note"
$note = Get-TestGeminiNote '{"phase":"confirm","kind":"impl","important":{"checks":[{"n":1,"gemini":{"state":"dropped"}}]}}'
Assert-Test 'gemini: nothing for a run that the user did not wait for' ($null -eq $note) "$note"

# The kinds of a wait: an interrupt of the user, a question, and a background task.
$kinds = New-PaneWatch -Agents @([pscustomobject]@{ Name = 'Claude'; Session = $claudeId })
Write-Rows $transcript @((Get-ClaudeRow assistant 'tool_use' (Get-ToolUse)))
$null = Update-PaneWatch $kinds -Now
Add-Rows $transcript @((Get-ClaudeRow user -Content @(@{ type = 'text'; text = '[Request interrupted by user]' })))
$update = Update-PaneWatch $kinds -Now
Assert-Test 'watch: no bell after an interrupt of the user' (-not $update.Ring -and $kinds.Text -like 'Your turn: Claude waits for you*') $kinds.Text
$kinds.RangAt = $null
Write-Rows $transcript @((Get-ClaudeRow user -Content 'go on'))
$null = Update-PaneWatch $kinds -Now
Add-Rows $transcript @((Get-ClaudeRow assistant 'tool_use' @{ type = 'tool_use'; id = 'toolu_q'; name = 'AskUserQuestion'; input = @{} } -At '2026-11-29T11:20:00Z'))
$update = Update-PaneWatch $kinds -Now
Assert-Test 'watch: a question rings and asks you' ($update.Ring -and $kinds.Warn -and $kinds.Text -like 'Your turn: Claude asks you (*)') $kinds.Text
Write-Rows $transcript @((Get-ClaudeRow user -Content 'go on'))
$null = Update-PaneWatch $kinds -Now
$kinds.RangAt = $null
Add-Rows $transcript @($background, (Get-ClaudeRow assistant 'end_turn' @{ type = 'text'; text = 'I wait' }), (Get-ClaudeRow system -Subtype 'turn_duration'))
$update = Update-PaneWatch $kinds -Now
Assert-Test 'watch: a background task: no bell, no yellow, not your turn' (-not $update.Ring -and -not $kinds.Warn -and $kinds.Text -eq 'Claude waits for its background task') $kinds.Text
Add-Rows $transcript @((Get-Notification 'bg1'), (Get-ClaudeRow assistant 'end_turn' @{ type = 'text'; text = 'done' }), (Get-ClaudeRow system -Subtype 'turn_duration'))
$update = Update-PaneWatch $kinds -Now
Assert-Test 'watch: the bell when the turn after the background task ends' ($update.Ring -and $kinds.Text -like 'Your turn: Claude waits for you*') $kinds.Text

# The header of an exchange file of an earlier pair in the same folder: written before the watch, it gives no session.
$earlier = Join-Path $root 'Comm_Earlier.md'
Set-Content -LiteralPath $earlier -Value "Protocol: external-pair-v2`nSession: $codexId`nState: DONE`n" -Encoding utf8
[IO.File]::SetLastWriteTimeUtc($earlier, [datetime]::UtcNow.AddHours(-1))
$old = New-PaneWatch -Agents @([pscustomobject]@{ Name = 'Codex'; Session = $null; Exchange = $earlier })
$null = Update-PaneWatch $old -Now
Assert-Test 'watch: the session of an earlier pair does not count' ($old.Text -eq 'Codex DONE ?' -and -not $old.Agents[0].Session) $old.Text
Set-Content -LiteralPath $earlier -Value "Protocol: external-pair-v2`nSession: $oldId`nState: WORKING`n" -Encoding utf8
$null = Update-PaneWatch $old -Now
Assert-Test 'watch: the new session of the header' ($old.Agents[0].Session -eq $oldId -and $old.Text -eq 'Codex WORKING') $old.Text

# A session without an ID, such as of Codex without a name: its ID comes from the header of its exchange file.
$nameless = Join-Path $root 'Comm_Nameless.md'
Set-Content -LiteralPath $nameless -Value "Protocol: external-pair-v2`nState: WORKING`n" -Encoding utf8
$unknown = New-PaneWatch -Agents @([pscustomobject]@{ Name = 'Codex'; Session = $null; Exchange = $nameless }, [pscustomobject]@{ Name = 'Claude'; Session = $claudeId })
$null = Update-PaneWatch $unknown -Now
Assert-Test 'watch: an agent without a session is no turn of yours' ($unknown.Text -like 'Codex WORKING ? · Claude waits for you*' -and $unknown.Text -notlike 'Your turn*') $unknown.Text
Write-Rows $rollout @((Get-CodexRow 'task_complete'))
Set-Content -LiteralPath $nameless -Value "Protocol: external-pair-v2`nSession: $codexId`nState: DONE`n" -Encoding utf8
$null = Update-PaneWatch $unknown -Now
Assert-Test 'watch: the session from the header of the exchange file' ($unknown.Text -like 'Your turn: Codex DONE waits for you*· Claude waits for you*') $unknown.Text

# A session that continues starts at the end of its last turn: no bell for it.
$fresh = New-PaneWatch -Agents @([pscustomobject]@{ Name = 'Claude'; Session = $claudeId })
$update = Update-PaneWatch $fresh -Now
Assert-Test 'watch: no bell at the first look' ($fresh.Text -like 'Your turn: Claude waits for you*' -and -not $update.Ring) $fresh.Text
$missing = New-PaneWatch -Agents @([pscustomobject]@{ Name = 'Claude'; Session = '33333333-3333-4333-8333-333333333333' })
$null = Update-PaneWatch $missing -Now
Assert-Test 'watch: a session without a file yet' ($missing.Text -eq 'Claude starts' -and -not $missing.Warn) $missing.Text

# The agents of a review come from run.json once the prompt builder writes it.
$run = Join-Path $root 'review'
$null = New-Item -ItemType Directory -Force $run
$review = New-PaneWatch -RunFolder $run
$null = Update-PaneWatch $review -Now
Assert-Test 'review: no run.json yet' ($review.Text -eq 'The agents start.') $review.Text
$runJson = [ordered]@{ sessions = @([ordered]@{ agent = 'Codex'; session = $codexId; exchangeFile = $exchange }, [ordered]@{ agent = 'Claude'; session = $claudeId; exchangeFile = (Join-Path $run 'Comm_Claude.md') }) }
Set-Content -LiteralPath (Join-Path $run 'run.json') -Value (ConvertTo-Json -Depth 4 $runJson) -Encoding utf8
$null = Update-PaneWatch $review -Now
Assert-Test 'review: the agents of run.json, without a file of exchange of Claude' ($review.Text -like 'Your turn: Codex READY waits for you*· Claude waits for you*') $review.Text

Complete-Test
