# Common\AspectReviewPrompt.ps1 for AspectReview -Questions (mode questions): the notes of the Question task in the
# prompt of each agent and in Questions.md of the folder of the run, their links, the answer file and FinishAnswers in
# place of the result file of a review, run.json, and the prompt without notes. A scratch copy of the scripts: a wrapper
# with the barrier gives the notes of ediProd; GetContext, GetPR, and CodexSession of the copy stop at once, so the
# prompt keeps the values that are known.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'AnswerPrompt'
$null = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
$env:ANSWER_PROMPT_NOTES = Join-Path $root 'notes.html'
# The commands of the builder fail at once: no context, no copy, and no Codex session.
Set-Content -LiteralPath (Join-Path $copy 'GetContext.ps1') -Encoding utf8 -Value "Write-Error 'test: no context'; exit 1"
Set-Content -LiteralPath (Join-Path $copy 'GetPR.ps1') -Encoding utf8 -Value "Write-Error 'test: no copy'; exit 1"
Set-Content -LiteralPath (Join-Path $copy 'Common\CodexSession.ps1') -Encoding utf8 -Value "'{""id"":null,""forked"":false,""error"":""test""}'"
$wrapper = Join-Path $root 'wrapper.ps1'
(". '$testBarrier'`n" + @'
function global:Open-TestSession { param([string]$Command, [switch]$NoLogin) [pscustomobject]@{ Test = $true } }
function global:Close-TestSession { param($Session) }
function global:Read-TestNotes { param($Session, [string]$TaskId, [string]$NotFound, [string]$Command) [IO.File]::ReadAllText($env:ANSWER_PROMPT_NOTES) }
Set-Alias Open-PaveTaskSession Open-TestSession -Scope Global
Set-Alias Close-GlowSession Close-TestSession -Scope Global
Set-Alias Read-PaveTaskNotes Read-TestNotes -Scope Global
& (Join-Path (Split-Path $env:ANSWER_PROMPT_NOTES) 'scripts\Common\AspectReviewPrompt.ps1') @args
exit $LASTEXITCODE
'@) | Set-Content -LiteralPath $wrapper -Encoding utf8

$url = 'https://github.com/WiseTechGlobal/Customs.Specifications/pull/5409'
$jobFolder = Join-Path $root 'ediProd.WIs\WI01114979_Test'
$agentFolder = Join-Path $root 'clone'
$null = New-Item -ItemType Directory -Force $jobFolder, $agentFolder
# Builds the prompts of a new run in a new folder. Returns the folder and the prompts of Codex and Claude.
function Invoke-Builder {
	param([string]$Name, [string[]]$PullRequests = @($url))
	$runFolder = Join-Path $jobFolder "Review\$Name"
	$null = New-Item -ItemType Directory -Force $runFolder
	$files = @{ Codex = Join-Path $root "$Name.left"; Claude = Join-Path $root "$Name.right" }
	$request = [ordered]@{
		template = Join-Path $copy 'Prompts\Answer questions.md'; mode = 'questions'; job = 'WI01114979'; task = 'que-1'
		pullRequests = @($PullRequests); otherPullRequests = @(); aspects = @(); name = 'WI01114979 — Questions'; kinds = @('Questions')
		taskType = 'QUE'; workflow = 'wf-1'; jobFolder = $jobFolder; runFolder = $runFolder; agentFolder = $agentFolder
		scriptsRoot = $copy; pwsh = (Get-Process -Id $PID).Path; deadline = 60; round = 1; continue = $null; previous = $null
		repeatTemplate = Join-Path $copy 'Prompts\Repeat review.md'; continueTemplate = Join-Path $copy 'Prompts\Continue questions.md'
		targets = @(
			[ordered]@{ file = $files.Codex; agent = 'Codex'; partner = 'Claude'; start = 'new'; session = $null; forkFrom = $null }
			[ordered]@{ file = $files.Claude; agent = 'Claude'; partner = 'Codex'; start = 'new'; session = '11111111-1111-4111-8111-111111111111'; forkFrom = $null }
		)
	}
	$requestFile = Join-Path $root "$Name.request.json"
	Set-Content -LiteralPath $requestFile -Value (ConvertTo-Json -Depth 6 $request) -Encoding utf8
	$r = Invoke-TestScript $wrapper @('-RequestFile', $requestFile)
	[pscustomobject]@{ Code = $r.Code; Output = $r.Text; Folder = $runFolder; Codex = $(if (Test-Path $files.Codex) { [IO.File]::ReadAllText($files.Codex) }); Claude = $(if (Test-Path $files.Claude) { [IO.File]::ReadAllText($files.Claude) }) }
}

# ---- Notes with questions and a link ----
Set-Content -LiteralPath $env:ANSWER_PROMPT_NOTES -Encoding utf8 -NoNewline -Value '<p>IBL 30-Nov-26: Hi Anton,</p><p>Which movement messages belong to is unclear (Departure vs. Arrival).</p><p><a href="https://github.com/WiseTechGlobal/Customs.Specifications/pull/5409#pullrequestreview-6110204797">review</a></p>'
$run = Invoke-Builder '20261130-1500_Questions'
$codex = "$($run.Codex)"
$claude = "$($run.Claude)"
Assert-Test 'prompt: the template of the answers, with the task and the pull request' ($run.Code -eq 0 -and $codex.StartsWith('Подготовь ответы на вопросы задачи Question (QUE) ') -and $codex.Contains('ProcessTaskForJob/que-1') -and $codex.Contains("PR, о которых вопросы: $url")) "$($run.Output) :: $($codex.Substring(0, [Math]::Min(400, $codex.Length)))"
Assert-Test 'prompt: the notes quoted, with the file and their link' ($codex.Contains('> IBL 30-Nov-26: Hi Anton,') -and $codex.Contains('> Which movement messages belong to is unclear (Departure vs. Arrival).') -and $codex.Contains("(сохранены в ``$(Join-Path $run.Folder 'Questions.md')``)") -and $codex.Contains('- https://github.com/WiseTechGlobal/Customs.Specifications/pull/5409#pullrequestreview-6110204797')) $codex
Assert-Test 'prompt: the answer file and FinishAnswers of each agent, no FinishReview' ($codex.Contains((Join-Path $run.Folder 'Answers_Codex.json')) -and $codex.Contains("-Agent Codex -Check") -and $claude.Contains((Join-Path $run.Folder 'Answers_Claude.json')) -and $codex.Contains('FinishAnswers.ps1') -and -not $codex.Contains('FinishReview.ps1') -and -not $codex.Contains('{')) $codex
$saved = [IO.File]::ReadAllText((Join-Path $run.Folder 'Questions.md'))
$runJson = Get-Content -Raw (Join-Path $run.Folder 'run.json') | ConvertFrom-Json
Assert-Test 'folder: Questions.md with the text of the notes, and run.json of the mode questions' ($saved.StartsWith('IBL 30-Nov-26: Hi Anton,') -and $saved.Contains('#pullrequestreview-6110204797') -and $runJson.mode -eq 'questions' -and @($runJson.kinds) -contains 'Questions' -and $runJson.task -eq 'que-1') $saved

# ---- Notes without text ----
Set-Content -LiteralPath $env:ANSWER_PROMPT_NOTES -Encoding utf8 -NoNewline -Value '<p> </p>'
$run = Invoke-Builder '20261130-1510_Questions'
Assert-Test 'prompt: empty notes send the agents to the pull request' ("$($run.Codex)".Contains('В заметках задачи нет текста. Вопросы — в PR') -and -not (Test-Path -LiteralPath (Join-Path $run.Folder 'Questions.md'))) "$($run.Codex)"

# ---- A Question task without a pull request ----
Set-Content -LiteralPath $env:ANSWER_PROMPT_NOTES -Encoding utf8 -NoNewline -Value '<p>Does the title change with the language?</p>'
$run = Invoke-Builder '20261130-1520_Questions' @()
$codex = "$($run.Codex)"
Assert-Test 'prompt: without a pull request, the questions of the notes and no line of the pull requests' ($run.Code -eq 0 -and $codex.Contains('> Does the title change with the language?') -and -not $codex.Contains('PR, о которых вопросы') -and -not $codex.Contains('{') -and $codex.Contains('Answers_Codex.json')) "$($run.Output) :: $codex"

Complete-Test
