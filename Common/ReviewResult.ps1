# The result files of a review of AspectReview: each agent writes Result_<agent>.json in the folder of the review when
# the review ends, and FinishReview publishes the comments of one of them and completes the review with the action that
# you choose in the top pane (Common\AspectReviewPane.ps1). The pane and FinishReview load this file; it loads nothing.
#
# The form of the file (version 1):
#   outcome        pass, iteration, or question: the action that the agent proposes.
#   reason         Why, in a sentence or two.
#   pullRequests   Each pull request of the review: url, and head, the SHA of the head that the agent reviewed.
#   comments       The comments to publish: pullRequest (its url), path and line (a line of the diff of the file, on the
#                  side RIGHT, or LEFT for a deleted line; startLine for more lines), or no path and no line for a
#                  comment of the pull request; weight (required, optional, or question); and body, the English text.
# The action follows the weights: pass has only optional comments, iteration has a required one, and question has a
# question and no required comment.

$reviewOutcomes = 'pass', 'iteration', 'question'
$reviewWeights = 'required', 'optional', 'question'
$reviewAgents = 'Codex', 'Claude'

function Get-ReviewResultPath {
	param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][string]$Agent)
	Join-Path $Folder "Result_$Agent.json"
}

# A file that an agent can write now, read with shared access, or $null.
function Read-ReviewText {
	param([Parameter(Mandatory)][string]$Path)
	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
	try {
		$stream = [IO.FileStream]::new($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
		try { [IO.StreamReader]::new($stream, [Text.UTF8Encoding]::new($false)).ReadToEnd() } finally { $stream.Dispose() }
	} catch { $null }
}

# The run.json of the folder of a review, or $null.
function Read-ReviewRun {
	param([Parameter(Mandatory)][string]$Folder)
	$text = Read-ReviewText (Join-Path $Folder 'run.json')
	if (-not $text) { return $null }
	try { $text | ConvertFrom-Json } catch { $null }
}

# The lines of a diff of one file that GitHub takes a comment on: the lines of its hunks, on the side RIGHT (the new
# file: context and added lines) and LEFT (the old file: context and deleted lines). Each side maps a line to the number
# of its hunk: a comment on more lines must stay in one hunk.
function Get-ReviewDiffLines {
	param([Parameter(Mandatory)][string]$Path)
	$lines = @{ RIGHT = [System.Collections.Generic.Dictionary[int, int]]::new(); LEFT = [System.Collections.Generic.Dictionary[int, int]]::new() }
	$text = Read-ReviewText $Path
	if (-not $text) { return $lines }
	$old = 0
	$new = 0
	$hunk = 0
	$inHunk = $false
	foreach ($line in $text -split '\r?\n') {
		if ($line -match '^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@') {
			$old = [int]$Matches[1]
			$new = [int]$Matches[2]
			$hunk++
			$inHunk = $true
			continue
		}
		if (-not $inHunk -or -not $line) { continue }
		switch ($line[0]) {
			' ' { $lines.LEFT[$old] = $hunk; $lines.RIGHT[$new] = $hunk; $old++; $new++ }
			'-' { $lines.LEFT[$old] = $hunk; $old++ }
			'+' { $lines.RIGHT[$new] = $hunk; $new++ }
			'\' { }
			default { $inHunk = $false }
		}
	}
	$lines
}

# The copy of a pull request (GetPR): Head, the head of the copy, and Files, the path of the diff of each changed file
# by its path; $null without a copy.
function Get-ReviewCopy {
	param([string]$CopyFolder)
	if (-not $CopyFolder) { return $null }
	$text = Read-ReviewText (Join-Path $CopyFolder 'pr.json')
	if (-not $text) { return $null }
	$copy = try { $text | ConvertFrom-Json } catch { return $null }
	$files = @{}
	foreach ($file in @($copy.files | Where-Object { $_ -and $_.path })) { $files[[string]$file.path] = $(if ($file.diff) { Join-Path $CopyFolder ([string]$file.diff) }) }
	[pscustomobject]@{ Head = [string]$copy.pullRequest.headOid; Files = $files }
}

function Test-ReviewSha { param([object]$Value) "$Value" -match '^[0-9a-f]{40}$' }
function Get-ReviewInt { param([object]$Value) if ($Value -is [int] -or $Value -is [long]) { [int]$Value } elseif ("$Value" -match '^\d+$') { [int]"$Value" } else { $null } }

# The problems of the data of a result file for the review of run.json, as messages for the agent that wrote it. An
# empty list: the file is good.
function Test-ReviewResultData {
	param([Parameter(Mandatory)][object]$Data, [object]$Run)
	$problems = [System.Collections.Generic.List[string]]::new()
	$outcome = [string]$Data.outcome
	if ($outcome -notin $reviewOutcomes) { $problems.Add("outcome must be pass, iteration, or question, not '$outcome'.") }
	if (-not "$($Data.reason)".Trim()) { $problems.Add('reason is empty: tell why in a sentence or two.') }
	$reviewed = @($Run.pullRequests | Where-Object { $_ -and $_.url })
	$urls = @($reviewed | ForEach-Object { [string]$_.url })
	$given = @{}
	$copies = @{}
	foreach ($entry in $reviewed) {
		$copy = Get-ReviewCopy $entry.folder
		# The head of the copy, by whose diff the lines are checked; without a copy, the head of the start of the review.
		if (-not $copy) { $copy = [pscustomobject]@{ Head = [string]$entry.head; Files = $null } } elseif (-not $copy.Head) { $copy.Head = [string]$entry.head }
		$copies[[string]$entry.url] = $copy
	}
	foreach ($entry in @($Data.pullRequests | Where-Object { $_ })) {
		$url = [string]$entry.url
		if ($urls.Count -and $url -notin $urls) { $problems.Add("pullRequests: $url is not a pull request of this review ($($urls -join ', '))."); continue }
		if (-not (Test-ReviewSha $entry.head)) {
			$problems.Add("pullRequests: the head of $url must be the SHA (40 characters) of the head that you reviewed.")
		} elseif ($copies[$url] -and (Test-ReviewSha $copies[$url].Head) -and $entry.head -ne $copies[$url].Head) {
			$problems.Add("pullRequests: the head of $url is $($entry.head), and the lines of the comments are checked against the copy of $($copies[$url].Head) (pullRequest.headOid in pr.json). Give that head; when the pull request changed, review the changes with a new copy (GetPR -Since) first.")
		}
		$given[$url] = [string]$entry.head
	}
	foreach ($url in $urls) { if (-not $given.ContainsKey($url)) { $problems.Add("pullRequests: $url is missing, with the head that you reviewed.") } }
	# Each diff is read once.
	$diffs = @{}
	$number = 0
	$weights = @{}
	foreach ($comment in @($Data.comments | Where-Object { $_ })) {
		$number++
		$what = "comment $number"
		$url = [string]$comment.pullRequest
		if (-not $given.ContainsKey($url) -and -not ($urls.Count -eq 0 -and $url)) { $problems.Add("$($what): pullRequest must be one of pullRequests, not '$url'.") }
		$weight = [string]$comment.weight
		if ($weight -notin $reviewWeights) { $problems.Add("$($what): weight must be required, optional, or question, not '$weight'.") } else { $weights[$weight] = 1 + [int]$weights[$weight] }
		if (-not "$($comment.body)".Trim()) { $problems.Add("$($what): body is empty.") }
		$path = [string]$comment.path
		$line = Get-ReviewInt $comment.line
		if (-not $path -and $null -eq $comment.line) { continue }
		if (-not $path -or -not $line -or $line -lt 1) { $problems.Add("$($what): give path and line (a number from 1), or neither for a comment of the pull request."); continue }
		$side = if ($comment.side) { [string]$comment.side } else { 'RIGHT' }
		if ($side -cnotin 'RIGHT', 'LEFT') { $problems.Add("$($what): side must be RIGHT or LEFT in capitals, not '$side'."); continue }
		$start = if ($null -ne $comment.startLine) { Get-ReviewInt $comment.startLine }
		if ($null -ne $comment.startLine -and (-not $start -or $start -ge $line)) { $problems.Add("$($what): startLine must be a number less than line."); continue }
		$files = $copies[$url].Files
		if ($null -eq $files) { continue }
		if (-not $files.ContainsKey($path)) { $problems.Add("$($what): $path is not a file of the changes of $url."); continue }
		if (-not $files[$path]) { continue }
		if (-not $diffs.ContainsKey($files[$path])) { $diffs[$files[$path]] = Get-ReviewDiffLines $files[$path] }
		$diff = $diffs[$files[$path]]
		$outside = @(foreach ($check in @($start, $line | Where-Object { $_ })) {
			if (-not $diff[$side].ContainsKey($check)) { $check; $problems.Add("$($what): line $check of $path (side $side) is not in the diff of $url. GitHub takes a comment only on a line of the diff: the number of the line in the file, in its new version for RIGHT and in its old one for LEFT, inside a hunk. Give such a line, or no path and line for a comment of the pull request.") }
		})
		if ($start -and -not $outside.Count -and $diff[$side][$start] -ne $diff[$side][$line]) { $problems.Add("$($what): startLine $start and line $line of $path are in different hunks of the diff: GitHub takes more lines only in one hunk.") }
	}
	switch ($outcome) {
		'pass' { if ($weights['required'] -or $weights['question']) { $problems.Add('outcome pass has only optional comments: a required comment needs iteration, and a question needs question.') } }
		'iteration' { if (-not $weights['required']) { $problems.Add('outcome iteration needs a required comment.') } }
		'question' { if (-not $weights['question']) { $problems.Add('outcome question needs a comment with the weight question.') } elseif ($weights['required']) { $problems.Add('outcome question has no required comment: a required comment needs iteration.') } }
	}
	@($problems)
}

# The result file of an agent: Agent, Path, Exists, Written (the time of the file, UTC), Data, and Problems.
function Read-ReviewResult {
	param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][string]$Agent, [object]$Run)
	$path = Get-ReviewResultPath $Folder $Agent
	$result = [pscustomobject]@{ Agent = $Agent; Path = $path; Exists = $false; Written = $null; Data = $null; Problems = @() }
	$text = Read-ReviewText $path
	if ($null -eq $text) { return $result }
	$result.Exists = $true
	$result.Written = try { [IO.File]::GetLastWriteTimeUtc($path) } catch { $null }
	$data = try { $text | ConvertFrom-Json -ErrorAction Stop } catch { $result.Problems = @("$path is not JSON: $($_.Exception.Message)"); return $result }
	# An empty text, null, or an array, such as a file that the agent still writes.
	# -is [pscustomobject] tells PSObject, which a wrapped array is too: the type itself tells an object of JSON.
	if ($null -eq $data -or $data.GetType() -ne [System.Management.Automation.PSCustomObject]) { $result.Problems = @("$path must hold one JSON object."); return $result }
	$result.Data = $data
	if (-not $Run) { $Run = Read-ReviewRun $Folder }
	$result.Problems = @(Test-ReviewResultData $data $Run)
	$result
}

