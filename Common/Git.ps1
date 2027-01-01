# Git branch helpers.

# Get local branch names. The full ref names: `git branch` also lists a detached HEAD as
# "(HEAD detached at ...)", and refname:short gives heads/<name> when a tag has the same name.
function Get-LocalBranches {
	return @(git for-each-ref --format='%(refname)' refs/heads | ForEach-Object { $_ -replace '^refs/heads/', '' })
}

# Get the names of the branches checked out in another worktree (`git branch` marks them with +).
function Get-WorktreeBranches {
	return @(git for-each-ref --format='%(HEAD)%09%(worktreepath)%09%(refname)' refs/heads | ForEach-Object {
		$head, $path, $ref = $_ -split "`t", 3
		if ($path -and $head -ne '*') { $ref -replace '^refs/heads/', '' }
	})
}

# Find master or main from local branches.
function Get-BaseBranch {
	$local = Get-LocalBranches
	return $local | Where-Object { $_ -eq "master" -or $_ -eq "main" } | Select-Object -First 1
}

# The git operation in progress in a checkout, from the files of its Git folder, or $null.
function Get-PullOperation {
	param([string]$GitDir)
	foreach ($item in @(@('MERGE_HEAD', 'a merge'), @('CHERRY_PICK_HEAD', 'a cherry-pick'), @('REVERT_HEAD', 'a revert'), @('rebase-merge', 'a rebase'), @('rebase-apply', 'a rebase'), @('BISECT_LOG', 'a bisect'))) {
		if (Test-Path -LiteralPath (Join-Path $GitDir $item[0])) { return $item[1] }
	}
	$null
}

# Whether a checkout rebases or bisects the branch: its HEAD is then detached, and no checkout has the branch, but git
# would write the branch at the end.
function Get-PullBusyBranch {
	param([string]$CommonDir, [string]$Branch)
	$dirs = @($CommonDir) + @(Get-ChildItem -LiteralPath (Join-Path $CommonDir 'worktrees') -Directory -ErrorAction SilentlyContinue | ForEach-Object FullName)
	foreach ($dir in $dirs) {
		foreach ($name in 'rebase-merge', 'rebase-apply') {
			$file = Join-Path $dir "$name\head-name"
			if ((Test-Path -LiteralPath $file -PathType Leaf) -and (Get-Content -LiteralPath $file -Raw).Trim() -eq "refs/heads/$Branch") { return 'being rebased' }
		}
		$file = Join-Path $dir 'BISECT_START'
		if ((Test-Path -LiteralPath $file -PathType Leaf) -and (Get-Content -LiteralPath $file -Raw).Trim() -eq $Branch) { return 'being bisected' }
	}
	$null
}

# Parse `git diff --cached --name-status` (or similar) lines into objects.
function Parse-StatusLines([string[]]$Lines) {
	$result = @()
	foreach ($line in $Lines) {
		if ($line -match '^([MADRCT])\d*\t(.+?)(?:\t(.+))?$') {
			$status  = $Matches[1]
			$oldPath = $Matches[2]
			$newPath = $Matches[3]
			$result += [PSCustomObject]@{
				Status  = $status
				Path    = if ($newPath) { $newPath } else { $oldPath }
				OldPath = if ($newPath) { $oldPath } else { $null }
			}
		}
	}
	return $result | Sort-Object Path
}

# Build coloured, tab-separated fzf entries from parsed status objects.
# Format: <coloured display>\t<clean path>
function Build-FzfEntries($Parsed) {
	$esc   = [char]27
	$reset = "$esc[0m"
	return @($Parsed | ForEach-Object {
		$color = switch ($_.Status) {
			'M' { "$esc[33m" }
			'A' { "$esc[32m" }
			'D' { "$esc[31m" }
			'R' { "$esc[36m" }
			'C' { "$esc[36m" }
			default { "" }
		}
		$display = if ($_.OldPath) { "$($_.OldPath) -> $($_.Path)" } else { $_.Path }
		"${color}$($_.Status)${reset}   $display`t$($_.Path)"
	})
}

# Extract the clean file path from a tab-separated fzf output line.
function Extract-PathFromFzfLine([string]$Line) {
	$parts = $Line -split "`t"
	if ($parts.Count -ge 2) { return $parts[1] }
	$clean = $Line -replace '\e\[[0-9;]*m', ''
	$path  = ($clean -split '\s+', 2)[1].Trim()
	if ($path -match ' -> (.+)$') { return $Matches[1] }
	return $path
}

