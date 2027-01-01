<#
.SYNOPSIS
Publishes the answers of a run of AspectReview -Questions, and completes its Question task (QUE).

.DESCRIPTION
At the end of a run of AspectReview -Questions, each agent writes its answers into Answers_<agent>.json in the folder
of the run (Common\AnswerResult.ps1 gives the form): for each question, the question, the answer in Russian and in
English, and where the answer goes. The top pane of the tab shows the answers and starts FinishAnswers with the action
of a key or a click. FinishAnswers shows the plan, and does it after Enter; from the top pane (-Auto), by itself after 5
seconds, unless you press Esc in its pane. A failure in the plan stops it before a
change. One FinishAnswers or FinishReview at a time runs for a folder (Finish.lock).

The actions:
  PublishComplete  Publishes the answers, and completes the Question task.
  Publish          Only publishes the answers.
  Complete         Only completes the Question task, such as after an answer in a call or a chat. It needs no answers.

The publication of the English answers:
  - source thread: a reply in the review thread of the question, with ReplyPR. The thread stays open: the author of
    the question resolves it. ReplyPR -Once does not reply again with the same text, also after the comments of others.
  - source comment: one comment of each pull request with its answers, each after the quoted question, whose mentions
    such as @name are in code, so that they notify nobody again. A comment of yours with the same text is not
    published again.
  - source notes: the question and the answer in the notes of the Question task.
  - The notes of the Question task also get the links of the published replies and comments. Notes that have the same
    text already do not change.
The completion: the Question task gets the actual duration of 14 minutes. A closed task is not completed again.

FinishAnswers records what it did in Finish.json in the folder, also after an error once it holds Finish.lock. A plan of
-WhatIf, and an error before the lock, such as a problem of the answer file, leave no record.

-Check checks the answer file of -Agent, for the agent that writes it: the exit code is 0 for a good file.

Exit codes:
  0    The action is done, the plan is shown (-WhatIf), the file is good (-Check), or you answered no or canceled.
  1    The answer file has a problem, or a step failed. The message tells what changed.
  130  Ctrl+C stopped FinishAnswers.
With -Pause, the exit code is 0 after the key (see -Pause): Finish.json has the result.

.PARAMETER Folder
The folder of the run: Review\<time>_Questions in the folder of the job, with run.json.

.PARAMETER Agent
Whose answers: Codex or Claude. Default: the agent with the only good answer file, or Codex when both files answer
the same places.

.PARAMETER Action
PublishComplete (the default), Publish, or Complete.

.PARAMETER Check
Only checks the answer file of -Agent.

.PARAMETER Yes
Does the plan without a question. With redirected input, such as in the shell of an agent, FinishAnswers needs it: an
agent gives it after the user confirms the plan of -WhatIf.

.PARAMETER NoLogin
Does not start EdiLogin when ediProd does not accept the sign-in of the edi CLI.

.PARAMETER Auto
Does the plan by itself after -StartDelay seconds, without a question: the top pane gives it with a button. During the
wait, Esc (or N) cancels the action before a change, also when it came while the plan was built, and Enter starts it at
once. Esc of the top pane cancels it too (-CancelToken). A run without a console stops: an agent gives -Yes after the
user confirms the plan of -WhatIf.

.PARAMETER CancelToken
With -Auto: the token of this start, which the top pane writes into Finish.cancel when you press Esc there. Finish.start
gets the token and the end of the time of a cancel (started, canceled, or ended), which the top pane shows.

.PARAMETER StartDelay
With -Auto: the seconds of the wait before the action, 0 to 60. Default: 5.

.PARAMETER Pause
Waits for a key at the end, also after an error, but not after the answer no or a cancel: the top pane runs
FinishAnswers in a pane of the tab (or in a new tab), which stays open with the result until the key, so that you see
which task is finished, and closes then. With -Pause, the exit code is 0 after the key: Windows Terminal keeps a pane
open after another exit code, and Finish.json has the result. Finish.lock ends with the action, before the wait: the top
pane shows the result at once. FinishAnswers holds Finish.pane.lock from its start to its end: meanwhile the top pane
grays its buttons, and starts no other action, which would divide this pane. Ctrl+C still ends FinishAnswers at once
with exit code 130: then close the pane yourself, in Rex with a key.

