# Common\ReviewResult.ps1: the lines of a diff that take a comment, the check of a result file of a review (its form,
# the pull requests and heads, the files and lines of the comments in the copy of GetPR, the weights against the
# outcome), the comparison of the results of two agents, the line Result of the top pane, and its keys. A scratch
# folder of a review with run.json and a copy of a pull request; the test loads the script into its own process.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'ReviewResult'
$null = Set-TestEnvironment $root
. (Join-Path $testScripts 'Common\ReviewResult.ps1')

$url = 'https://github.com/WiseTechGlobal/Test/pull/7'
$other = 'https://github.com/WiseTechGlobal/Other/pull/9'
$head = 'a' * 40
$folder = Join-Path $root 'Review\20261129-1000_Test'
$copy = Join-Path $root 'GitHub.PRs\Test\7'
$null = New-Item -ItemType Directory -Force $folder, (Join-Path $copy 'diff')
# The diff of src/a.cs: RIGHT lines 10 to 13, LEFT lines 10 to 12.
$diff = "diff --git a/src/a.cs b/src/a.cs`n--- a/src/a.cs`n+++ b/src/a.cs`n@@ -10,3 +10,4 @@ class A`n context`n-old`n+new one`n+new two`n context two`n@@ -40,1 +41,1 @@`n-gone`n+here`n\ No newline at end of file`n"
Set-Content -LiteralPath (Join-Path $copy 'diff\001-a.cs.diff') -Value $diff -NoNewline -Encoding utf8
Set-Content -LiteralPath (Join-Path $copy 'pr.json') -Value (ConvertTo-Json -Depth 5 @{ files = @(@{ path = 'src/a.cs'; diff = 'diff/001-a.cs.diff' }, @{ path = 'bin/b.dll'; diff = $null }) }) -Encoding utf8
$run = [ordered]@{ mode = 'aspect'; task = 'task-1'; name = 'WI1 — Test'; pullRequests = @(@{ url = $url; folder = $copy; head = $head }); sessions = @(@{ agent = 'Codex'; session = '01a20000-2222-7333-8444-555555555555' }) }
Set-Content -LiteralPath (Join-Path $folder 'run.json') -Value (ConvertTo-Json -Depth 6 $run) -Encoding utf8

function New-Comment {
	param([string]$Weight = 'required', [object]$Path = 'src/a.cs', [object]$Line = 11, [string]$Body = 'Fix it.', [string]$Side, [object]$Start, [string]$PullRequest = $url)
	$comment = [ordered]@{ pullRequest = $PullRequest; weight = $Weight; body = $Body }
	if ($null -ne $Path) { $comment.path = $Path }
	if ($null -ne $Line) { $comment.line = $Line }
	if ($Side) { $comment.side = $Side }
	if ($null -ne $Start) { $comment.startLine = $Start }
	$comment
}
function New-Result {
	param([string]$Outcome = 'iteration', [object[]]$Comments = @((New-Comment)), [object[]]$PullRequests = @(@{ url = $url; head = $head }), [string]$Reason = 'Нужна правка.')
	[ordered]@{ outcome = $Outcome; reason = $Reason; pullRequests = @($PullRequests); comments = @($Comments) }
}
function Write-Result {
	param([string]$Agent, [object]$Result)
	$path = Get-ReviewResultPath $folder $Agent
	if ($Result -is [string]) { Set-Content -LiteralPath $path -Value $Result -Encoding utf8 } else { Set-Content -LiteralPath $path -Value (ConvertTo-Json -Depth 6 $Result) -Encoding utf8 }
}
function Get-Problems { param([object]$Result) Write-Result 'Codex' $Result; @((Read-ReviewResult $folder 'Codex').Problems) }
function Assert-Problem {
	param([string]$What, [object]$Result, [string]$Text)
	$problems = @(Get-Problems $Result)
	Assert-Test "check: $What" (@($problems | Where-Object { $_.Contains($Text) }).Count -eq 1) ($problems -join ' | ')
}

