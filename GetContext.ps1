<#
.SYNOPSIS
Saves the context of a job to a folder for agents and scripts. The source is an ediProd job: a work item, an
incident, or a project, with its description, conversation, notes, eDocs, workflows, tasks, and related items.

.DESCRIPTION
GetContext reads a job from its source and writes it to a folder. The source is the first argument. Now it is an
ediProd job: the number of a work item (WI01234567), of an incident (CS01234567), or of a project (PRJ00012345); its
ediProd link (.../WorkItem/<key>, .../SupportIncident/<key>, or .../Project/<key>); or its key. A key without a link
can be the key of a work item or of a project, or the key of an incident in its ediProd link or its row. Later
versions can read other sources, such as a Teams thread, into folders of their own.

For an ediProd job, GetContext writes ediProd.WIs\<number>_<title>\Context in the temp folder of the user (%TMP%, or
%TEMP% when TMP is not set). <title> is the start of the title of the job, and the folder of the job keeps its name
when the title changes; GetPR -Job and AspectReview write next to Context. <kind> is the kind of the job: WI, CS, or
PRJ.

  <kind>_Description.md   The number, title, fields, and link of the job, its description as Markdown, the
                          list of its eDocs, links to its conversation and notes, and the list of its
                          related items.
  <kind>_Conversation.md  The conversation of the job, the oldest message first, without the messages of
                          the system and the notices that a person joined, left, subscribed to, or
                          unsubscribed from the conversation. The file is absent when the conversation has
                          no messages.
  <kind>_Notes.md         The notes of the job. The file is absent when the job has no notes.
  <kind>_Workflows.md     The workflows of the job in the order of their links, with their states and
                          dates; their links, also to workflows of other jobs; the tasks of each workflow
                          with their sequence, type, status, assignee, capability, estimates, actual
                          duration, dates, and a link to their notes; and the people of the tasks with
                          their names and keys. The file is absent when the job has no workflows and tasks.
  <kind>_TaskNotes.md     The notes of the tasks of the workflows of the job, such as the notes of DAT or
                          of the triage of an incident. The file is absent when no task has notes.
  GitHub\                 The files that the texts of the job link on GitHub, the first 50.
  eDocs\                  The eDocs of the job. Next to a .docx, .odt, .rtf, .pdf, .xlsx, .xlsm, or .eml
                          file, <file name>.md holds its text as Markdown, for agents that cannot read the
                          file or would pay more tokens for it. The images of a .docx, .odt, or .rtf file
                          go to <file name>.media, and the images that edi extracts to ediprod-images; the
                          Markdown links them by relative paths.
  Related\<number>\       Each of the first 5 related work items, incidents, and projects: its files
                          <kind>_Description.md, <kind>_Conversation.md, and <kind>_Notes.md, and its
                          eDocs. The description file of the job lists the other related items.
  context.json            The same for scripts: the job and its related items with their fields, the paths
                          of their files relative to the folder, the results of the downloads and
                          conversions, the workflows with their tasks and links, the people, the GitHub
                          links, and the list of problems (schemaVersion 2).

The texts of the job are its description, notes, task notes, conversation, and eDocs. The first 20 pull requests
that these texts link get a copy of GetPR -Job -NoFetch in ..\GitHub.PRs\<repository>\<number>, which GetPR
replaces on each run. In the texts and in the Markdown versions of the eDocs, a link to such a copy, to a saved
file, or to a downloaded eDoc of the job or of a saved related item (edient:...StorageDocPK=...) leads to the local
file; a link to GitHub keeps its address as its title. The eDocs themselves do not change. The GitHub links part of
the description file lists all these links.

The descriptions, the conversations, and the notes leave out most of the text that ediProd shows struck through.
The related issues and diagrams have no folder; the description file lists them. GetContext reads the related
items of the job only, not the items related to them.

When the folder exists, GetContext replaces it with the new one; a run for a job that another run is writing waits
for that run to end. GetContext writes the path of the folder to the output, and its progress to stderr, so that a
script can capture the path:
  $folder = GetContext WI01234567

When a part cannot be read or converted, such as one eDoc or one related item, GetContext writes the reason in its
place in the Markdown file, in the problems of context.json, and as a warning on stderr, and still writes the
folder. It exits with code 0 when it writes the folder, or 2 with -Strict when the folder has problems; with code 1
and no path when it writes no folder, and the folder of an earlier run then stays as it was. Ctrl+C stops it with
code 130 and no path; the folder of an earlier run stays as it was unless the new folder was already written.

GetContext needs PowerShell 7.5, the edi CLI, and pandoc 3.7 or newer; for the GitHub links, the GitHub CLI (gh) with
a sign-in, and GetPR.ps1. It reads ediProd through its API with the sign-in of edi, and only reads ediProd data.
pandoc converts the descriptions, the conversation messages, and the notes to Markdown on this computer, with
Common\GetContext.lua. pandoc also converts the .docx, .odt, and .rtf eDocs; "edi file read" converts the other
eDocs of the list above from its own download. When pandoc is missing, input and output are not redirected, and
winget is available, GetContext offers to install pandoc with winget (winget install --id JohnMacFarlane.Pandoc
--exact). GetWI-Context is the earlier name of the command: GetWI-Context.ps1 and GetWI-Context.cmd start GetContext.

.PARAMETER Source
The source of the context: the number, the ediProd link, or the key of a work item, an incident, or a project.
-WorkItem and -Job are other names of this parameter.

.PARAMETER NoLogin
Does not start EdiLogin when ediProd rejects the sign-in of the edi CLI. GetContext stops with an error instead. Use
it in scripts that must not open a browser window.

.PARAMETER Strict
Exits with code 2 when the folder has problems, after it writes the path, so that a script can tell a complete
folder from one with missing parts without reading context.json. -S is another name of this switch.

.PARAMETER Help
Shows this help.

.EXAMPLE
GetContext WI01234567
Saves the context of WI01234567 and writes the path of its folder.

.EXAMPLE
GetContext CS02520185 -NoLogin
Saves the context of the incident CS02520185, without a browser sign-in.

.EXAMPLE
GetContext https://ediprod.cw.wisetechglobal.com/link/ShowEditForm/Project/4e732ed7-9864-43f7-b5de-f1f0ff7bae3e
Saves the context of the project with this link.

.EXAMPLE
$folder = GetContext WI01234567 -NoLogin -Strict
$complete = $LASTEXITCODE -eq 0
if ($LASTEXITCODE -in 0, 2) { $context = Get-Content -LiteralPath (Join-Path $folder 'context.json') -Raw | ConvertFrom-Json }
In a script: saves the context, tells whether it is complete, and reads its context.json when the folder exists.
#>

#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false)]
param(
	[Parameter(Position = 0)]
	[Alias('WorkItem', 'Job')]
	[string]$Source,
	[switch]$NoLogin,
	# -S is also the start of -Source: the alias keeps -S for -Strict, as before the parameter -Source.
	[Alias('S')]
	[switch]$Strict,
	[Alias('h')]
	[switch]$Help
)

$ErrorActionPreference = 'Stop'
# Typed in pwsh, GetContext runs in the session of the user, whose profile can change these; it expects the defaults.
Set-StrictMode -Off
$PSNativeCommandUseErrorActionPreference = $false
. (Join-Path $PSScriptRoot 'Common\common.ps1')

trap {
	# Ctrl+C stops the pipeline this way; the finally blocks have already cleaned up.
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) { exit 130 }
	Write-ErrorLine ("GetContext: $($_.Exception.Message)")
	exit 1
}

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	exit 0
}

# Where ediProd keeps a job: the OData set with its fields, the request for its description (an incident keeps its
# description in the set), the type name of the job in the eDoc and conversation requests, the request for the RTF text
# of a note, and the kind of its link. The workflows of a work item and of a project are in the OData set BMWorkflows;
# those of an incident are not, and PAVE lists them by the PAVE job of the incident (PaveWorkflows).
$jobSources = @{
	WI = [pscustomobject]@{
		Kind = 'WI'; Name = 'work item'; Set = '/odata/BufferManagement/WorkItems'
		KeyColumn = 'WKI_PK'; NumberColumn = 'WKI_WorkItemNumber'; TitleColumn = 'WKI_Summary'
		Columns = [ordered]@{ WKI_Status = 'Status'; WKI_WorkItemType = 'Product'; WKI_WorkItemArea = 'Area'; WKI_ActivityType = 'Module'; WKI_ActivitySubtype = 'Change type' }
		Details = '/cw1api/pave/workitems/{0}/details'; DescriptionColumn = $null; JobType = 'IWorkItem'; LinkKind = 'WorkItem'
		NoteData = '/odata/BufferManagement/WKINotes({0})/ST_NoteData'
	}
	CS = [pscustomobject]@{
		Kind = 'CS'; Name = 'incident'; Set = '/odata/Incident/IncidentRequests'
		KeyColumn = 'INC_PK'; NumberColumn = 'INC_IncidentNumber'; TitleColumn = 'INC_Summary'
		Columns = [ordered]@{ INC_Status = 'Status'; INC_Criticality = 'Criticality'; INC_Type = 'Product'; INC_ProductArea = 'Area'; INC_SubType = 'Module' }
		Details = $null; DescriptionColumn = 'INC_Details'; JobType = 'IIncidentRequest'; LinkKind = 'SupportIncident'
		NoteData = '/odata/Incident/INCNotes({0})/ST_NoteData'; PaveWorkflows = $true
	}
	PRJ = [pscustomobject]@{
		Kind = 'PRJ'; Name = 'project'; Set = '/odata/BufferManagement/WorkProjects'
		KeyColumn = 'WKP_PK'; NumberColumn = 'WKP_ProjectNumber'; TitleColumn = 'WKP_Summary'
		Columns = [ordered]@{ WKP_Status = 'Status'; WKP_Stage = 'Stage'; WKP_Priority = 'Priority' }
		Details = '/cw1api/pave/projects/{0}/details'; DescriptionColumn = $null; JobType = 'IWorkProject'; LinkKind = 'Project'
		NoteData = '/odata/BufferManagement/WKPNotes({0})/ST_NoteData'
	}
}
# The notes of a job come with its row of the OData set.
$notesExpand = 'Notes($select=ST_PK,ST_Description,ST_NoteText,ST_SystemCreateUser,ST_SystemCreateTimeUtc)'
# Only this many related work items, incidents, and projects get a folder; the description file lists the others.
$relatedLimit = 5
# The tasks of the workflows of the job come in pages; the reading stops at the page limit.
$taskPageSize = 50
$taskPageLimit = 10
# ediProd gives this many workflows of a job in one page. Only this many workflows of other jobs at the other end of a link
# get their names from ediProd, and the workflows file lists only this many links between other workflows.
$workflowPageSize = 50
$otherWorkflowLimit = 20
$furtherLinkLimit = 30
# The staff codes of one query of the people of the job.
$staffQuerySize = 20
# The status names of the workflows, as edi gives them, and of the tasks.
$workflowStatusNames = @{ OPN = 'Open'; CLS = 'Closed'; BLK = 'Blocked'; COP = 'Closed With Open Prerequisites' }
# The codes of these names: the links of PAVE give the status of a workflow by its name, without spaces and in another
# case, such as ClosedWithOpenPreRequisites. The keys have no spaces, and the table ignores the case.
$workflowStatusCodes = @{}
foreach ($code in $workflowStatusNames.Keys) { $workflowStatusCodes[$workflowStatusNames[$code] -replace '\s'] = $code }
$taskStatusNames = @{ OPN = 'Open'; ASN = 'Assigned'; WRK = 'Working'; SUS = 'Suspended'; CLS = 'Closed'; CAN = 'Cancelled' }
# The links of the header of the job that ediProd gives with their type, and the end of the link that the header is.
$directLinkKinds = [ordered]@{
	'pre-requisites' = [pscustomobject]@{ Type = 'DEP'; JobEnd = 'To' }
	'post-requisites' = [pscustomobject]@{ Type = 'DEP'; JobEnd = 'From' }
	'parents' = [pscustomobject]@{ Type = 'PCH'; JobEnd = 'From' }
	'children' = [pscustomobject]@{ Type = 'PCH'; JobEnd = 'To' }
}
# Only this many pull requests of the links get a copy, and only this many files of GitHub links are saved;
# the description file lists the others. GetPR saves this many copies at a time, with a time limit for each from its start,
# and a time limit for all copies.
$pullRequestLimit = 20
$gitHubFileLimit = 50
$pullRequestRuns = 4
$pullRequestSeconds = 120
$pullRequestTotalSeconds = 180
# A read of a copy waits this long for another GetPR run that writes it, and the files have this time together.
$pullRequestReadSeconds = 60
$gitHubFileSeconds = 90
# The conversation API gives this many messages a page, the newest first; the reading stops at the page limit.
$conversationPageSize = 20
$conversationPageLimit = 100
$workItemStatusNames = @{ OPN = 'Open'; ASN = 'Assigned'; WRK = 'Working'; CLS = 'Closed'; CAN = 'Cancelled' }
# The related items of a PAVE job, in the order of the description file.
$relatedKinds = [ordered]@{ workitems = 'WI'; incidents = 'CS'; projects = 'PRJ'; issues = 'Issue'; diagrams = 'Diagram' }
$utf8 = [Text.UTF8Encoding]::new($false)
# The message of the UnauthorizedAccessException of Pave.ps1 for an ended session. PowerShell also catches a denied file
# access as UnauthorizedAccessException, so the message tells the two apart.
$sessionEnded = 'ediProd ended the session.'
# A download stops when no data arrives for this time, as the client stops a request whose answer does not start.
$downloadIdleSeconds = 120

# ---- Output ----

function Write-Info {
	param([string]$Message)
	$text = if ([Console]::IsErrorRedirected -or $env:NO_COLOR) { $Message } else { "$([char]27)[90m$Message$([char]27)[0m" }
	[Console]::Error.WriteLine($text)
}

function Write-Problem {
	param([string]$Message)
	$text = if ([Console]::IsErrorRedirected -or $env:NO_COLOR) { "Warning: $Message" } else { "$([char]27)[33mWarning: $Message$([char]27)[0m" }
	[Console]::Error.WriteLine($text)
}

# ---- Descriptions ----
# ediProd keeps descriptions as the HTML of its rich text editor; most incidents keep plain text. pandoc converts them
# to GitHub Markdown with Common\GetContext.lua, which also leaves out the text that ediProd shows struck through.

# HTML starts with one of these tags: the rich text editor puts every text in a p, and mail HTML starts with html or a
# block. Plain text, as most incidents keep, can hold tags too, such as the XML <Table> or "a<b", so only the tags that
# XML seldom uses match in upper case too. XHTML can start with an XML declaration, and comments can come before the
# tag, as they can in XML.
$htmlStartPattern = '^\s*(?:<\?xml[^>]*\?>\s*)?(?s:<!--.*?-->\s*)*(?:(?i:<!doctype html|<(?:html|p|div|span|font|br|hr)(?=[\s/>]))|<(?:head|body|meta|style|table|ul|ol|dl|h[1-6]|pre|blockquote|section|article|header|footer|main|figure|center|strong|em|b|i|u|s|strike|del|a|code|img)(?=[\s/>]))'
$luaScript = Join-Path $PSScriptRoot 'Common\GetContext.lua'
$pandocPackage = 'JohnMacFarlane.Pandoc'
# pandoc 3.7 runs the reader of the Lua script in a sandbox, without access to files or the network.
$pandocMinimum = [version]'3.7'
$pandocPath = $null

function Find-Pandoc {
	$command = Get-Command pandoc -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
	if (-not $command) {
		# A terminal that was open while pandoc was installed still has the PATH from before.
		Add-RegistryPath
		$command = Get-Command pandoc -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
	}
	if ($command) { $command.Source }
}

