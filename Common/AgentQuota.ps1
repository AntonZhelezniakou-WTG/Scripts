# The settings of the agents of the scripts, and the quotas of their clients. It loads nothing, so that a top pane can
# load it alone.
#
# Configuration\Agents.json is optional: its values replace the defaults of $agentSettingsDefaults, key by key. Its
# form:
#   {
#     "quotaCacheSeconds": 60,
#     "gemini": {
#       "enabled": true,
#       "maxRuns": 2,
#       "roles": {
#         "review": { "model": "gemini-4-neon-high", "minutes": 30, "fiveHour": 0.2, "weekly": 0.3 },
#         "decisions": { "model": "gemini-4-neon-high", "minutes": 20, "slotMinutes": 5,
#           "fiveHour": 0.1, "weekly": 0.1 },
#         "design": { "model": "gemini-4-neon-high", "minutes": 30, "slotMinutes": 5, "fiveHour": 0.1, "weekly": 0.1 }
#       }
#     }
#   }
# gemini.enabled false: no command starts Gemini. maxRuns: the Gemini runs at the same time on this computer. A role is
# a part of a command in which Gemini works: review, the third review of AspectReview (Common\GeminiReview.ps1);
# decisions, the check of the decisions of an important work of Impl; and design, a reviewer of the review passes of a
# design work in place of the subagent of Codex (Common\GeminiImpl.ps1). A role has the model of agy (agy models), the
# time limit of a run in minutes, the longest wait for a free slot in minutes (slotMinutes; without it, the time limit:
# an agent waits for the checks and the design passes, so they wait little and give the work back to the reviewer of
# today), and the parts of the two windows of the quota (0 to 1) that must be left for a run to start
# (Test-GeminiQuota): the checks and the design passes are rare, so the reviews must leave them a reserve. Gemini is an
# addition: a command works without it as before, so a run without the quota is skipped, and nobody is asked.
#
# The quota of a client (Get-AgentQuota): Client; Known (the read succeeded); Error; ReadAt (UTC); Windows, each with
# Name (5h or weekly), Remaining (the part left, 0 to 1), and ResetsAt (UTC, or $null); Allowed (Codex: the answer
# ordinaryUsageAllowed of its server, which the client trusts more than the percents; else $null); Credits and
# ResetCredits (Codex); ReachedType (Codex); and DataAt (Claude: the time of the last change of the limits that a status
# line saw; the limits stay current after it until they change, so it is not an age of the data). The sources:
#   Gemini  agy usage --json: the buckets of the group "Gemini Models", about 3 seconds, without tokens.
#   Codex   codex app-server and its request account/rateLimits/read: about 2 seconds, without tokens or a session.
#   Claude  The files claude-statusline-<session>.json in the folder of the quotas, which the status line of Claude
#           Code (~\.claude\statusline.sh) writes from the rate_limits of its input (Read-ClaudeQuota): the state at
#           the last answer of any Claude session of the account. No command of Claude Code reads the quota.
# Gemini and Codex keep a read for quotaCacheSeconds in the folder of the quotas, %LOCALAPPDATA%\Scripts\Quota. The
# tests replace Invoke-AgyProcess and Invoke-CodexRateLimitsRead, which start the programs.

$agentSettingsDefaults = [ordered]@{
	quotaCacheSeconds = 60
	gemini = [ordered]@{
		enabled = $true
		maxRuns = 2
		roles = [ordered]@{
			review = [ordered]@{ model = 'gemini-4-neon-high'; minutes = 30; fiveHour = 0.2; weekly = 0.3 }
			decisions = [ordered]@{ model = 'gemini-4-neon-high'; minutes = 20; slotMinutes = 5; fiveHour = 0.1; weekly = 0.1 }
			design = [ordered]@{ model = 'gemini-4-neon-high'; minutes = 30; slotMinutes = 5; fiveHour = 0.1; weekly = 0.1 }
		}
	}
}

# ---- Settings ----

function Get-AgentSettingsPath { Join-Path (Split-Path -Parent $PSScriptRoot) 'Configuration\Agents.json' }

