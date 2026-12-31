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
# The hook gets the JSON of the event on standard input and writes the JSON of its answer on standard output. It loads
# only Common\AgentState.ps1, not Common\common.ps1. A problem never stops Claude: the hook then writes nothing.
param(
	[string]$Folder
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$contextLimit = 9000

try {
	. (Join-Path $PSScriptRoot 'AgentState.ps1')
	$event = [Console]::In.ReadToEnd() | ConvertFrom-Json
	if ($event.hook_event_name -eq 'PostToolUse' -and $event.agent_id) { exit 0 }
	$stateFile = Join-Path $Folder 'investigation.json'
	if (-not (Test-Path -LiteralPath $stateFile -PathType Leaf)) { exit 0 }

	if ($event.hook_event_name -eq 'PreToolUse') {
		$path = [string]$(if ($event.tool_input.file_path) { $event.tool_input.file_path } else { $event.tool_input.notebook_path })
		if (-not $path) { exit 0 }
		$full = try { [IO.Path]::GetFullPath($path) } catch { exit 0 }
		$state = Read-AgentState $stateFile
		foreach ($entry in @($state.repositories | Where-Object { $_ -and $_.path })) {
			$root = ([string]$entry.path).TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
			if ($full.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) {
				$reason = "Investigate: $($entry.repository) ($($entry.path)) — клон расследования, его только читают. Пробы, выгрузки и скрипты сохраняй в $(Join-Path $Folder 'Artifacts')."
				[Console]::Out.Write((ConvertTo-Json -Compress -Depth 4 -InputObject @{ hookSpecificOutput = @{ hookEventName = 'PreToolUse'; permissionDecision = 'deny'; permissionDecisionReason = $reason } }))
				exit 0
			}
		}
		exit 0
	}

	if ($event.hook_event_name -eq 'UserPromptSubmit') { Add-AgentUserPrompt $Folder $event.prompt }

	$lock = Open-AgentLock (Join-Path $Folder 'investigation.lock') 10
	if (-not $lock) { exit 0 }
	try {
		$state = Read-AgentState $stateFile
		$published = @($state.requests.published | Where-Object { $_ })
		$delivered = @($state.requests.delivered | Where-Object { $_ })
		$new = @($published | Where-Object { $_ -notin $delivered })
		$requestsFile = Join-Path $Folder 'Requests_Codex.md'
		$answersFile = Join-Path $Folder 'Answers_Claude.md'
		$rule = "Выполни каждый запрос в браузере или другим инструментом, который у тебя есть, и ответь в ``$answersFile`` заголовком ``## B<n>: суть ответа``, ниже — найденные данные и ссылки. Только данные: выводы Codex сделает сам."
		$requests = if ($new.Count) {
			$all = @(Read-AgentEntries $requestsFile 'B\d+')
			$text = (@($new | ForEach-Object { $id = $_; $entry = @($all | Where-Object Id -EQ $id)[0]; if ($entry) { $entry.Text } else { "## $id (в файле его уже нет)" } }) -join "`n`n")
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
				$answered = @(Read-AgentEntries $answersFile 'B\d+' | ForEach-Object Id)
				$open = @($published | Where-Object { $_ -notin $answered })
				if (-not $open.Count) { break }
				$reason = "Investigate: запросы Codex без ответа — $($open -join ', ') (``$requestsFile``). $rule"
				if ($new.Count) { $reason += "`n`n$requests" }
				$answer = @{ decision = 'block'; reason = $reason }
			}
		}
		if ($answer) {
			if ($new.Count) {
				$state.requests.delivered = @($delivered + $new)
				Save-AgentState $stateFile $state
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
