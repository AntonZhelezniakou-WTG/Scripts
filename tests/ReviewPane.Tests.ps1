# The view of the top pane of AspectReview: the parts of a line in Common\PaneLinks.ps1 (the captions of the links, a
# long warning with its detail, the wrap of a detail, the columns of a click, the text without colors), the line State
# of Common\PaneState.ps1, and the lines Result and Action of Common\ReviewResult.ps1 (one verdict, the differences and
# problems as details, the last action of FinishReview, the buttons and the boxes, the short form), the actions by their
# names, as a click gives them, the profile of the pane of a finish script, and the start of FinishAnswers and FinishReview
# under the top pane. A scratch folder of a review; the test loads the scripts into its own process.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'ReviewPane'
$null = Set-TestEnvironment $root
. (Join-Path $testScripts 'Common\PaneLinks.ps1')
. (Join-Path $testScripts 'Common\PaneState.ps1')
. (Join-Path $testScripts 'Common\ReviewResult.ps1')

function Get-PartsText { param([object[]]$Parts) (@($Parts | ForEach-Object { $_.Text }) -join '') }

# ---- Parts of a line ----
$task = 'https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/ProcessTaskForJob/c53c2afe-9167-4f30-ba14-be053e0db1d6?lang=en-gb'
$pull = 'https://github.com/WiseTechGlobal/CargoWise/pull/75060'
Assert-Test 'captions: a pull request, a task, an aspect review, another link' ((Get-PaneLinkCaption $pull) -eq 'CargoWise#75060' -and (Get-PaneLinkCaption $task) -eq 'task' -and (Get-PaneLinkCaption 'https://crikey.wtg.zone/AspectReview/3B28C886-ae01-4355-9329-e623fd104c84') -eq 'Crikey 3b28c886' -and (Get-PaneLinkCaption 'https://example.com/x') -eq 'https://example.com/x') ''
$problem = 'AspectReview could not take the task: TakeTask assigned the task to AEM with the status SUS. ediProd suspended your task fe6bf57d when the task started, and TakeTask could not resume it.'
$parts = @(ConvertTo-PaneParts ([ordered]@{ label = 'Task'; links = @($task); note = 'Fix the grid'; warn = $false; problem = $problem }) -Caption -Limit 40)
$text = Get-PartsText $parts
$details = @($parts | Where-Object { $_.Detail })
Assert-Test 'parts: the link first, the note, then the short warning with its detail' ($text.StartsWith('task  Fix the grid   ⚠ AspectReview could not take the task: Ta…') -and $text.EndsWith('details') -and $details.Count -eq 2 -and $details[0].Detail -eq $problem -and $parts[0].Url -eq $task) $text
$parts = @(ConvertTo-PaneParts ([ordered]@{ label = 'Pull request'; links = @($pull); note = 'No copy of the pull request'; warn = $true }) -Caption -Limit 70)
Assert-Test 'parts: a short warning stays whole, with its detail' ((Get-PartsText $parts) -eq 'CargoWise#75060   ⚠ No copy of the pull request' -and $parts[-1].Detail -eq 'No copy of the pull request') (Get-PartsText $parts)
$rows = @(Split-PaneText "one two three four five six seven eight nine ten`nsecond paragraph" 12 3)
Assert-Test 'wrap: words to the width, at most the rows, an ellipsis at the end' ($rows.Count -eq 3 -and $rows[0] -eq 'one two' -and $rows[1] -eq 'three four' -and $rows[2].EndsWith([string][char]0x2026)) ($rows -join '|')

