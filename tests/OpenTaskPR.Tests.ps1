# OpenTaskPR.ps1: the pull requests of the notes of a task, of the aspect reviews of an aspect review task (by its type or
# its title; those of GetReviewTaskPR when the aspect reviews have none; each problem once, also beside a found pull
# request, with the advice for OpenTaskPR; no problem for a task with an aspect review only in its title and without a
# line of DAT; and those of the aspect reviews when GetReviewTaskPR cannot read the task), the pull requests of other jobs
# (by the job numbers of the titles and branches; GetReviewTaskPR again with -Ignore, also three times; the question when
# the job has no other pull request; no filter without titles or without a job), the open pull requests of the job
# on GitHub when the task has none (only those whose texts have the job number), a task without a job, no pull request at
# all, a task that ediProd does not return (also without a message), the sign-in (EdiLogin and a second search, none with
# -NoLogin, a failed EdiLogin, only the links in the output of -NoOpen), the exit code 130 of GetReviewTaskPR, the
# question for more than 5 pull requests (numbers, ranges, Enter, n, wrong answers, no input), -All, -NoOpen, and the stop
# of GetAspectTaskPR when the task is no aspect review.
# A scratch copy of OpenTaskPR.ps1 and Common, with stub GetReviewTaskPR.ps1, GetAspectTaskPR.ps1, and EdiLogin.ps1 next to
# it, which answer from OTP_* variables and record their arguments. The copy loads the barrier (TestBarrier.ps1) and then
# global aliases after it loads Common\common.ps1: Open-PullRequestPage records the links instead of the browser, and
# Invoke-GitHubApi answers the search from OTP_SEARCH and the GraphQL request of the titles from OTP_TITLES, and records them. The real Invoke-EdiLoginProcess of
# Common\Pave.ps1 starts the stub EdiLogin.ps1: the copy removes the alias of the barrier for it.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'OpenTaskPR'
$environment = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts') -Paths 'OpenTaskPR.ps1', 'Common'
# The owner of the search on GitHub comes from this file.
$null = New-Item -ItemType Directory -Force (Join-Path $copy 'Configuration')
[IO.File]::WriteAllText((Join-Path $copy 'Configuration\Paths.json'), '{ "defaultOwner": "TestOwner" }')

$log = Join-Path $root 'log.txt'
$opened = Join-Path $root 'opened.txt'
$signedIn = Join-Path $root 'signed-in'
$env:OTP_LOG = $log
$env:OTP_OPENED = $opened
$env:OTP_SIGNED_IN = $signedIn
$env:OTP_ASPECT_PID = Join-Path $root 'aspect.pid'

# The stub searches: OTP_<NAME> is the JSON of the output, OTP_<NAME>_ERR a line of the error output, OTP_<NAME>_CODE the
# exit code, and OTP_<NAME>_SLEEP the seconds before the answer. With OTP_SIGN_IN, both fail as without the sign-in of
# the edi CLI until the stub EdiLogin makes the file of OTP_SIGNED_IN. The stub of GetAspectTaskPR writes its process ID
# first.
$signInFailure = @'
if ($env:OTP_SIGN_IN -and -not (Test-Path -LiteralPath $env:OTP_SIGNED_IN)) {
	[Console]::Error.WriteLine("$($name): ediProd does not accept the sign-in of the edi CLI. Run EdiLogin or 'edi login', then run $name again.")
	exit 1
}
'@
$reviewStub = @'
$name = 'GetReviewTaskPR'
[IO.File]::AppendAllText($env:OTP_LOG, "review $($args -join ' ')`n")
if ($env:OTP_REVIEW_SLEEP) { Start-Sleep -Seconds ([int]$env:OTP_REVIEW_SLEEP) }
'@ + "`n$signInFailure`n" + @'
# The first run with -Ignore answers from OTP_REVIEW2*, the second one from OTP_REVIEW3*, and so on.
$round = if ($args -contains '-Ignore') { 1 + @(Get-Content -LiteralPath $env:OTP_LOG | Where-Object { $_ -like 'review * -Ignore *' }).Count } else { 1 }
$suffix = if ($round -gt 1) { "$round" } else { '' }
$errorText = [Environment]::GetEnvironmentVariable("OTP_REVIEW$($suffix)_ERR")
$json = [Environment]::GetEnvironmentVariable("OTP_REVIEW$suffix")
if ($errorText) { [Console]::Error.WriteLine("GetReviewTaskPR: $errorText") }
if ($json) { [Console]::Out.WriteLine($json) }
exit [int][Environment]::GetEnvironmentVariable("OTP_REVIEW$($suffix)_CODE")
'@
$aspectStub = @'
$name = 'GetAspectTaskPR'
[IO.File]::WriteAllText($env:OTP_ASPECT_PID, "$PID")
[IO.File]::AppendAllText($env:OTP_LOG, "aspect $($args -join ' ')`n")
if ($env:OTP_ASPECT_SLEEP) { Start-Sleep -Seconds ([int]$env:OTP_ASPECT_SLEEP) }
'@ + "`n$signInFailure`n" + @'
if ($env:OTP_ASPECT_ERR) { [Console]::Error.WriteLine("GetAspectTaskPR: $env:OTP_ASPECT_ERR") }
if ($env:OTP_ASPECT) { [Console]::Out.WriteLine($env:OTP_ASPECT) }
exit [int]$env:OTP_ASPECT_CODE
'@
$loginStub = @'
[IO.File]::AppendAllText($env:OTP_LOG, "login $($args -join ' ')`n")
Write-Host 'edi is signed in to ediProd.'
if (-not [int]$env:OTP_LOGIN_CODE) { [IO.File]::WriteAllText($env:OTP_SIGNED_IN, 'yes') }
exit [int]$env:OTP_LOGIN_CODE
'@
[IO.File]::WriteAllText((Join-Path $copy 'GetReviewTaskPR.ps1'), $reviewStub)
[IO.File]::WriteAllText((Join-Path $copy 'GetAspectTaskPR.ps1'), $aspectStub)
[IO.File]::WriteAllText((Join-Path $copy 'EdiLogin.ps1'), $loginStub)

