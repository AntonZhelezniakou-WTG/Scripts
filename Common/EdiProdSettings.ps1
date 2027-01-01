# ~\ediProd.toml keeps the ediProd settings of the scripts: the staff code of board, the commands that board and GetWIs
# show for a task or a job (JobCommands.ps1), the [[review]] tables of AspectReview (Read-AspectReviewSettings), and the
# colors of the tabs of board and AspectReview (Read-TabColorSettings). The TOML reader below knows the whole syntax, so
# that the file can hold the settings of other tools. It does not convert numbers and dates: it keeps their text.

# \z: $ would also accept a line break at the end.
$ediProdStaffCodePattern = '^[A-Za-z0-9.]{2,3}\z'
# The help for a Windows path in "...", where each backslash starts an escape, such as \t in C:\tools.
$tomlPathHint = "In ""..."", a backslash starts an escape: write a path in '...', or write each backslash as \\."

# The number of the line at State.At. LineStarts holds the index of the first character of each line.
function Get-TomlLine {
	param([hashtable]$State)
	$index = $State.LineStarts.BinarySearch($State.At)
	# Not found: the complement is the index of the next line start.
	if ($index -lt 0) { $index = (-bnot $index) - 1 }
	$index + 1
}

# Throws "<source>, line <n>: <problem>", for the line at State.At or for Line.
function Stop-Toml {
	param([hashtable]$State, [string]$Problem, [int]$Line = 0)
	if (-not $Line) { $Line = Get-TomlLine $State }
	throw "$($State.Source), line $($Line): $Problem"
}

function Test-TomlText {
	param([hashtable]$State, [string]$Value)
	$State.At + $Value.Length -le $State.Text.Length -and [string]::CompareOrdinal($State.Text, $State.At, $Value, 0, $Value.Length) -eq 0
}

# A character in a message: a line break as "the end of the line", and another control character as its code.
function Format-TomlChar {
	param([char]$Char)
	if ($Char -eq "`n" -or $Char -eq "`r") { return 'the end of the line' }
	if ([char]::IsControl($Char)) { return "control character U+$(([int]$Char).ToString('X4'))" }
	"'$Char'"
}

# Moves State.At to the line break at the end of a comment, or to the end of the text.
function Skip-TomlComment {
	param([hashtable]$State)
	$end = $State.Text.IndexOf("`n", $State.At)
	$State.At = if ($end -lt 0) { $State.Text.Length } else { $end }
}

# Skips spaces and tabs; with -Lines also line breaks and comments.
function Skip-TomlSpace {
	param([hashtable]$State, [switch]$Lines)
	$text = $State.Text
	while ($State.At -lt $text.Length) {
		$char = $text[$State.At]
		if ($char -eq ' ' -or $char -eq "`t") {
			$State.At++
		} elseif ($Lines -and ($char -eq "`r" -or $char -eq "`n")) {
			$State.At++
		} elseif ($Lines -and $char -eq '#') {
			Skip-TomlComment $State
		} else {
			break
		}
	}
}

# After a key and its value, or a table header, only a comment can follow on the line.
function Complete-TomlLine {
	param([hashtable]$State)
	Skip-TomlSpace $State
	$text = $State.Text
	if ($State.At -lt $text.Length -and $text[$State.At] -eq '#') { Skip-TomlComment $State }
	if ($State.At -ge $text.Length) { return }
	if (Test-TomlText $State "`r`n") { $State.At += 2; return }
	if ($text[$State.At] -eq "`n") { $State.At++; return }
	$char = $text[$State.At]
	$found = if ([char]::IsControl($char)) { "control character U+$(([int]$char).ToString('X4'))" } else { "'$char'" }
	Stop-Toml $State "unexpected $found. Put each key and each table header on its own line."
}

