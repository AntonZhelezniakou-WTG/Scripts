# The steps of an investigation of Investigate, which the two agents of its tab call: both investigate, Codex leads and
# writes the report, and Claude checks it. The script keeps the state in investigation.json in the folder of the
# investigation, lets each phase start only when its conditions hold, and writes the next action of the calling agent on
# standard output. Thus the agents do not need to keep the order of the work in their memory: `status` tells it again,
# also after a compaction of the context or in a resumed session.
#
#   InvestigateStep <step> -Folder <folder of the investigation> -Agent <Codex|Claude> [options]
#
# The phases, in order:
#   scope        Codex writes Scope.md: the goal, the questions, the part of the statement of this workflow, the sources.
#                Then `scoped`. Claude agrees (`agree`) or writes objections into ScopeNotes_Claude.md (`object`). After
#                two rounds of objections, Codex can end it with `scoped -Final`.
#   investigate  Each agent investigates alone and writes Findings_<agent>.md, without the findings of the other. Then
#                `found`.
#   challenge    Each agent checks the findings of the other and writes Challenge_<agent>.md. Then `challenged`.
#   report       Codex writes the report Investigation.md, its short form Brief.md, and the drafts of the questions to
#                colleagues in Questions.md when they are necessary. Then `reported`. Claude agrees or writes objections
#                into ReportNotes_Claude.md. After three rounds of objections, Codex can end it with `reported -Final`.
#   done         Codex shows the result to the user and publishes it after the user agrees (InvestigateJob publish),
#                which sets the phase published. A change of the report that the user asks for (`reported` in done or
#                published) needs no check of Claude.
# Codex has no browser: it writes a request into Requests_Codex.md (`## B<n> ...`) and calls `request`. Common\
# InvestigateHook.ps1 gives the request to Claude, Claude answers in Answers_Claude.md (`## B<n>: ...`), and the next
# `wait` or `status` of Codex gives the answer.
#
# Steps: status, wait (blocks for at most -Seconds until the agent has an action), scoped [-Final], agree, object, found,
# challenged, reported [-Final], request. Each step can have -Note for Journal.md.
# The first step of an agent writes .seen-<agent> into the folder: Investigate continues the Codex session only after it.
# Investigate reads the status for the first message with -Preview, which writes nothing.
# The script does not load Common\common.ps1: Codex calls `wait` often.
# Exit codes: 0 with the next action, 1 when the step is not possible now (standard error tells why and what to do).
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0)]
	[string]$Step,
	[string]$Folder,
	[string]$Agent,
	[string]$Note,
	[int]$Seconds = 50,
	[switch]$Final,
	[switch]$Preview
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
$PSNativeCommandUseErrorActionPreference = $false
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

$utf8 = [Text.UTF8Encoding]::new($false)
# A backtick for the texts in which a string in a subexpression of another string has one.
$tick = [char]96
$steps = 'status', 'wait', 'scoped', 'agree', 'object', 'found', 'challenged', 'reported', 'request'
# The rounds of objections after which Codex can end the agreement alone: on the scope and on the report.
$scopeObjectionLimit = 2
$reportObjectionLimit = 3
# The lines of Brief.md at most: it goes into the description of the work item.
$briefLineLimit = 10

trap {
	[Console]::Error.WriteLine("InvestigateStep: $($_.Exception.Message)")
	exit 1
}

if ($Step -notin $steps) { throw "Give a step: $($steps -join ', ')." }
if (-not $Folder) { throw 'Give -Folder: the folder of the investigation.' }
$Folder = [IO.Path]::GetFullPath($Folder)
$stateFile = Join-Path $Folder 'investigation.json'
if (-not (Test-Path -LiteralPath $stateFile -PathType Leaf)) { throw "$Folder is not the folder of an investigation: it has no investigation.json." }
if ($Agent -notin 'Codex', 'Claude') { throw 'Give -Agent Codex or -Agent Claude.' }
$Agent = if ($Agent -eq 'Codex') { 'Codex' } else { 'Claude' }
$other = if ($Agent -eq 'Codex') { 'Claude' } else { 'Codex' }
if (-not $Preview) {
	$seen = Join-Path $Folder ".seen-$Agent"
	if (-not (Test-Path -LiteralPath $seen)) { try { [IO.File]::WriteAllText($seen, [datetime]::UtcNow.ToString('o')) } catch { } }
}

# ---- State ----

function Get-Now { [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture) }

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

function Save-State {
	param([System.Collections.IDictionary]$State)
	$temp = "$stateFile.$PID.tmp"
	[IO.File]::WriteAllText($temp, (ConvertTo-Json -InputObject $State -Depth 10), $utf8)
	Move-Item -LiteralPath $temp -Destination $stateFile -Force
}

