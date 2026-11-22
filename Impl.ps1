<#
.SYNOPSIS
Divides the current terminal tab into panes in which Claude implements a task and Codex watches the implementation
and reviews it.

.DESCRIPTION
Run Impl in the worktree of the branch of the work. Impl shows the repository, the branch, and the folder, and asks
whether this is the right branch: with no, it stops. Then it asks:
  - The work item: its number, such as WI01234567, its key, or its ediProd link. Impl proposes the job number in the
    name of the branch: press Enter to take it. Enter - for a work without a work item.
  - The pull request: its link. Impl proposes the pull request of the branch. Enter - for a work without one.
  - The name of the task. Impl proposes the title of the work item or of the pull request.
  - The statement of the task, in the micro editor (or, without micro, in the console).
  - Whether the agents plan first. Impl does not ask this with -Plan.
When it knows the job (a work item, an incident, or a project) and the pull request, it starts GetContext and GetPR in
the background, so that the context is ready sooner.

The work gets a folder: with a job, Impl\<name> in the folder of the job in %TMP%\ediProd.WIs, next to Context\ of
GetContext; else %TMP%\Tasks\<name>. The name keeps the letters and digits of the name of the task. The folder
holds Task.md (the statement, with the links to the context of the job and to the copy of the pull request),
impl.json (the state of the work), the plans, the remarks of Codex, the replies of Claude, and the results of the
review passes in Review\. When a work with the name exists, Impl asks whether to continue it.

The tab: right after the questions, Impl divides the tab in which it runs. Its pane stays on the top: it waits for the
context and the Codex session, then shows the links of the work and gives you the shell again. Below it, Codex is on
the left and Claude on the right, both in the worktree; their panes wait until Impl gives them the prompts. When Impl
stops before that, the two panes show it and start no agent. Codex runs with the model gpt-6.2-astra and the reasoning
effort xhigh, not with the defaults of its settings. The phases of the work:
  1. Planning, when you choose it: each agent writes its own plan without the plan of the other. Then Claude merges
     them into Plan.md, and Codex agrees or objects until they agree. The implementation follows at once. With -Plan,
     your plan is Plan.md, and the work starts with the implementation.
  2. Implementation: Claude implements and sets a checkpoint after each logical step. A checkpoint is a snapshot of the
     working tree as a git commit object, without a branch and without a change of the index. Codex reviews the diff of
     each checkpoint and writes the important remarks. Hooks of the Claude session (claude --settings
     <folder>\claude-settings.json, Common\ImplHook.ps1) give Claude the remarks after each tool and keep Claude
     working until it replies to them.
  3. Review: in each pass, Codex and a subagent of Claude with a fresh context review the changes since the base of the
     branch. Claude fixes the findings and starts the next pass. The pass after a clean pass is a confirming pass: both
     look from another angle, such as the edge cases and a test for each rule of the task, and Codex does not rely on
     its conclusion of the clean pass. Each result ends with what the review checked. Two clean passes in a row end the
     work; after six passes without them, the agents stop and ask you. At the end, Claude proposes the commit, the
     push, and the pull request, and does them only after you confirm.
Common\ImplStep.ps1 holds the order of the phases: the agents call its steps, and it tells each agent its next action.
The first messages come from Prompts\Impl Claude.md and Prompts\Impl Codex.md, and the task of the subagent from
Prompts\Impl review.md.

To continue a work after its panes closed, give its folder, or the folder of the job: Impl then finds the works in its
Impl\ folder. The agents continue in their sessions with Prompts\Continue impl.md. A session that is missing starts
again with its whole first message.

The tab is orange (#FF8C00), or has the color "impl" of the [tabColors] table in ~\ediProd.toml.

Exit codes:
  0    Impl divided the tab and gave the agents their prompts.
  1    A value is not valid, you stopped Impl, or it could not divide the tab or prepare the work.
  130  Ctrl+C stopped Impl.

.PARAMETER Folder
The folder of a work to continue, or the folder of its job.

.PARAMETER WorkItem
The work item: its number, its key, or its ediProd link; or - for none. Impl then does not ask for it.

.PARAMETER PullRequest
The link of the pull request, or - for none. Impl then does not ask for it.

.PARAMETER Name
The name of the task. Impl then does not ask for it.

.PARAMETER Plan
A file with a plan of the implementation. It becomes Plan.md, and the agents do not plan.

.PARAMETER Statement
A file with the statement of the task. Impl then does not open the editor.

.PARAMETER ConfigFile
The settings file with the [tabColors] table. Default: ~\ediProd.toml.

.PARAMETER NoLogin
Does not start EdiLogin when ediProd does not accept the sign-in of the edi CLI.

.PARAMETER Help
Shows this help.

.EXAMPLE
Impl
Asks for the values and divides the current tab for a new work in the current branch.

.EXAMPLE
Impl -Plan .\plan.md
Divides the current tab for a work that starts with the implementation of the plan.

.EXAMPLE
Impl C:\Users\me\AppData\Local\Temp\ediProd.WIs\WI01234567_Name\Impl\Fix_the_query
Continues the work after its panes closed.
#>

#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0)]
	[string]$Folder,
	[string]$WorkItem,
	[string]$PullRequest,
	[string]$Name,
	[string]$Plan,
	[string]$Statement,
	[string]$ConfigFile = (Join-Path $HOME 'ediProd.toml'),
	[switch]$NoLogin,
	[Alias('h')]
	[switch]$Help
)

