# The commands that the user adds to the menus of board and GetWIs, for a task or a job (a work item, an incident, or a
# project). ~\ediProd.toml (EdiProdSettings.ps1) lists them as [[command]] tables:
#
#   [[command]]
#   name = "Save the WI context"   # The text in the list.
#   run = "GetWI-Context"          # A command on PATH, or the path of a .ps1, .exe, .cmd, or .bat file.
#   for = "WI"                     # Task, Job (any job), WI, CS, or PRJ.
#   args = ["{JobNumber}"]         # Optional. Without args, a command gets {TaskKey} for a task and {JobNumber} for a job.
#                                  # A {Word} is a placeholder; other braces are text. %NAME% in run and args is the
#                                  # value of an environment variable, for every kind of program. cmd.exe then expands
#                                  # %NAME% in the arguments of a .cmd or .bat file once more, which no quote prevents.
#   mode = "wait"                  # Optional: wait (the default) runs the command in the console of the menu, and tab
#                                  # runs it in a new tab of Windows Terminal, or else in a new window.
#   key = "w"                      # Optional: the key that runs the command from the menu without the list.
#   reload = true                  # Optional, board and mode = "wait" only: read the channel again after the command.
#   taskTypes = ["REV"]            # Optional, for = "Task" only: the task types that show the command.
#
# A command for a job shows on the job and on each task of the job. A placeholder in args gets only a value that the
# script checks (a job number, a key, or an ediProd link): a .cmd file gives its command line to cmd.exe, which can read
# other text, such as a task title, as commands.

$jobCommandTargets = @('Task', 'Job', 'WI', 'CS', 'PRJ')
# The placeholders, and the target that gives each one a value. A task gives the values of its job too.
$jobCommandPlaceholders = [ordered]@{ JobNumber = 'Job'; JobKey = 'Job'; JobUrl = 'Job'; TaskKey = 'Task'; TaskUrl = 'Task' }
$jobCommandSettingKeys = @('name', 'run', 'for', 'args', 'mode', 'key', 'reload', 'taskTypes')
# The keys of the menus of board and GetWIs. One settings file serves both menus, so a command can use none of them.
$jobCommandReservedKeys = @('a', 'b', 'c', 'j', 'q', 'r', 'x')

