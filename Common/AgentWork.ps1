# Helpers of the commands that divide their terminal tab into panes of agents, Impl and Investigate, and of AspectReview
# and ReviewPR: questions in the console, background commands, files and templates, sessions of Claude and Codex, the
# division of the tab, and the top pane with the links.

# ---- Questions ----

function Write-AgentNotice {
	param([string]$Text)
	Write-Host $Text -ForegroundColor Yellow
}

# An answer to a question, without the spaces around it. At the end of redirected input, Read-Host gives no output: the
# answer is then empty, so that Test-AgentNoMoreAnswers can stop the question.
function Read-AgentAnswer {
	param([string]$Prompt)
	"$(Read-Host $Prompt)".Trim()
}

# Whether a question cannot get another answer: with redirected input, an empty answer is the end of the input, and the
# question would ask again forever.
function Test-AgentNoMoreAnswers {
	param([string]$Typed)
	[Console]::IsInputRedirected -and -not $Typed
}

# Whether a cancel came before, without a wait: an Esc, N, or its key in the Russian layout among the keys of this
# console (the others go), or CancelFile with the text CancelToken. For the cases in which the action asks or waits for
# a text instead of Wait-AgentStart.
function Test-AgentCanceled {
	param([string]$CancelFile, [string]$CancelToken)
	$canceled = $false
	try { while ([Console]::KeyAvailable) { $key = [Console]::ReadKey($true); if ($key.Key -eq 'Escape' -or "$($key.KeyChar)" -in 'n', 'N', 'т', 'Т') { $canceled = $true } } } catch { }
	if ($CancelFile -and $CancelToken) {
		$text = try { [IO.File]::ReadAllText($CancelFile).Trim() } catch { '' }
		if ($text -ceq $CancelToken) { $canceled = $true; try { [IO.File]::Delete($CancelFile) } catch { } }
	}
	$canceled
}
# Waits before an action that starts by itself, such as the action of a button of a top pane, and counts the seconds
# down in one line. Esc, N, or its key in the Russian layout cancels the action, also when it came before the wait,
# such as while the plan was built; Enter or Y starts it at once, but only during the wait. CancelFile with the text
# CancelToken cancels it too: the top pane writes it when you press Esc there. StateFile gets the token and the end of
# the wait, "<token> started" or "<token> canceled": the top pane then knows that a cancel comes too late. The check of
# CancelFile after "started" closes the gap between the two panes. Without a console for the keys, the action starts
# after the wait. Returns whether the action starts.
function Wait-AgentStart {
	param([int]$Seconds = 5, [string]$What = 'The action', [string]$CancelFile, [string]$CancelToken, [string]$StateFile)
	$cancel = { param($Key) $Key.Key -eq 'Escape' -or "$($Key.KeyChar)" -in 'n', 'N', 'т', 'Т' }
	$fromPane = {
		if (-not $CancelFile -or -not $CancelToken) { return $false }
		$text = try { [IO.File]::ReadAllText($CancelFile).Trim() } catch { '' }
		$text -ceq $CancelToken
	}
	$mark = { param($State) if ($StateFile -and $CancelToken) { try { [IO.File]::WriteAllText($StateFile, "$CancelToken $State") } catch { } } }
	$canceled = & $fromPane
	try { while ([Console]::KeyAvailable) { if (& $cancel ([Console]::ReadKey($true))) { $canceled = $true } } } catch { }
	$width = try { [Console]::WindowWidth - 1 } catch { 0 }
	$watch = [Diagnostics.Stopwatch]::StartNew()
	$shown = -1
	while (-not $canceled) {
		$left = [int][Math]::Ceiling($Seconds - $watch.Elapsed.TotalSeconds)
		if ($left -le 0) { break }
		if ($left -ne $shown) {
			# One row: a wrapped line would leave a broken row at each second.
			$line = "$What starts in $left s: Esc cancels, Enter starts now."
			if ($width -gt 0 -and $line.Length -gt $width) { $line = "Starts in $left s: Esc cancels." }
			if ($width -gt 0 -and $line.Length -gt $width) { $line = $line.Substring(0, $width) }
			Write-Host "`r$($line.PadRight([Math]::Max($line.Length, [Math]::Min($width, 60))))" -ForegroundColor Cyan -NoNewline
			$shown = $left
		}
		$key = try { if ([Console]::KeyAvailable) { [Console]::ReadKey($true) } } catch { $null }
		if ($key) {
			if (& $cancel $key) { $canceled = $true; break }
			if ($key.Key -eq 'Enter' -or "$($key.KeyChar)" -in 'y', 'Y', 'н', 'Н') { break }
		}
		if (& $fromPane) { $canceled = $true; break }
		Start-Sleep -Milliseconds 100
	}
	if ($shown -ge 0) { Write-Host '' }
	if (-not $canceled) {
		& $mark 'started'
		# An Esc of the top pane that came before it saw "started".
		if (& $fromPane) { $canceled = $true }
	}
	if ($canceled) {
		& $mark 'canceled'
		if (& $fromPane) { try { [IO.File]::Delete($CancelFile) } catch { } }
		Write-Host 'Canceled: nothing changed.' -ForegroundColor Yellow
		Start-Sleep -Milliseconds 1500
		return $false
	}
	$true
}
# Asks a question with an answer yes or no. Enter gives the Default. Y, or its key in the Russian layout, answers yes; N,
# its key in the Russian layout, or Esc answers no. With redirected input, the answer is a line.
function Read-AgentYesNo {
	param([string]$Question, [bool]$Default = $true)
	$keys = if ($Default) { '[Y/n]' } else { '[y/N]' }
	Write-Host "$Question $keys " -ForegroundColor Cyan -NoNewline
	if ([Console]::IsInputRedirected) {
		$line = ([string][Console]::In.ReadLine()).Trim()
		Write-Host $line
		if (-not $line) { return $Default }
		return $line -match '^[yYнН]'
	}
	while ($true) {
		$key = [Console]::ReadKey($true)
		if ($key.Key -eq 'Enter') { Write-Host $(if ($Default) { 'yes' } else { 'no' }); return $Default }
		if ("$($key.KeyChar)" -in 'y', 'Y', 'н', 'Н') { Write-Host 'yes'; return $true }
		if ($key.Key -eq 'Escape' -or "$($key.KeyChar)" -in 'n', 'N', 'т', 'Т') { Write-Host 'no'; return $false }
	}
}

