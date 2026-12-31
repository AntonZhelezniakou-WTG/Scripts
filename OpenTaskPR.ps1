<#
.SYNOPSIS
Opens the pull requests of an ediProd task in the browser.

.DESCRIPTION
OpenTaskPR finds the pull requests of an ediProd task and opens each one in the browser:
  1. The pull requests of the task, as GetReviewTaskPR finds them: the links in the notes of the task, or else in the
     notes of the last completed SH0 task of its workflow, of the SH0 tasks of the workflow that are not completed, of
     the earlier closed tasks of the same type, or of the last completed SH0 task of its job. For an aspect review task (the type CBS, or "aspect review" in the title), the pull
     requests of its aspect reviews, as GetAspectTaskPR -AllAspects finds them, and when they have none, those of
     GetReviewTaskPR.
     The notes can give the pull requests of other jobs, such as earlier work on the same skill. OpenTaskPR reads the
     titles and the head branches of the pull requests of GetReviewTaskPR on GitHub, in one request for each result of
     GetReviewTaskPR: a pull request whose title or branch has job numbers of the kind of the job of the task (WI, CS,
     or PRJ), but not its number, does not count. A number of another kind does not tell, as a work item can fix an
     incident whose number names the pull request. A pull request without such a number, or that GitHub does not give,
     counts. When no pull request counts, GetReviewTaskPR goes on with the next notes of its sequence without them
     (-Ignore).
  2. When the task has none: the open pull requests on GitHub whose title or description has the number of the job of
     the task, such as WI01118777, without the pull requests of other jobs of step 1. OpenTaskPR searches the
     repositories of defaultOwner of Configuration\Paths.json.
  3. When GitHub has none either, or the search fails, but the notes gave pull requests of other jobs, such as of a
     related work item: OpenTaskPR shows them and asks which ones to open, also when they are 5 or fewer (-All opens
     them without the question; -NoOpen ends with exit code 1).
GetReviewTaskPR and GetAspectTaskPR run at the same time, so an aspect review task does not wait for two searches.
When GetReviewTaskPR cannot read the task, the pull requests of the aspect reviews still count.

OpenTaskPR opens 5 pull requests or fewer at once. When it finds more, it shows the list and asks which ones to open:
Enter opens all of them, numbers such as 1 3 or 2-4 open those, and n opens none. The keys that you press during the
search do not answer the question. When GetAspectTaskPR tells a problem of an aspect review task, such as an aspect
review without a pull request, or warns that the pull requests of an aspect review come from the submission, OpenTaskPR
shows it in yellow, and without -NoOpen in a console waits for a key at the end, so that you can read it. A task that is an aspect review task only by its title, and has no notes or no line of
DAT for an aspect review, shows no such problem.

rboard and board run OpenTaskPR for the selected task with this [[command]] table in ~\ediProd.toml:
  [[command]]
  name = "Open pull requests"
  run = "OpenTaskPR"
  args = ["{TaskKey}"]
  for = "Task"
  key = ["g", "п"]
Without mode, rboard gives its console to OpenTaskPR and comes back when OpenTaskPR ends. After a failure, rboard waits
for a key, so that you can read the message.

Exit codes:
  0    OpenTaskPR opened the pull requests, or wrote their links with -NoOpen. Also when you chose none of them.
  1    OpenTaskPR opened nothing: the argument is not valid, ediProd or GitHub could not return the data, the task and
       its job have no pull request, no answer came to the question which pull requests to open, or with -NoOpen the
       notes give only pull requests of other jobs.
  130  A search of OpenTaskPR ended with Ctrl+C. Ctrl+C stops OpenTaskPR and its searches at each step, also when
       OpenTaskPR then ends with another exit code.

OpenTaskPR only reads ediProd, Crikey, and GitHub. It uses the sign-in of the edi CLI for ediProd, the Windows sign-in
for Crikey, and the account of the GitHub CLI (gh) for the titles of the pull requests and the search on GitHub. When
ediProd does not accept the sign-in of the edi CLI, OpenTaskPR starts EdiLogin in its console once and searches again,
unless you give -NoLogin.

.PARAMETER Task
The ediProd task: its key (a GUID), or its ediProd link, which contains /ProcessTaskForJob/<key>.

.PARAMETER All
Opens all pull requests without the question, also more than 5.

