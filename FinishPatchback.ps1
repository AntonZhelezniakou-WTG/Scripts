<#
.SYNOPSIS
Finishes a manual patch of Patchback: pushes the patch branch, creates the pull request, and completes the ediProd task.

.DESCRIPTION
Patchback prepares the manual patch of a merged pull request to a release branch, for an ediProd task Manually Patch
<ring>. It writes patchback.json into the folder of the run, <job folder>\Patchback\<ring>_<commit>, and starts an agent
in the release worktree, on the patch branch. The agent commits the patch, writes the text of the pull request into
PR.md, and writes its result into Result.json:
  {"schema":1,"outcome":"ready"|"blocked","head":"<the commit at the tip of the patch branch>",
   "build":"passed"|"failed"|"not run","summary":"<short text>"}

FinishPatchback is the last action of the patch: the agent runs it after you confirm its plan. It shows the plan, and
after your answer it does these steps. It leaves out a step whose result is there already, so it can run again after a
problem:
  1. It pushes the patch branch to origin, without force. A branch on origin at another commit stops FinishPatchback
     before a change.
  2. It creates the pull request of the branch to the release branch, with the GitHub CLI (gh) and its account. The
     title is "<job> <first 7 characters of the master commit> <ring>", and the text is PR.md. When GitHub has an open
     pull request of the branch to the release branch, FinishPatchback uses it.
  3. It adds the link of the pull request to the notes of the open Code Review task (CBC) and Queue for DAT patchback
     task (CH1, CH2, CHG, or CH4) of the workflow of the task, each once. It reads these tasks from ediProd, not from
     patchback.json.
  4. It completes the Manually Patch task with the actual duration of -Minutes. It does not start the task: ediProd
     completes a working, suspended, or assigned task that has an assignee. When ediProd refuses the completion, the
     message gives its reason, and tells you to start the task. A task that needs the answer of a containment barrier
     stays open.
  5. It sets phase to finished and patchPullRequest to the link in patchback.json, and prints the link as the last
     line of its output.
A problem in step 3 or 4 does not stop the other steps: FinishPatchback then ends with exit code 1, and its message
tells what is done and what is left to do. FinishPatchback records each run in Finish.json in the folder, also after
an error. One FinishPatchback at a time runs for a folder (Finish.lock).

-Check checks the files of the run and the worktree, and changes nothing: the agent runs it after it writes
Result.json. The output is OK, or the problems, one line each:
  - patchback.json and Result.json are valid JSON with schema 1 and the values of their properties.
  - The outcome is ready: FinishPatchback cannot finish a blocked result.
  - The worktree is a checkout on the patch branch, without a cherry-pick, a revert, a merge, or a rebase in progress,
    and without changes of tracked files that are not committed.
  - head of Result.json is the commit of the worktree. That commit is not the base of patchback.json, and the base is
    its ancestor.
  - PR.md has text, and names each open patch pull request of the check-in that the patch replaces (otherPullRequests
    of patchback.json).
A build that did not pass (failed or not run) gives a line WARNING, also in the plan, and does not fail the check: you
decide whether the patch goes to the review like this. A patch whose changes no build reads (buildRequired false in
patchback.json, outside CargoWise) gives a line NOTE with the summary for the build "not run".

Exit codes:
  0    FinishPatchback finished the patch, showed the plan (-WhatIf), the check passed (-Check), or you answered no.
  1    The files or the worktree have a problem, or a step failed. The message tells what is done.
  130  Ctrl+C stopped FinishPatchback.

FinishPatchback uses the account of the GitHub CLI for GitHub, the sign-in of git for the push, and the token of the
edi CLI for ediProd. When ediProd does not accept the token, it starts EdiLogin once, unless you give -NoLogin.

.PARAMETER Folder
The folder of the run of Patchback: <job folder>\Patchback\<ring>_<commit>, with patchback.json, PR.md, and Result.json.

.PARAMETER Check
Only checks the files of the run and the worktree. FinishPatchback then changes nothing, and reads only the files and
the worktree.

.PARAMETER Yes
Does the plan without a question. With redirected input, such as in the shell of an agent, FinishPatchback needs it: it
takes no answer from the input. An agent gives it after the user confirms the plan of -WhatIf.

.PARAMETER Minutes
The actual duration of the Manually Patch task, in minutes. Default: 29.

.PARAMETER NoLogin
Does not start EdiLogin when ediProd does not accept the sign-in of the edi CLI.

.PARAMETER WhatIf
Reads GitHub and ediProd, and shows the plan. FinishPatchback then changes nothing.

.PARAMETER Help
Shows this help.

.EXAMPLE
FinishPatchback $folder -Check
Checks the files of the run and the worktree.

.EXAMPLE
FinishPatchback $folder -WhatIf -NoLogin
Shows the plan, without a browser sign-in.

.EXAMPLE
FinishPatchback $folder -Yes
Pushes the branch, creates the pull request, adds its link to the notes of the review and DAT tasks, and completes the
Manually Patch task with 29 minutes.
#>

