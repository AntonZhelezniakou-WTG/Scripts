# The publish step of UatDoc. Codex runs it when the UAT document is ready, without a question to the user:
#   1. It uploads the document into eDocs of the job with the type UAT (edi file upload), and finds the new eDoc in the
#      list of the eDocs of the job: edi does not give its key. ediProd does not take a file from a system folder, so
#      the document is in C:\Downloads\<job> or ~\Downloads\<job> (Get-InvestigationUploadFolder). A document that changed
#      after an upload goes as an update, with the time in its name. The step publishes the documents of work items and
#      projects, not of incidents (CS).
#   2. It adds the link of the eDoc to the notes of the task and of the open CBF tasks of the workflow of the task. The link
#      is the link of the CargoWise client that ediProd adds, edient:Command=ShowStorageDoc, without its hash: the client
#      (VerifyHashIfProvided of EnterpriseUrlHandlerService in CargoWise) checks the hash only when the link has one.
#   3. It completes the task with the standard estimate of PAVE less one minute as the actual duration, 1 minute at least.
#      A closed or cancelled task stays as it is.
#   4. It writes the path of the document, the link of the eDoc, and the link of the job.
# A run again after a problem makes no write twice: uat.json keeps the writes that are done. -WhatIf shows the writes, and
# only reads ediProd.
#
#   UatPublish -Folder <folder of the document> [-WhatIf] [-NoLogin]
#
# Exit codes: 0 done, 1 a problem (standard error).
[CmdletBinding(PositionalBinding = $false)]
param(
	[string]$Folder,
	[switch]$WhatIf,
	[switch]$NoLogin
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
$PSNativeCommandUseErrorActionPreference = $false
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
. (Join-Path $PSScriptRoot 'common.ps1')

trap {
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 130 }
	[Console]::Error.WriteLine("UatPublish: $($_.Exception.Message)")
	exit 1
}

$stateName = 'uat.json'
$uatDocType = 'UAT'
$uatDocTypeName = 'Unit Acceptance Testing'
$reviewTaskType = 'CBF'
# The kinds of the jobs in the eDocs API of Glow, as GetContext reads them. The key of a work item or a project in PAVE
# (jobKey) is also the key of its row, which the API and the link need. An incident has another key in PAVE: the step
# does not publish its documents.
$eDocJobTypes = @{ WI = 'IWorkItem'; PRJ = 'IWorkProject' }
# The reads of the list of the eDocs after an upload, and the wait between them: the list can show the new eDoc later.
$findTries = 5
$findWaitSeconds = 2

if (-not $Folder) { throw 'Give -Folder: the folder of the UAT document, with uat.json.' }
$Folder = [IO.Path]::GetFullPath($Folder)
$statePath = Join-Path $Folder $stateName
if (-not (Test-Path -LiteralPath $statePath -PathType Leaf)) { throw "$Folder is not the folder of a UAT document: it has no $stateName." }

function Write-Line { param([string]$Text) [Console]::Out.WriteLine($Text) }

function Read-UatState { [IO.File]::ReadAllText($statePath) | ConvertFrom-Json -AsHashtable -DateKind String }

function Save-UatState {
	param([System.Collections.IDictionary]$State)
	Write-AgentFile $statePath (ConvertTo-Json -InputObject $State -Depth 10)
}

# The link of the CargoWise client to an eDoc of the job, as ediProd makes it: from a work item, the client can open the
# eDoc for a change (SourceEntityType).
function New-UatEDocLink {
	param([string]$Job, [string]$JobKey, [string]$DocId)
	$parts = @('Command=ShowStorageDoc', "BusinessEntityPK=$JobKey", "StorageDocPK=$DocId") + @(if ($Job -like 'WI*') { 'SourceEntityType=WorkItem' }) + @('Domain=wtg.zone', 'Instance=ediProd')
	"edient:$($parts -join '&')"
}