# The lock of the investigation (Use-InvestigationLock of Common\Investigations.ps1 takes the same file).
function Use-Lock {
	param([scriptblock]$Body)
	$path = Join-Path $Folder 'investigation.lock'
	$watch = [Diagnostics.Stopwatch]::StartNew()
	$stream = $null
	while (-not $stream) {
		try {
			$stream = [IO.File]::Open($path, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
		} catch [System.IO.IOException] {
			if ($watch.Elapsed.TotalSeconds -gt 20) { throw 'Another step holds investigation.lock for 20 seconds: call the step again.' }
			Start-Sleep -Milliseconds 100
		}
	}
	try { & $Body } finally { $stream.Dispose() }
}

# The parts of the state that a state of an earlier step can lack.
function Initialize-State {
	foreach ($name in 'scopeReview', 'reportReview') {
		if (-not $state[$name]) { $state[$name] = [ordered]@{ revisions = @(); answers = @() } }
	}
	foreach ($name in 'findings', 'challenge') { if (-not $state[$name]) { $state[$name] = [ordered]@{ submitted = [ordered]@{} } } }
	if (-not $state.requests) { $state.requests = [ordered]@{ published = @(); delivered = @(); answered = @() } }
	foreach ($name in 'published', 'delivered', 'answered') { if ($null -eq $state.requests[$name]) { $state.requests[$name] = @() } }
}

# ---- Files of the agents ----

function Get-Path { param([string]$Name) Join-Path $Folder $Name }

function Read-Text {
	param([string]$Name)
	$path = Get-Path $Name
	if (Test-Path -LiteralPath $path -PathType Leaf) { [IO.File]::ReadAllText($path) } else { '' }
}

# The entries of a file of the agents: the parts that start with a heading "## <id>". Returns Id, Heading, and Text.
function Read-Entries {
	param([string]$Name, [string]$IdPattern)
	$entries = [System.Collections.Generic.List[object]]::new()
	$current = $null
	foreach ($line in ((Read-Text $Name) -split '\r?\n')) {
		if ($line -match "^##\s+($IdPattern)(?![\w.])") {
			$current = [pscustomobject]@{ Id = $Matches[1]; Lines = [System.Collections.Generic.List[string]]@($line) }
			$entries.Add($current)
		} elseif ($line -match '^##\s') {
			$current = $null
		} elseif ($current) {
			$current.Lines.Add($line)
		}
	}
	@($entries | ForEach-Object { [pscustomobject]@{ Id = $_.Id; Text = ($_.Lines -join "`n").TrimEnd() } })
}

function Get-TextHash {
	param([string[]]$Names)
	$text = (@($Names | ForEach-Object { "$_`n$(Read-Text $_)" }) -join "`n")
	[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($utf8.GetBytes($text))).ToLowerInvariant()
}

function Assert-File {
	param([string]$Name, [string]$What)
	if (-not (Read-Text $Name).Trim()) { throw "$What is missing: write $(Get-Path $Name) first." }
}

# A file whose entries must be headings "## <prefix><n> ...", or that has the line of no entries: an entry in another
# form would never count.
function Assert-Entries {
	param([string]$Name, [string]$Prefix, [string]$Empty)
	Assert-File $Name "The file $Name"
	$stray = @(((Read-Text $Name) -split '\r?\n') | Where-Object { $_ -match "^\s*(#{1,6}\s*\**|\*\*)$Prefix\d+" -and $_ -notmatch "^##\s+$Prefix\d+(?![\w.])" })
	if ($stray.Count) { throw "$(Get-Path $Name) has entries that are not headings ""## $Prefix<n> ..."": $($stray[0].Trim()). Fix the file, then call the step again." }
	$entries = @(Read-Entries $Name "$Prefix\d+")
	$duplicates = @($entries | Group-Object Id | Where-Object Count -GT 1 | ForEach-Object Name)
	if ($duplicates.Count) { throw "$Name has the entry $($duplicates -join ', ') twice: give each entry its own number." }
	if (-not $entries.Count -and -not $Empty) { throw "$(Get-Path $Name) has no entry ""## $Prefix<n> ..."": write one first." }
	if (-not $entries.Count -and (Read-Text $Name) -notmatch [regex]::Escape($Empty)) { throw "$(Get-Path $Name) has no entry ""## $Prefix<n> ..."" and no line «$Empty»." }
	$entries.Count
}

function Get-Round { if ($state.round) { [int]$state.round } else { 1 } }

function Add-JournalEntry {
	param([string]$Title, [string]$Text)
	$time = [datetime]::UtcNow.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture)
	[IO.File]::AppendAllText((Get-Path 'Journal.md'), "## $time UTC — раунд $(Get-Round), $Title`n`n$($Text.Trim())`n`n", $utf8)
}

