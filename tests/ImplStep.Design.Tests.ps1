# The steps of Common\ImplStep.ps1 for a design work (DBD) of the current version (design.flow 2): research, its check,
# the questions, the text, the review passes of two subagents until a pass without blockers, the limit of 3 passes, the
# publication, and the chunks. Also a design work of an earlier version keeps its phases, and an implementation keeps its
# review passes. A scratch copy of the steps and its prompts, and scratch repositories; ImplSpec.ps1 is a stub.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'ImplStepDesign'
$null = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts') -Paths 'Common\ImplStep.ps1', 'Common\AgentState.ps1', 'Common\AgentQuota.ps1', 'Common\ImplUsage.ps1', 'Prompts'
Set-Content -LiteralPath (Join-Path $copy 'Common\ImplSpec.ps1') -Value 'param([string]$Folder)' -Encoding utf8
Disable-TestGemini $copy
$Script = Join-Path $copy 'Common\ImplStep.ps1'

function Step {
	param([string]$Folder, [string]$Name, [string]$Agent, [string[]]$More = @())
	$arguments = @($Name, '-Folder', $Folder) + @(if ($Agent) { '-Agent', $Agent }) + $More
	$result = Invoke-TestScript -Script $Script -Arguments $arguments
	[pscustomobject]@{ Code = $result.Code; Text = $result.Text }
}
function State { param([string]$Folder) [IO.File]::ReadAllText((Join-Path $Folder 'impl.json')) | ConvertFrom-Json -AsHashtable }
function New-Work {
	param([string]$Name, [string]$Kind = 'design', [object]$Design, [string]$Phase = 'research')
	$worktree = New-TestRepository (Join-Path $root "$Name-repo") -File 'README.md' -Text '# Docs'
	$folder = Join-Path $root $Name
	$null = New-Item -ItemType Directory -Force $folder
	Set-Content -LiteralPath (Join-Path $folder 'Task.md') 'Задача'
	$head = (git -C $worktree rev-parse HEAD).Trim()
	$state = [ordered]@{
		schemaVersion = 2; kind = $Kind; createdAt = '2026-11-27T10:00:00Z'; name = 'Test'; title = 'WI01234567 - Test'; job = 'WI01234567'
		repository = 'WiseTechGlobal/Test.Content'; worktree = $worktree; branch = 'main'; base = [ordered]@{ ref = 'HEAD'; commit = $head }
		moreRepositories = @(); planning = 'none'; phase = $Phase; round = 1; roundStartedAt = '2026-11-27T10:00:00Z'; rounds = @(); workflows = @(); tasks = @()
		plan = [ordered]@{ submitted = [ordered]@{}; revisions = @(); answers = @() }; checkpoints = @(); reviewed = 0; published = @(); delivered = @(); passes = @(); cleanInRow = 0
		finishedAt = $null; endedAt = $null; summaryAt = $null
	}
	if ($Design) { $state.design = $Design }
	[IO.File]::WriteAllText((Join-Path $folder 'impl.json'), (ConvertTo-Json $state -Depth 10))
	$r = Step $folder 'begin'
	if ($r.Code) { throw "begin: $($r.Text)" }
	[pscustomobject]@{ Folder = $folder; Worktree = $worktree }
}
function Write-Text { param([string]$Path, [string]$Text) $null = New-Item -ItemType Directory -Force (Split-Path $Path); [IO.File]::WriteAllText($Path, $Text) }

