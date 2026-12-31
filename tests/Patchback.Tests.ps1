# Patchback.ps1: the task that is not a manual patch, the plan of -WhatIf (which changes nothing), the check-in that you
# select or that the notes of the task of DAT name, a new patch (the release worktree, its mark, the patch branch, the
# conflict, patchback.json, and one Claude pane), a patch that continues (a new session, a session that resumes, and a
# session that another process runs), a release worktree with changes or in use, an existing clean worktree on another
# branch, a finished patch, a merged patch pull request of the check-in (it stops the run) and an open one (the patch
# replaces it), a bin sync that fails and the run after it, a pull request with commits of DAT, -NoSync, a branch that
# exists, a check-in of two repositories (you select one), a repository without cwsync and without a clone (Glow: a clone
# of its bare origin, no bin sync, and the build2 command of its Build.xml target), origin/HEAD after a release bin sync
# that did not end, and the guard of pump, CWPump, and pull master in a release worktree.
# A scratch copy of the scripts, whose child scripts that reach ediProd or GitHub stop with an error; create.ps1 of the
# copy makes the patch branch. The clone githubBase\WiseTechGlobal\CargoWise of the root has a local bare origin with
# master, the release branch releases/CW20990101, which changes the line that the first check-in changes, and three
# check-ins of master with the heads of their pull requests (refs/pull/<n>/head). Paths.json of the copy has no baseline:
# git makes the release worktree. A wrapper script in the root dot-sources the barrier (TestBarrier.ps1) and sets global
# aliases for the terminal and the division of the tab, the ediProd session and reads (Read-WorkTask,
# Get-PaveWorkflowTasks, Read-PaveTaskNotes, Get-PaveODataRecords), the Crikey reads, the GitHub reads, TakeTask, the
# background commands (GetContext and GetPR), and Sync-ReleaseBin: no test runs cwsync, edi, or TakeTask. The stubs take
# their data from the JSON file of PATCH_FIXTURE and record their calls in PATCH_LOG. The panes do not run. The last part
# runs Sync-ReleaseBin of the copy itself, with a replacement of Resolve-CwSync that gives a script that records its
# arguments, and of the wait for a cwsync process. That part takes the lock of the release bin sync of the computer: a
# real sync that runs at that time makes it wait.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'Patchback'
$environment = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
# The scratch folders of the clones and of the worktrees, without a baseline. Copy-TestScripts means to write this file,
# but its variable for the content is its parameter Paths, a list of texts, so its file has no folders.
$scratchPaths = [ordered]@{ githubBase = (Join-Path $root 'GitHub'); worktreeBase = (Join-Path $root 'wt'); defaultOwner = 'WiseTechGlobal'; ownerAliases = @(); worktreeAliases = @(); wtExtraFolders = @(); baselines = @() }
[IO.File]::WriteAllText((Join-Path $copy $testPathsFile), (ConvertTo-Json $scratchPaths -Depth 5))
$config = Join-Path $root 'ediProd.toml'
Set-Content -LiteralPath $config -Value 'staff = "AEM"' -Encoding utf8
$env:PATCH_LOG = Join-Path $root 'log.txt'
$env:PATCH_FIXTURE = Join-Path $root 'fixture.json'
$env:PATCH_CONTEXT = Join-Path $root 'ctx'
$env:PATCH_COPY = Join-Path $root 'prcopy'
$env:PATCH_GITHUB = Join-Path $root 'GitHub'
$env:PATCH_ORIGINS = Join-Path $root 'origin'
$null = New-Item -ItemType Directory -Force $env:PATCH_CONTEXT, $env:PATCH_COPY
$dash = [char]0x2014

