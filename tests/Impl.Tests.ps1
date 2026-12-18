# Impl.ps1 without a job and a pull request: a new important work (Claude alone with --model opus, the decisions first),
# -Important for a work that continues (after a finished round, during the implementation, with code and no checkpoint,
# after only a merge or a fast-forward, and with an own commit), the new rounds of an important work with and without
# decisions, -Ordinary for an important work (before the code, in the checks of the round, and with a new round), and
# an ordinary work with Codex. The first messages have the rules of the design documents (Prompts\Design
# documents.md). Each new work and new round gets passFlow 2. -Continue continues the work
# of the worktree, and the work with the name, without the question. A scratch copy of the scripts:
# Common\CodexSession.ps1 is a stub that gives the session codex-stub, Common\ImplSpec.ps1 is a stub without
# specifications, and the other child scripts that reach ediProd or GitHub (GetContext.ps1, GetPR.ps1, TakeTask.ps1,
# EdiLogin.ps1) stop with an error. A wrapper script in the root of the test dot-sources the barrier (TestBarrier.ps1),
# sets global aliases for Get-TerminalProgram (a path that nothing starts) and Invoke-OwnTabCommand (it records the
# arguments of the division of the tab), and runs the copy of Impl.ps1 with -NoLogin: a call to ediProd, GitHub, an
# agent, or an editor that a case does not plan stops Impl with an error instead of a sign-in. The worktree is a scratch
# repository, and the answers come as redirected input. Without a job and a pull request, Impl starts no GetContext and
# no GetPR. The work of the -Continue case in the worktree is in the folder of a job, from the mark of the branch, but
# its state has no job. The panes of the agents do not run.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'Impl'
$environment = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
Set-Content -LiteralPath (Join-Path $copy 'Common\CodexSession.ps1') -Value 'Write-Output (ConvertTo-Json -Compress @{ id = "codex-stub"; forked = $false; error = $null })' -Encoding utf8
Set-Content -LiteralPath (Join-Path $copy 'Common\ImplSpec.ps1') -Value 'param([string]$Folder)' -Encoding utf8
$repo = New-TestRepository (Join-Path $root 'repo') -Branch 'work'
$statement = Join-Path $root 'statement.md'
Set-Content -LiteralPath $statement -Value 'Сделать b.txt.' -Encoding utf8
$tasks = Join-Path $environment.Tmp 'Tasks'
$tabLog = Join-Path $root 'tab.log'
$wrapper = Join-Path $root 'wrapper.ps1'
$wrapperText = @'
# Runs the scratch copy of Impl.ps1 after the barrier, with a terminal that nothing starts and a division of the tab that
# records its arguments as one line of JSON in IMPL_TEST_LOG. An alias comes before a function of the script with the
# same name, and a later alias of the barrier's name wins.
function global:Get-TestTerminal { 'C:\fake\terminal' }
function global:Invoke-TestOwnTab {
	param([string]$Terminal, [string]$Title, [object[]]$Arguments, [string]$Name, [scriptblock]$Waiting)
	[IO.File]::AppendAllText($env:IMPL_TEST_LOG, (ConvertTo-Json -Compress -InputObject @($Arguments | ForEach-Object { "$_" })) + "`n")
	[pscustomobject]@{ Code = 0; Output = @() }
}
Set-Alias -Name Get-TerminalProgram -Value Get-TestTerminal -Scope Global
Set-Alias -Name Invoke-OwnTabCommand -Value Invoke-TestOwnTab -Scope Global
# Impl ends with exit 0, and its trap with exit 1.
& (Join-Path $PSScriptRoot 'scripts\Impl.ps1') @args
exit $LASTEXITCODE
'@
Set-Content -LiteralPath $wrapper -Value ". '$($testBarrier.Replace("'", "''"))'`n$wrapperText" -Encoding utf8
$env:IMPL_TEST_LOG = $tabLog

# Runs Impl with -NoLogin in the worktree with the answers as redirected input, and checks its exit code. Returns the
# name of the case, the output, and the arguments of each division of the tab.
function Invoke-Impl {
	param([string]$Name, [string[]]$Arguments, [string]$Answers)
	Remove-Item -LiteralPath $tabLog -ErrorAction SilentlyContinue
	Push-Location -LiteralPath $repo
	try {
		$run = Invoke-TestScript -Script $wrapper -Arguments (@($Arguments) + '-NoLogin') -InputLines $Answers
	} finally {
		Pop-Location
	}
	Assert-Test "$Name`: exit 0" ($run.Code -eq 0) "exit $($run.Code) :: $($run.Text)"
	$divisions = @(if (Test-Path -LiteralPath $tabLog) { [IO.File]::ReadAllLines($tabLog) | Where-Object { $_ } | ForEach-Object { , @(ConvertFrom-Json $_) } })
	[pscustomobject]@{ Name = $Name; Text = $run.Text; Divisions = $divisions }
}

