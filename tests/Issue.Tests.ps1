# Issue.ps1: the task of an incident that goes into work with TakeTask -Start (the first task that can start, your
# suspended task, a task in work, no task, -NoStart, a failure of TakeTask, no context, a work item), the lines of the
# task and of the escalation in the prompts, a triage (-Task: the job of the task, TakeTask -Start on the task, the
# title, the prompts of the triage, also in a folder with a ' in its name, the folder of FinishTriage, no question for
# the request, the request of -Text, and the tasks and the arguments that Issue refuses), and new issues whose names have special characters (the folder, the state, the
# prompts, the title of the tab and the arguments of Windows Terminal, the scripts of the panes, the search again by the
# name), and the names that Issue refuses. The color of the tab is #C43335, or the key issue of [tabColors]. A scratch
# copy of the scripts, whose child scripts that reach ediProd or GitHub (GetContext.ps1, TakeTask.ps1, and others) stop
# with an error. A wrapper script in the root of the test dot-sources the barrier (TestBarrier.ps1), sets global aliases
# for Get-TerminalProgram (a path that nothing starts), Invoke-OwnTabCommand (it records the title and the arguments of
# the division of the tab), New-AgentCodexSession, Save-JobContext (a scratch context.json of the test, or none),
# Invoke-TakeTaskStart (the exit code and the output that the test gives), and the ediProd session and task of
# Read-TriageTask (the type, the status, and the job that the test gives), and runs the copy of Issue.ps1 with -NoLogin.
# The stubs record their calls in ISSUE_LOG. The workspaces and ~\ediProd.toml are scratch files of the root. Issue
# checks that claude and codex are on PATH, but starts neither: the panes do not run.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'Issue'
$environment = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
$contextFolder = Join-Path $root 'ctx'
$null = New-Item -ItemType Directory -Force $contextFolder
$config = Join-Path $root 'ediProd.toml'
Set-Content -LiteralPath $config -Value 'staff = "AEM"' -Encoding utf8
$wrapper = Join-Path $root 'wrapper.ps1'
# The barrier comes right after the param block, which must be the first statement of the wrapper.
$wrapperText = @'
param([Parameter(Position = 0)][string]$Source, [string]$Task, [string]$Name, [string]$Text, [switch]$Fresh, [switch]$NoContext, [switch]$NoStart, [switch]$NoLogin, [string]$Root, [string]$ConfigFile)
. '<barrier>'
# Runs the scratch copy of Issue.ps1 with stubs after the barrier: the terminal, the division of the tab, the Codex
# session, GetContext, and TakeTask -Start. The values come from environment variables of the test; the stubs record
# their calls in ISSUE_LOG. An alias comes before a function of the script with the same name, and a later alias of the
# barrier's name wins.
$ErrorActionPreference = 'Stop'
function global:Write-TestLog { param([string]$Text) Add-Content -LiteralPath $env:ISSUE_LOG -Value $Text -Encoding utf8 }
function global:Get-TestTerminal { 'C:\test\wt.exe' }
function global:Invoke-TestOwnTab {
	param([string]$Terminal, [string]$Title, [string[]]$Arguments, [string]$Name, [scriptblock]$Waiting)
	Write-TestLog "Tab $Title"
	Write-TestLog ('ARGS ' + (ConvertTo-Json -Compress -InputObject @($Arguments)))
	[pscustomobject]@{ Code = 0; Output = @() }
}
function global:New-TestCodexSession { param([string]$Directory, [string]$Name, [string]$ForkFrom) Write-TestLog "CodexSession $Directory"; [pscustomobject]@{ id = '0a0a0a0a-1111-2222-3333-444444444444'; forked = $false; error = $null } }
function global:Save-TestContext {
	param([string]$Value)
	Write-TestLog "GetContext $Value"
	if (-not $env:ISSUE_CONTEXT) { return $null }
	[pscustomobject]@{ Folder = $env:ISSUE_CONTEXT; Number = $env:ISSUE_JOB; Key = '438bd689-2e81-4084-bc8c-de5bbc394918'; Title = 'SCOM alert'; Link = "https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/SupportIncident/$($env:ISSUE_JOB)" }
}
function global:Invoke-TestTakeTaskStart {
	param([string]$TaskId)
	Write-TestLog "TakeTaskStart $TaskId"
	[pscustomobject]@{ Code = [int]$env:ISSUE_TT_CODE; Output = @($env:ISSUE_TT_OUTPUT) }
}
Set-Alias Get-TerminalProgram Get-TestTerminal -Scope Global
Set-Alias Invoke-OwnTabCommand Invoke-TestOwnTab -Scope Global
Set-Alias New-AgentCodexSession New-TestCodexSession -Scope Global
Set-Alias Save-JobContext Save-TestContext -Scope Global
Set-Alias Invoke-TakeTaskStart Invoke-TestTakeTaskStart -Scope Global
function global:Open-TestPaveSession { param([string]$Command, [switch]$NoLogin) [pscustomobject]@{ Test = $true } }
function global:Close-TestPaveSession { param($Session) }
function global:Get-TestTriageTask {
	param($Session, [string]$TaskId)
	Write-TestLog "TriageTask $TaskId"
	[pscustomobject]@{ P9_PK = $TaskId; P9_Description = 'Triage'; P9_Type = $env:ISSUE_TRI_TYPE; P9_Sequence = 5; P9_Status = $env:ISSUE_TRI_STATUS; P9_GS_NKAssignedStaffMember = ''; P9_FH_ProcessHeader = 'b1a6c5a1-0000-4000-8000-000000000001'; P9_ParentID = 'job-1' }
}
function global:Get-TestWorkflowJob { param($Session, $WorkflowId, $JobId) $env:ISSUE_TRI_JOB }
Set-Alias Open-PaveTaskSession Open-TestPaveSession -Scope Global
Set-Alias Close-GlowSession Close-TestPaveSession -Scope Global
Set-Alias Get-PaveReviewTask Get-TestTriageTask -Scope Global
Set-Alias Get-PaveWorkflowJob Get-TestWorkflowJob -Scope Global
$named = @{} + $PSBoundParameters
# Issue ends with exit 0, and its trap with exit 1.
& (Join-Path $PSScriptRoot 'scripts\Issue.ps1') @named
exit $LASTEXITCODE
'@
Set-Content -LiteralPath $wrapper -Value $wrapperText.Replace('<barrier>', $testBarrier.Replace("'", "''")) -Encoding utf8
$env:ISSUE_LOG = Join-Path $root 'log.txt'

