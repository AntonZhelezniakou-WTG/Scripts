param(
	[int]$DelaySeconds = 10,
	[int]$MaxAttempts = 0,
	[switch]$SkipMcpLogin
)

$ErrorActionPreference = "Continue"

$tools = @(
	@{
		Command = "npm"
		VersionCommand = "claude"
		RequireVersion = $true
		# The corporate mirror can lack the platform-specific optional package.
		Arguments = @("install", "-g", "@anthropic-ai/claude-code@latest", "--registry=https://registry.npmjs.org", "--include=optional", "--ignore-scripts=false", "--foreground-scripts")
	},
	@{
		Command = "copilot"
		Arguments = @("update")
	},
	@{
		Command = "codex"
		Arguments = @("update")
	},
	@{
		Command = "agy"
		RequireVersion = $true
		# The Antigravity install script skips an existing agy.exe. Its built-in updater
		# also runs in the background; "agy update" runs it now and waits for the result.
		Arguments = @("update")
	},
	@{
		Command = "edi"
		RequireVersion = $true
		# Installs only a newer version, with the package manager (npm or bun) that installed edi.
		Arguments = @("update")
	}
)

$failureRegex = @(
	"(?i)\bfailed\b",
	"(?i)\berror\b",
	"(?i)unable to fetch",
	"(?i)network",
	"(?i)timeout",
	"(?i)econnreset",
	"(?i)etimedout",
	"(?i)eai_again",
	"(?i)npm registry is unreachable",
	"(?i)proxy",
	"(?i)firewall",
	"(?i)npm warn cleanup\s+Failed",
	"(?i)Failed to remove some directories",
	"(?i)operation not permitted",
	"(?i)\bEPERM\b",
	"(?i)permission denied",
	"(?i)resource busy",
	"(?i)file is being used by another process"
) -join "|"

function Remove-AnsiEscapeSequences {
	param(
		[string]$Text
	)

	return $Text -replace "`e\[[0-?]*[ -/]*[@-~]", ""
}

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