# The eDocs of the job with the type UAT, the oldest first.
function Get-UatEDocs {
	param([object]$Session, [string]$JobType, [string]$JobKey)
	# Invoke-Glow gives the list as one object: the variable lets the pipeline enumerate it.
	$data = Invoke-Glow $Session 'GET' "/api/documents/eDocs/$JobType/$JobKey/details?includeDeleted=false" -What 'the eDocs of the job'
	@($data | Where-Object { $_ -and $_.IsDeleted -ne $true -and [string]$_.DocumentTypeCode -eq $uatDocType -and [string]$_.Id -match "^$paveGuidPattern$" } |
		Sort-Object { [string]($_.DateAdded ?? $_.LastEditDate) })
}

# The eDoc of the upload among the UAT eDocs that were not there before it (Before, keys in lowercase): the last with the
# name of the file, or with -AnyName the only new one. The list gives the name without its extension (FileName) and the
# extension (DataType), and ediProd can change a long name.
function Select-UatEDoc {
	param([object[]]$Docs, [string[]]$Before, [string]$FileName, [switch]$AnyName)
	$base = [IO.Path]::GetFileNameWithoutExtension($FileName)
	$extension = [IO.Path]::GetExtension($FileName).TrimStart('.')
	$new = @($Docs | Where-Object { ([string]$_.Id).ToLowerInvariant() -notin $Before })
	$named = @($new | Where-Object { [string]$_.FileName -eq $FileName -or ([string]$_.FileName -eq $base -and [string]$_.DataType -eq $extension) })
	if ($named.Count) { return $named[-1] }
	if ($AnyName -and $new.Count -eq 1) { return $new[0] }
}

# The standard estimate of the task in minutes, from the tasks of its workflow in PAVE, or $null.
function Get-UatStandardEstimate {
	param([object]$Session, [string]$WorkflowKey, [string]$TaskKey)
	$data = Invoke-Glow $Session 'GET' "/pave/workflows/$WorkflowKey/tasks" -What 'the tasks of the workflow'
	$row = @($data | Where-Object { $_ -and (ConvertTo-WorkGuid $_.taskId) -eq $TaskKey }) | Select-Object -First 1
	if ($row -and $null -ne $row.standardEstimateInMinutes) { [int]$row.standardEstimateInMinutes }
}

# ---- Main ----

$state = Read-UatState
$job = [string]$state.job
if ($job -notmatch '^(WI|CS|PRJ)\d{5,}$') { throw "$stateName has no ediProd job: run UatDoc again." }
$jobType = $eDocJobTypes[$Matches[1]]
if (-not $jobType) { throw "The step publishes the documents of work items and projects only. Upload the document into the eDocs of $job yourself, add its link to the notes of the task and of the open $reviewTaskType tasks, and complete the task." }
$jobKey = ConvertTo-WorkGuid $state.jobKey
$taskKey = ConvertTo-WorkGuid $state.task.key
$workflowKey = ConvertTo-WorkGuid $state.workflow.key
if (-not $jobKey -or -not $taskKey -or -not $workflowKey) { throw "$stateName has no key of the job, of the task, or of the workflow: run UatDoc again." }
$document = [string]$state.document
if (-not $document -or -not (Test-Path -LiteralPath $document -PathType Leaf)) { throw "The document $document does not exist: write it first." }
if (-not ([IO.File]::ReadAllText($document)).Trim()) { throw "The document $document is empty." }
$hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.File]::ReadAllBytes($document))).ToLowerInvariant()
$taskText = "$($state.task.type) $($state.task.title)"

function Write-UatResult {
	param([object]$Entry, [string]$TaskLine)
	Write-Line "Document: $document"
	Write-Line "eDoc:     $($Entry.link)"
	Write-Line "Job:      $($state.jobLink)"
	if ($TaskLine) { Write-Line "Task:     $TaskLine" }
}

$earlier = @($state.published | Where-Object { $_ -and $_.task -eq $taskKey -and $_.hash -eq $hash }) | Select-Object -Last 1
if ($earlier) {
	Write-Line 'This document is published for this task already: nothing changed after the publish.'
	Write-UatResult $earlier $null
	exit 0
}