# The comments of a result by their weight, such as "3 comments (2 required, 1 question)".
function Format-ReviewComments {
	param([object]$Data)
	$comments = @($Data.comments | Where-Object { $_ })
	if (-not $comments.Count) { return 'no comments' }
	$parts = @(foreach ($weight in $reviewWeights) { $count = @($comments | Where-Object { $_.weight -eq $weight }).Count; if ($count) { "$count $weight" } })
	"$($comments.Count) comment$(if ($comments.Count -ne 1) { 's' }) ($($parts -join ', '))"
}

# The place of a comment, for a comparison: the pull request, the file, the line, and the weight.
function Get-ReviewCommentKey {
	param([object]$Comment)
	$number = if ("$($Comment.pullRequest)" -match '/pull/(\d+)') { "#$($Matches[1])" } else { "$($Comment.pullRequest)" }
	$place = if ($Comment.path) { "$($Comment.path):$($Comment.line)" } else { 'the pull request' }
	"$number $place ($($Comment.weight))"
}

# The differences of two good results: the outcome, and the places of the comments with the number of comments of each
# place. The words of two agents differ: Compare-ReviewTexts gives them apart.
function Compare-ReviewResults {
	param([Parameter(Mandatory)][object]$First, [Parameter(Mandatory)][object]$Second)
	$differences = [System.Collections.Generic.List[string]]::new()
	if ($First.Data.outcome -ne $Second.Data.outcome) { $differences.Add("outcome: $($First.Agent) $($First.Data.outcome), $($Second.Agent) $($Second.Data.outcome)") }
	$a = @($First.Data.comments | Where-Object { $_ } | ForEach-Object { Get-ReviewCommentKey $_ })
	$b = @($Second.Data.comments | Where-Object { $_ } | ForEach-Object { Get-ReviewCommentKey $_ })
	foreach ($key in $a) { if ($key -notin $b) { $differences.Add("only $($First.Agent): $key") } }
	foreach ($key in $b) { if ($key -notin $a) { $differences.Add("only $($Second.Agent): $key") } }
	# The same places with other numbers of comments, such as two comments of the pull request against one.
	foreach ($key in @($a | Where-Object { $_ -in $b } | Select-Object -Unique)) {
		$inFirst = @($a | Where-Object { $_ -eq $key }).Count
		$inSecond = @($b | Where-Object { $_ -eq $key }).Count
		if ($inFirst -ne $inSecond) { $differences.Add("$($key): $($First.Agent) $inFirst, $($Second.Agent) $inSecond") }
	}
	@($differences)
}

# ---- The third review: Gemini (Common\GeminiReview.ps1) ----

# Gemini reviews the same pull requests alone and writes Gemini.json, its state, and Result_Gemini.json, a result of
# this form whose comments have IDs (G1, G2, ...). Each agent checks the findings after its own result, and its result
# tells which it took: gemini.accepted and gemini.rejected, the IDs; or gemini.state when Gemini had no result.
$reviewThirdAgent = 'Gemini'
$reviewThirdRunning = 'queued', 'waiting', 'running'

# The third review of a folder: State (the state of Gemini.json; none without it; stale for a state of a run that lasts
# too long), Status (Gemini.json), Result (Read-ReviewResult of Result_Gemini.json, when Gemini is done), and Findings
# (its comments with their IDs).
function Read-ReviewThird {
	param([Parameter(Mandatory)][string]$Folder, [object]$Run)
	$text = Read-ReviewText (Join-Path $Folder 'Gemini.json')
	$status = if ($text) { try { $text | ConvertFrom-Json -DateKind String } catch { $null } }
	$third = [pscustomobject]@{ State = $(if ($status.state) { [string]$status.state } else { 'none' }); Status = $status; Result = $null; Findings = @() }
	# A state of a run longer than the wait for a slot and the run of the role can last, with some minutes for the reads of
	# the quota: the runner stopped without its end, such as at a restart of the computer. The runner replaces the state
	# queued of the builder within seconds: queued of 3 minutes tells that the runner did not start.
	if ($third.State -in $reviewThirdRunning) {
		$minutes = Get-ReviewThirdMinutes $status.startedAt
		$limit = if ($third.State -eq 'queued') { 3 } else { 2 * $(if ([int]$status.minutes -gt 0) { [int]$status.minutes } else { 30 }) + 10 }
		if ($null -ne $minutes -and $minutes -gt $limit) { $third.State = 'stale' }
	}
	if ($third.State -eq 'done') {
		$third.Result = Read-ReviewResult $Folder $reviewThirdAgent $Run
		$third.Findings = @($third.Result.Data.comments | Where-Object { $_ -and $_.id })
	}
	$third
}

# The IDs of the findings of Gemini that a result took (Accepted) and did not take (Rejected), each a list; $null when
# the result tells neither.
function Get-ReviewThirdAnswer {
	param([object]$Data)
	$answer = $Data.gemini
	if (-not $answer -or ($null -eq $answer.accepted -and $null -eq $answer.rejected)) { return $null }
	[pscustomobject]@{
		Accepted = @($answer.accepted | Where-Object { $_ } | ForEach-Object { "$_".Trim() })
		Rejected = @($answer.rejected | Where-Object { $_ } | ForEach-Object { "$_".Trim() })
	}
}

