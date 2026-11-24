# The investigations of Investigate. An investigation finds the cause of the problem of an ediProd job, or collects the
# data for the statement of a job before its implementation. It belongs to one workflow of the job: the workflow of its
# task, such as an Investigation task (INV). When the job has more than one coding workflow, it covers only the part of
# the statement for its workflow (coverage "workflow"); else the whole job (coverage "job").
# Its record is investigation.json in its folder: Investigation\<name> in the folder of the job (Get-JobFolder). The
# agents of Investigate change it through Common\InvestigateStep.ps1, Common\InvestigateHook.ps1, and
# Common\InvestigateJob.ps1, each with the lock file investigation.lock. Impl continues an investigation in the sessions
# of its agents (Find-WorkInvestigation).

# The types of the coding tasks: a workflow with one of them is a coding workflow.
$investigationCodingTaskTypes = @('CDF', 'COD', 'CDU')
# The statuses of the tasks that do not count: cancelled.
$investigationSkippedTaskStatuses = @('CAN')
# The folder for the files that go to eDocs: ediProd does not take a file from a system folder, such as the folder of
# the sessions of the agents.
$investigationUploadRoot = 'C:\Downloads'

# ---- Records ----

# The records of the investigations of a job: the folders in Investigation\ of the folder of the job with
# investigation.json, the last changed first. Returns Folder, State (a hashtable), and Changed.
function Get-InvestigationRecords {
	param([string]$JobFolder)
	if (-not $JobFolder) { return @() }
	@(Get-ChildItem -LiteralPath (Join-Path $JobFolder 'Investigation') -Directory -ErrorAction SilentlyContinue | ForEach-Object {
		$file = Join-Path $_.FullName 'investigation.json'
		if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { return }
		$state = try { [IO.File]::ReadAllText($file) | ConvertFrom-Json -AsHashtable -DateKind String } catch { $null }
		if ($state) { [pscustomobject]@{ Folder = $_.FullName; State = $state; Changed = (Get-Item -LiteralPath $file).LastWriteTimeUtc } }
	} | Sort-Object Changed -Descending)
}

# The investigation that a work of Impl for a workflow continues: the investigation of the workflow, or else the newest
# investigation of the whole job. $null without one.
function Find-WorkInvestigation {
	param([string]$JobFolder, [string]$WorkflowKey)
	$records = @(Get-InvestigationRecords $JobFolder)
	$exact = @($records | Where-Object { $WorkflowKey -and ([string]$_.State.workflow.key) -ieq $WorkflowKey })
	if ($exact.Count) { return $exact[0] }
	@($records | Where-Object { $_.State.coverage -eq 'job' })[0]
}

# Runs the body with the lock of the investigation: the steps of the agents, the hook of Claude, and InvestigateJob change
# investigation.json too.
function Use-InvestigationLock {
	param([string]$Folder, [scriptblock]$Body)
	$path = Join-Path $Folder 'investigation.lock'
	$watch = [Diagnostics.Stopwatch]::StartNew()
	$stream = $null
	while (-not $stream) {
		try {
			$stream = [IO.File]::Open($path, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
		} catch [System.IO.IOException] {
			if ($watch.Elapsed.TotalSeconds -gt 20) { throw 'Another step holds investigation.lock for 20 seconds: try again.' }
			Start-Sleep -Milliseconds 100
		}
	}
	try { & $Body } finally { $stream.Dispose() }
}

function Read-InvestigationState {
	param([string]$Folder)
	[IO.File]::ReadAllText((Join-Path $Folder 'investigation.json')) | ConvertFrom-Json -AsHashtable -DateKind String
}

function Save-InvestigationState {
	param([string]$Folder, [System.Collections.IDictionary]$State)
	Write-AgentFile (Join-Path $Folder 'investigation.json') (ConvertTo-Json -InputObject $State -Depth 10)
}

# Adds an entry to Journal.md of the investigation, as InvestigateStep.ps1 does.
function Add-InvestigationJournal {
	param([string]$Folder, [int]$Round, [string]$Title, [string]$Text)
	$time = [datetime]::UtcNow.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture)
	[IO.File]::AppendAllText((Join-Path $Folder 'Journal.md'), "## $time UTC — раунд $Round, $Title`n`n$($Text.Trim())`n`n", [Text.UTF8Encoding]::new($false))
}

