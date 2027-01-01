# The link of clone (clone.ps1) for a GitHub link of an organization: the GitHub login of the .gituser of the target
# folder as the user name of the link, or no user name without one, and never the owner, which for an organization is
# no account. A wrapper runs clone.ps1 of a scratch copy of the scripts after the barrier, and an alias replaces the
# question of the name of the main branch (Select-MainBranchName starts fzf): it keeps the branch of origin. The
# scratch settings of git give the links of each case to a bare repository of the test, and any other link to a folder
# that does not exist, so the test never reaches GitHub, and a link with another user name fails.
# Also the answer of the trust dialog of Claude Code in .claude.json of the scratch CLAUDE_CONFIG_DIR: a clone in
# githubBase gets it, and a clone in another folder does not.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'Clone'
$environment = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
# clone renames the tab of Windows Terminal.
Remove-Item -LiteralPath env:WT_SESSION -ErrorAction SilentlyContinue

$wrapper = Join-Path $root 'clone-wrapper.ps1'
$text = @(
	"`$ErrorActionPreference = 'Stop'"
	". '$($testBarrier.Replace("'", "''"))'"
	'function global:Select-TestMainBranchName { param([string]$DetectedBranch) $DetectedBranch }'
	'Set-Alias Select-MainBranchName Select-TestMainBranchName -Scope Global'
	# A pane of Rex: it only records the name that its tab gets.
	'if ($env:CLONE_TEST_NAMES) {'
	'	function global:Get-TestRexProgram { "test-rex" }'
	'	function global:Save-TestRexName { param([string]$Terminal, [string]$Name) [IO.File]::AppendAllText($env:CLONE_TEST_NAMES, "$Name`n") }'
	'	Set-Alias Get-RexProgram Get-TestRexProgram -Scope Global'
	'	Set-Alias Initialize-RexTabName Save-TestRexName -Scope Global'
	'}'
	"& '$((Join-Path $copy 'clone.ps1').Replace("'", "''"))' @args"
	'exit $LASTEXITCODE'
) -join "`n"
[IO.File]::WriteAllText($wrapper, $text)

function ConvertTo-TestFileUrl { param([string]$Path) 'file:///' + $Path.Replace('\', '/') + '/' }
$originsUrl = ConvertTo-TestFileUrl (Join-Path $root 'origins')
$noNetwork = ConvertTo-TestFileUrl (Join-Path $root 'no-network')
git config --file $environment.GitConfig "url.$noNetwork.insteadOf" 'https://'
git config --file $environment.GitConfig --add "url.$noNetwork.insteadOf" 'git@github.com:'
$source = Join-Path $root 'origin-source'
git init -q -b master $source
[IO.File]::WriteAllText((Join-Path $source 'readme.txt'), "clone me`n")
git -C $source add readme.txt
git -C $source commit -q -m 'First'
git init -q --bare -b master (Join-Path $root 'origins\WiseTechGlobal\Clone.Me.git')
git -C $source push -q (Join-Path $root 'origins\WiseTechGlobal\Clone.Me.git') master master:other

# The folder of the clones of the organization has a .gituser with a GitHub login.
$owner = Join-Path $root 'GitHub\WiseTechGlobal'
$null = New-Item -ItemType Directory -Force $owner
[IO.File]::WriteAllText((Join-Path $root 'GitHub\.gituser'), "[github]`n`tuser = TestLogin`n")
$link = 'https://github.com/WiseTechGlobal/Clone.Me'

# The scratch configuration file of Claude: clone writes the answer of the trust dialog into it.
$claudeConfig = Join-Path $environment.Claude '.claude.json'
[IO.File]::WriteAllText($claudeConfig, '{"projects":{}}')

$case = 'A link into the current folder'
git config --file $environment.GitConfig "url.$originsUrl.insteadOf" 'https://TestLogin@github.com/'
Push-Location -LiteralPath $owner
try { $r = Invoke-TestScript $wrapper @($link) } finally { Pop-Location }
$clone = Join-Path $owner 'Clone.Me'
$remotes = @(git -C $clone for-each-ref --format='%(refname)' refs/remotes 2>$null)
Assert-Test "$case`: the login of the .gituser of the folder as the user name of the link" ($r.Code -eq 0 -and (Test-Path -LiteralPath (Join-Path $clone 'readme.txt'))) "$($r.Code) $($r.Text)"
Assert-Test "$case`: only the default branch, and the settings of the .gituser" ((git -C $clone branch --show-current) -eq 'master' -and $remotes -contains 'refs/remotes/origin/master' -and $remotes -notcontains 'refs/remotes/origin/other' -and (git -C $clone config remote.origin.url) -eq "https://TestLogin@github.com/WiseTechGlobal/Clone.Me") ($remotes -join ', ')

$trust = ([Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText($claudeConfig)))['projects'][$clone.Replace('\', '/')]
Assert-Test "$case`: Claude trusts the clone in githubBase without its dialog" ("$(${trust}?['hasTrustDialogAccepted']?.ToJsonString())" -eq 'true') "$([IO.File]::ReadAllText($claudeConfig)) :: $($r.Text)"

[IO.File]::WriteAllText($claudeConfig, '{"projects":{}}')
$case = 'A link into a folder without a .gituser'
git config --file $environment.GitConfig --replace-all "url.$originsUrl.insteadOf" 'https://github.com/'
$plain = Join-Path $root 'plain\Clone.Me'
# From the folder with the .gituser: the target folder counts, not the current one.
Push-Location -LiteralPath $owner
try { $r = Invoke-TestScript $wrapper @($link, '-Directory', $plain) } finally { Pop-Location }
Assert-Test "$case`: no user name in the link" ($r.Code -eq 0 -and (Test-Path -LiteralPath (Join-Path $plain 'readme.txt')) -and (git -C $plain config remote.origin.url) -eq $link) "$($r.Code) $($r.Text)"

Assert-Test "$case`: Claude asks about a clone outside githubBase" ([IO.File]::ReadAllText($claudeConfig) -eq '{"projects":{}}') ([IO.File]::ReadAllText($claudeConfig))

$case = 'The name of a tab of Rex'
$env:CLONE_TEST_NAMES = Join-Path $root 'names.txt'
$r = Invoke-TestScript $wrapper @($link, '-Directory', (Join-Path $root 'plain\Output'))
Assert-Test "$case`: none when another program reads the output" ($r.Code -eq 0 -and -not (Test-Path -LiteralPath $env:CLONE_TEST_NAMES)) "$($r.Code) $($r.Text)"
if ($IsWindows) {
	# In a console of its own, where the output goes to the console.
	$codes = @(foreach ($more in @(, @('Kept', '-KeepTabName')) + @(, @('Named'))) {
		$arguments = @('-NoProfile', '-File', $wrapper, $link, '-Directory', (Join-Path $root "plain\$($more[0])"), '-NonInteractive') + @($more | Select-Object -Skip 1)
		(Start-Process $testPwsh -ArgumentList $arguments -WindowStyle Hidden -Wait -PassThru).ExitCode
	})
	$names = if (Test-Path -LiteralPath $env:CLONE_TEST_NAMES) { [IO.File]::ReadAllText($env:CLONE_TEST_NAMES) }
	Assert-Test "$case`: the repository, and none with -KeepTabName" (($codes -join ' ') -eq '0 0' -and $names -ceq "Clone.Me`n") "$($codes -join ' ') $names"
}
Remove-Item -LiteralPath env:CLONE_TEST_NAMES

Complete-Test
