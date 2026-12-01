# The answer files of a run of AspectReview -Questions: each agent writes Answers_<agent>.json in the folder of the run
# when the exchange ends, and FinishAnswers publishes the answers of one of them and completes the Question task (QUE)
# with the action that you choose in the top pane (Common\AspectReviewPane.ps1). The pane and FinishAnswers load this
# file. It loads Common\ReviewResult.ps1: the reads of the files, the keys that come alone, the locks of Finish.lock,
# Finish.json, and the buttons are the same as of a review.
#
# The form of the file (version 1):
#   answers   One item for each question:
#     question     The question as it was asked, in its language: the publication quotes it.
#     questionRu   The question in Russian, short.
#     answerRu     The answer in Russian.
#     body         The answer in English: the text to publish.
#     source       Where the answer goes: thread (a reply in the review thread of the question), comment (one comment of
#                  the pull request with the answers of its questions), or notes (the notes of the Question task, for a
#                  question without a pull request).
#     pullRequest  The link of the pull request: required for thread and comment.
#     thread       For thread: the ID of the review thread, such as PRRT_kwDO... (Threads.md and pr.json of GetPR).
#     url          Optional: the link of the question.
#   summary   Optional: the result in Russian, a sentence.

. (Join-Path $PSScriptRoot 'ReviewResult.ps1')

$answerSources = 'thread', 'comment', 'notes'
# The keys of the actions of the answers, by their virtual key codes: P publishes the answers and completes the task, O
# only publishes them, D only completes the task, E opens the chosen answer file, and C and L choose the answers of Codex
# or of Claude.
$answerKeyCodes = @{ 0x50 = 'PublishComplete'; 0x4F = 'Publish'; 0x44 = 'Complete'; 0x45 = 'Edit'; 0x43 = 'Codex'; 0x4C = 'Claude' }
$answerButtons = [ordered]@{ PublishComplete = @('P', 'Publish & complete'); Publish = @('O', 'Publish'); Complete = @('D', 'Complete') }
# The words of the actions in Finish.json and in the pane.
$answerActionWords = @{ publishcomplete = 'publish & complete'; publish = 'publish'; complete = 'complete' }
$answerPullRequestPattern = '^https://github\.com/[^/\s]+/[^/\s]+/pull/\d+$'

function Get-AnswerResultPath {
	param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][string]$Agent)
	Join-Path $Folder "Answers_$Agent.json"
}

# The problems of the data of an answer file, as messages for the agent that wrote it. An empty list: the file is good.
function Test-AnswerResultData {
	param([Parameter(Mandatory)][object]$Data)
	$problems = [System.Collections.Generic.List[string]]::new()
	$answers = @($Data.answers | Where-Object { $_ })
	if (-not $answers.Count) { $problems.Add('answers is empty: give one item for each question.') }
	$threads = @{}
	$number = 0
	foreach ($answer in $answers) {
		$number++
		$what = "answer $number"
		foreach ($name in 'question', 'questionRu', 'answerRu', 'body') { if (-not "$($answer.$name)".Trim()) { $problems.Add("$($what): $name is empty.") } }
		$source = [string]$answer.source
		if ($source -cnotin $answerSources) { $problems.Add("$($what): source must be thread, comment, or notes, not '$source'."); continue }
		$pullRequest = [string]$answer.pullRequest
		if ($source -in 'thread', 'comment' -and $pullRequest -notmatch $answerPullRequestPattern) { $problems.Add("$($what): source $source needs pullRequest, the link of a pull request such as https://github.com/WiseTechGlobal/CargoWise/pull/123, not '$pullRequest'.") }
		if ($source -eq 'thread') {
			$thread = [string]$answer.thread
			if ($thread -notmatch '^PRRT_[A-Za-z0-9_-]+$') { $problems.Add("$($what): source thread needs thread, the ID of the review thread such as PRRT_kwDO... from Threads.md or pr.json of the copy, not '$thread'.") }
			elseif ($threads.ContainsKey($thread)) { $problems.Add("$($what): the thread $thread has answer $($threads[$thread]) already: give one answer for each thread.") }
			else { $threads[$thread] = $number }
		}
	}
	@($problems)
}