# The files of an investigation that tell another session what it did, such as a session of Impl: the report, the brief,
# the questions, the scope, the findings, the journal, and the reports of the earlier rounds.
function Get-InvestigationFiles {
	param([string]$Folder)
	@(
		foreach ($name in 'Investigation.md', 'Brief.md', 'Questions.md', 'Scope.md', 'Findings_Codex.md', 'Findings_Claude.md', 'Challenge_Codex.md', 'Challenge_Claude.md', 'Journal.md', 'UserPrompts.md') { Join-Path $Folder $name }
		Get-ChildItem -LiteralPath (Join-Path $Folder 'Rounds') -Directory -ErrorAction SilentlyContinue | Sort-Object { [int]($_.Name -replace '\D') } | ForEach-Object { Join-Path $_.FullName 'Investigation.md' }
	) | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf }
}

# ---- Impl after an investigation ----

# The section of the statement of a work of Impl with the files of the investigation of its workflow.
function Get-InvestigationSectionText {
	param([object]$Record)
	if (-not $Record) { return $null }
	$state = $Record.State
	$files = @(Get-InvestigationFiles $Record.Folder | ForEach-Object { "- ``$_``" })
	$finished = $state.phase -in 'done', 'published'
	@(
		'## Расследование'
		''
		"До этой работы шло расследование «$($state.name)» (раунд $($state.round), фаза $($state.phase)$(if ($state.outcome) { ", Outcome: $($state.outcome)" })) в папке ``$($Record.Folder)``. Учти его выводы: отчёт ``Investigation.md``, а доказательства — в находках и проверках обоих агентов."
		$(if (-not $finished) { 'Расследование не закончено: его выводы предварительные. Проверь их, прежде чем на них опираться.' })
		$files
	) -join "`n"
}

# The sessions of an investigation that a new work of Impl continues: Claude and Codex (the IDs whose files exist), or
# $null with Reason when the work starts new sessions, such as when a work of Impl continues them already.
function Get-InvestigationTakeover {
	param([object]$Record)
	if (-not $Record) { return $null }
	$state = $Record.State
	$other = [string]$state.handedTo.folder
	if ($other -and (Test-Path -LiteralPath (Join-Path $other 'impl.json') -PathType Leaf)) { return [pscustomobject]@{ Claude = $null; Codex = $null; Reason = "the work $other continues the sessions of the investigation" } }
	$claude = if (Find-ClaudeSessionFile $state.sessions.Claude $Record.Folder) { [string]$state.sessions.Claude }
	$codex = if ((Test-CodexSessionFile $state.sessions.Codex) -and (Test-Path -LiteralPath (Join-Path $Record.Folder '.seen-Codex'))) { [string]$state.sessions.Codex }
	if (-not $claude -and -not $codex) { return [pscustomobject]@{ Claude = $null; Codex = $null; Reason = 'the investigation has no sessions' } }
	[pscustomobject]@{ Claude = $claude; Codex = $codex; Reason = $null }
}

# The section of the first message of the sessions of an investigation in a work of Impl: the investigation is in their
# memory, and the paths change.
function Get-InvestigationHandoffText {
	param([object]$Record, [string[]]$Worktrees)
	$tick = [char]96
	$clones = @($Record.State.repositories | Where-Object { $_ -and $_.path } | ForEach-Object { "$tick$($_.path)$tick" })
	$paths = @($Worktrees | ForEach-Object { "$tick$_$tick" }) -join ', '
	@(
		"Ты продолжаешь сессию расследования этой задачи: его выводы у тебя в памяти, а отчёт — в ``$(Join-Path $Record.Folder 'Investigation.md')``. Теперь начинается реализация по правилам этого сообщения: они заменяют правила расследования, а шаги InvestigateStep больше не вызывай."
		"Расследование шло в папке ``$($Record.Folder)``$(if ($clones.Count) { " и читало основные копии репозиториев: $($clones -join ', '). Их не меняй" })."
		"Работай только в рабочих копиях этой работы: $paths. Пути файлов из расследования веди к ним, а не к основным копиям."
	) -join "`n"
}

# Records in the investigation that a work of Impl continues its sessions: a later Investigate of the workflow then
# continues in forks of them.
function Set-InvestigationHandedTo {
	param([object]$Record, [string]$WorkFolder)
	Use-InvestigationLock $Record.Folder {
		$state = Read-InvestigationState $Record.Folder
		$state.handedTo = [ordered]@{ folder = $WorkFolder; at = (Get-AgentNow) }
		Save-InvestigationState $Record.Folder $state
		$script:investigationRound = if ($state.round) { [int]$state.round } else { 1 }
	}
	Add-InvestigationJournal $Record.Folder $script:investigationRound 'передача в реализацию' "Сессии расследования продолжает работа Impl ``$WorkFolder``."
}