$stubs = @'
function global:Open-TestPullRequestPage { param([string]$Url) [IO.File]::AppendAllText($env:OTP_OPENED, "$Url`n") }
Set-Alias -Name Open-PullRequestPage -Value Open-TestPullRequestPage -Scope Global
function global:Invoke-TestGitHubApi {
	param([string[]]$Arguments, [string]$What, [switch]$PartialData, [int]$TimeoutSeconds)
	# The titles and the branches of the pull requests: from OTP_TITLES, a JSON object by Repository#Number.
	if ($Arguments[0] -eq 'graphql') {
		$query = [string]($Arguments | Where-Object { $_ -like 'query=*' })
		$fields = @([regex]::Matches($query, 'p(\d+): repository\(owner: "([^"]+)", name: "([^"]+)"\) \{ pullRequest\(number: (\d+)\) \{ title headRefName \} \}'))
		[IO.File]::AppendAllText($env:OTP_LOG, "github graphql$(if ($PartialData) { ' partial' }) $(@($fields | ForEach-Object { "$($_.Groups[3].Value)#$($_.Groups[4].Value)" }) -join ' ')`n")
		if ($env:OTP_TITLES_FAIL) { throw "GitHub did not $($What): $env:OTP_TITLES_FAIL" }
		$titles = if ($env:OTP_TITLES) { ConvertFrom-Json -InputObject $env:OTP_TITLES -AsHashtable } else { @{} }
		$data = [ordered]@{}
		foreach ($field in $fields) {
			$known = $titles["$($field.Groups[3].Value)#$($field.Groups[4].Value)"]
			$data["p$($field.Groups[1].Value)"] = [pscustomobject]@{ pullRequest = $(if ($known) { [pscustomobject]@{ title = $known.title; headRefName = $known.branch } }) }
		}
		return [pscustomobject]@{ data = [pscustomobject]$data }
	}
	[IO.File]::AppendAllText($env:OTP_LOG, "github $($Arguments -join ' ')`n")
	if ($env:OTP_SEARCH_FAIL) { throw "GitHub did not $($What): $env:OTP_SEARCH_FAIL" }
	if ($env:OTP_SEARCH) { ConvertFrom-Json -InputObject $env:OTP_SEARCH -NoEnumerate }
}
Set-Alias -Name Invoke-GitHubApi -Value Invoke-TestGitHubApi -Scope Global
Remove-Alias -Name Invoke-EdiLoginProcess -Scope Global -Force
'@
$script = Join-Path $copy 'OpenTaskPR.ps1'
$source = [IO.File]::ReadAllText($script)
$line = ". (Join-Path `$PSScriptRoot 'Common\common.ps1')"
if ($source.IndexOf($line) -lt 0) { throw 'OpenTaskPR.ps1 has no line that loads Common\common.ps1.' }
[IO.File]::WriteAllText($script, $source.Replace($line, "$line`n. '$($testBarrier.Replace("'", "''"))'`n$stubs"))

$task = '11111111-1111-1111-1111-111111111111'

# The JSON of GetReviewTaskPR for the task, with the pull requests of the numbers in CargoWise.
function New-ReviewRecord {
	param([string]$Type = 'CBC', [string]$Title = 'Code Review', [string]$Source = 'task', [int[]]$Numbers = @(), [string]$Job = 'WI01234567', [string]$ErrorText)
	ConvertTo-Json -Depth 5 -Compress ([ordered]@{
		task = $task; type = $Type; title = $Title; workflow = $null; job = $(if ($Job) { $Job }); source = $(if ($Numbers.Count) { $Source }); sourceTask = $null; completedAt = $null
		pullRequests = @($Numbers | ForEach-Object { [ordered]@{ url = "https://github.com/WiseTechGlobal/CargoWise/pull/$_"; repository = 'CargoWise'; number = $_ } })
		otherPullRequests = @(); error = $(if ($ErrorText) { $ErrorText })
	})
}

# The JSON of GetAspectTaskPR -AllAspects: one record for each hashtable { aspect; number; error }, with the pull request
# of the number in CargoWise.Database.
function New-AspectRecords {
	param([object[]]$Aspects)
	ConvertTo-Json -Depth 5 -Compress @(foreach ($aspect in $Aspects) {
		[ordered]@{
			task = $task; job = 'WI01234567'; aspect = $aspect.aspect
			pullRequests = @(if ($aspect.number) { [ordered]@{ url = "https://github.com/WiseTechGlobal/CargoWise.Database/pull/$($aspect.number)/files"; title = "WI01234567 - Aspect $($aspect.number)" } })
			error = $aspect.error
		}
	})
}

# Sets the answers of the stubs, clears the records, and runs the copy of OpenTaskPR.
function Invoke-OpenTaskPR {
	param([string[]]$Arguments = @($task), [string]$Review, [int]$ReviewCode, [string]$ReviewError, [int]$ReviewSleep, [string]$Review2, [int]$Review2Code, [string]$Review3,
		[string]$Review2Error, [string]$Aspect, [int]$AspectCode, [string]$AspectError, [int]$AspectSleep, [switch]$SignIn, [int]$LoginCode, [string]$Search,
		[string]$SearchFail, [string]$Titles, [string]$TitlesFail, [object[]]$InputLines)
	$env:OTP_REVIEW = $Review
	$env:OTP_REVIEW_CODE = "$ReviewCode"
	$env:OTP_REVIEW_ERR = $ReviewError
	$env:OTP_REVIEW2 = $Review2
	$env:OTP_REVIEW2_CODE = "$Review2Code"
	$env:OTP_REVIEW2_ERR = $Review2Error
	$env:OTP_REVIEW3 = $Review3
	$env:OTP_REVIEW3_CODE = '0'
	$env:OTP_TITLES = $Titles
	$env:OTP_TITLES_FAIL = $TitlesFail
	$env:OTP_REVIEW_SLEEP = $(if ($ReviewSleep) { "$ReviewSleep" })
	$env:OTP_ASPECT = $Aspect
	$env:OTP_ASPECT_CODE = "$AspectCode"
	$env:OTP_ASPECT_ERR = $AspectError
	$env:OTP_ASPECT_SLEEP = $(if ($AspectSleep) { "$AspectSleep" })
	$env:OTP_SIGN_IN = $(if ($SignIn) { '1' })
	$env:OTP_LOGIN_CODE = "$LoginCode"
	$env:OTP_SEARCH = $Search
	$env:OTP_SEARCH_FAIL = $SearchFail
	foreach ($file in $log, $opened, $signedIn, $env:OTP_ASPECT_PID) { Remove-Item -LiteralPath $file -ErrorAction SilentlyContinue }
	if ($PSBoundParameters.ContainsKey('InputLines')) {
		Invoke-TestScript -Script $script -Arguments $Arguments -InputLines $InputLines -AllowQuestions
	} else {
		Invoke-TestScript -Script $script -Arguments $Arguments
	}
}
function Get-Opened { @(if (Test-Path -LiteralPath $opened) { Get-Content -LiteralPath $opened | Where-Object { $_ } }) }
function Get-Log { if (Test-Path -LiteralPath $log) { [IO.File]::ReadAllText($log) } else { '' } }
function Get-LogLines { param([string]$Prefix) @((Get-Log) -split "`n" | Where-Object { $_ -like "$Prefix *" }) }
function Get-PullRequestUrls { param([int[]]$Numbers) @($Numbers | ForEach-Object { "https://github.com/WiseTechGlobal/CargoWise/pull/$_" }) }
function Get-AspectUrl { param([int]$Number) "https://github.com/WiseTechGlobal/CargoWise.Database/pull/$Number" }
function Get-Count { param([string]$Text, [string]$Pattern) [regex]::Matches($Text, $Pattern).Count }

# The pull requests of the notes of the task open at once, each once, without the rest of the link.
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Numbers 11, 12)
Assert-Test 'notes: the pull requests open' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq ((Get-PullRequestUrls 11, 12) -join ' ')) "$($r.Code) :: $(Get-Opened) :: $($r.Text)"
Assert-Test 'notes: the message names the source' ($r.Text -match 'opened 2 pull requests \(the notes of the task\): CargoWise#11, CargoWise#12') $r.Text
Assert-Test 'notes: GetReviewTaskPR ran without EdiLogin' (((Get-LogLines 'review') -join '|') -eq "review $task -Format Json -NoLogin") (Get-Log)
Assert-Test 'notes: no search on GitHub, no EdiLogin' ((Get-Log) -notmatch '(?m)^(github -X GET search|login)') (Get-Log)
Assert-Test 'notes: one request of the titles' (((Get-LogLines 'github') -join '|') -eq 'github graphql partial CargoWise#11 CargoWise#12') (Get-Log)

# An aspect review task: the pull request of its aspect reviews, with its title, once, not those of the SH0 task.
$aspectJson = New-AspectRecords @(@{ aspect = 'Transformations'; number = 7 }, @{ aspect = 'DB Schema'; number = 7 })
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'CBS' -Title 'Aspect Review - Transformations' -Source 'SH0' -Numbers 11, 12) -Aspect $aspectJson
Assert-Test 'aspect: the pull request of the aspect reviews, once' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq (Get-AspectUrl 7)) "$(Get-Opened) :: $($r.Text)"
Assert-Test 'aspect: the message' ($r.Text -match 'opened 1 pull request \(the aspect reviews of the task\): CargoWise\.Database#7') $r.Text
Assert-Test 'aspect: GetAspectTaskPR without EdiLogin' (((Get-LogLines 'aspect') -join '|') -eq "aspect $task -AllAspects -Format Json -NoLogin") (Get-Log)