# A copy of Base with the values of Override, key by key: a dictionary goes deeper, another value takes its place.
function Merge-AgentSettings {
	param([object]$Base, [object]$Override)
	$result = [ordered]@{}
	if ($Base -is [Collections.IDictionary]) { foreach ($key in $Base.Keys) { $result[$key] = $Base[$key] } }
	if ($Override -isnot [Collections.IDictionary]) { return $result }
	foreach ($key in $Override.Keys) {
		$result[$key] = if ($result[$key] -is [Collections.IDictionary] -and $Override[$key] -is [Collections.IDictionary]) { Merge-AgentSettings $result[$key] $Override[$key] } else { $Override[$key] }
	}
	$result
}

# The settings: the defaults with the values of Configuration\Agents.json. A file that is not a JSON object gives the
# defaults and a warning: a part of a command such as Gemini must not stop the command.
function Get-AgentSettings {
	$path = Get-AgentSettingsPath
	if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return Merge-AgentSettings $agentSettingsDefaults $null }
	try {
		$file = [IO.File]::ReadAllText($path) | ConvertFrom-Json -AsHashtable -ErrorAction Stop
		if ($file -isnot [Collections.IDictionary]) { throw 'the file is not a JSON object.' }
		Merge-AgentSettings $agentSettingsDefaults $file
	} catch {
		Write-Warning "$path is not used: $($_.Exception.Message)"
		Merge-AgentSettings $agentSettingsDefaults $null
	}
}

# The settings of a role of Gemini: Name, Model, Minutes, FiveHour, Weekly, and MaxRuns; $null when Gemini is off, or
# the role has no model.
function Get-GeminiRole {
	param([Parameter(Mandatory)][string]$Name)
	$gemini = (Get-AgentSettings).gemini
	if ($gemini -isnot [Collections.IDictionary] -or -not $gemini.enabled -or $gemini.roles -isnot [Collections.IDictionary]) { return $null }
	$key = @($gemini.roles.Keys | Where-Object { $_ -eq $Name })[0]
	$role = if ($key) { $gemini.roles[$key] }
	if ($role -isnot [Collections.IDictionary] -or -not "$($role.model)".Trim()) { return $null }
	$number = { param($Value, $Default) $parsed = 0.0; if ([double]::TryParse("$Value", [Globalization.NumberStyles]::Float, [cultureinfo]::InvariantCulture, [ref]$parsed)) { $parsed } else { $Default } }
	[pscustomobject]@{
		Name = $Name
		Model = "$($role.model)".Trim()
		Minutes = [Math]::Max(1, [int](& $number $role.minutes 30))
		# 0: the wait for a slot can last the time limit of the run.
		SlotMinutes = [Math]::Max(0.0, (& $number $role.slotMinutes 0))
		FiveHour = [Math]::Min(1.0, [Math]::Max(0.0, (& $number $role.fiveHour 0.2)))
		Weekly = [Math]::Min(1.0, [Math]::Max(0.0, (& $number $role.weekly 0.3)))
		MaxRuns = [Math]::Max(1, [int](& $number $gemini.maxRuns 2))
	}
}

# ---- Programs ----

# The path of agy.exe, or $null: on PATH, or where its installer puts it, for a console that started before the install.
function Find-AgyProgram {
	$command = Get-Command agy -CommandType Application -ErrorAction SilentlyContinue | Where-Object { $_.Source -match '\.exe$' } | Select-Object -First 1
	if ($command) { return $command.Source }
	if ($env:LOCALAPPDATA) {
		$path = Join-Path $env:LOCALAPPDATA 'agy\bin\agy.exe'
		if (Test-Path -LiteralPath $path -PathType Leaf) { return $path }
	}
	$null
}

# Runs agy with the arguments, without input, in the folder. Returns Code (-1 after the time limit, when it stops the
# process and its children), Output, Errors, and TimedOut. The output of agy is UTF-8.
function Invoke-AgyProcess {
	param([Parameter(Mandatory)][string]$Program, [string[]]$Arguments, [string]$Directory, [int]$TimeoutSeconds = 60)
	$info = [Diagnostics.ProcessStartInfo]::new($Program)
	foreach ($argument in @($Arguments)) { $info.ArgumentList.Add([string]$argument) }
	if ($Directory) { $info.WorkingDirectory = $Directory }
	$info.UseShellExecute = $false
	$info.CreateNoWindow = $true
	$info.RedirectStandardInput = $true
	$info.RedirectStandardOutput = $true
	$info.RedirectStandardError = $true
	$info.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
	$info.StandardErrorEncoding = [Text.UTF8Encoding]::new($false)
	$process = [Diagnostics.Process]::Start($info)
	try {
		$process.StandardInput.Close()
		$output = $process.StandardOutput.ReadToEndAsync()
		$errors = $process.StandardError.ReadToEndAsync()
		$ended = $process.WaitForExit([Math]::Max(1, $TimeoutSeconds) * 1000)
		if ($ended) {
			# Without a time, the wait also reads the rest of the output.
			$process.WaitForExit()
		} else {
			try { $process.Kill($true) } catch { }
			$null = $process.WaitForExit(5000)
		}
		[pscustomobject]@{
			Code = $(if ($ended) { $process.ExitCode } else { -1 })
			Output = $(if ($output.Wait(5000)) { $output.Result } else { '' })
			Errors = $(if ($errors.Wait(5000)) { $errors.Result } else { '' })
			TimedOut = -not $ended
		}
	} finally {
		$process.Dispose()
	}
}

