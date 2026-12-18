# The parts of Gemini in Common\ImplStep.ps1: the check of the decisions of an important work beside the subagent of
# the check (role decisions), and the review passes of a design work, in which Gemini takes the place of the subagent of
# Codex (role design). The run itself is the work of Common\GeminiImpl.ps1 (Gemini.Tests.ps1): here a wrapper replaces
# Find-AgyProgram and Start-GeminiRunner, which keeps the requests in a folder, and the test writes the status files and
# the results of the runner. Also a run without a result (failed, skipped, stale), a wrong form of the result, a check
# that does not wait for Gemini, and Gemini off. See ImplStepHelpers.ps1 for the scratch copy.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
. (Join-Path $PSScriptRoot 'ImplStepHelpers.ps1')
# Not a name with Gemini: the texts of the steps have the paths of the test, and some checks look for the word.
Initialize-ImplStepTest 'ImplStepThirdFamily'

# The copy has the default roles of Gemini: Initialize-ImplStepTest turned it off.
$settingsFile = Join-Path (Split-Path -Parent (Split-Path -Parent $script:step)) 'Configuration\Agents.json'
Remove-Item -LiteralPath $settingsFile
$requests = Join-Path $root 'requests'
$null = New-Item -ItemType Directory -Force $requests
$env:IMPL_GEMINI_REQUESTS = $requests
$realStep = $script:step
$wrapper = Join-Path $root 'ImplStepWrapper.ps1'
$stubs = @'
function global:Find-TestAgy { 'C:\fake\agy.exe' }
Set-Alias Find-AgyProgram Find-TestAgy -Scope Global
function global:Start-TestGeminiRunner {
	param([string]$RequestFile)
	if ($env:IMPL_GEMINI_FAIL) { throw 'no pwsh for the runner' }
	Move-Item -LiteralPath $RequestFile -Destination (Join-Path $env:IMPL_GEMINI_REQUESTS ([IO.Path]::GetFileName($RequestFile)))
}
Set-Alias Start-GeminiRunner Start-TestGeminiRunner -Scope Global
'@
Set-Content -LiteralPath $wrapper -Encoding utf8 -Value (@(". '$($testBarrier.Replace("'", "''"))'", $stubs, "& '$($realStep.Replace("'", "''"))' @args", 'exit $LASTEXITCODE') -join "`n")
$script:step = $wrapper

# The requests of the runner since the last call, oldest first.
function Get-Requests {
	$files = @(Get-ChildItem -LiteralPath $requests -File | Sort-Object LastWriteTimeUtc)
	$items = @($files | ForEach-Object { [IO.File]::ReadAllText($_.FullName) | ConvertFrom-Json })
	$files | Remove-Item
	$items
}

# Writes what the runner writes: the status file of the run (Base: Check<n> or Pass<n>), the result when it is given,
# and the file that the runner holds while it runs.
function Set-GeminiRun {
	param([string]$Work, [string]$Base, [string]$State, [string]$Reason, [string]$Result, [int]$MinutesAgo = 0, [string]$LockFile)
	$status = [ordered]@{ state = $State; reason = $Reason; role = 'decisions'; model = 'gemini-4-neon-high'; minutes = 20; startedAt = [datetime]::UtcNow.AddMinutes(-$MinutesAgo).ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture); lockFile = $LockFile }
	if ($Result) { Write-Result $Work "$($Base)_Gemini.md" $Result }
	[IO.File]::WriteAllText((Join-Path $Work "Review\$($Base)_Gemini.json"), (ConvertTo-Json -InputObject $status))
}
function Get-Journal { param([string]$Work) [IO.File]::ReadAllText((Join-Path $Work 'Journal.md')) }

$opusResult = "## Мой подход`nX`n`n## D1.1 [стоит изменить] Подход — проще`nТекст`n`n## Вопросы к пользователю`nВопросов нет.`n`n## Проверено`nВсё"
$geminiResult = "# Проверка решений 1: Gemini`n`n## Мой подход`n`nИначе.`n`n## G1.1 [стоит изменить] Контракт — короче`n`nТекст.`n`n## Вопросы к пользователю`n`n1. Какой объём?`n   Варианты: A или B.`n`n## Смотрел и оставил бы`n`nГраницы.`n`n## Проверено`n`nВсё."