$ErrorActionPreference = 'Stop'
# Typed in pwsh, Impl runs in the session of the user, whose profile can change these; it expects the defaults.
Set-StrictMode -Off
$PSNativeCommandUseErrorActionPreference = $false
. (Join-Path $PSScriptRoot 'Common\common.ps1')

trap {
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
$editorHint = '<!-- Write the task for the agents above this line. Save with Ctrl+S and close with Ctrl+Q. Impl removes this line; without text, it stops. -->'

# ---- Questions ----

# An answer to a question, without the spaces around it.
function Read-Answer {
	param([string]$Prompt)
	([string](Read-Host $Prompt)).Trim()
}

# Whether a question cannot get another answer: with redirected input, an empty answer is the end of the input, and
# the question would ask again forever.
function Test-NoMoreAnswers {
	param([string]$Typed)
	[Console]::IsInputRedirected -and -not $Typed
}

function Write-Notice {
	param([string]$Text)
	Write-Host $Text -ForegroundColor Yellow
}

# Asks a question with an answer yes or no. Enter gives the Default. Y, or its key in the Russian layout, answers yes; N,
# its key in the Russian layout, or Esc answers no. With redirected input, the answer is a line.
function Read-YesNo {
	param([string]$Question, [bool]$Default = $true)
	$keys = if ($Default) { '[Y/n]' } else { '[y/N]' }
	Write-Host "$Question $keys " -ForegroundColor Cyan -NoNewline
	if ([Console]::IsInputRedirected) {
		$line = ([string][Console]::In.ReadLine()).Trim()
		Write-Host $line
		if (-not $line) { return $Default }
		return $line -match '^[yYнН]'
	}
	while ($true) {
		$key = [Console]::ReadKey($true)
		if ($key.Key -eq 'Enter') { Write-Host $(if ($Default) { 'yes' } else { 'no' }); return $Default }
		if ("$($key.KeyChar)" -in 'y', 'Y', 'н', 'Н') { Write-Host 'yes'; return $true }
		if ($key.Key -eq 'Escape' -or "$($key.KeyChar)" -in 'n', 'N', 'т', 'Т') { Write-Host 'no'; return $false }
	}
}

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
		Write-Notice "Impl could not check the work item in ediProd: $($_.Exception.Message)"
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
		$typed = Read-Answer "Work item$(if ($Proposed) { " [$Proposed]" }) (a number, a key, or a link; - for none)"
		$answer = if ($typed) { $typed } else { $Proposed }
		if (-not $answer -or $answer -eq '-') { return $null }
		try { return Resolve-WorkItem $answer } catch { if (Test-NoMoreAnswers $typed) { throw }; Write-Notice $_.Exception.Message }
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
	$info = try { Get-GitHubPullRequestInfo $link } catch { Write-Notice "Impl could not read the pull request: $($_.Exception.Message)"; $null }
	$link | Add-Member -NotePropertyName Info -NotePropertyValue $info -PassThru
}

function Read-PullRequestAnswer {
	param([string]$Proposed)
	while ($true) {
		$typed = Read-Answer "Pull request$(if ($Proposed) { " [$Proposed]" }) (a link; - for none)"
		$answer = if ($typed) { $typed } else { $Proposed }
		try { return Resolve-PullRequest $answer } catch { if (Test-NoMoreAnswers $typed) { throw }; Write-Notice $_.Exception.Message }
	}
}

# The link of the pull request of the current branch, or $null.
function Get-BranchPullRequest {
	$ErrorActionPreference = 'Continue'
	$json = gh pr view --json url 2>$null
	$code = $LASTEXITCODE
	$ErrorActionPreference = 'Stop'
	if ($code -or -not $json) { return $null }
	try { [string]($json | ConvertFrom-Json).url } catch { $null }
}

# ---- Names and folders ----

# The name of the folder of a work: the letters and the digits of the name of the task, joined with _, 60 characters at
# most. The letters of all languages stay: the folder is local.
function ConvertTo-WorkName {
	param([string]$Text)
	$result = ''
	foreach ($word in @([regex]::Matches([string]$Text, '[\p{L}\p{N}]+') | ForEach-Object Value)) {
		$next = if ($result) { "$($result)_$word" } else { $word }
		if ($next.Length -gt 60) {
			if (-not $result) { $result = $word.Substring(0, 60) }
			break
		}
		$result = $next
	}
	$result
}

# The folder of a work from a path: the folder itself when it has impl.json, else a work in its Impl\ folder, such as of
# a job. With more works, Impl asks which one.
function Resolve-WorkFolder {
	param([string]$Path)
	$full = (Resolve-Path -LiteralPath $Path).ProviderPath.TrimEnd('\')
	if (Test-Path -LiteralPath (Join-Path $full 'impl.json') -PathType Leaf) { return $full }
	$works = @(Get-ChildItem -LiteralPath (Join-Path $full 'Impl') -Directory -ErrorAction SilentlyContinue | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'impl.json') -PathType Leaf } | Sort-Object LastWriteTime -Descending)
	if (-not $works.Count) { throw "$full has no work of Impl: give the folder of a work, with impl.json, or of its job." }
	if ($works.Count -eq 1) { return $works[0].FullName }
	for ($index = 0; $index -lt $works.Count; $index++) {
		$phase = try { ([IO.File]::ReadAllText((Join-Path $works[$index].FullName 'impl.json')) | ConvertFrom-Json).phase } catch { '?' }
		Write-Host "  $($index + 1). $($works[$index].Name)  ($phase, $($works[$index].LastWriteTime.ToString('yyyy-MM-dd HH:mm')))"
	}
	while ($true) {
		$answer = Read-Answer 'Work [1]'
		if (-not $answer) { $answer = '1' }
		if ($answer -match '^\d+$' -and [int]$answer -ge 1 -and [int]$answer -le $works.Count) { return $works[[int]$answer - 1].FullName }
		Write-Notice "Give a number from 1 to $($works.Count)."
	}
}

