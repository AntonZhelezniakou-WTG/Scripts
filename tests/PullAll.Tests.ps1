# PullAllSetup and PullAll: the list of the clones, and the update of the main branch of each clone without a switch of
# a branch. One scratch bare repository is origin of all scratch clones in the scratch githubBase of a copy of the
# scripts; each clone shows one case. A wrapper loads the barrier first and replaces the parts that a person does: the
# console check, the lists, the questions, and the resolvers of the conflicts.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'PullAll'
$null = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
$env:LOCALAPPDATA = Join-Path $root 'localappdata'
$github = Join-Path $root 'GitHub'
$listFile = Join-Path $env:LOCALAPPDATA 'Scripts\PullAll\Repositories.json'
$seenFile = Join-Path $root 'seen.txt'
$choicesFile = Join-Path $root 'choices.txt'
$env:PULLALL_TEST_SEEN = $seenFile
$env:PULLALL_TEST_CHOICES = $choicesFile

$runner = Join-Path $root 'run.ps1'
[IO.File]::WriteAllText($runner, (@(
	"`$ErrorActionPreference = 'Stop'"
	". '$($testBarrier.Replace("'", "''"))'"
	'function global:Test-TestConsole { $env:PULLALL_TEST_CONSOLE -eq ''1'' }'
	'Set-Alias Test-PullAllConsole Test-TestConsole -Scope Global'
	'function global:Select-TestClones {'
	'	param([object[]]$Items)'
	'	[IO.File]::WriteAllLines($env:PULLALL_TEST_SEEN, [string[]]@($Items | ForEach-Object { "$($_.Key)|$($_.Selected)|$($_.Text)" }))'
	'	$pick = $env:PULLALL_TEST_PICK'
	'	if ($pick -eq ''cancel'') { return $null }'
	'	if ($pick -eq ''marked'') { return , @($Items | Where-Object Selected | ForEach-Object Key) }'
	'	if ($pick -like ''not:*'') { $not = $pick.Substring(4) -split '',''; return , @($Items | Where-Object { $_.Key -notin $not } | ForEach-Object Key) }'
	'	if ($pick) { return , @($pick -split '','') }'
	'	, @($Items | ForEach-Object Key)'
	'}'
	'Set-Alias Select-PullAllClones Select-TestClones -Scope Global'
	'Set-Alias Select-PullAllSetup Select-TestClones -Scope Global'
	'function global:Read-TestChoice {'
	'	param([string]$Prompt, [string[]]$Keys)'
	'	$lines = @(Get-Content -LiteralPath $env:PULLALL_TEST_CHOICES)'
	'	if (-not $lines.Count) { throw "test: no answer for: $Prompt" }'
	'	Set-Content -LiteralPath $env:PULLALL_TEST_CHOICES -Value @($lines | Select-Object -Skip 1)'
	'	Write-Host "$Prompt $($lines[0])"'
	'	$lines[0]'
	'}'
	'Set-Alias Read-PullConflictChoice Read-TestChoice -Scope Global'
	'function global:Confirm-TestAction { param([string]$Message, $Color, $Unattended) Write-Host "$Message yes"; $true }'
	'Set-Alias Confirm-Action Confirm-TestAction -Scope Global'
	# The resolver of Codex as its contract tells: the conflicts resolved, the changes unstaged, and the stash entry gone.
	'function global:Invoke-TestResolver {'
	'	param([string]$Worktree, [string]$Stash)'
	'	[IO.File]::WriteAllText((Join-Path $Worktree ''a.txt''), "1`n2-up-and-local`n3`n4`n5`n6`n7`n8`n9`n")'
	'	$null = git -C $Worktree add a.txt 2>&1'
	'	$null = git -C $Worktree reset -q 2>&1'
	'	$entry = @(git -C $Worktree stash list --format=%gd%x09%H | Where-Object { $_ -like "*`t$Stash" }) | ForEach-Object { $_.Split("`t")[0] }'
	'	if ($entry) { $null = git -C $Worktree stash drop -q $entry 2>&1 }'
	'	0'
	'}'
	'Set-Alias Invoke-PullStashResolver Invoke-TestResolver -Scope Global'
	'$script = $args[0]; $rest = @($args | Select-Object -Skip 1)'
	'& $script @rest'
	'exit $LASTEXITCODE'
) -join "`n"))

# conflicts.ps1 without GitExtensions, as PULLALL_TEST_MANUAL tells: resolve, with a line on its output; unresolved,
# which ends with 0 and leaves the conflicts, as the real script does with a conflict of a deleted file; or abort, which
# discards the changes of the checkout.
[IO.File]::WriteAllText((Join-Path $copy 'conflicts.ps1'), (@(
	'param([string]$AbortCommand, [string]$CommitMessage, [string]$Mode, [string]$StashRef)'
	'if ($env:PULLALL_TEST_MANUAL -eq ''resolve'') {'
	'	[IO.File]::WriteAllText((Join-Path (Get-Location) ''a.txt''), "1`n2-up-and-local`n3`n4`n5`n6`n7`n8`n9`n")'
	'	git add a.txt'
	'	Write-Output ''Stash conflicts resolved.'''
	'	exit 0'
	'}'
	'if ($env:PULLALL_TEST_MANUAL -eq ''unresolved'') { exit 0 }'
	'git checkout HEAD -- .'
	'exit 1'
) -join "`n"))

