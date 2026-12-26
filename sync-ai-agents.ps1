param(
	[string]$UserDirectory = $env:USERPROFILE
)

$ErrorActionPreference = 'Stop'
$statePath = Join-Path $UserDirectory '.allagents/sync-state.json'
$namePattern = '^[A-Za-z0-9][A-Za-z0-9_-]*$'
# AllAgents installs plugin agents as Claude Markdown only.
# Codex reads one TOML file per agent. The Antigravity CLI (agy) reads Markdown with its own keys and tool names.
$targets = @(
	[pscustomobject]@{
		Name = 'Codex'
		Directory = Join-Path $UserDirectory '.codex/agents'
		Manifest = Join-Path $UserDirectory '.codex/.work-scripts-codex-agents.json'
		Extension = 'toml'
	}
	[pscustomobject]@{
		Name = 'Antigravity'
		Directory = Join-Path $UserDirectory '.gemini/config/agents'
		# Keep the manifest outside the agents folder, so agy does not read it.
		Manifest = Join-Path $UserDirectory '.gemini/.work-scripts-agy-agents.json'
		Extension = 'md'
	}
)

# The agy guide for imports from Claude Code gives these native tools for an agent with all tools.
$agyAllTools = @('read_file', 'edit_file', 'write_file', 'run_command', 'manage_task', 'search_web')
# Claude Code and Copilot grants, in lowercase. Grants without an agy equivalent are dropped,
# for example Skill, Agent, TodoWrite, and MCP grants: agy subagents inherit the MCP servers.
$agyToolMap = @{
	read = 'read_file'; glob = 'read_file'; grep = 'read_file'; search = 'read_file'
	edit = 'edit_file'; multiedit = 'edit_file'; write = 'write_file'
	bash = 'run_command', 'manage_task'; powershell = 'run_command', 'manage_task'; execute = 'run_command', 'manage_task'
	websearch = 'search_web'; webfetch = 'search_web'; web = 'search_web'
}

function Get-FrontmatterValue {
	param([string[]]$Lines, [string]$Key, [string]$Source, [switch]$List)

	for ($i = 0; $i -lt $Lines.Count; $i++) {
		if ($Lines[$i] -notmatch ('^' + $Key + ':(?<value>.*)$')) { continue }
		$value = $Matches.value.Trim()
		# Remove a comment after a list. A scalar keeps its text, because a quoted scalar can contain " #".
		if ($List) { $value = ($value -replace '(^|\s+)#.*$', '').Trim() }
		if ($List -and $value -eq '') {
			# A block sequence of plain items: "  - Read".
			$items = [Collections.Generic.List[string]]::new()
			for ($i++; $i -lt $Lines.Count -and $Lines[$i] -match '^\s+-\s+(?<item>\S.*)$'; $i++) {
				$items.Add($Matches.item.Trim().Trim("'", '"'))
			}
			if ($items.Count -eq 0 -or ($i -lt $Lines.Count -and $Lines[$i] -match '^\s+\S')) {
				throw "Unsupported '$Key' value in $Source"
			}
			return , $items.ToArray()
		}
		$next = if ($i + 1 -lt $Lines.Count) { $Lines[$i + 1] } else { '' }
		# Only one-line scalars and lists are supported. Anything else needs a real YAML parser.
		$unsupported = if ($List) { '^[|>{&*!]' } else { '^[|>\[{&*!]' }
		if ($value -eq '' -or $value -match $unsupported -or $next -match '^\s+\S') {
			throw "Unsupported '$Key' value in $Source"
		}
		if ($List) {
			# A flow sequence such as [Read, 'Bash'], or the Claude Code form "Read, Bash".
			if ($value -match '^\[(?<items>[^\]]*)\]$') { $value = $Matches.items }
			elseif ($value -match '^\[') { throw "Unsupported '$Key' value in $Source" }
			return , @($value -split ',' | ForEach-Object { $_.Trim().Trim("'", '"') } | Where-Object { $_ })
		}
		if ($value -match '^"') {
			try { return [string](ConvertFrom-Json -InputObject $value) }
			catch { throw "Unsupported '$Key' value in $Source" }
		}
		if ($value -match "^'(?<text>.*)'$") { return $Matches.text.Replace("''", "'") }
		return ($value -replace '\s+#.*$', '')
	}
	return $null
}

