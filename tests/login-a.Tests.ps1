# login-a: the lookup of the mcp-elastic Python, of the Kibana host, of the mcp-remote options, and of EdiLogin, and the
# sequence of the sign-ins with their failures. Stubs replace each sign-in: the test opens no browser.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'AiClientTestHelpers.ps1')
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile(
	(Join-Path $PSScriptRoot '../login-a.ps1'), [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors -join "`n") }
# Load functions only: never run real sign-ins from this test.
foreach ($fn in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
	. ([scriptblock]::Create($fn.Extent.Text))
}
$body = ($ast.EndBlock.Statements | Where-Object {
	$_ -isnot [System.Management.Automation.Language.FunctionDefinitionAst]
} | ForEach-Object { $_.Extent.Text }) -join "`n"

# Resolve the mcp-elastic Python from a fake uv tool directory.
$toolRoot = Join-Path ([IO.Path]::GetTempPath()) ('login-a-test-{0}' -f [guid]::NewGuid().ToString('N'))
function Resolve-NativeCommand {
	param($Command)
	Assert-Equal $Command 'uv'
	return { $global:LASTEXITCODE = $script:uvExit; $toolRoot }
}
function Assert-ElasticPythonFails($Message) {
	try { $null = Resolve-McpElasticPython }
	catch {
		if ($_.Exception.Message -notlike "*$Message*") { throw }
		return
	}
	throw 'Expected Resolve-McpElasticPython to fail.'
}
try {
	$script:uvExit = 1
	Assert-ElasticPythonFails 'Cannot find the uv tool directory'
	$script:uvExit = 0
	Assert-ElasticPythonFails 'not installed as a uv tool'
	$elasticPython = Join-Path $toolRoot 'mcp-elastic\Scripts\python.exe'
	$null = New-Item -ItemType File -Path $elasticPython -Force
	Assert-Equal (Resolve-McpElasticPython) $elasticPython

	# Sign in to the Kibana host of the Copilot registration.
	$copilotConfig = Join-Path $toolRoot 'mcp-config.json'
	foreach ($case in @(
		@('{"mcpServers":{"mcp-elastic":{"args":["--kibana-url","https://kibana.test","--kibana-space","s"]}}}', 'https://kibana.test'),
		@('{"mcpServers":{"mcp-elastic":{"args":["--kibana-space","s","--kibana-url=https://kibana.eq"]}}}', 'https://kibana.eq'),
		@('{"mcpServers":{"mcp-elastic":{"args":["--kibana-url","https://first","--kibana-url=https://last"]}}}', 'https://last'),
		@('{"mcpServers":{"mcp-elastic":{"args":["--kibana-url=https://first","--kibana-url","https://last"]}}}', 'https://last'),
		@('{"mcpServers":{"mcp-elastic":{"args":["--kibana-space","s","--kibana-url"]}}}', $null),
		@('{"mcpServers":{"other":{}}}', $null),
		@('{}', $null)
	)) {
		[IO.File]::WriteAllText($copilotConfig, $case[0])
		if ($case[1]) {
			Assert-Equal (Get-McpElasticKibanaUrl $copilotConfig) $case[1]
			continue
		}
		try {
			$null = Get-McpElasticKibanaUrl $copilotConfig
			throw 'Expected a missing Kibana URL error.'
		}
		catch { if ($_.Exception.Message -notlike '*no --kibana-url value*') { throw } }
	}

	# Without a path, read the current user's Copilot registration.
	$savedProfile = $env:USERPROFILE
	try {
		$env:USERPROFILE = $toolRoot
		$null = New-Item -ItemType Directory -Force (Join-Path $toolRoot '.copilot')
		[IO.File]::WriteAllText((Join-Path $toolRoot '.copilot\mcp-config.json'), '{"mcpServers":{"mcp-elastic":{"args":["--kibana-url","https://kibana.default"]}}}')
		Assert-Equal (Get-McpElasticKibanaUrl) 'https://kibana.default'
	}
	finally { $env:USERPROFILE = $savedProfile }

	# Sign in with the mcp-remote options of the agy registration, which sync-ai-mcp.ps1 writes.
	$null = & (Join-Path $PSScriptRoot '../sync-ai-mcp.ps1') -UserDirectory $toolRoot
	$agyConfig = Join-Path $toolRoot '.gemini\config\mcp_config.json'
	Assert-Equal ((Get-McpRemoteSignInArgumentList 'ediprod' $agyConfig) -join '|') ('-y|-p|mcp-remote|mcp-remote-client|https://ediprod.mcp.wtg.zone|--http|--enable-proxy|' +
		'--static-oauth-client-metadata|{"client_uri":"http://localhost"}|--auth-timeout|120')
	Assert-Equal (Get-McpRemoteSignInArgumentList 'wtgkb' $agyConfig)[4] 'https://knowledge.mcp.wtg.zone'
	foreach ($json in @(
		'{"mcpServers":{"ediprod":{"serverUrl":"https://ediprod.mcp.wtg.zone"}}}',
		'{"mcpServers":{"ediprod":{"command":"cmd","args":["/c","npx","-y","mcp-remote"]}}}',
		'{"mcpServers":{"other":{}}}',
		'{}'
	)) {
		[IO.File]::WriteAllText($agyConfig, $json)
		try {
			$null = Get-McpRemoteSignInArgumentList 'ediprod' $agyConfig
			throw 'Expected a missing mcp-remote error.'
		}
		catch { if ($_.Exception.Message -notlike '*does not start mcp-remote*') { throw } }
	}

	# Find EdiLogin.ps1 on PATH, as the shell finds the EdiLogin command of the Scripts repository.
	$savedPath = $env:PATH
	try {
		$env:PATH = $toolRoot
		try {
			$null = Resolve-EdiLoginScript
			throw 'Expected a missing EdiLogin error.'
		}
		catch { if ($_.Exception.Message -notlike '*EdiLogin.ps1 is not on PATH*') { throw } }
		$ediLoginScript = Join-Path $toolRoot 'EdiLogin.ps1'
		[IO.File]::WriteAllText($ediLoginScript, 'exit 0')
		Assert-Equal (Resolve-EdiLoginScript) $ediLoginScript
	}
	finally { $env:PATH = $savedPath }
}
finally { Remove-Item -LiteralPath $toolRoot -Recurse -Force -ErrorAction SilentlyContinue }

