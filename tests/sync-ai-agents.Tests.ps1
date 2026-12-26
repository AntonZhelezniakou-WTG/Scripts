# sync-ai-agents: the Codex and agy agents from the Claude agents of AllAgents, in a scratch user folder.
$ErrorActionPreference = 'Stop'
$scriptPath = Join-Path $PSScriptRoot '../sync-ai-agents.ps1'
$fixtureRoot = Join-Path ([IO.Path]::GetTempPath()) ('sync-ai-agents-test-' + [guid]::NewGuid().ToString('N'))
$claudeAgents = Join-Path $fixtureRoot '.claude/agents'
$codexAgents = Join-Path $fixtureRoot '.codex/agents'
$agyAgents = Join-Path $fixtureRoot '.gemini/config/agents'
$statePath = Join-Path $fixtureRoot '.allagents/sync-state.json'
$codexManifest = Join-Path $fixtureRoot '.codex/.work-scripts-codex-agents.json'
$agyManifest = Join-Path $fixtureRoot '.gemini/.work-scripts-agy-agents.json'
foreach ($directory in @($claudeAgents, $codexAgents, $agyAgents, (Split-Path -Parent $statePath))) {
	[IO.Directory]::CreateDirectory($directory) | Out-Null
}

function Assert-True($Condition, [string]$Message) {
	if (-not $Condition) { throw $Message }
}

function Set-SyncedAgents([string[]]$Names) {
	$claude = @($Names | ForEach-Object { ".claude/agents/$_.md" }) + '.claude/skills/alpha/SKILL.md'
	$state = @{ files = @{ claude = $claude; codex = @('.codex/skills/alpha/SKILL.md') } }
	[IO.File]::WriteAllText($statePath, ($state | ConvertTo-Json -Depth 5))
}

function Invoke-Sync {
	# Return warnings only. Host output stays visible.
	@(& $scriptPath -UserDirectory $fixtureRoot 3>&1 | Where-Object { $_ -is [Management.Automation.WarningRecord] })
}

function Get-ManifestFiles([string]$Path) {
	(Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json).files -join ','
}