# An aspect review task by its title only.
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'CBC' -Title 'Aspect Review - DB Schema' -Numbers 11) -Aspect $aspectJson
Assert-Test 'aspect by the title' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq (Get-AspectUrl 7)) "$(Get-Opened) :: $($r.Text)"

# A task with an aspect review only in its title and without a line of DAT: the pull requests of GetReviewTaskPR, and
# no problem of GetAspectTaskPR.
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'COD' -Title 'Address aspect review comments' -Numbers 11) -AspectCode 1 -AspectError "The notes of task $task have no line 'Please review ... Aspect Data'. Give the task of an aspect review."
Assert-Test 'title only, no DAT line: no problem' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq ((Get-PullRequestUrls 11) -join ' ') -and $r.Text -notmatch 'Please review') "$(Get-Opened) :: $($r.Text)"

# The same task when GetAspectTaskPR fails for another reason: the problem shows.
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'COD' -Title 'Address aspect review comments' -Numbers 11) -AspectCode 1 -AspectError 'Crikey did not accept the Windows sign-in (HTTP 401).'
Assert-Test 'title only, other problem: it shows' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq ((Get-PullRequestUrls 11) -join ' ') -and $r.Text -match 'HTTP 401') "$(Get-Opened) :: $($r.Text)"

# A CBS task without a line of DAT: the problem without the advice to give an aspect review task.
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'CBS' -Title 'Aspect Review' -Source 'SH0' -Numbers 11) -AspectCode 1 -AspectError "The notes of task $task have no line 'Please review ... Aspect Data'. Give the task of an aspect review."
Assert-Test 'CBS without DAT line: the problem, no advice' ($r.Code -eq 0 -and $r.Text -match 'have no line' -and $r.Text -notmatch 'Give the task of an aspect review') $r.Text