function Get-JobCommandText {
	param([System.Collections.IDictionary]$Values, [string]$Key, [switch]$Required)
	$entry = $Values[$Key]
	if (-not $entry) {
		if ($Required) { throw "the key ""$Key"" is missing." }
		return $null
	}
	if ($entry.Kind -ne 'String') { throw """$Key"" must be text in quotes, for example: $Key = ""text""." }
	if (-not $entry.Value.Trim()) { throw """$Key"" cannot be empty." }
	$entry.Value.Trim()
}

function Get-JobCommandList {
	param([System.Collections.IDictionary]$Values, [string]$Key, [string]$Example)
	$entry = $Values[$Key]
	if (-not $entry) { return $null }
	if ($entry.Kind -ne 'Array' -or @($entry.Value | Where-Object Kind -NE 'String').Count) { throw """$Key"" must be a list of texts, such as $Key = $Example." }
	# The array keeps its type also when it is empty or has one item.
	, [string[]]@($entry.Value | ForEach-Object Value)
}

# Checks one [[command]] table. Returns the command, or throws the first problem.
function ConvertTo-JobCommand {
	param([System.Collections.IDictionary]$Values, [string[]]$Duplicates, [hashtable]$UsedKeys)
	if ($Duplicates) { throw "the key ""$(Format-TomlKey $Duplicates[0])"" is in this command twice." }
	foreach ($settingKey in $Values.Keys) {
		if ($settingKey -cnotin $jobCommandSettingKeys) { throw "the key ""$(Format-TomlKey $settingKey)"" is unknown. The keys are $($jobCommandSettingKeys -join ', ')." }
	}
	$name = Get-JobCommandText $Values 'name' -Required
	if ($name -match '[\x00-\x1f\x7f]') { throw """name"" cannot hold a tab or another control character." }
	$run = Get-JobCommandText $Values 'run' -Required
	# A path in "..." turns \t, \n, and \r into control characters.
	if ($run -match '[\x00-\x1f\x7f]') { throw """run"" holds a control character. $tomlPathHint" }
	$forText = Get-JobCommandText $Values 'for' -Required
	$for = $jobCommandTargets | Where-Object { $_ -eq $forText } | Select-Object -First 1
	if (-not $for) { throw """for"" must be Task, Job, WI, CS, or PRJ." }

	$arguments = Get-JobCommandList $Values 'args' '["{JobNumber}", "-NoLogin"]'
	if ($null -eq $arguments) { $arguments = [string[]]@(if ($for -eq 'Task') { '{TaskKey}' } else { '{JobNumber}' }) }
	foreach ($argument in $arguments) {
		if ($argument -match '[\x00-\x1f\x7f]') { throw """args"" holds a control character. $tomlPathHint" }
	}
	# Each {Word} is a placeholder, and other braces are text. The name of a placeholder changes to the case of the list,
	# which Get-JobCommandArguments expects.
	$placeholders = [System.Collections.Generic.List[string]]::new()
	foreach ($argument in $arguments) {
		foreach ($match in [regex]::Matches($argument, '\{([A-Za-z]+)\}')) {
			$known = $jobCommandPlaceholders.Keys | Where-Object { $_ -eq $match.Groups[1].Value } | Select-Object -First 1
			if (-not $known) { throw "$($match.Value) in ""args"" is not a placeholder. The placeholders are {$($jobCommandPlaceholders.Keys -join '}, {')}." }
			if ($jobCommandPlaceholders[$known] -eq 'Task' -and $for -ne 'Task') { throw "{$known} needs for = ""Task""." }
			if ($known -notin $placeholders) { $placeholders.Add($known) }
		}
	}
	$arguments = [string[]]@(foreach ($argument in $arguments) {
		$argument -replace '\{([A-Za-z]+)\}', {
			$written = $_.Groups[1].Value
			"{$($jobCommandPlaceholders.Keys | Where-Object { $_ -eq $written } | Select-Object -First 1)}"
		}
	})

	$modeText = Get-JobCommandText $Values 'mode'
	$mode = if (-not $modeText) { 'wait' } else { 'wait', 'tab' | Where-Object { $_ -eq $modeText } | Select-Object -First 1 }
	if (-not $mode) { throw """mode"" must be wait or tab." }

	$key = Get-JobCommandText $Values 'key'
	if ($key) {
		if ($key -cnotmatch '^[a-z0-9]\z') { throw """key"" must be one lowercase letter or digit." }
		if ($key -in $jobCommandReservedKeys) { throw "the key ""$key"" belongs to the menu. The menu uses $($jobCommandReservedKeys -join ', ')." }
		if ($UsedKeys.ContainsKey($key)) { throw "the key ""$key"" belongs to the command ""$($UsedKeys[$key])"" already." }
	}

	$reload = $false
	if ($Values['reload']) {
		if ($Values['reload'].Kind -ne 'Boolean') { throw """reload"" must be true or false." }
		$reload = $Values['reload'].Value
		if ($reload -and $mode -ne 'wait') { throw "reload = true needs mode = ""wait""." }
	}

	$taskTypes = Get-JobCommandList $Values 'taskTypes' '["REV", "DEV"]'
	if ($null -ne $taskTypes) {
		if ($for -ne 'Task') { throw """taskTypes"" needs for = ""Task""." }
		$taskTypes = [string[]]@($taskTypes | ForEach-Object Trim | Where-Object { $_ })
		if (-not $taskTypes.Count) { throw """taskTypes"" must list one task type or more." }
		# The types go into a notice in the menu header.
		if (@($taskTypes | Where-Object { $_ -match '[\x00-\x1f\x7f]' }).Count) { throw """taskTypes"" holds a control character." }
	} else {
		$taskTypes = [string[]]@()
	}

	if ($key) { $UsedKeys[$key] = $name }
	[pscustomobject]@{
		Name = $name
		Run = $run
		For = $for
		Args = $arguments
		Placeholders = [string[]]$placeholders.ToArray()
		Mode = $mode
		Key = $key
		Reload = $reload
		TaskTypes = $taskTypes
	}
}

# Reads the commands of a settings file. Returns { Commands; Errors }: a command with a problem is left out, and an
# error tells the line of its [[command]] header and the problem.
function Read-JobCommands {
	param([string]$Path)
	$commands = [System.Collections.Generic.List[object]]::new()
	$errors = [System.Collections.Generic.List[object]]::new()
	# An error goes into an fzf header: a control character would break it, and U+0000 would end the command line of fzf.
	$addError = { param($line, $text) $errors.Add([pscustomobject]@{ Line = $line; Text = ($text -replace '[\x00-\x1f\x7f]', '?') }) }
	if (Test-Path -LiteralPath $Path -PathType Leaf) {
		$file = Split-Path -Leaf $Path
		$tables = @()
		try {
			# The header of a menu is short: the messages name the file without its folder.
			$settings = Read-EdiProdSettings $Path $file
			$tables = @($settings.Arrays['command'] | Where-Object { $_ })
			# command = [{ ... }, { ... }] is the same array of tables as [[command]].
			$inline = $settings.TopLevel['command']
			if ($inline -and $inline.Kind -eq 'Array' -and -not @($inline.Value | Where-Object Kind -NE 'Table').Count) {
				$tables += @($inline.Value | ForEach-Object { [pscustomobject]@{ Line = $_.Line; Values = $_.Value; Duplicates = [System.Collections.Generic.List[string]]::new([string[]]$_.Duplicates) } })
			} elseif ($inline) {
				& $addError $inline.Line "$file, line $($inline.Line): ""command"" must be [[command]] tables."
			}
			# The other ways to write the name: one table, a table in a command, another case, or a final s.
			$prefix = "command$([char]0)"
			foreach ($key in @($settings.TopLevel.Keys | Where-Object { $_.StartsWith($prefix, [StringComparison]::Ordinal) })) {
				$line = $settings.TopLevel[$key].Line
				& $addError $line "$file, line $($line): $(Format-TomlKey $key) makes [command] one table. Write [[command]] before each command."
			}
			foreach ($table in $settings.Tables) {
				if ($table.Name -ceq 'command') {
					& $addError $table.Line "$file, line $($table.Line): [command] is one table. Write [[command]] before each command."
				} elseif ($table.Name.StartsWith($prefix, [StringComparison]::Ordinal)) {
					& $addError $table.Line "$file, line $($table.Line): [$(Format-TomlKey $table.Name)] is a table in a command, which the menus do not read."
				} elseif ($table.Name -in 'command', 'commands') {
					& $addError $table.Line "$file, line $($table.Line): [$($table.Name)] is not [[command]]. Write [[command]] in lowercase before each command."
				}
			}
			foreach ($name in @($settings.Arrays.Keys | Where-Object { $_.StartsWith($prefix, [StringComparison]::Ordinal) })) {
				foreach ($table in $settings.Arrays[$name]) {
					& $addError $table.Line "$file, line $($table.Line): [[$(Format-TomlKey $name)]] is a table in a command, which the menus do not read."
				}
			}
			foreach ($name in @($settings.Arrays.Keys | Where-Object { $_ -cne 'command' -and $_ -in 'command', 'commands' })) {
				foreach ($table in $settings.Arrays[$name]) {
					& $addError $table.Line "$file, line $($table.Line): [[$name]] is not [[command]]. Write [[command]] in lowercase."
				}
			}
		} catch {
			& $addError 0 "$($_.Exception.Message) No command was read."
		}
		$usedKeys = @{}
		foreach ($table in $tables) {
			try {
				$commands.Add((ConvertTo-JobCommand $table.Values $table.Duplicates.ToArray() $usedKeys))
			} catch {
				& $addError $table.Line "$file, line $($table.Line): $($_.Exception.Message)"
			}
		}
	}
	# The errors follow the lines of the file.
	[pscustomobject]@{ Commands = $commands.ToArray(); Errors = [string[]]@($errors | Sort-Object Line -Stable | ForEach-Object Text) }
}

# The values that a command can get for a task or a job. Only checked values go in.
function New-JobCommandContext {
	param([string]$JobNumber, [string]$JobKey, [string]$JobUrl, [string]$TaskKey, [string]$TaskUrl, [string]$TaskType)
	# \z: $ would also accept a line break at the end, which cmd.exe reads as the end of the command line.
	$guid = '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\z'
	$link = '^https://[A-Za-z0-9._~/?=:-]+\z'
	$values = @{}
	$kind = $null
	if ($JobNumber -match '^(WI|CS|PRJ)\d+\z') {
		$values.JobNumber = $JobNumber.ToUpperInvariant()
		$kind = $Matches[1].ToUpperInvariant()
	}
	if ($JobKey -match $guid) { $values.JobKey = $JobKey.ToLowerInvariant() }
	if ($JobUrl -cmatch $link) { $values.JobUrl = $JobUrl }
	if ($TaskKey -match $guid) { $values.TaskKey = $TaskKey.ToLowerInvariant() }
	if ($TaskUrl -cmatch $link) { $values.TaskUrl = $TaskUrl }
	[pscustomobject]@{ Values = $values; JobKind = $kind; TaskType = $TaskType }
}

# Tells why a command does not apply to a task or a job, or returns $null when it applies.
function Get-JobCommandMismatch {
	param([object]$Command, [object]$Context)
	$values = $Context.Values
	switch ($Command.For) {
		'Task' {
			if (-not $values['TaskKey']) { return 'it is for a task.' }
			if ($Command.TaskTypes.Count -and $Context.TaskType -notin $Command.TaskTypes) {
				return "it is for the task types $($Command.TaskTypes -join ', '), and this task is $(if ($Context.TaskType) { $Context.TaskType } else { 'of no type' })."
			}
		}
		'Job' {
			if (-not ($values['JobNumber'] -or $values['JobKey'])) { return 'ediProd gave no job number or job key here.' }
		}
		default {
			if ($Context.JobKind -ne $Command.For) {
				return "it is for a $($Command.For), and this job is $(if ($Context.JobKind) { "a $($Context.JobKind)" } else { 'not a WI, CS, or PRJ' })."
			}
		}
	}
	$names = @{ JobNumber = 'job number'; JobKey = 'job key'; JobUrl = 'job link'; TaskKey = 'task key'; TaskUrl = 'task link' }
	foreach ($name in $Command.Placeholders) {
		if (-not $values[$name]) { return "ediProd gave no $($names[$name]) here." }
	}
	$null
}

function Test-JobCommandApplies {
	param([object]$Command, [object]$Context)
	[bool]$Command -and -not (Get-JobCommandMismatch $Command $Context)
}

# The arguments of a command for a task or a job. cmd.exe expands %NAME% in the arguments of a .cmd file, so the same
# happens here for every program. The values of the placeholders hold no %.
function Get-JobCommandArguments {
	param([object]$Command, [object]$Context)
	foreach ($argument in $Command.Args) {
		[Environment]::ExpandEnvironmentVariables(($argument -replace '\{(JobNumber|JobKey|JobUrl|TaskKey|TaskUrl)\}', { $Context.Values[$_.Groups[1].Value] }))
	}
}

# Finds the program of a command, and builds the start of its process: { FileName; ArgumentList } for a .ps1 file (in a
# new pwsh) or an .exe file, { FileName; CommandLine } for a .cmd or .bat file (in cmd.exe), or { Problem }.
function Get-JobCommandStart {
	param([string]$Run, [string[]]$Arguments)
	$value = [Environment]::ExpandEnvironmentVariables($Run)
	if ($value -match '^~[\\/]') { $value = Join-Path $HOME $value.Substring(2) }
	try {
		if ($value -match '[\\/]') {
			# A path to a drive that does not exist throws.
			$path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($value)
			if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return [pscustomobject]@{ Problem = "There is no file $path." } }
		} else {
			# Get-Command reads * ? [ ] as wildcards, and throws for a bad pattern.
			if ($value -match '[*?\[\]]') { return [pscustomobject]@{ Problem = "The name of a command cannot hold * ? [ or ]: $value." } }
			# Get-Command follows PATH, as a name typed in pwsh does: in one folder, a .ps1 comes before its .cmd shim, and
			# then runs without cmd.exe.
			$command = Get-Command $value -CommandType ExternalScript, Application -ErrorAction SilentlyContinue | Select-Object -First 1
			if (-not $command) { return [pscustomobject]@{ Problem = "There is no command $value on PATH." } }
			$path = $command.Source
		}
	} catch {
		return [pscustomobject]@{ Problem = $_.Exception.Message }
	}
	switch ([IO.Path]::GetExtension($path).ToLowerInvariant()) {
		'.ps1' {
			$list = [string[]]@(@('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $path) + @($Arguments))
			return [pscustomobject]@{ FileName = (Get-Process -Id $PID).Path; ArgumentList = $list; CommandLine = $null; Problem = $null }
		}
		{ $_ -in '.exe', '.com' } {
			return [pscustomobject]@{ FileName = $path; ArgumentList = [string[]]@($Arguments); CommandLine = $null; Problem = $null }
		}
		{ $_ -in '.cmd', '.bat' } {
			# cmd.exe splits an argument at a space, comma, semicolon, or equal sign, and runs the text after & or |, also in
			# a link. Quotes keep each argument whole, and /s keeps the quotes of the command line.
			$quoted = @("""$path""") + @(foreach ($argument in $Arguments) {
				if ($argument -eq '' -or $argument -match '[\s"&|<>^(),;=]') { '"' + $argument.Replace('"', '""') + '"' } else { $argument }
			})
			$cmd = $env:ComSpec ?? (Join-Path ([Environment]::SystemDirectory) 'cmd.exe')
			return [pscustomobject]@{ FileName = $cmd; ArgumentList = $null; CommandLine = "/d /s /c ""$($quoted -join ' ')"""; Problem = $null }
		}
	}
	[pscustomobject]@{ Problem = "$path is not a .ps1, .exe, .cmd, or .bat file." }
}

# While a command runs in the console of the menu, Ctrl+C must stop only the command. The command starts before this
# process ignores Ctrl+C, so it does not get the setting. Where Add-Type cannot compile the type, such as in constrained
# language mode, Ctrl+C stops the menu too.
function Set-ConsoleCtrlCIgnored {
	param([bool]$Ignore)
	if (-not ('JobCommands.ConsoleControl' -as [type])) {
		try {
			Add-Type -Namespace JobCommands -Name ConsoleControl -MemberDefinition @"
[System.Runtime.InteropServices.DllImport("kernel32.dll")]
public static extern bool SetConsoleCtrlHandler(System.IntPtr handler, bool add);
"@
		} catch {
			return
		}
	}
	[void]('JobCommands.ConsoleControl' -as [type])::SetConsoleCtrlHandler([IntPtr]::Zero, $Ignore)
}

# Runs a command for a task or a job. Returns { Started; Notice }: whether the command started, and a notice for the
# menu, or $null.
function Invoke-JobCommand {
	param([object]$Command, [object]$Context)
	$arguments = [string[]]@(Get-JobCommandArguments $Command $Context)
	$start = Get-JobCommandStart $Command.Run $arguments
	if ($start.Problem) { return [pscustomobject]@{ Started = $false; Notice = "'$($Command.Name)' did not start. $($start.Problem)" } }
	$directory = (Get-Location -PSProvider FileSystem).ProviderPath
	$display = "$($Command.Name): $($Command.Run) $($arguments -join ' ')"
	if ($Command.Mode -eq 'tab') {
		# The tab runs a script that starts the process as the console of the menu would.
		$pwsh = (Get-Process -Id $PID).Path
		$setArguments = if ($null -ne $start.CommandLine) {
			"`$info.Arguments = $(ConvertTo-PsQuoted $start.CommandLine)"
		} else {
			"foreach (`$argument in @($((@($start.ArgumentList) | ForEach-Object { ConvertTo-PsQuoted $_ }) -join ', '))) { `$info.ArgumentList.Add(`$argument) }"
		}
		$lines = @(
			'Remove-Item -LiteralPath $PSCommandPath -ErrorAction SilentlyContinue'
			"Write-Host $(ConvertTo-PsQuoted $display) -ForegroundColor DarkGray"
			"`$info = [System.Diagnostics.ProcessStartInfo]::new($(ConvertTo-PsQuoted $start.FileName))"
			$setArguments
			'$info.UseShellExecute = $false'
			'$process = [System.Diagnostics.Process]::Start($info)'
			'$process.WaitForExit()'
			"if (`$process.ExitCode) { Write-Host ($(ConvertTo-PsQuoted "'$($Command.Name)' ended with exit code ") + `$process.ExitCode + '.') -ForegroundColor Red }"
		)
		$script = Join-Path ([IO.Path]::GetTempPath()) "job-command-$([guid]::NewGuid().ToString('N')).ps1"
		$title = "$($Command.Name) $($Context.Values['JobNumber'])".Trim()
		try {
			[IO.File]::WriteAllText($script, ($lines -join "`n") + "`n", [Text.UTF8Encoding]::new($false))
			if ($env:WT_SESSION -and (Get-Command wt -CommandType Application -ErrorAction SilentlyContinue)) {
				$null = wt --window 0 new-tab --title (ConvertTo-WtArg $title) --startingDirectory (ConvertTo-WtArg $directory) $pwsh -NoLogo -NoExit -File $script
				if ($LASTEXITCODE) {
					Remove-Item -LiteralPath $script -ErrorAction SilentlyContinue
					return [pscustomobject]@{ Started = $false; Notice = "'$($Command.Name)' did not start: wt ended with exit code $LASTEXITCODE." }
				}
				return [pscustomobject]@{ Started = $true; Notice = "Started '$($Command.Name)' in a new tab." }
			}
			# -WorkingDirectory reads [ and ] as wildcards.
			Start-Process -FilePath $pwsh -ArgumentList '-NoLogo', '-NoExit', '-File', "`"$script`"" -WorkingDirectory ([WildcardPattern]::Escape($directory))
			return [pscustomobject]@{ Started = $true; Notice = "Started '$($Command.Name)' in a new window." }
		} catch {
			Remove-Item -LiteralPath $script -ErrorAction SilentlyContinue
			return [pscustomobject]@{ Started = $false; Notice = "'$($Command.Name)' did not start: $($_.Exception.Message)" }
		}
	}
	# The first use compiles the console type; then the command can start at once.
	Set-ConsoleCtrlCIgnored $false
	Write-Host $display -ForegroundColor DarkGray
	$info = [System.Diagnostics.ProcessStartInfo]::new($start.FileName)
	if ($null -ne $start.CommandLine) {
		$info.Arguments = $start.CommandLine
	} else {
		foreach ($argument in $start.ArgumentList) { $info.ArgumentList.Add($argument) }
	}
	$info.UseShellExecute = $false
	$info.WorkingDirectory = $directory
	try {
		$process = [System.Diagnostics.Process]::Start($info)
	} catch {
		return [pscustomobject]@{ Started = $false; Notice = "'$($Command.Name)' did not start: $($_.Exception.Message)" }
	}
	$notice = $null
	try {
		Set-ConsoleCtrlCIgnored $true
		$process.WaitForExit()
		if ($process.ExitCode) {
			$notice = "'$($Command.Name)' ended with exit code $($process.ExitCode)."
			Write-Host $notice -ForegroundColor Red
		}
		# Another Ctrl+C for the command can come while the menu waits here.
		Wait-JobCommandKey
	} finally {
		Set-ConsoleCtrlCIgnored $false
		$process.Dispose()
	}
	[pscustomobject]@{ Started = $true; Notice = $notice }
}

# Waits for a key after a command in the console of the menu. Ctrl+C is a key here too.
function Wait-JobCommandKey {
	Write-Host 'Press any key to continue...' -ForegroundColor Yellow
	# Drop the key events that came while the command ran, such as the Ctrl of the Ctrl+C that stopped it.
	$Host.UI.RawUI.FlushInputBuffer()
	# A modifier alone (Shift, Ctrl, Alt, the Windows keys, a lock key) is no key press: the Ctrl of a second Ctrl+C
	# would end the wait before its C, which would then stop the menu.
	do {
		$key = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown,AllowCtrlC')
	} while ($key.VirtualKeyCode -in 16, 17, 18, 20, 91, 92, 93, 144, 145)
}

# Shows the commands for a task or a job in fzf. Returns the selected command, or $null for Esc. & $Fzf $lines $arguments
# runs fzf and returns { Output; Code }. With no commands, the list shows only its header, such as the errors of the
# settings file at the full width of the window.
function Select-JobCommand {
	param([object[]]$Commands, [object]$Context, [string]$Header, [string[]]$Style, [scriptblock]$Fzf, [bool]$Color = $true)
	$gray = if ($Color) { "$([char]27)[90m" } else { '' }
	$reset = if ($Color) { "$([char]27)[0m" } else { '' }
	$Commands = @($Commands | Where-Object { $_ })
	$width = [Math]::Min(48, [int]($Commands | ForEach-Object { $_.Name.Length } | Measure-Object -Maximum).Maximum)
	$lines = for ($index = 0; $index -lt $Commands.Count; $index++) {
		$command = $Commands[$index]
		$target = if ($command.For -eq 'Task') { 'task' } else { $Context.Values['JobNumber'] ?? 'job' }
		"$($command.Name.PadRight($width))  $gray$target$(if ($command.Key) { "  key $($command.Key)" })$(if ($command.Mode -eq 'tab') { '  new tab' })$reset`t$index"
	}
	# The list takes the whole window: with --height, fzf lets Ctrl+C reach the menu process, which then ends.
	$result = & $Fzf @($lines) @($Style + @('--no-input', '--disabled', '--sync', '--ansi', "--delimiter=`t", '--with-nth=1',
		"--header=$Header", '--header-first'))
	if ($result.Code -eq 2) { throw 'fzf cannot show the commands.' }
	$line = $result.Output | Select-Object -First 1
	if (-not $line) { return $null }
	$Commands[[int]($line -split "`t")[-1]]
}

# The header lines for the errors of the settings file: the first ones, and the number of the others.
function Format-JobCommandErrors {
	param([string[]]$Errors, [int]$Count = 3)
	$lines = @($Errors | Select-Object -First $Count)
	$more = $Errors.Count - $Count
	if ($more -gt 0) { $lines += "$more more $(if ($more -eq 1) { 'error' } else { 'errors' }) in the commands." }
	$lines
}