# Checks the division of the tab of a run: one division, the number of panes below the pane of Impl (split-pane), the
# agents of the panes in their order, and whether Claude runs with --model opus.
function Assert-Tab {
	param([object]$Run, [int]$Panes, [string[]]$Agents, [bool]$Opus)
	$divisions = @($Run.Divisions)
	Assert-Test "$($Run.Name): one division of the tab" ($divisions.Count -eq 1) "$($divisions.Count) divisions :: $($Run.Text)"
	$arguments = if ($divisions.Count) { @($divisions[0]) } else { @() }
	$scripts = Get-TestPaneScripts $arguments
	$seen = @($scripts | ForEach-Object { if ($_ -match "(?m)^& '([^']+)' @agentArguments") { $Matches[1] } })
	$claude = @($scripts | Where-Object { $_ -match "(?m)^& 'claude'" })[0]
	Assert-Test "$($Run.Name): split-pane $Panes" (@($arguments | Where-Object { $_ -eq 'split-pane' }).Count -eq $Panes) ($arguments -join ' ')
	Assert-Test "$($Run.Name): the agents $($Agents -join ', ')" (($seen -join ', ') -eq ($Agents -join ', ')) ($seen -join ', ')
	Assert-Test "$($Run.Name): claude $(if ($Opus) { 'with' } else { 'without' }) --model opus" ([bool]($claude -and $claude.Contains("'--model', 'opus'")) -eq $Opus) $claude
}

function Read-WorkState { param([string]$Folder) [IO.File]::ReadAllText((Join-Path $Folder 'impl.json')) | ConvertFrom-Json -AsHashtable -DateKind String }
function Save-WorkState { param([string]$Folder, [object]$State) Set-Content -LiteralPath (Join-Path $Folder 'impl.json') -Value (ConvertTo-Json $State -Depth 10) -Encoding utf8 }
function Read-WorkFile { param([string]$Folder, [string]$Name) $path = Join-Path $Folder $Name; if (Test-Path -LiteralPath $path -PathType Leaf) { [IO.File]::ReadAllText($path) } else { '' } }
# The folder of the work whose name matches the wildcard.
function Find-Work { param([string]$Like) @(Get-ChildItem -LiteralPath $tasks -Directory -ErrorAction SilentlyContinue | Where-Object Name -Like $Like)[0].FullName }
function Assert-PassFlow { param([string]$Name, [string]$Folder) $value = (Read-WorkState $Folder).passFlow; Assert-Test "$Name`: passFlow 2" ($value -eq 2) "passFlow '$value'" }
function Reset-Repo { $null = Invoke-TestGit -C $repo checkout -q -- .; $null = Invoke-TestGit -C $repo clean -fdq }
# One line of the output of git, such as a commit.
function Get-GitLine { (@(Invoke-TestGit @args) -join "`n").Trim() }
# A new ordinary work: the branch yes. Impl does not ask about plans.
function New-OrdinaryWork {
	param([string]$Name, [string]$Like)
	$run = Invoke-Impl $Name @('-WorkItem', '-', '-PullRequest', '-', '-Name', $Name, '-Statement', $statement) "y`n"
	$folder = Find-Work $Like
	Assert-Test "$($run.Name): the folder of the work" ([bool]$folder) $run.Text
	Assert-PassFlow $run.Name $folder
	$folder
}

