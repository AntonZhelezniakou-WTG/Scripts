<#
.SYNOPSIS
Opens a terminal tab in which Codex and Claude review the pull requests of an ediProd review task together.

.DESCRIPTION
AspectReview reviews an ediProd aspect review task. It finds the aspect reviews as GetAspectTaskPR -AllAspects does:
the last line of each aspect in the notes of the task, and the pull requests of these aspect reviews, which are under
review. When Crikey matched the data of an aspect with no pull request, the pull requests come from the submission
(GetAspectPR -Help), and the row of the pull requests in the top pane shows a warning. The message of the agents gives
the files of the data of each aspect.

With -Code, it reviews a task such as a code review: the pull requests of the task are under review, as
GetReviewTaskPR finds them, in the notes of the task, or else in the notes of the last completed SH0 task of its
workflow, of the SH0 tasks of the workflow that are not completed, of the earlier closed tasks of the same type in the
workflow, such as the review before an iteration, or of the last completed SH0 task of its job. When the pull requests
come from an SH0 task that is not completed, the review starts as usual, and the row of the pull requests in the top
pane shows a warning: DAT did not complete its test run. A code review or a functional review (CBC or CBF) reviews only the
implementation. The pull requests of specifications, such as Customs.Specifications, are in the message for
information. The other links of the notes of the task are there too, such as the links in the records of cw-reviewer
reviews.

Then the work on the task starts: when the task has no assignee, AspectReview assigns it to you, as TakeTask does: into
work (WRK) when you have no other task in work, or else with the status SUS (Suspended). A problem does not stop AspectReview: the row of the task in the top pane shows it.

With -PullRequest, AspectReview reviews the pull requests that you give, without an ediProd task, as ReviewPR does:
there is no search and no TakeTask. -WorkItem gives their job. AspectReview reads the work item from ediProd for its link
and its title, and the pull requests from GitHub with gh for their titles; a problem shows in the top pane. The first
message comes from Prompts\PR review.md: the result of the review is a review on GitHub, without an action in ediProd.

After that, it opens a new tab of Windows Terminal or Rex with three panes, or with -Here divides the tab in which it
runs:
  - The top pane shows the links of the task, of the aspect reviews in Crikey (not with -Code), and of the pull
    requests under review, one row each. The links are blue, and a click opens a link: the pane reads the mouse.
    Hold Shift to select text in the pane. When AspectReview finds no pull request, the last row gives the reason.
    With the agents, the row State tells whether each agent works or waits for you, with the State of its exchange
    file. The pane rings the bell of the terminal when an agent begins to wait for you: in Windows Terminal, bellStyle
    of the profile sets how (a sound, the taskbar, or none). The row Result shows the result of each agent, or one
    verdict when they agree, and the last action of FinishReview. The row Action has the buttons of the actions: Approve
    (A), Iteration (I), and Question (Q), the one of the outcome of the result in green; the boxes of the extras:
    conflicts (M), knowledge (K), a QUE task after the review (N), and your text (T); the button that opens the result
    file (E); and, first in the row when the results differ, also only in the words of their comments, after a choice,
    or when the chosen result got a problem, the choice of the result of Codex (C) or Claude (L), whose comments the
    action publishes. When the results agree, Codex is the default; when only the words differ, the row Result says
    "texts differ: C or L", and a click on it opens Texts.md of the folder of the review with both texts of each place
    where they differ. Click a button or a box, or click the pane and press its key: a key acts when it comes alone,
    after a short pause, so that a text that went to the pane does nothing. A click on a warning or on a difference
    shows its full text. An action starts FinishReview in a pane of this tab, right under this pane, over the pane of
    Codex: it shows the plan, does it by itself after 5 seconds (Esc in that pane or in this one, or the button Esc
    Cancel here, cancels it before a change; Enter starts it at once; another action than the result proposes asks
    instead), and stays open with the result until a key, so that you see which review is finished (FinishReview -Help).
    While it is open, the buttons are gray, the row Result says that its pane waits for a key, and no other action
    starts. The pane takes a profile of PowerShell of Windows Terminal (not in Rex) that closes a pane after its end
    (closeOnExit graceful, always, or automatic), with the colors of the default profile. Without such a profile, in a
    tab with less than 14 rows under this pane (20 in Rex), or when wt or rex fails, FinishReview opens in a new tab.
    When it did not start in the pane after 12 seconds, such as when the terminal did not divide the tab, the pane tells
    it, and the later actions open FinishReview in a new tab.
  - Below it, Codex on the left and Claude on the right start new sessions, side by side, in the local clone of the
    repository of the first pull request under review (Get-RepositoryFolder), or else in the current folder. Each
    session gets the title of the tab as its name: Claude with -n, and with an ID from AspectReview (--session-id).
    codex has no option for a name: Common\CodexSession.ps1 starts and names the session through codex app-server,
    and the left pane then resumes it. The prompts give both IDs for the exchange. When that fails, codex starts a
    session without a name. Codex always runs with the model gpt-6.3-astra and the reasoning effort xhigh, not with
    the defaults of its settings. Without a pull request under review (with -Questions, the agents start in the current
    folder then), or without the agent on PATH, a pane is a PowerShell session; it tells why.

With -Deep, the review is a deep review. Claude runs with the model fable and the effort xhigh, in place of the defaults
of its settings. Codex runs as in each review. The title of the tab and the names of the sessions end with "(deep)", and
run.json has deep. A deep review that continues in its sessions stays deep without -Deep. -Deep makes a review that
continues in its sessions deep. A repeated review, in a new round, is deep only with -Deep.

An earlier review of the job can continue. Before it opens the tab, AspectReview looks in Review\ of the folder of the
job for the newest review of the same kind with the same task, with another task of the same type in the same
workflow (with -Code: the gate of an iteration), or with a pull request of this review. A code review and a review of
pull requests are one kind. With -Code, the type of the task is a part of the kind: a functional review (CBF) after a
code review (CBC) of the same pull requests is a new review. AspectReview shows that review and the heads of the pull
requests then and now, and asks:
  - When that review of the same task did not finish (the files of its exchange are not both DONE), the heads did not
    change, and both sessions are there and not open in another tab: continue it in the same sessions and in its
    folder. The message comes from Prompts\Continue review.md.
  - Else: a repeated review in a new folder, round 2, 3, and so on. Each agent continues in a fork of its earlier
    session, which keeps the history of that review; without its earlier session, the agent starts a new session. A
    fork gets the message of Prompts\Repeat review.md, with the section "Результат" of the template of the review; a
    new session gets the template of the review with the section "Повторное ревью" of Prompts\Repeat review.md. GetPR
    -Since saves the changes of each pull request since its head in that review. The tab title gets the round, such
    as "WI01118777 — Code review #2".
Enter, Y, or the same key in another layout answers yes; N or Esc answers no: then the review starts new, round 1.
-Continue answers yes and -Fresh no without the question; without a console for the question, the answer is yes. With
-Continue, AspectReview stops while another tab has a review of the same task, also while that tab prepares the review.
With -PullRequest, it stops while another tab runs the sessions of an earlier review without a task. That review has one
of these pull requests. AspectReview does not stop when that review is finished and the pull requests changed since
then. Continue the review in that tab, or close the tab and start again. -Fresh starts a new review. For an unfinished
review of another task, AspectReview only shows a notice that another tab runs it.

The first message of each session comes from Prompts\Aspect review.md, with -Code from Prompts\Code review.md, with
-Questions from Prompts\Answer questions.md, and with -PullRequest from Prompts\PR review.md. The
panes wait until Common\AspectReviewPrompt.ps1 has built it in the background. It saves the context of the job (a work
item, an incident, or a project) with GetContext. For an
aspect review, it finds all pull requests of the task as GetReviewTaskPR does. With -Code, it gets the pull requests for
information from GetReviewTaskPR. The pull requests that are not under review are in the message for information, and
run.json gives them in otherPullRequests. The message first tells the agents to load the knowledge
of the review: the WTG knowledge, and the knowledge of the local clone of each repository. The prompt file can hold
these placeholders:
  {PR}          The pull requests under review.
  {ASPECT}      The aspects of the pull requests under review.
  {ASPECT_DATA} For each aspect review: its link, its target, the files of its data in Crikey with their statuses, the
                first 30 of them, and where its pull requests come from when Crikey gave none. AspectData.md of the
                folder of the review has all files.
  {WI}          The job, such as WI01118777.
  {TASK}        The ediProd link of the review task.
  {WI_CONTEXT}  Where GetContext saved the context of the job, or how to save it.
  {CLONES}      The local clone of each repository of the pull requests under review, one line each.
  {OTHER_PRS}   The other pull requests of the task, for information, one line each.
  {PARTNER}     The other agent: Codex or Claude.
  {PR_COPIES}   The folder of the local copy of each pull request under review, from GetPR -Job, one line each.
  {EXCHANGE}    Where and how the agent exchanges its results with the other agent: the folder of this review, the
                two files, the sessions, and the commits of the pull requests (see below).
  {KNOWLEDGE_READ}   The notes of the earlier reviews of the job to read first, when they exist.
  {KNOWLEDGE_WRITE}  The notes of the agent to write at the end, for the next review.
  {REPEAT}      In a new session of a repeated review: the section "Повторное ревью" of Prompts\Repeat review.md.
  {QUESTIONS}   With -Questions: the notes of the Question task, quoted, with their links, or where to find the
                questions without them.
  {RESULT_FILE} The result file of the agent and its check: Result_<agent>.json of FinishReview, or with -Questions
                Answers_<agent>.json of FinishAnswers.
  {THIRD}       The third review of Gemini, when it started: its files, and how the agents check its findings.
  {DESIGN_DOCS} The section of Prompts\Design documents.md: what the agent does when a design document (a DBD, an
                HLD, or a PRD) needs a change or an answer of its author.
