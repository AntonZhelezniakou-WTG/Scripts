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

# The differences of two good results: the outcome and the places of the comments. The texts of two agents differ in
# their words, so they do not count.
function Compare-ReviewResults {
	param([Parameter(Mandatory)][object]$First, [Parameter(Mandatory)][object]$Second)
	$differences = [System.Collections.Generic.List[string]]::new()
	if ($First.Data.outcome -ne $Second.Data.outcome) { $differences.Add("outcome: $($First.Agent) $($First.Data.outcome), $($Second.Agent) $($Second.Data.outcome)") }
	$a = @($First.Data.comments | Where-Object { $_ } | ForEach-Object { Get-ReviewCommentKey $_ })
	$b = @($Second.Data.comments | Where-Object { $_ } | ForEach-Object { Get-ReviewCommentKey $_ })
	foreach ($key in $a) { if ($key -notin $b) { $differences.Add("only $($First.Agent): $key") } }
	foreach ($key in $b) { if ($key -notin $a) { $differences.Add("only $($Second.Agent): $key") } }
	@($differences)
}

# ---- The keys of the top pane ----

# The keys of the review actions, by their virtual key codes (the same in each layout of the keyboard): A, I, and Q start
# FinishReview with the action Pass, Iteration, or Question; M, K, N, and T turn the extras on and off (the conflicts,
# the knowledge, a QUE task after the review, and your text); C and L choose the result of Codex or of Claude; E opens
# the chosen result file.
$reviewKeyCodes = @{ 0x41 = 'Pass'; 0x49 = 'Iteration'; 0x51 = 'Question'; 0x4D = 'Conflict'; 0x4B = 'Knowledge'; 0x4E = 'NoteTask'; 0x54 = 'Text'; 0x43 = 'Codex'; 0x4C = 'Claude'; 0x45 = 'Edit' }
$reviewActionKeys = 'Pass', 'Iteration', 'Question'
$reviewActionsRefreshSeconds = 2
# The flag that PaneLinkInput adds to the code of a key with Ctrl or Alt (Common\PaneLinks.ps1).
$reviewModifiedKey = 0x10000
# The lock files of FinishReview in the folder of a review, while it runs and while its copy of the Codex session runs.
$reviewLockName = 'Finish.lock'
$reviewForkLockName = 'Finish.fork.lock'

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
	if (@($Codes).Count -ne 1 -or $before.Count -or ($code -band $reviewModifiedKey) -or -not $reviewKeyCodes.ContainsKey($code)) { return }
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
	foreach ($name in $reviewLockName, $reviewForkLockName) {
		$path = Join-Path $Folder $name
		if (-not (Test-Path -LiteralPath $path)) { continue }
		try { $stream = [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None); $stream.Dispose() } catch { return $true }
	}
	$false
}

# The state of the review actions of a top pane. Chosen: the result that you chose with C or L.
function New-ReviewActions {
	param([Parameter(Mandatory)][string]$Folder)
	[pscustomobject]@{ Folder = $Folder; Selected = $null; Chosen = $null; Conflict = $false; Knowledge = $false; NoteTask = $false; Text = $false; State = $null; Finished = $null; Notice = $null; NoticeWarn = $false; Checked = $null; Stamp = $null; Presses = [System.Collections.Generic.List[datetime]]::new(); Pending = $null }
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
# a change.
function Get-ReviewStamp {
	param([Parameter(Mandatory)][string]$Folder)
	$names = @('run.json', 'Finish.json') + @($reviewAgents | ForEach-Object { "Result_$_.json" })
	$run = Read-ReviewRun $Folder
	$parts = @(
		foreach ($name in $names) { $item = Get-Item -LiteralPath (Join-Path $Folder $name) -ErrorAction SilentlyContinue; if ($item) { "$name=$($item.LastWriteTimeUtc.Ticks)/$($item.Length)" } }
		foreach ($entry in @($run.pullRequests | Where-Object { $_ -and $_.folder })) { $item = Get-Item -LiteralPath (Join-Path $entry.folder 'pr.json') -ErrorAction SilentlyContinue; if ($item) { "copy=$($item.LastWriteTimeUtc.Ticks)" } }
	)
	$parts -join '|'
}

# Reads the result files and Finish.json again, at most every $reviewActionsRefreshSeconds, and checks the results only
# after a change of the files. The result that you chose stays chosen; else the result that an action takes without a
# choice. Returns whether the lines changed.
function Update-ReviewActions {
	param([Parameter(Mandatory)][object]$Actions, [switch]$Now)
	if (-not $Now -and $Actions.Checked -and $Actions.Checked.Elapsed.TotalSeconds -lt $reviewActionsRefreshSeconds) { return $false }
	$Actions.Checked = [Diagnostics.Stopwatch]::StartNew()
	$before = "$((Format-ReviewResultLine $Actions).Text)|$(Format-ReviewKeysLine $Actions)"
	$stamp = Get-ReviewStamp $Actions.Folder
	if ($stamp -ne $Actions.Stamp -or -not $Actions.State) {
		$Actions.State = Get-ReviewResultsState $Actions.Folder
		$finished = Read-ReviewFinish $Actions.Folder
		# A new action of FinishReview ends the notice of its start.
		if ($finished -and "$($finished.at)" -ne "$($Actions.Finished.at)") { $Actions.Notice = $null }
		$Actions.Finished = $finished
		$Actions.Stamp = $stamp
	}
	$Actions.Selected = if ($Actions.Chosen) { $Actions.Chosen } else { $Actions.State.Default }
	$before -ne "$((Format-ReviewResultLine $Actions).Text)|$(Format-ReviewKeysLine $Actions)"
}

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

# What a key does: changes the state (an extra, the chosen result), or returns the step for the pane, Kind finish (the
# Arguments of FinishReview) or edit (the Path of the file). A key without an effect sets Notice and returns $null.
function Invoke-ReviewKey {
	param([Parameter(Mandatory)][object]$Actions, [Parameter(Mandatory)][int]$Code)
	$key = $reviewKeyCodes[$Code]
	if (-not $key) { return $null }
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
			$agent = if ($Actions.Selected) { $Actions.Selected } else { @($Actions.State.Results | Where-Object Exists | ForEach-Object Agent)[0] }
			if (-not $agent) { $Actions.Notice = 'No result file yet.'; return $null }
			return [pscustomobject]@{ Kind = 'edit'; Path = Get-ReviewResultPath $Actions.Folder $agent }
		}
	}
	if (Test-ReviewFinishRuns $Actions.Folder) { $Actions.Notice = 'FinishReview runs for this review: wait for its end.'; return $null }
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
	) + @('-Pause')
	[pscustomobject]@{ Kind = 'finish'; Arguments = $arguments }
}

# The state of the results of a review for the top pane: Text and Warn of the line Result, Agents (the agents with a
# good result), Same (both results agree), and Default (the agent whose result an action takes without a choice).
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
	$text = $parts -join ' · '
	if ($good.Count -eq 2) { $text += $(if ($same) { ' · the same' } else { " · they differ: $($differences -join '; ')" }) }
	$default = if ($good.Count -eq 1) { $good[0].Agent } elseif ($same) { $good[0].Agent }
	[pscustomobject]@{ Text = $text; Warn = [bool]($good.Count -eq 2 -and -not $same) -or @($results | Where-Object { $_.Problems.Count }).Count -gt 0; Agents = @($good | ForEach-Object Agent); Same = $same; Default = $default; Results = $results; Differences = $differences }
}
