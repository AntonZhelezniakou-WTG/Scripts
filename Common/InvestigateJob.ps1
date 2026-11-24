# The actions of an investigation of Investigate outside its folder. The agents call them when the steps of
# InvestigateStep.ps1 tell them:
#   repo     Prepares a repository for the investigation (Initialize-InvestigationRepository of Investigations.ps1):
#            clones it when it has no clone, fetches origin, and fast-forwards a clean main copy on its main branch, except
#            in a repository with a baseline, such as CargoWise. A main copy on another branch or with changes stays as it
#            is: the step ends with exit code 2 and the question for the user, and -Use origin or -Use current gives the
#            answer. The repository goes into repositories of investigation.json: the hook of Claude then refuses the
#            changes of its files.
#   publish  Publishes the agreed report in ediProd, after the user agrees: the block of the report goes into the
#            description of the work item and into the notes of the task of the investigation. A report of more than
#            $inlineLineLimit lines goes into eDocs as a Markdown file, and the block has its brief and the name of the
#            file. The files in Artifacts\ that the report names go into eDocs too. ediProd does not take a file from a
#            system folder, so the files go through C:\Downloads\<job> (Get-InvestigationUploadFolder). A later publish of
#            a changed report is an update: its block says so, and its file gets the time in its name. A publish that
#            runs again after a problem makes no write twice. A text with something that looks like a password or a
#            token stops the publish, unless -Force.
#
#   InvestigateJob repo -Folder <folder> -Name <repository> [-Use origin|current]
#   InvestigateJob publish -Folder <folder> [-WhatIf] [-Force] [-NoLogin]
#
# Exit codes: 0 done, 1 a problem (standard error), 2 (repo) the user must answer the question on standard output.
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0)]
	[string]$Step,
	[string]$Folder,
	[string]$Name,
	[ValidateSet('', 'origin', 'current')]
	[string]$Use = '',
	[switch]$WhatIf,
	[switch]$Force,
	[switch]$NoLogin
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
$PSNativeCommandUseErrorActionPreference = $false
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
. (Join-Path $PSScriptRoot 'common.ps1')

trap {
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 130 }
	[Console]::Error.WriteLine("InvestigateJob: $($_.Exception.Message)")
	exit 1
}

$utf8 = [Text.UTF8Encoding]::new($false)
# A report of this many lines at most goes into the description and the notes as it is, without a file.
$inlineLineLimit = 30
$reportFiles = 'Investigation.md', 'Brief.md', 'Questions.md'
# The kinds of files in Artifacts\ that go into eDocs, and their size at most.
$artifactExtensions = '.md', '.txt', '.json', '.csv', '.sql', '.log', '.kql', '.xml', '.yaml', '.yml', '.ps1', '.png', '.jpg', '.jpeg'
$artifactBytesLimit = 10MB

if ($Step -notin 'repo', 'publish') { throw 'Give a step: repo or publish.' }
if (-not $Folder) { throw 'Give -Folder: the folder of the investigation.' }
$Folder = [IO.Path]::GetFullPath($Folder)
if (-not (Test-Path -LiteralPath (Join-Path $Folder 'investigation.json') -PathType Leaf)) { throw "$Folder is not the folder of an investigation: it has no investigation.json." }

function Write-Line { param([string]$Text) [Console]::Out.WriteLine($Text) }

# ---- repo ----

function Invoke-Repo {
	if (-not "$Name".Trim()) { throw 'Give -Name: the repository, such as CargoWise, WiseTechGlobal/CargoWise, or its GitHub link.' }
	$repo = Resolve-InvestigationRepository $Name
	# One preparation of a repository at a time, also from the other agent.
	# The prefix Global\ of the name of a mutex has its letter case: only the name of the repository goes to lowercase.
	$mutex = [Threading.Mutex]::new($false, "Global\InvestigateRepo-$("$($repo.Owner)-$($repo.Name)".ToLowerInvariant())")
	$owned = $false
	try {
		try { $owned = $mutex.WaitOne([TimeSpan]::FromMinutes(20)) } catch [Threading.AbandonedMutexException] { $owned = $true }
		if (-not $owned) { throw "Another step prepares $($repo.Owner)/$($repo.Name) for 20 minutes: try again later." }
		$result = Initialize-InvestigationRepository $Name $Use
	} finally {
		if ($owned) { $mutex.ReleaseMutex() }
		$mutex.Dispose()
	}
	if ($result.Ask) {
		Write-Line "Спроси меня и дождись ответа, ничего не меняя в клоне:`n$($result.Ask)`nС моим ответом выполни этот шаг снова: с -Use origin, с -Use current, или без -Use, когда я переключу клон."
		exit 2
	}
	$round = 1
	Use-InvestigationLock $Folder {
		$state = Read-InvestigationState $Folder
		Add-InvestigationRepository $state $result.Entry
		Save-InvestigationState $Folder $state
		$script:round = if ($state.round) { [int]$state.round } else { 1 }
	}
	$text = Format-InvestigationRepository $result.Entry
	Add-InvestigationJournal $Folder $round "репозиторий $($result.Entry.repository)" $text
	Write-Line "$text`nПрочитай в нём инструкции корня (AGENTS.md, CLAUDE.md) и инструкции в папках на пути к файлам, которые читаешь. Код только читай: hook Claude не даст менять файлы клона."
}

