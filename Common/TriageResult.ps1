# The result of a triage of Issue -Task, the work on a triage task (TRI) of an incident: when Codex and Claude agree on
# the result, Codex writes triage.md and then triage.json in the folder of the issue, and Claude checks both.
# FinishTriage puts the text of triage.md into the notes of the triage task and completes it, or asks the questions of
# triage.md in a Question task (QUE) before it, with the action that you choose in the top pane of Issue
# (Common\TriagePane.ps1). The pane and FinishTriage load this file. It loads Common\ReviewResult.ps1: the keys that
# come alone, the buttons, the start and the cancel of a finish script, its lock files, and Finish.json, in the folder
# .triage of the issue, are the same as of a review.
#
# triage.md: the text for ediProd, in English and in Markdown (paragraphs, lists, bold, code, and links): the result of
# the triage for the notes of the triage task, or the questions for the notes of the Question task.
# triage.json (version 1):
#   task                The key of the triage task: a file of another triage task is not a result of this one.
#   outcome             done: the result is ready for the notes of the triage task. questions: a person must answer the
#                       questions of triage.md before the result.
#   summary             The result in Russian, a sentence: the top pane shows it.
#   closeInvestigation  Optional, for done: true when the result answers the incident fully, so that the investigation
#                       task (INV) after the triage task is not necessary. The top pane then offers to complete it too.
#   staff               For questions: the staff code of the person who answers, such as ABC.

. (Join-Path $PSScriptRoot 'ReviewResult.ps1')

$triageResultName = 'triage.json'
$triageNotesName = 'triage.md'
$triageOutcomes = 'done', 'questions'
# The folder of the lock files, Finish.start, Finish.cancel, and Finish.json of FinishTriage in the folder of an issue.
$triageRunName = '.triage'
# A staff code, as staff in ~\ediProd.toml.
$triageStaffPattern = '^[A-Za-z0-9.]{2,3}\z'
# The keys of the actions, by their virtual key codes: F finishes the triage, Q asks the questions, I turns the
# completion of the investigation task on or off, and E opens triage.md.
$triageKeyCodes = @{ 0x46 = 'Finish'; 0x51 = 'Ask'; 0x49 = 'Investigation'; 0x45 = 'Edit' }
$triageButtons = [ordered]@{ Finish = @('F', 'Finish triage'); Ask = @('Q', 'Ask questions') }
# The words of the actions of Finish.json in the pane.
$triageActionWords = @{ finish = 'finish'; ask = 'questions' }

# The folder of the files of FinishTriage in the folder of an issue.
function Get-TriageRunFolder {
	param([Parameter(Mandatory)][string]$Folder)
	Join-Path $Folder $triageRunName
}

# A short hash of the texts of triage.json and triage.md: Finish.json records the result that an action took.
function Get-TriageHash {
	param([string]$Json, [string]$Notes)
	$bytes = [Text.Encoding]::UTF8.GetBytes("$Json`n`u{0}`n$Notes")
	([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))).Substring(0, 16).ToLowerInvariant()
}

# The problems of a result, as messages for the agent that wrote it. Task: the key of the triage task of the issue, or
# $null for any. An empty list: the result is good.
function Test-TriageResultData {
	param([Parameter(Mandatory)][object]$Data, [string]$Notes, [string]$Task)
	$problems = [System.Collections.Generic.List[string]]::new()
	$key = "$($Data.task)".Trim().ToLowerInvariant()
	if (-not $key) { $problems.Add('task is empty: give the key of the triage task.') }
	elseif ($Task -and $key -ne $Task.ToLowerInvariant()) { $problems.Add("task is $key, not the triage task $Task of this issue.") }
	$outcome = [string]$Data.outcome
	if ($outcome -cnotin $triageOutcomes) { $problems.Add("outcome must be done or questions, not '$outcome'.") }
	if (-not "$($Data.summary)".Trim()) { $problems.Add('summary is empty: give the result in Russian, a sentence.') }
	if ($null -ne $Data.closeInvestigation -and $Data.closeInvestigation -isnot [bool]) { $problems.Add("closeInvestigation must be true or false, not '$($Data.closeInvestigation)'.") }
	if ($outcome -ceq 'questions' -and "$($Data.staff)".Trim() -notmatch $triageStaffPattern) { $problems.Add("outcome questions needs staff, the staff code of the person who answers, such as ABC, not '$($Data.staff)'.") }
	if ($outcome -ceq 'questions' -and $Data.closeInvestigation -eq $true) { $problems.Add('closeInvestigation is for the outcome done: questions keep the investigation task.') }
	if (-not "$Notes".Trim()) { $problems.Add("$triageNotesName is missing or empty: write the text for ediProd there, in English.") }
	@($problems)
}