# The outcome of the report: Answered, Questions, or Blocked; $null without a valid line "Outcome:".
function Get-Outcome {
	if ((Read-Text 'Investigation.md') -match '(?im)^\s*\**Outcome:?\**:?\s*\**\s*(Answered|Questions|Blocked)\b') { (Get-Culture).TextInfo.ToTitleCase($Matches[1].ToLowerInvariant()) }
}

# Checks the files of the report: Investigation.md with its heading and its outcome, Brief.md, and Questions.md for the
# outcome Questions. Returns the outcome.
function Assert-Report {
	Assert-File 'Investigation.md' 'The report'
	$first = @(((Read-Text 'Investigation.md') -split '\r?\n') | Where-Object { $_.Trim() })[0]
	if ($first -notmatch '^#\s+\S') { throw "$(Get-Path 'Investigation.md') must start with the heading ""# $($state.reportTitle)""." }
	$outcome = Get-Outcome
	if (-not $outcome) { throw "$(Get-Path 'Investigation.md') has no line ""Outcome: Answered"", ""Outcome: Questions"", or ""Outcome: Blocked"" below its heading." }
	Assert-File 'Brief.md' 'The brief of the report'
	$lines = @(((Read-Text 'Brief.md') -split '\r?\n') | Where-Object { $_.Trim() })
	if ($lines.Count -gt $briefLineLimit) { throw "$(Get-Path 'Brief.md') has $($lines.Count) lines: it goes into the description of the work item, so give $briefLineLimit lines at most (3 to 6 is best)." }
	if ($outcome -eq 'Questions' -and -not @(Read-Entries 'Questions.md' 'Q\d+').Count) { throw "The outcome is Questions: write the drafts into $(Get-Path 'Questions.md') as headings ""## Q<n> <who> — <topic>"" with the text of the message below." }
	$outcome
}

# The report files whose hash a revision keeps.
$reportFiles = 'Investigation.md', 'Brief.md', 'Questions.md'

# ---- Texts ----

function Get-StepCommand {
	param([string]$Who)
	"pwsh -NoProfile -File '$PSCommandPath' <шаг> -Folder '$Folder' -Agent $Who"
}

function Get-JobCommand {
	param([string]$Name, [string]$Options)
	"pwsh -NoProfile -File '$(Join-Path $PSScriptRoot 'InvestigateJob.ps1')' $Name -Folder '$Folder'$(if ($Options) { " $Options" })"
}

function Get-Footer {
	param([string]$Who)
	"`n`nКоманда шагов (``InvestigateStep`` в тексте выше): ``$(Get-StepCommand $Who)``."
}

# The part of the statement that this investigation covers.
function Get-CoverageText {
	if ($state.coverage -ne 'workflow') { return 'Расследование охватывает всю задачу: в ней один workflow с реализацией.' }
	$others = @($state.codingWorkflows | Where-Object { $_ -and $_.key -ne $state.workflow.key } | ForEach-Object { "«$($_.title)»" })
	"Расследование только для workflow «$($state.workflow.title)». У задачи есть и другие workflow с реализацией: $($others -join ', '). Части постановки, которые относятся к ним, не расследуй: в Scope.md отметь их как чужие."
}

function Get-RepositoriesText {
	$entries = @($state.repositories | Where-Object { $_ })
	$prepared = if ($entries.Count) { " Уже подготовлены: $(@($entries | ForEach-Object { "$($_.repository) (``$($_.path)``, ref $($_.ref))" }) -join ', ')." } else { '' }
	"Если для ответа нужен код, подготовь репозиторий: ``$(Get-JobCommand 'repo' '-Name <имя или owner/имя>')``. Шаг клонирует его, если клона нет, делает fetch и обновляет основную копию; клон может идти минуты, дай команде время до 15 минут. Если шаг велит спросить меня, спроси и дождись ответа.$prepared Код в клонах только читай: ничего в них не меняй, не переключай ветки и не делай git-команды, которые меняют клон."
}

function Get-ScopeText {
	@(
		"Фаза: границы. Прочитай постановку ``$(Get-Path 'Task.md')`` и контекст задачи. Напиши ``$(Get-Path 'Scope.md')``: коротко, это рабочий документ для нас двоих."
		'- Цель: найти причину проблемы из описания или собрать данные перед реализацией, и что именно.'
		'- Вопросы, на которые отвечает расследование.'
		"- $(Get-CoverageText)"
		'- Источники: репозитории, индексы Elastic, документы, люди. Что не входит.'
		Get-RepositoriesText
		"Затем: ``InvestigateStep scoped``. Claude проверит границы."
	) -join "`n"
}