# ---- publish ----

function Get-ReportHash {
	$text = (@($reportFiles | ForEach-Object { $path = Join-Path $Folder $_; "$_`n$(if (Test-Path -LiteralPath $path -PathType Leaf) { [IO.File]::ReadAllText($path) })" }) -join "`n")
	[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($utf8.GetBytes($text))).ToLowerInvariant()
}

# The texts that look like a password, a token, or a key: Name and the first line with each.
function Find-Secrets {
	param([string[]]$Paths)
	$patterns = @(
		'(?i)\b(?:password|passwd|pwd|secret|api[_-]?key|access[_-]?token|client[_-]?secret)\b\s*[:=]\s*["'']?[^\s"'';,]{4,}'
		'\beyJ[A-Za-z0-9_-]{15,}\.[A-Za-z0-9_-]{15,}\.'
		'\bgh[pousr]_[A-Za-z0-9]{30,}'
		'\bAKIA[0-9A-Z]{16}\b'
		'(?i)\bBearer\s+[A-Za-z0-9._~+/=-]{20,}'
	)
	foreach ($path in $Paths) {
		if ([IO.Path]::GetExtension($path) -in '.png', '.jpg', '.jpeg') { continue }
		$number = 0
		foreach ($line in [IO.File]::ReadAllLines($path)) {
			$number++
			if (@($patterns | Where-Object { $line -match $_ }).Count) { [pscustomobject]@{ Name = (Split-Path $path -Leaf); Line = $number }; break }
		}
	}
}

# Markdown as the basic HTML of ediProd (paragraphs, lists, bold, code, and links): pandoc, or else a simple conversion.
# The headings become bold paragraphs.
function ConvertTo-EdiHtml {
	param([string]$Markdown)
	$pandoc = Find-Program 'pandoc'
	$html = $null
	if ($pandoc) {
		$temp = Join-Path ([IO.Path]::GetTempPath()) "investigate-$([guid]::NewGuid().ToString('N')).md"
		try {
			[IO.File]::WriteAllText($temp, $Markdown, $utf8)
			$result = Invoke-Native $pandoc @('-f', 'gfm', '-t', 'html', '--wrap=none', $temp) -TimeoutSeconds 60
			if (-not $result.Code) { $html = [Text.Encoding]::UTF8.GetString($result.Bytes) }
		} finally {
			Remove-Item -LiteralPath $temp -ErrorAction SilentlyContinue
		}
	}
	if (-not $html) {
		$encode = { param($text) $value = [Net.WebUtility]::HtmlEncode($text); $value = [regex]::Replace($value, '\*\*(.+?)\*\*', '<strong>$1</strong>'); $value = [regex]::Replace($value, '`([^`]+)`', '<code>$1</code>'); [regex]::Replace($value, '\[([^\]]+)\]\((https?://[^)\s]+)\)', '<a href="$2">$1</a>') }
		$parts = [System.Collections.Generic.List[string]]::new()
		$list = $false
		foreach ($line in ($Markdown -split '\r?\n')) {
			if ($line -match '^\s*[-*]\s+(.*)$') {
				if (-not $list) { $parts.Add('<ul>'); $list = $true }
				$parts.Add("<li>$(& $encode $Matches[1])</li>")
				continue
			}
			if ($list) { $parts.Add('</ul>'); $list = $false }
			if ($line -match '^#{1,6}\s+(.*)$') { $parts.Add("<h3>$(& $encode $Matches[1])</h3>") }
			elseif ($line.Trim()) { $parts.Add("<p>$(& $encode $line.Trim())</p>") }
		}
		if ($list) { $parts.Add('</ul>') }
		$html = $parts -join ''
	}
	$html = [regex]::Replace($html, '(?is)<h([1-6])[^>]*>(.*?)</h\1>', '<p><strong>$2</strong></p>')
	$html = [regex]::Replace($html, '\s(?:id|class)="[^"]*"', '')
	($html -replace '\r?\n', '').Trim()
}

function Invoke-EdiWrite {
	param([string[]]$Arguments, [string]$What)
	$result = Invoke-EdiCli $Arguments
	if ($result.Code) {
		$message = Get-FirstLine $(if ($result.Error) { $result.Error } else { $result.Output })
		throw "edi could not $What (exit code $($result.Code))$(if ($message) { ": $message" } else { '.' })"
	}
	$result.Output
}

