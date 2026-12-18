# Common\AspectReviewPrompt.ps1 for an aspect review (mode aspect): the files of the data of each aspect in the prompts
# of the agents and of Gemini ({ASPECT_DATA}), the rows that are not accepted first, the first 30 of them with all of
# them in AspectData.md of the folder of the review, where the pull requests come from when Crikey gave none, the prompt
# of a fork of a repeated review, no line without the data, a review without a folder, and the continuation of an
# unfinished review, which gets no data. The prompts of the agents also have the rules of the design documents
# ({DESIGN_DOCS}, Prompts\Design documents.md). A scratch copy of the scripts: the builder runs in a
# wrapper with the barrier, GetPR.ps1 of the copy gives a scratch copy of the pull request, GetReviewTaskPR.ps1 gives no
# other pull request, GetContext.ps1 and CodexSession.ps1 stop at once, and GeminiReview.ps1 does nothing.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'AspectPrompt'
$null = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
$url = 'https://github.com/WiseTechGlobal/Test.Database/pull/7'
$prCopy = Join-Path $root 'GitHub.PRs\Test.Database\7'
$null = New-Item -ItemType Directory -Force $prCopy
Set-Content -LiteralPath (Join-Path $prCopy 'pr.json') -Value (ConvertTo-Json -Depth 5 @{ pullRequest = @{ headOid = 'a' * 40; mergeBaseOid = 'b' * 40 }; files = @() }) -Encoding utf8
$env:ASPECT_TEST_COPY = $prCopy
Set-Content -LiteralPath (Join-Path $copy 'GetPR.ps1') -Encoding utf8 -Value '$env:ASPECT_TEST_COPY'
Set-Content -LiteralPath (Join-Path $copy 'GetReviewTaskPR.ps1') -Encoding utf8 -Value "'{""pullRequests"":[],""otherPullRequests"":[]}'"
Set-Content -LiteralPath (Join-Path $copy 'GetContext.ps1') -Encoding utf8 -Value "Write-Error 'test: no context'; exit 1"
Set-Content -LiteralPath (Join-Path $copy 'Common\CodexSession.ps1') -Encoding utf8 -Value "'{""id"":null,""forked"":false,""error"":""test""}'"
Set-Content -LiteralPath (Join-Path $copy 'Common\GeminiReview.ps1') -Encoding utf8 -Value 'param([string]$RequestFile)'
$wrapper = Join-Path $root 'wrapper.ps1'
Set-Content -LiteralPath $wrapper -Encoding utf8 -Value (@(". '$($testBarrier.Replace("'", "''"))'", "& '$((Join-Path $copy 'Common\AspectReviewPrompt.ps1').Replace("'", "''"))' @args", 'exit $LASTEXITCODE') -join "`n")

$jobFolder = Join-Path $root 'ediProd.WIs\WI01234567_Test'
$agentFolder = Join-Path $root 'clone'
$null = New-Item -ItemType Directory -Force $jobFolder, $agentFolder
$role = [ordered]@{ Name = 'review'; Model = 'gemini-4-neon-high'; Minutes = 30; FiveHour = 0.2; Weekly = 0.3; MaxRuns = 2 }
$link = 'https://crikey.wtg.zone/AspectReview/11111111-2222-3333-4444-555555555555'
$target = 'https://github.com/WiseTechGlobal/Test.Database?path=Tool'

# An aspect review of a request: its files are paths, or rows with path, status, and checkedIn. NoTarget: the aspect has
# no target.
function New-AspectReview {
	param([object[]]$Files = @(), [string]$Source = 'crikey', [string]$Aspect = 'SQL Files', [string[]]$PullRequests = @($url), [switch]$NoTarget)
	[ordered]@{
		aspect = $Aspect; link = $link; target = $(if (-not $NoTarget) { $target }); pullRequests = @($PullRequests); source = $Source
		files = @($Files | ForEach-Object { if ($_ -is [string]) { [ordered]@{ path = $_; status = 'PEN'; checkedIn = $false } } else { $_ } })
	}
}

