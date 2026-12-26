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
foreach ($name in @('tools', 'failureRegex')) {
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

# Execute the actual plugin loop with a stub, without installing anything.
$pluginLoop = $ast.EndBlock.Statements | Where-Object {
	$_ -is [System.Management.Automation.Language.ForEachStatementAst] -and $_.Variable.VariablePath.UserPath -eq 'plugin'
}
Assert-Equal @($pluginLoop).Count 1
function Invoke-UpdateUntilSuccess {
	param($Command, $Arguments, $Name, [switch]$NoVersion)
	Assert-Equal $Command 'npx'
	Assert-Equal $NoVersion.IsPresent $true
	Assert-Equal ($Arguments -join ' ') "--yes allagents plugin install $Name --scope user --yes"
	[pscustomobject]@{ Name = $Name; Succeeded = $true }
}
$results = @()
. ([scriptblock]::Create($pluginLoop.Extent.Text))
Assert-Equal ($results.Name -join ',') 'ediprod@wtg-ai-prompts,wtgkb@wtg-ai-prompts,cargowise@wtg-ai-prompts'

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
