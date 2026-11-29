# The steps of Common\DesignJob.ps1 for a design work. publish: the link of the pull request of the DBD goes into the
# description of the work item and into the notes of the design task, each once. chunk: -WhatIf, the workflows of the
# chunks with the copies of the tasks of the coding workflow, a run again that makes nothing twice, and a run after a
# stop with a changed plan. links: the missing links, and all links after the user adds them. A full scratch copy of the
# scripts and a scratch work. A wrapper script loads the barrier (TestBarrier.ps1) and replaces the edi CLI (it records
# its arguments and the IDs that it gives, and keeps the description and the notes in files of the root), the read of
# the context of GetContext (context.json of the root), and the pull request on GitHub. Besides the scripts that it
# copies, the test reads and writes only its root.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'DesignJob'
$null = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
$work = Join-Path $root 'work'
$null = New-Item -ItemType Directory -Force $work
$pr = 'https://github.com/WiseTechGlobal/DevTools.Content/pull/999'
$cnk = 'aaaaaaaa-0000-0000-0000-0000000000c1'
$state = [ordered]@{
	schemaVersion = 2; kind = 'design'; job = 'WI01234567'; pullRequest = $pr; phase = 'chunk'; round = 1
	workflows = @([ordered]@{ key = 'dddddddd-0000-0000-0000-000000000001'; title = 'Design' })
	tasks = @([ordered]@{ key = 'aaaaaaaa-0000-0000-0000-0000000000d1'; type = 'DDB'; title = 'Detailed Design'; round = 1 })
	design = [ordered]@{ pullRequest = $pr }
}
[IO.File]::WriteAllText((Join-Path $work 'impl.json'), (ConvertTo-Json $state -Depth 6))
# The workflows of the job: the design with the CNK task, the coding workflow, a workflow without tasks of the title of
# a chunk of a later plan, and the review after the coding workflow.
$context = [ordered]@{ workflows = [ordered]@{
	items = @(
		[ordered]@{ key = 'dddddddd-0000-0000-0000-000000000001'; title = 'Design'; status = 'OPN'; tasks = @(
			[ordered]@{ key = 'aaaaaaaa-0000-0000-0000-0000000000d1'; type = 'DDB'; description = 'Detailed Design'; status = 'WRK'; sequence = 100 }
			[ordered]@{ key = $cnk; type = 'CNK'; description = 'Chunk'; status = 'ASN'; sequence = 120 }) }
		[ordered]@{ key = 'cccccccc-0000-0000-0000-000000000001'; title = 'Coding'; status = 'OPN'; tasks = @(
			[ordered]@{ key = 't1'; type = 'TLT'; description = 'Create Test List'; status = 'ASN'; sequence = 200; lowEstimateMinutes = 60; estimateFactor = 2; capability = 'DDV'; assignee = 'AEM' }
			[ordered]@{ key = 't2'; type = 'CBL'; description = 'Review Test List'; status = 'CAN'; sequence = 210 }
			[ordered]@{ key = 't3'; type = 'CDF'; description = 'Coding of Functionality'; status = 'ASN'; sequence = 220; lowEstimateMinutes = 120; estimateFactor = 3; capability = 'DDV' }
			[ordered]@{ key = 't4'; type = 'CBC'; description = 'Code Review of Functionality (with CB)'; status = 'ASN'; sequence = 300; lowEstimateMinutes = 30; estimateFactor = 2; capability = 'DDR' }
			[ordered]@{ key = 't5'; type = 'CDF'; description = 'Instructions for testing'; status = 'ASN'; sequence = 300; lowEstimateMinutes = 15; estimateFactor = 2 }
			[ordered]@{ key = 't6'; type = 'CDF'; description = 'Coding of Functionality'; status = 'ASN'; sequence = 305; lowEstimateMinutes = 120; estimateFactor = 3 }
			[ordered]@{ key = 't7'; type = 'QUE'; description = 'Question'; status = 'ASN'; sequence = 299 }) }
		[ordered]@{ key = 'eeeeeeee-0000-0000-0000-000000000001'; title = 'Extra chunk'; status = 'OPN'; tasks = @() }
		[ordered]@{ key = 'rrrrrrrr-0000-0000-0000-000000000001'; title = 'Review and Check-in'; status = 'BLK'; tasks = @() }
	)
	links = @(
		[ordered]@{ from = 'dddddddd-0000-0000-0000-000000000001'; to = 'cccccccc-0000-0000-0000-000000000001'; type = $null }
		[ordered]@{ from = 'cccccccc-0000-0000-0000-000000000001'; to = 'rrrrrrrr-0000-0000-0000-000000000001'; type = $null }
	) } }