function Invoke-Setup { param([string]$Pick) $env:PULLALL_TEST_PICK = $Pick; Invoke-TestScript $runner @((Join-Path $copy 'PullAllSetup.ps1')) }
function Invoke-PullAll {
	param([string[]]$Arguments, [string]$Pick, [string[]]$Choices, [switch]$Console)
	$env:PULLALL_TEST_PICK = $Pick
	$env:PULLALL_TEST_CONSOLE = if ($Console) { '1' } else { '0' }
	Set-Content -LiteralPath $choicesFile -Value @($Choices)
	Invoke-TestScript $runner (@((Join-Path $copy 'PullAll.ps1')) + @($Arguments))
}
function Get-Commit { param([string]$Path, [string]$Ref = 'HEAD') "$(git -C $Path rev-parse $Ref)" }
function Get-Text { param([string]$Path) ([IO.File]::ReadAllText($Path)).Replace("`r`n", "`n") }
function Test-Line { param([string]$Text, [string]$Status, [string]$Key, [string]$Pattern = '') $Text -match "(?m)^$Status\s+$([regex]::Escape($Key))\s.*$Pattern" }
function Get-Stashes { param([string]$Path) @(git -C $Path stash list).Count }

# Origin: master and main at the first commit.
$origin = Join-Path $root 'origin.git'
$null = Invoke-TestGit init -q --bare -b master $origin
$source = Join-Path $root 'source'
$null = New-Item -ItemType Directory -Force $source
$null = Invoke-TestGit -C $source init -q -b master
Set-TestRepositoryConfig $source
[IO.File]::WriteAllText((Join-Path $source 'a.txt'), "1`n2`n3`n4`n5`n6`n7`n8`n9`n")
[IO.File]::WriteAllText((Join-Path $source 'b.txt'), "b`n")
$null = Invoke-TestGit -C $source add -A
$null = Invoke-TestGit -C $source commit -q -m base
$first = Get-Commit $source
$null = Invoke-TestGit -C $source push -q $origin master master:main

function New-Clone {
	param([string]$Key, [string]$Branch = 'master', [string]$Base = $github)
	$path = [IO.Path]::GetFullPath((Join-Path $Base $Key))
	$null = New-Item -ItemType Directory -Force (Split-Path -Parent $path)
	$null = Invoke-TestGit clone -q --single-branch -b $Branch $origin $path
	Set-TestRepositoryConfig $path
	$path
}
function Set-File { param([string]$Path, [string]$Name, [string]$Text) [IO.File]::WriteAllText((Join-Path $Path $Name), $Text) }

$wo = 'WiseTechGlobal'
$c = @{}
foreach ($name in 'Behind', 'OnFeature', 'Dirty', 'Overlap', 'Conflict', 'ConflictManual', 'Diverged', 'Linked', 'Merging', 'Locked', 'Rebasing', 'Both', 'Detached', 'Untracked', 'AutoStash', 'Source', 'Big', 'BuildRunning', 'NoBranch', 'Killed', 'KilledDirty', 'KilledMoved', 'ResolvedMarker', 'ConflictOther', 'ConflictEdited', 'ConflictManualOk', 'ConflictManualLeft', '.knowledge', 'Personal/Nested') {
	$c[$name] = New-Clone "$wo/$name"
}
$c.MainBranch = New-Clone "$wo/MainBranch" -Branch main
$c.Outside = New-Clone 'Outside' -Base (Join-Path $root 'Elsewhere')
$c.Baseline = New-Clone "$wo/.Baselines/Big"