A line with a placeholder without a value is left out. Without other pull requests, the text from a line "----" on is
left out too.

A new review of both agents without -Questions also gets a third review, when agy (the Antigravity CLI) is installed and
the role review of Gemini is on (Configuration\Agents.json, Common\AgentQuota.ps1): Gemini reviews the same pull
requests alone, without a pane, and only reads (Common\GeminiReview.ps1, with Prompts\Gemini review.md). It runs only
while its quota is there, and else is skipped. The two agents check its findings after their own results, and the line
Gemini of the top pane shows its state, its findings, and how many of them each agent took.

The files of a review go into the folder of the job, ediProd.WIs\<number>_<title> in the temp folder (Get-JobFolder in
Common\Pave.ps1), or of the task without a job, or of the first pull request without a job (ediProd.WIs\PR-<repository>-
<number>_<title>): Context\ of GetContext, GitHub.PRs\<repository>\<number>\ of GetPR, and Review\. Review\<time>_<kind>\ is the folder of this review: run.json (the review, its pull requests and their commits,
the sessions, the round, and the earlier review), the prompts of the agents, the notes of the earlier reviews as they
were at the start, and the files
Comm_Codex.md and Comm_Claude.md, in which the agents exchange their results by the protocol of the WTG knowledge
(.knowledge\.agents\review-exchange.md). Review\Knowledge_Codex.md and Review\Knowledge_Claude.md are the notes of each
agent for the next review of the job. No script deletes Review\.

~\ediProd.toml can hold a [[review]] table for the repository of a pull request:
  [[review]]
  repository = "CargoWise.Database"   # The GitHub repository of the pull request.
  kind = "Transformation"             # Optional: the kind of review in the tab title.
The title of the tab is the job, a dash, and the kind of review, such as "WI01118777 — Transformation": for each pull
request under review, the kind in the [[review]] table of its repository, or else its aspect. With -Code, the kind is
"Code review", and the job comes only from the task in ediProd. With -Questions, the kind is "Questions". With -PullRequest, the kind is "PR review", and without
a job the first pull request takes its place, such as "CargoWise#123 — PR review". All panes keep this title: Windows
Terminal ignores the titles that Codex and Claude set.

The tab is green (#00FF00) for an aspect review, blue (#1E90FF) with -Code and -PullRequest, and teal (#20B2AA) with
-Questions. The [tabColors] table of ~\ediProd.toml can give other colors, as #RRGGBB:
  [tabColors]
  aspectReview = "#00FF00"            # The tab of an aspect review.
  codeReview = "#1E90FF"              # The tab with -Code or -PullRequest.
  questions = "#20B2AA"               # The tab with -Questions.
The key board of this table gives the color of the tab of board.

With -Here, the review stays in the tab of AspectReview, such as the tab of a [[command]] table with mode = "tab" of
board or rboard, which opens at once with the title and the color of the command: the search and the question run in it,
and then the tab gets the title of the review and divides. It divides its own tab also while you are in another tab:
Windows Terminal goes to the tab for a moment and back (Common\TerminalTab.ps1), and Rex divides it where it is
(Common\Rex.ps1). In Windows Terminal, the tab divides while its window of Windows Terminal is in front: wt brings its
window to the front, which would take the keys that you type in another program. A window that a program in a pane of
Rex opened, such as rboard, has no tab: there, AspectReview opens a new tab of Rex.

In another console, AspectReview writes the links to the console.

GetAspectTaskPR and GetReviewTaskPR write the progress and the errors of the search to the console. GetAspectPR.md,
next to this script, describes the search of an aspect review, its requirements, and its errors.

Exit codes:
  0    AspectReview opened the tab, or wrote the links. The task can have no pull request. With -Here, AspectReview runs
       until the tab closes.
  1    AspectReview could not read the settings or the task, or it could not open the tab. With -Continue, it also
       stops with 1 when another tab has a review of the same task or runs the sessions of the same review. Without
       -Fresh, it also stops with 1 when another tab answers the same questions.
  130  Ctrl+C stopped AspectReview.

Common\AspectReviewPane.ps1 shows the top pane and divides the tab with wt or rex. It estimates the part of the tab for
the rows of the top pane from the height of the tab: with another padding of the panes, the top pane can have a
different number of rows.

.PARAMETER Task
The ediProd task: its key (a GUID), or its ediProd link, which contains /ProcessTaskForJob/<key>.

.PARAMETER Code
Reviews all pull requests of the task, such as for a code review, not the pull requests of aspect reviews.

.PARAMETER Questions
Prepares the answers to the questions of a Question task (QUE), such as one of AddQuestionTask, in place of a review.
The pull requests come as with -Code. The prompt builder reads the notes of the task, which have the questions or the
links of the questions in the pull requests, and saves them in Questions.md of the folder of the run. Codex and Claude
(Prompts\Answer questions.md) find the questions, agree on the answers, show each question in Russian with the answer in
Russian and in English, and write Answers_<agent>.json (Common\AnswerResult.ps1). The top pane shows the answers and the
buttons of FinishAnswers: P publishes the answers and completes the task (14 minutes), O only publishes them, D only
completes the task, E opens the answer file, and C or L choose the answers of an agent when they differ, also only in
their words. Only an unfinished run of the same task at the same heads of the pull requests continues (Prompts\Continue
questions.md); another run starts anew. While another tab answers the same task, AspectReview stops: two runs would
publish two sets of answers (-Fresh starts anyway). Without a pull request, the agents answer in the notes of the task.

.PARAMETER PullRequest
The links of the pull requests to review without a task, such as https://github.com/WiseTechGlobal/CargoWise/pull/123.
Give one or more, separated with commas. ReviewPR asks for them when you do not give them.

.PARAMETER WorkItem
With -PullRequest: the job of the pull requests, a work item such as WI01234567, an incident (CS), or a project (PRJ).
Without it, the review has no job.

.PARAMETER Continue
Continues an earlier review of the job without the question, when AspectReview finds one. AspectReview stops while
another tab has a review of the same task, also while that tab prepares the review. With -PullRequest, it stops while
another tab runs the sessions of an earlier review without a task. That review has one of these pull requests.
AspectReview does not stop when that review is finished and the pull requests changed since then. -Fresh starts a new
review.

.PARAMETER Fresh
Starts a new review, round 1, without the question and without the sessions of an earlier review. It does not stop while
another tab has a review of the same task.

.PARAMETER Deep
Starts a deep review: Claude runs with the model fable and the effort xhigh. Codex runs with the model gpt-6.3-astra and
the reasoning effort xhigh, as in each review. Not with -Questions.

.PARAMETER Here
Divides the tab in which AspectReview runs, instead of a new tab: the top pane is this pane. Give it in a tab for the
review alone, such as in a [[command]] table with mode = "tab".

.PARAMETER ConfigFile
The settings file with the [[review]] tables and the [tabColors] table. Default: ~\ediProd.toml, which board and GetWIs
read too.

.PARAMETER NoLogin
Does not start EdiLogin when ediProd does not accept the sign-in of the edi CLI. AspectReview stops with an error
instead.

.PARAMETER Help
Shows this help.

.EXAMPLE
AspectReview 017c2f88-6313-4407-ae28-d32f340fbed8
Opens the tab for the aspect review task.

.EXAMPLE
AspectReview e4ba4166-d286-4b49-92f8-52eb01cd03ac -Code
Opens the tab for the code review task.

.EXAMPLE
AspectReview -PullRequest https://github.com/WiseTechGlobal/CargoWise/pull/123 -WorkItem WI01234567
Opens the tab for a pull request without a review task.

.EXAMPLE
AspectReview e4ba4166-d286-4b49-92f8-52eb01cd03ac -Code -Here -Continue
Reviews the code review task in the current tab, which then divides. It continues an earlier review without the
question. A second command with -Fresh in place of -Continue starts a new review. The main command of its submenu in
~\ediProd.toml:
  [[command]]
  name = "Code review"
  run = "AspectReview"
  args = ["{TaskKey}", "-Code", "-Here", "-Continue"]
  for = "Task"
  mode = "tab"
  tabColor = "codeReview"

.EXAMPLE
AspectReview e4ba4166-d286-4b49-92f8-52eb01cd03ac -Code -Here -Continue -Deep
Reviews the code review task in a deep review: Claude runs with the model fable and the effort xhigh. A variant in the
submenu of the command "Code review" in ~\ediProd.toml:
  [[command]]
  name = "Deep code review"
  run = "AspectReview"
  args = ["{TaskKey}", "-Code", "-Here", "-Continue", "-Deep"]
  for = "Task"
  mode = "tab"
  tabColor = "codeReview"

  [[rboard.submenu]]
  main = "Code review"
  more = ["New code review", "Deep code review"]

.EXAMPLE
AspectReview 9ffeb154-dcd3-4720-b950-1dcb982909a0 -Questions -Here -Continue
Prepares the answers to the questions of the Question task in the current tab, and continues an unfinished run of the
answers without the question. A second command with -Fresh in place of -Continue starts new answers. The command with
-Fresh does not stop when another tab answers the task: close that tab first, because two runs publish two sets of
answers. The main command of its submenu in ~\ediProd.toml:
  [[command]]
  name = "Answer questions"
  run = "AspectReview"
  args = ["{TaskKey}", "-Questions", "-Here", "-Continue"]
  for = "Task"
  mode = "tab"
  tabColor = "questions"
  taskTypes = ["QUE"]

.EXAMPLE
AspectReview e4ba4166-d286-4b49-92f8-52eb01cd03ac -Code -Continue
Opens the tab for the code review task of an iteration: the agents continue the review of the earlier gate in forks of
its sessions.
#>

#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0)]
	[string]$Task,
	[switch]$Code,
	[switch]$Questions,
	[string[]]$PullRequest,
	[string]$WorkItem,
	[switch]$Continue,
	[switch]$Fresh,
	[switch]$Deep,
	[switch]$Here,
	[string]$ConfigFile = [IO.Path]::Combine($HOME, 'ediProd.toml'),
	[switch]$NoLogin,
	[Alias('h')]
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
# Typed in pwsh, AspectReview runs in the session of the user, whose profile can change these; it expects the defaults.
Set-StrictMode -Off
$PSNativeCommandUseErrorActionPreference = $false
. (Join-Path $PSScriptRoot 'Common\common.ps1')
# The runs of the open tabs, for the checks of another tab of the same task (Assert-NoQuestionsTab, Assert-NoReviewTab).
# The file loads nothing.
. (Join-Path $PSScriptRoot 'Common\RunState.ps1')

# Closes the lock files of the task (Assert-NoQuestionsTab, Assert-NoReviewTab), in the finally of the main part. A run
# in the session of the user, such as AspectReview typed in pwsh, would else keep them open after its end. Then they
# would stop a later run.
function Close-TaskLocks {
	if ($script:questionsLock) { $script:questionsLock.Dispose(); $script:questionsLock = $null }
	if ($script:reviewLock) { $script:reviewLock.Dispose(); $script:reviewLock = $null }
}

# The lock files of the task open only in the main part: its finally closes them before the trap runs.
trap {
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 130 }
	Write-ErrorLine ("AspectReview: $($_.Exception.Message)")
	exit 1
}

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	return
}
if ($Continue -and $Fresh) { throw 'Give -Continue or -Fresh, not both.' }
if ($Code -and $Questions) { throw 'Give -Code or -Questions, not both.' }
if ($Deep -and $Questions) { throw '-Deep is for a review: the answers to questions have no deep run.' }
# With -PullRequest, the pull requests are under review without a task.
$byLinks = [bool]$PullRequest
# -Code and -Questions find the pull requests of the task with GetReviewTaskPR.
$byTask = $Code -or $Questions
if ($byLinks) {
	if ($Task) { throw 'Give an ediProd task or -PullRequest, not both.' }
	if ($Code) { throw '-Code is for a task: with -PullRequest, AspectReview reviews the pull requests that you give.' }
	if ($Questions) { throw '-Questions is for a Question task (QUE): give the task, not -PullRequest.' }
	if ($WorkItem -and $WorkItem.Trim() -notmatch '^(?:WI|CS|PRJ)\d{5,}$') { throw "'$WorkItem' is not the number of an ediProd job, such as WI01234567." }
} else {
	if (-not $Task) { throw 'Give an ediProd task: its key (a GUID) or its ediProd link. Run "AspectReview -Help" for help.' }
	if ($WorkItem) { throw '-WorkItem is for -PullRequest: a task gives its own job.' }
}

