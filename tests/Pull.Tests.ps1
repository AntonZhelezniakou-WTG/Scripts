# Local origins and scratch checkouts only. Answer the base branch question in
# a child process. An unexpected conflict must never start an agent.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'Pull'
$null = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
$env:GIT_ALLOW_PROTOCOL = 'file'
$script = Join-Path $copy 'pull.ps1'
$wrapper = Join-Path $root 'confirm-pull.ps1'
[IO.File]::WriteAllText((Join-Path $copy 'Common/ResolveConflicts.ps1'), "throw 'Unexpected merge conflict.'")
[IO.File]::WriteAllText($wrapper, @'
param($Barrier, $Script, $Folder, $Branch)
$ErrorActionPreference = 'Stop'
. $Barrier
function global:Confirm-TestBase { param($Message, $Unattended) $Message -like 'Pull * into local *' }
Set-Alias Confirm-Action Confirm-TestBase -Scope Global
& $Script -WorkDir $Folder -Target $Branch
exit $LASTEXITCODE
'@)

function New-TestUpdate {
	param([string]$Name, [string]$Destination)
	[IO.File]::WriteAllText((Join-Path $source $Name), $Name)
	$null = Invoke-TestGit -C $source add $Name
	$null = Invoke-TestGit -C $source commit -qm $Name
	$null = Invoke-TestGit -C $source push -q $origin "HEAD:refs/heads/$Destination"
	Invoke-TestGit -C $source rev-parse HEAD
}

foreach ($base in 'main', 'master') {
	$source = New-TestRepository (Join-Path $root "source-$base") -Branch $base
	$origin = Join-Path $root "$base.git"
	$null = Invoke-TestGit clone -q --bare $source $origin
	$main = Join-Path $root "GitHub/WiseTechGlobal/Example-$base"
	$null = Invoke-TestGit clone -q --single-branch $origin $main
	$mode = if ($base -eq 'main') { 'Worktree' } else { 'Branch' }
	$r = Invoke-TestScript (Join-Path $copy 'create.ps1') @('-NonInteractive', '-WorkDir', $main, '-Mode', $mode, '-NoPrefix', '-BranchName', 'feature')
	if ($r.Code) { throw $r.Text }
	$tree = ($r.Text.Split("`n")[-1] | ConvertFrom-Json).path
	$upstream = if ($base -eq 'main') { 'integration' } else { $base }
	$null = Invoke-TestGit -C $main config "branch.$base.merge" "refs/heads/$upstream"
	$expected = New-TestUpdate 'new.txt' $upstream
	$initial = Invoke-TestGit -C $tree rev-parse HEAD
	$r = Invoke-TestScript $script @('-WorkDir', $tree) -InputLines @()
	Assert-Test "$base feature without an upstream fails without waiting" ($r.Code -eq 1 -and $r.Text -match 'No remote tracking branch') $r.Text
	$r = Invoke-TestScript $script @('-WorkDir', $tree, '-Target', $base) -InputLines @()
	Assert-Test "$base pull without confirmation leaves both branches alone" ((git -C $tree rev-parse $base) -ceq $initial -and (git -C $tree rev-parse HEAD) -ceq $initial) $r.Text
	$lock = Invoke-TestGit -C $main rev-parse --path-format=absolute --git-path index.lock
	[IO.File]::WriteAllText($lock, 'test')
	try {
		$r = Invoke-TestScript $wrapper @($testBarrier, $script, $tree, $base)
		Assert-Test "$base pull skips a locked checkout" ($r.Code -eq 1 -and $r.Text.Contains('index is locked') -and (git -C $tree rev-parse $base) -ceq $initial) $r.Text
	} finally { [IO.File]::Delete($lock) }
	[IO.File]::WriteAllText((Join-Path $tree 'a.txt'), 'saved')
	$null = Invoke-TestGit -C $tree stash push -qm saved
	$saved = Invoke-TestGit -C $tree rev-parse refs/stash
	foreach ($folder in @($main, $tree) | Select-Object -Unique) {
		[IO.File]::WriteAllText((Join-Path $folder 'a.txt'), "staged $folder")
		$null = Invoke-TestGit -C $folder add a.txt
		[IO.File]::WriteAllText((Join-Path $folder 'a.txt'), "working $folder")
	}

	$r = Invoke-TestScript $wrapper @($testBarrier, $script, $tree, $base)
	Assert-Test "$base advances to the configured upstream" ($r.Code -eq 0 -and (git -C $main rev-parse $base) -ceq $expected) $r.Text
	Assert-Test "$base merges the same commit into the feature branch" ((git -C $tree symbolic-ref --short HEAD) -ceq 'feature' -and (git -C $tree rev-parse HEAD) -ceq $expected) $r.Text
	foreach ($folder in @($main, $tree) | Select-Object -Unique) {
		Assert-Test "$base restores the index and working file in $folder" ((git -C $folder show :a.txt) -ceq "staged $folder" -and [IO.File]::ReadAllText((Join-Path $folder 'a.txt')) -ceq "working $folder") $r.Text
	}
	Assert-Test "$base leaves the previous stash intact" ((git -C $tree rev-parse refs/stash) -ceq $saved) $r.Text
	if ($mode -eq 'Worktree') {
		$null = Invoke-TestGit -C $tree config branch.feature.remote origin
		$null = Invoke-TestGit -C $tree config branch.feature.merge refs/heads/incoming
		$expected = New-TestUpdate 'other.txt' 'incoming'
		$r = Invoke-TestScript $script @('-WorkDir', $tree) -InputLines @()
		Assert-Test 'plain pull follows the differently named upstream in a narrow clone' ($r.Code -eq 0 -and (git -C $tree rev-parse HEAD) -ceq $expected -and (git -C $tree rev-parse origin/incoming) -ceq $expected) $r.Text
		Assert-Test 'plain pull keeps local changes' ((git -C $tree show :a.txt) -ceq "staged $tree" -and [IO.File]::ReadAllText((Join-Path $tree 'a.txt')) -ceq "working $tree") $r.Text

		$mark = Invoke-TestGit -C $tree rev-parse --path-format=absolute --git-path release-worktree
		[IO.File]::WriteAllText($mark, 'test-release')
		$r = Invoke-TestScript $wrapper @($testBarrier, $script, $tree, $base)
		Assert-Test 'pull main refuses a release worktree' ($r.Code -eq 1 -and $r.Text.Contains('pull main is refused here') -and (git -C $tree rev-parse HEAD) -ceq $expected) $r.Text
	}
}
Complete-Test
