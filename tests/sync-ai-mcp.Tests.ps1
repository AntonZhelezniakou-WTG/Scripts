# sync-ai-mcp: the MCP registrations of Claude, Copilot, Codex, and agy in a scratch user folder.
$ErrorActionPreference = 'Stop'
$scriptPath = Join-Path $PSScriptRoot '../sync-ai-mcp.ps1'
$fixtureRoot = Join-Path ([IO.Path]::GetTempPath()) ('sync-ai-mcp-test-' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory((Join-Path $fixtureRoot '.codex')) | Out-Null
[IO.Directory]::CreateDirectory((Join-Path $fixtureRoot '.copilot')) | Out-Null
[IO.Directory]::CreateDirectory((Join-Path $fixtureRoot '.gemini/config')) | Out-Null

function Assert-True($Condition, [string]$Message) {
	if (-not $Condition) { throw $Message }
}

# agy starts mcp-remote with the options of the Claude Desktop entries, so the two clients share one sign-in.
function Test-AgyBridge($Entry, [string]$Url) {
	$expected = @('/c', 'npx', '-y', 'mcp-remote', $Url, '--http', '--enable-proxy', '--static-oauth-client-metadata', '{"client_uri":"http://localhost"}')
	return $Entry.command -ceq 'cmd' -and (@($Entry.args) -join '|') -ceq ($expected -join '|') -and -not $Entry.serverUrl -and -not $Entry.url
}

try {
	$codexPath = Join-Path $fixtureRoot '.codex/config.toml'
	$claudePath = Join-Path $fixtureRoot '.claude.json'
	$copilotPath = Join-Path $fixtureRoot '.copilot/mcp-config.json'
	[IO.File]::WriteAllText($codexPath, @'
model = "test-model"
[mcp_servers.ediprod]
command = "npx"
args = [
  "mcp-remote",
  "https://ediprod.mcp.wtg.zone"
]
[mcp_servers.ediprod.env]
EXAMPLE = "old proxy value"
[mcp_servers.other]
command = "keep-me"
[features]
example = true
'@)
	[IO.File]::WriteAllText($claudePath, '{"preference":true,"mcpServers":{"other":{"command":"keep-me"},"ediprod":{"command":"npx","args":["mcp-remote"],"env":{"X":"old"}}}}')
	[IO.File]::WriteAllText($copilotPath, '{"mcpServers":{"ediprod":{"type":"http","url":"https://ediprod.mcp.wtg.zone","tools":["*"]}}}')
	$agyPath = Join-Path $fixtureRoot '.gemini/config/mcp_config.json'
	# agy can leave an empty file.
	[IO.File]::WriteAllText($agyPath, '')
	& $scriptPath -UserDirectory $fixtureRoot
	$agy = Get-Content -LiteralPath $agyPath -Raw | ConvertFrom-Json
	Assert-True ((Test-AgyBridge $agy.mcpServers.ediprod 'https://ediprod.mcp.wtg.zone') -and $agy.mcpServers.ediprod.disabled -eq $false) 'agy ediprod was not registered.'
	Assert-True (Test-AgyBridge $agy.mcpServers.wtgkb 'https://knowledge.mcp.wtg.zone') 'agy wtgkb was not registered.'
	$bytes = [IO.File]::ReadAllBytes($agyPath)
	Assert-True ($bytes[0] -ne 0xEF) 'The agy file starts with a byte order mark.'

	# Migrate old agy entries, and keep unrelated servers and server settings.
	[IO.File]::WriteAllText($agyPath, '{"mcpServers":{"other":{"command":"keep-me"},"ediprod":{"command":"npx","args":["mcp-remote"]},"wtgkb":{"serverUrl":"https://knowledge.mcp.wtg.zone","url":"https://old.example","disabled":true,"timeoutSeconds":600,"env":{"NODE_EXTRA_CA_CERTS":"ca.pem"}}}}')
	& $scriptPath -UserDirectory $fixtureRoot
	$codex = [IO.File]::ReadAllText($codexPath)
	Assert-True ($codex -notmatch 'mcp-remote|old proxy value|offline_access') 'Proxy or forbidden scope remains.'
	Assert-True ($codex.Contains('[mcp_servers.other]') -and $codex.Contains('command = "keep-me"') -and $codex.Contains('example = true')) 'Unrelated TOML was changed.'
	foreach ($name in @('ediprod', 'wtgkb')) {
		Assert-True ($codex.Contains("[mcp_servers.$name]")) "Missing Codex server: $name"
	}
	$claude = Get-Content -LiteralPath $claudePath -Raw | ConvertFrom-Json
	Assert-True ($claude.preference -and $claude.mcpServers.other.command -eq 'keep-me') 'Unrelated JSON was changed.'
	Assert-True ($claude.mcpServers.ediprod.type -eq 'http' -and -not $claude.mcpServers.ediprod.command) 'Claude proxy was not migrated.'
	$copilot = Get-Content -LiteralPath $copilotPath -Raw | ConvertFrom-Json
	Assert-True ($copilot.mcpServers.ediprod.tools[0] -eq '*') 'Existing tool selection was changed.'
	$agy = Get-Content -LiteralPath $agyPath -Raw | ConvertFrom-Json
	Assert-True ($agy.mcpServers.other.command -eq 'keep-me') 'An unrelated agy server was changed.'
	Assert-True (Test-AgyBridge $agy.mcpServers.ediprod 'https://ediprod.mcp.wtg.zone') 'agy ediprod arguments were not corrected.'
	Assert-True (Test-AgyBridge $agy.mcpServers.wtgkb 'https://knowledge.mcp.wtg.zone') 'agy remote URLs were not migrated.'
	Assert-True ($agy.mcpServers.wtgkb.disabled -eq $true -and $agy.mcpServers.wtgkb.timeoutSeconds -eq 600 -and $agy.mcpServers.wtgkb.env.NODE_EXTRA_CA_CERTS -eq 'ca.pem') 'agy server settings were lost.'
	$before = @($codexPath, $claudePath, $copilotPath, $agyPath | ForEach-Object { [IO.File]::ReadAllText($_) })
	& $scriptPath -UserDirectory $fixtureRoot
	$after = @($codexPath, $claudePath, $copilotPath, $agyPath | ForEach-Object { [IO.File]::ReadAllText($_) })
	Assert-True (($before -join "`0") -ceq ($after -join "`0")) 'A repeat run changed the configuration.'

	# Keep HTTP-specific settings and subtables when a native server already exists.
	[IO.File]::WriteAllText($codexPath, @'
[mcp_servers.wtgkb]
url = "https://old.example"
scopes = ["offline_access"]
tool_timeout_sec = 120
[mcp_servers.wtgkb.tools.search]
approval_mode = "prompt"
[features]
example = true
'@)
	& $scriptPath -UserDirectory $fixtureRoot
	$codex = [IO.File]::ReadAllText($codexPath)
	Assert-True ($codex.Contains('tool_timeout_sec = 120') -and $codex.Contains('approval_mode = "prompt"')) 'Native server settings were lost.'
	Assert-True ($codex -notmatch 'old.example|offline_access') 'Old URL or scope remains.'

	[IO.File]::WriteAllText($codexPath, '[mcp_servers.ediprod]')
	& $scriptPath -UserDirectory $fixtureRoot
	$codex = [IO.File]::ReadAllText($codexPath)
	Assert-True ([regex]::Matches($codex, '\[mcp_servers.ediprod\]').Count -eq 1) 'An empty server table was duplicated.'
	'All native MCP registration tests passed.'
}
finally {
	$resolvedFixture = [IO.Path]::GetFullPath($fixtureRoot)
	$tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') + '\'
	if (-not $resolvedFixture.StartsWith($tempRoot, [StringComparison]::OrdinalIgnoreCase)) { throw 'Unsafe test cleanup path.' }
	Remove-Item -LiteralPath $resolvedFixture -Recurse -Force
}
