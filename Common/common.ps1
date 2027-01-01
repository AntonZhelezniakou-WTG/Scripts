# Shared functions for git workflow scripts.
# Usage: . (Join-Path $PSScriptRoot "Common\common.ps1")

. (Join-Path $PSScriptRoot "Platform.ps1")
. (Join-Path $PSScriptRoot "Git.ps1")
. (Join-Path $PSScriptRoot "Stash.ps1")
. (Join-Path $PSScriptRoot "FzfTree.ps1")
. (Join-Path $PSScriptRoot "copy-wt-extras.ps1")
. (Join-Path $PSScriptRoot "Baseline.ps1")
. (Join-Path $PSScriptRoot "Targets.ps1")
. (Join-Path $PSScriptRoot "Inventory.ps1")
. (Join-Path $PSScriptRoot "BuildPlan.ps1")
. (Join-Path $PSScriptRoot "SqlConnections.ps1")
. (Join-Path $PSScriptRoot "Pave.ps1")
. (Join-Path $PSScriptRoot "Crikey.ps1")
. (Join-Path $PSScriptRoot "GitHub.ps1")
. (Join-Path $PSScriptRoot "EdiProdSettings.ps1")
. (Join-Path $PSScriptRoot "JobCommands.ps1")
. (Join-Path $PSScriptRoot "Works.ps1")
. (Join-Path $PSScriptRoot "AgentState.ps1")
. (Join-Path $PSScriptRoot "AgentWork.ps1")
. (Join-Path $PSScriptRoot "Investigations.ps1")
. (Join-Path $PSScriptRoot "Patchback.ps1")
. (Join-Path $PSScriptRoot "TerminalTab.ps1")
. (Join-Path $PSScriptRoot "AgentQuota.ps1")
. (Join-Path $PSScriptRoot "Gemini.ps1")
. (Join-Path $PSScriptRoot "Clones.ps1")

# Turns off the win32 input mode of the console, which an earlier program in the tab can leave on. fzf does not know the
# key records of this mode: its menus then react to the mouse, but not to the keyboard. The console itself keeps the mode
# on between it and the terminal, so the tab loses no keys.
function Reset-KeyboardMode {
	if (-not [Console]::IsOutputRedirected) { [Console]::Write("$([char]27)[?9001l") }
}
Reset-KeyboardMode

# Writes an error line to stderr, in red in a console. Do not use $Host.UI.WriteErrorLine in a command whose output a
# script reads: in a console, it writes to stdout when stdout is redirected, so the error gets into the output.
function Write-ErrorLine {
	param([string]$Message)
	$text = if ([Console]::IsErrorRedirected -or $env:NO_COLOR) { $Message } else { "$([char]27)[91m$Message$([char]27)[0m" }
	[Console]::Error.WriteLine($text)
}

# A .ps1 shadows its .cmd shim on PATH (ExternalScript outranks Application), so
# `cmd <arg>` run by bare name executes the .ps1 directly and binds <arg> to
# $WorkDir (the first param) instead of the intended one. When $WorkDir is not an
# existing directory and the intended arg is empty, it's really that arg: hand it
# back and clear WorkDir. Returns @(WorkDir, Arg).
function Resolve-WorkDirArg {
	param([string]$WorkDir, [string]$Arg)
	if ($WorkDir -and -not $Arg -and -not (Test-Path -LiteralPath $WorkDir -PathType Container)) {
		return @($null, $WorkDir)
	}
	return @($WorkDir, $Arg)
}

# Whether no person can answer: a command sets it for a non-interactive run, such as create -NonInteractive. Then
# Wait-AnyKey does not wait, and Confirm-Action asks nothing.
$UnattendedRun = $false

# Pause until any key is pressed. An unattended run does not pause.
function Wait-AnyKey {
	if ($UnattendedRun) { return }
	Write-Host "Press any key to continue..." -ForegroundColor Yellow
	$null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
}

# Prompt user with [Y/n]. Returns $true if confirmed. In an unattended run, it shows the question with the answer
# of -Unattended, and returns that answer. No answer is safe for every question, such as one that asks again in a
# loop: a question without -Unattended stops an unattended run.
function Confirm-Action {
	param([string]$Message, [ConsoleColor]$Color = "Cyan", [ValidateSet('Yes', 'No')][string]$Unattended)
	if ($UnattendedRun) {
		if (-not $Unattended) { throw "A non-interactive run cannot answer the question: $Message" }
		Write-Host "$Message $($Unattended): the run is non-interactive." -ForegroundColor $Color
		return $Unattended -eq 'Yes'
	}
	Write-Host "$Message [Y/n] " -ForegroundColor $Color -NoNewline
	$key = [Console]::ReadKey($true)
	Write-Host $key.KeyChar
	return ($key.KeyChar -match '^[Yy]$' -or $key.Key -eq 'Enter')
}

# The answer to a question with more than two answers: one of the keys, such as S, D, C, or Escape. It reads the key,
# not the character, so that the keys work in the Russian layout too. No answer is safe for such a question: the call
# stops an unattended run.
function Read-KeyChoice {
	param([string]$Prompt, [string[]]$Keys)
	if ($UnattendedRun) { throw "A non-interactive run cannot answer the question: $Prompt" }
	Write-Host "$Prompt " -ForegroundColor Yellow -NoNewline
	while ($true) {
		$key = [Console]::ReadKey($true).Key.ToString()
		if ($key -in $Keys) {
			Write-Host $key
			return $key
		}
	}
}

# After a successful push, check if a PR already exists for the current branch.
# If not, offer to create one (y/N, default N).
function Invoke-PrCreate {
	$ErrorActionPreference = "Continue"
	$branch = git rev-parse --abbrev-ref HEAD 2>$null
	$ErrorActionPreference = "Stop"
	if (-not $branch -or $branch -eq 'HEAD') { return }
	if ($branch -in @('main', 'master')) { return }

	$ErrorActionPreference = "Continue"
	$prJson = gh pr view --json number,url 2>$null
	$prExit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"

	if ($prExit -eq 0 -and $prJson) {
		$pr = $prJson | ConvertFrom-Json
		Write-Host "PR already exists: $($pr.url)" -ForegroundColor DarkGray
		return
	}

	Write-Host ""
	Write-Host "Create PR? [y/N] " -ForegroundColor Cyan -NoNewline
	$key = [Console]::ReadKey($true)
	Write-Host $key.KeyChar
	if ($key.KeyChar -notmatch '^[Yy]$') { return }

	Write-Host ""
	$ErrorActionPreference = "Continue"
	gh pr create --fill
	$ErrorActionPreference = "Stop"
}

# Get repo root from $PWD, preserving symlinks (unlike git rev-parse --show-toplevel).
function Get-RepoRoot {
	$gitCwd     = (git rev-parse --show-prefix 2>$null)
	if ($null -eq $gitCwd) { return $null }
	$gitCwd     = $gitCwd.TrimEnd('/')
	$currentDir = (Get-Location).Path
	if ($gitCwd) {
		$depth = ($gitCwd -split '/').Count
		$root  = $currentDir
		for ($i = 0; $i -lt $depth; $i++) { $root = Split-Path $root -Parent }
		return $root
	}
	return $currentDir
}

# Search parent directories (starting from $RepoPath inclusive) for a .gituser file
# and apply its settings to the repo's local .git/config, overwriting existing keys.
#
# Supports an optional [github] section:
#   [github]
#       user = MyGitHubLogin
# When present:
#   - sets credential."https://github.com".username so GCM picks the account without prompting
#   - embeds the login into remote.origin.url as a secondary hint
function Apply-GitUser {
	param([string]$RepoPath)

	$dir = $RepoPath
	while ($dir) {
		$candidate = Join-Path $dir ".gituser"
		if (Test-Path $candidate) {
			$settings = git config --file $candidate --list 2>$null
			if ($settings) {
				foreach ($line in $settings) {
					if ($line -match '^(.+?)=(.*)$') {
						git -C $RepoPath config --local $Matches[1] $Matches[2]
					}
				}
				Write-Host "Applied .gituser: $candidate" -ForegroundColor DarkGray
			}

			$githubUser = (git -C $RepoPath config --local github.user 2>$null)?.Trim()
			if ($githubUser) {
				# Tell GCM which account to use — this is what actually prevents the picker
				git -C $RepoPath config --local 'credential.https://github.com.username' $githubUser

				# Route github.com credential lookups through gh's keyring-backed token store.
				# Keep exactly one local helper value (no empty reset entry).
				$ghCmd = Get-Command gh -ErrorAction SilentlyContinue
				if ($ghCmd) {
					$ErrorActionPreference = "Continue"
					git -C $RepoPath config --local --unset-all 'credential.https://github.com.helper' 2>$null
					$ErrorActionPreference = "Stop"
					$ghHelper = '!gh auth git-credential'
					git -C $RepoPath config --local --replace-all 'credential.https://github.com.helper' $ghHelper
					Write-Host "  Credential helper: gh (user $githubUser)" -ForegroundColor DarkGray
				} else {
					Write-Host "  gh CLI not found — leaving GCM as credential helper" -ForegroundColor DarkYellow
				}

				# Also embed in remote URL as a secondary hint
				$currentUrl = (git -C $RepoPath remote get-url origin 2>$null)?.Trim()
				if ($currentUrl -match '^https://(?:[^@]+@)?github\.com/') {
					$newUrl = "https://$githubUser@github.com/" + ($currentUrl -replace '^https://(?:[^@]+@)?github\.com/', '')
					git -C $RepoPath remote set-url origin $newUrl
				}
				Write-Host "  GCM account: $githubUser" -ForegroundColor DarkGray
			}
			return
		}
		$parent = Split-Path $dir -Parent
		if ($parent -eq $dir) { break }
		$dir = $parent
	}
}

