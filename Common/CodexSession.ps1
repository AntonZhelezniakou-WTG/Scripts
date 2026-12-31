# Starts a new Codex session in a folder and names it, for the left pane of AspectReview: codex has no option for a
# name. With ForkFrom, the new session is a fork of that session, with its history, such as for a repeated review. It
# runs `codex app-server` (JSON-RPC over stdio) for the requests thread/start or thread/fork, and thread/name/set, and
# stops it then. When the fork fails, it starts a new session. Codex saves the session at once, with the folder and the
# name: the script checks the file of the session, as codex resume finds a session by its file. The pane then starts it
# with `codex resume <id> <prompt>`, which shows the name from the start.
# Writes one JSON line: { id; forked; error }. id is the session, or $null when there is no session. forked tells
# whether it is a fork of ForkFrom. error is $null, or the reason of the failure: with an id, the session has no name,
# or it is not the fork. The protocol of app-server is experimental and can change with a new Codex.
param(
	[Parameter(Mandatory)]
	[string]$Directory,
	[Parameter(Mandatory)]
	[string]$Name,
	# The session to fork, or none for a new session.
	[string]$ForkFrom,
	# The time for all requests: app-server starts in about a second, and the requests take some seconds.
	[int]$TimeoutSeconds = 60
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Off

$clock = [System.Diagnostics.Stopwatch]::StartNew()
$process = $null
$script:nextId = 0
$sessionId = $null
$sessionFile = $null
$failure = $null
$forked = $false

function Send-Message {
	param([hashtable]$Message)
	$process.StandardInput.WriteLine(($Message | ConvertTo-Json -Depth 10 -Compress))
	$process.StandardInput.Flush()
}

# Sends a request and reads the output until its response. It skips the notifications, and answers a request of the
# server with an error, so that the server does not wait.
function Invoke-Rpc {
	param([string]$Method, [hashtable]$Params)
	$id = ++$script:nextId
	Send-Message @{ jsonrpc = '2.0'; id = $id; method = $Method; params = $Params }
	while ($true) {
		$remaining = $TimeoutSeconds * 1000 - $clock.ElapsedMilliseconds
		$read = $process.StandardOutput.ReadLineAsync()
		if ($remaining -le 0 -or -not $read.Wait([int][Math]::Max(0, $remaining))) { throw "$Method did not answer in $TimeoutSeconds s." }
		$line = $read.Result
		if ($null -eq $line) { throw "codex app-server ended before it answered $Method." }
		$message = try { $line | ConvertFrom-Json -AsHashtable } catch { $null }
		if ($message -isnot [hashtable] -or -not $message.ContainsKey('id')) { continue }
		if ($message.ContainsKey('method')) {
			Send-Message @{ jsonrpc = '2.0'; id = $message.id; error = @{ code = -32601; message = 'AspectReview does not answer this request.' } }
			continue
		}
		if ($message.id -ne $id) { continue }
		if ($message.error) { throw "$Method failed: $($message.error.message)" }
		return $message.result
	}
}

try {
	$codex = Get-Command codex -CommandType Application -ErrorAction SilentlyContinue | Where-Object { $IsLinux -or $_.Source -match '\.(cmd|exe)$' } | Select-Object -First 1
	if (-not $codex) { throw 'codex is not on PATH.' }
	$info = [System.Diagnostics.ProcessStartInfo]::new($codex.Source)
	foreach ($argument in 'app-server', '--listen', 'stdio://') { $info.ArgumentList.Add($argument) }
	$info.UseShellExecute = $false
	$info.CreateNoWindow = $true
	$info.RedirectStandardInput = $true
	$info.RedirectStandardOutput = $true
	$info.RedirectStandardError = $true
	$info.StandardInputEncoding = [System.Text.UTF8Encoding]::new($false)
	$info.StandardOutputEncoding = [System.Text.UTF8Encoding]::new($false)
	$process = [System.Diagnostics.Process]::Start($info)
	# The server logs to stderr: a full pipe would stop it.
	$null = $process.StandardError.ReadToEndAsync()
	$null = Invoke-Rpc 'initialize' @{ clientInfo = @{ name = 'aspect-review'; version = '1.0' } }
	Send-Message @{ jsonrpc = '2.0'; method = 'initialized' }
	$thread = $null
	if ($ForkFrom) {
		# The fork keeps the history; the answer leaves out its turns.
		try {
			$thread = Invoke-Rpc 'thread/fork' @{ threadId = $ForkFrom; excludeTurns = $true }
			if (-not $thread.thread.id) { throw 'thread/fork returned no thread.' }
			$forked = $true
		} catch {
			$failure = "Codex could not fork the session $($ForkFrom): $($_.Exception.Message)"
			$thread = $null
		}
	}
	if (-not $thread) { $thread = Invoke-Rpc 'thread/start' @{ cwd = $Directory } }
	$sessionId = [string]$thread.thread.id
	if (-not $sessionId) { throw 'thread/start returned no thread.' }
	$sessionFile = [string]$thread.thread.path
	$null = Invoke-Rpc 'thread/name/set' @{ threadId = $sessionId; name = $Name }
} catch {
	$failure = @($failure, $_.Exception.Message | Where-Object { $_ }) -join ' '
} finally {
	if ($process) {
		# Without input, the server ends.
		try { $process.StandardInput.Close() } catch { }
		if (-not $process.WaitForExit(5000)) { try { $process.Kill($true) } catch { } }
	}
}
# A session without its file cannot be resumed: the pane then starts a session without a name. Codex can write the file
# a moment later than its answer.
if ($sessionId) {
	$sessions = Join-Path $(if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $HOME '.codex' }) 'sessions'
	$watch = [System.Diagnostics.Stopwatch]::StartNew()
	do {
		$saved = if ($sessionFile) { Test-Path -LiteralPath $sessionFile -PathType Leaf } else { [bool](Get-ChildItem -LiteralPath $sessions -Recurse -File -Filter "rollout-*-$sessionId.jsonl" -ErrorAction SilentlyContinue | Select-Object -First 1) }
		if (-not $saved) { Start-Sleep -Milliseconds 250 }
	} while (-not $saved -and $watch.Elapsed.TotalSeconds -lt 5)
	if (-not $saved) {
		$failure = "Codex did not save the session $sessionId$(if ($failure) { " ($failure)" })."
		$sessionId = $null
		$forked = $false
	}
}
[ordered]@{ id = $(if ($sessionId) { $sessionId }); forked = $forked; error = $failure } | ConvertTo-Json -Compress