[IO.File]::WriteAllText((Join-Path $root 'context.json'), (ConvertTo-Json $context -Depth 8))
$plan = Join-Path $work 'Chunks.json'
@{ chunks = @(
	@{ name = 'Shared combinability check'; objective = 'Change the check'; dependsOn = @() }
	@{ name = 'Scheduler coverage'; objective = 'Tests of the scheduler'; dependsOn = @('Shared combinability check') }
	@{ name = 'Completion coverage'; objective = 'Tests of the completion'; dependsOn = @() }
); summary = 'Two test areas can run at the same time.' } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $plan

$wrapper = Join-Path $root 'wrapper.ps1'
$stubs = @'
# Runs DesignJob.ps1 of the copy of the scripts with the barrier and stubs. The edi CLI records its arguments in edi.log
# and the IDs that it gives in created.log, keeps the notes of the tasks in notes.txt, and marks an update of the
# description with the file described. The context of GetContext is context.json, and GitHub gives the title of the pull
# request. All files are in the folder of this script.
$ErrorActionPreference = 'Stop'
$global:testRoot = $PSScriptRoot
function global:Invoke-TestEdi {
	param([string[]]$Arguments, [int]$TimeoutSeconds)
	Add-Content -LiteralPath (Join-Path $global:testRoot 'edi.log') -Value ($Arguments -join ' | ')
	$notesFile = Join-Path $global:testRoot 'notes.txt'
	$created = Join-Path $global:testRoot 'created.log'
	$output = switch -Regex ($Arguments -join ' ') {
		'workitem get' { if (Test-Path -LiteralPath (Join-Path $global:testRoot 'described')) { '{"description":"x https://github.com/WiseTechGlobal/DevTools.Content/pull/999"}' } else { '{"description":"Problem text"}' } }
		'workitem update' { Set-Content -LiteralPath (Join-Path $global:testRoot 'described') -Value 'x'; 'Updated work item.' }
		'task notes read' { if (Test-Path -LiteralPath $notesFile) { Get-Content -Raw -LiteralPath $notesFile } else { '' } }
		'task notes append' { Add-Content -LiteralPath $notesFile -Value $Arguments[-1]; 'Prepended notes.' }
		'workflow create' { $id = [guid]::NewGuid().ToString(); Add-Content -LiteralPath $created -Value "workflow $id"; "Created workflow $id on WI01234567." }
		'task create' { $id = [guid]::NewGuid().ToString(); Add-Content -LiteralPath $created -Value "task $id"; "Created a new task with ID $($id): x." }
		default { 'unknown' }
	}
	[pscustomobject]@{ Code = 0; Output = "$output".Trim(); Error = '' }
}
# As Invoke-EdiCliChecked: the output, or an error with the message of edi.
function global:Invoke-TestEdiChecked {
	param([string[]]$Arguments, [string]$What)
	$result = Invoke-TestEdi $Arguments
	if ($result.Code) { throw "edi could not $What (exit code $($result.Code)): $($result.Error)" }
	$result.Output
}
function global:Read-TestContext { Get-Content -Raw -LiteralPath (Join-Path $global:testRoot 'context.json') | ConvertFrom-Json -AsHashtable }
function global:Get-TestPullRequestInfo { param([object]$PullRequest) [pscustomobject]@{ Title = 'WI01234567 - Design of the check'; Branch = 'b'; State = 'open' } }
Set-Alias Invoke-EdiCli Invoke-TestEdi -Scope Global
Set-Alias Invoke-EdiCliChecked Invoke-TestEdiChecked -Scope Global
Set-Alias Read-JobContext Read-TestContext -Scope Global
Set-Alias Get-GitHubPullRequestInfo Get-TestPullRequestInfo -Scope Global
& (Join-Path $PSScriptRoot 'scripts\Common\DesignJob.ps1') @args
exit $LASTEXITCODE
'@
Set-Content -LiteralPath $wrapper -Value ". '$($testBarrier.Replace("'", "''"))'`n$stubs" -Encoding utf8

$ediLog = Join-Path $root 'edi.log'
# Runs a step through the wrapper. Returns Code, Text, and Errors.
function Invoke-DesignJob { param([string[]]$Arguments) Invoke-TestScript $wrapper $Arguments }
# The calls of the edi CLI whose arguments match the pattern.
function Get-EdiLines { param([string]$Pattern) @(Get-Content -LiteralPath $ediLog -ErrorAction SilentlyContinue | Where-Object { $_ -match $Pattern }) }
function Get-CreatedIds { param([string]$Kind) @(Get-Content -LiteralPath (Join-Path $root 'created.log') -ErrorAction SilentlyContinue | Where-Object { $_ -like "$Kind *" } | ForEach-Object { $_.Substring($Kind.Length + 1) }) }
function Read-Result { [IO.File]::ReadAllText((Join-Path $work 'Chunks.result.json')) | ConvertFrom-Json -AsHashtable }
function Save-Context { param([System.Collections.IDictionary]$Context) [IO.File]::WriteAllText((Join-Path $root 'context.json'), (ConvertTo-Json $Context -Depth 8)) }
$missingLinks = @(
	"  'Scheduler coverage' → 'Review and Check-in'"
	"  'Coding (the chunk Shared combinability check)' → 'Scheduler coverage'"
	"  'Completion coverage' → 'Review and Check-in'"
	"  'Design' → 'Completion coverage'"
)

# ---- publish ----
$case = 'publish'
$r = Invoke-DesignJob @('publish', '-Folder', $work)
Assert-Test "$case`: the link goes into the description and the notes" ($r.Code -eq 0 -and $r.Text.Contains('The description of WI01234567 has the link now.') -and $r.Text.Contains('The notes of the task DDB aaaaaaaa-0000-0000-0000-0000000000d1 have the link now.')) $r.Text
$update = @(Get-EdiLines '^workitem \| update')
Assert-Test "$case`: the link has the title of the pull request" ($update.Count -eq 1 -and $update[0].Contains("<a href=""$pr"">WI01234567 - Design of the check</a>")) ($update -join "`n")
$r = Invoke-DesignJob @('publish', '-Folder', $work)
Assert-Test "$case`: a second publish finds the link in both" ($r.Code -eq 0 -and $r.Text.Contains('The description of WI01234567 has the link already.') -and $r.Text.Contains('The notes of the task DDB aaaaaaaa-0000-0000-0000-0000000000d1 have the link already.')) $r.Text
Assert-Test "$case`: one update and one note in all" ((Get-EdiLines 'workitem \| update').Count -eq 1 -and (Get-EdiLines 'notes \| append').Count -eq 1) (Get-Content -Raw -LiteralPath $ediLog)