$case = 'new important work'
$run = Invoke-Impl $case @('-Important', '-WorkItem', '-', '-PullRequest', '-', '-Name', 'Important test', '-Statement', $statement) "y`n"
Assert-Tab $run 1 @('claude') $true
$work = Find-Work '*'
Assert-Test "$case`: the folder of the work" ([bool]$work) $run.Text
$state = Read-WorkState $work
Assert-Test "$case`: phase decisions" ($state.phase -eq 'decisions') "$($state.phase)"
Assert-Test "$case`: planning none" ($state.planning -eq 'none') "$($state.planning)"
Assert-Test "$case`: important, with decisions" ($state.important -and $state.important.decisions -eq $true) (ConvertTo-Json -Compress $state.important)
Assert-Test "$case`: no Codex session" (-not $state.sessions.Codex) "$($state.sessions.Codex)"
Assert-PassFlow $case $work
Assert-Test "$case`: Prompt_Claude.md, and no Prompt_Codex.md" ((Test-Path -LiteralPath (Join-Path $work 'Prompt_Claude.md')) -and -not (Test-Path -LiteralPath (Join-Path $work 'Prompt_Codex.md'))) ''
$prompt = Read-WorkFile $work 'Prompt_Claude.md'
Assert-Test "$case`: the prompt of an important work" ($prompt.Contains('ответственную работу')) $prompt
Assert-Test "$case`: the first step is the decisions" ($prompt.Contains('Фаза: решения до кода')) $prompt
Assert-Test "$case`: the prompt has no placeholders" (-not (Test-TestPlaceholders $prompt)) $prompt
Assert-Test "$case`: the prompt has the rules of the design documents before the first step" ($prompt -match '(?s)\n## Документы дизайна: правки и вопросы авторам\n.*\n## Первый шаг\n') $prompt
$startFiles = @(Get-ChildItem -LiteralPath $environment.Tmp -File -Filter 'impl-*' | ForEach-Object Name)
Assert-Test "$case`: a start file for Claude only" (@($startFiles | Where-Object { $_ -like '*.right' }).Count -eq 1 -and -not @($startFiles | Where-Object { $_ -like '*.left' }).Count) ($startFiles -join ', ')
$journal = @((Read-WorkFile $work 'Journal.md') -split "`n" | Where-Object { $_ -match '^## ' })
Assert-Test "$case`: the journal has the start and the important work" (@($journal | Where-Object { $_ -match 'раунд 1, начало работы$' }).Count -eq 1 -and @($journal | Where-Object { $_ -match 'раунд 1, ответственная работа$' }).Count -eq 1) ($journal -join ' | ')
Assert-Test "$case`: the pane tells the mode, and how to leave it" ($run.Text -match 'Mode\s+important: Claude writes alone.*Impl -Ordinary') $run.Text

$case = 'late entry after a finished round'
$state.important = $null
$state.phase = 'done'
$state.summaryAt = '2026-11-28T00:00:00Z'
$state.finishedAt = '2026-11-28T00:00:00Z'
$state.sessions.Codex = 'old-codex'
Save-WorkState $work $state
$run = Invoke-Impl $case @($work, '-Important') ''
Assert-Tab $run 1 @('claude') $true
$state = Read-WorkState $work
Assert-Test "$case`: phase decisions" ($state.phase -eq 'decisions') "$($state.phase)"
Assert-Test "$case`: retro finished" ($state.important.retro -eq 'finished') "$($state.important.retro)"
Assert-Test "$case`: no summaryAt" (-not $state.summaryAt) "$($state.summaryAt)"
Assert-Test "$case`: the Codex session stays" ($state.sessions.Codex -eq 'old-codex') "$($state.sessions.Codex)"
$prompt = Read-WorkFile $work 'Prompt_Claude.md'
Assert-Test "$case`: the prompt of an important work" ($prompt.Contains('ответственную работу')) $prompt
Assert-Test "$case`: the prompt tells that the decisions come after the code" ($prompt.Contains('после кода')) $prompt