# ---- The lines of a diff ----
$lines = Get-ReviewDiffLines (Join-Path $copy 'diff\001-a.cs.diff')
Assert-Test 'diff: the lines of the new file' ((@($lines.RIGHT.Keys | Sort-Object) -join ',') -eq '10,11,12,13,41') (@($lines.RIGHT.Keys | Sort-Object) -join ',')
Assert-Test 'diff: the lines of the old file' ((@($lines.LEFT.Keys | Sort-Object) -join ',') -eq '10,11,12,40') (@($lines.LEFT.Keys | Sort-Object) -join ',')
Assert-Test 'diff: the hunks of the lines' ($lines.RIGHT[13] -eq 1 -and $lines.RIGHT[41] -eq 2 -and $lines.LEFT[40] -eq 2) ''

# ---- The check of a result ----
Assert-Test 'check: a good iteration' (-not @(Get-Problems (New-Result)).Count) (@(Get-Problems (New-Result)) -join ' | ')
$good = New-Result 'question' @((New-Comment 'question' -Line 13), (New-Comment 'optional' 'src/a.cs' 11 -Side 'LEFT'), (New-Comment 'optional' $null $null), (New-Comment 'question' 'src/a.cs' 12 -Start 10))
Assert-Test 'check: a good question with a LEFT line, a comment of the pull request, and more lines' (-not @(Get-Problems $good).Count) (@(Get-Problems $good) -join ' | ')
Assert-Test 'check: a good pass without comments' (-not @(Get-Problems (New-Result 'pass' @())).Count) (@(Get-Problems (New-Result 'pass' @())) -join ' | ')
Write-Result 'Codex' '{ "outcome": '
$broken = Read-ReviewResult $folder 'Codex'
Assert-Test 'check: not JSON' ($broken.Exists -and @($broken.Problems).Count -eq 1 -and $broken.Problems[0].Contains('is not JSON')) ($broken.Problems -join ' | ')
Assert-Problem 'a wrong outcome' (New-Result 'approve') 'outcome must be pass, iteration, or question'
Assert-Problem 'no reason' (New-Result -Reason ' ') 'reason is empty'
Assert-Problem 'a missing pull request' (New-Result -PullRequests @()) "$url is missing"
Assert-Problem 'a head that is no SHA' (New-Result -PullRequests @(@{ url = $url; head = 'abc' })) 'must be the SHA'
Assert-Problem 'a pull request of another review' (New-Result -PullRequests @(@{ url = $url; head = $head }, @{ url = $other; head = $head })) "$other is not a pull request of this review"
Assert-Problem 'a comment of another pull request' (New-Result -Comments @((New-Comment), (New-Comment -PullRequest $other))) 'pullRequest must be one of pullRequests'
Assert-Problem 'a wrong weight' (New-Result -Comments @((New-Comment), (New-Comment 'blocker'))) 'weight must be required, optional, or question'
Assert-Problem 'an empty body' (New-Result -Comments @((New-Comment -Body ' '))) 'body is empty'
Assert-Problem 'a line without a path' (New-Result -Comments @((New-Comment), (New-Comment 'optional' $null 5))) 'give path and line'
Assert-Problem 'a path without a line' (New-Result -Comments @((New-Comment 'required' 'src/a.cs' $null))) 'give path and line'
Assert-Problem 'a wrong side' (New-Result -Comments @((New-Comment -Side 'BOTH'))) 'side must be RIGHT or LEFT'
Assert-Problem 'a side in small letters' (New-Result -Comments @((New-Comment -Side 'right'))) 'side must be RIGHT or LEFT in capitals'
Assert-Problem 'more lines in two hunks' (New-Result -Comments @((New-Comment -Line 41 -Start 12))) 'startLine 12 and line 41 of src/a.cs are in different hunks'
Assert-Problem 'a startLine after the line' (New-Result -Comments @((New-Comment -Start 12))) 'startLine must be a number less than line'
Assert-Problem 'a file outside the changes' (New-Result -Comments @((New-Comment 'required' 'src/c.cs' 3))) 'src/c.cs is not a file of the changes'
Assert-Problem 'a line outside the diff' (New-Result -Comments @((New-Comment 'required' 'src/a.cs' 20))) 'line 20 of src/a.cs (side RIGHT) is not in the diff'
Assert-Problem 'a LEFT line outside the diff' (New-Result -Comments @((New-Comment -Side 'LEFT' -Line 13))) 'line 13 of src/a.cs (side LEFT) is not in the diff'
Assert-Test 'check: a file without a diff takes each line' (-not @(Get-Problems (New-Result -Comments @((New-Comment 'required' 'bin/b.dll' 500)))).Count) ''
Assert-Problem 'pass with a required comment' (New-Result 'pass') 'outcome pass has only optional comments'
Assert-Problem 'pass with a question' (New-Result 'pass' @((New-Comment 'question'))) 'outcome pass has only optional comments'
Assert-Problem 'iteration without a required comment' (New-Result 'iteration' @((New-Comment 'optional'))) 'outcome iteration needs a required comment'
Assert-Problem 'question without a question' (New-Result 'question' @((New-Comment 'optional'))) 'outcome question needs a comment with the weight question'
Assert-Problem 'question with a required comment' (New-Result 'question' @((New-Comment 'question'), (New-Comment))) 'outcome question has no required comment'
$missing = Read-ReviewResult $folder 'Claude'
Assert-Test 'check: no file' (-not $missing.Exists -and -not @($missing.Problems).Count) ''
foreach ($text in 'null', '[]', ' ') {
	Write-Result 'Codex' $text
	$odd = Read-ReviewResult $folder 'Codex'
	Assert-Test "check: '$text' is no object" (@($odd.Problems).Count -eq 1 -and ($odd.Problems[0].Contains('must hold one JSON object') -or $odd.Problems[0].Contains('is not JSON'))) ($odd.Problems -join ' | ')
}
# The head of the copy: the lines are checked against its diff.
$copyJson = Get-Content -Raw (Join-Path $copy 'pr.json')
Set-Content -LiteralPath (Join-Path $copy 'pr.json') -Value (ConvertTo-Json -Depth 5 @{ pullRequest = @{ headOid = 'c' * 40 }; files = @(@{ path = 'src/a.cs'; diff = 'diff/001-a.cs.diff' }) }) -Encoding utf8
Assert-Problem 'a head other than the head of the copy' (New-Result) "checked against the copy of $('c' * 40)"
Assert-Test 'check: the head of the copy' (-not @(Get-Problems (New-Result -PullRequests @(@{ url = $url; head = 'c' * 40 }))).Count) ''
Set-Content -LiteralPath (Join-Path $copy 'pr.json') -Value $copyJson -Encoding utf8 -NoNewline