# The advice of a problem of GetAspectTaskPR names OpenTaskPR.
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'CBS' -Title 'Aspect Review' -Source 'SH0' -Numbers 11) -AspectCode 1 -AspectError "ediProd does not accept the sign-in of the edi CLI. Run EdiLogin or 'edi login', then run GetAspectTaskPR again."
Assert-Test 'aspect problem: the advice names OpenTaskPR' ($r.Code -eq 0 -and $r.Text -match 'then run OpenTaskPR again\.' -and $r.Text -notmatch 'run GetAspectTaskPR again') $r.Text

# An aspect review task whose aspect reviews have no pull request: the pull requests of GetReviewTaskPR, and the problem
# once, which the real GetAspectTaskPR writes to its error output and into the JSON.
$noPullRequest = New-AspectRecords @(@{ aspect = 'Transformations'; error = 'The aspect review has no pull request.' })
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'CBS' -Title 'Aspect Review - Transformations' -Source 'SH0' -Numbers 11) -Aspect $noPullRequest -AspectCode 1 -AspectError 'https://crikey.wtg.zone/AspectReview/1: The aspect review has no pull request.'
Assert-Test 'aspect without PR: those of the SH0 task' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq ((Get-PullRequestUrls 11) -join ' ') -and $r.Text -match '\(the notes of the SH0 task\)') "$(Get-Opened) :: $($r.Text)"
Assert-Test 'aspect without PR: the problem once' ((Get-Count $r.Text 'The aspect review has no pull request') -eq 1) $r.Text

# One aspect review has a pull request and another one a problem: the pull request opens, and the problem shows.
$partial = New-AspectRecords @(@{ aspect = 'Transformations'; number = 7 }, @{ aspect = 'DB Schema'; error = 'Crikey could not return the aspect review (HTTP 500).' })
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'CBS' -Title 'Aspect Review' -Numbers 11) -Aspect $partial -AspectCode 1
Assert-Test 'aspect partly: the pull request and the problem' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq (Get-AspectUrl 7) -and $r.Text -match 'HTTP 500') "$(Get-Opened) :: $($r.Text)"

# GetAspectTaskPR found the pull request in the submission: it ends with exit code 0 and a warning in its error output.
# The pull request opens, and the warning shows.
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'CBS' -Title 'Aspect Review' -Numbers 11) -Aspect (New-AspectRecords @(@{ aspect = 'Transformations'; number = 7 })) -AspectError 'https://crikey.wtg.zone/AspectReview/1: Crikey matched the data of the aspect with no pull request. The pull request comes from the submission.'
Assert-Test 'aspect PR of the submission: the pull request and the warning' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq (Get-AspectUrl 7) -and (Get-Count $r.Text 'The pull request comes from the submission') -eq 1) "$(Get-Opened) :: $($r.Text)"

# GetReviewTaskPR cannot read the task, but GetAspectTaskPR found the pull request.
$r = Invoke-OpenTaskPR -ReviewCode 1 -ReviewError 'ediProd could not return the tasks of the workflow (HTTP 500).' -Aspect $aspectJson
Assert-Test 'no record, aspect PR: it opens' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq (Get-AspectUrl 7)) "$($r.Code) :: $(Get-Opened) :: $($r.Text)"

# A task that is no aspect review does not wait for GetAspectTaskPR, and stops it. GetReviewTaskPR answers after 3
# seconds: GetAspectTaskPR has then written its process ID.
$clock = [Diagnostics.Stopwatch]::StartNew()
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Numbers 11) -ReviewSleep 3 -Aspect $aspectJson -AspectSleep 60
$seconds = $clock.Elapsed.TotalSeconds
$aspectPid = if (Test-Path -LiteralPath $env:OTP_ASPECT_PID) { [int](Get-Content -LiteralPath $env:OTP_ASPECT_PID) }
$aspectProcess = if ($aspectPid) { Get-Process -Id $aspectPid -ErrorAction SilentlyContinue }
Assert-Test 'no aspect: no wait for GetAspectTaskPR' ($r.Code -eq 0 -and $seconds -lt 30 -and ((Get-Opened) -join ' ') -eq ((Get-PullRequestUrls 11) -join ' ')) "$seconds s :: $($r.Text)"
Assert-Test 'no aspect: GetAspectTaskPR stopped' ($aspectPid -and -not $aspectProcess) "process $aspectPid"
if ($aspectProcess) { Stop-Process -Id $aspectPid -Force -ErrorAction SilentlyContinue }

