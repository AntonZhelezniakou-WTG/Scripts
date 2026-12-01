# Common\AnswerResult.ps1: the check of an answer file of AspectReview -Questions (its form, the sources and their
# fields, one answer for each thread), the state of the files of two agents (one line when they answer the same places,
# the differences), the lines Answers and Action of the top pane, the actions by their names and keys, and the arguments
# of FinishAnswers. A scratch folder of a run; the test loads the script into its own process.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'AnswerResult'
$null = Set-TestEnvironment $root
. (Join-Path $testScripts 'Common\PaneLinks.ps1')
. (Join-Path $testScripts 'Common\AnswerResult.ps1')

function Get-PartsText { param([object[]]$Parts) (@($Parts | ForEach-Object { $_.Text }) -join '') }
$url = 'https://github.com/WiseTechGlobal/Customs.Specifications/pull/5409'
$folder = Join-Path $root 'Review\20261130-1500_Questions'
$null = New-Item -ItemType Directory -Force $folder
Set-Content -LiteralPath (Join-Path $folder 'run.json') -Value (ConvertTo-Json -Depth 5 ([ordered]@{ mode = 'questions'; task = 'que-1'; pullRequests = @(@{ url = $url }) })) -Encoding utf8
function New-Answer {
	param([string]$Source = 'thread', [string]$Thread = 'PRRT_kwDOAbc1', [string]$PullRequest = $url, [string]$Body = 'It belongs to the Departure.')
	[ordered]@{ question = 'Which movement do the messages belong to?'; questionRu = 'К какому движению относятся сообщения?'; answerRu = 'К отправлению.'; body = $Body; source = $Source; pullRequest = $PullRequest; thread = $Thread }
}
function Write-Answers {
	param([string]$Agent, [object]$Answers)
	$path = Get-AnswerResultPath $folder $Agent
	if ($Answers -is [string]) { Set-Content -LiteralPath $path -Value $Answers -Encoding utf8 } else { Set-Content -LiteralPath $path -Value (ConvertTo-Json -Depth 6 ([ordered]@{ answers = @($Answers); summary = 'Ответы готовы.' })) -Encoding utf8 }
}

# ---- The check of a file ----
$problems = @(Test-AnswerResultData ([pscustomobject]@{ answers = @() }))
Assert-Test 'check: no answers' ($problems.Count -eq 1 -and $problems[0].StartsWith('answers is empty')) ($problems -join ' | ')
$data = ConvertTo-Json -Depth 5 @{ answers = @((New-Answer), (New-Answer 'comment' -Thread ''), (New-Answer 'notes' -Thread '' -PullRequest '')) } | ConvertFrom-Json
Assert-Test 'check: a thread, a comment, and a note are good' (-not @(Test-AnswerResultData $data).Count) (@(Test-AnswerResultData $data) -join ' | ')
$bad = ConvertTo-Json -Depth 5 @{ answers = @(
	[ordered]@{ question = 'Q'; questionRu = ''; answerRu = 'A'; body = 'B'; source = 'thread'; pullRequest = 'https://github.com/x/y/issues/1'; thread = '123' }
	(New-Answer 'comment' -PullRequest '')
	(New-Answer 'mail')
	(New-Answer)
	(New-Answer)
) } | ConvertFrom-Json
$problems = @(Test-AnswerResultData $bad)
$text = $problems -join ' | '
Assert-Test 'check: an empty field, a wrong link and thread, a comment without a pull request, a wrong source, a thread twice' ($problems.Count -eq 6 -and $text.Contains('answer 1: questionRu is empty') -and $text.Contains('answer 1: source thread needs pullRequest') -and $text.Contains("answer 1: source thread needs thread") -and $text.Contains('answer 2: source comment needs pullRequest') -and $text.Contains("answer 3: source must be thread, comment, or notes, not 'mail'") -and $text.Contains('answer 5: the thread PRRT_kwDOAbc1 has answer 4 already')) $text
Write-Answers 'Codex' '[1, 2]'
$read = Read-AnswerResult $folder 'Codex'
Assert-Test 'check: a file that is no JSON object' ($read.Exists -and $read.Problems.Count -eq 1 -and $read.Problems[0].EndsWith('must hold one JSON object.')) ($read.Problems -join ' | ')