# ---- Two results, the line Result, and the keys ----
Write-Result 'Codex' (New-Result -Comments @((New-Comment -Body 'Fix the loop.'), (New-Comment 'optional' $null $null)))
$state = Get-ReviewResultsState $folder
Assert-Test 'state: one result' ($state.Default -eq 'Codex' -and $state.Text -eq 'Codex: iteration, 2 comments (1 required, 1 optional) · Claude: no result yet' -and -not $state.Warn) $state.Text
Write-Result 'Claude' (New-Result -Comments @((New-Comment -Body 'The loop is wrong.'), (New-Comment 'optional' $null $null -Body 'Nit.')))
$state = Get-ReviewResultsState $folder
Assert-Test 'state: the same places in other words agree, Codex by default, and give the texts that differ' ($state.Same -and $state.Default -eq 'Codex' -and $state.Text.EndsWith(' · the same places, other texts') -and -not $state.Warn -and @($state.TextDifferences).Count -eq 2 -and $state.TextDifferences[1].Second -eq 'Nit.') $state.Text
# Two comments of the pull request against one: the results differ, and the comparison of the texts does not fail.
Write-Result 'Claude' (New-Result -Comments @((New-Comment -Body 'The loop is wrong.'), (New-Comment 'optional' $null $null -Body 'Nit.'), (New-Comment 'optional' $null $null -Body 'One more.')))
$state = Get-ReviewResultsState $folder
Assert-Test 'state: other numbers of comments at the same place differ' (-not $state.Same -and $state.Text.Contains('#7 the pull request (optional): Codex 1, Claude 2') -and -not @($state.TextDifferences).Count) $state.Text
Write-Result 'Claude' (New-Result 'question' @((New-Comment 'question' -Line 12)))
$state = Get-ReviewResultsState $folder
Assert-Test 'state: results that differ' (-not $state.Same -and -not $state.Default -and $state.Warn -and $state.Text.Contains('they differ: outcome: Codex iteration, Claude question; only Codex: #7 src/a.cs:11 (required); only Codex: #7 the pull request (optional); only Claude: #7 src/a.cs:12 (question)')) $state.Text
Write-Result 'Claude' (New-Result 'pass')
$state = Get-ReviewResultsState $folder
Assert-Test 'state: a result with a problem' ($state.Default -eq 'Codex' -and $state.Warn -and $state.Text.Contains('Claude: 1 problem in Result_Claude.json')) $state.Text

