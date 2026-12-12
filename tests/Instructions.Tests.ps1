# The instruction files of the agents: AGENTS.md stays short, CLAUDE.md and .github\copilot-instructions.md only lead to
# it, its table names each command and each document, and the links and the paths of the documents exist. Claude loads
# AGENTS.md in each session in this folder, and it gets only the start of a file over its limit. The details of a command
# belong to the document of the command, which an agent reads when it works on that command.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'Instructions'

$agentsLimit = 15000
# An agent reads a document with one call of its file tool, which takes about 25 000 tokens at most.
$documentLimit = 50000
$advice = 'Move the details of a command into its document, or remove what the code and -Help already tell.'

$agents = [IO.File]::ReadAllText((Join-Path $testScripts 'AGENTS.md'))
Assert-Test "AGENTS.md has at most $agentsLimit characters" ($agents.Length -le $agentsLimit) "$($agents.Length) characters. $advice"

$claude = [IO.File]::ReadAllText((Join-Path $testScripts 'CLAUDE.md')).Trim()
Assert-Test 'CLAUDE.md only imports AGENTS.md' ($claude -ceq '@AGENTS.md') "Put the rules into AGENTS.md. CLAUDE.md has $($claude.Length) characters."

$copilot = [IO.File]::ReadAllText((Join-Path $testScripts '.github\copilot-instructions.md'))
Assert-Test 'copilot-instructions.md only leads to AGENTS.md' ($copilot.Length -le 600 -and $copilot.Contains('](../AGENTS.md)')) "Put the rules into AGENTS.md. The file has $($copilot.Length) characters."

$documents = @(
	foreach ($folder in '.', 'Common', 'tests') {
		Get-ChildItem -LiteralPath (Join-Path $testScripts $folder) -Filter '*.md' -File | Where-Object { $_.Name -notin 'AGENTS.md', 'CLAUDE.md' }
	}
)
Assert-Test 'the repository has documents of the commands' ($documents.Count -gt 20) "$($documents.Count) documents"
foreach ($document in $documents) {
	$path = [IO.Path]::GetRelativePath($testScripts, $document.FullName).Replace('\', '/')
	$length = [IO.File]::ReadAllText($document.FullName).Length
	Assert-Test "$path has at most $documentLimit characters" ($length -le $documentLimit) "$length characters. $advice"
	Assert-Test "AGENTS.md links to $path" ($agents.Contains("]($path)")) 'Add a row to the table of AGENTS.md.'
}

# The relative links, without those in code.
foreach ($file in @(Get-Item -LiteralPath (Join-Path $testScripts 'AGENTS.md')) + $documents) {
	$text = [regex]::Replace([IO.File]::ReadAllText($file.FullName), '(?s)```.*?```|`[^`\r\n]*`', '')
	$missing = @(foreach ($match in [regex]::Matches($text, '\]\((?!https?:|#)([^)#\s]+)(?:#[^)]*)?\)')) {
		$target = $match.Groups[1].Value
		if (-not (Test-Path -LiteralPath (Join-Path $file.DirectoryName $target))) { $target }
	})
	Assert-Test "the links of $($file.Name) in $($file.Directory.Name) exist" (-not $missing.Count) ($missing -join ', ')
}

$missing = @(Get-ChildItem -LiteralPath $testScripts -Filter '*.cmd' -File | Where-Object { -not $agents.Contains("``$($_.BaseName)``") } | ForEach-Object BaseName)
Assert-Test 'AGENTS.md names each command' (-not $missing.Count) "Add them to the table or to the list of the commands without a document: $($missing -join ', ')"

$missing = @([regex]::Matches($agents, '`(Common/[^`]+\.ps1)`') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique | Where-Object { -not (Test-Path -Path (Join-Path $testScripts $_)) })
Assert-Test 'the libraries that AGENTS.md names exist' (-not $missing.Count) ($missing -join ', ')

Complete-Test