# The problems of the field gemini of the result of an agent, for FinishReview -Check: when Gemini is done with
# findings, each one in exactly one of accepted and rejected, and no other ID. No problem while Gemini runs, or without
# its result: Gemini can end after the agent, and the actions of the pane do not wait for it.
function Test-ReviewThirdAnswer {
	param([Parameter(Mandatory)][object]$Data, [Parameter(Mandatory)][object]$Third)
	if ($Third.State -ne 'done' -or -not $Third.Result.Exists) { return @() }
	$ids = @($Third.Findings | ForEach-Object { [string]$_.id })
	if (-not $ids.Count) { return @() }
	$answer = Get-ReviewThirdAnswer $Data
	if (-not $answer) { return @("gemini: Gemini ended with the findings $($ids -join ', ') (Result_Gemini.json). Check each one, and give gemini.accepted and gemini.rejected: the IDs of the findings that you took into your result, and of those that you did not.") }
	$problems = [System.Collections.Generic.List[string]]::new()
	foreach ($id in @(@($answer.Accepted) + @($answer.Rejected) | Where-Object { $_ -notin $ids } | Select-Object -Unique)) { $problems.Add("gemini: $id is not a finding of Gemini ($($ids -join ', ')).") }
	foreach ($id in @($answer.Accepted | Where-Object { $_ -in $answer.Rejected } | Select-Object -Unique)) { $problems.Add("gemini: $id is both accepted and rejected.") }
	$missing = @($ids | Where-Object { $_ -notin $answer.Accepted -and $_ -notin $answer.Rejected })
	if ($missing.Count) { $problems.Add("gemini: $($missing -join ', ') $(if ($missing.Count -eq 1) { 'is' } else { 'are' }) neither in accepted nor in rejected.") }
	@($problems)
}

# ---- The keys of the top pane ----

# The keys of the review actions, by their virtual key codes (the same in each layout of the keyboard): A, I, and Q start
# FinishReview with the action Pass, Iteration, or Question; M, K, N, and T turn the extras on and off (the conflicts,
# the knowledge, a QUE task after the review, and your text); C and L choose the result of Codex or of Claude; E opens
# the chosen result file. A click on a button or a box of the line Action gives the same action by its name
# (Invoke-ReviewAction).
$reviewKeyCodes = @{ 0x41 = 'Pass'; 0x49 = 'Iteration'; 0x51 = 'Question'; 0x4D = 'Conflict'; 0x4B = 'Knowledge'; 0x4E = 'NoteTask'; 0x54 = 'Text'; 0x43 = 'Codex'; 0x4C = 'Claude'; 0x45 = 'Edit' }
$reviewActionKeys = 'Pass', 'Iteration', 'Question'
$reviewActionsRefreshSeconds = 2
# The flag that PaneLinkInput adds to the code of a key with Ctrl or Alt (Common\PaneLinks.ps1).
$reviewModifiedKey = 0x10000
# The lock files of FinishReview in the folder of a review, while it runs and while its copy of the Codex session runs.
$reviewLockName = 'Finish.lock'
$reviewForkLockName = 'Finish.fork.lock'
# The lock file of the pane of a finish script of the top pane (-Pause), from its start until the key at its end: the
# pane stays open with the result, and the top pane starts no other action meanwhile, which would divide it.
$reviewPaneLockName = 'Finish.pane.lock'
# The wait of a finish script before the action of a button (-Auto, Wait-AgentStart of Common\AgentWork.ps1):
# Finish.cancel with the token of its start (-CancelToken) cancels the action, and Finish.start tells the end of the
# time of a cancel: "<token> started", "canceled", "asks" (the question of the pane below), or "ended" (an end before).
$reviewCancelName = 'Finish.cancel'
$reviewStartName = 'Finish.start'

# The keys that the pane takes: only a key alone, so that a text that went to the pane by mistake, such as an answer to
# an agent, does nothing. Add-ReviewKeys records the presses of one read of the pane; a key of the table without Ctrl or
# Alt, with no other press in the $reviewKeyQuietSeconds before it, waits. Get-ReviewReadyKey gives it when no press
# came in the $reviewKeyQuietSeconds after it. Three presses in $reviewTypingSeconds are typing: the pane tells it.
$reviewKeyQuietSeconds = 0.7
$reviewTypingSeconds = 2
# Shift, Ctrl, Alt, and the Windows keys alone, such as Shift for a selection of text in the pane: no press.
$reviewModifierCodes = 0x10, 0x11, 0x12, 0x5B, 0x5C, 0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5

function Add-ReviewKeys {
	param([Parameter(Mandatory)][object]$Actions, [int[]]$Codes, [datetime]$Now = (Get-Date))
	$Codes = @($Codes | Where-Object { ($_ -band 0xFFFF) -notin $reviewModifierCodes })
	if (-not @($Codes).Count) { return }
	$before = @($Actions.Presses | Where-Object { ($Now - $_).TotalSeconds -lt $reviewKeyQuietSeconds })
	foreach ($code in $Codes) { $Actions.Presses.Add($Now) }
	$Actions.Presses.RemoveAll([Predicate[datetime]]{ param($at) ($Now - $at).TotalSeconds -gt $reviewTypingSeconds * 2 }) | Out-Null
	$Actions.Pending = $null
	if (@($Actions.Presses | Where-Object { ($Now - $_).TotalSeconds -le $reviewTypingSeconds }).Count -ge 3) {
		$Actions.Notice = 'Text went to this pane: its keys do nothing.'
		$Actions.NoticeWarn = $true
		return
	}
	$code = @($Codes)[0]
	# The keys of the actions: of a review, or KeyCodes of other actions, such as of the answers (Common\AnswerResult.ps1).
	$table = if ($Actions.KeyCodes) { $Actions.KeyCodes } else { $reviewKeyCodes }
	if (@($Codes).Count -ne 1 -or $before.Count -or ($code -band $reviewModifiedKey) -or -not $table.ContainsKey($code)) { return }
	$Actions.Pending = [pscustomobject]@{ Code = $code; At = $Now }
}

# The key that waited long enough without another press, or $null.
function Get-ReviewReadyKey {
	param([Parameter(Mandatory)][object]$Actions, [datetime]$Now = (Get-Date))
	$pending = $Actions.Pending
	if (-not $pending -or ($Now - $pending.At).TotalSeconds -lt $reviewKeyQuietSeconds) { return $null }
	$Actions.Pending = $null
	if (@($Actions.Presses | Where-Object { $_ -gt $pending.At }).Count) { return $null }
	# A key that acted is no typing: the next keys, such as an action after the extras, do not count it.
	$null = $Actions.Presses.Remove($pending.At)
	$pending.Code
}

# Whether FinishReview runs for the folder now: it holds Finish.lock open, or a copy of the Codex session that it
# started runs, and it holds Finish.fork.lock open.
function Test-ReviewFinishRuns {
	param([Parameter(Mandatory)][string]$Folder)
	Test-ReviewLockHeld $Folder $reviewLockName, $reviewForkLockName
}

# Whether the pane of a finish script of the folder is open: it runs, or waits for the key at its end.
function Test-ReviewPaneOpen {
	param([Parameter(Mandatory)][string]$Folder)
	Test-ReviewLockHeld $Folder $reviewPaneLockName
}

# Whether a process holds one of the lock files of the folder open.
function Test-ReviewLockHeld {
	param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][string[]]$Names)
	foreach ($name in $Names) {
		$path = Join-Path $Folder $name
		if (-not (Test-Path -LiteralPath $path)) { continue }
		try { $stream = [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None); $stream.Dispose() } catch { return $true }
	}
	$false
}

# The state of the review actions of a top pane. Chosen: the result that you chose with C or L. Running: FinishReview
# runs for the review (Test-ReviewFinishRuns), and SeenRunning: it ran at a read since the pane reset it. PaneOpen: the
# pane of FinishReview is open (Test-ReviewPaneOpen), and SeenPane: it was open at a read since the pane reset it.
# StartedAt: the time since the pane started FinishReview, which takes some seconds before it holds its lock: another
# action waits for it.
function New-ReviewActions {
	param([Parameter(Mandatory)][string]$Folder)
	[pscustomobject]@{ Folder = $Folder; Selected = $null; Chosen = $null; Conflict = $false; Knowledge = $false; NoteTask = $false; Text = $false; State = $null; Third = $null; Finished = $null; Notice = $null; NoticeWarn = $false; Checked = $null; Stamp = $null; Presses = [System.Collections.Generic.List[datetime]]::new(); Pending = $null; Running = $false; SeenRunning = $false; PaneOpen = $false; SeenPane = $false; CancelToken = $null; LastStart = $null; LastToken = $null; StartedAt = $null; Shown = $null }
}