$case = 'new round without decisions'
$run = Invoke-Impl $case @($work, '-NewRound', '-Statement', $statement) "n`n"
Assert-Tab $run 1 @('claude') $true
$state = Read-WorkState $work
Assert-Test "$case`: round 2" ($state.round -eq 2) "$($state.round)"
Assert-Test "$case`: phase implement" ($state.phase -eq 'implement') "$($state.phase)"
Assert-Test "$case`: no decisions" ($state.important.decisions -eq $false) (ConvertTo-Json -Compress $state.important)
Assert-Test "$case`: no retro" (-not $state.important.retro) "$($state.important.retro)"
Assert-Test "$case`: no checks" (@($state.important.checks).Count -eq 0) (ConvertTo-Json -Compress $state.important)
Assert-PassFlow $case $work
$archived = @(Get-ChildItem -LiteralPath (Join-Path $work 'Rounds\1') -ErrorAction SilentlyContinue | ForEach-Object Name)
Assert-Test "$case`: the files of round 1 are in Rounds\1" ($archived -contains 'Task.md' -and (Test-Path -LiteralPath (Join-Path $work 'Task.md'))) ($archived -join ', ')

$case = 'new round with decisions'
$run = Invoke-Impl $case @($work, '-NewRound', '-Statement', $statement) "y`n"
Assert-Tab $run 1 @('claude') $true
$state = Read-WorkState $work
Assert-Test "$case`: round 3" ($state.round -eq 3) "$($state.round)"
Assert-Test "$case`: phase decisions" ($state.phase -eq 'decisions') "$($state.phase)"
Assert-Test "$case`: decisions" ($state.important.decisions -eq $true) (ConvertTo-Json -Compress $state.important)
Assert-PassFlow $case $work

# Runs Impl for a failure: returns the exit code and the output.
function Invoke-ImplFailure {
	param([string[]]$Arguments)
	Remove-Item -LiteralPath $tabLog -ErrorAction SilentlyContinue
	Push-Location -LiteralPath $repo
	try { Invoke-TestScript -Script $wrapper -Arguments (@($Arguments) + '-NoLogin') -InputLines '' } finally { Pop-Location }
}

$case = 'ordinary again before the code'
# The Claude session can continue, but it has the rules of an important work: the agents start new sessions.
$state = Read-WorkState $work
$oldClaude = $state.sessions.Claude
$project = Get-TestClaudeProjectFolder -ConfigFolder $environment.Claude -Folder $repo
$null = New-Item -ItemType Directory -Force $project
Set-Content -LiteralPath (Join-Path $project "$oldClaude.jsonl") -Value '{}' -Encoding utf8
Set-Content -LiteralPath (Join-Path $work 'Decisions.md') -Value 'Решения.' -Encoding utf8
$r = Invoke-ImplFailure @($work, '-Ordinary', '-Important')
Assert-Test "$case`: not with -Important" ($r.Code -ne 0 -and $r.Text.Contains('Give -Important or -Ordinary, not both')) "exit $($r.Code) :: $($r.Text)"
$run = Invoke-Impl $case @($work, '-Ordinary') ''
Assert-Tab $run 2 @('codex', 'claude') $false
$state = Read-WorkState $work
Assert-Test "$case`: not important, phase implement, round 3" ($null -eq $state.important -and $state.phase -eq 'implement' -and $state.round -eq 3) "$($state.phase), round $($state.round) :: $(ConvertTo-Json -Compress $state.important)"
Assert-Test "$case`: new sessions" ($state.sessions.Claude -and $state.sessions.Claude -ne $oldClaude -and $state.sessions.Codex -eq 'codex-stub') (ConvertTo-Json -Compress $state.sessions)
$prompt = Read-WorkFile $work 'Prompt_Claude.md'
Assert-Test "$case`: the prompt of an ordinary work, with the decisions as a file of the work" (-not $prompt.Contains('ответственную работу') -and $prompt.Contains('Decisions.md') -and -not (Test-TestPlaceholders $prompt)) $prompt
Assert-Test "$case`: Prompt_Codex.md" (Test-Path -LiteralPath (Join-Path $work 'Prompt_Codex.md')) ''
Assert-Test "$case`: the two prompts have the rules of the design documents" ($prompt.Contains('## Документы дизайна: правки и вопросы авторам') -and (Read-WorkFile $work 'Prompt_Codex.md').Contains('## Документы дизайна: правки и вопросы авторам')) $prompt
Assert-Test "$case`: the notices" ($run.Text.Contains('The work becomes ordinary (-Ordinary): Codex gets its pane') -and $run.Text.Contains('its Claude session has the rules of an important work') -and $run.Text -notmatch 'Mode\s+important') $run.Text
$journal = @((Read-WorkFile $work 'Journal.md') -split "`n" | Where-Object { $_ -match '^## ' })
Assert-Test "$case`: the journal" (@($journal | Where-Object { $_ -match 'раунд 3, обычная работа$' }).Count -eq 1 -and (Read-WorkFile $work 'Journal.md').Contains('с фазы decisions')) ($journal -join ' | ')
$run = Invoke-Impl "$case, again" @($work, '-Ordinary') ''
Assert-Test "$case`: -Ordinary for an ordinary work changes nothing" ((Read-WorkState $work).phase -eq 'implement' -and $run.Text -notmatch 'becomes ordinary') $run.Text

