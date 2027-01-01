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

# Skills that are a copy in the skills folder of Codex. "npx skills" does not update them: it writes to ~/.agents/skills,
# which the other clients also read.
$codexSkills = @(
	@{
		Name = "copy-editing"
		Repository = "https://github.com/coreyhaines31/marketingskills.git"
		Path = "skills/copy-editing"
	},
	@{
		Name = "accessibility"
		Repository = "https://github.com/addyosmani/web-quality-skills.git"
		Path = "skills/accessibility"
	},
	@{
		Name = "frontend-design"
		Repository = "https://github.com/anthropics/skills.git"
		Path = "skills/frontend-design"
	},
	@{
		Name = "web-design-guidelines"
		Repository = "https://github.com/vercel-labs/agent-skills.git"
		Path = "skills/web-design-guidelines"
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
		[switch]$RequireVersion,
		[int]$AttemptLimit = $MaxAttempts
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

		if ($AttemptLimit -gt 0 -and $attempt -ge $AttemptLimit) {
			$after = if (-not $NoVersion) { Get-ToolVersion -Command $VersionCommand }
			return (New-UpdateResult -Name $Name -Before $before -After $after -Succeeded $false)
		}

		Write-Host ("Retrying {0} in {1} seconds..." -f $Command, $DelaySeconds) -ForegroundColor Yellow
		Start-Sleep -Seconds $DelaySeconds
	}
}

# The skills in the lock file of the skills CLI, without the skills that a plugin of AllAgents installs: AllAgents updates
# these folders.
function Get-TrackedSkillNames {
	param([string]$UserDirectory = $HOME)

	$lockPath = Join-Path $UserDirectory '.agents/.skill-lock.json'
	if (-not (Test-Path -LiteralPath $lockPath)) { return }
	$lock = Get-Content -LiteralPath $lockPath -Raw | ConvertFrom-Json -AsHashtable
	$pluginFolders = @()
	$statePath = Join-Path $UserDirectory '.allagents/sync-state.json'
	if (Test-Path -LiteralPath $statePath) {
		$state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json -AsHashtable
		$pluginFolders = @($state.files.Values | ForEach-Object { $_ })
	}
	$lock.skills.Keys | Where-Object { ".agents/skills/$_/" -notin $pluginFolders } | Sort-Object
}

# The user plugins of Claude Code. The CLI contains the builtin plugins, and claude.ai updates the synced ones.
function Get-ClaudePluginIds {
	$commandPath = Resolve-NativeCommand -Command 'claude'
	$global:LASTEXITCODE = 0
	$output = & $commandPath plugin list --json
	if ($global:LASTEXITCODE -ne 0) { throw "claude plugin list exited with code $global:LASTEXITCODE." }
	($output -join "`n" | ConvertFrom-Json) | Where-Object { $_.scope -eq 'user' -and $_.id -notlike '*@builtin' } | ForEach-Object { $_.id }
}

# The updates of the installed plugins and skills. The lists come from the managers, so a new plugin needs no change here.
# agy has no command for this, and has no plugins of its own.
function Get-PluginUpdates {
	@{ Name = 'AllAgents plugins'; Command = 'npx'; Arguments = @('--yes', 'allagents', 'update', '--scope', 'user', '--yes') }
	$skillNames = @(Get-TrackedSkillNames)
	if ($skillNames) {
		@{ Name = 'Skills of the skills CLI'; Command = 'npx'; Arguments = @('--yes', 'skills', 'update') + $skillNames + @('--global', '--yes') }
	}
	@{ Name = 'Claude marketplaces'; Command = 'claude'; Arguments = @('plugin', 'marketplace', 'update') }
	foreach ($id in Get-ClaudePluginIds) {
		@{ Name = "Claude plugin $id"; Command = 'claude'; Arguments = @('plugin', 'update', $id, '--scope', 'user') }
	}
	@{ Name = 'Codex plugins'; Command = 'codex'; Arguments = @('plugin', 'marketplace', 'upgrade') }
	@{ Name = 'Copilot plugins'; Command = 'copilot'; Arguments = @('plugin', 'update', '--all') }
	if (Get-Command rex -ErrorAction SilentlyContinue) {
		@{ Name = 'Rex skill'; Command = 'rex'; Arguments = @('skill', 'setup') }
	}
}

