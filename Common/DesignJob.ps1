# The writes of a design work of Impl to ediProd. Claude calls these steps when the steps of ImplStep.ps1 tell it:
#   publish  After the pull request of the Detailed Build Design (DBD): its link goes into the description of the work
#            item and into the notes of the design task (DDB or DES) of the work, each once.
#   chunk    Makes the workflows of the implementation chunks of the DBD from a plan file. The first chunk is the coding
#            workflow of the job, which stays. Each other chunk gets a new workflow with a copy of the tasks of the
#            coding workflow: each task once, without the cancelled, design, chunk, and question tasks, and without the
#            copies of an iteration. The decision goes into the notes of the open CNK task. The step
#            lists the prerequisite links of the new workflows: PAVE has no API for them yet (WI01109810), so the user
#            adds them in ediProd.
#   links    Reads the links of the workflows again and tells which links of the chunks are missing.
#
#   DesignJob <step> -Folder <folder of the work> [-PullRequest <url>] [-Plan <file>] [-WhatIf] [-NoLogin]
#
# The plan file of chunk (JSON). The names are the titles of the workflows, 100 characters at most:
#   { "summary": "Why the work has these chunks, in one to three sentences.",
#     "template": "<the key of the coding workflow, optional>",
#     "chunks": [ { "name": "...", "objective": "...", "dependsOn": ["<the name of another chunk>"] } ] }
# A chunk without dependsOn starts after the prerequisites of the coding workflow, such as the design workflow. The
# workflows that wait for the coding workflow, such as a review and check-in workflow, wait for each chunk that no other
# chunk waits for.
#
# The step writes Chunks.result.json into the folder of the work after each write: the coding workflow and the workflows
# before and after it at the first run, the workflows of the chunks, the tasks that it made, the links, and the hash of
# the note. A step that runs again makes nothing twice. It continues a workflow that it made, also one without tasks
# after a stop, by the tasks that ediProd has. A workflow of another title, a note with the same hash, and a
# description with the link stay. -WhatIf shows the writes and makes none.
# Exit codes: 0 done, 1 a problem (standard error), 2 (links) some links are missing.
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0)]
	[string]$Step,
	[string]$Folder,
	[string]$PullRequest,
	[string]$Plan,
	[switch]$WhatIf,
	[switch]$NoLogin
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
$PSNativeCommandUseErrorActionPreference = $false
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
. (Join-Path $PSScriptRoot 'common.ps1')

trap {
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 130 }
	[Console]::Error.WriteLine("DesignJob: $($_.Exception.Message)")
	exit 1
}

$utf8 = [Text.UTF8Encoding]::new($false)
$designTaskTypes = @('DDB', 'DES')
$codingTaskTypes = @('CDF', 'COD', 'CDU')
# The tasks that a chunk does not get: the design, the chunking, and the questions of a review.
$skippedTaskTypes = @('DDB', 'DES', 'CNK', 'QUE')

if ($Step -notin 'publish', 'chunk', 'links') { throw 'Give a step: publish, chunk, or links.' }
if (-not $Folder) { throw 'Give -Folder: the folder of the work.' }
$Folder = [IO.Path]::GetFullPath($Folder)
$stateFile = Join-Path $Folder 'impl.json'
if (-not (Test-Path -LiteralPath $stateFile -PathType Leaf)) { throw "$Folder is not the folder of a work of Impl: it has no impl.json." }
$state = [IO.File]::ReadAllText($stateFile) | ConvertFrom-Json -AsHashtable -DateKind String
$job = [string]$state.job
if ($job -notmatch '^(?:WI|CS|PRJ)\d{5,}$') { throw 'The work has no ediProd job.' }
$resultFile = Join-Path $Folder 'Chunks.result.json'

# ---- ediProd ----

function Write-Line {
	param([string]$Text)
	[Console]::Out.WriteLine($Text)
}