# OnFeature: on another branch, with the refspec of a branch that origin does not have, which a plain fetch refuses.
$null = Invoke-TestGit -C $c.OnFeature switch -q -c feature
$null = Invoke-TestGit -C $c.OnFeature config --add remote.origin.fetch '+refs/heads/gone-x:refs/remotes/origin/gone-x'
$null = Invoke-TestGit -C $c.OnFeature worktree add -q (Join-Path $github 'copilot-worktrees\side') -b side
Set-File $c.Dirty 'b.txt' "b-local`n"
# Overlap: a staged change and a change of the working tree in a.txt, which the update changes too, without a conflict.
Set-File $c.Overlap 'a.txt' "1`n2`n3`n4`n5`n6`n7`n8-staged`n9`n"
$null = Invoke-TestGit -C $c.Overlap add a.txt
Set-File $c.Overlap 'a.txt' "1`n2`n3`n4`n5`n6`n7`n8-staged`n9-local`n"
foreach ($name in 'Conflict', 'ConflictManual', 'ConflictManualOk', 'ConflictManualLeft', 'AutoStash') { Set-File $c[$name] 'a.txt' "1`n2-local`n3`n4`n5`n6`n7`n8`n9`n" }
$null = Invoke-TestGit -C $c.AutoStash config merge.autoStash true
Set-File $c.Diverged 'b.txt' "b-diverged`n"
$null = Invoke-TestGit -C $c.Diverged commit -q -am local
$null = Invoke-TestGit -C $c.Linked switch -q -c feature
$linkedWorktree = Join-Path $root 'wt\Linked\master'
$null = Invoke-TestGit -C $c.Linked worktree add -q $linkedWorktree master
[IO.File]::WriteAllText((Join-Path $c.Merging '.git\MERGE_HEAD'), "$first`n")
[IO.File]::WriteAllText((Join-Path $c.Locked '.git\index.lock'), '')
$null = Invoke-TestGit -C $c.Rebasing switch -q -c feature
$null = New-Item -ItemType Directory -Force (Join-Path $c.Rebasing '.git\rebase-merge')
[IO.File]::WriteAllText((Join-Path $c.Rebasing '.git\rebase-merge\head-name'), "refs/heads/master`n")
$null = Invoke-TestGit -C $c.Both branch main
$null = Invoke-TestGit -C $c.Detached checkout -q --detach
Set-File $c.Untracked 'new.txt' "mine`n"
$null = Invoke-TestGit -C $c.NoBranch config branch.master.merge refs/heads/gone

# The baselines of the copy: Big with a baseline (like CargoWise), Source without one (like DevTools).
$paths = Join-Path $copy $testPathsFile
$config = Get-Content -LiteralPath $paths -Raw | ConvertFrom-Json
$config.baselines = @(
	[ordered]@{ repo = 'WiseTechGlobal/Big'; baseline = $c.Baseline; mainCopy = $c.Big; branch = 'master' }
	[ordered]@{ repo = 'WiseTechGlobal/Source'; mainCopy = $c.Source; branch = 'master' }
)
$config.ownerAliases = @([ordered]@{ localPath = (Join-Path $root 'Elsewhere'); githubOwner = 'Elsewhere'; alias = 'Elsewhere' })
[IO.File]::WriteAllText($paths, (ConvertTo-Json $config -Depth 5))

# The update on origin: a.txt line 2 changes, and new.txt comes.
[IO.File]::WriteAllText((Join-Path $source 'a.txt'), "1`n2-up`n3`n4`n5`n6`n7`n8`n9`n")
[IO.File]::WriteAllText((Join-Path $source 'new.txt'), "new-up`n")
$null = Invoke-TestGit -C $source add -A
$null = Invoke-TestGit -C $source commit -q -m update
$second = Get-Commit $source
$null = Invoke-TestGit -C $source push -q $origin master master:main
$c.Current = New-Clone "$wo/Current"
$c.Ahead = New-Clone "$wo/Ahead"
Set-File $c.Ahead 'b.txt' "b-ahead`n"
$null = Invoke-TestGit -C $c.Ahead commit -q -am ahead

