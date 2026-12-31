<#
.SYNOPSIS
Signs the edi CLI in to ediProd without copying URLs: renews a valid token, or completes the browser sign-in.

.DESCRIPTION
EdiLogin runs one check of "edi auth watch".

If the edi token is valid, edi renews it, and EdiLogin shows the new expiry time.

If edi needs a new sign-in, EdiLogin opens the sign-in page in a separate Microsoft Edge window.
Select your work account in that window. EdiLogin then reads the redirect address from the window
through the Chrome DevTools Protocol, gives it to edi, and closes the window.

The window uses its own Edge profile, so it does not change your main browser.
On a device joined to Microsoft Entra ID, Edge signs this profile in with your work account.
Then the sign-in usually needs only the account selection.

The redirect address contains a one-time authorization code. EdiLogin does not show or save it.

.PARAMETER Force
Signs in through the browser even if the current token is valid.
If this sign-in fails, EdiLogin restores the previous token.

.PARAMETER TimeoutSeconds
How long to wait for the browser sign-in, in seconds (30 to 3600). The default is 300.

.PARAMETER ProfileDirectory
The Edge user data folder for the sign-in window. The default is %LOCALAPPDATA%\EdiLogin\Edge.

.PARAMETER Help
Shows this help.

.EXAMPLE
EdiLogin
Renews the edi token, or signs in through Edge when the token is missing or expired.

.EXAMPLE
EdiLogin -Force
Signs in through Edge even if the token is valid.

.NOTES
Requires PowerShell 7.5, Microsoft Edge, and the edi CLI.
A token is valid for 24 hours after each sign-in or renewal.
The first browser sign-in creates the Edge profile, so it takes a few seconds longer.
While the sign-in window is open, Edge accepts DevTools connections on a local port.
If EdiLogin cannot open Edge, run "edi login" in an interactive terminal.
#>
#Requires -Version 7.5
[CmdletBinding(PositionalBinding = $false)]
param(
	[switch]$Force,
	[ValidateRange(30, 3600)]
	[int]$TimeoutSeconds = 300,
	[string]$ProfileDirectory = $(if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'EdiLogin\Edge' }),
	[Alias('h')]
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common\common.ps1')

trap {
	if ($_.Exception -is [System.Management.Automation.PipelineStoppedException]) {
		Write-ErrorLine ('EdiLogin: Cancelled.')
	} else {
		Write-ErrorLine ("EdiLogin: $($_.Exception.Message)")
	}
	exit 1
}

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	return
}

# In WSL, login-a is the sign-in of all services: it checks the sign-in of edi, and opens its page when edi needs it.
if ($IsLinux) {
	$login = Get-Command login-a -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
	if (-not $login) { throw "login-a is not on PATH. Run 'edi login' instead." }
	& $login.Source @(if ($Force) { '--reauth' }) edi
	exit $LASTEXITCODE
}

$callbackHost = 'webservices.wisetechglobal.com'
$signInHostPattern = '^(?:[a-z0-9-]+\.b2clogin\.com|login\.microsoftonline\.com)$'
$ediResponseSeconds = 60
$browserStartSeconds = 30
$statusPattern = '(OAuth token renewed|Staff OAuth login completed|Staff OAuth login failed|Token renewal failed)(?:\s+\[expires-at=([^\]]+)\])?'
$manualHint = 'Run "edi login" in an interactive terminal instead.'