# The answer file of an agent: Agent, Path, Exists, Written (the time of the file, UTC), Data, and Problems.
function Read-AnswerResult {
	param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][string]$Agent)
	$path = Get-AnswerResultPath $Folder $Agent
	$result = [pscustomobject]@{ Agent = $Agent; Path = $path; Exists = $false; Written = $null; Data = $null; Problems = @() }
	$text = Read-ReviewText $path
	if ($null -eq $text) { return $result }
	$result.Exists = $true
	$result.Written = try { [IO.File]::GetLastWriteTimeUtc($path) } catch { $null }
	$data = try { $text | ConvertFrom-Json -ErrorAction Stop } catch { $result.Problems = @("$path is not JSON: $($_.Exception.Message)"); return $result }
	if ($null -eq $data -or $data.GetType() -ne [System.Management.Automation.PSCustomObject]) { $result.Problems = @("$path must hold one JSON object."); return $result }
	$result.Data = $data
	$result.Problems = @(Test-AnswerResultData $data)
	$result
}

# The answers by their place, such as "3 answers (2 in threads, 1 in a comment)".
function Format-AnswerCounts {
	param([object]$Data)
	$answers = @($Data.answers | Where-Object { $_ })
	if (-not $answers.Count) { return 'no answers' }
	$words = @{ thread = 'in threads'; comment = 'in comments'; notes = 'in the notes' }
	$parts = @(foreach ($source in $answerSources) { $count = @($answers | Where-Object { $_.source -eq $source }).Count; if ($count) { "$count $($words[$source])" } })
	"$($answers.Count) answer$(if ($answers.Count -ne 1) { 's' }) ($($parts -join ', '))"
}

# The place of an answer, for a comparison: the thread, or the pull request of a comment, or the notes.
function Get-AnswerKey {
	param([object]$Answer)
	switch ([string]$Answer.source) {
		'thread' { "thread $($Answer.thread)" }
		'comment' { "comment of $($Answer.pullRequest)" }
		default { 'notes' }
	}
}

# The differences of two good answer files: the number of the answers and their places, with the number of the answers
# of each place. The words of two agents differ, so they do not count.
function Compare-AnswerResults {
	param([Parameter(Mandatory)][object]$First, [Parameter(Mandatory)][object]$Second)
	$differences = [System.Collections.Generic.List[string]]::new()
	$a = @($First.Data.answers | Where-Object { $_ } | ForEach-Object { Get-AnswerKey $_ })
	$b = @($Second.Data.answers | Where-Object { $_ } | ForEach-Object { Get-AnswerKey $_ })
	if ($a.Count -ne $b.Count) { $differences.Add("answers: $($First.Agent) $($a.Count), $($Second.Agent) $($b.Count)") }
	foreach ($key in @($a | Select-Object -Unique)) { if ($key -notin $b) { $differences.Add("only $($First.Agent): $key") } }
	foreach ($key in @($b | Select-Object -Unique)) { if ($key -notin $a) { $differences.Add("only $($Second.Agent): $key") } }
	# The same places with other numbers of answers, such as two comments and one note against one comment and two notes.
	foreach ($key in @($a | Where-Object { $_ -in $b } | Select-Object -Unique)) {
		$inFirst = @($a | Where-Object { $_ -eq $key }).Count
		$inSecond = @($b | Where-Object { $_ -eq $key }).Count
		if ($inFirst -ne $inSecond) { $differences.Add("$($key): $($First.Agent) $inFirst, $($Second.Agent) $inSecond") }
	}
	@($differences)
}