# Killed: an earlier run stashed the changes and stopped before it restored them.
Set-File $c.Killed 'b.txt' "b-killed`n"
$null = Invoke-TestGit -C $c.Killed stash push -q -m killed
$killedStash = Get-Commit $c.Killed 'refs/stash'
function Set-Marker { param([string]$Path, [string]$Stash) [IO.File]::WriteAllText((Join-Path $Path '.git\pullall-stash.json'), (ConvertTo-Json ([ordered]@{ branch = 'master'; worktree = $Path; old = $first; new = $second; stash = $Stash; time = (Get-Date).ToString('o') }))) }
Set-Marker $c.Killed $killedStash
# KilledDirty: the same, and then another change of the checkout.
Set-File $c.KilledDirty 'b.txt' "b-killed`n"
$null = Invoke-TestGit -C $c.KilledDirty stash push -q -m killed
Set-Marker $c.KilledDirty (Get-Commit $c.KilledDirty 'refs/stash')
Set-File $c.KilledDirty 'a.txt' "1`n2`n3`n4`n5`n6`n7`n8`n9-other`n"
# ConflictOther: the restore of an earlier run stopped on conflicts, and then the user changed another file.
Set-File $c.ConflictOther 'a.txt' "1`n2-local`n3`n4`n5`n6`n7`n8`n9`n"
$null = Invoke-TestGit -C $c.ConflictOther stash push -q -m other
$otherStash = Get-Commit $c.ConflictOther 'refs/stash'
$null = Invoke-TestGit -C $c.ConflictOther fetch -q origin
$null = Invoke-TestGit -C $c.ConflictOther merge -q --ff-only origin/master
$null = git -C $c.ConflictOther stash apply $otherStash 2>&1
Set-File $c.ConflictOther 'b.txt' "b-other`n"
Set-Marker $c.ConflictOther $otherStash
# ConflictEdited: the restore of an earlier run stopped on conflicts, and then the user worked in the conflicted file.
Set-File $c.ConflictEdited 'a.txt' "1`n2-local`n3`n4`n5`n6`n7`n8`n9`n"
$null = Invoke-TestGit -C $c.ConflictEdited stash push -q -m edited
$editedStash = Get-Commit $c.ConflictEdited 'refs/stash'
$null = Invoke-TestGit -C $c.ConflictEdited fetch -q origin
$null = Invoke-TestGit -C $c.ConflictEdited merge -q --ff-only origin/master
$null = git -C $c.ConflictEdited stash apply $editedStash 2>&1
Set-File $c.ConflictEdited 'a.txt' "1`n2-user-work`n3`n4`n5`n6`n7`n8`n9`n"
Set-Marker $c.ConflictEdited $editedStash
# KilledMoved: the same, and then the user switched to another branch.
Set-File $c.KilledMoved 'b.txt' "b-killed`n"
$null = Invoke-TestGit -C $c.KilledMoved stash push -q -m killed
Set-Marker $c.KilledMoved (Get-Commit $c.KilledMoved 'refs/stash')
$null = Invoke-TestGit -C $c.KilledMoved switch -q -c other
# ResolvedMarker: Codex resolved the conflicts of the restore, and the user left the resolver before its end.
Set-File $c.ResolvedMarker 'a.txt' "1`n2-local`n3`n4`n5`n6`n7`n8`n9`n"
$null = Invoke-TestGit -C $c.ResolvedMarker stash push -q -m resolved
$resolvedStash = Get-Commit $c.ResolvedMarker 'refs/stash'
$null = Invoke-TestGit -C $c.ResolvedMarker fetch -q origin
$null = Invoke-TestGit -C $c.ResolvedMarker merge -q --ff-only origin/master
$null = git -C $c.ResolvedMarker stash apply $resolvedStash 2>&1
Set-File $c.ResolvedMarker 'a.txt' "1`n2-up-and-local`n3`n4`n5`n6`n7`n8`n9`n"
$null = Invoke-TestGit -C $c.ResolvedMarker add a.txt
Set-Marker $c.ResolvedMarker $resolvedStash
$null = New-Item -ItemType Directory -Force (Join-Path $c.ResolvedMarker '.git\stash-merge')
[IO.File]::WriteAllText((Join-Path $c.ResolvedMarker '.git\stash-merge\session.json'), (ConvertTo-Json ([ordered]@{ mergeHead = $null; stash = $resolvedStash; session = 'session-1'; name = 'n'; files = @('a.txt') })))

$case = 'PullAll before PullAllSetup'
$r = Invoke-PullAll -Arguments '-NonInteractive'
Assert-Test "$case`: stops, and asks for PullAllSetup" ($r.Code -eq 1 -and $r.Text -match 'run PullAllSetup first') "exit $($r.Code) :: $($r.Text)"

if ($IsLinux) {
	$null = New-Clone 'tmp/scratch'
	$null = New-Item -ItemType SymbolicLink -Path (Join-Path $github 'OtherName') -Target $c.Behind
}
$case = 'the first PullAllSetup'
$r = Invoke-Setup "not:$wo/.knowledge"
$seen = @(Get-Content -LiteralPath $seenFile)
$keys = @($seen | ForEach-Object { $_.Split('|')[0] })
Assert-Test "$case`: exit 0, and Big, its baseline, and the worktree are not in the list" ($r.Code -eq 0 -and "$wo/Big" -notin $keys -and "$wo/.Baselines/Big" -notin $keys -and @($keys | Where-Object { $_ -like '*copilot*' }).Count -eq 0 -and $r.Text -match 'WiseTechGlobal/Big: baseline and pump update it') "exit $($r.Code) :: $($keys -join ', ') :: $($r.Text)"
if ($IsLinux) {
	Assert-Test "$case`: no scratch clone or second path to a clone" ('tmp/scratch' -notin $keys -and 'OtherName' -notin $keys) ($keys -join ', ')
}
Assert-Test "$case`: the list has a dot folder, a nested folder, and a clone of an alias folder outside githubBase" ("$wo/.knowledge" -in $keys -and "$wo/Personal/Nested" -in $keys -and $c.Outside -in $keys) ($keys -join ', ')
Assert-Test "$case`: each clone is marked and new" (@($seen | Where-Object { $_ -notmatch '\|True\|.*\(new\)' }).Count -eq 0) ($seen -join "`n")
Assert-Test "$case`: Source has the note of the build marks" (@($seen | Where-Object { $_ -like "$wo/Source|*build2 marks*" }).Count -eq 1) ($seen -join "`n")
$list = (Get-Content -LiteralPath $listFile -Raw | ConvertFrom-Json).repositories
Assert-Test "$case`: the file has .knowledge off and the others on" ($list."$wo/.knowledge" -eq $false -and $list."$wo/Behind" -eq $true -and @($list.PSObject.Properties).Count -eq $keys.Count) (Get-Content -LiteralPath $listFile -Raw)

