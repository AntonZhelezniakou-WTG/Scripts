<#
.SYNOPSIS
Creates a new branch: in a new worktree, or in the current checkout.

.DESCRIPTION
Run create in a checkout of the repository, or give the checkout with -WorkDir. The new branch starts at the
commit of that checkout. In a repository with a baseline (Configuration\Paths.json, baselines), the worktree is a
copy of the baseline, and a branch that starts on main or master starts at the baseline commit.

create writes the folders of the name as the existing branches write them, such as AEM/ for aem/. Then it asks:
  - Whether to add the prefix AEM/ to a name without it. -NoPrefix keeps the name.
  - Whether to switch to the branch, when it exists locally or on origin. Then branches opens it.
  - Whether to make a worktree, or a branch in the current checkout. -Mode answers this.
  - Whether to push the branch to origin. -Push pushes without the question.
In Windows Terminal and Rex, a new tab makes the worktree.

A non-interactive run never waits for input. Use -NonInteractive to start one. A run is also non-interactive
when its input is redirected, for example in an agent or a script. Some agent terminals have a console: an agent
must always give -NonInteractive. Such a run:
  - Adds the prefix AEM/, unless -NoPrefix.
  - Makes a worktree, unless -Mode Branch.
  - Pushes the branch only with -Push.
  - Opens no terminal tab: it makes the worktree itself.
  - Stops when the branch exists, and changes nothing.
  - Stops when origin does not give the list of its branches. A repository without origin has no such check.
  - Deletes the incomplete worktree and the new branch when it cannot make the worktree from a baseline.
The last line of its output is the result, as one line of JSON:
  {"status":"created","branch":"AEM/WI01234567","mode":"Worktree","path":"D:\\wt\\CW\\01234567","commit":"<sha>","pushed":false}
  {"status":"exists","branch":"AEM/WI01234567","where":"local","path":"D:\\wt\\CW\\01234567"}
branch is the name after the changes of create. path is the folder of the branch: the new worktree, or the
checkout of -Mode Branch. For a branch that exists, where is local or origin, and path is the checkout that has the
branch checked out, or null. The lines before the result are the progress.

Exit codes of a non-interactive run:
  0  create made the branch, and pushed it with -Push.
  1  An error. The output tells the reason, and has no result line.
  2  The branch exists. create changed nothing.
  3  create made the branch, but the push failed.
An interactive run exits with code 1 after an error, and with code 0 in other cases. When it switches to a
branch that exists, it exits with the code of branches.

.PARAMETER BranchName
The name of the new branch.

.PARAMETER WorkDir
A folder in the checkout where the branch starts. The default is the current folder.

.PARAMETER Mode
Worktree makes the branch in a new worktree, in the worktree folder of the repository (Configuration\Paths.json).
Branch makes it in the checkout of -WorkDir, and switches that checkout to it. Without -Mode, an interactive run
shows a menu, and a non-interactive run makes a worktree.

.PARAMETER NoPrefix
Keep a name that does not start with AEM/ as it is.

.PARAMETER Push
Push the branch to origin, and set origin as its upstream. An interactive run then does not ask.

.PARAMETER NonInteractive
Do not show menus or questions, do not open a terminal tab, and do not wait for a key.

.PARAMETER Help
Show this help.

.EXAMPLE
create AEM/WI01234567
Asks the questions, and creates the branch.

.EXAMPLE
pwsh -NoProfile -File create.ps1 -NonInteractive -WorkDir C:\git\WiseTechGlobal\DevTools -BranchName WI01234567
Creates the branch AEM/WI01234567 in a new worktree, without a question and without a push.

.EXAMPLE
pwsh -NoProfile -File create.ps1 -NonInteractive -Mode Branch -NoPrefix -Push -BranchName fix/typo
Creates the branch fix/typo in the current checkout, and pushes it.
#>
param(
	[Parameter(Position = 0)]
	[string]$BranchName,
	[Parameter(Position = 1)]
	[string]$WorkDir,
	[ValidateSet('Worktree', 'Branch')]
	[string]$Mode,
	[switch]$NoPrefix,
	[switch]$Push,
	[switch]$NonInteractive,
	[Alias('h')]
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = "Stop"

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	exit 0
}

. (Join-Path $PSScriptRoot "Common\common.ps1")

# An agent or a script runs the command: nothing may wait for input, and no terminal tab opens.
# Wait-AnyKey and Confirm-Action of common.ps1 read this.
$UnattendedRun = $NonInteractive -or [Console]::IsInputRedirected