# Asks on stderr to install pandoc with winget, and runs winget in the console. Returns $true when pandoc is on PATH then.
function Install-Pandoc {
	$winget = (Get-Command winget -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
	if (-not $winget) { return $false }
	[Console]::Error.Write("pandoc converts the descriptions to Markdown, and it is not installed. Install it now with winget? [Y/n]: ")
	$key = [Console]::ReadKey($true)
	[Console]::Error.WriteLine($key.KeyChar)
	if (-not ($key.Key -eq 'Enter' -or $key.KeyChar -match '^[Yy]$')) { return $false }
	$null = Start-Process -FilePath $winget -ArgumentList 'install', '--id', $pandocPackage, '--exact', '--source', 'winget' -NoNewWindow -Wait -PassThru
	[bool](Find-Pandoc)
}

# Finds pandoc, or offers to install it when the console is interactive, and checks its version.
function Initialize-Pandoc {
	if (-not (Test-Path -LiteralPath $luaScript -PathType Leaf)) { throw "The conversion script $luaScript is missing." }
	$path = Find-Pandoc
	# A script that captures the output or gives no input gets no question, and winget would write to its output.
	if (-not $path -and -not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected -and (Install-Pandoc)) { $path = Find-Pandoc }
	if (-not $path) { throw "pandoc converts the descriptions to Markdown, and it is not installed. Install it with: winget install --id $pandocPackage --exact, or from https://pandoc.org/installing.html" }
	$text = [string](& $path --version 2>$null | Select-Object -First 1)
	$version = if ($text -match '(\d+(?:\.\d+)+)') { [version]$Matches[1] } else { $null }
	if (-not $version -or $version -lt $pandocMinimum) {
		throw "The descriptions need pandoc $pandocMinimum or newer, but $path is $(if ($version) { $version } else { 'of an unknown version' }). Update it with: winget upgrade --id $pandocPackage --exact"
	}
	$script:pandocPath = $path
}

# The input of pandoc for a description, a message, or a note. pandoc drops the attributes of p, li, and blockquote, so the opening tag of one
# that strikes its text through gets a mark with its name, which the Lua script finds. Plain text becomes paragraphs
# whose lines keep their line breaks; as HTML text, its Markdown characters cannot turn into Markdown.
function ConvertTo-PandocInput {
	param([string]$Text)
	# A byte order mark or a zero-width space can come first.
	$Text = $Text -replace '^[\s\uFEFF\u200B]+', ''
	if ($Text -cmatch $htmlStartPattern) {
		$Text = [regex]::Replace($Text, '(?i)<(p|li|blockquote)\b[^>]*?\sstyle\s*=\s*(?:"[^"]*line-through[^"]*"|''[^'']*line-through[^'']*'')[^>]*>', '$0<span data-getwi-struck="$1"></span>')
		# pandoc reads a pre without code as text with non-breaking spaces, not as code.
		return [regex]::Replace($Text, '(?is)<pre\b([^>]*)>(?!\s*<code\b)(.*?)</pre>', '<pre$1><code>$2</code></pre>')
	}
	# Several empty lines in a row end one paragraph; the lines of a paragraph keep their line breaks.
	$paragraphs = ($Text -replace "`r`n?", "`n") -split '\n[ \t]*\n'
	-join @(foreach ($paragraph in $paragraphs) {
		$paragraph = $paragraph.Trim("`n")
		if ($paragraph.Trim()) { '<p>' + (@($paragraph -split "`n" | ForEach-Object { [Net.WebUtility]::HtmlEncode($_.TrimEnd()) }) -join '<br>') + '</p>' }
	})
}

# The code pages of the RTF font character sets. Character set 2 is Symbol, whose bytes stay as they are.
$rtfCharsetCodePages = @{
	0 = 1252; 77 = 10000; 128 = 932; 129 = 949; 130 = 1361; 134 = 936; 136 = 950; 161 = 1253; 162 = 1254; 163 = 1258
	177 = 1255; 178 = 1256; 186 = 1257; 204 = 1251; 222 = 874; 238 = 1250; 254 = 437; 255 = 850
}

# pandoc reads the \'hh bytes of an RTF text with code page 1252, or with the character set \mac, \pc, or \pca of the
# document; it does not use \ansicpg or the character set of the font. RichEdit writes Thai, Cyrillic, Chinese, and other
# text with the character set of the font, so the bytes become {\uc0\uN} escapes first, decoded with the code page of
# the current font, or else of the document. With -RawBytes, the characters 0x80 to 0xFF are bytes too, as in a file
# that was read as Latin-1.
function ConvertTo-UnicodeRtf {
	param([string]$Rtf, [switch]$RawBytes)
	if ($Rtf -notmatch $(if ($RawBytes) { "\\'[0-9a-fA-F]{2}|[\x80-\xFF]" } else { "\\'[0-9a-fA-F]{2}" })) { return $Rtf }
	[System.Text.Encoding]::RegisterProvider([System.Text.CodePagesEncodingProvider]::Instance)
	# A number that is too large is not valid RTF; then the default applies.
	$number = 0
	# Without \ansicpg, the character set of the document gives the code page, as it does for pandoc.
	$head = $Rtf.Substring(0, [Math]::Min(200, $Rtf.Length))
	$defaultPage = if ($Rtf -match '\\ansicpg(\d+)' -and [int]::TryParse($Matches[1], [ref]$number)) { $number }
	elseif ($head -match '\\mac(?![a-z])') { 10000 } elseif ($head -match '\\pca(?![a-z])') { 850 } elseif ($head -match '\\pc(?![a-z])') { 437 } else { 1252 }
	$defaultFont = if ($Rtf -match '\\deff(\d+)') { $Matches[1] } else { '0' }
	# The font table ends with the brace that closes it.
	$tableEnd = 0
	$table = $Rtf.IndexOf('{\fonttbl', [StringComparison]::Ordinal)
	if ($table -ge 0) {
		$tableEnd = $Rtf.Length
		$depth = 0
		$brace = [regex]::new('\\[\\{}]|[{}]').Match($Rtf, $table)
		while ($brace.Success) {
			if ($brace.Value -eq '{') { $depth++ }
			elseif ($brace.Value -eq '}') {
				$depth--
				if (-not $depth) { $tableEnd = $brace.Index + 1; break }
			}
			$brace = $brace.NextMatch()
		}
	}
	# A font entry can be a group, a group with a prefix such as \fdbminor, or have no group, as in the files of TextEdit.
	$fontPages = @{}
	if ($table -ge 0) {
		foreach ($match in [regex]::Matches($Rtf.Substring($table, $tableEnd - $table), '\\f(\d+)[^;]*?\\fcharset(\d+)')) {
			$charset = if ([int]::TryParse($match.Groups[2].Value, [ref]$number)) { $number } else { -1 }
			$fontPages[$match.Groups[1].Value] = if ($charset -eq 2) { 0 } elseif ($rtfCharsetCodePages.ContainsKey($charset)) { $rtfCharsetCodePages[$charset] } else { $defaultPage }
		}
	}
	# pandoc decodes the \'hh bytes correctly when all of them use code page 1252. Word lists fonts of many character
	# sets in the font table, also when the text does not use them, so only the fonts after the font table count.
	$used = [System.Collections.Generic.HashSet[string]]::new()
	[void]$used.Add($defaultFont)
	foreach ($match in [regex]::Matches($Rtf.Substring($tableEnd), '\\f(\d+)')) { [void]$used.Add($match.Groups[1].Value) }
	$pages = @(foreach ($font in $used) { if ($fontPages.ContainsKey($font)) { $fontPages[$font] } else { $defaultPage } })
	if (-not @(@($pages) + $defaultPage | Where-Object { $_ -and $_ -ne 1252 }).Count -and -not ($RawBytes -and $Rtf -match '[\x80-\xFF]')) { return $Rtf }
	# The encoding of each code page; the bytes of a page without an encoding stay as they are.
	$encodings = @{}
	foreach ($page in @($fontPages.Values) + $defaultPage) {
		if ($page -and -not $encodings.ContainsKey($page)) { $encodings[$page] = try { [System.Text.Encoding]::GetEncoding($page) } catch { $null } }
	}
	$defaultFontPage = if ($fontPages.ContainsKey($defaultFont)) { $fontPages[$defaultFont] } else { $defaultPage }
	$builder = [System.Text.StringBuilder]::new($Rtf.Length)
	$bytes = [System.Collections.Generic.List[byte]]::new()
	$current = @{ Font = $defaultFont; Page = $defaultFontPage; Uc = 1 }
	$stack = [System.Collections.Generic.Stack[hashtable]]::new()
	# After \uN, the next Uc characters are its fallback for old readers; they stay as they are.
	$skip = 0
	# In a double-byte code page, some programs write the second byte of a character as a plain character, or as \\,
	# \{, or \}. When the bytes end with the first byte of a character, the character becomes their last byte.
	$doubleBytePages = @(932, 936, 949, 950, 1361)
	$decoders = @{}
	$takeSecondByte = {
		param([int]$Code)
		$encoding = $encodings[$current.Page]
		if ($Code -lt 0x40 -or $Code -gt 0x7E -or -not $encoding) { return $false }
		# A decoder that does not flush keeps the first byte of a character that is not complete, and does not count it.
		if (-not $decoders.ContainsKey($current.Page)) { $decoders[$current.Page] = $encoding.GetDecoder() }
		$array = $bytes.ToArray()
		if ($decoders[$current.Page].GetCharCount($array, 0, $array.Length, $false) -ge $encoding.GetCharCount($array)) { return $false }
		$bytes.Add([byte]$Code)
		$true
	}
	$flush = {
		if (-not $bytes.Count) { return }
		$encoding = if ($current.Page) { $encodings[$current.Page] }
		if ($encoding) {
			foreach ($char in $encoding.GetString($bytes.ToArray()).ToCharArray()) {
				$code = [int]$char
				[void]$builder.Append('{\uc0\u').Append($(if ($code -gt 32767) { $code - 65536 } else { $code })).Append('}')
			}
		} else {
			foreach ($byte in $bytes) { [void]$builder.Append("\'").Append($byte.ToString('x2')) }
		}
		$bytes.Clear()
	}
	# The text between the tokens is copied as it is, so that a long RTF with hexadecimal image data stays fast.
	# In PowerShell, each .NET call with a long string argument takes time in proportion to the length of the string,
	# so the loop moves with NextMatch, and gets parts of the RTF with Substring.
	$tokens = [regex]::new($(if ($RawBytes) { "\\'[0-9a-fA-F]{2}|\\(?<word>[a-zA-Z]+)(?<parameter>-?\d+)? ?|\\[^a-zA-Z]|[{}]|[\x80-\xFF]" } else { "\\'[0-9a-fA-F]{2}|\\(?<word>[a-zA-Z]+)(?<parameter>-?\d+)? ?|\\[^a-zA-Z]|[{}]" }))
	$position = 0
	$match = $tokens.Match($Rtf)
	while ($match.Success) {
		if ($match.Index -lt $position) {
			# The token is in the data of \binN. If it continues after the data, the text after the data is read again.
			$end = $match.Index + $match.Length
			$match = if ($end -gt $position) { $tokens.Match($Rtf, $position) } else { $match.NextMatch() }
			continue
		}
		if ($match.Index -gt $position) {
			$plain = $Rtf.Substring($position, $match.Index - $position)
			if ($bytes.Count -and $current.Page -in $doubleBytePages) {
				# RTF readers ignore line breaks, also between the two bytes of a character.
				$plain = $plain.TrimStart([char[]]"`r`n")
				if ($plain -and (& $takeSecondByte ([int]$plain[0]))) { $plain = $plain.Substring(1) }
			}
			if ($plain) {
				if ($bytes.Count) { & $flush }
				if ($skip -gt 0) { $skip = [Math]::Max(0, $skip - ($plain -replace '[\r\n]', '').Length) }
				[void]$builder.Append($plain)
			}
		}
		$token = $match.Value
		$position = $match.Index + $match.Length
		if ($token.Length -eq 4 -and $token[1] -eq [char]"'") {
			if ($skip -gt 0) {
				if ($bytes.Count) { & $flush }
				[void]$builder.Append($token)
				$skip--
			} else {
				$bytes.Add([Convert]::ToByte($token.Substring(2), 16))
			}
		} elseif ($token.Length -eq 1 -and [int]$token[0] -ge 0x80) {
			if ($skip -gt 0) {
				if ($bytes.Count) { & $flush }
				[void]$builder.Append($token)
				$skip--
			} else {
				$bytes.Add([byte][int]$token[0])
			}
		} elseif ($bytes.Count -and $current.Page -in $doubleBytePages -and $token -in '\\', '\{', '\}' -and (& $takeSecondByte ([int]$token[1]))) {
			# The second byte of a double-byte character is now in the bytes.
		} else {
			if ($bytes.Count) { & $flush }
			[void]$builder.Append($token)
			if ($token -eq '{') {
				$stack.Push($current.Clone())
				$skip = 0
			} elseif ($token -eq '}') {
				if ($stack.Count) { $current = $stack.Pop() }
				$skip = 0
			} elseif ($match.Groups['word'].Success) {
				$name = $match.Groups['word'].Value
				$parameter = $match.Groups['parameter'].Value
				# A control word, such as \ldblquote, is one character of the fallback after \uN.
				if ($skip -gt 0 -and $name -ne 'u') { $skip-- }
				# A parameter that is too large for a number is not valid RTF; then the control word has no effect.
				$number = 0
				$hasNumber = [int]::TryParse($parameter, [ref]$number)
				if ($name -eq 'f' -and $hasNumber) {
					$current.Font = $parameter
					$current.Page = if ($fontPages.ContainsKey($parameter)) { $fontPages[$parameter] } else { $defaultPage }
				}
				elseif ($name -eq 'plain') { $current.Font = $defaultFont; $current.Page = $defaultFontPage }
				elseif ($name -eq 'uc' -and $hasNumber -and $number -ge 0) { $current.Uc = $number }
				elseif ($name -eq 'u' -and $hasNumber) { $skip = $current.Uc }
				elseif ($name -eq 'bin' -and $hasNumber -and $number -gt 0) {
					# Binary data follows; it stays as it is.
					$count = [Math]::Min($number, $Rtf.Length - $position)
					[void]$builder.Append($Rtf.Substring($position, $count))
					$position += $count
				}
			} elseif ($skip -gt 0) {
				# A control symbol, such as \\ or \{, is one character.
				$skip--
			}
		}
		$match = $match.NextMatch()
	}
	if ($bytes.Count) { & $flush }
	if ($position -lt $Rtf.Length) { [void]$builder.Append($Rtf.Substring($position)) }
	# The bytes that stay are \uN fallbacks, and the bytes of fonts without a code page, such as Symbol. pandoc reads these
	# bytes of fonts with code page 1252, or with the \mac, \pc, or \pca character set of the document.
	# With \ansicpg1252, pandoc does not warn about a code page that it cannot read.
	[regex]::new('\\ansicpg\d+').Replace($builder.ToString(), '\ansicpg1252', 1)
}

# Runs the Lua script in pandoc with a JSON array of texts, and returns the array of its results.
function Invoke-Pandoc {
	param([string]$Json, [int]$Count)
	$startInfo = [System.Diagnostics.ProcessStartInfo]::new($script:pandocPath)
	foreach ($argument in 'lua', $luaScript) { $startInfo.ArgumentList.Add($argument) }
	$startInfo.UseShellExecute = $false
	$startInfo.CreateNoWindow = $true
	$startInfo.RedirectStandardInput = $true
	$startInfo.RedirectStandardOutput = $true
	$startInfo.RedirectStandardError = $true
	$startInfo.StandardInputEncoding = $utf8
	$startInfo.StandardOutputEncoding = $utf8
	$startInfo.StandardErrorEncoding = $utf8
	$process = $null
	try {
		$process = [System.Diagnostics.Process]::Start($startInfo)
		$stdout = $process.StandardOutput.ReadToEndAsync()
		$stderr = $process.StandardError.ReadToEndAsync()
		try {
			$process.StandardInput.Write($Json)
			$process.StandardInput.Close()
		} catch [System.IO.IOException] {
			# pandoc ended before it read the texts; its exit code and stderr tell why.
		}
		$deadline = [datetime]::UtcNow.AddSeconds(120)
		# Short waits keep Ctrl+C responsive.
		while (-not ($process.WaitForExit(200) -and $stdout.Wait(200) -and $stderr.Wait(200))) {
			if ([datetime]::UtcNow -ge $deadline) { throw 'pandoc did not convert the texts in 120 seconds.' }
		}
		if ($process.ExitCode -ne 0) { throw "pandoc could not convert the texts (exit code $($process.ExitCode)): $(ConvertTo-PaveText $stderr.Result)" }
		$results = @(ConvertFrom-Json -InputObject $stdout.Result -DateKind String)
		if ($results.Count -ne $Count) { throw "pandoc returned $($results.Count) texts instead of $Count." }
		$results
	} finally {
		if ($process) {
			if (-not $process.HasExited) { $process.Kill($true) }
			$process.Dispose()
		}
	}
}

# Converts the descriptions, the conversation messages, and the notes of the jobs to Markdown, all in one run of pandoc.
# A job gets Description or DescriptionError; a message or a note gets Markdown or Error.
function Convert-JobTexts {
	param([object[]]$Jobs)
	$work = [System.Collections.Generic.List[object]]::new()
	foreach ($job in @($Jobs | Where-Object Pk)) {
		if (-not $job.DescriptionError -and $null -ne $job.RawDescription) {
			if ([string]::IsNullOrWhiteSpace($job.RawDescription)) { $job.Description = '' }
			else { $work.Add([pscustomobject]@{ Input = ConvertTo-PandocInput $job.RawDescription; Target = $job; Description = $true }) }
		}
		foreach ($message in $job.Messages) {
			if ([string]::IsNullOrWhiteSpace($message.Body)) { $message.Markdown = '' }
			else { $work.Add([pscustomobject]@{ Input = ConvertTo-PandocInput $message.Body; Target = $message; Description = $false }) }
		}
		foreach ($note in @($job.Notes | Where-Object { -not $_.Error })) {
			# A note keeps its text as HTML or plain text, or else as RTF.
			try {
				$noteInput = if ($note.Text) { ConvertTo-PandocInput $note.Text } elseif (-not [string]::IsNullOrWhiteSpace($note.Rtf)) { [ordered]@{ format = 'rtf'; text = ConvertTo-UnicodeRtf $note.Rtf } }
			} catch {
				$note.Error = "GetContext could not read the RTF text: $(Get-InnermostMessage $_.Exception)"
				continue
			}
			if ($noteInput) { $work.Add([pscustomobject]@{ Input = $noteInput; Target = $note; Description = $false }) } else { $note.Markdown = '' }
		}
		foreach ($task in @($job.TaskNotes | Where-Object { -not $_.Error })) {
			$work.Add([pscustomobject]@{ Input = ConvertTo-PandocInput $task.Html; Target = $task; Description = $false })
		}
	}
	if (-not $work.Count) { return }
	try {
		$results = @(Invoke-Pandoc (ConvertTo-Json -Compress -Depth 4 -InputObject @($work | ForEach-Object Input)) $work.Count)
	} catch {
		$message = $_.Exception.Message
		foreach ($item in $work) { if ($item.Description) { $item.Target.DescriptionError = $message } else { $item.Target.Error = $message } }
		return
	}
	for ($index = 0; $index -lt $work.Count; $index++) {
		$result = $results[$index]
		$item = $work[$index]
		if ($result.error) {
			$reason = ConvertTo-PaveText $result.error
			if ($item.Description) { $item.Target.DescriptionError = "pandoc could not convert the description: $reason" }
			else { $item.Target.Error = "pandoc could not convert the text: $reason" }
		} else {
			# Only the line breaks go: the spaces in front of the first line can indent code.
			$markdown = ([string]$result.markdown).Trim([char[]]"`r`n")
			if ($item.Description) { $item.Target.Description = $markdown } else { $item.Target.Markdown = $markdown }
		}
	}
}

# ---- ediProd ----

function Invoke-EdiLogin {
	$loginScript = Join-Path $PSScriptRoot 'EdiLogin.ps1'
	if (-not (Test-Path -LiteralPath $loginScript -PathType Leaf)) { return $false }
	Write-Problem 'ediProd does not accept the sign-in of the edi CLI. Starting EdiLogin.'
	$startInfo = [System.Diagnostics.ProcessStartInfo]::new((Get-Process -Id $PID).Path)
	foreach ($argument in '-NoProfile', '-File', $loginScript) { $startInfo.ArgumentList.Add($argument) }
	$startInfo.UseShellExecute = $false
	# With redirected output, the messages of EdiLogin go to stderr, so that the output holds only the path of the folder.
	$startInfo.RedirectStandardOutput = [Console]::IsOutputRedirected
	$process = [System.Diagnostics.Process]::Start($startInfo)
	try {
		if ($startInfo.RedirectStandardOutput) {
			# The programs that EdiLogin starts, such as Edge, get its output too and can keep it open after EdiLogin
			# ends, so the reading stops 2 seconds after the end of EdiLogin. Short waits keep Ctrl+C responsive.
			$ended = $null
			$line = $process.StandardOutput.ReadLineAsync()
			while ($true) {
				if ($line.Wait(200)) {
					if ($null -eq $line.Result) { break }
					[Console]::Error.WriteLine($line.Result)
					$line = $process.StandardOutput.ReadLineAsync()
				} elseif ($process.HasExited) {
					if (-not $ended) { $ended = [datetime]::UtcNow } elseif (([datetime]::UtcNow - $ended).TotalSeconds -ge 2) { break }
				}
			}
		}
		$process.WaitForExit()
		$process.ExitCode -eq 0
	} finally {
		$process.Dispose()
	}
}

# Opens a Glow session with the token of the edi CLI. When ediProd no longer accepts the token, EdiLogin signs in again.
function Open-ContextSession {
	$session = Open-GlowSession
	if ($session) { return $session }
	# edi rewrites its token file when it renews the token, also in another run, so a read at that moment finds no token.
	Start-Sleep -Seconds 1
	$session = Open-GlowSession
	if ($session) { return $session }
	if ($NoLogin) { throw "ediProd does not accept the sign-in of the edi CLI. Run EdiLogin or 'edi login', then run GetContext again." }
	if ($script:loginTried) { throw 'ediProd does not accept the sign-in of the edi CLI after EdiLogin.' }
	$script:loginTried = $true
	if (-not (Invoke-EdiLogin)) { throw "ediProd does not accept the sign-in of the edi CLI, and EdiLogin did not complete the sign-in. Run 'edi login', then run GetContext again." }
	$session = Open-GlowSession
	if (-not $session) { throw 'ediProd does not accept the sign-in of the edi CLI after EdiLogin.' }
	$session
}

# A GET request for Invoke-GlowBatch. Item is the object that the answer is for; Raw keeps the answer as text.
function New-Request {
	param([string]$Path, [string]$What, [object]$Job, [string]$Part, [object[]]$Batch, [object]$Item, [switch]$Raw)
	[pscustomobject]@{ Path = $Path; What = $What; Job = $Job; Part = $Part; Batch = $Batch; Item = $Item; Raw = [bool]$Raw }
}

# Sends GET requests, 8 at a time, and returns, in their order, the JSON of each answer (its text for a Raw request),
# or the reason of its failure.
# An ended session stops the run with UnauthorizedAccessException.
function Invoke-GlowBatch {
	param([object]$Session, [object[]]$Requests)
	$tasks = @{}
	for ($index = 0; $index -lt $Requests.Count; $index++) {
		for ($next = $index; $next -lt [Math]::Min($Requests.Count, $index + 8); $next++) {
			if (-not $tasks.ContainsKey($next)) { $tasks[$next] = Send-GlowRequest $Session 'GET' $Requests[$next].Path }
		}
		$request = $Requests[$index]
		$data = $null
		$failure = $null
		try {
			$response = Wait-GlowResponse $tasks[$index]
			$tasks.Remove($index)
			if ($response.Status -eq 401) { throw [System.UnauthorizedAccessException]::new($sessionEnded) }
			if ($response.Status -ge 300) {
				$message = Get-GlowMessage $response.Text
				$failure = "ediProd could not return $($request.What) (HTTP $($response.Status))$(if ($message) { ": $message" } else { '.' })"
			} elseif ($request.Raw) {
				$data = $response.Text
			} elseif (-not [string]::IsNullOrWhiteSpace($response.Text)) {
				$data = ConvertFrom-Json -InputObject $response.Text -Depth 64 -NoEnumerate -DateKind String
			}
		} catch [System.UnauthorizedAccessException] {
			throw
		} catch {
			$failure = "ediProd could not return $($request.What): $($_.Exception.Message)"
		}
		[pscustomobject]@{ Request = $request; Data = $data; Error = $failure }
	}
}

# Closes a download once. After a failure, its file goes too.
function Close-GlowDownload {
	param([object]$Download, [switch]$Failed)
	if (-not $Download.Closed) {
		$Download.Closed = $true
		if ($Download.Cancel) { try { $Download.Cancel.Cancel() } catch { } }
		$response = if ($Download.Response) { $Download.Response } elseif ($Download.Send.IsCompletedSuccessfully) { $Download.Send.Result }
		# Each resource closes on its own, so that one failure does not keep the others open.
		foreach ($resource in @($Download.Target, $Download.Source, $response, $Download.Request, $Download.Cancel)) {
			if ($resource) { try { $resource.Dispose() } catch { } }
		}
	}
	if ($Failed -and $Download.Target) { Remove-Item -LiteralPath $Download.Item.File -Force -ErrorAction SilentlyContinue }
}

# The reason why a task did not complete. A timeout cancels the task, which then has no exception.
function Get-TaskFailure {
	param([System.Threading.Tasks.Task]$Task)
	if ($Task.IsCanceled) { return 'the request timed out, or it was canceled.' }
	Get-InnermostMessage $Task.Exception
}

# Moves a download one step on. When its answer has started, the download reads the answer in parts and writes each
# part to the file; when no part arrives for $downloadIdleSeconds, the download stops, because the timeout of the
# client covers only the start of the answer. Returns $true when the download has ended; a failure ends it with Error.
function Step-GlowDownload {
	param([object]$Download)
	$item = $Download.Item
	try {
		if (-not $Download.Read) {
			if (-not $Download.Send.IsCompleted) { return $false }
			if (-not $Download.Send.IsCompletedSuccessfully) { throw "ediProd did not return $($item.What): $(Get-TaskFailure $Download.Send)" }
			$Download.Response = $Download.Send.Result
			$status = [int]$Download.Response.StatusCode
			if ($status -eq 401) { throw [System.UnauthorizedAccessException]::new($sessionEnded) }
			$Download.Cancel = [System.Threading.CancellationTokenSource]::new()
			if ($status -ge 300) {
				# The reason of the failure is read for a short time only.
				$Download.Cancel.CancelAfter([timespan]::FromSeconds(15))
				$text = $Download.Response.Content.ReadAsStringAsync($Download.Cancel.Token)
				while (-not $text.IsCompleted) { [void][System.Threading.Tasks.Task]::WaitAny([System.Threading.Tasks.Task[]]@($text), 200) }
				$message = if ($text.IsCompletedSuccessfully) { Get-GlowMessage $text.Result }
				throw "ediProd could not return $($item.What) (HTTP $status)$(if ($message) { ": $message" } else { '.' })"
			}
			try {
				$Download.Source = $Download.Response.Content.ReadAsStream()
				$Download.Target = [IO.File]::Create($item.File)
			} catch {
				throw "The download of $($item.What) failed: $(Get-InnermostMessage $_.Exception)"
			}
			$Download.Buffer = [byte[]]::new(81920)
			$Download.Read = $Download.Source.ReadAsync($Download.Buffer, 0, $Download.Buffer.Length, $Download.Cancel.Token)
			$Download.LastPart = [datetime]::UtcNow
		}
		# The parts that have arrived are written at once, up to a limit, so that Ctrl+C stays responsive.
		for ($parts = 0; $Download.Read.IsCompleted -and $parts -lt 64; $parts++) {
			if (-not $Download.Read.IsCompletedSuccessfully) { throw "The download of $($item.What) failed: $(Get-TaskFailure $Download.Read)" }
			$count = $Download.Read.Result
			if ($count -eq 0) {
				# The file closes first: a failure to write its last data fails the download.
				try {
					$Download.Target.Dispose()
				} catch {
					throw "The download of $($item.What) failed: $(Get-InnermostMessage $_.Exception)"
				}
				Close-GlowDownload $Download
				$item.Error = $null
				return $true
			}
			try {
				$Download.Target.Write($Download.Buffer, 0, $count)
			} catch {
				throw "The download of $($item.What) failed: $(Get-InnermostMessage $_.Exception)"
			}
			$Download.LastPart = [datetime]::UtcNow
			$Download.Read = $Download.Source.ReadAsync($Download.Buffer, 0, $Download.Buffer.Length, $Download.Cancel.Token)
		}
		if (-not $Download.Read.IsCompleted -and ([datetime]::UtcNow - $Download.LastPart).TotalSeconds -ge $downloadIdleSeconds) {
			throw "The download of $($item.What) failed: ediProd sent no data for $downloadIdleSeconds seconds."
		}
		$false
	} catch [System.UnauthorizedAccessException] {
		Close-GlowDownload $Download -Failed
		throw
	} catch {
		Close-GlowDownload $Download -Failed
		$item.Error = $_.Exception.Message
		$true
	}
}

# Downloads files from ediProd, 8 at a time. Each item has Path, File, and What; Error gets the reason of a failure.
# Each file is written as soon as its answer starts, so that no answer waits unread while a large file arrives.
function Invoke-GlowDownloads {
	param([object]$Session, [object[]]$Items)
	$queue = [System.Collections.Generic.Queue[object]]::new()
	foreach ($item in $Items) { $queue.Enqueue($item) }
	$active = [System.Collections.Generic.List[object]]::new()
	try {
		while ($queue.Count -or $active.Count) {
			while ($active.Count -lt 8 -and $queue.Count) {
				$item = $queue.Dequeue()
				$request = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::Get, "$paveGlowBaseUrl$($item.Path)")
				[void]$request.Headers.TryAddWithoutValidation('Cookie', $Session.Cookie)
				# The answer is read as a stream, so that a large file does not stay in memory.
				$send = $Session.Client.SendAsync($request, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead)
				$active.Add([pscustomobject]@{
					Item = $item; Request = $request; Send = $send; Response = $null; Cancel = $null
					Source = $null; Target = $null; Buffer = $null; Read = $null; LastPart = $null; Closed = $false
				})
			}
			# Short waits keep Ctrl+C responsive.
			[void][System.Threading.Tasks.Task]::WaitAny([System.Threading.Tasks.Task[]]@($active | ForEach-Object { $_.Read ?? $_.Send }), 200)
			foreach ($download in @($active)) {
				if (Step-GlowDownload $download) { [void]$active.Remove($download) }
			}
		}
	} finally {
		# After an ended session or Ctrl+C, the downloads that did not end are closed, and their files go.
		foreach ($download in $active) { Close-GlowDownload $download -Failed }
	}
}

# ---- Jobs ----

# A job of ediProd. Pk is the key of its row in its OData set. EntityId is its key in PAVE, which its tasks, its
# workflows, and its PAVE job use: the same key for a work item and a project, and the key of the PAVE incident for an
# incident. LinkId is the key of its ediProd link.
function New-Job {
	param([string]$Kind, [string]$Number, [string]$Title)
	[pscustomobject]@{
		Kind = $Kind; Source = $jobSources[$Kind]; Number = $Number; Title = $Title; Pk = $null; EntityId = $null; LinkId = $null
		Fields = [ordered]@{}; StatusName = $null; Relation = $null; PaveJobId = $null; PaveJobError = $null
		RawDescription = $null; Description = $null; DescriptionError = $null; Docs = @(); DocsError = $null
		LookupError = $null; Folder = $null; Saved = $true; Notes = @(); Messages = @(); ConversationError = $null
		TaskNotes = @(); TaskNotesError = $null; TaskNotesRead = $false
		Tasks = @(); PaveTasks = $null; WorkflowsRead = $false; Workflows = @(); JobWorkflow = $null; WorkflowLinks = @()
		OtherWorkflows = @(); WorkflowErrors = @(); StaffSeen = @{}; Staff = @(); StaffError = $null
	}
}

function Get-ODataSelect {
	param([object]$Source)
	(@($Source.KeyColumn, $Source.NumberColumn, $Source.TitleColumn) + @($Source.Columns.Keys) + @($Source.DescriptionColumn | Where-Object { $_ })) -join ','
}

# The time of an ediProd text, or $null when the text is not a time.
function ConvertTo-Time {
	param([string]$Text)
	$time = [datetimeoffset]::MinValue
	if ([datetimeoffset]::TryParse($Text, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$time)) { $time }
}