# The answer of codex app-server to account/rateLimits/read, as a hashtable. The server starts in about a second and
# answers in less: it makes no session and uses no tokens. Throws when codex is missing or does not answer in time.
function Invoke-CodexRateLimitsRead {
	param([int]$TimeoutSeconds = 30)
	$codex = Get-Command codex -CommandType Application -ErrorAction SilentlyContinue | Where-Object { $_.Source -match '\.(cmd|exe)$' } | Select-Object -First 1
	if (-not $codex) { throw 'codex is not on PATH.' }
	$clock = [Diagnostics.Stopwatch]::StartNew()
	$info = [Diagnostics.ProcessStartInfo]::new($codex.Source)
	foreach ($argument in 'app-server', '--listen', 'stdio://') { $info.ArgumentList.Add($argument) }
	$info.UseShellExecute = $false
	$info.CreateNoWindow = $true
	$info.RedirectStandardInput = $true
	$info.RedirectStandardOutput = $true
	$info.RedirectStandardError = $true
	$info.StandardInputEncoding = [Text.UTF8Encoding]::new($false)
	$info.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
	$process = [Diagnostics.Process]::Start($info)
	try {
		# The server logs to stderr: a full pipe would stop it.
		$null = $process.StandardError.ReadToEndAsync()
		$send = { param([hashtable]$Message) $process.StandardInput.WriteLine(($Message | ConvertTo-Json -Depth 10 -Compress)); $process.StandardInput.Flush() }
		# Reads until the answer of the request, and answers a request of the server with an error, so that it does not wait.
		$answer = {
			param([int]$Id, [string]$Method)
			while ($true) {
				$remaining = $TimeoutSeconds * 1000 - $clock.ElapsedMilliseconds
				$read = $process.StandardOutput.ReadLineAsync()
				if ($remaining -le 0 -or -not $read.Wait([int][Math]::Max(0.0, $remaining))) { throw "codex app-server did not answer $Method in $TimeoutSeconds s." }
				if ($null -eq $read.Result) { throw "codex app-server ended before it answered $Method." }
				$message = try { $read.Result | ConvertFrom-Json -AsHashtable } catch { $null }
				if ($message -isnot [hashtable] -or -not $message.ContainsKey('id')) { continue }
				if ($message.ContainsKey('method')) { & $send @{ jsonrpc = '2.0'; id = $message.id; error = @{ code = -32601; message = 'The scripts do not answer this request.' } }; continue }
				if ($message.id -ne $Id) { continue }
				if ($message.error) { throw "codex app-server: $Method failed: $($message.error.message)" }
				return $message.result
			}
		}
		& $send @{ jsonrpc = '2.0'; id = 1; method = 'initialize'; params = @{ clientInfo = @{ name = 'scripts-quota'; version = '1.0' } } }
		$null = & $answer 1 'initialize'
		& $send @{ jsonrpc = '2.0'; method = 'initialized' }
		& $send @{ jsonrpc = '2.0'; id = 2; method = 'account/rateLimits/read' }
		& $answer 2 'account/rateLimits/read'
	} finally {
		# Without input, the server ends.
		try { $process.StandardInput.Close() } catch { }
		if (-not $process.WaitForExit(5000)) { try { $process.Kill($true) } catch { } }
		$process.Dispose()
	}
}

# ---- Quotas ----

function Get-QuotaFolder {
	$base = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { [Environment]::GetFolderPath('LocalApplicationData') }
	Join-Path $base 'Scripts\Quota'
}

