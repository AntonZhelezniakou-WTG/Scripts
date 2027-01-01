<#
.SYNOPSIS
Lists ediProd tasks grouped by job, with a link that opens each job.

.DESCRIPTION
GetWIs reads tasks with the edi CLI, filters them, and shows them to people in an fzf menu
or as text, or writes them in a structured format for scripts and AI agents.

Queue mode (no job numbers given) reads two ediProd queues:
  - the tasks assigned to each staff member in -Assignee (Me is the signed-in user);
  - the unclaimed task pool of each capability, when -Assignee contains Unassigned.
These queues contain only active tasks: Open, Assigned, Working, and Suspended.

Job mode (job numbers in -WorkItem or -Title) reads every task of those jobs,
including closed and cancelled tasks.

Board mode (-Board) reads one channel of a PAVE buffer board: the tickets that the board
shows for one staff member. A channel contains the tasks of that person and the unclaimed
tasks that the person's capabilities can take. Its startable tickets are the cards that the
board shows. GetWIs reads the board through the PAVE API with the sign-in of the edi CLI,
as the board command does. Only boards of the new PAVE (Productivity Portal) are available;
a legacy Visual Board cannot be read, so use the PAVE board of the same team.

Queue-mode defaults: startable tasks, active statuses, work items (WI) only, your tasks,
and the unclaimed pools of the capabilities in ~\wtg-capabilities.
Job-mode defaults: the startable tasks of the given jobs.
Board-mode defaults: the startable tickets of your channel and all job types, in the order of
the board: zone Zero first, and the highest buffer penetration first within a zone.

A task is startable when PAVE marks it ready to start, its workflow is not blocked,
and the earliest start date of its workflow has passed.
PAVE marks a task ready when the earlier tasks of its own workflow are complete,
so a task can be ready in a workflow that still waits for an earlier workflow.

.PARAMETER Title
Keeps jobs whose title contains one of these strings (case-insensitive).
A value made only of job numbers, such as WI01234567 or WI01234567,WI07654321,
selects those jobs instead (job mode).

.PARAMETER Assignee
Me, Unassigned, Any, or staff codes such as AEM. Separate values with commas.
In queue mode, Unassigned selects the unclaimed pools of the capabilities.
In job and board modes, Unassigned keeps the tasks that have no assignee.
Any is not valid in queue mode, because ediProd does not say who claimed a pool task.
Queue-mode default: Me,Unassigned. Job- and board-mode default: Any.

.PARAMETER Capability
Keeps only the tasks that require one of these capability codes. Separate values with commas.
In queue mode, these codes also replace the codes in -CapabilityFile for the unclaimed pools.
Without this parameter, GetWIs does not limit the capability of assigned tasks.

.PARAMETER Status
Task statuses, as names or codes: Open (OPN), Assigned (ASN), Working (WRK),
Suspended or Paused (SUS), Closed (CLS), Cancelled (CAN), Active (first four), or All.
Closed and cancelled tasks are available only in job mode; in queue and board modes, All means Active.
Queue- and board-mode default: Active. Job-mode default: All.

.PARAMETER Startable
Yes keeps the startable tasks (see the description), No keeps the others, Any keeps all.
Default: Yes. When -Status selects only closed or cancelled tasks, the default is Any,
because these tasks are never startable.

.PARAMETER WorkItem
Job numbers (WI, CS, or PRJ). Selects job mode.

.PARAMETER JobType
Queue and board modes: WI, CS, PRJ, or All. Queue-mode default: WI. Board-mode default: All.

.PARAMETER Board
Selects board mode. The name of a PAVE buffer board, a unique part of the name, or its board ID.
Use the board as it is named in the new PAVE, for example "Customs Poland Board".

.PARAMETER Channel
Board mode only: the staff code of the channel, such as AEM. Default: your channel.

.PARAMETER IncludeOffBoard
Queue mode only: also reads the tasks of the selected staff that are outside the buffer
boards, such as queued tasks and stand-by workflows. This query is slower.

.PARAMETER Format
Text (default) is for people. In an interactive console it is an fzf menu: the jobs with their
tasks on the left, and the selected job or task on the right. For a task, the right pane shows
the task with its notes, and below it the job with its description; for a job, the job with its
tasks and its description. Enter opens the selected job or task in ediProd, j opens the job of
the selected task, and q or Esc quits. Below the list, the menu shows the keys and the names of
your commands for the selected job or task, and the key of a command runs it. x lists all your
commands for the line, also the commands without a key: see -ConfigFile. In the Russian layout,
о, й, and ч work as j, q, and x. Without fzf, with -NoMenu, or in a pipeline,
Text writes a list. On a console it uses colors; set NO_COLOR=1 to turn them off.
In board mode, the menu and the list group the jobs by zone, as the board command does: each
job shows its buffer penetration, and a job with tickets in two zones shows in both. Enter on
a zone folds or unfolds it.
In the list, Ctrl+click a job or task title to open it in Windows Terminal, Rex, and VS Code;
in other terminals and in a pipeline, the list writes the links on separate lines.
Markdown is for chat and AI agents; job and task titles are links.
Json writes jobs with their tasks. Jsonl, Csv, and Objects write one record per task.
Their records contain the job link (Url) and the task link (TaskUrl).
Numbers and Urls write one line per job.

.PARAMETER OutFile
Writes the output to this file in UTF-8 instead of to the pipeline.

.PARAMETER Open
Opens the found jobs in the browser. If more than 10 jobs match, it opens none and shows a warning.

.PARAMETER CapabilityFile
The capability list for the unclaimed pools. Default: ~\wtg-capabilities.
Write one code per line. Text after "#" is a comment.

.PARAMETER ConfigFile
The settings file with your commands for the menu, as [[command]] tables. Default: ~\ediProd.toml.
"board -Help" describes the commands. A command for a job shows on the job and on each of its
tasks. GetWIs ignores reload = true, because the menu cannot read the jobs again.

.PARAMETER NoLogin
Does not start EdiLogin when the edi CLI is not signed in. GetWIs stops with an error instead.
Use it in scripts that must not open a browser window.

.PARAMETER NoMenu
Writes the Text list instead of the fzf menu.

.PARAMETER PreviewFile
For the menu only: it runs GetWIs with this parameter in the background to load its right pane. Do not use it.

.PARAMETER Help
Shows this help.

.EXAMPLE
GetWIs
Your startable work-item tasks and the startable unclaimed tasks of your capabilities.

.EXAMPLE
GetWIs -Startable Any -Status Working,Suspended -Assignee Me
Your started tasks, with or without startability.

.EXAMPLE
GetWIs ClusterKey -Capability SQL,CUR -Assignee Unassigned
Startable unclaimed SQL and CUR tasks of jobs whose title contains "ClusterKey".

.EXAMPLE
GetWIs WI01142525 -Startable Any
All tasks of one work item.

.EXAMPLE
GetWIs WI01142525 -Status Cancelled,Closed
The closed and cancelled tasks of one work item.

.EXAMPLE
GetWIs -Board 'Customs Poland Board'
The cards of your channel on the board: its startable tickets, most urgent zone first.

.EXAMPLE
GetWIs -Board 'Customs Poland Board' -Channel MPK -Startable Any
All tickets of the MPK channel on the board.

.EXAMPLE
GetWIs -Format Jsonl | ConvertFrom-Json | Group-Object Capability
One JSON object per task for further processing.

.NOTES
Requires PowerShell 7.5 and the edi CLI. When the edi CLI is not signed in, or ediProd rejects
its sign-in in board mode, GetWIs starts EdiLogin once and then repeats the query.
Use -NoLogin to turn this off.
The script only reads ediProd data. It caches job links in %LOCALAPPDATA%\GetWIs\job-urls.json.
While the menu runs, it keeps its right-pane text in a folder in %TEMP% and deletes it at the end.
Its fzf listens on a free local port with a random key (or the key in FZF_API_KEY), so that the
background reads can update the right pane.
A run combines several separate queries, so assignments can change during the run.
#>
#Requires -Version 7.5
[CmdletBinding()]
param(
	[Parameter(Position = 0)]
	[string[]]$Title,
	[ArgumentCompletions('Me', 'Unassigned', 'Any')]
	[string[]]$Assignee,
	[string[]]$Capability,
	[ArgumentCompletions('Active', 'Open', 'Assigned', 'Working', 'Suspended', 'Paused', 'Closed', 'Cancelled', 'All')]
	[string[]]$Status,
	[ValidateSet('Yes', 'No', 'Any')]
	[string]$Startable,
	[string[]]$WorkItem,
	[ArgumentCompletions('WI', 'CS', 'PRJ', 'All')]
	[string[]]$JobType,
	[switch]$IncludeOffBoard,
	[ValidateSet('Text', 'Markdown', 'Json', 'Jsonl', 'Csv', 'Numbers', 'Urls', 'Objects')]
	[string]$Format = 'Text',
	[string]$OutFile,
	[switch]$Open,
	[string]$Board,
	[string]$Channel,
	[string]$CapabilityFile = (Join-Path $HOME 'wtg-capabilities'),
	[string]$ConfigFile = (Join-Path $HOME 'ediProd.toml'),
	[switch]$NoLogin,
	[switch]$NoMenu,
	[Parameter(DontShow)]
	[string]$PreviewFile,
	[Alias('h')]
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
# Typed in pwsh, GetWIs runs in the session of the user, whose profile can change these; GetWIs expects the defaults.
Set-StrictMode -Off
# Esc in fzf ends it with exit code 130, which is no error here.
$PSNativeCommandUseErrorActionPreference = $false
# Legacy passing would split an fzf header that holds a quote, such as a task description in the header of the command
# list.
$PSNativeCommandArgumentPassing = 'Windows'
. (Join-Path $PSScriptRoot 'Common\common.ps1')

trap {
	# Select-Object -First and Ctrl+C stop the pipeline this way. "break" would also end the caller's next statements.
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 0 }
	Write-ErrorLine ("GetWIs: $($_.Exception.Message)")
	exit 1
}

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	return
}

$jobNumberPattern = '^(?:(?:WI|CS)\d{5,}|PRJ\d+)$'
$staffCodePattern = '^[A-Za-z0-9.]{2,3}$'
$capabilityCodePattern = '^[A-Za-z0-9]{2,10}$'
$statusNames = [ordered]@{ OPN = 'Open'; ASN = 'Assigned'; WRK = 'Working'; SUS = 'Suspended'; CLS = 'Closed'; CAN = 'Cancelled' }
$activeStatusCodes = @('OPN', 'ASN', 'WRK', 'SUS')
$statusAliases = @{
	OPN = 'OPN'; OPEN = 'OPN'
	ASN = 'ASN'; ASSIGNED = 'ASN'
	WRK = 'WRK'; WORKING = 'WRK'
	SUS = 'SUS'; SUSPENDED = 'SUS'; PAUSED = 'SUS'
	CLS = 'CLS'; CLOSED = 'CLS'
	CAN = 'CAN'; CANCELLED = 'CAN'; CANCELED = 'CAN'
}
$jobEntities = @{ WI = 'workitem'; CS = 'incident'; PRJ = 'project' }
$queueTaskFields = 'id,sequence,type,description,status,readyToStart,capability,hasNotes,jobNumber,jobTitle,workflowTitle,componentName,workflowStatusCode,workflowEarliestStartDate,releasedAt,isStandBy'
$jobTaskFields = 'id,sequence,type,description,staff,capability,statusCode,startable,hasNotes'
$workflowFields = 'workflowId,title,componentName,statusCode,earliestStartDate'
$blockedWorkflowStatus = 'BLK'
$taskUrlFormat = 'https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/ProcessTaskForJob/{0}?lang=en-gb'
# A board shows zone Zero at the top. A board ticket without a status code has a status name.
$zoneRanks = @{ Zero = 0; One = 1; Two = 2; Three = 3 }
$boardStatusCodes = @{ UNCLAIMED = 'ASN'; ASSIGNED = 'ASN'; READYTOSTART = 'ASN'; OPEN = 'OPN'; WORKING = 'WRK'; PAUSED = 'SUS'; SUSPENDED = 'SUS' }
$loginTried = $false
$maxOpenJobs = 10

function Split-ListValue {
	param([string[]]$Value)
	@($Value | ForEach-Object { $_ -split '[,;\s]+' } | Where-Object { $_ })
}

function Write-Diagnostic {
	param([string]$Message)
	if ($WarningPreference -in 'SilentlyContinue', 'Ignore') { return }
	# pwsh -File writes the warning stream to stdout when stdout is redirected; keep machine output clean.
	if ([Console]::IsOutputRedirected) {
		[Console]::Error.WriteLine("WARNING: $Message")
	} else {
		Write-Warning $Message
	}
}

function Write-Trace {
	param([string]$Message)
	if ($VerbosePreference -eq 'SilentlyContinue') { return }
	if ([Console]::IsOutputRedirected) {
		[Console]::Error.WriteLine("VERBOSE: $Message")
	} else {
		Write-Verbose $Message
	}
}

function Get-JobPrefix {
	param([string]$JobNumber)
	if ($JobNumber -match '^(WI|CS|PRJ)') { $Matches[1].ToUpperInvariant() } else { '' }
}

