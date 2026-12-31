# The works of Impl. A work is the implementation of one workflow of an ediProd job, in one branch of one repository.
# Its record is impl.json in its folder: Impl\<name> in the folder of the job (Get-JobFolder). Each new task of the
# workflow, such as the coding task of an iteration, starts a new round of the same work. The branch of a work has
# marks in the git configuration of its repository:
#   branch.<branch>.ediprodJob        The number of the job, such as WI01234567.
#   branch.<branch>.ediprodWorkflow   The key of a workflow of the work: one value for each workflow.
# The marks stay with the branch also when the folder of the job goes away, and delete removes them with the other
# settings of the branch (Remove-GitBranchConfig).
#
# Impl -Task finds the work of a task with these functions. Read-WorkTask reads the task, its workflow, its job, and the
# links of the pull requests in the notes of the task and of the test tasks of the workflow. Get-CloneBranches reads the
# local branches of the clones and their marks, and Get-WorkRecords the records of the job. Find-WorkCandidates puts the
# branches that can be the work of the task in order. The user selects the work: the functions only propose it.

# The types of the tasks whose notes give the links of the pull requests that DAT tests: Queue for DAT Test Run.
$workTestTaskTypes = @('SH0', 'SHV')
# The types of the design tasks, which start a design work of Impl: High Level Design (DES), Detailed Design (DDB),
# and Chunk (CNK). A CNK task starts with the phase of the chunks.
$workDesignTaskTypes = @('DDB', 'DES', 'CNK')
# A repository of documents, such as Customs.Specifications or DevTools.Content: a design work proposes these first.
$workDocumentRepositoryPattern = '(?:^|\.)(?:Specifications?|Specs?|Designs?|Content)(?:\.|$)'
# The types of the review tasks (quality containment barriers), such as CBC, CBF, or REV.
$workReviewTaskPattern = '^(?:CB[A-Z0-9]|REV)$'
# The closed test tasks of the workflow whose notes Read-WorkTask reads, the last ones first.
$workTestTaskLimit = 3
# The characters of the notes of a task in a statement, at most.
$workNotesLimit = 8000
# The kinds of the ediProd links of the jobs.
$workJobLinkKinds = @{ WI = 'WorkItem'; CS = 'SupportIncident'; PRJ = 'Project' }
# The days after which the sessions of a work that continues are out of date: new sessions read the files of the work.
# Impl and ResumeAgent use it.
$resumeDays = 3
# The model of the Claude pane of an important implementation, in which Claude writes alone. Impl and ResumeAgent use it.
$importantModel = 'opus'

# ---- Tasks ----

# The key of a task, in lowercase, from its key or its ediProd link, which contains /ProcessTaskForJob/<key>. $null for
# another text.
function ConvertTo-PaveTaskKey {
	param([string]$Value)
	if ("$Value".Trim() -match "^(?:https?://\S*?/ProcessTaskForJob/)?($paveGuidPattern)(?:[/?#]\S*)?$") { $Matches[1].ToLowerInvariant() }
}

# A GUID of an ediProd record in lowercase, or $null: a value goes into a request only as a GUID.
function ConvertTo-WorkGuid {
	param([object]$Value)
	$guid = [guid]::Empty
	if ([guid]::TryParse([string]$Value, [ref]$guid)) { $guid.ToString() }
}

# The text of the notes of a task, without empty lines at the start and at the end, and with one empty line in a row at
# most. $null when the notes have no text.
function Read-WorkTaskNotes {
	param([object]$Session, [string]$TaskId)
	$text = ConvertFrom-PaveNotesHtml (Read-PaveTaskNotes $Session $TaskId -NotFound "ediProd has no task $TaskId." -Command 'Impl')
	$joined = ((@(($text -split '\r?\n') | ForEach-Object { $_.TrimEnd() }) -join "`n") -replace '\n{3,}', "`n`n").Trim()
	if ($joined) { $joined }
}

# The task, its workflow, and its job from ediProd. Returns:
#   Key, Url, Type, Title, Sequence, Status   The task.
#   Workflow                                  Key and Title of the workflow of the task.
#   Job                                       Key (the key of the work item, incident, or project), Number, Title, Link.
#   Notes                                     The text of the notes of the task, or $null.
#   Review                                    The last closed review task of the workflow before the task, with notes:
#                                             Key, Type, Title, Url, Notes. $null when there is none. After an
#                                             iteration, its notes tell what the developer must change.
#   PullRequests                              The pull requests in the notes of the task and of the last closed test
#                                             tasks of the workflow (Get-PullRequestLinks), each once, with Source.
#   Tasks                                     The tasks of the workflow in the order of PAVE: Key, Type, Title, Status,
#                                             Sequence, Position, and HasNotes.
# An ended session throws UnauthorizedAccessException.
function Read-WorkTask {
	param([object]$Session, [string]$TaskId)
	$record = Get-PaveReviewTask $Session $TaskId
	if (-not $record) { throw "ediProd has no task $TaskId." }
	$workflowId = ConvertTo-WorkGuid $record.P9_FH_ProcessHeader
	if (-not $workflowId) { throw "The task $TaskId has no workflow." }
	$jobKey = ConvertTo-WorkGuid $record.P9_ParentID
	$detail = Invoke-Glow $Session 'GET' "/pave/workflows/$workflowId" -What 'the workflow of the task'
	# Invoke-Glow gives the list as one object: the variable lets the pipeline enumerate it.
	$data = Invoke-Glow $Session 'GET' "/pave/workflows/$workflowId/tasks" -What 'the tasks of the workflow'
	$rows = @($data | Where-Object { $_ })
	$paveJob = if ($jobKey) { Get-PaveJob $Session $jobKey }
	$number = ConvertTo-PaveText $paveJob.code
	if ($number -notmatch '^(WI|CS|PRJ)\d{5,}$') { throw "ediProd did not return the job of the task $TaskId." }
	$kind = $workJobLinkKinds[$Matches[1]]
	$sequence = [int]($record.P9_Sequence ?? 0)

	# The tasks of the workflow in the order of PAVE, with their position for the tasks of the same sequence.
	$position = 0
	$tasks = @(foreach ($row in $rows) {
		$key = ConvertTo-WorkGuid $row.taskId
		if (-not $key) { continue }
		$position++
		[pscustomobject]@{
			Key = $key; Type = ConvertTo-PaveText $row.type.code; Title = ConvertTo-PaveText $row.description
			Status = ConvertTo-PaveText $row.taskStatus; Sequence = [int]($row.sequence ?? 0); Position = $position; HasNotes = $row.hasNotes -eq $true
		}
	})
	$own = $tasks | Where-Object Key -EQ $TaskId | Select-Object -First 1
	$notes = if (-not $own -or $own.HasNotes) { Read-WorkTaskNotes $Session $TaskId }

	$reviewTask = @($tasks | Where-Object { $_.Key -ne $TaskId -and $_.Status -eq 'CLS' -and $_.HasNotes -and $_.Type -match $workReviewTaskPattern -and $_.Sequence -le $sequence } |
		Sort-Object Sequence, Position) | Select-Object -Last 1
	$review = if ($reviewTask) {
		[pscustomobject]@{
			Key = $reviewTask.Key; Type = $reviewTask.Type; Title = $reviewTask.Title
			Url = "$paveLinkBase/ProcessTaskForJob/$($reviewTask.Key)?lang=en-gb"; Notes = Read-WorkTaskNotes $Session $reviewTask.Key
		}
	}

	# The pull requests: of the notes of the task, then of the last closed test tasks of the workflow.
	$pullRequests = [ordered]@{}
	$sources = @(@([pscustomobject]@{ Text = $notes; Source = 'the notes of the task' }) + @(
		$tasks | Where-Object { $_.Status -eq 'CLS' -and $_.HasNotes -and $_.Type -in $workTestTaskTypes } | Sort-Object Sequence, Position -Descending |
			Select-Object -First $workTestTaskLimit | ForEach-Object { [pscustomobject]@{ Text = (Read-WorkTaskNotes $Session $_.Key); Source = "the notes of the $($_.Type) task $($_.Sequence)" } }
	))
	foreach ($source in $sources) {
		foreach ($link in @(Get-PullRequestLinks ([string]$source.Text))) {
			if ($pullRequests.Contains($link.url)) { continue }
			$parts = ConvertTo-GitHubPullRequest $link.url
			if ($parts) { $pullRequests[$link.url] = $parts | Add-Member -NotePropertyName Source -NotePropertyValue $source.Source -PassThru }
		}
	}

	[pscustomobject]@{
		Key = $TaskId
		Url = "$paveLinkBase/ProcessTaskForJob/$($TaskId)?lang=en-gb"
		Type = ConvertTo-PaveText $record.P9_Type
		Title = ConvertTo-PaveText $record.P9_Description
		Sequence = $sequence
		Status = ConvertTo-PaveText $record.P9_Status
		Workflow = [pscustomobject]@{ Key = $workflowId; Title = ConvertTo-PaveText $detail.title }
		Job = [pscustomobject]@{ Key = $jobKey; Number = $number; Title = ConvertTo-PaveText $paveJob.title; Link = "$paveLinkBase/$kind/$($jobKey)?lang=en-gb" }
		Notes = $notes
		Review = $review
		PullRequests = @($pullRequests.Values)
		Tasks = @($tasks)
	}
}

