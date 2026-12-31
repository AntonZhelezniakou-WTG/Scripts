# ResumeAgent.ps1: the newest session of the agent among the records of the workflow of the task (a work of Impl, two
# reviews, investigations that went on in the work, in a work that is gone, of the whole job, and of another workflow, a
# UAT document, a manual patch, and an issue of the whole job or of the workflow), -Kind, the plan of -WhatIf (which
# starts nothing), the command of each kind (the other worktrees, the model and the hooks of an important work, Claude
# in Chrome, Codex with its folder), a Codex session without its first message, a missing folder of the session, the
# release worktree of a patch, a run that divides the tab and gives the agent its message (its folders, a head that
# changed after the last turn of Claude, the new context, the new comments of the pull requests after the last change of
# the session file or after an older copy, a pull request without a copy, and the session file of the partner), the
# hooks written again, a context that GetContext did not save, a session that another process runs, starts in the
# meantime, or another ResumeAgent runs, a record that its command prepares or runs, a kind without a session of the
# agent, and wrong arguments.
# A scratch copy of the scripts. A wrapper script in the root dot-sources the barrier (TestBarrier.ps1) and sets global
# aliases for the terminal and the division of the tab, the ediProd session and Read-WorkTask, the background commands
# (GetContext and GetPR), and the list of the sessions that processes run. The stubs take their data from the JSON file
# of RESUME_FIXTURE and record their calls in RESUME_LOG. The records are in the scratch folder of the job, the session
# files in the scratch folders of Claude and Codex, and the issue in the scratch issue workspace. The panes do not run.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'ResumeAgent'
$environment = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
$config = Join-Path $root 'ediProd.toml'
Set-Content -LiteralPath $config -Value 'staff = "AEM"' -Encoding utf8
$env:RESUME_LOG = Join-Path $root 'log.txt'
$env:RESUME_FIXTURE = Join-Path $root 'fixture.json'
$dash = [char]0x2014