# ==== Flow 2: the whole round ====
$w = New-Work 'flow2' -Design ([ordered]@{ flow = 2 })
$f = $w.Folder
$r = Step $f 'wait' 'Claude' @('-Seconds', '1')
Assert-Test 'research: Claude has nothing to do' ($r.Code -eq 0 -and $r.Text -match 'Новых событий нет') $r.Text
$r = Step $f 'status' 'Codex'
Assert-Test 'research: Codex gets the research text' ($r.Text -match 'Фаза: исследование' -and $r.Text -match 'Research\.md' -and $r.Text -match 'Rules by the code of the design') $r.Text
$r = Step $f 'researched' 'Claude'
Assert-Test 'researched: only Codex' ($r.Code -eq 1 -and $r.Text.Contains('Codex writes the research')) $r.Text
$r = Step $f 'researched' 'Codex'
Assert-Test 'researched: needs Research.md' ($r.Code -eq 1 -and $r.Text -match 'research is missing') $r.Text
Write-Text (Join-Path $f 'Research.md') "# Research`n`n## Факты`n`n- A`n"
$r = Step $f 'researched' 'Codex'
Assert-Test 'researched: needs the questions section' ($r.Code -eq 1 -and $r.Text -match 'Вопросы') $r.Text
Write-Text (Join-Path $f 'Research.md') "# Research`n`n## Факты`n`n- A`n`n## Вопросы`n`n1. Q?`n"
$r = Step $f 'researched' 'Codex'
Assert-Test 'researched: phase research-check' ($r.Code -eq 0 -and (State $f).phase -eq 'research-check') $r.Text
$r = Step $f 'wait' 'Codex' @('-Seconds', '1')
Assert-Test 'research-check: Codex waits' ($r.Text -match 'Новых событий нет') $r.Text
$r = Step $f 'wait' 'Claude' @('-Seconds', '1')
Assert-Test 'research-check: Claude gets the check' ($r.Text -match 'Фаза: проверка исследования' -and $r.Text -match 'ImplStep reviewed') $r.Text
Write-Text (Join-Path $f 'Remarks_Claude.md') "## R1 [важно] Research.md:5 — факт без источника`n`nДобавь источник.`n"
$r = Step $f 'reviewed' 'Claude'
$s = State $f
Assert-Test 'reviewed: phase questions, R1 published' ($r.Code -eq 0 -and $s.phase -eq 'questions' -and 'R1' -in $s.published -and $r.Text -match 'проход ревью DBD') $r.Text
$r = Step $f 'wait' 'Claude' @('-Seconds', '1')
Assert-Test 'questions: Claude waits' ($r.Text -match 'Новых событий нет') $r.Text
$r = Step $f 'status' 'Codex'
Assert-Test 'questions: Codex gets the questions and R1' ($r.Text -match 'Фаза: вопросы' -and $r.Text -match 'дождись меня' -and $r.Text -match 'R1' -and $r.Text -match 'факт без источника') $r.Text
$r = Step $f 'answered' 'Codex'
Assert-Test 'answered: needs -Note' ($r.Code -eq 1 -and $r.Text -match 'Note') $r.Text
$r = Step $f 'answered' 'Codex' @('-Note', 'ответ: вариант A')
Assert-Test 'answered: needs the reply to R1' ($r.Code -eq 1 -and $r.Text -match 'R1') $r.Text
Write-Text (Join-Path $f 'Replies_Codex.md') "## R1: принято — источник добавлен`n"
$r = Step $f 'answered' 'Codex' @('-Note', 'ответ: вариант A')
Assert-Test 'answered: phase write, write text' ($r.Code -eq 0 -and (State $f).phase -eq 'write' -and $r.Text -match 'Фаза: текст DBD' -and $r.Text -match 'ste-lint') $r.Text
$r = Step $f 'pass' 'Claude'
Assert-Test 'pass: only Codex' ($r.Code -eq 1 -and $r.Text -match 'Codex starts') $r.Text
Write-Text (Join-Path $w.Worktree 'DBD-WI01234567.md') "# DBD`n`nText one.`n"
$r = Step $f 'checkpoint' 'Codex' @('-Note', 'черновик')
Assert-Test 'checkpoint in write: saved, no reviewer' ($r.Code -eq 0 -and $r.Text -match 'Точка 1 сохранена' -and $r.Text -notmatch 'проверит') $r.Text
$r = Step $f 'wait' 'Claude' @('-Seconds', '1')
Assert-Test 'write: Claude does not review checkpoints' ($r.Text -match 'Новых событий нет') $r.Text
$r = Step $f 'pass' 'Codex'
$s = State $f
$promptClaude = Join-Path $f 'Review\Pass1_Prompt_Claude.md'
$promptCodex = Join-Path $f 'Review\Pass1_Prompt_Codex.md'
Assert-Test 'pass 1: phase review, two prompts' ($r.Code -eq 0 -and $s.phase -eq 'review' -and @($s.passes).Count -eq 1 -and (Test-Path $promptClaude) -and (Test-Path $promptCodex)) $r.Text
$pc = [IO.File]::ReadAllText($promptClaude); $px = [IO.File]::ReadAllText($promptCodex)
Assert-Test 'pass 1 prompts: prefixes, research, no placeholders, no SINCE' ($pc -match '## S1\.<n>' -and $px -match '## X1\.<n>' -and $pc -match 'Research\.md' -and $pc -match 'Replies_Codex\.md' -and -not (Test-TestPlaceholders $pc) -and -not (Test-TestPlaceholders $px) -and $pc -notmatch 'Изменения с прохода') $pc
Assert-Test 'pass 1: Codex gets its subagent text' ($r.Text -match 'Проход ревью DBD 1' -and $r.Text -match 'spawn_agent' -and $r.Text -match 'Pass1_Prompt_Codex\.md') $r.Text
$r = Step $f 'wait' 'Claude' @('-Seconds', '1')
Assert-Test 'pass 1: Claude gets its subagent text' ($r.Text -match 'Pass1_Prompt_Claude\.md' -and $r.Text -match 'Agent') $r.Text
$r = Step $f 'checkpoint' 'Codex' @('-Note', 'x')
Assert-Test 'checkpoint during a pass: refused' ($r.Code -eq 1 -and $r.Text.Contains('do not change the code until it ends')) $r.Text
Write-Text (Join-Path $f 'Review\Pass1_Codex.md') "Findings`n`n## X1.1 [блокер] DBD-WI01234567.md:3 — неверный путь`n`nИсправь.`n`n## Проверено`n`nВсё.`n"
$r = Step $f 'result' 'Codex'
Assert-Test 'result Codex: waits for Claude' ($r.Code -eq 0 -and $r.Text -match 'блокеров 1' -and (State $f).passes[0].results.Codex.blockers -eq 1) $r.Text
Write-Text (Join-Path $f 'Review\Pass1_Claude.md') "## S1.1 [замечание] DBD-WI01234567.md:3 — длинная фраза`n`n## Проверено`n`nВсё.`n"
$r = Step $f 'result' 'Claude'
$s = State $f
Assert-Test 'result Claude: pass not clean, review stays' ($r.Code -eq 0 -and $s.phase -eq 'review' -and $s.passes[0].results.Claude.blockers -eq 0) $r.Text
$r = Step $f 'status' 'Codex'
Assert-Test 'fix text: counts and replies' ($r.Text -match 'Проход 1 не чистый' -and $r.Text -match 'блокеров 1' -and $r.Text -match 'оставлено' -and $r.Text -match 'проход 2 из 3') $r.Text
$r = Step $f 'wait' 'Claude' @('-Seconds', '1')
Assert-Test 'fix: Claude waits' ($r.Text -match 'Новых событий нет') $r.Text
$r = Step $f 'pass' 'Codex'
Assert-Test 'pass 2: needs replies to X1.1 and S1.1' ($r.Code -eq 1 -and $r.Text -match 'X1\.1' -and $r.Text -match 'S1\.1') $r.Text
Write-Text (Join-Path $f 'Replies_Codex.md') "## R1: принято — источник добавлен`n`n## X1.1: исправлено — путь`n`n## S1.1: оставлено — не мешает`n"
$r = Step $f 'pass' 'Codex'
Assert-Test 'pass 2: the DBD must change' ($r.Code -eq 1 -and $r.Text -match 'did not change') $r.Text
Write-Text (Join-Path $w.Worktree 'DBD-WI01234567.md') "# DBD`n`nText two.`n"
$r = Step $f 'pass' 'Codex'
$p2 = [IO.File]::ReadAllText((Join-Path $f 'Review\Pass2_Prompt_Claude.md'))
Assert-Test 'pass 2: prompt has SINCE and FOCUS' ($r.Code -eq 0 -and $p2 -match 'Изменения с прохода 1' -and $p2 -match 'Это проход 2' -and $p2 -match '## S2\.<n>') $p2
Write-Text (Join-Path $f 'Review\Pass2_Codex.md') "## X2.1 [замечание] DBD-WI01234567.md:3 — можно короче`n`n## Проверено`n`nВсё.`n"
Write-Text (Join-Path $f 'Review\Pass2_Claude.md') "Находок нет.`n`n## Проверено`n`nВсё.`n"
$null = Step $f 'result' 'Claude'
$r = Step $f 'result' 'Codex'
$s = State $f
Assert-Test 'pass 2 clean: phase publish, no limit' ($s.phase -eq 'publish' -and -not $s.design.limit -and $r.Text -match 'Фаза: публикация' -and $r.Text -match 'Проход 2 чистый') $r.Text
$r = Step $f 'wait' 'Claude' @('-Seconds', '1')
Assert-Test 'publish: Claude is done' ($r.Text -match 'Твоя часть работы закончена') $r.Text
$r = Step $f 'publish' 'Codex' @('-PullRequest', 'https://github.com/WiseTechGlobal/Test.Content/pull/12')
$s = State $f
Assert-Test 'publish: phase chunk, chunk text does not wait' ($r.Code -eq 0 -and $s.phase -eq 'chunk' -and $s.design.pullRequest -match '/pull/12' -and $r.Text -match 'Не жди меня' -and $r.Text -notmatch 'дождись меня') $r.Text
$r = Step $f 'wait' 'Claude' @('-Seconds', '1')
Assert-Test 'chunk: Claude is done' ($r.Text -match 'Твоя часть работы закончена') $r.Text
$r = Step $f 'chunked' 'Codex'
Assert-Test 'chunked: needs DesignJob or -Note' ($r.Code -eq 1 -and $r.Text.Contains('DesignJob chunk did not run in this round')) $r.Text
$r = Step $f 'chunked' 'Codex' @('-Note', 'один чанк')
Assert-Test 'chunked: done, summary asked' ($r.Code -eq 0 -and (State $f).phase -eq 'done' -and $r.Text -match 'Summary\.md' -and $r.Text -match 'без блокеров') $r.Text
Write-Text (Join-Path $f 'Summary.md') 'Итог'
$r = Step $f 'summary' 'Codex'
Assert-Test 'summary: final report' ($r.Code -eq 0 -and $r.Text -match 'Работа готова' -and $r.Text -match '/pull/12') $r.Text
$r = Step $f 'status' 'Claude'
Assert-Test 'done: Claude is done' ($r.Text -match 'Твоя часть работы закончена') $r.Text
$journal = [IO.File]::ReadAllText((Join-Path $f 'Journal.md'))
Assert-Test 'journal: research, check, answers, passes, publication' ($journal -match 'исследование' -and $journal -match 'проверка исследования' -and $journal -match 'ответы на вопросы' -and $journal -match 'проход ревью 2' -and $journal -match 'итог прохода ревью 1' -and $journal -match 'публикация DBD') $journal