# ---- Agent sessions ----

# The owner and the repository of a pull request link, or $null.
function Get-PullRequestRepository {
	param([string]$Url)
	if ($Url -match '^https://github\.com/([^/]+)/([^/]+)/pull/\d+') { [pscustomobject]@{ Owner = $Matches[1]; Name = $Matches[2] } }
}

# A pane with the session of the Agent (Codex or Claude) in the folder of the agents, as the plan of the sessions says:
# a new session, a fork of an earlier session, or the earlier session again. Returns its Folder and Command, and for
# Codex the Session of New-PaneArguments, or the current folder and a Notice without the agent on PATH.
function Get-AgentPane {
	param([string]$Agent)
	$program = $Agent.ToLowerInvariant()
	if (-not (Get-Command $program -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)) {
		return @{ Folder = $directory; Notice = "$program is not on PATH: AspectReview cannot start $Agent." }
	}
	# Claude gets the ID of its session from AspectReview: the prompts name it for the exchange of the results. A fork
	# gets its ID too. A session that continues keeps its name. In a deep review, Claude runs with the model and the
	# effort of $deepReviewClaudeOptions, also in a session that continues.
	if ($Agent -eq 'Claude') {
		$command = switch ($plan.Claude.Start) {
			'resume' { @('claude', '--resume', $claudeSession) }
			'fork' { @('claude', '--resume', $plan.Claude.Session, '--fork-session', '--session-id', $claudeSession, '-n', $sessionName) }
			default { @('claude', '--session-id', $claudeSession, '-n', $sessionName) }
		}
		return @{ Folder = $agentFolder; Command = @($command) + @(if ($deepReview) { $deepReviewClaudeOptions }); Notice = $agentNotice }
	}
	# Codex runs with the model and the reasoning effort of $codexAgentOptions, with and without a named session.
	@{ Folder = $agentFolder; Command = @('codex') + $codexAgentOptions; Notice = $agentNotice; Session = @{ Arguments = @('resume') + $codexAgentOptions } }
}

# ---- Earlier reviews ----

# The kinds of review, with the review of pull requests as a code review: both review all pull requests of a job.
function ConvertTo-ReviewKinds {
	param([string[]]$Kinds)
	@($Kinds | Where-Object { $_ } | ForEach-Object { if ($_ -eq 'PR review') { 'Code review' } else { $_ } })
}

# The kinds of review of a run.json. A run.json of schema 1 has no kinds: they come from its mode, or from its name, such
# as "WI01118777 — Transformation".
function Get-RunKinds {
	param([object]$Run)
	$kinds = if ($Run.kinds) {
		@($Run.kinds)
	} elseif ($Run.mode -eq 'code') {
		@('Code review')
	} elseif ($Run.mode -eq 'pr') {
		@('PR review')
	} else {
		@(((([string]$Run.name -split " $([char]0x2014) ", 2)[-1]) -replace ' #\d+$') -split ', ')
	}
	ConvertTo-ReviewKinds $kinds
}

# The ID of the session in the header of a file of the exchange (Session: <id>), or $null.
function Get-ExchangeSession {
	param([string]$File)
	if (-not (Test-Path -LiteralPath $File -PathType Leaf)) { return $null }
	foreach ($line in @(Get-Content -LiteralPath $File -TotalCount 25 -Encoding utf8)) { if ($line -match '^Session:\s*([0-9A-Za-z-]{8,})\s*$') { return $Matches[1] } }
	$null
}

# Whether a file of the exchange is DONE: State: DONE in its header.
function Test-ExchangeDone {
	param([string]$File)
	if (-not (Test-Path -LiteralPath $File -PathType Leaf)) { return $false }
	[bool]@(@(Get-Content -LiteralPath $File -TotalCount 25 -Encoding utf8) -match '^State:\s*DONE\b').Count
}

