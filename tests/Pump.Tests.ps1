# pump.ps1: the uncommitted changes in the way of its merge. Changes of other files (no question), the cause and the
# options, V and S (stash, merge, and put back), D (a stash entry of only these files), C and Esc (nothing changes),
# -Force and a run without a console (the cause, exit code 1), staged changes before a merge and before a fast-forward,
# conflicts of the restore that the resolver of Codex resolves, undoes, or leaves, a run after conflicts that stay, a
# branch that got other commits since the stash, conflicts of the merge with stashed changes (committed, aborted, and
# left in progress, with the run after it), a merge without a common change (git tells the failure, and the changes
# come back), and a mark of another branch.
# A scratch copy of the scripts, and a clone of a local bare origin for each case. The copy has a stub
# Common\ResolveConflicts.ps1, which records its arguments and resolves, aborts, or leaves as the variables
# PUMP_TEST_MERGE and PUMP_TEST_STASH tell. A wrapper loads the barrier and replaces the parts that a person does: the
# check of the console, the keys of the question (PUMP_TEST_KEYS), Confirm-Action, and Wait-AnyKey.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'Pump'
$environment = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
$env:PUMP_TEST_LOG = Join-Path $root 'log.txt'

$resolverStub = @'
param([string]$Target, [string]$Stash, [string]$Tool)
Add-Content -LiteralPath $env:PUMP_TEST_LOG -Value "Resolver target=[$Target] stash=[$Stash] tool=[$Tool]" -Encoding utf8
$ErrorActionPreference = 'Continue'
function Remove-Entry {
	$entry = @(git stash list --format='%gd %H' | Where-Object { "$_".EndsWith($Stash) } | ForEach-Object { "$_".Split(' ')[0] }) | Select-Object -First 1
	if ($entry) { git stash drop --quiet $entry }
}
if ($Stash) {
	if ($env:PUMP_TEST_STASH -eq 'resolve') {
		# The version of the stash commit wins.
		foreach ($file in @(git diff --name-only --diff-filter=U)) { git checkout --theirs -- $file 2>$null; git add -- $file }
		git reset --quiet
		Remove-Entry
		exit 0
	}
	if ($env:PUMP_TEST_STASH -eq 'undo') {
		git reset --hard --quiet "$Stash^1"
		git stash apply --quiet --index $Stash
		Remove-Entry
		exit 1
	}
	exit 3
}
if ($env:PUMP_TEST_MERGE -eq 'commit') {
	foreach ($file in @(git diff --name-only --diff-filter=U)) { git checkout --theirs -- $file 2>$null; git add -- $file }
	git commit --quiet --no-edit
	exit 0
}
if ($env:PUMP_TEST_MERGE -eq 'abort') {
	git merge --abort
	exit 1
}
exit 3
'@
[IO.File]::WriteAllText((Join-Path $copy 'Common\ResolveConflicts.ps1'), $resolverStub)