# No pull request of the task: the open pull requests of the job on GitHub whose texts have the job number.
$search = ConvertTo-Json -Depth 5 -Compress ([ordered]@{ total_count = 3; items = @(
	[ordered]@{ html_url = 'https://github.com/WiseTechGlobal/CargoWise/pull/21'; title = 'WI01234567 - Fix'; body = '' }
	[ordered]@{ html_url = 'https://github.com/WiseTechGlobal/Customs.Specifications/pull/22'; title = 'Design'; body = 'Work item: [WI01234567](https://ediprod)' }
	[ordered]@{ html_url = 'https://github.com/WiseTechGlobal/CargoWise/pull/23'; title = 'WI012345678 - Other'; body = 'WI01234567x' }
) })
$noLinks = New-ReviewRecord -Type 'CDF' -Title 'Test Driven Development' -ErrorText 'The notes of the task have no link of a pull request, and WI01234567 has no completed SH0 task.'
$r = Invoke-OpenTaskPR -Review $noLinks -ReviewCode 1 -ReviewError 'The notes of the task have no link of a pull request.' -Search $search
Assert-Test 'job: the open pull requests with the job number' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq 'https://github.com/WiseTechGlobal/CargoWise/pull/21 https://github.com/WiseTechGlobal/Customs.Specifications/pull/22') "$(Get-Opened) :: $($r.Text)"
Assert-Test 'job: the search of the owner, open pull requests' ((Get-Log) -match '(?m)^github -X GET search/issues -f q=WI01234567 org:TestOwner is:pr is:open in:title,body -f per_page=100$') (Get-Log)
Assert-Test 'job: the reason and the source' ($r.Text -match 'has no completed SH0 task\. Searching GitHub for the open pull requests of WI01234567' -and $r.Text -match '\(the open pull requests of WI01234567 on GitHub\)') $r.Text
Assert-Test 'job: no error line of GetReviewTaskPR' ($r.Text -notmatch 'GetReviewTaskPR:') $r.Text

# No pull request of the task, and none on GitHub: exit code 1 and the reason.
$r = Invoke-OpenTaskPR -Review $noLinks -ReviewCode 1 -Search '{"total_count":0,"items":[]}'
Assert-Test 'none: exit code 1, nothing opened' ($r.Code -eq 1 -and -not (Get-Opened).Count) "$($r.Code) :: $($r.Text)"
Assert-Test 'none: the reason' ($r.Text -match 'OpenTaskPR: The notes of the task have no link of a pull request, and WI01234567 has no completed SH0 task\. GitHub has no open pull request of WI01234567\.') $r.Text

# The search on GitHub fails: exit code 1 and the message.
$r = Invoke-OpenTaskPR -Review $noLinks -ReviewCode 1 -SearchFail 'HTTP 502'
Assert-Test 'search fails: exit code 1' ($r.Code -eq 1 -and $r.Text -match 'GitHub did not search the pull requests of WI01234567: HTTP 502' -and -not (Get-Opened).Count) "$($r.Code) :: $($r.Text)"

# The notes give pull requests of other jobs: another job number in the title, or only in the branch, makes a pull
# request of another job; a pull request without a job number counts.
$titles = ConvertTo-Json -Compress @{
	'CargoWise#11' = @{ title = 'WI01234567 - Own work'; branch = 'AEM/WI01234567-own' }
	'CargoWise#12' = @{ title = 'WI07654321 - Other work'; branch = 'XYZ/WI07654321/other' }
	'CargoWise#13' = @{ title = 'Cross country check'; branch = 'ARG/WI01154087-check' }
	'CargoWise#14' = @{ title = 'No number'; branch = 'feature/no-number' }
	'CargoWise#15' = @{ title = 'Fix'; branch = 'aem/wi01234567-fix' }
	'CargoWise#16' = @{ title = 'WI07654321 and WI01234567 - Shared'; branch = 'XYZ/shared' }
	'CargoWise#17' = @{ title = 'Patch'; branch = 'qgl-patcher/DNZ/CW20260806/WI0765432199d3d34' }
	'CargoWise#18' = @{ title = 'WI08888888 - Third work'; branch = 'XYZ/WI08888888' }
	'CargoWise#19' = @{ title = 'Populate the field'; branch = 'BZG/CS02490575_Fix' }
}

# A pull request with only the number of an incident, such as the fix of the incident of the work item: it counts.
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'CBC' -Numbers 19) -Titles $titles
Assert-Test 'incident number only: it counts' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq ((Get-PullRequestUrls 19) -join ' ') -and (Get-LogLines 'review').Count -eq 1) "$(Get-Opened) :: $($r.Text)"

# The job number in small letters only in the branch, and both numbers in the title: these pull requests count. A
# branch of a patch that puts digits of a commit right after a number gives no number (the title of a patch usually has
# it): such a pull request counts.
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'CDF' -Numbers 15, 16, 17) -Titles $titles
Assert-Test 'job numbers: the own ones count' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq ((Get-PullRequestUrls 15, 16, 17) -join ' ') -and $r.Text -notmatch 'other jobs') "$(Get-Opened) :: $($r.Text)"
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'CDF' -Numbers 11, 12, 13, 14) -Titles $titles
Assert-Test 'other jobs: the own and the unknown pull requests open' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq ((Get-PullRequestUrls 11, 14) -join ' ')) "$(Get-Opened) :: $($r.Text)"
Assert-Test 'other jobs: the message' ($r.Text -match 'the pull requests of other jobs do not count: CargoWise#12 \(WI07654321\); CargoWise#13 \(WI01154087\)\.') $r.Text
Assert-Test 'other jobs: one search, one request of the titles' ((Get-LogLines 'review').Count -eq 1 -and ((Get-LogLines 'github') -join '|') -eq 'github graphql partial CargoWise#11 CargoWise#12 CargoWise#13 CargoWise#14') (Get-Log)