try {
	$tab = [string][char]9
	$body = 'Line with "quotes", a """triple""", and C:\Work\Data.' + "`n" + $tab + 'Indented with a tab.' + [char]1
	$alpha = @(
		'---'
		'name: alpha'
		'description: "Reviews \"quoted\" text in C:\\Work"'
		'tools: [read, edit]'
		'handoffs:'
		'  - label: Next'
		'    agent: beta'
		'---'
		''
		$body
		''
	) -join "`r`n"
	[IO.File]::WriteAllText((Join-Path $claudeAgents 'alpha.md'), $alpha, [Text.UTF8Encoding]::new($true))
	[IO.File]::WriteAllText((Join-Path $claudeAgents 'beta.md'), "---`nname: beta # agent name`ndescription: 'It''s a # literal'`n---`nBeta instructions.`n")
	# The Claude Code form of a tool list, with a grant that agy has no equivalent for.
	[IO.File]::WriteAllText((Join-Path $claudeAgents 'gamma.md'), "---`nname: gamma`ndescription: Gamma.`ntools: Read, Bash, mcp__ediprod__*`nmodel: inherit`n---`nGamma instructions.`n")
	[IO.File]::WriteAllText((Join-Path $claudeAgents 'delta.md'), "---`nname: delta`ntools:`n  - Glob`n  - 'WebFetch'`ndescription: Delta.`n---`nDelta instructions.`n")
	[IO.File]::WriteAllText((Join-Path $claudeAgents 'collide.md'), "---`nname: collide`ndescription: Collides.`n---`nCollide instructions.`n")
	[IO.File]::WriteAllText((Join-Path $claudeAgents 'personal.md'), "---`nname: personal`ndescription: Not from AllAgents.`n---`nPersonal instructions.`n")
	$codexCollide = Join-Path $codexAgents 'collide.toml'
	$agyCollide = Join-Path $agyAgents 'collide.md'
	$userCollide = 'name = "collide"' + "`n"
	[IO.File]::WriteAllText($codexCollide, $userCollide)
	[IO.File]::WriteAllText($agyCollide, $userCollide)
	$codexExample = Join-Path $codexAgents 'Example.md'
	$agyExample = Join-Path $agyAgents 'notes.md'
	[IO.File]::WriteAllText($codexExample, '# Note')
	[IO.File]::WriteAllText($agyExample, '# Note')
	Set-SyncedAgents @('alpha', 'beta', 'gamma', 'delta', 'collide')

	$expectedCodexAlpha = @(
		'# Generated from ~/.claude/agents/alpha.md by sync-ai-agents.ps1. Local changes are overwritten.'
		'name = "alpha"'
		'description = "Reviews \"quoted\" text in C:\\Work"'
		'developer_instructions = """'
		'Line with \"quotes\", a \"\"\"triple\"\"\", and C:\\Work\\Data.'
		$tab + 'Indented with a tab.' + [char]92 + 'u0001'
		'"""'
		''
	) -join "`n"
	$expectedAgyAlpha = @(
		'---'
		'# Generated from ~/.claude/agents/alpha.md by sync-ai-agents.ps1. Local changes are overwritten.'
		'name: "alpha"'
		'description: "Reviews \"quoted\" text in C:\\Work"'
		'subagent: true'
		'mainAgent: false'
		'tools: [read_file, edit_file]'
		'---'
		''
		$body
		''
	) -join "`n"
	$codexAlpha = Join-Path $codexAgents 'alpha.toml'
	$agyAlpha = Join-Path $agyAgents 'alpha.md'
	$warnings = Invoke-Sync
	Assert-True ([IO.File]::ReadAllText($codexAlpha) -ceq $expectedCodexAlpha) 'Unexpected TOML for alpha.'
	Assert-True ([IO.File]::ReadAllText($agyAlpha) -ceq $expectedAgyAlpha) 'Unexpected agy agent for alpha.'
	$betaToml = [IO.File]::ReadAllText((Join-Path $codexAgents 'beta.toml'))
	Assert-True ($betaToml.Contains('name = "beta"' + "`n") -and $betaToml.Contains('description = "It''s a # literal"')) 'Frontmatter scalars were not parsed.'
	$agyTools = @{
		beta = 'read_file, edit_file, write_file, run_command, manage_task, search_web'
		gamma = 'read_file, run_command, manage_task'
		delta = 'read_file, search_web'
	}
	foreach ($name in $agyTools.Keys) {
		$text = [IO.File]::ReadAllText((Join-Path $agyAgents "$name.md"))
		Assert-True ($text.Contains("`ntools: [$($agyTools[$name])]`n")) "Unexpected agy tools for $name."
		Assert-True ($text -notmatch '(?m)^(model|color):') "A Claude-only key was kept for $name."
	}
	$betaDescription = [regex]::Match([IO.File]::ReadAllText((Join-Path $agyAgents 'beta.md')), '(?m)^description: (?<json>.*)$').Groups['json'].Value
	Assert-True ((ConvertFrom-Json -InputObject $betaDescription) -ceq 'It''s a # literal') 'The agy description does not decode to the source value.'
	foreach ($path in @((Join-Path $codexAgents 'personal.toml'), (Join-Path $agyAgents 'personal.md'))) {
		Assert-True (-not (Test-Path -LiteralPath $path)) 'An agent outside the AllAgents sync state was converted.'
	}
	Assert-True ([IO.File]::ReadAllText($codexCollide) -ceq $userCollide -and [IO.File]::ReadAllText($agyCollide) -ceq $userCollide) 'An unmanaged agent was replaced.'
	Assert-True ($warnings.Count -eq 2 -and $warnings[0].Message.Contains('collide.toml') -and $warnings[1].Message.Contains('collide.md')) 'The skipped agents were not reported.'
	Assert-True ([IO.File]::ReadAllText($codexExample) -ceq '# Note' -and [IO.File]::ReadAllText($agyExample) -ceq '# Note') 'An unrelated file was changed.'
	Assert-True ((Get-ManifestFiles $codexManifest) -ceq 'alpha.toml,beta.toml,delta.toml,gamma.toml') 'Unexpected Codex manifest.'
	Assert-True ((Get-ManifestFiles $agyManifest) -ceq 'alpha.md,beta.md,delta.md,gamma.md') 'Unexpected agy manifest.'

	$python = Get-Command python -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
	if ($python) {
		$json = & $python.Source -I -c 'import json, sys, tomllib; print(json.dumps(tomllib.load(open(sys.argv[1], "rb"))))' $codexAlpha
		Assert-True ($LASTEXITCODE -eq 0) 'Python could not decode the generated TOML.'
		$parsed = $json | ConvertFrom-Json
		Assert-True ($parsed.name -ceq 'alpha' -and $parsed.description -ceq 'Reviews "quoted" text in C:\Work' -and $parsed.developer_instructions -ceq ($body + "`n")) 'TOML does not decode to the source values.'
	}
	else { 'TOML decoding check skipped: Python is unavailable.' }

	$stamps = @($codexAlpha, $agyAlpha, $codexManifest, $agyManifest | ForEach-Object { (Get-Item -LiteralPath $_).LastWriteTimeUtc })
	Invoke-Sync | Out-Null
	$after = @($codexAlpha, $agyAlpha, $codexManifest, $agyManifest | ForEach-Object { (Get-Item -LiteralPath $_).LastWriteTimeUtc })
	Assert-True (($stamps -join ',') -ceq ($after -join ',')) 'A repeat run rewrote unchanged files.'

	[IO.File]::WriteAllText($codexAlpha, 'edited')
	[IO.File]::WriteAllText($agyAlpha, 'edited')
	Invoke-Sync | Out-Null
	Assert-True ([IO.File]::ReadAllText($codexAlpha) -ceq $expectedCodexAlpha -and [IO.File]::ReadAllText($agyAlpha) -ceq $expectedAgyAlpha) 'A managed agent was not restored.'

	# Identical generated files are adopted when the manifest is lost.
	Remove-Item -LiteralPath $codexManifest, $agyManifest
	Invoke-Sync | Out-Null
	Assert-True ((Get-ManifestFiles $codexManifest) -ceq 'alpha.toml,beta.toml,delta.toml,gamma.toml' -and (Get-ManifestFiles $agyManifest) -ceq 'alpha.md,beta.md,delta.md,gamma.md') 'Identical agents were not adopted.'

	Set-SyncedAgents @('alpha', 'collide')
	Invoke-Sync | Out-Null
	foreach ($path in @((Join-Path $codexAgents 'beta.toml'), (Join-Path $agyAgents 'beta.md'))) {
		Assert-True (-not (Test-Path -LiteralPath $path)) "A removed agent was kept: $path"
	}
	foreach ($path in @($codexCollide, $agyCollide, $codexExample, $agyExample)) {
		Assert-True (Test-Path -LiteralPath $path) "An unmanaged file was removed: $path"
	}

	Set-SyncedAgents @('alpha', 'beta')
	foreach ($frontmatter in @("description: >-`n  Folded text.", "description: First line`n  continued.", "description: Fine.`ntools: [Read, Grep", "description: Fine.`ntools:`n  - Read`n  nested: true")) {
		[IO.File]::WriteAllText((Join-Path $claudeAgents 'beta.md'), "---`nname: beta`n$frontmatter`n---`nBody.`n")
		[IO.File]::WriteAllText($codexAlpha, 'edited')
		[IO.File]::WriteAllText($agyAlpha, 'edited')
		$failed = $false
		try { Invoke-Sync | Out-Null }
		catch { $failed = $_.Exception.Message.Contains('beta.md') }
		Assert-True $failed "An unsupported frontmatter was accepted: $frontmatter"
		Assert-True ([IO.File]::ReadAllText($codexAlpha) -ceq 'edited' -and [IO.File]::ReadAllText($agyAlpha) -ceq 'edited') 'Files changed before every agent was converted.'
	}
	'All AI agent sync tests passed.'
}
finally {
	$resolvedFixture = [IO.Path]::GetFullPath($fixtureRoot)
	$tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') + '\'
	if (-not $resolvedFixture.StartsWith($tempRoot, [StringComparison]::OrdinalIgnoreCase)) { throw 'Unsafe test cleanup path.' }
	Remove-Item -LiteralPath $resolvedFixture -Recurse -Force
}