# ---- The state of two files ----
Remove-Item -LiteralPath (Get-AnswerResultPath $folder 'Codex')
$state = Get-AnswersState $folder
Assert-Test 'state: no files yet' ($state.Text -eq 'Codex: no answers yet · Claude: no answers yet' -and -not $state.Default -and -not $state.Warn) $state.Text
Write-Answers 'Codex' @((New-Answer), (New-Answer 'comment' -Thread ''))
$state = Get-AnswersState $folder
Assert-Test 'state: one good file is the default' ($state.Default -eq 'Codex' -and $state.Text.StartsWith('Codex: 2 answers (1 in threads, 1 in comments)')) $state.Text
Write-Answers 'Claude' @((New-Answer -Body 'Other words.'), (New-Answer 'comment' -Thread ''))
$state = Get-AnswersState $folder
Assert-Test 'state: the same places with other words: the same places, other texts, Codex by default' ($state.Same -and $state.Default -eq 'Codex' -and $state.Text.EndsWith('· the same places, other texts') -and @($state.TextDifferences).Count -eq 1 -and $state.TextDifferences[0].Second -eq 'Other words.') $state.Text
$probe = New-AnswerActions $folder
$null = Update-AnswerActions $probe -Now
Assert-Test 'action: other texts show the choice of the answers, and a click on the words shows both' (@(Get-AnswerActionParts $probe | Where-Object { $_.Action -in 'Codex', 'Claude' }).Count -eq 2 -and @(Get-AnswerResultParts $probe | Where-Object { $_.Text -eq 'texts differ: C or L' -and $_.Action -eq 'Texts' }).Count -eq 1 -and [IO.File]::ReadAllText((Invoke-AnswerAction $probe 'Texts').Path).Contains("**Claude:**`n`nOther words.")) (Get-PartsText (Get-AnswerResultParts $probe))
Write-Answers 'Claude' @((New-Answer), (New-Answer 'comment' -Thread ''))
$state = Get-AnswersState $folder
Assert-Test 'state: the same places and the same words' ($state.Same -and $state.Text.EndsWith('· the same places') -and -not @($state.TextDifferences).Count) $state.Text
Write-Answers 'Claude' @((New-Answer -Thread 'PRRT_other'))
$state = Get-AnswersState $folder
Assert-Test 'state: other places differ, no default' (-not $state.Same -and -not $state.Default -and $state.Warn -and $state.Text.Contains('they differ: answers: Codex 2, Claude 1; only Codex: thread PRRT_kwDOAbc1; only Codex: comment of')) $state.Text
# The same places with other numbers of answers: two comments and a note against a comment and two notes.
Write-Answers 'Codex' @((New-Answer 'comment' -Thread ''), (New-Answer 'comment' -Thread ''), (New-Answer 'notes' -Thread '' -PullRequest ''))
Write-Answers 'Claude' @((New-Answer 'comment' -Thread ''), (New-Answer 'notes' -Thread '' -PullRequest ''), (New-Answer 'notes' -Thread '' -PullRequest ''))
$state = Get-AnswersState $folder
Assert-Test 'state: the same places with other numbers of answers differ' (-not $state.Same -and -not $state.Default -and $state.Text.Contains("they differ: comment of $($url): Codex 2, Claude 1; notes: Codex 1, Claude 2")) $state.Text
Write-Answers 'Codex' @((New-Answer), (New-Answer 'comment' -Thread ''))
Write-Answers 'Claude' @((New-Answer -Thread 'PRRT_other'))

