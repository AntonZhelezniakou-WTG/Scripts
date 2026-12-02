# Common\RunState.ps1 through Update-PaneWatch of Common\PaneState.ps1: the file of the state of a run for rboard in
# RBOARD_RUNS (a scratch folder), its content and the rule of attention, a write only after a change, no file without a
# job and a task, the delete at the normal end, the cleanup of the files of processes that do not run or that run with
# another start time, the runs of the open tabs (Get-LiveRunStates: only a process with the start time of its file,
# not a process that does not give its start time), and a failure to write that does not stop the watch. Synthetic
# session files in scratch CLAUDE_CONFIG_DIR and CODEX_HOME; the test loads the scripts into its own process and starts
# no process.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'RunState'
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
$runs = $folders.Runs
$file = Join-Path $runs "$PID.json"
$task = 'C53C2AFE-9167-4F30-BA14-BE053E0DB1D6'

function Write-Rows { param([string]$Path, [string[]]$Rows) [IO.File]::WriteAllText($Path, ($Rows -join "`n") + "`n") }
function Get-ClaudeWait { param([string]$At = '2026-11-29T14:21:00Z') "{`"type`":`"system`",`"subtype`":`"turn_duration`",`"isSidechain`":false,`"timestamp`":`"$At`"}" }
function Get-ClaudeWork { '{"type":"assistant","isSidechain":false,"timestamp":"2026-11-29T14:20:00Z","message":{"role":"assistant","stop_reason":"tool_use","content":[{"type":"tool_use","id":"t","name":"Bash","input":{}}]}}' }
function Get-ClaudeBackground {
	'{"type":"user","isSidechain":false,"timestamp":"2026-11-29T14:20:00Z","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t","content":"run"}]},"toolUseResult":{"backgroundTaskId":"bg1"}}'
	Get-ClaudeWait
}
function Get-CodexRow { param([string]$Type, [string]$At = '2026-11-29T14:20:00.000Z') "{`"timestamp`":`"$At`",`"type`":`"event_msg`",`"payload`":{`"type`":`"$Type`"}}" }
function Read-State { if (Test-Path -LiteralPath $file) { [IO.File]::ReadAllText($file) | ConvertFrom-Json -DateKind String } }
function New-Watch {
	param([object[]]$Agents, [string]$Job = 'WI01234567', [string]$Task = $task, [string]$StateFile, [string]$RunFolder)
	New-PaneWatch -Agents $Agents -StateFile $StateFile -RunFolder $RunFolder -Command 'AspectReview' -Job $Job -Task $Task -Title 'WI01234567 — Aspect review' -Folder 'D:\Review\20261129-1520_Aspect review'
}
$exchange = Join-Path $root 'Comm_Codex.md'
Set-Content -LiteralPath $exchange -Value "Protocol: external-pair-v2`nState: DONE`n" -Encoding utf8
$both = @([pscustomobject]@{ Name = 'Codex'; Session = $codexId; Exchange = $exchange }, [pscustomobject]@{ Name = 'Claude'; Session = $claudeId })

# ---- No job and no task: no file ----
$watch = New-Watch -Agents $both -Job '' -Task ''
$null = Update-PaneWatch $watch -Now
Assert-Test 'no job and no task: no file' ($null -eq $watch.Run -and -not (Test-Path -LiteralPath $runs)) ''

# ---- A run that starts: the content ----
$reviewFolder = Join-Path $root 'review'
$null = New-Item -ItemType Directory -Force $reviewFolder
$watch = New-Watch -RunFolder $reviewFolder
$null = Update-PaneWatch $watch -Now
$state = Read-State
$bytes = [IO.File]::ReadAllBytes($file)
$started = (Get-Process -Id $PID).StartTime.ToUniversalTime().ToString('o', [cultureinfo]::InvariantCulture)
Assert-Test 'start: the file of the pane, without agents' ($state.schema -eq 1 -and $state.pid -eq $PID -and $state.processStartedAt -eq $started -and $state.command -eq 'AspectReview' -and $state.title -eq 'WI01234567 — Aspect review' -and $state.job -eq 'WI01234567' -and $state.task -eq $task.ToLowerInvariant() -and $state.folder -eq 'D:\Review\20261129-1520_Aspect review' -and $null -eq $state.phase -and $state.attention -eq 'starting' -and $state.text -eq 'The agents start.' -and @($state.agents).Count -eq 0) ([IO.File]::ReadAllText($file))
Assert-Test 'start: UTF-8 without a byte order mark, the times in UTC with Z, no temp file' ($bytes[0] -ne 0xEF -and $state.startedAt -match '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$' -and $state.updatedAt -match 'Z$' -and $state.processStartedAt -match 'Z$' -and -not @(Get-ChildItem -LiteralPath $runs -Filter '*.tmp').Count) ''
Remove-RunState $watch
Assert-Test 'end: the file is deleted' (-not (Test-Path -LiteralPath $file)) ''