.PARAMETER NoOpen
Writes the link of each pull request on its own line, and opens nothing. Messages go to stderr.

.PARAMETER NoLogin
Does not start EdiLogin when ediProd does not accept the sign-in of the edi CLI. OpenTaskPR stops with an error
instead.

.PARAMETER Help
Shows this help.

.EXAMPLE
OpenTaskPR e4ba4166-d286-4b49-92f8-52eb01cd03ac
Opens the pull requests of the task in the browser.

.EXAMPLE
OpenTaskPR e4ba4166-d286-4b49-92f8-52eb01cd03ac -NoOpen -NoLogin
Writes the links of the pull requests of the task, without a browser.
#>

#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0)]
	[string]$Task,
	[switch]$All,
	[switch]$NoOpen,
	[switch]$NoLogin,
	[Alias('h')]
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
# Typed in pwsh, OpenTaskPR runs in the session of the user, whose profile can change these; it expects the defaults.
Set-StrictMode -Off
# The exit codes of GetReviewTaskPR, GetAspectTaskPR, and EdiLogin are answers, not errors.
$PSNativeCommandUseErrorActionPreference = $false
. (Join-Path $PSScriptRoot 'Common\common.ps1')

# The run of GetAspectTaskPR at the same time as GetReviewTaskPR. The search ends or stops it, and the finally block of
# the search stops it after an error or Ctrl+C.
$aspectRun = $null

trap {
	# Ctrl+C stops the pipeline this way.
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 130 }
	Write-ErrorLine ("OpenTaskPR: $($_.Exception.Message)")
	exit 1
}

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	return
}

# More pull requests than this, and OpenTaskPR asks which ones to open.
$openAtOnce = 5
# The seconds that OpenTaskPR waits for GetAspectTaskPR after GetReviewTaskPR: Crikey can take 120 seconds for a request.
$aspectSeconds = 240
# The end of the advice of GetAspectTaskPR when the task has no notes or no line of DAT for an aspect review.
$noAspectLineAdvice = 'Give the task of an aspect review.'
# The milliseconds that a GetAspectTaskPR that OpenTaskPR does not need gets to end by itself and close its ediProd
# session, before OpenTaskPR stops it.
$aspectEndMilliseconds = 2000
# The text of the problems of the sign-in of the edi CLI in the errors of the scripts of Common\Pave.ps1.
$signInProblem = 'does not accept the sign-in of the edi CLI'
# The results of the search of GitHub that OpenTaskPR reads, at most.
$searchLimit = 100
# The runs of GetReviewTaskPR without the pull requests of other jobs, at most: its sequence has the task, the SH0 task
# of the workflow, 5 earlier tasks of the same type, or the SH0 task of the job, and each run goes on at least one of
# them.
$ignoreRounds = 8
# The seconds of the request of the titles of the pull requests: it takes less than 1 second, and without the titles
# all pull requests open.
$titleSeconds = 8
# A job number, such as WI01118777, CS01234567, or PRJ12345. Not more digits: a branch of a patch, such as
# qgl-patcher/DNZ/CW20260806/WI0115423699d3d34, puts digits of a commit right after the number.
$jobNumberPattern = '(?<![A-Za-z0-9])(?:WI|CS|PRJ)\d{5,8}(?!\d)'
# PowerShell 7 of this session, not Windows PowerShell: #Requires makes sure of the version.
$pwsh = (Get-Process -Id $PID).Path

# ---- Output ----

function Write-Info {
	param([string]$Message)
	$text = if ([Console]::IsErrorRedirected -or $env:NO_COLOR) { $Message } else { "$([char]27)[90m$Message$([char]27)[0m" }
	[Console]::Error.WriteLine($text)
}

function Write-Attention {
	param([string]$Message)
	$text = if ([Console]::IsErrorRedirected -or $env:NO_COLOR) { $Message } else { "$([char]27)[33m$Message$([char]27)[0m" }
	[Console]::Error.WriteLine($text)
}

# Opens a link in the browser. The tests replace it.
function Open-PullRequestPage {
	param([string]$Url)
	Open-UserItem $Url
}

# ---- Pull requests ----

# A title for the console: no control character of a title may change it. $null for an empty title.
function ConvertTo-ConsoleTitle {
	param([string]$Title)
	$text = ($Title -replace '[\x00-\x1f\x7f-\x9f]', ' ').Trim()
	if ($text) { $text }
}

