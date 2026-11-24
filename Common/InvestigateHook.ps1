# The hooks of the Claude session of Investigate, from claude-settings.json in the folder of the investigation (claude
# --settings):
#   PreToolUse        A change of a file in a clone of the investigation (repositories of investigation.json) with
#   (Edit, Write,     Edit, Write, MultiEdit, or NotebookEdit gets a deny: the agents only read the clones.
#   MultiEdit, NotebookEdit)
#   PostToolUse,      The requests of Codex to the browser (Requests_Codex.md, published by InvestigateStep request) that
#   UserPromptSubmit  Claude did not get yet come as additional context. The tools of a subagent do not get them.
#                     UserPromptSubmit also adds each message of the user to UserPrompts.md, except the first message of
#                     Investigate (.start-Claude.md), for the next session.
#   Stop              When a request has no answer in Answers_Claude.md, the hook keeps Claude working once (decision
#                     block); the next stop of the same turn passes (stop_hook_active).
# The hook gets the JSON of the event on standard input and writes the JSON of its answer on standard output. It does not
# load Common\common.ps1. A problem never stops Claude: the hook then writes nothing.
param(
	[string]$Folder
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$utf8 = [Text.UTF8Encoding]::new($false)
$contextLimit = 9000

try {
	$event = [Console]::In.ReadToEnd() | ConvertFrom-Json
	if ($event.hook_event_name -eq 'PostToolUse' -and $event.agent_id) { exit 0 }
	$stateFile = Join-Path $Folder 'investigation.json'
	if (-not (Test-Path -LiteralPath $stateFile -PathType Leaf)) { exit 0 }

	if ($event.hook_event_name -eq 'PreToolUse') {
		$path = [string]$(if ($event.tool_input.file_path) { $event.tool_input.file_path } else { $event.tool_input.notebook_path })
		if (-not $path) { exit 0 }
		$full = try { [IO.Path]::GetFullPath($path) } catch { exit 0 }
		$state = [IO.File]::ReadAllText($stateFile) | ConvertFrom-Json -AsHashtable -DateKind String
		foreach ($entry in @($state.repositories | Where-Object { $_ -and $_.path })) {
			$root = ([string]$entry.path).TrimEnd('\') + '\'
			if ($full.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) {
				$reason = "Investigate: $($entry.repository) ($($entry.path)) — клон расследования, его только читают. Пробы, выгрузки и скрипты сохраняй в $(Join-Path $Folder 'Artifacts')."
				[Console]::Out.Write((ConvertTo-Json -Compress -Depth 4 -InputObject @{ hookSpecificOutput = @{ hookEventName = 'PreToolUse'; permissionDecision = 'deny'; permissionDecisionReason = $reason } }))
				exit 0
			}
		}
		exit 0
	}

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

	# The entries "## <id>" of a file of the agents.
	function Read-Entries {
		param([string]$Name, [string]$IdPattern)
		$path = Join-Path $Folder $Name
		$entries = [ordered]@{}
		if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $entries }
		$current = $null
		foreach ($line in ([IO.File]::ReadAllText($path) -split '\r?\n')) {
			if ($line -match "^##\s+($IdPattern)(?![\w.])") {
				$current = $Matches[1]
				$entries[$current] = [System.Collections.Generic.List[string]]@($line)
			} elseif ($line -match '^##\s') {
				$current = $null
			} elseif ($current) {
				$entries[$current].Add($line)
			}
		}
		$entries
	}

	$lockPath = Join-Path $Folder 'investigation.lock'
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
		$published = @($state.requests.published | Where-Object { $_ })
		$delivered = @($state.requests.delivered | Where-Object { $_ })
		$new = @($published | Where-Object { $_ -notin $delivered })
		$requestsFile = Join-Path $Folder 'Requests_Codex.md'
		$answersFile = Join-Path $Folder 'Answers_Claude.md'
		$rule = "Выполни каждый запрос в браузере или другим инструментом, который у тебя есть, и ответь в ``$answersFile`` заголовком ``## B<n>: суть ответа``, ниже — найденные данные и ссылки. Только данные: выводы Codex сделает сам."
		$requests = if ($new.Count) {
			$all = Read-Entries 'Requests_Codex.md' 'B\d+'
			$text = (@($new | ForEach-Object { if ($all.Contains($_)) { ($all[$_] -join "`n").TrimEnd() } else { "## $_ (в файле его уже нет)" } }) -join "`n`n")
			if ($text.Length -gt $contextLimit) { $text = $text.Substring(0, $contextLimit) + "`n… Полный текст — в файле." }
			$text
		}
		$answer = $null
		switch ($event.hook_event_name) {
			{ $_ -in 'PostToolUse', 'UserPromptSubmit' } {
				if (-not $new.Count) { break }
				$context = "Investigate: запросы Codex к браузеру — $($new -join ', ') (``$requestsFile``). Это часть нашей работы: у Codex нет браузера. $rule Затем вернись к своей работе.`n`n$requests"
				$answer = @{ hookSpecificOutput = @{ hookEventName = $event.hook_event_name; additionalContext = $context } }
			}
			'Stop' {
				if ($event.stop_hook_active) { break }
				$answered = @((Read-Entries 'Answers_Claude.md' 'B\d+').Keys)
				$open = @($published | Where-Object { $_ -notin $answered })
				if (-not $open.Count) { break }
				$reason = "Investigate: запросы Codex без ответа — $($open -join ', ') (``$requestsFile``). $rule"
				if ($new.Count) { $reason += "`n`n$requests" }
				$answer = @{ decision = 'block'; reason = $reason }
			}
		}
		if ($answer) {
			if ($new.Count) {
				if (-not $state.requests) { $state.requests = [ordered]@{ published = $published; delivered = @(); answered = @() } }
				$state.requests.delivered = @($delivered + $new)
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
	exit 0
}
exit 0
