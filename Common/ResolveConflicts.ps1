# Resolves the conflicts of the merge in progress in the current checkout with Codex, then commits the merge. pump runs it
# when its merge stops with conflicts, and when it finds a merge in progress.
# 1. It saves the context of the task: the job of the branch name with GetContext, the pull request of the
#    branch with GetPR, and the list of the AGENTS.md files and .knowledge folders on the paths from the root to the
#    files that the branch changed or that have conflicts. The task for Codex is Prompts\Resolve conflicts.md with them.
# 2. Codex (gpt-6-astra, high reasoning) resolves the conflicts without the user: `codex exec resume` of a named
#    session (Common\CodexSession.ps1), in this console. Its last message follows a JSON schema: status (resolved or
#    needs_user), summary, and question.
# 3. When Codex reports resolved, and no file is unmerged or has a conflict marker, the script commits the merge without
#    a question. Otherwise it opens the same session for the user (`codex resume`), checks the merge when the user
#    leaves Codex, and asks before the commit. When conflicts are left, the user can run Codex again, abort the merge,
#    or leave it in progress: pump then continues it.
# The files of a run are in <git dir>\pump-merge: task.md, schema.json, answer.json (the last message of Codex), and
# session.json (MERGE_HEAD, the session, and the conflicted files). A later run for the same MERGE_HEAD opens this
# session for the user. The commit deletes the folder.
# Exit codes: 0 when the merge is committed, 1 when it is aborted, 3 when it stays in progress.
param(
	# The merged commit as the task names it, such as "'master' at the baseline commit 6d01630". By default, the commit
	# and its subject.
	[string]$Target
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "common.ps1")

$model = 'gpt-6-astra'
# A bare word: codex.cmd does not keep the quotes of "high", and codex reads a value that is not TOML as a string.
$effort = 'high'
$scriptsRoot = Split-Path $PSScriptRoot -Parent
$pwsh = (Get-Process -Id $PID).Path
$answerSchema = @'
{
	"type": "object",
	"additionalProperties": false,
	"required": ["status", "summary", "question"],
	"properties": {
		"status": { "type": "string", "enum": ["resolved", "needs_user"] },
		"summary": { "type": "string" },
		"question": { "type": ["string", "null"] }
	}
}
'@

# git output lines; nothing when git fails.
function Get-GitOutput {
	$ErrorActionPreference = "Continue"
	git @args 2>$null
}

# The unmerged files of the index: path -> the kind of the conflict, from the stages of the path.
function Get-UnmergedFiles {
	$kinds = @{ '123' = 'both modified'; '23' = 'both added'; '12' = 'deleted by them'; '13' = 'deleted by us'; '2' = 'added by us'; '3' = 'added by them'; '1' = 'both deleted' }
	$stages = [ordered]@{}
	$text = @(Get-GitOutput -c core.quotePath=false ls-files -u -z) -join "`n"
	foreach ($entry in $text.Split([char]0, [StringSplitOptions]::RemoveEmptyEntries)) {
		# <mode> <object> <stage><tab><path>
		$tab = $entry.IndexOf("`t")
		if ($tab -lt 0) { continue }
		$path = $entry.Substring($tab + 1)
		$stages[$path] = "$($stages[$path])$($entry.Substring(0, $tab).Split(' ')[-1])"
	}
	$files = [ordered]@{}
	foreach ($path in $stages.Keys) {
		$key = -join ($stages[$path].ToCharArray() | Sort-Object)
		$files[$path] = if ($kinds.ContainsKey($key)) { $kinds[$key] } else { 'conflict' }
	}
	$files
}

