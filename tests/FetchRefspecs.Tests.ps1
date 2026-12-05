# The narrow fetch settings of the clones: fetch (fetch.ps1) drops the refspecs and the origin refs of the branches that
# origin deleted (Repair-FetchRefspecs), purge (purge.ps1) makes a full clone narrow and does not run in a baseline, and
# Repair-BaselineRemote (Common\Baseline.ps1) leaves a baseline only the refspec and the refs of its branch. A scratch
# bare repository is origin; a wrapper loads the barrier first, and runs a script of a scratch copy of the scripts or a
# command after Common\common.ps1 of the copy.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'FetchRefspecs'
$null = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')

$runner = Join-Path $root 'run.ps1'
[IO.File]::WriteAllText($runner, (@(
	"`$ErrorActionPreference = 'Stop'"
	". '$($testBarrier.Replace("'", "''"))'"
	'$script = $args[0]; $rest = @($args | Select-Object -Skip 1)'
	'& $script @rest'
	'exit $LASTEXITCODE'
) -join "`n"))
$caller = Join-Path $root 'call.ps1'
[IO.File]::WriteAllText($caller, (@(
	'param([string]$Folder, [string]$Command)'
	"`$ErrorActionPreference = 'Stop'"
	". '$($testBarrier.Replace("'", "''"))'"
	". '$((Join-Path $copy 'Common\common.ps1').Replace("'", "''"))'"
	'Set-Location -LiteralPath $Folder'
	'& ([scriptblock]::Create($Command))'
	'exit 0'
) -join "`n"))

function Get-Refspecs { param([string]$Path) @(git -C $Path config --get-all remote.origin.fetch) -join ', ' }
function Get-RemoteRefs { param([string]$Path) @(git -C $Path for-each-ref --format='%(refname)' refs/remotes | ForEach-Object { $_ -replace '^refs/remotes/' } | Sort-Object) -join ', ' }

# Origin: master, keep, gone, stale, and two more branches.
$origin = Join-Path $root 'origin.git'
$null = Invoke-TestGit init -q --bare -b master $origin
$source = New-TestRepository (Join-Path $root 'source') -Branch master
$null = Invoke-TestGit -C $source push -q $origin master master:keep master:gone master:stale master:other1 master:other2 master:ahead

$case = 'fetch with a refspec of a branch that origin deleted'
$clone = Join-Path $root 'clone'
$null = Invoke-TestGit clone -q --single-branch -b master $origin $clone
Set-TestRepositoryConfig $clone
foreach ($branch in 'keep', 'gone', 'ahead') {
	$null = Invoke-TestGit -C $clone config --add remote.origin.fetch "+refs/heads/${branch}:refs/remotes/origin/$branch"
}
# stale: a local branch without a refspec. pr/7: a ref that an agent fetched for a review, not of a branch of the clone.
$null = Invoke-TestGit -C $clone fetch -q origin '+refs/heads/stale:refs/remotes/origin/stale' '+refs/heads/other1:refs/remotes/origin/pr/7'
$null = Invoke-TestGit -C $clone fetch -q
$null = Invoke-TestGit -C $clone branch -q --track gone origin/gone
$null = Invoke-TestGit -C $clone branch -q --track keep origin/keep
$null = Invoke-TestGit -C $clone branch -q --no-track stale origin/stale
# ahead: a local branch with a commit that origin never had.
$null = Invoke-TestGit -C $clone switch -q -c ahead --track origin/ahead
Set-Content -LiteralPath (Join-Path $clone 'a.txt') -Value 'local' -Encoding utf8
$null = Invoke-TestGit -C $clone commit -q -am local
$null = Invoke-TestGit -C $clone switch -q master
$null = Invoke-TestGit -C $origin branch -q -D gone stale ahead
git -C $clone fetch -q 2>$null
Assert-Test "$case`: before the repair, a plain git fetch fails" ($LASTEXITCODE -ne 0) "exit $LASTEXITCODE"
$r = Invoke-TestScript $runner @((Join-Path $copy 'fetch.ps1'), '-WorkDir', $clone)
Assert-Test "$case`: exit 0, and the refspec of gone is not there" ($r.Code -eq 0 -and (Get-Refspecs $clone) -eq '+refs/heads/master:refs/remotes/origin/master, +refs/heads/keep:refs/remotes/origin/keep' -and $r.Text -match 'Removed the fetch refspec of gone') "$(Get-Refspecs $clone) :: $($r.Text)"
Assert-Test "$case`: the origin refs of gone and stale are not there, and pr/7 stays" ((Get-RemoteRefs $clone) -notmatch 'origin/(gone|stale)' -and (Get-RemoteRefs $clone) -match 'origin/keep' -and (Get-RemoteRefs $clone) -match 'origin/master' -and (Get-RemoteRefs $clone) -match 'origin/pr/7') (Get-RemoteRefs $clone)
Assert-Test "$case`: the refspec of ahead goes, and its origin ref stays for the commit that origin never had" ((Get-Refspecs $clone) -notmatch 'ahead' -and (Get-RemoteRefs $clone) -match 'origin/ahead' -and $r.Text -match 'Kept origin/ahead') "$(Get-Refspecs $clone) :: $(Get-RemoteRefs $clone) :: $($r.Text)"
Assert-Test "$case`: the local branch gone and its upstream setting stay" ((git -C $clone config branch.gone.merge) -eq 'refs/heads/gone' -and (git -C $clone rev-parse --verify -q refs/heads/gone)) "$(git -C $clone config branch.gone.merge)"
git -C $clone fetch -q 2>$null
Assert-Test "$case`: after the repair, a plain git fetch works" ($LASTEXITCODE -eq 0) "exit $LASTEXITCODE"

