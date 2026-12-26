# The repositories without a clone for a new work of Impl: the list of the repositories of the default owner on
# GitHub and its file (Get-GitHubRepositories), a repository of GitHub for a text (Find-GitHubRepositories), the
# repositories in the answer of the dispatcher and its file Repositories.tsv (Invoke-WorkDispatcher), and the list of
# the repositories of a new work with the clone of the selected one (Select-WorkClone and Install-WorkClone of
# Impl.ps1). The test loads Common\common.ps1 of a scratch copy of the scripts, the barrier, and the two functions of
# Impl.ps1 into the test. Global aliases replace the reads of GitHub (Read-GitHubOwnerRepositories, Invoke-GitHubApi),
# the run of Codex (Invoke-DispatcherCodex), the catalog of the clones (Get-WorkCatalog), the read of the work item
# (Get-WorkJobDetails), the answers of the user (Read-AgentAnswer, Read-AgentYesNo), and the clone
# (Invoke-InvestigationClone). The clones are folders with a .git folder in the scratch githubBase, and LOCALAPPDATA is
# a scratch folder: the list of GitHub keeps its file there.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'WorkRepositories'
$environment = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
$env:LOCALAPPDATA = Join-Path $root 'localappdata'
. (Join-Path $copy 'Common\common.ps1')
. $testBarrier
$syntax = [Management.Automation.Language.Parser]::ParseFile((Join-Path $copy 'Impl.ps1'), [ref]$null, [ref]$null)
foreach ($definition in @($syntax.FindAll({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -in 'Select-WorkClone', 'Install-WorkClone' }, $true))) {
	. ([scriptblock]::Create($definition.Extent.Text))
}

# The clones: two of the default owner, and one of another organization.
$base = Join-Path $root 'GitHub'
function New-TestClone {
	param([string]$Owner, [string]$Name)
	$path = Join-Path (Join-Path $base $Owner) $Name
	$null = New-Item -ItemType Directory -Force (Join-Path $path '.git')
	[pscustomobject]@{ Name = $Name; Path = $path; Repository = "$Owner/$Name" }
}
$localOne = New-TestClone 'WiseTechGlobal' 'Local.One'
$localTwo = New-TestClone 'WiseTechGlobal' 'Local.Two'
$otherClone = New-TestClone 'wtg-other' 'Other.Clone'
$clones = @($localOne, $localTwo)

# GitHub: the repositories of the owner, and the answers of the API for a repository and for the search. Each call goes
# into a list.
$global:testOwnerReads = 0
$global:testOwnerFails = $false
$global:testApiCalls = [System.Collections.Generic.List[string]]::new()
function global:Read-TestOwnerRepositories {
	param([string]$Owner)
	$global:testOwnerReads++
	if ($global:testOwnerFails) { throw 'GitHub did not answer.' }
	@(
		[pscustomobject]@{ Repository = "$Owner/Other.Thing"; Description = 'Old things'; Pushed = '2026-01-05T00:00:00Z' }
		[pscustomobject]@{ Repository = "$Owner/Remote.Repo"; Description = "Rates`tand`nmore"; Pushed = '2026-12-01T10:00:00Z' }
		[pscustomobject]@{ Repository = "$Owner/Local.One"; Description = 'The clone'; Pushed = '2026-11-01T00:00:00Z' }
	)
}
function global:Invoke-TestGitHubApi {
	param([string[]]$Arguments, [string]$What, [switch]$PartialData, [int]$TimeoutSeconds)
	$global:testApiCalls.Add($Arguments -join ' ')
	switch -Regex ($Arguments[0]) {
		'^repos/wtg-other/Other\.Clone$' { return [pscustomobject]@{ full_name = 'wtg-other/Other.Clone'; description = 'Other'; archived = $false; permissions = [pscustomobject]@{ push = $true } } }
		'^repos/wtg-x/New\.One$' { return [pscustomobject]@{ full_name = 'wtg-x/New.One'; description = 'New'; archived = $false; permissions = [pscustomobject]@{ push = $false } } }
		'^repos/wtg-x/Archived\.One$' { return [pscustomobject]@{ full_name = 'wtg-x/Archived.One'; description = ''; archived = $true; permissions = [pscustomobject]@{ push = $true } } }
		# A new repository of the default owner that the list does not have yet. Its name is a part of the names of the
		# clones.
		'^repos/WiseTechGlobal/Local$' { return [pscustomobject]@{ full_name = 'WiseTechGlobal/Local'; description = 'New'; archived = $false; permissions = [pscustomobject]@{ push = $true } } }
		'^repos/' { throw 'GitHub did not give the repository: HTTP 404' }
		'^-X$' {
			return [pscustomobject]@{ items = @(
				[pscustomobject]@{ full_name = 'wtg-z/Zeta.Core'; name = 'Zeta.Core'; description = 'Zeta' }
				[pscustomobject]@{ full_name = 'wtg-zeta/Tools'; name = 'Tools'; description = 'The owner has the text' }
			) }
		}
	}
	throw "test: an unplanned call of GitHub: $($Arguments -join ' ')"
}
Set-Alias Read-GitHubOwnerRepositories Read-TestOwnerRepositories -Scope Global
Set-Alias Invoke-GitHubApi Invoke-TestGitHubApi -Scope Global
# The barrier stops Get-GitHubRepositories, which this test tests with the scratch LOCALAPPDATA.
Remove-Alias -Name Get-GitHubRepositories -Scope Global
$cacheFile = Join-Path $env:LOCALAPPDATA 'Scripts\GitHubRepositories.json'
function Set-CacheTime {
	param([datetime]$Time)
	$data = [IO.File]::ReadAllText($cacheFile) | ConvertFrom-Json -AsHashtable -DateKind String
	$data.updatedAt = $Time.ToString('o')
	[IO.File]::WriteAllText($cacheFile, (ConvertTo-Json $data -Depth 5))
}

