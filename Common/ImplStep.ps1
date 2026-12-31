# The steps of a work of Impl, which the two agents of its tab call: Claude implements the task, and Codex watches the
# implementation and reviews it. The script keeps the state of the work in impl.json in the folder of the work, lets
# each phase start only when its conditions hold, and writes the next action of the calling agent on standard output.
# Thus the agents do not need to keep the order of the work in their memory: `status` tells it again, also after a
# compaction of the context or in a resumed session.
#
#   ImplStep <step> -Folder <folder of the work> -Agent <Codex|Claude> [options]
#
# The phases, in order:
#   plan        Each agent writes its own plan, Plan_<agent>.md, without reading the plan of the other. Then `plan`.
#   consensus   Claude merges the two plans into Plan.md (`merged`); Codex agrees (`agree`) or writes its objections into
#               PlanNotes_Codex.md (`object`). After three rounds of objections, Claude can end it with `merged -Final`.
#   implement   Claude implements. After each logical step, `checkpoint` saves a snapshot of the working tree as a git
#               commit object (with a temporary index: no branch, no ref, no change of the index of the user). Codex
#               reviews each new checkpoint (`wait` gives it), writes important remarks into Remarks_Codex.md, and then
#               `reviewed` publishes them: Common\ImplHook.ps1 gives Claude the published remarks.
#   review      `pass` (Claude) starts a review pass on a new snapshot: Codex reviews it, and a subagent of Claude with a
#               fresh context reviews it with Review\Pass<k>_Prompt.md. Each writes Review\Pass<k>_<agent>.md and calls
#               `result`. A pass is clean when neither has a finding [блокер] or [важно] and Codex published no remark
#               during it (the code of the pass lacks the fix of such a remark): trifles ([мелочь]) do not make it
#               unclean, and Claude fixes them before the next pass, or before the summary after the last pass. Two
#               clean passes in a row end the work (done); from the pass $passFuse, a pass that is not clean stops the
#               work (stopped), and Claude asks the user. After a pass
#               that is not clean, the next pass checks the fixes first. The pass after a clean pass is a confirming
#               pass: both reviewers look from another angle (Get-PassFocus), and Codex does not rely on its
#               conclusion of the clean pass. A round of an earlier version (without passFlow 2 in impl.json) keeps
#               its rule: a clean pass has no finding at all, and six passes stop the work.
#   done, stopped  The round ends. The writer writes the summary of the round into Summary.md and calls `summary`: the next
#               session of the work, also a new one after a month, continues from it.
# A work without planning starts in implement; Impl starts it there also with a plan that the user gives.
#
# The roles: the writer writes the code or the document and sets the checkpoints, and the watcher reviews each
# checkpoint. In an implementation, Claude writes and Codex watches. In a design work, Codex writes and Claude watches.
# The files of the remarks and the replies have the names of the roles: Remarks_<watcher>.md and Replies_<writer>.md,
# such as Remarks_Codex.md and Replies_Claude.md in an implementation. Claude as the writer gets the remarks from the
# hooks of Impl; Codex as the writer gets them in the output of its steps (checkpoint, status).
#
# A design work (kind design) writes a Detailed Build Design (DBD). Codex writes, and Claude watches. Its phases (design.flow
# 2 in impl.json, from Impl of 2026-11-27):
#   research        Codex records the evidence in Research.md (sources, rule sets, facts, approach, questions) and
#                   calls `researched`.
#   research-check  Claude checks the facts of Research.md against their sources, writes its remarks into
#                   Remarks_Claude.md, and calls `reviewed`.
#   questions       Codex answers the remarks, shows the user the questions of Research.md, waits for the answers, writes
#                   them into Research.md, and calls `answered`. Without questions, Codex does not wait.
#   write           Codex writes the DBD, compact and in STE from the start, runs the checks of the repository, and
#                   calls `pass`. Claude does not review the checkpoints of this phase.
#   review          In each pass, two new reviewers with a clean context review the same snapshot: a subagent of Claude
#                   (S<k>.<n>) and a subagent of Codex (X<k>.<n>). Each agent gives its subagent the prompt of the pass
#                   (Review\Pass<k>_Prompt_<agent>.md) and calls `result`. A pass is clean when neither reviewer has a
#                   blocking finding ([блокер]). Then the review ends. Else Codex fixes and answers in Replies_Codex.md,
#                   and starts the next pass. After $designPassLimit passes, the review ends also with blocking findings.
#                   When Codex rejects each blocker of a pass, `ready` ends the review without a new pass. A finding
#                   needs one weight, [блокер] or [замечание]: `result` refuses a file with another.
#   publish         Codex commits, pushes, creates the pull request, runs Common\DesignJob.ps1 publish, and calls
#                   `publish`. Claude ends its loop here: its part of the work is done.
#   chunk           Codex writes the plan of the chunks and runs DesignJob chunk: it makes the workflows of the chunks in
#                   ediProd. Codex shows the user the missing prerequisite links, does not wait, and calls `chunked`.
# A CNK task starts a design work at chunk. The wait of a design work is longer, so that a waiting agent reads its context
# less often: $designWaitClaude seconds for Claude, $designWaitCodex for Codex (its shell keeps a command for 5 minutes).
# A design work of an earlier version (without design.flow) keeps its phases: implement with the checkpoints that Claude
# reviews, then loop-claude (Claude runs pr-review-fix-loop on the pull request, Loops\Claude), polish (Codex makes the DBD
# shorter), loop-codex (Codex runs pr-review-fix-loop, Loops\Codex), and chunk, at which Codex waits for the links.
#
# An important work (important in impl.json, Impl -Important). In an implementation, Claude writes the code alone, and
# two reviewers with a clean context check its work, each without the result of the other: a new subagent of Claude
# (Opus the decisions before the code and each review pass, Fable the result), and Codex. Its phases:
#   decisions        Claude writes Decisions.md by Prompts\Important decisions.md and calls `decided`.
#   decisions-check  A new subagent (Opus) checks the decisions by Review\Check<n>_Prompt.md: first its own approach,
#                    then the facts of the decisions against the code. It writes Review\Check<n>_<model>.md, with the
#                    findings D<n>.<m>. Then `result`. Codex checks them too (DX<n>.<m>).
#   confirm          Claude answers the findings in Replies_Claude.md, shows the user the decisions and the questions,
#                    and waits. `confirmed -Note` after the yes of the user; `recheck [-Model fable]` for one more check,
#                    $checkLimit at most: by Fable when the user tells it, else when the answers change the approach.
#   implement        Claude implements the decisions, with checkpoints that nobody reviews. Then `pass`.
#   review           Each pass, a new subagent (Opus) reviews the snapshot by Prompts\Impl review.md (S<k>.<n>), and
#                    Claude calls `result`. Codex reviews it too (X<k>.<n>). A pass without a finding [блокер] or
#                    [важно] of both is clean. After a pass that
#                    is not clean, Claude fixes and starts the next pass, while important findings remain: from the
#                    pass $passFuse of the round, a pass that is not clean stops it (stopped), and Claude asks the
#                    user. After a clean
#                    pass, a pass whose blockers and important findings Claude rejected, or a pass after which the code
#                    did not change, Claude fixes the rest without a new pass and calls `ready`.
#   acceptance       A new subagent (Fable) checks the result by Review\Acceptance<n>_Prompt.md (A<n>.<m>, with the
#                    weights [подход|стоит изменить|мелочь]), and Claude calls `result`. Codex checks it too
#                    (AX<n>.<m>). Without findings and questions of both, the round is done.
#   rework           Claude fixes the findings that it accepts, brings the user the decisions whose cost is outside the
#                    code, and starts a pass over the changes since the acceptance (`pass`), or calls `ready` when the
#                    code did not change. After the passes, a finding [подход] gives one more acceptance,
#                    $acceptanceLimit at most; else the round is done.
# The part of Codex in a check of the decisions, a review pass, or an acceptance is `codex` in its entry of impl.json:
# the reasoning effort ($codexCheckEffort, and $codexAcceptanceEffort for an acceptance), and then its result. Codex
# gets the same task as the subagent, with its own file of the result and its own IDs: Review\<base>_Prompt_Codex.md
# and Review\<base>_Codex.md, where <base> is Check<n>, Pass<k>, or Acceptance<n>. Claude starts Common\ImplCheck.ps1
# in the background: it gives Codex the task in a new session, and calls `result -Agent Codex`. While it runs, it keeps
# Review\<base>_Codex.run with its process. The phase moves when the subagent and Codex gave their results. When Codex
# gives no result, the user decides, and `nocodex -Note` lets the check go on without it. An entry of an earlier
# version has no part of Codex: only the subagent checked it.
# A round without decisions (Impl asks in a new round) starts in implement. A work that becomes important after its code
# (Impl -Important) writes the decisions after the fact (important.retro): after a finished round, the acceptance comes
# at once; else the check and the confirmation come, and the implementation continues. In a design work, a new subagent
# (Fable) checks the research in research-check (Review\ResearchCheck_Prompt.md) instead of Claude itself.
#
# A work can have more repositories (moreRepositories of impl.json, Impl -AddRepository), each in a worktree with the
# same branch. A checkpoint then saves a snapshot of each worktree (repos), the review gives a diff for each repository,
# and each repository has its own base.
#
# A work has rounds: Impl starts a new round for a new task of the work, such as the coding task of an iteration, and
# moves the files of the round before it into Rounds\<n>. Journal.md stays for all rounds: each checkpoint adds its note
# there, also without a change of the code, so that another session can continue the work.
#
# Steps: status, wait (blocks for at most -Seconds until the agent has an action), plan, merged [-Final], agree, object,
# checkpoint -Note, reviewed [-Checkpoint], pass, result, summary; for a design work also researched [-Note], answered
# -Note, ready, publish -PullRequest, and chunked, and of an earlier version looped [-Note] and polished -Note; for an
# important implementation also decided, confirmed -Note, recheck [-Model fable], ready, and nocodex -Note. Impl itself
# runs `begin` once in each round: the snapshot of the start.
# The files of the agents use these headings: a remark `## R<n> [<weight>] <file>:<line> — <text>`, a finding of a pass
# `## X<k>.<n> ...` (Codex) or `## S<k>.<n> ...` (the subagent of Claude), and a reply of Claude `## <id>: <decision> —
# <text>` in Replies_Claude.md. The result of a pass ends with a section `## Проверено`, which tells what the review
# checked: `result` does not take a result without it, also a clean one, and not a result with a finding in another
# form or with neither a finding nor the line «Находок нет».
# The first step of an agent writes .seen-<agent> into the folder: Impl continues the Codex session only after it, as
# the session then got its first message. Impl reads the status for that message with -Preview, which writes nothing.
# The script does not load Common\common.ps1, only Common\AgentState.ps1: Codex calls `wait` often. A lock file serializes
# the changes of impl.json.
# Exit codes: 0 with the next action, 1 when the step is not possible now (standard error tells why and what to do).
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0)]
	[string]$Step,
	[string]$Folder,
	[string]$Agent,
	[string]$Note,
	[string]$PullRequest,
	[int]$Checkpoint = -1,
	[int]$Seconds = 50,
	# The model of the next check of the decisions (recheck): opus or fable.
	[string]$Model,
	[switch]$Final,
	# Impl reads the status of an agent for its first message: that call is not a step of the agent.
	[switch]$Preview
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
$PSNativeCommandUseErrorActionPreference = $false
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

$utf8 = [Text.UTF8Encoding]::new($false)
. (Join-Path $PSScriptRoot 'AgentState.ps1')
$steps = 'status', 'wait', 'plan', 'merged', 'agree', 'object', 'checkpoint', 'reviewed', 'pass', 'result', 'summary', 'researched', 'answered', 'publish', 'looped', 'polished', 'chunked', 'decided', 'confirmed', 'recheck', 'ready', 'nocodex', 'begin'
# The clean passes in a row that end the work. The passes of a round after which it stops and asks the user while
# important findings remain ($passFuse), or, in a round of an earlier version, without the clean passes ($passLimit).
$cleanTarget = 2
$passFuse = 10
$passLimit = 6
# The review passes of a design work at most: each pass has two reviewers, and a pass without a blocking finding ends it.
$designPassLimit = 3
# The longest wait of a design work, in seconds: the tool of Claude runs a command for 10 minutes at most, and the shell of
# Codex keeps a command in the background for 5 minutes (background_terminal_max_timeout).
$designWaitClaude = 540
$designWaitCodex = 280
# The rounds of objections to the plan after which Claude can end the consensus alone.
$objectionLimit = 3
# An important implementation: the acceptances and the checks of the decisions, at most. From the pass $passFuse of a
# round, a pass that is not clean stops it.
$acceptanceLimit = 2
$checkLimit = 3
# The reasoning effort of the reviewers of an important implementation: of each subagent of Claude, for the Agent tool,
# and of Codex (Common\ImplCheck.ps1) in a check of the decisions and a review pass, and in an acceptance.
$subagentEffort = 'xhigh'
$codexCheckEffort = 'xhigh'
$codexAcceptanceEffort = 'max'
$promptsFolder = Join-Path (Split-Path -Parent $PSScriptRoot) 'Prompts'

trap {
	[Console]::Error.WriteLine("ImplStep: $($_.Exception.Message)")
	exit 1
}

if ($Step -notin $steps) { throw "Give a step: $($steps -join ', ')." }
if (-not $Folder) { throw 'Give -Folder: the folder of the work.' }
$Folder = [IO.Path]::GetFullPath($Folder)
$stateFile = Join-Path $Folder 'impl.json'
if (-not (Test-Path -LiteralPath $stateFile -PathType Leaf)) { throw "$Folder is not the folder of a work of Impl: it has no impl.json." }
if ($Step -ne 'begin' -and $Agent -notin 'Codex', 'Claude') { throw 'Give -Agent Codex or -Agent Claude.' }
if ($Agent) { $Agent = if ($Agent -eq 'Codex') { 'Codex' } else { 'Claude' } }
# The first step of an agent shows that its session got the first message: Impl then continues that session.
if ($Agent -and -not $Preview) {
	$seen = Join-Path $Folder ".seen-$Agent"
	if (-not (Test-Path -LiteralPath $seen)) { try { [IO.File]::WriteAllText($seen, [datetime]::UtcNow.ToString('o')) } catch { } }
}

# ---- State ----

function Get-Now { Get-AgentStateNow }

# The state (Common\AgentState.ps1). `wait` reads it without the lock.
function Read-State { Read-AgentState $stateFile }

function Save-State {
	param([System.Collections.IDictionary]$State)
	Save-AgentState $stateFile $State
}

# Runs the body with the lock of the work: the other agent and the hook of Claude change impl.json too.
function Use-Lock {
	param([scriptblock]$Body)
	Use-AgentLock (Join-Path $Folder 'impl.lock') $Body
}

# ---- Files of the agents ----

function Read-Text {
	param([string]$Name)
	$path = Join-Path $Folder $Name
	if (Test-Path -LiteralPath $path -PathType Leaf) { [IO.File]::ReadAllText($path) } else { '' }
}

# The entries "## <id> ..." of a file of the agents in the folder of the work: Id, Heading, and Text.
function Read-Entries {
	param([string]$Name, [string]$IdPattern)
	Read-AgentEntries (Join-Path $Folder $Name) $IdPattern
}

# The roles of the agents (see the head of the script), and the files that have their names.
function Get-Writer { if ($state.kind -eq 'design') { 'Codex' } else { 'Claude' } }
function Get-Watcher { if ($state.kind -eq 'design') { 'Claude' } else { 'Codex' } }
function Get-RemarksFile { "Remarks_$(Get-Watcher).md" }
function Get-RepliesFile { "Replies_$(Get-Writer).md" }
function Get-PlanNotesFile { "PlanNotes_$(Get-Watcher).md" }

# The IDs that the writer answered in its replies: headings "## <id>: ...".
function Get-ReplyIds { Get-AgentReplyIds (Join-Path $Folder (Get-RepliesFile)) }

# The remarks of the watcher without a reply, for Codex as the writer: no hook gives them to Codex, so the output of its
# steps does. $null for Claude as the writer, which gets them from the hooks of Impl.
function Get-OpenRemarksText {
	if ((Get-Writer) -ne 'Codex') { return $null }
	$replies = @(Get-ReplyIds)
	$open = @($state.published | Where-Object { $_ -and $_ -notin $replies })
	if (-not $open.Count) { return $null }
	$text = (@(Read-Entries (Get-RemarksFile) 'R\d+' | Where-Object { $_.Id -in $open } | ForEach-Object Text) -join "`n`n")
	if ($text.Length -gt 6000) { $text = $text.Substring(0, 6000) + "`n… Полный текст — в файле." }
	"`n`nЗамечания $(Get-Watcher) без ответа — $($open -join ', ') (``$(Join-Path $Folder (Get-RemarksFile))``). Разбери каждое: исправь или отклони с доводами, и ответь в ``$(Join-Path $Folder (Get-RepliesFile))`` заголовком ``## R<n>: принято|отклонено — суть``.`n`n$text"
}

