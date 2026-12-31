param(
	[string]$WorkDir,
	[string]$Action,
	[switch]$NoAI,
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = "Stop"
if ($Help) {
	@'
stash [list|apply] [-WorkDir <folder>] [-NoAI]
Select files to stash, or browse and apply saved changes. Use Ctrl+J to accept.
Linux preserves the staging of unselected files. Esc cancels the menu.
-NoAI skips the Copilot suggestion.
'@
	exit 0
}
. (Join-Path $PSScriptRoot "Common\common.ps1")
$UnattendedRun = [Console]::IsInputRedirected

$WorkDir, $Action = Resolve-WorkDirArg $WorkDir $Action
if ($WorkDir) { Set-Location -LiteralPath $WorkDir }

git rev-parse --is-inside-work-tree 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) {
	Write-Host "Error: not a git repository." -ForegroundColor Red
	Wait-AnyKey
	exit 1
}

if ($Action -and $Action -notin 'list', 'apply') { throw 'Use stash, stash list or stash apply.' }
if (-not (Ensure-Fzf)) { Wait-AnyKey; exit 1 }

# ── APPLY / LIST mode ────────────────────────────────────────────────────────

if ($Action -eq 'apply' -or $Action -eq 'list') {

	$esc_   = [char]27
	$yellow = "$esc_[33m"
	$green  = "$esc_[32m"
	$red    = "$esc_[31m"
	$reset  = "$esc_[0m"

	function Get-Stashes {
		$ErrorActionPreference = "Continue"
		$raw = git stash list --format="%gd|%s" 2>$null
		$ErrorActionPreference = "Stop"
		if (-not $raw) { return @() }
		$i = 0
		return @($raw | ForEach-Object {
			$parts = $_ -split '\|', 2
			[PSCustomObject]@{
				Index   = $i++
				Ref     = $parts[0].Trim()
				Message = $parts[1].Trim()
				Name    = $parts[1].Trim() -replace '^On [^:]+:\s*', ''
			}
		})
	}

	# Show files changed in a stash with diff preview. Esc returns $false, any other exit $true.
	function Show-StashFiles {
		param([PSCustomObject]$Stash)

		$ErrorActionPreference = "Continue"
		$nameStatus = git -c core.quotepath=false stash show --no-renames --name-status $Stash.Ref 2>$null
		$ErrorActionPreference = "Stop"

		if (-not $nameStatus) {
			Write-Host "No file info for '$($Stash.Ref)'." -ForegroundColor Yellow
			Start-Sleep -Milliseconds 800
			return $false
		}

		# Field layout: {1}=coloured display  {2}=plain path  {3}=stash ref
		# Ref goes into field 3 so fzf substitutes it via placeholder — never embedded raw in the preview string.
		$ref = $Stash.Ref
		$entries = $nameStatus | ForEach-Object {
			if ($_ -match '^([MADRCT])\s+(.+)$') {
				$st  = $Matches[1]; $path = $Matches[2]
				$col = switch ($st) {
					'M' { $yellow } 'A' { $green } 'D' { $red } default { $reset }
				}
				"${col}${st}${reset}   ${path}`t${path}`t${ref}"
			}
		} | Where-Object { $_ }

		$null = $entries | fzf `
			--style=minimal --no-input --disabled --height=60% --no-info --layout=reverse `
			--ansi `
			--pointer=">" --gutter=" " `
			--color="pointer:green,fg+:green:bold,bg+:-1" `
			"--delimiter=`t" '--with-nth=1' `
			'--preview=git --literal-pathspecs -c core.quotepath=false diff --color=always {3}^1 {3} -- {2}' `
			'--preview-window=right,60%,wrap' `
			"--header=Files in '$($Stash.Name)'  (Esc=back to list):" `
			'--header-first'

		return $false  # always returns to stash list
	}

	while ($true) {
		$stashes = Get-Stashes

		if ($stashes.Count -eq 0) {
			Write-Host "No stashes found." -ForegroundColor Yellow
			Wait-AnyKey
			exit 0
		}

		$menuEntries = $stashes | ForEach-Object { "$($_.Name)`t$($_.Ref)" }

		$lines = $menuEntries | fzf `
			--style=minimal --no-input --disabled --height=40% --no-info --layout=reverse `
			--pointer=">" --gutter=" " `
			--color="pointer:green,fg+:green:bold,bg+:-1" `
			"--delimiter=`t" '--with-nth=1' `
			'--preview=git -c core.quotepath=false stash show --color=always --stat {2}' `
			'--preview-window=right,60%,wrap' `
			"--header=Select stash (Enter=inspect files, Ctrl+J=apply, Del=drop, Esc=quit):" `
			--header-first `
			--expect="del,esc,ctrl-j"

		if (-not $lines) { exit 0 }

		$keyUsed = $lines[0].Trim()
		$rawLine = if ($lines.Count -gt 1) { $lines[1].Trim() } else { "" }

		if ($keyUsed -eq "esc" -or -not $rawLine) { exit 0 }

		$selectedRef = ($rawLine -split "`t")[-1]
		$stash = $stashes | Where-Object { $_.Ref -ceq $selectedRef } | Select-Object -First 1
		if (-not $stash) { continue }

		if ($keyUsed -eq "del") {
			if (Confirm-Action "Drop '$($stash.Name)'?") {
				$ErrorActionPreference = "Continue"
				git stash drop $stash.Ref
				$ErrorActionPreference = "Stop"
				Write-Host "Dropped '$($stash.Name)'." -ForegroundColor Green
				Start-Sleep -Milliseconds 600
			}
			continue
		}

		# Enter — drill into file list
		if (-not $keyUsed) {
			$null = Show-StashFiles -Stash $stash
			continue
		}

		# Ctrl+Enter (ctrl-j) — apply
		if ($keyUsed -eq "ctrl-j") {
			if (-not (Confirm-Action "Apply '$($stash.Name)'?")) { continue }

			$ErrorActionPreference = "Continue"
			$dirtyBefore     = git status --porcelain --ignored=no 2>$null
			$ErrorActionPreference = "Stop"
			$hadLocalChanges = ($dirtyBefore | Where-Object { $_ -ne "" }).Count -gt 0

			$ErrorActionPreference = "Continue"
			git stash apply $stash.Ref
			$applyExit = $LASTEXITCODE
			$ErrorActionPreference = "Stop"

			if ($applyExit -ne 0) {
				$conflictsScript = Join-Path $PSScriptRoot "conflicts.ps1"
				& $conflictsScript -Mode stash -StashRef $stash.Ref
				continue
			}

			Write-Host ""
			if ($hadLocalChanges) {
				Write-Host "[warn] You had local changes before applying the stash." -ForegroundColor Yellow
				Write-Host "       Review the result carefully - changes have been merged." -ForegroundColor Yellow
				Wait-AnyKey
			} else {
				$commitMsg = "Applying stash: $($stash.Name)"
				if (Confirm-Action "Commit applied changes?") {
					git add .
					git commit -m $commitMsg
					if ($LASTEXITCODE -eq 0) {
						Write-Host "Committed: $commitMsg" -ForegroundColor Green
					} else {
						Write-Host "Commit failed." -ForegroundColor Red
					}
					Wait-AnyKey
				}
			}
		}
	}

	exit 0
}

