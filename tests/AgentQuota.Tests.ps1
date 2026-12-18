# Common\AgentQuota.ps1: the settings of Configuration\Agents.json over the defaults and the roles of Gemini, the
# quotas of Gemini (agy usage --json), Codex (account/rateLimits/read of codex app-server), and Claude (the file of the
# status line), the cache of a read, and the check of the quota of a role of Gemini. The functions run in this process
# from a scratch copy, after the barrier: stubs replace Invoke-AgyProcess and Invoke-CodexRateLimitsRead, which start
# the programs, and Find-AgyProgram. LOCALAPPDATA is a scratch folder: the folder of the quotas is there.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'AgentQuota'
$null = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts') @('Common\AgentQuota.ps1')
$null = New-Item -ItemType Directory -Force (Join-Path $copy 'Configuration')
$env:LOCALAPPDATA = Join-Path $root 'local'
$null = New-Item -ItemType Directory -Force $env:LOCALAPPDATA
. $testBarrier
. (Join-Path $copy 'Common\AgentQuota.ps1')
$settingsFile = Join-Path $copy 'Configuration\Agents.json'
$quotaFolder = Join-Path $env:LOCALAPPDATA 'Scripts\Quota'

$global:agyUsage = $null
$global:agyReads = 0
$global:codexAnswer = $null
$global:codexReads = 0
function global:Find-TestAgy { 'C:\fake\agy.exe' }
function global:Invoke-TestAgy {
	param([string]$Program, [string[]]$Arguments, [string]$Directory, [int]$TimeoutSeconds)
	if (($Arguments -join ' ') -ne 'usage --json') { throw "test: unexpected agy $($Arguments -join ' ')" }
	$global:agyReads++
	if ($global:agyUsage -is [int]) { return [pscustomobject]@{ Code = $global:agyUsage; Output = ''; Errors = 'not signed in'; TimedOut = $false } }
	[pscustomobject]@{ Code = 0; Output = $global:agyUsage; Errors = ''; TimedOut = $false }
}
function global:Invoke-TestCodexRead { param([int]$TimeoutSeconds) $global:codexReads++; if ($global:codexAnswer -is [string]) { throw $global:codexAnswer }; $global:codexAnswer }
Set-Alias Find-AgyProgram Find-TestAgy -Scope Global
Set-Alias Invoke-AgyProcess Invoke-TestAgy -Scope Global
Set-Alias Invoke-CodexRateLimitsRead Invoke-TestCodexRead -Scope Global

# The output of agy usage --json: Gemini with the parts of its windows (the 5-hour one not used: 1970), and the group of
# the other models.
function Get-TestUsage {
	param([double]$FiveHour = 0.9, [double]$Weekly = 0.8, [string]$FiveHourReset = '1970-01-01T00:00:00Z')
	$data = @{ command = @{ data = @{ groups = @(
		@{ name = 'Gemini Models'; buckets = @(
			@{ id = 'gemini-weekly'; window = 'weekly'; remaining_fraction = $Weekly; reset_time = '2026-12-08T10:00:00Z' }
			@{ id = 'gemini-5h'; window = '5h'; remaining_fraction = $FiveHour; reset_time = $FiveHourReset }
		) }
		@{ name = 'Claude and GPT models'; buckets = @(@{ id = '3p-weekly'; window = 'weekly'; remaining_fraction = 0.05; reset_time = '2026-12-05T10:00:00Z' }) }
	) } } }
	ConvertTo-Json -InputObject $data -Depth 8 -Compress
}
function Get-Window { param([object]$Quota, [string]$Name) @($Quota.Windows | Where-Object { $_.Name -eq $Name })[0] }