# The seconds after the start of FinishReview by the pane in which another action waits, until FinishReview holds its lock.
$reviewStartSeconds = 8

# Whether FinishReview runs or starts for the review now, or its pane waits for the key at its end.
function Test-ReviewActionsBusy {
	param([Parameter(Mandatory)][object]$Actions)
	[bool]$Actions.Running -or [bool]$Actions.PaneOpen -or [bool]($Actions.StartedAt -and $Actions.StartedAt.Elapsed.TotalSeconds -lt $reviewStartSeconds)
}

# The last entry of Finish.json of FinishReview, or $null.
function Read-ReviewFinish {
	param([Parameter(Mandatory)][string]$Folder)
	$text = Read-ReviewText (Join-Path $Folder 'Finish.json')
	if (-not $text) { return $null }
	# -DateKind String: the time stays the text in UTC that FinishReview wrote.
	@(try { $text | ConvertFrom-Json -DateKind String } catch { @() }) | Select-Object -Last 1
}

# The time and the size of the files that the state of the results reads: the pane checks the results again only after
# a change. Prefix: the name of the files of the agents, Result (Result_<agent>.json) or Answers (Common\AnswerResult.ps1).
function Get-ReviewStamp {
	param([Parameter(Mandatory)][string]$Folder, [string]$Prefix = 'Result')
	$names = @('run.json', 'Finish.json', 'Gemini.json', "Result_$reviewThirdAgent.json") + @($reviewAgents | ForEach-Object { "$($Prefix)_$_.json" })
	$run = Read-ReviewRun $Folder
	$parts = @(
		foreach ($name in $names) { $item = Get-Item -LiteralPath (Join-Path $Folder $name) -ErrorAction SilentlyContinue; if ($item) { "$name=$($item.LastWriteTimeUtc.Ticks)/$($item.Length)" } }
		foreach ($entry in @($run.pullRequests | Where-Object { $_ -and $_.folder })) { $item = Get-Item -LiteralPath (Join-Path $entry.folder 'pr.json') -ErrorAction SilentlyContinue; if ($item) { "copy=$($item.LastWriteTimeUtc.Ticks)" } }
	)
	$parts -join '|'
}

# What the lines of the pane show from the actions, for the check of a change: also whether FinishReview runs or starts,
# which the time alone can change.
function Get-ReviewActionsSignature {
	param([Parameter(Mandatory)][object]$Actions)
	$starting = [bool]($Actions.StartedAt -and $Actions.StartedAt.Elapsed.TotalSeconds -lt $reviewStartSeconds)
	$third = @(Get-ReviewThirdParts $Actions | ForEach-Object { "$($_.Text)" }) -join ''
	"$((Format-ReviewResultLine $Actions).Text)|$(Format-ReviewKeysLine $Actions)|$([bool]$Actions.Running)|$([bool]$Actions.PaneOpen)|$starting|$(Test-ReviewCanCancel $Actions)|$(Get-ReviewTextsSignature $Actions.State)|$third"
}

# Reads the result files and Finish.json again, at most every $reviewActionsRefreshSeconds, and checks the results only
# after a change of the files. The result that you chose stays chosen; else the result that an action takes without a
# choice. The end of a run of FinishReview ends the notice of its start, also without a new entry of Finish.json, such
# as after the answer no. Returns whether the lines changed since the last call.
function Update-ReviewActions {
	param([Parameter(Mandatory)][object]$Actions, [switch]$Now)
	if (-not $Now -and $Actions.Checked -and $Actions.Checked.Elapsed.TotalSeconds -lt $reviewActionsRefreshSeconds) { return $false }
	$Actions.Checked = [Diagnostics.Stopwatch]::StartNew()
	$wasRunning = [bool]$Actions.Running
	$Actions.Running = Test-ReviewFinishRuns $Actions.Folder
	if ($Actions.Running) { $Actions.SeenRunning = $true }
	if ($wasRunning -and -not $Actions.Running) { $Actions.Notice = $null }
	Update-ReviewPaneOpen $Actions
	$stamp = Get-ReviewStamp $Actions.Folder
	if ($stamp -ne $Actions.Stamp -or -not $Actions.State) {
		$Actions.State = Get-ReviewResultsState $Actions.Folder
		$Actions.Third = Read-ReviewThird $Actions.Folder
		$finished = Read-ReviewFinish $Actions.Folder
		# A new action of FinishReview ends the notice of its start.
		if ($finished -and "$($finished.at)" -ne "$($Actions.Finished.at)") { $Actions.Notice = $null }
		$Actions.Finished = $finished
		$Actions.Stamp = $stamp
	} elseif ($Actions.Third.State -in $reviewThirdRunning) {
		# Without a change of the files, the time alone makes a state of a run stale (Read-ReviewThird).
		$Actions.Third = Read-ReviewThird $Actions.Folder
	}
	$Actions.Selected = if ($Actions.Chosen) { $Actions.Chosen } else { $Actions.State.Default }
	$signature = Get-ReviewActionsSignature $Actions
	$changed = $signature -ne $Actions.Shown
	$Actions.Shown = $signature
	$changed
}

# Reads whether the pane of the finish script is open, and the end of the time of a cancel of the action that this pane
# started (Finish.start, Get-ReviewStartState). The end of the pane ends its notices, such as of the start of an action
# that stopped before its lock, or of an action that waited for the pane; after a cancel, it tells the cancel.
function Update-ReviewPaneOpen {
	param([Parameter(Mandatory)][object]$Actions)
	$wasOpen = [bool]$Actions.PaneOpen
	$Actions.PaneOpen = Test-ReviewPaneOpen $Actions.Folder
	if ($Actions.PaneOpen) { $Actions.SeenPane = $true }
	if ($Actions.CancelToken) {
		$state = Get-ReviewStartState $Actions
		if ($state) {
			# The time of a cancel ended: a cancel comes too late now. The token stays for the final state at the end of
			# the pane: a cancel can follow the question (asks).
			$Actions.LastToken = $Actions.CancelToken
			$Actions.CancelToken = $null
			$Actions.LastStart = $state
			$Actions.NoticeWarn = $false
			$Actions.Notice = switch ($state) {
				'canceled' { "$(Get-ReviewFinishName $Actions): canceled, nothing changed." }
				'asks' { "$(Get-ReviewFinishName $Actions) asks before the action in its pane: answer there." }
				'started' { "$(Get-ReviewFinishName $Actions) started the action." }
				'ended' { "$(Get-ReviewFinishName $Actions) ended before the action: see its pane." }
				default { $Actions.Notice }
			}
		}
	}
	if ($wasOpen -and -not $Actions.PaneOpen) {
		if ($Actions.LastToken) { $final = Get-ReviewStartState $Actions $Actions.LastToken; if ($final) { $Actions.LastStart = $final } }
		$Actions.Notice = if ($Actions.LastStart -eq 'canceled') { "$(Get-ReviewFinishName $Actions): canceled, nothing changed." }
		$Actions.CancelToken = $null
		$Actions.LastStart = $null
		$Actions.LastToken = $null
	}
}

# The name of the finish script of the actions: FinishName of other actions, such as FinishTriage of a triage
# (Common\TriageResult.ps1), FinishAnswers for the answers to questions, else FinishReview.
function Get-ReviewFinishName {
	param([object]$Actions)
	if ($Actions.FinishName) { [string]$Actions.FinishName } elseif ($Actions.Kind -eq 'answers') { 'FinishAnswers' } else { 'FinishReview' }
}

