# The actions of the top pane of Issue -Task, the work on a triage task (TRI): the lines Triage and Action of
# Common\TriageResult.ps1 under the lines of Issue, with the buttons of FinishTriage. Wait-AgentPaneLinks
# (Common\AgentWork.ps1) shows them and gives them the input of the pane. A key that comes alone or a click starts
# FinishTriage in a pane under the top pane (Open-TerminalFinishPane of Common\TerminalTab.ps1), or else in a new tab,
# as the top pane of AspectReview starts FinishReview (Common\AspectReviewPane.ps1); Esc cancels it during its wait. A
# click on a problem shows its text instead of the lines, until a key or Close. Issue loads this file.

. (Join-Path $PSScriptRoot 'TriageResult.ps1')

# The seconds after the start of FinishTriage in a pane after which the pane checks that it runs: wt exits with 0 also
# when Windows Terminal does not divide the tab, such as a pane too small for it.
$triageFinishCheckSeconds = 12
# The rows of the tab under the top pane that a pane of FinishTriage needs: the pane of Codex gives it 60% of them.
$triagePaneMinimumRows = 14

# The actions of the top pane of a triage (New-TriageActions) with what the pane needs to start FinishTriage: Terminal
# (the wt program), Title and TabColor of the tab, TabRows (the rows of the tab before its division, or 0) and PaneRows
# (the rows of the top pane), and the script blocks of Wait-AgentPaneLinks.
function New-TriagePane {
	param([string]$Folder, [string]$Task, [string]$ConfigFile, [string]$Terminal, [string]$Title, [string]$TabColor, [int]$TabRows, [int]$PaneRows)
	$pane = New-TriageActions $Folder $Task $ConfigFile
	$pane | Add-Member -NotePropertyMembers ([ordered]@{
		Terminal = $Terminal; Title = $Title; TabColor = $TabColor; TabRows = $TabRows; PaneRows = $PaneRows
		# A pane that did not start (Test-TriageFinishStart): the later actions open FinishTriage in a new tab.
		PaneFailed = $false; FinishCheck = $false; FinishBefore = $null; View = $null
		Refresh = { param($Pane) Update-TriagePane $Pane }
		Lines = { param($Pane, $Width) Get-TriagePaneLines $Pane $Width }
		Input = { param($Pane, $PaneInput) Invoke-TriagePaneInput $Pane $PaneInput }
	})
	$pane
}

# Reads the result and the state of FinishTriage again, and checks the start of FinishTriage in a pane. Returns whether
# the lines changed.
function Update-TriagePane {
	param([object]$Pane)
	$changed = Update-TriageActions $Pane
	if (Test-TriageFinishStart $Pane) { $changed = $true }
	$changed
}

# The lines of the actions: Triage (the result and the last action) and Action (the buttons), for Width columns.
function Get-TriagePaneLines {
	param([object]$Pane, [int]$Width)
	[ordered]@{ label = 'Triage'; parts = @(Get-TriageResultParts $Pane) }
	[ordered]@{ label = 'Action'; parts = @(Get-TriageActionParts $Pane $Width) }
}

# The keys and the clicks of one read of the pane: a key or Close ends the text of a detail (Esc there also cancels the
# action that starts), Copy copies it, a click on a detail shows it, and a click on a button or the box does its action.
# A key does its action when it came alone (Invoke-TriageKeys). Returns whether the lines changed.
function Invoke-TriagePaneInput {
	param([object]$Pane, [object]$PaneInput)
	$view = $Pane.View
	$keys = @($PaneInput.Keys | Where-Object { ($_ -band 0xFFFF) -notin $reviewModifierCodes })
	if ($view.Detail -and ($keys.Count -or @($PaneInput.Clicks | Where-Object { $_.Action -eq 'DetailClose' }).Count)) {
		$view.Detail = $null
		# The key does nothing else, nor does a key of before it.
		$Pane.Pending = $null
		if (@($keys | Where-Object { $_ -eq 0x1B }).Count) { $null = $(try { Invoke-TriageKeys $Pane @(0x1B) } catch { $false }) }
		return $true
	}
	$changed = $false
	foreach ($click in @($PaneInput.Clicks)) {
		if ($click.Action -eq 'DetailCopy') {
			try { Set-UserClipboard $view.Detail } catch { }
		} elseif ($click.Detail) {
			if ($view) { $view.Detail = [string]$click.Detail }
			# A key that waits for its quiet time does not act after the click.
			$Pane.Pending = $null
		} elseif ($click.Action -and -not $view.Detail) {
			$Pane.Pending = $null
			Invoke-TriageClick $Pane $click.Action
		}
		$changed = $true
	}
	if (-not $view.Detail -and $(try { Invoke-TriageKeys $Pane $PaneInput.Keys } catch { $false })) { $changed = $true }
	$changed
}

