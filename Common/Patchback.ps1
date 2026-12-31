# The manual patch of a check-in of master to a release ring (Patchback): the task of the patch and its source in ediProd,
# the pull requests on GitHub, the state of a run, the release worktree with the bin of its release, and the patch branch
# with the change of the source pull request.
#
# DAT patches a check-in to each ring. When it cannot, it makes a workflow "<title> (Manually Patch <RING> <n>)" with a
# coding task "Manually Patch <RING>", a code review, and the task of DAT for the ring. Patchback prepares the patch of
# such a task, and one Claude agent resolves the conflicts and builds. FinishPatchback publishes the result.
#
# A release worktree is the worktree of a release branch, at the path that Get-WtPath gives for the branch, such as
# D:\wt\CW\CW20261029. All patches of the release use it, one at a time: after a patch, it is on the branch of that patch.
# Its bin holds the build of the release, not of master. Two files in its Git folder (Get-CheckoutGitDir) tell this:
#   release-worktree     The name of the release branch. pump, CWPump, and pull master refuse a checkout with this mark.
#   patchback-run.json   The run that uses the worktree: { pid, processStartedAt, folder, task }.

# The repository of a patch is the repository of the check-in. The release worktree of a repository of this list gets the
# bin of its release with cwsync, and the agent builds the changed projects with dotnet build against it: QGL takes about
# an hour there. Each other repository has no release bin: the agent builds the Build.xml targets of the patch with
# build2, and QuickGetLatest takes their dependencies from DAT.
$patchbackCwSyncRepositories = @('WiseTechGlobal/CargoWise')
# The files that no build reads: a patch that changes another file needs a build (Get-PatchbackBuildPlan). Projects embed
# schemas, XML, JSON, and text files (BannedSymbols.txt is an input of the analyzers), and Directory.Build.props,
# global.json, and .editorconfig change builds.
$patchbackNoBuildExtensions = '.md', '.png', '.jpg', '.jpeg', '.gif', '.svg', '.ico', '.bmp'
$patchbackNoBuildNames = '.gitignore', '.gitattributes', 'CODEOWNERS', 'LICENSE'
# The type of the task of DAT that patches each ring.
$patchbackRingTaskTypes = [ordered]@{ DPR = 'CH1'; STD = 'CH2'; GP1 = 'CHG'; GP2 = 'CH4' }
# The types of the tasks of a check-in to master.
$patchbackCheckInTaskTypes = 'CH0', 'CHK'
# The model and the effort of the agent of a patch: it resolves conflicts in code that it did not write. Patchback and
# ResumeAgent use them.
$patchbackClaudeModel = 'opus'
$patchbackClaudeEffort = 'xhigh'
$patchbackStateName = 'patchback.json'
$patchbackRunMarkName = 'patchback-run.json'
$releaseWorktreeMarkName = 'release-worktree'
# The lock of the release bin sync: origin/HEAD of a repository is one for its main copy and all its worktrees.
$releaseBinSyncMutexName = Get-SharedLockName 'Scripts.ReleaseBinSync'

# ---- Git ----