# Starts the check of the decisions of a new important work.
function Start-Check {
	param([string]$Name)
	$work = Write-Work $Name
	Set-Content -LiteralPath (Join-Path $work 'Decisions.md') -Value $sections -Encoding utf8
	$text = Invoke-Step $work @('decided') -Contains 'Параллельно решения проверяет Gemini'
	[pscustomobject]@{ Work = $work; Text = $text }
}

# ==== A. The check of the decisions with the result of Gemini ====
$case = 'A. decisions, Gemini done'
$started = Start-Check 'A'
$work = $started.Work
$check = @((Read-WorkState $work).important.checks)[0]
Assert-Test "$case`: the check keeps the run of Gemini" ($check.gemini.state -eq 'started' -and $check.gemini.model -eq 'gemini-4-neon-high' -and $check.gemini.minutes -eq 20) (ConvertTo-Json $check -Depth 4 -Compress)
$request = @(Get-Requests)
Assert-Test "$case`: one request of the runner, of the role decisions, with its files" ($request.Count -eq 1 -and $request[0].kind -eq 'decisions' -and $request[0].n -eq 1 -and $request[0].role.Name -eq 'decisions' -and $request[0].role.FiveHour -eq 0.1 -and $request[0].schemaFile.EndsWith('Prompts\Gemini decisions check.schema.json') -and (Test-Path -LiteralPath $request[0].schemaFile) -and $request[0].statusFile -eq (Join-Path $work 'Review\Check1_Gemini.json') -and $request[0].resultFile -eq (Join-Path $work 'Review\Check1_Gemini.md') -and $request[0].directory -eq $work) (ConvertTo-Json $request -Depth 4 -Compress)
$status = [IO.File]::ReadAllText((Join-Path $work 'Review\Check1_Gemini.json')) | ConvertFrom-Json
Assert-Test "$case`: the status file starts queued" ($status.state -eq 'queued' -and $status.role -eq 'decisions') (ConvertTo-Json $status -Compress)
$prompt = Read-Prompt $work 'Check1_Prompt_Gemini.md'
$copyOfDecisions = Join-Path $work 'Review\Check1_Decisions.md'
Assert-Test "$case`: Gemini reads a copy of the decisions, which Claude does not change" ((Test-Path -LiteralPath $copyOfDecisions) -and [IO.File]::ReadAllText($copyOfDecisions) -eq [IO.File]::ReadAllText((Join-Path $work 'Decisions.md'))) ''
Assert-Test "$case`: the task of Gemini names the decisions and the read-only rules, without placeholders" ($prompt.Contains($copyOfDecisions) -and $prompt.Contains('только на чтение') -and -not $prompt.Contains('{CODE}') -and -not (Test-TestPlaceholders $prompt)) $prompt
Assert-Test "$case`: the journal tells that Gemini checks too" ((Get-Journal $work).Contains('Параллельно их проверяет Gemini')) ''
Write-Result $work 'Check1_Opus.md' $opusResult
$text = Invoke-Step $work @('result') -Contains 'Gemini ещё проверяет решения'
Assert-Test "$case`: the text of the wait answers the subagent first" ($text.Contains('## D1.<n>') -and $text.Contains('ImplStep wait') -and (Read-WorkState $work).phase -eq 'confirm') $text
$null = Invoke-Step $work @('status') -Contains 'Gemini работает с'
$null = Invoke-Step $work @('wait', '-Seconds', '1') -Contains 'Новых событий нет'
Set-GeminiRun $work 'Check1' 'done' -Result $geminiResult
$text = Invoke-Step $work @('wait', '-Seconds', '5') -Contains 'Gemini, модель другой семьи, проверил решения независимо: находок 1'
Assert-Test "$case`: the text names the result of Gemini and its replies" ($text.Contains('Check1_Gemini.md') -and $text.Contains('## G1.<n>: принято|отклонено') -and $text.Contains('вопросов ко мне — 1')) $text
$check = @((Read-WorkState $work).important.checks)[0]
Assert-Test "$case`: the state has the result of Gemini" ($check.gemini.state -eq 'done' -and $check.gemini.findings -eq 1 -and $check.gemini.change -eq 1 -and $check.gemini.questions -eq 1 -and $check.gemini.endedAt) (ConvertTo-Json $check -Depth 4 -Compress)
Assert-Test "$case`: the journal has the result of Gemini" ((Get-Journal $work).Contains('итог проверки решений 1, Gemini')) ''
$null = Invoke-Step $work @('confirmed', '-Note', 'да') -Expect 1 -Contains 'D1.1, G1.1'
Add-Replies $work "## D1.1: принято — да`n`n## G1.1: отклонено — нет`n"
$null = Invoke-Step $work @('recheck') -Contains 'Параллельно решения проверяет Gemini'
Assert-Test "$case`: check 2 of both names the result of Gemini of check 1" ((Read-Prompt $work 'Check2_Prompt.md').Contains('Check1_Gemini.md') -and (Read-Prompt $work 'Check2_Prompt_Gemini.md').Contains('Check1_Gemini.md') -and @(Get-Requests).Count -eq 1) ''

