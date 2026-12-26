$ErrorActionPreference = "Stop"

$vscode = "C:\Program Files\Microsoft VS Code\bin\code.cmd"

if (-not (Test-Path $vscode)) {
	Write-Host "VS Code not found at: $vscode" -ForegroundColor Red
	Read-Host "Press Enter to exit"
	exit 1
}

# ── Locate git repo root ──────────────────────────────────────────────────────

$ErrorActionPreference = "Continue"
$repoRoot = (git rev-parse --show-toplevel 2>$null)
$gitExit  = $LASTEXITCODE
$ErrorActionPreference = "Stop"

if ($gitExit -ne 0 -or -not $repoRoot) {
	& $vscode -n (Get-Location).Path
	exit 0
}

$repoRoot = $repoRoot.Trim() -replace '/', '\'

# ── Find *.code-workspace files in repo root (non-recursive) ─────────────────

$workspaceFiles = @(Get-ChildItem -Path $repoRoot -Filter "*.code-workspace" -File -ErrorAction SilentlyContinue)

# ── No workspace files: offer to create ──────────────────────────────────────

if ($workspaceFiles.Count -eq 0) {
	Write-Host "No .code-workspace file found in: $repoRoot" -ForegroundColor Yellow
	Write-Host ""
	Write-Host "Name [main] " -ForegroundColor Cyan -NoNewline
	Write-Host "(Enter=keep default, Esc=open folder instead): " -ForegroundColor DarkGray -NoNewline

	$sb         = [System.Text.StringBuilder]::new()
	$openFolder = $false

	while ($true) {
		$ki = [Console]::ReadKey($true)
		if ($ki.Key -eq 'Escape') { $openFolder = $true; break }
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

	if ($openFolder) {
		Write-Host ""
		& $vscode -n $repoRoot
		exit 0
	}

	$name = $sb.ToString().Trim() -replace '\.code-workspace$', ''
	if (-not $name) { $name = "main" }

	$filePath   = Join-Path $repoRoot "$name.code-workspace"
	$repoName   = Split-Path $repoRoot -Leaf
	$content  = "{`r`n`t`"folders`": [`r`n`t`t{`r`n`t`t`t`"path`": `".`"`r`n`t`t}`r`n`t],`r`n`t`"settings`": {`r`n`t`t`"window.title`": `"$repoName`"`r`n`t}`r`n}`r`n"
	[System.IO.File]::WriteAllText($filePath, $content, (New-Object System.Text.UTF8Encoding $false))

	Write-Host "Created: $filePath" -ForegroundColor Green
	& $vscode -n $filePath
	exit 0
}

# ── Exactly one workspace file ────────────────────────────────────────────────

if ($workspaceFiles.Count -eq 1) {
	& $vscode -n $workspaceFiles[0].FullName
	exit 0
}

# ── Multiple workspace files: fzf picker ─────────────────────────────────────

if (-not (Get-Command fzf -ErrorAction SilentlyContinue)) {
	Write-Host "Multiple workspaces found but fzf is not installed:" -ForegroundColor Yellow
	Write-Host ""
	for ($i = 0; $i -lt $workspaceFiles.Count; $i++) {
		Write-Host "  [$($i + 1)] $($workspaceFiles[$i].Name)"
	}
	Write-Host ""
	$choice = (Read-Host "Enter number").Trim()
	$idx    = [int]$choice - 1
	if ($idx -ge 0 -and $idx -lt $workspaceFiles.Count) {
		& $vscode -n $workspaceFiles[$idx].FullName
	}
	exit 0
}

$entries = $workspaceFiles | ForEach-Object { "$($_.Name)`t$($_.FullName)" }

$selected = $entries | fzf `
	--style=minimal --height=50% --no-info --layout=reverse `
	--pointer=">" --gutter=" " `
	--color="pointer:green,fg+:green:bold,bg+:-1" `
	"--delimiter=`t" '--with-nth=1' `
	'--preview=type "{2}"' `
	'--preview-window=right,60%,wrap' `
	"--header=Select workspace (Enter=open, Esc=cancel):" `
	--header-first

if (-not $selected) {
	Write-Host "Cancelled." -ForegroundColor DarkGray
	exit 0
}

$selectedFile = ($selected -split "`t", 2)[1].Trim()
& $vscode -n $selectedFile