# ---- Settings ----
$role = Get-GeminiRole 'review'
Assert-Test 'settings: without the file, the defaults of the role review' ($role.Model -eq 'gemini-4-neon-high' -and $role.Minutes -eq 30 -and $role.FiveHour -eq 0.2 -and $role.Weekly -eq 0.3 -and $role.MaxRuns -eq 2) (ConvertTo-Json $role -Compress)
Assert-Test 'settings: a role without settings is off' ($null -eq (Get-GeminiRole 'other')) ''
$checks = @('decisions', 'design' | ForEach-Object { Get-GeminiRole $_ })
Assert-Test 'settings: the defaults of the roles decisions and design, with the reserve of 10% in each window' ($checks.Count -eq 2 -and -not @($checks | Where-Object { -not $_ -or $_.Model -ne 'gemini-4-neon-high' -or $_.FiveHour -ne 0.1 -or $_.Weekly -ne 0.1 }).Count -and $checks[0].Minutes -eq 20 -and $checks[1].Minutes -eq 30 -and $checks[0].SlotMinutes -eq 5 -and $checks[1].SlotMinutes -eq 5 -and (Get-GeminiRole 'review').SlotMinutes -eq 0) (ConvertTo-Json $checks -Compress)
[IO.File]::WriteAllText($settingsFile, '{ "quotaCacheSeconds": 5, "gemini": { "maxRuns": 1, "roles": { "Review": { "fiveHour": 0.5, "minutes": "12" }, "other": { "model": "gemini-4-carbon-high" } } } }')
$role = Get-GeminiRole 'review'
Assert-Test 'settings: the file replaces its keys only, also in a role of another letter case' ($role.Model -eq 'gemini-4-neon-high' -and $role.Minutes -eq 12 -and $role.FiveHour -eq 0.5 -and $role.Weekly -eq 0.3 -and $role.MaxRuns -eq 1 -and (Get-AgentSettings).quotaCacheSeconds -eq 5) (ConvertTo-Json $role -Compress)
$other = Get-GeminiRole 'other'
Assert-Test 'settings: a new role of the file, with the default limits' ($other.Model -eq 'gemini-4-carbon-high' -and $other.Minutes -eq 30 -and $other.FiveHour -eq 0.2) (ConvertTo-Json $other -Compress)
[IO.File]::WriteAllText($settingsFile, '{ "gemini": { "enabled": false } }')
Assert-Test 'settings: gemini.enabled false turns off each role' ($null -eq (Get-GeminiRole 'review')) ''
[IO.File]::WriteAllText($settingsFile, '{ "gemini": ')
$warnings = @(Get-AgentSettings 3>&1 | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
$role = Get-GeminiRole 'review' 3>$null
Assert-Test 'settings: a broken file gives a warning and the defaults' ($warnings.Count -eq 1 -and "$($warnings[0])".Contains('Agents.json is not used') -and $role.Model -eq 'gemini-4-neon-high' -and $role.MaxRuns -eq 2) "$($warnings -join ' | ')"
Remove-Item -LiteralPath $settingsFile

# ---- Gemini ----
$global:agyUsage = Get-TestUsage -FiveHour 0.9 -Weekly 0.75
$quota = Get-AgentQuota -Client Gemini
$five = Get-Window $quota '5h'
$week = Get-Window $quota 'weekly'
Assert-Test 'Gemini: the windows of the group Gemini Models, a reset of 1970 is none' ($quota.Known -and $quota.Client -eq 'Gemini' -and @($quota.Windows).Count -eq 2 -and $five.Remaining -eq 0.9 -and $null -eq $five.ResetsAt -and $week.Remaining -eq 0.75 -and $week.ResetsAt -eq [datetime]::new(2026, 12, 8, 10, 0, 0, [DateTimeKind]::Utc)) (ConvertTo-Json $quota -Depth 4 -Compress)
Assert-Test 'Gemini: the read is in the cache' ($global:agyReads -eq 1 -and (Test-Path -LiteralPath (Join-Path $quotaFolder 'gemini.json'))) "$global:agyReads"
$global:agyUsage = Get-TestUsage -FiveHour 0.1
$cached = Get-AgentQuota -Client Gemini
Assert-Test 'Gemini: a second read in the time of the cache gives the cache' ($global:agyReads -eq 1 -and (Get-Window $cached '5h').Remaining -eq 0.9 -and (Get-Window $cached 'weekly').ResetsAt -is [datetime] -and @($cached.Windows).Count -eq 2) (ConvertTo-Json $cached -Depth 4 -Compress)
$fresh = Get-AgentQuota -Client Gemini -Fresh
Assert-Test 'Gemini: -Fresh reads again' ($global:agyReads -eq 2 -and (Get-Window $fresh '5h').Remaining -eq 0.1) "$global:agyReads"
$global:agyUsage = 1
$failed = Get-AgentQuota -Client Gemini -Fresh
$after = Get-AgentQuota -Client Gemini
Assert-Test 'Gemini: a failed read is unknown, with the error, and does not replace the cache' (-not $failed.Known -and $failed.Error -match 'exit code 1: not signed in' -and $after.Known -and (Get-Window $after '5h').Remaining -eq 0.1) "$($failed.Error)"
$global:agyUsage = '{"command":{"data":{"groups":[{"name":"Gemini Models","buckets":[{"window":"5h","reset_time":"2026-12-03T15:00:00Z"},{"window":"weekly","remaining_fraction":0.5}]}]}}}'
$partial = Get-AgentQuota -Client Gemini -Fresh
Assert-Test 'Gemini: a window without its part makes the quota unknown' (-not $partial.Known -and $partial.Error -eq 'agy usage gave the window 5h of Gemini without remaining_fraction.') "$($partial.Error)"
$global:agyUsage = '{"command":{"data":{"groups":[{"name":"Claude and GPT models","buckets":[]}]}}}'
$none = Get-AgentQuota -Client Gemini -Fresh
Assert-Test 'Gemini: an answer without the group is unknown' (-not $none.Known -and $none.Error -match 'Gemini Models') "$($none.Error)"
Set-Alias Find-AgyProgram Get-TestNothing -Scope Global
function global:Get-TestNothing { $null }
$missing = Get-AgentQuota -Client Gemini -Fresh
Assert-Test 'Gemini: without agy, unknown' (-not $missing.Known -and $missing.Error -eq 'agy is not installed.') "$($missing.Error)"
Set-Alias Find-AgyProgram Find-TestAgy -Scope Global

# ---- Codex ----
$weekly = @{ usedPercent = 2; windowDurationMins = 10080; resetsAt = 1796000000 }
$limits = @{ limitId = 'codex'; primary = $null; secondary = $weekly; credits = @{ hasCredits = $true; balance = '20542' }; rateLimitReachedType = $null }
$global:codexAnswer = @{
	ordinaryUsageAllowed = $true; rateLimits = $limits; rateLimitsByLimitId = @{ codex = $limits }
	rateLimitResetCredits = @{ availableCount = 2; credits = @(
		@{ id = 'r2'; resetType = 'full'; status = 'available'; expiresAt = 1797000000 }
		@{ id = 'r1'; resetType = 'full'; status = 'available'; expiresAt = 1796500000 }
		@{ id = 'r0'; resetType = 'full'; status = 'consumed'; expiresAt = 1790000000 }
	) }
}
$codex = Get-AgentQuota -Client Codex
$window = Get-Window $codex 'weekly'
Assert-Test 'Codex: the weekly window, its reset, and the answer of the server' ($codex.Known -and @($codex.Windows).Count -eq 1 -and $window.Remaining -eq 0.98 -and $window.ResetsAt -eq [DateTimeOffset]::FromUnixTimeSeconds(1796000000).UtcDateTime -and $codex.Allowed -eq $true) (ConvertTo-Json $codex -Depth 4 -Compress)
Assert-Test 'Codex: the credits and the reset credits, the next expiry of an available one' ($codex.Credits.Balance -eq '20542' -and $codex.ResetCredits.Count -eq 2 -and $codex.ResetCredits.NextExpiry -eq [DateTimeOffset]::FromUnixTimeSeconds(1796500000).UtcDateTime) (ConvertTo-Json $codex.ResetCredits -Compress)
$null = Get-AgentQuota -Client Codex
Assert-Test 'Codex: the read is in the cache' ($global:codexReads -eq 1) "$global:codexReads"
$global:codexAnswer = 'codex is not on PATH.'
$codex = Get-AgentQuota -Client Codex -Fresh
Assert-Test 'Codex: a failed read is unknown' (-not $codex.Known -and $codex.Error -eq 'codex is not on PATH.') "$($codex.Error)"

# ---- Claude ----
$claude = Get-AgentQuota -Client Claude
Assert-Test 'Claude: without the file of the status line, unknown' (-not $claude.Known -and $claude.Error -match 'status line') "$($claude.Error)"
$now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$null = New-Item -ItemType Directory -Force $quotaFolder
# The files of four sessions: the newest data, older data of another session, a broken file, and the file of a session
# of 9 days ago.
function Write-ClaudeFile { param([string]$Session, [string]$Text) $path = Join-Path $quotaFolder "claude-statusline-$Session.json"; [IO.File]::WriteAllText($path, $Text); $path }
$null = Write-ClaudeFile 'new' "{`"written`":$now,`"rate_limits`":{`"five_hour`":{`"used_percentage`":30,`"resets_at`":$($now + 3600)},`"seven_day`":{`"used_percentage`":95,`"resets_at`":$($now - 60)}}}"
$null = Write-ClaudeFile 'older' "{`"written`":$($now - 600),`"rate_limits`":{`"five_hour`":{`"used_percentage`":10,`"resets_at`":$($now + 3600)}}}"
$null = Write-ClaudeFile 'broken' 'not json'
$stale = Write-ClaudeFile 'stale' "{`"written`":$($now - 9 * 86400),`"rate_limits`":{}}"
(Get-Item -LiteralPath $stale).LastWriteTimeUtc = [datetime]::UtcNow.AddDays(-9)
$claude = Get-AgentQuota -Client Claude
$five = Get-Window $claude '5h'
$week = Get-Window $claude 'weekly'
Assert-Test 'Claude: the windows of the newest file of a session; a window whose reset passed is full' ($claude.Known -and [Math]::Round($five.Remaining, 2) -eq 0.7 -and $five.ResetsAt -is [datetime] -and $week.Remaining -eq 1 -and $null -eq $week.ResetsAt -and $claude.DataAt -eq [DateTimeOffset]::FromUnixTimeSeconds($now).UtcDateTime) (ConvertTo-Json $claude -Depth 4 -Compress)
Assert-Test 'Claude: the file of a session older than 8 days is deleted, the others stay' (-not (Test-Path -LiteralPath $stale) -and @(Get-ChildItem -LiteralPath $quotaFolder -Filter 'claude-statusline-*.json').Count -eq 3) ''
Remove-Item -LiteralPath (Join-Path $quotaFolder 'claude-statusline-new.json'), (Join-Path $quotaFolder 'claude-statusline-older.json')
$claude = Get-AgentQuota -Client Claude
Assert-Test 'Claude: only a broken file is unknown' (-not $claude.Known -and $claude.Error -match 'status line') "$($claude.Error)"

