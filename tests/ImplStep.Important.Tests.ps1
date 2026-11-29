# The steps of Common\ImplStep.ps1 for an important work (Impl -Important): the decisions, their check, the
# confirmation, the review passes of subagents, the acceptance by Fable, the rework, a work that became important after
# its code, the weights of the findings, and the questions of a result. See ImplStepHelpers.ps1 for the scratch copy.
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
$null = Invoke-Step $work @('decided') -Contains 'model: opus'
Assert-Test "$case`: the check of the decisions" ((Read-WorkState $work).phase -eq 'decisions-check' -and (Test-Path -LiteralPath (Join-Path $work 'Review\Check1_Prompt.md'))) ''
$prompt = Read-Prompt $work 'Check1_Prompt.md'
Assert-Test "$case`: the task of the check names the decisions" ($prompt.Contains((Join-Path $work 'Decisions.md')) -and -not (Test-TestPlaceholders $prompt)) $prompt
$null = Invoke-Step $work @('result') -Expect 1 -Contains 'The result of the subagent is missing'
Write-Result $work 'Check1_Opus.md' "## D1.1 [стоит изменить] Подход — проще`nТекст`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Expect 1 -Contains 'has no section "## Мой подход"'
Write-Result $work 'Check1_Opus.md' "## Мой подход`nX`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Expect 1 -Contains 'Находок нет'
Write-Result $work 'Check1_Opus.md' "## Мой подход`nX`n`n## D1.1 [стоит изменить] Подход — проще`nТекст`n`n## D1.2 [мелочь] Контракт — имя`nТекст`n`n**D1.3** лишняя`n`n## Вопросы к пользователю`n1. Вопрос?`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Expect 1 -Contains 'not headings'
Write-Result $work 'Check1_Opus.md' "## Мой подход`nX`n`n## D1.1 [стоит изменить] Подход — проще`nТекст`n`n## D1.2 [мелочь] Контракт — имя`nТекст`n`n## Вопросы к пользователю`n1. Вопрос?`n2. Ещё?`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Contains 'находок 2, из них «стоит изменить» — 1; вопросов ко мне — 2'
$null = Invoke-Step $work @('confirmed', '-Note', 'да') -Expect 1 -Contains 'D1.1, D1.2'
Set-Content -LiteralPath (Join-Path $work 'Replies_Claude.md') -Value "## D1.1: принято — да`n`n## D1.2: отклонено — нет`n" -Encoding utf8
$null = Invoke-Step $work @('confirmed') -Expect 1 -Contains 'Give -Note'
$null = Invoke-Step $work @('recheck', '-Model', 'gpt') -Expect 1 -Contains 'opus or -Model fable'
$null = Invoke-Step $work @('recheck', '-Model', 'fable') -Contains 'model: fable'
Assert-Test "$case`: check 2 names check 1" ((Read-Prompt $work 'Check2_Prompt.md').Contains('Check1_Opus.md')) ''
Write-Result $work 'Check2_Fable.md' "## Мой подход`nX`n`nНаходок нет.`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Contains 'Проверка решений 2 (Fable) готова: находок 0'
$null = Invoke-Step $work @('confirmed', '-Note', 'да, без изменений') -Contains 'Фаза: реализация'
Set-RepoFile 'b.txt' 'two'
$null = Invoke-Step $work @('checkpoint', '-Note', 'b.txt') -Contains 'Точка 1 сохранена'
$null = Invoke-Step $work @('pass') -Contains 'Проход ревью 1'
$prompt = Read-Prompt $work 'Pass1_Prompt.md'
Assert-Test "$case`: the task of a pass has the decisions" ($prompt.Contains('Решения до кода') -and -not (Test-TestPlaceholders $prompt)) $prompt
$null = Invoke-Step $work @('checkpoint', '-Note', 'x') -Expect 1 -Contains 'do not change the code until it ends'
Write-Result $work 'Pass1_Claude.md' "## S1.1 [важно] b.txt:1 — ошибка`nТекст`n`n## S1.2 [мелочь] b.txt:1 — имя`nТекст`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Contains 'Проход 1 не чистый'
$null = Invoke-Step $work @('ready') -Expect 1 -Contains 'S1.1, S1.2'
$null = Invoke-Step $work @('pass') -Expect 1 -Contains 'S1.1, S1.2'
Add-Replies $work "## S1.1: исправлено — да`n`n## S1.2: исправлено — да`n"
$null = Invoke-Step $work @('pass') -Expect 1 -Contains 'did not change'
Set-RepoFile 'b.txt' 'two fixed'
$null = Invoke-Step $work @('pass') -Contains 'Проход ревью 2'
Assert-Test "$case`: pass 2 checks the fixes of pass 1" ((Read-Prompt $work 'Pass2_Prompt.md').Contains('находки прохода 1')) ''
Write-Result $work 'Pass2_Claude.md' "## S2.1 [мелочь] b.txt:1 — пробел`nТекст`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Contains 'Проход 2 чистый'
$null = Invoke-Step $work @('pass') -Expect 1 -Contains 'is clean'
$null = Invoke-Step $work @('ready') -Expect 1 -Contains 'S2.1'
Add-Replies $work "## S2.1: исправлено — да`n"
Set-RepoFile 'b.txt' 'two fixed trimmed'
$null = Invoke-Step $work @('ready') -Contains 'model: fable'
$prompt = Read-Prompt $work 'Acceptance1_Prompt.md'
Assert-Test "$case`: the task of acceptance 1" ($prompt.Contains('Decisions.md') -and -not $prompt.Contains('Прошлая приёмка') -and -not (Test-TestPlaceholders $prompt)) $prompt
Assert-Test "$case`: the snapshot of the acceptance has the fix of the trifle" ((Get-SnapshotFile (Read-WorkState $work).important.acceptances[-1].commit 'b.txt') -eq 'two fixed trimmed') ''
Write-Result $work 'Acceptance1_Fable.md' "## A1.1 [подход] Подход — проще`nТекст`nВидно в решениях: да`n`n## A1.2 [мелочь] b.txt:1 — имя`nТекст`nВидно в решениях: нет`n`n## Вопросы к пользователю`nВопросов нет.`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Contains 'Приёмка 1 готова: находок 2 (подход — 1'
Assert-Test "$case`: one finding was seen in the decisions" ((Read-WorkState $work).important.acceptances[-1].seenInDecisions -eq 1) ''
$null = Invoke-Step $work @('ready') -Expect 1 -Contains 'A1.1, A1.2'
Add-Replies $work "## A1.1: исправлено — да`n`n## A1.2: исправлено — да`n"
Set-RepoFile 'b.txt' 'three'
$null = Invoke-Step $work @('ready') -Expect 1 -Contains 'changed after acceptance 1'
$null = Invoke-Step $work @('pass') -Contains 'Проход ревью 3'
Assert-Test "$case`: pass 3 reviews the changes after the acceptance" ((Read-Prompt $work 'Pass3_Prompt.md').Contains('после приёмки 1')) ''
Write-Result $work 'Pass3_Claude.md' $noFindings
$null = Invoke-Step $work @('result') -Contains 'Проход 3 чистый'
$null = Invoke-Step $work @('ready') -Contains 'Приёмка 2'
Assert-Test "$case`: acceptance 2 names acceptance 1" ((Read-Prompt $work 'Acceptance2_Prompt.md').Contains('Acceptance1_Fable.md')) ''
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
	Write-Result $work "Pass$($k)_Claude.md" "## S$k.1 [блокер] c.txt:1 — x`nT`n`n## Проверено`nВсё"
	$null = Invoke-Step $work @('result') -Contains 'не чистый'
	Add-Replies $work "## S$k.1: исправлено — да`n"
	Set-RepoFile 'c.txt' "c$($k + 1)"
	$null = Invoke-Step $work @('pass') -Contains "Проход ревью $($k + 1)"
}
Write-Result $work 'Pass3_Claude.md' "## S3.1 [важно] c.txt:1 — z`nT`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Contains 'Проход 3 не чистый'
Add-Replies $work "## S3.1: исправлено — да`n"
Set-RepoFile 'c.txt' 'c4'
$null = Invoke-Step $work @('ready') -Expect 1 -Contains 'the code changed after it'
$null = Invoke-Step $work @('pass') -Contains 'Проход ревью 4'
Write-Result $work 'Pass4_Claude.md' $noFindings
$null = Invoke-Step $work @('result') -Contains 'Проход 4 чистый'
$null = Invoke-Step $work @('ready') -Contains 'Приёмка 1'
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
Write-Result $work 'Acceptance1_Fable.md' "## A1.1 [мелочь] a.txt:1 — x`nT`nВидно в решениях: да`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Contains 'вопросы раздела «Вопросы» решений'
$acceptances = @((Read-WorkState $work).important.acceptances)
Assert-Test "$case`: «seen in the decisions» does not count after the code" ($acceptances.Count -eq 1 -and $acceptances[0].resultAt -and $null -eq $acceptances[0].seenInDecisions) (ConvertTo-Json -Compress -Depth 4 $acceptances)

