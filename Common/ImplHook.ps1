# The hooks of the Claude session of Impl, from claude-settings.json in the folder of the work (claude --settings). In an
# implementation, Claude writes and Codex watches. Then they give Claude the remarks of Codex, so that Claude does not have
# to look for them. In a design work, Claude watches, and only the hooks for the next session work:
#   PostToolUse, UserPromptSubmit  The remarks that Codex published (ImplStep reviewed) and that Claude did not get yet
#                                  come as additional context. The tools of a subagent do not get them.
#   Stop                           When a published remark has no reply in Replies_Claude.md, the hook keeps Claude
#                                  working once (decision block); the next stop of the same turn passes
#                                  (stop_hook_active).
#   PreToolUse                     Only in a work after an investigation (Write-ClaudeSettings -Guard): a change of a file
#                                  in a main copy that the investigation read (investigation.clones), outside the
#                                  worktrees of the work, gets a deny.
# Also for the next session of the work, which can start after a month without the memory of this one:
#   UserPromptSubmit               The hook adds each message of the user to UserPrompts.md, as it is. The first message
#                                  of Impl (.start-Claude.md) does not go there.
#   Stop                           The hook writes the head commits of the worktrees of the work into .head-Claude, as
#                                  JSON. Impl resumes the sessions of a work only when no head changed after them.
# The hook gets the JSON of the event on standard input and writes the JSON of its answer on standard output. It does not
# load Common\common.ps1: it runs after each tool of Claude. A problem never stops Claude: the hook then writes nothing.
param(
	[string]$Folder
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$utf8 = [Text.UTF8Encoding]::new($false)
# Claude Code takes 10,000 characters of context from a hook.
$contextLimit = 9000

try {
	$event = [Console]::In.ReadToEnd() | ConvertFrom-Json
	# A tool of a subagent of Claude, such as the reviewer of a pass, fires PostToolUse too (with agent_id): only the main
	# session gets the remarks.
	if ($event.hook_event_name -eq 'PostToolUse' -and $event.agent_id) { exit 0 }
	$stateFile = Join-Path $Folder 'impl.json'
	if (-not (Test-Path -LiteralPath $stateFile -PathType Leaf)) { exit 0 }

	# PreToolUse (Edit, Write, MultiEdit, NotebookEdit) in a work after an investigation: the session read the main copies
	# of the repositories then, and a change goes only into the worktrees of the work.
	if ($event.hook_event_name -eq 'PreToolUse') {
		$path = [string]$(if ($event.tool_input.file_path) { $event.tool_input.file_path } else { $event.tool_input.notebook_path })
		if (-not $path) { exit 0 }
		$full = [IO.Path]::GetFullPath($path)
		$state = [IO.File]::ReadAllText($stateFile) | ConvertFrom-Json -AsHashtable -DateKind String
		$inside = { param($Root) $full.StartsWith(([string]$Root).TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase) }
		$worktrees = @(@($state.worktree) + @($state.moreRepositories | Where-Object { $_ } | ForEach-Object { $_.worktree }) | Where-Object { $_ })
		if (@($worktrees | Where-Object { & $inside $_ }).Count) { exit 0 }
		$clone = @($state.investigation.clones | Where-Object { $_ -and (& $inside $_) })[0]
		if ($clone) {
			$reason = "Impl: $clone — основная копия, которую читало расследование. Меняй файлы только в рабочих копиях этой работы: $($worktrees -join ', ')."
			[Console]::Out.Write((ConvertTo-Json -Compress -Depth 4 -InputObject @{ hookSpecificOutput = @{ hookEventName = 'PreToolUse'; permissionDecision = 'deny'; permissionDecisionReason = $reason } }))
		}
		exit 0
	}

	# The messages of the user, for the next session. Only the hook of the main session writes the file.
	if ($event.hook_event_name -eq 'UserPromptSubmit' -and "$($event.prompt)".Trim()) {
		try {
			$prompt = "$($event.prompt)".Trim()
			$startFile = Join-Path $Folder '.start-Claude.md'
			$start = if (Test-Path -LiteralPath $startFile -PathType Leaf) { [IO.File]::ReadAllText($startFile).Trim() }
			if (($prompt -replace '\r\n', "`n") -ne ($start -replace '\r\n', "`n")) {
				$time = [datetime]::UtcNow.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture)
				[IO.File]::AppendAllText((Join-Path $Folder 'UserPrompts.md'), "## $time UTC`n`n$prompt`n`n", $utf8)
			}
		} catch { }
	}

	# The remarks of Remarks_Codex.md: the parts that start with "## R<n>".
	function Read-Remarks {
		$path = Join-Path $Folder 'Remarks_Codex.md'
		$remarks = [ordered]@{}
		if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $remarks }
		$current = $null
		foreach ($line in ([IO.File]::ReadAllText($path) -split '\r?\n')) {
			if ($line -match '^##\s+(R\d+)(?![\w.])') {
				$current = $Matches[1]
				$remarks[$current] = [System.Collections.Generic.List[string]]@($line)
			} elseif ($line -match '^##\s') {
				$current = $null
			} elseif ($current) {
				$remarks[$current].Add($line)
			}
		}
		$remarks
	}

	function Get-ReplyIds {
		$path = Join-Path $Folder 'Replies_Claude.md'
		if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return @() }
		@(foreach ($line in ([IO.File]::ReadAllText($path) -split '\r?\n')) { if ($line -match '^##\s+([RXS]\d+(?:\.\d+)?)\s*:') { $Matches[1] } })
	}

	function Format-Remarks {
		param([string[]]$Ids, [System.Collections.IDictionary]$Remarks)
		$text = (@($Ids | ForEach-Object { if ($Remarks.Contains($_)) { ($Remarks[$_] -join "`n").TrimEnd() } else { "## $_ (в файле его уже нет)" } }) -join "`n`n")
		if ($text.Length -gt $contextLimit) { $text = $text.Substring(0, $contextLimit) + "`n… Полный текст — в файле." }
		$text
	}

	# The lock of ImplStep.ps1: the hook marks the remarks that Claude got.
	$lockPath = Join-Path $Folder 'impl.lock'
	$watch = [Diagnostics.Stopwatch]::StartNew()
	$lock = $null
	while (-not $lock) {
		try { $lock = [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None) } catch [System.IO.IOException] {
			if ($watch.Elapsed.TotalSeconds -gt 10) { exit 0 }
			Start-Sleep -Milliseconds 100
		}
	}
	try {
		$state = [IO.File]::ReadAllText($stateFile) | ConvertFrom-Json -AsHashtable -DateKind String
		# In a design work, Codex writes and Claude watches: the remarks are of Claude, and no remark goes to Claude.
		$published = if ($state.kind -eq 'design') { @() } else { @($state.published | Where-Object { $_ }) }
		$delivered = @($state.delivered | Where-Object { $_ })
		$new = @($published | Where-Object { $_ -notin $delivered })
		$remarksFile = Join-Path $Folder 'Remarks_Codex.md'
		$repliesFile = Join-Path $Folder 'Replies_Claude.md'
		# While a review pass runs, the code must not change: the fixes wait for its end.
		$pass = @($state.passes)[-1]
		$passRuns = $state.phase -eq 'review' -and $pass -and -not ($pass.results.Contains('Codex') -and $pass.results.Contains('Claude'))
		$fix = if ($passRuns) { "Сейчас идёт проход ревью $($pass.n), код не меняй: ответь сейчас, а принятое исправь после конца прохода." } else { 'Принятое исправь.' }
		$answer = $null
		switch ($event.hook_event_name) {
			{ $_ -in 'PostToolUse', 'UserPromptSubmit' } {
				if (-not $new.Count) { break }
				$context = "Impl: замечания Codex к реализации — $($new -join ', '). Они из файла ``$remarksFile`` и входят в нашу работу (см. первое сообщение сессии). Разбери каждое: прими или отклони с доводами, и ответь в ``$repliesFile`` заголовком ``## R<n>: принято|отклонено — суть``. $fix`n`n$(Format-Remarks $new (Read-Remarks))"
				$answer = @{ hookSpecificOutput = @{ hookEventName = $event.hook_event_name; additionalContext = $context } }
			}
			'Stop' {
				# The head at the end of the turn: a later change of the branch, such as a merge by pump, makes the session
				# out of date.
				try {
					$heads = [ordered]@{}
					foreach ($worktree in @(@($state.worktree) + @($state.moreRepositories | Where-Object { $_ } | ForEach-Object { $_.worktree }))) {
						$head = "$(& git -C $worktree rev-parse --verify HEAD 2>$null)".Trim()
						if ($LASTEXITCODE -eq 0 -and $head) { $heads[$worktree] = $head }
					}
					if ($heads.Count) { [IO.File]::WriteAllText((Join-Path $Folder '.head-Claude'), (ConvertTo-Json -InputObject $heads -Compress), $utf8) }
				} catch { }
				if ($event.stop_hook_active) { break }
				$replies = @(Get-ReplyIds)
				$open = @($published | Where-Object { $_ -notin $replies })
				if (-not $open.Count) { break }
				$reason = "Impl: замечания Codex без ответа — $($open -join ', ') (``$remarksFile``). Прежде чем закончить, ответь на каждое в ``$repliesFile`` заголовком ``## R<n>: принято|отклонено — суть``. $fix"
				if ($new.Count) { $reason += "`n`nНовые замечания:`n`n$(Format-Remarks $new (Read-Remarks))" }
				$answer = @{ decision = 'block'; reason = $reason }
			}
		}
		if ($answer) {
			if ($new.Count) {
				$state.delivered = @($delivered + $new)
				$temp = "$stateFile.$PID.tmp"
				[IO.File]::WriteAllText($temp, (ConvertTo-Json -InputObject $state -Depth 10), $utf8)
				Move-Item -LiteralPath $temp -Destination $stateFile -Force
			}
			[Console]::Out.Write((ConvertTo-Json -InputObject $answer -Depth 5 -Compress))
		}
	} finally {
		$lock.Dispose()
	}
} catch {
	# A broken hook must not stop the work of Claude.
	exit 0
}
exit 0