# Runs git in a folder. A failure does not stop the script: Code tells the result. Returns Code, Lines and Text (the
# output, without the error output: a warning of git is not a line of the result), and Message (the error output and the
# output, for a message about a failure).
function Invoke-PatchbackGit {
	param([string]$Root, [string[]]$Arguments)
	$ErrorActionPreference = 'Continue'
	$output = @(& git -C $Root @Arguments 2>&1)
	$code = $LASTEXITCODE
	$ErrorActionPreference = 'Stop'
	$lines = @($output | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" })
	$errors = @($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" })
	[pscustomobject]@{ Code = $code; Lines = $lines; Text = ($lines -join "`n").Trim(); Message = ((@($errors) + @($lines)) -join ' ').Trim() }
}

# Waits for a named lock: short waits keep Ctrl+C responsive. Shows What once while another run holds the lock. A run that
# ended without a release leaves the lock to the next one.
function Wait-PatchbackMutex {
	param([System.Threading.Mutex]$Mutex, [string]$What)
	$told = $false
	while ($true) {
		try { if ($Mutex.WaitOne(2000)) { return } } catch [System.Threading.AbandonedMutexException] { return }
		if (-not $told) { Write-Host "Waiting for $What..." -ForegroundColor DarkGray; $told = $true }
	}
}

# ---- The repository ----

# How the agent builds a patch of the repository: cwsync (the release bin of cwsync and dotnet build of the changed
# projects) or qgl (build2 of the Build.xml targets of the patch).
function Get-PatchbackStrategy {
	param([string]$Repository)
	if ($Repository -in $patchbackCwSyncRepositories) { 'cwsync' } else { 'qgl' }
}

# Whether the name of a repository of Crikey can be the repository of a patch: owner/name with the characters of GitHub,
# and the default owner of Configuration\Paths.json. The name goes into paths, links, and commands of git.
function Test-PatchbackRepositoryName {
	param([string]$Repository)
	if ($Repository -notmatch '^(?<owner>[A-Za-z0-9-]+)/(?<name>[A-Za-z0-9._-]+)\z') { return $false }
	$Matches['name'] -notin '.', '..' -and $Matches['owner'] -ieq (Get-PathsConfig).defaultOwner
}

# The build of a patch in a repository of the qgl strategy, from the files that the patch changes (paths of the worktree,
# with /): Targets are the Build.xml files nearest above each file (relative paths with \), and Loose the changed files
# without one. Required tells that the patch changes a file that a build can read: not of $patchbackNoBuildExtensions or
# $patchbackNoBuildNames. Then only such files give targets: a document must not add a large target, such as the
# .github\build.xml of a repository, to the build.
function Get-PatchbackBuildPlan {
	param([string]$Worktree, [string[]]$Files)
	$targets = [System.Collections.Generic.List[string]]::new()
	$buildTargets = [System.Collections.Generic.List[string]]::new()
	$required = $false
	$loose = [System.Collections.Generic.List[string]]::new()
	foreach ($file in @($Files | Where-Object { $_ } | Sort-Object -Unique)) {
		$target = $null
		$folder = Split-Path ($file.Replace('/', [IO.Path]::DirectorySeparatorChar)) -Parent
		while ($true) {
			$candidate = if ($folder) { Join-Path $folder 'Build.xml' } else { 'Build.xml' }
			# The file system of Windows ignores the letter case: build.xml is found too.
			if (Test-Path -LiteralPath (Join-Path $Worktree $candidate) -PathType Leaf) { $target = $candidate; break }
			if (-not $folder) { break }
			$folder = Split-Path $folder -Parent
		}
		if ($target) { if (-not $targets.Contains($target)) { $targets.Add($target) } } else { $loose.Add($file) }
		if (Test-PatchbackBuildFile $file) {
			$required = $true
			if ($target -and -not $buildTargets.Contains($target)) { $buildTargets.Add($target) }
		}
	}
	[pscustomobject]@{ Targets = @(if ($required) { $buildTargets } else { $targets }); Required = $required; Loose = @($loose) }
}

# Whether a build can read a changed file: a file not of $patchbackNoBuildExtensions or $patchbackNoBuildNames.
function Test-PatchbackBuildFile {
	param([string]$File)
	[IO.Path]::GetExtension($File) -notin $patchbackNoBuildExtensions -and [IO.Path]::GetFileName($File) -notin $patchbackNoBuildNames
}

# The files that the patch changes in the release worktree now: the change of the cherry-pick without a commit, with its
# conflicts, and the commits of the patch branch after its base.
function Get-PatchbackChangedFiles {
	param([string]$Worktree, [string]$Base)
	# Without renames: a renamed file counts at its old place too.
	$arguments = @('-c', 'core.quotepath=false', 'diff', '--name-only', '--no-renames') + @(if ($Base) { $Base } else { 'HEAD' })
	$diff = Invoke-PatchbackGit $Worktree $arguments
	if ($diff.Code) { throw "git could not list the changed files of the release worktree $($Worktree): $($diff.Message)" }
	@($diff.Lines | Where-Object { $_.Trim() })
}

# ---- The task and its source ----

# The ring in the description of the task of a manual patch, such as "Manually Patch STD", or $null.
function Get-PatchbackRing {
	param([string]$Description)
	if ("$Description".Trim() -match '^(?i)Manually Patch (DPR|STD|GP1|GP2)\b') { $Matches[1].ToUpperInvariant() }
}

# The title of the workflow whose check-in a workflow of a manual patch patches: the title without its end
# " (Manually Patch <RING> <n>)". $null for a title without that end.
function Get-PatchbackParentTitle {
	param([string]$Title)
	if ("$Title" -match '^(?<parent>.+?)\s*\((?i:Manually Patch (?:DPR|STD|GP1|GP2))(?:\s+\d+)?\)\s*$') { $Matches['parent'].Trim() }
}

# The open tasks that follow the patch in its workflow, from the rows of Get-PaveWorkflowTasks: the code review (CBC) and
# the task of DAT for a ring. Each is { id; type; description }, as the state file keeps them.
function Get-PatchbackFollowingTasks {
	param([object[]]$Tasks)
	$types = @('CBC') + @($patchbackRingTaskTypes.Values)
	@($Tasks | Where-Object { $_ -and $_.P9_Status -notin 'CLS', 'CAN' -and $_.P9_Type -in $types } | ForEach-Object {
		[ordered]@{ id = ([string]$_.P9_PK).ToLowerInvariant(); type = [string]$_.P9_Type; description = [string](ConvertTo-PaveText $_.P9_Description) }
	})
}

# The check-in that a line "Patch: https://crikey.wtg.zone/TestResults/<key>" in the notes of the task of DAT names, or
# $null. DAT patches that check-in, whatever the other rules find.
function Get-PatchbackOverrideHeader {
	param([string]$Notes)
	if ("$Notes" -match "(?i)Patch:\s*\S*?crikey\.wtg\.zone/TestResults/($paveGuidPattern)") { $Matches[1].ToLowerInvariant() }
}

# The tasks of the check-in that a manual patch patches: for each workflow of the job with the title, its last closed CH0
# or CHK task, as { Workflow; Task; Type }. The OData set of the workflows keeps the title of a workflow in
# FH_CompletionStatement.
function Find-PatchbackCheckInTasks {
	param([object]$Session, [string]$JobKey, [string]$Title)
	$job = ConvertTo-WorkGuid $JobKey
	if (-not $job -or -not $Title) { return @() }
	$filter = "FH_ParentId eq $job and FH_CompletionStatement eq '$($Title.Replace("'", "''"))'"
	$rows = @(Get-PaveODataRecords $Session '/odata/BufferManagement/BMWorkflows' -Filter $filter -Select 'FH_PK', 'FH_CompletionStatement', 'FH_Category' -Top 50 -What 'the workflows of the job')
	@(foreach ($row in @($rows | Where-Object { $_ -and [string]$_.FH_Category -ne 'JOB' -and (ConvertTo-PaveText $_.FH_CompletionStatement) -ceq (ConvertTo-PaveText $Title) })) {
		$workflow = ConvertTo-WorkGuid $row.FH_PK
		if (-not $workflow) { continue }
		$closed = @(Get-PaveWorkflowTasks $Session $workflow | Where-Object { $_.P9_Type -in $patchbackCheckInTaskTypes -and $_.P9_Status -eq 'CLS' }) | Select-Object -Last 1
		if ($closed) { [pscustomobject]@{ Workflow = $workflow; Task = ([string]$closed.P9_PK).ToLowerInvariant(); Type = [string]$closed.P9_Type } }
	})
}

# ---- The source pull request ----

# The commits of a pull request in their order: Sha and Headline, the first line of the message.
function Get-PatchbackPullRequestCommits {
	param([string]$Repository, [int]$Number)
	$pages = Invoke-GitHubApi @('--paginate', '--slurp', "repos/$Repository/pulls/$Number/commits?per_page=100") "return the commits of the pull request $Number of $Repository"
	@($pages | ForEach-Object { $_ } | Where-Object { $_ -and $_.sha } | ForEach-Object {
		[pscustomobject]@{ Sha = ([string]$_.sha).ToLowerInvariant(); Headline = @("$($_.commit.message)" -split '\r?\n')[0] }
	})
}

# How Patchback takes the change of the source pull request, from its commits. At a check-in, DAT adds commits
# "Applying ...SpecialFileHandler..." with generated files, which a release makes itself. Kind:
#   Master          No commit of DAT: the squash commit of master is the change.
#   PreDat          Commits of DAT at the end: the change is the last commit before them (PreDat), without the content
#                   that the merges from master brought. New-PatchbackPickCommit makes its commit.
#   MasterAfterDat  The developer committed after a commit of DAT, or the pull request starts with one: Patchback takes the
#                   squash commit, and the agent removes the changes of DAT.
# Also DatCommits (the commits of DAT) and Head (the last commit).
function Get-PatchbackPickPlan {
	param([object[]]$Commits)
	$list = @($Commits | Where-Object { $_ })
	$dat = @(for ($index = 0; $index -lt $list.Count; $index++) { if ($list[$index].Headline -match '^Applying .*SpecialFileHandler') { $index } })
	$head = if ($list.Count) { $list[-1].Sha }
	if (-not $dat.Count) { return [pscustomobject]@{ Kind = 'Master'; PreDat = $null; DatCommits = @(); Head = $head } }
	$datCommits = @($dat | ForEach-Object { $list[$_].Sha })
	$after = @($list | Select-Object -Skip ($dat[0] + 1) | Where-Object { $_.Headline -notmatch '^Applying ' })
	if ($dat[0] -eq 0 -or $after.Count) { return [pscustomobject]@{ Kind = 'MasterAfterDat'; PreDat = $null; DatCommits = $datCommits; Head = $head } }
	[pscustomobject]@{ Kind = 'PreDat'; PreDat = $list[$dat[0] - 1].Sha; DatCommits = $datCommits; Head = $head }
}

# The pull requests to a release branch whose titles have the work item and the short commit of master: the patches of
# this check-in, of DAT ("<WI> <sha7> <RING> Auto") or of a person. A work item can have more check-ins, each with its own
# patches: the work item alone does not tell the check-in. Returns Number, Title, Url, Author, and State (MERGED, OPEN, or
# CLOSED).
function Find-PatchbackPullRequests {
	param([string]$Repository, [string]$Release, [string]$WorkItem, [string]$ShortCommit)
	$found = Invoke-GitHubApi @('-X', 'GET', 'search/issues', '-f', "q=repo:$Repository is:pr base:$Release in:title $WorkItem", '-f', 'per_page=100') "return the pull requests of $WorkItem to $Release"
	@($found.items | Where-Object {
		$title = [string]$_.title
		$_ -and $title.IndexOf($WorkItem, [StringComparison]::OrdinalIgnoreCase) -ge 0 -and $title.IndexOf($ShortCommit, [StringComparison]::OrdinalIgnoreCase) -ge 0
	} | ForEach-Object {
		[pscustomobject]@{
			Number = [int]$_.number; Title = ConvertTo-PaveText $_.title; Url = [string]$_.html_url; Author = [string]$_.user.login
			State = $(if ($_.pull_request.merged_at) { 'MERGED' } elseif ([string]$_.state -eq 'open') { 'OPEN' } else { 'CLOSED' })
		}
	})
}

# Whether a release branch on GitHub has the commit, by the comparison of GitHub: a read without a fetch, for a run that
# changes nothing.
function Test-PatchbackCommitOnGitHub {
	param([string]$Repository, [string]$Release, [string]$Commit)
	$compare = Invoke-GitHubApi @("repos/$Repository/compare/$Release...$Commit", '--jq', '{status: .status}') "compare $Release with the commit $Commit"
	[string]$compare.status -in 'behind', 'identical'
}

# Whether the ref of a release in a checkout has the commit. Both must be in the repository: the caller fetches them.
function Test-PatchbackCommitInRelease {
	param([string]$Root, [string]$Ref, [string]$Commit)
	$result = Invoke-PatchbackGit $Root @('merge-base', '--is-ancestor', $Commit, $Ref)
	if ($result.Code -notin 0, 1) { throw "git could not compare the commit $Commit with the release branch ($Ref): $($result.Message)" }
	$result.Code -eq 0
}

# ---- The state of a run ----

# The state of a run, patchback.json in its folder, as a hashtable, or $null.
function Read-PatchbackState {
	param([string]$Folder)
	if (-not $Folder) { return $null }
	$path = Join-Path $Folder $patchbackStateName
	if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
	try { Read-AgentState $path } catch { $null }
}

function Save-PatchbackState {
	param([string]$Folder, [System.Collections.IDictionary]$State)
	Write-AgentFile (Join-Path $Folder $patchbackStateName) (ConvertTo-Json -InputObject $State -Depth 8)
}

# The last run of a task in the folder of its job: Folder and State, or $null.
function Find-PatchbackRun {
	param([string]$JobFolder, [string]$TaskId)
	if (-not $JobFolder) { return $null }
	@(Get-ChildItem -LiteralPath (Join-Path $JobFolder 'Patchback') -Directory -ErrorAction SilentlyContinue | ForEach-Object {
		$state = Read-PatchbackState $_.FullName
		if ($state -and [string]$state.task -ieq $TaskId) { [pscustomobject]@{ Folder = $_.FullName; State = $state; Started = [string]$state.started } }
	} | Sort-Object Started -Descending) | Select-Object -First 1
}

# The folder of a new run: <job folder>\Patchback\<RING>_<sha7>. A folder with the state of another run keeps it, and the
# new run gets <RING>_<sha7>_2, and so on. A run of the task that stopped while Patchback prepared it gets its folder again.
function Get-PatchbackFolder {
	param([string]$JobFolder, [string]$Name, [string]$TaskId)
	$root = Join-Path $JobFolder 'Patchback'
	for ($copy = 1; ; $copy++) {
		$folder = Join-Path $root $(if ($copy -eq 1) { $Name } else { "$($Name)_$copy" })
		$state = Read-PatchbackState $folder
		if (-not $state -and -not (Test-Path -LiteralPath (Join-Path $folder $patchbackStateName))) { return $folder }
		if ($state -and [string]$state.task -ieq $TaskId -and $state.phase -eq 'prepare') { return $folder }
	}
}

# ---- The release worktree ----

# The path of the worktree of a release branch of a main copy, with its root and the main copy (Get-WtPath).
function Get-ReleaseWorktreePath {
	param([string]$MainCopy, [string]$Release)
	Push-Location -LiteralPath $MainCopy
	try { Get-WtPath $Release } finally { Pop-Location }
}

# The release branch of a release worktree, from the mark in the Git folder of the checkout of a folder, or $null.
function Get-ReleaseWorktreeMark {
	param([string]$Path = (Get-Location).Path)
	$ErrorActionPreference = 'Continue'
	$gitDir = git -C $Path rev-parse --path-format=absolute --git-dir 2>$null
	$code = $LASTEXITCODE
	$ErrorActionPreference = 'Stop'
	if ($code -ne 0 -or -not $gitDir) { return $null }
	$file = Join-Path "$gitDir".Replace('/', [IO.Path]::DirectorySeparatorChar) $releaseWorktreeMarkName
	if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { return $null }
	$release = "$([IO.File]::ReadAllText($file))".Trim()
	if ($release) { $release }
}

function Set-ReleaseWorktreeMark {
	param([string]$Root, [string]$Release)
	[IO.File]::WriteAllText((Join-Path (Get-CheckoutGitDir $Root) $releaseWorktreeMarkName), "$Release`n", [Text.UTF8Encoding]::new($false))
}

# Stops the script when the folder is in a release worktree: Command, such as pump, would bring master into it. A run of
# a person waits for a key first, as the window may close.
function Assert-NotReleaseWorktree {
	param([string]$Command, [string]$Path = (Get-Location).Path)
	$release = Get-ReleaseWorktreeMark $Path
	if (-not $release) { return }
	Write-Host "Error: this checkout is a release worktree of '$release'. $Command is refused here: it would merge master and copy the bin of master into the worktree." -ForegroundColor Red
	Write-Host "A release worktree keeps the code and the bin of its release. Patchback makes it and updates it." -ForegroundColor Yellow
	if (-not [Console]::IsInputRedirected) { Wait-AnyKey }
	exit 1
}

# The run that uses a worktree, from patchback-run.json in its Git folder: pid, processStartedAt, folder, and task. $null
# without the file.
function Read-PatchbackRunMark {
	param([string]$GitDir)
	$path = Join-Path $GitDir $patchbackRunMarkName
	if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
	try { [IO.File]::ReadAllText($path) | ConvertFrom-Json -DateKind String } catch { $null }
}

# Records that this run uses the worktree.
function Write-PatchbackRunMark {
	param([string]$GitDir, [string]$Folder, [string]$TaskId)
	$started = try { (Get-Process -Id $PID).StartTime.ToUniversalTime().ToString('o', [cultureinfo]::InvariantCulture) } catch { $null }
	Write-AgentFile (Join-Path $GitDir $patchbackRunMarkName) (ConvertTo-Json -InputObject ([ordered]@{ pid = $PID; processStartedAt = $started; folder = $Folder; task = $TaskId }))
}

# Removes the mark of this run from a worktree. A run that stopped before its agent started does not use the worktree, also
# while the shell of its tab stays open.
function Clear-PatchbackRunMark {
	param([string]$Worktree)
	try {
		if (-not $Worktree -or -not (Test-Path -LiteralPath (Join-Path $Worktree '.git'))) { return }
		$gitDir = Get-CheckoutGitDir $Worktree
		$mark = Read-PatchbackRunMark $gitDir
		if ($mark -and [string]$mark.pid -eq [string]$PID) { Remove-Item -LiteralPath (Join-Path $gitDir $patchbackRunMarkName) -ErrorAction SilentlyContinue }
	} catch {
		# The mark stays: the next run reads the process of the mark.
	}
}

# Whether the process of a run mark runs: a process with its ID and its start time, not this process. A new process can
# get the ID of one that ended: its start time is different. A process that does not give its start time counts as the
# process of the mark.
function Test-PatchbackRunAlive {
	param([object]$Mark)
	$id = 0
	if (-not $Mark -or -not [int]::TryParse([string]$Mark.pid, [ref]$id) -or $id -eq $PID) { return $false }
	$process = Get-Process -Id $id -ErrorAction SilentlyContinue
	if (-not $process) { return $false }
	$recorded = [datetime]::MinValue
	$styles = [Globalization.DateTimeStyles]::AssumeUniversal -bor [Globalization.DateTimeStyles]::AdjustToUniversal
	if (-not [datetime]::TryParse([string]$Mark.processStartedAt, [cultureinfo]::InvariantCulture, $styles, [ref]$recorded)) { return $true }
	$started = try { $process.StartTime.ToUniversalTime() } catch { $null }
	if (-not $started) { return $true }
	[Math]::Abs(($started - $recorded).TotalSeconds) -le 1
}

# The run that uses the worktree now, or $null: the state in its folder has a phase other than finished, and its process
# runs or a process runs its Claude session. The top pane of a run can end, such as after Ctrl+C, while its agent works
# in the worktree. Returns the mark with the state.
function Get-ReleaseWorktreeUser {
	param([string]$GitDir)
	$mark = Read-PatchbackRunMark $GitDir
	if (-not $mark) { return $null }
	$state = Read-PatchbackState ([string]$mark.folder)
	if (-not $state -or $state.phase -eq 'finished') { return $null }
	if (-not (Test-PatchbackRunAlive $mark) -and -not ($state.claudeSession -and @(Get-OpenAgentSessions @([string]$state.claudeSession)).Count)) { return $null }
	[pscustomobject]@{ Pid = [int]$mark.pid; Folder = [string]$mark.folder; Task = [string]$mark.task; State = $state }
}

# What is at the path of a release worktree. This function only reads. Returns:
#   Path, Exists   The folder is a worktree of the main copy.
#   Branch, Head   Its branch ($null for a detached HEAD) and its commit.
#   GitDir         Its Git folder.
#   Problem        Why Patchback cannot use or make the worktree, or $null: Patchback does not repair it.
function Get-ReleaseWorktreeState {
	param([string]$MainCopy, [string]$Path)
	$state = [pscustomobject]@{ Path = $Path; Exists = $false; Branch = $null; Head = $null; GitDir = $null; Problem = $null }
	$wanted = Get-BaselineNormalizedPath $Path
	$registered = $false
	foreach ($line in (Invoke-PatchbackGit $MainCopy @('worktree', 'list', '--porcelain')).Lines) {
		if ($line -match '^worktree\s+(.+)$' -and (Get-BaselineNormalizedPath (ConvertTo-WtBasePath $Matches[1].Trim().Replace('/', [IO.Path]::DirectorySeparatorChar))) -ieq $wanted) { $registered = $true }
	}
	if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
		if (Test-Path -LiteralPath $Path) { $state.Problem = "$Path exists, but it is not a folder." }
		elseif ($registered) { $state.Problem = "git has a worktree at $Path, but its folder does not exist. Run 'git -C ""$MainCopy"" worktree prune', then run Patchback again." }
		return $state
	}
	$common = Invoke-PatchbackGit $Path @('rev-parse', '--path-format=absolute', '--git-common-dir')
	$isWorktree = $common.Code -eq 0 -and $common.Lines.Count -and (Get-BaselineNormalizedPath $common.Lines[0]) -ieq (Get-BaselineNormalizedPath (Join-Path $MainCopy '.git')) -and
		(Test-Path -LiteralPath (Join-Path $Path '.git') -PathType Leaf)
	if (-not $isWorktree) {
		# An empty folder is no worktree yet: git makes the worktree in it.
		if (@(Get-ChildItem -LiteralPath $Path -Force | Select-Object -First 1).Count) { $state.Problem = "$Path exists, but it is not a worktree of $MainCopy. Move or delete the folder, then run Patchback again." }
		return $state
	}
	$state.Exists = $true
	$state.GitDir = Get-CheckoutGitDir $Path
	$branch = Invoke-PatchbackGit $Path @('symbolic-ref', '--short', '-q', 'HEAD')
	if ($branch.Code -eq 0 -and $branch.Text) { $state.Branch = $branch.Text }
	$state.Head = (Invoke-PatchbackGit $Path @('rev-parse', '--verify', '-q', 'HEAD')).Text
	$operation = foreach ($item in @(@('CHERRY_PICK_HEAD', 'a cherry-pick', 'cherry-pick'), @('REVERT_HEAD', 'a revert', 'revert'), @('MERGE_HEAD', 'a merge', 'merge'), @('rebase-merge', 'a rebase', 'rebase'), @('rebase-apply', 'a rebase', 'rebase'))) {
		if (Test-Path -LiteralPath (Join-Path $state.GitDir $item[0])) { , $item; break }
	}
	$where = if ($state.Branch) { "on the branch $($state.Branch)" } else { 'with a detached HEAD' }
	if ($operation) {
		$state.Problem = "The release worktree $Path ($where) has $($operation[1]) in progress. Finish it, or abort it with 'git -C ""$Path"" $($operation[2]) --abort', then run Patchback again."
		return $state
	}
	$status = Invoke-PatchbackGit $Path @('-c', 'core.quotepath=false', 'status', '--porcelain', '--untracked-files=no')
	if ($status.Code) { $state.Problem = "git could not read the status of the release worktree $($Path): $($status.Message)" }
	elseif ($status.Lines.Count) {
		$files = @($status.Lines | Select-Object -First 3 | ForEach-Object { $_.Substring([Math]::Min(3, $_.Length)) }) -join ', '
		$state.Problem = "The release worktree $Path ($where) has changes of $($status.Lines.Count) tracked files, such as $files. Commit, stash, or discard them, then run Patchback again."
	}
	$state
}

# Makes a missing release worktree, as branches does without a tab: a copy of the baseline in a repository with a
# baseline (Configuration\Paths.json), or else a worktree of git with the extra folders and the untracked content of the
# main copy, without its build output. The branch tracks origin/<release>, which the caller fetched; a local release
# branch is used as it is. The bin of the baseline is of the default branch: without NoSync, cwsync brings the bin of the
# release next (Sync-ReleaseBin).
function New-ReleaseWorktree {
	param([string]$MainCopy, [string]$Release, [object]$Location, [switch]$NoSync)
	# The steps that make the worktree ask nothing here: a failure deletes the incomplete worktree.
	$UnattendedRun = $true
	$path = $Location.WtPath
	if (-not (Test-Path -LiteralPath $Location.WtRoot)) { $null = New-Item -ItemType Directory -Path $Location.WtRoot -Force }
	$hasLocal = (Invoke-PatchbackGit $MainCopy @('show-ref', '--verify', '--quiet', "refs/heads/$Release")).Code -eq 0
	# git gives a branch to one checkout: a copy of the baseline would fail only after the copy.
	$used = if ($hasLocal) { (Invoke-PatchbackGit $MainCopy @('for-each-ref', '--format=%(worktreepath)', "refs/heads/$Release")).Text }
	if ($used) { throw "The branch $Release is checked out in $($used.Replace('/', [IO.Path]::DirectorySeparatorChar)), and the release worktree $path needs it. Switch that checkout to another branch, then run Patchback again." }
	$entry = Get-BaselineConfig -Path $MainCopy
	Write-Host "Making the release worktree $path. This takes some minutes..." -ForegroundColor Cyan
	if ($entry -and $entry.baseline) {
		# The baseline scripts stop while cwsync runs, such as the bin sync of another release.
		Wait-CwSyncEnd
		New-BaselineWorktree -Baseline $entry -Path $path -BranchName $Release -Mode $(if ($hasLocal) { 'Existing' } else { 'Track' }) -ReleaseBranch -BinBySync:(-not $NoSync) | Out-Host
		return
	}
	$arguments = if ($hasLocal) { @('worktree', 'add', $path, $Release) } else { @('worktree', 'add', '--track', '-b', $Release, $path, "origin/$Release") }
	$add = Invoke-PatchbackGit $MainCopy $arguments
	if ($add.Code) {
		# git makes the branch before it can fail on the folder: the branch did not exist before.
		if (-not $hasLocal -and (Invoke-PatchbackGit $MainCopy @('show-ref', '--verify', '--quiet', "refs/heads/$Release")).Code -eq 0) { $null = Invoke-PatchbackGit $MainCopy @('branch', '-D', $Release) }
		throw "git could not make the release worktree $($path): $($add.Message)"
	}
	Copy-GitHubFolder $Location.MainRoot $path | Out-Host
	# The bin of a release worktree comes from cwsync or from the builds of the agent, not from the main copy of master.
	if ($entry) { Initialize-SourceWorktree -Entry $entry -Path $path -ReleaseBranch -BinBySync:(-not $NoSync) -NoBuildOutput | Out-Host }
}

# Makes the release worktree ready for a new patch and takes it for this run. An existing worktree must have no cherry-pick,
# merge, or rebase in progress, no changes of tracked files, and no other run that uses it: Patchback does not repair it. It
# goes to the local release branch, which tracks origin/<release>. A missing worktree is made. With NoSync, the release
# branch also gets the commits of origin: without it, the bin sync selects the commit. The worktree gets the mark of a
# release worktree and the mark of the run. One run at a time does this for a path. Returns Path, GitDir, and Created.
function Initialize-ReleaseWorktree {
	param([string]$MainCopy, [string]$Release, [object]$Location, [string]$Folder, [string]$TaskId, [switch]$NoSync)
	$path = $Location.WtPath
	$hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes((Get-BaselineNormalizedPath $path).ToLowerInvariant()))).Substring(0, 16)
	$mutex = [System.Threading.Mutex]::new($false, (Get-SharedLockName "Scripts.ReleaseWorktree.$hash"))
	try {
		Wait-PatchbackMutex $mutex "another Patchback, which prepares the release worktree $path"
		$state = Get-ReleaseWorktreeState $MainCopy $path
		if ($state.Exists) {
			$user = Get-ReleaseWorktreeUser $state.GitDir
			if ($user -and $user.Task -ine $TaskId) { throw (Get-ReleaseWorktreeBusyText $path $user) }
		}
		if ($state.Problem) { throw $state.Problem }
		$created = -not $state.Exists
		Push-Location -LiteralPath $(if ($state.Exists) { $path } else { $MainCopy })
		try {
			Write-Host "Fetching origin/$Release..." -ForegroundColor DarkGray
			Fetch-Branch $Release | Out-Host
			if ($LASTEXITCODE -ne 0) { throw "git could not fetch $Release from origin. Check with: git -C ""$MainCopy"" fetch origin $Release" }
			Ensure-FetchRefspec $Release | Out-Host
		} finally {
			Pop-Location
		}
		if ($state.Exists) {
			Write-PatchbackRunMark $state.GitDir $Folder $TaskId
			if ($state.Branch -ne $Release) {
				$hasLocal = (Invoke-PatchbackGit $path @('show-ref', '--verify', '--quiet', "refs/heads/$Release")).Code -eq 0
				$switch = Invoke-PatchbackGit $path $(if ($hasLocal) { @('switch', $Release) } else { @('switch', '-c', $Release, '--track', "origin/$Release") })
				if ($switch.Code) { throw "git could not switch the release worktree $path to $($Release): $($switch.Message)" }
				Write-Host "The release worktree $path is on $Release$(if ($state.Branch) { " (it was on $($state.Branch))" })." -ForegroundColor DarkGray
			}
		} else {
			New-ReleaseWorktree $MainCopy $Release $Location -NoSync:$NoSync
			$state = Get-ReleaseWorktreeState $MainCopy $path
			if (-not $state.Exists) { throw "The release worktree $path was not made." }
			Write-PatchbackRunMark $state.GitDir $Folder $TaskId
		}
		Set-ReleaseWorktreeMark $path $Release
		if ($NoSync) {
			$merge = Invoke-PatchbackGit $path @('merge', '--ff-only', "origin/$Release")
			if ($merge.Code) { throw "git could not bring $Release in $path to origin/$Release (git merge --ff-only): $($merge.Message)" }
		}
		[pscustomobject]@{ Path = $path; GitDir = $state.GitDir; Created = $created }
	} finally {
		try { $mutex.ReleaseMutex() } catch { }
		$mutex.Dispose()
	}
}

