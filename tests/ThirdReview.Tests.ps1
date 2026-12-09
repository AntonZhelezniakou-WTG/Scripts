# The third review of AspectReview. Common\AspectReviewPrompt.ps1 with the role of Gemini in its request: the prompt of
# Gemini, Gemini.json queued, the start of Common\GeminiReview.ps1 with its request, and the section {THIRD} in the
# prompts of the agents; a skip without a copy of a pull request; nothing without the role. Common\ReviewResult.ps1: the
# line Gemini of the top pane in each state, with the findings that each agent took; the check of the field gemini of a
# result; and a new read of the actions after a change of Gemini.json. A scratch copy of the scripts: the builder runs
# in a wrapper with the barrier, GetPR.ps1 of the copy saves a scratch copy of the pull request, GetContext.ps1 and
# CodexSession.ps1 stop at once, and GeminiReview.ps1 of the copy only records its request.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'ThirdReview'
$null = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
$url = 'https://github.com/WiseTechGlobal/Test/pull/7'
$head = 'a' * 40
$prCopy = Join-Path $root 'GitHub.PRs\Test\7'
$null = New-Item -ItemType Directory -Force (Join-Path $prCopy 'diff')
Set-Content -LiteralPath (Join-Path $prCopy 'diff\001-a.cs.diff') -Value "--- a/src/a.cs`n+++ b/src/a.cs`n@@ -10,2 +10,3 @@`n context`n+new`n context`n" -NoNewline -Encoding utf8
Set-Content -LiteralPath (Join-Path $prCopy 'pr.json') -Value (ConvertTo-Json -Depth 5 @{ pullRequest = @{ headOid = $head; mergeBaseOid = 'b' * 40 }; files = @(@{ path = 'src/a.cs'; diff = 'diff/001-a.cs.diff' }) }) -Encoding utf8
$env:THIRD_TEST_COPY = $prCopy
$env:THIRD_TEST_RUNNER = Join-Path $root 'runner.json'
Set-Content -LiteralPath (Join-Path $copy 'GetPR.ps1') -Encoding utf8 -Value "if (`$env:THIRD_TEST_NO_COPY) { Write-Error 'GetPR: test: no copy'; exit 1 }; `$env:THIRD_TEST_COPY"
Set-Content -LiteralPath (Join-Path $copy 'GetContext.ps1') -Encoding utf8 -Value "Write-Error 'test: no context'; exit 1"
Set-Content -LiteralPath (Join-Path $copy 'Common\CodexSession.ps1') -Encoding utf8 -Value "'{""id"":null,""forked"":false,""error"":""test""}'"
Set-Content -LiteralPath (Join-Path $copy 'Common\GeminiReview.ps1') -Encoding utf8 -Value "param([string]`$RequestFile)`n[IO.File]::WriteAllText(`$env:THIRD_TEST_RUNNER, [IO.File]::ReadAllText(`$RequestFile))"
$wrapper = Join-Path $root 'wrapper.ps1'
Set-Content -LiteralPath $wrapper -Encoding utf8 -Value (@(". '$($testBarrier.Replace("'", "''"))'", "& '$((Join-Path $copy 'Common\AspectReviewPrompt.ps1').Replace("'", "''"))' @args", 'exit $LASTEXITCODE') -join "`n")