# The notes give only pull requests of other jobs: GetReviewTaskPR goes on without them, and the notes of the SH0 task
# give the pull request of the job.
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'CDF' -Numbers 12, 13) -Review2 (New-ReviewRecord -Type 'CDF' -Source 'SH0' -Numbers 21) -Titles $titles
Assert-Test 'only other jobs: the next notes' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq ((Get-PullRequestUrls 21) -join ' ') -and $r.Text -match '\(the notes of the SH0 task\)') "$(Get-Opened) :: $($r.Text)"
Assert-Test 'only other jobs: GetReviewTaskPR again with -Ignore' (((Get-LogLines 'review') -join '|') -eq "review $task -Format Json -NoLogin|review $task -Format Json -NoLogin -Ignore $((Get-PullRequestUrls 12, 13) -join ',')") (Get-Log)

# The next notes give pull requests of other jobs again: a third run leaves out all of them.
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'CDF' -Numbers 12) -Review2 (New-ReviewRecord -Type 'CDF' -Source 'SH0' -Numbers 18) -Review3 (New-ReviewRecord -Type 'CDF' -Source 'review' -Numbers 11) -Titles $titles
Assert-Test 'three runs: the pull request of the job' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq ((Get-PullRequestUrls 11) -join ' ') -and $r.Text -match '\(the notes of an earlier task of the same type\)') "$(Get-Opened) :: $($r.Text)"
Assert-Test 'three runs: the ignored links add up' (((Get-LogLines 'review') -join '|') -eq "review $task -Format Json -NoLogin|review $task -Format Json -NoLogin -Ignore $((Get-PullRequestUrls 12) -join ',')|review $task -Format Json -NoLogin -Ignore $((Get-PullRequestUrls 12, 18) -join ',')") (Get-Log)

# Only pull requests of other jobs, and no next notes: the open pull requests of the job on GitHub.
$noNext = New-ReviewRecord -Type 'CDF' -ErrorText 'The notes of the task have no link of a pull request other than the ignored ones, and WI01234567 has no completed SH0 task.'
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'CDF' -Numbers 12) -Review2 $noNext -Review2Code 1 -Titles $titles -Search $search
Assert-Test 'only other jobs, no next notes: the search on GitHub' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq 'https://github.com/WiseTechGlobal/CargoWise/pull/21 https://github.com/WiseTechGlobal/Customs.Specifications/pull/22' -and $r.Text -match 'no link of a pull request of this job, and WI01234567 has no completed SH0 task\. Searching GitHub') "$(Get-Opened) :: $($r.Text)"

# The search on GitHub finds a pull request of another job whose description names the job: it stays out.
$searchWithOther = ConvertTo-Json -Depth 5 -Compress ([ordered]@{ total_count = 2; items = @(
	[ordered]@{ html_url = 'https://github.com/WiseTechGlobal/CargoWise/pull/12'; title = 'WI07654321 - Other work'; body = 'Follows WI01234567.' }
	[ordered]@{ html_url = 'https://github.com/WiseTechGlobal/CargoWise/pull/21'; title = 'WI01234567 - Fix'; body = '' }
) })
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'CDF' -Numbers 12) -Review2 $noNext -Review2Code 1 -Titles $titles -Search $searchWithOther
Assert-Test 'search: the other job stays out' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq ((Get-PullRequestUrls 21) -join ' ')) "$(Get-Opened) :: $($r.Text)"
# The search finds only the pull request of another job: the notice tells it, and the question comes.
$searchOnlyOther = ConvertTo-Json -Depth 5 -Compress ([ordered]@{ total_count = 1; items = @([ordered]@{ html_url = 'https://github.com/WiseTechGlobal/CargoWise/pull/12'; title = 'WI07654321 - Other work'; body = 'Follows WI01234567.' }) })
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'CDF' -Numbers 12) -Review2 $noNext -Review2Code 1 -Titles $titles -Search $searchOnlyOther -InputLines @('n')
Assert-Test 'search: only the other job, the notice' ($r.Code -eq 0 -and -not (Get-Opened).Count -and $r.Text -match 'found on GitHub only pull requests of other jobs that name WI01234567\.') "$(Get-Opened) :: $($r.Text)"

# The run without them cannot read ediProd: the reason tells it.
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'CDF' -Numbers 12) -Review2Code 1 -Review2Error 'ediProd could not return the tasks of the workflow (HTTP 500).' -Titles $titles -Search $search
Assert-Test 'next notes fail: the reason' ($r.Code -eq 0 -and $r.Text -match 'the next notes could not be read: ediProd could not return the tasks of the workflow \(HTTP 500\)\. Searching GitHub') $r.Text

