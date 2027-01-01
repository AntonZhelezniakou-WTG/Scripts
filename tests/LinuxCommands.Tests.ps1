# Linux launchers, shell navigation, local Git and CWPump. Use a scratch work volume and a local origin only.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
if (-not $IsLinux) { exit 0 }
$root = New-TestRoot 'LinuxCommands'
$null = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
$install = Join-Path $copy 'Common/wsl-command.sh'
$bin = Join-Path $root 'commands'
$env:PATH = "$bin`:$([IO.Path]::GetDirectoryName($testPwsh)):/usr/bin:/bin"
$env:GIT_ALLOW_PROTOCOL = 'file'
Remove-Item -LiteralPath env:WT_SESSION -ErrorAction SilentlyContinue
$null = & $install --install $bin
Assert-Test 'install the links' ($LASTEXITCODE -eq 0)
$null = & $install --install $bin
Assert-Test 'install a second time' ($LASTEXITCODE -eq 0)
$conflict = Join-Path $root 'existing'
$null = [IO.Directory]::CreateDirectory($conflict)
[IO.File]::WriteAllText("$conflict/clone", 'existing file')
$null = & $install --install $conflict 2>&1
Assert-Test 'keep unrelated files and skip their .ps1 aliases' ($LASTEXITCODE -eq 1 -and [IO.File]::ReadAllText("$conflict/clone") -ceq 'existing file' -and -not (Test-Path "$conflict/clone.ps1"))
foreach ($name in 'branches','clone','commit','create','CWPump','delete','DeleteMerged','drop','fetch','get','pull','PullAll','PullAllSetup','pump','purge','push','repo','sql-browse','sql-connection','sql-database','stash') {
	foreach ($command in @($name, $name.ToLowerInvariant()) | Sort-Object -Unique -CaseSensitive) {
		Assert-Test "resolve $command and $command.ps1" ((Get-Command $command).Source -ceq "$bin/$command" -and (Get-Command "$command.ps1").Source -ceq "$bin/$command.ps1")
	}
}

foreach ($name in 'aa','board','GetWIs','GetWI-Context','ReviewPR') { Assert-Test "resolve $name" ((Get-Command $name).Source -ceq "$bin/$name") }

function Invoke-LinuxCommand {
	param([string]$Name)
	$lines = @(& "$bin/$Name" @args 2>&1)
	[pscustomobject]@{ Code = $LASTEXITCODE; Text = ($lines -join "`n") }
}