# The state of the answer files for the top pane: Text and Warn, Agents (the agents with a good file), Same (both files
# answer the same places), Default (the agent whose answers an action takes without a choice), Results, Differences, and
# TextDifferences (Compare-ReviewTexts of two files at the same places: their texts differ in words).
function Get-AnswersState {
	param([Parameter(Mandatory)][string]$Folder, [string[]]$Agents = $reviewAgents)
	$results = @(foreach ($agent in $Agents) { Read-AnswerResult $Folder $agent })
	$good = @($results | Where-Object { $_.Exists -and -not $_.Problems.Count })
	$parts = foreach ($result in $results) {
		if (-not $result.Exists) { "$($result.Agent): no answers yet" }
		elseif ($result.Problems.Count) { "$($result.Agent): $($result.Problems.Count) problem$(if ($result.Problems.Count -ne 1) { 's' }) in $(Split-Path $result.Path -Leaf)" }
		else { "$($result.Agent): $(Format-AnswerCounts $result.Data)" }
	}
	$same = $false
	$differences = @()
	if ($good.Count -eq 2) {
		$differences = @(Compare-AnswerResults $good[0] $good[1])
		$same = -not $differences.Count
	}
	# The words of two agents at the same places, as the publication gives them: a reply in a thread gives only the
	# answer; a comment and the notes quote the question before the answer.
	$textDifferences = @(if ($same) { Compare-ReviewTexts @($good[0].Data.answers) @($good[1].Data.answers) { Get-AnswerKey $args[0] } { if ($args[0].source -eq 'thread') { [string]$args[0].body } else { "> $($args[0].question)`n`n$($args[0].body)" } } })
	$text = $parts -join ' · '
	if ($good.Count -eq 2) { $text += $(if ($same -and $textDifferences.Count) { ' · the same places, other texts' } elseif ($same) { ' · the same places' } else { " · they differ: $($differences -join '; ')" }) }
	$default = if ($good.Count -eq 1) { $good[0].Agent } elseif ($same) { $good[0].Agent }
	[pscustomobject]@{ Text = $text; Warn = [bool]($good.Count -eq 2 -and -not $same) -or @($results | Where-Object { $_.Problems.Count }).Count -gt 0; Agents = @($good | ForEach-Object { $_.Agent }); Same = $same; Default = $default; Results = $results; Differences = $differences; TextDifferences = $textDifferences }
}

# ---- The top pane ----

# The state of the actions of the answers of a top pane, as New-ReviewActions: Kind answers and the keys of the answers.
function New-AnswerActions {
	param([Parameter(Mandatory)][string]$Folder)
	$actions = New-ReviewActions $Folder
	$actions | Add-Member -NotePropertyName Kind -NotePropertyValue 'answers'
	$actions | Add-Member -NotePropertyName KeyCodes -NotePropertyValue $answerKeyCodes
	$actions
}

# What the lines of the pane show from the actions of the answers, for the check of a change.
function Get-AnswerActionsSignature {
	param([Parameter(Mandatory)][object]$Actions)
	$starting = [bool]($Actions.StartedAt -and $Actions.StartedAt.Elapsed.TotalSeconds -lt $reviewStartSeconds)
	"$($Actions.State.Text)|$($Actions.Selected)|$($Actions.Chosen)|$($Actions.Notice)|$($Actions.NoticeWarn)|$($Actions.Finished.at)|$($Actions.Finished.code)|$([bool]$Actions.Running)|$([bool]$Actions.PaneOpen)|$starting|$(Test-ReviewCanCancel $Actions)|$(Get-ReviewTextsSignature $Actions.State)"
}