$case = 'ordinary again in the checks of the round'
$state = Read-WorkState $work
$state.important = [ordered]@{ flow = 1; since = '2026-11-28T00:00:00Z'; decisions = $true; retro = $null; checks = @(); acceptances = @() }
$state.phase = 'review'
Save-WorkState $work $state
$r = Invoke-ImplFailure @($work, '-Ordinary')
Assert-Test "$case`: Impl stops before the tab" ($r.Code -ne 0 -and $r.Text.Contains('is in the checks of an important work (review)') -and -not (Test-Path -LiteralPath $tabLog)) "exit $($r.Code) :: $($r.Text)"
Assert-Test "$case`: the work stays important" ([bool](Read-WorkState $work).important -and (Read-WorkState $work).phase -eq 'review') ''
$run = Invoke-Impl "$case, new round" @($work, '-Ordinary', '-NewRound', '-Statement', $statement) ''
Assert-Tab $run 2 @('codex', 'claude') $false
$state = Read-WorkState $work
Assert-Test "$case`: a new round is ordinary, without the question about the decisions" ($null -eq $state.important -and $state.round -eq 4 -and $state.phase -eq 'implement' -and $run.Text -notmatch 'add behavior') "$($state.phase), round $($state.round) :: $($run.Text)"
$journal = @((Read-WorkFile $work 'Journal.md') -split "`n" | Where-Object { $_ -match '^## ' })
Assert-Test "$case`: the journal of the new round" (@($journal | Where-Object { $_ -match 'раунд 4, обычная работа$' }).Count -eq 1) ($journal -join ' | ')

$case = 'ordinary work'
$run = Invoke-Impl $case @('-WorkItem', '-', '-PullRequest', '-', '-Name', 'Ordinary test', '-Statement', $statement) "y`n"
Assert-Tab $run 2 @('codex', 'claude') $false
$ordinary = Find-Work 'Ordinary_test*'
Assert-Test "$case`: the folder of the work" ([bool]$ordinary) $run.Text
$state = Read-WorkState $ordinary
Assert-Test "$case`: phase implement" ($state.phase -eq 'implement') "$($state.phase)"
Assert-Test "$case`: no plans, and no question about them" ($state.planning -eq 'none' -and $run.Text -notmatch 'Plan first') "$($state.planning) :: $($run.Text)"
Assert-Test "$case`: not important" ($null -eq $state.important) (ConvertTo-Json -Compress $state.important)
Assert-Test "$case`: the Codex session of the stub" ($state.sessions.Codex -eq 'codex-stub') "$($state.sessions.Codex)"
Assert-Test "$case`: Prompt_Codex.md" (Test-Path -LiteralPath (Join-Path $ordinary 'Prompt_Codex.md')) ''
Assert-PassFlow $case $ordinary

