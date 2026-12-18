# The steps of Common\ImplStep.ps1 for an important work (Impl -Important): the decisions, their check, the
# confirmation, the review passes of subagents, the acceptance by Fable, the rework, a work that became important after
# its code, the weights of the findings, and the questions of a result. Codex checks next to each subagent: its tasks,
# its results in each order, its findings, a check without Codex (nocodex), and an entry of an earlier version without
# a part of Codex. See ImplStepHelpers.ps1 for the scratch copy.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
. (Join-Path $PSScriptRoot 'ImplStepHelpers.ps1')
Initialize-ImplStepTest 'ImplStepImportant'

$case = 'A. important work, the whole round'
$work = Write-Work 'A'
$null = Invoke-Step $work @('status') -Contains 'Фаза: решения до кода'
$null = Invoke-Step $work @('status') -Agent Codex -Contains 'Codex не участвует'
$null = Invoke-Step $work @('decided') -Expect 1 -Contains 'The decisions is missing'
Set-Content -LiteralPath (Join-Path $work 'Decisions.md') -Value "## Границы`nB`n" -Encoding utf8
$null = Invoke-Step $work @('decided') -Expect 1 -Contains 'has no sections'
Set-Content -LiteralPath (Join-Path $work 'Decisions.md') -Value $sections -Encoding utf8
$text = Invoke-Step $work @('decided') -Contains 'model: opus, effort: xhigh'
Assert-Test "$case`: the step tells Claude to start Codex in the background" ($text.Contains('ImplCheck.ps1') -and $text.Contains('Codex (effort xhigh)') -and $text.Contains('run_in_background')) $text
Assert-Test "$case`: the check of the decisions" ((Read-WorkState $work).phase -eq 'decisions-check' -and (Test-Path -LiteralPath (Join-Path $work 'Review\Check1_Prompt.md'))) ''
Assert-Test "$case`: the check has the part of Codex" ((Read-WorkState $work).important.checks[-1].codex.effort -eq 'xhigh') ''
$prompt = Read-Prompt $work 'Check1_Prompt.md'
Assert-Test "$case`: the task of the check names the decisions" ($prompt.Contains((Join-Path $work 'Decisions.md')) -and $prompt.Contains('## D1.<n>') -and $prompt.Contains('Check1_Opus.md') -and -not (Test-TestPlaceholders $prompt)) $prompt
$prompt = Read-Prompt $work 'Check1_Prompt_Codex.md'
Assert-Test "$case`: the task of Codex has its own file and IDs" ($prompt.Contains('## DX1.<n>') -and $prompt.Contains('Check1_Codex.md') -and $prompt.Contains('Check1_tmp_Codex') -and -not $prompt.Contains('Check1_Opus.md') -and -not (Test-TestPlaceholders $prompt)) $prompt
$null = Invoke-Step $work @('result') -Expect 1 -Contains 'The result of the subagent is missing'
$null = Invoke-Step $work @('result') -Agent Codex -Expect 1 -Contains 'The result of Codex is missing'
$null = Add-CodexResult $work 'Check1' "## Мой подход`nX`n`n## D1.1 [стоит изменить] Подход — иначе`nТекст`n`n## Проверено`nВсё" -Expect 1 -Contains 'no finding "## DX1.<n>'
$null = Add-CodexResult $work 'Check1' "## Мой подход`nX`n`n## DX1.1 [стоит изменить] Подход — иначе`nТекст`n`n## Вопросы к пользователю`nВопросов нет.`n`n## Проверено`nВсё" -Contains 'Итог Codex принят'
Assert-Test "$case`: the result of Codex does not end the check" ((Read-WorkState $work).phase -eq 'decisions-check' -and (Read-WorkState $work).important.checks[-1].codex.findings -eq 1) ''
$null = Invoke-Step $work @('result') -Agent Codex -Expect 1 -Contains 'has the result of Codex already'
Write-Result $work 'Check1_Opus.md' "## D1.1 [стоит изменить] Подход — проще`nТекст`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Expect 1 -Contains 'has no section "## Мой подход"'
Write-Result $work 'Check1_Opus.md' "## Мой подход`nX`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Expect 1 -Contains 'Находок нет'
Write-Result $work 'Check1_Opus.md' "## Мой подход`nX`n`n## D1.1 [стоит изменить] Подход — проще`nТекст`n`n## D1.2 [мелочь] Контракт — имя`nТекст`n`n**D1.3** лишняя`n`n## Вопросы к пользователю`n1. Вопрос?`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Expect 1 -Contains 'not headings'
Write-Result $work 'Check1_Opus.md' "## Мой подход`nX`n`n## D1.1 [стоит изменить] Подход — проще`nТекст`n`n## D1.2 [мелочь] Контракт — имя`nТекст`n`n## Вопросы к пользователю`n1. Вопрос?`n2. Ещё?`n`n## Проверено`nВсё"
$text = Invoke-Step $work @('result') -Contains 'находок 2, из них «стоит изменить» — 1; вопросов ко мне — 2'
Assert-Test "$case`: the confirmation has the result of Codex" ($text.Contains('Codex: находок 1, из них «стоит изменить» — 1; вопросов ко мне — 0') -and $text.Contains('Check1_Codex.md') -and $text.Contains('## DX1.<n>')) $text
$null = Invoke-Step $work @('confirmed', '-Note', 'да') -Expect 1 -Contains 'D1.1, D1.2, DX1.1'
Set-Content -LiteralPath (Join-Path $work 'Replies_Claude.md') -Value "## D1.1: принято — да`n`n## D1.2: отклонено — нет`n" -Encoding utf8
$null = Invoke-Step $work @('confirmed', '-Note', 'да') -Expect 1 -Contains 'first (## <id>: <decision> — <text>): DX1.1.'
Add-Replies $work "## DX1.1: отклонено — нет`n"
$null = Invoke-Step $work @('confirmed') -Expect 1 -Contains 'Give -Note'
$null = Invoke-Step $work @('recheck', '-Model', 'gpt') -Expect 1 -Contains 'opus or -Model fable'
$null = Invoke-Step $work @('recheck', '-Model', 'fable') -Contains 'model: fable'
Assert-Test "$case`: check 2 names the results of check 1" ((Read-Prompt $work 'Check2_Prompt.md').Contains('Check1_Opus.md') -and (Read-Prompt $work 'Check2_Prompt_Codex.md').Contains('Check1_Codex.md')) ''
# The subagent ends first: the check waits for Codex, which works, and then for a new start of Codex.
Write-Result $work 'Check2_Fable.md' "## Мой подход`nX`n`nНаходок нет.`n`n## Проверено`nВсё"
$run = Set-CodexRun $work 'Check2' 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
$null = Invoke-Step $work @('result') -Contains 'Итог субагента принят. Codex ещё проверяет'
$null = Invoke-Step $work @('result') -Expect 1 -Contains 'has the result of the subagent already'
$null = Invoke-Step $work @('status') -Contains 'Codex проверяет.'
$null = Invoke-Step $work @('wait', '-Seconds', '1') -Contains 'Новых событий нет'
$null = Invoke-Step $work @('nocodex', '-Note', 'нет') -Expect 1 -Contains 'The check by Codex runs'
Remove-Item -LiteralPath $run
$text = Invoke-Step $work @('status') -Contains 'итога Codex нет, и его команда не работает'
Assert-Test "$case`: the step gives the command of Codex again, and the way without Codex" ($text.Contains('ImplCheck.ps1') -and $text.Contains('ImplStep nocodex') -and $text.Contains('Check2_Codex.log')) $text
$run = Set-CodexRun $work 'Check2' 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
$null = Add-CodexResult $work 'Check2' -Contains 'Итог Codex принят'
Remove-Item -LiteralPath $run
Assert-Test "$case`: the result of Codex ends the check, with its session" ((Read-WorkState $work).phase -eq 'confirm' -and (Read-WorkState $work).important.checks[-1].codex.session -eq 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee') ''
$null = Invoke-Step $work @('status') -Contains 'Проверка решений 2 (Fable) готова: находок 0'
$null = Invoke-Step $work @('confirmed', '-Note', 'да, без изменений') -Contains 'Фаза: реализация'
Set-RepoFile 'b.txt' 'two'
$null = Invoke-Step $work @('checkpoint', '-Note', 'b.txt') -Contains 'Точка 1 сохранена'
$null = Invoke-Step $work @('pass') -Contains 'Проход ревью 1'
$prompt = Read-Prompt $work 'Pass1_Prompt.md'
Assert-Test "$case`: the task of a pass has the decisions" ($prompt.Contains('Решения до кода') -and $prompt.Contains('## S1.<n>') -and -not (Test-TestPlaceholders $prompt)) $prompt
$prompt = Read-Prompt $work 'Pass1_Prompt_Codex.md'
Assert-Test "$case`: the task of Codex for a pass" ($prompt.Contains('## X1.<n>') -and $prompt.Contains('Pass1_Codex.md') -and -not (Test-TestPlaceholders $prompt)) $prompt
$null = Invoke-Step $work @('checkpoint', '-Note', 'x') -Expect 1 -Contains 'do not change the code until it ends'
Write-Result $work 'Pass1_Claude.md' "## S1.1 [важно] b.txt:1 — ошибка`nТекст`n`n## S1.2 [мелочь] b.txt:1 — имя`nТекст`n`n## Проверено`nВсё"
$null = Add-CodexResult $work 'Pass1' "## X1.1 [мелочь] b.txt:1 — стиль`nТекст`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('checkpoint', '-Note', 'x') -Expect 1 -Contains 'do not change the code until it ends'
$null = Invoke-Step $work @('result') -Contains 'Проход 1 не чистый: блокеров и важных находок — 1, всего находок — 3'
$null = Invoke-Step $work @('result') -Expect 1 -Contains 'Pass1 has its results already'
$null = Invoke-Step $work @('ready') -Expect 1 -Contains 'S1.1, S1.2, X1.1'
$null = Invoke-Step $work @('pass') -Expect 1 -Contains 'S1.1, S1.2, X1.1'
Add-Replies $work "## S1.1: исправлено — да`n`n## S1.2: исправлено — да`n`n## X1.1: исправлено — да`n"
$null = Invoke-Step $work @('pass') -Expect 1 -Contains 'did not change'
Set-RepoFile 'b.txt' 'two fixed'
$null = Invoke-Step $work @('pass') -Contains 'Проход ревью 2'
Assert-Test "$case`: pass 2 checks the fixes of pass 1" ((Read-Prompt $work 'Pass2_Prompt.md').Contains('находки прохода 1') -and (Read-Prompt $work 'Pass2_Prompt.md').Contains('Pass1_Codex.md')) ''
$null = Add-CodexResult $work 'Pass2'
Write-Result $work 'Pass2_Claude.md' "## S2.1 [мелочь] b.txt:1 — пробел`nТекст`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Contains 'Проход 2 чистый'
$null = Invoke-Step $work @('pass') -Expect 1 -Contains 'is clean'
$null = Invoke-Step $work @('ready') -Expect 1 -Contains 'S2.1'
Add-Replies $work "## S2.1: исправлено — да`n"
Set-RepoFile 'b.txt' 'two fixed trimmed'
$null = Invoke-Step $work @('ready') -Contains 'model: fable'
$null = Invoke-Step $work @('status') -Contains 'Codex (effort max)'
$prompt = Read-Prompt $work 'Acceptance1_Prompt.md'
Assert-Test "$case`: the task of acceptance 1" ($prompt.Contains('Decisions.md') -and $prompt.Contains('## A1.<n>') -and -not $prompt.Contains('Прошлая приёмка') -and -not (Test-TestPlaceholders $prompt)) $prompt
$prompt = Read-Prompt $work 'Acceptance1_Prompt_Codex.md'
Assert-Test "$case`: the task of Codex for acceptance 1" ($prompt.Contains('## AX1.<n>') -and $prompt.Contains('Acceptance1_Codex.md') -and -not (Test-TestPlaceholders $prompt)) $prompt
Assert-Test "$case`: Codex accepts with the effort max" ((Read-WorkState $work).important.acceptances[-1].codex.effort -eq 'max') ''
Assert-Test "$case`: the snapshot of the acceptance has the fix of the trifle" ((Get-SnapshotFile (Read-WorkState $work).important.acceptances[-1].commit 'b.txt') -eq 'two fixed trimmed') ''
Write-Result $work 'Acceptance1_Fable.md' "## A1.1 [подход] Подход — проще`nТекст`nВидно в решениях: да`n`n## A1.2 [мелочь] b.txt:1 — имя`nТекст`nВидно в решениях: нет`n`n## Вопросы к пользователю`nВопросов нет.`n`n## Проверено`nВсё"
$null = Add-CodexResult $work 'Acceptance1' "## AX1.1 [стоит изменить] b.txt:1 — проще`nТекст`nВидно в решениях: нет`n`n## Вопросы к пользователю`nВопросов нет.`n`n## Проверено`nВсё"
$text = Invoke-Step $work @('result') -Contains 'Приёмка 1 готова: находок 2 (подход — 1'
Assert-Test "$case`: the rework has the result of Codex" ($text.Contains('Codex: находок 1 (подход — 0, «стоит изменить» — 1), вопросов ко мне — 0') -and $text.Contains('## AX1.<n>')) $text
Assert-Test "$case`: one finding was seen in the decisions" ((Read-WorkState $work).important.acceptances[-1].seenInDecisions -eq 1 -and (Read-WorkState $work).important.acceptances[-1].codex.seenInDecisions -eq 0) ''
$null = Invoke-Step $work @('ready') -Expect 1 -Contains 'A1.1, A1.2, AX1.1'
Add-Replies $work "## A1.1: исправлено — да`n`n## A1.2: исправлено — да`n`n## AX1.1: исправлено — да`n"
Set-RepoFile 'b.txt' 'three'
$null = Invoke-Step $work @('ready') -Expect 1 -Contains 'changed after acceptance 1'
$null = Invoke-Step $work @('pass') -Contains 'Проход ревью 3'
Assert-Test "$case`: pass 3 reviews the changes after the acceptance" ((Read-Prompt $work 'Pass3_Prompt.md').Contains('после приёмки 1')) ''
Write-Result $work 'Pass3_Claude.md' $noFindings
$null = Add-CodexResult $work 'Pass3'
$null = Invoke-Step $work @('result') -Contains 'Проход 3 чистый'
$null = Invoke-Step $work @('ready') -Contains 'Приёмка 2'
Assert-Test "$case`: acceptance 2 names the results of acceptance 1" ((Read-Prompt $work 'Acceptance2_Prompt.md').Contains('Acceptance1_Fable.md') -and (Read-Prompt $work 'Acceptance2_Prompt.md').Contains('Acceptance1_Codex.md')) ''
$null = Add-CodexResult $work 'Acceptance2'
Write-Result $work 'Acceptance2_Fable.md' "Находок нет.`n`n## Вопросы к пользователю`nВопросов нет.`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Contains 'ImplUsage.ps1'
$null = Invoke-Step $work @('status') -Contains 'Приёмок: 2 из 2'
Set-Content -LiteralPath (Join-Path $work 'Summary.md') -Value 'Итог' -Encoding utf8
$null = Invoke-Step $work @('summary') -Contains 'Шаблон сам не меняй'

$case = 'B. rework without changes ends the round'
Reset-Repo
$work = Write-Work 'B' @{ phase = 'implement'; important = $ordinaryImportant }
$null = Invoke-Step $work @('status') -Contains 'Решений в этом раунде нет'
Set-RepoFile 'c.txt' 'c'
$null = Invoke-Step $work @('pass') -Contains 'Проход ревью 1'
foreach ($k in 1..2) {
	$null = Add-CodexResult $work "Pass$k"
	Write-Result $work "Pass$($k)_Claude.md" "## S$k.1 [блокер] c.txt:1 — x`nT`n`n## Проверено`nВсё"
	$null = Invoke-Step $work @('result') -Contains 'не чистый'
	Add-Replies $work "## S$k.1: исправлено — да`n"
	Set-RepoFile 'c.txt' "c$($k + 1)"
	$null = Invoke-Step $work @('pass') -Contains "Проход ревью $($k + 1)"
}
$null = Add-CodexResult $work 'Pass3'
Write-Result $work 'Pass3_Claude.md' "## S3.1 [важно] c.txt:1 — z`nT`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Contains 'Проход 3 не чистый'
Add-Replies $work "## S3.1: исправлено — да`n"
Set-RepoFile 'c.txt' 'c4'
$null = Invoke-Step $work @('ready') -Expect 1 -Contains 'the code changed after it'
$null = Invoke-Step $work @('pass') -Contains 'Проход ревью 4'
$null = Add-CodexResult $work 'Pass4'
Write-Result $work 'Pass4_Claude.md' $noFindings
$null = Invoke-Step $work @('result') -Contains 'Проход 4 чистый'
$null = Invoke-Step $work @('ready') -Contains 'Приёмка 1'
$null = Add-CodexResult $work 'Acceptance1'
Write-Result $work 'Acceptance1_Fable.md' "## A1.1 [стоит изменить] c.txt:1 — x`nT`nВидно в решениях: нет`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Contains 'Приёмка 1 готова'
Add-Replies $work "## A1.1: отклонено — нет`n"
$null = Invoke-Step $work @('pass') -Expect 1 -Contains 'did not change after acceptance'
$null = Invoke-Step $work @('ready') -Contains 'Раунд 1 готов'

$case = 'C. a finished round became important'
Reset-Repo
$work = Write-Work 'C' @{ important = [ordered]@{ flow = 1; decisions = $true; retro = 'finished'; checks = @(); acceptances = @() } }
$null = Invoke-Step $work @('status') -Contains 'после кода'
Set-Content -LiteralPath (Join-Path $work 'Decisions.md') -Value $sections -Encoding utf8
$null = Invoke-Step $work @('decided') -Contains 'Приёмка 1'
Assert-Test "$case`: the acceptance knows the decisions came after the code" ((Read-Prompt $work 'Acceptance1_Prompt.md').Contains('записал их после кода')) ''
$null = Add-CodexResult $work 'Acceptance1'
Write-Result $work 'Acceptance1_Fable.md' "## A1.1 [мелочь] a.txt:1 — x`nT`nВидно в решениях: да`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Contains 'вопросы раздела «Вопросы» решений'
$acceptances = @((Read-WorkState $work).important.acceptances)
Assert-Test "$case`: «seen in the decisions» does not count after the code" ($acceptances.Count -eq 1 -and $acceptances[0].resultAt -and $null -eq $acceptances[0].seenInDecisions) (ConvertTo-Json -Compress -Depth 4 $acceptances)

$case = 'G. rejected findings, weights, a question without a number'
Reset-Repo
$work = Write-Work 'G' @{ phase = 'implement'; important = $ordinaryImportant }
Set-RepoFile 'e.txt' 'e'
$null = Invoke-Step $work @('pass') -Contains 'Проход ревью 1'
$null = Add-CodexResult $work 'Pass1' "## X1.1 e.txt:1 — без веса`nT`n`n## Проверено`nВсё" -Expect 1 -Contains 'without one weight'
$null = Add-CodexResult $work 'Pass1'
Write-Result $work 'Pass1_Claude.md' "## S1.1 e.txt:1 — без веса`nT`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Expect 1 -Contains 'without one weight'
Write-Result $work 'Pass1_Claude.md' "## S1.1 [важное] e.txt:1 — другое слово`nT`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Expect 1 -Contains 'without one weight'
Write-Result $work 'Pass1_Claude.md' "## S1.1 [важно] e.txt:1 — ложная`nT`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Contains 'без нового прохода выполни'
Add-Replies $work "## S1.1: отклонено — находка ложная`n"
$null = Invoke-Step $work @('pass') -Expect 1 -Contains 'call ImplStep ready'
$null = Invoke-Step $work @('ready') -Contains 'Приёмка 1'
$null = Add-CodexResult $work 'Acceptance1'
Write-Result $work 'Acceptance1_Fable.md' "Находок нет.`n`n## Вопросы к пользователю`n- Делать ли X сейчас?`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Contains 'вопросов ко мне — 1'
Assert-Test "$case`: a question keeps the round open" ((Read-WorkState $work).phase -eq 'rework') "$((Read-WorkState $work).phase)"

$case = 'H. a pass that is not clean and a changed code need a new pass'
Reset-Repo
$work = Write-Work 'H' @{ phase = 'implement'; important = $ordinaryImportant }
Set-RepoFile 'f.txt' 'f'
$null = Invoke-Step $work @('pass') -Contains 'Проход ревью 1'
$null = Add-CodexResult $work 'Pass1'
Write-Result $work 'Pass1_Claude.md' "## S1.1 [блокер] f.txt:1 — x`nT`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Contains 'не чистый'
Add-Replies $work "## S1.1: исправлено — да`n"
Set-RepoFile 'f.txt' 'f2'
$null = Invoke-Step $work @('ready') -Expect 1 -Contains 'the code changed after it'

$case = 'I. rejected serious findings and a fixed trifle end the stage'
Reset-Repo
$work = Write-Work 'I' @{ phase = 'implement'; important = $ordinaryImportant }
Set-RepoFile 'g.txt' 'g'
$null = Invoke-Step $work @('pass') -Contains 'Проход ревью 1'
$null = Add-CodexResult $work 'Pass1'
Write-Result $work 'Pass1_Claude.md' "## S1.1 [важно] g.txt:1 — ложная`nT`n`n## S1.2 [мелочь] g.txt:1 — верная`nT`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Contains 'без нового прохода выполни'
Add-Replies $work "## S1.1: отклонено — ложная`n`n## S1.2: исправлено — да`n"
Set-RepoFile 'g.txt' 'g fixed'
$null = Invoke-Step $work @('ready') -Contains 'Приёмка 1'
Assert-Test "$case`: the snapshot of the acceptance has the fix of the trifle" ((Get-SnapshotFile (Read-WorkState $work).important.acceptances[-1].commit 'g.txt') -eq 'g fixed') ''

$case = 'J. a merge of the base branch stays out of the acceptance'
$repo2 = New-TestRepository (Join-Path $root 'repo2') -Branch 'master'
$base2 = (Invoke-TestGit -C $repo2 rev-parse HEAD | Select-Object -First 1).Trim()
$null = Invoke-TestGit -C $repo2 checkout -q -b work
Set-RepoFile 'w.txt' 'work' $repo2
$null = Invoke-TestGit -C $repo2 add -A
$null = Invoke-TestGit -C $repo2 commit -q -m work
$null = Invoke-TestGit -C $repo2 checkout -q master
Set-RepoFile 'master.txt' (1..50 -join "`n") $repo2
$null = Invoke-TestGit -C $repo2 add -A
$null = Invoke-TestGit -C $repo2 commit -q -m master
$null = Invoke-TestGit -C $repo2 checkout -q work
$null = Invoke-TestGit -C $repo2 merge -q --no-ff -m merge master
# The case needs the merge: the branch has the file of master through a merge commit.
Assert-Test "$case`: the branch merged master" ((@(Invoke-TestGit -C $repo2 rev-list --merges --count HEAD) -join '') -eq '1' -and (Test-Path -LiteralPath (Join-Path $repo2 'master.txt'))) ''
$work = Write-Work 'J' @{ worktree = $repo2; branch = 'work'; base = [ordered]@{ ref = 'master'; commit = $base2 }; important = [ordered]@{ flow = 1; decisions = $true; retro = 'finished'; checks = @(); acceptances = @() } }
$null = Invoke-Step $work @('status') -Contains 'после кода'
Set-Content -LiteralPath (Join-Path $work 'Decisions.md') -Value $sections -Encoding utf8
$null = Invoke-Step $work @('decided') -Contains 'Приёмка 1'
$prompt = Read-Prompt $work 'Acceptance1_Prompt.md'
Assert-Test "$case`: the diff has only the work" ($prompt -match '1 file changed, 1 insertion' -and $prompt -notmatch 'master\.txt') $prompt

$case = 'K. variants below a numbered question'
$work = Write-Work 'K' @{ worktree = $repo2; branch = 'work'; base = [ordered]@{ ref = 'master'; commit = $base2 } }
Set-Content -LiteralPath (Join-Path $work 'Decisions.md') -Value $sections -Encoding utf8
$null = Invoke-Step $work @('decided') -Contains 'model: opus'
$null = Add-CodexResult $work 'Check1'
Write-Result $work 'Check1_Opus.md' "## Мой подход`nX`n`nНаходок нет.`n`n## Вопросы к пользователю`n1. Делать ли X?`n- Вариант А`n- Вариант Б`n- Совет: А`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Contains 'вопросов ко мне — 1'

$case = 'R. a blocker of Codex, and an acceptance without Codex'
Reset-Repo
$work = Write-Work 'R' @{ phase = 'implement'; important = $ordinaryImportant }
Set-RepoFile 'r.txt' 'r'
$null = Invoke-Step $work @('pass') -Contains 'Проход ревью 1'
Write-Result $work 'Pass1_Claude.md' $noFindings
$null = Invoke-Step $work @('result') -Contains 'итога Codex нет, и его команда не работает'
$null = Invoke-Step $work @('ready') -Expect 1 -Contains 'runs still'
$null = Add-CodexResult $work 'Pass1' "## X1.1 [блокер] r.txt:1 — ложная`nT`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('status') -Contains 'Проход 1 не чистый: блокеров и важных находок — 1, всего находок — 1'
$null = Invoke-Step $work @('ready') -Expect 1 -Contains 'X1.1'
Add-Replies $work "## X1.1: отклонено — находка ложная`n"
$null = Invoke-Step $work @('ready') -Contains 'Приёмка 1'
Write-Result $work 'Acceptance1_Fable.md' $noFindings
$null = Invoke-Step $work @('result') -Contains 'итога Codex нет, и его команда не работает'
$null = Invoke-Step $work @('nocodex') -Expect 1 -Contains 'Give -Note'
# A file of Codex that the steps did not take does not count after nocodex.
Write-Result $work 'Acceptance1_Codex.md' "## AX1.1 [подход] r.txt:1 — не принято`nT"
$null = Invoke-Step $work @('nocodex', '-Note', 'у Codex нет квоты, пользователь решил идти без него') -Contains 'Раунд 1 готов'
$acceptance = (Read-WorkState $work).important.acceptances[-1]
Assert-Test "$case`: the acceptance went on without Codex" ($acceptance.codex.skipped -eq $true -and $acceptance.codex.note -match 'квоты' -and (Read-WorkState $work).phase -eq 'done') (ConvertTo-Json -Compress -Depth 4 $acceptance)
$null = Invoke-Step $work @('nocodex', '-Note', 'x') -Expect 1 -Contains 'not possible now'

$case = 'S. an entry of an earlier version has no part of Codex'
$work = Write-Work 'S' @{ phase = 'decisions-check'; important = [ordered]@{ flow = 1; decisions = $true; retro = $null; checks = @([ordered]@{ n = 1; model = 'opus'; at = '2026-12-01T00:00:00Z' }); acceptances = @() } }
$null = New-Item -ItemType Directory -Force (Join-Path $work 'Review')
$text = Invoke-Step $work @('status') -Contains 'model: opus'
Assert-Test "$case`: only the subagent checks" (-not $text.Contains('ImplCheck.ps1')) $text
$null = Invoke-Step $work @('result') -Agent Codex -Expect 1 -Contains 'has no part of Codex'
$null = Invoke-Step $work @('nocodex', '-Note', 'x') -Expect 1 -Contains 'has no part of Codex'
Write-Result $work 'Check1_Opus.md' "## Мой подход`nX`n`nНаходок нет.`n`n## Проверено`nВсё"
$text = Invoke-Step $work @('result') -Contains 'Проверка решений 1 (Opus) готова: находок 0'
Assert-Test "$case`: the confirmation names no Codex" (-not $text.Contains('Codex:') -and -not $text.Contains('DX1')) $text

Complete-Test