# ---- chunk ----
$case = 'chunk'
$r = Invoke-DesignJob @('chunk', '-Folder', $work, '-Plan', $plan, '-WhatIf')
$lines = @($r.Text -split "`n" | Select-Object -First 4)
Assert-Test "$case`: -WhatIf shows the writes and makes none" ($r.Code -eq 0 -and (Get-EdiLines 'create').Count -eq 0 -and -not (Test-Path -LiteralPath (Join-Path $work 'Chunks.result.json'))) $r.Text
Assert-Test "$case`: -WhatIf finds the coding workflow and shows the first new workflow and task" ($lines[0] -eq 'Reading the workflows of WI01234567 (GetContext)...' -and $lines[1] -eq "The coding workflow: 'Coding' (cccccccc-0000-0000-0000-000000000001). It is the workflow of the first chunk." -and $lines[2] -eq "WhatIf: make the workflow 'Scheduler coverage' on WI01234567" -and $lines[3] -eq "WhatIf: make the task TLT 'Create Test List' in 'Scheduler coverage'") ($lines -join "`n")

$r = Invoke-DesignJob @('chunk', '-Folder', $work, '-Plan', $plan)
$workflows = @(Get-CreatedIds 'workflow')
$tasks = @(Get-CreatedIds 'task')
Assert-Test "$case`: 2 new workflows with 4 tasks each" ($r.Code -eq 0 -and (Get-EdiLines 'workflow \| create').Count -eq 2 -and (Get-EdiLines 'task \| create').Count -eq 8 -and $workflows.Count -eq 2 -and $tasks.Count -eq 8) ($r.Text + "`n" + (Get-Content -Raw -LiteralPath $ediLog))
Assert-Test "$case`: the output names the workflows of the chunks with their tasks" ($r.Text.Contains("The workflow 'Scheduler coverage' ($($workflows[0])) has 4 tasks.") -and $r.Text.Contains("The workflow 'Completion coverage' ($($workflows[1])) has 4 tasks.")) $r.Text
Assert-Test "$case`: the chunking goes into the notes of the CNK task" ($r.Text.Contains("The notes of the CNK task $cnk have the chunking now.")) $r.Text
Assert-Test "$case`: the output tells of the tasks with the same sequence and of the rename" ($r.Text.Contains('Note: the coding workflow has tasks with the same sequence (300: CBC, CDF).') -and $r.Text.Contains("The user renames the workflow 'Coding' to 'Shared combinability check' in ediProd")) $r.Text
Assert-Test "$case`: one link is present, and 4 are missing" ($r.Text.Contains("Present: 'Design' → 'Coding (the chunk Shared combinability check)'.") -and $r.Text.Contains('Missing prerequisite links: 4.') -and @($missingLinks | Where-Object { -not $r.Text.Contains($_) }).Count -eq 0) $r.Text
# The copies of the tasks of the coding workflow in the second chunk: without the cancelled task, the question, and the
# second CDF of the same description, each after the one before.
$copies = @(Get-EdiLines 'task \| create' | Select-Object -First 4)
$expected = @(
	"task | create | --workflow | $($workflows[0]) | --type | TLT | --description | Create Test List | --estimate | 60 | --estimate-factor | 2 | --capability | DDV | --staff | AEM"
	"task | create | --workflow | $($workflows[0]) | --type | CDF | --description | Coding of Functionality | --estimate | 120 | --estimate-factor | 3 | --capability | DDV | --after | $($tasks[0])"
	"task | create | --workflow | $($workflows[0]) | --type | CBC | --description | Code Review of Functionality (with CB) | --estimate | 30 | --estimate-factor | 2 | --capability | DDR | --after | $($tasks[1])"
	"task | create | --workflow | $($workflows[0]) | --type | CDF | --description | Instructions for testing | --estimate | 15 | --estimate-factor | 2 | --after | $($tasks[2])"
)
Assert-Test "$case`: the copies of the tasks in the second chunk" (($copies -join "`n") -ceq ($expected -join "`n")) "$($copies -join "`n")`n--- expected:`n$($expected -join "`n")"