# The newest earlier review in the job folder that this review continues: of the same kind and, when both are known, of
# the same type of task, and with the same task, another task of that type in the same workflow, or a pull request of
# this review. Returns $null, or Folder, Run
# (its run.json), Time, Relation (task, workflow, or pr), Finished (both files of the exchange are DONE), and the IDs of
# the sessions of Codex and Claude: from run.json, or else from the headers of the files of the exchange.
function Find-EarlierReview {
	param([string]$JobFolder, [string[]]$Kinds, [string[]]$Urls, [string]$TaskId, [string]$Workflow, [string]$TaskType)
	$own = @(ConvertTo-ReviewKinds $Kinds)
	$candidates = @(foreach ($folder in @(Get-ChildItem -LiteralPath (Join-Path $JobFolder 'Review') -Directory -ErrorAction SilentlyContinue)) {
		$file = Join-Path $folder.FullName 'run.json'
		$run = if (Test-Path -LiteralPath $file -PathType Leaf) { try { [IO.File]::ReadAllText($file) | ConvertFrom-Json -DateKind String } catch { $null } }
		if (-not $run) { continue }
		$time = [datetime]::MinValue
		$null = [datetime]::TryParse([string]$run.createdAt, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal -bor [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$time)
		[pscustomobject]@{ Folder = $folder.FullName; Run = $run; Time = $time }
	})
	foreach ($candidate in @($candidates | Sort-Object Time -Descending)) {
		$run = $candidate.Run
		if (-not @(Get-RunKinds $run | Where-Object { $_ -in $own }).Count) { continue }
		# With -Code, all types of review task are the kind Code review: the type tells them apart. A review of pull requests
		# and a run.json of schema 1 have no type.
		if ($TaskType -and $run.taskType -and $run.taskType -ne $TaskType) { continue }
		$theirUrls = @($run.pullRequests | ForEach-Object { [string]$_.url } | Where-Object { $_ })
		$relation = if ($TaskId -and $run.task -eq $TaskId) {
			'task'
		} elseif ($Workflow -and $TaskType -and $run.workflow -eq $Workflow -and $run.taskType -eq $TaskType) {
			'workflow'
		} elseif (@($theirUrls | Where-Object { $_ -in $Urls }).Count) {
			'pr'
		}
		if (-not $relation) { continue }
		# The answers to questions continue only the run of the same Question task: another task has other questions.
		if ($own -contains 'Questions' -and $relation -ne 'task') { continue }
		$sessions = @{}
		foreach ($agent in 'Codex', 'Claude') {
			$recorded = @($run.sessions | Where-Object { $_.agent -eq $agent } | ForEach-Object { $_.session } | Where-Object { $_ }) | Select-Object -First 1
			$sessions[$agent] = if ($recorded) { [string]$recorded } else { Get-ExchangeSession (Join-Path $candidate.Folder "Comm_$agent.md") }
		}
		return [pscustomobject]@{
			Folder = $candidate.Folder; Run = $run; Time = $candidate.Time; Relation = $relation
			Finished = (Test-ExchangeDone (Join-Path $candidate.Folder 'Comm_Codex.md')) -and (Test-ExchangeDone (Join-Path $candidate.Folder 'Comm_Claude.md'))
			Codex = $sessions.Codex; Claude = $sessions.Claude
		}
	}
	$null
}

# The head commit of each pull request now: url -> head. A pull request that gh cannot read has no entry.
function Get-PullRequestHeads {
	param([string[]]$Urls)
	$heads = @{}
	foreach ($url in $Urls) {
		$known = @($pullRequests | Where-Object { $_.url -eq $url -and $_.head }) | Select-Object -First 1
		if ($known) { $heads[$url] = [string]$known.head; continue }
		$link = ConvertTo-GitHubPullRequest $url
		if (-not $link) { continue }
		try { $heads[$url] = (Get-GitHubPullRequestInfo $link).Head } catch { }
	}
	$heads
}

# Asks a question with the answer yes as the default: Enter, Y, or the key of Y in the Russian layout. N, its key in the
# Russian layout, or Esc answers no. -Continue answers yes, and so does a session without a console for the question.
function Read-YesNo {
	param([string]$Question)
	if ($Continue) { Write-Host "$Question Yes (-Continue)." -ForegroundColor Cyan; return $true }
	if ([Console]::IsInputRedirected) { Write-Host "$Question Yes: there is no console for the question." -ForegroundColor Cyan; return $true }
	Write-Host "$Question [Y/n] " -ForegroundColor Cyan -NoNewline
	while ($true) {
		$key = [Console]::ReadKey($true)
		if ($key.Key -eq 'Enter' -or "$($key.KeyChar)" -in 'y', 'н') { Write-Host 'yes'; return $true }
		if ($key.Key -eq 'Escape' -or "$($key.KeyChar)" -in 'n', 'т') { Write-Host 'no'; return $false }
	}
}

# The first 10 characters of a SHA.
function Get-ShortSha {
	param([string]$Sha)
	if ($Sha) { $Sha.Substring(0, [Math]::Min(10, $Sha.Length)) }
}

# Stops the answers to questions while another tab answers the same Question task: two runs would publish two sets of
# answers, as each folder of a run has its own Finish.lock. The lock file of the task in the temp folder, which this
# process keeps open to its end: with -Here, such as from rboard, AspectReview runs until its tab closes. Then the state
# of the run for rboard, which the top pane of a tab writes after it divides the tab (Common\RunState.ps1): a tab of
# AspectReview without -Here, whose process ended.
function Assert-NoQuestionsTab {
	if (-not $taskId) { return }
	$key = ([string]$taskId).ToLowerInvariant()
	$stop = 'go on there, or close that tab and start again. -Fresh starts new answers anyway.'
	$path = Join-Path ([IO.Path]::GetTempPath()) "aspect-review-questions-$key.lock"
	$script:questionsLock = try { [IO.File]::Open($path, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None) } catch [IO.IOException], [UnauthorizedAccessException] { $null }
	# An open does not change the time of the file: the clean-up after 30 days counts from the last run.
	if ($script:questionsLock) { try { [IO.File]::SetLastWriteTimeUtc($path, [datetime]::UtcNow) } catch { } }
	# -Fresh starts anyway, and takes the lock when it is free.
	if ($Fresh) { return }
	# The state of the run of that tab for rboard gives its title, also when the lock file stops the answers.
	$other = @(Get-LiveRunStates | Where-Object { $_.command -eq 'AspectReview' -and [string]$_.task -eq $key }) | Select-Object -First 1
	if (-not $script:questionsLock -or $other) { throw "Another tab answers these questions$(if ($other.title) { " ($($other.title))" }): $stop" }
}

# Stops a review with -Continue while another tab of AspectReview has the same task. -Continue does not ask, so a second
# review of the same task would start beside it. That tab can still prepare its review: then its folder has no run.json,
# and Get-ReviewPlan does not find it. It can also keep a finished review open for its result and its buttons. Each
# review of a task keeps the lock file of the task in the temp folder open until it ends (Close-TaskLocks). With -Here,
# such as from rboard, AspectReview runs until its tab closes. Without -Here, AspectReview ends after it opens the tab.
# For such a tab, the check reads the state of the run for rboard (Common\RunState.ps1). Its top pane writes that state
# after it divides the tab, so a second start in the seconds before is not caught.
function Assert-NoReviewTab {
	if (-not $taskId -or $Questions) { return }
	$key = ([string]$taskId).ToLowerInvariant()
	$stop = 'continue there, or close that tab and start again. -Fresh starts a new review also while that tab runs.'
	$path = Join-Path ([IO.Path]::GetTempPath()) "aspect-review-task-$key.lock"
	# A lock file that a clean-up removes at the same time gives access denied: it also counts as taken.
	$script:reviewLock = try { [IO.File]::Open($path, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None) } catch [IO.IOException], [UnauthorizedAccessException] { $null }
	# An open does not change the time of the file: the clean-up after 30 days counts from the last run.
	if ($script:reviewLock) { try { [IO.File]::SetLastWriteTimeUtc($path, [datetime]::UtcNow) } catch { } }
	# Without -Continue, and with -Fresh, the review starts anyway, and takes the lock when it is free.
	if (-not $Continue -or $Fresh) { return }
	# The state of the run of that tab for rboard gives its title, also when the lock file stops the review.
	$other = @(Get-LiveRunStates | Where-Object { $_.command -eq 'AspectReview' -and [string]$_.task -eq $key }) | Select-Object -First 1
	if (-not $script:reviewLock -or $other) { throw "Another tab runs a review of this task$(if ($other.title) { " ($($other.title))" }): $stop" }
}

# The plan of the sessions: a new review, or the continuation of an earlier review of the job after the question.
# Returns Continue ($null, fork, or resume), Earlier (Find-EarlierReview), Round, and for Codex and Claude the Start of
# the session (new, fork, or resume) and the earlier Session.
function Get-ReviewPlan {
	$plan = [pscustomobject]@{
		Continue = $null; Earlier = $null; Round = 1
		Codex = [pscustomobject]@{ Start = 'new'; Session = $null }
		Claude = [pscustomobject]@{ Start = 'new'; Session = $null }
	}
	# The answers to questions can have no pull request: their earlier run has the same task.
	if ($Fresh -or (-not $pullRequests.Count -and -not $Questions) -or -not $jobNumber) { return $plan }
	$jobFolder = try { Find-JobFolder $jobNumber } catch { $null }
	if (-not $jobFolder) { return $plan }
	$urls = @($pullRequests | ForEach-Object { [string]$_.url })
	$earlier = Find-EarlierReview $jobFolder @($kinds) $urls $taskId $taskWorkflow $taskType
	if (-not $earlier) { return $plan }
	$usable = @{ Codex = (Test-CodexSessionFile $earlier.Codex); Claude = (Test-ClaudeSessionFile $earlier.Claude $agentFolder) }
	$heads = Get-PullRequestHeads $urls
	$earlierHeads = @{}
	foreach ($item in @($earlier.Run.pullRequests)) { if ($item.url) { $earlierHeads[[string]$item.url] = [string]$item.head } }
	$sameUrls = (@($urls | Sort-Object) -join ' ') -eq (@($earlierHeads.Keys | Sort-Object) -join ' ')
	$sameHeads = $sameUrls -and -not @($urls | Where-Object { -not $heads[$_] -or $heads[$_] -ne $earlierHeads[$_] }).Count
	$sameReview = if ($taskId) { $earlier.Relation -eq 'task' } else { -not $earlier.Run.task }
	# The same sessions continue only the unfinished review of the same pull requests at the same heads, when no other
	# tab runs them.
	$canResume = $sameReview -and $sameHeads -and -not $earlier.Finished -and $usable.Codex -and $usable.Claude
	# Another tab can run the sessions of an unfinished review, also when the heads changed since then or a session file
	# is not there yet. For another task, such as an earlier iteration, the notice below tells it. The tab of a finished
	# review of the same task stays open for its result and its buttons.
	$open = @(if (-not $earlier.Finished -or ($sameReview -and -not $Questions)) { Get-OpenAgentSessions @($earlier.Codex, $earlier.Claude) })
	$resume = $canResume -and -not $open.Count
	# -Continue does not ask. While another tab runs the review of the same task, a repeated review would review the same
	# pull requests again beside it. A finished review after a push gets only the notice: its next round reviews the new
	# commits. The answers to questions stop below with their own message.
	if ($open.Count -and $sameReview -and $Continue -and -not $Questions -and (-not $earlier.Finished -or $sameHeads)) { throw "Another tab $(if ($earlier.Finished) { 'keeps that finished review open' } else { 'runs that review' }) (Review\$(Split-Path -Leaf $earlier.Folder), sessions $($open -join ', ')): continue there, or close that tab and start again. -Fresh starts a new review also while that tab runs." }
	# Answers to questions have no repeated round: only the unfinished run of the same Question task continues, in the
	# same sessions; else the answers start anew.
	if ($Questions -and -not $resume) {
		if ($sameReview) {
			$earlierRun = "Review\$(Split-Path -Leaf $earlier.Folder)"
			# Two runs of the same questions would publish two sets of answers: each folder has its own Finish.lock.
			if ($open.Count) { throw "Another tab runs the answers to these questions ($earlierRun, sessions $($open -join ', ')): go on there, or close that tab and start again. -Fresh starts new answers anyway." }
			$why = if ($earlier.Finished) {
				'finished'
			} elseif (-not $sameHeads) {
				'the pull requests changed since then'
			} else {
				'its sessions are gone'
			}
			Write-Host "An earlier run for these questions: $earlierRun, $why. The answers start anew." -ForegroundColor Cyan
		}
		return $plan
	}
	$round = if ($earlier.Run.round -gt 0) { [int]$earlier.Run.round } else { 1 }
	$relation = switch ($earlier.Relation) {
		'task' { 'the same task' }
		'workflow' { "an earlier $taskType task of the workflow" }
		default { if ($earlier.Run.task) { 'another task with the same pull requests' } else { 'the same pull requests' } }
	}
	$when = if ($earlier.Time -gt [datetime]::MinValue) { $earlier.Time.ToLocalTime().ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture) }
	Write-Host "An earlier review of this job: Review\$(Split-Path -Leaf $earlier.Folder)$(if ($when) { ", $when" }), round $round, $relation, $(if ($earlier.Finished) { 'finished' } else { 'not finished' })." -ForegroundColor Cyan
	foreach ($url in $urls) {
		$link = ConvertTo-GitHubPullRequest $url
		$name = if ($link) { "$($link.Repository)#$($link.Number)" } else { $url }
		$state = if (-not $earlierHeads.ContainsKey($url)) {
			'not in that review'
		} elseif (-not $heads[$url]) {
			"head $(Get-ShortSha $earlierHeads[$url]) then; GitHub did not give the head now"
		} elseif ($heads[$url] -eq $earlierHeads[$url]) {
			"head $(Get-ShortSha $heads[$url]), not changed"
		} else {
			"head $(Get-ShortSha $earlierHeads[$url]) -> $(Get-ShortSha $heads[$url])"
		}
		Write-Host "  $($name): $state" -ForegroundColor DarkGray
	}
	if ($open.Count) { Write-Host "  Another tab runs a session of that review ($($open -join ', '))$(if ($canResume) { ': close it to continue that review in the same sessions' })." -ForegroundColor Yellow }
	$question = if ($resume) {
		if ($Questions) { 'Continue the answers in the same sessions?' } else { 'Continue that review in the same sessions?' }
	} else {
		$how = @(foreach ($agent in 'Codex', 'Claude') { "$agent in $(if ($usable[$agent]) { 'a fork of its session' } else { 'a new session' })" }) -join ', '
		"Review again, round $($round + 1), with the results of that review ($how)?"
	}
	if (-not (Read-YesNo $question)) { return $plan }
	$plan.Earlier = $earlier
	$plan.Continue = if ($resume) { 'resume' } else { 'fork' }
	$plan.Round = $round + $(if ($resume) { 0 } else { 1 })
	foreach ($agent in 'Codex', 'Claude') {
		$plan.$agent.Session = if ($usable[$agent]) { $earlier.$agent }
		$plan.$agent.Start = if ($resume) { 'resume' } elseif ($usable[$agent]) { 'fork' } else { 'new' }
	}
	$plan
}