$source = New-TestRepository "$root/source" -File 'Build.xml' -Text '<Build />'
[IO.File]::WriteAllText("$source/.gitignore", "bin/`nBuildFlags.props`nAGENTS.md`n")
$null = Invoke-TestGit -C $source add .gitignore
$null = Invoke-TestGit -C $source commit -qm ignore
$origin = "$root/local.git"
$null = Invoke-TestGit clone -q --bare $source $origin
$main = "$root/GitHub/WiseTechGlobal/Тест copy"
$navigation = "$copy/Common/wsl-navigation.bash"
Push-Location -LiteralPath $root
try {
	$output = @(& /bin/bash -c 'source "$1"; clone "$2" "$3" -NonInteractive && pwd' bash $navigation $origin $main 2>&1)
	Assert-Test 'clone in Bash enters a path with spaces and Cyrillic letters' ($LASTEXITCODE -eq 0 -and $output[-1] -ceq $main) ($output -join "`n")
	$r = Invoke-LinuxCommand repo.ps1 'тест copy' -Here
	Assert-Test 'repo by name outside githubBase uses the spelling on disk' ($r.Code -eq 0 -and $r.Text -ceq $main) $r.Text
	$output = @(& /bin/bash -c 'source "$1"; repo "$2" -Here && pwd' bash $navigation $main 2>&1)
	Assert-Test 'repo returns its location to the calling shell' ($LASTEXITCODE -eq 0 -and $output[-1] -ceq $main) ($output -join "`n")
	$profileTest = Join-Path $root 'check-navigation.ps1'
	[IO.File]::WriteAllText($profileTest, '. $args[0]; repo $args[1] -Here; $PWD.Path')
	$r = Invoke-TestScript $profileTest @("$copy/Common/wsl-navigation.ps1", $main)
	Assert-Test 'repo changes the PowerShell location' ($r.Code -eq 0 -and $r.Text.Split("`n")[-1] -ceq $main) $r.Text
	$r = Invoke-LinuxCommand branches -Branch main -WorkDir $main
	Assert-Test 'branches switches to a local branch' ($r.Code -eq 0) $r.Text
	$r = Invoke-LinuxCommand purge -WorkDir $main
	Assert-Test 'purge keeps the default branch and its fetch setting' ($r.Code -eq 0 -and (git -C $main config --get-all remote.origin.fetch) -ceq '+refs/heads/main:refs/remotes/origin/main') $r.Text
	$r = Invoke-LinuxCommand pull.ps1 --help
	Assert-Test 'pull.ps1 shows help outside a checkout' ($r.Code -eq 0 -and $r.Text.Contains('main') -and $r.Text.Contains('master')) $r.Text
	[IO.File]::WriteAllText("$source/update.txt", 'from origin')
	$null = Invoke-TestGit -C $source add update.txt
	$null = Invoke-TestGit -C $source commit -qm update
	$null = Invoke-TestGit -C $source push -q $origin main
	$nested = "$main/вложенный [1]"
	$null = [IO.Directory]::CreateDirectory($nested)
	$r = Invoke-LinuxCommand pull typo -WorkDir $nested
	Assert-Test 'an invalid pull target cannot update the current branch' ($r.Code -ne 0 -and -not (Test-Path -LiteralPath "$main/update.txt")) $r.Text
	$r = Invoke-LinuxCommand pull -WorkDir $nested
	Assert-Test 'pull updates the checkout from a nested literal path' ($r.Code -eq 0 -and (git -C $main rev-parse HEAD) -ceq (git -C $source rev-parse HEAD)) $r.Text
	$null = [IO.Directory]::CreateDirectory("$main/master")
	$output = @(& /bin/bash -c 'cd "$1" && pull master' bash $main 2>&1)
	Assert-Test 'pull master names a branch even with a folder called master' ($LASTEXITCODE -eq 1 -and ($output -join "`n") -match "Branch 'master' not found locally") ($output -join "`n")
	$r = Invoke-LinuxCommand fetch -WorkDir $main
	Assert-Test 'fetch reads the local branches' ($r.Code -eq 0 -and $r.Text.Contains('fetch main')) $r.Text
	$output = @(& /bin/bash -c 'cd "$1" && get repository' bash $main 2>&1)
	Assert-Test 'get keeps its list outside the scripts' ($LASTEXITCODE -eq 0 -and $output[-1] -ceq $main -and (Test-Path "$env:XDG_STATE_HOME/Scripts/get/Repositories.json")) ($output -join "`n")
	[IO.File]::Delete("$main/.repo.json")
	$null = Invoke-TestGit -C $main branch old
	$output = @(& /bin/bash -c 'cd "$1" && delete old -NonInteractive; delete missing' bash $main 2>&1)
	Assert-Test 'delete names a branch' ($LASTEXITCODE -ne 0 -and ($output -join "`n").Contains('missing')) ($output -join "`n")
	foreach ($cmd in 'delete', 'drop', 'fetch', 'get') {
		$r = Invoke-LinuxCommand $cmd --help
		Assert-Test "$cmd shows its usage" ($r.Code -eq 0 -and $r.Text.StartsWith("Usage: $cmd")) $r.Text
	}
	# The settings of the computer: the file gets the name and the arguments, and gives the paths.
	$settings = Join-Path $root 'config/Scripts'
	$null = [IO.Directory]::CreateDirectory($settings)
	$other = Join-Path $root 'paths.json'
	[IO.File]::WriteAllText($other, (ConvertTo-Json @{ githubBase = "$root/other"; worktreeBase = "$root/other-wt"; defaultOwner = 'Test' }))
	[IO.File]::WriteAllText("$settings/env.sh", "echo `"`$name `$#`" > '$root/settings.txt'`nexport SCRIPTS_PATHS='$other'`n")
	$env:XDG_CONFIG_HOME = Join-Path $root 'config'
	try {
		$r = Invoke-LinuxCommand create -NonInteractive -WorkDir $main -BranchName Other
		Assert-Test 'the settings of the computer give the folders' ($r.Code -eq 0 -and [IO.Directory]::Exists("$root/other-wt/Тест copy/AEM_Other") -and [IO.File]::ReadAllText("$root/settings.txt").Trim() -ceq 'create 5') $r.Text
	} finally {
		Remove-Item -LiteralPath env:XDG_CONFIG_HOME
	}
	$check = Join-Path $root 'check-platform.ps1'
	[IO.File]::WriteAllText($check, '. $args[0]; function Test-WslSystem { $false }; ConvertTo-WindowsPath "/a b"; ConvertTo-LinuxPath "/c"')
	$r = Invoke-TestScript $check @("$copy/Common/Platform.ps1")
	Assert-Test 'Linux without Windows keeps its paths' ($r.Code -eq 0 -and $r.Text.Trim() -ceq "/a b`n/c") $r.Text
	foreach ($cmd in 'commit', 'push', 'stash') {
		$r = Invoke-LinuxCommand $cmd -WorkDir $main
		Assert-Test "$cmd handles a clean checkout" ($r.Code -eq 0 -and $r.Text -match 'No changes|Nothing to push') $r.Text
	}
	$r = Invoke-LinuxCommand stash list -WorkDir $main
	Assert-Test 'stash list handles an empty list' ($r.Code -eq 0) $r.Text
	$r = Invoke-TestScript "$copy/create.ps1" @('-NonInteractive', '-WorkDir', $main, '-BranchName', 'Sample')
	$tree = "$root/wt/Тест copy/AEM_Sample"
	Assert-Test 'create makes a Linux worktree' ($r.Code -eq 0 -and [IO.Directory]::Exists($tree)) $r.Text
	$r = Invoke-LinuxCommand create -NonInteractive -WorkDir $main -BranchName Sample
	Assert-Test 'create reports the existing worktree and exit code 2' ($r.Code -eq 2 -and ($r.Text.Split("`n")[-1] | ConvertFrom-Json).path -ceq $tree) $r.Text

	$null = [IO.Directory]::CreateDirectory("$main/bin")
	$null = [IO.Directory]::CreateSymbolicLink("$main/Bin", 'bin')
	[IO.File]::WriteAllText("$main/bin/out.txt", 'built')
	[IO.File]::WriteAllText("$main/AGENTS.md", 'instructions')
	[IO.File]::WriteAllText("$main/BuildFlags.props", 'flags')
	$r = Invoke-LinuxCommand cwpump -WorkDir $tree -WhatIf -Rescan
	Assert-Test 'CWPump preview writes nothing' ($r.Code -eq 0 -and $r.Text.Contains("$main/bin") -and -not (Test-Path "$tree/bin") -and -not (Test-Path "$tree/AGENTS.md")) $r.Text
	$r = Invoke-LinuxCommand CWPump -WorkDir $tree
	Assert-Test 'CWPump copies output, Bin alias, flags and instructions' ($r.Code -eq 0 -and (Test-Path "$tree/Bin/out.txt") -and (Test-Path "$tree/BuildFlags.props") -and (Test-Path "$tree/AGENTS.md")) $r.Text
	[IO.File]::WriteAllText("$tree/bin/out.txt", 'newer')
	[IO.File]::WriteAllText("$tree/AGENTS.md", 'tracked')
	$null = Invoke-TestGit -C $tree add -f AGENTS.md
	[IO.File]::WriteAllText("$main/AGENTS.md", 'changed')
	$r = Invoke-LinuxCommand CWPump -WorkDir $tree -Verify
	Assert-Test 'CWPump keeps newer output and tracked files' ($r.Code -eq 0 -and [IO.File]::ReadAllText("$tree/bin/out.txt") -ceq 'newer' -and [IO.File]::ReadAllText("$tree/AGENTS.md") -ceq 'tracked') $r.Text
	$r = Invoke-LinuxCommand CWPump -WorkDir $tree -Force
	Assert-Test 'CWPump -Force refreshes the output only' ($r.Code -eq 0 -and [IO.File]::ReadAllText("$tree/bin/out.txt") -ceq 'built' -and [IO.File]::ReadAllText("$tree/AGENTS.md") -ceq 'tracked') $r.Text
	$null = [IO.Directory]::CreateSymbolicLink("$tree/bin/linked", $source)
	[IO.File]::WriteAllText("$main/bin/out.txt", 'different')
	$r = Invoke-LinuxCommand CWPump -WorkDir $tree -Force
	Assert-Test 'CWPump skips a destination with a linked folder' ($r.Code -eq 0 -and $r.Text.Contains('Skipped link at bin') -and [IO.File]::ReadAllText("$tree/bin/out.txt") -ceq 'built') $r.Text
	$r = Invoke-LinuxCommand CWPump -WorkDir $main
	Assert-Test 'CWPump refuses the source checkout' ($r.Code -eq 1 -and $r.Text.Contains('linked worktree')) $r.Text

	# Save part of one file in the index. Select a second file with literal brackets.
	$review = New-TestRepository "$root/review" -File 'part.txt' -Text 'first'
	[IO.File]::WriteAllText("$review/part.txt", 'staged')
	$null = Invoke-TestGit -C $review add part.txt
	[IO.File]::WriteAllText("$review/part.txt", 'working')
	[IO.File]::WriteAllText("$review/привет [1].txt", 'selected')
	$wrapper = Join-Path $root 'check-selection.ps1'
	[IO.File]::WriteAllText($wrapper, @'
param($Barrier, $Copy, $Folder, $Choice)
$ErrorActionPreference = 'Stop'
. $Barrier
. "$Copy/Common/common.ps1"
Set-Location -LiteralPath $Folder
function global:Select-TestFiles {
	if ($Choice -eq 'cancel') { return }
	''
	$input | Where-Object { $_.EndsWith("`tпривет [1].txt") }
}
Set-Alias fzf Select-TestFiles -Scope Global
Invoke-GitFileReview commit {
	git commit -qm selection
	if ($LASTEXITCODE) { throw 'Cannot commit the test selection.' }
}
'@)
	$r = Invoke-TestScript $wrapper @($testBarrier, $copy, $review, 'cancel')
	Assert-Test 'cancel preserves the index' ($r.Code -eq 0 -and $r.Text.Contains('Cancelled') -and (git -C $review show :part.txt) -ceq 'staged' -and (git -C $review diff --cached --name-only) -ceq 'part.txt') $r.Text
	$r = Invoke-TestScript $wrapper @($testBarrier, $copy, $review, 'select')
	Assert-Test 'commit only the selected literal path' ($r.Code -eq 0 -and (git -C $review show 'HEAD:привет [1].txt') -ceq 'selected' -and (git -C $review show HEAD:part.txt) -ceq 'first') $r.Text
	Assert-Test 'keep both versions of the unselected file' ((git -C $review show :part.txt) -ceq 'staged' -and [IO.File]::ReadAllText("$review/part.txt") -ceq 'working' -and (git -C $review status --short) -ceq 'MM part.txt')
} finally {
	Pop-Location
}
Complete-Test
