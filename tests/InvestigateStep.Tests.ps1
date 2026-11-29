# The phases of Common\InvestigateStep.ps1 for both agents: the scope with an objection, the findings, their check, the
# report with the questions to colleagues, and a change of the report after the agreement. Also the requests of Codex to
# the browser and the hooks of Common\InvestigateHook.ps1: a request comes to Claude once, a stop without an answer
# keeps Claude working, the messages of the user go into UserPrompts.md, and a change of a clone gets a deny.
# A scratch copy of the step, the hook, and Common\AgentState.ps1, and a scratch folder of an investigation. The hook of
# the copy reports an error with exit code 3 instead of exit code 0, so that a check of an empty answer cannot pass after
# an error. The hook gets its events on standard input, as from Claude. The step and the hook read and write only the
# folder of the investigation; the path of the clone is a text in the root, and nothing else runs.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'InvestigateStep'
$null = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts') -Paths 'Common\InvestigateStep.ps1', 'Common\InvestigateHook.ps1', 'Common\AgentState.ps1'
$step = Join-Path $copy 'Common\InvestigateStep.ps1'
$hook = Join-Path $copy 'Common\InvestigateHook.ps1'
$folder = Join-Path $root 'WI01152957_Test\Investigation\Capture'
$clone = Join-Path $root 'clone'
$null = New-Item -ItemType Directory -Force $folder, $clone

Set-TestHookErrors $hook

$state = [ordered]@{
	schemaVersion = 1; kind = 'investigation'; name = 'Capture Codex skill usage (WI01152957)'; title = 'WI01152957 — Investigation: Capture'
	reportTitle = 'Investigation: Capture Codex skill usage (WI01152957)'; job = 'WI01152957'; jobTitle = 'Test'; jobLink = 'https://x'
	workflow = [ordered]@{ key = 'e4ada35c-745e-4579-ad6b-a3fbbfe4fc96'; title = 'Capture Codex skill usage' }
	coverage = 'workflow'; codingWorkflows = @([ordered]@{ key = 'e4ada35c-745e-4579-ad6b-a3fbbfe4fc96'; title = 'Capture Codex skill usage' }, [ordered]@{ key = 'abdaf75a'; title = 'Install Codex hooks' })
	repositories = @([ordered]@{ name = 'Clone'; repository = 'WiseTechGlobal/Clone'; path = $clone; mode = 'main'; ref = 'HEAD' })
	phase = 'scope'; round = 1; tasks = @([ordered]@{ key = 't1'; type = 'INV'; title = 'Investigation'; url = 'https://t'; round = 1 })
	sessions = [ordered]@{ Claude = 'c'; Codex = 'x' }
}
[IO.File]::WriteAllText((Join-Path $folder 'investigation.json'), (ConvertTo-Json $state -Depth 8))

# Runs a step of an agent. Returns Code, Text, and Errors.
function Invoke-Step {
	param([string]$Name, [string]$Agent, [string[]]$More)
	Invoke-TestScript $step (@($Name, '-Folder', $folder, '-Agent', $Agent) + @($More | Where-Object { $_ }))
}
# Gives an event to the hook, as Claude does. Returns Code, Out (the answer of the hook, or an empty text), and Err.
function Invoke-Hook {
	param([hashtable]$Event)
	$r = Invoke-TestScript $hook @('-Folder', $folder) -InputLines @(ConvertTo-Json $Event -Compress -Depth 5)
	[pscustomobject]@{ Code = $r.Code; Out = $r.Text; Err = $r.Errors }
}
function Get-Phase { ([IO.File]::ReadAllText((Join-Path $folder 'investigation.json')) | ConvertFrom-Json).phase }
function Write-File { param([string]$Name, [string]$Text) [IO.File]::WriteAllText((Join-Path $folder $Name), $Text) }

$r = Invoke-TestScript $hook @('-Folder', $folder) -InputLines @('not json')
Assert-Test 'the hook of the copy reports an error' ($r.Code -eq 3 -and $r.Errors -match 'HOOK ERROR') "exit $($r.Code) :: $($r.Text)"

