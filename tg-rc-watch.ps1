<#
.SYNOPSIS
    Background watcher: waits for a Claude Code Remote Control session id to appear
    in a debug log, then sends a Telegram notification with the session name, path
    and control URL — into a per-session-name forum topic (threaded mode).

.DESCRIPTION
    Launched detached by cc.ps1 on every Claude Code start. Reads the bot token and
    chat id from ~/.claude/channels/telegram/.env (same file the built-in telegram
    plugin uses), polls the --debug-file log for the Remote Control session id, and
    sends a message.

    Threaded mode: each distinct session name gets its own forum topic. Works in a
    one-on-one private chat with the bot (TELEGRAM_CHAT_ID = your personal user id)
    as long as the bot has forum topic mode enabled via @BotFather — private-chat
    topics are supported since Bot API 10 (Dec 2025). Also works in a supergroup
    with Topics enabled where the bot is admin with "Manage Topics". A
    name -> message_thread_id map is persisted in cc-topics.json so the same name
    always reuses its topic; a new name creates a new one. If topics aren't enabled
    for the chat or a topic was deleted, it falls back gracefully to a plain
    message.

    All failures are swallowed so this never disturbs the Claude session.
#>
param(
    [Parameter(Mandatory)][string]$LogPath,
    [Parameter(Mandatory)][string]$Name,
    [string]$Path = "",
    [int]$TimeoutSec = 25
)

$ErrorActionPreference = "SilentlyContinue"

# --- Load credentials from ~/.claude/channels/telegram/.env ---
$envFile = Join-Path $env:USERPROFILE ".claude\channels\telegram\.env"
if (-not (Test-Path -LiteralPath $envFile)) { return }

$token = $null
$chatId = $null
foreach ($line in (Get-Content -LiteralPath $envFile)) {
    $t = $line.Trim()
    if ($t -eq "" -or $t.StartsWith("#")) { continue }
    $kv = $t -split '=', 2
    if ($kv.Count -ne 2) { continue }
    $key = $kv[0].Trim()
    $val = $kv[1].Trim().Trim('"').Trim("'")
    switch ($key) {
        "TELEGRAM_BOT_TOKEN" { $token = $val }
        "TELEGRAM_CHAT_ID"   { $chatId = $val }
    }
}
if ([string]::IsNullOrWhiteSpace($token) -or [string]::IsNullOrWhiteSpace($chatId)) { return }

# --- Poll the debug log for the Remote Control session id ---
# The debug log does NOT contain a user-facing claude.ai URL, only the internal
# id, e.g.:  [remote-bridge] Created session cse_01SKZUmCzppMpk5d5vwQvFFC
# The front-end deep link reuses the same suffix but with a "session_" prefix:
#   https://claude.ai/code/session_01SKZUmCzppMpk5d5vwQvFFC
$idRegex    = 'cse_([A-Za-z0-9]+)'
$genericUrl = 'https://claude.ai/code'
$suffix = $null
$deadline = (Get-Date).AddSeconds($TimeoutSec)
while ((Get-Date) -lt $deadline) {
    if (Test-Path -LiteralPath $LogPath) {
        # Claude keeps the log open for writing; read tolerantly and retry on lock.
        $hit = Select-String -LiteralPath $LogPath -Pattern $idRegex -ErrorAction SilentlyContinue |
               Select-Object -First 1
        if ($hit) {
            $suffix = ([regex]$idRegex).Match($hit.Line).Groups[1].Value
            break
        }
    }
    Start-Sleep -Milliseconds 500
}

$url = if ($suffix) { "https://claude.ai/code/session_$suffix" } else { $genericUrl }

# --- Helpers ---------------------------------------------------------------
function ConvertTo-HtmlText([string]$s) {
    $s.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;')
}