# Runs the edi CLI, and throws with its message when it fails. A run of -WhatIf changes nothing: it shows the write.
function Invoke-EdiWrite {
	param([string[]]$Arguments, [string]$What)
	if ($WhatIf) {
		Write-Line "WhatIf: $What"
		return ''
	}
	$result = Invoke-EdiCli $Arguments
	if ($result.Code) {
		$message = Get-FirstLine $(if ($result.Error) { $result.Error } else { $result.Output })
		throw "edi could not $What (exit code $($result.Code))$(if ($message) { ": $message" } else { '.' })"
	}
	$result.Output
}

function Invoke-EdiRead {
	param([string[]]$Arguments, [string]$What)
	$result = Invoke-EdiCli $Arguments
	if ($result.Code) {
		$message = Get-FirstLine $(if ($result.Error) { $result.Error } else { $result.Output })
		throw "edi could not read $What (exit code $($result.Code))$(if ($message) { ": $message" } else { '.' })"
	}
	$result.Output
}

function Read-TaskNotesText {
	param([string]$TaskId)
	Invoke-EdiRead @('task', 'notes', 'read', $TaskId) "the notes of the task $TaskId"
}

# The context of the job from GetContext: the workflows with their tasks, and the links. GetContext runs again, so that
# the workflows and the links are new.
function Read-JobContext {
	$arguments = @('-NoProfile', '-NonInteractive', '-File', (Join-Path (Split-Path $PSScriptRoot) 'GetContext.ps1'), $job) + @(if ($NoLogin) { '-NoLogin' })
	$output = @(& (Get-Process -Id $PID).Path @arguments 2>$null)
	$code = $LASTEXITCODE
	$folder = @($output | ForEach-Object { "$_".Trim() } | Where-Object { $_ }) | Select-Object -Last 1
	$file = if ($folder) { Join-Path $folder 'context.json' }
	if ($code -notin 0, 2 -or -not $file -or -not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "GetContext $job did not save the context (exit code $code)." }
	[IO.File]::ReadAllText($file) | ConvertFrom-Json -AsHashtable -DateKind String
}

function ConvertTo-HtmlText {
	param([string]$Text)
	[Net.WebUtility]::HtmlEncode([string]$Text)
}

function Get-PullRequestUrl {
	$url = if ($PullRequest) { $PullRequest } else { [string]$state.design.pullRequest }
	if (-not $url) { $url = [string]$state.pullRequest }
	$link = ConvertTo-GitHubPullRequest $url
	if (-not $link) { throw "Give -PullRequest: the link of the pull request of the DBD, such as https://github.com/WiseTechGlobal/DevTools.Content/pull/760." }
	$link.Url
}

# ---- publish ----

function Invoke-Publish {
	$url = Get-PullRequestUrl
	$title = try { (Get-GitHubPullRequestInfo (ConvertTo-GitHubPullRequest $url)).Title } catch { $null }
	if (-not $title) { $title = $url }
	$label = "<a href=""$(ConvertTo-HtmlText $url)"">$(ConvertTo-HtmlText $title)</a>"

	# The description of the work item: an incident or a project has no description of this kind.
	if ($job -like 'WI*') {
		$data = Invoke-EdiRead @('--format', 'json', '--fields', 'description', 'workitem', 'get', $job) "the work item $job"
		$description = try { [string]($data | ConvertFrom-Json).description } catch { '' }
		if ($description.Contains($url)) {
			Write-Line "The description of $job has the link already."
		} else {
			$null = Invoke-EdiWrite @('workitem', 'update', $job, '--description', "<p><strong>Detailed Build Design:</strong> $label</p>") "add the link of the pull request to the description of $job"
			if (-not $WhatIf) { Write-Line "The description of $job has the link now." }
		}
	} else {
		Write-Line "$job is not a work item: Impl adds the link only to the notes of the task."
	}

	# The notes of the design task of the work: the last DDB or DES task of its tasks.
	$task = @($state.tasks | Where-Object { $_ -and $_.type -in $designTaskTypes }) | Select-Object -Last 1
	if (-not $task) {
		Write-Line 'The work has no design task (DDB or DES): no note.'
		return
	}
	$notes = Read-TaskNotesText $task.key
	if ($notes.Contains($url)) {
		Write-Line "The notes of the task $($task.type) $($task.key) have the link already."
	} else {
		$null = Invoke-EdiWrite @('task', 'notes', 'append', $task.key, '--content', "<p>$label</p>") "add the link of the pull request to the notes of the task $($task.key)"
		if (-not $WhatIf) { Write-Line "The notes of the task $($task.type) $($task.key) have the link now." }
	}
}