# ---- The check of a role ----
$role = Get-GeminiRole 'review'
$quota = [pscustomobject]@{ Known = $true; Error = $null; Windows = @([pscustomobject]@{ Name = '5h'; Remaining = 0.5; ResetsAt = $null }, [pscustomobject]@{ Name = 'weekly'; Remaining = 0.31; ResetsAt = $null }) }
$check = Test-GeminiQuota $role $quota
Assert-Test 'check: enough in both windows' ($check.Ok -and -not $check.Reason) (ConvertTo-Json $check -Compress)
$reset = [datetime]::UtcNow.AddHours(2)
$quota.Windows[0].Remaining = 0.15
$quota.Windows[0].ResetsAt = $reset
$check = Test-GeminiQuota $role $quota
Assert-Test 'check: a low window stops it, with the part, the need, and the time it fills' (-not $check.Ok -and $check.Reason -eq "no quota of Gemini: 5-hour 15% left, needs 20%, fills at $(Format-QuotaTime $reset)" -and $check.Until -eq $reset) "$($check.Reason)"
$quota.Windows[1].Remaining = 0.1
$check = Test-GeminiQuota $role $quota
Assert-Test 'check: two low windows, until the later fill' (-not $check.Ok -and $check.Reason -match '5-hour 15% left, needs 20%, fills at .+; weekly 10% left, needs 30%$' -and $check.Until -eq $reset) "$($check.Reason)"
$check = Test-GeminiQuota $role ([pscustomobject]@{ Known = $false; Error = 'agy is not installed.'; Windows = @() })
Assert-Test 'check: an unknown quota stops it' (-not $check.Ok -and $check.Reason -eq 'the quota of Gemini is unknown: agy is not installed.') "$($check.Reason)"
$check = Test-GeminiQuota $role ([pscustomobject]@{ Known = $true; Error = $null; Windows = @([pscustomobject]@{ Name = 'weekly'; Remaining = 0.9; ResetsAt = $null }, [pscustomobject]@{ Name = 'daily'; Remaining = 0.9; ResetsAt = $null }) })
Assert-Test 'check: a quota without the 5-hour window is unknown' (-not $check.Ok -and $check.Reason -eq 'the quota of Gemini is unknown: agy gave no 5-hour window.') "$($check.Reason)"

Complete-Test