function Get-InvestigateText {
	param([string]$Who)
	$browser = if ($Who -eq 'Claude') {
		'браузер (Claude in Chrome): Kibana, Crikey, SharePoint, Teams'
	} else {
		"браузера у тебя нет. Если он нужен, опиши запрос в ``$(Get-Path 'Requests_Codex.md')`` заголовком ``## B<n> — что открыть и что найти`` и выполни ``InvestigateStep request``. Claude выполнит запрос, а ответ придёт в выводе ``InvestigateStep wait`` или ``status``. Пока ждёшь, продолжай расследование"
	}
	@(
		"Фаза: расследование, по границам ``$(Get-Path 'Scope.md')``. Работай самостоятельно: не читай ``Findings_$other.md``, пока шаг не скажет."
		"1. Источники: код в подготовленных репозиториях, Elastic и Kibana (MCP ``mcp-elastic``), ediProd, GitHub, Teams через WorkIQ; $browser. Читай без спроса. Ничего не меняй и не отправляй."
		"2. $(Get-RepositoriesText)"
		"3. Находки пиши в ``$(Get-Path "Findings_$Who.md")``: ``## F<n> [высокая|средняя|низкая] утверждение``, ниже доказательство — файл и строка на коммите, запрос и его результат, ссылка. Предположение без доказательства — уверенность низкая. Без находок — строка «Находок нет.» и почему."
		"4. Запросы, выгрузки и пробные скрипты сохраняй в ``$(Get-Path 'Artifacts')``. Имя файла — понятное и начинается с номера задачи: такие файлы могут уйти в eDocs. Не клади туда данные клиентов, пароли и токены: только запрос и короткую выдержку."
		'5. Вопрос, на который ответят только коллеги, запиши в находку как открытый: кому и о чём.'
		"Когда готово: ``InvestigateStep found -Note ""главное в двух строках""``."
	) -join "`n"
}

function Get-ChallengeText {
	param([string]$Who)
	"Фаза: перекрёстная проверка. Прочитай находки $($other): ``$(Get-Path "Findings_$other.md")``. Проверь его ключевые выводы сам: повтори главный запрос, перечитай код по ссылке. Для каждого важного вывода запиши в ``$(Get-Path "Challenge_$Who.md")`` заголовок ``## C<n> $other F<m> подтверждаю|оспариваю|дополняю — суть``, ниже доказательство. Свои находки не повторяй. Если возражать и дополнять нечего — строка «Возражений нет.». Затем: ``InvestigateStep challenged``."
}

function Get-ReportText {
	@(
		"Фаза: отчёт. Прочитай находки и проверки обоих: ``Findings_Codex.md``, ``Findings_Claude.md``, ``Challenge_Codex.md``, ``Challenge_Claude.md`` в ``$Folder``."
		"1. Напиши отчёт ``$(Get-Path 'Investigation.md')`` на английском: коротко и по-человечески, короткими предложениями и обычными словами, без общих фраз и повторов. Не раздувай отчёт: это снизит читабельность."
		"   - Первая строка: ``# $($state.reportTitle)``. Под ней строка ``Outcome: Answered``, ``Outcome: Questions`` (нужны ответы коллег) или ``Outcome: Blocked``."
		'   - Разделы: `## Question` (что спрашивали); `## Answer` (сначала вывод, затем ключевые факты, у каждого доказательство: файл и строка на коммите, запрос и результат, ссылка); `## For the implementation` (что и где менять, риски, тесты), если расследование идёт перед реализацией; `## Open questions` (кто может ответить); `## Sources` (репозитории с коммитами, индексы, документы); `## Artifacts` (файлы из папки Artifacts, на которые опирается отчёт). Пустые разделы опускай.'
		'   - Пиши только то, что подтверждает находка одного из вас и что проверка не опровергла. Спорное — в Open questions, с обеими точками зрения.'
		'   - Без данных клиентов, паролей и токенов: отчёт увидят многие.'
		"2. ``$(Get-Path 'Brief.md')``: 3–6 строк на английском — итог и главный вывод. Он пойдёт в описание задачи и в заметки задачи расследования."
		"3. Если нужны ответы коллег: ``$(Get-Path 'Questions.md')``, для каждого вопроса заголовок ``## Q<n> <кому или в какой чат> — <тема>`` и ниже текст сообщения на английском, как пишет человек: коротко и просто."
		"Затем: ``InvestigateStep reported``. Claude проверит отчёт."
	) -join "`n"
}

function Get-PublishCommands {
	"``$(Get-JobCommand 'publish' '-WhatIf -NoLogin')``, а после моего «да» — ``$(Get-JobCommand 'publish' '-NoLogin')``"
}