function ConvertTo-TomlText {
	param([string]$Text, [switch]$Multiline)

	# Escape for TOML basic strings. A multiline string keeps tabs and line feeds literal.
	$escaped = $Text.Replace('\', '\\').Replace('"', '\"')
	$pattern = if ($Multiline) { '[\x00-\x08\x0B-\x1F\x7F]' } else { '[\x00-\x08\x0A-\x1F\x7F]' }
	return [regex]::Replace($escaped, $pattern, { param($m) '\u{0:X4}' -f [int][char]$m.Value })
}

function ConvertTo-AgyTools {
	param($Grants)

	if ($null -eq $Grants) { return $agyAllTools }
	# "read/readFile" and "execute/runInTerminal" are Copilot tool sets with a member name.
	$tools = foreach ($grant in $Grants) { $agyToolMap[($grant -split '/')[0].ToLowerInvariant()] }
	return @($agyAllTools | Where-Object { $tools -contains $_ })
}

function Read-ClaudeAgent {
	param([string]$Path)

	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Synchronized agent file is missing: $Path" }
	$text = [IO.File]::ReadAllText($Path).Replace("`r`n", "`n")
	$match = [regex]::Match($text, '\A---\n(?<front>.*?)\n---(?:\n|\z)(?<body>.*)\z', 'Singleline')
	if (-not $match.Success) { throw "Missing frontmatter: $Path" }
	$lines = $match.Groups['front'].Value -split "`n"
	$name = Get-FrontmatterValue $lines 'name' $Path
	if (-not $name) { $name = [IO.Path]::GetFileNameWithoutExtension($Path) }
	$description = Get-FrontmatterValue $lines 'description' $Path
	$body = $match.Groups['body'].Value.Trim("`n")
	if ($name -notmatch $namePattern -or -not $description -or -not $body.Trim()) {
		throw "Unsupported agent definition: $Path"
	}
	return [pscustomobject]@{
		Name = $name
		Description = $description
		Tools = Get-FrontmatterValue $lines 'tools' $Path -List
		Body = $body
		Source = [IO.Path]::GetFileName($Path)
	}
}

function ConvertTo-AgentFile {
	param($Agent, [string]$Target)

	$header = "# Generated from ~/.claude/agents/$($Agent.Source) by sync-ai-agents.ps1. Local changes are overwritten."
	$lines = if ($Target -eq 'Codex') {
		@(
			$header
			'name = "' + (ConvertTo-TomlText $Agent.Name) + '"'
			'description = "' + (ConvertTo-TomlText $Agent.Description) + '"'
			'developer_instructions = """'
			(ConvertTo-TomlText $Agent.Body -Multiline)
			'"""'
		)
	}
	else {
		# A JSON string is a valid YAML double-quoted scalar.
		# The agy import guide keeps a converted agent a subagent, and it drops the model and color.
		@(
			'---'
			$header
			'name: ' + (ConvertTo-Json -InputObject $Agent.Name)
			'description: ' + (ConvertTo-Json -InputObject $Agent.Description)
			'subagent: true'
			'mainAgent: false'
			'tools: [' + ((ConvertTo-AgyTools $Agent.Tools) -join ', ') + ']'
			'---'
			''
			$Agent.Body
		)
	}
	return ($lines -join "`n") + "`n"
}

function Sync-AgentFiles {
	param($Target, [Collections.Specialized.OrderedDictionary]$Files)

	$fileNamePattern = '^[A-Za-z0-9][A-Za-z0-9_-]*\.' + $Target.Extension + '$'
	$managed = @()
	if (Test-Path -LiteralPath $Target.Manifest) {
		$managed = @((Get-Content -LiteralPath $Target.Manifest -Raw | ConvertFrom-Json).files | Where-Object { $_ -match $fileNamePattern })
	}

	[IO.Directory]::CreateDirectory($Target.Directory) | Out-Null
	$owned = [Collections.Generic.List[string]]::new()
	$counts = [ordered]@{ written = 0; unchanged = 0; removed = 0; skipped = 0 }
	foreach ($fileName in $Files.Keys) {
		$path = Join-Path $Target.Directory $fileName
		$content = $Files[$fileName]
		$current = if (Test-Path -LiteralPath $path) { [IO.File]::ReadAllText($path) }
		if ($null -ne $current -and $current -ceq $content) { $counts.unchanged++ }
		elseif ($null -eq $current -or $managed -contains $fileName) {
			[IO.File]::WriteAllText($path, $content)
			$counts.written++
		}
		else {
			# Never replace an agent that the user or another tool created.
			Write-Warning "Skipped $($Target.Name) agent that this script does not manage: $path"
			$counts.skipped++
			continue
		}
		$owned.Add($fileName)
	}

	foreach ($fileName in $managed) {
		if ($owned -contains $fileName) { continue }
		$path = Join-Path $Target.Directory $fileName
		if (Test-Path -LiteralPath $path) {
			Remove-Item -LiteralPath $path -Force
			$counts.removed++
		}
	}

	$manifest = ([ordered]@{ version = 1; files = @($owned | Sort-Object) } | ConvertTo-Json) + "`n"
	if (-not (Test-Path -LiteralPath $Target.Manifest) -or [IO.File]::ReadAllText($Target.Manifest) -cne $manifest) {
		[IO.Directory]::CreateDirectory((Split-Path -Parent $Target.Manifest)) | Out-Null
		[IO.File]::WriteAllText($Target.Manifest, $manifest)
	}
	Write-Host ("{0} agents verified ({1} written, {2} unchanged, {3} removed, {4} skipped): {5}" -f
		$Target.Name, $counts.written, $counts.unchanged, $counts.removed, $counts.skipped, $Target.Directory)
}

if (-not (Test-Path -LiteralPath $statePath)) { throw "AllAgents sync state not found: $statePath" }
$state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
$sources = @($state.files.claude | Where-Object { $_ -match '^\.claude/agents/[^/]+\.md$' })

# Convert every agent for every client before writing, so an unsupported definition changes nothing.
$files = [ordered]@{}
foreach ($target in $targets) { $files[$target.Name] = [ordered]@{} }
foreach ($source in $sources) {
	$agent = Read-ClaudeAgent (Join-Path $UserDirectory $source)
	foreach ($target in $targets) {
		$fileName = "$($agent.Name).$($target.Extension)"
		if ($files[$target.Name].Contains($fileName)) { throw "Duplicate $($target.Name) agent file: $fileName" }
		$files[$target.Name][$fileName] = ConvertTo-AgentFile $agent $target.Name
	}
}

foreach ($target in $targets) { Sync-AgentFiles $target $files[$target.Name] }
