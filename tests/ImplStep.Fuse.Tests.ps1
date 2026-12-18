# The fuse of the review passes of Common\ImplStep.ps1: from the 10th pass, a pass with an important finding stops the
# round of an important work and of an implementation with passFlow 2, and a clean 10th pass does not. See
# ImplStepHelpers.ps1 for the scratch copy.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
. (Join-Path $PSScriptRoot 'ImplStepHelpers.ps1')
Initialize-ImplStepTest 'ImplStepFuse'
$pair = [ordered]@{ Claude = 'x'; Codex = 'y' }

$case = 'M. the fuse of an important work'
$work = Write-Work 'M' @{ phase = 'implement'; important = $ordinaryImportant }
# Only Codex has an important finding: it keeps a pass from being clean as a finding of the subagent does.
$texts = @(Invoke-Passes $work 'm.txt' 10 { param($k) "## X$k.1 [важно] m.txt:1 — x`nT`n`n## Проверено`nВсё" } { param($k) $noFindings })
Assert-Test "$case`: 10 passes with important findings of Codex stop the round" ((Read-WorkState $work).phase -eq 'stopped' -and $texts[-1].Contains('важные находки остаются')) $texts[-1]

$case = 'O. the fuse of an ordinary work with passFlow 2'
Reset-Repo
$work = Write-Work 'O' @{ phase = 'implement'; important = $null; passFlow = 2; sessions = $pair }
$texts = @(Invoke-Passes $work 'o.txt' 10 { param($k) $noFindings } { param($k) "## S$k.1 [важно] o.txt:1 — x`nT`n`n## Проверено`nВсё" })
Assert-Test "$case`: 10 passes with important findings stop the round" ((Read-WorkState $work).phase -eq 'stopped' -and $texts[-1].Contains('важные находки остаются')) $texts[-1]

$case = 'Q. a clean 10th pass does not stop an ordinary round'
Reset-Repo
$work = Write-Work 'Q' @{ phase = 'implement'; important = $null; passFlow = 2; sessions = $pair }
$null = Invoke-Passes $work 'q.txt' 10 { param($k) $noFindings } { param($k) if ($k -le 9) { "## S$k.1 [важно] q.txt:1 — x`nT`n`n## Проверено`nВсё" } else { $noFindings } }
Assert-Test "$case`: the round goes on after a clean 10th pass" ((Read-WorkState $work).phase -eq 'review') "$((Read-WorkState $work).phase)"
Set-RepoFile 'q.txt' 'q 11'
$null = Invoke-Step $work @('pass')
Write-Result $work 'Pass11_Codex.md' $noFindings
$null = Invoke-Step $work @('result') -Agent Codex
Write-Result $work 'Pass11_Claude.md' $noFindings
$null = Invoke-Step $work @('result') -Contains '2 чистых прохода ревью подряд'
Assert-Test "$case`: the confirming pass ends the round" ((Read-WorkState $work).phase -eq 'done') "$((Read-WorkState $work).phase)"

Complete-Test