# The answers of Claude to the requests of Codex that Codex did not get yet.
function Get-NewAnswers {
	if ($Agent -ne 'Codex') { return @() }
	@(Read-Entries 'Answers_Claude.md' 'B\d+' | Where-Object { $_.Id -in @($state.requests.published) -and $_.Id -notin @($state.requests.answered) })
}

function Format-Answers {
	param([object[]]$Answers)
	$text = (@($Answers | ForEach-Object Text) -join "`n`n")
	if ($text.Length -gt 8000) { $text = $text.Substring(0, 8000) + "`n… Полный текст — в файле." }
	"Claude ответил на твои запросы $(@($Answers | ForEach-Object Id) -join ', ') (``$(Get-Path 'Answers_Claude.md')``):`n`n$text"
}

# The answer of the last revision of a review, and whether the file changed after the revision.
function Get-ReviewState {
	param([string]$Name, [string[]]$Files)
	$review = $state[$Name]
	$revision = @($review.revisions)[-1]
	$answer = if ($revision) { @($review.answers | Where-Object { $_.revision -eq $revision.n }) | Select-Object -Last 1 }
	$changed = $revision -and -not $answer -and (Get-TextHash $Files) -ne $revision.hash
	[pscustomobject]@{ Revision = $revision; Answer = $answer; Changed = $changed; Objections = @($review.answers | Where-Object { $_.state -eq 'objected' }).Count }
}

# The next action of an agent, or $null when the agent waits for the other agent.
function Get-Action {
	param([string]$Who)
	switch ($state.phase) {
		'scope' {
			$review = Get-ReviewState 'scopeReview' @('Scope.md')
			if ($Who -eq 'Codex') {
				if ($review.Changed) { return "``Scope.md`` изменился после ревизии $($review.Revision.n). Сдай его снова: ``InvestigateStep scoped``." }
				if (-not $review.Revision) { return Get-ScopeText }
				if ($review.Answer.state -eq 'objected') {
					$text = "Claude возразил против границ (ревизия $($review.Revision.n)): ``$(Get-Path 'ScopeNotes_Claude.md')``, раздел ``## Ревизия $($review.Revision.n)``. Учти возражения или ответь на них в ``Scope.md``. Затем: ``InvestigateStep scoped``."
					if ($review.Objections -ge $scopeObjectionLimit) { $text += " Это уже $($review.Objections)-й круг: если вопросы остались, реши их сам, запиши в раздел «Разногласия» ``Scope.md`` и сдай: ``InvestigateStep scoped -Final``." }
					return $text
				}
				return $null
			}
			if ($review.Revision -and -not $review.Answer -and -not $review.Changed) {
				return "Codex описал границы расследования (ревизия $($review.Revision.n)): ``$(Get-Path 'Scope.md')``. Проверь: вопросы отвечают на постановку ``$(Get-Path 'Task.md')``; $(if ($state.coverage -eq 'workflow') { "часть постановки workflow «$($state.workflow.title)» отделена верно; " })источников хватает. Если согласен: ``InvestigateStep agree``. Если нет: допиши в ``$(Get-Path 'ScopeNotes_Claude.md')`` раздел ``## Ревизия $($review.Revision.n)`` с возражениями по существу и выполни ``InvestigateStep object``. Не возражай из-за вкуса."
			}
			return $null
		}
		'investigate' { if ($state.findings.submitted.Contains($Who)) { return $null }; return Get-InvestigateText $Who }
		'challenge' { if ($state.challenge.submitted.Contains($Who)) { return $null }; return Get-ChallengeText $Who }
		'report' {
			$review = Get-ReviewState 'reportReview' $reportFiles
			if ($Who -eq 'Codex') {
				if ($review.Changed) { return "Отчёт изменился после ревизии $($review.Revision.n). Сдай его снова: ``InvestigateStep reported``." }
				if (-not $review.Revision) { return Get-ReportText }
				if ($review.Answer.state -eq 'objected') {
					$text = "Claude возразил против отчёта (ревизия $($review.Revision.n)): ``$(Get-Path 'ReportNotes_Claude.md')``, раздел ``## Ревизия $($review.Revision.n)``. Исправь отчёт точечно или ответь на возражения по существу в том же файле. Затем: ``InvestigateStep reported``."
					if ($review.Objections -ge $reportObjectionLimit) { $text += " Это уже $($review.Objections)-й круг: если разногласия остались, вынеси их в Open questions отчёта и сдай: ``InvestigateStep reported -Final``." }
					return $text
				}
				return $null
			}
			if ($review.Revision -and -not $review.Answer -and -not $review.Changed) {
				$questions = if ((Read-Text 'Questions.md').Trim()) { ", $tick$(Get-Path 'Questions.md')$tick" }
				return "Codex написал отчёт (ревизия $($review.Revision.n)): ``$(Get-Path 'Investigation.md')``, ``$(Get-Path 'Brief.md')``$questions. Проверь по находкам и проверкам обоих: каждое утверждение опирается на находку с доказательством и не опровергнуто; спорное — в Open questions; отчёт отвечает на вопросы ``Scope.md`` и не выходит за его границы; Outcome верный; нет лишнего, данных клиентов и секретов; Brief.md коротко передаёт итог. Если согласен: ``InvestigateStep agree``. Если нет: допиши в ``$(Get-Path 'ReportNotes_Claude.md')`` раздел ``## Ревизия $($review.Revision.n)`` с замечаниями по существу и выполни ``InvestigateStep object``. Не возражай из-за стиля."
			}
			return $null
		}
		{ $_ -in 'done', 'published' } {
			if ($Who -eq 'Claude') {
				return "Работа закончена: отчёт согласован$(if ($state.phase -eq 'published') { ' и опубликован' }), итог мне показывает Codex. Закончи ответ: больше шаги не вызывай. Если я попрошу вставить черновики вопросов из ``$(Get-Path 'Questions.md')`` в Teams, вставь их через браузер в поле сообщения и не отправляй."
			}
			if ($state.phase -eq 'published') {
				$last = @($state.published)[-1]
				return "Отчёт опубликован ($($last.at)): $(@($last.writes | Where-Object { $_ }) -join '; '). Покажи мне итог публикации и закончи ответ. Больше ничего не делай без моих указаний. Если я попрошу поправить отчёт, поправь его и выполни ``InvestigateStep reported``: это даст новую публикацию."
			}
			return @(
				"Отчёт согласован (Outcome: $(Get-Outcome)). Покажи мне итог по-русски: главный вывод, что дальше, пути к ``Investigation.md``, ``Brief.md`` и файлам Artifacts, на которые он ссылается."
				$(if ((Read-Text 'Questions.md').Trim()) { "Покажи черновики вопросов из ``$(Get-Path 'Questions.md')``: отправляю их я, а Claude может вставить их в Teams без отправки." })
				"Предложи публикацию в ediProd: $(Get-PublishCommands). Первая команда только показывает записи: описание задачи, заметки задачи расследования и файлы eDocs. Публикуй только после моего «да». Затем закончи ответ и жди меня."
				"Если я попрошу поправить отчёт, поправь его и выполни ``InvestigateStep reported``: правку по моей просьбе Claude не проверяет."
			) -join "`n"
		}
	}
	$null
}

