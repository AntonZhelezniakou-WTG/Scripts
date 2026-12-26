param(
	[string]$UserDirectory = $env:USERPROFILE
)

$ErrorActionPreference = 'Stop'
$servers = [ordered]@{
	ediprod = 'https://ediprod.mcp.wtg.zone'
	wtgkb = 'https://knowledge.mcp.wtg.zone'
}

function Set-JsonMcpServers {
	param([string]$Path)

	$original = if (Test-Path -LiteralPath $Path) { [IO.File]::ReadAllText($Path) } else { '{}' }
	$config = ConvertFrom-Json -InputObject $original -AsHashtable
	if (-not $config.Contains('mcpServers')) { $config.mcpServers = [ordered]@{} }
	$changed = $false
	foreach ($name in $servers.Keys) {
		if (-not $config.mcpServers.Contains($name)) { $config.mcpServers[$name] = [ordered]@{} }
		$entry = $config.mcpServers[$name]
		if ($entry.type -ne 'http' -or $entry.url -ne $servers[$name] -or $entry.Contains('command')) {
			foreach ($key in @('command', 'args', 'env', 'env_vars', 'cwd')) { $entry.Remove($key) | Out-Null }
			$entry.type = 'http'
			$entry.url = $servers[$name]
			$changed = $true
		}
	}
	if ($changed) {
		[IO.Directory]::CreateDirectory((Split-Path -Parent $Path)) | Out-Null
		[IO.File]::WriteAllText($Path, ($config | ConvertTo-Json -Depth 100) + "`n")
	}
	Write-Host "MCP configuration verified: $Path"
}

function Set-CodexMcpServers {
	param([string]$Path)

	$original = if (Test-Path -LiteralPath $Path) { [IO.File]::ReadAllText($Path) } else { '' }
	$text = $original
	$newline = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
	foreach ($name in $servers.Keys) {
		# Include subtables in this server block, but never consume another server or setting table.
		$pattern = '(?ms)^\[mcp_servers\.' + $name + '\][^\r\n]*(?:\r?\n|\z).*?(?=^\[(?!mcp_servers\.' + $name + '\.)|\z)'
		$match = [regex]::Match($text, $pattern)
		$section = $match.Value
		if (-not $match.Success -or $section -match '(?m)^\s*command\s*=') {
			$section = "[mcp_servers.$name]${newline}url = `"$($servers[$name])`"${newline}scopes = [`"profile`", `"email`"]${newline}${newline}"
		} else {
			# These entries use single-line values. Reject unfamiliar layouts before writing.
			if ($section -match '(?m)^\s*scopes\s*=\s*\[[^\]\r\n]*$') {
				throw "Multiline OAuth scopes require manual review: $name in $Path"
			}
			$mainEnd = [regex]::Match($section, '(?m)^\[mcp_servers\.' + $name + '\.')
			$main = if ($mainEnd.Success) { $section.Substring(0, $mainEnd.Index) } else { $section }
			$tail = if ($mainEnd.Success) { $section.Substring($mainEnd.Index) } else { '' }
			$settings = [ordered]@{ url = '"' + $servers[$name] + '"'; scopes = '["profile", "email"]' }
			foreach ($setting in $settings.GetEnumerator()) {
				$line = $setting.Key + ' = ' + $setting.Value
				$settingPattern = '(?m)^\s*' + $setting.Key + '\s*=[^\r\n]*'
				if ([regex]::IsMatch($main, $settingPattern)) {
					$main = [regex]::Replace($main, $settingPattern, $line)
				} else { $main = $main.TrimEnd() + $newline + $line + $newline + $newline }
			}
			$section = $main + $tail
		}
		if ($match.Success) {
			$text = $text.Substring(0, $match.Index) + $section + $text.Substring($match.Index + $match.Length)
		} else { $text = $text.TrimEnd() + $newline + $newline + $section }
	}
	if ($text -cne $original) {
		[IO.Directory]::CreateDirectory((Split-Path -Parent $Path)) | Out-Null
		[IO.File]::WriteAllText($Path, $text)
	}
	Write-Host "MCP configuration verified: $Path"
}

# agy cannot sign in to these servers by itself. Its client registration has the redirect URI
# https://antigravity.google/oauth-callback, and the Trusted Hosts policy of the WTG Keycloak rejects it.
# agy therefore starts mcp-remote as a local server. mcp-remote registers a loopback redirect URI.
# The policy also checks the client URI, and the mcp-remote default is a GitHub URL.
# Claude Desktop starts mcp-remote with the same options. mcp-remote keeps one sign-in for each server URL
# in ~/.mcp-auth, so the two clients share it. login-a.ps1 refreshes that sign-in with these arguments.
$agyBridgeOptions = @('--http', '--enable-proxy', '--static-oauth-client-metadata', '{"client_uri":"http://localhost"}')

function Set-AgyMcpServers {
	param([string]$Path)

	# agy can leave an empty file before its first server.
	$original = if (Test-Path -LiteralPath $Path) { [IO.File]::ReadAllText($Path) } else { '' }
	$config = if ($original.Trim()) { ConvertFrom-Json -InputObject $original -AsHashtable } else { [ordered]@{} }
	if (-not $config.Contains('mcpServers')) { $config.mcpServers = [ordered]@{} }
	$changed = $false
	foreach ($name in $servers.Keys) {
		# Use the entry that "agy mcp add" writes for a local server.
		if (-not $config.mcpServers.Contains($name)) { $config.mcpServers[$name] = [ordered]@{ disabled = $false } }
		$entry = $config.mcpServers[$name]
		# npx is a batch file on Windows, so agy starts it through cmd.
		$arguments = @('/c', 'npx', '-y', 'mcp-remote', $servers[$name]) + $agyBridgeOptions
		# With a remote URL, agy would try its own sign-in, which fails.
		$stale = @(@('serverUrl', 'url', 'httpUrl', 'type', 'headers') | Where-Object { $entry.Contains($_) })
		if ($entry.command -cne 'cmd' -or (@($entry.args) -join "`0") -cne ($arguments -join "`0") -or $stale.Count) {
			foreach ($key in $stale) { $entry.Remove($key) | Out-Null }
			$entry.command = 'cmd'
			$entry.args = $arguments
			$changed = $true
		}
	}
	if ($changed) {
		[IO.Directory]::CreateDirectory((Split-Path -Parent $Path)) | Out-Null
		# agy cannot read a file that starts with a UTF-8 byte order mark. WriteAllText writes none.
		[IO.File]::WriteAllText($Path, ($config | ConvertTo-Json -Depth 100) + "`n")
	}
	Write-Host "MCP configuration verified: $Path"
}

# Registration must not start OAuth in an unattended morning update.
# Each client, or mcp-remote for agy, keeps its credentials and opens a browser sign-in when needed.
Set-JsonMcpServers -Path (Join-Path $UserDirectory '.claude.json')
Set-JsonMcpServers -Path (Join-Path $UserDirectory '.copilot/mcp-config.json')
Set-CodexMcpServers -Path (Join-Path $UserDirectory '.codex/config.toml')
# The Antigravity App and the Antigravity CLI share this file.
Set-AgyMcpServers -Path (Join-Path $UserDirectory '.gemini/config/mcp_config.json')