# Makes a scratch workspace of issues with an AGENTS.md, and returns its path.
function New-Workspace {
	param([string]$Name)
	$path = Join-Path $root $Name
	$null = New-Item -ItemType Directory -Force $path
	Set-Content -LiteralPath (Join-Path $path 'AGENTS.md') -Value '# Test workspace' -Encoding utf8
	$path
}

# Runs Issue with -NoLogin in a workspace, with the answer as redirected input: an empty line by default. Returns the
# exit code, the output
# without the control sequences, the log of the stubs as text and as lines, the arguments of the division of the tab and
# the scripts of its panes, and the prompts of Codex (the start file .left) and of Claude (.right).
function Invoke-Issue {
	param([string]$Workspace, [string[]]$Arguments, [string]$Answer = '')
	Remove-Item -LiteralPath $env:ISSUE_LOG -ErrorAction SilentlyContinue
	Get-ChildItem -LiteralPath $environment.Tmp -Filter 'issue-*' -File | Remove-Item
	# AllowQuestions: Issue reads the answer to its question (the request) from the redirected input.
	$run = Invoke-TestScript -Script $wrapper -Arguments (@($Arguments) + @('-Root', $Workspace, '-ConfigFile', $config, '-NoLogin')) -InputLines $Answer -AllowQuestions
	$lines = @(if (Test-Path -LiteralPath $env:ISSUE_LOG) { [IO.File]::ReadAllLines($env:ISSUE_LOG) })
	$argsLine = @($lines | Where-Object { $_.StartsWith('ARGS ') })[0]
	$wtArgs = if ($argsLine) { @(ConvertFrom-Json $argsLine.Substring(5)) } else { @() }
	$left = Get-ChildItem -LiteralPath $environment.Tmp -Filter 'issue-*.left' -File | Select-Object -First 1
	$right = Get-ChildItem -LiteralPath $environment.Tmp -Filter 'issue-*.right' -File | Select-Object -First 1
	[pscustomobject]@{
		Code = $run.Code; Text = $run.Text
		Log = $lines -join "`n"; LogLines = $lines; WtArgs = $wtArgs; Scripts = @(Get-TestPaneScripts $wtArgs)
		Codex = $(if ($left) { [IO.File]::ReadAllText($left.FullName) } else { '' }); Claude = $(if ($right) { [IO.File]::ReadAllText($right.FullName) } else { '' })
	}
}

