$ErrorActionPreference = "Stop"

function Get-JsonPropertyValue {
	param(
		[Parameter(Mandatory)] $Object,
		[Parameter(Mandatory)][string[]] $Names
	)

	foreach ($name in $Names) {
		$property = $Object.PSObject.Properties[$name]
		if ($null -ne $property -and $null -ne $property.Value) {
			$value = [string]$property.Value
			if (-not [string]::IsNullOrWhiteSpace($value)) {
				return $value
			}
		}
	}

	return $null
}

function Get-ClaudeSessions {
	$json = & claude agents --json 2>$null

	if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($json)) {
		throw "Cannot read Claude Code sessions."
	}

	$result = @(ConvertFrom-Json -InputObject $json)

	if ($result.Count -eq 1 -and $result[0].PSObject.Properties['sessions']) {
		return @($result[0].sessions)
	}

	return @($result)
}

function Get-SessionId {
	param([Parameter(Mandatory)] $Session)
	Get-JsonPropertyValue $Session @('id', 'session_id', 'sessionId')
}

function Get-SessionName {
	param([Parameter(Mandatory)] $Session)
	Get-JsonPropertyValue $Session @('name', 'title', 'label')
}

function Get-SessionState {
	param([Parameter(Mandatory)] $Session)
	Get-JsonPropertyValue $Session @('state', 'status')
}

function Get-SessionPath {
	param([Parameter(Mandatory)] $Session)
	Get-JsonPropertyValue $Session @('cwd', 'path', 'projectPath', 'project_path')
}

function Show-SessionTable {
	param([Parameter(Mandatory)] [array] $Sessions)

	$rows = @()

	foreach ($session in $Sessions) {
		$rows += [pscustomobject]@{
			Id = Get-SessionId $session
			Name = Get-SessionName $session
			State = Get-SessionState $session
			Path = Get-SessionPath $session
		}
	}

	$rows | Format-Table -AutoSize
}

function Start-ClaudeLikeCc {
	param([string] $TargetPath)

	if (-not [string]::IsNullOrWhiteSpace($TargetPath)) {
		$resolved = Resolve-Path -LiteralPath $TargetPath
		Set-Location -LiteralPath $resolved.Path
	}

	$path = (Get-Location).Path
	$name = Split-Path -Leaf $path
	$name = $name -replace '[^a-zA-Z0-9_.-]', '-'

	if ([string]::IsNullOrWhiteSpace($name)) {
		$name = "claude"
	}

	$encoded = $path -replace '[^a-zA-Z0-9]', '-'
	$sessionDir = Join-Path $env:USERPROFILE ".claude\projects\$encoded"
	$hasSession = (Test-Path -LiteralPath $sessionDir) -and
		((Get-ChildItem -LiteralPath $sessionDir -Filter *.jsonl -File -ErrorAction SilentlyContinue).Count -gt 0)

	$continue = @(if ($hasSession) { '-c' })

	$rcLog = Join-Path $env:TEMP ("dd-rc-{0}.log" -f [guid]::NewGuid().ToString('N'))

	Get-ChildItem -Path $env:TEMP -Filter 'dd-rc-*.log' -File -ErrorAction SilentlyContinue |
		Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-1) } |
		Remove-Item -Force -ErrorAction SilentlyContinue

	$watcher = Join-Path $PSScriptRoot "tg-rc-watch.ps1"
	if (Test-Path -LiteralPath $watcher) {
		Start-Process -FilePath "pwsh" -WindowStyle Hidden -ErrorAction SilentlyContinue -ArgumentList @(
			'-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $watcher,
			'-LogPath', $rcLog, '-Name', $name, '-Path', $path
		)
	}

	claude @continue -n $name --remote-control --debug-file $rcLog
}

function Attach-ClaudeSession {
	param([Parameter(Mandatory)][string] $Query)

	$sessions = @(Get-ClaudeSessions | Where-Object { Get-SessionId $_ })

	if ($sessions.Count -eq 0) {
		Write-Host "No attachable Claude Code sessions."
		return
	}

	$matches = @($sessions | Where-Object {
		$id = Get-SessionId $_
		$name = Get-SessionName $_
		$id -ieq $Query -or ($name -and $name -ieq $Query)
	})

	if ($matches.Count -eq 0) {
		$matches = @($sessions | Where-Object {
			$id = Get-SessionId $_
			$name = Get-SessionName $_
			$id -like "$Query*" -or ($name -and $name -like "$Query*")
		})
	}

	if ($matches.Count -eq 0) {
		$matches = @($sessions | Where-Object {
			$id = Get-SessionId $_
			$name = Get-SessionName $_
			$id -like "*$Query*" -or ($name -and $name -like "*$Query*")
		})
	}

	if ($matches.Count -eq 0) {
		Write-Host "No Claude Code session matches: $Query"
		Write-Host ""
		Show-SessionTable $sessions
		return
	}

	if ($matches.Count -eq 1) {
		$id = Get-SessionId $matches[0]
		& claude attach $id
		return
	}

	Write-Host "Multiple sessions match: $Query"
	Write-Host ""

	for ($i = 0; $i -lt $matches.Count; $i++) {
		$session = $matches[$i]
		$id = Get-SessionId $session
		$name = Get-SessionName $session
		$state = Get-SessionState $session
		$path = Get-SessionPath $session

		if ([string]::IsNullOrWhiteSpace($name)) { $name = "<no name>" }
		if ([string]::IsNullOrWhiteSpace($state)) { $state = "-" }
		if ([string]::IsNullOrWhiteSpace($path)) { $path = "-" }

		"{0,2}. {1,-18} {2,-12} {3}  {4}" -f ($i + 1), $id, $state, $name, $path
	}

	Write-Host ""
	$choice = Read-Host "Select session number"
	$index = 0

	if (-not [int]::TryParse($choice, [ref] $index) -or $index -lt 1 -or $index -gt $matches.Count) {
		Write-Host "Invalid selection."
		return
	}

	$id = Get-SessionId $matches[$index - 1]
	& claude attach $id
}

$commandArgs = @($args)

if ($commandArgs.Count -eq 0) {
	claude agents
	return
}

if ($commandArgs[0] -in @('-h', '--help', '/?')) {
	@'
Usage:
  dd
      Show Claude Code Agent View.

  dd <session-name-or-id>
      Attach to a Claude Code session by exact, prefix, or substring match.

  dd .
  dd <existing-path>
      Launch Claude in that directory using the old cc.ps1 behavior.

  dd -start
  dd -start <path>
      Force old cc.ps1 launch behavior for the current directory or a path.
'@
	return
}

if ($commandArgs[0] -in @('-start', '--start', '-launch', '--launch')) {
	$targetPath = if ($commandArgs.Count -gt 1) { $commandArgs[1] } else { $null }
	Start-ClaudeLikeCc $targetPath
	return
}

$query = ($commandArgs -join ' ').Trim()

if ($commandArgs.Count -eq 1) {
	$singleArg = $commandArgs[0]
	$isExplicitPath = $singleArg -in @('.', '..') -or
		$singleArg.Contains('\') -or
		$singleArg.Contains('/') -or
		[System.IO.Path]::IsPathRooted($singleArg)

	if ($isExplicitPath -and (Test-Path -LiteralPath $singleArg -PathType Container)) {
		Start-ClaudeLikeCc $singleArg
		return
	}
}

Attach-ClaudeSession $query