# ==== Flow 2: the pass limit ====
$w = New-Work 'limit' -Design ([ordered]@{ flow = 2 }) -Phase 'write'
$f = $w.Folder
for ($k = 1; $k -le 3; $k++) {
	Write-Text (Join-Path $w.Worktree 'DBD.md') "# DBD $k`n"
	if ($k -gt 1) { Add-Content -LiteralPath (Join-Path $f 'Replies_Codex.md') "`n## X$($k - 1).1: исправлено — да`n" }
	$r = Step $f 'pass' 'Codex'
	if ($r.Code) { Assert-Test "limit: pass $k" $false $r.Text; break }
	Write-Text (Join-Path $f "Review\Pass$($k)_Codex.md") "## X$k.1 [блокер] DBD.md:1 — нет`n`n## Проверено`n`nВсё.`n"
	Write-Text (Join-Path $f "Review\Pass$($k)_Claude.md") "Находок нет.`n`n## Проверено`n`nВсё.`n"
	$null = Step $f 'result' 'Claude'
	$r = Step $f 'result' 'Codex'
}
$s = State $f
Assert-Test 'limit: after 3 passes, phase publish with limit' ($s.phase -eq 'publish' -and $s.design.limit -and $r.Text -match 'последний проход' -and $r.Text -match 'не прошедшие ревью') $r.Text
$r = Step $f 'publish' 'Codex' @('-PullRequest', 'https://github.com/WiseTechGlobal/Test.Content/pull/13')
Assert-Test 'limit: publish needs the reply to X3.1' ($r.Code -eq 1 -and $r.Text -match 'X3\.1') $r.Text
Add-Content -LiteralPath (Join-Path $f 'Replies_Codex.md') "`n## X3.1: исправлено — да`n"
$r = Step $f 'publish' 'Codex' @('-PullRequest', 'https://github.com/WiseTechGlobal/Test.Content/pull/13')
Assert-Test 'limit: publish passes after the reply' ($r.Code -eq 0 -and (State $f).phase -eq 'chunk') $r.Text

