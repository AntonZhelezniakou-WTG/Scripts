# DeleteMerged: the merged branches of a repository and the branches that origin does not have in its list, and their
# deletion with delete.ps1, in this console or in a tab, also without a person. One scratch bare origin, a main copy in
# the scratch githubBase, and its worktrees in the scratch worktreeBase of a copy of the scripts; each branch shows one
# case. A wrapper loads the barrier first and replaces GitHub (the pull requests of the branches), the console check, the
# list, the question, the key, the terminal, and the tab.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'DeleteMerged'
$null = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
$env:DM_TEST_PRS = Join-Path $root 'prs.json'
$env:DM_TEST_SEEN = Join-Path $root 'seen.txt'
$env:DM_TEST_LINES = Join-Path $root 'lines.txt'
$env:DM_TEST_TABS = Join-Path $root 'tabs.jsonl'

$runner = Join-Path $root 'run.ps1'
[IO.File]::WriteAllText($runner, (@(
	"`$ErrorActionPreference = 'Stop'"
	". '$($testBarrier.Replace("'", "''"))'"
	# GitHub: the pull requests of prs.json by the name of the branch, in the form of the answer to the GraphQL request.
	'function global:Invoke-TestGitHubApi {'
	'	param([string[]]$Arguments, [string]$What)'
	'	$request = [IO.File]::ReadAllText($Arguments[2]) | ConvertFrom-Json'
	'	$map = [IO.File]::ReadAllText($env:DM_TEST_PRS) | ConvertFrom-Json -AsHashtable'
	'	$repository = [ordered]@{}'
	'	foreach ($p in $request.variables.PSObject.Properties) { if ($p.Name -match ''^h(\d+)$'') { $repository["b$($Matches[1])"] = @{ nodes = @(if ($map.ContainsKey($p.Value)) { $map[$p.Value] }) } } }'
	'	@{ data = @{ repository = $repository } } | ConvertTo-Json -Depth 10 | ConvertFrom-Json'
	'}'
	'Set-Alias Invoke-GitHubApi Invoke-TestGitHubApi -Scope Global'
	'function global:Get-TestGitHubName { ''WiseTechGlobal/Repo'' }'
	'Set-Alias Get-OriginGitHubName Get-TestGitHubName -Scope Global'
	'function global:Test-TestConsole { $env:DM_TEST_CONSOLE -eq ''1'' }'
	'Set-Alias Test-DeleteMergedConsole Test-TestConsole -Scope Global'
	'function global:Select-TestBranches {'
	'	param([object[]]$Items)'
	'	[IO.File]::WriteAllLines($env:DM_TEST_SEEN, [string[]]@($Items | ForEach-Object { "$($_.Key)|$($_.Selected)" }))'
	# The lines that fzf would get, with their colors.
	'	[IO.File]::WriteAllLines($env:DM_TEST_LINES, [string[]](Get-MergedListLines $Items).Lines)'
	'	if ($env:DM_TEST_PICK -eq ''cancel'') { return $null }'
	'	, @($env:DM_TEST_PICK -split '','')'
	'}'
	'Set-Alias Select-MergedBranches Select-TestBranches -Scope Global'
	# A person answers yes; a run without a person gets the answer of -Unattended, as from Confirm-Action.
	'function global:Confirm-TestAction {'
	'	param([string]$Message, $Color, $Unattended)'
	'	if ($UnattendedRun) { if (-not $Unattended) { throw "No answer: $Message" }; Write-Host "$Message $Unattended"; return $Unattended -eq ''Yes'' }'
	'	Write-Host "$Message yes"; $true'
	'}'
	'Set-Alias Confirm-Action Confirm-TestAction -Scope Global'
	'function global:Wait-TestKey { }'
	'Set-Alias Wait-AnyKey Wait-TestKey -Scope Global'
	# The terminal: a path that nothing starts, and a tab that only records its command.
	'function global:Get-TestTerminal { $env:DM_TEST_TERMINAL }'
	'Set-Alias Get-TerminalProgram Get-TestTerminal -Scope Global'
	'function global:Open-TestTab {'
	'	param([string]$Terminal, [string]$Title, [string]$Directory, [string[]]$Command, [string]$TabColor)'
	'	[IO.File]::AppendAllText($env:DM_TEST_TABS, (ConvertTo-Json -Compress @{ title = $Title; directory = $Directory; command = @($Command) }) + "`n")'
	'	$global:LASTEXITCODE = [int]$env:DM_TEST_TAB_CODE'
	'}'
	'Set-Alias Open-TerminalTab Open-TestTab -Scope Global'
	# The menu of branches: it records the arguments of each fzf call, presses Alt+D first, and then Esc.
	'if ($env:DM_TEST_FZF) {'
	'	function global:Invoke-TestFzf {'
	'		$null = @($input)'
	'		[IO.File]::AppendAllText($env:DM_TEST_FZF, ($args -join '' '') + "`n")'
	'		$calls = @(Get-Content -LiteralPath $env:DM_TEST_FZF).Count'
	'		$global:LASTEXITCODE = 0'
	'		if ($calls -eq 1) { ''''; ''alt-d'' } else { ''''; ''esc'' }'
	'	}'
	'	Set-Alias fzf Invoke-TestFzf -Scope Global'
	'}'
	'if ($env:DM_TEST_CWD) { Set-Location -LiteralPath $env:DM_TEST_CWD }'
	'$script = $args[0]; $rest = @($args | Select-Object -Skip 1)'
	'& $script @rest'
	'exit $LASTEXITCODE'
) -join "`n"))