# ==== B. Gemini without quota: the check goes on, and the text tells why ====
$case = 'B. decisions, Gemini skipped'
$work = (Start-Check 'B').Work
$null = Get-Requests
Set-GeminiRun $work 'Check1' 'skipped' -Reason 'no quota of Gemini: weekly 5% left, needs 10%.'
Write-Result $work 'Check1_Opus.md' $opusResult
$text = Invoke-Step $work @('result') -Contains 'Gemini решения не проверил (skipped): no quota of Gemini: weekly 5% left, needs 10%.'
Assert-Test "$case`: the text asks only the replies of the subagent" (-not $text.Contains('G1.<n>') -and -not $text.Contains('ImplStep wait')) $text
Add-Replies $work "## D1.1: принято — да`n"
$null = Invoke-Step $work @('confirmed', '-Note', 'да') -Contains 'Фаза: реализация'
Assert-Test "$case`: the state and the journal keep the reason" (@((Read-WorkState $work).important.checks)[0].gemini.state -eq 'skipped' -and (Get-Journal $work).Contains('Gemini не проверил решения (skipped)')) ''

$case = 'B. decisions, the runner does not start'
$env:IMPL_GEMINI_FAIL = '1'
try {
	$work = Write-Work 'B2'
	Set-Content -LiteralPath (Join-Path $work 'Decisions.md') -Value $sections -Encoding utf8
	$text = Invoke-Step $work @('decided') -Contains 'Check1_Prompt.md'
} finally {
	Remove-Item env:IMPL_GEMINI_FAIL
}
$check = @((Read-WorkState $work).important.checks)[0]
Assert-Test "$case`: the check goes on, with the reason in the state and the journal" ($check.gemini.state -eq 'failed' -and $check.gemini.reason -like 'the run of Gemini did not start: no pwsh*' -and (Get-Journal $work).Contains('Gemini их не проверяет: the run of Gemini did not start') -and -not $text.Contains('Параллельно решения проверяет Gemini')) (ConvertTo-Json $check -Depth 4 -Compress)

# ==== C. The user does not wait for Gemini ====
$case = 'C. decisions, confirmed before Gemini'
$work = (Start-Check 'C').Work
$null = Get-Requests
Write-Result $work 'Check1_Opus.md' $opusResult
$null = Invoke-Step $work @('result') -Contains 'Если я скажу не ждать Gemini'
Add-Replies $work "## D1.1: принято — да`n"
$null = Invoke-Step $work @('confirmed', '-Note', 'да, без Gemini') -Contains 'Фаза: реализация'
$check = @((Read-WorkState $work).important.checks)[0]
Assert-Test "$case`: the run of Gemini is dropped" ($check.gemini.state -eq 'dropped' -and (Get-Journal $work).Contains('не дождавшись итога Gemini')) (ConvertTo-Json $check -Depth 4 -Compress)
Set-GeminiRun $work 'Check1' 'done' -Result $geminiResult
$null = Invoke-Step $work @('status') -Contains 'Фаза: реализация'
Assert-Test "$case`: a later result of Gemini does not come into the work" (@((Read-WorkState $work).important.checks)[0].gemini.state -eq 'dropped') ''