$case = 'purge of a full clone'
$full = Join-Path $root 'full'
$null = Invoke-TestGit clone -q $origin $full
Set-TestRepositoryConfig $full
$null = Invoke-TestGit -C $full branch -q --track keep origin/keep
$null = Invoke-TestGit -C $full branch -q local-only
# feature: origin deleted it, and the local branch has a commit that origin never had.
$null = Invoke-TestGit -C $full update-ref refs/remotes/origin/feature refs/heads/master
$null = Invoke-TestGit -C $full switch -q -c feature
Set-Content -LiteralPath (Join-Path $full 'f.txt') -Value 'feature' -Encoding utf8
$null = Invoke-TestGit -C $full add f.txt
$null = Invoke-TestGit -C $full commit -q -m feature
$r = Invoke-TestScript $runner @((Join-Path $copy 'purge.ps1'), $full)
Assert-Test "$case`: exit 0, and refspecs only of master and of the local branch that origin has" ($r.Code -eq 0 -and (Get-Refspecs $full) -eq '+refs/heads/master:refs/remotes/origin/master, +refs/heads/keep:refs/remotes/origin/keep' -and $r.Text -match 'Not on origin, no refspec: local-only') "exit $($r.Code) :: $(Get-Refspecs $full) :: $($r.Text)"
Assert-Test "$case`: the refs of the other branches of origin are not there, and the ref of feature stays for its commit" ((Get-RemoteRefs $full) -eq 'origin/feature, origin/HEAD, origin/keep, origin/master' -and $r.Text -match 'Deleted 2 refs' -and $r.Text -match 'Kept origin/feature') "$(Get-RemoteRefs $full) :: $($r.Text)"

$case = 'a baseline'
$baseline = Join-Path $root 'baseline'
$null = Invoke-TestGit clone -q $origin $baseline
$null = Invoke-TestGit -C $baseline symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/keep
$null = Invoke-TestGit -C $baseline fetch -q origin '+refs/heads/keep:refs/remotes/upstream/keep'
$paths = Join-Path $copy 'Configuration\Paths.json'
$config = Get-Content -LiteralPath $paths -Raw | ConvertFrom-Json
$config.baselines = @([ordered]@{ repo = 'WiseTechGlobal/Test'; baseline = $baseline; mainCopy = $full; branch = 'master' })
[IO.File]::WriteAllText($paths, (ConvertTo-Json $config -Depth 5))
$r = Invoke-TestScript $runner @((Join-Path $copy 'purge.ps1'), $baseline)
Assert-Test "$case`: purge stops, and changes nothing" ($r.Code -eq 1 -and $r.Text -match 'is the baseline' -and (Get-Refspecs $baseline) -eq '+refs/heads/*:refs/remotes/origin/*') "exit $($r.Code) :: $(Get-Refspecs $baseline) :: $($r.Text)"
$repair = 'Repair-BaselineRemote (Get-BaselineEntries)[0]'
$r = Invoke-TestScript $caller @('-Folder', $baseline, '-Command', $repair)
Assert-Test "$case`: the repair leaves the refspec of master only" ($r.Code -eq 0 -and (Get-Refspecs $baseline) -eq '+refs/heads/master:refs/remotes/origin/master' -and $r.Text -match 'now only master') "exit $($r.Code) :: $(Get-Refspecs $baseline) :: $($r.Text)"
Assert-Test "$case`: origin/HEAD points to master, and no other remote ref is there" ((git -C $baseline symbolic-ref refs/remotes/origin/HEAD) -eq 'refs/remotes/origin/master' -and (Get-RemoteRefs $baseline) -eq 'origin/HEAD, origin/master' -and $r.Text -match 'Deleted 4 remote-tracking refs') "$(Get-RemoteRefs $baseline) :: $($r.Text)"
$r = Invoke-TestScript $caller @('-Folder', $baseline, '-Command', $repair)
Assert-Test "$case`: a second repair changes nothing, and tells nothing" ($r.Code -eq 0 -and -not $r.Text.Trim()) "exit $($r.Code) :: $($r.Text)"

Complete-Test
