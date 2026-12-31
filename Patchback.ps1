<#
.SYNOPSIS
Prepares the manual patch of a check-in of master to a release ring, and starts one Claude agent that completes it.

.DESCRIPTION
DAT patches each check-in of master to the release rings. When it cannot, it makes an ediProd workflow
"<title> (Manually Patch <RING> <n>)" with a coding task "Manually Patch <RING>" (DPR, STD, GP1, or GP2), a code review,
and the task of DAT for the ring. Patchback -Task <that coding task> prepares the patch, and then divides its tab: this
pane stays on the top with the links, and Claude (Opus, effort xhigh) works below it in the release worktree. Claude
resolves the conflicts and builds the patch, fixes the errors until the build passes, and asks you before a fix that
changes the behavior. Then it prepares the pull request, which FinishPatchback publishes after you agree.

The repository of the patch is the repository of the check-in: you select one when the check-in changed more than one,
and you patch the others yourself (the task of the patch is one for all). The build depends on the repository:
  WiseTechGlobal/CargoWise  cwsync brings the bin of the release, and Claude builds the changed projects with dotnet build
                            in the order of their dependencies (build-changed-projects; QGL takes about an hour there).
  Other repositories        No release bin: Claude builds the Build.xml targets of the patch (the Build.xml nearest above
                            each changed file) with build2, and QuickGetLatest takes their dependencies from DAT. The
                            build is needed when the patch changes a file that a build can read (not a document or a
                            picture); else the result can be ready with the build "not run" and its reason.

Patchback does these steps:
  1. It reads the task. GetContext saves the context of the job at the same time.
  2. It finds the check-in of master: a line "Patch: https://crikey.wtg.zone/TestResults/<key>" in the notes of the task
     of DAT names it; or else it is the check-in of the last closed CH0 or CHK task of the parent workflow, whose title
     is the title of the workflow without " (Manually Patch <RING> <n>)". Crikey gives the pull request, the commit of
     master, and the release branch of the ring. When these rules find no check-in, Patchback shows the check-ins of the
     work item, and you select one.
  3. It stops when the release branch has the commit, or when a pull request to the release branch with the work item
     and the short commit in its title is merged. An open one, of DAT (Auto) or of another person, does not stop it: the
     top pane and the prompt name it, and PR.md says that the patch replaces it. Close it yourself. Then Patchback clones
     a repository without a clone, with only its default branch.
  4. It takes the task with TakeTask.
  5. It makes the release worktree ready: the worktree of the release branch, at the path of worktrees
     (D:\wt\CW\CW20261029 for releases/CW20261029 of CargoWise, D:\wt\Glow\releases_CW20261029 of Glow). All patches of
     a release use it, one at a time. A missing worktree is made, which takes some minutes. An existing worktree must be
     clean: Patchback does not repair it. pump, CWPump, and pull master refuse a release worktree.
  6. In CargoWise, it brings the bin of the release into the worktree with cwsync (not with -NoSync). cwsync never
     upgrades a database here: the shared databases have the version of master.
  7. It makes the patch branch qgl-patcher/<staff>/<release>/<work item><short commit>, as QuickGetLatest names it, and
     applies the change of the pull request without a commit. Conflicts stay for the agent.
  8. It writes patchback.json into the folder of the run, <folder of the job>\Patchback\<RING>_<short commit>, and
     starts Claude with the prompt of Prompts\Patchback Claude.md.

A later Patchback for the same task continues its patch while the release worktree is on its branch: Claude continues in
its session, or in a new session when the session has no file. After FinishPatchback, Patchback shows the pull request.

The staff code of the branch name is "staff" of ~\ediProd.toml.

Exit codes:
  0    Patchback started the agent, showed the plan of -WhatIf, or showed the pull request of a finished patch.
  1    The task is not a task of a manual patch, the patch is not necessary or not possible now, or a step failed.
  130  Ctrl+C stopped Patchback.

.PARAMETER Task
The key or the ediProd link of the task "Manually Patch <RING>".

.PARAMETER ConfigFile
The settings file with the staff code. Default: ~\ediProd.toml.

.PARAMETER NoLogin
Does not start EdiLogin when ediProd does not accept the sign-in of the edi CLI, and gives -NoLogin to GetContext.

.PARAMETER NoSync
Does not bring the bin of the release with cwsync, in CargoWise. Linux has no cwsync: Patchback then does the same. The release branch of the worktree gets the commits of
origin. The bin of the worktree then can be of another commit, or missing.

.PARAMETER TabColor
The color of the tab, as #RRGGBB. Default: #FF32AE.

.PARAMETER WhatIf
Finds the check-in, the release branch, and the state of the release worktree, shows the plan, and changes nothing: no
TakeTask, no change in git, no division of the tab.

.PARAMETER Help
Shows this help.

.EXAMPLE
Patchback -Task a5013f44-3aa7-45ef-a5d4-491b12f08628 -WhatIf
Shows what Patchback would do for the task.

.EXAMPLE
[[command]] in ~\ediProd.toml: name = "Manual patchback", run = "Patchback", args = ["-Task", "{TaskKey}"], for = "Task", titles = ["Manually Patch *"], mode = "tab", tabColor = "#FF32AE"
The command of board, GetWIs, and rboard for a task "Manually Patch <RING>": Patchback runs in a new tab, which it divides.
#>

#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0)]
	[string]$Task,
	[string]$ConfigFile = [IO.Path]::Combine($HOME, 'ediProd.toml'),
	[switch]$NoLogin,
	[switch]$NoSync,
	[string]$TabColor = '#FF32AE',
	[switch]$WhatIf,
	[Alias('h')]
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
$PSNativeCommandUseErrorActionPreference = $false
. (Join-Path $PSScriptRoot 'Common\common.ps1')

trap {
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 130 }
	Write-ErrorLine ("Patchback: $($_.Exception.Message)")
	exit 1
}

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	return
}

$dash = [char]0x2014
$tick = [char]96
# The skill with the method of the patch, when the computer has it.
$skillFolder = Join-Path $HOME '.allagents\plugins\marketplaces\wtg-ai-prompts\plugins\cargowise-core\skills\core-patchback'

# ---- The source ----

# The check-in that you select from the check-ins of the work item, when the rules find none: the question shows the pull
# requests, the titles, and the dates. Without an answer, such as with redirected input, the run stops.
function Select-CheckIn {
	param([object[]]$CheckIns, [string]$Reason)
	Write-AgentNotice $Reason
	Write-Host 'The check-ins of the work item on master:' -ForegroundColor Cyan
	for ($index = 0; $index -lt $CheckIns.Count; $index++) {
		$item = $CheckIns[$index]
		$pulls = @($item.PullRequests | ForEach-Object { "$(@($_.Repository -split '/')[-1]) #$($_.Number)" }) -join ', '
		$date = if ("$($item.Finished)".Length -ge 10) { "$($item.Finished)".Substring(0, 10) } else { 'no date' }
		Write-Host "  $($index + 1). $(if ($pulls) { $pulls } else { 'no pull request' })  $($item.Title)  ($date)"
	}
	while ($true) {
		$answer = Read-AgentAnswer 'Check-in to patch'
		if ($answer -match '^\d+$' -and [int]$answer -ge 1 -and [int]$answer -le $CheckIns.Count) { return $CheckIns[[int]$answer - 1] }
		if (Test-AgentNoMoreAnswers $answer) { throw "$Reason Run Patchback in a console, and select the check-in." }
		Write-AgentNotice "Give a number from 1 to $($CheckIns.Count)."
	}
}

