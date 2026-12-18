# A run of Gemini for a work of Impl (Common\ImplStep.ps1): the check of the decisions of an important work (kind
# decisions, role decisions), or a reviewer of a review pass of a design work in place of the subagent of Codex (kind
# design, role design). Gemini works alone and only reads (Invoke-GeminiRun of Common\Gemini.ps1). ImplStep starts it
# in a hidden window with the path of a temp JSON request, which this script deletes:
#   kind        decisions or design.
#   n           The number of the check or of the pass: the IDs of the findings are G<n>.<m>.
#   folder      The folder of the work, for the log of the runs.
#   directory   The folder in which agy runs.
#   role        The settings of the role (Get-GeminiRole of Common\AgentQuota.ps1).
#   schemaFile  The JSON schema of the answer: Prompts\Gemini decisions check.schema.json or Prompts\Gemini design
#               review.schema.json.
#   promptFile  The prompt, which ImplStep wrote.
#   statusFile  The state, which ImplStep reads (Review\Check<n>_Gemini.json or Review\Pass<n>_Gemini.json), at each
#               change: state (queued, which ImplStep writes; waiting, for a free slot; running; and done, failed, or
#               skipped), reason, kind, role, model, minutes (the time of the role), startedAt, endedAt, seconds,
#               findings, weights (the findings of each weight of the schema), usage, quotaBefore, quotaAfter, refused,
#               and lockFile: a file that this script holds while it runs, which the system deletes when it ends in any
#               way. ImplStep takes a state waiting or running without a holder of the file, or a state that lasts
#               longer than the wait for a slot and the run can be, for a runner that stopped without its end.
#   resultFile  The result in the form of the results of the subagents, which ImplStep reads (Review\Check<n>_Gemini.md
#               or Review\Pass<n>_Gemini.md). It is there before the state tells done.
param(
	[Parameter(Mandatory)]
	[string]$RequestFile
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
$PSNativeCommandUseErrorActionPreference = $false
# The request first, without the modules: a failure of their load is then a state of the status file. Without the
# request, the state queued of ImplStep gets stale.
$request = [IO.File]::ReadAllText($RequestFile) | ConvertFrom-Json
Remove-Item -LiteralPath $RequestFile -ErrorAction SilentlyContinue
$role = $request.role
$kind = [string]$request.kind
$n = [int]$request.n
$statusFile = [string]$request.statusFile
# The file stays open until the process ends: a status without it tells ImplStep nothing about the runner. It is in
# %TEMP%, not in the folder of the work: a new round of Impl moves the folder Review.
$lockFile = Join-Path ([IO.Path]::GetTempPath()) "impl-gemini-$([guid]::NewGuid().ToString('N')).lock"
$runnerLock = try { [IO.FileStream]::new($lockFile, [IO.FileMode]::Create, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None, 1, [IO.FileOptions]::DeleteOnClose) } catch { $null }
$status = [ordered]@{
	state = 'waiting'; reason = $null; kind = $kind; role = [string]$role.Name; model = [string]$role.Model; minutes = [int]$role.Minutes
	startedAt = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture); endedAt = $null; seconds = 0
	findings = 0; weights = $null; usage = $null; quotaBefore = $null; quotaAfter = $null; refused = @()
	lockFile = $(if ($runnerLock) { $lockFile })
}
try {
	. (Join-Path $PSScriptRoot 'common.ps1')
} catch {
	$status.state = 'failed'
	$status.reason = "The runner of Gemini could not load the scripts: $($_.Exception.Message)"
	$status.endedAt = $status.startedAt
	try { [IO.File]::WriteAllText($statusFile, (ConvertTo-Json -InputObject $status -Depth 6)) } catch { }
	exit 1
}

# The weights of each kind: the value of the schema, and the weight of the heading of a finding, which ImplStep counts.
$geminiImplWeights = @{
	decisions = [ordered]@{ change = 'стоит изменить'; minor = 'мелочь' }
	design = [ordered]@{ blocker = 'блокер'; remark = 'замечание' }
}

# The fields of the schema that the result needs: an answer of agy can be another JSON object.
function Test-GeminiImplOutput {
	param([object]$Output)
	$names = @($Output.PSObject.Properties.Name)
	if ('findings' -notin $names -or 'checked' -notin $names) { return $false }
	if ($kind -eq 'decisions' -and 'approach' -notin $names) { return $false }
	-not @($Output.findings | Where-Object { $_ -and "$($_.weight)" -notin $geminiImplWeights[$kind].Keys }).Count
}

# Writes the status file, again for some seconds while a reader holds it without the share of a delete.
function Save-Status {
	for ($try = 1; ; $try++) {
		try { Write-AgentFile $statusFile (ConvertTo-Json -InputObject $status -Depth 6); return } catch { if ($try -ge 5) { throw } }
		Start-Sleep -Seconds 1
	}
}

# A text in one line, for a heading. Square brackets become round ones: a word of a weight in brackets would give the
# heading a second weight, and ImplStep would refuse the whole result.
function ConvertTo-GeminiLine {
	param([string]$Text)
	("$Text" -replace '\s+', ' ').Trim().Replace('[', '(').Replace(']', ')')
}

