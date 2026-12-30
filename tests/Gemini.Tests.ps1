# Common\Gemini.ps1 and Common\GeminiReview.ps1: a run of a role of Gemini only with its quota (skipped without it, and
# without agy), the read-only settings, the agent and the arguments of agy, the answer of the JSON schema (also as a text of the
# response), one more turn after a refused tool, a second refusal and the time limit as failures, the tokens of the
# turns, the deletion of the conversation, the log runs.jsonl, the slots of the runs (a slot of another process, and a
# slot that a process left without its release), and the runner of the third review: Gemini.json and Result_Gemini.json
# with the IDs of the findings, their places against the copy of the pull request, and a skip without the quota.
# Invoke-GeminiRun runs in this process from a scratch copy, after the barrier; GeminiReview.ps1 runs in a wrapper with
# the barrier. Stubs replace Find-AgyProgram and Invoke-AgyProcess: agy never runs. LOCALAPPDATA is a scratch folder,
# and the slots of this process have names of their own.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'Gemini'
$null = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts') -Keep 'Common\GeminiReview.ps1'
$env:LOCALAPPDATA = Join-Path $root 'local'
$null = New-Item -ItemType Directory -Force $env:LOCALAPPDATA
. $testBarrier
. (Join-Path $copy 'Common\AgentQuota.ps1')
. (Join-Path $copy 'Common\Gemini.ps1')
$testId = [guid]::NewGuid().ToString('N').Substring(0, 8)
$geminiSlotPrefix = "Local\Scripts.Gemini.Test$testId.Slot"
$geminiLogMutex = "Local\Scripts.Gemini.Test$testId.Log"
$schema = Join-Path $copy 'Prompts\Gemini review.schema.json'
$runsLog = Join-Path $env:LOCALAPPDATA 'Scripts\Gemini\runs.jsonl'

# The scenario of agy, in a file, so that the wrapper of GeminiReview.ps1 reads it too: usage (the output of agy usage
# --json) and answers (the results of the runs with -p, in their order). Each call of agy goes into the file of calls.
$env:GEMINI_TEST_SCENARIO = Join-Path $root 'scenario.json'
$env:GEMINI_TEST_CALLS = Join-Path $root 'calls.jsonl'
$stubs = @'
function global:Find-TestAgy { 'C:\fake\agy.exe' }
function global:Invoke-TestAgy {
	param([string]$Program, [string[]]$Arguments, [string]$Directory, [int]$TimeoutSeconds)
	[IO.File]::AppendAllText($env:GEMINI_TEST_CALLS, (ConvertTo-Json -Compress -InputObject ([ordered]@{ arguments = @($Arguments); directory = $Directory; timeout = $TimeoutSeconds })) + "`n")
	$scenario = [IO.File]::ReadAllText($env:GEMINI_TEST_SCENARIO) | ConvertFrom-Json
	if ($Arguments[0] -eq 'usage') { return [pscustomobject]@{ Code = 0; Output = [string]$scenario.usage; Errors = ''; TimedOut = $false } }
	if ($Arguments[0] -eq 'conversations') { return [pscustomobject]@{ Code = 0; Output = ''; Errors = ''; TimedOut = $false } }
	$answers = @($scenario.answers)
	if (-not $answers.Count) { throw 'test: no answer of agy is left.' }
	$scenario.answers = @($answers | Select-Object -Skip 1)
	[IO.File]::WriteAllText($env:GEMINI_TEST_SCENARIO, (ConvertTo-Json -InputObject $scenario -Depth 10))
	$answers[0]
}
Set-Alias Find-AgyProgram Find-TestAgy -Scope Global
Set-Alias Invoke-AgyProcess Invoke-TestAgy -Scope Global
'@
. ([scriptblock]::Create($stubs))