$case = 'late entry during the implementation'
# Code and a second checkpoint, and a Claude session that continues: its transcript changed now.
Set-Content -LiteralPath (Join-Path $repo 'b.txt') -Value 'two' -Encoding utf8
$state.checkpoints = @($state.checkpoints) + @([ordered]@{ n = 1; commit = $state.checkpoints[0].commit; tree = 'other'; head = $state.checkpoints[0].head; repos = @(); at = '2026-11-28T00:00:00Z'; note = 'x' })
Save-WorkState $ordinary $state
$project = Get-TestClaudeProjectFolder -ConfigFolder $environment.Claude -Folder $repo
$null = New-Item -ItemType Directory -Force $project
Set-Content -LiteralPath (Join-Path $project "$($state.sessions.Claude).jsonl") -Value '{}' -Encoding utf8
$run = Invoke-Impl $case @($ordinary, '-Important') ''
Assert-Tab $run 1 @('claude') $true
$state = Read-WorkState $ordinary
Assert-Test "$case`: phase decisions" ($state.phase -eq 'decisions') "$($state.phase)"
Assert-Test "$case`: retro partial" ($state.important.retro -eq 'partial') "$($state.important.retro)"
$start = Read-WorkFile $ordinary '.start-Claude.md'
Assert-Test "$case`: the prompt of a session that continues" ($start.Contains('Продолжаем работу')) $start
Assert-Test "$case`: the prompt tells that the work became important" ($start.Contains('Работа стала ответственной')) $start
Assert-Test "$case`: the first step is the decisions" ($start.Contains('Фаза: решения до кода')) $start
Assert-Test "$case`: the prompt tells that it happened during the implementation" ($start.Contains('во время реализации')) $start

$case = 'late entry with code and no checkpoint'
Reset-Repo
$two = New-OrdinaryWork 'Ordinary two' 'Ordinary_two*'
Set-Content -LiteralPath (Join-Path $repo 'new.txt') -Value 'new' -Encoding utf8
$run = Invoke-Impl $case @($two, '-Important') ''
Assert-Tab $run 1 @('claude') $true
$state = Read-WorkState $two
Assert-Test "$case`: one checkpoint, of the start" (@($state.checkpoints).Count -eq 1) "$(@($state.checkpoints).Count)"
Assert-Test "$case`: phase decisions" ($state.phase -eq 'decisions') "$($state.phase)"
Assert-Test "$case`: retro partial" ($state.important.retro -eq 'partial') "$($state.important.retro)"

$case = 'late entry after a merge only'
# A merge of another branch alone is no code of the work.
Reset-Repo
$three = New-OrdinaryWork 'Ordinary three' 'Ordinary_three*'
$before = Get-GitLine -C $repo rev-parse HEAD
$null = Invoke-TestGit -C $repo checkout -q -b other
Set-Content -LiteralPath (Join-Path $repo 'other.txt') -Value 'other' -Encoding utf8
$null = Invoke-TestGit -C $repo add -A
$null = Invoke-TestGit -C $repo commit -q -m other
$null = Invoke-TestGit -C $repo checkout -q work
$null = Invoke-TestGit -C $repo merge -q --no-ff -m merge other
$merges = Get-GitLine -C $repo rev-list --merges --count HEAD
$branch = Get-GitLine -C $repo branch --show-current
$parent = Get-GitLine -C $repo rev-parse 'HEAD^1'
$changes = Get-GitLine -C $repo status --porcelain
Assert-Test "$case`: the preparation: one merge of other into work, and no other change" ($merges -eq '1' -and $branch -eq 'work' -and $parent -eq $before -and -not $changes -and (Test-Path -LiteralPath (Join-Path $repo 'other.txt'))) "merges $merges, branch $branch, first parent $parent (start $before), changes '$changes'"
$run = Invoke-Impl $case @($three, '-Important') ''
Assert-Tab $run 1 @('claude') $true
$state = Read-WorkState $three
Assert-Test "$case`: phase decisions" ($state.phase -eq 'decisions') "$($state.phase)"
Assert-Test "$case`: no retro" (-not $state.important.retro) "$($state.important.retro)"

