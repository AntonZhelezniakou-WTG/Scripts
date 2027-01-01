# AspectReview.ps1 with -Continue and -Fresh: the plan of the sessions when an earlier review of the same pull request
# exists, and the stop while another tab has the same task. The review is of a pull request without a task
# (-PullRequest), so AspectReview reads nothing from ediProd; the last cases review a task through the stubs
# GetReviewTaskPR.ps1 and TakeTask.ps1 in the copy. A scratch copy of the scripts; a wrapper script loads the barrier
# and replaces the read of the pull request on GitHub (Get-GitHubPullRequestInfo), the terminal (Get-TerminalProgram),
# the sessions that other tabs run (Get-OpenAgentSessions), the path of agy (Find-AgyProgram: the third review of Gemini
# comes only with a new review), and the arguments of the panes (New-PaneArguments). That
# last stub stops AspectReview after the plan of the sessions and before the tab: the test reads the plan in the request
# file of the prompt builder. The earlier review is a run.json in Review\ of the scratch folder of the job, and its
# sessions are files in the scratch CLAUDE_CONFIG_DIR and CODEX_HOME. The input is redirected: a question gets the
# answer yes, with the note that there is no console for it. The cases of a task also check that a stop comes before
# TakeTask, that the run holds the lock file of the task and gives it the time of the run, and that the clean-up
# removes only a lock file older than 30 days. The last case reviews an aspect review task through the stub
# GetAspectTaskPR.ps1: the aspect reviews that the prompt builder gets, and the warning of a pull request that comes from
# the submission in the row of the pull requests.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'AspectReview'
$folders = Set-TestEnvironment $root
$null = Copy-TestScripts (Join-Path $root 'scripts')
# No settings file: the default colors of the tabs.
$config = Join-Path $root 'ediProd.toml'
$wrapper = Join-Path $root 'wrapper.ps1'
$stubs = @'
function global:Get-TestPullRequestInfo { param([object]$PullRequest) [pscustomobject]@{ Title = 'Fix the query'; Branch = 'AEM/fix'; Head = $env:ASR_HEAD; BaseBranch = 'master'; State = 'open'; Merged = $false; Author = 'someone' } }
# Without a terminal (ASR_NO_TERMINAL), AspectReview writes the rows of the top pane to the console. A window that a
# program in a pane of Rex opened (ASR_OTHER_CONSOLE) has no tab of its own.
function global:Get-TestTerminal { param([switch]$OwnTab) if (-not $env:ASR_NO_TERMINAL -and -not ($OwnTab -and $env:ASR_OTHER_CONSOLE)) { 'C:\fake\wt.exe' } }
# agy is there: a new review gets the role of Gemini.
function global:Find-TestAgy { 'C:\fake\agy.exe' }
Set-Alias Find-AgyProgram Find-TestAgy -Scope Global
function global:Get-TestOpenSessions { param([string[]]$Ids) @($Ids | Where-Object { $_ -and $_ -in @($env:ASR_OPEN -split ',') }) }
# The plan is ready. For a task, it also tells whether this process holds the lock file of the task (ASR_LOCK). It
# tells the command of the Claude pane and the title of the tab, which are variables of AspectReview, its caller.
function global:New-TestPaneArguments {
	$held = if ($env:ASR_LOCK) { try { [IO.File]::Open($env:ASR_LOCK, 'OpenOrCreate', 'ReadWrite', 'None').Dispose(); 'False' } catch [IO.IOException] { 'True' } } else { 'n/a' }
	throw "test: the plan is ready (lock held: $held). claude: $(@($right.Command) -join ' '); title: $title; here: $([bool]$Here);"
}
Set-Alias Get-GitHubPullRequestInfo Get-TestPullRequestInfo -Scope Global
Set-Alias Get-TerminalProgram Get-TestTerminal -Scope Global
Set-Alias Get-OpenAgentSessions Get-TestOpenSessions -Scope Global
Set-Alias New-PaneArguments New-TestPaneArguments -Scope Global
'@
Set-Content -LiteralPath $wrapper -Value (@(". '$($testBarrier.Replace("'", "''"))'", $stubs, "& (Join-Path `$PSScriptRoot 'scripts\AspectReview.ps1') @args", 'exit $LASTEXITCODE') -join "`n") -Encoding utf8

# The earlier review of the pull request, not finished, at the head aaa111, with its two sessions.
$url = 'https://github.com/WiseTechGlobal/CargoWise/pull/123'
$jobFolder = Join-Path $folders.Tmp 'ediProd.WIs\PR-CargoWise-123_Fix_the_query'
$earlier = Join-Path $jobFolder 'Review\20261201-1000_PR_review'
$null = New-Item -ItemType Directory -Force $earlier
$claude = [guid]::NewGuid().ToString()
$codex = '019a0000-0000-7000-8000-000000000001'
$run = [ordered]@{
	schemaVersion = 2; createdAt = '2026-12-01T10:00:00Z'; name = "CargoWise#123 $([char]0x2014) PR review"; mode = 'pr'; kinds = @('PR review'); task = $null; round = 1
	pullRequests = @([ordered]@{ url = $url; head = 'aaa111' })
	sessions = @([ordered]@{ agent = 'Codex'; session = $codex; start = 'new' }, [ordered]@{ agent = 'Claude'; session = $claude; start = 'new' })
}
[IO.File]::WriteAllText((Join-Path $earlier 'run.json'), (ConvertTo-Json $run -Depth 5))
$project = Join-Path $folders.Claude 'projects\C--elsewhere'
$null = New-Item -ItemType Directory -Force $project, (Join-Path $folders.Codex 'sessions\2026\12\01')
Set-Content -LiteralPath (Join-Path $project "$claude.jsonl") -Value '{}'
Set-Content -LiteralPath (Join-Path $folders.Codex "sessions\2026\12\01\rollout-2026-12-01T10-00-00-$codex.jsonl") -Value '{}'

# Runs AspectReview for the pull request with More arguments, the head of the pull request now, and the sessions that
# another tab runs. Returns Code, Text, and the Request of the prompt builder, or $null without it.
function Invoke-AspectReview {
	param([string[]]$More = @(), [string]$Head = 'aaa111', [string[]]$Open = @())
	$env:ASR_HEAD = $Head
	$env:ASR_OPEN = $Open -join ','
	Get-ChildItem -LiteralPath $folders.Tmp -Filter 'aspect-review-*' -File -ErrorAction SilentlyContinue | Remove-Item
	Push-Location -LiteralPath $root
	try {
		$r = Invoke-TestScript $wrapper (@('-PullRequest', $url, '-ConfigFile', $config, '-NoLogin') + $More) -InputLines @()
	} finally {
		Pop-Location
	}
	$file = Get-ChildItem -LiteralPath $folders.Tmp -Filter 'aspect-review-*.request.json' -File -ErrorAction SilentlyContinue | Select-Object -First 1
	$request = if ($file) { [IO.File]::ReadAllText($file.FullName) | ConvertFrom-Json }
	$r | Add-Member -NotePropertyName Request -NotePropertyValue $request -PassThru
}
# The folders of the reviews of the job.
function Get-ReviewFolders { @(Get-ChildItem -LiteralPath (Join-Path $jobFolder 'Review') -Directory | ForEach-Object Name) }
# Whether the run stopped at the stub after the plan.
function Test-PlanReady { param([object]$Run) $Run.Code -eq 1 -and $Run.Text -match 'test: the plan is ready' -and $Run.Request }
function Get-Starts { param([object]$Request) (@($Request.targets | ForEach-Object { "$($_.agent)=$($_.start)" }) -join ' ') }

$case = '-Continue while another tab runs the review'
$r = Invoke-AspectReview @('-Continue') -Open @($claude)
Assert-Test "$case`: AspectReview stops with the tab and the way out" ($r.Code -eq 1 -and $r.Text -match ([regex]::Escape("Another tab runs that review (Review\20261201-1000_PR_review, sessions $claude)")) -and $r.Text -match '-Fresh starts a new review also while that tab runs\.') $r.Text
Assert-Test "$case`: no plan and no folder of a review" (-not $r.Request -and (Get-ReviewFolders).Count -eq 1) ((Get-ReviewFolders) -join ', ')

$case = '-Continue while another tab runs the review, after a push'
$r = Invoke-AspectReview @('-Continue') -Head 'bbb222' -Open @($claude)
Assert-Test "$case`: AspectReview also stops when the review would continue in a new round" ($r.Code -eq 1 -and $r.Text -match 'Another tab runs that review \(Review\\20261201-1000_PR_review' -and -not $r.Request -and (Get-ReviewFolders).Count -eq 1) $r.Text

$case = '-Continue while another tab runs the review, before its Claude session file'
$claudeFile = Join-Path $project "$claude.jsonl"
Remove-Item -LiteralPath $claudeFile
$r = Invoke-AspectReview @('-Continue') -Open @($codex)
Assert-Test "$case`: AspectReview also stops when a session file is not there yet" ($r.Code -eq 1 -and $r.Text -match "Another tab runs that review \(Review\\20261201-1000_PR_review, sessions $codex\)" -and -not $r.Request -and (Get-ReviewFolders).Count -eq 1) $r.Text
Set-Content -LiteralPath $claudeFile -Value '{}'

$case = '-Continue while another tab runs the review of another task'
# The earlier review had a task: for this review without a task, it is not the same review.
$run.task = '11111111-2222-3333-4444-555555555555'
[IO.File]::WriteAllText((Join-Path $earlier 'run.json'), (ConvertTo-Json $run -Depth 5))
$r = Invoke-AspectReview @('-Continue') -Open @($claude)
Assert-Test "$case`: no stop, the notice, and a repeated review in forks" ((Test-PlanReady $r) -and $r.Text -match "Another tab runs a session of that review \($claude\)\." -and $r.Text -match 'Review again, round 2, .+\? Yes \(-Continue\)\.' -and $r.Request.continue -eq 'fork' -and $r.Request.round -eq 2) $r.Text
$run.task = $null
[IO.File]::WriteAllText((Join-Path $earlier 'run.json'), (ConvertTo-Json $run -Depth 5))

$case = 'the question while another tab runs the review, after a push'
$r = Invoke-AspectReview -Head 'bbb222' -Open @($claude)
Assert-Test "$case`: the notice without the way to continue in the same sessions, and the question" ((Test-PlanReady $r) -and $r.Text -match "Another tab runs a session of that review \($claude\)\." -and $r.Text -notmatch 'close it to continue' -and $r.Text -match 'Review again, round 2, .+\? Yes: there is no console for the question\.') $r.Text
Assert-Test "$case`: a repeated review in forks" ($r.Request.continue -eq 'fork' -and $r.Request.round -eq 2) (ConvertTo-Json $r.Request -Depth 4 -Compress)

$case = 'the question while another tab runs the review'
$r = Invoke-AspectReview -Open @($claude)
Assert-Test "$case`: without -Continue, the question stays and gets yes" ((Test-PlanReady $r) -and $r.Text -match 'Another tab runs a session of that review \(.+\): close it to continue that review in the same sessions\.' -and $r.Text -match 'Review again, round 2, with the results of that review \(Codex in a fork of its session, Claude in a fork of its session\)\? Yes: there is no console for the question\.') $r.Text
Assert-Test "$case`: a repeated review in forks" ($r.Request.continue -eq 'fork' -and $r.Request.round -eq 2 -and (Get-Starts $r.Request) -eq 'Codex=fork Claude=fork') (ConvertTo-Json $r.Request -Depth 4 -Compress)
Assert-Test "$case`: no third review in a repeated review" ($null -eq $r.Request.gemini) (ConvertTo-Json $r.Request.gemini -Compress)

$case = '-Continue of an unfinished review'
$r = Invoke-AspectReview @('-Continue')
Assert-Test "$case`: no question" ((Test-PlanReady $r) -and $r.Text -match 'Continue that review in the same sessions\? Yes \(-Continue\)\.' -and $r.Text -notmatch 'no console for the question') $r.Text
Assert-Test "$case`: the same sessions in the same folder" ($r.Request.continue -eq 'resume' -and $r.Request.round -eq 1 -and $r.Request.runFolder -eq $earlier -and (Get-Starts $r.Request) -eq 'Codex=resume Claude=resume' -and @($r.Request.targets | Where-Object agent -EQ 'Claude')[0].session -eq $claude) (ConvertTo-Json $r.Request -Depth 4 -Compress)
Assert-Test "$case`: no third review in a continued review" ($null -eq $r.Request.gemini) (ConvertTo-Json $r.Request.gemini -Compress)

$case = '-Here'
$r = Invoke-AspectReview @('-Fresh', '-Here')
Assert-Test "$case`: the review stays in the tab" ((Test-PlanReady $r) -and $r.Text -match 'here: True;') $r.Text
$env:ASR_OTHER_CONSOLE = '1'
try { $r = Invoke-AspectReview @('-Fresh', '-Here') } finally { $env:ASR_OTHER_CONSOLE = $null }
Assert-Test "$case`: a window without a tab of its own gets a new tab" ((Test-PlanReady $r) -and $r.Text -match 'here: False;') $r.Text

$case = '-Fresh'
# Also while another tab runs the earlier review.
$r = Invoke-AspectReview @('-Fresh') -Open @($claude)
Assert-Test "$case`: no stop, no question, and no earlier review" ((Test-PlanReady $r) -and $r.Text -notmatch 'An earlier review' -and $r.Text -notmatch 'no console for the question') $r.Text
Assert-Test "$case`: a new review, round 1, in new sessions" ($null -eq $r.Request.continue -and $r.Request.round -eq 1 -and $r.Request.runFolder -ne $earlier -and (Get-Starts $r.Request) -eq 'Codex=new Claude=new') (ConvertTo-Json $r.Request -Depth 4 -Compress)
Assert-Test "$case`: the third review of Gemini with the role review and its prompt" ($r.Request.gemini.Model -eq 'gemini-4-neon-high' -and $r.Request.gemini.Name -eq 'review' -and $r.Request.geminiTemplate -like '*[\/]Prompts[\/]Gemini review.md' -and $r.Request.geminiSchema -like '*[\/]Prompts[\/]Gemini review.schema.json') (ConvertTo-Json $r.Request.gemini -Compress)

# A deep review: Claude runs with the model fable and the effort xhigh, and the title ends with the mark.
$case = '-Deep'
$deepOptions = '--model fable --effort xhigh;'
$r = Invoke-AspectReview @('-Fresh', '-Deep')
Assert-Test "$case`: a new deep review: the options of Claude, the mark of the title, and the notice" ((Test-PlanReady $r) -and $r.Request.deep -eq $true -and $r.Request.name -match 'PR review \(deep\)$' -and $r.Text -match "claude: claude --session-id \S+ -n .+ $([regex]::Escape($deepOptions))" -and $r.Text -match 'title: .+ \(deep\);' -and $r.Text -match 'A deep review: Codex with gpt-6\.3-astra \(xhigh\), and Claude with fable \(xhigh\)\.') $r.Text
$r = Invoke-AspectReview @('-Fresh')
Assert-Test "$case`: a review without -Deep: Claude with its defaults, and no mark" ((Test-PlanReady $r) -and $r.Request.deep -eq $false -and $r.Request.name -notmatch 'deep' -and $r.Text -match 'claude: claude --session-id \S+ -n ' -and $r.Text -notmatch '--model|A deep review') $r.Text
$r = Invoke-AspectReview @('-Continue', '-Deep')
Assert-Test "$case`: -Deep makes the review that continues in its sessions deep" ((Test-PlanReady $r) -and $r.Request.continue -eq 'resume' -and $r.Request.deep -eq $true -and $r.Text.Contains("claude: claude --resume $claude $deepOptions") -and $r.Text -match 'title: .+ PR review \(deep\);') $r.Text
# The earlier review is deep: it stays deep in its sessions without -Deep, and its title keeps one mark.
$runFile = Join-Path $earlier 'run.json'
$runText = [IO.File]::ReadAllText($runFile)
$run.deep = $true
$run.name = "CargoWise#123 $([char]0x2014) PR review (deep)"
[IO.File]::WriteAllText($runFile, (ConvertTo-Json $run -Depth 5))
$r = Invoke-AspectReview @('-Continue')
Assert-Test "$case`: a deep review that continues in its sessions stays deep" ((Test-PlanReady $r) -and $r.Request.continue -eq 'resume' -and $r.Request.deep -eq $true -and $r.Text.Contains("claude: claude --resume $claude $deepOptions") -and $r.Text -match 'title: .+ PR review \(deep\);' -and $r.Text -notmatch '\(deep\) \(deep\)' -and $r.Text -match 'Claude with fable \(xhigh\), as that review started\.') $r.Text
# After a push, the review repeats in a new round: deep only with -Deep.
$r = Invoke-AspectReview @('-Continue') -Head 'bbb222'
Assert-Test "$case`: a new round of a deep review is not deep without -Deep" ((Test-PlanReady $r) -and $r.Request.continue -eq 'fork' -and $r.Request.deep -eq $false -and $r.Text -match 'claude: claude --resume \S+ --fork-session --session-id \S+ -n ' -and $r.Text -notmatch '--model|A deep review') $r.Text
$r = Invoke-AspectReview @('-Continue', '-Deep') -Head 'bbb222'
Assert-Test "$case`: a new round with -Deep: the fork of Claude with the options, and the mark after the round" ((Test-PlanReady $r) -and $r.Request.continue -eq 'fork' -and $r.Request.deep -eq $true -and $r.Request.name -match 'PR review #2 \(deep\)$' -and $r.Text -match "claude: claude --resume $claude --fork-session --session-id \S+ -n .+ $([regex]::Escape($deepOptions))") $r.Text
$run.Remove('deep')
$run.name = "CargoWise#123 $([char]0x2014) PR review"
[IO.File]::WriteAllText($runFile, $runText)
$r = Invoke-AspectReview @('-Questions', '-Deep')
Assert-Test "$case`: not with -Questions" ($r.Code -eq 1 -and $r.Text -match '-Deep is for a review' -and -not $r.Request) $r.Text

$case = '-Continue of a finished review'
foreach ($agent in 'Codex', 'Claude') { Set-Content -LiteralPath (Join-Path $earlier "Comm_$agent.md") -Value "# Exchange`nSession: x`nState: DONE`n" }
$r = Invoke-AspectReview @('-Continue') -Open @($claude)
Assert-Test "$case`: AspectReview stops while another tab keeps it at the same heads" ($r.Code -eq 1 -and $r.Text -match "Another tab keeps that finished review open \(Review\\20261201-1000_PR_review, sessions $claude\)" -and -not $r.Request) $r.Text
$r = Invoke-AspectReview @('-Continue') -Head 'bbb222' -Open @($claude)
Assert-Test "$case`: after a push, no stop: the notice and a repeated review" ((Test-PlanReady $r) -and $r.Text -match "Another tab runs a session of that review \($claude\)\." -and $r.Text -match 'Review again, round 2, .+\? Yes \(-Continue\)\.' -and $r.Request.continue -eq 'fork') $r.Text
$r = Invoke-AspectReview @('-Continue')
Assert-Test "$case`: no question without another tab" ((Test-PlanReady $r) -and $r.Text -match 'Review again, round 2, with the results of that review \(.+\)\? Yes \(-Continue\)\.' -and $r.Text -notmatch 'no console for the question') $r.Text
Assert-Test "$case`: a repeated review in forks of its sessions" ($r.Request.continue -eq 'fork' -and $r.Request.round -eq 2 -and (Get-Starts $r.Request) -eq 'Codex=fork Claude=fork' -and @($r.Request.targets | Where-Object agent -EQ 'Codex')[0].forkFrom -eq $codex -and @($r.Request.targets | Where-Object agent -EQ 'Claude')[0].forkFrom -eq $claude) (ConvertTo-Json $r.Request -Depth 4 -Compress)

# A review of a task with -Continue stops while another tab of AspectReview has the same task. That tab can still
# prepare its review, without run.json. The other tab is the lock file of the task in the scratch temp folder, held by
# this test, or the state of its run for rboard in the scratch RBOARD_RUNS, here for the process of this test. The stub
# GetReviewTaskPR.ps1 gives the task with the pull request, and the stub TakeTask.ps1 records its start.
$case = '-Continue of a task while another tab has it'
$task = '3f2504e0-4f89-41d3-9a0c-0305e82c3301'
$takeLog = Join-Path $root 'take.txt'
$env:ASR_TAKE_LOG = $takeLog
$found = [ordered]@{ task = $task; type = 'CBC'; title = 'Code review'; workflow = $null; job = 'WI01234567'; source = $null; sourceTask = $null; completedAt = $null; pullRequests = @([ordered]@{ url = $url; title = 'Fix the query' }); otherPullRequests = @(); error = $null }
[IO.File]::WriteAllText((Join-Path $root 'scripts\GetReviewTaskPR.ps1'), "'$((ConvertTo-Json $found -Depth 5 -Compress).Replace("'", "''"))'`n")
[IO.File]::WriteAllText((Join-Path $root 'scripts\TakeTask.ps1'), "[IO.File]::AppendAllText(`$env:ASR_TAKE_LOG, ""take `$(`$args -join ' ')``n"")`n'TakeTask: the task is yours.'`n")
$null = New-Item -ItemType Directory -Force $folders.Runs
$runState = Join-Path $folders.Runs "$PID.json"
# The state of the run of another tab, with the task in lowercase as the top pane writes it.
function Write-TestRunState {
	param([string]$Task)
	$started = (Get-Process -Id $PID).StartTime.ToUniversalTime().ToString('o', [cultureinfo]::InvariantCulture)
	$state = [ordered]@{ schema = 1; pid = $PID; processStartedAt = $started; command = 'AspectReview'; job = 'WI01234567'; task = $Task; title = 'WI01234567 — Code review'; folder = $null; attention = 'starting'; agents = @() }
	[IO.File]::WriteAllText($runState, (ConvertTo-Json $state -Depth 5))
}
# Runs AspectReview for the task with -Code and More arguments, the head of the pull request now, and the sessions that
# another tab runs. Returns Code, Text, and Request, as Invoke-AspectReview.
function Invoke-TaskReview {
	param([string[]]$More = @(), [string]$Head = 'aaa111', [string[]]$Open = @())
	$env:ASR_HEAD = $Head
	$env:ASR_OPEN = $Open -join ','
	$env:ASR_LOCK = $lockPath
	Remove-Item -LiteralPath $takeLog -ErrorAction SilentlyContinue
	Get-ChildItem -LiteralPath $folders.Tmp -Filter 'aspect-review-*' -File -ErrorAction SilentlyContinue | Where-Object Extension -NE '.lock' | Remove-Item
	Push-Location -LiteralPath $root
	try {
		$r = Invoke-TestScript $wrapper (@($task, '-Code', '-ConfigFile', $config, '-NoLogin') + $More) -InputLines @()
	} finally {
		Pop-Location
	}
	$file = Get-ChildItem -LiteralPath $folders.Tmp -Filter 'aspect-review-*.request.json' -File -ErrorAction SilentlyContinue | Select-Object -First 1
	$request = if ($file) { [IO.File]::ReadAllText($file.FullName) | ConvertFrom-Json }
	$r | Add-Member -NotePropertyName Request -NotePropertyValue $request -PassThru
}
$lockPath = Join-Path $folders.Tmp "aspect-review-task-$task.lock"
$lock = [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
try {
	$r = Invoke-TaskReview @('-Continue')
	Assert-Test "$case`: the lock of another tab stops it before TakeTask, without a review" ($r.Code -eq 1 -and $r.Text -match 'Another tab runs a review of this task: continue there, or close that tab and start again\.' -and -not (Test-Path -LiteralPath $takeLog) -and -not $r.Request) $r.Text
	$r = Invoke-TaskReview @('-Fresh')
	Assert-Test "$case`: with the lock of another tab, -Fresh starts a new review" ((Test-PlanReady $r) -and (Test-Path -LiteralPath $takeLog)) $r.Text
} finally {
	$lock.Dispose()
}
Write-TestRunState $task
$r = Invoke-TaskReview @('-Continue')
Assert-Test "$case`: AspectReview stops before TakeTask, without a review" ($r.Code -eq 1 -and $r.Text -match 'Another tab runs a review of this task \(WI01234567 — Code review\): continue there, or close that tab and start again\.' -and -not (Test-Path -LiteralPath $takeLog) -and -not $r.Request) $r.Text
# Old lock files of other tasks: the clean-up of the temp files keeps the one of 3 days, and removes the one of 40 days.
# The lock file of this task is also 40 days old: the run gives it the time of the run.
$oldLocks = @(foreach ($age in 3, 40) {
	$file = Join-Path $folders.Tmp "aspect-review-task-old-$age.lock"
	[IO.File]::WriteAllBytes($file, [byte[]]@())
	(Get-Item -LiteralPath $file).LastWriteTime = (Get-Date).AddDays(-$age)
	$file
})
(Get-Item -LiteralPath $lockPath).LastWriteTime = (Get-Date).AddDays(-40)
$r = Invoke-TaskReview @()
Assert-Test "$case`: without -Continue, no stop, and the review holds the lock" ((Test-PlanReady $r) -and (Test-Path -LiteralPath $takeLog) -and $r.Text -notmatch 'Another tab runs' -and $r.Text -match 'lock held: True') $r.Text
Assert-Test "$case`: the clean-up removes only a lock file older than 30 days" ((Test-Path -LiteralPath $oldLocks[0]) -and -not (Test-Path -LiteralPath $oldLocks[1])) ''
Assert-Test "$case`: the lock file of the task has the time of the run" ((Test-Path -LiteralPath $lockPath) -and (Get-Item -LiteralPath $lockPath).LastWriteTime -gt (Get-Date).AddHours(-1)) "$((Get-Item -LiteralPath $lockPath -ErrorAction SilentlyContinue).LastWriteTime)"
Remove-Item -LiteralPath $oldLocks -ErrorAction SilentlyContinue
$r = Invoke-TaskReview @('-Fresh')
Assert-Test "$case`: -Fresh does not stop while that tab runs, and holds the lock" ((Test-PlanReady $r) -and (Test-Path -LiteralPath $takeLog) -and $r.Text -match 'lock held: True') $r.Text
Write-TestRunState 'c0ffee00-0000-4000-8000-000000000000'
$r = Invoke-TaskReview @('-Continue')
Assert-Test "$case`: the tab of another task does not stop it, and the review holds the lock" ((Test-PlanReady $r) -and (Test-Path -LiteralPath $takeLog) -and $r.Text -notmatch 'Another tab runs' -and $r.Text -match 'lock held: True') $r.Text
Remove-Item -LiteralPath $runState

# The earlier review of the task, not finished, whose sessions another tab runs. -Continue stops also after a push: the
# review of the same task would run beside that tab.
$case = '-Continue of a task while another tab runs the sessions of its review'
$taskReview = Join-Path $folders.Tmp 'ediProd.WIs\WI01234567\Review\20261201-1100_Code_review'
$null = New-Item -ItemType Directory -Force $taskReview
$taskClaude = [guid]::NewGuid().ToString()
$taskRun = [ordered]@{
	schemaVersion = 2; createdAt = '2026-12-01T11:00:00Z'; name = "WI01234567 $([char]0x2014) Code review"; mode = 'code'; kinds = @('Code review'); task = $task; taskType = 'CBC'; round = 1
	pullRequests = @([ordered]@{ url = $url; head = 'aaa111' })
	sessions = @([ordered]@{ agent = 'Codex'; session = '019a0000-0000-7000-8000-000000000002'; start = 'new' }, [ordered]@{ agent = 'Claude'; session = $taskClaude; start = 'new' })
}
[IO.File]::WriteAllText((Join-Path $taskReview 'run.json'), (ConvertTo-Json $taskRun -Depth 5))
$r = Invoke-TaskReview @('-Continue') -Open @($taskClaude)
Assert-Test "$case`: AspectReview stops with the tab and the way out" ($r.Code -eq 1 -and $r.Text -match ([regex]::Escape("Another tab runs that review (Review\20261201-1100_Code_review, sessions $taskClaude)")) -and $r.Text -match '-Fresh starts a new review also while that tab runs\.' -and -not $r.Request) $r.Text
$r = Invoke-TaskReview @('-Continue') -Head 'bbb222' -Open @($taskClaude)
Assert-Test "$case`: AspectReview also stops after a push" ($r.Code -eq 1 -and $r.Text -match ([regex]::Escape("Another tab runs that review (Review\20261201-1100_Code_review, sessions $taskClaude)")) -and -not $r.Request) $r.Text
$r = Invoke-TaskReview @() -Open @($taskClaude)
Assert-Test "$case`: without -Continue, no stop: the notice" ((Test-PlanReady $r) -and $r.Text -match "Another tab runs a session of that review \($taskClaude\)") $r.Text
Remove-Item -LiteralPath $taskReview -Recurse

# The pull request of the task comes from an SH0 task that is not completed (the warning of GetReviewTaskPR): the review
# starts as usual, and the row of the pull request has the warning.
$case = 'a code review whose pull request comes from an SH0 task that is not completed'
$queueWarning = 'The links come from an SH0 task (Queue for DAT Test Run) that is not completed: DAT did not complete its test run.'
$queued = [ordered]@{}
foreach ($key in $found.Keys) { $queued[$key] = $found[$key] }
$queued.source = 'SH0'
$queued.sourceTask = '5c1ad9e2-7b34-4f0e-9d21-6a8f3b2c1d00'
$queued.warning = $queueWarning
[IO.File]::WriteAllText((Join-Path $root 'scripts\GetReviewTaskPR.ps1'), "'$((ConvertTo-Json $queued -Depth 5 -Compress).Replace("'", "''"))'`n")
$r = Invoke-TaskReview @('-Fresh')
Assert-Test "$case`: the review starts with the pull request" ((Test-PlanReady $r) -and $r.Request.mode -eq 'code' -and (@($r.Request.pullRequests) -join ' ') -eq $url -and (Test-Path -LiteralPath $takeLog)) $r.Text
$env:ASR_NO_TERMINAL = '1'
try { $r = Invoke-TaskReview @('-Fresh') } finally { $env:ASR_NO_TERMINAL = $null }
$row = @($r.Text -split "`n" | Where-Object { $_ -match '^Pull request\s' })[0]
Assert-Test "$case`: the row of the pull request has the link and the warning" ($r.Code -eq 0 -and "$row".Contains($url) -and "$row".Contains($queueWarning)) $r.Text
[IO.File]::WriteAllText((Join-Path $root 'scripts\GetReviewTaskPR.ps1'), "'$((ConvertTo-Json $found -Depth 5 -Compress).Replace("'", "''"))'`n")

# An aspect review task, through the stub GetAspectTaskPR.ps1: Crikey gave no pull request for the data of the first
# aspect, so its pull request comes from the submission, with a warning; the second aspect review has no pull request.
$case = 'an aspect review whose pull request comes from the submission'
$warning = 'Crikey matched the data of the aspect with no pull request. The pull request comes from the submission: it is that of the target of the aspect, https://github.com/WiseTechGlobal/CargoWise?path=Tool.'
$aspectLink = 'https://crikey.wtg.zone/AspectReview/11111111-2222-3333-4444-555555555555'
$aspectRecords = @(
	[ordered]@{
		task = $task; job = 'WI01234567'; aspectReview = $aspectLink; id = '11111111-2222-3333-4444-555555555555'; aspect = 'SQL Files'; target = 'https://github.com/WiseTechGlobal/CargoWise?path=Tool'
		pullRequests = @([ordered]@{ url = $url; title = 'WI01234567 - Fix the query'; sourceCommit = 'aaa111' }); pullRequestSource = 'target'; warning = $warning
		files = @([ordered]@{ path = '/Tool/src/a.sql'; status = 'PEN'; checkedIn = $false }, [ordered]@{ path = '/Tool/src/b.sql'; status = 'ACC'; checkedIn = $true }); error = $null
	}
	[ordered]@{
		task = $task; job = 'WI01234567'; aspectReview = 'https://crikey.wtg.zone/AspectReview/66666666-2222-3333-4444-555555555555'; id = '66666666-2222-3333-4444-555555555555'; aspect = 'Schema'; target = $null
		pullRequests = @(); pullRequestSource = $null; warning = $null; files = @([ordered]@{ path = '/Model/t.cs'; status = 'PEN'; checkedIn = $false }); error = 'The submission of the aspect review has no pull request.'
	}
)
[IO.File]::WriteAllText((Join-Path $root 'scripts\GetAspectTaskPR.ps1'), "'$((ConvertTo-Json $aspectRecords -Depth 5 -Compress).Replace("'", "''"))'`nexit 1`n")
# Runs AspectReview for the aspect review task with -Fresh. Returns Code, Text, and Request, as Invoke-AspectReview.
function Invoke-AspectTaskReview {
	$env:ASR_HEAD = 'aaa111'
	$env:ASR_OPEN = ''
	$env:ASR_LOCK = $null
	Get-ChildItem -LiteralPath $folders.Tmp -Filter 'aspect-review-*' -File -ErrorAction SilentlyContinue | Where-Object Extension -NE '.lock' | Remove-Item
	Push-Location -LiteralPath $root
	try {
		$r = Invoke-TestScript $wrapper @($task, '-ConfigFile', $config, '-NoLogin', '-Fresh') -InputLines @()
	} finally {
		Pop-Location
	}
	$file = Get-ChildItem -LiteralPath $folders.Tmp -Filter 'aspect-review-*.request.json' -File -ErrorAction SilentlyContinue | Select-Object -First 1
	$request = if ($file) { [IO.File]::ReadAllText($file.FullName) | ConvertFrom-Json }
	$r | Add-Member -NotePropertyName Request -NotePropertyValue $request -PassThru
}
$r = Invoke-AspectTaskReview
$given = @($r.Request.aspectReviews)
Assert-Test "$case`: the review starts with the pull request" ((Test-PlanReady $r) -and $r.Request.mode -eq 'aspect' -and (@($r.Request.pullRequests) -join ' ') -eq $url -and (@($r.Request.aspects) -join ' ') -eq 'SQL Files') $r.Text
Assert-Test "$case`: the prompt builder gets the aspect review with a pull request: its link, target, source, and files" ($given.Count -eq 1 -and $given[0].aspect -eq 'SQL Files' -and $given[0].link -eq $aspectLink -and $given[0].target -eq 'https://github.com/WiseTechGlobal/CargoWise?path=Tool' -and $given[0].source -eq 'target' -and (@($given[0].pullRequests) -join ' ') -eq $url -and @($given[0].files).Count -eq 2 -and $given[0].files[0].path -eq '/Tool/src/a.sql' -and $given[0].files[0].status -eq 'PEN' -and $given[0].files[0].checkedIn -eq $false -and $given[0].files[1].checkedIn -eq $true) (ConvertTo-Json $r.Request.aspectReviews -Depth 5 -Compress)
$env:ASR_NO_TERMINAL = '1'
try { $r = Invoke-AspectTaskReview } finally { $env:ASR_NO_TERMINAL = $null }
$row = @($r.Text -split "`n" | Where-Object { $_ -match '^Pull request\s' })[0]
Assert-Test "$case`: the row of the pull request has the link, the problem of the other aspect, and the warning with its aspect" ($r.Code -eq 0 -and "$row".Contains($url) -and "$row".Contains('Schema: The submission of the aspect review has no pull request.') -and "$row".Contains("SQL Files: $warning")) $r.Text

Complete-Test