# Shows an error and ends the run with exit code 1. A person gets a pause first, as the window may close.
function Exit-WithError([string]$Message, [string]$Hint) {
	Write-Host "Error: $Message" -ForegroundColor Red
	if ($Hint) { Write-Host $Hint -ForegroundColor Yellow }
	Wait-AnyKey
	exit 1
}

# The result of a non-interactive run: one line of JSON, the last line of the output.
function Write-Result([System.Collections.IDictionary]$Result) {
	if ($UnattendedRun) { ConvertTo-Json -InputObject $Result -Compress }
}

# Backward compatibility for old positional order: create.ps1 <workdir> <branch>. create.cmd
# passes named arguments: a branch named like a folder of the current one would look like the
# old order here.
if ($BranchName -and $WorkDir -and (Test-Path -LiteralPath $BranchName -PathType Container) -and -not (Test-Path -LiteralPath $WorkDir -PathType Container)) {
	$tmp = $BranchName
	$BranchName = $WorkDir
	$WorkDir = $tmp
}

if ($WorkDir) {
	if (-not (Test-Path -LiteralPath $WorkDir -PathType Container)) {
		Write-Host "Error: WorkDir does not exist: $WorkDir" -ForegroundColor Red
		Wait-AnyKey
		exit 1
	}
	# Absolute: branches.ps1 gets it too, and would resolve a relative one from here again
	$WorkDir = (Resolve-Path -LiteralPath $WorkDir).ProviderPath
	Set-Location -LiteralPath $WorkDir
}

# --- Validate repo ---
git rev-parse --is-inside-work-tree 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) {
	Write-Host "Error: not a git repository." -ForegroundColor Red
	Wait-AnyKey
	exit 1
}
Assert-NotInBaseline

if (-not $BranchName) {
	Write-Host "Usage: create <branch-name>" -ForegroundColor Red
	Write-Host "Get-Help $PSCommandPath -Detailed shows all options." -ForegroundColor Yellow
	Wait-AnyKey
	exit 1
}

# The full ref name: refname:short gives heads/<name> when the name is ambiguous
$ErrorActionPreference = "Continue"
$localBranches = @(git for-each-ref --format='%(refname)' refs/heads 2>$null | ForEach-Object { $_ -replace '^refs/heads/' })
$ErrorActionPreference = "Stop"

# --- AEM/ prefix ---
# On Windows a new loose ref lands in the existing refs\heads\AEM folder whatever the case of the
# prefix. git then reads the branch back as AEM/..., and cannot find it under the name it got.
if ($BranchName -match '^aem/' -and $BranchName -cnotmatch '^AEM/') {
	$BranchName = "AEM/" + $BranchName.Substring(4)
	Write-Host "Prefix written as AEM/: $BranchName" -ForegroundColor DarkGray
} elseif ($BranchName -notmatch '^AEM/' -and -not $NoPrefix) {
	if ($UnattendedRun) {
		# The answer of Enter to the question below
		$BranchName = "AEM/$BranchName"
		Write-Host "Prefix AEM/ added: $BranchName" -ForegroundColor DarkGray
	} else {
		Write-Host ""
		Write-Host "Branch name does not start with 'AEM/'. Add prefix? [Y/n] " -ForegroundColor Cyan -NoNewline
		$key = [Console]::ReadKey($true)
		Write-Host $key.KeyChar
		if ($key.KeyChar -match '^[Yy]$' -or $key.Key -eq 'Enter') {
			$BranchName = "AEM/$BranchName"
		}
	}
}

# The other folders of the name the same way: each takes the case of an existing branch folder
$parts = $BranchName -split '/'
if ($parts.Count -gt 1) {
	$folders = @{}   # existing branch folder, in any case -> its case
	foreach ($branch in $localBranches) {
		$segments = $branch -split '/'
		for ($i = 1; $i -lt $segments.Count; $i++) {
			$folder = $segments[0..($i - 1)] -join '/'
			if (-not $folders.ContainsKey($folder)) { $folders[$folder] = $folder }
		}
	}
	$prefix = ""
	for ($i = 0; $i -lt $parts.Count - 1; $i++) {
		$candidate = if ($prefix) { "$prefix/$($parts[$i])" } else { $parts[$i] }
		$prefix    = if ($folders.ContainsKey($candidate)) { $folders[$candidate] } else { $candidate }
	}
	$fixed = "$prefix/$($parts[-1])"
	if ($fixed -cne $BranchName) {
		Write-Host "Folders written as in the existing branches: $fixed" -ForegroundColor DarkGray
		$BranchName = $fixed
	}
}