# The repository that you select when the check-in changed more than one: a run patches one repository. Without an answer,
# such as with redirected input, the run stops.
function Select-PatchRepository {
	param([object[]]$Items)
	Write-AgentNotice 'The check-in changed more than one repository, and a run of Patchback patches one of them.'
	for ($index = 0; $index -lt $Items.Count; $index++) { Write-Host "  $($index + 1). $($Items[$index].Repository) #$($Items[$index].PullRequest)" }
	while ($true) {
		$answer = Read-AgentAnswer 'Repository to patch'
		if ($answer -match '^\d+$' -and [int]$answer -ge 1 -and [int]$answer -le $Items.Count) { return $Items[[int]$answer - 1] }
		if (Test-AgentNoMoreAnswers $answer) { throw 'The check-in changed more than one repository. Run Patchback in a console, and select the repository.' }
		Write-AgentNotice "Give a number from 1 to $($Items.Count)."
	}
}

# Finds the check-in of master that the task patches and all that the patch needs, with reads only. The repository of the
# patch is the repository of the check-in: you select one when the check-in changed more than one. Returns:
#   Repository, Release, CheckIn (HeaderId and TestResults), Rule (how Patchback found the check-in), ParentTitle and CheckInTask (of
#   the rule of the parent workflow), PullRequest (Number, Url, Title), MasterCommit, Pick (Get-PatchbackPickPlan),
#   FollowingTasks, and OtherRepositories.
function Resolve-PatchSource {
	param([object]$Session, [object]$Client, [object]$TaskInfo, [string]$Ring)
	$job = $TaskInfo.Job
	$crikey = Resolve-CrikeyUrl $crikeyDefaultUrl
	$following = @(Get-PatchbackFollowingTasks @(Get-PaveWorkflowTasks $Session $TaskInfo.Workflow.Key))

	# The rule of DAT: the notes of its task can name the check-in.
	$header = $null
	foreach ($item in @($following | Where-Object { $_.type -ne 'CBC' } | Sort-Object { $_.type -ne $patchbackRingTaskTypes[$Ring] })) {
		$notes = ConvertFrom-PaveNotesHtml (Read-PaveTaskNotes $Session $item.id -NotFound "ediProd has no task $($item.id)." -Command 'Patchback')
		$header = Get-PatchbackOverrideHeader $notes
		if ($header) { break }
	}
	Write-Host "Reading the check-ins of $($job.Number) from Crikey..." -ForegroundColor DarkGray
	$checkIns = @(Get-CrikeyCheckIns $Client $crikey $job.Number)
	$checkIn = $null
	$rule = $null
	$parentTitle = $null
	$checkInTask = $null
	if ($header) {
		$rule = 'the line "Patch:" in the notes of the task of DAT'
		$checkIn = @($checkIns | Where-Object { $_.HeaderId -eq $header })[0]
		if (-not $checkIn) { $checkIn = [pscustomobject]@{ HeaderId = $header; ProcessTask = $null; Finished = $null; Title = $null; TestResults = "$($crikey.GetLeftPart([UriPartial]::Authority))/TestResults/$header"; PullRequests = @() } }
	} else {
		$parentTitle = Get-PatchbackParentTitle $TaskInfo.Workflow.Title
		$candidates = @(if ($parentTitle) { Find-PatchbackCheckInTasks $Session $job.Key $parentTitle })
		$ids = @($candidates | ForEach-Object Task)
		$found = @($checkIns | Where-Object { $_.ProcessTask -and $_.ProcessTask -in $ids })
		if ($found.Count -eq 1) {
			$rule = 'the last closed CH0 or CHK task of the parent workflow'
			$checkIn = $found[0]
			$checkInTask = $checkIn.ProcessTask
		} else {
			if (-not $checkIns.Count) { throw "Crikey has no check-in of $($job.Number) on master." }
			$reason = if (-not $parentTitle) {
				"The title of the workflow ""$($TaskInfo.Workflow.Title)"" does not end with (Manually Patch <RING> <n>): Patchback cannot find its parent workflow."
			} elseif (-not $candidates.Count) {
				"$($job.Number) has no workflow ""$parentTitle"" with a closed CH0 or CHK task."
			} elseif (-not $found.Count) {
				"Crikey has no check-in of the task $($ids -join ', ') of the workflow ""$parentTitle""."
			} else {
				"$($found.Count) check-ins belong to the workflows ""$parentTitle""."
			}
			$rule = 'your selection'
			$checkIn = Select-CheckIn $checkIns $reason
		}
	}

	$repositories = @(Get-CrikeyCheckInRepositories $Client $crikey $checkIn.HeaderId)
	$usable = @($repositories | Where-Object { (Test-PatchbackRepositoryName ([string]$_.Repository)) -and [string]$_.Commit -match '^[0-9a-f]{40}$' -and $_.PullRequest })
	if (-not $usable.Count) {
		$names = @($repositories | ForEach-Object Repository) -join ', '
		throw "The check-in $($checkIn.TestResults) has no pull request with a commit of master in a repository of $((Get-PathsConfig).defaultOwner)$(if ($names) { " (Crikey gives $names)" })."
	}
	$own = if ($usable.Count -eq 1) { $usable[0] } else { Select-PatchRepository $usable }
	$repository = [string]$own.Repository
	$others = @($repositories | Where-Object { $_.Repository -ine $repository } | ForEach-Object Repository)
	if ($others.Count) { Write-AgentNotice "Warning: the check-in also changed $($others -join ', '). Patchback patches only $($repository): patch the other repositories yourself." }
	$releases = @(Get-CrikeyReleaseBranches $Client $crikey "https://github.com/$repository" | Where-Object { $_.Ring -eq $Ring })
	if ($releases.Count -ne 1) { throw "Crikey gives $($releases.Count) release branches of $repository for the ring $Ring." }
	$release = [string]$releases[0].Name
	# The name goes into commands of git and into the name of a folder.
	if ($release -notmatch '^[A-Za-z0-9._-]+(?:/[A-Za-z0-9._-]+)*\z') { throw "Crikey gave a release branch with a name that Patchback does not accept: '$release'." }

	$pullRequest = ConvertTo-GitHubPullRequest "https://github.com/$repository/pull/$($own.PullRequest)"
	Write-Host "Reading the pull request $($pullRequest.Url) from GitHub..." -ForegroundColor DarkGray
	$info = Get-GitHubPullRequestInfo $pullRequest
	$commits = @(Get-PatchbackPullRequestCommits $repository $pullRequest.Number)
	if (-not $commits.Count) { throw "GitHub gave no commits of the pull request $($pullRequest.Url)." }
	[pscustomobject]@{
		Repository = $repository
		Release = $release
		CheckIn = $checkIn
		Rule = $rule
		ParentTitle = $parentTitle
		CheckInTask = $checkInTask
		PullRequest = [pscustomobject]@{ Number = $pullRequest.Number; Url = $pullRequest.Url; Title = [string]$info.Title }
		MasterCommit = $own.Commit
		Pick = Get-PatchbackPickPlan $commits
		FollowingTasks = $following
		OtherRepositories = $others
	}
}

