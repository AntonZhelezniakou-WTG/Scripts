# FinishReview.ps1: the check of a result file, the plan (-WhatIf) and its failure, the publication of the comments in
# one GitHub review at the reviewed head (again at that head without a second publication, at the head of a new round
# anew), the stop when a pull request changed (before the plan and while you read it), the actions pass (with -NoAspect
# for a code review), iteration, and question (CompleteReview and AddQuestionTask), the review of pull requests without
# a task (mode pr), the lock of one run at a time, the choice of the result, and the action through a copy of the Codex
# session. A scratch copy of the scripts: a wrapper script with the barrier replaces GitHub with a fake one in a JSON
# file and the program codex with a function that records its prompt; CompleteReview.ps1 and AddQuestionTask.ps1 of the
# copy record their arguments.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'FinishReview'
$null = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
$log = Join-Path $root 'calls.log'
$github = Join-Path $root 'github.json'
$env:FINISH_TEST_LOG = $log
$env:FINISH_TEST_GITHUB = $github
# The stubs: the exit code of a plan (-WhatIf) and of an action, and a push of a new head while the plan runs.
foreach ($name in 'CompleteReview', 'AddQuestionTask') {
	Set-Content -LiteralPath (Join-Path $copy "$name.ps1") -Encoding utf8 -Value @"
Add-Content -LiteralPath `$env:FINISH_TEST_LOG -Value ('$name ' + (`$args -join ' '))
`$plan = `$args -contains '-WhatIf'
if (`$plan -and `$env:FINISH_TEST_PUSH) { `$state = [IO.File]::ReadAllText(`$env:FINISH_TEST_GITHUB) | ConvertFrom-Json -AsHashtable; `$state.pulls['Test/7'].head = `$env:FINISH_TEST_PUSH; [IO.File]::WriteAllText(`$env:FINISH_TEST_GITHUB, (ConvertTo-Json -InputObject `$state -Depth 10)) }
Write-Output '$name stub: done'
exit [int]`$(if (`$plan) { `$env:FINISH_TEST_PLAN_CODE } else { `$env:FINISH_TEST_CODE })
"@
}

