# The steps of Common\ImplStep.ps1 for the review passes outside an important implementation: the research check of a
# design work with and without -Important, an implementation of an earlier round (two reviewers), the end of the review
# of a design work after rejected blockers, an implementation with passFlow 2 (weights, trifles, the check of the
# fixes, the confirming pass, the trifles of the last pass), and the requests of changes of the specifications at the
# end of the round, with what Spec.json knows of each specification. See ImplStepHelpers.ps1 for the scratch copy.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
. (Join-Path $PSScriptRoot 'ImplStepHelpers.ps1')
Initialize-ImplStepTest 'ImplStepPasses'
$pair = [ordered]@{ Claude = 'x'; Codex = 'y' }

$case = 'D. important design work: the research check by Fable'
$work = Write-Work 'D' @{ kind = 'design'; phase = 'research'; design = [ordered]@{ flow = 2 }; important = [ordered]@{ flow = 1 } }
Set-Content -LiteralPath (Join-Path $work 'Research.md') -Value "## Источники`nX`n`n## Вопросы`nВопросов нет.`n" -Encoding utf8
$null = Invoke-Step $work @('researched') -Agent Codex -Contains 'Исследование передано'
$prompt = Read-Prompt $work 'ResearchCheck_Prompt.md'
Assert-Test "$case`: the task of the research check" ($prompt.Contains('следующий R1') -and -not (Test-TestPlaceholders $prompt)) $prompt
$null = Invoke-Step $work @('status') -Contains 'model: fable'
$null = Invoke-Step $work @('reviewed') -Contains 'Исследование проверено'

$case = 'E. design work without important: Claude checks the research'
$work = Write-Work 'E' @{ kind = 'design'; phase = 'research'; design = [ordered]@{ flow = 2 }; important = $null }
Set-Content -LiteralPath (Join-Path $work 'Research.md') -Value "## Источники`nX`n`n## Вопросы`nВопросов нет.`n" -Encoding utf8
$null = Invoke-Step $work @('researched') -Agent Codex -Contains 'Исследование передано'
Assert-Test "$case`: no task for a subagent" (-not (Test-Path -LiteralPath (Join-Path $work 'Review\ResearchCheck_Prompt.md'))) ''
$null = Invoke-Step $work @('status') -Contains 'Прочитай постановку'

$case = 'F. ordinary implementation of an earlier round: two reviewers'
$work = Write-Work 'F' @{ phase = 'implement'; important = $null; sessions = $pair }
Set-RepoFile 'd.txt' 'd'
$null = Invoke-Step $work @('pass') -Contains 'Проход ревью 1'
$null = Invoke-Step $work @('status') -Agent Codex -Contains 'Проход ревью 1, снимок Claude'
$null = Invoke-Step $work @('ready') -Expect 1 -Contains 'important implementation'
$prompt = Read-Prompt $work 'Pass1_Prompt.md'
Assert-Test "$case`: the task of a pass has no line of decisions" (-not (Test-TestPlaceholders $prompt) -and -not $prompt.Contains('Решения')) $prompt