# One publish of the task at a time.
$mutex = [System.Threading.Mutex]::new($false, (Get-SharedLockName "UatPublish-$taskKey"))
$owned = $false
$session = $null
try {
	try { $owned = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $owned = $true }
	if (-not $owned) { throw 'Another UatPublish runs for this task: wait for its end.' }

	# The upload of this text, of an earlier publish (such as for an earlier task of the workflow), or else its name: the
	# name of the document, or for a later upload the name with the time. A run again after a problem keeps the name.
	$uploads = @($state.uploads | Where-Object { $_ })
	$upload = @($uploads | Where-Object { $_.hash -eq $hash }) | Select-Object -Last 1
	$pending = if ($state.publishing -and $state.publishing.hash -eq $hash -and $state.publishing.task -eq $taskKey) { $state.publishing } else { [ordered]@{ hash = $hash; task = $taskKey; fileName = $null; before = $null; uploaded = $null; link = $null; done = @() } }
	$leaf = Split-Path $document -Leaf
	$fileName = if ($upload) { [string]$upload.fileName } elseif ($pending.fileName) { [string]$pending.fileName } elseif (-not $uploads.Count) { $leaf } else {
		"$([IO.Path]::GetFileNameWithoutExtension($leaf)) (update $((Get-Date).ToString('yyyy-MM-dd HHmm', [cultureinfo]::InvariantCulture)))$([IO.Path]::GetExtension($leaf))"
	}

	$session = Open-PaveTaskSession -Command 'UatPublish' -NoLogin:$NoLogin
	$record = Get-PaveReviewTask $session $taskKey
	if (-not $record) { throw "ediProd has no task $taskKey." }
	$reviews = @(Get-PaveWorkflowTasks $session $workflowKey | Where-Object { $_.P9_Type -eq $reviewTaskType -and $_.P9_Status -notin 'CLS', 'CAN' -and ([string]$_.P9_PK).ToLowerInvariant() -ne $taskKey })
	$status = [string]$record.P9_Status
	$closed = $status -in 'CLS', 'CAN'
	$standard = if (-not $closed) { Get-UatStandardEstimate $session $workflowKey $taskKey }
	$minutes = if ($standard) { [Math]::Max(1, $standard - 1) }

	# The writes, each with a key: a publish that runs again after a problem skips the writes of its earlier run.
	$writes = [System.Collections.Generic.List[object]]::new()
	if (-not $upload) { $writes.Add([pscustomobject]@{ Key = "upload:$fileName"; Kind = 'upload'; What = "upload $fileName into eDocs of $job with the type $uatDocType" }) }
	$writes.Add([pscustomobject]@{ Key = "notes:$taskKey"; Kind = 'notes'; Task = $taskKey; What = "add the link of the eDoc to the notes of the task $taskText" })
	foreach ($review in $reviews) {
		$writes.Add([pscustomobject]@{ Key = "notes:$(([string]$review.P9_PK).ToLowerInvariant())"; Kind = 'notes'; Task = ([string]$review.P9_PK).ToLowerInvariant(); What = "add the link of the eDoc to the notes of the task $($review.P9_Type) $(Format-PaveTask $review)" })
	}
	if (-not $closed) { $writes.Add([pscustomobject]@{ Key = "complete:$taskKey"; Kind = 'complete'; What = "complete the task $taskText with Actual Duration $(if ($minutes) { "$minutes min (Std Est $standard min)" } else { 'unknown: PAVE gives no Std Est' })" }) }

	if ($WhatIf) {
		Write-Line "WhatIf: the publish of $document for the task $taskText."
		if ($upload) { Write-Line "WhatIf: the eDoc $($upload.fileName) of an earlier publish has this text: no upload." }
		foreach ($write in $writes) { Write-Line "WhatIf: $(if ($write.Key -in @($pending.done)) { 'done before: ' })$($write.What)." }
		if ($closed) { Write-Line "WhatIf: the task has the status $($status): the publish does not complete it." }
		if (-not $reviews.Count) { Write-Line "WhatIf: the workflow has no open $reviewTaskType task." }
		exit 0
	}

	$pending.fileName = $fileName
	$state.publishing = $pending
	Save-UatState $state
	$done = [System.Collections.Generic.List[string]]@(@($pending.done | Where-Object { $_ }))
	$link = if ($upload) { [string]$upload.link } else { [string]$pending.link }
	$taskLine = if ($closed) { "the status $status before the publish: not changed" }
	foreach ($write in $writes) {
		if ($write.Key -in $done) {
			Write-Line "Done before: $($write.What)."
			if ($write.Kind -eq 'complete') { $taskLine = "completed with Actual Duration $minutes min (Std Est $standard min)" }
			continue
		}
		switch ($write.Kind) {
			'upload' {
				# The UAT eDocs before the upload: a run again after a problem finds its upload among the others. After
				# the upload (uploaded), a run again only looks for it: it does not upload the document twice.
				if ($null -eq $pending.before) {
					$pending.before = @(Get-UatEDocs $session $jobType $jobKey | ForEach-Object { ([string]$_.Id).ToLowerInvariant() })
					Save-UatState $state
				}
				$before = @($pending.before | Where-Object { $_ })
				$doc = Select-UatEDoc (Get-UatEDocs $session $jobType $jobKey) $before $fileName -AnyName:([bool]$pending.uploaded)
				if (-not $doc -and -not $pending.uploaded) {
					$source = $document
					if ($fileName -ne $leaf) {
						$source = Join-Path (Split-Path $document) $fileName
						Copy-Item -LiteralPath $document -Destination $source -Force
					}
					$null = Invoke-EdiCliChecked @('file', 'upload', $job, (ConvertTo-WindowsPath $source), '--type', $uatDocType, '--description', "UAT document: $($state.workflow.title)") "upload $fileName"
					$pending.uploaded = Get-AgentNow
					Save-UatState $state
				}
				for ($try = 1; -not $doc -and $try -le $findTries; $try++) {
					if ($try -gt 1) { Start-Sleep -Seconds $findWaitSeconds }
					$doc = Select-UatEDoc (Get-UatEDocs $session $jobType $jobKey) $before $fileName -AnyName
				}
				if (-not $doc) {
					throw "edi uploaded $fileName at $($pending.uploaded), but the eDocs of $job do not show it as the only new UAT eDoc. When the eDocs show it later, run the step again. When they do not have it, remove ""publishing"" from $statePath, and run the step again."
				}
				$docId = ([string]$doc.Id).ToLowerInvariant()
				$link = New-UatEDocLink $job $jobKey $docId
				$pending.link = $link
				$state.uploads = @($uploads + [ordered]@{ hash = $hash; fileName = $fileName; docId = $docId; link = $link; at = (Get-AgentNow) })
			}
			'notes' {
				$added = Add-PaveTaskNotesLink $session $write.Task $link "File $fileName ($uatDocTypeName)"
				if (-not $added) { Write-Line "The notes have the link already: $($write.What)." }
			}
			'complete' {
				if (-not $minutes) { throw "PAVE gives no standard estimate of the task $($taskText): complete it in ediProd yourself." }
				Complete-PaveTask $session $taskKey $minutes
				$taskLine = "completed with Actual Duration $minutes min (Std Est $standard min)"
			}
		}
		$done.Add($write.Key)
		$pending.done = @($done)
		Save-UatState $state
		Write-Line "Done: $($write.What)."
	}

	$entry = [ordered]@{
		task = $taskKey; hash = $hash; fileName = $fileName; docId = $(if ($upload) { $upload.docId } else { @($state.uploads | Where-Object { $_.hash -eq $hash })[-1].docId }); link = $link
		at = (Get-AgentNow); minutes = $minutes; notes = @($writes | Where-Object Kind -EQ 'notes' | ForEach-Object Task)
	}
	$state.published = @(@($state.published | Where-Object { $_ }) + $entry)
	$state.Remove('publishing')
	# The line State of the top pane of UatDoc and rboard show the phase.
	$state.phase = 'published'
	Save-UatState $state
	Write-Line 'Published.'
	Write-UatResult $entry $taskLine
} finally {
	if ($session) { Close-GlowSession $session }
	if ($owned) { $mutex.ReleaseMutex() }
	$mutex.Dispose()
}
exit 0