#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false, SupportsShouldProcess)]
param(
	[Parameter(Position = 0)]
	[string]$Folder,
	[switch]$Check,
	[switch]$Yes,
	[ValidateRange(0, 1440)]
	[int]$Minutes = 29,
	[switch]$NoLogin,
	[Alias('h')]
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
# Typed in pwsh, FinishPatchback runs in the session of the user, whose profile can change this; it expects the default.
Set-StrictMode -Off
. (Join-Path $PSScriptRoot 'Common\common.ps1')

# The record of this run for Finish.json after an error, and the lock of the folder.
$recordOnError = $null
$lock = $null

# Ends FinishPatchback with the exit code. Typed in pwsh, the lock would else stay open in the session of the user.
function Exit-Finish {
	param([int]$Code)
	if ($lock) { $lock.Dispose(); $script:lock = $null }
	exit $Code
}

trap {
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException] -or $_.Exception -is [System.OperationCanceledException]) { Exit-Finish 130 }
	Write-ErrorLine ("FinishPatchback: $($_.Exception.Message)")
	# After the start of the plan, the record tells what the run did before the problem.
	if ($recordOnError) { try { $recordOnError.code = 1; $recordOnError.error = $_.Exception.Message; Add-FinishRecord $recordOnError } catch { } }
	Exit-Finish 1
}

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	return
}

$shaPattern = '^[0-9A-Fa-f]{40}$'
# The types of the tasks after the Manually Patch task that get the link of the pull request: the code review (CBC), and
# the queue for the DAT patchback to a ring (CH1, CH2, CHG, or CH4).
$followingTaskTypes = 'CBC', 'CH1', 'CH2', 'CHG', 'CH4'

# Runs a step after a change. A problem tells the changes before it.
function Invoke-Step {
	param([string]$Done, [scriptblock]$Step)
	try { & $Step } catch [System.Management.Automation.PipelineStoppedException] { throw } catch { throw "FinishPatchback $Done, but $($_.Exception.Message)" }
}

# Joins the changes for a message: "a", "a and b", or "a, b, and c".
function Join-Changes {
	param([string[]]$Changes)
	$items = @($Changes | Where-Object { $_ })
	if ($items.Count -le 2) { return $items -join ' and ' }
	"$($items[0..($items.Count - 2)] -join ', '), and $($items[-1])"
}

# Runs a change. After other changes, a problem tells them.
function Invoke-Change {
	param([string[]]$Done, [scriptblock]$Change)
	if (@($Done | Where-Object { $_ }).Count) { Invoke-Step (Join-Changes $Done) $Change } else { & $Change }
}

# A message as a sentence, with a period at its end when it has no end mark: another sentence follows it.
function Complete-Sentence {
	param([string]$Text)
	$text = "$Text".Trim()
	if ($text -match '[.!?]$') { $text } else { "$text." }
}

# ---- Files ----

# A JSON file of the folder of the run as a dictionary, in the order of the file. A file that is missing, is not valid, or
# has another schema adds a problem, and gives $null. Writer names who writes the file.
function Read-RunFile {
	param([string]$Name, [string]$Writer, [System.Collections.Generic.List[string]]$Problems)
	$path = Join-Path $Folder $Name
	if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { $Problems.Add("$Name is missing in $($Folder): $Writer writes it."); return $null }
	# -DateKind String: the times stay the texts that the file has.
	try { $data = [IO.File]::ReadAllText($path) | ConvertFrom-Json -AsHashtable -DateKind String } catch { $Problems.Add("$Name is not valid JSON: $(Get-FirstLine $_.Exception.Message)"); return $null }
	if ($data -isnot [System.Collections.IDictionary]) { $Problems.Add("$Name is not a JSON object."); return $null }
	if ("$($data.schema)" -ne '1') { $Problems.Add("$Name has the schema '$($data.schema)': FinishPatchback reads only the schema 1."); return $null }
	$data
}

# The entries of Finish.json in the folder of the run.
function Read-FinishRecords {
	$file = Join-Path $Folder 'Finish.json'
	if (-not (Test-Path -LiteralPath $file)) { return @() }
	# -DateKind String: the times stay the texts in UTC that FinishPatchback wrote.
	@(try { [IO.File]::ReadAllText($file) | ConvertFrom-Json -DateKind String } catch { @() }) | Where-Object { $_ }
}

# Adds an entry to Finish.json in the folder of the run.
function Add-FinishRecord {
	param([System.Collections.IDictionary]$Entry)
	$Entry.at = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
	Write-AgentFile (Join-Path $Folder 'Finish.json') (ConvertTo-Json -InputObject @(@(Read-FinishRecords) + [pscustomobject]$Entry) -Depth 8)
}

# Opens the lock file of the folder for this run alone. A program that opens the file only for a moment, such as a pane
# that looks whether FinishPatchback runs, does not stop the run: the open tries again for about a second. Throws when
# another process holds the file longer.
function Open-FinishLock {
	$path = Join-Path $Folder 'Finish.lock'
	for ($try = 1; ; $try++) {
		try { return [IO.File]::Open($path, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None) } catch [System.IO.IOException] {
			if ($try -ge 6) { throw }
			Start-Sleep -Milliseconds 200
		}
	}
}