# Adds a pull request to the list once: Url (without the rest of the link, such as /files), Name (Repository#Number),
# Title, or $null when the source does not give it, and Jobs, the job numbers of its title and branch (Read-PullRequestTitles).
function Add-PullRequest {
	param([System.Collections.Generic.List[object]]$List, [string]$Link, [string]$Title)
	$parts = ConvertTo-GitHubPullRequest $Link
	if (-not $parts) { return }
	if (@($List | Where-Object Url -EQ $parts.Url).Count) { return }
	$List.Add([pscustomobject]@{ Url = $parts.Url; Name = "$($parts.Repository)#$($parts.Number)"; Title = (ConvertTo-ConsoleTitle $Title); Jobs = @() })
}

# The job numbers in a text, in capital letters, each once.
function Get-JobNumbers {
	param([string]$Text)
	@([regex]::Matches($Text, $jobNumberPattern, 'IgnoreCase') | ForEach-Object { $_.Value.ToUpperInvariant() } | Select-Object -Unique)
}

# Reads the title and the head branch of each pull request of the list on GitHub, in one GraphQL request, and sets its
# Title and Jobs. A pull request that GitHub does not give, such as of a repository without access, keeps no Jobs: the
# others still get theirs. Returns the problem, or $null. A name of ConvertTo-GitHubPullRequest has no quote, so it goes
# into the query as it is.
function Read-PullRequestTitles {
	param([System.Collections.Generic.List[object]]$List)
	$fields = for ($i = 0; $i -lt $List.Count; $i++) {
		$parts = ConvertTo-GitHubPullRequest $List[$i].Url
		"p$($i): repository(owner: `"$($parts.Owner)`", name: `"$($parts.Repository)`") { pullRequest(number: $($parts.Number)) { title headRefName } }"
	}
	try {
		# The titles only help: a slow GitHub does not keep the pull requests long.
		$data = Invoke-GitHubApi @('graphql', '-f', "query=query { $($fields -join ' ') }") 'return the titles of the pull requests' -PartialData -TimeoutSeconds $titleSeconds
	} catch {
		return $_.Exception.Message
	}
	for ($i = 0; $i -lt $List.Count; $i++) {
		$node = $data.data."p$i".pullRequest
		if (-not $node) { continue }
		if (-not $List[$i].Title) { $List[$i].Title = ConvertTo-ConsoleTitle ([string]$node.title) }
		$List[$i].Jobs = @(Get-JobNumbers "$($node.title)`n$($node.headRefName)")
	}
	$null
}

# The pull requests of the list whose title or branch has job numbers of the kind of the job number (WI, CS, or PRJ),
# but not the job number. A number of another kind does not tell: a work item can fix an incident, whose number names
# the pull request, and can belong to a project.
function Get-OtherJobPullRequests {
	param([System.Collections.Generic.List[object]]$List, [string]$JobNumber)
	$kind = $JobNumber -replace '\d+$'
	@($List | Where-Object {
		$sameKind = @($_.Jobs | Where-Object { ($_ -replace '\d+$') -eq $kind })
		$sameKind.Count -and $sameKind -notcontains $JobNumber
	})
}

# A line of an error output without its colors.
function ConvertTo-PlainLine {
	param([string]$Line)
	($Line -replace '\x1b\[[0-9;]*m', '').Trim()
}

# The lines of the error output of a script that ran with 2>&1.
function Get-ErrorLines {
	param([object[]]$Output)
	@($Output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | ForEach-Object { ConvertTo-PlainLine "$_" } | Where-Object { $_ })
}