# ---- The scope ----
$r = Invoke-Step status Codex @('-Preview')
Assert-Test 'Codex gets the text of the scope, with the other coding workflow' ($r.Code -eq 0 -and $r.Text -match 'Фаза: границы' -and $r.Text -match 'Install Codex hooks') $r.Text
Assert-Test 'a preview writes no seen mark' (-not (Test-Path -LiteralPath (Join-Path $folder '.seen-Codex'))) ''
$r = Invoke-Step status Claude
Assert-Test 'Claude waits in the scope' ($r.Text -match 'Жди напарника') $r.Text
$r = Invoke-Step scoped Codex
Assert-Test 'scoped needs Scope.md' ($r.Code -eq 1 -and $r.Text -match 'scope is missing') $r.Text
Write-File 'Scope.md' "# Scope`n- Q1"
$r = Invoke-Step scoped Codex
Assert-Test 'scoped gives revision 1' ($r.Code -eq 0 -and $r.Text -match 'Ревизия 1') $r.Text
$r = Invoke-Step scoped Codex
Assert-Test 'scoped again without a change is refused' ($r.Code -eq 1 -and $r.Text -match 'Claude has not answered revision 1 of the scope yet') $r.Text
$r = Invoke-Step agree Codex
Assert-Test 'Codex cannot agree' ($r.Code -eq 1 -and $r.Text -match 'Claude agrees or objects; Codex writes the scope and the report') $r.Text
$r = Invoke-Step status Claude
Assert-Test 'Claude gets the review of the scope' ($r.Text -match 'описал границы') $r.Text
$r = Invoke-Step object Claude
Assert-Test 'object needs the notes of the revision' ($r.Code -eq 1 -and $r.Text -match 'Ревизия 1') $r.Text
Write-File 'ScopeNotes_Claude.md' "## Ревизия 1`nAdd Q2"
$r = Invoke-Step object Claude
Assert-Test 'object answers revision 1' ($r.Code -eq 0) $r.Text
$r = Invoke-Step status Codex
Assert-Test 'Codex sees the objection' ($r.Text -match 'возразил против границ') $r.Text
$r = Invoke-Step scoped Codex @('-Final')
Assert-Test '-Final is refused before the limit of objections' ($r.Code -eq 1 -and $r.Text -match 'rounds of objections') $r.Text
Write-File 'Scope.md' "# Scope`n- Q1`n- Q2"
$r = Invoke-Step scoped Codex
Assert-Test 'scoped gives revision 2' ($r.Text -match 'Ревизия 2') $r.Text
$r = Invoke-Step agree Claude
Assert-Test 'agree starts the investigation, with the browser of Claude' ((Get-Phase) -eq 'investigate' -and $r.Text -match 'Фаза: расследование' -and $r.Text -match 'Claude in Chrome') $r.Text

# ---- The requests of Codex to the browser, and the hooks of Claude ----
$r = Invoke-Step request Codex
Assert-Test 'request needs Requests_Codex.md' ($r.Code -eq 1 -and $r.Text -match 'The file Requests_Codex.md is missing') $r.Text
Write-File 'Requests_Codex.md' "## B1 — open the Crikey page`nFind the status."
$r = Invoke-Step request Codex
Assert-Test 'request publishes B1' ($r.Code -eq 0 -and $r.Text -match 'B1') $r.Text
$h = Invoke-Hook @{ hook_event_name = 'PostToolUse'; tool_name = 'Read' }
Assert-Hook 'the hook gives B1 to Claude' $h ($h.Out -match 'additionalContext' -and $h.Out -match 'Crikey page')
$h = Invoke-Hook @{ hook_event_name = 'PostToolUse'; tool_name = 'Read' }
Assert-Hook 'the hook gives a request once' $h (-not $h.Out)
$h = Invoke-Hook @{ hook_event_name = 'PostToolUse'; tool_name = 'Read'; agent_id = 'sub' }
Assert-Hook 'a subagent gets nothing' $h (-not $h.Out)
$h = Invoke-Hook @{ hook_event_name = 'Stop'; stop_hook_active = $false }
Assert-Hook 'a stop without an answer is blocked' $h ($h.Out -match '"decision":"block"')
$h = Invoke-Hook @{ hook_event_name = 'Stop'; stop_hook_active = $true }
Assert-Hook 'the second stop of a turn passes' $h (-not $h.Out)
Write-File 'Answers_Claude.md' "## B1: status RNF`nhttps://crikey/x"
$h = Invoke-Hook @{ hook_event_name = 'Stop'; stop_hook_active = $false }
Assert-Hook 'a stop with the answer passes' $h (-not $h.Out)
$r = Invoke-Step wait Codex @('-Seconds', '1')
Assert-Test 'wait gives the answer to Codex' ($r.Text -match 'Claude ответил' -and $r.Text -match 'status RNF') $r.Text
# Codex has no findings yet: wait gives its action at once, without the answer.
$r = Invoke-Step wait Codex @('-Seconds', '1')
Assert-Test 'wait gives an answer once' ($r.Code -eq 0 -and $r.Text -match 'Фаза: расследование' -and $r.Text -notmatch 'Claude ответил') $r.Text
$h = Invoke-Hook @{ hook_event_name = 'UserPromptSubmit'; prompt = 'hello' }
Assert-Hook 'a message of the user goes into UserPrompts.md' $h ((Get-Content -Raw -LiteralPath (Join-Path $folder 'UserPrompts.md')) -match 'hello')
$h = Invoke-Hook @{ hook_event_name = 'PreToolUse'; tool_name = 'Write'; tool_input = @{ file_path = (Join-Path $clone 'src\a.cs') } }
Assert-Hook 'a write into the clone gets a deny' $h ($h.Out -match '"permissionDecision":"deny"')
$h = Invoke-Hook @{ hook_event_name = 'PreToolUse'; tool_name = 'Write'; tool_input = @{ file_path = (Join-Path $folder 'Artifacts\a.txt') } }
Assert-Hook 'a write into the folder of the investigation passes' $h (-not $h.Out)
$h = Invoke-Hook @{ hook_event_name = 'PreToolUse'; tool_name = 'Write'; tool_input = @{ file_path = "$clone-other\a.txt" } }
Assert-Hook 'a folder whose name starts with the name of the clone passes' $h (-not $h.Out)