# ---- Background commands ----

# A value for the command line of Start-Process, which joins the arguments with spaces: quotes for a value with a space
# or a quote, with the backslashes before a quote doubled.
function ConvertTo-ArgumentText {
	param([string]$Value)
	if ($Value -and $Value -notmatch '[\s"]') { return $Value }
	$escaped = [regex]::Replace($Value, '(\\*)"', { param($match) ($match.Groups[1].Value * 2) + '\"' })
	$escaped = [regex]::Replace($escaped, '(\\+)$', { param($match) $match.Groups[1].Value * 2 })
	"`"$escaped`""
}

# Starts a script of the scripts folder in a PowerShell of its own, which writes into two temp files.
function Start-Background {
	param([string]$Script, [string[]]$Arguments)
	$base = Join-Path ([IO.Path]::GetTempPath()) "impl-$([guid]::NewGuid().ToString('N'))"
	[IO.File]::WriteAllText("$base.out", '')
	[IO.File]::WriteAllText("$base.err", '')
	$all = @('-NoProfile', '-NonInteractive', '-File', (ConvertTo-ArgumentText (Join-Path $PSScriptRoot $Script))) + @($Arguments | ForEach-Object { ConvertTo-ArgumentText $_ })
	$process = Start-Process $pwsh -ArgumentList $all -RedirectStandardOutput "$base.out" -RedirectStandardError "$base.err" -NoNewWindow -PassThru
	# Without the handle, the process object can lose the exit code when the process ends.
	$null = $process.Handle
	[pscustomobject]@{ Process = $process; Output = "$base.out"; Errors = "$base.err" }
}

# Waits for a command of Start-Background, at most Seconds. Returns Code (-1 when it did not end in time), Output, and
# Errors.
function Wait-Background {
	param([object]$Run, [string]$What, [int]$Seconds = 600)
	if (-not $Run) { return $null }
	if (-not $Run.Process.HasExited) { Write-Host "Waiting for $What..." -ForegroundColor DarkGray }
	if ($Run.Process.WaitForExit($Seconds * 1000)) {
		$code = $Run.Process.ExitCode
	} else {
		try { $Run.Process.Kill($true) } catch { }
		$code = -1
	}
	$result = [pscustomobject]@{
		Code = $code
		Output = @(Get-Content -LiteralPath $Run.Output -Encoding utf8 -ErrorAction SilentlyContinue)
		Errors = @(Get-Content -LiteralPath $Run.Errors -Encoding utf8 -ErrorAction SilentlyContinue)
	}
	Remove-Item -LiteralPath $Run.Output, $Run.Errors -ErrorAction SilentlyContinue
	$result
}

# The folder that a command of the scripts writes on standard output (GetContext, GetPR), or $null. Exit code 2
# gives a folder with missing parts.
function Get-ResultFolder {
	param([object]$Result)
	if (-not $Result -or $Result.Code -notin 0, 2) { return $null }
	$line = @($Result.Output | Where-Object { "$_".Trim() }) | Select-Object -Last 1
	if ($line -and (Test-Path -LiteralPath $line.Trim() -PathType Container)) { $line.Trim() }
}

function Get-ResultProblem {
	param([object]$Result)
	if (-not $Result) { return 'it did not run' }
	if ($Result.Code -eq -1) { return 'it did not end in 10 minutes' }
	$text = (@($Result.Errors | Where-Object { "$_".Trim() }) | Select-Object -Last 2) -join ' '
	"exit code $($Result.Code)$(if ($text) { ": $text" })"
}

# ---- Sessions ----

# Whether Claude has the session in the folder: Claude resumes a session only in its folder.
function Test-ClaudeSession {
	param([string]$Id, [string]$Directory)
	if (-not $Id -or -not $Directory) { return $false }
	$claudeRoot = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HOME '.claude' }
	Test-Path -LiteralPath (Join-Path $claudeRoot "projects\$($Directory.TrimEnd('\') -replace '[^A-Za-z0-9]', '-')\$Id.jsonl") -PathType Leaf
}

# Whether Codex has the session: its file in the sessions of Codex.
function Test-CodexSession {
	param([string]$Id)
	if (-not $Id) { return $false }
	$sessions = Join-Path $(if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $HOME '.codex' }) 'sessions'
	[bool](Get-ChildItem -LiteralPath $sessions -Recurse -File -Filter "rollout-*-$Id.jsonl" -ErrorAction SilentlyContinue | Select-Object -First 1)
}

# The sessions that a process runs now, such as an agent in the tab of the work: their IDs are on its command line.
function Get-OpenSessions {
	param([string[]]$Ids)
	$commandLines = @(try { Get-CimInstance -ClassName Win32_Process -Property CommandLine -ErrorAction Stop | ForEach-Object { $_.CommandLine } | Where-Object { $_ } } catch { })
	@($Ids | Where-Object { $_ } | Where-Object { $id = $_; @($commandLines | Where-Object { $_.Contains($id) }).Count })
}

# ---- Prompts ----

# A template with the values of its placeholders. A line with a placeholder without a value is left out; an unknown
# placeholder stays.
function Format-Template {
	param([string]$Template, [hashtable]$Values)
	$lines = foreach ($line in ($Template -split '\r?\n')) {
		$script:missing = $false
		$filled = [regex]::Replace($line, '\{([A-Z_]+)\}', {
			param($match)
			$key = $match.Groups[1].Value
			if (-not $Values.ContainsKey($key)) { return $match.Value }
			if (-not $Values[$key]) { $script:missing = $true; return '' }
			[string]$Values[$key]
		})
		if (-not $script:missing) { $filled }
	}
	$lines -join "`n"
}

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