# A text that the user writes in micro, or in the console without micro. The editor starts with Initial and the Hint
# line, which goes away. Returns the text without the spaces around it.
function Read-AgentText {
	param([string]$Path, [string]$Initial, [string]$Hint)
	if (($editor = Get-TextEditor)) {
		[IO.File]::WriteAllText($Path, "$(if ($Initial) { "$($Initial.TrimEnd())`n" })`n`n$Hint`n", [Text.UTF8Encoding]::new($false))
		& $editor $Path
		$text = [IO.File]::ReadAllText($Path)
	} else {
		Write-Host 'micro is not installed (https://micro-editor.github.io). Write the text here, and end it with an empty line.' -ForegroundColor Yellow
		$lines = while ($true) { $line = [Console]::ReadLine(); if ($null -eq $line -or -not $line.Trim()) { break }; $line }
		$text = (@(@($Initial | Where-Object { $_ }) + @($lines)) -join "`n")
	}
	(@(($text -split '\r?\n') | Where-Object { $_.Trim() -ne $Hint }) -join "`n").Trim()
}

# ---- Background commands ----

# A value for the command line of Start-Process, which joins the arguments with spaces: quotes for a value with a space or
# a quote, with the backslashes before a quote doubled.
function ConvertTo-AgentArgumentText {
	param([string]$Value)
	if ($Value -and $Value -notmatch '[\s"]') { return $Value }
	$escaped = [regex]::Replace($Value, '(\\*)"', { param($match) ($match.Groups[1].Value * 2) + '\"' })
	$escaped = [regex]::Replace($escaped, '(\\+)$', { param($match) $match.Groups[1].Value * 2 })
	"`"$escaped`""
}

# Starts a script of the scripts folder, such as GetContext.ps1 or Common\CodexSession.ps1, in a PowerShell of its own,
# which writes into two temp files.
function Start-AgentBackground {
	param([string]$Script, [string[]]$Arguments)
	$base = Join-Path ([IO.Path]::GetTempPath()) "agent-$([guid]::NewGuid().ToString('N'))"
	[IO.File]::WriteAllText("$base.out", '')
	[IO.File]::WriteAllText("$base.err", '')
	$all = @('-NoProfile', '-NonInteractive', '-File', (ConvertTo-AgentArgumentText (Join-Path (Split-Path $PSScriptRoot) $Script))) + @($Arguments | ForEach-Object { ConvertTo-AgentArgumentText $_ })
	$process = Start-Process (Get-Process -Id $PID).Path -ArgumentList $all -RedirectStandardOutput "$base.out" -RedirectStandardError "$base.err" -NoNewWindow -PassThru
	# Without the handle, the process object can lose the exit code when the process ends.
	$null = $process.Handle
	[pscustomobject]@{ Process = $process; Output = "$base.out"; Errors = "$base.err" }
}

# Waits for a command of Start-AgentBackground, at most Seconds. Returns Code (-1 when it did not end in time), Output, and
# Errors.
function Wait-AgentBackground {
	param([object]$Run, [string]$What, [int]$Seconds = 600)
	if (-not $Run) { return $null }
	if (-not $Run.Process.HasExited) { Write-Host "Waiting for $What..." -ForegroundColor DarkGray }
	if ($Run.Process.WaitForExit($Seconds * 1000)) {
		$code = $Run.Process.ExitCode
	} else {
		try { $Run.Process.Kill($true) } catch { }
		$code = -1
	}
	$result = [pscustomobject]@{
		Code = $code
		Output = @(Get-Content -LiteralPath $Run.Output -Encoding utf8 -ErrorAction SilentlyContinue)
		Errors = @(Get-Content -LiteralPath $Run.Errors -Encoding utf8 -ErrorAction SilentlyContinue)
	}
	Remove-Item -LiteralPath $Run.Output, $Run.Errors -ErrorAction SilentlyContinue
	$result
}

# The folder that a command of the scripts writes on standard output (GetContext, GetPR), or $null. Exit code 2 gives a
# folder with missing parts.
function Get-AgentResultFolder {
	param([object]$Result)
	if (-not $Result -or $Result.Code -notin 0, 2) { return $null }
	$line = @($Result.Output | Where-Object { "$_".Trim() }) | Select-Object -Last 1
	if ($line -and (Test-Path -LiteralPath $line.Trim() -PathType Container)) { $line.Trim() }
}

# Why a command of Start-AgentBackground gave no result: its exit code and the last lines of its errors.
function Get-AgentResultProblem {
	param([object]$Result)
	if (-not $Result) { return 'it did not run' }
	if ($Result.Code -eq -1) { return 'it did not end in time' }
	$text = (@($Result.Errors | Where-Object { "$_".Trim() }) | Select-Object -Last 2) -join ' '
	"exit code $($Result.Code)$(if ($text) { ": $text" })"
}

# The Codex session of Common\CodexSession.ps1 in a folder: a new session with the name, or a fork of ForkFrom. Returns
# { id; forked; error }.
function New-AgentCodexSession {
	param([string]$Directory, [string]$Name, [string]$ForkFrom)
	$arguments = @('-Directory', $Directory, '-Name', $Name) + @(if ($ForkFrom) { '-ForkFrom', $ForkFrom })
	$result = Wait-AgentBackground (Start-AgentBackground 'Common\CodexSession.ps1' $arguments) 'the Codex session' 120
	$line = @($result.Output | Where-Object { "$_".Trim() }) | Select-Object -Last 1
	$parsed = if ($line) { try { $line | ConvertFrom-Json } catch { $null } }
	if ($parsed) { $parsed } else { [pscustomobject]@{ id = $null; forked = $false; error = 'CodexSession.ps1 gave no result.' } }
}

# ---- Files ----

function Get-AgentNow { [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture) }

# Writes a file at once, so that a pane or an agent never reads a part of it.
function Write-AgentFile {
	param([string]$Path, [string]$Text)
	$temp = "$Path.$PID.tmp"
	[IO.File]::WriteAllText($temp, $Text, [Text.UTF8Encoding]::new($false))
	Move-Item -LiteralPath $temp -Destination $Path -Force
}

# The name of a folder of a work: the letters and the digits of a text, joined with _, 60 characters at most. The letters
# of all languages stay: the folder is local.
function ConvertTo-AgentWorkName {
	param([string]$Text)
	$result = ''
	foreach ($word in @([regex]::Matches([string]$Text, '[\p{L}\p{N}]+') | ForEach-Object Value)) {
		$next = if ($result) { "$($result)_$word" } else { $word }
		if ($next.Length -gt 60) {
			if (-not $result) { $result = $word.Substring(0, 60) }
			break
		}
		$result = $next
	}
	$result
}

# ---- Sessions ----

# The file of a Claude session. Claude keeps a session in the project folder of the folder where it started, also when
# `claude --resume` continues it in another folder: the file is in the project of Directory, or else in another project.
function Find-ClaudeSessionFile {
	param([string]$Id, [string]$Directory)
	if ($Id -notmatch '^[0-9A-Fa-f-]{36}$') { return $null }
	$projects = Join-Path $(if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HOME '.claude' }) 'projects'
	if ($Directory) {
		$file = Get-Item -LiteralPath (Join-Path $projects "$($Directory.TrimEnd('\', '/') -replace '[^A-Za-z0-9]', '-')\$Id.jsonl") -ErrorAction SilentlyContinue
		if ($file) { return $file }
	}
	Get-ChildItem -Path (Join-Path $projects "*\$Id.jsonl") -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1
}

function Test-ClaudeSessionFile {
	param([string]$Id, [string]$Directory)
	[bool](Find-ClaudeSessionFile $Id $Directory)
}

# The file of a Codex session in the sessions of Codex, or $null.
function Find-CodexSessionFile {
	param([string]$Id)
	if ($Id -notmatch '^[0-9A-Za-z-]+\z') { return $null }
	$sessions = Join-Path $(if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $HOME '.codex' }) 'sessions'
	# The ID in the name is unique: the search stops at the first match.
	Get-ChildItem -LiteralPath $sessions -Recurse -File -Filter "rollout-*-$Id.jsonl" -ErrorAction SilentlyContinue | Select-Object -First 1
}

# The sessions that the headers of the exchange files of an issue in the folder name (.Comm_*.md, the lines Client and
# Session before the first empty line), by agent: the newest file of an agent wins. Issue and ResumeAgent read them. The
# agents write to the files: Get-Content closes each file, also after the header.
function Get-ExchangeSessions {
	param([string]$Folder)
	$result = @{}
	foreach ($file in @(Get-ChildItem -LiteralPath $Folder -File -Force -Filter '.Comm_*.md' -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc)) {
		$client = $null
		$session = $null
		foreach ($line in @(Get-Content -LiteralPath $file.FullName -TotalCount 25 -Encoding utf8 -ErrorAction SilentlyContinue)) {
			if (-not $line.Trim()) { break }
			if ($line -match '^Client:\s*(Claude|Codex)\s*$') { $client = (Get-Culture).TextInfo.ToTitleCase($Matches[1].ToLowerInvariant()) }
			elseif ($line -match '^Session:\s*(\S+)') { $session = $Matches[1] }
		}
		if ($client -and $session) { $result[$client] = $session }
	}
	$result
}

# Whether Codex has the session: its file in the sessions of Codex.
function Test-CodexSessionFile {
	param([string]$Id)
	[bool](Find-CodexSessionFile $Id)
}

# ---- The trust of Claude ----

# Claude Code asks whether you trust the folder in which it starts, also with --dangerously-skip-permissions, until the
# projects of its configuration file give the folder hasTrustDialogAccepted. It also trusts a folder below a trusted
# folder, but in a Git checkout only up to the root of the checkout, and a worktree as its main checkout. Thus a new clone,
# or a worktree of a main checkout without the answer, asks. Grant-ClaudeFolderTrust writes the answer for the folder of
# an agent pane, as the trust dialog does, so that the agent starts without the question.

# The configuration file of Claude Code: .claude.json in CLAUDE_CONFIG_DIR, or else in the home folder.
function Get-ClaudeConfigPath {
	Join-Path $(if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { $HOME }) '.claude.json'
}

# The path of an existing folder as the disk gives it: each link in it, such as a junction as worktreeBase, replaced by
# its target, the names in their letter case on the disk, and an upper-case drive letter. A short (8.3) name stays as it
# is: the search of a folder by its name does not find it. $null when a folder of the path is missing or a link cannot be
# followed.
function Get-RealFolderPath {
	param([string]$Path, [int]$Depth = 0)
	$root = [IO.Path]::GetPathRoot($Path)
	if (-not $root -or $Depth -gt 8) { return $null }
	if ($root -match '^[A-Za-z]:') { $root = $root.Substring(0, 1).ToUpperInvariant() + $root.Substring(1) }
	$current = [IO.DirectoryInfo]::new($root)
	foreach ($name in $Path.Substring($root.Length).Split([char[]]@('\', '/'), [StringSplitOptions]::RemoveEmptyEntries)) {
		$next = try { @($current.EnumerateDirectories($name))[0] } catch { $null }
		if (-not $next) {
			$next = [IO.DirectoryInfo]::new([IO.Path]::Join($current.FullName, $name))
			if (-not $next.Exists) { return $null }
		}
		if ($next.LinkTarget) {
			$target = try { $next.ResolveLinkTarget($true) } catch { $null }
			$real = if ($target) { Get-RealFolderPath $target.FullName ($Depth + 1) }
			if (-not $real) { return $null }
			$next = [IO.DirectoryInfo]::new($real)
		}
		$current = $next
	}
	$current.FullName
}

# The keys of a folder in the projects of .claude.json: its full path with forward slashes. Claude Code looks up the
# real path of its folder (Get-RealFolderPath); that key comes too when it differs.
function Get-ClaudeProjectKeys {
	param([string]$Folder)
	$full = [IO.Path]::GetFullPath($Folder)
	if ($full.Length -gt [IO.Path]::GetPathRoot($full).Length) { $full = $full.TrimEnd('\', '/') }
	# Select-Object -Unique compares with the letter case, as Claude Code compares the keys.
	@($full, (Get-RealFolderPath $full)) | Where-Object { $_ } | ForEach-Object { $_.Replace('\', '/') } | Select-Object -Unique
}

# Whether the projects of the JSON text give each key hasTrustDialogAccepted.
function Test-ClaudeTrustedKeys {
	param([string]$Text, [string[]]$Keys)
	$projects = ([Text.Json.Nodes.JsonNode]::Parse($Text))['projects']
	if ($projects -isnot [Text.Json.Nodes.JsonObject]) { return $false }
	foreach ($key in $Keys) {
		$entry = $projects[$key]
		if ($entry -isnot [Text.Json.Nodes.JsonObject] -or "$($entry['hasTrustDialogAccepted']?.ToJsonString())" -ne 'true') { return $false }
	}
	$true
}

# Takes the lock of Claude Code on its configuration file: the folder <file>.lock of proper-lockfile, which only one
# process can make. The function makes a folder of its own and renames it to the lock, which fails when the lock exists.
# Claude Code holds the lock for a short time; the function waits for TimeoutSeconds at most. Returns the path of the
# lock, or $null.
function Enter-ClaudeConfigLock {
	param([string]$Config, [double]$TimeoutSeconds = 5)
	$lock = "$Config.lock"
	$own = "$lock.$([guid]::NewGuid().ToString('N'))"
	$null = [IO.Directory]::CreateDirectory($own)
	try {
		$watch = [Diagnostics.Stopwatch]::StartNew()
		while ($true) {
			try {
				[IO.Directory]::Move($own, $lock)
				return $lock
			} catch [IO.IOException] {
				if (-not [IO.Directory]::Exists($lock)) { throw }
			}
			if ($watch.Elapsed.TotalSeconds -ge $TimeoutSeconds) { return $null }
			Start-Sleep -Milliseconds 50
		}
	} finally {
		if ([IO.Directory]::Exists($own)) { [IO.Directory]::Delete($own) }
	}
}

# Writes the answer of the trust dialog of Claude Code for the Folder into the projects of .claude.json, unless they
# have it. A new entry has the fields of a new project of Claude Code. Claude Code reads the file again under its lock
# before each change: the function changes the file under the same lock, and replaces it with a whole new file. Without
# the file, such as before the first start of Claude Code, the function changes nothing. A problem stops nothing: the
# function tells it, and Claude asks.
function Grant-ClaudeFolderTrust {
	param([string]$Folder, [string]$Program, [double]$LockSeconds = 5)
	if (-not $Folder) { return }
	$config = Get-ClaudeConfigPath
	if (-not (Test-Path -LiteralPath $config -PathType Leaf)) { return }
	try {
		$keys = @(Get-ClaudeProjectKeys $Folder)
		# Without the lock, Claude Code can be in the middle of a write: such a text goes on to the read under the lock.
		$trusted = try { Test-ClaudeTrustedKeys ([IO.File]::ReadAllText($config)) $keys } catch { $false }
		if ($trusted) { return }
		$lock = Enter-ClaudeConfigLock $config $LockSeconds
		if (-not $lock) { throw "another process held $config.lock for $LockSeconds seconds" }
		$temp = "$config.$([guid]::NewGuid().ToString('N')).tmp"
		try {
			$root = [Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText($config))
			if ($root -isnot [Text.Json.Nodes.JsonObject]) { throw "$config holds no JSON object" }
			$projects = $root['projects']
			if ($projects -isnot [Text.Json.Nodes.JsonObject]) {
				$projects = [Text.Json.Nodes.JsonObject]::new()
				$root['projects'] = $projects
			}
			$changed = $false
			foreach ($key in $keys) {
				$entry = $projects[$key]
				if ($entry -is [Text.Json.Nodes.JsonObject]) {
					if ("$($entry['hasTrustDialogAccepted']?.ToJsonString())" -eq 'true') { continue }
					$entry['hasTrustDialogAccepted'] = [Text.Json.Nodes.JsonNode]::Parse('true')
				} else {
					$projects[$key] = [Text.Json.Nodes.JsonNode]::Parse('{"allowedTools":[],"mcpContextUris":[],"mcpServers":{},"enabledMcpjsonServers":[],"disabledMcpjsonServers":[],"hasTrustDialogAccepted":true,"hasClaudeMdExternalIncludesApproved":false,"hasClaudeMdExternalIncludesWarningShown":false}')
				}
				$changed = $true
			}
			if (-not $changed) { return }
			# As Claude Code writes it: indented by two spaces, other characters than ASCII without escapes.
			$options = [Text.Json.JsonSerializerOptions]::new()
			$options.WriteIndented = $true
			$options.Encoder = [Text.Encodings.Web.JavaScriptEncoder]::UnsafeRelaxedJsonEscaping
			[IO.File]::WriteAllText($temp, $root.ToJsonString($options), [Text.UTF8Encoding]::new($false))
			[IO.File]::Move($temp, $config, $true)
		} finally {
			if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
			[IO.Directory]::Delete($lock)
		}
	} catch {
		Write-Host "$Program could not mark $Folder as trusted for Claude ($($_.Exception.Message)): Claude asks whether you trust it." -ForegroundColor Yellow
	}
}

# The sessions that a process runs now, such as an agent in another tab: their IDs are on its command line. A
# ResumeAgent that prepares a session runs it too: its agent pane has the ID only in its encoded command until the agent
# starts, and ResumeAgent keeps the lock file of the session open until its top pane ends (Test-ResumeAgentLock).
# OwnLock: the lock file of the ResumeAgent of this process, which does not count.
function Get-OpenAgentSessions {
	param([string[]]$Ids, [IO.FileStream]$OwnLock)
	$commandLines = @(Get-ProcessCommandLines)
	@($Ids | Where-Object { $_ } | Where-Object { $id = $_; @($commandLines | Where-Object { $_.Contains($id) }).Count -or (Test-ResumeAgentLock $id $OwnLock) })
}

# The lock file that ResumeAgent keeps open for a session in the temp folder.
function Get-ResumeAgentLockPath {
	param([string]$Id)
	Join-Path ([IO.Path]::GetTempPath()) "resumeagent-session-$Id.lock"
}

# Whether another ResumeAgent keeps the lock file of the session open. The check opens the file for a moment and changes
# nothing; ResumeAgent keeps it open without sharing.
function Test-ResumeAgentLock {
	param([string]$Id, [IO.FileStream]$OwnLock)
	if ($Id -notmatch '^[0-9A-Za-z-]+\z') { return $false }
	$path = Get-ResumeAgentLockPath $Id
	if ($OwnLock -and $OwnLock.Name -eq $path) { return $false }
	if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $false }
	try { [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite).Dispose(); $false } catch [IO.FileNotFoundException] { $false } catch [IO.IOException] { $true } catch { $false }
}

# ---- ediProd ----

# Takes the task at the start of the work, as AspectReview does: TakeTask assigns a task without an assignee to you, into
# work (WRK) when you have no other task in work, or else with the status SUS. A problem does not stop the command.
function Invoke-AgentTakeTask {
	param([string]$TaskId, [string]$Program)
	$script = Join-Path (Split-Path $PSScriptRoot) 'TakeTask.ps1'
	$taken = @(& (Get-Process -Id $PID).Path -NoProfile -File $script $TaskId -NoLogin 2>&1 | ForEach-Object { "$_".Trim() } | Where-Object { $_ })
	$code = $LASTEXITCODE
	if ($code -eq 130) { throw [System.Management.Automation.PipelineStoppedException]::new() }
	$text = if ($taken.Count) { $taken[-1] -replace '^TakeTask: ', '' } else { 'TakeTask gave no result.' }
	if ($code) { Write-Host "$Program could not take the task: $text" -ForegroundColor Yellow } else { Write-Host $text -ForegroundColor DarkGray }
}

# ---- The tab ----

# The settings of a Claude session of the agent panes (claude --settings): the hooks of the Script for PostToolUse,
# UserPromptSubmit, and Stop, which run pwsh without a shell, with the folder of the work. Guard adds PreToolUse for the
# tools that change files, such as for a hook that refuses changes of the clones that only the agents read. Returns the
# path of claude-settings.json in the folder.
function Write-ClaudeHookSettings {
	param([string]$Folder, [string]$Script, [switch]$Guard)
	$hook = [ordered]@{ type = 'command'; command = (Get-PwshCommand); args = @('-NoProfile', '-NonInteractive', '-File', $Script, '-Folder', $Folder); timeout = 30 }
	$hooks = [ordered]@{}
	if ($Guard) { $hooks.PreToolUse = @([ordered]@{ matcher = 'Edit|Write|MultiEdit|NotebookEdit'; hooks = @($hook) }) }
	$hooks.PostToolUse = @([ordered]@{ matcher = '*'; hooks = @($hook) })
	$hooks.UserPromptSubmit = @([ordered]@{ hooks = @($hook) })
	$hooks.Stop = @([ordered]@{ hooks = @($hook) })
	$path = Join-Path $Folder 'claude-settings.json'
	Write-AgentFile $path (ConvertTo-Json -InputObject ([ordered]@{ hooks = $hooks }) -Depth 8)
	$path
}

# Divides the tab in which the command runs: its pane stays on the top; Codex goes below it on the left, and Claude on
# the right, both in the Directory. Each agent pane waits for its start file (New-PaneArguments in common.ps1):
# Start-AgentPanes writes the prompts when the work is ready, and Stop-AgentPanes stops the panes when the command stops
# before. CodexResume gives the arguments of `codex` for the session of Start-AgentPanes. Without CodexCommand, Claude
# alone goes below the pane of the command, such as in an important work of Impl, and Left is $null. In Windows
# Terminal, the division waits until the tab of the command can take it, also when you are in another tab
# (Invoke-OwnTabCommand). Rex divides the tab at once (Split-RexTab of Common\Rex.ps1). Returns the start files, Left
# and Right.
function Split-AgentTab {
	param([string]$Terminal, [string]$Title, [string]$Directory, [string[]]$CodexCommand, [string[]]$CodexResume, [string[]]$ClaudeCommand, [int]$Rows, [string]$TabColor, [string]$Program, [string]$Waiting)
	$prefix = $Program.ToLowerInvariant()
	# A start file that no pane read stays, and so do the files of a background command that stopped: remove those of
	# earlier days. Remove the lock files of the tasks, such as impl-task-<key>.lock, only 30 days after their last run. A
	# run that opens a lock file while it is removed can stop. An open lock file stays.
	Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -File -ErrorAction SilentlyContinue |
		Where-Object { ($_.Name -like "$prefix-*" -or $_.Name -like 'agent-*') -and $_.LastWriteTime -lt (Get-Date).AddDays($(if ($_.Extension -eq '.lock') { -30 } else { -1 })) } | Remove-Item -ErrorAction SilentlyContinue
	$startName = Join-Path ([IO.Path]::GetTempPath()) "$prefix-$([guid]::NewGuid().ToString('N'))"
	$solo = -not @($CodexCommand | Where-Object { $_ }).Count
	$panes = [pscustomobject]@{ Left = $(if (-not $solo) { "$startName.left" }); Right = "$startName.right" }
	$leftArguments = if (-not $solo) { New-PaneArguments $Directory $CodexCommand $null $panes.Left -Session @{ Arguments = $CodexResume } -Program $Program -Waiting $Waiting }
	$rightArguments = New-PaneArguments $Directory $ClaudeCommand $null $panes.Right -Program $Program -Waiting $Waiting
	Grant-ClaudeFolderTrust $Directory $Program
	if (Test-RexProgram $Terminal) {
		$pwsh = (Get-Process -Id $PID).Path
		# The header of a pane names its agent. An agent alone can be Codex, such as in UatDoc.
		$agentPanes = @(
			if (-not $solo) { @{ Label = 'Codex'; Directory = $Directory; Command = @($pwsh) + $leftArguments } }
			@{ Label = $(if ([IO.Path]::GetFileNameWithoutExtension($ClaudeCommand[0]) -eq 'codex') { 'Codex' } else { 'Claude' }); Directory = $Directory; Command = @($pwsh) + $rightArguments }
		)
		Split-RexTab -Terminal $Terminal -Title $Title -TabColor $TabColor -Rows $Rows -TabRows (Get-RexPaneRows) -Panes $agentPanes
		return $panes
	}
	# The padding of the panes and the border between them take about one row (see Common\AspectReviewPane.ps1).
	$tabRows = try { $Host.UI.RawUI.WindowSize.Height } catch { 0 }
	if ($tabRows -le 0) { $tabRows = 40 }
	$share = [Math]::Min(0.5, [Math]::Max(0.02, ($Rows + 1.35) / $tabRows))
	# The tab shows the title and the color of its active pane. The agents set titles of their own, which the panes ignore.
	$options = @('--title', (ConvertTo-WtArg $Title), '--suppressApplicationTitle')
	if ($TabColor) { $options += '--tabColor', $TabColor }
	$shell = @(Get-PaneShell -Directory $Directory | ForEach-Object { ConvertTo-WtArg $_ })
	$size = (1 - $share).ToString('0.####', [cultureinfo]::InvariantCulture)
	$arguments = if ($solo) {
		@('split-pane', '-H', '-s', $size) + $options + $shell + $rightArguments + @(';', 'move-focus', 'up')
	} else {
		@('split-pane', '-H', '-s', $size) + $options + $shell + $leftArguments +
			@(';', 'split-pane', '-V', '-s', '0.5') + $options + $shell + $rightArguments + @(';', 'move-focus', 'up')
	}
	$result = Invoke-OwnTabCommand -Terminal $Terminal -Title $Title -Arguments $arguments -Name $Program -Waiting {
		param($Text)
		Write-Host $Text -ForegroundColor Yellow
	}
	if ($result.Code) { throw "$(Split-Path $Terminal -Leaf) did not divide the tab (exit code $($result.Code)): $($result.Output -join ' ')" }
	# This pane: the title, and the color of the tab (Set-AgentTabColor).
	try { $Host.UI.RawUI.WindowTitle = $Title } catch { }
	Set-AgentTabColor $TabColor
	$panes
}

# The color of the tab while the pane of the command is active: entry 264 of the color table of the pane, the frame
# background (as in board), when wt opened the pane without a color (--tabColor), which comes first. Windows Terminal
# reads its settings again after each change of the keyboard layout and of its settings file, and then gives entry 264
# the color of the profile: without a color in the profile, the tab loses the color. Thus the top pane writes the color
# again each second (Write-AgentTabColorAgain of Wait-AgentPaneLinks), as rboard does.
$agentTabColorSequence = $null
function Set-AgentTabColor {
	param([string]$Color)
	if ($Color -notmatch '^#([0-9A-Fa-f]{2})([0-9A-Fa-f]{2})([0-9A-Fa-f]{2})$') { return }
	$script:agentTabColorSequence = "$([char]27)]4;264;rgb:$($Matches[1])/$($Matches[2])/$($Matches[3])$([char]27)\".ToLowerInvariant()
	[Console]::Write($script:agentTabColorSequence)
}

function Write-AgentTabColorAgain {
	if ($script:agentTabColorSequence) { [Console]::Write($script:agentTabColorSequence) }
}

# Gives the agent panes their start files: the Codex session first, which its pane reads when the prompt is there. A tab
# without the Codex pane (Left is $null) gets only the prompt of Claude.
function Start-AgentPanes {
	param([object]$Panes, [string]$ClaudePrompt, [string]$CodexPrompt, [object]$CodexSession)
	if ($Panes.Left) {
		Write-AgentFile "$($Panes.Left).session" (ConvertTo-Json -InputObject $CodexSession -Compress)
		Write-AgentFile $Panes.Left $CodexPrompt
	}
	Write-AgentFile $Panes.Right $ClaudePrompt
}

# Stops the agent panes that wait for their start files: each pane shows the text and starts no agent.
function Stop-AgentPanes {
	param([object]$Panes, [string]$Program)
	foreach ($file in @($Panes.Left, $Panes.Right | Where-Object { $_ })) {
		if (-not (Test-Path -LiteralPath $file)) { try { [IO.File]::WriteAllText("$file.stop", "$Program stopped before the agents started: see its pane above.", [Text.UTF8Encoding]::new($false)) } catch { } }
	}
	if ($Panes.Left) { Remove-Item -LiteralPath "$($Panes.Left).session" -ErrorAction SilentlyContinue }
}

# ---- The top pane ----

# Shows the rows of the top pane, with the links in blue as hyperlinks (Ctrl+click opens them).
function Show-AgentPaneLines {
	param([object[]]$Lines)
	$esc = [char]27
	$width = 2 + [int]($Lines | ForEach-Object { $_.label.Length } | Measure-Object -Maximum).Maximum
	foreach ($line in $Lines) {
		$parts = @(@($line.links | Where-Object { $_ } | ForEach-Object { "$esc]8;;$_$esc\$esc[94;4m$_$esc[0m$esc]8;;$esc\" }) + @($line.note | Where-Object { $_ }))
		[Console]::WriteLine("$esc[90m$($line.label.PadRight($width))$esc[0m$($parts -join '  ')")
	}
}

# The agents of a tab for the line State of its top pane (Common\PaneState.ps1): Codex unless the tab has no Codex pane
# (NoCodex), and Claude, each with its session. A Codex session without an ID, such as one without a name, stays: the
# pane shows it as unknown, or takes its ID from the header of its exchange file. Command, Job, Task, Title, and Folder
# tell the run to rboard (Common\RunState.ps1): the pane of a run with a job or a task writes its state.
function New-AgentPaneWatch {
	param([string]$ClaudeSession, [string]$CodexSession, [switch]$NoCodex, [string]$StateFile, [hashtable]$Exchange, [string]$Command, [string]$Job, [string]$Task, [string]$Title, [string]$Folder)
	. (Join-Path $PSScriptRoot 'PaneState.ps1')
	$agents = @(
		if (-not $NoCodex) { [pscustomobject]@{ Name = 'Codex'; Session = $(if ($CodexSession) { $CodexSession }); Exchange = $(if ($Exchange) { $Exchange['Codex'] }) } }
		if ($ClaudeSession) { [pscustomobject]@{ Name = 'Claude'; Session = $ClaudeSession; Exchange = $(if ($Exchange) { $Exchange['Claude'] }) } }
	)
	New-PaneWatch -Agents $agents -StateFile $StateFile -Command $Command -Job $Job -Task $Task -Title $Title -Folder $Folder
}

# The view of the top pane of Wait-AgentPaneLinks: the lines, the lines of the actions (Lines of the actions, for the
# columns of their parts), the line State, and the hint. With a Detail, such as the text of a problem that you clicked,
# the text instead, with the buttons Copy and Close, whose clicks give DetailCopy and DetailClose. Returns the size of
# the pane.
function Show-AgentPaneView {
	param([object]$View)
	$size = $Host.UI.RawUI.WindowSize
	if ($View.Detail) {
		$text = @(Split-PaneText $View.Detail ($size.Width - 3) ([Math]::Max(1, $size.Height - 1)))
		$rows = @(foreach ($row in $text) { [ordered]@{ label = ''; parts = @(@{ Text = $row }) } }) + @([ordered]@{ label = ''; parts = @(
			@{ Text = ' Copy '; Style = '97;48;5;239'; Plain = '[Copy]'; Action = 'DetailCopy' }
			@{ Text = ' ' }
			@{ Text = ' Close '; Style = '1;38;5;16;46'; Plain = '[Close]'; Action = 'DetailClose' }
			@{ Text = '   A key closes it too.'; Style = '90' }
		) })
		return Show-Pane $rows -KeepScrollback
	}
	$labelWidth = 2 + [int](@(@($View.Lines) + @($View.State | Where-Object { $_ }) | ForEach-Object { "$($_.label)".Length }) + @(6) | Measure-Object -Maximum).Maximum
	$actionLines = if ($View.Actions) { @(& $View.Actions.Lines $View.Actions ($size.Width - 1 - $labelWidth)) }
	Show-Pane (@($View.Lines) + @($actionLines | Where-Object { $_ }) + @($View.State | Where-Object { $_ }) + @($View.Hint)) -KeepScrollback
}

# The top pane after the start of the agents, as the pane of AspectReview (Common\PaneLinks.ps1): the lines, and a click
# opens a link without Ctrl. Ctrl+C ends it, and the shell of the pane continues, with the output of the command in the
# scrollback. With a watch (New-AgentPaneWatch), the line State tells whether each agent works or waits for you, and the
# pane rings the bell when an agent that worked waits for you; the watch also writes the state of the run for rboard,
# and the end of the pane deletes it (Common\RunState.ps1). Actions, such as of a triage (Common\TriagePane.ps1), add
# their lines with buttons under the lines; the pane gives them its view (View, for Show-AgentPaneView) and calls their
# script blocks, each with the actions first: Refresh, whether the lines changed, at each read of the pane; Lines, the
# lines for the columns of their parts; and Input, which does the keys and the clicks of a read (Read-PaneInput), and
# tells whether the lines changed. Without actions, the keys do nothing. Returns $false without a console, such as with
# redirected input: then the caller shows the lines.
function Wait-AgentPaneLinks {
	param([object[]]$Lines, [string]$Program, [object]$Watch, [object]$Actions)
	if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) { return $false }
	. (Join-Path $PSScriptRoot 'PaneLinks.ps1')
	if ($Watch) { . (Join-Path $PSScriptRoot 'PaneState.ps1') }
	# The callers give the pane one row more than its lines and the line of the hint: the line State takes it.
	$stateLine = if ($Watch) { [ordered]@{ label = 'State'; links = @(); note = 'The agents start.'; warn = $false } }
	$hint = if ($Actions) { "A click opens a link or presses a button. Ctrl+C gives the shell, with the output of $Program above." } else { "A click opens a link. Ctrl+C gives the shell, with the output of $Program above." }
	$view = [pscustomobject]@{ Lines = @($Lines); State = $stateLine; Hint = [ordered]@{ label = ''; links = @(); note = $hint; warn = $false }; Actions = $Actions; Detail = $null }
	if ($Actions) { $Actions.View = $view }
	$esc = [char]27
	# Ctrl+C comes as a key, which ends the wait; without this, it would stop the command.
	[Console]::TreatControlCAsInput = $true
	try {
		if (-not (Enable-PaneMouse)) { return $false }
		# The keys of before, such as the answer to the question of the request, are not keys of this pane.
		if ($Actions) { $null = [PaneLinkInput]::ReadClicks(0); $null = [PaneLinkInput]::TakeKeys() }
		[Console]::Write("`n" * [Math]::Max(1, $Host.UI.RawUI.WindowSize.Height))
		$shown = $null
		$colorWatch = [Diagnostics.Stopwatch]::StartNew()
		while (-not [PaneLinkInput]::Stopped) {
			# A change of the keyboard layout can take the color of the tab away (Set-AgentTabColor).
			if ($colorWatch.ElapsedMilliseconds -ge 1000) {
				Write-AgentTabColorAgain
				$colorWatch.Restart()
			}
			if ($Watch) {
				$update = try { Update-PaneWatch $Watch } catch { $null }
				if ($update.Changed) {
					$stateLine.note = $Watch.Text
					$stateLine.warn = $Watch.Warn
					$shown = $null
				}
				# The bell of Windows Terminal: a sound, or what bellStyle of the profile tells.
				if ($update.Ring) { [Console]::Write([char]7) }
			}
			# A try in an expression needs $( ): in ( ), PowerShell would take it for a command.
			if ($Actions -and $(try { & $Actions.Refresh $Actions } catch { $false })) { $shown = $null }
			$size = $Host.UI.RawUI.WindowSize
			if (-not $shown -or $size.Width -ne $shown.Width -or $size.Height -ne $shown.Height) { $shown = Show-AgentPaneView $view }
			$paneInput = Read-PaneInput 200
			if ($Actions -and $(try { & $Actions.Input $Actions $paneInput } catch { $false })) { $shown = $null }
		}
	} finally {
		if ('PaneLinkInput' -as [type]) { [PaneLinkInput]::Restore() }
		[Console]::TreatControlCAsInput = $false
		[Console]::Write("$esc[?25h")
		# rboard: the run of this pane ends.
		if ($Watch) { Remove-RunState $Watch }
	}
	[Console]::WriteLine()
	$true
}