# The prompt templates are fixed files: a missing one stops AspectReview before the slow search.
$template = Join-Path $PSScriptRoot "Prompts\$(if ($byLinks) { 'PR review' } elseif ($Questions) { 'Answer questions' } elseif ($Code) { 'Code review' } else { 'Aspect review' }).md"
if (-not (Test-Path -LiteralPath $template -PathType Leaf)) { throw "The prompt file $template does not exist." }
# The settings come first: a problem there stops AspectReview before the slow search.
$configPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ConfigFile)
# The function returns one array: @() would put it into another array.
$reviews = if ($byTask -or $byLinks) { @() } else { Read-AspectReviewSettings $configPath }
# The color of the tab tells an aspect review from a code review, which a review of pull requests without a task is too,
# and from the answers to questions.
$tabColors = Read-TabColorSettings $configPath
$tabColor = if ($Questions) { $tabColors.Questions } elseif ($Code -or $byLinks) { $tabColors.CodeReview } else { $tabColors.AspectReview }

# ---- Search ----
# GetAspectTaskPR and GetReviewTaskPR write their progress and errors to the console, and the JSON record to the
# output. They write the record also when they find no pull request.

# The review of the pull requests of -PullRequest without a task: each pull request once, with its title from GitHub,
# the job of -WorkItem, with the link and the title of a work item from ediProd, and the rows of the top pane, which
# show the problems of the reads. Also the Subject of the title of the tab without a job, and the FolderKey of the folder
# of the review without a job.
function Get-LinkReview {
	$items = [System.Collections.Generic.List[object]]::new()
	foreach ($value in @($PullRequest | ForEach-Object { $_ -split ',' } | ForEach-Object Trim | Where-Object { $_ })) {
		$link = ConvertTo-GitHubPullRequest $value
		if (-not $link) { throw "'$value' is not the link of a pull request on GitHub." }
		if (@($items | Where-Object url -EQ $link.Url).Count) { continue }
		$items.Add([pscustomobject]@{ url = $link.Url; title = $null; head = $null; aspects = [System.Collections.Generic.List[string]]::new(); link = $link; problem = $null })
	}
	if (-not $items.Count) { throw 'Give the links of the pull requests with -PullRequest.' }
	foreach ($item in $items) {
		try {
			$info = Get-GitHubPullRequestInfo $item.link
			$item.title = $info.Title
			$item.head = $info.Head
		} catch {
			$item.problem = $_.Exception.Message
		}
	}
	$number = if ($WorkItem) { $WorkItem.Trim().ToUpperInvariant() }
	$record = $null
	$workItemProblem = $null
	# Only a work item has a record in ediProd that AspectReview reads; an incident or a project keeps its number.
	if ($number -match '^WI') {
		$session = $null
		try {
			$session = Open-PaveTaskSession -Command 'AspectReview' -NoLogin:$NoLogin
			$record = Get-PaveWorkItem $session $number
			if (-not $record) { $workItemProblem = "ediProd has no work item $number." }
		} catch {
			$workItemProblem = "AspectReview could not read the work item: $($_.Exception.Message)"
		} finally {
			if ($session) { Close-GlowSession $session }
		}
	}
	$problems = @($items | ForEach-Object problem | Where-Object { $_ })
	$lines = @(
		if ($number) {
			$note = if ($workItemProblem) { $workItemProblem } elseif ($record.Title) { $record.Title } elseif (-not $record) { $number }
			[ordered]@{ label = 'Work item'; links = @($record.Link | Where-Object { $_ }); note = $note; warn = [bool]$workItemProblem }
		}
		[ordered]@{
			label = $(if ($items.Count -gt 1) { 'Pull requests' } else { 'Pull request' }); links = @($items | ForEach-Object url)
			note = $(if ($problems) { $problems -join ' ' } elseif ($items.Count -eq 1) { $items[0].title }); warn = [bool]$problems
		}
	)
	$first = $items[0].link
	[pscustomobject]@{
		PullRequests = $items; Lines = $lines; Job = $number; JobTitle = $record.Title
		Subject = "$($first.Repository)#$($first.Number)$(if ($items.Count -gt 1) { " +$($items.Count - 1)" })"
		FolderKey = "PR-$($first.Repository -replace '[^A-Za-z0-9]+', '-')-$($first.Number)"
	}
}