# The state of the merge. Only the conflicted files are checked for conflict markers: an incoming file can have such a
# line on purpose.
function Get-MergeState {
	$inProgress = [bool](Get-GitOutput rev-parse -q --verify MERGE_HEAD)
	$unmerged = Get-UnmergedFiles
	$markers = @()
	if ($inProgress -and $files) {
		$lines = @(Get-GitOutput -c core.quotePath=false diff --cached --check -- @files) + @(Get-GitOutput -c core.quotePath=false diff --check -- @files)
		$markers = @($lines | ForEach-Object { if ($_ -match '^(.+?):\d+: leftover conflict marker') { $Matches[1] } } | Sort-Object -Unique)
	}
	[pscustomobject]@{
		InProgress = $inProgress
		Unmerged = $unmerged
		Markers = $markers
		Resolved = $inProgress -and $unmerged.Count -eq 0 -and $markers.Count -eq 0
	}
}

function Format-Problems {
	param([object]$State)
	@(
		if ($State.Unmerged.Count) { "unmerged: $(@($State.Unmerged.Keys) -join ', ')" }
		if ($State.Markers.Count) { "leftover conflict markers: $($State.Markers -join ', ')" }
	) -join '; '
}

# Runs a script of the scripts folder in another pwsh and returns the folder that it writes as its last output line, as
# GetContext and GetPR do, or $null. Their progress goes to this console.
function Invoke-ContextScript {
	param([string]$Name, [string[]]$Arguments)
	$ErrorActionPreference = "Continue"
	$output = @(& $pwsh -NoProfile -File (Join-Path $scriptsRoot $Name) @Arguments)
	$code = $LASTEXITCODE
	$folder = "$(@($output | Where-Object { "$_".Trim() }) | Select-Object -Last 1)".Trim()
	if ($code -in 0, 2 -and $folder -and (Test-Path -LiteralPath $folder -PathType Container)) { $folder }
}

# The pull request of the branch: the open one, else the last one. Error is set when gh fails.
function Find-BranchPullRequest {
	$ErrorActionPreference = "Continue"
	$json = gh pr list --head $branch --state all --limit 20 --json number,url,state 2>$null
	$code = $LASTEXITCODE
	if ($code -ne 0) { return [pscustomobject]@{ PullRequest = $null; Error = "gh pr list failed with code $code" } }
	$pullRequests = @(($json -join "`n") | ConvertFrom-Json)
	$open = @($pullRequests | Where-Object state -eq 'OPEN')
	[pscustomobject]@{ PullRequest = $(if ($open) { $open[0] } else { $pullRequests | Select-Object -First 1 }); Error = $null }
}