# Reads the answer files and Finish.json again, at most every $reviewActionsRefreshSeconds, as Update-ReviewActions does.
# Returns whether the lines changed since the last call.
function Update-AnswerActions {
	param([Parameter(Mandatory)][object]$Actions, [switch]$Now)
	if (-not $Now -and $Actions.Checked -and $Actions.Checked.Elapsed.TotalSeconds -lt $reviewActionsRefreshSeconds) { return $false }
	$Actions.Checked = [Diagnostics.Stopwatch]::StartNew()
	$wasRunning = [bool]$Actions.Running
	$Actions.Running = Test-ReviewFinishRuns $Actions.Folder
	if ($Actions.Running) { $Actions.SeenRunning = $true }
	if ($wasRunning -and -not $Actions.Running) { $Actions.Notice = $null }
	Update-ReviewPaneOpen $Actions
	$stamp = Get-ReviewStamp $Actions.Folder -Prefix 'Answers'
	if ($stamp -ne $Actions.Stamp -or -not $Actions.State) {
		$Actions.State = Get-AnswersState $Actions.Folder
		$finished = Read-ReviewFinish $Actions.Folder
		if ($finished -and "$($finished.at)" -ne "$($Actions.Finished.at)") { $Actions.Notice = $null }
		$Actions.Finished = $finished
		$Actions.Stamp = $stamp
	}
	$Actions.Selected = if ($Actions.Chosen) { $Actions.Chosen } else { $Actions.State.Default }
	$signature = Get-AnswerActionsSignature $Actions
	$changed = $signature -ne $Actions.Shown
	$Actions.Shown = $signature
	$changed
}