# Takes the keys of one read of the pane (Add-ReviewKeys), and does a key that came alone (Get-ReviewReadyKey). Esc
# cancels the action that this pane started at once, as in Invoke-ReviewKeys of the pane of AspectReview. Returns
# whether the lines changed. An error of a key shows in the line Triage: it does not stop the pane.
function Invoke-TriageKeys {
	param([object]$Pane, [int[]]$Codes)
	$before = $Pane.Notice
	if (@($Codes | Where-Object { $_ -eq 0x1B }).Count -and ($Pane.CancelToken -or $Pane.LastStart)) {
		$hadToken = [bool]$Pane.CancelToken
		$null = Update-TriageActions $Pane -Now
		# When this refresh read the end of the start, its notice tells it: such as canceled, after an Esc of before.
		if (-not ($hadToken -and -not $Pane.CancelToken)) { $null = Invoke-TriageAction $Pane 'Cancel' }
		$Pane.Pending = $null
		return $true
	}
	Add-ReviewKeys $Pane $Codes
	$code = Get-ReviewReadyKey $Pane
	if ($null -eq $code) { return $Pane.Notice -ne $before }
	try {
		$null = Update-TriageActions $Pane -Now
		$name = $triageKeyCodes[$code]
		if ($name) { Start-TriageStep $Pane (Invoke-TriageAction $Pane $name) }
	} catch {
		$Pane.Notice = "The key failed: $($_.Exception.Message)"
		$Pane.NoticeWarn = $true
	}
	$true
}

# Does the action of a click on a button or the box: a click is no typing, so it acts at once.
function Invoke-TriageClick {
	param([object]$Pane, [string]$Name)
	try {
		$null = Update-TriageActions $Pane -Now
		Start-TriageStep $Pane (Invoke-TriageAction $Pane $Name)
	} catch {
		$Pane.Notice = "The click failed: $($_.Exception.Message)"
		$Pane.NoticeWarn = $true
	}
}

# The command line of a finish script of the scripts folder with the arguments of an action, each value with an escaped
# ';' for wt.
function Get-TriageFinishCommand {
	param([string]$Script, [string[]]$Arguments, [string]$Directory)
	$path = Join-Path (Split-Path -Parent $PSScriptRoot) $Script
	@(@(Get-PaneShell -Directory $Directory) + @('-NoLogo', '-NoProfile', '-File', $path) + $Arguments | ForEach-Object { ([string]$_).Replace(';', '\;') })
}