# git refuses a name that is not valid only when it creates the branch: after the questions, or in the new tab
$ErrorActionPreference = "Continue"
git check-ref-format --branch $BranchName *> $null
$validName = $LASTEXITCODE -eq 0
$ErrorActionPreference = "Stop"
if (-not $validName) { Exit-WithError "'$BranchName' is not a valid branch name." }

Write-Host ""
Write-Host "Branch: $BranchName" -ForegroundColor Cyan

# --- Check local branches and origin (case-insensitive, as refs on Windows are) ---
$existingName  = $localBranches | Where-Object { $_ -ieq $BranchName } | Select-Object -First 1
$existingWhere = "locally"

if (-not $existingName) {
	Write-Host "Checking remote..." -ForegroundColor DarkGray
	$originHeads = Get-OriginHeads
	$lsExit      = $LASTEXITCODE

	# Without the list, a branch of this name on origin goes unnoticed, and the push would move it
	if ($null -eq $originHeads) {
		if ($UnattendedRun) {
			$ErrorActionPreference = "Continue"
			git remote get-url origin *> $null
			$hasOrigin = $LASTEXITCODE -eq 0
			$ErrorActionPreference = "Stop"
			if ($hasOrigin) {
				Exit-WithError "could not list the branches of origin (exit $lsExit): a branch '$BranchName' there would go unnoticed." "Check the connection and the sign-in of git, then run create again."
			}
			if ($Push) { Exit-WithError "-Push needs the remote origin, and the repository has none." }
			Write-Host "The repository has no origin: create checked the name only locally." -ForegroundColor DarkGray
		} else {
			Write-Host "Could not list the branches of origin (exit $lsExit): a branch '$BranchName' there would go unnoticed." -ForegroundColor Yellow
			if (-not (Confirm-Action "Continue anyway?")) { exit 1 }
		}
	} else {
		# The list is here anyway: drop the refspecs and the origin refs of the branches that origin deleted
		Repair-FetchRefspecs -OriginHeads $originHeads
	}

	$existingName = $originHeads | Where-Object { $_ -ieq $BranchName } | Select-Object -First 1
	$existingWhere = "on remote"
}

if ($existingName) {
	Write-Host ""
	Write-Host "Branch '$existingName' already exists $existingWhere." -ForegroundColor Yellow
	if ($UnattendedRun) {
		# The checkout that has the branch, such as the worktree of an earlier run: the caller can continue there
		$existingPath = $null
		if ($existingWhere -eq "locally") {
			$ErrorActionPreference = "Continue"
			$existingPath = Get-ExistingWtPath $existingName
			$ErrorActionPreference = "Stop"
		}
		if ($existingPath) {
			$existingPath = $existingPath.Replace('/', [IO.Path]::DirectorySeparatorChar)
			Write-Host "It is checked out in: $existingPath" -ForegroundColor Yellow
		}
		Write-Result ([ordered]@{ status = 'exists'; branch = $existingName; where = $(if ($existingWhere -eq "locally") { 'local' } else { 'origin' }); path = $existingPath })
		exit 2
	}
	Write-Host ""
	Write-Host "Switch to it instead? [Y/n] " -ForegroundColor Cyan -NoNewline
	$key = [Console]::ReadKey($true)
	Write-Host $key.KeyChar
	if ($key.KeyChar -match '^[Yy]$' -or $key.Key -eq 'Enter') {
		$switchPs1 = Join-Path $PSScriptRoot "branches.ps1"
		& $switchPs1 -WorkDir (Get-Location).Path -Branch $existingName
		exit $LASTEXITCODE
	}
	exit 0
}

# --- Choose: worktree or local branch ---
if ($Mode) {
	$useWorktree = $Mode -eq 'Worktree'
} elseif ($UnattendedRun) {
	# The first item of the menu below. It does not change the checkout of the caller.
	$useWorktree = $true
} else {
	if (-not (Ensure-Fzf)) { Wait-AnyKey; exit 1 }

	$options = @("Create worktree", "Create local branch")
	$choice  = Invoke-Fzf -Entries $options -ExtraArgs @("--pointer=>", "--color=pointer:green,fg+:green:bold,bg+:-1")

	if (-not $choice) {
		Write-Host "Cancelled." -ForegroundColor Yellow
		Wait-AnyKey
		exit 0
	}

	$useWorktree = $choice.Trim() -eq $options[0]
}