# Reads an escape in a string in "..." or """...""", whose closing quotes are Delimiter.
function Read-TomlEscape {
	param([hashtable]$State, [string]$Delimiter = '"')
	# At is on the backslash.
	$text = $State.Text
	$State.At++
	if ($State.At -ge $text.Length) { Stop-Toml $State "the string has no closing $Delimiter." }
	$char = $text[$State.At]
	$State.At++
	switch -CaseSensitive ($char) {
		'b' { return "`b" }
		't' { return "`t" }
		'n' { return "`n" }
		'f' { return "`f" }
		'r' { return "`r" }
		'e' { return [string][char]27 }
		'"' { return '"' }
		'\' { return '\' }
		{ $_ -ceq 'x' -or $_ -ceq 'u' -or $_ -ceq 'U' } {
			$length = switch -CaseSensitive ($char) { 'x' { 2 } 'u' { 4 } default { 8 } }
			$digits = if ($State.At + $length -le $text.Length) { $text.Substring($State.At, $length) } else { '' }
			if ($digits -notmatch '^[0-9A-Fa-f]+\z' -or $digits.Length -ne $length) { Stop-Toml $State "the escape \$char needs $length hexadecimal digits. $tomlPathHint" }
			$State.At += $length
			try {
				return [char]::ConvertFromUtf32([Convert]::ToInt32($digits, 16))
			} catch {
				$State.At -= $length + 2
				Stop-Toml $State "\$char$digits is not a Unicode character. $tomlPathHint"
			}
		}
	}
	$State.At -= 2
	if ([char]::IsControl($char)) { Stop-Toml $State "a backslash before $(Format-TomlChar $char) is not valid. $tomlPathHint" }
	Stop-Toml $State "the escape \$char is not valid. $tomlPathHint"
}