# Only pull requests of other jobs, and none on GitHub, such as of the incident of a work item: the list and the question.
$noOpen = '{"total_count":0,"items":[]}'
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'CDF' -Numbers 12) -Review2 $noNext -Review2Code 1 -Titles $titles -Search $noOpen -InputLines @('')
Assert-Test 'other jobs only: the question, Enter opens them' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq ((Get-PullRequestUrls 12) -join ' ') -and $r.Text -match 'found no pull request of WI01234567\. The notes give only pull requests of other jobs: CargoWise#12 \(WI07654321\)\.' -and $r.Text -match 'found 1 pull request \(pull requests of other jobs in the notes\)') "$(Get-Opened) :: $($r.Text)"
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'CDF' -Numbers 12) -Review2 $noNext -Review2Code 1 -Titles $titles -Search $noOpen -InputLines @('n')
Assert-Test 'other jobs only: n opens none' ($r.Code -eq 0 -and -not (Get-Opened).Count -and $r.Text -match 'Enter opens it, n opens none') "$(Get-Opened) :: $($r.Text)"
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'CDF' -Numbers 12) -Review2 $noNext -Review2Code 1 -Titles $titles -Search $noOpen
Assert-Test 'other jobs only: no answer opens nothing' ($r.Code -eq 1 -and -not (Get-Opened).Count -and $r.Text -match 'No answer came') "$($r.Code) :: $($r.Text)"
$r = Invoke-OpenTaskPR -Arguments @($task, '-All') -Review (New-ReviewRecord -Type 'CDF' -Numbers 12) -Review2 $noNext -Review2Code 1 -Titles $titles -Search $noOpen
Assert-Test 'other jobs only, -All: no question' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq ((Get-PullRequestUrls 12) -join ' ') -and $r.Text -notmatch 'Enter opens') "$(Get-Opened) :: $($r.Text)"
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'CDF' -Numbers 12) -Review2 $noNext -Review2Code 1 -Titles $titles -SearchFail 'HTTP 502' -InputLines @('')
Assert-Test 'other jobs only, search fails: the problem and the question' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq ((Get-PullRequestUrls 12) -join ' ') -and $r.Text -match 'could not search GitHub for the pull requests of WI01234567: GitHub did not search the pull requests of WI01234567: HTTP 502\. The notes give only') "$(Get-Opened) :: $($r.Text)"
$r = Invoke-OpenTaskPR -Arguments @($task, '-NoOpen') -Review (New-ReviewRecord -Type 'CDF' -Numbers 12) -Review2 $noNext -Review2Code 1 -Titles $titles -Search $noOpen
Assert-Test 'other jobs only, -NoOpen: exit code 1' ($r.Code -eq 1 -and $r.Text -match 'The notes give only pull requests of other jobs' -and $r.Text -notmatch '(?m)^https://') "$($r.Code) :: $($r.Text)"

# GitHub does not give the titles: all pull requests of the notes open.
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'CDF' -Numbers 11, 12) -Titles $titles -TitlesFail 'HTTP 502'
Assert-Test 'no titles: no filter' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq ((Get-PullRequestUrls 11, 12) -join ' ') -and $r.Text -match 'could not read the titles of the pull requests on GitHub') "$(Get-Opened) :: $($r.Text)"

# A task without a job: no filter, no request of the titles.
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'CDF' -Job '' -Numbers 12) -Titles $titles
Assert-Test 'no job: no filter' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq ((Get-PullRequestUrls 12) -join ' ') -and (Get-Log) -notmatch 'graphql') "$(Get-Opened) :: $(Get-Log)"

# No pull request, and no job: no search.
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Job '' -ErrorText 'The notes of the task have no link of a pull request.') -ReviewCode 1
Assert-Test 'no job: exit code 1 without a search' ($r.Code -eq 1 -and $r.Text -match 'has no job to search for on GitHub' -and (Get-Log) -notmatch '(?m)^github') "$($r.Code) :: $($r.Text)"

# ediProd does not return the task: the message of GetReviewTaskPR, not the noise of GetAspectTaskPR, and no search.
$r = Invoke-OpenTaskPR -ReviewCode 1 -ReviewError "ediProd has no task $task." -AspectCode 1 -AspectError "Task $task has no notes. Give the task of an aspect review."
Assert-Test 'no task: exit code 1 with the message' ($r.Code -eq 1 -and $r.Text -match "GetReviewTaskPR: ediProd has no task $task\." -and (Get-Log) -notmatch '(?m)^github' -and -not (Get-Opened).Count) "$($r.Code) :: $($r.Text) :: $(Get-Log)"
Assert-Test 'no task: no message of GetAspectTaskPR' ($r.Text -notmatch 'Give the task of an aspect review') $r.Text

# No task argument.
$r = Invoke-OpenTaskPR -Arguments @()
Assert-Test 'no argument: exit code 1' ($r.Code -eq 1 -and $r.Text -match 'Give the task' -and -not (Get-Log)) "$($r.Code) :: $($r.Text)"

# GetReviewTaskPR gives neither a record nor a message.
$r = Invoke-OpenTaskPR -ReviewCode 1
Assert-Test 'no record, no message: a message' ($r.Code -eq 1 -and $r.Text -match 'GetReviewTaskPR gave no result and no message') "$($r.Code) :: $($r.Text)"

# The exit code 130 of GetReviewTaskPR, after Ctrl+C: OpenTaskPR ends with it, and stops GetAspectTaskPR at once.
$clock = [Diagnostics.Stopwatch]::StartNew()
$r = Invoke-OpenTaskPR -ReviewCode 130 -ReviewSleep 3 -Aspect $aspectJson -AspectSleep 60
$seconds = $clock.Elapsed.TotalSeconds
$aspectPid = if (Test-Path -LiteralPath $env:OTP_ASPECT_PID) { [int](Get-Content -LiteralPath $env:OTP_ASPECT_PID) }
$aspectProcess = if ($aspectPid) { Get-Process -Id $aspectPid -ErrorAction SilentlyContinue }
Assert-Test 'exit code 130 of GetReviewTaskPR' ($r.Code -eq 130 -and -not (Get-Opened).Count -and $seconds -lt 30) "$($r.Code) :: $seconds s :: $($r.Text)"
Assert-Test 'exit code 130: GetAspectTaskPR stopped' ($aspectPid -and -not $aspectProcess) "process $aspectPid"
if ($aspectProcess) { Stop-Process -Id $aspectPid -Force -ErrorAction SilentlyContinue }