# ---- The task of an incident ----

$workspace = New-Workspace 'ws'
$env:ISSUE_CONTEXT = $contextFolder
$tri = 'ef7a4ac5-7ee4-4507-911d-9ba1dd00ee7d'
$inv = 'a938f690-a85b-4aaa-af5e-877768604f30'
# Writes context.json of the incident with the tasks of its workflow.
function Set-Context {
	param([object[]]$Tasks)
	$items = @([ordered]@{ key = '1b3b3e15-0b12-4139-9a9b-edd7573d1f67'; title = 'Support'; tasks = @($Tasks) })
	[IO.File]::WriteAllText((Join-Path $contextFolder 'context.json'), (ConvertTo-Json @{ job = @{ number = 'CS02529248' }; workflows = @{ items = $items } } -Depth 8))
}
function New-Task { param([string]$Key, [int]$Sequence, [string]$Type, [string]$Description, [string]$Status, [bool]$Startable, [string]$Assignee) [ordered]@{ key = $Key; sequence = $Sequence; type = $Type; description = $Description; status = $Status; startable = $Startable; assignee = $(if ($Assignee) { $Assignee }) } }
# Runs Issue for a job in a clean workspace, with the result of the stub of TakeTask -Start.
function Invoke-IncidentIssue {
	param([string[]]$Arguments, [string]$Job = 'CS02529248', [int]$TakeCode = 0, [string]$TakeOutput = 'TakeTask assigned the task to AEM and started it: the task is in work (WRK).')
	Get-ChildItem -LiteralPath $workspace -Directory | Remove-Item -Recurse -Force
	$env:ISSUE_JOB = $Job
	$env:ISSUE_TT_CODE = "$TakeCode"
	$env:ISSUE_TT_OUTPUT = $TakeOutput
	Invoke-Issue $workspace (@($Job) + @($Arguments))
}

