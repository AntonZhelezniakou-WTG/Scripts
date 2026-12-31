# The actions of Common\InvestigateJob.ps1. publish: -WhatIf, a short report inline in the description and the notes
# (the same block with pandoc and without it), no second publish of the same report, a long report in eDocs with the
# artifact that it names, a stop for a text that looks like a password, and a run again after a failed write. repo: a
# fast-forward of a clean main copy, the questions for another branch and for changes, -Use origin and -Use current, no
# pull in a repository with a baseline, and a bad name. The steps of the copy bring a scratch investigation to the end
# first. A full scratch copy of the scripts; a wrapper script loads the barrier (TestBarrier.ps1) and replaces the edi
# CLI (it records its arguments), the upload folder (C:\Downloads for the real one), the clone of TestRepo (a scratch
# clone with a local bare origin; another name meets the barrier of a clone from GitHub), the check for a baseline, and
# for one run the search for pandoc. The test reads PATH (git, and pandoc when it is there).
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'InvestigateJob'
$null = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
$step = Join-Path $copy 'Common\InvestigateStep.ps1'
$folder = Join-Path $root 'WI01152957_Test\Investigation\Capture'
$clone = Join-Path $root 'clone'
$null = New-Item -ItemType Directory -Force $folder, $clone
$state = [ordered]@{
	schemaVersion = 1; kind = 'investigation'; name = 'Capture Codex skill usage (WI01152957)'; title = 'WI01152957 — Investigation: Capture'
	reportTitle = 'Investigation: Capture Codex skill usage (WI01152957)'; job = 'WI01152957'; jobTitle = 'Test'; jobLink = 'https://x'
	workflow = [ordered]@{ key = 'e4ada35c-745e-4579-ad6b-a3fbbfe4fc96'; title = 'Capture Codex skill usage' }
	coverage = 'workflow'; codingWorkflows = @([ordered]@{ key = 'e4ada35c-745e-4579-ad6b-a3fbbfe4fc96'; title = 'Capture Codex skill usage' }, [ordered]@{ key = 'abdaf75a'; title = 'Install Codex hooks' })
	repositories = @([ordered]@{ name = 'Clone'; repository = 'WiseTechGlobal/Clone'; path = $clone; mode = 'main'; ref = 'HEAD' })
	phase = 'scope'; round = 1; tasks = @([ordered]@{ key = 't1'; type = 'INV'; title = 'Investigation'; url = 'https://t'; round = 1 })
	sessions = [ordered]@{ Claude = 'c'; Codex = 'x' }
}
[IO.File]::WriteAllText((Join-Path $folder 'investigation.json'), (ConvertTo-Json $state -Depth 8))

function Write-File { param([string]$Name, [string]$Text) $path = Join-Path $folder $Name; $null = New-Item -ItemType Directory -Force (Split-Path $path); [IO.File]::WriteAllText($path, $Text) }
function Read-InvestigationJson { [IO.File]::ReadAllText((Join-Path $folder 'investigation.json')) | ConvertFrom-Json }
# Runs a step of an agent. Returns Code, Text, and Errors.
function Invoke-Step {
	param([string]$Name, [string]$Agent)
	Invoke-TestScript $step @($Name, '-Folder', $folder, '-Agent', $Agent)
}