# ---- The list of the repositories of GitHub ----
$case = 'list of GitHub'
$list = @(Get-GitHubRepositories 6>$null)
Assert-Test "$case`: the repositories, the last pushed first, and the file" ($list.Count -eq 3 -and $list[0].Repository -eq 'WiseTechGlobal/Remote.Repo' -and $list[2].Repository -eq 'WiseTechGlobal/Other.Thing' -and (Test-Path -LiteralPath $cacheFile) -and $global:testOwnerReads -eq 1) (@($list | ForEach-Object Repository) -join ', ')
$again = @(Get-GitHubRepositories 6>$null)
Assert-Test "$case`: the file gives the list without GitHub" ($again.Count -eq 3 -and $global:testOwnerReads -eq 1) "$($global:testOwnerReads) reads"
Set-CacheTime ([datetime]::UtcNow.AddDays(-8))
$again = @(Get-GitHubRepositories 6>$null)
Assert-Test "$case`: after 7 days GitHub gives the list again" ($again.Count -eq 3 -and $global:testOwnerReads -eq 2) "$($global:testOwnerReads) reads"
Set-CacheTime ([datetime]::UtcNow.AddDays(-8))
$global:testOwnerFails = $true
$output = @(Get-GitHubRepositories 6>&1)
$items = @($output | Where-Object { $_ -isnot [Management.Automation.InformationRecord] })
$text = @($output | Where-Object { $_ -is [Management.Automation.InformationRecord] } | ForEach-Object { "$_" }) -join "`n"
Assert-Test "$case`: without an answer of GitHub, the old file gives the list, with a notice" ($items.Count -eq 3 -and $global:testOwnerReads -eq 3 -and $text -match 'Impl could not read the repositories of WiseTechGlobal on GitHub: GitHub did not answer\.') $text
$data = [IO.File]::ReadAllText($cacheFile) | ConvertFrom-Json -AsHashtable -DateKind String
$data.owner = 'AnotherOwner'
[IO.File]::WriteAllText($cacheFile, (ConvertTo-Json $data -Depth 5))
$items = @(Get-GitHubRepositories 6>$null)
Assert-Test "$case`: the file of another owner does not count" ($items.Count -eq 0 -and $global:testOwnerReads -eq 4) "$($items.Count) items"
$global:testOwnerFails = $false
$catalog = @(Get-GitHubRepositories 6>$null)
Assert-Test "$case`: a new file after an answer of GitHub" ($catalog.Count -eq 3 -and $global:testOwnerReads -eq 5) "$($catalog.Count) items"