function Get-TestUsage {
	param([double]$FiveHour = 0.9, [double]$Weekly = 0.8)
	ConvertTo-Json -Depth 8 -Compress -InputObject @{ command = @{ data = @{ groups = @(@{ name = 'Gemini Models'; buckets = @(
		@{ id = 'gemini-weekly'; window = 'weekly'; remaining_fraction = $Weekly; reset_time = '2026-12-08T10:00:00Z' }
		@{ id = 'gemini-5h'; window = '5h'; remaining_fraction = $FiveHour; reset_time = '2026-12-03T15:00:00Z' }
	) }) } } }
}
# An answer of agy: its JSON line, with a notice before it as agy writes after a refused tool.
function New-TestAnswer {
	param([string]$Conversation = 'conv-1', [object]$Structured, [string]$Response = '', [string[]]$Denied = @(), [int]$Tokens = 100, [switch]$TimedOut)
	if ($TimedOut) { return [pscustomobject]@{ Code = -1; Output = ''; Errors = ''; TimedOut = $true } }
	$answer = [ordered]@{ conversation_id = $Conversation; status = 'SUCCESS'; response = $Response; duration_seconds = 10; num_turns = 3; usage = [ordered]@{ input_tokens = $Tokens; output_tokens = 10; thinking_tokens = 5; cache_read_tokens = 50; total_tokens = $Tokens + 15 }; denied_actions = @($Denied | ForEach-Object { [ordered]@{ action = $_; display_name = $_ } }) }
	if ($null -ne $Structured) { $answer.structured_output = $Structured }
	$notice = if ($Denied.Count) { "jetski: no output produced — a tool required the `"$($Denied[0])`" permission`n" } else { '' }
	[pscustomobject]@{ Code = 0; Output = $notice + (ConvertTo-Json -InputObject $answer -Depth 8 -Compress); Errors = ''; TimedOut = $false }
}
function Set-Scenario {
	param([object[]]$Answers = @(), [double]$FiveHour = 0.9, [double]$Weekly = 0.8)
	[IO.File]::WriteAllText($env:GEMINI_TEST_SCENARIO, (ConvertTo-Json -Depth 10 -InputObject ([ordered]@{ usage = Get-TestUsage $FiveHour $Weekly; answers = @($Answers) })))
	Remove-Item -LiteralPath $env:GEMINI_TEST_CALLS -ErrorAction SilentlyContinue
	# A scenario has its own quota: not the cache of the run before it.
	Remove-Item -LiteralPath (Join-Path (Get-QuotaFolder) 'gemini.json') -ErrorAction SilentlyContinue
}
function Get-Calls { if (Test-Path -LiteralPath $env:GEMINI_TEST_CALLS) { @(Get-Content -LiteralPath $env:GEMINI_TEST_CALLS | ForEach-Object { $_ | ConvertFrom-Json }) } else { @() } }
function Get-RunCalls { @(Get-Calls | Where-Object { @($_.arguments) -contains '-p' }) }
function Get-LastLog { if (Test-Path -LiteralPath $runsLog) { (Get-Content -LiteralPath $runsLog | Select-Object -Last 1) | ConvertFrom-Json } }
$role = [pscustomobject]@{ Name = 'review'; Model = 'gemini-4-neon-high'; Minutes = 2; FiveHour = 0.2; Weekly = 0.3; MaxRuns = 2 }
$review = [ordered]@{ outcome = 'pass'; reason = 'Хорошо.'; comments = @(); checked = 'Всё.' }

# ---- A run with the quota ----
Set-Scenario @(New-TestAnswer -Structured $review)
$states = [System.Collections.Generic.List[string]]::new()
$run = Invoke-GeminiRun -Role $role -Prompt 'Review it.' -SchemaFile $schema -Directory $root -Folder 'F1' -OnState { param($State) $states.Add($State) }
$calls = Get-Calls
$arguments = @((Get-RunCalls)[0].arguments)
Assert-Test 'run: done, with the answer of the schema' ($run.State -eq 'done' -and $run.Output.outcome -eq 'pass' -and $run.Output.checked -eq 'Всё.' -and -not $run.Reason) (ConvertTo-Json $run -Depth 5 -Compress)
$limit = $arguments[[array]::IndexOf($arguments, '--print-timeout') + 1]
Assert-Test 'run: the model, the time limit of agy and of its process, the read-only settings, the schema, and the prompt as the value of -p at the end' (($arguments -join ' ').StartsWith('--model gemini-4-neon-high --output-format json --settings ') -and $limit -match '^1[12]\ds$' -and (Get-RunCalls)[0].timeout -eq [int]$limit.TrimEnd('s') + 60 -and $arguments[[array]::IndexOf($arguments, '--settings') + 1] -eq $geminiReadOnlySettings -and $arguments[[array]::IndexOf($arguments, '--json-schema') + 1] -eq $schema -and $arguments[-2] -eq '-p' -and $arguments[-1] -eq 'Review it.' -and (Get-RunCalls)[0].directory -eq $root) ($arguments -join ' | ')
$sessionSettings = $geminiReadOnlySettings | ConvertFrom-Json
Assert-Test 'run: the settings allow only reads, deny the rest, and use neither strict nor the mode Auto' ((@($sessionSettings.permissions.allow) -join ',') -eq 'read_file(/)' -and (@($sessionSettings.permissions.deny) -join ',') -eq 'write_file(*),command(*),read_url(*),execute_url(*),mcp(*)' -and $sessionSettings.toolPermission -eq 'request-review' -and $sessionSettings.agentMode -eq '' -and $sessionSettings.allowNonWorkspaceAccess -eq $false) $geminiReadOnlySettings
$readerFolder = $arguments[[array]::IndexOf($arguments, '--add-dir') + 1]
$readerFile = Join-Path $readerFolder '.agents\agents\scripts-reader.md'
$readerText = if (Test-Path -LiteralPath $readerFile) { [IO.File]::ReadAllText($readerFile) }
Assert-Test 'run: agy runs as the agent that has only the read of a file and the answer, from a folder of the scripts' ($arguments[[array]::IndexOf($arguments, '--agent') + 1] -eq 'scripts-reader' -and $readerFolder.StartsWith($env:LOCALAPPDATA) -and $readerText -match '(?m)^name: scripts-reader\r?$' -and $readerText -match '(?m)^tools: \[read_file, finish\]\r?$' -and [IO.File]::ReadAllBytes($readerFile)[0] -eq [byte][char]'-') "$readerFolder :: $readerText"
[IO.File]::WriteAllText($readerFile, 'old')
$null = Save-GeminiReader
Assert-Test 'run: an old text of the agent is replaced' ([IO.File]::ReadAllText($readerFile) -ceq $readerText -and @(Get-ChildItem -LiteralPath (Split-Path -Parent $readerFile)).Count -eq 1) ([IO.File]::ReadAllText($readerFile))
Assert-Test 'run: the quota before the wait for a slot, before agy and after it, and the conversation deleted at the end' ((@($calls | ForEach-Object { @($_.arguments)[0] }) -join ',') -eq 'usage,usage,--model,usage,conversations' -and (@($calls[-1].arguments) -join ' ') -eq 'conversations clean -y conv-1' -and $run.QuotaBefore['5h'] -eq 0.9 -and $run.QuotaAfter['weekly'] -eq 0.8) (@($calls | ForEach-Object { @($_.arguments) -join ' ' }) -join ' | ')
Assert-Test 'run: the states waiting and running, and the tokens' (($states -join ',') -eq 'waiting,running' -and $run.Usage.input -eq 100 -and $run.Usage.total -eq 115 -and $run.Usage.cacheRead -eq 50 -and $run.Conversation -eq 'conv-1') "$($states -join ',') :: $(ConvertTo-Json $run.Usage -Compress)"
$entry = Get-LastLog
Assert-Test 'run: a line of runs.jsonl' ($entry.role -eq 'review' -and $entry.state -eq 'done' -and $entry.model -eq 'gemini-4-neon-high' -and $entry.folder -eq 'F1' -and $entry.usage.total -eq 115 -and $entry.quotaBefore.'5h' -eq 0.9) (ConvertTo-Json $entry -Compress)

# The wait for a slot does not shorten the time of agy.
function global:Enter-TestSlowSlot { param([int]$Count, [int]$Seconds) Start-Sleep -Seconds 3; [Threading.Mutex]::new($false) }
Set-Alias Enter-GeminiSlot Enter-TestSlowSlot -Scope Global
Set-Scenario @(New-TestAnswer -Structured $review)
$run = Invoke-GeminiRun -Role $role -Prompt 'Review it.' -SchemaFile $schema
$arguments = @((Get-RunCalls)[0].arguments)
$limit = $arguments[[array]::IndexOf($arguments, '--print-timeout') + 1]
Assert-Test 'run: the wait for a slot does not count in the time of agy' ($run.State -eq 'done' -and [int]$limit.TrimEnd('s') -ge 119) "$limit"
Remove-Item -LiteralPath Alias:Enter-GeminiSlot

# ---- Without the quota, and without agy ----
Set-Scenario @(New-TestAnswer -Structured $review) -FiveHour 0.1
$run = Invoke-GeminiRun -Role $role -Prompt 'Review it.' -SchemaFile $schema -Folder 'F2'
Assert-Test 'quota: a low window skips the run, with the reason, and agy does not run' ($run.State -eq 'skipped' -and $run.Reason -match '^no quota of Gemini: 5-hour 10% left, needs 20%, fills at ' -and -not (Get-RunCalls).Count -and -not $run.QuotaAfter -and (Get-LastLog).state -eq 'skipped') "$($run.Reason)"
# The low quota is now in the cache: the run does not wait for a slot.
function global:Enter-TestNoSlot { param([int]$Count, [int]$Seconds) throw 'test: the run waited for a slot.' }
Set-Alias Enter-GeminiSlot Enter-TestNoSlot -Scope Global
$states.Clear()
$run = Invoke-GeminiRun -Role $role -Prompt 'Review it.' -SchemaFile $schema -OnState { param($State) $states.Add($State) }
Assert-Test 'quota: a low quota of the cache skips the run before the wait for a slot' ($run.State -eq 'skipped' -and $run.Reason -match '^no quota of Gemini: 5-hour 10% left' -and -not $states.Count -and $run.QuotaBefore['5h'] -eq 0.1) "$($run.State): $($run.Reason)"
Remove-Item -LiteralPath Alias:Enter-GeminiSlot
Set-Alias Find-AgyProgram Get-TestNothing -Scope Global
function global:Get-TestNothing { $null }
Set-Scenario
$run = Invoke-GeminiRun -Role $role -Prompt 'Review it.' -SchemaFile $schema
Assert-Test 'agy: without agy, skipped without a call' ($run.State -eq 'skipped' -and $run.Reason -eq 'agy is not installed.' -and -not (Get-Calls).Count) "$($run.Reason)"
Set-Alias Find-AgyProgram Find-TestAgy -Scope Global

# ---- Refused tools ----
Set-Scenario @((New-TestAnswer -Conversation 'conv-2' -Denied 'command'), (New-TestAnswer -Conversation 'conv-2' -Structured $review -Tokens 200))
$run = Invoke-GeminiRun -Role $role -Prompt 'Review it.' -SchemaFile $schema
$second = @((Get-RunCalls)[1].arguments)
Assert-Test 'refused: one more turn in the same conversation, with the rule' ($run.State -eq 'done' -and (Get-RunCalls).Count -eq 2 -and $second[[array]::IndexOf($second, '--conversation') + 1] -eq 'conv-2' -and $second[-1] -eq $geminiRefusedMessage -and @($run.Refused) -contains 'command') ($second -join ' | ')
Assert-Test 'refused: the tokens of both turns' ($run.Usage.input -eq 300 -and $run.Usage.total -eq 330) (ConvertTo-Json $run.Usage -Compress)
Set-Scenario @((New-TestAnswer -Conversation 'conv-3' -Denied 'command'), (New-TestAnswer -Conversation 'conv-3' -Denied 'write_file'))
$run = Invoke-GeminiRun -Role $role -Prompt 'Review it.' -SchemaFile $schema
Assert-Test 'refused: a second refusal fails, and the conversation is deleted' ($run.State -eq 'failed' -and $run.Reason -eq 'agy refused write_file again, and Gemini gave no answer.' -and (@((Get-Calls)[-1].arguments) -join ' ') -eq 'conversations clean -y conv-3') "$($run.Reason)"

# ---- Other answers ----
Set-Scenario @(New-TestAnswer -Response "``````json`n{`"outcome`":`"question`",`"reason`":`"r`",`"comments`":[],`"checked`":`"c`"}`n``````")
$run = Invoke-GeminiRun -Role $role -Prompt 'Review it.' -SchemaFile $schema
Assert-Test 'answer: the JSON in a block of code of the response' ($run.State -eq 'done' -and $run.Output.outcome -eq 'question') (ConvertTo-Json $run -Depth 4 -Compress)
Set-Scenario @(New-TestAnswer -Response 'I could not do it.')
$run = Invoke-GeminiRun -Role $role -Prompt 'Review it.' -SchemaFile $schema
Assert-Test 'answer: a text without JSON fails' ($run.State -eq 'failed' -and $run.Reason -eq 'agy ended with the status SUCCESS and no answer in the JSON form.') "$($run.Reason)"
Set-Scenario @(New-TestAnswer -TimedOut)
$run = Invoke-GeminiRun -Role $role -Prompt 'Review it.' -SchemaFile $schema
Assert-Test 'answer: the time limit fails' ($run.State -eq 'failed' -and $run.Reason -eq 'agy did not end in 2 minutes.' -and (Get-RunCalls)[0].timeout -ge 120) "$($run.Reason)"

# ---- Slots ----
# Another process holds slot 0 until its input ends, or ends without the release when it is stopped.
$ready = Join-Path $root 'slot-ready'
$code = "`$m = [Threading.Mutex]::new(`$false, '$($geminiSlotPrefix)0'); `$null = `$m.WaitOne(); [IO.File]::WriteAllText('$ready', 'x'); Start-Sleep -Seconds 60"
$holder = Start-Process $testPwsh -ArgumentList '-NoProfile', '-NonInteractive', '-EncodedCommand', ([Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($code))) -WindowStyle Hidden -PassThru
try {
	for ($i = 0; $i -lt 100 -and -not (Test-Path -LiteralPath $ready); $i++) { Start-Sleep -Milliseconds 100 }
	$clock = [Diagnostics.Stopwatch]::StartNew()
	$slot = Enter-GeminiSlot 1 1
	Assert-Test 'slots: the only slot of another process is not free, until the time ends' ($null -eq $slot -and $clock.Elapsed.TotalSeconds -ge 1) "$($clock.Elapsed.TotalSeconds) s"
	$slot = Enter-GeminiSlot 2 0
	Assert-Test 'slots: the next slot is free' ($null -ne $slot) ''
	Exit-GeminiSlot $slot
} finally {
	Stop-Process -Id $holder.Id -Force -ErrorAction SilentlyContinue
	$null = $holder.WaitForExit(10000)
}
$slot = Enter-GeminiSlot 1 5
Assert-Test 'slots: the slot of a process that ended without its release is free' ($null -ne $slot) ''
Exit-GeminiSlot $slot

# ---- The runner of the third review ----
$url = 'https://github.com/WiseTechGlobal/Test/pull/7'
$head = 'a' * 40
$prCopy = Join-Path $root 'GitHub.PRs\Test\7'
$null = New-Item -ItemType Directory -Force (Join-Path $prCopy 'diff')
Set-Content -LiteralPath (Join-Path $prCopy 'diff\001-a.cs.diff') -Value "--- a/src/a.cs`n+++ b/src/a.cs`n@@ -10,2 +10,3 @@`n context`n+new`n context`n" -NoNewline -Encoding utf8
Set-Content -LiteralPath (Join-Path $prCopy 'pr.json') -Value (ConvertTo-Json -Depth 5 @{ pullRequest = @{ headOid = $head }; files = @(@{ path = 'src/a.cs'; diff = 'diff/001-a.cs.diff' }) }) -Encoding utf8
$wrapper = Join-Path $root 'wrapper.ps1'
# The runner takes a slot of its own, and writes the line of runs.jsonl of the scratch LOCALAPPDATA without the mutex
# of the log: it takes no named mutex of the live runs of the scripts. The tests of this process check the log mutex.
$runnerSlot = @'
function global:Enter-TestRunnerSlot { param([int]$Count, [int]$Seconds) [Threading.Mutex]::new($false) }
Set-Alias Enter-GeminiSlot Enter-TestRunnerSlot -Scope Global
function global:Add-TestRunnerLog {
	param([object]$Entry)
	$folder = Join-Path $env:LOCALAPPDATA 'Scripts\Gemini'
	$null = New-Item -ItemType Directory -Force $folder
	[IO.File]::AppendAllText((Join-Path $folder 'runs.jsonl'), (ConvertTo-Json -InputObject $Entry -Depth 6 -Compress) + "`n")
}
Set-Alias Add-GeminiRunLog Add-TestRunnerLog -Scope Global
'@
Set-Content -LiteralPath $wrapper -Encoding utf8 -Value (@(". '$($testBarrier.Replace("'", "''"))'", $stubs, $runnerSlot, "& '$((Join-Path $copy 'Common\GeminiReview.ps1').Replace("'", "''"))' @args", 'exit $LASTEXITCODE') -join "`n")
# Runs the runner for a new folder of a review. Returns the folder, the exit code and output, Gemini.json, and whether
# its request file is still there.
function Invoke-Runner {
	param([string]$Name)
	$folder = Join-Path $root "Review\$Name"
	$null = New-Item -ItemType Directory -Force $folder
	$run = [ordered]@{ mode = 'pr'; name = 'Test'; pullRequests = @([ordered]@{ url = $url; folder = $prCopy; head = $head }) }
	Set-Content -LiteralPath (Join-Path $folder 'run.json') -Value (ConvertTo-Json -Depth 5 $run) -Encoding utf8
	Set-Content -LiteralPath (Join-Path $folder 'Prompt_Gemini.md') -Value 'Проведи ревью.' -Encoding utf8
	$requestFile = Join-Path $root "$Name.gemini.json"
	$request = [ordered]@{ runFolder = $folder; directory = $root; role = $role; schemaFile = $schema }
	Set-Content -LiteralPath $requestFile -Value (ConvertTo-Json -Depth 5 $request) -Encoding utf8
	$r = Invoke-TestScript $wrapper @('-RequestFile', $requestFile)
	$status = try { [IO.File]::ReadAllText((Join-Path $folder 'Gemini.json')) | ConvertFrom-Json } catch { $null }
	[pscustomobject]@{ Folder = $folder; Code = $r.Code; Text = $r.Text; Status = $status; RequestLeft = (Test-Path -LiteralPath $requestFile) }
}
$found = [ordered]@{ outcome = 'pass'; reason = 'Нужна правка.'; checked = 'src/a.cs, правила knowledge.'; comments = @(
	[ordered]@{ pullRequest = 'https://github.com/WiseTechGlobal/Test/pull/7/files'; path = '/src/a.cs'; line = 11; startLine = 0; side = 'RIGHT'; weight = 'required'; body = 'Fix the loop.' }
	[ordered]@{ pullRequest = $url; path = ''; line = 0; startLine = 0; side = 'RIGHT'; weight = 'optional'; body = 'Consider a test.' }
) }
Set-Scenario @(New-TestAnswer -Structured $found)
$r = Invoke-Runner '20261203-1000_Test'
$result = try { [IO.File]::ReadAllText((Join-Path $r.Folder 'Result_Gemini.json')) | ConvertFrom-Json } catch { $null }
Assert-Test 'runner: Gemini.json done, with the findings by weight, no problem, the tokens, and the quota' ($r.Code -eq 0 -and $r.Status.state -eq 'done' -and $r.Status.findings -eq 2 -and $r.Status.weights.required -eq 1 -and $r.Status.weights.optional -eq 1 -and -not @($r.Status.problems).Count -and $r.Status.usage.total -eq 115 -and $r.Status.quotaBefore.'5h' -eq 0.9 -and $r.Status.model -eq 'gemini-4-neon-high' -and $r.Status.endedAt -and -not $r.RequestLeft) "$($r.Text) :: $(ConvertTo-Json $r.Status -Depth 4 -Compress)"
$first = @($result.comments)[0]
$second = @($result.comments)[1]
Assert-Test 'runner: Result_Gemini.json with the IDs, the place on the line of the diff, and a comment of the pull request' ($first.id -eq 'G1' -and $first.pullRequest -eq $url -and $first.path -eq 'src/a.cs' -and $first.line -eq 11 -and $null -eq $first.startLine -and $null -eq $first.side -and $second.id -eq 'G2' -and $null -eq $second.path -and $null -eq $second.line) (ConvertTo-Json $result -Depth 4 -Compress)
Assert-Test 'runner: the outcome of the weights, the head of run.json, and what Gemini checked' ($result.outcome -eq 'iteration' -and @($result.pullRequests)[0].head -eq $head -and $result.checked -eq 'src/a.cs, правила knowledge.' -and $result.reason -eq 'Нужна правка.') (ConvertTo-Json $result -Depth 4 -Compress)

$found.comments[0].line = 40
Set-Scenario @(New-TestAnswer -Structured $found)
$r = Invoke-Runner '20261203-1010_Test'
Assert-Test 'runner: a line outside the diff is a problem of Gemini.json, and the result stays' ($r.Status.state -eq 'done' -and @($r.Status.problems).Count -eq 1 -and "$(@($r.Status.problems)[0])" -match 'line 40 of src/a.cs' -and (Test-Path -LiteralPath (Join-Path $r.Folder 'Result_Gemini.json'))) (ConvertTo-Json $r.Status -Depth 4 -Compress)

Set-Scenario @(New-TestAnswer -Structured $found) -Weekly 0.2
$r = Invoke-Runner '20261203-1020_Test'
Assert-Test 'runner: without the quota, Gemini.json skipped with the reason, and no result' ($r.Code -eq 0 -and $r.Status.state -eq 'skipped' -and $r.Status.reason -match '^no quota of Gemini: weekly 20% left, needs 30%' -and -not (Test-Path -LiteralPath (Join-Path $r.Folder 'Result_Gemini.json')) -and -not (Get-RunCalls).Count) (ConvertTo-Json $r.Status -Depth 4 -Compress)

Set-Scenario @((New-TestAnswer -Denied 'command'), (New-TestAnswer -Denied 'command'))
$r = Invoke-Runner '20261203-1030_Test'
Assert-Test 'runner: a failure of agy is the state failed with the reason' ($r.Status.state -eq 'failed' -and $r.Status.reason -eq 'agy refused command again, and Gemini gave no answer.' -and @($r.Status.refused).Count -eq 2) (ConvertTo-Json $r.Status -Depth 4 -Compress)

Set-Scenario @(New-TestAnswer -Structured ([ordered]@{ error = 'no review' }))
$r = Invoke-Runner '20261203-1040_Test'
Assert-Test 'runner: an answer without the fields of the schema fails, with no result' ($r.Status.state -eq 'failed' -and $r.Status.reason -eq 'Gemini gave an answer without outcome or comments: {"error":"no review"}' -and -not (Test-Path -LiteralPath (Join-Path $r.Folder 'Result_Gemini.json'))) (ConvertTo-Json $r.Status -Depth 4 -Compress)

# ---- The statistics of runs.jsonl ----
# The runs of this test: 10 in this process and 5 of the runner. The agents of the third reviews took one finding.
$agentResult = [ordered]@{ outcome = 'iteration'; reason = 'r'; pullRequests = @(@{ url = $url; head = $head }); comments = @(); gemini = [ordered]@{ accepted = @('G1'); rejected = @('G2') } }
Set-Content -LiteralPath (Join-Path $root 'Review\20261203-1000_Test\Result_Codex.json') -Value (ConvertTo-Json -Depth 5 $agentResult) -Encoding utf8
$r = Invoke-TestScript (Join-Path $copy 'Common\GeminiStats.ps1') @('-Json')
$stats = try { $r.Text | ConvertFrom-Json } catch { $null }
$item = @($stats.roles)[0]
Assert-Test 'stats: the runs of the role by state, with the reasons and the refused tools' ($r.Code -eq 0 -and @($stats.roles).Count -eq 1 -and $item.role -eq 'review' -and $item.runs -eq 15 -and $item.done -eq 6 -and $item.failed -eq 5 -and $item.skipped -eq 4 -and @($item.reasons | Where-Object { $_.reason -like 'skipped: no quota of Gemini:*' }).Count -ge 1 -and @($item.refused | Where-Object tool -EQ 'command')[0].count -ge 3 -and $item.medianTokens -eq 115) $r.Text
Assert-Test 'stats: the third reviews, their findings, and what an agent took' ($stats.thirdReviews.reviews -eq 2 -and $stats.thirdReviews.findings.required -eq 2 -and $stats.thirdReviews.findings.optional -eq 2 -and $stats.thirdReviews.agents.Codex.checked -eq 2 -and $stats.thirdReviews.agents.Codex.taken -eq 1 -and $stats.thirdReviews.agents.Claude.checked -eq 0) (ConvertTo-Json $stats.thirdReviews -Depth 4 -Compress)
$r = Invoke-TestScript (Join-Path $copy 'Common\GeminiStats.ps1')
Assert-Test 'stats: the text' ($r.Code -eq 0 -and $r.Text.Contains('review · gemini-4-neon-high: 15 runs, 6 done, 5 failed, 4 skipped') -and $r.Text.Contains('Third reviews: 2 done, 2 with findings; 4 findings (2 required, 2 optional, 0 question)') -and $r.Text.Contains('Codex checked 2 and took 1')) $r.Text

Complete-Test