# Does the step of an action (Invoke-TriageAction): FinishTriage in a pane under the top pane, or else in a new tab; or
# the file in its program. After a pane that did not start (Test-TriageFinishStart), the later actions open FinishTriage
# in a new tab. An action that starts by itself (-Auto) gets a token: Esc of the top pane writes it into Finish.cancel.
function Start-TriageStep {
	param([object]$Pane, [object]$Step)
	if (-not $Step) { return }
	if ($Step.Kind -eq 'edit') { Open-UserItem $Step.Path; return }
	if ($Step.Kind -ne 'finish') { return }
	$name = [IO.Path]::GetFileNameWithoutExtension([string]$Step.Script)
	$arguments = @($Step.Arguments)
	$Pane.CancelToken = $null
	$Pane.LastStart = $null
	$Pane.LastToken = $null
	if ($arguments -contains '-Auto') {
		$Pane.CancelToken = [guid]::NewGuid().ToString('N')
		$arguments += '-CancelToken', $Pane.CancelToken
	}
	# Another action waits until FinishTriage holds its lock (Test-ReviewActionsBusy).
	$Pane.StartedAt = [Diagnostics.Stopwatch]::StartNew()
	$Pane.SeenRunning = $false
	$Pane.SeenPane = $false
	$Pane.FinishBefore = "$($Pane.Finished.at)"
	$Pane.FinishCheck = $false
	$command = Get-TriageFinishCommand $Step.Script $arguments $Pane.IssueFolder
	try {
		if ($Pane.PaneFailed) {
			Open-TerminalFinishTab -Terminal $Pane.Terminal -Title $Pane.Title -TabColor $Pane.TabColor -Directory $Pane.IssueFolder -Command $command
			$Pane.Notice = "$($name): $($Step.Action) in a new tab: it starts 5 s after its plan, Esc cancels"
			$Pane.NoticeWarn = $false
			return
		}
		$Pane.Notice = "$($name): $($Step.Action) opens under this pane"
		$Pane.NoticeWarn = $false
		if ($Pane.View) { $null = Show-AgentPaneView $Pane.View }
		try {
			# Windows Terminal skips a division of a pane that is too small, and wt does not tell it: swap-pane would then
			# swap the pane of Codex with the top pane.
			if ($Pane.TabRows -and $Pane.TabRows - $Pane.PaneRows -lt $triagePaneMinimumRows) { throw "the tab has less than $triagePaneMinimumRows rows under this pane" }
			# The wait of wt calls the script block from Invoke-OwnTabCommand: a name of its own finds the pane there.
			$triagePane = $Pane
			Open-TerminalFinishPane -Terminal $Pane.Terminal -Title $Pane.Title -TabColor $Pane.TabColor -Directory $Pane.IssueFolder -Command $command -Name $name -Waiting {
				param($Text)
				$triagePane.Notice = $Text
				$triagePane.NoticeWarn = $false
				if ($triagePane.View) { $null = Show-AgentPaneView $triagePane.View }
			}
			$Pane.Notice = "$($name): $($Step.Action) in the pane below: it starts 5 s after its plan, Esc cancels"
			$Pane.FinishCheck = $true
		} catch {
			$problem = $_.Exception.Message
			Open-TerminalFinishTab -Terminal $Pane.Terminal -Title $Pane.Title -TabColor $Pane.TabColor -Directory $Pane.IssueFolder -Command $command
			$Pane.Notice = "$($name): $($Step.Action) in a new tab: it starts 5 s after its plan, Esc cancels (the pane did not open: $problem)"
			$Pane.NoticeWarn = $true
		}
		$Pane.StartedAt.Restart()
	} catch {
		# Nothing started: the buttons do not wait, and there is nothing to cancel.
		$Pane.StartedAt = $null
		$Pane.CancelToken = $null
		throw
	}
}

# Checks that FinishTriage started in a pane: it held its lock or the lock of its pane, wrote the state of its start, or
# wrote Finish.json. Without any of them $triageFinishCheckSeconds after the start, the pane tells it, and the later
# actions open FinishTriage in a new tab. Returns whether the lines changed.
function Test-TriageFinishStart {
	param([object]$Pane)
	if (-not $Pane.FinishCheck -or -not $Pane.StartedAt) { return $false }
	if ($Pane.SeenRunning -or $Pane.SeenPane -or $Pane.LastStart -or "$($Pane.Finished.at)" -ne $Pane.FinishBefore) { $Pane.FinishCheck = $false; return $false }
	if ($Pane.StartedAt.Elapsed.TotalSeconds -lt $triageFinishCheckSeconds) { return $false }
	$Pane.FinishCheck = $false
	$Pane.PaneFailed = $true
	# Nothing runs: nothing to cancel.
	$Pane.CancelToken = $null
	$Pane.Notice = 'FinishTriage did not start in a pane under this pane: Windows Terminal did not divide the tab. Start the action again: the actions of this tab open in a new tab now.'
	$Pane.NoticeWarn = $true
	$true
}
