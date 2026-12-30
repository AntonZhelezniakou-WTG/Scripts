# Headless runs of Gemini through agy, the Antigravity CLI, for the parts of the scripts in which Gemini only reads and
# gives a result, such as the third review of AspectReview (Common\GeminiReview.ps1). It needs Common\AgentQuota.ps1.
# Invoke-GeminiRun runs one role (Get-GeminiRole):
# - Only while the quota of the role is there (Test-GeminiQuota): else the state is skipped, and nobody is asked. The
#   quota of the cache is checked before the wait for a slot, and a fresh read after it.
# - Only reads: the session runs as an agent of its own (Save-GeminiReader), whose only tools are the read of a file and
#   the answer. It has no tool for a write, a command, a search of the web, or another agent. The settings of the session
#   allow the reads and deny the rest, also the MCP servers, which each agent can call. When agy still asks for a tool,
#   that ends the turn without an answer: the run then continues the conversation once, with the rule.
# - With the answer in the form of a JSON schema: structured_output of agy.
# - In one of maxRuns slots, named mutexes of this computer, which it waits for while the time of the role lasts. A
#   mutex of a process that ended is free again.
# - With the time of the role, from the start of agy, as the limit of agy (--print-timeout), and a minute more as the
#   limit of its process, which the run then stops. The wait for a slot does not count.
# Each run adds a line to %LOCALAPPDATA%\Scripts\Gemini\runs.jsonl (Add-GeminiRunLog). The conversation of agy is
# deleted at the end: the files of the caller keep the result. A process that the run stopped gave no conversation ID,
# so its conversation stays in agy.

$geminiSlotPrefix = 'Local\Scripts.Gemini.Slot'
$geminiLogMutex = 'Local\Scripts.Gemini.Log'
# A session of agy that only reads files. Not toolPermission strict: it asks also for a tool with an allow rule, and
# without a person agy then refuses each read. No rule can deny search_web: the agent does not have it. agentMode is
# empty, because agy else starts in the mode Auto, which approves the writes in the folder.
$geminiReadOnlySettings = '{"toolPermission":"request-review","agentMode":"","allowNonWorkspaceAccess":false,"permissions":{"allow":["read_file(/)"],"deny":["write_file(*)","command(*)","read_url(*)","execute_url(*)","mcp(*)"]}}'
# The agent of the session. finish is the tool that gives the answer in the form of the JSON schema.
$geminiReaderName = 'scripts-reader'
$geminiReaderText = @"
---
name: $geminiReaderName
description: Reads files and gives a result. It has no other tools.
tools: [read_file, finish]
---
You only read files, by their full paths. You cannot list a folder, write files, run commands, search the web, or start other agents. Do the task of the message, and give the answer in the required form.
"@
# The message that continues a conversation after agy refused a tool.
$geminiRefusedMessage = 'Your last tool call was refused: in this run you may only read files. You cannot write files, run commands, or use the web. Read what you still need, and then give your answer in the required JSON form.'

function Get-GeminiFolder {
	$base = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { [Environment]::GetFolderPath('LocalApplicationData') }
	Join-Path $base 'Scripts\Gemini'
}

# Writes the agent of the session and returns the folder for --add-dir: agy finds the agents of a folder in
# .agents\agents. The folder is not in the settings of the user, and not in the folder in which agy runs.
function Save-GeminiReader {
	$folder = Join-Path (Get-GeminiFolder) 'Reader'
	$file = Join-Path $folder ".agents\agents\$geminiReaderName.md"
	if (-not (Test-Path -LiteralPath $file) -or [IO.File]::ReadAllText($file) -cne $geminiReaderText) {
		$null = New-Item -ItemType Directory -Force (Split-Path -Parent $file)
		# Another run can read the file meanwhile: a new file replaces it at once.
		$temp = "$file.$PID.tmp"
		[IO.File]::WriteAllText($temp, $geminiReaderText, [Text.UTF8Encoding]::new($false))
		Move-Item -LiteralPath $temp -Destination $file -Force
	}
	$folder
}

# Takes a free slot of the Gemini runs: the mutex of the slot, or $null after the seconds. A mutex of a process that
# ended without its release is free (AbandonedMutexException).
function Enter-GeminiSlot {
	param([int]$Count, [int]$Seconds)
	$clock = [Diagnostics.Stopwatch]::StartNew()
	while ($true) {
		for ($slot = 0; $slot -lt [Math]::Max(1, $Count); $slot++) {
			$mutex = [Threading.Mutex]::new($false, "$geminiSlotPrefix$slot")
			$taken = try { $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $true }
			if ($taken) { return $mutex }
			$mutex.Dispose()
		}
		if ($clock.Elapsed.TotalSeconds -ge $Seconds) { return $null }
		Start-Sleep -Seconds 2
	}
}