$case = 'G. rejected findings, weights, a question without a number'
Reset-Repo
$work = Write-Work 'G' @{ phase = 'implement'; important = $ordinaryImportant }
Set-RepoFile 'e.txt' 'e'
$null = Invoke-Step $work @('pass') -Contains 'Проход ревью 1'
Write-Result $work 'Pass1_Claude.md' "## S1.1 e.txt:1 — без веса`nT`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Expect 1 -Contains 'without one weight'
Write-Result $work 'Pass1_Claude.md' "## S1.1 [важное] e.txt:1 — другое слово`nT`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Expect 1 -Contains 'without one weight'
Write-Result $work 'Pass1_Claude.md' "## S1.1 [важно] e.txt:1 — ложная`nT`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Contains 'без нового прохода выполни'
Add-Replies $work "## S1.1: отклонено — находка ложная`n"
$null = Invoke-Step $work @('pass') -Expect 1 -Contains 'call ImplStep ready'
$null = Invoke-Step $work @('ready') -Contains 'Приёмка 1'
Write-Result $work 'Acceptance1_Fable.md' "Находок нет.`n`n## Вопросы к пользователю`n- Делать ли X сейчас?`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Contains 'вопросов ко мне — 1'
Assert-Test "$case`: a question keeps the round open" ((Read-WorkState $work).phase -eq 'rework') "$((Read-WorkState $work).phase)"

$case = 'H. a pass that is not clean and a changed code need a new pass'
Reset-Repo
$work = Write-Work 'H' @{ phase = 'implement'; important = $ordinaryImportant }
Set-RepoFile 'f.txt' 'f'
$null = Invoke-Step $work @('pass') -Contains 'Проход ревью 1'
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
Write-Result $work 'Check1_Opus.md' "## Мой подход`nX`n`nНаходок нет.`n`n## Вопросы к пользователю`n1. Делать ли X?`n- Вариант А`n- Вариант Б`n- Совет: А`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Contains 'вопросов ко мне — 1'

Complete-Test
