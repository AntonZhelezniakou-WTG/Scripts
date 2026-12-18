# The shared parts of the tests of Common\ImplStep.ps1 for implementations (ImplStep.*.Tests.ps1): a scratch copy of
# the steps and their prompts (ImplSpec.ps1 is a stub without specifications), a scratch repository, works of a given
# state, and the calls of the steps. A test dot-sources TestHelpers.ps1 and this file, and calls Initialize-ImplStepTest.

# Makes the root, the copy, and the repository of the test: $root, $step, $repo, and $base, the commit of the repository.
function Initialize-ImplStepTest {
	param([Parameter(Mandatory)][string]$Name)
	$script:root = New-TestRoot $Name
	$null = Set-TestEnvironment $script:root
	$copy = Copy-TestScripts (Join-Path $script:root 'scripts') -Paths 'Common\ImplStep.ps1', 'Common\AgentState.ps1', 'Common\ImplUsage.ps1', 'Prompts'
	Set-Content -LiteralPath (Join-Path $copy 'Common\ImplSpec.ps1') -Value 'param([string]$Folder)' -Encoding utf8
	$script:step = Join-Path $copy 'Common\ImplStep.ps1'
	$script:repo = New-TestRepository (Join-Path $script:root 'repo')
	$script:base = (Invoke-TestGit -C $script:repo rev-parse HEAD | Select-Object -First 1).Trim()
	$script:case = ''
}

# Runs a step, and checks its exit code and a text of its output. Returns the output.
function Invoke-Step {
	param([string]$Folder, [string[]]$Arguments, [int]$Expect = 0, [string]$Contains, [string]$Agent = 'Claude')
	$result = Invoke-TestScript -Script $script:step -Arguments (@($Arguments) + @('-Folder', $Folder, '-Agent', $Agent))
	$ok = $result.Code -eq $Expect -and (-not $Contains -or $result.Text.Contains($Contains))
	Assert-Test "$script:case`: $Agent $($Arguments -join ' ') -> exit $Expect$(if ($Contains) { ", «$Contains»" })" $ok "exit $($result.Code) :: $($result.Text)"
	$result.Text
}
function Read-WorkState { param([string]$Folder) Get-Content -Raw (Join-Path $Folder 'impl.json') | ConvertFrom-Json -AsHashtable }
function Read-Prompt { param([string]$Folder, [string]$Name) Get-Content -Raw -LiteralPath (Join-Path $Folder "Review\$Name") }
function Write-Result { param([string]$Folder, [string]$Name, [string]$Text) Set-Content -LiteralPath (Join-Path $Folder "Review\$Name") -Value $Text -Encoding utf8 }
function Add-Replies { param([string]$Folder, [string]$Text, [string]$Agent = 'Claude') Add-Content -LiteralPath (Join-Path $Folder "Replies_$Agent.md") -Value $Text -Encoding utf8 }
function Set-RepoFile { param([string]$Name, [string]$Text, [string]$Repository = $script:repo) Set-Content -LiteralPath (Join-Path $Repository $Name) -Value $Text -Encoding utf8 }
function Reset-Repo { $null = Invoke-TestGit -C $script:repo checkout -q -- .; $null = Invoke-TestGit -C $script:repo clean -fdq }
# The file of a snapshot of a work, by its commit.
function Get-SnapshotFile { param([string]$Commit, [string]$Name) (@(Invoke-TestGit -C $script:repo show "$($Commit):$Name") -join "`n").Trim() }

