# The section of Prompts\Design documents.md for the first messages of the agents: what an agent does when a design
# document (a DBD, an HLD, or a PRD) needs a change or an answer of its author. The section has its heading and no
# placeholder. Format-AgentTemplate of Common\AgentState.ps1 puts it at the line {DESIGN_DOCS} without a value of the
# caller; a value of the caller replaces it, and without the file the line is left out. The templates of the first
# messages of the agent panes have the line once, as a paragraph of its own, and the other templates do not have it. The
# step of Impl and the prompts of the writer of an implementation name the heading of the section. A scratch copy of the
# library and of the prompts.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'Prompts'
$copy = Copy-TestScripts (Join-Path $root 'scripts') -Paths 'Common\AgentState.ps1', 'Prompts'
. (Join-Path $copy 'Common\AgentState.ps1')
$prompts = Join-Path $copy 'Prompts'
$sectionFile = Join-Path $prompts 'Design documents.md'
$heading = 'Документы дизайна: правки и вопросы авторам'

# ---- The section ----
$section = Get-DesignDocumentRules
Assert-Test 'section: the heading, then the rules, without a placeholder and without an empty line at its ends' ($section.StartsWith("## $heading`n`n") -and -not (Test-TestPlaceholders $section) -and $section -eq $section.Trim() -and -not $section.Contains("`r")) $section
Assert-Test 'section: one heading, so that it does not take the next section of a template' (@($section -split "`n" | Where-Object { $_ -match '^#' }).Count -eq 1) $section
foreach ($word in 'DBD', 'HLD', 'PRD', 'QUE', 'Teams', 'жди моего решения', 'только если не уверен', 'жди моего «да»') {
	Assert-Test "section: it tells about $word" ($section.Contains($word)) $section
}

# ---- The placeholder ----
$values = @{ NAME = 'N' }
$text = Format-AgentTemplate "a {NAME}`n`n{DESIGN_DOCS}`n`nb" $values
Assert-Test 'placeholder: the section without a value of the caller' ($text -eq "a N`n`n$section`n`nb") $text
Assert-Test 'placeholder: the values of the caller do not change' ($values.Count -eq 1) (ConvertTo-Json $values -Compress)
$text = Format-AgentTemplate "a`n{DESIGN_DOCS}`nb" @{ DESIGN_DOCS = 'own' }
Assert-Test 'placeholder: a value of the caller replaces the section' ($text -eq "a`nown`nb") $text
$text = Format-AgentTemplate "a`n{DESIGN_DOCS}`nb" @{ DESIGN_DOCS = $null }
Assert-Test 'placeholder: an empty value of the caller leaves the line out' ($text -eq "a`nb") $text
$text = Format-AgentTemplate "a {OTHER}`nb" @{}
Assert-Test 'placeholder: a template without it stays as it is' ($text -eq "a {OTHER}`nb") $text

# ---- The templates ----
# The first messages of the agent panes: Impl (also a design work and an important work), Investigate, Issue,
# AspectReview and ReviewPR, UatDoc, DefectCause, and Patchback.
$first = 'Impl Claude', 'Impl Codex', 'Important Claude', 'Design Claude', 'Design Codex', 'Investigate Claude', 'Investigate Codex', 'Issue Claude', 'Issue Codex',
	'Aspect review', 'Code review', 'PR review', 'Answer questions', 'UAT document', 'UAT test plan', 'Defect cause', 'Patchback Claude'
$templates = @(Get-ChildItem -LiteralPath $prompts -Filter '*.md' | Where-Object { $_.FullName -ne $sectionFile })
Assert-Test 'templates: each first message is a file' (-not @($first | Where-Object { $_ -notin $templates.BaseName }).Count) (@($first | Where-Object { $_ -notin $templates.BaseName }) -join ', ')
foreach ($template in $templates) {
	$lines = @([IO.File]::ReadAllText($template.FullName) -split '\r?\n')
	$at = @(0..($lines.Count - 1) | Where-Object { $lines[$_].Contains('{DESIGN_DOCS}') })
	if ($template.BaseName -notin $first) {
		Assert-Test "templates: $($template.BaseName) is not a first message of a pane, and has no section" (-not $at.Count) ($at -join ', ')
		continue
	}
	$alone = $at.Count -eq 1 -and $lines[$at[0]] -eq '{DESIGN_DOCS}' -and -not $lines[$at[0] - 1] -and ($at[0] + 1 -ge $lines.Count -or -not $lines[$at[0] + 1])
	Assert-Test "templates: $($template.BaseName) has the line once, as a paragraph of its own" $alone ($at -join ', ')
	$text = Format-AgentTemplate ($lines -join "`n") @{}
	Assert-Test "templates: $($template.BaseName) gets the section once" (@([regex]::Matches($text, [regex]::Escape("## $heading"))).Count -eq 1 -and -not $text.Contains('{DESIGN_DOCS}')) $text
}

# ---- The name of the section in the other texts ----
foreach ($name in 'Impl Claude', 'Important Claude') {
	Assert-Test "name: $name tells when to propose the actions of the section" ([IO.File]::ReadAllText((Join-Path $prompts "$name.md")).Contains("«$heading»")) $name
}
$step = [IO.File]::ReadAllText((Join-Path $testScripts 'Common\ImplStep.ps1'))
Assert-Test 'name: the step of Impl names the section and its file' ($step.Contains("«$heading»") -and $step.Contains("'Design documents.md'")) ''

# ---- Without the file ----
Remove-Item -LiteralPath $sectionFile
Assert-Test 'no file: no section' ($null -eq (Get-DesignDocumentRules)) "$(Get-DesignDocumentRules)"
$text = Format-AgentTemplate "a`n`n{DESIGN_DOCS}`n`nb" @{}
Assert-Test 'no file: the line is left out' ($text -eq "a`n`n`nb") $text

Complete-Test
