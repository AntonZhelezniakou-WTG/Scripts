# The steps of a work of Impl, which the two agents of its tab call: Claude implements the task, and Codex watches the
# implementation and reviews it. The script keeps the state of the work in impl.json in the folder of the work, lets
# each phase start only when its conditions hold, and writes the next action of the calling agent on standard output.
# Thus the agents do not need to keep the order of the work in their memory: `status` tells it again, also after a
# compaction of the context or in a resumed session.
#
#   ImplStep <step> -Folder <folder of the work> -Agent <Codex|Claude> [options]
#
# The phases, in order:
#   plan        Each agent writes its own plan, Plan_<agent>.md, without reading the plan of the other. Then `plan`.
#   consensus   Claude merges the two plans into Plan.md (`merged`); Codex agrees (`agree`) or writes its objections into
#               PlanNotes_Codex.md (`object`). After three rounds of objections, Claude can end it with `merged -Final`.
#   implement   Claude implements. After each logical step, `checkpoint` saves a snapshot of the working tree as a git
#               commit object (with a temporary index: no branch, no ref, no change of the index of the user). Codex
#               reviews each new checkpoint (`wait` gives it), writes important remarks into Remarks_Codex.md, and then
#               `reviewed` publishes them: Common\ImplHook.ps1 gives Claude the published remarks.
#   review      `pass` (Claude) starts a review pass on a new snapshot: Codex reviews it, and a subagent of Claude with a
#               fresh context reviews it with Review\Pass<k>_Prompt.md. Each writes Review\Pass<k>_<agent>.md and calls
#               `result`. A pass is clean when neither has a finding and Codex published no remark during it (the code
#               of the pass lacks the fix of such a remark). Two clean passes in a row end the work (done); six
#               passes without that stop it (stopped). The pass after a clean pass is a confirming pass: both reviewers
#               look from another angle (Get-PassFocus), and Codex does not rely on its conclusion of the clean pass.
# A work without planning starts in implement; Impl starts it there also with a plan that the user gives.
#
# Steps: status, wait (blocks for at most -Seconds until the agent has an action), plan, merged [-Final], agree, object,
# checkpoint [-Note], reviewed [-Checkpoint], pass, result. Impl itself runs `begin` once: the snapshot of the start.
# The files of the agents use these headings: a remark `## R<n> [<weight>] <file>:<line> — <text>`, a finding of a pass
# `## X<k>.<n> ...` (Codex) or `## S<k>.<n> ...` (the subagent of Claude), and a reply of Claude `## <id>: <decision> —
# <text>` in Replies_Claude.md. The result of a pass ends with a section `## Проверено`, which tells what the review
# checked: `result` does not take a result without it, also a clean one, and not a result with a finding in another
# form or with neither a finding nor the line «Находок нет».
# The first step of an agent writes .seen-<agent> into the folder: Impl continues the Codex session only after it, as
# the session then got its first message. Impl reads the status for that message with -Preview, which writes nothing.
# The script does not load Common\common.ps1: Codex calls `wait` often. A lock file serializes the changes of impl.json.
# Exit codes: 0 with the next action, 1 when the step is not possible now (standard error tells why and what to do).
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0)]
	[string]$Step,
	[string]$Folder,
	[string]$Agent,
	[string]$Note,
	[int]$Checkpoint = -1,
	[int]$Seconds = 50,
	[switch]$Final,
	# Impl reads the status of an agent for its first message: that call is not a step of the agent.
	[switch]$Preview
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
$PSNativeCommandUseErrorActionPreference = $false
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

$utf8 = [Text.UTF8Encoding]::new($false)
$steps = 'status', 'wait', 'plan', 'merged', 'agree', 'object', 'checkpoint', 'reviewed', 'pass', 'result', 'begin'
# The review passes at most, and the clean passes in a row that end the work.
$passLimit = 6
$cleanTarget = 2
# The rounds of objections to the plan after which Claude can end the consensus alone.
$objectionLimit = 3

trap {
	[Console]::Error.WriteLine("ImplStep: $($_.Exception.Message)")
	exit 1
}

if ($Step -notin $steps) { throw "Give a step: $($steps -join ', ')." }
if (-not $Folder) { throw 'Give -Folder: the folder of the work.' }
$Folder = [IO.Path]::GetFullPath($Folder)
$stateFile = Join-Path $Folder 'impl.json'
if (-not (Test-Path -LiteralPath $stateFile -PathType Leaf)) { throw "$Folder is not the folder of a work of Impl: it has no impl.json." }
if ($Step -ne 'begin' -and $Agent -notin 'Codex', 'Claude') { throw 'Give -Agent Codex or -Agent Claude.' }
if ($Agent) { $Agent = if ($Agent -eq 'Codex') { 'Codex' } else { 'Claude' } }
# The first step of an agent shows that its session got the first message: Impl then continues that session.
if ($Agent -and -not $Preview) {
	$seen = Join-Path $Folder ".seen-$Agent"
	if (-not (Test-Path -LiteralPath $seen)) { try { [IO.File]::WriteAllText($seen, [datetime]::UtcNow.ToString('o')) } catch { } }
}

# ---- State ----

function Get-Now { [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture) }