# The state that the finish script wrote for the start of this pane (Finish.start with its token): started, canceled,
# asks, or ended; $null while the time of a cancel goes on, or for another start.
function Get-ReviewStartState {
	param([Parameter(Mandatory)][object]$Actions, [string]$Token = $Actions.CancelToken)
	if (-not $Token) { return $null }
	$text = try { [IO.File]::ReadAllText((Join-Path $Actions.Folder $reviewStartName)).Trim() } catch { '' }
	$parts = $text -split ' ', 2
	if ($parts.Count -eq 2 -and $parts[0] -ceq $Token) { $parts[1] }
}

# Whether Esc of this pane can still cancel the action that it started: from the start until the finish script tells
# the end of its wait (Finish.start), while the script starts, runs, or its pane is open.
function Test-ReviewCanCancel {
	param([Parameter(Mandatory)][object]$Actions)
	$starting = $Actions.StartedAt -and $Actions.StartedAt.Elapsed.TotalSeconds -lt $reviewStartSeconds
	[bool]($Actions.CancelToken -and ($Actions.Running -or $Actions.PaneOpen -or $starting))
}

# Writes Finish.cancel with the token of the action that this pane started: its wait stops it. Sets the notice. Reads
# Finish.start first: after the end of the wait, a cancel comes too late, and the notice tells why.
function Send-ReviewCancel {
	param([Parameter(Mandatory)][object]$Actions)
	$name = Get-ReviewFinishName $Actions
	# The refresh before a key or a click can have read the state already: then it is the last one.
	$state = if ($Actions.CancelToken) { Get-ReviewStartState $Actions } elseif ($Actions.LastToken) { $final = Get-ReviewStartState $Actions $Actions.LastToken; if ($final) { $final } else { $Actions.LastStart } } else { $Actions.LastStart }
	$Actions.NoticeWarn = $true
	if ($state -eq 'asks') { $Actions.Notice = "$name asks before the action in its pane: answer no there."; return }
	if ($state -eq 'started') { $Actions.Notice = "Too late: $name started the action already."; return }
	if ($state -eq 'canceled') { $Actions.Notice = "$($name): canceled already, nothing changed."; $Actions.NoticeWarn = $false; return }
	# A token without a state is a start that has not ended its wait: its own token makes the file safe also late.
	if ($state -or -not $Actions.CancelToken) { $Actions.Notice = 'Nothing to cancel: no action of this pane waits to start.'; return }
	[IO.File]::WriteAllText((Join-Path $Actions.Folder $reviewCancelName), [string]$Actions.CancelToken, [Text.UTF8Encoding]::new($false))
	$Actions.Notice = "Cancel sent: $name stops before a change, unless its action started already."
	$Actions.NoticeWarn = $false
}
# Whether the line Result tells that the pane of the finish script waits for its key: it is open, and the script neither
# runs nor starts.
function Test-ReviewPaneWaits {
	param([Parameter(Mandatory)][object]$Actions)
	[bool]$Actions.PaneOpen -and -not $Actions.Running -and -not ($Actions.StartedAt -and $Actions.StartedAt.Elapsed.TotalSeconds -lt $reviewStartSeconds)
}

# The words of the line Result while the pane of the finish script waits for its key, and the notice of an action then.
$reviewPaneWaits = 'its pane waits for a key'
$reviewPaneOpenNotice = 'The pane of the last action is open: press a key in it to close it, then start the action again.'

# The note of the line Result: the results, the last action of FinishReview, and the notice of the last key. Warn: a
# problem, a difference, or a failed action.
function Format-ReviewResultLine {
	param([Parameter(Mandatory)][object]$Actions)
	if (-not $Actions.State) { return [pscustomobject]@{ Text = 'The agents write their results at the end of the review.'; Warn = $false } }
	$text = $Actions.State.Text
	$finished = $Actions.Finished
	if ($finished) {
		$at = try { ([datetime]::Parse([string]$finished.at, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)).ToLocalTime().ToString('HH:mm', [cultureinfo]::InvariantCulture) } catch { '' }
		$text += " · FinishReview $(if ($finished.code) { 'failed' } else { 'did' }) $($finished.action) by $($finished.agent)$(if ($finished.byModel) { ' through Codex' }) $at".TrimEnd()
	}
	if (Test-ReviewPaneWaits $Actions) { $text += " · $reviewPaneWaits" }
	if ($Actions.Notice) { $text = "$($Actions.Notice) · $text" }
	[pscustomobject]@{ Text = $text; Warn = [bool]$Actions.State.Warn -or [bool]($finished -and $finished.code) -or [bool]($Actions.Notice -and $Actions.NoticeWarn) }
}

# The note of the line Keys: first the chosen result and the extras that are on, then the keys.
function Format-ReviewKeysLine {
	param([Parameter(Mandatory)][object]$Actions)
	$chosen = if ($Actions.Selected) { "$($Actions.Selected)$(if ($Actions.Chosen) { ' (chosen)' })" } else { 'none' }
	$extras = @(if ($Actions.Conflict) { 'conflicts' }; if ($Actions.Knowledge) { 'knowledge' }; if ($Actions.NoteTask) { 'QUE task' }; if ($Actions.Text) { 'text' })
	"result $chosen$(if ($extras.Count) { ", with $($extras -join ', ')" })  ·  A approve  I iteration  Q question  ·  M conflicts  K knowledge  N QUE task  T text  ·  C/L Codex/Claude  E edit"
}

# ---- The parts of the top pane (Common\PaneLinks.ps1) ----

# The color of an outcome: pass green, iteration yellow, question cyan.
$reviewOutcomeStyles = @{ pass = '1;32'; iteration = '1;33'; question = '1;36' }
# The keys and the words of the buttons and of the extras.
$reviewButtons = [ordered]@{ Pass = @('A', 'Approve'); Iteration = @('I', 'Iteration'); Question = @('Q', 'Question') }
$reviewExtras = [ordered]@{ Conflict = @('M', 'conflicts'); Knowledge = @('K', 'knowledge'); NoteTask = @('N', 'QUE task'); Text = @('T', 'text') }

# The time of an entry of Finish.json in local time, such as 09:45, or ''.
function Format-ReviewFinishTime {
	param([object]$Finished)
	try { ([datetime]::Parse([string]$Finished.at, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)).ToLocalTime().ToString('HH:mm', [cultureinfo]::InvariantCulture) } catch { '' }
}

