# Helpers of the commands that divide their terminal tab into panes of agents, such as Investigate: questions in the
# console, background commands, templates, sessions of Claude and Codex, and the top pane with the links. Impl has its
# own copies of most of them for now.

# ---- Questions ----

# An answer to a question, without the spaces around it.
function Read-AgentAnswer {
	param([string]$Prompt)
	([string](Read-Host $Prompt)).Trim()
}

# Whether a question cannot get another answer: with redirected input, an empty answer is the end of the input, and the
# question would ask again forever.
function Test-AgentNoMoreAnswers {
	param([string]$Typed)
	[Console]::IsInputRedirected -and -not $Typed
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
	if (Get-Command micro -ErrorAction SilentlyContinue) {
		[IO.File]::WriteAllText($Path, "$(if ($Initial) { "$($Initial.TrimEnd())`n" })`n`n$Hint`n", [Text.UTF8Encoding]::new($false))
		micro $Path
		$text = [IO.File]::ReadAllText($Path)
	} else {
		Write-Host 'micro is not installed (winget install zyedidia.micro). Write the text here, and end it with an empty line.' -ForegroundColor Yellow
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

# A template with the values of its placeholders, such as {FOLDER}. A line with a placeholder without a value is left
# out; an unknown placeholder stays.
function Format-AgentTemplate {
	param([string]$Template, [hashtable]$Values)
	$lines = foreach ($line in ($Template -split '\r?\n')) {
		$script:agentTemplateMissing = $false
		$filled = [regex]::Replace($line, '\{([A-Z_]+)\}', {
			param($match)
			$key = $match.Groups[1].Value
			if (-not $Values.ContainsKey($key)) { return $match.Value }
			if (-not $Values[$key]) { $script:agentTemplateMissing = $true; return '' }
			[string]$Values[$key]
		})
		if (-not $script:agentTemplateMissing) { $filled }
	}
	$lines -join "`n"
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
		$file = Get-Item -LiteralPath (Join-Path $projects "$($Directory.TrimEnd('\') -replace '[^A-Za-z0-9]', '-')\$Id.jsonl") -ErrorAction SilentlyContinue
		if ($file) { return $file }
	}
	Get-ChildItem -Path (Join-Path $projects "*\$Id.jsonl") -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1
}

# Whether Codex has the session: its file in the sessions of Codex.
function Test-CodexSessionFile {
	param([string]$Id)
	if (-not $Id) { return $false }
	$sessions = Join-Path $(if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $HOME '.codex' }) 'sessions'
	[bool](Get-ChildItem -LiteralPath $sessions -Recurse -File -Filter "rollout-*-$Id.jsonl" -ErrorAction SilentlyContinue | Select-Object -First 1)
}

# The sessions that a process runs now, such as an agent in another tab: their IDs are on its command line.
function Get-OpenAgentSessions {
	param([string[]]$Ids)
	$commandLines = @(try { Get-CimInstance -ClassName Win32_Process -Property CommandLine -ErrorAction Stop | ForEach-Object { $_.CommandLine } | Where-Object { $_ } } catch { })
	@($Ids | Where-Object { $_ } | Where-Object { $id = $_; @($commandLines | Where-Object { $_.Contains($id) }).Count })
}

# ---- ediProd ----

# Takes the task at the start of the work, as AspectReview does: TakeTask assigns a task without an assignee to you, with
# the status SUS. A problem does not stop the command.
function Invoke-AgentTakeTask {
	param([string]$TaskId, [string]$Program)
	$script = Join-Path (Split-Path $PSScriptRoot) 'TakeTask.ps1'
	$taken = @(& (Get-Process -Id $PID).Path -NoProfile -File $script $TaskId -NoLogin 2>&1 | ForEach-Object { "$_".Trim() } | Where-Object { $_ })
	$code = $LASTEXITCODE
	if ($code -eq 130) { throw [System.Management.Automation.PipelineStoppedException]::new() }
	$text = if ($taken.Count) { $taken[-1] -replace '^TakeTask: ', '' } else { 'TakeTask gave no result.' }
	if ($code) { Write-Host "$Program could not take the task: $text" -ForegroundColor Yellow } else { Write-Host $text -ForegroundColor DarkGray }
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

# The top pane after the start of the agents, as the pane of AspectReview (Common\PaneLinks.ps1): only the lines, and a
# click opens a link without Ctrl. Ctrl+C ends it, and the shell of the pane continues, with the output of the command in
# the scrollback. Returns $false without a console, such as with redirected input: then the caller shows the lines.
function Wait-AgentPaneLinks {
	param([object[]]$Lines, [string]$Program)
	if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) { return $false }
	. (Join-Path $PSScriptRoot 'PaneLinks.ps1')
	$shownLines = @($Lines) + @([ordered]@{ label = ''; links = @(); note = "A click opens a link. Ctrl+C gives the shell, with the output of $Program above."; warn = $false })
	$esc = [char]27
	# Ctrl+C comes as a key, which ends the wait; without this, it would stop the command.
	[Console]::TreatControlCAsInput = $true
	try {
		if (-not (Enable-PaneMouse)) { return $false }
		[Console]::Write("`n" * [Math]::Max(1, $Host.UI.RawUI.WindowSize.Height))
		$shown = $null
		while (-not [PaneLinkInput]::Stopped) {
			$size = $Host.UI.RawUI.WindowSize
			if (-not $shown -or $size.Width -ne $shown.Width -or $size.Height -ne $shown.Height) { $shown = Show-Pane $shownLines -KeepScrollback }
			Read-PaneClicks 200
		}
	} finally {
		if ('PaneLinkInput' -as [type]) { [PaneLinkInput]::Restore() }
		[Console]::TreatControlCAsInput = $false
		[Console]::Write("$esc[?25h")
	}
	[Console]::WriteLine()
	$true
}
