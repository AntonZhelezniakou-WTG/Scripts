# The lines and the actions of the top pane of a triage (Common\TriageResult.ps1 and Common\TriagePane.ps1): the
# problems of a result, the line Triage (no result, a problem with its text on a click, the outcome with the box of the
# investigation task, the last action of FinishTriage, an older result), the buttons of the line Action by the outcome
# and while the pane of FinishTriage is open, the box of the investigation task, kept after a change of triage.md and
# reset by a new triage.json, the steps of the actions (the arguments of FinishTriage, triage.md, the refusals), the
# start of FinishTriage under the top pane or in a new tab, the check of its start, a key alone, Esc, and a detail. A
# scratch folder of an issue; the test loads the scripts into its own process, with stubs of Invoke-OwnTabCommand,
# Get-TerminalClosingProfile, the lock of the tabs, the wt program, and Show-AgentPaneView.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'TriagePane'
$null = Set-TestEnvironment $root
. (Join-Path $testScripts 'Common\PaneLinks.ps1')
. (Join-Path $testScripts 'Common\TerminalTab.ps1')
. (Join-Path $testScripts 'Common\TriagePane.ps1')

function Get-PartsText { param([object[]]$Parts) (@($Parts | ForEach-Object { $_.Text }) -join '') }
function Get-Button { param([object]$Pane, [string]$Action) @(Get-TriageActionParts $Pane | Where-Object { $_.Action -eq $Action })[0] }
function Invoke-OwnTabCommand { param($Terminal, $Title, $Arguments, $Name, $Waiting) $script:wtArguments = @($Arguments); $script:wtName = $Name; [pscustomobject]@{ Code = 0 } }
function Get-TerminalClosingProfile { [pscustomobject]@{ Guid = '{p7}'; ColorScheme = $null } }
function Enter-TerminalTabLock { 'lock' }
function Exit-TerminalTabLock { param($Lock) }
function Invoke-TestWt { $script:tabArguments = @($args) }
function Show-AgentPaneView { param($View) $script:shownViews++ }

$tri = 'ef7a4ac5-7ee4-4507-911d-9ba1dd00ee7d'
$folder = Join-Path $root 'Issues\CS02529248'
$null = New-Item -ItemType Directory -Force $folder
$config = Join-Path $root 'ediProd.toml'
function Write-Result {
	param([string]$Outcome = 'done', [object]$Close = $true, [string]$Staff, [string]$Summary = 'Очередь EDI застряла, влияния нет.', [string]$Text = 'The queue was stuck.')
	$data = [ordered]@{ task = $tri; outcome = $Outcome; summary = $Summary }
	if ($null -ne $Close) { $data.closeInvestigation = $Close }
	if ($Staff) { $data.staff = $Staff }
	[IO.File]::WriteAllText((Join-Path $folder 'triage.json'), (ConvertTo-Json $data))
	[IO.File]::WriteAllText((Join-Path $folder 'triage.md'), $Text)
}

# ---- The result ----

$good = [pscustomobject]@{ task = $tri; outcome = 'done'; summary = 'Итог.'; closeInvestigation = $false }
Assert-Test 'data: a good result' (-not @(Test-TriageResultData $good 'Text' $tri).Count) ''
$problems = @(Test-TriageResultData ([pscustomobject]@{ task = 'other'; outcome = 'Done'; summary = ' '; closeInvestigation = 'yes' }) '' $tri)
Assert-Test 'data: the task, the outcome, the summary, the box, and the notes' ($problems.Count -eq 5 -and $problems[0] -match 'not the triage task' -and $problems[1] -match "outcome must be done or questions, not 'Done'" -and $problems[2] -match 'summary is empty' -and $problems[3] -match 'closeInvestigation must be true or false' -and $problems[4] -match 'triage\.md is missing or empty') ($problems -join "`n")
$problems = @(Test-TriageResultData ([pscustomobject]@{ task = $tri.ToUpperInvariant(); outcome = 'questions'; summary = 'Вопросы.'; staff = 'ABCD' }) 'Q?' $tri)
Assert-Test 'data: questions need a staff code; the case of the key does not count' ($problems.Count -eq 1 -and $problems[0] -match 'needs staff') ($problems -join "`n")

# ---- The lines ----