# The columns of a click, and the text without colors.
$line = [ordered]@{ label = 'Action'; parts = @(@{ Text = ' A  Approve '; Style = '1;38;5;16;42'; Plain = '[A Approve]*'; Action = 'Pass' }, @{ Text = ' ' }, @{ Text = 'details'; Detail = 'the text' }, @{ Text = '  ' }, @{ Text = 'PR'; Url = $pull }) }
$shown = Format-PaneLine $line 8 120 $true
$links = @($shown.Links)
Assert-Test 'format: the columns of a button, a detail, and a link' ($links.Count -eq 3 -and $links[0].Start -eq 8 -and $links[0].End -eq 20 -and $links[0].Action -eq 'Pass' -and $links[1].Start -eq 21 -and $links[1].Detail -eq 'the text' -and $links[2].Url -eq $pull) (($links | ForEach-Object { "$($_.Start)-$($_.End) $($_.Action)$($_.Detail)$($_.Url)" }) -join '; ')
$plain = Format-PaneLine $line 8 120 $false
Assert-Test 'format: without colors, the plain text of a button and no escape' ($plain.Text.StartsWith('Action  [A Approve]* details') -and -not $plain.Text.Contains("$([char]27)[")) $plain.Text
$narrow = Format-PaneLine $line 8 16 $true
Assert-Test 'format: a cut part keeps its columns for a click' (@($narrow.Links).Count -eq 1 -and $narrow.Links[0].End -eq 15) "$(@($narrow.Links).Count) $($narrow.Links[0].End)"
$script:shownRows = @($shown)
$click = Invoke-PaneClick 10 0
$none = Invoke-PaneClick 20 0
$detailClick = Invoke-PaneClick 22 0
Assert-Test 'click: a button gives its action, a gap nothing, a detail its text' ($click.Action -eq 'Pass' -and $null -eq $none -and $detailClick.Detail -eq 'the text') "$($click.Action) $($none) $($detailClick.Detail)"

# ---- The line State ----
$watch = [pscustomobject]@{ Text = 'Your turn: Codex DONE waits for you (09:35) · Claude waits for you (09:36)'; AgentStates = @(
	[ordered]@{ name = 'Codex'; state = 'waiting'; reason = 'turn'; since = '2026-11-30T08:35:00Z'; exchangeState = 'DONE' }
	[ordered]@{ name = 'Claude'; state = 'waiting'; reason = 'question'; since = '2026-11-30T08:36:00Z'; exchangeState = $null }
) }
$time = { param($Utc) ([datetime]::Parse($Utc, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)).ToLocalTime().ToString('HH:mm') }
$text = Get-PartsText (Get-PaneStateParts $watch)
Assert-Test 'state: your turn, a cell for each agent, with the time and the state of the exchange' ($text -eq " Your turn    Codex waits for you $(& $time '2026-11-30T08:35:00Z') · DONE     Claude asks you $(& $time '2026-11-30T08:36:00Z')") $text
$watch.Text = 'Codex works · Claude starts'
$watch.AgentStates = @([ordered]@{ name = 'Codex'; state = 'working'; reason = 'turn' }, [ordered]@{ name = 'Claude'; state = 'starting' })
$parts = @(Get-PaneStateParts $watch)
Assert-Test 'state: work in cyan, a start in gray, no your turn' ((Get-PartsText $parts) -eq 'Codex works     Claude starts' -and @($parts | Where-Object { $_.Text -eq 'works' })[0].Style -eq '36') (Get-PartsText $parts)
$watch.AgentStates = @()
Assert-Test 'state: no agents yet' ((Get-PartsText (Get-PaneStateParts $watch)) -eq 'The agents start.') ''