# Fills a job from its row of the OData set.
function Set-JobRow {
	param([object]$Job, [object]$Row)
	$source = $Job.Source
	$key = [string]$Row.($source.KeyColumn)
	if ($key -notmatch "^$paveGuidPattern$") {
		$Job.LookupError = "ediProd returned no valid key for $($source.Name) $($Job.Number)."
		return
	}
	$Job.Pk = $key.ToLowerInvariant()
	$Job.Number = (ConvertTo-PaveText $Row.($source.NumberColumn)) ?? $Job.Number
	$Job.Title = (ConvertTo-PaveText $Row.($source.TitleColumn)) ?? $Job.Title
	foreach ($column in $source.Columns.Keys) {
		$value = ConvertTo-PaveText $Row.$column
		if ($value) { $Job.Fields[$source.Columns[$column]] = $value }
	}
	# The PAVE state that the related items gave comes after the fields of the row, as for the job of the command line.
	if ($Job.Fields.Contains('PAVE state')) {
		$state = $Job.Fields['PAVE state']
		$Job.Fields.Remove('PAVE state')
		$Job.Fields['PAVE state'] = $state
	}
	# The link of an incident uses the key of its PAVE incident, which the related items or Read-IncidentEntity give.
	if ($Job.Kind -ne 'CS') { $Job.LinkId = $Job.Pk; $Job.EntityId = $Job.Pk }
	# Convert-JobTexts converts the description later, with the texts of the other jobs.
	if ($source.DescriptionColumn) { $Job.RawDescription = [string]$Row.($source.DescriptionColumn) }
	# A note without text keeps it as RTF, which Read-NoteTexts reads. ediProd leaves out the zeros at the end of a
	# fraction of a second, so the notes sort by their times, not by the text of the times.
	$Job.Notes = @(@(foreach ($note in @($Row.Notes | Where-Object { $_ })) {
		$text = [string]$note.ST_NoteText
		[pscustomobject]@{
			Pk = ([string]$note.ST_PK).ToLowerInvariant(); Title = (ConvertTo-PaveText $note.ST_Description) ?? 'Note'
			By = ConvertTo-PaveText $note.ST_SystemCreateUser; Added = [string]$note.ST_SystemCreateTimeUtc
			Text = $(if ($text.Trim()) { $text }); Rtf = $null; Markdown = $null; Error = $null
		}
	}) | Sort-Object -Stable { (ConvertTo-Time $_.Added) ?? [datetimeoffset]::MinValue }, Added)
}

# The answer of PAVE for the job with this key, such as the key of the PAVE incident in the link of an incident: its
# code (the number of the job) and its status. $null when PAVE has no job with the key (HTTP 404 or 422); another
# failure, such as HTTP 503, throws, so that the run does not report a job that exists as missing.
function Get-PaveJob {
	param([object]$Session, [string]$Key)
	try {
		Invoke-Glow $Session 'GET' "/PAVE/jobs/$Key/by-entity-id" -What "the PAVE job $Key"
	} catch [System.UnauthorizedAccessException] {
		throw
	} catch {
		if ($_.Exception.Message -match '\(HTTP (?:404|422)\)') { return $null }
		throw
	}
}

# Gives an incident the key of its PAVE incident: its tasks, its PAVE job, and its ediProd link use this key, not the
# key of its row. ediProd has no PAVE incident for an incident that is not approved (NEW): it answers HTTP 422,
# "Incident not found." The PAVE incident gives its state, such as Working or Closed: it is no name of the status code of
# the incident (an incident with the code CSV can be Open or Working), so it becomes the field 'PAVE state', and the
# status keeps its code, as ediProd shows it. KnownKey, the key of the link of the incident, stands in when the PAVE
# incident does not answer.
function Read-IncidentEntity {
	param([object]$Session, [object]$Job, [string]$KnownKey)
	$message = $null
	# An answer that the incident is not there: HTTP 404 or 422, or an answer without the key of the PAVE incident. Another
	# failure, such as HTTP 503 or no answer, keeps its own message, so that a new run can be tried.
	$notFound = $false
	try {
		$data = Invoke-Glow $Session 'GET' "/PAVE/incidents/incident-request/$($Job.Pk)" -What "the PAVE incident of $($Job.Number)"
		$id = ConvertTo-Key $data.incidentId
		if ($id) {
			$Job.EntityId = $id
			$Job.LinkId = $id
			$state = ConvertTo-PaveText $data.status
			if ($state) { $Job.Fields['PAVE state'] = $state }
			return
		}
		$message = "ediProd returned no key of the PAVE incident of $($Job.Number)."
		$notFound = $true
	} catch [System.UnauthorizedAccessException] {
		throw
	} catch {
		$message = $_.Exception.Message
		$notFound = $message -match '\(HTTP (?:404|422)\)'
	}
	if ($KnownKey) {
		$Job.EntityId = $KnownKey
		$Job.LinkId = $KnownKey
		return
	}
	# Only an incident that is not approved and that PAVE does not have gets the hint.
	$Job.PaveJobError = if ($notFound -and $Job.Fields['Status'] -eq 'NEW') { "$message ediProd has no PAVE incident for an incident that is not approved." } else { $message }
}

# Reads the job of the command line from its OData set, by its number or by a key. A key without a link can be the key
# of a work item or of a project, the key of the PAVE incident of an incident, or the key of its row: the kinds come in
# this order until one has the key.
function Read-RootJob {
	param([object]$Session, [object]$Target)
	# The number that PAVE gives for the key, when ediProd then shows no row of it.
	$paveNumber = $null
	foreach ($kind in $(if ($Target.Kind) { @($Target.Kind) } else { @('WI', 'PRJ', 'CS') })) {
		$source = $jobSources[$kind]
		$number = $Target.Number
		# The key of the link of an incident is the key of its PAVE incident, whose PAVE job gives the number. A key that
		# PAVE does not know can be the key of the row of an incident.
		$pave = $null
		if (-not $number -and $kind -eq 'CS') {
			$pave = Get-PaveJob $Session $Target.Key
			$found = ([string]$pave.code).Trim().ToUpperInvariant()
			if ($found -match '^CS\d+$') { $number = $found; $paveNumber = $found } else { $pave = $null }
		}
		$filter = if ($number) { "$($source.NumberColumn) eq '$number'" } else { "$($source.KeyColumn) eq $($Target.Key)" }
		$query = "`$filter=$([uri]::EscapeDataString($filter))&`$select=$(Get-ODataSelect $source)&`$expand=$([uri]::EscapeDataString($notesExpand))&`$top=1"
		$data = Invoke-Glow $Session 'GET' "$($source.Set)?$query" -What "the $($source.Name)"
		$row = @($data.value | Where-Object { $_ }) | Select-Object -First 1
		if (-not $row) { continue }
		$job = New-Job $kind $number $null
		Set-JobRow $job $row
		if (-not $job.Pk) { throw $job.LookupError }
		if ($kind -eq 'CS') {
			if ($pave) { Read-IncidentEntity $Session $job $Target.Key } else { Read-IncidentEntity $Session $job }
		}
		return $job
	}
	if ($Target.Number) { throw "ediProd has no $($jobSources[$Target.Kind].Name) $($Target.Number) that it can show." }
	if ($paveNumber) { throw "ediProd has no incident $paveNumber that it can show. PAVE gives this number for the key $($Target.Key)." }
	$names = if ($Target.Kind) { $jobSources[$Target.Kind].Name } else { 'work item, project, or incident' }
	# The link of an incident finds the incident through its PAVE job: without it, only the number of the incident helps.
	$hint = if ($Target.Kind -eq 'CS') { ' PAVE has no job of an incident with this key: give the number of the incident, such as CS01234567.' }
	throw "ediProd has no $names with the key $($Target.Key).$hint"
}

function ConvertTo-EDocs {
	param([object]$Data)
	$docs = foreach ($row in @($Data | Where-Object { $_ })) {
		if ($row.IsDeleted -eq $true -or [string]$row.Id -notmatch "^$paveGuidPattern$") { continue }
		$extension = ([string]$row.DataType).Trim().ToLowerInvariant()
		[pscustomobject]@{
			Id = ([string]$row.Id).ToLowerInvariant()
			FileName = (ConvertTo-PaveText $row.FileName) ?? 'document'
			Extension = $(if ($extension -match '^[a-z0-9]{1,10}$') { $extension } else { '' })
			TypeCode = ConvertTo-PaveText $row.DocumentTypeCode
			TypeName = ConvertTo-PaveText $row.DocumentTypeDescription
			Description = ConvertTo-PaveText $row.Description
			Added = [string]($row.DateAdded ?? $row.LastEditDate)
			By = ConvertTo-PaveText $row.CreatingUser
			File = $null
			Error = $null
			TextFile = $null
			TextError = $null
		}
	}
	@($docs | Sort-Object Added, FileName)
}

# Reads the description, the eDoc list, and with -PaveJob the PAVE job of each job that has a key.
function Read-JobContent {
	param([object]$Session, [object[]]$Jobs, [switch]$PaveJob)
	$requests = [System.Collections.Generic.List[object]]::new()
	foreach ($job in @($Jobs | Where-Object Pk)) {
		if ($job.Source.Details) { $requests.Add((New-Request ($job.Source.Details -f $job.Pk) "the description of $($job.Number)" $job 'description')) }
		$requests.Add((New-Request "/api/documents/eDocs/$($job.Source.JobType)/$($job.Pk)/details?includeDeleted=false" "the eDoc list of $($job.Number)" $job 'edocs'))
		if ($PaveJob -and $job.EntityId) { $requests.Add((New-Request "/PAVE/jobs/$($job.EntityId)/by-entity-id" "the PAVE job of $($job.Number)" $job 'pave')) }
		elseif ($PaveJob -and -not $job.PaveJobError) { $job.PaveJobError = "ediProd has no PAVE key for $($job.Number)." }
		# A project gets the name of its status code from the status list of PAVE. The PAVE job gives the status of the
		# header of the job, which is not the status of the project. A work item has the names of its status codes.
		if ($PaveJob -and $job.Kind -eq 'PRJ' -and -not $job.StatusName -and $job.Fields['Status']) {
			$requests.Add((New-Request '/pave/projects/status/lookup-list' 'the status names of the projects' $job 'projectStatus'))
		}
	}
	foreach ($result in @(Invoke-GlowBatch $Session $requests.ToArray())) {
		$job = $result.Request.Job
		switch ($result.Request.Part) {
			'description' {
				if ($result.Error) { $job.DescriptionError = $result.Error } else { $job.RawDescription = [string]$result.Data.content }
			}
			'edocs' {
				if ($result.Error) { $job.DocsError = $result.Error } else { $job.Docs = @(ConvertTo-EDocs $result.Data) }
			}
			'pave' {
				$id = [string]$result.Data.jobId
				if ($result.Error) { $job.PaveJobError = $result.Error }
				elseif ($id -match "^$paveGuidPattern$") { $job.PaveJobId = $id.ToLowerInvariant() }
				else { $job.PaveJobError = "ediProd has no PAVE job for $($job.Number)." }
			}
			'projectStatus' {
				# Without the list, the status shows its code only: that is no problem.
				$code = $job.Fields['Status']
				$match = @($result.Data | Where-Object { $_ -and [string]$_.code -eq $code }) | Select-Object -First 1
				if ($match) { $job.StatusName = ConvertTo-PaveText $match.name }
			}
		}
	}
}

# Reads the related items of the PAVE job of the job. Work items, incidents, and projects become jobs.
function Read-RelatedItems {
	param([object]$Session, [object]$Root)
	$items = [System.Collections.Generic.List[object]]::new()
	$errors = [System.Collections.Generic.List[string]]::new()
	if (-not $Root.PaveJobId) {
		$errors.Add("The related items are unknown: $($Root.PaveJobError)")
		return [pscustomobject]@{ Items = $items; Errors = $errors }
	}
	$requests = @(foreach ($name in $relatedKinds.Keys) { New-Request "/PAVE/jobs/$($Root.PaveJobId)/related-items/$name" "the related $name" $null $name })
	foreach ($result in @(Invoke-GlowBatch $Session $requests)) {
		if ($result.Error) {
			$errors.Add($result.Error)
			continue
		}
		$kind = $relatedKinds[$result.Request.Part]
		foreach ($row in @($result.Data | Where-Object { $_ })) {
			if ($kind -eq 'Issue') {
				$items.Add([pscustomobject]@{ Kind = $kind; Number = ConvertTo-PaveText $row.issueNumber; Title = ConvertTo-PaveText $row.issueMessage; LinkId = $null })
				continue
			}
			if ($kind -eq 'Diagram') {
				$id = [string]$row.diagramId
				$items.Add([pscustomobject]@{ Kind = $kind; Number = $null; Title = ConvertTo-PaveText $row.name; LinkId = $(if ($id -match "^$paveGuidPattern$") { $id.ToLowerInvariant() }) })
				continue
			}
			$number = ([string]$row.number).Trim().ToUpperInvariant()
			if ($number -notmatch "^$kind\d+$" -or $number -eq $Root.Number) { continue }
			$relation = ConvertTo-PaveText $row.relationType
			$job = $items | Where-Object { $_.Kind -eq $kind -and $_.Number -eq $number } | Select-Object -First 1
			if ($job) {
				if ($relation -and @($job.Relation -split ', ') -notcontains $relation) { $job.Relation = @($job.Relation, $relation | Where-Object { $_ }) -join ', ' }
				continue
			}
			$job = New-Job $kind $number (ConvertTo-PaveText $row.summary)
			# For an incident, PAVE gives the state of its PAVE incident, not the name of its status code.
			$state = ConvertTo-PaveText $row.status.name
			if ($kind -eq 'CS') { if ($state) { $job.Fields['PAVE state'] = $state } } else { $job.StatusName = $state }
			$job.Relation = $relation
			# The link of a job that is not saved comes from here too. A saved work item or project gets it again from its
			# row; an incident keeps this one.
			$linkId = [string]$(switch ($kind) { 'WI' { $row.workItemId } 'CS' { $row.incidentId } 'PRJ' { $row.projectId } })
			if ($linkId -match "^$paveGuidPattern$") { $job.LinkId = $linkId.ToLowerInvariant() }
			$items.Add($job)
		}
	}
	[pscustomobject]@{ Items = $items; Errors = $errors }
}

# Finds the related jobs, with their notes, in their OData sets, 20 in one query, and reads their descriptions and
# eDoc lists.
function Read-RelatedJobs {
	param([object]$Session, [object[]]$Jobs)
	$requests = [System.Collections.Generic.List[object]]::new()
	foreach ($kind in 'WI', 'CS', 'PRJ') {
		$source = $jobSources[$kind]
		$group = @($Jobs | Where-Object Kind -EQ $kind)
		for ($offset = 0; $offset -lt $group.Count; $offset += 20) {
			$batch = @($group[$offset..([Math]::Min($offset + 20, $group.Count) - 1)])
			$filter = @($batch | ForEach-Object { "$($source.NumberColumn) eq '$($_.Number)'" }) -join ' or '
			$query = "`$filter=$([uri]::EscapeDataString($filter))&`$select=$(Get-ODataSelect $source)&`$expand=$([uri]::EscapeDataString($notesExpand))&`$top=$($batch.Count)"
			$requests.Add((New-Request "$($source.Set)?$query" "the related $($source.Name)s" $null $kind $batch))
		}
	}
	foreach ($result in @(Invoke-GlowBatch $Session $requests.ToArray())) {
		$batch = $result.Request.Batch
		if ($result.Error) {
			foreach ($job in $batch) { $job.LookupError = $result.Error }
			continue
		}
		$source = $jobSources[$result.Request.Part]
		foreach ($row in @($result.Data.value | Where-Object { $_ })) {
			$job = $batch | Where-Object { $_.Number -eq ([string]$row.($source.NumberColumn)).Trim() } | Select-Object -First 1
			if ($job -and -not $job.Pk) { Set-JobRow $job $row }
		}
		foreach ($job in $batch) {
			if (-not $job.Pk -and -not $job.LookupError) { $job.LookupError = "ediProd has no $($source.Name) $($job.Number) that it can show." }
		}
	}
	Read-JobContent $Session $Jobs
}

# Reads the RTF text of each note that has no other text.
function Read-NoteTexts {
	param([object]$Session, [object[]]$Jobs)
	$requests = @(foreach ($job in @($Jobs | Where-Object Pk)) {
		foreach ($note in @($job.Notes | Where-Object { -not $_.Text })) {
			if ($note.Pk -notmatch "^$paveGuidPattern$") {
				$note.Error = 'ediProd returned no valid key for the note.'
				continue
			}
			New-Request ($job.Source.NoteData -f $note.Pk) "the text of the note '$($note.Title)' of $($job.Number)" $job 'note' -Item $note -Raw
		}
	})
	foreach ($result in @(Invoke-GlowBatch $Session $requests)) {
		if ($result.Error) { $result.Request.Item.Error = $result.Error } else { $result.Request.Item.Rtf = [string]$result.Data }
	}
}

# Reads the tasks of the workflows of a job and their notes: DAT writes the links of the pull requests there, for example.
# The job keeps all tasks, with the PAVE rows that Read-Workflows read, and the tasks with notes, the oldest completed task
# first; Convert-JobTexts converts their HTML. Only a task that PAVE does not show without notes gets a request for them.
function Read-TaskNotes {
	param([object]$Session, [object]$Job)
	$Job.TaskNotesRead = $true
	if (-not $Job.EntityId) {
		$Job.TaskNotesError = "The tasks of $($Job.Number) are unknown: $($Job.PaveJobError)"
		return
	}
	$tasks = [System.Collections.Generic.List[object]]::new()
	$seen = [System.Collections.Generic.HashSet[string]]::new()
	$filter = [uri]::EscapeDataString("P9_ParentID eq $($Job.EntityId)")
	$select = 'P9_PK,P9_Type,P9_Status,P9_Description,P9_CompletedTimeUtc,P9_FH_ProcessHeader,P9_Sequence,P9_GS_NKAssignedStaffMember,P9_SystemCreateTimeUtc,P9_SystemCreateUser'
	$skip = 0
	for ($page = 0; $page -lt $taskPageLimit; $page++) {
		$path = "/odata/BufferManagement/BMWorkflowTasks?`$filter=$filter&`$select=$select&`$orderby=P9_PK&`$skip=$skip&`$top=$taskPageSize"
		try {
			$data = Invoke-Glow $Session 'GET' $path -What "the tasks of $($Job.Number)"
		} catch [System.UnauthorizedAccessException] {
			throw
		} catch {
			# The notes of the tasks of the pages before are still read.
			$Job.TaskNotesError = if ($tasks.Count) { "$($_.Exception.Message) The file has the notes of the first $($tasks.Count) tasks only." } else { $_.Exception.Message }
			break
		}
		$rows = @($data.value | Where-Object { $_ })
		$skip += $rows.Count
		$added = 0
		foreach ($row in $rows) {
			$key = ([string]$row.P9_PK).ToLowerInvariant()
			if ($key -notmatch "^$paveGuidPattern$" -or -not $seen.Add($key)) { continue }
			$added++
			$workflow = [string]$row.P9_FH_ProcessHeader
			$tasks.Add([pscustomobject]@{
				Pk = $key; Type = ConvertTo-PaveText $row.P9_Type; Status = ConvertTo-PaveText $row.P9_Status
				Title = ConvertTo-PaveText $row.P9_Description; Completed = [string]$row.P9_CompletedTimeUtc
				Workflow = $(if ($workflow -match "^$paveGuidPattern$") { $workflow.ToLowerInvariant() }); Sequence = $row.P9_Sequence
				Assignee = ConvertTo-PaveText $row.P9_GS_NKAssignedStaffMember; Created = [string]$row.P9_SystemCreateTimeUtc
				CreatedBy = ConvertTo-PaveText $row.P9_SystemCreateUser; Pave = $null; Anchor = $null
				Html = $null; Markdown = $null; Error = $null
			})
		}
		# A server that gives fewer tasks than asked for gives the address of the next page.
		if (-not $rows.Count -or ($rows.Count -lt $taskPageSize -and -not $data.'@odata.nextLink')) { break }
		# A server that does not skip gives the same page again: more tasks can exist.
		if (-not $added) {
			$Job.TaskNotesError = "ediProd gave the same tasks of $($Job.Number) again; the file can lack the notes of some tasks."
			break
		}
		if ($page -eq $taskPageLimit - 1) {
			# Only a task after the last page makes the list incomplete.
			$path = "/odata/BufferManagement/BMWorkflowTasks?`$filter=$filter&`$select=P9_PK&`$orderby=P9_PK&`$skip=$skip&`$top=1"
			$next = try { @((Invoke-Glow $Session 'GET' $path -What "the tasks of $($Job.Number)").value | Where-Object { $_ -and -not $seen.Contains(([string]$_.P9_PK).ToLowerInvariant()) }) } catch [System.UnauthorizedAccessException] { throw } catch { @() }
			if ($next.Count) { $Job.TaskNotesError = "ediProd gives more than $($tasks.Count) tasks for $($Job.Number); the file has the notes of the first ones." }
		}
	}
	# The PAVE rows of the workflows add their names, estimates, and durations; a task that only PAVE gives, after a page
	# that failed, is in the list too.
	if ($Job.PaveTasks) {
		foreach ($task in $tasks) { $task.Pave = $Job.PaveTasks[$task.Pk] }
		foreach ($key in @($Job.PaveTasks.Keys | Sort-Object)) {
			if ($seen.Contains($key)) { continue }
			$row = $Job.PaveTasks[$key]
			$tasks.Add([pscustomobject]@{
				Pk = $key; Type = $row.Type; Status = $row.Status; Title = $row.Description; Completed = $null
				Workflow = $row.Workflow; Sequence = $row.Sequence; Assignee = $row.Assignee; Created = $null; CreatedBy = $null
				Pave = $row; Anchor = $null; Html = $null; Markdown = $null; Error = $null
			})
		}
	}
	$Job.Tasks = @($tasks)
	$requests = @(foreach ($task in @($tasks | Where-Object { -not $_.Pave -or $_.Pave.HasNotes -ne $false })) { New-Request "/cw1api/pave/tasks/$($task.Pk)/notes" "the notes of the task $($task.Type) of $($Job.Number)" $Job 'taskNotes' -Item $task })
	foreach ($result in @(Invoke-GlowBatch $Session $requests)) {
		if ($result.Error) { $result.Request.Item.Error = $result.Error } else { $result.Request.Item.Html = [string]$result.Data.content }
	}
	$Job.TaskNotes = @($tasks | Where-Object { $_.Error -or ($_.Html -and (ConvertFrom-PaveNotesHtml $_.Html).Trim()) } |
		Sort-Object -Stable { if (ConvertTo-Time $_.Completed) { 0 } else { 1 } }, { (ConvertTo-Time $_.Completed) ?? [datetimeoffset]::MaxValue }, Type)
}

# ---- Workflows ----

# The name of a staff member or a capability of PAVE without the code that it adds, as in "Ann Lee (ALE)".
function Get-PaveName {
	param([object]$Value)
	$name = ConvertTo-PaveText $Value.displayName
	$code = ConvertTo-PaveText $Value.code
	if ($name -and $code -and $name.EndsWith(" ($code)")) { $name = $name.Substring(0, $name.Length - $code.Length - 3).Trim() }
	$name
}

function ConvertTo-Key {
	param([object]$Value)
	$text = [string]$Value
	if ($text -match "^$paveGuidPattern$") { $text.ToLowerInvariant() }
}

# Keeps the name and the key of a staff member that PAVE gives, for the people of the job.
function Add-SeenStaff {
	param([object]$Job, [object]$Staff)
	$code = ConvertTo-PaveText $Staff.code
	if (-not $code -or $Job.StaffSeen.ContainsKey($code)) { return }
	$Job.StaffSeen[$code] = [pscustomobject]@{ Name = Get-PaveName $Staff; Key = ConvertTo-Key $Staff.staffId }
}

# A task of the PAVE list of a workflow.
function ConvertTo-PaveTask {
	param([object]$Row, [string]$Workflow)
	[pscustomobject]@{
		Workflow = $Workflow; Sequence = $Row.sequence; Description = ConvertTo-PaveText $Row.description
		Type = ConvertTo-PaveText $Row.type.code; TypeName = ConvertTo-PaveText $Row.type.description
		Status = ConvertTo-PaveText $Row.taskStatus; StatusName = ConvertTo-PaveText $Row.status
		Assignee = ConvertTo-PaveText $Row.staff.code; AssigneeName = $(if ($Row.staff) { Get-PaveName $Row.staff }); AssigneeKey = ConvertTo-Key $Row.staff.staffId
		Capability = ConvertTo-PaveText $Row.capability.code; CapabilityName = $(if ($Row.capability) { Get-PaveName $Row.capability })
		Low = $Row.lowEstimateInMinutes; Standard = $Row.standardEstimateInMinutes; High = $Row.highEstimateInMinutes; Factor = $Row.estimateFactor
		Actual = $Row.actualDurationInMinutes; Startable = $Row.startable; HasNotes = $Row.hasNotes
	}
}