# ---- A repository of GitHub for a text ----
$case = 'Find-GitHubRepositories'
$global:testApiCalls.Clear()
$found = @(Find-GitHubRepositories 'remote.repo' $catalog)
Assert-Test "$case`: a name of the list in any letter case, without a clone" ($found.Count -eq 1 -and $found[0].Remote -and $found[0].Repository -eq 'WiseTechGlobal/Remote.Repo' -and $found[0].Name -eq 'Remote.Repo' -and $found[0].Path -eq (Join-Path $base 'WiseTechGlobal\Remote.Repo') -and $found[0].Push) ($found | ConvertTo-Json -Compress)
$found = @(Find-GitHubRepositories 'Local.One' $catalog)
Assert-Test "$case`: a repository with a clone gives the path of the clone" ($found.Count -eq 1 -and -not $found[0].Remote -and $found[0].Path -eq $localOne.Path) ($found | ConvertTo-Json -Compress)
$found = @(Find-GitHubRepositories 'https://github.com/WiseTechGlobal/Other.Thing/pull/5' $catalog)
Assert-Test "$case`: a link of a repository of the list" ($found.Count -eq 1 -and $found[0].Repository -eq 'WiseTechGlobal/Other.Thing' -and $found[0].Remote) ($found | ConvertTo-Json -Compress)
Assert-Test "$case`: the names of the list need no call of GitHub" ($global:testApiCalls.Count -eq 0) ($global:testApiCalls -join ' | ')
$found = @(Find-GitHubRepositories 'wtg-other/Other.Clone' $catalog)
Assert-Test "$case`: owner/name of another organization with a clone in the folder of its owner" ($found.Count -eq 1 -and -not $found[0].Remote -and $found[0].Path -eq $otherClone.Path -and $global:testApiCalls -contains 'repos/wtg-other/Other.Clone') ($found | ConvertTo-Json -Compress)
$found = @(Find-GitHubRepositories 'wtg-x/New.One' $catalog)
Assert-Test "$case`: owner/name of another organization without a clone, and without push" ($found.Count -eq 1 -and $found[0].Remote -and -not $found[0].Push -and $found[0].Path -eq (Join-Path $base 'wtg-x\New.One')) ($found | ConvertTo-Json -Compress)
Assert-Test "$case`: an archived repository, and one that GitHub does not have, do not count" (-not @(Find-GitHubRepositories 'wtg-x/Archived.One' $catalog).Count -and -not @(Find-GitHubRepositories 'wtg-x/Missing' $catalog).Count) ''
$found = @(Find-GitHubRepositories 'Local' $catalog)
Assert-Test "$case`: a name that the list does not have goes to GitHub as a repository of the default owner" ($found.Count -eq 1 -and $found[0].Repository -eq 'WiseTechGlobal/Local' -and $found[0].Remote -and $global:testApiCalls -contains 'repos/WiseTechGlobal/Local') ($found | ConvertTo-Json -Compress)
$global:testApiCalls.Clear()
Assert-Test "$case`: without Search, a part of a name does not count" (-not @(Find-GitHubRepositories 'Thing' $catalog).Count -and ($global:testApiCalls -join '|') -eq 'repos/WiseTechGlobal/Thing') ($global:testApiCalls -join ' | ')
$global:testApiCalls.Clear()
Assert-Test "$case`: with Search, the whole name of the list is a part of a name too" (@(Find-GitHubRepositories 'Other.Thing' $catalog -Search).Count -eq 1) ''
$found = @(Find-GitHubRepositories 'thing' $catalog -Search)
Assert-Test "$case`: with Search, a part of a name of the list, without the search of GitHub" ($found.Count -eq 1 -and $found[0].Repository -eq 'WiseTechGlobal/Other.Thing' -and $global:testApiCalls.Count -eq 0) ($found | ConvertTo-Json -Compress)
$found = @(Find-GitHubRepositories 'Zeta' $catalog -Search)
$searches = @($global:testApiCalls | Where-Object { $_ -like '-X GET search/repositories*' })
Assert-Test "$case`: else the search of GitHub in the enterprise and in the default owner, only by the name of the repository" ($found.Count -eq 1 -and $found[0].Repository -eq 'wtg-z/Zeta.Core' -and $found[0].Remote -and $searches.Count -eq 2 -and $searches[0] -match 'q=Zeta in:name archived:false is:internal' -and $searches[1] -match 'q=Zeta in:name archived:false org:WiseTechGlobal') (($found | ConvertTo-Json -Compress) + ' / ' + ($searches -join ' | '))

