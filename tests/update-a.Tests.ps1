# update-a: the versions of the tools, the retries, the failure markers, and the steps after the updates. Stubs replace
# each update: the test installs nothing.
$ErrorActionPreference = 'Stop'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile(
	(Join-Path $PSScriptRoot '../update-a.ps1'), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors -join "`n") }
# Load functions only: never run real updates from this test.
foreach ($fn in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
	. ([scriptblock]::Create($fn.Extent.Text))
}

. (Join-Path $PSScriptRoot 'AiClientTestHelpers.ps1')

# Load the real tool table and failure markers. They are data only, so no updater runs.
foreach ($name in @('tools', 'failureRegex', 'codexSkills')) {
	$assignment = $ast.EndBlock.Statements | Where-Object {
		$_ -is [System.Management.Automation.Language.AssignmentStatementAst] -and
		$_.Left.VariablePath.UserPath -eq $name
	}
	Assert-Equal @($assignment).Count 1
	. ([scriptblock]::Create($assignment.Extent.Text))
}
$agy = @($tools | Where-Object { $_.Command -eq 'agy' })
Assert-Equal $agy.Count 1
Assert-Equal ($agy[0].Arguments -join ' ') 'update'
Assert-Equal $agy[0].RequireVersion $true
# Messages of agy 1.5.20: a success must not trigger a retry, and a failure must.
foreach ($text in @('Checking for updates... (current version 1.5.20)', 'You are already on the latest version.', 'Update successful! Please restart agy.')) {
	if ($text -match $failureRegex) { throw "agy success output matches a failure marker: $text" }
}
if ('Update failed, please install from website' -notmatch $failureRegex) { throw 'agy failure output is not a failure marker' }

function Resolve-NativeCommand {
	return { $script:probeCi = $env:CI; $global:LASTEXITCODE = $script:probeExit; $script:probeOutput }
}
$script:probeExit = 0
foreach ($case in @(
	@('2.1.283 (Claude Code)', '2.1.283'),
	@("GitHub Copilot CLI 1.0.89-5.`nRun 'copilot update' to check for updates.", '1.0.89-5'),
	@('codex-cli 0.157.1', '0.157.1'),
	@('2.10.0', '2.10.0'),
	@("`e[32m1.2.3-beta.2+build.4`e[0m", '1.2.3-beta.2+build.4'),
	@('Version unavailable', $null)
)) {
	$script:probeOutput = $case[0]
	Assert-Equal (Get-ToolVersion test) $case[1]
}
$script:probeExit = 1
$script:probeOutput = '1.2.3'
Assert-Equal (Get-ToolVersion test) $null

# An edi version probe must not start the detached daily self-update of edi.
$originalCi = $env:CI
try {
	$env:CI = $null
	$script:probeExit = 0
	$script:probeOutput = '2.10.0'
	Assert-Equal (Get-ToolVersion edi) '2.10.0'
	Assert-Equal $script:probeCi '1'
	Assert-Equal $env:CI $null
	Assert-Equal (Get-ToolVersion codex) '2.10.0'
	Assert-Equal $script:probeCi $null

	$env:CI = 'kept'
	Assert-Equal (Get-ToolVersion edi) '2.10.0'
	Assert-Equal $env:CI 'kept'
}
finally { $env:CI = $originalCi }
$script:probeExit = 1
$script:probeOutput = '1.2.3'

# Exercise real transcript/output handling without invoking any updater.
foreach ($code in @(0, 7)) {
	$script:probeExit = $code
	$result = @(Invoke-UpdateAttempt test @('update'))
	Assert-Equal $result.Count 1
	Assert-Equal $result[0].ExitCode $code
	if ($result[0].Text -notmatch '1\.2\.3') { throw 'Command output missing from transcript' }
}

Assert-Equal (New-UpdateResult test '1.0.0' '1.0.1' $true).Status 'OK; version changed'
Assert-Equal (New-UpdateResult test '1.0.0' '1.0.0' $true).Status 'OK; unchanged'
Assert-Equal (New-UpdateResult test '' '1.0.0' $true).Status 'OK; version change unknown'
Assert-Equal (New-UpdateResult test '1.0.0' '' $true).Status 'OK; version change unknown'
Assert-Equal (New-UpdateResult test '1.0.0' '1.0.1' $false).Status 'FAILED'

