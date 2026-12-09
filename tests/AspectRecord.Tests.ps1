# ConvertTo-AspectReviewRecord of Common\Crikey.ps1, the record of GetAspectPR and GetAspectTaskPR: the pull requests of
# Crikey; without them, the pull requests of the submission by the target of the aspect, by its repository, or all of
# them, each with its warning; the error without a pull request in the submission; and the target and the files of the
# aspect. The function runs in this process from a scratch copy of the scripts, after the barrier, with answers of
# Crikey that the test makes: no request goes to Crikey.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'AspectRecord'
$null = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
. $testBarrier
. (Join-Path $copy 'Common\common.ps1')

$crikey = [uri]'https://crikey.test'
$id = '11111111-2222-3333-4444-555555555555'
$repositoryA = 'https://github.com/Org/Repo.A'
$repositoryB = 'https://github.com/Org/Repo.B'

# A build of a submission (a row of Header.UserTests). Number 0: the build has no pull request.
function New-Build {
	param([string]$Repository, [string]$Path, [int]$Number, [string]$Commit = 'c0ffee')
	[ordered]@{ TargetRepository = $Repository; Path = $Path; PullRequestId = $(if ($Number) { $Number }); Title = 'WI01234567 - The submission'; SourceCommit = $(if ($Number) { $Commit }) }
}

# The record of an answer of Crikey with the target of the aspect, the builds of the submission, the pull requests that
# Crikey gives for the data of the aspect, and the rows of the data.
function Get-Record {
	param([string]$Target, [object[]]$Builds = @(), [object[]]$PullRequests = @(), [object[]]$Rows = @())
	$data = [ordered]@{
		AspectInfo = [ordered]@{ Name = 'SQL Files'; Target = $(if ($Target) { $Target }) }
		AspectDataPoints = @($Rows); Header = [ordered]@{ UserTests = @($Builds) }; PullRequests = @($PullRequests)
	}
	ConvertTo-AspectReviewRecord $crikey $id ([pscustomobject]@{ Status = 200; Text = (ConvertTo-Json $data -Depth 6); Location = $null; Error = $null })
}
function Get-Urls { param([object]$Record) @($Record.pullRequests | ForEach-Object { $_.url }) -join ' ' }
function Show-Record { param([object]$Record) ConvertTo-Json $Record -Depth 5 -Compress }

$rows = @(
	[ordered]@{ Key = '/Tool/src/a.sql'; Status = 'PEN'; IsCheckedIn = $false }
	[ordered]@{ Key = '/Tool/src/b.sql'; Status = 'ACC'; IsCheckedIn = $true }
	[ordered]@{ Key = $null; Status = 'PEN'; IsCheckedIn = $false }
)

# ---- The pull requests of Crikey ----
$fromCrikey = @(
	[ordered]@{ Link = "$repositoryB/pull/7"; Title = 'WI01234567 - The pull request'; UTSourceCommit = 'abc123' }
	[ordered]@{ Link = "$repositoryB/pull/7"; Title = 'WI01234567 - The pull request'; UTSourceCommit = 'abc123' }
)
$r = Get-Record "$repositoryB`?path=Tool" @((New-Build $repositoryA '' 5), (New-Build $repositoryB 'Tool' 8)) $fromCrikey $rows
Assert-Test 'crikey: the pull request of Crikey once, not that of the submission' ((Get-Urls $r) -eq "$repositoryB/pull/7" -and $r.pullRequests[0].title -eq 'WI01234567 - The pull request' -and $r.pullRequests[0].sourceCommit -eq 'abc123') (Show-Record $r)
Assert-Test 'crikey: the source crikey, without a warning and an error' ($r.pullRequestSource -eq 'crikey' -and $null -eq $r.warning -and $null -eq $r.error) (Show-Record $r)
Assert-Test 'record: the aspect, its target, and the rows with a key as files' ($r.aspect -eq 'SQL Files' -and $r.target -eq "$repositoryB`?path=Tool" -and $r.files.Count -eq 2 -and $r.files[0].path -eq '/Tool/src/a.sql' -and $r.files[0].status -eq 'PEN' -and $r.files[0].checkedIn -eq $false -and $r.files[1].status -eq 'ACC' -and $r.files[1].checkedIn -eq $true) (Show-Record $r)