# ---- Clones and branches ----

# The local clones of the repositories of the default owner of Configuration\Paths.json: the folders in
# githubBase\<owner> with a .git folder of their own. Returns Name, Path, and Repository (owner/name).
function Get-WorkClones {
	$config = Get-PathsConfig
	$owner = [string]$config.defaultOwner
	$root = Join-Path $config.githubBase $owner
	@(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
		Where-Object { $_.Name -notlike '.*' -and (Test-Path -LiteralPath (Join-Path $_.FullName '.git') -PathType Container) } |
		Sort-Object Name | ForEach-Object { [pscustomobject]@{ Name = $_.Name; Path = $_.FullName; Repository = "$owner/$($_.Name)" } })
}

# The marks of the branches in a git configuration file: a dictionary from the name of a branch to Job and Workflows.
function Read-BranchMarks {
	param([string]$Path)
	$marks = [System.Collections.Generic.Dictionary[string, object]]::new([StringComparer]::Ordinal)
	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return , $marks }
	$branch = $null
	foreach ($line in [IO.File]::ReadAllLines($Path)) {
		if ($line -match '^\s*\[\s*branch\s+"((?:[^"\\]|\\.)*)"\s*\]') {
			$branch = $Matches[1] -replace '\\(.)', '$1'
			continue
		}
		if ($line -match '^\s*\[') { $branch = $null; continue }
		if (-not $branch -or $line -notmatch '^\s*(ediprodjob|ediprodworkflow)\s*=\s*"?([^"#;]*?)"?\s*(?:[#;].*)?$') { continue }
		if (-not $marks.ContainsKey($branch)) { $marks[$branch] = [pscustomobject]@{ Job = $null; Workflows = [System.Collections.Generic.List[string]]::new() } }
		if ($Matches[1] -eq 'ediprodjob') { $marks[$branch].Job = $Matches[2].Trim() } else { $marks[$branch].Workflows.Add($Matches[2].Trim().ToLowerInvariant()) }
	}
	, $marks
}

# The local branches of the clones, with the worktree that has each one (with the name of worktreeBase,
# ConvertTo-WtBasePath) and their marks: Clone, Branch, Worktree, Job, and Workflows. git runs for all clones at once.
function Get-CloneBranches {
	param([object[]]$Clones)
	$git = Find-Program 'git'
	if (-not $git) { throw 'git is not on PATH.' }
	$runs = @(foreach ($clone in $Clones) {
		[pscustomobject]@{ Clone = $clone; Run = Start-Native $git @('-C', $clone.Path, 'for-each-ref', '--format=%(refname)%09%(worktreepath)', 'refs/heads') }
	})
	foreach ($item in $runs) {
		$result = Complete-Native $item.Run -TimeoutSeconds 60
		if ($result.Code) { continue }
		$marks = Read-BranchMarks (Join-Path $item.Clone.Path '.git\config')
		foreach ($line in ([Text.Encoding]::UTF8.GetString($result.Bytes) -split '\r?\n')) {
			if ($line -notmatch '^refs/heads/([^\t]+)\t?(.*)$') { continue }
			$name = $Matches[1]
			$path = $Matches[2].Trim()
			$mark = if ($marks.ContainsKey($name)) { $marks[$name] }
			[pscustomobject]@{
				Clone = $item.Clone; Branch = $name
				Worktree = $(if ($path) { ConvertTo-WtBasePath $path.Replace('/', [IO.Path]::DirectorySeparatorChar) })
				Job = $mark.Job; Workflows = @($mark.Workflows | Where-Object { $_ })
			}
		}
	}
}

# Gives the branch of a work the marks of its job and its workflow. A workflow that the branch has already is not added
# again.
function Set-WorkBranchMark {
	param([string]$Worktree, [string]$Branch, [string]$Job, [string]$Workflow)
	if (-not $Branch -or $Branch -eq 'HEAD') { return }
	$ErrorActionPreference = 'Continue'
	try {
		if ($Job) { git -C $Worktree config "branch.$Branch.ediprodJob" $Job 2>$null }
		if ($Workflow) {
			$known = @(git -C $Worktree config --get-all "branch.$Branch.ediprodWorkflow" 2>$null | ForEach-Object { "$_".Trim().ToLowerInvariant() })
			if ($Workflow.ToLowerInvariant() -notin $known) { git -C $Worktree config --add "branch.$Branch.ediprodWorkflow" $Workflow.ToLowerInvariant() 2>$null }
		}
	} finally {
		$ErrorActionPreference = 'Stop'
	}
}

# The job number in the marks of a branch, or $null.
function Get-WorkBranchJob {
	param([string]$Worktree, [string]$Branch)
	if (-not $Branch -or $Branch -eq 'HEAD') { return $null }
	$ErrorActionPreference = 'Continue'
	$value = "$(git -C $Worktree config --get "branch.$Branch.ediprodJob" 2>$null)".Trim()
	$ErrorActionPreference = 'Stop'
	if ($value -match '^(?:WI|CS|PRJ)\d{5,}$') { $value.ToUpperInvariant() }
}

# The link of the pull request of the branch of the current folder, or of Directory, or $null (gh pr view). Impl and
# ResumeAgent use it.
function Get-BranchPullRequest {
	param([string]$Directory)
	if ($Directory) { Push-Location -LiteralPath $Directory }
	try {
		$ErrorActionPreference = 'Continue'
		$json = gh pr view --json url 2>$null
		$code = $LASTEXITCODE
		$ErrorActionPreference = 'Stop'
	} finally {
		if ($Directory) { Pop-Location }
	}
	if ($code -or -not $json) { return $null }
	try { [string]($json | ConvertFrom-Json).url } catch { $null }
}

# ---- Records ----

# The records of the works of a job: the folders in Impl\ of the folder of the job with impl.json, the last changed
# first. Returns Folder, State (a hashtable), and Changed.
function Get-WorkRecords {
	param([string]$JobFolder)
	if (-not $JobFolder) { return @() }
	@(Get-ChildItem -LiteralPath (Join-Path $JobFolder 'Impl') -Directory -ErrorAction SilentlyContinue | ForEach-Object {
		$file = Join-Path $_.FullName 'impl.json'
		if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { return }
		$state = try { [IO.File]::ReadAllText($file) | ConvertFrom-Json -AsHashtable -DateKind String } catch { $null }
		if ($state) { [pscustomobject]@{ Folder = $_.FullName; State = $state; Changed = (Get-Item -LiteralPath $file).LastWriteTimeUtc } }
	} | Sort-Object Changed -Descending)
}

# The title of a work of a task: the title of the workflow, or the title of the job when the title of the workflow is
# one or two words, such as "Coding".
function Get-WorkTitle {
	param([object]$Task)
	$words = @([regex]::Matches([string]$Task.Workflow.Title, '[\p{L}\p{N}]+')).Count
	if ($Task.Workflow.Title -and ($words -ge 3 -or -not $Task.Job.Title)) { $Task.Workflow.Title } else { $Task.Job.Title }
}

# The name that Impl proposes for the branch of a new work of a task: AEM/<job>-<the words of the title>, with the ASCII
# letters and digits of the title, 50 characters at most after the job. A design work gets DBD- before the words.
function New-WorkBranchName {
	param([object]$Task, [string]$Kind = 'impl')
	$text = [regex]::Replace(([string](Get-WorkTitle $Task)).Normalize([Text.NormalizationForm]::FormD), '\p{Mn}', '')
	$text = $text -replace "^\s*\[?$([regex]::Escape($Task.Job.Number))\]?[\s\-:_–—]*", ''
	$slug = if ($Kind -eq 'design') { 'DBD' } else { '' }
	foreach ($word in @([regex]::Matches($text, '[A-Za-z0-9]+') | ForEach-Object Value)) {
		$next = if ($slug) { "$slug-$word" } else { $word }
		if ($next.Length -gt 50) { break }
		$slug = $next
	}
	"AEM/$($Task.Job.Number)$(if ($slug) { "-$slug" })"
}

# ---- Candidates ----