# The result of the triage in the folder of an issue: Path (triage.json), NotesPath (triage.md), Exists (triage.json is
# there), Data, Notes (the text of triage.md), Hash, DataHash (of triage.json alone), and Problems.
function Read-TriageResult {
	param([Parameter(Mandatory)][string]$Folder, [string]$Task)
	$path = Join-Path $Folder $triageResultName
	$notesPath = Join-Path $Folder $triageNotesName
	$result = [pscustomobject]@{ Path = $path; NotesPath = $notesPath; Exists = $false; Data = $null; Notes = $null; Hash = $null; DataHash = $null; Problems = @() }
	$text = Read-ReviewText $path
	if ($null -eq $text) { return $result }
	$result.Exists = $true
	$notes = Read-ReviewText $notesPath
	if ($null -ne $notes) { $result.Notes = $notes.Trim() }
	$result.Hash = Get-TriageHash $text $notes
	# The hash of triage.json alone: the box of the investigation task follows it (Update-TriageActions).
	$result.DataHash = Get-TriageHash $text ''
	$data = try { $text | ConvertFrom-Json -ErrorAction Stop } catch { $result.Problems = @("$triageResultName is not JSON: $($_.Exception.Message)"); return $result }
	if ($null -eq $data -or $data.GetType() -ne [System.Management.Automation.PSCustomObject]) { $result.Problems = @("$triageResultName must hold one JSON object."); return $result }
	$result.Data = $data
	$result.Problems = @(Test-TriageResultData $data $result.Notes $Task)
	$result
}

# ---- The top pane ----

# The state of the actions of the top pane of a triage, as New-ReviewActions, in the folder .triage of the issue:
# IssueFolder, Task (the key of the triage task), ConfigFile (the settings with the staff code, for FinishTriage), and
# Investigation, the box of the investigation task when you changed it, or $null: the result tells it then
# (Test-TriageClosesInvestigation).
function New-TriageActions {
	param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][string]$Task, [string]$ConfigFile)
	$runFolder = Get-TriageRunFolder $Folder
	# Send-ReviewCancel writes Finish.cancel here, also before FinishTriage starts.
	$null = [IO.Directory]::CreateDirectory($runFolder)
	$actions = New-ReviewActions $runFolder
	$actions | Add-Member -NotePropertyMembers ([ordered]@{ Kind = 'triage'; FinishName = 'FinishTriage'; KeyCodes = $triageKeyCodes; IssueFolder = $Folder; Task = $Task.ToLowerInvariant(); ConfigFile = $ConfigFile; Investigation = $null })
	$actions
}

# Whether Finish completes the investigation task too: the box after you changed it, else closeInvestigation of the
# result.
function Test-TriageClosesInvestigation {
	param([Parameter(Mandatory)][object]$Actions)
	if ($null -ne $Actions.Investigation) { return [bool]$Actions.Investigation }
	$Actions.State.Data.closeInvestigation -eq $true
}

# The time and the size of the files of the result and of Finish.json: the pane reads the result again only after a
# change.
function Get-TriageStamp {
	param([Parameter(Mandatory)][object]$Actions)
	@(foreach ($path in (Join-Path $Actions.IssueFolder $triageResultName), (Join-Path $Actions.IssueFolder $triageNotesName), (Join-Path $Actions.Folder 'Finish.json')) {
		$item = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
		if ($item) { "$($item.Name)=$($item.LastWriteTimeUtc.Ticks)/$($item.Length)" }
	}) -join '|'
}