# ---- The rule of attention, and the agents ----
$stateFile = Join-Path $root 'impl.json'
Set-Content -LiteralPath $stateFile -Value '{"phase":"review"}' -Encoding utf8
$cases = @(
	@{ What = 'yourTurn: each agent waits'; Codex = @((Get-CodexRow 'task_complete')); Claude = @((Get-ClaudeWait)); Agents = $both; Attention = 'yourTurn' }
	@{ What = 'waiting: an agent waits'; Codex = @((Get-CodexRow 'task_started')); Claude = @((Get-ClaudeWait)); Agents = $both; Attention = 'waiting' }
	@{ What = 'working: the agents work'; Codex = @((Get-CodexRow 'task_started')); Claude = @((Get-ClaudeWork)); Agents = $both; Attention = 'working' }
	@{ What = 'background: Claude waits for its task, Codex unknown'; Codex = @(); Claude = @(Get-ClaudeBackground); Agents = @([pscustomobject]@{ Name = 'Codex'; Session = $null }, [pscustomobject]@{ Name = 'Claude'; Session = $claudeId }); Attention = 'background' }
	@{ What = 'starting: no session file, Codex unknown'; Codex = @(); Claude = @(); Agents = @([pscustomobject]@{ Name = 'Codex'; Session = $null }, [pscustomobject]@{ Name = 'Claude'; Session = '22222222-2222-4222-8222-222222222222' }); Attention = 'starting' }
)
foreach ($case in $cases) {
	Write-Rows $rollout $case.Codex
	Write-Rows $transcript $case.Claude
	$watch = New-Watch -Agents $case.Agents -StateFile $stateFile
	$null = Update-PaneWatch $watch -Now
	$state = Read-State
	Assert-Test "attention: $($case.What)" ($state.attention -eq $case.Attention -and $state.phase -eq 'review' -and $state.text -eq $watch.Text) "$($state.attention) :: $($state.text)"
	Remove-RunState $watch
}
Write-Rows $rollout @((Get-CodexRow 'task_complete' '2026-11-29T14:20:00.000Z'))
Write-Rows $transcript @((Get-ClaudeWait '2026-11-29T14:21:00Z'))
$watch = New-Watch -Agents $both
$null = Update-PaneWatch $watch -Now
$state = Read-State
$codex = $state.agents[0]
$claude = $state.agents[1]
Assert-Test 'agents: name, state, reason, since in UTC, and the State of the exchange file' (@($state.agents).Count -eq 2 -and $codex.name -eq 'Codex' -and $codex.state -eq 'waiting' -and $codex.reason -eq 'turn' -and $codex.since -eq '2026-11-29T14:20:00Z' -and $codex.exchangeState -eq 'DONE' -and $claude.name -eq 'Claude' -and $claude.since -eq '2026-11-29T14:21:00Z' -and $null -eq $claude.exchangeState) ([IO.File]::ReadAllText($file))
$unknown = New-Watch -Agents @([pscustomobject]@{ Name = 'Codex'; Session = $null }, [pscustomobject]@{ Name = 'Claude'; Session = '33333333-3333-4333-8333-333333333333' })
$null = Update-PaneWatch $unknown -Now
$state = Read-State
Assert-Test 'agents: unknown without an ID, starting without a session file' ($state.agents[0].state -eq 'unknown' -and $null -eq $state.agents[0].reason -and $state.agents[1].state -eq 'starting' -and $null -eq $state.agents[1].since) ([IO.File]::ReadAllText($file))

# ---- A write only after a change ----
$watch = New-Watch -Agents $both
$null = Update-PaneWatch $watch -Now
$written = (Get-Item -LiteralPath $file).LastWriteTimeUtc
$updated = (Read-State).updatedAt
Start-Sleep -Milliseconds 1100
$null = Update-PaneWatch $watch -Now
Assert-Test 'no change: no write' ((Get-Item -LiteralPath $file).LastWriteTimeUtc -eq $written -and (Read-State).updatedAt -eq $updated) ''
Write-Rows $transcript @((Get-ClaudeWork))
$null = Update-PaneWatch $watch -Now
$state = Read-State
Assert-Test 'a change: a new write, no temp file' ($state.attention -eq 'waiting' -and $state.agents[1].state -eq 'working' -and $state.updatedAt -ne $updated -and -not @(Get-ChildItem -LiteralPath $runs -Filter '*.tmp').Count) ([IO.File]::ReadAllText($file))
Remove-RunState $watch