# ---- The lines Result and Action ----
$url = 'https://github.com/WiseTechGlobal/Test/pull/7'
$head = 'a' * 40
$folder = Join-Path $root 'Review\20261130-0900_Test'
$null = New-Item -ItemType Directory -Force $folder
Set-Content -LiteralPath (Join-Path $folder 'run.json') -Value (ConvertTo-Json -Depth 6 ([ordered]@{ mode = 'code'; pullRequests = @(@{ url = $url; head = $head }) })) -Encoding utf8
function Write-Result {
	param([string]$Agent, [string]$Outcome, [string]$Weight, [string]$Body = 'Text.')
	$result = [ordered]@{ outcome = $Outcome; reason = 'Why.'; pullRequests = @(@{ url = $url; head = $head }); comments = @(@{ pullRequest = $url; weight = $Weight; body = $Body }) }
	Set-Content -LiteralPath (Get-ReviewResultPath $folder $Agent) -Value (ConvertTo-Json -Depth 6 $result) -Encoding utf8
}
$actions = New-ReviewActions $folder
$null = Update-ReviewActions $actions -Now
$parts = @(Get-ReviewActionParts $actions)
Assert-Test 'action: no result yet, gray buttons' ((Get-PartsText (Get-ReviewResultParts $actions)) -eq 'Codex: no result yet     Claude: no result yet' -and @($parts | Where-Object { $_.Action -eq 'Pass' })[0].Style -eq '90;48;5;236') (Get-PartsText (Get-ReviewResultParts $actions))
Write-Result 'Codex' 'iteration' 'required'
Write-Result 'Claude' 'iteration' 'required'
$null = Update-ReviewActions $actions -Now
$text = Get-PartsText (Get-ReviewResultParts $actions)
$parts = @(Get-ReviewActionParts $actions)
$pass = @($parts | Where-Object { $_.Action -eq 'Pass' })[0]
$iteration = @($parts | Where-Object { $_.Action -eq 'Iteration' })[0]
Assert-Test 'result: one verdict when both agree' ($text -eq 'Both: iteration · 1 comment (1 required)') $text
Assert-Test 'action: the button of the outcome in green, no choice of the result' ($iteration.Style -eq '1;38;5;16;42' -and $pass.Style -eq '97;48;5;239' -and -not @($parts | Where-Object { $_.Action -eq 'Codex' }).Count -and (Get-PartsText $parts).Contains('[ ] M conflicts')) (Get-PartsText $parts)
# The same places in other words: the choice of the result shows, Codex first, and a click on the words shows both texts.
Write-Result 'Claude' 'iteration' 'required' "Other`nwords."
$null = Update-ReviewActions $actions -Now
$texts = @(Get-ReviewResultParts $actions | Where-Object { $_.Text -eq 'texts differ: C or L' })
$choice = @(Get-ReviewActionParts $actions | Where-Object { $_.Action -in 'Codex', 'Claude' })
$open = Invoke-ReviewAction $actions 'Texts'
$file = if ($open.Path) { [IO.File]::ReadAllText($open.Path) }
Assert-Test 'result: other words at the same places give the choice, and a click opens both texts' ($texts.Count -eq 1 -and $texts[0].Action -eq 'Texts' -and $open.Kind -eq 'edit' -and $file.Contains("**Codex:**`n`nText.") -and $file.Contains("**Claude:**`n`nOther`nwords.") -and @(Get-ReviewActionParts $actions 60 | Where-Object { $_.Text -eq 'result ' }).Count -eq 0 -and $choice.Count -eq 2 -and $actions.Selected -eq 'Codex' -and $choice[0].Style -eq '1;38;5;16;46' -and $actions.State.Text.EndsWith('the same places, other texts')) "$(Get-PartsText (Get-ReviewResultParts $actions)) :: $file"
$null = Invoke-ReviewAction $actions 'Claude'
$step = Invoke-ReviewAction $actions 'Iteration'
Assert-Test 'action: L publishes the words of Claude' ($actions.Selected -eq 'Claude' -and (@($step.Arguments) -join ' ') -eq "$folder -Agent Claude -Action Iteration -Pause -Auto") (@($step.Arguments) -join ' ')
# The same words again, with other blanks and line breaks: no choice.
Write-Result 'Claude' 'iteration' 'required' " Text. `n"
$actions.Chosen = $null
$null = Update-ReviewActions $actions -Now
Assert-Test 'result: the same words with other blanks need no choice' (-not @($actions.State.TextDifferences).Count -and -not @(Get-ReviewActionParts $actions | Where-Object { $_.Action -eq 'Codex' }).Count -and $actions.Selected -eq 'Codex') "$($actions.State.Text)"
Write-Result 'Claude' 'iteration' 'required'
$null = Update-ReviewActions $actions -Now
$null = Invoke-ReviewAction $actions 'Conflict'
$box = @(Get-ReviewActionParts $actions | Where-Object { $_.Action -eq 'Conflict' })[0]
Assert-Test 'action: a click on a box turns it on' ($actions.Conflict -and $box.Text -eq '[x]' -and $box.Style -eq '1;32') "$($box.Text)"
$short = @(Get-ReviewActionParts $actions 60)
Assert-Test 'action: the short form for a narrow pane' ((Get-PartsText $short).Length -lt (Get-PartsText (Get-ReviewActionParts $actions)).Length) ''
Write-Result 'Claude' 'pass' 'optional'
$null = Update-ReviewActions $actions -Now
$text = Get-PartsText (Get-ReviewResultParts $actions)
$differ = @(Get-ReviewResultParts $actions | Where-Object { $_.Detail })
$parts = @(Get-ReviewActionParts $actions)
Assert-Test 'result: two results that differ, the difference first, with its details' ($text.StartsWith('⚠ they differ: choose one     Codex: iteration · 1 comment (1 required)     Claude: pass · 1 comment (1 optional)') -and $differ.Count -eq 1 -and $differ[0].Detail.Contains('outcome: Codex iteration, Claude pass')) "$text :: $($differ.Detail)"
Assert-Test 'action: gray buttons, and the choice of the result first' (@($parts | Where-Object { $_.Action -eq 'Iteration' })[0].Style -eq '90;48;5;236' -and $parts[1].Action -eq 'Codex' -and @($parts | Where-Object { $_.Action -in 'Codex', 'Claude' }).Count -eq 2) (Get-PartsText $parts)
$null = Invoke-ReviewAction $actions 'Claude'
$parts = @(Get-ReviewActionParts $actions)
Assert-Test 'action: a click chooses Claude, whose outcome is green' ($actions.Selected -eq 'Claude' -and @($parts | Where-Object { $_.Action -eq 'Claude' })[0].Style -eq '1;38;5;16;46' -and @($parts | Where-Object { $_.Action -eq 'Pass' })[0].Style -eq '1;38;5;16;42') (Get-PartsText $parts)
$step = Invoke-ReviewAction $actions 'Pass'
Assert-Test 'action: a click on a button gives the arguments of FinishReview' ($step.Kind -eq 'finish' -and (@($step.Arguments) -join ' ') -eq "$folder -Agent Claude -Action Pass -Conflict -Pause -Auto") (@($step.Arguments) -join ' ')
Assert-Test 'action: an unknown name does nothing' ($null -eq (Invoke-ReviewAction $actions 'Delete')) ''
# The start of FinishReview: no second action until it holds its lock, and gray buttons.
$actions.StartedAt = [Diagnostics.Stopwatch]::StartNew()
$step = Invoke-ReviewAction $actions 'Iteration'
$parts = @(Get-ReviewActionParts $actions)
Assert-Test 'action: no second action while FinishReview starts' ($null -eq $step -and $actions.Notice -eq 'FinishReview starts for this review: wait for it.' -and @($parts | Where-Object { $_.Action -eq 'Pass' })[0].Style -eq '90;48;5;236' -and (Get-PartsText (Get-ReviewResultParts $actions)).Contains('FinishReview starts')) "$($actions.Notice)"
$actions.StartedAt = $null
$actions.Notice = $null
# The pane of the last action waits for its key (Finish.pane.lock): gray buttons, the words in the line Result, and no
# action.
$held = [IO.File]::Open((Join-Path $folder $reviewPaneLockName), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
try {
	$null = Update-ReviewActions $actions -Now
	$step = Invoke-ReviewAction $actions 'Iteration'
	$parts = @(Get-ReviewActionParts $actions)
	$waits = (Get-PartsText (Get-ReviewResultParts $actions)).EndsWith(" · $reviewPaneWaits")
	# While an action starts, the line tells only that.
	$actions.StartedAt = [Diagnostics.Stopwatch]::StartNew()
	$startWaits = (Get-PartsText (Get-ReviewResultParts $actions)).Contains($reviewPaneWaits)
	$actions.StartedAt = $null
} finally { $held.Dispose() }
Assert-Test 'action: no action while the pane of the last action waits for its key' ($null -eq $step -and $actions.Notice -eq $reviewPaneOpenNotice -and $actions.PaneOpen -and @($parts | Where-Object { $_.Action -eq 'Pass' })[0].Style -eq '90;48;5;236' -and $waits -and -not $startWaits) "$($actions.Notice)"
$null = Update-ReviewActions $actions -Now
Assert-Test 'action: the end of the pane ends its notice, and the buttons work again' (-not $actions.PaneOpen -and -not $actions.Notice -and @(Get-ReviewActionParts $actions | Where-Object { $_.Action -eq 'Pass' })[0].Style -ne '90;48;5;236') "$($actions.Notice)"
# A problem of a result as a detail; the last action of FinishReview, done and failed with its error as a detail.
Set-Content -LiteralPath (Get-ReviewResultPath $folder 'Claude') -Value '{"outcome":"pass"}' -Encoding utf8
Set-Content -LiteralPath (Join-Path $folder 'Finish.json') -Value '[{"at":"2026-11-30T09:45:00Z","agent":"Codex","action":"iteration","byModel":false,"code":0}]' -Encoding utf8
$null = Update-ReviewActions $actions -Now
$parts = @(Get-ReviewResultParts $actions)
$problems = @($parts | Where-Object { "$($_.Detail)".StartsWith('Result_Claude.json:') })
Assert-Test 'result: the problems of a result as a detail' ($problems.Count -eq 1 -and $problems[0].Text -match '^\d+ problems? in Result_Claude\.json$') (Get-PartsText $parts)
$actionParts = @(Get-ReviewActionParts $actions)
Assert-Test 'action: the chosen result got a problem: gray buttons and the choice again' ($actions.Chosen -eq 'Claude' -and @($actionParts | Where-Object { $_.Action -eq 'Pass' })[0].Style -eq '90;48;5;236' -and @($actionParts | Where-Object { $_.Action -in 'Codex', 'Claude' }).Count -eq 2) (Get-PartsText $actionParts)
Assert-Test 'result: the last action, done' ((Get-PartsText $parts).EndsWith("✔ iteration done by Codex $(& $time '2026-11-30T09:45:00Z')")) (Get-PartsText $parts)
Set-Content -LiteralPath (Join-Path $folder 'Finish.json') -Value '[{"at":"2026-11-30T09:45:00Z","agent":"Codex","action":"iteration","byModel":true,"code":1,"stage":"action","error":"GitHub did not answer."}]' -Encoding utf8
$null = Update-ReviewActions $actions -Now
$failed = @(Get-ReviewResultParts $actions)[-1]
Assert-Test 'result: the last action, failed, with its error as a detail' ($failed.Text -eq "✖ iteration failed by Codex through Codex $(& $time '2026-11-30T09:45:00Z')" -and $failed.Style -eq '1;31' -and $failed.Detail.EndsWith('GitHub did not answer.')) "$($failed.Text) :: $($failed.Detail)"
# FinishReview runs: its lock.
$lock = [IO.File]::Open((Join-Path $folder $reviewLockName), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
$actions.SeenRunning = $false
$actions.Notice = 'FinishReview: Pass in the pane below: it starts 5 s after its plan, Esc cancels'
try { $changed = Update-ReviewActions $actions -Now; $running = (Get-PartsText (Get-ReviewResultParts $actions)).EndsWith('FinishReview runs') } finally { $lock.Dispose() }
$null = Update-ReviewActions $actions -Now
Assert-Test 'result: FinishReview runs, the line changes, and the start counts after its end' ($changed -and $running -and $actions.SeenRunning -and -not $actions.Running) ''
Assert-Test 'result: the end of the run ends the notice of its start, also without an entry, such as after no' ($null -eq $actions.Notice) "$($actions.Notice)"
# The end of the time of the start alone changes the lines: the buttons are no longer gray.
$reviewStartSeconds = 1
$actions.StartedAt = [Diagnostics.Stopwatch]::StartNew()
$null = Update-ReviewActions $actions -Now
Start-Sleep -Milliseconds 1100
Assert-Test 'result: the end of the time of the start redraws' (Update-ReviewActions $actions -Now) ''
$reviewStartSeconds = 8

# ---- The profile of the pane of FinishReview (Common\TerminalTab.ps1) ----
. (Join-Path $testScripts 'Common\TerminalTab.ps1')
$settingsFile = Join-Path $root 'settings.json'
function Write-Settings { param([object]$Settings) Set-Content -LiteralPath $settingsFile -Value (ConvertTo-Json -Depth 6 $Settings) -Encoding utf8 }
# As on the computer of the user: the default profile and the defaults never close; the profile that closes comes from
# Windows Terminal; an elevated one, a hidden one, and the cloud shell do not count.
Write-Settings ([ordered]@{ defaultProfile = '{d0}'; profiles = [ordered]@{ defaults = @{ closeOnExit = 'never'; colorScheme = 'One Half Dark' }; list = @(
	@{ guid = '{d0}'; name = 'Start'; commandline = 'C:\Program Files\PowerShell\7\pwsh.exe'; closeOnExit = 'never'; colorScheme = 'Campbell' }
	@{ guid = '{az}'; name = 'Azure Cloud Shell'; source = 'Windows.Terminal.Azure'; connectionType = '{d9fcfdfa-a479-412c-83b7-c5640e61cd62}'; closeOnExit = 'graceful' }
	@{ guid = '{el}'; name = 'Admin'; commandline = 'pwsh.exe'; elevate = $true; closeOnExit = 'graceful' }
	@{ guid = '{hd}'; name = 'Hidden'; commandline = 'pwsh.exe'; hidden = $true; closeOnExit = 'always' }
	@{ guid = '{p7}'; name = 'PowerShell 7'; source = 'Windows.Terminal.PowershellCore'; closeOnExit = 'graceful' }
) } })
$closing = Get-TerminalClosingProfile $settingsFile
Assert-Test 'profile: the profile of PowerShell that closes, with the colors of the default profile' ($closing.Guid -eq '{p7}' -and $closing.ColorScheme -eq 'Campbell') "$($closing.Guid) $($closing.ColorScheme)"
Write-Settings ([ordered]@{ defaultProfile = '{d0}'; profiles = [ordered]@{ defaults = @{ }; list = @(@{ guid = '{d0}'; name = 'Start'; commandline = 'pwsh.exe' }, @{ guid = '{p7}'; name = 'PowerShell 7'; source = 'Windows.Terminal.PowershellCore' }) } })
$closing = Get-TerminalClosingProfile $settingsFile
Assert-Test 'profile: without closeOnExit, automatic: the default profile first' ($closing.Guid -eq '{d0}' -and $null -eq $closing.ColorScheme) "$($closing.Guid)"
Write-Settings ([ordered]@{ defaultProfile = '{d0}'; profiles = [ordered]@{ defaults = @{ closeOnExit = 'never' }; list = @(@{ guid = '{d0}'; name = 'Start'; commandline = 'pwsh.exe' }, @{ guid = '{cmd}'; name = 'Command Prompt'; commandline = 'cmd.exe'; closeOnExit = 'always' }) } })
Assert-Test 'profile: no profile of PowerShell that closes' ($null -eq (Get-TerminalClosingProfile $settingsFile) -and $null -eq (Get-TerminalClosingProfile (Join-Path $root 'missing.json'))) ''

# ---- The start of a finish script under the top pane (Start-ReviewStep and Open-FinishPane of the pane) ----
# The functions of Common\AspectReviewPane.ps1, from its syntax tree, with stub Invoke-OwnTabCommand, Show-Pane,
# Get-PaneView, and Get-TerminalClosingProfile: the command of wt for FinishAnswers of the answers to questions, and for
# FinishReview of a step of a review without Script, and no key while the pane of the last action is open.
. (Join-Path $testScripts 'Common\AnswerResult.ps1')
$paneCommon = Join-Path $testScripts 'Common'
$paneSyntax = [Management.Automation.Language.Parser]::ParseFile((Join-Path $paneCommon 'AspectReviewPane.ps1'), [ref]$null, [ref]$null)
$paneFunctions = @('Update-PaneActions', 'Invoke-PaneKey', 'Invoke-PaneAction', 'Get-FinishCommand', 'Open-FinishPane', 'Start-ReviewStep', 'Invoke-ReviewKeys')
foreach ($definition in @($paneSyntax.FindAll({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -in $paneFunctions }, $true))) {
	. ([scriptblock]::Create($definition.Extent.Text.Replace('$PSScriptRoot', "'$paneCommon'")))
}
function Invoke-OwnTabCommand { param($Terminal, $Title, $Arguments, $Name, $Waiting) $script:wtArguments = @($Arguments); $script:wtName = $Name; [pscustomobject]@{ Code = 0 } }
function Show-Pane { }
function Get-PaneView { }
function Get-TerminalClosingProfile { [pscustomobject]@{ Guid = '{p7}'; ColorScheme = $null } }
$finishPaneMinimumRows = 14
$script:notice = $null
$script:tabRows = 40
$script:paneRows = 8
$script:finishPaneFailed = $false
$questionsFolder = Join-Path $root 'Review\20261130-1600_Questions'
$null = New-Item -ItemType Directory -Force $questionsFolder
Set-Content -LiteralPath (Join-Path $questionsFolder 'run.json') -Value '{"mode":"questions","task":"que-1"}' -Encoding utf8
$paneData = [pscustomobject]@{ pwsh = 'pwsh.exe'; terminal = 'wt.exe'; title = 'WI01114979 — Questions'; tabColor = '#20B2AA'; runFolder = $questionsFolder }
$script:actions = New-AnswerActions $questionsFolder
$null = Update-PaneActions $script:actions -Now
Start-ReviewStep $paneData $script:actions (Invoke-PaneKey $script:actions 0x44)
$wt = $script:wtArguments -join ' '
Assert-Test 'finish pane: D starts FinishAnswers Complete under the top pane' ($script:wtName -eq 'FinishAnswers' -and $wt.StartsWith('move-focus down ; move-focus left ; split-pane -H -s 0.4 -p {p7}') -and $wt.Contains("$(Get-TestPaneStart $questionsFolder 'pwsh.exe') -NoLogo -NoProfile -File $(Join-Path $testScripts 'FinishAnswers.ps1') $questionsFolder -Action Complete -Pause -Auto -CancelToken $($script:actions.CancelToken) ; swap-pane up") -and $script:actions.CancelToken -match '^[0-9a-f]{32}$' -and $script:actions.Notice -eq 'FinishAnswers: Complete in the pane below: it starts 5 s after its plan, Esc cancels') "$($script:wtName) :: $wt :: $($script:actions.Notice)"
# The action waits before its start: Esc of the top pane, as a key or the button, writes its token into Finish.cancel.
$cancelParts = @(Get-AnswerActionParts $script:actions)
$null = Invoke-PaneAction $script:actions 'Cancel'
$cancelFile = Join-Path $questionsFolder $reviewCancelName
$startFile = Join-Path $questionsFolder $reviewStartName
Assert-Test 'cancel: the button first, and Esc writes the token of the start' ($cancelParts[0].Action -eq 'Cancel' -and $cancelParts[0].Style -eq '1;97;41' -and [IO.File]::ReadAllText($cancelFile) -ceq $script:actions.CancelToken -and $script:actions.Notice.StartsWith('Cancel sent: FinishAnswers stops before a change')) "$($cancelParts[0].Text) :: $($script:actions.Notice)"
Assert-Test 'cancel: Esc is no key of the tables: only Invoke-ReviewKeys takes it' (-not $answerKeyCodes.ContainsKey(0x1B) -and -not $reviewKeyCodes.ContainsKey(0x1B)) ''
# Esc pressed again and again acts at once: the rule of a key alone does not drop it.
Remove-Item -LiteralPath $cancelFile
$null = Invoke-ReviewKeys $paneData $script:actions @(0x1B, 0x1B)
Assert-Test 'cancel: Esc twice at once still cancels' ((Test-Path -LiteralPath $cancelFile) -and -not $script:actions.Pending) "$($script:actions.Notice)"
# The script tells the end of its wait: the cancel comes too late, the button goes, and the line tells why.
$token = $script:actions.CancelToken
Set-Content -LiteralPath $startFile -Value "$token started" -NoNewline
$null = Update-PaneActions $script:actions -Now
Assert-Test 'cancel: not after the start of the action' (-not $script:actions.CancelToken -and -not (Test-ReviewCanCancel $script:actions) -and @(Get-AnswerActionParts $script:actions)[0].Action -ne 'Cancel' -and $script:actions.Notice -eq 'FinishAnswers started the action.') "$($script:actions.Notice)"
$null = Invoke-ReviewKeys $paneData $script:actions @(0x1B)
Assert-Test 'cancel: Esc after the start tells that it comes too late' ($script:actions.Notice -eq 'Too late: FinishAnswers started the action already.') "$($script:actions.Notice)"
# Another start whose script asks: Esc of the top pane tells to answer there.
$script:actions.CancelToken = 'b' * 32
$script:actions.StartedAt = [Diagnostics.Stopwatch]::StartNew()
Set-Content -LiteralPath $startFile -Value "$('b' * 32) asks" -NoNewline
$null = Invoke-ReviewKeys $paneData $script:actions @(0x1B)
Assert-Test 'cancel: a question of the script is answered in its pane' ($script:actions.Notice -eq 'FinishAnswers asks before the action in its pane: answer there.') "$($script:actions.Notice)"
$null = Invoke-ReviewKeys $paneData $script:actions @(0x1B)
Assert-Test 'cancel: Esc again tells to answer no there' ($script:actions.Notice -eq 'FinishAnswers asks before the action in its pane: answer no there.') "$($script:actions.Notice)"
$script:actions.StartedAt = $null
$script:actions.LastStart = $null
$script:actions.CancelToken = $null
$script:actions.Notice = 'before'
$null = Invoke-ReviewKeys $paneData $script:actions @(0x1B)
Assert-Test 'cancel: Esc without a start of this pane does nothing' ($script:actions.Notice -eq 'before' -and -not $script:actions.Pending) "$($script:actions.Notice)"
$script:actions.Notice = $null
Remove-Item -LiteralPath $cancelFile, $startFile -ErrorAction SilentlyContinue
$script:actions = New-ReviewActions $questionsFolder
Start-ReviewStep $paneData $script:actions ([pscustomobject]@{ Kind = 'finish'; Arguments = @($questionsFolder, '-Agent', 'Codex', '-Action', 'Pass', '-Pause') })
$wt = $script:wtArguments -join ' '
Assert-Test 'finish pane: a step of a review without Script starts FinishReview' ($script:wtName -eq 'FinishReview' -and $wt.Contains("$(Join-Path $testScripts 'FinishReview.ps1') $questionsFolder -Agent Codex -Action Pass -Pause ; swap-pane up") -and $script:actions.Notice -eq 'FinishReview: Pass in the pane below: it starts 5 s after its plan, Esc cancels') "$($script:wtName) :: $wt :: $($script:actions.Notice)"
# A ';' in an argument: wt gets it escaped, and Rex gets the command as it is.
function Open-RexFinishPane { param($Terminal, $Label, $Directory, $Command) $script:rexCommand = @($Command); $script:rexLabel = $Label }
$paneData.terminal = 'wt.exe'
Open-FinishPane $paneData 'FinishReview.ps1' @('a;b')
$escaped = $script:wtArguments -contains 'a\;b'
$script:wtArguments = $null
$paneData.terminal = 'rex.exe'
Open-FinishPane $paneData 'FinishReview.ps1' @('a;b')
Assert-Test 'finish pane: in Rex without wt and without escapes' ($escaped -and $null -eq $script:wtArguments -and $script:rexLabel -eq 'FinishReview' -and ($script:rexCommand -join '|') -ceq "pwsh.exe|-NoLogo|-NoProfile|-File|$(Join-Path $testScripts 'FinishReview.ps1')|a;b") "$escaped $($script:rexCommand -join '|')"
$script:tabRows = 27
$problem = try { Open-FinishPane $paneData 'FinishReview.ps1' @('x'); '' } catch { $_.Exception.Message }
Assert-Test 'finish pane: Rex needs more rows' ($problem -eq 'the tab has less than 20 rows under this pane') $problem
$script:tabRows = 40
$paneData.terminal = 'wt.exe'

# The pane of the last action stays open with its result (Finish.pane.lock): the key of the answers does nothing, and
# tells why.
$script:wtArguments = $null
$script:actions = New-AnswerActions $questionsFolder
$held = [IO.File]::Open((Join-Path $questionsFolder $reviewPaneLockName), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
try {
	$null = Update-PaneActions $script:actions -Now
	$step = Invoke-PaneKey $script:actions 0x44
	$waits = (Get-PartsText (Get-AnswerResultParts $script:actions)).EndsWith(" · $reviewPaneWaits")
	$gray = @(Get-AnswerActionParts $script:actions | Where-Object { $_.Action -eq 'Complete' })[0].Style -eq '90;48;5;236'
} finally { $held.Dispose() }
Assert-Test 'finish pane: no key of the answers while the pane of the last action waits for its key' ($null -eq $step -and $waits -and $gray -and $script:actions.Notice -eq $reviewPaneOpenNotice) "$($script:actions.Notice)"
$null = Update-PaneActions $script:actions -Now
Assert-Test 'finish pane: the end of the pane ends its notice' (-not $script:actions.PaneOpen -and $script:actions.SeenPane -and -not $script:actions.Notice) "$($script:actions.Notice)"
Complete-Test