# Builds the prompts of a review of the aspect reviews: a new review, with Fork a repeated review in forks, or with
# Resume the continuation of an unfinished review in its sessions. NoRunFolder: the review has no folder. Returns the
# folder, the prompts of Codex, Claude, and Gemini, and the text of AspectData.md, or $null without the file.
function Invoke-Builder {
	param([string]$Name, [object[]]$AspectReviews = @(), [object]$Gemini, [switch]$Fork, [switch]$Resume, [switch]$NoRunFolder)
	$runFolder = if (-not $NoRunFolder) { Join-Path $jobFolder "Review\$Name" }
	if ($runFolder) { $null = New-Item -ItemType Directory -Force $runFolder }
	$files = @{ Codex = Join-Path $root "$Name.left"; Claude = Join-Path $root "$Name.right" }
	$start = if ($Fork) { 'fork' } elseif ($Resume) { 'resume' } else { 'new' }
	$request = [ordered]@{
		template = Join-Path $copy 'Prompts\Aspect review.md'; mode = 'aspect'; job = 'WI01234567'; task = 'task-1'
		pullRequests = @($url); otherPullRequests = @(); aspects = @('SQL Files'); aspectReviews = @($AspectReviews)
		name = 'WI01234567 — SQL Files'; kinds = @('SQL Files'); taskType = $null; workflow = $null
		jobFolder = $jobFolder; runFolder = $runFolder; agentFolder = $agentFolder; scriptsRoot = $copy; pwsh = $testPwsh; deadline = 60
		round = $(if ($Fork) { 2 } else { 1 }); continue = $(if ($Fork) { 'fork' } elseif ($Resume) { 'resume' })
		previous = $(if ($Fork) { [ordered]@{ folder = (Join-Path $jobFolder 'Review\earlier'); createdAt = '2026-12-01T10:00:00Z'; task = 'task-1'; round = 1; relation = 'task'; finished = $true; pullRequests = @([ordered]@{ url = $url; head = 'c' * 40 }) } })
		gemini = $Gemini; geminiTemplate = Join-Path $copy 'Prompts\Gemini review.md'; geminiSchema = Join-Path $copy 'Prompts\Gemini review.schema.json'
		repeatTemplate = Join-Path $copy 'Prompts\Repeat review.md'; continueTemplate = Join-Path $copy 'Prompts\Continue review.md'
		targets = @(
			[ordered]@{ file = $files.Codex; agent = 'Codex'; partner = 'Claude'; start = $start; session = $(if ($Resume) { '019a0000-0000-7000-8000-000000000002' }); forkFrom = $(if ($Fork) { '019a0000-0000-7000-8000-000000000001' }) }
			[ordered]@{ file = $files.Claude; agent = 'Claude'; partner = 'Codex'; start = $start; session = '11111111-1111-4111-8111-111111111111'; forkFrom = $(if ($Fork) { '22222222-2222-4222-8222-222222222222' }) }
		)
	}
	$requestFile = Join-Path $root "$Name.request.json"
	Set-Content -LiteralPath $requestFile -Value (ConvertTo-Json -Depth 6 $request) -Encoding utf8
	$r = Invoke-TestScript $wrapper @('-RequestFile', $requestFile)
	$read = { param($Path) if (Test-Path -LiteralPath $Path) { [IO.File]::ReadAllText($Path) } }
	$dataFile = if ($runFolder) { Join-Path $runFolder 'AspectData.md' }
	[pscustomobject]@{
		Code = $r.Code; Output = $r.Text; Folder = $runFolder; File = $dataFile
		Codex = "$(& $read $files.Codex)"; Claude = "$(& $read $files.Claude)"; Gemini = "$(if ($runFolder) { & $read (Join-Path $runFolder 'Prompt_Gemini.md') })"
		Data = $(if ($dataFile) { & $read $dataFile })
	}
}
# The lines of a prompt from the line of the data of the aspects to the line before the next item of the context.
function Get-Block {
	param([string]$Prompt)
	$lines = $Prompt -split "`n"
	$start = [array]::FindIndex([string[]]$lines, [Predicate[string]] { param($line) $line.StartsWith('- Данные аспекта в Crikey:') })
	if ($start -lt 0) { return @() }
	$end = $start + 1
	while ($end -lt $lines.Count -and $lines[$end].StartsWith('  ')) { $end++ }
	@($lines[$start..($end - 1)])
}