# Update a skill of a scratch CODEX_HOME from a scratch repository, with real git and without the network.
$savedEnvironment = @{}
foreach ($name in 'CODEX_HOME', 'GIT_CONFIG_GLOBAL', 'GIT_CONFIG_NOSYSTEM') { $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name) }
$scratch = Join-Path ([IO.Path]::GetTempPath()) "scripts-test-update-a-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
try {
	$null = New-Item -ItemType Directory -Force "$scratch/repo/skills/demo/references", "$scratch/repo/other", "$scratch/codex/skills/demo"
	[IO.File]::WriteAllText("$scratch/gitconfig", "[user]`n`tname = Test`n`temail = test@example.com`n[core]`n`tautocrlf = true`n")
	$env:CODEX_HOME = "$scratch/codex"
	$env:GIT_CONFIG_GLOBAL = "$scratch/gitconfig"
	$env:GIT_CONFIG_NOSYSTEM = '1'
	$skillText = "---`nname: demo`nmetadata:`n  version: 1.1.0`n---`nversion: 9.9.9`n"
	[IO.File]::WriteAllText("$scratch/repo/skills/demo/SKILL.md", $skillText)
	[IO.File]::WriteAllText("$scratch/repo/skills/demo/references/a.md", "new`n")
	[IO.File]::WriteAllText("$scratch/repo/other/b.md", "other`n")
	git -C "$scratch/repo" init -q -b main
	git -C "$scratch/repo" -c core.autocrlf=false add -A
	git -C "$scratch/repo" commit -q -m one
	Assert-Equal $LASTEXITCODE 0
	$demo = @{ Name = 'demo'; Repository = "file:///$($scratch.Replace('\', '/'))/repo"; Path = 'skills/demo' }
	$copy = "$scratch/codex/skills/demo"

	# An old copy: the new files replace it, and a file that the repository does not have goes away.
	[IO.File]::WriteAllText("$copy/SKILL.md", "---`nname: demo`nmetadata:`n  version: 1.0.0`n---`n")
	[IO.File]::WriteAllText("$copy/stale.md", 'stale')
	$result = @(Update-CodexSkill @demo)
	Assert-Equal $result.Count 1
	Assert-Equal $result[0].Name 'Codex skill demo'
	Assert-Equal $result[0].Status 'OK; version changed'
	Assert-Equal ($result[0].Before -replace ' .*') '1.0.0'
	Assert-Equal ($result[0].After -replace ' .*') '1.1.0'
	Assert-Equal ([IO.File]::ReadAllText("$copy/SKILL.md")) $skillText
	Assert-Equal ((Get-ChildItem $copy -Recurse -File -Name | Sort-Object) -join ',') 'references\a.md,SKILL.md'

	# The same content: no change.
	Assert-Equal (Update-CodexSkill @demo).Status 'OK; unchanged'

	# Another content with the same version is a change.
	[IO.File]::WriteAllText("$copy/references/a.md", "old`n")
	Assert-Equal (Update-CodexSkill @demo).Status 'OK; version changed'
	Assert-Equal ([IO.File]::ReadAllText("$copy/references/a.md")) "new`n"

	# A failure keeps the copy.
	foreach ($change in @(@{ Path = 'skills/missing' }, @{ Repository = "$($demo.Repository)-missing" })) {
		$broken = $demo.Clone()
		foreach ($key in $change.Keys) { $broken[$key] = $change[$key] }
		$result = Update-CodexSkill @broken
		Assert-Equal $result.Succeeded $false
		Assert-Equal $result.After $result.Before
		Assert-Equal ([IO.File]::ReadAllText("$copy/SKILL.md")) $skillText
	}

	# No copy yet: the update installs it.
	Remove-Item -LiteralPath $copy -Recurse -Force
	Assert-Equal (Update-CodexSkill @demo).Succeeded $true
	Assert-Equal (Test-Path -LiteralPath "$copy/SKILL.md") $true

	# A link belongs to another installer: do not replace it, and do not change its target.
	Move-Item -LiteralPath $copy -Destination "$scratch/shared"
	$null = New-Item -ItemType Junction -Path $copy -Target "$scratch/shared"
	Assert-Equal (Update-CodexSkill @demo).Succeeded $false
	Assert-Equal (Get-Item -LiteralPath $copy).LinkType 'Junction'

	Assert-Equal @(Get-ChildItem "$scratch/codex" -Filter 'skill-update-*').Count 0
}
finally {
	foreach ($name in $savedEnvironment.Keys) { [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name]) }
	if (Test-Path -LiteralPath $scratch) { Remove-Item -LiteralPath $scratch -Recurse -Force }
}