# ---- The dispatcher ----
$case = 'dispatcher'
$global:testAnswer = $null
$global:testTaskText = $null
function global:Get-TestJobDetails { param([string]$Number) $null }
function global:Get-TestWorkCatalog { param([object[]]$Clones) @($Clones | ForEach-Object { [pscustomobject]@{ Name = $_.Name; Path = $_.Path; Role = 'code'; Description = 'A clone' } }) }
function global:Invoke-TestDispatcherCodex {
	param([string[]]$Arguments, [int]$TimeoutSeconds)
	$folder = $Arguments[[array]::IndexOf($Arguments, '-C') + 1]
	$global:testTaskText = [IO.File]::ReadAllText((Join-Path $folder 'Task.md'))
	[IO.File]::WriteAllText($Arguments[[array]::IndexOf($Arguments, '-o') + 1], $global:testAnswer)
	0
}
Set-Alias Get-WorkJobDetails Get-TestJobDetails -Scope Global
Set-Alias Get-WorkCatalog Get-TestWorkCatalog -Scope Global
Set-Alias Invoke-DispatcherCodex Invoke-TestDispatcherCodex -Scope Global
# The barrier stops Invoke-WorkDispatcher, which this part tests.
Remove-Alias -Name Invoke-WorkDispatcher -Scope Global
$task = [pscustomobject]@{ Type = 'CDF'; Title = 'Coding'; Notes = $null; Workflow = [pscustomobject]@{ Title = 'Rates' }; Job = [pscustomobject]@{ Number = 'WI00000001'; Title = 'Rates' } }
$global:testAnswer = ConvertTo-Json -Depth 4 ([ordered]@{
	candidate = $null; candidateReason = 'a new work'; summary = 'A new work in Remote.Repo.'
	repositories = @(
		[ordered]@{ name = 'WiseTechGlobal/Remote.Repo'; reason = 'its code has the rates' }
		[ordered]@{ name = 'local.one'; reason = 'the shared code' }
		[ordered]@{ name = 'Remote.Repo'; reason = 'again' }
		[ordered]@{ name = 'No.Such.Repo'; reason = 'none' }
	)
})
$dispatch = Invoke-WorkDispatcher $task @() $clones 'impl' (Join-Path $root 'job') 6>$null
$repositories = @($dispatch.Repositories)
Assert-Test "$case`: a repository without a clone, then the clone, once each; an unknown name does not count" ($repositories.Count -eq 2 -and $repositories[0].Name -eq 'Remote.Repo' -and $repositories[0].Clone.Remote -and $repositories[0].Reason -eq 'its code has the rates' -and [object]::ReferenceEquals($repositories[1].Clone, $localOne) -and $repositories[1].Reason -eq 'the shared code') ($repositories | ConvertTo-Json -Depth 3 -Compress)
$tsv = Join-Path $dispatch.Folder 'Repositories.tsv'
$rows = if (Test-Path -LiteralPath $tsv) { @([IO.File]::ReadAllLines($tsv)) } else { @() }
Assert-Test "$case`: Repositories.tsv has the repositories without a clone, the last pushed first, each on one line" ($rows.Count -eq 3 -and $rows[0] -eq "repository`tpushed`tdescription" -and $rows[1] -eq "WiseTechGlobal/Remote.Repo`t2026-12-01`tRates and more" -and $rows[2] -like 'WiseTechGlobal/Other.Thing*') ($rows -join ' | ')
Assert-Test "$case`: the task of Codex names the file and asks for the best repository also without a clone" ($global:testTaskText.Contains($tsv) -and $global:testTaskText.Contains('Не выбирай клон только потому, что он есть локально') -and $global:testTaskText.Contains('owner/name репозитория без клона')) $global:testTaskText