# ---- The pull request of the submission, by the target of the aspect ----
$rows = @(
	[ordered]@{ path = '/Tool/src/accepted.sql'; status = 'ACC'; checkedIn = $true }
	[ordered]@{ path = '/Tool/src/open.sql'; status = 'PEN'; checkedIn = $false }
	[ordered]@{ path = '/Tool/src/rejected.sql'; status = 'REJ'; checkedIn = $false }
)
$run = Invoke-Builder '20261208-1000_SQL_Files' @(New-AspectReview $rows 'target') -Gemini $role
$codex = $run.Codex
$block = @(Get-Block $codex)
$lines = $codex -split "`n"
$at = [array]::IndexOf([string[]]$lines, $block[0])
Assert-Test 'prompt: the data of the aspect after the line of the aspect and before the next item' ($run.Code -eq 0 -and $at -gt 0 -and $lines[$at - 1] -eq '- Аспект: SQL Files.' -and $lines[$at + $block.Count].StartsWith('- Ревьюй только PR аспекта.') -and -not (Test-TestPlaceholders $codex)) "$($run.Output) :: $codex"
Assert-Test 'prompt: the line of the aspect review with its link, target, pull request, and numbers of files' ($block[1] -eq "  - «SQL Files»: $link, цель ``$target``, PR $url. Файлов: 3, не принятых: 2.") ($block -join "`n")
Assert-Test 'prompt: the files with their statuses, the rows that are not accepted first' ($block[2] -eq '    - `/Tool/src/open.sql` — Pending' -and $block[3] -eq '    - `/Tool/src/rejected.sql` — Rejected' -and $block[4] -eq '    - `/Tool/src/accepted.sql` — Accepted, checked in') ($block -join "`n")
Assert-Test 'prompt: the pull request comes from the submission by the target' ($block.Count -eq 6 -and $block[5] -eq '    - Crikey не связал эти файлы с PR: PR взят из submission DAT по цели аспекта.') ($block -join "`n")
Assert-Test 'prompt: the same data for Claude and for Gemini' (((Get-Block $run.Claude) -join "`n") -eq ($block -join "`n") -and ((Get-Block $run.Gemini) -join "`n") -eq ($block -join "`n") -and -not (Test-TestPlaceholders $run.Gemini)) "$($run.Gemini)"
Assert-Test 'folder: AspectData.md with the same lines' ("$($run.Data)".TrimEnd() -eq ($block -join "`n")) "$($run.Data)"
$rules = '(?s)\n## Документы дизайна: правки и вопросы авторам\n.*\n## Обмен с напарником\n'
Assert-Test 'prompt: the rules of the design documents before the exchange, not for Gemini' ($run.Codex -match $rules -and $run.Claude -match $rules -and -not $run.Gemini.Contains('Документы дизайна')) $run.Codex

# ---- More files than the message shows ----
$many = @(1..35 | ForEach-Object { '/Tool/src/file{0:d2}.sql' -f $_ })
$run = Invoke-Builder '20261208-1010_SQL_Files' @(New-AspectReview $many)
$block = @(Get-Block $run.Codex)
Assert-Test 'many files: the first 30, the number of the others, and the file with all of them' ($block.Count -eq 33 -and $block[1].EndsWith('Файлов: 35, не принятых: 35.') -and $block[2] -eq '    - `/Tool/src/file01.sql` — Pending' -and $block[31] -eq '    - `/Tool/src/file30.sql` — Pending' -and $block[32] -eq "    - …и ещё 5: все файлы в ``$($run.File)``.") ($block -join "`n")
Assert-Test 'many files: AspectData.md has all files, and no line of the others' (@("$($run.Data)" -split "`n" | Where-Object { $_ -match '^    - `/Tool/src/file\d\d\.sql`' }).Count -eq 35 -and "$($run.Data)" -notmatch 'и ещё') "$($run.Data)"
Assert-Test 'many files: the pull requests of Crikey get no line about the submission' ($run.Codex -notmatch 'Crikey не связал') ($block -join "`n")
# Without a folder of the review, no file has all files.
$run = Invoke-Builder '20261208-1015_SQL_Files' @(New-AspectReview $many) -NoRunFolder
$block = @(Get-Block $run.Codex)
Assert-Test 'no folder of the review: the first 30 files and the number of the others, without a file' ($run.Code -eq 0 -and $block.Count -eq 33 -and $block[31] -eq '    - `/Tool/src/file30.sql` — Pending' -and $block[32] -eq '    - …и ещё 5.' -and -not (Test-TestPlaceholders $run.Codex)) "$($run.Output) :: $($block -join "`n")"

# ---- Two aspect reviews, one with all pull requests of the submission ----
$second = 'https://github.com/WiseTechGlobal/Test/pull/9'
$run = Invoke-Builder '20261208-1020_SQL_Files' @((New-AspectReview @('/Tool/src/a.sql') 'repository'), (New-AspectReview @() 'submission' 'Schema' @($url, $second)))
$block = @(Get-Block $run.Codex)
Assert-Test 'two aspect reviews: the pull request of the repository of the target' ($block.Count -eq 6 -and $block[3] -eq '    - Crikey не связал эти файлы с PR, и у цели аспекта нет PR в submission DAT: PR взят по репозиторию цели.') ($block -join "`n")
Assert-Test 'two aspect reviews: all pull requests of the submission, also without files' ($block[4] -eq "  - «Schema»: $link, цель ``$target``, PR $url, $second. Файлов: 0." -and $block[5] -eq '    - Crikey не связал эти файлы с PR, и у репозитория цели аспекта нет PR в submission DAT: под ревью все PR submission. Определи, какие их изменения меняют данные аспекта.') ($block -join "`n")
# An aspect without a target: the lines have no target, and the reason is that the aspect has none.
$run = Invoke-Builder '20261208-1025_SQL_Files' @(New-AspectReview @('/Tool/src/a.sql') 'submission' -NoTarget)
$block = @(Get-Block $run.Codex)
Assert-Test 'no target: all pull requests of the submission, because the aspect has no target' ($block.Count -eq 4 -and $block[1] -eq "  - «SQL Files»: $link, PR $url. Файлов: 1, не принятых: 1." -and $block[3] -eq '    - Crikey не связал эти файлы с PR, и у аспекта нет цели: под ревью все PR submission. Определи, какие их изменения меняют данные аспекта.') ($block -join "`n")