$actions = New-ReviewActions $folder
Assert-Test 'keys: a change at the first read' (Update-ReviewActions $actions) ''
Assert-Test 'keys: no read within the refresh time' (-not (Update-ReviewActions $actions)) ''
$checked = $actions.State
Assert-Test 'keys: no new check of the results without a change of the files' (-not (Update-ReviewActions $actions -Now) -and [object]::ReferenceEquals($checked, $actions.State)) ''
Assert-Test 'keys: the result of Codex is the default' ($actions.Selected -eq 'Codex' -and (Format-ReviewKeysLine $actions).StartsWith('result Codex  ·  A approve')) (Format-ReviewKeysLine $actions)
$null = Invoke-ReviewKey $actions 0x4C
Assert-Test 'keys: L without a good result of Claude' ($actions.Selected -eq 'Codex' -and $actions.Notice -eq 'Claude has no good result.' -and (Format-ReviewResultLine $actions).Text.StartsWith('Claude has no good result. · ')) "$($actions.Notice)"
foreach ($code in 0x4D, 0x54) { $null = Invoke-ReviewKey $actions $code }
Assert-Test 'keys: M and T turn on the conflicts and the text' ($actions.Conflict -and $actions.Text -and -not $actions.Knowledge -and (Format-ReviewKeysLine $actions).StartsWith('result Codex, with conflicts, text  ·')) (Format-ReviewKeysLine $actions)
$step = Invoke-ReviewKey $actions 0x49
Assert-Test 'keys: I gives the arguments of FinishReview' ($step.Kind -eq 'finish' -and (@($step.Arguments) -join ' ') -eq "$folder -Agent Codex -Action Iteration -Conflict -AskInstruction -Pause -Auto") (@($step.Arguments) -join ' ')
$step = Invoke-ReviewKey $actions 0x45
Assert-Test 'keys: E opens the chosen result' ($step.Kind -eq 'edit' -and $step.Path -eq (Get-ReviewResultPath $folder 'Codex')) "$($step.Path)"
Assert-Test 'keys: another key does nothing' ($null -eq (Invoke-ReviewKey $actions 0x5A)) ''
# FinishReview of this review runs: no second action.
$lock = [IO.File]::Open((Join-Path $folder $reviewLockName), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
$step = Invoke-ReviewKey $actions 0x41
$lock.Dispose()
Assert-Test 'keys: no action while FinishReview runs' ($null -eq $step -and $actions.Notice -eq 'FinishReview runs for this review: wait for its end.' -and -not (Test-ReviewFinishRuns $folder)) "$($actions.Notice)"

# The keys that came alone: a quiet time before and after a key, no Ctrl or Alt, and typing does nothing.
function Test-Keys {
	param([object[]]$Reads)
	$probe = New-ReviewActions $folder
	$start = [datetime]'2026-11-29T10:00:00'
	$ready = @(foreach ($read in $Reads) {
		$at = $start.AddSeconds($read.At)
		if ($read.Codes) { Add-ReviewKeys $probe ([int[]]$read.Codes) $at }
		$code = Get-ReviewReadyKey $probe $at
		if ($null -ne $code) { $code }
	})
	[pscustomobject]@{ Ready = $ready -join ','; Notice = $probe.Notice; NoticeWarn = $probe.NoticeWarn }
}
$keys = Test-Keys @(@{ At = 0; Codes = @(0x41) }, @{ At = 0.3 }, @{ At = 0.8 })
Assert-Test 'keys: a key alone acts after a quiet time' ($keys.Ready -eq '65') $keys.Ready
$keys = Test-Keys @(@{ At = 0; Codes = @(0x41) }, @{ At = 0.3; Codes = @(0x20) }, @{ At = 1.2 })
Assert-Test 'keys: a key with a press after it does nothing' (-not $keys.Ready) $keys.Ready
$keys = Test-Keys @(@{ At = 0; Codes = @(0x20) }, @{ At = 0.4; Codes = @(0x41) }, @{ At = 1.3 })
Assert-Test 'keys: a key with a press before it does nothing' (-not $keys.Ready) $keys.Ready
$keys = Test-Keys @(@{ At = 0; Codes = @(0x44) }, @{ At = 0.2; Codes = @(0x41) }, @{ At = 0.4; Codes = @(0x42) }, @{ At = 0.6; Codes = @(0x41) }, @{ At = 0.8; Codes = @(0x51) }, @{ At = 2 })
Assert-Test 'keys: a word in single reads is typing' (-not $keys.Ready -and $keys.Notice -eq 'Text went to this pane: its keys do nothing.' -and $keys.NoticeWarn) "$($keys.Ready) $($keys.Notice)"
$keys = Test-Keys @(@{ At = 0; Codes = @(0x41, 0x49) }, @{ At = 1 })
Assert-Test 'keys: two keys in one read do nothing' (-not $keys.Ready) $keys.Ready
$keys = Test-Keys @(@{ At = 0; Codes = @(0x10041) }, @{ At = 1 })
Assert-Test 'keys: a key with Ctrl does nothing' (-not $keys.Ready) $keys.Ready
$keys = Test-Keys @(@{ At = 0; Codes = @(0x5A) }, @{ At = 1 })
Assert-Test 'keys: another key does nothing' (-not $keys.Ready) $keys.Ready
$keys = Test-Keys @(@{ At = 0; Codes = @(0x4D) }, @{ At = 1 }, @{ At = 3; Codes = @(0x41) }, @{ At = 4 })
Assert-Test 'keys: two keys alone, apart in time' ($keys.Ready -eq '77,65') $keys.Ready
$keys = Test-Keys @(@{ At = 0; Codes = @(0x4B) }, @{ At = 0.8 }, @{ At = 0.9; Codes = @(0x4E) }, @{ At = 1.7 }, @{ At = 1.8; Codes = @(0x49) }, @{ At = 2.6 })
Assert-Test 'keys: extras and an action at a usual pace' ($keys.Ready -eq '75,78,73' -and -not $keys.Notice) "$($keys.Ready) $($keys.Notice)"
$keys = Test-Keys @(@{ At = 0; Codes = @(0x10) }, @{ At = 0.2; Codes = @(0x10) }, @{ At = 0.4; Codes = @(0x10011) }, @{ At = 0.6; Codes = @(0xA0) }, @{ At = 1.5; Codes = @(0x41) }, @{ At = 2.3 })
Assert-Test 'keys: Shift, Ctrl, and Alt alone are no presses' ($keys.Ready -eq '65' -and -not $keys.Notice) "$($keys.Ready) $($keys.Notice)"
# A copy of the Codex session of FinishReview runs: no second action.
$forkLock = [IO.File]::Open((Join-Path $folder $reviewForkLockName), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
$runs = Test-ReviewFinishRuns $folder
$forkLock.Dispose()
Assert-Test 'keys: the lock of a copy of the Codex session' ($runs -and -not (Test-ReviewFinishRuns $folder)) ''
# Results that differ: a choice is necessary, and it stays.
Write-Result 'Claude' (New-Result 'question' @((New-Comment 'question' -Line 12)))
$null = Update-ReviewActions $actions -Now
Assert-Test 'keys: no default when the results differ' ($null -eq $actions.Selected) "$($actions.Selected)"
$fresh = New-ReviewActions $folder
$null = Update-ReviewActions $fresh -Now
$step = Invoke-ReviewKey $fresh 0x41
Assert-Test 'keys: an action without a choice when the results differ' ($null -eq $step -and $fresh.Notice -eq 'The results differ: choose one with C or L.') "$($fresh.Notice)"
$null = Invoke-ReviewKey $fresh 0x4C
$step = Invoke-ReviewKey $fresh 0x51
Assert-Test 'keys: L chooses Claude, Q asks a question' ($step.Kind -eq 'finish' -and (@($step.Arguments) -join ' ') -eq "$folder -Agent Claude -Action Question -Pause -Auto" -and (Format-ReviewKeysLine $fresh).StartsWith('result Claude (chosen)')) (@($step.Arguments) -join ' ')
# The result that you chose gets a problem: the choice stays, and an action waits.
Write-Result 'Claude' (New-Result 'pass')
$null = Update-ReviewActions $fresh -Now
$step = Invoke-ReviewKey $fresh 0x41
Assert-Test 'keys: the chosen result with a problem' ($fresh.Selected -eq 'Claude' -and $null -eq $step -and $fresh.Notice -eq 'The result of Claude has a problem now: wait, or choose another one.') "$($fresh.Selected) $($fresh.Notice)"
Write-Result 'Claude' (New-Result 'question' @((New-Comment 'question' -Line 12)))
$null = Update-ReviewActions $fresh -Now
$fresh.Notice = 'FinishReview: Question in a new tab'
$fresh.NoticeWarn = $false
Write-Result 'Claude' (New-Result 'question' @((New-Comment 'question' -Line 12)))
Write-Result 'Codex' (New-Result 'question' @((New-Comment 'question' -Line 12)))
$null = Update-ReviewActions $fresh -Now
Assert-Test 'result line: a notice of a start is no warning' (-not (Format-ReviewResultLine $fresh).Warn -and (Format-ReviewResultLine $fresh).Text.StartsWith('FinishReview: Question in a new tab · ')) (Format-ReviewResultLine $fresh).Text

# The last action of FinishReview in the line Result; it ends the notice of its start.
Set-Content -LiteralPath (Join-Path $folder 'Finish.json') -Value '[{"at":"2026-11-29T10:30:00Z","agent":"Codex","action":"iteration","byModel":false,"code":0}]' -Encoding utf8
$null = Update-ReviewActions $fresh -Now
$line = Format-ReviewResultLine $fresh
$at = ([datetime]::Parse('2026-11-29T10:30:00Z', [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)).ToLocalTime().ToString('HH:mm')
Assert-Test 'result line: the last action ends the notice' ($line.Text.EndsWith("FinishReview did iteration by Codex $at") -and -not $line.Text.StartsWith('FinishReview: Question') -and -not $line.Warn) $line.Text
Set-Content -LiteralPath (Join-Path $folder 'Finish.json') -Value '[{"at":"2026-11-29T10:30:00Z","agent":"Claude","action":"question","byModel":true,"code":1}]' -Encoding utf8
$null = Update-ReviewActions $fresh -Now
Assert-Test 'result line: a failed action through Codex' ((Format-ReviewResultLine $fresh).Text.EndsWith("FinishReview failed question by Claude through Codex $at")) (Format-ReviewResultLine $fresh).Text

Complete-Test