# Run the script body with stubs, without opening a browser or changing credentials.
$signInCalls = @($ast.FindAll({
	param($n)
	$n -is [System.Management.Automation.Language.CommandAst] -and $n.CommandElements[0].Extent.Text -eq '$commandPath'
}, $true))
Assert-Equal $signInCalls.Count 2
# The Claude and Codex sign-ins come first. Only the mcp-remote client gets closed input and captured output.
Assert-OutputNotCaptured $signInCalls[0]
Assert-Equal $signInCalls[1].Parent.PipelineElements[0].Extent.Text '$null'
$script:loginStub = {
	$script:loginCalls.Add("$script:loginClient $($args -join ' ')")
	$script:loginArguments[$script:loginClient] = $args
	if ($script:loginClient -eq 'codex' -and $script:loginFailure -eq 'launcher') {
		Write-Error 'Simulated npm launcher error'
		return
	}
	$global:LASTEXITCODE = if (
		($script:loginClient -eq 'codex' -and $script:loginFailure -eq 'exit-code') -or
		($script:loginClient -eq 'codex' -and $args[-1] -eq 'wtgkb' -and $script:loginFailure -eq 'codex-wtgkb-exit-code') -or
		($script:loginClient -eq 'claude' -and $args[-1] -eq 'wtgkb' -and $script:loginFailure -eq 'wtgkb-exit-code') -or
		($script:loginClient -eq 'npx' -and $args[-1] -eq 'https://ediprod.test' -and $script:loginFailure -eq 'mcp-remote-exit-code') -or
		($script:loginClient -eq 'pwsh' -and $script:loginFailure -eq 'edilogin-exit-code')
	) { 7 } else { 0 }
	'Login command output'
	if ($script:loginClient -eq 'npx' -and -not ($args[-1] -eq 'https://wtgkb.test' -and $script:loginFailure -eq 'mcp-remote-no-connection')) {
		'[1] Connected successfully!'
	}
}
function Resolve-NativeCommand {
	param($Command)
	$script:loginClient = $Command
	if ($Command -eq 'codex' -and $script:loginFailure -eq 'missing') { throw 'Command not found: codex' }
	return $script:loginStub
}
function Resolve-McpElasticPython {
	$script:loginClient = 'mcp-elastic'
	if ($script:loginFailure -eq 'elastic-missing') { throw 'mcp-elastic is not installed as a uv tool' }
	return $script:loginStub
}
function Get-McpElasticKibanaUrl {
	if ($script:loginFailure -eq 'elastic-url') { throw 'The mcp-elastic registration has no --kibana-url value' }
	return 'https://kibana.example'
}
function Get-McpRemoteSignInArgumentList {
	param($Server)
	if ($script:loginFailure -eq 'agy-config') { throw "The agy $Server registration does not start mcp-remote" }
	return @('-y', '-p', 'mcp-remote', 'mcp-remote-client', "https://$Server.test")
}
function Resolve-EdiLoginScript {
	if ($script:loginFailure -eq 'edilogin-missing') { throw 'EdiLogin.ps1 is not on PATH.' }
	return 'C:\Scripts\EdiLogin.ps1'
}
function Start-Transcript { throw 'OAuth output must not be recorded in a transcript.' }
$script:loginCalls = [Collections.Generic.List[string]]::new()
$script:loginArguments = @{}