# ---- No data ----
$run = Invoke-Builder '20261208-1030_SQL_Files' @(New-AspectReview @())
Assert-Test 'no files: an aspect review of Crikey without files gives no line and no file' ($run.Code -eq 0 -and $run.Codex.Contains('- Аспект: SQL Files.') -and -not $run.Codex.Contains('Данные аспекта') -and -not (Test-TestPlaceholders $run.Codex) -and $null -eq $run.Data) "$($run.Output) :: $($run.Codex)"
$run = Invoke-Builder '20261208-1040_SQL_Files' @()
Assert-Test 'no aspect review: no line and no file' ($run.Code -eq 0 -and $run.Codex.Contains('- Аспект: SQL Files.') -and -not $run.Codex.Contains('Данные аспекта') -and -not (Test-TestPlaceholders $run.Codex) -and $null -eq $run.Data) "$($run.Output) :: $($run.Codex)"

# ---- A repeated review ----
# The fork of Claude gets Prompts\Repeat review.md; the fork of Codex failed, so its new session gets the template of the
# review.
$run = Invoke-Builder '20261208-1050_SQL_Files' @(New-AspectReview @('/Tool/src/a.sql') 'target') -Fork
$block = @(Get-Block $run.Claude)
Assert-Test 'repeated review: the fork gets the data of the aspect' ($run.Code -eq 0 -and $run.Claude.StartsWith("Повторное ревью PR $url") -and $block.Count -eq 4 -and $block[2] -eq '    - `/Tool/src/a.sql` — Pending' -and -not (Test-TestPlaceholders $run.Claude)) "$($run.Output) :: $($run.Claude)"
Assert-Test 'repeated review: the new session gets it too' ($run.Codex.StartsWith("Проведи аспектное ревью PR $url") -and ((Get-Block $run.Codex) -join "`n") -eq ($block -join "`n")) $run.Codex

# ---- A resumed review ----
# The sessions keep the message of their start: the message of the continuation has no data, and no file is written.
$run = Invoke-Builder '20261208-1060_SQL_Files' @(New-AspectReview @('/Tool/src/a.sql') 'target') -Resume
Assert-Test 'resumed review: the message of the continuation has no data of the aspect, and no file' ($run.Code -eq 0 -and $run.Claude.StartsWith('Продолжи это ревью') -and $run.Codex.StartsWith('Продолжи это ревью') -and -not $run.Claude.Contains('Данные аспекта') -and -not (Test-TestPlaceholders $run.Claude) -and $null -eq $run.Data) "$($run.Output) :: $($run.Claude)"

Complete-Test