# The parts of the line Result: the notice of the last key or click, the results (one verdict when both agree), their
# problems and differences with the full text as the Detail of a click, and the last action of FinishReview, or that it
# runs.
function Get-ReviewResultParts {
	param([Parameter(Mandatory)][object]$Actions)
	$parts = [System.Collections.Generic.List[hashtable]]::new()
	$dot = [char]0x00B7
	if ($Actions.Notice) {
		$parts.Add(@{ Text = [string]$Actions.Notice; Style = $(if ($Actions.NoticeWarn) { '33' } else { '36' }); Detail = $(if ("$($Actions.Notice)".Length -gt 80) { [string]$Actions.Notice }) })
		$parts.Add(@{ Text = '     ' })
	}
	if (-not $Actions.State) {
		$parts.Add(@{ Text = 'The agents write their results at the end of the review.'; Style = '90' })
		return @($parts)
	}
	$state = $Actions.State
	$good = @($state.Results | Where-Object { $_.Exists -and -not $_.Problems.Count })
	if ($state.Same -and $good.Count -eq 2) {
		$parts.Add(@{ Text = 'Both: '; Style = '1' })
		$parts.Add(@{ Text = [string]$good[0].Data.outcome; Style = $reviewOutcomeStyles[[string]$good[0].Data.outcome] })
		$parts.Add(@{ Text = " $dot $(Format-ReviewComments $good[0].Data)" })
		# The words differ: the choice of the result shows, and a click shows both texts.
		if (@($state.TextDifferences).Count) {
			$parts.Add(@{ Text = " $dot " })
			$parts.Add(@{ Text = 'texts differ: C or L'; Style = '33;4'; Action = 'Texts' })
		}
	} else {
		# The difference first: a narrow pane cuts the end of the line.
		if ($good.Count -eq 2) {
			$parts.Add(@{ Text = "$([char]0x26A0) they differ: choose one"; Style = '33;4'; Detail = "The results differ:`n$(@($state.Differences | ForEach-Object { "- $_" }) -join "`n")" })
			$parts.Add(@{ Text = '     ' })
		}
		$first = $true
		foreach ($result in @($state.Results)) {
			if (-not $first) { $parts.Add(@{ Text = '     ' }) }
			$first = $false
			$parts.Add(@{ Text = "$($result.Agent): "; Style = '1' })
			if (-not $result.Exists) {
				$parts.Add(@{ Text = 'no result yet'; Style = '90' })
			} elseif ($result.Problems.Count) {
				$parts.Add(@{ Text = "$($result.Problems.Count) problem$(if ($result.Problems.Count -ne 1) { 's' }) in $(Split-Path $result.Path -Leaf)"; Style = '33;4'; Detail = "$(Split-Path $result.Path -Leaf):`n$(@($result.Problems | ForEach-Object { "- $_" }) -join "`n")" })
			} else {
				$parts.Add(@{ Text = [string]$result.Data.outcome; Style = $reviewOutcomeStyles[[string]$result.Data.outcome] })
				$parts.Add(@{ Text = " $dot $(Format-ReviewComments $result.Data)" })
			}
		}
	}
	$finished = $Actions.Finished
	if ($Actions.Running) {
		$parts.Add(@{ Text = '     ' })
		$parts.Add(@{ Text = "$([char]0x25D0) FinishReview runs"; Style = '36' })
	} elseif ($Actions.StartedAt -and $Actions.StartedAt.Elapsed.TotalSeconds -lt $reviewStartSeconds) {
		$parts.Add(@{ Text = '     ' })
		$parts.Add(@{ Text = "$([char]0x25D0) FinishReview starts"; Style = '36' })
	} elseif ($finished) {
		$parts.Add(@{ Text = '     ' })
		$by = "by $($finished.agent)$(if ($finished.byModel) { ' through Codex' })"
		if ($finished.code) {
			$parts.Add(@{ Text = "$([char]0x2716) $($finished.action) failed $by $(Format-ReviewFinishTime $finished)".TrimEnd(); Style = '1;31'; Detail = $(if ($finished.error) { "FinishReview failed $($finished.action) $by at the stage $($finished.stage):`n$($finished.error)" }) })
		} else {
			$parts.Add(@{ Text = "$([char]0x2714) $($finished.action) done $by $(Format-ReviewFinishTime $finished)".TrimEnd(); Style = '1;32' })
		}
	}
	if (Test-ReviewPaneWaits $Actions) { $parts.Add(@{ Text = " · $reviewPaneWaits"; Style = '90' }) }
	@($parts)
}

# The whole minutes since a time of Gemini.json, or $null.
function Get-ReviewThirdMinutes {
	param([object]$Since)
	$time = [datetime]::MinValue
	if (-not [datetime]::TryParse("$Since", [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$time)) { return $null }
	[int][Math]::Max(0, [Math]::Floor(([datetime]::UtcNow - $time).TotalMinutes))
}

# The text of a click on the summary of a done third review: each finding in one short line, with its place, its weight,
# which agent took it, and the start of its text, because the top pane shows only some rows of a detail; what Gemini
# checked; and the problems of its result. The header names the file with the whole texts.
function Format-ReviewThirdDetail {
	param([Parameter(Mandatory)][object]$Third, [object[]]$Results)
	$status = $Third.Status
	$lines = [System.Collections.Generic.List[string]]::new()
	$lines.Add("Gemini ($($status.model)): $($Third.Result.Data.outcome), $(Format-ReviewComments $Third.Result.Data), $([int][Math]::Round([double]$status.seconds / 60)) min. The texts: $($Third.Result.Path)")
	$answers = @(foreach ($result in @($Results)) { if ($result.Exists) { [pscustomobject]@{ Agent = $result.Agent; Answer = Get-ReviewThirdAnswer $result.Data } } })
	foreach ($finding in @($Third.Findings)) {
		$body = ("$($finding.body)" -replace '\s+', ' ').Trim()
		if ($body.Length -gt 60) { $body = $body.Substring(0, 60).TrimEnd() + '…' }
		$marks = @(foreach ($item in $answers) {
			if (-not $item.Answer) { continue }
			$mark = if ([string]$finding.id -in $item.Answer.Accepted) { 'took' } elseif ([string]$finding.id -in $item.Answer.Rejected) { 'rejected' } else { 'not checked' }
			"$($item.Agent) $mark"
		})
		$lines.Add("$($finding.id) $(Get-ReviewCommentKey $finding)$(if ($marks.Count) { ", $($marks -join ', ')" }) — $body")
	}
	if ("$($Third.Result.Data.checked)".Trim()) { $lines.Add("Checked: $("$($Third.Result.Data.checked)".Trim())") }
	if (@($Third.Result.Problems).Count) { $lines.Add("Problems of Result_Gemini.json (the agents check the places): $(@($Third.Result.Problems) -join ' ')") }
	$lines -join "`n"
}

# The parts of the line Gemini of the top pane: the state of the third review while it runs or after it ended without a
# result; else its outcome and findings, which agents took how many of them (the field gemini of their results), and
# the findings that the chosen result did not take. A click on the summary shows the findings.
function Get-ReviewThirdParts {
	param([Parameter(Mandatory)][object]$Actions)
	$third = $Actions.Third
	$dot = [char]0x00B7
	if (-not $third -or $third.State -eq 'none') { return @(@{ Text = 'Gemini starts after the copies of the pull requests.'; Style = '90' }) }
	$status = $third.Status
	if ($third.State -in $reviewThirdRunning) {
		$what = switch ($third.State) { 'queued' { 'starts' } 'waiting' { 'waits for a free slot' } default { "reviews ($($status.model))" } }
		$minutes = Get-ReviewThirdMinutes $status.startedAt
		return @(@{ Text = "$([char]0x25D0) Gemini $what$(if ($null -ne $minutes) { ", $minutes min" })"; Style = '36' })
	}
	$reason = "$($status.reason)".Trim()
	if ($third.State -eq 'skipped') { return @(@{ Text = "Gemini skipped: $reason"; Style = '90'; Detail = $(if ($reason.Length -gt 80) { "Gemini skipped: $reason" }) }) }
	if ($third.State -eq 'stale') { return @(@{ Text = "$([char]0x2716) Gemini stopped without a result"; Style = '33'; Detail = "Gemini.json has the state $($status.state) since $(Get-ReviewThirdMinutes $status.startedAt) min: the runner of Gemini stopped before its end." }) }
	if ($third.State -ne 'done') { return @(@{ Text = "$([char]0x2716) Gemini failed"; Style = '33;4'; Detail = "Gemini failed: $(if ($reason) { $reason } else { 'no reason.' })" }) }
	if (-not $third.Result.Exists) { return @(@{ Text = "$([char]0x2716) Gemini is done, but Result_Gemini.json is missing"; Style = '33' }) }
	if (-not $third.Result.Data) { return @(@{ Text = "$([char]0x2716) Gemini is done, but Result_Gemini.json cannot be read"; Style = '33;4'; Detail = "Result_Gemini.json: $(@($third.Result.Problems) -join ' ')" }) }
	$data = $third.Result.Data
	$results = @($Actions.State.Results)
	$parts = [System.Collections.Generic.List[hashtable]]::new()
	$parts.Add(@{ Text = 'Gemini: '; Style = '1' })
	$parts.Add(@{ Text = [string]$data.outcome; Style = $reviewOutcomeStyles[[string]$data.outcome] })
	$parts.Add(@{ Text = " $dot $(Format-ReviewComments $data)"; Style = '4'; Detail = (Format-ReviewThirdDetail $third $results) })
	$count = @($third.Findings).Count
	if (-not $count) { return @($parts) }
	$taken = @(foreach ($result in $results) {
		$answer = if ($result.Exists) { Get-ReviewThirdAnswer $result.Data }
		if ($answer) { "$($result.Agent) took $(@($third.Findings | Where-Object { [string]$_.id -in $answer.Accepted }).Count)" }
	})
	if ($taken.Count) { $parts.Add(@{ Text = " $dot $($taken -join ', ')" }) } else { $parts.Add(@{ Text = " $dot the agents have not checked them yet"; Style = '90' }) }
	$chosen = @($results | Where-Object { $_.Agent -eq $Actions.Selected -and $_.Exists })[0]
	$answer = if ($chosen) { Get-ReviewThirdAnswer $chosen.Data }
	if ($answer) {
		$left = @($third.Findings | Where-Object { [string]$_.id -notin $answer.Accepted } | ForEach-Object { [string]$_.id })
		if ($left.Count) { $parts.Add(@{ Text = " $dot not in the result of $($chosen.Agent): $($left -join ', ')"; Style = '33' }) }
	}
	@($parts)
}

# A button of the line of the actions: the key and the word, in the style of its state. A click gives the Action. The
# black of a text on a color is 38;5;16, not 30: Windows Terminal draws a bold 30 as bright black, gray, by default
# (intenseTextStyle bright), which is hard to read on green.
function New-ReviewButton {
	param([string]$Key, [string]$Word, [string]$Action, [ValidateSet('normal', 'recommended', 'chosen', 'disabled', 'cancel')][string]$State = 'normal')
	$style = switch ($State) { 'recommended' { '1;38;5;16;42' } 'chosen' { '1;38;5;16;46' } 'disabled' { '90;48;5;236' } 'cancel' { '1;97;41' } default { '97;48;5;239' } }
	@{ Text = " $Key  $Word "; Style = $style; Plain = "[$Key $Word]$(if ($State -in 'recommended', 'chosen') { '*' })"; Action = $Action }
}

# The parts of the line of the actions: with two good results that differ, after a choice, or when the chosen result got
# a problem, first the choice of the result; the buttons of the actions, the one of the outcome of the chosen result in
# green; the extras as boxes; and the button that opens the result file.
# The buttons are gray while FinishReview runs or starts, or while its pane waits for its key, or without a result to
# take; a click on them tells why. Width:
# the columns for the parts: a line that is wider takes the short form, with less space. 0: no limit.
function Get-ReviewActionParts {
	param([Parameter(Mandatory)][object]$Actions, [int]$Width = 0)
	$busy = Test-ReviewActionsBusy $Actions
	# A chosen result that got a problem takes no action until another choice (Invoke-ReviewAction).
	$lost = $Actions.Chosen -and $Actions.Chosen -notin @($Actions.State.Agents)
	$selected = @($Actions.State.Results | Where-Object { $_.Agent -eq $Actions.Selected -and $_.Data }) | Select-Object -First 1
	$recommended = switch ([string]$selected.Data.outcome) { 'pass' { 'Pass' } 'iteration' { 'Iteration' } 'question' { 'Question' } }
	foreach ($short in $false, $true) {
		$gap = if ($short) { '  ' } else { '     ' }
		$parts = [System.Collections.Generic.List[hashtable]]::new()
		# The cancel of the action that starts comes first: a wrong click is noticed at once.
		if (Test-ReviewCanCancel $Actions) { $parts.Add((New-ReviewButton 'Esc' 'Cancel' 'Cancel' 'cancel')); $parts.Add(@{ Text = $gap }) }
		# The choice of the result comes first, when it shows: the actions wait for it, and a narrow pane cuts the end of the
		# line. It shows when the results differ, also only in the words of their comments, after a choice, or when the
		# chosen result got a problem; C and L choose also without it.
		if ((@($Actions.State.Agents).Count -eq 2 -and (-not $Actions.State.Same -or $Actions.Chosen -or @($Actions.State.TextDifferences).Count)) -or $lost) {
			if (-not $short) { $parts.Add(@{ Text = 'result '; Style = '90' }) }
			$parts.Add((New-ReviewButton 'C' 'Codex' 'Codex' $(if ($Actions.Selected -eq 'Codex') { 'chosen' } else { 'normal' })))
			$parts.Add(@{ Text = ' ' })
			$parts.Add((New-ReviewButton 'L' 'Claude' 'Claude' $(if ($Actions.Selected -eq 'Claude') { 'chosen' } else { 'normal' })))
			$parts.Add(@{ Text = $gap })
		}
		$firstButton = $true
		foreach ($name in $reviewButtons.Keys) {
			$state = if ($busy -or $lost -or -not $Actions.Selected) { 'disabled' } elseif ($name -eq $recommended) { 'recommended' } else { 'normal' }
			if (-not $firstButton) { $parts.Add(@{ Text = ' ' }) }
			$firstButton = $false
			$parts.Add((New-ReviewButton $reviewButtons[$name][0] $reviewButtons[$name][1] $name $state))
		}
		$parts.Add(@{ Text = $gap })
		$firstExtra = $true
		foreach ($name in $reviewExtras.Keys) {
			if (-not $firstExtra) { $parts.Add(@{ Text = $(if ($short) { ' ' } else { '   ' }) }) }
			$firstExtra = $false
			$on = [bool]$Actions.$name
			$parts.Add(@{ Text = $(if ($on) { '[x]' } else { '[ ]' }); Style = $(if ($on) { '1;32' } else { '37' }); Action = $name })
			$parts.Add(@{ Text = " $($reviewExtras[$name][0]) $($reviewExtras[$name][1])"; Style = $(if ($on) { '32' }); Action = $name })
		}
		$parts.Add(@{ Text = $gap })
		$parts.Add((New-ReviewButton 'E' $(if ($short) { 'edit' } else { 'edit result' }) 'Edit' $(if ($Actions.Selected -or @($Actions.State.Results | Where-Object Exists).Count) { 'normal' } else { 'disabled' })))
		$length =($parts | ForEach-Object { ([string]$_.Text).Length } | Measure-Object -Sum).Sum
		if ($short -or $Width -le 0 -or $length -le $Width) { return @($parts) }
	}
}

# What a key does: Invoke-ReviewAction with the action of the key, or $null for another key.
function Invoke-ReviewKey {
	param([Parameter(Mandatory)][object]$Actions, [Parameter(Mandatory)][int]$Code)
	$key = $reviewKeyCodes[$Code]
	if (-not $key) { return $null }
	Invoke-ReviewAction $Actions $key
}

# What an action of a key or of a click does: changes the state (an extra, the chosen result), or returns the step for
# the pane, Kind finish (the Arguments of FinishReview) or edit (the Path of the file). An action without an effect sets
# Notice and returns $null.
function Invoke-ReviewAction {
	param([Parameter(Mandatory)][object]$Actions, [Parameter(Mandatory)][string]$Name)
	# A click on "texts differ": both texts in a file.
	if ($Name -eq 'Texts' -and @($Actions.State.TextDifferences).Count) { return [pscustomobject]@{ Kind = 'edit'; Path = Write-ReviewTexts $Actions.Folder $Actions.State } }
	if ($Name -eq 'Cancel') { Send-ReviewCancel $Actions; return $null }
	$key = $Name
	if ($key -notin $reviewKeyCodes.Values) { return $null }
	# A notice of a refusal is a warning; the pane sets a notice of a start of FinishReview without one.
	$Actions.Notice = $null
	$Actions.NoticeWarn = $true
	switch ($key) {
		{ $_ -in 'Conflict', 'Knowledge', 'NoteTask', 'Text' } { $Actions.$key = -not $Actions.$key; return $null }
		{ $_ -in 'Codex', 'Claude' } {
			if ($key -in @($Actions.State.Agents)) { $Actions.Chosen = $key; $Actions.Selected = $key } else { $Actions.Notice = "$key has no good result." }
			return $null
		}
		'Edit' {
			$agent = if ($Actions.Selected) { $Actions.Selected } else { @($Actions.State.Results | Where-Object Exists | ForEach-Object { $_.Agent })[0] }
			if (-not $agent) { $Actions.Notice = 'No result file yet.'; return $null }
			return [pscustomobject]@{ Kind = 'edit'; Path = Get-ReviewResultPath $Actions.Folder $agent }
		}
	}
	if ($Actions.StartedAt -and $Actions.StartedAt.Elapsed.TotalSeconds -lt $reviewStartSeconds) { $Actions.Notice = "FinishReview starts for this review: wait for it$(if (Test-ReviewCanCancel $Actions) { ', or press Esc to cancel it' })."; return $null }
	if (Test-ReviewFinishRuns $Actions.Folder) { $Actions.Notice = "FinishReview runs for this review: wait for its end$(if (Test-ReviewCanCancel $Actions) { ', or press Esc to cancel it before its action' })."; return $null }
	if (Test-ReviewPaneOpen $Actions.Folder) { $Actions.Notice = $reviewPaneOpenNotice; return $null }
	if ($Actions.Chosen -and $Actions.Chosen -notin @($Actions.State.Agents)) { $Actions.Notice = "The result of $($Actions.Chosen) has a problem now: wait, or choose another one."; return $null }
	if (-not $Actions.Selected) {
		$Actions.Notice = if (@($Actions.State.Agents).Count -eq 2) { 'The results differ: choose one with C or L.' } else { 'No good result yet.' }
		return $null
	}
	$arguments = @($Actions.Folder, '-Agent', $Actions.Selected, '-Action', $key) + @(
		if ($Actions.Conflict) { '-Conflict' }
		if ($Actions.Knowledge) { '-Knowledge' }
		if ($Actions.NoteTask) { '-NoteTask' }
		if ($Actions.Text) { '-AskInstruction' }
	) + @('-Pause', '-Auto')
	[pscustomobject]@{ Kind = 'finish'; Arguments = $arguments }
}

# The texts of two good results that differ at the same places: Key (the place), Index and Count (the text of a place
# with more texts: its number, and the number of texts), First and Second (the texts of the two agents). The texts of a
# place pair in their order. The comparison ignores the line breaks, the runs of blanks,
# and the blanks at the ends. The action publishes the texts of one agent: the top pane then lets you choose it.
function Compare-ReviewTexts {
	param([object[]]$First, [object[]]$Second, [scriptblock]$Key, [scriptblock]$Text)
	$normal = { param($Value) (([string]$Value -replace '\s+', ' ')).Trim() }
	$group = {
		param($Items)
		$map = [ordered]@{}
		foreach ($item in @($Items | Where-Object { $_ })) {
			$name = [string](& $Key $item)
			if (-not $map.Contains($name)) { $map[$name] = [System.Collections.Generic.List[string]]::new() }
			$map[$name].Add([string](& $Text $item))
		}
		$map
	}
	$a = & $group $First
	$b = & $group $Second
	foreach ($name in $a.Keys) {
		$left = $a[$name]
		# A plain assignment: the output of an if would unroll a list of one text into the text.
		$right = $b[$name]
		if ($null -eq $right) { $right = [System.Collections.Generic.List[string]]::new() }
		for ($i = 0; $i -lt [Math]::Max($left.Count, $right.Count); $i++) {
			# An if with an else: an empty $( ) would give $null, also with [string].
			$one = if ($i -lt $left.Count) { [string]$left[$i] } else { '' }
			$two = if ($i -lt $right.Count) { [string]$right[$i] } else { '' }
			if ((& $normal $one) -cne (& $normal $two)) { [pscustomobject]@{ Key = $name; Index = $i + 1; Count = [Math]::Max($left.Count, $right.Count); First = $one.Trim(); Second = $two.Trim() } }
		}
	}
}

# The file of the texts that differ, Texts.md in the folder of the run, which a click on "texts differ" opens: each
# place with the text of each agent, in full. Returns its path.
function Write-ReviewTexts {
	param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][object]$State)
	$names = @($State.Agents)
	$lines = [System.Collections.Generic.List[string]]::new()
	$lines.Add("# The texts of $($names[0]) and $($names[1]) at the same places")
	$lines.Add('')
	$lines.Add("C publishes the texts of $($names[0]), L the texts of $($names[1]).")
	foreach ($item in @($State.TextDifferences)) {
		$lines.Add('')
		$lines.Add("## $($item.Key)$(if ($item.Count -gt 1) { ", text $($item.Index) of $($item.Count)" })")
		foreach ($side in @(@($names[0], $item.First), @($names[1], $item.Second))) {
			$lines.Add('')
			$lines.Add("**$($side[0]):**")
			$lines.Add('')
			$lines.Add($(if ($side[1]) { $side[1] } else { '(no text here)' }))
		}
	}
	$path = Join-Path $Folder 'Texts.md'
	[IO.File]::WriteAllText($path, ($lines -join "`n") + "`n", [Text.UTF8Encoding]::new($false))
	$path
}