# ---- The list of the repositories of a new work ----
$case = 'Select-WorkClone'
$global:testAnswers = [System.Collections.Generic.Queue[string]]::new()
$global:testYesNo = [System.Collections.Generic.Queue[bool]]::new()
$global:testQuestions = [System.Collections.Generic.List[string]]::new()
function global:Read-TestAnswer { param([string]$Prompt) if ($global:testAnswers.Count) { $global:testAnswers.Dequeue() } else { throw 'test: no more answers.' } }
function global:Read-TestYesNo { param([string]$Question, [bool]$Default = $true) $global:testQuestions.Add($Question); if ($global:testYesNo.Count) { $global:testYesNo.Dequeue() } else { throw "test: no answer to: $Question" } }
Set-Alias Read-AgentAnswer Read-TestAnswer -Scope Global
Set-Alias Read-AgentYesNo Read-TestYesNo -Scope Global
# Runs Select-WorkClone with the answers, the yes-or-no answers, the proposals of the dispatcher (owner/name and
# reason), and the repositories of the dispatcher without a clone. Returns the selected items and the text of the
# screen.
function Invoke-Select {
	param([string[]]$Answers, [object[]]$More, [bool[]]$YesNo = @(), [System.Collections.Specialized.OrderedDictionary]$Proposals = [ordered]@{ 'WiseTechGlobal/Remote.Repo' = 'its code has the rates' })
	$global:testAnswers.Clear()
	$global:testYesNo.Clear()
	$global:testQuestions.Clear()
	foreach ($answer in $Answers) { $global:testAnswers.Enqueue($answer) }
	foreach ($answer in $YesNo) { $global:testYesNo.Enqueue($answer) }
	$reasons = @{}
	foreach ($key in $Proposals.Keys) { $reasons[$key] = $Proposals[$key] }
	$output = @(Select-WorkClone $clones (@($Proposals.Keys) + 'Local.Two') $reasons $More 6>&1)
	[pscustomobject]@{
		Items = @($output | Where-Object { $_ -isnot [Management.Automation.InformationRecord] })
		Text = @($output | Where-Object { $_ -is [Management.Automation.InformationRecord] } | ForEach-Object { "$_" }) -join "`n"
	}
}
$remote = $repositories[0].Clone
$r = Invoke-Select @('') @($remote)
Assert-Test "$case`: the repository of Codex without a clone is first, and Enter selects it" ($r.Items.Count -eq 1 -and [object]::ReferenceEquals($r.Items[0], $remote)) ($r.Items | ConvertTo-Json -Compress)
Assert-Test "$case`: the list tells that Impl clones it" ($r.Text.Contains("Codex proposes WiseTechGlobal/Remote.Repo, which has no clone: Enter clones it into $($remote.Path).") -and $r.Text -match '(?m)^  1\. Remote\.Repo  \(no clone: Impl clones WiseTechGlobal/Remote\.Repo\)  ← Codex: its code has the rates$' -and $r.Text -match '(?m)^  2\. Local\.Two$') $r.Text
$r = Invoke-Select @('2,Other.Thing') @($remote)
Assert-Test "$case`: a number and a whole name of the list of GitHub, without a question" ($r.Items.Count -eq 2 -and [object]::ReferenceEquals($r.Items[0], $localTwo) -and $r.Items[1].Remote -and $r.Items[1].Repository -eq 'WiseTechGlobal/Other.Thing' -and -not $global:testQuestions.Count) ($r.Items | ConvertTo-Json -Compress)
$r = Invoke-Select @('Other.Thing,https://github.com/WiseTechGlobal/Other.Thing,1,remote.repo') @($remote)
Assert-Test "$case`: the same repository by a name, a link, a number, and owner/name: once each" ($r.Items.Count -eq 2 -and $r.Items[0].Repository -eq 'WiseTechGlobal/Other.Thing' -and [object]::ReferenceEquals($r.Items[1], $remote)) ($r.Items | ConvertTo-Json -Compress)
$r = Invoke-Select @('Nothing', '7', 'local.one') @()
Assert-Test "$case`: a name of no clone and no repository, and a number out of the list: a notice, and the question again" ($r.Items.Count -eq 1 -and [object]::ReferenceEquals($r.Items[0], $localOne) -and $r.Text.Contains('No clone and no repository of GitHub has "Nothing" in its name.') -and $r.Text.Contains('Give a number from 1 to 2, or a name.') -and $r.Text -notmatch 'Codex proposes') $r.Text
$r = Invoke-Select @('Local') @()
Assert-Test "$case`: the whole name of a repository of GitHub comes before a part of the names of the clones" ($r.Items.Count -eq 1 -and $r.Items[0].Repository -eq 'WiseTechGlobal/Local' -and $r.Items[0].Remote -and -not $global:testQuestions.Count) ($r.Text + ' / ' + ($r.Items | ConvertTo-Json -Compress))
$r = Invoke-Select @('thing', 'thing') @() @($false, $true)
Assert-Test "$case`: a repository without a clone by a part of its name needs a yes" ($r.Items.Count -eq 1 -and $r.Items[0].Repository -eq 'WiseTechGlobal/Other.Thing' -and $global:testQuestions.Count -eq 2 -and $global:testQuestions[0] -eq "Clone WiseTechGlobal/Other.Thing into $(Join-Path $base 'WiseTechGlobal\Other.Thing')?" -and $r.Text.Contains('Give another name.')) ($r.Text + ' / ' + ($global:testQuestions -join ' | '))
$r = Invoke-Select @('two') @()
Assert-Test "$case`: a part of the name of a clone needs no question" ($r.Items.Count -eq 1 -and [object]::ReferenceEquals($r.Items[0], $localTwo) -and -not $global:testQuestions.Count) $r.Text
# The dispatcher proposes a repository of another owner with the name of a clone.
$namesake = New-GitHubRepositoryItem 'wtg-y/Local.Two' 'Another Local.Two'
$r = Invoke-Select @('') @($namesake) @() ([ordered]@{ 'wtg-y/Local.Two' = 'its code' })
Assert-Test "$case`: a repository of another owner with the name of a clone keeps its place and its reason" ($r.Items.Count -eq 1 -and [object]::ReferenceEquals($r.Items[0], $namesake) -and $r.Text.Contains('Codex proposes wtg-y/Local.Two, which has no clone') -and $r.Text -match '(?m)^  1\. Local\.Two  \(no clone: Impl clones wtg-y/Local\.Two\)  ← Codex: its code$' -and $r.Text -match '(?m)^  2\. Local\.Two$') $r.Text
$r = Invoke-Select @('WiseTechGlobal/Local.One') @()
Assert-Test "$case`: owner/name of a clone selects the clone" ($r.Items.Count -eq 1 -and [object]::ReferenceEquals($r.Items[0], $localOne)) ($r.Items | ConvertTo-Json -Compress)
$r = Invoke-Select @('wtg-x/New.One') @()
Assert-Test "$case`: owner/name of another organization" ($r.Items.Count -eq 1 -and $r.Items[0].Remote -and $r.Items[0].Repository -eq 'wtg-x/New.One' -and -not $r.Items[0].Push) ($r.Items | ConvertTo-Json -Compress)
$newOne = $r.Items[0]

