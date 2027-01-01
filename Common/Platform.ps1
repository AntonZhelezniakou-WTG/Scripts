# The parts of the scripts that differ between Windows and Linux under WSL. In WSL the scripts run in the PowerShell of
# Linux, in a tab of Windows Terminal or of Rex: Windows holds the terminal, the browser, and the sign-in of the edi
# CLI, and Linux holds the repositories and the agents. common.ps1 loads this file. A library that also runs without
# common.ps1 loads it itself: it loads nothing and does nothing at its load.

# ---- The start ----
# At the first use of a cmdlet of a module that is not loaded, PowerShell looks for a program of this name in all folders
# of PATH, and only then loads the module. In WSL, PATH has the folders of Windows too, and each such search takes 1 to 4
# seconds. Import-Module is in the core and needs no search: the scripts that run as processes load the two modules that
# they use at their start.

# ---- Folders and locks ----

# The folder for the data of the scripts and of rboard on this computer: %LOCALAPPDATA%, or in Linux $XDG_STATE_HOME or
# ~/.local/state. rboard uses the same rule.
function Get-LocalDataFolder {
	if ($env:LOCALAPPDATA) { return $env:LOCALAPPDATA }
	if ($IsLinux) { return $(if ($env:XDG_STATE_HOME) { $env:XDG_STATE_HOME } else { Join-Path $HOME '.local/state' }) }
	[Environment]::GetFolderPath('LocalApplicationData')
}

# The name of a mutex that the processes of the user share. In Linux, "Local\" is the session of one terminal (setsid),
# so two tabs would not share it: "Global\" is the name for all of them. .NET makes a file of the name there: a slash
# cannot be in it, and a long name does not fit, so the name of such a lock is its hash.
function Get-SharedLockName {
	param([Parameter(Mandatory)][string]$Name)
	if (-not $IsLinux) { return "Local\$Name" }
	if ($Name -match '[/\\]' -or $Name.Length -gt 100) {
		$Name = 'Scripts.' + [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Name))).ToLowerInvariant()
	}
	"Global\$Name"
}

# Whether a process still is the one that recorded its start time (Ticks, in UTC): another process can get its ID later.
# Linux counts the start from its own start, so two readers can see times that differ by some milliseconds.
function Test-ProcessStart {
	param([object]$Process, [long]$Ticks)
	$started = try { $Process.StartTime.ToUniversalTime().Ticks } catch { return $false }
	[Math]::Abs($started - $Ticks) -le $(if ($IsLinux) { [timespan]::TicksPerSecond } else { 0 })
}

# ---- The programs of Windows in WSL ----

# Whether this is Linux under WSL. Without it, a Linux computer has no programs of Windows: edi is a program of Linux.
function Test-WslSystem {
	$IsLinux -and [IO.File]::Exists('/usr/bin/wslpath')
}

# The path of a file for a program of Windows: \\wsl.localhost\<distribution>\... for a file of Linux.
function ConvertTo-WindowsPath {
	param([Parameter(Mandatory)][string]$Path)
	if (-not (Test-WslSystem)) { return $Path }
	$result = & /usr/bin/wslpath -w $Path
	if ($LASTEXITCODE -or -not $result) { throw "wslpath gave no path of Windows for $Path." }
	[string]$result
}

# The path in WSL of a file of Windows: /mnt/c/... for C:\...
function ConvertTo-LinuxPath {
	param([Parameter(Mandatory)][string]$Path)
	if (-not (Test-WslSystem)) { return $Path }
	$result = & /usr/bin/wslpath -u $Path
	if ($LASTEXITCODE -or -not $result) { throw "wslpath gave no path of Linux for $Path." }
	[string]$result
}

# PowerShell of Windows, or $null: it does the parts that only a process of Windows can do (Common\TerminalTabBridge.ps1,
# Common\EdiTokenBridge.ps1, and Common\CrikeyBridge.ps1). The tests replace this function.
function Get-WindowsPwsh {
	Get-Command pwsh.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty Source
}

# The folder %LOCALAPPDATA% of the user in Windows, or $null. In WSL, it comes from the place of wt.exe, which is in
# Microsoft\WindowsApps of this folder.
function Get-WindowsLocalDataFolder {
	if (-not $IsLinux) { return $env:LOCALAPPDATA }
	$program = Get-Command wt.exe -CommandType Application -ErrorAction SilentlyContinue | Where-Object { $_.Source -match '/Microsoft/WindowsApps/wt\.exe$' } | Select-Object -First 1
	if ($program) { $program.Source -replace '/Microsoft/WindowsApps/wt\.exe$' }
}

