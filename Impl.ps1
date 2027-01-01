<#
.SYNOPSIS
Divides the current terminal tab into panes in which Claude implements a task and Codex watches the implementation
and reviews it.

.DESCRIPTION
A work is the implementation of one workflow of an ediProd job, in one branch of one repository. Start Impl in one of
three ways:
  - Impl -Task <task>: for an ediProd task, such as a coding task on a board. Impl finds the work of the task, or
    makes a new work. You only confirm.
  - Impl in the worktree of the branch of the work: Impl asks for the values of a new work.
  - Impl <folder>: continues a work.

With -Task, Impl reads the task, its workflow, and its job from ediProd, and starts GetContext. Then it looks for the
work of the task in these places:
  - The works of the job (Impl\ in the folder of the job) and the marks of the branches (see Marks).
  - The pull requests in the notes of the task and of the last closed test tasks (SH0, SHV) of the workflow.
  - The local branches of the clones in C:\git\WiseTechGlobal whose names have the job number.
Impl looks for the works and the marks that have the workflow of the task. It uses only a work of the kind of the task.
When it finds exactly one, with a worktree, Impl asks only whether to continue it. -Continue continues it without the
question. A design task (DDB, DES, CNK) needs a design work, and another task needs an implementation. -Kind sets the
kind that the task needs. Impl shows a notice about a work of another kind, and the list does not make it the default.
When Impl finds no single such work or mark with a worktree, the dispatcher chooses: Codex reads the task, its work
item, the branches that Impl found, the catalog of the clones (the descriptions of GitHub, README.md, or AGENTS.md), the
repositories of WiseTechGlobal on GitHub without a clone, and the history of the earlier jobs (the repositories of their
works and pull requests, by product, area, and module). In about a minute, it tells which branch the task continues, or
the repositories of a new work, with the reasons: also a repository without a clone, when it fits better. It only
reads, and leaves no session; its files are in Dispatch\ of the folder of the job. Then Impl shows the branches that it
found, the most probable first, with the reason, and the items "New work" and "Other folder". The choice of the
dispatcher is the default, with the mark "<- Codex", and its repositories come first in the list of the repositories of
a new work. You confirm or select another item. Without an answer of the dispatcher, or with -NoDispatcher, Impl
proposes them by its rules. When the dispatcher chooses a work of another kind, Impl proposes the default by its rules.
A branch without a worktree cannot be selected: open it with branches, and start Impl again.
For a new work, Impl asks for the repository (a number of the list, or a name), and for the name of the branch. The list
proposes first the repositories of the works of the same kind: of the job, then of recent works. A repository of the
dispatcher without a clone is in the list, and Impl clones it when you select it. You can also type a repository
without a clone: its name, owner/name, or its GitHub link. For a part of a name, Impl searches GitHub: the internal
repositories of the organizations of the enterprise, and the repositories of WiseTechGlobal. Then it asks before the
clone. Impl clones the repository
into C:\git\<owner>\<name>, with only its default branch, as clone does. For the branch, Impl
proposes AEM/<job>-<the title of the workflow>, or of the job when the title of the workflow is short, such as "Coding".
When the job has other works, Impl asks for the earlier work whose files the new work gets, such as for a rework after a
merged pull request. Then create makes the branch in a new worktree (create -NonInteractive). Impl takes the task with
TakeTask, as AspectReview does. The statement comes from the task: its notes, the workflow, and after an iteration the
notes of the review task. Impl asks whether you want to add text to it in micro.

Rounds: a work has rounds. A new task of a work, such as the coding task after an iteration, starts a new round when the
round before it is finished. Else Impl asks, and -Continue adds the task to the round without the question. -NewRound
starts a new round without a task. Impl moves the files of the earlier round (the statement, the plans, the remarks, the
replies, the review passes and loops, and the summary) into Rounds\<n>, and the round starts in the same branch with a
new statement.

Sessions: a work can wait for weeks, and other sessions can change its branch. Impl resumes the Claude and Codex
sessions of a work only when the Claude session changed in the last 3 days and the head of the branch is the same as
at the end of its last turn. Else the agents start new sessions, which read the files of the work: Journal.md (a note
for each checkpoint, of all rounds), the summaries of the rounds, UserPrompts.md (your messages to Claude), the plan,
the remarks, and the replies. -Resume resumes the sessions, and -Fresh starts new ones.

Design work: a design task (DDB, DES, or CNK), or -Kind Design, starts a design work in a repository of documents,
such as Customs.Specifications or DevTools.Content: these come first in the list of the repositories, and the branch
gets the name AEM/<job>-DBD-<title>. The prompts come from Prompts\Design Claude.md and Prompts\Design Codex.md. Impl
does not ask about the plan: the research takes its place. Codex leads the work, and Claude watches it:
  1. Research: Codex records the sources, the rule sets of the code of the design, the facts with their sources, the
     approach, and its questions in Research.md. Claude checks the facts, and its remarks come to Codex.
  2. Questions: Codex shows you the questions and waits for your answers. Without questions, it does not wait.
  3. Text: Codex writes the Detailed Build Design (DBD) by the WTG guide dbd-authoring.md, compact and in STE from the
     start, with its implementation chunks.
  4. Review passes, 3 at most: two new reviewers with a clean context, a subagent of Claude and a subagent of Codex,
     review the same snapshot (Prompts\Design review.md). A pass without a blocking finding ends the review. When
     Codex rejects each blocker of a pass, the review ends without a new pass, and the summary names the rejected
     blockers. After 3 passes, the remaining findings go to the summary of the round.
  5. Publication: Codex commits, pushes, and creates the pull request, and Common\DesignJob.ps1 publish adds its link
     to the description of the work item and to the notes of the design task.
  6. Chunks: Codex writes the plan of the chunks (Chunks.json), and DesignJob chunk makes the workflows in ediProd. The
     first chunk is the coding workflow of the job. Each other chunk gets a new workflow with a copy of its tasks. The
     decision goes into the notes of the CNK task. PAVE has no API for the prerequisite links of workflows yet
     (WI01109810): Codex shows you the missing links and does not wait. Impl tells you the missing links again when an
     implementation of a chunk starts.
The start of a design work approves these commits, pushes, the pull request, its replies, and the writes to ediProd. A
CNK task starts with step 6. A design work of an earlier version keeps its phases until its next round: the review
loops of the pull request (pr-review-fix-loop), first of Claude and then of Codex.

Important work: with -Important, an implementation goes through more checks before the code and after it, as for a task
with a high cost of an error. Claude (the model opus) writes the code alone: the tab has only its pane. Two reviewers
check the work, each with a clean context, so that they do not see how Claude worked: a new subagent of Claude (effort
xhigh), and Codex (the model of the reviews) in a new session. Codex checks the decisions and the passes with the effort
xhigh, and the acceptance with the effort max. Claude starts Codex in the background (Common\ImplCheck.ps1), and a check
ends when it has the two results. When Codex gives no result, Claude asks you, and the check goes on without Codex only
after your word.
  1. Decisions: Claude writes Decisions.md by Prompts\Important decisions.md: the scope, the approach and its
     alternatives, the analogs, the assumptions and their checks, the contract, the tests and the checks of the live
     system, the notes for the consumers, and the questions to you. The agents do not plan, also with -PlanFirst: the
     decisions take the place of the plans, and they use the plan of -Plan.
  2. Check: a subagent (Opus) and Codex each write their own approach first, then check the decisions against the code
     (Prompts\Important check.md).
  3. Confirmation: Claude answers the findings and shows you the decisions and the questions. The code starts only after
     your yes. With "yes, but Fable first", a subagent of Fable and Codex check the decisions too; when your answers
     change the approach, a new subagent of Opus and Codex check them again.
  4. Implementation and review: each pass, a subagent (Opus) and Codex review the changes against the decisions. A pass
     without a blocking or an important finding of both is clean; Claude fixes the trifles without a new pass. The
     passes repeat while important findings remain; from the 10th pass of the round, a pass that is not clean stops
     the round, and Claude asks you.
  5. Acceptance: a subagent (Fable) and Codex check that the code does what the decisions tell, that their assumptions
     are checked, and what can be simpler (Prompts\Important acceptance.md). Claude fixes what it accepts, brings you
     the decisions whose cost is outside the code, and a pass reviews only the changes. A second acceptance comes only
     after an error of the approach.
  6. End: the summary has the findings of each check, the checks of the live system, and the tokens and the time of the
     round (Common\ImplUsage.ps1, Usage.md). Claude proposes the commit, the push, and the pull request.
A new round of an important work asks whether it adds behavior: then it starts with the decisions. -Important for a work
that continues makes it important: after a finished round, Claude writes the decisions after the fact, and the
acceptance comes at once; during the implementation, the check and the confirmation come, and then the implementation
continues. In a design work, -Important gives the check of the research to a subagent of Fable.
The top pane tells that a work is important (the line Mode). -Ordinary makes an important work that continues
ordinary again, such as after a start with -Important by mistake: Codex gets its pane, and the agents start new
sessions with the rules of an ordinary work. A round before its checks (decisions, decisions-check, confirm, implement)
continues at the implementation, and Decisions.md stays for the agents. A round in its checks (review, acceptance,
rework) needs -NewRound with -Ordinary, or its end first.

Specifications: an implementation of a job follows its specifications. They are the pull requests of the job in
repositories of documents, and the design works of the job. The statement names them, Spec.json keeps their heads, and
Impl at each start and ImplStep at each review pass check the heads again (Common\ImplSpec.ps1). For a new head, GetPR
-Since saves the changes, and the agents get them. The agents do not change a specification: they write requests of
changes into SpecRequests.md. At the end of the round, Claude shows them, and proposes an action for each by the rules
of Prompts\Design documents.md (see Design documents). For your specification with an open pull request and a design
work, the action is a new round of that work. Claude sends nothing itself.

Design documents: the first message of each agent has the section of Prompts\Design documents.md. It tells what the
agent does when a Detailed Build Design (DBD), a High Level Design (HLD), or a Product Requirements Document (PRD)
needs a change or an answer of its author. A change goes into the open pull request of your document, or else into a
new pull request: the agent only proposes it, and you decide. A question goes to you for your document. For the
document of another author, the agent chooses the way itself, and acts: it writes a comment in the open pull request
and creates a Question task (QUE) for the author, or it gives you a message for Teams. It asks you only when it is not
sure.

Investigations: with -Task, when the workflow of the task has an investigation of Investigate (or the job has one for
the whole job), the statement of a new work names its report and files. The new work continues in the sessions of the
investigation, also when they are old: Claude with --resume, and Codex in the worktree (codex resume -C). Their first
messages are the whole templates, with a note that the paths changed, and the hook of Claude refuses a change of the main
copies that the investigation read. Close the tab of the investigation first: Impl stops before it makes the branch when
other panes run its sessions. When another work continues them already, or with -Fresh, the new work starts new
sessions.

More repositories: a work can change more repositories, such as CargoWise.Shared and CargoWise. For a new work, give
more numbers or names in the list of the repositories, such as 1,3: create makes the branch with the same name in each
of them. -AddRepository adds repositories to a new work, or to a work that continues. The first repository is the main
one: the agents start in its worktree, and get the others with --add-dir. Each checkpoint saves a snapshot of each
worktree, each repository has its own base, and the review gives a diff for each one. At the end, Claude proposes a
pull request for each repository, with the links of the others. Impl in the worktree of another repository of a work
continues that work. A design work has one repository.

Marks: the branch of a work gets the job number in branch.<branch>.ediprodJob and the key of each workflow of the work
in branch.<branch>.ediprodWorkflow, in the git configuration of its repository. delete removes them with the branch.

Without -Task, run Impl in the worktree of the branch of the work. Impl shows the repository, the branch, and the
folder, and asks whether this is the right branch: with no, it stops. When a work of the job is in this worktree, Impl
asks whether to continue it, and -Continue continues it without the question. Else Impl asks:
  - The work item: its number, such as WI01234567, its key, or its ediProd link. Impl proposes the job number in the
    name of the branch: press Enter to take it. Enter - for a work without a work item.
  - The pull request: its link. Impl proposes the pull request of the branch. Enter - for a work without one.
  - The name of the task. Impl proposes the title of the work item or of the pull request.
  - The statement of the task, in the micro editor (or, without micro, in the console).
Impl does not ask whether the agents plan first: they plan only with -PlanFirst.
When it knows the job (a work item, an incident, or a project) and the pull request, it starts GetContext and GetPR in
the background, so that the context is ready sooner.

The work gets a folder: with a job, Impl\<name> in the folder of the job in %TMP%\ediProd.WIs, next to Context\ of
GetContext; else %TMP%\Tasks\<name>. The name keeps the letters and digits of the name of the task. The folder holds
Task.md (the statement, with the links to the context of the job and to the copy of the pull request), impl.json (the
state of the work), the plans, the remarks of Codex, the replies of Claude, and the results of the review passes in
Review\. When a work with the name exists, Impl asks whether to continue it; -Continue continues it without the
question.

The tab: right after the questions, Impl divides the tab in which it runs. Its pane stays on the top: it waits for the
context and the Codex session, then shows the links of the work and the phase. Its row State tells whether each agent
works or waits for you, and the pane rings the bell of the terminal when an agent begins to wait for you (bellStyle of
the profile of Windows Terminal sets how). Ctrl+C gives you the shell again. Below it, Codex is on the left and Claude
on the right, both in the worktree; their panes wait until Impl gives them the prompts. When Impl stops before that, the
two panes show it and start no agent. Codex runs with the model gpt-6.3-astra and the reasoning effort xhigh, not with
the defaults of its settings. The phases of the work:
  1. Planning, only with -PlanFirst: each agent writes its own plan without the plan of the other. Then Claude merges
     them into Plan.md, and Codex agrees or objects until they agree. The implementation follows at once. With -Plan,
     your plan is Plan.md, and the work starts with the implementation.
  2. Implementation: Claude implements and sets a checkpoint after each logical step. A checkpoint is a snapshot of the
     working tree as a git commit object, without a branch and without a change of the index. Codex reviews the diff of
     each checkpoint and writes the important remarks. Hooks of the Claude session (claude --settings
     <folder>\claude-settings.json, Common\ImplHook.ps1) give Claude the remarks after each tool and keep Claude
     working until it replies to them.
  3. Review: in each pass, Codex and a subagent of Claude with a fresh context review the changes since the base of the
     branch. A pass without a blocking or an important finding is clean: trifles do not count, and Claude fixes them
     before the next pass. After a pass that is not clean, Claude fixes the findings, and the next pass checks the fixes
     first. The pass after a clean pass is a confirming pass: both look from another angle, such as the edge cases and
     a test for each rule of the task, and Codex does not rely on its conclusion of the clean pass. Each result ends with
     what the review checked, and each finding has one weight: [блокер], [важно], or [мелочь]. Two clean passes in a
     row end the round, and Claude fixes the trifles of the last pass before the summary. From the 10th pass, a pass
     that is not clean stops the round, and the agents ask you. A round that started before this
     rule keeps the earlier one: a clean pass has no finding at all, and six passes stop the round. At the end, Claude
     writes the summary of the round into Summary.md, proposes the commit, the push, and the pull request, and does them
     only after you confirm.
Each checkpoint needs a note: it goes into Journal.md.
Common\ImplStep.ps1 holds the order of the phases: the agents call its steps, and it tells each agent its next action.
The first messages come from Prompts\Impl Claude.md and Prompts\Impl Codex.md, and the task of the subagent from
Prompts\Impl review.md.

To continue a work after its panes closed, give its folder, or the folder of the job: Impl then finds the works in its
Impl\ folder. The agents continue in their sessions with Prompts\Continue impl.md (see Sessions). A new session gets its
whole first message, with the list of the files of the work.