# The text of a file of the folder of the quotas, or $null. The read lets a writer replace the file meanwhile: the
# status line of Claude and another command move a new file over it.
function Read-QuotaText {
	param([Parameter(Mandatory)][string]$Path)
	try {
		$stream = [IO.FileStream]::new($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
		try { [IO.StreamReader]::new($stream, [Text.UTF8Encoding]::new($false)).ReadToEnd() } finally { $stream.Dispose() }
	} catch { $null }
}

# A time of a quota as UTC: an ISO text, or the seconds since 1970. $null for nothing, a bad value, or 1970 itself,
# which agy gives for a window that is not used.
function ConvertTo-QuotaTime {
	param([object]$Value)
	if ($null -eq $Value -or "$Value" -eq '') { return $null }
	if ($Value -is [datetime]) { $time = $Value.ToUniversalTime() }
	elseif ("$Value" -match '^\d+(\.\d+)?$') { $time = [DateTimeOffset]::FromUnixTimeSeconds([long][double]"$Value").UtcDateTime }
	else {
		$parsed = [datetime]::MinValue
		if (-not [datetime]::TryParse("$Value", [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$parsed)) { return $null }
		$time = $parsed
	}
	if ($time.Year -le 1970) { return $null }
	[datetime]::SpecifyKind($time, [DateTimeKind]::Utc)
}

function New-AgentQuota {
	param([string]$Client, [string]$ErrorText)
	[pscustomobject]@{ Client = $Client; Known = -not $ErrorText; Error = $(if ($ErrorText) { $ErrorText }); ReadAt = [datetime]::UtcNow; Windows = @(); Allowed = $null; Credits = $null; ResetCredits = $null; ReachedType = $null; DataAt = $null }
}

# The quota of Gemini from the output of agy usage --json. A window without the part that is left makes the whole read
# fail: the quota is then unknown, which stops Gemini.
function ConvertFrom-AgyUsage {
	param([string]$Text)
	$data = $Text | ConvertFrom-Json -DateKind String -ErrorAction Stop
	$group = @($data.command.data.groups | Where-Object { $_.name -eq 'Gemini Models' })[0]
	if (-not $group) { throw 'agy usage gave no group "Gemini Models".' }
	$quota = New-AgentQuota 'Gemini'
	$quota.Windows = @(foreach ($bucket in @($group.buckets | Where-Object { $_ })) {
		$remaining = 0.0
		if (-not [double]::TryParse("$($bucket.remaining_fraction)", [Globalization.NumberStyles]::Float, [cultureinfo]::InvariantCulture, [ref]$remaining)) { throw "agy usage gave the window $($bucket.window) of Gemini without remaining_fraction." }
		[pscustomobject]@{ Name = [string]$bucket.window; Remaining = [Math]::Min(1.0, [Math]::Max(0.0, $remaining)); ResetsAt = ConvertTo-QuotaTime $bucket.reset_time }
	})
	if (-not $quota.Windows.Count) { throw 'agy usage gave no window of the quota of Gemini.' }
	$quota
}

function Read-GeminiQuota {
	$program = Find-AgyProgram
	if (-not $program) { return New-AgentQuota 'Gemini' 'agy is not installed.' }
	try {
		$run = Invoke-AgyProcess -Program $program -Arguments @('usage', '--json') -TimeoutSeconds 30
		if ($run.TimedOut) { throw 'agy usage did not answer in 30 s.' }
		if ($run.Code) { throw "agy usage ended with exit code $($run.Code): $("$($run.Errors) $($run.Output)".Trim())" }
		ConvertFrom-AgyUsage $run.Output
	} catch {
		New-AgentQuota 'Gemini' $_.Exception.Message
	}
}

# A window of Codex by its length: 300 minutes is 5h, 10080 minutes is weekly.
function ConvertFrom-CodexWindow {
	param([object]$Window)
	if (-not $Window -or $null -eq $Window.usedPercent) { return }
	$minutes = [int]$Window.windowDurationMins
	$name = switch ($minutes) { 300 { '5h' } 10080 { 'weekly' } default { "$($minutes)m" } }
	[pscustomobject]@{ Name = $name; Remaining = [Math]::Min(1.0, [Math]::Max(0.0, 1 - [double]$Window.usedPercent / 100)); ResetsAt = ConvertTo-QuotaTime $Window.resetsAt }
}

# The quota of Codex from the answer to account/rateLimits/read: the limit codex, or the view of one limit.
function ConvertFrom-CodexRateLimits {
	param([Parameter(Mandatory)][object]$Result)
	$limits = if ($Result.rateLimitsByLimitId -and $Result.rateLimitsByLimitId.codex) { $Result.rateLimitsByLimitId.codex } else { $Result.rateLimits }
	if (-not $limits) { throw 'codex gave no rate limits.' }
	$quota = New-AgentQuota 'Codex'
	$quota.Windows = @(ConvertFrom-CodexWindow $limits.primary) + @(ConvertFrom-CodexWindow $limits.secondary)
	$quota.Allowed = if ($null -ne $Result.ordinaryUsageAllowed) { [bool]$Result.ordinaryUsageAllowed }
	$quota.ReachedType = if ($limits.rateLimitReachedType) { [string]$limits.rateLimitReachedType }
	if ($limits.credits) { $quota.Credits = [pscustomobject]@{ HasCredits = [bool]$limits.credits.hasCredits; Balance = [string]$limits.credits.balance } }
	$resets = $Result.rateLimitResetCredits
	if ($resets) {
		$expiry = @($resets.credits | Where-Object { $_ -and $_.status -eq 'available' } | ForEach-Object { ConvertTo-QuotaTime $_.expiresAt } | Where-Object { $_ } | Sort-Object)[0]
		$quota.ResetCredits = [pscustomobject]@{ Count = [int]$resets.availableCount; NextExpiry = $expiry }
	}
	$quota
}

function Read-CodexQuota {
	try { ConvertFrom-CodexRateLimits (Invoke-CodexRateLimitsRead) } catch { New-AgentQuota 'Codex' $_.Exception.Message }
}

# The quota of Claude from the files of the status line, claude-statusline-<session>.json, each { written;
# rate_limits }: the status line of a session writes its file when the limits of the session change, so the file with
# the latest written has the limits of the last answer. A window whose reset time has passed is full again. The files
# of sessions older than 8 days, after the weekly window, are deleted.
function Read-ClaudeQuota {
	$folder = Get-QuotaFolder
	$files = @(Get-ChildItem -LiteralPath $folder -Filter 'claude-statusline-*.json' -File -ErrorAction SilentlyContinue)
	$old = [datetime]::UtcNow.AddDays(-8)
	foreach ($file in @($files | Where-Object { $_.LastWriteTimeUtc -lt $old })) { Remove-Item -LiteralPath $file.FullName -ErrorAction SilentlyContinue }
	$newest = $null
	foreach ($file in @($files | Where-Object { $_.LastWriteTimeUtc -ge $old })) {
		$item = try { (Read-QuotaText $file.FullName) | ConvertFrom-Json -ErrorAction Stop } catch { $null }
		$written = if ($item) { ConvertTo-QuotaTime $item.written }
		if ($written -and $item.rate_limits -and (-not $newest -or $written -gt $newest.Written)) { $newest = [pscustomobject]@{ Written = $written; Data = $item; Path = $file.FullName } }
	}
	if (-not $newest) { return New-AgentQuota 'Claude' 'No Claude session has shown its quota yet: the status line writes it after an answer.' }
	$path = $newest.Path
	try {
		$data = $newest.Data
		$quota = New-AgentQuota 'Claude'
		$quota.DataAt = $newest.Written
		$now = [datetime]::UtcNow
		$quota.Windows = @(foreach ($pair in @(@('five_hour', '5h'), @('seven_day', 'weekly'))) {
			$window = $data.rate_limits.($pair[0])
			if (-not $window -or $null -eq $window.used_percentage) { continue }
			$resets = ConvertTo-QuotaTime $window.resets_at
			$remaining = if ($resets -and $resets -le $now) { 1.0 } else { [Math]::Min(1.0, [Math]::Max(0.0, 1 - [double]$window.used_percentage / 100)) }
			[pscustomobject]@{ Name = $pair[1]; Remaining = $remaining; ResetsAt = $(if ($resets -and $resets -gt $now) { $resets }) }
		})
		$quota
	} catch {
		New-AgentQuota 'Claude' "$path is not the file of the status line: $($_.Exception.Message)"
	}
}

# A read of a quota that is younger than the seconds, or $null.
function Read-QuotaCache {
	param([Parameter(Mandatory)][string]$Path, [int]$Seconds)
	if ($Seconds -le 0) { return $null }
	$text = Read-QuotaText $Path
	if (-not $text) { return $null }
	$quota = try { $text | ConvertFrom-Json -DateKind Utc -ErrorAction Stop } catch { return $null }
	if (-not $quota.Known -or $quota.ReadAt -isnot [datetime]) { return $null }
	$age = ([datetime]::UtcNow - $quota.ReadAt.ToUniversalTime()).TotalSeconds
	if ($age -lt 0 -or $age -ge $Seconds) { return $null }
	# The lists of one entry come back as lists.
	$quota.Windows = @($quota.Windows | Where-Object { $_ })
	$quota
}

function Save-QuotaCache {
	param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][object]$Quota)
	try {
		$null = New-Item -ItemType Directory -Force (Split-Path -Parent $Path)
		$temp = "$Path.$PID.tmp"
		[IO.File]::WriteAllText($temp, (ConvertTo-Json -InputObject $Quota -Depth 5), [Text.UTF8Encoding]::new($false))
		Move-Item -LiteralPath $temp -Destination $Path -Force
	} catch { }
}