function Exit-GeminiSlot {
	param([object]$Mutex)
	if (-not $Mutex) { return }
	try { $Mutex.ReleaseMutex() } catch { }
	$Mutex.Dispose()
}

# The JSON answer of agy in its output: the last line that is a JSON object with a status. agy writes a notice before
# it, such as "jetski: no output produced" after a refused tool.
function ConvertFrom-AgyAnswer {
	param([string]$Text)
	$lines = @("$Text" -split '\r?\n' | Where-Object { $_.TrimStart().StartsWith('{') })
	for ($index = $lines.Count - 1; $index -ge 0; $index--) {
		$answer = try { $lines[$index] | ConvertFrom-Json -ErrorAction Stop } catch { $null }
		if ($answer -and $null -ne $answer.status) { return $answer }
	}
	$null
}

# The structured answer of agy: structured_output, or else the response as JSON, also in a block of code.
function Get-AgyStructuredOutput {
	param([object]$Answer)
	if ($null -ne $Answer.structured_output) { return $Answer.structured_output }
	$text = "$($Answer.response)".Trim()
	if ($text -match '(?s)^```(?:json)?\s*(.*?)\s*```$') { $text = $Matches[1] }
	if (-not $text.StartsWith('{')) { return $null }
	try { $text | ConvertFrom-Json -ErrorAction Stop } catch { $null }
}

# The two windows of a quota for the log: 5h and weekly, each the part left, or $null.
function Get-GeminiQuotaParts {
	param([object]$Quota)
	if (-not $Quota -or -not $Quota.Known) { return $null }
	$parts = [ordered]@{}
	foreach ($window in @($Quota.Windows)) { $parts[$window.Name] = [Math]::Round([double]$window.Remaining, 4) }
	$parts
}

# Adds a line of a run to runs.jsonl. A failure of the log does not stop the run.
function Add-GeminiRunLog {
	param([Parameter(Mandatory)][object]$Entry)
	try {
		$folder = Get-GeminiFolder
		$null = New-Item -ItemType Directory -Force $folder
		$mutex = [Threading.Mutex]::new($false, $geminiLogMutex)
		$taken = try { $mutex.WaitOne(5000) } catch [Threading.AbandonedMutexException] { $true }
		try {
			[IO.File]::AppendAllText((Join-Path $folder 'runs.jsonl'), (ConvertTo-Json -InputObject $Entry -Depth 6 -Compress) + "`n", [Text.UTF8Encoding]::new($false))
		} finally {
			if ($taken) { $mutex.ReleaseMutex() }
			$mutex.Dispose()
		}
	} catch { }
}