function Get-Status {
	$parts = @("Раунд $(Get-Round). Фаза: $($state.phase).")
	$entries = @($state.repositories | Where-Object { $_ })
	if ($entries.Count) { $parts += "Репозитории: $(@($entries | ForEach-Object { "$($_.repository) (ref $($_.ref))" }) -join ', ')." }
	$parts -join ' '
}

function Write-Action {
	param([string]$Text)
	[Console]::Out.WriteLine($Text + (Get-Footer $Agent))
}

function Assert-Phase {
	param([string[]]$Phases, [string]$What)
	if ($state.phase -notin $Phases) {
		$action = Get-Action $Agent
		throw "$What is not possible now: the phase is $($state.phase). $(if ($action) { "The next action: $action" } else { 'Wait for the other agent: InvestigateStep wait.' })"
	}
}

# Marks the answers of Claude that Codex gets now, and gives their text.
function Use-NewAnswers {
	$answers = @(Get-NewAnswers)
	if (-not $answers.Count) { return $null }
	$state.requests.answered = @(@($state.requests.answered | Where-Object { $_ }) + @($answers | ForEach-Object Id))
	Save-State $state
	Format-Answers $answers
}

# Records a revision of a review (scope or report), when the files changed since the last one.
function Add-Revision {
	param([string]$Name, [string[]]$Files, [int]$Limit, [string]$What)
	$review = $state[$Name]
	$revisions = @($review.revisions | Where-Object { $_ })
	$hash = Get-TextHash $Files
	$last = $revisions[-1]
	$answered = $last -and @($review.answers | Where-Object { $_.revision -eq $last.n }).Count
	if ($last -and -not $answered) {
		if ($last.hash -eq $hash) { throw "Claude has not answered revision $($last.n) of the $What yet: InvestigateStep wait." }
		$last.hash = $hash
		$last.at = Get-Now
		$review.revisions = $revisions
		return $last
	}
	$objections = @($review.answers | Where-Object { $_.state -eq 'objected' }).Count
	if ($Final -and $objections -lt $Limit) { throw "-Final ends the agreement without Claude only after $Limit rounds of objections; there were $objections." }
	$entry = [ordered]@{ n = $revisions.Count + 1; hash = $hash; at = (Get-Now); final = [bool]$Final }
	$review.revisions = @($revisions + $entry)
	$entry
}