$case = 'PullAllSetup again'
$c.Later = New-Clone "$wo/Later"
$r = Invoke-Setup 'marked'
$seen = @(Get-Content -LiteralPath $seenFile)
Assert-Test "$case`: the marks of the file, and only the new clone is new" (($seen -match "^$wo/\.knowledge\|False\|") -and ($seen -match "^$wo/Behind\|True\|") -and @($seen | Where-Object { $_ -match '\(new\)' }).Count -eq 1 -and ($seen -match "^$wo/Later\|True\|.*\(new\)")) ($seen -join "`n")
$data = Get-Content -LiteralPath $listFile -Raw | ConvertFrom-Json
$data.repositories | Add-Member -NotePropertyName "$wo/Missing" -NotePropertyValue $true
$data.repositories.PSObject.Properties.Remove("$wo/Later")
[IO.File]::WriteAllText($listFile, (ConvertTo-Json $data -Depth 3))

# A build of build2 in BuildRunning: the test holds the mutex of its checkout.
. (Join-Path $copy 'Common\Targets.ps1')
$buildLock = [System.Threading.Mutex]::new($false, (Get-CheckoutBuildMutexName $c.BuildRunning))
$featureTime = (Get-Item -LiteralPath (Join-Path $c.OnFeature 'a.txt')).LastWriteTimeUtc
$refspecs = @(git -C $c.OnFeature config --get-all remote.origin.fetch) -join ', '

$case = 'PullAll -WhatIf'
$r = Invoke-PullAll -Arguments '-NonInteractive', '-WhatIf'
Assert-Test "$case`: no branch moves" ((Get-Commit $c.Behind) -eq $first -and (Get-Commit $c.OnFeature 'master') -eq $first -and (Get-Commit $c.Detached 'master') -eq $first) $r.Text
Assert-Test "$case`: tells what it would do" ((Test-Line $r.Text 'would' "$wo/Behind" 'would update the checkout of the main copy') -and (Test-Line $r.Text 'would' "$wo/OnFeature" 'would move master')) $r.Text
Assert-Test "$case`: writes no LastRun.json" (-not (Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA 'Scripts\PullAll\LastRun.json'))) $r.Text