# ---- The target of the aspect ----
$builds = @((New-Build $repositoryA '' 5), (New-Build $repositoryB 'Other' 8), (New-Build $repositoryB 'Tool' 7 'feed01'), (New-Build $repositoryB 'Model' 0))
$r = Get-Record "$repositoryB`?path=Tool" $builds @() $rows
Assert-Test 'target: only the pull request of the build of the target, with the title and the commit of the build' ((Get-Urls $r) -eq "$repositoryB/pull/7" -and $r.pullRequests[0].title -eq 'WI01234567 - The submission' -and $r.pullRequests[0].sourceCommit -eq 'feed01') (Show-Record $r)
Assert-Test 'target: the source target, a warning with the target, no error, and the files' ($r.pullRequestSource -eq 'target' -and $r.warning -match '^Crikey matched the data of the aspect with no pull request\. The pull request comes from the submission: it is that of the target of the aspect, ' -and $r.warning.Contains("$repositoryB`?path=Tool") -and $null -eq $r.error -and $r.files.Count -eq 2) (Show-Record $r)
# The letter case, .git, and the slashes at the ends do not count, and the link of the pull request has no .git.
$r = Get-Record 'https://github.com/org/repo.b/?path=tool/' @((New-Build "$repositoryB.git/" '\Tool\' 7), (New-Build $repositoryB 'Other' 8))
Assert-Test 'target: another letter case, .git, and slashes at the ends' ($r.pullRequestSource -eq 'target' -and (Get-Urls $r) -eq "$repositoryB/pull/7") (Show-Record $r)
# A target without ?path= is the repository: each build of the repository is a build of the target.
$r = Get-Record $repositoryB @((New-Build $repositoryA '' 5), (New-Build $repositoryB 'Sub' 10), (New-Build $repositoryB '' 9))
Assert-Test 'target: a target without a path has the pull requests of all builds of its repository' ($r.pullRequestSource -eq 'target' -and (Get-Urls $r) -eq "$repositoryB/pull/10 $repositoryB/pull/9" -and $r.warning -match 'The pull requests come from the submission: they are those of the target of the aspect, ') (Show-Record $r)
$r = Get-Record "$repositoryB`?path=Enterprise%2FProduct" @((New-Build $repositoryB 'Enterprise/Product' 7), (New-Build $repositoryB 'Enterprise' 8))
Assert-Test 'target: an encoded path' ($r.pullRequestSource -eq 'target' -and (Get-Urls $r) -eq "$repositoryB/pull/7") (Show-Record $r)
# A path is equal or not: a folder above the target, a folder in it, and a name that starts with it are other targets.
$r = Get-Record "$repositoryB`?path=Tool/Sub" @((New-Build $repositoryB 'Tool/Sub' 7), (New-Build $repositoryB 'Tool' 8), (New-Build $repositoryB 'Tool/Sub/Deep' 9), (New-Build $repositoryB 'Tool/Subway' 10), (New-Build $repositoryB '' 11))
Assert-Test 'target: only the build with the same path' ($r.pullRequestSource -eq 'target' -and (Get-Urls $r) -eq "$repositoryB/pull/7") (Show-Record $r)
# A repository whose name starts with the name of the repository of the target is another repository.
$r = Get-Record "https://github.com/Org/Repo?path=Tool" @((New-Build $repositoryB 'Tool' 7), (New-Build 'https://github.com/Org/Repo' 'Tool' 8))
Assert-Test 'target: only the build of the same repository' ($r.pullRequestSource -eq 'target' -and (Get-Urls $r) -eq 'https://github.com/Org/Repo/pull/8') (Show-Record $r)

# ---- The repository of the target ----
$r = Get-Record "$repositoryB`?path=Missing" @((New-Build $repositoryA '' 5), (New-Build $repositoryB 'Tool' 7), (New-Build $repositoryB 'Other' 7), (New-Build $repositoryB 'Third' 8))
Assert-Test 'repository: the pull requests of the repository, each once' ($r.pullRequestSource -eq 'repository' -and (Get-Urls $r) -eq "$repositoryB/pull/7 $repositoryB/pull/8") (Show-Record $r)
Assert-Test 'repository: the warning tells that the target has no pull request' ($r.warning -match 'has no pull request in the submission\. The pull requests come from the submission: they are those of the repository of the target\.$' -and $null -eq $r.error) (Show-Record $r)
# The build of the root of the repository, such as that of CargoWise, is not a build of a target with a path.
$r = Get-Record "$repositoryB`?path=Enterprise/Product" @((New-Build $repositoryA '' 5), (New-Build $repositoryB '' 7))
Assert-Test 'repository: a build of the root is not the build of a target with a path' ($r.pullRequestSource -eq 'repository' -and (Get-Urls $r) -eq "$repositoryB/pull/7" -and $r.warning -match 'The pull request comes from the submission: it is that of the repository of the target\.$') (Show-Record $r)

# ---- All pull requests of the submission ----
$r = Get-Record 'https://github.com/Org/Repo.C?path=X' @((New-Build $repositoryA '' 5), (New-Build $repositoryB 'Tool' 7))
Assert-Test 'submission: all pull requests when the repository of the target has none' ($r.pullRequestSource -eq 'submission' -and (Get-Urls $r) -eq "$repositoryA/pull/5 $repositoryB/pull/7" -and $r.warning -match 'the repository of the target of the aspect, https://github\.com/Org/Repo\.C\?path=X, has no pull request in the submission\. The pull requests are all the pull requests of the submission\.$' -and $null -eq $r.error) (Show-Record $r)
$r = Get-Record $null @((New-Build $repositoryA '' 5))
Assert-Test 'submission: an aspect without a target' ($r.pullRequestSource -eq 'submission' -and (Get-Urls $r) -eq "$repositoryA/pull/5" -and $null -eq $r.target -and $r.warning -match 'and the aspect has no target\. The pull request is the only pull request of the submission\.$') (Show-Record $r)
# A repository that is not on GitHub has another form of the link.
$r = Get-Record $null @((New-Build 'https://dev.azure.com/org/project/_git/Repo' '' 12))
Assert-Test 'submission: the link of a pull request of Azure DevOps' ((Get-Urls $r) -eq 'https://dev.azure.com/org/project/_git/Repo/pullrequest/12') (Show-Record $r)

# ---- No pull request ----
$r = Get-Record "$repositoryB`?path=Tool" @((New-Build $repositoryB 'Tool' 0), (New-Build $repositoryA '' 0)) @() $rows
Assert-Test 'no pull request: the error, no source, no warning, and the files' ($r.error -eq 'The submission of the aspect review has no pull request.' -and $r.pullRequests.Count -eq 0 -and $null -eq $r.pullRequestSource -and $null -eq $r.warning -and $r.files.Count -eq 2) (Show-Record $r)
$r = ConvertTo-AspectReviewRecord $crikey $id ([pscustomobject]@{ Status = 404; Text = ''; Location = $null; Error = $null })
Assert-Test 'no aspect review: the error, and the fields of the record' ($r.error -eq 'Crikey has no aspect review with this ID.' -and $r.aspectReview -eq "https://crikey.test/AspectReview/$id" -and $r.pullRequests.Count -eq 0 -and $r.files.Count -eq 0 -and $null -eq $r.pullRequestSource -and $null -eq $r.target -and (@($r.Keys) -join ' ') -eq 'aspectReview id aspect target pullRequests pullRequestSource warning files error') (Show-Record $r)

Complete-Test