# Reads a string in "..." or '...', or in """...""" or '''...''' over more lines. At is on the first quote.
function Read-TomlString {
	param([hashtable]$State)
	$text = $State.Text
	$quote = $text[$State.At]
	$isBasic = $quote -eq '"'
	$delimiter = [string]$quote * 3
	# The line of the opening quotes, for an error message.
	$start = $State.At
	$value = [System.Text.StringBuilder]::new()
	if (Test-TomlText $State $delimiter) {
		$State.At += 3
		# A line break right after the opening quotes is not part of the string.
		if (Test-TomlText $State "`r`n") { $State.At += 2 } elseif (Test-TomlText $State "`n") { $State.At++ }
		# The text up to the next quote, backslash, or CR goes in as it is.
		$stops = if ($isBasic) { [char[]]@('"', '\', "`r") } else { [char[]]@("'", "`r") }
		while ($true) {
			$next = $text.IndexOfAny($stops, $State.At)
			if ($next -lt 0) {
				$State.At = $start
				$startLine = Get-TomlLine $State
				Stop-Toml $State "the string that starts on line $startLine has no closing $delimiter."
			}
			[void]$value.Append($text, $State.At, $next - $State.At)
			$State.At = $next
			$char = $text[$next]
			if ($char -eq $quote) {
				if (-not (Test-TomlText $State $delimiter)) {
					[void]$value.Append($char)
					$State.At++
					continue
				}
				# Up to two more quotes before the closing ones belong to the string.
				$count = 3
				while ($count -lt 5 -and $State.At + $count -lt $text.Length -and $text[$State.At + $count] -eq $quote) { $count++ }
				[void]$value.Append([string]$quote * ($count - 3))
				$State.At += $count
				return $value.ToString()
			}
			if ($char -eq '\') {
				# A backslash at the end of a line removes the line break and the white space after it.
				$after = $State.At + 1
				while ($after -lt $text.Length -and ($text[$after] -eq ' ' -or $text[$after] -eq "`t")) { $after++ }
				if ($after -lt $text.Length -and ($text[$after] -eq "`n" -or $text[$after] -eq "`r")) {
					$State.At = $after
					# TOML white space is only a space or a tab; \s would also take other Unicode spaces.
					while ($State.At -lt $text.Length -and " `t`r`n".IndexOf($text[$State.At]) -ge 0) { $State.At++ }
					continue
				}
				[void]$value.Append((Read-TomlEscape $State $delimiter))
				continue
			}
			# A line break in the string is LF, also in a file with CRLF.
			if (Test-TomlText $State "`r`n") {
				[void]$value.Append("`n")
				$State.At += 2
			} else {
				[void]$value.Append($char)
				$State.At++
			}
		}
	}
	$State.At++
	$stops = if ($isBasic) { [char[]]@('"', '\', "`r", "`n") } else { [char[]]@("'", "`r", "`n") }
	while ($true) {
		$next = $text.IndexOfAny($stops, $State.At)
		if ($next -lt 0 -or $text[$next] -eq "`r" -or $text[$next] -eq "`n") {
			$State.At = if ($next -lt 0) { $text.Length } else { $next }
			$problem = 'the string has no closing quote.'
			# In "C:\tools\", the escape \" takes the closing quote.
			if ($isBasic -and $text.Substring($start + 1, $State.At - $start - 1).Contains('\"')) { $problem += " \"" is a quote in the string. $tomlPathHint" }
			Stop-Toml $State $problem
		}
		[void]$value.Append($text, $State.At, $next - $State.At)
		$State.At = $next
		if ($text[$next] -eq $quote) {
			$State.At++
			return $value.ToString()
		}
		[void]$value.Append((Read-TomlEscape $State))
	}
}

# A key in the messages: the parts of a dotted key with dots.
function Format-TomlKey {
	param([string]$Key)
	# A quoted key can hold other control characters, which would break a line of a menu header.
	$Key.Replace([string][char]0, '.') -replace '[\x00-\x1f\x7f]', '?'
}

# Reads a key: bare (letters, digits, _ and -), quoted, or dotted. Returns its parts joined with the character U+0000,
# which keeps the dotted key a.b and the quoted key "a.b" apart. Format-TomlKey writes it for a message.
function Read-TomlKey {
	param([hashtable]$State)
	$text = $State.Text
	$parts = [System.Collections.Generic.List[string]]::new()
	while ($true) {
		Skip-TomlSpace $State
		if ($State.At -lt $text.Length -and ($text[$State.At] -eq '"' -or $text[$State.At] -eq "'")) {
			if (Test-TomlText $State ([string]$text[$State.At] * 3)) { Stop-Toml $State 'a key cannot be a string over more lines.' }
			$parts.Add((Read-TomlString $State))
		} else {
			$start = $State.At
			while ($State.At -lt $text.Length -and $text[$State.At] -match '[A-Za-z0-9_-]') { $State.At++ }
			if ($State.At -eq $start) {
				$found = if ($State.At -lt $text.Length) { Format-TomlChar $text[$State.At] } else { 'the end of the file' }
				Stop-Toml $State "a key is missing before $found."
			}
			$parts.Add($text.Substring($start, $State.At - $start))
		}
		Skip-TomlSpace $State
		if ($State.At -lt $text.Length -and $text[$State.At] -eq '.') {
			$State.At++
			continue
		}
		return $parts -join [char]0
	}
}

# TOML keys are case-sensitive, and [ordered]@{} is not.
function New-TomlTable {
	, [System.Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
}

# Reads a value. Returns { Value; Kind; Line; Duplicates }: Kind is String, Boolean, Array (Value holds the items), Table
# (an inline table; Value holds its keys), or Other (Value holds the text of a number or a date). Duplicates lists the
# keys that an inline table holds twice; the first value stays, and the user of the table can report the others.
function Read-TomlValue {
	param([hashtable]$State)
	$text = $State.Text
	$line = Get-TomlLine $State
	if ($State.At -ge $text.Length) { Stop-Toml $State 'a value is missing.' }
	$char = $text[$State.At]
	if ($char -eq '"' -or $char -eq "'") {
		return [pscustomobject]@{ Value = (Read-TomlString $State); Kind = 'String'; Line = $line; Duplicates = $null }
	}
	if ($char -eq '[') {
		$State.At++
		$items = [System.Collections.Generic.List[object]]::new()
		while ($true) {
			Skip-TomlSpace $State -Lines
			if ($State.At -lt $text.Length -and $text[$State.At] -eq ']') { $State.At++; break }
			$items.Add((Read-TomlValue $State))
			Skip-TomlSpace $State -Lines
			if ($State.At -lt $text.Length -and $text[$State.At] -eq ',') { $State.At++; continue }
			if ($State.At -lt $text.Length -and $text[$State.At] -eq ']') { $State.At++; break }
			Stop-Toml $State "the array that starts on line $line needs a comma or ']' after each value." -Line $line
		}
		return [pscustomobject]@{ Value = $items.ToArray(); Kind = 'Array'; Line = $line; Duplicates = $null }
	}
	if ($char -eq '{') {
		$State.At++
		$table = New-TomlTable
		$duplicates = [System.Collections.Generic.List[string]]::new()
		while ($true) {
			Skip-TomlSpace $State -Lines
			if ($State.At -lt $text.Length -and $text[$State.At] -eq '}') { $State.At++; break }
			$key = Read-TomlKey $State
			if ($State.At -ge $text.Length -or $text[$State.At] -ne '=') { Stop-Toml $State "'=' is missing after the key ""$(Format-TomlKey $key)""." }
			$State.At++
			Skip-TomlSpace $State
			$value = Read-TomlValue $State
			if (-not $table.Contains($key)) { $table[$key] = $value } elseif ($key -cnotin $duplicates) { $duplicates.Add($key) }
			Skip-TomlSpace $State -Lines
			if ($State.At -lt $text.Length -and $text[$State.At] -eq ',') { $State.At++; continue }
			if ($State.At -lt $text.Length -and $text[$State.At] -eq '}') { $State.At++; break }
			Stop-Toml $State "the inline table that starts on line $line needs a comma or '}' after each value." -Line $line
		}
		return [pscustomobject]@{ Value = $table; Kind = 'Table'; Line = $line; Duplicates = $duplicates.ToArray() }
	}
	# true, false, a number, or a date ends at a delimiter. A date can hold a space before its time.
	$start = $State.At
	while ($State.At -lt $text.Length -and ",]}#`r`n".IndexOf($text[$State.At]) -lt 0) { $State.At++ }
	$raw = $text.Substring($start, $State.At - $start).TrimEnd()
	$State.At = $start + $raw.Length
	if (-not $raw) { Stop-Toml $State 'a value is missing.' }
	if ($raw -ceq 'true' -or $raw -ceq 'false') { return [pscustomobject]@{ Value = $raw -ceq 'true'; Kind = 'Boolean'; Line = $line; Duplicates = $null } }
	[pscustomobject]@{ Value = $raw; Kind = 'Other'; Line = $line; Duplicates = $null }
}

# Reads TOML text. Returns:
# - TopLevel: the keys of the top level, as an ordered dictionary of key -> value (see Read-TomlValue);
# - Arrays: the tables of each [[name]] array, as a list of { Line; Values; Duplicates };
# - Tables: the [name] tables as a list of { Name; Line; Values; Duplicates };
# - FirstHeaderLine: the line of the first table header, or 0.
# The parts of a dotted key or name are joined with U+0000 (see Read-TomlKey). A key twice in a table of an array or in
# a [name] table goes into Duplicates, so that the user of the table can report it for that table. A key twice under
# command. at the top level is no error: Read-JobCommands reports these keys. Other text that is not TOML throws
# "<source>, line <n>: <problem>".
function ConvertFrom-EdiProdToml {
	param([string]$Text, [string]$Source)
	$lineStarts = [System.Collections.Generic.List[int]]::new()
	$lineStarts.Add(0)
	foreach ($match in [regex]::Matches($Text, "`n")) { $lineStarts.Add($match.Index + 1) }
	$state = @{ Text = $Text; At = 0; Source = $Source; LineStarts = $lineStarts }
	if ($Text.Length -and $Text[0] -eq [char]0xFEFF) { $state.At = 1 }
	$topLevel = New-TomlTable
	$arrays = New-TomlTable
	$tables = [System.Collections.Generic.List[object]]::new()
	$current = $topLevel
	# The [[name]] or [name] table that takes the keys, or $null at the top level.
	$keyTable = $null
	$firstHeader = 0
	while ($true) {
		Skip-TomlSpace $state -Lines
		if ($state.At -ge $Text.Length) { break }
		$line = Get-TomlLine $state
		if ($Text[$state.At] -eq '[') {
			if (-not $firstHeader) { $firstHeader = $line }
			$isArray = Test-TomlText $state '[['
			$state.At += $(if ($isArray) { 2 } else { 1 })
			$name = Read-TomlKey $state
			$close = if ($isArray) { ']]' } else { ']' }
			if (-not (Test-TomlText $state $close)) { Stop-Toml $state "'$close' is missing after the table name ""$(Format-TomlKey $name)""." }
			$state.At += $close.Length
			$current = New-TomlTable
			$duplicates = [System.Collections.Generic.List[string]]::new()
			if ($isArray) {
				if (-not $arrays.Contains($name)) { $arrays[$name] = [System.Collections.Generic.List[object]]::new() }
				$keyTable = [pscustomobject]@{ Line = $line; Values = $current; Duplicates = $duplicates }
				$arrays[$name].Add($keyTable)
			} else {
				$keyTable = [pscustomobject]@{ Name = $name; Line = $line; Values = $current; Duplicates = $duplicates }
				$tables.Add($keyTable)
			}
		} else {
			$key = Read-TomlKey $state
			if ($state.At -ge $Text.Length -or $Text[$state.At] -ne '=') { Stop-Toml $state "'=' is missing after the key ""$(Format-TomlKey $key)""." }
			$state.At++
			Skip-TomlSpace $state
			$value = Read-TomlValue $state
			if (-not $current.Contains($key)) {
				$current[$key] = $value
			} elseif ($keyTable) {
				if ($key -cnotin $keyTable.Duplicates) { $keyTable.Duplicates.Add($key) }
			} elseif (-not $key.StartsWith("command$([char]0)", [StringComparison]::Ordinal)) {
				Stop-Toml $state "the key ""$(Format-TomlKey $key)"" is in this table twice." -Line $value.Line
			}
		}
		Complete-TomlLine $state
	}
	[pscustomobject]@{ TopLevel = $topLevel; Arrays = $arrays; Tables = $tables.ToArray(); FirstHeaderLine = $firstHeader }
}

# Reads a settings file. Returns the result of ConvertFrom-EdiProdToml with the Lines of the file. Source is the name of
# the file in the messages; the default is its full path.
function Read-EdiProdSettings {
	param([string]$Path, [string]$Source)
	# .NET reads a relative path from the directory of the process, not from the location of PowerShell.
	$Path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
	$text = [IO.File]::ReadAllText($Path)
	$settings = ConvertFrom-EdiProdToml $text $(if ($Source) { $Source } else { $Path })
	$settings | Add-Member -NotePropertyName Lines -NotePropertyValue ([string[]]($text -split '\r?\n'))
	$settings
}

# Returns the staff code in the settings file, or $null when the file or the code is missing.
function Read-StaffCodeSetting {
	param([string]$Path)
	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
	$settings = Read-EdiProdSettings $Path
	$entry = $settings.TopLevel['staff']
	if (-not $entry) { return $null }
	# An if without else would give no value instead of $null, and -notmatch would return no result for it.
	$code = if ($entry.Kind -eq 'String') { $entry.Value.Trim() } else { '' }
	if ($code -notmatch $ediProdStaffCodePattern) {
		throw "$Path has no valid staff code in the line '$($settings.Lines[$entry.Line - 1].Trim())'. Write it as: staff = ""ABC"""
	}
	$code.ToUpperInvariant()
}

# Writes the staff code into the settings file: a new file gets the setting and an example command. In a file without
# the code, the setting goes before the first table header, because a key after it belongs to that table.
function Save-StaffCodeSetting {
	param([string]$Path, [string]$Code)
	$Path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
	$encoding = [Text.UTF8Encoding]::new($false)
	$setting = "staff = ""$Code"""
	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
		$text = @(
			'# ediProd settings of your scripts.'
			''
			'# Your staff code in ediProd. board shows the boards where this staff code has a channel.'
			$setting
			''
			'# Commands of board and GetWIs for a task or a job: x lists the commands, and their keys run them.'
			'# "board -Help" describes all keys of a command. For example:'
			'# [[command]]'
			'# name = "Save the job context"'
			'# run = "GetContext"'
			'# for = "Job"'
			'# key = "w"'
		) -join "`n"
		[IO.File]::WriteAllText($Path, "$text`n", $encoding)
		return
	}
	$text = [IO.File]::ReadAllText($Path)
	$at = (ConvertFrom-EdiProdToml $text $Path).FirstHeaderLine - 1
	$newLine = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
	$lines = [System.Collections.Generic.List[string]]::new([string[]]($text -split '\r?\n'))
	# ReadAllText keeps the line break at the end of the file as an empty last line.
	if ($lines.Count -and $lines[$lines.Count - 1] -eq '') { $lines.RemoveAt($lines.Count - 1) }
	if ($at -lt 0) {
		$lines.Add($setting)
	} else {
		$lines.InsertRange($at, [string[]]@($setting, ''))
	}
	[IO.File]::WriteAllText($Path, ($lines -join $newLine) + $newLine, $encoding)
}

# The [[review]] tables of AspectReview, one for each repository of a pull request:
#
#   [[review]]
#   repository = "CargoWise.Database"                # The GitHub repository of the pull request.
#   kind = "Transformation"                           # Optional: the kind of review in the tab title.
$aspectReviewSettingKeys = @('repository', 'kind')

# Reads the [[review]] tables of a settings file. Returns a list of { Repository; Kind; Line }, which is empty without
# the file. Throws "<file>, line <n>: <problem>" for the first problem.
function Read-AspectReviewSettings {
	param([string]$Path)
	$reviews = [System.Collections.Generic.List[object]]::new()
	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return , $reviews.ToArray() }
	$settings = Read-EdiProdSettings $Path
	$prefix = "review$([char]0)"
	foreach ($key in @($settings.TopLevel.Keys | Where-Object { $_ -ceq 'review' -or $_.StartsWith($prefix, [StringComparison]::Ordinal) })) {
		throw "$Path, line $($settings.TopLevel[$key].Line): write each review as a [[review]] table."
	}
	foreach ($table in @($settings.Tables | Where-Object { $_.Name -ceq 'review' -or $_.Name.StartsWith($prefix, [StringComparison]::Ordinal) })) {
		throw "$Path, line $($table.Line): [$(Format-TomlKey $table.Name)] is not a review. Write [[review]] before each repository."
	}
	# The other ways to write the name: a table in a review, another case, or a final s.
	foreach ($table in @($settings.Tables | Where-Object { $_.Name -cne 'review' -and $_.Name -in 'review', 'reviews' })) {
		throw "$Path, line $($table.Line): [$($table.Name)] is not a review. Write [[review]] in lowercase before each repository."
	}
	foreach ($name in @($settings.Arrays.Keys | Where-Object { $_.StartsWith($prefix, [StringComparison]::Ordinal) })) {
		throw "$Path, line $(@($settings.Arrays[$name])[0].Line): [[$(Format-TomlKey $name)]] is a table in a review, which AspectReview does not read."
	}
	foreach ($name in @($settings.Arrays.Keys | Where-Object { $_ -cne 'review' -and $_ -in 'review', 'reviews' })) {
		throw "$Path, line $(@($settings.Arrays[$name])[0].Line): [[$name]] is not [[review]]. Write [[review]] in lowercase."
	}
	$lines = @{}
	foreach ($table in @($settings.Arrays['review'] | Where-Object { $_ })) {
		$at = "$Path, line $($table.Line)"
		$values = $table.Values
		foreach ($key in @($values.Keys)) {
			if ($key -cnotin $aspectReviewSettingKeys) { throw "$($at): the key ""$(Format-TomlKey $key)"" is unknown. A [[review]] table has $($aspectReviewSettingKeys -join ', ')." }
		}
		if ($table.Duplicates.Count) { throw "$($at): the key ""$(Format-TomlKey $table.Duplicates[0])"" is in the table twice." }
		# The text of a key, or $null when the key is missing.
		$read = {
			param([string]$Key, [string]$Pattern, [string]$Hint)
			$entry = $values[$Key]
			if (-not $entry) { return $null }
			$value = if ($entry.Kind -eq 'String') { $entry.Value.Trim() } else { '' }
			if ($value -notmatch $Pattern) { throw "$($at): $Hint" }
			$value
		}
		$repository = & $read 'repository' '^[A-Za-z0-9._-]+\z' '"repository" must be the name of a GitHub repository in quotes, such as repository = "CargoWise.Database".'
		if (-not $repository) { throw "$($at): the key ""repository"" is missing. Write the name of a GitHub repository, such as repository = ""CargoWise.Database""." }
		$name = $repository.ToLowerInvariant()
		if ($lines.ContainsKey($name)) { throw "$($at): the table on line $($lines[$name]) is for the repository $repository already." }
		$lines[$name] = $table.Line
		# The kind goes into a tab title and into the name of a session, which a control character would break.
		$kind = & $read 'kind' '^[^\p{Cc}]+\z' '"kind" must be one line of text in quotes, such as kind = "Transformation".'
		$reviews.Add([pscustomobject]@{
			Repository = $repository
			Kind = $kind
			Line = $table.Line
		})
	}
	, $reviews.ToArray()
}

# The [tabColors] table: the colors of the tabs, as #RRGGBB. In Rex, the name of a tab has a square of the color. Each
# key is optional, and these are the defaults:
#
#   [tabColors]
#   board = "#F1FF00"          # The tab of board.
#   aspectReview = "#00FF00"   # The tab of AspectReview for an aspect review.
#   codeReview = "#1E90FF"     # The tab of AspectReview -Code, such as for a code review.
#   impl = "#FF8C00"           # The tab of Impl.
#   investigate = "#9370DB"    # The tab of Investigate.
#   questions = "#20B2AA"      # The tab of AspectReview -Questions, the answers to a Question task.
#   issue = "#C43335"          # The tab of Issue.
# rboard (ediTUI, crates\pave-host\src\settings.rs) has the same keys. For a key that it does not know, it tells the
# problem and uses the default colors.
$tabColorDefaults = [ordered]@{ board = '#F1FF00'; aspectReview = '#00FF00'; codeReview = '#1E90FF'; impl = '#FF8C00'; investigate = '#9370DB'; questions = '#20B2AA'; issue = '#C43335' }

# Reads the [tabColors] table of a settings file. Returns { Board; AspectReview; CodeReview; Impl; Investigate;
# Questions; Issue }: the color of each key, or else its default, also without the file or the table. Throws "<file>,
# line <n>: <problem>" for the first problem.
function Read-TabColorSettings {
	param([string]$Path)
	$colors = @{}
	foreach ($key in $tabColorDefaults.Keys) { $colors[$key] = $tabColorDefaults[$key] }
	if (Test-Path -LiteralPath $Path -PathType Leaf) {
		$settings = Read-EdiProdSettings $Path
		$prefix = "tabColors$([char]0)"
		foreach ($key in @($settings.TopLevel.Keys | Where-Object { $_ -ceq 'tabColors' -or $_.StartsWith($prefix, [StringComparison]::Ordinal) })) {
			throw "$Path, line $($settings.TopLevel[$key].Line): write the colors of the tabs in a [tabColors] table."
		}
		# The other ways to write the name: an array of tables, a table in the table, another case, or no final s.
		foreach ($name in @($settings.Arrays.Keys | Where-Object { $_ -in 'tabColors', 'tabColor' -or $_.StartsWith($prefix, [StringComparison]::Ordinal) })) {
			throw "$Path, line $(@($settings.Arrays[$name])[0].Line): [[$(Format-TomlKey $name)]] is not [tabColors]. Write the colors of the tabs in one [tabColors] table."
		}
		$found = $null
		foreach ($table in $settings.Tables) {
			if ($table.Name -ceq 'tabColors') {
				if ($found) { throw "$Path, line $($table.Line): the table on line $($found.Line) is [tabColors] already. Write the colors of the tabs in one [tabColors] table." }
				$found = $table
			} elseif ($table.Name.StartsWith($prefix, [StringComparison]::Ordinal)) {
				throw "$Path, line $($table.Line): [$(Format-TomlKey $table.Name)] is a table in [tabColors], which the scripts do not read."
			} elseif ($table.Name -in 'tabColors', 'tabColor') {
				throw "$Path, line $($table.Line): [$(Format-TomlKey $table.Name)] is not [tabColors]. Write [tabColors]."
			}
		}
		if ($found) {
			foreach ($key in @($found.Values.Keys)) {
				$entry = $found.Values[$key]
				if ($key -cnotin $tabColorDefaults.Keys) { throw "$Path, line $($entry.Line): the key ""$(Format-TomlKey $key)"" is unknown. A [tabColors] table has $($tabColorDefaults.Keys -join ', ')." }
				$value = if ($entry.Kind -eq 'String') { $entry.Value.Trim() } else { '' }
				if ($value -notmatch '^#[0-9A-Fa-f]{6}\z') { throw "$Path, line $($entry.Line): ""$key"" must be a color as #RRGGBB in quotes, such as $key = ""$($tabColorDefaults[$key])""." }
				$colors[$key] = $value.ToUpperInvariant()
			}
			if ($found.Duplicates.Count) { throw "$Path, line $($found.Line): the key ""$(Format-TomlKey $found.Duplicates[0])"" is in the table twice." }
		}
	}
	[pscustomobject]@{ Board = $colors['board']; AspectReview = $colors['aspectReview']; CodeReview = $colors['codeReview']; Impl = $colors['impl']; Investigate = $colors['investigate']; Questions = $colors['questions']; Issue = $colors['issue'] }
}
