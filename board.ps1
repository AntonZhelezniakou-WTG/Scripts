<#
.SYNOPSIS
Shows your channel of a PAVE buffer board in fzf: its cards grouped by zone, as on the Visual Board. Run "board -Help" for keys.
#>
#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0)]
	[string]$Board,
	[string]$Channel,
	[switch]$All,
	[string]$ConfigFile = (Join-Path $HOME 'ediProd.toml'),
	[Alias('h')]
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
# Typed in pwsh, board runs in the session of the user, whose profile can change these; board expects the defaults.
Set-StrictMode -Off
$PSNativeCommandUseErrorActionPreference = $false
# Legacy passing would split an fzf header that holds a quote, and fold the next options into it.
$PSNativeCommandArgumentPassing = 'Windows'
. (Join-Path $PSScriptRoot 'Common\common.ps1')

trap {
	# Ctrl+C stops the pipeline this way; the finally blocks have already cleaned up.
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 130 }
	Write-ErrorLine ("board: $($_.Exception.Message)")
	exit 1
}

function Show-BoardHelp {
	Write-Host @'
Your channel of a PAVE buffer board in fzf (Windows / PowerShell 7)

Usage: board [<board>] [-Channel <staff code>] [-All] [-ConfigFile <file>]

Without <board>, board lists the boards where your staff code has a channel:
first the boards of the new PAVE (Productivity Portal), then, in gray, the
legacy Visual Boards. board reads only the boards of the new PAVE; Enter on a
legacy Visual Board opens it in ediProd. When the list holds one board, and it
is a board of the new PAVE, board opens it at once, unless a part of the list
could not be read.

The channel tree shows the cards of the board grouped by zone, as on the
Visual Board: Zone 0 at the top. A card moves up while its buffer is used,
so take the cards from the top down. The number before a card is its buffer
penetration. After the job come the estimate, the assignee, the capability,
and the status of the task; a dash means none. The right pane shows the
selected task with its notes, and below it the job of the task with its
description; Ctrl+click opens a link there.
In Windows Terminal, the tab gets the name of the open board as its title, and
the color #F1FF00 until board ends (see Settings). In Rex, a square of this
color is in the name of the tab, and the tab gets its name back at the end.

Keys of the board list:
  Enter       Show your channel of the board.
  r / F5      Read the boards again.
  q / Esc     Quit.

Keys of the channel tree:
  Enter       Open the selected task in ediProd. On a zone: fold or unfold it.
  j           Open the job of the selected task.
  v           Show all tickets of the channel, or only the cards.
  c           Show only the tasks of some capabilities.
  x           List your commands for the selected task and its job.
  r / F5      Read the channel and your commands again.
  b / Esc     Back to the board list; with <board>, quit.
  q           Quit.
  The key of a command runs that command.

In the Russian layout, the keys at the same places do the same in all lists:
и, с, о, й, к, м, and ч work as b, c, j, q, r, v, and x.

The capability list shows your capabilities with the number of their tasks in
the channel, then the other capabilities of these tasks, and a line for the
tasks without a capability. The filter stays until board ends.

Keys of the capability list:
  Space / Tab Mark a capability, or remove the mark.
  Enter       Show only the tasks of the marked capabilities; with no marks,
              show the tasks of all capabilities.
  r / F5      Read the capabilities and the tasks of the channel again.
  Esc         Back to the channel without a change.

Settings:
  ~\ediProd.toml keeps your staff code in ediProd:
    staff = "ABC"
  When the file or the code is missing, board asks for your staff code and
  saves it there.
  The [tabColors] table of the file can give the tab of board another color in
  Windows Terminal and Rex, as #RRGGBB:
    [tabColors]
    board = "#F1FF00"
  The keys aspectReview, codeReview, impl, investigate, questions, and issue
  give the colors of the tabs of AspectReview, Impl, Investigate, the answers
  to a Question task, and Issue. tabColor of a command can name them. When the
  table has a problem, board tells it and uses #F1FF00.
  board ignores FZF_DEFAULT_OPTS, because options such as --multi change what
  fzf returns. For fzf options of your own, such as colors, set BOARD_FZF_OPTS.

Commands:
  ~\ediProd.toml can add your commands to the channel tree, and to the menu of
  GetWIs, for a task or for its job. Each command is a [[command]] table:
    [[command]]
    name = "Save the job context" # The text in the list.
    run = "GetContext"            # A command on PATH, or a .ps1, .exe, .cmd,
                                  # or .bat file.
    for = "Job"                   # Task, Job (any job), WI, CS, or PRJ.
    key = "w"                     # Optional: one lowercase letter or digit,
                                  # which runs the command from the tree,
                                  # or a list such as ["s", "ы"]: the same
                                  # key in two keyboard layouts.
  Below the tree, board shows the keys and the names of the commands for the
  selected task. x lists all commands for the task, also the commands
  without a key; "x more" below the tree tells that there are such commands.
  A command for a job shows on each task of the job. It gets the job number;
  a command for a task gets the task key. Other optional keys:
    args      The arguments, such as ["{JobNumber}", "-Strict"]. Placeholders:
              {JobNumber}, {JobKey}, {JobUrl}, and for a task {TaskKey} and
              {TaskUrl}.
    mode      "wait" (the default) runs the command here, and board comes
              back when it ends. When the command fails (an exit code other
              than 0), board waits for a key, so that you can read the output.
              "tab" runs it in a new tab of Windows Terminal or Rex, or in
              a new window outside them, and board goes on at once. The tab
              has the job and the name as its title, such as
              "WI01234567 — Aspect review".
    tabColor  With mode "tab": the color of the tab, as #RRGGBB, or a key of
              [tabColors], such as "aspectReview".
    reload    true: read the channel again after the command (mode "wait").
  Filters for a task, as the right pane shows the values:
    taskTypes     The task types that show the command (Type), such as
                  ["REV"].
    capabilities  The capability codes that show the command (Capability),
                  such as ["SQL"].
    titles        The task titles that show the command, such as
                  ["Aspect Review*"]. * is any text, ? is one character, and
                  a space is one or more spaces. Letter case is not important.
  A filter accepts a task when one of its values agrees with the task. With
  more than one filter, the command shows only on a task that each filter
  accepts. The key of a command tells why the command does not apply.
  A {Word} in args is a placeholder; other braces are text. %NAME% in run and
  args is the value of an environment variable; for a .cmd or .bat file,
  cmd.exe expands a %NAME% in that value again. In "...", a backslash starts
  an escape: write a path in '...', such as 'C:\tools\x.ps1'.
  A key cannot be b, c, j, q, r, v, x, or и, с, о, й, к, м, ч, their keys in
  the Russian layout. Ctrl+C stops the command, not board.
  When cmd.exe started board through board.cmd, Ctrl+C for a command can make
  cmd.exe ask "Terminate batch job (Y/N)?" when board ends; both answers are
  safe. The tree header shows the first problem of the commands, and x shows
  more of them when no command applies; r reads them again.
  When the file is not valid TOML, board cannot read your staff code there:
  it stops and shows the line of the problem.

Arguments:
  <board>     A board of the new PAVE: its name, a unique part of it, or its ID.
              Skips the board list.
  -Channel    The staff code of the channel. Default: the staff code in
              ~\ediProd.toml.
  -All        Start with all tickets of the channel instead of the cards.
  -ConfigFile Another settings file instead of ~\ediProd.toml.
  -Help / -h  Show this help.

Needs fzf, the edi CLI, and an interactive console. board only reads ediProd.
'@
}

$esc = [char]27
$ansi = @{
	Reset = "$esc[0m"
	Bold = "$esc[1m"
	NoBold = "$esc[22m"
	Italic = "$esc[3m"
	NoItalic = "$esc[23m"
	Gray = "$esc[90m"
	Red = "$esc[31m"
	Green = "$esc[32m"
	Yellow = "$esc[33m"
	Link = "$esc[4;36m"
	NoLink = "$esc[24;39m"
	Section = "$esc[1;36m"
}
# Where ediProd keeps the details of a job: an OData set with the fields to show, keyed by the job key or the job
# number, and the request for the description. An incident keeps its description in the set.
$jobSources = @{
	WI = [pscustomobject]@{
		Kind = 'Work item'; Set = '/odata/BufferManagement/WorkItems'; Key = 'WKI_PK'; ByNumber = $false
		Columns = [ordered]@{ WKI_Status = 'Status'; WKI_WorkItemType = 'Product'; WKI_WorkItemArea = 'Area'; WKI_ActivityType = 'Module'; WKI_ActivitySubtype = 'Change type' }
		Details = '/cw1api/pave/workitems/{0}/details'; DescriptionColumn = $null
	}
	CS = [pscustomobject]@{
		Kind = 'Incident'; Set = '/odata/Incident/IncidentRequests'; Key = 'INC_IncidentNumber'; ByNumber = $true
		Columns = [ordered]@{ INC_Status = 'Status'; INC_Criticality = 'Criticality'; INC_Type = 'Product'; INC_ProductArea = 'Area'; INC_SubType = 'Module' }
		Details = $null; DescriptionColumn = 'INC_Details'
	}
	PRJ = [pscustomobject]@{
		Kind = 'Project'; Set = '/odata/BufferManagement/WorkProjects'; Key = 'WKP_PK'; ByNumber = $false
		Columns = [ordered]@{ WKP_Status = 'Status'; WKP_Stage = 'Stage'; WKP_Priority = 'Priority' }
		Details = '/cw1api/pave/projects/{0}/details'; DescriptionColumn = $null
	}
}
# The zones and colors of the Visual Board, most urgent first, and then the tickets without a known zone.
$zones = @(Get-PaveZones)
$fzfStyle = @('--style=minimal', '--no-info', '--layout=reverse', '--pointer=>', '--gutter= ', '--color=pointer:green,fg+:green:bold,bg+:-1')
# board fails with an fzf that lacks one of these options or actions; Ensure-Fzf tries them before the first menu.
$fzfProbe = @($fzfStyle + @('--no-input', '--disabled', '--sync', '--multi', '--marker=*', '--height=~20', '--ansi', "--delimiter=`t",
	'--with-nth=1', '--header-first', '--expect=r', '--preview-window=right,50%,wrap', '--bind=start:pos(1)+select',
	'--bind=space:toggle+down', '--bind=f1:transform:echo accept', '--bind=f2:print[x]+accept'))
