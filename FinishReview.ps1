<#
.SYNOPSIS
Publishes the comments of the result of a review of AspectReview, and completes the review with an action.

.DESCRIPTION
At the end of a review, each agent writes its result into Result_<agent>.json in the folder of the review
(Common\ReviewResult.ps1 gives the form): the action that it proposes, the heads that it reviewed, and the comments
with their weights. The top pane of the tab of AspectReview shows the results and starts FinishReview with the action of
a key or a click, in a pane of the same tab under the top pane (or in a new tab, when the tab cannot divide).
FinishReview shows the plan, and does it after Enter; from the top pane (-Auto), by itself after 5 seconds, unless you
press Esc in its pane. A failure in the plan, such as of the plan
of CompleteReview, stops it before a change. One FinishReview at a time runs for a review (Finish.lock).
  1. It checks the result file, and that the head of each pull request is still the head that the agent reviewed:
     before the plan, before the action, and before an approval or a request of changes. The plan also checks that each pull
     request with comments can get them: it is open, and you have no pending review of it.
  2. It publishes the comments of each pull request in one GitHub review (COMMENT) at that head: a comment with a path
     and a line on that line, the other comments in the text of the review. With -Conflict, the text also asks the
     author to resolve the conflicts with the base branch. A comment that you published at that head already is not
     published again; a comment of an earlier round, at another head, does not count.
  3. The action. Pass: CompleteReview -Pass -PullRequest with the pull requests of the review (-NoAspect for a code
     review). Iteration: CompleteReview -Iterate, without a request of changes on GitHub: the copy of the review task
     can go to another reviewer, and a request of changes of yours stays until you approve; the review of step 2 has the comments. An
     iteration needs comments or -Conflict.
     Question: AddQuestionTask with the links of the published questions. A review of pull requests without a task
     (mode pr) gets an approval or a request of changes on GitHub at the reviewed head instead, and a question needs no
     more.
  4. It records what it did in Finish.json in the folder of the review, also after an error.

With -Instruction (or -AskInstruction, which asks for the text in the editor), -Knowledge, or -NoteTask, the model does
the action: FinishReview first shows and checks the plan of the standard part, as without them. Then it gives the
action, the extras, and your text to a copy of the Codex session of the review (codex exec fork --ephemeral), which runs
FinishReview itself (FINISH_REVIEW_FORK marks its record, and Finish.fork.lock stops another FinishReview meanwhile),
and does what FinishReview does not, such as a change of the knowledge, a QUE task after the review, or other words of a
comment. The copy leaves no session; the session in the pane does not change. When the FinishReview of the copy failed
or did not run, FinishReview fails too.

-Check checks the result file of -Agent, for the agent that writes it: the exit code is 0 for a good file.

Exit codes:
  0    The action is done, the plan is shown (-WhatIf), the file is good (-Check), or you answered no or canceled.
  1    The result file has a problem, a pull request changed, or a step failed. The message tells what changed.
  130  Ctrl+C stopped FinishReview.
With -Pause, the exit code is 0 after the key (see -Pause): Finish.json has the result.

.PARAMETER Folder
The folder of the review: Review\<time>_<kind> in the folder of the job, with run.json.

.PARAMETER Agent
Whose result: Codex or Claude. Default: the agent with the only good result, or Codex when both results agree.

.PARAMETER Action
Pass, Iteration, or Question. Default: the outcome of the result.

.PARAMETER Conflict
The review asks the author to resolve the conflicts with the base branch.

.PARAMETER Knowledge
The copy of the Codex session also makes the change of the knowledge that the review proposed: in a new branch of a new
worktree (create-branch), with a commit and without a push.

.PARAMETER NoteTask
The copy of the Codex session also adds a QUE task after the review task for the developer, with the links of the
published comments in its notes.

.PARAMETER Instruction
Your text for the copy of the Codex session, such as other words for a comment.

.PARAMETER AskInstruction
Asks for -Instruction in the editor (micro).

.PARAMETER Check
Only checks the result file of -Agent.

.PARAMETER Yes
Does the plan without a question, such as in the copy of the Codex session. With redirected input, such as in the
shell of an agent, FinishReview needs it: it takes no answer from the input. An agent gives it after the user confirms
the plan of -WhatIf.

.PARAMETER NoLogin
Gives -NoLogin to CompleteReview and AddQuestionTask: they do not start EdiLogin.

.PARAMETER Auto
Does the plan by itself after -StartDelay seconds, without a question: the top pane gives it with a button. During the
wait, Esc (or N) cancels the action before a change, also when it came while the plan was built, and Enter starts it at
once. Esc of the top pane cancels it too (-CancelToken). Another action than the result proposes asks instead. A run
without a console stops: an agent gives -Yes after the user confirms the plan of -WhatIf.

.PARAMETER CancelToken
With -Auto: the token of this start, which the top pane writes into Finish.cancel when you press Esc there. Finish.start
gets the token and the end of the time of a cancel (started, canceled, asks, or ended), which the top pane shows.

.PARAMETER StartDelay
With -Auto: the seconds of the wait before the action, 0 to 60. Default: 5.