# ---- The cleanup of the files of closed tabs ----
# A running process with another start time, and a process that does not run; the file of a running process with its
# start time stays, and so does a file with another name.
$parent = (Get-CimInstance Win32_Process -Filter "ProcessId=$PID").ParentProcessId
$grand = (Get-CimInstance Win32_Process -Filter "ProcessId=$parent").ParentProcessId
$gone = 4194300
while (Get-Process -Id $gone -ErrorAction SilentlyContinue) { $gone -= 4 }
$wrong = Join-Path $runs "$parent.json"
$dead = Join-Path $runs "$gone.json"
$other = Join-Path $runs 'notes.json'
Set-Content -LiteralPath $wrong -Value '{"schema":1,"pid":0,"processStartedAt":"2001-01-01T00:00:00.0000000Z"}' -Encoding utf8
Set-Content -LiteralPath $dead -Value '{"schema":1,"pid":0,"processStartedAt":"2001-01-01T00:00:00.0000000Z"}' -Encoding utf8
Set-Content -LiteralPath $other -Value '{}' -Encoding utf8
$live = $null
$grandStart = try { (Get-Process -Id $grand -ErrorAction Stop).StartTime.ToUniversalTime().ToString('o', [cultureinfo]::InvariantCulture) } catch { $null }
if ($grandStart) {
	$live = Join-Path $runs "$grand.json"
	Set-Content -LiteralPath $live -Value "{`"schema`":1,`"pid`":$grand,`"processStartedAt`":`"$grandStart`"}" -Encoding utf8
}
$watch = New-Watch -Agents $both
$null = Update-PaneWatch $watch -Now
Assert-Test 'cleanup: a process with another start time and a process that does not run' (-not (Test-Path -LiteralPath $wrong) -and -not (Test-Path -LiteralPath $dead) -and (Test-Path -LiteralPath $other) -and (Test-Path -LiteralPath $file)) (@(Get-ChildItem -LiteralPath $runs | ForEach-Object Name) -join ', ')
Assert-Test 'cleanup: a running process with its start time stays' (-not $live -or (Test-Path -LiteralPath $live)) "$live"
Remove-RunState $watch

# ---- The runs of the open tabs (Get-LiveRunStates, as AspectReview checks a task with -Questions or -Continue) ----
# The file of this process with its start time, a file of a running process with another start time, a file of a
# process that does not run, a file of a process that does not give its start time, and a file of another name.
$own = Join-Path $runs "$PID.json"
$ownStart = (Get-Process -Id $PID).StartTime.ToUniversalTime().ToString('o', [cultureinfo]::InvariantCulture)
Set-Content -LiteralPath $own -Value "{`"schema`":1,`"pid`":$PID,`"processStartedAt`":`"$ownStart`",`"command`":`"AspectReview`",`"task`":`"$($task.ToLowerInvariant())`"}" -Encoding utf8
Set-Content -LiteralPath $wrong -Value '{"schema":1,"pid":0,"processStartedAt":"2001-01-01T00:00:00.0000000Z","command":"AspectReview"}' -Encoding utf8
Set-Content -LiteralPath $dead -Value '{"schema":1,"pid":0,"processStartedAt":"2001-01-01T00:00:00.0000000Z","command":"AspectReview"}' -Encoding utf8
# A process that does not give its start time, such as a system process, has the ID of a closed tab.
$hidden = @(Get-Process | Where-Object { $process = $_; $null -eq $(try { $process.StartTime } catch { $null }) } | Select-Object -First 1)
$hiddenFile = if ($hidden.Count) { Join-Path $runs "$($hidden[0].Id).json" }
if ($hiddenFile) { Set-Content -LiteralPath $hiddenFile -Value "{`"schema`":1,`"pid`":$($hidden[0].Id),`"processStartedAt`":`"2001-01-01T00:00:00.0000000Z`",`"command`":`"AspectReview`"}" -Encoding utf8 }
$liveRuns = @(Get-LiveRunStates)
Assert-Test 'live runs: only the files of running processes with their start time' (@($liveRuns | Where-Object { $_.pid -eq $PID -and $_.task -eq $task.ToLowerInvariant() }).Count -eq 1 -and -not @($liveRuns | Where-Object { $_.pid -eq 0 }).Count) (@($liveRuns | ForEach-Object { "$($_.pid)" }) -join ', ')
Assert-Test 'live runs: not a process that does not give its start time' (-not $hiddenFile -or -not @($liveRuns | Where-Object { $_.pid -eq $hidden[0].Id }).Count) "$hiddenFile"
Remove-Item -LiteralPath $own, $wrong, $dead -ErrorAction SilentlyContinue
if ($hiddenFile) { Remove-Item -LiteralPath $hiddenFile -ErrorAction SilentlyContinue }

# ---- A failure to write ----
$env:RBOARD_RUNS = Join-Path $root 'impl.json'
$watch = New-Watch -Agents $both
$failed = try { $update = Update-PaneWatch $watch -Now; $null } catch { $_.Exception.Message }
$env:RBOARD_RUNS = $runs
Assert-Test 'a failure to write: the watch goes on' (-not $failed -and $watch.Text -and -not $watch.Run.Written) "$failed"
Remove-RunState $watch

Complete-Test