# Writes a file at once, so that a pane never reads a part of it.
function Write-WholeFile {
	param([string]$Path, [string]$Text)
	$temp = "$Path.tmp"
	[IO.File]::WriteAllText($temp, $Text, $utf8)
	Move-Item -LiteralPath $temp -Destination $Path -Force
}

function Save-WorkState {
	param([string]$WorkFolder, [System.Collections.IDictionary]$State)
	Write-WholeFile (Join-Path $WorkFolder 'impl.json') (ConvertTo-Json -InputObject $State -Depth 10)
}

# The settings of the Claude session: the hooks of Common\ImplHook.ps1, which run pwsh without a shell.
function Write-ClaudeSettings {
	param([string]$WorkFolder)
	$hook = [ordered]@{ type = 'command'; command = $pwsh; args = @('-NoProfile', '-NonInteractive', '-File', (Join-Path $PSScriptRoot 'Common\ImplHook.ps1'), '-Folder', $WorkFolder); timeout = 30 }
	$settings = [ordered]@{
		hooks = [ordered]@{
			PostToolUse = @([ordered]@{ matcher = '*'; hooks = @($hook) })
			UserPromptSubmit = @([ordered]@{ hooks = @($hook) })
			Stop = @([ordered]@{ hooks = @($hook) })
		}
	}
	$path = Join-Path $WorkFolder 'claude-settings.json'
	Write-WholeFile $path (ConvertTo-Json -InputObject $settings -Depth 8)
	$path
}

# ---- Statement ----

# The statement of the task: the file of -Statement, or the text that you write in micro, or in the console without
# micro. The hint line goes away. Returns the text without the spaces around it.
function Read-Statement {
	param([string]$Path)
	if ($Statement) {
		$text = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $Statement).ProviderPath)
	} elseif (Get-Command micro -ErrorAction SilentlyContinue) {
		if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { [IO.File]::WriteAllText($Path, "`n`n$editorHint`n", $utf8) }
		micro $Path
		$text = [IO.File]::ReadAllText($Path)
	} else {
		Write-Notice 'micro is not installed (winget install zyedidia.micro). Write the task here, and end it with an empty line.'
		$lines = while ($true) { $line = [Console]::ReadLine(); if ($null -eq $line -or -not $line.Trim()) { break }; $line }
		$text = @($lines) -join "`n"
	}
	(@(($text -split '\r?\n') | Where-Object { $_.Trim() -ne $editorHint }) -join "`n").Trim()
}

# ---- Tab ----

# The command of the Claude pane: a new named session, or the session that continues, with the hooks of Impl.
function Get-ClaudeCommand {
	param([string]$SessionId, [string]$Title, [string]$SettingsFile, [bool]$Continue)
	if ($Continue) { @('claude', '--resume', $SessionId, '--settings', $SettingsFile) } else { @('claude', '--session-id', $SessionId, '-n', $Title, '--settings', $SettingsFile) }
}