# The line of the plan of FinishReview or FinishAnswers when the other agent says the same in other words, or $null: a
# second chance to choose its texts. Asks: the plan asks before the action (not -Yes or -WhatIf); Auto: it waits
# instead. A failed write of Texts.md only leaves its path out: the file helps to choose, and does not stop the action.
function Format-ReviewTextsNotice {
	param([Parameter(Mandatory)][string]$Folder, [object]$State, [string]$Agent, [string]$What = 'comments', [switch]$Asks, [switch]$Auto)
	if (-not $State -or -not $State.Same -or -not @($State.TextDifferences).Count) { return $null }
	$other = @($State.Agents | Where-Object { $_ -ne $Agent })[0]
	if (-not $other) { return $null }
	$places = @($State.TextDifferences | ForEach-Object { $_.Key } | Select-Object -Unique).Count
	$file = try { Write-ReviewTexts $Folder $State } catch { $null }
	$key = if ($other -eq 'Claude') { 'L' } else { 'C' }
	$choose = if ($Auto) { "Stop the action with Esc, here or in the top pane, and choose $other with $key there to publish its texts." } elseif ($Asks) { "Answer no, and choose $other with $key in the top pane to publish its texts." } else { "To publish its texts, choose $other with $key in the top pane." }
	"The $What of $other say the same in other words at $places place$(if ($places -ne 1) { 's' })$(if ($file) { ": $file has both" }). $choose"
}
# The texts that differ, for the signature of a redraw: they can change while the places stay, and Texts.md must then
# show the new ones.
function Get-ReviewTextsSignature {
	param([object]$State)
	(@($State.TextDifferences | ForEach-Object { "$($_.Key)`u{1}$($_.First)`u{1}$($_.Second)" }) -join "`u{2}").GetHashCode()
}