.PARAMETER WhatIf
Shows the plan, and changes nothing on GitHub or in ediProd. When the other agent says the same in other words,
the plan writes Texts.md in the folder, a view of both texts.

.PARAMETER Help
Shows this help.

.EXAMPLE
FinishAnswers $folder -Agent Codex -Check
Checks Answers_Codex.json in the folder of the run.

.EXAMPLE
FinishAnswers $folder -Action Publish -WhatIf
Shows the plan of the publication of the answers of the only good answer file, or of Codex when both files answer the
same places. Else give -Agent.
#>
#Requires -Version 7.5
[CmdletBinding(SupportsShouldProcess)]
param(
	[Parameter(Position = 0)][string]$Folder,
	[ValidateSet('Codex', 'Claude')][string]$Agent,
	[ValidateSet('PublishComplete', 'Publish', 'Complete')][string]$Action = 'PublishComplete',
	[switch]$Check,
	[switch]$Yes,
	[switch]$NoLogin,
	[switch]$Pause,
	[switch]$Auto,
	[ValidateRange(0, 60)][int]$StartDelay = 5,
	[string]$CancelToken,
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
if ($Help -or -not $Folder) {
	Get-Help -Name $PSCommandPath -Detailed
	exit $(if ($Help) { 0 } else { 1 })
}
. (Join-Path $PSScriptRoot 'Common\common.ps1')
. (Join-Path $PSScriptRoot 'Common\AnswerResult.ps1')

$pwsh = (Get-Process -Id $PID).Path
# The actual duration of a Question task, as of a review task (CompleteReview).
$questionMinutes = 14
# The links of the published answers, for the record also after an error, and the lock of the folder.
$published = [System.Collections.Generic.List[string]]::new()
$recordOnError = $null
$lock = $null
$paneLock = $null
$session = $null

# Ends FinishAnswers with the exit code. With -Pause, the pane of the top pane stays open with the result until a key, so
# that you see which task is finished, and then ends with exit code 0: Windows Terminal closes a pane only after exit
# code 0 (closeOnExit), and Finish.json has the result. Finish.lock ends before the wait: the action is over, and the top
# pane shows its result at once; Finish.pane.lock ends after the key: until then the top pane starts no other action,
# which would divide this pane. Close: no wait, such as after the answer no, when nothing changed.
function Exit-Finish {
	param([int]$Code, [switch]$Close)
	Set-FinishStartState 'ended' -IfOpen
	if ($session) { try { Close-GlowSession $session } catch { }; $script:session = $null }
	if ($Pause) {
		if ($lock) { $lock.Dispose(); $script:lock = $null }
		if (-not $Close) {
			Write-Host ''
			Write-Host 'Press a key to close.' -ForegroundColor DarkGray
			# The keys of before, such as the Enter after the answer y, do not close it: also a key that comes a moment late.
			Start-Sleep -Milliseconds 500
			try { while ([Console]::KeyAvailable) { $null = [Console]::ReadKey($true) } } catch { }
			try { $null = [Console]::ReadKey($true) } catch { }
		}
		if ($paneLock) { $paneLock.Dispose(); $script:paneLock = $null }
		exit 0
	}
	if ($lock) { $lock.Dispose(); $script:lock = $null }
	exit $Code
}

trap {
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException] -or $_.Exception -is [System.OperationCanceledException]) { exit 130 }
	Write-Host "FinishAnswers: $($_.Exception.Message)" -ForegroundColor Red
	if ($recordOnError) { try { $recordOnError.code = 1; $recordOnError.error = $_.Exception.Message; $recordOnError.published = @($published); Add-FinishRecord $recordOnError } catch { } }
	Exit-Finish 1
}

# ---- Helpers ----

# All pages of a list of the GitHub API.
function Get-GitHubList {
	param([string]$Path, [string]$What)
	@(Invoke-GitHubApi @('--paginate', '--slurp', "$Path$(if ($Path.Contains('?')) { '&' } else { '?' })per_page=100") $What | ForEach-Object { $_ } | ForEach-Object { $_ })
}

# The entries of Finish.json in the folder.
function Read-FinishRecords {
	$file = Join-Path $Folder 'Finish.json'
	if (-not (Test-Path -LiteralPath $file)) { return @() }
	@(try { [IO.File]::ReadAllText($file) | ConvertFrom-Json -DateKind String } catch { @() }) | Where-Object { $_ }
}