# A text of Gemini under a heading: a line that ImplStep could take for a heading of level 2 or 3 or for a finding in
# another form (# or ** before an ID such as G1.2) gets a backslash. Other lines, such as code, stay as they are. A lone
# CR breaks a line too, as in an editor.
function ConvertTo-GeminiBody {
	param([string]$Text, [string]$Empty = '—')
	$lines = @(("$Text".Trim() -replace '\r(?!\n)', "`n") -split '\r?\n' | ForEach-Object { if ($_ -match '^(\s*)(##|#\s*\**[A-Z]\d+\.\d+|\*\*[A-Z]\d+\.\d+)(.*)$') { "$($Matches[1])\$($Matches[2])$($Matches[3])" } else { $_ } })
	$body = ($lines -join "`n").Trim()
	if ($body) { $body } else { $Empty }
}

# The result file of the answer (see resultFile at the head of this file).
function ConvertTo-GeminiImplResult {
	param([Parameter(Mandatory)][object]$Output)
	$weights = $geminiImplWeights[$kind]
	$findings = @($Output.findings | Where-Object { $_ })
	$lines = [System.Collections.Generic.List[string]]::new()
	if ($kind -eq 'decisions') {
		$lines.Add("# Проверка решений $($n): Gemini")
		$lines.Add('')
		$lines.Add("Модель $($role.Model). Gemini проверил решения независимо и только читал файлы.")
		$lines.Add('')
		$lines.Add('## Мой подход')
		$lines.Add('')
		$lines.Add((ConvertTo-GeminiBody $Output.approach))
	} else {
		$lines.Add("# Проход ревью DBD $($n): Gemini")
		$lines.Add('')
		$lines.Add("Модель $($role.Model). Gemini только читал файлы: линтер STE и git он не запускал.")
	}
	$number = 0
	foreach ($finding in $findings) {
		$number++
		$where = if ($kind -eq 'decisions') {
			$section = ConvertTo-GeminiLine $finding.section
			if ($section) { $section } else { 'Решения' }
		} else {
			$file = (ConvertTo-GeminiLine $finding.file).Replace('\', '/').TrimStart('/')
			if (-not $file) { $file = 'DBD' }
			# An answer that the schema did not check can have a line that is no number, such as "12-14".
			$line = 0
			$null = [int]::TryParse("$($finding.line)", [ref]$line)
			if ($line -gt 0) { "$($file):$line" } else { $file }
		}
		$lines.Add('')
		$lines.Add("## G$n.$number [$($weights[[string]$finding.weight])] $where — $(ConvertTo-GeminiLine $finding.title)")
		$lines.Add('')
		$lines.Add((ConvertTo-GeminiBody $finding.body))
	}
	if (-not $findings.Count) {
		$lines.Add('')
		$lines.Add('## Находки')
		$lines.Add('')
		$lines.Add('Находок нет.')
	}
	if ($kind -eq 'decisions') {
		$lines.Add('')
		$lines.Add('## Вопросы к пользователю')
		$lines.Add('')
		# A question that only tells that there are none is not a question.
		$questions = @($Output.questions | Where-Object { "$_".Trim() -and "$_" -notmatch '^\W*Вопросов нет\W*$' })
		if ($questions.Count) {
			$index = 0
			foreach ($question in $questions) {
				$index++
				# The lines after the first are indented: only the first line of a question is an item. Each line is
				# escaped as a body, as an indented line such as "**G1.2** ..." would also look like a finding.
				$text = @((ConvertTo-GeminiBody "$question" '') -split '\n' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
				$lines.Add("$index. $($text[0])")
				foreach ($more in @($text | Select-Object -Skip 1)) { $lines.Add("   $more") }
			}
		} else {
			$lines.Add('Вопросов нет.')
		}
		$lines.Add('')
		$lines.Add('## Смотрел и оставил бы')
		$lines.Add('')
		$lines.Add((ConvertTo-GeminiBody $Output.kept))
	}
	$lines.Add('')
	$lines.Add('## Проверено')
	$lines.Add('')
	$lines.Add((ConvertTo-GeminiBody $Output.checked))
	[pscustomobject]@{ Text = ($lines -join "`n") + "`n"; Findings = $findings }
}

try {
	Save-Status
	$prompt = [IO.File]::ReadAllText([string]$request.promptFile)
	$answerCheck = {
		param($Output)
		if (-not (Test-GeminiImplOutput $Output)) {
			"Gemini gave an answer without the fields of the schema: $((ConvertTo-Json -InputObject $Output -Depth 3 -Compress) -replace '^(.{120}).+$', '$1…')"
		}
	}
	$run = Invoke-GeminiRun -Role $role -Prompt $prompt -SchemaFile ([string]$request.schemaFile) -Directory ([string]$request.directory) -Folder ([string]$request.folder) -Check $answerCheck -OnState {
		param($State)
		$status.state = $State
		Save-Status
	}
	$status.seconds = $run.Seconds
	$status.usage = $run.Usage
	$status.quotaBefore = $run.QuotaBefore
	$status.quotaAfter = $run.QuotaAfter
	$status.refused = @($run.Refused)
	if ($run.State -eq 'done') {
		$result = ConvertTo-GeminiImplResult $run.Output
		Write-AgentFile ([string]$request.resultFile) $result.Text
		$status.findings = $result.Findings.Count
		$status.weights = [ordered]@{}
		foreach ($weight in $geminiImplWeights[$kind].Keys) { $status.weights[$weight] = @($result.Findings | Where-Object { "$($_.weight)" -eq $weight }).Count }
	}
	$status.reason = $run.Reason
	$status.state = $run.State
} catch {
	$status.state = 'failed'
	$status.reason = $_.Exception.Message
} finally {
	$status.endedAt = Get-AgentNow
	try { Save-Status } catch { }
}