# Marks the run as finished in patchback.json: phase, and patchPullRequest with the link of the pull request. The other
# properties stay as the file has them now. A file that has both already does not change.
function Set-RunFinished {
	param([string]$Url)
	$path = Join-Path $Folder 'patchback.json'
	$data = [IO.File]::ReadAllText($path) | ConvertFrom-Json -AsHashtable -DateKind String
	if ($data.phase -ceq 'finished' -and [string]$data.patchPullRequest -ceq $Url) { return }
	$data.phase = 'finished'
	$data.patchPullRequest = $Url
	Write-AgentFile $path (ConvertTo-Json -InputObject $data -Depth 12)
}

# ---- Git ----

$gitProgram = $null

# Runs git in a folder, without the optional locks of a command that only reads, such as status. Returns Code, Text (the
# output without the line ends at its end), and Error. git cannot ask for a password. A run that does not end in
# TimeoutSeconds stops, with the code -1.
function Invoke-FolderGit {
	param([string]$Directory, [string[]]$Arguments, [int]$TimeoutSeconds = 120)
	if (-not $script:gitProgram) { $script:gitProgram = Find-Program 'git' }
	if (-not $script:gitProgram) { throw 'git is not on PATH.' }
	$result = Invoke-Native $script:gitProgram (@('--no-optional-locks', '-C', $Directory) + $Arguments) -TimeoutSeconds $TimeoutSeconds
	[pscustomobject]@{ Code = $result.Code; Text = [Text.Encoding]::UTF8.GetString($result.Bytes).TrimEnd(); Error = $result.Error }
}