# ---- The findings and their check ----
$r = Invoke-Step found Codex
Assert-Test 'found needs the findings' ($r.Code -eq 1 -and $r.Text -match 'The file Findings_Codex.md is missing') $r.Text
Write-File 'Findings_Codex.md' '**F1** bad form'
$r = Invoke-Step found Codex
Assert-Test 'a finding that is not a heading is refused' ($r.Code -eq 1 -and $r.Text -match 'not headings') $r.Text
Write-File 'Findings_Codex.md' "## F1 [высокая] The hook never fires`nEvidence: x.ps1:10"
$r = Invoke-Step found Codex @('-Note', 'hook never fires')
Assert-Test 'Codex gives its findings' ($r.Code -eq 0 -and (Get-Phase) -eq 'investigate') $r.Text
Write-File 'Findings_Claude.md' 'Находок нет. Nothing in Kibana.'
$r = Invoke-Step found Claude
Assert-Test 'the findings of both start the check' ((Get-Phase) -eq 'challenge' -and $r.Text -match 'перекрёстная проверка') $r.Text
$r = Invoke-Step wait Codex @('-Seconds', '1')
Assert-Test 'wait gives Codex the check of the findings of Claude' ($r.Text -match 'Findings_Claude.md') $r.Text
Write-File 'Challenge_Codex.md' 'Возражений нет.'
Write-File 'Challenge_Claude.md' '## C1 Codex F1 подтверждаю — same in log'
$r = Invoke-Step challenged Codex
Assert-Test 'Codex gives its check' ($r.Code -eq 0) $r.Text
$r = Invoke-Step challenged Claude
Assert-Test 'the checks of both start the report' ((Get-Phase) -eq 'report') $r.Text

# ---- The report ----
$r = Invoke-Step status Codex
Assert-Test 'Codex gets the text of the report with its title' ($r.Text -match 'Investigation: Capture Codex skill usage') $r.Text
Write-File 'Investigation.md' "# Investigation: Capture`n`n## Answer`nx"
Write-File 'Brief.md' 'Short.'
$r = Invoke-Step reported Codex
Assert-Test 'the report needs the line Outcome' ($r.Code -eq 1 -and $r.Text -match 'Outcome') $r.Text
Write-File 'Investigation.md' "# Investigation: Capture`nOutcome: Questions`n`n## Answer`nx"
$r = Invoke-Step reported Codex
Assert-Test 'Outcome: Questions needs the drafts of the questions' ($r.Code -eq 1 -and $r.Text -match 'Questions.md') $r.Text
Write-File 'Questions.md' "## Q1 Joseph — hook trust`nHi Joseph, quick question."
Write-File 'Brief.md' ((1..12 | ForEach-Object { "line $_" }) -join "`n")
$r = Invoke-Step reported Codex
Assert-Test 'a long brief is refused' ($r.Code -eq 1 -and $r.Text -match 'Brief.md') $r.Text
Write-File 'Brief.md' 'Outcome: questions to the owner. The hook never fires.'
$r = Invoke-Step reported Codex
Assert-Test 'reported gives revision 1 of the report' ($r.Code -eq 0) $r.Text
$r = Invoke-Step status Claude
Assert-Test 'Claude gets the review of the report, with the questions' ($r.Text -match 'написал отчёт' -and $r.Text -match 'Questions.md') $r.Text
$r = Invoke-Step agree Claude
Assert-Test 'agree ends the work' ((Get-Phase) -eq 'done' -and $r.Text -match 'Работа закончена') $r.Text
$r = Invoke-Step status Codex
Assert-Test 'Codex gets the result and the publish with -WhatIf' ($r.Text -match 'Outcome: Questions' -and $r.Text -match 'InvestigateJob.ps1.* publish .*-WhatIf') $r.Text
Write-File 'Investigation.md' "# Investigation: Capture`nOutcome: Answered`n`n## Answer`ny"
$r = Invoke-Step reported Codex
Assert-Test 'a change of the report that the user asks for stays done' ($r.Code -eq 0 -and (Get-Phase) -eq 'done' -and $r.Text -match 'Правка отчёта') $r.Text
Assert-Test 'the journal has the change of the report' ((Get-Content -Raw -LiteralPath (Join-Path $folder 'Journal.md')) -match 'правка отчёта') ''

Complete-Test