function Get-Commit { param([string]$Path, [string]$Ref = 'HEAD') "$(git -C $Path rev-parse $Ref)" }
function New-Commit {
	param([string]$Path, [string]$Name)
	[IO.File]::WriteAllText((Join-Path $Path "$Name.txt"), "$Name`n")
	$null = Invoke-TestGit -C $Path add -A
	$null = Invoke-TestGit -C $Path commit -q -m $Name
	Get-Commit $Path
}
# A commit after origin/master on a branch without a checkout.
function New-BranchCommit {
	param([string]$Branch, [string]$Message)
	$tree = Get-Commit $main 'origin/master^{tree}'
	$commit = "$(Invoke-TestGit -C $main commit-tree $tree -p origin/master -m $Message)".Trim()
	$null = Invoke-TestGit -C $main branch $Branch $commit
	$commit
}
function New-Worktree {
	param([string]$Branch, [string]$Folder)
	$path = Join-Path $wt $Folder
	$null = Invoke-TestGit -C $main worktree add -q -b $Branch $path origin/master
	[pscustomobject]@{ Path = $path; Tip = (New-Commit $path $Folder) }
}
function New-PullRequest {
	param([int]$Number, [string]$State, [string]$Head, [string]$Base = 'master', [switch]$Cross)
	[ordered]@{ number = $Number; state = $State; isCrossRepository = [bool]$Cross; headRefOid = $Head; baseRefName = $Base; commits = @{ nodes = @(@{ commit = @{ oid = $Head } }) } }
}
function Invoke-DeleteMerged {
	param([string[]]$Arguments, [string]$Pick, [string]$Cwd, [switch]$Console, [string]$Terminal)
	$env:DM_TEST_PICK = $Pick
	$env:DM_TEST_CWD = $Cwd
	$env:DM_TEST_CONSOLE = if ($Console) { '1' } else { '0' }
	$env:DM_TEST_TERMINAL = $Terminal
	Invoke-TestScript $runner (@((Join-Path $copy 'DeleteMerged.ps1')) + @($Arguments))
}
function Test-Branch { param([string]$Name) "$(git -C $main for-each-ref --format=x "refs/heads/$Name")" -eq 'x' }
function Test-Listed { param([string]$Text, [string]$Mark, [string]$Branch, [string]$Pattern = '') $Text -match "(?m)^\s+\[$Mark\] $([regex]::Escape($Branch))\s.*$Pattern" }
function Get-LinePosition { param([string]$Text, [string]$Branch) ([regex]::Match($Text, "(?m)^\s+\[.\] $([regex]::Escape($Branch))\s")).Index }
$localTitle = 'Not merged, and origin does not have them'

# Origin with master, a second clone for a merge commit, and the main copy.
$origin = Join-Path $root 'origin.git'
$null = Invoke-TestGit init -q --bare -b master $origin
$source = New-TestRepository (Join-Path $root 'source') -Branch master
$null = Invoke-TestGit -C $source push -q $origin master
$main = Join-Path $root 'GitHub\WiseTechGlobal\Repo'
$null = Invoke-TestGit clone -q --single-branch -b master $origin $main
Set-TestRepositoryConfig $main
$wt = Join-Path $root 'wt\Repo'