$wrapper = Join-Path $root 'wrapper.ps1'
$stubs = @'
$ErrorActionPreference = 'Stop'
function global:Write-TestLog { param([string]$Text) Add-Content -LiteralPath $env:RESUME_LOG -Value $Text -Encoding utf8 }
function global:Get-TestFixture { [IO.File]::ReadAllText($env:RESUME_FIXTURE) | ConvertFrom-Json -DateKind String }
function global:Get-TestTerminal { 'C:\test\wt.exe' }
function global:Invoke-TestOwnTab { param([string]$Terminal, [string]$Title, [string[]]$Arguments, [string]$Name, [scriptblock]$Waiting) Write-TestLog "Tab $Title :: $(ConvertTo-Json -InputObject @($Arguments) -Compress)"; [pscustomobject]@{ Code = 0; Output = @() } }
function global:Open-TestSession { param([string]$Command, [switch]$NoLogin) [pscustomobject]@{ Test = $true } }
function global:Close-TestSession { param([object]$Session) }
function global:Read-TestTask { param([object]$Session, [string]$TaskId) Write-TestLog "ReadTask $TaskId"; (Get-TestFixture).task }
# The sessions of open: at each check; of openLater: from the second check on, such as a session that another command
# started while ResumeAgent waited.
function global:Get-TestOpenSessions {
	param([string[]]$Ids, [object]$OwnLock)
	$fixture = Get-TestFixture
	$countFile = "$env:RESUME_LOG.open"
	$count = 1 + [int]$(if (Test-Path -LiteralPath $countFile) { [IO.File]::ReadAllText($countFile) } else { 0 })
	[IO.File]::WriteAllText($countFile, "$count")
	# The lock file of a ResumeAgent counts as in the real function, also for its own run without -OwnLock.
	@($Ids | Where-Object { $_ -in @($fixture.open) -or ($count -ge 2 -and $_ -in @($fixture.openLater)) -or (Test-ResumeAgentLock $_ $OwnLock) })
}
function global:Get-TestBranchPullRequest { param([string]$Directory) Write-TestLog "BranchPR $Directory"; (Get-TestFixture).branches.$Directory }
# GetContext gives the folder of the fixture, GetPR the folder of the copy of its pull request; without one, the command
# fails.
function global:Start-TestBackground {
	param([string]$Script, [string[]]$Arguments)
	Write-TestLog "Background $Script $($Arguments -join ' ')"
	$fixture = Get-TestFixture
	if ($Script -eq 'GetContext.ps1' -and $fixture.rewrite) { [IO.File]::WriteAllText($fixture.rewrite, "{`"createdAt`": `"$([datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'))`"}") }
	$folder = if ($Script -eq 'GetContext.ps1') { $fixture.context } else { $fixture.copies.($Arguments[0]) }
	$command = if ($folder) { "Write-Output '$folder'" } else { "[Console]::Error.WriteLine('test: the command failed'); exit 1" }
	$base = Join-Path ([IO.Path]::GetTempPath()) "agent-$([guid]::NewGuid().ToString('N'))"
	$process = Start-Process (Get-Process -Id $PID).Path -ArgumentList '-NoProfile', '-Command', $command -RedirectStandardOutput "$base.out" -RedirectStandardError "$base.err" -NoNewWindow -PassThru
	$null = $process.Handle
	[pscustomobject]@{ Process = $process; Output = "$base.out"; Errors = "$base.err" }
}
Set-Alias Get-TerminalProgram Get-TestTerminal -Scope Global
Set-Alias Invoke-OwnTabCommand Invoke-TestOwnTab -Scope Global
Set-Alias Open-PaveTaskSession Open-TestSession -Scope Global
Set-Alias Close-GlowSession Close-TestSession -Scope Global
Set-Alias Read-WorkTask Read-TestTask -Scope Global
Set-Alias Get-OpenAgentSessions Get-TestOpenSessions -Scope Global
Set-Alias Get-BranchPullRequest Get-TestBranchPullRequest -Scope Global
Set-Alias Start-AgentBackground Start-TestBackground -Scope Global
'@
# ResumeAgent ends with exit 0, and its trap with exit 1.
Set-Content -LiteralPath $wrapper -Encoding utf8 -Value (@(". '$($testBarrier.Replace("'", "''"))'", $stubs, "& (Join-Path `$PSScriptRoot 'scripts\ResumeAgent.ps1') @args", 'exit $LASTEXITCODE') -join "`n")

# ---- The data ----
$job = 'WI01234567'
$workflow = 'aaaaaaaa-0000-4000-8000-000000000001'
$otherWorkflow = 'aaaaaaaa-0000-4000-8000-000000000002'
$codingTask = 'bbbbbbbb-0000-4000-8000-000000000001'
$reviewTask = 'bbbbbbbb-0000-4000-8000-000000000002'
$investigationTask = 'bbbbbbbb-0000-4000-8000-000000000003'
$prOne = 'https://github.com/WiseTechGlobal/One/pull/1'
$prTwo = 'https://github.com/WiseTechGlobal/Two/pull/2'
$prMaster = 'https://github.com/WiseTechGlobal/CargoWise/pull/7'
$patchBranch = 'qgl-patcher/AEM/CW20990101/WI01234567abc1234'
$ids = @{}
foreach ($name in 'Impl', 'Review', 'Other', 'Patchback', 'Issue', 'Plain', 'Gone', 'Job') { $ids["C$name"] = [guid]::NewGuid().ToString() }
foreach ($name in 'Impl', 'Review', 'Other', 'UAT', 'Issue', 'IssueComm', 'Plain', 'Comm') { $ids["X$name"] = "01a2$([guid]::NewGuid().ToString().Substring(4))" }

$jobFolder = Join-Path $environment.Tmp "ediProd.WIs\$($job)_Resume_test"
$worktree = Join-Path $root 'wt\One'
$worktreeTwo = Join-Path $root 'wt\Two'
$release = Join-Path $root 'wt\Release'
$clone = Join-Path $root 'GitHub\WiseTechGlobal\One'
$workspace = Join-Path $root 'GitHub\WiseTechGlobal\.Issues'
$null = New-Item -ItemType Directory -Force $worktree, $worktreeTwo, $clone
function Write-Json {
	param([string]$Path, [object]$Value)
	$null = New-Item -ItemType Directory -Force (Split-Path -Parent $Path)
	[IO.File]::WriteAllText($Path, (ConvertTo-Json -InputObject $Value -Depth 8))
}
# The work has no pull request of its worktree in its record: the branch has one (gh pr view).
$implFolder = Join-Path $jobFolder 'Impl\Work'
Write-Json (Join-Path $implFolder 'impl.json') ([ordered]@{
	kind = 'impl'; title = "$job $dash Work"; worktree = $worktree; pullRequest = $null
	moreRepositories = @([ordered]@{ repository = 'WiseTechGlobal/Two'; worktree = $worktreeTwo; pullRequest = $prTwo })
	workflows = @([ordered]@{ key = $workflow; title = 'Feature' }); tasks = @([ordered]@{ key = $codingTask; type = 'COD' })
	important = [ordered]@{ decisions = $true }; sessions = [ordered]@{ Claude = $ids.CImpl; Codex = $ids.XImpl }; phase = 'implement'
})
$settingsFile = Join-Path $implFolder 'claude-settings.json'
[IO.File]::WriteAllText($settingsFile, '{}')
[IO.File]::WriteAllText((Join-Path $implFolder '.seen-Codex'), '')
# The worktree is a scratch repository whose head changed after the last turn of Claude (.head-Claude of the hook).
$ErrorActionPreference = 'Continue'
git init -q -b work $worktree 2>&1 | Out-Null
git -C $worktree -c user.name=test -c user.email=test@example.invalid commit -q --allow-empty -m 'test' 2>&1 | Out-Null
$worktreeHead = "$(git -C $worktree rev-parse HEAD)".Trim()
$ErrorActionPreference = 'Stop'
$earlierHead = '1111111111222222222233333333334444444444'
[IO.File]::WriteAllText((Join-Path $implFolder '.head-Claude'), (ConvertTo-Json -InputObject ([ordered]@{ $worktree = $earlierHead }) -Compress))
# A review of a run.json without the workflow: the task of the workflow tells it. A later run of the review continues
# its Claude session, and has its Codex session only in the header of its exchange file.
$reviewFolder = Join-Path $jobFolder 'Review\20261201-1000_Code_review'
Write-Json (Join-Path $reviewFolder 'run.json') ([ordered]@{
	name = "$job $dash Code review"; task = $reviewTask; workflow = $null; agentFolder = $clone
	sessions = @([ordered]@{ agent = 'Codex'; session = $ids.XReview }, [ordered]@{ agent = 'Claude'; session = $ids.CReview })
	pullRequests = @([ordered]@{ url = $prOne; head = 'abc' })
})
$laterReviewFolder = Join-Path $jobFolder 'Review\20261202-1000_Code_review'
Write-Json (Join-Path $laterReviewFolder 'run.json') ([ordered]@{
	name = "$job $dash Code review #2"; task = $reviewTask; workflow = $workflow; agentFolder = $clone
	sessions = @([ordered]@{ agent = 'Claude'; session = $ids.CReview }); pullRequests = @()
})
[IO.File]::WriteAllText((Join-Path $laterReviewFolder 'Comm_Codex.md'), "# Exchange`nSession: $($ids.XComm)`nState: WORKING`n")
[IO.File]::SetLastWriteTimeUtc((Join-Path $reviewFolder 'run.json'), [datetime]::UtcNow.AddHours(-3))
# The investigation of the workflow went on in the work; another one of the workflow did not, and its Codex session
# never got its first message (no .seen-Codex); one more is of another workflow.
Write-Json (Join-Path $jobFolder 'Investigation\Feature\investigation.json') ([ordered]@{
	title = 'Investigation'; workflow = [ordered]@{ key = $workflow }; tasks = @([ordered]@{ key = $investigationTask })
	sessions = [ordered]@{ Claude = $ids.CImpl; Codex = $ids.XImpl }; handedTo = [ordered]@{ folder = $implFolder }
})
$plainFolder = Join-Path $jobFolder 'Investigation\Plain'
Write-Json (Join-Path $plainFolder 'investigation.json') ([ordered]@{
	title = 'Plain'; workflow = [ordered]@{ key = $workflow }; tasks = @(); sessions = [ordered]@{ Claude = $ids.CPlain; Codex = $ids.XPlain }; handedTo = $null
})
$plainSettings = Join-Path $plainFolder 'claude-settings.json'
[IO.File]::WriteAllText($plainSettings, '{}')
Write-Json (Join-Path $jobFolder 'Investigation\Other\investigation.json') ([ordered]@{
	title = 'Other'; workflow = [ordered]@{ key = $otherWorkflow }; tasks = @(); sessions = [ordered]@{ Claude = $ids.COther; Codex = $ids.XOther }; handedTo = $null
})
# An investigation of the workflow handed to a work that is gone keeps its sessions; an investigation of the whole job
# of another workflow belongs to the whole job.
$goneFolder = Join-Path $jobFolder 'Investigation\Gone'
Write-Json (Join-Path $goneFolder 'investigation.json') ([ordered]@{
	title = 'Gone'; workflow = [ordered]@{ key = $workflow }; tasks = @(); sessions = [ordered]@{ Claude = $ids.CGone }; handedTo = [ordered]@{ folder = (Join-Path $jobFolder 'Impl\Gone') }
})
Write-Json (Join-Path $jobFolder 'Investigation\Job\investigation.json') ([ordered]@{
	title = 'Job'; coverage = 'job'; workflow = [ordered]@{ key = $otherWorkflow }; tasks = @(); sessions = [ordered]@{ Claude = $ids.CJob }; handedTo = $null
})
$uatFolder = Join-Path $jobFolder 'UAT\Feature'
Write-Json (Join-Path $uatFolder 'uat.json') ([ordered]@{
	title = "$job $dash UAT"; workflow = [ordered]@{ key = $workflow }; tasks = @(); directory = $worktree; sessions = [ordered]@{ Codex = $ids.XUAT }; pullRequests = @($prOne)
})
# The release worktree of the patch does not exist yet.
$patchFolder = Join-Path $jobFolder 'Patchback\STD_abc1234'
Write-Json (Join-Path $patchFolder 'patchback.json') ([ordered]@{
	workflow = $workflow; task = $codingTask; claudeSession = $ids.CPatchback; worktree = $release; branch = $patchBranch; ring = 'STD'; release = 'CW20990101'
	source = [ordered]@{ url = $prMaster }
})
# The issue of the whole job: its exchange file names a newer Codex session.
$issueFolder = Join-Path $workspace $job
$issueFile = Join-Path $issueFolder '.issue.json'
function Set-Issue {
	param([string]$Triage)
	Write-Json $issueFile ([ordered]@{ name = $job; sessions = [ordered]@{ Claude = $ids.CIssue; Codex = $ids.XIssue }; starts = @([ordered]@{ triage = $(if ($Triage) { $Triage }) }) })
}
Set-Issue
[IO.File]::WriteAllText((Join-Path $issueFolder ".Comm_$($job)_Codex.md"), "Client: Codex`nSession: $($ids.XIssueComm)`n`n# Exchange`n")

# The session files, with the times of their last change: Claude of the review is the newest of the workflow, and Codex
# of the UAT document. The issue (of the whole job), the investigation of another workflow, and the unseen Codex session
# are newer still.
$base = [datetime]::UtcNow.AddHours(-1)
$projects = Join-Path $environment.Claude 'projects\test-project'
$codexDay = Join-Path $environment.Codex 'sessions\2026\12\01'
$null = New-Item -ItemType Directory -Force $projects, $codexDay
$sessionFiles = @{}
foreach ($entry in @(
	@('CImpl', -10), @('CReview', -5), @('COther', 0), @('CPatchback', -20), @('CIssue', -1), @('CPlain', -40), @('CGone', -60), @('CJob', 0),
	@('XImpl', -3), @('XReview', -30), @('XOther', 0), @('XUAT', -2), @('XIssue', -50), @('XIssueComm', -45), @('XPlain', -1), @('XComm', -50)
)) {
	$id = $ids[$entry[0]]
	$path = if ($entry[0].StartsWith('C')) { Join-Path $projects "$id.jsonl" } else { Join-Path $codexDay "rollout-2026-12-01T00-00-00-$id.jsonl" }
	[IO.File]::WriteAllText($path, "{}`n")
	[IO.File]::SetLastWriteTimeUtc($path, $base.AddMinutes($entry[1]))
	$sessionFiles[$entry[0]] = $path
}
function Format-TestTime { param([int]$Minutes) $base.AddMinutes($Minutes).ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture) }
function Format-TestMinute { param([int]$Minutes) $base.AddMinutes($Minutes).ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture) }

# The copies of GetPR: One has an old comment, two new ones (a thread and a review), and a pending one; Two has none.
# The earlier copy of One in the folder of the job is of 8 minutes before the base: newer than the last turn of Claude
# of the work, older than the last turn of Codex of the UAT document.
$copyFolder = Join-Path $root 'copies\One-1'
$contextFolder = Join-Path $root 'context'
$null = New-Item -ItemType Directory -Force $contextFolder
Write-Json (Join-Path $copyFolder 'pr.json') ([ordered]@{
	threads = @([ordered]@{ path = 'src/a.cs'; comments = @(
		[ordered]@{ author = 'old-reviewer'; createdAt = (Format-TestTime -60); url = "$prOne#old"; state = 'SUBMITTED' }
		[ordered]@{ author = 'thread-reviewer'; createdAt = (Format-TestTime -4); url = "$prOne#thread"; state = 'SUBMITTED' }
		[ordered]@{ author = 'draft-writer'; createdAt = (Format-TestTime -1); url = "$prOne#draft"; state = 'PENDING' }
	) })
	comments = @()
	reviews = @([ordered]@{ author = 'approver'; state = 'APPROVED'; body = ''; submittedAt = (Format-TestTime -1); url = "$prOne#review" })
})
# GetContext copies the pull requests of the texts of the job into the same folder (the stub rewrites it with the time
# of now): ResumeAgent reads the time of the earlier copy before. Each run starts with the earlier copy.
$earlierCopy = Join-Path $jobFolder 'GitHub.PRs\One\1\pr.json'
function Set-EarlierCopy { Write-Json $earlierCopy ([ordered]@{ createdAt = (Format-TestTime -8); threads = @(); comments = @(); reviews = @() }) }

function Set-Fixture {
	param([string[]]$Open = @(), [string[]]$OpenLater = @(), [string]$Context = $contextFolder)
	Write-Json $env:RESUME_FIXTURE ([ordered]@{
		task = [ordered]@{
			Key = $codingTask; Url = "https://ediprod.test/ProcessTaskForJob/$codingTask"; Type = 'COD'; Title = 'Coding'; Status = 'WRK'; Sequence = 10
			Workflow = [ordered]@{ Key = $workflow; Title = 'Feature' }
			Job = [ordered]@{ Key = 'cccccccc-0000-4000-8000-000000000001'; Number = $job; Title = 'Resume test'; Link = "https://ediprod.test/WorkItem/$job" }
			PullRequests = @([ordered]@{ Url = $prOne; Owner = 'WiseTechGlobal'; Repository = 'One'; Number = 1; Source = 'the notes of the task' })
			Tasks = @(
				[ordered]@{ Key = $codingTask; Type = 'COD' }, [ordered]@{ Key = $reviewTask; Type = 'CBC' }, [ordered]@{ Key = $investigationTask; Type = 'INV' }
			)
		}
		open = @($Open)
		openLater = @($OpenLater)
		context = $(if ($Context) { $Context })
		copies = [ordered]@{ $prOne = $copyFolder }
		branches = [ordered]@{ $worktree = $prOne }
		rewrite = $earlierCopy
	})
}

# Runs ResumeAgent with -NoLogin and the scratch settings file. Returns the exit code, the output without the control
# sequences, the log of the stubs as text and as lines, the arguments of each division of the tab, the scripts of the
# panes, the message of the agent (the start file .right), and whether the pane of the agent got the stop file.
function Invoke-Resume {
	param([string[]]$Arguments)
	Remove-Item -LiteralPath $env:RESUME_LOG, "$env:RESUME_LOG.open" -ErrorAction SilentlyContinue
	# Not the lock files: Linux deletes a file that a check keeps open.
	Get-ChildItem -LiteralPath $environment.Tmp -Filter 'resumeagent-*' -File | Where-Object Extension -NE '.lock' | Remove-Item -ErrorAction SilentlyContinue
	Set-EarlierCopy
	$run = Invoke-TestScript -Script $wrapper -Arguments (@($Arguments) + @('-ConfigFile', $config, '-NoLogin'))
	$lines = @(if (Test-Path -LiteralPath $env:RESUME_LOG) { [IO.File]::ReadAllLines($env:RESUME_LOG) })
	$divisions = @($lines | Where-Object { $_ -match '^Tab .*? :: (\[.*\])$' } | ForEach-Object { $null = $_ -match '^Tab (.*?) :: (\[.*\])$'; [pscustomobject]@{ Title = $Matches[1]; Arguments = @(ConvertFrom-Json $Matches[2]) } })
	$right = Get-ChildItem -LiteralPath $environment.Tmp -Filter 'resumeagent-*.right' -File | Select-Object -First 1
	[pscustomobject]@{
		Code = $run.Code; Text = $run.Text; Log = $lines -join "`n"; LogLines = $lines; Divisions = $divisions
		Scripts = @(if ($divisions.Count) { Get-TestPaneScripts $divisions[0].Arguments })
		Prompt = $(if ($right) { [IO.File]::ReadAllText($right.FullName) } else { '' })
		Stopped = [bool](Get-ChildItem -LiteralPath $environment.Tmp -Filter 'resumeagent-*.right.stop' -File | Select-Object -First 1)
	}
}
# Whether a run divided no tab and started no background command.
function Test-NoStart {
	param([object]$Run)
	-not @($Run.LogLines | Where-Object { $_.StartsWith('Tab ') -or $_.StartsWith('Background ') }).Count
}
# Whether a run released the lock file of the session: an open without sharing succeeds.
function Test-LockFree {
	param([string]$Id)
	$path = Join-Path $environment.Tmp "resumeagent-session-$Id.lock"
	if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $false }
	try { [IO.File]::Open($path, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None).Dispose(); $true } catch { $false }
}
# The arguments of the agent in the script of its pane, as the pane gives them to the program.
function Get-AgentLine {
	param([object]$Run)
	@($Run.Scripts | ForEach-Object { $_ -split "`n" } | Where-Object { $_ -match '^\$agentArguments = @\(' })[0]
}
function ConvertTo-Quoted { param([string[]]$Values) (@($Values | ForEach-Object { "'$($_.Replace("'", "''"))'" }) -join ', ') }

# ---- -WhatIf: the newest session of the workflow ----
$case = 'whatif claude'
Set-Fixture
$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Claude', '-WhatIf')
Assert-Test "$case`: exit 0, no tab, no background command" ($r.Code -eq 0 -and (Test-NoStart $r)) "exit $($r.Code) :: $($r.Text) :: $($r.Log)"
$reviewRows = @([regex]::Matches($r.Text, "(?m)^\s+[> ] Review\s+\S+ \S+ UTC\s+$([regex]::Escape($ids.CReview))\s+(\S.*?)\s*$"))
Assert-Test "$case`: the review session is the newest of the workflow, once, in the review whose state changed last" (
	$reviewRows.Count -eq 1 -and $reviewRows[0].Value.TrimStart().StartsWith('>') -and $reviewRows[0].Groups[1].Value -eq $laterReviewFolder -and
	$r.Text.Contains("of Review `"$job $dash Code review #2`"") -and $r.Text.Contains("Command:   claude --resume $($ids.CReview) <message>") -and $r.Text.Contains("Folder:    $clone")) $r.Text
Assert-Test "$case`: the work, the investigations, the patch, and the issue are in the list; the work once, the other workflow not" (
	@([regex]::Matches($r.Text, [regex]::Escape($ids.CImpl))).Count -eq 1 -and $r.Text.Contains($ids.CPlain) -and $r.Text.Contains($ids.CGone) -and $r.Text.Contains($ids.CPatchback) -and
	$r.Text -match "$([regex]::Escape($ids.CIssue)).*\(the whole job\)" -and $r.Text -match "$([regex]::Escape($ids.CJob)).*\(the whole job\)" -and -not $r.Text.Contains($ids.COther)) $r.Text
Assert-Test "$case`: not in use" ($r.Text -notmatch 'In use:') $r.Text
Assert-Test "$case`: the partner of the header of the exchange file, and the pull request of the task" ($r.Text.Contains("Partner:   Codex $($sessionFiles.XComm)") -and @([regex]::Matches($r.Text, [regex]::Escape("PR:        $prOne"))).Count -eq 1) $r.Text

# A deep review (AspectReview -Deep): Claude keeps the model and the effort of the review.
$case = 'whatif claude of a deep review'
$laterRun = Join-Path $laterReviewFolder 'run.json'
$laterRunText = [IO.File]::ReadAllText($laterRun)
$deepRun = $laterRunText | ConvertFrom-Json -AsHashtable
$deepRun.deep = $true
[IO.File]::WriteAllText($laterRun, (ConvertTo-Json -InputObject $deepRun -Depth 6))
$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Claude', '-WhatIf')
Assert-Test "$case`: the options of a deep review" ($r.Code -eq 0 -and $r.Text.Contains("Command:   claude --resume $($ids.CReview) --model fable --effort xhigh <message>")) "exit $($r.Code) :: $($r.Text)"
[IO.File]::WriteAllText($laterRun, $laterRunText)

$case = 'whatif codex'
$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Codex', '-WhatIf')
Assert-Test "$case`: the session of the UAT document, in its folder, with the options of Codex" ($r.Code -eq 0 -and $r.Text -match "> UAT\s" -and $r.Text.Contains("Command:   codex resume -m gpt-6.3-astra -c model_reasoning_effort=xhigh -C $worktree $($ids.XUAT) <message>") -and $r.Text.Contains('Partner:   none') -and (Test-NoStart $r)) "exit $($r.Code) :: $($r.Text)"
Assert-Test "$case`: no Codex session without its first message; the newer session of the issue" (-not $r.Text.Contains($ids.XPlain) -and $r.Text.Contains($ids.XIssueComm) -and -not $r.Text.Contains($ids.XIssue)) $r.Text

$case = 'whatif codex review'
$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Codex', '-Kind', 'Review', '-WhatIf')
Assert-Test "$case`: the newest Codex session of the reviews, in the folder of the agents" ($r.Code -eq 0 -and $r.Text.Contains("Command:   codex resume -m gpt-6.3-astra -c model_reasoning_effort=xhigh -C $clone $($ids.XReview) <message>") -and $r.Text.Contains($ids.XComm) -and $r.Text.Contains("Partner:   Claude $($sessionFiles.CReview)")) "exit $($r.Code) :: $($r.Text)"

$case = 'whatif kind impl'
$r = Invoke-Resume @('-Task', $reviewTask, '-Agent', 'Claude', '-Kind', 'Impl', '-WhatIf')
Assert-Test "$case`: the other worktree, Opus of the important work, and the hooks of Impl" ($r.Code -eq 0 -and $r.Text.Contains("Command:   claude --add-dir $worktreeTwo --resume $($ids.CImpl) --model opus --settings $settingsFile <message>") -and $r.Text.Contains("Folder:    $worktree") -and -not $r.Text.Contains($ids.CReview)) "exit $($r.Code) :: $($r.Text)"
Assert-Test "$case`: the pull request of the branch without one in the record, and of the other worktree" (
	$r.Text.Contains("PR:        $prOne, comments after $(Format-TestMinute -10) UTC") -and $r.Text.Contains("PR:        $prTwo") -and @($r.LogLines | Where-Object { $_ -eq "BranchPR $worktree" }).Count -eq 1 -and -not $r.Log.Contains("BranchPR $worktreeTwo")) "$($r.Text) :: $($r.Log)"
Assert-Test "$case`: the head that changed after the last turn of Claude" ($r.Text.Contains("Branch:    $worktree changed after the last turn of Claude: $($earlierHead.Substring(0, 10)) -> $($worktreeHead.Substring(0, 10))") -and $r.Text -notmatch "Branch:\s+$([regex]::Escape($worktreeTwo))") $r.Text

$case = 'whatif kind investigation'
$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Claude', '-Kind', 'Investigation', '-WhatIf')
Assert-Test "$case`: the investigation that did not go on in a work, in its folder, with Chrome and its hooks" (
	$r.Code -eq 0 -and $r.Text.Contains("Command:   claude --resume $($ids.CPlain) --chrome --settings $plainSettings <message>") -and $r.Text.Contains("Folder:    $plainFolder") -and -not $r.Text.Contains($ids.CImpl)) "exit $($r.Code) :: $($r.Text)"
Assert-Test "$case`: the investigation handed to a work that is gone, and the investigation of the whole job" ($r.Text -match "(?m)\s Investigation\s+\S+ \S+ UTC\s+$([regex]::Escape($ids.CGone))\s+$([regex]::Escape($goneFolder))\s*$" -and $r.Text -match "$([regex]::Escape($ids.CJob)).*\(the whole job\)") $r.Text
Assert-Test "$case`: no partner: its Codex session did not get its first message" ($r.Text.Contains('Partner:   none')) $r.Text
$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Codex', '-Kind', 'Investigation', '-WhatIf')
Assert-Test "$case`: no Codex session to continue" ($r.Code -eq 1 -and $r.Text -match 'have no Codex session with a session file\. ' -and (Test-NoStart $r)) "exit $($r.Code) :: $($r.Text)"

$case = 'whatif kind issue'
$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Claude', '-Kind', 'Issue', '-WhatIf')
Assert-Test "$case`: the issue of the whole job, in the issue workspace, with Claude in Chrome" ($r.Code -eq 0 -and $r.Text.Contains("Command:   claude --resume $($ids.CIssue) --chrome <message>") -and $r.Text.Contains("Folder:    $workspace")) "exit $($r.Code) :: $($r.Text)"
$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Codex', '-Kind', 'Issue', '-WhatIf')
Assert-Test "$case`: Codex of the header of the exchange file, newer than the one of .issue.json" ($r.Code -eq 0 -and $r.Text.Contains("Command:   codex resume -m gpt-6.3-astra -c model_reasoning_effort=xhigh -C $workspace $($ids.XIssueComm) <message>") -and $r.Text.Contains("Partner:   Claude $($sessionFiles.CIssue)")) "exit $($r.Code) :: $($r.Text)"

$case = 'whatif issue of the workflow'
Set-Issue -Triage $codingTask
try {
	$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Claude', '-WhatIf')
} finally {
	Set-Issue
}
Assert-Test "$case`: a triage of the workflow makes the issue the newest session of the workflow" ($r.Code -eq 0 -and $r.Text -match "> Issue\s+\S+ \S+ UTC\s+$([regex]::Escape($ids.CIssue))" -and $r.Text -notmatch "$([regex]::Escape($ids.CIssue)).*\(the whole job\)") "exit $($r.Code) :: $($r.Text)"

# ---- -WhatIf: the release worktree of a manual patch ----
$case = 'whatif patch without its worktree'
$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Claude', '-Kind', 'Patchback', '-WhatIf')
Assert-Test "$case`: the folder of the record, and the options of Patchback" ($r.Code -eq 0 -and $r.Text -match 'does not exist: the agent continues in the folder of the record' -and $r.Text.Contains("Folder:    $patchFolder") -and $r.Text.Contains("Command:   claude --resume $($ids.CPatchback) --model opus --effort xhigh <message>") -and $r.Text.Contains("PR:        $prMaster")) "exit $($r.Code) :: $($r.Text)"
$case = 'run patch without its worktree'
$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Claude', '-Kind', 'Patchback')
Assert-Test "$case`: the message tells the agent that its folder is gone" ($r.Code -eq 0 -and $r.Prompt.Contains("Папки ``$release``, в которой ты работал, больше нет") -and $r.Prompt.Contains("Папка записи и твоя рабочая папка: ``$patchFolder``.") -and $r.Scripts.Count -eq 1 -and $r.Scripts[0].Contains("Set-Location -LiteralPath '$patchFolder'")) "exit $($r.Code) :: $($r.Prompt) :: $($r.Text)"

$case = 'whatif no session of the kind'
$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Codex', '-Kind', 'Patchback', '-WhatIf')
Assert-Test "$case`: exit 1 with the reason" ($r.Code -eq 1 -and $r.Text -match 'have no Codex session' -and (Test-NoStart $r)) "exit $($r.Code) :: $($r.Text)"

# The release worktree is a scratch repository: on another branch, then on the branch of the patch, then used by another
# patch, whose run is this process.
$ErrorActionPreference = 'Continue'
git init -q -b other $release 2>&1 | Out-Null
$ErrorActionPreference = 'Stop'
$case = 'run patch on another branch'
$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Claude', '-Kind', 'Patchback')
Assert-Test "$case`: exit 0, the agent continues in the folder of the record" ($r.Code -eq 0 -and $r.Text -match 'is on the branch other, not on the branch of the patch' -and $r.Scripts.Count -eq 1 -and $r.Scripts[0].Contains("Set-Location -LiteralPath '$patchFolder'")) "exit $($r.Code) :: $($r.Text) :: $($r.Scripts -join ' | ')"
Assert-Test "$case`: the message tells the agent not to touch the worktree" ($r.Prompt.Contains("Рабочая копия релиза ``$release`` сейчас на ветке ``other``, а не на ветке патча ``$patchBranch``") -and $r.Prompt.Contains('ручной патч Patchback «STD CW20990101»')) $r.Prompt
Assert-Test "$case`: no first message of a command for the hooks of a patch" (-not (Test-Path -LiteralPath (Join-Path $patchFolder '.start-Claude.md'))) $patchFolder

$ErrorActionPreference = 'Continue'
git -C $release symbolic-ref HEAD "refs/heads/$patchBranch" 2>&1 | Out-Null
$ErrorActionPreference = 'Stop'
$case = 'whatif patch on its branch'
$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Claude', '-Kind', 'Patchback', '-WhatIf')
Assert-Test "$case`: the session continues in the release worktree" ($r.Code -eq 0 -and $r.Text.Contains("Folder:    $release") -and $r.Text -notmatch 'agent continues in the folder of the record') "exit $($r.Code) :: $($r.Text)"

$case = 'whatif finished patch'
# Patchback does not count a finished patch as a user of the release worktree: the session continues in the folder of
# the record.
$patchText = [IO.File]::ReadAllText((Join-Path $patchFolder 'patchback.json'))
$finishedState = $patchText | ConvertFrom-Json -AsHashtable
$finishedState.phase = 'finished'
Write-Json (Join-Path $patchFolder 'patchback.json') $finishedState
try {
	$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Claude', '-Kind', 'Patchback', '-WhatIf')
} finally {
	[IO.File]::WriteAllText((Join-Path $patchFolder 'patchback.json'), $patchText)
}
Assert-Test "$case`: the agent continues in the folder of the record" ($r.Code -eq 0 -and $r.Text -match 'The patch is finished, and the release worktree .+ is free for the next patch' -and $r.Text.Contains("Folder:    $patchFolder")) "exit $($r.Code) :: $($r.Text)"

$case = 'whatif worktree of another patch'
$otherPatch = Join-Path $root 'other-patch'
Write-Json (Join-Path $otherPatch 'patchback.json') ([ordered]@{ phase = 'implement'; claudeSession = $null })
$started = (Get-Process -Id $PID).StartTime.ToUniversalTime().ToString('o', [cultureinfo]::InvariantCulture)
$markFile = Join-Path $release '.git\patchback-run.json'
Write-Json $markFile ([ordered]@{ pid = $PID; processStartedAt = $started; folder = $otherPatch; task = 'other' })
try {
	$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Claude', '-Kind', 'Patchback', '-WhatIf')
} finally {
	Remove-Item -LiteralPath $markFile
}
Assert-Test "$case`: the agent continues in the folder of the record" ($r.Code -eq 0 -and $r.Text -match 'Another patch uses the release worktree' -and $r.Text.Contains("Folder:    $patchFolder") -and $r.Text -notmatch 'In use:') "exit $($r.Code) :: $($r.Text)"

$case = 'whatif patch that Patchback runs'
Write-Json $markFile ([ordered]@{ pid = $PID; processStartedAt = $started; folder = $patchFolder; task = $codingTask })
try {
	$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Claude', '-Kind', 'Patchback', '-WhatIf')
} finally {
	Remove-Item -LiteralPath $markFile
}
Assert-Test "$case`: in use, in the release worktree" ($r.Code -eq 0 -and $r.Text.Contains('In use:    Patchback runs this patch in another tab. Without -WhatIf, ResumeAgent stops.') -and $r.Text.Contains("Folder:    $release")) "exit $($r.Code) :: $($r.Text)"

$case = 'run patch after its run of Patchback'
# The mark of a run that ended: its process is not the one of the mark. The lock of the session that ResumeAgent takes
# is no run of Patchback.
Write-Json $markFile ([ordered]@{ pid = $PID; processStartedAt = '2000-01-01T00:00:00.0000000Z'; folder = $patchFolder; task = $codingTask })
try {
	$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Claude', '-Kind', 'Patchback')
} finally {
	Remove-Item -LiteralPath $markFile
}
Assert-Test "$case`: exit 0, the agent continues in the release worktree" ($r.Code -eq 0 -and $r.Scripts.Count -eq 1 -and $r.Scripts[0].Contains("Set-Location -LiteralPath '$release'") -and -not $r.Stopped) "exit $($r.Code) :: $($r.Text) :: $($r.Scripts -join ' | ')"

# ---- A run ----
$case = 'run claude'
$startFile = Join-Path $implFolder '.start-Claude.md'
$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Claude', '-Kind', 'Impl')
Assert-Test "$case`: exit 0, one division with the title, Claude alone below" ($r.Code -eq 0 -and $r.Divisions.Count -eq 1 -and $r.Divisions[0].Title -eq "$job $dash Claude: Impl" -and $r.Scripts.Count -eq 1 -and -not $r.Stopped) "exit $($r.Code) :: $($r.Text) :: $($r.Log)"
Assert-Test "$case`: the color of Impl" ($r.Divisions.Count -and ($r.Divisions[0].Arguments -join ' ') -match '--tabColor #FF8C00') ($r.Divisions[0].Arguments -join ' ')
$expected = ConvertTo-Quoted @('--add-dir', $worktreeTwo, '--resume', $ids.CImpl, '--model', 'opus', '--settings', $settingsFile)
Assert-Test "$case`: the pane resumes the session in the worktree" ((Get-AgentLine $r) -eq "`$agentArguments = @($expected)" -and $r.Scripts[0].Contains("Set-Location -LiteralPath '$worktree'") -and $r.Scripts[0].Contains("& 'claude' @agentArguments")) "$(Get-AgentLine $r) :: $($r.Scripts -join ' | ')"
Assert-Test "$case`: GetContext, then GetPR of each pull request once" ($r.Log.Contains("Background GetContext.ps1 $job -NoLogin") -and @($r.LogLines | Where-Object { $_ -eq "Background GetPR.ps1 $prOne -Job $job" }).Count -eq 1 -and $r.Log.Contains("Background GetPR.ps1 $prTwo -Job $job")) $r.Log
Assert-Test "$case`: the message has the work, its folders, the task, the job, the context, and the time of the last turn" (
	$r.Prompt.Contains("Это работа Impl «$job $dash Work». Файлы записи — в папке ``$implFolder``, а работаешь ты в ``$worktree``.") -and $r.Prompt.Contains("COD «Coding»") -and $r.Prompt.Contains("Workflow: «Feature».") -and
	$r.Prompt.Contains("Контекст задания сохранён заново: ``$contextFolder``") -and $r.Prompt.Contains("Твой последний ход был в $(Format-TestMinute -10) UTC")) $r.Prompt
Assert-Test "$case`: the comments after the last turn, older than the earlier copy, without the old and the pending ones" (
	$r.Prompt.Contains("$($prOne): новых после $(Format-TestMinute -10) UTC — 2. Свежая копия: ``$copyFolder``") -and $r.Prompt -match 'thread-reviewer, .* UTC, комментарий к src/a\.cs: \S+#thread' -and $r.Prompt -match 'approver, .* UTC, ревью APPROVED: \S+#review' -and
	-not $r.Prompt.Contains('#old') -and -not $r.Prompt.Contains('#draft')) $r.Prompt
Assert-Test "$case`: the pull request without a copy" ($r.Prompt.Contains("$($prTwo): GetPR не сохранил копию (exit code 1: test: the command failed)") -and $r.Text -match "GetPR gave no copy of $([regex]::Escape($prTwo))") $r.Prompt
$pointer = Join-Path $implFolder '.resume-partner-Claude.txt'
$pointerText = if (Test-Path -LiteralPath $pointer) { [IO.File]::ReadAllText($pointer) } else { '' }
Assert-Test "$case`: the file with the session file of the partner, to read on request, and the remarks of the hooks" ($r.Prompt.Contains("Путь к логу сессии твоего напарника Codex в этой работе записан в файле ``$pointer``") -and $pointerText -eq $sessionFiles.XImpl -and $r.Prompt.Contains('только если я попрошу') -and $r.Prompt.Contains('Если хук пришлёт замечания')) "$pointerText :: $($r.Prompt)"
Assert-Test "$case`: the message has no session ID of the partner, which would make it open for the other commands" (-not $r.Prompt.Contains($ids.XImpl)) $r.Prompt
Assert-Test "$case`: the lock file of the session is free after the run" (Test-LockFree $ids.CImpl) ''
Assert-Test "$case`: no mark for the Codex session of an important work, in which Claude works alone" (-not (Test-Path -LiteralPath (Join-Path $implFolder '.stale-Codex'))) ''
Assert-Test "$case`: no placeholder stays, and no line of the folder" ($r.Prompt -notmatch '\{[A-Z_]+\}' -and $r.Prompt -notmatch '(?m)^- $' -and -not $r.Prompt.Contains('Рабочая копия релиза') -and -not $r.Prompt.Contains('больше нет')) $r.Prompt
Assert-Test "$case`: the head that changed after the last turn of Claude" ($r.Prompt.Contains("После твоего последнего хода ветка изменилась") -and $r.Prompt.Contains("``$worktree``: ``$($earlierHead.Substring(0, 10))`` → ``$($worktreeHead.Substring(0, 10))`` (``git -C `"$worktree`" log --oneline $earlierHead..$worktreeHead``)")) $r.Prompt
Assert-Test "$case`: the hooks of Impl written again" ([IO.File]::ReadAllText($settingsFile).Contains('ImplHook.ps1')) ([IO.File]::ReadAllText($settingsFile))
Assert-Test "$case`: the message is the first message of a command for the hooks of Impl" ((Test-Path -LiteralPath $startFile) -and ([IO.File]::ReadAllText($startFile) -replace '\r\n', "`n").Trim() -eq ($r.Prompt -replace '\r\n', "`n").Trim()) $startFile
Assert-Test "$case`: the links of the top pane" ($r.Text.Contains("https://ediprod.test/ProcessTaskForJob/$codingTask") -and $r.Text.Contains("https://ediprod.test/WorkItem/$job") -and $r.Text.Contains($prTwo) -and $r.Text.Contains("Claude, Impl: $($ids.CImpl)") -and $r.Text.Contains("Codex: $($sessionFiles.XImpl)")) $r.Text

$case = 'run claude of an ordinary work'
# The sessions are out of date for Impl: the branch changed after the last turn of Claude. After this turn, only the
# Codex session is.
$implText = [IO.File]::ReadAllText((Join-Path $implFolder 'impl.json'))
$ordinary = $implText | ConvertFrom-Json -AsHashtable
$ordinary.important = $null
Write-Json (Join-Path $implFolder 'impl.json') $ordinary
try {
	$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Claude', '-Kind', 'Impl', '-WhatIf')
	$whatIf = $r.Text
	$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Claude', '-Kind', 'Impl')
} finally {
	[IO.File]::WriteAllText((Join-Path $implFolder 'impl.json'), $implText)
}
$mark = Join-Path $implFolder '.stale-Codex'
$markText = if (Test-Path -LiteralPath $mark) { [IO.File]::ReadAllText($mark) } else { '' }
Assert-Test "$case`: -WhatIf shows the reason for the Codex session" ($whatIf -match "Codex:\s+the branch changed in $([regex]::Escape($worktree)) after the sessions \($($earlierHead.Substring(0, 10)) → $($worktreeHead.Substring(0, 10))\)\. The next Impl starts a new Codex session") $whatIf
Assert-Test "$case`: exit 0, without Opus, and .stale-Codex with the reason for the next Impl" ($r.Code -eq 0 -and (Get-AgentLine $r) -notmatch "'--model'" -and $markText -match "^the branch changed in .+ after the sessions \($($earlierHead.Substring(0, 10)) → ") "exit $($r.Code) :: $markText :: $(Get-AgentLine $r) :: $($r.Text)"
Remove-Item -LiteralPath $mark -ErrorAction SilentlyContinue

$case = 'run codex without context'
Set-Fixture -Context ''
$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Codex')
$expected = ConvertTo-Quoted (@('resume', '-m', 'gpt-6.3-astra', '-c', 'model_reasoning_effort=xhigh', '-C', $worktree, $ids.XUAT))
Assert-Test "$case`: exit 0, Codex resumes the session of the UAT document" ($r.Code -eq 0 -and $r.Divisions.Count -eq 1 -and (Get-AgentLine $r) -eq "`$agentArguments = @($expected)" -and $r.Scripts[0].Contains("& 'codex' @agentArguments")) "exit $($r.Code) :: $(Get-AgentLine $r) :: $($r.Text)"
Assert-Test "$case`: the comments after the earlier copy, which is older than the last turn, read before GetContext copies it again" ($r.Prompt.Contains("$($prOne): новых после $(Format-TestMinute -8) UTC — 2.") -and $r.Prompt.Contains('#review') -and $r.Prompt.Contains('#thread')) $r.Prompt
Assert-Test "$case`: the context that GetContext did not save, and no partner" ($r.Prompt.Contains("GetContext не сохранил контекст задания заново (exit code 1: test: the command failed). Сохрани его сам: ``GetContext $job``") -and -not $r.Prompt.Contains('напарника') -and $r.Text -match 'GetContext gave no context of the job') $r.Prompt
Assert-Test "$case`: no line about the hooks, which Codex does not have" (-not $r.Prompt.Contains('Если хук пришлёт')) $r.Prompt

# ---- Sessions in use ----
$case = 'session of another process'
Set-Fixture -Open @($ids.CReview)
$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Claude')
Assert-Test "$case`: exit 1, no tab, no background command" ($r.Code -eq 1 -and $r.Text -match 'Another process runs this Claude session' -and (Test-NoStart $r)) "exit $($r.Code) :: $($r.Text) :: $($r.Log)"

$case = 'session of another ResumeAgent'
Set-Fixture
$lock = [IO.File]::Open((Join-Path $environment.Tmp "resumeagent-session-$($ids.CReview).lock"), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
try {
	$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Claude')
} finally {
	$lock.Dispose()
}
Assert-Test "$case`: exit 1, no tab, no background command" ($r.Code -eq 1 -and $r.Text -match 'Another ResumeAgent runs this Claude session' -and (Test-NoStart $r)) "exit $($r.Code) :: $($r.Text) :: $($r.Log)"

$case = 'work that Impl prepares'
$taskLock = [IO.File]::Open((Join-Path $environment.Tmp "impl-task-$codingTask.lock"), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
try {
	$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Claude', '-Kind', 'Impl')
} finally {
	$taskLock.Dispose()
}
Assert-Test "$case`: exit 1 while Impl keeps the lock file of the task, no tab, no background command" ($r.Code -eq 1 -and $r.Text -match "Impl runs for the task $codingTask in another tab: go on there" -and (Test-NoStart $r)) "exit $($r.Code) :: $($r.Text) :: $($r.Log)"
# A task of the workflow that is not in the record yet, such as a new iteration that Impl starts.
$taskLock = [IO.File]::Open((Join-Path $environment.Tmp "impl-task-$reviewTask.lock"), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
try {
	$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Claude', '-Kind', 'Impl')
} finally {
	$taskLock.Dispose()
}
Assert-Test "$case`: exit 1 also for a task of the workflow that is not in the record" ($r.Code -eq 1 -and $r.Text -match "Impl runs for the task $reviewTask in another tab" -and (Test-NoStart $r)) "exit $($r.Code) :: $($r.Text) :: $($r.Log)"

$case = 'work in a tab of Impl'
$runFile = Join-Path $environment.Runs "$PID.json"
Write-Json $runFile ([ordered]@{ schema = 1; pid = $PID; processStartedAt = $started; command = 'Impl'; title = 'Work tab'; job = $job; task = $codingTask; folder = $implFolder })
try {
	$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Claude', '-Kind', 'Impl', '-WhatIf')
} finally {
	Remove-Item -LiteralPath $runFile
}
Assert-Test "$case`: -WhatIf shows that the top pane of Impl runs the work" ($r.Code -eq 0 -and $r.Text.Contains('In use:    Impl runs this record in another tab (Work tab). Without -WhatIf, ResumeAgent stops.')) "exit $($r.Code) :: $($r.Text)"

$case = 'session started in the meantime'
Set-Fixture -OpenLater @($ids.CImpl)
Remove-Item -LiteralPath $startFile -Force -ErrorAction SilentlyContinue
$r = Invoke-Resume @('-Task', $codingTask, '-Agent', 'Claude', '-Kind', 'Impl')
Assert-Test "$case`: exit 1, the pane of the agent stops without its message" ($r.Code -eq 1 -and $r.Text -match 'Another process runs this Claude session \S+, which started while ResumeAgent prepared the message' -and $r.Divisions.Count -eq 1 -and $r.Stopped -and -not $r.Prompt -and -not (Test-Path -LiteralPath $startFile)) "exit $($r.Code) :: $($r.Text) :: $($r.Log)"
Assert-Test "$case`: the lock file of the session is free after the error" (Test-LockFree $ids.CImpl) ''

# ---- Get-OpenAgentSessions of the other commands: the lock file of a ResumeAgent ----
$case = 'session that ResumeAgent prepares'
. (Join-Path $root 'scripts\Common\Platform.ps1')
. (Join-Path $root 'scripts\Common\AgentWork.ps1')
$held = [IO.File]::Open((Get-ResumeAgentLockPath $ids.CReview), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
try {
	$others = @(Get-OpenAgentSessions @($ids.CReview, $ids.CImpl))
	$own = @(Get-OpenAgentSessions @($ids.CReview) -OwnLock $held)
} finally {
	$held.Dispose()
}
$after = @(Get-OpenAgentSessions @($ids.CReview))
Assert-Test "$case`: open for the other commands, not for its own ResumeAgent, and not after its end" ($others.Count -eq 1 -and $others[0] -eq $ids.CReview -and -not $own.Count -and -not $after.Count) "others: $($others -join ', ') :: own: $($own -join ', ') :: after: $($after -join ', ')"

# ---- Arguments ----
$case = 'arguments'
Set-Fixture
$r = Invoke-Resume @('-Task', $codingTask)
Assert-Test "$case`: no agent" ($r.Code -eq 1 -and $r.Text -match 'Give the agent' -and -not $r.Log) "exit $($r.Code) :: $($r.Text)"
$r = Invoke-Resume @('-Task', 'WI01234567', '-Agent', 'Claude')
Assert-Test "$case`: not a task" ($r.Code -eq 1 -and $r.Text -match 'is not the key or the ediProd link of a task' -and -not $r.Log) "exit $($r.Code) :: $($r.Text)"

Complete-Test