$ediLauncher = $null
# One Glow session serves the whole run: Use-Session opens it, and opens a new one when ediProd ends it.
$glowSession = $null
# The capabilities of the channel owner as Read-StaffLists reads them, and the capability codes that the channel tree
# shows; no codes show all tasks.
$staffCapabilities = $null
$capabilityError = $null
$capabilityFilter = [string[]]@()
# The commands of the settings file and their errors, as Read-JobCommands reads them.
$commandSet = [pscustomobject]@{ Commands = @(); Errors = @() }
# The color of the tab: the default, or the color of the settings file (Read-TabColorSettings).
$boardTabColor = $tabColorDefaults.board

# Board text can contain control characters: a tab would split the fzf fields, and an escape could change the terminal.
function ConvertTo-CleanText {
	param([object]$Value)
	if ($null -eq $Value) { return $null }
	$text = (([string]$Value -replace '[\x00-\x1F\x7F]', ' ') -replace '\s+', ' ').Trim()
	if ($text) { $text } else { $null }
}

function Format-Minutes {
	param([object]$Minutes)
	if ($null -eq $Minutes -or "$Minutes" -eq '') { return '' }
	$total = [int][Math]::Round([double]$Minutes)
	'{0}:{1:D2}' -f [Math]::Floor($total / 60), ($total % 60)
}

function Format-Time {
	param([object]$Value)
	$time = [datetime]::MinValue
	$styles = [Globalization.DateTimeStyles]::AssumeUniversal -bor [Globalization.DateTimeStyles]::AdjustToUniversal
	if ([string]::IsNullOrWhiteSpace([string]$Value) -or -not [datetime]::TryParse([string]$Value, [cultureinfo]::InvariantCulture, $styles, [ref]$time)) { return $null }
	$time.ToLocalTime().ToString('dd-MMM-yyyy HH:mm', [cultureinfo]::InvariantCulture)
}

# In Windows Terminal, the tab gets the title (OSC 0) and the color of board, boardTabColor (#RRGGBB). Windows Terminal
# shows entry 264 of the color table, the frame background, as the color of the tab, unless the profile or the tab has
# a color of its own. OSC 4 sets that entry, and OSC 104 restores it. The title stays when board ends; Reset-BoardTab
# gives the tab its color back. A tab of Rex has only a name (Common\Rex.ps1), which Reset-BoardTab gives back.
$rexTabName = $null
function Set-BoardTab {
	param([string]$Title)
	$rex = Get-RexProgram -OwnTab
	if ($rex) {
		if ($null -eq $script:rexTabName) { $script:rexTabName = Get-RexCurrentName $rex }
		if ($null -ne $script:rexTabName) { $null = Set-RexTabName $rex (Get-RexTabName $Title $script:boardTabColor) }
		return
	}
	if (-not $env:WT_SESSION) { return }
	$text = ConvertTo-CleanText $Title
	$color = $script:boardTabColor.ToLowerInvariant() -replace '^#(..)(..)(..)$', 'rgb:$1/$2/$3'
	[Console]::Write("$(if ($text) { "$esc]0;$text$([char]7)" })$esc]4;264;$color$esc\")
	$script:tabColored = $true
}