$case = 'new'
Set-Context @((New-Task $tri 5 'TRI' 'Triage' 'ASN' $true), (New-Task $inv 10 'INV' 'Support Investigation' 'ASN' $false))
$r = Invoke-IncidentIssue @()
Assert-Test "$case`: exit 0" ($r.Code -eq 0) $r.Text
Assert-Test "$case`: TakeTask -Start on the triage task" ($r.Log -match "TakeTaskStart $tri" -and $r.Log -notmatch "TakeTaskStart $inv") $r.Log
Assert-Test "$case`: TakeTask after GetContext, before the tab" ($r.Log.IndexOf('GetContext') -ge 0 -and $r.Log.IndexOf('GetContext') -lt $r.Log.IndexOf('TakeTaskStart') -and $r.Log.IndexOf('TakeTaskStart') -lt $r.Log.IndexOf('Tab ')) $r.Log
Assert-Test "$case`: the Codex prompt has the task and the escalation" ($r.Codex -match 'Issue взял в работу задачу инцидента 5 Triage \(TRI\)' -and $r.Codex -match 'TakeTask сам не запускай' -and $r.Codex -match 'эскалацию инцидента в дефект вместе с заметкой' -and $r.Codex -match 'Заметку пиши в' -and $r.Codex -match 'escalation\.md' -and $r.Codex -match 'дам номер нового WI одному из вас' -and $r.Codex -match 'разбивает работу на workflow') $r.Codex
Assert-Test "$case`: the Claude prompt has the escalation of Claude" ($r.Claude -match 'Issue взял в работу задачу инцидента 5 Triage' -and $r.Claude -match 'Заметку пишет Codex в' -and $r.Claude -match 'ты её проверяешь' -and $r.Claude -match 'номер WI — моё «да»' -and $r.Claude -notmatch 'Эскалацию в ediProd') $r.Claude
Assert-Test "$case`: the prompts have no placeholders" ($r.Codex -and $r.Claude -and -not (Test-TestPlaceholders $r.Codex) -and -not (Test-TestPlaceholders $r.Claude)) "$($r.Codex)`n$($r.Claude)"
Assert-Test "$case`: the top pane names the task" ($r.Text -match 'Task\s+5 Triage \(TRI\), in work') $r.Text
Assert-Test "$case`: the panes have the default color of Issue" ((@($r.WtArgs) -join ' ') -match '--tabColor #C43335( |$)' -and (@($r.WtArgs) -join ' ') -notmatch '--tabColor #(?!C43335)') (@($r.WtArgs) -join ' ')

$case = 'tab color'
# The key issue of [tabColors] gives the color of the tab.
Set-Content -LiteralPath $config -Value "staff = `"AEM`"`n`n[tabColors]`nissue = `"#123abc`"" -Encoding utf8
$r = Invoke-IncidentIssue @()
Set-Content -LiteralPath $config -Value 'staff = "AEM"' -Encoding utf8
Assert-Test "$case`: the panes have the color of the key issue" ($r.Code -eq 0 -and (@($r.WtArgs) -join ' ') -match '--tabColor #123ABC( |$)' -and (@($r.WtArgs) -join ' ') -notmatch '--tabColor #(?!123ABC)') "$($r.Text)`n$(@($r.WtArgs) -join ' ')"

$case = 'suspended'
# Your suspended task resumes before the first task that can start.
Set-Context @((New-Task $tri 5 'TRI' 'Triage' 'ASN' $true), (New-Task $inv 10 'INV' 'Support Investigation' 'SUS' $false 'AEM'))
$r = Invoke-IncidentIssue @() -TakeOutput 'TakeTask resumed the task of AEM: the task is in work (WRK).'
Assert-Test "$case`: resumes your task" ($r.Code -eq 0 -and $r.Log -match "TakeTaskStart $inv" -and $r.Log -notmatch "TakeTaskStart $tri") $r.Log

$case = 'working'
# A task in work: no change.
Set-Context @((New-Task $tri 5 'TRI' 'Triage' 'WRK' $true 'XYZ'), (New-Task $inv 10 'INV' 'Support Investigation' 'ASN' $false))
$r = Invoke-IncidentIssue @()
Assert-Test "$case`: no TakeTask" ($r.Code -eq 0 -and $r.Log -notmatch 'TakeTaskStart') $r.Log
Assert-Test "$case`: the prompt and the pane" ($r.Codex -match 'Задача инцидента 5 Triage \(TRI\) уже в работе у XYZ' -and $r.Text -match 'Task\s+5 Triage \(TRI\), in work of XYZ') "$($r.Codex)`n$($r.Text)"

$case = 'none'
# The tasks of other people, and closed tasks: none can go into work.
Set-Context @((New-Task $tri 5 'TRI' 'Triage' 'CLS' $false), (New-Task $inv 10 'INV' 'Support Investigation' 'ASN' $true 'XYZ'))
$r = Invoke-IncidentIssue @()
Assert-Test "$case`: no TakeTask, a notice" ($r.Code -eq 0 -and $r.Log -notmatch 'TakeTaskStart' -and $r.Text -match 'has no open task that can go into work' -and $r.Codex -match 'нет открытой задачи') "$($r.Text)`n$($r.Codex)"