# The version and a hash of the content of a skill folder, for example "2.2.5 (1a2b3c4d)": a skill can change without a
# new version.
function Get-SkillState {
	param([string]$Folder)

	$skillFile = Join-Path $Folder 'SKILL.md'
	if (-not (Test-Path -LiteralPath $skillFile)) { return $null }
	$files = Get-ChildItem -LiteralPath $Folder -Recurse -File -Force -Name | Sort-Object | ForEach-Object {
		'{0} {1}' -f $_, (Get-FileHash -LiteralPath (Join-Path $Folder $_)).Hash
	}
	$hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($files -join "`n")))
	$version = 'no version'
	if ((Get-Content -LiteralPath $skillFile -Raw) -match '(?s)\A---\r?\n(?:(?!\n---).)*?\n\s*version:\s*["'']?(?<version>[^\s"'']+)') {
		$version = $Matches.version
	}
	return "$version ($($hash.Substring(0, 8).ToLowerInvariant()))"
}

# Replaces the copy of a skill in the skills folder of Codex when its repository has another content.
function Update-CodexSkill {
	param([string]$Name, [string]$Repository, [string]$Path)

	$ErrorActionPreference = 'Stop'
	$codexHome = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $HOME '.codex' }
	$target = Join-Path $codexHome "skills/$Name"
	# On the drive of the target, so that a move replaces the folder. Outside the skills folder, so that Codex does not read it.
	$work = Join-Path $codexHome "skill-update-$([guid]::NewGuid().ToString('N'))"
	$resultName = "Codex skill $Name"
	$before = $null
	try {
		if ((Get-Item -LiteralPath $target -Force -ErrorAction Ignore).LinkType) { throw "$target is a link, not a copy." }
		$before = Get-SkillState $target
		Write-Host ""
		Write-Host ("{0}: version before = {1}" -f $resultName, $(if ($before) { $before } else { 'unknown' }))

		# Keep the line endings of the repository, or else each run finds a change.
		git clone --quiet --depth 1 --filter=blob:none --sparse --config core.autocrlf=false $Repository "$work/clone" | Out-Host
		if ($LASTEXITCODE) { throw "git clone of $Repository exited with code $LASTEXITCODE." }
		git -C "$work/clone" sparse-checkout set $Path | Out-Host
		if ($LASTEXITCODE) { throw "git sparse-checkout of $Path exited with code $LASTEXITCODE." }
		$source = Join-Path $work "clone/$Path"
		$after = Get-SkillState $source
		if (-not $after) { throw "$Repository has no $Path/SKILL.md." }

		if ($after -cne $before) {
			$null = New-Item -ItemType Directory -Force (Split-Path $target)
			$old = Join-Path $work 'old'
			if (Test-Path -LiteralPath $target) { Move-Item -LiteralPath $target -Destination $old }
			try { Move-Item -LiteralPath $source -Destination $target }
			catch {
				if (Test-Path -LiteralPath $old) { Move-Item -LiteralPath $old -Destination $target }
				throw
			}
		}
		$summary = New-UpdateResult -Name $resultName -Before $before -After $after -Succeeded $true
		Write-Host ("{0}: {1} -> {2}; {3}" -f $resultName, $summary.Before, $summary.After, $summary.Status) -ForegroundColor Green
		return $summary
	}
	catch {
		Write-Host ("{0} update failed: {1}" -f $resultName, $_.Exception.Message) -ForegroundColor Red
		return (New-UpdateResult -Name $resultName -Before $before -After $before -Succeeded $false)
	}
	finally {
		if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction Continue }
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

# A source that is not available must not stop the other updates: limit the attempts.
$pluginAttempts = if ($MaxAttempts -gt 0) { $MaxAttempts } else { 3 }
try {
	foreach ($pluginUpdate in @(Get-PluginUpdates)) {
		$results += Invoke-UpdateUntilSuccess @pluginUpdate -NoVersion -AttemptLimit $pluginAttempts
	}
}
catch {
	Write-Host ("Plugin updates failed: {0}" -f $_.Exception.Message) -ForegroundColor Red
	$results += New-UpdateResult -Name 'Plugins and skills' -Succeeded $false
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

foreach ($codexSkill in $codexSkills) {
	$results += Update-CodexSkill @codexSkill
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