$DelaySeconds = 0
$MaxAttempts = 2
$failureRegex = '\bfailed\b'
function Get-ToolVersion {
	$script:versionCalls++
	if ($script:versionCalls -eq 1) { '1.0.0' } else { '1.0.1' }
}
function Invoke-UpdateAttempt {
	$script:attemptCalls++
	$failed = $script:alwaysFail -or $script:attemptCalls -eq 1
	[pscustomobject]@{ ExitCode = [int]$failed; Text = '' }
}
$script:versionCalls = 0
$script:attemptCalls = 0
$script:alwaysFail = $false
$result = @(Invoke-UpdateUntilSuccess test @('update'))
Assert-Equal $result.Count 1
Assert-Equal $result[0].Before '1.0.0'
Assert-Equal $result[0].After '1.0.1'
Assert-Equal $script:versionCalls 2
Assert-Equal $script:attemptCalls 2

$script:alwaysFail = $true
$result = Invoke-UpdateUntilSuccess test @('update')
Assert-Equal $result.Succeeded $false

# The limit of one call replaces the limit of the script.
$script:attemptCalls = 0
Assert-Equal (Invoke-UpdateUntilSuccess test @('update') -AttemptLimit 3).Succeeded $false
Assert-Equal $script:attemptCalls 3

$script:alwaysFail = $false
$script:versionCalls = 0
$result = Invoke-UpdateUntilSuccess npx @('install') -Name plugin -NoVersion
Assert-Equal $result.Name 'plugin'
Assert-Equal $result.Status 'OK; version change unknown'
Assert-Equal $script:versionCalls 0

# A zero exit code with failure markers must still fail.
function Invoke-UpdateAttempt { [pscustomobject]@{ ExitCode = 0; Text = 'operation failed' } }
$result = Invoke-UpdateUntilSuccess npx @('install') -Name plugin -NoVersion
Assert-Equal $result.Succeeded $false

# An npm success must not hide an unusable Claude installation.
function Invoke-UpdateAttempt { [pscustomobject]@{ ExitCode = 0; Text = '' } }
function Get-ToolVersion {
	param($Command)
	Assert-Equal $Command 'claude'
	return $null
}
$result = Invoke-UpdateUntilSuccess npm @('install') -Name claude -VersionCommand claude -RequireVersion
Assert-Equal $result.Succeeded $false
Assert-Equal $result.Name 'claude'

$script:versionCalls = 0
function Get-ToolVersion {
	param($Command)
	Assert-Equal $Command 'claude'
	$script:versionCalls++
	if ($script:versionCalls -gt 1) { '2.1.291' }
}
$result = Invoke-UpdateUntilSuccess npm @('install') -Name claude -VersionCommand claude -RequireVersion
Assert-Equal $result.Succeeded $true
Assert-Equal $result.Before 'unknown'
Assert-Equal $result.After '2.1.291'