# ediProd text can contain control characters: a tab would split the fzf fields, and an escape could change the terminal.
function ConvertTo-CleanText {
	param([object]$Value)
	if ($null -eq $Value) { return $null }
	$text = (([string]$Value -replace '[\x00-\x1F\x7F]', ' ') -replace '\s+', ' ').Trim()
	if ($text) { $text } else { $null }
}

function Read-CapabilityFile {
	param([string]$Path)
	$fullPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
	if (-not (Test-Path -LiteralPath $fullPath -PathType Leaf)) {
		throw "Capability file '$fullPath' does not exist. Create it with one capability code per line, or pass -Capability."
	}
	@(foreach ($line in [System.IO.File]::ReadAllLines($fullPath)) {
		foreach ($code in (($line -replace '#.*$', '').Trim() -split '[,;\s]+')) {
			if ($code) { $code }
		}
	})
}

function Resolve-CapabilityCodes {
	param([string[]]$Codes, [string]$Source)
	$result = [System.Collections.Generic.List[string]]::new()
	foreach ($code in $Codes) {
		if ($code -notmatch $capabilityCodePattern) {
			throw "Invalid capability code '$code' in $Source."
		}
		$upper = $code.ToUpperInvariant()
		if (-not $result.Contains($upper)) { $result.Add($upper) }
	}
	if ($result.Count -eq 0) { throw "$Source contains no capability codes." }
	, $result.ToArray()
}