$pane = New-TriagePane -Folder $folder -Task $tri -ConfigFile $config -Terminal 'Invoke-TestWt' -Title 'CS02529248 — Triage' -TabColor '#C43335' -TabRows 40 -PaneRows 12
$null = Update-TriageActions $pane -Now
Assert-Test 'no result: the line tells it, the buttons are gray' ((Get-PartsText (Get-TriageResultParts $pane)) -match 'The agents write triage\.md and triage\.json' -and (Get-Button $pane 'Finish').Style -eq '90;48;5;236' -and (Get-Button $pane 'Ask').Style -eq '90;48;5;236' -and (Get-Button $pane 'Edit').Style -eq '90;48;5;236' -and (Test-Path -LiteralPath (Join-Path $folder '.triage') -PathType Container)) (Get-PartsText (Get-TriageActionParts $pane))
$step = Invoke-TriageAction $pane 'Finish'
Assert-Test 'no result: Finish tells why' ($null -eq $step -and $pane.Notice -match 'No result yet') "$($pane.Notice)"

Write-Result
$changed = Update-TriageActions $pane -Now
$text = Get-PartsText (Get-TriageResultParts $pane)
Assert-Test 'done: the outcome, the investigation task, and the summary' ($changed -and $text -match '^done \+ INV\s+Очередь EDI застряла' -and (Get-Button $pane 'Finish').Style -eq '1;38;5;16;42' -and (Get-Button $pane 'Ask').Style -eq '90;48;5;236' -and @(Get-TriageActionParts $pane | Where-Object { $_.Action -eq 'Investigation' })[0].Text -eq '[x]') $text
$step = Invoke-TriageAction $pane 'Finish'
Assert-Test 'done: Finish starts FinishTriage with the box' ($step.Kind -eq 'finish' -and $step.Script -eq 'FinishTriage.ps1' -and ($step.Arguments -join ' ') -eq "-Folder $folder -Task $tri -Action Finish -CloseInvestigation -ConfigFile $config -Pause -Auto") ($step.Arguments -join ' ')
$null = Invoke-TriageAction $pane 'Investigation'
$step = Invoke-TriageAction $pane 'Finish'
Assert-Test 'done: the box off, Finish without -CloseInvestigation' ($step.Arguments -notcontains '-CloseInvestigation' -and (Get-PartsText (Get-TriageResultParts $pane)) -notmatch '\+ INV') ($step.Arguments -join ' ')
$step = Invoke-TriageAction $pane 'Ask'
Assert-Test 'done: Ask tells why not' ($null -eq $step -and $pane.Notice -eq 'The result has no questions: F finishes the triage.') "$($pane.Notice)"
$step = Invoke-TriageAction $pane 'Edit'
Assert-Test 'edit: triage.md' ($step.Kind -eq 'edit' -and $step.Path -eq (Join-Path $folder 'triage.md')) "$($step.Path)"
# Your change of triage.md keeps the box: only a new triage.json resets it.
[IO.File]::WriteAllText((Join-Path $folder 'triage.md'), 'The queue was stuck for an hour.')
$changed = Update-TriageActions $pane -Now
Assert-Test 'a change of triage.md keeps the box' ($changed -and -not (Test-TriageClosesInvestigation $pane) -and $pane.Investigation -eq $false) ''
# A new result: the box follows it again.
Write-Result -Summary 'Новый итог.'
$null = Update-TriageActions $pane -Now
Assert-Test 'a new result resets the box' ((Test-TriageClosesInvestigation $pane) -and $null -eq $pane.Investigation) ''

Write-Result -Outcome 'questions' -Close $null -Staff 'abc'
$null = Update-TriageActions $pane -Now
$step = Invoke-TriageAction $pane 'Ask'
Assert-Test 'questions: the line, the buttons, and Ask' ((Get-PartsText (Get-TriageResultParts $pane)) -match '^questions for ABC' -and (Get-Button $pane 'Ask').Style -eq '1;38;5;16;42' -and (Get-Button $pane 'Finish').Style -eq '90;48;5;236' -and ($step.Arguments -join ' ') -eq "-Folder $folder -Task $tri -Action Ask -ConfigFile $config -Pause -Auto") ($step.Arguments -join ' ')
$step = Invoke-TriageAction $pane 'Finish'
Assert-Test 'questions: Finish tells why not' ($null -eq $step -and $pane.Notice -match '^The result asks questions') "$($pane.Notice)"

