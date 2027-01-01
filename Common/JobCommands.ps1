# The commands that the user adds to the menus of board and GetWIs, for a task or a job (a work item, an incident, or a
# project). ~\ediProd.toml (EdiProdSettings.ps1) lists them as [[command]] tables:
#
#   [[command]]
#   name = "Save the job context"  # The text in the list.
#   run = "GetContext"             # A command on PATH, or the path of a .ps1, .exe, .cmd, or .bat file.
#   for = "Job"                    # Task, Job (any job), WI, CS, or PRJ.
#   key = "s"                      # Optional: one lowercase letter or digit, which runs the command from the menu,
#                                  # or a list of them, such as ["s", "ы"] for the same key in two keyboard layouts.
#                                  # The keys of the menus ($jobMenuKeyPairs) cannot be the keys of a command.
#                                  # Below the list, the menu shows the keys of the commands for the selected line.
#                                  # Without a key, only the list of x has the command.
#   args = ["{JobNumber}"]       # Optional. Without args, a command gets {TaskKey} for a task and {JobNumber} for a job.
#                                  # A {Word} is a placeholder; other braces are text. %NAME% in run and args is the
#                                  # value of an environment variable, for every kind of program. cmd.exe then expands
#                                  # %NAME% in the arguments of a .cmd or .bat file once more, which no quote prevents.
#   mode = "wait"                  # Optional: wait (the default) runs the command in the console of the menu, and tab
#                                  # runs it in a new tab of Windows Terminal or Rex, or else in a new window. rboard
#                                  # opens tabs only in Windows Terminal. With wait, the menu comes back when the
#                                  # command ends; after an exit code other than 0, it waits for a key, so that the
#                                  # output can be read. The title of a tab is the job and the name, such as
#                                  # "WI01234567 — Aspect review".
#   tabColor = "aspectReview"      # Optional, mode = "tab" only: the color of the tab, as #RRGGBB, or a key of
#                                  # [tabColors] (Read-TabColorSettings).
#   reload = true                 # Optional, board and mode = "wait" only: read the channel again after the command.
#   taskTypes = ["REV"]            # Optional, for = "Task" only: the task types that show the command.
#   capabilities = ["SQL"]         # Optional, for = "Task" only: the capability codes that show the command.
#   titles = ["Aspect Review*"]    # Optional, for = "Task" only: the task titles that show the command. * is any text,
#                                  # ? is one character, and a space is one or more spaces. Letter case is not
#                                  # important.
#
# A command with more than one filter (taskTypes, capabilities, titles) shows only on a task that each filter accepts.
# A filter accepts a task when one of its values agrees with the task.
# A command for a job shows on the job and on each task of the job. A placeholder in args gets only a value that the
# script checks (a job number, a key, or an ediProd link): a .cmd file gives its command line to cmd.exe, which can read
# other text, such as a task title, as commands.

$jobCommandTargets = @('Task', 'Job', 'WI', 'CS', 'PRJ')
# The placeholders, and the target that gives each one a value. A task gives the values of its job too.
$jobCommandPlaceholders = [ordered]@{ JobNumber = 'Job'; JobKey = 'Job'; JobUrl = 'Job'; TaskKey = 'Task'; TaskUrl = 'Task' }
$jobCommandSettingKeys = @('name', 'run', 'for', 'args', 'mode', 'tabColor', 'key', 'reload', 'taskTypes', 'capabilities', 'titles')
# The letter keys of the menus of board and GetWIs, each with the key at the same place in the Russian layout, which does
# the same: the menus work without a switch of the layout. One settings file serves both menus, so a command can use
# none of these keys.
$jobMenuKeyPairs = [ordered]@{ b = 'и'; c = 'с'; j = 'о'; q = 'й'; r = 'к'; v = 'м'; x = 'ч' }
$jobCommandReservedKeys = @($jobMenuKeyPairs.Keys) + @($jobMenuKeyPairs.Values)

# The keys of a menu for --expect of fzf: Keys, and the Russian pair of each letter key of the menus.
function Add-JobMenuKeyPairs {
	param([string[]]$Keys)
	@($Keys) + @($Keys | Where-Object { $jobMenuKeyPairs.Contains($_) } | ForEach-Object { $jobMenuKeyPairs[$_] })
}

# The menu key of a key that fzf returned: a Russian pair becomes its letter key of the menus, and other keys stay.
function Resolve-JobMenuKey {
	param([string]$Key)
	foreach ($pair in $jobMenuKeyPairs.GetEnumerator()) {
		if ($pair.Value -ceq $Key) { return $pair.Key }
	}
	$Key
}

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