# The message for a release worktree that another run uses.
function Get-ReleaseWorktreeBusyText {
	param([string]$Path, [object]$User)
	$task = "$($User.State.job) $($User.State.taskDescription)".Trim()
	"The release worktree $Path is in use: Patchback of the task $($User.Task)$(if ($task) { " ($task)" }) works in it (process $($User.Pid), folder $($User.Folder)). Finish that patch, or close its tab, then run Patchback again."
}

# ---- The release bin ----

# The default branch of origin for a main copy: the branch of its entry in the baselines section of Paths.json, or else
# master or main. cwsync reads it from refs/remotes/origin/HEAD.
function Get-ReleaseDefaultBranch {
	param([string]$MainCopy)
	$entry = Get-BaselineConfig -Path $MainCopy
	if ($entry -and $entry.branch) { return [string]$entry.branch }
	$head = Invoke-PatchbackGit $MainCopy @('symbolic-ref', '--short', '-q', 'refs/remotes/origin/HEAD')
	if ($head.Code -eq 0 -and $head.Text -in 'origin/main', 'origin/master') { return $head.Text.Substring(7) }
	foreach ($name in 'master', 'main') {
		if ((Invoke-PatchbackGit $MainCopy @('show-ref', '--verify', '--quiet', "refs/remotes/origin/$name")).Code -eq 0) { return $name }
	}
	throw "origin of $MainCopy has no master and no main branch."
}