Write-Result -Outcome 'later'
$null = Update-TriageActions $pane -Now
$problem = @(Get-TriageResultParts $pane | Where-Object { $_.Detail })[0]
$step = Invoke-TriageAction $pane 'Finish'
Assert-Test 'a problem: its text on a click, no action' ($problem.Text -match '1 problem in the result' -and $problem.Detail -match "outcome must be done or questions, not 'later'" -and $null -eq $step -and $pane.Notice -match 'has a problem') "$($problem.Text) | $($pane.Notice)"

# The last action of FinishTriage, and an older result.
Write-Result
$null = Update-TriageActions $pane -Now
$hash = $pane.State.Hash
[IO.File]::WriteAllText((Join-Path $folder '.triage\Finish.json'), (ConvertTo-Json -InputObject @([ordered]@{ action = 'finish'; code = 0; stage = 'done'; hash = $hash; at = '2026-12-02T10:05:00Z' })))
$null = Update-TriageActions $pane -Now
$text = Get-PartsText (Get-TriageResultParts $pane)
Assert-Test 'the last action: done' ($text -match "$([char]0x2714) finish done \d\d:\d\d" -and $text -notmatch 'older') $text
Write-Result -Summary 'Другой итог.'
[IO.File]::WriteAllText((Join-Path $folder '.triage\Finish.json'), (ConvertTo-Json -InputObject @([ordered]@{ action = 'ask'; code = 1; stage = 'question'; error = 'HTTP 422'; hash = $hash; at = '2026-12-02T10:06:00Z' })))
$null = Update-TriageActions $pane -Now
$failed = @(Get-TriageResultParts $pane | Where-Object { $_.Style -eq '1;31' })[0]
Assert-Test 'the last action: failed, for an older result' ($failed.Text -match "$([char]0x2716) questions failed \d\d:\d\d \(an older result\)" -and $failed.Detail -match 'at the stage question:\s+HTTP 422') "$($failed.Text)"