# fresh: made from master, without a commit of its own.
$null = Invoke-TestGit -C $main branch fresh
# merged-ff: a commit of its own; master of origin moved to it with a fast-forward.
$null = Invoke-TestGit -C $main switch -q -c merged-ff
$null = New-Commit $main 'ff'
$null = Invoke-TestGit -C $main push -q origin merged-ff:master
# merged-merge: a commit that came into master of origin with a merge commit; the branch here only points at it.
$null = Invoke-TestGit -C $source pull -q --ff-only $origin master
$null = Invoke-TestGit -C $source switch -q -c side
$side = New-Commit $source 'side'
$null = Invoke-TestGit -C $source switch -q master
$null = Invoke-TestGit -C $source merge -q --no-ff side -m 'Merge side'
$null = Invoke-TestGit -C $source push -q $origin master
$null = Invoke-TestGit -C $main fetch -q origin master
$null = Invoke-TestGit -C $main branch merged-merge $side
# maincopy: the main copy is on it; its pull request is merged.
$null = Invoke-TestGit -C $main switch -q -c maincopy origin/master
$mainCopyTip = New-Commit $main 'maincopy'

$squash = New-Worktree 'squash' 'squash'
$null = Invoke-TestGit -C $main config branch.squash.ediprodJob WI01234567
$dirty = New-Worktree 'dirty' 'dirty'
[IO.File]::WriteAllText((Join-Path $dirty.Path 'wip.txt'), "wip`n")
$here = New-Worktree 'here' 'here'
$tabbed = New-Worktree 'tabbed' 'tabbed'
# A patch to a release branch, without the mark of Patchback: the worktree stays.
$release = New-Worktree 'qgl-patcher/T/R1/WI1' 'R1'
$open = New-BranchCommit 'open' 'open'
$fork = New-BranchCommit 'fork' 'fork'
$unmerged = New-BranchCommit 'unmerged' 'unmerged'
# Origin has them: they are not in the second part.
$null = Invoke-TestGit -C $main push -q origin fork unmerged
# Origin does not have them: never pushed, a closed pull request, an upstream of the same name, and a worktree.
$null = New-BranchCommit 'localonly' 'localonly'
$closed = New-BranchCommit 'closedpr' 'closedpr'
$null = New-BranchCommit 'gone' 'gone'
$null = Invoke-TestGit -C $main config branch.gone.remote origin
$null = Invoke-TestGit -C $main config branch.gone.merge refs/heads/gone
$localWt = New-Worktree 'localwt' 'localwt'

$prs = @{
	squash = @(New-PullRequest 1 MERGED $squash.Tip)
	dirty = @(New-PullRequest 2 MERGED $dirty.Tip)
	here = @(New-PullRequest 3 MERGED $here.Tip)
	tabbed = @(New-PullRequest 4 MERGED $tabbed.Tip)
	'qgl-patcher/T/R1/WI1' = @(New-PullRequest 5 MERGED $release.Tip 'releases/R1')
	maincopy = @(New-PullRequest 6 MERGED $mainCopyTip)
	# An open pull request of the branch after a merged one: the branch is in use.
	open = @((New-PullRequest 8 OPEN $open), (New-PullRequest 7 MERGED $open))
	# A merged pull request from a fork with a branch of the same name.
	fork = @(New-PullRequest 9 MERGED $fork -Cross)
	closedpr = @(New-PullRequest 10 CLOSED $closed)
}
[IO.File]::WriteAllText($env:DM_TEST_PRS, (ConvertTo-Json $prs -Depth 10))