# A workflow of the links: one of the job, or of another job, with what the links tell about it.
function Add-LinkedWorkflow {
	param([hashtable]$Nodes, [object]$Row)
	$key = ConvertTo-Key $Row.workflowId
	if (-not $key) { return $null }
	$depth = if ($null -ne $Row.depth) { [int]$Row.depth }
	$node = $Nodes[$key]
	if (-not $node) {
		$node = [pscustomobject]@{
			Pk = $key; Job = ConvertTo-PaveText $Row.code; JobTitle = ConvertTo-PaveText $Row.title; StatusText = ConvertTo-PaveText $Row.status
			ParentId = ConvertTo-Key $Row.parentId; ParentType = ConvertTo-PaveText $Row.parentType; Depth = $depth
			Title = $null; Board = $null; IsJob = $null; Direct = $false; DetailError = $null
		}
		$Nodes[$key] = $node
	} elseif ($null -ne $depth -and ($null -eq $node.Depth -or $depth -lt $node.Depth)) {
		$node.Depth = $depth
	}
	$node
}

# A link from a workflow to the workflow that waits for it. A type that a later answer gives fills the type of a known link.
function Add-WorkflowLink {
	param([System.Collections.Specialized.OrderedDictionary]$Links, [string]$From, [string]$To, [string]$Type)
	if (-not $From -or -not $To -or $From -eq $To) { return }
	$link = $Links["$From|$To"]
	if ($link) {
		if ($Type -and -not $link.Type) { $link.Type = $Type }
		return
	}
	$Links["$From|$To"] = [pscustomobject]@{ From = $From; To = $To; Type = $(if ($Type) { $Type }) }
}

# The workflows in the order of their links, the prerequisites first; the order of creation decides the rest, and a cycle
# keeps the order of creation.
function Get-WorkflowOrder {
	param([object[]]$Workflows, [object[]]$Links)
	$keys = @($Workflows | ForEach-Object Pk)
	$waits = @{}
	foreach ($key in $keys) { $waits[$key] = [System.Collections.Generic.HashSet[string]]::new() }
	foreach ($link in $Links) { if ($waits.ContainsKey($link.To) -and $waits.ContainsKey($link.From)) { [void]$waits[$link.To].Add($link.From) } }
	$done = [System.Collections.Generic.HashSet[string]]::new()
	$sorted = [System.Collections.Generic.List[object]]::new()
	while ($sorted.Count -lt $Workflows.Count) {
		$next = $Workflows | Where-Object { -not $done.Contains($_.Pk) -and -not @($waits[$_.Pk] | Where-Object { -not $done.Contains($_) }).Count } | Select-Object -First 1
		if (-not $next) { $next = $Workflows | Where-Object { -not $done.Contains($_.Pk) } | Select-Object -First 1 }
		[void]$done.Add($next.Pk)
		$sorted.Add($next)
	}
	@($sorted)
}

# The workflows of the PAVE job of a job, each with Key and Name, in the sequence of PAVE, for a job whose workflows are
# not in BMWorkflows, such as an incident. PAVE gives also the workflows without tasks. The header of the job, its PAVE
# job, is not one of them. A failure adds its reason to Errors.
function Read-PaveWorkflows {
	param([object]$Session, [object]$Job, [System.Collections.Generic.List[string]]$Errors)
	try {
		# Invoke-Glow gives a JSON array as one object: the variable gives its items to the pipeline.
		$data = Invoke-Glow $Session 'GET' "/cw1api/pave/workflows/$($Job.PaveJobId)/children/select-list" -What "the workflows of $($Job.Number)"
	} catch [System.UnauthorizedAccessException] {
		throw
	} catch {
		$Errors.Add($_.Exception.Message)
		return @()
	}
	$sequence = { $value = 0; if ([int]::TryParse([string]$_.sequence, [ref]$value)) { $value } else { [int]::MaxValue } }
	$seen = [System.Collections.Generic.HashSet[string]]::new()
	@(foreach ($item in @($data | Where-Object { $_ } | Sort-Object -Stable $sequence)) {
		$key = ConvertTo-Key $item.workflowId
		if (-not $key -or $key -eq $Job.PaveJobId -or -not $seen.Add($key)) { continue }
		[pscustomobject]@{ Key = $key; Name = ConvertTo-PaveText $item.workflowName }
	})
}

# Reads the workflows of a job: their rows, their PAVE details and task lists, and the links of their trees. The job keeps
# its workflows in the order of their links, its job workflow (the header of the job, which links to other jobs), the links
# that touch them, the workflows at the other end of these links and after them, and the PAVE rows of the tasks by their
# keys, for Read-TaskNotes.
function Read-Workflows {
	param([object]$Session, [object]$Job)
	$Job.WorkflowsRead = $true
	if (-not $Job.EntityId) {
		$Job.WorkflowErrors = @("The workflows of $($Job.Number) are unknown: $($Job.PaveJobError)")
		return
	}
	$errors = [System.Collections.Generic.List[string]]::new()
	$filter = [uri]::EscapeDataString("FH_ParentId eq $($Job.EntityId)")
	$select = 'FH_PK,FH_Category,FH_Status,FH_IsActive,FH_IsStandby,FH_FH_ParentHeader,FH_SystemCreateTimeUtc,FH_SystemCreateUser,FH_ReleaseDateTime,FH_AgreedDeliveryDate,FH_DoNotStartBeforeDate,FH_PlannedDurationInMinutes'
	$expand = [uri]::EscapeDataString('ReleaseGroup($select=GG_Code,GG_Desc)')
	$order = [uri]::EscapeDataString('FH_SystemCreateTimeUtc,FH_PK')
	# The OData set of the workflows has no workflow of an incident: PAVE lists the workflows of its PAVE job and gives
	# their details.
	$requests = @(if (-not $Job.Source.PaveWorkflows) {
		New-Request "/odata/BufferManagement/BMWorkflows?`$filter=$filter&`$select=$select&`$expand=$expand&`$orderby=$order&`$top=$workflowPageSize" "the workflows of $($Job.Number)" $Job 'workflows'
		New-Request "/odata/BufferManagement/ProcessHeaders?`$filter=$filter&`$select=FH_PK,FH_CompletionDateUtc,FH_RemainingMinutesToComplete,FH_TaskLowestOpenSequenceNumber&`$top=$workflowPageSize" "the completion of the workflows of $($Job.Number)" $Job 'headers'
	})
	$workflows = [System.Collections.Generic.List[object]]::new()
	$headers = @{}
	if ($Job.Source.PaveWorkflows -and -not $Job.PaveJobId) {
		# PAVE lists the workflows by the PAVE job.
		$errors.Add("The workflows of $($Job.Number) are unknown: $($Job.PaveJobError)")
	} elseif ($Job.Source.PaveWorkflows) {
		# PAVE gives the title, the type, the board, and the time of creation of each workflow, and its tree the status. The
		# limit of the workflows of the job is the same as for the rows of BMWorkflows.
		$listed = @(Read-PaveWorkflows $Session $Job $errors)
		if ($listed.Count -gt $workflowPageSize) {
			$errors.Add("ediProd gives more than $workflowPageSize workflows for $($Job.Number); the files have the first ones.")
			$listed = @($listed | Select-Object -First $workflowPageSize)
		}
		# The name of the list stays when the details of the workflow do not come.
		foreach ($item in $listed) {
			$workflows.Add([pscustomobject]@{
				Pk = $item.Key; IsJob = $false; Title = $item.Name; Type = $null; Status = $null; Active = $null; Standby = $null
				Board = $null; Constraint = $null; ReadyFor = $null; Due = $null; ReleaseGroup = $null; ReleaseGroupName = $null
				Created = $null; CreatedBy = $null; Released = $null; AgreedDelivery = $null; EarliestStart = $null
				PlannedMinutes = $null; Completed = $null; RemainingMinutes = $null; LowestOpenSequence = $null
				DetailError = $null; TasksError = $null; LinksError = $null
			})
		}
	}
	foreach ($result in @(Invoke-GlowBatch $Session $requests)) {
		if ($result.Error) {
			$errors.Add($result.Error)
			continue
		}
		$rows = @($result.Data.value | Where-Object { $_ })
		if ($result.Request.Part -eq 'headers') {
			foreach ($row in $rows) { $key = ConvertTo-Key $row.FH_PK; if ($key) { $headers[$key] = $row } }
			continue
		}
		if ($result.Data.'@odata.nextLink' -or $rows.Count -ge $workflowPageSize) { $errors.Add("ediProd gives more than $($rows.Count) workflows for $($Job.Number); the files have the first ones.") }
		foreach ($row in $rows) {
			$key = ConvertTo-Key $row.FH_PK
			if (-not $key) { continue }
			$workflows.Add([pscustomobject]@{
				Pk = $key; IsJob = ([string]$row.FH_Category -eq 'JOB' -or -not $row.FH_FH_ParentHeader); Title = $null; Type = $null
				Status = ConvertTo-PaveText $row.FH_Status; Active = $row.FH_IsActive; Standby = $row.FH_IsStandby
				Board = $null; Constraint = $null; ReadyFor = $null; Due = $null
				ReleaseGroup = ConvertTo-PaveText $row.ReleaseGroup.GG_Code; ReleaseGroupName = ConvertTo-PaveText $row.ReleaseGroup.GG_Desc
				Created = [string]$row.FH_SystemCreateTimeUtc; CreatedBy = ConvertTo-PaveText $row.FH_SystemCreateUser
				Released = [string]$row.FH_ReleaseDateTime; AgreedDelivery = [string]$row.FH_AgreedDeliveryDate; EarliestStart = [string]$row.FH_DoNotStartBeforeDate
				PlannedMinutes = $row.FH_PlannedDurationInMinutes; Completed = $null; RemainingMinutes = $null; LowestOpenSequence = $null
				DetailError = $null; TasksError = $null; LinksError = $null
			})
		}
	}
	foreach ($workflow in $workflows) {
		$header = $headers[$workflow.Pk]
		if (-not $header) { continue }
		$workflow.Completed = [string]$header.FH_CompletionDateUtc
		$workflow.RemainingMinutes = $header.FH_RemainingMinutesToComplete
		# ediProd gives -1 when no task is open.
		if ([int]($header.FH_TaskLowestOpenSequenceNumber ?? -1) -ge 0) { $workflow.LowestOpenSequence = $header.FH_TaskLowestOpenSequenceNumber }
	}
	$jobWorkflow = $workflows | Where-Object IsJob | Select-Object -First 1
	if (-not $jobWorkflow -and $Job.PaveJobId) {
		# Without the rows, the PAVE job of the job is the header of its job.
		$jobWorkflow = [pscustomobject]@{ Pk = $Job.PaveJobId; IsJob = $true; LinksError = $null }
	}
	$own = @($workflows | Where-Object { -not $_.IsJob })

	$requests = [System.Collections.Generic.List[object]]::new()
	foreach ($workflow in $own) {
		$requests.Add((New-Request "/pave/workflows/$($workflow.Pk)" "the workflow $($workflow.Pk) of $($Job.Number)" $Job 'detail' -Item $workflow))
		$requests.Add((New-Request "/pave/workflows/$($workflow.Pk)/tasks" "the tasks of the workflow $($workflow.Pk) of $($Job.Number)" $Job 'tasks' -Item $workflow))
	}
	foreach ($workflow in @($own) + @($jobWorkflow | Where-Object { $_ })) {
		$requests.Add((New-Request "/PAVE/jobs/$($workflow.Pk)/related-items/workflows/tree" "the links of the workflow $($workflow.Pk) of $($Job.Number)" $Job 'tree' -Item $workflow))
	}
	if ($jobWorkflow) {
		foreach ($kind in $directLinkKinds.Keys) {
			$requests.Add((New-Request "/PAVE/jobs/$($jobWorkflow.Pk)/related-items/workflows/$kind" "the $kind of the job $($Job.Number)" $Job $kind -Item $jobWorkflow))
		}
	}
	$paveTasks = @{}
	$nodes = @{}
	$links = [ordered]@{}
	foreach ($result in @(Invoke-GlowBatch $Session $requests.ToArray())) {
		$workflow = $result.Request.Item
		$part = $result.Request.Part
		if ($result.Error) {
			switch ($part) {
				'detail' { $workflow.DetailError = $result.Error }
				'tasks' { $workflow.TasksError = $result.Error }
				default { $workflow.LinksError = @($workflow.LinksError, $result.Error | Where-Object { $_ }) -join ' ' }
			}
			continue
		}
		switch ($part) {
			'detail' {
				$data = $result.Data
				$workflow.Title = (ConvertTo-PaveText $data.title) ?? $workflow.Title
				$workflow.Type = ConvertTo-PaveText $data.type
				$workflow.Board = ConvertTo-PaveText $data.componentName
				$constraint = ConvertTo-PaveText $data.constrainedStatus
				if ($constraint -and $constraint -ne 'None') { $workflow.Constraint = $constraint }
				$workflow.ReadyFor = ConvertTo-PaveText $data.startableTaskReadyFor
				$workflow.Due = [string]$data.dueDate
				# A workflow without an OData row, such as of an incident, gets its creation from PAVE.
				if (-not $workflow.Created) { $workflow.Created = [string]$data.creationDate }
				if (-not $workflow.CreatedBy) { $workflow.CreatedBy = ConvertTo-PaveText $data.createdBy.code }
				if ($data.createdBy) { Add-SeenStaff $Job $data.createdBy }
			}
			'tasks' {
				foreach ($row in @($result.Data | Where-Object { $_ })) {
					$key = ConvertTo-Key $row.taskId
					if (-not $key) { continue }
					$paveTasks[$key] = ConvertTo-PaveTask $row $workflow.Pk
					if ($row.staff) { Add-SeenStaff $Job $row.staff }
				}
			}
			'tree' {
				foreach ($row in @($result.Data | Where-Object { $_ })) {
					$node = Add-LinkedWorkflow $nodes $row
					# The tree gives the status of the workflow itself by its name: a workflow without an OData row has no
					# other status.
					$status = ConvertTo-PaveText $row.status
					if ($node -and $status -and [string]$row.relationType -eq 'Self' -and $node.Pk -eq $workflow.Pk -and $workflow.PSObject.Properties['Status'] -and -not $workflow.Status) {
						$workflow.Status = $workflowStatusCodes[$status -replace '\s'] ?? $status
					}
					$from = ConvertTo-Key $row.relatedFromWorkflowId
					if (-not $node -or -not $from) { continue }
					# A descendant leads to the workflow before it in the tree, and that workflow leads to an ancestor.
					switch ([string]$row.relationType) {
						'Descendant' { Add-WorkflowLink $links $node.Pk $from $null }
						'Ancestor' { Add-WorkflowLink $links $from $node.Pk $null }
					}
				}
			}
			default {
				$kind = $directLinkKinds[$part]
				foreach ($row in @($result.Data | Where-Object { $_ })) {
					$node = Add-LinkedWorkflow $nodes $row
					if (-not $node) { continue }
					# These answers give only the headers of jobs.
					$node.IsJob = $true
					if ($kind.JobEnd -eq 'To') { Add-WorkflowLink $links $node.Pk $workflow.Pk $kind.Type } else { Add-WorkflowLink $links $workflow.Pk $node.Pk $kind.Type }
				}
			}
		}
	}

	# The workflows of other jobs get their names, $otherWorkflowLimit at most.
	$ownKeys = [System.Collections.Generic.HashSet[string]]::new([string[]]@(@($own) + @($jobWorkflow | Where-Object { $_ }) | ForEach-Object Pk))
	foreach ($link in $links.Values) {
		$fromOwn = $ownKeys.Contains($link.From)
		$toOwn = $ownKeys.Contains($link.To)
		$other = if ($fromOwn -ne $toOwn) { $nodes[$(if ($fromOwn) { $link.To } else { $link.From })] }
		if ($other) { $other.Direct = $true }
	}
	$others = @($nodes.Values | Where-Object { -not $ownKeys.Contains($_.Pk) } | Sort-Object { -not $_.Direct }, { $_.Depth ?? [int]::MaxValue }, Job, Pk)
	# The nearest ones first: the workflows at the other end of a link of the job, then the workflows after them.
	$requests = @(foreach ($node in @($others | Where-Object { $_.IsJob -ne $true } | Select-Object -First $otherWorkflowLimit)) {
		New-Request "/pave/workflows/$($node.Pk)" "the workflow $($node.Pk) of $($node.Job)" $Job 'other' -Item $node
	})
	foreach ($result in @(Invoke-GlowBatch $Session $requests)) {
		$node = $result.Request.Item
		if ($result.Error) {
			# The header of a job is no workflow of PAVE.
			if ($result.Error -match '\(HTTP 422\): Workflow not found') { $node.IsJob = $true } else { $node.DetailError = $result.Error }
			continue
		}
		$node.IsJob = $false
		$node.Title = ConvertTo-PaveText $result.Data.title
		$node.Board = ConvertTo-PaveText $result.Data.componentName
	}

	$Job.JobWorkflow = $jobWorkflow
	# The workflows of an incident keep the sequence of PAVE after the order of their links.
	$Job.Workflows = @(Get-WorkflowOrder $own @($links.Values))
	$Job.WorkflowLinks = @($links.Values)
	$Job.OtherWorkflows = $others
	$Job.PaveTasks = $paveTasks
	foreach ($workflow in @($own) + @($jobWorkflow | Where-Object { $_ })) {
		foreach ($message in @($workflow.DetailError, $workflow.TasksError, $workflow.LinksError | Where-Object { $_ })) { $errors.Add($message) }
	}
	foreach ($node in @($others | Where-Object DetailError)) { $errors.Add($node.DetailError) }
	$Job.WorkflowErrors = @($errors)
}