# Execute the actual WorkIQ loop with a stub, without npx: both cache folders of npx, @latest and the spec of the MCP
# server.
$workIqLoop = $ast.EndBlock.Statements | Where-Object {
	$_ -is [System.Management.Automation.Language.ForEachStatementAst] -and $_.Variable.VariablePath.UserPath -eq 'workIqSpec'
}
Assert-Equal @($workIqLoop).Count 1
function Invoke-UpdateUntilSuccess {
	param($Command, $Arguments, $Name, [switch]$NoVersion)
	Assert-Equal $Command 'npx'
	Assert-Equal $NoVersion.IsPresent $true
	Assert-Equal ($Arguments -join ' ') "-y $Name version"
	[pscustomobject]@{ Name = $Name; Succeeded = $true }
}
$results = @()
. ([scriptblock]::Create($workIqLoop.Extent.Text))
Assert-Equal ($results.Name -join ',') '@microsoft/workiq@latest,@microsoft/workiq'
if ('1.0.1.47154' -match $failureRegex) { throw 'The output of workiq version matches a failure marker.' }

# The skills of the skills CLI, without the ones that AllAgents installs, from scratch files.
$scratch = Join-Path ([IO.Path]::GetTempPath()) "scripts-test-update-a-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
try {
	$null = New-Item -ItemType Directory -Force "$scratch/.agents", "$scratch/.allagents"
	Assert-Equal @(Get-TrackedSkillNames $scratch).Count 0
	[IO.File]::WriteAllText("$scratch/.agents/.skill-lock.json", '{"skills":{"zeta":{},"plugin-skill":{},"alpha":{}}}')
	Assert-Equal ((Get-TrackedSkillNames $scratch) -join ',') 'alpha,plugin-skill,zeta'
	[IO.File]::WriteAllText("$scratch/.allagents/sync-state.json", '{"files":{"universal":[".agents/skills/plugin-skill/"],"claude":[".claude/skills/alpha/"]}}')
	Assert-Equal ((Get-TrackedSkillNames $scratch) -join ',') 'alpha,zeta'
}
finally { Remove-Item -LiteralPath $scratch -Recurse -Force }

# Only the user plugins of Claude Code, without the builtin and the synced ones.
function Resolve-NativeCommand {
	param($Command)
	Assert-Equal $Command 'claude'
	return { $global:LASTEXITCODE = $script:probeExit; '[{"id":"a@m","scope":"user"},', '{"id":"b@builtin","scope":"user"},{"id":"c@synced","scope":"synced"}]' }
}
$script:probeExit = 0
Assert-Equal ((Get-ClaudePluginIds) -join ',') 'a@m'
$script:probeExit = 1
$message = try { $null = Get-ClaudePluginIds } catch { $_.Exception.Message }
Assert-Equal $message 'claude plugin list exited with code 1.'

# Execute the actual plugin step with stubs, without installing anything. A failed update does not stop the next ones.
$pluginStep = $ast.EndBlock.Statements | Where-Object {
	$_ -is [System.Management.Automation.Language.TryStatementAst] -and $_.Body.Extent.Text.Contains('Get-PluginUpdates')
}
Assert-Equal @($pluginStep).Count 1
function Get-TrackedSkillNames { $script:skillNames }
function Get-ClaudePluginIds { if ($script:claudeFails) { throw 'Simulated claude failure' }; 'a@m' }
function Get-Command { param($Name) Assert-Equal $Name 'rex'; if ($script:hasRex) { 'rex' } }
function Invoke-UpdateUntilSuccess {
	param($Command, $Arguments, $Name, [switch]$NoVersion, $AttemptLimit)
	Assert-Equal $NoVersion.IsPresent $true
	Assert-Equal $AttemptLimit 3
	[pscustomobject]@{ Name = "$Command $($Arguments -join ' ')"; Succeeded = $Command -ne 'codex' }
}
$pluginAttempts = 3
$script:claudeFails = $false
$script:skillNames = @('alpha', 'zeta')
$script:hasRex = $true
$results = @()
. ([scriptblock]::Create($pluginStep.Extent.Text))
Assert-Equal ($results.Name -join '|') (@(
	'npx --yes allagents update --scope user --yes'
	'npx --yes skills update alpha zeta --global --yes'
	'claude plugin marketplace update'
	'claude plugin update a@m --scope user'
	'codex plugin marketplace upgrade'
	'copilot plugin update --all'
	'rex skill setup'
) -join '|')