# The branches that can be the work of a task, the most probable first. The evidence:
#   - A record or a mark of the branch has the workflow or the task (Exact).
#   - A link in the notes of the task or of a test task of the workflow leads to a pull request of the branch.
#   - The name of the branch has the job number, or a mark of the branch has the job.
# A record or a mark of another workflow of the job makes a branch less probable: such a branch is the work of that
# workflow. PullRequests are the links of the task with their Info from GitHub (Get-GitHubPullRequestInfo), or without
# it. Kind is the kind of work that the task needs (design or impl), or empty. Returns Clone, Branch, Worktree (or
# $null), Local, Record (or $null), PullRequest (or $null), Evidence (texts), Exact, ThisWorkflow, OtherWorkflows, and
# Score. A worktree can have more than one work. The Record of the branch is the newest work with this workflow or task
# and of the Kind. Else it is the newest work with this workflow or task, or else the newest work (RecordRank 2, 1, 0).
function Find-WorkCandidates {
	param([object]$Task, [object[]]$Branches, [object[]]$Records, [object[]]$PullRequests, [object[]]$Clones, [string]$Kind)
	$number = $Task.Job.Number
	$digits = $number -replace '^\D+'
	$namePattern = "(?i)(?<![A-Za-z0-9])(?:$([regex]::Escape($number))|$([regex]::Escape($digits)))(?!\d)"
	$workflow = $Task.Workflow.Key
	$items = [ordered]@{}
	$byWorktree = @{}
	# The other worktrees of the works: the branch of the work in them belongs to the candidate of the work, not to a
	# candidate of its own. Another branch in such a worktree is a candidate as before.
	$secondary = @{}
	foreach ($record in @($Records)) {
		foreach ($more in @($record.State.moreRepositories | Where-Object { $_ -and $_.worktree })) {
			$secondary[([string]$more.worktree).TrimEnd('\', '/').ToLowerInvariant()] = [pscustomobject]@{ Record = $record; Branch = [string]$more.branch }
		}
	}
	$getSecondary = {
		param([string]$Worktree, [string]$Branch)
		if (-not $Worktree) { return $null }
		$found = $secondary[$Worktree.TrimEnd('\', '/').ToLowerInvariant()]
		if ($found -and $found.Branch -ceq $Branch) { $found.Record }
	}

	$new = {
		param([object]$Clone, [string]$Branch, [string]$Worktree, [bool]$Local)
		$key = "$($Clone.Path.ToLowerInvariant())|$Branch"
		if (-not $items.Contains($key)) {
			$items[$key] = [pscustomobject]@{
				Clone = $Clone; Branch = $Branch; Worktree = $Worktree; Local = $Local; Record = $null; RecordRank = 0; PullRequest = $null
				Evidence = [System.Collections.Generic.List[string]]::new(); Exact = $false; ThisWorkflow = $false
				OtherWorkflows = [System.Collections.Generic.List[string]]::new(); Score = 0
			}
			if ($Worktree) { $byWorktree[$Worktree.TrimEnd('\', '/').ToLowerInvariant()] = $items[$key] }
		}
		$items[$key]
	}

	foreach ($entry in @($Branches | Where-Object { $_.Branch -notin 'main', 'master' })) {
		if (& $getSecondary ([string]$entry.Worktree) ([string]$entry.Branch)) { continue }
		$marked = $workflow -in @($entry.Workflows)
		$jobMark = $entry.Job -and $entry.Job -ieq $number
		$named = $entry.Branch -match $namePattern
		if (-not ($marked -or $jobMark -or $named)) { continue }
		$item = & $new $entry.Clone $entry.Branch $entry.Worktree $true
		if ($marked) { $item.Exact = $true; $item.ThisWorkflow = $true; $item.Evidence.Add('its mark has this workflow') }
		elseif ($jobMark -and @($entry.Workflows).Count) { $item.OtherWorkflows.Add('another workflow (mark)'); $item.Evidence.Add('its mark has another workflow of the job') }
		elseif ($jobMark) { $item.Evidence.Add('its mark has the job') }
		if ($named -and -not $marked) { $item.Evidence.Add('its name has the job number') }
	}

	foreach ($record in @($Records)) {
		$state = $record.State
		$path = ([string]$state.worktree).TrimEnd('\', '/')
		$item = if ($path) { $byWorktree[$path.ToLowerInvariant()] }
		if (-not $item) {
			$name = ([string]$state.repository -split '/')[-1]
			$clone = @($Clones | Where-Object { $_.Name -ieq $name })[0]
			if (-not $clone) { $clone = [pscustomobject]@{ Name = $(if ($name) { $name } else { '?' }); Path = $(if ($path) { $path } else { $record.Folder }); Repository = $state.repository } }
			$exists = $path -and (Test-Path -LiteralPath $path -PathType Container)
			$item = & $new $clone ([string]$state.branch) $(if ($exists) { $path }) $false
		}
		$workflows = @($state.workflows | Where-Object { $_ })
		$tasks = @($state.tasks | Where-Object { $_ })
		$exact = $workflow -in @($workflows | ForEach-Object { $_.key }) -or $Task.Key -in @($tasks | ForEach-Object { $_.key })
		# The records come newest first (Get-WorkRecords).
		$recordKind = if ($state.kind) { [string]$state.kind } else { 'impl' }
		$rank = if ($exact -and (-not $Kind -or $recordKind -eq $Kind)) { 2 } elseif ($exact) { 1 } else { 0 }
		if (-not $item.Record -or $rank -gt $item.RecordRank) { $item.Record = $record; $item.RecordRank = $rank }
		if ($exact) {
			$item.Exact = $true
			$item.ThisWorkflow = $true
			$item.Evidence.Add('its work has this workflow')
		} elseif ($workflows.Count) {
			foreach ($other in $workflows) { $item.OtherWorkflows.Add($(if ($other.title) { [string]$other.title } else { [string]$other.key })) }
			$item.Evidence.Add('its work has another workflow of the job')
		} else {
			$item.Evidence.Add('it has a work of the job')
		}
	}

	foreach ($pullRequest in @($PullRequests)) {
		$branch = [string]$pullRequest.Info.Branch
		if (-not $branch) { continue }
		$folder = Get-RepositoryFolder $pullRequest.Owner $pullRequest.Repository
		if (-not $folder) { continue }
		$clone = @($Clones | Where-Object { $_.Path -ieq $folder })[0]
		if (-not $clone) { $clone = [pscustomobject]@{ Name = $pullRequest.Repository; Path = $folder; Repository = "$($pullRequest.Owner)/$($pullRequest.Repository)" } }
		$local = @($Branches | Where-Object { $_.Clone.Path -ieq $folder -and $_.Branch -ceq $branch })[0]
		# A pull request of another repository of a work belongs to the candidate of the work, but it is not its pull
		# request: the candidate shows the pull request of the main repository.
		$owner = & $getSecondary ([string]$local.Worktree) $branch
		$item = if ($owner -and $owner.State.worktree) { $byWorktree[([string]$owner.State.worktree).TrimEnd('\', '/').ToLowerInvariant()] }
		if ($item) {
			$item.ThisWorkflow = $true
			$item.Evidence.Add("a pull request of another repository of its work is in $($pullRequest.Source)")
			continue
		}
		$item = & $new $clone $branch $local.Worktree ([bool]$local)
		if (-not $item.PullRequest) { $item.PullRequest = $pullRequest }
		$item.ThisWorkflow = $true
		$item.Evidence.Add("its pull request is in $($pullRequest.Source)")
	}

	foreach ($item in $items.Values) {
		$score = 0
		if ($item.Exact) { $score += 100 }
		if ($item.PullRequest) { $score += 50 }
		if ($item.Evidence -contains 'its name has the job number' -or $item.Evidence -contains 'its mark has the job') { $score += 10 }
		if ($item.OtherWorkflows.Count -and -not $item.Exact) { $score -= 40 }
		if ($item.PullRequest.Info -and $item.PullRequest.Info.State -ne 'open') { $score -= 20 }
		if (-not $item.Worktree) { $score -= 5 }
		$item.Score = $score
	}
	@($items.Values | Sort-Object @{ Expression = 'Score'; Descending = $true }, @{ Expression = { [bool]$_.Worktree }; Descending = $true }, @{ Expression = { $_.Clone.Name } }, @{ Expression = 'Branch' })
}

# ---- Dispatcher ----
# When no work has the workflow of the task, Codex chooses: the branch that the task continues, or the repositories of a
# new work. It reads the task, its job, the candidates, the catalog of the clones, the repositories of GitHub without a
# clone, and the history of the earlier jobs, in one run of `codex exec` without a session (--ephemeral) and without
# writes (read-only sandbox). Its answer follows a JSON schema. The user confirms the choice in the questions of Impl:
# the dispatcher only gives their defaults. The files of a run are in Dispatch\<time> of the folder of the job: Task.md,
# Repositories.tsv, schema.json, and answer.json.

$workDispatcherModel = 'gpt-6.3-astra'
$workDispatcherEffort = 'medium'
$workDispatcherSeconds = 240
# The days after which the catalog of the clones reads the descriptions of the repositories again.
$workCatalogDays = 7
$workDispatcherSchema = @'
{
  "type": "object",
  "additionalProperties": false,
  "required": ["candidate", "candidateReason", "repositories", "summary"],
  "properties": {
    "candidate": { "type": ["integer", "null"], "description": "The number of the candidate whose work the task continues, or null for a new work." },
    "candidateReason": { "type": "string" },
    "repositories": {
      "type": "array",
      "description": "The repositories of a new work, the best first: one to three.",
      "items": {
        "type": "object",
        "additionalProperties": false,
        "required": ["name", "reason"],
        "properties": { "name": { "type": "string" }, "reason": { "type": "string" } }
      }
    },
    "summary": { "type": "string" }
  }
}
'@

# The catalog of the clones: Name, Role (documents or code), Description, and Path. The description is of GitHub, or
# else the first line of text of README.md or AGENTS.md of the clone: many repositories have no description on GitHub.
# One GraphQL request reads the descriptions of GitHub, and a file in %LOCALAPPDATA%\Scripts keeps them for
# $workCatalogDays days. A repository that GitHub does not have, such as a local one, has no description there.
function Get-WorkCatalog {
	param([object[]]$Clones)
	$cacheFile = Join-Path (Get-LocalDataFolder) 'Scripts\RepoCatalog.json'
	$cache = if (Test-Path -LiteralPath $cacheFile -PathType Leaf) { try { [IO.File]::ReadAllText($cacheFile) | ConvertFrom-Json -AsHashtable } catch { $null } }
	$known = if ($cache.descriptions) { $cache.descriptions } else { @{} }
	$updated = [datetime]::MinValue
	$old = -not [datetime]::TryParse([string]$cache.updatedAt, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal, [ref]$updated) -or ([datetime]::UtcNow - $updated).TotalDays -gt $workCatalogDays
	$missing = @($Clones | Where-Object { -not $known.Contains($_.Repository) })
	$gh = Find-Program 'gh'
	if ($gh -and $Clones.Count -and ($old -or $missing.Count)) {
		$query = @(for ($index = 0; $index -lt $Clones.Count; $index++) {
			$owner, $name = $Clones[$index].Repository -split '/', 2
			"r$($index): repository(owner: ""$owner"", name: ""$name"") { description }"
		}) -join ' '
		# GitHub answers with the data of the other repositories also when it does not have one: gh then ends with an error.
		$result = Invoke-Native $gh @('api', 'graphql', '-f', "query={ $query }") -TimeoutSeconds 60
		$data = try { [Text.Encoding]::UTF8.GetString($result.Bytes) | ConvertFrom-Json } catch { $null }
		if ($data.data) {
			$known = @{}
			for ($index = 0; $index -lt $Clones.Count; $index++) { $known[$Clones[$index].Repository] = [string]$data.data."r$index".description }
			$null = New-Item -ItemType Directory -Force (Split-Path $cacheFile)
			[IO.File]::WriteAllText($cacheFile, (ConvertTo-Json -InputObject ([ordered]@{ updatedAt = [datetime]::UtcNow.ToString('o'); descriptions = $known }) -Depth 4))
		}
	}
	@($Clones | ForEach-Object {
		$description = [string]$known[$_.Repository]
		if (-not $description.Trim()) { $description = Get-CloneDescription $_.Path }
		[pscustomobject]@{ Name = $_.Name; Path = $_.Path; Role = $(if ($_.Name -match $workDocumentRepositoryPattern) { 'documents' } else { 'code' }); Description = $description }
	})
}

# The first line of text of README.md or AGENTS.md in a clone, 200 characters at most: not a heading, a badge, a comment,
# or a table. $null without such a line.
function Get-CloneDescription {
	param([string]$Path)
	foreach ($name in 'README.md', 'AGENTS.md') {
		$file = Join-Path $Path $name
		if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { continue }
		$lines = @(Get-Content -LiteralPath $file -TotalCount 40 -Encoding utf8 -ErrorAction SilentlyContinue)
		foreach ($line in $lines) {
			$text = ([string]$line).Trim()
			if (-not $text -or $text -match '^(?:#|!\[|\[!\[|<|\||---|```|>)') { continue }
			$text = ($text -replace '\[([^\]]*)\]\([^)]*\)', '$1') -replace '[*_`]', ''
			# Lines of templates and of instructions for agents tell nothing about the repository.
			if ($text.Length -lt 15 -or $text -match '^(?:TODO|Work in progress|Read|See)') { continue }
			return $(if ($text.Length -gt 200) { $text.Substring(0, 200) + ' …' } else { $text })
		}
	}
	$null
}

# ---- Repositories without a clone ----
# The best repository of a new work can have no local clone. The dispatcher finds it in the list of the repositories of
# the default owner on GitHub (Get-GitHubRepositories), and Impl proposes to clone it. A repository of another
# organization of the enterprise comes as owner/name, from the dispatcher or from the user, and GitHub checks it. For a
# name that the user types, Impl also searches GitHub: the internal repositories of all organizations of the enterprise,
# and the repositories of the default owner.

# The repositories of an owner on GitHub that are not archived, from all pages of one GraphQL query: Repository
# (owner/name), Description, and Pushed (the time of the last push). Tests replace this function.
function Read-GitHubOwnerRepositories {
	param([string]$Owner)
	$query = 'query($owner: String!, $endCursor: String) { organization(login: $owner) { repositories(first: 100, after: $endCursor, isArchived: false) { nodes { nameWithOwner description pushedAt } pageInfo { hasNextPage endCursor } } } }'
	$pages = Invoke-GitHubApi @('graphql', '--paginate', '--slurp', '-f', "owner=$Owner", '-f', "query=$query") "give the repositories of $Owner" -TimeoutSeconds 180
	@(foreach ($page in @($pages)) {
		foreach ($node in @($page.data.organization.repositories.nodes | Where-Object { $_ -and $_.nameWithOwner })) {
			[pscustomobject]@{ Repository = [string]$node.nameWithOwner; Description = ([string]$node.description -replace '\s+', ' ').Trim(); Pushed = [string]$node.pushedAt }
		}
	})
}

# The repositories of the default owner on GitHub that are not archived: Repository, Description, and Pushed, the last
# pushed first. A file in %LOCALAPPDATA%\Scripts keeps them for $workCatalogDays days. Without an answer of GitHub, the
# list of an old file stays; without a file, the list is empty.
function Get-GitHubRepositories {
	$owner = [string](Get-PathsConfig).defaultOwner
	$cacheFile = Join-Path (Get-LocalDataFolder) 'Scripts\GitHubRepositories.json'
	$cache = if (Test-Path -LiteralPath $cacheFile -PathType Leaf) { try { [IO.File]::ReadAllText($cacheFile) | ConvertFrom-Json -DateKind String } catch { $null } }
	if ($cache -and [string]$cache.owner -ne $owner) { $cache = $null }
	$updated = [datetime]::MinValue
	$fresh = $cache -and [datetime]::TryParse([string]$cache.updatedAt, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal, [ref]$updated) -and ([datetime]::UtcNow - $updated).TotalDays -le $workCatalogDays
	$list = if (-not $fresh) {
		Write-Host "Reading the repositories of $owner on GitHub (once in $workCatalogDays days, about 20 seconds)..." -ForegroundColor DarkGray
		$read = try { @(Read-GitHubOwnerRepositories $owner) } catch { Write-AgentNotice "Impl could not read the repositories of $owner on GitHub: $($_.Exception.Message)"; @() }
		if ($read.Count) {
			$items = @($read | Sort-Object Pushed -Descending | ForEach-Object { [ordered]@{ repository = $_.Repository; description = $_.Description; pushed = $_.Pushed } })
			# Without the file, the next run reads GitHub again.
			try {
				$null = New-Item -ItemType Directory -Force (Split-Path $cacheFile)
				[IO.File]::WriteAllText($cacheFile, (ConvertTo-Json -InputObject ([ordered]@{ updatedAt = [datetime]::UtcNow.ToString('o'); owner = $owner; repositories = $items }) -Depth 4), [Text.UTF8Encoding]::new($false))
			} catch {
				Write-AgentNotice "Impl could not keep the list of GitHub in $($cacheFile): $($_.Exception.Message)"
			}
			$items
		}
	}
	if (-not $list) { $list = @($cache.repositories) }
	@($list | Where-Object { $_ -and $_.repository } | ForEach-Object { [pscustomobject]@{ Repository = [string]$_.repository; Description = [string]$_.description; Pushed = [string]$_.pushed } })
}

# A repository of GitHub by owner/name, also of another organization of the enterprise: Repository (owner/name as GitHub
# writes it), Description, Archived, and Push (whether the account can push to it). $null when GitHub does not have it,
# or the account cannot see it.
function Get-GitHubRepository {
	param([string]$Repository)
	$answer = try { Invoke-GitHubApi @("repos/$Repository") "give the repository $Repository" } catch { $null }
	if (-not $answer.full_name) { return $null }
	[pscustomobject]@{ Repository = [string]$answer.full_name; Description = [string]$answer.description; Archived = [bool]$answer.archived; Push = [bool]$answer.permissions.push }
}

# The repositories of the enterprise on GitHub that are not archived and have a text in their names, 10 at most: the
# internal repositories of all its organizations, and the repositories of the default owner. Repository and Description.
function Search-GitHubRepositories {
	param([string]$Text)
	$found = [ordered]@{}
	foreach ($scope in 'is:internal', "org:$((Get-PathsConfig).defaultOwner)") {
		$answer = try { Invoke-GitHubApi @('-X', 'GET', 'search/repositories', '-f', "q=$Text in:name archived:false $scope", '-f', 'per_page=10') "search the repositories" } catch { $null }
		# GitHub also finds the text in the name of the owner: only the name of the repository counts.
		foreach ($item in @($answer.items | Where-Object { $_ -and $_.full_name -and ([string]$_.name).Contains($Text, [StringComparison]::OrdinalIgnoreCase) })) {
			if (-not $found.Contains([string]$item.full_name)) { $found[[string]$item.full_name] = [pscustomobject]@{ Repository = [string]$item.full_name; Description = [string]$item.description } }
		}
	}
	@($found.Values | Select-Object -First 10)
}

# An item of the list of the repositories of a new work for a repository of GitHub: Name, Path, Repository, Description,
# Remote, and Push. A clone in the folder of its owner (Get-RepositoryFolder) gives its path, and Remote $false. Else
# Path is githubBase\<owner>\<name>, where Impl clones it, and Remote is $true.
function New-GitHubRepositoryItem {
	param([string]$Repository, [string]$Description, [bool]$Push = $true)
	$owner, $name = $Repository -split '/', 2
	$folder = Get-RepositoryFolder $owner $name
	$path = if ($folder) { $folder } else { Join-Path (Join-Path (Get-PathsConfig).githubBase $owner) $name }
	[pscustomobject]@{ Name = $name; Path = $path; Repository = $Repository; Description = $Description; Remote = -not $folder; Push = $Push }
}

# The repository of owner/name: of the catalog, or else of GitHub when it is not archived. $null without one.
function Resolve-GitHubRepository {
	param([string]$Repository, [object[]]$Catalog)
	$known = @($Catalog | Where-Object { $_.Repository -ieq $Repository })
	if ($known.Count) { return $known[0] }
	$checked = Get-GitHubRepository $Repository
	if ($checked -and -not $checked.Archived) { $checked }
}

# The repositories of GitHub for a text. Catalog is the list of Get-GitHubRepositories. Without Search, the text is the
# whole name: a link of GitHub, owner/name, or a name of the catalog, or else of the default owner on GitHub, such as a
# new repository that the catalog does not have yet. With Search, the text is a part of a name: of repositories of the
# catalog, and else of the result of the search of GitHub. An archived repository does not count. Returns the items of
# New-GitHubRepositoryItem.
function Find-GitHubRepositories {
	param([string]$Text, [object[]]$Catalog, [switch]$Search)
	$value = ([string]$Text).Trim()
	$found = @(if ($value -match '^https?://github\.com/([A-Za-z0-9._-]+)/([A-Za-z0-9._-]+?)(?:\.git)?(?:[/?#].*)?$' -or $value -match '^([A-Za-z0-9._-]+)/([A-Za-z0-9._-]+)$') {
		if (-not $Search) { Resolve-GitHubRepository "$($Matches[1])/$($Matches[2])" $Catalog }
	} elseif ($value -match '^[A-Za-z0-9._-]+$') {
		if (-not $Search) {
			$exact = @($Catalog | Where-Object { ($_.Repository -split '/', 2)[-1] -ieq $value })
			if ($exact.Count) { $exact } else { Resolve-GitHubRepository "$((Get-PathsConfig).defaultOwner)/$value" $Catalog }
		} else {
			$like = @($Catalog | Where-Object { ($_.Repository -split '/', 2)[-1] -like "*$([WildcardPattern]::Escape($value))*" })
			if ($like.Count) { $like } else { @(Search-GitHubRepositories $value) }
		}
	})
	@(foreach ($item in $found) { New-GitHubRepositoryItem $item.Repository $item.Description $(if ($null -ne $item.Push) { [bool]$item.Push } else { $true }) })
}

# The history of the earlier jobs in %TMP%\ediProd.WIs: for each job with a saved context, its number, title, product,
# area, module, and change type, and its repositories: of its copies of pull requests (GitHub.PRs) and of its works of
# Impl. A regular expression reads the fields of the work item at the start of context.json: a whole read takes seconds.
function Get-WorkHistory {
	$root = Join-Path (Get-WorkDataFolder) 'ediProd.WIs'
	@(foreach ($folder in @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue)) {
		$file = Join-Path $folder.FullName 'Context\context.json'
		if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { continue }
		$repositories = [System.Collections.Generic.List[string]]::new()
		foreach ($copy in @(Get-ChildItem -LiteralPath (Join-Path $folder.FullName 'GitHub.PRs') -Directory -ErrorAction SilentlyContinue)) { $repositories.Add($copy.Name) }
		foreach ($record in @(Get-ChildItem -Path (Join-Path $folder.FullName 'Impl\*\impl.json') -File -ErrorAction SilentlyContinue)) {
			$repository = try { ([IO.File]::ReadAllText($record.FullName) | ConvertFrom-Json).repository } catch { $null }
			if ($repository) { $repositories.Add(([string]$repository -split '/')[-1]) }
		}
		if (-not $repositories.Count) { continue }
		$reader = [IO.StreamReader]::new($file)
		try { $head = [char[]]::new(4000); $read = $reader.Read($head, 0, $head.Length); $text = [string]::new($head, 0, $read) } finally { $reader.Dispose() }
		$fields = @{}
		foreach ($name in 'number', 'title', 'Product', 'Area', 'Module', 'Change type') {
			$match = [regex]::Match($text, """$name""\s*:\s*""((?:[^""\\]|\\.)*)""")
			if ($match.Success) { $fields[$name] = [regex]::Unescape($match.Groups[1].Value) }
		}
		[pscustomobject]@{
			Number = $fields['number']; Title = $fields['title']; Product = $fields['Product']; Area = $fields['Area']; Module = $fields['Module']; ChangeType = $fields['Change type']
			Repositories = @($repositories | Select-Object -Unique)
		}
	})
}

# The fields and the description of a work item from ediProd, for the dispatcher, or $null.
function Get-WorkJobDetails {
	param([string]$Number)
	if ($Number -notmatch '^WI\d{5,}$') { return $null }
	$result = try { Invoke-EdiCli @('--format', 'json', '--fields', 'title,product,area,module,changeType,description', 'workitem', 'get', $Number) -TimeoutSeconds 60 } catch { $null }
	if (-not $result -or $result.Code) { return $null }
	try { $result.Output | ConvertFrom-Json } catch { $null }
}

# Runs codex exec for the dispatcher with the arguments, at most TimeoutSeconds. Returns the exit code. Tests replace this
# function.
function Invoke-DispatcherCodex {
	param([string[]]$Arguments, [int]$TimeoutSeconds)
	$codex = Get-Command codex -CommandType Application -ErrorAction SilentlyContinue | Where-Object { $IsLinux -or $_.Source -match '\.(?:cmd|exe)$' } | Select-Object -First 1 -ExpandProperty Source
	if (-not $codex) { throw 'codex is not on PATH.' }
	(Complete-Native (Start-Native $codex $Arguments) -TimeoutSeconds $TimeoutSeconds).Code
}

# The text of a value for the task of the dispatcher: one line of at most Max characters.
function Limit-DispatcherText {
	param([string]$Text, [int]$Max)
	$value = ([string]$Text).Trim()
	if ($value.Length -gt $Max) { $value.Substring(0, $Max) + ' …' } else { $value }
}

# The repository of a name in the answer of the dispatcher: a clone of Clones by its name or owner/name, or else an item
# of Find-GitHubRepositories for the name in Catalog (the repositories without a clone), or for owner/name on GitHub.
# $null for another name.
function Resolve-DispatcherRepository {
	param([string]$Name, [object[]]$Clones, [object[]]$Catalog)
	$value = $Name.Trim()
	$clone = @($Clones | Where-Object { $_.Name -ieq $value -or $_.Repository -ieq $value })[0]
	if ($clone) { return $clone }
	@(Find-GitHubRepositories $value $Catalog)[0]
}

# Asks Codex which work the task continues, or which repositories a new work needs. Returns Candidate (the candidate
# object, or $null for a new work), CandidateReason, Repositories (Name, Reason, and Clone: a clone of Clones, or an
# item of New-GitHubRepositoryItem for a repository without a clone), Summary, and Folder; or $null when Codex gives no
# valid answer in time. Kind is impl or design.
function Invoke-WorkDispatcher {
	param([object]$Task, [object[]]$Candidates, [object[]]$Clones, [string]$Kind, [string]$JobFolder)
	$folder = Join-Path $JobFolder "Dispatch\$([datetime]::Now.ToString('yyyyMMdd-HHmmss'))"
	$null = New-Item -ItemType Directory -Force $folder
	$details = Get-WorkJobDetails $Task.Job.Number
	$catalog = @(Get-WorkCatalog $Clones)
	# The repositories of the default owner on GitHub without a clone, in a file that Codex searches: the best
	# repository of the task can have no clone.
	$cloned = @($Clones | ForEach-Object { ([string]$_.Repository).ToLowerInvariant() })
	$remote = @(Get-GitHubRepositories | Where-Object { ([string]$_.Repository).ToLowerInvariant() -notin $cloned })
	$remoteFile = Join-Path $folder 'Repositories.tsv'
	if ($remote.Count) {
		$rows = @("repository`tpushed`tdescription") + @($remote | ForEach-Object { "$($_.Repository)`t$(([string]$_.Pushed) -replace 'T.*$', '')`t$(([string]$_.Description) -replace '\s+', ' ')" })
		[IO.File]::WriteAllText($remoteFile, ($rows -join "`n") + "`n", [Text.UTF8Encoding]::new($false))
	}
	# The history: the jobs of the same module first, then of the same area.
	$history = @(Get-WorkHistory | Where-Object { $_.Number -ne $Task.Job.Number } | ForEach-Object {
		$score = 0
		if ($details.area -and $_.Area -eq $details.area) { $score += 2 }
		if ($details.module -and $_.Module -eq $details.module) { $score += 3 }
		if ($details.product -and $_.Product -eq $details.product) { $score += 1 }
		$_ | Add-Member -NotePropertyName Score -NotePropertyValue $score -PassThru
	} | Where-Object Score -GT 1 | Sort-Object Score -Descending | Select-Object -First 25)
	$lines = [System.Collections.Generic.List[string]]::new()
	$lines.Add('Ты — диспетчер работ Impl. Реши, где делать задачу ediProd: в одной из существующих работ (веток) или в новой работе, и в каком репозитории. Ничего не меняй: только читай. Ответь по схеме, не дольше пары минут.')
	$lines.Add('')
	$lines.Add('## Задача')
	$lines.Add('')
	$lines.Add("- $($Task.Job.Number) «$($Task.Job.Title)»$(if ($details) { ": продукт $($details.product), область $($details.area), модуль $($details.module), тип изменения $($details.changeType)" }).")
	$lines.Add("- Workflow «$($Task.Workflow.Title)», задача $($Task.Type) «$($Task.Title)».")
	$lines.Add("- Вид работы: $(if ($Kind -eq 'design') { 'разработка документа дизайна (DBD) в репозитории документов, например *.Specifications или *.Content' } else { 'реализация в репозитории кода, который придётся менять' }).")
	if ($details.description) { $lines.Add(''); $lines.Add('### Описание'); $lines.Add(''); $lines.Add((Limit-DispatcherText $details.description 5000)) }
	if ($Task.Notes) { $lines.Add(''); $lines.Add('### Заметки задачи'); $lines.Add(''); $lines.Add((Limit-DispatcherText $Task.Notes 2000)) }
	$lines.Add('')
	$lines.Add('## Кандидаты: существующие ветки')
	$lines.Add('')
	if ($Candidates.Count) {
		for ($index = 0; $index -lt $Candidates.Count; $index++) {
			$item = $Candidates[$index]
			$notes = @(
				if ($item.Record) { "работа «$($item.Record.State.name)», вид $(if ($item.Record.State.kind) { $item.Record.State.kind } else { 'impl' }), фаза $($item.Record.State.phase)" }
				if ($item.PullRequest) { "PR $($item.PullRequest.Url)$(if ($item.PullRequest.Info) { " ($($item.PullRequest.Info.State)$(if ($item.PullRequest.Info.Merged) { ', merged' }))" })" }
				if ($item.OtherWorkflows.Count -and -not $item.Exact) { "другой workflow: $(@($item.OtherWorkflows | Select-Object -Unique) -join ', ')" }
				@($item.Evidence | Select-Object -Unique)
			) | Where-Object { $_ }
			$place = if ($item.Worktree) { "worktree ``$($item.Worktree)``" } else { 'без worktree' }
			$lines.Add("$($index + 1). $($item.Clone.Name), ветка ``$($item.Branch)``, $($place): $($notes -join '; ').")
		}
	} else {
		$lines.Add('Нет: у задачи нет веток.')
	}
	$lines.Add('')
	$lines.Add('## Каталог локальных клонов')
	$lines.Add('')
	$lines.Add('| Репозиторий | Роль | Папка | Описание |')
	$lines.Add('| --- | --- | --- | --- |')
	foreach ($entry in $catalog) { $lines.Add("| $($entry.Name) | $($entry.Role) | ``$($entry.Path)`` | $(([string]$entry.Description) -replace '\|', '/') |") }
	$lines.Add('')
	$lines.Add('## Репозитории без локального клона')
	$lines.Add('')
	if ($remote.Count) {
		$lines.Add("Файл ``$remoteFile``: $($remote.Count) репозиториев $((Get-PathsConfig).defaultOwner) на GitHub без локального клона (owner/name, дата последнего push, описание), недавние первыми. Если лучшего репозитория для задачи нет в каталоге клонов, найди его в этом файле поиском по словам (Select-String) и дай его полное имя owner/name: Impl предложит его клонировать.")
	} else {
		$lines.Add('Списка репозиториев GitHub сейчас нет.')
	}
	$lines.Add('Репозиторий другой организации компании на GitHub дай как owner/name, если его называет контекст задачи. Не выбирай клон только потому, что он есть локально: лучший репозиторий без клона лучше подходящего хуже клона.')
	if ($history.Count) {
		$lines.Add('')
		$lines.Add('## История: прошлые задачи того же модуля или области и их репозитории')
		$lines.Add('')
		foreach ($entry in $history) { $lines.Add("- $($entry.Number) «$($entry.Title)» ($($entry.Product)/$($entry.Area)/$($entry.Module)): $($entry.Repositories -join ', ')") }
	}
	$lines.Add('')
	$lines.Add('## Ответ')
	$lines.Add('')
	$lines.Add('- candidate: номер кандидата, если задача продолжает его работу; иначе null. Ветка, чья работа или метка относится к другому workflow этой задачи, — обычно работа того workflow, а не этой задачи.')
	$lines.Add('- candidateReason: почему, одно предложение.')
	$lines.Add('- repositories: 1–3 репозитория для новой работы, лучший первым, с причиной в одном предложении: имя клона из каталога или owner/name репозитория без клона. Дай их и тогда, когда выбрал кандидата.')
	$lines.Add('- summary: одно предложение для пользователя: что ты выбрал и почему.')
	$lines.Add('Если нужно, загляни в клоны по путям каталога: AGENTS.md, README.md, папки верхнего уровня. Пиши ответы по-русски.')
	$taskFile = Join-Path $folder 'Task.md'
	$schemaFile = Join-Path $folder 'schema.json'
	$answerFile = Join-Path $folder 'answer.json'
	[IO.File]::WriteAllText($taskFile, ($lines -join "`n") + "`n", [Text.UTF8Encoding]::new($false))
	[IO.File]::WriteAllText($schemaFile, $workDispatcherSchema, [Text.UTF8Encoding]::new($false))
	$arguments = @('exec', '--ephemeral', '-s', 'read-only', '--skip-git-repo-check', '-C', $folder, '-m', $workDispatcherModel, '-c', "model_reasoning_effort=$workDispatcherEffort", '--output-schema', $schemaFile, '-o', $answerFile, "Прочитай задание в $taskFile и ответь по схеме.")
	$code = try { Invoke-DispatcherCodex $arguments $workDispatcherSeconds } catch { -1 }
	$answer = if (Test-Path -LiteralPath $answerFile -PathType Leaf) { try { [IO.File]::ReadAllText($answerFile) | ConvertFrom-Json } catch { $null } }
	if (-not $answer) { return $null }
	# A number out of the list is no answer: it is not a new work either.
	if ($null -ne $answer.candidate -and ([int]$answer.candidate -lt 1 -or [int]$answer.candidate -gt $Candidates.Count)) { return $null }
	$chosen = if ($null -ne $answer.candidate) { $Candidates[[int]$answer.candidate - 1] }
	# A name that is no clone and no repository of GitHub does not count.
	$repositories = [System.Collections.Generic.List[object]]::new()
	foreach ($item in @($answer.repositories | Where-Object { $_ -and $_.name })) {
		$entry = Resolve-DispatcherRepository ([string]$item.name) $Clones $remote
		if ($entry -and -not @($repositories | Where-Object { $_.Clone.Path -eq $entry.Path }).Count) { $repositories.Add([pscustomobject]@{ Name = $entry.Name; Reason = [string]$item.reason; Clone = $entry }) }
	}
	[pscustomobject]@{
		Candidate = $chosen
		CandidateReason = [string]$answer.candidateReason
		Repositories = @($repositories)
		Summary = [string]$answer.summary
		Folder = $folder
		Code = $code
	}
}

# ---- Specifications ----
# An implementation work follows the specification of its job: the pull requests of the job in repositories of
# documents (the PRs of context.json of GetContext), and the design works of the job. The specification can change during
# the work, also by another author such as a product manager. Spec.json in the folder of the work keeps the head of each
# pull request and its changes. Impl checks the heads at the start of each run, and ImplStep before each review pass
# (Common\ImplSpec.ps1). A new head gets a change: GetPR -Job -Since <earlier head> saves its diff, and a copy goes into
# SpecChanges\<n> of the folder of the work. A specification that comes during the work gets a change too. Each change
# stays undelivered until a step gives it to the agents. The agents do not change a specification: they write their
# requests of changes into SpecRequests.md of the folder of the work.

# The specifications of a job: Url, Repository, Number, Title, State, Merged, Head, Branch, Author, Own (a design work of
# the job has it, or its author is the account of gh), Worktree and WorkFolder of the design work, and Copy (the folder of
# the copy of GetPR). Exclude names the pull requests of the work itself, and Branch its branch: they are no
# specification of the work. A closed pull request that was not merged does not count. Readable tells whether
# context.json could be read: GetContext moves the folder of the context aside while it runs.
function Find-JobSpecifications {
	param([string]$JobFolder, [string]$Login, [string[]]$Exclude, [string]$Branch)
	$result = [pscustomobject]@{ Specs = @(); Readable = $true }
	if (-not $JobFolder) { return $result }
	$found = [ordered]@{}
	$contextFile = Join-Path $JobFolder 'Context\context.json'
	$context = if (Test-Path -LiteralPath $contextFile -PathType Leaf) { try { [IO.File]::ReadAllText($contextFile) | ConvertFrom-Json } catch { $null } }
	$result.Readable = [bool]$context
	foreach ($pullRequest in @($context.gitHub.pullRequests | Where-Object { $_ -and $_.url })) {
		if ((([string]$pullRequest.repository) -split '/')[-1] -notmatch $workDocumentRepositoryPattern) { continue }
		$copy = if ($pullRequest.folder) { [IO.Path]::GetFullPath((Join-Path (Join-Path $JobFolder 'Context') ([string]$pullRequest.folder))) }
		$found[[string]$pullRequest.url] = @{ Url = [string]$pullRequest.url; Copy = $copy; Worktree = $null; WorkFolder = $null; Own = $false }
	}
	foreach ($record in @(Get-WorkRecords $JobFolder | Where-Object { $_.State.kind -eq 'design' })) {
		$url = if ($record.State.design.pullRequest) { [string]$record.State.design.pullRequest } else { [string]$record.State.pullRequest }
		if (-not $url) { continue }
		if (-not $found.Contains($url)) { $found[$url] = @{ Url = $url; Copy = $null } }
		$found[$url].Own = $true
		$found[$url].Worktree = [string]$record.State.worktree
		$found[$url].WorkFolder = $record.Folder
	}
	$result.Specs = @(foreach ($entry in $found.Values) {
		if ($entry.Url -in @($Exclude | Where-Object { $_ })) { continue }
		$spec = Get-SpecInfo $entry.Url $Login $entry
		if (-not $spec -or ($Branch -and $spec.Branch -ceq $Branch)) { continue }
		$spec
	})
	$result
}

# A specification by the link of its pull request, with its data of GitHub; $null for a pull request that was closed
# without a merge. Known holds what the caller knows of it: Copy, Worktree, WorkFolder, Own. Without the answer of
# GitHub, the head is $null.
function Get-SpecInfo {
	param([string]$Url, [string]$Login, [object]$Known)
	$link = ConvertTo-GitHubPullRequest $Url
	if (-not $link) { return $null }
	$info = try { Get-GitHubPullRequestInfo $link } catch { $null }
	if ($info -and $info.State -eq 'closed' -and -not $info.Merged) { return $null }
	[pscustomobject]@{
		Url = $link.Url; Repository = "$($link.Owner)/$($link.Repository)"; Number = $link.Number; Title = $(if ($info.Title) { $info.Title } else { $Known.Title })
		State = $(if ($info.Merged) { 'merged' } elseif ($info.State) { $info.State } else { $Known.State }); Head = $info.Head; Branch = $info.Branch
		Author = $(if ($info.Author) { $info.Author } else { $Known.Author })
		Own = [bool]($Known.Own -or ($Login -and $info.Author -and $info.Author -ieq $Login))
		Worktree = $Known.Worktree; WorkFolder = $Known.WorkFolder; Copy = $Known.Copy
	}
}

# Writes Spec.json of a work: the specifications with their heads and their changes.
function Save-SpecTracking {
	param([string]$WorkFolder, [object[]]$Specs)
	$data = [ordered]@{ checkedAt = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture); specs = @($Specs | ForEach-Object {
		[ordered]@{
			url = $_.Url; repository = $_.Repository; number = $_.Number; title = $_.Title; state = $_.State; head = $_.Head; author = $_.Author
			own = [bool]$_.Own; worktree = $_.Worktree; workFolder = $_.WorkFolder; copy = $_.Copy; changes = @($_.Changes | Where-Object { $_ })
		}
	}) }
	[IO.File]::WriteAllText((Join-Path $WorkFolder 'Spec.json'), (ConvertTo-Json -InputObject $data -Depth 6), [Text.UTF8Encoding]::new($false))
}

# Spec.json of a work as objects, whose properties have the names of Save-SpecTracking in any letter case; $null without
# it.
function Read-SpecTracking {
	param([string]$WorkFolder)
	$file = Join-Path $WorkFolder 'Spec.json'
	if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { return $null }
	try { [IO.File]::ReadAllText($file) | ConvertFrom-Json } catch { $null }
}

# The key of a change: the specification and its heads.
function Get-SpecChangeKey {
	param([object]$Change)
	"$($Change.url)|$($Change.from)|$($Change.to)"
}

# Reads the heads of the specifications of a work again. A specification that the list of the job no longer has stays,
# unless GitHub tells that it was closed without a merge: context.json can be missing for a moment. A new head, and a
# new specification, get a change. Returns the changes that no step gave to the agents yet (url, title, state, from, to,
# kind new or head, folder, copy, at, delivered); Set-SpecChangesDelivered marks them.
function Update-SpecTracking {
	param([string]$WorkFolder, [string]$JobFolder, [string]$Job, [string]$Login, [string[]]$Exclude, [string]$Branch)
	$tracking = Read-SpecTracking $WorkFolder
	$known = [ordered]@{}
	foreach ($spec in @($tracking.specs | Where-Object { $_ })) { $known[[string]$spec.url] = $spec }
	$found = Find-JobSpecifications $JobFolder $Login $Exclude $Branch
	$current = [ordered]@{}
	foreach ($spec in @($found.Specs)) { $current[$spec.Url] = $spec }
	foreach ($url in @($known.Keys | Where-Object { -not $current.Contains($_) -and $_ -notin @($Exclude | Where-Object { $_ }) })) {
		$spec = Get-SpecInfo $url $Login $known[$url]
		if ($spec) { $current[$url] = $spec }
	}
	if (-not $tracking -and -not $current.Count) { return @() }
	$specs = @(foreach ($spec in $current.Values) {
		$earlier = $known[$spec.Url]
		$history = [System.Collections.Generic.List[object]]::new()
		foreach ($change in @($earlier.changes | Where-Object { $_ })) { $history.Add($change) }
		$stamp = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
		if (-not $earlier) {
			# A specification of the job that the statement does not name: the agents learn of it.
			$history.Add([pscustomobject]@{ url = $spec.Url; title = $spec.Title; state = $spec.State; kind = 'new'; from = $null; to = $spec.Head; folder = $null; copy = $spec.Copy; at = $stamp; delivered = $false })
		} elseif (-not $spec.Head) {
			# Without the answer of GitHub, the head stays.
			$spec.Head = [string]$earlier.head
			if (-not $spec.Copy) { $spec.Copy = [string]$earlier.copy }
		} elseif ($earlier.head -and $earlier.head -ne $spec.Head) {
			$folder = Save-SpecChange $WorkFolder $spec ([string]$earlier.head) $Job
			$history.Add([pscustomobject]@{ url = $spec.Url; title = $spec.Title; state = $spec.State; kind = 'head'; from = [string]$earlier.head; to = $spec.Head; folder = $folder; copy = $spec.Copy; at = $stamp; delivered = $false })
		}
		$spec | Add-Member -NotePropertyName Changes -NotePropertyValue @($history) -Force -PassThru
	})
	# Without context.json, a specification that the job got since then is unknown: the next check finds it.
	if (-not $found.Readable -and -not $tracking) { return @() }
	Save-SpecTracking $WorkFolder $specs
	@($specs | ForEach-Object { $_.Changes } | Where-Object { $_ -and -not $_.delivered })
}

# Saves the changes of a specification since an earlier head: GetPR -Since writes them into since\ of its copy, which a
# later GetContext of the job writes again, so a copy goes into SpecChanges\<n> of the folder of the work. Updates the
# copy of the specification. Returns the folder of the copy of the changes, or $null when GetPR could not save them, such
# as after a force push.
function Save-SpecChange {
	param([string]$WorkFolder, [object]$Spec, [string]$From, [string]$Job)
	$arguments = @('-NoProfile', '-NonInteractive', '-File', (Join-Path (Split-Path $PSScriptRoot) 'GetPR.ps1'), $Spec.Url, '-Since', $From) + @(if ($Job -match '^(?:WI|CS|PRJ)\d{5,}$') { '-Job', $Job })
	$output = @(& (Get-Process -Id $PID).Path @arguments 2>$null)
	$code = $LASTEXITCODE
	$copy = @($output | ForEach-Object { "$_".Trim() } | Where-Object { $_ }) | Select-Object -Last 1
	if ($code -notin 0, 2 -or -not $copy -or -not (Test-Path -LiteralPath $copy -PathType Container)) { return $null }
	$Spec.Copy = $copy
	$since = Join-Path $copy 'since'
	if (-not (Test-Path -LiteralPath (Join-Path $since 'Since.diff') -PathType Leaf)) { return $null }
	$root = Join-Path $WorkFolder 'SpecChanges'
	$number = 1 + @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue).Count
	$target = Join-Path $root "$number"
	$null = New-Item -ItemType Directory -Force $target
	Copy-Item -Path (Join-Path $since '*') -Destination $target -Recurse -Force
	$target
}

# Marks the changes of Spec.json with these keys (Get-SpecChangeKey) as given to the agents.
function Set-SpecChangesDelivered {
	param([string]$WorkFolder, [string[]]$Keys)
	if (-not @($Keys).Count) { return }
	$file = Join-Path $WorkFolder 'Spec.json'
	$data = try { [IO.File]::ReadAllText($file) | ConvertFrom-Json } catch { return }
	foreach ($change in @($data.specs | ForEach-Object { $_.changes } | Where-Object { $_ })) {
		if ((Get-SpecChangeKey $change) -in $Keys) { $change | Add-Member -NotePropertyName delivered -NotePropertyValue $true -Force }
	}
	[IO.File]::WriteAllText($file, (ConvertTo-Json -InputObject $data -Depth 6), [Text.UTF8Encoding]::new($false))
}

# The section of the statement about the specifications of a work, or $null without them.
function Get-SpecSectionText {
	param([object[]]$Specs, [string]$WorkFolder)
	if (-not @($Specs).Count) { return $null }
	@(
		'## Спецификация'
		''
		'Реализуй по спецификации. Её PR может меняться во время работы, в том числе не мной: сверяйся с её текущей версией, а не с памятью. Об изменениях скажут шаги Impl.'
		''
		foreach ($spec in $Specs) {
			$where = if ($spec.Worktree -and (Test-Path -LiteralPath $spec.Worktree -PathType Container)) { "рабочая копия дизайна ``$($spec.Worktree)``" } elseif ($spec.Copy) { "копия PR ``$($spec.Copy)`` (файлы на голове — в ``head``)" } else { 'читай PR через `gh`' }
			"- PR $($spec.Url) «$($spec.Title)», $($spec.State), автор $(if ($spec.Author) { $spec.Author } else { '?' })$(if ($spec.Own) { ' (моя спецификация)' }): $where."
		}
		''
		"Спецификацию не правь. Если реализация упирается в её противоречие, пробел или ошибку, запиши запрос на правку в ``$(Join-Path $WorkFolder 'SpecRequests.md')``: заголовок ``## Q<n> <файл спецификации>:<строка> — суть``, ниже — что не так, доказательство из кода и предлагаемая формулировка. Реализуй тогда то, что следует из кода и требований задачи, и отметь это в заметке точки."
	) -join "`n"
}

# The text for the agents about the changes of the specifications, or $null without them. Audience writer is for the
# agent that changes the code, reviewer for the agents that only review it.
function Format-SpecChanges {
	param([object[]]$Changes, [ValidateSet('writer', 'reviewer')][string]$Audience = 'writer')
	if (-not @($Changes).Count) { return $null }
	$short = { param([string]$Sha) if ($Sha) { $Sha.Substring(0, [Math]::Min(10, $Sha.Length)) } else { '?' } }
	$items = @(foreach ($change in $Changes) {
		$where = if ($change.folder) { "изменения — ``$($change.folder)`` (``Since.diff``)" } elseif ($change.copy) { "перечитай её файлы на голове: ``$(Join-Path $change.copy 'head')``" } else { 'перечитай её через `gh`' }
		if ($change.kind -eq 'new') {
			"новая спецификация: PR $($change.url) «$($change.title)» ($($change.state)), $where"
		} else {
			"PR $($change.url) «$($change.title)» ($($change.state)): голова $(& $short $change.from) → $(& $short $change.to), $where"
		}
	})
	$action = if ($Audience -eq 'writer') {
		'Прочитай изменения и сверь с ними реализацию: то, что меняет требования, исправь, а расхождения, которые нельзя решить кодом, запиши в запросы на правку.'
	} else {
		'Прочитай изменения и сверяй реализацию с новой версией спецификации.'
	}
	"Спецификация изменилась: $($items -join '; '). $action"
}

# ---- Sessions of a work ----

# The heads of the worktrees of a work after the last turn of Claude: .head-Claude of the Stop hook of ImplHook.ps1
# (JSON of all worktrees, or the head of the main one of an earlier version), or else the last checkpoint.
function Get-WorkKnownHeads {
	param([System.Collections.IDictionary]$State, [string]$WorkFolder)
	$file = Join-Path $WorkFolder '.head-Claude'
	$text = if (Test-Path -LiteralPath $file -PathType Leaf) { [IO.File]::ReadAllText($file).Trim() }
	$known = @{}
	if ($text -match '^\{') { try { ($text | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $known[$_.Name] = [string]$_.Value } } catch { } }
	elseif ($text) { $known[[string]$State.worktree] = $text }
	else {
		$latest = @($State.checkpoints)[-1]
		if ($latest -and $State.worktree) { $known[[string]$State.worktree] = [string]$latest.head }
		foreach ($entry in @($latest.repos | Where-Object { $_ -and $_.worktree })) { $known[[string]$entry.worktree] = [string]$entry.head }
	}
	$known
}

# Why the sessions of a work that continues are out of date, or $null when they can continue: a Claude session that did
# not change for $resumeDays days, or a head of the branch that changed after the last turn of Claude
# (Get-WorkKnownHeads), such as after a merge by pump or a commit of another session. Impl starts new sessions then, and
# ResumeAgent, which continues the Claude session, leaves the reason for the Codex session (.stale-Codex).
function Get-StaleSessionReason {
	param([System.Collections.IDictionary]$State, [string]$WorkFolder)
	$file = Find-ClaudeSessionFile $State.sessions.Claude $State.worktree
	if (-not $file) { return 'the Claude session of the work is missing' }
	$days = ([datetime]::UtcNow - $file.LastWriteTimeUtc).TotalDays
	if ($days -gt $resumeDays) { return "the sessions did not change for $([Math]::Floor($days)) days" }
	# In a design work, the agents commit and push in their review loops, also in the middle of a turn: a new head is no
	# sign of a change by another session.
	if ($State.kind -eq 'design') { return $null }
	$known = Get-WorkKnownHeads $State $WorkFolder
	$ErrorActionPreference = 'Continue'
	foreach ($worktree in @(@($State.worktree) + @($State.moreRepositories | Where-Object { $_ } | ForEach-Object { $_.worktree }))) {
		$head = "$(git -C $worktree rev-parse --verify HEAD 2>$null)".Trim()
		$earlier = $known[$worktree]
		if ($earlier -and $head -and $earlier -ne $head) {
			$ErrorActionPreference = 'Stop'
			$where = if (@($State.moreRepositories | Where-Object { $_ }).Count) { " in $worktree" } else { '' }
			return "the branch changed$where after the sessions ($($earlier.Substring(0, [Math]::Min(10, $earlier.Length))) → $($head.Substring(0, 10)))"
		}
	}
	$ErrorActionPreference = 'Stop'
	$null
}

# The reason of .stale-Codex in the folder of a work, or $null: ResumeAgent continued the Claude session of the work
# when its sessions were out of date (Get-StaleSessionReason), so Claude knows the change and the Codex session does
# not.
function Read-StaleCodexMark {
	param([string]$WorkFolder)
	$file = Join-Path $WorkFolder '.stale-Codex'
	if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { return $null }
	$text = try { [IO.File]::ReadAllText($file).Trim() } catch { '' }
	if ($text) { $text } else { 'the sessions were out of date' }
}