# A filter of a command for a task: its values without blanks, or an empty list when the key is missing. What names
# one value in a message.
function Get-JobCommandFilter {
	param([System.Collections.IDictionary]$Values, [string]$Key, [string]$Example, [string]$For, [string]$What)
	$list = Get-JobCommandList $Values $Key $Example
	if ($null -eq $list) { return , [string[]]@() }
	if ($For -ne 'Task') { throw """$Key"" needs for = ""Task""." }
	$list = [string[]]@($list | ForEach-Object Trim | Where-Object { $_ })
	if (-not $list.Count) { throw """$Key"" must list one $What or more." }
	# The values go into a notice in the menu header.
	if (@($list | Where-Object { $_ -match '[\x00-\x1f\x7f]' }).Count) { throw """$Key"" holds a control character." }
	, $list
}

# The expression of a title pattern: * is any text, ? is one character, a space is one or more white space characters,
# and the other characters are literal. Letter case is not important.
function ConvertTo-JobCommandTitlePattern {
	param([string]$Title)
	$parts = @($Title -split '\s+' | ForEach-Object { [regex]::Escape($_).Replace('\*', '.*').Replace('\?', '.') })
	[regex]::new("^$($parts -join '\s+')\z", 'IgnoreCase, CultureInvariant')
}

# The keys of a command: key = "s", or a list such as key = ["s", "ы"]. Returns an empty list when the key is missing,
# or throws the first problem.
function Get-JobCommandKeys {
	param([System.Collections.IDictionary]$Values, [hashtable]$UsedKeys)
	$entry = $Values['key']
	if (-not $entry) { return , [string[]]@() }
	$hint = 'such as key = "s" or key = ["s", "ы"]'
	$keys = if ($entry.Kind -eq 'String') {
		@($entry.Value)
	} elseif ($entry.Kind -eq 'Array' -and @($entry.Value).Count -and -not @($entry.Value | Where-Object Kind -NE 'String').Count) {
		@($entry.Value | ForEach-Object Value)
	} else {
		throw """key"" must be a key in quotes or a list of keys, $hint."
	}
	$result = [System.Collections.Generic.List[string]]::new()
	foreach ($key in @($keys | ForEach-Object Trim)) {
		# fzf reads a key name of one character as that character. A letter in another alphabet is the same key in another
		# keyboard layout.
		if ($key -cnotmatch '^(\p{Ll}|[0-9])\z') { throw """key"" must be one lowercase letter or digit, or a list of them, $hint." }
		if ($key -cin $jobCommandReservedKeys) {
			throw "the key ""$key"" belongs to the menu. The menu uses $($jobMenuKeyPairs.Keys -join ', '), and in the Russian layout $($jobMenuKeyPairs.Values -join ', ')."
		}
		if ($result.Contains($key)) { throw "the key ""$key"" is in the list twice." }
		if ($UsedKeys.ContainsKey($key)) { throw "the key ""$key"" belongs to the command ""$($UsedKeys[$key])"" already." }
		$result.Add($key)
	}
	, [string[]]$result.ToArray()
}

# The color of the tab of a command: #RRGGBB, or a key of [tabColors], such as aspectReview, which keeps one color for
# the tab of the command and for the tab of its program. TabColors is the result of Read-TabColorSettings, or $null for
# the default colors. Returns $null without the key.
function Get-JobCommandTabColor {
	param([System.Collections.IDictionary]$Values, [string]$Mode, [object]$TabColors)
	$text = Get-JobCommandText $Values 'tabColor'
	if (-not $text) { return $null }
	if ($Mode -ne 'tab') { throw 'tabColor needs mode = "tab".' }
	if ($text -match '^#[0-9A-Fa-f]{6}\z') { return $text.ToUpperInvariant() }
	$key = $tabColorDefaults.Keys | Where-Object { $_ -eq $text } | Select-Object -First 1
	if (-not $key) { throw """tabColor"" must be a color as #RRGGBB, such as ""#00FF00"", or a key of [tabColors]: $($tabColorDefaults.Keys -join ', ')." }
	if ($TabColors) { $TabColors.$key } else { $tabColorDefaults[$key] }
}

# Checks one [[command]] table. Returns the command, or throws the first problem.
function ConvertTo-JobCommand {
	param([System.Collections.IDictionary]$Values, [string[]]$Duplicates, [hashtable]$UsedKeys, [object]$TabColors)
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
	$tabColor = Get-JobCommandTabColor $Values $mode $TabColors

	$keys = Get-JobCommandKeys $Values $UsedKeys

	$reload = $false
	if ($Values['reload']) {
		if ($Values['reload'].Kind -ne 'Boolean') { throw """reload"" must be true or false." }
		$reload = $Values['reload'].Value
		if ($reload -and $mode -ne 'wait') { throw "reload = true needs mode = ""wait""." }
	}

	$taskTypes = Get-JobCommandFilter $Values 'taskTypes' '["REV", "DEV"]' $for 'task type'
	$capabilities = Get-JobCommandFilter $Values 'capabilities' '["SQL", "CUR"]' $for 'capability code'
	$titles = Get-JobCommandFilter $Values 'titles' '["Aspect Review*"]' $for 'title'

	foreach ($key in $keys) { $UsedKeys[$key] = $name }
	[pscustomobject]@{
		Name = $name
		Run = $run
		For = $for
		Args = $arguments
		Placeholders = [string[]]$placeholders.ToArray()
		Mode = $mode
		TabColor = $tabColor
		Keys = $keys
		Reload = $reload
		TaskTypes = $taskTypes
		Capabilities = $capabilities
		Titles = $titles
		TitlePatterns = [regex[]]@($titles | ForEach-Object { ConvertTo-JobCommandTitlePattern $_ })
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
		# A key of [tabColors] in tabColor needs the table. A problem of the table gives the default colors: board tells the
		# problem itself.
		$tabColors = $null
		if (@($tables | Where-Object { $_.Values['tabColor'] }).Count) { $tabColors = try { Read-TabColorSettings $Path } catch { $null } }
		$usedKeys = @{}
		foreach ($table in $tables) {
			try {
				$commands.Add((ConvertTo-JobCommand $table.Values $table.Duplicates.ToArray() $usedKeys $tabColors))
			} catch {
				& $addError $table.Line "$file, line $($table.Line): $($_.Exception.Message)"
			}
		}
	}
	# The errors follow the lines of the file.
	[pscustomobject]@{ Commands = $commands.ToArray(); Errors = [string[]]@($errors | Sort-Object Line -Stable | ForEach-Object Text) }
}

# The values that a command can get for a task or a job. Only checked values go in. TaskType, Capability, and TaskTitle
# are only for the filters of the commands.
function New-JobCommandContext {
	param([string]$JobNumber, [string]$JobKey, [string]$JobUrl, [string]$TaskKey, [string]$TaskUrl, [string]$TaskType, [string]$Capability, [string]$TaskTitle)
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
	# The reasons of a mismatch show these values in the menu header.
	$clean = { param($text) $text = ($text -replace '[\x00-\x1f\x7f]', ' ').Trim(); if ($text) { $text } else { $null } }
	[pscustomobject]@{ Values = $values; JobKind = $kind; TaskType = (& $clean $TaskType); Capability = (& $clean $Capability); TaskTitle = (& $clean $TaskTitle) }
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
			if ($Command.Capabilities.Count -and $Context.Capability -notin $Command.Capabilities) {
				return "it is for the capabilities $($Command.Capabilities -join ', '), and this task has $(if ($Context.Capability) { "the capability $($Context.Capability)" } else { 'no capability' })."
			}
			if ($Command.TitlePatterns.Count -and -not @($Command.TitlePatterns | Where-Object { $_.IsMatch([string]$Context.TaskTitle) }).Count) {
				return "it is for the task titles '$($Command.Titles -join "', '")', and this task is $(if ($Context.TaskTitle) { "'$($Context.TaskTitle)'" } else { 'without a title' })."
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
		# The job first, as in the tabs of AspectReview and Impl.
		$title = @($Context.Values['JobNumber'], $Command.Name | Where-Object { $_ }) -join " $([char]0x2014) "
		try {
			[IO.File]::WriteAllText($script, ($lines -join "`n") + "`n", [Text.UTF8Encoding]::new($false))
			$terminal = Get-TerminalProgram
			if ($terminal) {
				$null = Open-TerminalTab -Terminal $terminal -Title $title -TabColor $Command.TabColor -Directory $directory -Command $pwsh, '-NoLogo', '-NoExit', '-File', $script
				if ($LASTEXITCODE) {
					Remove-Item -LiteralPath $script -ErrorAction SilentlyContinue
					return [pscustomobject]@{ Started = $false; Notice = "'$($Command.Name)' did not start: $([IO.Path]::GetFileNameWithoutExtension($terminal)) ended with exit code $LASTEXITCODE." }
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
			# The output of the command tells why it failed, and the menu would cover it. Another Ctrl+C for the command
			# can come while the menu waits here.
			Wait-JobCommandKey
		} else {
			# The menu would read the keys that came while the command ran as its own keys. Without a console input, there
			# are no keys to drop.
			try { $Host.UI.RawUI.FlushInputBuffer() } catch { }
		}
	} finally {
		Set-ConsoleCtrlCIgnored $false
		$process.Dispose()
	}
	[pscustomobject]@{ Started = $true; Notice = $notice }
}

# Waits for a key after a command in the console of the menu failed. Ctrl+C is a key here too.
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
		$keys = if ($command.Keys.Count) { "  key $($command.Keys -join '/')" }
		$where = if ($command.Mode -eq 'tab') { '  new tab' }
		"$($command.Name.PadRight($width))  $gray$target$keys$where$reset`t$index"
	}
	# The list takes the whole window: with --height, fzf lets Ctrl+C reach the menu process, which then ends.
	$result = & $Fzf @($lines) @($Style + @('--no-input', '--disabled', '--sync', '--ansi', "--delimiter=`t", '--with-nth=1',
		"--header=$Header", '--header-first'))
	if ($result.Code -eq 2) { throw 'fzf cannot show the commands.' }
	$line = $result.Output | Select-Object -First 1
	if (-not $line) { return $null }
	$Commands[[int]($line -split "`t")[-1]]
}

# The footer of a menu for one line: the keys and the name of each command with a key that applies to the task or the
# job of the line, such as "a/ф Aspect review", and "x more" when the list of x also has commands without a key. The lines
# have up to Width characters, and the keys stay on the line of their name. The text is empty when no command applies.
function Format-JobCommandKeys {
	param([object[]]$Commands, [object]$Context, [int]$Width, [bool]$Color = $true)
	$bold = if ($Color) { "$([char]27)[1m" } else { '' }
	$reset = if ($Color) { "$([char]27)[22m" } else { '' }
	$applicable = @($Commands | Where-Object { $_ -and (Test-JobCommandApplies $_ $Context) })
	$entries = @($applicable | Where-Object { $_.Keys.Count } | ForEach-Object { [pscustomobject]@{ Key = $_.Keys -join '/'; Name = $_.Name } })
	if (@($applicable | Where-Object { -not $_.Keys.Count }).Count) { $entries += [pscustomobject]@{ Key = 'x'; Name = 'more' } }
	$lines = [System.Collections.Generic.List[string]]::new()
	$line = ''
	$length = 0
	foreach ($command in $entries) {
		$size = $command.Key.Length + 1 + $command.Name.Length
		if ($length -and $length + 2 + $size -gt $Width) {
			$lines.Add($line)
			$line = ''
			$length = 0
		}
		if ($length) {
			$line += '  '
			$length += 2
		}
		$line += "$bold$($command.Key)$reset $($command.Name)"
		$length += $size
	}
	if ($length) { $lines.Add($line) }
	$lines -join "`n"
}

# The lines of a notice for a menu header of Width characters. The lines break at spaces and at the line breaks of the
# text, and a longer word gets lines of its own. A control character, which would break the header, becomes "?".
function Split-MenuNotice {
	param([string]$Text, [int]$Width)
	$Width = [Math]::Max(10, $Width)
	foreach ($paragraph in (($Text -replace '[\x00-\x09\x0b-\x1f\x7f]', '?') -split "`n")) {
		$line = ''
		foreach ($word in @($paragraph -split ' ' | Where-Object { $_ })) {
			while ($word.Length -gt $Width) {
				if ($line) { $line; $line = '' }
				$word.Substring(0, $Width)
				$word = $word.Substring($Width)
			}
			if (-not $word) { continue }
			if (-not $line) { $line = $word } elseif ($line.Length + 1 + $word.Length -le $Width) { $line += " $word" } else { $line; $line = $word }
		}
		if ($line) { $line }
	}
}

# The header lines for the errors of the settings file: the first ones, and the number of the others.
function Format-JobCommandErrors {
	param([string[]]$Errors, [int]$Count = 3)
	$lines = @($Errors | Select-Object -First $Count)
	$more = $Errors.Count - $Count
	if ($more -gt 0) { $lines += "$more more $(if ($more -eq 1) { 'error' } else { 'errors' }) in the commands." }
	$lines
}