$jobFolder = Join-Path $root 'ediProd.WIs\PR-Test-7_Fix'
$agentFolder = Join-Path $root 'clone'
$null = New-Item -ItemType Directory -Force $jobFolder, $agentFolder
$role = [ordered]@{ Name = 'review'; Model = 'gemini-4-neon-high'; Minutes = 30; FiveHour = 0.2; Weekly = 0.3; MaxRuns = 2 }
# Builds the prompts of a new review of the pull request. Returns the folder, the prompts, and the request of the
# runner.
function Invoke-Builder {
	param([string]$Name, [object]$Gemini = $role, [string]$Job, [switch]$Deep)
	$runFolder = Join-Path $jobFolder "Review\$Name"
	$null = New-Item -ItemType Directory -Force $runFolder
	Remove-Item -LiteralPath $env:THIRD_TEST_RUNNER -ErrorAction SilentlyContinue
	$files = @{ Codex = Join-Path $root "$Name.left"; Claude = Join-Path $root "$Name.right" }
	$request = [ordered]@{
		template = Join-Path $copy 'Prompts\PR review.md'; mode = 'pr'; job = $(if ($Job) { $Job }); task = $null
		pullRequests = @($url); otherPullRequests = @(); aspects = @(); name = 'Test#7 — PR review'; kinds = @('PR review')
		taskType = $null; workflow = $null; jobFolder = $jobFolder; runFolder = $runFolder; agentFolder = $agentFolder
		scriptsRoot = $copy; pwsh = $testPwsh; deadline = 60; round = 1; continue = $null; deep = [bool]$Deep; previous = $null
		gemini = $Gemini; geminiTemplate = Join-Path $copy 'Prompts\Gemini review.md'; geminiSchema = Join-Path $copy 'Prompts\Gemini review.schema.json'
		repeatTemplate = Join-Path $copy 'Prompts\Repeat review.md'; continueTemplate = Join-Path $copy 'Prompts\Continue review.md'
		targets = @(
			[ordered]@{ file = $files.Codex; agent = 'Codex'; partner = 'Claude'; start = 'new'; session = $null; forkFrom = $null }
			[ordered]@{ file = $files.Claude; agent = 'Claude'; partner = 'Codex'; start = 'new'; session = '11111111-1111-4111-8111-111111111111'; forkFrom = $null }
		)
	}
	$requestFile = Join-Path $root "$Name.request.json"
	Set-Content -LiteralPath $requestFile -Value (ConvertTo-Json -Depth 6 $request) -Encoding utf8
	$r = Invoke-TestScript $wrapper @('-RequestFile', $requestFile)
	# The runner starts in its own window: its record comes some time later.
	if ($Gemini -and -not $env:THIRD_TEST_NO_COPY) { for ($i = 0; $i -lt 200 -and -not (Test-Path -LiteralPath $env:THIRD_TEST_RUNNER); $i++) { Start-Sleep -Milliseconds 100 } }
	$read = { param($Path) if (Test-Path -LiteralPath $Path) { [IO.File]::ReadAllText($Path) } }
	[pscustomobject]@{
		Code = $r.Code; Output = $r.Text; Folder = $runFolder
		Codex = "$(& $read $files.Codex)"; Claude = "$(& $read $files.Claude)"; Gemini = "$(& $read (Join-Path $runFolder 'Prompt_Gemini.md'))"
		Status = $(try { [IO.File]::ReadAllText((Join-Path $runFolder 'Gemini.json')) | ConvertFrom-Json } catch { $null })
		Runner = $(try { [IO.File]::ReadAllText($env:THIRD_TEST_RUNNER) | ConvertFrom-Json } catch { $null })
	}
}

# ---- The builder ----
$run = Invoke-Builder '20261203-1000_PR_review'
$statusFile = Join-Path $run.Folder 'Gemini.json'
Assert-Test 'builder: the prompt of Gemini with the pull request and its copy, without placeholders' ($run.Code -eq 0 -and $run.Gemini.StartsWith("Проведи независимое ревью PR $url.") -and $run.Gemini.Contains($prCopy) -and $run.Gemini -notmatch '\{[A-Z_]+\}' -and -not $run.Gemini.Contains('----')) "$($run.Output) :: $($run.Gemini)"
Assert-Test 'builder: Gemini.json queued, with the role and the model' ($run.Status.state -eq 'queued' -and $run.Status.role -eq 'review' -and $run.Status.model -eq 'gemini-4-neon-high' -and $run.Status.startedAt) (ConvertTo-Json $run.Status -Compress)
Assert-Test 'builder: the runner with the folder of the review, the folder of the agents, the role, and the schema' ($run.Runner.runFolder -eq $run.Folder -and $run.Runner.directory -eq $agentFolder -and $run.Runner.role.Model -eq 'gemini-4-neon-high' -and $run.Runner.role.Minutes -eq 30 -and $run.Runner.schemaFile -eq (Join-Path $copy 'Prompts\Gemini review.schema.json')) (ConvertTo-Json $run.Runner -Depth 4 -Compress)
$third = $run.Codex.IndexOf('## Третье мнение: Gemini')
Assert-Test 'builder: the section of the third review before the result, with its files and the field gemini' ($third -gt 0 -and $third -lt $run.Codex.IndexOf('## Результат') -and $run.Codex.Contains($statusFile) -and $run.Codex.Contains((Join-Path $run.Folder 'Result_Gemini.json')) -and $run.Codex.Contains('`accepted`') -and $run.Claude.Contains('## Третье мнение: Gemini') -and $run.Codex -notmatch '\{[A-Z_]+\}') $run.Codex
$runJson = Get-Content -Raw (Join-Path $run.Folder 'run.json') | ConvertFrom-Json
Assert-Test 'builder: run.json with the copy, which the runner checks against, and not deep' ($runJson.pullRequests[0].folder -eq $prCopy -and $runJson.deep -eq $false) (ConvertTo-Json $runJson -Depth 4 -Compress)
# A deep review (AspectReview -Deep): run.json keeps it.
$run = Invoke-Builder '20261203-1002_PR_review' -Deep
Assert-Test 'builder: run.json of a deep review has deep' ($run.Code -eq 0 -and (Get-Content -Raw (Join-Path $run.Folder 'run.json') | ConvertFrom-Json).deep -eq $true) $run.Output