$case = 'the list'
$r = Invoke-DeleteMerged @('-WhatIf') -Cwd $here.Path
$t = $r.Text
Assert-Test "$case`: WhatIf ends with 0 and deletes nothing" ($r.Code -eq 0 -and $t -match 'WhatIf: nothing is deleted' -and (Test-Branch 'squash') -and (Test-Path -LiteralPath $squash.Path)) "exit $($r.Code) :: $t"
Assert-Test "$case`: a merged pull request, a fast-forward, and a merge commit are marked" ((Test-Listed $t 'x' 'squash' 'PR #1 merged into master') -and (Test-Listed $t 'x' 'merged-ff' 'in origin/master') -and (Test-Listed $t 'x' 'merged-merge' 'in origin/master') -and (Test-Listed $t 'x' 'tabbed' ([regex]::Escape($tabbed.Path)))) $t
Assert-Test "$case`: a branch without own commits, with changes, or of the main copy is not marked" ((Test-Listed $t ' ' 'fresh' 'no own commits') -and (Test-Listed $t ' ' 'dirty' '1 changes') -and (Test-Listed $t ' ' 'maincopy' 'main copy: switches to master')) $t
Assert-Test "$case`: the worktree of a patch to a release branch stays" (Test-Listed $t 'x' 'qgl-patcher/T/R1/WI1' 'release worktree .* of releases/R1: stays, HEAD detached') $t
Assert-Test "$case`: the worktree of the current folder is not in the list" ($t -match 'here: the current folder is in its worktree' -and -not (Test-Listed $t '.' 'here')) $t
Assert-Test "$case`: an open pull request, a pull request of a fork, and an unmerged branch on origin are not in the list" (-not (Test-Listed $t '.' 'open') -and -not (Test-Listed $t '.' 'fork') -and -not (Test-Listed $t '.' 'unmerged')) $t
Assert-Test "$case`: the branches that origin does not have are not marked, with their reason, commits, and age" ((Test-Listed $t ' ' 'localonly' 'never pushed .*\[1 commit not in origin/master, last commit today\]') -and (Test-Listed $t ' ' 'closedpr' 'PR #10 closed') -and (Test-Listed $t ' ' 'gone' 'deleted on origin') -and (Test-Listed $t ' ' 'localwt' ([regex]::Escape($localWt.Path)))) $t
$titleAt = $t.IndexOf($localTitle)
Assert-Test "$case`: the branches that origin does not have come after the merged ones" ($titleAt -gt 0 -and (Get-LinePosition $t 'squash') -lt $titleAt -and (Get-LinePosition $t 'fresh') -lt $titleAt -and (Get-LinePosition $t 'localonly') -gt $titleAt -and (Get-LinePosition $t 'localwt') -gt $titleAt) $t

$case = 'a run without a console'
$r = Invoke-DeleteMerged -Cwd $main
Assert-Test "$case`: ends with 1 and deletes nothing" ($r.Code -eq 1 -and $r.Text -match 'needs a console' -and $r.Text -match '-NonInteractive deletes' -and (Test-Branch 'squash')) "exit $($r.Code) :: $($r.Text)"