# The state. `wait` reads it without the lock, so a read can meet the moment when a step replaces the file: it tries
# again.
function Read-State {
	for ($try = 1; ; $try++) {
		try {
			return [IO.File]::ReadAllText($stateFile) | ConvertFrom-Json -AsHashtable -DateKind String
		} catch {
			if ($try -ge 5) { throw }
			Start-Sleep -Milliseconds 200
		}
	}
}

# Writes the state at once, so that a reader never gets a part of it.
function Save-State {
	param([System.Collections.IDictionary]$State)
	$temp = "$stateFile.$PID.tmp"
	[IO.File]::WriteAllText($temp, (ConvertTo-Json -InputObject $State -Depth 10), $utf8)
	Move-Item -LiteralPath $temp -Destination $stateFile -Force
}

# Runs the body with the lock of the work: the other agent and the hook of Claude change impl.json too. The lock is a
# file that one process at a time holds open; a sandbox that lets a process write the folder lets it hold the file.
function Use-Lock {
	param([scriptblock]$Body)
	$path = Join-Path $Folder 'impl.lock'
	$watch = [Diagnostics.Stopwatch]::StartNew()
	$stream = $null
	while (-not $stream) {
		try {
			$stream = [IO.File]::Open($path, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
		} catch [System.IO.IOException] {
			if ($watch.Elapsed.TotalSeconds -gt 20) { throw 'Another step holds impl.lock for 20 seconds: call the step again.' }
			Start-Sleep -Milliseconds 100
		}
	}
	try { & $Body } finally { $stream.Dispose() }
}

# ---- Files of the agents ----

function Read-Text {
	param([string]$Name)
	$path = Join-Path $Folder $Name
	if (Test-Path -LiteralPath $path -PathType Leaf) { [IO.File]::ReadAllText($path) } else { '' }
}

# The entries of a file of the agents: the parts that start with a heading "## <id>". Returns Id, Heading, and Text (the
# heading and the lines up to the next heading of level 2).
function Read-Entries {
	param([string]$Name, [string]$IdPattern)
	$entries = [System.Collections.Generic.List[object]]::new()
	$current = $null
	foreach ($line in ((Read-Text $Name) -split '\r?\n')) {
		if ($line -match "^##\s+($IdPattern)(?![\w.])") {
			$current = [pscustomobject]@{ Id = $Matches[1]; Heading = $line; Lines = [System.Collections.Generic.List[string]]@($line) }
			$entries.Add($current)
		} elseif ($line -match '^##\s') {
			$current = $null
		} elseif ($current) {
			$current.Lines.Add($line)
		}
	}
	@($entries | ForEach-Object { [pscustomobject]@{ Id = $_.Id; Heading = $_.Heading; Text = ($_.Lines -join "`n").TrimEnd() } })
}

# The IDs that Claude answered in Replies_Claude.md: headings "## <id>: ...".
function Get-ReplyIds {
	@(foreach ($line in ((Read-Text 'Replies_Claude.md') -split '\r?\n')) { if ($line -match '^##\s+([RXS]\d+(?:\.\d+)?)\s*:') { $Matches[1] } })
}

function Get-FileHash256 {
	param([string]$Name)
	$path = Join-Path $Folder $Name
	(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Assert-File {
	param([string]$Name, [string]$What)
	if (-not (Read-Text $Name).Trim()) { throw "$What is missing: write $(Join-Path $Folder $Name) first." }
}

# ---- Git ----

function Invoke-Git {
	param([string[]]$Arguments)
	$output = @(& git -C $state.worktree @Arguments 2>&1 | ForEach-Object { "$_" })
	if ($LASTEXITCODE) { throw "git $($Arguments -join ' ') ended with exit code $($LASTEXITCODE): $($output -join ' ')" }
	$output
}

# A snapshot of the working tree, with the files that git does not ignore, as a commit object whose parent is HEAD. A
# copy of the index stages them, so that the index of the user and the files do not change. Returns Commit, Tree, Head.
function New-Snapshot {
	param([string]$Message)
	$index = (Invoke-Git @('rev-parse', '--path-format=absolute', '--git-path', 'index') | Select-Object -Last 1).Trim()
	$temp = Join-Path ([IO.Path]::GetTempPath()) "impl-index-$([guid]::NewGuid().ToString('N'))"
	$saved = @{}
	foreach ($name in 'GIT_INDEX_FILE', 'GIT_AUTHOR_NAME', 'GIT_AUTHOR_EMAIL', 'GIT_COMMITTER_NAME', 'GIT_COMMITTER_EMAIL') { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
	try {
		if (Test-Path -LiteralPath $index -PathType Leaf) { Copy-Item -LiteralPath $index -Destination $temp }
		$env:GIT_INDEX_FILE = $temp
		$null = Invoke-Git @('add', '-A')
		$tree = (Invoke-Git @('write-tree') | Select-Object -Last 1).Trim()
		$head = (Invoke-Git @('rev-parse', '--verify', 'HEAD') | Select-Object -Last 1).Trim()
		# The commit object needs a name; it gets no ref.
		$env:GIT_AUTHOR_NAME = 'Impl'; $env:GIT_AUTHOR_EMAIL = 'impl@localhost'
		$env:GIT_COMMITTER_NAME = 'Impl'; $env:GIT_COMMITTER_EMAIL = 'impl@localhost'
		$commit = (Invoke-Git @('commit-tree', $tree, '-p', $head, '-m', $Message) | Select-Object -Last 1).Trim()
	} finally {
		foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
		Remove-Item -LiteralPath $temp -ErrorAction SilentlyContinue
	}
	[pscustomobject]@{ Commit = $commit; Tree = $tree; Head = $head }
}

# The size of a diff, such as "3 files changed, 40 insertions(+), 2 deletions(-)".
function Get-ShortStat {
	param([string]$From, [string]$To)
	$text = try { (Invoke-Git @('diff', '--shortstat', $From, $To) | Select-Object -Last 1) } catch { '' }
	if ($text) { $text.Trim() } else { 'без изменений' }
}

function Get-Short { param([string]$Sha) if ($Sha) { $Sha.Substring(0, [Math]::Min(10, $Sha.Length)) } }

# The base of the changes for a review pass: the newest merge base of the snapshot with the base branch, as its ref of
# origin, the local branch, or the baseline ref (refs/baseline/<branch>, which pump merges in CargoWise). Thus a merge
# of the base branch into the work, such as by pump, does not bring its changes into the review. A work without a base
# branch (ref HEAD) keeps its base.
function Update-Base {
	param([string]$Commit)
	$ref = [string]$state.base.ref
	if (-not $ref -or $ref -eq 'HEAD') { return }
	$name = $ref -replace '^origin/', ''
	$best = $null
	foreach ($candidate in @($ref, $name, "refs/baseline/$name") | Where-Object { $_ -and $_ -ne 'HEAD' } | Select-Object -Unique) {
		$sha = "$(git -C $state.worktree merge-base $Commit $candidate 2>$null)".Trim()
		if ($LASTEXITCODE -or -not $sha) { continue }
		if (-not $best) { $best = $sha; continue }
		$null = git -C $state.worktree merge-base --is-ancestor $best $sha 2>$null
		if ($LASTEXITCODE -eq 0) { $best = $sha }
	}
	if ($best) { $state.base.commit = $best }
}

# A template with the values of its placeholders, such as {TASK_FILE}. A line with a placeholder without a value is left
# out; an unknown placeholder stays.
function Format-Template {
	param([string]$Template, [hashtable]$Values)
	$lines = foreach ($line in ($Template -split '\r?\n')) {
		$script:missing = $false
		$filled = [regex]::Replace($line, '\{([A-Z_]+)\}', {
			param($match)
			$name = $match.Groups[1].Value
			if (-not $Values.ContainsKey($name)) { return $match.Value }
			if (-not $Values[$name]) { $script:missing = $true; return '' }
			[string]$Values[$name]
		})
		if (-not $script:missing) { $filled }
	}
	$lines -join "`n"
}

# ---- Texts ----

function Get-StepCommand {
	param([string]$Who)
	"pwsh -NoProfile -File '$PSCommandPath' <шаг> -Folder '$Folder' -Agent $Who"
}

function Get-Footer {
	param([string]$Who)
	"`n`nКоманда шагов (``ImplStep`` в тексте выше): ``$(Get-StepCommand $Who)``."
}

function Get-LastPass { if ($state.passes.Count) { $state.passes[-1] } }

function Test-PassComplete {
	param([object]$Pass)
	$Pass -and $Pass.results.Contains('Codex') -and $Pass.results.Contains('Claude')
}

# The focus of a confirming pass: the pass after a clean pass looks from another angle, so that the second clean pass is
# not a copy of the first. Codex reviewed that pass in the same session; the subagent of Claude starts fresh. Returns
# $null for another pass.
function Get-PassFocus {
	param([object]$Pass, [string]$Who)
	$previous = @($state.passes | Where-Object { $_.n -eq $Pass.n - 1 })[0]
	if (-not (Test-PassComplete $previous) -or ($previous.results['Codex'].findings + $previous.results['Claude'].findings) -or @($previous.late | Where-Object { $_ }).Count) { return $null }
	$same = if ($previous.tree -and $previous.tree -eq $Pass.tree) { ', и код с тех пор не менялся' } else { '' }
	$own = if ($Who -eq 'Codex') { ' Не опирайся на свой вывод в том проходе.' } else { '' }
	"Это подтверждающий проход: проход $($previous.n) был чистым$same.$own Не повторяй прошлую проверку, а посмотри с другой стороны: граничные и пустые значения, ошибки и их обработка, проверено ли тестом каждое правило задачи, влияние на код, который вызывает изменённый, и согласованность с соседним кодом. Перечитай изменённые файлы целиком, а не только дифф."
}

function Get-PlanLine {
	if ((Read-Text 'Plan.md').Trim()) { "План: ``$(Join-Path $Folder 'Plan.md')``." } else { 'Плана нет.' }
}

# The text of the implementation for Claude: at the start of the phase and in its status.
function Get-ImplementText {
	$plan = if ((Read-Text 'Plan.md').Trim()) {
		"Реализуй задачу по плану ``$(Join-Path $Folder 'Plan.md')``. Если по ходу план приходится менять, допиши в его конце раздел «Изменения плана»: что и почему."
	} else {
		'Плана нет: сначала продумай подход сам, затем реализуй задачу.'
	}
	@(
		"Фаза: реализация. $plan"
		''
		'1. После каждого законченного логического шага ставь точку: `ImplStep checkpoint -Note "что сделано и что дальше"`. Codex проверяет каждую точку по её диффу: заметка помогает ему понять намерение.'
		"2. Замечания Codex приходят сами, через хук Impl, с заголовком «Impl: замечания Codex». Разбирай каждое: исправь или отклони с доводами, и ответь в ``$(Join-Path $Folder 'Replies_Claude.md')`` заголовком ``## R<n>: принято|отклонено — суть``."
		'3. Собирай затронутые проекты и запускай тесты изменённого поведения.'
		'4. Когда реализация готова и проверена: `ImplStep pass`. Начнётся цикл ревью.'
	) -join "`n"
}

# The next action of an agent, or $null when the agent waits for the other agent.
function Get-Action {
	param([string]$Who)
	$other = if ($Who -eq 'Codex') { 'Claude' } else { 'Codex' }
	$phase = $state.phase
	$submitted = $state.plan.submitted
	$revisions = @($state.plan.revisions)
	$answers = @($state.plan.answers)
	$last = Get-LastPass
	switch ($phase) {
		'plan' {
			if ($submitted.Contains($Who)) { return $null }
			$own = Join-Path $Folder "Plan_$Who.md"
			$code = if ($Who -eq 'Codex') { ' Ничего не меняй в рабочей копии.' } else { ' Код пока не меняй.' }
			return "Фаза: планирование. Напиши свой план реализации задачи в ``$own``: подход, изменения по файлам, тесты, риски и открытые вопросы. Работай самостоятельно: не читай ``Plan_$other.md``, пока шаг не скажет.$code Когда план готов: ``ImplStep plan``."
		}
		'consensus' {
			$revision = if ($revisions.Count) { $revisions[-1] }
			$answer = if ($revision) { @($answers | Where-Object { $_.revision -eq $revision.n }) | Select-Object -Last 1 }
			# Claude changed Plan.md after it gave the revision: Codex waits for the new text.
			$changed = $revision -and -not $answer -and (Read-Text 'Plan.md').Trim() -and (Get-FileHash256 'Plan.md') -ne $revision.hash
			if ($Who -eq 'Claude') {
				if ($changed) { return "``Plan.md`` изменился после того, как ты сдал ревизию $($revision.n). Сдай его снова: ``ImplStep merged``. Codex проверит новый текст." }
				if (-not $revision) {
					return "Оба плана готовы. Прочитай план Codex: ``$(Join-Path $Folder 'Plan_Codex.md')``, и сравни со своим. Сведи их в ``$(Join-Path $Folder 'Plan.md')``: возьми лучшее из обоих, а в разделе «Решения по расхождениям» для каждого расхождения запиши, что выбрано и почему. Не отбрасывай предложения Codex без доводов. Затем: ``ImplStep merged``. Codex проверит ``Plan.md`` и согласится или возразит."
				}
				if ($answer.state -eq 'objected') {
					$rounds = @($answers | Where-Object { $_.state -eq 'objected' }).Count
					$text = "Codex возразил против ревизии $($revision.n) ``Plan.md``: ``$(Join-Path $Folder 'PlanNotes_Codex.md')``, раздел ``## Ревизия $($revision.n)``. Учти возражения или ответь на них по существу в разделе «Решения по расхождениям» ``Plan.md``. Затем: ``ImplStep merged``."
					if ($rounds -ge $objectionLimit) { $text += " Это уже $rounds-й круг возражений: если вопросы остались, реши их сам, запиши в раздел «Разногласия» ``Plan.md`` и сдай план шагом ``ImplStep merged -Final``. Тогда реализация начнётся без согласия Codex." }
					return $text
				}
				return $null
			}
			if ($revision -and -not $answer -and -not $changed) {
				return "Claude свёл планы в ``$(Join-Path $Folder 'Plan.md')`` (ревизия $($revision.n)). Прочитай план Claude ``Plan_Claude.md``, если ещё не читал, и ``Plan.md``. Проверь, что ``Plan.md`` решает задачу, берёт сильные стороны обоих планов и обосновывает решения по расхождениям. Если согласен: ``ImplStep agree``. Если нет: допиши в ``$(Join-Path $Folder 'PlanNotes_Codex.md')`` раздел ``## Ревизия $($revision.n)`` с возражениями по существу и выполни ``ImplStep object``. Не возражай из-за вкуса."
			}
			return $null
		}
		'implement' {
			if ($Who -eq 'Claude') { return Get-ImplementText }
			$checkpoints = @($state.checkpoints)
			$latest = $checkpoints[-1]
			if ($latest.n -le $state.reviewed) { return $null }
			$from = @($checkpoints | Where-Object { $_.n -eq $state.reviewed })[0]
			$notes = @($checkpoints | Where-Object { $_.n -gt $state.reviewed } | ForEach-Object { "  - точка $($_.n): $(if ($_.note) { $_.note } else { 'без заметки' })" }) -join "`n"
			$range = if ($latest.n - $state.reviewed -gt 1) { "точки $($state.reviewed + 1)–$($latest.n)" } else { "точку $($latest.n)" }
			$next = 1 + [int](@(Read-Entries 'Remarks_Codex.md' 'R\d+' | ForEach-Object { [int]$_.Id.Substring(1) }) + 0 | Measure-Object -Maximum).Maximum
			return @(
				"Claude поставил $range. Заметки Claude:"
				$notes
				"Изменения: ``git -C '$($state.worktree)' diff $($from.commit) $($latest.commit)`` ($(Get-ShortStat $from.commit $latest.commit))."
				''
				"Задача: ``$(Join-Path $Folder 'Task.md')``. $(Get-PlanLine) Проверь изменения: ошибки, отход от плана и задачи, риски, нарушения knowledge. Мелочи и стиль оставь на ревью. Каждое важное замечание допиши в ``$(Join-Path $Folder 'Remarks_Codex.md')`` заголовком ``## R<номер> [блокер|важно] <файл>:<строка> — суть`` (номера по порядку, следующий R$next), ниже — объяснение и что сделать. Ответы Claude — в ``$Folder\Replies_Claude.md``: если не согласен с отклонением, напиши новое замечание со ссылкой на прежнее. Затем: ``ImplStep reviewed -Checkpoint $($latest.n)``. Без замечаний тоже выполни этот шаг."
			) -join "`n"
		}
		'review' {
			$k = $last.n
			$snapshot = "``$($last.commit)``"
			if (-not (Test-PassComplete $last)) {
				if ($last.results.Contains($Who)) { return $null }
				if ($Who -eq 'Claude') {
					return "Проход ревью $k, снимок $snapshot. Поручи проход субагенту со свежим контекстом (инструмент Agent, тип general-purpose): дай ему как задание весь текст файла ``$(Join-Path $Folder "Review\Pass$($k)_Prompt.md")``. Ничего к заданию не добавляй и не подсказывай находки. Субагент пишет итог в ``$(Join-Path $Folder "Review\Pass$($k)_Claude.md")``: не правь этот файл. Затем: ``ImplStep result``. Пока проход идёт, код не меняй."
				}
				return @(
					"Проход ревью $k, снимок Claude $snapshot. Проверь все изменения: ``git -C '$($state.worktree)' diff $($state.base.commit) $($last.commit)`` ($(Get-ShortStat $state.base.commit $last.commit))."
					"Сверь их с задачей ``$(Join-Path $Folder 'Task.md')``. $(Get-PlanLine) Учти прошлые находки и ответы Claude в ``$Folder\Replies_Claude.md``: не повторяй отклонённое без новых доводов."
					Get-PassFocus $last 'Codex'
					"Запиши итог в ``$(Join-Path $Folder "Review\Pass$($k)_Codex.md")``: каждая находка — заголовок ``## X$k.<n> [блокер|важно|мелочь] <файл>:<строка> — суть``, ниже объяснение и как исправить. Без находок — строка «Находок нет.». В конце — раздел ``## Проверено``: что ты проверил (файлы, правила задачи, случаи). Находка — то, что надо исправить, а не вкус. Затем: ``ImplStep result``."
				) | Where-Object { $_ } | Join-String -Separator "`n"
			}
			if ($Who -eq 'Codex') { return $null }
			$codex = $last.results['Codex'].findings
			$claude = $last.results['Claude'].findings
			$late = @($last.late | Where-Object { $_ })
			if ($codex + $claude -or $late.Count) {
				$parts = @(
					if ($codex + $claude) { "Находки прохода $($k): Codex — $codex (``$(Join-Path $Folder "Review\Pass$($k)_Codex.md")``), субагент — $claude (``$(Join-Path $Folder "Review\Pass$($k)_Claude.md")``). Разбери каждую: исправь или отклони с доводами. Ответь на каждую в ``$Folder\Replies_Claude.md`` заголовком ``## <ID>: исправлено|отклонено — суть``." }
					if ($late.Count) { "Во время прохода $k Codex опубликовал замечания $($late -join ', ') (``$(Join-Path $Folder 'Remarks_Codex.md')``): исправь принятые, а на остальные ответь в ``$Folder\Replies_Claude.md``, если ещё не ответил. Поэтому проход не чистый." }
					"После исправлений проверь сборку и тесты, поставь точку (``ImplStep checkpoint``) и начни следующий проход: ``ImplStep pass``. Если находки противоречат друг другу или задаче, спроси меня."
				)
				return $parts -join ' '
			}
			return "Проход $k чистый: находок нет ($($state.cleanInRow) подряд). Нужно $cleanTarget чистых прохода подряд: ``ImplStep pass``."
		}
		'done' {
			if ($Who -eq 'Codex') { return "Работа закончена: $cleanTarget чистых прохода ревью подряд. Заверши цикл ожидания и больше не вызывай шаги." }
			return "$cleanTarget чистых прохода ревью подряд: работа готова. Покажи мне итог: что сделано, какие замечания и находки были и как они решены, что проверено сборкой и тестами. Предложи сообщение коммита, push и создание или обновление PR. Ничего из этого не делай без моего подтверждения."
		}
		'stopped' {
			if ($Who -eq 'Codex') { return "Цикл ревью остановлен после $($state.passes.Count) проходов. Жди моих указаний и больше не вызывай шаги." }
			return "Проходов ревью уже $($state.passes.Count), а $cleanTarget чистых подряд нет. Остановись: покажи мне открытые находки и спроси, что делать дальше."
		}
	}
	$null
}

function Write-Action {
	param([string]$Text)
	[Console]::Out.WriteLine($Text + (Get-Footer $Agent))
}

function Get-Status {
	$parts = @("Фаза: $($state.phase).")
	if ($state.checkpoints.Count) { $parts += "Точек: $($state.checkpoints.Count - 1), Codex проверил до $($state.reviewed)." }
	if ($state.passes.Count) { $parts += "Проходов ревью: $($state.passes.Count), чистых подряд: $($state.cleanInRow)." }
	$parts -join ' '
}

# ---- Steps ----

function Assert-Phase {
	param([string[]]$Phases, [string]$What)
	if ($state.phase -notin $Phases) {
		$action = Get-Action $Agent
		throw "$What is not possible now: the phase is $($state.phase). $(if ($action) { "The next action: $action" } else { 'Wait for the other agent: ImplStep wait.' })"
	}
}

function Add-Checkpoint {
	param([string]$Text)
	$snapshot = New-Snapshot "Impl checkpoint: $Text"
	$latest = @($state.checkpoints)[-1]
	if ($latest -and $latest.tree -eq $snapshot.Tree) { return $null }
	$entry = [ordered]@{ n = $(if ($latest) { $latest.n + 1 } else { 0 }); commit = $snapshot.Commit; tree = $snapshot.Tree; head = $snapshot.Head; at = (Get-Now); note = $Text }
	$state.checkpoints = @(@($state.checkpoints) + $entry)
	$entry
}

if ($Step -eq 'wait') {
	$watch = [Diagnostics.Stopwatch]::StartNew()
	while ($true) {
		$state = Read-State
		$action = Get-Action $Agent
		if ($action) { Write-Action $action; exit 0 }
		if ($watch.Elapsed.TotalSeconds -ge [Math]::Max(1, $Seconds)) { break }
		Start-Sleep -Seconds 2
	}
	[Console]::Out.WriteLine("Новых событий нет ($(Get-Status)). Снова: ``ImplStep wait``.")
	exit 0
}

$text = $null
Use-Lock {
	$script:state = Read-State
	switch ($Step) {
		'status' {
			$action = Get-Action $Agent
			$script:text = "$(Get-Status)`n`n$(if ($action) { $action } else { 'Жди напарника: `ImplStep wait`.' })"
		}
		'begin' {
			if (-not @($state.checkpoints).Count) {
				$entry = Add-Checkpoint 'начало работы'
				$state.reviewed = 0
				Save-State $state
			}
			$script:text = "Checkpoint 0: $(@($state.checkpoints)[0].commit)"
		}
		'plan' {
			Assert-Phase 'plan' 'The plan step'
			Assert-File "Plan_$Agent.md" 'Your plan'
			if (-not $state.plan.submitted.Contains($Agent)) { $state.plan.submitted[$Agent] = Get-Now }
			$other = if ($Agent -eq 'Codex') { 'Claude' } else { 'Codex' }
			if ($state.plan.submitted.Contains($other)) { $state.phase = 'consensus' }
			Save-State $state
			$action = Get-Action $Agent
			$script:text = if ($action) { $action } elseif ($state.phase -eq 'plan') { "План сдан. Жди план $($other): ``ImplStep wait``." } else { "Оба плана готовы. Прочитай план Claude: ``$(Join-Path $Folder 'Plan_Claude.md')``. Claude сводит планы в ``Plan.md``, и шаг даст его тебе на проверку: ``ImplStep wait``." }
		}
		'merged' {
			if ($Agent -ne 'Claude') { throw 'Claude merges the plans: Codex agrees with Plan.md (agree) or objects (object).' }
			Assert-Phase 'consensus' 'The merged step'
			Assert-File 'Plan.md' 'The merged plan'
			$revisions = @($state.plan.revisions)
			$rounds = @($state.plan.answers | Where-Object { $_.state -eq 'objected' }).Count
			$hash = Get-FileHash256 'Plan.md'
			if ($revisions.Count -and -not @($state.plan.answers | Where-Object { $_.revision -eq $revisions[-1].n }).Count) {
				if ($revisions[-1].hash -eq $hash) { throw "Codex has not answered revision $($revisions[-1].n) yet: ImplStep wait." }
				# Plan.md changed before Codex answered: the revision gets the new text.
				$revisions[-1].hash = $hash
				$revisions[-1].at = Get-Now
				$state.plan.revisions = $revisions
				Save-State $state
				$script:text = "Ревизия $($revisions[-1].n) ``Plan.md`` обновлена и передана Codex. Жди его ответа: ``ImplStep wait``."
				return
			}
			if ($Final -and $rounds -lt $objectionLimit) { throw "-Final ends the consensus without Codex only after $objectionLimit rounds of objections; there were $rounds." }
			$n = $revisions.Count + 1
			$state.plan.revisions = @($revisions + [ordered]@{ n = $n; hash = $hash; at = (Get-Now); final = [bool]$Final })
			if ($Final) { $state.phase = 'implement' }
			Save-State $state
			$script:text = if ($Final) { Get-ImplementText } else { "Ревизия $n ``Plan.md`` передана Codex. Жди его ответа: ``ImplStep wait``." }
		}
		{ $_ -in 'agree', 'object' } {
			if ($Agent -ne 'Codex') { throw 'Codex agrees with Plan.md or objects; Claude merges the plans (merged).' }
			Assert-Phase 'consensus' "The $Step step"
			$revision = @($state.plan.revisions)[-1]
			if (-not $revision) { throw 'Claude has not merged the plans into Plan.md yet: ImplStep wait.' }
			if (@($state.plan.answers | Where-Object { $_.revision -eq $revision.n }).Count) { throw "You answered revision $($revision.n) already: ImplStep wait." }
			if ((Get-FileHash256 'Plan.md') -ne $revision.hash) { throw "Plan.md changed after revision $($revision.n): wait for the next revision (ImplStep wait)." }
			if ($Step -eq 'object' -and -not ((Read-Text 'PlanNotes_Codex.md') -match "(?m)^##\s+Ревизия\s+$($revision.n)\b")) { throw "Write your objections into $(Join-Path $Folder 'PlanNotes_Codex.md') under the heading ""## Ревизия $($revision.n)"" first." }
			$state.plan.answers = @(@($state.plan.answers) + [ordered]@{ revision = $revision.n; state = $(if ($Step -eq 'agree') { 'agreed' } else { 'objected' }); at = (Get-Now) })
			if ($Step -eq 'agree') { $state.phase = 'implement' }
			Save-State $state
			$script:text = if ($Step -eq 'agree') { 'План согласован, Claude начинает реализацию. Жди его точек: `ImplStep wait`.' } else { "Возражения к ревизии $($revision.n) переданы Claude. Жди новую ревизию: ``ImplStep wait``." }
		}
		'checkpoint' {
			if ($Agent -ne 'Claude') { throw 'Claude sets the checkpoints: Codex reviews them (ImplStep wait).' }
			Assert-Phase 'implement', 'review' 'A checkpoint'
			$pass = Get-LastPass
			if ($state.phase -eq 'review' -and -not (Test-PassComplete $pass)) { throw "Review pass $($pass.n) runs: do not change the code until it ends (ImplStep wait)." }
			$entry = Add-Checkpoint $(if ($Note) { $Note.Trim() } else { '' })
			if (-not $entry) {
				$script:text = "Изменений после точки $(@($state.checkpoints)[-1].n) нет: новая точка не нужна."
			} else {
				# In the review phase, the next pass reviews the fixes.
				if ($state.phase -eq 'review') { $state.reviewed = $entry.n }
				Save-State $state
				$previous = @($state.checkpoints)[-2]
				$who = if ($state.phase -eq 'implement') { ' Codex её проверит, его замечания придут сами.' } else { '' }
				$script:text = "Точка $($entry.n) сохранена (``$(Get-Short $entry.commit)``, $(Get-ShortStat $previous.commit $entry.commit)).$who"
			}
		}
		'reviewed' {
			if ($Agent -ne 'Codex') { throw 'Codex reviews the checkpoints.' }
			# Claude can start a pass while Codex reviews a checkpoint: the remarks of that checkpoint still go to Claude.
			Assert-Phase 'implement', 'review' 'The reviewed step'
			$latest = @($state.checkpoints)[-1]
			$n = if ($Checkpoint -ge 0) { $Checkpoint } else { $latest.n }
			if ($state.phase -eq 'implement' -and ($n -gt $latest.n -or $n -lt $state.reviewed)) { throw "Give -Checkpoint from $($state.reviewed) to $($latest.n)." }
			$remarks = @(Read-Entries 'Remarks_Codex.md' 'R\d+')
			# A remark in another form would never reach Claude: the step refuses such a file.
			$stray = @(((Read-Text 'Remarks_Codex.md') -split '\r?\n') | Where-Object { $_ -match '^\s*(#{1,6}\s*\**|\*\*)R\d+' -and $_ -notmatch '^##\s+R\d+(?![\w.])' })
			if ($stray.Count) { throw "$(Join-Path $Folder 'Remarks_Codex.md') has remarks that are not headings ""## R<n> ..."": $($stray[0].Trim()). Fix your file, then call the step again." }
			$duplicates = @($remarks | Group-Object Id | Where-Object Count -GT 1 | ForEach-Object Name)
			if ($duplicates.Count) { throw "Remarks_Codex.md has the remark $($duplicates -join ', ') twice: give each remark its own number." }
			$known = @($state.published)
			$new = @($remarks | Where-Object { $_.Id -notin $known })
			$state.published = @($known + @($new | ForEach-Object Id))
			$newText = "Новых замечаний: $($new.Count)$(if ($new.Count) { " ($(@($new | ForEach-Object Id) -join ', ')): Claude получит их сам" })."
			if ($state.phase -eq 'implement') {
				$state.reviewed = $n
				$script:text = "Точка $n проверена. $newText Жди следующую точку: ``ImplStep wait``."
			} else {
				$script:text = "$newText Claude уже начал проход ревью: ``ImplStep wait``."
			}
			Save-State $state
		}
		'pass' {
			if ($Agent -ne 'Claude') { throw 'Claude starts a review pass.' }
			Assert-Phase 'implement', 'review' 'A review pass'
			$last = Get-LastPass
			if ($state.phase -eq 'review' -and -not (Test-PassComplete $last)) { throw "Review pass $($last.n) runs still: ImplStep wait." }
			$replies = @(Get-ReplyIds)
			$open = @($state.published | Where-Object { $_ -notin $replies })
			if ($last) {
				$open += @(Read-Entries "Review\Pass$($last.n)_Codex.md" "X$($last.n)\.\d+" | ForEach-Object Id | Where-Object { $_ -notin $replies })
				$open += @(Read-Entries "Review\Pass$($last.n)_Claude.md" "S$($last.n)\.\d+" | ForEach-Object Id | Where-Object { $_ -notin $replies })
			}
			if ($open.Count) { throw "Answer these remarks and findings in $(Join-Path $Folder 'Replies_Claude.md') first (## <id>: <decision> — <text>): $($open -join ', ')." }
			$entry = Add-Checkpoint 'перед проходом ревью'
			$current = @($state.checkpoints)[-1]
			Update-Base $current.commit
			$state.reviewed = $current.n
			$k = @($state.passes).Count + 1
			# The remarks of Codex at the start: a remark that comes during the pass needs a fix after it.
			$pass = [ordered]@{ n = $k; commit = $current.commit; tree = $current.tree; at = (Get-Now); published = @($state.published | Where-Object { $_ }); results = [ordered]@{} }
			$state.passes = @(@($state.passes) + $pass)
			$state.phase = 'review'
			# The task of the subagent: Prompts\Impl review.md with the values of the pass.
			$template = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $PSScriptRoot) 'Prompts\Impl review.md'))
			$values = @{
				K = "$k"
				WORKTREE = $state.worktree
				BRANCH = $state.branch
				DIFF = "git -C '$($state.worktree)' diff $($state.base.commit) $($current.commit)"
				SHORTSTAT = Get-ShortStat $state.base.commit $current.commit
				TASK_FILE = Join-Path $Folder 'Task.md'
				PLAN_FILE = $(if ((Read-Text 'Plan.md').Trim()) { Join-Path $Folder 'Plan.md' })
				REPLIES_FILE = $(if ((Read-Text 'Replies_Claude.md').Trim()) { Join-Path $Folder 'Replies_Claude.md' })
				OUT_FILE = Join-Path $Folder "Review\Pass$($k)_Claude.md"
				FOCUS = Get-PassFocus $pass 'Claude'
			}
			$null = New-Item -ItemType Directory -Force (Join-Path $Folder 'Review')
			[IO.File]::WriteAllText((Join-Path $Folder "Review\Pass$($k)_Prompt.md"), (Format-Template $template $values), $utf8)
			Save-State $state
			$script:text = Get-Action 'Claude'
		}
		'result' {
			Assert-Phase 'review' 'The result step'
			$last = Get-LastPass
			if (Test-PassComplete $last) { throw "Review pass $($last.n) has both results already." }
			if ($last.results.Contains($Agent)) { throw "You gave the result of review pass $($last.n) already: ImplStep wait." }
			$name = "Review\Pass$($last.n)_$Agent.md"
			Assert-File $name 'The result of the pass'
			if ((Read-Text $name) -notmatch '(?m)^##\s+Проверено') {
				$fix = if ($Agent -eq 'Codex') { 'Add it at the end of your file.' } else { 'Give the subagent its task again: do not edit its file.' }
				throw "$(Join-Path $Folder $name) has no section ""## Проверено"" with what the review checked. $fix"
			}
			$prefix = if ($Agent -eq 'Codex') { 'X' } else { 'S' }
			$findings = @(Read-Entries $name "$prefix$($last.n)\.\d+").Count
			# A finding in another form would count as none, and a result cannot change: the step refuses such a file.
			$redo = if ($Agent -eq 'Codex') { 'Fix your file.' } else { 'Give the subagent its task again: do not edit its file.' }
			# A heading or a bold start of a line with an ID is a finding; a list item can name an earlier finding.
			$stray = @(((Read-Text $name) -split '\r?\n') | Where-Object { $_ -match "^\s*(#{1,6}\s*\**|\*\*)$prefix\d+\.\d+" -and $_ -notmatch "^##\s+$prefix$($last.n)\.\d+(?![\w.])" })
			if ($stray.Count) { throw "$(Join-Path $Folder $name) has findings that are not headings ""## $prefix$($last.n).<n> ..."": $($stray[0].Trim()). $redo" }
			if (-not $findings -and (Read-Text $name) -notmatch 'Находок нет') { throw "$(Join-Path $Folder $name) has no finding ""## $prefix$($last.n).<n> ..."" and no line «Находок нет.». $redo" }
			$last.results[$Agent] = [ordered]@{ findings = $findings; at = (Get-Now) }
			if (Test-PassComplete $last) {
				# The remarks that Codex published during the pass: the code that the pass reviewed lacks their fixes.
				$late = if ($null -ne $last.published) { @($state.published | Where-Object { $_ -and $_ -notin @($last.published) }) } else { @() }
				$last.late = $late
				$clean = -not ($last.results['Codex'].findings + $last.results['Claude'].findings) -and -not $late.Count
				$state.cleanInRow = if ($clean) { [int]$state.cleanInRow + 1 } else { 0 }
				if ($state.cleanInRow -ge $cleanTarget) {
					$state.phase = 'done'
					$state.finishedAt = Get-Now
				} elseif ($last.n -ge $passLimit) {
					$state.phase = 'stopped'
				}
			}
			Save-State $state
			$action = Get-Action $Agent
			$script:text = if ($action) { $action } else { "Итог прохода $($last.n) записан: находок $findings. Жди напарника: ``ImplStep wait``." }
		}
	}
}
if ($Step -eq 'begin') { [Console]::Out.WriteLine($text) } else { Write-Action $text }
exit 0