$wrapper = Join-Path $root 'wrapper.ps1'
$stubs = @'
$ErrorActionPreference = 'Stop'
function global:Write-TestLog { param([string]$Text) Add-Content -LiteralPath $env:PATCH_LOG -Value $Text -Encoding utf8 }
function global:Get-TestFixture { [IO.File]::ReadAllText($env:PATCH_FIXTURE) | ConvertFrom-Json -DateKind String }
function global:Get-TestTerminal { 'C:\test\wt.exe' }
function global:Invoke-TestOwnTab { param([string]$Terminal, [string]$Title, [string[]]$Arguments, [string]$Name, [scriptblock]$Waiting) Write-TestLog "Tab $Title :: $(ConvertTo-Json -InputObject @($Arguments) -Compress)"; [pscustomobject]@{ Code = 0; Output = @() } }
function global:Open-TestSession { param([string]$Command, [switch]$NoLogin) [pscustomobject]@{ Test = $true } }
function global:Close-TestSession { param([object]$Session) }
function global:Read-TestTask { param([object]$Session, [string]$TaskId) Write-TestLog "ReadTask $TaskId"; (Get-TestFixture).task }
function global:Get-TestWorkflowTasks { param([object]$Session, [string]$WorkflowId) @((Get-TestFixture).workflowTasks.$WorkflowId | Where-Object { $_ }) }
function global:Read-TestNotes { param([object]$Session, [string]$TaskId, [string]$NotFound, [string]$Command) [string](Get-TestFixture).notes.$TaskId }
function global:Get-TestODataRecords {
	param([object]$Session, [string]$Path, [string]$Filter, [string[]]$Select, [string]$OrderBy, [int]$Top, [string]$What)
	if ($Path -notlike '*/BMWorkflows') { throw "test: an OData read of $Path is not planned." }
	$title = if ($Filter -match "FH_CompletionStatement eq '(.*)'$") { $Matches[1].Replace("''", "'") }
	@((Get-TestFixture).workflows | Where-Object { $_.FH_CompletionStatement -eq $title })
}
function global:New-TestCrikeyClient { $null }
function global:Get-TestCheckIns { param([object]$Client, [uri]$Crikey, [string]$WorkItem) Write-TestLog "CheckIns $WorkItem"; @((Get-TestFixture).checkIns) }
function global:Get-TestCheckInRepositories { param([object]$Client, [uri]$Crikey, [string]$HeaderId) @((Get-TestFixture).repositories.$HeaderId | Where-Object { $_ }) }
function global:Get-TestReleaseBranches { param([object]$Client, [uri]$Crikey, [string]$RepositoryUrl) @((Get-TestFixture).releases) }
function global:Get-TestPullRequestInfo { param([object]$PullRequest) [pscustomobject]@{ Title = [string](Get-TestFixture).pulls."$($PullRequest.Number)".title; Branch = 'feature'; Head = ''; BaseBranch = 'master'; State = 'closed'; Merged = $true; Author = 'test' } }
function global:Invoke-TestGitHubApi {
	param([string[]]$Arguments, [string]$What)
	$fixture = Get-TestFixture
	$path = @($Arguments | Where-Object { $_ -match '^(?:repos|search)/' })[0]
	Write-TestLog "GitHub $path"
	# The commits come as pages, as gh api --paginate --slurp gives them.
	if ($path -match '^repos/[^/]+/[^/]+/pulls/(\d+)/commits') {
		$commits = @($fixture.pulls."$($Matches[1])".commits | ForEach-Object { [pscustomobject]@{ sha = $_.sha; commit = [pscustomobject]@{ message = $_.message } } })
		return , @(, $commits)
	}
	if ($path -eq 'search/issues') { return [pscustomobject]@{ total_count = @($fixture.search).Count; items = @($fixture.search) } }
	if ($path -match '/compare/') { return [pscustomobject]@{ status = $fixture.compare } }
	throw "test: the GitHub request $($Arguments -join ' ') is not planned."
}
function global:Invoke-TestTakeTask { param([string]$TaskId, [string]$Program) Write-TestLog "TakeTask $TaskId $Program" }
function global:Start-TestBackground {
	param([string]$Script, [string[]]$Arguments)
	Write-TestLog "Background $Script $($Arguments -join ' ')"
	$folder = if ($Script -eq 'GetContext.ps1') { $env:PATCH_CONTEXT } else { $env:PATCH_COPY }
	$base = Join-Path ([IO.Path]::GetTempPath()) "agent-$([guid]::NewGuid().ToString('N'))"
	$process = Start-Process (Get-Process -Id $PID).Path -ArgumentList '-NoProfile', '-Command', "Write-Output '$folder'" -RedirectStandardOutput "$base.out" -RedirectStandardError "$base.err" -NoNewWindow -PassThru
	$null = $process.Handle
	[pscustomobject]@{ Process = $process; Output = "$base.out"; Errors = "$base.err" }
}
function global:Sync-TestReleaseBin {
	param([string]$Worktree, [string]$Release, [string]$DefaultBranch)
	Write-TestLog "Sync $Worktree | $Release | $DefaultBranch | on=$(git -C $Worktree symbolic-ref --short HEAD)"
	if ($env:PATCH_SYNC_FAIL) { throw 'test: cwsync could not bring the bin of the release.' }
}
Set-Alias Get-TerminalProgram Get-TestTerminal -Scope Global
Set-Alias Invoke-OwnTabCommand Invoke-TestOwnTab -Scope Global
Set-Alias Open-PaveTaskSession Open-TestSession -Scope Global
Set-Alias Close-GlowSession Close-TestSession -Scope Global
Set-Alias Read-WorkTask Read-TestTask -Scope Global
Set-Alias Get-PaveWorkflowTasks Get-TestWorkflowTasks -Scope Global
Set-Alias Read-PaveTaskNotes Read-TestNotes -Scope Global
Set-Alias Get-PaveODataRecords Get-TestODataRecords -Scope Global
Set-Alias New-CrikeyClient New-TestCrikeyClient -Scope Global
Set-Alias Get-CrikeyCheckIns Get-TestCheckIns -Scope Global
Set-Alias Get-CrikeyCheckInRepositories Get-TestCheckInRepositories -Scope Global
Set-Alias Get-CrikeyReleaseBranches Get-TestReleaseBranches -Scope Global
Set-Alias Get-GitHubPullRequestInfo Get-TestPullRequestInfo -Scope Global
Set-Alias Invoke-GitHubApi Invoke-TestGitHubApi -Scope Global
Set-Alias Invoke-AgentTakeTask Invoke-TestTakeTask -Scope Global
Set-Alias Start-AgentBackground Start-TestBackground -Scope Global
Set-Alias Sync-ReleaseBin Sync-TestReleaseBin -Scope Global
# cwsync of the computer does not count: Linux has none, and PATCH_NO_CWSYNC gives this case.
function global:Resolve-TestCwSync { if (-not $env:PATCH_NO_CWSYNC) { 'cwsync' } }
Set-Alias Resolve-CwSync Resolve-TestCwSync -Scope Global
# A repository without a clone: the clone comes from the bare origin of the test, not from GitHub.
function global:Invoke-TestClone {
	param([string]$Owner, [string]$Name)
	Write-TestLog "Clone $Owner/$Name"
	$path = Join-Path $env:PATCH_GITHUB "$Owner\$Name"
	$null = git clone -q --single-branch (Join-Path $env:PATCH_ORIGINS "$Name.git") $path 2>&1
	if ($LASTEXITCODE) { throw "test: git could not clone $Owner/$Name." }
	$path
}
Set-Alias Invoke-InvestigationClone Invoke-TestClone -Scope Global
'@
# Patchback ends with exit 0, and its trap with exit 1.
Set-Content -LiteralPath $wrapper -Encoding utf8 -Value (@(". '$($testBarrier.Replace("'", "''"))'", $stubs, "& (Join-Path `$PSScriptRoot 'scripts\Patchback.ps1') @args", 'exit $LASTEXITCODE') -join "`n")

# ---- The repositories ----

$release = 'releases/CW20990101'
$origin = Join-Path $root 'origin\CargoWise.git'
$main = Join-Path $root 'GitHub\WiseTechGlobal\CargoWise'
$worktree = Join-Path $root 'wt\CargoWise\releases_CW20990101'
$null = New-Item -ItemType Directory -Force (Split-Path $origin), (Split-Path $main)
$null = Invoke-TestGit init -q --bare -b master $origin
$null = Invoke-TestGit clone -q $origin $main
Set-TestRepositoryConfig $main
function Set-RepoFile { param([string]$Name, [string]$Text) [IO.File]::WriteAllText((Join-Path $main $Name), $Text) }
# Commits all changes of the main copy. Returns the commit.
function Save-RepoCommit { param([string]$Message) $null = Invoke-TestGit -C $main add -A; $null = Invoke-TestGit -C $main commit -q -m $Message; (Invoke-TestGit -C $main rev-parse HEAD).Trim() }
# Makes a check-in: the commits of a pull request on a branch, whose head goes to refs/pull/<n>/head of origin, and their
# squash commit on master. Changes has one script block for each commit of the pull request, with its message. Returns
# Commits (Sha and Message) and Master (the squash commit).
function New-CheckIn {
	param([int]$Number, [string]$Title, [object[]]$Changes)
	$null = Invoke-TestGit -C $main checkout -q -b "pr$Number" master
	$commits = @(foreach ($change in $Changes) {
		& $change.Do
		[ordered]@{ sha = (Save-RepoCommit $change.Message); message = $change.Message }
	})
	$null = Invoke-TestGit -C $main push -q origin "pr$($Number):refs/pull/$Number/head"
	$null = Invoke-TestGit -C $main checkout -q master
	$null = Invoke-TestGit -C $main merge -q --squash "pr$Number"
	$squash = Save-RepoCommit "$Title (#$Number)"
	$null = Invoke-TestGit -C $main push -q origin master
	$null = Invoke-TestGit -C $main branch -q -D "pr$Number"
	[pscustomobject]@{ Commits = $commits; Master = $squash }
}
Set-RepoFile 'a.txt' "one`ntwo`nthree`n"
$null = Save-RepoCommit 'base'
$null = Invoke-TestGit -C $main push -q origin master
$null = Invoke-TestGit -C $main remote set-head origin master
# The release changes the line that the first check-in changes.
$null = Invoke-TestGit -C $main checkout -q -b $release
Set-RepoFile 'a.txt' "one`ntwo of the release`nthree`n"
$null = Save-RepoCommit 'A change of the release'
$null = Invoke-TestGit -C $main push -q origin $release
$null = Invoke-TestGit -C $main checkout -q master
$null = Invoke-TestGit -C $main branch -q -D $release
$one = New-CheckIn 7 'WI01234567 - Feature one' @(@{ Message = 'Change a and add b'; Do = { Set-RepoFile 'a.txt' "one`ntwo of master`nthree`n"; Set-RepoFile 'b.txt' "b`n" } })
$two = New-CheckIn 8 'WI01234567 - Feature two' @(@{ Message = 'Add c'; Do = { Set-RepoFile 'c.txt' "c`n" } })
# The third pull request ends with a commit of DAT, which changes a generated file.
$three = New-CheckIn 9 'WI01234567 - Feature three' @(
	@{ Message = 'Add d'; Do = { Set-RepoFile 'd.txt' "d`n" } }
	@{ Message = "Applying TransformationSpecialFileHandlerFactory changes`n`nDAT check-in"; Do = { Set-RepoFile 'Mapper.txt' "generated`n" } }
)

# ---- The data of ediProd, Crikey, and GitHub ----

$job = [ordered]@{ Key = 'aaaaaaaa-0000-4000-8000-000000000001'; Number = 'WI01234567'; Title = 'Patch test job'; Link = 'https://ediprod.test/WorkItem/aaaaaaaa-0000-4000-8000-000000000001' }
$patches = @{
	1 = @{ Parent = 'Feature one'; Workflow = 'bbbbbbbb-0000-4000-8000-000000000001'; CheckInTask = 'cccccccc-0000-4000-8000-000000000001'; Header = 'dddddddd-0000-4000-8000-000000000001'; Number = 7; Title = 'WI01234567 - Feature one'; CheckIn = $one }
	2 = @{ Parent = 'Feature two'; Workflow = 'bbbbbbbb-0000-4000-8000-000000000002'; CheckInTask = 'cccccccc-0000-4000-8000-000000000002'; Header = 'dddddddd-0000-4000-8000-000000000002'; Number = 8; Title = 'WI01234567 - Feature two'; CheckIn = $two }
	3 = @{ Parent = 'Feature three'; Workflow = 'bbbbbbbb-0000-4000-8000-000000000003'; CheckInTask = 'cccccccc-0000-4000-8000-000000000003'; Header = 'dddddddd-0000-4000-8000-000000000003'; Number = 9; Title = 'WI01234567 - Feature three'; CheckIn = $three }
}
function Get-Short { param([int]$Patch) $patches[$Patch].CheckIn.Master.Substring(0, 7) }
function Get-PatchBranch { param([int]$Patch) "qgl-patcher/AEM/CW20990101/WI01234567$(Get-Short $Patch)" }
# The keys of the tasks of a workflow of a manual patch: the coding task, the code review, and the task of DAT.
function Get-TaskIds { param([int]$Patch, [int]$Copy = 1) [pscustomobject]@{ Task = "11111111-0000-4000-8000-0000000000$Patch$Copy"; Review = "22222222-0000-4000-8000-0000000000$Patch$Copy"; Dat = "33333333-0000-4000-8000-0000000000$Patch$Copy"; Workflow = "44444444-0000-4000-8000-0000000000$Patch$Copy" } }
# A pull request of the GitHub search: a patch to the release branch.
function New-SearchItem { param([int]$Number, [string]$Title, [string]$State = 'closed', [bool]$Merged = $true) [ordered]@{ number = $Number; title = $Title; state = $State; html_url = "https://github.com/WiseTechGlobal/CargoWise/pull/$Number"; pull_request = [ordered]@{ merged_at = $(if ($Merged) { '2099-01-02T03:04:05Z' }) } } }
# The search has a merged patch of another check-in of the same work item: it must stop no run.
$otherPatch = New-SearchItem 900 'WI01234567 abcdef0 STD Auto'
# Writes the data of the stubs for the task of a manual patch of a check-in. Returns the keys of its tasks.
function Set-Fixture {
	param([int]$Patch, [int]$Copy = 1, [string]$Description = 'Manually Patch STD', [object[]]$Search = @($otherPatch), [string]$Notes, [switch]$NoTaskMatch, [string[]]$MoreRepositories = @(), [string]$StdRelease = $release)
	$ids = Get-TaskIds $Patch $Copy
	$workflowTasks = [ordered]@{
		$ids.Workflow = @(
			[ordered]@{ P9_PK = $ids.Task; P9_Sequence = 822; P9_Type = 'COD'; P9_Status = 'ASN'; P9_Description = $Description }
			[ordered]@{ P9_PK = $ids.Review; P9_Sequence = 823; P9_Type = 'CBC'; P9_Status = 'ASN'; P9_Description = 'Code Review' }
			[ordered]@{ P9_PK = $ids.Dat; P9_Sequence = 824; P9_Type = 'CH2'; P9_Status = 'SUS'; P9_Description = 'Queue for DAT patchback to STD' }
		)
	}
	$repositories = [ordered]@{}
	foreach ($key in $patches.Keys) {
		$item = $patches[$key]
		$workflowTasks[$item.Workflow] = @(
			[ordered]@{ P9_PK = "55555555-0000-4000-8000-00000000000$key"; P9_Sequence = 710; P9_Type = 'CDF'; P9_Status = 'CLS'; P9_Description = 'Coding of Functionality' }
			[ordered]@{ P9_PK = $item.CheckInTask; P9_Sequence = 813; P9_Type = 'CH0'; P9_Status = 'CLS'; P9_Description = 'Queue for DAT Completion' }
			[ordered]@{ P9_PK = "66666666-0000-4000-8000-00000000000$key"; P9_Sequence = 821; P9_Type = 'CH2'; P9_Status = 'CAN'; P9_Description = 'Queue for DAT patchback to STD' }
		)
		$repositories[$item.Header] = @(
			[ordered]@{ Repository = 'WiseTechGlobal/CargoWise'; Url = 'https://github.com/WiseTechGlobal/CargoWise'; PullRequest = $item.Number; Commit = $item.CheckIn.Master }
			foreach ($name in $(if ($key -eq $Patch) { $MoreRepositories })) { [ordered]@{ Repository = $name; Url = "https://github.com/$name"; PullRequest = 5; Commit = '0' * 40 } }
		)
	}
	$fixture = [ordered]@{
		task = [ordered]@{
			Key = $ids.Task; Url = "https://ediprod.test/ProcessTaskForJob/$($ids.Task)"; Type = 'COD'; Title = $Description; Sequence = 822; Status = 'ASN'
			Workflow = [ordered]@{ Key = $ids.Workflow; Title = "$($patches[$Patch].Parent) (Manually Patch STD $Copy)" }
			Job = $job; Notes = $null; Review = $null; PullRequests = @()
		}
		workflowTasks = $workflowTasks
		notes = [ordered]@{ $ids.Dat = [string]$Notes }
		workflows = @($patches.Keys | Sort-Object | ForEach-Object { [ordered]@{ FH_PK = $patches[$_].Workflow; FH_CompletionStatement = $patches[$_].Parent; FH_Category = 'UDF' } })
		checkIns = @($patches.Keys | Sort-Object | ForEach-Object {
			$item = $patches[$_]
			[ordered]@{
				HeaderId = $item.Header; ProcessTask = $(if ($NoTaskMatch) { "77777777-0000-4000-8000-00000000000$_" } else { $item.CheckInTask }); Finished = "2099-01-0$($_)T00:00:00Z"; Title = $item.Title
				TestResults = "https://crikey.wtg.zone/TestResults/$($item.Header)"; PullRequests = @([ordered]@{ Repository = 'WiseTechGlobal/CargoWise'; Number = $item.Number })
			}
		})
		repositories = $repositories
		releases = @([ordered]@{ Name = 'releases/CW20980101'; Ring = 'GP1' }, [ordered]@{ Name = $StdRelease; Ring = 'STD' })
		pulls = [ordered]@{}
		search = @($Search)
		compare = 'diverged'
	}
	foreach ($key in $patches.Keys) { $fixture.pulls["$($patches[$key].Number)"] = [ordered]@{ title = $patches[$key].Title; commits = @($patches[$key].CheckIn.Commits) } }
	[IO.File]::WriteAllText($env:PATCH_FIXTURE, (ConvertTo-Json -InputObject $fixture -Depth 8))
	$ids
}

# Runs Patchback with -NoLogin and the scratch settings file, with the answers on standard input: also without answers,
# so that a question never waits for a key. Returns the exit code, the output without the control sequences, the log of
# the stubs as text and as lines, the arguments of each division of the tab, the scripts of the panes, and the prompt of
# Claude (the start file .right).
function Invoke-Patchback {
	param([string[]]$Arguments, [string[]]$Answers = @())
	Remove-Item -LiteralPath $env:PATCH_LOG -ErrorAction SilentlyContinue
	Get-ChildItem -LiteralPath $environment.Tmp -Filter 'patchback-*' -File | Remove-Item
	$run = Invoke-TestScript -Script $wrapper -Arguments (@($Arguments) + @('-ConfigFile', $config, '-NoLogin')) -InputLines $Answers -AllowQuestions
	$lines = @(if (Test-Path -LiteralPath $env:PATCH_LOG) { [IO.File]::ReadAllLines($env:PATCH_LOG) })
	$divisions = @($lines | Where-Object { $_ -match '^Tab .*? :: (\[.*\])$' } | ForEach-Object { $null = $_ -match '^Tab (.*?) :: (\[.*\])$'; [pscustomobject]@{ Title = $Matches[1]; Arguments = @(ConvertFrom-Json $Matches[2]) } })
	$right = Get-ChildItem -LiteralPath $environment.Tmp -Filter 'patchback-*.right' -File | Select-Object -First 1
	[pscustomobject]@{
		Code = $run.Code; Text = $run.Text; Log = $lines -join "`n"; LogLines = $lines; Divisions = $divisions
		Scripts = @(if ($divisions.Count) { Get-TestPaneScripts $divisions[0].Arguments })
		Prompt = $(if ($right) { [IO.File]::ReadAllText($right.FullName) } else { '' })
	}
}
# What a run that changes nothing must leave as it is: the refs, the worktrees, origin/HEAD, and the fetch settings of the
# main copy, and the folders of the worktrees and of the jobs.
function Get-Snapshot {
	@(
		Invoke-TestGit -C $main for-each-ref
		Invoke-TestGit -C $main worktree list --porcelain
		Invoke-TestGit -C $main symbolic-ref refs/remotes/origin/HEAD
		Invoke-TestGit -C $main config --get-all remote.origin.fetch
		Invoke-TestGit -C $main status --porcelain
		"wt=$(Test-Path -LiteralPath (Join-Path $root 'wt'))"
		"jobs=$(Test-Path -LiteralPath (Join-Path $environment.Tmp 'ediProd.WIs'))"
	) -join "`n"
}
function Get-WorktreeBranch { (Invoke-TestGit -C $worktree symbolic-ref --short HEAD).Trim() }
function Get-WorktreeStatus { @(Invoke-TestGit -C $worktree status --porcelain --untracked-files=no) -join ' | ' }
function Get-OriginHead { (Invoke-TestGit -C $main symbolic-ref refs/remotes/origin/HEAD).Trim() }
# Whether the main copy has the ref.
function Test-MainRef { param([string]$Ref) git -C $main rev-parse --verify -q $Ref *> $null; $LASTEXITCODE -eq 0 }
function Read-State { param([string]$Folder) [IO.File]::ReadAllText((Join-Path $Folder 'patchback.json')) | ConvertFrom-Json -DateKind String }
# The folder of a run in the folder of the job.
function Get-RunFolder { param([string]$Name) Join-Path $environment.Tmp "ediProd.WIs\WI01234567_Patch_test_job\Patchback\$Name" }
$gitDir = Join-Path $main '.git\worktrees\releases_CW20990101'
# Whether a run made no call that changes ediProd, git, or the tab, and started no background command. A run that stops
# after it found a new patch started GetContext, which only reads: AllowContext.
function Test-NoChangeCalls {
	param([object]$Run, [switch]$AllowContext)
	$changes = @('TakeTask', 'Sync ', 'Tab ', 'Background GetPR') + @(if (-not $AllowContext) { 'Background ' })
	-not @($Run.LogLines | Where-Object { $line = $_; @($changes | Where-Object { $line.StartsWith($_) }).Count }).Count
}

# ---- A task that is not a manual patch ----
$case = 'not a patch'
$t1 = Set-Fixture 1 -Description 'Coding of Functionality'
$r = Invoke-Patchback @('-Task', $t1.Task)
Assert-Test "$case`: refused, without a change" ($r.Code -eq 1 -and $r.Text -match 'is not a task of a manual patch' -and $r.Text -match 'Manually Patch <RING>' -and (Test-NoChangeCalls $r)) "exit $($r.Code) :: $($r.Text) :: $($r.Log)"

# ---- -WhatIf ----
$case = 'whatif'
$t1 = Set-Fixture 1 -MoreRepositories 'WiseTechGlobal/CargoWise.Database'
$before = Get-Snapshot
$r = Invoke-Patchback @('-Task', "https://ediprod.test/link/ShowEditForm/ProcessTaskForJob/$($t1.Task)?lang=en-gb", '-WhatIf') -Answers '1'
Assert-Test "$case`: exit 0" ($r.Code -eq 0) "exit $($r.Code) :: $($r.Text)"
Assert-Test "$case`: the question of the repository, and the plan of CargoWise" ($r.Text -match '2\. WiseTechGlobal/CargoWise\.Database #5' -and $r.Text -match '(?m)Repository\s+WiseTechGlobal/CargoWise\s*$' -and $r.Text -match 'Bin\s+cwsync would bring') $r.Text
Assert-Test "$case`: the plan has the ring, the release, the check-in, and the source" ($r.Text -match 'Ring\s+STD' -and $r.Text -match "Release\s+$([regex]::Escape($release))" -and $r.Text.Contains($patches[1].Header) -and $r.Text.Contains($patches[1].CheckInTask) -and $r.Text.Contains('the workflow "Feature one"') -and
	$r.Text.Contains('https://github.com/WiseTechGlobal/CargoWise/pull/7') -and $r.Text.Contains($one.Master) -and $r.Text -match 'Pick commit\s+the squash commit of master') $r.Text
Assert-Test "$case`: the plan has the worktree, the branch, the folder, and the following tasks" ($r.Text.Contains("$worktree (missing: Patchback would make it") -and $r.Text.Contains("$(Get-PatchBranch 1) (new)") -and $r.Text.Contains((Join-Path 'Patchback' "STD_$(Get-Short 1)")) -and
	$r.Text.Contains("$($t1.Review) CBC Code Review") -and $r.Text.Contains("$($t1.Dat) CH2 Queue for DAT patchback to STD")) $r.Text
Assert-Test "$case`: the comparison is of GitHub, without a fetch" ($r.Log -match 'GitHub repos/WiseTechGlobal/CargoWise/compare/') $r.Log
Assert-Test "$case`: no TakeTask, no background command, no sync, no tab" (Test-NoChangeCalls $r) $r.Log
Assert-Test "$case`: nothing changed" ((Get-Snapshot) -eq $before) "before:`n$before`nafter:`n$(Get-Snapshot)"

if ($IsLinux) {
	$case = 'whatif, no cwsync'
	$env:PATCH_NO_CWSYNC = '1'
	$r = Invoke-Patchback @('-Task', $t1.Task, '-WhatIf') -Answers '1'
	$env:PATCH_NO_CWSYNC = ''
	Assert-Test "$case`: a notice, and the plan without a sync" ($r.Code -eq 0 -and $r.Text.Contains('Linux has no cwsync') -and $r.Text -match 'Bin\s+no sync' -and (Test-NoChangeCalls $r)) "exit $($r.Code) :: $($r.Text) :: $($r.Log)"
}

$case = 'whatif, no check-in found'
$null = Set-Fixture 1 -NoTaskMatch
$r = Invoke-Patchback @('-Task', $t1.Task, '-WhatIf')
Assert-Test "$case`: without an answer, the run stops" ($r.Code -eq 1 -and $r.Text -match 'Crikey has no check-in of the task' -and $r.Text -match 'select the check-in' -and $r.Text -match '1\. CargoWise #7\s+WI01234567 - Feature one\s+\(2099-01-01\)') "exit $($r.Code) :: $($r.Text)"
$r = Invoke-Patchback @('-Task', $t1.Task, '-WhatIf') -Answers '2'
Assert-Test "$case`: the answer selects the check-in" ($r.Code -eq 0 -and $r.Text.Contains('https://github.com/WiseTechGlobal/CargoWise/pull/8') -and $r.Text.Contains($two.Master) -and $r.Text -match 'by your selection') "exit $($r.Code) :: $($r.Text)"

$case = 'whatif, the notes of the task of DAT'
$null = Set-Fixture 1 -Notes "<p>Patch: <a href=""https://crikey.wtg.zone/TestResults/$($patches[3].Header)"">test results</a></p>"
$r = Invoke-Patchback @('-Task', $t1.Task, '-WhatIf')
Assert-Test "$case`: the line Patch names the check-in" ($r.Code -eq 0 -and $r.Text.Contains('https://github.com/WiseTechGlobal/CargoWise/pull/9') -and $r.Text.Contains($three.Master) -and $r.Text -match 'the line "Patch:"' -and $r.Text -match 'Pick commit\s+a commit that Patchback makes from') "exit $($r.Code) :: $($r.Text)"

# origin/HEAD on a release branch: a release bin sync did not end. -WhatIf only tells.
$case = 'whatif, origin/HEAD'
$null = Invoke-TestGit -C $main remote set-head origin $release
$null = Set-Fixture 1
$r = Invoke-Patchback @('-Task', $t1.Task, '-WhatIf')
Assert-Test "$case`: told, and not changed" ($r.Code -eq 0 -and $r.Text -match "origin/HEAD of .* points to $([regex]::Escape($release))" -and $r.Text -match 'would set it back to master' -and (Get-OriginHead) -eq "refs/remotes/origin/$release") "exit $($r.Code) :: $(Get-OriginHead) :: $($r.Text)"

# ---- A new patch ----
$case = 'new'
$t1 = Set-Fixture 1 -MoreRepositories 'WiseTechGlobal/CargoWise.Database'
# The scratch configuration file of Claude: Patchback writes the answer of the trust dialog for the worktree into it.
$claudeConfig = Join-Path $environment.Claude '.claude.json'
[IO.File]::WriteAllText($claudeConfig, '{"numStartups":1,"projects":{}}')
$r = Invoke-Patchback @('-Task', $t1.Task) -Answers '1'
$folder1 = Get-RunFolder "STD_$(Get-Short 1)"
Assert-Test "$case`: exit 0" ($r.Code -eq 0) "exit $($r.Code) :: $($r.Text)"
Assert-Test "$case`: origin/HEAD is back on master, with a warning" ((Get-OriginHead) -eq 'refs/remotes/origin/master' -and $r.Text -match "Warning: origin/HEAD of .* pointed to $([regex]::Escape($release))") "$(Get-OriginHead) :: $($r.Text)"
Assert-Test "$case`: the warning about the other repository" ($r.Text -match 'the check-in also changed WiseTechGlobal/CargoWise\.Database') $r.Text
Assert-Test "$case`: the release worktree with its mark" ((Test-Path -LiteralPath (Join-Path $worktree '.git') -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path $gitDir 'release-worktree')) -and [IO.File]::ReadAllText((Join-Path $gitDir 'release-worktree')).Trim() -eq $release) (Get-ChildItem -LiteralPath $gitDir -ErrorAction SilentlyContinue | ForEach-Object Name | Out-String)
Assert-Test "$case`: the worktree is on the patch branch" ((Get-WorktreeBranch) -eq (Get-PatchBranch 1)) (Get-WorktreeBranch)
Assert-Test "$case`: the conflict stays, without a commit" ((Get-WorktreeStatus) -eq 'UU a.txt | A  b.txt' -and (Invoke-TestGit -C $worktree rev-parse HEAD).Trim() -eq (Invoke-TestGit -C $main rev-parse "refs/remotes/origin/$release").Trim()) (Get-WorktreeStatus)
$state = Read-State $folder1
$names = @($state.PSObject.Properties.Name)
$missing = @('schema', 'phase', 'job', 'jobTitle', 'task', 'taskUrl', 'taskDescription', 'workflow', 'workflowTitle', 'ring', 'repository', 'release', 'worktree', 'branch', 'base', 'source', 'conflicts', 'followingTasks', 'claudeSession', 'context', 'pullRequestCopy', 'started' | Where-Object { $_ -notin $names })
Assert-Test "$case`: patchback.json has the fields of the contract" (-not $missing.Count) ($missing -join ', ')
Assert-Test "$case`: the state of the task and the release" ($state.schema -eq 1 -and $state.phase -eq 'resolve' -and $state.job -eq 'WI01234567' -and $state.jobTitle -eq 'Patch test job' -and $state.task -ceq $t1.Task -and $state.taskDescription -eq 'Manually Patch STD' -and $state.workflow -eq $t1.Workflow -and
	$state.workflowTitle -eq 'Feature one (Manually Patch STD 1)' -and $state.ring -eq 'STD' -and $state.repository -eq 'WiseTechGlobal/CargoWise' -and $state.release -eq $release -and $state.worktree -eq $worktree -and $state.branch -eq (Get-PatchBranch 1) -and
	$state.base -eq (Invoke-TestGit -C $worktree rev-parse HEAD).Trim() -and $state.started -match '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$') (ConvertTo-Json $state -Depth 5)
Assert-Test "$case`: the state of the source" ($state.source.pullRequest -eq 7 -and $state.source.url -eq 'https://github.com/WiseTechGlobal/CargoWise/pull/7' -and $state.source.title -eq 'WI01234567 - Feature one' -and $state.source.masterCommit -eq $one.Master -and
	$state.source.pickCommit -eq $one.Master -and $state.source.testResults -eq "https://crikey.wtg.zone/TestResults/$($patches[1].Header)") (ConvertTo-Json $state.source)
Assert-Test "$case`: the state of the conflicts, the following tasks, the session, and the copies" (@($state.conflicts).Count -eq 1 -and $state.conflicts[0] -eq 'a.txt' -and @($state.followingTasks).Count -eq 2 -and $state.followingTasks[0].id -eq $t1.Review -and $state.followingTasks[0].type -eq 'CBC' -and
	$state.followingTasks[0].description -eq 'Code Review' -and $state.followingTasks[1].id -eq $t1.Dat -and $state.followingTasks[1].type -eq 'CH2' -and $state.claudeSession -match '^[0-9a-f-]{36}$' -and $state.context -eq $env:PATCH_CONTEXT -and $state.pullRequestCopy -eq $env:PATCH_COPY) (ConvertTo-Json $state -Depth 5)
$mark = [IO.File]::ReadAllText((Join-Path $gitDir 'patchback-run.json')) | ConvertFrom-Json
Assert-Test "$case`: the mark of the run in the worktree" ($mark.pid -gt 0 -and $mark.processStartedAt -and $mark.folder -eq $folder1 -and $mark.task -eq $t1.Task) (ConvertTo-Json $mark)
Assert-Test "$case`: TakeTask, GetContext, and GetPR" ($r.Log.Contains("TakeTask $($t1.Task) Patchback") -and $r.Log.Contains('Background GetContext.ps1 WI01234567 -NoLogin') -and $r.Log.Contains('Background GetPR.ps1 https://github.com/WiseTechGlobal/CargoWise/pull/7 -Job WI01234567 -NoFetch')) $r.Log
$sync = @($r.LogLines | Where-Object { $_.StartsWith('Sync ') })
Assert-Test "$case`: one bin sync on the release branch, before the tab" ($sync.Count -eq 1 -and $sync[0] -eq "Sync $worktree | $release | master | on=$release" -and $r.Log.IndexOf('Sync ') -lt $r.Log.IndexOf('Tab ') -and $r.Log.IndexOf('TakeTask') -lt $r.Log.IndexOf('Sync ')) $r.Log
$wt = if ($r.Divisions.Count) { @($r.Divisions[0].Arguments) } else { @() }
Assert-Test "$case`: one division with one pane, the title, and the color" ($r.Divisions.Count -eq 1 -and @($wt | Where-Object { $_ -eq 'split-pane' }).Count -eq 1 -and $r.Divisions[0].Title -eq "WI01234567 $dash Manual patchback" -and $wt -contains '#FF32AE') ($wt -join ' ')
$script = @($r.Scripts)[0]
$quotedTitle = "'WI01234567 $dash Manual patchback'"
Assert-Test "$case`: the pane runs Claude with opus and xhigh in the worktree" ($r.Scripts.Count -eq 1 -and -not @(Get-TestParseErrors $script).Count -and $script.Contains("Set-Location -LiteralPath '$worktree'") -and $script -match "(?m)^& 'claude' @agentArguments" -and
	$script.Contains("'--session-id', '$($state.claudeSession)', '-n', $quotedTitle, '--model', 'opus', '--effort', 'xhigh')")) $script
$trust = ([Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText($claudeConfig)))['projects'][$worktree.Replace('\', '/')]
Assert-Test "$case`: Claude trusts the worktree without its dialog" ("$(${trust}?['hasTrustDialogAccepted']?.ToJsonString())" -eq 'true') ([IO.File]::ReadAllText($claudeConfig))
Assert-Test "$case`: the prompt has no placeholder" ($r.Prompt -and -not (Test-TestPlaceholders $r.Prompt)) $r.Prompt
Assert-Test "$case`: the prompt has the state of the patch" ($r.Prompt.Contains($folder1) -and $r.Prompt.Contains($worktree) -and $r.Prompt.Contains((Get-PatchBranch 1)) -and $r.Prompt.Contains($state.base) -and $r.Prompt.Contains($one.Master) -and $r.Prompt.Contains('- `a.txt`') -and
	$r.Prompt.Contains("WI01234567 - Feature one (patch of #7, master $(Get-Short 1))") -and $r.Prompt.Contains($env:PATCH_CONTEXT) -and $r.Prompt.Contains($env:PATCH_COPY) -and $r.Prompt.Contains('WiseTechGlobal/CargoWise.Database') -and $r.Prompt.Contains('Code Review (CBC)')) $r.Prompt
$finish = "pwsh -NoProfile -File ""$(Join-Path $copy 'FinishPatchback.ps1')"" ""$folder1"""
Assert-Test "$case`: the prompt has the commands of FinishPatchback, and no line of a skill folder that is missing" ($r.Prompt.Contains("``$finish -Check``") -and $r.Prompt.Contains("``$finish -WhatIf``") -and $r.Prompt.Contains("``$finish -Yes``") -and $r.Prompt -notmatch 'Папка скилла' -and $r.Prompt -match 'core-patchback') $r.Prompt
Assert-Test "$case`: the prompt is in the folder of the run" ((Test-Path -LiteralPath (Join-Path $folder1 'Prompt_Claude.md')) -and [IO.File]::ReadAllText((Join-Path $folder1 'Prompt_Claude.md')) -eq $r.Prompt) $folder1
Assert-Test "$case`: the top pane shows the rows" ($r.Text -match 'Source PR\s' -and $r.Text -match "Release\s+WiseTechGlobal/CargoWise\s+STD\s+$([regex]::Escape($release))" -and $r.Text -match "Worktree\s+$([regex]::Escape($worktree))" -and $r.Text.Contains($folder1)) $r.Text

# ---- A patch that continues ----
$case = 'continue, new session'
# The skill is on the computer now: the prompt names its folder.
$skill = Join-Path $environment.Home '.allagents\plugins\marketplaces\wtg-ai-prompts\plugins\cargowise-core\skills\core-patchback'
$null = New-Item -ItemType Directory -Force $skill
$first = $state.claudeSession
$r = Invoke-Patchback @('-Task', $t1.Task)
$state = Read-State $folder1
Assert-Test "$case`: exit 0, without a new worktree, sync, or branch" ($r.Code -eq 0 -and $r.Text -match 'The patch of this task continues' -and -not @($r.LogLines | Where-Object { $_.StartsWith('Sync ') }).Count -and (Get-WorktreeBranch) -eq (Get-PatchBranch 1) -and (Get-WorktreeStatus) -eq 'UU a.txt | A  b.txt') "exit $($r.Code) :: $($r.Text) :: $($r.Log)"
Assert-Test "$case`: TakeTask and one pane with a new session" ($r.Log.Contains("TakeTask $($t1.Task) Patchback") -and $r.Divisions.Count -eq 1 -and $state.claudeSession -ne $first -and @($r.Scripts)[0].Contains("'--session-id', '$($state.claudeSession)'")) "$($r.Log)`n$($r.Scripts -join "`n")"
Assert-Test "$case`: the whole prompt, with the note about the earlier work and the folder of the skill" (-not (Test-TestPlaceholders $r.Prompt) -and $r.Prompt -match 'По этому патчу уже шла работа' -and $r.Prompt.Contains("Папка скилла: ``$skill``") -and $r.Prompt.Contains('- `a.txt`')) $r.Prompt

$case = 'continue, resume'
$project = Get-TestClaudeProjectFolder $environment.Claude $worktree
$null = New-Item -ItemType Directory -Force $project
Set-Content -LiteralPath (Join-Path $project "$($state.claudeSession).jsonl") -Value '{}' -Encoding utf8
$r = Invoke-Patchback @('-Task', $t1.Task)
$resumed = Read-State $folder1
Assert-Test "$case`: the session resumes with opus and xhigh" ($r.Code -eq 0 -and $resumed.claudeSession -eq $state.claudeSession -and @($r.Scripts)[0].Contains("@('--resume', '$($state.claudeSession)', '--model', 'opus', '--effort', 'xhigh')")) "exit $($r.Code) :: $($r.Text)`n$($r.Scripts -join "`n")"
Assert-Test "$case`: the prompt of a session that continues" ($r.Prompt -match '^Продолжаем ручной патч' -and -not (Test-TestPlaceholders $r.Prompt) -and $r.Prompt.Contains($folder1) -and $r.Prompt.Contains((Get-PatchBranch 1)) -and $r.Prompt.Contains('FinishPatchback.ps1')) $r.Prompt

$case = 'continue, the session runs'
# A process with the ID of the session on its command line, such as Claude in another tab.
$other = Start-TestPwsh @('-NoProfile', '-Command', "Start-Sleep -Seconds 120 # $($state.claudeSession)")
try {
	Start-Sleep -Milliseconds 500
	$r = Invoke-Patchback @('-Task', $t1.Task)
	Assert-Test "$case`: refused" ($r.Code -eq 1 -and $r.Text -match 'Another pane runs the Claude session of this patch' -and (Test-NoChangeCalls $r)) "exit $($r.Code) :: $($r.Text) :: $($r.Log)"
} finally {
	Stop-Process -Id $other.Id -Force -ErrorAction SilentlyContinue
}

# ---- A release worktree that another patch cannot take ----
$case = 'dirty worktree'
$t2 = Set-Fixture 2
$r = Invoke-Patchback @('-Task', $t2.Task)
Assert-Test "$case`: refused, without a change" ($r.Code -eq 1 -and $r.Text -match 'has changes of 2 tracked files, such as a\.txt, b\.txt' -and $r.Text.Contains((Get-PatchBranch 1)) -and (Test-NoChangeCalls $r -AllowContext) -and (Get-WorktreeBranch) -eq (Get-PatchBranch 1)) "exit $($r.Code) :: $($r.Text) :: $($r.Log)"

$case = 'busy worktree'
# The agent of the first patch made its commit: the worktree is clean. The run of the first patch still has its process.
[IO.File]::WriteAllText((Join-Path $worktree 'a.txt'), "one`ntwo of the release`nthree`n")
$null = Invoke-TestGit -C $worktree add -A
$null = Invoke-TestGit -C $worktree commit -q -m 'Commit 1 of the first patch'
$started = (Get-Process -Id $PID).StartTime.ToUniversalTime().ToString('o', [cultureinfo]::InvariantCulture)
[IO.File]::WriteAllText((Join-Path $gitDir 'patchback-run.json'), (ConvertTo-Json ([ordered]@{ pid = $PID; processStartedAt = $started; folder = $folder1; task = $t1.Task })))
$r = Invoke-Patchback @('-Task', $t2.Task)
Assert-Test "$case`: refused with the task that uses it" ($r.Code -eq 1 -and $r.Text -match 'is in use' -and $r.Text.Contains($t1.Task) -and $r.Text.Contains("process $PID") -and (Test-NoChangeCalls $r -AllowContext) -and (Get-WorktreeBranch) -eq (Get-PatchBranch 1)) "exit $($r.Code) :: $($r.Text) :: $($r.Log)"

# ---- An existing clean worktree on another branch ----
$case = 'reuse'
# The process of the first patch ended: another process has its ID. The first patch is not finished, and its tree is clean.
[IO.File]::WriteAllText((Join-Path $gitDir 'patchback-run.json'), (ConvertTo-Json ([ordered]@{ pid = $PID; processStartedAt = '2001-01-01T00:00:00.0000000Z'; folder = $folder1; task = $t1.Task })))
$r = Invoke-Patchback @('-Task', $t2.Task)
$folder2 = Get-RunFolder "STD_$(Get-Short 2)"
Assert-Test "$case`: exit 0" ($r.Code -eq 0) "exit $($r.Code) :: $($r.Text)"
$state2 = if (Test-Path -LiteralPath (Join-Path $folder2 'patchback.json')) { Read-State $folder2 }
Assert-Test "$case`: the worktree went to the release branch for the sync, and then to the new patch branch" ($r.Log.Contains("Sync $worktree | $release | master | on=$release") -and (Get-WorktreeBranch) -eq (Get-PatchBranch 2) -and $r.Text -match "it was on $([regex]::Escape((Get-PatchBranch 1)))") "$($r.Log) :: $($r.Text)"
Assert-Test "$case`: the change applies without a conflict" ((Get-WorktreeStatus) -eq 'A  c.txt' -and $state2.phase -eq 'resolve' -and @($state2.conflicts).Count -eq 0 -and $state2.source.pullRequest -eq 8 -and $state2.task -eq $t2.Task -and $r.Prompt -match 'Cherry-pick прошёл без конфликтов' -and -not (Test-TestPlaceholders $r.Prompt)) "$(Get-WorktreeStatus) :: $($r.Prompt)"
Assert-Test "$case`: the first patch keeps its branch and its state" ((Invoke-TestGit -C $main rev-parse --verify "refs/heads/$(Get-PatchBranch 1)") -and (Read-State $folder1).phase -eq 'resolve') $folder1
Assert-Test "$case`: no refusal for the merged patch of another check-in" ($r.Log -match 'GitHub search/issues' -and $r.Text -notmatch 'patched to STD already') $r.Log
$mark = [IO.File]::ReadAllText((Join-Path $gitDir 'patchback-run.json')) | ConvertFrom-Json
Assert-Test "$case`: the mark of the run names the new patch" ($mark.task -eq $t2.Task -and $mark.folder -eq $folder2 -and $mark.pid -ne $PID) (ConvertTo-Json $mark)

# ---- A finished patch ----
$case = 'finished'
# FinishPatchback made the commit and the pull request.
$null = Invoke-TestGit -C $worktree commit -q -m 'Commit 1 of the second patch'
$finished = [IO.File]::ReadAllText((Join-Path $folder2 'patchback.json')) | ConvertFrom-Json -AsHashtable
$finished.phase = 'finished'
$finished.patchPullRequest = 'https://github.com/WiseTechGlobal/CargoWise/pull/901'
[IO.File]::WriteAllText((Join-Path $folder2 'patchback.json'), (ConvertTo-Json $finished -Depth 8))
$r = Invoke-Patchback @('-Task', $t2.Task)
Assert-Test "$case`: the pull request, and no agent" ($r.Code -eq 0 -and $r.Text.Contains('Patchback finished the patch of this task: https://github.com/WiseTechGlobal/CargoWise/pull/901') -and (Test-NoChangeCalls $r)) "exit $($r.Code) :: $($r.Text) :: $($r.Log)"

# ---- A patch pull request of the check-in ----
$case = 'merged patch'
$t3 = Set-Fixture 3 -Search @($otherPatch, (New-SearchItem 902 "WI01234567 $(Get-Short 3) STD Auto"))
$r = Invoke-Patchback @('-Task', $t3.Task)
Assert-Test "$case`: refused by the short commit" ($r.Code -eq 1 -and $r.Text -match 'is patched to STD already' -and $r.Text.Contains('https://github.com/WiseTechGlobal/CargoWise/pull/902') -and (Test-NoChangeCalls $r -AllowContext)) "exit $($r.Code) :: $($r.Text) :: $($r.Log)"
Assert-Test "$case`: origin/<release> of the release worktree stays" (Test-MainRef "refs/remotes/origin/$release") (@(Invoke-TestGit -C $main for-each-ref refs/remotes) -join ' | ')

# An open patch of DAT or of another person does not stop the run: the patch replaces it.
$case = 'open patch'
$openPatch = New-SearchItem 903 "WI01234567 $(Get-Short 3) STD Manual" 'open' $false
$null = Set-Fixture 3 -Search @($otherPatch, $openPatch)
$r = Invoke-Patchback @('-Task', $t3.Task, '-WhatIf')
Assert-Test "$case`: the plan goes on, and names it" ($r.Code -eq 0 -and $r.Text -match 'An open patch PR of this check-in exists' -and $r.Text -match 'Replaces\s+https://github\.com/WiseTechGlobal/CargoWise/pull/903') "exit $($r.Code) :: $($r.Text)"

# ---- A bin sync that fails ----
$case = 'failed sync'
$t3 = Set-Fixture 3
$folder3 = Get-RunFolder "STD_$(Get-Short 3)"
$env:PATCH_SYNC_FAIL = '1'
$r = Invoke-Patchback @('-Task', $t3.Task)
$env:PATCH_SYNC_FAIL = ''
Assert-Test "$case`: the run stops, without a branch and an agent" ($r.Code -eq 1 -and $r.Text -match 'cwsync could not bring the bin' -and $r.Log.Contains("TakeTask $($t3.Task) Patchback") -and -not $r.Divisions.Count -and (Get-WorktreeBranch) -eq $release -and (Get-WorktreeStatus) -eq '') "exit $($r.Code) :: $($r.Text) :: $(Get-WorktreeBranch)"
Assert-Test "$case`: the state stays in preparation, and the run gives the worktree back" ((Read-State $folder3).phase -eq 'prepare' -and -not (Test-Path -LiteralPath (Join-Path $gitDir 'patchback-run.json'))) (Get-ChildItem -LiteralPath $gitDir | ForEach-Object Name | Out-String)

# ---- Commits of DAT in the pull request, and -NoSync ----
# The run after the failed sync prepares the same patch again, in its folder.
$case = 'DAT commits, -NoSync'
# origin gets a commit of the release that the local release branch does not have.
$clone = Join-Path $root 'clone'
$null = Invoke-TestGit clone -q -b $release $origin $clone
Set-TestRepositoryConfig $clone
[IO.File]::WriteAllText((Join-Path $clone 'e.txt'), "e`n")
$null = Invoke-TestGit -C $clone add -A
$null = Invoke-TestGit -C $clone commit -q -m 'A later change of the release'
$null = Invoke-TestGit -C $clone push -q origin $release
$tip = (Invoke-TestGit -C $clone rev-parse HEAD).Trim()
$t3 = Set-Fixture 3 -Search @($otherPatch, $openPatch)
$r = Invoke-Patchback @('-Task', $t3.Task, '-NoSync')
$state3 = if (Test-Path -LiteralPath (Join-Path $folder3 'patchback.json')) { Read-State $folder3 }
Assert-Test "$case`: exit 0, without a sync, in the folder of the run that failed" ($r.Code -eq 0 -and -not @($r.LogLines | Where-Object { $_.StartsWith('Sync ') }).Count -and $state3.phase -eq 'resolve' -and -not (Test-Path -LiteralPath "$($folder3)_2")) "exit $($r.Code) :: $($r.Text) :: $($r.Log)"
Assert-Test "$case`: the patch branch starts at the commit of origin" ((Get-WorktreeBranch) -eq (Get-PatchBranch 3) -and $state3.base -eq $tip -and (Invoke-TestGit -C $worktree rev-parse HEAD).Trim() -eq $tip) "$(Get-WorktreeBranch) :: $($state3.base) :: $tip"
Assert-Test "$case`: the change is the pull request before the commit of DAT" ((Get-WorktreeStatus) -eq 'A  d.txt' -and -not (Test-Path -LiteralPath (Join-Path $worktree 'Mapper.txt')) -and $state3.source.pickCommit -match '^[0-9a-f]{40}$' -and $state3.source.pickCommit -ne $three.Master -and
	$state3.source.masterCommit -eq $three.Master -and (Invoke-TestGit -C $worktree rev-parse "$($state3.source.pickCommit)^").Trim() -eq $two.Master) "$(Get-WorktreeStatus) :: $(ConvertTo-Json $state3.source)"
Assert-Test "$case`: the open patch PR is in the state, the prompt, and the top pane" (@($state3.otherPullRequests).Count -eq 1 -and $state3.otherPullRequests[0].url -eq $openPatch.html_url -and $r.Prompt.Contains("Replaces <ссылка>") -and $r.Prompt.Contains($openPatch.html_url) -and $r.Text -match 'Replaces\s') "$(ConvertTo-Json $state3.otherPullRequests) :: $($r.Prompt)"
Assert-Test "$case`: the prompt tells about the commits of DAT and -NoSync" (-not (Test-TestPlaceholders $r.Prompt) -and $r.Prompt.Contains('New-Ch0Commit.ps1') -and $r.Prompt.Contains($state3.source.pickCommit) -and $r.Prompt.Contains('`-NoSync`')) $r.Prompt

# ---- A branch that exists ----
$case = 'branch exists'
# Another task for the first check-in: its branch exists, and the worktree is not on it.
$t4 = Set-Fixture 1 -Copy 2
$r = Invoke-Patchback @('-Task', $t4.Task)
Assert-Test "$case`: refused, without a change" ($r.Code -eq 1 -and $r.Text.Contains("The branch $(Get-PatchBranch 1) exists in the local repository") -and (Test-NoChangeCalls $r -AllowContext) -and (Get-WorktreeBranch) -eq (Get-PatchBranch 3)) "exit $($r.Code) :: $($r.Text) :: $($r.Log)"

# ---- A release that has the commit ----
# The release started after the check-in. The main copy has no ref of it, as a narrow clone: the check fetches it into a
# temporary ref, and leaves no ref that no fetch updates.
$case = 'release with the commit'
$later = 'releases/CW20990201'
# A narrow main copy for this case, as the real clones: with the wildcard refspec of the test clone, git would update
# origin/<release> in each fetch of the branch.
$wide = @(Invoke-TestGit -C $main config --get-all remote.origin.fetch)
$null = Invoke-TestGit -C $main config --replace-all remote.origin.fetch '+refs/heads/master:refs/remotes/origin/master'
$null = Invoke-TestGit -C $main push -q origin "master:refs/heads/$later"
$t5 = Set-Fixture 1 -Copy 3 -StdRelease $later
$r = Invoke-Patchback @('-Task', $t5.Task)
$null = Invoke-TestGit -C $main config --unset-all remote.origin.fetch
foreach ($refspec in $wide) { $null = Invoke-TestGit -C $main config --add remote.origin.fetch $refspec }
Assert-Test "$case`: refused, without origin/<release> and the temporary ref of the check" ($r.Code -eq 1 -and $r.Text -match "The release branch $([regex]::Escape($later)) has the commit" -and -not (Test-MainRef "refs/remotes/origin/$later") -and -not @(Invoke-TestGit -C $main for-each-ref refs/patchback).Count -and (Test-NoChangeCalls $r -AllowContext)) "exit $($r.Code) :: $($r.Text) :: $(@(Invoke-TestGit -C $main for-each-ref refs/remotes) -join ' | ')"

# ---- A repository without cwsync and without a clone ----
# Glow: its bare origin has a Build.xml target Tool, and the check-in changes code of Tool and adds two files without a
# Build.xml above them: a document and a root Directory.Packages.props, which a build reads. Patchback clones the
# repository, makes its release worktree without a bin sync, and gives Claude the build2 command of the target and the
# line about the root file.
$case = 'another repository'
$glowOrigin = Join-Path $root 'origin\Glow.git'
$glowSource = Join-Path $root 'glow-source'
$null = Invoke-TestGit init -q --bare -b master $glowOrigin
$null = Invoke-TestGit clone -q $glowOrigin $glowSource
Set-TestRepositoryConfig $glowSource
function Set-GlowFile { param([string]$Name, [string]$Text) $path = Join-Path $glowSource $Name; $null = New-Item -ItemType Directory -Force (Split-Path $path); [IO.File]::WriteAllText($path, $Text) }
function Save-GlowCommit { param([string]$Message) $null = Invoke-TestGit -C $glowSource add -A; $null = Invoke-TestGit -C $glowSource commit -q -m $Message; (Invoke-TestGit -C $glowSource rev-parse HEAD).Trim() }
Set-GlowFile 'Tool\Build.xml' "<Build />`n"
Set-GlowFile 'Tool\Tool.csproj' "<Project />`n"
Set-GlowFile 'Tool\Code.cs' "class Code { }`n"
Set-GlowFile 'README.md' "Glow`n"
$null = Save-GlowCommit 'base'
$null = Invoke-TestGit -C $glowSource push -q origin master
$null = Invoke-TestGit -C $glowSource checkout -q -b $release
Set-GlowFile 'README.md' "Glow of the release`n"
$null = Save-GlowCommit 'A change of the release'
$null = Invoke-TestGit -C $glowSource push -q origin $release
$null = Invoke-TestGit -C $glowSource checkout -q -b pr20 master
Set-GlowFile 'Tool\Code.cs' "class Code { int Value; }`n"
Set-GlowFile 'docs\notes.md' "notes`n"
Set-GlowFile 'Directory.Packages.props' "<Project />`n"
$glowCommit = Save-GlowCommit 'Change the tool'
$null = Invoke-TestGit -C $glowSource push -q origin 'pr20:refs/pull/20/head'
$null = Invoke-TestGit -C $glowSource checkout -q master
$null = Invoke-TestGit -C $glowSource merge -q --squash pr20
$glowMaster = Save-GlowCommit 'WI01234567 - Glow tool (#20)'
$null = Invoke-TestGit -C $glowSource push -q origin master
$glowShort = $glowMaster.Substring(0, 7)
$g = [pscustomobject]@{ Task = '11111111-0000-4000-8000-000000000091'; Review = '22222222-0000-4000-8000-000000000091'; Dat = '33333333-0000-4000-8000-000000000091'; Workflow = '44444444-0000-4000-8000-000000000091'; Parent = 'bbbbbbbb-0000-4000-8000-000000000091'; CheckInTask = 'cccccccc-0000-4000-8000-000000000091'; Header = 'dddddddd-0000-4000-8000-000000000091' }
$glowFixture = [ordered]@{
	task = [ordered]@{
		Key = $g.Task; Url = "https://ediprod.test/ProcessTaskForJob/$($g.Task)"; Type = 'COD'; Title = 'Manually Patch STD'; Sequence = 822; Status = 'ASN'
		Workflow = [ordered]@{ Key = $g.Workflow; Title = 'WiseTechGlobal/Glow (Manually Patch STD 1)' }
		Job = $job; Notes = $null; Review = $null; PullRequests = @()
	}
	workflowTasks = [ordered]@{
		$g.Workflow = @(
			[ordered]@{ P9_PK = $g.Task; P9_Sequence = 822; P9_Type = 'COD'; P9_Status = 'ASN'; P9_Description = 'Manually Patch STD' }
			[ordered]@{ P9_PK = $g.Review; P9_Sequence = 823; P9_Type = 'CBC'; P9_Status = 'ASN'; P9_Description = 'Code Review' }
			[ordered]@{ P9_PK = $g.Dat; P9_Sequence = 824; P9_Type = 'CH2'; P9_Status = 'SUS'; P9_Description = 'Queue for DAT patchback to STD' }
		)
		$g.Parent = @([ordered]@{ P9_PK = $g.CheckInTask; P9_Sequence = 813; P9_Type = 'CH0'; P9_Status = 'CLS'; P9_Description = 'Queue for DAT Completion' })
	}
	notes = [ordered]@{}
	workflows = @([ordered]@{ FH_PK = $g.Parent; FH_CompletionStatement = 'WiseTechGlobal/Glow'; FH_Category = 'UDF' })
	checkIns = @([ordered]@{
		HeaderId = $g.Header; ProcessTask = $g.CheckInTask; Finished = '2099-01-05T00:00:00Z'; Title = 'WI01234567 - Glow tool'
		TestResults = "https://crikey.wtg.zone/TestResults/$($g.Header)"; PullRequests = @([ordered]@{ Repository = 'WiseTechGlobal/Glow'; Number = 20 })
	})
	repositories = [ordered]@{ $g.Header = @([ordered]@{ Repository = 'WiseTechGlobal/Glow'; Url = 'https://github.com/WiseTechGlobal/Glow'; PullRequest = 20; Commit = $glowMaster }) }
	releases = @([ordered]@{ Name = $release; Ring = 'STD' })
	pulls = [ordered]@{ '20' = [ordered]@{ title = 'WI01234567 - Glow tool'; commits = @([ordered]@{ sha = $glowCommit; message = 'Change the tool' }) } }
	search = @()
	compare = 'diverged'
}
[IO.File]::WriteAllText($env:PATCH_FIXTURE, (ConvertTo-Json -InputObject $glowFixture -Depth 8))
$r = Invoke-Patchback @('-Task', $g.Task)
$glowWorktree = Join-Path $root 'wt\Glow\releases_CW20990101'
$glowFolder = Get-RunFolder "STD_$glowShort"
$glowState = if (Test-Path -LiteralPath (Join-Path $glowFolder 'patchback.json')) { Read-State $glowFolder }
Assert-Test "$case`: exit 0, a clone, and no bin sync" ($r.Code -eq 0 -and $r.Log.Contains('Clone WiseTechGlobal/Glow') -and -not @($r.LogLines | Where-Object { $_.StartsWith('Sync ') }).Count -and (Test-Path -LiteralPath (Join-Path $root 'GitHub\WiseTechGlobal\Glow\.git'))) "exit $($r.Code) :: $($r.Text) :: $($r.Log)"
Assert-Test "$case`: the release worktree of Glow is on the patch branch, with the change" ((Invoke-TestGit -C $glowWorktree symbolic-ref --short HEAD).Trim() -eq "qgl-patcher/AEM/CW20990101/WI01234567$glowShort" -and (@(Invoke-TestGit -C $glowWorktree status --porcelain --untracked-files=no) -join ' | ') -eq 'A  Directory.Packages.props | M  Tool/Code.cs | A  docs/notes.md') "$(Invoke-TestGit -C $glowWorktree status --porcelain)"
Assert-Test "$case`: the state has the repository, the strategy, and the build" ($glowState.repository -eq 'WiseTechGlobal/Glow' -and $glowState.strategy -eq 'qgl' -and $glowState.binSync -eq $false -and $glowState.buildRequired -eq $true -and
	(@($glowState.buildTargets) -join ',') -eq (Join-Path 'Tool' 'Build.xml') -and (@($glowState.buildLoose) -join ',') -eq 'Directory.Packages.props,docs/notes.md' -and $glowState.worktree -eq $glowWorktree) (ConvertTo-Json $glowState -Depth 5)
$build2 = if ($IsLinux) { "build -NonInteractive -Mode FullBuild ""$(Join-Path $glowWorktree 'Tool/Build.xml')""" } else { "pwsh -NoProfile -File ""$(Join-Path $copy 'build2.ps1')"" -NonInteractive -Mode FullBuild ""$(Join-Path $glowWorktree 'Tool\Build.xml')""" }
Assert-Test "$case`: the prompt gives the build2 command, the root file, the version files, and nothing of cwsync" (-not (Test-TestPlaceholders $r.Prompt) -and $r.Prompt.Contains($build2) -and $r.Prompt -match 'сборка их читает: `Directory\.Packages\.props`\.' -and
	-not $r.Prompt.Contains('`docs/notes.md`') -and $r.Prompt.Contains('Это моё разрешение на `FullBuild`') -and $r.Prompt.Contains('`Versioning`') -and $r.Prompt -notmatch '\n\n   - ' -and $r.Prompt.Contains('WiseTechGlobal/Glow') -and
	$r.Prompt -notmatch 'myBuildChangedProjects|командой cwsync|Общие базы') $r.Prompt
Assert-Test "$case`: the top pane names the repository" ($r.Text -match "Release\s+WiseTechGlobal/Glow\s+STD\s+$([regex]::Escape($release))") $r.Text

# ---- pump, CWPump, and pull master in a release worktree ----
$case = 'guard'
$head = (Invoke-TestGit -C $worktree rev-parse HEAD).Trim()
foreach ($command in @(
	@{ Name = 'pump'; Script = 'pump.ps1'; Arguments = @('-WorkDir', $worktree) }
	@{ Name = 'CWPump'; Script = 'CWPump.ps1'; Arguments = @('-WorkDir', $worktree) }
	@{ Name = 'pull master'; Script = 'pull.ps1'; Arguments = @('-WorkDir', $worktree, '-Target', 'master') }
)) {
	$r = Invoke-TestScript -Script (Join-Path $copy $command.Script) -Arguments $command.Arguments -InputLines @()
	Assert-Test "$case`: $($command.Name) is refused" ($r.Code -eq 1 -and $r.Text -match "is a release worktree of '$([regex]::Escape($release))'" -and $r.Text -match "$([regex]::Escape($command.Name)) is refused here") "exit $($r.Code) :: $($r.Text)"
}
Assert-Test "$case`: the worktree did not change" ((Invoke-TestGit -C $worktree rev-parse HEAD).Trim() -eq $head -and (Get-WorktreeStatus) -eq 'A  d.txt') (Get-WorktreeStatus)
# The main copy has no mark: CWPump goes on there, and stops later, because the repository has no baseline.
$r = Invoke-TestScript -Script (Join-Path $copy 'CWPump.ps1') -Arguments @('-WorkDir', $main) -InputLines @()
Assert-Test "$case`: no refusal without the mark" ($r.Text -notmatch 'release worktree') "exit $($r.Code) :: $($r.Text)"

# ---- The release bin sync ----
# Sync-ReleaseBin of the copy with a replacement of the function that finds cwsync: it gives a script that records its
# arguments and origin/HEAD of the main copy at that moment, and ends with the exit code of the test. No cwsync runs.
$case = 'bin sync'
$record = Join-Path $root 'sync-record.json'
$recorder = Join-Path $root 'record-args.ps1'
Set-Content -LiteralPath $recorder -Encoding utf8 -Value @'
$head = git -C $env:PATCH_SYNC_MAIN symbolic-ref refs/remotes/origin/HEAD
[IO.File]::WriteAllText($env:PATCH_SYNC_RECORD, (ConvertTo-Json ([ordered]@{ arguments = @($args | ForEach-Object { "$_" }); head = "$head" })))
'the summary of the sync'
exit [int]$env:PATCH_SYNC_EXIT
'@
$driver = Join-Path $root 'sync-driver.ps1'
Set-Content -LiteralPath $driver -Encoding utf8 -Value (@(
	'param([string]$Worktree, [string]$Release)'
	". '$($testBarrier.Replace("'", "''"))'"
	'$ErrorActionPreference = ''Stop'''
	'. (Join-Path $PSScriptRoot ''scripts\Common\common.ps1'')'
	'function global:Resolve-TestCwSync { $env:PATCH_SYNC_PROGRAM }'
	'function global:Wait-TestCwSyncEnd { }'
	'Set-Alias Resolve-CwSync Resolve-TestCwSync -Scope Global'
	'Set-Alias Wait-CwSyncEnd Wait-TestCwSyncEnd -Scope Global'
	'try { Sync-ReleaseBin $Worktree $Release ''master''; ''SYNC DONE'' } catch { "SYNC FAILED: $($_.Exception.Message)"; exit 1 }'
) -join "`n")
$env:PATCH_SYNC_PROGRAM = $recorder
$env:PATCH_SYNC_RECORD = $record
$env:PATCH_SYNC_MAIN = $main
$env:PATCH_SYNC_EXIT = '0'
$r = Invoke-TestScript -Script $driver -Arguments @($worktree, $release) -InputLines @()
$seen = if (Test-Path -LiteralPath $record) { [IO.File]::ReadAllText($record) | ConvertFrom-Json }
Assert-Test "$case`: cwsync gets the worktree, no database upgrade, and plain progress" ($r.Code -eq 0 -and $r.Text -match 'SYNC DONE' -and $r.Text -match 'the summary of the sync' -and (@($seen.arguments) -join ' ') -eq "run -r $worktree --skip-upgrade-dbs --progress plain") "exit $($r.Code) :: $($r.Text) :: $(@($seen.arguments) -join ' ')"
Assert-Test "$case`: origin/HEAD is the release branch for cwsync, and master after it" ($seen.head -eq "refs/remotes/origin/$release" -and (Get-OriginHead) -eq 'refs/remotes/origin/master') "$($seen.head) :: $(Get-OriginHead)"
$env:PATCH_SYNC_EXIT = '3'
$r = Invoke-TestScript -Script $driver -Arguments @($worktree, $release) -InputLines @()
Assert-Test "$case`: a failure of cwsync stops the run, and origin/HEAD is master again" ($r.Code -eq 1 -and $r.Text -match 'SYNC FAILED: cwsync could not bring the bin of .* \(exit code 3\)' -and (Get-OriginHead) -eq 'refs/remotes/origin/master') "exit $($r.Code) :: $($r.Text) :: $(Get-OriginHead)"

Complete-Test
