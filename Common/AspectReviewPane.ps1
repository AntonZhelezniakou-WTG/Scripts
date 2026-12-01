# The top pane of the tab of AspectReview. It shows the links of a review task, one row for each line, and divides the
# tab into this pane and two PowerShell panes below it. AspectReview starts it in the new tab, or with -Here in its own
# console, with the path of a temp JSON file, which this script deletes:
#   title           The title of the tab and of its panes.
#   tabColor        The color of the tab, such as #00FF00, for each pane.
#   lines           The rows of the pane, each with label, links, note, warn (a note in yellow), and problem: a warning
#                   after the note, short, whose full text a click shows.
#   terminal        The wt program from Get-TerminalProgram.
#   pwsh            The PowerShell program of the two sessions.
#   leftArguments   The arguments of the left session, and rightArguments of the right session. They contain no
#                   spaces and no ";". A session can start an agent.
#   startFiles      The files that the sessions with an agent wait for when they start with a prompt: the agent
#                   starts with the prompt in the file, or without a prompt when the file is empty.
#   promptRequest   $null, or the request file of AspectReviewPrompt.ps1, which this script then starts in the
#                   background to write the prompts into the start files. When it fails, a start file that it did not
#                   write stays empty.
#   here            The pane is in the tab in which AspectReview ran (-Here), and not in a new tab: it gives the tab its
#                   color.
#   runFolder       The folder of the review, or $null. Its run.json, which AspectReviewPrompt.ps1 writes, gives the
#                   sessions and the exchange files of the agents: the line with the label State then tells whether each
#                   agent works or waits for you (Common\PaneState.ps1), and the pane rings the bell when an agent that
#                   worked waits for you. The lines Result and Keys (shown as Action) show the results of the agents
#                   and the buttons of the review actions (Common\ReviewResult.ps1): a click or a key starts
#                   FinishReview in a pane of this tab under this pane (Open-FinishPane), or else in a new tab. With
#                   mode questions, the line Answers and the buttons of FinishAnswers (Common\AnswerResult.ps1) take
#                   their place.
#   mode            review, or questions for the answers to a Question task (AspectReview -Questions).
#   job, task       The job number and the task key of the review, or $null: the watch of the line State writes the
#                   state of the run for rboard, which shows it on the card of the task (Common\RunState.ps1). The pane
#                   deletes the file at its normal end; a closed tab leaves it to the next pane.
# The pane divides its own tab also while you are in another tab (Invoke-OwnTabCommand in Common\TerminalTab.ps1). The
# script does not load Common\common.ps1, which takes some tenths of a second: the tab divides sooner without it. It
# loads only Common\TerminalTab.ps1, Common\PaneLinks.ps1, which shows the lines and opens a link with a click,
# Common\PaneState.ps1 with Common\RunState.ps1, and Common\AnswerResult.ps1 with Common\ReviewResult.ps1.
param(
	[Parameter(Mandatory)]
	[string]$DataFile
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
. (Join-Path $PSScriptRoot 'TerminalTab.ps1')
. (Join-Path $PSScriptRoot 'PaneLinks.ps1')
. (Join-Path $PSScriptRoot 'PaneState.ps1')
. (Join-Path $PSScriptRoot 'ReviewResult.ps1')
. (Join-Path $PSScriptRoot 'AnswerResult.ps1')

$esc = [char]27

# ---- The actions: of a review (Common\ReviewResult.ps1), or of the answers to questions (Common\AnswerResult.ps1) ----

function Update-PaneActions {
	param([object]$Actions, [switch]$Now)
	if ($Actions.Kind -eq 'answers') { Update-AnswerActions $Actions -Now:$Now } else { Update-ReviewActions $Actions -Now:$Now }
}

function Get-PaneResultParts {
	param([object]$Actions)
	if ($Actions.Kind -eq 'answers') { Get-AnswerResultParts $Actions } else { Get-ReviewResultParts $Actions }
}

function Get-PaneActionParts {
	param([object]$Actions, [int]$Width)
	if ($Actions.Kind -eq 'answers') { Get-AnswerActionParts $Actions $Width } else { Get-ReviewActionParts $Actions $Width }
}

function Invoke-PaneAction {
	param([object]$Actions, [string]$Name)
	if ($Actions.Kind -eq 'answers') { Invoke-AnswerAction $Actions $Name } else { Invoke-ReviewAction $Actions $Name }
}

# The action of a key of the table of the actions, or $null for another key.
function Invoke-PaneKey {
	param([object]$Actions, [int]$Code)
	$table = if ($Actions.KeyCodes) { $Actions.KeyCodes } else { $reviewKeyCodes }
	$name = $table[$Code]
	if ($name) { Invoke-PaneAction $Actions $name }
}

# ---- The steps of the actions ----

# The command line of a finish script, FinishReview.ps1 or FinishAnswers.ps1, with the arguments of an action, each value
# with an escaped ';' for wt.
function Get-FinishCommand {
	param([object]$Data, [string]$Script, [string[]]$Arguments)
	$path = Join-Path (Split-Path -Parent $PSScriptRoot) $Script
	@(@($Data.pwsh, '-NoLogo', '-NoProfile', '-File', $path) + $Arguments | ForEach-Object { ([string]$_).Replace(';', '\;') })
}

# Opens a finish script (FinishReview or FinishAnswers) in a pane of this tab, right under this pane: wt goes from this
# pane to the pane below it in the left column (the pane of Codex), divides it, and gives the lower 40% to the script,
# which then swaps with the upper part. Thus the script has 60% of the column, under the lines of the review. It shows
# the plan, does it by itself after 5 seconds (-Auto: Esc there or here cancels it), and then stays open with its result
# until a key (-Pause): you see which review is finished. Meanwhile its Finish.pane.lock grays the buttons of this pane
# (Test-ReviewPaneOpen). The pane takes a profile of PowerShell that closes a pane after its end
# (Get-TerminalClosingProfile), with the colors of the default profile: a pane of a profile with closeOnExit never would
# stay after the key. Throws without such a profile, or when wt fails.
function Open-FinishPane {
	param([object]$Data, [string]$Script, [string[]]$Arguments)
	# Windows Terminal skips a division of a pane that is too small, and wt does not tell it: swap-pane would then swap
	# the pane of Codex with this pane.
	if ($script:notice) { throw 'the tab has no panes of the agents' }
	if ($script:tabRows -and $script:tabRows - $script:paneRows -lt $finishPaneMinimumRows) { throw "the tab has less than $finishPaneMinimumRows rows under this pane" }
	$title = ConvertTo-PaneText $Data.title
	$closing = Get-TerminalClosingProfile
	if (-not $closing) { throw 'Windows Terminal has no profile of PowerShell that closes its pane after its end: give one closeOnExit graceful in the settings of Windows Terminal' }
	$options = @('-p', $closing.Guid) + @(if ($closing.ColorScheme) { '--colorScheme', $closing.ColorScheme.Replace(';', '\;') }) +
		@('--title', "$title — finish".Replace(';', '\;'), '--suppressApplicationTitle') +
		@(if ("$($Data.tabColor)" -match '^#[0-9A-Fa-f]{6}$') { '--tabColor', $Data.tabColor }) +
		@('--startingDirectory', ([string]$Data.runFolder).Replace(';', '\;'))
	$commands = @('move-focus', 'down', ';', 'move-focus', 'left', ';', 'split-pane', '-H', '-s', '0.4') + $options + (Get-FinishCommand $Data $Script $Arguments) + @(';', 'swap-pane', 'up')
	$result = Invoke-OwnTabCommand -Terminal $Data.terminal -Title $title -Arguments $commands -Name ([IO.Path]::GetFileNameWithoutExtension($Script)) -Waiting {
		param($Text)
		$script:actions.Notice = $Text
		$script:actions.NoticeWarn = $false
		$null = Show-Pane (Get-PaneView) $script:notice
	}
	if ($result.Code) { throw "$(Split-Path $Data.terminal -Leaf) ended with exit code $($result.Code): $($result.Output -join ' ')" }
}

# Opens a finish script in a new tab with the title and the color of the review, when wt cannot divide this tab: it
# shows the plan, does it by itself after 5 seconds (-Auto: Esc there or here cancels it), and waits for a key at the
# end. A profile that closes a tab after its end comes first (Get-TerminalClosingProfile); else the tab stays after the
# end of the script.
function Open-FinishTab {
	param([object]$Data, [string]$Script, [string[]]$Arguments)
	$closing = Get-TerminalClosingProfile
	$command = @('--window', '0', 'new-tab') + @(if ($closing) { '-p', $closing.Guid; if ($closing.ColorScheme) { '--colorScheme', $closing.ColorScheme.Replace(';', '\;') } }) +
		@('--title', "$(ConvertTo-PaneText $Data.title) — finish".Replace(';', '\;')) +
		@(if ("$($Data.tabColor)" -match '^#[0-9A-Fa-f]{6}$') { '--tabColor', $Data.tabColor }) +
		@('--startingDirectory', ([string]$Data.runFolder).Replace(';', '\;')) + (Get-FinishCommand $Data $Script $Arguments)
	$lock = Enter-TerminalTabLock
	try { & $Data.terminal @command } finally { Exit-TerminalTabLock $lock }
}

# The seconds after the start of FinishReview in a pane after which the pane checks that it runs: wt exits with 0 also
# when Windows Terminal does not divide the tab, such as a pane too small for it.
$finishStartCheckSeconds = 12
# The rows of the tab under this pane that a pane of FinishReview needs: the pane of Codex gives it 60% of them.
$finishPaneMinimumRows = 14

# Does the step of an action (Invoke-PaneAction): its finish script, FinishReview or FinishAnswers (Script of the step),
# in a pane under this pane, or else in a new tab; or the result file in its program. After a pane that did not start
# (Test-FinishStart), the later actions of this pane open the script in a new tab. While the pane of the last action is
# open with its result, no action comes here (Test-ReviewPaneOpen in Invoke-ReviewAction and Invoke-AnswerAction).
function Start-ReviewStep {
	param([object]$Data, [object]$Actions, [object]$Step)
	if ($Step.Kind -eq 'edit') { Start-Process -FilePath $Step.Path; return }
	if ($Step.Kind -ne 'finish') { return }
	$finishScript = if ($Step.Script) { [string]$Step.Script } else { 'FinishReview.ps1' }
	$name = [IO.Path]::GetFileNameWithoutExtension($finishScript)
	$script:finishName = $name
	$action = if ($Step.Action) { [string]$Step.Action } else { $Step.Arguments[4] }
	# An action that starts by itself (-Auto) gets a token: Esc of this pane writes it into Finish.cancel to stop it.
	$arguments = @($Step.Arguments)
	$Actions.CancelToken = $null
	$Actions.LastStart = $null
	$Actions.LastToken = $null
	if ($arguments -contains '-Auto') {
		$Actions.CancelToken = [guid]::NewGuid().ToString('N')
		$arguments += '-CancelToken', $Actions.CancelToken
	}
	# Another action waits until FinishReview holds its lock (Test-ReviewActionsBusy).
	$Actions.StartedAt = [Diagnostics.Stopwatch]::StartNew()
	$Actions.SeenRunning = $false
	$Actions.SeenPane = $false
	$script:finishBefore = "$($Actions.Finished.at)"
	$script:finishCheck = $false
	try {
		if ($script:finishPaneFailed) {
			Open-FinishTab $Data $finishScript $arguments
			$Actions.Notice = "$($name): $action in a new tab: it starts 5 s after its plan, Esc cancels"
			$Actions.NoticeWarn = $false
			return
		}
		$Actions.Notice = "$($name): $action opens under this pane"
		$Actions.NoticeWarn = $false
		$null = Show-Pane (Get-PaneView) $script:notice
		try {
			Open-FinishPane $Data $finishScript $arguments
			$Actions.Notice = "$($name): $action in the pane below: it starts 5 s after its plan, Esc cancels"
			$script:finishCheck = $true
		} catch {
			$problem = $_.Exception.Message
			Open-FinishTab $Data $finishScript $arguments
			$Actions.Notice = "$($name): $action in a new tab: it starts 5 s after its plan, Esc cancels (the pane did not open: $problem)"
			$Actions.NoticeWarn = $true
		}
		$Actions.StartedAt.Restart()
	} catch {
		# Nothing started: the buttons do not wait, and there is nothing to cancel.
		$Actions.StartedAt = $null
		$Actions.CancelToken = $null
		throw
	}
}

# Checks that FinishReview started in a pane: it held its lock or the lock of its pane (Finish.pane.lock, from its start),
# or it wrote Finish.json. Without any of them $finishStartCheckSeconds after the start, the pane tells it, and the later
# actions open FinishReview in a new tab. Returns whether the lines changed.
function Test-FinishStart {
	param([object]$Data, [object]$Actions)
	if (-not $script:finishCheck -or -not $Actions.StartedAt) { return $false }
	# A state of the start (Finish.start, such as a quick cancel) shows that the script ran too.
	if ($Actions.SeenRunning -or $Actions.SeenPane -or $Actions.LastStart -or "$($Actions.Finished.at)" -ne $script:finishBefore) { $script:finishCheck = $false; return $false }
	if ($Actions.StartedAt.Elapsed.TotalSeconds -lt $finishStartCheckSeconds) { return $false }
	$script:finishCheck = $false
	$script:finishPaneFailed = $true
	# Nothing runs: nothing to cancel.
	$Actions.CancelToken = $null
	$Actions.Notice = "$(if ($script:finishName) { $script:finishName } else { 'FinishReview' }) did not start in a pane under this pane: Windows Terminal did not divide the tab. Start the action again: the actions of this tab open in a new tab now."
	$Actions.NoticeWarn = $true
	$true
}

# Takes the keys of one read of the pane (Add-ReviewKeys), and does a key that came alone (Get-ReviewReadyKey,
# Invoke-PaneKey). Returns whether the lines changed. An error of a key shows in the line Result: it does not stop the
# pane.
function Invoke-ReviewKeys {
	param([object]$Data, [object]$Actions, [int[]]$Codes)
	# Not $notice, the name of the notice of the division of the tab in the script.
	$before = $Actions.Notice
	# Esc cancels the action that this pane started at once, also pressed again and again: a wrong click is noticed
	# at once, and the rule of a key alone would drop such presses.
	# After the end of that time, Esc tells why a cancel comes too late. Esc is no key of the tables: else it does nothing.
	if (@($Codes | Where-Object { $_ -eq 0x1B }).Count -and ($Actions.CancelToken -or $Actions.LastStart)) {
		$hadToken = [bool]$Actions.CancelToken
		$null = Update-PaneActions $Actions -Now
		# When this refresh read the end of the start, its notice tells it: such as canceled, after an Esc of before.
		if (-not ($hadToken -and -not $Actions.CancelToken)) { $null = Invoke-PaneAction $Actions 'Cancel' }
		$Actions.Pending = $null
		return $true
	}
	Add-ReviewKeys $Actions $Codes
	$code = Get-ReviewReadyKey $Actions
	if ($null -eq $code) { return $Actions.Notice -ne $before }
	try {
		$null = Update-PaneActions $Actions -Now
		Start-ReviewStep $Data $Actions (Invoke-PaneKey $Actions $code)
	} catch {
		$Actions.Notice = "The key failed: $($_.Exception.Message)"
		$Actions.NoticeWarn = $true
	}
	$true
}

# Does the action of a click on a button or a box: a click is no typing, so it acts at once.
function Invoke-ReviewClick {
	param([object]$Data, [object]$Actions, [string]$Name)
	try {
		$null = Update-PaneActions $Actions -Now
		Start-ReviewStep $Data $Actions (Invoke-PaneAction $Actions $Name)
	} catch {
		$Actions.Notice = "The click failed: $($_.Exception.Message)"
		$Actions.NoticeWarn = $true
	}
}

# ---- The view ----

# The lines of the pane: each line of the data with parts (Common\PaneLinks.ps1). The links get short captions, a long
# warning shows short with its text on a click, and the lines State, Result, and Keys (shown as Action) come from the
# watch of the agents and the review actions. With a detail, the pane shows its text instead, and the buttons Copy and
# Close. The variables of the script take $script:, because PowerShell reads the variables of the callers first, such
# as $watch of Invoke-OwnTabCommand.
function Get-PaneView {
	$size = $Host.UI.RawUI.WindowSize
	$lines = $script:lines
	$watch = $script:watch
	$actions = $script:actions
	$data = $script:data
	if ($script:detail) {
		# The rows of the window: a pane lower than its lines would cut the row of Copy and Close.
		$rows = [Math]::Max(1, [Math]::Min($script:paneRows, $size.Height))
		$text = @(Split-PaneText $script:detail ($size.Width - 3) ([Math]::Max(1, $rows - 1)))
		$view = @(foreach ($row in $text) { [ordered]@{ label = ''; parts = @(@{ Text = $row }) } })
		$view += [ordered]@{ label = ''; parts = @(
			@{ Text = ' Copy '; Style = '97;48;5;239'; Plain = '[Copy]'; Action = 'DetailCopy' }
			@{ Text = ' ' }
			@{ Text = ' Close '; Style = '1;38;5;16;46'; Plain = '[Close]'; Action = 'DetailClose' }
			@{ Text = '   A key closes it too.'; Style = '90' }
		) }
		return $view
	}
	$labels = @($lines | ForEach-Object { if ($_.label -eq 'Keys') { 'Action' } else { ConvertTo-PaneText $_.label } })
	$labelWidth = 2 + [int]($labels | ForEach-Object { $_.Length } | Measure-Object -Maximum).Maximum
	foreach ($line in $lines) {
		$parts = switch ($line.label) {
			'State' { if ($watch) { Get-PaneStateParts $watch } }
			{ $_ -in 'Result', 'Answers' } { if ($actions) { Get-PaneResultParts $actions } }
			'Keys' { if ($actions) { Get-PaneActionParts $actions ($size.Width - 1 - $labelWidth) } }
		}
		if ($null -eq $parts) {
			$parts = @(ConvertTo-PaneParts $line -Caption -Limit 70)
			# The link of the task with the job, such as "WI01147131 task".
			foreach ($part in $parts) { if ("$($part.Url)" -match '/ProcessTaskForJob/' -and $data.job) { $part.Text = "$($data.job) task" } }
		}
		[ordered]@{ label = $(if ($line.label -eq 'Keys') { 'Action' } else { $line.label }); parts = @($parts) }
	}
}

# ---- Color ----

# The color of the tab while this pane is active: entry 264 of the color table (as in board and Impl), for a tab that wt
# opened without a color; a color of wt comes first.
function Set-PaneColor {
	param([string]$Color)
	if ($Color -match '^#([0-9A-Fa-f]{2})([0-9A-Fa-f]{2})([0-9A-Fa-f]{2})$') {
		[Console]::Write("$esc]4;264;rgb:$($Matches[1])/$($Matches[2])/$($Matches[3])$esc\".ToLowerInvariant())
	}
}

# ---- Panes ----

# The part of the tab for a pane of the given rows, as wt reads it.
function Get-PaneShare {
	param([double]$Rows, [int]$TabRows)
	[Math]::Min(0.5, [Math]::Max(0.02, $Rows / [Math]::Max(1, $TabRows)))
}

function Format-PaneShare {
	param([double]$Share)
	$Share.ToString('0.####', [cultureinfo]::InvariantCulture)
}

# Writes an empty start file for each session that still waits for one: its agent starts without a prompt.
function Write-EmptyStartFiles {
	param([object]$Data)
	foreach ($file in @($Data.startFiles)) {
		if (-not (Test-Path -LiteralPath $file)) { [System.IO.File]::WriteAllText($file, '') }
	}
}

# Lets the agents start once (see startFiles): AspectReviewPrompt.ps1 writes their prompts, or the start files stay empty.
function Start-Agents {
	param([object]$Data)
	if ($script:agentsStarted) { return }
	$script:agentsStarted = $true
	if ($Data.promptRequest) {
		try {
			$builder = Join-Path $PSScriptRoot 'AspectReviewPrompt.ps1'
			$script:promptBuilder = Start-Process $Data.pwsh -ArgumentList '-NoProfile', '-NonInteractive', '-File', "`"$builder`"", '-RequestFile', "`"$($Data.promptRequest)`"" -WindowStyle Hidden -PassThru
			# Without the handle, the process object can lose the exit code when the process ends.
			$null = $script:promptBuilder.Handle
			return
		} catch {
			Remove-Item -LiteralPath $Data.promptRequest -ErrorAction SilentlyContinue
		}
	}
	Write-EmptyStartFiles $Data
	$script:startFilesAt = [System.Diagnostics.Stopwatch]::StartNew()
}

# Divides the tab into this pane at the top, one row for each line, and two PowerShell panes below it.
function Split-Tab {
	param([object]$Data)
	$tabRows = $Host.UI.RawUI.WindowSize.Height
	# For Open-FinishPane: the rows of the tab before the division.
	$script:tabRows = $tabRows
	# The padding of the panes and the border between them take about one row. With 1.35 rows more, the border is near
	# the middle of a row. Thus the estimate gives the rows for a padding of 0.35 to 1.35 rows.
	$share = Get-PaneShare ($paneRows + 1.35) $tabRows
	$leftArguments = @($Data.leftArguments)
	$rightArguments = @($Data.rightArguments)
	# The prompt does not wait for the division: a pane that starts later finds its start file.
	Start-Agents $Data
	$shell = $Data.pwsh.Replace(';', '\;')
	# The tab shows the title and the color of its active pane. The agents set titles of their own, which the panes ignore.
	$title = ConvertTo-PaneText $Data.title
	$paneOptions = @(if ($title) { '--title', $title.Replace(';', '\;'), '--suppressApplicationTitle' })
	if ("$($Data.tabColor)" -match '^#[0-9A-Fa-f]{6}$') { $paneOptions += '--tabColor', $Data.tabColor }
	# The division of this pane gives the left pane below it, and the division of that pane gives the right pane. Then
	# the focus goes to the left pane.
	$arguments = @('split-pane', '-H', '-s', (Format-PaneShare (1 - $share))) + $paneOptions + @($shell) + $leftArguments +
		@(';', 'split-pane', '-V', '-s', '0.5') + $paneOptions + @($shell) + $rightArguments + @(';', 'move-focus', 'left')
	$result = Invoke-OwnTabCommand -Terminal $Data.terminal -Title $title -Arguments $arguments -Name 'AspectReview' -Waiting {
		param($Text)
		$null = Show-Pane (Get-PaneView) $Text
	}
	if ($result.Code) { throw "$(Split-Path $Data.terminal -Leaf) ended with exit code $($result.Code): $($result.Output -join ' ')" }
}

# ---- Main ----

$data = [System.IO.File]::ReadAllText($DataFile) | ConvertFrom-Json
Remove-Item -LiteralPath $DataFile -ErrorAction SilentlyContinue
$lines = @($data.lines)
# The rows of this pane: one row for each line.
$paneRows = $lines.Count
$Host.UI.RawUI.WindowTitle = ConvertTo-PaneText $data.title
# The pane only shows the links: a key, also Ctrl+C, does nothing.
[Console]::TreatControlCAsInput = $true
if ($data.here) { Set-PaneColor $data.tabColor }
$notice = $null
# The text of a detail that you clicked, such as a long warning, which the pane shows instead of its lines.
$detail = $null
# The check of the start of FinishReview in a pane (Test-FinishStart), and whether a pane did not start: then the next
# action opens FinishReview in a new tab.
$finishCheck = $false
$finishBefore = $null
$finishPaneFailed = $false
$null = Show-Pane (Get-PaneView)
try {
	$null = Split-Tab $data
} catch {
	$notice = "The tab was not divided: $($_.Exception.Message)"
	# A pane can wait for its start file.
	try { Start-Agents $data } catch { }
}
# The panes wait for their start files from the division on.
if ($startFilesAt) { $startFilesAt.Restart() }
# After the division: the C# code of the mouse takes some tenths of a second.
$mouse = Enable-PaneMouse
# The keys of before, such as of a text in the tab of -Here, are not keys of this pane.
if ($mouse) { $null = [PaneLinkInput]::ReadClicks(0); $null = [PaneLinkInput]::TakeKeys() }
$shown = $null
$stateLine = @($lines | Where-Object { $_.label -eq 'State' })[0]
$watch = if ($stateLine -and $data.runFolder) { New-PaneWatch -RunFolder $data.runFolder -Command 'AspectReview' -Job $data.job -Task $data.task -Title (ConvertTo-PaneText $data.title) -Folder $data.runFolder }
$resultLine = @($lines | Where-Object { $_.label -in 'Result', 'Answers' })[0]
$keysLine = @($lines | Where-Object { $_.label -eq 'Keys' })[0]
$actions = if ($resultLine -and $keysLine -and $data.runFolder) { if ($data.mode -eq 'questions') { New-AnswerActions $data.runFolder } else { New-ReviewActions $data.runFolder } }
# A closed tab ends this process without finally: the next pane deletes the file of the run then (Common\RunState.ps1).
try {
while ($true) {
	if ($watch) {
		$update = try { Update-PaneWatch $watch } catch { $null }
		if ($update.Changed) { $shown = $null }
		# The bell of Windows Terminal: a sound, or what bellStyle of the profile tells.
		if ($update.Ring) { [Console]::Write([char]7) }
	}
	# A try in an expression needs $( ): in ( ), PowerShell would take it for a command.
	if ($actions -and $(try { Update-PaneActions $actions } catch { $false })) { $shown = $null }
	if ($actions -and $(try { Test-FinishStart $data $actions } catch { $false })) { $shown = $null }
	$size = $Host.UI.RawUI.WindowSize
	if (-not $shown -or $size.Width -ne $shown.Width -or $size.Height -ne $shown.Height) { $shown = Show-Pane (Get-PaneView) $notice }
	if ($mouse) {
		# A key waits for a quiet time, so the pane looks also without new keys.
		$paneInput = Read-PaneInput 200
		# Shift, such as for a selection of the text, Ctrl, Alt, and the Windows keys alone are no keys of the pane.
		$keys = @($paneInput.Keys | Where-Object { ($_ -band 0xFFFF) -notin $reviewModifierCodes })
		if ($detail -and ($keys.Count -or @($paneInput.Clicks | Where-Object { $_.Action -eq 'DetailClose' }).Count)) {
			# A key or Close ends the detail; the key does nothing else, nor does a key of before it, but Esc also cancels the
			# action that starts (Invoke-ReviewKeys).
			$detail = $null
			if ($actions) { $actions.Pending = $null }
			if ($actions -and @($keys | Where-Object { $_ -eq 0x1B }).Count) { $null = $(try { Invoke-ReviewKeys $data $actions @(0x1B) } catch { $false }) }
			$shown = $null
			continue
		}
		foreach ($click in @($paneInput.Clicks)) {
			if ($click.Action -eq 'DetailCopy') {
				try { Set-Clipboard -Value $detail } catch { }
			} elseif ($click.Detail) {
				$detail = [string]$click.Detail
				# A key that waits for its quiet time does not act after the detail.
				if ($actions) { $actions.Pending = $null }
			} elseif ($click.Action -and $actions -and -not $detail) {
				# A key that waits for its quiet time does not act after the click.
				$actions.Pending = $null
				Invoke-ReviewClick $data $actions $click.Action
			}
			$shown = $null
		}
		if (-not $detail -and $actions -and $(try { Invoke-ReviewKeys $data $actions $paneInput.Keys } catch { $false })) { $shown = $null }
	} else {
		while ([Console]::KeyAvailable) { $null = [Console]::ReadKey($true) }
	}
	# AspectReviewPrompt.ps1 writes all start files and ends with 0. After a failure, a missing start file stays empty: its
	# agent starts without a prompt. After a success, a missing file has been read already.
	if ($promptBuilder -and $promptBuilder.HasExited) {
		if ($promptBuilder.ExitCode -ne 0) { try { Write-EmptyStartFiles $data } catch { } }
		$promptBuilder = $null
		$startFilesAt = [System.Diagnostics.Stopwatch]::StartNew()
	}
	# A session deletes its start file when it reads it; a file stays when its pane is missing. A pane waits for its file
	# 15 minutes at most, the Codex pane after CodexSession.ps1, which can take a minute.
	if ($startFilesAt -and $startFilesAt.Elapsed.TotalMinutes -ge 17) {
		# With the file of the Codex session, which AspectReviewPrompt.ps1 writes next to the start file.
		foreach ($file in @($data.startFiles)) { Remove-Item -LiteralPath $file, "$file.session" -ErrorAction SilentlyContinue }
		if ($data.promptRequest) { Remove-Item -LiteralPath $data.promptRequest -ErrorAction SilentlyContinue }
		$startFilesAt = $null
	}
	# With the mouse, ReadClicks waits for input instead.
	if (-not $mouse) { Start-Sleep -Milliseconds 200 }
}
} finally {
	# rboard: the run of this pane ends.
	if ($watch) { Remove-RunState $watch }
}