# Reads the result and Finish.json again, at most every $reviewActionsRefreshSeconds, as Update-ReviewActions does. A
# new triage.json of the agents resets the box of the investigation task to its closeInvestigation: your change of
# triage.md (E) keeps it. A new result ends a notice about the earlier result, such as No result yet, unless
# FinishTriage starts or runs. Returns whether the lines changed since the last call.
function Update-TriageActions {
	param([Parameter(Mandatory)][object]$Actions, [switch]$Now)
	if (-not $Now -and $Actions.Checked -and $Actions.Checked.Elapsed.TotalSeconds -lt $reviewActionsRefreshSeconds) { return $false }
	$Actions.Checked = [Diagnostics.Stopwatch]::StartNew()
	$wasRunning = [bool]$Actions.Running
	$Actions.Running = Test-ReviewFinishRuns $Actions.Folder
	if ($Actions.Running) { $Actions.SeenRunning = $true }
	if ($wasRunning -and -not $Actions.Running) { $Actions.Notice = $null }
	Update-ReviewPaneOpen $Actions
	$stamp = Get-TriageStamp $Actions
	if ($stamp -ne $Actions.Stamp -or -not $Actions.State) {
		$hash = $Actions.State.Hash
		$dataHash = $Actions.State.DataHash
		$Actions.State = Read-TriageResult $Actions.IssueFolder $Actions.Task
		if ($Actions.State.DataHash -ne $dataHash) { $Actions.Investigation = $null }
		if ($Actions.State.Hash -ne $hash) {
			if (-not $Actions.Running -and -not ($Actions.StartedAt -and $Actions.StartedAt.Elapsed.TotalSeconds -lt $reviewStartSeconds)) { $Actions.Notice = $null }
		}
		$finished = Read-ReviewFinish $Actions.Folder
		if ($finished -and "$($finished.at)" -ne "$($Actions.Finished.at)") { $Actions.Notice = $null }
		$Actions.Finished = $finished
		$Actions.Stamp = $stamp
	}
	$starting = [bool]($Actions.StartedAt -and $Actions.StartedAt.Elapsed.TotalSeconds -lt $reviewStartSeconds)
	$signature = "$($Actions.State.Hash)|$(@($Actions.State.Problems).Count)|$(Test-TriageClosesInvestigation $Actions)|$($Actions.Notice)|$($Actions.NoticeWarn)|$($Actions.Finished.at)|$($Actions.Finished.code)|$([bool]$Actions.Running)|$([bool]$Actions.PaneOpen)|$starting|$(Test-ReviewCanCancel $Actions)"
	$changed = $signature -ne $Actions.Shown
	$Actions.Shown = $signature
	$changed
}