The tab is orange (#FF8C00), or has the color "impl" of the [tabColors] table in ~\ediProd.toml.

Exit codes:
  0    Impl divided the tab and gave the agents their prompts.
  1    A value is not valid, you stopped Impl, or it could not divide the tab or prepare the work. With -Continue,
       Impl also stops when another tab of Impl has the same task.
  130  Ctrl+C stopped Impl.

.PARAMETER Folder
The folder of a work to continue, or the folder of its job.

.PARAMETER Task
The ediProd task of the work: its key (a GUID) or its ediProd link, which contains /ProcessTaskForJob/<key>. Impl then
finds the job, the work, and the pull request itself: do not give -WorkItem or -PullRequest.

.PARAMETER NewRound
Starts a new round of the work of -Folder or -Task, also when the round before it is not finished.

.PARAMETER Fresh
Starts new sessions of the agents for a work that continues. A new work of a workflow with an investigation also starts
new sessions, and gets the files of the investigation without its sessions.

.PARAMETER Resume
Resumes the sessions of the agents of a work that continues, also when they are older than 3 days or the branch changed
after them.

.PARAMETER Continue
Continues the work that Impl finds, without the question whether to continue it. With -Task, this is the work or the
branch of the workflow of the task, of the kind of the task. Without -Task, this is the work of the worktree or the work
with the name. Impl adds a new task of the work to the round that is not finished, without the question. -NewRound
starts a new round. The other questions stay, such as about the statement. With -Task, Impl stops while another tab of
Impl has the same task.

.PARAMETER Kind
Auto (the default): a design work for a design task (DDB, DES, CNK), else an implementation. Impl or Design selects the
kind of a new work. A work that continues keeps its kind. With -Task, Impl uses only a found work of this kind as the
work of the task.

.PARAMETER Important
An important work (see Important work): decisions before the code, their check, your confirmation, and the acceptance
of the result. A subagent of Claude and Codex do each check; Claude writes the code alone. For a work that continues, it
makes the work important.

.PARAMETER Ordinary
Makes an important work that continues ordinary again (see Important work). A work that is not important, and a new
work, do not change. Not with -Important.

.PARAMETER AddRepository
The names of more clones, such as CargoWise.Shared, in which the work gets a worktree with its branch: for a new work,
or for a work that continues. The agents then work in all worktrees of the work. Not for a design work.

.PARAMETER NoDispatcher
With -Task: Impl proposes the work and the repository by its rules, without the dispatcher of Codex.

.PARAMETER WorkItem
The work item: its number, its key, or its ediProd link; or - for none. Impl then does not ask for it.

.PARAMETER PullRequest
The link of the pull request, or - for none. Impl then does not ask for it.

.PARAMETER Name
The name of the task. Impl then does not ask for it. With -Task, the name of a new work.

.PARAMETER Plan
A file with a plan of the implementation. It becomes Plan.md, and the agents do not plan. With -Folder or -Task, the
plan of a new round.

.PARAMETER PlanFirst
The agents plan first, in a new work or a new round: each agent writes a plan, and then they agree on one. Without it,
the work starts with the implementation, and Impl does not ask. Not with -Plan. Impl ignores it for a round that
continues, for a design work (its research takes the place of the plans), and for an important work (its decisions).

.PARAMETER Statement
A file with the statement of the task. Impl then does not open the editor. With -Task, it replaces the statement from
the task.

.PARAMETER ConfigFile
The settings file with the [tabColors] table. Default: ~\ediProd.toml.

.PARAMETER NoLogin
Does not start EdiLogin when ediProd does not accept the sign-in of the edi CLI.

.PARAMETER Help
Shows this help.

.EXAMPLE
Impl -Task https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/ProcessTaskForJob/61be203e-a35e-431d-9da5-9eb378e3b66c
Finds the work of the task, or makes a new work, and divides the current tab.

.EXAMPLE
[[command]] in ~\ediProd.toml: name = "Implement", run = "Impl", args = ["-Task", "{TaskKey}", "-Continue"], for = "Task", mode = "tab", tabColor = "impl", key = ["o", "щ"], taskTypes = ["CDF", "COD", "CDU"]
The command of board, GetWIs, and rboard for the coding tasks: Impl runs in a new tab, which it divides for the agents.
It continues the work of the task without the question. A second command with -Continue -Fresh continues it in new
sessions, one with -Continue -NewRound in a new round, and one with -Continue -PlanFirst plans before the implementation
of a new work or a new round ("Plan and Implement"). In rboard, a [[rboard.submenu]] table with main = "Implement" and
the names of these commands in more puts them into the submenu of Implement.
Typed in pwsh, Impl -Task goes to the worktree at the end.

.EXAMPLE
Impl
Asks for the values and divides the current tab for a new work in the current branch.

.EXAMPLE
Impl -Plan .\plan.md
Divides the current tab for a work that starts with the implementation of the plan.

.EXAMPLE
Impl -PlanFirst
Divides the current tab for a new work in which the agents plan first.

.EXAMPLE
Impl C:\Users\me\AppData\Local\Temp\ediProd.WIs\WI01234567_Name\Impl\Fix_the_query
Continues the work after its panes closed.
#>

#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0)]
	[string]$Folder,
	[string]$Task,
	[switch]$NewRound,
	[switch]$Fresh,
	[switch]$Resume,
	[switch]$Continue,
	[ValidateSet('Auto', 'Impl', 'Design')]
	[string]$Kind = 'Auto',
	[switch]$Important,
	[switch]$Ordinary,
	[switch]$NoDispatcher,
	[string[]]$AddRepository,
	[string]$WorkItem,
	[string]$PullRequest,
	[string]$Name,
	[string]$Plan,
	[switch]$PlanFirst,
	[string]$Statement,
	[string]$ConfigFile = [IO.Path]::Combine($HOME, 'ediProd.toml'),
	[switch]$NoLogin,
	[Alias('h')]
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
# Typed in pwsh, Impl runs in the session of the user, whose profile can change these; it expects the defaults.
Set-StrictMode -Off
$PSNativeCommandUseErrorActionPreference = $false
. (Join-Path $PSScriptRoot 'Common\common.ps1')

trap {
	# The lock file of the task: a run in the session of the user, such as typed in pwsh, would else keep it open.
	if ($script:taskLock) { $script:taskLock.Dispose() }
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 130 }
	Write-ErrorLine ("Impl: $($_.Exception.Message)")
	exit 1
}

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	return
}

$utf8 = [Text.UTF8Encoding]::new($false)
$pwsh = (Get-Process -Id $PID).Path
$dash = [char]0x2014
$stepScript = Join-Path $PSScriptRoot 'Common\ImplStep.ps1'
$hookScript = Join-Path $PSScriptRoot 'Common\ImplHook.ps1'
$editorHint = '<!-- Write the task for the agents above this line. Save with Ctrl+S and close with Ctrl+Q. Impl removes this line; without text, it stops. -->'

# ---- Questions ----

# The work item of a text: Key, Number, Title, and Link, as ediProd gives them. An incident or a project keeps its
# number. When ediProd cannot answer, a work item number stays without a check; a key or a link needs the answer. A text
# that is no job, and a work item that ediProd does not have, throw.
function Resolve-WorkItem {
	param([string]$Value)
	$text = ([string]$Value).Trim()
	if ($text -match '^(?:CS|PRJ)\d{5,}$') { return [pscustomobject]@{ Key = $null; Number = $text.ToUpperInvariant(); Title = $null; Link = $null } }
	$isNumber = $text -match '^WI\d{5,}$'
	if (-not $isNumber -and $text -notmatch "^(?:https?://\S*?/WorkItem/)?$paveGuidPattern(?:[/?#]\S*)?$") {
		throw "'$Value' is not the number, the key, or the ediProd link of a work item, or the number of an incident (CS) or a project (PRJ)."
	}
	try {
		if (-not $script:session) { $script:session = Open-PaveTaskSession -Command 'Impl' -NoLogin:$NoLogin }
		$found = Get-PaveWorkItem $script:session $text
	} catch {
		if (-not $isNumber) { throw }
		Write-AgentNotice "Impl could not check the work item in ediProd: $($_.Exception.Message)"
		return [pscustomobject]@{ Key = $null; Number = $text.ToUpperInvariant(); Title = $null; Link = $null }
	}
	if (-not $found) { throw "ediProd has no work item $text." }
	$found
}

# Asks for the work item until the answer is valid. Enter takes the Proposed number; - or Enter without a proposal gives
# no work item ($null).
function Read-WorkItemAnswer {
	param([string]$Proposed)
	while ($true) {
		$typed = Read-AgentAnswer "Work item$(if ($Proposed) { " [$Proposed]" }) (a number, a key, or a link; - for none)"
		$answer = if ($typed) { $typed } else { $Proposed }
		if (-not $answer -or $answer -eq '-') { return $null }
		try { return Resolve-WorkItem $answer } catch { if (Test-AgentNoMoreAnswers $typed) { throw }; Write-AgentNotice $_.Exception.Message }
	}
}

# The pull request of a link: Url, Owner, Repository, Number, and the Info from GitHub (Title, Branch, BaseBranch), or
# $null for none. A text that is not the link of a pull request throws.
function Resolve-PullRequest {
	param([string]$Value)
	$text = ([string]$Value).Trim()
	if (-not $text -or $text -eq '-') { return $null }
	$link = ConvertTo-GitHubPullRequest $text
	if (-not $link) { throw "'$Value' is not the link of a pull request on GitHub, such as https://github.com/WiseTechGlobal/CargoWise/pull/123." }
	$info = try { Get-GitHubPullRequestInfo $link } catch { Write-AgentNotice "Impl could not read the pull request: $($_.Exception.Message)"; $null }
	$link | Add-Member -NotePropertyName Info -NotePropertyValue $info -PassThru
}

function Read-PullRequestAnswer {
	param([string]$Proposed)
	while ($true) {
		$typed = Read-AgentAnswer "Pull request$(if ($Proposed) { " [$Proposed]" }) (a link; - for none)"
		$answer = if ($typed) { $typed } else { $Proposed }
		try { return Resolve-PullRequest $answer } catch { if (Test-AgentNoMoreAnswers $typed) { throw }; Write-AgentNotice $_.Exception.Message }
	}
}

# Asks whether to continue a work that Impl found. -Continue answers yes without the question.
function Read-WorkContinue {
	param([string]$Question)
	if ($script:Continue) {
		Write-Host "$Question Yes (-Continue)." -ForegroundColor Cyan
		return $true
	}
	Read-AgentYesNo $Question
}

# ---- A work of a task ----

# A line of the list of the works of a task: the repository, the branch, the worktree, the work, the pull request, and
# why Impl proposes it.
function Format-WorkCandidate {
	param([object]$Candidate)
	$parts = @(
		$Candidate.Clone.Name
		$Candidate.Branch
		$(if ($Candidate.Worktree) { $Candidate.Worktree } elseif ($Candidate.Local) { '(no worktree)' } else { '(only on origin)' })
	)
	$notes = @(
		if ($Candidate.Record) { "work ""$(Split-Path $Candidate.Record.Folder -Leaf)"", round $(if ($Candidate.Record.State.round) { $Candidate.Record.State.round } else { 1 }), $($Candidate.Record.State.phase)$(if (@($Candidate.Record.State.moreRepositories | Where-Object { $_ }).Count) { ", also in $(@($Candidate.Record.State.moreRepositories | Where-Object { $_ } | ForEach-Object { ([string]$_.repository -split '/')[-1] }) -join ', ')" })" }
		if ($Candidate.PullRequest) { "PR #$($Candidate.PullRequest.Number)$(if ($Candidate.PullRequest.Info) { " $($Candidate.PullRequest.Info.State)$(if ($Candidate.PullRequest.Info.Merged) { ', merged' })" })" }
		if ($Candidate.OtherWorkflows.Count -and -not $Candidate.Exact) { "of the workflow $(@($Candidate.OtherWorkflows | Select-Object -Unique) -join ', ')" }
		@($Candidate.Evidence | Select-Object -Unique) -join '; '
	) | Where-Object { $_ }
	"$($parts -join '  ')  — $($notes -join '; ')"
}

# Whether a candidate is a work of another kind than the task needs (design or impl). A design work and an
# implementation can have the same workflow, such as the design work of a CNK task and the first chunk. A branch
# without a work has no kind.
function Test-OtherKindCandidate {
	param([object]$Candidate, [string]$WorkKind)
	if (-not $Candidate.Record -or -not $WorkKind) { return $false }
	$kind = if ($Candidate.Record.State.kind) { [string]$Candidate.Record.State.kind } else { 'impl' }
	$kind -ne $WorkKind
}

# The one candidate of the kind of the task (WorkKind) with the workflow of the task and a worktree, or else $null. The
# workflow is in its work or its mark. Impl then asks only whether to continue it, without the dispatcher. A work of
# another kind does not count.
function Get-ExactCandidate {
	param([object[]]$Candidates, [string]$WorkKind)
	$own = @($Candidates | Where-Object { $_.Exact -and -not (Test-OtherKindCandidate $_ $WorkKind) })
	$exact = @($own | Where-Object { $_.Worktree })
	if ($exact.Count -eq 1 -and -not @($own | Where-Object { -not $_.Worktree }).Count) { return $exact[0] }
	$null
}