$case = 'late entry after a fast-forward only'
# A fast-forward to the base branch is no code of the work either.
Reset-Repo
$four = New-OrdinaryWork 'Ordinary four' 'Ordinary_four*'
$state = Read-WorkState $four
$state.base = [ordered]@{ ref = 'origin/master'; commit = $state.base.commit }
Save-WorkState $four $state
$before = Get-GitLine -C $repo rev-parse HEAD
$null = Invoke-TestGit -C $repo branch -f master work
$null = Invoke-TestGit -C $repo checkout -q master
Set-Content -LiteralPath (Join-Path $repo 'm1.txt') -Value 'm1' -Encoding utf8
$null = Invoke-TestGit -C $repo add -A
$null = Invoke-TestGit -C $repo commit -q -m m1
$master = Get-GitLine -C $repo rev-parse master
$null = Invoke-TestGit -C $repo checkout -q work
$null = Invoke-TestGit -C $repo merge -q --ff-only master
$head = Get-GitLine -C $repo rev-parse HEAD
$parent = Get-GitLine -C $repo rev-parse 'HEAD~1'
$branch = Get-GitLine -C $repo branch --show-current
Assert-Test "$case`: the preparation: work moved to the commit of master by a fast-forward" ($head -eq $master -and $head -ne $before -and $parent -eq $before -and $branch -eq 'work') "HEAD $head, master $master, parent $parent, start $before, branch $branch"
$run = Invoke-Impl $case @($four, '-Important') ''
Assert-Tab $run 1 @('claude') $true
$state = Read-WorkState $four
Assert-Test "$case`: phase decisions" ($state.phase -eq 'decisions') "$($state.phase)"
Assert-Test "$case`: no retro" (-not $state.important.retro) "$($state.important.retro)"

$case = 'late entry with an own commit'
# The same work, ordinary again, with an own commit after the fast-forward.
$state.important = $null
$state.phase = 'implement'
Save-WorkState $four $state
Set-Content -LiteralPath (Join-Path $repo 'own.txt') -Value 'own' -Encoding utf8
$null = Invoke-TestGit -C $repo add -A
$null = Invoke-TestGit -C $repo commit -q -m own
$parent = Get-GitLine -C $repo rev-parse 'HEAD~1'
$files = Get-GitLine -C $repo show --name-only --format= HEAD
Assert-Test "$case`: the preparation: an own commit on the commit of master" ($parent -eq $master -and $files -eq 'own.txt') "parent $parent, master $master, files '$files'"
$run = Invoke-Impl $case @($four, '-Important') ''
Assert-Tab $run 1 @('claude') $true
$state = Read-WorkState $four
Assert-Test "$case`: phase decisions" ($state.phase -eq 'decisions') "$($state.phase)"
Assert-Test "$case`: retro partial" ($state.important.retro -eq 'partial') "$($state.important.retro)"

$case = '-Continue in the worktree of a work'
# A work of a job in this worktree: the mark of the branch gives the job, and the folder of the job has a copy of
# a work. The branch yes; -Continue answers the question whether to continue the work of the worktree.
$null = Invoke-TestGit -C $repo config branch.work.ediprodJob WI01234567
$jobWorks = Join-Path $environment.Tmp 'ediProd.WIs\WI01234567_Test\Impl'
$null = New-Item -ItemType Directory -Force $jobWorks
Copy-Item -LiteralPath $ordinary -Destination (Join-Path $jobWorks 'Job_work') -Recurse
$resumed = @((Read-WorkState (Join-Path $jobWorks 'Job_work')).resumedAt | Where-Object { $_ }).Count
$run = Invoke-Impl $case @('-Continue') 'y'
Assert-Test "$case`: no question to continue" ($run.Text -match 'The work "Job_work" \(round \d+, \w+\) is in this worktree\. Continue it\? Yes \(-Continue\)\.' -and $run.Text -notmatch 'Continue it\? \[') $run.Text
$after = @((Read-WorkState (Join-Path $jobWorks 'Job_work')).resumedAt | Where-Object { $_ }).Count
Assert-Test "$case`: the work of the job continues" ($run.Text -match '(?m)^Work: Ordinary test \(round \d+, \w+, important\) in ' -and $after -eq $resumed + 1) "resumedAt $resumed -> $after :: $($run.Text)"
# The case below has no job.
$null = Invoke-TestGit -C $repo config --unset branch.work.ediprodJob

$case = '-Continue of a work with the name'
$run = Invoke-Impl $case @('-Continue', '-WorkItem', '-', '-PullRequest', '-', '-Name', 'Ordinary test', '-Statement', $statement) 'y'
Assert-Test "$case`: no question to continue" ($run.Text -match 'A work with this name exists in this worktree: .+Ordinary_test \(\w+\)\. Continue it\? Yes \(-Continue\)\.' -and $run.Text -notmatch 'Continue it\? \[') $run.Text
Assert-Test "$case`: the work continues" ($run.Text -match '(?m)^Work: Ordinary test \(round \d+, \w+, important\) in ') $run.Text