.PARAMETER Pause
Waits for a key at the end, also after an error, but not after the answer no, a cancel, or without a text of
-AskInstruction, when nothing changed: the top pane runs FinishReview in a pane of the tab (or in a new tab), which
stays open with the result until the key, so that you see which review is finished, and closes then. With -Pause, the
exit code is 0 after the key: Windows Terminal keeps a pane open after another exit code, and Finish.json has the
result. Finish.lock ends with the action, before the wait: the top pane shows the result at once. FinishReview holds
Finish.pane.lock from its start to its end: meanwhile the top pane grays its buttons, and starts no other action, which
would divide this pane. Ctrl+C still ends FinishReview at once with exit code 130: then close the pane yourself, in Rex
with a key.

.PARAMETER WhatIf
Shows the plan, and changes nothing on GitHub or in ediProd. When the other agent says the same in other words,
the plan writes Texts.md in the folder, a view of both texts.

.PARAMETER Help
Shows this help.

.EXAMPLE
FinishReview $folder -Agent Codex -Check
Checks Result_Codex.json in the folder of the review.

.EXAMPLE
FinishReview $folder -Action Iteration -Conflict
Shows the plan of an iteration with the result that both agents agree on, and does it after Enter.
#>
#Requires -Version 7.5
[CmdletBinding(SupportsShouldProcess)]
param(
	[Parameter(Position = 0)][string]$Folder,
	[ValidateSet('Codex', 'Claude')][string]$Agent,
	[ValidateSet('Pass', 'Iteration', 'Question')][string]$Action,
	[switch]$Conflict,
	[switch]$Knowledge,
	[switch]$NoteTask,
	[string]$Instruction,
	[switch]$AskInstruction,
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
. (Join-Path $PSScriptRoot 'Common\ReviewResult.ps1')
# Read-ExchangeHeader: the session of Codex in the header of its exchange file.
. (Join-Path $PSScriptRoot 'Common\PaneState.ps1')

$pwsh = (Get-Process -Id $PID).Path
$conflictText = 'Please resolve the conflicts with the base branch.'
$tick = [char]96
# The comments that this run published, for the record also after an error, and the lock of the folder.
$published = [System.Collections.Generic.List[object]]::new()
$recordOnError = $null
$lock = $null
$paneLock = $null
# With -Auto: why the plan asks before the action instead of the wait, such as another action than the result proposes.
$askReason = $null

# Ends FinishReview with the exit code. With -Pause, the pane of the top pane stays open with the result until a key, so
# that you see which review is finished, and then ends with exit code 0: Windows Terminal closes a pane only after exit
# code 0 (closeOnExit), and Finish.json has the result. Finish.lock ends before the wait: the action is over, and the top
# pane shows its result at once; Finish.pane.lock ends after the key: until then the top pane starts no other action,
# which would divide this pane. Close: no wait, such as after the answer no, when nothing changed.
function Exit-Finish {
	param([int]$Code, [switch]$Close)
	Set-FinishStartState 'ended' -IfOpen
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
	Write-Host "FinishReview: $($_.Exception.Message)" -ForegroundColor Red
	# After the start of the action, the record tells what was published.
	if ($recordOnError) { try { $recordOnError.code = 1; $recordOnError.error = $_.Exception.Message; $recordOnError.published = @($published); Add-FinishRecord $recordOnError } catch { } }
	Exit-Finish 1
}

# ---- GitHub ----

# All pages of a list of the GitHub API.
function Get-GitHubList {
	param([string]$Path, [string]$What)
	@(Invoke-GitHubApi @('--paginate', '--slurp', "$Path$(if ($Path.Contains('?')) { '&' } else { '?' })per_page=100") $What | ForEach-Object { $_ } | ForEach-Object { $_ })
}

function Get-CommentText { param([object]$Comment) "$($Comment.body)".Trim() }

# Whether a text is one of the blocks of the text of a review, which FinishReview joins with an empty line: a block can
# have more paragraphs, and a text inside a longer paragraph does not count.
function Test-BodyBlock {
	param([string]$Body, [string]$Text)
	$normal = { param($Value) ("$Value" -replace '\r\n', "`n").Trim() }
	("`n`n$(& $normal $Body)`n`n").Contains("`n`n$(& $normal $Text)`n`n")
}

# Publishes the comments of one pull request in one GitHub review at the head, and returns each comment with its link.
# A comment that you published already at this head, with the same text on the same line, or as a part of the text of a
# review of yours at this head, is not published again: it gets the link of then. A review of another round, at another
# head, does not count.
function Publish-PullRequestComments {
	param([object]$PullRequest, [string]$Head, [object[]]$Comments, [bool]$WithConflict, [string]$Login)
	$path = "repos/$($PullRequest.Owner)/$($PullRequest.Repository)/pulls/$($PullRequest.Number)"
	$own = @(Get-GitHubList "$path/comments" "return the comments of $($PullRequest.Url)" | Where-Object { [string]$_.user.login -eq $Login -and [string]$_.original_commit_id -eq $Head })
	$reviews = @(Get-GitHubList "$path/reviews" "return the reviews of $($PullRequest.Url)" | Where-Object { [string]$_.user.login -eq $Login -and [string]$_.commit_id -eq $Head })
	# The link of the first review of yours at this head whose text has the text as a block, or $null.
	$inReview = { param($Text) @($reviews | Where-Object { Test-BodyBlock $_.body $Text } | ForEach-Object { [string]$_.html_url })[0] }
	$links = [System.Collections.Generic.List[object]]::new()
	$inline = [System.Collections.Generic.List[object]]::new()
	$general = [System.Collections.Generic.List[object]]::new()
	foreach ($comment in $Comments) {
		$text = Get-CommentText $comment
		if ($comment.path) {
			$found = $own | Where-Object { [string]$_.path -eq [string]$comment.path -and "$($_.body)".Trim() -eq $text -and [int]$_.original_line -eq [int]$comment.line } | Select-Object -First 1
			if ($found) { $links.Add([pscustomobject]@{ Comment = $comment; Url = [string]$found.html_url; New = $false }) } else { $inline.Add($comment) }
		} elseif ($url = & $inReview $text) {
			$links.Add([pscustomobject]@{ Comment = $comment; Url = $url; New = $false })
		} else {
			$general.Add($comment)
		}
	}
	$body = (@(@($general | ForEach-Object { Get-CommentText $_ }) + @(if ($WithConflict -and -not (& $inReview $conflictText)) { $conflictText })) | Where-Object { $_ }) -join "`n`n"
	if (-not $inline.Count -and -not $body) { return @($links) }
	$payload = [ordered]@{ commit_id = $Head; event = 'COMMENT'; body = $body; comments = @(foreach ($comment in $inline) {
		$side = if ($comment.side) { ([string]$comment.side).ToUpperInvariant() } else { 'RIGHT' }
		$entry = [ordered]@{ path = [string]$comment.path; body = Get-CommentText $comment; line = [int]$comment.line; side = $side }
		if ($null -ne $comment.startLine) { $entry.start_line = [int]$comment.startLine; $entry.start_side = $side }
		$entry
	}) }
	$file = Join-Path ([IO.Path]::GetTempPath()) "finish-review-$([guid]::NewGuid().ToString('N')).json"
	[IO.File]::WriteAllText($file, (ConvertTo-Json -InputObject $payload -Depth 6), [Text.UTF8Encoding]::new($false))
	try {
		$review = Invoke-GitHubApi @('-X', 'POST', "$path/reviews", '--input', $file) "publish the comments on $($PullRequest.Url)"
	} finally {
		Remove-Item -LiteralPath $file -ErrorAction SilentlyContinue
	}
	$posted = if ($inline.Count) { @(Get-GitHubList "$path/reviews/$($review.id)/comments" "return the comments of the new review of $($PullRequest.Url)") } else { @() }
	foreach ($comment in $inline) {
		$match = $posted | Where-Object { [string]$_.path -eq [string]$comment.path -and "$($_.body)".Trim() -eq (Get-CommentText $comment) } | Select-Object -First 1
		$links.Add([pscustomobject]@{ Comment = $comment; Url = $(if ($match) { [string]$match.html_url } else { [string]$review.html_url }); New = $true })
	}
	foreach ($comment in $general) { $links.Add([pscustomobject]@{ Comment = $comment; Url = [string]$review.html_url; New = $true }) }
	@($links)
}

# Stops when a pull request changed after the review: its head on GitHub is not the head of the result.
function Assert-ReviewedHeads {
	param([string]$When)
	foreach ($url in $urls) {
		$info = Get-GitHubPullRequestInfo (ConvertTo-GitHubPullRequest $url)
		if ($info.Head -ne $heads[$url]) { throw "$url changed $($When): its head is $($info.Head), and the result has $($heads[$url]). Review the changes, or let the agent update the result." }
	}
}

# ---- Steps ----

# Runs a script of the scripts folder, such as CompleteReview.ps1, in a new PowerShell, and shows its output. Returns its
# exit code.
function Invoke-ScriptStep {
	param([string]$Name, [string[]]$Arguments)
	$output = @(& $pwsh -NoProfile -NonInteractive -File (Join-Path $PSScriptRoot $Name) @Arguments 2>&1 | ForEach-Object { "$_" })
	$code = $LASTEXITCODE
	foreach ($line in $output) { Write-Host "    $line" -ForegroundColor $(if ($code) { 'Red' } else { 'Gray' }) }
	$code
}

# The copy of the Codex session of the review does the action: codex exec fork, without a session file, in the folder
# of the agents. Its output goes to the console. Returns only its exit code.
function Invoke-ReviewFork {
	param([string]$Session, [string]$Directory, [string]$Prompt)
	Push-Location -LiteralPath $Directory
	try {
		$Prompt | & codex exec fork --ephemeral --skip-git-repo-check @codexAgentOptions $Session - | Out-Host
		[int]$LASTEXITCODE
	} finally {
		Pop-Location
	}
}

# The entries of Finish.json in the folder of the review.
function Read-FinishRecords {
	$file = Join-Path $Folder 'Finish.json'
	if (-not (Test-Path -LiteralPath $file)) { return @() }
	# -DateKind String: the times stay the texts in UTC that FinishReview wrote.
	@(try { [IO.File]::ReadAllText($file) | ConvertFrom-Json -DateKind String } catch { @() }) | Where-Object { $_ }
}

# Adds an entry to Finish.json in the folder of the review.
function Add-FinishRecord {
	param([hashtable]$Entry)
	$Entry.at = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
	Write-AgentFile (Join-Path $Folder 'Finish.json') (ConvertTo-Json -InputObject @(@(Read-FinishRecords) + [pscustomobject]$Entry) -Depth 8)
}

function Format-Command {
	param([string[]]$Parts)
	(@($Parts | ForEach-Object { if ($_ -match '[\s'']') { "'$($_.Replace("'", "''"))'" } else { $_ } })) -join ' '
}

# Tells the top pane that the time of a cancel of this start (-Auto, -CancelToken) ended before the wait: the question
# of this pane (asks), a cancel before it (canceled), or the end of the script (ended). IfOpen: only when no state of
# this start is there yet.
function Set-FinishStartState {
	param([string]$State, [switch]$IfOpen)
	if (-not $Auto -or -not $CancelToken) { return }
	$path = Join-Path $Folder $reviewStartName
	if ($IfOpen -and $(try { [IO.File]::ReadAllText($path).StartsWith("$CancelToken ") } catch { $false })) { return }
	try { [IO.File]::WriteAllText($path, "$CancelToken $State") } catch { }
}

# Asks before an action that changes GitHub or ediProd. The keys that came before the question, such as the rest of a
# text that went to the top pane, do not answer it. With redirected input, such as of an agent, nobody can answer: the
# action needs -Yes, which the agent gives after the user confirmed the plan.
function Confirm-FinishPlan {
	if ($Yes) { return $true }
	if ([Console]::IsInputRedirected) { throw 'Nobody can answer the question with redirected input: show the plan (-WhatIf) to the user, and give -Yes after the user confirms it.' }
	# A button of the top pane: the plan starts by itself, and Esc in this pane or in the top pane (Finish.cancel with the
	# token of this start) cancels it before a change, also an Esc that came while the plan was built: so the keys stay.
	# A sign of a wrong click asks instead.
	# A cancel that came before the question, from the top pane or an Esc of the time of the plan, counts here too. The
	# state asks comes first: after it, the top pane tells to answer no here, so no cancel of it comes later.
	if ($Auto -and $script:askReason) { Set-FinishStartState 'asks' }
	if ($Auto -and $script:askReason -and (Test-AgentCanceled (Join-Path $Folder $reviewCancelName) $CancelToken)) {
		Set-FinishStartState 'canceled'
		Write-Host 'Canceled: nothing changed.' -ForegroundColor Yellow
		Start-Sleep -Milliseconds 1500
		return $false
	}
	if ($Auto -and -not $script:askReason) { return Wait-AgentStart $StartDelay 'FinishReview' -CancelFile (Join-Path $Folder $reviewCancelName) -CancelToken $CancelToken -StateFile (Join-Path $Folder $reviewStartName) }
	Start-Sleep -Milliseconds 500
	try { while ([Console]::KeyAvailable) { $null = [Console]::ReadKey($true) } } catch { }
	if ($Auto) { Write-Host "$($script:askReason) Thus it asks." -ForegroundColor Yellow }
	$answer = Read-AgentYesNo 'Run it?' $true
	# The top pane tells the answer: after yes, a cancel there comes too late.
	if ($Auto) { Set-FinishStartState $(if ($answer) { 'started' } else { 'canceled' }) }
	$answer
}

# Opens a lock file of the folder for this run alone. The top pane opens the lock files for a moment every 2 seconds to
# see whether FinishReview runs (Test-ReviewFinishRuns): an open that meets it tries again for about a second. Throws
# when another process holds the file longer.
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

# Whether a copy of the Codex session of an earlier FinishReview runs the action of this review: that FinishReview
# holds Finish.fork.lock open.
function Test-ReviewForkRuns {
	$path = Join-Path $Folder $reviewForkLockName
	if (-not (Test-Path -LiteralPath $path)) { return $false }
	# The top pane opens the file for a moment every 2 seconds: only a file that stays held tells a copy that runs.
	for ($try = 1; $try -le 3; $try++) {
		try { $stream = [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None); $stream.Dispose(); return $false } catch { Start-Sleep -Milliseconds 150 }
	}
	$true
}

# ---- Main ----

$Folder = (Resolve-Path -LiteralPath $Folder).ProviderPath.TrimEnd('\', '/')
# The pane of the top pane is open (-Pause): the top pane starts no other action until the end (Exit-Finish).
if ($Pause) { $paneLock = try { Open-FinishLock $reviewPaneLockName } catch { $null } }
$run = Read-ReviewRun $Folder
if (-not $run) { throw "$Folder has no run.json: give the folder of a review of AspectReview." }

if ($Check) {
	if (-not $Agent) { throw 'Give -Agent with -Check.' }
	$result = Read-ReviewResult $Folder $Agent $run
	if (-not $result.Exists) { throw "$($result.Path) is missing." }
	# The findings of the third review of Gemini, when it is done: the result of an agent names each one
	# (Test-ReviewThirdAnswer). An action never waits for Gemini: the copy of a Codex session that does the action of the
	# key T (FINISH_REVIEW_FORK) checks the file without them, so that a later end of Gemini does not stop that action.
	$third = if ($env:FINISH_REVIEW_FORK) { [pscustomobject]@{ State = 'none' } } else { Read-ReviewThird $Folder $run }
	$problems = @($result.Problems) + @(if ($result.Data) { Test-ReviewThirdAnswer $result.Data $third })
	if ($problems.Count) {
		Write-Host "$($result.Path) has $($problems.Count) problem$(if ($problems.Count -ne 1) { 's' }):" -ForegroundColor Red
		foreach ($problem in $problems) { Write-Host "  - $problem" }
		Exit-Finish 1
	}
	Write-Host "$($result.Path) is good: $($result.Data.outcome), $(Format-ReviewComments $result.Data)." -ForegroundColor Green
	if ($third.State -in $reviewThirdRunning) { Write-Host "Gemini still reviews (Gemini.json, state $($third.State)): if it ends within the wait of your prompt, check its findings, and write this file again with the field gemini; else the field gemini keeps its state." -ForegroundColor Yellow }
	Exit-Finish 0
}

$state = Get-ReviewResultsState $Folder
if (-not $Agent) {
	if (-not $state.Default) { throw "Give -Agent: $($state.Text)" }
	$Agent = $state.Default
}
$result = Read-ReviewResult $Folder $Agent $run
if (-not $result.Exists) { throw "$($result.Path) is missing: the agent writes it at the end of the review." }
if ($result.Problems.Count) { throw "$($result.Path) has problems; the agent fixes them (FinishReview -Check): $($result.Problems -join ' ')" }
$data = $result.Data
if (-not $Action) { $Action = (Get-Culture).TextInfo.ToTitleCase([string]$data.outcome) }
$byModel = [bool]($Instruction -or $AskInstruction -or $Knowledge -or $NoteTask)
# The FinishReview of a copy of the Codex session tells its parent which record is its own.
$forkId = $env:FINISH_REVIEW_FORK

# One FinishReview at a time for a review: the top pane does not start another one, and two runs do not publish twice.
# While a copy of the Codex session runs, only the FinishReview of that copy runs. A run that the lock stops leaves no
# record: the run that holds the lock writes Finish.json.
if (-not $WhatIfPreference) {
	try { $lock = Open-FinishLock $reviewLockName } catch { throw 'Another FinishReview runs for this review: wait for its end.' }
	if (-not $forkId -and (Test-ReviewForkRuns)) { throw 'A copy of the Codex session runs the action of this review: wait for its end.' }
	# From here on, a failure leaves a record, which the top pane shows (not for -WhatIf, which changes nothing).
	$recordOnError = @{ agent = $Agent; action = $Action.ToLowerInvariant(); byModel = $byModel; conflict = [bool]$Conflict; stage = 'plan'; fork = $forkId }
}

$mode = if ($run.mode) { [string]$run.mode } else { 'aspect' }
$task = [string]$run.task
if ($mode -ne 'pr' -and -not $task) { throw "run.json of $Folder has no task." }
$comments = @($data.comments | Where-Object { $_ })
$heads = @{}
foreach ($entry in @($data.pullRequests)) { $heads[[string]$entry.url] = [string]$entry.head }
$urls = @($data.pullRequests | ForEach-Object { [string]$_.url })
$changes = @($urls | Where-Object { $url = $_; @($comments | Where-Object { $_.pullRequest -eq $url -and $_.weight -eq 'required' }).Count })
if (-not $changes.Count) { $changes = @($urls | Where-Object { $url = $_; @($comments | Where-Object { $_.pullRequest -eq $url }).Count }) }
if (-not $changes.Count) { $changes = $urls }

if ($AskInstruction) {
	# A cancel that came already, from the top pane or an Esc of this pane, stops before the editor.
	if ($Auto -and (Test-AgentCanceled (Join-Path $Folder $reviewCancelName) $CancelToken)) {
		$recordOnError = $null
		Set-FinishStartState 'canceled'
		Write-Host 'Canceled: nothing changed.' -ForegroundColor Yellow
		Start-Sleep -Milliseconds 1500
		Exit-Finish 0 -Close
	}
	$Instruction = Read-AgentText (Join-Path $Folder 'Instruction.md') $Instruction '# Your text for the copy of the Codex session. This line goes away.'
	if (-not $Instruction) { $recordOnError = $null; Write-Host 'No text: FinishReview stops.' -ForegroundColor Yellow; Exit-Finish 0 -Close }
}

# ---- The plan ----

Write-Host "Review: $($run.name)" -ForegroundColor Cyan
Write-Host "Result of $Agent ($(Split-Path $result.Path -Leaf)): $($data.outcome), $(Format-ReviewComments $data). $($data.reason)"
# The other agent says the same in other words: a second chance to choose its texts before the action.
$textsNotice = Format-ReviewTextsNotice $Folder $state $Agent -Asks:(-not $Yes -and -not $WhatIfPreference) -Auto:($Auto -and -not $Yes -and -not $WhatIfPreference -and $Action.ToLowerInvariant() -eq [string]$data.outcome)
if ($textsNotice) { Write-Host $textsNotice -ForegroundColor Yellow }
if ($Action.ToLowerInvariant() -ne [string]$data.outcome) {
	$askReason = "The result proposes $($data.outcome), and you chose $($Action.ToLowerInvariant())."
	Write-Host $askReason -ForegroundColor Yellow
}
if ($state.Differences.Count) { Write-Host "The results differ: $($state.Differences -join '; ')" -ForegroundColor Yellow }

# The plan of the standard part, also for a copy of the Codex session: the heads now, and the plans of CompleteReview,
# AddQuestionTask, or GitHub. A failure stops FinishReview before a change. In the tab of the top pane, the plan can sign
# in to ediProd (without -NoLogin): the copy cannot.
$login = [string](Get-GitHubLogin)
Assert-ReviewedHeads 'after the review'
$pullRequests = @(foreach ($url in $urls) {
	ConvertTo-GitHubPullRequest $url | Select-Object *, @{ n = 'Head'; e = { $heads[$url] } }, @{ n = 'Comments'; e = { @($comments | Where-Object { $_.pullRequest -eq $url }) } }
})
Write-Host ''
Write-Host "Plan$(if ($byModel) { ' of the standard part' }):" -ForegroundColor Cyan
foreach ($pullRequest in $pullRequests) {
	$count = @($pullRequest.Comments).Count
	if ($count -or $Conflict) {
		$inline = @($pullRequest.Comments | Where-Object { $_.path }).Count
		Write-Host "  - $($pullRequest.Url): a GitHub review with $count comment$(if ($count -ne 1) { 's' }) at $($pullRequest.Head.Substring(0, 8)) ($inline on lines$(if ($Conflict) { ', and the request to resolve the conflicts' }))."
	} else {
		Write-Host "  - $($pullRequest.Url): no comments."
	}
}
# The comments go on GitHub first: a pull request that cannot get them stops the plan, before a change.
foreach ($pullRequest in @($pullRequests | Where-Object { @($_.Comments).Count -or $Conflict })) {
	$commentPlan = Get-GitHubReviewPlan (ConvertTo-GitHubPullRequest $pullRequest.Url) $login 'COMMENTED'
	if ($commentPlan.Problem) { throw "$($pullRequest.Url) cannot get the comments: $($commentPlan.Problem)." }
}
$taskArguments = @($task) + @(if ($NoLogin) { '-NoLogin' })
# A code review has no aspect review in Crikey.
$passArguments = @('-Pass') + @(if ($mode -eq 'code') { '-NoAspect' }) + @('-PullRequest', ($urls -join ','))
# An iteration requests no changes on GitHub: another reviewer can take the copy of the review task (CompleteReview).
$iterateArguments = @('-Iterate')
$planCode = 0
switch ($Action) {
	'Pass' {
		if ($mode -eq 'pr') {
			Write-Host "  - Approve $($urls -join ', ') on GitHub."
		} else {
			Write-Host "  - CompleteReview $($passArguments -join ' '):"
			$planCode = Invoke-ScriptStep 'CompleteReview.ps1' ($taskArguments + $passArguments + @('-WhatIf'))
		}
	}
	'Iteration' {
		# The developer gets the comments, or the request to resolve the conflicts: an iteration without them has nothing to
		# do. Your text can add comments: the FinishReview of the copy of the Codex session checks them then.
		if (-not $comments.Count -and -not $Conflict -and -not $Instruction) { throw 'An iteration needs comments to publish, or -Conflict, and the result has none.' }
		if ($mode -eq 'pr') {
			Write-Host "  - Request changes on $($changes -join ', ') on GitHub."
		} else {
			Write-Host "  - CompleteReview $($iterateArguments -join ' '):"
			$planCode = Invoke-ScriptStep 'CompleteReview.ps1' ($taskArguments + $iterateArguments + @('-WhatIf'))
		}
	}
	'Question' {
		if (-not $comments.Count) { throw 'A question needs comments to publish, and the result has none.' }
		if ($mode -eq 'pr') {
			Write-Host '  - The questions need no more: the author answers in the pull request.'
		} else {
			# The plan has no links of the questions yet: the links of the pull requests pass the check of the links.
			Write-Host '  - AddQuestionTask with the links of the published questions (here its plan with the links of the pull requests):'
			$planCode = Invoke-ScriptStep 'AddQuestionTask.ps1' ($taskArguments + @('-Link', ($urls -join ','), '-WhatIf'))
		}
	}
}
# The plan of GitHub for a review without a task: a pull request that cannot get the review stops here.
if ($mode -eq 'pr' -and $Action -ne 'Question') {
	$reviewState = if ($Action -eq 'Pass') { 'APPROVED' } else { 'CHANGES_REQUESTED' }
	foreach ($pullRequest in @($pullRequests | Where-Object { $Action -eq 'Pass' -or $_.Url -in $changes })) {
		$plan = Get-GitHubReviewPlan (ConvertTo-GitHubPullRequest $pullRequest.Url) $login $reviewState
		if ($plan.Problem) { throw "$($pullRequest.Url) cannot get the review: $($plan.Problem)." }
	}
}
if ($planCode) { throw "The plan of the action failed (exit code $planCode): see above. FinishReview publishes nothing." }

if ($byModel) {
	$session = @($run.sessions | Where-Object { $_.agent -eq 'Codex' })[0].session
	if (-not $session) { $session = (Read-ExchangeHeader (Join-Path $Folder 'Comm_Codex.md')).Session }
	if ("$session" -notmatch '^[0-9A-Fa-f-]{36}$') { throw 'The text and the extras go to a copy of the Codex session, and this review has no Codex session with an ID.' }
	$directory = if ($run.agentFolder -and (Test-Path -LiteralPath $run.agentFolder)) { [string]$run.agentFolder } else { $Folder }
	# The command of the standard part: the action that you chose, also when your text changes the result file.
	$selfCommand = Format-Command (@('pwsh', '-NoProfile', '-File', (Join-Path $PSScriptRoot 'FinishReview.ps1'), $Folder, '-Agent', $Agent, '-Action', $Action) + @(if ($Conflict) { '-Conflict' }) + @('-Yes', '-NoLogin'))
	$checkCommand = Format-Command @('pwsh', '-NoProfile', '-File', (Join-Path $PSScriptRoot 'FinishReview.ps1'), $Folder, '-Agent', $Agent, '-Check')
	$actionText = if ($mode -eq 'pr') {
		@{ Pass = 'одобрить PR на GitHub'; Iteration = 'опубликовать замечания и запросить изменения (request changes) в PR'; Question = 'опубликовать вопросы в PR' }[$Action]
	} else {
		@{ Pass = 'одобрить и завершить задачу'; Iteration = 'итерация: опубликовать замечания комментариями и создать итерацию, без запроса изменений'; Question = 'вопрос: опубликовать вопросы и создать задачу Question' }[$Action]
	}
	$lines = [System.Collections.Generic.List[string]]::new()
	$lines.Add('Это копия твоей сессии ревью без окна: я выбрал в верхней панели вкладки действие по итогу ревью. Отвечать мне некому: не задавай вопросов и не жди подтверждения. Моё подтверждение — это сообщение.')
	$lines.Add('')
	$lines.Add("- Действие: $actionText, по итогу $Agent ($tick$($result.Path)$tick).")
	$lines.Add("- Его стандартную часть делает команда $tick$selfCommand${tick}: она публикует комментарии файла итога$(if ($Conflict) { ', просит разрешить конфликты с базовой веткой' })$(if ($mode -eq 'pr') { ' и делает ревью PR на GitHub' } else { ' и завершает задачу' }). Выполни её, а не skills ``ediprod-review-*`` и не ``gh``: она сама вызывает их команды. Если она закончилась не с кодом 0, дополнений не делай: напиши её ошибку.")
	if ($Knowledge) { $lines.Add('- Дополнение: внеси правку knowledge, которую предложило ревью, в новую ветку: создай её skill `create-branch` в новом worktree репозитория этого knowledge, правь по правилам knowledge и с проверкой стиля, закоммить и не пушь. Основной клон и его ветку не меняй. Напиши путь worktree и ветку.') }
	if ($NoteTask) { $lines.Add('- Дополнение: после задачи ревью создай задачу QUE для разработчика, со ссылками на опубликованные комментарии в её notes.') }
	if ($Instruction) {
		$lines.Add("- Моё указание: $($Instruction.Trim())")
		$lines.Add("  Если оно меняет комментарии, сначала исправь файл итога и проверь его командой $tick$checkCommand$tick, затем выполни команду. Если оно меняет действие, замени в команде ``-Action``. Что команда не делает, сделай сам по правилам ревью.")
	}
	$lines.Add('')
	$lines.Add('В конце коротко напиши по-русски, что сделано, со ссылками.')
	$prompt = $lines -join "`n"
	Write-Host ''
	Write-Host "Then a copy of the Codex session $session (codex exec fork --ephemeral) in $directory gets this message, and does the action:" -ForegroundColor Cyan
	foreach ($line in $lines) { Write-Host "    $line" }
	if ($WhatIfPreference) { Exit-Finish 0 }
	if (-not (Confirm-FinishPlan)) { $recordOnError = $null; Exit-Finish 0 -Close }
	$recordOnError.stage = 'copy'
	# The copy runs FinishReview itself: the lock of this run would stop it. Finish.fork.lock stops another FinishReview
	# meanwhile; FINISH_REVIEW_FORK lets the FinishReview of the copy run, and marks its record.
	$forkLock = Open-FinishLock $reviewForkLockName
	$lock.Dispose()
	$lock = $null
	$id = [guid]::NewGuid().ToString('N')
	$env:FINISH_REVIEW_FORK = $id
	try {
		$code = Invoke-ReviewFork $session $directory $prompt
	} finally {
		Remove-Item env:FINISH_REVIEW_FORK -ErrorAction SilentlyContinue
		# With -Pause, Finish.lock again before the end of the lock of the copy: the top pane sees no time without a lock
		# until the record of the action (Exit-Finish ends it).
		if ($Pause) { $lock = try { Open-FinishLock $reviewLockName } catch { $null } }
		$forkLock.Dispose()
	}
	# The result of the standard part: the last record of the FinishReview of the copy.
	$inner = @(Read-FinishRecords | Where-Object { $_.fork -eq $id }) | Select-Object -Last 1
	$standard = if (-not $inner) { 'not run' } elseif ($inner.code) { "failed: $($inner.stage)" } else { 'done' }
	$total = if ($code) { $code } elseif (-not $inner -or $inner.code) { 1 } else { 0 }
	$recordOnError = $null
	Add-FinishRecord @{ agent = $Agent; action = $Action.ToLowerInvariant(); byModel = $true; conflict = [bool]$Conflict; knowledge = [bool]$Knowledge; noteTask = [bool]$NoteTask; instruction = $Instruction; code = $total; forkCode = $code; standard = $standard }
	if ($code) { Write-Host "The copy of the Codex session ended with exit code $code." -ForegroundColor Red; Exit-Finish 1 }
	if (-not $inner) { Write-Host 'The copy did not run FinishReview: nothing is published, and the review task did not change. See its answer above.' -ForegroundColor Red; Exit-Finish 1 }
	if ($inner.code) { Write-Host 'The copy ran FinishReview, and it failed: see above.' -ForegroundColor Red; Exit-Finish 1 }
	Write-Host "$([char]0x2714) Done through the copy of the Codex session: $($Action.ToLowerInvariant()) by the result of $Agent." -ForegroundColor Green
	Exit-Finish 0
}
if ($WhatIfPreference) { Exit-Finish 0 }
if (-not (Confirm-FinishPlan)) { $recordOnError = $null; Exit-Finish 0 -Close }

# ---- The action ----

$recordOnError.stage = 'action'
# The time to read the plan can be long: the heads again before the publication.
Assert-ReviewedHeads 'while you read the plan'
foreach ($pullRequest in $pullRequests) {
	if (-not @($pullRequest.Comments).Count -and -not $Conflict) { continue }
	$links = @(Publish-PullRequestComments $pullRequest $pullRequest.Head @($pullRequest.Comments) ([bool]$Conflict) $login)
	foreach ($link in $links) { $published.Add([pscustomobject]@{ pullRequest = $pullRequest.Url; url = $link.Url; weight = [string]$link.Comment.weight; new = $link.New }) }
	Write-Host "Published on $($pullRequest.Url): $(@($links | Where-Object New).Count) new, $(@($links | Where-Object { -not $_.New }).Count) published before." -ForegroundColor Green
}
# An approval or a request of changes goes on the reviewed head only. An iteration of a task requests no changes: a
# push of the developer after the comments does not stop it.
if ($Action -eq 'Pass' -or ($Action -eq 'Iteration' -and $mode -eq 'pr')) { Assert-ReviewedHeads 'before the action' }
$code = 0
switch ($Action) {
	'Pass' {
		if ($mode -eq 'pr') {
			foreach ($pullRequest in $pullRequests) {
				# A new object: the plan adds Head and Author to it.
				$plan = Get-GitHubReviewPlan (ConvertTo-GitHubPullRequest $pullRequest.Url) $login 'APPROVED'
				if ($plan.Problem) { throw "$($pullRequest.Url) cannot get an approval: $($plan.Problem)." }
				if ($plan.Head -ne $pullRequest.Head) { throw "$($pullRequest.Url) changed before the approval: its head is $($plan.Head)." }
				if (-not $plan.Skip) { Submit-GitHubReview $plan 'APPROVED' }
				Write-Host "Approved $($pullRequest.Url)." -ForegroundColor Green
			}
		} else {
			$code = Invoke-ScriptStep 'CompleteReview.ps1' ($taskArguments + $passArguments)
		}
	}
	'Iteration' {
		if ($mode -eq 'pr') {
			foreach ($pullRequest in @($pullRequests | Where-Object { $_.Url -in $changes })) {
				$plan = Get-GitHubReviewPlan (ConvertTo-GitHubPullRequest $pullRequest.Url) $login 'CHANGES_REQUESTED'
				if ($plan.Problem) { throw "$($pullRequest.Url) cannot get a request of changes: $($plan.Problem)." }
				if ($plan.Head -ne $pullRequest.Head) { throw "$($pullRequest.Url) changed before the request of changes: its head is $($plan.Head)." }
				if (-not $plan.Skip) { Submit-GitHubReview $plan 'CHANGES_REQUESTED' 'Please address the review comments.' }
				Write-Host "Requested changes on $($pullRequest.Url)." -ForegroundColor Green
			}
		} else {
			$code = Invoke-ScriptStep 'CompleteReview.ps1' ($taskArguments + $iterateArguments)
		}
	}
	'Question' {
		if ($mode -ne 'pr') {
			$questions = @($published | Where-Object { $_.weight -eq 'question' } | ForEach-Object { $_.url } | Select-Object -Unique)
			if (-not $questions.Count) { $questions = @($published | ForEach-Object { $_.url } | Select-Object -Unique) }
			$code = Invoke-ScriptStep 'AddQuestionTask.ps1' ($taskArguments + @('-Link', ($questions -join ',')))
		}
	}
}
$recordOnError = $null
Add-FinishRecord @{ agent = $Agent; action = $Action.ToLowerInvariant(); byModel = $false; conflict = [bool]$Conflict; published = @($published); code = $code; stage = 'action'; fork = $forkId }
if ($code) { Write-Host "The last step ended with exit code ${code}: the published comments stay. Run FinishReview again after the problem: it does not publish them again." -ForegroundColor Red; Exit-Finish 1 }
Write-Host "$([char]0x2714) Done: $($Action.ToLowerInvariant()) by the result of $Agent." -ForegroundColor Green
Exit-Finish 0