# Writes a work of the given state into a folder of the root, and runs `begin` (the snapshot of the start).
function Write-Work {
	param([string]$Name, [hashtable]$Extra)
	$folder = Join-Path $script:root $Name
	$null = New-Item -ItemType Directory -Force $folder
	Set-Content -LiteralPath (Join-Path $folder 'Task.md') -Value "# Задача`n`nСделать b.txt." -Encoding utf8
	$state = [ordered]@{
		schemaVersion = 2; kind = 'impl'; name = $Name; title = $Name; job = 'WI00000001'; repository = 'test/repo'; worktree = $script:repo; branch = 'main'
		base = [ordered]@{ ref = 'HEAD'; commit = $script:base }; moreRepositories = @(); planning = 'none'; phase = 'decisions'; round = 1; roundStartedAt = '2026-11-28T00:00:00Z'
		rounds = @(); workflows = @(); tasks = @(); sessions = [ordered]@{ Claude = '11111111-2222-3333-4444-555555555555'; Codex = $null }
		plan = [ordered]@{ submitted = [ordered]@{}; revisions = @(); answers = @() }; checkpoints = @(); reviewed = 0; published = @(); delivered = @(); passes = @(); cleanInRow = 0
		important = [ordered]@{ flow = 1; since = '2026-11-28T00:00:00Z'; decisions = $true; retro = $null; checks = @(); acceptances = @() }
		finishedAt = $null; endedAt = $null; summaryAt = $null
	}
	if ($Extra) { foreach ($key in @($Extra.Keys)) { $state[$key] = $Extra[$key] } }
	Set-Content -LiteralPath (Join-Path $folder 'impl.json') -Value (ConvertTo-Json $state -Depth 10) -Encoding utf8
	$result = Invoke-TestScript -Script $script:step -Arguments @('begin', '-Folder', $folder)
	if ($result.Code) { throw "ImplStep begin failed for the work $Name (exit code $($result.Code)): $($result.Text)" }
	$folder
}

# Gives the result of Codex for a check of an important work, by the start of the names of its files (Check1, Pass2,
# Acceptance1): writes its file and calls the step result of Codex, as Common\ImplCheck.ps1 does. Without Text, the
# result has no findings. Returns the output of the step.
function Add-CodexResult {
	param([string]$Work, [string]$Base, [string]$Text, [int]$Expect = 0, [string]$Contains)
	if (-not $Text) { $Text = if ($Base -like 'Check*') { "## Мой подход`nX`n`n$noFindings" } else { $noFindings } }
	Write-Result $Work "$($Base)_Codex.md" $Text
	Invoke-Step $Work @('result') -Agent Codex -Expect $Expect -Contains $Contains
}

# Writes the run file of Common\ImplCheck.ps1 for a check, with this process as the run: the steps then take Codex for
# working. Returns the path of the file.
function Set-CodexRun {
	param([string]$Work, [string]$Base, [string]$Session)
	$path = Join-Path $Work "Review\$($Base)_Codex.run"
	$run = [ordered]@{ pid = $PID; started = (Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks; session = $Session }
	Set-Content -LiteralPath $path -Value (ConvertTo-Json $run -Compress) -Encoding utf8
	$path
}

# Passes with a result of each reviewer: Codex gives the text of the result of Codex for a pass number, and Claude that
# of the subagent of Claude. A finding S<k>.1 or X<k>.1 gets a reply. Returns the outputs of the step result of Claude.
function Invoke-Passes {
	param([string]$Work, [string]$File, [int]$Count, [scriptblock]$Codex, [scriptblock]$Claude)
	foreach ($k in 1..$Count) {
		Set-RepoFile $File "$File $k"
		$null = Invoke-Step $Work @('pass')
		if ($Codex) {
			Write-Result $Work "Pass$($k)_Codex.md" (& $Codex $k)
			$null = Invoke-Step $Work @('result') -Agent Codex
		}
		$body = & $Claude $k
		Write-Result $Work "Pass$($k)_Claude.md" $body
		$text = Invoke-Step $Work @('result')
		if ($body -match "^## S$k\.1") { Add-Replies $Work "## S$k.1: исправлено — да`n" }
		if ($Codex -and (& $Codex $k) -match "^## X$k\.1") { Add-Replies $Work "## X$k.1: исправлено — да`n" }
		$text
	}
}

$sections = "## Границы`nB`n`n## Подход`nP`n`n## Аналоги`nA`n`n## Допущения`nD`n`n## Контракт`nK`n`n## Проверка`nT`n`n## Потребителям`nC`n`n## Вопросы`nВопросов нет.`n"
$noFindings = "Находок нет.`n`n## Проверено`nВсё"
$ordinaryImportant = [ordered]@{ flow = 1; decisions = $false; checks = @(); acceptances = @() }