# The state of the results of a review for the top pane: Text and Warn of the line Result, Agents (the agents with a
# good result), Same (both results agree), Default (the agent whose result an action takes without a choice), and
# TextDifferences (Compare-ReviewTexts of two results that agree: their comments differ in words).
function Get-ReviewResultsState {
	param([Parameter(Mandatory)][string]$Folder, [string[]]$Agents = $reviewAgents)
	$run = Read-ReviewRun $Folder
	$results = @(foreach ($agent in $Agents) { Read-ReviewResult $Folder $agent $run })
	$good = @($results | Where-Object { $_.Exists -and -not $_.Problems.Count })
	$parts = foreach ($result in $results) {
		if (-not $result.Exists) { "$($result.Agent): no result yet" }
		elseif ($result.Problems.Count) { "$($result.Agent): $($result.Problems.Count) problem$(if ($result.Problems.Count -ne 1) { 's' }) in $(Split-Path $result.Path -Leaf)" }
		else { "$($result.Agent): $($result.Data.outcome), $(Format-ReviewComments $result.Data)" }
	}
	$same = $false
	$differences = @()
	if ($good.Count -eq 2) {
		$differences = @(Compare-ReviewResults $good[0] $good[1])
		$same = -not $differences.Count
	}
	$textDifferences = @(if ($same) { Compare-ReviewTexts @($good[0].Data.comments) @($good[1].Data.comments) { Get-ReviewCommentKey $args[0] } { $args[0].body } })
	$text = $parts -join ' · '
	if ($good.Count -eq 2) { $text += $(if ($same -and $textDifferences.Count) { ' · the same places, other texts' } elseif ($same) { ' · the same' } else { " · they differ: $($differences -join '; ')" }) }
	$default = if ($good.Count -eq 1) { $good[0].Agent } elseif ($same) { $good[0].Agent }
	[pscustomobject]@{ Text = $text; Warn = [bool]($good.Count -eq 2 -and -not $same) -or @($results | Where-Object { $_.Problems.Count }).Count -gt 0; Agents = @($good | ForEach-Object { $_.Agent }); Same = $same; Default = $default; Results = $results; Differences = $differences; TextDifferences = $textDifferences }
}