# POST a Telegram Bot API method with a JSON body; return the parsed response
# (with .ok / .result) or $null on any failure. Never throws.
function Invoke-Tg([string]$Method, [hashtable]$Body) {
    try {
        $payload = $Body | ConvertTo-Json -Compress
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($payload)
        return Invoke-RestMethod -Uri "https://api.telegram.org/bot$token/$Method" `
            -Method Post -ContentType 'application/json; charset=utf-8' `
            -Body $bytes -TimeoutSec 15
    } catch { return $null }
}

function Read-TopicMap([string]$file) {
    $map = @{}
    if (Test-Path -LiteralPath $file) {
        try {
            $raw = Get-Content -LiteralPath $file -Raw
            if ($raw) {
                (ConvertFrom-Json $raw).PSObject.Properties | ForEach-Object { $map[$_.Name] = $_.Value }
            }
        } catch { $map = @{} }
    }
    return $map
}

function Write-TopicMap([string]$file, [hashtable]$map) {
    try {
        $dir = Split-Path -Parent $file
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        ($map | ConvertTo-Json -Compress) | Set-Content -LiteralPath $file -Encoding UTF8
    } catch { }
}

# Create a forum topic for $name and persist the mapping (locked). Returns the
# new message_thread_id, or $null if topics aren't enabled for the chat.
function New-Topic([string]$file, [string]$key, [string]$name) {
    $created = Invoke-Tg 'createForumTopic' @{ chat_id = $chatId; name = $name }
    if (-not ($created -and $created.ok)) { return $null }
    $tid = $created.result.message_thread_id
    $m = New-Object System.Threading.Mutex($false, 'Local\cc-tg-topics')
    $have = $false; try { $have = $m.WaitOne(10000) } catch { }
    try { $map = Read-TopicMap $file; $map[$key] = $tid; Write-TopicMap $file $map }
    finally { if ($have) { $m.ReleaseMutex() }; $m.Dispose() }
    return $tid
}

# --- Compose message (Telegram HTML): bold name / monospace path / link ---
$text = "<b>$(ConvertTo-HtmlText $Name)</b>`n<code>$(ConvertTo-HtmlText $Path)</code>`n$url"

# --- Resolve the forum topic for this session name -------------------------
# Scope the key by chat id so switching groups doesn't reuse stale thread ids.
$topicsFile = Join-Path $env:USERPROFILE ".claude\channels\telegram\cc-topics.json"
$mapKey = "$chatId|$Name"
$threadId = $null

# Lock around resolve+create so concurrent launches of a new name don't create
# two topics for it.
$mutex = New-Object System.Threading.Mutex($false, 'Local\cc-tg-topics')
$haveLock = $false; try { $haveLock = $mutex.WaitOne(10000) } catch { }
try {
    $map = Read-TopicMap $topicsFile
    if ($map.ContainsKey($mapKey)) { $threadId = $map[$mapKey] }
    if (-not $threadId) {
        $created = Invoke-Tg 'createForumTopic' @{ chat_id = $chatId; name = $Name }
        if ($created -and $created.ok) {
            $threadId = $created.result.message_thread_id
            $map[$mapKey] = $threadId
            Write-TopicMap $topicsFile $map
        }
    }
} finally { if ($haveLock) { $mutex.ReleaseMutex() }; $mutex.Dispose() }

# --- Send (into the topic if we have one) ----------------------------------
$body = @{ chat_id = $chatId; text = $text; parse_mode = 'HTML' }
if ($threadId) { $body['message_thread_id'] = $threadId }
$sent = Invoke-Tg 'sendMessage' $body

# If sending into a cached topic failed (topic deleted?), recreate it once;
# if topics aren't supported at all, fall back to a plain message.
if (-not ($sent -and $sent.ok)) {
    if ($threadId) {
        $threadId = New-Topic $topicsFile $mapKey $Name
        if ($threadId) { $body['message_thread_id'] = $threadId } else { $body.Remove('message_thread_id') }
        Invoke-Tg 'sendMessage' $body | Out-Null
    }
}