# The GitHub login ([github] user) of the first .gituser file in a folder or in its parent folders: the file that
# Apply-GitUser applies to a clone in the folder. $null without the file or the login.
function Get-GitUserLogin {
	param([string]$Path)
	$dir = $Path
	while ($dir) {
		$candidate = Join-Path $dir '.gituser'
		if (Test-Path -LiteralPath $candidate) {
			$login = (git config --file $candidate github.user 2>$null)?.Trim()
			return $(if ($login) { $login } else { $null })
		}
		$parent = Split-Path $dir -Parent
		if (-not $parent -or $parent -eq $dir) { break }
		$dir = $parent
	}
	$null
}

# Load the config of the paths. Returns defaults if file is missing.
function Get-PathsConfig {
	$configPath = Get-PathsConfigFile
	if (Test-Path $configPath) {
		return Get-Content $configPath -Raw | ConvertFrom-Json
	}
	return [PSCustomObject]@{
		githubBase      = $(if ($IsLinux) { '/mnt/work' } else { "C:\git\GitHub" })
		worktreeBase    = $(if ($IsLinux) { '/mnt/work/wt' } else { "D:\wt" })
		defaultOwner    = "WiseTechGlobal"
		ownerAliases    = @()
		worktreeAliases = @()
	}
}

# The folder of the local clone of a GitHub repository, or $null: <repository> in the localPath of an ownerAliases item
# of the owner, or else in githubBase\<owner>, with a .git of its own. The path has the letter case of the folders on the
# disk, also when the names of a link have another case: agents keep their state by the path of a folder.
function Get-RepositoryFolder {
	param([string]$Owner, [string]$Repository)
	# Only the characters of GitHub names: a name goes into a filter of the file system.
	if ($Owner -notmatch '^[A-Za-z0-9._-]+\z' -or $Repository -notmatch '^[A-Za-z0-9._-]+\z') { return $null }
	$config = Get-PathsConfig
	$ownerFolder = Get-ChildItem -LiteralPath $config.githubBase -Directory -Filter $Owner -ErrorAction SilentlyContinue | Select-Object -First 1
	$bases = @(@($config.ownerAliases) | Where-Object { $_.localPath -and $_.githubOwner -eq $Owner } | ForEach-Object { $_.localPath }) +
		@($ownerFolder | ForEach-Object { $_.FullName })
	foreach ($base in $bases) {
		$folder = Get-ChildItem -LiteralPath $base -Directory -Filter $Repository -ErrorAction SilentlyContinue | Select-Object -First 1
		if ($folder -and (Test-Path -LiteralPath (Join-Path $folder.FullName '.git'))) { return $folder.FullName }
	}
	$null
}

# ---- Native programs ----
# GetPR and GetContext start git, gh, and pwsh with these functions. The output of a program stays bytes, as the
# program writes them: PowerShell would split it into lines and lose the carriage returns of a diff.

# The path of a program on PATH that is an .exe file, or $null: Process.Start cannot start a .cmd file. In Linux, a program
# has no extension.
function Find-Program {
	param([string]$Name)
	Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Where-Object { $IsLinux -or $_.Source -like '*.exe' } | Select-Object -First 1 -ExpandProperty Source
}

# Starts a program without a window. With Interactive, the caller writes the input and reads the output.
function Start-Native {
	param([string]$Program, [string[]]$Arguments, [switch]$Interactive)
	$encoding = [Text.UTF8Encoding]::new($false)
	$info = [System.Diagnostics.ProcessStartInfo]::new($Program)
	foreach ($argument in $Arguments) { $info.ArgumentList.Add($argument) }
	$info.UseShellExecute = $false
	$info.CreateNoWindow = $true
	$info.RedirectStandardInput = $true
	$info.RedirectStandardOutput = $true
	$info.RedirectStandardError = $true
	$info.StandardInputEncoding = $encoding
	$info.StandardErrorEncoding = $encoding
	# No program may ask for a password or a choice: nobody can answer.
	$info.Environment['GIT_TERMINAL_PROMPT'] = '0'
	$info.Environment['GH_PROMPT_DISABLED'] = '1'
	# Git Credential Manager would open a sign-in window.
	$info.Environment['GCM_INTERACTIVE'] = 'never'
	$process = [System.Diagnostics.Process]::Start($info)
	$run = [pscustomobject]@{ Process = $process; Output = $null; Copy = $null; Error = $process.StandardError.ReadToEndAsync() }
	if (-not $Interactive) {
		$process.StandardInput.Close()
		$run.Output = [IO.MemoryStream]::new()
		$run.Copy = $process.StandardOutput.BaseStream.CopyToAsync($run.Output)
	}
	$run
}

# Short waits keep Ctrl+C responsive.
function Wait-Task {
	param([System.Threading.Tasks.Task]$Task)
	while (-not $Task.Wait(200)) { }
}

# Waits for a started program. Returns its exit code, its output bytes, and its error text. With TimeoutSeconds, a
# program that runs longer stops with its child processes, and the exit code is -1.
function Complete-Native {
	param([object]$Run, [int]$TimeoutSeconds)
	$code = $null
	if ($TimeoutSeconds) {
		$deadline = [datetime]::UtcNow.AddSeconds($TimeoutSeconds)
		while (-not $Run.Process.WaitForExit(200)) {
			if ([datetime]::UtcNow -lt $deadline) { continue }
			try { $Run.Process.Kill($true) } catch { }
			$code = -1
			break
		}
	}
	if ($Run.Copy) { Wait-Task $Run.Copy }
	Wait-Task $Run.Error
	$Run.Process.WaitForExit()
	# A pipeline or $() would unroll the bytes, and make an empty output $null.
	$bytes = [byte[]]::new(0)
	if ($Run.Output) { $bytes = $Run.Output.ToArray() }
	$errorText = $Run.Error.Result.Trim()
	if ($code -eq -1) { $errorText = "$errorText`nThe program did not end in $TimeoutSeconds seconds.".Trim() }
	$result = [pscustomobject]@{ Code = $code ?? $Run.Process.ExitCode; Bytes = $bytes; Error = $errorText }
	$Run.Process.Dispose()
	$result
}

function Invoke-Native {
	param([string]$Program, [string[]]$Arguments, [int]$TimeoutSeconds)
	Complete-Native (Start-Native $Program $Arguments) -TimeoutSeconds $TimeoutSeconds
}

# Runs a program for each job, Throttle runs at a time. A job has Key and Arguments. Returns a hashtable: the key of each
# job -> the result of Complete-Native. A run longer than TimeoutSeconds stops with its child processes, and gets the exit
# code -1. Progress gets the number of the ended runs after each end. Ctrl+C stops no run: a git that stops in the middle
# can leave a lock file, which stops the next git command.
function Invoke-NativeBatch {
	param([string]$Program, [object[]]$Jobs, [int]$Throttle = 8, [int]$TimeoutSeconds, [scriptblock]$Progress)
	$results = @{}
	$queue = [System.Collections.Generic.Queue[object]]::new()
	foreach ($job in $Jobs) { $queue.Enqueue($job) }
	$running = [System.Collections.Generic.List[object]]::new()
	while ($queue.Count -or $running.Count) {
		while ($queue.Count -and $running.Count -lt $Throttle) {
			$job = $queue.Dequeue()
			$deadline = if ($TimeoutSeconds) { [datetime]::UtcNow.AddSeconds($TimeoutSeconds) }
			$running.Add([pscustomobject]@{ Job = $job; Run = (Start-Native $Program $job.Arguments); Deadline = $deadline })
		}
		$ended = @($running | Where-Object { $_.Run.Process.HasExited -or ($_.Deadline -and [datetime]::UtcNow -ge $_.Deadline) })
		if (-not $ended.Count) {
			Start-Sleep -Milliseconds 50
			continue
		}
		foreach ($item in $ended) {
			$late = -not $item.Run.Process.HasExited
			if ($late) { try { $item.Run.Process.Kill($true) } catch { } }
			$result = Complete-Native $item.Run
			if ($late) { $result = [pscustomobject]@{ Code = -1; Bytes = $result.Bytes; Error = "$($result.Error)`nThe program did not end in $TimeoutSeconds seconds.".Trim() } }
			$results[$item.Job.Key] = $result
			$null = $running.Remove($item)
			if ($Progress) { & $Progress $results.Count }
		}
	}
	$results
}

# The first line of an error text, for a message.
function Get-FirstLine {
	param([string]$Text)
	@($Text -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 1)[0]
}