# ---- Steps ----

if ($Step -eq 'wait') {
	$watch = [Diagnostics.Stopwatch]::StartNew()
	while ($true) {
		$state = Read-State
		Initialize-State
		$action = Get-Action $Agent
		if (@(Get-NewAnswers).Count) {
			$answers = $null
			Use-Lock {
				$script:state = Read-State
				Initialize-State
				$script:answers = Use-NewAnswers
			}
			Write-Action ((@($answers, $(Get-Action $Agent)) | Where-Object { $_ }) -join "`n`n")
			exit 0
		}
		if ($action) { Write-Action $action; exit 0 }
		if ($watch.Elapsed.TotalSeconds -ge [Math]::Max(1, $Seconds)) { break }
		Start-Sleep -Seconds 2
	}
	[Console]::Out.WriteLine("Новых событий нет ($(Get-Status)). Снова: ``InvestigateStep wait``.")
	exit 0
}

$text = $null
Use-Lock {
	$script:state = Read-State
	Initialize-State
	switch ($Step) {
		'status' {
			$answers = if ($Preview) { $null } else { Use-NewAnswers }
			$action = Get-Action $Agent
			$script:text = (@((Get-Status), $answers, $(if ($action) { $action } else { 'Жди напарника: `InvestigateStep wait`.' })) | Where-Object { $_ }) -join "`n`n"
		}
		'scoped' {
			if ($Agent -ne 'Codex') { throw 'Codex writes the scope: Claude agrees with Scope.md (agree) or objects (object).' }
			Assert-Phase 'scope' 'The scoped step'
			Assert-File 'Scope.md' 'The scope'
			$entry = Add-Revision 'scopeReview' @('Scope.md') $scopeObjectionLimit 'scope'
			if ($Final) { $state.phase = 'investigate' }
			Save-State $state
			Add-JournalEntry "границы, ревизия $($entry.n)$(if ($Final) { ' (без согласия Claude)' })" $(if ("$Note".Trim()) { $Note } else { "``$(Get-Path 'Scope.md')``" })
			$script:text = if ($Final) { Get-Action 'Codex' } else { "Ревизия $($entry.n) ``Scope.md`` передана Claude. Пока он проверяет, можешь готовить репозитории. Жди его ответа: ``InvestigateStep wait``." }
		}
		{ $_ -in 'agree', 'object' } {
			if ($Agent -ne 'Claude') { throw 'Claude agrees or objects; Codex writes the scope and the report (scoped, reported).' }
			Assert-Phase 'scope', 'report' "The $Step step"
			$name = if ($state.phase -eq 'scope') { 'scopeReview' } else { 'reportReview' }
			$files = if ($state.phase -eq 'scope') { @('Scope.md') } else { $reportFiles }
			$notes = if ($state.phase -eq 'scope') { 'ScopeNotes_Claude.md' } else { 'ReportNotes_Claude.md' }
			$review = Get-ReviewState $name $files
			if (-not $review.Revision) { throw "Codex has not given the $(if ($name -eq 'scopeReview') { 'scope' } else { 'report' }) yet: InvestigateStep wait." }
			if ($review.Answer) { throw "You answered revision $($review.Revision.n) already: InvestigateStep wait." }
			if ($review.Changed) { throw "The files changed after revision $($review.Revision.n): wait for the next revision (InvestigateStep wait)." }
			if ($Step -eq 'object' -and -not ((Read-Text $notes) -match "(?m)^##\s+Ревизия\s+$($review.Revision.n)\b")) { throw "Write your objections into $(Get-Path $notes) under the heading ""## Ревизия $($review.Revision.n)"" first." }
			$state[$name].answers = @(@($state[$name].answers | Where-Object { $_ }) + [ordered]@{ revision = $review.Revision.n; state = $(if ($Step -eq 'agree') { 'agreed' } else { 'objected' }); at = (Get-Now) })
			$what = if ($name -eq 'scopeReview') { 'границы' } else { 'отчёт' }
			if ($Step -eq 'agree') {
				if ($name -eq 'scopeReview') {
					$state.phase = 'investigate'
				} else {
					$state.phase = 'done'
					$state.outcome = Get-Outcome
					$state.finishedAt = Get-Now
				}
			}
			Save-State $state
			Add-JournalEntry "$what, ревизия $($review.Revision.n): $(if ($Step -eq 'agree') { 'согласие Claude' } else { 'возражения Claude' })" $(if ("$Note".Trim()) { $Note } elseif ($Step -eq 'object') { "``$(Get-Path $notes)``" } else { 'Согласовано.' })
			$script:text = if ($Step -eq 'agree') { Get-Action 'Claude' } else { "Возражения к ревизии $($review.Revision.n) переданы Codex. Жди новую ревизию: ``InvestigateStep wait``." }
		}
		'found' {
			Assert-Phase 'investigate' 'The found step'
			$count = Assert-Entries "Findings_$Agent.md" 'F' 'Находок нет'
			if (-not $state.findings.submitted.Contains($Agent)) { $state.findings.submitted[$Agent] = Get-Now }
			if ($state.findings.submitted.Contains($other)) { $state.phase = 'challenge' }
			Save-State $state
			Add-JournalEntry "находки $Agent ($count)" $(if ("$Note".Trim()) { $Note } else { "``$(Get-Path "Findings_$Agent.md")``" })
			$action = Get-Action $Agent
			$script:text = if ($action) { $action } else { "Находки сданы. Жди находки $($other): ``InvestigateStep wait``.$(if ($Agent -eq 'Codex') { ' Ответы на твои запросы тоже придут там.' })" }
		}
		'challenged' {
			Assert-Phase 'challenge' 'The challenged step'
			$count = Assert-Entries "Challenge_$Agent.md" 'C' 'Возражений нет'
			if (-not $state.challenge.submitted.Contains($Agent)) { $state.challenge.submitted[$Agent] = Get-Now }
			if ($state.challenge.submitted.Contains($other)) { $state.phase = 'report' }
			Save-State $state
			Add-JournalEntry "проверка находок $other ($Agent, $count)" $(if ("$Note".Trim()) { $Note } else { "``$(Get-Path "Challenge_$Agent.md")``" })
			$action = Get-Action $Agent
			$script:text = if ($action) { $action } else { "Проверка сдана. Жди проверку $($other): ``InvestigateStep wait``." }
		}
		'reported' {
			if ($Agent -ne 'Codex') { throw 'Codex writes the report: Claude agrees with it (agree) or objects (object).' }
			Assert-Phase 'report', 'done', 'published' 'The reported step'
			$outcome = Assert-Report
			if ($state.phase -eq 'report') {
				$entry = Add-Revision 'reportReview' $reportFiles $reportObjectionLimit 'report'
				if ($Final) {
					$state.phase = 'done'
					$state.outcome = $outcome
					$state.finishedAt = Get-Now
				}
				Save-State $state
				Add-JournalEntry "отчёт, ревизия $($entry.n)$(if ($Final) { ' (без согласия Claude)' })" "Outcome: $outcome.$(if ("$Note".Trim()) { " $Note" })"
				$script:text = if ($Final) { Get-Action 'Codex' } else { "Ревизия $($entry.n) отчёта передана Claude. Жди его ответа: ``InvestigateStep wait``." }
			} else {
				# A change that the user asks for after the agreement: the user checks it.
				$hash = Get-TextHash $reportFiles
				$state.reportReview.revisions = @(@($state.reportReview.revisions | Where-Object { $_ }) + [ordered]@{ n = @($state.reportReview.revisions).Count + 1; hash = $hash; at = (Get-Now); byUser = $true })
				$state.outcome = $outcome
				$state.phase = 'done'
				Save-State $state
				Add-JournalEntry 'правка отчёта по просьбе пользователя' "Outcome: $outcome.$(if ("$Note".Trim()) { " $Note" })"
				$script:text = "Правка отчёта записана. Покажи мне, что изменилось. Публикация — после моего «да»: $(Get-PublishCommands)."
			}
		}
		'request' {
			if ($Agent -ne 'Codex') { throw 'Codex asks Claude for the browser: Claude answers the requests in Answers_Claude.md.' }
			$null = Assert-Entries 'Requests_Codex.md' 'B' ''
			$new = @(Read-Entries 'Requests_Codex.md' 'B\d+' | ForEach-Object Id | Where-Object { $_ -notin @($state.requests.published) })
			if (-not $new.Count) { throw "Requests_Codex.md has no new request: add a heading ""## B<n> — what to open and what to find"" with the next number." }
			$state.requests.published = @(@($state.requests.published | Where-Object { $_ }) + $new)
			Save-State $state
			Add-JournalEntry "запросы Codex к браузеру: $($new -join ', ')" "``$(Get-Path 'Requests_Codex.md')``"
			$script:text = "Запросы $($new -join ', ') переданы Claude: он получит их сам. Ответ придёт в выводе ``InvestigateStep wait`` или ``status``. Пока ждёшь, продолжай свою работу."
		}
	}
}
Write-Action $text
exit 0