$case = 'nostart'
Set-Context @((New-Task $tri 5 'TRI' 'Triage' 'ASN' $true))
$r = Invoke-IncidentIssue @('-NoStart')
Assert-Test "$case`: no TakeTask" ($r.Code -eq 0 -and $r.Log -notmatch 'TakeTaskStart' -and $r.Codex -match 'я дал `-NoStart`' -and $r.Text -match 'Task\s+not started: -NoStart') "$($r.Codex)`n$($r.Text)"

$case = 'failure'
# TakeTask fails: Issue continues and tells.
$r = Invoke-IncidentIssue @() -TakeCode 1 -TakeOutput 'TakeTask: ediProd did not do the action ''start'' (HTTP 400).'
Assert-Test "$case`: Issue continues" ($r.Code -eq 0 -and $r.Text -match 'TakeTask could not put the task 5 Triage \(TRI\) into work \(exit code 1\)' -and $r.Codex -match 'Issue не смог взять в работу задачу инцидента 5 Triage' -and $r.Codex -match 'Скажи мне об этом') "$($r.Text)`n$($r.Codex)"

$case = 'no context'
# No context: the agents take the task.
$env:ISSUE_CONTEXT = ''
$r = Invoke-IncidentIssue @()
Assert-Test "$case`: the prompt tells the agents" ($r.Code -eq 0 -and $r.Log -notmatch 'TakeTaskStart' -and $r.Codex -match 'TakeTask <ключ задачи> -Start -NoLogin') "$($r.Log)`n$($r.Codex)"
$env:ISSUE_CONTEXT = $contextFolder

$case = 'work item'
# A work item: no task and no lines of the escalation.
Set-Context @((New-Task $tri 5 'COD' 'Coding' 'ASN' $true))
$r = Invoke-IncidentIssue @() -Job 'WI01161703'
Assert-Test "$case`: no TakeTask, no lines" ($r.Code -eq 0 -and $r.Codex -and $r.Log -notmatch 'TakeTaskStart' -and $r.Codex -notmatch 'эскалац' -and $r.Codex -notmatch 'TakeTask' -and $r.Text -notmatch 'Task\s') "$($r.Text)`n$($r.Codex)"

$case = 'continue template'
# A session that continues gets the lines too.
$template = [IO.File]::ReadAllText((Join-Path $copy 'Prompts\Continue issue.md'))
Assert-Test "$case`: has the lines of the task and of the escalation" ($template -match '\{TASK\}' -and $template -match '\{ESCALATION\}') $template

# ---- A triage ----