# ---- The investigation, done: an agreed report of a short answer, after a change that the user asked for ----
$setup = @(
	{ Write-File 'Scope.md' "# Scope`n- Q1"; Invoke-Step scoped Codex }
	{ Invoke-Step agree Claude }
	{ Write-File 'Findings_Codex.md' "## F1 [высокая] The hook never fires`nEvidence: x.ps1:10"; Invoke-Step found Codex }
	{ Write-File 'Findings_Claude.md' 'Находок нет.'; Invoke-Step found Claude }
	{ Write-File 'Challenge_Codex.md' 'Возражений нет.'; Invoke-Step challenged Codex }
	{ Write-File 'Challenge_Claude.md' '## C1 Codex F1 подтверждаю — same in log'; Invoke-Step challenged Claude }
	{
		Write-File 'Investigation.md' "# Investigation: Capture`nOutcome: Questions`n`n## Answer`nx"
		Write-File 'Questions.md' "## Q1 Joseph — hook trust`nHi Joseph, quick question."
		Write-File 'Brief.md' 'Outcome: questions to the owner. The hook never fires.'
		Invoke-Step reported Codex
	}
	{ Invoke-Step agree Claude }
	{ Write-File 'Investigation.md' "# Investigation: Capture`nOutcome: Answered`n`n## Answer`ny"; Invoke-Step reported Codex }
)
$steps = @($setup | ForEach-Object { & $_ })
$failed = @($steps | Where-Object Code)
Assert-Test 'the steps bring the investigation to done' (-not $failed.Count -and (Read-InvestigationJson).phase -eq 'done') "phase $((Read-InvestigationJson).phase) :: $(@($failed | ForEach-Object Text) -join "`n")"

# ---- The wrapper ----
$calls = Join-Path $root 'edi-calls.jsonl'
$uploads = Join-Path $root 'uploads'
$env:INV_TEST_CALLS = $calls
$env:INV_TEST_UPLOADS = $uploads
$env:INV_TEST_FAIL = ''
$env:INV_TEST_NOPULL = ''
$env:INV_TEST_NOPANDOC = ''
$wrapper = Join-Path $root 'job-wrapper.ps1'
$stubs = @'
# Runs InvestigateJob.ps1 of the copy of the scripts with the barrier and stubs: the edi CLI records its arguments in
# INV_TEST_CALLS and fails for the command of INV_TEST_FAIL, the upload folder is INV_TEST_UPLOADS\<job>, the clone of
# TestRepo is INV_TEST_CLONE (another name has no clone: the barrier stops its clone from GitHub), INV_TEST_NOPULL=1 makes
# it a repository with a baseline, and INV_TEST_NOPANDOC=1 hides pandoc.
$ErrorActionPreference = 'Stop'
function global:Invoke-TestEdi {
	param([string[]]$Arguments, [int]$TimeoutSeconds)
	Add-Content -LiteralPath $env:INV_TEST_CALLS -Value (ConvertTo-Json -InputObject @($Arguments) -Compress)
	if ($env:INV_TEST_FAIL -and $Arguments[0] -eq $env:INV_TEST_FAIL) { return [pscustomobject]@{ Code = 1; Output = ''; Error = 'simulated failure' } }
	[pscustomobject]@{ Code = 0; Output = '{"uploaded":true}'; Error = '' }
}
# As Invoke-EdiCliChecked: the output, or an error with the message of edi.
function global:Invoke-TestEdiChecked {
	param([string[]]$Arguments, [string]$What)
	$result = Invoke-TestEdi $Arguments
	if ($result.Code) { throw "edi could not $What (exit code $($result.Code)): $($result.Error)" }
	$result.Output
}
function global:Get-TestUploadFolder { param([string]$Job) $path = Join-Path $env:INV_TEST_UPLOADS $Job; $null = New-Item -ItemType Directory -Force $path; $path }
function global:Get-TestRepositoryFolder { param([string]$Owner, [string]$Repository) if ($Repository -eq 'TestRepo') { $env:INV_TEST_CLONE } }
function global:Test-TestNoPull { param([string]$Repository) $env:INV_TEST_NOPULL -eq '1' }
# As Find-Program, without pandoc for INV_TEST_NOPANDOC.
function global:Find-TestProgram {
	param([string]$Name)
	if ($Name -eq 'pandoc' -and $env:INV_TEST_NOPANDOC) { return $null }
	Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Where-Object { $_.Source -like '*.exe' } | Select-Object -First 1 -ExpandProperty Source
}
Set-Alias Invoke-EdiCli Invoke-TestEdi -Scope Global
Set-Alias Invoke-EdiCliChecked Invoke-TestEdiChecked -Scope Global
Set-Alias Get-InvestigationUploadFolder Get-TestUploadFolder -Scope Global
Set-Alias Get-RepositoryFolder Get-TestRepositoryFolder -Scope Global
Set-Alias Test-InvestigationNoPull Test-TestNoPull -Scope Global
Set-Alias Find-Program Find-TestProgram -Scope Global
& (Join-Path $PSScriptRoot 'scripts\Common\InvestigateJob.ps1') @args
exit $LASTEXITCODE
'@
Set-Content -LiteralPath $wrapper -Value ". '$($testBarrier.Replace("'", "''"))'`n$stubs" -Encoding utf8

# Runs InvestigateJob through the wrapper. Returns Code, Text, and Errors.
function Invoke-Job { param([string[]]$Arguments) Invoke-TestScript $wrapper $Arguments }
# The calls of the edi CLI: the arguments of each.
function Get-EdiCalls { if (Test-Path -LiteralPath $calls) { @(Get-Content -LiteralPath $calls | ForEach-Object { , ($_ | ConvertFrom-Json) }) } else { @() } }
# The block of a publish with -WhatIf: the line after its heading.
function Get-WhatIfBlock { param([string]$Text) $lines = @($Text -split "`n"); $lines[[array]::IndexOf($lines, 'WhatIf: the block (HTML):') + 1] }