$case = 'deletion in this console'
$r = Invoke-DeleteMerged -Console -Cwd $main -Pick 'squash,merged-ff,merged-merge,maincopy,qgl-patcher/T/R1/WI1,here,closedpr'
$seen = @(Get-Content -LiteralPath $env:DM_TEST_SEEN)
Assert-Test "$case`: the list has the marks of the cases" ($seen -contains 'squash|True' -and $seen -contains 'fresh|False' -and $seen -contains 'maincopy|False' -and $seen -contains 'here|True' -and $seen -contains 'dirty|False' -and $seen -contains 'localonly|False' -and $seen -contains 'localwt|False') ($seen -join '; ')
$lines = @(Get-Content -LiteralPath $env:DM_TEST_LINES -Encoding utf8)
$esc = [char]27
$lineOf = { param([string]$Key) [array]::FindIndex([string[]]$lines, [Predicate[string]] { param($l) $l.EndsWith("`t$Key") }) }
$titleLine = [array]::FindIndex([string[]]$lines, [Predicate[string]] { param($l) $l.Contains($localTitle) })
Assert-Test "$case`: worktrees are cyan and the main copy is yellow, as in the list of branches" ($lines[(& $lineOf 'squash')].StartsWith("$esc[96msquash") -and $lines[(& $lineOf 'localwt')].StartsWith("$esc[96mlocalwt") -and $lines[(& $lineOf 'maincopy')].StartsWith("$esc[1m$esc[93mmaincopy") -and $lines[(& $lineOf 'fresh')].StartsWith('fresh')) ($lines -join ' | ')
Assert-Test "$case`: a line without a key comes before the branches that origin does not have" ($titleLine -gt (& $lineOf 'squash') -and $titleLine -lt (& $lineOf 'localonly') -and $lines[$titleLine].EndsWith("`t")) ($lines -join ' | ')
Assert-Test "$case`: the question tells which commits go" ($r.Text -match 'Origin does not have 1 of them' -and $r.Text -match 'closedpr: 1 commit') $r.Text
Assert-Test "$case`: the chosen branches go, the others stay" ($r.Code -eq 0 -and -not (Test-Branch 'squash') -and -not (Test-Branch 'merged-ff') -and -not (Test-Branch 'merged-merge') -and -not (Test-Branch 'maincopy') -and -not (Test-Branch 'here') -and -not (Test-Branch 'qgl-patcher/T/R1/WI1') -and -not (Test-Branch 'closedpr') -and (Test-Branch 'fresh') -and (Test-Branch 'dirty') -and (Test-Branch 'tabbed') -and (Test-Branch 'open') -and (Test-Branch 'localonly')) "exit $($r.Code) :: $($r.Text)"
Assert-Test "$case`: the worktrees go with their settings" (-not (Test-Path -LiteralPath $squash.Path) -and -not (Test-Path -LiteralPath $here.Path) -and -not (git -C $main config --get branch.squash.ediprodJob) -and -not (@(git -C $main worktree list) -match 'squash')) "$(@(git -C $main worktree list) -join '; ')"
Assert-Test "$case`: the main copy stays and goes to master" ((Test-Path -LiteralPath (Join-Path $main 'a.txt')) -and "$(git -C $main branch --show-current)" -eq 'master') "$(git -C $main branch --show-current)"
Assert-Test "$case`: the release worktree stays with a detached HEAD at the patch" ((Test-Path -LiteralPath (Join-Path $release.Path 'R1.txt')) -and -not "$(git -C $release.Path branch --show-current)" -and (Get-Commit $release.Path) -eq $release.Tip) "$(git -C $release.Path status -sb)"

$case = 'a tab that does not open'
$env:DM_TEST_TAB_CODE = '3'
$r = Invoke-DeleteMerged -Console -Cwd $main -Pick 'tabbed' -Terminal 'C:\fake\wt.exe'
$env:DM_TEST_TAB_CODE = ''
Remove-Item -LiteralPath $env:DM_TEST_TABS -ErrorAction SilentlyContinue
Assert-Test "$case`: the branch counts as not deleted" ($r.Code -eq 1 -and $r.Text -match 'could not open the tab that deletes the worktree: tabbed' -and $r.Text -match '1 branches were not deleted' -and (Test-Branch 'tabbed')) "exit $($r.Code) :: $($r.Text)"

$case = 'deletion of a worktree in a tab'
$r = Invoke-DeleteMerged -Console -Cwd $main -Pick 'tabbed' -Terminal 'C:\fake\wt.exe'
$tabs = @(Get-Content -LiteralPath $env:DM_TEST_TABS -ErrorAction SilentlyContinue | ForEach-Object { $_ | ConvertFrom-Json })
$command = if ($tabs.Count -eq 1) { @($tabs[0].command) } else { @() }
Assert-Test "$case`: one tab runs delete with -Yes, and the worktree is still there" ($r.Code -eq 0 -and $tabs.Count -eq 1 -and $tabs[0].title -eq 'delete: tabbed' -and $command -contains '-InNewTab' -and $command -contains '-Yes' -and $command[[array]::IndexOf($command, '-Target') + 1] -eq 'tabbed' -and (Test-Branch 'tabbed') -and (Test-Path -LiteralPath $tabbed.Path)) "exit $($r.Code) :: tabs $($tabs.Count) :: $($command -join ' ') :: $($r.Text)"
$file = [array]::IndexOf($command, '-File')
if ($file -ge 0) {
	$env:DM_TEST_TERMINAL = ''
	$env:DM_TEST_CWD = $main
	$r = Invoke-TestScript $runner @($command | Select-Object -Skip ($file + 1))
	Assert-Test "$case`: the command of the tab deletes the worktree and the branch" ($r.Code -eq 0 -and -not (Test-Branch 'tabbed') -and -not (Test-Path -LiteralPath $tabbed.Path)) "exit $($r.Code) :: $($r.Text)"
}