# GetContext fails: the agents get its command, and Gemini, which runs no command, only the note.
$run = Invoke-Builder '20261203-1005_PR_review' -Job 'WI00000001'
Assert-Test 'builder: the context of the job in the prompt of Gemini without a command' ($run.Status.state -eq 'queued' -and $run.Codex.Contains('GetContext WI00000001') -and $run.Gemini.Contains('контекст задачи не сохранён: опирайся на описания PR.') -and -not $run.Gemini.Contains('GetContext')) $run.Gemini

$env:THIRD_TEST_NO_COPY = '1'
$run = Invoke-Builder '20261203-1010_PR_review'
$env:THIRD_TEST_NO_COPY = $null
Assert-Test 'builder: without a copy, the prompts of both agents still start with their first line' ($run.Codex.StartsWith("Проведи ревью PR $url.") -and $run.Claude.StartsWith("Проведи ревью PR $url.")) $run.Codex
Assert-Test 'builder: without a copy of the pull request, Gemini.json skipped, no runner, and no section' ($run.Status.state -eq 'skipped' -and $run.Status.reason -eq "no copy of $($url): Gemini reads only local files." -and -not $run.Runner -and -not $run.Codex.Contains('Третье мнение') -and -not (Test-Path -LiteralPath (Join-Path $run.Folder 'Prompt_Gemini.md'))) "$(ConvertTo-Json $run.Status -Compress) :: $($run.Codex)"

$run = Invoke-Builder '20261203-1020_PR_review' -Gemini $null
Assert-Test 'builder: without the role, no Gemini.json, no runner, and no section' ($run.Code -eq 0 -and -not $run.Status -and -not $run.Runner -and -not $run.Codex.Contains('Третье мнение') -and $run.Codex.Contains('## Результат')) $run.Codex

# ---- The line Gemini and the check of the field gemini ----
. (Join-Path $copy 'Common\ReviewResult.ps1')
$folder = Join-Path $root 'Review\20261203-1100_Test'
$null = New-Item -ItemType Directory -Force $folder
$reviewRun = [ordered]@{ mode = 'pr'; name = 'Test'; pullRequests = @(@{ url = $url; folder = $prCopy; head = $head }) }
Set-Content -LiteralPath (Join-Path $folder 'run.json') -Value (ConvertTo-Json -Depth 5 $reviewRun) -Encoding utf8
function Write-Json { param([string]$Name, [object]$Data) Set-Content -LiteralPath (Join-Path $folder $Name) -Value (ConvertTo-Json -Depth 6 $Data) -Encoding utf8 }
function Get-Text { param([object[]]$Parts) (@($Parts | ForEach-Object { "$($_.Text)" }) -join '') }
function New-Status { param([string]$State, [string]$Reason) [ordered]@{ state = $State; reason = $Reason; role = 'review'; model = 'gemini-4-neon-high'; startedAt = [datetime]::UtcNow.AddMinutes(-3).ToString('yyyy-MM-ddTHH:mm:ssZ'); seconds = 300 } }
$findings = @(
	[ordered]@{ id = 'G1'; pullRequest = $url; path = 'src/a.cs'; line = 11; weight = 'required'; body = 'Fix the loop.' }
	[ordered]@{ id = 'G2'; pullRequest = $url; weight = 'optional'; body = 'Consider a test.' }
)
$agentComment = [ordered]@{ pullRequest = $url; path = 'src/a.cs'; line = 11; weight = 'required'; body = 'Fix the loop.' }
function Write-AgentResult {
	param([string]$Agent, [object]$Gemini)
	$result = [ordered]@{ outcome = 'iteration'; reason = 'Нужна правка.'; pullRequests = @(@{ url = $url; head = $head }); comments = @($agentComment) }
	if ($null -ne $Gemini) { $result.gemini = $Gemini }
	Write-Json "Result_$Agent.json" $result
}
function Get-Line {
	$actions = New-ReviewActions $folder
	$null = Update-ReviewActions $actions -Now
	$actions.Selected = 'Codex'
	[pscustomobject]@{ Parts = @(Get-ReviewThirdParts $actions); Actions = $actions }
}