function Reset-BoardTab {
	if ($script:tabColored) { [Console]::Write("$esc]104;264$esc\") }
	$script:tabColored = $false
	if ($null -ne $script:rexTabName) { $null = Set-RexTabName (Get-RexProgram) $script:rexTabName }
	$script:rexTabName = $null
}

function Format-Hyperlink {
	param([string]$Text, [string]$Url)
	if (-not $Url) { return $Text }
	"$esc]8;;$Url$esc\$($ansi.Link)$Text$($ansi.NoLink)$esc]8;;$esc\"
}

# ---- Settings ----
# Common\EdiProdSettings.ps1 reads and writes ~\ediProd.toml, and Common\JobCommands.ps1 reads its commands.

# Asks for the staff code until ediProd knows it, saves it in the settings file, and returns the staff member.
function Request-StaffCode {
	param([string]$Path, [string]$Default)
	Write-Host "board needs your staff code in ediProd. It saves the code in $Path." -ForegroundColor Yellow
	while ($true) {
		$answer = ([string](Read-Host "Your staff code$(if ($Default) { " [$Default]" })")).Trim()
		if (-not $answer) { $answer = $Default }
		if ($answer -notmatch $ediProdStaffCodePattern) {
			Write-Host 'A staff code has 2 or 3 letters, digits, or dots, for example ABC.' -ForegroundColor Red
			continue
		}
		$staff = Find-Staff $answer
		if (-not $staff) {
			Write-Host "ediProd has no staff member with the code $($answer.ToUpperInvariant())." -ForegroundColor Red
			continue
		}
		Save-StaffCodeSetting $Path $staff.Code
		Write-Host "Saved your staff code $($staff.Code) in $Path." -ForegroundColor DarkGray
		return $staff
	}
}

# ---- edi ----

function Resolve-EdiLauncher {
	$command = Get-Command edi -CommandType ExternalScript, Application -ErrorAction SilentlyContinue | Select-Object -First 1
	if (-not $command) {
		throw "The edi CLI is not on PATH. Install it (the npm package @wtg/mcp-ediprod), sign in with 'edi login', and start board again."
	}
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

function Invoke-EdiCommand {
	param([string[]]$Arguments)
	if (-not $script:ediLauncher) { $script:ediLauncher = Resolve-EdiLauncher }
	$startInfo = [System.Diagnostics.ProcessStartInfo]::new($script:ediLauncher.FileName)
	foreach ($argument in @($script:ediLauncher.Prefix) + $Arguments) { $startInfo.ArgumentList.Add([string]$argument) }
	$startInfo.UseShellExecute = $false
	$startInfo.CreateNoWindow = $true
	$startInfo.RedirectStandardInput = $true
	$startInfo.RedirectStandardOutput = $true
	$startInfo.RedirectStandardError = $true
	$startInfo.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
	$startInfo.StandardErrorEncoding = [Text.UTF8Encoding]::new($false)
	$startInfo.Environment['NO_COLOR'] = '1'
	$process = [System.Diagnostics.Process]::Start($startInfo)
	try {
		# A closed stdin makes a missing sign-in fail at once instead of waiting for a pasted URL.
		$process.StandardInput.Close()
		$stdout = $process.StandardOutput.ReadToEndAsync()
		$stderr = $process.StandardError.ReadToEndAsync()
		$deadline = [datetime]::UtcNow.AddSeconds(120)
		# Short waits keep Ctrl+C responsive.
		while (-not ($process.WaitForExit(200) -and $stdout.Wait(200) -and $stderr.Wait(200))) {
			if ([datetime]::UtcNow -ge $deadline) { throw "edi did not finish in 120 seconds: edi $($Arguments -join ' ')" }
		}
		[pscustomobject]@{ ExitCode = $process.ExitCode; Stdout = $stdout.Result; Stderr = $stderr.Result }
	} finally {
		if (-not $process.HasExited) { $process.Kill($true) }
		$process.Dispose()
	}
}

function Test-EdiAuthFailure {
	param([pscustomobject]$Result)
	$Result.ExitCode -ne 0 -and ($Result.ExitCode -eq 9 -or
		"$($Result.Stdout)`n$($Result.Stderr)" -match 'authentication required|edi login|Input closed before answer|AuthFailed')
}

function Invoke-EdiLogin {
	$loginScript = Join-Path $PSScriptRoot 'EdiLogin.ps1'
	if (-not (Test-Path -LiteralPath $loginScript -PathType Leaf)) { throw "The edi CLI is not signed in. Run 'edi login', and then start board again." }
	Write-Host 'The edi CLI is not signed in. Starting EdiLogin.' -ForegroundColor Yellow
	$startInfo = [System.Diagnostics.ProcessStartInfo]::new((Get-Process -Id $PID).Path)
	foreach ($argument in '-NoProfile', '-File', $loginScript) { $startInfo.ArgumentList.Add($argument) }
	$startInfo.UseShellExecute = $false
	$process = [System.Diagnostics.Process]::Start($startInfo)
	try {
		$process.WaitForExit()
		$process.ExitCode -eq 0
	} finally {
		$process.Dispose()
	}
}

# This edi call also renews a token older than eight hours, and shows whether edi is signed in.
function Get-SignedInStaff {
	for ($attempt = 0; $attempt -lt 2; $attempt++) {
		$result = Invoke-EdiCommand @('--format', 'json', '--fields', 'code,name', 'staff', 'get')
		if ($result.ExitCode -eq 0) {
			$staff = $result.Stdout | ConvertFrom-Json
			if ([string]$staff.code -notmatch $ediProdStaffCodePattern) { throw 'edi returned no valid staff code for the signed-in user.' }
			return [pscustomobject]@{ Code = ([string]$staff.code).ToUpperInvariant(); Name = ConvertTo-CleanText $staff.name }
		}
		if ($attempt -eq 0 -and (Test-EdiAuthFailure $result)) {
			if (-not (Invoke-EdiLogin)) { throw 'The edi CLI is not signed in, and EdiLogin did not complete the sign-in.' }
			continue
		}
		throw "edi failed with exit code $($result.ExitCode): $(ConvertTo-CleanText $result.Stderr)"
	}
	throw 'The edi CLI is still not signed in after EdiLogin.'
}

# ---- PAVE API ----
# Common\Pave.ps1 reads the board. board adds the sign-in and the notes.

function Open-ChannelSession {
	$session = Open-GlowSession
	if ($session) { return $session }
	if (-not (Invoke-EdiLogin)) { throw 'The edi CLI is not signed in, and EdiLogin did not complete the sign-in.' }
	$session = Open-GlowSession
	if (-not $session) { throw 'ediProd does not accept the edi token after EdiLogin.' }
	$session
}

# Runs & $Action $session with the session of the run. ediProd can end the session while a menu waits for a key;
# then the action runs once more in a new session. An action reports an ended session with UnauthorizedAccessException.
function Use-Session {
	param([scriptblock]$Action)
	for ($sessionAttempt = 0; ; $sessionAttempt++) {
		if (-not $script:glowSession) { $script:glowSession = Open-ChannelSession }
		try {
			return & $Action $script:glowSession
		} catch [System.UnauthorizedAccessException] {
			Close-GlowSession $script:glowSession
			$script:glowSession = $null
			if ($sessionAttempt -ge 1) { throw 'ediProd ended two sessions in a row. Try again later.' }
		}
	}
}

# Finds a staff member by staff code. Returns $null when ediProd has none.
function Find-Staff {
	param([string]$Code)
	Write-Host "Reading the staff member $($Code.ToUpperInvariant())..." -ForegroundColor DarkGray
	$filter = [uri]::EscapeDataString("GS_Code eq '$($Code.Replace("'", "''"))'")
	$rows = Use-Session {
		param($session)
		@((Invoke-Glow $session 'GET' "/odata/BufferManagement/GlbStaffInfos?`$filter=$filter&`$select=GS_PK,GS_Code,GS_FullName,GS_IsActive" -What "the staff member $Code").value | Where-Object { $_.GS_PK })
	}
	# A staff code can belong to a former staff member too.
	$row = @(@($rows | Where-Object GS_IsActive) + @($rows))[0]
	if (-not $row) { return $null }
	[pscustomobject]@{ Id = ([string]$row.GS_PK).ToLowerInvariant(); Code = ([string]$row.GS_Code).ToUpperInvariant(); Name = ConvertTo-CleanText $row.GS_FullName }
}

# A request for the rows of an OData query or of a PAVE call that returns an array. It passes the rows of each page to
# & $OnRows $rows $State, follows the next link of the page, and keeps a failure in $State.Error.
function New-RowsRequest {
	param([string]$Path, [string]$What, [scriptblock]$OnRows, [object]$State)
	[pscustomobject]@{
		Path = $Path
		What = $What
		OnRows = $OnRows
		State = $State
		OnFailure = { param($request, $message) $request.State.Error = $message }
		OnResponse = {
			param($request, $response)
			if ($response.Status -ge 300) {
				$request.State.Error = "ediProd could not return $($request.What) (HTTP $($response.Status)): $(Get-GlowMessage $response.Text)"
				return
			}
			try {
				$data = ConvertFrom-Json -InputObject $response.Text -Depth 64 -NoEnumerate -DateKind String
				$rows = if ($data -is [array]) { $data } else { $data.value }
				$null = & $request.OnRows @($rows | Where-Object { $_ }) $request.State
			} catch {
				$request.State.Error = "ediProd returned $($request.What) in a form that board cannot read: $($_.Exception.Message)"
				return
			}
			$next = if ($data -isnot [array]) { [string]$data.'@odata.nextLink' }
			$at = "$next".IndexOf('/odata/')
			# Invoke-GlowRequests sends the request that this block returns.
			if ($at -ge 0) { New-RowsRequest $next.Substring($at) $request.What $request.OnRows $request.State }
		}
	}
}

# Reads the capabilities of the staff member, and the boards where the staff member has a channel, in one pool of
# requests. A board of the new PAVE keeps its channels in the JSON of its configuration; a legacy Visual Board keeps
# them as rows of its sections. Returns the lists that it could read, and the failures in CapabilityError and BoardError.
function Read-StaffLists {
	param([object]$Staff, [switch]$Capabilities, [switch]$Boards)
	$capabilityState = [pscustomobject]@{ Error = $null; Items = [System.Collections.Generic.List[object]]::new() }
	# Each kind of board has its own state: a failure of one query keeps the boards of the other.
	$paveState = [pscustomobject]@{ Error = $null; StaffId = $Staff.Id; Items = [System.Collections.Generic.List[object]]::new() }
	$visualState = [pscustomobject]@{ Error = $null; Items = [ordered]@{} }
	$requests = @(
		if ($Capabilities) {
			Write-Host "Reading the capabilities of $($Staff.Code)..." -ForegroundColor DarkGray
			New-RowsRequest "/PAVE/staffs/$($Staff.Id)/capabilities" "the capabilities of $($Staff.Code)" {
				param($rows, $state)
				foreach ($row in $rows) {
					$code = ConvertTo-CleanText $row.code
					if ($code) { $state.Items.Add([pscustomobject]@{ Code = $code.ToUpperInvariant(); Description = ConvertTo-CleanText $row.description }) }
				}
			} $capabilityState
		}
		if ($Boards) {
			Write-Host "Reading the boards with a channel of $($Staff.Code)..." -ForegroundColor DarkGray
			$filter = [uri]::EscapeDataString("contains(BMB_BoardInfo,'$($Staff.Id)')")
			New-RowsRequest "/odata/BufferManagement/BMBoardConfigurations?`$filter=$filter&`$select=BMB_PK,BMB_Name,BMB_Description,BMB_BoardInfo" 'the boards' {
				param($rows, $state)
				foreach ($row in $rows) {
					# The staff key can appear elsewhere in the configuration too.
					$info = try { ConvertFrom-Json -InputObject ([string]$row.BMB_BoardInfo) -Depth 64 } catch { $null }
					if (-not @($info.channels | Where-Object { ([string]$_.id).ToLowerInvariant() -eq $state.StaffId }).Count) { continue }
					$state.Items.Add([pscustomobject]@{
						Kind = 'Pave'; Id = ([string]$row.BMB_PK).ToLowerInvariant(); Name = ConvertTo-CleanText $row.BMB_Name
						Description = ConvertTo-CleanText $row.BMB_Description; Url = $null
					})
				}
			} $paveState
			$filter = [uri]::EscapeDataString("MSC_ParentTableCode eq 'GS' and MSC_ParentID eq $($Staff.Id)")
			$expand = [uri]::EscapeDataString('Section($select=MS_PK;$expand=Board($select=MB_PK,MB_Name,MB_IsPublished))')
			New-RowsRequest "/odata/BufferManagement/BMBoardSectionChannels?`$filter=$filter&`$select=MSC_PK&`$expand=$expand" 'the Visual Boards' {
				param($rows, $state)
				foreach ($row in $rows) {
					$board = $row.Section.Board
					$id = ([string]$board.MB_PK).ToLowerInvariant()
					# A board that is not published is a draft.
					if ($board.MB_IsPublished -ne $true -or $id -notmatch "^$paveGuidPattern$" -or $state.Items.Contains($id)) { continue }
					$state.Items[$id] = [pscustomobject]@{
						Kind = 'Visual'; Id = $id; Name = ConvertTo-CleanText $board.MB_Name; Description = $null
						Url = "$paveLinkBase/VisualBoard/$($id)?lang=en-gb"
					}
				}
			} $visualState
		}
	)
	Use-Session {
		param($session)
		# A new session reads the lists again from the start.
		foreach ($state in $capabilityState, $paveState, $visualState) {
			$state.Items.Clear()
			$state.Error = $null
		}
		if (-not (Invoke-GlowRequests $session $requests)) { throw [System.UnauthorizedAccessException]::new('ediProd ended the session.') }
	}
	# A list that was not read, or failed, stays $null. A property keeps an empty or one-item array as an array.
	$result = [pscustomobject]@{ Capabilities = $null; CapabilityError = $capabilityState.Error; Pave = $null; Visual = $null; BoardError = $null }
	if ($Capabilities -and -not $capabilityState.Error) { $result.Capabilities = [object[]]@($capabilityState.Items | Sort-Object Code) }
	if ($Boards) {
		$byName = { $_.Name ?? '' }
		$result.BoardError = (@($paveState.Error, $visualState.Error) | Where-Object { $_ }) -join ' '
		if (-not $paveState.Error) { $result.Pave = [object[]]@($paveState.Items | Sort-Object $byName) }
		if (-not $visualState.Error) { $result.Visual = [object[]]@($visualState.Items.Values | Sort-Object $byName) }
	}
	$result
}

# Converts the HTML of task notes to terminal text. Links become hyperlinks with a numbered list of their addresses,
# so that they also work where the terminal does not show hyperlinks.
function ConvertFrom-NotesHtml {
	param([string]$Html)
	if ([string]::IsNullOrWhiteSpace($Html)) { return '' }
	$links = [System.Collections.Generic.List[object]]::new()
	$text = $Html -replace '\r?\n', ' '
	$text = [regex]::Replace($text, '(?is)<a\s[^>]*?href\s*=\s*["'']([^"'']+)["''][^>]*>(.*?)</a>', {
		param($match)
		# Only web addresses become links: a file: or script link must not open with a click.
		$url = ([Net.WebUtility]::HtmlDecode($match.Groups[1].Value) -replace '[\x00-\x20\x7F]', '').Trim()
		$label = ConvertTo-CleanText ([Net.WebUtility]::HtmlDecode(($match.Groups[2].Value -replace '<[^>]+>', '')))
		if ($url -notmatch '^https?://') { return $label }
		$links.Add([pscustomobject]@{ Url = $url; Label = $label })
		"$([char]1)$($links.Count - 1)$([char]1)"
	})
	$text = [regex]::Replace($text, '(?is)<ol[^>]*>(.*?)</ol>', {
		param($match)
		$counter = [ref]0
		# Keep the end tag: it ends the list with a blank line below.
		"$([regex]::Replace($match.Groups[1].Value, '(?i)<li[^>]*>', { $counter.Value++; "`n  $($counter.Value). " }.GetNewClosure()))</ol>"
	})
	$text = $text -replace '(?i)<li[^>]*>', "`n  * "
	$text = $text -replace '(?i)<br\s*/?>', "`n"
	# Each list item starts on a new line already, so its end adds no line; blocks end with a blank line.
	$text = $text -replace '(?i)</li>', '' -replace '(?i)</tr>', "`n" -replace '(?i)</(p|div|h[1-6]|ul|ol|table|blockquote)>', "`n`n"
	$text = $text -replace '(?i)<(strong|b)(\s[^>]*)?>', [char]2 -replace '(?i)</(strong|b)>', [char]3
	$text = $text -replace '(?i)<(em|i)(\s[^>]*)?>', [char]4 -replace '(?i)</(em|i)>', [char]5
	$text = $text -replace '<[^>]+>', ''
	$text = [Net.WebUtility]::HtmlDecode($text)
	# Keep the markers above, the line breaks, and the placeholders; drop other control characters.
	$text = $text -replace "[$([char]0x200B)$([char]0xFEFF)]", '' -replace "$([char]0xA0)", ' ' -replace '[\x00\x06-\x09\x0B-\x1F\x7F]', ' '
	# Move the style markers next to their text, so that they do not split a run of blank lines.
	$text = $text -replace '([\x02\x04])(\s+)', '$2$1' -replace '(\s+)([\x03\x05])', '$2$1'
	# Rich text often holds empty bold or italic paragraphs; their markers would keep a blank line from being blank.
	# The second pass drops a pair that held only an empty pair of the other style.
	for ($pass = 0; $pass -lt 2; $pass++) { $text = $text -replace '\x02(\s*)\x03', '$1' -replace '\x04(\s*)\x05', '$1' }
	$text = (($text -split "`n") | ForEach-Object {
		$line = ($_ -replace '(?<=\S) {2,}', ' ').TrimEnd()
		# List items keep one indent; other lines start at the margin.
		if ($line -match '^\s*((?:\d+\.|\*) .*)$') { "  $($Matches[1])" } else { $line.TrimStart() }
	}) -join "`n"
	$text = ($text -replace '\n{3,}', "`n`n").Trim()
	# Plain addresses in the text become hyperlinks too; closing punctuation stays text.
	$text = [regex]::Replace($text, 'https?://[^\s<>"''\x01-\x05]+', {
		param($match)
		$url = $match.Value
		$tail = ''
		while ($url.Length -gt 8 -and '.,;:!?)]'.Contains($url[-1])) {
			$tail = $url[-1] + $tail
			$url = $url.Substring(0, $url.Length - 1)
		}
		"$(Format-Hyperlink $url $url)$tail"
	})
	$text = $text.Replace([string][char]2, $ansi.Bold).Replace([string][char]3, $ansi.NoBold).Replace([string][char]4, $ansi.Italic).Replace([string][char]5, $ansi.NoItalic)
	$footnotes = [System.Collections.Generic.List[string]]::new()
	$text = [regex]::Replace($text, "\x01(\d+)\x01", {
		param($match)
		$link = $links[[int]$match.Groups[1].Value]
		if (-not $link.Label -or $link.Label -eq $link.Url) { return Format-Hyperlink $link.Url $link.Url }
		$footnotes.Add($link.Url)
		"$(Format-Hyperlink $link.Label $link.Url)$($ansi.Gray)[$($footnotes.Count)]$($ansi.Reset)"
	})
	if ($footnotes.Count) {
		$text += "`n`n$($ansi.Gray)Links$($ansi.Reset)"
		for ($index = 0; $index -lt $footnotes.Count; $index++) {
			$text += "`n$($ansi.Gray)[$($index + 1)]$($ansi.Reset) $(Format-Hyperlink $footnotes[$index] $footnotes[$index])"
		}
	}
	$text
}

# Sends GET requests to ediProd, 16 at a time, and passes each response to & $request.OnResponse $request $response,
# or the reason of a failure to & $request.OnFailure $request $message. OnResponse can return more requests, such as
# the next page of a query; they join the queue. Returns $false when ediProd ended the session.
function Invoke-GlowRequests {
	param([object]$Session, [object[]]$Requests)
	if (-not $Requests.Count) { return $true }
	$queue = [System.Collections.Generic.Queue[object]]::new([object[]]$Requests)
	$running = [System.Collections.Generic.List[object]]::new()
	while ($queue.Count -or $running.Count) {
		while ($running.Count -lt 16 -and $queue.Count) {
			$request = $queue.Dequeue()
			$running.Add([pscustomobject]@{ Request = $request; Task = Send-GlowRequest $Session 'GET' $request.Path })
		}
		# Short waits keep Ctrl+C responsive.
		$done = [System.Threading.Tasks.Task]::WaitAny([System.Threading.Tasks.Task[]]@($running | ForEach-Object Task), 200)
		if ($done -lt 0) { continue }
		$item = $running[$done]
		$running.RemoveAt($done)
		try {
			$response = Wait-GlowResponse $item.Task
		} catch {
			& $item.Request.OnFailure $item.Request $_.Exception.Message
			continue
		}
		if ($response.Status -eq 401) { return $false }
		foreach ($next in @(& $item.Request.OnResponse $item.Request $response)) {
			if ($next) { $queue.Enqueue($next) }
		}
	}
	$true
}

# The requests for the notes of the cards that have notes and were not read yet.
function New-NoteRequests {
	param([object[]]$Cards)
	foreach ($card in @($Cards | Where-Object { $_.HasNotes -and $null -eq $_.Notes })) {
		[pscustomobject]@{
			Path = "/cw1api/pave/tasks/$($card.TaskId)/notes"
			Card = $card
			OnResponse = {
				param($request, $response)
				$request.Card.Notes = if ($response.Status -lt 300) {
					try {
						ConvertFrom-NotesHtml ([string](ConvertFrom-Json -InputObject $response.Text).content)
					} catch {
						"$($ansi.Red)The notes cannot be shown: $($_.Exception.Message)$($ansi.Reset)"
					}
				} else {
					"$($ansi.Red)ediProd could not return the notes (HTTP $($response.Status)): $(Get-GlowMessage $response.Text)$($ansi.Reset)"
				}
			}
			OnFailure = { param($request, $message) $request.Card.Notes = "$($ansi.Red)$message$($ansi.Reset)" }
		}
	}
}

function Get-JobSource {
	param([string]$JobNumber)
	if ($JobNumber -match '^(WI|CS|PRJ)\d') { $jobSources[$Matches[1]] }
}

# The requests for the details and the description of the jobs of these cards that $Jobs does not hold yet. A job
# that ediProd cannot give, such as a ticket without a job key, gets no entry: its preview says that it was not read.
function New-JobDetailRequests {
	param([object[]]$Cards, [hashtable]$Jobs)
	$entries = [ordered]@{}
	foreach ($card in $Cards) {
		$key = [string]$card.JobNumber
		$source = Get-JobSource $key
		if (-not $source -or -not ($source.ByNumber -or $card.JobId) -or $Jobs.ContainsKey($key) -or $entries.Contains($key)) { continue }
		$entries[$key] = [pscustomobject]@{ Key = $key; Card = $card; Source = $source; Fields = [ordered]@{}; Description = $null; Error = $null }
	}
	# One OData query reads the fields of up to 20 jobs of a type; a work item or a project needs one more request for
	# its description.
	$requests = [System.Collections.Generic.List[object]]::new()
	$onFailure = { param($request, $message) foreach ($entry in $request.Entries) { $entry.Error = $message } }
	foreach ($source in $jobSources.Values) {
		$group = @($entries.Values | Where-Object Source -EQ $source)
		for ($offset = 0; $offset -lt $group.Count; $offset += 20) {
			$batch = @($group[$offset..([Math]::Min($offset + 20, $group.Count) - 1)])
			$filter = @($batch | ForEach-Object { if ($source.ByNumber) { "$($source.Key) eq '$($_.Key.Replace("'", "''"))'" } else { "$($source.Key) eq $($_.Card.JobId)" } }) -join ' or '
			$select = @($source.Key) + @($source.Columns.Keys) + @($source.DescriptionColumn | Where-Object { $_ })
			$requests.Add([pscustomobject]@{
				Path = "$($source.Set)?`$filter=$([uri]::EscapeDataString($filter))&`$select=$($select -join ',')&`$top=$($batch.Count)"
				Source = $source
				Entries = $batch
				OnFailure = $onFailure
				OnResponse = {
					param($request, $response)
					if ($response.Status -ge 300) {
						& $request.OnFailure $request "ediProd could not return the details (HTTP $($response.Status)): $(Get-GlowMessage $response.Text)"
						return
					}
					try {
						$source = $request.Source
						foreach ($row in @((ConvertFrom-Json -InputObject $response.Text -Depth 64).value | Where-Object { $_ })) {
							$key = [string]$row.($source.Key)
							$entry = $request.Entries | Where-Object { $(if ($source.ByNumber) { $_.Key } else { $_.Card.JobId }) -ieq $key } | Select-Object -First 1
							if (-not $entry) { continue }
							foreach ($column in $source.Columns.Keys) {
								$value = ConvertTo-CleanText $row.$column
								if ($value) { $entry.Fields[$source.Columns[$column]] = $value }
							}
							if ($source.DescriptionColumn) {
								$text = [string]$row.($source.DescriptionColumn)
								# Most incidents keep plain text, which can contain "<" too: keep its line breaks.
								if ($text -notmatch '(?i)</?(p|br|div|span|ul|ol|li|table|tr|td|b|i|strong|em|a|h[1-6])\b[^>]*>') {
									$text = [Net.WebUtility]::HtmlEncode($text) -replace '\r?\n', '<br>'
								}
								$entry.Description = ConvertFrom-NotesHtml $text
							}
						}
					} catch {
						& $request.OnFailure $request "The details cannot be shown: $($_.Exception.Message)"
					}
				}
			})
		}
		if (-not $source.Details) { continue }
		foreach ($entry in $group) {
			$requests.Add([pscustomobject]@{
				Path = $source.Details -f $entry.Card.JobId
				Entries = @($entry)
				OnFailure = $onFailure
				OnResponse = {
					param($request, $response)
					if ($response.Status -ge 300) {
						& $request.OnFailure $request "ediProd could not return the description (HTTP $($response.Status)): $(Get-GlowMessage $response.Text)"
						return
					}
					try {
						$request.Entries[0].Description = ConvertFrom-NotesHtml ([string](ConvertFrom-Json -InputObject $response.Text -Depth 64).content)
					} catch {
						& $request.OnFailure $request "The description cannot be shown: $($_.Exception.Message)"
					}
				}
			})
		}
	}
	[pscustomobject]@{ Entries = @($entries.Values); Requests = $requests.ToArray() }
}

# Reads the notes of the cards and the details of their jobs that were not read yet, in one pool of requests. Returns
# $false when ediProd ended the session; $Jobs then gets none of the jobs.
function Read-ChannelText {
	param([object]$Session, [object[]]$Cards, [hashtable]$Jobs)
	$notes = @(New-NoteRequests $Cards)
	$jobDetails = New-JobDetailRequests $Cards $Jobs
	$what = @(
		if ($notes.Count) { "the notes of $($notes.Count) tasks" }
		if ($jobDetails.Entries.Count) { "the descriptions of $($jobDetails.Entries.Count) jobs" }
	)
	if (-not $what.Count) { return $true }
	Write-Host "Reading $($what -join ' and ')..." -ForegroundColor DarkGray
	if (-not (Invoke-GlowRequests $Session (@($notes) + @($jobDetails.Requests)))) { return $false }
	foreach ($entry in $jobDetails.Entries) {
		$Jobs[$entry.Key] = [pscustomobject]@{ Fields = $entry.Fields; Description = $entry.Description; Error = $entry.Error }
	}
	$true
}
# ---- Tree ----

# The capability filter marks the tasks without a capability with this code; capability codes have no dash.
$noCapability = '-'

function Get-CapabilityCode {
	param([object]$Card)
	if ($Card.Capability) { [string]$Card.Capability } else { $noCapability }
}

# The cards that the channel tree shows: the startable ones or all, of the capabilities of the filter.
function Get-VisibleCards {
	param([object[]]$Cards, [bool]$ShowAll, [string[]]$Filter)
	@($Cards | Where-Object { ($ShowAll -or $_.Startable) -and (-not $Filter.Count -or (Get-CapabilityCode $_) -in $Filter) })
}

function Format-CapabilityFilter {
	param([string[]]$Filter)
	(@($Filter | ForEach-Object { if ($_ -eq $noCapability) { 'no capability' } else { $_ } }) -join ', ')
}

function Get-ChannelNodes {
	param([object[]]$Visible, [hashtable]$Collapsed)
	# An empty list can arrive as $null, which a pipeline would pass on as one card.
	$Visible = @($Visible | Where-Object { $_ })
	$known = @($zones | Where-Object Name | ForEach-Object Name)
	$nodes = [System.Collections.Generic.List[object]]::new()
	foreach ($zone in $zones) {
		$inZone = @($visible | Where-Object { if ($zone.Name) { $_.Zone -eq $zone.Name } else { $_.Zone -notin $known } })
		if (-not $zone.Name -and -not $inZone.Count) { continue }
		# A card moves up while its buffer is used: the highest penetration is the top of the board.
		$inZone = @($inZone | Sort-Object @{ Expression = 'Penetration'; Descending = $true }, @{ Expression = 'Startable'; Descending = $true }, Order)
		$isCollapsed = $Collapsed.ContainsKey($zone.Label)
		$nodes.Add([pscustomobject]@{ Kind = 'Zone'; Key = "Z:$($zone.Label)"; Zone = $zone; Cards = $inZone; Collapsed = $isCollapsed })
		if ($isCollapsed) { continue }
		for ($index = 0; $index -lt $inZone.Count; $index++) {
			$nodes.Add([pscustomobject]@{ Kind = 'Card'; Key = "T:$($inZone[$index].TaskId)"; Card = $inZone[$index]; Zone = $zone; Last = $index -eq $inZone.Count - 1 })
		}
	}
	$nodes.ToArray()
}

function Get-StatusText {
	param([object]$Card, [int]$Width)
	$word = switch ($Card.Status) { 'ReadyToStart' { 'Ready' } default { $Card.Status ?? '' } }
	$color = switch ($word) { 'Unclaimed' { $ansi.Gray } 'Ready' { $ansi.Green } 'Working' { $ansi.Green } 'Paused' { $ansi.Yellow } default { '' } }
	"$color$($word.PadRight($Width))$($ansi.Reset)"
}

function Format-NodeLine {
	param([object]$Node, [hashtable]$Widths, [bool]$ShowAll)
	if ($Node.Kind -eq 'Zone') {
		$count = $Node.Cards.Count
		$noun = if ($ShowAll) { if ($count -eq 1) { 'ticket' } else { 'tickets' } } elseif ($count -eq 1) { 'card' } else { 'cards' }
		$mark = if ($Node.Collapsed) { '+' } else { '-' }
		return "$($Node.Zone.Color)$mark $($Node.Zone.Label)$($ansi.Reset)  $($ansi.Gray)$count $noun$(if ($Node.Collapsed) { ', folded' })$($ansi.Reset)"
	}
	$card = $Node.Card
	$branch = if ($Node.Last) { '└─ ' } else { '├─ ' }
	$penetration = "$([Math]::Round($card.Penetration))%".PadLeft(5)
	$priority = if ($card.HasPriority) { '!' } else { ' ' }
	$estimate = (Format-Minutes $card.Estimate).PadLeft(5)
	$staff = ($card.Staff ?? '-').PadRight($Widths.Staff)
	$capability = ($card.Capability ?? '-').PadRight($Widths.Capability)
	if (-not $card.Startable) {
		# The board shows no card for this ticket yet.
		$status = ($(if ($card.Status -eq 'ReadyToStart') { 'Ready' } else { $card.Status ?? '' })).PadRight($Widths.Status)
		return "$($ansi.Gray)$branch$penetration $priority$($card.JobNumber)  $estimate  $staff  $capability  $status  $($card.Title)  $($card.JobTitle)$($ansi.Reset)"
	}
	# A dash, for no assignee or no capability, is gray.
	$staffText = if ($card.Staff) { $staff } else { "$($ansi.Gray)$staff$($ansi.Reset)" }
	$capabilityText = if ($card.Capability) { $capability } else { "$($ansi.Gray)$capability$($ansi.Reset)" }
	"$($ansi.Gray)$branch$($ansi.Reset)$($Node.Zone.Color)$penetration$($ansi.Reset) $($ansi.Red)$priority$($ansi.Reset)$($card.JobNumber)  $estimate  $staffText  $capabilityText  $(Get-StatusText $card $Widths.Status)  $($card.Title)  $($ansi.Gray)$($card.JobTitle)$($ansi.Reset)"
}

function Get-NodePreview {
	param([object]$Node)
	$lines = [System.Collections.Generic.List[string]]::new()
	$field = { param($label, $value) if ($value) { $lines.Add("$($ansi.Gray)$($label.PadRight(12))$($ansi.Reset)$value") } }
	if ($Node.Kind -eq 'Zone') {
		$lines.Add("$($Node.Zone.Color)$($Node.Zone.Label)$($ansi.Reset)  $($ansi.Gray)$($Node.Zone.Range)$($ansi.Reset)")
		$lines.Add('')
		if (-not $Node.Cards.Count) {
			$lines.Add("$($ansi.Gray)No cards in this zone.$($ansi.Reset)")
		}
		foreach ($card in $Node.Cards) {
			$lines.Add("$("$([Math]::Round($card.Penetration))%".PadLeft(5))  $(Format-Hyperlink $card.JobNumber $card.JobUrl)  $($card.Title)")
		}
		$lines.Add('')
		$lines.Add("$($ansi.Gray)Enter folds or unfolds the zone.$($ansi.Reset)")
		return $lines -join "`n"
	}
	# The job part of the preview follows this text: Get-JobPreview.
	$card = $Node.Card
	$lines.Add("$($ansi.Section)Task$($ansi.Reset)  $($ansi.Bold)$(Format-Hyperlink $card.Title $card.TaskUrl)$($ansi.Reset)")
	$lines.Add('')
	$startable = if ($card.Startable) { "$($ansi.Green)startable$($ansi.Reset)" } else { "$($ansi.Yellow)not startable yet$($ansi.Reset)" }
	& $field 'Status' "$($card.Status)$(if ($card.TaskStatus) { " ($($card.TaskStatus))" }), $startable"
	& $field 'Assignee' ($card.Staff ?? 'unclaimed')
	& $field 'Capability' ((@($card.Capability, $card.CapabilityName) | Where-Object { $_ }) -join '  ')
	& $field 'Type' ((@($card.TypeCode, $card.TypeName) | Where-Object { $_ }) -join '  ')
	& $field 'Estimate' (Format-Minutes $card.Estimate)
	& $field 'Zone' "$($Node.Zone.Label), buffer penetration $([Math]::Round($card.Penetration))%"
	& $field 'Workflow' $card.Workflow
	if ($null -ne $card.Remaining -or $null -ne $card.Planned) {
		& $field 'Job time' "$(Format-Minutes $card.Remaining) left of $(Format-Minutes $card.Planned) planned"
	}
	& $field 'Startable' $(if ($since = Format-Time $card.StartableSince) { "since $since" })
	& $field 'Released' (Format-Time $card.ReleasedAt)
	& $field 'Delivery' (Format-Time $card.AgreedDelivery)
	& $field 'Priority' $(if ($card.HasPriority) { "$($ansi.Red)yes$($ansi.Reset)" })
	& $field 'Criticality' $card.Criticality
	$first = $true
	foreach ($tag in $card.Tags) {
		$text = (@((ConvertTo-CleanText $tag.code), (ConvertTo-CleanText $tag.description)) | Where-Object { $_ }) -join '  '
		if ($first) { & $field 'Tags' $text; $first = $false } else { $lines.Add("$(''.PadRight(12))$text") }
	}
	& $field 'Task link' (Format-Hyperlink $card.TaskUrl $card.TaskUrl)
	$lines.Add('')
	$lines.Add("$($ansi.Bold)Task notes$($ansi.Reset)")
	$lines.Add($(if (-not $card.HasNotes) { "$($ansi.Gray)No notes.$($ansi.Reset)" } elseif ($null -eq $card.Notes) { "$($ansi.Gray)The notes were not read.$($ansi.Reset)" } else { $card.Notes }))
	$lines -join "`n"
}

# The job part of a task preview, below the task: one text for all tasks of the job.
function Get-JobPreview {
	param([object]$Card, [object]$Job)
	$lines = [System.Collections.Generic.List[string]]::new()
	$field = { param($label, $value) if ($value) { $lines.Add("$($ansi.Gray)$($label.PadRight(12))$($ansi.Reset)$value") } }
	$kind = (Get-JobSource $Card.JobNumber).Kind ?? 'Job'
	# Two line breaks end the task notes and leave a blank line.
	$lines.Add('')
	$lines.Add('')
	$lines.Add("$($ansi.Section)$kind $(Format-Hyperlink $Card.JobNumber $Card.JobUrl)$($ansi.Reset)  $($ansi.Bold)$($Card.JobTitle)$($ansi.Reset)")
	& $field 'Job link' (Format-Hyperlink $Card.JobUrl $Card.JobUrl)
	if ($Job) {
		foreach ($name in @($Job.Fields.Keys)) { & $field $name $Job.Fields[$name] }
	}
	$lines.Add('')
	$lines.Add("$($ansi.Bold)$kind description$($ansi.Reset)")
	if (-not $Job) {
		$lines.Add("$($ansi.Gray)The description was not read.$($ansi.Reset)")
	} elseif ($Job.Description) {
		$lines.Add($Job.Description)
	} elseif (-not $Job.Error) {
		$lines.Add("$($ansi.Gray)No description.$($ansi.Reset)")
	}
	# The fields and the description come from separate requests, so one of them can fail alone.
	if ($Job.Error) { $lines.Add("$($ansi.Red)$($Job.Error)$($ansi.Reset)") }
	$lines -join "`n"
}

# The preview files of a run live in its own temporary directory. Its lock marks the directory in use,
# so that a later run deletes only the directories of runs that ended without cleanup.
function New-BoardPreviewDirectory {
	$base = [IO.Path]::GetTempPath()
	foreach ($old in [IO.Directory]::GetDirectories($base, 'board-preview-*')) {
		if ([IO.Path]::GetFileName($old) -notmatch '^board-preview-[0-9a-f]{32}$') { continue }
		if ([IO.Directory]::GetCreationTimeUtc($old) -gt [DateTime]::UtcNow.AddMinutes(-1)) { continue }
		try {
			$probe = [IO.File]::Open((Join-Path $old '.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
			$probe.Dispose()
			[IO.Directory]::Delete($old, $true)
		} catch {
			# A running instance holds the lock.
		}
	}
	$directory = Join-Path $base "board-preview-$([guid]::NewGuid().ToString('N'))"
	$null = [IO.Directory]::CreateDirectory($directory)
	[pscustomobject]@{ Path = $directory; Lock = [IO.File]::Open((Join-Path $directory '.lock'), 'CreateNew', 'ReadWrite', 'None') }
}

# Writes the preview files of the nodes: <index>.txt, and one job<n>.txt per job, which all tasks of the job show
# below their own text. Returns the job file of each node; a zone shows the empty file.
function Write-NodePreviews {
	param([object[]]$Nodes, [string]$Directory, [hashtable]$Jobs)
	foreach ($file in [IO.Directory]::GetFiles($Directory, '*.txt')) { [IO.File]::Delete($file) }
	$encoding = [Text.UTF8Encoding]::new($false)
	$emptyPath = Join-Path $Directory 'empty.txt'
	[IO.File]::WriteAllText($emptyPath, '', $encoding)
	$jobFiles = @{}
	$result = [string[]]::new($Nodes.Count)
	for ($index = 0; $index -lt $Nodes.Count; $index++) {
		$node = $Nodes[$index]
		[IO.File]::WriteAllText((Join-Path $Directory "$index.txt"), (Get-NodePreview $node), $encoding)
		$result[$index] = $emptyPath
		if ($node.Kind -ne 'Card') { continue }
		$job = [string]$node.Card.JobNumber
		if (-not $jobFiles.ContainsKey($job)) {
			$jobFiles[$job] = Join-Path $Directory "job$($jobFiles.Count).txt"
			[IO.File]::WriteAllText($jobFiles[$job], (Get-JobPreview $node.Card $Jobs[$job]), $encoding)
		}
		$result[$index] = $jobFiles[$job]
	}
	, $result
}

# Runs fzf with cmd as the shell of the preview command. Returns the output lines and the exit code.
function Invoke-BoardFzf {
	param([string[]]$Lines, [string[]]$Arguments)
	$saved = @{}
	foreach ($name in 'SHELL', 'FZF_DEFAULT_OPTS', 'FZF_DEFAULT_OPTS_FILE') { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
	try {
		# fzf runs the preview through $env:SHELL when it is set, for example by Git Bash; type needs cmd, the default.
		[Environment]::SetEnvironmentVariable('SHELL', $null)
		# board reads the output of its own options; defaults such as --multi or --print-query would change it.
		# BOARD_FZF_OPTS holds the options of the user for board, such as colors.
		[Environment]::SetEnvironmentVariable('FZF_DEFAULT_OPTS', $env:BOARD_FZF_OPTS)
		[Environment]::SetEnvironmentVariable('FZF_DEFAULT_OPTS_FILE', $null)
		$output = @($Lines | fzf @Arguments)
		[pscustomobject]@{ Output = $output; Code = $LASTEXITCODE }
	} finally {
		foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
	}
}

# The values of a card for the commands of the settings file.
function New-CardContext {
	param([object]$Card)
	New-JobCommandContext -JobNumber $Card.JobNumber -JobKey $Card.JobId -JobUrl $Card.JobUrl -TaskKey $Card.TaskId -TaskUrl $Card.TaskUrl -TaskType $Card.TypeCode -Capability $Card.Capability -TaskTitle $Card.Title
}

function Show-ChannelTree {
	param([object[]]$Nodes, [string[]]$JobFiles, [string]$Directory, [int]$Position, [string]$Header, [bool]$ShowAll)
	$cards = @($Nodes | Where-Object Kind -EQ 'Card' | ForEach-Object Card)
	$widths = @{
		Staff = [Math]::Max(3, ($cards | ForEach-Object { ([string]$_.Staff).Length } | Measure-Object -Maximum).Maximum)
		Capability = [Math]::Max(3, ($cards | ForEach-Object { ([string]$_.Capability).Length } | Measure-Object -Maximum).Maximum)
		Status = [Math]::Max(5, ($cards | ForEach-Object { $(if ($_.Status -eq 'ReadyToStart') { 5 } else { ([string]$_.Status).Length }) } | Measure-Object -Maximum).Maximum)
	}
	# The footer shows the keys of the commands for the selected card. It shares the width of the list, which is half
	# the window.
	$encoding = [Text.UTF8Encoding]::new($false)
	$footerWidth = [Math]::Max(20, [int][Math]::Floor([Console]::WindowWidth / 2) - 4)
	$footers = [string[]]::new($Nodes.Count)
	# Fields 2 and 3 are the preview file of the node and the file of its job, and field 4 is the footer file of the node,
	# which fzf quotes for cmd; field 5 is the node index.
	$lines = for ($index = 0; $index -lt $Nodes.Count; $index++) {
		$node = $Nodes[$index]
		$footers[$index] = if ($node.Kind -eq 'Card') { Format-JobCommandKeys $script:commandSet.Commands (New-CardContext $node.Card) $footerWidth } else { '' }
		$footerPath = Join-Path $Directory "$index.keys"
		[IO.File]::WriteAllText($footerPath, $footers[$index], $encoding)
		"$(Format-NodeLine $node $widths $ShowAll)`t$(Join-Path $Directory "$index.txt")`t$($JobFiles[$index])`t$footerPath`t$index"
	}
	# The keys of the commands come back with --expect too.
	$keys = @(Add-JobMenuKeyPairs 'b', 'c', 'j', 'q', 'r', 'v', 'f5', 'x') + @($script:commandSet.Commands | ForEach-Object { $_.Keys })
	# The focus event does not come when pos() keeps the first line, so --footer shows the footer of the start line.
	$footer = if ($Position -ge 1 -and $Position -le $Nodes.Count) { $footers[$Position - 1] } else { '' }
	# --sync loads the input before the start event; otherwise pos() runs on an empty list and the focus is lost.
	$result = Invoke-BoardFzf $lines @($fzfStyle + @('--no-input', '--disabled', '--sync', '--ansi', "--delimiter=`t", '--with-nth=1',
		'--preview=type {2} & type {3}', '--preview-window=right,50%,wrap', "--header=$Header", '--header-first',
		"--footer=$footer", '--bind=focus:transform-footer:type {4}',
		"--expect=$($keys -join ',')", "--bind=start:pos($Position)"))
	if ($result.Code -eq 2) { throw 'fzf cannot show the channel.' }
	# Esc and Ctrl+C give no output. With --expect, the output is the key and then the selection.
	if ($result.Output.Count -lt 2 -or -not $result.Output[1]) { return $null }
	$index = [int]($result.Output[1] -split "`t")[-1]
	[pscustomobject]@{ Key = Resolve-JobMenuKey $result.Output[0]; Node = $Nodes[$index]; Index = $index }
}

# Shows the boards. Returns the key ('' for Enter, or 'r') and the selected board, or $null to quit.
function Select-Board {
	param([object[]]$Boards, [int]$Position, [bool]$AutoSelect, [string]$Header)
	$nameWidth = [Math]::Min(48, [int]($Boards | ForEach-Object { ([string]$_.Name).Length } | Measure-Object -Maximum).Maximum)
	$lines = for ($index = 0; $index -lt $Boards.Count; $index++) {
		$board = $Boards[$index]
		$name = ($board.Name ?? $board.Id).PadRight($nameWidth)
		if ($board.Kind -eq 'Visual') {
			"$($ansi.Gray)$name  Visual Board, opens in ediProd$($ansi.Reset)`t$index"
		} else {
			$description = if ($board.Description -ne $board.Name) { $board.Description }
			"$($ansi.Bold)$name$($ansi.Reset)  $($ansi.Gray)$description$($ansi.Reset)`t$index"
		}
	}
	# Enter on an empty list does nothing (accept-non-empty would quit there); r still reads the boards again.
	$arguments = @($fzfStyle + @('--no-input', '--disabled', '--sync', '--height=~20', '--ansi', "--delimiter=`t", '--with-nth=1',
		"--header=$Header", '--header-first', "--expect=$((Add-JobMenuKeyPairs 'q', 'r', 'f5') -join ',')", '--bind=enter:transform:if %FZF_MATCH_COUNT% gtr 0 (echo accept)',
		"--bind=start:pos($Position)"))
	if ($AutoSelect) { $arguments += '--select-1' }
	$result = Invoke-BoardFzf @($lines) $arguments
	if ($result.Code -eq 2) { throw 'fzf cannot show the board list.' }
	$key = Resolve-JobMenuKey $result.Output[0]
	$index = if ($result.Output.Count -ge 2 -and $result.Output[1]) { [int]($result.Output[1] -split "`t")[-1] } else { -1 }
	# r reads the boards again, also when the list is empty.
	if ($key -in 'r', 'f5') { return [pscustomobject]@{ Key = 'r'; Board = $(if ($index -ge 0) { $Boards[$index] }); Index = $index } }
	if ($index -lt 0 -or $key -eq 'q') { return $null }
	[pscustomobject]@{ Key = $key; Board = $Boards[$index]; Index = $index }
}

# Shows the capabilities of the channel owner with their task counts, the other capabilities of the tasks, and a line
# for the tasks without a capability, with the codes of $Marked marked. Returns the action ('apply' or 'reload') and the
# marked codes, or $null for Esc.
function Select-Capabilities {
	param([object[]]$Capabilities, [object[]]$Cards, [string[]]$Marked, [string]$OwnerCode, [string]$Header)
	# An empty list can arrive as $null, which a pipeline would pass on as one card.
	$Cards = @($Cards | Where-Object { $_ })
	$items = [ordered]@{}
	foreach ($capability in $Capabilities) { $items[$capability.Code] = [pscustomobject]@{ Code = $capability.Code; Description = $capability.Description; Own = $true } }
	foreach ($card in $Cards) {
		$code = [string]$card.Capability
		if ($code -and -not $items.Contains($code)) { $items[$code] = [pscustomobject]@{ Code = $code; Description = $card.CapabilityName; Own = $false } }
	}
	# A task can be assigned to a staff member without a capability.
	if ($noCapability -in $Marked -or @($Cards | Where-Object { -not $_.Capability }).Count) {
		$items[$noCapability] = [pscustomobject]@{ Code = $noCapability; Description = 'Tasks without a capability'; Own = $true }
	}
	foreach ($code in $Marked) {
		if (-not $items.Contains($code)) { $items[$code] = [pscustomobject]@{ Code = $code; Description = $null; Own = $false } }
	}
	$list = @($items.Values)
	$codeWidth = [Math]::Max(4, [int]($list | ForEach-Object { $_.Code.Length } | Measure-Object -Maximum).Maximum)
	$textWidth = [Math]::Min(56, [Math]::Max(11, [int]($list | ForEach-Object { ([string]$_.Description).Length } | Measure-Object -Maximum).Maximum))
	# $null capabilities were not read: then no line can say that a capability is not the owner's.
	$known = $null -ne $Capabilities
	$lines = foreach ($item in $list) {
		$count = @($Cards | Where-Object { (Get-CapabilityCode $_) -eq $item.Code }).Count
		$text = [string]$item.Description
		if ($text.Length -gt $textWidth) { $text = $text.Substring(0, $textWidth - 3) + '...' }
		$tasks = if ($count) { "$count task$(if ($count -ne 1) { 's' })" } else { '' }
		$other = $known -and -not $item.Own
		$color = if ($other) { $ansi.Gray } else { '' }
		"$color$($item.Code.PadRight($codeWidth))  $($text.PadRight($textWidth))  $($ansi.Reset)$($ansi.Gray)$tasks$(if ($other) { "  not a capability of $OwnerCode" })$($ansi.Reset)`t$($item.Code)"
	}
	# fzf prints the marked lines, or the current line when no line is marked; the "nomarks" line tells these apart.
	# The lines of the list always hold a tab, and the action lines hold none.
	$action = { param($name) "transform:if %FZF_SELECT_COUNT% equ 0 (echo print[nomarks]+print[$name]+accept) else (echo print[$name]+accept)" }
	$start = @(for ($index = 0; $index -lt $list.Count; $index++) { if ($list[$index].Code -in $Marked) { "pos($($index + 1))+select" } }) + @('pos(1)')
	$result = Invoke-BoardFzf @($lines) @($fzfStyle + @('--no-input', '--disabled', '--sync', '--multi', '--marker=*', '--height=~25', '--ansi',
		"--delimiter=`t", '--with-nth=1', "--header=$Header", '--header-first', '--color=marker:yellow', '--bind=space:toggle+down',
		"--bind=enter:$(& $action 'apply')", "--bind=double-click:$(& $action 'apply')", "--bind=r:$(& $action 'reload')",
		"--bind=$($jobMenuKeyPairs['r']):$(& $action 'reload')", "--bind=f5:$(& $action 'reload')", "--bind=start:$($start -join '+')"))
	if ($result.Code -eq 2) { throw 'fzf cannot show the capabilities.' }
	$output = @($result.Output)
	$name = @($output | Where-Object { $_ -in 'apply', 'reload' })[0]
	if (-not $name) { return $null }
	# Codes is an array also when it is empty: an if statement would turn @() into no value.
	$codes = [string[]]@(if ($output -notcontains 'nomarks') { $output | Where-Object { $_ -match "`t" } | ForEach-Object { ($_ -split "`t")[-1] } })
	[pscustomobject]@{ Action = $name; Codes = $codes }
}

function Open-Link {
	param([string]$Url, [string]$What)
	if (-not $Url) { return "There is no link to $What." }
	Open-UserItem $Url
	$null
}

# Reads the capabilities of the channel owner again. A failure keeps the list that board has, and shows the error in
# the capability list.
function Update-StaffCapabilities {
	param([object]$Owner)
	try {
		$lists = Read-StaffLists $Owner -Capabilities
	} catch [System.Management.Automation.PipelineStoppedException] {
		throw
	} catch {
		# Read-StaffLists throws only when no session works.
		$script:capabilityError = $_.Exception.Message
		return
	}
	$script:capabilityError = $lists.CapabilityError
	if (-not $lists.CapabilityError) { $script:staffCapabilities = $lists.Capabilities }
}

# Runs a command of the settings file for a card: the command of Key, or else the command that the user selects in the
# list of the commands of the card. Returns { Notice; Reload }.
function Invoke-CardCommand {
	param([object]$Card, [string]$Key)
	$result = [pscustomobject]@{ Notice = $null; Reload = $false }
	if (-not $Card) {
		$result.Notice = 'Select a task to run a command.'
		return $result
	}
	$context = New-CardContext $Card
	$commands = @($script:commandSet.Commands)
	if ($Key) {
		$command = $commands | Where-Object { $_.Keys -ccontains $Key } | Select-Object -First 1
		# After r, a key of the last tree can belong to no command.
		if (-not $command) { return $result }
		$mismatch = Get-JobCommandMismatch $command $context
		if ($mismatch) {
			$result.Notice = "'$($command.Name)' does not apply to this task: $mismatch"
			return $result
		}
	} else {
		$applicable = @($commands | Where-Object { Test-JobCommandApplies $_ $context })
		$errors = @($script:commandSet.Errors)
		$file = Split-Path -Leaf $configPath
		if (-not $applicable.Count -and -not $errors.Count) {
			$result.Notice = if ($commands.Count) { "No command of $file applies to this task." } else { "$file has no commands. ""board -Help"" shows how to add them." }
			return $result
		}
		# Without a command, the list shows the errors at the full width of the window; the tree header cuts them.
		$keys = if ($applicable.Count) { 'Enter run  Esc back' } else { "No valid command of $file applies to this task.  Esc back" }
		$header = "Commands for $($Card.JobNumber): $($Card.Title)`n$keys"
		foreach ($line in (Format-JobCommandErrors $errors $(if ($applicable.Count) { 3 } else { 10 }))) { $header += "`n$($ansi.Yellow)$line$($ansi.Reset)" }
		$command = Select-JobCommand -Commands $applicable -Context $context -Header $header -Style $fzfStyle -Fzf { param($lines, $arguments) Invoke-BoardFzf $lines $arguments }
		if (-not $command) { return $result }
	}
	$run = Invoke-JobCommand $command $context
	$result.Notice = $run.Notice
	# A command that did not start changed nothing.
	$result.Reload = $command.Reload -and $run.Started
	$result
}

# Shows the channel of one board until the user goes back ('back') or quits ('quit'). $Board holds the ID and the name
# of a board from the list, or only the name or the ID that the user gave.
function Show-Channel {
	param([object]$Board, [object]$Owner, [object]$Preview)
	$showAll = [bool]$All
	$collapsed = @{}
	$data = $null
	$reload = $true
	$focusKey = $null
	$focusIndex = 0
	$notice = $null
	# The marks of the capability list while it is open, and $null while the tree shows.
	$capabilityMarks = $null
	while ($true) {
		if ($reload) {
			$reload = $false
			# The user can change the commands while board runs. The start of board has read them already.
			if ($data) { $script:commandSet = Read-JobCommands $configPath }
			Write-Host "Reading the $($Owner.Code) channel of $($Board.Name ?? $Board.Id)..." -ForegroundColor DarkGray
			try {
				$data = Use-Session {
					param($session)
					$boardInfo = if ($Board.Id) { [pscustomobject]@{ Id = $Board.Id; Name = $Board.Name ?? $Board.Id } } else { Resolve-PaveBoard $session $Board.Name }
					$channel = Read-ChannelData $session $boardInfo $Owner.Code
					# Jobs holds the details of the jobs by job number, as Read-ChannelText reads them.
					[pscustomobject]@{ Board = $boardInfo; Channel = $channel; Cards = @(ConvertTo-BoardCards $channel.Tickets); Jobs = @{}; ReadAt = Get-Date }
				}
				Set-BoardTab $data.Board.Name
			} catch [System.Management.Automation.PipelineStoppedException] {
				throw
			} catch {
				# The first read has nothing to show; a failed reload keeps the channel that board has.
				if (-not $data) { throw }
				# The notice of a command stays above this one.
				$notice = (@($notice, "The channel was not read again: $($_.Exception.Message)") | Where-Object { $_ }) -join "`n"
			}
		}
		if ($null -ne $capabilityMarks) {
			$header = "Capabilities of $($Owner.Code): show only their tasks`nSpace mark  Enter apply  r reload  Esc back`n" +
				"$($ansi.Gray)Enter with no marks shows the tasks of all capabilities.$($ansi.Reset)"
			if ($script:capabilityError) { $header += "`n$($ansi.Red)$($script:capabilityError)$($ansi.Reset)" }
			# A notice can have more lines, such as the result of a command and a failed reload.
			foreach ($line in @($notice -split "`n" | Where-Object { $_ })) { $header += "`n$($ansi.Yellow)$($line -replace '[\x00-\x1f\x7f]', '?')$($ansi.Reset)" }
			$selection = Select-Capabilities -Capabilities $script:staffCapabilities -Cards @(Get-VisibleCards $data.Cards $showAll @()) `
				-Marked $capabilityMarks -OwnerCode $Owner.Code -Header $header
			if (-not $selection) {
				$capabilityMarks = $null
			} elseif ($selection.Action -eq 'apply') {
				$script:capabilityFilter = $selection.Codes
				$capabilityMarks = $null
			} else {
				# r reads the capabilities and the tasks of the channel again; the marks stay.
				$capabilityMarks = $selection.Codes
				$notice = $null
				Update-StaffCapabilities $Owner
				$reload = $true
				continue
			}
		}
		$filter = $script:capabilityFilter
		# @() keeps an empty result an array: $null would reach Get-ChannelNodes as one card.
		$visible = @(Get-VisibleCards $data.Cards $showAll $filter)
		try {
			Use-Session {
				param($session)
				if (-not (Read-ChannelText $session $visible $data.Jobs)) { throw [System.UnauthorizedAccessException]::new('ediProd ended the session.') }
			}
		} catch [System.Management.Automation.PipelineStoppedException] {
			throw
		} catch {
			# The tree shows without the notes and the job descriptions that were not read.
			$notice = (@($notice, "The notes were not read: $($_.Exception.Message)") | Where-Object { $_ }) -join "`n"
		}
		$nodes = @(Get-ChannelNodes $visible $collapsed)
		$jobFiles = Write-NodePreviews $nodes $Preview.Path $data.Jobs
		$index = [Array]::FindIndex($nodes, [Predicate[object]] { param($node) $node.Key -eq $focusKey })
		if ($index -lt 0) { $index = [Math]::Min($focusIndex, $nodes.Count - 1) }

		$ownerName = $data.Channel.OwnerName ?? $Owner.Name
		$total = $data.Cards.Count
		$shown = if ($filter.Count) {
			"$($visible.Count) $(if ($showAll) { 'tickets' } else { 'cards' }) of $total tickets"
		} elseif ($showAll) {
			"all $total tickets"
		} else {
			"$(@($data.Cards | Where-Object Startable).Count) cards of $total tickets"
		}
		# The header shares the width of the list, which is half the window: keep its lines short.
		$header = "$($ansi.Bold)$($data.Board.Name)$($ansi.Reset) $($ansi.Gray)|$($ansi.Reset) $(if ($ownerName) { "$ownerName " })($($Owner.Code))`n" +
			"$($ansi.Gray)$shown, read at $($data.ReadAt.ToString('HH:mm'))$($ansi.Reset)`n"
		if ($filter.Count) { $header += "$($ansi.Yellow)Capabilities: $(Format-CapabilityFilter $filter)$($ansi.Reset)`n" }
		$header += "Enter open  j job  v all/cards  c capabilities`n$(if ($script:commandSet.Commands.Count) { 'x commands  ' })r reload  b back  q quit"
		foreach ($line in (Format-JobCommandErrors $script:commandSet.Errors 1)) { $header += "`n$($ansi.Yellow)$line$($ansi.Reset)" }
		if (-not $data.Channel.IsChannel) { $header += "`n$($ansi.Yellow)$($Owner.Code) has no channel on this board.$($ansi.Reset)" }
		# A notice can have more lines, such as the result of a command and a failed reload. The header has the width of
		# the list, half the window, so the notice breaks into lines of that width; fzf would cut it.
		$noticeWidth = [int][Math]::Floor([Console]::WindowWidth / 2) - 3
		foreach ($line in @(Split-MenuNotice $notice $noticeWidth)) { $header += "`n$($ansi.Yellow)$line$($ansi.Reset)" }
		$notice = $null

		$choice = Show-ChannelTree -Nodes $nodes -JobFiles $jobFiles -Directory $Preview.Path -Position ($index + 1) -Header $header -ShowAll $showAll
		if (-not $choice) { return 'back' }
		$focusKey = $choice.Node.Key
		$focusIndex = $choice.Index
		$card = $choice.Node.Card
		switch ($choice.Key) {
			'' {
				if ($choice.Node.Kind -eq 'Zone') {
					$label = $choice.Node.Zone.Label
					if ($collapsed.ContainsKey($label)) { $collapsed.Remove($label) } else { $collapsed[$label] = $true }
				} else {
					$notice = Open-Link $card.TaskUrl 'this task'
				}
			}
			'j' { $notice = if ($card) { Open-Link $card.JobUrl 'this job' } else { 'Select a task to open its job.' } }
			'v' { $showAll = -not $showAll }
			'c' { $capabilityMarks = [string[]]@($script:capabilityFilter | Where-Object { $_ }) }
			{ $_ -in 'r', 'f5' } { $reload = $true }
			'b' { return 'back' }
			'q' { return 'quit' }
			default {
				# x, or the key of a command.
				$run = Invoke-CardCommand $card $(if ($choice.Key -ne 'x') { $choice.Key })
				$notice = $run.Notice
				if ($run.Reload) { $reload = $true }
			}
		}
	}
}

# ---- Main ----

if ($Help) {
	Show-BoardHelp
	return
}
if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) {
	throw 'board needs an interactive console. In scripts, use GetWIs -Board.'
}
if (-not (Ensure-Fzf -ProbeArguments $fzfProbe)) { exit 1 }
$channelCode = $null
if ($Channel) {
	if ($Channel -notmatch $ediProdStaffCodePattern) { throw "Invalid -Channel value '$Channel'. Use a staff code such as ABC." }
	$channelCode = $Channel.ToUpperInvariant()
}
$configPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ConfigFile)

Write-Host 'Checking the sign-in of the edi CLI...' -ForegroundColor DarkGray
$signedIn = Get-SignedInStaff
$preview = New-BoardPreviewDirectory
try {
	$owner = $null
	if (-not $channelCode) {
		$channelCode = Read-StaffCodeSetting $configPath
		if (-not $channelCode) { $owner = Request-StaffCode $configPath $signedIn.Code }
	}
	if (-not $owner) {
		$owner = Find-Staff $channelCode
		if (-not $owner) {
			$fix = if ($Channel) { 'Check -Channel.' } else { "Fix the staff code in $configPath." }
			throw "ediProd has no staff member with the code $channelCode. $fix"
		}
	}
	# The tree header shows the errors too; the board list starts below these lines.
	$commandSet = Read-JobCommands $configPath
	foreach ($problem in $commandSet.Errors) { Write-Host $problem -ForegroundColor Yellow }
	# A problem with the color does not stop board: the tab gets the default color.
	try {
		$boardTabColor = (Read-TabColorSettings $configPath).Board
	} catch {
		Write-Host "$($_.Exception.Message) board gives the tab the color $boardTabColor." -ForegroundColor Yellow
	}
	$lists = Read-StaffLists $owner -Capabilities -Boards:(-not $Board)
	$staffCapabilities = $lists.Capabilities
	$capabilityError = $lists.CapabilityError

	if ($Board) {
		# A board that the user gave has no list to go back to.
		[void](Show-Channel -Board ([pscustomobject]@{ Kind = 'Pave'; Id = $null; Name = $Board.Trim() }) -Owner $owner -Preview $preview)
	} else {
		# Each kind of board is $null when it could not be read. The boards of the new PAVE come first: only they show a
		# channel.
		$paveBoards = @($lists.Pave | Where-Object { $_ })
		$visualBoards = @($lists.Visual | Where-Object { $_ })
		$boards = @($paveBoards) + @($visualBoards)
		$boardError = $lists.BoardError
		$position = 1
		# A list of one board of the new PAVE opens that board at once, but only at the start, and not when a list has an
		# error to show.
		$autoSelect = $boards.Count -eq 1 -and $boards[0].Kind -eq 'Pave' -and -not $boardError
		$notice = $null
		while ($true) {
			$header = "Boards with a channel of $($owner.Code)$(if ($owner.Name) { " ($($owner.Name))" })`nEnter open  r reload  q quit"
			if ($boardError) {
				$header += "`n$($ansi.Red)$boardError$($ansi.Reset)"
			} elseif (-not $boards.Count) {
				$header += "`n$($ansi.Yellow)$($owner.Code) has no channel on a board.$($ansi.Reset)"
			}
			if ($notice) { $header += "`n$($ansi.Yellow)$notice$($ansi.Reset)" }
			$notice = $null
			$choice = Select-Board -Boards $boards -Position $position -AutoSelect $autoSelect -Header $header
			$autoSelect = $false
			if (-not $choice) { break }
			if ($choice.Key -eq 'r') {
				$focusId = if ($choice.Board) { $choice.Board.Id }
				try {
					$lists = Read-StaffLists $owner -Boards
					# A kind of board that could not be read keeps the boards that board has.
					$boardError = $lists.BoardError
					if ($null -ne $lists.Pave) { $paveBoards = @($lists.Pave | Where-Object { $_ }) }
					if ($null -ne $lists.Visual) { $visualBoards = @($lists.Visual | Where-Object { $_ }) }
					$boards = @($paveBoards) + @($visualBoards)
				} catch [System.Management.Automation.PipelineStoppedException] {
					throw
				} catch {
					# Read-StaffLists throws only when no session works; the list that board has stays.
					$boardError = $_.Exception.Message
				}
				$position = [Array]::FindIndex($boards, [Predicate[object]] { param($item) $item.Id -eq $focusId }) + 1
				if ($position -lt 1) { $position = 1 }
				continue
			}
			$position = $choice.Index + 1
			if ($choice.Board.Kind -eq 'Visual') {
				# board cannot read a legacy Visual Board.
				$notice = Open-Link $choice.Board.Url 'this Visual Board'
				continue
			}
			try {
				$result = Show-Channel -Board $choice.Board -Owner $owner -Preview $preview
			} catch [System.Management.Automation.PipelineStoppedException] {
				throw
			} catch {
				# The list shows again below the message.
				Write-Host $_.Exception.Message -ForegroundColor Red
				$result = 'back'
			}
			if ($result -eq 'quit') { break }
		}
	}
} finally {
	Reset-BoardTab
	Close-GlowSession $glowSession
	$preview.Lock.Dispose()
	try {
		[IO.Directory]::Delete($preview.Path, $true)
	} catch {
		Write-Warning "Cannot delete the preview files in '$($preview.Path)'. The next run of board deletes them."
	}
}
# Quitting with Esc leaves the exit code 130 of fzf; a quit is a success.
exit 0