# A failed sign-in must not skip the others or retry OAuth, but the script must fail at the end.
foreach ($case in @(
	@{ Failure = 'none'; Succeeded = 'True,True,True,True,True,True,True,True' },
	@{ Failure = 'exit-code'; Succeeded = 'False,False,True,True,True,True,True,True' },
	@{ Failure = 'codex-wtgkb-exit-code'; Succeeded = 'True,False,True,True,True,True,True,True' },
	@{ Failure = 'launcher'; Succeeded = 'False,False,True,True,True,True,True,True' },
	@{ Failure = 'missing'; Succeeded = 'False,False,True,True,True,True,True,True' },
	@{ Failure = 'wtgkb-exit-code'; Succeeded = 'True,True,True,False,True,True,True,True' },
	@{ Failure = 'mcp-remote-exit-code'; Succeeded = 'True,True,True,True,False,True,True,True' },
	@{ Failure = 'mcp-remote-no-connection'; Succeeded = 'True,True,True,True,True,False,True,True' },
	@{ Failure = 'agy-config'; Succeeded = 'True,True,True,True,False,False,True,True' },
	@{ Failure = 'elastic-missing'; Succeeded = 'True,True,True,True,True,True,False,True' },
	@{ Failure = 'elastic-url'; Succeeded = 'True,True,True,True,True,True,False,True' },
	@{ Failure = 'edilogin-exit-code'; Succeeded = 'True,True,True,True,True,True,True,False' },
	@{ Failure = 'edilogin-missing'; Succeeded = 'True,True,True,True,True,True,True,False' }
)) {
	$script:loginFailure = $case.Failure
	$script:loginCalls.Clear()
	$script:loginArguments.Clear()
	$thrown = $null
	try { $null = . ([scriptblock]::Create($body)) }
	catch { $thrown = $_.Exception.Message }
	finally {
		# Each sign-in restores the script's own error policy.
		$policyAfter = $ErrorActionPreference
		$ErrorActionPreference = 'Stop'
	}
	Assert-Equal $policyAfter 'Continue'
	Assert-Equal ($results.Name -join ',') ('codex MCP login (ediprod),codex MCP login (wtgkb),claude MCP login (ediprod),claude MCP login (wtgkb),' +
		'mcp-remote sign-in (ediprod),mcp-remote sign-in (wtgkb),mcp-elastic SSO login,edi CLI sign-in (EdiLogin)')
	Assert-Equal ($results.Succeeded -join ',') $case.Succeeded
	if ($case.Failure -eq 'none') { Assert-Equal $thrown $null }
	elseif ($thrown -notlike '*Some sign-ins failed*') { throw "Expected the final failure, got '$thrown'" }
	Assert-Equal ($script:loginCalls -contains 'claude mcp login ediprod') $true
	Assert-Equal ($script:loginCalls -contains 'claude mcp login wtgkb') $true
	if ($case.Failure -eq 'none') {
		Assert-Equal $script:loginCalls.Count 8
		Assert-Equal $script:loginCalls[0] 'codex mcp login ediprod'
		Assert-Equal $script:loginCalls[1] 'codex mcp login wtgkb'
		Assert-Equal $script:loginCalls[2] 'claude mcp login ediprod'
		Assert-Equal $script:loginCalls[3] 'claude mcp login wtgkb'
		Assert-Equal $script:loginCalls[4] 'npx -y -p mcp-remote mcp-remote-client https://ediprod.test'
		Assert-Equal $script:loginCalls[5] 'npx -y -p mcp-remote mcp-remote-client https://wtgkb.test'
		Assert-Equal $script:loginCalls[6].StartsWith('mcp-elastic ') $true
		# Isolated mode keeps modules in the current directory from replacing the sign-in modules.
		Assert-Equal ($script:loginArguments['mcp-elastic'] -join '|') "-I|-c|$elasticSignIn|https://kibana.example"
		# EdiLogin runs in a new pwsh process, without the profile of the user.
		Assert-Equal ($script:loginArguments['pwsh'] -join '|') '-NoProfile|-File|C:\Scripts\EdiLogin.ps1'
	}
	# A failed or missing EdiLogin does not stop the MCP sign-ins before it.
	if ($case.Failure -like 'edilogin-*') { Assert-Equal $script:loginCalls.Count $(if ($case.Failure -eq 'edilogin-missing') { 7 } else { 8 }) }
}

Assert-Equal $elasticSignIn.Contains('asyncio.run(server.authenticate_browser(sys.argv[1]))') $true
# Check the sign-in code and that call against the installed tool, without running the sign-in.
$uvTool = Get-Command uv -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
$toolPython = if ($uvTool) { Join-Path ([string](& $uvTool.Source tool dir)) 'mcp-elastic\Scripts\python.exe' }
if ($toolPython -and (Test-Path -LiteralPath $toolPython)) {
	& $toolPython -I -c 'import ast, sys; ast.parse(sys.argv[1])' $elasticSignIn
	Assert-Equal $LASTEXITCODE 0
	& $toolPython -I -c 'import inspect; from elastic_proxy import server; f = server.authenticate_browser; assert inspect.iscoroutinefunction(f); inspect.signature(f).bind(''https://kibana.example'')'
	Assert-Equal $LASTEXITCODE 0
}
else { Write-Host 'Skipped the mcp-elastic sign-in checks: the uv tool is not installed.' }

'All login-a tests passed.'