function Resolve-EdiLauncher {
	$command = Get-Command edi -CommandType ExternalScript, Application -ErrorAction SilentlyContinue | Select-Object -First 1
	if (-not $command) {
		throw 'The edi CLI is not on PATH. Install it as described in the ediprod-cli skill.'
	}
	# Start node directly with the CLI entry point: this avoids one shim process per query.
	$directory = Split-Path -Parent $command.Source
	$entryPoint = Join-Path $directory 'node_modules\@wtg\mcp-ediprod\dist\cli\index.js'
	if (Test-Path -LiteralPath $entryPoint -PathType Leaf) {
		$node = Join-Path $directory 'node.exe'
		if (-not (Test-Path -LiteralPath $node -PathType Leaf)) {
			$node = (Get-Command node -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
		}
		return [pscustomobject]@{ FileName = $node; Prefix = @($entryPoint) }
	}
	if ($command.CommandType -eq 'ExternalScript') {
		return [pscustomobject]@{ FileName = (Get-Process -Id $PID).Path; Prefix = @('-NoProfile', '-NonInteractive', '-File', $command.Source) }
	}
	[pscustomobject]@{ FileName = $command.Source; Prefix = @() }
}

function Start-EdiProcess {
	param([pscustomobject]$Request)
	$startInfo = [System.Diagnostics.ProcessStartInfo]::new($script:ediLauncher.FileName)
	foreach ($argument in @($script:ediLauncher.Prefix) + @($Request.Arguments)) {
		$startInfo.ArgumentList.Add([string]$argument)
	}
	$startInfo.UseShellExecute = $false
	$startInfo.CreateNoWindow = $true
	$startInfo.RedirectStandardInput = $true
	$startInfo.RedirectStandardOutput = $true
	$startInfo.RedirectStandardError = $true
	$startInfo.StandardOutputEncoding = [System.Text.UTF8Encoding]::new($false)
	$startInfo.StandardErrorEncoding = [System.Text.UTF8Encoding]::new($false)
	$startInfo.Environment['NO_COLOR'] = '1'
	$process = [System.Diagnostics.Process]::Start($startInfo)
	# A closed stdin makes an expired sign-in fail at once instead of waiting for a pasted URL.
	$process.StandardInput.Close()
	[pscustomobject]@{
		Request = $Request
		Process = $process
		Stdout = $process.StandardOutput.ReadToEndAsync()
		Stderr = $process.StandardError.ReadToEndAsync()
	}
}

function Test-EdiAuthFailure {
	param([pscustomobject]$Result)
	# Check the text only for failed runs: a successful result can contain these words in a title.
	$Result.ExitCode -ne 0 -and ($Result.ExitCode -eq 9 -or
		"$($Result.Stdout)`n$($Result.Stderr)" -match 'authentication required|edi login|Input closed before answer|AuthFailed')
}

function Test-EdiNotFound {
	param([pscustomobject]$Result)
	# Exit code 2 is the CLI's NotFoundError, except for a fatal runtime error. An unknown staff code exits with 1.
	($Result.ExitCode -eq 2 -and $Result.Stderr -notmatch '^\s*Fatal') -or
		($Result.ExitCode -ne 0 -and $Result.Stderr -match 'No staff found with code')
}

function Invoke-EdiBatch {
	param(
		[object[]]$Requests,
		[int]$Throttle = 8,
		[int]$TimeoutSeconds = 300
	)
	$results = [System.Collections.Generic.List[object]]::new()
	for ($offset = 0; $offset -lt $Requests.Count; $offset += $Throttle) {
		$last = [Math]::Min($offset + $Throttle, $Requests.Count) - 1
		$running = [System.Collections.Generic.List[object]]::new()
		try {
			foreach ($request in $Requests[$offset..$last]) {
				Write-Trace "edi $($request.Arguments -join ' ')"
				$running.Add((Start-EdiProcess $request))
			}
			$deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
			foreach ($item in $running) {
				# Short waits let PowerShell handle Ctrl+C between them.
				while (-not ($item.Process.WaitForExit(200) -and $item.Stdout.Wait(200) -and $item.Stderr.Wait(200))) {
					if ([DateTime]::UtcNow -ge $deadline) {
						throw "edi did not finish in $TimeoutSeconds seconds: $($item.Request.Label)."
					}
				}
				$results.Add([pscustomobject]@{
					Request = $item.Request
					ExitCode = $item.Process.ExitCode
					Stdout = $item.Stdout.GetAwaiter().GetResult()
					Stderr = $item.Stderr.GetAwaiter().GetResult()
					Data = $null
					NotFound = $false
				})
			}
		} finally {
			foreach ($item in $running) {
				if (-not $item.Process.HasExited) { $item.Process.Kill($true) }
				$item.Process.Dispose()
			}
		}
	}

	foreach ($result in $results) {
		if (Test-EdiAuthFailure $result) {
			if ($NoLogin) {
				throw 'The edi CLI is not signed in. Run EdiLogin, then run GetWIs again.'
			}
			if ($script:loginTried) {
				throw 'The edi CLI is still not signed in after EdiLogin.'
			}
			$script:loginTried = $true
			if (-not (Invoke-EdiLogin)) {
				throw 'The edi CLI is not signed in, and EdiLogin did not complete the sign-in.'
			}
			# The queries only read data, so the whole batch can run again.
			return Invoke-EdiBatch -Requests $Requests -Throttle $Throttle -TimeoutSeconds $TimeoutSeconds
		}
	}
	foreach ($result in $results) {
		if (Test-EdiNotFound $result) {
			$result.NotFound = $true
			continue
		}
		if ($result.ExitCode -ne 0) {
			$detail = (ConvertTo-CleanText $result.Stderr) ?? (ConvertTo-CleanText $result.Stdout)
			throw "edi failed for $($result.Request.Label) (exit code $($result.ExitCode)): $detail"
		}
		if ($result.Stderr -match 'maximum record limit|results may be incomplete') {
			Write-Diagnostic "edi stopped at its record limit for $($result.Request.Label); the list can be incomplete."
		}
		if ([string]::IsNullOrWhiteSpace($result.Stdout)) {
			throw "edi returned no data for $($result.Request.Label)."
		}
		try {
			$result.Data = ConvertFrom-Json -InputObject $result.Stdout -Depth 32 -DateKind String -NoEnumerate
		} catch {
			throw "edi returned invalid JSON for $($result.Request.Label)."
		}
	}
	$results
}

function Invoke-EdiLogin {
	$loginScript = Join-Path $PSScriptRoot 'EdiLogin.ps1'
	if (-not (Test-Path -LiteralPath $loginScript -PathType Leaf)) {
		Write-Diagnostic "EdiLogin is not available at '$loginScript'."
		return $false
	}
	Write-Diagnostic 'The edi CLI is not signed in. Starting EdiLogin.'
	$startInfo = [System.Diagnostics.ProcessStartInfo]::new((Get-Process -Id $PID).Path)
	foreach ($argument in '-NoProfile', '-File', $loginScript) {
		$startInfo.ArgumentList.Add($argument)
	}
	$startInfo.UseShellExecute = $false
	# With redirected output, EdiLogin messages go to stderr, so that machine-readable output stays clean.
	$startInfo.RedirectStandardOutput = [Console]::IsOutputRedirected
	$process = [System.Diagnostics.Process]::Start($startInfo)
	try {
		if ($startInfo.RedirectStandardOutput) {
			while ($null -ne ($line = $process.StandardOutput.ReadLine())) {
				[Console]::Error.WriteLine($line)
			}
		}
		$process.WaitForExit()
		$process.ExitCode -eq 0
	} finally {
		$process.Dispose()
	}
}

function New-EdiRequest {
	param([string]$Label, [string[]]$Arguments, [hashtable]$Context = @{})
	[pscustomobject]@{ Label = $Label; Arguments = $Arguments; Context = $Context }
}

function Test-JobUrl {
	param([string]$Url)
	$uri = $null
	[uri]::TryCreate($Url, [UriKind]::Absolute, [ref]$uri) -and $uri.Scheme -eq 'https' -and
		$uri.AbsolutePath -match '/[0-9A-Fa-f]{8}-(?:[0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12}/?$'
}

function Get-JobUrl {
	param([string]$JobNumber, [object]$Url)
	if (-not (Test-JobUrl ([string]$Url))) {
		Write-Diagnostic "ediProd returned no valid link for $JobNumber."
		return $null
	}
	$builder = [UriBuilder]::new([uri][string]$Url)
	if ($builder.Query -notmatch '(?:^\?|&)lang=') {
		$builder.Query = (($builder.Query.TrimStart('?'), 'lang=en-gb') | Where-Object { $_ }) -join '&'
	}
	$builder.Uri.AbsoluteUri
}

function Get-JobId {
	param([string]$Url)
	$uri = $null
	if ([uri]::TryCreate($Url, [UriKind]::Absolute, [ref]$uri) -and $uri.AbsolutePath -match '/([0-9A-Fa-f-]{36})/?$') {
		$Matches[1].ToLowerInvariant()
	} else {
		$null
	}
}

function Read-JobUrlCache {
	$cache = @{}
	if (Test-Path -LiteralPath $script:urlCachePath -PathType Leaf) {
		try {
			$stored = Get-Content -LiteralPath $script:urlCachePath -Raw | ConvertFrom-Json -AsHashtable
			foreach ($key in $stored.Keys) {
				if ($key -match $jobNumberPattern -and (Test-JobUrl ([string]$stored[$key]))) {
					$cache[$key.ToUpperInvariant()] = [string]$stored[$key]
				}
			}
		} catch {
			Write-Trace "Ignoring an unreadable link cache: $($_.Exception.Message)"
		}
	}
	$cache
}

function Save-JobUrlCache {
	param([hashtable]$Cache)
	try {
		$directory = Split-Path -Parent $script:urlCachePath
		$null = New-Item -ItemType Directory -Force -Path $directory
		$sorted = [ordered]@{}
		foreach ($key in ($Cache.Keys | Sort-Object)) { $sorted[$key] = $Cache[$key] }
		$temporary = "$($script:urlCachePath).$PID.tmp"
		[System.IO.File]::WriteAllText($temporary, (ConvertTo-Json -InputObject $sorted), [System.Text.UTF8Encoding]::new($false))
		Move-Item -LiteralPath $temporary -Destination $script:urlCachePath -Force
	} catch {
		Write-Trace "Could not save the link cache: $($_.Exception.Message)"
	}
}

function Test-FutureTime {
	param([object]$Value)
	$time = [datetime]::MinValue
	$styles = [System.Globalization.DateTimeStyles]::AssumeUniversal -bor [System.Globalization.DateTimeStyles]::AdjustToUniversal
	-not [string]::IsNullOrWhiteSpace([string]$Value) -and
		[datetime]::TryParse([string]$Value, [cultureinfo]::InvariantCulture, $styles, [ref]$time) -and
		$time -gt [datetime]::UtcNow
}

function New-TaskRecord {
	param(
		[object]$Task,
		[string]$JobNumber,
		[string]$StatusCode,
		[object]$Startable,
		[string]$TaskAssignee,
		[string]$JobTitle,
		[string]$Workflow,
		[string]$Component,
		[string]$WorkflowStatus,
		[object]$WorkflowEarliestStart,
		[int]$WorkflowOrder = 0,
		[string]$StatusName,
		[string]$Zone,
		[object]$BufferPenetration,
		[object]$HasPriority,
		[string]$Criticality
	)
	$taskId = [guid]::Empty
	if (-not [guid]::TryParse([string]$Task.id, [ref]$taskId)) {
		throw 'edi returned a task without a valid ID.'
	}
	$code = ([string]$StatusCode).ToUpperInvariant()
	$workflowCode = ConvertTo-CleanText ([string]$WorkflowStatus).ToUpperInvariant()
	# PAVE checks only the earlier tasks of the same workflow, so check the workflow too.
	$isStartable = $Startable -is [bool] -and $Startable -and $workflowCode -ne $blockedWorkflowStatus -and
		-not (Test-FutureTime $WorkflowEarliestStart)
	[pscustomobject]@{
		JobNumber = $JobNumber.ToUpperInvariant()
		JobTitle = ConvertTo-CleanText $JobTitle
		TaskId = $taskId.ToString()
		TaskUrl = $taskUrlFormat -f $taskId.ToString()
		Type = ConvertTo-CleanText $Task.type
		Description = ConvertTo-CleanText $Task.description
		Status = $code
		StatusName = (ConvertTo-CleanText $StatusName) ?? $statusNames[$code] ?? $code
		Startable = $isStartable
		Assignee = ConvertTo-CleanText $TaskAssignee
		Capability = ConvertTo-CleanText $Task.capability
		Workflow = ConvertTo-CleanText $Workflow
		WorkflowStatus = $workflowCode
		Component = ConvertTo-CleanText $Component
		Sequence = $Task.sequence
		StandBy = $Task.isStandBy
		ReleasedAt = $Task.releasedAt
		Zone = ConvertTo-CleanText $Zone
		BufferPenetration = if ($null -ne $BufferPenetration) { [double]$BufferPenetration }
		HasPriority = $HasPriority -is [bool] -and $HasPriority
		Criticality = ConvertTo-CleanText $Criticality
		HasNotes = $Task.hasNotes -is [bool] -and $Task.hasNotes
		WorkflowOrder = $WorkflowOrder
	}
}

# Opens a PAVE session with the token of the edi CLI. The edi query before it renews an old token.
function Open-BoardSession {
	$session = Open-GlowSession
	if ($session) { return $session }
	if ($NoLogin) { throw 'ediProd does not accept the sign-in of the edi CLI. Run EdiLogin, then run GetWIs again.' }
	if (-not $script:loginTried) {
		$script:loginTried = $true
		if (-not (Invoke-EdiLogin)) { throw 'The edi CLI is not signed in, and EdiLogin did not complete the sign-in.' }
		$session = Open-GlowSession
		if ($session) { return $session }
	}
	throw 'ediProd does not accept the sign-in of the edi CLI after EdiLogin.'
}

# Reads the channel through the PAVE API, as the board command does: edi drops the buffer penetration that orders a zone.
function Get-BoardTasks {
	$code = $script:channelCode ?? $script:myCode
	$channel = $null
	for ($attempt = 0; -not $channel; $attempt++) {
		$session = Open-BoardSession
		try {
			$script:boardInfo = Resolve-PaveBoard $session $Board
			$channel = Read-ChannelData $session $script:boardInfo $code
		} catch [System.UnauthorizedAccessException] {
			if ($attempt -ge 1) { throw 'ediProd ended two sessions in a row. Try again later.' }
		} finally {
			Close-GlowSession $session
		}
	}
	if (-not $channel.IsChannel) { Write-Diagnostic "$code has no channel on the board $($script:boardInfo.Name)." }
	@(foreach ($card in (ConvertTo-BoardCards $channel.Tickets)) {
		$job = ([string]$card.JobNumber).ToUpperInvariant()
		# The board gives the job key, so a job link needs no edi query.
		if ($card.JobUrl -and $job -match $jobNumberPattern -and -not $script:urlCache.ContainsKey($job)) {
			$url = Get-JobUrl $job $card.JobUrl
			if ($url) {
				$script:urlCache[$job] = $url
				$script:urlCacheChanged = $true
			}
		}
		# Tickets carry no workflow status: a board shows only workflows that are in its buffer components.
		$task = [pscustomobject]@{ id = $card.TaskId; type = $card.TypeCode; description = $card.Title; capability = $card.Capability; hasNotes = $card.HasNotes; releasedAt = $card.ReleasedAt }
		$statusCode = $card.TaskStatus ?? $boardStatusCodes[([string]$card.Status).ToUpperInvariant()] ?? $card.Status
		# WorkflowOrder keeps the order of the board for the tasks of one ticket.
		New-TaskRecord -Task $task -JobNumber $job -StatusCode $statusCode -StatusName $card.Status -Startable $card.Startable `
			-TaskAssignee $card.Staff -JobTitle $card.JobTitle -Workflow $card.Workflow -WorkflowOrder $card.Order `
			-Zone $card.Zone -BufferPenetration $card.Penetration -HasPriority $card.HasPriority -Criticality $card.Criticality
	})
}

function Get-QueueTasks {
	$requests = [System.Collections.Generic.List[object]]::new()
	$statusArguments = if ($statusCodes.Count -lt $activeStatusCodes.Count) { @('--status') + $statusCodes } else { @() }
	foreach ($code in $script:selectedStaff) {
		$arguments = @('--format', 'json', '--fields', $queueTaskFields, 'staff', 'tasks', $code)
		if ($IncludeOffBoard) { $arguments += '--include-off-board' }
		$requests.Add((New-EdiRequest "the tasks of $code" ($arguments + $statusArguments) @{ Staff = $code }))
	}
	foreach ($code in $script:poolCapabilities) {
		$arguments = @('--format', 'json', '--limit', 'all', '--fields', $queueTaskFields, 'capability', 'tasks', $code)
		$requests.Add((New-EdiRequest "the $code capability pool" ($arguments + $statusArguments) @{ Capability = $code }))
	}

	$tasksById = [ordered]@{}
	foreach ($result in (Invoke-EdiBatch $requests)) {
		if ($result.NotFound) {
			Write-Diagnostic "ediProd did not find $($result.Request.Label): $(ConvertTo-CleanText $result.Stderr)"
			continue
		}
		$staff = $result.Request.Context.Staff
		foreach ($task in @($result.Data)) {
			$record = New-TaskRecord -Task $task -JobNumber $task.jobNumber -StatusCode $task.status -Startable $task.readyToStart -TaskAssignee $staff `
				-JobTitle $task.jobTitle -Workflow $task.workflowTitle -Component $task.componentName `
				-WorkflowStatus $task.workflowStatusCode -WorkflowEarliestStart $task.workflowEarliestStartDate
			# A staff record wins over a pool record of the same task, because only it names the assignee.
			if (-not $tasksById.Contains($record.TaskId) -or $staff) {
				$tasksById[$record.TaskId] = $record
			}
		}
	}
	@($tasksById.Values)
}

function Get-JobTasks {
	$jobRequests = [System.Collections.Generic.List[object]]::new()
	foreach ($job in $script:jobNumbers) {
		$entity = $jobEntities[(Get-JobPrefix $job)]
		$jobRequests.Add((New-EdiRequest "job $job" @('--format', 'json', '--fields', 'number,title,url', $entity, 'get', $job) @{ Job = $job; Kind = 'job' }))
		$jobRequests.Add((New-EdiRequest "the workflows of $job" @('--format', 'json', '--fields', $workflowFields, 'workflow', 'list', $job) @{ Job = $job; Kind = 'workflows' }))
	}

	$jobTitles = @{}
	$missingJobs = @{}
	$workflows = [System.Collections.Generic.List[object]]::new()
	foreach ($result in (Invoke-EdiBatch $jobRequests)) {
		$job = $result.Request.Context.Job
		if ($result.NotFound) {
			if (-not $missingJobs.ContainsKey($job)) {
				Write-Diagnostic "ediProd did not find $job."
				$missingJobs[$job] = $true
			}
			continue
		}
		if ($result.Request.Context.Kind -eq 'job') {
			if ([string]$result.Data.number -ne $job) {
				throw "edi returned another job for $job."
			}
			$jobTitles[$job] = $result.Data.title
			$url = Get-JobUrl $job $result.Data.url
			if ($url) {
				if ($script:urlCache[$job] -ne $url) { $script:urlCacheChanged = $true }
				$script:urlCache[$job] = $url
			}
			continue
		}
		foreach ($workflow in @($result.Data)) {
			$workflowId = [guid]::Empty
			if (-not [guid]::TryParse([string]($workflow.workflowId ?? $workflow.id), [ref]$workflowId)) {
				throw "edi returned a workflow without a valid ID for $job."
			}
			$workflows.Add([pscustomobject]@{
				Job = $job
				Id = $workflowId.ToString()
				Title = $workflow.title
				Component = $workflow.componentName
				Status = $workflow.statusCode
				EarliestStart = $workflow.earliestStartDate
				Order = $workflows.Count
			})
		}
	}

	$statusArguments = if ($statusCodes.Count -lt $statusNames.Count) { @('--status') + $statusCodes } else { @() }
	$taskRequests = @(foreach ($workflow in $workflows) {
		New-EdiRequest "the tasks of workflow $($workflow.Id) in $($workflow.Job)" `
			(@('--format', 'json', '--fields', $jobTaskFields, 'task', 'list', $workflow.Id) + $statusArguments) @{ Workflow = $workflow }
	})
	@(foreach ($result in (Invoke-EdiBatch $taskRequests)) {
		$workflow = $result.Request.Context.Workflow
		if ($result.NotFound) {
			Write-Diagnostic "ediProd did not find $($result.Request.Label)."
			continue
		}
		foreach ($task in @($result.Data)) {
			New-TaskRecord -Task $task -JobNumber $workflow.Job -StatusCode $task.statusCode -Startable $task.startable -TaskAssignee $task.staff `
				-JobTitle $jobTitles[$workflow.Job] -Workflow $workflow.Title -Component $workflow.Component `
				-WorkflowStatus $workflow.Status -WorkflowEarliestStart $workflow.EarliestStart -WorkflowOrder $workflow.Order
		}
	})
}

function Test-TaskFilter {
	param([pscustomobject]$Task)
	if ($Task.Status -notin $statusCodes) { return $false }
	if ($Startable -eq 'Yes' -and -not $Task.Startable) { return $false }
	if ($Startable -eq 'No' -and $Task.Startable) { return $false }
	if (-not $jobMode -and $jobTypes -notcontains (Get-JobPrefix $Task.JobNumber)) { return $false }
	if ($capabilityFilter -and $Task.Capability -notin $capabilityFilter) { return $false }
	if ($titleTerms.Count) {
		$jobTitle = [string]$Task.JobTitle
		if (-not ($titleTerms | Where-Object { $jobTitle.Contains($_, [StringComparison]::OrdinalIgnoreCase) })) { return $false }
	}
	if (($jobMode -or $boardMode) -and -not $anyAssignee) {
		$isMatch = ($Task.Assignee -and $Task.Assignee -in $script:selectedStaff) -or ($wantPool -and -not $Task.Assignee)
		if (-not $isMatch) { return $false }
	}
	$true
}

function Get-FilterSummary {
	$parts = [System.Collections.Generic.List[string]]::new()
	$parts.Add(@{ Yes = 'startable'; No = 'not startable'; Any = 'any startability' }[$Startable])
	$parts.Add('status ' + (($statusCodes | ForEach-Object { $statusNames[$_] }) -join ', '))
	if ($jobMode) {
		$parts.Add('jobs ' + ($jobNumbers -join ', '))
	} else {
		if ($boardMode) {
			$parts.Add("board $($script:boardInfo.Name), $(if ($script:channelCode) { "channel $($script:channelCode)" } else { 'your channel' })")
		}
		$parts.Add('type ' + ($jobTypes -join ', '))
	}
	$who = [System.Collections.Generic.List[string]]::new()
	foreach ($code in $script:selectedStaff) { $who.Add($code) }
	if ($wantPool) {
		$poolCount = $script:poolCapabilities.Count
		$who.Add($(if ($jobMode -or $boardMode) { 'unassigned' } elseif ($poolCount -eq 1) { "the unclaimed $($script:poolCapabilities[0]) pool" } else { "unclaimed pools of $poolCount capabilities" }))
	}
	if ($anyAssignee) { $who.Add('anyone') }
	$parts.Add('assignee ' + ($who -join ' or '))
	if ($capabilityFilter) { $parts.Add('capability ' + ($capabilityFilter -join ', ')) }
	if ($titleTerms.Count) { $parts.Add('title contains "' + ($titleTerms -join '" or "') + '"') }
	if ($IncludeOffBoard -and -not $jobMode -and -not $boardMode) { $parts.Add('off-board included') }
	$parts -join '; '
}

function Format-Style {
	param([string]$Text, [string]$Style)
	if (-not $script:useColor -or -not $Text) { return $Text }
	"$Style$Text$($PSStyle.Reset)"
}

function Format-Link {
	param([string]$Text, [string]$Url)
	if ($script:useHyperlinks -and $Text -and $Url) { $PSStyle.FormatHyperlink($Text, [uri]$Url) } else { $Text }
}

function Get-TaskLineWidths {
	param([object[]]$Tasks)
	$widths = @{ Assignee = 4; Capability = 3; Status = 9 }
	foreach ($task in $Tasks) {
		$widths.Assignee = [Math]::Max($widths.Assignee, ([string]$task.Assignee).Length)
		$widths.Capability = [Math]::Max($widths.Capability, ([string]$task.Capability).Length)
		$widths.Status = [Math]::Max($widths.Status, ([string]$task.StatusName).Length)
	}
	$widths
}

function Format-JobHeader {
	param([object]$Job)
	"$(Format-Style $Job.JobNumber "$($PSStyle.Bold)$($PSStyle.Foreground.BrightCyan)")  $(Format-Style $Job.JobTitle $PSStyle.Bold)"
}

# One task line of the text output and of the menu. The menu opens tasks with Enter, so its titles are not links.
function Format-TaskLine {
	param([object]$Task, [hashtable]$Widths, [switch]$NoLink)
	$marker = if ($Task.Startable) { Format-Style '>' $PSStyle.Foreground.Green } else { ' ' }
	$who = $Task.Assignee ?? $(if ($Task.Capability) { 'pool' } else { '-' })
	$statusText = ([string]$Task.StatusName).PadRight($Widths.Status)
	$statusStyle = switch ($Task.Status) { 'WRK' { $PSStyle.Foreground.Green } 'SUS' { $PSStyle.Foreground.Yellow } { $_ -in 'CLS', 'CAN' } { $PSStyle.Foreground.BrightBlack } default { '' } }
	# Board mode shows the zone as a group above the task.
	$context = (@(
		((@($Task.Workflow, $Task.Component) | Where-Object { $_ }) -join ' / ')
		$(if ($Task.HasPriority) { 'priority' })
		$Task.Criticality
	) | Where-Object { $_ }) -join ', '
	$label = $Task.Description ?? $Task.Type ?? 'Task'
	$title = if ($NoLink) { $label } else { Format-Link $label $Task.TaskUrl }
	$line = "$marker $(Format-Style $statusText $statusStyle) $($who.PadRight($Widths.Assignee)) $(([string]$Task.Capability).PadRight($Widths.Capability)) $(([string]$Task.Type).PadRight(3)) $title"
	if ($context) { $line += "  $(Format-Style "[$context]" $PSStyle.Foreground.BrightBlack)" }
	$line
}

function Format-Penetration {
	param([object]$Value)
	"$([Math]::Round([double]$Value))%"
}

# Board mode groups the jobs by zone, as the board command does. A job with tickets in two zones shows in both,
# with the tasks of each zone. In a zone, the job with the highest buffer penetration comes first.
function Get-ZoneGroups {
	param([object[]]$Jobs)
	$zones = @(Get-PaveZones)
	$known = @($zones | Where-Object Name | ForEach-Object Name)
	foreach ($zone in $zones) {
		$zoneJobs = @(foreach ($job in $Jobs) {
			$zoneTasks = @($job.Tasks | Where-Object { if ($zone.Name) { $_.Zone -eq $zone.Name } else { $_.Zone -notin $known } })
			if ($zoneTasks.Count) {
				[pscustomobject]@{
					JobNumber = $job.JobNumber
					JobTitle = $job.JobTitle
					JobId = $job.JobId
					Url = $job.Url
					Tasks = $zoneTasks
					BufferPenetration = ($zoneTasks | Measure-Object BufferPenetration -Maximum).Maximum
				}
			}
		})
		# As on the board, the four zones show even when they are empty; the group without a zone shows only with tasks.
		if (-not $zone.Name -and -not $zoneJobs.Count) { continue }
		[pscustomobject]@{
			Zone = $zone
			Jobs = @($zoneJobs | Sort-Object @{ Expression = 'BufferPenetration'; Descending = $true }, JobNumber)
			TaskCount = [int]($zoneJobs | ForEach-Object { $_.Tasks.Count } | Measure-Object -Sum).Sum
		}
	}
}

function Get-ZoneCountText {
	param([object]$Group)
	if (-not $Group.Jobs.Count) { return 'no tasks' }
	"$($Group.Jobs.Count) $(if ($Group.Jobs.Count -eq 1) { 'job' } else { 'jobs' }), $($Group.TaskCount) $(if ($Group.TaskCount -eq 1) { 'task' } else { 'tasks' })"
}

function ConvertTo-TextOutput {
	param([object[]]$Jobs, [object[]]$Tasks)
	$widths = Get-TaskLineWidths $Tasks
	$taskCount = $Tasks.Count
	$gray = $PSStyle.Foreground.BrightBlack
	$groups = if ($boardMode -and $Jobs.Count) { @(Get-ZoneGroups $Jobs) } else { @([pscustomobject]@{ Zone = $null; Jobs = $Jobs }) }
	foreach ($group in $groups) {
		# In board mode, a zone line comes first, and its jobs follow with an indent and their buffer penetration.
		$indent = ''
		if ($group.Zone) {
			"$(Format-Style $group.Zone.Label $group.Zone.Color)  $(Format-Style (Get-ZoneCountText $group) $gray)"
			if (-not $group.Jobs.Count) { '' }
			$indent = '  '
		}
		foreach ($job in $group.Jobs) {
			$penetration = if ($group.Zone) { "$(Format-Style (Format-Penetration $job.BufferPenetration).PadLeft(5) $group.Zone.Color) " } else { '' }
			# A terminal with hyperlinks opens the titles; elsewhere the addresses follow on separate lines.
			"$indent$penetration$(Format-Link (Format-JobHeader $job) $job.Url)"
			if (-not $script:useHyperlinks) {
				"$indent  $(Format-Style ($job.Url ?? '(no link)') $gray)"
			}
			foreach ($task in $job.Tasks) {
				"$indent  $(Format-TaskLine $task $widths)"
				if (-not $script:useHyperlinks) {
					"$indent      $(Format-Style $task.TaskUrl $gray)"
				}
			}
			''
		}
	}
	$jobWord = if ($Jobs.Count -eq 1) { 'job' } else { 'jobs' }
	$taskWord = if ($taskCount -eq 1) { 'task' } else { 'tasks' }
	$summary = if ($Jobs.Count) { "$($Jobs.Count) $jobWord, $taskCount $taskWord" } else { 'No tasks found' }
	$linkHint = if ($script:useHyperlinks -and $Jobs.Count) { ' Ctrl+click a title to open it in ediProd.' } else { '' }
	Format-Style "$summary ($(Get-FilterSummary)). '>' marks a startable task.$linkHint" $PSStyle.Foreground.BrightBlack
}

function ConvertTo-MarkdownText {
	param([string]$Text)
	if (-not $Text) { return '' }
	$Text -replace '([\\`*_\[\]<>|])', '\$1'
}

function ConvertTo-MarkdownOutput {
	param([object[]]$Jobs)
	foreach ($job in $Jobs) {
		$header = ("$($job.JobNumber) $(ConvertTo-MarkdownText $job.JobTitle)").Trim()
		"- $(if ($job.Url) { "[$header]($($job.Url))" } else { $header })"
		foreach ($task in $job.Tasks) {
			$facts = @(
				$task.StatusName
				$(if ($task.Startable) { 'startable' } else { 'not startable' })
				$(if ($task.Assignee) { "assignee $($task.Assignee)" } else { 'unassigned' })
				$(if ($task.Capability) { "capability $($task.Capability)" })
				$(if ($task.Type) { "type $($task.Type)" })
				$(if ($task.Zone) { "zone $($task.Zone)" })
				$(if ($null -ne $task.BufferPenetration) { "buffer penetration $(Format-Penetration $task.BufferPenetration)" })
				$(if ($task.HasPriority) { 'priority' })
				$(if ($task.Criticality) { "criticality $($task.Criticality)" })
			) | Where-Object { $_ }
			$context = (@($task.Workflow, $task.Component) | Where-Object { $_ }) -join ' / '
			$line = "  - [$(ConvertTo-MarkdownText ($task.Description ?? $task.Type ?? 'Task'))]($($task.TaskUrl)) ($($facts -join ', '))"
			if ($context) { $line += ". Workflow: $(ConvertTo-MarkdownText $context)" }
			$line
		}
	}
	if (-not $Jobs.Count) { "No tasks found ($(Get-FilterSummary))." }
}

# ---- Menu ----
# In an interactive console, Text output is an fzf menu. Its right pane shows the selected job or task at once,
# then background GetWIs -PreviewFile runs add the task notes and the job description from edi. They save them
# for the next view. The tasks of a job share one saved description, so a move to another task of the same job
# shows it at once.

$previewAnsi = @{
	Reset = "$([char]27)[0m"
	Bold = "$([char]27)[1m"
	Section = "$([char]27)[1;36m"
	NoBold = "$([char]27)[22m"
	Italic = "$([char]27)[3m"
	NoItalic = "$([char]27)[23m"
	Gray = "$([char]27)[90m"
	Red = "$([char]27)[31m"
	Green = "$([char]27)[32m"
	Yellow = "$([char]27)[33m"
	Link = "$([char]27)[4;36m"
	NoLink = "$([char]27)[24;39m"
}
$jobDescriptionFields = @{
	workitem = 'number,title,status,product,area,module,changeType,description'
	incident = 'number,title,status,criticality,product,module,reportedOrgName,description'
	project = 'number,title,status,stage,priority,managerName,details'
}

function Format-PreviewLink {
	param([string]$Text, [string]$Url)
	if (-not $Url) { return $Text }
	$esc = [char]27
	"$esc]8;;$Url$esc\$($previewAnsi.Link)$Text$($previewAnsi.NoLink)$esc]8;;$esc\"
}

function Format-PreviewTime {
	param([object]$Value)
	$time = [datetime]::MinValue
	$styles = [Globalization.DateTimeStyles]::AssumeUniversal -bor [Globalization.DateTimeStyles]::AdjustToUniversal
	if ([string]::IsNullOrWhiteSpace([string]$Value) -or -not [datetime]::TryParse([string]$Value, [cultureinfo]::InvariantCulture, $styles, [ref]$time)) { return $null }
	$time.ToLocalTime().ToString('dd-MMM-yyyy HH:mm', [cultureinfo]::InvariantCulture)
}

# Converts the Markdown that edi writes to terminal text. Links become hyperlinks, with a numbered list of the
# addresses whose text differs, so that they also work where the terminal does not show hyperlinks.
function ConvertFrom-EdiMarkdown {
	param([string]$Text)
	if ([string]::IsNullOrWhiteSpace($Text)) { return '' }
	$links = [System.Collections.Generic.List[object]]::new()
	$text = ($Text -replace "`r", '') -replace "[$([char]0x200B)$([char]0xFEFF)]", '' -replace "$([char]0xA0)", ' ' -replace '[\x00-\x09\x0B-\x1F\x7F]', ' ' -replace "[$([char]0xE000)-$([char]0xE0FF)]", ' '
	# Escaped characters, such as \* or \( in an address, become placeholders, so that they are not read as Markdown.
	$escapable = '\`*_{}[]()#+-.!|<>~'
	$text = [regex]::Replace($text, '\\([\\`*_{}\[\]()#+\-.!|<>~])', { param($match) [string][char](0xE000 + $escapable.IndexOf([char]$match.Groups[1].Value)) })
	$restore = { param($value) [regex]::Replace($value, "[$([char]0xE000)-$([char]0xE0FF)]", { param($match) [string]$escapable[[int]$match.Value[0] - 0xE000] }) }
	$text = [regex]::Replace($text, '!?\[([^\]]*)\]\(([^)\s]+)\)', {
		param($match)
		$label = (& $restore $match.Groups[1].Value).Trim()
		$url = & $restore $match.Groups[2].Value
		if ($url -notmatch '^https?://') { return $label }
		$links.Add([pscustomobject]@{ Label = $label; Url = $url })
		"$([char]1)$($links.Count - 1)$([char]1)"
	})
	$text = [regex]::Replace($text, '<(https?://[^>\s]+)>', {
		param($match)
		$url = & $restore $match.Groups[1].Value
		$links.Add([pscustomobject]@{ Label = $url; Url = $url })
		"$([char]1)$($links.Count - 1)$([char]1)"
	})
	$style = {
		param($match, $open, $close)
		$content = $match.Groups[1].Value
		if (-not $content.Trim()) { return $match.Value }
		# Spaces and line breaks inside the markers stay outside the style.
		$lead = $content.Substring(0, $content.Length - $content.TrimStart().Length)
		$trail = $content.Substring($content.TrimEnd().Length)
		"$lead$open$($content.Trim())$close$trail"
	}
	$text = [regex]::Replace($text, '(?m)^#{1,6}[ \t]+(.+)$', { param($match) "$([char]2)$($match.Groups[1].Value)$([char]3)" })
	$text = [regex]::Replace($text, '(?s)\*\*(.+?)\*\*', { param($match) & $style $match ([char]2) ([char]3) })
	$text = [regex]::Replace($text, '(?<![\w*])\*(?=[^\s*])([^*\n]+?)(?<=[^\s*])\*(?![\w*])', { param($match) & $style $match ([char]4) ([char]5) })
	$text = [regex]::Replace($text, '(?<!\w)_(?=\S)([^_\n]+?)(?<=\S)_(?!\w)', { param($match) & $style $match ([char]4) ([char]5) })
	$text = & $restore $text
	$text = (($text -split "`n") | ForEach-Object { $_.TrimEnd() }) -join "`n"
	$text = ($text -replace '\n{3,}', "`n`n").Trim()
	# Plain addresses become hyperlinks; closing punctuation stays text.
	$text = [regex]::Replace($text, 'https?://[^\s<>"\x01-\x05]+', {
		param($match)
		$url = $match.Value
		$tail = ''
		while ($url.Length -gt 8 -and '.,;:!?)]'''.Contains($url[-1])) {
			$tail = $url[-1] + $tail
			$url = $url.Substring(0, $url.Length - 1)
		}
		"$(Format-PreviewLink $url $url)$tail"
	})
	$text = $text.Replace([string][char]2, $previewAnsi.Bold).Replace([string][char]3, $previewAnsi.NoBold).Replace([string][char]4, $previewAnsi.Italic).Replace([string][char]5, $previewAnsi.NoItalic)
	$footnotes = [System.Collections.Generic.List[string]]::new()
	$text = [regex]::Replace($text, '\x01(\d+)\x01', {
		param($match)
		$link = $links[[int]$match.Groups[1].Value]
		if (-not $link.Label -or $link.Label -eq $link.Url) { return Format-PreviewLink $link.Url $link.Url }
		$footnotes.Add($link.Url)
		"$(Format-PreviewLink $link.Label $link.Url)$($previewAnsi.Gray)[$($footnotes.Count)]$($previewAnsi.Reset)"
	})
	if ($footnotes.Count) {
		$text += "`n`n$($previewAnsi.Gray)Links$($previewAnsi.Reset)"
		for ($index = 0; $index -lt $footnotes.Count; $index++) {
			$text += "`n$($previewAnsi.Gray)[$($index + 1)]$($previewAnsi.Reset) $(Format-PreviewLink $footnotes[$index] $footnotes[$index])"
		}
	}
	$text
}

# Returns the result of an edi process of the preview that has exited, and disposes the process.
function Receive-EdiText {
	param([pscustomobject]$Item)
	try {
		# The output can still be on its way after the exit.
		$Item.Process.WaitForExit()
		[pscustomobject]@{ ExitCode = $Item.Process.ExitCode; Stdout = $Item.Stdout.GetAwaiter().GetResult(); Stderr = $Item.Stderr.GetAwaiter().GetResult() }
	} finally {
		$Item.Process.Dispose()
	}
}

function Get-PreviewFailure {
	param([pscustomobject]$Result, [string]$What)
	$reason = if (Test-EdiAuthFailure $Result) { 'the edi CLI is not signed in; run EdiLogin' } else { ConvertTo-CleanText $Result.Stderr }
	[pscustomobject]@{ Saved = $false; Text = "$($previewAnsi.Red)edi could not read $($What): $reason$($previewAnsi.Reset)" }
}

# The edi arguments that read one part of a preview: the notes of a task, or the description of a WI, CS, or PRJ job.
function Get-PreviewArguments {
	param([pscustomobject]$Part)
	if ($Part.Kind -eq 'task') { return @('task', 'notes', 'read', $Part.Id) }
	$entity = $jobEntities[(Get-JobPrefix $Part.Id)]
	@('--format', 'json', '--fields', $jobDescriptionFields[$entity], $entity, 'get', $Part.Id)
}

function Get-TaskNotesPreview {
	param([pscustomobject]$Result)
	if ($Result.ExitCode -ne 0) { return Get-PreviewFailure $Result 'the notes' }
	$notes = ([string]$Result.Stdout).Trim()
	$text = if (-not $notes -or $notes -eq 'No notes found.') { "$($previewAnsi.Gray)No notes.$($previewAnsi.Reset)" } else { ConvertFrom-EdiMarkdown $notes }
	[pscustomobject]@{ Saved = $true; Text = $text }
}

function Get-JobDescriptionPreview {
	param([string]$JobNumber, [pscustomobject]$Result)
	if ($Result.ExitCode -ne 0) { return Get-PreviewFailure $Result 'the job' }
	$job = $Result.Stdout | ConvertFrom-Json -DateKind String
	$labels = [ordered]@{ status = 'Status'; criticality = 'Criticality'; priority = 'Priority'; stage = 'Stage'; product = 'Product'; area = 'Area'; module = 'Module'; changeType = 'Change type'; reportedOrgName = 'Reported by'; managerName = 'Manager' }
	$lines = [System.Collections.Generic.List[string]]::new()
	foreach ($name in $labels.Keys) {
		$value = ConvertTo-CleanText $job.$name
		if ($value) { $lines.Add((Format-PreviewField $labels[$name] $value)) }
	}
	$description = ConvertFrom-EdiMarkdown ([string]($job.description ?? $job.details))
	if ($lines.Count) { $lines.Add('') }
	$lines.Add("$($previewAnsi.Bold)$(Get-JobKindName $JobNumber) description$($previewAnsi.Reset)")
	$lines.Add($(if ($description) { $description } else { "$($previewAnsi.Gray)No description.$($previewAnsi.Reset)" }))
	[pscustomobject]@{ Saved = $true; Text = $lines -join "`n" }
}

# The preview writes the index of the focused menu line to focus.txt. When the file cannot be read, assume the focus.
function Test-PreviewFocus {
	param([string]$Directory, [string[]]$Indexes)
	# The preview empties the file before it writes the index, so an empty file is read again.
	for ($attempt = 1; $attempt -le 3; $attempt++) {
		try {
			$stream = [IO.File]::Open((Join-Path $Directory 'focus.txt'), 'Open', 'Read', 'ReadWrite, Delete')
			try {
				$focused = [IO.StreamReader]::new($stream).ReadToEnd() -replace '[\s"]', ''
			} finally {
				$stream.Dispose()
			}
		} catch {
			return $true
		}
		if ($focused) { return $focused -in $Indexes }
		Start-Sleep -Milliseconds 30
	}
	$true
}

# A run that reads a part of a preview owns the mutex of the part. Windows releases it when the run ends, and unlike a
# file in the preview folder, it does not keep the menu from deleting the folder.
function New-PreviewMutex {
	param([string]$Path)
	$hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Path.ToLowerInvariant())))
	[Threading.Mutex]::new($false, "Local\GetWIs-preview-$hash")
}