$case = 'triage'
# Issue -Task with the link of the task: the job of the task is the source, and TakeTask -Start puts that task into
# work.
$env:ISSUE_TRI_TYPE = 'TRI'
$env:ISSUE_TRI_STATUS = 'ASN'
$env:ISSUE_TRI_JOB = 'cs02529248'
# Runs Issue with -Task in a clean workspace; TakeTask -Start succeeds.
function Invoke-TriageIssue {
	param([string[]]$Arguments, [string]$Answer = '')
	Get-ChildItem -LiteralPath $workspace -Directory | Remove-Item -Recurse -Force
	$env:ISSUE_JOB = 'CS02529248'
	$env:ISSUE_TT_CODE = '0'
	$env:ISSUE_TT_OUTPUT = 'TakeTask assigned the task to AEM and started it: the task is in work (WRK).'
	Invoke-Issue $workspace $Arguments -Answer $Answer
}
# Without -Task, Issue would put the investigation task into work: the triage task cannot start, as context.json tells.
Set-Context @((New-Task $tri 5 'TRI' 'Triage' 'ASN' $false), (New-Task $inv 10 'INV' 'Support Investigation' 'ASN' $true))
$r = Invoke-TriageIssue @('-Task', "https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/ProcessTaskForJob/$($tri.ToUpperInvariant())?lang=en-gb")
$issueFolder = Join-Path $workspace 'CS02529248'
$state = if (Test-Path -LiteralPath (Join-Path $issueFolder '.issue.json')) { Get-Content -Raw (Join-Path $issueFolder '.issue.json') | ConvertFrom-Json }
Assert-Test "$case`: exit 0, the task, its job, then TakeTask -Start on it" ($r.Code -eq 0 -and $r.Log -match "TriageTask $tri" -and $r.Log -match 'GetContext CS02529248' -and $r.Log -match "TakeTaskStart $tri" -and $r.Log -notmatch "TakeTaskStart $inv" -and $r.Log.IndexOf('TriageTask') -lt $r.Log.IndexOf('GetContext')) "$($r.Text)`n$($r.Log)"
Assert-Test "$case`: the title of the tab" ($r.Log -match "Tab CS02529248 $([char]0x2014) Triage") $r.Log
Assert-Test "$case`: the Codex prompt has the triage" ($r.Codex -match 'Это триаж: задача 5 Triage \(TRI, ключ `ef7a4ac5-7ee4-4507-911d-9ba1dd00ee7d`\)' -and $r.Codex -match 'напиши `[^`]*[\\/]CS02529248[\\/]triage\.md`, затем `[^`]*[\\/]CS02529248[\\/]triage\.json`' -and $r.Codex -match "FinishTriage\.ps1' '[^']*CS02529248' -Task $tri -Check" -and $r.Codex -match 'проведи триаж инцидента' -and $r.Codex -match 'эскалац') $r.Codex
Assert-Test "$case`: the Claude prompt has the check of Claude" ($r.Claude -match 'Это триаж' -and $r.Claude -match 'Codex пишет `[^`]*triage\.md` и `[^`]*triage\.json`, ты проверяешь оба файла') $r.Claude
Assert-Test "$case`: the prompts have no placeholders" ($r.Codex -and $r.Claude -and -not (Test-TestPlaceholders $r.Codex) -and -not (Test-TestPlaceholders $r.Claude)) "$($r.Codex)`n$($r.Claude)"
Assert-Test "$case`: the folder of FinishTriage, and the triage task in the record of the start" ((Test-Path -LiteralPath (Join-Path $issueFolder '.triage') -PathType Container) -and @($state.starts)[-1].triage -eq $tri) "$(ConvertTo-Json $state -Depth 5)"

$case = 'triage in a named folder'
# The issue of the job is in a folder whose name has a ': the check command of the prompts quotes it.
Get-ChildItem -LiteralPath $workspace -Directory | Remove-Item -Recurse -Force
$named = Join-Path $workspace "Customer's EDI stuck"
$null = New-Item -ItemType Directory -Force $named
Set-Content -LiteralPath (Join-Path $named 'issue.md') -Value "# Customer's EDI stuck`n`nThe incident CS02529248." -Encoding utf8
$r = Invoke-Issue $workspace @('-Task', $tri)
Assert-Test "$case`: the folder in the check command" ($r.Code -eq 0 -and $r.Codex -match "FinishTriage\.ps1' '[^']*[\\/]Customer(?:''|'\\'')s EDI stuck' -Task $tri -Check") "$($r.Text)`n$($r.Codex)"
Assert-Test "$case`: an issue with files gets the request of the triage" ($r.Codex -match 'Что нужно: проведи триаж инцидента' -and $r.Codex -match 'По issue уже шла работа') "$($r.Text)`n$($r.Codex)"