$case = 'PullAll without questions'
$r = Invoke-PullAll -Arguments '-NonInteractive'
$text = $r.Text
Assert-Test "$case`: a clean main copy gets the update" ((Test-Line $text 'updated' "$wo/Behind" 'the checkout of the main copy') -and (Get-Commit $c.Behind) -eq $second -and (Get-Text (Join-Path $c.Behind 'a.txt')) -match '2-up') $text
Assert-Test "$case`: a branch that no checkout has moves, and no file changes" ((Test-Line $text 'moved' "$wo/OnFeature") -and (Get-Commit $c.OnFeature 'master') -eq $second -and (git -C $c.OnFeature branch --show-current) -eq 'feature' -and (Get-Item -LiteralPath (Join-Path $c.OnFeature 'a.txt')).LastWriteTimeUtc -eq $featureTime) $text
Assert-Test "$case`: the fetch settings do not change" ((@(git -C $c.OnFeature config --get-all remote.origin.fetch) -join ', ') -eq $refspecs) (@(git -C $c.OnFeature config --get-all remote.origin.fetch) -join ', ')
Assert-Test "$case`: changes of other files stay" ((Test-Line $text 'updated' "$wo/Dirty") -and (Get-Text (Join-Path $c.Dirty 'b.txt')) -eq "b-local`n" -and (Get-Commit $c.Dirty) -eq $second) $text
Assert-Test "$case`: changes of the files of the update stop the update without questions" ((Test-Line $text 'skipped' "$wo/Overlap" 'touch files of the update: a\.txt') -and (Get-Commit $c.Overlap) -eq $first -and (Get-Stashes $c.Overlap) -eq 0) $text
Assert-Test "$case`: merge.autoStash makes no stash" ((Test-Line $text 'skipped' "$wo/AutoStash" 'touch files') -and (Get-Stashes $c.AutoStash) -eq 0 -and (Get-Text (Join-Path $c.AutoStash 'a.txt')) -match '2-local' -and (Get-Commit $c.AutoStash) -eq $first) $text
Assert-Test "$case`: diverged and ahead" ((Test-Line $text 'skipped' "$wo/Diverged" 'diverged: 1 local and 1 new commits') -and (Test-Line $text 'ahead' "$wo/Ahead" '1 local commit not on origin/master') -and (Test-Line $text 'current' "$wo/Current")) $text
Assert-Test "$case`: the branch of a linked worktree" ((Test-Line $text 'updated' "$wo/Linked" ([regex]::Escape($linkedWorktree))) -and (Get-Text (Join-Path $linkedWorktree 'a.txt')) -match '2-up' -and (git -C $c.Linked branch --show-current) -eq 'feature') $text
Assert-Test "$case`: a merge, an index.lock, a rebase of the branch, and a build stop the update" ((Test-Line $text 'skipped' "$wo/Merging" 'a merge is in progress') -and (Test-Line $text 'skipped' "$wo/Locked" 'index\.lock') -and (Test-Line $text 'skipped' "$wo/Rebasing" 'being rebased') -and (Test-Line $text 'skipped' "$wo/BuildRunning" 'build2 builds') -and (Get-Commit $c.Rebasing 'master') -eq $first -and (Get-Commit $c.BuildRunning) -eq $first) $text
Assert-Test "$case`: main, both branches, and a detached HEAD" ((Test-Line $text 'updated' "$wo/MainBranch" 'main') -and (Get-Commit $c.MainBranch) -eq $second -and (Test-Line $text 'skipped' "$wo/Both" 'both master and main') -and (Test-Line $text 'moved' "$wo/Detached") -and (Get-Commit $c.Detached) -eq $first) $text
Assert-Test "$case`: an untracked file in the way stays" ((Test-Line $text 'skipped' "$wo/Untracked" 'git did not update') -and (Get-Text (Join-Path $c.Untracked 'new.txt')) -eq "mine`n" -and (Get-Commit $c.Untracked) -eq $first) $text
Assert-Test "$case`: the main copy of Source gets the warning of the build marks, and Big stays" ((Test-Line $text 'updated' "$wo/Source") -and $text -match 'Source: Its build2 marks are out of date' -and (Get-Commit $c.Big) -eq $first -and (Get-Commit $c.Baseline) -eq $first -and $text -notmatch "(?m)^\w+\s+$wo/Big\s") $text
Assert-Test "$case`: a branch that origin does not have" (Test-Line $text 'failed' "$wo/NoBranch" 'origin has no branch gone: its default branch is master') $text
Assert-Test "$case`: the clones of the alias folders" ((Test-Line $text 'updated' "$wo/Personal/Nested") -and (Test-Line $text 'updated' $c.Outside) -and (Get-Commit $c.'.knowledge') -eq $first) $text
Assert-Test "$case`: the stash of an earlier run and a missing folder" ((Test-Line $text 'skipped' "$wo/Killed" 'an earlier PullAll left your local changes') -and (Test-Line $text 'failed' "$wo/Missing" 'the folder is not there') -and (Get-Stashes $c.Killed) -eq 1) $text
Assert-Test "$case`: an earlier stash and other changes of the checkout" ((Test-Line $text 'skipped' "$wo/KilledDirty" 'the checkout has changes now\. When they are these changes, run git stash drop stash@\{0\} there') -and (Get-Stashes $c.KilledDirty) -eq 1 -and (Get-Text (Join-Path $c.KilledDirty 'b.txt')) -eq "b`n") $text
Assert-Test "$case`: an earlier stash and another branch of the checkout" ((Test-Line $text 'skipped' "$wo/KilledMoved" 'is not on master at [0-9a-f]{7} now, so PullAll does not touch it') -and (Get-Stashes $c.KilledMoved) -eq 1 -and (git -C $c.KilledMoved branch --show-current) -eq 'other' -and (Get-Commit $c.KilledMoved) -eq $first) $text
Assert-Test "$case`: an earlier restore with conflicts" ((Test-Line $text 'conflict' "$wo/ConflictOther" 'stopped on conflicts in: a\.txt') -and (Get-Stashes $c.ConflictOther) -eq 1) $text
Assert-Test "$case`: a restore that Codex resolved and did not end" ((Test-Line $text 'conflict' "$wo/ResolvedMarker" 'did not end: Codex resolved the conflicts') -and (Get-Stashes $c.ResolvedMarker) -eq 1) $text
Assert-Test "$case`: the new clone" ($text -match 'New clones, not in the list: WiseTechGlobal/Later') $text
$attention = 'Overlap', 'Conflict', 'ConflictManual', 'AutoStash', 'Diverged', 'Merging', 'Locked', 'Rebasing', 'BuildRunning', 'Both', 'Untracked', 'NoBranch', 'Killed', 'KilledDirty', 'KilledMoved', 'ResolvedMarker', 'ConflictOther', 'ConflictEdited', 'ConflictManualOk', 'ConflictManualLeft', 'Missing'
Assert-Test "$case`: the exit code is the number of the clones to look at" ($r.Code -eq $attention.Count) "exit $($r.Code) :: $text"
$last = Get-Content -LiteralPath (Join-Path $env:LOCALAPPDATA 'Scripts\PullAll\LastRun.json') -Raw | ConvertFrom-Json
Assert-Test "$case`: LastRun.json" ($last.unattended -and @($last.results | Where-Object attention).Count -eq $attention.Count) (ConvertTo-Json $last -Depth 4)
$buildLock.Dispose()
# PullAllSetup would remove the missing folder.
$data = Get-Content -LiteralPath $listFile -Raw | ConvertFrom-Json
$data.repositories.PSObject.Properties.Remove("$wo/Missing")
[IO.File]::WriteAllText($listFile, (ConvertTo-Json $data -Depth 3))