# ---- publish: a short report goes inline ----
$r = Invoke-Job @('publish', '-Folder', $folder, '-WhatIf')
Assert-Test '-WhatIf shows an inline publish into the description and the notes' ($r.Code -eq 0 -and $r.Text -match 'inline' -and $r.Text -match 'description of WI01152957' -and $r.Text -match 'notes of the task INV') $r.Text
Assert-Test '-WhatIf writes nothing' (-not (Test-Path -LiteralPath $calls)) ''
Assert-Test 'the block of -WhatIf has the heading of the workflow' ($r.Text -match '<p><strong>Investigation — Capture Codex skill usage \(\d{4}-\d\d-\d\d\):</strong></p>') $r.Text
$block = Get-WhatIfBlock $r.Text
$env:INV_TEST_NOPANDOC = '1'
$r = Invoke-Job @('publish', '-Folder', $folder, '-WhatIf')
$env:INV_TEST_NOPANDOC = ''
Assert-Test 'without pandoc, the simple conversion gives the same block' ($r.Code -eq 0 -and $block -match '<p>y</p>' -and (Get-WhatIfBlock $r.Text) -ceq $block) "$block`n--- without pandoc:`n$(Get-WhatIfBlock $r.Text)"
$r = Invoke-Job @('publish', '-Folder', $folder)
$c = @(Get-EdiCalls)
Assert-Test 'an inline publish makes 2 writes: the description, and the notes of the task' ($r.Code -eq 0 -and $c.Count -eq 2 -and $c[0][0] -eq 'workitem' -and $c[1][0] -eq 'task' -and $c[1][3] -eq 't1') ($r.Text + ' ' + ($c | ConvertTo-Json -Compress))
Assert-Test 'the inline block has the answer, not the title of the report' ($c[0][4] -match '<p>y</p>' -and $c[0][4] -notmatch '<strong>Investigation: Capture</strong>') $c[0][4]
Assert-Test 'the phase is published' ((Read-InvestigationJson).phase -eq 'published' -and (Read-InvestigationJson).published[0].inline) ''
$r = Invoke-Job @('publish', '-Folder', $folder)
Assert-Test 'a second publish of the same report does nothing' ($r.Text -match 'published already' -and @(Get-EdiCalls).Count -eq 2) $r.Text