# ---- chunk ----

# The chunks of the plan in the order of their dependencies, with Level: 0 for a chunk without dependsOn, else one more
# than the highest level of its dependencies. The chunks of one level can run at the same time.
function Read-ChunkPlan {
	param([string]$Path)
	if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw 'Give -Plan: the plan file of the chunks (see the head of DesignJob.ps1).' }
	$data = try { [IO.File]::ReadAllText((Resolve-Path -LiteralPath $Path).ProviderPath) | ConvertFrom-Json -AsHashtable } catch { throw "The plan $Path is not valid JSON: $($_.Exception.Message)" }
	$chunks = @($data.chunks | Where-Object { $_ })
	if (-not $chunks.Count) { throw 'The plan has no chunk: give one chunk or more.' }
	$names = @{}
	foreach ($chunk in $chunks) {
		$name = ([string]$chunk.name).Trim()
		if (-not $name) { throw 'Each chunk needs a name: the title of its workflow.' }
		if ($name.Length -gt 100) { throw "The name of the chunk '$name' has more than 100 characters." }
		if ($names.ContainsKey($name.ToLowerInvariant())) { throw "The plan has the chunk '$name' twice." }
		$chunk.name = $name
		$chunk.objective = ([string]$chunk.objective).Trim()
		$chunk.dependsOn = @($chunk.dependsOn | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
		$names[$name.ToLowerInvariant()] = $chunk
	}
	foreach ($chunk in $chunks) {
		foreach ($dependency in $chunk.dependsOn) {
			if (-not $names.ContainsKey($dependency.ToLowerInvariant())) { throw "The chunk '$($chunk.name)' depends on '$dependency', which is not a chunk of the plan." }
			if ($dependency -ieq $chunk.name) { throw "The chunk '$($chunk.name)' depends on itself." }
		}
	}
	# The levels; a loop of dependencies has no level.
	$levels = @{}
	for ($pass = 0; $levels.Count -lt $chunks.Count; $pass++) {
		if ($pass -gt $chunks.Count) { throw 'The dependencies of the chunks make a loop.' }
		foreach ($chunk in $chunks) {
			$key = $chunk.name.ToLowerInvariant()
			if ($levels.ContainsKey($key)) { continue }
			$known = @($chunk.dependsOn | Where-Object { $levels.ContainsKey($_.ToLowerInvariant()) })
			if ($known.Count -eq $chunk.dependsOn.Count) {
				$levels[$key] = if ($known.Count) { 1 + [int](@($known | ForEach-Object { $levels[$_.ToLowerInvariant()] }) | Measure-Object -Maximum).Maximum } else { 0 }
			}
		}
	}
	foreach ($chunk in $chunks) { $chunk.level = $levels[$chunk.name.ToLowerInvariant()] }
	[pscustomobject]@{ Summary = ([string]$data.summary).Trim(); Template = ([string]$data.template).Trim().ToLowerInvariant(); Chunks = $chunks }
}

# The ID in the message of edi, such as "Created workflow <id> on <job>." or "Created a new task with ID <id>: ...".
function Get-CreatedId {
	param([string]$Text, [string]$What)
	$match = [regex]::Match($Text, $paveGuidPattern)
	if (-not $match.Success) { throw "edi did not give the ID of the new $What`: $Text" }
	$match.Value.ToLowerInvariant()
}