# ---- The top pane ----
$actions = New-AnswerActions $folder
Assert-Test 'actions: the kind and the keys of the answers' ($actions.Kind -eq 'answers' -and $actions.KeyCodes[0x50] -eq 'PublishComplete') ''
$null = Update-AnswerActions $actions -Now
$parts = @(Get-AnswerActionParts $actions)
Assert-Test 'action: the choice first when the answers differ, gray publications, an active Complete' ($parts[1].Action -eq 'Codex' -and @($parts | Where-Object { $_.Action -eq 'PublishComplete' })[0].Style -eq '90;48;5;236' -and @($parts | Where-Object { $_.Action -eq 'Complete' })[0].Style -eq '97;48;5;239') (Get-PartsText $parts)
$text = Get-PartsText (Get-AnswerResultParts $actions)
Assert-Test 'result: the difference first, then each file' ($text.StartsWith('⚠ they differ: choose one     Codex: 2 answers (1 in threads, 1 in comments)     Claude: 1 answer (1 in threads)')) $text
$step = Invoke-AnswerAction $actions 'Publish'
Assert-Test 'action: no publication without a choice' ($null -eq $step -and $actions.Notice -eq 'The answers differ: choose them with C or L.') "$($actions.Notice)"
$step = Invoke-AnswerAction $actions 'Complete'
Assert-Test 'action: Complete needs no answers' ($step.Kind -eq 'finish' -and $step.Script -eq 'FinishAnswers.ps1' -and $step.Action -eq 'Complete' -and (@($step.Arguments) -join ' ') -eq "$folder -Action Complete -Pause -Auto") (@($step.Arguments) -join ' ')
$null = Invoke-AnswerAction $actions 'Claude'
$step = Invoke-AnswerAction $actions 'PublishComplete'
$parts = @(Get-AnswerActionParts $actions)
Assert-Test 'action: a click chooses Claude, and Publish & complete gives its arguments' ($actions.Selected -eq 'Claude' -and (@($step.Arguments) -join ' ') -eq "$folder -Agent Claude -Action PublishComplete -Pause -Auto" -and $step.Action -eq 'Publish & complete' -and @($parts | Where-Object { $_.Action -eq 'PublishComplete' })[0].Style -eq '1;38;5;16;42' -and @($parts | Where-Object { $_.Action -eq 'Claude' })[0].Style -eq '1;38;5;16;46') (Get-PartsText $parts)
$step = Invoke-AnswerAction $actions 'Edit'
Assert-Test 'action: E opens the chosen file, an unknown name does nothing' ($step.Kind -eq 'edit' -and $step.Path -eq (Get-AnswerResultPath $folder 'Claude') -and $null -eq (Invoke-AnswerAction $actions 'Pass')) "$($step.Path)"
# The keys of the answers: P waits for its quiet time; A, a key of a review, is no key here.
Add-ReviewKeys $actions @(0x41) ((Get-Date).AddSeconds(-5))
Assert-Test 'keys: A is no key of the answers' ($null -eq $actions.Pending) ''
Add-ReviewKeys $actions @(0x50) ((Get-Date).AddSeconds(-2))
Assert-Test 'keys: P waits, then acts' ((Get-ReviewReadyKey $actions) -eq 0x50) ''
# FinishAnswers runs: no second action, gray buttons, and the line tells it; then its record.
$lock = [IO.File]::Open((Join-Path $folder $reviewLockName), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
try {
	$changed = Update-AnswerActions $actions -Now
	$step = Invoke-AnswerAction $actions 'Complete'
	$running = (Get-PartsText (Get-AnswerResultParts $actions)).EndsWith('FinishAnswers runs')
	$gray = @(Get-AnswerActionParts $actions | Where-Object { $_.Action -eq 'Complete' })[0].Style -eq '90;48;5;236'
} finally { $lock.Dispose() }
Assert-Test 'busy: FinishAnswers runs' ($changed -and $null -eq $step -and $actions.Notice -eq 'FinishAnswers runs for these questions: wait for its end.' -and $running -and $gray) "$($actions.Notice)"
Set-Content -LiteralPath (Join-Path $folder 'Finish.json') -Value '[{"at":"2026-11-30T15:45:00Z","agent":"Claude","action":"publishcomplete","code":0}]' -Encoding utf8
$null = Update-AnswerActions $actions -Now
$at = ([datetime]::Parse('2026-11-30T15:45:00Z', [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)).ToLocalTime().ToString('HH:mm')
Assert-Test 'result: the last action of FinishAnswers' ((Get-PartsText (Get-AnswerResultParts $actions)).EndsWith("✔ publish & complete done by Claude $at")) (Get-PartsText (Get-AnswerResultParts $actions))
Set-Content -LiteralPath (Join-Path $folder 'Finish.json') -Value '[{"at":"2026-11-30T15:45:00Z","agent":null,"action":"complete","code":1,"stage":"complete","error":"ediProd refused."}]' -Encoding utf8
$null = Update-AnswerActions $actions -Now
$failed = @(Get-AnswerResultParts $actions)[-1]
Assert-Test 'result: a failed Complete with its error as a detail' ($failed.Text -eq "✖ complete failed $at" -and $failed.Detail.EndsWith('ediProd refused.')) "$($failed.Text) :: $($failed.Detail)"

Complete-Test