# The parts of the line Result of the answers: the notice, the answers (one line when both answer the same places), their
# problems and differences as details, and the last action of FinishAnswers, or that it runs, and that its pane waits for
# a key.
function Get-AnswerResultParts {
	param([Parameter(Mandatory)][object]$Actions)
	$parts = [System.Collections.Generic.List[hashtable]]::new()
	if ($Actions.Notice) {
		$parts.Add(@{ Text = [string]$Actions.Notice; Style = $(if ($Actions.NoticeWarn) { '33' } else { '36' }); Detail = $(if ("$($Actions.Notice)".Length -gt 80) { [string]$Actions.Notice }) })
		$parts.Add(@{ Text = '     ' })
	}
	if (-not $Actions.State) {
		$parts.Add(@{ Text = 'The agents write their answers at the end of the exchange.'; Style = '90' })
		return @($parts)
	}
	$state = $Actions.State
	$good = @($state.Results | Where-Object { $_.Exists -and -not $_.Problems.Count })
	if ($state.Same -and $good.Count -eq 2) {
		$parts.Add(@{ Text = 'Both: '; Style = '1' })
		$parts.Add(@{ Text = (Format-AnswerCounts $good[0].Data); Style = '1;36' })
		# The words differ: the choice of the answers shows, and a click shows both texts.
		if (@($state.TextDifferences).Count) {
			$parts.Add(@{ Text = " $([char]0x00B7) " })
			$parts.Add(@{ Text = 'texts differ: C or L'; Style = '33;4'; Action = 'Texts' })
		}
	} else {
		if ($good.Count -eq 2) {
			$parts.Add(@{ Text = "$([char]0x26A0) they differ: choose one"; Style = '33;4'; Detail = "The answers differ:`n$(@($state.Differences | ForEach-Object { "- $_" }) -join "`n")" })
			$parts.Add(@{ Text = '     ' })
		}
		$first = $true
		foreach ($result in @($state.Results)) {
			if (-not $first) { $parts.Add(@{ Text = '     ' }) }
			$first = $false
			$parts.Add(@{ Text = "$($result.Agent): "; Style = '1' })
			if (-not $result.Exists) {
				$parts.Add(@{ Text = 'no answers yet'; Style = '90' })
			} elseif ($result.Problems.Count) {
				$parts.Add(@{ Text = "$($result.Problems.Count) problem$(if ($result.Problems.Count -ne 1) { 's' }) in $(Split-Path $result.Path -Leaf)"; Style = '33;4'; Detail = "$(Split-Path $result.Path -Leaf):`n$(@($result.Problems | ForEach-Object { "- $_" }) -join "`n")" })
			} else {
				$parts.Add(@{ Text = (Format-AnswerCounts $result.Data); Style = '1;36' })
			}
		}
	}
	$finished = $Actions.Finished
	if ($Actions.Running) {
		$parts.Add(@{ Text = '     ' })
		$parts.Add(@{ Text = "$([char]0x25D0) FinishAnswers runs"; Style = '36' })
	} elseif ($Actions.StartedAt -and $Actions.StartedAt.Elapsed.TotalSeconds -lt $reviewStartSeconds) {
		$parts.Add(@{ Text = '     ' })
		$parts.Add(@{ Text = "$([char]0x25D0) FinishAnswers starts"; Style = '36' })
	} elseif ($finished) {
		$parts.Add(@{ Text = '     ' })
		$word = $answerActionWords[[string]$finished.action]
		if (-not $word) { $word = [string]$finished.action }
		$by = if ($finished.agent) { " by $($finished.agent)" }
		if ($finished.code) {
			$parts.Add(@{ Text = "$([char]0x2716) $word failed$by $(Format-ReviewFinishTime $finished)".TrimEnd(); Style = '1;31'; Detail = $(if ($finished.error) { "FinishAnswers failed $word$by at the stage $($finished.stage):`n$($finished.error)" }) })
		} else {
			$parts.Add(@{ Text = "$([char]0x2714) $word done$by $(Format-ReviewFinishTime $finished)".TrimEnd(); Style = '1;32' })
		}
	}
	if (Test-ReviewPaneWaits $Actions) { $parts.Add(@{ Text = " · $reviewPaneWaits"; Style = '90' }) }
	@($parts)
}

# The parts of the line of the actions of the answers: with two good files that differ, after a choice, or when the
# chosen file got a problem, or when their texts differ, first the choice of the answers; the buttons of the actions,
# Publish & complete in green; and the button that opens the answer file. The publications wait for good answers;
# Complete needs none. Width: as in Get-ReviewActionParts.
function Get-AnswerActionParts {
	param([Parameter(Mandatory)][object]$Actions, [int]$Width = 0)
	$busy = Test-ReviewActionsBusy $Actions
	$lost = $Actions.Chosen -and $Actions.Chosen -notin @($Actions.State.Agents)
	foreach ($short in $false, $true) {
		$gap = if ($short) { '  ' } else { '     ' }
		$parts = [System.Collections.Generic.List[hashtable]]::new()
		# The cancel of the action that starts comes first: a wrong click is noticed at once.
		if (Test-ReviewCanCancel $Actions) { $parts.Add((New-ReviewButton 'Esc' 'Cancel' 'Cancel' 'cancel')); $parts.Add(@{ Text = $gap }) }
		if ((@($Actions.State.Agents).Count -eq 2 -and (-not $Actions.State.Same -or $Actions.Chosen -or @($Actions.State.TextDifferences).Count)) -or $lost) {
			if (-not $short) { $parts.Add(@{ Text = 'answers '; Style = '90' }) }
			$parts.Add((New-ReviewButton 'C' 'Codex' 'Codex' $(if ($Actions.Selected -eq 'Codex') { 'chosen' } else { 'normal' })))
			$parts.Add(@{ Text = ' ' })
			$parts.Add((New-ReviewButton 'L' 'Claude' 'Claude' $(if ($Actions.Selected -eq 'Claude') { 'chosen' } else { 'normal' })))
			$parts.Add(@{ Text = $gap })
		}
		$firstButton = $true
		foreach ($name in $answerButtons.Keys) {
			$needsAnswers = $name -ne 'Complete'
			$state = if ($busy -or ($needsAnswers -and ($lost -or -not $Actions.Selected))) { 'disabled' } elseif ($name -eq 'PublishComplete') { 'recommended' } else { 'normal' }
			if (-not $firstButton) { $parts.Add(@{ Text = ' ' }) }
			$firstButton = $false
			$parts.Add((New-ReviewButton $answerButtons[$name][0] $answerButtons[$name][1] $name $state))
		}
		$parts.Add(@{ Text = $gap })
		$parts.Add((New-ReviewButton 'E' $(if ($short) { 'edit' } else { 'edit answers' }) 'Edit' $(if ($Actions.Selected -or @($Actions.State.Results | Where-Object Exists).Count) { 'normal' } else { 'disabled' })))
		$length = ($parts | ForEach-Object { ([string]$_.Text).Length } | Measure-Object -Sum).Sum
		if ($short -or $Width -le 0 -or $length -le $Width) { return @($parts) }
	}
}

# What an action of a key or of a click does with the answers: changes the chosen answers, or returns the step for the
# pane, Kind finish (Script FinishAnswers.ps1, Action, and Arguments) or edit (the Path of the file). An action without
# an effect sets Notice and returns $null.
function Invoke-AnswerAction {
	param([Parameter(Mandatory)][object]$Actions, [Parameter(Mandatory)][string]$Name)
	# A click on "texts differ": both texts in a file.
	if ($Name -eq 'Texts' -and @($Actions.State.TextDifferences).Count) { return [pscustomobject]@{ Kind = 'edit'; Path = Write-ReviewTexts $Actions.Folder $Actions.State } }
	if ($Name -eq 'Cancel') { Send-ReviewCancel $Actions; return $null }
	if ($Name -notin $answerKeyCodes.Values) { return $null }
	$Actions.Notice = $null
	$Actions.NoticeWarn = $true
	switch ($Name) {
		{ $_ -in 'Codex', 'Claude' } {
			if ($Name -in @($Actions.State.Agents)) { $Actions.Chosen = $Name; $Actions.Selected = $Name } else { $Actions.Notice = "$Name has no good answers." }
			return $null
		}
		'Edit' {
			$agent = if ($Actions.Selected) { $Actions.Selected } else { @($Actions.State.Results | Where-Object Exists | ForEach-Object { $_.Agent })[0] }
			if (-not $agent) { $Actions.Notice = 'No answer file yet.'; return $null }
			return [pscustomobject]@{ Kind = 'edit'; Path = Get-AnswerResultPath $Actions.Folder $agent }
		}
	}
	if ($Actions.StartedAt -and $Actions.StartedAt.Elapsed.TotalSeconds -lt $reviewStartSeconds) { $Actions.Notice = "FinishAnswers starts for these questions: wait for it$(if (Test-ReviewCanCancel $Actions) { ', or press Esc to cancel it' })."; return $null }
	if (Test-ReviewFinishRuns $Actions.Folder) { $Actions.Notice = "FinishAnswers runs for these questions: wait for its end$(if (Test-ReviewCanCancel $Actions) { ', or press Esc to cancel it before its action' })."; return $null }
	if (Test-ReviewPaneOpen $Actions.Folder) { $Actions.Notice = $reviewPaneOpenNotice; return $null }
	$arguments = @($Actions.Folder)
	if ($Name -ne 'Complete') {
		if ($Actions.Chosen -and $Actions.Chosen -notin @($Actions.State.Agents)) { $Actions.Notice = "The answers of $($Actions.Chosen) have a problem now: wait, or choose other ones."; return $null }
		if (-not $Actions.Selected) {
			$Actions.Notice = if (@($Actions.State.Agents).Count -eq 2) { 'The answers differ: choose them with C or L.' } else { 'No good answers yet.' }
			return $null
		}
		$arguments += '-Agent', $Actions.Selected
	}
	# -Auto: the action starts by itself after its wait, which Esc in its pane cancels.
	$arguments += '-Action', $Name, '-Pause', '-Auto'
	[pscustomobject]@{ Kind = 'finish'; Script = 'FinishAnswers.ps1'; Action = $answerButtons[$Name][1]; Arguments = $arguments }
}