$line = Get-Line
Assert-Test 'line: without Gemini.json, a gray wait' ((Get-Text $line.Parts) -eq 'Gemini starts after the copies of the pull requests.' -and $line.Parts[0].Style -eq '90') (Get-Text $line.Parts)
Write-Json 'Gemini.json' (New-Status 'waiting')
$line = Get-Line
Assert-Test 'line: the state waiting, with the minutes' ((Get-Text $line.Parts) -match 'Gemini waits for a free slot, 3 min$') (Get-Text $line.Parts)
Write-Json 'Gemini.json' (New-Status 'running')
$line = Get-Line
Assert-Test 'line: the state running, with the model' ((Get-Text $line.Parts) -match 'Gemini reviews \(gemini-4-neon-high\), 3 min$') (Get-Text $line.Parts)
$queued = New-Status 'queued'
$queued.startedAt = [datetime]::UtcNow.AddMinutes(-2).ToString('yyyy-MM-ddTHH:mm:ssZ')
Write-Json 'Gemini.json' $queued
$line = Get-Line
Assert-Test 'line: the state queued of the builder, while the runner starts' ((Get-Text $line.Parts) -match 'Gemini starts, 2 min$') (Get-Text $line.Parts)
$queued.startedAt = [datetime]::UtcNow.AddMinutes(-4).ToString('yyyy-MM-ddTHH:mm:ssZ')
Write-Json 'Gemini.json' $queued
$line = Get-Line
Assert-Test 'line: queued for more than 3 minutes is a runner that did not start' ((Get-Text $line.Parts) -match 'Gemini stopped without a result$' -and $line.Parts[0].Detail -eq 'Gemini.json has the state queued since 4 min: the runner of Gemini stopped before its end.') (Get-Text $line.Parts)
$stale = New-Status 'running'
$stale.minutes = 5
$stale.startedAt = [datetime]::UtcNow.AddMinutes(-21).ToString('yyyy-MM-ddTHH:mm:ssZ')
Write-Json 'Gemini.json' $stale
$line = Get-Line
Assert-Test 'line: a state of a run longer than twice the time of the role and 10 minutes is a stop without a result' ((Get-Text $line.Parts) -match 'Gemini stopped without a result$' -and $line.Parts[0].Detail -eq 'Gemini.json has the state running since 21 min: the runner of Gemini stopped before its end.' -and (Read-ReviewThird $folder).State -eq 'stale') (Get-Text $line.Parts)
Write-Json 'Gemini.json' (New-Status 'skipped' 'no quota of Gemini: 5-hour 10% left, needs 20%, fills at 15:00')
$line = Get-Line
Assert-Test 'line: skipped, gray, with the reason' ((Get-Text $line.Parts) -eq 'Gemini skipped: no quota of Gemini: 5-hour 10% left, needs 20%, fills at 15:00' -and $line.Parts[0].Style -eq '90') (Get-Text $line.Parts)
Write-Json 'Gemini.json' (New-Status 'failed' 'agy did not end in 30 minutes.')
$line = Get-Line
Assert-Test 'line: failed, with the reason on a click' ((Get-Text $line.Parts) -match 'Gemini failed$' -and $line.Parts[0].Detail -eq 'Gemini failed: agy did not end in 30 minutes.') (Get-Text $line.Parts)

Write-Json 'Gemini.json' (New-Status 'done')
Set-Content -LiteralPath (Join-Path $folder 'Result_Gemini.json') -Value 'not json' -Encoding utf8
$line = Get-Line
Assert-Test 'line: done with a result that cannot be read, and its problem on a click' ((Get-Text $line.Parts) -match 'Result_Gemini.json cannot be read$' -and $line.Parts[0].Detail -match '^Result_Gemini\.json: .+') "$(Get-Text $line.Parts) :: $($line.Parts[0].Detail)"
Write-Json 'Result_Gemini.json' ([ordered]@{ outcome = 'iteration'; reason = 'Нужна правка.'; pullRequests = @(@{ url = $url; head = $head }); comments = $findings; checked = 'src/a.cs.' })
Write-AgentResult 'Codex'
$line = Get-Line
$text = Get-Text $line.Parts
Assert-Test 'line: done, its outcome and findings, before the agents checked them' ($text -eq "Gemini: iteration $([char]0x00B7) 2 comments (1 required, 1 optional) $([char]0x00B7) the agents have not checked them yet") $text
$third = Read-ReviewThird $folder
$problems = @(Test-ReviewThirdAnswer (Read-ReviewResult $folder 'Codex').Data $third)
Assert-Test 'check: a result without the field gemini, after Gemini is done' ($problems.Count -eq 1 -and $problems[0].StartsWith('gemini: Gemini ended with the findings G1, G2 (Result_Gemini.json).')) ($problems -join ' | ')