# commit and stash share the same selection, preview and discard operations.
function Select-GitFiles {
	param([string]$Operation)
	$repoRoot = Get-RepoRoot
	Set-Location -LiteralPath $repoRoot
	while ($true) {
		git add -A
		if ($LASTEXITCODE) { throw "Cannot stage changes." }
		$statusLines = @(git -c core.quotepath=false diff --cached --name-status)
		if ($LASTEXITCODE) { throw "Cannot list the staged changes." }
		if ($statusLines.Count -eq 0) {
			Write-Host "No changes to $Operation." -ForegroundColor Yellow
			exit 0
		}

		$parsed = @(Parse-StatusLines $statusLines)
		if ($parsed.Count -ne $statusLines.Count -or ($parsed | Where-Object { $_.Path.StartsWith('"') -or $_.OldPath -like '"*' })) {
			throw 'The menu cannot display all changes literally. Check git status.'
		}
		$fzfEntries = Build-FzfEntries $parsed

		$fzfArgs = @(
			'--multi', '--ansi', '--sync'
			'--style=minimal', '--height=80%', '--no-info', '--layout=reverse'
			'--pointer=>', '--gutter= ', '--marker=>'
			'--color=pointer:green,fg+:green:bold,bg+:-1'
			"--header=Space=toggle  -=none  +=all  Del=discard  Ctrl+R=reread  Ctrl+J=$Operation  Esc=cancel"
			'--header-first'
			"--delimiter=`t"
			'--with-nth=1'
			'--preview=git --literal-pathspecs -c core.quotepath=false diff --cached --color=always -- {2}'
			'--preview-window=right,60%,wrap'
			'--bind=start:select-all+hide-input'
			'--bind=space:toggle'
			'--bind=-:deselect-all'
			'--bind=+:select-all'
			'--bind=enter:ignore'
			'--bind=ctrl-j:accept'
			'--expect=del,ctrl-r'
		)
		$lines = $fzfEntries | fzf @fzfArgs

		if (-not $lines) {
			if ($LASTEXITCODE -notin 0, 1, 130) { throw 'The file menu failed.' }
			if (-not $IsLinux -and $Operation -eq 'stash') { git reset HEAD 2>$null }
			Write-Host "Cancelled." -ForegroundColor DarkGray
			exit 0
		}

		$keyUsed    = $lines[0].Trim()
		$selections = @($lines | Select-Object -Skip 1 | Where-Object { $_ })

		# Rebuild the preview from the working tree.
		if ($keyUsed -eq "ctrl-r") { continue }

		# Del — discard changes for highlighted file
		if ($keyUsed -eq "del") {
			if (-not $selections) { continue }
			$filePath = Extract-PathFromFzfLine $selections[0]
			$fileInfo = $parsed | Where-Object { $_.Path -ceq $filePath } | Select-Object -First 1
			if (-not $fileInfo) { continue }

			$statusLabel = switch ($fileInfo.Status) {
				'A' { "DELETE new file" }
				'D' { "RESTORE deleted file" }
				default { "DISCARD changes in" }
			}

			Write-Host ""
			if (-not (Confirm-Action "$statusLabel '$filePath'?")) { continue }

			switch ($fileInfo.Status) {
				'A' {
					git --literal-pathspecs rm --cached -- $filePath
					if ($LASTEXITCODE) { throw "Cannot unstage $filePath." }
					$fullPath = Join-Path $repoRoot $filePath
					if (Test-Path -LiteralPath $fullPath) { Remove-Item -LiteralPath $fullPath -Force }
					Write-Host "Deleted: $filePath" -ForegroundColor Green
				}
				default {
					$ErrorActionPreference = "Continue"
					git --literal-pathspecs checkout HEAD -- $filePath
					if ($LASTEXITCODE) { throw "Cannot restore $filePath." }
					$ErrorActionPreference = "Stop"
					Write-Host "Discarded: $filePath" -ForegroundColor Green
				}
			}
			Start-Sleep -Milliseconds 400
			continue
		}

		# Ctrl+J confirms the selection.
		break
	}

	# Unstage deselected files
	$selectedPaths = @($selections | ForEach-Object { Extract-PathFromFzfLine $_ })
	$toUnstage = foreach ($file in $parsed) {
		if ($selectedPaths -cnotcontains $file.Path) {
			$file.Path
			if ($file.Status -eq 'R') { $file.OldPath }
		}
	}

	foreach ($f in $toUnstage) {
		git --literal-pathspecs reset -q -- $f
		if ($LASTEXITCODE) { throw "Cannot unstage $f." }
	}
}

# Linux uses a temporary index for the menu, message and selected operation.
# Cancelling leaves the original index intact. After success, update only the
# selected paths in it. A rename has two paths and both must be updated.
function Invoke-GitFileReview {
	param([ValidateSet('commit', 'stash')][string]$Operation, [scriptblock]$Action)

	if ($IsLinux -and $UnattendedRun) {
		$changes = git status --porcelain
		if ($LASTEXITCODE) { throw 'Cannot read git status.' }
		if (-not $changes) { Write-Host "No changes to $Operation." -ForegroundColor Yellow; exit 0 }
		throw "Run $Operation in a terminal to select files."
	}
	if (-not $IsLinux) {
		Select-GitFiles $Operation
		& $Action
		return
	}

	$index = git rev-parse --path-format=absolute --git-path index
	if ($LASTEXITCODE -or -not $index) { throw 'Cannot locate the Git index.' }
	$unmerged = git ls-files --unmerged
	if ($LASTEXITCODE -or $unmerged) { throw 'Check git status and resolve conflicts before selecting files.' }
	$saved = $env:GIT_INDEX_FILE
	$temp = "$index.$([guid]::NewGuid().ToString('N'))"
	try {
		if ([IO.File]::Exists($index)) { [IO.File]::Copy($index, $temp) }
		$env:GIT_INDEX_FILE = $temp
		Select-GitFiles $Operation
		$paths = @(git -c core.quotepath=false diff --cached --no-renames --name-only)
		if ($LASTEXITCODE) { throw 'Cannot read the selection.' }
		if (-not $paths) { Write-Host 'No files selected.' -ForegroundColor Yellow; exit 0 }
		& $Action
	} finally {
		if ($null -ne $saved) { $env:GIT_INDEX_FILE = $saved }
		else { Remove-Item Env:GIT_INDEX_FILE -ErrorAction SilentlyContinue }
		[IO.File]::Delete($temp)
	}
	# A path list can exceed the command line limit of the system.
	try {
		[IO.File]::WriteAllText($temp, ($paths -join [char]0))
		git --literal-pathspecs reset -q HEAD "--pathspec-from-file=$temp" --pathspec-file-nul
		if ($LASTEXITCODE) { throw "The $Operation succeeded but the index needs a review. Check git status." }
	} finally {
		[IO.File]::Delete($temp)
	}
}