$wrapper = Join-Path $root 'wrapper.ps1'
(". '$testBarrier'`n" + @'
function global:Write-TestLog { param([string]$Text) Add-Content -LiteralPath $env:FINISH_TEST_LOG -Value $Text }
function global:Read-TestGitHub { [IO.File]::ReadAllText($env:FINISH_TEST_GITHUB) | ConvertFrom-Json -AsHashtable }
function global:Save-TestGitHub { param($State) [IO.File]::WriteAllText($env:FINISH_TEST_GITHUB, (ConvertTo-Json -InputObject $State -Depth 10)) }
# The fake GitHub API of gh api: the pull requests, their comments and reviews, and the POST of a review.
function global:Invoke-TestGitHubApi {
	param([string[]]$Arguments, [string]$What)
	$state = Read-TestGitHub
	$post = $Arguments -contains 'POST'
	$path = @($Arguments | Where-Object { $_ -match '^repos/' })[0] -replace '\?.*$'
	Write-TestLog "gh $(if ($post) { 'POST ' })$path"
	if ($path -notmatch '^repos/[^/]+/([^/]+)/pulls/(\d+)(/.*)?$') { throw "fake GitHub: unknown path $path" }
	$key = "$($Matches[1])/$($Matches[2])"
	$rest = $Matches[3]
	$pr = $state.pulls[$key]
	if ($post -and $rest -eq '/reviews') {
		$at = [array]::IndexOf($Arguments, '--input')
		$fields = if ($at -ge 0) { [IO.File]::ReadAllText($Arguments[$at + 1]) | ConvertFrom-Json -AsHashtable } else { @{} }
		for ($i = 0; $i -lt $Arguments.Count - 1; $i++) { if ($Arguments[$i] -eq '-f' -and $Arguments[$i + 1] -match '^(\w+)=(.*)$') { $fields[$Matches[1]] = $Matches[2] } }
		$id = 1000 + @($pr.reviews).Count
		$review = @{ id = $id; html_url = "https://github.com/x/$key#pullrequestreview-$id"; body = [string]$fields.body; state = $(if ($fields.event -eq 'APPROVE') { 'APPROVED' } elseif ($fields.event -eq 'REQUEST_CHANGES') { 'CHANGES_REQUESTED' } else { 'COMMENTED' }); commit_id = $fields.commit_id; user = @{ login = 'me' } }
		Write-TestLog "review $(ConvertTo-Json -Compress -Depth 6 $fields)"
		$pr.reviews = @(@($pr.reviews) + $review)
		$n = 0
		foreach ($comment in @($fields.comments | Where-Object { $_ })) {
			$n++
			$pr.comments = @(@($pr.comments) + @{ id = $id * 10 + $n; review = $id; path = $comment.path; line = $comment.line; original_line = $comment.line; original_commit_id = $fields.commit_id; body = $comment.body; html_url = "https://github.com/x/$key#discussion_r$($id * 10 + $n)"; user = @{ login = 'me' } })
		}
		Save-TestGitHub $state
		return [pscustomobject]$review
	}
	$list = switch -Regex ($rest) {
		'^/comments$' { @($pr.comments) }
		'^/reviews$' { @($pr.reviews) }
		'^/reviews/(\d+)/comments$' { $review = [int]$Matches[1]; @($pr.comments | Where-Object { $_.review -eq $review }) }
		'^$' { return [pscustomobject]@{ head = @{ sha = $pr.head }; state = 'open'; merged = $false; user = @{ login = 'dev' }; title = 'T' } }
		default { throw "fake GitHub: unknown path $path" }
	}
	# --paginate --slurp: the pages of the list.
	, @(, @($list | ForEach-Object { [pscustomobject]$_ }))
}
function global:Get-TestLogin { 'me' }
function global:Get-TestPullRequestInfo { param([object]$PullRequest) $state = Read-TestGitHub; [pscustomobject]@{ Head = $state.pulls["$($PullRequest.Repository)/$($PullRequest.Number)"].head; State = 'open'; Merged = $false; Title = 'T'; Author = 'dev' } }
# The program codex: records its arguments, its folder, and the prompt from its input, writes an answer, and can add a
# record of a FinishReview of the copy.
function global:codex {
	$prompt = @($input) -join "`n"
	Write-TestLog "codex $($args -join ' ') in $((Get-Location).Path)"
	Set-Content -LiteralPath (Join-Path (Split-Path $env:FINISH_TEST_LOG) 'fork-prompt.md') -Value $prompt -Encoding utf8
	# As the copy does: the command of the standard part, in a new PowerShell, which inherits FINISH_REVIEW_FORK.
	if ($env:FINISH_TEST_FORK_RUNS) {
		$wrapper = Join-Path (Split-Path $env:FINISH_TEST_LOG) 'wrapper.ps1'
		$output = @('' | & (Get-Process -Id $PID).Path -NoProfile -File $wrapper $env:FINISH_TEST_FOLDER -Agent Codex -Action $env:FINISH_TEST_FORK_RUNS -Yes -NoLogin 2>&1 | ForEach-Object { "$_" })
		Write-TestLog "inner exit $LASTEXITCODE fork $env:FINISH_REVIEW_FORK"
		$output
	}
	'The copy did it: https://github.com/x/Test/7#done'
	$global:LASTEXITCODE = [int]$env:FINISH_TEST_FORK_CODE
}
Set-Alias Invoke-GitHubApi Invoke-TestGitHubApi -Scope Global
Set-Alias Get-GitHubLogin Get-TestLogin -Scope Global
Set-Alias Get-GitHubPullRequestInfo Get-TestPullRequestInfo -Scope Global
$script = Join-Path (Split-Path $env:FINISH_TEST_LOG) 'scripts\FinishReview.ps1'
& $script @args
exit $LASTEXITCODE
'@) | Set-Content -LiteralPath $wrapper -Encoding utf8

$url = 'https://github.com/WiseTechGlobal/Test/pull/7'
$head = 'a' * 40
$folder = Join-Path $root 'Review\20261129-1000_Test'
$env:FINISH_TEST_FOLDER = $folder
$agentFolder = Join-Path $root 'clone'
$prCopy = Join-Path $root 'GitHub.PRs\Test\7'
$null = New-Item -ItemType Directory -Force $folder, $agentFolder, (Join-Path $prCopy 'diff')
Set-Content -LiteralPath (Join-Path $prCopy 'diff\001-a.cs.diff') -Value "--- a/src/a.cs`n+++ b/src/a.cs`n@@ -10,2 +10,3 @@`n context`n+new`n context`n" -NoNewline -Encoding utf8
Set-Content -LiteralPath (Join-Path $prCopy 'pr.json') -Value (ConvertTo-Json -Depth 5 @{ files = @(@{ path = 'src/a.cs'; diff = 'diff/001-a.cs.diff' }) }) -Encoding utf8
$codexSession = '01a20000-2222-7333-8444-555555555555'
function Write-Run {
	param([string]$Mode = 'aspect', [string]$Head = $head)
	$run = [ordered]@{ mode = $Mode; task = $(if ($Mode -ne 'pr') { 'task-1' }); name = 'WI1 — Test'; agentFolder = $agentFolder; pullRequests = @(@{ url = $url; folder = $prCopy; head = $Head }); sessions = @(@{ agent = 'Codex'; session = $codexSession }, @{ agent = 'Claude'; session = '11111111-1111-4111-8111-111111111111' }) }
	Set-Content -LiteralPath (Join-Path $folder 'run.json') -Value (ConvertTo-Json -Depth 6 $run) -Encoding utf8
}
function Write-Result {
	param([string]$Agent = 'Codex', [string]$Outcome = 'iteration', [object[]]$Comments, [string]$Head = $head)
	$result = [ordered]@{ outcome = $Outcome; reason = 'Причина.'; pullRequests = @(@{ url = $url; head = $Head }); comments = @($Comments) }
	Set-Content -LiteralPath (Join-Path $folder "Result_$Agent.json") -Value (ConvertTo-Json -Depth 6 $result) -Encoding utf8
}
function Reset-GitHub { param([string]$Head = $head) Set-Content -LiteralPath $github -Value (ConvertTo-Json -Depth 8 @{ pulls = @{ 'Test/7' = @{ head = $Head; comments = @(); reviews = @() } } }) -Encoding utf8 }
function Set-GitHubHead { param([string]$Head) $state = Get-Content -Raw $github | ConvertFrom-Json -AsHashtable; $state.pulls['Test/7'].head = $Head; Set-Content -LiteralPath $github -Value (ConvertTo-Json -Depth 10 $state) -Encoding utf8 }
function Reset-Log { Remove-Item -LiteralPath $log, (Join-Path $folder 'Finish.json'), (Join-Path $root 'fork-prompt.md') -ErrorAction SilentlyContinue }
function Get-Log { if (Test-Path -LiteralPath $log) { @(Get-Content -LiteralPath $log) } else { @() } }
function Get-Reviews { @((Get-Content -Raw $github | ConvertFrom-Json -AsHashtable).pulls['Test/7'].reviews) }
function Get-Records { @(Get-Content -Raw (Join-Path $folder 'Finish.json') | ConvertFrom-Json) }
function Get-Posted { @(Get-Log | Where-Object { $_ -like 'gh POST*' }) }
function Invoke-Finish { param([object[]]$Arguments) Invoke-TestScript $wrapper (@($folder) + $Arguments) }
$required = [ordered]@{ pullRequest = $url; path = 'src/a.cs'; line = 11; weight = 'required'; body = 'Fix the loop.' }
$optional = [ordered]@{ pullRequest = $url; weight = 'optional'; body = 'Consider a test.' }
$question = [ordered]@{ pullRequest = $url; path = 'src/a.cs'; line = 10; weight = 'question'; body = 'Why here?' }
# An iteration requests no changes on GitHub: another reviewer can take the copy of the review task.
$iterate = "CompleteReview task-1 -NoLogin -Iterate"

Write-Run
Reset-GitHub

# ---- The check ----
Write-Result -Comments @($required, $optional)
$r = Invoke-Finish @('-Agent', 'Codex', '-Check')
Assert-Test 'check: a good file' ($r.Code -eq 0 -and $r.Text.Contains('is good: iteration, 2 comments (1 required, 1 optional)')) $r.Text
Write-Result 'Claude' 'pass' @($required)
$r = Invoke-Finish @('-Agent', 'Claude', '-Check')
Assert-Test 'check: a file with a problem' ($r.Code -eq 1 -and $r.Text.Contains('has 1 problem') -and $r.Text.Contains('outcome pass has only optional comments')) $r.Text
# In a pane of the top pane: exit code 0 after the key, so that Windows Terminal closes the pane; the input of the test
# gives no key.
$r = Invoke-Finish @('-Agent', 'Claude', '-Check', '-Pause')
Assert-Test 'pause: exit code 0 after an error, and a key closes' ($r.Code -eq 0 -and $r.Text.Contains('has 1 problem') -and $r.Text.Contains('Press a key to close.')) $r.Text
$r = Invoke-Finish @('-Agent', 'Codex', '-Check', '-Pause')
Assert-Test 'pause: after a success, the pane stays open until a key' ($r.Code -eq 0 -and $r.Text.Contains('is good') -and $r.Text.Contains('Press a key to close.')) $r.Text
Remove-Item -LiteralPath (Join-Path $folder 'Result_Claude.json')
$r = Invoke-Finish @('-Agent', 'Claude', '-Check')
Assert-Test 'check: no file' ($r.Code -eq 1 -and $r.Text.Contains('Result_Claude.json is missing')) $r.Text

# The third review of Gemini: while it runs, a good file and a note; when it is done, the file names each finding.
Set-Content -LiteralPath (Join-Path $folder 'Gemini.json') -Value '{ "state": "running", "model": "gemini-4-neon-high" }' -Encoding utf8
$r = Invoke-Finish @('-Agent', 'Codex', '-Check')
Assert-Test 'check: while Gemini runs, the file is good, with the note' ($r.Code -eq 0 -and $r.Text.Contains('is good') -and $r.Text.Contains('Gemini still reviews (Gemini.json, state running)')) $r.Text
Set-Content -LiteralPath (Join-Path $folder 'Gemini.json') -Value '{ "state": "done", "model": "gemini-4-neon-high" }' -Encoding utf8
$geminiResult = [ordered]@{ outcome = 'iteration'; reason = 'r'; pullRequests = @(@{ url = $url; head = $head }); comments = @([ordered]@{ id = 'G1'; pullRequest = $url; path = 'src/a.cs'; line = 11; weight = 'required'; body = 'Fix the loop.' }) }
Set-Content -LiteralPath (Join-Path $folder 'Result_Gemini.json') -Value (ConvertTo-Json -Depth 6 $geminiResult) -Encoding utf8
$r = Invoke-Finish @('-Agent', 'Codex', '-Check')
Assert-Test 'check: after Gemini, a file without the field gemini has a problem' ($r.Code -eq 1 -and $r.Text.Contains('has 1 problem') -and $r.Text.Contains('gemini: Gemini ended with the findings G1')) $r.Text
# The copy of a Codex session that does the action of the key T: Gemini does not stop the action.
$env:FINISH_REVIEW_FORK = 'test-fork'
try { $r = Invoke-Finish @('-Agent', 'Codex', '-Check') } finally { Remove-Item env:FINISH_REVIEW_FORK }
Assert-Test 'check: in the copy of the action, the file is good without the field gemini' ($r.Code -eq 0 -and $r.Text.Contains('is good: iteration, 2 comments') -and -not $r.Text.Contains('gemini')) $r.Text
$withAnswer = [ordered]@{ outcome = 'iteration'; reason = 'Причина.'; pullRequests = @(@{ url = $url; head = $head }); comments = @($required, $optional); gemini = [ordered]@{ accepted = @('G1'); rejected = @() } }
Set-Content -LiteralPath (Join-Path $folder 'Result_Codex.json') -Value (ConvertTo-Json -Depth 6 $withAnswer) -Encoding utf8
$r = Invoke-Finish @('-Agent', 'Codex', '-Check')
Assert-Test 'check: the field gemini with each finding is good' ($r.Code -eq 0 -and $r.Text.Contains('is good: iteration, 2 comments') -and -not $r.Text.Contains('Gemini still')) $r.Text
Remove-Item -LiteralPath (Join-Path $folder 'Gemini.json'), (Join-Path $folder 'Result_Gemini.json')
Write-Result -Comments @($required, $optional)

# ---- The plan ----
Reset-Log
$r = Invoke-Finish @('-WhatIf', '-NoLogin')
$calls = Get-Log
Assert-Test 'plan: the only result, its action, the review, and the plan of CompleteReview' ($r.Code -eq 0 -and $r.Text.Contains('Result of Codex') -and $r.Text.Contains('a GitHub review with 2 comments at aaaaaaaa (1 on lines)') -and $r.Text.Contains('CompleteReview stub: done') -and @($calls | Where-Object { $_ -eq "$iterate -WhatIf" }).Count -eq 1) "$($r.Text)`n$($calls -join "`n")"
Assert-Test 'plan: no publication' (-not (Get-Posted).Count -and -not (Test-Path -LiteralPath (Join-Path $folder 'Finish.json'))) ((Get-Log) -join "`n")
Reset-Log
$env:FINISH_TEST_PLAN_CODE = '1'
$r = Invoke-Finish @('-Yes', '-NoLogin')
$env:FINISH_TEST_PLAN_CODE = '0'
Assert-Test 'plan: a failed plan of CompleteReview stops before a change' ($r.Code -eq 1 -and $r.Text.Contains('The plan of the action failed') -and -not (Get-Posted).Count -and -not @(Get-Log | Where-Object { $_ -eq $iterate }).Count) $r.Text

# ---- An iteration ----
Reset-Log
$r = Invoke-Finish @('-Yes', '-NoLogin')
$calls = Get-Log
$posted = @($calls | Where-Object { $_ -like 'review *' })
$fields = if ($posted.Count) { $posted[0].Substring(7) | ConvertFrom-Json }
Assert-Test 'iteration: exit 0' ($r.Code -eq 0 -and $r.Text.Contains('Done: iteration by the result of Codex.')) $r.Text
Assert-Test 'iteration: one review at the head with the comment on its line and the other in the text' ($posted.Count -eq 1 -and $fields.commit_id -eq $head -and $fields.event -eq 'COMMENT' -and @($fields.comments).Count -eq 1 -and $fields.comments[0].path -eq 'src/a.cs' -and $fields.comments[0].line -eq 11 -and $fields.comments[0].side -eq 'RIGHT' -and $fields.body -eq 'Consider a test.') ($posted -join "`n")
Assert-Test 'iteration: CompleteReview -Iterate, without a request of changes' (@($calls | Where-Object { $_ -eq $iterate }).Count -eq 1 -and -not @($calls | Where-Object { $_ -like '*-PullRequest*' -and $_ -like '*-Iterate*' }).Count -and -not @($posted | Where-Object { $_ -like '*REQUEST_CHANGES*' }).Count) ($calls -join "`n")
$record = Get-Records
Assert-Test 'iteration: the record' ($record.Count -eq 1 -and $record[0].action -eq 'iteration' -and $record[0].agent -eq 'Codex' -and @($record[0].published).Count -eq 2 -and $record[0].published[0].url -like '*#discussion_r10001' -and -not $record[0].byModel) (Get-Content -Raw (Join-Path $folder 'Finish.json'))

Reset-Log
$r = Invoke-Finish @('-Yes', '-NoLogin')
$calls = Get-Log
Assert-Test 'again: no second publication at the head, CompleteReview again' ($r.Code -eq 0 -and -not (Get-Posted).Count -and $r.Text.Contains('0 new, 2 published before') -and @($calls | Where-Object { $_ -eq $iterate }).Count -eq 1) "$($r.Text)`n$($calls -join "`n")"
Assert-Test 'again: GitHub has one review' (@(Get-Reviews).Count -eq 1) ''

# A failed CompleteReview: the comments stay, and the exit code is 1.
Reset-Log
$env:FINISH_TEST_CODE = '1'
$r = Invoke-Finish @('-Yes', '-NoLogin')
$env:FINISH_TEST_CODE = '0'
Assert-Test 'a failed step: exit 1 with the advice to run again' ($r.Code -eq 1 -and $r.Text.Contains('ended with exit code 1') -and (Get-Records)[0].code -eq 1) $r.Text

# A new round at a new head: the same texts are published again.
$next = 'd' * 40
Write-Run -Head $next
Write-Result -Comments @($required, $optional) -Head $next
Set-GitHubHead $next
Reset-Log
$r = Invoke-Finish @('-Yes', '-NoLogin')
$fields = (@(Get-Log | Where-Object { $_ -like 'review *' })[0]).Substring(7) | ConvertFrom-Json
Assert-Test 'new round: the comments again at the new head' ($r.Code -eq 0 -and (Get-Posted).Count -eq 1 -and $fields.commit_id -eq $next -and @($fields.comments).Count -eq 1 -and $fields.body -eq 'Consider a test.') "$($r.Text)`n$((Get-Log) -join "`n")"
Write-Run
Write-Result -Comments @($required, $optional)

# ---- A pull request that changed ----
Reset-Log
Reset-GitHub ('b' * 40)
$r = Invoke-Finish @('-Yes', '-NoLogin')
Assert-Test 'changed after the review: stop before a publication' ($r.Code -eq 1 -and $r.Text.Contains('changed after the review') -and -not (Get-Posted).Count -and -not @(Get-Log | Where-Object { $_ -like 'CompleteReview*' }).Count) $r.Text
Reset-Log
Reset-GitHub
$env:FINISH_TEST_PUSH = 'e' * 40
$r = Invoke-Finish @('-Yes', '-NoLogin')
$env:FINISH_TEST_PUSH = ''
Assert-Test 'changed while you read the plan: stop before a publication' ($r.Code -eq 1 -and $r.Text.Contains('changed while you read the plan') -and -not (Get-Posted).Count -and -not @(Get-Log | Where-Object { $_ -eq $iterate }).Count) $r.Text

# ---- A question, a pass with the conflicts, and a code review ----
Reset-GitHub
Reset-Log
Write-Result -Outcome 'question' -Comments @($question, $optional)
$r = Invoke-Finish @('-Yes')
$calls = Get-Log
Assert-Test 'question: AddQuestionTask with the link of the question' ($r.Code -eq 0 -and @($calls | Where-Object { $_ -eq 'AddQuestionTask task-1 -Link https://github.com/x/Test/7#discussion_r10001' }).Count -eq 1) "$($r.Text)`n$($calls -join "`n")"

Reset-GitHub
Reset-Log
Write-Result -Outcome 'pass' -Comments @($optional)
$r = Invoke-Finish @('-Yes', '-NoLogin', '-Conflict')
$calls = Get-Log
$fields = (@($calls | Where-Object { $_ -like 'review *' })[0]).Substring(7) | ConvertFrom-Json
Assert-Test 'pass: the text asks to resolve the conflicts, then CompleteReview -Pass' ($r.Code -eq 0 -and $fields.body -eq "Consider a test.`n`nPlease resolve the conflicts with the base branch." -and @($calls | Where-Object { $_ -eq "CompleteReview task-1 -NoLogin -Pass -PullRequest $url" }).Count -eq 1) "$($r.Text)`n$($calls -join "`n")"
Reset-Log
$r = Invoke-Finish @('-Yes', '-NoLogin', '-Conflict')
Assert-Test 'pass again: no second request of the conflicts at the head' ($r.Code -eq 0 -and -not (Get-Posted).Count) $r.Text

Write-Run 'code'
Reset-GitHub
Reset-Log
$r = Invoke-Finish @('-Yes', '-NoLogin')
$calls = Get-Log
Assert-Test 'code review: CompleteReview -Pass -NoAspect in the plan and in the action' ($r.Code -eq 0 -and @($calls | Where-Object { $_ -eq "CompleteReview task-1 -NoLogin -Pass -NoAspect -PullRequest $url -WhatIf" }).Count -eq 1 -and @($calls | Where-Object { $_ -eq "CompleteReview task-1 -NoLogin -Pass -NoAspect -PullRequest $url" }).Count -eq 1) ($calls -join "`n")
# A button of the top pane (-Auto): the plan starts by itself after the wait, in the console of its pane; an agent
# without a console cannot use it.
Reset-GitHub
Reset-Log
$r = Invoke-Finish @('-Auto', '-StartDelay', '0', '-NoLogin')
Assert-Test 'auto: a button starts by itself only in a console: without one, it stops before a change' ($r.Code -eq 1 -and $r.Text.Contains('Nobody can answer the question with redirected input') -and -not @(Get-Log | Where-Object { $_ -eq "CompleteReview task-1 -NoLogin -Pass -NoAspect -PullRequest $url" }).Count) $r.Text
# The end of the script before the wait tells the top pane that the time of a cancel ended.
Reset-Log
$r = Invoke-Finish @('-Auto', '-StartDelay', '0', '-CancelToken', 'tok1', '-NoLogin')
Assert-Test 'auto: an end before the wait marks the start as ended' ([IO.File]::ReadAllText((Join-Path $folder 'Finish.start')) -ceq 'tok1 ended') $r.Text
Remove-Item -LiteralPath (Join-Path $folder 'Finish.start')

# ---- A review of pull requests without a task ----
Write-Run 'pr'
Reset-GitHub
Reset-Log
Write-Result -Outcome 'pass' -Comments @()
$r = Invoke-Finish @('-Yes')
$reviews = @(Get-Reviews)
Assert-Test 'pr: an approval at the head on GitHub, no CompleteReview' ($r.Code -eq 0 -and $reviews.Count -eq 1 -and $reviews[0].state -eq 'APPROVED' -and $reviews[0].commit_id -eq $head -and -not @(Get-Log | Where-Object { $_ -like 'CompleteReview*' }).Count) "$($r.Text)`n$((Get-Log) -join "`n")"
# Without a task, no other reviewer takes the review again: an iteration requests changes.
Reset-GitHub
Reset-Log
Write-Result -Comments @($required)
$r = Invoke-Finish @('-Yes')
$reviews = @(Get-Reviews)
Assert-Test 'pr: an iteration publishes the comments and requests changes, no CompleteReview' ($r.Code -eq 0 -and @($reviews | Where-Object { $_.state -eq 'COMMENTED' }).Count -eq 1 -and @($reviews | Where-Object { $_.state -eq 'CHANGES_REQUESTED' }).Count -eq 1 -and -not @(Get-Log | Where-Object { $_ -like 'CompleteReview*' }).Count) "$($r.Text)`n$((Get-Log) -join "`n")"
# An iteration of a task without comments and without -Conflict has nothing for the developer: it stops in the plan.
Write-Run
Reset-GitHub
Reset-Log
Write-Result -Outcome 'pass' -Comments @()
$r = Invoke-Finish @('-Action', 'Iteration', '-Yes', '-NoLogin')
Assert-Test 'iteration: no comments and no -Conflict stop it before a change' ($r.Code -eq 1 -and $r.Text.Contains('An iteration needs comments to publish, or -Conflict') -and -not (Get-Posted).Count -and -not @(Get-Log | Where-Object { $_ -like 'CompleteReview*' }).Count) "$($r.Text)`n$((Get-Log) -join "`n")"
# A pending review of yours on a pull request with comments: GitHub would refuse the comments, so the plan stops.
Reset-GitHub
$state = Get-Content -Raw $github | ConvertFrom-Json -AsHashtable
$state.pulls['Test/7'].reviews = @(@{ id = 1; state = 'PENDING'; body = ''; commit_id = $head; user = @{ login = 'me' } })
Set-Content -LiteralPath $github -Value (ConvertTo-Json -Depth 10 $state) -Encoding utf8
Reset-Log
Write-Result -Comments @($required)
$r = Invoke-Finish @('-Yes', '-NoLogin')
Assert-Test 'plan: a pending review of yours stops it before a change' ($r.Code -eq 1 -and $r.Text.Contains('cannot get the comments: you have a pending review') -and -not (Get-Posted).Count -and -not @(Get-Log | Where-Object { $_ -like 'CompleteReview*' -and $_ -notlike '*-WhatIf' }).Count) "$($r.Text)`n$((Get-Log) -join "`n")"
Write-Run

# ---- The other agent says the same in other words: the plan tells it, with both texts in Texts.md ----
Reset-GitHub
Reset-Log
Write-Result -Comments @($required)
$otherWords = [ordered]@{}; foreach ($name in $required.Keys) { $otherWords[$name] = $required[$name] }
$otherWords.body = 'The same, in other words.'
Write-Result -Agent 'Claude' -Comments @($otherWords)
$r = Invoke-Finish @('-Agent', 'Codex', '-WhatIf', '-NoLogin')
$texts = Join-Path $folder 'Texts.md'
Assert-Test 'plan: the other words of Claude, with Texts.md, and no question in a plan' ($r.Code -eq 0 -and $r.Text.Contains('The comments of Claude say the same in other words at 1 place') -and $r.Text.Contains('To publish its texts, choose Claude with L') -and (Test-Path -LiteralPath $texts) -and [IO.File]::ReadAllText($texts).Contains('The same, in other words.') -and -not (Get-Posted).Count) $r.Text
Remove-Item -LiteralPath (Join-Path $folder 'Result_Claude.json'), $texts

# ---- A comment of the pull request in two paragraphs, a question that AddQuestionTask refuses, and no answer ----
Reset-GitHub
Reset-Log
$twoParagraphs = [ordered]@{ pullRequest = $url; weight = 'optional'; body = "First paragraph.`n`nSecond paragraph." }
Write-Result -Outcome 'pass' -Comments @($twoParagraphs)
$null = Invoke-Finish @('-Yes', '-NoLogin')
Reset-Log
$r = Invoke-Finish @('-Yes', '-NoLogin')
Assert-Test 'two paragraphs: not published again at the head' ($r.Code -eq 0 -and -not (Get-Posted).Count -and $r.Text.Contains('0 new, 1 published before') -and @(Get-Reviews).Count -eq 1) "$($r.Text)`n$((Get-Log) -join "`n")"

Reset-GitHub
Reset-Log
Write-Result -Outcome 'question' -Comments @($question)
$env:FINISH_TEST_PLAN_CODE = '1'
$r = Invoke-Finish @('-Yes')
$env:FINISH_TEST_PLAN_CODE = '0'
Assert-Test 'question: the plan of AddQuestionTask, and its failure stops before a publication' ($r.Code -eq 1 -and @(Get-Log | Where-Object { $_ -eq "AddQuestionTask task-1 -Link $url -WhatIf" }).Count -eq 1 -and $r.Text.Contains('The plan of the action failed') -and -not (Get-Posted).Count) "$($r.Text)`n$((Get-Log) -join "`n")"
$record = Get-Records
Assert-Test 'question: the failure of the plan is in the record' ($record[-1].code -eq 1 -and $record[-1].stage -eq 'plan') (Get-Content -Raw (Join-Path $folder 'Finish.json'))

Reset-Log
Write-Result -Comments @($required)
$r = Invoke-TestScript $wrapper @($folder, '-NoLogin') -InputLines @() -AllowQuestions
Assert-Test 'no answer: redirected input without -Yes does nothing' ($r.Code -eq 1 -and $r.Text.Contains('Nobody can answer the question with redirected input') -and -not (Get-Posted).Count -and -not @(Get-Log | Where-Object { $_ -eq $iterate }).Count) $r.Text

# ---- One run at a time ----
Reset-GitHub
Reset-Log
Write-Result -Comments @($required)
$held = [IO.File]::Open((Join-Path $folder 'Finish.lock'), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
$r = Invoke-Finish @('-Yes', '-NoLogin')
$held.Dispose()
Assert-Test 'lock: a second FinishReview of the review stops, without a record' ($r.Code -eq 1 -and $r.Text.Contains('Another FinishReview runs for this review') -and -not (Get-Posted).Count -and -not @(Get-Log | Where-Object { $_ -like 'CompleteReview*' }).Count -and -not (Test-Path -LiteralPath (Join-Path $folder 'Finish.json'))) $r.Text
Reset-Log
$held = [IO.File]::Open((Join-Path $folder 'Finish.fork.lock'), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
$r = Invoke-Finish @('-Yes', '-NoLogin')
$held.Dispose()
Assert-Test 'lock: no FinishReview while a copy of the Codex session runs' ($r.Code -eq 1 -and $r.Text.Contains('A copy of the Codex session runs the action') -and -not (Get-Posted).Count) $r.Text

# ---- The choice of the result ----
Write-Result 'Claude' 'question' @($question)
Reset-Log
$r = Invoke-Finish @('-Yes', '-NoLogin')
Assert-Test 'choice: results that differ need -Agent' ($r.Code -eq 1 -and $r.Text.Contains('Give -Agent') -and -not @(Get-Log).Count) $r.Text
$r = Invoke-Finish @('-Agent', 'Claude', '-Action', 'Iteration', '-WhatIf', '-NoLogin')
Assert-Test 'choice: another action than the result tells so' ($r.Code -eq 0 -and $r.Text.Contains('The result proposes question, and you chose iteration.') -and $r.Text.Contains('The results differ')) $r.Text
Remove-Item -LiteralPath (Join-Path $folder 'Result_Claude.json')

# ---- The copy of the Codex session ----
Write-Result -Comments @($required, $optional)
Reset-Log
$r = Invoke-Finish @('-Action', 'Pass', '-Conflict', '-Knowledge', '-NoteTask', '-Instruction', 'Подчеркни, что это не блокер.', '-Yes', '-NoLogin')
$calls = Get-Log
$prompt = Get-Content -Raw (Join-Path $root 'fork-prompt.md')
Assert-Test 'fork: the plan of the standard part first, then codex exec fork of the Codex session in the folder of the agents' (@($calls | Where-Object { $_ -eq "CompleteReview task-1 -NoLogin -Pass -PullRequest $url -WhatIf" }).Count -eq 1 -and @($calls | Where-Object { $_ -like "codex exec fork --ephemeral --skip-git-repo-check -m * $codexSession - in $agentFolder" }).Count -eq 1 -and $r.Text.Contains('Plan of the standard part') -and $r.Text.Contains('The copy did it') -and -not @($calls | Where-Object { $_ -like 'gh POST*' -or $_ -eq "CompleteReview task-1 -NoLogin -Pass -PullRequest $url" }).Count) "$($r.Text)`n$($calls -join "`n")"
Assert-Test 'fork: the prompt has the action, the command, the extras, and the text' ($prompt.Contains('Действие: одобрить и завершить задачу, по итогу Codex') -and $prompt.Contains('-Action Pass -Conflict -Yes -NoLogin') -and $prompt.Contains('не skills') -and $prompt.Contains('дополнений не делай') -and $prompt.Contains('create-branch') -and $prompt.Contains('не пушь') -and $prompt.Contains('создай задачу QUE') -and $prompt.Contains('Моё указание: Подчеркни, что это не блокер.') -and $prompt.Contains('-Check') -and $prompt.Contains('замени в команде')) $prompt
$record = Get-Records
Assert-Test 'fork: a copy that did not run FinishReview fails' ($r.Code -eq 1 -and $r.Text.Contains('The copy did not run FinishReview') -and $record[-1].byModel -and $record[-1].knowledge -and $record[-1].noteTask -and $record[-1].instruction -eq 'Подчеркни, что это не блокер.' -and $record[-1].code -eq 1 -and $record[-1].standard -eq 'not run') "$($r.Text)`n$(Get-Content -Raw (Join-Path $folder 'Finish.json'))"

# The copy runs the standard part: a real FinishReview in a new PowerShell, which knows its parent.
Reset-GitHub
Reset-Log
$env:FINISH_TEST_FORK_RUNS = 'Iteration'
$r = Invoke-Finish @('-Knowledge', '-Yes', '-NoLogin')
$calls = Get-Log
$record = Get-Records
Assert-Test 'fork: the FinishReview of the copy does the standard part' ($r.Code -eq 0 -and (Get-Posted).Count -eq 1 -and @($calls | Where-Object { $_ -eq $iterate }).Count -eq 1 -and $record.Count -eq 2 -and $record[0].fork -and -not $record[0].byModel -and $record[1].byModel -and $record[1].standard -eq 'done' -and $record[1].code -eq 0 -and $r.Text.Contains('Done through the copy')) "$($r.Text)`n$($calls -join "`n")`n$(Get-Content -Raw (Join-Path $folder 'Finish.json'))"
# The FinishReview of the copy stops in its plan, such as after a push: the copy fails.
Reset-Log
$env:FINISH_TEST_PUSH = 'f' * 40
$r = Invoke-Finish @('-Knowledge', '-Yes', '-NoLogin')
$env:FINISH_TEST_PUSH = ''
$env:FINISH_TEST_FORK_RUNS = ''
$record = Get-Records
Assert-Test 'fork: the FinishReview of the copy stopped' ($r.Code -eq 1 -and $r.Text.Contains('The copy ran FinishReview, and it failed') -and $record[-1].byModel -and $record[-1].code -eq 1 -and $record[-1].standard -like 'failed:*' -and $record[-2].fork -and $record[-2].code -eq 1) "$($r.Text)`n$(Get-Content -Raw (Join-Path $folder 'Finish.json'))"
Reset-GitHub
# The plan of the standard part fails: no copy.
Reset-Log
$env:FINISH_TEST_PLAN_CODE = '1'
$r = Invoke-Finish @('-Knowledge', '-Yes', '-NoLogin')
$env:FINISH_TEST_PLAN_CODE = '0'
Assert-Test 'fork: a failed plan starts no copy' ($r.Code -eq 1 -and $r.Text.Contains('The plan of the action failed') -and -not @(Get-Log | Where-Object { $_ -like 'codex *' }).Count) $r.Text
$env:FINISH_TEST_FORK_CODE = '2'
$r = Invoke-Finish @('-Knowledge', '-Yes', '-NoLogin')
$env:FINISH_TEST_FORK_CODE = '0'
Assert-Test 'fork: a failed copy' ($r.Code -eq 1 -and $r.Text.Contains('ended with exit code 2') -and (Get-Records)[-1].code -eq 2) $r.Text
# Without the ID of the Codex session in run.json, the header of the exchange file gives it.
$run = Get-Content -Raw (Join-Path $folder 'run.json') | ConvertFrom-Json -AsHashtable
$run.sessions[0].session = $null
Set-Content -LiteralPath (Join-Path $folder 'run.json') -Value (ConvertTo-Json -Depth 6 $run) -Encoding utf8
$r = Invoke-Finish @('-Knowledge', '-Yes', '-NoLogin')
Assert-Test 'fork: no session of Codex' ($r.Code -eq 1 -and $r.Text.Contains('has no Codex session with an ID')) $r.Text
Set-Content -LiteralPath (Join-Path $folder 'Comm_Codex.md') -Value "Protocol: external-pair-v2`nSession: 01a20000-9999-7333-8444-555555555555`nState: DONE`n" -Encoding utf8
Reset-Log
$r = Invoke-Finish @('-Knowledge', '-Yes', '-NoLogin')
Assert-Test 'fork: the session of the header of the exchange file' (@(Get-Log | Where-Object { $_ -like 'codex exec fork * 01a20000-9999-* - in *' }).Count -eq 1) "$($r.Text)`n$((Get-Log) -join "`n")"

Complete-Test