function Enter-PreviewMutex {
	param([Threading.Mutex]$Mutex, [int]$Milliseconds)
	try {
		$Mutex.WaitOne($Milliseconds)
	} catch [Threading.AbandonedMutexException] {
		# A run ended without a release: the mutex is now owned.
		$true
	}
}

# Sends an action to the fzf of the menu, which listens on the port in FZF_PORT. Returns $false when there is no such
# fzf, for example after the menu has ended.
function Send-FzfAction {
	param([string]$Action)
	if (-not $env:FZF_PORT) { return $false }
	try {
		if (-not $script:fzfClient) {
			$script:fzfClient = [System.Net.Http.HttpClient]::new()
			$script:fzfClient.Timeout = [TimeSpan]::FromSeconds(2)
		}
		$request = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Post, "http://127.0.0.1:$($env:FZF_PORT)/")
		if ($env:FZF_API_KEY) { [void]$request.Headers.TryAddWithoutValidation('x-api-key', $env:FZF_API_KEY) }
		$request.Content = [System.Net.Http.StringContent]::new($Action)
		$response = $script:fzfClient.Send($request)
		try {
			$response.IsSuccessStatusCode
		} finally {
			$response.Dispose()
		}
	} catch {
		$false
	}
}

function Write-PreviewPart {
	param([string]$Path, [string]$Text)
	# The preview can read the file at any moment, so the file appears in one step.
	$temporary = "$Path.$PID.tmp"
	[IO.File]::WriteAllText($temporary, $Text, [System.Text.UTF8Encoding]::new($false))
	for ($attempt = 1; ; $attempt++) {
		try {
			[IO.File]::Move($temporary, $Path, $true)
			return
		} catch [System.IO.IOException], [System.UnauthorizedAccessException] {
			# The preview reads the old file.
			if ($attempt -ge 5) { throw }
			Start-Sleep -Milliseconds 50
		}
	}
}