# ---- The clone of a repository of GitHub ----
# The real Invoke-InvestigationClone. The scratch settings of git give the links https://github.com/ to the bare
# repositories of the test, and any other link to a folder that does not exist, so the test never reaches GitHub: a
# link with a user name fails. The clone runs in a repository whose settings give the links of the owner to that folder
# too, as the includeIf settings of the personal repositories give another SSH key: git must not read them.
$case = 'Invoke-InvestigationClone'
Remove-Alias -Name Invoke-InvestigationClone -Scope Global
function ConvertTo-TestFileUrl { param([string]$Path) 'file:///' + $Path.Replace('\', '/') + '/' }
$origins = Join-Path $root 'origins'
$noNetwork = ConvertTo-TestFileUrl (Join-Path $root 'no-network')
git config --file $environment.GitConfig "url.$(ConvertTo-TestFileUrl $origins).insteadOf" 'https://github.com/'
git config --file $environment.GitConfig "url.$noNetwork.insteadOf" 'https://'
git config --file $environment.GitConfig --add "url.$noNetwork.insteadOf" 'git@github.com:'
$source = Join-Path $root 'origin-source'
git init -q -b master $source
[IO.File]::WriteAllText((Join-Path $source 'readme.txt'), "clone me`n")
git -C $source add readme.txt
git -C $source commit -q -m 'First'
$bare = Join-Path $origins 'WiseTechGlobal\Clone.Me.git'
git init -q --bare -b master $bare
git -C $source push -q $bare master master:other
$trap = Join-Path $root 'personal'
git init -q $trap
git -C $trap config "url.$noNetwork.insteadOf" 'https://github.com/WiseTechGlobal/'
$claudeConfig = Join-Path $environment.Claude '.claude.json'
[IO.File]::WriteAllText($claudeConfig, '{"projects":{}}')
$cloned = $null
$failure = ''
Push-Location -LiteralPath $trap
try { $cloned = Invoke-InvestigationClone 'WiseTechGlobal' 'Clone.Me' 6>$null } catch { $failure = "$_" } finally { Pop-Location }
$clonePath = Join-Path $base 'WiseTechGlobal\Clone.Me'
$remotes = if ($cloned) { @(git -C $clonePath for-each-ref --format='%(refname)' refs/remotes) } else { @() }
Assert-Test "$case`: the clone of the link without a user name, in githubBase, from any folder" ($cloned -eq $clonePath -and (Test-Path -LiteralPath (Join-Path $clonePath 'readme.txt')) -and (git -C $clonePath config remote.origin.url) -eq 'https://github.com/WiseTechGlobal/Clone.Me.git') "$cloned $failure"
Assert-Test "$case`: only the default branch" ((git -C $clonePath branch --show-current) -eq 'master' -and $remotes -contains 'refs/remotes/origin/master' -and $remotes -notcontains 'refs/remotes/origin/other') ($remotes -join ', ')
$trust = ([Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText($claudeConfig)))['projects'][$clonePath.Replace('\', '/')]
Assert-Test "$case`: Claude trusts the clone without its dialog" ("$(${trust}?['hasTrustDialogAccepted']?.ToJsonString())" -eq 'true') ([IO.File]::ReadAllText($claudeConfig))
$failure = ''
try { $null = Invoke-InvestigationClone 'WiseTechGlobal' 'Missing' 6>$null } catch { $failure = "$_" }
Assert-Test "$case`: a repository that GitHub does not give: the message of git, and no folder" ($failure -match '^GitHub has no repository WiseTechGlobal/Missing, or the account has no access to it \(git ls-remote exit code \d+\): \S' -and -not (Test-Path -LiteralPath (Join-Path $base 'WiseTechGlobal\Missing'))) $failure

# ---- The clone ----
$case = 'Install-WorkClone'
$global:testClones = [System.Collections.Generic.List[string]]::new()
function global:Invoke-TestClone {
	param([string]$Owner, [string]$Name)
	$global:testClones.Add("$Owner/$Name")
	$path = Join-Path (Join-Path $base $Owner) $Name
	$null = New-Item -ItemType Directory -Force (Join-Path $path '.git')
	$path
}
Set-Alias Invoke-InvestigationClone Invoke-TestClone -Scope Global
$output = @(Install-WorkClone $newOne 6>&1)
$clone = @($output | Where-Object { $_ -isnot [Management.Automation.InformationRecord] })[0]
$text = @($output | Where-Object { $_ -is [Management.Automation.InformationRecord] } | ForEach-Object { "$_" }) -join "`n"
Assert-Test "$case`: the clone in the folder of its owner, with a notice about the push" (($global:testClones -join ',') -eq 'wtg-x/New.One' -and $clone.Path -eq (Join-Path $base 'wtg-x\New.One') -and $clone.Repository -eq 'wtg-x/New.One' -and $clone.Name -eq 'New.One' -and -not $clone.Remote -and $text.Contains('You cannot push to wtg-x/New.One')) "$($global:testClones -join ',') :: $($clone | ConvertTo-Json -Compress) :: $text"
$clone = Install-WorkClone $remote 6>$null
Assert-Test "$case`: a repository of the default owner" ($global:testClones.Count -eq 2 -and $clone.Path -eq $remote.Path -and $clone.Repository -eq 'WiseTechGlobal/Remote.Repo') "$($global:testClones -join ',')"
$clone = Install-WorkClone $remote 6>$null
Assert-Test "$case`: a clone that is there already stays" ($global:testClones.Count -eq 2 -and $clone.Path -eq $remote.Path) "$($global:testClones -join ',')"

Complete-Test