# The parts of the line Triage: the notice, the outcome, the last action of FinishTriage, or that it runs, and the
# summary of the result, which the width of the pane can cut. A problem of the result and a failed action show their
# text on a click.
function Get-TriageResultParts {
	param([Parameter(Mandatory)][object]$Actions)
	$parts = [System.Collections.Generic.List[hashtable]]::new()
	if ($Actions.Notice) {
		$parts.Add(@{ Text = [string]$Actions.Notice; Style = $(if ($Actions.NoticeWarn) { '33' } else { '36' }); Detail = $(if ("$($Actions.Notice)".Length -gt 80) { [string]$Actions.Notice }) })
		$parts.Add(@{ Text = '     ' })
	}
	$state = $Actions.State
	if (-not $state.Exists) {
		$parts.Add(@{ Text = "The agents write $triageNotesName and $triageResultName when they agree on the result."; Style = '90' })
	} elseif (@($state.Problems).Count) {
		$count = @($state.Problems).Count
		$parts.Add(@{ Text = "$([char]0x26A0) $count problem$(if ($count -ne 1) { 's' }) in the result"; Style = '33;4'; Detail = "The result of the triage:`n$(@($state.Problems | ForEach-Object { "- $_" }) -join "`n")" })
	} elseif ($state.Data.outcome -ceq 'done') {
		$parts.Add(@{ Text = 'done'; Style = '1;32' })
		if (Test-TriageClosesInvestigation $Actions) { $parts.Add(@{ Text = ' + INV'; Style = '32' }) }
	} else {
		$parts.Add(@{ Text = "questions for $("$($state.Data.staff)".Trim().ToUpperInvariant())"; Style = '1;36' })
	}
	$finished = $Actions.Finished
	if ($Actions.Running) {
		$parts.Add(@{ Text = '     ' })
		$parts.Add(@{ Text = "$([char]0x25D0) FinishTriage runs"; Style = '36' })
	} elseif ($Actions.StartedAt -and $Actions.StartedAt.Elapsed.TotalSeconds -lt $reviewStartSeconds) {
		$parts.Add(@{ Text = '     ' })
		$parts.Add(@{ Text = "$([char]0x25D0) FinishTriage starts"; Style = '36' })
	} elseif ($finished) {
		$parts.Add(@{ Text = '     ' })
		$word = $triageActionWords[[string]$finished.action]
		if (-not $word) { $word = [string]$finished.action }
		# A result that changed after the action: the action took the one before.
		$older = if ($state.Hash -and $finished.hash -and $finished.hash -ne $state.Hash) { ' (an older result)' }
		if ($finished.code) {
			$parts.Add(@{ Text = "$([char]0x2716) $word failed $(Format-ReviewFinishTime $finished)$older".TrimEnd(); Style = '1;31'; Detail = $(if ($finished.error) { "FinishTriage failed $word at the stage $($finished.stage):`n$($finished.error)" }) })
		} else {
			$parts.Add(@{ Text = "$([char]0x2714) $word done $(Format-ReviewFinishTime $finished)$older".TrimEnd(); Style = '1;32' })
		}
	}
	if (Test-ReviewPaneWaits $Actions) { $parts.Add(@{ Text = " · $reviewPaneWaits"; Style = '90' }) }
	if ($state.Exists -and -not @($state.Problems).Count) {
		$parts.Add(@{ Text = '     ' })
		$parts.Add(@{ Text = ("$($state.Data.summary)" -replace '\s+', ' ').Trim() })
	}
	@($parts)
}

# The parts of the line of the actions: the cancel of the action that starts, the buttons Finish triage (green for a
# result done) and Ask questions (green for questions), the box of the investigation task, and the button that opens
# triage.md. The buttons are gray while FinishTriage runs or starts, or while its pane waits for its key, or without a
# good result of their outcome. Width: the columns for the parts, as in Get-ReviewActionParts.
function Get-TriageActionParts {
	param([Parameter(Mandatory)][object]$Actions, [int]$Width = 0)
	$busy = Test-ReviewActionsBusy $Actions
	$good = $Actions.State.Exists -and -not @($Actions.State.Problems).Count
	$outcome = if ($good) { [string]$Actions.State.Data.outcome }
	foreach ($short in $false, $true) {
		$gap = if ($short) { '  ' } else { '     ' }
		$parts = [System.Collections.Generic.List[hashtable]]::new()
		if (Test-ReviewCanCancel $Actions) { $parts.Add((New-ReviewButton 'Esc' 'Cancel' 'Cancel' 'cancel')); $parts.Add(@{ Text = $gap }) }
		$parts.Add((New-ReviewButton 'F' $(if ($short) { 'Finish' } else { $triageButtons.Finish[1] }) 'Finish' $(if ($busy -or $outcome -cne 'done') { 'disabled' } else { 'recommended' })))
		$parts.Add(@{ Text = ' ' })
		$parts.Add((New-ReviewButton 'Q' $(if ($short) { 'Ask' } else { $triageButtons.Ask[1] }) 'Ask' $(if ($busy -or $outcome -cne 'questions') { 'disabled' } else { 'recommended' })))
		$parts.Add(@{ Text = $gap })
		$on = Test-TriageClosesInvestigation $Actions
		$parts.Add(@{ Text = $(if ($on) { '[x]' } else { '[ ]' }); Style = $(if ($on) { '1;32' } else { '37' }); Action = 'Investigation' })
		$parts.Add(@{ Text = " I $(if ($short) { 'INV' } else { 'complete INV' })"; Style = $(if ($on) { '32' }); Action = 'Investigation' })
		$parts.Add(@{ Text = $gap })
		$parts.Add((New-ReviewButton 'E' $(if ($short) { 'edit' } else { "edit $triageNotesName" }) 'Edit' $(if ($Actions.State.Exists -or (Test-Path -LiteralPath (Join-Path $Actions.IssueFolder $triageNotesName))) { 'normal' } else { 'disabled' })))
		$length = ($parts | ForEach-Object { ([string]$_.Text).Length } | Measure-Object -Sum).Sum
		if ($short -or $Width -le 0 -or $length -le $Width) { return @($parts) }
	}
}

# What an action of a key or of a click does: changes the box of the investigation task, or returns the step for the
# pane, Kind finish (Script FinishTriage.ps1, Action, and Arguments) or edit (the Path of the file). An action without
# an effect sets Notice and returns $null.
function Invoke-TriageAction {
	param([Parameter(Mandatory)][object]$Actions, [Parameter(Mandatory)][string]$Name)
	if ($Name -eq 'Cancel') { Send-ReviewCancel $Actions; return $null }
	if ($Name -notin $triageKeyCodes.Values) { return $null }
	$Actions.Notice = $null
	$Actions.NoticeWarn = $true
	switch ($Name) {
		'Investigation' { $Actions.Investigation = -not (Test-TriageClosesInvestigation $Actions); return $null }
		'Edit' {
			$path = @((Join-Path $Actions.IssueFolder $triageNotesName), (Join-Path $Actions.IssueFolder $triageResultName) | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf })[0]
			if (-not $path) { $Actions.Notice = "No $triageNotesName yet: the agents write it with the result."; return $null }
			return [pscustomobject]@{ Kind = 'edit'; Path = $path }
		}
	}
	if ($Actions.StartedAt -and $Actions.StartedAt.Elapsed.TotalSeconds -lt $reviewStartSeconds) { $Actions.Notice = "FinishTriage starts for this triage: wait for it$(if (Test-ReviewCanCancel $Actions) { ', or press Esc to cancel it' })."; return $null }
	if (Test-ReviewFinishRuns $Actions.Folder) { $Actions.Notice = "FinishTriage runs for this triage: wait for its end$(if (Test-ReviewCanCancel $Actions) { ', or press Esc to cancel it before its action' })."; return $null }
	if (Test-ReviewPaneOpen $Actions.Folder) { $Actions.Notice = $reviewPaneOpenNotice; return $null }
	$state = $Actions.State
	if (-not $state.Exists) { $Actions.Notice = "No result yet: the agents write $triageNotesName and $triageResultName when they agree."; return $null }
	if (@($state.Problems).Count) { $Actions.Notice = 'The result has a problem: click it in the line Triage, and let the agents correct it.'; return $null }
	if ($Name -eq 'Finish' -and $state.Data.outcome -cne 'done') { $Actions.Notice = 'The result asks questions: Q asks them, F finishes a result with the outcome done.'; return $null }
	if ($Name -eq 'Ask' -and $state.Data.outcome -cne 'questions') { $Actions.Notice = 'The result has no questions: F finishes the triage.'; return $null }
	# -Auto: the action starts by itself after its wait, which Esc in its pane cancels.
	$arguments = @('-Folder', $Actions.IssueFolder, '-Task', $Actions.Task, '-Action', $Name) +
		@(if ($Name -eq 'Finish' -and (Test-TriageClosesInvestigation $Actions)) { '-CloseInvestigation' }) +
		@(if ($Actions.ConfigFile) { '-ConfigFile', $Actions.ConfigFile }) + @('-Pause', '-Auto')
	[pscustomobject]@{ Kind = 'finish'; Script = 'FinishTriage.ps1'; Action = $triageButtons[$Name][1]; Arguments = $arguments }
}