function Invoke-Publish {
	$state = Read-InvestigationState $Folder
	if ($state.phase -notin 'done', 'published') { throw "The report is not agreed yet: the phase is $($state.phase). Publish it after the agreement of Claude (InvestigateStep)." }
	$job = [string]$state.job
	if ($job -notmatch '^(WI|CS|PRJ)\d{5,}$') { throw 'The investigation has no ediProd job.' }
	$isWorkItem = $job -like 'WI*'
	$reportPath = Join-Path $Folder 'Investigation.md'
	$briefPath = Join-Path $Folder 'Brief.md'
	foreach ($path in $reportPath, $briefPath) { if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "$path is missing." } }
	$hash = Get-ReportHash
	$earlier = @($state.published | Where-Object { $_ })
	if (@($earlier | Where-Object { $_.hash -eq $hash }).Count) {
		Write-Line 'This report is published already: nothing changed after the last publish.'
		return
	}
	# The task of the investigation: the last task of the current round, else the last task.
	$task = @($state.tasks | Where-Object { $_ -and [int]$_.round -eq [int]$state.round }) | Select-Object -Last 1
	if (-not $task) { $task = @($state.tasks | Where-Object { $_ }) | Select-Object -Last 1 }
	$label = if ($state.coverage -eq 'workflow') { "Investigation $([char]0x2014) $($state.workflow.title)" } else { 'Investigation' }
	$isUpdate = [bool]$earlier.Count
	$now = Get-Date
	# The name of the file has only an ASCII hyphen: the label of the block keeps its dash.
	$base = ConvertTo-InvestigationFileName "$job $($label.Replace([string][char]0x2014, '-'))"
	$reportName = if ($isUpdate) { "$base (update $($now.ToString('yyyy-MM-dd HHmm', [cultureinfo]::InvariantCulture))).md" } else { "$base.md" }
	# A run again after a problem keeps the name of the file of its earlier run.
	if ($state.publishing -and $state.publishing.hash -eq $hash -and $state.publishing.reportName) { $reportName = [string]$state.publishing.reportName }

	$report = [IO.File]::ReadAllText($reportPath)
	$reportLines = @($report -split '\r?\n')
	$lines = @($reportLines | Where-Object { $_.Trim() })
	$inline = $lines.Count -le $inlineLineLimit
	# The artifacts that the report names, which earlier publishes did not upload.
	$uploadedBefore = @($earlier | ForEach-Object { $_.files } | Where-Object { $_ })
	$artifacts = @(Get-ChildItem -LiteralPath (Join-Path $Folder 'Artifacts') -File -ErrorAction SilentlyContinue | Where-Object {
		$_.Extension -in $artifactExtensions -and $_.Length -le $artifactBytesLimit -and $report.IndexOf($_.Name, [StringComparison]::OrdinalIgnoreCase) -ge 0 -and $_.Name -notin $uploadedBefore
	})
	$secrets = @(Find-Secrets @(@($reportPath, $briefPath) + @(Get-Item -LiteralPath (Join-Path $Folder 'Questions.md') -ErrorAction SilentlyContinue | ForEach-Object FullName) + @($artifacts | ForEach-Object FullName)))
	if ($secrets.Count -and -not $Force) {
		throw "Something looks like a password, a token, or a key: $(@($secrets | ForEach-Object { "$($_.Name), line $($_.Line)" }) -join '; '). Remove it, or give -Force when it is not a secret."
	}

	# The block for the description and the notes.
	$date = $now.ToString('yyyy-MM-dd', [cultureinfo]::InvariantCulture)
	$heading = "<p><strong>$([Net.WebUtility]::HtmlEncode("$label$(if ($isUpdate) { ' update' }) ($date)")):</strong></p>"
	$body = if ($inline) {
		# The first line of the report is its heading, which the label repeats.
		ConvertTo-EdiHtml ((@($reportLines | Select-Object -Skip ([array]::IndexOf($reportLines, $lines[0]) + 1))) -join "`n")
	} else {
		ConvertTo-EdiHtml ([IO.File]::ReadAllText($briefPath))
	}
	$footer = @(
		if (-not $inline) { "<p>Full report: eDoc <em>$([Net.WebUtility]::HtmlEncode($reportName))</em>.</p>" }
		if ($artifacts.Count) { "<p>Artifacts in eDocs: $(@($artifacts | ForEach-Object { "<em>$([Net.WebUtility]::HtmlEncode($_.Name))</em>" }) -join ', ').</p>" }
	) -join ''
	$block = "$heading$body$footer"

	# The writes, each with a key: a publish that runs again after a problem skips the writes of its earlier run.
	$writes = [System.Collections.Generic.List[object]]::new()
	$uploadFolder = if (-not $WhatIf) { Get-InvestigationUploadFolder $job } else { Join-Path $investigationUploadRoot $job }
	if (-not $inline) { $writes.Add([pscustomobject]@{ Key = "file:$reportName"; Kind = 'file'; Source = $reportPath; Name = $reportName; What = "the report $reportName into eDocs of $job" }) }
	foreach ($artifact in $artifacts) { $writes.Add([pscustomobject]@{ Key = "file:$($artifact.Name)"; Kind = 'file'; Source = $artifact.FullName; Name = $artifact.Name; What = "the artifact $($artifact.Name) into eDocs of $job" }) }
	if ($isWorkItem) { $writes.Add([pscustomobject]@{ Key = 'description'; Kind = 'description'; What = "the block into the description of $job" }) }
	if ($task.key) { $writes.Add([pscustomobject]@{ Key = "notes:$($task.key)"; Kind = 'notes'; Task = $task; What = "the block into the notes of the task $($task.type) $($task.title)" }) }

	if ($WhatIf) {
		Write-Line "WhatIf: the publish of the report $(if ($isUpdate) { '(an update) ' })of $job$(if ($inline) { ", $($lines.Count) lines: inline, without a file" } else { ", $($lines.Count) lines: a file in eDocs and the brief" })."
		foreach ($write in $writes) { Write-Line "WhatIf: write $($write.What)$(if ($write.Kind -eq 'file') { " (through $(Join-Path $uploadFolder $write.Name))" })." }
		if (-not $isWorkItem) { Write-Line "WhatIf: $job is not a work item: no description." }
		if ($secrets.Count) { Write-Line "WhatIf: -Force publishes texts that look like secrets: $(@($secrets | ForEach-Object { "$($_.Name), line $($_.Line)" }) -join '; ')." }
		Write-Line "WhatIf: the block (HTML):`n$block"
		return
	}

	$pending = if ($state.publishing -and $state.publishing.hash -eq $hash) { $state.publishing } else { [ordered]@{ hash = $hash; reportName = $reportName; done = @() } }
	Use-InvestigationLock $Folder {
		$current = Read-InvestigationState $Folder
		$current.publishing = $pending
		Save-InvestigationState $Folder $current
	}
	$done = [System.Collections.Generic.List[string]]@(@($pending.done | Where-Object { $_ }))
	$texts = [System.Collections.Generic.List[string]]::new()
	foreach ($write in $writes) {
		if ($write.Key -in $done) { Write-Line "Done before: $($write.What)."; $texts.Add($write.What); continue }
		switch ($write.Kind) {
			'file' {
				$target = Join-Path $uploadFolder $write.Name
				Copy-Item -LiteralPath $write.Source -Destination $target -Force
				$description = if ($write.Source -eq $reportPath) { "$label report" } else { "$label artifact" }
				$null = Invoke-EdiWrite @('file', 'upload', $job, $target, '--type', 'INT', '--description', $description) "upload $($write.Name)"
			}
			'description' { $null = Invoke-EdiWrite @('workitem', 'update', $job, '--description', $block) "add the block to the description of $job" }
			'notes' { $null = Invoke-EdiWrite @('task', 'notes', 'append', [string]$write.Task.key, '--content', $block) "add the block to the notes of the task $($write.Task.key)" }
		}
		$done.Add($write.Key)
		$texts.Add($write.What)
		Write-Line "Wrote $($write.What)."
		Use-InvestigationLock $Folder {
			$current = Read-InvestigationState $Folder
			$current.publishing = [ordered]@{ hash = $hash; reportName = $reportName; done = @($done) }
			Save-InvestigationState $Folder $current
		}
	}
	$round = 1
	Use-InvestigationLock $Folder {
		$current = Read-InvestigationState $Folder
		$current.published = @(@($current.published | Where-Object { $_ }) + [ordered]@{
			at = (Get-AgentNow); round = $current.round; hash = $hash; inline = $inline; reportName = $(if (-not $inline) { $reportName })
			files = @($writes | Where-Object Kind -EQ 'file' | ForEach-Object Name); task = $task.key; writes = @($texts)
		})
		$current.Remove('publishing')
		$current.phase = 'published'
		Save-InvestigationState $Folder $current
		$script:round = if ($current.round) { [int]$current.round } else { 1 }
	}
	Add-InvestigationJournal $Folder $round "публикация$(if ($isUpdate) { ' (обновление)' })" ((@($texts | ForEach-Object { "- $_" })) -join "`n")
	Write-Line "Published: $(@($texts) -join '; ')."
}

switch ($Step) {
	'repo' { Invoke-Repo }
	'publish' { Invoke-Publish }
}
exit 0