function Write-RunHeader {
	param(
		[string]$Command,
		[string[]]$Arguments,
		[int]$Attempt
	)

	Write-Host ""
	Write-Host ("[{0}] Running: {1} {2}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Command, ($Arguments -join " ")) -ForegroundColor White
	Write-Host ("Attempt: {0}" -f $Attempt) -ForegroundColor DarkGray
}

function Get-ToolVersion {
	param([string]$Command)

	# Any edi command except "update" can start a detached daily self-update, which
	# would race the "edi update" install. edi disables that when CI is set.
	$originalCi = $env:CI
	try {
		if ($Command -eq 'edi') { $env:CI = '1' }
		$commandPath = Resolve-NativeCommand -Command $Command
		if ($Command -eq 'claude') {
			$binary = Join-Path (Split-Path $commandPath) 'node_modules/@anthropic-ai/claude-code/bin/claude.exe'
			if (Test-Path -LiteralPath $binary) {
				# npm ships a text placeholder with an .exe extension until postinstall succeeds.
				$stream = [IO.File]::OpenRead($binary)
				try {
					if ($stream.ReadByte() -ne 0x4D -or $stream.ReadByte() -ne 0x5A) { return $null }
				}
				finally { $stream.Dispose() }
			}
		}
		$global:LASTEXITCODE = 0
		$output = & $commandPath --version 2>&1
		if ($global:LASTEXITCODE -ne 0) { return $null }
		$text = Remove-AnsiEscapeSequences -Text ($output -join "`n")
		if ($text -match '(?m)^\s*(?:v|claude(?:-code)?\s+|codex-cli\s+|GitHub Copilot CLI\s+)?(?<version>\d+\.\d+\.\d+(?:-[0-9A-Za-z]+(?:[.-][0-9A-Za-z]+)*)?(?:\+[0-9A-Za-z]+(?:[.-][0-9A-Za-z]+)*)?)(?=\s|\.|$)') {
			return $Matches.version
		}
	}
	catch { }
	finally {
		if ($Command -eq 'edi') { $env:CI = $originalCi }
	}
	return $null
}

function New-UpdateResult {
	param([string]$Name, [string]$Before, [string]$After, [bool]$Succeeded)

	$status = if (-not $Succeeded) { 'FAILED' }
	elseif (-not $Before -or -not $After) { 'OK; version change unknown' }
	elseif ($Before -ceq $After) { 'OK; unchanged' }
	else { 'OK; version changed' }
	[pscustomobject]@{
		Name = $Name
		Before = $(if ($Before) { $Before } else { 'unknown' })
		After = $(if ($After) { $After } else { 'unknown' })
		Status = $status
		Succeeded = $Succeeded
	}
}

function Invoke-UpdateAttempt {
	param(
		[string]$Command,
		[string[]]$Arguments
	)

	$commandPath = Resolve-NativeCommand -Command $Command

	$transcriptPath = Join-Path $env:TEMP ("update-a-{0}-{1}.log" -f $Command, [guid]::NewGuid().ToString("N"))
	$transcriptStarted = $false

	try {
		Start-Transcript -Path $transcriptPath -Force -UseMinimalHeader | Out-Null
		$transcriptStarted = $true

		$global:LASTEXITCODE = 0
		& $commandPath @Arguments | Out-Host
		$exitCode = $global:LASTEXITCODE
	}
	finally {
		if ($transcriptStarted) {
			Stop-Transcript | Out-Null
		}
	}

	if ($null -eq $exitCode) {
		$exitCode = 0
	}

	$text = ""
	if (Test-Path $transcriptPath) {
		$text = Get-Content -LiteralPath $transcriptPath -Raw -ErrorAction SilentlyContinue
		Remove-Item -LiteralPath $transcriptPath -Force -ErrorAction SilentlyContinue
	}

	$plainText = Remove-AnsiEscapeSequences -Text $text

	return [pscustomobject]@{
		ExitCode = $exitCode
		Text = $plainText
	}
}

function Invoke-UpdateUntilSuccess {
	param(
		[string]$Command,
		[string[]]$Arguments,
		[string]$Name = $Command,
		[switch]$NoVersion,
		[string]$VersionCommand = $Command,
		[switch]$RequireVersion
	)

	$before = if (-not $NoVersion) { Get-ToolVersion -Command $VersionCommand }
	Write-Host ("{0}: version before = {1}" -f $Name, $(if ($before) { $before } else { 'unknown' }))
	$attempt = 0

	while ($true) {
		$attempt++

		Write-RunHeader -Command $Command -Arguments $Arguments -Attempt $attempt

		try {
			$result = Invoke-UpdateAttempt -Command $Command -Arguments $Arguments
		}
		catch {
			Write-Host ("FAILED: {0}" -f $_.Exception.Message) -ForegroundColor Red
			$result = [pscustomobject]@{
				ExitCode = 1
				Text = $_.Exception.Message
			}
		}

		$hasFailureText = $result.Text -match $failureRegex
		$after = $null
		if ($result.ExitCode -eq 0 -and -not $hasFailureText -and -not $NoVersion) {
			$after = Get-ToolVersion -Command $VersionCommand
			if ($RequireVersion -and -not $after) {
				$result.ExitCode = 1
				Write-Host "FAILED: $VersionCommand is not runnable after installation." -ForegroundColor Red
			}
		}

		if ($result.ExitCode -eq 0 -and -not $hasFailureText) {
			$summary = New-UpdateResult -Name $Name -Before $before -After $after -Succeeded $true
			Write-Host ("{0}: {1} -> {2}; {3}" -f $Name, $summary.Before, $summary.After, $summary.Status) -ForegroundColor Green
			return $summary
		}

		if ($hasFailureText) {
			Write-Host ("FAILED: {0} output contains failure markers." -f $Command) -ForegroundColor Red
		}
		else {
			Write-Host ("FAILED: {0} exited with code {1}." -f $Command, $result.ExitCode) -ForegroundColor Red
		}

		if ($MaxAttempts -gt 0 -and $attempt -ge $MaxAttempts) {
			$after = if (-not $NoVersion) { Get-ToolVersion -Command $VersionCommand }
			return (New-UpdateResult -Name $Name -Before $before -After $after -Succeeded $false)
		}

		Write-Host ("Retrying {0} in {1} seconds..." -f $Command, $DelaySeconds) -ForegroundColor Yellow
		Start-Sleep -Seconds $DelaySeconds
	}
}

# The agy installer adds its folder to the user PATH only. A terminal that started before the installation
# does not have it, and the agy update would then retry without end.
$agyBin = Join-Path $env:LOCALAPPDATA 'agy\bin'
if ((Test-Path -LiteralPath $agyBin) -and (($env:PATH -split ';') -notcontains $agyBin)) {
	$env:PATH = "$agyBin;$env:PATH"
}

$results = @(foreach ($tool in $tools) {
	$versionCommand = if ($tool.VersionCommand) { $tool.VersionCommand } else { $tool.Command }
	Invoke-UpdateUntilSuccess `
		-Command $tool.Command `
		-Arguments $tool.Arguments `
		-Name $versionCommand `
		-VersionCommand $versionCommand `
		-RequireVersion:([bool]$tool.RequireVersion)
})

# The WorkIQ MCP server and CLI run through npx. npx keeps each package spec in its own cache folder: the MCP server
# and the CLI use the spec without a version, for which npm checks the registry, and @latest has a folder of its own.
foreach ($workIqSpec in @('@microsoft/workiq@latest', '@microsoft/workiq')) {
	$results += Invoke-UpdateUntilSuccess -Command npx -Name $workIqSpec -NoVersion `
		-Arguments @('-y', $workIqSpec, 'version')
}

foreach ($plugin in @('ediprod@wtg-ai-prompts', 'wtgkb@wtg-ai-prompts', 'cargowise@wtg-ai-prompts')) {
	# AllAgents does not expose a reliable installed plugin version here.
	$results += Invoke-UpdateUntilSuccess -Command npx -Name $plugin -NoVersion `
		-Arguments @('--yes', 'allagents', 'plugin', 'install', $plugin, '--scope', 'user', '--yes')
}

# Some plugins contain skills only. Restore native MCP registration after plugin sync.
try {
	& (Join-Path $PSScriptRoot 'sync-ai-mcp.ps1')
	$results += New-UpdateResult -Name 'Native MCP registration' -Succeeded $true
}
catch {
	Write-Host ("MCP registration failed: {0}" -f $_.Exception.Message) -ForegroundColor Red
	$results += New-UpdateResult -Name 'Native MCP registration' -Succeeded $false
}

# AllAgents installs plugin agents for Claude and Copilot only. Generate the Codex and Antigravity agents.
try {
	& (Join-Path $PSScriptRoot 'sync-ai-agents.ps1')
	$results += New-UpdateResult -Name 'AI agents' -Succeeded $true
}
catch {
	Write-Host ("AI agent sync failed: {0}" -f $_.Exception.Message) -ForegroundColor Red
	$results += New-UpdateResult -Name 'AI agents' -Succeeded $false
}

# Run the browser sign-ins once, outside the update retry loop and transcript.
# Use -SkipMcpLogin when running without an interactive Windows desktop.
if (-not $SkipMcpLogin) {
	$succeeded = $false
	try {
		# Do not pipe, capture, or redirect: Claude Code opens no browser when its stdout is not a terminal.
		& (Join-Path $PSScriptRoot 'login-a.ps1')
		$succeeded = $true
	}
	catch {
		Write-Host ("MCP sign-ins failed: {0}" -f $_.Exception.Message) -ForegroundColor Red
	}
	$results += [pscustomobject]@{
		Name = 'MCP sign-ins'
		Before = '-'
		After = '-'
		Status = $(if ($succeeded) { 'OK' } else { 'FAILED' })
		Succeeded = $succeeded
	}
}

Write-Host ""
$results | Format-Table Name, Before, After, Status -AutoSize | Out-Host
if ($results.Succeeded -contains $false) {
	throw 'Some update commands failed. See the summary above.'
}
Write-Host "All update commands finished." -ForegroundColor Green