# ==== A design work of an earlier version keeps its phases ====
$w = New-Work 'flow1' -Phase 'implement'
$f = $w.Folder
$r = Step $f 'status' 'Codex'
Assert-Test 'flow 1: Codex gets the old text' ($r.Text -match 'Фаза: разработка DBD' -and $r.Text -match 'Finish with clean review passes') $r.Text
Write-Text (Join-Path $w.Worktree 'DBD.md') "# DBD`n"
$r = Step $f 'checkpoint' 'Codex' @('-Note', 'черновик')
Assert-Test 'flow 1: checkpoint for Claude to review' ($r.Code -eq 0 -and $r.Text -match 'Claude её проверит') $r.Text
$r = Step $f 'wait' 'Claude' @('-Seconds', '1')
Assert-Test 'flow 1: Claude reviews the checkpoint' ($r.Text -match 'поставил точку 1') $r.Text
$null = Step $f 'reviewed' 'Claude' @('-Checkpoint', '1')
$r = Step $f 'pass' 'Claude'
Assert-Test 'flow 1: no review pass' ($r.Code -eq 1 -and $r.Text -match 'this version has no review passes') $r.Text
$r = Step $f 'researched' 'Codex'
Assert-Test 'flow 1: no research step' ($r.Code -eq 1 -and $r.Text.Contains('a design work of an earlier version has no research')) $r.Text
$r = Step $f 'publish' 'Codex' @('-PullRequest', 'https://github.com/WiseTechGlobal/Test.Content/pull/14')
Assert-Test 'flow 1: publish starts loop-claude' ($r.Code -eq 0 -and (State $f).phase -eq 'loop-claude') $r.Text
$s = State $f; $s.phase = 'chunk'; [IO.File]::WriteAllText((Join-Path $f 'impl.json'), (ConvertTo-Json $s -Depth 10))
$r = Step $f 'status' 'Codex'
Assert-Test 'flow 1: chunk waits for the user' ($r.Text -match 'дождись меня') $r.Text
$r = Step $f 'wait' 'Claude' @('-Seconds', '1')
Assert-Test 'flow 1: Claude waits in chunk' ($r.Text -match 'Новых событий нет') $r.Text