$r = Invoke-DesignJob @('chunk', '-Folder', $work, '-Plan', $plan)
Assert-Test "$case`: a run again finds the workflows and the note of the earlier run" ($r.Code -eq 0 -and $r.Text.Contains("The workflow 'Scheduler coverage' was made by an earlier run ($($workflows[0])).") -and $r.Text.Contains("The workflow 'Completion coverage' was made by an earlier run ($($workflows[1])).") -and $r.Text.Contains("The notes of the CNK task $cnk have this chunking already.") -and $r.Text.Contains('Missing prerequisite links: 4.')) $r.Text
Assert-Test "$case`: a run again makes nothing twice" ((Get-EdiLines 'workflow \| create').Count -eq 2 -and (Get-EdiLines 'task \| create').Count -eq 8 -and (Get-EdiLines "notes \| append \| $cnk").Count -eq 1) (Get-Content -Raw -LiteralPath $ediLog)

# ---- links ----
$case = 'links'
$r = Invoke-DesignJob @('links', '-Folder', $work)
# The order of the links follows the IDs of the new workflows, which the stub makes at random.
Assert-Test "$case`: exit 2 with the 4 missing links at the end" ($r.Code -eq 2 -and (@($r.Text -split "`n" | Select-Object -Last 4 | Sort-Object) -join "`n") -ceq (@($missingLinks | Sort-Object) -join "`n")) $r.Text
# The user adds the links.
$result = Read-Result
$ctx = Get-Content -Raw -LiteralPath (Join-Path $root 'context.json') | ConvertFrom-Json -AsHashtable
$ctx.workflows.links = @($ctx.workflows.links) + @($result.links | ForEach-Object { [ordered]@{ from = $_.from; to = $_.to; type = $null } })
Save-Context $ctx
$r = Invoke-DesignJob @('links', '-Folder', $work)
Assert-Test "$case`: exit 0 when all links are present" ($r.Code -eq 0 -and $r.Text.Contains('All prerequisite links of the chunks are present.')) $r.Text
$r = Invoke-DesignJob @('chunk', '-Folder', $work, '-Plan', $plan)
Assert-Test "$case`: a chunk run after the user added the links finds them all" ($r.Code -eq 0 -and $r.Text.Contains('All prerequisite links of the chunks are present.') -and -not $r.Text.Contains('Missing')) $r.Text