# Runs in the background of the menu when a focused line misses an edi part of its preview: the notes of its task,
# or the description of its job, which the job line and all tasks of the job share. $Path is the preview file of the
# line. Reads the missing parts at the same time, then tells fzf to show them if a line that shows them has the focus.
function Invoke-PreviewFile {
	param([string]$Path)
	$directory = [IO.Path]::GetDirectoryName($Path)
	$index = [IO.Path]::GetFileNameWithoutExtension($Path)
	$spec = $null
	$jobSpec = $null
	try {
		$spec = Get-Content -LiteralPath ([IO.Path]::ChangeExtension($Path, '.json')) -Raw | ConvertFrom-Json
		if ($spec.Job) { $jobSpec = Get-Content -LiteralPath ([IO.Path]::ChangeExtension($spec.Job.Path, '.json')) -Raw | ConvertFrom-Json }
	} catch {
		# The line has no edi part, or the menu has ended and deleted its folder.
		return
	}
	# A person who scrolls has moved on before this process starts: skip the lines they passed.
	if (-not (Test-PreviewFocus $directory @($index))) { return }
	$parts = @(@(
		if ($spec.Task) { [pscustomobject]@{ Kind = 'task'; Path = [string]$spec.Task.Path; Id = [string]$spec.Task.TaskId; Indexes = @($index) } }
		if ($spec.Job) { [pscustomobject]@{ Kind = 'job'; Path = [string]$spec.Job.Path; Id = [string]$spec.Job.Job; Indexes = @($jobSpec.Nodes | ForEach-Object { [string]$_ }) } }
	) | Where-Object { -not (Test-Path -LiteralPath $_.Path -PathType Leaf) })
	# fzf starts this run only for a missing part, so another run has saved it since then. Its refresh can have gone to
	# a menu that has ended before this one showed.
	if (-not $parts.Count) { return 'refresh-preview' }
	foreach ($part in $parts) {
		$part | Add-Member Mutex (New-PreviewMutex $part.Path)
		$part | Add-Member Owned $false
		$part | Add-Member Run $null
		$part | Add-Member Deadline $null
	}
	$pending = [System.Collections.Generic.List[object]]::new($parts)
	# A run owns the mutex of a part only while it reads the part. Another run can read a part for an earlier focus,
	# or for a menu that has ended before it could show the part, such as the menu before a fold. This run waits for it
	# while its own line has the focus, then reads the part itself if that run saved nothing. fzf runs at most three
	# background commands of the focus binding at a time, so a run does not wait for a line that has lost the focus:
	# the run that reads the part refreshes the other lines of the job.
	$release = {
		param($part)
		$part.Mutex.ReleaseMutex()
		$part.Owned = $false
		[void]$pending.Remove($part)
	}
	# fzf takes the output of this run only when the run ends, so a saved part is shown through the fzf port at once.
	# The output at the end refreshes the preview when fzf cannot be reached.
	$refresh = @{ Pending = $false }
	$show = {
		param($part)
		if ((Test-PreviewFocus $directory $part.Indexes) -and -not (Send-FzfAction 'refresh-preview')) { $refresh.Pending = $true }
	}
	$waitUntil = [DateTime]::UtcNow.AddSeconds(90)
	try {
		# The menu deletes its folder when it ends: the parts have no use then.
		while ($pending.Count -and [IO.Directory]::Exists($directory)) {
			foreach ($part in @($pending)) {
				if ($part.Run) {
					$timedOut = [DateTime]::UtcNow -ge $part.Deadline
					if (-not $part.Run.Process.HasExited -and -not $timedOut) { continue }
					$content = try {
						if ($timedOut -and -not $part.Run.Process.HasExited) {
							$part.Run.Process.Kill($true)
							$part.Run.Process.Dispose()
							throw 'edi did not answer in 60 seconds.'
						}
						$result = Receive-EdiText $part.Run
						if ($part.Kind -eq 'task') { Get-TaskNotesPreview $result } else { Get-JobDescriptionPreview $part.Id $result }
					} catch {
						[pscustomobject]@{ Saved = $false; Text = "$($previewAnsi.Red)GetWIs could not read edi: $(ConvertTo-CleanText $_.Exception.Message)$($previewAnsi.Reset)" }
					}
					$part.Run = $null
					# A failure goes to the .err file, so the next focus tries again.
					try {
						Write-PreviewPart ([IO.Path]::ChangeExtension($part.Path, $(if ($content.Saved) { '.more' } else { '.err' }))) $content.Text
						& $show $part
					} catch {
						# The menu has ended and deleted its folder.
					}
					& $release $part
					continue
				}
				if ([DateTime]::UtcNow -ge $waitUntil -or -not (Test-PreviewFocus $directory @($index))) {
					[void]$pending.Remove($part)
					continue
				}
				if (-not (Enter-PreviewMutex $part.Mutex 0)) { continue }
				$part.Owned = $true
				# Another run has saved the part since the check above.
				if (Test-Path -LiteralPath $part.Path -PathType Leaf) {
					& $show $part
					& $release $part
					continue
				}
				try {
					if (-not $script:ediLauncher) { $script:ediLauncher = Resolve-EdiLauncher }
					$part.Run = Start-EdiProcess (New-EdiRequest 'the preview' (Get-PreviewArguments $part))
					$part.Deadline = [DateTime]::UtcNow.AddSeconds(60)
				} catch {
					try {
						Write-PreviewPart ([IO.Path]::ChangeExtension($part.Path, '.err')) "$($previewAnsi.Red)GetWIs could not read edi: $(ConvertTo-CleanText $_.Exception.Message)$($previewAnsi.Reset)"
						& $show $part
					} catch {
						# The menu has ended and deleted its folder.
					}
					& $release $part
				}
			}
			if ($pending.Count) { Start-Sleep -Milliseconds 100 }
		}
	} finally {
		foreach ($part in $parts) {
			if ($part.Run) {
				if (-not $part.Run.Process.HasExited) { $part.Run.Process.Kill($true) }
				$part.Run.Process.Dispose()
			}
			if ($part.Owned) { $part.Mutex.ReleaseMutex() }
			$part.Mutex.Dispose()
		}
	}
	# fzf reads this output as its actions.
	if ($refresh.Pending -and (Test-PreviewFocus $directory @($parts | ForEach-Object { $_.Indexes }))) { 'refresh-preview' }
}