# The JSON in the output of a script that ran with 2>&1, or $null.
function Read-JsonOutput {
	param([object[]]$Output)
	$text = (@($Output | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" }) -join "`n").Trim()
	if (-not $text) { return $null }
	try { ConvertFrom-Json -InputObject $text -NoEnumerate } catch { $null }
}

# Waits for the run of GetAspectTaskPR. Returns { Records; Errors }: the records of the aspect reviews, or $null without
# the JSON, and the lines of its error output. The run stays in $aspectRun during the wait, so that Ctrl+C stops it.
function Complete-AspectRun {
	if (-not $script:aspectRun.Process.HasExited) { Write-Info 'OpenTaskPR: waiting for the aspect reviews...' }
	$result = Complete-Native $script:aspectRun -TimeoutSeconds $aspectSeconds
	$script:aspectRun = $null
	$text = [Text.Encoding]::UTF8.GetString($result.Bytes).Trim()
	$records = if ($text) { try { @(ConvertFrom-Json -InputObject $text -NoEnumerate) } catch { $null } }
	$errors = @($result.Error -split "`r?`n" | ForEach-Object { ConvertTo-PlainLine $_ } | Where-Object { $_ })
	# Complete-Native tells the timeout without the name of the program.
	if ($result.Code -eq -1) { $errors = @($errors | Where-Object { $_ -notmatch '^The program did not end in \d+ seconds\.$' }) + "GetAspectTaskPR did not end in $aspectSeconds seconds." }
	[pscustomobject]@{ Records = $records; Errors = $errors }
}

# Stops the run of GetAspectTaskPR. Without Now, it first gets a short time to end by itself and close its session.
function Stop-AspectRun {
	param([switch]$Now)
	$run = $script:aspectRun
	if (-not $run) { return }
	if ($Now -or -not $run.Process.WaitForExit($aspectEndMilliseconds)) { try { $run.Process.Kill($true) } catch { } }
	$run.Process.Dispose()
	$script:aspectRun = $null
}

# A message of a child script, with the advice for OpenTaskPR, not for the child.
function ConvertTo-OwnMessage {
	param([string]$Line)
	$Line = $Line -replace '\bthen run Get(?:Review|Aspect)TaskPR again\b', 'then run OpenTaskPR again' -replace '"Get(?:Review|Aspect)TaskPR -Help"', '"OpenTaskPR -Help"'
	# The links that OpenTaskPR gives to -Ignore are the pull requests of other jobs.
	$Line = $Line.Replace(' other than the ignored ones', ' of this job')
	# OpenTaskPR takes any task: the advice to give an aspect review task is not for it.
	$Line.Replace(" $noAspectLineAdvice", '')
}

# Runs GetReviewTaskPR without EdiLogin, without the pull requests of Ignore. Returns { Record; Errors }: its JSON record
# or $null, and the lines of its error output.
function Invoke-ReviewSearch {
	param([string[]]$Ignore)
	$arguments = @('-NoProfile', '-File', (Join-Path $PSScriptRoot 'GetReviewTaskPR.ps1'), $Task, '-Format', 'Json', '-NoLogin')
	# pwsh -File gives a parameter one value: the links go in one argument, separated by commas.
	if ($Ignore) { $arguments += '-Ignore', ($Ignore -join ',') }
	$output = @(& $pwsh @arguments 2>&1)
	if ($LASTEXITCODE -eq 130) { exit 130 }
	[pscustomobject]@{ Record = Read-JsonOutput $output; Errors = @(Get-ErrorLines $output) }
}

# Runs GetReviewTaskPR, and GetAspectTaskPR at the same time, both without EdiLogin: OpenTaskPR starts EdiLogin itself,
# so that its messages show in the console. Returns { Record; Errors; Aspect }: the JSON record of GetReviewTaskPR or
# $null, the lines of its error output, and the result of Complete-AspectRun for an aspect review task, or when
# GetReviewTaskPR gave no record (the task can still be an aspect review task), else $null.
function Invoke-TaskSearch {
	$script:aspectRun = Start-Native $pwsh @('-NoProfile', '-NonInteractive', '-File', (Join-Path $PSScriptRoot 'GetAspectTaskPR.ps1'), $Task, '-AllAspects', '-Format', 'Json', '-NoLogin')
	$review = Invoke-ReviewSearch
	$record = $review.Record
	$aspectTask = $record -and ($record.type -eq 'CBS' -or [string]$record.title -match '(?i)\baspect\s+review\b')
	$aspect = if ($aspectTask -or -not $record) { Complete-AspectRun } else { Stop-AspectRun }
	[pscustomobject]@{ Record = $record; Errors = $review.Errors; Aspect = $aspect }
}

# The open pull requests on GitHub whose title or description has the job number: the search of GitHub also finds a
# number in other words, so OpenTaskPR checks the texts. Returns { url; title }.
function Find-JobPullRequests {
	param([string]$JobNumber)
	$owner = [string](Get-PathsConfig).defaultOwner
	if ($owner -notmatch '^[A-Za-z0-9-]+$') { throw "defaultOwner of Configuration\Paths.json is not the name of a GitHub owner: '$owner'." }
	$query = "$JobNumber org:$owner is:pr is:open in:title,body"
	$found = Invoke-GitHubApi @('-X', 'GET', 'search/issues', '-f', "q=$query", '-f', "per_page=$searchLimit") "search the pull requests of $JobNumber"
	if ([int]$found.total_count -gt @($found.items).Count) { Write-Info "OpenTaskPR: GitHub found $($found.total_count) pull requests of $JobNumber; OpenTaskPR reads the first $(@($found.items).Count)." }
	$pattern = "(?<![A-Za-z0-9])$([regex]::Escape($JobNumber))(?![A-Za-z0-9])"
	foreach ($item in @($found.items)) {
		if ("$($item.title)`n$($item.body)" -notmatch $pattern) { continue }
		[pscustomobject]@{ url = [string]$item.html_url; title = [string]$item.title }
	}
}

# ---- The choice ----

# A line of the user, or $null when no line comes. With redirected input, the line comes from the input.
function Read-Choice {
	param([string]$Prompt)
	if ([Console]::IsInputRedirected) {
		[Console]::Out.Write("$($Prompt): ")
		return [Console]::In.ReadLine()
	}
	Read-Host $Prompt
}

# Asks which pull requests to open. Returns the chosen ones, or none.
function Select-PullRequests {
	param([object[]]$Items, [string]$Source)
	Write-Host "OpenTaskPR found $($Items.Count) pull request$(if ($Items.Count -ne 1) { 's' }) ($Source):"
	for ($i = 0; $i -lt $Items.Count; $i++) {
		Write-Host ('{0,3}  {1}{2}' -f ($i + 1), $Items[$i].Name, $(if ($Items[$i].Title) { "  $($Items[$i].Title)" }))
	}
	# The keys that came during the search, such as an Enter to see whether the search goes on, are no answer.
	if (-not [Console]::IsInputRedirected) { try { $Host.UI.RawUI.FlushInputBuffer() } catch { } }
	while ($true) {
		$answer = Read-Choice $(if ($Items.Count -eq 1) { 'Enter opens it, n opens none' } else { "Enter opens all $($Items.Count), numbers such as 1 3 or 2-4 open those, n opens none" })
		if ($null -eq $answer) { throw "No answer came to the question which pull requests to open: give -All, or run OpenTaskPR in a console." }
		$answer = $answer.Trim()
		if (-not $answer) { return $Items }
		# n, or its key in the Russian layout.
		if ($answer -match '^(?i:n|no|т)$') { return }
		$numbers = [System.Collections.Generic.List[int]]::new()
		$valid = $true
		foreach ($part in @($answer -split '[\s,;]+' | Where-Object { $_ })) {
			if ($part -notmatch '^(\d{1,3})(?:-(\d{1,3}))?$') { $valid = $false; break }
			$from = [int]$Matches[1]
			$to = if ($Matches[2]) { [int]$Matches[2] } else { $from }
			if ($from -lt 1 -or $to -gt $Items.Count -or $from -gt $to) { $valid = $false; break }
			foreach ($number in $from..$to) { if (-not $numbers.Contains($number)) { $numbers.Add($number) } }
		}
		if ($valid -and $numbers.Count) { return @($numbers | ForEach-Object { $Items[$_ - 1] }) }
		Write-Host "'$answer' is not a choice: give numbers from 1 to $($Items.Count)." -ForegroundColor Yellow
	}
}

# ---- Search ----

if (-not $Task.Trim()) { throw 'Give the task: its key or its ediProd link.' }

try {
	Write-Info 'OpenTaskPR: searching the pull requests of the task...'
	$search = Invoke-TaskSearch
	if (-not $search.Record -and -not $NoLogin -and ($search.Errors -join "`n") -match [regex]::Escape($signInProblem)) {
		Write-Attention "OpenTaskPR: ediProd $signInProblem. Starting EdiLogin."
		# EdiLogin shows its messages in the console; with redirected output, Invoke-EdiLoginProcess sends them to stderr,
		# so that the output of -NoOpen holds only the links.
		if (-not (Invoke-EdiLoginProcess)) { throw "EdiLogin did not complete the sign-in. Run 'edi login', then run OpenTaskPR again." }
		Write-Info 'OpenTaskPR: searching the pull requests of the task again...'
		$search = Invoke-TaskSearch
	}
	$record = $search.Record

	$pullRequests = [System.Collections.Generic.List[object]]::new()
	$source = $null
	# The problems of the aspect reviews, which OpenTaskPR shows in yellow and waits for a key after them.
	$aspectProblems = [System.Collections.Generic.List[string]]::new()
	if ($search.Aspect) {
		foreach ($aspectReview in @($search.Aspect.Records)) {
			foreach ($candidate in @($aspectReview.pullRequests)) { Add-PullRequest $pullRequests ([string]$candidate.url) ([string]$candidate.title) }
		}
		if ($pullRequests.Count) { $source = 'the aspect reviews of the task' }
		# Each problem once: GetAspectTaskPR writes the error of a record to its error output too. Without the record of
		# GetReviewTaskPR and without a pull request, the task is perhaps no aspect review task, and they are noise; so
		# are they for a task with an aspect review only in its title, such as "Address aspect review comments", and
		# without notes or a line of DAT. Other problems of such a task, such as a timeout, show.
		$titleOnly = $record -and $record.type -ne 'CBS' -and $null -eq $search.Aspect.Records -and
			($search.Aspect.Errors -join "`n").Contains($noAspectLineAdvice)
		if (($record -or $pullRequests.Count) -and -not $titleOnly) {
			foreach ($line in @($search.Aspect.Errors)) { $aspectProblems.Add((ConvertTo-OwnMessage $line)) }
			foreach ($text in @(@($search.Aspect.Records) | ForEach-Object { [string]$_.error } | Where-Object { $_ })) {
				if (-not @($aspectProblems | Where-Object { $_.Contains($text) }).Count) { $aspectProblems.Add($text) }
			}
			foreach ($line in $aspectProblems) { Write-Attention $line }
		}
	}

	$jobNumber = if ($record) { ([string]$record.job).Trim().ToUpperInvariant() }
	# The pull requests of other jobs that the notes give, which do not count, and the problem of a run of GetReviewTaskPR
	# without them that gave no record.
	$otherJobs = [System.Collections.Generic.List[object]]::new()
	$nextProblem = $null
	# Whether OpenTaskPR shows the pull requests of other jobs and asks, as the task and its job have no other.
	$offerOtherJobs = $false
	if (-not $pullRequests.Count -and $record) {
		for ($round = 1; $true; $round++) {
			foreach ($candidate in @($record.pullRequests)) { Add-PullRequest $pullRequests ([string]$candidate.url) $null }
			if (-not $pullRequests.Count -or $jobNumber -notmatch "^$jobNumberPattern$") { break }
			$problem = Read-PullRequestTitles $pullRequests
			if ($problem) {
				Write-Info "OpenTaskPR could not read the titles of the pull requests on GitHub, so it cannot leave out those of other jobs: $problem"
				break
			}
			$others = @(Get-OtherJobPullRequests $pullRequests $jobNumber)
			if (-not $others.Count) { break }
			foreach ($other in $others) {
				$otherJobs.Add($other)
				$null = $pullRequests.Remove($other)
			}
			Write-Info "OpenTaskPR: the pull requests of other jobs do not count: $(@($others | ForEach-Object { "$($_.Name) ($($_.Jobs -join ', '))" }) -join '; ')."
			if ($pullRequests.Count -or $round -ge $ignoreRounds) { break }
			Write-Info 'OpenTaskPR: searching the next notes without them...'
			$next = Invoke-ReviewSearch @($otherJobs | ForEach-Object { $_.Url })
			if (-not $next.Record) {
				$nextProblem = @($next.Errors | ForEach-Object { (ConvertTo-OwnMessage $_) -replace '^GetReviewTaskPR: ' }) -join ' '
				if (-not $nextProblem) { $nextProblem = 'GetReviewTaskPR gave no result and no message.' }
				break
			}
			$record = $next.Record
		}
		$source = switch ([string]$record.source) {
			'task' { 'the notes of the task' }
			'SH0' { 'the notes of the SH0 task' }
			'review' { 'the notes of an earlier task of the same type' }
			default { 'the task' }
		}
	}

	if (-not $pullRequests.Count) {
		if (-not $record) {
			# GetReviewTaskPR could not read the task: its messages tell why.
			foreach ($line in $search.Errors) { Write-ErrorLine (ConvertTo-OwnMessage $line) }
			if (-not $search.Errors.Count) { throw 'GetReviewTaskPR gave no result and no message.' }
			exit 1
		}
		$reason = if ($record.error) {
			ConvertTo-OwnMessage ([string]$record.error)
		} elseif ($nextProblem) {
			"The notes give only pull requests of other jobs, and the next notes could not be read: $nextProblem"
		} elseif ($otherJobs.Count) {
			'The notes give only pull requests of other jobs.'
		} else {
			'The task has no pull request.'
		}
		if ($jobNumber -notmatch '^(?:WI|CS|PRJ)\d{5,}$') { throw "$reason The task has no job to search for on GitHub." }
		Write-Info "OpenTaskPR: $reason Searching GitHub for the open pull requests of $jobNumber..."
		# The problem of the search on GitHub when the pull requests of other jobs are still there to choose.
		$searchProblem = $null
		# The pull requests of other jobs that the search found again.
		$searchSkipped = 0
		try {
			# A pull request of another job can name the job in its description: it stays out.
			foreach ($found in @(Find-JobPullRequests $jobNumber)) {
				if (@($otherJobs | Where-Object Url -EQ (ConvertTo-GitHubPullRequest $found.url).Url).Count) {
					$searchSkipped++
					continue
				}
				Add-PullRequest $pullRequests $found.url $found.title
			}
		} catch {
			if (-not $otherJobs.Count) { throw }
			$searchProblem = $_.Exception.Message
		}
		if ($pullRequests.Count) {
			$source = "the open pull requests of $jobNumber on GitHub"
		} elseif ($otherJobs.Count) {
			# Such as the pull requests of a related work item.
			foreach ($other in $otherJobs) { $pullRequests.Add($other) }
			$offerOtherJobs = $true
			$source = 'pull requests of other jobs in the notes'
		} else {
			throw "$reason GitHub has no open pull request of $jobNumber."
		}
	}
} finally {
	# After an error or Ctrl+C: the search has ended or stopped the run on its normal way.
	Stop-AspectRun -Now
}

# ---- Opening ----

$otherJobsNotice = "$(if ($searchProblem) { "OpenTaskPR could not search GitHub for the pull requests of $($jobNumber): $($searchProblem.TrimEnd('.'))." } elseif ($searchSkipped) { "OpenTaskPR found on GitHub only pull requests of other jobs that name $jobNumber." } else { "OpenTaskPR found no pull request of $jobNumber." }) The notes give only pull requests of other jobs: $(@($pullRequests | ForEach-Object { "$($_.Name) ($($_.Jobs -join ', '))" }) -join '; ')."
if ($NoOpen) {
	# The links of -NoOpen are the pull requests of the task: those of other jobs are no answer.
	if ($offerOtherJobs) {
		Write-ErrorLine $otherJobsNotice
		exit 1
	}
	Write-Info "OpenTaskPR: $($pullRequests.Count) pull request$(if ($pullRequests.Count -ne 1) { 's' }) ($source)."
	foreach ($pullRequest in $pullRequests) { $pullRequest.Url }
	exit 0
}

if ($offerOtherJobs) { Write-Attention $otherJobsNotice }
$chosen = if ($All -or ($pullRequests.Count -le $openAtOnce -and -not $offerOtherJobs)) { @($pullRequests) } else { @(Select-PullRequests @($pullRequests) $source) }
if ($chosen.Count) {
	foreach ($pullRequest in $chosen) { Open-PullRequestPage $pullRequest.Url }
	Write-Host "OpenTaskPR opened $($chosen.Count) pull request$(if ($chosen.Count -ne 1) { 's' }) ($source): $(@($chosen | ForEach-Object { $_.Name }) -join ', ')"
} else {
	Write-Host 'OpenTaskPR opened nothing.'
}
# rboard and board go back to their view at once after exit code 0: the problems of the aspect reviews stay until a key.
# Wait-JobCommandKey drops the keys of the search, and a modifier alone, such as the Alt of Alt+Tab, does not end it.
# Only in a console: with redirected output, nobody would see the request for a key.
if ($aspectProblems.Count -and -not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected) { Wait-JobCommandKey }
exit 0