# Stops the run when the ring does not need the patch, or has one. The release branch can have the commit of master: a
# release that started after the check-in. A merged pull request to the release branch with the work item and the short
# commit in its title is the patch of this check-in. An open one, of DAT (Auto) or of another person, does not stop the
# run: this patch replaces it, and you close it. Returns the open ones. An open pull request of this run has the patch
# branch, which the run finds next. ReadOnly compares on GitHub; without it, a fetch brings the release branch into a
# temporary ref, and the commit, and git compares.
function Assert-PatchApplies {
	param([object]$Source, [string]$WorkItem, [string]$Ring, [string]$MainCopy, [switch]$ReadOnly)
	$repository = $Source.Repository
	$release = $Source.Release
	$commit = $Source.MasterCommit
	$short = $commit.Substring(0, 7)
	if ($ReadOnly) {
		$contains = Test-PatchbackCommitOnGitHub $repository $release $commit
	} else {
		Write-Host "Fetching $release and the commit $short of master (the first fetch of a release branch takes some minutes)..." -ForegroundColor DarkGray
		# A temporary ref, not origin/<release>: a run that stops here would leave a ref without a refspec, which no fetch
		# updates and Repair-FetchRefspecs does not delete. The release worktree fetches the branch again, and the objects stay.
		$check = "refs/patchback/check/$PID"
		try {
			$fetch = Invoke-PatchbackGit $MainCopy @('fetch', '--no-tags', 'origin', "+refs/heads/${release}:$check", $commit)
			if ($fetch.Code) { throw "git could not fetch $release and the commit $short from origin: $($fetch.Message)" }
			$contains = Test-PatchbackCommitInRelease $MainCopy $check $commit
		} finally {
			$null = Invoke-PatchbackGit $MainCopy @('update-ref', '-d', $check)
		}
	}
	if ($contains) { throw "The release branch $release has the commit $short of master already: the ring $Ring needs no patch of this check-in." }
	$patches = @(Find-PatchbackPullRequests $repository $release $WorkItem $short)
	$merged = @($patches | Where-Object State -EQ 'MERGED')[0]
	if ($merged) { throw "The check-in is patched to $Ring already: the pull request $($merged.Url) ($($merged.Title)) is merged into $release." }
	@($patches | Where-Object State -EQ 'OPEN')
}

# How Patchback takes the change of the pull request, for the plan.
function Format-PickPlan {
	param([object]$Plan)
	switch ($Plan.Kind) {
		'Master' { 'the squash commit of master (the pull request has no commits of DAT)' }
		'PreDat' { "a commit that Patchback makes from $($Plan.PreDat.Substring(0, 7)), the last commit of the pull request before the commits of DAT" }
		default { 'the squash commit of master, with the changes of DAT: the pull request has commits after a commit of DAT, and the agent removes those changes' }
	}
}

# ---- Prompts ----

function Format-Code {
	param([string]$Value)
	"$tick$Value$tick"
}

# The message of commit 1: <work item> - <the title of the pull request without the work item> (patch of #<pull
# request>, master <short commit>).
function Get-CommitMessage {
	param([System.Collections.IDictionary]$State)
	$title = ([string]$State.source.title) -replace "^\s*\[?$([regex]::Escape([string]$State.job))\]?[\s\-:_$([char]0x2013)$([char]0x2014)]*", ''
	"$($State.job) - $title (patch of #$($State.source.pullRequest), master $(([string]$State.source.masterCommit).Substring(0, 7)))"
}

# The strategy of a state: a state of the time when Patchback patched only CargoWise has none.
function Get-StateStrategy {
	param([System.Collections.IDictionary]$State)
	if ($State.strategy) { [string]$State.strategy } else { 'cwsync' }
}

# Whether the result of the patch needs a build that passed: always with cwsync, and with qgl when the patch changes what a
# build reads (Get-PatchbackBuildPlan).
function Test-BuildRequired {
	param([System.Collections.IDictionary]$State)
	(Get-StateStrategy $State) -eq 'cwsync' -or $State.buildRequired -ne $false
}