# Sets origin/HEAD of the main copy back to the default branch after a release bin sync that did not end, such as in a tab
# that closed: Sync-ReleaseBin points it to the release branch for cwsync. A sync that runs now holds the lock, and its
# origin/HEAD stays. With WhatIf, the function only tells. Returns whether origin/HEAD pointed to another branch.
function Repair-ReleaseSyncHead {
	param([string]$MainCopy, [string]$DefaultBranch, [switch]$WhatIf)
	$read = { (Invoke-PatchbackGit $MainCopy @('symbolic-ref', '-q', 'refs/remotes/origin/HEAD')).Text -replace '^refs/remotes/origin/', '' }
	$current = & $read
	if (-not $current -or $current -eq $DefaultBranch) { return $false }
	$mutex = [System.Threading.Mutex]::new($false, $releaseBinSyncMutexName)
	$locked = $false
	try {
		try { $locked = $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $locked = $true }
		if (-not $locked) { return $false }
		$current = & $read
		if (-not $current -or $current -eq $DefaultBranch) { return $false }
		if ($WhatIf) {
			Write-Host "What if: origin/HEAD of $MainCopy points to $current, not to $($DefaultBranch): a release bin sync did not end. Patchback would set it back to $DefaultBranch." -ForegroundColor Yellow
			return $true
		}
		$set = Invoke-PatchbackGit $MainCopy @('remote', 'set-head', 'origin', $DefaultBranch)
		if ($set.Code) { throw "origin/HEAD of $MainCopy points to $current, and git could not set it back to $($DefaultBranch): $($set.Message)" }
		Write-Host "Warning: origin/HEAD of $MainCopy pointed to $current, not to $($DefaultBranch): a release bin sync did not end. Patchback set it back to $DefaultBranch." -ForegroundColor Yellow
		$true
	} finally {
		if ($locked) { $mutex.ReleaseMutex() }
		$mutex.Dispose()
	}
}

