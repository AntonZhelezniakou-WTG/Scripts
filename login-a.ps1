# Refresh the MCP sign-ins of the AI clients: ediprod and wtgkb for Codex, for Claude, and for the Antigravity CLI (agy)
# through mcp-remote, and mcp-elastic. Each client keeps its own sign-in.
# Then refresh the ediProd sign-in of the edi CLI with EdiLogin.
# update-a.ps1 runs this script after its updates. Run it separately when a sign-in expires.
# Run it on the interactive Windows desktop, because each sign-in can open a browser.

$ErrorActionPreference = "Continue"

function Resolve-NativeCommand {
	param(
		[string]$Command
	)

	$resolved = Get-Command $Command -All -ErrorAction SilentlyContinue |
		Where-Object {
			$_.CommandType -in @("Application", "ExternalScript")
		} |
		Select-Object -First 1

	if (-not $resolved) {
		throw "Command not found: $Command"
	}

	return $resolved.Source
}

# mcp-elastic has no login command. Its uv tool environment contains the SSO sign-in package.
function Resolve-McpElasticPython {
	$uv = Resolve-NativeCommand -Command 'uv'
	$global:LASTEXITCODE = 0
	$toolDir = [string](& $uv tool dir)
	if ($global:LASTEXITCODE -ne 0 -or -not $toolDir) {
		throw 'Cannot find the uv tool directory.'
	}

	$python = Join-Path $toolDir 'mcp-elastic\Scripts\python.exe'
	if (-not (Test-Path -LiteralPath $python)) {
		throw "mcp-elastic is not installed as a uv tool: $python"
	}
	return $python
}

# The sign-in saves cookies for one Kibana host only. Use the host from the Copilot registration,
# which VS Code also discovers.
function Get-McpElasticKibanaUrl {
	param([string]$ConfigPath = (Join-Path $env:USERPROFILE '.copilot\mcp-config.json'))

	$config = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($ConfigPath)) -AsHashtable
	$server = if ($config.mcpServers) { $config.mcpServers['mcp-elastic'] }
	$arguments = @(if ($server) { $server.args })
	$url = $null
	# Accept both argparse forms. As in argparse, the last value wins.
	for ($i = 0; $i -lt $arguments.Count; $i++) {
		if ($arguments[$i] -ceq '--kibana-url' -and $i + 1 -lt $arguments.Count) {
			$i++
			$url = $arguments[$i]
		}
		elseif ($arguments[$i] -clike '--kibana-url=*') {
			$url = $arguments[$i].Substring('--kibana-url='.Length)
		}
	}
	if (-not $url) {
		throw "The mcp-elastic registration has no --kibana-url value: $ConfigPath"
	}
	return $url
}

# agy starts ediprod and wtgkb through mcp-remote (see sync-ai-mcp.ps1), and Claude Desktop shares that sign-in.
# mcp-remote-client in the same package connects once with the same options. It refreshes the saved sign-in,
# or opens the browser when the sign-in has expired.
function Get-McpRemoteSignInArgumentList {
	param(
		[string]$Server,
		[string]$ConfigPath = (Join-Path $env:USERPROFILE '.gemini\config\mcp_config.json')
	)

	$config = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($ConfigPath)) -AsHashtable
	$entry = if ($config.mcpServers) { $config.mcpServers[$Server] }
	$arguments = @(if ($entry) { $entry.args })
	$index = [array]::IndexOf($arguments, 'mcp-remote')
	if ($index -lt 0 -or $index + 1 -ge $arguments.Count) {
		throw "The agy $Server registration does not start mcp-remote: $ConfigPath"
	}
	# The default wait for the browser is 30 seconds. An account selection can take longer.
	return @('-y', '-p', 'mcp-remote', 'mcp-remote-client') + $arguments[($index + 1)..($arguments.Count - 1)] + @('--auth-timeout', '120')
}

# EdiLogin (in the folder of this script, which is on PATH) renews the token of the edi CLI, or completes its browser
# sign-in in its own Edge window. GetContext, AspectReview, and the other ediProd commands of that repository use it.
function Resolve-EdiLoginScript {
	$script = Get-Command 'EdiLogin.ps1' -CommandType ExternalScript -ErrorAction SilentlyContinue | Select-Object -First 1
	if (-not $script) {
		throw 'EdiLogin.ps1 is not on PATH. Add the folder of login-a.ps1 to PATH.'
	}
	return $script.Source
}