# Asks which work the task continues. Returns @{ Kind; Candidate; Folder }: Kind is Record (the work of a record),
# Worktree (a new work in a worktree that exists), or New (a new work and a new branch). Folder is the folder that you
# gave for "Other folder". WorkKind is the kind of work that the task needs: a work of another kind is not the default.
function Select-WorkCandidate {
	param([object[]]$Candidates, [object]$TaskInfo, [object]$Dispatch, [string]$WorkKind)
	$candidate = Get-ExactCandidate $Candidates $WorkKind
	if ($candidate) {
		$what = if ($candidate.Record) { "the work ""$(Split-Path $candidate.Record.Folder -Leaf)"" (round $(if ($candidate.Record.State.round) { $candidate.Record.State.round } else { 1 }), $($candidate.Record.State.phase))" } else { "the branch $($candidate.Branch)" }
		$also = @($candidate.Record.State.moreRepositories | Where-Object { $_ } | ForEach-Object { $_.worktree })
		if (Read-WorkContinue "Continue $what in $($candidate.Worktree)$(if ($also.Count) { " and $($also -join ', ')" })?") { return New-WorkChoice $candidate }
	} else {
		$names = @{ design = 'a design work'; impl = 'an implementation' }
		foreach ($other in @($Candidates | Where-Object { $_.Exact -and (Test-OtherKindCandidate $_ $WorkKind) })) {
			Write-AgentNotice "The work ""$(Split-Path $other.Record.Folder -Leaf)"" has the workflow of the task, but the task needs $($names[$WorkKind]): Impl does not propose it."
		}
	}
	$shown = @($Candidates | Select-Object -First 9)
	# The choice of the dispatcher is in the list also when it is not in the first 9.
	if ($Dispatch.Candidate -and $Dispatch.Candidate -notin $shown) { $shown = @(@($shown | Select-Object -First 8) + $Dispatch.Candidate) }
	$mark = "  $([char]0x2190) Codex"
	if ($shown.Count) {
		Write-Host 'Works and branches of the job, the most probable first:' -ForegroundColor Cyan
		for ($index = 0; $index -lt $shown.Count; $index++) { Write-Host "  $($index + 1). $(Format-WorkCandidate $shown[$index])$(if ($Dispatch -and $shown[$index] -eq $Dispatch.Candidate) { $mark })" }
		if ($Candidates.Count -gt $shown.Count) { Write-Host "  ($($Candidates.Count - $shown.Count) more: give the folder of the worktree with ""Other folder"")" -ForegroundColor DarkGray }
	} else {
		Write-Host "No work and no branch of $($TaskInfo.Job.Number) found." -ForegroundColor DarkGray
	}
	$newItem = $shown.Count + 1
	$otherItem = $shown.Count + 2
	Write-Host "  $newItem. New work: a new branch in a new worktree$(if ($Dispatch -and -not $Dispatch.Candidate) { $mark })"
	Write-Host "  $otherItem. Other folder: a worktree or the folder of a work"
	# The default is the first item with a worktree and evidence of this workflow, or else without evidence of another
	# workflow, whose branch is the work of that workflow; else a new work.
	$default = $newItem
	$byRules = -not $Dispatch
	if ($Dispatch) {
		# The choice of the dispatcher, when Impl can continue there; else a new work. For a work of another kind, the
		# rules below give the default.
		$index = [array]::IndexOf($shown, $Dispatch.Candidate)
		if ($Dispatch.Candidate -and (Test-OtherKindCandidate $Dispatch.Candidate $WorkKind)) {
			Write-AgentNotice "Codex chose a work of another kind, $(Split-Path $Dispatch.Candidate.Record.Folder -Leaf): Impl proposes the default by its rules."
			$byRules = $true
		}
		elseif ($Dispatch.Candidate -and $index -ge 0 -and (Test-CandidateWorktree $Dispatch.Candidate)) { $default = $index + 1 }
		elseif ($Dispatch.Candidate) { Write-AgentNotice "Codex chose the branch $($Dispatch.Candidate.Branch), which has no worktree: open it with branches and start Impl again, or select another item. The default is a new work." }
	}
	if ($byRules) {
		for ($index = 0; $index -lt $shown.Count; $index++) {
			if (-not (Test-CandidateWorktree $shown[$index])) { continue }
			# A work of another kind is not the default, also with this workflow.
			if (Test-OtherKindCandidate $shown[$index] $WorkKind) { continue }
			if ($shown[$index].ThisWorkflow -or (-not $shown[$index].OtherWorkflows.Count -and $shown[$index].Score -gt 0)) { $default = $index + 1 }
			break
		}
	}
	while ($true) {
		$typed = Read-AgentAnswer "Work [$default]"
		$answer = if ($typed) { $typed } else { "$default" }
		if ($answer -match '^\d+$' -and [int]$answer -ge 1 -and [int]$answer -le $otherItem) {
			$number = [int]$answer
			if ($number -eq $newItem) { return @{ Kind = 'New'; Candidate = $null; Folder = $null } }
			if ($number -eq $otherItem) {
				$path = Read-AgentAnswer 'Folder (a worktree, or the folder of a work with impl.json)'
				if ($path -and (Test-Path -LiteralPath $path -PathType Container)) { return @{ Kind = 'Folder'; Candidate = $null; Folder = (Resolve-Path -LiteralPath $path).ProviderPath.TrimEnd('\', '/') } }
				if (Test-AgentNoMoreAnswers $path) { throw 'Give the folder of a worktree or of a work.' }
				Write-AgentNotice "There is no folder $path."
				continue
			}
			$candidate = $shown[$number - 1]
			if (Test-CandidateWorktree $candidate) { return New-WorkChoice $candidate }
			$where = if ($candidate.Local) { "the branch $($candidate.Branch) has no worktree" } else { "the branch $($candidate.Branch) is only on origin" }
			Write-AgentNotice "Impl cannot continue there: $where. Open it with branches in $($candidate.Clone.Path), and start Impl again, or select another item."
			if (Test-AgentNoMoreAnswers $typed) { throw "$where." }
			continue
		}
		if (Test-AgentNoMoreAnswers $typed) { throw "Give a number from 1 to $otherItem." }
		Write-AgentNotice "Give a number from 1 to $otherItem."
	}
}

# Whether Impl can continue in a candidate: it has a worktree, or the worktree of its work exists.
function Test-CandidateWorktree {
	param([object]$Candidate)
	[bool]($Candidate.Worktree -or ($Candidate.Record -and $Candidate.Record.State.worktree -and (Test-Path -LiteralPath ([string]$Candidate.Record.State.worktree) -PathType Container)))
}

function New-WorkChoice {
	param([object]$Candidate)
	if ($Candidate.Record) { @{ Kind = 'Record'; Candidate = $Candidate; Folder = $Candidate.Record.Folder } } else { @{ Kind = 'Worktree'; Candidate = $Candidate; Folder = $Candidate.Worktree } }
}

# Asks for the repository of a new work: a number of the list, or a name. The list has the repositories of the
# Preferred names first (owner/name of the dispatcher, then the names of the repositories with branches of the job and
# of the recent ones), then the others. Reasons has the reasons of the dispatcher by owner/name. More has the
# repositories of the dispatcher that Clones does not have (New-GitHubRepositoryItem): Impl clones the selected ones
# (Install-WorkClone). A typed name is first a whole name: of the list, or of GitHub (Find-GitHubRepositories): a name
# of the default owner, owner/name, or a GitHub link. Then it is a part of a name: of the list, or else of the list of
# GitHub or of the search of GitHub, and a repository without a clone found so needs a yes. Returns the selected items:
# clones of Get-WorkClones, and items of New-GitHubRepositoryItem.
function Select-WorkClone {
	param([object[]]$Clones, [string[]]$Preferred, [hashtable]$Reasons = @{}, [object[]]$More = @())
	$all = @(@($Clones) + @($More | Where-Object { $_ -and -not @($Clones).Contains($_) }))
	if (-not $all.Count) { throw "Impl found no clone in $(Join-Path (Get-PathsConfig).githubBase (Get-PathsConfig).defaultOwner)." }
	$ordered = [System.Collections.Generic.List[object]]::new()
	foreach ($name in @($Preferred | Where-Object { $_ })) {
		# Owner/name tells a repository of another owner from a clone with the same name.
		$clone = @($all | Where-Object { $_.Repository -ieq $name })[0]
		if (-not $clone) { $clone = @($all | Where-Object { $_.Name -ieq $name })[0] }
		if ($clone -and -not $ordered.Contains($clone)) { $ordered.Add($clone) }
	}
	foreach ($clone in $all) { if (-not $ordered.Contains($clone)) { $ordered.Add($clone) } }
	$shown = @($ordered | Select-Object -First 9)
	if ($shown[0].Remote) { Write-AgentNotice "Codex proposes $($shown[0].Repository), which has no clone: Enter clones it into $($shown[0].Path)." }
	Write-Host 'Repository of the new work:' -ForegroundColor Cyan
	for ($index = 0; $index -lt $shown.Count; $index++) {
		$item = $shown[$index]
		$reason = if ($item.Repository) { $Reasons[[string]$item.Repository] }
		$where = if ($item.Remote) { "  (no clone: Impl clones $($item.Repository)$(if (-not $item.Push) { ', you cannot push to it' }))" } elseif ($item.Repository -and $item.Path -notlike "$(Join-Path (Get-PathsConfig).githubBase (Get-PathsConfig).defaultOwner)$([IO.Path]::DirectorySeparatorChar)*") { "  ($($item.Repository))" }
		Write-Host "  $($index + 1). $($item.Name)$where$(if ($reason) { "  $([char]0x2190) Codex: $reason" })"
	}
	if ($ordered.Count -gt $shown.Count) { Write-Host "  or the name of one of $($ordered.Count) clones" -ForegroundColor DarkGray }
	Write-Host '  or a repository of GitHub without a clone: its name, owner/name, or its link' -ForegroundColor DarkGray
	# The repositories of the default owner on GitHub: Impl reads them only for a name of no clone.
	$catalog = $null
	while ($true) {
		$typed = Read-AgentAnswer 'Repository [1] (a number or a name; more of them for more repositories: 1,3)'
		$answer = if ($typed) { $typed } else { '1' }
		$chosen = [System.Collections.Generic.List[object]]::new()
		$problem = $null
		foreach ($part in @($answer -split '[,;\s]+' | Where-Object { $_ })) {
			if ($part -match '^\d+$') {
				if ([int]$part -lt 1 -or [int]$part -gt $shown.Count) { $problem = "Give a number from 1 to $($shown.Count), or a name."; break }
				$found = @($shown[[int]$part - 1])
			} else {
				# The whole name: of the list, else of GitHub. Then a part of a name: of the list, else of GitHub.
				$found = @($ordered | Where-Object { $_.Name -ieq $part -or $_.Repository -ieq $part })
				$partOfName = $false
				if (-not $found.Count) {
					if ($null -eq $catalog) { $catalog = @(Get-GitHubRepositories) }
					$found = @(Find-GitHubRepositories $part $catalog)
				}
				if (-not $found.Count) { $found = @($ordered | Where-Object { $_.Name -like "*$([WildcardPattern]::Escape($part))*" }) }
				if (-not $found.Count) {
					$found = @(Find-GitHubRepositories $part $catalog -Search)
					$partOfName = $true
				}
				# A clone that the list has comes as that item.
				$found = @($found | ForEach-Object { $item = $_; $known = @($ordered | Where-Object { $_.Path -eq $item.Path })[0]; if ($known) { $known } else { $item } })
				if ($found.Count -eq 1 -and $found[0].Remote -and $partOfName -and -not (Read-AgentYesNo "Clone $($found[0].Repository) into $($found[0].Path)?")) {
					$problem = 'Give another name.'
					break
				}
			}
			if ($found.Count -ne 1) {
				$problem = if ($found.Count) { "More repositories have ""$part"" in their names: $(@($found | Select-Object -First 8 | ForEach-Object { if ($_.Repository) { $_.Repository } else { $_.Name } }) -join ', ')$(if ($found.Count -gt 8) { ', …' }). Give the whole name." } else { "No clone and no repository of GitHub has ""$part"" in its name." }
				break
			}
			# The same repository can come by a number, a name, and owner/name.
			if (-not @($chosen | Where-Object { $_.Path -eq $found[0].Path }).Count) { $chosen.Add($found[0]) }
		}
		# The caller collects the clones with @(): one or more.
		if (-not $problem -and $chosen.Count) { return $chosen.ToArray() }
		if (-not $problem) { $problem = 'Give a number or a name.' }
		if (Test-AgentNoMoreAnswers $typed) { throw $problem }
		Write-AgentNotice $problem
	}
}

# Clones a repository that the user selected for a new work (an item of New-GitHubRepositoryItem) into the folder of
# its owner, as clone does: only its default branch (Invoke-InvestigationClone). Returns the clone: Name, Path, and
# Repository. A clone that another program made in the meantime stays.
function Install-WorkClone {
	param([object]$Item)
	$owner, $name = $Item.Repository -split '/', 2
	$path = Get-RepositoryFolder $owner $name
	if (-not $path) {
		Write-Host "Cloning $($Item.Repository) into $($Item.Path)..." -ForegroundColor DarkGray
		$path = Invoke-InvestigationClone $owner $name
	}
	if (-not $Item.Push) { Write-AgentNotice "You cannot push to $($Item.Repository): ask for access before the push of the branch." }
	[pscustomobject]@{ Name = $name; Path = $path; Repository = $Item.Repository }
}

# Runs create -NonInteractive in a clone for a branch. Returns Code and Result (the result line of create, or $null).
function Invoke-CreateBranch {
	param([object]$Clone, [string]$Name, [switch]$Exact)
	Write-Host "create: $Name in $($Clone.Path)" -ForegroundColor DarkGray
	$lines = [System.Collections.Generic.List[string]]::new()
	# -Exact keeps the name as it is (-NoPrefix of create): the other repositories of a work get the same name.
	$more = @(if ($Exact) { '-NoPrefix' })
	& $pwsh -NoProfile -File (Join-Path $PSScriptRoot 'create.ps1') -NonInteractive -WorkDir $Clone.Path -BranchName $Name @more 2>&1 | ForEach-Object {
		$line = "$_"
		$lines.Add($line)
		if ($line -notmatch '^\{"status"') { Write-Host $line }
	}
	$code = $LASTEXITCODE
	if ($code -eq 130) { throw [System.Management.Automation.PipelineStoppedException]::new() }
	$result = @($lines | Where-Object { $_ -match '^\{"status"' }) | Select-Object -Last 1
	[pscustomobject]@{ Code = $code; Result = $(if ($result) { try { $result | ConvertFrom-Json } catch { $null } }) }
}

# The worktree of the branch of a work in one more clone: create makes it with the same name, or the clone has it in a
# worktree already. Returns Repository, Worktree, and Branch; throws when the clone has the branch without a worktree, or
# origin has it.
function Add-WorkBranch {
	param([object]$Clone, [string]$Branch)
	$made = Invoke-CreateBranch $Clone $Branch -Exact
	$result = $made.Result
	# create writes the folders of the name as the branches of the clone write them, such as aem/ for AEM/.
	if ($result.branch -and [string]$result.branch -ine $Branch) { throw "create gave the branch $($result.branch) in $($Clone.Name), not $($Branch): $($result.path)." }
	if ($result.branch -and [string]$result.branch -cne $Branch) { Write-AgentNotice "The branch in $($Clone.Name) is $($result.branch): the clone writes its folders so." }
	if ($made.Code -in 0, 3 -and $result.status -eq 'created') {
		if ($made.Code -eq 3) { Write-AgentNotice "create made the branch in $($Clone.Name), but did not push it." }
	} elseif ($made.Code -eq 2 -and $result.where -eq 'local' -and $result.path -and (Test-Path -LiteralPath $result.path -PathType Container)) {
		Write-Host "$($Clone.Name) has the branch $Branch in $($result.path): the work uses it." -ForegroundColor DarkGray
	} elseif ($made.Code -eq 2) {
		throw "$($Clone.Name) has the branch $Branch $(if ($result.where -eq 'origin') { 'on origin' } else { 'without a worktree' }): open it with branches in $($Clone.Path), and start Impl again."
	} else {
		throw "create did not make the branch $Branch in $($Clone.Name) (exit code $($made.Code))."
	}
	[pscustomobject]@{ Repository = $Clone.Repository; Worktree = ([string]$result.path).TrimEnd('\', '/'); Branch = [string]$result.branch }
}

# The base of the changes of a worktree: the newest merge base with the base branch of the pull request, or else with
# origin/HEAD, origin/master, or origin/main. ImplStep finds it again for each review pass by its ref.
function Get-WorkBase {
	param([string]$Worktree, [string]$BaseBranch)
	$base = $null
	foreach ($ref in @(@(if ($BaseBranch) { "origin/$BaseBranch" }) + 'origin/HEAD', 'origin/master', 'origin/main')) {
		$sha = "$(git -C $Worktree merge-base HEAD $ref 2>$null)".Trim()
		if ($LASTEXITCODE -eq 0 -and $sha) { $base = [ordered]@{ ref = $ref; commit = $sha }; break }
	}
	if (-not $base) { $base = [ordered]@{ ref = 'HEAD'; commit = "$(git -C $Worktree rev-parse HEAD)".Trim() } }
	# Without the base branch of the pull request in the clone, the base comes from another branch for now; the work
	# keeps that branch as its ref, so that a review pass after a fetch of it compares with it (Update-Base).
	if ($BaseBranch -and $base.ref -ne "origin/$BaseBranch") {
		Write-AgentNotice "The clone has no origin/$BaseBranch, the base branch of the pull request: the review compares with $($base.ref) until you fetch it (git fetch origin $($BaseBranch):refs/remotes/origin/$BaseBranch)."
		$base.ref = "origin/$BaseBranch"
	}
	# ImplStep finds the base again for each review pass by its branch: origin/HEAD names it.
	if ($base.ref -eq 'origin/HEAD') {
		$target = "$(git -C $Worktree symbolic-ref --short refs/remotes/origin/HEAD 2>$null)".Trim()
		if ($target) { $base.ref = $target }
	}
	$base
}

# The clones of the names of -AddRepository, such as CargoWise.Shared. Throws for an unknown name before a change.
function Get-AddRepositoryClones {
	param([string[]]$Names)
	$allClones = @(Get-WorkClones)
	$found = [System.Collections.Generic.List[object]]::new()
	foreach ($cloneName in @($Names | ForEach-Object { $_ -split '[,;\s]+' } | Where-Object { $_ })) {
		$clone = @($allClones | Where-Object { $_.Name -ieq $cloneName })[0]
		if (-not $clone) { throw "No clone has the name $cloneName in $(Join-Path (Get-PathsConfig).githubBase (Get-PathsConfig).defaultOwner)." }
		if (-not $found.Contains($clone)) { $found.Add($clone) }
	}
	@($found)
}

# The marks of the branch of a work in a worktree: the job and all workflows of the work.
function Set-WorkMarks {
	param([string]$Worktree, [string]$Branch, [string]$Job, [string[]]$Workflows)
	$keys = @($Workflows | Where-Object { $_ })
	if (-not $keys.Count) { Set-WorkBranchMark $Worktree $Branch $Job $null }
	foreach ($key in $keys) { Set-WorkBranchMark $Worktree $Branch $Job $key }
}

# The entry of moreRepositories of the state for a worktree of Add-WorkBranch.
function New-MoreRepository {
	param([object]$Made)
	[ordered]@{ repository = $Made.Repository; worktree = $Made.Worktree; branch = $Made.Branch; base = (Get-WorkBase $Made.Worktree $null); pullRequest = $null }
}

# The repositories that Impl proposes first for a new work. The repositories of works of another kind do not come first.
# First come those of the branches and the works of the job, then those of the other recent works of Impl. Then come
# the recent ones of repo (Configuration\RecentRepos.json). For a design work, the repositories of documents (such as
# Customs.Specifications or DevTools.Content) come first: of the branches of the job, then the other ones.
function Get-PreferredClones {
	param([object[]]$Candidates, [string]$Kind = 'impl', [object[]]$Clones)
	$names = [System.Collections.Generic.List[string]]::new()
	if ($Kind -eq 'design') {
		foreach ($candidate in $Candidates) { if ($candidate.Clone.Name -match $workDocumentRepositoryPattern) { $names.Add([string]$candidate.Clone.Name) } }
		foreach ($clone in $Clones) { if ($clone.Name -match $workDocumentRepositoryPattern) { $names.Add([string]$clone.Name) } }
	}
	foreach ($candidate in $Candidates) { if (-not (Test-OtherKindCandidate $candidate $Kind)) { $names.Add([string]$candidate.Clone.Name) } }
	$root = Join-Path (Get-WorkDataFolder) 'ediProd.WIs'
	$records = @(Get-ChildItem -Path (Join-Path $root '*\Impl\*\impl.json') -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 20)
	foreach ($file in $records) {
		$data = try { [IO.File]::ReadAllText($file.FullName) | ConvertFrom-Json } catch { $null }
		$dataKind = if ($data.kind) { [string]$data.kind } else { 'impl' }
		if ($data.repository -and $dataKind -eq $Kind) { $names.Add(([string]$data.repository -split '/')[-1]) }
	}
	$recent = try { [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Configuration\RecentRepos.json')) | ConvertFrom-Json -AsHashtable } catch { $null }
	if ($recent) { foreach ($name in @($recent[([string](Get-PathsConfig).defaultOwner).ToLowerInvariant()])) { if ($name) { $names.Add([string]$name) } } }
	@($names | Where-Object { $_ } | Select-Object -Unique)
}

# Makes the branch of a new work in a new worktree with create -NonInteractive, from the clone. Asks for the name of the
# branch: Enter takes the Proposed name. A branch that is already in a worktree of the clone becomes the branch of the
# work. Returns Worktree and Branch.
function New-WorkBranch {
	param([object]$Clone, [string]$Proposed)
	while ($true) {
		$typed = Read-AgentAnswer "Branch [$Proposed] (create adds AEM/ to a name without it)"
		$name = if ($typed) { $typed } else { $Proposed }
		$made = Invoke-CreateBranch $Clone $name
		$code = $made.Code
		$result = $made.Result
		if ($code -in 0, 3 -and $result.status -eq 'created') {
			if ($code -eq 3) { Write-AgentNotice 'create made the branch, but did not push it.' }
			return [pscustomobject]@{ Worktree = ([string]$result.path).TrimEnd('\', '/'); Branch = [string]$result.branch }
		}
		if ($code -eq 2 -and $result.where -eq 'local' -and $result.path -and (Test-Path -LiteralPath $result.path -PathType Container)) {
			if (Read-AgentYesNo "The branch $($result.branch) is in $($result.path). Make the work there?") { return [pscustomobject]@{ Worktree = ([string]$result.path).TrimEnd('\', '/'); Branch = [string]$result.branch } }
		} elseif ($code -eq 2) {
			Write-AgentNotice "The branch $($result.branch) exists $(if ($result.where -eq 'origin') { 'on origin' } else { 'without a worktree' }): give another name, or open it with branches and start Impl again."
		} else {
			throw "create did not make the branch (exit code $code)."
		}
		if (Test-AgentNoMoreAnswers $typed) { throw "The branch $name exists." }
	}
}

# A text of ediProd for a statement: Limit characters at most.
function Limit-WorkText {
	param([string]$Text, [int]$Limit = $workNotesLimit)
	if ($Text.Length -le $Limit) { return $Text }
	"$($Text.Substring(0, $Limit).TrimEnd())`n…(дальше — в контексте задачи)"
}

# The statement of a task: what to implement, the notes of the task, after an iteration the notes of the review task,
# and the files of the earlier work. The sections of the earlier rounds and of the context come later
# (Get-EarlierRoundsText, Get-WorkContext).
function New-TaskStatement {
	param([object]$TaskInfo, [object]$Predecessor, [string]$Kind = 'impl')
	$lines = [System.Collections.Generic.List[string]]::new()
	if ($Kind -eq 'design' -and $TaskInfo.Type -eq 'CNK') {
		$lines.Add("Разбей задачу $($TaskInfo.Job.Number) «$($TaskInfo.Job.Title)» на workflow по чанкам её Detailed Build Design (DBD).")
		$lines.Add('')
		$lines.Add("- Задача ediProd: $($TaskInfo.Type) «$($TaskInfo.Title)», $($TaskInfo.Url).")
		$lines.Add('- DBD — в этой рабочей копии: его PR в заметках задачи DDB или в описании задачи (раздел «Контекст»). Чанки и их зависимости — в разделе DBD о реализации агентами.')
	} elseif ($Kind -eq 'design') {
		$lines.Add("Разработай Detailed Build Design (DBD) задачи $($TaskInfo.Job.Number) «$($TaskInfo.Job.Title)», workflow «$($TaskInfo.Workflow.Title)».")
		$lines.Add('')
		$lines.Add("- Задача ediProd: $($TaskInfo.Type) «$($TaskInfo.Title)», $($TaskInfo.Url).")
		$lines.Add('- Требования — в описании, заметках и eDocs задачи, в High Level Design и спецификации, если они есть: см. раздел «Контекст».')
		$lines.Add('- Место, шаблон и правила документа — в инструкциях этой рабочей копии. Затронутый код — в локальных клонах целевых репозиториев: читай его там и ничего в них не меняй.')
	} else {
		$lines.Add("Реализуй workflow «$($TaskInfo.Workflow.Title)» задачи $($TaskInfo.Job.Number) «$($TaskInfo.Job.Title)».")
		$lines.Add('')
		$lines.Add("- Задача ediProd: $($TaskInfo.Type) «$($TaskInfo.Title)», $($TaskInfo.Url).")
		$lines.Add('- Требования — в описании, заметках и eDocs задачи и в спецификации, если она есть: см. раздел «Контекст». Реализуй то, что относится к этому workflow.')
	}
	if ($TaskInfo.Notes) {
		$lines.Add('')
		$lines.Add('## Заметки задачи')
		$lines.Add('')
		$lines.Add((Limit-WorkText $TaskInfo.Notes))
	}
	if ($TaskInfo.Review) {
		$lines.Add('')
		$lines.Add('## Замечания ревью')
		$lines.Add('')
		$lines.Add("Ревью $($TaskInfo.Review.Type) «$($TaskInfo.Review.Title)» ($($TaskInfo.Review.Url)) было перед этой задачей. Если оно вернуло работу на доработку, исправь замечания: заметки ревью ниже, а открытые обсуждения PR — в его локальной копии (``Threads.md``), если она есть в разделе «Контекст», или в самом PR.")
		if ($TaskInfo.Review.Notes) {
			$lines.Add('')
			$lines.Add((Limit-WorkText $TaskInfo.Review.Notes))
		}
	}
	if ($Predecessor) {
		$files = @(foreach ($path in @(Get-WorkFiles $Predecessor.Folder)) { "- ``$path``" })
		$lines.Add('')
		$lines.Add('## Предыдущая работа')
		$lines.Add('')
		$lines.Add("Эта работа продолжает работу «$($Predecessor.State.name)» в ветке ``$($Predecessor.State.branch)`` (``$($Predecessor.State.worktree)``). Учти её решения и выводы:")
		foreach ($line in $files) { $lines.Add($line) }
	}
	$lines -join "`n"
}

# The section of the statement of a new round with the files of the earlier rounds, after Start-WorkRound moved them
# into Rounds\<n>. $null in the first round.
function Get-EarlierRoundsText {
	param([System.Collections.IDictionary]$State, [string]$WorkFolder)
	$earlier = @(foreach ($round in @($State.rounds | Where-Object { $_ })) {
		$folder = Join-Path $WorkFolder ([string]$round.folder)
		$files = @(foreach ($name in 'Summary.md', 'Task.md') { $path = Join-Path $folder $name; if (Test-Path -LiteralPath $path -PathType Leaf) { "``$path``" } })
		if ($files.Count) { "- Раунд $($round.n): $($files -join ', ')." }
	})
	if (-not $earlier.Count) { return $null }
	@(
		'## Прошлые раунды'
		''
		"Это раунд $($State.round) той же работы, в той же ветке. Итоги и постановки прошлых раундов (журнал всех раундов — ``$(Join-Path $WorkFolder 'Journal.md')``):"
		$earlier
	) -join "`n"
}

# The context section of the statement, after the waits for GetContext and GetPR: ContextNote and CopyNote for the
# prompts, and Section, the text of the section, or $null without a job and a pull request.
function Get-WorkContext {
	param([object]$Job, [object]$Link, [object]$ContextRun, [object]$CopyRun)
	$contextFolder = Get-AgentResultFolder (Wait-AgentBackground $ContextRun "GetContext $($Job.Number)")
	$copyResult = Wait-AgentBackground $CopyRun "GetPR $($Link.Url)"
	$copyFolder = Get-AgentResultFolder $copyResult
	# The description file has the kind of the job at the start of its name: WI_, CS_, or PRJ_.
	$contextFile = if ($contextFolder) { Join-Path $contextFolder "$($Job.Number -replace '\d+$')_Description.md" }
	$contextNote = if ($contextFile -and (Test-Path -LiteralPath $contextFile -PathType Leaf)) {
		"контекст сохранён: ``$contextFile`` (skill ``ediprod-wi-context``)."
	} elseif ($Job.Number -match '^(?:WI|CS|PRJ)\d') {
		"контекст не сохранился: сохрани его командой ``GetContext $($Job.Number)`` (skill ``ediprod-wi-context``)."
	} elseif ($Job) {
		"прочитай описание и заметки $($Job.Number) в ediProd, например через edi CLI."
	}
	$copyNote = if ($copyFolder) { "``$(Join-Path $copyFolder 'PR.md')`` (skill ``github-pr-context``)" } elseif ($Link -and $CopyRun) { "копии нет ($(Get-AgentResultProblem $copyResult)): читай PR через ``gh``." } elseif ($Link) { 'копии нет: читай PR через `gh`.' }
	$section = if ($Job -or $Link) {
		@(
			'## Контекст'
			''
			if ($Job) { "- $($Job.Number): $contextNote" }
			if ($Link) { "- PR $($Link.Url): $copyNote" }
		) -join "`n"
	}
	[pscustomobject]@{ ContextNote = $contextNote; CopyNote = $copyNote; Section = $section; ContextFolder = $contextFolder }
}

# The prerequisite links of a workflow that a design work of the job planned for its chunks (Chunks.result.json of
# DesignJob chunk) and that ediProd does not have in the context of GetContext. PAVE has no API for these links: the
# design work only lists them, and the user adds them.
function Get-MissingChunkLinks {
	param([string]$JobFolder, [string]$WorkflowKey, [string]$ContextFolder)
	if (-not $JobFolder -or -not $WorkflowKey -or -not $ContextFolder) { return @() }
	$context = try { [IO.File]::ReadAllText((Join-Path $ContextFolder 'context.json')) | ConvertFrom-Json } catch { return @() }
	# Without the links of all workflows, the comparison would report links that exist.
	if (@(@($context.workflows.job.errors) + @($context.workflows.items | Where-Object { $_ } | ForEach-Object { $_.errors }) | Where-Object { $_ }).Count) { return @() }
	$present = @{}
	foreach ($link in @($context.workflows.links | Where-Object { $_ })) { $present["$($link.from)>$($link.to)"] = $true }
	@(foreach ($record in @(Get-WorkRecords $JobFolder | Where-Object { $_.State.kind -eq 'design' })) {
		$result = try { [IO.File]::ReadAllText((Join-Path $record.Folder 'Chunks.result.json')) | ConvertFrom-Json } catch { $null }
		foreach ($link in @($result.links | Where-Object { $_ -and ($_.from -eq $WorkflowKey -or $_.to -eq $WorkflowKey) })) {
			if (-not $present["$($link.from)>$($link.to)"]) { $link }
		}
	})
}

# Tells the user the missing links of Get-MissingChunkLinks. Returns the section of the statement for the agent, or $null.
function Show-MissingChunkLinks {
	param([object[]]$Links)
	if (-not @($Links).Count) { return $null }
	$names = @($Links | ForEach-Object { "'$($_.fromTitle)' -> '$($_.toTitle)'" })
	Write-AgentNotice "The chunks of the DBD need prerequisite links that ediProd does not have: $($names -join '; '). Add them in ediProd: Workflow & Tracking > Relationship Navigator > Add Pre-requisites. The second workflow of each link gets the first one as its prerequisite."
	@(
		'## Связи чанков'
		''
		'В ediProd нет связей-предусловий, которые DBD задал для чанков этого workflow: второй workflow каждой строки ждёт первый. Добавляю их я: в начале работы напомни мне о них.'
		@($Links | ForEach-Object { "- «$($_.fromTitle)» → «$($_.toTitle)»" })
	) -join "`n"
}

# The files of a work that tell another session what the work did: the journal, the summaries and the statements of the
# rounds, and the messages of the user.
function Get-WorkFiles {
	param([string]$WorkFolder)
	@(
		foreach ($name in 'Journal.md', 'Summary.md', 'Task.md', 'UserPrompts.md') { Join-Path $WorkFolder $name }
		Get-ChildItem -LiteralPath (Join-Path $WorkFolder 'Rounds') -Directory -ErrorAction SilentlyContinue | Sort-Object { [int]($_.Name -replace '\D') } | ForEach-Object {
			foreach ($name in 'Summary.md', 'Task.md') { Join-Path $_.FullName $name }
		}
	) | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf }
}

# Asks for the earlier work whose files a new work gets: a work of the job, such as the work before a rework. Enter
# gives none. Returns a record of Get-WorkRecords, or $null.
function Select-Predecessor {
	param([object[]]$Records)
	$shown = @($Records | Select-Object -First 9)
	if (-not $shown.Count) { return $null }
	Write-Host 'Earlier works of the job. The new work gets the journal and the summaries of the one that it continues:' -ForegroundColor Cyan
	for ($index = 0; $index -lt $shown.Count; $index++) {
		$state = $shown[$index].State
		Write-Host "  $($index + 1). $(Split-Path $shown[$index].Folder -Leaf)  $($state.branch)  ($($state.phase))"
	}
	while ($true) {
		$typed = Read-AgentAnswer 'Continues the work [none] (a number)'
		if (-not $typed -or $typed -eq '-') { return $null }
		if ($typed -match '^\d+$' -and [int]$typed -ge 1 -and [int]$typed -le $shown.Count) { return $shown[[int]$typed - 1] }
		if (Test-AgentNoMoreAnswers $typed) { throw "Give a number from 1 to $($shown.Count), or Enter for none." }
		Write-AgentNotice "Give a number from 1 to $($shown.Count), or Enter for none."
	}
}

# The works of Impl in a worktree: of the job of the mark of the branch, or of the job number in its name.
function Find-WorktreeWorks {
	param([string]$Worktree, [string]$Branch)
	$number = Get-WorkBranchJob $Worktree $Branch
	if (-not $number) { $number = Find-JobNumber @($Branch) -IgnoreCase }
	if (-not $number) { return @() }
	$jobFolder = Find-JobFolder $number
	# The worktree can be the main one of a work, or another repository of it.
	@(Get-WorkRecords $jobFolder | Where-Object {
		$paths = @(@($_.State.worktree) + @($_.State.moreRepositories | Where-Object { $_ } | ForEach-Object { $_.worktree }) | ForEach-Object { ([string]$_).TrimEnd('\', '/') })
		$Worktree.TrimEnd('\', '/') -in $paths
	})
}

# ---- Names and folders ----

# The folder of a work from a path: the folder itself when it has impl.json, else a work in its Impl\ folder, such as of
# a job. With more works, Impl asks which one.
function Resolve-WorkFolder {
	param([string]$Path)
	$full = (Resolve-Path -LiteralPath $Path).ProviderPath.TrimEnd('\', '/')
	if (Test-Path -LiteralPath (Join-Path $full 'impl.json') -PathType Leaf) { return $full }
	$works = @(Get-ChildItem -LiteralPath (Join-Path $full 'Impl') -Directory -ErrorAction SilentlyContinue | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'impl.json') -PathType Leaf } | Sort-Object LastWriteTime -Descending)
	if (-not $works.Count) { throw "$full has no work of Impl: give the folder of a work, with impl.json, or of its job." }
	if ($works.Count -eq 1) { return $works[0].FullName }
	for ($index = 0; $index -lt $works.Count; $index++) {
		$phase = try { ([IO.File]::ReadAllText((Join-Path $works[$index].FullName 'impl.json')) | ConvertFrom-Json).phase } catch { '?' }
		Write-Host "  $($index + 1). $($works[$index].Name)  ($phase, $($works[$index].LastWriteTime.ToString('yyyy-MM-dd HH:mm')))"
	}
	while ($true) {
		$answer = Read-AgentAnswer 'Work [1]'
		if (-not $answer) { $answer = '1' }
		if ($answer -match '^\d+$' -and [int]$answer -ge 1 -and [int]$answer -le $works.Count) { return $works[[int]$answer - 1].FullName }
		Write-AgentNotice "Give a number from 1 to $($works.Count)."
	}
}

# ---- Background commands ----

# ---- Sessions ----

# The section of the first message of a new session of a work that has history: the files from which the agent learns
# what the earlier sessions did.
function Get-HandoffText {
	param([string]$WorkFolder)
	$items = @(
		if (Test-Path -LiteralPath (Join-Path $WorkFolder 'Journal.md') -PathType Leaf) { "- ``$(Join-Path $WorkFolder 'Journal.md')`` — журнал всех раундов: что сделано на каждой точке, решения и их причины." }
		foreach ($round in @(Get-ChildItem -LiteralPath (Join-Path $WorkFolder 'Rounds') -Directory -ErrorAction SilentlyContinue | Sort-Object { [int]($_.Name -replace '\D') })) {
			$files = @(foreach ($name in 'Summary.md', 'Task.md') { $path = Join-Path $round.FullName $name; if (Test-Path -LiteralPath $path -PathType Leaf) { "``$path``" } })
			if ($files.Count) { "- Раунд $($round.Name): $($files -join ', ') — итог и постановка." }
		}
		if (Test-Path -LiteralPath (Join-Path $WorkFolder 'Summary.md') -PathType Leaf) { "- ``$(Join-Path $WorkFolder 'Summary.md')`` — итог текущего раунда." }
		if (Test-Path -LiteralPath (Join-Path $WorkFolder 'UserPrompts.md') -PathType Leaf) { "- ``$(Join-Path $WorkFolder 'UserPrompts.md')`` — мои сообщения прежним сессиям Claude." }
		foreach ($name in 'Plan.md', 'Research.md', 'Decisions.md', 'Remarks_Codex.md', 'Remarks_Claude.md', 'Replies_Claude.md', 'Replies_Codex.md') {
			if (Test-Path -LiteralPath (Join-Path $WorkFolder $name) -PathType Leaf) { "- ``$(Join-Path $WorkFolder $name)`` — текущего раунда." }
		}
	)
	if (-not $items.Count) { return $null }
	@(
		'Это новая сессия для работы, которая уже шла: памяти прежних сессий у тебя нет. Прежде чем действовать, восстанови картину по файлам папки работы:'
		$items
		'Затем посмотри `git log` и `git status` в рабочей копии: ветку могли менять после прежних сессий.'
	) -join "`n"
}

# The IDs of the remarks and the findings that Claude answered in Replies_Claude.md, as ImplStep.ps1 reads them.
function Get-RepliedIds {
	param([string]$WorkFolder)
	Get-AgentReplyIds (Join-Path $WorkFolder 'Replies_Claude.md')
}


# Adds the fields of the current version to the state of a work of an earlier version: the kind, the round, and the lists
# of the workflows, the tasks, and the rounds.
function Update-WorkStateSchema {
	param([System.Collections.IDictionary]$State)
	if (-not $State.kind) { $State.kind = 'impl' }
	foreach ($key in 'workflows', 'tasks', 'rounds', 'moreRepositories') { if ($null -eq $State[$key]) { $State[$key] = @() } }
	if (-not $State.round) { $State.round = 1 }
	if (-not $State.roundStartedAt) { $State.roundStartedAt = $State.createdAt }
	foreach ($key in 'predecessor', 'endedAt', 'summaryAt') { if (-not $State.Contains($key)) { $State[$key] = $null } }
	$State.schemaVersion = 2
}

# Adds the workflow and the task of TaskInfo to the state, each once: the task gets the current round.
function Add-WorkTask {
	param([System.Collections.IDictionary]$State, [object]$TaskInfo)
	if (-not $TaskInfo) { return }
	if ($TaskInfo.Workflow.Key -notin @($State.workflows | ForEach-Object { $_.key })) {
		$State.workflows = @(@($State.workflows | Where-Object { $_ }) + [ordered]@{ key = $TaskInfo.Workflow.Key; title = $TaskInfo.Workflow.Title })
	}
	if ($TaskInfo.Key -notin @($State.tasks | ForEach-Object { $_.key })) {
		$State.tasks = @(@($State.tasks | Where-Object { $_ }) + [ordered]@{ key = $TaskInfo.Key; type = $TaskInfo.Type; title = $TaskInfo.Title; url = $TaskInfo.Url; round = $State.round; at = (Get-AgentNow) })
	}
}

# The files of a round: Impl moves them into Rounds\<n> when the next round starts.
# The remarks and the replies have the names of the roles: of Codex and Claude in an implementation, the other way round
# in a design work (ImplStep.ps1).
$roundFiles = 'Task.md', 'Plan.md', 'Plan_Claude.md', 'Plan_Codex.md', 'PlanNotes_Codex.md', 'PlanNotes_Claude.md', 'Remarks_Codex.md', 'Remarks_Claude.md', 'Replies_Claude.md', 'Replies_Codex.md', 'Summary.md', 'Review', 'Loops', 'SpecRequests.md', 'Research.md', 'Decisions.md', 'Usage.md'
# The version of the phases of a design work (design.flow of impl.json): 2 has research, questions, and the review passes
# before the pull request. A design work without it keeps the phases of its version until its next round.
$designFlow = 2
# The version of the review rule of an implementation (passFlow of impl.json): 2 counts only the blockers and the important
# findings, and from the 10th pass a pass that is not clean stops the round. A round without it keeps the earlier rule:
# no finding at all, six passes.
$passFlow = 2

# The state of an important work in a round (important of impl.json, see Important work and ImplStep.ps1). An
# implementation keeps whether the round has decisions before the code, the checks of the decisions, and the
# acceptances; Retro tells that the work became important after its code: finished (after the end of the round) or
# partial. A design work keeps only the mark.
function New-ImportantState {
	param([string]$Kind, [bool]$Decisions, [string]$Retro)
	if ($Kind -eq 'design') { return [ordered]@{ flow = 1; since = (Get-AgentNow) } }
	[ordered]@{ flow = 1; since = (Get-AgentNow); decisions = $Decisions; retro = $(if ($Retro) { $Retro }); checks = @(); acceptances = @() }
}

# Starts the next round of a work: moves the files of the current round into Rounds\<n>, keeps a short record of it in
# rounds, and resets the phases. The caller writes Task.md and runs the step begin, which saves the snapshot of the start.
function Start-WorkRound {
	param([System.Collections.IDictionary]$State, [string]$WorkFolder, [string]$Planning, [string]$Phase)
	$n = [int]$State.round
	$archive = Join-Path $WorkFolder "Rounds\$n"
	$null = New-Item -ItemType Directory -Force $archive
	foreach ($name in $roundFiles) {
		$path = Join-Path $WorkFolder $name
		if (Test-Path -LiteralPath $path) { Move-Item -LiteralPath $path -Destination (Join-Path $archive $name) -Force }
	}
	$State.rounds = @(@($State.rounds | Where-Object { $_ }) + [ordered]@{
		n = $n; startedAt = $State.roundStartedAt; endedAt = $State.endedAt; phase = $State.phase
		checkpoints = [Math]::Max(0, @($State.checkpoints).Count - 1); passes = @($State.passes).Count
		tasks = @($State.tasks | Where-Object { $_ -and [int]$_.round -eq $n } | ForEach-Object { $_.key }); folder = "Rounds\$n"
	})
	$State.round = $n + 1
	$State.roundStartedAt = Get-AgentNow
	$State.planning = $Planning
	$State.phase = if ($Phase) { $Phase } elseif ($State.kind -eq 'design') { 'research' } elseif ($Planning -eq 'agents') { 'plan' } else { 'implement' }
	# The review rule of the current version (ImplStep.ps1): a round of an earlier version keeps its rule to its end.
	$State.passFlow = $passFlow
	# A design work gets the phases of the current version in its new round. Its pull request stays.
	if ($State.kind -eq 'design') { $State.design = [ordered]@{ flow = $designFlow; pullRequest = $State.design.pullRequest } }
	# An important implementation starts its checks again: with the decisions when the caller gives that phase.
	if ($State.important -and $State.kind -ne 'design') { $State.important = New-ImportantState $State.kind ($State.phase -eq 'decisions') }
	$State.plan = [ordered]@{ submitted = [ordered]@{}; revisions = @(); answers = @() }
	$State.checkpoints = @()
	$State.reviewed = 0
	$State.published = @()
	$State.delivered = @()
	$State.passes = @()
	$State.cleanInRow = 0
	$State.finishedAt = $null
	$State.endedAt = $null
	$State.summaryAt = $null
}

# Adds an entry to Journal.md of the work, as ImplStep.ps1 does.
function Add-WorkJournal {
	param([string]$WorkFolder, [int]$Round, [string]$Title, [string]$Text)
	$time = [datetime]::UtcNow.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture)
	[IO.File]::AppendAllText((Join-Path $WorkFolder 'Journal.md'), "## $time UTC — раунд $Round, $Title`n`n$($Text.Trim())`n`n", $utf8)
}

# The text for a Claude session that continues in an important implementation, which it did not know.
$importantSessionText = 'Работа стала ответственной (Impl -Important). Дальше код ты пишешь один: панели Codex и его замечаний к точкам больше нет. Каждую проверку делают двое, независимо друг от друга: новый субагент (решения до кода и проходы ревью — Opus, готовый код при приёмке — Fable) и Codex отдельным заданием. Субагенту давай как задание весь текст файла, который назовёт шаг: ничего не добавляй и не подсказывай находки, его файл итога не правь. Проверку Codex запускай командой из шага, в фоне (`run_in_background`): она сама передаёт итог шагам. Шаг идёт дальше, когда есть оба итога; если итога Codex ещё нет: `ImplStep wait`. Меня ты ждёшь, когда шаг или правила велят спросить меня: решения до кода, решения после приёмки, изменение границ, контракта или подхода, неясная постановка, конец работы. В остальное время не останавливайся.'

# Makes a work that continues important in its current round (-Important). An implementation starts with the decisions:
# after the fact when the round has code (important.retro), and a finished round opens again. Returns the text for a
# Claude session that continues, or $null.
function Enable-ImportantWork {
	param([System.Collections.IDictionary]$State, [string]$WorkFolder)
	if ($State.kind -eq 'design') {
		$State.important = New-ImportantState 'design'
		# The step researched writes the task of the Fable subagent: a research that Codex gave has no such task.
		$later = $State.phase -ne 'research'
		if ($later) { Write-AgentNotice 'The research of this round has its check already, or Claude checks it now: the check by Fable comes in the next round.' }
		Add-WorkJournal $WorkFolder ([int]$State.round) 'ответственная работа' "Исследование проверяет субагент Fable$(if ($later) { ', со следующего раунда' })."
		if ($later) { return $null }
		return 'Работа стала ответственной (Impl -Important): исследование проверит новый субагент Fable. Шаг проверки исследования скажет, как его запустить.'
	}
	$phase = $State.phase
	# Code of the round: checkpoints or passes, or else a change of a worktree after the snapshot of the start, also without
	# a checkpoint: a change of the files, or a commit of the branch itself. A merge of the base branch, such as by pump,
	# brings commits that the base branch has (also by a fast-forward) or that lie off the first-parent line (a merge
	# commit): they do not count. The base branch is the ref of the base, its local branch, or its baseline ref, as in
	# Update-Base of ImplStep.ps1.
	$start = @($State.checkpoints)[0]
	$entries = @([ordered]@{ worktree = $State.worktree; base = $State.base; head = [string]$start.head }) + @(foreach ($more in @($State.moreRepositories | Where-Object { $_ -and $_.worktree })) {
		[ordered]@{ worktree = $more.worktree; base = $more.base; head = [string]@($start.repos | Where-Object { $_ -and $_.worktree -eq $more.worktree })[0].head }
	})
	$changed = @(foreach ($entry in $entries) {
		$worktree = $entry.worktree
		$status = "$(git -C $worktree status --porcelain 2>$null)".Trim()
		$ref = [string]$entry.base.ref
		$name = $ref -replace '^origin/', ''
		$bases = @(if ($ref -and $ref -ne 'HEAD') { foreach ($candidate in @($ref, $name, "refs/baseline/$name") | Select-Object -Unique) { $sha = "$(git -C $worktree rev-parse --verify --quiet "$candidate^{commit}" 2>$null)".Trim(); if ($sha) { "^$sha" } } })
		$own = if ($entry.head) { [int]"$(git -C $worktree rev-list --first-parent --no-merges --count HEAD "^$($entry.head)" @bases 2>$null)".Trim() } else { 0 }
		if ($status -or $own) { $worktree }
	})
	$retro = if ($phase -in 'done', 'stopped') { 'finished' } elseif (@($State.checkpoints).Count -gt 1 -or @($State.passes).Count -or $changed.Count) { 'partial' }
	$State.important = New-ImportantState $State.kind $true $retro
	$State.phase = 'decisions'
	$State.finishedAt = $null
	$State.endedAt = $null
	$State.summaryAt = $null
	$how = switch ($retro) {
		'finished' { 'Раунд был закончен: Claude записывает решения, которые реализует код, и сразу идёт приёмка.' }
		'partial' { 'Часть кода уже написана: Claude записывает решения всей задачи, затем идут проверка, подтверждение и реализация.' }
		default { 'Кода ещё нет: работа идёт с решений.' }
	}
	Add-WorkJournal $WorkFolder ([int]$State.round) 'ответственная работа' "Работа стала ответственной в фазе $($phase). $how Панели Codex больше нет: каждую проверку делают новый субагент Claude и Codex отдельным заданием."
	$importantSessionText
}

# Makes an important work that continues ordinary again (-Ordinary), such as after a start with -Important by mistake.
# An implementation before its checks continues at the implementation, with Codex: Decisions.md, when the round has
# it, stays for the agents. NextRound: the next round starts, and Start-WorkRound gives its phase. Returns the text for
# the sessions of a design work, which continue; the agents of an implementation start new sessions.
function Disable-ImportantWork {
	param([System.Collections.IDictionary]$State, [string]$WorkFolder, [bool]$NextRound)
	$phase = $State.phase
	$round = [int]$State.round + [int]$NextRound
	$State.important = $null
	if ($State.kind -eq 'design') {
		Add-WorkJournal $WorkFolder $round 'обычная работа' 'Работа больше не ответственная (Impl -Ordinary): исследование проверяет Claude, без субагента Fable.'
		return 'Работа больше не ответственная (Impl -Ordinary): исследование проверяет Claude, без субагента Fable. Что делать сейчас, скажет `ImplStep status`.'
	}
	$order = 'Claude пишет код и ставит точки, Codex проверяет каждую точку, затем идут проходы ревью Codex и субагента Claude.'
	if ($NextRound) {
		Add-WorkJournal $WorkFolder $round 'обычная работа' "Работа больше не ответственная (Impl -Ordinary), с этого раунда: $order"
		return $null
	}
	if ($phase -in 'decisions', 'decisions-check', 'confirm') { $State.phase = 'implement' }
	$decisions = Join-Path $WorkFolder 'Decisions.md'
	$kept = if (Test-Path -LiteralPath $decisions -PathType Leaf) { " Решения ``$decisions`` остаются как справка: их проверки и подтверждения больше нет." }
	Add-WorkJournal $WorkFolder $round 'обычная работа' "Работа больше не ответственная (Impl -Ordinary), с фазы $($phase): $order$kept Сессии агентов новые: прежняя сессия Claude знает правила ответственной работы."
	$null
}

# ---- Prompts ----

function Get-StepCommand {
	param([string]$WorkFolder, [string]$Agent)
	"pwsh -NoProfile -File '$stepScript' <шаг> -Folder '$WorkFolder' -Agent $Agent"
}

# The output of a step of ImplStep.ps1, such as the status of an agent.
function Invoke-Step {
	param([string[]]$Arguments)
	$output = @(& $pwsh -NoProfile -NonInteractive -File $stepScript @Arguments 2>&1 | ForEach-Object { "$_" })
	[pscustomobject]@{ Code = $LASTEXITCODE; Text = ($output -join "`n").Trim() }
}

function Save-WorkState {
	param([string]$WorkFolder, [System.Collections.IDictionary]$State)
	Write-AgentFile (Join-Path $WorkFolder 'impl.json') (ConvertTo-Json -InputObject $State -Depth 10)
}

# ---- Statement ----

# The statement of the task: the file of -Statement, or the text that you write in micro, or in the console without
# micro. Initial is the statement from a task: without Edit, it is the result, and with Edit, the editor starts with it,
# or the console adds your lines after it. The hint line goes away. Returns the text without the spaces around it.
function Read-Statement {
	param([string]$Path, [string]$Initial, [switch]$Edit)
	if ($Statement) {
		$text = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $Statement).ProviderPath)
	} elseif ($Initial -and -not $Edit) {
		$text = $Initial
	} elseif (($editor = Get-TextEditor)) {
		if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { [IO.File]::WriteAllText($Path, "$(if ($Initial) { "$($Initial.TrimEnd())`n" })`n`n$editorHint`n", $utf8) }
		& $editor $Path
		$text = [IO.File]::ReadAllText($Path)
	} else {
		Write-AgentNotice 'micro is not installed (https://micro-editor.github.io). Write the task here, and end it with an empty line.'
		$lines = while ($true) { $line = [Console]::ReadLine(); if ($null -eq $line -or -not $line.Trim()) { break }; $line }
		$text = (@(@($Initial | Where-Object { $_ }) + @($lines)) -join "`n")
	}
	(@(($text -split '\r?\n') | Where-Object { $_.Trim() -ne $editorHint }) -join "`n").Trim()
}

# ---- Tab ----

# The command of the Claude pane: a new named session, or the session that continues, with the hooks of Impl. Model
# selects the model, such as opus in an important work; else the pane gets the default model of Claude.
function Get-ClaudeCommand {
	param([string]$SessionId, [string]$Title, [string]$SettingsFile, [bool]$Continue, [string[]]$AddDirs, [string]$Model)
	# The option of claude takes all words after it until the next option: --settings comes after it, and the prompt
	# after --settings.
	$more = @(foreach ($folder in @($AddDirs | Where-Object { $_ })) { '--add-dir', $folder }) + @(if ($Model) { '--model', $Model })
	if ($Continue) { @('claude', '--resume', $SessionId) + $more + @('--settings', $SettingsFile) } else { @('claude', '--session-id', $SessionId, '-n', $Title) + $more + @('--settings', $SettingsFile) }
}

# Divides the tab in which Impl runs (Split-AgentTab): this pane stays on the top, with the links of the work and a shell
# in it at the end; Codex goes below it on the left, and Claude on the right, both in the worktree. Impl divides its tab
# right after the questions. Codex gets the other worktrees of the work with --add-dir, and a session that continues
# works in the worktree (-C), also a session of an investigation, which started in its folder. Solo gives only the Claude
# pane, for an important implementation. Returns the start files, Left ($null with Solo) and Right.
function Split-WorkTab {
	param([string]$Title, [string]$Worktree, [string[]]$ClaudeCommand, [int]$Rows, [string[]]$AddDirs, [switch]$Solo)
	$more = @(foreach ($folder in @($AddDirs | Where-Object { $_ })) { '--add-dir', $folder })
	if ($Solo) { return Split-AgentTab -Terminal $terminal -Title $Title -Directory $Worktree -ClaudeCommand $ClaudeCommand -Rows $Rows -TabColor $tabColors.Impl -Program 'Impl' -Waiting 'the context of the work' }
	Split-AgentTab -Terminal $terminal -Title $Title -Directory $Worktree -CodexCommand (@('codex') + $codexAgentOptions + $more) -CodexResume (@('resume') + $codexAgentOptions + $more + @('-C', $Worktree)) -ClaudeCommand $ClaudeCommand -Rows $Rows -TabColor $tabColors.Impl -Program 'Impl' -Waiting 'the context of the work'
}

# The rows of the top pane: the work item, the pull request, the branch, and the folder.
function Get-PaneLines {
	param([System.Collections.IDictionary]$State, [string]$WorkFolder)
	$task = @($State.tasks | Where-Object { $_ }) | Select-Object -Last 1
	@(
		if ($State.job) { [ordered]@{ label = 'Work item'; links = @($State.jobLink | Where-Object { $_ }); note = (@($State.job, $State.jobTitle) | Where-Object { $_ }) -join ' '; warn = $false } }
		if ($task) { [ordered]@{ label = 'Task'; links = @($task.url | Where-Object { $_ }); note = "$($task.type) $($task.title)$(if ([int]$State.round -gt 1) { ", round $($State.round)" })"; warn = $false } }
		if ($State.pullRequest) { [ordered]@{ label = 'Pull request'; links = @($State.pullRequest); note = $State.pullRequestTitle; warn = $false } }
		[ordered]@{ label = 'Branch'; links = @(); note = "$($State.branch)  $($State.worktree)"; warn = $false }
		foreach ($more in @($State.moreRepositories | Where-Object { $_ })) { [ordered]@{ label = 'Also'; links = @(); note = "$($more.repository)  $($more.worktree)"; warn = $false } }
		[ordered]@{ label = 'Folder'; links = @(); note = $WorkFolder; warn = $false }
		# An important work shows its mode, and how to leave it: a start with -Important by mistake is then clear at once.
		if ($State.important) { [ordered]@{ label = 'Mode'; links = @(); note = "important: $(if ($State.kind -eq 'design') { 'a Fable subagent checks the research' } else { 'Claude writes alone, a subagent and Codex check' }). Impl -Ordinary makes the work ordinary"; warn = $false } }
	)
}

# The first message of an agent: the whole template, or Prompts\Continue impl.md for a session that continues. Handoff is
# the section of a new session of a work with history (Get-HandoffText), and RoundText tells a session that continues
# about a new round.
function New-AgentPrompt {
	param([System.Collections.IDictionary]$State, [string]$WorkFolder, [string]$Agent, [bool]$Continue, [string]$Handoff, [string]$RoundText, [string]$SpecText)
	$status = Invoke-Step @('status', '-Folder', $WorkFolder, '-Agent', $Agent, '-Preview')
	$start = if ($status.Code -eq 0) { $status.Text } else { "Выполни ``ImplStep status``: $($status.Text)" }
	$values = @{
		NAME = $State.name
		FOLDER = $WorkFolder
		START = $start
		TASK_FILE = Join-Path $WorkFolder 'Task.md'
		WI = $State.job
		WI_CONTEXT = $State.contextNote
		PR = $State.pullRequest
		PR_COPY = $State.copyNote
		WORKTREE = $State.worktree
		BRANCH = $State.branch
		BASE = "$($State.base.ref) ($($State.base.commit.Substring(0, [Math]::Min(10, $State.base.commit.Length))))"
		STEP = Get-StepCommand $WorkFolder $Agent
		MORE_WORKTREES = $(if (@($State.moreRepositories | Where-Object { $_ }).Count) { "Ещё рабочие копии этой работы, ветка та же: $(@($State.moreRepositories | Where-Object { $_ } | ForEach-Object { '`' + $_.worktree + '` (' + $_.repository + ')' }) -join ', '). Меняй их, когда задача требует: каждая точка снимает все копии, а ревью смотрит их все." })
		HANDOFF = $Handoff
		ROUND = $RoundText
		SPEC = $SpecText
	}
	$name = if ($Continue) { 'Continue impl.md' } elseif ($State.kind -eq 'design') { "Design $Agent.md" } elseif ($State.important) { 'Important Claude.md' } else { "Impl $Agent.md" }
	Format-AgentTemplate ([IO.File]::ReadAllText((Join-Path $PSScriptRoot "Prompts\$name"))) $values
}

# ---- Main ----

$terminal = Get-TerminalProgram -OwnTab
if (-not $terminal) { throw 'Impl divides the tab in which it runs: run it in Windows Terminal or Rex.' }
foreach ($program in 'claude', 'codex') {
	if (-not (Get-Command $program -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)) { throw "$program is not on PATH: Impl needs Claude and Codex." }
}
foreach ($template in 'Impl Claude.md', 'Impl Codex.md', 'Impl review.md', 'Design Claude.md', 'Design Codex.md', 'Design review.md', 'Design research check.md', 'Important Claude.md', 'Important decisions.md', 'Important check.md', 'Important acceptance.md', 'Continue impl.md') {
	if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot "Prompts\$template") -PathType Leaf)) { throw "The prompt file $(Join-Path $PSScriptRoot "Prompts\$template") does not exist." }
}
if ($Folder -and ($Task -or $WorkItem -or $PullRequest -or $Name)) { throw 'Give the folder of a work to continue it, or the values of a new work, not both.' }
if ($Folder -and ($Plan -or $PlanFirst -or $Statement) -and -not $NewRound) { throw 'With the folder of a work, -Plan, -PlanFirst, and -Statement need -NewRound: they are for a new round.' }
if ($Plan -and $PlanFirst) { throw 'Give -Plan or -PlanFirst, not both: with -Plan, the agents do not plan.' }
if ($Task -and ($WorkItem -or $PullRequest)) { throw 'With -Task, Impl finds the job and the pull request itself: do not give -WorkItem or -PullRequest.' }
if ($NewRound -and -not ($Folder -or $Task)) { throw '-NewRound needs the folder of a work or -Task.' }
if ($Fresh -and $Resume) { throw 'Give -Fresh or -Resume, not both.' }
if ($Important -and $Ordinary) { throw 'Give -Important or -Ordinary, not both.' }
$taskId = if ($Task) { ConvertTo-PaveTaskKey $Task }
if ($Task -and -not $taskId) { throw "'$Task' is not the key or the ediProd link of a task." }
# The settings come first: a problem there stops Impl before the questions.
$tabColors = Read-TabColorSettings ($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ConfigFile))
if ($Plan -and -not (Test-Path -LiteralPath $Plan -PathType Leaf)) { throw "The plan $Plan does not exist." }
if ($Statement -and -not (Test-Path -LiteralPath $Statement -PathType Leaf)) { throw "The statement $Statement does not exist." }

$session = $null
$workFolder = $null
# The start files of the agent panes after the division of the tab, and whether the panes got their prompts.
$panes = $null
$panesStarted = $false
# The main part ended without an error: the top pane keeps the lock file of the task.
$mainDone = $false
# The task of -Task (Read-WorkTask), the earlier work that a new work continues, and the background commands.
$taskInfo = $null
# The investigation of the workflow of the task, and the sessions of it that a new work continues.
$investigation = $null
$takeover = $null
$predecessor = $null
$contextRun = $null
$copyRun = $null
$job = $null
$link = $null
$worktree = $null
$branch = $null
# The worktrees of the other repositories of a new work (Add-WorkBranch).
$moreMade = @()
$cloneRepository = $null
# The kind of a new work: a design work for a design task (DDB, DES, CNK) or with -Kind Design, else an implementation.
# A CNK task starts with the phase of the chunks.
$workKind = if ($Kind -eq 'Design') { 'design' } else { 'impl' }
$startPhase = $null
try {
	if ($Folder) {
		$workFolder = Resolve-WorkFolder $Folder
	} elseif ($taskId) {
		# ---- A work of a task: the task ----
		Write-Host 'Reading the task from ediProd...' -ForegroundColor DarkGray
		for ($attempt = 0; -not $taskInfo; $attempt++) {
			if (-not $session) { $session = Open-PaveTaskSession -Command 'Impl' -NoLogin:$NoLogin }
			try {
				$taskInfo = Read-WorkTask $session $taskId
			} catch [System.UnauthorizedAccessException] {
				# Only an ended session reads again: the reads have no effect in ediProd. A denied file access is an error.
				if ($_.Exception.Message -ne $paveSessionEnded -or $attempt -ge 1) { throw }
				Close-GlowSession $session
				$session = $null
			}
		}
		# TakeTask and GetContext open sessions of their own.
		Close-GlowSession $session
		$session = $null
		# Two tabs of Impl for the same task would work in the same work beside each other. Each Impl of a task keeps the lock
		# file of the task in the temp folder open until it ends. -Continue does not ask, so it stops while another Impl has
		# the lock. A lock file that a clean-up removes at the same time gives access denied: it also counts as taken.
		$lockPath = Join-Path ([IO.Path]::GetTempPath()) "impl-task-$(([string]$taskInfo.Key).ToLowerInvariant()).lock"
		$script:taskLock = try { [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None) } catch [IO.IOException], [UnauthorizedAccessException] { $null }
		# An open does not change the time of the file: the clean-up after 30 days counts from the last run.
		if ($script:taskLock) { try { [IO.File]::SetLastWriteTimeUtc($lockPath, [datetime]::UtcNow) } catch { } }
		if (-not $script:taskLock -and $Continue) { throw 'Another tab runs Impl for this task: continue there, or close that tab and start again.' }
		$job = $taskInfo.Job
		if ($Kind -eq 'Auto' -and $taskInfo.Type -in $workDesignTaskTypes) { $workKind = 'design' }
		if ($workKind -eq 'design' -and $taskInfo.Type -eq 'CNK') { $startPhase = 'chunk' }
		Write-Host "Task:     $($taskInfo.Type) $($taskInfo.Title)$(if ($workKind -eq 'design') { ' (a design work)' })"
		Write-Host "Workflow: $($taskInfo.Workflow.Title)"
		Write-Host "Job:      $($job.Number) $($job.Title)"
		$contextRun = Start-AgentBackground 'GetContext.ps1' @($job.Number, '-NoLogin')
		$jobFolder = Get-JobFolder $job.Number $job.Title
		# The investigation of the workflow (Investigate): a new work gets its files, and continues in its sessions.
		$investigation = Find-WorkInvestigation $jobFolder $taskInfo.Workflow.Key
		if ($investigation) { Write-Host "Investigation: $($investigation.State.name) (round $($investigation.State.round), $($investigation.State.phase))" -ForegroundColor DarkGray }

		# ---- The work: the records, the marks, the pull requests, and the branches ----
		Write-Host 'Looking for the work of the task...' -ForegroundColor DarkGray
		$records = @(Get-WorkRecords $jobFolder)
		$clones = @(Get-WorkClones)
		$branches = @(Get-CloneBranches $clones)
		# The loop variable is not $pullRequest: the script scope has the parameter [string]$PullRequest, whose type would
		# make each object a text.
		$pullRequests = @(foreach ($notesLink in @($taskInfo.PullRequests)) {
			$info = try { Get-GitHubPullRequestInfo $notesLink } catch { Write-AgentNotice "Impl could not read $($notesLink.Url): $($_.Exception.Message)"; $null }
			$notesLink | Add-Member -NotePropertyName Info -NotePropertyValue $info -Force -PassThru
		})
		$candidates = @(Find-WorkCandidates $taskInfo $branches $records $pullRequests $clones -Kind $workKind)
		# The dispatcher: only when no one work has the workflow of the task.
		$dispatch = $null
		if (-not $NoDispatcher -and -not (Get-ExactCandidate $candidates $workKind)) {
			Write-Host 'Codex chooses the work: about a minute (-NoDispatcher skips it)...' -ForegroundColor DarkGray
			$dispatch = try { Invoke-WorkDispatcher $taskInfo $candidates $clones $workKind $jobFolder } catch { Write-AgentNotice "The dispatcher did not run: $($_.Exception.Message)"; $null }
			if ($dispatch) { Write-Host "Codex: $($dispatch.Summary)" -ForegroundColor Cyan } else { Write-AgentNotice 'The dispatcher gave no answer: Impl proposes the work by its rules.' }
		}
		$choice = Select-WorkCandidate $candidates $taskInfo $dispatch $workKind
		# A new work continues in the sessions of the investigation: they must be free before the branch is made.
		if ($investigation -and $choice.Kind -ne 'Record') {
			# -Fresh: new sessions, which get the files of the investigation.
			$takeover = if ($Fresh) { [pscustomobject]@{ Claude = $null; Codex = $null; Reason = 'you gave -Fresh' } } else { Get-InvestigationTakeover $investigation }
			if ($takeover.Reason) { Write-AgentNotice "The agents start new sessions and get the files of the investigation: $($takeover.Reason)." }
			$open = @(Get-OpenAgentSessions @($takeover.Claude, $takeover.Codex))
			if ($open.Count) { throw "Other panes run the sessions of the investigation $($investigation.Folder) ($($open -join ', ')): close them, and start Impl again. The work continues in these sessions." }
		}
		switch ($choice.Kind) {
			'Record' { $workFolder = $choice.Folder }
			'Worktree' {
				$worktree = $choice.Candidate.Worktree
				$branch = $choice.Candidate.Branch
				if ($choice.Candidate.PullRequest -and $choice.Candidate.PullRequest.Info.Branch -ceq $branch) { $link = $choice.Candidate.PullRequest }
			}
			'Folder' {
				if (Test-Path -LiteralPath (Join-Path $choice.Folder 'impl.json') -PathType Leaf) {
					$workFolder = $choice.Folder
				} else {
					Push-Location -LiteralPath $choice.Folder
					try { $worktree = Get-RepoRoot } finally { Pop-Location }
					# A folder of a job: its works.
					if (-not $worktree) { $workFolder = Resolve-WorkFolder $choice.Folder }
				}
			}
			'New' {
				$predecessor = Select-Predecessor $records
				$reasons = @{}
				# The repositories of the dispatcher by owner/name: a repository of another owner can have the name of a clone.
				# Those without a clone are in the list too.
				$proposals = @($dispatch.Repositories | Where-Object { $_ -and $_.Clone })
				foreach ($proposal in $proposals) { if (-not $reasons.ContainsKey($proposal.Clone.Repository)) { $reasons[$proposal.Clone.Repository] = $proposal.Reason } }
				$extra = @($proposals | Where-Object { -not @($clones).Contains($_.Clone) } | ForEach-Object Clone)
				$chosen = @(Select-WorkClone $clones (@(@($proposals | ForEach-Object { $_.Clone.Repository }) + @(Get-PreferredClones $candidates $workKind $clones))) $reasons $extra)
				if ($workKind -eq 'design' -and $chosen.Count -gt 1) {
					Write-AgentNotice "A design work has one repository: Impl uses $($chosen[0].Name)."
					$chosen = @($chosen[0])
				}
				$chosen = @(foreach ($item in $chosen) { if ($item.Remote) { Install-WorkClone $item } else { $item } })
				$made = New-WorkBranch $chosen[0] (New-WorkBranchName $taskInfo $workKind)
				$worktree = $made.Worktree
				$branch = $made.Branch
				# A clone with an origin that is not on GitHub has no repository name from the remote.
				$cloneRepository = $chosen[0].Repository
				# The other repositories get the branch with the same name.
				$moreMade = @(foreach ($clone in @($chosen | Select-Object -Skip 1)) { Add-WorkBranch $clone $branch })
			}
		}
		Invoke-AgentTakeTask $taskId 'Impl'

		if (-not $workFolder) {
			# ---- A new work in the worktree ----
			$worktree = $worktree.TrimEnd('\', '/')
			if (-not $branch) { $branch = "$(git -C $worktree rev-parse --abbrev-ref HEAD 2>$null)".Trim() }
			$remote = "$(git -C $worktree remote get-url origin 2>$null)".Trim()
			$repository = if ($remote -match 'github(?:\.com|-work|-personal)[:/]([^/]+)/([^/]+?)(?:\.git)?/?$') { "$($Matches[1])/$($Matches[2])" } elseif ($cloneRepository) { $cloneRepository }
			Write-Host "Repository: $(if ($repository) { $repository } elseif ($remote) { $remote } else { '(no origin)' })"
			Write-Host "Branch:     $branch"
			Write-Host "Folder:     $worktree"
			if (-not $link) {
				$url = Get-BranchPullRequest $worktree
				$link = if ($url) { Resolve-PullRequest $url }
			}
			if ($link) { Write-Host "Pull request: $($link.Url)$(if ($link.Info.Title) { " $($link.Info.Title)" })" -ForegroundColor DarkGray }
			$taskName = if ($Name) { $Name.Trim() } elseif ($workKind -eq 'design') { "DBD $(Get-WorkTitle $taskInfo)" } else { Get-WorkTitle $taskInfo }
			if (-not (ConvertTo-AgentWorkName $taskName)) { $taskName = "$($taskInfo.Type) $($taskInfo.Title)" }
			$root = Join-Path $jobFolder 'Impl'
			$baseName = ConvertTo-AgentWorkName $taskName
			$candidate = Join-Path $root $baseName
			for ($copy = 2; Test-Path -LiteralPath $candidate; $copy++) {
				if (-not (Test-Path -LiteralPath (Join-Path $candidate 'impl.json'))) { break }
				$candidate = Join-Path $root "$($baseName)_$copy"
			}
		}
		if ($link) { $copyRun = Start-AgentBackground 'GetPR.ps1' @($link.Url, '-Job', $job.Number) }
	} else {
		# ---- A new work: the branch ----
		$worktree = Get-RepoRoot
		if (-not $worktree) { throw 'Run Impl in the worktree of the branch of the work: the current folder is not in a git repository.' }
		$worktree = $worktree.TrimEnd('\', '/')
		$branch = "$(git -C $worktree rev-parse --abbrev-ref HEAD 2>$null)".Trim()
		$remote = "$(git -C $worktree remote get-url origin 2>$null)".Trim()
		$repository = if ($remote -match 'github(?:\.com|-work|-personal)[:/]([^/]+)/([^/]+?)(?:\.git)?/?$') { "$($Matches[1])/$($Matches[2])" }
		Write-Host "Repository: $(if ($repository) { $repository } elseif ($remote) { $remote } else { '(no origin)' })"
		Write-Host "Branch:     $(if ($branch -eq 'HEAD') { '(detached HEAD)' } else { $branch })"
		Write-Host "Folder:     $worktree"
		if ($branch -in @('main', 'master')) { Write-AgentNotice "This is the $branch branch." }
		if (-not (Read-AgentYesNo 'Work in this branch?')) { throw 'Impl stopped: start it in the worktree of the branch of the work.' }

		# A work of this worktree: the work of the branch, which continues.
		$existing = @(Find-WorktreeWorks $worktree $branch)
		if ($existing.Count -and -not ($WorkItem -or $PullRequest -or $Name -or $Plan -or $Statement)) {
			$state = $existing[0].State
			if (Read-WorkContinue "The work ""$(Split-Path $existing[0].Folder -Leaf)"" (round $(if ($state.round) { $state.round } else { 1 }), $($state.phase)) is in this worktree. Continue it?") { $workFolder = $existing[0].Folder }
		}
	}

	if (-not $workFolder -and -not $taskInfo) {
		# ---- A new work: the work item, the pull request, and the name ----
		$proposedJob = Find-JobNumber @($branch) -IgnoreCase
		$job = if ($WorkItem -eq '-') { $null } elseif ($WorkItem) { Resolve-WorkItem $WorkItem } else { Read-WorkItemAnswer $proposedJob }
		Write-Host $(if ($job) { "Work item: $(@($job.Number, $job.Title | Where-Object { $_ }) -join ' ')" } else { 'No work item.' }) -ForegroundColor DarkGray
		$contextRun = if ($job.Number -match '^(?:WI|CS|PRJ)\d') { Start-AgentBackground 'GetContext.ps1' @($job.Number, '-NoLogin') }

		$link = if ($PullRequest) { Resolve-PullRequest $PullRequest } else { Read-PullRequestAnswer (Get-BranchPullRequest) }
		if ($link) {
			Write-Host "Pull request: $($link.Url)$(if ($link.Info.Title) { " $($link.Info.Title)" })" -ForegroundColor DarkGray
			if ($link.Info.Branch -and $branch -ne 'HEAD' -and $link.Info.Branch -ne $branch) { Write-AgentNotice "The branch of the pull request is $($link.Info.Branch), not $branch." }
		} else {
			Write-Host 'No pull request.' -ForegroundColor DarkGray
		}
		$copyRun = if ($link) { Start-AgentBackground 'GetPR.ps1' @(@($link.Url) + @(if ($job.Number -match '^(?:WI|CS|PRJ)\d{5,}$') { '-Job', $job.Number })) }

		$proposedName = if ($job.Title) {
			$job.Title
		} elseif ($link.Info.Title) {
			$withoutJob = if ($job) { Get-JobTitle $job.Number $link.Info.Title }
			if ($withoutJob) { ($withoutJob -replace '^[\s\-:_–—\]]+', '').Trim() } else { $link.Info.Title }
		} elseif ($branch -ne 'HEAD') {
			($branch -split '/')[-1]
		}
		$taskName = $Name
		while (-not (ConvertTo-AgentWorkName $taskName)) {
			$answer = Read-AgentAnswer "Task name$(if ($proposedName) { " [$proposedName]" })"
			$taskName = if ($answer) { $answer } else { $proposedName }
			if (-not (ConvertTo-AgentWorkName $taskName)) {
				if (Test-AgentNoMoreAnswers $answer) { throw 'Give the name of the task: -Name, or an answer to the question.' }
				Write-AgentNotice 'Give a name with letters or digits.'
			}
		}
		$taskName = $taskName.Trim()

		# ---- The folder of the work ----
		$jobFolder = if ($job) { Get-JobFolder $job.Number $job.Title }
		$root = if ($jobFolder) { Join-Path $jobFolder 'Impl' } else { Join-Path (Get-WorkDataFolder) 'Tasks' }
		$baseName = ConvertTo-AgentWorkName $taskName
		# A work with the name in this worktree can continue; a work of another worktree, such as of another repository
		# of the job, keeps its folder: the new work gets the next free name.
		$candidate = Join-Path $root $baseName
		for ($copy = 2; Test-Path -LiteralPath $candidate; $copy++) {
			# A folder without impl.json is a new work that stopped before its agents: it starts again, with its statement.
			if (-not (Test-Path -LiteralPath (Join-Path $candidate 'impl.json'))) { break }
			$earlier = try { [IO.File]::ReadAllText((Join-Path $candidate 'impl.json')) | ConvertFrom-Json } catch { $null }
			if ($earlier.worktree -and $earlier.worktree.TrimEnd('\', '/') -eq $worktree -and (Read-WorkContinue "A work with this name exists in this worktree: $candidate ($($earlier.phase)). Continue it?")) {
				$workFolder = $candidate
				break
			}
			$candidate = Join-Path $root "$($baseName)_$copy"
		}
	}

	$handoff = $null
	$roundText = $null
	$specText = $null
	if (-not $workFolder) {
		# ---- A new work: the statement and the plan ----
		$workFolder = $candidate
		$null = New-Item -ItemType Directory -Force $workFolder
		$title = (@($job.Number, $taskName) | Where-Object { $_ }) -join " $dash "
		$taskFile = Join-Path $workFolder 'Task.md'
		$text = if ($taskInfo) { Read-Statement $taskFile (New-TaskStatement $taskInfo $predecessor $workKind) -Edit:(-not $Statement -and (Read-AgentYesNo 'Add to the statement from the task in the editor?' $false)) } else { Read-Statement $taskFile }
		if (-not $text) {
			Remove-Item -LiteralPath $taskFile -ErrorAction SilentlyContinue
			if (-not @(Get-ChildItem -LiteralPath $workFolder -Force).Count) { Remove-Item -LiteralPath $workFolder }
			throw 'Impl stopped: the statement of the task is empty.'
		}
		# The agents plan only with -PlanFirst: Impl does not ask. A design work has no plans: its research takes their
		# place. In an important implementation, the decisions take it.
		$planning = if ($startPhase) {
			'none'
		} elseif ($Plan) {
			Copy-Item -LiteralPath $Plan -Destination (Join-Path $workFolder 'Plan.md')
			'given'
		} elseif ($workKind -eq 'design' -or $Important) {
			if ($PlanFirst) { Write-AgentNotice "Impl ignores -PlanFirst: $(if ($workKind -eq 'design') { 'the research of a design work takes' } else { 'the decisions of an important work take' }) the place of the plans." }
			'none'
		} elseif ($PlanFirst) {
			'agents'
		} else {
			'none'
		}

		# -AddRepository: more repositories of the new work, with the branch of the work.
		if ($AddRepository) {
			if ($workKind -eq 'design') { throw 'A design work has one repository: start it without -AddRepository.' }
			$known = @(@($worktree) + @($moreMade | ForEach-Object { $_.Worktree }))
			foreach ($clone in @(Get-AddRepositoryClones $AddRepository)) {
				$made = Add-WorkBranch $clone $branch
				if ($made.Worktree -in $known) { continue }
				$known += $made.Worktree
				$moreMade += $made
			}
		}

		# ---- The panes: right after the questions ----
		# After an investigation, the work continues in its sessions: Claude with --resume.
		$takeClaude = [bool]($takeover -and $takeover.Claude)
		$claudeId = if ($takeClaude) { $takeover.Claude } else { [guid]::NewGuid().ToString() }
		$settingsFile = Write-ClaudeHookSettings $workFolder $hookScript -Guard:([bool]$investigation)
		$draft = [ordered]@{ kind = $workKind; important = [bool]$Important; job = $job.Number; jobTitle = $job.Title; jobLink = $job.Link; pullRequest = $link.Url; pullRequestTitle = $link.Info.Title; branch = $branch; worktree = $worktree; round = 1; tasks = @(if ($taskInfo) { [ordered]@{ type = $taskInfo.Type; title = $taskInfo.Title; url = $taskInfo.Url } }); moreRepositories = @($moreMade | ForEach-Object { [ordered]@{ repository = $_.Repository; worktree = $_.Worktree } }) }
		$lines = Get-PaneLines $draft $workFolder
		$addDirs = @($moreMade | ForEach-Object { $_.Worktree })
		# An important implementation has no Codex pane: Claude writes alone, with the model of $importantModel, and starts
		# the checks of Codex itself (Common\ImplCheck.ps1).
		$solo = $Important -and $workKind -ne 'design'
		$panes = Split-WorkTab $title $worktree (Get-ClaudeCommand $claudeId $title $settingsFile $takeClaude $addDirs $(if ($solo) { $importantModel })) ($lines.Count + 3) $addDirs -Solo:$solo

		# ---- The context, and the specifications of the job for an implementation ----
		$context = Get-WorkContext $job $link $contextRun $copyRun
		$specs = @()
		if ($workKind -eq 'impl' -and $jobFolder) {
			$login = try { Get-GitHubLogin } catch { $null }
			# The pull request and the branch of the work itself are no specification of it.
			$specs = @((Find-JobSpecifications $jobFolder $login @($link.Url) $branch).Specs)
		}
		$linksSection = if ($workKind -eq 'impl' -and $taskInfo) { Show-MissingChunkLinks @(Get-MissingChunkLinks $jobFolder $taskInfo.Workflow.Key $context.ContextFolder) }
		$text = (@($text, (Get-SpecSectionText $specs $workFolder), (Get-InvestigationSectionText $investigation), $linksSection, $context.Section) | Where-Object { $_ }) -join "`n`n"

		# ---- The state ----
		$base = Get-WorkBase $worktree $link.Info.BaseBranch
		$moreRepositories = @($moreMade | ForEach-Object { New-MoreRepository $_ })
		# The Codex session comes last, after the waits: a work that stops before it leaves no session. After an
		# investigation, it is the session of the investigation, which the pane resumes in the worktree.
		if ($solo) {
			$codexSession = [pscustomobject]@{ id = $null; forked = $false; error = $null }
		} elseif ($takeover -and $takeover.Codex) {
			$codexSession = [pscustomobject]@{ id = $takeover.Codex; forked = $false; error = $null }
		} else {
			$codexSession = New-AgentCodexSession $worktree $title
		}
		if ($codexSession.error) { Write-AgentNotice "Impl: $($codexSession.error)" }
		$createdAt = Get-AgentNow
		$state = [ordered]@{
			schemaVersion = 2
			kind = $workKind
			createdAt = $createdAt
			name = $taskName
			title = $title
			job = $job.Number
			jobTitle = $job.Title
			jobLink = $job.Link
			pullRequest = $link.Url
			pullRequestTitle = $link.Info.Title
			repository = $repository
			worktree = $worktree
			branch = $branch
			base = $base
			moreRepositories = $moreRepositories
			contextNote = $context.ContextNote
			copyNote = $context.CopyNote
			planning = $planning
			phase = $(if ($startPhase) { $startPhase } elseif ($workKind -eq 'design') { 'research' } elseif ($Important) { 'decisions' } elseif ($planning -eq 'agents') { 'plan' } else { 'implement' })
			# The phases of a design work (ImplStep.ps1): research, research-check, questions, write, review, publish, chunk.
			design = $(if ($workKind -eq 'design') { [ordered]@{ flow = $designFlow } })
			# An important work: decisions, decisions-check, confirm, implement, review, acceptance, rework (ImplStep.ps1).
			important = $(if ($Important) { New-ImportantState $workKind $true })
			passFlow = $passFlow
			round = 1
			roundStartedAt = $createdAt
			rounds = @()
			workflows = @()
			tasks = @()
			predecessor = $predecessor.Folder
			# The investigation of the workflow, the clones that it read (the hook refuses their changes), and whether the
			# work continues its sessions.
			investigation = $(if ($investigation) { [ordered]@{ folder = $investigation.Folder; clones = @($investigation.State.repositories | Where-Object { $_ -and $_.path } | ForEach-Object { [string]$_.path }); sessions = [bool]($takeover -and ($takeover.Claude -or $takeover.Codex)) } })
			sessions = [ordered]@{ Claude = $claudeId; Codex = $codexSession.id }
			plan = [ordered]@{ submitted = [ordered]@{}; revisions = @(); answers = @() }
			checkpoints = @()
			reviewed = 0
			published = @()
			delivered = @()
			passes = @()
			cleanInRow = 0
			finishedAt = $null
			endedAt = $null
			summaryAt = $null
		}
		Add-WorkTask $state $taskInfo
		Save-WorkState $workFolder $state
		if ($specs.Count) { Save-SpecTracking $workFolder $specs }
		# The statement gets its context section with the state: a work that stopped before starts again from the text
		# without it.
		Write-AgentFile $taskFile "$text`n"
		$begin = Invoke-Step @('begin', '-Folder', $workFolder)
		if ($begin.Code) { Write-AgentNotice "Impl could not save the snapshot of the start: $($begin.Text)" }
		$state = [IO.File]::ReadAllText((Join-Path $workFolder 'impl.json')) | ConvertFrom-Json -AsHashtable -DateKind String
		Add-WorkJournal $workFolder 1 'начало работы' (@(
			if ($taskInfo) { "Задача $($taskInfo.Type) «$($taskInfo.Title)» ($($taskInfo.Url)), workflow «$($taskInfo.Workflow.Title)»." }
			"Ветка ``$branch``, рабочая копия ``$worktree``."
			if ($predecessor) { "Продолжает работу ``$($predecessor.Folder)``." }
		) -join "`n")
		Set-WorkBranchMark $worktree $branch $job.Number $taskInfo.Workflow.Key
		foreach ($made in $moreMade) { Set-WorkBranchMark $made.Worktree $made.Branch $job.Number $taskInfo.Workflow.Key }
		if ($state.investigation.sessions) {
			Set-InvestigationHandedTo $investigation $workFolder
			$handoff = Get-InvestigationHandoffText $investigation @(@($worktree) + @($moreMade | ForEach-Object { $_.Worktree }))
			Add-WorkJournal $workFolder 1 'сессии расследования' "Работа продолжает сессии расследования ``$($investigation.Folder)``$(if (-not $takeover.Claude) { ' (Claude — в новой сессии)' })$(if (-not $takeover.Codex) { ' (Codex — в новой сессии)' })."
		}
		if ($Important) { Add-WorkJournal $workFolder 1 'ответственная работа' $(if ($solo) { 'Решения до кода, их проверка, подтверждение, реализация, проходы ревью и приёмка. Код пишет Claude; каждую проверку делают новый субагент Claude и Codex отдельным заданием.' } else { 'Исследование проверяет субагент Fable.' }) }
		# The first messages are the whole templates, also in the sessions of the investigation.
		$claudeContinues = $false
		$codexContinues = $false
	} else {
		# ---- A work that continues ----
		$state = [IO.File]::ReadAllText((Join-Path $workFolder 'impl.json')) | ConvertFrom-Json -AsHashtable -DateKind String
		Update-WorkStateSchema $state
		$workKind = $state.kind
		$startPhase = if ($workKind -eq 'design' -and $taskInfo.Type -eq 'CNK') { 'chunk' }
		# -Important makes a work important; an important implementation has no Codex pane. -Ordinary makes an important
		# work ordinary again.
		$becomeImportant = $Important -and -not $state.important
		$becomeOrdinary = $Ordinary -and [bool]$state.important
		$solo = $workKind -ne 'design' -and (($state.important -and -not $becomeOrdinary) -or $Important)
		if (-not (Test-Path -LiteralPath $state.worktree -PathType Container)) { throw "The worktree of the work, $($state.worktree), does not exist." }
		# Each checkpoint saves a snapshot of each worktree: without one of them, no step can save a checkpoint.
		foreach ($more in @($state.moreRepositories | Where-Object { $_ })) {
			if (-not (Test-Path -LiteralPath $more.worktree -PathType Container)) { throw "The worktree of $($more.repository) in the work, $($more.worktree), does not exist: make it again with the branch $($more.branch) (branches), or remove its entry from moreRepositories in $(Join-Path $workFolder 'impl.json')." }
		}
		$addClones = @()
		if ($AddRepository) {
			if ($workKind -eq 'design') { throw 'A design work has one repository: -AddRepository is for an implementation.' }
			$addClones = @(Get-AddRepositoryClones $AddRepository)
		}
		$open = @(Get-OpenAgentSessions @($state.sessions.Claude, $state.sessions.Codex))
		if ($open.Count) { throw "Other panes run the sessions of this work ($($open -join ', ')): close them, or continue the work there." }
		Write-Host "Work: $($state.title) (round $($state.round), $($state.phase)$(if ($state.important) { ', important' })) in $($state.worktree)" -ForegroundColor DarkGray
		if (-not $job -and $state.job) { $job = [pscustomobject]@{ Number = $state.job; Title = $state.jobTitle; Link = $state.jobLink } }

		# ---- The round: a new task starts the next round when this one is finished ----
		$startRound = [bool]$NewRound
		if (-not $startRound -and $taskInfo -and $taskInfo.Key -notin @($state.tasks | Where-Object { $_ } | ForEach-Object { $_.key })) {
			$startRound = if ($state.phase -in 'done', 'stopped') { $true } elseif ($Continue) {
				Write-Host "Round $($state.round) is not finished ($($state.phase)): the task $($taskInfo.Type) $($taskInfo.Title) joins it (-Continue). -NewRound starts round $([int]$state.round + 1)." -ForegroundColor Cyan
				$false
			} else {
				Read-AgentYesNo "Round $($state.round) is not finished ($($state.phase)). Start round $([int]$state.round + 1) for the task $($taskInfo.Type) $($taskInfo.Title)? With no, the task joins round $($state.round)." $false
			}
		}
		# The checks of an important round have no place in an ordinary round: the files and the numbers of its passes stay.
		if ($becomeOrdinary -and $workKind -ne 'design' -and -not $startRound -and $state.phase -in 'review', 'acceptance', 'rework') { throw "Round $($state.round) is in the checks of an important work ($($state.phase)): finish the round first, or give -NewRound with -Ordinary." }
		if ($becomeOrdinary) { Write-Host "The work becomes ordinary (-Ordinary)$(if ($workKind -ne 'design') { ': Codex gets its pane' })." -ForegroundColor Cyan }
		if (-not $startRound -and ($Plan -or $Statement)) { Write-AgentNotice 'Impl ignores -Plan and -Statement: the round continues.' }
		if (-not $startRound -and $PlanFirst) { Write-AgentNotice 'Impl ignores -PlanFirst: the round continues, and the agents plan only at the start of a round.' }
		$roundStatement = $null
		$roundPlanning = $null
		if ($startRound) {
			Write-Host "Round $([int]$state.round + 1) of the work." -ForegroundColor Cyan
			# The draft of the statement: Task.md is the statement of the round that ends.
			$draftFile = Join-Path $workFolder 'Task.next.md'
			Remove-Item -LiteralPath $draftFile -ErrorAction SilentlyContinue
			$roundStatement = if ($taskInfo) { Read-Statement $draftFile (New-TaskStatement $taskInfo $null $state.kind) -Edit:(-not $Statement -and (Read-AgentYesNo 'Add to the statement from the task in the editor?' $false)) } else { Read-Statement $draftFile }
			Remove-Item -LiteralPath $draftFile -ErrorAction SilentlyContinue
			if (-not $roundStatement) { throw 'Impl stopped: the statement of the round is empty.' }
			# The agents plan only with -PlanFirst, as in a new work.
			$roundPlanning = if ($startPhase) { 'none' } elseif ($Plan) { 'given' } elseif ($workKind -eq 'design' -or $solo) { 'none' } elseif ($PlanFirst) { 'agents' } else { 'none' }
			if ($PlanFirst -and -not $startPhase -and ($workKind -eq 'design' -or $solo)) { Write-AgentNotice "Impl ignores -PlanFirst: $(if ($workKind -eq 'design') { 'the research of a design work takes' } else { 'the decisions of an important work take' }) the place of the plans." }
			# An important implementation writes the decisions before the code in a round that adds behavior, such as
			# not in a round of fixes after a review. The first important round always has them.
			$roundDecisions = $solo -and -not $startPhase -and ($becomeImportant -or (Read-AgentYesNo "Does round $([int]$state.round + 1) add behavior? Claude then writes the decisions before the code, and a subagent checks them." $true))
		}
		# -AddRepository: the branch of the work in more clones. The state is saved after each one, so that a stop keeps
		# the repositories that it added.
		$repoText = $null
		$added = [System.Collections.Generic.List[object]]::new()
		foreach ($clone in $addClones) {
			$known = @(@($state.worktree) + @($state.moreRepositories | Where-Object { $_ } | ForEach-Object { $_.worktree }))
			$made = Add-WorkBranch $clone $state.branch
			if ($made.Worktree -in $known) { Write-AgentNotice "The work has $($made.Worktree) already."; continue }
			$state.moreRepositories = @(@($state.moreRepositories | Where-Object { $_ }) + @(New-MoreRepository $made))
			Save-WorkState $workFolder $state
			Set-WorkMarks $made.Worktree $made.Branch $state.job @($state.workflows | Where-Object { $_ } | ForEach-Object { $_.key })
			$added.Add($made)
		}
		if ($added.Count) {
			$repoText = "К работе добавлены репозитории: $(@($added | ForEach-Object { '`' + $_.Worktree + '` (' + $_.Repository + ')' }) -join ', '), ветка та же. Меняй их, когда задача требует: каждая точка снимает все копии, а ревью смотрит их все."
			Add-WorkJournal $workFolder ([int]$state.round) 'репозитории' $repoText
		}
		# The pull request of the branch: a work without one can have it now.
		if (-not $state.pullRequest -and $taskInfo) {
			$url = Get-BranchPullRequest $state.worktree
			if ($url) { $link = Resolve-PullRequest $url }
		} elseif ($state.pullRequest) {
			$link = ConvertTo-GitHubPullRequest $state.pullRequest
		}
		# A new round gets a new context of the job and a new copy of the pull request, with the threads of the review.
		if ($startRound -and -not $contextRun -and $job.Number -match '^(?:WI|CS|PRJ)\d') { $contextRun = Start-AgentBackground 'GetContext.ps1' @($job.Number, '-NoLogin') }
		if ($startRound -and $link) { $copyRun = Start-AgentBackground 'GetPR.ps1' @(@($link.Url) + @(if ($state.job) { '-Job', $state.job })) }

		# ---- The sessions: old sessions do not continue ----
		# The Claude session of an important implementation has its rules: an ordinary work starts with new sessions.
		$newRules = $becomeOrdinary -and $workKind -ne 'design'
		$stale = if ($newRules) { 'the work is ordinary now, and its Claude session has the rules of an important work' } elseif ($Resume) { $null } elseif ($Fresh) { 'you gave -Fresh' } else { Get-StaleSessionReason $state $workFolder }
		if ($stale) { Write-AgentNotice "The agents start new sessions: $stale. They read the files of the work$(if (-not $newRules) { ' (-Resume keeps the sessions)' })." }
		$claudeContinues = -not $stale -and (Test-ClaudeSessionFile $state.sessions.Claude $state.worktree)
		# The new session ID is saved with the state, after the waits.
		if (-not $claudeContinues) { $state.sessions.Claude = [guid]::NewGuid().ToString() }
		# CodexSession.ps1 saves a session before its first message: the session continues only when Codex called a step,
		# so that it got the first message with its rules (ImplStep.ps1 writes .seen-Codex). After ResumeAgent continued
		# the Claude session of out-of-date sessions, only the Codex session is out of date (.stale-Codex).
		$codexStale = if (-not $stale -and -not $Resume -and -not $solo) { Read-StaleCodexMark $workFolder }
		if ($codexStale) { Write-AgentNotice "Codex starts a new session: $codexStale, and ResumeAgent continued only the Claude session after that." }
		$codexContinues = -not $solo -and -not $stale -and -not $codexStale -and (Test-CodexSessionFile $state.sessions.Codex) -and (Test-Path -LiteralPath (Join-Path $workFolder '.seen-Codex'))
		$settingsFile = Write-ClaudeHookSettings $workFolder $hookScript -Guard:([bool]@($state.investigation.clones | Where-Object { $_ }).Count)
		# The lines of the pane after the changes of this run: a first task, and the line Mode of an important work.
		$rows = (Get-PaneLines $state $workFolder).Count + $(if ($taskInfo -and -not @($state.tasks | Where-Object { $_ }).Count) { 1 } else { 0 }) + [int]$becomeImportant - [int]$becomeOrdinary
		$addDirs = @($state.moreRepositories | Where-Object { $_ } | ForEach-Object { $_.worktree })
		$panes = Split-WorkTab $state.title $state.worktree (Get-ClaudeCommand $state.sessions.Claude $state.title $settingsFile $claudeContinues $addDirs $(if ($solo) { $importantModel })) ($rows + 3) $addDirs -Solo:$solo

		# ---- The context ----
		$context = if ($startRound) { Get-WorkContext $job $link $contextRun $copyRun } elseif ($contextRun) {
			# The context of the task is ready for the agents before they start.
			[pscustomobject]@{ ContextFolder = Get-AgentResultFolder (Wait-AgentBackground $contextRun "GetContext $($job.Number)") }
		}
		# A new round of an implementation gets the missing links of its chunk in the statement; else only you see them.
		$linksSection = if ($workKind -eq 'impl' -and $taskInfo -and $context.ContextFolder) { Show-MissingChunkLinks @(Get-MissingChunkLinks (Find-JobFolder $state.job) $taskInfo.Workflow.Key $context.ContextFolder) }
		# The pull requests of the other repositories of the work, which Claude makes at the end of a round.
		foreach ($more in @($state.moreRepositories | Where-Object { $_ -and -not $_.pullRequest })) { $more.pullRequest = Get-BranchPullRequest $more.worktree }
		# The specifications of an implementation: their changes since the last check.
		$specChanges = @()
		if ($workKind -ne 'design' -and $state.job -match '^(?:WI|CS|PRJ)\d{5,}$') {
			$login = try { Get-GitHubLogin } catch { $null }
			$ownLinks = @(@([string]$state.pullRequest, [string]$link.Url) + @($state.moreRepositories | Where-Object { $_ } | ForEach-Object { [string]$_.pullRequest }))
			$specChanges = @(try { Update-SpecTracking $workFolder (Find-JobFolder $state.job) $state.job $login $ownLinks ([string]$state.branch) } catch { Write-AgentNotice "Impl could not check the specifications: $($_.Exception.Message)" })
			$specText = Format-SpecChanges $specChanges 'writer'
			if ($specText) { Write-AgentNotice 'The specification of the job changed: the agents get the changes.' }
		}
		# The Codex session comes after the waits: a work that stops before it leaves no session. An important
		# implementation has none, and keeps the ID of the earlier one.
		$codexSession = if ($solo) {
			[pscustomobject]@{ id = $null; forked = $false; error = $null }
		} elseif ($codexContinues) {
			[pscustomobject]@{ id = $state.sessions.Codex; forked = $false; error = $null }
		} else {
			New-AgentCodexSession $state.worktree $state.title
		}
		if ($codexSession.error) { Write-AgentNotice "Impl: $($codexSession.error)" }
		if (-not $solo) { $state.sessions.Codex = $codexSession.id }

		# ---- The new round: the files move, Task.md, and the state, close together ----
		$taskLine = if ($taskInfo) { "задача $($taskInfo.Type) «$($taskInfo.Title)» ($($taskInfo.Url))" } else { 'без задачи' }
		$importantText = $null
		if ($becomeOrdinary) { $importantText = Disable-ImportantWork $state $workFolder ([bool]$startRound) }
		if ($startRound) {
			# A work that becomes important in a new round: Start-WorkRound gives it the state of the round.
			if ($becomeImportant) {
				$state.important = New-ImportantState $workKind $true
				Add-WorkJournal $workFolder ([int]$state.round + 1) 'ответственная работа' $(if ($solo) { 'Работа стала ответственной с этого раунда. Код пишет Claude; каждую проверку делают новый субагент Claude и Codex отдельным заданием.' } else { 'Исследование проверяет субагент Fable.' })
				$importantText = if ($solo) { $importantSessionText } else { 'Работа стала ответственной (Impl -Important): исследование проверит новый субагент Fable. Шаг проверки исследования скажет, как его запустить.' }
			}
			Start-WorkRound $state $workFolder $roundPlanning $(if ($roundDecisions) { 'decisions' } else { $startPhase })
			if ($Plan) { Copy-Item -LiteralPath $Plan -Destination (Join-Path $workFolder 'Plan.md') }
			if ($context.ContextNote) { $state.contextNote = $context.ContextNote }
			if ($context.CopyNote) { $state.copyNote = $context.CopyNote }
			if ($link -and -not $state.pullRequest) { $state.pullRequest = $link.Url; $state.pullRequestTitle = $link.Info.Title }
			$specSection = if ($workKind -ne 'design') { Get-SpecSectionText @((Read-SpecTracking $workFolder).specs | Where-Object { $_ }) $workFolder }
			$text = (@($roundStatement, $specSection, (Get-EarlierRoundsText $state $workFolder), $linksSection, $context.Section) | Where-Object { $_ }) -join "`n`n"
			Write-AgentFile (Join-Path $workFolder 'Task.md') "$text`n"
		} elseif ($becomeImportant) {
			$importantText = Enable-ImportantWork $state $workFolder
		}
		Add-WorkTask $state $taskInfo
		# A new Claude session gets again the remarks of Codex that have no reply: the old session got them.
		if (-not $claudeContinues) { $state.delivered = @(Get-RepliedIds $workFolder | Where-Object { $_ -in @($state.delivered) }) }
		if ($taskInfo) {
			Set-WorkBranchMark $state.worktree $state.branch $job.Number $taskInfo.Workflow.Key
			foreach ($more in @($state.moreRepositories | Where-Object { $_ })) { Set-WorkBranchMark $more.worktree $more.branch $job.Number $taskInfo.Workflow.Key }
		}
		$state.resumedAt = @(@($state.resumedAt | Where-Object { $_ }) + (Get-AgentNow))
		Save-WorkState $workFolder $state
		# The marks of the old sessions go after the state has the new ones.
		if (-not $claudeContinues) { Remove-Item -LiteralPath (Join-Path $workFolder '.head-Claude'), (Join-Path $workFolder '.seen-Claude') -Force -ErrorAction SilentlyContinue }
		if (-not $codexContinues) { Remove-Item -LiteralPath (Join-Path $workFolder '.seen-Codex') -Force -ErrorAction SilentlyContinue }
		# The mark of ResumeAgent counts once: the sessions of this run are new, or -Resume keeps them on purpose.
		Remove-Item -LiteralPath (Join-Path $workFolder '.stale-Codex') -Force -ErrorAction SilentlyContinue
		# The snapshot of the start of the round. It runs also when an earlier run stopped before it: then the round has no
		# checkpoint.
		if (-not @($state.checkpoints).Count) {
			$begin = Invoke-Step @('begin', '-Folder', $workFolder)
			if ($begin.Code) { Write-AgentNotice "Impl could not save the snapshot of the start: $($begin.Text)" }
			$state = [IO.File]::ReadAllText((Join-Path $workFolder 'impl.json')) | ConvertFrom-Json -AsHashtable -DateKind String
		}
		if ($startRound) {
			$previous = Join-Path $workFolder "Rounds\$([int]$state.round - 1)"
			Add-WorkJournal $workFolder $state.round 'начало раунда' "Раунд $($state.round): $taskLine. Файлы раунда $([int]$state.round - 1) — в ``$previous``."
			$roundText = "Начался раунд $($state.round): $taskLine. Его постановка — ``$(Join-Path $workFolder 'Task.md')``. Файлы раунда $([int]$state.round - 1) (постановка, план, замечания, ответы, проходы ревью и итог) перенесены в ``$previous``. Нумерация замечаний, точек и проходов начинается заново."
		}
		# A session that continues learns of the repositories that -AddRepository added, and of a work that became
		# important or ordinary.
		if ($repoText) { $roundText = (@($roundText, $repoText) | Where-Object { $_ }) -join ' ' }
		if ($importantText) { $roundText = (@($roundText, $importantText) | Where-Object { $_ }) -join "`n`n" }
		if (-not ($claudeContinues -and $codexContinues)) { $handoff = Get-HandoffText $workFolder }
		$lines = Get-PaneLines $state $workFolder
	}

	# ---- The prompts of the panes ----
	# Claude writes the code of an implementation, and Codex reviews it: each gets the changes of the specifications in
	# the words for its role.
	$claudePrompt = New-AgentPrompt $state $workFolder 'Claude' $claudeContinues $(if (-not $claudeContinues) { $handoff }) $(if ($claudeContinues) { $roundText }) $specText
	# An important implementation has no Codex pane.
	$codexPrompt = if (-not $solo) { New-AgentPrompt $state $workFolder 'Codex' $codexContinues $(if (-not $codexContinues) { $handoff }) $(if ($codexContinues) { $roundText }) $(if ($specText) { Format-SpecChanges $specChanges 'reviewer' }) }
	if (-not $claudeContinues) { Write-AgentFile (Join-Path $workFolder 'Prompt_Claude.md') $claudePrompt }
	if (-not $codexContinues -and $codexPrompt) { Write-AgentFile (Join-Path $workFolder 'Prompt_Codex.md') $codexPrompt }
	# The hook of UserPromptSubmit leaves this message out of UserPrompts.md.
	Write-AgentFile (Join-Path $workFolder '.start-Claude.md') $claudePrompt
	Start-AgentPanes $panes $claudePrompt $codexPrompt $codexSession
	$panesStarted = $true
	if ($specText) { Set-SpecChangesDelivered $workFolder @($specChanges | ForEach-Object { Get-SpecChangeKey $_ }) }
	$mainDone = $true
} finally {
	if ($session) { Close-GlowSession $session }
	# An error or Ctrl+C after the division: the agent panes must not start without the work.
	if ($panes -and -not $panesStarted) { Stop-AgentPanes $panes 'Impl' }
	# This closes the lock file of the task after an error or Ctrl+C. A trap does not run after Ctrl+C. A run in the
	# session of the user, such as typed in pwsh, would else keep it open.
	if (-not $mainDone -and $script:taskLock) { $script:taskLock.Dispose(); $script:taskLock = $null }
}

Write-Host 'Impl: the agents work in the panes below.' -ForegroundColor DarkGray
# The top pane shows the links, as the pane of AspectReview: a click opens a link. Ctrl+C gives the shell. Its line State
# tells the phase and whether each agent works or waits for you.
# rboard shows the state on the card of the task of -Task, or else on the cards of the job (Common\RunState.ps1).
# The top pane runs until the tab closes, or until Ctrl+C. Then the lock file of the task closes.
try {
	$watch = New-AgentPaneWatch -ClaudeSession $state.sessions.Claude -CodexSession $state.sessions.Codex -NoCodex:$solo -StateFile (Join-Path $workFolder 'impl.json') -Command 'Impl' -Job $state.job -Task $(if ($taskInfo) { $taskInfo.Key }) -Title $state.title -Folder $workFolder
	if (-not (Wait-AgentPaneLinks $lines 'Impl' $watch)) { Show-AgentPaneLines $lines }
	# Started from a command of board in a shell of its own (pwsh -NoExit -Command Impl -Task ...), the shell stays in the
	# worktree.
	if ($taskInfo) { Set-Location -LiteralPath $state.worktree }
} finally {
	if ($script:taskLock) { $script:taskLock.Dispose(); $script:taskLock = $null }
}
exit 0