# Adds an entry to Finish.json in the folder.
function Add-FinishRecord {
	param([hashtable]$Entry)
	$Entry.at = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
	Write-AgentFile (Join-Path $Folder 'Finish.json') (ConvertTo-Json -InputObject @(@(Read-FinishRecords) + [pscustomobject]$Entry) -Depth 8)
}

# Tells the top pane that the time of a cancel of this start (-Auto, -CancelToken) ended before the wait: the end of the
# script (ended). IfOpen: only when no state of this start is there yet.
function Set-FinishStartState {
	param([string]$State, [switch]$IfOpen)
	if (-not $Auto -or -not $CancelToken) { return }
	$path = Join-Path $Folder $reviewStartName
	if ($IfOpen -and $(try { [IO.File]::ReadAllText($path).StartsWith("$CancelToken ") } catch { $false })) { return }
	try { [IO.File]::WriteAllText($path, "$CancelToken $State") } catch { }
}

# Asks before an action that changes GitHub or ediProd, as Confirm-FinishPlan of FinishReview; with -Auto, it waits.
function Confirm-FinishPlan {
	if ($Yes) { return $true }
	if ([Console]::IsInputRedirected) { throw 'Nobody can answer the question with redirected input: show the plan (-WhatIf) to the user, and give -Yes after the user confirms it.' }
	# A button of the top pane: the plan starts by itself, and Esc in this pane or in the top pane (Finish.cancel with the
	# token of this start) cancels it before a change, also an Esc that came while the plan was built: so the keys stay.
	if ($Auto) { return Wait-AgentStart $StartDelay 'FinishAnswers' -CancelFile (Join-Path $Folder $reviewCancelName) -CancelToken $CancelToken -StateFile (Join-Path $Folder $reviewStartName) }
	Start-Sleep -Milliseconds 500
	try { while ([Console]::KeyAvailable) { $null = [Console]::ReadKey($true) } } catch { }
	Read-AgentYesNo 'Run it?' $true
}

# Opens a lock file of the folder for this run alone, with a short retry: the top pane opens the lock files for a moment
# every 2 seconds (Test-ReviewFinishRuns). Throws when another process holds the file longer.
function Open-FinishLock {
	param([string]$Name)
	$path = Join-Path $Folder $Name
	for ($try = 1; ; $try++) {
		try { return [IO.File]::Open($path, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None) } catch [System.IO.IOException] {
			if ($try -ge 6) { throw }
			Start-Sleep -Milliseconds 200
		}
	}
}

# Runs ReplyPR for a thread in a new PowerShell with the text of the answer in a temp file, and shows its output. With
# Plan, only -WhatIf. Returns Code and Url: the link of the reply that it gives, or $null.
function Invoke-ThreadReply {
	param([object]$Answer, [switch]$Plan)
	$file = Join-Path ([IO.Path]::GetTempPath()) "finish-answers-$([guid]::NewGuid().ToString('N')).md"
	[IO.File]::WriteAllText($file, [string]$Answer.body, [Text.UTF8Encoding]::new($false))
	try {
		# -Once: a run again does not reply again, also after a comment of the reviewer on the reply.
		$arguments = @([string]$Answer.pullRequest, '-Thread', [string]$Answer.thread, '-BodyFile', $file, '-Once') + @(if ($Plan) { '-WhatIf' })
		$output = @(& $pwsh -NoProfile -NonInteractive -File (Join-Path $PSScriptRoot 'ReplyPR.ps1') @arguments 2>&1 | ForEach-Object { "$_" })
		$code = $LASTEXITCODE
	} finally {
		# Remove-Item would keep the file with -WhatIf.
		try { [IO.File]::Delete($file) } catch { }
	}
	foreach ($line in $output) { Write-Host "    $line" -ForegroundColor $(if ($code) { 'Red' } else { 'Gray' }) }
	$url = @($output | ForEach-Object { if ($_ -match '(https://github\.com/\S+)') { $Matches[1] } }) | Select-Object -Last 1
	[pscustomobject]@{ Code = $code; Url = $url }
}