$wrapper = Join-Path $root 'wrapper.ps1'
$stubs = @'
$ErrorActionPreference = 'Stop'
function global:Test-TestConsole { $env:PUMP_TEST_CONSOLE -eq '1' }
# The keys of PUMP_TEST_KEYS, one for each question, in their order.
function global:Read-TestKey {
	param([string]$Prompt, [string[]]$Keys)
	$all = @("$env:PUMP_TEST_KEYS" -split ',' | Where-Object { $_ })
	$countFile = "$env:PUMP_TEST_LOG.keys"
	$index = [int]$(if (Test-Path -LiteralPath $countFile) { [IO.File]::ReadAllText($countFile) } else { 0 })
	[IO.File]::WriteAllText($countFile, "$($index + 1)")
	if ($index -ge $all.Count) { throw "test: no key for the question: $Prompt" }
	$key = $all[$index]
	if ($key -notin $Keys) { throw "test: $key is not a key of the question: $($Keys -join ', ')" }
	Write-Host "$Prompt $key"
	Add-Content -LiteralPath $env:PUMP_TEST_LOG -Value "Key $key" -Encoding utf8
	$key
}
function global:Confirm-TestAction { param([string]$Message, $Color, $Unattended) Write-Host "$Message yes"; $true }
function global:Wait-TestKey { Add-Content -LiteralPath $env:PUMP_TEST_LOG -Value 'Wait' -Encoding utf8 }
Set-Alias Test-PumpConsole Test-TestConsole -Scope Global
Set-Alias Read-KeyChoice Read-TestKey -Scope Global
Set-Alias Confirm-Action Confirm-TestAction -Scope Global
Set-Alias Wait-AnyKey Wait-TestKey -Scope Global
'@
Set-Content -LiteralPath $wrapper -Encoding utf8 -Value (@(". '$($testBarrier.Replace("'", "''"))'", $stubs, "& (Join-Path `$PSScriptRoot 'scripts\pump.ps1') @args", 'exit $LASTEXITCODE') -join "`n")

function Set-File { param([string]$Path, [string]$Name, [string]$Text) [IO.File]::WriteAllText((Join-Path $Path $Name), $Text) }
function Get-Text { param([string]$Path, [string]$Name) ([IO.File]::ReadAllText((Join-Path $Path $Name))).Replace("`r`n", "`n") }
function Get-Commit { param([string]$Path, [string]$Ref = 'HEAD') "$(git -C $Path rev-parse $Ref)".Trim() }
function Get-Stashes { param([string]$Path) @(git -C $Path stash list --format='%gs') }
function Get-Mark { param([string]$Path) $file = Join-Path $Path '.git\pump-stash.json'; if (Test-Path -LiteralPath $file) { Get-Content -LiteralPath $file -Raw | ConvertFrom-Json } }
function Get-Status { param([string]$Path) @(git -C $Path status --porcelain) -join ' | ' }
# Whether the branch has the commit of origin/master.
function Test-Merged { param([object]$Case) git -C $Case.Path merge-base --is-ancestor $Case.Master HEAD 2>$null; $LASTEXITCODE -eq 0 }

# A clone on the branch feature, with a commit of its own unless FastForward, and an origin whose master has a new
# commit that changes line 1 of a.txt. MergeConflict: the branch and master change line 1 of c.txt too.
$caseNumber = 0
function New-Case {
	param([switch]$FastForward, [switch]$MergeConflict)
	$script:caseNumber++
	$base = Join-Path $root "case$($script:caseNumber)"
	$seed = Join-Path $base 'seed'
	$null = New-Item -ItemType Directory -Force $seed
	$null = Invoke-TestGit -C $seed init -q -b master
	Set-TestRepositoryConfig $seed
	Set-File $seed 'a.txt' "1`n2`n3`n4`n5`n"
	Set-File $seed 'b.txt' "b`n"
	Set-File $seed 'c.txt' "c1`nc2`nc3`n"
	$null = Invoke-TestGit -C $seed add -A
	$null = Invoke-TestGit -C $seed commit -q -m base
	$origin = Join-Path $base 'origin.git'
	$null = Invoke-TestGit clone -q --bare $seed $origin
	$work = Join-Path $base 'work'
	$null = Invoke-TestGit clone -q $origin $work
	Set-TestRepositoryConfig $work
	$null = Invoke-TestGit -C $work checkout -q -b feature
	if (-not $FastForward) {
		Set-File $work 'own.txt' "own`n"
		if ($MergeConflict) { Set-File $work 'c.txt' "c1-feature`nc2`nc3`n" }
		$null = Invoke-TestGit -C $work add -A
		$null = Invoke-TestGit -C $work commit -q -m 'own commit'
	}
	Set-File $seed 'a.txt' "1-master`n2`n3`n4`n5`n"
	if ($MergeConflict) { Set-File $seed 'c.txt' "c1-master`nc2`nc3`n" }
	$null = Invoke-TestGit -C $seed commit -q -am 'master changes a.txt'
	$null = Invoke-TestGit -C $seed push -q $origin master
	[pscustomobject]@{ Path = $work; Head = (Get-Commit $work); Master = (Get-Commit $seed) }
}

# Runs pump in the clone. Returns the exit code, the output, and the log of the stubs.
function Invoke-Pump {
	param([object]$Case, [string]$Keys = '', [string[]]$Arguments = @(), [switch]$NoConsole, [string]$Merge = '', [string]$Stash = '')
	Remove-Item -LiteralPath $env:PUMP_TEST_LOG, "$env:PUMP_TEST_LOG.keys" -ErrorAction SilentlyContinue
	$env:PUMP_TEST_KEYS = $Keys
	$env:PUMP_TEST_CONSOLE = if ($NoConsole) { '0' } else { '1' }
	$env:PUMP_TEST_MERGE = $Merge
	$env:PUMP_TEST_STASH = $Stash
	$run = Invoke-TestScript $wrapper (@('-WorkDir', $Case.Path) + $Arguments)
	$log = @(if (Test-Path -LiteralPath $env:PUMP_TEST_LOG) { [IO.File]::ReadAllLines($env:PUMP_TEST_LOG) })
	[pscustomobject]@{ Code = $run.Code; Text = $run.Text; Log = $log; Keys = @($log | Where-Object { $_.StartsWith('Key ') }); Resolver = @($log | Where-Object { $_.StartsWith('Resolver ') }) }
}
$local = "1`n2`n3`n4`n5-local`n"
$merged = "1-master`n2`n3`n4`n5-local`n"
$conflicting = "1-local`n2`n3`n4`n5`n"

# ---- Changes of other files ----

$case = New-Case
Set-File $case.Path 'b.txt' "b-local`n"
$r = Invoke-Pump $case
Assert-Test 'other file: pump merges without a question, and the change stays' (
	$r.Code -eq 0 -and (Test-Merged $case) -and -not $r.Keys.Count -and (Get-Text $case.Path 'b.txt') -eq "b-local`n" -and -not (Get-Stashes $case.Path).Count -and
	$r.Text.Contains("== Merging 'origin/master' into 'feature' ==") -and $r.Text.Contains('Merge completed successfully.') -and -not $r.Text.Contains('in the way')) "$($r.Code) :: $($r.Text)"

# ---- The cause and the options; V and S ----

$case = New-Case
Set-File $case.Path 'a.txt' $local
Set-File $case.Path 'b.txt' "b-local`n"
$r = Invoke-Pump $case -Keys 'V,S'
Assert-Test 'S: pump tells the cause and the file, and gives the options' (
	$r.Text.Contains("pump cannot merge 'origin/master' into 'feature' now: uncommitted changes are in the way.") -and
	$r.Text.Contains('The merge changes this file, and the checkout has uncommitted changes of it:') -and $r.Text -match '(?m)^  a\.txt\s*$' -and -not ($r.Text -match '(?m)^  b\.txt\s*$') -and
	$r.Text.Contains('[S] Stash all uncommitted changes, merge, and put them back') -and $r.Text.Contains('[D] Drop the changes of this file: they go to a stash entry, and the merge runs without them') -and
	$r.Text.Contains('[V] View the changes of this file') -and $r.Text.Contains('[C] Cancel: pump changes nothing') -and -not $r.Text.Contains('would be overwritten')) $r.Text
Assert-Test 'S: V shows the changes of the file, and the question comes again' (($r.Keys -join ',') -eq 'Key V,Key S' -and $r.Text.Contains('+5-local') -and -not $r.Text.Contains('+b-local')) "$($r.Keys -join ',') :: $($r.Text)"
Assert-Test 'S: the merge runs, and all changes are back, without a stash entry and a mark' (
	$r.Code -eq 0 -and (Test-Merged $case) -and (Get-Text $case.Path 'a.txt') -eq $merged -and (Get-Text $case.Path 'b.txt') -eq "b-local`n" -and -not (Get-Stashes $case.Path).Count -and
	-not (Get-Mark $case.Path) -and $r.Text.Contains('Your uncommitted changes are back.') -and -not $r.Resolver.Count -and (Get-Status $case.Path) -eq ' M a.txt |  M b.txt') "$($r.Code) :: $(Get-Status $case.Path) :: $($r.Text)"

# ---- D: a stash entry of only these files ----

$case = New-Case
Set-File $case.Path 'a.txt' $local
Set-File $case.Path 'b.txt' "b-local`n"
$r = Invoke-Pump $case -Keys 'D'
$stashes = @(Get-Stashes $case.Path)
Assert-Test 'D: the merge runs without the changes of the file, which are in a stash entry, and the other changes stay' (
	$r.Code -eq 0 -and (Test-Merged $case) -and (Get-Text $case.Path 'a.txt') -eq "1-master`n2`n3`n4`n5`n" -and (Get-Text $case.Path 'b.txt') -eq "b-local`n" -and $stashes.Count -eq 1 -and
	$stashes[0].Contains("pump: the changes of 1 file, dropped before the merge of 'origin/master' into feature") -and -not (Get-Mark $case.Path) -and
	$r.Text.Contains('The changes of this file are in the stash entry stash@{0}: git stash pop "stash@{0}" gives them back') -and
	(@(git -C $case.Path diff --name-only 'stash@{0}^1' 'stash@{0}') -join ',') -eq 'a.txt') "$($r.Code) :: $($stashes -join ' | ') :: $($r.Text)"

# ---- C and Esc ----

foreach ($key in 'C', 'Escape') {
	$case = New-Case
	Set-File $case.Path 'a.txt' $local
	$r = Invoke-Pump $case -Keys $key
	Assert-Test "$($key): pump changes nothing" (
		$r.Code -eq 0 -and $r.Text.Contains('Cancelled.') -and (Get-Commit $case.Path) -eq $case.Head -and (Get-Text $case.Path 'a.txt') -eq $local -and -not (Get-Stashes $case.Path).Count -and
		-not $r.Text.Contains('== Merging')) "$($r.Code) :: $($r.Text)"
}

# ---- -Force, and a run without a console ----

$case = New-Case
Set-File $case.Path 'a.txt' $local
foreach ($run in @(@{ Name = '-Force'; Arguments = @('-Force'); NoConsole = $false }, @{ Name = 'no console'; Arguments = @(); NoConsole = $true })) {
	$r = Invoke-Pump $case -Arguments $run.Arguments -NoConsole:$run.NoConsole
	Assert-Test "$($run.Name): pump tells the cause and what to do, and ends with exit code 1" (
		$r.Code -eq 1 -and $r.Text.Contains('uncommitted changes are in the way') -and $r.Text -match '(?m)^  a\.txt\s*$' -and $r.Text.Contains('Commit these changes, stash them (git stash), or discard them (git restore), and then run pump again.') -and
		-not $r.Keys.Count -and (Get-Commit $case.Path) -eq $case.Head -and (Get-Text $case.Path 'a.txt') -eq $local -and -not (Get-Stashes $case.Path).Count) "$($r.Code) :: $($r.Text)"
}

# ---- Staged changes ----

$case = New-Case
Set-File $case.Path 'b.txt' "b-staged`n"
$null = Invoke-TestGit -C $case.Path add b.txt
$r = Invoke-Pump $case -Keys 'S'
Assert-Test 'staged: a merge needs no staged changes, and S puts the staged state back' (
	$r.Code -eq 0 -and (Test-Merged $case) -and $r.Text.Contains('git starts this merge only without staged changes, and this file has staged changes:') -and $r.Text -match '(?m)^  b\.txt\s*$' -and
	(Get-Status $case.Path) -eq 'M  b.txt' -and -not (Get-Stashes $case.Path).Count) "$($r.Code) :: $(Get-Status $case.Path) :: $($r.Text)"

# A staged change that the checkout does not have: the file of the checkout is the file of the commit again.
$case = New-Case
Set-File $case.Path 'b.txt' "b-staged`n"
$null = Invoke-TestGit -C $case.Path add b.txt
Set-File $case.Path 'b.txt' "b`n"
$r = Invoke-Pump $case -Keys 'D'
Assert-Test 'staged only in the index: pump tells the file, and D moves its change to a stash entry' (
	$r.Code -eq 0 -and (Test-Merged $case) -and $r.Text.Contains('this file has staged changes:') -and $r.Text -match '(?m)^  b\.txt\s*$' -and (Get-Stashes $case.Path).Count -eq 1 -and
	-not (Get-Status $case.Path)) "$($r.Code) :: $(Get-Status $case.Path) :: $($r.Text)"

$case = New-Case -FastForward
Set-File $case.Path 'b.txt' "b-staged`n"
$null = Invoke-TestGit -C $case.Path add b.txt
$r = Invoke-Pump $case
Assert-Test 'staged, a fast-forward: no question' ($r.Code -eq 0 -and (Get-Commit $case.Path) -eq $case.Master -and -not $r.Keys.Count -and (Get-Status $case.Path) -eq 'M  b.txt' -and -not $r.Text.Contains('in the way')) "$($r.Code) :: $($r.Text)"

$case = New-Case -FastForward
Set-File $case.Path 'a.txt' $local
$r = Invoke-Pump $case -Keys 'S'
Assert-Test 'a fast-forward with a change of the same file: S puts the change back' ($r.Code -eq 0 -and (Get-Commit $case.Path) -eq $case.Master -and (Get-Text $case.Path 'a.txt') -eq $merged -and -not (Get-Mark $case.Path)) "$($r.Code) :: $($r.Text)"

# ---- Conflicts of the restore ----

$case = New-Case
Set-File $case.Path 'a.txt' $conflicting
$r = Invoke-Pump $case -Keys 'S' -Stash 'resolve'
Assert-Test 'restore conflict: the resolver of Codex gets the stash commit and the name of pump, and the changes are back' (
	$r.Code -eq 0 -and (Test-Merged $case) -and $r.Resolver.Count -eq 1 -and $r.Resolver[0] -match '^Resolver target=\[\] stash=\[[0-9a-f]{40}\] tool=\[pump\]$' -and
	$r.Text.Contains('Your uncommitted changes conflict with the merge in: a.txt') -and (Get-Text $case.Path 'a.txt') -eq $conflicting -and -not (Get-Stashes $case.Path).Count -and -not (Get-Mark $case.Path)) "$($r.Code) :: $($r.Resolver -join ' | ') :: $($r.Text)"

$case = New-Case
Set-File $case.Path 'a.txt' $conflicting
$r = Invoke-Pump $case -Keys 'S' -Stash 'undo'
Assert-Test 'restore conflict, undone: the branch is at its commit again, with the changes, and the exit code is 1' (
	$r.Code -eq 1 -and (Get-Commit $case.Path) -eq $case.Head -and (Get-Text $case.Path 'a.txt') -eq $conflicting -and -not (Get-Stashes $case.Path).Count -and -not (Get-Mark $case.Path)) "$($r.Code) :: $($r.Text)"

$case = New-Case
Set-File $case.Path 'a.txt' $conflicting
$r = Invoke-Pump $case -Keys 'S' -Stash 'leave'
$mark = Get-Mark $case.Path
Assert-Test 'restore conflict, left: exit code 3, and the mark keeps the stash commit' (
	$r.Code -eq 3 -and (Test-Merged $case) -and (Get-Stashes $case.Path).Count -eq 1 -and $mark.restoring -eq $true -and $mark.branch -eq 'feature' -and $mark.target -eq $case.Master -and
	$mark.stash -eq (Get-Commit $case.Path 'refs/stash') -and (Get-Status $case.Path) -eq 'UU a.txt') "$($r.Code) :: $(Get-Status $case.Path) :: $($r.Text)"
$r = Invoke-Pump $case -Stash 'resolve'
Assert-Test 'restore conflict, the run after it: pump finishes the restore without a new stash, and goes on' (
	$r.Code -eq 0 -and $r.Text.Contains('An earlier pump stashed your uncommitted changes for its merge: pump puts them back first.') -and $r.Resolver.Count -eq 1 -and -not $r.Keys.Count -and
	-not $r.Text.Contains('Restoring your uncommitted changes') -and (Get-Text $case.Path 'a.txt') -eq $conflicting -and -not (Get-Stashes $case.Path).Count -and -not (Get-Mark $case.Path)) "$($r.Code) :: $($r.Text)"

# The branch gets a commit after conflicts that stay: the abort of the resolver would discard it.
$case = New-Case
Set-File $case.Path 'a.txt' $conflicting
$r = Invoke-Pump $case -Keys 'S' -Stash 'leave'
$null = Invoke-TestGit -C $case.Path checkout --theirs -- a.txt
$null = Invoke-TestGit -C $case.Path add a.txt
$null = Invoke-TestGit -C $case.Path commit -q -m 'a commit of the user'
$r = Invoke-Pump $case -Stash 'undo'
Assert-Test 'restore conflict, other commits since: pump leaves the restore to the user, and starts no resolver' (
	$r.Code -eq 3 -and -not $r.Resolver.Count -and $r.Text.Contains('The branch has other commits since pump stashed your uncommitted changes, so pump leaves their restore to you.') -and
	$r.Text.Contains('git stash drop "stash@{0}"') -and -not (Get-Mark $case.Path) -and (Get-Stashes $case.Path).Count -eq 1 -and (Get-Commit $case.Path) -ne $case.Head) "$($r.Code) :: $($r.Text)"

# ---- Conflicts of the merge with stashed changes ----

$case = New-Case -MergeConflict
Set-File $case.Path 'a.txt' $local
$r = Invoke-Pump $case -Keys 'S' -Merge 'commit'
Assert-Test 'merge conflict, committed: the resolver gets the merge, and then the changes are back' (
	$r.Code -eq 0 -and (Test-Merged $case) -and $r.Resolver.Count -eq 1 -and $r.Resolver[0] -eq "Resolver target=['origin/master'] stash=[] tool=[]" -and (Get-Text $case.Path 'a.txt') -eq $merged -and
	-not (Get-Stashes $case.Path).Count -and -not (Get-Mark $case.Path)) "$($r.Code) :: $($r.Resolver -join ' | ') :: $($r.Text)"

$case = New-Case -MergeConflict
Set-File $case.Path 'a.txt' $local
$r = Invoke-Pump $case -Keys 'S' -Merge 'abort'
Assert-Test 'merge conflict, aborted: the changes are back on the commit of the branch, and the exit code is 1' (
	$r.Code -eq 1 -and (Get-Commit $case.Path) -eq $case.Head -and (Get-Text $case.Path 'a.txt') -eq $local -and -not (Get-Stashes $case.Path).Count -and -not (Get-Mark $case.Path) -and
	(Get-Status $case.Path) -eq ' M a.txt') "$($r.Code) :: $(Get-Status $case.Path) :: $($r.Text)"

$case = New-Case -MergeConflict
Set-File $case.Path 'a.txt' $local
$r = Invoke-Pump $case -Keys 'S' -Merge 'leave'
Assert-Test 'merge conflict, left: the changes wait in the stash entry, and pump tells it' (
	$r.Code -eq 3 -and (Get-Stashes $case.Path).Count -eq 1 -and (Get-Mark $case.Path).stash -and -not (Get-Mark $case.Path).restoring -and
	$r.Text.Contains('Your uncommitted changes stay in the stash entry stash@{0} until the merge ends: pump run again finishes the merge and puts them back.')) "$($r.Code) :: $($r.Text)"
$r = Invoke-Pump $case -Merge 'commit'
Assert-Test 'merge conflict, the run after it: pump finishes the merge and puts the changes back' (
	$r.Code -eq 0 -and (Test-Merged $case) -and $r.Text.Contains("A merge into 'feature' is in progress: pump finishes it.") -and (Get-Text $case.Path 'a.txt') -eq $merged -and
	-not (Get-Stashes $case.Path).Count -and -not (Get-Mark $case.Path) -and -not $r.Keys.Count) "$($r.Code) :: $($r.Text)"

# ---- A failure of the merge that is not a conflict ----

# The merge adds new.txt, and the checkout has an untracked file with this name: git tells it, and the stashed changes
# come back.
$case = New-Case
$seed = Join-Path (Split-Path $case.Path) 'seed'
Set-File $seed 'new.txt' "new`n"
$null = Invoke-TestGit -C $seed add -A
$null = Invoke-TestGit -C $seed commit -q -m 'master adds new.txt'
$null = Invoke-TestGit -C $seed push -q (Join-Path (Split-Path $case.Path) 'origin.git') master
Set-File $case.Path 'new.txt' "untracked`n"
Set-File $case.Path 'a.txt' $local
$r = Invoke-Pump $case -Keys 'S'
Assert-Test 'untracked file in the way: git tells it, and the stashed changes come back' (
	$r.Code -ne 0 -and $r.Text.Contains('Merge failed (see the message above). Nothing was changed.') -and $r.Text.Contains('Your uncommitted changes are back.') -and (Get-Commit $case.Path) -eq $case.Head -and
	(Get-Text $case.Path 'a.txt') -eq $local -and (Get-Text $case.Path 'new.txt') -eq "untracked`n" -and -not (Get-Stashes $case.Path).Count -and -not (Get-Mark $case.Path)) "$($r.Code) :: $($r.Text)"

# ---- A mark of another branch, and a mark without its stash entry ----

$case = New-Case
Set-File $case.Path 'a.txt' $local
$null = Invoke-TestGit -C $case.Path stash push -q -m 'an entry of another branch'
[IO.File]::WriteAllText((Join-Path $case.Path '.git\pump-stash.json'), (ConvertTo-Json ([ordered]@{ stash = (Get-Commit $case.Path 'refs/stash'); branch = 'another'; target = $case.Master })))
$r = Invoke-Pump $case
Assert-Test 'a mark of another branch: pump tells the stash entry, leaves it, and merges' (
	$r.Code -eq 0 -and (Test-Merged $case) -and $r.Text.Contains("An earlier pump stashed your uncommitted changes of 'another' in the stash entry stash@{0}. This is another branch: they stay there.") -and
	(Get-Stashes $case.Path).Count -eq 1 -and (Get-Mark $case.Path).branch -eq 'another') "$($r.Code) :: $($r.Text)"

$case = New-Case
[IO.File]::WriteAllText((Join-Path $case.Path '.git\pump-stash.json'), (ConvertTo-Json ([ordered]@{ stash = $case.Head; branch = 'feature'; target = $case.Master })))
$r = Invoke-Pump $case
Assert-Test 'a mark without its stash entry goes' ($r.Code -eq 0 -and (Test-Merged $case) -and -not (Get-Mark $case.Path) -and -not $r.Text.Contains('An earlier pump')) "$($r.Code) :: $($r.Text)"

Complete-Test