# The cwsync program, or $null.
function Resolve-CwSync {
	Get-Command cwsync -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty Source
}

# Waits while a cwsync process runs: the baseline scripts stop then, and two runs of cwsync must not change origin/HEAD of
# one repository.
function Wait-CwSyncEnd {
	$told = $false
	while (Get-Process -Name cwsync -ErrorAction SilentlyContinue) {
		if (-not $told) { Write-Host 'Waiting for the cwsync that runs now (the baseline, or the bin of another release)...' -ForegroundColor DarkGray; $told = $true }
		Start-Sleep -Seconds 5
	}
}

# Brings the bin of a release worktree to the latest build of its release with cwsync. This is the only place that runs
# cwsync for a release. cwsync works only on the default branch of origin: it reads refs/remotes/origin/HEAD and refuses
# another current branch. Thus origin/HEAD points to the release branch for the time of the run, and then to the default
# branch again. That ref is one for the main copy and all its worktrees: a named lock lets one sync run at a time, and the
# sync waits for a cwsync that runs. --skip-upgrade-dbs: the shared databases have the version of master. cwsync resets the
# checkout to the commit of the build, which can be older than origin/<release>. A failure of cwsync throws.
function Sync-ReleaseBin {
	param([string]$Worktree, [string]$Release, [string]$DefaultBranch)
	$cwsync = Resolve-CwSync
	if (-not $cwsync) { throw 'cwsync is not on PATH: Patchback gets the bin of the release with it. Install cwsync, or give -NoSync for a worktree without the bin of the release.' }
	$mutex = [System.Threading.Mutex]::new($false, $releaseBinSyncMutexName)
	try {
		Wait-PatchbackMutex $mutex 'the release bin sync of another Patchback'
		Wait-CwSyncEnd
		$set = Invoke-PatchbackGit $Worktree @('remote', 'set-head', 'origin', $Release)
		if ($set.Code) { throw "git could not point origin/HEAD to $Release for cwsync: $($set.Message)" }
		$code = $null
		try {
			Write-Host "== cwsync run -r $Worktree --skip-upgrade-dbs ==" -ForegroundColor Cyan
			$ErrorActionPreference = 'Continue'
			# cwsync writes its progress to the error output, which goes to the console as it comes.
			& $cwsync run -r $Worktree --skip-upgrade-dbs --progress plain | Out-Host
			$code = $LASTEXITCODE
			$ErrorActionPreference = 'Stop'
		} finally {
			$back = Invoke-PatchbackGit $Worktree @('remote', 'set-head', 'origin', $DefaultBranch)
			if ($back.Code) { Write-Host "Warning: git could not set origin/HEAD back to $($DefaultBranch): $($back.Message) Run: git -C ""$Worktree"" remote set-head origin $DefaultBranch" -ForegroundColor Yellow }
		}
		if ($code -ne 0) { throw "cwsync could not bring the bin of $Release to $Worktree (exit code $code). Its output is above, and 'cwsync dir' gives the folder with its logs. Run Patchback again after the fix, or give -NoSync." }
	} finally {
		try { $mutex.ReleaseMutex() } catch { }
		$mutex.Dispose()
	}
}

