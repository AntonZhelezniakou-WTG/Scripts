param(
	[string]$WorkDir,
	[switch]$NoAI,
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = "Stop"
if ($Help) {
	@'
commit [-WorkDir <folder>] [-NoAI]
Select files in fzf, edit the commit message and confirm. Use Ctrl+J to accept.
Linux preserves the staging of unselected files. Esc cancels the menu.
-NoAI skips the Copilot suggestion.
'@
	exit 0
}
. (Join-Path $PSScriptRoot "Common\common.ps1")
$UnattendedRun = [Console]::IsInputRedirected

if ($WorkDir) { Set-Location -LiteralPath $WorkDir }

# ── Helpers ─────────────────────────────────────────────────────────────────

function Ensure-Micro {
	if (Get-Command micro -ErrorAction SilentlyContinue) { return $true }

	Write-Host "micro editor is not installed. It is used to edit the commit message." -ForegroundColor Yellow
	Write-Host ""
	Write-Host -NoNewline "Install micro now via winget? [Y/n]: "
	$key = [Console]::ReadKey($true)
	Write-Host $key.KeyChar

	if ($key.Key -eq "Enter" -or $key.KeyChar -match "^[Yy]$") {
		winget install zyedidia.micro
		if ($LASTEXITCODE -ne 0 -or -not (Get-Command micro -ErrorAction SilentlyContinue)) {
			$env:PATH = [System.Environment]::GetEnvironmentVariable("PATH", "Machine") + ";" +
			            [System.Environment]::GetEnvironmentVariable("PATH", "User")
			if (-not (Get-Command micro -ErrorAction SilentlyContinue)) {
				Write-Host "Failed to install micro. Please install it manually: winget install zyedidia.micro" -ForegroundColor Red
				return $false
			}
		}
		Write-Host "micro installed successfully." -ForegroundColor Green
		return $true
	}

	Write-Host "Skipped." -ForegroundColor DarkGray
	return $false
}


function Get-AiCommitMessage {
	if (-not (Get-Command copilot -ErrorAction SilentlyContinue)) { return $null }

	$diff = (git diff --cached) -join "`n"
	if ($diff.Length -gt 8000) {
		$diff = $diff.Substring(0, 8000) + "`n... (truncated)"
	}

	Write-Host "Generating commit message..." -ForegroundColor DarkGray

	$prompt = @"
Write a git commit message for this diff. Describe the PURPOSE and ESSENCE of the changes — what was done and why.
NEVER list file names or paths. NEVER enumerate changes file-by-file.
First line: imperative mood, max 72 chars.
If more context is needed, add a body after a blank line.
Output ONLY the raw commit message text. No markdown, no quotes, no prefixes.

$diff
"@

	$ErrorActionPreference = "Continue"
	$errFile = [System.IO.Path]::GetTempFileName()
	# Let Copilot select an available model. Fixed model IDs can be retired,
	# which otherwise turns the generated message into an empty editor buffer.
	$result = (copilot -p $prompt -s --no-auto-update "--model=auto" 2>$errFile)
	$exit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"

	$errText = if (Test-Path $errFile) { (Get-Content $errFile -Raw -ErrorAction SilentlyContinue) } else { "" }
	Remove-Item $errFile -ErrorAction SilentlyContinue

	if ($exit -ne 0 -or -not $result) {
		$msg = if ($errText) { $errText.Trim() } else { "exit $exit, no output" }
		Write-Host "[warn] copilot: $msg" -ForegroundColor Yellow
		return $null
	}

	$text = ($result -join "`n").Trim()
	# Strip Co-authored-by trailers added by Copilot
	$text = ($text -replace '(?m)^\s*Co-authored-by:.*$', '').Trim()
	if ($text) { return $text }
	return $null
}

# ── Validate ────────────────────────────────────────────────────────────────

git rev-parse --is-inside-work-tree 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) {
	Write-Host "Not a git repository." -ForegroundColor Red
	Wait-AnyKey
	exit 1
}

if (-not (Ensure-Fzf)) { Wait-AnyKey; exit 1 }