$case = 'PullAll with questions'
$r = Invoke-PullAll -Console -Pick "$wo/Overlap,$wo/Conflict" -Choices 'U', 'L', 'S'
$text = $r.Text
Assert-Test "$case`: tells what the run without questions left" ($text -match 'The run without questions at .* left 21 clones to look at' -and $text -match 'WiseTechGlobal/Overlap: the local changes') $text
$staged = (git -C $c.Overlap diff --cached) -join "`n"
$unstaged = (git -C $c.Overlap diff) -join "`n"
Assert-Test "$case`: the changes that touch the update come back, with the staged state" ((Test-Line $text 'updated' "$wo/Overlap" 'your local changes are back') -and (Get-Commit $c.Overlap) -eq $second -and (Get-Text (Join-Path $c.Overlap 'a.txt')) -eq "1`n2-up`n3`n4`n5`n6`n7`n8-staged`n9-local`n" -and $staged -match '\+8-staged' -and $staged -notmatch '9-local' -and $unstaged -match '\+9-local' -and (Get-Stashes $c.Overlap) -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $c.Overlap '.git\pullall-stash.json'))) "$text :: $staged :: $unstaged"
Assert-Test "$case`: a conflict asks at the end, and S leaves the clone as it is" ($text -match 'Codex resolves them' -and (Test-Line $text 'skipped' "$wo/Conflict" 'not updated: your local changes in the main copy conflict with the update in: a\.txt') -and (Get-Commit $c.Conflict) -eq $first -and (Get-Text (Join-Path $c.Conflict 'a.txt')) -match '2-local' -and (Get-Stashes $c.Conflict) -eq 0) $text
Assert-Test "$case`: the stash of an earlier run comes back after the question, and its mark goes" ((Test-Line $text 'restored' "$wo/Killed") -and ([regex]::Matches($text, 'Restore them now\?')).Count -eq 1 -and (Get-Text (Join-Path $c.Killed 'b.txt')) -eq "b-killed`n" -and (Get-Stashes $c.Killed) -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $c.Killed '.git\pullall-stash.json'))) $text
Assert-Test "$case`: the list has the clone whose changes came back, and not the clones with an earlier stash" (@(Get-Content -LiteralPath $seenFile).Count -ge 20 -and (Select-String -LiteralPath $seenFile -SimpleMatch "$wo/Killed|") -and -not (Select-String -LiteralPath $seenFile -SimpleMatch "$wo/KilledDirty|") -and -not (Select-String -LiteralPath $seenFile -SimpleMatch "$wo/ResolvedMarker|")) (Get-Content -LiteralPath $seenFile -Raw)
Assert-Test "$case`: L leaves the restore that Codex resolved" ((Test-Line $text 'left' "$wo/ResolvedMarker" 'the conflicts stay') -and (Get-Stashes $c.ResolvedMarker) -eq 1 -and (Test-Path -LiteralPath (Join-Path $c.ResolvedMarker '.git\pullall-stash.json'))) $text
Assert-Test "$case`: the restore of an earlier run with other changes of the checkout stays without a question" ((Test-Line $text 'left' "$wo/ConflictOther" 'has other changes too, in: b\.txt') -and (Get-Text (Join-Path $c.ConflictOther 'b.txt')) -eq "b-other`n" -and (Get-Stashes $c.ConflictOther) -eq 1 -and (Get-Commit $c.ConflictOther) -eq $second) $text
Assert-Test "$case`: U on the restore of an earlier run keeps the later work of the user in a stash entry" ((Test-Line $text 'undone' "$wo/ConflictEdited" 'PullAll saved the checkout as it was before in stash@\{0\}') -and (Get-Commit $c.ConflictEdited) -eq $first -and (Get-Text (Join-Path $c.ConflictEdited 'a.txt')) -match '2-local' -and (Get-Stashes $c.ConflictEdited) -eq 1 -and ((git -C $c.ConflictEdited show 'stash@{0}:a.txt') -join "`n") -match '2-user-work' -and -not (Test-Path -LiteralPath (Join-Path $c.ConflictEdited '.git\pullall-stash.json'))) $text
$null = Invoke-TestGit -C $c.ConflictOther reset -q --hard
$null = Invoke-TestGit -C $c.ConflictOther stash drop -q
$null = Invoke-TestGit -C $c.KilledDirty stash drop -q
$null = Invoke-TestGit -C $c.KilledMoved stash drop -q