$case = 'C. decisions, a recheck before Gemini'
$work = (Start-Check 'C2').Work
$null = Get-Requests
Write-Result $work 'Check1_Opus.md' $opusResult
$null = Invoke-Step $work @('result')
Add-Replies $work "## D1.1: принято — да`n"
$null = Invoke-Step $work @('confirmed') -Expect 1 -Contains 'Give -Note'
$check = @((Read-WorkState $work).important.checks)[0]
Assert-Test "$case`: a refused step keeps the run of Gemini, and the journal has no drop" ($check.gemini.state -eq 'started' -and -not (Get-Journal $work).Contains('не дождавшись итога Gemini')) (ConvertTo-Json $check -Depth 4 -Compress)
$null = Invoke-Step $work @('recheck') -Contains 'Check2_Prompt.md'
$checks = @((Read-WorkState $work).important.checks)
$request = @(Get-Requests)
Assert-Test "$case`: the first run is dropped, and the second check has its own run" ($checks.Count -eq 2 -and $checks[0].gemini.state -eq 'dropped' -and $checks[1].gemini.state -eq 'started' -and $request.Count -eq 1 -and $request[0].n -eq 2 -and (Read-Prompt $work 'Check2_Prompt_Gemini.md').Contains('Check1_Opus.md')) (ConvertTo-Json $checks -Depth 4 -Compress)

