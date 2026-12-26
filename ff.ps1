#requires -Version 7
<#
.SYNOPSIS
	ff - tmux (psmux) session manager for remote-attachable agents.

	ff                          list sessions, pick (fzf or numeric), attach
	ff <name>                   attach to <name> (exact, else substring match)
	ff <dir>                    create-or-attach a session for <dir>, run the agent
	ff <name|dir> -Agent 'cmd'  launch a custom command inside tmux instead of claude

	Agent-agnostic; the default agent is claude, launched via the sibling cc.ps1
	(which keeps the -c/Remote-Control/Telegram-notify behaviour).

	Uses the REAL tmux/fzf exe paths on purpose: WinGet 'Links' entries are 0-byte
	symbolic links that do NOT resolve under an sshd session (CreateProcess fails
	with "No application is associated with the specified file for this operation").
#>
[CmdletBinding()]
param(
	[Parameter(Position = 0, ValueFromRemainingArguments = $true)]
	[string[]] $Target,

	[string] $Agent
)

$ErrorActionPreference = 'Stop'

# --- resolve real executables (WinGet Links symlinks break over sshd) ---
function Resolve-RealExe {
	param([string] $Name, [string[]] $Fallbacks = @())

	$cmd = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
	if ($cmd) {
		$src = $cmd.Source
		$item = Get-Item -LiteralPath $src -ErrorAction SilentlyContinue
		if ($item -and $item.LinkType -eq 'SymbolicLink' -and $item.Target) {
			$t = @($item.Target)[0]
			if (Test-Path -LiteralPath $t) { return $t }
		}
		if ($src -and (Test-Path -LiteralPath $src)) { return $src }
	}
	foreach ($f in $Fallbacks) { if (Test-Path -LiteralPath $f) { return $f } }
	return $null
}

$tmux = Resolve-RealExe -Name 'tmux' -Fallbacks @(
	'C:\Users\Anton.Zhelezniakou\AppData\Local\Microsoft\WinGet\Packages\marlocarlo.psmux_Microsoft.Winget.Source_8wekyb3d8bbwe\tmux.exe'
)
if (-not $tmux) { Write-Host 'tmux not found.'; return }

$fzf = Resolve-RealExe -Name 'fzf'

# --- helpers ---
function Test-Interactive {
	-not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected
}

function Get-Sessions {
	$out = & $tmux list-sessions -F '#{session_name}|#{session_windows}|#{?session_attached,attached,detached}' 2>$null
	if ($LASTEXITCODE -ne 0 -or -not $out) { return @() }
	$out | ForEach-Object {
		$p = $_ -split '\|'
		[pscustomobject]@{ Name = $p[0]; Windows = $p[1]; State = $p[2] }
	}
}

function ConvertTo-SessionName {
	param([string] $Raw)
	$n = $Raw -replace '[^a-zA-Z0-9_-]', '-'
	if ([string]::IsNullOrWhiteSpace($n)) { $n = 'agent' }
	return $n
}

function Connect-Session {
	param([string] $Name)
	if ($env:TMUX) { & $tmux switch-client -t $Name }
	else { & $tmux attach-session -t $Name }
}

function Select-Session {
	param([object[]] $Sessions)

	if ($Sessions.Count -eq 0) { Write-Host 'No tmux sessions.'; return $null }
	if ($Sessions.Count -eq 1) { return $Sessions[0].Name }

	$display = $Sessions | ForEach-Object { '{0}  [{1}w {2}]' -f $_.Name, $_.Windows, $_.State }

	if ($fzf -and (Test-Interactive)) {
		$sel = $display | & $fzf --height=40% --reverse --no-multi --header='tmux session:'
		if (-not $sel) { return $null }
		return ($sel -split '\s')[0]
	}

	for ($i = 0; $i -lt $display.Count; $i++) { '{0,2}. {1}' -f ($i + 1), $display[$i] }
	Write-Host ''
	$choice = Read-Host 'Select session number'
	$idx = 0
	if ([int]::TryParse($choice, [ref] $idx) -and $idx -ge 1 -and $idx -le $Sessions.Count) {
		return $Sessions[$idx - 1].Name
	}
	Write-Host 'Invalid selection.'
	return $null
}

function New-AgentSession {
	param([string] $Name, [string] $WorkDir)

	$cmd = $Agent
	if ([string]::IsNullOrWhiteSpace($cmd)) {
		# default agent: launch claude via the sibling cc.ps1.
		# forward slashes so the path survives Cygwin tmux's sh -c.
		$cc = (Join-Path $PSScriptRoot 'cc.ps1') -replace '\\', '/'
		$cmd = "pwsh -NoLogo -File $cc"
	}
	& $tmux new-session -d -s $Name -c $WorkDir $cmd | Out-Null
}

# --- main ---
$sessions = @(Get-Sessions)
$names = @($sessions | ForEach-Object { $_.Name })
$query = ($Target -join ' ').Trim()

# 1) no arg -> list & attach
if ([string]::IsNullOrWhiteSpace($query)) {
	$name = Select-Session -Sessions $sessions
	if ($name) { Connect-Session -Name $name }
	return
}

# 2) exact session name -> attach
if ($names -contains $query) {
	Connect-Session -Name $query
	return
}

# 3) directory -> create-or-attach by leaf name
if (Test-Path -LiteralPath $query -PathType Container) {
	$dir = (Resolve-Path -LiteralPath $query).Path
	$name = ConvertTo-SessionName (Split-Path -Leaf $dir)
	if (-not ($names -contains $name)) { New-AgentSession -Name $name -WorkDir $dir }
	Connect-Session -Name $name
	return
}

# 4) substring match on existing session names
$hits = @($sessions | Where-Object { $_.Name -like "*$query*" })
if ($hits.Count -eq 1) {
	Connect-Session -Name $hits[0].Name
	return
}
if ($hits.Count -gt 1) {
	$name = Select-Session -Sessions $hits
	if ($name) { Connect-Session -Name $name }
	return
}

# 5) nothing matched -> create a new named session in the current dir
$name = ConvertTo-SessionName $query
New-AgentSession -Name $name -WorkDir (Get-Location).Path
Connect-Session -Name $name