$case = 'triage without a question'
# An issue asks what the agents must do, and takes the answer as the request. A triage does not ask: it does not read
# the answer, and its request is the triage.
$r = Invoke-TriageIssue @('CS02529248') -Answer 'Find the cause of the alert'
Assert-Test "$case`: an issue takes the answer as the request" ($r.Code -eq 0 -and $r.Codex -match 'Что нужно: Find the cause of the alert' -and $r.Codex -notmatch 'Это триаж') "$($r.Text)`n$($r.Codex)"
$r = Invoke-TriageIssue @('-Task', $tri) -Answer 'Find the cause of the alert'
Assert-Test "$case`: a triage does not take the answer" ($r.Code -eq 0 -and $r.Codex -match 'Что нужно: проведи триаж инцидента' -and $r.Codex -notmatch 'Find the cause of the alert' -and $r.Claude -notmatch 'Find the cause of the alert') "$($r.Text)`n$($r.Codex)"

$case = 'triage with -Text'
# -Text gives the agents another request: the lines of the triage stay.
$r = Invoke-TriageIssue @('-Task', $tri, '-Text', 'Проверь очередь сообщений')
Assert-Test "$case`: the request of -Text, with the triage" ($r.Code -eq 0 -and $r.Codex -match 'Что нужно: Проверь очередь сообщений' -and $r.Codex -notmatch 'проведи триаж инцидента' -and $r.Codex -match 'Это триаж' -and $r.Claude -match 'Что нужно: Проверь очередь сообщений') "$($r.Text)`n$($r.Codex)"

$case = 'triage refusals'
# A task of another type, a closed task, and arguments that do not go with -Task: Issue stops before the tab.
$env:ISSUE_TRI_TYPE = 'INV'
$r = Invoke-TriageIssue @('-Task', $tri)
Assert-Test "$case`: another type" ($r.Code -eq 1 -and $r.Text -match 'has the type INV, not TRI' -and $r.Log -notmatch 'TakeTaskStart|Tab ') "$($r.Text)`n$($r.Log)"
$env:ISSUE_TRI_TYPE = 'TRI'
$env:ISSUE_TRI_STATUS = 'CLS'
$r = Invoke-TriageIssue @('-Task', $tri)
Assert-Test "$case`: a closed task" ($r.Code -eq 1 -and $r.Text -match 'is closed \(CLS\): continue the work on the incident with Issue CS02529248' -and $r.Log -notmatch 'TakeTaskStart|Tab ') "$($r.Text)`n$($r.Log)"
$env:ISSUE_TRI_STATUS = 'ASN'
$r = Invoke-TriageIssue @('WI01161703', '-Task', $tri)
Assert-Test "$case`: a source of another job" ($r.Code -eq 1 -and $r.Text -match 'is a task of CS02529248, not of WI01161703' -and $r.Log -notmatch 'TakeTaskStart|Tab ') "$($r.Text)`n$($r.Log)"
$r = Invoke-TriageIssue @('-Task', $tri, '-Name', 'Alert')
Assert-Test "$case`: -Name" ($r.Code -eq 1 -and $r.Text -match 'give no -Name' -and $r.Log -notmatch 'TriageTask') "$($r.Text)`n$($r.Log)"
$r = Invoke-TriageIssue @('-Task', 'triage')
Assert-Test "$case`: not a task" ($r.Code -eq 1 -and $r.Text -match "'triage' is not the key or the ediProd link of a task" -and $r.Log -notmatch 'TriageTask') "$($r.Text)`n$($r.Log)"