$wt = Get-WtPath $BranchName

# The check above compares names as the console decodes them. The exit code of show-ref does not
# depend on that: with it, the cleanup after a failed worktree add can only drop a branch that
# this run created.
$ErrorActionPreference = "Continue"
git show-ref --verify --quiet "refs/heads/$BranchName"
$branchExists = $LASTEXITCODE -eq 0
$ErrorActionPreference = "Stop"
if ($branchExists) {
	Write-Host "Error: branch '$BranchName' already exists locally." -ForegroundColor Red
	Wait-AnyKey
	exit 1
}

if ($useWorktree) {
	# git worktree add -b creates the branch before it checks the folder, so a failure would leave
	# the branch behind. Short folder names can collide.
	if ((Test-Path -LiteralPath $wt.WtPath) -and @(Get-ChildItem -LiteralPath $wt.WtPath -Force).Count -gt 0) {
		Write-Host "Error: the worktree folder already exists and is not empty: $($wt.WtPath)" -ForegroundColor Red
		Write-Host "Remove the folder, or pick another branch name." -ForegroundColor Yellow
		Wait-AnyKey
		exit 1
	}
	if (-not (Test-Path -LiteralPath $wt.WtRoot)) {
		New-Item -ItemType Directory -Path $wt.WtRoot | Out-Null
	}

	# A repository with a baseline (Paths.json, baselines) makes the worktree from the baseline. On
	# main/master the new branch starts at the baseline commit, whose build bin has; on another branch,
	# at its commit, as git worktree add -b does. A worktree of an entry without a baseline gets the valid
	# bin folders and the untracked content of the main copy (Initialize-SourceWorktree).
	$entry      = Get-BaselineConfig
	$baseline   = if ($entry -and $entry.baseline) { $entry } else { $null }
	$sourceLine = if ($entry -and -not $entry.baseline) { "Initialize-SourceWorktree -Entry (Get-BaselineConfig -Path $(ConvertTo-PsQuoted $wt.WtPath)) -Path $(ConvertTo-PsQuoted $wt.WtPath)" } else { '' }
	$startPoint = ''
	if ($baseline) {
		$ErrorActionPreference = "Continue"
		$currentBranch = git symbolic-ref --short -q HEAD 2>$null
		if ($currentBranch -notin @('main', 'master')) { $startPoint = git rev-parse --verify -q HEAD 2>$null }
		$ErrorActionPreference = "Stop"
	}

	# An unattended run opens no tab: the caller waits for the worktree, and cannot answer in the tab
	$terminal = if ($UnattendedRun) { $null } else { Get-TerminalProgram }
	if ($terminal) {
		$tabScript = Get-TabScriptPath $BranchName
		$wtPathStr = $wt.WtPath
		$repoRoot  = $wt.RepoRoot
		# ConvertTo-PsQuoted keeps quotes, $ and ` in the branch name and paths literal. The tab
		# loads common.ps1 for the same steps as below, the fetch refspec included.
		$branchArg = ConvertTo-PsQuoted $BranchName
		# With -Push, the tab pushes without the question
		$pushCondition = if ($Push) { '$true' } else { "Confirm-Action $(ConvertTo-PsQuoted "Push '$BranchName' to origin?")" }
		$addLines  = if ($baseline) { @"
try { New-BaselineWorktree -Baseline (Get-BaselineConfig) -Path $(ConvertTo-PsQuoted $wtPathStr) -BranchName $branchArg -Mode New -StartPoint $(ConvertTo-PsQuoted $startPoint) }
catch { Write-Host 'Failed to create the worktree.' -ForegroundColor Red; Read-Host 'Press Enter to exit'; exit 1 }
"@ } else { @"
git worktree add -b $branchArg $(ConvertTo-PsQuoted $wtPathStr)
if (`$LASTEXITCODE -ne 0) {
	# The branch did not exist just before: drop it if git created it before failing
	git show-ref --verify --quiet $(ConvertTo-PsQuoted "refs/heads/$BranchName")
	if (`$LASTEXITCODE -eq 0) { git branch -D $branchArg | Out-Null }
	Write-Host 'git worktree add failed.' -ForegroundColor Red; Read-Host 'Press Enter to exit'; exit 1
}
$(Get-CopyGitHubLine $wt.MainRoot $wt.WtPath)
$sourceLine
"@ }
		@"
. $(ConvertTo-PsQuoted (Join-Path $PSScriptRoot "Common\common.ps1"))
Set-Location -LiteralPath $(ConvertTo-PsQuoted $repoRoot)
git show-ref --verify --quiet $(ConvertTo-PsQuoted "refs/heads/$BranchName")
if (`$LASTEXITCODE -eq 0) { Write-Host $(ConvertTo-PsQuoted "Branch '$BranchName' already exists locally.") -ForegroundColor Red; Read-Host 'Press Enter to exit'; exit 1 }
$addLines
Set-Location -LiteralPath $(ConvertTo-PsQuoted $wtPathStr)
if ($pushCondition) {
	git push -u origin $branchArg
	if (`$LASTEXITCODE -eq 0) { Ensure-FetchRefspec $branchArg } else { Write-Host 'Push failed.' -ForegroundColor Red }
}
"@ | Set-Content -LiteralPath $tabScript -Encoding UTF8
		Open-TerminalTab -Terminal $terminal -Title $BranchName -Directory $repoRoot -Command 'pwsh', '-NoLogo', '-NoExit', '-File', $tabScript
		if ($LASTEXITCODE) {
			Write-Host "Error: The terminal could not open the tab that makes the worktree: $BranchName" -ForegroundColor Red
			exit 1
		}
		Write-Host "Opened tab for new worktree: $BranchName" -ForegroundColor Cyan
		exit 0
	}

	Write-Host ""
	if ($baseline) {
		try {
			New-BaselineWorktree -Baseline $baseline -Path $wt.WtPath -BranchName $BranchName -Mode New -StartPoint $startPoint
		} catch {
			Write-Host "Failed to create worktree." -ForegroundColor Red
			Wait-AnyKey
			exit 1
		}
	} else {
		Write-Host "== Creating worktree at '$($wt.WtPath)' ==" -ForegroundColor Cyan
		git worktree add -b $BranchName $wt.WtPath
		if ($LASTEXITCODE -ne 0) {
			# The branch did not exist before (show-ref above): drop it if git created it before failing
			$ErrorActionPreference = "Continue"
			git show-ref --verify --quiet "refs/heads/$BranchName"
			if ($LASTEXITCODE -eq 0) { git branch -D $BranchName | Out-Null }
			$ErrorActionPreference = "Stop"
			Write-Host "Failed to create worktree." -ForegroundColor Red
			Wait-AnyKey
			exit 1
		}

		Copy-GitHubFolder $wt.MainRoot $wt.WtPath
		if ($entry) { Initialize-SourceWorktree -Entry $entry -Path $wt.WtPath }
	}

	Write-Host "Worktree created: $($wt.WtPath)" -ForegroundColor Green
	Write-Host "  Run: cd `"$($wt.WtPath)`"" -ForegroundColor Cyan
	$branchPath = $wt.WtPath
} else {
	Write-Host ""
	Write-Host "== Creating local branch '$BranchName' ==" -ForegroundColor Cyan
	git checkout -b $BranchName
	if ($LASTEXITCODE -ne 0) {
		Write-Host "Failed to create branch." -ForegroundColor Red
		Wait-AnyKey
		exit 1
	}
	Write-Host "Branch created and checked out." -ForegroundColor Green
	$branchPath = $wt.RepoRoot
}

# --- Push to remote: with -Push, or after the question. An unattended run pushes only with -Push. ---
Write-Host ""
$pushed     = $false
$pushFailed = $false
if ($Push -or (-not $UnattendedRun -and (Confirm-Action "Push '$BranchName' to origin?"))) {
	$ErrorActionPreference = "Continue"
	git push -u origin $BranchName
	$pushExit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"

	if ($pushExit -ne 0) {
		Write-Host "Push failed." -ForegroundColor Red
		$pushFailed = $true
	} else {
		Write-Host "Pushed to origin/$BranchName." -ForegroundColor Green
		Ensure-FetchRefspec $BranchName
		$pushed = $true
	}
}

Wait-AnyKey
if ($UnattendedRun) {
	$ErrorActionPreference = "Continue"
	$commit = "$(git -C $branchPath rev-parse --verify -q HEAD 2>$null)".Trim()
	$ErrorActionPreference = "Stop"
	Write-Result ([ordered]@{ status = 'created'; branch = $BranchName; mode = $(if ($useWorktree) { 'Worktree' } else { 'Branch' }); path = $branchPath; commit = $commit; pushed = $pushed })
	if ($pushFailed) { exit 3 }
}
exit 0