# ---- The workflows of a job ----

# The coding workflows of a job in its context.json from GetContext: the workflows with a coding task that is not
# cancelled. Returns Key and Title, in the order of the context.
function Get-JobCodingWorkflows {
	param([string]$ContextFile)
	$context = try { [IO.File]::ReadAllText($ContextFile) | ConvertFrom-Json } catch { return @() }
	@(foreach ($workflow in @($context.workflows.items | Where-Object { $_ })) {
		$coding = @($workflow.tasks | Where-Object { $_.type -in $investigationCodingTaskTypes -and $_.status -notin $investigationSkippedTaskStatuses })
		if ($coding.Count -and $workflow.status -notin 'CAN') { [pscustomobject]@{ Key = ([string]$workflow.key).ToLowerInvariant(); Title = [string]$workflow.title } }
	})
}

# The chunks of the design works of a job (Chunks.result.json of DesignJob chunk): a dictionary from the key of a workflow
# to Name, Objective, and DependsOn.
function Get-JobChunks {
	param([string]$JobFolder)
	$chunks = @{}
	foreach ($file in @(Get-ChildItem -Path (Join-Path $JobFolder 'Impl\*\Chunks.result.json') -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc)) {
		$data = try { [IO.File]::ReadAllText($file.FullName) | ConvertFrom-Json } catch { $null }
		foreach ($chunk in @($data.chunks | Where-Object { $_ -and $_.workflow })) {
			$chunks[([string]$chunk.workflow).ToLowerInvariant()] = [pscustomobject]@{ Name = [string]$chunk.name; Objective = [string]$chunk.objective; DependsOn = @($chunk.dependsOn | Where-Object { $_ }) }
		}
	}
	$chunks
}

# ---- Repositories ----

# The repository of a name: owner/name, a GitHub link, or a name of the default owner. Returns Owner and Name; throws for
# another text.
function Resolve-InvestigationRepository {
	param([string]$Text)
	$value = ([string]$Text).Trim()
	if ($value -match '^https?://github\.com/([A-Za-z0-9._-]+)/([A-Za-z0-9._-]+?)(?:\.git)?(?:[/?#].*)?$') { return [pscustomobject]@{ Owner = $Matches[1]; Name = $Matches[2] } }
	if ($value -match '^([A-Za-z0-9._-]+)/([A-Za-z0-9._-]+)$') { return [pscustomobject]@{ Owner = $Matches[1]; Name = $Matches[2] } }
	if ($value -match '^[A-Za-z0-9._-]+$') { return [pscustomobject]@{ Owner = [string](Get-PathsConfig).defaultOwner; Name = $value } }
	throw "'$Text' is not a repository: give its name, owner/name, or its GitHub link."
}

# Whether pull is not allowed in the main copy of a repository: a repository with a baseline (Configuration\Paths.json),
# such as CargoWise, changes its main copy only through baseline and pump.
function Test-InvestigationNoPull {
	param([string]$Repository)
	[bool](@((Get-PathsConfig).baselines | Where-Object { $_ -and ([string]$_.repo) -ieq $Repository -and $_.baseline }).Count)
}

function Invoke-InvestigationGit {
	param([string]$Path, [string[]]$Arguments)
	$ErrorActionPreference = 'Continue'
	$output = @(& git -C $Path @Arguments 2>&1 | ForEach-Object { "$_" })
	$code = $LASTEXITCODE
	$ErrorActionPreference = 'Stop'
	[pscustomobject]@{ Code = $code; Output = $output; Text = ($output -join "`n").Trim() }
}