# The WTG knowledge: .knowledge in a folder above the main checkout that has .knowledge\AGENTS.md, or $null for a main
# checkout in its Personal folder, which the WTG routing excludes.
function Get-OrganizationKnowledge {
	$main = Get-MainWorktreePath $root
	if (-not $main) { return }
	$folder = Split-Path $main -Parent
	while ($folder) {
		if (Test-Path -LiteralPath (Join-Path $folder '.knowledge\AGENTS.md') -PathType Leaf) {
			if ($main.StartsWith((Join-Path $folder 'Personal') + '\', [StringComparison]::OrdinalIgnoreCase)) { return }
			return Join-Path $folder '.knowledge'
		}
		$folder = Split-Path $folder -Parent
	}
}

# The folders on the paths from the root to the files that have AGENTS.md or .knowledge, the root first. In CargoWise,
# git does not track them in the root: the files are checked on the disk.
function Get-RepositoryKnowledge {
	param([string[]]$Paths)
	$folders = [System.Collections.Generic.SortedSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
	$null = $folders.Add('')
	foreach ($path in $Paths) {
		$folder = [IO.Path]::GetDirectoryName($path.Replace('/', '\'))
		# A folder in the set has its parents in the set.
		while ($folder -and $folders.Add($folder)) { $folder = [IO.Path]::GetDirectoryName($folder) }
	}
	foreach ($folder in $folders) {
		$full = if ($folder) { Join-Path $root $folder } else { $root }
		$names = @('AGENTS.md', '.knowledge' | Where-Object { Test-Path -LiteralPath (Join-Path $full $_) })
		if ($names) { [pscustomobject]@{ Folder = $(if ($folder) { $folder } else { '.' }); Names = $names } }
	}
}

# Saves the context of the task and writes task.md and schema.json. Unmerged is the result of Get-UnmergedFiles.
function New-TaskFile {
	param([System.Collections.IDictionary]$Unmerged)
	Write-Host "Saving the context of the task..." -ForegroundColor DarkGray
	$context = [System.Collections.Generic.List[string]]::new()
	$job = if ($branch -match '(?i)(?<![A-Za-z0-9])(WI|CS|PRJ)(\d{8})(?!\d)') { $Matches[1].ToUpperInvariant() + $Matches[2] }
	$jobFolder = $null
	if ($job) {
		# The files of the job have the kind of the job at the start of their names: WI_, CS_, or PRJ_.
		$kind = $job -replace '\d+$'
		$folder = Invoke-ContextScript 'GetContext.ps1' @($job)
		if ($folder) {
			$jobFolder = Split-Path $folder -Parent
			$context.Add("- Задача ${job}: ``$folder``. Начни с ``$($kind)_Description.md``; ``$($kind)_Conversation.md``, ``$($kind)_Notes.md``, ``$($kind)_TaskNotes.md`` и ``eDocs\`` читай, когда они объясняют изменение.")
		} else {
			Write-Host "GetContext could not save the context of $job." -ForegroundColor Yellow
			$context.Add("- Задача ${job}: контекст не удалось сохранить автоматически. Если он нужен, сохрани его командой ``GetContext $job``.")
		}
	} else {
		$context.Add('- В имени ветки нет номера задачи.')
	}

	$lookup = Find-BranchPullRequest
	$pullRequest = $lookup.PullRequest
	if ($pullRequest) {
		$copy = $null
		if ($jobFolder) {
			# GetContext has just saved the pull requests that the job links.
			$saved = Join-Path $jobFolder "GitHub.PRs\$(($pullRequest.url -split '/')[-3])\$($pullRequest.number)"
			if (Test-Path -LiteralPath (Join-Path $saved 'PR.md') -PathType Leaf) { $copy = $saved }
		}
		if (-not $copy) { $copy = Invoke-ContextScript 'GetPR.ps1' (@($pullRequest.url, '-NoFetch') + $(if ($job) { '-Job', $job })) }
		if ($copy) {
			$context.Add("- PR ветки $($pullRequest.url): ``$copy``. ``PR.md`` — описание и таблица файлов, ``Threads.md`` — ветки обсуждений, ``diff\PR.diff`` — дифф.")
		} else {
			Write-Host "GetPR could not save $($pullRequest.url)." -ForegroundColor Yellow
			$context.Add("- PR ветки $($pullRequest.url): копию сохранить не удалось, читай его через ``gh``.")
		}
	} elseif ($lookup.Error) {
		Write-Host "The pull request of the branch is unknown: $($lookup.Error)." -ForegroundColor Yellow
		$context.Add("- PR ветки найти не удалось ($($lookup.Error)): найди его через ``gh pr list --head $branch``.")
	} else {
		$context.Add('- У ветки нет PR.')
	}

	$knowledge = [System.Collections.Generic.List[string]]::new()
	$organization = Get-OrganizationKnowledge
	if ($organization) {
		$knowledge.Add("- WTG knowledge: ``$(Join-Path $organization 'AGENTS.md')`` и обязательный ``$(Join-Path $organization '.agents\common.md')``. Из разделов, на которые они ссылаются, прочитай те, что касаются файлов с конфликтами и изменений ветки.")
	}
	$changed = @(Get-GitOutput -c core.quotePath=false diff --name-only $base HEAD)
	$folders = @(Get-RepositoryKnowledge ($changed + $files))
	$knowledge.Add("- Инструкции и knowledge репозитория: ``AGENTS.md`` и папка ``.knowledge`` в корне рабочей копии и в папках на пути от корня до каждого файла, который ветка изменила ($($base.Substring(0, 12))..HEAD, $($changed.Count) файлов) или в котором конфликт. В папке ``.knowledge`` начни с ``README.md``, если он есть, и прочитай документы, которые касаются этих файлов. Где они есть:")
	if ($folders) {
		foreach ($item in $folders) {
			$names = ($item.Names | ForEach-Object { '`' + $_ + '`' }) -join ', '
			$knowledge.Add("  - ``$($item.Folder)``: $names")
		}
	} else {
		$knowledge.Add('  - таких папок нет.')
	}

	$conflicts = @(foreach ($path in $Unmerged.Keys) { "  - ``$path`` ($($Unmerged[$path]))" })
	$values = [ordered]@{
		TARGET = $Target
		BRANCH = $branch
		REPOSITORY = $root
		HEAD = $head
		MERGE_HEAD = $mergeHead
		BASE = $base
		CONFLICTS = $conflicts -join "`n"
		KNOWLEDGE = $knowledge -join "`n"
		CONTEXT = $context -join "`n"
	}
	$task = Get-Content -LiteralPath (Join-Path $scriptsRoot 'Prompts\Resolve conflicts.md') -Raw -Encoding utf8
	foreach ($key in $values.Keys) { $task = $task.Replace("{$key}", [string]$values[$key]) }
	Set-Content -LiteralPath $taskFile -Value $task -Encoding utf8 -NoNewline
	Set-Content -LiteralPath $schemaFile -Value $answerSchema -Encoding utf8
}

function Save-Record {
	[ordered]@{ mergeHead = $mergeHead; session = $script:sessionId; name = $sessionName; files = @($files) } |
		ConvertTo-Json | Set-Content -LiteralPath $recordFile -Encoding utf8
}

function Read-Answer {
	try { Get-Content -LiteralPath $answerFile -Raw -ErrorAction Stop | ConvertFrom-Json } catch { $null }
}

# Runs codex in this console and waits for it: without redirection, so that its screen works.
function Invoke-Codex {
	param([string[]]$Arguments)
	$info = [System.Diagnostics.ProcessStartInfo]::new($codex)
	foreach ($argument in $Arguments) { $info.ArgumentList.Add($argument) }
	$info.UseShellExecute = $false
	$info.WorkingDirectory = $root
	$process = [System.Diagnostics.Process]::Start($info)
	$process.WaitForExit()
	$process.ExitCode
}

# The merge ended outside the script, such as in Codex: committed when HEAD has MERGE_HEAD as a parent, else aborted.
function Get-EndedMergeResult {
	if (@(Get-GitOutput rev-parse 'HEAD^@') -contains $mergeHead) {
		Write-Host "The merge was committed outside pump: $(Get-GitOutput rev-parse --short HEAD)." -ForegroundColor Yellow
		Remove-Item -LiteralPath $stateFolder -Recurse -Force -ErrorAction SilentlyContinue
		return 0
	}
	Write-Host "The merge was aborted outside pump." -ForegroundColor Yellow
	Remove-Item -LiteralPath $stateFolder -Recurse -Force -ErrorAction SilentlyContinue
	1
}

# Commits the merge with the subject of git (MERGE_MSG) and the list of the conflicted files.
function Complete-Merge {
	$subject = Get-Content -LiteralPath (Join-Path $gitDir 'MERGE_MSG') -TotalCount 1 -ErrorAction SilentlyContinue
	if (-not $subject) { $subject = "Merge $Target into $branch" }
	$message = @('-m', $subject)
	if ($files) { $message += '-m', ("Conflicts resolved in:`n" + (($files | ForEach-Object { "- $_" }) -join "`n")) }
	$ErrorActionPreference = "Continue"
	git commit --quiet @message 2>&1 | Out-Host
	$commitExit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"
	if ($commitExit -ne 0) {
		Write-Host "The commit failed (see the message above)." -ForegroundColor Red
		Wait-AnyKey
		return 3
	}
	Remove-Item -LiteralPath $stateFolder -Recurse -Force -ErrorAction SilentlyContinue
	Write-Host "The merge is committed: $(Get-GitOutput rev-parse --short HEAD). The conflict resolution: git show --remerge-diff HEAD" -ForegroundColor Green
	0
}

# The choice after Codex when conflicts are left or the user declines the commit: Codex, Abort, or Leave.
function Read-NextStep {
	Write-Host "[C] Codex again   [A] abort the merge   [L] leave the merge in progress " -ForegroundColor Yellow -NoNewline
	while ($true) {
		# The key, not the character: the keys work in the Russian layout too.
		$key = [Console]::ReadKey($true).Key
		$step = switch ($key) { 'C' { 'Codex' } 'A' { 'Abort' } 'L' { 'Leave' } }
		if ($step) {
			Write-Host $step
			return $step
		}
	}
}

# Resolves the merge. Returns the exit code.
function Resolve-Merge {
	$state = Get-MergeState
	if ($state.Resolved) {
		Write-Host "No conflicts are left in the merge of $Target." -ForegroundColor Green
		if (Confirm-Action "Commit the merge and continue?") { return Complete-Merge }
		return 3
	}
	if (-not $codex) {
		Write-Host "codex is not on PATH." -ForegroundColor Red
		Wait-AnyKey
		return 3
	}

	$prompt = $null
	if ($script:record) {
		# A run of pump stopped in this merge: the user takes part from now on.
		Write-Host "pump continues the merge in the Codex session '$sessionName'." -ForegroundColor Cyan
		if (-not (Test-Path -LiteralPath $taskFile -PathType Leaf)) { New-TaskFile $state.Unmerged }
		$prompt = "pump запущен снова, слияние не закончено: $(Format-Problems $state). Перечитай задачу в $taskFile и продолжи."
	} else {
		Write-Host ""
		Write-Host "== Conflicted files: $($state.Unmerged.Count). Codex resolves them. ==" -ForegroundColor Cyan
		foreach ($path in $state.Unmerged.Keys) { Write-Host "  $path ($($state.Unmerged[$path]))" -ForegroundColor DarkGray }
		New-TaskFile $state.Unmerged
		Write-Host "Starting the Codex session '$sessionName'..." -ForegroundColor DarkGray
		$sessionOutput = @(& $pwsh -NoProfile -NonInteractive -File (Join-Path $PSScriptRoot 'CodexSession.ps1') -Directory $root -Name $sessionName 2>$null)
		$session = try { $sessionOutput | Select-Object -Last 1 | ConvertFrom-Json } catch { $null }
		$script:sessionId = $session.id
		if (-not $script:sessionId) {
			Write-Host "The named session did not start ($(if ($session.error) { $session.error } else { 'CodexSession.ps1 gave no result' })): Codex starts in this console for the user." -ForegroundColor Yellow
		} elseif ($session.error) {
			Write-Host "The session has no name: $($session.error)" -ForegroundColor Yellow
		}
		Save-Record
		$prompt = "Прочитай задачу в $taskFile и выполни её."
		if ($script:sessionId) {
			Write-Host ""
			Write-Host "== Codex resolves the conflicts: $taskFile ==" -ForegroundColor Cyan
			Write-Host "Ctrl+C stops Codex and pump. pump run again continues the merge." -ForegroundColor DarkGray
			Remove-Item -LiteralPath $answerFile -ErrorAction SilentlyContinue
			$execExit = Invoke-Codex @('exec', 'resume', $script:sessionId, '-m', $model, '-c', "model_reasoning_effort=$effort", '--output-schema', $schemaFile, '-o', $answerFile, $prompt)
			$answer = Read-Answer
			$state = Get-MergeState
			if (-not $state.InProgress) { return Get-EndedMergeResult }
			Write-Host ""
			if ($answer) {
				Write-Host "Codex: $($answer.summary)" -ForegroundColor Gray
				if ($answer.question) { Write-Host "Question: $($answer.question)" -ForegroundColor Yellow }
			} else {
				Write-Host "codex exec ended with code $execExit and no answer." -ForegroundColor Yellow
			}
			if ($answer.status -eq 'resolved' -and $state.Resolved) { return Complete-Merge }
			$prompt = if ($answer.status -eq 'resolved') { "pump проверил слияние, оно не закончено: $(Format-Problems $state). Исправь это." }
		}
	}

	while ($true) {
		$arguments = if ($script:sessionId) { @('resume', $script:sessionId) } elseif ($script:startedOnce) { @('resume', '--last') } else { @() }
		$arguments += '-m', $model, '-c', "model_reasoning_effort=$effort"
		if ($prompt) { $arguments += $prompt }
		Write-Host ""
		Write-Host "== Codex for the user: answer its questions, then leave it with /exit. pump then checks the merge. ==" -ForegroundColor Cyan
		$null = Invoke-Codex $arguments
		$script:startedOnce = $true
		$state = Get-MergeState
		if (-not $state.InProgress) { return Get-EndedMergeResult }
		if ($state.Resolved) {
			if (Confirm-Action "No conflicts are left. Commit the merge and continue?") { return Complete-Merge }
		} else {
			Write-Host "The merge is not resolved: $(Format-Problems $state)." -ForegroundColor Yellow
		}
		$step = Read-NextStep
		if ($step -eq 'Abort') {
			$ErrorActionPreference = "Continue"
			git merge --abort 2>&1 | Out-Host
			$abortExit = $LASTEXITCODE
			$ErrorActionPreference = "Stop"
			if ($abortExit -ne 0) {
				Write-Host "git merge --abort failed (see the message above)." -ForegroundColor Red
				return 3
			}
			Remove-Item -LiteralPath $stateFolder -Recurse -Force -ErrorAction SilentlyContinue
			Write-Host "The merge is aborted." -ForegroundColor Yellow
			return 1
		}
		if ($step -eq 'Leave') { return 3 }
		$prompt = if (-not $state.Resolved) { "pump проверил слияние, оно не закончено: $(Format-Problems $state). Продолжи." }
	}
}

$root = Get-RepoRoot
$gitDir = Get-GitOutput rev-parse --absolute-git-dir
$mergeHead = Get-GitOutput rev-parse -q --verify MERGE_HEAD
if (-not $root -or -not $mergeHead) {
	Write-Host "Error: no merge is in progress." -ForegroundColor Red
	Wait-AnyKey
	exit 1
}
$branch = Get-GitOutput symbolic-ref --short -q HEAD
$head = Get-GitOutput rev-parse HEAD
$base = @(Get-GitOutput merge-base HEAD MERGE_HEAD) | Select-Object -First 1
if (-not $base) { $base = $head }
if (-not $Target) { $Target = "the commit $(Get-GitOutput rev-parse --short MERGE_HEAD) ($(Get-GitOutput log -1 --format=%s MERGE_HEAD))" }
$codex = Get-Command codex -CommandType Application -ErrorAction SilentlyContinue | Where-Object { $_.Source -match '\.(cmd|exe)$' } | Select-Object -First 1 -ExpandProperty Source

$stateFolder = Join-Path $gitDir 'pump-merge'
$null = New-Item -ItemType Directory -Path $stateFolder -Force
$taskFile = Join-Path $stateFolder 'task.md'
$schemaFile = Join-Path $stateFolder 'schema.json'
$answerFile = Join-Path $stateFolder 'answer.json'
$recordFile = Join-Path $stateFolder 'session.json'
$record = try { Get-Content -LiteralPath $recordFile -Raw -ErrorAction Stop | ConvertFrom-Json } catch { $null }
if ($record -and $record.mergeHead -ne $mergeHead) { $record = $null }
$sessionId = if ($record) { $record.session }
$sessionName = if ($record.name) { $record.name } else { "Merge $Target into $branch" }
$startedOnce = [bool]$record
# After the resolution, the index has no trace of the conflicts: the record keeps them for the checks and the commit.
$files = if ($record) { @($record.files) } else { @((Get-UnmergedFiles).Keys) }

$result = 3
try {
	# Only the last value: a stray output line must not change the exit code.
	$result = Resolve-Merge | Select-Object -Last 1
} finally {
	if ($result -eq 3) {
		Write-Host "The merge stays in progress. Resolve it, then run pump again: it commits the merge and continues." -ForegroundColor Yellow
		if ($sessionId) { Write-Host "The Codex session: codex resume $sessionId" -ForegroundColor DarkGray }
	}
}
exit $result
