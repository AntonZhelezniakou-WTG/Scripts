$ErrorActionPreference = "Stop"

# `claude` lives in the npm-global bin, which is on the *User* PATH only. A
# psmux/tmux pane (or any leaner parent) can inherit a PATH without it, so the
# `claude` call below would fail with "claude.exe is not recognized". Prepend it
# if missing. Idempotent; no-op when already present.
$npmGlobal = Join-Path $env:APPDATA 'npm'
if ((Test-Path -LiteralPath $npmGlobal) -and (($env:PATH -split ';') -notcontains $npmGlobal)) {
	$env:PATH = "$npmGlobal;$env:PATH"
}

if ($args.Count -gt 0) {
	$targetPath = (Resolve-Path $args[0]).Path
	Set-Location $targetPath
}

$path = (Get-Location).Path
$name = Split-Path -Leaf $path
$name = $name -replace '[^a-zA-Z0-9_.-]', '-'

if ([string]::IsNullOrWhiteSpace($name)) {
	$name = "claude"
}

# Decide whether `claude -c` can actually resume here.
# Claude Code stores sessions per directory under ~/.claude/projects/<encoded-path>,
# where each non-alphanumeric character in the path is replaced with '-'.
# Interactive `--continue` only resumes the most-recent *interactive* session; it
# ignores headless SDK/-p runs (e.g. automated DoR checks) and then fails outright
# with "No conversation found to continue" — it does NOT fall back to a fresh
# start. Interactive turns are tagged promptSource=typed / entrypoint=cli; headless
# ones are promptSource=sdk / entrypoint=sdk-cli. So counting *any* .jsonl gives
# false positives in dirs full of automation: inspect the most-recent file and pass
# -c only if it holds a genuine typed (interactive) user turn. Otherwise start fresh.
$encoded = $path -replace '[^a-zA-Z0-9]', '-'
$sessionDir = Join-Path $env:USERPROFILE ".claude\projects\$encoded"
$hasSession = $false
if (Test-Path $sessionDir) {
	$recent = Get-ChildItem -Path $sessionDir -Filter *.jsonl -File -ErrorAction SilentlyContinue |
		Sort-Object LastWriteTime -Descending | Select-Object -First 1
	if ($recent) {
		# Stream the file via an explicitly-disposed StreamReader. Do NOT use
		# [IO.File]::ReadLines with `break`: PowerShell's foreach does not dispose
		# the enumerator on break (unlike C#), so the underlying read handle leaks
		# and lingers in this pwsh process. A leftover read-share handle blocks
		# Claude's append-on-resume -> `claude -c` then dies with EBUSY and we'd
		# wrongly fall back to a new session. try/finally guarantees release.
		$reader = [System.IO.StreamReader]::new($recent.FullName)
		try {
			while ($null -ne ($line = $reader.ReadLine())) {
				if ([string]::IsNullOrWhiteSpace($line)) { continue }
				try { $o = $line | ConvertFrom-Json } catch { continue }
				if ($o.type -eq 'user' -and -not $o.isMeta -and $o.message -and
					($o.promptSource -eq 'typed' -or $o.entrypoint -eq 'cli')) {
					$hasSession = $true
					break
				}
			}
		} finally {
			$reader.Dispose()
		}
	}
}

# Only pass -c (continue) if a session exists; otherwise start fresh.
# NB: must stay an array — `$x = if (...) { @('-c') }` unwraps to the string '-c',
# and splatting a string enumerates it as chars ('-', 'c'), so claude would get
# '-' as its initial prompt. @(...) around the statement keeps it an array.
$continue = @(if ($hasSession) { '-c' })

# Telegram launch notification (fire-and-forget).
# Claude writes its debug log to $rcLog; a detached watcher tails it for the
# Remote Control URL and sends a Telegram message with the session name + URL.
# Runs unconditionally on every launch (including resumes). Never blocks the TUI.
#
# Use a fresh GUID-named log per launch (NOT $PID): when cc runs as a function
# in a persistent shell, $PID is identical across launches, so a $PID-named log
# would be reused and the watcher would read a stale (previous) session id.
$rcLog = Join-Path $env:TEMP ("cc-rc-{0}.log" -f [guid]::NewGuid().ToString('N'))

# Best-effort cleanup of old logs so TEMP doesn't accumulate them.
Get-ChildItem -Path $env:TEMP -Filter 'cc-rc-*.log' -File -ErrorAction SilentlyContinue |
	Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-1) } |
	Remove-Item -Force -ErrorAction SilentlyContinue
$watcher = Join-Path $PSScriptRoot "tg-rc-watch.ps1"
if (Test-Path -LiteralPath $watcher) {
	Start-Process -FilePath "pwsh" -WindowStyle Hidden -ErrorAction SilentlyContinue -ArgumentList @(
		'-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $watcher,
		'-LogPath', $rcLog, '-Name', $name, '-Path', $path
	)
}

# cwd is already set to $path (Set-Location above), so no path is passed as a
# positional — passing it would land in Claude as the first prompt.
$sw = [System.Diagnostics.Stopwatch]::StartNew()
claude @continue -n $name --remote-control --debug-file $rcLog
$sw.Stop()

# `claude -c` aborts (non-zero exit, within seconds, before the UI ever loads) when
# the most-recent conversation can't be resumed even though a session file exists:
# it's a headless SDK/-p run, it's locked by another live instance (EBUSY), or it's
# corrupt/too large. The heuristic above can't predict all of those, so if a -c
# launch dies fast, fall back to a fresh session instead of dumping the user back at
# an empty prompt. The elapsed-time guard ensures a normal long-lived session that
# later exits non-zero (e.g. a crash after real use) is NOT silently relaunched.
if ($continue.Count -gt 0 -and $LASTEXITCODE -ne 0 -and $sw.Elapsed.TotalSeconds -lt 20) {
	Write-Warning "Could not continue the previous session here; starting a new one."
	claude -n $name --remote-control --debug-file $rcLog
}