# Clones a repository into githubBase\<owner>\<name>, as clone does: only its default branch, with the owner as the user
# name of the link, so that the credential manager selects the account, and with the .gituser settings. Returns the path.
function Invoke-InvestigationClone {
	param([string]$Owner, [string]$Name)
	$config = Get-PathsConfig
	$path = Join-Path (Join-Path $config.githubBase $Owner) $Name
	if (Test-Path -LiteralPath $path) { throw "$path exists, but it is not a clone of $Owner/$($Name): look at it, and give another repository." }
	$url = "https://$Owner@github.com/$Owner/$Name.git"
	$ErrorActionPreference = 'Continue'
	$head = @(git ls-remote --symref $url HEAD 2>$null)
	$code = $LASTEXITCODE
	$ErrorActionPreference = 'Stop'
	if ($code) { throw "GitHub has no repository $Owner/$Name, or the account has no access to it (git ls-remote exit code $code)." }
	$branch = @($head | Where-Object { $_ -match '^ref:\s+refs/heads/(\S+)\s+HEAD' } | ForEach-Object { $Matches[1] })[0]
	$null = New-Item -ItemType Directory -Force (Split-Path $path)
	$arguments = @('clone', '--single-branch') + @(if ($branch) { '--branch', $branch }) + @($url, $path)
	$ErrorActionPreference = 'Continue'
	$output = @(& git @arguments 2>&1 | ForEach-Object { "$_" })
	$code = $LASTEXITCODE
	$ErrorActionPreference = 'Stop'
	if ($code) { throw "git clone $Owner/$Name ended with exit code $($code): $(@($output | Select-Object -Last 3) -join ' ')" }
	Apply-GitUser $path
	$path
}

# The main branch of a clone on origin: the branch of origin/HEAD, or else master or main. $null without one.
function Get-InvestigationMainBranch {
	param([string]$Path)
	$head = Invoke-InvestigationGit $Path @('symbolic-ref', '--short', 'refs/remotes/origin/HEAD')
	if (-not $head.Code -and $head.Text -match '^origin/(.+)$') { return $Matches[1] }
	foreach ($name in 'master', 'main') {
		if (-not (Invoke-InvestigationGit $Path @('rev-parse', '--verify', '--quiet', "refs/remotes/origin/$name")).Code) { return $name }
	}
	$null
}

# Prepares a repository for an investigation: clones it when it has no clone, fetches origin, and fast-forwards a clean
# main copy on its main branch when it is behind and pull is allowed (Test-InvestigationNoPull). A main copy on another
# branch or with changes of tracked files stays as it is: Use tells how the agents read it then. Use is origin (the main
# branch of origin through git, without a change of the clone) or current (the working tree as it is); without Use, the
# result has Ask with the question for the user. Returns Ask (or $null) and Entry: name, repository, path, mode (main,
# origin, or current), branch, ref (what the agents read), commit, commitDate, behind, pulled, noPull, cloned, note.
function Initialize-InvestigationRepository {
	param([string]$Text, [ValidateSet('', 'origin', 'current')][string]$Use = '')
	$repo = Resolve-InvestigationRepository $Text
	$repository = "$($repo.Owner)/$($repo.Name)"
	$path = Get-RepositoryFolder $repo.Owner $repo.Name
	$cloned = $false
	if (-not $path) {
		Write-Host "Cloning $repository..." -ForegroundColor DarkGray
		$path = Invoke-InvestigationClone $repo.Owner $repo.Name
		$cloned = $true
	}
	$notes = [System.Collections.Generic.List[string]]::new()
	$fetch = Invoke-InvestigationGit $path @('fetch', '--quiet', 'origin')
	if ($fetch.Code) { $notes.Add("git fetch не удался (код $($fetch.Code)): $(Get-FirstLine $fetch.Text). Данные origin могут быть старыми.") }
	$main = Get-InvestigationMainBranch $path
	if (-not $main) { throw "$path has no origin/master and no origin/main." }
	$branch = (Invoke-InvestigationGit $path @('rev-parse', '--abbrev-ref', 'HEAD')).Text
	$changes = @((Invoke-InvestigationGit $path @('status', '--porcelain', '--untracked-files=no')).Output | Where-Object { "$_".Trim() })
	$noPull = Test-InvestigationNoPull $repository
	$mode = $Use
	if (-not $mode) {
		if ($branch -ne $main -or $changes.Count) {
			$what = @(
				if ($branch -ne $main) { "на ветке $branch, а не на $main" }
				if ($changes.Count) { "с изменениями в $($changes.Count) файлах" }
			) -join ' и '
			$ask = "Основная копия $repository ($path) $what. Я её не трогаю. Как читать код?`n  1. origin/$main через git, клон не меняется (-Use origin).`n  2. Рабочую копию как есть (-Use current).`n  3. Я сам переключу клон, потом снова подготовь репозиторий."
			return [pscustomobject]@{ Ask = $ask; Entry = $null; Path = $path; Main = $main }
		}
		$mode = 'main'
	}
	$pulled = $false
	$behind = 0
	if ($mode -eq 'main') {
		$count = Invoke-InvestigationGit $path @('rev-list', '--count', "HEAD..origin/$main")
		$behind = if (-not $count.Code) { [int]$count.Text } else { 0 }
		if ($behind -gt 0 -and -not $noPull) {
			$merge = Invoke-InvestigationGit $path @('merge', '--ff-only', '--quiet', "origin/$main")
			if ($merge.Code) { $notes.Add("fast-forward до origin/$main не удался: $(Get-FirstLine $merge.Text). Копия отстаёт на $behind коммитов.") } else { $pulled = $true; $behind = 0 }
		} elseif ($behind -gt 0) {
			$notes.Add("pull в этом репозитории запрещён: рабочая копия отстаёт от origin/$main на $behind коммитов. Свежий код читай через git из origin/$main (git show, git grep, git log).")
		}
	}
	$ref = switch ($mode) { 'origin' { "origin/$main" } default { 'HEAD' } }
	$commit = (Invoke-InvestigationGit $path @('rev-parse', '--verify', $ref)).Text
	$date = (Invoke-InvestigationGit $path @('log', '-1', '--format=%cs', $ref)).Text
	if ($mode -eq 'origin') { $notes.Add("Читай код только через git из origin/$($main): git -C '$path' show origin/$($main):<файл>, git grep <текст> origin/$main, git log origin/$main. Файлы рабочей копии — другой ветки или с изменениями.") }
	if ($mode -eq 'current') { $notes.Add("Рабочая копия как есть: ветка $branch$(if ($changes.Count) { ", изменений в $($changes.Count) файлах" }). Это не $($main): учитывай это в выводах.") }
	$entry = [ordered]@{
		name = $repo.Name; repository = $repository; path = $path; mode = $mode; branch = $branch; main = $main; ref = $ref
		commit = $commit; commitDate = $date; behind = $behind; pulled = $pulled; noPull = $noPull; cloned = $cloned; at = (Get-AgentNow); note = ($notes -join ' ')
	}
	[pscustomobject]@{ Ask = $null; Entry = $entry; Path = $path; Main = $main }
}