# Divides the tab in which Impl runs: this pane stays on the top, with the links of the work and a shell in it at the
# end; Codex goes below it on the left, and Claude on the right, both in the worktree. Each agent pane waits for its
# start file (New-PaneArguments): Start-WorkPanes writes the prompts when the work is ready, and Stop-WorkPanes stops the
# panes when Impl stops before. Impl divides its tab right after the questions, also when you are in another tab then
# (Invoke-OwnTabCommand). Returns the start files, Left and Right.
function Split-WorkTab {
	param([string]$Title, [string]$Worktree, [string[]]$ClaudeCommand, [int]$Rows)
	# A start file that no pane read stays: remove those of earlier days.
	Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -Filter 'impl-*' -File -ErrorAction SilentlyContinue |
		Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-1) } | Remove-Item -ErrorAction SilentlyContinue
	$startName = Join-Path ([IO.Path]::GetTempPath()) "impl-$([guid]::NewGuid().ToString('N'))"
	$panes = [pscustomobject]@{ Left = "$startName.left"; Right = "$startName.right" }
	# Codex runs with the model and the reasoning effort of $codexAgentOptions, with and without a named session.
	$leftArguments = New-PaneArguments $Worktree (@('codex') + $codexAgentOptions) $null $panes.Left -Session @{ Arguments = @('resume') + $codexAgentOptions } -Program 'Impl' -Waiting 'the context of the work'
	$rightArguments = New-PaneArguments $Worktree $ClaudeCommand $null $panes.Right -Program 'Impl' -Waiting 'the context of the work'
	# The padding of the panes and the border between them take about one row (see Common\AspectReviewPane.ps1).
	$tabRows = try { $Host.UI.RawUI.WindowSize.Height } catch { 0 }
	if ($tabRows -le 0) { $tabRows = 40 }
	$share = [Math]::Min(0.5, [Math]::Max(0.02, ($Rows + 1.35) / $tabRows))
	# The tab shows the title and the color of its active pane. The agents set titles of their own, which the panes ignore.
	$options = @('--title', (ConvertTo-WtArg $Title), '--suppressApplicationTitle')
	if ($tabColors.Impl) { $options += '--tabColor', $tabColors.Impl }
	$shell = ConvertTo-WtArg $pwsh
	$arguments = @('split-pane', '-H', '-s', (1 - $share).ToString('0.####', [cultureinfo]::InvariantCulture)) + $options + @($shell) + $leftArguments +
		@(';', 'split-pane', '-V', '-s', '0.5') + $options + @($shell) + $rightArguments + @(';', 'move-focus', 'up')
	$result = Invoke-OwnTabCommand -Terminal $terminal -Title $Title -Arguments $arguments -Name 'Impl' -Waiting {
		param($Text)
		Write-Host $Text -ForegroundColor Yellow
	}
	if ($result.Code) { throw "$(Split-Path $terminal -Leaf) did not divide the tab (exit code $($result.Code)): $($result.Output -join ' ')" }
	# This pane: the title, and the color of the tab, which Windows Terminal takes from entry 264 of the color table of
	# the active pane (as in board) when the profile has no color of its own.
	try { $Host.UI.RawUI.WindowTitle = $Title } catch { }
	if ($tabColors.Impl) { [Console]::Write("$([char]27)]4;264;$($tabColors.Impl.ToLowerInvariant() -replace '^#(..)(..)(..)$', 'rgb:$1/$2/$3')$([char]27)\") }
	$panes
}

# Gives the agent panes their start files: the Codex session first, which its pane reads when the prompt is there.
function Start-WorkPanes {
	param([object]$Panes, [string]$ClaudePrompt, [string]$CodexPrompt, [object]$CodexSession)
	Write-WholeFile "$($Panes.Left).session" (ConvertTo-Json -InputObject $CodexSession -Compress)
	Write-WholeFile $Panes.Left $CodexPrompt
	Write-WholeFile $Panes.Right $ClaudePrompt
}

# Stops the agent panes that wait for their start files: each pane shows the text and starts no agent.
function Stop-WorkPanes {
	param([object]$Panes)
	foreach ($file in $Panes.Left, $Panes.Right) {
		if (-not (Test-Path -LiteralPath $file)) { try { [IO.File]::WriteAllText("$file.stop", 'Impl stopped before the agents started: see its pane above.', $utf8) } catch { } }
	}
	Remove-Item -LiteralPath "$($Panes.Left).session" -ErrorAction SilentlyContinue
}

# Shows the rows of the top pane, with the links in blue as hyperlinks (Ctrl+click opens them).
function Show-WorkLines {
	param([object[]]$Lines)
	$esc = [char]27
	$width = 2 + [int]($Lines | ForEach-Object { $_.label.Length } | Measure-Object -Maximum).Maximum
	foreach ($line in $Lines) {
		$parts = @(@($line.links | Where-Object { $_ } | ForEach-Object { "$esc]8;;$_$esc\$esc[94;4m$_$esc[0m$esc]8;;$esc\" }) + @($line.note | Where-Object { $_ }))
		[Console]::WriteLine("$esc[90m$($line.label.PadRight($width))$esc[0m$($parts -join '  ')")
	}
}

# The rows of the top pane: the work item, the pull request, the branch, and the folder.
function Get-PaneLines {
	param([System.Collections.IDictionary]$State, [string]$WorkFolder)
	@(
		if ($State.job) { [ordered]@{ label = 'Work item'; links = @($State.jobLink | Where-Object { $_ }); note = (@($State.job, $State.jobTitle) | Where-Object { $_ }) -join ' '; warn = $false } }
		if ($State.pullRequest) { [ordered]@{ label = 'Pull request'; links = @($State.pullRequest); note = $State.pullRequestTitle; warn = $false } }
		[ordered]@{ label = 'Branch'; links = @(); note = "$($State.branch)  $($State.worktree)"; warn = $false }
		[ordered]@{ label = 'Folder'; links = @(); note = $WorkFolder; warn = $false }
	)
}

# The first message of an agent: the whole template, or Prompts\Continue impl.md for a session that continues.
function New-AgentPrompt {
	param([System.Collections.IDictionary]$State, [string]$WorkFolder, [string]$Agent, [bool]$Continue)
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
	}
	$name = if ($Continue) { 'Continue impl.md' } else { "Impl $Agent.md" }
	Format-Template ([IO.File]::ReadAllText((Join-Path $PSScriptRoot "Prompts\$name"))) $values
}

# ---- Main ----

$terminal = Get-TerminalProgram
if (-not $terminal) { throw 'Impl divides the tab of Windows Terminal in which it runs: run it in Windows Terminal.' }
foreach ($program in 'claude', 'codex') {
	if (-not (Get-Command $program -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)) { throw "$program is not on PATH: Impl needs Claude and Codex." }
}
foreach ($template in 'Impl Claude.md', 'Impl Codex.md', 'Impl review.md', 'Continue impl.md') {
	if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot "Prompts\$template") -PathType Leaf)) { throw "The prompt file $(Join-Path $PSScriptRoot "Prompts\$template") does not exist." }
}
if ($Folder -and ($WorkItem -or $PullRequest -or $Name -or $Plan -or $Statement)) { throw 'Give the folder of a work to continue it, or the values of a new work, not both.' }
# The settings come first: a problem there stops Impl before the questions.
$tabColors = Read-TabColorSettings ($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ConfigFile))
if ($Plan -and -not (Test-Path -LiteralPath $Plan -PathType Leaf)) { throw "The plan $Plan does not exist." }
if ($Statement -and -not (Test-Path -LiteralPath $Statement -PathType Leaf)) { throw "The statement $Statement does not exist." }

