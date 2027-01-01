param(
	[string]$Repo,
	[string]$Directory,
	[string]$CdFile,
	[switch]$NonInteractive,
	# For repo, which opens the clone in a tab of its own.
	[switch]$KeepTabName,
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = "Stop"
if ($Help) {
	@'
clone <name|owner/name|url> [directory] [-NonInteractive]
Clone the default branch. -NonInteractive keeps its name and never initializes an empty remote.
'@
	exit 0
}
if (-not $Repo -or $Repo.StartsWith('-')) { throw 'Give a repository name or URL. See clone -Help.' }
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot "Common\common.ps1")
$UnattendedRun = $NonInteractive -or [Console]::IsInputRedirected

# Build owner list from Paths.json: defaultOwner first, then all ownerAliases
$_cfg    = Get-PathsConfig
$owners  = @($_cfg.defaultOwner) + @($_cfg.ownerAliases | ForEach-Object { $_.githubOwner })

# Determine if $Repo is a full URL or just a name
if ($Repo -match '^[\w.-]+/[\w.-]+$' -and -not (Test-Path -LiteralPath $Repo -PathType Container)) {
	$Repo = "https://github.com/$Repo"
}
if ($Repo -match '^(https?://|ssh://|git://|file://|git@)' -or (Test-Path -LiteralPath $Repo -PathType Container)) {
	$Url = $Repo
	# Embed the GitHub login of the .gituser of the target folder as the URL username, so that the credential manager
	# selects the account: the login that Apply-GitUser puts into origin after the clone. Not the owner: an organization
	# is no account, and git then asks for the password of a user that does not exist.
	if ($Url -match "^https://github\.com/") {
		$here = (Get-Location).Path
		$login = Get-GitUserLogin $(if ($Directory) { Split-Path ([IO.Path]::GetFullPath($Directory, $here)) } else { $here })
		if ($login) { $Url = $Url -replace "^https://github\.com/", "https://$login@github.com/" }
	}
} else {
	# Search for repo by name across known owners
	$Url = $null
	foreach ($owner in $owners) {
		$testUrl = "https://github.com/$owner/$Repo.git"
		$ErrorActionPreference = "Continue"
		$null = git ls-remote --exit-code $testUrl HEAD 2>$null
		$ErrorActionPreference = "Stop"
		if ($LASTEXITCODE -eq 0) {
			Write-Host "Found: $owner/$Repo" -ForegroundColor Cyan
			$Url = $testUrl
			break
		}
	}
	if (-not $Url) {
		Write-Host "Error: repository '$Repo' not found in: $($owners -join ', ')" -ForegroundColor Red
		exit 1
	}
}

# Detect default branch on remote (master or main)
Write-Host "Detecting default branch..." -ForegroundColor DarkGray
$ErrorActionPreference = "Continue"
$headRef = git ls-remote --symref $Url HEAD 2>$null | Select-String "^ref:" | Select-Object -First 1
$ErrorActionPreference = "Stop"

$defaultBranch = $null
if ($headRef -and $headRef -match "refs/heads/(\S+)") {
	$defaultBranch = $Matches[1]
}

$isEmptyRepo = $false

if (-not $defaultBranch) {
	# Fallback: check if master or main exists
	$ErrorActionPreference = "Continue"
	$refs = git ls-remote --heads $Url 2>$null
	$refsExit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"
	if ($refsExit -ne 0) {
		Write-Host "Error: repository '$Url' not found or not accessible." -ForegroundColor Red
		Write-Host "If this is a private repo, check that your git credentials have access." -ForegroundColor Yellow
		exit 1
	}
	if ($refs -match "refs/heads/master\b") {
		$defaultBranch = "master"
	} elseif ($refs -match "refs/heads/main\b") {
		$defaultBranch = "main"
	} else {
		if ($refs) { throw 'The remote has no default branch. Set its HEAD before cloning.' }
		if ($UnattendedRun) { throw 'The remote is empty. Run clone interactively to initialize it.' }
		$defaultBranch = Select-InitialBranch
		if (-not $defaultBranch) { exit 0 }
		$isEmptyRepo = $true
	}
}

Write-Host "Default branch: $defaultBranch" -ForegroundColor Cyan

# Determine target directory — strip trailing slashes and .git suffix before taking the leaf name
if (-not $Directory) {
	$Directory = ($Url -replace "\.git/?$", "" -replace "/+$", "" -split "[/:]")[-1]
}

if ($isEmptyRepo) {
	# Clone the empty repo (no --branch flag), then initialise the branch and push
	git clone --single-branch -- $Url $Directory
	if ($LASTEXITCODE -ne 0) {
		Write-Host "Error: clone failed." -ForegroundColor Red
		exit 1
	}

	$fullPath = (Resolve-Path -LiteralPath $Directory).Path
	Push-Location -LiteralPath $fullPath
	$ok = Initialize-EmptyRepoBranch $defaultBranch
	Pop-Location

	if (-not $ok) { exit 1 }
} else {
	# Ask user to confirm or rename the main branch
	$chosenBranch = if ($UnattendedRun) { $defaultBranch } else { Select-MainBranchName -DetectedBranch $defaultBranch }
	if (-not $chosenBranch) { exit 0 }

	# Clone with single-branch to fetch only the default branch
	git clone --single-branch --branch $defaultBranch -- $Url $Directory
	if ($LASTEXITCODE -ne 0) {
		Write-Host "Error: clone failed." -ForegroundColor Red
		exit 1
	}

	if ($chosenBranch -ne $defaultBranch) {
		$fullPath = (Resolve-Path -LiteralPath $Directory).Path
		Push-Location -LiteralPath $fullPath
		$ok = Rename-DefaultBranch -OldBranch $defaultBranch -NewBranch $chosenBranch -RepoUrl $Url
		Pop-Location
		if (-not $ok) { exit 1 }
		$defaultBranch = $chosenBranch
	}

	Write-Host "Done. Cloned with only '$defaultBranch'." -ForegroundColor Green
}

$fullPath = (Resolve-Path -LiteralPath $Directory).Path

# Signal the caller's wrapper (clone.cmd or the PS clone function) to cd into the
# cloned directory in the caller's own session. Written before Apply-GitUser so
# the cd always happens even if .gituser handling later fails.
if ($CdFile) {
	$encoding = if ($IsLinux) { [Text.UTF8Encoding]::new($false) } else { [Text.Encoding]::ASCII }
	[IO.File]::WriteAllText($CdFile, $fullPath, $encoding)
}

# Claude Code asks whether you trust each new clone, also below a trusted folder. A clone in githubBase gets the answer
# now. A clone in another folder still asks.
if (Test-PathUnder $fullPath $_cfg.githubBase) { Grant-ClaudeFolderTrust $fullPath 'clone' }

# Apply .gituser settings if found in parent hierarchy. Initialize-EmptyRepoBranch already
# applied them, before its first commit.
if (-not $isEmptyRepo) { Apply-GitUser $fullPath }

# Rename the current tab of Windows Terminal or Rex to the repo name. In Rex, the name stays until the next one. So a
# tab that has a name already, such as of Impl, keeps it, and so does the tab of repo and the tab of an agent, which
# reads the output of clone.
$repoName = ($Url -replace "\.git/?$", "" -replace "/+$", "" -split "[/:]")[-1]
if ($env:WT_SESSION) {
	[Console]::Write("`e]0;$repoName`a")
} elseif (-not $KeepTabName -and -not [Console]::IsOutputRedirected -and ($rex = Get-RexProgram -OwnTab)) {
	Initialize-RexTabName $rex (Get-RexTabName $repoName)
}

exit 0