$case = 'L. a design pass whose blockers Codex rejected'
Reset-Repo
$work = Write-Work 'L' @{ kind = 'design'; phase = 'write'; design = [ordered]@{ flow = 2 }; important = $null; sessions = $pair }
Set-RepoFile 'dbd.md' '# DBD'
$null = Invoke-Step $work @('pass') -Agent Codex -Contains 'Проход ревью DBD 1'
Write-Result $work 'Pass1_Codex.md' "## X1.1 [блокирующее] dbd.md:1 — x`nT`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Agent Codex -Expect 1 -Contains 'without one weight'
Write-Result $work 'Pass1_Codex.md' "## X1.1 [блокер] dbd.md:1 — ложный`nT`n`n## X1.2 [блокер] dbd.md:1 — верный`nT`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Agent Codex -Contains 'Жди напарника'
Write-Result $work 'Pass1_Claude.md' "## S1.1 [замечание] dbd.md:1 — y`nT`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Agent Claude -Contains 'ImplStep wait'
$null = Invoke-Step $work @('status') -Agent Codex -Contains 'нового прохода не нужно'
Set-Content -LiteralPath (Join-Path $work 'Replies_Codex.md') -Value "## X1.1: отклонено — ложный`n`n## X1.2: исправлено — да`n`n## S1.1: оставлено — нет`n" -Encoding utf8
$null = Invoke-Step $work @('ready') -Agent Codex -Expect 1 -Contains 'did not reject'
Set-Content -LiteralPath (Join-Path $work 'Replies_Codex.md') -Value "## X1.1: отклонено — ложный`n`n## X1.2: отклонено — тоже`n`n## S1.1: оставлено — нет`n" -Encoding utf8
$null = Invoke-Step $work @('ready') -Agent Claude -Expect 1 -Contains 'Codex ends the review'
$null = Invoke-Step $work @('pass') -Agent Codex -Expect 1 -Contains 'ImplStep ready'
$null = Invoke-Step $work @('ready') -Agent Codex -Contains 'ты отклонил с доводами'
$state = Read-WorkState $work
Assert-Test "$case`: the review ends" ($state.phase -eq 'publish' -and $state.design.rejected -eq 1 -and $state.design.rejectedChanged -eq $false) (ConvertTo-Json -Compress $state.design)
$null = Invoke-Step $work @('status') -Agent Claude -Contains 'Твоя часть работы закончена'

$case = 'N. ordinary work with passFlow 2'
Reset-Repo
$work = Write-Work 'N' @{ phase = 'implement'; important = $null; passFlow = 2; sessions = $pair }
Set-RepoFile 'n.txt' 'n'
$null = Invoke-Step $work @('pass') -Contains 'Проход ревью 1'
Write-Result $work 'Pass1_Codex.md' "## X1.1 n.txt:1 — без веса`nT`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Agent Codex -Expect 1 -Contains 'Fix your file'
Write-Result $work 'Pass1_Codex.md' "## X1.1 [важно] n.txt:1 — ошибка`nT`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Agent Codex -Contains 'Жди напарника'
Write-Result $work 'Pass1_Claude.md' "## S1.1 [Мелочь] n.txt:1 — имя`nT`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Contains 'Находки прохода 1'
Add-Replies $work "## X1.1: исправлено — да`n`n## S1.1: исправлено — да`n"
Set-RepoFile 'n.txt' 'n fixed'
$null = Invoke-Step $work @('pass') -Contains 'Проход ревью 2'
$prompt = Read-Prompt $work 'Pass2_Prompt.md'
Assert-Test "$case`: pass 2 checks the fixes, with the files of the findings" ($prompt.Contains('находки и замечания прохода 1') -and $prompt.Contains('Pass1_Codex.md') -and $prompt.Contains('Pass1_Claude.md')) $prompt
$null = Invoke-Step $work @('status') -Agent Codex -Contains 'находки и замечания прохода 1'
Write-Result $work 'Pass2_Codex.md' $noFindings
$null = Invoke-Step $work @('result') -Agent Codex -Contains 'Жди напарника'
Write-Result $work 'Pass2_Claude.md' "## S2.1 [мелочь] n.txt:1 — пробел`nT`n`n## Проверено`nВсё"
$null = Invoke-Step $work @('result') -Contains 'но есть мелочи'
Assert-Test "$case`: a trifle does not reset the clean passes" ((Read-WorkState $work).cleanInRow -eq 1) "$((Read-WorkState $work).cleanInRow)"
Add-Replies $work "## S2.1: исправлено — да`n"
Set-RepoFile 'n.txt' 'n fixed trimmed'
$null = Invoke-Step $work @('pass') -Contains 'Проход ревью 3'
Assert-Test "$case`: pass 3 is a confirming pass" ((Read-Prompt $work 'Pass3_Prompt.md').Contains('подтверждающий')) ''
Write-Result $work 'Pass3_Codex.md' $noFindings
$null = Invoke-Step $work @('result') -Agent Codex -Contains 'Жди напарника'
Write-Result $work 'Pass3_Claude.md' $noFindings
$null = Invoke-Step $work @('result') -Contains '2 чистых прохода ревью подряд'