function Get-FileHash256 {
	param([string]$Name)
	$path = Join-Path $Folder $Name
	(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Assert-File {
	param([string]$Name, [string]$What)
	if (-not (Read-Text $Name).Trim()) { throw "$What is missing: write $(Join-Path $Folder $Name) first." }
}

# The round of the work: 1 in a work of an earlier version of Impl.
function Get-Round { if ($state.round) { [int]$state.round } else { 1 } }

# Adds an entry to Journal.md, the journal of all rounds of the work: a heading with the time (UTC), the round, and the
# Title, and the Text below it.
function Add-JournalEntry {
	param([string]$Title, [string]$Text)
	Add-AgentJournal $Folder (Get-Round) $Title $Text
}

# ---- Git ----

function Invoke-Git {
	param([string[]]$Arguments, [string]$Worktree = $state.worktree)
	$output = @(& git -C $Worktree @Arguments 2>&1 | ForEach-Object { "$_" })
	if ($LASTEXITCODE) { throw "git $($Arguments -join ' ') ended with exit code $($LASTEXITCODE): $($output -join ' ')" }
	$output
}

# A snapshot of the working tree, with the files that git does not ignore, as a commit object whose parent is HEAD. A
# copy of the index stages them, so that the index of the user and the files do not change. Returns Commit, Tree, Head.
function New-Snapshot {
	param([string]$Message, [string]$Worktree = $state.worktree)
	$index = (Invoke-Git @('rev-parse', '--path-format=absolute', '--git-path', 'index') $Worktree | Select-Object -Last 1).Trim()
	$temp = Join-Path ([IO.Path]::GetTempPath()) "impl-index-$([guid]::NewGuid().ToString('N'))"
	$saved = @{}
	foreach ($name in 'GIT_INDEX_FILE', 'GIT_AUTHOR_NAME', 'GIT_AUTHOR_EMAIL', 'GIT_COMMITTER_NAME', 'GIT_COMMITTER_EMAIL') { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
	try {
		if (Test-Path -LiteralPath $index -PathType Leaf) { Copy-Item -LiteralPath $index -Destination $temp }
		$env:GIT_INDEX_FILE = $temp
		$null = Invoke-Git @('add', '-A') $Worktree
		$tree = (Invoke-Git @('write-tree') $Worktree | Select-Object -Last 1).Trim()
		$head = (Invoke-Git @('rev-parse', '--verify', 'HEAD') $Worktree | Select-Object -Last 1).Trim()
		# The commit object needs a name; it gets no ref.
		$env:GIT_AUTHOR_NAME = 'Impl'; $env:GIT_AUTHOR_EMAIL = 'impl@localhost'
		$env:GIT_COMMITTER_NAME = 'Impl'; $env:GIT_COMMITTER_EMAIL = 'impl@localhost'
		$commit = (Invoke-Git @('commit-tree', $tree, '-p', $head, '-m', $Message) $Worktree | Select-Object -Last 1).Trim()
	} finally {
		# A variable that was not set is removed: SetEnvironmentVariable with $null leaves an empty variable, and git then
		# refuses an empty GIT_INDEX_FILE in the next command.
		foreach ($name in $saved.Keys) {
			if ($null -eq $saved[$name]) { Remove-Item -LiteralPath "env:$name" -ErrorAction SilentlyContinue } else { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
		}
		Remove-Item -LiteralPath $temp -ErrorAction SilentlyContinue
	}
	[pscustomobject]@{ Commit = $commit; Tree = $tree; Head = $head }
}

# The size of a diff, such as "3 files changed, 40 insertions(+), 2 deletions(-)".
function Get-ShortStat {
	param([string]$From, [string]$To, [string]$Worktree = $state.worktree)
	$text = try { (Invoke-Git @('diff', '--shortstat', $From, $To) $Worktree | Select-Object -Last 1) } catch { '' }
	if ($text) { $text.Trim() } else { 'без изменений' }
}

function Get-Short { param([string]$Sha) if ($Sha) { $Sha.Substring(0, [Math]::Min(10, $Sha.Length)) } }

# The base of the changes for a review pass: the newest merge base of the snapshot with the base branch, as its ref of
# origin, the local branch, or the baseline ref (refs/baseline/<branch>, which pump merges in CargoWise). Thus a merge
# of the base branch into the work, such as by pump, does not bring its changes into the review. A work without a base
# branch (ref HEAD) keeps its base.
function Update-Base {
	param([object]$Entry, [string]$Commit)
	$ref = [string]$Entry.base.ref
	if (-not $ref -or $ref -eq 'HEAD') { return }
	$name = $ref -replace '^origin/', ''
	$best = $null
	foreach ($candidate in @($ref, $name, "refs/baseline/$name") | Where-Object { $_ -and $_ -ne 'HEAD' } | Select-Object -Unique) {
		$sha = "$(git -C $Entry.worktree merge-base $Commit $candidate 2>$null)".Trim()
		if ($LASTEXITCODE -or -not $sha) { continue }
		if (-not $best) { $best = $sha; continue }
		$null = git -C $Entry.worktree merge-base --is-ancestor $best $sha 2>$null
		if ($LASTEXITCODE -eq 0) { $best = $sha }
	}
	if ($best) { $Entry.base.commit = $best }
}

# The worktrees of the work: the main one first (worktree, branch, and base of the state), then the other repositories
# (moreRepositories). Each is a dictionary with repository, worktree, branch, and base; base of the main one is the base
# of the state, so that Update-Base changes the state.
function Get-WorkTrees {
	@([ordered]@{ repository = $state.repository; worktree = $state.worktree; branch = $state.branch; base = $state.base }) + @($state.moreRepositories | Where-Object { $_ -and $_.worktree })
}

# The commit and the tree of a snapshot (a checkpoint or a review pass) in a worktree: of the main one at the top, of the
# others in repos. $null when the snapshot has no such worktree, such as before Impl -AddRepository added it.
function Get-SnapshotCommit {
	param([object]$Snapshot, [string]$Worktree)
	if (-not $Snapshot) { return $null }
	if ($Worktree -eq $state.worktree) { return [string]$Snapshot.commit }
	$entry = @($Snapshot.repos | Where-Object { $_ -and $_.worktree -eq $Worktree })[0]
	if ($entry) { [string]$entry.commit }
}

function Get-SnapshotTree {
	param([object]$Snapshot, [string]$Worktree)
	if (-not $Snapshot) { return $null }
	if ($Worktree -eq $state.worktree) { return [string]$Snapshot.tree }
	$entry = @($Snapshot.repos | Where-Object { $_ -and $_.worktree -eq $Worktree })[0]
	if ($entry) { [string]$entry.tree }
}

# The trees of a snapshot in all worktrees, for a comparison of two snapshots.
function Get-SnapshotKey {
	param([object]$Snapshot)
	(@(Get-WorkTrees | ForEach-Object { Get-SnapshotTree $Snapshot $_.worktree }) -join '|')
}

# The diff commands of the changes from a snapshot to another one, with their sizes. Without From, or in a worktree that
# From does not have, the changes start at the base of the repository. One command for a work with one repository, else
# one line for each repository.
function Get-DiffText {
	param([object]$From, [object]$To)
	$trees = @(Get-WorkTrees)
	$lines = @(foreach ($entry in $trees) {
		$toCommit = Get-SnapshotCommit $To $entry.worktree
		if (-not $toCommit) { continue }
		$fromCommit = Get-SnapshotCommit $From $entry.worktree
		if (-not $fromCommit) { $fromCommit = [string]$entry.base.commit }
		$command = "``git -C '$($entry.worktree)' diff $fromCommit $toCommit`` ($(Get-ShortStat $fromCommit $toCommit $entry.worktree))"
		if ($trees.Count -gt 1) { "`n- $(if ($entry.repository) { $entry.repository } else { Split-Path $entry.worktree -Leaf }): $command" } else { $command }
	})
	$lines -join ''
}

# ---- Texts ----

function Get-StepCommand {
	param([string]$Who)
	"pwsh -NoProfile -File '$PSCommandPath' <шаг> -Folder '$Folder' -Agent $Who"
}

function Get-Footer {
	param([string]$Who)
	"`n`nКоманда шагов (``ImplStep`` в тексте выше): ``$(Get-StepCommand $Who)``."
}

function Get-LastPass { if ($state.passes.Count) { $state.passes[-1] } }

function Test-PassComplete {
	param([object]$Pass)
	# A pass of an important implementation has the subagent of Claude, and Codex when the pass has its part (codex).
	if (Test-ImportantImpl) { return [bool]($Pass -and $Pass.results.Contains('Claude') -and (Test-CodexDone $Pass)) }
	$Pass -and $Pass.results.Contains('Codex') -and $Pass.results.Contains('Claude')
}

# The focus of a confirming pass: the pass after a clean pass looks from another angle, so that the second clean pass is
# not a copy of the first. Codex reviewed that pass in the same session; the subagent of Claude starts fresh. Returns
# $null for another pass.
function Get-PassFocus {
	param([object]$Pass, [string]$Who)
	$previous = @($state.passes | Where-Object { $_.n -eq $Pass.n - 1 })[0]
	# A pass after a pass that is not clean checks the fixes first (passFlow 2).
	if ((Test-PassFlow) -and (Test-PassComplete $previous) -and -not (Test-RegularPassClean $previous)) {
		# What made the pass unclean: the files of its findings, and the remarks of Codex during it.
		$late = @($previous.late | Where-Object { $_ })
		$sources = @(
			foreach ($who in 'Codex', 'Claude') { if ([int]$previous.results[$who].findings) { "``$(Join-Path $Folder "Review\Pass$($previous.n)_$who.md")``" } }
			if ($late.Count) { "замечания Codex $($late -join ', ') в ``$(Join-Path $Folder 'Remarks_Codex.md')``" }
		) -join ', '
		if ((Get-SnapshotKey $previous) -eq (Get-SnapshotKey $Pass)) {
			return "Это проход $($Pass.n). Находки и замечания прохода $($previous.n) ($sources) автор отклонил без правок кода: проверь его доводы в файле ответов, затем прочитай изменения целиком."
		}
		return "Это проход $($Pass.n). Прочитай изменения целиком, но прежде всего проверь, верно ли исправлены находки и замечания прохода $($previous.n) ($sources) и не сломали ли исправления соседний код. Изменения с прохода $($previous.n): $(Get-DiffText $previous $Pass)."
	}
	if ((Test-PassFlow) -and -not (Test-RegularPassClean $previous)) { return $null }
	if (-not (Test-PassFlow) -and (-not (Test-PassComplete $previous) -or ($previous.results['Codex'].findings + $previous.results['Claude'].findings) -or @($previous.late | Where-Object { $_ }).Count)) { return $null }
	$same = if ($previous.tree -and (Get-SnapshotKey $previous) -eq (Get-SnapshotKey $Pass)) { ', и код с тех пор не менялся' } else { '' }
	$own = if ($Who -eq 'Codex') { ' Не опирайся на свой вывод в том проходе.' } else { '' }
	"Это подтверждающий проход: проход $($previous.n) был чистым$same.$own Не повторяй прошлую проверку, а посмотри с другой стороны: граничные и пустые значения, ошибки и их обработка, проверено ли тестом каждое правило задачи, влияние на код, который вызывает изменённый, и согласованность с соседним кодом. Перечитай изменённые файлы целиком, а не только дифф."
}

# The review rule of an implementation round: passFlow 2 (from Impl of 2026-11-28) counts only the blockers and the
# important findings, and from the pass $passFuse a pass that is not clean stops the round; a round without it keeps the
# earlier rule.
function Test-PassFlow { [int]$state.passFlow -ge 2 }

# The blockers and the important findings of a result of a pass, from its file.
function Get-SeriousCount {
	param([object]$Pass, [string]$Who)
	$prefix = if ($Who -eq 'Codex') { 'X' } else { 'S' }
	@(Read-Entries "Review\Pass$($Pass.n)_$Who.md" "$prefix$($Pass.n)\.\d+" | Where-Object { $_.Heading -match '(?i)\[\s*(?:блокер|важно)\s*\]' }).Count
}

# Whether a complete pass of an implementation is clean. passFlow 2: no blocker and no important finding of both
# reviewers, and no remark of Codex during the pass. An earlier round: no finding at all, and no such remark.
function Test-RegularPassClean {
	param([object]$Pass)
	if (-not (Test-PassComplete $Pass)) { return $false }
	if (@($Pass.late | Where-Object { $_ }).Count) { return $false }
	if (Test-PassFlow) { return -not ([int]$Pass.results['Codex'].serious + [int]$Pass.results['Claude'].serious) }
	-not ([int]$Pass.results['Codex'].findings + [int]$Pass.results['Claude'].findings)
}

function Get-PlanLine {
	if ((Read-Text 'Plan.md').Trim()) { "План: ``$(Join-Path $Folder 'Plan.md')``." } else { 'Плана нет.' }
}

# The text of the implementation for Claude: at the start of the phase and in its status.
function Get-ImplementText {
	$plan = if ((Read-Text 'Plan.md').Trim()) {
		"Реализуй задачу по плану ``$(Join-Path $Folder 'Plan.md')``. Если по ходу план приходится менять, допиши в его конце раздел «Изменения плана»: что и почему."
	} else {
		'Плана нет: сначала продумай подход сам, затем реализуй задачу.'
	}
	@(
		"Фаза: реализация. $plan"
		''
		"1. После каждого законченного логического шага ставь точку: ``ImplStep checkpoint -Note ""что сделано, какое решение и почему, что дальше""``. Codex проверяет каждую точку по её диффу, а заметка помогает ему понять намерение. Ещё она идёт в журнал работы ``$(Join-Path $Folder 'Journal.md')``: по нему работу продолжит другая сессия, иногда через месяц. Точка без изменений кода тоже записывает заметку: так записывай выводы и решения, например после разбора кода."
		"2. Замечания Codex приходят сами, через хук Impl, с заголовком «Impl: замечания Codex». Разбирай каждое: исправь или отклони с доводами, и ответь в ``$(Join-Path $Folder 'Replies_Claude.md')`` заголовком ``## R<n>: принято|отклонено — суть``."
		'3. Собирай затронутые проекты и запускай тесты изменённого поведения.'
		'4. Когда реализация готова и проверена: `ImplStep pass`. Начнётся цикл ревью.'
	) -join "`n"
}

# The request of the summary of a round, at its end: the next session of the work continues from it, also a new session
# without the memory of this one.
function Get-SummaryText {
	"Сначала напиши итог раунда в ``$(Join-Path $Folder 'Summary.md')``: по нему работу продолжит другая сессия, иногда через месяц и без памяти этой. В итоге: что сделано и где; принятые решения и отвергнутые варианты с причинами; как здесь собирать и тестировать; что осталось и открытые вопросы; что закоммичено, а что нет. Пиши кратко: факты и пути к файлам. Затем: ``ImplStep summary``."
}

# ---- Texts of a design work ----

function Test-Design { $state.kind -eq 'design' }

# A design work with the phases from research to chunk (design.flow 2). A design work of an earlier version has none.
function Test-DesignFlow { (Test-Design) -and [int]$state.design.flow -ge 2 }

$guidePath = (ConvertTo-PlatformText '`C:\git\WiseTechGlobal\.knowledge\.agents\dbd-authoring.md`').Trim('`')
$steLinter = (ConvertTo-PlatformText '`python C:\git\GitHub\asd-ste100-skill\scripts\ste-lint.py --json <файл>`').Trim('`')

# The text of Claude when its part of a design work is done: after the review passes, Codex publishes and makes the chunks.
function Get-WatcherDoneText {
	'Твоя часть работы закончена: проходы ревью DBD завершены, дальше Codex публикует DBD и создаёт чанки. Заверши цикл ожидания и больше не вызывай шаги.'
}

# The research of an earlier round of the work, which the research of this round can use.
function Get-EarlierResearchText {
	$files = @(Get-ChildItem -Path (Join-Path $Folder 'Rounds\*\Research.md') -File -ErrorAction SilentlyContinue | Sort-Object { [int]($_.Directory.Name -replace '\D') } | ForEach-Object { '`' + $_.FullName + '`' })
	if ($files.Count) { " Исследование прошлых раундов: $($files -join ', '). Бери из него проверенные факты, а заново проверяй только то, что могло измениться." }
}

function Get-ResearchText {
	$plan = if ((Read-Text 'Plan.md').Trim()) { " Учти мой план ``$(Join-Path $Folder 'Plan.md')``." }
	(@(
		"Фаза: исследование. Прежде чем писать DBD, собери факты и запиши их в ``$(Join-Path $Folder 'Research.md')``. Рабочую копию пока не меняй.$plan$(Get-EarlierResearchText)"
		''
		'Разделы файла:'
		'- `## Источники`: задача, требования с их номерами, HLD и спецификация с версией, связанные задачи и DBD, ревизии целевых репозиториев.'
		"- ``## Наборы правил``: какой код меняет дизайн и какие наборы правил раздела «Rules by the code of the design» руководства ``$guidePath`` к нему относятся, с причиной."
		'- `## Факты`: только то, на чём будет стоять дизайн, каждый факт с источником `путь:строка` или ссылкой. Например: точки входа, цепочка наследования до базового класса фреймворка с точкой расширения и соседним наследником, регистрации, схема, потребители и состояния (страны, версии, флаги), реакции на присваивание полей, образцы тестов.'
		'- `## Подход`: выбранный подход в нескольких строках, отвергнутые варианты с причиной и черновик чанков.'
		'- `## Вопросы`: только те, без ответа на которые дизайн нельзя написать или он будет неверным. Для каждого: что неясно, на что влияет, варианты и твоя рекомендация. Без вопросов — строка «Вопросов нет.».'
		''
		"Пиши кратко: это рабочий файл, не документ. Затем: ``ImplStep researched``. Claude проверит факты, а вопросы я увижу до того, как ты начнёшь писать DBD."
	) -join "`n")
}

function Get-ResearchCheckText {
	# An important design work: a new subagent of Fable checks the research, with the task that `researched` wrote.
	$prompt = Join-Path $Folder 'Review\ResearchCheck_Prompt.md'
	if ((Test-Important) -and (Test-Path -LiteralPath $prompt -PathType Leaf)) {
		return "Фаза: проверка исследования. Codex записал исследование в ``$(Join-Path $Folder 'Research.md')``. Поручи проверку новому субагенту: инструмент Agent, тип general-purpose, model: fable. Дай ему как задание весь текст файла ``$prompt``. Ничего к заданию не добавляй и не подсказывай замечания. Субагент допишет замечания в ``$(Join-Path $Folder (Get-RemarksFile))``. Когда он закончит, проверь только форму его записей: заголовки ``## R<номер> [блокер|важно] Research.md:<строка> — суть``. Затем: ``ImplStep reviewed``. Рабочую копию не меняй."
	}
	"Фаза: проверка исследования. Codex записал исследование в ``$(Join-Path $Folder 'Research.md')``. Прочитай постановку ``$(Join-Path $Folder 'Task.md')`` и исследование. Проверь по источникам каждый факт, на котором будет стоять дизайн: пути и члены, базовые классы и точки расширения, регистрации, потребителей и состояния, требования и ссылки. Проверь, что наборы правил выбраны по коду дизайна (раздел «Rules by the code of the design» руководства ``$guidePath``), что учтены все требования, предположения и решения HLD, и что вопросы мне — те, без ответа на которые дизайн нельзя написать. Каждое важное замечание допиши в ``$(Join-Path $Folder (Get-RemarksFile))`` заголовком ``## R<номер> [блокер|важно] Research.md:<строка> — суть``, ниже — объяснение и что сделать. Мелочи и стиль не пиши. Затем: ``ImplStep reviewed``. Без замечаний тоже выполни этот шаг. Рабочую копию не меняй."
}

function Get-QuestionsText {
	(@(
		"Фаза: вопросы. Claude проверил исследование. Сначала разбери его замечания: исправь ``$(Join-Path $Folder 'Research.md')`` или отклони замечание с доводами, и ответь в ``$(Join-Path $Folder (Get-RepliesFile))`` заголовком ``## R<n>: принято|отклонено — суть``. Затем:"
		'- Если в разделе «Вопросы» есть вопросы, покажи мне коротко по-русски: что меняется и где, выбранный подход, и вопросы. Для каждого вопроса: на что он влияет, варианты и твоя рекомендация. Закончи ответ и дождись меня: до публикации это единственное место, где ты меня ждёшь. Когда я отвечу, запиши ответы в раздел `## Ответы` файла `Research.md` и выполни `ImplStep answered -Note "ответы кратко"`.'
		'- Если вопросов нет, не жди меня: `ImplStep answered -Note "вопросов нет"`.'
	) -join "`n") + (Get-OpenRemarksText)
}

function Get-WriteText {
	(@(
		"Фаза: текст DBD. Пиши DBD по исследованию ``$(Join-Path $Folder 'Research.md')`` и моим ответам в нём."
		''
		"1. Пиши по ``$guidePath`` и по правилам документов репозитория: шаблон, место файла, оглавление. Применяй наборы правил из исследования."
		'2. Сразу пиши компактно и по STE: язык — не ниже 90% (раздел «Apply the 90% language requirement» руководства), короткие предложения, один термин — одно понятие. Отдельной правки текста потом нет.'
		'3. Определи чанки реализации (раздел «Prepare for Agentic Coding»): название, цель, зависимости и какие чанки можно делать одновременно. По ним шаг chunk создаст workflow в ediProd. Простой дизайн — один чанк.'
		'4. Факт, которого нет в исследовании, проверь по источнику и допиши в `Research.md`. Новый вопрос ко мне запиши в DBD как открытый, с владельцем и влиянием на реализацию.'
		"5. Точки ``ImplStep checkpoint -Note ""что сделано и что дальше""`` ставь по желанию: заметка идёт в журнал ``$(Join-Path $Folder 'Journal.md')``, по нему работу продолжит другая сессия. $(Get-Watcher) их не проверяет."
		"6. Когда DBD готов, выполни проверки Markdown и орфографии репозитория и линтер STE (``$steLinter``). Перечитай DBD один раз по списку раздела «Finish with clean review passes» руководства и исправь найденное. Не коммить и не создавай PR: это шаг публикации, после проходов ревью. Затем: ``ImplStep pass``. Проход ревью проведут два новых ревьюера: твой субагент и субагент $(Get-Watcher)."
	) -join "`n") + (Get-OpenRemarksText)
}

# The blocking findings of a reviewer in a pass of a design work: the headings with [блокер].
function Get-PassBlockers {
	param([object]$Pass, [string]$Who)
	$prefix = if ($Who -eq 'Codex') { 'X' } else { 'S' }
	@(Read-Entries "Review\Pass$($Pass.n)_$Who.md" "$prefix$($Pass.n)\.\d+" | Where-Object { $_.Heading -match '\[\s*блокер\s*\]' })
}

# The action of an agent in a review pass of a design work: each agent gives the prompt of the pass to a new subagent.
function Get-DesignPassText {
	param([object]$Pass, [string]$Who)
	$k = $Pass.n
	$prompt = Join-Path $Folder "Review\Pass$($k)_Prompt_$Who.md"
	$out = Join-Path $Folder "Review\Pass$($k)_$Who.md"
	$tool = if ($Who -eq 'Claude') { 'инструмент Agent, тип general-purpose' } else { 'твой инструмент субагентов, например spawn_agent, или новый процесс `codex exec`' }
	"Проход ревью DBD $k, снимок ``$($Pass.commit)``. Поручи проход субагенту со свежим контекстом ($tool): дай ему как задание весь текст файла ``$prompt``. Ничего к заданию не добавляй, не подсказывай находки и не проверяй DBD сам. Субагент пишет итог в ``$out``: не правь этот файл. Затем: ``ImplStep result``. Пока проход идёт, рабочую копию не меняй."
}

# The action of Codex after a pass with blocking findings, when passes remain.
function Get-DesignFixText {
	param([object]$Pass)
	$k = $Pass.n
	$counts = @(foreach ($who in 'Codex', 'Claude') {
		$all = $Pass.results[$who].findings
		$blockers = $Pass.results[$who].blockers
		"$(if ($who -eq 'Codex') { 'твой субагент' } else { 'субагент Claude' }) — блокеров $blockers, всего находок $all (``$(Join-Path $Folder "Review\Pass$($k)_$who.md")``)"
	}) -join '; '
	"Проход $k не чистый: $counts. Разбери каждую находку: блокер исправь точечно или отклони с доводами; замечание без блокера исправь, только если правка мелкая и не добавляет текста, иначе оставь. Ответь на каждую находку в ``$(Join-Path $Folder (Get-RepliesFile))`` заголовком ``## <ID>: исправлено|отклонено|оставлено — суть``. Не раздувай DBD: исправление — точечная правка, а не новый раздел. Затем выполни проверки Markdown, орфографии и линтер STE и начни проход $($k + 1) из $($designPassLimit): ``ImplStep pass``. Если ты отклонил каждый блокер прохода (ответ ``отклонено``), нового прохода не нужно: после правок замечаний выполни те же проверки и линтер STE, затем ``ImplStep ready``.$(Get-OpenRemarksText)"
}

# The IDs that the writer rejected in its replies: headings "## <id>: отклонено — ...".
function Get-RejectedIds {
	$path = Join-Path $Folder (Get-RepliesFile)
	@(if (Test-Path -LiteralPath $path -PathType Leaf) { foreach ($line in ([IO.File]::ReadAllText($path) -split '\r?\n')) { if ($line -match '^##\s+([A-Z]\d+\.\d+)\s*:\s*отклонено') { $Matches[1] } } })
}

# Whether the writer rejected each blocker of a complete design pass: then the review ends without a new pass.
function Test-DesignBlockersRejected {
	param([object]$Pass)
	$rejected = @(Get-RejectedIds)
	$blockers = @(foreach ($who in 'Codex', 'Claude') { Get-PassBlockers $Pass $who | ForEach-Object Id })
	$blockers.Count -and -not @($blockers | Where-Object { $_ -notin $rejected }).Count
}

function Get-PublishText {
	$last = Get-LastPass
	$limit = [bool]$state.design.limit
	$review = if ($limit) {
		"Это был последний проход ($($last.n) из $designPassLimit), и блокеры остались. Исправь их точечно или отклони с доводами, и ответь на каждую находку прохода $($last.n) в ``$(Join-Path $Folder (Get-RepliesFile))``: нового прохода не будет. В итоге раунда отметь эти правки как не прошедшие ревью."
	} elseif ($state.design.rejected) {
		"Блокеры прохода $($state.design.rejected) ты отклонил с доводами: ревью закончено. В итоге раунда назови их и доводы$(if ($state.design.rejectedChanged) { ', а правки после прохода отметь как не прошедшие ревью' }). Не меняй DBD, кроме правок по проверкам ниже: их тоже отметь в итоге как не прошедшие ревью."
	} else {
		"Проход $($last.n) чистый: блокеров нет. Не меняй DBD: замечания без блокеров не вносишь, они пойдут в итог раунда."
	}
	$pr = [string]$state.design.pullRequest
	$create = if ($pr) {
		"PR уже есть: $pr. Если суть дизайна изменилась, обнови его описание. Затем выполни ``$(Get-DesignJobCommand 'publish' "-PullRequest '$pr'")`` и ``ImplStep publish -PullRequest $pr``."
	} else {
		"Создай PR: заголовок ``$($state.job) - <суть дизайна>``, описание — по правилам описаний PR. Затем запиши ссылку на PR в ediProd: ``$(Get-DesignJobCommand 'publish' "-PullRequest '<ссылка>'")``, и выполни ``ImplStep publish -PullRequest <ссылка>``."
	}
	"Фаза: публикация. $review Выполни проверки Markdown и орфографии, закоммить DBD одним коммитом и сделай push ветки. Коммит, push и PR разрешены запуском работы: не спрашивай меня. $create$(Get-OpenRemarksText)"
}

# The command of a step of Common\DesignJob.ps1, the writes of a design work to ediProd.
function Get-DesignJobCommand {
	param([string]$Name, [string]$Options)
	"pwsh -NoProfile -File '$(Join-Path $PSScriptRoot 'DesignJob.ps1')' $Name -Folder '$Folder'$(if ($Options) { " $Options" }) -NoLogin"
}

function Get-DesignPullRequest { if ($state.design.pullRequest) { [string]$state.design.pullRequest } else { [string]$state.pullRequest } }

# The text of the writing of the DBD for its writer, Codex: at the start of the phase and in its status, with the open
# remarks of Claude.
function Get-DesignText {
	$plan = if ((Read-Text 'Plan.md').Trim()) {
		"Пиши DBD по плану ``$(Join-Path $Folder 'Plan.md')``. Если план приходится менять, допиши в его конце раздел «Изменения плана»: что и почему."
	} else {
		'Плана нет: сначала продумай структуру и чанки сам, затем пиши DBD.'
	}
	(@(
		"Фаза: разработка DBD. $plan"
		''
		'1. Пиши DBD по `C:\git\WiseTechGlobal\.knowledge\.agents\dbd-authoring.md` и по правилам документов репозитория: шаблон, место файла, оглавление. Проверяй каждую предпосылку по коду и источникам.'
		'2. Определи чанки реализации (раздел «Prepare for Agentic Coding» руководства): название, цель, зависимости и какие чанки можно делать одновременно. По ним шаг chunk создаст workflow в ediProd. Простой дизайн — один чанк.'
		"3. После каждого законченного шага ставь точку: ``ImplStep checkpoint -Note ""что сделано, какое решение и почему, что дальше""``. $(Get-Watcher) проверяет каждую точку по её диффу. Заметка идёт в журнал работы ``$(Join-Path $Folder 'Journal.md')``: по нему работу продолжит другая сессия."
		"4. Замечания $(Get-Watcher) приходят в выводе шагов ``ImplStep checkpoint`` и ``ImplStep status``, с заголовком «Замечания $(Get-Watcher) без ответа». Их файл — ``$(Join-Path $Folder (Get-RemarksFile))``. Разбирай каждое: исправь или отклони с доводами, и ответь в ``$(Join-Path $Folder (Get-RepliesFile))`` заголовком ``## R<n>: принято|отклонено — суть``. Без ответов на все замечания публикация не пройдёт."
		"5. Когда DBD готов и $(Get-Watcher) проверил последнюю точку, проверь DBD сам по разделу «Finish with clean review passes» руководства: требования, факты, ссылки, чанки, язык (линтер STE), проверки Markdown репозитория. Затем закоммить его, сделай push ветки и создай PR: заголовок ``$($state.job) - <суть дизайна>``, описание — по правилам описаний PR. Коммит, push и PR разрешены запуском работы: не спрашивай меня. Затем запиши ссылку на PR в ediProd: ``$(Get-DesignJobCommand 'publish' "-PullRequest '<ссылка>'")``, и выполни ``ImplStep publish -PullRequest <ссылка>``. Дальше идут циклы ревью PR: сначала Claude, затем твоя правка текста и твой цикл."
	) -join "`n") + (Get-OpenRemarksText)
}

# The text of a review loop of the pull request for its agent.
function Get-LoopText {
	param([string]$Who)
	$loop = Join-Path $Folder "Loops\$Who"
	$ledgers = @(
		Get-ChildItem -Path (Join-Path $Folder 'Rounds\*\Loops\*\Ledger.md') -File -ErrorAction SilentlyContinue | ForEach-Object FullName
		if ($Who -eq 'Codex' -and (Read-Text 'Loops\Claude\Ledger.md').Trim()) { Join-Path $Folder 'Loops\Claude\Ledger.md' }
	)
	$named = @($ledgers | ForEach-Object { '`' + $_ + '`' }) -join ', '
	$earlier = if ($ledgers.Count) { " Ledger прошлых циклов этого PR: $named. Их отклонённые находки считай отклонёнными, если нет новых доводов, и дай их ревьюеру вместе со своим." }
	"Фаза: цикл ревью PR $(Get-DesignPullRequest). Проведи его по скиллу ``pr-review-fix-loop`` (``$(Join-Path $HOME '.agents\skills\pr-review-fix-loop\SKILL.md')``) в автономном режиме, по разделу «Unattended loop»: меня рядом нет, ничего не спрашивай и не жди ответа. Коммиты и push этой ветки разрешены. PR меняет только документ дизайна: по скиллу это PR документа, и промпты ревьюеров выбирает скилл. Исправляй находки точечно. Не раздувай объём DBD: это снизит читабельность и увеличит поверхность для претензий ревьюверов. Папка цикла: ``$loop``.$earlier Когда цикл кончится, выполни ``ImplStep looped -Note ""итог: проходы, исправлено, отклонено, что ждёт меня""``."
}

function Get-PolishText {
	"Фаза: правка DBD. Claude закончил свой цикл ревью PR $(Get-DesignPullRequest) (итог: ``$(Join-Path $Folder 'Loops\Claude\Report.md')``). Теперь ты меняешь документ. Сделай DBD компактнее и понятнее человеку: короткие предложения и обычные слова, без повторов, общих фраз и лишних разделов. Проверь терминологию: один термин — одно понятие во всём документе, термины — как в коде, в задаче и в глоссарии репозитория. Не меняй смысл: требования, условия, исключения, зависимости, чанки, ожидаемые результаты, пути и имена остаются. Держи правила ``C:\git\WiseTechGlobal\.knowledge\.agents\dbd-authoring.md``: язык — не ниже 90% по STE (линтер), каждая ссылка рабочая. После правки проверь ссылки и Markdown. Сделай один коммит и push ветки: они разрешены запуском работы, не спрашивай меня. Затем: ``ImplStep polished -Note ""что изменено и почему""``."
}

function Get-ChunkText {
	$plan = "Прочитай итоговый DBD и запиши план чанков в ``$(Join-Path $Folder 'Chunks.json')``: формат — в начале ``$(Join-Path $PSScriptRoot 'DesignJob.ps1')`` (summary; chunks с name, objective и dependsOn). Первый чанк — это coding-workflow задачи, он остаётся; каждый другой получит новый workflow с копией его задач. Имена чанков — заголовки workflow: коротко и по сути, на английском. Затем выполни ``$(Get-DesignJobCommand 'chunk' "-Plan '$(Join-Path $Folder 'Chunks.json')'")``. Он создаст workflow, запишет решение в заметки задачи CNK и покажет связи, которых нет: API для них нет, их добавлю я."
	if (Test-DesignFlow) {
		return "Фаза: чанки. $plan Если связи нужны, покажи мне их список по-русски: какой workflow ждёт какой. Не жди меня: сразу выполни ``ImplStep chunked``. Я добавлю связи сам, а Impl напомнит о недостающих, когда начнётся работа по чанку.$(Get-OpenRemarksText)"
	}
	"Фаза: чанки. Циклы ревью PR закончены. $plan Если связи нужны, покажи мне их список по-русски и закончи ответ: дождись меня, это единственное место, где ты меня ждёшь. Когда я отвечу, проверь их: ``$(Get-DesignJobCommand 'links')``, и покажи недостающие. Когда все связи есть, или я скажу, что их не будет, или связи не нужны: ``ImplStep chunked``."
}

# ---- Texts of an important work ----

# An important work (see the head of the script): important in impl.json, from Impl -Important.
function Test-Important { $null -ne $state.important }
function Test-ImportantImpl { (Test-Important) -and $state.kind -ne 'design' }

# The review passes of an important implementation, without the passes before the work became important.
function Get-ImportantPasses { @($state.passes | Where-Object { $_ -and $null -ne $_.stage }) }
function Get-LastImportantPass { $passes = @(Get-ImportantPasses); if ($passes.Count) { $passes[-1] } }
function Get-LastCheck { $checks = @($state.important.checks | Where-Object { $_ }); if ($checks.Count) { $checks[-1] } }
function Get-LastAcceptance { $all = @($state.important.acceptances | Where-Object { $_ }); if ($all.Count) { $all[-1] } }

# The part of Codex in a check of the decisions, a review pass, or an acceptance (codex of its entry, see the head of
# the script). Done: Codex gave its result, the user left Codex out (the step nocodex), or the entry has no part of
# Codex. Result: the file of Codex counts.
function Test-CodexDone {
	param([object]$Record)
	-not $Record.codex -or [bool]$Record.codex.resultAt
}
function Test-CodexResult {
	param([object]$Record)
	[bool]($Record.codex -and $Record.codex.resultAt -and -not $Record.codex.skipped)
}

# The check that runs in the phase: its entry (Record), the start of the names of its files in Review (Base), the end
# of the name of the result of the subagent (Own), and its name for the journal (What). $null in another phase.
function Get-RunningCheck {
	switch ($state.phase) {
		'decisions-check' { $check = Get-LastCheck; return [pscustomobject]@{ Record = $check; Base = "Check$($check.n)"; Own = (Get-ModelTitle $check.model); What = "проверка решений $($check.n)" } }
		'review' { $pass = Get-LastImportantPass; return [pscustomobject]@{ Record = $pass; Base = "Pass$($pass.n)"; Own = 'Claude'; What = "проход ревью $($pass.n)" } }
		'acceptance' { $acceptance = Get-LastAcceptance; return [pscustomobject]@{ Record = $acceptance; Base = "Acceptance$($acceptance.n)"; Own = 'Fable'; What = "приёмка $($acceptance.n)" } }
	}
}

# The run of Common\ImplCheck.ps1 for the files of a check (Base): the content of Review\<Base>_Codex.run while the
# process that wrote it lives, else $null. The file names the process, the time of its start, and the Codex session.
function Get-CodexRun {
	param([string]$Base)
	$run = try { [IO.File]::ReadAllText((Join-Path $Folder "Review\$($Base)_Codex.run")) | ConvertFrom-Json } catch { return $null }
	$process = Get-Process -Id ([int]$run.pid) -ErrorAction SilentlyContinue
	if ($process -and (Test-ProcessStart $process $run.started)) { $run }
}

# The result files of a check of the decisions, a pass, or an acceptance, for a text: that of the subagent, and that of
# Codex when it counts.
function Get-ResultFiles {
	param([object]$Record, [string]$Base, [string]$Own)
	(@('`' + (Join-Path $Folder "Review\$($Base)_$Own.md") + '`') + @(if (Test-CodexResult $Record) { '`' + (Join-Path $Folder "Review\$($Base)_Codex.md") + '`' })) -join ' и '
}

# The sentence of an action about the result of Codex in a check: its counts and its file, or that Codex was left out.
function Get-CodexResultText {
	param([object]$Record, [string]$Base, [string]$Counts)
	if (-not $Record.codex) { return '' }
	if ($Record.codex.skipped) { return " Codex не проверял: $("$($Record.codex.note)".TrimEnd('.'))." }
	" Codex: $Counts (``$(Join-Path $Folder "Review\$($Base)_Codex.md")``)."
}

# The form of the replies to the findings of a check, with the IDs of the subagent and of Codex.
function Get-ReplyFormText {
	param([object]$Record, [string]$Prefix, [string]$CodexPrefix, [string]$Decisions)
	$n = $Record.n
	$own = '`## ' + "$Prefix$n.<n>: $Decisions — суть" + '`'
	if (Test-CodexResult $Record) { $own + ', а на находку Codex — `## ' + "$CodexPrefix$n.<n>: ..." + '`' } else { $own }
}

# The acceptances with their results. A pass after one of them reviews the changes since it: its stage.
function Get-AcceptedCount { @($state.important.acceptances | Where-Object { $_ -and $_.resultAt -and (Test-CodexDone $_) }).Count }

# A pass without a blocker and without an important finding of the subagent and of Codex is clean: the trifles are
# fixed without a new pass.
function Test-PassClean {
	param([object]$Pass)
	([int]$Pass.results['Claude'].serious + [int]$Pass.codex.serious) -eq 0
}

# Whether a complete pass ends its stage: the passes repeat while important findings remain (the fuse of $passFuse
# passes in the round stops the round in the step result).
function Test-StageEnd {
	param([object]$Pass)
	Test-PassClean $Pass
}

# The name of a model for the Agent tool, and for the file of the result of the subagent.
function Get-ModelTitle {
	param([string]$Name)
	if ($Name -eq 'fable') { 'Fable' } else { 'Opus' }
}

# The action that gives a prompt file to a new subagent of a model, which writes its result into a file.
function Get-SubagentText {
	param([string]$What, [string]$ModelName, [string]$Prompt, [string]$Out)
	"$What Поручи это новому субагенту: инструмент Agent, тип general-purpose, model: $ModelName, effort: $subagentEffort. Дай ему как задание весь текст файла ``$Prompt``. Ничего к заданию не добавляй, не подсказывай находки и не проверяй сам. Субагент пишет итог в ``$Out``: не правь этот файл. Когда субагент закончит: ``ImplStep result``. Пока он работает, рабочую копию не меняй."
}

# The action of Claude while a check of the decisions, a review pass, or an acceptance runs. Before the result of the
# subagent: the command of Codex, which Claude starts first, in the background, and the task of the subagent. After it:
# nothing while the command of Codex runs, so that the step wait continues, or else that command again.
function Get-CheckText {
	param([string]$What, [object]$Record, [string]$Base, [string]$ModelName, [string]$Own, [bool]$OwnDone)
	$prompt = Join-Path $Folder "Review\$($Base)_Prompt.md"
	$out = Join-Path $Folder "Review\$($Base)_$Own.md"
	if (Test-CodexDone $Record) { return $(if (-not $OwnDone) { Get-SubagentText $What $ModelName $prompt $out }) }
	$command = "``pwsh -NoProfile -File '$(Join-Path $PSScriptRoot 'ImplCheck.ps1')' -Folder '$Folder'``"
	$background = 'фоновой командой (параметр `run_in_background` инструмента PowerShell или Bash)'
	$runs = [bool](Get-CodexRun $Base)
	if ($OwnDone) {
		if ($runs) { return $null }
		return "$What Итог субагента принят, а итога Codex нет, и его команда не работает. Запусти её ещё раз, ${background}: $command. Затем жди итога: ``ImplStep wait``. Журнал Codex: ``$(Join-Path $Folder "Review\$($Base)_Codex.log")``. Если команда снова закончится без итога, покажи мне причину и спроси, ждать ли Codex. Без Codex проверка идёт дальше только по моему слову: ``ImplStep nocodex -Note ""причина и моё решение""``."
	}
	$codex = if ($runs) {
		"Codex (effort $($Record.codex.effort)) уже проверяет: его команда работает и сама передаст итог шагам."
	} else {
		"Codex (effort $($Record.codex.effort)). Сначала запусти его ${background}, она работает час и дольше: $command. Команда сама даёт Codex задание, принимает его файл итога ``$(Join-Path $Folder "Review\$($Base)_Codex.md")`` и передаёт итог шагам. Не жди её и не правь этот файл."
	}
	@(
		"$What Проверяют двое, независимо друг от друга: Codex и новый субагент."
		"1. $codex"
		"2. $((Get-SubagentText '' $ModelName $prompt $out).Trim())"
		'Шаг пойдёт дальше, когда есть оба итога: если итога Codex ещё нет, шаг `result` скажет ждать.'
	) -join "`n"
}

# The commands that show the code of the worktrees now, with the changes that no checkpoint has: git diff from the base
# does not show the new files, git status does. The base is the merge base with HEAD, such as after a merge of the base
# branch; the change of the state stays in memory, as in the steps status and wait, which do not save it.
function Get-WorkingDiffText {
	$trees = @(Get-WorkTrees)
	foreach ($entry in $trees) {
		$head = "$(git -C $entry.worktree rev-parse --verify HEAD 2>$null)".Trim()
		if ($head) { Update-Base $entry $head }
	}
	(@(foreach ($entry in $trees) {
		$command = "``git -C '$($entry.worktree)' diff $($entry.base.commit)`` и новые файлы в ``git -C '$($entry.worktree)' status``"
		if ($trees.Count -gt 1) { "`n- $(if ($entry.repository) { $entry.repository } else { Split-Path $entry.worktree -Leaf }): $command" } else { $command }
	}) -join '')
}

# The line of a task about the other worktrees of the work, or $null for a work with one repository.
function Get-MoreWorktreesText {
	if (@(Get-WorkTrees).Count -gt 1) { "Другие рабочие копии работы, ветка та же: $(@(Get-WorkTrees | Select-Object -Skip 1 | ForEach-Object { '`' + $_.worktree + '` (' + $_.repository + ')' }) -join ', ')." }
}

# The line of a task of a subagent about the decisions of the round, or $null without them. Decisions that the user did
# not confirm, such as after the code of a finished round, are a part of the check.
function Get-DecisionsLine {
	if (-not (Read-Text 'Decisions.md').Trim() -or $state.important.decisions -eq $false) { return $null }
	$file = "``$(Join-Path $Folder 'Decisions.md')``"
	if ($state.important.confirmedAt) { return "Решения до кода, которые подтвердил пользователь: $file. Сверь код с ними: отступление от решений без причины — находка." }
	"Решения автора: $file. Он записал их после кода, и пользователь их не подтверждал: проверь и сами решения, и код по ним."
}

# The files of the earlier rounds with the name, for a text: `<path>`, `<path>`.
function Get-EarlierRoundFiles {
	param([string]$Name)
	@(Get-ChildItem -Path (Join-Path $Folder "Rounds\*\$Name") -File -ErrorAction SilentlyContinue | Sort-Object { [int]($_.Directory.Name -replace '\D') } | ForEach-Object { '`' + $_.FullName + '`' }) -join ', '
}

function Get-DecisionsText {
	$earlier = Get-EarlierRoundFiles 'Decisions.md'
	$diff = Get-WorkingDiffText
	$retro = switch ($state.important.retro) {
		'finished' { "Работа стала ответственной после кода: раунд закончен. Запиши решения, которые реализует код ветки ($diff), и то, что осталось сделать. Источники — постановка, код и файлы работы. После шага сразу пойдёт приёмка." }
		'partial' { "Работа стала ответственной во время реализации: часть кода уже написана ($diff). Запиши решения всей задачи: что уже сделано и что осталось." }
	}
	Format-AgentTemplate ([IO.File]::ReadAllText((Join-Path $promptsFolder 'Important decisions.md'))) @{
		DECISIONS_FILE = Join-Path $Folder 'Decisions.md'
		TASK_FILE = Join-Path $Folder 'Task.md'
		PLAN = $(if ((Read-Text 'Plan.md').Trim()) { "Мой план: ``$(Join-Path $Folder 'Plan.md')``. Решения стоят на нём." })
		EARLIER = $(if ($earlier) { "Решения прошлых раундов: $earlier. Бери из них то, что не изменилось." })
		RETRO = $retro
	}
}

# Writes the task of a check of the decisions (Prompts\Important check.md) and adds the check to the state.
function New-DecisionsCheck {
	param([string]$ModelName)
	$n = @($state.important.checks | Where-Object { $_ }).Count + 1
	$title = Get-ModelTitle $ModelName
	$earlier = @(foreach ($check in @($state.important.checks | Where-Object { $_ })) { Get-ResultFiles $check "Check$($check.n)" (Get-ModelTitle $check.model) })
	$values = @{
		K = "$n"
		TASK_FILE = Join-Path $Folder 'Task.md'
		WORKTREE = $state.worktree
		BRANCH = $state.branch
		MORE_WORKTREES = Get-MoreWorktreesText
		PLAN = $(if ((Read-Text 'Plan.md').Trim()) { "План пользователя: ``$(Join-Path $Folder 'Plan.md')``. Решения стоят на нём." })
		# The step decided saves a checkpoint first: its snapshot has the new files too.
		CODE = $(if ($state.important.retro) { "Часть кода уже написана: $(Get-DiffText $null @($state.checkpoints)[-1]). Решения описывают и её." })
		DECISIONS_FILE = Join-Path $Folder 'Decisions.md'
		EARLIER = $(if ($earlier.Count) { "Прошлые проверки этих решений: $($earlier -join ', '), и ответы автора на их находки: ``$(Join-Path $Folder 'Replies_Claude.md')``. Их тоже читай на шаге 2. Не повторяй отклонённое без новых доводов." })
	}
	Write-CheckPrompts "Check$n" 'Important check.md' $values $title 'D' 'DX'
	$state.important.checks = @(@($state.important.checks | Where-Object { $_ }) + [ordered]@{ n = $n; model = $ModelName; at = (Get-Now); codex = [ordered]@{ effort = $codexCheckEffort } })
	$state.phase = 'decisions-check'
	Add-JournalEntry "проверка решений $n" "Решения ``$(Join-Path $Folder 'Decisions.md')`` проверяют новый субагент $title и Codex ($codexCheckEffort)."
}

# Writes the tasks of a check from a template of Prompts: Review\<Base>_Prompt.md for the subagent and
# Review\<Base>_Prompt_Codex.md for Codex. The tasks differ in the file of the result (<Base>_<Own>.md and
# <Base>_Codex.md), in the start of the IDs of the findings, and in the folder of the temporary files.
function Write-CheckPrompts {
	param([string]$Base, [string]$Template, [hashtable]$Values, [string]$Own, [string]$Prefix, [string]$CodexPrefix)
	$text = [IO.File]::ReadAllText((Join-Path $promptsFolder $Template))
	$null = New-Item -ItemType Directory -Force (Join-Path $Folder 'Review')
	foreach ($codex in $false, $true) {
		$Values.PREFIX = if ($codex) { $CodexPrefix } else { $Prefix }
		$Values.OUT_FILE = Join-Path $Folder "Review\$($Base)_$(if ($codex) { 'Codex' } else { $Own }).md"
		$Values.TEMP_FOLDER = Join-Path $Folder "Review\$($Base)_tmp$(if ($codex) { '_Codex' })"
		[IO.File]::WriteAllText((Join-Path $Folder "Review\$($Base)_Prompt$(if ($codex) { '_Codex' }).md"), (Format-AgentTemplate $text $Values), $utf8)
	}
}

# Writes the task of an acceptance (Prompts\Important acceptance.md) on the latest checkpoint and adds the acceptance to
# the state.
function New-Acceptance {
	$current = @($state.checkpoints)[-1]
	$previous = Get-LastAcceptance
	$n = @($state.important.acceptances | Where-Object { $_ }).Count + 1
	$values = @{
		K = "$n"
		TASK_FILE = Join-Path $Folder 'Task.md'
		DECISIONS = Get-DecisionsLine
		WORKTREE = $state.worktree
		BRANCH = $state.branch
		MORE_WORKTREES = Get-MoreWorktreesText
		DIFF = Get-DiffText $null $current
		SINCE = $(if ($previous) { "Это приёмка $n. Прошлая приёмка: $(Get-ResultFiles $previous "Acceptance$($previous.n)" 'Fable'). Изменения после неё: $(Get-DiffText $previous $current). Проверь, верно ли автор решил её находки, и посмотри на подход заново." })
		REPLIES_FILE = $(if ((Read-Text 'Replies_Claude.md').Trim()) { Join-Path $Folder 'Replies_Claude.md' })
		# The changes of the specifications come to the review passes (ImplSpec.ps1), and the last pass had them.
		SPEC = $null
	}
	Write-CheckPrompts "Acceptance$n" 'Important acceptance.md' $values 'Fable' 'A' 'AX'
	$state.important.acceptances = @(@($state.important.acceptances | Where-Object { $_ }) + [ordered]@{ n = $n; commit = $current.commit; tree = $current.tree; repos = @($current.repos | Where-Object { $_ }); at = (Get-Now); codex = [ordered]@{ effort = $codexAcceptanceEffort } })
	$state.phase = 'acceptance'
	Add-JournalEntry "приёмка $n" "Снимок ``$($current.commit)``. Приёмку делают новый субагент Fable и Codex ($codexAcceptanceEffort)."
}

# Checks the result of a subagent: the sections, the findings as headings "## <Prefix><n>.<m> [<weight>] ...", each with
# one of the Weights, and a finding or the line «Находок нет». Returns the findings.
function Read-ResultFindings {
	param([string]$Name, [string]$Prefix, [int]$N, [string[]]$Sections, [string[]]$Weights)
	# A new check costs much more than a fix of the form by the same subagent. Common\ImplCheck.ps1 gives the result of
	# Codex, and asks Codex for the fix.
	$redo = if ($Agent -eq 'Codex') { 'Codex must fix the form of its file.' } else { 'Ask the same subagent to fix the form of its file (SendMessage), or give a new subagent its task again. Do not edit its file yourself.' }
	Assert-File $Name $(if ($Agent -eq 'Codex') { 'The result of Codex' } else { 'The result of the subagent' })
	$text = Read-Text $Name
	foreach ($section in @(@($Sections | Where-Object { $_ }) + 'Проверено')) {
		if ($text -notmatch "(?m)^##\s+$([regex]::Escape($section))") { throw "$(Join-Path $Folder $Name) has no section ""## $section"". $redo" }
	}
	# A heading or a bold start of a line with an ID is a finding; a list item can name an earlier finding.
	$stray = @(($text -split '\r?\n') | Where-Object { $_ -match "^\s*(#{1,6}\s*\**|\*\*)$Prefix\d+\.\d+" -and $_ -notmatch "^##\s+$Prefix$N\.\d+(?![\w.])" })
	if ($stray.Count) { throw "$(Join-Path $Folder $Name) has findings that are not headings ""## $Prefix$N.<n> ..."": $($stray[0].Trim()). $redo" }
	$findings = @(Read-Entries $Name "$Prefix$N\.\d+")
	if (-not $findings.Count -and $text -notmatch 'Находок нет') { throw "$(Join-Path $Folder $Name) has no finding ""## $Prefix$N.<n> ..."" and no line «Находок нет.». $redo" }
	# A finding without a known weight would count as a trifle, and a pass with it as clean.
	$pattern = "\[\s*(?:$((@($Weights) | ForEach-Object { [regex]::Escape($_) }) -join '|'))\s*\]"
	$unweighted = @($findings | Where-Object { @([regex]::Matches($_.Heading, $pattern)).Count -ne 1 })
	if ($unweighted.Count) { throw "$(Join-Path $Folder $Name) has findings without one weight [$($Weights -join '|')]: $($unweighted[0].Heading.Trim()). $redo" }
	$findings
}

function Get-WeightCount {
	param([object[]]$Findings, [string]$Pattern)
	@($Findings | Where-Object { $_.Heading -match "\[\s*(?:$Pattern)\s*\]" }).Count
}

# The questions of a result file in its section "## Вопросы к пользователю": its items (numbered, listed, or headings of
# level 3), or 1 for a text without items. The line «Вопросов нет» and an empty section give 0.
function Get-QuestionCount {
	param([string]$Name)
	$inside = $false
	$lines = @(foreach ($line in ((Read-Text $Name) -split '\r?\n')) {
		if ($line -match '^##\s') { $inside = $line -match '^##\s+Вопросы к пользователю'; continue }
		if ($inside -and $line.Trim() -and $line -notmatch 'Вопросов нет') { $line }
	})
	# The variants of a numbered question are often a list below it: with numbered items, only they count.
	$numbered = @($lines | Where-Object { $_ -match '^\d+\.\s' }).Count
	$items = @($lines | Where-Object { $_ -match '^([-*]|###)\s' }).Count
	if ($numbered) { $numbered } elseif ($items) { $items } elseif ($lines.Count) { 1 } else { 0 }
}

# Whether Claude rejected each blocker and each important finding of a pass in its replies (## <id>: отклонено — ...):
# then the pass ends its stage as a clean one, and its trifles are fixed without a new pass.
function Test-SeriousRejected {
	param([object]$Pass)
	$path = Join-Path $Folder 'Replies_Claude.md'
	$rejected = @(if (Test-Path -LiteralPath $path -PathType Leaf) { foreach ($line in ([IO.File]::ReadAllText($path) -split '\r?\n')) { if ($line -match '^##\s+([SX]\d+\.\d+)\s*:\s*отклонено') { $Matches[1] } } })
	$entries = @(Read-Entries "Review\Pass$($Pass.n)_Claude.md" "S$($Pass.n)\.\d+") + @(if (Test-CodexResult $Pass) { Read-Entries "Review\Pass$($Pass.n)_Codex.md" "X$($Pass.n)\.\d+" })
	$serious = @($entries | Where-Object { $_.Heading -match '\[\s*(?:блокер|важно)\s*\]' } | ForEach-Object Id)
	$serious.Count -and -not @($serious | Where-Object { $_ -notin $rejected }).Count
}

# The IDs of a result that the replies of Claude do not answer.
function Get-OpenFindingIds {
	param([string]$Name, [string]$Pattern)
	$replies = @(Get-ReplyIds)
	@(Read-Entries $Name $Pattern | ForEach-Object Id | Where-Object { $_ -notin $replies })
}

# The findings of a check that the replies of Claude do not answer: those of the subagent, and those of Codex when its
# result counts. Base, Own: see Get-RunningCheck.
function Get-OpenCheckIds {
	param([object]$Record, [string]$Base, [string]$Own, [string]$Prefix, [string]$CodexPrefix)
	@(Get-OpenFindingIds "Review\$($Base)_$Own.md" "$Prefix$($Record.n)\.\d+") + @(if (Test-CodexResult $Record) { Get-OpenFindingIds "Review\$($Base)_Codex.md" "$CodexPrefix$($Record.n)\.\d+" })
}

# Moves the phase when the check that runs has the result of the subagent and the part of Codex is done.
function Complete-Check {
	switch ($state.phase) {
		'decisions-check' {
			$check = Get-LastCheck
			if ($check.resultAt -and (Test-CodexDone $check)) { $state.phase = 'confirm' }
		}
		'review' {
			$last = Get-LastImportantPass
			if (-not (Test-PassComplete $last)) { return }
			if (Test-PassClean $last) {
				Add-JournalEntry "проход ревью $($last.n) чистый" 'Блокеров и важных находок нет.'
			} elseif (@(Get-ImportantPasses).Count -ge $passFuse) {
				# The fuse: while important findings remain, the passes repeat, and after $passFuse of them the user decides.
				$state.phase = 'stopped'
				$state.endedAt = Get-Now
				Add-JournalEntry 'раунд остановлен' "Это $(@(Get-ImportantPasses).Count)-й проход раунда, а важные находки остаются."
			}
		}
		'acceptance' {
			$acceptance = Get-LastAcceptance
			if (-not $acceptance.resultAt -or -not (Test-CodexDone $acceptance)) { return }
			if ([int]$acceptance.findings + [int]$acceptance.questions + [int]$acceptance.codex.findings + [int]$acceptance.codex.questions) {
				$state.phase = 'rework'
			} else {
				$state.phase = 'done'
				$state.finishedAt = Get-Now
				$state.endedAt = $state.finishedAt
				Add-JournalEntry 'конец раунда' "Приёмка $($acceptance.n) без находок."
			}
		}
	}
}

function Get-ImportantImplementText {
	$plan = if ((Read-Text 'Decisions.md').Trim() -and $state.important.decisions -ne $false) {
		"Реализуй задачу по решениям ``$(Join-Path $Folder 'Decisions.md')``, которые я подтвердил. Если решение приходится менять, допиши в конце файла раздел «Изменения решений»: что и почему. Изменение границ, контракта или подхода сначала согласуй со мной."
	} elseif ((Read-Text 'Plan.md').Trim()) {
		"Реализуй задачу по плану ``$(Join-Path $Folder 'Plan.md')``."
	} else {
		'Решений в этом раунде нет: сначала продумай подход сам, затем реализуй задачу.'
	}
	@(
		"Фаза: реализация. $plan"
		''
		"1. После каждого законченного логического шага ставь точку: ``ImplStep checkpoint -Note ""что сделано, какое решение и почему, что дальше""``. Заметка идёт в журнал работы ``$(Join-Path $Folder 'Journal.md')``: по нему работу продолжит другая сессия, иногда через месяц. Точка без изменений кода тоже записывает заметку."
		'2. Собирай затронутые проекты и запускай тесты изменённого поведения.'
		'3. Когда реализация готова и проверена: `ImplStep pass`. Каждый проход ревью делает новый субагент.'
	) -join "`n"
}

# The next action of Claude in an important implementation.
function Get-ImportantAction {
	param([string]$Who)
	if ($Who -ne 'Claude') { return 'В ответственной работе сессия Codex не участвует: Codex проверяет отдельными заданиями, которые запускает Claude. Больше не вызывай шаги.' }
	$replies = "``$(Join-Path $Folder 'Replies_Claude.md')``"
	switch ($state.phase) {
		'decisions' { return Get-DecisionsText }
		'decisions-check' {
			$check = Get-LastCheck
			return Get-CheckText "Проверка решений $($check.n)." $check "Check$($check.n)" $check.model (Get-ModelTitle $check.model) ([bool]$check.resultAt)
		}
		'confirm' {
			$check = Get-LastCheck
			$file = Join-Path $Folder "Review\Check$($check.n)_$(Get-ModelTitle $check.model).md"
			$more = if (@($state.important.checks | Where-Object { $_ }).Count -lt $checkLimit) {
				' Если мои ответы меняют подход, обнови решения и выполни `ImplStep recheck`: их проверят новый субагент Opus и Codex. Если я отвечу «да, но сначала Fable»: `ImplStep recheck -Model fable`.'
			} else {
				" Решения уже проверены $checkLimit раза: новой проверки не будет."
			}
			$codex = Get-CodexResultText $check "Check$($check.n)" "находок $($check.codex.findings), из них «стоит изменить» — $($check.codex.change); вопросов ко мне — $($check.codex.questions)"
			return @(
				"Проверка решений $($check.n) ($(Get-ModelTitle $check.model)) готова: находок $($check.findings), из них «стоит изменить» — $($check.change); вопросов ко мне — $($check.questions) (``$file``).$codex"
				"1. Разбери каждую находку: прими и исправь ``$(Join-Path $Folder 'Decisions.md')`` или отклони с доводами. Ответь на каждую в $replies заголовком $(Get-ReplyFormText $check 'D' 'DX' 'принято|отклонено'). Вопросы проверки, ответа на которые нет в источниках, перенеси в раздел «Вопросы» решений."
				'2. Покажи мне решения коротко, по-русски: границы, подход, контракт, допущения без проверки и вопросы, у каждого — варианты и твой совет. Дай пути к файлам решений и проверки. Закончи ответ и дождись меня: код не пиши до моего ответа.'
				"3. Когда я отвечу, запиши ответы в раздел ``## Ответы`` решений. После моего «да»: ``ImplStep confirmed -Note ""ответы кратко""``.$more"
			) -join "`n"
		}
		'implement' { return Get-ImportantImplementText }
		'review' {
			$last = Get-LastImportantPass
			$k = $last.n
			if (-not (Test-PassComplete $last)) {
				return Get-CheckText "$(if ($last.spec) { "$($last.spec) " })Проход ревью $k, снимок ``$($last.commit)``." $last "Pass$k" 'opus' 'Claude' ($last.results.Contains('Claude'))
			}
			# The counts of the subagent and of Codex together.
			$serious = [int]$last.results['Claude'].serious + [int]$last.codex.serious
			$total = [int]$last.results['Claude'].findings + [int]$last.codex.findings
			$file = "$(Get-ResultFiles $last "Pass$k" 'Claude')$(if ($last.codex.skipped) { "; Codex не проверял: $("$($last.codex.note)".TrimEnd('.'))" })"
			$answer = "Ответь на каждую находку в $replies заголовком $(Get-ReplyFormText $last 'S' 'X' 'исправлено|отклонено')."
			if (-not (Test-StageEnd $last)) {
				return "Проход $k не чистый: блокеров и важных находок — $serious, всего находок — $total ($file). Разбери каждую: исправь или отклони с доводами; мелочь исправь, если согласен. $answer Затем проверь сборку и тесты, поставь точку (``ImplStep checkpoint -Note ""что исправлено и почему""``) и начни следующий проход: ``ImplStep pass``. Если ты отклонил все блокеры и важные находки (ответ ``отклонено``), исправь мелочи, с которыми согласен, и без нового прохода выполни ``ImplStep ready``."
			}
			$next = if ([int]$last.stage -eq 0) { 'Затем пойдёт приёмка: её делают новый субагент Fable и Codex.' } else { 'Затем раунд закончится или, после находки подхода, пойдёт новая приёмка.' }
			return "Проход $k чистый: блокеров и важных находок нет, всего находок — $total ($file). Мелочи, с которыми согласен, исправь без нового прохода. $answer Проверь сборку и тесты. Затем: ``ImplStep ready``. $next"
		}
		'acceptance' {
			$acceptance = Get-LastAcceptance
			return Get-CheckText "Приёмка $($acceptance.n)." $acceptance "Acceptance$($acceptance.n)" 'fable' 'Fable' ([bool]$acceptance.resultAt)
		}
		'rework' {
			$acceptance = Get-LastAcceptance
			$n = $acceptance.n
			# Decisions that were written after the code went to the acceptance without the user: their questions come here.
			$questions = if (-not $state.important.confirmedAt -and $state.important.retro) { ', а также вопросы раздела «Вопросы» решений' }
			$codex = Get-CodexResultText $acceptance "Acceptance$n" "находок $($acceptance.codex.findings) (подход — $($acceptance.codex.approach), «стоит изменить» — $($acceptance.codex.change)), вопросов ко мне — $($acceptance.codex.questions)"
			return @(
				"Приёмка $n готова: находок $($acceptance.findings) (подход — $($acceptance.approach), «стоит изменить» — $($acceptance.change)), вопросов ко мне — $($acceptance.questions) (``$(Join-Path $Folder "Review\Acceptance$($n)_Fable.md")``).$codex"
				'1. «Стоит изменить» и мелочи, с которыми согласен, исправь сам. Что не принимаешь, отклони с доводами.'
				"2. Находку, цена которой лежит вне кода (объём работы, согласованный контракт, работа других людей), находку подхода и вопросы приёмки$questions покажи мне: что предлагается, цена, выигрыш и твой совет. Закончи ответ и дождись меня. Остальное исправь до этого."
				"3. Ответь на каждую находку в $replies заголовком $(Get-ReplyFormText $acceptance 'A' 'AX' 'исправлено|отклонено|ко мне'). После моего ответа замени «ко мне» решением. Если меняется подход, допиши в решения раздел «Изменения после приёмки»."
				"4. Затем проверь сборку и тесты, поставь точку и начни проход ревью по изменениям после приёмки: ``ImplStep pass``. Если код не менялся: ``ImplStep ready``."
			) -join "`n"
		}
		'done' {
			$approach = @($state.important.acceptances | Where-Object { $_ -and ([int]$_.approach + [int]$_.codex.approach) -gt 0 }).Count
			$usage = "``pwsh -NoProfile -File '$(Join-Path $PSScriptRoot 'ImplUsage.ps1')' -Folder '$Folder'``"
			if (-not $state.summaryAt) { return "Раунд $(Get-Round) готов. $(Get-SummaryText) В итог добавь: проверки решений, проходы ревью и приёмки — что нашли и что решено; находки, которые остались, и правки, которые не прошли ревью; для каждой находки приёмки — видна ли она была в решениях; проверки вживую из раздела «Проверка» решений: что, где и кто запустит; расход токенов и времени раунда — до итога запусти $usage, он запишет его в ``$(Join-Path $Folder 'Usage.md')``." }
			$template = if ($approach) { " Приёмка нашла ошибку подхода: предложи пункт шаблона решений ``$(Join-Path $promptsFolder 'Important decisions.md')``, который поймал бы её до кода. Шаблон сам не меняй." }
			$questions = if (-not $state.important.confirmedAt -and $state.important.retro) { '; вопросы раздела «Вопросы» решений, на которые я ещё не ответил' }
			return "Работа готова. Покажи мне итог: что сделано; проверки решений, проходы ревью и приёмки — что нашли и что решено; что проверено сборкой и тестами; расход из ``Usage.md``; проверки вживую$questions.$template Предложи сообщение коммита, push и создание или обновление PR$(if (@(Get-WorkTrees).Count -gt 1) { ' в каждом репозитории работы: '+ (@(Get-WorkTrees | ForEach-Object { $_.repository }) -join ', ') + '. Каждый PR ссылается на другие' }). В описание PR войдёт список проверок вживую. Ничего из этого не делай без моего подтверждения.$(Get-SpecRequestsText)"
		}
		'stopped' {
			$why = "Проходов ревью уже $(@(Get-ImportantPasses).Count), а важные находки остаются"
			if (-not $state.summaryAt) { return "$why`: раунд $(Get-Round) остановлен. $(Get-SummaryText)" }
			return "$why. Остановись: покажи мне открытые находки и спроси, что делать дальше."
		}
	}
	$null
}

# The requests of changes of the specifications in SpecRequests.md, for the end of an implementation: Claude shows them
# and proposes an action for each by the rules of Prompts\Design documents.md. The text gives what Spec.json knows of
# each specification: whose it is, the state of its pull request, and, for an open own specification with a design work,
# the new round of that work, which changes the pull request.
function Get-SpecRequestsText {
	$requests = @(Read-Entries 'SpecRequests.md' 'Q\d+')
	if (-not $requests.Count) { return '' }
	$file = Join-Path $Folder 'SpecRequests.md'
	$specs = @(try { ([IO.File]::ReadAllText((Join-Path $Folder 'Spec.json')) | ConvertFrom-Json).specs } catch { })
	$facts = @(foreach ($spec in $specs) {
		$open = $spec.state -eq 'open'
		$pullRequest = if ($open) { 'PR открыт' } elseif ($spec.state -eq 'merged') { 'PR влит' } else { 'состояние PR неизвестно' }
		if ($spec.own) {
			$round = if ($open -and $spec.workFolder) { ": правки в этот PR вносит новый раунд её дизайн-работы, ``Impl '$($spec.workFolder)' -NewRound -Statement '$file'``" }
			"$($spec.url) — моя, $pullRequest$round"
		} else {
			"$($spec.url) — автор $(if ($spec.author) { $spec.author } else { 'неизвестен' }), $pullRequest"
		}
	})
	$known = if ($facts.Count) { "Спецификации: $($facts -join '; ')." } else { 'Чья спецификация и открыт ли её PR, выясни сам.' }
	" Есть запросы на правку спецификации: $(@($requests | ForEach-Object Id) -join ', ') (``$file``). Покажи их мне и для каждого предложи действие по правилам раздела «Документы дизайна: правки и вопросы авторам» (``$(Join-Path $promptsFolder 'Design documents.md')``). $known Ничего не отправляй и ничего не запускай сам."
}

# The next action of an agent, or $null when the agent waits for the other agent.
function Get-Action {
	param([string]$Who)
	if (Test-ImportantImpl) { return Get-ImportantAction $Who }
	$other = if ($Who -eq 'Codex') { 'Claude' } else { 'Codex' }
	$writer = Get-Writer
	$watcher = Get-Watcher
	$phase = $state.phase
	$submitted = $state.plan.submitted
	$revisions = @($state.plan.revisions)
	$answers = @($state.plan.answers)
	$last = Get-LastPass
	switch ($phase) {
		'plan' {
			if ($submitted.Contains($Who)) { return $null }
			$own = Join-Path $Folder "Plan_$Who.md"
			$code = if ($Who -eq $watcher) { ' Ничего не меняй в рабочей копии.' } else { ' Рабочую копию пока не меняй.' }
			$what = if (Test-Design) { 'свой план DBD в ``' + $own + '``: структура документа, факты и места кода, которые надо проверить, чанки, риски и открытые вопросы' } else { 'свой план реализации задачи в ``' + $own + '``: подход, изменения по файлам, тесты, риски и открытые вопросы' }
			return "Фаза: планирование. Напиши $what. Работай самостоятельно: не читай ``Plan_$other.md``, пока шаг не скажет.$code Когда план готов: ``ImplStep plan``."
		}
		'consensus' {
			$revision = if ($revisions.Count) { $revisions[-1] }
			$answer = if ($revision) { @($answers | Where-Object { $_.revision -eq $revision.n }) | Select-Object -Last 1 }
			# The writer changed Plan.md after it gave the revision: the watcher waits for the new text.
			$changed = $revision -and -not $answer -and (Read-Text 'Plan.md').Trim() -and (Get-FileHash256 'Plan.md') -ne $revision.hash
			if ($Who -eq $writer) {
				if ($changed) { return "``Plan.md`` изменился после того, как ты сдал ревизию $($revision.n). Сдай его снова: ``ImplStep merged``. $watcher проверит новый текст." }
				if (-not $revision) {
					return "Оба плана готовы. Прочитай план $($watcher): ``$(Join-Path $Folder "Plan_$watcher.md")``, и сравни со своим. Сведи их в ``$(Join-Path $Folder 'Plan.md')``: возьми лучшее из обоих, а в разделе «Решения по расхождениям» для каждого расхождения запиши, что выбрано и почему. Не отбрасывай предложения $watcher без доводов. Затем: ``ImplStep merged``. $watcher проверит ``Plan.md`` и согласится или возразит."
				}
				if ($answer.state -eq 'objected') {
					$rounds = @($answers | Where-Object { $_.state -eq 'objected' }).Count
					$text = "$watcher возразил против ревизии $($revision.n) ``Plan.md``: ``$(Join-Path $Folder (Get-PlanNotesFile))``, раздел ``## Ревизия $($revision.n)``. Учти возражения или ответь на них по существу в разделе «Решения по расхождениям» ``Plan.md``. Затем: ``ImplStep merged``."
					if ($rounds -ge $objectionLimit) { $text += " Это уже $rounds-й круг возражений: если вопросы остались, реши их сам, запиши в раздел «Разногласия» ``Plan.md`` и сдай план шагом ``ImplStep merged -Final``. Тогда работа начнётся без согласия $watcher." }
					return $text
				}
				return $null
			}
			if ($revision -and -not $answer -and -not $changed) {
				return "$writer свёл планы в ``$(Join-Path $Folder 'Plan.md')`` (ревизия $($revision.n)). Прочитай план $writer ``Plan_$writer.md``, если ещё не читал, и ``Plan.md``. Проверь, что ``Plan.md`` решает задачу, берёт сильные стороны обоих планов и обосновывает решения по расхождениям. Если согласен: ``ImplStep agree``. Если нет: допиши в ``$(Join-Path $Folder (Get-PlanNotesFile))`` раздел ``## Ревизия $($revision.n)`` с возражениями по существу и выполни ``ImplStep object``. Не возражай из-за вкуса."
			}
			return $null
		}
		'implement' {
			if ($Who -eq $writer) { return $(if (Test-Design) { Get-DesignText } else { Get-ImplementText }) }
			$checkpoints = @($state.checkpoints)
			$latest = $checkpoints[-1]
			if ($latest.n -le $state.reviewed) { return $null }
			$from = @($checkpoints | Where-Object { $_.n -eq $state.reviewed })[0]
			$notes = @($checkpoints | Where-Object { $_.n -gt $state.reviewed } | ForEach-Object { "  - точка $($_.n): $(if ($_.note) { $_.note } else { 'без заметки' })" }) -join "`n"
			$range = if ($latest.n - $state.reviewed -gt 1) { "точки $($state.reviewed + 1)–$($latest.n)" } else { "точку $($latest.n)" }
			$next = 1 + [int](@(Read-Entries (Get-RemarksFile) 'R\d+' | ForEach-Object { [int]$_.Id.Substring(1) }) + 0 | Measure-Object -Maximum).Maximum
			return @(
				"$writer поставил $range. Заметки $($writer):"
				$notes
				"Изменения: $(Get-DiffText $from $latest)."
				''
				"Задача: ``$(Join-Path $Folder 'Task.md')``. $(Get-PlanLine) Проверь изменения: ошибки, отход от плана и задачи, риски, нарушения knowledge.$(if (Test-Design) { ' В DBD это ещё утверждения о коде, которых ты не подтвердил по исходникам, неверные пути и ссылки, пропущенные требования и границы чанков.' }) Мелочи и стиль оставь на ревью. Каждое важное замечание допиши в ``$(Join-Path $Folder (Get-RemarksFile))`` заголовком ``## R<номер> [блокер|важно] <файл>:<строка> — суть`` (номера по порядку, следующий R$next), ниже — объяснение и что сделать. Ответы $writer — в ``$(Join-Path $Folder (Get-RepliesFile))``: если не согласен с отклонением, напиши новое замечание со ссылкой на прежнее. Затем: ``ImplStep reviewed -Checkpoint $($latest.n)``. Без замечаний тоже выполни этот шаг."
			) -join "`n"
		}
		'research' { if ($Who -eq $writer) { return Get-ResearchText }; return $null }
		'research-check' { if ($Who -eq $watcher) { return Get-ResearchCheckText }; return $null }
		'questions' { if ($Who -eq $writer) { return Get-QuestionsText }; return $null }
		'write' { if ($Who -eq $writer) { return Get-WriteText }; return $null }
		'publish' { if ($Who -eq $writer) { return Get-PublishText }; return Get-WatcherDoneText }
		{ $_ -eq 'review' -and (Test-DesignFlow) } {
			if (-not (Test-PassComplete $last)) {
				if ($last.results.Contains($Who)) { return $null }
				return Get-DesignPassText $last $Who
			}
			# A complete pass in the phase review has blocking findings, and passes remain: the writer fixes them.
			if ($Who -eq $writer) { return Get-DesignFixText $last }
			return $null
		}
		'review' {
			$k = $last.n
			$snapshot = "``$($last.commit)``"
			if (-not (Test-PassComplete $last)) {
				if ($last.results.Contains($Who)) { return $null }
				if ($Who -eq 'Claude') {
					return "$(if ($last.spec) { "$($last.spec) " })Проход ревью $k, снимок $snapshot. Поручи проход субагенту со свежим контекстом (инструмент Agent, тип general-purpose): дай ему как задание весь текст файла ``$(Join-Path $Folder "Review\Pass$($k)_Prompt.md")``. Ничего к заданию не добавляй и не подсказывай находки. Субагент пишет итог в ``$(Join-Path $Folder "Review\Pass$($k)_Claude.md")``: не правь этот файл. Затем: ``ImplStep result``. Пока проход идёт, код не меняй."
				}
				return @(
					"Проход ревью $k, снимок Claude $snapshot. Проверь все изменения: $(Get-DiffText $null $last)."
					"Сверь их с задачей ``$(Join-Path $Folder 'Task.md')``. $(Get-PlanLine) Учти прошлые находки и ответы Claude в ``$Folder\Replies_Claude.md``: не повторяй отклонённое без новых доводов."
					Get-PassFocus $last 'Codex'
					$last.specReview
					"Запиши итог в ``$(Join-Path $Folder "Review\Pass$($k)_Codex.md")``: каждая находка — заголовок ``## X$k.<n> [блокер|важно|мелочь] <файл>:<строка> — суть``, ниже объяснение и как исправить. Без находок — строка «Находок нет.». В конце — раздел ``## Проверено``: что ты проверил (файлы, правила задачи, случаи). Находка — то, что надо исправить, а не вкус. Затем: ``ImplStep result``."
				) | Where-Object { $_ } | Join-String -Separator "`n"
			}
			if ($Who -eq 'Codex') { return $null }
			$codex = $last.results['Codex'].findings
			$claude = $last.results['Claude'].findings
			$late = @($last.late | Where-Object { $_ })
			# passFlow 2: a clean pass can have trifles. Claude fixes or declines them, and the next pass confirms.
			if ((Test-PassFlow) -and (Test-RegularPassClean $last) -and $codex + $claude) {
				return "Проход $k чистый: блокеров и важных находок нет ($($state.cleanInRow) подряд из $cleanTarget), но есть мелочи: Codex — $codex (``$(Join-Path $Folder "Review\Pass$($k)_Codex.md")``), субагент — $claude (``$(Join-Path $Folder "Review\Pass$($k)_Claude.md")``). Исправь мелочи, с которыми согласен, остальные отклони с доводами. Ответь на каждую в ``$Folder\Replies_Claude.md`` заголовком ``## <ID>: исправлено|отклонено — суть``. Мелочи не сбрасывают счёт чистых проходов. Затем проверь сборку и тесты, поставь точку, если код изменился, и начни подтверждающий проход: ``ImplStep pass``."
			}
			if ($codex + $claude -or $late.Count) {
				$parts = @(
					if ($codex + $claude) { "Находки прохода $($k): Codex — $codex (``$(Join-Path $Folder "Review\Pass$($k)_Codex.md")``), субагент — $claude (``$(Join-Path $Folder "Review\Pass$($k)_Claude.md")``). Разбери каждую: исправь или отклони с доводами. Ответь на каждую в ``$Folder\Replies_Claude.md`` заголовком ``## <ID>: исправлено|отклонено — суть``." }
					if ($late.Count) { "Во время прохода $k Codex опубликовал замечания $($late -join ', ') (``$(Join-Path $Folder 'Remarks_Codex.md')``): исправь принятые, а на остальные ответь в ``$Folder\Replies_Claude.md``, если ещё не ответил. Поэтому проход не чистый." }
					"После исправлений проверь сборку и тесты, поставь точку (``ImplStep checkpoint -Note ""что исправлено и почему""``) и начни следующий проход: ``ImplStep pass``. Если находки противоречат друг другу или задаче, спроси меня."
				)
				return $parts -join ' '
			}
			return "Проход $k чистый: находок нет ($($state.cleanInRow) подряд). Нужно $cleanTarget чистых прохода подряд: ``ImplStep pass``."
		}
		'loop-claude' { if ($Who -eq 'Claude') { return Get-LoopText 'Claude' }; return $null }
		'polish' { if ($Who -eq 'Codex') { return Get-PolishText }; return $null }
		'loop-codex' { if ($Who -eq 'Codex') { return Get-LoopText 'Codex' }; return $null }
		'chunk' { if ($Who -eq $writer) { return Get-ChunkText }; if (Test-DesignFlow) { return Get-WatcherDoneText }; return $null }
		'done' {
			if (Test-DesignFlow) {
				if ($Who -ne $writer) { return Get-WatcherDoneText }
				$rejectedText = if ($state.design.rejected) { "; блокеры прохода $($state.design.rejected), которые ты отклонил, с доводами" }
				$unreviewed = if ($state.design.limit -or $state.design.rejectedChanged) { '; правки после последнего прохода, которые не прошли ревью' }
				if (-not $state.summaryAt) { return "Раунд $(Get-Round) готов: DBD прошёл проходы ревью, опубликован, чанки созданы. $(Get-SummaryText) В итог добавь находки без блокеров, которые остались, с файлами проходов$rejectedText$unreviewed." }
				return "Работа готова. Покажи мне итог: PR $(Get-DesignPullRequest); проходы ревью — сколько их было, что нашли и что решено (``$(Join-Path $Folder 'Review')``, ``$(Join-Path $Folder (Get-RepliesFile))``); находки без блокеров, которые остались$rejectedText$unreviewed; чанки и связи, которые мне добавить; открытые вопросы DBD. Коммит и push уже сделаны. Больше ничего не делай без моих указаний."
			}
			if (Test-Design) {
				if ($Who -ne $writer) { return 'Работа закончена: DBD прошёл оба цикла ревью, чанки созданы. Заверши цикл ожидания и больше не вызывай шаги.' }
				if (-not $state.summaryAt) { return "Раунд $(Get-Round) готов: DBD прошёл оба цикла ревью, чанки созданы. $(Get-SummaryText)" }
				return "Работа готова. Покажи мне итог: PR $(Get-DesignPullRequest), итоги циклов (``$(Join-Path $Folder 'Loops\Claude\Report.md')``, ``$(Join-Path $Folder 'Loops\Codex\Report.md')``), что ты изменил при правке текста, чанки и их связи, и что ждёт меня: ответы, которым нужно моё одобрение, и вопросы. Коммиты и push уже сделаны в циклах. Больше ничего не делай без моих указаний."
			}
			if ($Who -eq 'Codex') { return "Работа закончена: $cleanTarget чистых прохода ревью подряд. Заверши цикл ожидания и больше не вызывай шаги." }
			# passFlow 2: the last clean pass can have trifles, and no pass follows it.
			$lastPass = Get-LastPass
			$hasTrifles = (Test-PassFlow) -and $lastPass -and ([int]$lastPass.results['Codex'].findings + [int]$lastPass.results['Claude'].findings)
			$openTrifles = if ($hasTrifles) { @(@(Get-OpenFindingIds "Review\Pass$($lastPass.n)_Codex.md" "X$($lastPass.n)\.\d+") + @(Get-OpenFindingIds "Review\Pass$($lastPass.n)_Claude.md" "S$($lastPass.n)\.\d+")) } else { @() }
			$before = if ($openTrifles.Count) { " Перед итогом разбери мелочи последнего прохода $($lastPass.n) ($($openTrifles -join ', ')): исправь те, с которыми согласен, без нового прохода, проверь сборку и тесты и ответь на каждую в ``$Folder\Replies_Claude.md``." }
			$after = if ($hasTrifles) { ' В итог добавь правки после последнего прохода: они не прошли ревью.' }
			if (-not $state.summaryAt) { return "$cleanTarget чистых прохода ревью подряд: раунд $(Get-Round) готов.$before $(Get-SummaryText)$after" }
			return "$cleanTarget чистых прохода ревью подряд: работа готова. Покажи мне итог: что сделано, какие замечания и находки были и как они решены, что проверено сборкой и тестами. Предложи сообщение коммита, push и создание или обновление PR$(if (@(Get-WorkTrees).Count -gt 1) { ' в каждом репозитории работы: '+ (@(Get-WorkTrees | ForEach-Object { $_.repository }) -join ', ') + '. Каждый PR ссылается на другие' }). Ничего из этого не делай без моего подтверждения.$(Get-SpecRequestsText)"
		}
		'stopped' {
			if ($Who -eq 'Codex') { return "Цикл ревью остановлен после $($state.passes.Count) проходов. Жди моих указаний и больше не вызывай шаги." }
			$why = if (Test-PassFlow) { "Проходов ревью уже $($state.passes.Count), а важные находки остаются" } else { "Проходов ревью уже $($state.passes.Count), а $cleanTarget чистых подряд нет" }
			if (-not $state.summaryAt) { return "$why`: раунд $(Get-Round) остановлен. $(Get-SummaryText)" }
			return "$why. Остановись: покажи мне открытые находки и спроси, что делать дальше."
		}
	}
	$null
}

function Write-Action {
	param([string]$Text)
	[Console]::Out.WriteLine((ConvertTo-PlatformText $Text) + (Get-Footer $Agent))
}

function Get-Status {
	$parts = @("Раунд $(Get-Round). Фаза: $($state.phase).")
	if (Test-ImportantImpl) {
		$checks = @($state.important.checks | Where-Object { $_ }).Count
		if ($checks) { $parts += "Проверок решений: $checks." }
		$passes = @(Get-ImportantPasses)
		if ($passes.Count) { $parts += "Проходов ревью: $($passes.Count), этап $(Get-AcceptedCount)." }
		if (@($state.important.acceptances | Where-Object { $_ }).Count) { $parts += "Приёмок: $(@($state.important.acceptances | Where-Object { $_ }).Count) из $acceptanceLimit." }
		$running = Get-RunningCheck
		if ($running -and -not (Test-CodexDone $running.Record)) { $parts += if (Get-CodexRun $running.Base) { 'Codex проверяет.' } else { 'Итога Codex нет.' } }
		return $parts -join ' '
	}
	if (Test-DesignFlow) {
		if ($state.checkpoints.Count -gt 1) { $parts += "Точек: $($state.checkpoints.Count - 1)." }
		if ($state.passes.Count) { $parts += "Проходов ревью: $($state.passes.Count) из $designPassLimit." }
		return $parts -join ' '
	}
	if ($state.checkpoints.Count) { $parts += "Точек: $($state.checkpoints.Count - 1), $(Get-Watcher) проверил до $($state.reviewed)." }
	if ($state.passes.Count) { $parts += "Проходов ревью: $($state.passes.Count), чистых подряд: $($state.cleanInRow)." }
	$parts -join ' '
}

# ---- Steps ----

function Assert-Phase {
	param([string[]]$Phases, [string]$What)
	if ($state.phase -notin $Phases) {
		$action = Get-Action $Agent
		throw "$What is not possible now: the phase is $($state.phase). $(if ($action) { "The next action: $action" } else { 'Wait for the other agent: ImplStep wait.' })"
	}
}

function Add-Checkpoint {
	param([string]$Text)
	$snapshot = New-Snapshot "Impl checkpoint: $Text"
	$repos = @(foreach ($tree in @(Get-WorkTrees | Select-Object -Skip 1)) {
		$other = New-Snapshot "Impl checkpoint: $Text" $tree.worktree
		[ordered]@{ repository = $tree.repository; worktree = $tree.worktree; commit = $other.Commit; tree = $other.Tree; head = $other.Head }
	})
	$latest = @($state.checkpoints)[-1]
	# Without a change in any worktree, the checkpoint would repeat the latest one.
	if ($latest -and $latest.tree -eq $snapshot.Tree -and -not @($repos | Where-Object { (Get-SnapshotTree $latest $_.worktree) -ne $_.tree }).Count) { return $null }
	$entry = [ordered]@{ n = $(if ($latest) { $latest.n + 1 } else { 0 }); commit = $snapshot.Commit; tree = $snapshot.Tree; head = $snapshot.Head; repos = $repos; at = (Get-Now); note = $Text }
	$state.checkpoints = @(@($state.checkpoints) + $entry)
	$entry
}

if ($Step -eq 'wait') {
	$watch = [Diagnostics.Stopwatch]::StartNew()
	$limit = $null
	while ($true) {
		$state = Read-State
		# A design work waits longer without -Seconds: a call of wait is a turn of the agent, which reads its whole context.
		if ($null -eq $limit) { $limit = if (-not $PSBoundParameters.ContainsKey('Seconds') -and (Test-DesignFlow)) { if ($Agent -eq 'Claude') { $designWaitClaude } else { $designWaitCodex } } else { $Seconds } }
		$action = Get-Action $Agent
		if ($action) { Write-Action $action; exit 0 }
		if ($watch.Elapsed.TotalSeconds -ge [Math]::Max(1, $limit)) { break }
		Start-Sleep -Seconds 2
	}
	[Console]::Out.WriteLine("Новых событий нет ($(Get-Status)). Снова: ``ImplStep wait``.")
	exit 0
}

# A review pass of a work that follows specifications checks them first (Common\ImplSpec.ps1), outside the lock: GetPR
# can take some seconds, and the steps of the other agent wait for the lock at most 20 seconds.
# The changes are given to the agents only when the pass starts: a step that the checks refuse keeps them for the next one.
$specCheck = $null
if ($Step -eq 'pass' -and (Read-State).kind -ne 'design') {
	$line = @(& (Get-Process -Id $PID).Path -NoProfile -NonInteractive -File (Join-Path $PSScriptRoot 'ImplSpec.ps1') -Folder $Folder 2>$null | ForEach-Object { "$_" } | Where-Object { $_.Trim() }) | Select-Object -Last 1
	$specCheck = if ($line) { try { $line | ConvertFrom-Json } catch { $null } }
}
$specText = $specCheck.writer

# Marks the changes of the specifications in Spec.json as given to the agents (Set-SpecChangesDelivered of Works.ps1).
function Set-SpecDelivered {
	param([string[]]$Keys)
	if (-not @($Keys).Count) { return }
	$file = Join-Path $Folder 'Spec.json'
	$data = try { [IO.File]::ReadAllText($file) | ConvertFrom-Json } catch { return }
	foreach ($change in @($data.specs | ForEach-Object { $_.changes } | Where-Object { $_ })) {
		if ("$($change.url)|$($change.from)|$($change.to)" -in $Keys) { $change | Add-Member -NotePropertyName delivered -NotePropertyValue $true -Force }
	}
	[IO.File]::WriteAllText($file, (ConvertTo-Json -InputObject $data -Depth 6), $utf8)
}

$text = $null
Use-Lock {
	$script:state = Read-State
	switch ($Step) {
		'status' {
			$action = Get-Action $Agent
			$script:text = "$(Get-Status)`n`n$(if ($action) { $action } else { 'Жди напарника: `ImplStep wait`.' })"
		}
		'begin' {
			if (-not @($state.checkpoints).Count) {
				$entry = Add-Checkpoint 'начало работы'
				$state.reviewed = 0
				Save-State $state
			}
			$script:text = "Checkpoint 0: $(@($state.checkpoints)[0].commit)"
		}
		'plan' {
			Assert-Phase 'plan' 'The plan step'
			Assert-File "Plan_$Agent.md" 'Your plan'
			if (-not $state.plan.submitted.Contains($Agent)) { $state.plan.submitted[$Agent] = Get-Now }
			$other = if ($Agent -eq 'Codex') { 'Claude' } else { 'Codex' }
			if ($state.plan.submitted.Contains($other)) { $state.phase = 'consensus' }
			Save-State $state
			$action = Get-Action $Agent
			$script:text = if ($action) { $action } elseif ($state.phase -eq 'plan') { "План сдан. Жди план $($other): ``ImplStep wait``." } else { "Оба плана готовы. Прочитай план $(Get-Writer): ``$(Join-Path $Folder "Plan_$(Get-Writer).md")``. $(Get-Writer) сводит планы в ``Plan.md``, и шаг даст его тебе на проверку: ``ImplStep wait``." }
		}
		'merged' {
			if ($Agent -ne (Get-Writer)) { throw "$(Get-Writer) merges the plans: $(Get-Watcher) agrees with Plan.md (agree) or objects (object)." }
			Assert-Phase 'consensus' 'The merged step'
			Assert-File 'Plan.md' 'The merged plan'
			$revisions = @($state.plan.revisions)
			$rounds = @($state.plan.answers | Where-Object { $_.state -eq 'objected' }).Count
			$hash = Get-FileHash256 'Plan.md'
			if ($revisions.Count -and -not @($state.plan.answers | Where-Object { $_.revision -eq $revisions[-1].n }).Count) {
				if ($revisions[-1].hash -eq $hash) { throw "$(Get-Watcher) has not answered revision $($revisions[-1].n) yet: ImplStep wait." }
				# Plan.md changed before the watcher answered: the revision gets the new text.
				$revisions[-1].hash = $hash
				$revisions[-1].at = Get-Now
				$state.plan.revisions = $revisions
				Save-State $state
				$script:text = "Ревизия $($revisions[-1].n) ``Plan.md`` обновлена и передана $(Get-Watcher). Жди его ответа: ``ImplStep wait``."
				return
			}
			if ($Final -and $rounds -lt $objectionLimit) { throw "-Final ends the consensus without $(Get-Watcher) only after $objectionLimit rounds of objections; there were $rounds." }
			$n = $revisions.Count + 1
			$state.plan.revisions = @($revisions + [ordered]@{ n = $n; hash = $hash; at = (Get-Now); final = [bool]$Final })
			if ($Final) { $state.phase = 'implement' }
			Save-State $state
			$script:text = if ($Final) { Get-Action (Get-Writer) } else { "Ревизия $n ``Plan.md`` передана $(Get-Watcher). Жди его ответа: ``ImplStep wait``." }
		}
		{ $_ -in 'agree', 'object' } {
			if ($Agent -ne (Get-Watcher)) { throw "$(Get-Watcher) agrees with Plan.md or objects; $(Get-Writer) merges the plans (merged)." }
			Assert-Phase 'consensus' "The $Step step"
			$revision = @($state.plan.revisions)[-1]
			if (-not $revision) { throw "$(Get-Writer) has not merged the plans into Plan.md yet: ImplStep wait." }
			if (@($state.plan.answers | Where-Object { $_.revision -eq $revision.n }).Count) { throw "You answered revision $($revision.n) already: ImplStep wait." }
			if ((Get-FileHash256 'Plan.md') -ne $revision.hash) { throw "Plan.md changed after revision $($revision.n): wait for the next revision (ImplStep wait)." }
			if ($Step -eq 'object' -and -not ((Read-Text (Get-PlanNotesFile)) -match "(?m)^##\s+Ревизия\s+$($revision.n)\b")) { throw "Write your objections into $(Join-Path $Folder (Get-PlanNotesFile)) under the heading ""## Ревизия $($revision.n)"" first." }
			$state.plan.answers = @(@($state.plan.answers) + [ordered]@{ revision = $revision.n; state = $(if ($Step -eq 'agree') { 'agreed' } else { 'objected' }); at = (Get-Now) })
			if ($Step -eq 'agree') { $state.phase = 'implement' }
			Save-State $state
			$script:text = if ($Step -eq 'agree') { "План согласован, $(Get-Writer) начинает работу. Жди его точек: ``ImplStep wait``." } else { "Возражения к ревизии $($revision.n) переданы $(Get-Writer). Жди новую ревизию: ``ImplStep wait``." }
		}
		'checkpoint' {
			if ($Agent -ne (Get-Writer)) { throw "$(Get-Writer) sets the checkpoints: $(Get-Watcher) reviews them (ImplStep wait)." }
			# A design work sets checkpoints for the journal before the review too; nobody reviews them. So does an important
			# implementation, also before the code and after the acceptance.
			Assert-Phase $(if (Test-DesignFlow) { 'research', 'questions', 'write', 'review' } elseif (Test-ImportantImpl) { 'decisions', 'confirm', 'implement', 'review', 'rework' } else { 'implement', 'review' }) 'A checkpoint'
			$pass = if (Test-ImportantImpl) { Get-LastImportantPass } else { Get-LastPass }
			if ($state.phase -eq 'review' -and -not (Test-PassComplete $pass)) { throw "Review pass $($pass.n) runs: do not change the code until it ends (ImplStep wait)." }
			if (-not "$Note".Trim()) { throw 'Give -Note: what you did, which decision you made and why, and what comes next. The note goes into Journal.md, from which another session continues the work.' }
			$entry = Add-Checkpoint $Note.Trim()
			Add-JournalEntry $(if ($entry) { "точка $($entry.n)" } else { "заметка без изменений кода после точки $(@($state.checkpoints)[-1].n)" }) $Note
			if (-not $entry) {
				$script:text = "Изменений после точки $(@($state.checkpoints)[-1].n) нет: новая точка не нужна. Заметка записана в журнал.$(Get-OpenRemarksText)"
			} else {
				# In the review phase, the next pass reviews the fixes.
				if ($state.phase -eq 'review') { $state.reviewed = $entry.n }
				Save-State $state
				$previous = @($state.checkpoints)[-2]
				$who = if ($state.phase -ne 'implement' -or (Test-ImportantImpl)) { '' } elseif ((Get-Writer) -eq 'Claude') { ' Codex её проверит, его замечания придут сами.' } else { " $(Get-Watcher) её проверит: его замечания придут в выводе следующих шагов." }
				$size = if (@(Get-WorkTrees).Count -gt 1) { ":$(Get-DiffText $previous $entry)`n" } else { " (``$(Get-Short $entry.commit)``, $(Get-ShortStat $previous.commit $entry.commit))." }
				$script:text = "Точка $($entry.n) сохранена$size$who$(Get-OpenRemarksText)"
			}
		}
		'reviewed' {
			if ($Agent -ne (Get-Watcher)) { throw "$(Get-Watcher) reviews the checkpoints." }
			# The writer can start a pass, or publish a DBD, while the watcher reviews a checkpoint: the remarks of that
			# checkpoint still go to the writer.
			Assert-Phase 'implement', 'review', 'loop-claude', 'research-check' 'The reviewed step'
			$latest = @($state.checkpoints)[-1]
			$n = if ($Checkpoint -ge 0) { $Checkpoint } else { $latest.n }
			if ($state.phase -eq 'implement' -and ($n -gt $latest.n -or $n -lt $state.reviewed)) { throw "Give -Checkpoint from $($state.reviewed) to $($latest.n)." }
			$remarks = @(Read-Entries (Get-RemarksFile) 'R\d+')
			# A remark in another form would never reach the writer: the step refuses such a file.
			$stray = @(((Read-Text (Get-RemarksFile)) -split '\r?\n') | Where-Object { $_ -match '^\s*(#{1,6}\s*\**|\*\*)R\d+' -and $_ -notmatch '^##\s+R\d+(?![\w.])' })
			if ($stray.Count) { throw "$(Join-Path $Folder (Get-RemarksFile)) has remarks that are not headings ""## R<n> ..."": $($stray[0].Trim()). Fix your file, then call the step again." }
			$duplicates = @($remarks | Group-Object Id | Where-Object Count -GT 1 | ForEach-Object Name)
			if ($duplicates.Count) { throw "$(Get-RemarksFile) has the remark $($duplicates -join ', ') twice: give each remark its own number." }
			$known = @($state.published)
			$new = @($remarks | Where-Object { $_.Id -notin $known })
			$state.published = @($known + @($new | ForEach-Object Id))
			$newText = "Новых замечаний: $($new.Count)$(if ($new.Count) { " ($(@($new | ForEach-Object Id) -join ', ')): $(Get-Writer) получит их сам" })."
			if ($state.phase -eq 'research-check') {
				# The check of the research ends with this step: Codex answers the remarks and asks the user.
				$state.phase = 'questions'
				$state.design.researchCheckedAt = Get-Now
				Add-JournalEntry 'проверка исследования' "$(Get-Watcher) проверил ``Research.md``. Замечаний: $($new.Count)$(if ($new.Count) { " ($(@($new | ForEach-Object Id) -join ', '))" })."
				$script:text = "Исследование проверено. $newText Твоя следующая работа — проход ревью DBD, когда Codex задаст мне вопросы и напишет текст: ``ImplStep wait``. Ожидание может длиться час и больше."
			} elseif ($state.phase -eq 'implement') {
				$state.reviewed = $n
				$script:text = "Точка $n проверена. $newText Жди следующую точку: ``ImplStep wait``."
			} elseif ($state.phase -eq 'loop-claude') {
				$script:text = "$newText DBD уже опубликован, идёт цикл ревью PR: такие замечания разбирает этот цикл. ``ImplStep wait``."
			} else {
				$script:text = "$newText Claude уже начал проход ревью: ``ImplStep wait``."
			}
			Save-State $state
		}
		'researched' {
			if (-not (Test-DesignFlow)) { throw 'The step researched is for a design work of the current version (design.flow 2): a design work of an earlier version has no research and no questions. ImplStep status.' }
			if ($Agent -ne (Get-Writer)) { throw "$(Get-Writer) writes the research: ImplStep wait." }
			Assert-Phase 'research' 'The researched step'
			Assert-File 'Research.md' 'The research'
			if ((Read-Text 'Research.md') -notmatch '(?m)^##\s+Вопросы') { throw "$(Join-Path $Folder 'Research.md') has no section ""## Вопросы"": add it, with the line «Вопросов нет.» when there are no questions." }
			$state.design.researchedAt = Get-Now
			$state.phase = 'research-check'
			if (Test-Important) {
				# The task of the Fable subagent of Claude: Prompts\Design research check.md.
				$next = 1 + [int](@(Read-Entries (Get-RemarksFile) 'R\d+' | ForEach-Object { [int]$_.Id.Substring(1) }) + 0 | Measure-Object -Maximum).Maximum
				$values = @{
					TASK_FILE = Join-Path $Folder 'Task.md'
					WORKTREE = $state.worktree
					BRANCH = $state.branch
					GUIDE = $guidePath
					RESEARCH_FILE = Join-Path $Folder 'Research.md'
					APPROACH_FILE = Join-Path $Folder 'Review\ResearchCheck_Approach.md'
					REMARKS_FILE = Join-Path $Folder (Get-RemarksFile)
					NEXT = "$next"
				}
				$null = New-Item -ItemType Directory -Force (Join-Path $Folder 'Review')
				[IO.File]::WriteAllText((Join-Path $Folder 'Review\ResearchCheck_Prompt.md'), (Format-AgentTemplate ([IO.File]::ReadAllText((Join-Path $promptsFolder 'Design research check.md'))) $values), $utf8)
			}
			Save-State $state
			Add-JournalEntry 'исследование' $(if ("$Note".Trim()) { $Note } else { "Исследование записано: ``$(Join-Path $Folder 'Research.md')``." })
			$script:text = "Исследование передано $(Get-Watcher) на проверку. Жди его замечаний: ``ImplStep wait``."
		}
		'answered' {
			if (-not (Test-DesignFlow)) { throw 'The step answered is for a design work of the current version (design.flow 2): a design work of an earlier version has no research and no questions. ImplStep status.' }
			if ($Agent -ne (Get-Writer)) { throw "$(Get-Writer) asks the user the questions of the research: ImplStep wait." }
			Assert-Phase 'questions' 'The answered step'
			if (-not "$Note".Trim()) { throw 'Give -Note: the answers of the user in short, or "вопросов нет". The note goes into Journal.md.' }
			$replies = @(Get-ReplyIds)
			$open = @($state.published | Where-Object { $_ -and $_ -notin $replies })
			if ($open.Count) { throw "Answer these remarks of $(Get-Watcher) in $(Join-Path $Folder (Get-RepliesFile)) first (## <id>: <decision> — <text>): $($open -join ', ')." }
			$state.design.answeredAt = Get-Now
			$state.phase = 'write'
			Save-State $state
			Add-JournalEntry 'ответы на вопросы' $Note
			$script:text = Get-Action $Agent
		}
		'decided' {
			if (-not (Test-ImportantImpl)) { throw 'The step decided is for an important implementation (Impl -Important).' }
			if ($Agent -ne 'Claude') { throw 'Claude writes the decisions.' }
			Assert-Phase 'decisions' 'The decided step'
			Assert-File 'Decisions.md' 'The decisions'
			$decisions = Read-Text 'Decisions.md'
			$missing = @('Границы', 'Подход', 'Аналоги', 'Допущения', 'Контракт', 'Проверка', 'Потребителям', 'Вопросы' | Where-Object { $decisions -notmatch "(?m)^##\s+$_" })
			if ($missing.Count) {
				$names = @($missing | ForEach-Object { '"## ' + $_ + '"' }) -join ', '
				throw "$(Join-Path $Folder 'Decisions.md') has no sections $names. Add them: a section without content says so, such as «Вопросов нет.»."
			}
			$state.important.decidedAt = Get-Now
			$null = Add-Checkpoint 'решения до кода'
			# The check and the acceptance see the changes since the newest merge base, as a review pass does: a merge of the
			# base branch after the last pass does not bring its changes in.
			$current = @($state.checkpoints)[-1]
			foreach ($tree in @(Get-WorkTrees)) {
				$commit = Get-SnapshotCommit $current $tree.worktree
				if ($commit) { Update-Base $tree $commit }
			}
			Add-JournalEntry 'решения до кода' $(if ("$Note".Trim()) { $Note } else { "Решения записаны: ``$(Join-Path $Folder 'Decisions.md')``." })
			# After a finished round, the decisions describe the code: the acceptance comes at once.
			if ($state.important.retro -eq 'finished') { New-Acceptance } else { New-DecisionsCheck 'opus' }
			Save-State $state
			$script:text = Get-Action $Agent
		}
		{ $_ -in 'confirmed', 'recheck' } {
			if (-not (Test-ImportantImpl)) { throw "The step $Step is for an important implementation (Impl -Important)." }
			if ($Agent -ne 'Claude') { throw 'Claude shows the user the decisions.' }
			Assert-Phase 'confirm' "The $Step step"
			$check = Get-LastCheck
			$open = @(Get-OpenCheckIds $check "Check$($check.n)" (Get-ModelTitle $check.model) 'D' 'DX')
			if ($open.Count) { throw "Answer these findings in $(Join-Path $Folder 'Replies_Claude.md') first (## <id>: <decision> — <text>): $($open -join ', ')." }
			if ($Step -eq 'confirmed') {
				if (-not "$Note".Trim()) { throw 'Give -Note: the answers of the user in short. The note goes into Journal.md.' }
				$state.important.confirmedAt = Get-Now
				$state.phase = 'implement'
				Add-JournalEntry 'решения подтверждены' $Note
			} else {
				$modelName = if ("$Model".Trim()) { "$Model".Trim().ToLowerInvariant() } else { 'opus' }
				if ($modelName -notin 'opus', 'fable') { throw 'Give -Model opus or -Model fable.' }
				if (@($state.important.checks | Where-Object { $_ }).Count -ge $checkLimit) { throw "The decisions had $checkLimit checks: confirm them with the user (ImplStep confirmed -Note)." }
				New-DecisionsCheck $modelName
			}
			Save-State $state
			$script:text = Get-Action $Agent
		}
		{ $_ -eq 'ready' -and (Test-DesignFlow) } {
			# A design pass whose blockers the writer all rejected ends the review: a new pass of the same text gives nothing.
			if ($Agent -ne (Get-Writer)) { throw "$(Get-Writer) ends the review of the DBD: ImplStep wait." }
			Assert-Phase 'review' 'The ready step'
			$last = Get-LastPass
			if (-not (Test-PassComplete $last)) { throw "Review pass $($last.n) runs still: ImplStep wait." }
			$replies = @(Get-ReplyIds)
			$open = @($state.published | Where-Object { $_ -and $_ -notin $replies })
			$open += @(Read-Entries "Review\Pass$($last.n)_Codex.md" "X$($last.n)\.\d+" | ForEach-Object Id | Where-Object { $_ -notin $replies })
			$open += @(Read-Entries "Review\Pass$($last.n)_Claude.md" "S$($last.n)\.\d+" | ForEach-Object Id | Where-Object { $_ -notin $replies })
			if ($open.Count) { throw "Answer these remarks and findings in $(Join-Path $Folder (Get-RepliesFile)) first (## <id>: <decision> — <text>): $($open -join ', ')." }
			if (-not (Test-DesignBlockersRejected $last)) { throw "Review pass $($last.n) has blockers that you did not reject: fix them, and start the next pass (ImplStep pass). ready ends the review only when you rejected each blocker (## <id>: отклонено — ...)." }
			$snapshot = New-Snapshot 'Impl: проверка правок после прохода ревью DBD'
			$state.design.rejected = $last.n
			$state.design.rejectedChanged = $snapshot.Tree -ne $last.tree
			$state.design.limit = $false
			$state.design.reviewedAt = Get-Now
			$state.phase = 'publish'
			Save-State $state
			Add-JournalEntry 'конец ревью DBD' "Блокеры прохода $($last.n) отклонены с доводами: ревью закончено$(if ($state.design.rejectedChanged) { '; правки после прохода не прошли ревью' })."
			$script:text = Get-Action $Agent
			break
		}
		'ready' {
			if (Test-Design) { throw 'A design work of this version has no review passes and no step ready: ImplStep status.' }
			if (-not (Test-ImportantImpl)) { throw 'The step ready is for an important implementation (Impl -Important).' }
			if ($Agent -ne 'Claude') { throw 'Claude ends the review.' }
			Assert-Phase 'review', 'rework' 'The ready step'
			if ($state.phase -eq 'review') {
				$last = Get-LastImportantPass
				if (-not (Test-PassComplete $last)) { throw "Review pass $($last.n) runs still: it needs the result of the subagent (ImplStep result) and that of Codex (ImplStep wait)." }
				$open = @(Get-OpenCheckIds $last "Pass$($last.n)" 'Claude' 'S' 'X')
				if ($open.Count) { throw "Answer these findings in $(Join-Path $Folder 'Replies_Claude.md') first (## <id>: <decision> — <text>): $($open -join ', ')." }
				# The fixes after the last pass of the stage: no pass reviewed them, the acceptance sees them.
				$entry = Add-Checkpoint "исправления после прохода ревью $($last.n)"
				# A pass that is not clean ends its stage too when Claude rejected its blockers and important findings, or kept
				# the code: a new pass gives nothing, and the acceptance sees the rejected findings and the fixes of the trifles.
				$unchanged = (Get-SnapshotKey @($state.checkpoints)[-1]) -eq (Get-SnapshotKey $last)
				$rejected = Test-SeriousRejected $last
				if (-not (Test-StageEnd $last) -and -not $unchanged -and -not $rejected) { throw "Review pass $($last.n) is not clean, and the code changed after it: start the next pass (ImplStep pass), which reviews the fixes. ready without a pass is only for a pass whose each blocker and important finding you rejected, or after which the code did not change." }
				if ($entry) { Add-JournalEntry "точка $($entry.n)" "Исправления после прохода ревью $($last.n), без нового прохода." }
				if (-not (Test-StageEnd $last)) { Add-JournalEntry 'конец проходов ревью' $(if ($rejected) { "Блокеры и важные находки прохода $($last.n) отклонены." } else { "На все находки прохода $($last.n) есть ответы, код после него не менялся." }) }
				$last.readyAt = Get-Now
			} else {
				$acceptance = Get-LastAcceptance
				$open = @(Get-OpenCheckIds $acceptance "Acceptance$($acceptance.n)" 'Fable' 'A' 'AX')
				if ($open.Count) { throw "Answer these findings in $(Join-Path $Folder 'Replies_Claude.md') first (## <id>: <decision> — <text>): $($open -join ', ')." }
				$current = New-Snapshot 'Impl: проверка изменений после приёмки'
				if ($current.Tree -ne $acceptance.tree -or @(Get-WorkTrees | Select-Object -Skip 1 | Where-Object { (New-Snapshot 'Impl: проверка изменений после приёмки' $_.worktree).Tree -ne (Get-SnapshotTree $acceptance $_.worktree) }).Count) {
					throw "The code changed after acceptance $($acceptance.n): start a review pass over the changes (ImplStep pass)."
				}
			}
			# The next: an acceptance after the passes before the first one, or after a finding of the approach; else the end.
			$lastAcceptance = Get-LastAcceptance
			$another = $state.phase -eq 'review' -and ((Get-AcceptedCount) -eq 0 -or (([int]$lastAcceptance.approach + [int]$lastAcceptance.codex.approach) -gt 0 -and @($state.important.acceptances | Where-Object { $_ }).Count -lt $acceptanceLimit))
			if ($another) {
				New-Acceptance
			} else {
				$state.phase = 'done'
				$state.finishedAt = Get-Now
				$state.endedAt = $state.finishedAt
				Add-JournalEntry 'конец раунда' "Приёмок: $(@($state.important.acceptances | Where-Object { $_ }).Count), проходов ревью: $(@(Get-ImportantPasses).Count)."
			}
			Save-State $state
			$script:text = Get-Action $Agent
		}
		{ $_ -eq 'pass' -and (Test-ImportantImpl) } {
			if ($Agent -ne 'Claude') { throw 'Claude starts a review pass.' }
			Assert-Phase 'implement', 'review', 'rework' 'A review pass'
			$last = Get-LastImportantPass
			$acceptance = Get-LastAcceptance
			$stage = Get-AcceptedCount
			$open = @()
			if ($state.phase -eq 'review') {
				if (-not (Test-PassComplete $last)) { throw "Review pass $($last.n) runs still: it needs the result of the subagent (ImplStep result) and that of Codex (ImplStep wait)." }
				if (Test-StageEnd $last) { throw "Review pass $($last.n) is clean: fix the rest without a new pass, and call ImplStep ready." }
				$open = @(Get-OpenCheckIds $last "Pass$($last.n)" 'Claude' 'S' 'X')
			} elseif ($state.phase -eq 'rework') {
				$open = @(Get-OpenCheckIds $acceptance "Acceptance$($acceptance.n)" 'Fable' 'A' 'AX')
			}
			if ($open.Count) { throw "Answer these findings in $(Join-Path $Folder 'Replies_Claude.md') first (## <id>: <decision> — <text>): $($open -join ', ')." }
			$null = Add-Checkpoint 'перед проходом ревью'
			$current = @($state.checkpoints)[-1]
			if ($state.phase -eq 'review' -and (Get-SnapshotKey $current) -eq (Get-SnapshotKey $last)) { throw "The code did not change after review pass $($last.n): fix its findings first, or, when you rejected its blockers and important findings, call ImplStep ready." }
			if ($state.phase -eq 'rework' -and (Get-SnapshotKey $current) -eq (Get-SnapshotKey $acceptance)) { throw "The code did not change after acceptance $($acceptance.n): without changes, call ImplStep ready." }
			foreach ($tree in @(Get-WorkTrees)) {
				$commit = Get-SnapshotCommit $current $tree.worktree
				if ($commit) { Update-Base $tree $commit }
			}
			$k = @($state.passes).Count + 1
			# A pass after an acceptance reviews only the changes since it, or since the pass before it in its stage.
			$previous = @(Get-ImportantPasses | Where-Object { [int]$_.stage -eq $stage }) | Select-Object -Last 1
			$focus = if ($stage -gt 0) {
				$since = if ($previous) { $previous } else { $acceptance }
				"Это проход после приёмки $($acceptance.n): остальной код уже прошёл ревью и приёмку. Проверь только изменения после $(if ($previous) { "прохода $($previous.n)" } else { "приёмки $($acceptance.n)" }): $(Get-DiffText $since $current), и код, на который они влияют. Прошлые находки и ответы на них — в файле ответов."
			} elseif ($previous) {
				"Это проход $k. Прочитай изменения целиком, но прежде всего проверь, верно ли исправлены находки прохода $($previous.n) ($(Get-ResultFiles $previous "Pass$($previous.n)" 'Claude')) и не сломали ли исправления соседний код. Изменения с прохода $($previous.n): $(Get-DiffText $previous $current)."
			}
			$pass = [ordered]@{ n = $k; stage = $stage; commit = $current.commit; tree = $current.tree; repos = @($current.repos | Where-Object { $_ }); at = (Get-Now); published = @(); results = [ordered]@{}; codex = [ordered]@{ effort = $codexCheckEffort }; spec = $(if ($specCheck.writer) { $specCheck.writer }); specReview = $(if ($specCheck.reviewer) { $specCheck.reviewer }) }
			$state.passes = @(@($state.passes) + $pass)
			$state.reviewed = $current.n
			$state.phase = 'review'
			$values = @{
				K = "$k"
				WORKTREE = $state.worktree
				BRANCH = $state.branch
				DIFF = Get-DiffText $null $current
				MORE_WORKTREES = Get-MoreWorktreesText
				TASK_FILE = Join-Path $Folder 'Task.md'
				PLAN_FILE = $(if ((Read-Text 'Plan.md').Trim()) { Join-Path $Folder 'Plan.md' })
				DECISIONS = Get-DecisionsLine
				REPLIES_FILE = $(if ((Read-Text 'Replies_Claude.md').Trim()) { Join-Path $Folder 'Replies_Claude.md' })
				FOCUS = $focus
				SPEC = $specCheck.reviewer
			}
			Write-CheckPrompts "Pass$k" 'Impl review.md' $values 'Claude' 'S' 'X'
			Save-State $state
			Set-SpecDelivered @($specCheck.keys)
			Add-JournalEntry "проход ревью $k" "Снимок ``$($current.commit)``$(if ($stage) { ", после приёмки $($acceptance.n)" })."
			$script:text = Get-Action $Agent
			break
		}
		{ $_ -eq 'result' -and (Test-ImportantImpl) } {
			# Claude gives the result of its subagent, and Common\ImplCheck.ps1 that of Codex: Target takes it, the entry of
			# the check or its part of Codex. The phase moves when the check has both (Complete-Check).
			Assert-Phase 'decisions-check', 'review', 'acceptance' 'The result step'
			$byCodex = $Agent -eq 'Codex'
			$running = Get-RunningCheck
			$record = $running.Record
			$ownDone = if ($state.phase -eq 'review') { $record.results.Contains('Claude') } else { [bool]$record.resultAt }
			if ($byCodex) {
				if (-not $record.codex) { throw "Codex does not check this: $($running.Base) has no part of Codex." }
				if ($record.codex.resultAt) { throw "$($running.Base) has the result of Codex already." }
				$target = $record.codex
			} else {
				if ($ownDone -and (Test-CodexDone $record)) { throw "$($running.Base) has its results already: ImplStep status." }
				if ($ownDone) { throw "$($running.Base) has the result of the subagent already: wait for the result of Codex (ImplStep wait)." }
				$target = $record
			}
			$name = "Review\$($running.Base)_$(if ($byCodex) { 'Codex' } else { $running.Own }).md"
			$who = if ($byCodex) { ' (Codex)' }
			if ($state.phase -eq 'decisions-check') {
				$findings = @(Read-ResultFindings $name $(if ($byCodex) { 'DX' } else { 'D' }) $record.n @('Мой подход') @('стоит изменить', 'мелочь'))
				$target.findings = $findings.Count
				$target.change = Get-WeightCount $findings 'стоит изменить'
				$target.questions = Get-QuestionCount $name
				$target.resultAt = Get-Now
				Add-JournalEntry "итог проверки решений $($record.n)$who" "Находок: $($findings.Count), «стоит изменить»: $($target.change), вопросов: $($target.questions)."
			} elseif ($state.phase -eq 'review') {
				$findings = @(Read-ResultFindings $name $(if ($byCodex) { 'X' } else { 'S' }) $record.n @() @('блокер', 'важно', 'мелочь'))
				$serious = Get-WeightCount $findings 'блокер|важно'
				if ($byCodex) {
					$target.findings = $findings.Count
					$target.serious = $serious
					$target.resultAt = Get-Now
				} else {
					$record.results['Claude'] = [ordered]@{ findings = $findings.Count; serious = $serious; at = (Get-Now) }
				}
				Add-JournalEntry "итог прохода ревью $($record.n)$who" "Блокеров и важных находок: $serious, всего находок: $($findings.Count)."
			} else {
				$findings = @(Read-ResultFindings $name $(if ($byCodex) { 'AX' } else { 'A' }) $record.n @() @('подход', 'стоит изменить', 'мелочь'))
				$target.findings = $findings.Count
				$target.approach = Get-WeightCount $findings 'подход'
				$target.change = Get-WeightCount $findings 'стоит изменить'
				$target.questions = Get-QuestionCount $name
				# Whether the decisions before the code showed each finding: the measure of the template. Decisions that were
				# written after the code describe it, and do not count.
				$target.seenInDecisions = if ($state.important.confirmedAt) { @($findings | Where-Object { $_.Text -match 'Видно в решениях:\s*да' }).Count }
				$target.resultAt = Get-Now
				Add-JournalEntry "итог приёмки $($record.n)$who" "Находок: $($findings.Count) (подход: $($target.approach), «стоит изменить»: $($target.change)$(if ($null -ne $target.seenInDecisions) { ", видно в решениях: $($target.seenInDecisions)" })), вопросов: $($target.questions)."
			}
			# The Codex session of the run, for the usage of the round (ImplUsage.ps1).
			if ($byCodex) { $target.session = [string](Get-CodexRun $running.Base).session }
			Complete-Check
			Save-State $state
			$action = Get-Action $Agent
			$script:text = if ($byCodex) { 'Итог Codex принят.' } elseif ($action) { $action } else { 'Итог субагента принят. Codex ещё проверяет: жди его итога — `ImplStep wait`. Рабочую копию пока не меняй.' }
			break
		}
		'nocodex' {
			# Codex gives no result, such as without its quota, and the user decided: the check goes on without Codex.
			if (-not (Test-ImportantImpl)) { throw 'The step nocodex is for an important implementation (Impl -Important).' }
			if ($Agent -ne 'Claude') { throw 'Claude leaves Codex out, after the user said so.' }
			Assert-Phase 'decisions-check', 'review', 'acceptance' 'The nocodex step'
			$running = Get-RunningCheck
			if (Test-CodexDone $running.Record) { throw "$($running.Base) has the result of Codex already, or has no part of Codex: ImplStep status." }
			if (-not "$Note".Trim()) { throw 'Give -Note: why Codex gives no result, and the decision of the user. The note goes into Journal.md.' }
			$run = Get-CodexRun $running.Base
			if ($run) { throw "The check by Codex runs (process $($run.pid)): stop its command first, or wait for its result (ImplStep wait)." }
			$running.Record.codex.skipped = $true
			$running.Record.codex.note = $Note.Trim()
			$running.Record.codex.resultAt = Get-Now
			Add-JournalEntry "$($running.What) без Codex" $Note
			Complete-Check
			Save-State $state
			$action = Get-Action $Agent
			$script:text = if ($action) { $action } else { 'Codex не проверяет. Когда субагент закончит: `ImplStep result`.' }
		}
		{ $_ -eq 'pass' -and (Test-DesignFlow) } {
			if ($Agent -ne (Get-Writer)) { throw "$(Get-Writer) starts a review pass of the DBD: ImplStep wait." }
			Assert-Phase 'write', 'review' 'A review pass'
			$last = Get-LastPass
			if ($state.phase -eq 'review' -and -not (Test-PassComplete $last)) { throw "Review pass $($last.n) runs still: ImplStep wait." }
			if (@($state.passes).Count -ge $designPassLimit) { throw "The DBD had $designPassLimit review passes: ImplStep status." }
			$replies = @(Get-ReplyIds)
			$open = @($state.published | Where-Object { $_ -and $_ -notin $replies })
			if ($last) {
				$open += @(Read-Entries "Review\Pass$($last.n)_Codex.md" "X$($last.n)\.\d+" | ForEach-Object Id | Where-Object { $_ -notin $replies })
				$open += @(Read-Entries "Review\Pass$($last.n)_Claude.md" "S$($last.n)\.\d+" | ForEach-Object Id | Where-Object { $_ -notin $replies })
			}
			if ($open.Count) { throw "Answer these remarks and findings in $(Join-Path $Folder (Get-RepliesFile)) first (## <id>: <decision> — <text>): $($open -join ', ')." }
			$null = Add-Checkpoint "перед проходом ревью $(@($state.passes).Count + 1)"
			$current = @($state.checkpoints)[-1]
			if ($last -and $current.tree -eq $last.tree) { throw "The DBD did not change after review pass $($last.n): fix its blocking findings first, or, when you rejected each of them, end the review with ImplStep ready." }
			Update-Base $state $current.commit
			$state.reviewed = $current.n
			$k = @($state.passes).Count + 1
			$pass = [ordered]@{ n = $k; commit = $current.commit; tree = $current.tree; repos = @(); at = (Get-Now); published = @($state.published | Where-Object { $_ }); results = [ordered]@{} }
			$state.passes = @(@($state.passes) + $pass)
			$state.phase = 'review'
			if (-not $state.design.writtenAt) { $state.design.writtenAt = Get-Now }
			# The task of each subagent: Prompts\Design review.md with the values of the pass and of the reviewer.
			$template = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $PSScriptRoot) 'Prompts\Design review.md'))
			$null = New-Item -ItemType Directory -Force (Join-Path $Folder 'Review')
			foreach ($who in 'Claude', 'Codex') {
				$values = @{
					K = "$k"
					PREFIX = $(if ($who -eq 'Codex') { 'X' } else { 'S' })
					WORKTREE = $state.worktree
					BRANCH = $state.branch
					JOB = $state.job
					DIFF = Get-DiffText $null $current
					SINCE = $(if ($last) { "Изменения с прохода $($last.n): $(Get-DiffText $last $current)." })
					TASK_FILE = Join-Path $Folder 'Task.md'
					RESEARCH_FILE = $(if ((Read-Text 'Research.md').Trim()) { Join-Path $Folder 'Research.md' })
					REPLIES_FILE = $(if ((Read-Text (Get-RepliesFile)).Trim()) { Join-Path $Folder (Get-RepliesFile) })
					OUT_FILE = Join-Path $Folder "Review\Pass$($k)_$who.md"
					FOCUS = $(if ($last) { "Это проход $($k). Прочитай весь DBD, чтобы видеть его целиком, но по источникам проверяй только утверждения, которые изменились с прохода $($last.n), и те, на которые они влияют. Проверь, что исправления находок прохода $($last.n) верны и не сломали соседние разделы." })
				}
				[IO.File]::WriteAllText((Join-Path $Folder "Review\Pass$($k)_Prompt_$who.md"), (Format-AgentTemplate $template $values), $utf8)
			}
			Save-State $state
			Add-JournalEntry "проход ревью $k" "Снимок ``$($current.commit)``$(if ($last) { ", изменения с прохода $($last.n): $(Get-ShortStat $last.commit $current.commit)" })."
			$script:text = Get-Action $Agent
			# The step pass of an implementation below is not for a design work.
			break
		}
		'pass' {
			if ($Agent -ne 'Claude') { throw 'Claude starts a review pass.' }
			if (Test-Design) { throw 'A design work of this version has no review passes: publish the DBD with ImplStep publish -PullRequest <link>, and the review loops of the pull request follow.' }
			Assert-Phase 'implement', 'review' 'A review pass'
			$last = Get-LastPass
			if ($state.phase -eq 'review' -and -not (Test-PassComplete $last)) { throw "Review pass $($last.n) runs still: ImplStep wait." }
			$replies = @(Get-ReplyIds)
			$open = @($state.published | Where-Object { $_ -notin $replies })
			if ($last) {
				$open += @(Read-Entries "Review\Pass$($last.n)_Codex.md" "X$($last.n)\.\d+" | ForEach-Object Id | Where-Object { $_ -notin $replies })
				$open += @(Read-Entries "Review\Pass$($last.n)_Claude.md" "S$($last.n)\.\d+" | ForEach-Object Id | Where-Object { $_ -notin $replies })
			}
			if ($open.Count) { throw "Answer these remarks and findings in $(Join-Path $Folder 'Replies_Claude.md') first (## <id>: <decision> — <text>): $($open -join ', ')." }
			$entry = Add-Checkpoint 'перед проходом ревью'
			$current = @($state.checkpoints)[-1]
			foreach ($tree in @(Get-WorkTrees)) {
				$commit = Get-SnapshotCommit $current $tree.worktree
				if ($commit) { Update-Base $tree $commit }
			}
			$state.reviewed = $current.n
			$k = @($state.passes).Count + 1
			# The remarks of Codex at the start: a remark that comes during the pass needs a fix after it.
			$pass = [ordered]@{ n = $k; commit = $current.commit; tree = $current.tree; repos = @($current.repos | Where-Object { $_ }); at = (Get-Now); published = @($state.published | Where-Object { $_ }); results = [ordered]@{}; spec = $(if ($specCheck.writer) { $specCheck.writer }); specReview = $(if ($specCheck.reviewer) { $specCheck.reviewer }) }
			$state.passes = @(@($state.passes) + $pass)
			$state.phase = 'review'
			# The task of the subagent: Prompts\Impl review.md with the values of the pass.
			$template = [IO.File]::ReadAllText((Join-Path (Split-Path -Parent $PSScriptRoot) 'Prompts\Impl review.md'))
			$values = @{
				K = "$k"
				WORKTREE = $state.worktree
				BRANCH = $state.branch
				DIFF = Get-DiffText $null $current
				MORE_WORKTREES = Get-MoreWorktreesText
				TASK_FILE = Join-Path $Folder 'Task.md'
				PLAN_FILE = $(if ((Read-Text 'Plan.md').Trim()) { Join-Path $Folder 'Plan.md' })
				PREFIX = 'S'
				# Only an important work has decisions: the line goes out.
				DECISIONS = $null
				REPLIES_FILE = $(if ((Read-Text 'Replies_Claude.md').Trim()) { Join-Path $Folder 'Replies_Claude.md' })
				OUT_FILE = Join-Path $Folder "Review\Pass$($k)_Claude.md"
				FOCUS = Get-PassFocus $pass 'Claude'
				SPEC = $specCheck.reviewer
			}
			$null = New-Item -ItemType Directory -Force (Join-Path $Folder 'Review')
			[IO.File]::WriteAllText((Join-Path $Folder "Review\Pass$($k)_Prompt.md"), (Format-AgentTemplate $template $values), $utf8)
			Save-State $state
			Set-SpecDelivered @($specCheck.keys)
			$script:text = Get-Action 'Claude'
		}
		'result' {
			Assert-Phase 'review' 'The result step'
			$last = Get-LastPass
			if (Test-PassComplete $last) { throw "Review pass $($last.n) has both results already." }
			if ($last.results.Contains($Agent)) { throw "You gave the result of review pass $($last.n) already: ImplStep wait." }
			$name = "Review\Pass$($last.n)_$Agent.md"
			Assert-File $name 'The result of the pass'
			# A finding in another form would count as none, and a result cannot change: the step refuses such a file. A new
			# review costs much more than a fix of the form by the same subagent.
			$redo = if ($Agent -eq 'Codex' -and -not (Test-DesignFlow)) { 'Fix your file.' } elseif ((Test-DesignFlow) -or (Test-PassFlow)) { "Ask the same subagent to fix the form of its file$(if ($Agent -eq 'Claude') { ' (SendMessage)' }), or give a new subagent its task again. Do not edit its file yourself." } else { 'Give the subagent its task again: do not edit its file.' }
			if ((Read-Text $name) -notmatch '(?m)^##\s+Проверено') {
				$fix = if ($Agent -eq 'Codex' -and -not (Test-DesignFlow)) { 'Add it at the end of your file.' } else { $redo }
				throw "$(Join-Path $Folder $name) has no section ""## Проверено"" with what the review checked. $fix"
			}
			$prefix = if ($Agent -eq 'Codex') { 'X' } else { 'S' }
			$findings = @(Read-Entries $name "$prefix$($last.n)\.\d+").Count
			# A heading or a bold start of a line with an ID is a finding; a list item can name an earlier finding.
			$stray = @(((Read-Text $name) -split '\r?\n') | Where-Object { $_ -match "^\s*(#{1,6}\s*\**|\*\*)$prefix\d+\.\d+" -and $_ -notmatch "^##\s+$prefix$($last.n)\.\d+(?![\w.])" })
			if ($stray.Count) { throw "$(Join-Path $Folder $name) has findings that are not headings ""## $prefix$($last.n).<n> ..."": $($stray[0].Trim()). $redo" }
			if (-not $findings -and (Read-Text $name) -notmatch 'Находок нет') { throw "$(Join-Path $Folder $name) has no finding ""## $prefix$($last.n).<n> ..."" and no line «Находок нет.». $redo" }
			if (Test-DesignFlow) {
				# A finding without one weight of Prompts\Design review.md would count as no blocker.
				# Without regard to case, as Get-PassBlockers counts the blockers.
				$unweighted = @(Read-Entries $name "$prefix$($last.n)\.\d+" | Where-Object { @([regex]::Matches($_.Heading, '(?i)\[\s*(?:блокер|замечание)\s*\]')).Count -ne 1 })
				if ($unweighted.Count) { throw "$(Join-Path $Folder $name) has findings without one weight [блокер|замечание]: $($unweighted[0].Heading.Trim()). $redo" }
			} elseif (Test-PassFlow) {
				# A finding without one weight would count as a trifle, and the pass as clean.
				$unweighted = @(Read-Entries $name "$prefix$($last.n)\.\d+" | Where-Object { @([regex]::Matches($_.Heading, '(?i)\[\s*(?:блокер|важно|мелочь)\s*\]')).Count -ne 1 })
				if ($unweighted.Count) { throw "$(Join-Path $Folder $name) has findings without one weight [блокер|важно|мелочь]: $($unweighted[0].Heading.Trim()). $redo" }
			}
			$last.results[$Agent] = [ordered]@{ findings = $findings; at = (Get-Now) }
			if (Test-PassFlow) { $last.results[$Agent].serious = Get-SeriousCount $last $Agent }
			if (Test-DesignFlow) {
				# A finding of a design review blocks when its heading has [блокер]. A pass without them ends the review.
				$last.results[$Agent].blockers = @(Get-PassBlockers $last $Agent).Count
				if (Test-PassComplete $last) {
					$blockers = $last.results['Codex'].blockers + $last.results['Claude'].blockers
					if (-not $blockers -or $last.n -ge $designPassLimit) {
						$state.design.limit = [bool]$blockers
						$state.phase = 'publish'
						$state.design.reviewedAt = Get-Now
					}
					$all = $last.results['Codex'].findings + $last.results['Claude'].findings
					Add-JournalEntry "итог прохода ревью $($last.n)" "Блокеров: $blockers, всего находок: $all.$(if (-not $blockers) { ' Проход чистый: ревью закончено.' } elseif ($state.phase -eq 'publish') { " Это последний проход из $($designPassLimit): блокеры исправляются без нового прохода." })"
				}
				Save-State $state
				$action = Get-Action $Agent
				$script:text = if ($action) { $action } else { "Итог прохода $($last.n) записан: находок $findings, блокеров $($last.results[$Agent].blockers). Жди напарника: ``ImplStep wait``." }
				break
			}
			if (Test-PassComplete $last) {
				# The remarks that Codex published during the pass: the code that the pass reviewed lacks their fixes.
				$late = if ($null -ne $last.published) { @($state.published | Where-Object { $_ -and $_ -notin @($last.published) }) } else { @() }
				$last.late = $late
				$clean = Test-RegularPassClean $last
				$state.cleanInRow = if ($clean) { [int]$state.cleanInRow + 1 } else { 0 }
				if ($state.cleanInRow -ge $cleanTarget) {
					$state.phase = 'done'
					$state.finishedAt = Get-Now
					$state.endedAt = $state.finishedAt
				} elseif (((Test-PassFlow) -and -not $clean -and $last.n -ge $passFuse) -or (-not (Test-PassFlow) -and $last.n -ge $passLimit)) {
					# passFlow 2: from the pass $passFuse, a pass with important findings stops the round; a clean one goes on
					# to its confirming pass.
					$state.phase = 'stopped'
					$state.endedAt = Get-Now
				}
			}
			Save-State $state
			$action = Get-Action $Agent
			$script:text = if ($action) { $action } else { "Итог прохода $($last.n) записан: находок $findings. Жди напарника: ``ImplStep wait``." }
		}
		'publish' {
			if ($Agent -ne (Get-Writer)) { throw "$(Get-Writer) publishes the DBD." }
			if (-not (Test-Design)) { throw 'The step publish is for a design work. An implementation goes on with ImplStep pass.' }
			Assert-Phase $(if (Test-DesignFlow) { 'publish' } else { 'implement' }) 'The publish step'
			if ("$PullRequest".Trim() -notmatch '^https://github\.com/[A-Za-z0-9-]+/[A-Za-z0-9._-]+/pull/\d{1,9}') { throw 'Give -PullRequest: the link of the pull request of the DBD, such as https://github.com/WiseTechGlobal/DevTools.Content/pull/760.' }
			$url = $Matches[0]
			$replies = @(Get-ReplyIds)
			$open = @($state.published | Where-Object { $_ -and $_ -notin $replies })
			if (Test-DesignFlow) {
				# After the last pass with blocking findings, each finding of that pass has a reply, as after another pass.
				$last = Get-LastPass
				if ($state.design.limit -and $last) {
					$open += @(Read-Entries "Review\Pass$($last.n)_Codex.md" "X$($last.n)\.\d+" | ForEach-Object Id | Where-Object { $_ -notin $replies })
					$open += @(Read-Entries "Review\Pass$($last.n)_Claude.md" "S$($last.n)\.\d+" | ForEach-Object Id | Where-Object { $_ -notin $replies })
				}
				if ($open.Count) { throw "Answer these remarks and findings in $(Join-Path $Folder (Get-RepliesFile)) first (## <id>: <decision> — <text>): $($open -join ', ')." }
				$null = Add-Checkpoint 'публикация DBD'
				$state.reviewed = @($state.checkpoints)[-1].n
				$state.design.pullRequest = $url
				$state.design.publishedAt = Get-Now
				if (-not $state.pullRequest) { $state.pullRequest = $url }
				$state.phase = 'chunk'
				Save-State $state
				Add-JournalEntry 'публикация DBD' "PR: $url.$(if ($state.design.limit) { ' Правки после последнего прохода ревью не прошли ревью.' })"
				$script:text = Get-Action $Agent
				break
			}
			if ($open.Count) { throw "Answer these remarks of $(Get-Watcher) in $(Join-Path $Folder (Get-RepliesFile)) first (## <id>: <decision> — <text>): $($open -join ', ')." }
			$null = Add-Checkpoint 'публикация DBD'
			$state.reviewed = @($state.checkpoints)[-1].n
			if (-not $state.design) { $state.design = [ordered]@{} }
			$state.design.pullRequest = $url
			$state.design.publishedAt = Get-Now
			if (-not $state.pullRequest) { $state.pullRequest = $url }
			$state.phase = 'loop-claude'
			Save-State $state
			Add-JournalEntry 'публикация DBD' "PR: $url. Начинается цикл ревью PR Claude."
			$action = Get-Action $Agent
			$script:text = if ($action) { $action } else { "DBD опубликован. Теперь Claude проводит свой цикл ревью PR, а ты ждёшь: ``ImplStep wait``. Ожидание может длиться час и больше." }
		}
		'looped' {
			if (-not (Test-Design)) { throw 'The step looped is for a design work.' }
			Assert-Phase 'loop-claude', 'loop-codex' 'The looped step'
			$owner = if ($state.phase -eq 'loop-claude') { 'Claude' } else { 'Codex' }
			if ($Agent -ne $owner) { throw "$owner runs this review loop: ImplStep wait." }
			# A loop that stops before its ledger, such as at a check of the worktree, writes only its report.
			if (-not ((Read-Text "Loops\$owner\Ledger.md").Trim() -or (Read-Text "Loops\$owner\Report.md").Trim())) {
				throw "The review loop has no ledger and no report: $(Join-Path $Folder "Loops\$owner\Ledger.md") or Report.md. The skill writes them."
			}
			if (-not $state.design) { $state.design = [ordered]@{} }
			$state.design["loop$owner"] = Get-Now
			$state.phase = if ($owner -eq 'Claude') { 'polish' } else { 'chunk' }
			Save-State $state
			Add-JournalEntry "цикл ревью PR ($owner)" $(if ("$Note".Trim()) { $Note } else { "Цикл закончен: ``$(Join-Path $Folder "Loops\$owner")``." })
			$action = Get-Action $Agent
			$script:text = if ($action) { $action } else { "Цикл записан. Жди напарника: ``ImplStep wait``." }
		}
		'polished' {
			if ($Agent -ne 'Codex') { throw 'Codex polishes the DBD.' }
			Assert-Phase 'polish' 'The polished step'
			if (-not "$Note".Trim()) { throw 'Give -Note: what you changed in the DBD, and why. The note goes into Journal.md.' }
			if (-not $state.design) { $state.design = [ordered]@{} }
			$state.design.polishedAt = Get-Now
			$state.phase = 'loop-codex'
			Save-State $state
			Add-JournalEntry 'правка DBD (Codex)' $Note
			$script:text = Get-Action 'Codex'
		}
		'chunked' {
			if ($Agent -ne (Get-Writer)) { throw "$(Get-Writer) makes the chunks." }
			Assert-Phase 'chunk' 'The chunked step'
			# The result of this round: Chunks.result.json stays for all rounds, so that DesignJob makes nothing twice.
			$resultFile = Join-Path $Folder 'Chunks.result.json'
			$fresh = (Test-Path -LiteralPath $resultFile -PathType Leaf) -and (-not $state.roundStartedAt -or (Get-Item -LiteralPath $resultFile).LastWriteTimeUtc -ge [datetime]::Parse($state.roundStartedAt, [cultureinfo]::InvariantCulture).ToUniversalTime())
			if (-not $fresh -and -not "$Note".Trim()) { throw "DesignJob chunk did not run in this round: run it, or give -Note with the reason when the work makes no chunks, such as a decision of the user." }
			if (-not $state.design) { $state.design = [ordered]@{} }
			$state.design.chunkedAt = Get-Now
			$state.phase = 'done'
			$state.finishedAt = Get-Now
			$state.endedAt = $state.finishedAt
			Save-State $state
			Add-JournalEntry 'чанки' $(if ("$Note".Trim()) { $Note } else { "Чанки созданы: ``$(Join-Path $Folder 'Chunks.result.json')``." })
			$script:text = Get-Action $Agent
		}
		'summary' {
			if ($Agent -ne (Get-Writer)) { throw "$(Get-Writer) writes the summary of the round." }
			Assert-Phase 'done', 'stopped' 'The summary step'
			# passFlow 2: the trifles of the last clean pass of an implementation need replies before the summary.
			if ((Test-PassFlow) -and -not (Test-Design) -and -not (Test-ImportantImpl) -and $state.phase -eq 'done') {
				$lastPass = Get-LastPass
				$open = @(@(Get-OpenFindingIds "Review\Pass$($lastPass.n)_Codex.md" "X$($lastPass.n)\.\d+") + @(Get-OpenFindingIds "Review\Pass$($lastPass.n)_Claude.md" "S$($lastPass.n)\.\d+"))
				if ($open.Count) { throw "Answer the findings of the last review pass in $(Join-Path $Folder 'Replies_Claude.md') first (## <id>: <decision> — <text>): $($open -join ', ')." }
			}
			Assert-File 'Summary.md' 'The summary of the round'
			$first = !$state.summaryAt
			$state.summaryAt = Get-Now
			Save-State $state
			if ($first) { Add-JournalEntry 'итог раунда' "Итог раунда записан: ``$(Join-Path $Folder 'Summary.md')``." }
			$script:text = Get-Action $Agent
		}
	}
}
if ($Step -eq 'begin') { [Console]::Out.WriteLine((ConvertTo-PlatformText $text)) } else { Write-Action $text }
exit 0