# ---- chunk after a stop, with a changed plan ----
$case = 'chunk after a stop'
# The run stopped: the workflow of a chunk lost its third task in the result, and ediProd has it. The plan gets a chunk
# whose workflow ediProd has without tasks.
$result = Read-Result
$completion = @($result.chunks | Where-Object { $_.name -eq 'Completion coverage' })[0]
$completion.complete = $false
$completion.tasks = @(@($completion.tasks)[0..1])
[IO.File]::WriteAllText((Join-Path $work 'Chunks.result.json'), (ConvertTo-Json $result -Depth 8))
$ctx = Get-Content -Raw -LiteralPath (Join-Path $root 'context.json') | ConvertFrom-Json -AsHashtable
$ctx.workflows.items = @($ctx.workflows.items) + [ordered]@{ key = $completion.workflow; title = 'Completion coverage'; status = 'OPN'; tasks = @(
	[ordered]@{ key = 'k1'; type = 'TLT'; description = 'Create Test List'; status = 'ASN'; sequence = 10 }
	[ordered]@{ key = 'k2'; type = 'CDF'; description = 'Coding of Functionality'; status = 'ASN'; sequence = 20 }
	[ordered]@{ key = 'k3-lost'; type = 'CBC'; description = 'Code Review of Functionality (with CB)'; status = 'ASN'; sequence = 30 }) }
Save-Context $ctx
$changed = Get-Content -Raw -LiteralPath $plan | ConvertFrom-Json -AsHashtable
$changed.chunks = @($changed.chunks) + @{ name = 'Extra chunk'; objective = 'More'; dependsOn = @() }
$changed | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $plan
Clear-Content -LiteralPath $ediLog
$r = Invoke-DesignJob @('chunk', '-Folder', $work, '-Plan', $plan)
Assert-Test "$case`: the workflow of the stop gets the rest of its tasks" ($r.Code -eq 0 -and $r.Text.Contains("The workflow 'Completion coverage' was made by an earlier run ($($completion.workflow)): it gets the rest of its tasks.") -and $r.Text.Contains("The workflow 'Completion coverage' ($($completion.workflow)) has 4 tasks.")) $r.Text
Assert-Test "$case`: the workflow without tasks gets them" ($r.Text.Contains("The workflow 'Extra chunk' exists without tasks (eeeeeeee-0000-0000-0000-000000000001): it gets the tasks.") -and $r.Text.Contains("The workflow 'Extra chunk' (eeeeeeee-0000-0000-0000-000000000001) has 4 tasks.")) $r.Text
Assert-Test "$case`: the changed plan gets a new note, and the new chunk its links" ($r.Text.Contains("The notes of the CNK task $cnk have the chunking now.") -and $r.Text.Contains("  'Design' → 'Extra chunk'") -and $r.Text.Contains("  'Extra chunk' → 'Review and Check-in'")) $r.Text
Assert-Test "$case`: no workflow, 5 tasks, and one note" ((Get-EdiLines 'workflow \| create').Count -eq 0 -and (Get-EdiLines 'task \| create').Count -eq 5 -and (Get-EdiLines 'notes \| append').Count -eq 1) (Get-Content -Raw -LiteralPath $ediLog)
$next = @(Get-EdiLines ([regex]::Escape($completion.workflow)))
Assert-Test "$case`: the task after the lost one comes after it, not twice" ($next.Count -eq 1 -and ($next[0] -replace '.*--type \| (\w+).*--after \| (\S+).*', '$1 after $2') -eq 'CDF after k3-lost') ($next -join "`n")
$note = '<p><strong>Chunking</strong> of the Detailed Build Design <a href="https://github.com/WiseTechGlobal/DevTools.Content/pull/999">https://github.com/WiseTechGlobal/DevTools.Content/pull/999</a>. Two test areas can run at the same time.</p><ul><li><strong>Shared combinability check</strong>: Change the check. Starts after the design.</li><li><strong>Scheduler coverage</strong>: Tests of the scheduler. Starts after: Shared combinability check.</li><li><strong>Completion coverage</strong>: Tests of the completion. Starts after the design.</li><li><strong>Extra chunk</strong>: More. Starts after the design.</li></ul><p>Order: Shared combinability check, Completion coverage, Extra chunk (at the same time) → Scheduler coverage.</p>'
$written = Get-Content -LiteralPath (Join-Path $root 'notes.txt') | Select-Object -Last 1
Assert-Test "$case`: the note of the CNK task has all chunks and their order" ($written -ceq $note) $written

Complete-Test