# Use the server's own sign-in wrapper. It saves cookies to the state directory that the server reads.
$elasticSignIn = 'import asyncio, sys; from elastic_proxy import server; asyncio.run(server.authenticate_browser(sys.argv[1]))'
$logins = @(
	@{ Name = 'codex MCP login (ediprod)'; Command = 'codex'; Server = 'ediprod' }
	@{ Name = 'codex MCP login (wtgkb)'; Command = 'codex'; Server = 'wtgkb' }
	@{ Name = 'claude MCP login (ediprod)'; Command = 'claude'; Server = 'ediprod' }
	# Each AllAgents plugin sync removes and adds the Claude wtgkb registration. The removal deletes its sign-in.
	@{ Name = 'claude MCP login (wtgkb)'; Command = 'claude'; Server = 'wtgkb' }
	@{ Name = 'mcp-remote sign-in (ediprod)'; Command = 'mcp-remote'; Server = 'ediprod' }
	@{ Name = 'mcp-remote sign-in (wtgkb)'; Command = 'mcp-remote'; Server = 'wtgkb' }
	@{ Name = 'mcp-elastic SSO login'; Command = 'mcp-elastic' }
	@{ Name = 'edi CLI sign-in (EdiLogin)'; Command = 'EdiLogin' }
)
$results = @()
# Run each sign-in once. A failed sign-in does not stop the others.
foreach ($login in $logins) {
	$succeeded = $false
	$previousErrorActionPreference = $ErrorActionPreference
	try {
		# npm PowerShell launchers can fail without setting a nonzero native exit code.
		$ErrorActionPreference = 'Stop'
		if ($login.Command -eq 'mcp-elastic') {
			# The sign-in browser keeps its profile, so a valid SSO session can finish without user input.
			$commandPath = Resolve-McpElasticPython
			$arguments = @('-I', '-c', $elasticSignIn, (Get-McpElasticKibanaUrl))
		}
		elseif ($login.Command -eq 'mcp-remote') {
			$commandPath = Resolve-NativeCommand -Command 'npx'
			$arguments = Get-McpRemoteSignInArgumentList -Server $login.Server
		}
		elseif ($login.Command -eq 'EdiLogin') {
			# A new process keeps the functions of Common, which EdiLogin loads, out of this script.
			$commandPath = Resolve-NativeCommand -Command 'pwsh'
			$arguments = @('-NoProfile', '-File', (Resolve-EdiLoginScript))
		}
		else {
			$commandPath = Resolve-NativeCommand -Command $login.Command
			$arguments = @('mcp', 'login', $login.Server)
		}
		Write-Host ""
		Write-Host "Running: $($login.Name)" -ForegroundColor White
		$global:LASTEXITCODE = 0
		if ($login.Command -ne 'mcp-remote') {
			# Do not pipe, capture, or redirect: Claude Code opens no browser when its stdout is not a terminal.
			& $commandPath @arguments
			$succeeded = $global:LASTEXITCODE -eq 0
		}
		else {
			# mcp-remote-client opens the browser without a terminal, so its output can be captured.
			# With closed input, it exits after it connects. Otherwise it first prints all tools of the server.
			$output = @($null | & $commandPath @arguments 2>&1 | ForEach-Object { $line = "$_"; Write-Host $line; $line })
			# Also require the connection message. Then a client that stops before it connects does not pass.
			$succeeded = $global:LASTEXITCODE -eq 0 -and @($output -match 'Connected successfully').Count -gt 0
		}
	}
	catch {
		Write-Host ("{0} failed: {1}" -f $login.Name, $_.Exception.Message) -ForegroundColor Red
	}
	finally {
		$ErrorActionPreference = $previousErrorActionPreference
	}
	$results += [pscustomobject]@{
		Name = $login.Name
		Status = $(if ($succeeded) { 'OK' } else { 'FAILED' })
		Succeeded = $succeeded
	}
}

Write-Host ""
$results | Format-Table Name, Status -AutoSize | Out-Host
if ($results.Succeeded -contains $false) {
	throw 'Some sign-ins failed. See the summary above.'
}
Write-Host "All sign-ins finished." -ForegroundColor Green