$case = 'a conflict that Codex resolves'
$r = Invoke-PullAll -Console -Pick "$wo/Conflict" -Choices 'C', 'C'
Assert-Test "$case`: the restore that Codex resolved before ends, and the files of the resolver and the saved checkout go" ((Test-Line $r.Text 'updated' "$wo/ResolvedMarker" 'Codex resolved the conflicts') -and (Get-Stashes $c.ResolvedMarker) -eq 0 -and -not (git -C $c.ResolvedMarker diff --cached --name-only) -and -not (Test-Path -LiteralPath (Join-Path $c.ResolvedMarker '.git\pullall-stash.json')) -and -not (Test-Path -LiteralPath (Join-Path $c.ResolvedMarker '.git\stash-merge'))) $r.Text
Assert-Test "$case`: the mark of a stash entry that the user dropped goes without a word" (-not (Test-Path -LiteralPath (Join-Path $c.KilledDirty '.git\pullall-stash.json')) -and $r.Text -notmatch 'KilledDirty') $r.Text
Assert-Test "$case`: the update, the resolution, no stash entry, and nothing staged" ($r.Code -eq 0 -and (Test-Line $r.Text 'updated' "$wo/Conflict" 'Codex resolved the conflicts') -and (Get-Commit $c.Conflict) -eq $second -and (Get-Text (Join-Path $c.Conflict 'a.txt')) -match '2-up-and-local' -and (Get-Stashes $c.Conflict) -eq 0 -and -not (git -C $c.Conflict diff --cached --name-only) -and -not (Test-Path -LiteralPath (Join-Path $c.Conflict '.git\pullall-stash.json'))) "exit $($r.Code) :: $($r.Text)"

$case = 'a conflict that the user resolves in GitExtensions'
$env:PULLALL_TEST_MANUAL = 'resolve'
$r = Invoke-PullAll -Console -Pick "$wo/ConflictManualOk" -Choices 'M'
Assert-Test "$case`: the update and the resolution stay, the stash entry goes, and nothing is staged" ($r.Code -eq 0 -and (Test-Line $r.Text 'updated' "$wo/ConflictManualOk" 'the conflicts are resolved') -and (Get-Commit $c.ConflictManualOk) -eq $second -and (Get-Text (Join-Path $c.ConflictManualOk 'a.txt')) -match '2-up-and-local' -and (Get-Stashes $c.ConflictManualOk) -eq 0 -and -not (git -C $c.ConflictManualOk diff --cached --name-only)) "exit $($r.Code) :: $($r.Text)"

$case = 'a conflict that stays after GitExtensions ends with 0'
$env:PULLALL_TEST_MANUAL = 'unresolved'
$r = Invoke-PullAll -Console -Pick "$wo/ConflictManualLeft" -Choices 'M'
$mark = Get-Content -LiteralPath (Join-Path $c.ConflictManualLeft '.git\pullall-stash.json') -Raw | ConvertFrom-Json
Assert-Test "$case`: the conflicts and the stash entry stay, and the mark has the tree of the conflicts" ((Test-Line $r.Text 'left' "$wo/ConflictManualLeft" 'the conflicts stay in .*, in: a\.txt') -and (Get-Commit $c.ConflictManualLeft) -eq $second -and (Get-Stashes $c.ConflictManualLeft) -eq 1 -and @(git -C $c.ConflictManualLeft diff --name-only --diff-filter=U) -contains 'a.txt' -and $mark.conflictTree -match '^[0-9a-f]{40}$') "exit $($r.Code) :: $($r.Text)"
$r = Invoke-PullAll -Console -Pick "$wo/ConflictManualLeft" -Choices 'U'
Assert-Test "$case`: U in the next run without other work saves no checkout" ((Test-Line $r.Text 'undone' "$wo/ConflictManualLeft" 'not updated: master is back') -and $r.Text -notmatch 'saved the checkout' -and (Get-Commit $c.ConflictManualLeft) -eq $first -and (Get-Text (Join-Path $c.ConflictManualLeft 'a.txt')) -match '2-local' -and (Get-Stashes $c.ConflictManualLeft) -eq 0) "exit $($r.Code) :: $($r.Text)"

$case = 'a conflict whose resolution in GitExtensions stops'
$env:PULLALL_TEST_MANUAL = 'abort'
$r = Invoke-PullAll -Console -Pick "$wo/ConflictManual" -Choices 'M'
Assert-Test "$case`: the update is undone, and the changes are back" ($r.Code -eq 1 -and (Test-Line $r.Text 'undone' "$wo/ConflictManual" 'not updated: master is back') -and (Get-Commit $c.ConflictManual) -eq $first -and (Get-Text (Join-Path $c.ConflictManual 'a.txt')) -match '2-local' -and (Get-Stashes $c.ConflictManual) -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $c.ConflictManual '.git\pullall-stash.json'))) "exit $($r.Code) :: $($r.Text)"

$case = 'the clone after the restore of the stash of an earlier run'
$r = Invoke-PullAll -Console -Pick "$wo/Killed"
Assert-Test "$case`: the next run updates the clone, and the changes stay" ($r.Code -eq 0 -and (Test-Line $r.Text 'updated' "$wo/Killed") -and (Get-Commit $c.Killed) -eq $second -and (Get-Text (Join-Path $c.Killed 'b.txt')) -eq "b-killed`n") "exit $($r.Code) :: $($r.Text)"

$case = 'Esc in the list'
$r = Invoke-PullAll -Console -Pick 'cancel'
Assert-Test "$case`: no update" ($r.Code -eq 0 -and $r.Text -match 'nothing to do' -and (Get-Commit $c.Untracked) -eq $first) "exit $($r.Code) :: $($r.Text)"

Complete-Test