# The pane of FinishTriage is open: the buttons are gray, and an action tells why.
$held = [IO.File]::Open((Join-Path $folder ".triage\$reviewPaneLockName"), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
try {
	$null = Update-TriageActions $pane -Now
	$gray = (Get-Button $pane 'Finish').Style -eq '90;48;5;236'
	$step = Invoke-TriageAction $pane 'Finish'
	$waits = (Get-PartsText (Get-TriageResultParts $pane)) -match [regex]::Escape($reviewPaneWaits)
} finally { $held.Dispose() }
Assert-Test 'busy: the pane of FinishTriage waits for its key' ($gray -and $null -eq $step -and $pane.Notice -eq $reviewPaneOpenNotice -and $waits) "$($pane.Notice)"
$null = Update-TriageActions $pane -Now

# ---- The start of FinishTriage ----

$script:wtArguments = $null
$pane.Notice = $null
Start-TriageStep $pane (Invoke-TriageAction $pane 'Finish')
$wt = $script:wtArguments -join ' '
$token = $pane.CancelToken
Assert-Test 'start: FinishTriage under the top pane' ($script:wtName -eq 'FinishTriage' -and $wt.StartsWith('move-focus down ; move-focus left ; split-pane -H -s 0.4 -p {p7} --title CS02529248 — Triage — finish --suppressApplicationTitle --tabColor #C43335 ') -and $wt.Contains("$(Get-TestPaneStart $folder) -NoLogo -NoProfile -File $(Join-Path $testScripts 'FinishTriage.ps1') -Folder $folder -Task $tri -Action Finish -CloseInvestigation -ConfigFile $config -Pause -Auto -CancelToken $token ; swap-pane up") -and $token -match '^[0-9a-f]{32}$' -and $pane.FinishCheck -and $pane.Notice -match 'in the pane below') $wt
Assert-Test 'start: the buttons wait, and Esc cancels' ((Get-Button $pane 'Finish').Style -eq '90;48;5;236' -and @(Get-TriageActionParts $pane)[0].Action -eq 'Cancel' -and (Invoke-TriageAction $pane 'Finish') -eq $null -and $pane.Notice -match 'FinishTriage starts for this triage') "$($pane.Notice)"
$null = Invoke-TriageKeys $pane @(0x1B)
Assert-Test 'start: Esc writes the token into Finish.cancel' ([IO.File]::ReadAllText((Join-Path $folder ".triage\$reviewCancelName")) -ceq $token -and $pane.Notice -match '^Cancel sent') "$($pane.Notice)"
# No sign of FinishTriage after the time of the check: the next actions go into a new tab.
$triageFinishCheckSeconds = 0
$changed = Test-TriageFinishStart $pane
Assert-Test 'start: a pane that did not start' ($changed -and $pane.PaneFailed -and -not $pane.CancelToken -and $pane.Notice -match 'did not start in a pane') "$($pane.Notice)"
$triageFinishCheckSeconds = 12
$pane.StartedAt = $null
$script:wtArguments = $null
Start-TriageStep $pane (Invoke-TriageAction $pane 'Finish')
Assert-Test 'start: then in a new tab' ($null -eq $script:wtArguments -and ($script:tabArguments -join ' ').StartsWith('--window 0 new-tab -p {p7} --title CS02529248 — Triage — finish --tabColor #C43335') -and $pane.Notice -match 'in a new tab') ($script:tabArguments -join ' ')

# A tab too low for the pane: a new tab, and the reason.
$small = New-TriagePane -Folder $folder -Task $tri -ConfigFile $config -Terminal 'Invoke-TestWt' -Title 'CS02529248 — Triage' -TabColor '#C43335' -TabRows 20 -PaneRows 12
$null = Update-TriageActions $small -Now
$script:wtArguments = $null
$script:tabArguments = $null
Start-TriageStep $small (Invoke-TriageAction $small 'Finish')
Assert-Test 'start: a low tab opens a new tab' ($null -eq $script:wtArguments -and $script:tabArguments -contains 'new-tab' -and $small.Notice -match 'the pane did not open: the tab has less than 14 rows under this pane' -and $small.NoticeWarn) "$($small.Notice)"
# In Rex, the frames of the panes take more rows.
$small = New-TriagePane -Folder $folder -Task $tri -ConfigFile $config -Terminal 'rex' -Title 'CS02529248 — Triage' -TabColor '#C43335' -TabRows 31 -PaneRows 12
$null = Update-TriageActions $small -Now
function Open-RexTab { param($Terminal, $Title, $TabColor, $Directory, $Command) $script:rexTitle = $Title; [pscustomobject]@{ Code = 0 } }
Start-TriageStep $small (Invoke-TriageAction $small 'Finish')
Assert-Test 'start: a low tab of Rex opens a new tab' ($script:rexTitle -ceq 'CS02529248 — Triage — finish' -and $small.Notice -match 'the tab has less than 20 rows under this pane') "$($small.Notice)"

# ---- The input ----

$input = New-TriagePane -Folder $folder -Task $tri -ConfigFile $config -Terminal 'Invoke-TestWt' -Title 'CS02529248 — Triage' -TabColor '#C43335' -TabRows 40 -PaneRows 12
$input.View = [pscustomobject]@{ Detail = $null }
$null = Update-TriageActions $input -Now
# A key acts when it came alone, after a quiet time.
$script:wtArguments = $null
$null = Invoke-TriagePaneInput $input ([pscustomobject]@{ Keys = @(0x46); Clicks = @() })
$early = $null -eq $script:wtArguments
Start-Sleep -Milliseconds 800
$null = Invoke-TriagePaneInput $input ([pscustomobject]@{ Keys = @(); Clicks = @() })
Assert-Test 'input: F alone starts Finish after the quiet time' ($early -and ($script:wtArguments -join ' ').Contains('-Action Finish')) ($script:wtArguments -join ' ')
$input.StartedAt = $null
$input.CancelToken = $null
$null = Invoke-TriagePaneInput $input ([pscustomobject]@{ Keys = @(); Clicks = @([pscustomobject]@{ Action = 'Investigation'; Detail = $null }) })
Assert-Test 'input: a click on the box' (-not (Test-TriageClosesInvestigation $input)) ''
$null = Invoke-TriagePaneInput $input ([pscustomobject]@{ Keys = @(); Clicks = @([pscustomobject]@{ Action = $null; Detail = 'The long text.' }) })
$opened = $input.View.Detail -eq 'The long text.'
$null = Invoke-TriagePaneInput $input ([pscustomobject]@{ Keys = @(0x10, 0x46); Clicks = @() })
Assert-Test 'input: a detail, and a key that closes it without its action' ($opened -and -not $input.View.Detail -and -not $input.Pending) ''

Complete-Test