function Invoke-Chunk {
	$plan = Read-ChunkPlan $Plan
	# A CNK task can come without the design work of Impl: then the note names no pull request.
	$url = try { Get-PullRequestUrl } catch { $null }
	Write-Line "Reading the workflows of $job (GetContext)..."
	$context = Read-JobContext
	# Without all workflows and their links, the step would make wrong workflows or a wrong list of links.
	$problems = @(@($context.workflows.job.errors) + @($context.workflows.items | Where-Object { $_ } | ForEach-Object { $_.errors }) | Where-Object { $_ })
	if ($problems.Count) { throw "GetContext could not read all workflows of $job or their links: $($problems -join ' ')" }
	$items = @($context.workflows.items | Where-Object { $_ })
	$own = @($state.workflows | Where-Object { $_ } | ForEach-Object { ([string]$_.key).ToLowerInvariant() })
	$earlier = if (Test-Path -LiteralPath $resultFile -PathType Leaf) { try { [IO.File]::ReadAllText($resultFile) | ConvertFrom-Json -AsHashtable } catch { $null } }
	# The workflows that an earlier run made for chunks: none of them is the coding workflow.
	$chunkKeys = @($earlier.chunks | Where-Object { $_ -and $_.created -and $_.workflow } | ForEach-Object { [string]$_.workflow })

	# The coding workflow: of the plan, of an earlier run, or the first open workflow of the job with a coding task, other
	# than the design and the chunks.
	$template = if ($plan.Template) {
		@($items | Where-Object { $_.key -eq $plan.Template })[0]
	} elseif ($earlier.template.key) {
		@($items | Where-Object { $_.key -eq $earlier.template.key })[0]
	} else {
		@($items | Where-Object { $_.key -notin $own -and $_.key -notin $chunkKeys -and $_.status -notin 'CLS', 'CAN', 'COP' -and @($_.tasks | Where-Object { $_.type -in $codingTaskTypes }).Count })[0]
	}
	if (-not $template) { throw "$job has no open workflow with a coding task ($($codingTaskTypes -join ', ')) other than the design. Give its key as template in the plan." }
	Write-Line "The coding workflow: '$($template.title)' ($($template.key)). It is the workflow of the first chunk."

	$keys = @($items | ForEach-Object { $_.key })
	$links = @($context.workflows.links | Where-Object { $_ -and $_.from -in $keys -and $_.to -in $keys })
	# The workflows before and after the coding workflow, as at the first run: later, the links of the chunks are there too.
	if ($earlier -and $earlier.template.key -eq $template.key -and $earlier.Contains('before') -and $earlier.Contains('after')) {
		$before = @($earlier.before | Where-Object { $_ })
		$after = @($earlier.after | Where-Object { $_ })
	} else {
		$before = @($links | Where-Object { $_.to -eq $template.key -and $_.from -notin $chunkKeys } | ForEach-Object { $_.from } | Select-Object -Unique)
		$after = @($links | Where-Object { $_.from -eq $template.key -and $_.to -notin $chunkKeys } | ForEach-Object { $_.to } | Select-Object -Unique)
	}
	$titles = @{}
	foreach ($item in $items) { $titles[$item.key] = [string]$item.title }

	# The tasks of a new chunk: the tasks of the coding workflow in their order, each once. Not the cancelled ones, the
	# design and question tasks, and the copies that an iteration made.
	$position = 0
	$seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
	$ordered = [System.Collections.Generic.List[object]]::new()
	foreach ($task in @($template.tasks | Where-Object { $_ })) {
		$position++
		if ($task.status -eq 'CAN' -or $task.type -in $skippedTaskTypes) { continue }
		$ordered.Add([pscustomobject]@{ Task = $task; Position = $position; Sequence = [int]($task.sequence ?? 0) })
	}
	$copies = @($ordered | Sort-Object Sequence, Position | Where-Object { $seen.Add("$($_.Task.type)|$(([string]$_.Task.description).Trim())") } | ForEach-Object Task)
	$groups = @($ordered | Where-Object { $_.Task -in $copies } | Group-Object Sequence | Where-Object Count -GT 1)

	$result = [ordered]@{ job = $job; pullRequest = $url; template = [ordered]@{ key = $template.key; title = $template.title }; before = $before; after = $after; chunks = @(); links = @(); note = $earlier.note }
	$workflowOf = @{}
	$first = $true
	foreach ($chunk in @($plan.Chunks)) {
		$entry = [ordered]@{ name = $chunk.name; objective = $chunk.objective; dependsOn = @($chunk.dependsOn); level = $chunk.level; workflow = $null; created = $false; complete = $true; tasks = @() }
		$result.chunks = @(@($result.chunks) + $entry)
		if ($first) {
			$entry.workflow = $template.key
			$first = $false
		} else {
			$made = @($earlier.chunks | Where-Object { $_ -and $_.name -ieq $chunk.name -and $_.workflow })[0]
			$existing = @($items | Where-Object { ([string]$_.title).Trim() -ieq $chunk.name })[0]
			if ($made) {
				# An earlier run made the workflow: the tasks that it did not make come now.
				$entry.workflow = $made.workflow
				$entry.created = [bool]$made.created
				$entry.complete = [bool]$made.complete
				$entry.tasks = @($made.tasks | Where-Object { $_ })
				Write-Line "The workflow '$($chunk.name)' was made by an earlier run ($($made.workflow))$(if (-not $entry.complete) { ': it gets the rest of its tasks' })."
			} elseif ($existing -and -not @($existing.tasks | Where-Object { $_ -and $_.status -ne 'CAN' }).Count) {
				# A workflow with the title and without tasks: a run that stopped right after it made the workflow.
				$entry.workflow = $existing.key
				$entry.created = $true
				$entry.complete = $false
				Write-Line "The workflow '$($chunk.name)' exists without tasks ($($existing.key)): it gets the tasks."
			} elseif ($existing) {
				$entry.workflow = $existing.key
				Write-Line "The workflow '$($chunk.name)' exists already ($($existing.key)): no new workflow and no tasks."
			} else {
				$output = Invoke-EdiWrite @('workflow', 'create', $job, '--description', $chunk.name) "make the workflow '$($chunk.name)' on $job"
				$entry.workflow = if ($WhatIf) { "new: $($chunk.name)" } else { Get-CreatedId $output 'workflow' }
				$entry.created = $true
				$entry.complete = $false
				Save-ChunkResult $result
			}
			if (-not $entry.complete) {
				# The tasks in ediProd count: a run that stopped right after a create made a task that the result does not have.
				$present = @($items | Where-Object { $_.key -eq $entry.workflow } | ForEach-Object { $_.tasks } | Where-Object { $_ -and $_.status -ne 'CAN' } | Sort-Object { [int]($_.sequence ?? 0) })
				$done = [Math]::Max(@($entry.tasks).Count, $present.Count)
				$previous = if ($present.Count -ge @($entry.tasks).Count -and $present.Count) { [string]$present[-1].key } else { [string]@($entry.tasks)[-1].key }
				foreach ($task in @($copies | Select-Object -Skip $done)) {
					$description = [string]$task.description
					$arguments = @('task', 'create', '--workflow', $entry.workflow, '--type', [string]$task.type, '--description', $description.Substring(0, [Math]::Min(50, $description.Length)))
					if ($task.lowEstimateMinutes) { $arguments += '--estimate', "$([int]$task.lowEstimateMinutes)" }
					if ($task.estimateFactor) { $arguments += '--estimate-factor', ([double]$task.estimateFactor).ToString([cultureinfo]::InvariantCulture) }
					if ($task.capability) { $arguments += '--capability', [string]$task.capability }
					if ($task.assignee) { $arguments += '--staff', [string]$task.assignee }
					if ($previous) { $arguments += '--after', $previous }
					$output = Invoke-EdiWrite $arguments "make the task $($task.type) '$description' in '$($chunk.name)'"
					if ($WhatIf) { continue }
					$previous = Get-CreatedId $output 'task'
					$entry.tasks = @(@($entry.tasks) + [ordered]@{ key = $previous; type = $task.type; description = $description })
					Save-ChunkResult $result
				}
				$entry.complete = $true
				if (-not $WhatIf) { Write-Line "The workflow '$($chunk.name)' ($($entry.workflow)) has $([Math]::Max($done, 0) + @($copies | Select-Object -Skip $done).Count) tasks." }
			}
		}
		# The coding workflow keeps its title until the user renames it.
		$titles[$entry.workflow] = if ($entry.workflow -eq $template.key -and ([string]$template.title).Trim() -ine $chunk.name) { "$($template.title) (the chunk $($chunk.name))" } else { $chunk.name }
		$workflowOf[$chunk.name.ToLowerInvariant()] = $entry.workflow
	}
	Save-ChunkResult $result

	# The links: a chunk without dependencies waits for the prerequisites of the coding workflow, else for its
	# dependencies; a chunk that no other chunk waits for is a prerequisite of the workflows after the coding workflow.
	$needed = [System.Collections.Generic.List[object]]::new()
	foreach ($entry in @($result.chunks)) {
		$froms = if (@($entry.dependsOn).Count) { @($entry.dependsOn | ForEach-Object { $workflowOf[$_.ToLowerInvariant()] }) } else { $before }
		foreach ($from in $froms) { $needed.Add([ordered]@{ from = $from; to = $entry.workflow }) }
		$waited = @($result.chunks | Where-Object { @($_.dependsOn | Where-Object { $_ -ieq $entry.name }).Count }).Count
		if (-not $waited) { foreach ($to in $after) { $needed.Add([ordered]@{ from = $entry.workflow; to = $to }) } }
	}
	# All links of the context: a new workflow of a chunk can be missing from the workflows that GetContext read.
	$present = @{}
	foreach ($link in @($context.workflows.links | Where-Object { $_ })) { $present["$($link.from)>$($link.to)"] = $true }
	$result.links = @($needed | Group-Object { "$($_.from)>$($_.to)" } | ForEach-Object {
		$link = $_.Group[0]
		[ordered]@{ from = $link.from; fromTitle = $titles[$link.from]; to = $link.to; toTitle = $titles[$link.to]; present = [bool]$present["$($link.from)>$($link.to)"] }
	})

	# The decision in the notes of the open CNK task: of the design workflow, else of the job.
	$cnk = @($items | Where-Object { $_.key -in $own } | ForEach-Object { $_.tasks } | Where-Object { $_ -and $_.type -eq 'CNK' -and $_.status -notin 'CLS', 'CAN' })[0]
	if (-not $cnk) { $cnk = @($items | Where-Object { $_.key -notin @($result.chunks | ForEach-Object { $_.workflow }) } | ForEach-Object { $_.tasks } | Where-Object { $_ -and $_.type -eq 'CNK' -and $_.status -notin 'CLS', 'CAN' })[0] }
	$lines = [System.Collections.Generic.List[string]]::new()
	$design = if ($url) { "the Detailed Build Design <a href=""$(ConvertTo-HtmlText $url)"">$(ConvertTo-HtmlText $url)</a>" } else { 'the Detailed Build Design' }
	$lines.Add("<p><strong>Chunking</strong> of $design.$(if ($plan.Summary) { " $(ConvertTo-HtmlText $plan.Summary)" })</p>")
	if (@($result.chunks).Count -eq 1) {
		$lines.Add("<p>One implementation chunk: the workflow '$(ConvertTo-HtmlText $template.title)'.</p>")
	} else {
		$lines.Add('<ul>')
		foreach ($entry in @($result.chunks)) {
			$start = if (@($entry.dependsOn).Count) { "Starts after: $(ConvertTo-HtmlText (@($entry.dependsOn) -join ', '))." } else { 'Starts after the design.' }
			$objective = ([string]$entry.objective).Trim()
			if ($objective -and $objective -notmatch '[.!?]$') { $objective += '.' }
			$lines.Add("<li><strong>$(ConvertTo-HtmlText $entry.name)</strong>$(if ($objective) { ": $(ConvertTo-HtmlText $objective)" }) $start</li>")
		}
		$lines.Add('</ul>')
		# A script block: Group-Object does not read the keys of a dictionary by the name of a property.
		$order = @($result.chunks | Group-Object { [int]$_.level } | Sort-Object { [int]$_.Name } | ForEach-Object {
			$names = @($_.Group | ForEach-Object { $_.name })
			if ($names.Count -gt 1) { "$($names -join ', ') (at the same time)" } else { $names[0] }
		})
		$lines.Add("<p>Order: $(ConvertTo-HtmlText ($order -join ' → ')).</p>")
	}
	$note = $lines -join ''
	# The hash of the note tells whether this task has this decision already: a changed plan gets a new note.
	$hash = -join ([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($note))[0..7] | ForEach-Object { $_.ToString('x2') })
	if ($cnk) {
		if ($earlier.note -and $earlier.note.task -eq $cnk.key -and $earlier.note.hash -eq $hash) {
			Write-Line "The notes of the CNK task $($cnk.key) have this chunking already."
		} else {
			$null = Invoke-EdiWrite @('task', 'notes', 'append', $cnk.key, '--content', $note) "write the chunking into the notes of the CNK task $($cnk.key)"
			if (-not $WhatIf) { Write-Line "The notes of the CNK task $($cnk.key) have the chunking now." }
		}
		$result.note = [ordered]@{ task = $cnk.key; hash = $hash; text = $note }
	} else {
		Write-Line "$job has no open CNK task: the chunking is only in $resultFile."
		$result.note = [ordered]@{ task = $null; hash = $hash; text = $note }
	}

	Save-ChunkResult $result
	if ($groups.Count) {
		Write-Line "Note: the coding workflow has tasks with the same sequence ($(@($groups | ForEach-Object { "$($_.Name): $(@($_.Group | ForEach-Object { $_.Task.type }) -join ', ')" }) -join '; ')). edi makes the copies one after the other: the user can move them into one group in ediProd."
	}
	$firstName = @($result.chunks)[0].name
	if (@($result.chunks).Count -gt 1 -and ([string]$template.title).Trim() -ine $firstName) {
		Write-Line "The user renames the workflow '$($template.title)' to '$firstName' in ediProd, the name of its chunk: PAVE has no API for it."
	}
	Write-Links $result.links
}