# ---- The patch branch ----

# The name of the patch branch, as QuickGetLatest names it: qgl-patcher/<staff>/<the last part of the release
# branch>/<work item><the short commit of master>, such as qgl-patcher/AEM/CW20261029/WI0112286778875ed.
function Get-PatchbackBranchName {
	param([string]$Staff, [string]$Release, [string]$WorkItem, [string]$MasterCommit)
	"qgl-patcher/$Staff/$(@($Release -split '/')[-1])/$WorkItem$($MasterCommit.Substring(0, 7))"
}

# Where the repository has a branch: local, origin, or $null. Throws when origin does not give its branches: a branch
# there would go unnoticed.
function Find-PatchbackBranch {
	param([string]$Root, [string]$Branch)
	if ((Invoke-PatchbackGit $Root @('show-ref', '--verify', '--quiet', "refs/heads/$Branch")).Code -eq 0) { return 'local' }
	$remote = Invoke-PatchbackGit $Root @('ls-remote', '--exit-code', '--heads', 'origin', "refs/heads/$Branch")
	if ($remote.Code -eq 0) { return 'origin' }
	if ($remote.Code -ne 2) { throw "git could not list the branches of origin (exit code $($remote.Code)): $($remote.Message)" }
	$null
}

# Makes the patch branch in the release worktree at its commit, with create. Returns the commit.
function New-PatchbackBranch {
	param([string]$Worktree, [string]$Branch)
	$script = Join-Path (Split-Path $PSScriptRoot) 'create.ps1'
	$output = @(& (Get-Process -Id $PID).Path -NoProfile -File $script -NonInteractive -WorkDir $Worktree -BranchName $Branch -Mode Branch -NoPrefix 2>&1 | ForEach-Object { "$_" })
	$code = $LASTEXITCODE
	$line = @($output | Where-Object { $_.Trim() }) | Select-Object -Last 1
	$result = if ($line -and $line.TrimStart().StartsWith('{')) { try { $line | ConvertFrom-Json } catch { $null } }
	if ($code -eq 2) { throw "The branch $Branch exists$(if ($result.where) { " ($($result.where))" }): create did not make it." }
	if ($code -ne 0 -or $result.status -ne 'created' -or $result.branch -cne $Branch) {
		throw "create could not make the branch $Branch in $Worktree (exit code $code): $((@($output | Where-Object { $_.Trim() }) | Select-Object -Last 3) -join ' ')"
	}
	[string]$result.commit
}