$session = $null
$workFolder = $null
# The start files of the agent panes after the division of the tab, and whether the panes got their prompts.
$panes = $null
$panesStarted = $false
try {
	if ($Folder) {
		$workFolder = Resolve-WorkFolder $Folder
	} else {
		# ---- A new work: the branch ----
		$worktree = Get-RepoRoot
		if (-not $worktree) { throw 'Run Impl in the worktree of the branch of the work: the current folder is not in a git repository.' }
		$worktree = $worktree.TrimEnd('\')
		$branch = "$(git -C $worktree rev-parse --abbrev-ref HEAD 2>$null)".Trim()
		$remote = "$(git -C $worktree remote get-url origin 2>$null)".Trim()
		$repository = if ($remote -match 'github\.com[:/]([^/]+)/([^/]+?)(?:\.git)?/?$') { "$($Matches[1])/$($Matches[2])" }
		Write-Host "Repository: $(if ($repository) { $repository } elseif ($remote) { $remote } else { '(no origin)' })"
		Write-Host "Branch:     $(if ($branch -eq 'HEAD') { '(detached HEAD)' } else { $branch })"
		Write-Host "Folder:     $worktree"
		if ($branch -in @('main', 'master')) { Write-Notice "This is the $branch branch." }
		if (-not (Read-YesNo 'Work in this branch?')) { throw 'Impl stopped: start it in the worktree of the branch of the work.' }

		# ---- The work item, the pull request, and the name ----
		$proposedJob = Find-JobNumber @($branch) -IgnoreCase
		$job = if ($WorkItem -eq '-') { $null } elseif ($WorkItem) { Resolve-WorkItem $WorkItem } else { Read-WorkItemAnswer $proposedJob }
		Write-Host $(if ($job) { "Work item: $(@($job.Number, $job.Title | Where-Object { $_ }) -join ' ')" } else { 'No work item.' }) -ForegroundColor DarkGray
		$contextRun = if ($job.Number -match '^(?:WI|CS|PRJ)\d') { Start-Background 'GetContext.ps1' @($job.Number, '-NoLogin') }

		$link = if ($PullRequest) { Resolve-PullRequest $PullRequest } else { Read-PullRequestAnswer (Get-BranchPullRequest) }
		if ($link) {
			Write-Host "Pull request: $($link.Url)$(if ($link.Info.Title) { " $($link.Info.Title)" })" -ForegroundColor DarkGray
			if ($link.Info.Branch -and $branch -ne 'HEAD' -and $link.Info.Branch -ne $branch) { Write-Notice "The branch of the pull request is $($link.Info.Branch), not $branch." }
		} else {
			Write-Host 'No pull request.' -ForegroundColor DarkGray
		}
		$copyRun = if ($link) { Start-Background 'GetPR.ps1' @(@($link.Url) + @(if ($job.Number -match '^(?:WI|CS|PRJ)\d{5,}$') { '-Job', $job.Number })) }

		$proposedName = if ($job.Title) {
			$job.Title
		} elseif ($link.Info.Title) {
			$withoutJob = if ($job) { Get-JobTitle $job.Number $link.Info.Title }
			if ($withoutJob) { ($withoutJob -replace '^[\s\-:_–—\]]+', '').Trim() } else { $link.Info.Title }
		} elseif ($branch -ne 'HEAD') {
			($branch -split '/')[-1]
		}
		$taskName = $Name
		while (-not (ConvertTo-WorkName $taskName)) {
			$answer = Read-Answer "Task name$(if ($proposedName) { " [$proposedName]" })"
			$taskName = if ($answer) { $answer } else { $proposedName }
			if (-not (ConvertTo-WorkName $taskName)) {
				if (Test-NoMoreAnswers $answer) { throw 'Give the name of the task: -Name, or an answer to the question.' }
				Write-Notice 'Give a name with letters or digits.'
			}
		}
		$taskName = $taskName.Trim()

		# ---- The folder of the work ----
		$jobFolder = if ($job) { Get-JobFolder $job.Number $job.Title }
		$root = if ($jobFolder) { Join-Path $jobFolder 'Impl' } else { Join-Path ([IO.Path]::GetTempPath()) 'Tasks' }
		$baseName = ConvertTo-WorkName $taskName
		# A work with the name in this worktree can continue; a work of another worktree, such as of another repository
		# of the job, keeps its folder: the new work gets the next free name.
		$candidate = Join-Path $root $baseName
		for ($copy = 2; Test-Path -LiteralPath $candidate; $copy++) {
			# A folder without impl.json is a new work that stopped before its agents: it starts again, with its statement.
			if (-not (Test-Path -LiteralPath (Join-Path $candidate 'impl.json'))) { break }
			$earlier = try { [IO.File]::ReadAllText((Join-Path $candidate 'impl.json')) | ConvertFrom-Json } catch { $null }
			if ($earlier.worktree -and $earlier.worktree.TrimEnd('\') -eq $worktree -and (Read-YesNo "A work with this name exists in this worktree: $candidate ($($earlier.phase)). Continue it?")) {
				$workFolder = $candidate
				break
			}
			$candidate = Join-Path $root "$($baseName)_$copy"
		}
	}

	if (-not $workFolder) {
		# ---- A new work: the statement and the plan ----
		$workFolder = $candidate
		$null = New-Item -ItemType Directory -Force $workFolder
		$title = (@($job.Number, $taskName) | Where-Object { $_ }) -join " $dash "
		$taskFile = Join-Path $workFolder 'Task.md'
		$text = Read-Statement $taskFile
		if (-not $text) {
			Remove-Item -LiteralPath $taskFile -ErrorAction SilentlyContinue
			if (-not @(Get-ChildItem -LiteralPath $workFolder -Force).Count) { Remove-Item -LiteralPath $workFolder }
			throw 'Impl stopped: the statement of the task is empty.'
		}
		$planning = if ($Plan) {
			Copy-Item -LiteralPath $Plan -Destination (Join-Path $workFolder 'Plan.md')
			'given'
		} elseif (Read-YesNo 'Plan first? Both agents write a plan, and then agree on one.') {
			'agents'
		} else {
			'none'
		}

		# ---- The panes: right after the questions ----
		$claudeId = [guid]::NewGuid().ToString()
		$settingsFile = Write-ClaudeSettings $workFolder
		$lines = Get-PaneLines ([ordered]@{ job = $job.Number; jobTitle = $job.Title; jobLink = $job.Link; pullRequest = $link.Url; pullRequestTitle = $link.Info.Title; branch = $branch; worktree = $worktree }) $workFolder
		$panes = Split-WorkTab $title $worktree (Get-ClaudeCommand $claudeId $title $settingsFile $false) ($lines.Count + 3)

		# ---- The context ----
		$contextFolder = Get-ResultFolder (Wait-Background $contextRun "GetContext $($job.Number)")
		$copyResult = Wait-Background $copyRun "GetPR $($link.Url)"
		$copyFolder = Get-ResultFolder $copyResult
		# The description file has the kind of the job at the start of its name: WI_, CS_, or PRJ_.
		$contextFile = if ($contextFolder) { Join-Path $contextFolder "$($job.Number -replace '\d+$')_Description.md" }
		$contextNote = if ($contextFile -and (Test-Path -LiteralPath $contextFile -PathType Leaf)) {
			"контекст сохранён: ``$contextFile`` (skill ``ediprod-wi-context``)."
		} elseif ($job.Number -match '^(?:WI|CS|PRJ)\d') {
			"контекст не сохранился: сохрани его командой ``GetContext $($job.Number)`` (skill ``ediprod-wi-context``)."
		} elseif ($job) {
			"прочитай описание и заметки $($job.Number) в ediProd, например через edi CLI."
		}
		$copyNote = if ($copyFolder) { "``$(Join-Path $copyFolder 'PR.md')`` (skill ``github-pr-context``)" } elseif ($link) { "копии нет ($(Get-ResultProblem $copyResult)): читай PR через ``gh``." }
		$section = @(
			''
			'## Контекст'
			''
			if ($job) { "- $($job.Number): $contextNote" }
			if ($link) { "- PR $($link.Url): $(if ($copyNote) { $copyNote })" }
		) | Where-Object { $null -ne $_ }
		if ($job -or $link) { $text = "$text`n$($section -join "`n")" }

		# ---- The state ----
		$base = $null
		foreach ($ref in @(@(if ($link.Info.BaseBranch) { "origin/$($link.Info.BaseBranch)" }) + 'origin/HEAD', 'origin/master', 'origin/main')) {
			$sha = "$(git -C $worktree merge-base HEAD $ref 2>$null)".Trim()
			if ($LASTEXITCODE -eq 0 -and $sha) { $base = [ordered]@{ ref = $ref; commit = $sha }; break }
		}
		if (-not $base) { $base = [ordered]@{ ref = 'HEAD'; commit = "$(git -C $worktree rev-parse HEAD)".Trim() } }
		# Without the base branch of the pull request in the clone, the base comes from another branch for now; the work
		# keeps that branch as its ref, so that a review pass after a fetch of it compares with it (Update-Base).
		if ($link.Info.BaseBranch -and $base.ref -ne "origin/$($link.Info.BaseBranch)") {
			Write-Notice "The clone has no origin/$($link.Info.BaseBranch), the base branch of the pull request: the review compares with $($base.ref) until you fetch it (git fetch origin $($link.Info.BaseBranch):refs/remotes/origin/$($link.Info.BaseBranch))."
			$base.ref = "origin/$($link.Info.BaseBranch)"
		}
		# ImplStep finds the base again for each review pass by its branch: origin/HEAD names it.
		if ($base.ref -eq 'origin/HEAD') {
			$target = "$(git -C $worktree symbolic-ref --short refs/remotes/origin/HEAD 2>$null)".Trim()
			if ($target) { $base.ref = $target }
		}
		# The Codex session comes last, after the waits: a work that stops before it leaves no session.
		$codexRun = Start-Background 'Common\CodexSession.ps1' @('-Directory', $worktree, '-Name', $title)
		$codexSession = (Wait-Background $codexRun 'the Codex session' 120).Output | Where-Object { "$_".Trim() } | Select-Object -Last 1
		$codexSession = if ($codexSession) { try { $codexSession | ConvertFrom-Json } catch { $null } }
		if (-not $codexSession) { $codexSession = [pscustomobject]@{ id = $null; forked = $false; error = 'CodexSession.ps1 gave no result.' } }
		if ($codexSession.error) { Write-Notice "Impl: $($codexSession.error)" }
		$state = [ordered]@{
			schemaVersion = 1
			createdAt = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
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
			contextNote = $contextNote
			copyNote = $copyNote
			planning = $planning
			phase = $(if ($planning -eq 'agents') { 'plan' } else { 'implement' })
			sessions = [ordered]@{ Claude = $claudeId; Codex = $codexSession.id }
			plan = [ordered]@{ submitted = [ordered]@{}; revisions = @(); answers = @() }
			checkpoints = @()
			reviewed = 0
			published = @()
			delivered = @()
			passes = @()
			cleanInRow = 0
			finishedAt = $null
		}
		Save-WorkState $workFolder $state
		# The statement gets its context section with the state: a work that stopped before starts again from the text
		# without it.
		Write-WholeFile $taskFile "$text`n"
		$begin = Invoke-Step @('begin', '-Folder', $workFolder)
		if ($begin.Code) { Write-Notice "Impl could not save the snapshot of the start: $($begin.Text)" }
		$state = [IO.File]::ReadAllText((Join-Path $workFolder 'impl.json')) | ConvertFrom-Json -AsHashtable -DateKind String
		$claudeContinues = $false
		$codexContinues = $false
	} else {
		# ---- A work that continues ----
		$state = [IO.File]::ReadAllText((Join-Path $workFolder 'impl.json')) | ConvertFrom-Json -AsHashtable -DateKind String
		if (-not (Test-Path -LiteralPath $state.worktree -PathType Container)) { throw "The worktree of the work, $($state.worktree), does not exist." }
		$open = @(Get-OpenSessions @($state.sessions.Claude, $state.sessions.Codex))
		if ($open.Count) { throw "Other panes run the sessions of this work ($($open -join ', ')): close them, or continue the work there." }
		Write-Host "Work: $($state.title) ($($state.phase)) in $($state.worktree)" -ForegroundColor DarkGray
		$claudeContinues = Test-ClaudeSession $state.sessions.Claude $state.worktree
		if (-not $claudeContinues) { $state.sessions.Claude = [guid]::NewGuid().ToString() }
		$settingsFile = Write-ClaudeSettings $workFolder
		$lines = Get-PaneLines $state $workFolder
		$panes = Split-WorkTab $state.title $state.worktree (Get-ClaudeCommand $state.sessions.Claude $state.title $settingsFile $claudeContinues) ($lines.Count + 3)
		# CodexSession.ps1 saves a session before its first message: the session continues only when Codex called a step,
		# so that it got the first message with its rules (ImplStep.ps1 writes .seen-Codex).
		$codexContinues = (Test-CodexSession $state.sessions.Codex) -and (Test-Path -LiteralPath (Join-Path $workFolder '.seen-Codex'))
		$codexSession = if ($codexContinues) {
			[pscustomobject]@{ id = $state.sessions.Codex; forked = $false; error = $null }
		} else {
			$result = Wait-Background (Start-Background 'Common\CodexSession.ps1' @('-Directory', $state.worktree, '-Name', $state.title)) 'the Codex session' 120
			$line = @($result.Output | Where-Object { "$_".Trim() }) | Select-Object -Last 1
			$parsed = if ($line) { try { $line | ConvertFrom-Json } catch { $null } }
			if ($parsed) { $parsed } else { [pscustomobject]@{ id = $null; forked = $false; error = 'CodexSession.ps1 gave no result.' } }
		}
		if ($codexSession.error) { Write-Notice "Impl: $($codexSession.error)" }
		$state.sessions.Codex = $codexSession.id
		$state.resumedAt = @(@($state.resumedAt | Where-Object { $_ }) + [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture))
		Save-WorkState $workFolder $state
	}

	# ---- The prompts of the panes ----
	$claudePrompt = New-AgentPrompt $state $workFolder 'Claude' $claudeContinues
	$codexPrompt = New-AgentPrompt $state $workFolder 'Codex' $codexContinues
	if (-not $claudeContinues) { Write-WholeFile (Join-Path $workFolder 'Prompt_Claude.md') $claudePrompt }
	if (-not $codexContinues) { Write-WholeFile (Join-Path $workFolder 'Prompt_Codex.md') $codexPrompt }
	Start-WorkPanes $panes $claudePrompt $codexPrompt $codexSession
	$panesStarted = $true
} finally {
	if ($session) { Close-GlowSession $session }
	# An error or Ctrl+C after the division: the agent panes must not start without the work.
	if ($panes -and -not $panesStarted) { Stop-WorkPanes $panes }
}

Write-Host 'Impl: the agents work in the panes below.' -ForegroundColor DarkGray
Show-WorkLines $lines
exit 0
