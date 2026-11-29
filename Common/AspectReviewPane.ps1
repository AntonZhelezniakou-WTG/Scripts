# The top pane of the tab of AspectReview. It shows the links of a review task, one row for each line, and divides the
# tab into this pane and two PowerShell panes below it. AspectReview starts it in the new tab, or with -Here in its own
# console, with the path of a temp JSON file, which this script deletes:
#   title           The title of the tab and of its panes.
#   tabColor        The color of the tab, such as #00FF00, for each pane.
#   lines           The rows of the pane, each with label, links, note, and warn (a note in yellow).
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
#                   worked waits for you. The lines Result and Keys show the result files of the agents and the keys of
#                   the review actions (Common\ReviewResult.ps1): a key starts FinishReview in a new tab.
#   job, task       The job number and the task key of the review, or $null: the watch of the line State writes the
#                   state of the run for rboard, which shows it on the card of the task (Common\RunState.ps1). The pane
#                   deletes the file at its normal end; a closed tab leaves it to the next pane.
# The pane divides its own tab also while you are in another tab (Invoke-OwnTabCommand in Common\TerminalTab.ps1). The
# script does not load Common\common.ps1, which takes some tenths of a second: the tab divides sooner without it. It
# loads only Common\TerminalTab.ps1, Common\PaneLinks.ps1, which shows the lines and opens a link with a click,
# Common\PaneState.ps1 with Common\RunState.ps1, and Common\ReviewResult.ps1.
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

$esc = [char]27

# ---- The review actions ----

# Opens FinishReview in a new tab with the title and the color of the review: it shows the plan, does it after Enter,
# and waits for a key at the end.
function Open-FinishTab {
	param([object]$Data, [string[]]$Arguments)
	$script = Join-Path (Split-Path -Parent $PSScriptRoot) 'FinishReview.ps1'
	$values = @($Data.pwsh, '-NoLogo', '-NoProfile', '-File', $script) + $Arguments
	$command = @('--window', '0', 'new-tab', '--title', "$(ConvertTo-PaneText $Data.title) — finish".Replace(';', '\;')) +
		@(if ("$($Data.tabColor)" -match '^#[0-9A-Fa-f]{6}$') { '--tabColor', $Data.tabColor }) +
		@('--startingDirectory', ([string]$Data.runFolder).Replace(';', '\;')) + @($values | ForEach-Object { ([string]$_).Replace(';', '\;') })
	$lock = Enter-TerminalTabLock
	try { & $Data.terminal @command } finally { Exit-TerminalTabLock $lock }
}

# Takes the keys of one read of the pane (Add-ReviewKeys), and does a key that came alone (Get-ReviewReadyKey,
# Invoke-ReviewKey): FinishReview in a new tab, or the result file in its program. Returns whether the lines changed. An
# error of a key shows in the line Result: it does not stop the pane.
function Invoke-ReviewKeys {
	param([object]$Data, [object]$Actions, [int[]]$Codes)
	$notice = $Actions.Notice
	Add-ReviewKeys $Actions $Codes
	$code = Get-ReviewReadyKey $Actions
	if ($null -eq $code) { return $Actions.Notice -ne $notice }
	try {
		$null = Update-ReviewActions $Actions -Now
		$step = Invoke-ReviewKey $Actions $code
		if ($step.Kind -eq 'finish') {
			Open-FinishTab $Data $step.Arguments
			$Actions.Notice = "FinishReview: $($step.Arguments[4]) in a new tab"
			$Actions.NoticeWarn = $false
		}
		if ($step.Kind -eq 'edit') { Start-Process -FilePath $step.Path }
	} catch {
		$Actions.Notice = "The key failed: $($_.Exception.Message)"
		$Actions.NoticeWarn = $true
	}
	$true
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
		$null = Show-Pane $lines $Text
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
$null = Show-Pane $lines
$notice = $null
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
$resultLine = @($lines | Where-Object { $_.label -eq 'Result' })[0]
$keysLine = @($lines | Where-Object { $_.label -eq 'Keys' })[0]
$actions = if ($resultLine -and $keysLine -and $data.runFolder) { New-ReviewActions $data.runFolder }
# A closed tab ends this process without finally: the next pane deletes the file of the run then (Common\RunState.ps1).
try {
while ($true) {
	if ($watch) {
		$update = try { Update-PaneWatch $watch } catch { $null }
		if ($update.Changed) {
			$stateLine.note = $watch.Text
			$stateLine.warn = $watch.Warn
			$shown = $null
		}
		# The bell of Windows Terminal: a sound, or what bellStyle of the profile tells.
		if ($update.Ring) { [Console]::Write([char]7) }
	}
	$resultsChanged = if ($actions) { try { Update-ReviewActions $actions } catch { $false } }
	if ($resultsChanged) {
		$result = Format-ReviewResultLine $actions
		$resultLine.note = $result.Text
		$resultLine.warn = $result.Warn
		$keysLine.note = Format-ReviewKeysLine $actions
		$shown = $null
	}
	$size = $Host.UI.RawUI.WindowSize
	if (-not $shown -or $size.Width -ne $shown.Width -or $size.Height -ne $shown.Height) { $shown = Show-Pane $lines $notice }
	if ($mouse) {
		# Read-PaneClicks gives one array of the codes of the keys: @() would wrap it. A key waits for a quiet time, so the
		# pane looks also without new keys.
		$codes = [int[]](Read-PaneClicks 200)
		$keysChanged = if ($actions) { try { Invoke-ReviewKeys $data $actions $codes } catch { $false } }
		if ($keysChanged) {
			$result = Format-ReviewResultLine $actions
			$resultLine.note = $result.Text
			$resultLine.warn = $result.Warn
			$keysLine.note = Format-ReviewKeysLine $actions
			$shown = $null
		}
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