# The commit with the change of a pull request before the commits of DAT, as New-Ch0Commit.ps1 of the core-patchback skill
# makes it: the tree of the last commit before them, with the merge base of that commit and master before the pull
# request as the parent. A cherry-pick of it applies only the change of the pull request, without the content that its
# merges from master brought. No ref names the commit, and the index and the files do not change.
function New-PatchbackPickCommit {
	param([string]$Root, [string]$MasterCommit, [string]$PreDat)
	$parent = Invoke-PatchbackGit $Root @('merge-base', "$MasterCommit^1", $PreDat)
	if ($parent.Code -or -not $parent.Text) { throw "git found no merge base of $PreDat and master before the pull request: $($parent.Message)" }
	$tree = Invoke-PatchbackGit $Root @('rev-parse', '--verify', '-q', "$PreDat^{tree}")
	if ($tree.Code -or -not $tree.Text) { throw "git could not read the tree of the commit $($PreDat): $($tree.Message)" }
	$commit = Invoke-PatchbackGit $Root @('commit-tree', $tree.Text, '-p', $parent.Text, '-m', 'The change of the pull request before the DAT check-in')
	if ($commit.Code -or $commit.Text -notmatch '^[0-9a-f]{40}$') { throw "git could not make the commit of the change before the DAT check-in: $($commit.Message)" }
	$commit.Text
}