# The lines of a question for its quote, with each mention, such as @name, in code: the question notified its people
# already. The code of the question, in a fence or between backticks, stays as it is.
function ConvertTo-QuietMentions {
	param([string[]]$Lines)
	$fence = $false
	foreach ($line in $Lines) {
		if ($line -match '^\s*(```|~~~)') { $fence = -not $fence; $line; continue }
		if ($fence) { $line; continue }
		# The split keeps the code spans: they are the parts at the odd places.
		$parts = [regex]::Split($line, '(`[^`]*`)')
		-join @(for ($i = 0; $i -lt $parts.Count; $i++) {
			if ($i % 2) { $parts[$i] } else { $parts[$i] -replace '(?<![\w`])@([A-Za-z0-9][A-Za-z0-9-]*)', '`@$1`' }
		})
	}
}
# The text of the comment of a pull request with its answers: each answer after its quoted question.
function Format-AnswerComment {
	param([object[]]$Answers)
	$blocks = @(foreach ($answer in $Answers) {
		$quote = @(ConvertTo-QuietMentions ("$($answer.question)".Trim() -split '\r?\n') | ForEach-Object { "> $_".TrimEnd() }) -join "`n"
		"$quote`n`n$(("$($answer.body)" -replace "`r`n?", "`n").Trim())"
	})
	"Answers to the questions:`n`n$($blocks -join "`n`n")"
}

# The comment of yours on a pull request with the text, or $null.
function Find-OwnComment {
	param([object]$PullRequest, [string]$Body, [string]$Login)
	$path = "repos/$($PullRequest.Owner)/$($PullRequest.Repository)/issues/$($PullRequest.Number)/comments"
	@(Get-GitHubList $path "return the comments of $($PullRequest.Url)" | Where-Object { [string]$_.user.login -eq $Login -and ("$($_.body)" -replace "`r`n?", "`n").Trim() -ceq ($Body -replace "`r`n?", "`n").Trim() }) | Select-Object -First 1
}

# Publishes a comment of a pull request. Returns its link.
function Publish-AnswerComment {
	param([object]$PullRequest, [string]$Body)
	$file = Join-Path ([IO.Path]::GetTempPath()) "finish-answers-$([guid]::NewGuid().ToString('N')).json"
	[IO.File]::WriteAllText($file, (ConvertTo-Json -InputObject ([ordered]@{ body = $Body })), [Text.UTF8Encoding]::new($false))
	try {
		$comment = Invoke-GitHubApi @('-X', 'POST', "repos/$($PullRequest.Owner)/$($PullRequest.Repository)/issues/$($PullRequest.Number)/comments", '--input', $file) "publish the answers on $($PullRequest.Url)"
	} finally {
		# Remove-Item would keep the file with -WhatIf.
		try { [IO.File]::Delete($file) } catch { }
	}
	[string]$comment.html_url
}

# The HTML for the notes of the Question task: the links of the published answers, and the questions and the answers of
# source notes. It has no time: a run again finds the same text in the notes and does not add it again.
function Format-AnswerNotes {
	param([string[]]$Links, [object[]]$NotesAnswers)
	$encode = { param($Text) [Net.WebUtility]::HtmlEncode([string]$Text) }
	$html = [System.Text.StringBuilder]::new()
	$unique = @($Links | Where-Object { $_ } | Select-Object -Unique)
	if ($unique.Count) {
		[void]$html.Append('<p><b>Answers to the questions (FinishAnswers):</b></p><ul>')
		foreach ($link in $unique) { [void]$html.Append("<li><a href=""$(& $encode $link)"">$(& $encode $link)</a></li>") }
		[void]$html.Append('</ul>')
	}
	foreach ($answer in @($NotesAnswers)) {
		$question = (& $encode "$($answer.question)".Trim()) -replace '\r?\n', '<br />'
		$body = (& $encode "$($answer.body)".Trim()) -replace '\r?\n', '<br />'
		[void]$html.Append("<p><b>Q:</b> $question</p><p><b>A:</b> $body</p>")
	}
	$html.ToString()
}

# ---- Main ----

$Folder = (Resolve-Path -LiteralPath $Folder).ProviderPath.TrimEnd('\', '/')
# The pane of the top pane is open (-Pause): the top pane starts no other action until the end (Exit-Finish).
if ($Pause) { $paneLock = try { Open-FinishLock $reviewPaneLockName } catch { $null } }
$run = Read-ReviewRun $Folder
if (-not $run) { throw "$Folder has no run.json: give the folder of a run of AspectReview -Questions." }
if ($run.mode -ne 'questions') { throw "$Folder is a run of AspectReview of the mode $($run.mode), not of -Questions: use FinishReview for a review." }

if ($Check) {
	if (-not $Agent) { throw 'Give -Agent with -Check.' }
	$result = Read-AnswerResult $Folder $Agent
	if (-not $result.Exists) { throw "$($result.Path) is missing." }
	if ($result.Problems.Count) {
		Write-Host "$($result.Path) has $($result.Problems.Count) problem$(if ($result.Problems.Count -ne 1) { 's' }):" -ForegroundColor Red
		foreach ($problem in $result.Problems) { Write-Host "  - $problem" }
		Exit-Finish 1
	}
	Write-Host "$($result.Path) is good: $(Format-AnswerCounts $result.Data)." -ForegroundColor Green
	Exit-Finish 0
}

$publish = $Action -in 'PublishComplete', 'Publish'
$complete = $Action -in 'PublishComplete', 'Complete'
$taskId = [string]$run.task
if ($complete -and -not $taskId) { throw 'run.json has no task: FinishAnswers cannot complete it.' }

$answers = @()
if ($publish) {
	$state = Get-AnswersState $Folder
	if (-not $Agent) {
		if (-not $state.Default) { throw "Give -Agent: $($state.Text)" }
		$Agent = $state.Default
	}
	$result = Read-AnswerResult $Folder $Agent
	if (-not $result.Exists) { throw "$($result.Path) is missing: the agent writes it at the end of the exchange." }
	if ($result.Problems.Count) { throw "$($result.Path) has a problem: $($result.Problems -join ' ') Let the agent correct it (FinishAnswers -Check)." }
	$answers = @($result.Data.answers | Where-Object { $_ })
}

# One run at a time for a folder: the top pane does not start another one, and two runs do not publish twice. A plan
# (-WhatIf), such as of an agent, changes nothing: it takes no lock, so the buttons of the top pane stay free, and leaves
# no record. A run that the lock stops leaves no record either: the run that holds the lock writes Finish.json.
if (-not $WhatIfPreference) {
	try { $lock = Open-FinishLock $reviewLockName } catch { throw 'Another FinishAnswers runs for these questions: wait for its end.' }
	# From here on, a failure leaves a record, which the top pane shows.
	$recordOnError = @{ agent = $Agent; action = $Action.ToLowerInvariant(); stage = 'plan' }
}

$threads = @($answers | Where-Object { $_.source -eq 'thread' })
$comments = @($answers | Where-Object { $_.source -eq 'comment' })
$notesAnswers = @($answers | Where-Object { $_.source -eq 'notes' })
$login = $null
$commentPlans = @()
$task = $null

Write-Host "Questions: $($run.name)" -ForegroundColor Cyan
if ($publish) { Write-Host "Answers of $Agent ($(Split-Path $result.Path -Leaf)): $(Format-AnswerCounts $result.Data). $("$($result.Data.summary)".Trim())" }
# The other agent says the same in other words: a second chance to choose its texts before the action.
$textsNotice = if ($publish) { Format-ReviewTextsNotice $Folder $state $Agent 'answers' -Asks:(-not $Yes -and -not $WhatIfPreference) -Auto:($Auto -and -not $Yes -and -not $WhatIfPreference) }
if ($textsNotice) { Write-Host $textsNotice -ForegroundColor Yellow }
Write-Host ''
Write-Host 'Plan:' -ForegroundColor Cyan
$failed = $false
foreach ($answer in $threads) {
	Write-Host "  - Reply in the thread $($answer.thread) of $($answer.pullRequest): $("$($answer.questionRu)".Trim())"
	if ((Invoke-ThreadReply $answer -Plan).Code) { $failed = $true }
}
if ($comments.Count) {
	$login = Get-GitHubLogin
	$commentPlans = @(foreach ($group in @($comments | Group-Object { [string]$_.pullRequest })) {
		$pullRequest = ConvertTo-GitHubPullRequest $group.Name
		$body = Format-AnswerComment @($group.Group)
		$found = Find-OwnComment $pullRequest $body $login
		Write-Host "  - $(if ($found) { "The comment with the answers is on $($pullRequest.Url) already: $($found.html_url)" } else { "Comment on $($pullRequest.Url), as $($login): $($group.Count) answer$(if ($group.Count -ne 1) { 's' }) after their questions" })"
		[pscustomobject]@{ PullRequest = $pullRequest; Body = $body; Url = $(if ($found) { [string]$found.html_url }) }
	})
}
if ($publish) { Write-Host "  - Add to the notes of the Question task: the links of the published answers$(if ($notesAnswers.Count) { ", and $($notesAnswers.Count) question$(if ($notesAnswers.Count -ne 1) { 's' }) with $(if ($notesAnswers.Count -ne 1) { 'their answers' } else { 'its answer' })" })." }
if ($complete -or ($publish -and $taskId)) {
	$session = Open-PaveTaskSession -Command 'FinishAnswers' -NoLogin:$NoLogin
	$task = Get-PaveReviewTask $session $taskId
	if (-not $task) { throw "ediProd has no task $taskId." }
}
if ($complete) {
	$cannot = $false
	$line = switch ([string]$task.P9_Status) {
		'CLS' { "The task $(Format-PaveTask $task) is completed already: no change." }
		{ $_ -in 'ASN', 'WRK', 'SUS', 'OPN' } { "Complete the task $(Format-PaveTask $task) with $questionMinutes minutes." }
		default { $failed = $true; $cannot = $true; "The task $(Format-PaveTask $task) has the status $($task.P9_Status): it cannot be completed." }
	}
	Write-Host "  - $line" -ForegroundColor $(if ($cannot) { 'Red' } else { 'Gray' })
}
# A failed plan leaves a record, as any failure after the lock, which the top pane shows; a plan of -WhatIf none.
if ($failed) { throw 'The plan failed: see above. FinishAnswers changes nothing.' }
if ($WhatIfPreference) { $recordOnError = $null; Exit-Finish 0 }
if (-not (Confirm-FinishPlan)) { $recordOnError = $null; Exit-Finish 0 -Close }

# ---- The action ----

# ediProd ends a session after a time: the plan can wait long for its answer, so the action opens its own session when
# it reaches ediProd.
if ($session) { try { Close-GlowSession $session } catch { }; $session = $null }

if ($publish) {
	$recordOnError.stage = 'threads'
	foreach ($answer in $threads) {
		Write-Host "Reply in the thread $($answer.thread)..." -ForegroundColor DarkGray
		$reply = Invoke-ThreadReply $answer
		if ($reply.Code) { throw "ReplyPR could not reply in the thread $($answer.thread) (exit code $($reply.Code)). The answers before it are published: run FinishAnswers again after the problem." }
		if ($reply.Url) { $published.Add($reply.Url) }
	}
	$recordOnError.stage = 'comments'
	foreach ($plan in $commentPlans) {
		$url = if ($plan.Url) { $plan.Url } else { Publish-AnswerComment $plan.PullRequest $plan.Body }
		Write-Host "The comment with the answers on $($plan.PullRequest.Url): $url" -ForegroundColor Green
		if ($url) { $published.Add($url) }
	}
	$recordOnError.stage = 'notes'
	$html = Format-AnswerNotes @($published) $notesAnswers
	if ($html) {
		if (-not $session) { $session = Open-PaveTaskSession -Command 'FinishAnswers' -NoLogin:$NoLogin }
		$added = Add-PaveTaskNotes $session $taskId $html
		Write-Host $(if ($added) { 'The notes of the Question task have the answers now.' } else { 'The notes of the Question task have these answers already.' }) -ForegroundColor Green
	}
}
if ($complete) {
	$recordOnError.stage = 'complete'
	if ($task.P9_Status -ne 'CLS') {
		if (-not $session) { $session = Open-PaveTaskSession -Command 'FinishAnswers' -NoLogin:$NoLogin }
		Complete-PaveTask $session $taskId $questionMinutes
		Write-Host "The task $(Format-PaveTask $task -OmitStatus) is completed." -ForegroundColor Green
	}
}
$recordOnError = $null
Add-FinishRecord @{ agent = $Agent; action = $Action.ToLowerInvariant(); code = 0; stage = 'done'; published = @($published) }
Write-Host "$([char]0x2714) Done: $(@($answerActionWords[$Action.ToLowerInvariant()]))$(if ($publish) { " the answers of $Agent" })." -ForegroundColor Green
Exit-Finish 0