$case = 'P. the trifles of the last clean pass need replies before the summary'
Reset-Repo
$work = Write-Work 'P' @{ phase = 'implement'; important = $null; passFlow = 2; sessions = $pair }
foreach ($k in 1..2) {
	Set-RepoFile 'p.txt' "p$k"
	$null = Invoke-Step $work @('pass')
	Write-Result $work "Pass$($k)_Codex.md" "## X$k.1 [мелочь] p.txt:1 — t`nT`n`n## Проверено`nВсё"
	$null = Invoke-Step $work @('result') -Agent Codex
	Write-Result $work "Pass$($k)_Claude.md" $noFindings
	$null = Invoke-Step $work @('result') -Contains $(if ($k -eq 1) { 'но есть мелочи' } else { 'Перед итогом разбери мелочи последнего прохода 2' })
	if ($k -eq 1) { Add-Replies $work "## X1.1: исправлено — да`n" }
}
Set-Content -LiteralPath (Join-Path $work 'Summary.md') -Value 'Итог' -Encoding utf8
$null = Invoke-Step $work @('summary') -Expect 1 -Contains 'X2.1'
Add-Replies $work "## X2.1: исправлено — да`n"
$null = Invoke-Step $work @('summary') -Contains 'работа готова'

$case = 'Q. the end of the round gives the requests of changes of the specifications, for the rules of the design documents'
$text = Invoke-Step $work @('status') -Contains 'работа готова'
Assert-Test "$case`: no request, no text" (-not $text.Contains('запросы на правку')) $text
$requests = Join-Path $work 'SpecRequests.md'
Set-Content -LiteralPath $requests -Value "## Q1 Design.md:10 — пробел`nT`n`n## Q2 Design.md:20 — вопрос`nT" -Encoding utf8
$rules = "«Документы дизайна: правки и вопросы авторам» (``$(Join-Path (Split-Path -Parent (Split-Path -Parent $step)) 'Prompts\Design documents.md')``)"
$text = Invoke-Step $work @('status') -Contains 'Есть запросы на правку спецификации: Q1, Q2'
Assert-Test "$case`: without Spec.json, Claude finds the owner, by the rules of the section" ($text.Contains($rules) -and $text.Contains('Чья спецификация и открыт ли её PR, выясни сам.') -and $text.Contains("(``$requests``)")) $text
$specs = @(
	[ordered]@{ url = 'https://github.com/o/Docs/pull/1'; state = 'open'; author = 'me'; own = $true; workFolder = 'C:\works\design' }
	[ordered]@{ url = 'https://github.com/o/Docs/pull/2'; state = 'merged'; author = 'me'; own = $true; workFolder = 'C:\works\old' }
	[ordered]@{ url = 'https://github.com/o/Docs/pull/3'; state = 'open'; author = 'me'; own = $true; workFolder = $null }
	[ordered]@{ url = 'https://github.com/o/Docs/pull/4'; state = 'open'; author = 'peer'; own = $false; workFolder = $null }
	[ordered]@{ url = 'https://github.com/o/Docs/pull/5'; state = $null; author = $null; own = $false; workFolder = $null }
)
Set-Content -LiteralPath (Join-Path $work 'Spec.json') -Value (ConvertTo-Json -InputObject ([ordered]@{ specs = $specs }) -Depth 4) -Encoding utf8
$text = Invoke-Step $work @('status') -Contains $rules
$round = "pull/1 — моя, PR открыт: правки в этот PR вносит новый раунд её дизайн-работы, ``Impl 'C:\works\design' -NewRound -Statement '$requests'``;"
Assert-Test "$case`: an open own specification with a design work gets the new round of that work" ($text.Contains($round)) $text
Assert-Test "$case`: a merged own specification, and an own one without a design work, get no round" ($text.Contains('pull/2 — моя, PR влит;') -and $text.Contains('pull/3 — моя, PR открыт;') -and @([regex]::Matches($text, '-NewRound')).Count -eq 1) $text
Assert-Test "$case`: the specification of another author, with the state of its pull request" ($text.Contains('pull/4 — автор peer, PR открыт;') -and $text.Contains('pull/5 — автор неизвестен, состояние PR неизвестно.')) $text
Assert-Test "$case`: Claude sends nothing itself" ($text.Contains('Ничего не отправляй и ничего не запускай сам.')) $text

Complete-Test