$case = 'a non-interactive run'
$niWt = New-Worktree 'ni-wt' 'ni-wt'
$niDirty = New-Worktree 'ni-dirty' 'ni-dirty'
[IO.File]::WriteAllText((Join-Path $niDirty.Path 'wip.txt'), "wip`n")
$prs['ni-wt'] = @(New-PullRequest 11 MERGED $niWt.Tip)
$prs['ni-dirty'] = @(New-PullRequest 12 MERGED $niDirty.Tip)
[IO.File]::WriteAllText($env:DM_TEST_PRS, (ConvertTo-Json $prs -Depth 10))
$tabsBefore = @(Get-Content -LiteralPath $env:DM_TEST_TABS -ErrorAction SilentlyContinue).Count
$r = Invoke-DeleteMerged @('-NonInteractive') -Cwd $main -Terminal 'C:\fake\wt.exe'
$tabsAfter = @(Get-Content -LiteralPath $env:DM_TEST_TABS -ErrorAction SilentlyContinue).Count
Assert-Test "$case`: deletes the marked branches in this console, without a tab" ($r.Code -eq 0 -and -not (Test-Branch 'ni-wt') -and -not (Test-Path -LiteralPath $niWt.Path) -and $tabsAfter -eq $tabsBefore) "exit $($r.Code) :: tabs $tabsBefore -> $tabsAfter :: $($r.Text)"
Assert-Test "$case`: the other branches stay" ((Test-Branch 'ni-dirty') -and (Test-Branch 'fresh') -and (Test-Branch 'dirty') -and (Test-Branch 'localonly') -and (Test-Branch 'localwt') -and (Test-Branch 'gone')) $r.Text
$r = Invoke-DeleteMerged @('-NonInteractive', '-Branch', 'ni-dirty,localonly,nosuch') -Cwd $main
Assert-Test "$case`: -Branch keeps changes, the commits of a branch that origin does not have, and counts an unknown name" ($r.Code -eq 3 -and (Test-Branch 'ni-dirty') -and (Test-Path -LiteralPath (Join-Path $niDirty.Path 'wip.txt')) -and (Test-Branch 'localonly') -and $r.Text -match 'localonly stays: origin does not have it' -and $r.Text -match '-Branch: .*nosuch') "exit $($r.Code) :: $($r.Text)"

$case = 'delete of the branch of the main copy'
$null = Invoke-TestGit -C $main switch -q -c again origin/master
$r = Invoke-TestScript $runner @((Join-Path $copy 'delete.ps1'), '-WorkDir', $main, '-Target', 'again', '-Yes')
Assert-Test "$case`: delete switches the main copy and keeps its folder" ($r.Code -eq 0 -and -not (Test-Branch 'again') -and (Test-Path -LiteralPath (Join-Path $main 'a.txt')) -and "$(git -C $main branch --show-current)" -eq 'master') "exit $($r.Code) :: $($r.Text)"

$case = 'the list of branches'
# br-ff: a commit of its own, which master of origin got with a fast-forward.
$null = Invoke-TestGit -C $main switch -q -c br-ff origin/master
$null = New-Commit $main 'br-ff'
$null = Invoke-TestGit -C $main push -q origin br-ff:master
$null = Invoke-TestGit -C $main switch -q master
$env:DM_TEST_FZF = Join-Path $root 'fzf.txt'
$env:DM_TEST_PICK = 'br-ff'
$env:DM_TEST_CONSOLE = '1'
$env:DM_TEST_CWD = $main
$env:DM_TEST_TERMINAL = ''
$r = Invoke-TestScript $runner @((Join-Path $copy 'branches.ps1'), '-WorkDir', $main)
$env:DM_TEST_FZF = ''
$calls = @(Get-Content -LiteralPath (Join-Path $root 'fzf.txt') -ErrorAction SilentlyContinue)
Assert-Test "$case`: Alt+D starts DeleteMerged, and then the list of branches comes back" ($r.Code -eq 0 -and $calls.Count -eq 2 -and $calls[0] -match '--expect=\S*alt-d' -and $calls[0] -match 'Alt\+D=delete merged' -and -not (Test-Branch 'br-ff') -and (Test-Branch 'fresh')) "exit $($r.Code) :: fzf $($calls.Count): $($calls -join ' | ') :: $($r.Text)"

Complete-Test