# Saves the result of the chunks after each write, so that a run that stops makes nothing twice.
function Save-ChunkResult {
	param([System.Collections.IDictionary]$Result)
	if (-not $WhatIf) { [IO.File]::WriteAllText($resultFile, (ConvertTo-Json -InputObject $Result -Depth 8), $utf8) }
}

# Shows the links: the missing ones are the links that the user adds in ediProd.
function Write-Links {
	param([object[]]$Links)
	$missing = @($Links | Where-Object { -not $_.present })
	if (-not @($Links).Count) {
		Write-Line 'The chunks need no prerequisite links.'
		return 0
	}
	foreach ($link in @($Links | Where-Object present)) { Write-Line "Present: '$($link.fromTitle)' → '$($link.toTitle)'." }
	if (-not $missing.Count) {
		Write-Line 'All prerequisite links of the chunks are present.'
		return 0
	}
	Write-Line "Missing prerequisite links: $($missing.Count). PAVE has no API for them yet (WI01109810): the user adds them in ediProd, in the work item $job, Workflow & Tracking > Relationship Navigator > Add Pre-requisites (or on the PAVE board: the context menu Pre-requisite Workflows). For each line, the second workflow gets the first one as its prerequisite:"
	foreach ($link in $missing) { Write-Line "  '$($link.fromTitle)' → '$($link.toTitle)'" }
	2
}

# ---- links ----

function Invoke-Links {
	if (-not (Test-Path -LiteralPath $resultFile -PathType Leaf)) { throw "The work has no $resultFile`: run the step chunk first." }
	$result = [IO.File]::ReadAllText($resultFile) | ConvertFrom-Json -AsHashtable
	Write-Line "Reading the links of $job (GetContext)..."
	$context = Read-JobContext
	$present = @{}
	foreach ($link in @($context.workflows.links | Where-Object { $_ })) { $present["$($link.from)>$($link.to)"] = $true }
	foreach ($link in @($result.links)) { $link.present = [bool]$present["$($link.from)>$($link.to)"] }
	[IO.File]::WriteAllText($resultFile, (ConvertTo-Json -InputObject $result -Depth 8), $utf8)
	Write-Links $result.links
}

switch ($Step) {
	'publish' { Invoke-Publish; exit 0 }
	'chunk' { $null = Invoke-Chunk; exit 0 }
	'links' { exit (Invoke-Links) }
}
