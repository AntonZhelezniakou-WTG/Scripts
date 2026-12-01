# OpenTaskPR.ps1: the pull requests of the notes of a task, of the aspect reviews of an aspect review task (by its type or
# its title; those of GetReviewTaskPR when the aspect reviews have none; each problem once, also beside a found pull
# request, with the advice for OpenTaskPR; no problem for a task with an aspect review only in its title and without a
# line of DAT; and those of the aspect reviews when GetReviewTaskPR cannot read the task), the open pull requests of the job
# on GitHub when the task has none (only those whose texts have the job number), a task without a job, no pull request at
# all, a task that ediProd does not return (also without a message), the sign-in (EdiLogin and a second search, none with
# -NoLogin, a failed EdiLogin, only the links in the output of -NoOpen), the exit code 130 of GetReviewTaskPR, the
# question for more than 5 pull requests (numbers, ranges, Enter, n, wrong answers, no input), -All, -NoOpen, and the stop
# of GetAspectTaskPR when the task is no aspect review.
# A scratch copy of OpenTaskPR.ps1 and Common, with stub GetReviewTaskPR.ps1, GetAspectTaskPR.ps1, and EdiLogin.ps1 next to
# it, which answer from OTP_* variables and record their arguments. The copy loads the barrier (TestBarrier.ps1) and then
# global aliases after it loads Common\common.ps1: Open-PullRequestPage records the links instead of the browser, and
# Invoke-GitHubApi answers the search from OTP_SEARCH and records its arguments. The real Invoke-EdiLoginProcess of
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
if ($env:OTP_REVIEW_ERR) { [Console]::Error.WriteLine("GetReviewTaskPR: $env:OTP_REVIEW_ERR") }
if ($env:OTP_REVIEW) { [Console]::Out.WriteLine($env:OTP_REVIEW) }
exit [int]$env:OTP_REVIEW_CODE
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
	param([string[]]$Arguments, [string]$What)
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
	param([string[]]$Arguments = @($task), [string]$Review, [int]$ReviewCode, [string]$ReviewError, [int]$ReviewSleep, [string]$Aspect, [int]$AspectCode,
		[string]$AspectError, [int]$AspectSleep, [switch]$SignIn, [int]$LoginCode, [string]$Search, [string]$SearchFail, [object[]]$InputLines)
	$env:OTP_REVIEW = $Review
	$env:OTP_REVIEW_CODE = "$ReviewCode"
	$env:OTP_REVIEW_ERR = $ReviewError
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
Assert-Test 'notes: no search on GitHub, no EdiLogin' ((Get-Log) -notmatch '(?m)^(github|login)') (Get-Log)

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
