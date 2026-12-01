# FinishAnswers.ps1: the check of an answer file, the plan (-WhatIf) and its failure, the publication (a reply in a
# thread with ReplyPR, one comment of a pull request with the quoted questions, the notes of the Question task with the
# links and the questions of source notes), the completion of the task with 14 minutes, a run again without a second
# publication, Publish and Complete alone, a run of another mode, the lock, and -Pause. A scratch copy of the scripts: a
# wrapper script with the barrier replaces GitHub and ediProd with fakes in a JSON file; ReplyPR.ps1 of the copy records
# its arguments.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'FinishAnswers'
$null = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
$world = Join-Path $root 'world.json'
$env:ANSWERS_TEST_WORLD = $world
# ReplyPR: a reply that is there already, a plan, or a new reply; the exit code of a plan.
Set-Content -LiteralPath (Join-Path $copy 'ReplyPR.ps1') -Encoding utf8 -Value @'
$world = [IO.File]::ReadAllText($env:ANSWERS_TEST_WORLD) | ConvertFrom-Json -AsHashtable
$thread = $args[[array]::IndexOf($args, '-Thread') + 1]
$body = [IO.File]::ReadAllText($args[[array]::IndexOf($args, '-BodyFile') + 1])
$plan = $args -contains '-WhatIf'
$world.log = @(@($world.log) + "ReplyPR $thread$(if ($args -contains '-Once') { ' -Once' })$(if ($plan) { ' -WhatIf' })")
if ($plan -and $env:ANSWERS_TEST_REPLY_PLAN_CODE) { [IO.File]::WriteAllText($env:ANSWERS_TEST_WORLD, (ConvertTo-Json $world -Depth 8)); Write-Output 'ReplyPR: GitHub has no such thread.'; exit [int]$env:ANSWERS_TEST_REPLY_PLAN_CODE }
if ($world.replies[$thread] -and $world.replies[$thread].body -eq $body) { Write-Output "The thread has this reply already: $($world.replies[$thread].url)" }
elseif ($plan) { Write-Output 'ReplyPR would reply to the thread of reviewer as me.' }
else { $world.replies[$thread] = @{ url = "https://github.com/x/pull/5409#discussion_r$($world.replies.Count + 1)"; body = $body }; Write-Output "Replied to the thread: $($world.replies[$thread].url)" }
[IO.File]::WriteAllText($env:ANSWERS_TEST_WORLD, (ConvertTo-Json $world -Depth 8))
'@