$workspace = New-Workspace 'ws-names'
$env:ISSUE_CONTEXT = ''
$dash = [char]0x2014
$link = 'https://teams.microsoft.com/l/message/19:abc@thread.tacv2/1731658867000?tenantId=1&parentMessageId=1731658867000'
foreach ($item in @(
	@{ Name = 'Timeouts [CW] & DAT (prod) 50% #2'; Arguments = @() },
	@{ Name = "Sasha's issue, v1.2; retry"; Arguments = @($link) },
	@{ Name = 'Ошибка выгрузки ТД — prod {x}'; Arguments = @() },
	@{ Name = 'Cost $HOME and $(Get-Date) @ 100%'; Arguments = @() }
)) {
	$name = $item.Name
	$r = Invoke-Issue $workspace (@($item.Arguments) + @('-Name', $name, '-Text', 'Разберись'))
	$folder = Join-Path $workspace $name
	Assert-Test "[$name] exit 0" ($r.Code -eq 0) $r.Text
	Assert-Test "[$name] the folder with the exact name" (Test-Path -LiteralPath $folder -PathType Container) (@(Get-ChildItem -LiteralPath $workspace -Directory | ForEach-Object Name) -join ' | ')
	$state = if (Test-Path -LiteralPath (Join-Path $folder '.issue.json')) { [IO.File]::ReadAllText((Join-Path $folder '.issue.json')) | ConvertFrom-Json }
	Assert-Test "[$name] the name in the state" ($state.name -eq $name) "$($state.name)"
	$comm = ".Comm_$($name -replace ' ', '-')_Codex.md"
	Assert-Test "[$name] the prompts: the name, the folder, the exchange file, no placeholders" ($r.Codex.Contains($name) -and $r.Codex.Contains($folder) -and $r.Codex.Contains($comm) -and $r.Claude.Contains($name) -and -not (Test-TestPlaceholders $r.Codex) -and -not (Test-TestPlaceholders $r.Claude)) $r.Codex
	Assert-Test "[$name] the title of the tab" (@($r.LogLines | Where-Object { $_ -eq "Tab $name $dash Issue" }).Count -eq 1) $r.Log
	$titles = @(for ($i = 0; $i -lt $r.WtArgs.Count - 1; $i++) { if ($r.WtArgs[$i] -eq '--title') { $r.WtArgs[$i + 1] } })
	Assert-Test "[$name] the title for wt escapes ;" ($titles.Count -eq 2 -and $titles[0] -eq "$($name.Replace(';', '\;')) $dash Issue") ($titles -join ' | ')
	# The scripts of the panes parse, and the Claude pane names its session with the title.
	$errors = @(foreach ($script in $r.Scripts) { Get-TestParseErrors $script })
	Assert-Test "[$name] the scripts of the panes parse" ($r.Scripts.Count -eq 2 -and -not $errors.Count) "$($r.Scripts.Count) scripts; $($errors -join '; ')"
	$claudeScript = @($r.Scripts | Where-Object { $_ -match "'--chrome'" })[0]
	$quoted = "'$("$name $dash Issue".Replace("'", "''"))'"
	Assert-Test "[$name] the name of the Claude session is quoted" ($claudeScript -and $claudeScript.Contains("'-n', $quoted")) $claudeScript
	# Issue finds the issue again by the name of its folder.
	$again = Invoke-Issue $workspace @($name, '-Name', '', '-Text', 'Разберись')
	Assert-Test "[$name] found again by its name" ($again.Code -eq 0 -and $again.Text -notmatch '\(new\)' -and $again.Text -match [regex]::Escape("Issue: $name in")) $again.Text
}

# The names that Issue refuses, with the reason (Test-IssueName).
$characters = 'Issue: Do not use the characters < > : " / \ | ? *, the backtick, and control characters'
foreach ($item in @(
	@{ Name = 'Cost $env:PATH'; Reason = $characters },
	@{ Name = 'a: b'; Reason = $characters },
	@{ Name = 'CS02520185'; Reason = 'Issue: CS02520185 names an ediProd job: give it as the source, without -Name.' },
	@{ Name = '.hidden'; Reason = 'Issue: Do not start or end the name with a dot.' },
	@{ Name = 'NUL'; Reason = 'Issue: NUL is a device name of Windows: give another name.' },
	@{ Name = 'say `hi`'; Reason = $characters }
)) {
	$bad = $item.Name
	$r = Invoke-Issue $workspace @('-Name', $bad, '-Text', 'Разберись')
	Assert-Test "[$bad] refused: exit 1, «$($item.Reason)»" ($r.Code -eq 1 -and $r.Text.Contains($item.Reason) -and -not (Test-Path -LiteralPath (Join-Path $workspace $bad))) "exit $($r.Code) :: $($r.Text)"
}

Complete-Test
