# The check of the specifications of an implementation work of Impl. ImplStep.ps1 runs it before each review pass, and
# Impl at the start of each run does the same check itself (Update-SpecTracking of Common\Works.ps1). It reads the heads
# of the pull requests of the specifications again, and finds the specifications that the job got since the last check.
# The output is one line of JSON for the changes that no step gave to the agents yet: writer (the text for the agent that
# changes the code), reviewer (the text for the agents that review it), and keys (Get-SpecChangeKey). ImplStep marks them
# as given after the pass starts. Without such changes, the output is empty.
#
#   ImplSpec -Folder <folder of the work>
#
# Exit codes: 0 done, also without changes; 1 a problem (standard error).
[CmdletBinding(PositionalBinding = $false)]
param(
	[string]$Folder
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
Set-StrictMode -Off
$PSNativeCommandUseErrorActionPreference = $false
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
. (Join-Path $PSScriptRoot 'common.ps1')

trap {
	[Console]::Error.WriteLine("ImplSpec: $($_.Exception.Message)")
	exit 1
}

if (-not $Folder) { throw 'Give -Folder: the folder of the work.' }
$Folder = [IO.Path]::GetFullPath($Folder)
$stateFile = Join-Path $Folder 'impl.json'
if (-not (Test-Path -LiteralPath $stateFile -PathType Leaf)) { throw "$Folder is not the folder of a work of Impl: it has no impl.json." }
$work = [IO.File]::ReadAllText($stateFile) | ConvertFrom-Json
# A design work is the specification; a work without a job has none.
if ($work.kind -eq 'design' -or [string]$work.job -notmatch '^(?:WI|CS|PRJ)\d{5,}$') { exit 0 }
$jobFolder = Find-JobFolder $work.job
if (-not $jobFolder) { exit 0 }
$login = try { Get-GitHubLogin } catch { $null }
# The pull requests of all repositories of the work are its own: they are no specifications.
$ownLinks = @(@([string]$work.pullRequest) + @($work.moreRepositories | Where-Object { $_ } | ForEach-Object { [string]$_.pullRequest }))
$changes = @(Update-SpecTracking $Folder $jobFolder ([string]$work.job) $login $ownLinks ([string]$work.branch))
if (-not $changes.Count) { exit 0 }
[Console]::Out.WriteLine((ConvertTo-Json -Compress -InputObject ([ordered]@{
	writer = Format-SpecChanges $changes 'writer'
	reviewer = Format-SpecChanges $changes 'reviewer'
	keys = @($changes | ForEach-Object { Get-SpecChangeKey $_ })
})))
exit 0