# The command line of a PowerShell in a tab or a pane of the Terminal (Get-TerminalProgram), without the arguments of
# PowerShell: its path, or in WSL wsl.exe, which starts it in this distribution and in Directory. There, bash starts it
# as a login shell (Common/wsl-pane.sh): a program that wsl.exe starts itself has no PATH of the profile, and would not
# find the agents. A Rex server in Linux starts that bash itself. The values have no escaped ";": ConvertTo-WtArg does
# this.
function Get-PaneShell {
	param([string]$Pwsh = (Get-Process -Id $PID).Path, [string]$Directory, [string]$Terminal)
	if (-not $IsLinux) { return @($Pwsh) }
	$login = @('/bin/bash', '-l', (Join-Path $PSScriptRoot 'wsl-pane.sh'))
	if ($Terminal -and (Test-RexProgram $Terminal) -and (Test-RexOwnSystem $Terminal)) { return $login }
	if (-not $env:WSL_DISTRO_NAME) { throw 'A pane of a terminal of Windows needs WSL: WSL_DISTRO_NAME is not set.' }
	@('wsl.exe', '--distribution', $env:WSL_DISTRO_NAME, '--cd', $(if ($Directory) { $Directory } else { '/' }), '--exec') + $login
}

# The option of wt for the folder of a tab or a pane. In WSL, wsl.exe --cd of Get-PaneShell gives the folder: Windows
# does not know the paths of Linux.
function Get-PaneDirectoryOption {
	param([string]$Directory)
	if ($IsLinux -or -not $Directory) { return @() }
	@('--startingDirectory', $Directory.Replace(';', '\;'))
}

# ---- Folders of the work ----

# The folder that holds the folders of the jobs (ediProd.WIs), the copies of pull requests (GitHub.PRs), and Tasks: the
# temp folder. Windows keeps it, but /tmp of WSL is in memory, and a restart of WSL would delete the works: in Linux, the
# folder is Scripts in the folder of the local data. SCRIPTS_DATA gives another one there, such as for a test.
function Get-WorkDataFolder {
	if (-not $IsLinux) { return [IO.Path]::GetTempPath() }
	if ($env:SCRIPTS_DATA) { return $env:SCRIPTS_DATA }
	Join-Path (Get-LocalDataFolder) 'Scripts'
}

# The Downloads folder of the user for the documents that go to ediProd, or for the user: C:\Downloads, when it exists, or
# Downloads in the home folder.
function Get-DownloadsFolder {
	$shared = if ($IsLinux) { '/mnt/c/Downloads' } else { 'C:\Downloads' }
	if (Test-Path -LiteralPath $shared -PathType Container) { $shared } else { Join-Path $HOME 'Downloads' }
}

# The file with the base folders of the repositories and the worktrees: Paths.json, or Paths.linux.json in Linux.
# SCRIPTS_PATHS gives another file in Linux, for a computer with other folders.
function Get-PathsConfigFile {
	if ($IsLinux -and $env:SCRIPTS_PATHS) { return $env:SCRIPTS_PATHS }
	Join-Path (Split-Path -Parent $PSScriptRoot) "Configuration\$(if ($IsLinux) { 'Paths.linux.json' } else { 'Paths.json' })"
}