# Brings the change of the source pull request into the patch branch without a commit: the agent makes the commit. Fetches
# the commit of master and the head of the pull request, makes the commit of a PreDat plan, and applies it with
# cherry-pick --no-commit. Returns PickCommit, Conflicts (the paths that git could not merge), and Changed (the count of
# the changed files). A failure without such paths throws.
function Invoke-PatchbackPick {
	param([string]$Worktree, [string]$MasterCommit, [int]$PullRequest, [object]$Plan)
	Write-Host "Fetching the commit $($MasterCommit.Substring(0, 7)) of master and the pull request $PullRequest..." -ForegroundColor DarkGray
	# Two fetches: git fetches nothing when origin does not have one of the refs.
	$fetches = @(
		Invoke-PatchbackGit $Worktree @('fetch', '--no-tags', 'origin', $MasterCommit)
		Invoke-PatchbackGit $Worktree @('fetch', '--no-tags', 'origin', "refs/pull/$PullRequest/head")
	)
	$needed = @($MasterCommit) + @(if ($Plan.Kind -eq 'PreDat') { $Plan.PreDat })
	$missing = @($needed | Where-Object { (Invoke-PatchbackGit $Worktree @('cat-file', '-e', "$_^{commit}")).Code -ne 0 })
	if ($missing.Count) { throw "git could not fetch the commits of the source pull request ($($missing -join ', ')): $(@($fetches | Where-Object Code | ForEach-Object Message) -join ' ')" }
	if ($fetches[1].Code) { Write-Host "Warning: git could not fetch the head of the pull request $($PullRequest): $($fetches[1].Message)" -ForegroundColor Yellow }
	$pick = if ($Plan.Kind -eq 'PreDat') { New-PatchbackPickCommit $Worktree $MasterCommit $Plan.PreDat } else { $MasterCommit }
	$parents = @((Invoke-PatchbackGit $Worktree @('rev-list', '--parents', '-n', '1', $pick)).Text -split '\s+' | Where-Object { $_ }).Count - 1
	$arguments = @('cherry-pick', '--no-commit') + @(if ($parents -gt 1) { '-m', '1' }) + @($pick)
	$applied = Invoke-PatchbackGit $Worktree $arguments
	$conflicts = @((Invoke-PatchbackGit $Worktree @('-c', 'core.quotepath=false', 'diff', '--name-only', '--diff-filter=U')).Lines | Where-Object { $_.Trim() })
	if ($applied.Code -and -not $conflicts.Count) { throw "git could not apply the commit $pick to $Worktree (git cherry-pick --no-commit): $($applied.Message)" }
	$changed = @((Invoke-PatchbackGit $Worktree @('status', '--porcelain', '--untracked-files=no')).Lines | Where-Object { $_.Trim() }).Count
	[pscustomobject]@{ PickCommit = $pick; Conflicts = $conflicts; Changed = $changed }
}