# Runs a role of Gemini once (see the head of this file). Prompt: the message; SchemaFile: the JSON schema of the
# answer; Directory: the folder of agy, whose GEMINI.md and AGENTS.md it reads; Folder: the folder of the caller, for
# the log. OnState: a script block that gets each state (waiting, running) at once. Check: a script block that gets the
# structured answer and returns why it is not an answer of the role, or nothing; agy can give another JSON object.
# Returns State (done, failed, or skipped), Reason, Output (the structured answer), Conversation, Model, Seconds, Usage,
# QuotaBefore, QuotaAfter, and Refused (the tools that agy refused).
function Invoke-GeminiRun {
	param(
		[Parameter(Mandatory)][object]$Role,
		[Parameter(Mandatory)][string]$Prompt,
		[Parameter(Mandatory)][string]$SchemaFile,
		[string]$Directory,
		[string]$Folder,
		[scriptblock]$OnState,
		[scriptblock]$Check
	)
	$clock = [Diagnostics.Stopwatch]::StartNew()
	$result = [pscustomobject]@{ State = 'failed'; Reason = $null; Output = $null; Conversation = $null; Model = $Role.Model; Seconds = 0; Usage = [ordered]@{ input = 0; output = 0; thinking = 0; cacheRead = 0; total = 0 }; QuotaBefore = $null; QuotaAfter = $null; Refused = @() }
	$slot = $null
	$program = $null
	try {
		$program = Find-AgyProgram
		if (-not $program) { $result.State = 'skipped'; $result.Reason = 'agy is not installed.'; return $result }
		# A role without quota does not wait for a slot: the quota of the cache, or a read; again after the wait.
		$quota = Get-AgentQuota -Client Gemini
		$quotaCheck = Test-GeminiQuota $Role $quota
		if (-not $quotaCheck.Ok) { $result.QuotaBefore = Get-GeminiQuotaParts $quota; $result.State = 'skipped'; $result.Reason = $quotaCheck.Reason; return $result }
		# A state that the caller cannot save does not stop the run.
		if ($OnState) { try { $null = & $OnState 'waiting' } catch { } }
		$slot = Enter-GeminiSlot $Role.MaxRuns ($Role.Minutes * 60)
		if (-not $slot) { $result.State = 'skipped'; $result.Reason = "no free slot of the $($Role.MaxRuns) Gemini runs in $($Role.Minutes) minutes."; return $result }
		# The quota now, after the wait for the slot: another run can have used it.
		$quota = Get-AgentQuota -Client Gemini -Fresh
		$result.QuotaBefore = Get-GeminiQuotaParts $quota
		# Not $check: PowerShell names do not change with the letter case, and the parameter Check is a script block.
		$quotaCheck = Test-GeminiQuota $Role $quota
		if (-not $quotaCheck.Ok) { $result.State = 'skipped'; $result.Reason = $quotaCheck.Reason; return $result }
		if ($OnState) { try { $null = & $OnState 'running' } catch { } }
		# The time of the role counts from here, without the wait for the slot: agy gets what is left of it, and the process
		# a minute more, so that agy ends by itself and gives its answer.
		$runClock = [Diagnostics.Stopwatch]::StartNew()
		$base = @('--model', $Role.Model, '--output-format', 'json', '--settings', $geminiReadOnlySettings, '--json-schema', $SchemaFile, '--add-dir', (Save-GeminiReader), '--agent', $geminiReaderName)
		$message = $Prompt
		$conversation = $null
		$answer = $null
		for ($turn = 1; $turn -le 2; $turn++) {
			$left = $Role.Minutes * 60 - [int]$runClock.Elapsed.TotalSeconds
			if ($left -lt 60) { $result.Reason = "agy did not end in $($Role.Minutes) minutes."; return $result }
			$arguments = $base + @('--print-timeout', "$($left)s") + @(if ($conversation) { '--conversation', $conversation }) + @('-p', $message)
			$run = Invoke-AgyProcess -Program $program -Arguments $arguments -Directory $Directory -TimeoutSeconds ($left + 60)
			$answer = ConvertFrom-AgyAnswer $run.Output
			if ($answer.conversation_id) { $conversation = [string]$answer.conversation_id; $result.Conversation = $conversation }
			if ($answer.usage) {
				$result.Usage.input += [long]$answer.usage.input_tokens
				$result.Usage.output += [long]$answer.usage.output_tokens
				$result.Usage.thinking += [long]$answer.usage.thinking_tokens
				$result.Usage.cacheRead += [long]$answer.usage.cache_read_tokens
				$result.Usage.total += [long]$answer.usage.total_tokens
			}
			if ($run.TimedOut) { $result.Reason = "agy did not end in $($Role.Minutes) minutes."; return $result }
			if (-not $answer) { $result.Reason = "agy gave no answer (exit code $($run.Code)): $(("$($run.Errors) $($run.Output)".Trim() -split '\r?\n')[0])"; return $result }
			$refused = @($answer.denied_actions | Where-Object { $_ } | ForEach-Object { [string]$_.action })
			$result.Refused = @($result.Refused) + $refused
			$output = Get-AgyStructuredOutput $answer
			if ($null -ne $output) {
				$problem = if ($Check) { & $Check $output }
				if ($problem) { $result.Reason = "$problem"; return $result }
				$result.Output = $output
				break
			}
			# A refused tool ends the turn without an answer: one more turn with the rule.
			if (-not $refused.Count -or -not $conversation -or $turn -eq 2) {
				$result.Reason = if (-not $refused.Count) { "agy ended with the status $($answer.status) and no answer in the JSON form." } elseif ($turn -eq 2) { "agy refused $($refused -join ', ') again, and Gemini gave no answer." } else { "agy refused $($refused -join ', '), and gave no conversation to continue." }
				return $result
			}
			$message = $geminiRefusedMessage
		}
		$result.State = 'done'
		$result
	} catch {
		$result.State = 'failed'
		$result.Reason = $_.Exception.Message
		$result
	} finally {
		Exit-GeminiSlot $slot
		$result.Seconds = [int]$clock.Elapsed.TotalSeconds
		# The quota after the run, for the cost of a run of the role.
		if ($result.State -ne 'skipped') { $result.QuotaAfter = Get-GeminiQuotaParts (Get-AgentQuota -Client Gemini -Fresh) }
		if ($program -and $result.Conversation) {
			try { $null = Invoke-AgyProcess -Program $program -Arguments @('conversations', 'clean', '-y', $result.Conversation) -TimeoutSeconds 60 } catch { }
		}
		Add-GeminiRunLog ([ordered]@{
			at = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
			role = $Role.Name; model = $Role.Model; state = $result.State; reason = $result.Reason; seconds = $result.Seconds
			usage = $result.Usage; quotaBefore = $result.QuotaBefore; quotaAfter = $result.QuotaAfter; refused = @($result.Refused); folder = $Folder
		})
	}
}
