# Common\ResolveConflicts.ps1 -Stash: the conflicts of the restore of local changes after PullAll moved the branch, and the
# texts of -Tool pump. A fake
# codex.cmd first on PATH runs a script that resolves the conflict or asks the user, as the case tells; a stub
# Common\CodexSession.ps1 gives the ID of a session. A wrapper loads the barrier first and answers the questions.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'StashResolver'
$null = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
$log = Join-Path $root 'codex.log'
$env:FAKE_CODEX_LOG = $log
$env:FAKE_CODEX_TASK = Join-Path $root 'task.md'

[IO.File]::WriteAllText((Join-Path $copy 'Common\CodexSession.ps1'), (@(
	'param([string]$Directory, [string]$Name, [string]$ForkFrom)'
	'[IO.File]::AppendAllText($env:FAKE_CODEX_LOG, "session $Name`n")'
	'''{"id":"session-1"}'''
) -join "`n"))

# The fake codex: the run without the user (exec) and the run for the user (resume) resolve the conflict of a.txt or not,
# as FAKE_CODEX_EXEC and FAKE_CODEX_UI tell. The task file goes to FAKE_CODEX_TASK.
$fakeBin = Join-Path $root 'fakebin'
$null = New-Item -ItemType Directory -Force $fakeBin
[IO.File]::WriteAllText((Join-Path $fakeBin 'fake-codex.ps1'), (@(
	'$mode = if ($args[0] -eq ''exec'') { $env:FAKE_CODEX_EXEC } else { $env:FAKE_CODEX_UI }'
	'[IO.File]::AppendAllText($env:FAKE_CODEX_LOG, "codex $($args[0]) $($args[1]) $($args[2]) $mode`n")'
	'$gitDir = git rev-parse --absolute-git-dir'
	'Copy-Item -LiteralPath (Join-Path $gitDir ''stash-merge\task.md'') -Destination $env:FAKE_CODEX_TASK -ErrorAction SilentlyContinue'
	'if ($mode -eq ''resolve'') {'
	'	[IO.File]::WriteAllText((Join-Path (Get-Location) ''a.txt''), "1`n2-up-and-local`n3`n")'
	'	git add a.txt'
	'}'
	'if ($args[0] -eq ''exec'') {'
	'	$out = $args[[array]::IndexOf($args, ''-o'') + 1]'
	'	$status = if ($mode -eq ''resolve'') { ''resolved'' } else { ''needs_user'' }'
	'	[IO.File]::WriteAllText($out, (ConvertTo-Json @{ status = $status; summary = "fake $status"; question = $null }))'
	'}'
	'exit 0'
) -join "`n"))
# cmd.exe cannot start the pwsh of the Microsoft Store by its path in WindowsApps: it starts it from PATH then.
$codexPwsh = if ($testPwsh -like '*\WindowsApps\*') { 'pwsh' } else { $testPwsh }
[IO.File]::WriteAllText((Join-Path $fakeBin 'codex.cmd'), "@`"$codexPwsh`" -NoProfile -NonInteractive -File `"%~dp0fake-codex.ps1`" %*`r`n@exit /b %ERRORLEVEL%`r`n")
$env:PATH = "$fakeBin;$env:PATH"

$runner = Join-Path $root 'run.ps1'
[IO.File]::WriteAllText($runner, (@(
	"`$ErrorActionPreference = 'Stop'"
	". '$($testBarrier.Replace("'", "''"))'"
	'function global:Read-TestStep { Write-Host "step $env:FAKE_STEP"; $env:FAKE_STEP }'
	'Set-Alias Read-NextStep Read-TestStep -Scope Global'
	'function global:Confirm-TestAction { param([string]$Message, $Color, $Unattended) Write-Host "$Message yes"; $true }'
	'Set-Alias Confirm-Action Confirm-TestAction -Scope Global'
	'function global:Wait-TestKey { }'
	'Set-Alias Wait-AnyKey Wait-TestKey -Scope Global'
	'Set-Location -LiteralPath $args[0]'
	'$tool = if ($args.Count -gt 2) { @(''-Tool'', $args[2]) } else { @() }'
	"& '$((Join-Path $copy 'Common\ResolveConflicts.ps1').Replace("'", "''"))' -Stash `$args[1] @tool"
	'exit $LASTEXITCODE'
) -join "`n"))

function Invoke-Resolver {
	param([string]$Repository, [string]$Stash, [string]$Exec = 'needs_user', [string]$UI = 'none', [string]$Step = 'Leave', [string]$Tool)
	$env:FAKE_CODEX_EXEC = $Exec
	$env:FAKE_CODEX_UI = $UI
	$env:FAKE_STEP = $Step
	Remove-Item -LiteralPath $log, $env:FAKE_CODEX_TASK -ErrorAction SilentlyContinue
	$result = Invoke-TestScript $runner (@($Repository, $Stash) + @(if ($Tool) { $Tool }))
	$result | Add-Member -NotePropertyName Log -NotePropertyValue $(if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log -Raw } else { '' })
	$result
}
function Get-Text { param([string]$Path) ([IO.File]::ReadAllText($Path)).Replace("`r`n", "`n") }

# A repository whose restore stopped as PullAll leaves it: a staged change of b.txt and a change of a.txt in the stash,
# the branch moved to a commit that changes the same line of a.txt, and git stash apply with the conflict of a.txt.
function New-StashConflict {
	param([string]$Name)
	$path = Join-Path $root $Name
	$null = New-Item -ItemType Directory -Force $path
	$null = Invoke-TestGit -C $path init -q -b master
	Set-TestRepositoryConfig $path
	[IO.File]::WriteAllText((Join-Path $path 'a.txt'), "1`n2`n3`n")
	[IO.File]::WriteAllText((Join-Path $path 'b.txt'), "b`n")
	$null = Invoke-TestGit -C $path add -A
	$null = Invoke-TestGit -C $path commit -q -m base
	$old = "$(git -C $path rev-parse HEAD)"
	[IO.File]::WriteAllText((Join-Path $path 'b.txt'), "b-staged`n")
	$null = Invoke-TestGit -C $path add b.txt
	[IO.File]::WriteAllText((Join-Path $path 'a.txt'), "1`n2-local`n3`n")
	$null = Invoke-TestGit -C $path stash push -q
	$stash = "$(git -C $path rev-parse refs/stash)"
	[IO.File]::WriteAllText((Join-Path $path 'a.txt'), "1`n2-up`n3`n")
	$null = Invoke-TestGit -C $path commit -q -am update
	$new = "$(git -C $path rev-parse HEAD)"
	$null = git -C $path stash apply --index $stash 2>&1
	if (-not @(git -C $path diff --name-only --diff-filter=U)) { $null = git -C $path stash apply $stash 2>&1 }
	if (@(git -C $path diff --name-only --diff-filter=U) -notcontains 'a.txt') { throw "test: no conflict in $path" }
	[pscustomobject]@{ Path = $path; Old = $old; New = $new; Stash = $stash }
}

$case = 'Codex resolves the conflict without the user'
$repo = New-StashConflict 'resolved'
$r = Invoke-Resolver $repo.Path $repo.Stash -Exec resolve
$task = if (Test-Path -LiteralPath $env:FAKE_CODEX_TASK) { Get-Text $env:FAKE_CODEX_TASK } else { '' }
Assert-Test "$case`: exit 0, the changes are back and not staged, and the stash entry and the state folder go" ($r.Code -eq 0 -and (Get-Text (Join-Path $repo.Path 'a.txt')) -eq "1`n2-up-and-local`n3`n" -and (Get-Text (Join-Path $repo.Path 'b.txt')) -eq "b-staged`n" -and -not @(git -C $repo.Path diff --cached --name-only) -and -not @(git -C $repo.Path stash list) -and "$(git -C $repo.Path rev-parse HEAD)" -eq $repo.New -and -not (Test-Path -LiteralPath (Join-Path $repo.Path '.git\stash-merge'))) "exit $($r.Code) :: $($r.Text)"
Assert-Test "$case`: one named session, and one run of codex exec in it" ($r.Log -match '(?m)^session Restore local changes on master$' -and $r.Log -match '(?m)^codex exec resume session-1 resolve$' -and $r.Log -notmatch '(?m)^codex resume') $r.Log
Assert-Test "$case`: the task of the stash, without the placeholders" ($task -match [regex]::Escape($repo.Stash) -and $task -match "была на $($repo.Old), теперь на $($repo.New)" -and $task -match '`a\.txt` \(both modified\)' -and -not (Test-TestPlaceholders $task) -and $task.Contains('PullAll обновил ветку `master` перемоткой вперёд') -and $task.Contains('это делает PullAll')) $task

$case = 'the user undoes the update'
$repo = New-StashConflict 'undo'
$r = Invoke-Resolver $repo.Path $repo.Stash -Step Abort
Assert-Test "$case`: exit 1, the branch is back, and the changes are back with the staged state" ($r.Code -eq 1 -and "$(git -C $repo.Path rev-parse HEAD)" -eq $repo.Old -and (Get-Text (Join-Path $repo.Path 'a.txt')) -eq "1`n2-local`n3`n" -and (@(git -C $repo.Path diff --cached --name-only) -join ',') -eq 'b.txt' -and -not @(git -C $repo.Path stash list) -and -not (Test-Path -LiteralPath (Join-Path $repo.Path '.git\stash-merge'))) "exit $($r.Code) :: $($r.Text)"
Assert-Test "$case`: Codex asked, then the user had the session" ($r.Log -match '(?m)^codex exec resume session-1 needs_user$' -and $r.Log -match '(?m)^codex resume session-1 .* none$' -and $r.Text -match 'fake needs_user') "$($r.Log) :: $($r.Text)"

$case = 'the user leaves the conflicts'
$repo = New-StashConflict 'leave'
$r = Invoke-Resolver $repo.Path $repo.Stash -Step Leave
$record = Get-Content -LiteralPath (Join-Path $repo.Path '.git\stash-merge\session.json') -Raw | ConvertFrom-Json
Assert-Test "$case`: exit 3, the conflict and the stash entry stay, and the record has the stash" ($r.Code -eq 3 -and @(git -C $repo.Path diff --name-only --diff-filter=U) -contains 'a.txt' -and @(git -C $repo.Path stash list).Count -eq 1 -and $record.stash -eq $repo.Stash -and $record.session -eq 'session-1' -and $r.Text -match 'run PullAll again') "exit $($r.Code) :: $($r.Text)"
$r = Invoke-Resolver $repo.Path $repo.Stash -UI resolve
Assert-Test "$case`: the next run opens the session for the user and finishes the restore" ($r.Code -eq 0 -and $r.Log -match '(?m)^codex resume session-1 .* resolve$' -and $r.Log -notmatch 'exec|session Restore' -and (Get-Text (Join-Path $repo.Path 'a.txt')) -eq "1`n2-up-and-local`n3`n" -and -not @(git -C $repo.Path diff --cached --name-only) -and -not @(git -C $repo.Path stash list)) "exit $($r.Code) :: $($r.Log) :: $($r.Text)"

$case = 'the restore of pump'
$repo = New-StashConflict 'pump'
$r = Invoke-Resolver $repo.Path $repo.Stash -Step Leave -Tool pump
$task = if (Test-Path -LiteralPath $env:FAKE_CODEX_TASK) { Get-Text $env:FAKE_CODEX_TASK } else { '' }
Assert-Test "$case`: the task and the texts name pump, not PullAll" ($r.Code -eq 3 -and $r.Text -match 'run pump again' -and $r.Text -notmatch 'PullAll' -and $task.Contains('pump слил в ветку `master` её базовую ветку') -and $task.Contains('это делает pump') -and -not $task.Contains('PullAll') -and -not (Test-TestPlaceholders $task)) "exit $($r.Code) :: $($r.Text) :: $task"

$case = 'a commit that is not there'
$repo = New-StashConflict 'missing'
$r = Invoke-Resolver $repo.Path '0123456789abcdef0123456789abcdef01234567'
Assert-Test "$case`: exit 3 without a run of Codex, and the conflict stays" ($r.Code -eq 3 -and $r.Text -match 'no such stash commit' -and -not $r.Log -and @(git -C $repo.Path stash list).Count -eq 1) "exit $($r.Code) :: $($r.Text)"

Complete-Test