# Without the sign-in: EdiLogin in the console, and the searches again, both without EdiLogin.
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Type 'CBS' -Title 'Aspect Review' -Source 'SH0' -Numbers 11) -Aspect $aspectJson -SignIn
Assert-Test 'sign-in: EdiLogin, then the pull request' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq (Get-AspectUrl 7) -and (Get-LogLines 'login').Count -eq 1) "$($r.Code) :: $(Get-Log) :: $($r.Text)"
Assert-Test 'sign-in: each search twice, without EdiLogin' (@(Get-LogLines 'review' | Where-Object { $_ -match '-NoLogin$' }).Count -eq 2 -and @(Get-LogLines 'aspect' | Where-Object { $_ -match '-NoLogin$' }).Count -eq 2) (Get-Log)
Assert-Test 'sign-in: the message' ($r.Text -match 'OpenTaskPR: ediProd does not accept the sign-in of the edi CLI\. Starting EdiLogin\.') $r.Text
$r = Invoke-OpenTaskPR -Arguments @($task, '-NoLogin') -Review (New-ReviewRecord -Numbers 11) -SignIn
Assert-Test 'sign-in with -NoLogin: no EdiLogin, exit code 1' ($r.Code -eq 1 -and -not (Get-LogLines 'login').Count -and $r.Text -match 'GetReviewTaskPR: ediProd does not accept the sign-in') "$($r.Code) :: $(Get-Log) :: $($r.Text)"
Assert-Test 'sign-in with -NoLogin: the advice names OpenTaskPR' ($r.Text -match 'then run OpenTaskPR again\.' -and $r.Text -notmatch 'run GetReviewTaskPR again') $r.Text
$r = Invoke-OpenTaskPR -Review (New-ReviewRecord -Numbers 11) -SignIn -LoginCode 1
Assert-Test 'sign-in fails: exit code 1, one search' ($r.Code -eq 1 -and $r.Text -match 'EdiLogin did not complete the sign-in' -and (Get-LogLines 'review').Count -eq 1 -and -not (Get-Opened).Count) "$($r.Code) :: $(Get-Log) :: $($r.Text)"

# More than 5: the list and the question.
$seven = New-ReviewRecord -Numbers 1, 2, 3, 4, 5, 6, 7
$r = Invoke-OpenTaskPR -Review $seven -InputLines @('2 4-5')
Assert-Test 'question: the list' ($r.Text -match 'found 7 pull requests \(the notes of the task\)' -and $r.Text -match '(?m)^\s+7  CargoWise#7$') $r.Text
Assert-Test 'question: numbers and a range' ($r.Code -eq 0 -and ((Get-Opened) -join ' ') -eq ((Get-PullRequestUrls 2, 4, 5) -join ' ')) "$(Get-Opened) :: $($r.Text)"
$r = Invoke-OpenTaskPR -Review $seven -InputLines @('')
Assert-Test 'question: Enter opens all' ($r.Code -eq 0 -and (Get-Opened).Count -eq 7) "$(Get-Opened) :: $($r.Text)"
foreach ($none in 'n', 'т') {
	$r = Invoke-OpenTaskPR -Review $seven -InputLines @($none)
	Assert-Test "question: $none opens none" ($r.Code -eq 0 -and -not (Get-Opened).Count -and $r.Text -match 'opened nothing') "$(Get-Opened) :: $($r.Text)"
}
$r = Invoke-OpenTaskPR -Review $seven -InputLines @('9', '0', '3-2', '1,3')
Assert-Test 'question: wrong answers ask again' ($r.Code -eq 0 -and (Get-Count $r.Text 'is not a choice') -eq 3 -and ((Get-Opened) -join ' ') -eq ((Get-PullRequestUrls 1, 3) -join ' ')) "$(Get-Opened) :: $($r.Text)"
$r = Invoke-OpenTaskPR -Review $seven -InputLines @('x')
Assert-Test 'question: no answer after a wrong one opens nothing' ($r.Code -eq 1 -and -not (Get-Opened).Count -and $r.Text -match 'give -All') "$($r.Code) :: $($r.Text)"
$r = Invoke-OpenTaskPR -Arguments @($task, '-All') -Review $seven
Assert-Test '-All: all without the question' ($r.Code -eq 0 -and (Get-Opened).Count -eq 7 -and $r.Text -notmatch 'Enter opens') "$(Get-Opened) :: $($r.Text)"

# -NoOpen: the links in the output, nothing in the browser, no question.
$env:OTP_REVIEW = $seven
$env:OTP_REVIEW_CODE = '0'
foreach ($name in 'OTP_REVIEW_ERR', 'OTP_REVIEW_SLEEP', 'OTP_ASPECT', 'OTP_ASPECT_ERR', 'OTP_ASPECT_SLEEP', 'OTP_SIGN_IN') { Remove-Item -LiteralPath "env:$name" -ErrorAction SilentlyContinue }
Remove-Item -LiteralPath $opened -ErrorAction SilentlyContinue
$links = @(& $testPwsh -NoProfile -NonInteractive -File $script $task -NoOpen 2>$null)
Assert-Test '-NoOpen: the links in the output' ($LASTEXITCODE -eq 0 -and ($links -join ' ') -eq ((Get-PullRequestUrls 1, 2, 3, 4, 5, 6, 7) -join ' ') -and -not (Get-Opened).Count) "$LASTEXITCODE :: $($links -join ' ')"

# -NoOpen with EdiLogin: its messages go to stderr, and the output has only the links.
$env:OTP_SIGN_IN = '1'
$env:OTP_LOGIN_CODE = '0'
Remove-Item -LiteralPath $signedIn, $log -ErrorAction SilentlyContinue
$links = @(& $testPwsh -NoProfile -NonInteractive -File $script $task -NoOpen 2>$null)
Assert-Test '-NoOpen with EdiLogin: only the links' ($LASTEXITCODE -eq 0 -and ($links -join ' ') -eq ((Get-PullRequestUrls 1, 2, 3, 4, 5, 6, 7) -join ' ') -and (Get-LogLines 'login').Count -eq 1) "$LASTEXITCODE :: $($links -join ' | ') :: $(Get-Log)"

Complete-Test