Invoke-GitFileReview commit {
	# Verify something is still staged
	$staged = @(git diff --cached --name-only)
	if ($staged.Count -eq 0) {
		Write-Host "No files selected for commit." -ForegroundColor Yellow
		exit 0
	}

	Write-Host ""
	Write-Host "$($staged.Count) file(s) staged." -ForegroundColor Cyan

	# Generate the commit message.

	$aiMessage = if (-not $NoAI) { Get-AiCommitMessage } else { '' }
	if (-not $NoAI -and -not $aiMessage) {
		$aiMessage = ""
		Write-Host "[info] AI unavailable (install copilot CLI for auto-generation)." -ForegroundColor DarkGray
	}

	# Edit the commit message.

	$tempFile = [IO.Path]::GetTempFileName()

	Set-Content $tempFile $aiMessage -Encoding UTF8

	$editor = if ($IsLinux) { Get-TextEditor } elseif (Ensure-Micro) { 'micro' }
	if ($editor) {
		& $editor $tempFile
		if ($LASTEXITCODE) {
			Remove-Item -LiteralPath $tempFile -Force
			throw 'The editor failed. No commit was made.'
		}
	} else {
		# Fallback: show message and offer inline edit
		Write-Host ""
		Write-Host "Commit message:" -ForegroundColor Cyan
		Write-Host $aiMessage -ForegroundColor White
		Write-Host ""
		Write-Host "Press Enter to keep, or type a new message: " -ForegroundColor Cyan -NoNewline
		$userInput = [Console]::ReadLine()
		if ($userInput.Trim()) {
			Set-Content $tempFile $userInput.Trim() -Encoding UTF8
		} elseif (-not $aiMessage) {
			Write-Host "No message entered. Aborted." -ForegroundColor Red
			Remove-Item $tempFile -ErrorAction SilentlyContinue
			if (-not $IsLinux) { git reset HEAD 2>$null }
			exit 1
		}
	}

	$commitMessage = (Get-Content $tempFile -Raw -Encoding UTF8).Trim()

	Remove-Item $tempFile -ErrorAction SilentlyContinue

	if (-not $commitMessage) {
		Write-Host "Empty commit message. Aborted." -ForegroundColor Red
		if (-not $IsLinux) { git reset HEAD 2>$null }
		exit 1
	}

	# Show staged files and final message
	$stagedFiles = @(git -c core.quotepath=false diff --cached --name-status)
	$stagedParsed = Parse-StatusLines $stagedFiles
	$total = $stagedParsed.Count
	$shown = $stagedParsed | Select-Object -First 20

	Write-Host ""
	foreach ($f in $shown) {
		$color = switch ($f.Status) { 'A' { "Green" } 'D' { "Red" } 'M' { "DarkYellow" } default { "DarkGray" } }
		$display = if ($f.OldPath) { "$($f.OldPath) -> $($f.Path)" } else { $f.Path }
		Write-Host "  $($f.Status)  $display" -ForegroundColor $color
	}
	if ($total -gt 20) {
		Write-Host "  ... and $($total - 20) more" -ForegroundColor DarkGray
	}

	Write-Host ""
	Write-Host "Commit message:" -ForegroundColor Cyan
	Write-Host $commitMessage -ForegroundColor White
	Write-Host ""
	if (-not (Confirm-Action "Commit?")) {
		Write-Host "Aborted." -ForegroundColor DarkGray
		if (-not $IsLinux) { git reset HEAD 2>$null }
		exit 0
	}

	Write-Host ""
	git commit -m $commitMessage
	$commitExit = $LASTEXITCODE

	if ($commitExit -ne 0) {
		Write-Host "Commit failed." -ForegroundColor Red
		Wait-AnyKey
		exit 1
	}

	Write-Host "Committed." -ForegroundColor Green
}

# Offer to push the commit.

$pushBranch = git rev-parse --abbrev-ref HEAD 2>$null
if (-not $pushBranch -or $pushBranch -eq 'HEAD') { exit 0 }

$ErrorActionPreference = "Continue"
$pushRemote = git config --get "branch.$pushBranch.remote" 2>$null
$ErrorActionPreference = "Stop"
if (-not $pushRemote) { $pushRemote = "origin" }

Write-Host ""
$Host.UI.RawUI.FlushInputBuffer()
Write-Host "Push? [y/N] " -ForegroundColor Cyan -NoNewline
$pushKey = [Console]::ReadKey($true)
Write-Host $pushKey.KeyChar

if ($pushKey.KeyChar -match '^[Yy]$') {
	$ErrorActionPreference = "Continue"
	$aheadCommits = @(git log --format="%H" "${pushRemote}/${pushBranch}..HEAD" 2>$null)
	$ErrorActionPreference = "Stop"

	$doPush = $true
	if ($aheadCommits.Count -gt 1) {
		$doPush = Invoke-PushReview -Remote $pushRemote -Branch $pushBranch
	}

	if ($doPush) {
		Write-Host ""
		Write-Host "Pushing to $pushRemote/$pushBranch..." -ForegroundColor Cyan
		$ErrorActionPreference = "Continue"
		git push -u $pushRemote $pushBranch
		$pushExit = $LASTEXITCODE
		$ErrorActionPreference = "Stop"
		if ($pushExit -ne 0) {
			Write-Host "Push failed." -ForegroundColor Red
		} else {
			if ($pushRemote -eq 'origin') { Ensure-FetchRefspec $pushBranch }
			Write-Host "Pushed." -ForegroundColor Green
			Invoke-PrCreate
		}
	} else {
		Write-Host "Push skipped." -ForegroundColor DarkGray
	}
} else {
	Write-Host "Push skipped." -ForegroundColor DarkGray
}