# The build command of build2 for the targets of a patch of the qgl strategy, with absolute paths as the qgl-build skill
# asks: the Build.xml targets of the state in its worktree, or Paths.
function Get-Build2Command {
	param([System.Collections.IDictionary]$State, [string[]]$Paths)
	if (-not $Paths) { $Paths = @($State.buildTargets | Where-Object { $_ } | ForEach-Object { Join-Path ([string]$State.worktree) $_ }) }
	$targets = @($Paths | ForEach-Object { "`"$_`"" }) -join ' '
	# build of Linux is build2 there.
	if ($IsLinux) { return "build -NonInteractive -Mode FullBuild $targets" }
	"pwsh -NoProfile -File `"$(Join-Path $PSScriptRoot 'build2.ps1')`" -NonInteractive -Mode FullBuild $targets"
}

# The texts of the prompt about the bin, the build, the tests, and the rule of Result.json, by the strategy of the state.
function Get-BuildText {
	param([System.Collections.IDictionary]$State)
	$required = Test-BuildRequired $State
	$rule = if ($required) { "$(Format-Code 'ready') — только после успешной сборки, с $(Format-Code 'build') $(Format-Code 'passed')." } else { "$(Format-Code 'ready') допустим и с $(Format-Code 'build') $(Format-Code 'not run'): сборка этого патча не обязательна (шаг 4 метода). Тогда причину напиши в $(Format-Code 'summary')." }
	if ((Get-StateStrategy $State) -eq 'cwsync') {
		return [pscustomobject]@{
			Bin = $(if ($State.binSync -eq $false) { "Patchback не синхронизировал $(Format-Code 'Bin') релиза, потому что $(if ($cwSyncMissing) { "в Linux нет $(Format-Code 'cwsync')" } else { "я дал $(Format-Code '-NoSync')" }): $(Format-Code 'Bin') может не соответствовать релизу." } else { "Её $(Format-Code 'Bin') — сборка релиза: Patchback получил его командой cwsync." })
			Build = @(
				"4. Собери проекты, которые меняет патч, с $(Format-Code 'Bin') релиза. Это шаг 8 скилла, и он обязателен: это моё требование."
				"   - Используй скрипт $(Format-Code 'myBuildChangedProjects.ps1') скилла $(Format-Code 'build-changed-projects') с $(Format-Code "-Base $($State.release)"). Он собирает каждый проект командой $(Format-Code 'dotnet build') в порядке зависимостей."
				"   - Добавь $(Format-Code '-IncludeDependents'), когда патч меняет то, против чего компилируются другие проекты: публичные типы, члены, сигнатуры или константы. Так советует скилл $(Format-Code 'build-changed-projects')."
				"   - Не запускай QGL, $(Format-Code 'qgl'), $(Format-Code 'build2'), $(Format-Code 'build.ps1') и $(Format-Code '-UseQgl'): в $($State.repository) они работают почти час."
			) -join "`n"
			Tests = 'Тесты не запускай, пока я не попрошу. Общие базы данных имеют версию master: не обновляй их и не направляй на них тесты.'
			Rule = $rule
		}
	}
	$targets = @($State.buildTargets | Where-Object { $_ })
	# The changed files without a Build.xml above them that a build reads, such as a root Directory.Packages.props.
	$loose = @($State.buildLoose | Where-Object { $_ -and (Test-PatchbackBuildFile $_) })
	$targetText = @($targets | ForEach-Object { Format-Code $_ }) -join ', '
	$step8 = "Шаг 8 скилла описывает сборку CargoWise: вместо него собери так, как сказано здесь."
	$fullBuild = "   - Первая сборка — $(Format-Code 'FullBuild'): рабочая копия релиза общая для его патчей, и её $(Format-Code 'bin') может хранить сборку прошлого патча. Это моё разрешение на $(Format-Code 'FullBuild'), которое просит скилл $(Format-Code 'qgl-build'). Повторные сборки после исправлений — с $(Format-Code '-Mode Build')."
	$versions = "   - После каждой сборки посмотри $(Format-Code 'git status'): QuickGetLatest пишет версию в файлы списка $(Format-Code 'Versioning') своих $(Format-Code 'Build.xml'), например $(Format-Code 'CommonAssemblyInfo.cs'). Верни их командой $(Format-Code 'git restore') и не коммить."
	$looseLine = if ($loose.Count) { "   - Над этими файлами нет $(Format-Code 'Build.xml'), но сборка их читает: $(@($loose | Select-Object -First 10 | ForEach-Object { Format-Code $_ }) -join ', ')$(if ($loose.Count -gt 10) { ', ...' }). Такой файл меняет сборку целей под своей папкой, как корневые $(Format-Code 'Directory.Build.props') и $(Format-Code 'Directory.Packages.props'): найди цели, которые он затрагивает, и добавь их $(Format-Code 'Build.xml') в команду (скилл $(Format-Code 'qgl-build'), раздел «Select the targets»)." }
	$recheck = "   - Если ты меняешь файлы, которые читает сборка (кроме документов, картинок и файлов git), сборка обязательна, также для файлов коммита 2."
	# An empty line of the texts, such as $looseLine without such files, drops out.
	$build = if ($required -and $targets.Count) {
		(@(
			"4. Собери цели $(Format-Code 'Build.xml'), которые меняет патч, с QuickGetLatest. Это обязательно: это моё требование. $step8"
			"   - Цели — ближайший $(Format-Code 'Build.xml') над каждым изменённым файлом. Patchback нашёл их по изменению PR: $targetText."
			$looseLine
			"   - Команда (скилл $(Format-Code 'qgl-build')): $(Format-Code (Get-Build2Command $State)). Она собирает все цели одним запуском, а QuickGetLatest берёт их зависимости из DAT релиза, в том числе из других репозиториев."
			$fullBuild
			$versions
			"   - Если ты меняешь файлы под другим $(Format-Code 'Build.xml'), добавь его в команду. Не давай $(Format-Code '-Changed'): он считает изменения от master, а не от релиза."
		) | Where-Object { $_ }) -join "`n"
	} elseif ($required) {
		(@(
			"4. Собери цели $(Format-Code 'Build.xml'), которые затрагивает патч, с QuickGetLatest. Это обязательно: это моё требование. $step8"
			$looseLine
			"   - Команда (скилл $(Format-Code 'qgl-build')): $(Format-Code (Get-Build2Command $State @('<абсолютный путь Build.xml>'))), с путём каждой цели. QuickGetLatest берёт их зависимости из DAT релиза."
			$fullBuild
			$versions
			"   - Если в репозитории нет $(Format-Code 'Build.xml'), собери проекты так, как велят инструкции репозитория, например $(Format-Code 'dotnet build')."
		) | Where-Object { $_ }) -join "`n"
	} else {
		$nothing = -not $targets.Count -and -not @($State.buildLoose | Where-Object { $_ }).Count
		$what = if ($nothing) {
			'Cherry-pick не изменил ни одного файла: собирать нечего.'
		} else {
			"Патч меняет только файлы, которые сборка не читает: документы, картинки, файлы git.$(if ($targets.Count) { " Цели над ними: $targetText." })"
		}
		(@(
			"4. Сборка этого патча не обязательна. $what"
			if (-not $nothing) { "   - Если инструкции репозитория требуют сборку изменённых файлов, собери их и запиши результат.$(if ($targets.Count) { " Для целей $(Format-Code 'Build.xml') команда (скилл $(Format-Code 'qgl-build')): $(Format-Code (Get-Build2Command $State)). Это моё разрешение на $(Format-Code 'FullBuild'). После сборки верни файлы версий, которые записал QuickGetLatest ($(Format-Code 'git restore')), и не коммить их." })" }
			$recheck
			"   - Иначе не собирай: запиши в $(Format-Code 'Result.json') $(Format-Code 'build') $(Format-Code 'not run') и причину в $(Format-Code 'summary')."
		) | Where-Object { $_ }) -join "`n"
	}
	[pscustomobject]@{
		Bin = "У неё нет $(Format-Code 'Bin') релиза: сборка $(Format-Code 'build2') берёт зависимости из DAT."
		Build = $build
		Tests = 'Тесты не запускай, пока я не попрошу.'
		Rule = $rule
	}
}

# The first message of the agent: the whole template, or Prompts\Continue patchback.md for a session that continues.
# History tells a new session about the earlier work on the patch.
function New-PatchPrompt {
	param([System.Collections.IDictionary]$State, [string]$Folder, [bool]$Continue, [string]$History)
	$source = $State.source
	$short = ([string]$source.masterCommit).Substring(0, 7)
	$finish = "pwsh -NoProfile -File `"$(Join-Path $PSScriptRoot 'FinishPatchback.ps1')`" `"$Folder`""
	$dat = @($source.datCommits | Where-Object { $_ } | ForEach-Object { Format-Code ([string]$_).Substring(0, 7) }) -join ', '
	$pickNote = switch ([string]$source.pickKind) {
		'PreDat' { "В PR есть коммиты DAT ($(Format-Code 'Applying ...SpecialFileHandler...')): $dat. Patchback применил коммит $(Format-Code $source.pickCommit): это изменение PR до check-in DAT, как его делает $(Format-Code 'New-Ch0Commit.ps1') скилла. Его дерево — коммит PR $(Format-Code $source.preDatCommit), его родитель — база слияния с master до PR. Проверь, что коммит 1 не меняет файлы, которые генерирует DAT." }
		'MasterAfterDat' { "В PR есть коммиты DAT ($(Format-Code 'Applying ...SpecialFileHandler...')): $dat. После них есть коммиты разработчика, поэтому Patchback применил squash-коммит master $(Format-Code $short), в нём есть и изменения DAT. Обработай это по шагу 5 скилла: коммит 1 не должен содержать изменений DAT. Вершина PR: $(Format-Code $source.headCommit)." }
		default { "В PR нет коммитов DAT ($(Format-Code 'Applying ...SpecialFileHandler...')). Patchback применил squash-коммит master $(Format-Code $short)." }
	}
	$conflicts = @($State.conflicts | Where-Object { $_ })
	$conflictText = if ($conflicts.Count) {
		"Cherry-pick остановился на конфликтах. Изменение лежит в рабочей копии без коммита. Файлы с конфликтами:`n`n$(@($conflicts | ForEach-Object { "- $(Format-Code $_)" }) -join "`n")"
	} elseif ($null -ne $State.changedFiles -and [int]$State.changedFiles -eq 0) {
		'Cherry-pick не изменил ни одного файла. Выясни, есть ли это изменение в релизе, и скажи мне.'
	} else {
		"Cherry-pick прошёл без конфликтов. Изменение лежит в рабочей копии без коммита. Патч DAT всё же не прошёл: $(if (Test-BuildRequired $State) { 'причину должна показать сборка.' } else { 'сборка этого патча не обязательна, поэтому выясни причину по задаче DAT и скажи мне.' })"
	}
	$following = @($State.followingTasks | Where-Object { $_ } | ForEach-Object { "$($_.description) ($($_.type))" }) -join ', '
	$others = @($State.otherRepositories | Where-Object { $_ }) -join ', '
	$replaced = @($State.otherPullRequests | Where-Object { $_ } | ForEach-Object { "$($_.url) «$($_.title)»$(if ($_.author) { " ($($_.author))" })" }) -join '; '
	$build = Get-BuildText $State
	$values = @{
		NAME = "$($State.job) $short $($State.ring)"
		REPOSITORY = $State.repository
		RING = $State.ring
		RELEASE = $State.release
		WORKTREE = $State.worktree
		BRANCH = $State.branch
		BASE = $State.base
		FOLDER = $Folder
		FINISH = $finish
		TASK = "$($State.taskDescription): $($State.taskUrl)"
		JOB = "$($State.job) «$($State.jobTitle)»$(if ($State.jobLink) { ": $($State.jobLink)" })"
		SOURCE_PR = "$($source.url) «$($source.title)»"
		MASTER_COMMIT = $source.masterCommit
		PICK_NOTE = $pickNote
		CONFLICTS = $conflictText
		COMMIT_MESSAGE = Get-CommitMessage $State
		BIN = $build.Bin
		BUILD = $build.Build
		TESTS = $build.Tests
		RESULT_RULE = $build.Rule
		REPLACES = $(if ($replaced) { "Открытые PR этого check-in в релизную ветку: $replaced. Твой патч их заменяет: в $(Format-Code 'PR.md') дай строку $(Format-Code 'Replaces <ссылка>') на каждый из них. Не закрывай и не меняй их." })
		CONTEXT = $(if ($State.context) { "Он сохранён в $(Format-Code $State.context) (скилл $(Format-Code 'ediprod-wi-context'))." } else { "Он не сохранён: сохрани его командой $(Format-Code "GetContext $($State.job)") (скилл $(Format-Code 'ediprod-wi-context'))." })
		PR_COPY = $(if ($State.pullRequestCopy) { "Она сохранена в $(Format-Code $State.pullRequestCopy) (скилл $(Format-Code 'github-pr-context'))." } else { "Она не сохранена: сохрани её командой $(Format-Code "GetPR $($source.url) -Job $($State.job)") (скилл $(Format-Code 'github-pr-context'))." })
		SKILL = $(if (Test-Path -LiteralPath $skillFolder -PathType Container) { $skillFolder })
		FOLLOWING = $(if ($following) { "Следующие задачи workflow: $following. $(Format-Code 'FinishPatchback') добавит в их заметки ссылку на PR." })
		OTHER_REPOSITORIES = $(if ($others) { "Check-in изменил и другие репозитории: $others. Patchback их не патчит: скажи мне о них в итоге." })
		HISTORY = $History
	}
	$name = if ($Continue) { 'Continue patchback.md' } else { 'Patchback Claude.md' }
	Format-AgentTemplate ([IO.File]::ReadAllText((Join-Path $PSScriptRoot "Prompts\$name"))) $values
}

# ---- The tab ----

# The rows of the top pane: the task, the work item, the source pull request, the release, the worktree, the branch, and
# the folder of the run.
function Get-PaneLines {
	param([System.Collections.IDictionary]$State, [string]$Folder)
	@(
		[ordered]@{ label = 'Task'; links = @($State.taskUrl | Where-Object { $_ }); note = $State.taskDescription; warn = $false }
		[ordered]@{ label = 'Work item'; links = @($State.jobLink | Where-Object { $_ }); note = (@($State.job, $State.jobTitle) | Where-Object { $_ }) -join ' '; warn = $false }
		[ordered]@{ label = 'Source PR'; links = @($State.source.url | Where-Object { $_ }); note = $State.source.title; warn = $false }
		$replaced = @($State.otherPullRequests | Where-Object { $_ })
		if ($replaced.Count) { [ordered]@{ label = 'Replaces'; links = @($replaced | ForEach-Object { [string]$_.url }); note = 'open patch PRs of this check-in: close them after yours'; warn = $true } }
		[ordered]@{ label = 'Release'; links = @(); note = "$($State.repository)  $($State.ring)  $($State.release)"; warn = $false }
		[ordered]@{ label = 'Worktree'; links = @(); note = $State.worktree; warn = $false }
		[ordered]@{ label = 'Branch'; links = @(); note = $State.branch; warn = $false }
		[ordered]@{ label = 'Folder'; links = @(); note = $Folder; warn = $false }
	)
}

# Applies the change of the source pull request to the patch branch, and records the result in the state.
function Add-PatchChange {
	param([System.Collections.IDictionary]$State, [string]$Folder)
	$source = $State.source
	$plan = [pscustomobject]@{ Kind = [string]$source.pickKind; PreDat = [string]$source.preDatCommit }
	$picked = Invoke-PatchbackPick ([string]$State.worktree) ([string]$source.masterCommit) ([int]$source.pullRequest) $plan
	$source.pickCommit = $picked.PickCommit
	$State.conflicts = @($picked.Conflicts)
	$State.changedFiles = $picked.Changed
	if ((Get-StateStrategy $State) -eq 'qgl') {
		$plan = Get-PatchbackBuildPlan ([string]$State.worktree) @(Get-PatchbackChangedFiles ([string]$State.worktree) $null)
		$State.buildTargets = @($plan.Targets)
		$State.buildLoose = @($plan.Loose)
		$State.buildRequired = $plan.Required
		Write-Host "The build: $(if ($plan.Required) { 'needed' } else { 'not needed' })$(if ($plan.Targets.Count) { ", targets $($plan.Targets -join ', ')" } else { ', no Build.xml above the changed files' })." -ForegroundColor DarkGray
	}
	Save-PatchbackState $Folder $State
	if ($picked.Conflicts.Count) {
		Write-Host "The change of the pull request has conflicts in $($picked.Conflicts.Count) files: $(@($picked.Conflicts | Select-Object -First 5) -join ', ')$(if ($picked.Conflicts.Count -gt 5) { ', ...' })" -ForegroundColor Yellow
	} elseif ($picked.Changed) {
		Write-Host "The change of the pull request applies without conflicts ($($picked.Changed) files)." -ForegroundColor DarkGray
	} else {
		Write-AgentNotice 'The change of the pull request changed no file: the release can have it already.'
	}
}

# Divides the tab and gives Claude its prompt: a new session with the whole prompt, or the session of the state with
# Prompts\Continue patchback.md (Resume). First it waits for the context of the job and the copy of the pull request.
# Returns Lines (the rows of the top pane), State, and Folder.
function Start-PatchAgent {
	param([System.Collections.IDictionary]$State, [string]$Folder, [string]$Title, [bool]$Resume, [object]$ContextRun, [object]$CopyRun, [string]$History)
	$contextFolder = if ($ContextRun) { Get-AgentResultFolder (Wait-AgentBackground $ContextRun "GetContext $($State.job)") }
	if ($contextFolder) { $State.context = $contextFolder } elseif ($ContextRun) { Write-AgentNotice 'GetContext gave no context of the job: the agent saves it.' }
	$copyFolder = if ($CopyRun) { Get-AgentResultFolder (Wait-AgentBackground $CopyRun "GetPR $($State.source.url)") }
	if ($copyFolder) { $State.pullRequestCopy = $copyFolder } elseif ($CopyRun) { Write-AgentNotice 'GetPR gave no copy of the source pull request: the agent saves it.' }

	$sessionId = if ($Resume) { [string]$State.claudeSession } else { [guid]::NewGuid().ToString() }
	# The prompt comes after the last option: an option with one value is the last one (see Get-ClaudeCommand of Impl).
	$options = @('--model', $patchbackClaudeModel, '--effort', $patchbackClaudeEffort)
	$command = if ($Resume) { @('claude', '--resume', $sessionId) + $options } else { @('claude', '--session-id', $sessionId, '-n', $Title) + $options }
	$lines = @(Get-PaneLines $State $Folder)
	# Without a Codex command, Claude alone goes below this pane.
	$run.Panes = Split-AgentTab -Terminal $terminal -Title $Title -Directory ([string]$State.worktree) -ClaudeCommand $command -Rows ($lines.Count + 3) -TabColor $TabColor -Program 'Patchback' -Waiting 'the context of the job'
	$State.claudeSession = $sessionId
	$State.phase = 'resolve'
	$prompt = New-PatchPrompt $State $Folder $Resume $History
	if (-not $Resume) { Write-AgentFile (Join-Path $Folder 'Prompt_Claude.md') $prompt }
	Save-PatchbackState $Folder $State
	Start-AgentPanes $run.Panes $prompt $null $null
	$run.PanesStarted = $true
	[pscustomobject]@{ Lines = $lines; State = $State; Folder = $Folder; Title = $Title }
}

# ---- The run ----

# The ediProd session and the Crikey client of the run, which its end closes; the panes, which its end stops when the
# agent did not start; and the release worktree that the run took, which its end then gives back.
$run = [pscustomobject]@{ Session = $null; Crikey = $null; Panes = $null; PanesStarted = $false; Worktree = $null }

function Close-PatchConnections {
	if ($run.Session) { Close-GlowSession $run.Session; $run.Session = $null }
	if ($run.Crikey) { $run.Crikey.Dispose(); $run.Crikey = $null }
}

# The main copy of the repository of a patch, in $mainCopy, with its default branch in $defaultBranch for the release
# bin sync. Clone clones a missing repository (only its default branch: the run fetches the release branch and the commits
# that it needs); without it, a missing clone gives $null. For a repository of cwsync, a release bin sync that did not end
# left origin/HEAD on a release branch: the function sets it back (with -WhatIf, it only tells).
function Set-PatchMainCopy {
	param([string]$Repository, [switch]$Clone)
	$owner, $name = $Repository -split '/', 2
	$path = Get-RepositoryFolder $owner $name
	if (-not $path -and $Clone) {
		Write-Host "Cloning $Repository (its default branch)..." -ForegroundColor DarkGray
		$path = Invoke-InvestigationClone $owner $name
	}
	$script:mainCopy = $path
	$script:defaultBranch = $null
	if ($path -and (Get-PatchbackStrategy $Repository) -eq 'cwsync') {
		$script:defaultBranch = Get-ReleaseDefaultBranch $path
		$null = Repair-ReleaseSyncHead $path $script:defaultBranch -WhatIf:$WhatIf
	}
	$path
}

# Does the run. Returns the rows of the top pane with the state and the folder, or $null when no agent starts: the plan
# of -WhatIf, or a finished patch.
function Invoke-Patchback {
	Write-Host 'Reading the task from ediProd...' -ForegroundColor DarkGray
	$taskInfo = $null
	for ($attempt = 0; -not $taskInfo; $attempt++) {
		if (-not $run.Session) { $run.Session = Open-PaveTaskSession -Command 'Patchback' -NoLogin:$NoLogin }
		try {
			$taskInfo = Read-WorkTask $run.Session $taskId
		} catch [System.UnauthorizedAccessException] {
			if ($_.Exception.Message -ne $paveSessionEnded -or $attempt -ge 1) { throw }
			Close-GlowSession $run.Session
			$run.Session = $null
		}
	}
	$job = $taskInfo.Job
	Write-Host "Task:     $($taskInfo.Type) $($taskInfo.Title)$(if ($taskInfo.Status) { " ($($taskInfo.Status))" })"
	Write-Host "Workflow: $($taskInfo.Workflow.Title)"
	Write-Host "Job:      $($job.Number) $($job.Title)"
	$ring = Get-PatchbackRing $taskInfo.Title
	if (-not $ring) { throw "The task $($taskInfo.Type) ""$($taskInfo.Title)"" is not a task of a manual patch: its description must start with ""Manually Patch <RING>"", where the ring is DPR, STD, GP1, or GP2." }
	if ($job.Number -notmatch '^WI\d{5,}\z') { throw "The job $($job.Number) of the task is not a work item: only a work item has check-ins." }
	if ($taskInfo.Status -in 'CLS', 'CAN') { Write-AgentNotice "The task has the status $($taskInfo.Status): TakeTask does not change such a task." }
	$title = "$($job.Number) $dash Manual patchback"

	# ---- An earlier run of the task ----
	$jobFolder = if ($WhatIf) { Find-JobFolder $job.Number } else { Get-JobFolder $job.Number $job.Title }
	$earlier = Find-PatchbackRun $jobFolder $taskId
	if ($earlier -and $earlier.State.phase -eq 'finished') {
		Write-Host "Patchback finished the patch of this task: $(if ($earlier.State.patchPullRequest) { $earlier.State.patchPullRequest } else { 'its state names no pull request' })" -ForegroundColor Green
		Write-Host "Folder: $($earlier.Folder)" -ForegroundColor DarkGray
		return $null
	}
	$earlierCopy = if ($earlier -and $earlier.State.worktree -and $earlier.State.branch -and (Test-PatchbackRepositoryName ([string]$earlier.State.repository))) { Set-PatchMainCopy ([string]$earlier.State.repository) }
	$place = if ($earlierCopy) { Get-ReleaseWorktreeState $earlierCopy ([string]$earlier.State.worktree) }
	if ($place -and $place.Exists -and $place.Branch -ceq [string]$earlier.State.branch) {
		# ---- A patch that continues: the release worktree is on its branch ----
		Close-PatchConnections
		$state = $earlier.State
		$folder = $earlier.Folder
		Write-Host "The patch of this task continues ($($state.phase)): $folder" -ForegroundColor DarkGray
		$open = @(Get-OpenAgentSessions @([string]$state.claudeSession))
		if ($open.Count) { throw "Another pane runs the Claude session of this patch ($($open -join ', ')): continue there, or close it." }
		$user = Get-ReleaseWorktreeUser $place.GitDir
		if ($user -and $user.Task -ine $taskId) { throw (Get-ReleaseWorktreeBusyText $place.Path $user) }
		if ($user -and $state.phase -eq 'prepare') { throw "Patchback prepares the patch of this task in another tab now (process $($user.Pid)): wait for its agent." }
		# A run that stopped before the change of the pull request came into the branch brings it now.
		$needsChange = $state.phase -eq 'prepare' -and -not $state.source.pickCommit
		if ($needsChange -and $place.Problem) { throw $place.Problem }
		$resume = $state.phase -eq 'resolve' -and [bool](Find-ClaudeSessionFile ([string]$state.claudeSession) ([string]$state.worktree))
		if ($WhatIf) {
			Write-Host ''
			Write-Host 'What if: Patchback would continue the patch of this task, and would change nothing else.' -ForegroundColor Cyan
			Write-Host "  Worktree  $($state.worktree) on $($state.branch)"
			Write-Host "  Folder    $folder"
			Write-Host "  Claude    $(if ($resume) { "the session $($state.claudeSession) continues" } else { 'a new session with the whole prompt' })"
			return $null
		}
		$contextRun = Start-AgentBackground 'GetContext.ps1' @($job.Number, '-NoLogin')
		$copyRun = if (-not $state.pullRequestCopy -or -not (Test-Path -LiteralPath ([string]$state.pullRequestCopy) -PathType Container)) { Start-AgentBackground 'GetPR.ps1' @([string]$state.source.url, '-Job', $job.Number, '-NoFetch') }
		Invoke-AgentTakeTask $taskId 'Patchback'
		$run.Worktree = $place.Path
		Write-PatchbackRunMark $place.GitDir $folder $taskId
		if ($needsChange) {
			if (-not $state.base) { $state.base = $place.Head }
			Add-PatchChange $state $folder
		}
		$history = if (-not $resume -and $state.phase -eq 'resolve') { "По этому патчу уже шла работа, но памяти о ней у тебя нет. Сначала посмотри $(Format-Code 'git status') и $(Format-Code 'git log') ветки патча и файлы папки запуска: что уже сделано." }
		return Start-PatchAgent $state $folder $title $resume $contextRun $copyRun $history
	}

	# ---- A new patch ----
	$contextRun = if (-not $WhatIf) { Start-AgentBackground 'GetContext.ps1' @($job.Number, '-NoLogin') }
	$run.Crikey = New-CrikeyClient
	$source = Resolve-PatchSource $run.Session $run.Crikey $taskInfo $ring
	Close-PatchConnections
	$short = $source.MasterCommit.Substring(0, 7)
	$strategy = Get-PatchbackStrategy $source.Repository
	if ($IsLinux -and $strategy -eq 'cwsync' -and -not $NoSync -and -not (Resolve-CwSync)) {
		$NoSync = $cwSyncMissing = $true
		Write-AgentNotice 'Linux has no cwsync: the release worktree gets no bin of the release, as with -NoSync. The agent builds the changed projects.'
	}
	$sync = $strategy -eq 'cwsync' -and -not $NoSync
	Write-Host "Check-in: $($source.CheckIn.TestResults) ($($source.Rule))"
	Write-Host "Source:   $($source.PullRequest.Url) $($source.PullRequest.Title)"
	Write-Host "Commit:   $($source.MasterCommit) on master"
	Write-Host "Release:  $($source.Repository) $ring $($source.Release)"
	$staff = Read-StaffCodeSetting $configPath
	if (-not $staff) { throw "$configPath has no staff code, which the name of the patch branch needs. Write it as: staff = ""ABC""" }
	$branch = Get-PatchbackBranchName $staff $source.Release $job.Number $source.MasterCommit
	# Without a clone, the checks read GitHub, and only a run that goes on clones the repository. A plan does not clone.
	$null = Set-PatchMainCopy $source.Repository
	$replaced = @(Assert-PatchApplies $source $job.Number $ring $mainCopy -ReadOnly:(-not $mainCopy -or $WhatIf))
	if (-not $mainCopy -and -not $WhatIf) { $null = Set-PatchMainCopy $source.Repository -Clone }
	$folderName = "$($ring)_$short"
	$location = $null
	$place = $null
	$problem = $null
	if ($mainCopy) {
		$where = Find-PatchbackBranch $mainCopy $branch
		if ($where) {
			$hint = if ($earlier) { " To continue the patch in $($earlier.Folder), switch the release worktree to the branch, then run Patchback again." } else { '' }
			throw "The branch $branch exists $(if ($where -eq 'local') { 'in the local repository' } else { 'on origin' }), and the release worktree is not on it: Patchback makes no second patch of this check-in.$hint"
		}
		$location = Get-ReleaseWorktreePath $mainCopy $source.Release
		$place = Get-ReleaseWorktreeState $mainCopy $location.WtPath
		$user = if ($place.Exists) { Get-ReleaseWorktreeUser $place.GitDir }
		$problem = if ($user -and $user.Task -ine $taskId) { Get-ReleaseWorktreeBusyText $location.WtPath $user } else { $place.Problem }
	}
	# After the check of the branch: an open pull request of this patch has its branch, which stops the run above.
	foreach ($item in $replaced) { Write-AgentNotice "An open patch PR of this check-in exists: $($item.Url) ($($item.Title)$(if ($item.Author) { ", $($item.Author)" })). Your patch replaces it: close it after your pull request." }

	if ($WhatIf) {
		$worktreeText = if (-not $mainCopy) {
			"the computer has no clone of $($source.Repository): Patchback would clone it into $(Join-Path (Get-PathsConfig).githubBase $source.Repository.Replace('/', [IO.Path]::DirectorySeparatorChar)), and then make the release worktree"
		} elseif ($problem) {
			"$($location.WtPath) (Patchback would stop: $problem)"
		} elseif ($place.Exists) {
			"$($location.WtPath) (exists$(if ($place.Branch) { " on $($place.Branch)" } else { ' with a detached HEAD' }): Patchback would switch it to $($source.Release))"
		} else {
			$entry = Get-BaselineConfig -Path $mainCopy
			"$($location.WtPath) (missing: Patchback would make it$(if ($entry -and $entry.baseline) { ' from the baseline' }), which takes some minutes)"
		}
		$binText = if ($strategy -eq 'qgl') {
			'no release bin: the agent builds the Build.xml targets of the patch with build2, which takes their dependencies from DAT'
		} elseif ($NoSync) {
			'no sync (-NoSync): the release branch would get the commits of origin'
		} else {
			"cwsync would bring the bin of $($source.Release), without a database upgrade; the agent builds the changed projects with dotnet build"
		}
		$planFolder = if ($jobFolder) { Get-PatchbackFolder $jobFolder $folderName $taskId } else { Join-Path (Get-WorkDataFolder) "ediProd.WIs\$(ConvertTo-JobFolderName $job.Number $job.Title)\Patchback\$folderName" }
		Write-Host ''
		Write-Host 'What if: the plan of Patchback. Nothing changes.' -ForegroundColor Cyan
		Write-Host "  Task          $($taskInfo.Title) ($($taskInfo.Type), $($taskInfo.Status))  $taskId"
		Write-Host "  Work item     $($job.Number) $($job.Title)"
		Write-Host "  Repository    $($source.Repository)"
		Write-Host "  Ring          $ring"
		Write-Host "  Release       $($source.Release)"
		if ($source.ParentTitle) { Write-Host "  Parent        the workflow ""$($source.ParentTitle)""$(if ($source.CheckInTask) { ", check-in task $($source.CheckInTask)" })" }
		Write-Host "  Check-in      $($source.CheckIn.HeaderId)  $($source.CheckIn.TestResults)  (by $($source.Rule))"
		Write-Host "  Source PR     $($source.PullRequest.Number)  $($source.PullRequest.Url)  $($source.PullRequest.Title)"
		Write-Host "  Master commit $($source.MasterCommit)"
		Write-Host "  Pick commit   $(Format-PickPlan $source.Pick)"
		if ($replaced.Count) { Write-Host "  Replaces      $(@($replaced | ForEach-Object { "$($_.Url) $($_.Title)" }) -join '; ')" }
		Write-Host "  Worktree      $worktreeText"
		Write-Host "  Bin           $binText"
		Write-Host "  Branch        $branch$(if ($mainCopy) { ' (new)' } else { ' (not checked: no clone)' })"
		Write-Host "  Folder        $planFolder"
		Write-Host "  Following     $(if ($source.FollowingTasks.Count) { @($source.FollowingTasks | ForEach-Object { "$($_.id) $($_.type) $($_.description)" }) -join '; ' } else { 'no open code review or task of DAT in the workflow' })"
		Write-Host "  Then          TakeTask, and one Claude pane ($patchbackClaudeModel, effort $patchbackClaudeEffort) in the worktree"
		if ($problem) { throw $problem }
		return $null
	}
	if ($problem) { throw $problem }

	$copyRun = Start-AgentBackground 'GetPR.ps1' @($source.PullRequest.Url, '-Job', $job.Number, '-NoFetch')
	Invoke-AgentTakeTask $taskId 'Patchback'
	$folder = Get-PatchbackFolder $jobFolder $folderName $taskId
	$null = New-Item -ItemType Directory -Force $folder
	$state = [ordered]@{
		schema = 1
		phase = 'prepare'
		job = $job.Number
		jobTitle = $job.Title
		jobLink = $job.Link
		task = $taskId
		taskUrl = $taskInfo.Url
		taskDescription = $taskInfo.Title
		workflow = $taskInfo.Workflow.Key
		workflowTitle = $taskInfo.Workflow.Title
		ring = $ring
		repository = $source.Repository
		strategy = $strategy
		release = $source.Release
		worktree = $location.WtPath
		branch = $branch
		base = $null
		source = [ordered]@{
			pullRequest = $source.PullRequest.Number
			url = $source.PullRequest.Url
			title = $source.PullRequest.Title
			masterCommit = $source.MasterCommit
			pickCommit = $null
			testResults = $source.CheckIn.TestResults
			pickKind = $source.Pick.Kind
			preDatCommit = $source.Pick.PreDat
			datCommits = @($source.Pick.DatCommits)
			headCommit = $source.Pick.Head
		}
		conflicts = @()
		followingTasks = @($source.FollowingTasks)
		otherRepositories = @($source.OtherRepositories)
		otherPullRequests = @($replaced | ForEach-Object { [ordered]@{ url = $_.Url; title = $_.Title; author = $_.Author } })
		buildTargets = @()
		buildLoose = @()
		buildRequired = $true
		claudeSession = $null
		context = $null
		pullRequestCopy = $null
		binSync = $sync
		started = Get-AgentNow
	}
	Save-PatchbackState $folder $state

	# ---- The release worktree, its bin, and the patch branch ----
	$run.Worktree = $location.WtPath
	$worktree = Initialize-ReleaseWorktree $mainCopy $source.Release $location $folder $taskId -NoSync:(-not $sync)
	if ($sync) { Sync-ReleaseBin $worktree.Path $source.Release $defaultBranch }
	$state.base = New-PatchbackBranch $worktree.Path $branch
	Save-PatchbackState $folder $state
	Write-Host "The patch branch $branch starts at $($state.base)." -ForegroundColor DarkGray
	Add-PatchChange $state $folder
	Start-PatchAgent $state $folder $title $false $contextRun $copyRun $null
}

# ---- Main ----

$terminal = if ($WhatIf) { $null } else { Get-TerminalProgram }
if (-not $WhatIf -and -not $terminal) { throw 'Patchback divides the tab of Windows Terminal in which it runs: run it in Windows Terminal.' }
if (-not (Get-Command claude -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)) { throw 'claude is not on PATH: Patchback needs Claude.' }
foreach ($template in 'Patchback Claude.md', 'Continue patchback.md') {
	if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot "Prompts\$template") -PathType Leaf)) { throw "The prompt file $(Join-Path $PSScriptRoot "Prompts\$template") does not exist." }
}
if (-not $Task) { throw 'Give the task: Patchback -Task <the key or the ediProd link of a task "Manually Patch <RING>">.' }
$taskId = ConvertTo-PaveTaskKey $Task
if (-not $taskId) { throw "'$Task' is not the key or the ediProd link of a task." }
if ($TabColor -notmatch '^#[0-9A-Fa-f]{6}\z') { throw "-TabColor must be a color as #RRGGBB, such as #FF32AE." }
$configPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ConfigFile)
# The main copy of the repository of the patch and its default branch: Set-PatchMainCopy sets them when the run knows the
# repository.
$mainCopy = $null
$defaultBranch = $null

$result = $null
try {
	# The result is the last object with the rows of the top pane: a step can write other output.
	$result = @(Invoke-Patchback) | Where-Object { $_ -is [pscustomobject] -and $_.PSObject.Properties['Lines'] } | Select-Object -Last 1
} finally {
	Close-PatchConnections
	# An error or Ctrl+C after the division: the pane of the agent must not start without the patch. GetContext and GetPR
	# that run still end on their own.
	if ($run.Panes -and -not $run.PanesStarted) { Stop-AgentPanes $run.Panes 'Patchback' }
	# A run that stopped before its agent started does not use the release worktree: the shell of its tab can stay open.
	if ($run.Worktree -and -not $run.PanesStarted) { Clear-PatchbackRunMark $run.Worktree }
}
if (-not $result) { exit 0 }

Write-Host 'Patchback: Claude works in the pane below.' -ForegroundColor DarkGray
# The line State of the top pane tells the phase and whether Claude works or waits for you. rboard shows the state on the
# card of the task (Common\RunState.ps1).
$watch = New-AgentPaneWatch -ClaudeSession $result.State.claudeSession -NoCodex -StateFile (Join-Path $result.Folder $patchbackStateName) -Command 'Patchback' -Job $result.State.job -Task $result.State.task -Title $result.Title -Folder $result.Folder
if (-not (Wait-AgentPaneLinks $result.Lines 'Patchback' $watch)) { Show-AgentPaneLines $result.Lines }
# The shell of the pane stays in the release worktree.
Set-Location -LiteralPath ([string]$result.State.worktree)
exit 0