# The lines of the error output of git that tell the problem (error, fatal, or a rejected ref), or else its last line.
function Get-GitProblem {
	param([string]$Text)
	$lines = @($Text -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
	$told = @($lines | Where-Object { $_ -match '^(?:error|fatal|remote: error|!)' })
	if ($told.Count) { $told -join ' ' } elseif ($lines.Count) { $lines[-1] } else { 'git gave no message.' }
}

# The problems of the worktree for the end of the patch, one line each: the checkout, its branch, an operation in
# progress, changes that are not committed, and the commit against Head (of Result.json) and the base.
function Get-WorktreeProblems {
	param([System.Collections.IDictionary]$State, [string]$Head)
	$worktree = [string]$State.worktree
	$branch = [string]$State.branch
	$base = [string]$State.base
	if (-not (Test-Path -LiteralPath $worktree -PathType Container)) { return "The worktree $worktree of patchback.json does not exist." }
	$prefix = Invoke-FolderGit $worktree @('rev-parse', '--show-prefix')
	if ($prefix.Code -or $prefix.Text) { return "$worktree of patchback.json is not the folder of a checkout." }

	$current = Invoke-FolderGit $worktree @('symbolic-ref', '--quiet', '--short', 'HEAD')
	if ($current.Code) {
		"The worktree $worktree is on no branch (a detached HEAD): patchback.json has the patch branch $branch."
	} elseif ($current.Text -cne $branch) {
		"The worktree $worktree is on the branch $($current.Text), not on the patch branch $branch of patchback.json."
	}

	$gitFolder = Invoke-FolderGit $worktree @('rev-parse', '--absolute-git-dir')
	if ($gitFolder.Code -or -not $gitFolder.Text) { return "git could not find the Git folder of $($worktree): $(Get-GitProblem $gitFolder.Error)" }
	$marks = [ordered]@{ CHERRY_PICK_HEAD = 'a cherry-pick'; sequencer = 'a cherry-pick'; REVERT_HEAD = 'a revert'; MERGE_HEAD = 'a merge'; 'rebase-merge' = 'a rebase'; 'rebase-apply' = 'a rebase' }
	$running = @(foreach ($name in $marks.Keys) { if (Test-Path -LiteralPath (Join-Path $gitFolder.Text $name)) { $marks[$name] } }) | Select-Object -Unique
	if ($running) { "The worktree has $(@($running) -join ' and ') in progress: end it first (git status tells how)." }

	$status = Invoke-FolderGit $worktree @('status', '--porcelain', '--untracked-files=no')
	if ($status.Code) {
		"git could not read the status of $($worktree): $(Get-GitProblem $status.Error)"
	} elseif ($status.Text) {
		$changed = @($status.Text -split "`r?`n" | Where-Object { $_.Trim() } | ForEach-Object { $_.Substring([Math]::Min(3, $_.Length)) })
		"The worktree has $($changed.Count) tracked file$(if ($changed.Count -ne 1) { 's' }) with changes that are not committed: $(@($changed | Select-Object -First 5) -join ', ')$(if ($changed.Count -gt 5) { ', and more' }). Commit the changes of the patch, and undo the others, such as the version files that a QGL build writes."
	}

	$now = Invoke-FolderGit $worktree @('rev-parse', '--verify', '--quiet', 'HEAD^{commit}')
	if ($now.Code -or $now.Text -notmatch $shaPattern) { return "git could not read the commit of the worktree $worktree." }
	if ($Head -and $now.Text -ne $Head) { "Result.json has the head $Head, and the worktree is at $($now.Text): write the commit at the tip of the patch branch into head." }
	if ($now.Text -eq $base) {
		"The patch branch has no commit after the base $($base.Substring(0, 7)) of patchback.json: commit the patch."
	} else {
		$ancestor = Invoke-FolderGit $worktree @('merge-base', '--is-ancestor', $base, 'HEAD')
		if ($ancestor.Code -eq 1) {
			"The base $($base.Substring(0, 7)) of patchback.json is not an ancestor of the commit $($now.Text.Substring(0, 7)) of the worktree: the patch branch must start at the base."
		} elseif ($ancestor.Code) {
			"git could not compare the base $base of patchback.json with the commit of the worktree: $(Get-GitProblem $ancestor.Error)"
		}
	}
}

# Checks the files of the run and the worktree. Returns State (patchback.json), Result (Result.json), Problems, and
# Warnings. State and Result are $null when their file has a problem.
function Get-RunCheck {
	$problems = [System.Collections.Generic.List[string]]::new()
	$warnings = [System.Collections.Generic.List[string]]::new()
	$state = Read-RunFile 'patchback.json' 'Patchback' $problems
	$result = Read-RunFile 'Result.json' 'the agent of the patch' $problems
	if ($state) {
		$bad = @(
			if ([string]$state.job -notmatch '^(?:WI|CS|PRJ)\d{5,}$') { 'job' }
			if ([string]$state.task -notmatch "^$paveGuidPattern$") { 'task' }
			if ([string]$state.workflow -notmatch "^$paveGuidPattern$") { 'workflow' }
			if ([string]$state.ring -notmatch '^[A-Za-z0-9]+$') { 'ring' }
			if ([string]$state.repository -notmatch '^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$') { 'repository' }
			if (-not "$($state.release)".Trim()) { 'release' }
			if (-not "$($state.worktree)".Trim()) { 'worktree' }
			if (-not "$($state.branch)".Trim()) { 'branch' }
			if ([string]$state.base -notmatch $shaPattern) { 'base' }
			if ([string]$state.source.masterCommit -notmatch '^[0-9A-Fa-f]{7,40}$') { 'source.masterCommit' }
		)
		if ($bad.Count) {
			$problems.Add("patchback.json has no valid $($bad -join ', '): Patchback writes $(if ($bad.Count -eq 1) { 'it' } else { 'them' }).")
			$state = $null
		}
	}
	$ready = $false
	if ($result) {
		$outcome = [string]$result.outcome
		$summary = "$($result.summary)".Trim()
		if ($outcome -ceq 'blocked') {
			$problems.Add("Result.json has the outcome blocked: FinishPatchback cannot finish a blocked result.$(if ($summary) { " Its summary: $summary" })")
		} elseif ($outcome -cne 'ready') {
			$problems.Add("Result.json has the outcome '$outcome': it must be ready or blocked.")
		} else {
			$ready = $true
			if ([string]$result.head -notmatch $shaPattern) { $problems.Add('Result.json has no valid head: the 40 characters of the commit at the tip of the patch branch.') }
			$build = [string]$result.build
			# Patchback writes buildRequired false for a patch whose changes no build reads (Get-PatchbackBuildPlan) after the
			# cherry-pick. The commits of the agent can change more: the check reads the changes since the base again.
			$noBuild = $state -and $state.buildRequired -eq $false
			if ($build -ceq 'not run' -and $noBuild -and [string]$state.base -match $shaPattern) {
				try {
					$noBuild = -not (Get-PatchbackBuildPlan ([string]$state.worktree) @(Get-PatchbackChangedFiles ([string]$state.worktree) ([string]$state.base))).Required
				} catch {
					# The check of the worktree tells its problem.
				}
			}
			if ($build -ceq 'not run' -and $noBuild) {
				$warnings.Add("NOTE: the build did not run, and the patch does not need it. The reason is in the summary: $summary")
			} elseif ($build -cin 'failed', 'not run') {
				$warnings.Add("WARNING: the build of the result is '$build', not passed: you decide whether the patch goes to the review like this.")
			} elseif ($build -cne 'passed') {
				$problems.Add("Result.json has the build '$build': it must be passed, failed, or not run.")
			}
			if (-not $summary) { $problems.Add('Result.json has no summary: write a short text about the patch.') }
		}
	}
	if ($ready) {
		if ($state) {
			$head = if ([string]$result.head -match $shaPattern) { [string]$result.head }
			foreach ($problem in @(Get-WorktreeProblems $state $head)) { $problems.Add($problem) }
		}
		$body = Join-Path $Folder 'PR.md'
		if (-not (Test-Path -LiteralPath $body -PathType Leaf) -or -not [IO.File]::ReadAllText($body).Trim()) {
			$problems.Add("PR.md is missing or empty in $($Folder): write the text of the pull request into it.")
		} elseif ($state) {
			# The open patch pull requests of the check-in of other people or of DAT, which this patch replaces.
			$text = [IO.File]::ReadAllText($body)
			foreach ($url in @($state.otherPullRequests | Where-Object { $_ } | ForEach-Object { [string]$_.url })) {
				# A link of pull/12 must not match in pull/123.
				if ($text -notmatch "$([regex]::Escape($url))(?!\d)") { $problems.Add("PR.md does not name the open pull request $url, which this patch replaces: add the line 'Replaces $url'.") }
			}
		}
	}
	[pscustomobject]@{ State = $state; Result = $result; Problems = $problems; Warnings = $warnings }
}

# ---- GitHub ----

# Runs the GitHub CLI (gh) with the arguments, such as pr create. Returns the text of its output. A problem throws with
# the message of gh.
function Invoke-GitHubCli {
	param([string[]]$Arguments, [string]$What)
	$gh = Find-Program 'gh'
	if (-not $gh) { throw 'The GitHub CLI (gh) is not on PATH: https://cli.github.com' }
	$result = Invoke-Native $gh $Arguments -TimeoutSeconds 120
	if ($result.Code) {
		$message = Get-FirstLine $result.Error
		throw "GitHub did not $What$(if ($message) { ": $message" } else { '.' })"
	}
	[Text.Encoding]::UTF8.GetString($result.Bytes).Trim()
}

# The open pull request of the patch branch to the release branch: Url and Title, or $null.
function Find-OpenPullRequest {
	param([System.Collections.IDictionary]$State)
	$text = Invoke-GitHubCli @('pr', 'list', '--repo', [string]$State.repository, '--head', [string]$State.branch, '--base', [string]$State.release, '--state', 'open', '--json', 'number,url,title') "return the open pull requests of the branch $($State.branch)"
	$found = @(if ($text) { $text | ConvertFrom-Json }) | Where-Object { $_.url } | Select-Object -First 1
	if ($found) { [pscustomobject]@{ Url = [string]$found.url; Title = ConvertTo-PaveText $found.title } }
}

# The pull request of an earlier run of this patch: patchPullRequest of a finished patchback.json, or else of the last
# record of Finish.json for this head that has one. $null without one. A record at another head is of an earlier patch
# of the folder, such as before Patchback prepared the patch again: it does not count.
function Get-RecordedPullRequest {
	param([System.Collections.IDictionary]$State, [string]$Head)
	if ($State.phase -ceq 'finished' -and $State.patchPullRequest) { return [string]$State.patchPullRequest }
	@(Read-FinishRecords | Where-Object { $_.pullRequest -and [string]$_.head -eq $Head } | ForEach-Object { [string]$_.pullRequest }) | Select-Object -Last 1
}

# The commit of the patch branch on origin, or $null when origin does not have the branch.
function Get-RemoteHead {
	param([System.Collections.IDictionary]$State)
	$ref = "refs/heads/$($State.branch)"
	$result = Invoke-FolderGit ([string]$State.worktree) @('ls-remote', '--heads', 'origin', $ref)
	if ($result.Code) { throw "git could not read the branches of origin: $(Get-GitProblem $result.Error)" }
	foreach ($line in ($result.Text -split "`r?`n")) {
		# The pattern of ls-remote also finds a longer name that ends with this one.
		if ($line -match '^([0-9A-Fa-f]{40})\s+(\S.*)$' -and $Matches[2] -ceq $ref) { return $Matches[1].ToLowerInvariant() }
	}
	$null
}

# The plan of GitHub: Login (the account of gh), PullRequest (the open pull request of the branch, or $null for a new
# one), Recorded (PullRequest is of an earlier run and is not open now: no push, and no new pull request), and Push
# (origin does not have the branch). Stops when origin has the branch at another commit than Head.
function Get-GitHubPlan {
	param([System.Collections.IDictionary]$State, [string]$Head)
	$login = [string](Get-GitHubLogin)
	$open = Find-OpenPullRequest $State
	$recorded = if (-not $open) { Get-RecordedPullRequest $State $Head }
	if ($recorded) {
		# Merged or closed: a new push would bring a deleted branch back, and a new pull request would be a second one.
		return [pscustomobject]@{ Login = $login; PullRequest = [pscustomobject]@{ Url = $recorded; Title = $null }; Recorded = $true; Push = $false }
	}
	$remote = Get-RemoteHead $State
	if ($remote -and $remote -ne $Head) {
		throw "origin has the branch $($State.branch) at the commit $($remote.Substring(0, 7)), and the patch is at $($Head.Substring(0, 7)): FinishPatchback does not force a push. Examine the branch on origin."
	}
	[pscustomobject]@{ Login = $login; PullRequest = $open; Recorded = $false; Push = -not $remote }
}

# Pushes the patch branch to origin, without force.
function Push-PatchBranch {
	param([System.Collections.IDictionary]$State)
	$result = Invoke-FolderGit ([string]$State.worktree) @('push', '-u', 'origin', [string]$State.branch) -TimeoutSeconds 900
	if ($result.Code) { throw "git did not push the branch $($State.branch) to origin (exit code $($result.Code)): $(Get-GitProblem $result.Error)" }
}

# Creates the pull request of the patch branch to the release branch, with the text of PR.md, not as a draft. Returns its
# link.
function New-PatchPullRequest {
	param([System.Collections.IDictionary]$State, [string]$Title)
	$arguments = @('pr', 'create', '--repo', [string]$State.repository, '--base', [string]$State.release, '--head', [string]$State.branch, '--title', $Title, '--body-file', (Join-Path $Folder 'PR.md'))
	$output = Invoke-GitHubCli $arguments "create the pull request of the branch $($State.branch)"
	$url = @(Get-PullRequestLinks $output | ForEach-Object { $_.url }) | Select-Object -Last 1
	# gh printed no link: GitHub tells whether it has the pull request.
	if (-not $url) { $url = (Find-OpenPullRequest $State).Url }
	if (-not $url) { throw "gh did not print the link of the new pull request of the branch $($State.branch). Find the pull request on GitHub, and run FinishPatchback again." }
	[string]$url
}

# ---- ediProd ----

# The state of ediProd for the patch: Task (the Manually Patch task), Barrier (the task needs the answer of a containment
# barrier, so FinishPatchback does not complete it), and Following (the open review and DAT tasks of the workflow of the
# task, each with HasLink: its notes have the link of the pull request). Stops when ediProd has no such task, or the
# task is cancelled.
function Get-EdiProdPlan {
	param([object]$Session, [System.Collections.IDictionary]$State, [string]$Url)
	$taskId = ([string]$State.task).ToLowerInvariant()
	$task = Get-PaveReviewTask $Session $taskId
	if (-not $task) { throw "ediProd has no task $taskId." }
	if ($task.P9_Status -eq 'CAN') { throw "The task $(Format-PaveTask $task) is cancelled: FinishPatchback cannot complete it." }
	$barrier = $false
	if ($task.P9_Status -ne 'CLS') {
		# A problem of the check does not stop the plan: the completion tells it.
		$barrier = try { [bool](Get-PaveTaskCompletionCheck $Session $taskId).isContainmentBarrierAnswerRequired } catch [System.UnauthorizedAccessException] { throw } catch { $false }
	}
	# The tasks of the workflow now: the list of patchback.json can be old, such as after an iteration of the review.
	$workflow = if ($task.P9_FH_ProcessHeader) { [string]$task.P9_FH_ProcessHeader } else { [string]$State.workflow }
	$open = @(Get-PaveWorkflowTasks $Session $workflow | Where-Object { $_.P9_Type -in $followingTaskTypes -and $_.P9_Status -notin 'CLS', 'CAN' -and [string]$_.P9_PK -ne $taskId })
	$following = @(foreach ($item in $open) {
		[pscustomobject]@{ Task = $item; HasLink = [bool]($Url -and (Test-PaveTaskNotesLink $Session ([string]$item.P9_PK) $Url)) }
	})
	[pscustomobject]@{ Task = $task; Barrier = $barrier; Following = $following }
}

# Opens a session of ediProd, runs the body with it, and closes it.
function Use-EdiProdSession {
	param([scriptblock]$Body)
	$session = Open-PaveTaskSession -Command 'FinishPatchback' -NoLogin:$NoLogin
	try { & $Body $session } finally { Close-GlowSession $session }
}

# ---- The plan ----

function Show-Plan {
	param([object]$GitHub, [object]$EdiProd)
	Write-Host 'Plan:' -ForegroundColor Cyan
	if ($GitHub.Recorded) {
		Write-Host "  - GitHub, as $($GitHub.Login): the pull request $($GitHub.PullRequest.Url) of an earlier run is not open now (merged or closed): no push, and no new pull request."
	} else {
		$push = if ($GitHub.Push) { "push the branch $branch to origin, at the commit $shortHead" } else { "the branch $branch is already on origin at this head ($shortHead): no push" }
		Write-Host "  - GitHub, as $($GitHub.Login): $push."
		if ($GitHub.PullRequest) {
			Write-Host "  - Pull request: $($GitHub.PullRequest.Url) ($($GitHub.PullRequest.Title)) of the branch to $release is open: FinishPatchback uses it, and creates no pull request."
		} else {
			Write-Host "  - Pull request: create ""$title"" to $release in $repository, with the text of PR.md."
		}
	}
	$task = $EdiProd.Task
	if ($task.P9_Status -eq 'CLS') {
		Write-Host "  - ediProd: the task $(Format-PaveTask $task) is already closed: no change."
	} elseif ($EdiProd.Barrier) {
		Write-Host "  - ediProd: the task $(Format-PaveTask $task) needs the answer of a containment barrier: FinishPatchback does not complete it, and ends with exit code 1 after the other steps. Complete the task in ediProd." -ForegroundColor Yellow
	} else {
		# TryComplete of the TaskLifecycleService of PAVE.Service in CargoWise: a working, suspended, or assigned task that
		# has an assignee or a group.
		$doubt = @(
			if ($task.P9_Status -notin 'WRK', 'SUS', 'ASN') { "the status $($task.P9_Status)" }
			if (-not $task.P9_GS_NKAssignedStaffMember) { 'no assignee' }
		) -join ' and '
		$advice = if ($doubt) { " The task has $($doubt): ediProd can refuse the completion of a task that is not working, suspended, or assigned, or that has no assignee. Then start the task (TakeTask $taskId -Start), and run FinishPatchback again." }
		Write-Host "  - ediProd: complete the task $(Format-PaveTask $task) with the actual duration of $Minutes minutes.$advice"
	}
	if (-not $EdiProd.Following.Count) {
		Write-Host "  - ediProd: the workflow of the task has no open Code Review (CBC) or Queue for DAT patchback ($($followingTaskTypes[1..4] -join ', ')) task: no task gets the link of the pull request." -ForegroundColor Yellow
	}
	foreach ($item in $EdiProd.Following) {
		if ($item.HasLink) {
			Write-Host "  - ediProd: the notes of the task $(Format-PaveTask $item.Task) have the link of the pull request already: no change."
		} else {
			Write-Host "  - ediProd: add the link of the pull request to the notes of the task $(Format-PaveTask $item.Task)."
		}
	}
}

# Asks before the changes of GitHub and ediProd. With redirected input, such as of an agent, nobody can answer: the run
# needs -Yes, which the agent gives after the user confirmed the plan.
function Confirm-FinishPlan {
	if ($Yes) { return $true }
	if ([Console]::IsInputRedirected) { throw 'Nobody can answer the question with redirected input: show the plan (-WhatIf) to the user, and give -Yes after the user confirms it.' }
	Read-AgentYesNo 'Run it?' $true
}

# ---- Main ----

if (-not $Folder) { throw 'Give the folder of a run of Patchback: <job folder>\Patchback\<ring>_<commit>. Run "FinishPatchback -Help" for help.' }
if (-not (Test-Path -LiteralPath $Folder -PathType Container)) { throw "The folder $Folder does not exist: give the folder of a run of Patchback." }
$Folder = (Resolve-Path -LiteralPath $Folder).ProviderPath.TrimEnd('\', '/')

$run = Get-RunCheck
if ($Check) {
	foreach ($warning in $run.Warnings) { Write-Host $warning -ForegroundColor Yellow }
	if ($run.Problems.Count) {
		foreach ($problem in $run.Problems) { Write-Host $problem -ForegroundColor Red }
		Exit-Finish 1
	}
	Write-Host 'OK' -ForegroundColor Green
	Exit-Finish 0
}
if ($run.Problems.Count) { throw "The run has $($run.Problems.Count) problem$(if ($run.Problems.Count -ne 1) { 's' }); FinishPatchback changed nothing (FinishPatchback -Check lists them): $($run.Problems -join ' ')" }

$state = $run.State
$result = $run.Result
$head = ([string]$result.head).ToLowerInvariant()
$shortHead = $head.Substring(0, 7)
$branch = [string]$state.branch
$release = [string]$state.release
$repository = [string]$state.repository
$taskId = ([string]$state.task).ToLowerInvariant()
$title = "$($state.job) $(([string]$state.source.masterCommit).Substring(0, 7)) $($state.ring)"

# One FinishPatchback at a time for a folder: two runs do not create two pull requests. A run that the lock stops leaves
# no record: the run that holds the lock writes Finish.json. -WhatIf changes nothing, and needs no lock.
$record = [ordered]@{ stage = 'plan'; code = $null; head = $head; minutes = $Minutes; pullRequest = $null; pushed = $false; created = $false; notes = @(); task = $null }
if (-not $WhatIfPreference) {
	try { $lock = Open-FinishLock } catch { throw 'Another FinishPatchback runs for this folder: wait for its end.' }
	$recordOnError = $record
}

Write-Host "Patch: $title, of $(if ($state.source.url) { $state.source.url } else { "the commit $($state.source.masterCommit)" }) to $release, in $($state.worktree)." -ForegroundColor Cyan
Write-Host "Result: ready, the build $($result.build). $("$($result.summary)".Trim())"
foreach ($warning in $run.Warnings) { Write-Host $warning -ForegroundColor Yellow }
# The task of the patch is one for all the repositories of the check-in: Patchback patches one of them.
$others = @($state.otherRepositories | Where-Object { $_ })
if ($others.Count) { Write-Host "The check-in also changed $($others -join ', '): patch them yourself, because this completes the task." -ForegroundColor Yellow }

# The plan reads GitHub and ediProd, and changes nothing. A problem stops FinishPatchback before a change.
$gitHub = Get-GitHubPlan $state $head
$planUrl = if ($gitHub.PullRequest) { $gitHub.PullRequest.Url }
$ediProd = Use-EdiProdSession { param($session) Get-EdiProdPlan $session $state $planUrl }
Show-Plan $gitHub $ediProd
if ($WhatIfPreference) { Exit-Finish 0 }
# A run without an answer did nothing: it leaves no record.
$recordOnError = $null
if (-not (Confirm-FinishPlan)) {
	Write-Host 'FinishPatchback changed nothing.'
	Exit-Finish 0
}
$recordOnError = $record

# ---- The action ----

$record.stage = 'action'
if (-not $Yes) {
	# The time to read the plan can be long: the worktree again before the push.
	$problems = @(Get-WorktreeProblems $state $head)
	if ($problems.Count) { throw "The worktree changed while you read the plan; FinishPatchback changed nothing: $($problems -join ' ')" }
}

# GitHub first: after a problem in ediProd, FinishPatchback can run again.
$done = [System.Collections.Generic.List[string]]::new()
$linkTitle = $title
if ($gitHub.Recorded) {
	$url = [string]$gitHub.PullRequest.Url
	$done.Add("kept the pull request $url of an earlier run")
} else {
	if ($gitHub.Push) {
		Push-PatchBranch $state
		$record.pushed = $true
		$done.Add("pushed the branch $branch to origin")
		Write-Host "Pushed the branch $branch to origin." -ForegroundColor Green
	}
	if ($gitHub.PullRequest) {
		$url = [string]$gitHub.PullRequest.Url
		if ($gitHub.PullRequest.Title) { $linkTitle = [string]$gitHub.PullRequest.Title }
		$done.Add("kept the open pull request $url")
	} else {
		$url = Invoke-Change $done { New-PatchPullRequest $state $title }
		$record.created = $true
		$done.Add("created the pull request $url")
		Write-Host "Created the pull request $url." -ForegroundColor Green
	}
}
$record.pullRequest = $url

# ediProd. A problem of a step does not stop the other steps: the message at the end tells what is left to do.
$problems = [System.Collections.Generic.List[string]]::new()
$session = Invoke-Change $done { Open-PaveTaskSession -Command 'FinishPatchback' -NoLogin:$NoLogin }
try {
	# ediProd again, with the link of the pull request: the plan can be old, and a new pull request had no link in it.
	$ediProd = Invoke-Change $done { Get-EdiProdPlan $session $state $url }
	$added = @()
	foreach ($item in $ediProd.Following) {
		$name = Format-PaveTask $item.Task -OmitStatus
		$note = [ordered]@{ task = [string]$item.Task.P9_PK; type = [string]$item.Task.P9_Type; added = $false }
		try {
			if (-not $item.HasLink -and (Add-PaveTaskNotesLink $session ([string]$item.Task.P9_PK) $url $linkTitle)) {
				$note.added = $true
				$added += $name
				Write-Host "Added the link of the pull request to the notes of the task $name." -ForegroundColor Green
			} else {
				Write-Host "The notes of the task $name have the link of the pull request already."
			}
		} catch {
			$note.error = $_.Exception.Message
			$problems.Add("$(Complete-Sentence $_.Exception.Message) Add the link $url to the notes of the task $name in ediProd, or let the next run add it.")
		}
		$record.notes = @($record.notes) + $note
	}
	if ($added.Count) { $done.Add("added its link to the notes of $(Join-Changes $added)") }

	$task = $ediProd.Task
	$name = Format-PaveTask $task -OmitStatus
	$barrier = "The task $name needs the answer of a containment barrier, which FinishPatchback does not give: complete the task in ediProd."
	if ($task.P9_Status -eq 'CLS') {
		$record.task = 'closed before'
		Write-Host "The task $name is already closed."
	} elseif ($ediProd.Barrier) {
		$record.task = 'not completed'
		$problems.Add($barrier)
	} else {
		$record.task = 'not completed'
		try {
			Complete-PaveTask $session $taskId $Minutes
			# ediProd tells whether the task is closed now.
			$now = try { Get-PaveReviewTask $session $taskId } catch { $null }
			if ($now -and $now.P9_Status -ne 'CLS') {
				$problems.Add("ediProd accepted the completion of the task $name, but the task has the status $($now.P9_Status). Examine the task in ediProd.")
			} else {
				$record.task = 'completed'
				$done.Add("completed the task $name with $Minutes minutes")
				Write-Host "Completed the task $name with the actual duration of $Minutes minutes." -ForegroundColor Green
			}
		} catch {
			$message = $_.Exception.Message
			if ($message -match 'containment barrier') {
				# The check of the plan did not tell it, and the completion did.
				$problems.Add($barrier)
			} elseif ($task.P9_Status -ne 'WRK') {
				# FinishPatchback does not start a task: a start suspends the task that the user works on.
				$problems.Add("$(Complete-Sentence $message) The task $name has the status $($task.P9_Status), not WRK: when ediProd needs a task in work, start the task in ediProd (or run TakeTask $taskId -Start).")
			} else {
				$problems.Add("$(Complete-Sentence $message) Examine the task $name in ediProd.")
			}
		}
	}
} finally {
	Close-GlowSession $session
}
if ($problems.Count) {
	throw "FinishPatchback $(Join-Changes $done), but did not finish. $($problems -join ' ') Then run FinishPatchback again: it does only the steps that are left, and marks the run as finished."
}

Invoke-Change $done { Set-RunFinished $url }
$recordOnError = $null
$record.code = 0
Add-FinishRecord $record
Write-Host "Done: FinishPatchback $(Join-Changes $done)." -ForegroundColor Green
Write-Host $url
Exit-Finish 0
