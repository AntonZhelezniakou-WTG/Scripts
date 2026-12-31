# The state and the files of the agents of Impl and Investigate. The scripts that the agents and the hooks of Claude call
# often load only this file, not common.ps1, which takes about a second: ImplStep.ps1, InvestigateStep.ps1, ImplHook.ps1,
# and InvestigateHook.ps1. common.ps1 loads it too.

. (Join-Path $PSScriptRoot 'Platform.ps1')

function Get-AgentStateNow { [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture) }

# The state file as a hashtable. A reader without the lock can meet the moment when a step replaces the file: it tries
# again.
function Read-AgentState {
	param([string]$Path)
	for ($try = 1; ; $try++) {
		try {
			return [IO.File]::ReadAllText($Path) | ConvertFrom-Json -AsHashtable -DateKind String
		} catch {
			if ($try -ge 5) { throw }
			Start-Sleep -Milliseconds 200
		}
	}
}

# Writes the state at once, so that a reader never gets a part of it.
function Save-AgentState {
	param([string]$Path, [System.Collections.IDictionary]$State)
	$temp = "$Path.$PID.tmp"
	[IO.File]::WriteAllText($temp, (ConvertTo-Json -InputObject $State -Depth 10), [Text.UTF8Encoding]::new($false))
	Move-Item -LiteralPath $temp -Destination $Path -Force
}

# The lock file of a work, open for this process only, or $null when another process holds it for Seconds. A sandbox that
# lets a process write the folder lets it hold the file.
function Open-AgentLock {
	param([string]$Path, [int]$Seconds = 20)
	$watch = [Diagnostics.Stopwatch]::StartNew()
	while ($true) {
		try {
			return [IO.File]::Open($Path, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
		} catch [System.IO.IOException] {
			if ($watch.Elapsed.TotalSeconds -gt $Seconds) { return $null }
			Start-Sleep -Milliseconds 100
		}
	}
}

# Runs the body with the lock file: the other agent and the hook of Claude change the state too.
function Use-AgentLock {
	param([string]$Path, [scriptblock]$Body)
	$stream = Open-AgentLock $Path
	if (-not $stream) { throw "Another step holds $(Split-Path $Path -Leaf) for 20 seconds: call the step again." }
	try { & $Body } finally { $stream.Dispose() }
}

# The entries of a file of the agents: the parts that start with a heading "## <id>", such as "## R3 ...". Returns Id,
# Heading, and Text (the heading and the lines up to the next heading of level 2).
function Read-AgentEntries {
	param([string]$Path, [string]$IdPattern)
	$entries = [System.Collections.Generic.List[object]]::new()
	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return @() }
	$current = $null
	foreach ($line in ([IO.File]::ReadAllText($Path) -split '\r?\n')) {
		if ($line -match "^##\s+($IdPattern)(?![\w.])") {
			$current = [pscustomobject]@{ Id = $Matches[1]; Heading = $line; Lines = [System.Collections.Generic.List[string]]@($line) }
			$entries.Add($current)
		} elseif ($line -match '^##\s') {
			$current = $null
		} elseif ($current) {
			$current.Lines.Add($line)
		}
	}
	@($entries | ForEach-Object { [pscustomobject]@{ Id = $_.Id; Heading = $_.Heading; Text = ($_.Lines -join "`n").TrimEnd() } })
}

# The IDs that a file of replies answers: its headings "## <id>: <decision> — <text>", such as "## R2: принято — ...",
# for the remarks (R), the findings of the review passes (X, S), of the checks of the decisions (D, and DX of Codex), and
# of the acceptances (A, and AX of Codex) of an important work.
function Get-AgentReplyIds {
	param([string]$Path)
	if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return @() }
	@(foreach ($line in ([IO.File]::ReadAllText($Path) -split '\r?\n')) { if ($line -match '^##\s+((?:DX|AX|[RXSDA])\d+(?:\.\d+)?)\s*:') { $Matches[1] } })
}

# Adds an entry to Journal.md of a work: a heading with the time (UTC), the round, and the Title, and the Text below it.
# Another session continues the work from the journal.
function Add-AgentJournal {
	param([string]$Folder, [int]$Round, [string]$Title, [string]$Text)
	$time = [datetime]::UtcNow.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture)
	[IO.File]::AppendAllText((Join-Path $Folder 'Journal.md'), "## $time UTC — раунд $Round, $Title`n`n$($Text.Trim())`n`n", [Text.UTF8Encoding]::new($false))
}

# Adds a message of the user to UserPrompts.md of a work, for the next session: the hook of UserPromptSubmit of Claude
# calls it. The first message of the command (.start-Claude.md) does not go there. A problem writes nothing.
function Add-AgentUserPrompt {
	param([string]$Folder, [string]$Prompt)
	try {
		$text = "$Prompt".Trim()
		if (-not $text) { return }
		$startFile = Join-Path $Folder '.start-Claude.md'
		$start = if (Test-Path -LiteralPath $startFile -PathType Leaf) { [IO.File]::ReadAllText($startFile).Trim() }
		if (($text -replace '\r\n', "`n") -eq ($start -replace '\r\n', "`n")) { return }
		$time = [datetime]::UtcNow.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture)
		[IO.File]::AppendAllText((Join-Path $Folder 'UserPrompts.md'), "## $time UTC`n`n$text`n`n", [Text.UTF8Encoding]::new($false))
	} catch { }
}

# The rules of Prompts\Design documents.md, a section of a first message: what an agent does when a design document
# (a DBD, an HLD, or a PRD) needs a change or an answer of its author. $null without the file.
function Get-DesignDocumentRules {
	$file = Join-Path (Split-Path -Parent $PSScriptRoot) 'Prompts\Design documents.md'
	if (Test-Path -LiteralPath $file -PathType Leaf) { ConvertTo-PlatformText ([IO.File]::ReadAllText($file).Trim() -replace '\r\n', "`n") }
}

# A template with the values of its placeholders, such as {FOLDER}. A line with a placeholder without a value is left
# out; an unknown placeholder stays. {DESIGN_DOCS} needs no value of the caller: it gets Get-DesignDocumentRules.
function Format-AgentTemplate {
	param([string]$Template, [hashtable]$Values)
	$Template = ConvertTo-PlatformText $Template
	if ($Template.Contains('{DESIGN_DOCS}') -and -not $Values.ContainsKey('DESIGN_DOCS')) {
		$Values = $Values.Clone()
		$Values.DESIGN_DOCS = Get-DesignDocumentRules
	}
	$lines = foreach ($line in ($Template -split '\r?\n')) {
		$script:agentTemplateMissing = $false
		$filled = [regex]::Replace($line, '\{([A-Z_]+)\}', {
			param($match)
			$key = $match.Groups[1].Value
			if (-not $Values.ContainsKey($key)) { return $match.Value }
			if (-not $Values[$key]) { $script:agentTemplateMissing = $true; return '' }
			[string]$Values[$key]
		})
		if (-not $script:agentTemplateMissing) { $filled }
	}
	$lines -join "`n"
}