# The PSModulePath for a program that starts Windows PowerShell, such as qgl or QuickGetLatest for a powershell step of
# a Build.xml. pwsh adds its module folders to PSModulePath, and a child process gets them. Windows PowerShell then
# loads the PowerShell 7 copy of a module, which can fail on .NET Framework: Microsoft.PowerShell.Archive 1.2.7 of
# PowerShell 7.6 stops Expand-Archive with 'Cannot find an overload for "ExtractToDirectory"'. pwsh removes these
# folders only for a powershell.exe that it starts itself. A pwsh child process adds them again.
# When one PowerShell 7 starts another, such as the Store copy and the copy in Program Files, PSModulePath holds the
# Modules folder of each copy. Thus remove each Modules folder that is next to pwsh.dll, not only the one of $PSHOME.
function Get-WindowsPowerShellModulePath {
	$own = @(
		(Join-Path $PSHOME 'Modules')
		foreach ($specialFolder in 'MyDocuments', 'ProgramFiles', 'ProgramFilesX86') {
			$root = [Environment]::GetFolderPath($specialFolder)
			if ($root) { Join-Path $root 'PowerShell\Modules' }
		}
	) | ForEach-Object { $_.TrimEnd('\', '/') }
	@($env:PSModulePath -split ';' | Where-Object {
		$folder = $_.Trim().TrimEnd('\', '/')
		$isPowerShellHomeModules = [IO.Path]::IsPathFullyQualified($folder) -and [IO.Path]::GetFileName($folder) -eq 'Modules' -and
			[IO.File]::Exists([IO.Path]::Combine([IO.Path]::GetDirectoryName($folder), 'pwsh.dll'))
		$folder -and ($own -notcontains $folder) -and -not $isPowerShellHomeModules
	}) -join ';'
}

# ---- Copies of pull requests ----

# The lock that GetPR holds while it writes the copy of a pull request into the folder. Its name comes from the path, so
# that a reader of the copy, such as AspectReview or GetContext, can wait for it.
function Get-PullRequestCopyLock {
	param([string]$Folder)
	$path = [IO.Path]::GetFullPath($Folder).TrimEnd('\', '/').ToLowerInvariant().Replace('\', '/')
	[System.Threading.Mutex]::new($false, (Get-SharedLockName "GetPR.$path"))
}

# Waits for the lock of a copy: short waits keep Ctrl+C responsive. Returns $true when the lock is held, or $false after
# TimeoutSeconds. A run that ended without a release leaves the lock to the next one.
function Wait-PullRequestCopyLock {
	param([System.Threading.Mutex]$Lock, [int]$TimeoutSeconds = 0)
	$deadline = if ($TimeoutSeconds) { [datetime]::UtcNow.AddSeconds($TimeoutSeconds) }
	while ($true) {
		try { if ($Lock.WaitOne(200)) { return $true } } catch [System.Threading.AbandonedMutexException] { return $true }
		if ($deadline -and [datetime]::UtcNow -ge $deadline) { return $false }
	}
}

# The pr.json of the copy of a pull request, when no GetPR writes the copy: $null when the copy has no pr.json, or when
# GetPR writes it longer than TimeoutSeconds.
function Read-PullRequestCopy {
	param([string]$Folder, [int]$TimeoutSeconds = 600)
	$lock = Get-PullRequestCopyLock $Folder
	try {
		if (-not (Wait-PullRequestCopyLock $lock $TimeoutSeconds)) { return $null }
		try {
			try { [IO.File]::ReadAllText((Join-Path $Folder 'pr.json')) | ConvertFrom-Json -DateKind String } catch { $null }
		} finally {
			$lock.ReleaseMutex()
		}
	} finally {
		$lock.Dispose()
	}
}

# Use a writable per-user cache on Linux. Seed it from the existing lists once.
function Get-RepoDataPath {
	param([string]$Name)
	$initial = Join-Path $PSScriptRoot "..\Configuration\$Name"
	if (-not $IsLinux) { return $initial }
	$folder = Join-Path (Get-WorkDataFolder) 'repo'
	$path = Join-Path $folder $Name
	if (-not (Test-Path -LiteralPath $path) -and (Test-Path -LiteralPath $initial)) {
		$null = [IO.Directory]::CreateDirectory($folder)
		Copy-Item -LiteralPath $initial -Destination $path
	}
	$path
}

# Get remote repo names for a GitHub owner from RepoCache.json.
# Fetches via gh CLI when ForceRefresh is set or entry is absent.
# Cache has no automatic expiry — refresh explicitly with -ForceRefresh.
function Get-CachedRemoteRepos {
	param([string]$Owner, [switch]$ForceRefresh)

	$cachePath = Get-RepoDataPath 'RepoCache.json'
	$cache = @{}
	if (Test-Path $cachePath) {
		try { $cache = Get-Content $cachePath -Raw | ConvertFrom-Json -AsHashtable } catch {}
	}

	if (-not $ForceRefresh -and $cache.ContainsKey($Owner) -and $cache[$Owner].repos) {
		return @($cache[$Owner].repos)
	}

	if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
		if ($cache.ContainsKey($Owner)) { return @($cache[$Owner].repos) }
		return @()
	}

	$ErrorActionPreference = "Continue"
	$json = gh repo list $Owner --limit 200 --json name 2>$null
	$ErrorActionPreference = "Stop"

	$repos = @()
	if ($json) {
		try { $repos = @(($json | ConvertFrom-Json) | ForEach-Object { $_.name }) } catch {}
	}

	$cache[$Owner] = @{ cachedAt = (Get-Date -Format 'o'); repos = $repos }

	$configDir = Split-Path -Parent $cachePath
	if (-not (Test-Path $configDir)) { New-Item -ItemType Directory -Path $configDir -Force | Out-Null }
	$cache | ConvertTo-Json -Depth 3 | Set-Content $cachePath -Encoding UTF8

	return $repos
}

# Compute the worktree subfolder name from a branch name.
# Short mode (shortFolderNames = true in config):
#   - drops path prefix (e.g. AEM/ is stripped)
#   - strips leading WI (case-insensitive) when immediately followed by a digit
#   - truncates to 30 characters
# Standard mode: replaces / with _
function Get-WtFolderName {
	param([string]$BranchName, [bool]$Short = $false)
	if ($Short) {
		$name = $BranchName -replace '^.+/', ''          # drop prefix: AEM/foo -> foo
		$name = $name -replace '(?i)^WI(?=\d)', ''       # WI00123... -> 00123...
		if ($name.Length -gt 30) { $name = $name.Substring(0, 30) }
		return $name
	}
	return $BranchName -replace '/', '_'
}

# Resolve worktree root and target path for a branch.
# Worktrees are stored under worktreeBase (Paths.json), e.g. D:\wt\{repo}\{branch}.
# worktreeAliases can override the folder name and enable short folder names (max 30 chars).
function Get-WtPath {
	param([string]$BranchName)
	$config   = Get-PathsConfig
	$wtBase   = $config.worktreeBase
	$repoRoot = Get-RepoRoot
	# The repository folder is named after the main worktree: from a linked worktree, the leaf of
	# the current root is the worktree's own folder
	$mainRoot = Get-MainWorktreePath -RepoRoot $repoRoot
	$repoName = Split-Path $(if ($mainRoot) { $mainRoot } else { $repoRoot }) -Leaf

	# Derive full repo name (Owner/Repo) from remote URL for alias lookup
	$ErrorActionPreference = "Continue"
	$remoteUrl = git remote get-url origin 2>$null
	$ErrorActionPreference = "Stop"

	# A repository at a drive root (a subst drive) has no folder name, only "Q:\": take the name
	# of origin's repository, or the drive letter
	if ($repoName -match ':') {
		$repoName = if ($remoteUrl -match '([^/\\:]+?)(?:\.git)?[/\\]?\s*$') { $Matches[1] } else { $repoName -replace '[:\\]', '' }
	}
	$fullName = if ($remoteUrl -match 'github(?:\.com|-work|-personal)[/:](.+?)(?:\.git)?\s*$') { $Matches[1].Trim() } else { $repoName }

	# Check worktree aliases for folder name override and short-name flag
	$wtFolder  = $repoName
	$useShort  = $false
	foreach ($alias in $config.worktreeAliases) {
		if ($alias.repo -ieq $fullName) {
			if ($alias.worktreeFolder) { $wtFolder = $alias.worktreeFolder }
			$useShort = [bool]$alias.shortFolderNames
			break
		}
	}

	$wtRoot     = Join-Path $wtBase $wtFolder
	$folderName = Get-WtFolderName -BranchName $BranchName -Short $useShort
	return [PSCustomObject]@{
		WtRoot   = $wtRoot
		WtPath   = Join-Path $wtRoot $folderName
		RepoRoot = $repoRoot
		# The main worktree: the source of the extra folders (copy-wt-extras.ps1), which a
		# linked worktree may lack or hold in an older state
		MainRoot = if ($mainRoot) { $mainRoot } else { $repoRoot }
	}
}

# The path of a worktree with the name of worktreeBase. worktreeBase can be a link, such as a junction to a folder in
# another place. git gives the folder of the target of the link: in git worktree list, for a
# worktree that it made through the link, and as the root of a checkout. The scripts name a worktree by worktreeBase,
# as Get-WtPath does: the last runs in Build.json and the sessions of the agents use that name. A path that is not
# below the target of the link comes back without a change. The result has the separators of the argument.
function ConvertTo-WtBasePath {
	param([string]$Path)
	if (-not $Path) { return $Path }
	$base = "$((Get-PathsConfig).worktreeBase)".Replace('/', [IO.Path]::DirectorySeparatorChar).TrimEnd('\', '/')
	if (-not $base) { return $Path }
	$link   = Get-Item -LiteralPath $base -Force -ErrorAction SilentlyContinue
	$target = if ($link -and $link.LinkType) { @($link.Target)[0] }
	if (-not $target) { return $Path }
	# The target of a symbolic link can be relative to the folder of the link
	if (-not [System.IO.Path]::IsPathFullyQualified($target)) {
		$target = [System.IO.Path]::GetFullPath($target, (Split-Path $link.FullName -Parent))
	}
	$target = $target.Replace('/', [IO.Path]::DirectorySeparatorChar).TrimEnd('\', '/')
	$full   = $Path.Replace('/', [IO.Path]::DirectorySeparatorChar)
	if ($full -ine $target -and -not $full.StartsWith($target + [IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)) { return $Path }
	$mapped = $base + $full.Substring($target.Length)
	if ($Path.Contains('/')) { return $mapped.Replace('\', '/') }
	return $mapped
}

# Resolve the actual on-disk path of an existing worktree by branch name, with the name of worktreeBase
# (ConvertTo-WtBasePath).
# Uses `git worktree list` output, so it's immune to folder-name truncation bugs.
# Returns $null if the branch is not checked out in any worktree.
function Get-ExistingWtPath {
	param([string]$BranchName)
	$lines = git worktree list --porcelain 2>$null
	$currentPath = $null
	foreach ($line in $lines) {
		if ($line -match '^worktree\s+(.+)$') {
			$currentPath = $Matches[1].Trim()
		} elseif ($line -match '^branch\s+refs/heads/(.+)$') {
			if ($Matches[1].Trim() -eq $BranchName) {
				return ConvertTo-WtBasePath $currentPath
			}
		}
	}
	return $null
}

# Find the main worktree path (where .git is a directory, not a file).
# Falls back to git worktree list, which handles both old (.{repo}.wt) and
# new (D:\wt\{folder}) worktree locations.
function Get-MainWorktreePath {
	param([string]$RepoRoot)
	if (-not $RepoRoot) { $RepoRoot = Get-RepoRoot }
	$gitEntry = Join-Path $RepoRoot ".git"

	# Already main worktree — .git is a directory
	if ([System.IO.Directory]::Exists($gitEntry)) { return $RepoRoot }

	# Fallback: git worktree list
	# git outputs paths with forward slashes on Windows — normalise to backslashes
	# so that string comparisons (StartsWith etc.) work correctly against PS paths.
	$lines = git worktree list --porcelain 2>$null
	foreach ($line in $lines) {
		if ($line -match '^worktree (.+)') {
			$wt = $Matches[1].Trim().Replace('/', [IO.Path]::DirectorySeparatorChar)
			if ([System.IO.Directory]::Exists((Join-Path $wt ".git"))) {
				return $wt
			}
		}
	}
	return $null
}

# Run fzf with standard minimal style. Pass extra args as needed.
function Invoke-Fzf {
	param(
		[string[]]$Entries,
		[string[]]$ExtraArgs
	)
	$Entries | fzf `
		--style=minimal --no-input --disabled --height=40% --no-info --layout=reverse `
		--pointer=" " --gutter=" " `
		@ExtraArgs
}

# Register a fetch refspec for a branch in .git/config if not already present.
function Ensure-FetchRefspec {
	param([string]$BranchName)
	$refspec      = "+refs/heads/${BranchName}:refs/remotes/origin/${BranchName}"
	$gitCommonDir = git rev-parse --git-common-dir
	$existing     = git config --file "$gitCommonDir/config" --get-all remote.origin.fetch 2>$null
	if ($existing -notcontains $refspec) {
		git config --file "$gitCommonDir/config" --add remote.origin.fetch $refspec
		Write-Host "[config] Registered fetch refspec for: $BranchName" -ForegroundColor DarkGray
	}
}

# Fetch a single branch from origin. The leading + updates the remote-tracking ref
# after a force-push too, like the default refspec; $LASTEXITCODE tells the result.
function Fetch-Branch {
	param([string]$BranchName)
	$ErrorActionPreference = "Continue"
	git fetch origin "+refs/heads/${BranchName}:refs/remotes/origin/${BranchName}" 2>$null
	$ErrorActionPreference = "Stop"
}

# The branch names of origin of the repository of $Path, or $null when git cannot list them; $LASTEXITCODE is then the
# exit code of git, and git shows its message. A name after --heads would not make it faster: the server sends all
# names, and git filters them on this side. CargoWise has about 25 000 branches: about 3 seconds and 2.3 MB.
function Get-OriginHeads {
	param([string]$Path = (Get-Location).Path)
	$ErrorActionPreference = "Continue"
	$lines = @(git -C $Path ls-remote --heads origin)
	$lsExit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"
	if ($lsExit -ne 0) { return $null }
	return , @($lines | ForEach-Object { if ($_ -match '\trefs/heads/(.+)$') { $Matches[1] } })
}

# Deletes refs of the repository of $Path in one transaction of git update-ref: one process and one write of
# packed-refs, also for thousands of refs. A git update-ref -d for each ref writes packed-refs each time: purge took 25
# minutes for the 20 000 refs of a full clone of CargoWise. Returns the number of the refs; throws when git fails, and
# then git deletes none of them.
function Remove-RemoteRefs {
	param([string]$Path = (Get-Location).Path, [string[]]$Refs)
	$names = [Collections.Generic.List[string]]::new()
	$seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
	foreach ($ref in $Refs) { if ($ref -and $seen.Add($ref)) { $names.Add($ref) } }
	if (-not $names.Count) { return 0 }
	# A ref name has no white space: "delete <ref> <other>" would check <other> as the old value, and delete <ref>.
	$bad = $names | Where-Object { $_ -match '\s' } | Select-Object -First 1
	if ($bad) { throw "Not a ref name: '$bad'." }
	$git = Find-Program git
	if (-not $git) { throw 'git.exe is not on PATH.' }
	# The commands end with LF: a pipe of PowerShell ends the lines with CRLF, and git refuses the CR. no-deref deletes a
	# symbolic ref, such as refs/remotes/<remote>/HEAD, itself, not its target a second time.
	$run = Start-Native $git @('-C', $Path, 'update-ref', '--stdin') -Interactive
	$run.Output = [IO.MemoryStream]::new()
	$run.Copy = $run.Process.StandardOutput.BaseStream.CopyToAsync($run.Output)
	foreach ($name in $names) { $run.Process.StandardInput.Write("option no-deref`ndelete $name`n") }
	$run.Process.StandardInput.Close()
	$result = Complete-Native $run
	if ($result.Code) { throw "git could not delete $($names.Count) refs (exit code $($result.Code)): $(Get-FirstLine $result.Error)" }
	$names.Count
}

# The refs of Refs (refs/remotes/origin/<branch>) without a local branch that needs them. delete compares a local branch
# with its origin ref, and warns before it deletes commits that were never pushed: a ref whose local branch has commits
# that the ref does not have stays, also when origin deleted the branch. delete removes the ref with the branch.
function Select-UnneededOriginRefs {
	param([string]$Path, [AllowEmptyCollection()][string[]]$Refs, [AllowEmptyCollection()][string[]]$LocalBranches)
	$byName = @{}
	foreach ($branch in $LocalBranches) { if ($branch -and -not $byName.ContainsKey($branch)) { $byName[$branch] = $branch } }
	$unneeded = [Collections.Generic.List[string]]::new()
	$ErrorActionPreference = "Continue"
	foreach ($ref in $Refs) {
		if (-not $ref) { continue }
		$local = $byName[$ref -replace '^refs/remotes/origin/', '']
		if ($local) {
			git -C $Path merge-base --is-ancestor "refs/heads/$local" $ref 2>$null
			if ($LASTEXITCODE -ne 0) {
				Write-Host "[refs] Kept $($ref -replace '^refs/remotes/', ''): the local branch has commits that origin never had." -ForegroundColor DarkGray
				continue
			}
		}
		$unneeded.Add($ref)
	}
	$ErrorActionPreference = "Stop"
	return , $unneeded.ToArray()
}

# Removes the fetch refspecs of origin and the remote-tracking refs of the branches that origin does not have any more,
# such as a branch that GitHub deleted after the merge of its pull request. A refspec without a wildcard whose branch
# origin does not have stops each plain git fetch ("couldn't find remote ref"), also of other programs, such as Fork. An
# old origin/<branch> shows a branch in sync with origin. Only the refs of the branches of the clone go: of a refspec, of
# a local branch, or of the upstream of a local branch. Other refs stay, such as refs/remotes/origin/pr/<number> that an
# agent fetched for a review. The branch of origin/HEAD, master, and main stay, and so do refspecs with a wildcard and the
# settings branch.<name>.*: git then tells that the upstream of the branch is gone. A name of origin in another letter
# case counts as the same branch. OriginHeads: the names of Get-OriginHeads.
function Repair-FetchRefspecs {
	param([string]$Path = (Get-Location).Path, [AllowEmptyCollection()][string[]]$OriginHeads)
	$heads = [Collections.Generic.HashSet[string]]::new([string[]]@($OriginHeads | Where-Object { $_ }), [StringComparer]::OrdinalIgnoreCase)
	$ErrorActionPreference = "Continue"
	$common = "$(git -C $Path rev-parse --path-format=absolute --git-common-dir 2>$null)".Trim()
	$originHead = "$(git -C $Path symbolic-ref -q refs/remotes/origin/HEAD 2>$null)".Trim() -replace '^refs/remotes/origin/', ''
	$ErrorActionPreference = "Stop"
	if (-not $common) { return }
	$config = Join-Path $common 'config'
	$keep = @('master', 'main', $originHead | Where-Object { $_ })
	$ErrorActionPreference = "Continue"
	$refspecs = @(git config --file $config --get-all remote.origin.fetch 2>$null)
	$tracking = @(git -C $Path for-each-ref --format='%(refname)' refs/remotes/origin 2>$null)
	$locals = @(git -C $Path for-each-ref --format='%(refname)' refs/heads 2>$null | ForEach-Object { $_ -replace '^refs/heads/', '' })
	$upstreams = @(git config --file $config --get-regexp '^branch\..+\.merge$' 2>$null | ForEach-Object { if ($_ -match ' refs/heads/(.+)$') { $Matches[1] } })
	$ErrorActionPreference = "Stop"
	$own = [Collections.Generic.HashSet[string]]::new([string[]]@($locals + $upstreams | Where-Object { $_ }), [StringComparer]::OrdinalIgnoreCase)
	foreach ($refspec in $refspecs) {
		if ($refspec -notmatch '^\+?refs/heads/([^*:]+):refs/remotes/origin/[^*]+$') { continue }
		$branch = $Matches[1]
		$null = $own.Add($branch)
		if ($heads.Contains($branch) -or $branch -in $keep) { continue }
		git config --file $config --fixed-value --unset-all remote.origin.fetch $refspec
		if ($LASTEXITCODE -eq 0) { Write-Host "[config] Removed the fetch refspec of ${branch}: origin has no such branch." -ForegroundColor DarkGray }
	}
	$gone = @($tracking | Where-Object {
		$branch = $_ -replace '^refs/remotes/origin/', ''
		$own.Contains($branch) -and -not $heads.Contains($branch) -and $branch -notin $keep
	})
	$gone = Select-UnneededOriginRefs -Path $Path -Refs $gone -LocalBranches $locals
	if (-not $gone.Count) { return }
	$shown = @($gone | Select-Object -First 10 | ForEach-Object { $_ -replace '^refs/remotes/', '' }) -join ', '
	$more = if ($gone.Count -gt 10) { ", and $($gone.Count - 10) more" } else { '' }
	# The command that calls the repair goes on after a failure, such as a lock of another program: the next run repeats it.
	try {
		$count = Remove-RemoteRefs $Path $gone
		Write-Host "[refs] Deleted $count remote-tracking refs of branches that origin does not have: $shown$more." -ForegroundColor DarkGray
	} catch {
		Write-Host "Could not delete the remote-tracking refs of branches that origin does not have ($shown$more): $($_.Exception.Message)" -ForegroundColor Yellow
	}
}

# Remove fetch refspec, remote-tracking ref, and branch config section.
function Remove-GitBranchConfig {
	param([string]$BranchName)
	$gitCommonDir = git rev-parse --git-common-dir
	$configFile   = "$gitCommonDir/config"

	# Remove fetch refspec
	$refspec  = "+refs/heads/${BranchName}:refs/remotes/origin/${BranchName}"
	$existing = git config --file $configFile --get-all remote.origin.fetch 2>$null
	if ($existing -contains $refspec) {
		git config --file $configFile --unset remote.origin.fetch ([regex]::Escape($refspec))
		Write-Host "[config] Removed fetch refspec for: $BranchName" -ForegroundColor DarkGray
	}

	# Remove remote-tracking ref
	$ErrorActionPreference = "Continue"
	git update-ref -d "refs/remotes/origin/$BranchName" 2>$null
	$ErrorActionPreference = "Stop"

	# Remove [branch "name"] config section
	$ErrorActionPreference = "Continue"
	git config --file $configFile --remove-section "branch.$BranchName" 2>$null
	$ErrorActionPreference = "Stop"

	Write-Host "[config] Cleaned git config for: $BranchName" -ForegroundColor DarkGray
}

# Prompt user to choose a name for the main branch via fzf.
# Shows the detected remote name first. Returns branch name or $null if cancelled.
function Select-MainBranchName {
	param([string]$DetectedBranch)

	if (-not (Ensure-Fzf)) { return $DetectedBranch }

	$options = @($DetectedBranch)
	$alt = if ($DetectedBranch -eq "master") { "main" } elseif ($DetectedBranch -eq "main") { "master" } else { $null }
	if ($alt) { $options += $alt }
	$options += "custom..."

	$picked = $options | fzf `
		--style=minimal --no-input --disabled --height=~5 --no-info --layout=reverse `
		--pointer=">" --gutter=" " `
		--color="pointer:green,fg+:green:bold,bg+:-1" `
		--header="Main branch name (remote: $DetectedBranch):" `
		--header-first

	if (-not $picked) { return $null }

	if ($picked -eq "custom...") {
		Write-Host "Branch name: " -NoNewline -ForegroundColor Cyan
		$branchName = ([Console]::ReadLine()).Trim()
		if (-not $branchName) { return $null }
		return $branchName
	}

	return $picked
}

# Rename the default branch locally and on the remote.
# Must be called from within the repo directory.
function Rename-DefaultBranch {
	param(
		[string]$OldBranch,
		[string]$NewBranch,
		[string]$RepoUrl
	)

	Write-Host "Renaming default branch: $OldBranch -> $NewBranch..." -ForegroundColor Cyan

	# Rename local branch
	git branch -m $OldBranch $NewBranch

	# Push new branch to remote and set tracking
	git push -u origin $NewBranch
	if ($LASTEXITCODE -ne 0) {
		Write-Host "Error: failed to push '$NewBranch' to remote." -ForegroundColor Red
		return $false
	}

	# Change default branch on GitHub via API
	$ghUpdated = $false
	if ($RepoUrl -match 'github(?:\.com|-work|-personal)[/:](.+?)(?:\.git)?$') {
		$slug = $Matches[1]
		$ErrorActionPreference = "Continue"
		$null = gh api "repos/$slug" -X PATCH -f default_branch=$NewBranch 2>$null
		$ghUpdated = ($LASTEXITCODE -eq 0)
		$ErrorActionPreference = "Stop"
	}

	if ($ghUpdated) {
		# Delete old remote branch
		$ErrorActionPreference = "Continue"
		git push origin --delete $OldBranch 2>$null
		$ErrorActionPreference = "Stop"
	} else {
		Write-Host "Warning: could not update default branch on GitHub (gh CLI needed). Old branch '$OldBranch' retained on remote." -ForegroundColor Yellow
	}

	# Clean up old remote-tracking ref
	$ErrorActionPreference = "Continue"
	git update-ref -d "refs/remotes/origin/$OldBranch" 2>$null
	$ErrorActionPreference = "Stop"

	# Fix fetch refspec (--single-branch clone has exactly one)
	git config remote.origin.fetch "+refs/heads/${NewBranch}:refs/remotes/origin/${NewBranch}"

	# Update remote HEAD ref
	git remote set-head origin $NewBranch

	return $true
}

# Prompt user to pick an initial branch name for an empty repo via fzf.
# Returns the branch name, or $null if cancelled.
function Select-InitialBranch {
	if (-not (Ensure-Fzf)) { return $null }

	Write-Host "Repository is empty. Choose a name for the initial branch:" -ForegroundColor Yellow

	$picked = @("master", "main", "custom...") | fzf `
		--style=minimal --no-input --disabled --height=~5 --no-info --layout=reverse `
		--pointer=">" --gutter=" " `
		--color="pointer:green,fg+:green:bold,bg+:-1" `
		--header="Select initial branch name:" `
		--header-first

	if (-not $picked) { return $null }

	if ($picked -eq "custom...") {
		Write-Host "Branch name: " -NoNewline -ForegroundColor Cyan
		$branchName = ([Console]::ReadLine()).Trim()
	} else {
		$branchName = $picked
	}

	if (-not $branchName) { return $null }
	return $branchName
}

# Initialize an empty repo: set HEAD to the chosen branch, create an initial commit, push.
# Returns $true on success, $false on failure.
function Initialize-EmptyRepoBranch {
	param([string]$BranchName)

	# The identity from .gituser before the first commit: a root commit pushed with another
	# author can only be fixed with a force-push
	Apply-GitUser (Get-RepoRoot) | Out-Host

	# git output goes to the host: it would become part of the return value. symbolic-ref
	# alone accepts names that git refuses for a branch, such as HEAD or -x.
	$ErrorActionPreference = "Continue"
	git check-ref-format --branch $BranchName *> $null
	if ($LASTEXITCODE -eq 0) { git symbolic-ref HEAD "refs/heads/$BranchName" | Out-Host }
	if ($LASTEXITCODE -ne 0) {
		$ErrorActionPreference = "Stop"
		Write-Host "Error: '$BranchName' is not a valid branch name." -ForegroundColor Red
		return $false
	}
	# --only with no paths: an empty commit even when files are staged (after git init in a
	# folder with files); they stay staged for the user's own first commit and are not pushed
	git commit --allow-empty --only -m "Initial commit" | Out-Host
	if ($LASTEXITCODE -ne 0) {
		$ErrorActionPreference = "Stop"
		Write-Host "Error: failed to create the initial commit." -ForegroundColor Red
		return $false
	}
	git push -u origin $BranchName | Out-Host
	$pushExit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"

	if ($pushExit -ne 0) {
		Write-Host "Error: failed to push initial branch '$BranchName'." -ForegroundColor Red
		return $false
	}

	Write-Host "Done. Created branch '$BranchName' and pushed initial commit." -ForegroundColor Green
	return $true
}

# Checks that fzf is on PATH, and offers to install it with winget when it is not. With ProbeArguments, also checks
# that this fzf accepts these options, and offers to update it when it does not.
function Ensure-Fzf {
	param([string[]]$ProbeArguments)
	# A terminal that was open while fzf was installed still has the PATH from before.
	if (-not (Get-Command fzf -ErrorAction SilentlyContinue)) { Add-RegistryPath }
	if (-not (Get-Command fzf -ErrorAction SilentlyContinue)) {
		Write-Host "fzf is not installed. It is required for interactive menus." -ForegroundColor Yellow
		if ($IsLinux -or -not (Invoke-FzfWinget 'install')) { return $false }
	}
	if (-not $ProbeArguments) { return $true }
	$problem = Test-FzfOptions $ProbeArguments
	if (-not $problem) { return $true }
	Write-Host "This command needs a newer fzf than $(Get-FzfVersion): $problem" -ForegroundColor Yellow
	if ($IsLinux -or -not (Invoke-FzfWinget 'upgrade')) { return $false }
	$problem = Test-FzfOptions $ProbeArguments
	if ($problem) {
		# winget updates only the fzf that it installed.
		Write-Host ("fzf $(Get-FzfVersion) still lacks an option: $problem. Update fzf with the tool that installed it, or " +
			"install it with: winget install --id junegunn.fzf. PATH must find the new fzf first.") -ForegroundColor Red
		return $false
	}
	$true
}

# Adds the PATH entries of the machine and the user that this process does not have yet, such as the folder of a
# program installed after the terminal started.
function Add-RegistryPath {
	if ($IsLinux) { return }
	$known = @($env:PATH -split ';' | Where-Object { $_ })
	$added = foreach ($scope in "Machine", "User") {
		foreach ($entry in @([System.Environment]::GetEnvironmentVariable("PATH", $scope) -split ';')) {
			if ($entry -and $entry -notin $known) { $entry }
		}
	}
	if ($added) { $env:PATH = (@($known) + @($added)) -join ';' }
}

function Get-FzfVersion {
	$ErrorActionPreference = "Continue"
	$version = (fzf --version 2>$null | Select-Object -First 1) -replace '\s.*$', ''
	if ($version) { $version } else { 'the installed one' }
}

# Returns the error of fzf for these options, or $null when it accepts them. fzf checks all options and key bindings
# before it filters, so the filter mode tries them without showing a menu. The fzf defaults of the user are not tried.
function Test-FzfOptions {
	param([string[]]$Arguments)
	$ErrorActionPreference = "Continue"
	$saved = @{}
	foreach ($name in 'FZF_DEFAULT_OPTS', 'FZF_DEFAULT_OPTS_FILE') { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
	try {
		foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $null) }
		$output = @('x' | fzf --filter=x @Arguments 2>&1)
	} finally {
		foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
	}
	if ($LASTEXITCODE -ne 2) { return $null }
	$message = (@($output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_".Trim() }) -join ' ').Trim()
	if ($message) { $message } else { "fzf exited with code 2." }
}

# Asks to install or update fzf with winget, and runs winget. Returns $true when fzf is on PATH afterwards: winget also
# fails when the package is installed already, or has no update.
function Invoke-FzfWinget {
	param([ValidateSet('install', 'upgrade')][string]$Verb)
	$action = if ($Verb -eq 'install') { 'Install' } else { 'Update' }
	Write-Host ""
	Write-Host -NoNewline "$action fzf now via winget? [Y/n]: "
	$key = [Console]::ReadKey($true)
	Write-Host $key.KeyChar
	if (-not ($key.Key -eq "Enter" -or $key.KeyChar -match "^[Yy]$")) {
		Write-Host "Aborted." -ForegroundColor Red
		return $false
	}
	$winget = (Get-Command winget -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
	if (-not $winget) {
		Write-Host "winget is not available. Install fzf from https://github.com/junegunn/fzf/releases and add it to PATH." -ForegroundColor Red
		return $false
	}
	# winget writes to the console itself, so that its progress and its agreement prompts show; its output must not
	# become the result of this function.
	$process = Start-Process -FilePath $winget -ArgumentList $Verb, '--id', 'junegunn.fzf', '--exact', '--source', 'winget' -NoNewWindow -Wait -PassThru
	$code = $process.ExitCode
	# winget adds fzf to the PATH of the user, which this process does not see yet.
	Add-RegistryPath
	if (-not (Get-Command fzf -ErrorAction SilentlyContinue)) {
		Write-Host "winget could not $Verb fzf (exit code $code). Install fzf with: winget install --id junegunn.fzf" -ForegroundColor Red
		return $false
	}
	if ($Verb -eq 'install') { Write-Host "fzf $(Get-FzfVersion) is ready." -ForegroundColor Green }
	$true
}

# Copy extra folders from main repo root into worktree.
# The list of folders is defined in Common\copy-wt-extras.ps1.
function Copy-GitHubFolder {
	param([string]$RepoRoot, [string]$WtPath)
	Copy-WtExtras -RepoRoot $RepoRoot -WtPath $WtPath
}

# Quote a value as a PowerShell single-quoted string for a generated tab script,
# so that quotes (also the curly ones PowerShell accepts), $ and ` in branch names
# and paths stay literal.
function ConvertTo-PsQuoted {
	param([string]$Value)
	return "'" + [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($Value) + "'"
}

# The program that opens tabs in the terminal of the session: wt for Windows Terminal (WT_SESSION), or rex for Rex
# (Common\Rex.ps1). $null in another terminal, or when the program is not on PATH. A command that divides the tab in
# which it runs gives OwnTab: a console that a program in a pane of Rex opened is not that tab.
function Get-TerminalProgram {
	param([switch]$OwnTab)
	if (Test-RexTerminal) { return Get-RexProgram -OwnTab:$OwnTab }
	if (-not $env:WT_SESSION) { return $null }
	$program = Get-Command $(if ($IsLinux) { 'wt.exe' } else { 'wt' }) -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
	if ($program) { return $program.Source }
	return $null
}

# Open a tab in the current window of Windows Terminal, or in the session of Rex, with the program from
# Get-TerminalProgram. Each item of $Command is one argument of the command line of the tab. All values are escaped for
# the ";" that wt splits its command line at: the tab gets them unchanged. The tab reports the failures of its command.
# $LASTEXITCODE tells whether the tab opened. A TabColor, such as #00FF00, is the color of the tab while its first pane
# is active; in Rex, a square of this color is in the name of the tab. In Windows Terminal, the tab opens under the lock
# of Enter-TerminalTabLock (TerminalTab.ps1), so that it does not come between the actions of a tab that divides itself.
# In WSL, the first item of $Command is pwsh, and Get-PaneShell gives the command line that starts it.
function Open-TerminalTab {
	param([string]$Terminal, [string]$Title, [string]$Directory, [string[]]$Command, [string]$TabColor)
	if (Test-RexProgram $Terminal) {
		$answer = Open-RexTab -Terminal $Terminal -Title $Title -TabColor $TabColor -Directory $Directory -Command $Command
		if ($answer.Code) { Write-ErrorLine "rex: $($answer.Text)" }
		$global:LASTEXITCODE = $answer.Code
		return
	}
	$whole = if ($IsLinux) { @(Get-PaneShell -Pwsh $Command[0] -Directory $Directory) + @($Command | Select-Object -Skip 1) } else { $Command }
	$arguments = @($whole | ForEach-Object { ConvertTo-WtArg $_ })
	$folder = @(Get-PaneDirectoryOption $Directory)
	$color = @(if ($TabColor) { '--tabColor', $TabColor })
	$lock = Enter-TerminalTabLock
	try {
		# A wt.exe of an installation without a package is a program with a window, which leaves the exit code as it is.
		$global:LASTEXITCODE = 0
		& $Terminal --window 0 new-tab --title (ConvertTo-WtArg $Title) @color @folder @arguments
		# Windows Terminal opens the tab after wt ends.
		if (-not $LASTEXITCODE) { Start-Sleep -Milliseconds 500 }
	} finally {
		Exit-TerminalTabLock $lock
	}
}

# The model and the reasoning effort of Codex in the panes of AspectReview and Impl, as options of `codex` and of `codex
# resume`: the agent does not run with the defaults of ~\.codex\config.toml, which can change.
$codexAgentModel = 'gpt-6.3-astra'
$codexAgentEffort = 'xhigh'
$codexAgentOptions = @('-m', $codexAgentModel, '-c', "model_reasoning_effort=$codexAgentEffort")

# The model and the effort of Claude in a deep review of AspectReview (-Deep), as options of `claude`: in place of the
# defaults of ~\.claude\settings.json. Codex has the options of $codexAgentOptions in each review.
$deepReviewClaudeModel = 'fable'
$deepReviewClaudeEffort = 'xhigh'
$deepReviewClaudeOptions = @('--model', $deepReviewClaudeModel, '--effort', $deepReviewClaudeEffort)

# The arguments of a PowerShell pane below the links of AspectReview (Common\AspectReviewPane.ps1) or of Impl. The pane
# goes to the folder, and then can show a notice in yellow and run a command, such as an agent. The pane keeps the title
# of the tab: the division of the tab gives it that title, and Windows Terminal ignores the titles that the programs of
# the pane set. With a StartFile, it first waits for that file, for 15 minutes at most: the prompt builder (or Impl)
# writes the prompt into it, and AspectReviewPane.ps1 writes it empty when the prompt fails (see there). A prompt in the
# file is the last argument of the command. With a Session (Arguments), the pane reads the Codex session, { id; forked;
# error }, from <StartFile>.session, which the prompt builder writes before the prompt, and runs the agent with the
# Arguments and the session instead of the Command, which stays for a failure. A file <StartFile>.stop instead of the
# start file stops the wait: the pane shows its text and does not run the command (Impl writes it when it stops before
# the agents start). Program names the command in the messages of the pane, and Waiting tells what the prompt waits
# for. An encoded command needs no quotes on the command line of a pane.
function New-PaneArguments {
	param([string]$Folder, [string[]]$Command, [string]$Notice, [string]$StartFile, [hashtable]$Session, [string]$Program = 'AspectReview', [string]$Waiting = 'the context of the job and the pull requests')
	$lines = [System.Collections.Generic.List[string]]::new()
	# The start in Common\Platform.ps1.
	if ($IsLinux) { $lines.Add('Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility') }
	if ($StartFile) {
		$lines.Add("Write-Host $(ConvertTo-PsQuoted "$Program prepares the prompt: $Waiting...") -ForegroundColor DarkGray")
		$lines.Add("`$start = $(ConvertTo-PsQuoted $StartFile)")
		$lines.Add('$watch = [System.Diagnostics.Stopwatch]::StartNew()')
		$lines.Add('while (-not (Test-Path -LiteralPath $start) -and -not (Test-Path -LiteralPath "$start.stop") -and $watch.Elapsed.TotalMinutes -lt 15) { Start-Sleep -Milliseconds 200 }')
		$lines.Add('$prompt = if (Test-Path -LiteralPath $start) { [System.IO.File]::ReadAllText($start) } else { '''' }')
		$lines.Add('$stop = if (-not (Test-Path -LiteralPath $start) -and (Test-Path -LiteralPath "$start.stop")) { "$([System.IO.File]::ReadAllText("$start.stop"))".Trim() }')
		$lines.Add('Remove-Item -LiteralPath "$start.stop" -ErrorAction SilentlyContinue')
		if ($Session) {
			$lines.Add('$sessionFile = "$start.session"')
			$lines.Add('$session = if (Test-Path -LiteralPath $sessionFile) { try { [System.IO.File]::ReadAllText($sessionFile) | ConvertFrom-Json -ErrorAction Stop } catch { $null } }')
			$lines.Add('Remove-Item -LiteralPath $sessionFile -ErrorAction SilentlyContinue')
		}
		$lines.Add('Remove-Item -LiteralPath $start -ErrorAction SilentlyContinue')
		$lines.Add("Remove-Variable start, watch$(if ($Session) { ', sessionFile' })")
		$lines.Add('Clear-Host')
	}
	$lines.Add("Set-Location -LiteralPath $(ConvertTo-PsQuoted $Folder)")
	if ($Notice) { $lines.Add("Write-Host $(ConvertTo-PsQuoted $Notice) -ForegroundColor Yellow") }
	if ($Command) {
		if ($StartFile) {
			$lines.Add('if ($stop) { Write-Host $stop -ForegroundColor Yellow } else {')
			$lines.Add("if (-not `$prompt) { Write-Host $(ConvertTo-PsQuoted "$Program could not build the prompt: give the task yourself.") -ForegroundColor Yellow }")
		}
		$lines.Add("`$agentArguments = @($(@($Command | Select-Object -Skip 1 | ForEach-Object { ConvertTo-PsQuoted $_ }) -join ', '))")
		if ($Session) {
			$lines.Add("if (`$session.id) { `$agentArguments = @($(@($Session.Arguments | ForEach-Object { ConvertTo-PsQuoted $_ }) -join ', '), `$session.id) }")
			$lines.Add('if (-not $session.id) { Write-Host "' + $Program + ' could not start a named Codex session ($(if ($session.error) { $session.error } else { ''the prompt builder gave no session.'' })): codex starts a session without a name." -ForegroundColor Yellow } elseif ($session.error) { Write-Host "' + $Program + ': $($session.error)" -ForegroundColor Yellow }')
		}
		if ($StartFile) { $lines.Add('if ($prompt) { $agentArguments += $prompt }') }
		$lines.Add("& $(ConvertTo-PsQuoted $Command[0]) @agentArguments")
		if ($StartFile) { $lines.Add('}') }
	}
	@('-NoLogo', '-NoExit', '-EncodedCommand', [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($lines -join "`n")))
}

# The temp script for a new terminal tab, named after the branch. Git allows characters in branch
# names, such as " < > |, that file names do not, and wt splits its command line at ";": these
# become "_".
function Get-TabScriptPath {
	param([string]$BranchName)
	$invalid = @(Get-InvalidNameChars) + [char]';'
	$label   = -join ($BranchName.ToCharArray() | ForEach-Object { if ($invalid -contains $_) { '_' } else { $_ } })
	return Join-Path ([System.IO.Path]::GetTempPath()) "git-wt-tab-$label.ps1"
}

# Escape ";" in a value for the wt command line, which wt splits at ";".
function ConvertTo-WtArg {
	param([string]$Value)
	return $Value.Replace(';', '\;')
}

# Build a pwsh call to copy extra folders for use in tab scripts.
function Get-CopyGitHubLine {
	param([string]$RepoRoot, [string]$WtPath)
	$script = Join-Path $PSScriptRoot "copy-wt-extras.ps1"
	return "pwsh -NoProfile -ExecutionPolicy Bypass -File $(ConvertTo-PsQuoted $script) -RepoRoot $(ConvertTo-PsQuoted $RepoRoot) -WtPath $(ConvertTo-PsQuoted $WtPath)"
}

# Interactive pre-push review. Shows commits ahead of remote as a two-level fzf menu.
# Level 1 — commit list: Enter=inspect files, Ctrl+Enter=push, Esc=cancel.
# Level 2 — file list for a commit: preview shows file diff, Esc=back to commit list.
# Returns $true if user confirmed push (Ctrl+Enter), $false to cancel.
function Invoke-PushReview {
	param([string]$Remote, [string]$Branch)

	$esc   = [char]27
	$reset = "$esc[0m"

	while ($true) {
		$commits = @(git log --format="%H %s" "${Remote}/${Branch}..HEAD" 2>$null)

		if ($commits.Count -eq 0) {
			Write-Host "Nothing to push." -ForegroundColor Yellow
			return $false
		}

		# Build tab-separated entries: visible subject | hidden hash
		$entries = $commits | ForEach-Object {
			$hash    = $_.Substring(0, 40)
			$subject = if ($_.Length -gt 41) { $_.Substring(41) } else { "" }
			"$subject`t$hash"
		}

		$lines = $entries | fzf `
			--style=minimal --no-input --disabled --height=60% --no-info --layout=reverse `
			--ansi `
			'--header=Enter=inspect files  Ctrl+J=push  Esc=cancel' `
			--header-first `
			'--pointer=>' '--gutter= ' `
			'--color=pointer:green,fg+:green:bold,bg+:-1' `
			"--delimiter=`t" `
			'--with-nth=1' `
			'--preview=git -c core.quotepath=false show --stat --color=always {2}' `
			'--preview-window=right,60%,wrap' `
			'--expect=ctrl-j'

		if (-not $lines) { return $false }

		$keyUsed  = $lines[0].Trim()
		$selected = if ($lines.Count -gt 1) { $lines[1] } else { $null }

		if ($keyUsed -eq 'ctrl-j') { return $true }
		if (-not $selected)        { return $false }

		# Enter — drill into changed files for this commit
		$parts   = $selected -split "`t", 2
		$subject = $parts[0].Trim()
		$hash    = if ($parts.Count -ge 2) { $parts[1].Trim() } else { $null }
		if (-not $hash) { continue }

		$fileLines = @(git -c core.quotepath=false diff-tree --no-commit-id --no-renames -r --name-status $hash 2>$null)
		if (-not $fileLines) { continue }

		$fileEntries = $fileLines | ForEach-Object {
			if ($_ -match '^([MADRCT])\s+(.+)$') {
				$st   = $Matches[1]
				$path = $Matches[2]
				$col  = switch ($st) {
					'M' { "$esc[33m" } 'A' { "$esc[32m" } 'D' { "$esc[31m" } default { "" }
				}
				"${col}${st}${reset}   ${path}`t${path}"
			}
		} | Where-Object { $_ }

		$null = $fileEntries | fzf `
			--style=minimal --no-input --disabled --height=60% --no-info --layout=reverse `
			--ansi `
			"--header=$subject  (Esc=back)" `
			--header-first `
			'--pointer=>' '--gutter= ' `
			'--color=pointer:green,fg+:green:bold,bg+:-1' `
			"--delimiter=`t" `
			'--with-nth=1' `
			"--preview=git --literal-pathspecs -c core.quotepath=false show --color=always $hash -- {2}" `
			'--preview-window=right,60%,wrap'

		# Loop back to commit list
	}
}

# Read the current working directory of a process via PEB (Windows, 64-bit host).
# Returns the CWD string or $null on failure.
# Loaded once per session via Add-Type.
function Initialize-ProcessCwdType {
	if (([System.Management.Automation.PSTypeName]'ProcessCwd').Type) { return }
	Add-Type -ErrorAction SilentlyContinue -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;

public static class ProcessCwd {
    [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
    [DllImport("kernel32.dll")] static extern bool   CloseHandle(IntPtr h);
    [DllImport("kernel32.dll")] static extern bool   ReadProcessMemory(IntPtr hProcess, IntPtr addr, byte[] buf, IntPtr size, out IntPtr read);
    [DllImport("ntdll.dll")]    static extern int    NtQueryInformationProcess(IntPtr hProcess, int cls, ref PBI pbi, int len, out int rlen);

    [StructLayout(LayoutKind.Sequential)]
    struct PBI { public IntPtr r0, PebBase, r2, r3, Pid, r5; }

    const uint QUERY = 0x0400, VMREAD = 0x0010;

    static IntPtr ReadPtr(byte[] b, int o) =>
        IntPtr.Size == 8 ? new IntPtr(BitConverter.ToInt64(b, o))
                         : new IntPtr(BitConverter.ToInt32(b, o));

    public static string Get(int pid) {
        IntPtr h = OpenProcess(QUERY | VMREAD, false, (uint)pid);
        if (h == IntPtr.Zero) return null;
        try {
            var pbi = new PBI(); int rl;
            if (NtQueryInformationProcess(h, 0, ref pbi, Marshal.SizeOf(pbi), out rl) != 0) return null;

            // PEB: ProcessParameters pointer at 0x20 (64-bit) / 0x10 (32-bit)
            int ppOff = IntPtr.Size == 8 ? 0x20 : 0x10;
            byte[] peb = new byte[ppOff + IntPtr.Size]; IntPtr rd;
            if (!ReadProcessMemory(h, pbi.PebBase, peb, new IntPtr(peb.Length), out rd)) return null;
            IntPtr pp = ReadPtr(peb, ppOff);

            // RTL_USER_PROCESS_PARAMETERS: CurrentDirectory.DosPath (UNICODE_STRING) at 0x38 (64-bit) / 0x24 (32-bit)
            int cwdOff  = IntPtr.Size == 8 ? 0x38 : 0x24;
            int ustrSz  = IntPtr.Size == 8 ? 16   : 8;
            byte[] ppb  = new byte[cwdOff + ustrSz];
            if (!ReadProcessMemory(h, pp, ppb, new IntPtr(ppb.Length), out rd)) return null;

            ushort slen = BitConverter.ToUInt16(ppb, cwdOff);
            IntPtr sbuf = ReadPtr(ppb, cwdOff + (IntPtr.Size == 8 ? 8 : 4));
            if (slen == 0 || sbuf == IntPtr.Zero) return null;

            byte[] sb = new byte[slen];
            if (!ReadProcessMemory(h, sbuf, sb, new IntPtr(slen), out rd)) return null;
            return Encoding.Unicode.GetString(sb).TrimEnd('\\', '\0', '/');
        } catch { return null; }
        finally { CloseHandle(h); }
    }
}
'@
}

# Find processes that hold open handles on files inside $FolderPath.
# Tries handle.exe (Sysinternals) first; otherwise detects via CWD (PEB) and command-line/exe matching.
function Get-BlockingProcesses {
	param([string]$FolderPath)

	# In Linux, an open file or a current folder does not keep a folder from its deletion.
	if ($IsLinux) { return @() }
	$norm = $FolderPath.TrimEnd('\', '/', ' ').Replace('/', [IO.Path]::DirectorySeparatorChar)

	# --- handle.exe (Sysinternals) ---
	$handleExe = $null
	$candidates = @(
		(Get-Command "handle.exe" -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -ErrorAction SilentlyContinue),
		"C:\Program Files\Sysinternals\handle.exe",
		"C:\tools\sysinternals\handle.exe",
		"$env:USERPROFILE\AppData\Local\Sysinternals\handle.exe"
	) | Where-Object { $_ }
	foreach ($c in $candidates) {
		if (Test-Path $c -ErrorAction SilentlyContinue) { $handleExe = $c; break }
	}

	if ($handleExe) {
		$raw  = & $handleExe -accepteula -nobanner $norm 2>$null
		$seen = @{}; $results = @()
		foreach ($line in $raw) {
			if ($line -match '^(.+?)\s+pid:\s*(\d+)\s+type:\S+\s+\w+:\s+(.+)$') {
				$pid_ = [int]$Matches[2]
				if (-not $seen.ContainsKey($pid_)) {
					$seen[$pid_] = $true
					$results += [PSCustomObject]@{ PID = $pid_; Name = $Matches[1].Trim(); Detail = $Matches[3].Trim() }
				} else {
					($results | Where-Object { $_.PID -eq $pid_ } | Select-Object -First 1).Detail += "; $($Matches[3].Trim())"
				}
			}
		}
		return $results
	}

	# --- Fallback: CWD via PEB + command-line/exe matching via CIM ---
	Initialize-ProcessCwdType

	$results = @{}  # keyed by PID to deduplicate

	# CWD check (catches cmd/pwsh/explorer windows sitting in the directory)
	foreach ($p in Get-Process -ErrorAction SilentlyContinue) {
		try {
			$cwd = [ProcessCwd]::Get($p.Id)
			if ($cwd -and ($cwd -ieq $norm -or $cwd.StartsWith($norm + '\', [System.StringComparison]::OrdinalIgnoreCase))) {
				if (-not $results.ContainsKey($p.Id)) {
					$results[$p.Id] = [PSCustomObject]@{ PID = $p.Id; Name = $p.Name; Detail = "cwd: $cwd" }
				}
			}
		} catch {}
	}

	# Command-line / exe path check (catches IDE processes, build tools, etc.)
	Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | ForEach-Object {
		$cmd = $_.CommandLine; $exe = $_.ExecutablePath
		if (($cmd -and $cmd -like "*$norm*") -or ($exe -and $exe -like "*$norm*")) {
			if (-not $results.ContainsKey([int]$_.ProcessId)) {
				$results[[int]$_.ProcessId] = [PSCustomObject]@{
					PID    = [int]$_.ProcessId
					Name   = $_.Name
					Detail = if ($cmd) { $cmd } else { $exe }
				}
			}
		}
	}

	return @($results.Values)
}

# Show an interactive fzf menu when a worktree folder cannot be removed.
# Del=kill selected process, Ctrl+R=refresh list, Ctrl+Enter (ctrl-j)=retry removal.
# Auto-retries removal when the list becomes empty.
# Returns $true if the folder was successfully removed, $false if the user cancelled.
function Invoke-BlockingProcessMenu {
	param([string]$FolderPath)

	function TryRemoveFolder ([string]$Path) {
		try {
			$ProgressPreference = 'SilentlyContinue'
			Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction Stop
			return $true
		} catch {
			return $false
		} finally {
			$ProgressPreference = 'Continue'
		}
	}

	while ($true) {
		$procs = Get-BlockingProcesses -FolderPath $FolderPath

		if ($procs.Count -eq 0) {
			# No processes detected — try removal; if still locked, ask via fzf
			if (TryRemoveFolder $FolderPath) { return $true }

			$choice = @("Retry removal", "Cancel") | fzf `
				--style=minimal --no-input --disabled --height=~5 --no-info --layout=reverse `
				--pointer=">" --gutter=" " `
				--color="pointer:red,fg+:red:bold,bg+:-1" `
				--header="Cannot remove: $FolderPath  (no blocking processes detected)" `
				--header-first

			if ($choice -ne "Retry removal") { return $false }
			continue
		}

		$maxNameLen = ($procs | ForEach-Object { $_.Name.Length } | Measure-Object -Maximum).Maximum

		$entries = $procs | ForEach-Object {
			$pidStr  = $_.PID.ToString().PadLeft(6)
			$nameStr = $_.Name.PadRight($maxNameLen)
			$detail  = if ($_.Detail.Length -gt 70) { $_.Detail.Substring(0, 67) + "..." } else { $_.Detail }
			"[$pidStr]  $nameStr  $detail"
		}

		$lines = $entries | fzf `
			--style=minimal --no-input --disabled --height=40% --no-info --layout=reverse `
			--pointer=">" --gutter=" " `
			--color="pointer:red,fg+:red:bold,bg+:-1" `
			--header="Cannot remove: $FolderPath  |  Del=kill  Ctrl+R=refresh  Ctrl+Enter=retry  Esc=cancel" `
			--header-first `
			--expect="del,ctrl-r,ctrl-j"

		if (-not $lines) { return $false }  # Esc / no selection

		$keyUsed  = $lines[0].Trim()
		$selected = if ($lines.Count -gt 1) { $lines[1].Trim() } else { "" }

		if ($keyUsed -eq "ctrl-r") { continue }

		if ($keyUsed -eq "ctrl-j") {
			if (TryRemoveFolder $FolderPath) { return $true }
			continue
		}

		if ($keyUsed -eq "del" -and $selected -match '^\[\s*(\d+)\]') {
			$pid_ = [int]$Matches[1]
			$proc = $procs | Where-Object { $_.PID -eq $pid_ } | Select-Object -First 1
			if ($proc) {
				Write-Host "Killing [$pid_] $($proc.Name)..." -ForegroundColor Yellow
				try {
					Stop-Process -Id $pid_ -Force -ErrorAction Stop
					Write-Host "Process killed." -ForegroundColor Green
				} catch {
					Write-Host "Failed to kill: $_" -ForegroundColor Red
					Start-Sleep -Milliseconds 800
				}
				Start-Sleep -Milliseconds 400
				# Auto-retry if no blockers remain
				$remaining = Get-BlockingProcesses -FolderPath $FolderPath
				if ($remaining.Count -eq 0 -and (TryRemoveFolder $FolderPath)) { return $true }
			}
		}
	}
}