$wrapper = Join-Path $root 'wrapper.ps1'
(". '$testBarrier'`n" + @'
function global:Read-TestWorld { [IO.File]::ReadAllText($env:ANSWERS_TEST_WORLD) | ConvertFrom-Json -AsHashtable }
function global:Save-TestWorld { param($World) [IO.File]::WriteAllText($env:ANSWERS_TEST_WORLD, (ConvertTo-Json -InputObject $World -Depth 8)) }
function global:Add-TestLog { param($World, [string]$Line) $World.log = @(@($World.log) + $Line) }
# The fake GitHub API: the comments of a pull request, and the POST of a comment.
function global:Invoke-TestGitHubApi {
	param([string[]]$Arguments, [string]$What)
	$world = Read-TestWorld
	$path = @($Arguments | Where-Object { $_ -match '^repos/' })[0] -replace '\?.*$'
	if ($path -notmatch '^repos/[^/]+/([^/]+)/issues/(\d+)/comments$') { throw "fake GitHub: unknown path $path" }
	$key = "$($Matches[1])/$($Matches[2])"
	if ($Arguments -contains 'POST') {
		$body = ([IO.File]::ReadAllText($Arguments[[array]::IndexOf($Arguments, '--input') + 1]) | ConvertFrom-Json).body
		$comment = @{ id = 500 + @($world.comments[$key]).Count; body = $body; user = @{ login = 'me' }; html_url = "https://github.com/x/$key#issuecomment-$(500 + @($world.comments[$key]).Count)" }
		$world.comments[$key] = @(@($world.comments[$key] | Where-Object { $_ }) + $comment)
		Add-TestLog $world "gh POST $path"
		Save-TestWorld $world
		return [pscustomobject]$comment
	}
	, @(, @(@($world.comments[$key] | Where-Object { $_ }) | ForEach-Object { [pscustomobject]$_ }))
}
function global:Get-TestLogin { 'me' }
# The fake ediProd: the task, its notes, and its completion.
function global:Open-TestSession { param([string]$Command, [switch]$NoLogin) [pscustomobject]@{ Test = $true } }
function global:Close-TestSession { param($Session) }
function global:Get-TestTask { param($Session, [string]$TaskId) if ($env:ANSWERS_TEST_NO_TASK) { return $null }; $world = Read-TestWorld; [pscustomobject]@{ P9_PK = $TaskId; P9_Sequence = 99; P9_Description = 'Quick Question'; P9_Status = $world.task.status; P9_GS_NKAssignedStaffMember = 'AEM' } }
function global:Invoke-TestGlow {
	param($Session, [string]$Method, [string]$Path, [string]$Body, [string]$What)
	$world = Read-TestWorld
	if ($Method -eq 'GET' -and $Path -match '/notes$') { return [pscustomobject]@{ hash = $world.notes.hash; content = $world.notes.content } }
	if ($Method -eq 'GET' -and $Path -match '/complete/pre-check$') { return [pscustomobject]@{ isContainmentBarrierAnswerRequired = $false } }
	throw "fake ediProd: unknown request $Method $Path"
}
function global:Invoke-TestPaveChange {
	param($Session, [string]$Path, [object]$Body, [string]$What, [string]$Method = 'POST')
	$world = Read-TestWorld
	if ($Path -match '/notes$') {
		if ($Body.PreviousHash -ne $world.notes.hash) { throw 'fake ediProd: the notes changed.' }
		# ediProd keeps the notes in another form of the same HTML: &apos; for &#39;.
		$world.notes = @{ hash = "h$(@($world.log).Count)"; content = ($Body.NewNotes -replace '&#39;', '&apos;') }
		Add-TestLog $world 'notes'
	} elseif ($Path -match '/complete$') {
		if ($env:ANSWERS_TEST_COMPLETE_FAIL) { throw "ediProd did not $What (HTTP 422): test refusal." }
		$world.task.status = 'CLS'
		Add-TestLog $world "complete $($Body.ActualDurationInMinutes)"
	} else {
		throw "fake ediProd: unknown change $Path"
	}
	Save-TestWorld $world
}
Set-Alias Invoke-GitHubApi Invoke-TestGitHubApi -Scope Global
Set-Alias Get-GitHubLogin Get-TestLogin -Scope Global
Set-Alias Open-PaveTaskSession Open-TestSession -Scope Global
Set-Alias Close-GlowSession Close-TestSession -Scope Global
Set-Alias Get-PaveReviewTask Get-TestTask -Scope Global
Set-Alias Invoke-Glow Invoke-TestGlow -Scope Global
Set-Alias Invoke-PaveChange Invoke-TestPaveChange -Scope Global
$script = Join-Path (Split-Path $env:ANSWERS_TEST_WORLD) 'scripts\FinishAnswers.ps1'
& $script @args
exit $LASTEXITCODE
'@) | Set-Content -LiteralPath $wrapper -Encoding utf8

$url = 'https://github.com/WiseTechGlobal/Customs.Specifications/pull/5409'
$folder = Join-Path $root 'Review\20261130-1500_Questions'
$null = New-Item -ItemType Directory -Force $folder
function Write-Run { param([string]$Mode = 'questions') Set-Content -LiteralPath (Join-Path $folder 'run.json') -Value (ConvertTo-Json -Depth 5 ([ordered]@{ mode = $Mode; task = 'que-1'; name = 'WI01114979 — Questions'; pullRequests = @(@{ url = $url }) })) -Encoding utf8 }
function New-Answer {
	param([string]$Source = 'thread', [string]$Thread = 'PRRT_one', [string]$Question = 'Which movement do the messages belong to?', [string]$Body = 'They belong to the Departure.')
	[ordered]@{ question = $Question; questionRu = 'Вопрос'; answerRu = 'Ответ'; body = $Body; source = $Source; pullRequest = $(if ($Source -ne 'notes') { $url }); thread = $(if ($Source -eq 'thread') { $Thread }) }
}
function Write-Answers { param([string]$Agent = 'Codex', [object[]]$Answers) Set-Content -LiteralPath (Join-Path $folder "Answers_$Agent.json") -Value (ConvertTo-Json -Depth 6 ([ordered]@{ answers = @($Answers); summary = 'Готово.' })) -Encoding utf8 }
function Reset-World { param([string]$Status = 'WRK') Set-Content -LiteralPath $world -Value (ConvertTo-Json -Depth 8 @{ comments = @{}; replies = @{}; notes = @{ hash = 'h0'; content = '<p>IBL: two questions</p>' }; task = @{ status = $Status }; log = @() }) -Encoding utf8; Remove-Item -LiteralPath (Join-Path $folder 'Finish.json') -ErrorAction SilentlyContinue }
function Get-World { [IO.File]::ReadAllText($world) | ConvertFrom-Json -AsHashtable }
function Get-Log { @((Get-World).log) }
function Get-Changes { @(Get-Log | Where-Object { $_ -notlike '*-WhatIf' }) }
function Get-Records { @(Get-Content -Raw (Join-Path $folder 'Finish.json') | ConvertFrom-Json) }
function Invoke-Finish { param([object[]]$Arguments) Invoke-TestScript $wrapper (@($folder) + $Arguments) }

Write-Run
Reset-World
$answers = @((New-Answer), (New-Answer 'comment' -Question "Is the HLD up to date, @reviewer?`nIt says Arrival (mail@example.com) in ``x @y``."), (New-Answer 'notes' -Question 'Does the title change with the language?' -Body "No: it's the language of the receipt."))

# ---- The check ----
Write-Answers 'Codex' $answers
$r = Invoke-Finish @('-Agent', 'Codex', '-Check')
Assert-Test 'check: a good file' ($r.Code -eq 0 -and $r.Text.Contains('is good: 3 answers (1 in threads, 1 in comments, 1 in the notes)')) $r.Text
Write-Answers 'Claude' @((New-Answer 'comment' -Thread ''), (New-Answer 'thread' -Thread 'bad'))
$r = Invoke-Finish @('-Agent', 'Claude', '-Check')
Assert-Test 'check: a file with problems' ($r.Code -eq 1 -and $r.Text.Contains('has 1 problem') -and $r.Text.Contains('source thread needs thread')) $r.Text
Remove-Item -LiteralPath (Join-Path $folder 'Answers_Claude.json')

# ---- The plan ----
$r = Invoke-Finish @('-WhatIf')
Assert-Test 'plan: the answers of the only good file, each step, and no change' ($r.Code -eq 0 -and $r.Text.Contains('Answers of Codex (Answers_Codex.json): 3 answers') -and $r.Text.Contains('Reply in the thread PRRT_one') -and $r.Text.Contains('ReplyPR would reply to the thread of reviewer as me.') -and $r.Text.Contains("Comment on $url, as me: 1 answer after their questions") -and $r.Text.Contains('the links of the published answers, and 1 question with its answer') -and $r.Text.Contains('Complete the task 99 Quick Question (AEM, WRK) with 14 minutes.') -and -not @(Get-Changes).Count -and (Get-Log) -contains 'ReplyPR PRRT_one -Once -WhatIf') "$($r.Text) :: $((Get-Log) -join ', ')"
$env:ANSWERS_TEST_REPLY_PLAN_CODE = '1'
$r = Invoke-Finish @('-Yes')
$env:ANSWERS_TEST_REPLY_PLAN_CODE = ''
Assert-Test 'plan: a failed plan of ReplyPR stops before a change, with a record' ($r.Code -eq 1 -and $r.Text.Contains('The plan failed') -and -not @(Get-Changes).Count -and @(Get-Records)[-1].stage -eq 'plan' -and @(Get-Records)[-1].code -eq 1) "$($r.Text) :: $((Get-Log) -join ', ')"
Reset-World

# ---- Publish & complete ----
$r = Invoke-Finish @('-Yes')
$w = Get-World
$comment = @($w.comments['Customs.Specifications/5409'])[0].body
$notes = $w.notes.content
Assert-Test 'publish: the reply, the comment, the notes, and the completion, in this order' ((@(Get-Changes) -join ', ') -eq 'ReplyPR PRRT_one -Once, gh POST repos/WiseTechGlobal/Customs.Specifications/issues/5409/comments, notes, complete 14' -and $w.task.status -eq 'CLS' -and $r.Code -eq 0) "$($r.Text) :: $((Get-Log) -join ', ')"
Assert-Test 'publish: the comment quotes each question before its answer, with its mentions in code, and its code as it is' ($comment -eq "Answers to the questions:`n`n> Is the HLD up to date, ``@reviewer``?`n> It says Arrival (mail@example.com) in ``x @y``.`n`nThey belong to the Departure.") $comment
Assert-Test 'publish: the notes keep their text and get the links and the question of source notes' ($notes.StartsWith('<p>IBL: two questions</p><p><b>Answers to the questions (FinishAnswers):</b></p><ul><li><a href="https://github.com/x/pull/5409#discussion_r1">') -and $notes.Contains('#issuecomment-') -and $notes.EndsWith('<p><b>Q:</b> Does the title change with the language?</p><p><b>A:</b> No: it&apos;s the language of the receipt.</p>')) $notes
$record = @(Get-Records)[-1]
Assert-Test 'publish: the record of Finish.json' ($record.code -eq 0 -and $record.action -eq 'publishcomplete' -and $record.agent -eq 'Codex' -and @($record.published).Count -eq 2) (ConvertTo-Json $record -Compress -Depth 4)
# A run again: the reply, the comment, and the notes are there, and the task is closed.
$r = Invoke-Finish @('-Yes')
$w = Get-World
Assert-Test 'again: no second publication, the same notes, no second completion' ($r.Code -eq 0 -and @($w.comments['Customs.Specifications/5409']).Count -eq 1 -and (@(Get-Changes) | Where-Object { $_ -notlike 'ReplyPR*' }).Count -eq 3 -and $w.notes.content -eq $notes -and $r.Text.Contains('The thread has this reply already') -and $r.Text.Contains('is on') -and $r.Text.Contains('is completed already') -and $r.Text.Contains('have these answers already')) "$($r.Text) :: $((Get-Log) -join ', ')"

# ---- Publish alone, and Complete alone ----
Reset-World
$r = Invoke-Finish @('-Action', 'Publish', '-Yes')
Assert-Test 'publish only: no completion' ($r.Code -eq 0 -and (Get-World).task.status -eq 'WRK' -and -not (@(Get-Changes) | Where-Object { $_ -like 'complete*' }).Count -and -not $r.Text.Contains('Complete the task')) "$($r.Text) :: $((Get-Log) -join ', ')"
Reset-World 'SUS'
Remove-Item -LiteralPath (Join-Path $folder 'Answers_Codex.json')
$r = Invoke-Finish @('-Action', 'Complete', '-Yes')
Assert-Test 'complete only: no answers needed, the task closes' ($r.Code -eq 0 -and (@(Get-Changes) -join ', ') -eq 'complete 14' -and @(Get-Records)[-1].action -eq 'complete') "$($r.Text) :: $((Get-Log) -join ', ')"
Reset-World
$env:ANSWERS_TEST_COMPLETE_FAIL = '1'
$r = Invoke-Finish @('-Action', 'Complete', '-Yes')
$env:ANSWERS_TEST_COMPLETE_FAIL = ''
$record = @(Get-Records)[-1]
Assert-Test 'complete: a refusal of ediProd is in the record' ($r.Code -eq 1 -and $record.code -eq 1 -and $record.stage -eq 'complete' -and "$($record.error)".Contains('test refusal')) "$($r.Text) :: $(ConvertTo-Json $record -Compress)"
$r = Invoke-Finish @('-Action', 'Publish', '-WhatIf')
Assert-Test 'publish: no answer file, a message' ($r.Code -eq 1 -and $r.Text.Contains('Give -Agent: Codex: no answers yet')) $r.Text

# ---- Other runs, the lock, and -Pause ----
Write-Answers 'Codex' $answers
Reset-World
$lock = [IO.File]::Open((Join-Path $folder 'Finish.lock'), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
try { $r = Invoke-Finish @('-Yes') } finally { $lock.Dispose() }
Assert-Test 'lock: another run of the folder' ($r.Code -eq 1 -and $r.Text.Contains('Another FinishAnswers runs') -and -not @(Get-Changes).Count) $r.Text
$lock = [IO.File]::Open((Join-Path $folder 'Finish.lock'), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
try { $r = Invoke-Finish @('-WhatIf') } finally { $lock.Dispose() }
Assert-Test 'lock: a plan needs no lock' ($r.Code -eq 0 -and $r.Text.Contains('Complete the task 99') -and -not @(Get-Changes).Count) $r.Text
$env:ANSWERS_TEST_NO_TASK = '1'
$r = Invoke-Finish @('-WhatIf')
$env:ANSWERS_TEST_NO_TASK = ''
Assert-Test 'plan: a failure of a plan leaves no record' ($r.Code -eq 1 -and $r.Text.Contains('ediProd has no task que-1') -and -not (Test-Path -LiteralPath (Join-Path $folder 'Finish.json'))) $r.Text
# A button of the top pane (-Auto): the plan starts by itself after the wait, in the console of its pane; an agent
# without a console cannot use it.
Reset-World
$r = Invoke-Finish @('-Action', 'Complete', '-Auto', '-StartDelay', '0')
Assert-Test 'auto: a button starts by itself only in a console: without one, it stops before a change' ($r.Code -eq 1 -and $r.Text.Contains('Nobody can answer the question with redirected input') -and -not @(Get-Changes).Count) "$($r.Text) :: $((Get-Log) -join ', ')"
Reset-World
$r = Invoke-Finish @('-Action', 'Complete', '-Yes', '-Pause')
Assert-Test 'pause: as from the top pane, the result stays until a key' ($r.Code -eq 0 -and $r.Text.Contains("$([char]0x2714) Done: complete.") -and $r.Text.Contains('Press a key to close.') -and (Test-Path -LiteralPath (Join-Path $folder 'Finish.pane.lock'))) $r.Text
Write-Run 'code'
$r = Invoke-Finish @('-WhatIf', '-Pause')
Assert-Test 'a run of a review: an error, and exit code 0 after the key with -Pause' ($r.Code -eq 0 -and $r.Text.Contains('not of -Questions: use FinishReview') -and $r.Text.Contains('Press a key to close.')) $r.Text

Complete-Test