# The quota of a client (see the head of this file). Fresh reads past the cache of Gemini and Codex.
function Get-AgentQuota {
	param([Parameter(Mandatory)][ValidateSet('Gemini', 'Codex', 'Claude')][string]$Client, [switch]$Fresh)
	if ($Client -eq 'Claude') { return Read-ClaudeQuota }
	$cache = Join-Path (Get-QuotaFolder) "$($Client.ToLowerInvariant()).json"
	if (-not $Fresh) {
		$cached = Read-QuotaCache $cache ([int](Get-AgentSettings).quotaCacheSeconds)
		if ($cached) { return $cached }
	}
	$quota = if ($Client -eq 'Gemini') { Read-GeminiQuota } else { Read-CodexQuota }
	if ($quota.Known) { Save-QuotaCache $cache $quota }
	$quota
}

# A time of a quota in local time: HH:mm today, else dd.MM HH:mm.
function Format-QuotaTime {
	param([object]$Time)
	if ($Time -isnot [datetime]) { return '' }
	$local = $Time.ToLocalTime()
	$local.ToString($(if ($local.Date -eq (Get-Date).Date) { 'HH:mm' } else { 'dd.MM HH:mm' }), [cultureinfo]::InvariantCulture)
}

function Format-QuotaWindowName { param([string]$Name) switch ($Name) { '5h' { '5-hour' } 'weekly' { 'weekly' } default { $Name } } }