# Reads the names and the keys of the people of a job: the assignees and the authors of its tasks, workflows, and notes.
# PAVE has given some of them; ediProd gives the others, $staffQuerySize in one query.
function Read-Staff {
	param([object]$Session, [object]$Job)
	$codes = [System.Collections.Generic.SortedSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
	$values = @($Job.Tasks | ForEach-Object { $_.Assignee; $_.CreatedBy; $_.Pave.Assignee }) + @($Job.Workflows | ForEach-Object CreatedBy) + @($Job.JobWorkflow.CreatedBy) + @($Job.Notes | ForEach-Object By)
	foreach ($value in $values) {
		$code = ConvertTo-PaveText $value
		# A staff code has a few letters, digits, and dots; the system writes other names, such as ~BP.
		if ($code -and $code -match '^[A-Za-z0-9.]{1,6}$') { [void]$codes.Add($code.ToUpperInvariant()) }
	}
	$found = @{}
	$list = @($codes)
	$requests = @(for ($offset = 0; $offset -lt $list.Count; $offset += $staffQuerySize) {
		$batch = @($list[$offset..([Math]::Min($offset + $staffQuerySize, $list.Count) - 1)])
		$filter = [uri]::EscapeDataString((@($batch | ForEach-Object { "GS_Code eq '$($_.Replace("'", "''"))'" }) -join ' or '))
		New-Request "/odata/BufferManagement/GlbStaffInfos?`$filter=$filter&`$select=GS_PK,GS_Code,GS_FullName,GS_IsActive&`$top=$($batch.Count * 2)" "the people of $($Job.Number)" $Job 'staff'
	})
	$failures = [System.Collections.Generic.List[string]]::new()
	foreach ($result in @(Invoke-GlowBatch $Session $requests)) {
		if ($result.Error) { $failures.Add($result.Error); continue }
		foreach ($row in @($result.Data.value | Where-Object { $_ })) {
			$code = ConvertTo-PaveText $row.GS_Code
			if ($code) { $found[$code.ToUpperInvariant()] = $row }
		}
	}
	$Job.Staff = @(foreach ($code in $list) {
		$row = $found[$code]
		$seen = $Job.StaffSeen[$code]
		[pscustomobject]@{
			Code = $code; Name = (ConvertTo-PaveText $row.GS_FullName) ?? $seen.Name; Key = (ConvertTo-Key $row.GS_PK) ?? $seen.Key
			Active = $(if ($row) { [bool]$row.GS_IsActive })
		}
	})
	if ($failures.Count) { $Job.StaffError = @($failures | Select-Object -Unique) -join ' ' }
}

function Get-MessageKey {
	param([object]$Message)
	$key = [string]$Message.MessageKey
	if ($key) { $key } else { "$($Message.PostedTime)|$($Message.Body)" }
}

# The "before" time of the next conversation page. A page gives the messages before that time only, and messages can
# have the same time, so the next page starts 10 ms after the oldest message of the page before. The times of ediProd
# have steps of 3.33 ms; the repeated messages go when they are read again.
function Get-NextPageTime {
	param([string]$Oldest)
	$parsed = [datetimeoffset]::MinValue
	if (-not [datetimeoffset]::TryParse($Oldest, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$parsed)) { return $Oldest }
	$parsed.AddMilliseconds(10).ToString('yyyy-MM-ddTHH:mm:ss.fffzzz', [cultureinfo]::InvariantCulture)
}

# Reads the conversation of each job, page by page, without the system messages and notices. The pages of all jobs
# go in rounds, 8 requests at a time. A conversation ends with a page that adds no message and is not full.
function Read-Conversations {
	param([object]$Session, [object[]]$Jobs)
	$states = @(foreach ($job in @($Jobs | Where-Object Pk)) {
		[pscustomobject]@{ Job = $job; Before = $null; Floor = $null; Seen = [System.Collections.Generic.HashSet[string]]::new(); Raw = [System.Collections.Generic.List[object]]::new(); Done = $false }
	})
	# The round after the last page only shows whether the conversation has more pages.
	for ($round = 0; $round -le $conversationPageLimit; $round++) {
		$requests = @(foreach ($state in @($states | Where-Object { -not $_.Done })) {
			$job = $state.Job
			$path = "/api/conversations/$($job.Pk)/messages?jobId=$($job.Pk)&jobTypeName=$($job.Source.JobType)&includeInternal=true"
			if ($state.Before) { $path += "&before=$([uri]::EscapeDataString($state.Before))" }
			New-Request $path "the conversation of $($job.Number)" $job 'conversation' -Item $state
		})
		if (-not $requests.Count) { break }
		foreach ($result in @(Invoke-GlowBatch $Session $requests)) {
			$state = $result.Request.Item
			if ($result.Error) {
				$state.Job.ConversationError = @($state.Job.ConversationError, $result.Error | Where-Object { $_ }) -join ' '
				$state.Done = $true
				continue
			}
			$page = @($result.Data | Where-Object { $_ })
			if ($round -eq $conversationPageLimit) {
				# The limit is reached: the messages that this round finds are not read.
				if (@($page | Where-Object { -not $state.Seen.Contains((Get-MessageKey $_)) }).Count) {
					$state.Job.ConversationError = @($state.Job.ConversationError, "The conversation has more messages than GetContext reads in $conversationPageLimit pages; it read only the newest $($state.Raw.Count) messages." | Where-Object { $_ }) -join ' '
				}
				$state.Done = $true
				continue
			}
			$added = 0
			foreach ($message in $page) {
				if ($state.Seen.Add((Get-MessageKey $message))) {
					$state.Raw.Add($message)
					$added++
				}
			}
			$oldest = if ($page.Count) { [string]$page[-1].PostedTime }
			if (-not $oldest) { $state.Done = $true }
			elseif ($added) {
				$state.Before = Get-NextPageTime $oldest
				# After a step past a time, the next pages start before that time, so they do not read its messages again.
				$next = [datetimeoffset]::MinValue
				$floor = [datetimeoffset]::MinValue
				if ($state.Floor -and [datetimeoffset]::TryParse($state.Before, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$next) -and
					[datetimeoffset]::TryParse($state.Floor, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$floor) -and $next -gt $floor) {
					$state.Before = $state.Floor
				}
			} elseif ($page.Count -ge $conversationPageSize) {
				# A full page of messages that were read before. It holds all messages between its oldest time and the before
				# time, so the next page starts at the next time of the page, and reads the messages of the oldest time.
				$oldestTime = [datetimeoffset]::MinValue
				$time = [datetimeoffset]::MinValue
				$step = $null
				if ([datetimeoffset]::TryParse($oldest, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$oldestTime)) {
					foreach ($message in $page) {
						if ([datetimeoffset]::TryParse([string]$message.PostedTime, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$time) -and
							$time -gt $oldestTime -and (-not $step -or $time -lt $step.Time)) {
							$step = @{ Time = $time; Text = [string]$message.PostedTime }
						}
					}
				}
				if ($step) {
					$state.Before = $step.Text
				} elseif ($state.Before -ne $oldest) {
					# All messages of the page have one time, and ediProd gives only a page of them. The next page starts
					# before that time, so the older messages are read, but some messages of that time can be missing.
					$warning = "$conversationPageSize or more messages have about the time $(Format-UtcTime $oldest), and some of them can be missing."
					if (-not "$($state.Job.ConversationError)".Contains($warning)) { $state.Job.ConversationError = @($state.Job.ConversationError, $warning | Where-Object { $_ }) -join ' ' }
					$state.Before = $oldest
				} else {
					$state.Done = $true
				}
				$state.Floor = $state.Before
			} else { $state.Done = $true }
		}
	}
	foreach ($state in $states) {
		$index = 0
		$messages = foreach ($message in $state.Raw) {
			$index++
			# Type 3 is a log entry of the system, and 0 and 1 are messages that the customer sees. ediProd also writes an
			# internal message without a sender when a person joins or leaves the conversation, or subscribes or unsubscribes.
			$type = $message.MessageType -as [int]
			if ($message.IsSystem -eq $true -or $type -eq 3) { continue }
			if ($type -eq 2 -and -not (ConvertTo-PaveText $message.SenderName) -and [string]$message.Body -match '^\s*[^\r\n]{1,200} has been (?:added to|removed from|subscribed to|unsubscribed from) the conversation\b[^\r\n]*$') { continue }
			$parsed = [datetimeoffset]::MinValue
			$text = [string]$message.PostedTime
			$posted = if ([datetimeoffset]::TryParse($text, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$parsed)) { $parsed }
			[pscustomobject]@{
				Posted = $posted; PostedText = $text; Sender = (ConvertTo-PaveText $message.SenderName) ?? 'Unknown'
				Type = $(if ($type -in 0, 1) { 'public' } else { 'internal' }); Body = [string]$message.Body; Markdown = $null; Error = $null; Index = $index
			}
		}
		# The pages give the newest message first, also among the messages with the same time.
		$state.Job.Messages = @(@($messages) | Sort-Object { $_.Posted }, @{ Expression = 'Index'; Descending = $true })
	}
}

# ---- eDocs ----

function Get-SafeFileName {
	param([string]$Name)
	$invalid = [IO.Path]::GetInvalidFileNameChars()
	$clean = -join @($Name.ToCharArray() | ForEach-Object { if ($invalid -contains $_ -or [char]::IsControl($_)) { '_' } else { $_ } })
	$clean = $clean.Trim().TrimEnd('.', ' ')
	$extension = [IO.Path]::GetExtension($clean)
	$base = [IO.Path]::GetFileNameWithoutExtension($clean)
	# A long "extension" is a part of the name.
	if ($extension.Length -gt 11) {
		$base = $clean
		$extension = ''
	}
	# Short names keep the paths of related items under the limit of 260 characters.
	if ($base.Length -gt 100) { $base = $base.Substring(0, 100) }
	$base = $base.Trim().TrimEnd('.')
	if (-not $base) { $base = 'document' }
	if ($base -match '^(?:CON|PRN|AUX|NUL|COM\d|LPT\d)(?:\.|$)') { $base = "_$base" }
	"$base$($extension.ToLowerInvariant())"
}

function Get-UniqueFileName {
	param([string]$Name, [System.Collections.Generic.HashSet[string]]$Used)
	$candidate = $Name
	for ($number = 2; -not $Used.Add($candidate); $number++) {
		$candidate = "$([IO.Path]::GetFileNameWithoutExtension($Name)) ($number)$([IO.Path]::GetExtension($Name))"
	}
	$candidate
}

# Downloads the eDocs of the jobs to their eDocs folders, 8 at a time. The zip of the Download All button of ediProd
# is slower: ediProd takes 4 to 5 seconds to make it, and it keeps one zip download per user, so another download at
# the same time, such as a second run, spoils it.
function Save-EDocs {
	param([object]$Session, [object[]]$Jobs)
	$Jobs = @($Jobs | Where-Object { $_.Pk -and $_.Docs.Count })
	if (-not $Jobs.Count) { return }
	Write-Info "Downloading the eDocs of $(@($Jobs | ForEach-Object { "$($_.Number) ($($_.Docs.Count))" }) -join ', ')..."
	$downloads = @(foreach ($job in $Jobs) {
		$folder = Join-Path $job.Folder 'eDocs'
		$null = New-Item -ItemType Directory -Path $folder -Force
		$used = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
		foreach ($doc in $job.Docs) {
			$name = Get-UniqueFileName (Get-SafeFileName "$($doc.FileName)$(if ($doc.Extension) { ".$($doc.Extension)" })") $used
			[pscustomobject]@{
				Doc = $doc; Name = $name; Path = "/api/documents/eDocs/$($job.Source.JobType)/$($job.Pk)/$($doc.Id)/contents?asAttachment=true"
				File = Join-Path $folder $name; What = "the eDoc '$name' of $($job.Number)"; Error = $null
			}
		}
	})
	Invoke-GlowDownloads $Session $downloads
	foreach ($download in $downloads) {
		if ($download.Error) { $download.Doc.Error = $download.Error } else { $download.Doc.File = $download.Name }
	}
}

# ---- Text of eDocs ----
# Agents read text files as they are. For the eDocs that they cannot read, or that cost many more tokens as they are,
# GetContext writes a Markdown version next to the file: <file name>.md. pandoc converts Word, OpenDocument, and
# RTF files on this computer; the edi CLI converts the other formats from its own download of the eDoc.
$pandocFormats = @{ docx = 'docx'; odt = 'odt'; rtf = 'rtf' }
# edi 2.2.2 fails on .msg files ("MsgReaderLib is not a constructor"), and on the binary .doc and .xls formats, whose
# readers open only zip files, so these stay as they are.
$ediFormats = @('xlsx', 'xlsm', 'pdf', 'eml')
$ediLauncher = $null

# Returns how to start the edi CLI: node with its entry point, which saves the shim process, or the shim itself.
function Resolve-EdiLauncher {
	$command = Get-Command edi -CommandType ExternalScript, Application -ErrorAction SilentlyContinue | Select-Object -First 1
	if (-not $command) { throw "The edi CLI is not on PATH. Install it (the npm package @wtg/mcp-ediprod), and sign in with 'edi login'." }
	$entryPoint = Join-Path (Split-Path -Parent $command.Source) 'node_modules\@wtg\mcp-ediprod\dist\cli\index.js'
	if (Test-Path -LiteralPath $entryPoint -PathType Leaf) {
		$node = Join-Path (Split-Path -Parent $command.Source) 'node.exe'
		if (-not (Test-Path -LiteralPath $node -PathType Leaf)) { $node = (Get-Command node -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source }
		return [pscustomobject]@{ FileName = $node; Prefix = @($entryPoint) }
	}
	if ($command.CommandType -eq 'ExternalScript') {
		return [pscustomobject]@{ FileName = (Get-Process -Id $PID).Path; Prefix = @('-NoProfile', '-NonInteractive', '-File', $command.Source) }
	}
	[pscustomobject]@{ FileName = $command.Source; Prefix = @() }
}

function Start-Converter {
	param([object]$Item)
	$startInfo = [System.Diagnostics.ProcessStartInfo]::new($Item.FileName)
	foreach ($argument in $Item.Arguments) { $startInfo.ArgumentList.Add([string]$argument) }
	$startInfo.UseShellExecute = $false
	$startInfo.CreateNoWindow = $true
	$startInfo.RedirectStandardInput = $true
	$startInfo.RedirectStandardOutput = $true
	$startInfo.RedirectStandardError = $true
	$startInfo.StandardInputEncoding = $utf8
	$startInfo.StandardOutputEncoding = $utf8
	$startInfo.StandardErrorEncoding = $utf8
	$startInfo.WorkingDirectory = $Item.WorkingDirectory
	$startInfo.Environment['NO_COLOR'] = '1'
	foreach ($name in $Item.Environment.Keys) { $startInfo.Environment[$name] = $Item.Environment[$name] }
	# The item holds the process at once, so that Ctrl+C right after the start ends it too.
	$Item.Process = $process = [System.Diagnostics.Process]::Start($startInfo)
	$Item.Stdout = $process.StandardOutput.ReadToEndAsync()
	$Item.Stderr = $process.StandardError.ReadToEndAsync()
	# The input of the converter goes to stdin, which then closes. A closed stdin makes a missing sign-in of edi fail at
	# once instead of waiting for a pasted URL.
	try {
		if ($Item.Input) { $process.StandardInput.Write($Item.Input) }
		$process.StandardInput.Close()
	} catch [System.IO.IOException] {
		# The converter ended before it read its input; its exit code and stderr tell why.
	}
	$Item.Input = $null
	$Item.Deadline = [datetime]::UtcNow.AddSeconds(180)
}

# Writes the Markdown file of a converter that has ended, or the reason of its failure. Returns $true when it has ended.
function Complete-Converter {
	param([object]$Item)
	$process = $Item.Process
	if (-not ($process.HasExited -and $Item.Stdout.IsCompleted -and $Item.Stderr.IsCompleted)) {
		if ([datetime]::UtcNow -lt $Item.Deadline) { return $false }
		$process.Kill($true)
		$Item.Doc.TextError = 'the conversion did not end in 180 seconds.'
	} elseif ($process.ExitCode -ne 0 -or -not $Item.Stdout.Result.Trim()) {
		$reason = (ConvertTo-PaveText $Item.Stderr.Result) ?? (ConvertTo-PaveText $Item.Stdout.Result) ?? 'it returned no text.'
		$Item.Doc.TextError = "$($Item.Tool) could not convert it (exit code $($process.ExitCode)): $reason"
	} else {
		# pandoc ends its lines with CRLF on Windows; the other files of the folder use LF.
		$text = $Item.Stdout.Result.Replace("`r`n", "`n")
		# edi links the images with absolute file URLs; relative links are shorter and still work when the folder moves.
		$prefix = [regex]::Escape("file://$($Item.WorkingDirectory)\")
		$text = [regex]::Replace($text, "$prefix([^)\s`"]+)", { $args[0].Groups[1].Value.Replace('\', '/') }, 'IgnoreCase')
		try {
			[IO.File]::WriteAllText($Item.Target, $text, $utf8)
			$Item.Doc.TextFile = Split-Path -Leaf $Item.Target
		} catch {
			$Item.Doc.TextError = "the Markdown file could not be written: $(Get-InnermostMessage $_.Exception)"
		}
	}
	$process.Dispose()
	$true
}

# The text of an RTF eDoc for pandoc, with its bytes as Unicode escapes. Some programs write UTF-8 in an RTF file; a
# file that is valid UTF-8 keeps its characters. In another file, the bytes from 0x80 to 0xFF are in the code page of
# their font, as the \'hh bytes are.
function Read-RtfFile {
	param([string]$Path)
	$bytes = [IO.File]::ReadAllBytes($Path)
	$rawBytes = $false
	try {
		$text = [System.Text.UTF8Encoding]::new($false, $true).GetString($bytes)
	} catch {
		$text = [System.Text.Encoding]::Latin1.GetString($bytes)
		$rawBytes = $true
	}
	ConvertTo-UnicodeRtf $text.TrimStart([char]0xFEFF) -RawBytes:$rawBytes
}

# Converts the downloaded eDocs of the jobs that have a converter, 4 at a time.
function Convert-EDocs {
	param([object[]]$Jobs)
	$work = [System.Collections.Generic.List[object]]::new()
	foreach ($job in @($Jobs | Where-Object { $_.Folder })) {
		$folder = Join-Path $job.Folder 'eDocs'
		# The Markdown files and image folders do not take the names of eDocs.
		$used = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
		foreach ($doc in $job.Docs) { if ($doc.File) { [void]$used.Add($doc.File) } }
		foreach ($doc in @($job.Docs | Where-Object { $_.File })) {
			$item = [pscustomobject]@{
				Doc = $doc; Target = $null; Tool = $null; FileName = $null; Arguments = @(); WorkingDirectory = $folder
				Environment = @{}; RtfFile = $null; Input = $null; Process = $null; Stdout = $null; Stderr = $null; Deadline = $null
			}
			if ($pandocFormats.ContainsKey($doc.Extension)) {
				$item.Tool = 'pandoc'
				$item.FileName = $script:pandocPath
				# The images go to a folder next to the eDoc, and the Markdown links them by a path relative to the folder.
				# pandoc does not escape the path in the links, where # starts a fragment and % an escape.
				$media = Get-UniqueFileName "$($doc.File -replace '[#%]', '_').media" $used
				$item.Arguments = @('--sandbox', '--from', $pandocFormats[$doc.Extension], '--to', 'gfm', '--wrap=none', "--extract-media=$media", (Join-Path $folder $doc.File))
				if ($doc.Extension -eq 'rtf') {
					# pandoc gets the RTF on stdin, with its bytes as Unicode escapes; see Read-RtfFile.
					$item.RtfFile = Join-Path $folder $doc.File
					$item.Arguments = @($item.Arguments | Select-Object -SkipLast 1)
				}
			} elseif ($doc.Extension -in $ediFormats) {
				try {
					if (-not $script:ediLauncher) { $script:ediLauncher = Resolve-EdiLauncher }
				} catch {
					$doc.TextError = $_.Exception.Message
					continue
				}
				$item.Tool = 'edi'
				$item.FileName = $script:ediLauncher.FileName
				$item.Arguments = @($script:ediLauncher.Prefix) + @('file', 'read', "ediprod:///$($job.Source.JobType)/$($job.Pk)/$($doc.Id).$($doc.Extension)")
				# edi writes the images to the folder ediprod-images in its temp folder; they stay with the eDocs.
				$item.Environment = @{ TEMP = $folder; TMP = $folder }
			} else {
				continue
			}
			$item.Target = Join-Path $folder (Get-UniqueFileName "$($doc.File).md" $used)
			$work.Add($item)
		}
	}
	if (-not $work.Count) { return }
	Write-Info "Converting $($work.Count) eDocs to Markdown..."
	$queue = [System.Collections.Generic.Queue[object]]::new($work)
	$running = [System.Collections.Generic.List[object]]::new()
	try {
		while ($queue.Count -or $running.Count) {
			while ($running.Count -lt 4 -and $queue.Count) {
				$item = $queue.Dequeue()
				# Each RTF text is decoded only when its converter starts, so that only a few texts are in memory.
				if ($item.RtfFile) {
					try {
						$item.Input = Read-RtfFile $item.RtfFile
					} catch {
						$item.Doc.TextError = "the RTF file could not be read: $(Get-InnermostMessage $_.Exception)"
						continue
					}
				}
				# The item is in the list before its process starts, so that Ctrl+C at any moment ends the process.
				$running.Add($item)
				try {
					Start-Converter $item
				} catch {
					[void]$running.Remove($item)
					if ($item.Process) {
						if (-not $item.Process.HasExited) { $item.Process.Kill($true) }
						$item.Process.Dispose()
					}
					$item.Doc.TextError = "$($item.Tool) did not start: $(Get-InnermostMessage $_.Exception)"
				}
			}
			# Short waits keep Ctrl+C responsive.
			Start-Sleep -Milliseconds 100
			foreach ($item in @($running)) {
				if (Complete-Converter $item) { [void]$running.Remove($item) }
			}
		}
	} finally {
		foreach ($item in @($running | Where-Object Process)) {
			if (-not $item.Process.HasExited) { $item.Process.Kill($true) }
			$item.Process.Dispose()
		}
	}
}

# ---- GitHub links ----
# The context keeps a copy of each pull request that the texts of the job link, and each file that they link on
# GitHub: the description, the notes, the task notes, the conversation, and the Markdown versions of the eDocs. The links
# in these texts then lead to the copies, and the links to the eDocs of the job to its files.

$pullRequestPattern = '(?i)https?://(?:www\.)?github\.com/([A-Za-z0-9-]+)/([A-Za-z0-9._-]+)/pull/(\d+)'
$blobPattern = '(?i)https?://(?:www\.)?github\.com/([A-Za-z0-9-]+)/([A-Za-z0-9._-]+)/blob/([^\s)\]>"''<?#|`]+)'
$rawPattern = '(?i)https?://raw\.githubusercontent\.com/([A-Za-z0-9-]+)/([A-Za-z0-9._-]+)/([^\s)\]>"''<?#|`]+)'
# The eDocs that are text, whose links GetContext reads as they are.
$textEDocFormats = @('md', 'markdown', 'txt', 'text', 'log', 'csv', 'json', 'xml', 'html', 'htm', 'sql', 'yaml', 'yml')
# A link of the CargoWise client to an eDoc, such as edient:Command=ShowStorageDoc&...&StorageDocPK=<key>&...
$eDocLinkPattern = '(?i)^edient:.*?\bStorageDocPK=([0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12})'
# A code span, which keeps its text, a Markdown link, also with an image as its text, an autolink, an HTML tag, or a bare
# address. A backslash escapes a backtick or "<", and an address directly after "](" is the target of a link that the
# pattern cannot read, which stays. The text of a link has its brackets in pairs, as in CommonMark: each character has
# one way to match, so that a line with many brackets does not take long.
$linkTokenPattern = '(?<code>(?<!\\)(?<ticks>`+).*?\k<ticks>)|\[(?<text>(?>(?:\\.|\[(?:\\.|[^\[\]\\])*\]|[^\[\]\\])*))\]\((?<target><[^>\r\n]*>|[^)\s]+)(?<title>\s+"[^"]*")?\)|(?<!\\|\]\()<(?<auto>(?:https?://|edient:)[^>\s]+)>|(?<tag>(?<!\\)</?[A-Za-z][A-Za-z0-9-]*(?:\s[^<>]*)?>)|(?<!\]\(<?)(?<bare>(?:https?://|edient:)[^\s<>\[\]()"''`]+)'
# A line can have a link to replace only with one of these words.
$linkWordPattern = '(?i)github|edient:|href|src'
# The definition of a reference link, such as [1]: https://github.com/..., with an optional title.
$linkDefinitionPattern = '^(?<lead>\s{0,3}\[[^\]]+\]:\s*)(?<target><[^>]*>|\S+)(?<rest>(?:\s+(?:"[^"]*"|''[^'']*''|\([^)]*\)))?\s*)$'
# The first line of an HTML block of CommonMark, which ends at an empty line. pandoc keeps a table as HTML, for example.
$htmlBlockPattern = '(?i)^\s{0,3}<(?:/?(?:address|article|aside|blockquote|body|caption|center|col|colgroup|dd|details|dialog|div|dl|dt|fieldset|figcaption|figure|footer|form|h[1-6]|head|header|hr|html|li|main|nav|ol|p|section|summary|table|tbody|td|tfoot|th|thead|title|tr|ul)(?:[\s/>]|$)|!--)'
# A link or an image in HTML.
$htmlLinkPattern = '(?i)\b(?<name>href|src)\s*=\s*(?<quote>["''])(?<url>.*?)\k<quote>'

# The kind and the parts of a GitHub link to a pull request or to a file, or $null. Key is the same for the links to
# one pull request or one file.
function Get-GitHubLink {
	param([string]$Url)
	# Markdown can escape a character of an address with a backslash, such as \_ for _.
	$Url = $Url -replace '\\([!-/:-@\[-`{-~])', '$1'
	$match = [regex]::Match($Url, "^$pullRequestPattern")
	if ($match.Success) {
		$owner, $repository = $match.Groups[1].Value, $match.Groups[2].Value
		# A number too large for a pull request is not one.
		$number = 0
		if (-not [int]::TryParse($match.Groups[3].Value, [ref]$number)) { return $null }
		return [pscustomobject]@{ Kind = 'PR'; Key = "pr:$owner/$repository#$number".ToLowerInvariant(); Owner = $owner; Repository = $repository; Number = $number; Rest = $null; Url = "https://github.com/$owner/$repository/pull/$number" }
	}
	foreach ($pattern in $blobPattern, $rawPattern) {
		$match = [regex]::Match($Url, "^$pattern")
		if (-not $match.Success) { continue }
		$owner, $repository = $match.Groups[1].Value, $match.Groups[2].Value
		# A file of raw.githubusercontent.com can name its branch as refs/heads/<branch>.
		# Emphasis can end an address with *, _, or ~, and a sentence with its punctuation.
		# A backslash at the end is a line break of pandoc, or the escape of the character after the address, such as \].
		$rest = $match.Groups[3].Value.TrimEnd('.', ',', ';', ':', '!', '?', '*', '_', '~', '\') -replace '^refs/heads/', ''
		if ($rest -notmatch '/') { return $null }
		return [pscustomobject]@{ Kind = 'File'; Key = "file:$($owner.ToLowerInvariant())/$($repository.ToLowerInvariant())/$rest"; Owner = $owner; Repository = $repository; Number = $null; Rest = $rest; Url = "https://github.com/$owner/$repository/blob/$rest" }
	}
	$null
}

# Adds the GitHub links of a text to the list, in their order. Source names the text.
function Add-GitHubLinks {
	param([System.Collections.Specialized.OrderedDictionary]$Links, [string]$Text, [string]$Source)
	if (-not $Text) { return }
	foreach ($match in [regex]::Matches($Text, "$pullRequestPattern|$blobPattern|$rawPattern")) {
		$link = Get-GitHubLink $match.Value
		if (-not $link) { continue }
		$entry = $Links[$link.Key]
		if (-not $entry) {
			$entry = [pscustomobject]@{
				Kind = $link.Kind; Key = $link.Key; Owner = $link.Owner; Repository = $link.Repository; Number = $link.Number; Rest = $link.Rest; Url = $link.Url
				Sources = [System.Collections.Generic.List[string]]::new(); Saved = $false; Target = $null; Title = $null; Ref = $null; Path = $null; Error = $null; NotSaved = $null
			}
			$Links[$link.Key] = $entry
		}
		if (-not $entry.Sources.Contains($Source)) { $entry.Sources.Add($Source) }
	}
}

# The GitHub links of the texts of a job, in the order of the texts.
function Find-GitHubLinks {
	param([object]$Job)
	$links = [ordered]@{}
	Add-GitHubLinks $links $Job.Description 'description'
	foreach ($note in $Job.Notes) { Add-GitHubLinks $links $note.Markdown 'notes' }
	foreach ($task in $Job.TaskNotes) { Add-GitHubLinks $links $task.Markdown 'task notes' }
	foreach ($message in $Job.Messages) { Add-GitHubLinks $links $message.Markdown 'conversation' }
	# The Markdown version of an eDoc, or a text eDoc itself, such as a .md file. Only a Markdown version gets local links.
	foreach ($doc in @($Job.Docs | Where-Object File)) {
		$file = if ($doc.TextFile) { $doc.TextFile } elseif ($doc.Extension -in $textEDocFormats) { $doc.File }
		if (-not $file) { continue }
		$text = try { [IO.File]::ReadAllText((Join-Path $Job.Folder "eDocs\$file")) } catch { $null }
		Add-GitHubLinks $links $text "eDoc $(Get-EDocName $doc)"
	}
	@($links.Values)
}

# Saves a copy of each of the first pull requests in the folder of the job with GetPR, some at a time. GetPR reads only
# GitHub: with -NoFetch, the copy comes from a local clone that has the commits, or else from GitHub. Each copy has a
# time limit from its start, and the copies have a limit together: a copy that has not started then is not saved.
function Save-PullRequestCopies {
	param([object]$Job, [object[]]$PullRequests)
	if (-not $PullRequests.Count) { return }
	$copies = @($PullRequests | Select-Object -First $pullRequestLimit)
	foreach ($pullRequest in @($PullRequests | Select-Object -Skip $pullRequestLimit)) { $pullRequest.NotSaved = "GetContext saves the copies of the first $pullRequestLimit pull requests" }
	$getPR = Join-Path $PSScriptRoot 'GetPR.ps1'
	$reason = if (-not (Find-Program 'gh')) { 'GetPR needs the GitHub CLI (gh) on PATH.' } elseif (-not (Test-Path -LiteralPath $getPR -PathType Leaf)) { "$getPR does not exist." }
	if ($reason) {
		foreach ($pullRequest in $copies) { $pullRequest.Error = $reason }
		return
	}
	Write-Info "Saving copies of $(Format-Count $copies.Count 'pull request') with GetPR..."
	$jobFolder = Split-Path -Parent $Job.Folder
	$pwsh = (Get-Process -Id $PID).Path
	$queue = [System.Collections.Generic.Queue[object]]::new([object[]]$copies)
	$running = [System.Collections.Generic.List[object]]::new()
	$since = [datetime]::UtcNow
	$deadline = $since.AddSeconds($pullRequestTotalSeconds)
	try {
		while ($queue.Count -or $running.Count) {
			while ($queue.Count -and $running.Count -lt $pullRequestRuns -and [datetime]::UtcNow -lt $deadline) {
				$item = [pscustomobject]@{ Item = $queue.Dequeue(); Run = $null; Started = [datetime]::UtcNow }
				# The item is in the list before its process starts, so that Ctrl+C at any moment ends the process.
				$running.Add($item)
				try {
					$item.Run = Start-Native $pwsh @('-NoProfile', '-NonInteractive', '-File', $getPR, $item.Item.Url, '-Job', $Job.Number, '-NoFetch')
				} catch {
					[void]$running.Remove($item)
					$item.Item.Error = "GetPR did not start for $($item.Item.Url): $(Get-InnermostMessage $_.Exception)"
				}
			}
			if ($queue.Count -and [datetime]::UtcNow -ge $deadline) {
				while ($queue.Count) { $queue.Dequeue().Error = "GetPR did not start in the $pullRequestTotalSeconds seconds of all the copies." }
			}
			# Short waits keep Ctrl+C responsive.
			Start-Sleep -Milliseconds 200
			foreach ($item in @($running)) {
				$exited = $item.Run.Process.HasExited
				if (-not $exited -and ([datetime]::UtcNow - $item.Started).TotalSeconds -lt $pullRequestSeconds) { continue }
				if (-not $exited) { try { $item.Run.Process.Kill($true) } catch { } }
				$result = Complete-Native $item.Run
				[void]$running.Remove($item)
				Complete-PullRequestCopy $item.Item $result (-not $exited) $jobFolder $since
			}
		}
	} finally {
		foreach ($item in $running) {
			if (-not $item.Run) { continue }
			try { $item.Run.Process.Kill($true) } catch { }
			$item.Run.Process.Dispose()
		}
	}
}

# Takes the result of a GetPR run for a pull request: the copy, or the reason why GetPR could not save it.
function Complete-PullRequestCopy {
	param([object]$PullRequest, [object]$Result, [bool]$TimedOut, [string]$JobFolder, [datetime]$Since)
	# GetPR writes the path of the copy, which has the name of the repository on GitHub: a renamed repository has another
	# name than the link. The path of the job folder is ASCII, so the encoding of the output keeps it.
	$folder = @([Text.Encoding]::UTF8.GetString($Result.Bytes) -split "`r?`n" | ForEach-Object Trim | Where-Object { $_ }) | Select-Object -Last 1
	if (-not $folder -or -not (Test-Path -LiteralPath $folder -PathType Container)) {
		$folder = Join-Path $JobFolder "GitHub.PRs\$($PullRequest.Repository)\$($PullRequest.Number)"
	}
	# Another GetPR run, such as the one of AspectReview, can write the same copy: the read waits for it. When this run
	# failed or took too long, a copy that the other run wrote during this step is as good.
	$data = Read-PullRequestCopy $folder $pullRequestReadSeconds
	if ($data -and $Result.Code -ne 0) {
		$created = [datetime]::MinValue
		$fresh = [datetime]::TryParse([string]$data.createdAt, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal, [ref]$created) -and $created -ge $Since.AddSeconds(-1)
		if (-not $fresh) { $data = $null }
	}
	if ($data) {
		$PullRequest.Saved = $true
		$PullRequest.Title = $data.pullRequest.title
		$PullRequest.Target = "../GitHub.PRs/$(Split-Path -Leaf (Split-Path -Parent $folder))/$(Split-Path -Leaf $folder)/PR.md"
		return
	}
	if ($TimedOut) {
		$PullRequest.Error = "GetPR could not save $($PullRequest.Url) in $pullRequestSeconds seconds."
		return
	}
	$lines = @($Result.Error -split "`r?`n" | Where-Object { $_.Trim() })
	$message = @($lines | Where-Object { $_ -match '^GetPR: ' }) | Select-Object -Last 1
	# After a success, the last line of GetPR is its progress, not a reason.
	$reason = if ($Result.Code -eq 0) { "GetContext cannot read pr.json of the copy in $folder" } elseif ($message) { $message -replace '^GetPR: ' } elseif ($lines.Count) { $lines[-1] } else { "exit code $($Result.Code)" }
	$PullRequest.Error = "GetPR could not save $($PullRequest.Url): $reason"
}

# Downloads the first files of the GitHub links to GitHub\ with gh. A branch can contain "/", so the reference of a link
# is the shortest start of its path that GitHub knows.
function Save-GitHubFiles {
	param([object]$Job, [object[]]$Files)
	if (-not $Files.Count) { return }
	$saved = @($Files | Select-Object -First $gitHubFileLimit)
	foreach ($file in @($Files | Select-Object -Skip $gitHubFileLimit)) { $file.NotSaved = "GetContext saves the first $gitHubFileLimit files of GitHub links" }
	$gh = Find-Program 'gh'
	if (-not $gh) {
		foreach ($file in $saved) { $file.Error = 'GetContext needs the GitHub CLI (gh) on PATH for the files of GitHub links.' }
		return
	}
	Write-Info "Downloading $(Format-Count $saved.Count 'file') of GitHub links..."
	$folder = Join-Path $Job.Folder 'GitHub'
	$null = New-Item -ItemType Directory -Path $folder -Force
	$width = [Math]::Max(2, "$($saved.Count)".Length)
	$deadline = [datetime]::UtcNow.AddSeconds($gitHubFileSeconds)
	for ($index = 0; $index -lt $saved.Count; $index++) {
		$file = $saved[$index]
		if ([datetime]::UtcNow -ge $deadline) {
			$file.Error = "GetContext did not download $($file.Url) in the $gitHubFileSeconds seconds of the files."
			continue
		}
		$segments = @($file.Rest -split '/')
		$result = $null
		# A reference has 9 parts at most, so that a missing file costs few requests. Each request has the time that is left.
		for ($split = 1; $split -lt [Math]::Min($segments.Count, 10); $split++) {
			$left = [int][Math]::Ceiling(($deadline - [datetime]::UtcNow).TotalSeconds)
			if ($left -le 0) { break }
			$ref = [uri]::UnescapeDataString(($segments[0..($split - 1)] -join '/'))
			$path = $segments[$split..($segments.Count - 1)] -join '/'
			$result = Invoke-Native $gh @('api', '-H', 'Accept: application/vnd.github.raw+json', "repos/$($file.Owner)/$($file.Repository)/contents/$($path)?ref=$([uri]::EscapeDataString($ref))") -TimeoutSeconds ([Math]::Min(60, $left))
			if ($result.Code -eq 0 -or $result.Error -notmatch 'HTTP 404|Not Found') { break }
		}
		if (-not $result -or ($result.Code -ne 0 -and [datetime]::UtcNow -ge $deadline)) {
			$file.Error = "GetContext did not download $($file.Url) in the $gitHubFileSeconds seconds of the files."
		} elseif ($result.Code -eq 0) {
			$name = "$(($index + 1).ToString("D$width"))-$(Get-SafeFileName ([uri]::UnescapeDataString($segments[-1])))"
			[IO.File]::WriteAllBytes((Join-Path $folder $name), $result.Bytes)
			$file.Saved = $true
			$file.Target = "GitHub/$name"
			$file.Ref = $ref
			$file.Path = [uri]::UnescapeDataString($path)
		} else {
			$file.Error = "GitHub could not return $($file.Url): $(Get-FirstLine $result.Error)"
		}
	}
}

# The local targets of the links, by key, as paths relative to the folder of the context: the copies of the pull
# requests, the files of GitHub, and the eDocs, with their Markdown version when they have one. A GitHub target keeps
# the address of the link as its title.
function Get-LinkTargets {
	param([object]$Root, [object[]]$Jobs, [object[]]$Links)
	$targets = @{}
	foreach ($link in @($Links | Where-Object Saved)) { $targets[$link.Key] = [pscustomobject]@{ Path = $link.Target; Title = $link.Url } }
	foreach ($job in @($Root) + @($Jobs | Where-Object { $_.Saved -and $_.Folder })) {
		$prefix = if ($job -eq $Root) { '' } else { "Related/$($job.Number)/" }
		foreach ($doc in @($job.Docs | Where-Object File)) {
			$targets["edoc:$($doc.Id)"] = [pscustomobject]@{ Path = "$($prefix)eDocs/$(if ($doc.TextFile) { $doc.TextFile } else { $doc.File })"; Title = $null }
		}
	}
	$targets
}

# The local target of an address, or $null.
function Resolve-LinkTarget {
	param([string]$Url, [hashtable]$Targets)
	$match = [regex]::Match($Url, $eDocLinkPattern)
	if ($match.Success) { return $Targets["edoc:$($match.Groups[1].Value.ToLowerInvariant())"] }
	$link = Get-GitHubLink $Url
	if ($link) { $Targets[$link.Key] }
}

# A link to a local path in Markdown: % and # need escapes, and the angle brackets allow spaces.
function Format-LocalLink {
	param([string]$Text, [string]$Path, [string]$Title)
	# A title with ", |, or \ could end too early, or not at all.
	$titlePart = if ($Title -and $Title -notmatch '["|\\]') { " `"$Title`"" }
	"[$Text](<$($Path.Replace('%', '%25').Replace('#', '%23'))>$titlePart)"
}

# Replaces the addresses of href and src in the HTML of a line that have a local target, with the path in HTML escapes.
# Markdown does not show in HTML, also not in HTML inside a Markdown line.
function Update-HtmlLinks {
	param([string]$Line, [string]$Base, [hashtable]$Targets)
	if ($Line -notmatch '(?i)href|src') { return $Line }
	try { $htmlLinkRegex.Replace($Line, $htmlLinkEvaluator) } catch { if (Test-RegexTimeout $_) { $Line } else { throw } }
}

# The regular expressions of the links, and their evaluators, which run in the scope of Update-TextLinks: a new
# evaluator for each line costs about a millisecond, which a large eDoc multiplies.
$htmlLinkRegex = [regex]::new($htmlLinkPattern, [Text.RegularExpressions.RegexOptions]::None, [timespan]::FromSeconds(2))
$linkTokenRegex = [regex]::new($linkTokenPattern, [Text.RegularExpressions.RegexOptions]::None, [timespan]::FromSeconds(2))

# A line that takes too long to read keeps its text.
function Test-RegexTimeout {
	param([System.Management.Automation.ErrorRecord]$Record)
	for ($exception = $Record.Exception; $exception; $exception = $exception.InnerException) {
		if ($exception -is [System.Text.RegularExpressions.RegexMatchTimeoutException]) { return $true }
	}
	$false
}
$htmlLinkEvaluator = [System.Text.RegularExpressions.MatchEvaluator] {
	param($match)
	$target = Resolve-LinkTarget ([Net.WebUtility]::HtmlDecode($match.Groups['url'].Value)) $Targets
	if (-not $target) { return $match.Value }
	$path = "$Base$($target.Path)".Replace('%', '%25').Replace('#', '%23').Replace(' ', '%20')
	"$($match.Groups['name'].Value)=$($match.Groups['quote'].Value)$([Net.WebUtility]::HtmlEncode($path))$($match.Groups['quote'].Value)"
}
$linkTokenEvaluator = [System.Text.RegularExpressions.MatchEvaluator] {
	param($match)
	if ($match.Groups['code'].Success) { return $match.Value }
	# An HTML tag in a Markdown line, outside code spans.
	if ($match.Groups['tag'].Success) { return Update-HtmlLinks $match.Value $Base $Targets }
	if ($match.Groups['target'].Success) {
		$address = $match.Groups['target'].Value.Trim('<', '>')
		$target = Resolve-LinkTarget $address $Targets
		if (-not $target) { return $match.Value }
		return Format-LocalLink $match.Groups['text'].Value "$Base$($target.Path)" $(if ($target.Title) { $address })
	}
	$url = if ($match.Groups['auto'].Success) { $match.Groups['auto'].Value } else { $match.Groups['bare'].Value }
	$tail = ''
	if ($match.Groups['bare'].Success) {
		# The punctuation after a bare address belongs to the sentence, *, _, or ~ to its emphasis, and a backslash to the
		# escape of the next character, such as \].
		$trimmed = $url.TrimEnd('.', ',', ';', ':', '!', '?', '*', '_', '~', '\')
		$tail = $url.Substring($trimmed.Length)
		$url = $trimmed
	}
	$target = Resolve-LinkTarget $url $Targets
	if (-not $target) { return $match.Value }
	# A bare address of pandoc has its Markdown escapes, such as \_ in \_Layout.cshtml: it is the text of the link as it
	# is, and the title is the address without them.
	$text = if ($match.Groups['bare'].Success) { $url } else { Format-LinkText $url }
	(Format-LocalLink $text "$Base$($target.Path)" $(if ($target.Title) { $url -replace '\\([!-/:-@\[-`{-~])', '$1' })) + $tail
}

# Replaces the links of a text that have a local target. Base leads from the folder of the text to the folder of the
# context, such as "../" for an eDoc. Code blocks and code spans keep their text. A replaced GitHub link keeps its
# address, also with a part such as #L10-L20 or #discussion_r123, as its title.
function Update-TextLinks {
	param([string]$Text, [string]$Base, [hashtable]$Targets)
	if (-not $Text) { return $Text }
	$fence = $null
	$html = $false
	$indented = $false
	$afterEmpty = $true
	$lines = foreach ($line in ($Text -split "`n")) {
		$empty = -not $line.Trim()
		$previousEmpty = $afterEmpty
		$afterEmpty = $empty
		# A code fence, also in a list, ends at a fence of the same character that is not shorter.
		if ($fence) {
			if ($line -match "^\s*$([regex]::Escape($fence[0])){$($fence.Length),}\s*$") { $fence = $null }
			$line
			continue
		}
		if ($line -match '^\s*(`{3,}|~{3,})') {
			$fence = $Matches[1]
			$indented = $false
			$line
			continue
		}
		# An indented code block, which pandoc writes for code without a language: lines of 4 spaces or a tab after an
		# empty line, with its empty lines. An indented paragraph of a list item keeps its links too.
		if ($indented -and ($empty -or $line -match '^(?: {4}|\t)')) {
			$line
			continue
		}
		$indented = $false
		if (-not $empty -and $previousEmpty -and -not $html -and $line -match '^(?: {4}|\t)') {
			$indented = $true
			$line
			continue
		}
		# In an HTML block, only the addresses of href and src change, to the path with HTML escapes: Markdown does not show
		# there.
		if ($empty) { $html = $false }
		elseif ($line -match $htmlBlockPattern) { $html = $true }
		if ($html) {
			Update-HtmlLinks $line $Base $Targets
			continue
		}
		if ($line -notmatch $linkWordPattern) {
			$line
			continue
		}
		$definition = [regex]::Match($line, $linkDefinitionPattern)
		if ($definition.Success) {
			$address = $definition.Groups['target'].Value.Trim('<', '>')
			$target = Resolve-LinkTarget $address $Targets
			if (-not $target) { $line; continue }
			$path = "$Base$($target.Path)".Replace('%', '%25').Replace('#', '%23')
			$title = if (-not $definition.Groups['rest'].Value.Trim() -and $target.Title -and $address -notmatch '["|\\]') { " `"$address`"" } else { $definition.Groups['rest'].Value }
			"$($definition.Groups['lead'].Value)<$path>$title"
			continue
		}
		try { $linkTokenRegex.Replace($line, $linkTokenEvaluator) } catch { if (Test-RegexTimeout $_) { $line } else { throw } }
	}
	$lines -join "`n"
}

# Replaces the links in the texts of the job, and in the Markdown versions of its eDocs. The eDocs themselves do
# not change.
function Update-ContextLinks {
	param([object]$Job, [hashtable]$Targets)
	$Job.Description = Update-TextLinks $Job.Description '' $Targets
	foreach ($item in @($Job.Notes) + @($Job.TaskNotes) + @($Job.Messages)) { if ($item) { $item.Markdown = Update-TextLinks $item.Markdown '' $Targets } }
	foreach ($doc in @($Job.Docs | Where-Object TextFile)) {
		$path = Join-Path $Job.Folder "eDocs\$($doc.TextFile)"
		try {
			$text = [IO.File]::ReadAllText($path)
			$new = Update-TextLinks $text '../' $Targets
			if ($new -cne $text) { [IO.File]::WriteAllText($path, $new, $utf8) }
		} catch {
			# The Markdown version keeps its links; its eDoc is the source.
		}
	}
}

# ---- Markdown files ----

function Get-JobLink {
	param([object]$Job)
	if ($Job.LinkId) { "$paveLinkBase/$($Job.Source.LinkKind)/$($Job.LinkId)?lang=en-gb" }
}

function Get-StatusName {
	param([object]$Job)
	$code = $Job.Fields['Status']
	$Job.StatusName ?? $(if ($Job.Kind -eq 'WI' -and $code) { $workItemStatusNames[$code] })
}

function Get-StatusText {
	param([object]$Job)
	$code = $Job.Fields['Status']
	$name = Get-StatusName $Job
	if ($name -and $code -and $name -ne $code) { "$name ($code)" } elseif ($name) { $name } else { $code }
}

# The name of an eDoc in ediProd, which its file can change.
function Get-EDocName {
	param([object]$Doc)
	"$($Doc.FileName)$(if ($Doc.Extension) { ".$($Doc.Extension)" })"
}

function Format-LinkText {
	param([string]$Text)
	$Text.Replace('\', '\\').Replace('[', '\[').Replace(']', '\]')
}

# A failure as a Markdown quote of one line: a line break would end the quote, or a table row.
function Format-Note {
	param([string]$Text)
	"> $(ConvertTo-PaveText $Text)"
}

function Format-Cell {
	param([string]$Text)
	([string]$Text).Replace('|', '\|')
}

# A row of a table. A pipeline would drop a cell from an if without a value, so a loop writes each cell.
function Format-Row {
	param([object[]]$Cells)
	$texts = foreach ($cell in $Cells) { Format-Cell ([string]$cell) }
	"| $($texts -join ' | ') |"
}

# The name of a Markdown file of a job: WI_Description.md, CS_Conversation.md, PRJ_Notes.md, and so on.
function Get-JobFileName {
	param([object]$Job, [string]$Part = 'Description')
	"$($Job.Kind)_$Part.md"
}

function Format-EDocSection {
	param([object]$Job)
	if (-not $Job.Pk) { return 'Not read.' }
	if ($Job.DocsError) { return Format-Note $Job.DocsError }
	if (-not $Job.Docs.Count) { return 'No eDocs.' }
	$lines = [System.Collections.Generic.List[string]]::new()
	$lines.Add('| File | Markdown | Type | Added | By |')
	$lines.Add('| --- | --- | --- | --- | --- |')
	foreach ($doc in $Job.Docs) {
		# In a link, % starts an escape and # a fragment.
		$file = if ($doc.File) { "[$(Format-LinkText $doc.File)](<eDocs/$($doc.File.Replace('%', '%25').Replace('#', '%23'))>)" } else { "$(Get-EDocName $doc) (not downloaded: $(ConvertTo-PaveText $doc.Error))" }
		$type = @($doc.TypeCode, $doc.TypeName | Where-Object { $_ }) -join ' '
		if ($doc.Description -and $doc.Description -ne $doc.TypeName) { $type = @($type, $doc.Description | Where-Object { $_ }) -join '; ' }
		$added = if ($doc.Added -match '^\d{4}-\d{2}-\d{2}') { $Matches[0] } else { '' }
		$text = if ($doc.TextFile) { "[$(Format-LinkText $doc.TextFile)](<eDocs/$($doc.TextFile.Replace('%', '%25').Replace('#', '%23'))>)" } elseif ($doc.TextError) { "none: $(ConvertTo-PaveText $doc.TextError)" } else { '' }
		$lines.Add("| $(Format-Cell $file) | $(Format-Cell $text) | $(Format-Cell $type) | $added | $(Format-Cell $doc.By) |")
	}
	$lines -join "`n"
}

function Format-UtcTime {
	param([object]$Time)
	$value = [datetimeoffset]::MinValue
	if ($Time -is [datetimeoffset]) { $value = $Time }
	elseif (-not [datetimeoffset]::TryParse([string]$Time, [cultureinfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$value)) { return [string]$Time }
	$value.UtcDateTime.ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture) + ' UTC'
}

function Format-Count {
	param([int]$Count, [string]$Noun)
	"$Count $Noun$(if ($Count -ne 1) { 's' })"
}

# The Conversation part of a description file: the reason why the command could not read all of the conversation, and
# a link to the conversation file, or No messages.
function Format-ConversationSection {
	param([object]$Job)
	if (-not $Job.Pk) { return 'Not read.' }
	$lines = @(
		if ($Job.ConversationError) { Format-Note $Job.ConversationError }
		if ($Job.Messages.Count) { "[$(Format-Count $Job.Messages.Count 'message')](<$(Get-JobFileName $Job 'Conversation')>), without the system messages." }
		elseif (-not $Job.ConversationError) { 'No messages.' }
	)
	$lines -join "`n`n"
}

function Format-NotesSection {
	param([object]$Job)
	if (-not $Job.Pk) { return 'Not read.' }
	if (-not $Job.Notes.Count) { return 'No notes.' }
	"[$(Format-Count $Job.Notes.Count 'note')](<$(Get-JobFileName $Job 'Notes')>): $(@($Job.Notes | ForEach-Object { $_.Title }) -join '; ')"
}

# The conversation of a job, the oldest message first.
function Format-ConversationMarkdown {
	param([object]$Job)
	$lines = [System.Collections.Generic.List[string]]::new()
	$lines.Add("# $($Job.Number) conversation")
	$lines.Add('')
	if ($Job.ConversationError) {
		$lines.Add((Format-Note $Job.ConversationError))
		$lines.Add('')
	}
	foreach ($message in $Job.Messages) {
		$time = if ($message.Posted) { Format-UtcTime $message.Posted } else { $message.PostedText }
		$lines.Add("## $(@($time, $message.Sender, $message.Type | Where-Object { $_ }) -join ', ')")
		$lines.Add('')
		$lines.Add($(if ($message.Error) { Format-Note $message.Error } elseif ($message.Markdown) { $message.Markdown } else { 'No text.' }))
		$lines.Add('')
	}
	($lines -join "`n").TrimEnd() + "`n"
}

function Format-NotesMarkdown {
	param([object]$Job)
	$lines = [System.Collections.Generic.List[string]]::new()
	$lines.Add("# $($Job.Number) notes")
	$lines.Add('')
	foreach ($note in $Job.Notes) {
		$lines.Add("## $($note.Title)")
		$lines.Add('')
		$facts = @($(if ($note.Added) { Format-UtcTime $note.Added }), $(if ($note.By) { "by $($note.By)" }) | Where-Object { $_ }) -join ', '
		if ($facts) {
			$lines.Add("- Added: $facts")
			$lines.Add('')
		}
		$lines.Add($(if ($note.Error) { Format-Note $note.Error } elseif ($note.Markdown) { $note.Markdown } else { 'No text.' }))
		$lines.Add('')
	}
	($lines -join "`n").TrimEnd() + "`n"
}

# The Task notes part of a description file: a link to the task notes file with the types of the tasks, or No task notes.
function Format-TaskNotesSection {
	param([object]$Job)
	if (-not $Job.Pk) { return 'Not read.' }
	$lines = @(
		if ($Job.TaskNotesError) { Format-Note $Job.TaskNotesError }
		if ($Job.TaskNotes.Count) { "[$(Format-Count $Job.TaskNotes.Count 'task') with notes](<$(Get-JobFileName $Job 'TaskNotes')>): $(@($Job.TaskNotes | ForEach-Object Type | Where-Object { $_ } | Select-Object -Unique) -join ', ')" }
		elseif (-not $Job.TaskNotesError) { 'No task notes.' }
	)
	$lines -join "`n`n"
}

# The anchor of a heading as GitHub makes it: lower case, without punctuation, with a hyphen for each space, and a number
# after an anchor that the file already has.
function Get-HeadingAnchor {
	param([string]$Heading, [System.Collections.Generic.HashSet[string]]$Seen)
	$base = [regex]::Replace($Heading.ToLowerInvariant(), '[^\p{L}\p{Mn}\p{Nd}\p{Pc} -]', '').Replace(' ', '-')
	$anchor = $base
	for ($number = 1; -not $Seen.Add($anchor); $number++) { $anchor = "$base-$number" }
	$anchor
}

# The heading of each task in the task notes file, and its anchor, which the task list of the workflows file links.
function Set-TaskNoteHeadings {
	param([object]$Job)
	$seen = [System.Collections.Generic.HashSet[string]]::new()
	$null = Get-HeadingAnchor "$($Job.Number) task notes" $seen
	foreach ($task in $Job.TaskNotes) {
		$heading = @($task.Sequence, $task.Type, $task.Title | Where-Object { $null -ne $_ -and "$_" -ne '' }) -join ' '
		$task | Add-Member -NotePropertyName Heading -NotePropertyValue $(if ($heading) { $heading } else { 'Task' }) -Force
		$task.Anchor = Get-HeadingAnchor $task.Heading $seen
	}
}

# The notes of the tasks of the workflows of a job, the oldest completed task first.
function Format-TaskNotesMarkdown {
	param([object]$Job)
	$names = @{}
	foreach ($workflow in $Job.Workflows) { $names[$workflow.Pk] = Get-WorkflowName $workflow }
	$lines = [System.Collections.Generic.List[string]]::new()
	$lines.Add("# $($Job.Number) task notes")
	$lines.Add('')
	$workflowsFile = Get-JobFileName $Job 'Workflows'
	$lines.Add("The notes of the tasks of the workflows of the $($Job.Source.Name), the oldest completed task first. $(if ($Job.WorkflowsRead) { "[$workflowsFile](<$workflowsFile>) lists all tasks. " })Each heading is the sequence, the type, and the description of the task.")
	$lines.Add('')
	foreach ($task in $Job.TaskNotes) {
		$lines.Add("## $($task.Heading ?? (@($task.Type, $task.Title | Where-Object { $_ }) -join ' '))")
		$lines.Add('')
		$facts = @(
			$(if ($task.Workflow -and $names[$task.Workflow]) { "workflow $($names[$task.Workflow])" })
			$(if ($task.Status) { "status $(Get-TaskStatusText $task)" })
			$(if ($task.Assignee) { "assignee $($task.Assignee)" })
			$(if (ConvertTo-Time $task.Completed) { "completed $(Format-UtcTime $task.Completed)" })
		) | Where-Object { $_ }
		if ($facts) {
			$lines.Add("- Task: $($facts -join ', ')")
			$lines.Add('')
		}
		$lines.Add($(if ($task.Error) { Format-Note $task.Error } elseif ($task.Markdown) { $task.Markdown } else { 'No text.' }))
		$lines.Add('')
	}
	($lines -join "`n").TrimEnd() + "`n"
}

# A time in a table, in UTC: the date, or the date and the time.
function Format-TableTime {
	param([object]$Time, [switch]$Date)
	$value = ConvertTo-Time ([string]$Time)
	if (-not $value) { return '' }
	$value.UtcDateTime.ToString($(if ($Date) { 'yyyy-MM-dd' } else { 'yyyy-MM-dd HH:mm' }), [cultureinfo]::InvariantCulture)
}

# A duration of ediProd in minutes, such as 1h 30m.
function Format-Minutes {
	param([object]$Minutes)
	if ($null -eq $Minutes -or [string]$Minutes -eq '') { return '' }
	$total = [int][Math]::Round([double]$Minutes)
	$hours = [Math]::Floor($total / 60)
	$rest = $total % 60
	if (-not $hours) { return "${rest}m" }
	"${hours}h$(if ($rest) { " ${rest}m" })"
}

function Get-WorkflowStatusText {
	param([string]$Code)
	$name = if ($Code) { $workflowStatusNames[$Code] }
	if ($name) { "$name ($Code)" } else { $Code }
}

# The status of a task by its code, as ediProd shows it; PAVE names some statuses by the state of the board, such as
# ReadyToStart.
function Get-TaskStatusText {
	param([object]$Task)
	$name = $(if ($Task.Status) { $taskStatusNames[[string]$Task.Status] }) ?? $Task.Pave.StatusName
	$name ?? $Task.Status
}

function Get-WorkflowName {
	param([object]$Workflow)
	$Workflow.Title ?? "Workflow $($Workflow.Pk)"
}

# The link of the job of a workflow of another job: a work item, a project, or an incident, whose PAVE incident is the
# parent of its workflows.
function Get-OtherJobLink {
	param([object]$Node)
	$kind = switch ([string]$Node.ParentType) { 'WorkItem' { 'WorkItem' } 'Project' { 'Project' } 'IncidentMain' { 'SupportIncident' } }
	if ($kind -and $Node.ParentId) { "$paveLinkBase/$kind/$($Node.ParentId)?lang=en-gb" }
}

# The name of a workflow at an end of a link: a workflow of the job by its title, the header of the job, or a
# workflow of another job with the number of that job.
function Get-LinkEndName {
	param([object]$Job, [string]$Key, [hashtable]$Own, [hashtable]$Others)
	if ($Job.JobWorkflow -and $Key -eq $Job.JobWorkflow.Pk) { return "$($Job.Number) (the job)" }
	if ($Own[$Key]) { return Get-WorkflowName $Own[$Key] }
	$node = $Others[$Key]
	if (-not $node) { return "workflow $Key" }
	$name = if ($node.IsJob) { '(the job)' } elseif ($node.Title) { $node.Title } else { "workflow $($Key.Substring(0, 8))" }
	"$($node.Job ?? 'another job') $name"
}

# The number of tasks of a workflow by state, such as "12: 10 closed, 2 open".
function Format-TaskCounts {
	param([object[]]$Tasks)
	if (-not $Tasks.Count) { return '0' }
	$closed = @($Tasks | Where-Object Status -EQ 'CLS').Count
	$cancelled = @($Tasks | Where-Object Status -EQ 'CAN').Count
	$open = $Tasks.Count - $closed - $cancelled
	$parts = @($(if ($closed) { "$closed closed" }), $(if ($cancelled) { "$cancelled cancelled" }), $(if ($open) { "$open open" }) | Where-Object { $_ })
	"$($Tasks.Count): $($parts -join ', ')"
}

# The facts of a workflow or of the header of the job, one line each.
function Format-WorkflowFacts {
	param([object]$Workflow)
	$lines = [System.Collections.Generic.List[string]]::new()
	$lines.Add("- Key: $($Workflow.Pk)$(if ($Workflow.Type) { ", type $($Workflow.Type)" })")
	$state = @(
		$(if ($Workflow.Status) { "status $(Get-WorkflowStatusText $Workflow.Status)" })
		$(if ($Workflow.Board) { "board $($Workflow.Board)" })
		$(if ($Workflow.Constraint) { "constraint $($Workflow.Constraint)" })
		$(if ($Workflow.ReadyFor) { "ready for $($Workflow.ReadyFor)" })
		$(if ($Workflow.Standby) { 'on standby' })
		$(if ($Workflow.Active -eq $false) { 'not active' })
	) | Where-Object { $_ }
	if ($state) { $lines.Add("- State: $($state -join ', ')") }
	$times = @(
		$(if (ConvertTo-Time $Workflow.Created) { "created $(Format-UtcTime $Workflow.Created)$(if ($Workflow.CreatedBy) { " by $($Workflow.CreatedBy)" })" })
		$(if (ConvertTo-Time $Workflow.Released) { "released $(Format-UtcTime $Workflow.Released)" })
		$(if (ConvertTo-Time $Workflow.Completed) { "completed $(Format-UtcTime $Workflow.Completed)" })
		$(if (ConvertTo-Time $Workflow.EarliestStart) { "earliest start $(Format-UtcTime $Workflow.EarliestStart)" })
		$(if (ConvertTo-Time $Workflow.AgreedDelivery) { "agreed delivery $(Format-UtcTime $Workflow.AgreedDelivery)" })
		$(if (ConvertTo-Time $Workflow.Due) { "due $(Format-UtcTime $Workflow.Due)" })
	) | Where-Object { $_ }
	if ($times) { $lines.Add("- Times: $($times -join ', ')") }
	$plan = @(
		$(if ($Workflow.PlannedMinutes) { "planned $(Format-Minutes $Workflow.PlannedMinutes)" })
		$(if ($null -ne $Workflow.RemainingMinutes -and $Workflow.RemainingMinutes -gt 0) { "remaining $(Format-Minutes $Workflow.RemainingMinutes)" })
		$(if ($null -ne $Workflow.LowestOpenSequence) { "lowest open sequence $($Workflow.LowestOpenSequence)" })
		$(if ($Workflow.ReleaseGroup) { "release group $(@($Workflow.ReleaseGroup, $Workflow.ReleaseGroupName | Where-Object { $_ }) -join ' ')" })
	) | Where-Object { $_ }
	if ($plan) { $lines.Add("- Plan: $($plan -join ', ')") }
	foreach ($message in @($Workflow.DetailError, $Workflow.TasksError, $Workflow.LinksError | Where-Object { $_ })) { $lines.Add(''); $lines.Add((Format-Note $message)) }
	$lines
}

# The tasks of a workflow as a table, in the order of ediProd: the sequence, the description, and the time of creation.
# The Notes column links the parts of the task notes file.
function Format-TaskTable {
	param([object[]]$Tasks, [string]$NotesFile)
	$lines = [System.Collections.Generic.List[string]]::new()
	$lines.Add('| Seq | Type | Task | Status | Assignee | Capability | Estimate | Actual | Created | Completed | Notes |')
	$lines.Add('| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |')
	foreach ($task in @($Tasks | Sort-Object { [int]($_.Sequence ?? [int]::MaxValue) }, Title, { (ConvertTo-Time $_.Created) ?? [datetimeoffset]::MaxValue })) {
		$pave = $task.Pave
		$status = Get-TaskStatusText $task
		if ($pave.Startable -eq $true -and $task.Status -notin 'CLS', 'CAN') { $status = "$status, can start" }
		$estimate = if ($pave -and ($pave.Low -or $pave.High)) { "$(Format-Minutes $pave.Low) / $(Format-Minutes $pave.Standard) / $(Format-Minutes $pave.High)" }
		$notes = if ($task.Anchor) { "[notes](<$NotesFile#$($task.Anchor)>)" } elseif ($task.Error) { 'not read' }
		$lines.Add((Format-Row @($task.Sequence, $task.Type, $task.Title, $status, ($task.Assignee ?? $pave.Assignee), $pave.Capability, $estimate, (Format-Minutes $(if ($pave.Actual) { $pave.Actual })), (Format-TableTime $task.Created -Date), (Format-TableTime $task.Completed), $notes)))
	}
	$lines
}

# The workflows of a job, their links, their tasks, and the people of the tasks.
function Format-WorkflowsMarkdown {
	param([object]$Job)
	$own = @{}
	foreach ($workflow in $Job.Workflows) { $own[$workflow.Pk] = $workflow }
	$others = @{}
	foreach ($node in $Job.OtherWorkflows) { $others[$node.Pk] = $node }
	$ownKeys = @($own.Keys) + @($Job.JobWorkflow.Pk | Where-Object { $_ })
	$lines = [System.Collections.Generic.List[string]]::new()
	$lines.Add("# $($Job.Number) workflows")
	$lines.Add('')
	$taskNotesFile = Get-JobFileName $Job 'TaskNotes'
	$lines.Add("The workflows of the $($Job.Source.Name), their links, their tasks, and the people of the tasks. Times are in UTC. An estimate is low / standard / high.$(if ($Job.TaskNotes.Count) { " [$taskNotesFile](<$taskNotesFile>) holds the notes of the tasks." }) context.json holds the keys of the tasks.")
	foreach ($message in $Job.WorkflowErrors) { $lines.Add(''); $lines.Add((Format-Note $message)) }
	$lines.Add('')
	$lines.Add('## Workflows')
	$lines.Add('')
	$lines.Add('In the order of their links: a workflow comes after the workflows that it waits for.')
	$lines.Add('')
	$lines.Add('| Workflow | Status | Board | Tasks | Released | Completed |')
	$lines.Add('| --- | --- | --- | --- | --- | --- |')
	foreach ($workflow in $Job.Workflows) {
		$tasks = @($Job.Tasks | Where-Object Workflow -EQ $workflow.Pk)
		$status = Get-WorkflowStatusText $workflow.Status
		if ($workflow.Constraint) { $status = "$status, constraint $($workflow.Constraint)" }
		$lines.Add((Format-Row @((Get-WorkflowName $workflow), $status, $workflow.Board, (Format-TaskCounts $tasks), (Format-TableTime $workflow.Released), (Format-TableTime $workflow.Completed))))
	}
	if ($Job.JobWorkflow.Status) {
		$lines.Add('')
		$lines.Add("The header of the job, which holds its links to other jobs:")
		$lines.Add('')
		foreach ($line in @(Format-WorkflowFacts $Job.JobWorkflow)) { $lines.Add($line) }
	}

	$lines.Add('')
	$lines.Add('## Links')
	$lines.Add('')
	$lines.Add("A link leads from a workflow to the workflow that waits for it: from its prerequisite (DEP) or from its child (PCH). The type shows where ediProd gives it.")
	# The links of the job follow the order of its workflows; the header of the job comes first.
	$position = @{}
	if ($Job.JobWorkflow) { $position[$Job.JobWorkflow.Pk] = -1 }
	for ($index = 0; $index -lt $Job.Workflows.Count; $index++) { $position[$Job.Workflows[$index].Pk] = $index }
	$place = { param($Key) if ($position.ContainsKey($Key)) { $position[$Key] } else { [int]::MaxValue } }
	$inner = @($Job.WorkflowLinks | Where-Object { $_.From -in $ownKeys -and $_.To -in $ownKeys } | Sort-Object { & $place $_.From }, { & $place $_.To })
	$direct = @($Job.WorkflowLinks | Where-Object { ($_.From -in $ownKeys) -ne ($_.To -in $ownKeys) } | Sort-Object { [Math]::Min((& $place $_.From), (& $place $_.To)) }, { $others[$_.From].Job ?? $others[$_.To].Job })
	$further = @($Job.WorkflowLinks | Where-Object { $_.From -notin $ownKeys -and $_.To -notin $ownKeys })
	$format = { param($Link) "- $(Get-LinkEndName $Job $Link.From $own $others) → $(Get-LinkEndName $Job $Link.To $own $others)$(if ($Link.Type) { " ($($Link.Type))" })" }
	if (-not $Job.WorkflowLinks.Count) {
		$lines.Add('')
		$lines.Add('No links.')
	}
	if ($inner.Count) {
		$lines.Add('')
		$lines.Add("### In the $($Job.Source.Name)")
		$lines.Add('')
		foreach ($link in $inner) { $lines.Add((& $format $link)) }
	}
	if ($direct.Count) {
		$lines.Add('')
		$lines.Add('### With other jobs')
		$lines.Add('')
		foreach ($link in $direct) { $lines.Add((& $format $link)) }
		$lines.Add('')
		$lines.Add('| Job | Title of the job | Workflow | Status | Board |')
		$lines.Add('| --- | --- | --- | --- | --- |')
		foreach ($node in @($Job.OtherWorkflows | Where-Object Direct)) {
			$link = Get-OtherJobLink $node
			$jobCell = if ($link -and $node.Job) { "[$($node.Job)]($link)" } else { $node.Job }
			$name = if ($node.IsJob) { '(the job)' } elseif ($node.Title) { $node.Title } elseif ($node.DetailError) { 'not read' } else { "workflow $($node.Pk)" }
			$lines.Add((Format-Row @($jobCell, $node.JobTitle, $name, $node.StatusText, $node.Board)))
		}
	}
	if ($further.Count) {
		$lines.Add('')
		$lines.Add("### After the other jobs")
		$lines.Add('')
		$lines.Add("The links between other workflows that these links lead to or come from$(if ($further.Count -gt $furtherLinkLimit) { ", the first $furtherLinkLimit of $($further.Count)" }):")
		$lines.Add('')
		foreach ($link in @($further | Select-Object -First $furtherLinkLimit)) { $lines.Add((& $format $link)) }
	}

	$lines.Add('')
	$lines.Add('## Tasks')
	$groups = @(foreach ($workflow in $Job.Workflows) { [pscustomobject]@{ Title = Get-WorkflowName $workflow; Workflow = $workflow; Tasks = @($Job.Tasks | Where-Object Workflow -EQ $workflow.Pk) } })
	$rest = @($Job.Tasks | Where-Object { -not $_.Workflow -or -not $own.ContainsKey($_.Workflow) })
	if ($rest.Count) { $groups += [pscustomobject]@{ Title = 'Other tasks of the job'; Workflow = $null; Tasks = $rest } }
	if (-not $groups.Count) {
		$lines.Add('')
		$lines.Add($(if ($Job.TaskNotesError) { Format-Note $Job.TaskNotesError } else { 'No tasks.' }))
	}
	elseif ($Job.TaskNotesError) {
		$lines.Add('')
		$lines.Add((Format-Note $Job.TaskNotesError))
	}
	foreach ($group in $groups) {
		$lines.Add('')
		$lines.Add("### $($group.Title)")
		$lines.Add('')
		if ($group.Workflow) {
			foreach ($line in @(Format-WorkflowFacts $group.Workflow)) { $lines.Add($line) }
			$lines.Add('')
		}
		if ($group.Tasks.Count) { foreach ($line in @(Format-TaskTable $group.Tasks (Get-JobFileName $Job 'TaskNotes'))) { $lines.Add($line) } } else { $lines.Add('No tasks.') }
	}
	$types = @($Job.Tasks | Where-Object { $_.Pave.TypeName } | ForEach-Object { "$($_.Pave.Type) $($_.Pave.TypeName)" } | Sort-Object -Unique)
	$capabilities = @($Job.Tasks | Where-Object { $_.Pave.Capability } | ForEach-Object { "$($_.Pave.Capability)$(if ($_.Pave.CapabilityName) { " $($_.Pave.CapabilityName)" })" } | Sort-Object -Unique)
	if ($types.Count -or $capabilities.Count) {
		$lines.Add('')
		if ($types.Count) { $lines.Add("- Task types: $($types -join '; ')") }
		if ($capabilities.Count) { $lines.Add("- Capabilities: $($capabilities -join '; ')") }
	}

	$lines.Add('')
	$lines.Add('## People')
	$lines.Add('')
	$lines.Add('The assignees and the authors of the tasks, the workflows, and the notes. The key is the key of the staff member in ediProd.')
	if ($Job.StaffError) { $lines.Add(''); $lines.Add((Format-Note $Job.StaffError)) }
	$lines.Add('')
	if (-not $Job.Staff.Count) { $lines.Add('No people.') }
	else {
		$lines.Add('| Code | Name | Key | Active |')
		$lines.Add('| --- | --- | --- | --- |')
		foreach ($person in $Job.Staff) {
			$active = if ($null -eq $person.Active) { '' } elseif ($person.Active) { 'yes' } else { 'no' }
			$lines.Add((Format-Row @($person.Code, $person.Name, $person.Key, $active)))
		}
	}
	($lines -join "`n").TrimEnd() + "`n"
}

# The Workflows part of a description file: a link to the workflows file with the workflows and their states.
function Format-WorkflowsSection {
	param([object]$Job)
	if (-not $Job.Pk) { return 'Not read.' }
	$lines = @(
		foreach ($message in $Job.WorkflowErrors) { Format-Note $message }
		if ($Job.Workflows.Count -or $Job.Tasks.Count) {
			$names = @(foreach ($workflow in $Job.Workflows) {
				$facts = @(($workflowStatusNames[[string]$workflow.Status] ?? $workflow.Status), $workflow.Board | Where-Object { $_ }) -join ', '
				"$(Get-WorkflowName $workflow)$(if ($facts) { " ($facts)" })"
			})
			$others = @($Job.OtherWorkflows | Where-Object Direct).Count
			"[$(Format-Count $Job.Workflows.Count 'workflow') and $(Format-Count $Job.Tasks.Count 'task')](<$(Get-JobFileName $Job 'Workflows')>)$(if ($names) { ": $($names -join '; ')" }).$(if ($others) { " Links with $(Format-Count $others 'workflow') of other jobs." })"
		}
		elseif (-not $Job.WorkflowErrors.Count) { 'No workflows.' }
	)
	$lines -join "`n`n"
}

# The GitHub links part of a description file: each pull request and file of the links, with its copy, and the texts
# that mention it.
function Format-GitHubSection {
	param([object[]]$Links)
	if (-not $Links.Count) { return 'No links to pull requests or files on GitHub.' }
	$lines = foreach ($link in $Links) {
		$sources = "Mentioned in: $($link.Sources -join ', ')."
		$reason = if ($link.Error) { ConvertTo-PaveText $link.Error } elseif ($link.NotSaved) { $link.NotSaved }
		$state = if ($reason) { "Not saved: $($reason.TrimEnd('.'))." }
		if ($link.Kind -eq 'PR') {
			$name = "$($link.Owner)/$($link.Repository)#$($link.Number)"
			# A title such as List<T> is text, not HTML.
			$title = if ($link.Title) { (Format-LinkText (ConvertTo-PaveText $link.Title)).Replace('<', '\<').Replace('>', '\>').TrimEnd('.') }
			if ($link.Saved) { "- Pull request $(Format-LocalLink $name $link.Target)$(if ($title) { ": $title" }). $sources" }
			else { "- Pull request [$name]($($link.Url)). $state $sources" }
		} else {
			$name = "$($link.Owner)/$($link.Repository)/$($link.Rest)"
			if ($link.Saved) { "- File $(Format-LocalLink (Format-LinkText $name) $link.Target). $sources" }
			else { "- File [$(Format-LinkText $name)]($($link.Url)). $state $sources" }
		}
	}
	$lines -join "`n"
}

function Format-RelatedSection {
	param([object]$Related)
	$lines = [System.Collections.Generic.List[string]]::new()
	foreach ($message in $Related.Errors) { $lines.Add((Format-Note $message)); $lines.Add('') }
	$groups = [ordered]@{ WI = 'Work items'; CS = 'Incidents'; PRJ = 'Projects'; Issue = 'Issues'; Diagram = 'Diagrams' }
	foreach ($kind in $groups.Keys) {
		$items = @($Related.Items | Where-Object Kind -EQ $kind)
		if (-not $items.Count) { continue }
		$lines.Add("### $($groups[$kind])")
		$lines.Add('')
		foreach ($item in $items) {
			$line = if ($kind -eq 'Issue') {
				"- Issue $($item.Number): $($item.Title)"
			} elseif ($kind -eq 'Diagram') {
				$title = (Format-LinkText ($item.Title ?? 'Diagram'))
				if ($item.LinkId) { "- [$title]($paveLinkBase/NetworkDiagram/$($item.LinkId)?lang=en-gb)" } else { "- $title" }
			} else {
				$state = if ($item.Fields['PAVE state']) { "PAVE state $($item.Fields['PAVE state'])" }
				$facts = @($item.Relation, ($item.StatusName ?? (Get-StatusText $item)), $state | Where-Object { $_ }) -join ', '
				$text = "$($item.Title)$(if ($facts) { " ($facts)" })"
				if ($item.Saved) { "- [$($item.Number)](<Related/$($item.Number)/$(Get-JobFileName $item)>) $text" }
				else {
					$link = Get-JobLink $item
					$label = @($(if ($link) { "[$($item.Number)]($link)" } else { $item.Number }), $text | Where-Object { $_ }) -join ' '
					"- $($label.TrimEnd('.')). Not saved: GetContext saves only the first $relatedLimit related work items, incidents, and projects."
				}
			}
			$lines.Add($line.TrimEnd())
		}
		$lines.Add('')
	}
	if (-not $lines.Count) { return 'No related items.' }
	($lines -join "`n").TrimEnd()
}

function Format-JobMarkdown {
	param([object]$Job, [object]$Root, [object]$Related, [object[]]$Links)
	$lines = [System.Collections.Generic.List[string]]::new()
	$lines.Add("# $(@($Job.Number, $Job.Title | Where-Object { $_ }) -join ' ')")
	$lines.Add('')
	$link = Get-JobLink $Job
	if ($link) { $lines.Add("- Link: $link") }
	$status = Get-StatusText $Job
	if ($status) { $lines.Add("- Status: $status") }
	foreach ($name in $Job.Fields.Keys) {
		if ($name -ne 'Status') { $lines.Add("- $($name): $($Job.Fields[$name])") }
	}
	if ($Job -ne $Root) {
		$lines.Add($(if ($Job.Relation) { "- Relation to $($Root.Number): $($Job.Relation)" } else { "- Related to: $($Root.Number)" }))
	}
	if ($Job.LookupError) {
		$lines.Add('')
		$lines.Add((Format-Note $Job.LookupError))
	}
	$lines.Add('')
	$lines.Add('## Description')
	$lines.Add('')
	$lines.Add($(if (-not $Job.Pk) { 'Not read.' } elseif ($Job.DescriptionError) { Format-Note $Job.DescriptionError } elseif ($Job.Description) { $Job.Description } else { 'No description.' }))
	$lines.Add('')
	$lines.Add('## eDocs')
	$lines.Add('')
	$lines.Add((Format-EDocSection $Job))
	$lines.Add('')
	$lines.Add('## Conversation')
	$lines.Add('')
	$lines.Add((Format-ConversationSection $Job))
	$lines.Add('')
	$lines.Add('## Notes')
	$lines.Add('')
	$lines.Add((Format-NotesSection $Job))
	# Only the job of the command line has workflows, task notes, and GitHub links; its related items have none.
	if ($Job.WorkflowsRead) {
		$lines.Add('')
		$lines.Add('## Workflows')
		$lines.Add('')
		$lines.Add((Format-WorkflowsSection $Job))
	}
	if ($Job.TaskNotesRead) {
		$lines.Add('')
		$lines.Add('## Task notes')
		$lines.Add('')
		$lines.Add((Format-TaskNotesSection $Job))
		$lines.Add('')
		$lines.Add('## GitHub links')
		$lines.Add('')
		$lines.Add((Format-GitHubSection $Links))
	}
	if ($Related) {
		$lines.Add('')
		$lines.Add('## Related items')
		$lines.Add('')
		$lines.Add((Format-RelatedSection $Related))
	}
	($lines -join "`n") + "`n"
}

# ---- Problems and context.json ----

# A part that could not be read or converted. Part is one of: relatedItems, lookup, description, eDocList, eDocDownload,
# eDocMarkdown, conversation, notes, taskNotes, workflows, staff, pullRequest, gitHubFile; EDoc names the eDoc of
# eDocDownload and eDocMarkdown.
function New-Problem {
	param([string]$Number, [string]$Part, [string]$EDoc, [string]$Message)
	[pscustomobject]@{ Number = $Number; Part = $Part; EDoc = $(if ($EDoc) { $EDoc }); Message = $Message }
}

function Format-Problem {
	param([object]$Problem)
	if ($Problem.Part -eq 'eDocMarkdown') { "$($Problem.Number): no Markdown of $($Problem.EDoc): $($Problem.Message)" } else { "$($Problem.Number): $($Problem.Message)" }
}

function Get-JobProblems {
	param([object]$Job)
	if ($Job.LookupError) { New-Problem $Job.Number 'lookup' $null $Job.LookupError }
	if ($Job.DescriptionError) { New-Problem $Job.Number 'description' $null $Job.DescriptionError }
	if ($Job.DocsError) { New-Problem $Job.Number 'eDocList' $null $Job.DocsError }
	foreach ($doc in @($Job.Docs | Where-Object Error)) { New-Problem $Job.Number 'eDocDownload' (Get-EDocName $doc) $doc.Error }
	foreach ($doc in @($Job.Docs | Where-Object TextError)) { New-Problem $Job.Number 'eDocMarkdown' $doc.File $doc.TextError }
	if ($Job.ConversationError) { New-Problem $Job.Number 'conversation' $null $Job.ConversationError }
	# One failure of pandoc fails all messages and notes, so each reason is one problem.
	foreach ($group in @($Job.Messages | Where-Object Error | Group-Object Error)) {
		$which = if ($group.Count -eq 1) { "The message of $(Format-UtcTime $group.Group[0].PostedText)" } else { "$($group.Count) messages" }
		New-Problem $Job.Number 'conversation' $null "${which}: $($group.Name)"
	}
	foreach ($group in @($Job.Notes | Where-Object Error | Group-Object Error)) {
		# The reason of a failed read already names the note.
		$title = "'$($group.Group[0].Title)'"
		$message = if ($group.Count -gt 1) { "$($group.Count) notes: $($group.Name)" } elseif ($group.Name.Contains($title)) { $group.Name } else { "The note ${title}: $($group.Name)" }
		New-Problem $Job.Number 'notes' $null $message
	}
	foreach ($message in $Job.WorkflowErrors) { New-Problem $Job.Number 'workflows' $null $message }
	if ($Job.StaffError) { New-Problem $Job.Number 'staff' $null $Job.StaffError }
	if ($Job.TaskNotesError) { New-Problem $Job.Number 'taskNotes' $null $Job.TaskNotesError }
	foreach ($group in @($Job.TaskNotes | Where-Object Error | Group-Object Error)) {
		$which = if ($group.Count -eq 1) { "The notes of the task $($group.Group[0].Type)" } else { "The notes of $($group.Count) tasks" }
		New-Problem $Job.Number 'taskNotes' $null "${which}: $($group.Name)"
	}
}

function Get-ContextProblems {
	param([object]$Root, [object[]]$Jobs, [object]$Related, [object[]]$Links)
	foreach ($message in $Related.Errors) { New-Problem $Root.Number 'relatedItems' $null $message }
	foreach ($job in @($Root) + @($Jobs)) { Get-JobProblems $job }
	# A link after the limits is not a problem: the description file lists it.
	foreach ($link in @($Links | Where-Object Error)) { New-Problem $Root.Number $(if ($link.Kind -eq 'PR') { 'pullRequest' } else { 'gitHubFile' }) $null $link.Error }
}

# A job for context.json. Its paths are relative to the folder of the context, with forward slashes.
function ConvertTo-JobData {
	param([object]$Job, [string]$Prefix)
	$fields = [ordered]@{}
	foreach ($name in $Job.Fields.Keys) { if ($name -ne 'Status') { $fields[$name] = $Job.Fields[$name] } }
	[ordered]@{
		kind = $Job.Kind
		number = $Job.Number
		key = $Job.Pk
		title = $Job.Title
		link = Get-JobLink $Job
		status = $Job.Fields['Status']
		statusName = Get-StatusName $Job
		fields = $fields
		relation = $Job.Relation
		saved = [bool]$Job.Saved
		descriptionFile = $(if ($Job.Saved) { "$Prefix$(Get-JobFileName $Job)" })
		lookupError = $Job.LookupError
		descriptionError = $Job.DescriptionError
		eDocsError = $Job.DocsError
		conversationFile = $(if ($Job.Messages.Count) { "$Prefix$(Get-JobFileName $Job 'Conversation')" })
		conversationMessages = $(if ($Job.Pk) { $Job.Messages.Count })
		conversationError = $Job.ConversationError
		notesFile = $(if ($Job.Notes.Count) { "$Prefix$(Get-JobFileName $Job 'Notes')" })
		notesCount = $(if ($Job.Pk) { $Job.Notes.Count })
		taskNotesFile = $(if ($Job.TaskNotes.Count) { "$Prefix$(Get-JobFileName $Job 'TaskNotes')" })
		taskNotesCount = $(if ($Job.TaskNotesRead) { $Job.TaskNotes.Count })
		taskNotesError = $Job.TaskNotesError
		workflowsFile = $(if ($Job.Workflows.Count -or $Job.Tasks.Count) { "$Prefix$(Get-JobFileName $Job 'Workflows')" })
		eDocs = @(foreach ($doc in $Job.Docs) {
			[ordered]@{
				id = $doc.Id
				name = Get-EDocName $doc
				file = $(if ($doc.File) { "${Prefix}eDocs/$($doc.File)" })
				markdown = $(if ($doc.TextFile) { "${Prefix}eDocs/$($doc.TextFile)" })
				type = $doc.TypeCode
				typeName = $doc.TypeName
				description = $doc.Description
				added = $(if ($doc.Added) { $doc.Added })
				by = $doc.By
				error = $doc.Error
				markdownError = $doc.TextError
			}
		})
	}
}

function ConvertTo-WholeNumber {
	param([object]$Value)
	if ($null -ne $Value -and [string]$Value -ne '') { [int][Math]::Round([double]$Value) }
}

function ConvertTo-TimeText {
	param([object]$Value)
	if (ConvertTo-Time ([string]$Value)) { [string]$Value }
}

# A workflow, or the header of the job, for context.json.
function ConvertTo-WorkflowData {
	param([object]$Workflow, [object[]]$Tasks)
	$data = [ordered]@{
		key = $Workflow.Pk; title = $Workflow.Title; type = $Workflow.Type
		status = $Workflow.Status; statusName = $(if ($Workflow.Status) { $workflowStatusNames[[string]$Workflow.Status] })
		board = $Workflow.Board; constraint = $Workflow.Constraint; readyFor = $Workflow.ReadyFor
		active = $Workflow.Active; standby = $Workflow.Standby
		releaseGroup = $Workflow.ReleaseGroup; releaseGroupName = $Workflow.ReleaseGroupName
		created = ConvertTo-TimeText $Workflow.Created; createdBy = $Workflow.CreatedBy; released = ConvertTo-TimeText $Workflow.Released
		completed = ConvertTo-TimeText $Workflow.Completed; earliestStart = ConvertTo-TimeText $Workflow.EarliestStart
		agreedDelivery = ConvertTo-TimeText $Workflow.AgreedDelivery; due = ConvertTo-TimeText $Workflow.Due
		plannedMinutes = ConvertTo-WholeNumber $Workflow.PlannedMinutes; remainingMinutes = ConvertTo-WholeNumber $Workflow.RemainingMinutes
		lowestOpenSequence = $Workflow.LowestOpenSequence
		errors = @($Workflow.DetailError, $Workflow.TasksError, $Workflow.LinksError | Where-Object { $_ })
	}
	if ($null -ne $Tasks) { $data.tasks = @(ConvertTo-TaskData $Tasks) }
	$data
}

# Tasks for context.json, in the order of ediProd.
function ConvertTo-TaskData {
	param([object[]]$Tasks)
	foreach ($task in @($Tasks | Sort-Object { [int]($_.Sequence ?? [int]::MaxValue) }, Title)) {
		$pave = $task.Pave
		[ordered]@{
			key = $task.Pk; workflow = $task.Workflow; sequence = $task.Sequence; type = $task.Type; typeName = $pave.TypeName; description = $task.Title
			status = $task.Status; statusName = Get-TaskStatusText $task; startable = $pave.Startable
			assignee = $task.Assignee ?? $pave.Assignee; capability = $pave.Capability; capabilityName = $pave.CapabilityName
			lowEstimateMinutes = ConvertTo-WholeNumber $pave.Low; standardEstimateMinutes = ConvertTo-WholeNumber $pave.Standard
			highEstimateMinutes = ConvertTo-WholeNumber $pave.High; estimateFactor = $pave.Factor; actualMinutes = ConvertTo-WholeNumber $pave.Actual
			created = ConvertTo-TimeText $task.Created; createdBy = $task.CreatedBy; completed = ConvertTo-TimeText $task.Completed
			hasNotes = [bool]($task.Anchor -or $task.Error -or $pave.HasNotes); notesAnchor = $task.Anchor; notesError = $task.Error
		}
	}
}

# The workflows of the job for context.json: the workflows with their tasks, the header of the job, the links, the
# workflows of other jobs in the links, and the tasks without a workflow of the job.
function ConvertTo-WorkflowsData {
	param([object]$Job)
	if (-not $Job.WorkflowsRead) { return $null }
	$keys = @($Job.Workflows | ForEach-Object Pk)
	[ordered]@{
		job = $(if ($Job.JobWorkflow) { ConvertTo-WorkflowData $Job.JobWorkflow $null })
		items = @(foreach ($workflow in $Job.Workflows) { ConvertTo-WorkflowData $workflow @($Job.Tasks | Where-Object Workflow -EQ $workflow.Pk) })
		otherTasks = @(ConvertTo-TaskData @($Job.Tasks | Where-Object { -not $_.Workflow -or $_.Workflow -notin $keys }))
		links = @(foreach ($link in $Job.WorkflowLinks) { [ordered]@{ from = $link.From; to = $link.To; type = $link.Type } })
		otherWorkflows = @(foreach ($node in $Job.OtherWorkflows) {
			[ordered]@{
				key = $node.Pk; job = $node.Job; jobTitle = $node.JobTitle; jobLink = Get-OtherJobLink $node; isJob = $node.IsJob
				title = $node.Title; status = $node.StatusText; board = $node.Board; direct = [bool]$node.Direct; depth = $node.Depth; error = $node.DetailError
			}
		})
	}
}

# The context as JSON, for scripts: the source, the job and its related jobs with their files and the results of their
# downloads and conversions, the workflows and the people of the job, the related issues and diagrams, and every
# problem. Schema 1 had the work item in workItem; schema 2 has the job, of any kind, in job.
function Format-ContextJson {
	param([object]$Root, [object[]]$Jobs, [object]$Related, [object[]]$Problems, [object[]]$Links)
	$context = [ordered]@{
		schemaVersion = 2
		createdAt = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
		source = 'ediProd'
		job = ConvertTo-JobData $Root ''
		workflows = ConvertTo-WorkflowsData $Root
		staff = @(foreach ($person in $Root.Staff) { [ordered]@{ code = $person.Code; name = $person.Name; key = $person.Key; active = $person.Active } })
		related = @(foreach ($job in $Jobs) { ConvertTo-JobData $job "Related/$($job.Number)/" })
		issues = @(foreach ($item in @($Related.Items | Where-Object Kind -EQ 'Issue')) { [ordered]@{ number = $item.Number; title = $item.Title } })
		diagrams = @(foreach ($item in @($Related.Items | Where-Object Kind -EQ 'Diagram')) {
			[ordered]@{ title = $item.Title; link = $(if ($item.LinkId) { "$paveLinkBase/NetworkDiagram/$($item.LinkId)?lang=en-gb" }) }
		})
		gitHub = [ordered]@{
			pullRequests = @(foreach ($link in @($Links | Where-Object Kind -EQ 'PR')) {
				[ordered]@{
					url = $link.Url; repository = "$($link.Owner)/$($link.Repository)"; number = $link.Number; title = $link.Title
					folder = $(if ($link.Saved) { $link.Target -replace '/PR\.md$' }); saved = [bool]$link.Saved; sources = @($link.Sources); error = $link.Error; notSaved = $link.NotSaved
				}
			})
			files = @(foreach ($link in @($Links | Where-Object Kind -EQ 'File')) {
				[ordered]@{
					url = $link.Url; repository = "$($link.Owner)/$($link.Repository)"; ref = $link.Ref; path = $link.Path
					file = $link.Target; saved = [bool]$link.Saved; sources = @($link.Sources); error = $link.Error; notSaved = $link.NotSaved
				}
			})
		}
		problems = @(foreach ($problem in $Problems) { [ordered]@{ item = $problem.Number; part = $problem.Part; eDoc = $problem.EDoc; message = $problem.Message } })
	}
	# The indents of ConvertTo-Json end with CRLF; the strings in it escape their line breaks.
	(ConvertTo-Json -InputObject $context -Depth 8).Replace("`r`n", "`n") + "`n"
}

# ---- Folder ----

# Moves the folder of an earlier run to $Earlier and creates an empty folder. A rename fails at once, with nothing
# changed, while a program has the folder or a file in it open; a delete would stop halfway and leave a part of the
# earlier run.
function Move-ContextFolder {
	param([string]$Path, [string]$Earlier)
	if (Test-Path -LiteralPath $Path -PathType Container) {
		try {
			[IO.Directory]::Move($Path, $Earlier)
		} catch {
			throw "Cannot replace $Path, because a program has the folder or a file in it open. Close it, and try again. $(Get-InnermostMessage $_.Exception)"
		}
	}
	$null = New-Item -ItemType Directory -Path $Path -Force
}

# Ends the replace of the folder: after a written folder, the earlier folder goes; after a failure, the new folder goes
# and the earlier one comes back.
function Complete-ContextFolder {
	param([string]$Path, [string]$Earlier, [bool]$Written)
	if ($Written) {
		# Copies that an earlier run could not delete go too, when they can.
		foreach ($copy in @(Get-ChildItem -LiteralPath (Split-Path -Parent $Path) -Directory -Filter "$(Split-Path -Leaf $Path).old-*")) {
			Remove-Item -LiteralPath $copy.FullName -Recurse -Force -ErrorAction SilentlyContinue
		}
		if ($Earlier -and (Test-Path -LiteralPath $Earlier)) { Write-Problem "GetContext could not delete $Earlier, the folder of the earlier run." }
		return
	}
	# A virus scanner can keep a new file open for a moment, so the delete tries again for 2 seconds. A part that stays
	# moves aside, and a later run deletes it.
	for ($attempt = 0; $attempt -lt 10 -and (Test-Path -LiteralPath $Path); $attempt++) {
		if ($attempt) { Start-Sleep -Milliseconds 200 }
		Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction SilentlyContinue
	}
	if (Test-Path -LiteralPath $Path) {
		try { [IO.Directory]::Move($Path, "$Path.old-$([guid]::NewGuid().ToString('N').Substring(0, 8))") } catch { }
	}
	if (-not $Earlier) { return }
	try {
		[IO.Directory]::Move($Earlier, $Path)
	} catch {
		Write-Problem "GetContext could not put back the folder of the earlier run; it is at $Earlier."
	}
}

# Reads an ediProd job and its related items, and writes them to the folder of the job. Returns the folder and the
# number of its problems.
function Save-JobContext {
	param([object]$Session, [object]$Target)
	$what = if ($Target.Kind) { $jobSources[$Target.Kind].Name } else { 'job' }
	Write-Info "Reading the $what $(if ($Target.Number) { $Target.Number } else { $Target.Key })..."
	$root = Read-RootJob $Session $Target
	Read-JobContent $Session @($root) -PaveJob
	Write-Info "Reading the related items of $($root.Number)..."
	$related = Read-RelatedItems $Session $root
	$allJobs = @($related.Items | Where-Object { $_.Kind -in 'WI', 'CS', 'PRJ' })
	# Only the first related jobs, in the order of the description file, get their files; the others are only listed.
	foreach ($job in @($allJobs | Select-Object -Skip $relatedLimit)) { $job.Saved = $false }
	$jobs = @($allJobs | Where-Object Saved)
	if ($jobs.Count) {
		$skipped = if ($allJobs.Count -gt $jobs.Count) { " (the first $($jobs.Count) of $($allJobs.Count) related items)" }
		Write-Info "Reading $(@($jobs | ForEach-Object Number) -join ', ')$skipped..."
		Read-RelatedJobs $Session $jobs
	}
	Write-Info 'Reading the conversations and notes...'
	Read-NoteTexts $Session (@($root) + $jobs)
	Read-Conversations $Session (@($root) + $jobs)
	Write-Info "Reading the workflows, the tasks, and the task notes of $($root.Number)..."
	# The PAVE task lists of the workflows tell which tasks have notes.
	Read-Workflows $Session $root
	Read-TaskNotes $Session $root
	Read-Staff $Session $root
	Convert-JobTexts (@($root) + $jobs)
	# The folder of the job holds the context in Context\; GitHub.PRs\ and Review\ next to it stay.
	$root.Folder = Join-Path (Get-JobFolder $root.Number $root.Title) 'Context'
	# Two runs for one job would write to the same folder, so a run waits for another one to end.
	$lock = [System.Threading.Mutex]::new($false, "Local\GetContext.$($root.Pk)")
	$locked = $false
	try {
		# A run that ended without a release leaves the lock to the next one. Short waits keep Ctrl+C responsive.
		try { $locked = $lock.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $locked = $true }
		if (-not $locked) { Write-Info "Waiting for another GetContext run of $($root.Number) to end..." }
		while (-not $locked) {
			try { $locked = $lock.WaitOne(200) } catch [System.Threading.AbandonedMutexException] { $locked = $true }
		}
		# ediProd has given everything but the eDoc files; only now the folder of an earlier run moves aside. It comes back
		# when this run fails, and goes when this run has written its folder.
		$earlier = "$($root.Folder).old-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
		$started = $false
		$written = $false
		try {
			Move-ContextFolder $root.Folder $earlier
			$started = $true
			foreach ($job in $jobs) {
				$job.Folder = Join-Path $root.Folder "Related\$($job.Number)"
				$null = New-Item -ItemType Directory -Path $job.Folder -Force
			}
			Save-EDocs $Session (@($root) + $jobs)
			Convert-EDocs (@($root) + $jobs)
			# The copies of the pull requests and the files of the links of the job, and then its links to them.
			$links = @(Find-GitHubLinks $root)
			Save-PullRequestCopies $root @($links | Where-Object Kind -EQ 'PR')
			Save-GitHubFiles $root @($links | Where-Object Kind -EQ 'File')
			Update-ContextLinks $root (Get-LinkTargets $root $jobs $links)
			# The task list of the workflows links the headings of the task notes.
			Set-TaskNoteHeadings $root
			if ($root.TaskNotes.Count) { [IO.File]::WriteAllText((Join-Path $root.Folder (Get-JobFileName $root 'TaskNotes')), (Format-TaskNotesMarkdown $root), $utf8) }
			if ($root.Workflows.Count -or $root.Tasks.Count) { [IO.File]::WriteAllText((Join-Path $root.Folder (Get-JobFileName $root 'Workflows')), (Format-WorkflowsMarkdown $root), $utf8) }
			foreach ($job in @($root) + $jobs) {
				if ($job.Messages.Count) { [IO.File]::WriteAllText((Join-Path $job.Folder (Get-JobFileName $job 'Conversation')), (Format-ConversationMarkdown $job), $utf8) }
				if ($job.Notes.Count) { [IO.File]::WriteAllText((Join-Path $job.Folder (Get-JobFileName $job 'Notes')), (Format-NotesMarkdown $job), $utf8) }
			}
			foreach ($job in $jobs) {
				[IO.File]::WriteAllText((Join-Path $job.Folder (Get-JobFileName $job)), (Format-JobMarkdown $job $root $null), $utf8)
			}
			[IO.File]::WriteAllText((Join-Path $root.Folder (Get-JobFileName $root)), (Format-JobMarkdown $root $root $related $links), $utf8)
			$problems = @(Get-ContextProblems $root $jobs $related $links)
			[IO.File]::WriteAllText((Join-Path $root.Folder 'context.json'), (Format-ContextJson $root $allJobs $related $problems $links), $utf8)
			$written = $true
		} finally {
			# The earlier folder at its new place shows that it moved, also after Ctrl+C right after the move. When the
			# move failed, the folder at the path is still the earlier one, and it stays.
			$moved = Test-Path -LiteralPath $earlier
			if ($started -or $moved) { Complete-ContextFolder $root.Folder $(if ($moved) { $earlier }) $written }
		}
	} finally {
		if ($locked) { $lock.ReleaseMutex() }
		$lock.Dispose()
	}
	# Earlier versions wrote the context to ediProd.WIs\<key>.
	$legacy = Join-Path ([IO.Path]::GetTempPath()) "ediProd.WIs\$($root.Pk)"
	if (Test-Path -LiteralPath $legacy -PathType Container) { Remove-Item -LiteralPath $legacy -Recurse -Force -ErrorAction SilentlyContinue }
	foreach ($problem in $problems) { Write-Problem (Format-Problem $problem) }
	[pscustomobject]@{ Folder = $root.Folder; ProblemCount = $problems.Count }
}

# ---- Sources ----
# Each source of a context has a resolver here and a reader below. Now the only source is an ediProd job.

# The source of the command line: Provider ('ediProd'), Kind (WI, CS, PRJ, or $null for a key without a link), Number,
# and Key. A value that is no known source throws.
function Resolve-ContextSource {
	param([string]$Value)
	$text = ([string]$Value).Trim()
	if ($text -match '^(?:(?:WI|CS)\d{5,}|PRJ\d+)$') {
		$number = $text.ToUpperInvariant()
		return [pscustomobject]@{ Provider = 'ediProd'; Kind = ($number -replace '\d+$'); Number = $number; Key = $null }
	}
	# The link of an incident has the key of its PAVE incident; the link of a work item or a project has its key.
	if ($text -match "^(?:https?://\S*?/(WorkItem|SupportIncident|Project)/)?($paveGuidPattern)(?:[/?#]\S*)?$") {
		$kind = switch ($Matches[1]) { 'WorkItem' { 'WI' } 'SupportIncident' { 'CS' } 'Project' { 'PRJ' } }
		return [pscustomobject]@{ Provider = 'ediProd'; Kind = $kind; Number = $null; Key = $Matches[2].ToLowerInvariant() }
	}
	throw "'$Value' is not a source of GetContext: give the number of a work item (WI01234567), an incident (CS01234567), or a project (PRJ00012345), its ediProd link, or its key."
}

# Saves the context of an ediProd job. Returns the folder and the number of its problems.
function Save-EdiProdContext {
	param([object]$Target)
	Initialize-Pandoc
	$script:loginTried = $false
	$saved = $null
	for ($attempt = 0; -not $saved; $attempt++) {
		$session = Open-ContextSession
		try {
			$saved = Save-JobContext $session $Target
		} catch [System.UnauthorizedAccessException] {
			# Only an ended session runs again: the reads have no effect in ediProd. A denied file access is an error.
			if ($_.Exception.Message -ne $sessionEnded) { throw }
			if ($attempt -ge 1) { throw 'ediProd ended two sessions in a row. Try again later.' }
			Write-Problem 'ediProd ended the session. GetContext reads the job again in a new session.'
		} finally {
			Close-GlowSession $session
		}
	}
	$saved
}

# ---- Main ----

if (-not $Source) { throw 'Give a source: the number of a work item (WI01234567), an incident (CS01234567), or a project (PRJ00012345), its ediProd link, or its key. Run "GetContext -Help" for help.' }
$target = Resolve-ContextSource $Source
$result = switch ($target.Provider) {
	'ediProd' { Save-EdiProdContext $target }
	default { throw "GetContext cannot read the source '$($target.Provider)'." }
}
$result.Folder
if ($Strict -and $result.ProblemCount) { exit 2 }
# In the process of a caller, $LASTEXITCODE keeps the code of an earlier command unless the script sets it.
exit 0