$case = 'Codex after a Claude session that ResumeAgent continued'
# ResumeAgent continued the Claude session when the sessions were out of date (.stale-Codex): the Claude session
# continues, the Codex session is new, and the mark counts once.
Reset-Repo
$five = New-OrdinaryWork 'Ordinary five' 'Ordinary_five*'
$state = Read-WorkState $five
Set-Content -LiteralPath (Join-Path $project "$($state.sessions.Claude).jsonl") -Value '{}' -Encoding utf8
Set-Content -LiteralPath (Join-Path $five '.seen-Codex') -Value '' -Encoding utf8
Set-Content -LiteralPath (Join-Path $five '.stale-Codex') -Value 'the branch changed after the sessions (test)' -Encoding utf8
$run = Invoke-Impl $case @($five) ''
Assert-Tab $run 2 @('codex', 'claude') $false
Assert-Test "$case`: the notice of the new Codex session" ($run.Text.Contains('Codex starts a new session: the branch changed after the sessions (test), and ResumeAgent continued only the Claude session after that.') -and $run.Text -notmatch 'The agents start new sessions') $run.Text
Assert-Test "$case`: the marks of the old Codex session go" (-not (Test-Path -LiteralPath (Join-Path $five '.stale-Codex')) -and -not (Test-Path -LiteralPath (Join-Path $five '.seen-Codex'))) ''
Assert-Test "$case`: the Claude session continues" ((Read-WorkState $five).sessions.Claude -eq $state.sessions.Claude) "$((Read-WorkState $five).sessions.Claude)"

$case = 'new work with -PlanFirst'
# The agents plan first only with -PlanFirst: the work starts at the phase plan. The branch yes.
$run = Invoke-Impl $case @('-PlanFirst', '-WorkItem', '-', '-PullRequest', '-', '-Name', 'Planned test', '-Statement', $statement) "y`n"
Assert-Tab $run 2 @('codex', 'claude') $false
$planned = Find-Work 'Planned_test*'
$state = if ($planned) { Read-WorkState $planned }
Assert-Test "$case`: the plans of the agents, at the phase plan" ($state -and $state.planning -eq 'agents' -and $state.phase -eq 'plan') "$($state.planning), $($state.phase) :: $($run.Text)"
Assert-Test "$case`: no question about the plans" ($run.Text -notmatch 'Plan first') $run.Text

$case = '-PlanFirst for a round that continues'
$run = Invoke-Impl $case @('-Continue', '-PlanFirst', '-WorkItem', '-', '-PullRequest', '-', '-Name', 'Ordinary five', '-Statement', $statement) 'y'
$state = Read-WorkState $five
Assert-Test "$case`: the notice, and the round stays as it is" ($run.Text.Contains('Impl ignores -PlanFirst: the round continues') -and $state.round -eq 1 -and $state.planning -eq 'none' -and $state.phase -eq 'implement') "round $($state.round), $($state.planning), $($state.phase) :: $($run.Text)"

$case = 'new round with -PlanFirst'
$run = Invoke-Impl $case @($five, '-NewRound', '-PlanFirst', '-Statement', $statement) ''
$state = Read-WorkState $five
Assert-Test "$case`: round 2 with the plans of the agents, at the phase plan" ($state.round -eq 2 -and $state.planning -eq 'agents' -and $state.phase -eq 'plan') "round $($state.round), $($state.planning), $($state.phase) :: $($run.Text)"

$case = '-PlanFirst with -Plan'
Push-Location -LiteralPath $repo
try {
	$bad = Invoke-TestScript -Script $wrapper -Arguments @('-PlanFirst', '-Plan', $statement, '-NoLogin') -InputLines ''
} finally {
	Pop-Location
}
Assert-Test "$case`: Impl stops before the questions" ($bad.Code -ne 0 -and "$($bad.Text)$($bad.Errors)" -match 'Give -Plan or -PlanFirst, not both') "exit $($bad.Code) :: $($bad.Text)$($bad.Errors)"
Complete-Test