# ==== D. A runner that stopped, and a result of a wrong form ====
$case = 'D. decisions, Gemini stale'
$work = (Start-Check 'D').Work
$null = Get-Requests
Set-GeminiRun $work 'Check1' 'queued' -MinutesAgo 5
Write-Result $work 'Check1_Opus.md' $opusResult
$null = Invoke-Step $work @('result') -Contains 'Gemini решения не проверил (stale): the runner of Gemini stopped without its end'
$case = 'D. decisions, a running state within its time'
$work = (Start-Check 'D2').Work
$null = Get-Requests
Set-GeminiRun $work 'Check1' 'running' -MinutesAgo 40
Write-Result $work 'Check1_Opus.md' $opusResult
$null = Invoke-Step $work @('result') -Contains 'Gemini ещё проверяет решения'
Set-GeminiRun $work 'Check1' 'running' -MinutesAgo 51
$null = Invoke-Step $work @('status') -Contains 'Gemini решения не проверил (stale)'
$case = 'D. decisions, a runner that ended without its end'
$work = (Start-Check 'D4').Work
$null = Get-Requests
$lock = Join-Path $work 'Review\Check1_Gemini.lock'
$holder = [IO.File]::Open($lock, [IO.FileMode]::Create, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
try {
	Set-GeminiRun $work 'Check1' 'running' -MinutesAgo 1 -LockFile $lock
	Write-Result $work 'Check1_Opus.md' $opusResult
	$null = Invoke-Step $work @('result') -Contains 'Gemini ещё проверяет решения'
} finally {
	$holder.Dispose()
}
$null = Invoke-Step $work @('status') -Contains 'Gemini решения не проверил (stale): the runner of Gemini ended without its end'
$case = 'D. decisions, a result of a wrong form'
$work = (Start-Check 'D3').Work
$null = Get-Requests
Set-GeminiRun $work 'Check1' 'done' -Result "## Мой подход`nX`n`n## G1.1 [стоит изменить] Подход — x`nТекст"
Write-Result $work 'Check1_Opus.md' $opusResult
$null = Invoke-Step $work @('result') -Contains 'Gemini решения не проверил (failed): the result of Gemini has a wrong form'

# ==== E. Gemini off, or agy without the role ====
$case = 'E. decisions, Gemini off'
[IO.File]::WriteAllText($settingsFile, '{ "gemini": { "enabled": false } }')
$work = Write-Work 'E'
Set-Content -LiteralPath (Join-Path $work 'Decisions.md') -Value $sections -Encoding utf8
$text = Invoke-Step $work @('decided') -Contains 'model: opus'
Assert-Test "$case`: no run of Gemini" (-not $text.Contains('Gemini') -and -not @((Read-WorkState $work).important.checks)[0].gemini -and -not (Test-Path -LiteralPath (Join-Path $work 'Review\Check1_Prompt_Gemini.md')) -and -not @(Get-Requests).Count) $text
Write-Result $work 'Check1_Opus.md' $opusResult
$text = Invoke-Step $work @('result') -Contains '## D1.<n>: принято|отклонено'
Assert-Test "$case`: the text of the confirmation is that of today" (-not $text.Contains('Gemini')) $text
Remove-Item -LiteralPath $settingsFile

# ==== F. A design pass with Gemini in place of the subagent of Codex ====
function New-DesignWork {
	param([string]$Name)
	$worktree = New-TestRepository (Join-Path $root "$Name-repo") -File 'README.md' -Text "# Docs`n"
	$folder = Join-Path $root $Name
	$null = New-Item -ItemType Directory -Force $folder
	Set-Content -LiteralPath (Join-Path $folder 'Task.md') 'Задача'
	Set-Content -LiteralPath (Join-Path $folder 'Research.md') "# Research`n`n## Вопросы`n`nВопросов нет.`n"
	$head = (Invoke-TestGit -C $worktree rev-parse HEAD | Select-Object -First 1).Trim()
	$state = [ordered]@{
		schemaVersion = 2; kind = 'design'; createdAt = '2026-11-27T10:00:00Z'; name = 'Test'; title = 'WI01234567 - Test'; job = 'WI01234567'
		repository = 'WiseTechGlobal/Test.Content'; worktree = $worktree; branch = 'main'; base = [ordered]@{ ref = 'HEAD'; commit = $head }
		moreRepositories = @(); planning = 'none'; phase = 'write'; round = 1; roundStartedAt = '2026-11-27T10:00:00Z'; rounds = @(); workflows = @(); tasks = @()
		plan = [ordered]@{ submitted = [ordered]@{}; revisions = @(); answers = @() }; checkpoints = @(); reviewed = 0; published = @(); delivered = @(); passes = @(); cleanInRow = 0
		design = [ordered]@{ flow = 2 }; finishedAt = $null; endedAt = $null; summaryAt = $null
	}
	[IO.File]::WriteAllText((Join-Path $folder 'impl.json'), (ConvertTo-Json $state -Depth 10))
	$result = Invoke-TestScript -Script $script:step -Arguments @('begin', '-Folder', $folder)
	if ($result.Code) { throw "ImplStep begin failed for the work $Name (exit code $($result.Code)): $($result.Text)" }
	Set-Content -LiteralPath (Join-Path $worktree 'README.md') -Value "# Docs`n`nThe design.`n" -Encoding utf8
	[pscustomobject]@{ Folder = $folder; Worktree = $worktree }
}
$clean = "Находок нет.`n`n## Проверено`nВсё"

$case = 'F. design, Gemini done'
$design = New-DesignWork 'F'
$work = $design.Folder
$null = Invoke-Step $work @('status') -Agent Codex -Contains 'субагент Claude и Gemini, а если у Gemini нет квоты или итога — твой субагент'
$text = Invoke-Step $work @('pass') -Agent Codex -Contains 'проводят субагент Claude и Gemini вместо твоего субагента'
$pass = @((Read-WorkState $work).passes)[0]
Assert-Test "$case`: the pass keeps its reviewers and the run of Gemini" ((@($pass.reviewers) -join ',') -eq 'Gemini,Claude' -and $pass.gemini.state -eq 'started') (ConvertTo-Json $pass -Depth 4 -Compress)
$request = @(Get-Requests)
Assert-Test "$case`: one request of the role design" ($request.Count -eq 1 -and $request[0].kind -eq 'design' -and $request[0].role.Name -eq 'design' -and $request[0].schemaFile.EndsWith('Prompts\Gemini design review.schema.json') -and (Test-Path -LiteralPath $request[0].schemaFile) -and $request[0].resultFile -eq (Join-Path $work 'Review\Pass1_Gemini.md')) (ConvertTo-Json $request -Depth 4 -Compress)
$prompt = Read-Prompt $work 'Pass1_Prompt_Gemini.md'
Assert-Test "$case`: the task of Gemini lists the changed files, without git and placeholders" ($prompt.Contains('`README.md` (M)') -and $prompt.Contains($design.Worktree) -and -not $prompt.Contains('git -C') -and -not (Test-TestPlaceholders $prompt)) $prompt
Assert-Test "$case`: the task of the subagent of Codex is there for a fallback" (Test-Path -LiteralPath (Join-Path $work 'Review\Pass1_Prompt_Codex.md')) ''
$null = Invoke-Step $work @('status') -Agent Codex -Contains 'проводят субагент Claude и Gemini вместо твоего субагента'
$null = Invoke-Step $work @('result') -Agent Codex -Expect 1 -Contains 'Gemini reviews pass 1 in place of your subagent'
$null = Invoke-Step $work @('status') -Agent Claude -Contains 'Pass1_Prompt_Claude.md'
Write-Result $work 'Pass1_Claude.md' $clean
$null = Invoke-Step $work @('result') -Agent Claude -Contains 'Gemini ещё ревьюит проход 1'
Set-GeminiRun $work 'Pass1' 'done' -Result "# Проход ревью DBD 1: Gemini`n`n## G1.1 [блокер] README.md:3 — неверно`n`nТекст.`n`n## Проверено`n`nВсё."
$text = Invoke-Step $work @('wait', '-Seconds', '5') -Agent Codex -Contains 'Проход 1 не чистый'
Assert-Test "$case`: the fix names Gemini and its file" ($text.Contains('Gemini — блокеров 1, всего находок 1') -and $text.Contains('Pass1_Gemini.md') -and -not $text.Contains('твой субагент —')) $text
$pass = @((Read-WorkState $work).passes)[0]
Assert-Test "$case`: the result of Gemini in the pass" ($pass.gemini.state -eq 'done' -and $pass.results.Gemini.blockers -eq 1 -and $pass.results.Gemini.findings -eq 1 -and (Read-WorkState $work).phase -eq 'review') (ConvertTo-Json $pass -Depth 4 -Compress)
Assert-Test "$case`: the journal names the reviewers" ((Get-Journal $work).Contains('Ревьюеры: субагент Claude и Gemini. Блокеров: 1')) ''
$null = Invoke-Step $work @('ready') -Agent Codex -Expect 1 -Contains 'G1.1'
Set-Content -LiteralPath (Join-Path $design.Worktree 'README.md') -Value "# Docs`n`nThe design, fixed.`n" -Encoding utf8
$null = Invoke-Step $work @('pass') -Agent Codex -Expect 1 -Contains 'G1.1'
Add-Replies $work "## G1.1: исправлено — да`n" -Agent Codex
$null = Invoke-Step $work @('pass') -Agent Codex -Contains 'проводят субагент Claude и Gemini'
$null = Get-Requests
Assert-Test "$case`: pass 2 gives Gemini the diff since pass 1" ((Read-Prompt $work 'Pass2_Prompt_Gemini.md').Contains('Pass2_Since.diff') -and (Read-Prompt $work 'Pass2_Since.diff').Contains('+The design, fixed.')) ''
Set-GeminiRun $work 'Pass2' 'done' -Result "# Проход ревью DBD 2: Gemini`n`n## Находки`n`nНаходок нет.`n`n## Проверено`n`nВсё."
$null = Invoke-Step $work @('status') -Agent Codex -Contains 'Жди напарника'
Assert-Test "$case`: Gemini ended first, and the pass waits for Claude" (@((Read-WorkState $work).passes)[1].results.Gemini.findings -eq 0 -and (Read-WorkState $work).phase -eq 'review') ''
Write-Result $work 'Pass2_Claude.md' $clean
$null = Invoke-Step $work @('result') -Agent Claude
Assert-Test "$case`: a clean pass of Claude and Gemini ends the review" ((Read-WorkState $work).phase -eq 'publish' -and (Get-Journal $work).Contains('Проход чистый: ревью закончено')) ''

# ==== G. A design pass whose Gemini fails: the subagent of Codex reviews it ====
$case = 'G. design, Gemini failed'
$design = New-DesignWork 'G'
$work = $design.Folder
$null = Invoke-Step $work @('pass') -Agent Codex
$null = Get-Requests
Set-GeminiRun $work 'Pass1' 'failed' -Reason 'agy gave no answer (exit code 1).'
$text = Invoke-Step $work @('wait', '-Seconds', '5') -Agent Codex -Contains 'Gemini не провёл этот проход (failed: agy gave no answer (exit code 1).)'
Assert-Test "$case`: Codex gives its subagent the task of the pass" ($text.Contains('Pass1_Prompt_Codex.md')) $text
$pass = @((Read-WorkState $work).passes)[0]
Assert-Test "$case`: the reviewers of today, and the journal" ((@($pass.reviewers) -join ',') -eq 'Codex,Claude' -and $pass.gemini.state -eq 'failed' -and (Get-Journal $work).Contains('Проход вместо него проводит субагент Codex')) (ConvertTo-Json $pass -Depth 4 -Compress)
Write-Result $work 'Pass1_Codex.md' "## X1.1 [замечание] README.md:1 — слово`nТекст`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Agent Codex
Write-Result $work 'Pass1_Claude.md' $clean
$null = Invoke-Step $work @('result') -Agent Claude
Assert-Test "$case`: the pass without blockers ends the review" ((Read-WorkState $work).phase -eq 'publish') ''

$case = 'G. design, a runner that ended without its end'
$design = New-DesignWork 'G2'
$work = $design.Folder
$null = Invoke-Step $work @('pass') -Agent Codex
$null = Get-Requests
Set-GeminiRun $work 'Pass1' 'running' -LockFile (Join-Path $work 'Review\Pass1_Gemini.lock')
$text = Invoke-Step $work @('wait', '-Seconds', '5') -Agent Codex -Contains 'Gemini не провёл этот проход (stale: the runner of Gemini ended without its end'
Assert-Test "$case`: Codex gives its subagent the task of the pass" ($text.Contains('Pass1_Prompt_Codex.md') -and (@(@((Read-WorkState $work).passes)[0].reviewers) -join ',') -eq 'Codex,Claude') $text

$case = 'G. design, Gemini fails after the result of Claude, and a wait with a busy lock'
$design = New-DesignWork 'G3'
$work = $design.Folder
$null = Invoke-Step $work @('pass') -Agent Codex
$null = Get-Requests
Write-Result $work 'Pass1_Claude.md' $clean
$null = Invoke-Step $work @('result') -Agent Claude
Assert-Test "$case`: the pass waits for Gemini" ((Read-WorkState $work).phase -eq 'review') ''
Set-GeminiRun $work 'Pass1' 'failed' -Reason 'agy gave no answer.'
$busy = [IO.File]::Open((Join-Path $work 'impl.lock'), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
$clock = [Diagnostics.Stopwatch]::StartNew()
try {
	$null = Invoke-Step $work @('wait', '-Seconds', '3') -Agent Codex -Contains 'Новых событий нет'
} finally {
	$busy.Dispose()
}
Assert-Test "$case`: the wait ends in its time" ($clock.Elapsed.TotalSeconds -lt 15) "$($clock.Elapsed.TotalSeconds) s"
$text = Invoke-Step $work @('wait', '-Seconds', '5') -Agent Codex -Contains 'Gemini не провёл этот проход (failed: agy gave no answer.)'
Assert-Test "$case`: the pass waits for the subagent of Codex" ((Read-WorkState $work).phase -eq 'review' -and $text.Contains('Pass1_Prompt_Codex.md')) $text
Write-Result $work 'Pass1_Codex.md' $clean
$null = Invoke-Step $work @('result') -Agent Codex
$pass = @((Read-WorkState $work).passes)[0]
Assert-Test "$case`: the pass ends with the results of Codex and Claude" ((Read-WorkState $work).phase -eq 'publish' -and (@($pass.results.Keys | Sort-Object) -join ',') -eq 'Claude,Codex') (ConvertTo-Json $pass -Depth 4 -Compress)

$case = 'G. design, a result of Gemini of a wrong form'
$design = New-DesignWork 'G4'
$work = $design.Folder
$null = Invoke-Step $work @('pass') -Agent Codex
$null = Get-Requests
Set-GeminiRun $work 'Pass1' 'done' -Result "## G1.1 убрать раздел`nТекст"
$null = Invoke-Step $work @('wait', '-Seconds', '5') -Agent Codex -Contains 'Gemini не провёл этот проход (failed: the result of Gemini has a wrong form'

$case = 'G. design, a run past its time'
$design = New-DesignWork 'G5'
$work = $design.Folder
$null = Invoke-Step $work @('pass') -Agent Codex
$null = Get-Requests
Set-GeminiRun $work 'Pass1' 'running' -MinutesAgo 51
$null = Invoke-Step $work @('wait', '-Seconds', '5') -Agent Codex -Contains 'Gemini не провёл этот проход (stale: the runner of Gemini stopped without its end'

# ==== H. A design pass without Gemini ====
$case = 'H. design, Gemini off'
[IO.File]::WriteAllText($settingsFile, '{ "gemini": { "roles": { "design": { "model": "" } } } }')
$design = New-DesignWork 'H'
$work = $design.Folder
$null = Invoke-Step $work @('status') -Agent Codex -Contains 'твой субагент и субагент Claude'
$text = Invoke-Step $work @('pass') -Agent Codex -Contains 'Pass1_Prompt_Codex.md'
$pass = @((Read-WorkState $work).passes)[0]
Assert-Test "$case`: the pass of today" (-not $pass.reviewers -and -not $pass.gemini -and -not @(Get-Requests).Count -and -not (Test-Path -LiteralPath (Join-Path $work 'Review\Pass1_Prompt_Gemini.md'))) (ConvertTo-Json $pass -Depth 4 -Compress)

# ==== I. A check of the decisions after a part of the code ====
# Gemini runs no git: it gets the changed files and their diff from the base in a file.
$case = 'I. decisions after some code'
Remove-Item -LiteralPath $settingsFile -ErrorAction SilentlyContinue
Reset-Repo
Set-RepoFile 'b.txt' 'строка кода задачи'
$work = Write-Work 'I' @{ important = [ordered]@{ flow = 1; since = '2026-11-28T00:00:00Z'; decisions = $true; retro = 'partial'; checks = @(); acceptances = @() } }
Set-Content -LiteralPath (Join-Path $work 'Decisions.md') -Value $sections -Encoding utf8
$null = Invoke-Step $work @('decided') -Contains 'Параллельно решения проверяет Gemini'
$null = Get-Requests
$prompt = Read-Prompt $work 'Check1_Prompt_Gemini.md'
$diffFile = Join-Path $work 'Review\Check1_Code.diff'
$diff = if (Test-Path -LiteralPath $diffFile) { [IO.File]::ReadAllText($diffFile) } else { '' }
Assert-Test "$case`: the task names the changed file and the file of their diff" ($prompt.Contains('`b.txt` (') -and $prompt.Contains($diffFile)) $prompt
Assert-Test "$case`: the diff has the code" ($diff.Contains('+строка кода задачи')) $diff
Reset-Repo

Complete-Test