# PowerShell 7 of this session, not Windows PowerShell: #Requires makes sure of the version.
$pwsh = (Get-Process -Id $PID).Path
# The folder of a review of pull requests without a job, the subject of its title, and the title of its job.
$folderKey = $null
$subject = $null
$jobTitleHint = $null
# The workflow and the type of the task, with -Code: an earlier review with another task of the same type in the same
# workflow is the review of an earlier gate, such as before an iteration, and a review of another type of task is
# another review.
$taskWorkflow = $null
$taskType = $null
# The aspect reviews of the task, from GetAspectTaskPR: none with -Code, -Questions, and -PullRequest.
$aspectReviews = @()
# The lock files of the task (Assert-NoQuestionsTab, Assert-NoReviewTab) close in finally. A trap does not run after
# Ctrl+C. A run in the session of the user, such as AspectReview typed in pwsh, would else keep them open.
try {
	if ($byLinks) {
		$linkReview = Get-LinkReview
		$taskId = $null
		$pullRequests = $linkReview.PullRequests
		$lines = $linkReview.Lines
		$job = $linkReview.Job
		$jobTitleHint = $linkReview.JobTitle
		$subject = $linkReview.Subject
		$folderKey = $linkReview.FolderKey
		$kinds = @('PR review')
	} else {
		$search = if ($byTask) {
			@('-NoProfile', '-File', (Join-Path $PSScriptRoot 'GetReviewTaskPR.ps1'), $Task, '-Format', 'Json')
		} else {
			@('-NoProfile', '-File', (Join-Path $PSScriptRoot 'GetAspectTaskPR.ps1'), $Task, '-AllAspects', '-Format', 'Json')
		}
		if ($NoLogin) { $search += '-NoLogin' }
		$output = & $pwsh @search
		if ($LASTEXITCODE -eq 130) { exit 130 }
		# Without the record, the search has written the reason.
		if (-not $output) { exit 1 }
		$found = ($output -join "`n") | ConvertFrom-Json -NoEnumerate

		$aspectReviews = if ($byTask) { @() } else { @($found | Where-Object { $_ }) }
		$taskId = if ($byTask) { $found.task } else { @($aspectReviews)[0].task }
		# Before TakeTask: a second tab of the same questions, or of the same review with -Continue, stops at once.
		if ($Questions) { Assert-NoQuestionsTab } else { Assert-NoReviewTab }
		if ($byTask) {
			$taskWorkflow = ConvertTo-PaveText $found.workflow
			$taskType = ConvertTo-PaveText $found.type
		}

		# The work on the task starts: TakeTask assigns a task without an assignee to the user, in work or with the status SUS. A problem
		# does not stop the review: the row of the task shows it. The search has just signed in, so TakeTask needs no EdiLogin.
		$takeProblem = $null
		if ($taskId) {
			$taken = @(& $pwsh -NoProfile -File (Join-Path $PSScriptRoot 'TakeTask.ps1') $taskId -NoLogin 2>&1 | ForEach-Object { "$_".Trim() } | Where-Object { $_ })
			$takeCode = $LASTEXITCODE
			if ($takeCode -eq 130) { exit 130 }
			$takeText = if ($taken.Count) { $taken[-1] -replace '^TakeTask: ', '' } else { 'TakeTask gave no result.' }
			if ($takeCode) {
				$takeProblem = "AspectReview could not take the task: $takeText"
				Write-Warning $takeProblem
			} else {
				Write-Host $takeText -ForegroundColor DarkGray
			}
		}
		# The pull requests under review, each once: the url, the title, and the aspects of the aspect reviews that review it.
		$byUrl = @{}
		$pullRequests = [System.Collections.Generic.List[object]]::new()
		$sources = if ($byTask) { @([pscustomobject]@{ aspect = $null; pullRequests = $found.pullRequests }) } else { $aspectReviews }
		foreach ($source in $sources) {
			$aspect = ConvertTo-PaveText $source.aspect
			foreach ($candidate in @($source.pullRequests)) {
				if (-not $candidate.url) { continue }
				$item = $byUrl[[string]$candidate.url]
				if (-not $item) {
					$item = [pscustomobject]@{ url = [string]$candidate.url; title = $candidate.title; aspects = [System.Collections.Generic.List[string]]::new() }
					$byUrl[$item.url] = $item
					$pullRequests.Add($item)
				}
				if ($aspect -and -not $item.aspects.Contains($aspect)) { $item.aspects.Add($aspect) }
			}
		}
		# With more aspect reviews, each problem names its aspect.
		$problems = @(if ($byTask) {
			$found.error
		} else {
			foreach ($aspectReview in @($aspectReviews | Where-Object { $_.error })) {
				$aspect = ConvertTo-PaveText $aspectReview.aspect
				if ($aspectReviews.Count -gt 1 -and $aspect) { "$($aspect): $($aspectReview.error)" } else { $aspectReview.error }
			}
		}) | Where-Object { $_ } | Select-Object -Unique
		# The pull requests that Crikey did not give for the data of an aspect come from the submission (the warning of
		# GetAspectTaskPR), and the pull requests of a task can come from an SH0 task that is not completed (the warning
		# of GetReviewTaskPR): a short warning, whose full text a click shows.
		$sourceWarnings = @(
			if ($byTask) { ConvertTo-PaveText $found.warning }
			foreach ($aspectReview in @($aspectReviews | Where-Object { $_.warning })) {
				$aspect = ConvertTo-PaveText $aspectReview.aspect
				if ($aspectReviews.Count -gt 1 -and $aspect) { "$($aspect): $($aspectReview.warning)" } else { [string]$aspectReview.warning }
			}
		) | Where-Object { $_ } | Select-Object -Unique
		$label = if ($pullRequests.Count -gt 1) { 'Pull requests' } else { 'Pull request' }
		$pullRequestLine = if ($pullRequests.Count -eq 0 -and $Questions) {
			# GetReviewTaskPR gives the reason when it finds no pull request: a short warning, whose full text a click shows.
			[ordered]@{ label = $label; links = @(); note = 'AspectReview found no pull request: the answers go to the notes of the task.'; warn = $false; problem = $(if ($problems) { $problems -join ' ' }) }
		} elseif ($pullRequests.Count -eq 0) {
			[ordered]@{ label = $label; links = @(); note = $(if ($problems) { $problems -join ' ' } else { 'AspectReview found no pull request.' }); warn = $true }
		} else {
			$note = if ($problems) { $problems -join ' ' } elseif ($pullRequests.Count -eq 1) { $pullRequests[0].title }
			[ordered]@{ label = $label; links = @($pullRequests | ForEach-Object { $_.url }); note = $note; warn = [bool]$problems; problem = $(if ($sourceWarnings) { $sourceWarnings -join ' ' }) }
		}
		# The problem of TakeTask is apart from the title: the top pane shows it short, and its full text with a click.
		$lines = @(
			[ordered]@{ label = 'Task'; links = @("$paveLinkBase/ProcessTaskForJob/$($taskId)?lang=en-gb"); note = $(if ($byTask) { ConvertTo-PaveText $found.title }); warn = $false; problem = $takeProblem }
			if (-not $byTask) {
				[ordered]@{ label = $(if ($aspectReviews.Count -gt 1) { 'Aspect reviews' } else { 'Aspect review' }); links = @($aspectReviews | ForEach-Object { $_.aspectReview }); note = (@($aspectReviews | ForEach-Object { ConvertTo-PaveText $_.aspect } | Where-Object { $_ }) -join ', '); warn = $false }
			}
			$pullRequestLine
		)

		# The tab title, such as "WI01118777 — Transformation": the job, and the kind of review: for each pull request the kind
		# in the [[review]] table of its repository, or else its aspects.
		$job = if ($byTask) {
			ConvertTo-PaveText $found.job
		} else {
			# The job of the task, from ediProd; else the job in the title of a pull request, such as "WI01118777 - Name", also in
			# brackets, after a prefix, or before an underscore, such as "[WI01118777] Name", "Fix: WI01118777 Name", or
			# "WI01118777_Name".
			$fromTask = @($aspectReviews | ForEach-Object { ConvertTo-PaveText $_.job } | Where-Object { $_ }) | Select-Object -First 1
			if ($fromTask) { $fromTask } else { Find-JobNumber @($pullRequests | ForEach-Object title) }
		}
		$kinds = if ($Questions) {
			@('Questions')
		} elseif ($Code) {
			@('Code review')
		} else {
			$byPullRequest = @(foreach ($candidate in $pullRequests) {
				$repository = Get-PullRequestRepository $candidate.url
				$review = if ($repository) { $reviews | Where-Object { $_.Repository -eq $repository.Name } | Select-Object -First 1 }
				if ($review.Kind) { $review.Kind } else { $candidate.aspects }
			})
			if (-not $byPullRequest.Count) { $byPullRequest = @($aspectReviews | ForEach-Object { ConvertTo-PaveText $_.aspect }) }
			@($byPullRequest | Where-Object { $_ } | Select-Object -Unique)
		}
	}
	$title = (@(($job ?? $subject), ($kinds -join ', ')) | Where-Object { $_ }) -join " $([char]0x2014) "
	if (-not $title) { $title = if ($Questions) { 'Questions' } elseif ($Code) { 'Code review' } else { 'Aspect review' } }

	# ---- Tab ----

	$terminal = Get-TerminalProgram -OwnTab:$Here
	if ($Here -and -not $terminal) {
		# A window that a program in a pane of Rex opened, such as rboard: it has no tab to divide, but Rex can open one.
		$terminal = Get-TerminalProgram
		$Here = -not $terminal
	}
	if (-not $terminal) {
		foreach ($line in $lines) {
			$text = @($line.links) + @($line.note, $line.problem | Where-Object { $_ })
			Write-Host "$($line.label.PadRight(15))$($text -join '  ')"
		}
		exit 0
	}

	$directory = (Get-Location -PSProvider FileSystem).ProviderPath
	# The agents start in the local clone of the repository of the first pull request, or else in the current folder.
	$first = if ($pullRequests.Count) { Get-PullRequestRepository $pullRequests[0].url }
	$clone = if ($first) { Get-RepositoryFolder $first.Owner $first.Name }
	$agentFolder = if ($clone) { $clone } else { $directory }
	$agentNotice = if ($pullRequests.Count -and -not $clone) {
		$what = if ($first) { "the local clone of $($first.Owner)/$($first.Name)" } else { "a local clone for $($pullRequests[0].url)" }
		"AspectReview did not find $($what): the agent starts in the current folder."
	}
	# The folder of the job, or of the task without a job, or of the first pull request without a job and a task.
	$jobNumber = if ($job -match '^(?:WI|CS|PRJ)\d{5,}$') { $job } elseif ($taskId) { $taskId } else { $folderKey }
	$jobTitle = if ($jobTitleHint) {
		$jobTitleHint
	} elseif ($jobNumber -eq $job) {
		@($pullRequests | ForEach-Object { Get-JobTitle $job $_.title } | Where-Object { $_ }) | Select-Object -First 1
	} elseif ($jobNumber -eq $folderKey) {
		$pullRequests[0].title
	}
	# An earlier review of the job can continue (see the help): the plan of the sessions, after the question.
	$plan = Get-ReviewPlan
	if ($plan.Continue -eq 'resume' -and $plan.Earlier.Run.name) { $title = [string]$plan.Earlier.Run.name } elseif ($plan.Round -gt 1) { $title = "$title #$($plan.Round)" }
	# A deep review: with -Deep, and a deep review that continues in its sessions stays deep. A new round is deep only
	# with -Deep. Its title ends with the mark, also when -Deep makes a review that continues deep.
	$deepReview = [bool]$Deep -or ($plan.Continue -eq 'resume' -and [bool]$plan.Earlier.Run.deep)
	if ($deepReview) {
		if ($title -notmatch '\(deep\)$') { $title = "$title (deep)" }
		Write-Host "A deep review: Codex with $codexAgentModel ($codexAgentEffort), and Claude with $deepReviewClaudeModel ($deepReviewClaudeEffort)$(if (-not $Deep) { ', as that review started' })." -ForegroundColor Cyan
	}
	# The name of each session, in one line.
	$sessionName = ($title -replace '\p{Cc}', ' ').Trim()
	$claudeSession = if ($plan.Claude.Start -eq 'resume') { $plan.Claude.Session } else { [guid]::NewGuid().ToString() }
	# Codex on the left and Claude on the right, or PowerShell sessions in the current folder without a pull request. The
	# answers to questions need no pull request: the agents start in the current folder, and answer in the notes of the task.
	if ($pullRequests.Count -or $Questions) {
		$left = Get-AgentPane 'Codex'
		$right = Get-AgentPane 'Claude'
		if ($right.Command) { Grant-ClaudeFolderTrust $right.Folder 'AspectReview' }
	} else {
		$left = @{ Folder = $directory; Notice = 'AspectReview found no pull request to review.' }
		$right = $left
	}
	# An agent waits for its start file (see New-PaneArguments): the prompt takes some time.
	# A tab that was closed early can leave its temp files: remove those of earlier days. Remove the lock files of the
	# tasks only 30 days after their last run. A run that opens a lock file while it is removed can stop. An open lock
	# file stays.
	Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -Filter 'aspect-review-*' -File -ErrorAction SilentlyContinue |
		Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays($(if ($_.Extension -eq '.lock') { -30 } else { -1 })) } | Remove-Item -ErrorAction SilentlyContinue
	$startName = Join-Path ([IO.Path]::GetTempPath()) "aspect-review-$([guid]::NewGuid().ToString('N'))"
	$leftStart = if ($left.Command) { "$startName.left" }
	$rightStart = if ($right.Command) { "$startName.right" }
	$promptRequest = $null
	$gemini = $null
	if ($leftStart -or $rightStart) {
		# The folder of the job, or of the task without a job, holds Context\ of GetContext, the copies of GetPR, and
		# Review\, where this review gets a folder of its own: the agents exchange their results there.
		$jobFolder = $null
		$runFolder = $null
		if ($plan.Continue -eq 'resume') {
			# The review continues in its folder.
			$runFolder = $plan.Earlier.Folder
			$jobFolder = Split-Path -Parent (Split-Path -Parent $runFolder)
		} else {
			try {
				$jobFolder = Get-JobFolder $jobNumber $jobTitle
				$runName = ConvertTo-JobFolderName (Get-Date).ToString('yyyyMMdd-HHmm') ($kinds -join ' ')
				$runFolder = Join-Path $jobFolder "Review\$runName"
				for ($copy = 2; Test-Path -LiteralPath $runFolder; $copy++) { $runFolder = Join-Path $jobFolder "Review\$runName-$copy" }
				$null = New-Item -ItemType Directory -Path $runFolder
			} catch {
				Write-Warning "AspectReview could not make the folder of the review: $($_.Exception.Message) The agents exchange their results as the protocol of the review exchange says."
				$runFolder = $null
			}
		}
		$earlier = $plan.Earlier
		# The third review of Gemini: only in a new review of both agents, without -Questions, with agy and the role review
		# on. The agents check its findings in their exchange. Its quota is read later, before Gemini starts
		# (Common\GeminiReview.ps1).
		$gemini = if ($runFolder -and $leftStart -and $rightStart -and -not $Questions -and -not $plan.Continue) { try { if (Find-AgyProgram) { Get-GeminiRole 'review' } } catch { $null } }
		$request = [ordered]@{
			template = $template
			mode = $(if ($byLinks) { 'pr' } elseif ($Questions) { 'questions' } elseif ($Code) { 'code' } else { 'aspect' })
			job = $job
			task = $taskId
			pullRequests = @($pullRequests | ForEach-Object { [string]$_.url })
			# With -Code, the pull requests of the task for information, from GetReviewTaskPR: the builder finds them for an
			# aspect review.
			otherPullRequests = @(if ($byTask -and -not $byLinks) { @($found.otherPullRequests) | ForEach-Object { [string]$_.url } | Where-Object { $_ } })
			# The aspects of the pull requests under review: an aspect review without a pull request has nothing to review.
			aspects = @($pullRequests | ForEach-Object { $_.aspects } | Where-Object { $_ } | Select-Object -Unique)
			# The aspect reviews with a pull request under review, for the files of their data in the message: the aspect,
			# its link and target, its pull requests and where they come from (pullRequestSource), and its files.
			aspectReviews = @($aspectReviews | Where-Object { $_.aspectReview -and @($_.pullRequests).Count } | ForEach-Object {
				[ordered]@{
					aspect = ConvertTo-PaveText $_.aspect; link = [string]$_.aspectReview; target = ConvertTo-PaveText $_.target
					pullRequests = @($_.pullRequests | ForEach-Object { [string]$_.url } | Where-Object { $_ }); source = ConvertTo-PaveText $_.pullRequestSource
					files = @($_.files | Where-Object { $_ -and $_.path } | ForEach-Object { [ordered]@{ path = [string]$_.path; status = [string]$_.status; checkedIn = [bool]$_.checkedIn } })
				}
			})
			name = $sessionName
			kinds = @($kinds)
			taskType = $taskType
			workflow = $taskWorkflow
			jobFolder = $jobFolder
			runFolder = $runFolder
			agentFolder = $agentFolder
			scriptsRoot = $PSScriptRoot
			pwsh = $pwsh
			round = $plan.Round
			continue = $plan.Continue
			# A deep review: run.json keeps it for a later run that continues the review, and for ResumeAgent.
			deep = $deepReview
			previous = $(if ($earlier) {
				[ordered]@{
					folder = $earlier.Folder; createdAt = $earlier.Run.createdAt; task = $earlier.Run.task; round = $(if ($earlier.Run.round -gt 0) { [int]$earlier.Run.round } else { 1 })
					relation = $earlier.Relation; finished = $earlier.Finished
					pullRequests = @($earlier.Run.pullRequests | ForEach-Object { [ordered]@{ url = $_.url; head = $_.head } })
				}
			})
			gemini = $gemini
			geminiTemplate = Join-Path $PSScriptRoot 'Prompts\Gemini review.md'
			geminiSchema = Join-Path $PSScriptRoot 'Prompts\Gemini review.schema.json'
			repeatTemplate = Join-Path $PSScriptRoot 'Prompts\Repeat review.md'
			continueTemplate = Join-Path $PSScriptRoot "Prompts\$(if ($Questions) { 'Continue questions' } else { 'Continue review' }).md"
			targets = @(
				if ($leftStart) {
					[ordered]@{
						file = $leftStart; agent = 'Codex'; partner = $(if ($rightStart) { 'Claude' }); start = $plan.Codex.Start
						session = $(if ($plan.Codex.Start -eq 'resume') { $plan.Codex.Session }); forkFrom = $(if ($plan.Codex.Start -eq 'fork') { $plan.Codex.Session })
					}
				}
				if ($rightStart) {
					[ordered]@{
						file = $rightStart; agent = 'Claude'; partner = $(if ($leftStart) { 'Codex' }); start = $plan.Claude.Start
						session = $claudeSession; forkFrom = $(if ($plan.Claude.Start -eq 'fork') { $plan.Claude.Session })
					}
				}
			)
		}
		$promptRequest = "$startName.request.json"
		[IO.File]::WriteAllText($promptRequest, (ConvertTo-Json -InputObject $request -Depth 5), [Text.UTF8Encoding]::new($false))
	}
	$data = [ordered]@{
		title = $title
		tabColor = $tabColor
		# The last line tells whether each agent works or waits for you (Common\PaneState.ps1). Without agents or without the
		# folder of the review, the pane does not know the sessions: no line State.
		# The lines Result and Keys (shown as Action) show the results of the agents and the buttons of FinishReview
		# (Common\ReviewResult.ps1), or with -Questions the answers and the buttons of FinishAnswers (Common\AnswerResult.ps1).
		lines = @(@($lines) + @(if (($leftStart -or $rightStart) -and $runFolder) {
			[ordered]@{ label = 'State'; links = @(); note = 'The agents start.'; warn = $false }
			[ordered]@{ label = $(if ($Questions) { 'Answers' } else { 'Result' }); links = @(); note = $(if ($Questions) { 'The agents write their answers at the end of the exchange.' } else { 'The agents write their results at the end of the review.' }); warn = $false }
			# The review that continues in its folder shows its third review too: the check of the results still asks for it.
			if ($gemini -or ($plan.Continue -eq 'resume' -and -not $Questions -and (Test-Path -LiteralPath (Join-Path $runFolder 'Gemini.json')))) {
				[ordered]@{ label = 'Gemini'; links = @(); note = 'Gemini reviews the same pull requests alone.'; warn = $false }
			}
			[ordered]@{ label = 'Keys'; links = @(); note = 'The buttons of the actions show here.'; warn = $false }
		}))
		terminal = $terminal
		pwsh = $pwsh
		# The headers of the panes in Rex: a pane without an agent shows only a notice.
		leftLabel = $(if ($left.Command) { 'Codex' })
		rightLabel = $(if ($right.Command) { 'Claude' })
		leftArguments = New-PaneArguments $left.Folder $left.Command $left.Notice $leftStart -Session $left.Session
		rightArguments = New-PaneArguments $right.Folder $right.Command $right.Notice $rightStart
		startFiles = @($leftStart, $rightStart | Where-Object { $_ })
		promptRequest = $promptRequest
		here = [bool]$Here
		# Its run.json gives the sessions and the exchange files for the line State.
		runFolder = $(if ($leftStart -or $rightStart) { $runFolder })
		# The actions of the top pane: of a review (FinishReview), or of the answers to questions (FinishAnswers).
		mode = $(if ($Questions) { 'questions' } else { 'review' })
		# The run for rboard, which shows its state on the card of the task, or on the cards of the job (Common\RunState.ps1).
		job = $(if ("$job" -match '^(?:WI|CS|PRJ)\d+$') { [string]$job })
		task = $(if ($taskId) { ([string]$taskId).ToLowerInvariant() })
	}
	$dataFile = Join-Path ([IO.Path]::GetTempPath()) "aspect-review-$([guid]::NewGuid().ToString('N')).json"
	[IO.File]::WriteAllText($dataFile, (ConvertTo-Json -InputObject $data -Depth 5), [Text.UTF8Encoding]::new($false))
	$pane = Join-Path $PSScriptRoot 'Common\AspectReviewPane.ps1'
	# A tab without agents, such as without a pull request, runs no review: it does not keep the lock files of the task.
	if (-not ($leftStart -or $rightStart)) { Close-TaskLocks }
	if ($Here) {
		# This pane becomes the top pane of the review and divides this tab. The pane runs until the tab closes.
		& $pwsh -NoLogo -NoProfile -File $pane -DataFile $dataFile
		exit $LASTEXITCODE
	}
	$ErrorActionPreference = 'Continue'
	$null = Open-TerminalTab -Terminal $terminal -Title $title -TabColor $data.tabColor -Directory $directory -Command $pwsh, '-NoLogo', '-NoProfile', '-File', $pane, '-DataFile', $dataFile
	$exitCode = $LASTEXITCODE
	$ErrorActionPreference = 'Stop'
	if ($exitCode) {
		Remove-Item -LiteralPath $dataFile -ErrorAction SilentlyContinue
		if ($promptRequest) { Remove-Item -LiteralPath $promptRequest -ErrorAction SilentlyContinue }
		throw "$(Split-Path $terminal -Leaf) did not open the tab (exit code $exitCode)."
	}
	exit 0
} finally {
	Close-TaskLocks
}