function Get-JobKindName {
	param([string]$JobNumber)
	switch (Get-JobPrefix $JobNumber) { 'WI' { 'Work item' } 'CS' { 'Incident' } 'PRJ' { 'Project' } default { 'Job' } }
}

function Format-PreviewField {
	param([string]$Label, [string]$Value)
	"$($previewAnsi.Gray)$($Label.PadRight(12))$($previewAnsi.Reset)$Value"
}

# The heading of a job in the right pane: what the job is, its number, and its title.
function Format-PreviewJobHeader {
	param([object]$Job)
	"$($previewAnsi.Section)$(Get-JobKindName $Job.JobNumber) $(Format-PreviewLink $Job.JobNumber $Job.Url)$($previewAnsi.Reset)  $($previewAnsi.Bold)$($Job.JobTitle)$($previewAnsi.Reset)"
}

# The job part of a task preview starts with this text. The job description from edi follows it.
function Get-PreviewJobHead {
	param([object]$Job)
	$text = "`n`n$(Format-PreviewJobHeader $Job)`n"
	if ($Job.Url) { $text += "$(Format-PreviewField 'Job link' (Format-PreviewLink $Job.Url $Job.Url))`n" }
	$text
}

function Get-MenuPreview {
	param([object]$Node)
	$lines = [System.Collections.Generic.List[string]]::new()
	$field = { param($label, $value) if ($value) { $lines.Add((Format-PreviewField $label $value)) } }
	$taskLine = {
		param($task, $indent)
		$mark = if ($task.Startable) { "$($previewAnsi.Green)>$($previewAnsi.Reset)" } else { ' ' }
		"$indent$mark $(([string]$task.StatusName).PadRight(10)) $(Format-PreviewLink ($task.Description ?? $task.Type ?? 'Task') $task.TaskUrl)"
	}
	if ($Node.Kind -eq 'Zone') {
		$lines.Add("$($Node.Zone.Color)$($Node.Zone.Label)$($previewAnsi.Reset)  $($previewAnsi.Gray)$($Node.Zone.Range)$($previewAnsi.Reset)")
		$lines.Add('')
		if (-not $Node.Group.Jobs.Count) { $lines.Add("$($previewAnsi.Gray)No tasks in this zone.$($previewAnsi.Reset)") }
		foreach ($zoneJob in $Node.Group.Jobs) {
			$lines.Add("$((Format-Penetration $zoneJob.BufferPenetration).PadLeft(5))  $(Format-PreviewLink $zoneJob.JobNumber $zoneJob.Url)  $($zoneJob.JobTitle)")
			foreach ($task in $zoneJob.Tasks) { $lines.Add((& $taskLine $task '       ')) }
		}
		$lines.Add('')
		$lines.Add("$($previewAnsi.Gray)Enter folds or unfolds the zone.$($previewAnsi.Reset)")
		return $lines -join "`n"
	}
	$zoneText = if ($Node.Zone) { "$($Node.Zone.Label), buffer penetration $(Format-Penetration $(if ($Node.Task) { $Node.Task.BufferPenetration } else { $Node.Job.BufferPenetration }))" }
	$job = $Node.Job
	if ($Node.Kind -eq 'Job') {
		# The job description from edi follows this text.
		$lines.Add((Format-PreviewJobHeader $job))
		$lines.Add('')
		foreach ($task in $job.Tasks) { $lines.Add((& $taskLine $task '')) }
		$lines.Add('')
		& $field 'Zone' $zoneText
		& $field 'Job link' (Format-PreviewLink $job.Url $job.Url)
		$lines.Add('')
		return $lines -join "`n"
	}
	# The task notes from edi follow this text, and then the job part: Get-PreviewJobHead and the job description.
	$task = $Node.Task
	$lines.Add("$($previewAnsi.Section)Task$($previewAnsi.Reset)  $($previewAnsi.Bold)$(Format-PreviewLink ($task.Description ?? $task.Type ?? 'Task') $task.TaskUrl)$($previewAnsi.Reset)")
	$lines.Add('')
	$startable = if ($task.Startable) { "$($previewAnsi.Green)yes$($previewAnsi.Reset)" }
		elseif ($task.WorkflowStatus -eq $blockedWorkflowStatus) { "$($previewAnsi.Yellow)no, its workflow is blocked$($previewAnsi.Reset)" }
		else { "$($previewAnsi.Yellow)no$($previewAnsi.Reset)" }
	& $field 'Status' "$($task.StatusName)$(if ($task.Status -and $task.Status -ne $task.StatusName) { " ($($task.Status))" })"
	& $field 'Startable' $startable
	& $field 'Assignee' ($task.Assignee ?? 'unassigned')
	& $field 'Capability' $task.Capability
	& $field 'Type' $task.Type
	& $field 'Workflow' ((@($task.Workflow, $(if ($task.WorkflowStatus) { "($($task.WorkflowStatus))" })) | Where-Object { $_ }) -join ' ')
	& $field 'Component' $task.Component
	& $field 'Sequence' $task.Sequence
	& $field 'Zone' ($zoneText ?? $task.Zone)
	& $field 'Priority' $(if ($task.HasPriority) { "$($previewAnsi.Red)yes$($previewAnsi.Reset)" })
	& $field 'Criticality' $task.Criticality
	& $field 'Released' (Format-PreviewTime $task.ReleasedAt)
	& $field 'Task link' (Format-PreviewLink $task.TaskUrl $task.TaskUrl)
	$lines.Add('')
	$lines.Add("$($previewAnsi.Bold)Task notes$($previewAnsi.Reset)")
	$lines -join "`n"
}