Write-AgentResult 'Codex' ([ordered]@{ accepted = @('G1'); rejected = @('G3') })
$problems = @(Test-ReviewThirdAnswer (Read-ReviewResult $folder 'Codex').Data $third)
Assert-Test 'check: an ID that is not a finding, and a finding in neither list' ($problems.Count -eq 2 -and $problems[0] -eq 'gemini: G3 is not a finding of Gemini (G1, G2).' -and $problems[1] -eq 'gemini: G2 is neither in accepted nor in rejected.') ($problems -join ' | ')
Write-AgentResult 'Codex' ([ordered]@{ accepted = @('G1', 'G2'); rejected = @('G2') })
$problems = @(Test-ReviewThirdAnswer (Read-ReviewResult $folder 'Codex').Data $third)
Assert-Test 'check: a finding in both lists' ($problems.Count -eq 1 -and $problems[0] -eq 'gemini: G2 is both accepted and rejected.') ($problems -join ' | ')

Write-AgentResult 'Codex' ([ordered]@{ accepted = @('G1'); rejected = @('G2') })
Write-AgentResult 'Claude' ([ordered]@{ accepted = @('G1', 'G2'); rejected = @() })
$problems = @(Test-ReviewThirdAnswer (Read-ReviewResult $folder 'Codex').Data $third)
Assert-Test 'check: each finding once is good' (-not $problems.Count) ($problems -join ' | ')
$line = Get-Line
$text = Get-Text $line.Parts
Assert-Test 'line: how many each agent took, and the findings that the chosen result did not take' ($text -eq "Gemini: iteration $([char]0x00B7) 2 comments (1 required, 1 optional) $([char]0x00B7) Codex took 1, Claude took 2 $([char]0x00B7) not in the result of Codex: G2") $text
$detail = @($line.Parts | Where-Object { $_.Detail })[0].Detail
Assert-Test 'line: a click shows the findings, their places, and the answers of the agents' ($detail.Contains('#7 src/a.cs:11 (required), Codex took, Claude took — Fix the loop.') -and $detail.Contains('G2 #7 the pull request (optional), Codex rejected, Claude took — Consider a test.') -and $detail.Contains('Checked: src/a.cs.') -and $detail.StartsWith('Gemini (gemini-4-neon-high): iteration, 2 comments (1 required, 1 optional), 5 min. The texts: ') -and $detail.Split("`n")[0].EndsWith('Result_Gemini.json')) $detail

Write-Json 'Gemini.json' (New-Status 'running')
$problems = @(Test-ReviewThirdAnswer ([pscustomobject]@{ outcome = 'pass' }) (Read-ReviewThird $folder))
Assert-Test 'check: no problem while Gemini runs' (-not $problems.Count) ($problems -join ' | ')

# A state of a run gets stale with the time alone, without a change of the files.
$actions = New-ReviewActions $folder
$null = Update-ReviewActions $actions -Now
$old = New-Status 'running'
$old.startedAt = [datetime]::UtcNow.AddMinutes(-100).ToString('yyyy-MM-ddTHH:mm:ssZ')
Write-Json 'Gemini.json' $old
# As if the pane had read the files already: only the time changed since.
$actions.Stamp = Get-ReviewStamp $folder
$changed = Update-ReviewActions $actions -Now
Assert-Test 'actions: a state of a run is read again without a change of the files, and gets stale' ($changed -and $actions.Third.State -eq 'stale' -and (Get-Text (Get-ReviewThirdParts $actions)) -match 'stopped without a result$') "$($actions.Third.State)"
Write-Json 'Gemini.json' (New-Status 'running')

# A new state of Gemini.json changes the line at the next read of the actions.
$actions = New-ReviewActions $folder
$null = Update-ReviewActions $actions -Now
$before = Get-Text (Get-ReviewThirdParts $actions)
Write-Json 'Gemini.json' (New-Status 'skipped' 'agy is not installed.')
Assert-Test 'actions: a change of Gemini.json is a change of the lines' ((Update-ReviewActions $actions -Now) -and (Get-Text (Get-ReviewThirdParts $actions)) -eq 'Gemini skipped: agy is not installed.' -and $before -match 'reviews') $before

Complete-Test