# The text of a prepared repository for the agents.
function Format-InvestigationRepository {
	param([System.Collections.IDictionary]$Entry)
	$short = if ($Entry.commit) { $Entry.commit.Substring(0, [Math]::Min(10, $Entry.commit.Length)) }
	$how = switch ($Entry.mode) {
		'origin' { "читай origin/$($Entry.main) через git" }
		'current' { "рабочая копия как есть, ветка $($Entry.branch)" }
		default { "ветка $($Entry.branch)$(if ($Entry.pulled) { ', обновлена до origin' } elseif ($Entry.behind) { ", отстаёт на $($Entry.behind)" })" }
	}
	"$($Entry.repository): ``$($Entry.path)``, $how, коммит $short от $($Entry.commitDate)$(if ($Entry.cloned) { ', клон создан сейчас' }).$(if ($Entry.note) { " $($Entry.note)" })"
}

# Adds a prepared repository to the state, or replaces the entry of its path.
function Add-InvestigationRepository {
	param([System.Collections.IDictionary]$State, [System.Collections.IDictionary]$Entry)
	$State.repositories = @(@($State.repositories | Where-Object { $_ -and ([string]$_.path) -ine [string]$Entry.path }) + $Entry)
}

# ---- Files for eDocs ----

# The name of a file for eDocs: the characters that a file name cannot have become _, 150 characters at most.
function ConvertTo-InvestigationFileName {
	param([string]$Text)
	$invalid = [IO.Path]::GetInvalidFileNameChars()
	$name = -join ($Text.ToCharArray() | ForEach-Object { if ($invalid -contains $_) { '_' } else { $_ } })
	$name = ($name -replace '\s+', ' ').Trim().TrimEnd('.')
	if ($name.Length -gt 150) { $name = $name.Substring(0, 150).TrimEnd() }
	$name
}

# The folder of the files of a job for eDocs: <upload root>\<job>, or Downloads of the user without the upload root.
function Get-InvestigationUploadFolder {
	param([string]$Job)
	$root = if (Test-Path -LiteralPath $investigationUploadRoot -PathType Container) { $investigationUploadRoot } else { Join-Path $HOME 'Downloads' }
	$folder = Join-Path $root $Job
	$null = New-Item -ItemType Directory -Force $folder
	$folder
}