# The preview files of a run live in its own temporary directory. Its lock marks the directory in use,
# so that a later run deletes only the directories of runs that ended without cleanup.
function New-MenuPreviewDirectory {
	$base = [IO.Path]::GetTempPath()
	foreach ($old in [IO.Directory]::GetDirectories($base, 'getwis-preview-*')) {
		if ([IO.Path]::GetFileName($old) -notmatch '^getwis-preview-[0-9a-f]{32}$') { continue }
		if ([IO.Directory]::GetCreationTimeUtc($old) -gt [DateTime]::UtcNow.AddMinutes(-1)) { continue }
		try {
			$probe = [IO.File]::Open((Join-Path $old '.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
			$probe.Dispose()
			[IO.Directory]::Delete($old, $true)
		} catch {
			Write-Trace "Keeping '$old': another GetWIs uses it."
		}
	}
	$directory = Join-Path $base "getwis-preview-$([guid]::NewGuid().ToString('N'))"
	$null = [IO.Directory]::CreateDirectory($directory)
	[pscustomobject]@{ Path = $directory; Lock = [IO.File]::Open((Join-Path $directory '.lock'), 'CreateNew', 'ReadWrite', 'None') }
}

function Add-MenuJobNodes {
	param([System.Collections.Generic.List[object]]$Nodes, [object]$Job, [object]$Zone, [bool]$IsLastJob)
	$Nodes.Add([pscustomobject]@{ Kind = 'Job'; Job = $Job; Task = $null; Zone = $Zone; Group = $null; Last = $IsLastJob; LastJob = $IsLastJob })
	for ($index = 0; $index -lt $Job.Tasks.Count; $index++) {
		$Nodes.Add([pscustomobject]@{ Kind = 'Task'; Job = $Job; Task = $Job.Tasks[$index]; Zone = $Zone; Group = $null; Last = $index -eq $Job.Tasks.Count - 1; LastJob = $IsLastJob })
	}
}

# One menu line. Board mode shows a tree of zones, jobs, and tasks; the other modes show jobs with their tasks.
function Format-MenuLine {
	param([object]$Node, [hashtable]$Widths, [bool]$Folded)
	$gray = $PSStyle.Foreground.BrightBlack
	if ($Node.Kind -eq 'Zone') {
		$mark = if ($Folded) { '+' } else { '-' }
		return "$(Format-Style "$mark $($Node.Zone.Label)" $Node.Zone.Color)  $(Format-Style "$(Get-ZoneCountText $Node.Group)$(if ($Folded) { ', folded' })" $gray)"
	}
	$prefix = if ($Node.Last) { "$([char]0x2514)$([char]0x2500) " } else { "$([char]0x251C)$([char]0x2500) " }
	if ($Node.Kind -eq 'Job') {
		if (-not $Node.Zone) { return Format-JobHeader $Node.Job }
		$penetration = (Format-Penetration $Node.Job.BufferPenetration).PadLeft(5)
		return "$(Format-Style $prefix $gray)$(Format-Style $penetration $Node.Zone.Color) $(Format-JobHeader $Node.Job)"
	}
	# In a zone, the tasks of a job hang below the job line.
	if ($Node.Zone) { $prefix = "$(if ($Node.LastJob) { '   ' } else { "$([char]0x2502)  " })$prefix" }
	"$(Format-Style $prefix $gray)$(Format-TaskLine $Node.Task $Widths -NoLink)"
}

# The values of a job line or a task line for the commands of the settings file.
function New-MenuCommandContext {
	param([object]$Node)
	$task = $Node.Task
	# A job line has no task. A property of $null is an error in strict mode, which a profile can turn on.
	$taskValues = if ($task) { @{ TaskKey = $task.TaskId; TaskUrl = $task.TaskUrl; TaskType = $task.Type; Capability = $task.Capability; TaskTitle = $task.Description } } else { @{} }
	New-JobCommandContext -JobNumber $Node.Job.JobNumber -JobKey $Node.Job.JobId -JobUrl $Node.Job.Url @taskValues
}

# Runs a command of the settings file for a menu line: the command of Key, or for x the command that the user selects
# in the list of the commands of the line. Returns a notice for the menu, or $null.
function Invoke-MenuCommand {
	param([object]$Node, [string]$Key, [object]$CommandSet)
	if ($Node.Kind -eq 'Zone') { return 'Select a job or a task to run a command.' }
	$task = $Node.Task
	$context = New-MenuCommandContext $Node
	$what = if ($task) { 'this task' } else { 'this job' }
	$commands = @($CommandSet.Commands)
	if ($Key -ne 'x') {
		$command = $commands | Where-Object { $_.Keys -ccontains $Key } | Select-Object -First 1
		if (-not $command) { return $null }
		$mismatch = Get-JobCommandMismatch $command $context
		if ($mismatch) { return "'$($command.Name)' does not apply to $($what): $mismatch" }
	} else {
		$applicable = @($commands | Where-Object { Test-JobCommandApplies $_ $context })
		$errors = @($CommandSet.Errors)
		$file = Split-Path -Leaf $ConfigFile
		if (-not $applicable.Count -and -not $errors.Count) {
			if ($commands.Count) { return "No command of $file applies to $what." }
			return "$file has no commands. ""board -Help"" shows how to add them."
		}
		# Without a command, the list shows the errors at the full width of the window; the menu header cuts them.
		$keys = if ($applicable.Count) { 'Enter run  Esc back' } else { "No valid command of $file applies to $what.  Esc back" }
		$title = if ($task) { $task.Description ?? $task.Type } else { $Node.Job.JobTitle }
		$header = "Commands for $($Node.Job.JobNumber): $title`n$keys"
		foreach ($line in (Format-JobCommandErrors $errors $(if ($applicable.Count) { 3 } else { 10 }))) { $header += "`n$(Format-Style $line $PSStyle.Foreground.Yellow)" }
		$style = @('--style=minimal', '--no-info', '--layout=reverse', '--pointer=>', '--gutter= ', '--color=pointer:green,fg+:green:bold,bg+:-1')
		$command = Select-JobCommand -Commands $applicable -Context $context -Header $header -Style $style -Color $script:useColor -Fzf {
			param($lines, $arguments)
			# The list reads its own options: defaults such as --preview or --multi would change it.
			$saved = @{}
			foreach ($name in 'FZF_DEFAULT_OPTS', 'FZF_DEFAULT_OPTS_FILE') { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
			try {
				foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $null) }
				$output = @($lines | fzf @arguments)
				[pscustomobject]@{ Output = $output; Code = $LASTEXITCODE }
			} finally {
				foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
			}
		}
		if (-not $command) { return $null }
	}
	(Invoke-JobCommand $command $context).Notice
}

function Show-TaskMenu {
	param([object[]]$Jobs, [string]$Summary)
	$nodes = [System.Collections.Generic.List[object]]::new()
	if ($boardMode) {
		foreach ($group in (Get-ZoneGroups $Jobs)) {
			$nodes.Add([pscustomobject]@{ Kind = 'Zone'; Job = $null; Task = $null; Zone = $group.Zone; Group = $group; Last = $false; LastJob = $false })
			for ($index = 0; $index -lt $group.Jobs.Count; $index++) {
				Add-MenuJobNodes $nodes $group.Jobs[$index] $group.Zone ($index -eq $group.Jobs.Count - 1)
			}
		}
	} else {
		foreach ($job in $Jobs) { Add-MenuJobNodes $nodes $job $null $false }
	}
	$widths = Get-TaskLineWidths @($Jobs | ForEach-Object { $_.Tasks })
	$preview = New-MenuPreviewDirectory
	$encoding = [System.Text.UTF8Encoding]::new($false)
	$shell = $env:SHELL
	$apiKey = $env:FZF_API_KEY
	try {
		$focusPath = Join-Path $preview.Path 'focus.txt'
		$loadingPath = Join-Path $preview.Path 'loading.txt'
		$emptyPath = Join-Path $preview.Path 'empty.txt'
		[IO.File]::WriteAllText($loadingPath, "$($previewAnsi.Gray)Loading...$($previewAnsi.Reset)", $encoding)
		[IO.File]::WriteAllText($emptyPath, '', $encoding)
		$writeJson = { param($path, $value) [IO.File]::WriteAllText($path, (ConvertTo-Json -Compress -Depth 4 -InputObject $value), $encoding) }
		$commandSet = Read-JobCommands $ConfigFile
		foreach ($problem in $commandSet.Errors) { Write-Diagnostic $problem }
		# The footer shows the keys of the commands for the selected line. It shares the width of the list, which is half
		# the window.
		$footerWidth = [Math]::Max(20, [int][Math]::Floor([Console]::WindowWidth / 2) - 4)
		$footers = [string[]]::new($nodes.Count)
		# The job part, shared by the job lines and the tasks of a job: job<n>.head, .more, .err, and .json, which lists
		# the lines that show the part.
		$jobParts = @{}
		$texts = [string[]]::new($nodes.Count)
		$fields = [string[]]::new($nodes.Count)
		for ($index = 0; $index -lt $nodes.Count; $index++) {
			$node = $nodes[$index]
			$basePath = Join-Path $preview.Path "$index.txt"
			# The edi parts follow this file in the pane, so the file ends with a line break.
			[IO.File]::WriteAllText($basePath, "$(Get-MenuPreview $node)`n", $encoding)
			# A zone has no edi parts, and a job line has no task part: these lines show the empty file instead.
			$taskPart = $emptyPath
			$jobHead = $emptyPath
			$jobPart = $emptyPath
			if ($node.Kind -ne 'Zone') {
				$jobNumber = $node.Job.JobNumber
				$job = $jobParts[$jobNumber]
				if (-not $job) {
					$name = "job$($jobParts.Count)"
					# edi reads the description of WI, CS, and PRJ jobs only.
					$job = [pscustomobject]@{
						Head = Join-Path $preview.Path "$name.head"
						Part = Join-Path $preview.Path "$name.more"
						Readable = [bool]$jobEntities[(Get-JobPrefix $jobNumber)]
						Nodes = [System.Collections.Generic.List[int]]::new()
					}
					$jobParts[$jobNumber] = $job
					[IO.File]::WriteAllText($job.Head, (Get-PreviewJobHead $node.Job), $encoding)
					if (-not $job.Readable) { [IO.File]::WriteAllText($job.Part, '', $encoding) }
				}
				$job.Nodes.Add($index)
				$jobPart = $job.Part
				# The background run reads the spec of the line: the parts that edi can read.
				$spec = @{}
				if ($job.Readable) { $spec.Job = @{ Path = $job.Part; Job = $jobNumber } }
				# A job line shows its heading at the top already.
				if ($node.Kind -eq 'Task') {
					$jobHead = $job.Head
					$taskPart = Join-Path $preview.Path "$index.more"
					if ($node.Task.HasNotes) {
						$spec.Task = @{ Path = $taskPart; TaskId = $node.Task.TaskId }
					} else {
						[IO.File]::WriteAllText($taskPart, "$($previewAnsi.Gray)No notes.$($previewAnsi.Reset)", $encoding)
					}
				}
				if ($spec.Count) { & $writeJson (Join-Path $preview.Path "$index.json") $spec }
			}
			# A zone line changes when the zone folds, so the loop below writes it.
			if ($node.Kind -ne 'Zone') { $texts[$index] = Format-MenuLine $node $widths $false }
			$footers[$index] = if ($node.Kind -ne 'Zone') { Format-JobCommandKeys $commandSet.Commands (New-MenuCommandContext $node) $footerWidth $useColor } else { '' }
			$footerPath = Join-Path $preview.Path "$index.keys"
			[IO.File]::WriteAllText($footerPath, $footers[$index], $encoding)
			# Field 2 is the preview file. Fields 3-4 are the saved task notes and their last edi failure; field 5 is the
			# heading of the job part, and fields 6-7 are the saved job description and its last failure. Field 8 is the
			# footer file. fzf quotes these paths for cmd. Field 9 is the node index.
			$fields[$index] = (@($basePath, $taskPart, [IO.Path]::ChangeExtension($taskPart, '.err'), $jobHead, $jobPart, [IO.Path]::ChangeExtension($jobPart, '.err'), $footerPath, $index)) -join "`t"
		}
		foreach ($job in $jobParts.Values) {
			if ($job.Readable) { & $writeJson ([IO.Path]::ChangeExtension($job.Part, '.json')) @{ Nodes = $job.Nodes.ToArray() } }
		}
		# fzf starts a preview only after the output of the previous one closes. On Windows it stops a preview by
		# ending cmd alone, and a child of cmd keeps that output open until it finishes. So the preview only shows
		# files and follows the focus at once. A focused line that misses an edi part starts GetWIs -PreviewFile in
		# the background, which reads the missing parts, saves them, and asks fzf to refresh the preview.
		$previewCommand = "(echo {9}) 2>nul >`"$focusPath`" & type {2} &(if exist {3} (type {3}) else if exist {4} (type {4}) else (type `"$loadingPath`")) & " +
			"type {5} & (if exist {6} (type {6}) else if exist {7} (type {7}) else (type `"$loadingPath`"))"
		$loader = "`"$((Get-Process -Id $PID).Path)`" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$PSCommandPath`" -PreviewFile {2} 2>nul"
		$loadCommand = "if not exist {3} ($loader) else if not exist {6} ($loader)"
		$commandKeys = if ($commandSet.Commands.Count) { 'x commands  ' } else { '' }
		$keys = if ($boardMode) { "Enter open, or fold a zone  j job of the task  $($commandKeys)q quit" } else { "Enter open  j job of the task  $($commandKeys)q quit" }
		$header = "$Summary`n$keys"
		foreach ($line in (Format-JobCommandErrors $commandSet.Errors 1)) { $header += "`n$(Format-Style $line $PSStyle.Foreground.Yellow)" }
		$expect = @(Add-JobMenuKeyPairs 'j', 'q', 'x') + @($commandSet.Commands | ForEach-Object { $_.Keys })
		$folded = @{}
		$focus = 0
		$notice = $null
		# fzf runs the preview through $env:SHELL when it is set, for example by Git Bash; type needs cmd, the default.
		if ($null -ne $shell) { Remove-Item Env:SHELL }
		# fzf listens on a free local port and gives it to its child processes in FZF_PORT, so that a background run
		# can refresh the preview as soon as it saves a part. The key keeps other local processes from sending actions.
		if (-not $apiKey) { $env:FZF_API_KEY = [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(16)) }
		while ($true) {
			$lines = [System.Collections.Generic.List[string]]::new()
			$position = 1
			# The footer of the start line: the focus event does not come when pos() keeps the first line.
			$footer = $null
			for ($index = 0; $index -lt $nodes.Count; $index++) {
				$node = $nodes[$index]
				$isFolded = [bool]($node.Zone -and $folded.ContainsKey($node.Zone.Label))
				# A folded zone hides its jobs and tasks.
				if ($isFolded -and $node.Kind -ne 'Zone') { continue }
				if ($null -eq $footer) { $footer = $footers[$index] }
				if ($index -eq $focus) {
					$position = $lines.Count + 1
					$footer = $footers[$index]
				}
				$text = if ($node.Kind -eq 'Zone') { Format-MenuLine $node $widths $isFolded } else { $texts[$index] }
				$lines.Add("$text`t$($fields[$index])")
			}
			# A control character in a notice would break the header, and U+0000 would end the command line of fzf. The
			# header has the width of the list, half the window, so the notice breaks into lines of that width.
			$menuHeader = $header
			foreach ($line in @(Split-MenuNotice $notice ($footerWidth + 1))) { $menuHeader += "`n$(Format-Style $line $PSStyle.Foreground.Yellow)" }
			# One binding for the focus event: a second --bind of the event would replace the first one.
			$output = @($lines | fzf --style=minimal --no-info --layout=reverse '--pointer=>' '--gutter= ' '--color=pointer:green,fg+:green:bold,bg+:-1' `
				--no-input --disabled --sync --ansi "--delimiter=`t" '--with-nth=1' "--preview=$previewCommand" '--preview-window=right,50%,wrap' `
				"--header=$menuHeader" '--header-first' "--footer=$footer" "--expect=$($expect -join ',')" '--listen' "--bind=start:pos($position)" `
				"--bind=focus:transform-footer(type {8})+bg-transform:$loadCommand")
			if ($LASTEXITCODE -eq 2) { throw 'fzf cannot show the menu.' }
			# Esc and Ctrl+C give no output. With --expect, the output is the key and then the selection.
			if ($output.Count) { $output[0] = Resolve-JobMenuKey $output[0] }
			if ($output.Count -lt 2 -or -not $output[1] -or $output[0] -eq 'q') { break }
			$focus = [int]($output[1] -split "`t")[-1]
			$node = $nodes[$focus]
			$notice = $null
			# x, or the key of a command.
			if ($output[0] -and $output[0] -ne 'j') {
				# A command gets the environment of GetWIs, not the one of the menu.
				$menuKey = $env:FZF_API_KEY
				if ($null -ne $shell) { $env:SHELL = $shell }
				if (-not $apiKey) { Remove-Item Env:FZF_API_KEY -ErrorAction SilentlyContinue }
				try {
					$notice = Invoke-MenuCommand $node $output[0] $commandSet
				} finally {
					if ($null -ne $shell) { Remove-Item Env:SHELL -ErrorAction SilentlyContinue }
					$env:FZF_API_KEY = $menuKey
				}
				continue
			}
			if ($node.Kind -eq 'Zone') {
				$label = $node.Zone.Label
				if ($output[0] -eq 'j') { $notice = 'Select a job or a task to open its job.' }
				elseif ($folded.ContainsKey($label)) { $folded.Remove($label) }
				else { $folded[$label] = $true }
				continue
			}
			$url = if ($output[0] -eq 'j' -or $node.Kind -eq 'Job') { $node.Job.Url } else { $node.Task.TaskUrl }
			if ($url) { Open-UserItem $url } else { $notice = "ediProd gave no link for $($node.Job.JobNumber)." }
		}
	} finally {
		if ($null -ne $shell) { $env:SHELL = $shell }
		if (-not $apiKey) { Remove-Item Env:FZF_API_KEY -ErrorAction SilentlyContinue }
		$preview.Lock.Dispose()
		# A background GetWIs -PreviewFile can still be writing a file.
		for ($attempt = 1; ; $attempt++) {
			try {
				[IO.Directory]::Delete($preview.Path, $true)
				break
			} catch {
				if ($attempt -lt 5) { Start-Sleep -Milliseconds 200; continue }
				Write-Diagnostic "Cannot delete the preview files in '$($preview.Path)'. The next run of GetWIs deletes them."
				break
			}
		}
	}
}

if ($PreviewFile) {
	# A preview must not open a browser window to sign in.
	$NoLogin = $true
	Invoke-PreviewFile $PreviewFile
	exit 0
}

# ---- Parse and check the arguments ----

$titleTerms = [System.Collections.Generic.List[string]]::new()
$jobNumbers = [System.Collections.Generic.List[string]]::new()
foreach ($value in $Title) {
	# A title can contain commas, so split a value only when all of its parts are job numbers.
	$parts = Split-ListValue $value
	if ($parts.Count -and -not ($parts | Where-Object { $_ -notmatch $jobNumberPattern })) {
		foreach ($part in $parts) { $jobNumbers.Add($part.ToUpperInvariant()) }
	} elseif (-not [string]::IsNullOrWhiteSpace($value)) {
		$titleTerms.Add($value.Trim())
	}
}
foreach ($value in (Split-ListValue $WorkItem)) {
	if ($value -notmatch $jobNumberPattern) {
		throw "Invalid job number '$value'. Use a WI, CS, or PRJ number such as WI01234567."
	}
	$jobNumbers.Add($value.ToUpperInvariant())
}
$jobNumbers = @($jobNumbers | Select-Object -Unique)
$jobMode = $jobNumbers.Count -gt 0

$boardMode = -not [string]::IsNullOrWhiteSpace($Board)
if ($boardMode -and $jobMode) { throw '-Board cannot be combined with job numbers.' }
$channelCode = $null
if ($PSBoundParameters.ContainsKey('Channel')) {
	if (-not $boardMode) { throw '-Channel needs -Board.' }
	if ($Channel -ne 'Me') {
		if ($Channel -notmatch $staffCodePattern) { throw "Invalid -Channel value '$Channel'. Use a staff code such as AEM, or Me." }
		$channelCode = $Channel.ToUpperInvariant()
	}
}