# Without skills and Rex: no update of all skills by an empty list, and no Rex step.
$script:skillNames = @()
$script:hasRex = $false
$results = @()
. ([scriptblock]::Create($pluginStep.Extent.Text))
Assert-Equal @($results | Where-Object { $_.Name -match 'skills update|rex' }).Count 0
$script:claudeFails = $true
$results = @()
. ([scriptblock]::Create($pluginStep.Extent.Text))
Assert-Equal $results[-1].Name 'Plugins and skills'
Assert-Equal $results[-1].Succeeded $false
Remove-Item function:Get-Command
# Execute the actual loop of the Codex skills with a stub, without git.
$skillLoop = $ast.EndBlock.Statements | Where-Object {
	$_ -is [System.Management.Automation.Language.ForEachStatementAst] -and $_.Variable.VariablePath.UserPath -eq 'codexSkill'
}
Assert-Equal @($skillLoop).Count 1
function Update-CodexSkill {
	param($Name, $Repository, $Path)
	[pscustomobject]@{ Name = "$Name|$Repository|$Path"; Succeeded = $true }
}
$results = @()
. ([scriptblock]::Create($skillLoop.Extent.Text))
Assert-Equal ($results.Name -join ',') (@(
	'copy-editing|https://github.com/coreyhaines31/marketingskills.git|skills/copy-editing'
	'accessibility|https://github.com/addyosmani/web-quality-skills.git|skills/accessibility'
	'frontend-design|https://github.com/anthropics/skills.git|skills/frontend-design'
	'web-design-guidelines|https://github.com/vercel-labs/agent-skills.git|skills/web-design-guidelines'
) -join ',')

# Run the sign-in step with a stub, without opening a browser or changing credentials.
$loginBlock = $ast.EndBlock.Statements | Where-Object {
	$_ -is [System.Management.Automation.Language.IfStatementAst] -and
	$_.Clauses[0].Item1.Extent.Text -eq '-not $SkipMcpLogin'
}
Assert-Equal @($loginBlock).Count 1
Assert-OutputNotCaptured ($loginBlock.Find({
	param($n)
	$n -is [System.Management.Automation.Language.CommandAst] -and $n.InvocationOperator -eq 'Ampersand' -and
	$n.Extent.Text.Contains("'login-a.ps1'")
}, $true))
function Join-Path {
	param($Path, $ChildPath)
	Assert-Equal $ChildPath 'login-a.ps1'
	return {
		$script:loginRuns++
		if ($script:loginFails) { throw 'Some MCP sign-ins failed. See the summary above.' }
	}
}
foreach ($case in @(
	@{ Skip = $false; Fails = $false; Status = 'OK' },
	@{ Skip = $false; Fails = $true; Status = 'FAILED' },
	@{ Skip = $true; Fails = $false; Status = '' }
)) {
	$SkipMcpLogin = $case.Skip
	$script:loginFails = $case.Fails
	$script:loginRuns = 0
	$results = @()
	. ([scriptblock]::Create($loginBlock.Extent.Text))
	Assert-Equal $script:loginRuns ([int](-not $case.Skip))
	Assert-Equal ($results.Status -join ',') $case.Status
	if (-not $case.Skip) { Assert-Equal $results[0].Name 'MCP sign-ins' }
}
# Execute the AI agent step with a stub, without changing the user profile.
$agentBlock = $ast.EndBlock.Statements | Where-Object {
	$_ -is [System.Management.Automation.Language.TryStatementAst] -and
	$_.Body.Extent.Text.Contains('sync-ai-agents.ps1')
}
Assert-Equal @($agentBlock).Count 1
function Join-Path {
	param($Path, $ChildPath)
	Assert-Equal $ChildPath 'sync-ai-agents.ps1'
	return { if ($script:agentSyncFails) { throw 'Simulated agent sync failure' } }
}
foreach ($fails in @($false, $true)) {
	$script:agentSyncFails = $fails
	$results = @()
	. ([scriptblock]::Create($agentBlock.Extent.Text))
	Assert-Equal $results.Count 1
	Assert-Equal $results[0].Name 'AI agents'
	Assert-Equal $results[0].Succeeded (-not $fails)
}

'All update-a tests passed.'
