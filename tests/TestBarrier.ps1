# The barrier of a wrapper script of a test: each wrapper dot-sources this file first, before its own stubs. It defines
# global functions and aliases that stop a script under test with an error before it reaches ediProd, GitHub, an agent,
# or an editor, also in a case that a test did not plan. A wrapper then replaces what its test needs: a later Set-Alias
# of the same name wins. The scripts that a command starts as child processes, such as GetContext.ps1, do not get these
# aliases: Copy-TestScripts replaces them in a copy of all scripts.
#
# -WhatIf:$false: in a script with SupportsShouldProcess that runs with -WhatIf, Set-Item and Set-Alias would only tell
# what they would do, and the barrier would not be there. Each stop writes its name into the file of
# SCRIPTS_TEST_BARRIER_LOG (Set-TestEnvironment) first: a script can catch the error and go on, and Complete-Test then
# fails the test.

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1

# Programs: a function comes before a program of the same name. The commands check that claude and codex are on PATH by
# the type of the command (Application or ExternalScript), so these functions do not hide them from that check.
foreach ($program in 'gh', 'edi', 'claude', 'codex', 'agy', 'micro', 'nano') {
	Set-Item "function:global:$program" ([scriptblock]::Create("if (`$env:SCRIPTS_TEST_BARRIER_LOG) { [IO.File]::AppendAllText(`$env:SCRIPTS_TEST_BARRIER_LOG, 'program $program`n') }; throw 'test: the program $program must not run in a test.'")) -WhatIf:$false -Confirm:$false
}

# The functions through which the scripts reach ediProd, GitHub, the sign-in, a clone from GitHub, the dispatcher and the
# checks of an important work of Impl (codex exec, and a Codex session of Common\ImplCheck.ps1), the files of the user in
# LOCALAPPDATA, such as the list of the repositories of GitHub, and the programs agy and codex app-server
# (Common\AgentQuota.ps1: the runs of Gemini and the quotas), and the browser, the clipboard, and in WSL PowerShell of Windows
# (Common\Platform.ps1). Find-Program and Find-AgyProgram find a program by its
# path, so these aliases are necessary too.
foreach ($name in 'Open-GlowSession', 'Open-PaveTaskSession', 'Invoke-EdiLoginProcess', 'Invoke-EdiCli', 'Invoke-EdiCliChecked', 'Invoke-GitHubApi', 'Get-GitHubPullRequestInfo', 'Get-GitHubLogin', 'Get-BranchPullRequest', 'Invoke-InvestigationClone', 'Invoke-WorkDispatcher', 'Invoke-DispatcherCodex', 'Invoke-CheckCodex', 'New-CheckSession', 'Get-WorkCatalog', 'Get-GitHubRepositories', 'Invoke-AgyProcess', 'Invoke-CodexRateLimitsRead', 'Get-WindowsPwsh', 'Open-UserItem', 'Set-UserClipboard', 'Get-UserClipboard') {
	$stop = "Stop-TestCall$($name -replace '-')"
	Set-Item "function:global:$stop" ([scriptblock]::Create("if (`$env:SCRIPTS_TEST_BARRIER_LOG) { [IO.File]::AppendAllText(`$env:SCRIPTS_TEST_BARRIER_LOG, '$name`n') }; throw 'test: $name must not run in a test: give it a stub.'")) -WhatIf:$false -Confirm:$false
	Set-Alias -Name $name -Value $stop -Scope Global -WhatIf:$false -Confirm:$false
}