$wantMe = $false
$wantPool = $false
$anyAssignee = $false
$staffCodes = [System.Collections.Generic.List[string]]::new()
$assigneeValues = if ($PSBoundParameters.ContainsKey('Assignee')) { Split-ListValue $Assignee } elseif ($jobMode -or $boardMode) { @('Any') } else { @('Me', 'Unassigned') }
if (-not $assigneeValues) { throw '-Assignee needs at least one value.' }
foreach ($value in $assigneeValues) {
	if ($value -eq 'Me') { $wantMe = $true }
	elseif ($value -in 'Unassigned', 'None') { $wantPool = $true }
	elseif ($value -in 'Any', 'All') { $anyAssignee = $true }
	elseif ($value -match $staffCodePattern) { $staffCodes.Add($value.ToUpperInvariant()) }
	else { throw "Invalid -Assignee value '$value'. Use Me, Unassigned, Any, or a staff code such as AEM." }
}
if ($anyAssignee -and -not $jobMode -and -not $boardMode) {
	throw '-Assignee Any needs job numbers or -Board: ediProd does not say who claimed a task in a capability pool.'
}

$statusCodes = [System.Collections.Generic.List[string]]::new()
$statusValues = if ($PSBoundParameters.ContainsKey('Status')) { Split-ListValue $Status } elseif ($jobMode) { @('All') } else { @('Active') }
if (-not $statusValues) { throw '-Status needs at least one value.' }
foreach ($value in $statusValues) {
	$codes = if ($value -eq 'Active' -or ($value -eq 'All' -and -not $jobMode)) { $activeStatusCodes } elseif ($value -eq 'All') { @($statusNames.Keys) } elseif ($statusAliases.ContainsKey($value)) { @($statusAliases[$value]) } else {
		throw "Invalid -Status value '$value'. Use Open, Assigned, Working, Suspended, Closed, Cancelled, Active, All, or their codes."
	}
	foreach ($code in $codes) { if (-not $statusCodes.Contains($code)) { $statusCodes.Add($code) } }
}
if (-not $jobMode -and ($statusCodes | Where-Object { $_ -notin $activeStatusCodes })) {
	throw 'Closed and cancelled tasks need job numbers: the queues and boards of ediProd contain only active tasks.'
}

if (-not $Startable) {
	# Closed and cancelled tasks are never startable, so a request for only these statuses needs Any.
	$Startable = if ($statusCodes | Where-Object { $_ -in $activeStatusCodes }) { 'Yes' } else { 'Any' }
}

$jobTypes = if ($boardMode) { @('WI', 'CS', 'PRJ') } else { @('WI') }
if ($PSBoundParameters.ContainsKey('JobType')) {
	$jobTypes = @(foreach ($value in (Split-ListValue $JobType)) {
		if ($value -eq 'All') { 'WI', 'CS', 'PRJ' }
		elseif ($jobEntities.ContainsKey($value)) { $value.ToUpperInvariant() }
		else { throw "Invalid -JobType value '$value'. Use WI, CS, PRJ, or All." }
	}) | Select-Object -Unique
	if (-not $jobTypes) { throw '-JobType needs at least one value.' }
}

$capabilityFilter = $null
$poolCapabilities = @()
if ($PSBoundParameters.ContainsKey('Capability')) {
	$capabilityFilter = Resolve-CapabilityCodes (Split-ListValue $Capability) '-Capability'
}
if ($wantPool -and -not $jobMode -and -not $boardMode) {
	$poolCapabilities = $capabilityFilter ?? (Resolve-CapabilityCodes (Read-CapabilityFile $CapabilityFile) $CapabilityFile)
}

if ($OutFile -and $Format -eq 'Objects') {
	throw '-OutFile needs a text format; Objects writes PowerShell objects to the pipeline.'
}

# ---- Read ediProd ----

$ediLauncher = Resolve-EdiLauncher
$urlCachePath = Join-Path (Get-LocalDataFolder) 'GetWIs\job-urls.json'
$urlCache = Read-JobUrlCache
$urlCacheChanged = $false

$selectedStaff = [System.Collections.Generic.List[string]]::new()
$myCode = $null
# Board mode always asks edi: the query also renews an old edi token, which GetWIs then gives to the PAVE API.
if ($wantMe -or $boardMode) {
	$profileResult = @(Invoke-EdiBatch @(New-EdiRequest 'your staff profile' @('--format', 'json', '--fields', 'code', 'staff', 'get')))[0]
	$myCode = ([string]$profileResult.Data.code).ToUpperInvariant()
	if ($myCode -notmatch $staffCodePattern) { throw 'edi returned no valid staff code for the signed-in user.' }
	if ($wantMe) { $selectedStaff.Add($myCode) }
}
foreach ($code in $staffCodes) { if (-not $selectedStaff.Contains($code)) { $selectedStaff.Add($code) } }

# Get-BoardTasks finds the board.
$boardInfo = $null
$tasks = if ($jobMode) { Get-JobTasks } elseif ($boardMode) { Get-BoardTasks } else { Get-QueueTasks }
$tasks = @($tasks | Where-Object { Test-TaskFilter $_ })

$needsUrls = $Open -or $Format -notin 'Numbers'
if ($needsUrls -and -not $jobMode) {
	$missing = @($tasks.JobNumber | Select-Object -Unique | Where-Object { $_ -match $jobNumberPattern -and -not $urlCache.ContainsKey($_) })
	$urlRequests = @(foreach ($job in $missing) {
		$entity = $jobEntities[(Get-JobPrefix $job)]
		New-EdiRequest "job $job" @('--format', 'json', '--fields', 'number,url', $entity, 'get', $job) @{ Job = $job }
	})
	foreach ($result in (Invoke-EdiBatch $urlRequests)) {
		$job = $result.Request.Context.Job
		if ($result.NotFound -or [string]$result.Data.number -ne $job) {
			Write-Diagnostic "ediProd returned no link for $job."
			continue
		}
		$url = Get-JobUrl $job $result.Data.url
		if ($url) {
			$urlCache[$job] = $url
			$urlCacheChanged = $true
		}
	}
}
if ($urlCacheChanged) { Save-JobUrlCache $urlCache }

# ---- Write the result ----

$jobGroups = @($tasks | Group-Object JobNumber)
if ($boardMode) {
	# A board lists the most urgent zone first, and the tickets with the highest buffer penetration first within a zone.
	# The tasks of one ticket keep the order of the board.
	$zoneRank = { $zoneRanks[[string]$_.Zone] ?? 9 }
	$jobGroups = @($jobGroups | Sort-Object { ($_.Group | ForEach-Object $zoneRank | Measure-Object -Minimum).Minimum },
		@{ Expression = { ($_.Group | Measure-Object BufferPenetration -Maximum).Maximum }; Descending = $true }, Name)
	$taskOrder = @($zoneRank, @{ Expression = 'BufferPenetration'; Descending = $true }, @{ Expression = 'Startable'; Descending = $true }, 'WorkflowOrder')
} else {
	$jobGroups = @($jobGroups | Sort-Object Name)
	$taskOrder = @('WorkflowOrder', 'Workflow', { [double]($_.Sequence ?? 0) }, 'Type', 'TaskId')
}
$jobs = @(foreach ($group in $jobGroups) {
	$url = $urlCache[$group.Name]
	[pscustomobject][ordered]@{
		JobNumber = $group.Name
		JobTitle = $group.Group[0].JobTitle
		JobId = Get-JobId $url
		Url = $url
		Tasks = @($group.Group | Sort-Object $taskOrder)
	}
})
$taskRows = @(foreach ($job in $jobs) {
	foreach ($task in $job.Tasks) {
		[pscustomobject][ordered]@{
			JobNumber = $job.JobNumber
			JobTitle = $job.JobTitle
			JobId = $job.JobId
			Url = $job.Url
			TaskId = $task.TaskId
			TaskUrl = $task.TaskUrl
			Type = $task.Type
			Description = $task.Description
			Status = $task.Status
			StatusName = $task.StatusName
			Startable = $task.Startable
			Assignee = $task.Assignee
			Capability = $task.Capability
			Workflow = $task.Workflow
			WorkflowStatus = $task.WorkflowStatus
			Component = $task.Component
			Sequence = $task.Sequence
			StandBy = $task.StandBy
			ReleasedAt = $task.ReleasedAt
			Zone = $task.Zone
			BufferPenetration = $task.BufferPenetration
			HasPriority = $task.HasPriority
			Criticality = $task.Criticality
			HasNotes = $task.HasNotes
		}
	}
})

$isConsoleOutput = -not $OutFile -and -not [Console]::IsOutputRedirected
# pwsh -File runs the script as "script | Out-Default", so there the script is the last command of its own.
$isFileEntry = $false
$commandLine = [Environment]::GetCommandLineArgs()
for ($index = 1; $index -lt $commandLine.Count - 1; $index++) {
	# pwsh accepts any prefix of -File, from -f to -file.
	if ($commandLine[$index] -match '^[-/]f(?:i(?:le?)?)?$') {
		try { $isFileEntry = [IO.Path]::GetFullPath($commandLine[$index + 1]) -eq $PSCommandPath } catch { $isFileEntry = $false }
		break
	}
}
$isLastInPipeline = $MyInvocation.PipelinePosition -eq $MyInvocation.PipelineLength -or
	($isFileEntry -and $MyInvocation.PipelinePosition -eq 1 -and $MyInvocation.PipelineLength -eq 2)
$useEscapes = $Format -eq 'Text' -and $isConsoleOutput -and $isLastInPipeline -and $PSStyle.OutputRendering -ne 'PlainText'
$useColor = $useEscapes -and -not $env:NO_COLOR
# NO_COLOR turns off colors only; hyperlinks need a terminal that supports them.
$useHyperlinks = $useEscapes -and ($env:WT_SESSION -or $env:TERM_PROGRAM -eq 'vscode' -or ((Test-RexTerminal) -and (Test-RexPaneConsole)))
$useMenu = $Format -eq 'Text' -and -not $NoMenu -and $isConsoleOutput -and $isLastInPipeline -and -not [Console]::IsInputRedirected -and $jobs.Count -gt 0
if ($useMenu -and -not (Get-Command fzf -CommandType Application -ErrorAction SilentlyContinue)) {
	Write-Diagnostic 'fzf is not installed, so GetWIs writes a list. Install fzf for the menu: winget install junegunn.fzf'
	$useMenu = $false
}

if ($Open) {
	$urls = @($jobs | Where-Object Url | ForEach-Object Url)
	if ($jobs.Count -gt $maxOpenJobs) {
		Write-Diagnostic "-Open found $($jobs.Count) jobs; it opens at most $maxOpenJobs. Narrow the filters."
	} else {
		foreach ($url in $urls) { Open-UserItem $url }
	}
}

if ($useMenu) {
	$jobWord = if ($jobs.Count -eq 1) { 'job' } else { 'jobs' }
	$taskWord = if ($taskRows.Count -eq 1) { 'task' } else { 'tasks' }
	Show-TaskMenu -Jobs $jobs -Summary "$($jobs.Count) $jobWord, $($taskRows.Count) $taskWord. '>' marks a startable task.`n$(Format-Style (Get-FilterSummary) $PSStyle.Foreground.BrightBlack)"
	# Quitting with Esc leaves the exit code 130 of fzf; a quit is a success.
	exit 0
} elseif ($Format -eq 'Objects') {
	$taskRows
} else {
	$lines = @(switch ($Format) {
		'Text' { ConvertTo-TextOutput $jobs $taskRows }
		'Markdown' { ConvertTo-MarkdownOutput $jobs }
		'Json' {
			$jsonJobs = @(foreach ($job in $jobs) {
				[ordered]@{
					JobNumber = $job.JobNumber
					JobTitle = $job.JobTitle
					JobId = $job.JobId
					Url = $job.Url
					Tasks = @($job.Tasks | Select-Object TaskId, TaskUrl, Type, Description, Status, StatusName, Startable, Assignee, Capability, Workflow, WorkflowStatus, Component, Sequence, StandBy, ReleasedAt, Zone, BufferPenetration, HasPriority, Criticality, HasNotes)
				}
			})
			ConvertTo-Json -InputObject $jsonJobs -Depth 6
		}
		'Jsonl' { foreach ($row in $taskRows) { ConvertTo-Json -InputObject $row -Compress -Depth 4 } }
		'Csv' {
			if ($taskRows.Count) {
				$taskRows | ConvertTo-Csv
			} else {
				'"JobNumber","JobTitle","JobId","Url","TaskId","TaskUrl","Type","Description","Status","StatusName","Startable","Assignee","Capability","Workflow","WorkflowStatus","Component","Sequence","StandBy","ReleasedAt","Zone","BufferPenetration","HasPriority","Criticality","HasNotes"'
			}
		}
		'Numbers' { foreach ($job in $jobs) { $job.JobNumber } }
		'Urls' { foreach ($job in $jobs) { if ($job.Url) { $job.Url } } }
	})
	if ($OutFile) {
		$encoding = [System.Text.UTF8Encoding]::new($Format -eq 'Csv')
		$path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutFile)
		[System.IO.File]::WriteAllLines($path, [string[]]$lines, $encoding)
		Write-Trace "Saved $($jobs.Count) jobs and $($taskRows.Count) tasks to $path."
	} else {
		$originalEncoding = $null
		if ([Console]::IsOutputRedirected -and [Console]::OutputEncoding.CodePage -ne 65001) {
			# Redirected output uses the console code page, which can lose non-ASCII titles.
			try {
				$originalEncoding = [Console]::OutputEncoding
				[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
			} catch {
				$originalEncoding = $null
			}
		}
		try {
			$lines
		} finally {
			if ($originalEncoding) { [Console]::OutputEncoding = $originalEncoding }
		}
	}
}