function Resolve-EdiLauncher {
	$command = Get-Command edi -CommandType ExternalScript, Application -ErrorAction SilentlyContinue | Select-Object -First 1
	if (-not $command) {
		throw 'The edi CLI is not on PATH. Install it as described in the ediprod-cli skill.'
	}
	# Start node directly with the CLI entry point: then Kill stops the CLI itself, not only a shim.
	$directory = Split-Path -Parent $command.Source
	$entryPoint = Join-Path $directory 'node_modules\@wtg\mcp-ediprod\dist\cli\index.js'
	if (Test-Path -LiteralPath $entryPoint -PathType Leaf) {
		$node = Join-Path $directory 'node.exe'
		if (-not (Test-Path -LiteralPath $node -PathType Leaf)) {
			$node = (Get-Command node -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
		}
		return [pscustomobject]@{ FileName = $node; Prefix = @($entryPoint) }
	}
	if ($command.CommandType -eq 'ExternalScript') {
		return [pscustomobject]@{ FileName = (Get-Process -Id $PID).Path; Prefix = @('-NoProfile', '-NonInteractive', '-File', $command.Source) }
	}
	[pscustomobject]@{ FileName = $command.Source; Prefix = @() }
}

function Resolve-EdgePath {
	$candidates = [System.Collections.Generic.List[string]]::new()
	$appPath = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe' -ErrorAction SilentlyContinue
	if ($appPath -and $appPath.'(default)') { $candidates.Add($appPath.'(default)'.Trim('"')) }
	foreach ($root in ${env:ProgramFiles(x86)}, $env:ProgramFiles) {
		if ($root) { $candidates.Add((Join-Path $root 'Microsoft\Edge\Application\msedge.exe')) }
	}
	foreach ($candidate in $candidates) {
		if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
	}
	throw "Microsoft Edge is not installed. $manualHint"
}

function ConvertTo-UtcTime {
	param([string]$Text)
	$value = [datetime]::MinValue
	$styles = [System.Globalization.DateTimeStyles]::RoundtripKind
	if ($Text -and [datetime]::TryParse($Text, [cultureinfo]::InvariantCulture, $styles, [ref]$value)) {
		return $value.ToUniversalTime()
	}
	$null
}

function Format-LocalTime {
	param([datetime]$Value)
	$Value.ToLocalTime().ToString('dd-MMM-yyyy HH:mm', [cultureinfo]::InvariantCulture)
}

function Get-TokenExpiry {
	$token = Read-EdiToken
	if (-not $token) { return $null }
	$issuedAt = ConvertTo-UtcTime $token.issuedAt
	if ($issuedAt) { $issuedAt.AddHours(24) } else { $null }
}

function Remove-EdiLock {
	param([string]$TokenPath, [int]$ProcessId)
	# edi holds this lock while it waits for a sign-in, and treats it as stale only after 60 seconds.
	# The second line of the lock is "<pid>:<random>", so only the lock of the stopped process is removed.
	$lockPath = "$TokenPath.lock"
	try {
		$lines = [System.IO.File]::ReadAllLines($lockPath)
	} catch [System.IO.IOException], [System.UnauthorizedAccessException] {
		return
	}
	if ($lines.Count -ge 2 -and $lines[1].StartsWith("${ProcessId}:", [StringComparison]::Ordinal)) {
		Remove-Item -LiteralPath $lockPath -Force -ErrorAction SilentlyContinue
	}
}

function Start-EdiAuthWatch {
	$launcher = Resolve-EdiLauncher
	$startInfo = [System.Diagnostics.ProcessStartInfo]::new($launcher.FileName)
	foreach ($argument in @($launcher.Prefix) + @('auth', 'watch')) {
		$startInfo.ArgumentList.Add([string]$argument)
	}
	$startInfo.UseShellExecute = $false
	$startInfo.CreateNoWindow = $true
	$startInfo.RedirectStandardInput = $true
	$startInfo.RedirectStandardOutput = $true
	$startInfo.RedirectStandardError = $true
	# A byte order mark in stdin would make the redirect address unreadable for edi.
	$startInfo.StandardInputEncoding = [System.Text.UTF8Encoding]::new($false)
	$startInfo.StandardOutputEncoding = [System.Text.UTF8Encoding]::new($false)
	$startInfo.StandardErrorEncoding = [System.Text.UTF8Encoding]::new($false)
	$startInfo.Environment['NO_COLOR'] = '1'
	$process = [System.Diagnostics.Process]::Start($startInfo)
	[pscustomobject]@{
		Process = $process
		Stdout = $process.StandardOutput.ReadLineAsync()
		Stderr = $process.StandardError.ReadLineAsync()
		ErrorLines = [System.Collections.Generic.List[string]]::new()
	}
}

function Read-EdiEvent {
	param([pscustomobject]$Edi, [int]$Seconds)
	$deadline = [datetime]::UtcNow.AddSeconds($Seconds)
	while ($true) {
		if ($Edi.Stdout -and $Edi.Stdout.IsCompleted) {
			$line = $Edi.Stdout.Result
			$Edi.Stdout = if ($null -ne $line) { $Edi.Process.StandardOutput.ReadLineAsync() }
			if ($line -match '^\s*(https://\S+)\s*$') {
				return [pscustomobject]@{ Kind = 'SignIn'; Url = $Matches[1] }
			}
			continue
		}
		if ($Edi.Stderr -and $Edi.Stderr.IsCompleted) {
			$line = $Edi.Stderr.Result
			$Edi.Stderr = if ($null -ne $line) { $Edi.Process.StandardError.ReadLineAsync() }
			if ($line -and $line.Trim()) {
				$Edi.ErrorLines.Add($line.Trim())
				if ($line -match $statusPattern) {
					return [pscustomobject]@{ Kind = 'Status'; Status = $Matches[1]; ExpiresAt = (ConvertTo-UtcTime $Matches[2]) }
				}
			}
			continue
		}
		if (-not $Edi.Stdout -and -not $Edi.Stderr) {
			$Edi.Process.WaitForExit()
			return [pscustomobject]@{ Kind = 'Exit'; ExitCode = $Edi.Process.ExitCode }
		}
		if ([datetime]::UtcNow -ge $deadline) {
			return [pscustomobject]@{ Kind = 'Timeout' }
		}
		# Short waits keep Ctrl+C responsive.
		$pending = [System.Threading.Tasks.Task[]]@(@($Edi.Stdout, $Edi.Stderr) | Where-Object { $_ })
		[void][System.Threading.Tasks.Task]::WaitAny($pending, 200)
	}
}

function Get-EdiErrorText {
	param([pscustomobject]$Edi)
	$lines = @($Edi.ErrorLines | Where-Object { $_ -notmatch '^(Staff OAuth token watcher|Authentication:|Check interval:|Press Ctrl\+C)' })
	if ($lines.Count -eq 0) { return '' }
	' edi: ' + (($lines | Select-Object -Last 5) -join ' ')
}

function Get-SignInRequest {
	param([string]$Url)
	$uri = $null
	if (-not [uri]::TryCreate($Url, [UriKind]::Absolute, [ref]$uri) -or $uri.Scheme -ne 'https' -or $uri.UserInfo -or
		$uri.Host -notmatch $signInHostPattern) {
		throw "edi returned a sign-in address for an unexpected host '$($uri.Host)'. $manualHint"
	}
	$query = [System.Web.HttpUtility]::ParseQueryString($uri.Query)
	$redirect = $null
	if (-not $query['state'] -or -not [uri]::TryCreate($query['redirect_uri'], [UriKind]::Absolute, [ref]$redirect) -or
		$redirect.Scheme -ne 'https' -or $redirect.Host -ne $callbackHost -or $redirect.Query) {
		throw "edi returned a sign-in address with an unexpected redirect address. $manualHint"
	}
	[pscustomobject]@{
		Url = $Url
		State = $query['state']
		Callback = $redirect.GetLeftPart([UriPartial]::Path)
	}
}

function Get-CallbackAddress {
	param([string]$Url, [pscustomobject]$Request)
	if (-not $Url -or -not $Url.StartsWith("$($Request.Callback)?", [StringComparison]::OrdinalIgnoreCase)) { return $null }
	$query = [System.Web.HttpUtility]::ParseQueryString(([uri]$Url).Query)
	# The state value is unique to this sign-in, so pages from earlier sign-ins do not match.
	if ($query['state'] -cne $Request.State) { return $null }
	if ($query['error']) {
		throw ("The sign-in failed: $($query['error']) $($query['error_description'])").Trim()
	}
	if ($query['code']) { $Url } else { $null }
}

function Get-ProfileBrowserProcess {
	param([string]$Directory)
	$pattern = '--user-data-dir="?' + [regex]::Escape($Directory) + '\\?"?(?:\s|$)'
	@(Get-CimInstance -ClassName Win32_Process -Filter "Name = 'msedge.exe'" | Where-Object { $_.CommandLine -match $pattern })
}

function Read-DevToolsPort {
	param([string]$PortFile)
	try {
		$port = 0
		$first = @([System.IO.File]::ReadAllLines($PortFile))[0]
		if ([int]::TryParse($first, [ref]$port) -and $port -gt 0) { return $port }
	} catch [System.IO.IOException], [System.UnauthorizedAccessException] {
		# Edge has not written the file yet, or is replacing it.
	}
	$null
}

function Send-BrowserClose {
	param([int]$Port)
	$version = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/json/version" -NoProxy -TimeoutSec 5
	$socket = [System.Net.WebSockets.ClientWebSocket]::new()
	$socket.Options.Proxy = $null
	$cancel = [System.Threading.CancellationTokenSource]::new([timespan]::FromSeconds(5))
	try {
		# GetResult returns a VoidTaskResult object here; [void] keeps it out of the function output.
		[void]$socket.ConnectAsync([uri]$version.webSocketDebuggerUrl, $cancel.Token).GetAwaiter().GetResult()
		$message = [System.Text.Encoding]::UTF8.GetBytes('{"id":1,"method":"Browser.close"}')
		[void]$socket.SendAsync([ArraySegment[byte]]::new($message), [System.Net.WebSockets.WebSocketMessageType]::Text, $true, $cancel.Token).GetAwaiter().GetResult()
		try {
			# Wait for the reply or the closed connection, so the command is not lost.
			[void]$socket.ReceiveAsync([ArraySegment[byte]]::new([byte[]]::new(1024)), $cancel.Token).GetAwaiter().GetResult()
		} catch {
			Write-Verbose "Browser.close reply: $($_.Exception.Message)"
		}
	} finally {
		$socket.Dispose()
		$cancel.Dispose()
	}
}

function Stop-ProfileBrowser {
	param([string]$Directory, [object]$Port, [System.Diagnostics.Process]$Browser)
	$closing = $false
	if ($Port) {
		try {
			Send-BrowserClose -Port $Port
			$closing = $true
		} catch {
			Write-Verbose "Browser.close failed: $($_.Exception.Message)"
		}
	}
	if ($closing) {
		if ($Browser) {
			[void]$Browser.WaitForExit(10000)
		} else {
			$deadline = [datetime]::UtcNow.AddSeconds(10)
			while ([datetime]::UtcNow -lt $deadline -and (Get-ProfileBrowserProcess $Directory).Count -gt 0) {
				Start-Sleep -Milliseconds 300
			}
		}
	}
	foreach ($process in Get-ProfileBrowserProcess $Directory) {
		Stop-Process -Id $process.ProcessId -Force -ErrorAction SilentlyContinue
	}
}

function Get-BrowserCallback {
	param([pscustomobject]$Request)
	$directory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ProfileDirectory).TrimEnd('\', '/')
	[void][System.IO.Directory]::CreateDirectory($directory)
	$portFile = Join-Path $directory 'DevToolsActivePort'
	if ((Get-ProfileBrowserProcess $directory).Count -gt 0) {
		Write-Verbose 'Closing the sign-in window of an earlier run.'
		$null = Stop-ProfileBrowser -Directory $directory -Port (Read-DevToolsPort $portFile)
	}
	Remove-Item -LiteralPath $portFile -Force -ErrorAction SilentlyContinue

	$startInfo = [System.Diagnostics.ProcessStartInfo]::new((Resolve-EdgePath))
	foreach ($argument in "--user-data-dir=$directory", '--remote-debugging-port=0', '--no-first-run', '--no-default-browser-check', '--new-window', $Request.Url) {
		$startInfo.ArgumentList.Add($argument)
	}
	$startInfo.UseShellExecute = $false
	# Edge writes "DevTools listening on ..." to the console; keep that out of the output.
	$startInfo.RedirectStandardOutput = $true
	$startInfo.RedirectStandardError = $true
	$browser = [System.Diagnostics.Process]::Start($startInfo)
	[void]$browser.StandardOutput.ReadToEndAsync()
	[void]$browser.StandardError.ReadToEndAsync()
	$port = $null
	try {
		$startDeadline = [datetime]::UtcNow.AddSeconds($browserStartSeconds)
		while (-not ($port = Read-DevToolsPort $portFile)) {
			if ($browser.HasExited) { throw "Edge closed before it opened the sign-in window. $manualHint" }
			if ([datetime]::UtcNow -ge $startDeadline) { throw "Edge did not open a DevTools port. $manualHint" }
			Start-Sleep -Milliseconds 200
		}
		$deadline = [datetime]::UtcNow.AddSeconds($TimeoutSeconds)
		$pageSeen = $false
		while ($true) {
			try {
				$targets = Invoke-RestMethod -Uri "http://127.0.0.1:$port/json/list" -NoProxy -TimeoutSec 5
			} catch {
				throw 'The sign-in window was closed before the sign-in completed.'
			}
			# Invoke-RestMethod writes a JSON array as one object; the variable lets the pipeline enumerate it.
			$pages = @($targets | Where-Object type -EQ 'page')
			# Edge writes the port file before it opens the first page.
			# Background extensions can keep Edge running after its last window closes.
			if ($pages.Count -gt 0) {
				$pageSeen = $true
			} elseif ($pageSeen) {
				throw 'The sign-in window was closed before the sign-in completed.'
			} elseif ([datetime]::UtcNow -ge $startDeadline) {
				throw "Edge did not open the sign-in page. $manualHint"
			}
			foreach ($page in $pages) {
				$callback = Get-CallbackAddress -Url $page.url -Request $Request
				if ($callback) { return $callback }
			}
			if ([datetime]::UtcNow -ge $deadline) { throw "The sign-in did not complete in $TimeoutSeconds seconds." }
			Start-Sleep -Milliseconds 500
		}
	} finally {
		# Output from a finally block joins the function output; keep the result one string.
		$null = Stop-ProfileBrowser -Directory $directory -Port $port -Browser $browser
		$browser.Dispose()
	}
}

# edi locks the token with the file "<token file>.lock".
$tokenPath = Get-EdiTokenPath
$mutex = [System.Threading.Mutex]::new($false, (Get-SharedLockName 'EdiLogin'))
$ownsMutex = $false
$edi = $null
$savedTokens = @()
$signedIn = $false
try {
	try {
		$ownsMutex = $mutex.WaitOne(0)
	} catch [System.Threading.AbandonedMutexException] {
		$ownsMutex = $true
	}
	if (-not $ownsMutex) { throw 'Another EdiLogin is running.' }

	if ($Force -and (Read-EdiToken)) {
		# edi deletes both token files when it discards a token. The key stays in the Credential Manager, so a restored
		# file stays readable.
		$savedTokens = @(foreach ($path in $tokenPath, (Get-EdiLegacyTokenPath)) {
			if (Test-Path -LiteralPath $path -PathType Leaf) { [pscustomobject]@{ Path = $path; Bytes = [System.IO.File]::ReadAllBytes($path) } }
		})
		foreach ($saved in $savedTokens) { Remove-Item -LiteralPath $saved.Path -Force }
	}

	$edi = Start-EdiAuthWatch
	$ediEvent = Read-EdiEvent -Edi $edi -Seconds $ediResponseSeconds
	if ($ediEvent.Kind -eq 'SignIn') {
		$request = Get-SignInRequest $ediEvent.Url
		if ($env:SSH_CONNECTION -or $env:SSH_TTY -or -not [Environment]::UserInteractive) {
			throw "edi needs a browser sign-in, and this session has no local desktop. $manualHint"
		}
		Write-Host 'edi needs a new sign-in. Select your work account in the Edge window.' -ForegroundColor Cyan
		$callback = Get-BrowserCallback -Request $request
		try {
			$edi.Process.StandardInput.WriteLine($callback)
			$edi.Process.StandardInput.Flush()
		} catch [System.IO.IOException] {
			throw "edi auth watch stopped before it received the sign-in result.$(Get-EdiErrorText $edi)"
		}
		$callback = $null
		$ediEvent = Read-EdiEvent -Edi $edi -Seconds $ediResponseSeconds
	}
	switch ($ediEvent.Kind) {
		'Exit' { throw "edi auth watch stopped with exit code $($ediEvent.ExitCode).$(Get-EdiErrorText $edi)" }
		'Timeout' { throw "edi auth watch did not report a result in $ediResponseSeconds seconds.$(Get-EdiErrorText $edi)" }
		'SignIn' { throw "edi asked for a second sign-in.$(Get-EdiErrorText $edi)" }
	}

	$expiresAt = $ediEvent.ExpiresAt ?? (Get-TokenExpiry)
	$validUntil = if ($expiresAt) { " The token is valid until $(Format-LocalTime $expiresAt)." } else { '' }
	switch ($ediEvent.Status) {
		'OAuth token renewed' {
			$signedIn = $true
			Write-Host "edi renewed its ediProd token.$validUntil" -ForegroundColor Green
		}
		'Staff OAuth login completed' {
			$signedIn = $true
			Write-Host "edi is signed in to ediProd.$validUntil" -ForegroundColor Green
		}
		'Token renewal failed' {
			$current = Get-TokenExpiry
			$currentNote = if ($current -and $current -gt [datetime]::UtcNow) { " The current token is valid until $(Format-LocalTime $current)." } else { '' }
			throw "edi could not renew the token. Check the network connection and run EdiLogin again.$currentNote"
		}
		default {
			throw 'edi could not complete the sign-in. Run EdiLogin again, or run "edi login" in an interactive terminal.'
		}
	}
} finally {
	if ($edi) {
		# edi auth watch keeps running for the next hourly check.
		if (-not $edi.Process.HasExited) {
			try {
				$edi.Process.Kill($true)
				[void]$edi.Process.WaitForExit(5000)
			} catch {
				Write-Verbose "Stop edi: $($_.Exception.Message)"
			}
			Remove-EdiLock -TokenPath $tokenPath -ProcessId $edi.Process.Id
		}
		$edi.Process.Dispose()
	}
	if ($savedTokens -and -not $signedIn -and -not (Read-EdiToken)) {
		foreach ($saved in $savedTokens) { [System.IO.File]::WriteAllBytes($saved.Path, $saved.Bytes) }
		Write-Host 'EdiLogin restored the previous edi token.' -ForegroundColor Yellow
	}
	if ($ownsMutex) { $mutex.ReleaseMutex() }
	$mutex.Dispose()
}