# ── CREATE STASH mode ─────────────────────────────────────────────────────────

function Get-AiStashLabel {
	if (-not (Get-Command copilot -ErrorAction SilentlyContinue)) { return $null }

	$diff = (git diff --cached) -join "`n"
	if ($diff.Length -gt 8000) { $diff = $diff.Substring(0, 8000) + "`n...(truncated)" }
	if (-not $diff) { return $null }

	$prompt = @"
Write a stash label for this diff. Maximum 4 words, lowercase, no punctuation.
Describe WHAT was changed, not that it is a stash. Be specific to the actual changes.
Examples: "fix push review fzf", "improve stash create flow", "add worktree alias support".
Output ONLY the raw label. Nothing else.

$diff
"@

	$ErrorActionPreference = "Continue"
	$errFile = [System.IO.Path]::GetTempFileName()
	$result  = (copilot -p $prompt -s --no-auto-update --effort medium "--model=gpt-5.4-mini" 2>$errFile)
	$exit    = $LASTEXITCODE
	$ErrorActionPreference = "Stop"

	$errText = if (Test-Path $errFile) { (Get-Content $errFile -Raw -ErrorAction SilentlyContinue) } else { "" }
	Remove-Item $errFile -ErrorAction SilentlyContinue

	if ($exit -ne 0 -or -not $result) {
		$msg = if ($errText) { $errText.Trim() } else { "exit $exit, no output" }
		Write-Host "[warn] copilot: $msg" -ForegroundColor Yellow
		return $null
	}

	$text  = ($result -join " ").Trim() -replace '["""''`]', '' -replace '\s+', ' '
	$words = ($text -split '\s+') | Select-Object -First 4
	return ($words -join ' ').ToLower()
}

Invoke-GitFileReview stash {
	# Generate a stash label.

	Write-Host ""
	$label = if (-not $NoAI) {
		Write-Host "Generating stash label..." -ForegroundColor DarkGray
		Get-AiStashLabel
	}
	if (-not $label) { $label = "wip" }

	Write-Host "Stash label: " -ForegroundColor Cyan -NoNewline
	Write-Host $label -ForegroundColor White
	Write-Host "Edit label (Enter=keep, Esc=cancel): " -ForegroundColor DarkGray -NoNewline

	$sb = [System.Text.StringBuilder]::new()
	$cancelled = $false
	while ($true) {
		$ki = [Console]::ReadKey($true)
		if ($ki.Key -eq 'Escape') { $cancelled = $true; break }
		if ($ki.Key -eq 'Enter')  { Write-Host ""; break }
		if ($ki.Key -eq 'Backspace') {
			if ($sb.Length -gt 0) {
				$sb.Remove($sb.Length - 1, 1) | Out-Null
				Write-Host "`b `b" -NoNewline
			}
			continue
		}
		if ($ki.KeyChar -ne [char]0) {
			$sb.Append($ki.KeyChar) | Out-Null
			Write-Host $ki.KeyChar -NoNewline
		}
	}

	if ($cancelled) {
		Write-Host ""
		Write-Host "Cancelled." -ForegroundColor DarkGray
		if (-not $IsLinux) { git reset HEAD 2>$null }
		exit 0
	}

	$userInput = $sb.ToString()
	if ($userInput.Trim()) { $label = $userInput.Trim() }

	# Stash the selected files.

	Write-Host ""
	$ErrorActionPreference = "Continue"
	git stash push --staged -m $label
	$stashExit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"

	if ($stashExit -ne 0) {
		Write-Host "Stash failed." -ForegroundColor Red
		Wait-AnyKey
		exit 1
	}

	Write-Host "Stashed: $label" -ForegroundColor Green
}