# Whether a role of Gemini (Get-GeminiRole) may run with the quota (Get-AgentQuota -Client Gemini): Ok; Reason, a short
# English text for a line of a pane; and Until, the time when the window that stops it fills again. An unknown quota
# stops it, also without one of the windows 5h and weekly, such as after a change of agy: Gemini only adds an opinion.
function Test-GeminiQuota {
	param([Parameter(Mandatory)][object]$Role, [Parameter(Mandatory)][object]$Quota)
	if (-not $Quota.Known) { return [pscustomobject]@{ Ok = $false; Reason = "the quota of Gemini is unknown: $($Quota.Error)"; Until = $null } }
	$missing = @('5h', 'weekly' | Where-Object { $_ -notin @($Quota.Windows | ForEach-Object { $_.Name }) })
	if ($missing.Count) { return [pscustomobject]@{ Ok = $false; Reason = "the quota of Gemini is unknown: agy gave no $(@($missing | ForEach-Object { Format-QuotaWindowName $_ }) -join ' or ') window."; Until = $null } }
	$low = @(foreach ($window in @($Quota.Windows)) {
		$need = switch ($window.Name) { '5h' { $Role.FiveHour } 'weekly' { $Role.Weekly } default { $null } }
		if ($null -ne $need -and $window.Remaining -lt $need) { [pscustomobject]@{ Window = $window; Need = $need } }
	})
	if (-not $low.Count) { return [pscustomobject]@{ Ok = $true; Reason = $null; Until = $null } }
	$texts = @(foreach ($item in $low) {
		$reset = Format-QuotaTime $item.Window.ResetsAt
		"$(Format-QuotaWindowName $item.Window.Name) $([int][Math]::Floor($item.Window.Remaining * 100))% left, needs $([int][Math]::Round($item.Need * 100))%$(if ($reset) { ", fills at $reset" })"
	})
	$until = @($low | ForEach-Object { $_.Window.ResetsAt } | Where-Object { $_ } | Sort-Object -Descending)[0]
	[pscustomobject]@{ Ok = $false; Reason = "no quota of Gemini: $($texts -join '; ')"; Until = $until }
}