# ==== An implementation keeps its review passes ====
$w = New-Work 'impl' -Kind 'impl' -Phase 'implement'
$f = $w.Folder
Write-Text (Join-Path $w.Worktree 'a.cs') "class A {}`n"
$r = Step $f 'pass' 'Claude'
Assert-Test 'impl: Claude starts a pass with Impl review.md' ($r.Code -eq 0 -and (Test-Path (Join-Path $f 'Review\Pass1_Prompt.md')) -and $r.Text -match 'Pass1_Prompt\.md') $r.Text
$r = Step $f 'wait' 'Codex' @('-Seconds', '1')
Assert-Test 'impl: Codex reviews itself' ($r.Text -match 'Проход ревью 1, снимок Claude') $r.Text
Write-Text (Join-Path $f 'Review\Pass1_Codex.md') "Находок нет.`n`n## Проверено`n`nВсё.`n"
Write-Text (Join-Path $f 'Review\Pass1_Claude.md') "Находок нет.`n`n## Проверено`n`nВсё.`n"
$null = Step $f 'result' 'Codex'
$r = Step $f 'result' 'Claude'
$s = State $f
Assert-Test 'impl: clean pass counts in a row' ($s.cleanInRow -eq 1 -and $s.phase -eq 'review') $r.Text

Complete-Test