# The text of a prompt or of a step for the agents. The texts have the paths of Windows; in Linux, a path in a code span
# gets forward slashes, and C:\git becomes githubBase of Configuration\Paths.linux.json. A code span that is no path, such
# as a regular expression, stays.
function ConvertTo-PlatformText {
	param([string]$Text)
	if (-not $IsLinux -or -not $Text -or -not $Text.Contains('\')) { return $Text }
	if (-not $script:platformBase) {
		$config = try { [IO.File]::ReadAllText((Get-PathsConfigFile)) | ConvertFrom-Json } catch { $null }
		$script:platformBase = if ($config.githubBase) { ([string]$config.githubBase).TrimEnd('/') } else { '/mnt/work' }
	}
	$base = $script:platformBase
	[regex]::Replace($Text, '(?<ticks>`+)(?<code>[^`]+)\k<ticks>', {
		param($match)
		$code = $match.Groups['code'].Value
		$code = [regex]::Replace($code, '(?i)\bC:\\git(?=\\|$)([^\s<>"'']*)', { param($path) $base + $path.Groups[1].Value.Replace('\', '/') })
		$code = $code -replace '^python(?= )', 'python3'
		# A relative path: names of letters, digits, and the marks of a template or a wildcard, with single backslashes.
		if ($code -match '^[\p{L}\p{N}_.{}<>*\-]+(?:\\[\p{L}\p{N}_.{}<>*\- ]+)*\\?$') { $code = $code.Replace('\', '/') }
		$match.Groups['ticks'].Value + $code + $match.Groups['ticks'].Value
	})
}

# A value in single quotes for a command that a prompt gives to an agent: the agents run it in PowerShell in Windows, and
# in bash in Linux.
function ConvertTo-AgentQuoted {
	param([string]$Text)
	"'" + $Text.Replace("'", $(if ($IsLinux) { "'\''" } else { "''" })) + "'"
}

# ---- Programs ----

# The PowerShell for a program that is not a child of this process, such as a hook of an agent. In Linux, pwsh on PATH
# can be a script that prepares the environment of the program: the program itself would not start without it.
function Get-PwshCommand {
	if ($IsLinux) {
		$command = Get-Command pwsh -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
		if ($command) { return $command.Source }
	}
	(Get-Process -Id $PID).Path
}

# The characters that no file name of Windows can have, also in Linux: programs of Windows open the files of WSL too.
function Get-InvalidNameChars {
	if (-not $IsLinux) { return [IO.Path]::GetInvalidFileNameChars() }
	[char[]](@(0..31) + @([int[]][char[]]'"<>|:*?\/'))
}

# The console editor for a text that you write: micro, or in Linux also nano, or $null.
function Get-TextEditor {
	foreach ($name in @('micro') + @(if ($IsLinux) { 'nano' })) { if (Get-Command $name -ErrorAction SilentlyContinue) { return $name } }
}

# Starts a PowerShell script without a window and without output, and returns its process with the exit code. The script
# goes on when the tab of this process closes: in Linux, it runs in a session of its own (setsid).
function Start-HiddenPwsh {
	param([Parameter(Mandatory)][string]$Pwsh, [Parameter(Mandatory)][string]$Script, [string[]]$Arguments)
	$all = @('-NoProfile', '-NonInteractive', '-File', $Script) + @($Arguments)
	if (-not $IsLinux) {
		$process = Start-Process $Pwsh -ArgumentList @($all | ForEach-Object { if ($_ -match '\s') { "`"$_`"" } else { $_ } }) -WindowStyle Hidden -PassThru
		# Without the handle, the process object can lose the exit code when the process ends.
		$null = $process.Handle
		return $process
	}
	$info = [System.Diagnostics.ProcessStartInfo]::new('/bin/sh')
	foreach ($argument in @('-c', 'exec setsid --wait "$0" "$@" </dev/null >/dev/null 2>&1', $Pwsh) + $all) { $info.ArgumentList.Add($argument) }
	$info.UseShellExecute = $false
	[System.Diagnostics.Process]::Start($info)
}

# The command lines of the processes of this computer, such as to find the session of an agent that runs.
function Get-ProcessCommandLines {
	if (-not $IsLinux) {
		return @(try { Get-CimInstance -ClassName Win32_Process -Property CommandLine -ErrorAction Stop | ForEach-Object { $_.CommandLine } | Where-Object { $_ } } catch { })
	}
	@(foreach ($folder in [IO.Directory]::EnumerateDirectories('/proc')) {
		if ($folder -notmatch '/\d+$') { continue }
		# A process can end meanwhile, or belong to another user.
		$text = try { [IO.File]::ReadAllText("$folder/cmdline") } catch { $null }
		if ($text) { $text.Replace([char]0, ' ').Trim() }
	})
}

# ---- The desktop ----

# Opens a link in the browser of the user, or a file in its program. In WSL, both open in Windows: BROWSER or wsl-browser
# for a link, and explorer.exe for a file.
function Open-UserItem {
	param([Parameter(Mandatory)][string]$Item)
	if (-not $IsLinux) { Start-Process -FilePath $Item; return }
	$program = $null
	if ($Item -match '^https?://') {
		# One at a time: the search for a missing program reads all folders of Windows on PATH.
		foreach ($name in @($env:BROWSER, 'wsl-browser', 'xdg-open' | Where-Object { $_ })) {
			$program = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
			if ($program) { break }
		}
	} else {
		$program = Get-Command explorer.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
		$Item = ConvertTo-WindowsPath $Item
	}
	if (-not $program) { throw "no program opens $Item" }
	$info = [System.Diagnostics.ProcessStartInfo]::new('/bin/sh')
	foreach ($argument in '-c', 'exec setsid "$0" "$1" </dev/null >/dev/null 2>&1', $program.Source, $Item) { $info.ArgumentList.Add($argument) }
	$info.UseShellExecute = $false
	[System.Diagnostics.Process]::Start($info).Dispose()
}

# Copies a text to the clipboard of the user. In WSL, the terminal does it (OSC 52), as for rboard.
function Set-UserClipboard {
	param([string]$Text)
	if (-not $IsLinux) { Set-Clipboard -Value $Text; return }
	[Console]::Write("$([char]27)]52;c;$([Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Text)))$([char]7)")
}

# The text of the clipboard of the user, or an empty text. In WSL, PowerShell of Windows reads it.
function Get-UserClipboard {
	try {
		if (-not $IsLinux) { return [string](Get-Clipboard -Raw -ErrorAction Stop) }
		$program = Get-Command powershell.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1 -ExpandProperty Source
		$text = @(& $program -NoLogo -NoProfile -NonInteractive -Command '[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false); Get-Clipboard -Raw' 2>$null) -join "`n"
		if ($LASTEXITCODE) { '' } else { $text }
	} catch {
		''
	}
}