# ---- publish: a long report goes into eDocs, with its artifact ----
$long = @('# Investigation: Capture', 'Outcome: Answered', '', '## Answer') + (1..40 | ForEach-Object { "- Fact $_." }) + @('', '## Artifacts', '- WI01152957 kibana query.txt')
Write-File 'Investigation.md' ($long -join "`n")
Write-File 'Artifacts\WI01152957 kibana query.txt' "query: x`npassword = hunter2abc"
Write-File 'Artifacts\unused.txt' 'not named in the report'
$r = Invoke-Step reported Codex
Assert-Test 'a change of the user after the publish makes the phase done' ($r.Code -eq 0 -and (Read-InvestigationJson).phase -eq 'done') $r.Text
$r = Invoke-Job @('publish', '-Folder', $folder)
Assert-Test 'a text like a password stops the publish' ($r.Code -eq 1 -and $r.Text -match 'password' -and $r.Text -match 'kibana query.txt, line 2' -and @(Get-EdiCalls).Count -eq 2) $r.Text
Write-File 'Artifacts\WI01152957 kibana query.txt' "query: x`nhits: 3"
$env:INV_TEST_FAIL = 'workitem'
$r = Invoke-Job @('publish', '-Folder', $folder)
$c = @(Get-EdiCalls)
Assert-Test 'a failed write of the description comes after the uploads' ($r.Code -eq 1 -and $r.Text -match 'edi could not add the block to the description of WI01152957' -and $c.Count -eq 5 -and $c[2][0] -eq 'file' -and $c[3][0] -eq 'file') ($r.Text + ' ' + ($c | ConvertTo-Json -Compress))
$name = [string]$c[2][3]
Assert-Test 'the file of an update has the time in its name, in the upload folder' ((Split-Path $name -Leaf) -match '^WI01152957 Investigation - Capture Codex skill usage \(update \d{4}-\d\d-\d\d \d{4}\)\.md$' -and $name.Replace('\', '/').Contains($uploads.Replace('\', '/'))) $name
Assert-Test 'an artifact that the report does not name is not uploaded' (-not @($c | Where-Object { $_[0] -eq 'file' -and $_[3] -match 'unused' }).Count) ''
Assert-Test 'the state keeps the writes that were done' ((Read-InvestigationJson).publishing.done.Count -eq 2) ((Read-InvestigationJson).publishing | ConvertTo-Json -Compress)
$env:INV_TEST_FAIL = ''
$r = Invoke-Job @('publish', '-Folder', $folder)
$c = @(Get-EdiCalls)
Assert-Test 'a run again skips the uploads that were done' ($r.Code -eq 0 -and $r.Text -match 'Done before' -and $c.Count -eq 7 -and $c[5][0] -eq 'workitem' -and $c[6][0] -eq 'task') ($r.Text + ' ' + ($c | ConvertTo-Json -Compress))
Assert-Test 'the block names the file of the report and the artifact' ($c[5][4] -match 'Full report: eDoc' -and $c[5][4] -match 'update' -and $c[5][4] -match 'kibana query.txt') $c[5][4]
Assert-Test 'the state has the second publish' ((Read-InvestigationJson).published.Count -eq 2 -and -not (Read-InvestigationJson).publishing -and (Read-InvestigationJson).phase -eq 'published') ''

# ---- repo: a scratch clone with a local bare origin, one commit behind ----
$repos = Join-Path $root 'repos'
$origin = Join-Path $repos 'origin.git'
$seed = Join-Path $repos 'seed'
$testRepo = Join-Path $repos 'TestRepo'
$null = New-Item -ItemType Directory -Force $repos
$null = Invoke-TestGit init -q --bare -b master $origin
$null = Invoke-TestGit clone -q $origin $seed
Set-TestRepositoryConfig $seed
Set-Content -LiteralPath (Join-Path $seed 'a.txt') -Value 'a'
$null = Invoke-TestGit -C $seed add a.txt
$null = Invoke-TestGit -C $seed commit -q -m one
$null = Invoke-TestGit -C $seed push -q origin master
$null = Invoke-TestGit clone -q $origin $testRepo
Set-TestRepositoryConfig $testRepo
Set-Content -LiteralPath (Join-Path $seed 'b.txt') -Value 'b'
$null = Invoke-TestGit -C $seed add b.txt
$null = Invoke-TestGit -C $seed commit -q -m two
$null = Invoke-TestGit -C $seed push -q origin master
$env:INV_TEST_CLONE = $testRepo
function Get-TestRepoEntry { @((Read-InvestigationJson).repositories | Where-Object { $_.path -eq $testRepo })[0] }

$r = Invoke-Job @('repo', '-Folder', $folder, '-Name', 'TestRepo')
$entry = Get-TestRepoEntry
Assert-Test 'repo fast-forwards a clean main copy' ($r.Code -eq 0 -and $entry.pulled -and $entry.mode -eq 'main' -and $entry.behind -eq 0 -and (Test-Path -LiteralPath (Join-Path $testRepo 'b.txt'))) $r.Text
Assert-Test 'repo keeps the other repositories' (@((Read-InvestigationJson).repositories).Count -eq 2) ''
$null = Invoke-TestGit -C $testRepo switch -q -c feature
$r = Invoke-Job @('repo', '-Folder', $folder, '-Name', 'WiseTechGlobal/TestRepo')
Assert-Test 'another branch asks the user' ($r.Code -eq 2 -and $r.Text -match 'на ветке feature' -and $r.Text -match '-Use origin') $r.Text
$r = Invoke-Job @('repo', '-Folder', $folder, '-Name', 'https://github.com/WiseTechGlobal/TestRepo', '-Use', 'origin')
$entry = Get-TestRepoEntry
Assert-Test '-Use origin reads origin/master and leaves the branch' ($r.Code -eq 0 -and $entry.mode -eq 'origin' -and $entry.ref -eq 'origin/master' -and (git -C $testRepo branch --show-current) -eq 'feature') $r.Text
$null = Invoke-TestGit -C $testRepo switch -q master
Set-Content -LiteralPath (Join-Path $testRepo 'a.txt') -Value 'changed'
$r = Invoke-Job @('repo', '-Folder', $folder, '-Name', 'TestRepo')
Assert-Test 'changes ask the user' ($r.Code -eq 2 -and $r.Text -match 'с изменениями в 1') $r.Text
$r = Invoke-Job @('repo', '-Folder', $folder, '-Name', 'TestRepo', '-Use', 'current')
$entry = Get-TestRepoEntry
Assert-Test '-Use current keeps the working copy' ($r.Code -eq 0 -and $entry.mode -eq 'current' -and (Get-Content -LiteralPath (Join-Path $testRepo 'a.txt')) -eq 'changed') $r.Text
$null = Invoke-TestGit -C $testRepo checkout -q -- a.txt
$null = Invoke-TestGit -C $testRepo reset -q --hard HEAD~1
$env:INV_TEST_NOPULL = '1'
$r = Invoke-Job @('repo', '-Folder', $folder, '-Name', 'TestRepo')
$entry = Get-TestRepoEntry
Assert-Test 'a repository with a baseline gets no pull' ($r.Code -eq 0 -and -not $entry.pulled -and $entry.behind -eq 1 -and $r.Text -match 'pull в этом репозитории запрещён' -and -not (Test-Path -LiteralPath (Join-Path $testRepo 'b.txt'))) $r.Text
$r = Invoke-Job @('repo', '-Folder', $folder, '-Name', 'bad name!')
Assert-Test 'a bad name of a repository is refused' ($r.Code -eq 1 -and $r.Text -match "'bad name!' is not a repository") $r.Text

Complete-Test
