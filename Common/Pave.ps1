# PAVE buffer boards through the Glow API, with the sign-in of the edi CLI. Used by board and GetWIs -Board; GetContext
# uses its Glow sessions and requests, GetAspectTaskPR and GetReviewTaskPR read tasks and their notes, and TakeTask
# changes the assignee and the status of a task (see Tasks).
# edi reads boards through the same API, but it drops the buffer penetration that orders the cards of a zone,
# and the estimates, tags, and job keys.

$paveGlowBaseUrl = 'https://webservices.wisetechglobal.com/Glow'
$paveLinkBase = 'https://ediprod.cw.wisetechglobal.com/link/ShowEditForm'
$paveGuidPattern = '[0-9A-Fa-f]{8}-(?:[0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12}'
$paveLegacyHint = 'edi and the PAVE API read only boards of the new PAVE (Productivity Portal), not legacy Visual Boards; use the PAVE board of the same team.'
# The message of the UnauthorizedAccessException for an ended session. PowerShell also catches a denied file access as
# UnauthorizedAccessException, so the message tells the two apart.
$paveSessionEnded = 'ediProd ended the session.'

# The zones and colors of the Visual Board, most urgent first. The last group holds the tickets without a known zone.
function Get-PaveZones {
	$esc = [char]27
	[pscustomobject]@{ Name = 'Zero'; Label = 'Zone 0'; Color = "$esc[1;38;2;255;110;90m"; Range = 'buffer penetration over 88.9%' }
	[pscustomobject]@{ Name = 'One'; Label = 'Zone 1'; Color = "$esc[1;38;2;255;160;185m"; Range = 'buffer penetration 66.7% to 88.9%' }
	[pscustomobject]@{ Name = 'Two'; Label = 'Zone 2'; Color = "$esc[1;38;2;165;175;190m"; Range = 'buffer penetration 33.3% to 66.7%' }
	[pscustomobject]@{ Name = 'Three'; Label = 'Zone 3'; Color = "$esc[1;38;2;100;140;255m"; Range = 'buffer penetration up to 33.3%' }
	[pscustomobject]@{ Name = ''; Label = 'No zone'; Color = "$esc[1m"; Range = 'the board gives no zone' }
}

# Board text can contain control characters: a tab would split the fzf fields, and an escape could change the terminal.
function ConvertTo-PaveText {
	param([object]$Value)
	if ($null -eq $Value) { return $null }
	$text = (([string]$Value -replace '[\x00-\x1F\x7F]', ' ') -replace '\s+', ' ').Trim()
	if ($text) { $text } else { $null }
}

function Get-InnermostMessage {
	param([Exception]$Exception)
	while ($Exception.InnerException) { $Exception = $Exception.InnerException }
	$Exception.Message
}

function Send-GlowRequest {
	param([object]$Session, [string]$Method, [string]$Path, [string]$Body)
	$request = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::new($Method), "$paveGlowBaseUrl$Path")
	if ($Session.Cookie) { [void]$request.Headers.TryAddWithoutValidation('Cookie', $Session.Cookie) }
	if ($PSBoundParameters.ContainsKey('Body')) {
		$request.Content = [System.Net.Http.StringContent]::new($Body, [Text.Encoding]::UTF8, 'application/json')
	}
	$Session.Client.SendAsync($request)
}

function Wait-GlowResponse {
	param([System.Threading.Tasks.Task]$Task)
	try {
		# Short waits keep Ctrl+C responsive.
		while (-not $Task.Wait(200)) { }
	} catch {
		# A timeout cancels the task, whose message then says only that a task was canceled.
		$reason = if ($Task.IsCanceled) { 'the request timed out, or it was canceled.' } else { Get-InnermostMessage $_.Exception }
		throw "ediProd did not answer: $reason"
	}
	$response = $Task.Result
	try {
		$values = $null
		$cookies = if ($response.Headers.TryGetValues('Set-Cookie', [ref]$values)) { @($values) } else { @() }
		[pscustomobject]@{
			Status = [int]$response.StatusCode
			Text = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
			SetCookie = $cookies
		}
	} finally {
		$response.Dispose()
	}
}

function Get-GlowMessage {
	param([string]$Text)
	try {
		$data = $Text | ConvertFrom-Json
		$message = $data.message.text ?? $data.message ?? $data.Message
		if ($message) { return ConvertTo-PaveText $message }
	} catch {
		# Not JSON: show the start of the text.
	}
	ConvertTo-PaveText ([string]$Text).Substring(0, [Math]::Min(200, ([string]$Text).Length))
}

function Invoke-Glow {
	param([object]$Session, [string]$Method, [string]$Path, [string]$Body, [string]$What)
	$task = if ($PSBoundParameters.ContainsKey('Body')) { Send-GlowRequest $Session $Method $Path $Body } else { Send-GlowRequest $Session $Method $Path }
	$response = Wait-GlowResponse $task
	if ($response.Status -eq 401) { throw [System.UnauthorizedAccessException]::new($paveSessionEnded) }
	if ($response.Status -ge 300) { throw "ediProd could not return $What (HTTP $($response.Status)): $(Get-GlowMessage $response.Text)" }
	if ([string]::IsNullOrWhiteSpace($response.Text)) { return $null }
	ConvertFrom-Json -InputObject $response.Text -Depth 64 -NoEnumerate -DateKind String
}

# The token files of the edi CLI. edi 2.10 keeps the token encrypted in token-encrypted.json, and the key in the
# Windows Credential Manager. edi reads token.json of earlier versions only when it cannot read the encrypted file.
# edi uses Node's os.homedir(), which is USERPROFILE on Windows. In WSL, edi is the program of Windows, and its files are in
# the home folder of Windows. USERPROFILE is not set there: a test gives it its own folder.
function Get-EdiTokenPath {
	if ($IsLinux -and -not $env:USERPROFILE) { return (Get-EdiTokenSource).Path }
	Join-Path $env:USERPROFILE '.glow\token-encrypted.json'
}

function Get-EdiLegacyTokenPath {
	if ($IsLinux -and -not $env:USERPROFILE) { return Join-Path (Split-Path (Get-EdiTokenSource).Path) 'token.json' }
	Join-Path $env:USERPROFILE '.glow\token.json'
}

# In WSL: the Path (of Linux) of the encrypted token file and its Key, or $null for a missing key. PowerShell of Windows
# reads them (Common\EdiTokenBridge.ps1) in some seconds, once in a run: edi keeps the key when it renews the token.
function Get-EdiTokenSource {
	if ($script:ediTokenSource) { return $script:ediTokenSource }
	if (-not (Test-WslSystem)) {
		$script:ediTokenSource = Get-EdiKeyringSource (Join-Path $HOME '.glow/token-encrypted.json')
		return $script:ediTokenSource
	}
	if (-not (Get-WindowsPwsh)) { throw 'pwsh.exe of Windows is not on PATH: it reads the key of the edi token.' }
	$result = Complete-Native (Start-Native (Get-WindowsPwsh) @('-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', (ConvertTo-WindowsPath (Join-Path $PSScriptRoot 'EdiTokenBridge.ps1')))) -TimeoutSeconds 60
	# The errors of the file do not hold the key.
	if ($result.Code) { throw "Cannot read the key of the edi token from the Windows Credential Manager: $(Get-FirstLine $result.Error)" }
	$path, $key = [Text.Encoding]::UTF8.GetString($result.Bytes) -split "`n", 2
	$bytes = if ($key) { try { [Convert]::FromBase64String($key.Trim()) } catch { $null } }
	$script:ediTokenSource = [pscustomobject]@{ Path = ConvertTo-LinuxPath $path.Trim(); Key = $bytes }
	$script:ediTokenSource
}

# The same for Linux without Windows, where edi is a program of Linux. It keeps the key in the Secret Service: base64 text
# with the account "token-cache:<SHA-256 of the path>". Only the pipe of secret-tool gives the key to this process.
function Get-EdiKeyringSource {
	param([string]$Path)
	$source = [pscustomobject]@{ Path = $Path; Key = $null }
	if (-not [IO.File]::Exists($Path)) { return $source }
	$tool = Get-Command secret-tool -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
	if (-not $tool) { throw 'secret-tool is not on PATH: it reads the key of the edi token from the keyring.' }
	$account = 'token-cache:' + [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Path))).ToLowerInvariant()
	$result = Complete-Native (Start-Native $tool.Source @('lookup', 'service', '@wtg/glow-client', 'username', $account)) -TimeoutSeconds 20
	if ($result.Code) { throw "Cannot read the key of the edi token. Unlock the keyring, or run 'edi login'." }
	$source.Key = try { [Convert]::FromBase64String([Text.Encoding]::UTF8.GetString($result.Bytes).Trim()) } catch { $null }
	$source
}

# The AES-256 key of the encrypted token file at Path, or $null. edi keeps it with @napi-rs/keyring as the password of
# the generic credential "token-cache:<SHA-256 of the lowercase path>.@wtg/glow-client": base64 text in UTF-16.
function Read-EdiTokenKey {
	param([string]$Path)
	if ($IsLinux) {
		if ($env:USERPROFILE) { return $null }
		$key = (Get-EdiTokenSource).Key
		# A copy: Read-EdiToken clears the key after its use.
		if ($key -and $key.Length -eq 32) { return , [byte[]]$key.Clone() }
		return $null
	}
	if (-not ('PaveCredential' -as [type])) {
		Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;

public static class PaveCredential {
	[StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
	private struct Credential {
		public int Flags;
		public int Type;
		public string TargetName;
		public string Comment;
		public long LastWritten;
		public int CredentialBlobSize;
		public IntPtr CredentialBlob;
		public int Persist;
		public int AttributeCount;
		public IntPtr Attributes;
		public string TargetAlias;
		public string UserName;
	}

	[DllImport("advapi32.dll", EntryPoint = "CredReadW", CharSet = CharSet.Unicode, SetLastError = true)]
	private static extern bool CredRead(string target, int type, int flags, out IntPtr credential);

	[DllImport("advapi32.dll")]
	private static extern void CredFree(IntPtr buffer);

	// The secret of a generic credential, or null when the credential does not exist.
	public static byte[] ReadGeneric(string target) {
		IntPtr pointer;
		if (!CredRead(target, 1, 0, out pointer)) {
			int error = Marshal.GetLastWin32Error();
			if (error == 1168) { return null; }
			throw new Win32Exception(error);
		}
		try {
			Credential credential = Marshal.PtrToStructure<Credential>(pointer);
			byte[] secret = new byte[credential.CredentialBlobSize];
			if (secret.Length > 0) { Marshal.Copy(credential.CredentialBlob, secret, 0, secret.Length); }
			return secret;
		} finally {
			CredFree(pointer);
		}
	}
}
'@
	}
	$identity = [Text.Encoding]::UTF8.GetBytes($Path.ToLowerInvariant())
	$account = 'token-cache:' + [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($identity)).ToLowerInvariant()
	try {
		$secret = [PaveCredential]::ReadGeneric("$account.@wtg/glow-client")
	} catch {
		throw "Cannot read the key of the edi token from the Windows Credential Manager: $($_.Exception.Message)"
	}
	if (-not $secret) { return $null }
	try {
		$key = [Convert]::FromBase64String([Text.Encoding]::Unicode.GetString($secret))
	} catch {
		return $null
	} finally {
		[Array]::Clear($secret)
	}
	if ($key.Length -ne 32) { return $null }
	# The comma keeps the array one object: a function enumerates an array that it returns.
	, $key
}

# The token of the edi CLI as edi reads it, with its fields authenticationToken and issuedAt, or $null.
function Read-EdiToken {
	$path = Get-EdiTokenPath
	$text = $null
	$file = $null
	try { $file = [IO.File]::ReadAllText($path) | ConvertFrom-Json } catch { $file = $null }
	if ($file -and $file.format -eq 'glow-token-cache' -and $file.version -eq 1 -and $file.algorithm -eq 'aes-256-gcm') {
		$key = Read-EdiTokenKey $path
		if ($key) {
			$aes = $null
			try {
				$cipher = [Convert]::FromBase64String($file.ciphertext)
				$plain = [byte[]]::new($cipher.Length)
				$aes = [Security.Cryptography.AesGcm]::new($key, 16)
				$aes.Decrypt([Convert]::FromBase64String($file.nonce), $cipher, [Convert]::FromBase64String($file.tag), $plain,
					[Text.Encoding]::UTF8.GetBytes('glow-token-cache:1:aes-256-gcm'))
				$text = [Text.Encoding]::UTF8.GetString($plain)
				[Array]::Clear($plain)
			} catch {
				# A file that edi replaces at this moment, or a file of another key, as edi reads it: no token.
				$text = $null
			} finally {
				if ($aes) { $aes.Dispose() }
				[Array]::Clear($key)
			}
		}
	}
	if ($null -eq $text) {
		try { $text = [IO.File]::ReadAllText((Get-EdiLegacyTokenPath)) } catch { return $null }
	}
	$token = $null
	try { $token = $text | ConvertFrom-Json -DateKind String } catch { return $null }
	if ($token -and $token.authenticationToken) { $token } else { $null }
}

# Opens a Glow session with the edi token, as edi does. Returns $null when there is no token or ediProd rejects it.
function Open-GlowSession {
	$token = (Read-EdiToken)?.authenticationToken
	if (-not $token) { return $null }
	$handler = [System.Net.Http.HttpClientHandler]::new()
	$handler.UseCookies = $false
	# HttpClient sends the cookie header to the target of a redirect, also on another host; a redirect fails instead.
	$handler.AllowAutoRedirect = $false
	$session = [pscustomobject]@{ Client = [System.Net.Http.HttpClient]::new($handler); Cookie = $null }
	$session.Client.Timeout = [timespan]::FromSeconds(120)
	try {
		$body = ConvertTo-Json -Compress -InputObject @{ authenticationToken = $token; sessionType = 'general'; tokenType = 1 }
		$token = $null
		$response = Wait-GlowResponse (Send-GlowRequest $session 'POST' '/auth/v2/session/begin' $body)
		$body = $null
		$data = $null
		try { $data = $response.Text | ConvertFrom-Json } catch { $data = $null }
		if ($response.Status -eq 200 -and $data.result -eq 0) {
			$session.Cookie = @(foreach ($value in $response.SetCookie) { if ($value -match 'Glow-Auth=[^;]+') { $Matches[0] } })[0]
			if ($session.Cookie) { return $session }
		}
		$session.Client.Dispose()
		# Result 3 means that ediProd rejected the token.
		if ($response.Status -in 401, 403 -or $data.result -eq 3) { return $null }
		throw "ediProd did not open a session (HTTP $($response.Status), result $($data.result))."
	} catch {
		$session.Client.Dispose()
		throw
	}
}

function Close-GlowSession {
	param([object]$Session)
	if (-not $Session) { return }
	try {
		# The close runs in finally blocks, which Ctrl+C cannot stop, so it waits 10 seconds, not the timeout of the
		# client; the dispose below then cancels it.
		$task = Send-GlowRequest $Session 'POST' '/auth/v2/session/destroy' '{"sessionType":"general"}'
		if ($task.Wait(10000)) { $task.Result.Dispose() }
	} catch {
		Write-Verbose "Closing the ediProd session failed: $($_.Exception.Message)"
	}
	$Session.Client.Dispose()
}

# Finds a PAVE board by its ID, its link, its full name, or a unique part of its name.
function Resolve-PaveBoard {
	param([object]$Session, [string]$Value)
	$id = if ($Value -match "^\s*(?:https?://\S*?/)?($paveGuidPattern)(?:[/?#]\S*)?\s*$") { $Matches[1] }
	$filter = if ($id) { "BMB_PK eq $id" } else { "contains(BMB_Name,'$($Value.Trim().Replace("'", "''"))')" }
	$query = "`$filter=$([uri]::EscapeDataString($filter))&`$select=BMB_PK,BMB_Name&`$orderby=BMB_Name&`$top=50"
	$boards = @((Invoke-Glow $Session 'GET' "/odata/BufferManagement/BMBoardConfigurations?$query" -What 'the board list').value | Where-Object { $_.BMB_PK })
	$exact = @($boards | Where-Object { $_.BMB_Name -eq $Value.Trim() })
	$board = if ($exact.Count -eq 1) { $exact[0] } elseif ($boards.Count -eq 1) { $boards[0] } else { $null }
	if (-not $board) {
		if ($boards.Count -eq 0) {
			if ($id) { throw "ediProd has no PAVE board $id. $paveLegacyHint" }
			throw "No PAVE board name contains '$Value'. $paveLegacyHint"
		}
		throw "Several PAVE boards match '$Value': $(($boards | ForEach-Object { $_.BMB_Name }) -join '; '). Use the full name."
	}
	[pscustomobject]@{ Id = [string]$board.BMB_PK; Name = ConvertTo-PaveText $board.BMB_Name }
}

# Reads the tickets of one channel. IsChannel tells whether the board has a channel for the staff code.
function Read-ChannelData {
	param([object]$Session, [object]$BoardInfo, [string]$StaffCode)
	$section = Invoke-Glow $Session 'GET' "/pave/boards/$($BoardInfo.Id)/main-section" -What "the layout of $($BoardInfo.Name)"
	if (-not $section.sectionId -or -not $section.mainComponentId) { throw "$($BoardInfo.Name) has no readable buffer section. $paveLegacyHint" }
	$names = @{}
	foreach ($item in @($section.channels)) {
		if ($item.code) { $names[([string]$item.code).ToUpperInvariant()] = ConvertTo-PaveText $item.name }
	}
	$body = ConvertTo-Json -Compress -InputObject @{ staffCodes = @($StaffCode) }
	# Invoke-Glow returns a JSON array as one object; foreach enumerates it.
	$channels = Invoke-Glow $Session 'POST' "/pave/channels/$($section.sectionId)" $body -What "the $StaffCode channel"
	$found = $null
	foreach ($item in $channels) {
		if ([string]$item.code -eq $StaffCode) { $found = $item }
	}
	[pscustomobject]@{
		Tickets = @($found.tickets | Where-Object { $_ })
		IsChannel = $names.ContainsKey($StaffCode)
		OwnerName = $names[$StaffCode]
	}
}

# One card per task of a ticket, in the order of the board. board fills Notes later, and reads the job details by JobId.
function ConvertTo-BoardCards {
	param([object[]]$Tickets)
	$jobLinkKinds = @{ WI = 'WorkItem'; CS = 'SupportIncident'; PRJ = 'Project' }
	$order = 0
	@(foreach ($ticket in $Tickets) {
		$jobNumber = ConvertTo-PaveText $ticket.title
		# The parent of a ticket is its job, so the board gives the job link without another query.
		$kind = if ($jobNumber -match '^(WI|CS|PRJ)\d') { $jobLinkKinds[$Matches[1]] }
		# The key of the work item, incident, or project.
		$jobId = if ($kind -and [string]$ticket.parentId -match "^$paveGuidPattern$") { ([string]$ticket.parentId).ToLowerInvariant() }
		$jobUrl = if ($jobId) { "$paveLinkBase/$kind/$($jobId)?lang=en-gb" }
		$tags = @($ticket.tags | Where-Object { $_ })
		# edi marks a ticket as a priority ticket in the same way.
		$hasPriority = [bool]@($tags | Where-Object { ([string]$_.description) -match 'priority' }).Count
		$criticality = if ($ticket.criticality -is [string]) { $ticket.criticality } else { $ticket.criticality.code ?? $ticket.criticality.description }
		foreach ($item in @($ticket.items | Where-Object { $_ })) {
			$order++
			$taskId = ([string]$item.key).ToLowerInvariant()
			if ($taskId -notmatch "^$paveGuidPattern$") { continue }
			$capability = $item.capability
			[pscustomobject]@{
				Order = $order
				Zone = [string]$ticket.zone
				Penetration = [double]($ticket.bufferPenetration ?? 0)
				JobNumber = $jobNumber
				JobTitle = ConvertTo-PaveText $ticket.subtitle
				JobId = $jobId
				JobUrl = $jobUrl
				Workflow = ConvertTo-PaveText $ticket.text
				TaskId = $taskId
				TaskUrl = "$paveLinkBase/ProcessTaskForJob/$($taskId)?lang=en-gb"
				Title = (ConvertTo-PaveText $item.title) ?? 'Task'
				TypeCode = ConvertTo-PaveText $item.type.code
				TypeName = ConvertTo-PaveText $item.type.description
				Status = ConvertTo-PaveText $item.status
				TaskStatus = ConvertTo-PaveText $item.taskStatus
				Staff = ConvertTo-PaveText $item.staffCode
				Capability = ConvertTo-PaveText $(if ($capability -is [string]) { $capability } else { $capability.code })
				CapabilityName = ConvertTo-PaveText $(if ($capability -isnot [string]) { $capability.displayName })
				Estimate = $item.estimatedMinutesToComplete
				Startable = $item.startable -eq $true
				HasNotes = $item.hasNotes -eq $true
				Tags = $tags
				HasPriority = $hasPriority
				Criticality = ConvertTo-PaveText $criticality
				StartableSince = $ticket.startableSince
				ReleasedAt = $ticket.releaseDateTime
				AgreedDelivery = $ticket.agreedDeliveryDate
				Remaining = $ticket.remainingMinutesToComplete
				Planned = $ticket.plannedDurationInMinutes
				Notes = $null
			}
		}
	})
}

# ---- The edi CLI ----
# Common\DesignJob.ps1 changes ediProd with the edi CLI. board, GetContext, GetWIs, and EdiLogin have their own copy of
# the launcher (Resolve-EdiLauncher).

# The program that runs the edi CLI: node with the entry point of the package, when the package has it. Then no cmd.exe
# reads the arguments: the .cmd shim would run the text after & or | of an argument, such as in HTML.
function Get-EdiLauncher {
	$command = Get-Command edi -CommandType ExternalScript, Application -ErrorAction SilentlyContinue | Select-Object -First 1
	if (-not $command) { throw "The edi CLI is not on PATH. Install it (the npm package @wtg/mcp-ediprod), and sign in with 'edi login'." }
	$directory = Split-Path -Parent $command.Source
	$entryPoint = Join-Path $directory 'node_modules\@wtg\mcp-ediprod\dist\cli\index.js'
	if (Test-Path -LiteralPath $entryPoint -PathType Leaf) {
		$node = Join-Path $directory 'node.exe'
		if (-not (Test-Path -LiteralPath $node -PathType Leaf)) { $node = (Get-Command node -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source }
		return [pscustomobject]@{ FileName = $node; Prefix = @($entryPoint) }
	}
	if ($command.CommandType -eq 'ExternalScript') {
		return [pscustomobject]@{ FileName = (Get-Process -Id $PID).Path; Prefix = @('-NoProfile', '-NonInteractive', '-File', $command.Source) }
	}
	if ($command.Source -match '\.(?:cmd|bat)$') { throw "The edi CLI is only a .cmd file ($($command.Source)): cmd.exe would read the arguments." }
	[pscustomobject]@{ FileName = $command.Source; Prefix = @() }
}

# Runs the edi CLI with the arguments, without input. Returns Code, Output (the text of standard output), and Error. A
# run that does not end in TimeoutSeconds stops, with the code -1.
function Invoke-EdiCli {
	param([string[]]$Arguments, [int]$TimeoutSeconds = 120)
	if (-not $script:paveEdiLauncher) { $script:paveEdiLauncher = Get-EdiLauncher }
	$result = Complete-Native (Start-Native $script:paveEdiLauncher.FileName (@($script:paveEdiLauncher.Prefix) + @($Arguments))) -TimeoutSeconds $TimeoutSeconds
	[pscustomobject]@{ Code = $result.Code; Output = [Text.Encoding]::UTF8.GetString($result.Bytes).Trim(); Error = $result.Error }
}

# Runs the edi CLI, and returns its output; throws "edi could not <What> (exit code <n>): <message>" when it fails, such
# as for DesignJob and InvestigateJob.
function Invoke-EdiCliChecked {
	param([string[]]$Arguments, [string]$What)
	$result = Invoke-EdiCli $Arguments
	if ($result.Code) {
		$message = Get-FirstLine $(if ($result.Error) { $result.Error } else { $result.Output })
		throw "edi could not $What (exit code $($result.Code))$(if ($message) { ": $message" } else { '.' })"
	}
	$result.Output
}

# ---- Tasks ----
# GetAspectTaskPR and GetReviewTaskPR read tasks and their notes, and TakeTask assigns and suspends a task. They write
# their progress and problems to stderr, so that their output holds only their result.

# Whether Open-PaveTaskSession has started EdiLogin: it does so once in a run.
$paveLoginTried = $false

# Starts EdiLogin of the scripts folder and waits for it. Returns whether it completed the sign-in.
function Invoke-EdiLoginProcess {
	$loginScript = Join-Path (Split-Path $PSScriptRoot) 'EdiLogin.ps1'
	if (-not (Test-Path -LiteralPath $loginScript -PathType Leaf)) { return $false }
	$startInfo = [System.Diagnostics.ProcessStartInfo]::new((Get-Process -Id $PID).Path)
	foreach ($argument in '-NoProfile', '-File', $loginScript) { $startInfo.ArgumentList.Add($argument) }
	$startInfo.UseShellExecute = $false
	# With redirected output, the messages of EdiLogin go to stderr, so that the output holds only the result.
	$startInfo.RedirectStandardOutput = [Console]::IsOutputRedirected
	$process = [System.Diagnostics.Process]::Start($startInfo)
	try {
		if ($startInfo.RedirectStandardOutput) {
			# The programs that EdiLogin starts, such as Edge, get its output too and can keep it open after EdiLogin
			# ends, so the reading stops 2 seconds after the end of EdiLogin. Short waits keep Ctrl+C responsive.
			$ended = $null
			$line = $process.StandardOutput.ReadLineAsync()
			while ($true) {
				if ($line.Wait(200)) {
					if ($null -eq $line.Result) { break }
					[Console]::Error.WriteLine($line.Result)
					$line = $process.StandardOutput.ReadLineAsync()
				} elseif ($process.HasExited) {
					if (-not $ended) { $ended = [datetime]::UtcNow } elseif (([datetime]::UtcNow - $ended).TotalSeconds -ge 2) { break }
				}
			}
		}
		$process.WaitForExit()
		$process.ExitCode -eq 0
	} finally {
		$process.Dispose()
	}
}

# Opens a Glow session with the token of the edi CLI for the Command, such as GetAspectTaskPR. When ediProd no longer
# accepts the token, EdiLogin signs in again, once in a run, unless NoLogin.
function Open-PaveTaskSession {
	param([string]$Command, [switch]$NoLogin)
	$session = Open-GlowSession
	if ($session) { return $session }
	# edi rewrites its token file when it renews the token, also in another run, so a read at that moment finds no token.
	Start-Sleep -Seconds 1
	$session = Open-GlowSession
	if ($session) { return $session }
	if ($NoLogin) { throw "ediProd does not accept the sign-in of the edi CLI. Run EdiLogin or 'edi login', then run $Command again." }
	if ($script:paveLoginTried) { throw 'ediProd does not accept the sign-in of the edi CLI after EdiLogin.' }
	$script:paveLoginTried = $true
	$warning = 'Warning: ediProd does not accept the sign-in of the edi CLI. Starting EdiLogin.'
	[Console]::Error.WriteLine($(if ([Console]::IsErrorRedirected -or $env:NO_COLOR) { $warning } else { "$([char]27)[33m$warning$([char]27)[0m" }))
	if (-not (Invoke-EdiLoginProcess)) { throw "ediProd does not accept the sign-in of the edi CLI, and EdiLogin did not complete the sign-in. Run 'edi login', then run $Command again." }
	$session = Open-GlowSession
	if (-not $session) { throw 'ediProd does not accept the sign-in of the edi CLI after EdiLogin.' }
	$session
}

# Returns the HTML of the notes of a task. NotFound is the error for a task that ediProd does not have, and Command
# the name of the reader in the error for data in another form. An ended session throws UnauthorizedAccessException.
function Read-PaveTaskNotes {
	param([object]$Session, [string]$TaskId, [string]$NotFound, [string]$Command)
	$response = Wait-GlowResponse (Send-GlowRequest $Session 'GET' "/cw1api/pave/tasks/$TaskId/notes")
	if ($response.Status -eq 401) { throw [System.UnauthorizedAccessException]::new($paveSessionEnded) }
	if ($response.Status -eq 422 -and $response.Text -match 'task-not-found') { throw $NotFound }
	if ($response.Status -ge 300) {
		$message = Get-GlowMessage $response.Text
		throw "ediProd could not return the notes of the task (HTTP $($response.Status))$(if ($message) { ": $message" } else { '.' })"
	}
	try {
		$data = ConvertFrom-Json -InputObject $response.Text
	} catch {
		throw "ediProd returned the notes of the task in a form that $Command cannot read."
	}
	[string]$data.content
}

# The text of the notes: a link becomes its address, and a paragraph or a line break ends a line.
function ConvertFrom-PaveNotesHtml {
	param([string]$Html)
	$text = [regex]::Replace($Html, '(?is)<a\b[^>]*?\bhref\s*=\s*(["''])(.*?)\1[^>]*>.*?</a>', ' $2 ')
	$text = [regex]::Replace($text, '(?i)<br\s*/?>|</(?:p|div|li|tr|h[1-6])\s*>', "`n")
	$text = [regex]::Replace($text, '<[^>]*>', '')
	[Net.WebUtility]::HtmlDecode($text)
}

# The records of an OData query of the Glow API, such as /odata/BufferManagement/BMWorkflowTasks, in the first page of
# the result: a Filter or a Top keeps the result small. What names the data in errors. An ended session throws
# UnauthorizedAccessException.
function Get-PaveODataRecords {
	param([object]$Session, [string]$Path, [string]$Filter, [string[]]$Select, [string]$OrderBy, [int]$Top, [string]$What)
	$query = @(
		if ($Filter) { "`$filter=$([uri]::EscapeDataString($Filter))" }
		if ($Select) { "`$select=$($Select -join ',')" }
		if ($OrderBy) { "`$orderby=$([uri]::EscapeDataString($OrderBy))" }
		if ($Top) { "`$top=$Top" }
	)
	$data = Invoke-Glow -Session $Session -Method 'GET' -Path "$Path$(if ($query) { "?$($query -join '&')" })" -What $What
	if ($null -eq $data -or $data.value -isnot [array]) { throw "ediProd returned $What in a form that cannot be read." }
	$data.value
}

# A work item by its number, such as WI01234567, its key, or its ediProd link: Key, Number, Title, and Link. $null when
# ediProd has no such work item. A text that is none of these throws.
function Get-PaveWorkItem {
	param([object]$Session, [string]$Value)
	$text = ([string]$Value).Trim()
	$filter = if ($text -match "^(?:https?://\S*?/WorkItem/)?($paveGuidPattern)(?:[/?#]\S*)?$") {
		"WKI_PK eq $($Matches[1].ToLowerInvariant())"
	} elseif ($text -match '^WI\d{5,}$') {
		"WKI_WorkItemNumber eq '$($text.ToUpperInvariant())'"
	} else {
		throw "'$Value' is not the number, the key, or the ediProd link of a work item."
	}
	$row = @(Get-PaveODataRecords $Session '/odata/BufferManagement/WorkItems' -Filter $filter -Select 'WKI_PK', 'WKI_WorkItemNumber', 'WKI_Summary' -Top 1 -What 'the work item') | Select-Object -First 1
	if (-not $row) { return $null }
	$key = ([string]$row.WKI_PK).ToLowerInvariant()
	[pscustomobject]@{ Key = $key; Number = ConvertTo-PaveText $row.WKI_WorkItemNumber; Title = ConvertTo-PaveText $row.WKI_Summary; Link = "$paveLinkBase/WorkItem/$($key)?lang=en-gb" }
}

# The OData record of a task: P9_PK, P9_ParentID (the job), P9_FH_ProcessHeader (the workflow), P9_Type, and
# P9_Description. $null when ediProd has no such task. TaskId is a GUID.
function Get-PaveTask {
	param([object]$Session, [string]$TaskId)
	@(Get-PaveODataRecords $Session '/odata/BufferManagement/BMWorkflowTasks' -Filter "P9_PK eq $TaskId" -Select 'P9_PK', 'P9_ParentID', 'P9_FH_ProcessHeader', 'P9_Type', 'P9_Description' -What 'the task') |
		Where-Object { [string]$_.P9_PK -eq $TaskId } | Select-Object -First 1
}

# Does an action of the lifecycle of a task, as edi does: claim (assign the task to the user of the sign-in), start,
# suspend, or resume. An ended session throws UnauthorizedAccessException.
function Invoke-PaveTaskAction {
	param([object]$Session, [string]$TaskId, [ValidateSet('claim', 'start', 'suspend', 'resume')][string]$Action)
	$response = Wait-GlowResponse (Send-GlowRequest $Session 'POST' "/cw1api/pave/tasks/$TaskId/$Action" '{}')
	if ($response.Status -eq 401) { throw [System.UnauthorizedAccessException]::new($paveSessionEnded) }
	if ($response.Status -ge 300) {
		$message = Get-GlowMessage $response.Text
		throw "ediProd did not do the action '$Action' (HTTP $($response.Status))$(if ($message) { ": $message" } else { '.' })"
	}
}

# ---- Review outcomes ----
# CompleteReview and AddQuestionTask change review tasks through the API of the dialogs of ediProd: they close a quality
# containment barrier (a review task) with its answer, create tasks, and move tasks into other sequence groups.

# Sends a change to ediProd: the Body object goes as JSON, with POST or the given Method; a $null Body sends no content,
# such as for DELETE. Returns the answer as an object, or $null. What names the change in errors, such as "complete the
# task". An ended session throws UnauthorizedAccessException.
function Invoke-PaveChange {
	param([object]$Session, [string]$Path, [object]$Body, [string]$What, [ValidateSet('POST', 'PUT', 'DELETE')][string]$Method = 'POST')
	$request = if ($null -eq $Body) { Send-GlowRequest $Session $Method $Path } else { Send-GlowRequest $Session $Method $Path (ConvertTo-Json -InputObject $Body -Depth 8 -Compress) }
	$response = Wait-GlowResponse $request
	if ($response.Status -eq 401) { throw [System.UnauthorizedAccessException]::new($paveSessionEnded) }
	if ($response.Status -ge 300) {
		$message = Get-GlowMessage $response.Text
		throw "ediProd did not $What (HTTP $($response.Status))$(if ($message) { ": $message" } else { '.' })"
	}
	if ([string]::IsNullOrWhiteSpace($response.Text)) { return $null }
	try { ConvertFrom-Json -InputObject $response.Text -Depth 64 -DateKind String } catch { $null }
}

# The fields of a task that the review commands read.
$paveTaskFields = 'P9_PK', 'P9_Sequence', 'P9_Type', 'P9_Status', 'P9_Description', 'P9_GS_NKAssignedStaffMember', 'P9_SystemCreateTimeUtc', 'P9_FH_ProcessHeader', 'P9_ParentID'

# The record of a task with the fields of the review commands, or $null when ediProd has no such task.
function Get-PaveReviewTask {
	param([object]$Session, [string]$TaskId)
	@(Get-PaveODataRecords $Session '/odata/BufferManagement/BMWorkflowTasks' -Filter "P9_PK eq $TaskId" -Select $paveTaskFields -What 'the task') |
		Where-Object { [string]$_.P9_PK -eq $TaskId } | Select-Object -First 1
}

# The tasks of an OData filter with the fields of the review commands, in the order of ediProd: the sequence, the
# description, and the task number, whose order is the order of creation (OData does not give the number). What names
# the tasks in errors.
function Read-PaveTaskPages {
	param([object]$Session, [string]$Filter, [string]$What)
	$tasks = [System.Collections.Generic.List[object]]::new()
	# Pages of 50, the page size of the server, in a stable order.
	for ($skip = 0; $skip -lt 2000; $skip += 50) {
		$query = "`$filter=$([uri]::EscapeDataString($Filter))&`$select=$($paveTaskFields -join ',')&`$orderby=$([uri]::EscapeDataString('P9_Sequence,P9_PK'))&`$top=50&`$skip=$skip"
		$page = @((Invoke-Glow $Session 'GET' "/odata/BufferManagement/BMWorkflowTasks?$query" -What $What).value | Where-Object { $_ })
		$tasks.AddRange($page)
		if ($page.Count -lt 50) { break }
	}
	@($tasks | Sort-Object { [int]$_.P9_Sequence }, { [string]$_.P9_Description }, { [string]$_.P9_SystemCreateTimeUtc })
}

# The tasks of a workflow in the order of ediProd.
function Get-PaveWorkflowTasks {
	param([object]$Session, [string]$WorkflowId)
	$guid = [guid]::Empty
	if (-not [guid]::TryParse($WorkflowId, [ref]$guid)) { throw "The task has no workflow." }
	Read-PaveTaskPages $Session "P9_FH_ProcessHeader eq $guid" 'the tasks of the workflow'
}

# The tasks of all workflows of a job, by their sequences. JobId is P9_ParentID of a task of the job.
function Get-PaveJobTasks {
	param([object]$Session, [string]$JobId)
	$guid = [guid]::Empty
	if (-not [guid]::TryParse($JobId, [ref]$guid)) { throw "The task has no job." }
	Read-PaveTaskPages $Session "P9_ParentID eq $guid" 'the tasks of the job'
}

# The types of the coding tasks: Coding of Functionality (CDF) and Coding (COD), such as Test Driven Development.
$paveCodingTaskTypes = 'CDF', 'COD'

# The last closed coding task (CDF or COD) with an assignee before a review task in its workflow: the work under review.
# Without a closed one, the last cancelled one (CAN), such as of a developer who cancelled the task after the work. Its
# assignee is the developer, also when another developer did the earlier coding tasks. $null when the workflow has
# neither.
function Find-PaveCodingTask {
	param([object[]]$Tasks, [object]$ReviewTask)
	$before = @($Tasks | Where-Object { $_.P9_Type -in $paveCodingTaskTypes -and [int]$_.P9_Sequence -lt [int]$ReviewTask.P9_Sequence -and $_.P9_GS_NKAssignedStaffMember })
	$closed = @($before | Where-Object { $_.P9_Status -eq 'CLS' }) | Select-Object -Last 1
	if ($closed) { return $closed }
	@($before | Where-Object { $_.P9_Status -eq 'CAN' }) | Select-Object -Last 1
}

# The key of a staff member from the staff code, as edi finds it.
function Find-PaveStaffId {
	param([object]$Session, [string]$Code)
	$records = Invoke-Glow $Session 'GET' "/PAVE/staffs/search?query=$([uri]::EscapeDataString("($Code)"))" -What "the staff member $Code"
	foreach ($record in $records) {
		if ([string]$record.code -eq $Code -and $record.staffId) { return [string]$record.staffId }
	}
	throw "ediProd has no staff member $Code."
}

# Moves a task into the sequence group Sequence of its workflow, as the board does. Tasks is the list of
# Get-PaveWorkflowTasks: ediProd refuses the move, without a change, when the neighbours of the task in it are different.
function Move-PaveTaskToGroup {
	param([object]$Session, [object[]]$Tasks, [object]$Task, [int]$Sequence)
	$index = [array]::IndexOf(@($Tasks | ForEach-Object { [string]$_.P9_PK }), [string]$Task.P9_PK)
	if ($index -lt 0) { throw "The task $($Task.P9_PK) is not in its workflow." }
	$body = [ordered]@{
		ActualSequence = [int]$Task.P9_Sequence
		ActualPreviousTaskId = $(if ($index -gt 0) { [string]$Tasks[$index - 1].P9_PK })
		ActualNextTaskId = $(if ($index -lt $Tasks.Count - 1) { [string]$Tasks[$index + 1].P9_PK })
	}
	$null = Invoke-PaveChange $Session "/cw1api/pave/workflows/$($Task.P9_FH_ProcessHeader)/groups/$Sequence/tasks/$($Task.P9_PK)" $body "move the task $($Task.P9_Sequence) $($Task.P9_Description) to the sequence $Sequence"
}

# A task as the API of PAVE gives it, as edi reads it: description, type, status, capability (capabilityId, code, and
# displayName) and staff (staffId and code), each $null when the task has none.
function Get-PaveTaskDetails {
	param([object]$Session, [string]$TaskId)
	Invoke-Glow $Session 'GET' "/pave/tasks/$TaskId" -What "the task $TaskId"
}

# Gives a task another description (its title), as edi task update does: ediProd changes it only while the description has
# the hash that the change read.
function Set-PaveTaskDescription {
	param([object]$Session, [string]$TaskId, [string]$Description)
	$current = Invoke-Glow $Session 'GET' "/pave/tasks/$TaskId/description" -What "the description of the task $TaskId"
	if (-not $current.hash) { throw "ediProd returned the description of the task $TaskId without its hash." }
	$null = Invoke-PaveChange $Session "/cw1api/pave/tasks/$TaskId/description" ([ordered]@{ PreviousHash = [string]$current.hash; NewDescription = $Description }) "give the task $TaskId the title ""$Description"""
}

# The text of HTML for a comparison: the characters of the entities, one space for each run of white space, and one mark
# (U+0001) for each run of tags. ediProd can keep the notes in another form of the same HTML, such as with &#39; as
# &apos;, with <br> as <br />, or with line breaks between the tags. The marks keep the ends of the paragraphs: a shorter
# answer is not a part of a longer one.
function ConvertTo-PaveNotesText {
	param([string]$Html)
	$text = [Net.WebUtility]::HtmlDecode(($Html -replace '<[^>]*>', "`u{1}")) -replace '\s+', ' '
	($text -replace ' ?\x01[ \x01]*', "`u{1}").Trim(' ')
}

# Markdown as the basic HTML of the notes and the descriptions of ediProd (paragraphs, lists, bold, code, and links):
# pandoc, or else a simple conversion. The headings become bold paragraphs. InvestigateJob publishes its report with it,
# and FinishTriage the result of a triage.
function ConvertTo-EdiHtml {
	param([string]$Markdown)
	$pandoc = Find-Program 'pandoc'
	$html = $null
	if ($pandoc) {
		$temp = Join-Path ([IO.Path]::GetTempPath()) "edi-html-$([guid]::NewGuid().ToString('N')).md"
		try {
			[IO.File]::WriteAllText($temp, $Markdown, [Text.UTF8Encoding]::new($false))
			# No highlight of a code block with a language, such as sql: ediProd keeps the notes as RTF, which drops its
			# spans and anchors, so that a run again would not find the notes that it added. Pandoc 3.8 and later warn that
			# --no-highlight is old (--syntax-highlighting=none), but do it.
			$result = Invoke-Native $pandoc @('-f', 'gfm', '-t', 'html', '--wrap=none', '--no-highlight', $temp) -TimeoutSeconds 60
			if (-not $result.Code) { $html = [Text.Encoding]::UTF8.GetString($result.Bytes) }
		} finally {
			# Remove-Item would keep the file with -WhatIf.
			try { [IO.File]::Delete($temp) } catch { }
		}
	}
	if (-not $html) {
		$encode = { param($text) $value = [Net.WebUtility]::HtmlEncode($text); $value = [regex]::Replace($value, '\*\*(.+?)\*\*', '<strong>$1</strong>'); $value = [regex]::Replace($value, '`([^`]+)`', '<code>$1</code>'); [regex]::Replace($value, '\[([^\]]+)\]\((https?://[^)\s]+)\)', '<a href="$2">$1</a>') }
		$parts = [System.Collections.Generic.List[string]]::new()
		$list = $false
		foreach ($line in ($Markdown -split '\r?\n')) {
			if ($line -match '^\s*[-*]\s+(.*)$') {
				if (-not $list) { $parts.Add('<ul>'); $list = $true }
				$parts.Add("<li>$(& $encode $Matches[1])</li>")
				continue
			}
			if ($list) { $parts.Add('</ul>'); $list = $false }
			if ($line -match '^#{1,6}\s+(.*)$') { $parts.Add("<h3>$(& $encode $Matches[1])</h3>") }
			elseif ($line.Trim()) { $parts.Add("<p>$(& $encode $line.Trim())</p>") }
		}
		if ($list) { $parts.Add('</ul>') }
		$html = $parts -join ''
	}
	$html = [regex]::Replace($html, '(?is)<h([1-6])[^>]*>(.*?)</h\1>', '<p><strong>$2</strong></p>')
	# The attributes id and class of the tags go; a text such as `id="1"` of a code stays.
	$html = [regex]::Replace($html, '(?<=<[A-Za-z][^<>]*)\s(?:id|class)="[^"]*"', '')
	# The line breaks of a code block, such as of a log, are its content: they become <br />. The other line breaks go:
	# between the tags, and as a space in a text.
	$html = [regex]::Replace($html, '(?is)<pre\b[^>]*>.*?</pre>', { param($block) ($block.Value -replace '\r?\n(?=</code>|</pre>)', '') -replace '\r?\n', '<br />' })
	(($html -replace '>\s*\r?\n\s*<', '><') -replace '\s*\r?\n\s*', ' ').Trim()
}

# Adds HTML to the end of the notes of a task through the API of the notes: ediProd changes them only while they have the
# hash that the change read. Add-PaveTaskNotesLink adds one link before the notes instead. Returns $false, without a
# change, when the notes have that HTML already, also in another form (ConvertTo-PaveNotesText), such as after a run
# again; else $true.
function Add-PaveTaskNotes {
	param([object]$Session, [string]$TaskId, [string]$Html)
	$current = Invoke-Glow $Session 'GET' "/cw1api/pave/tasks/$TaskId/notes" -What "the notes of the task $TaskId"
	$content = [string]$current.content
	if ($content.Contains($Html) -or (ConvertTo-PaveNotesText $content).Contains((ConvertTo-PaveNotesText $Html))) { return $false }
	$null = Invoke-PaveChange $Session "/cw1api/pave/tasks/$TaskId/notes" ([ordered]@{ PreviousHash = [string]$current.hash; NewNotes = "$content$Html" }) "add to the notes of the task $TaskId"
	$true
}

# Gives a task its required capability, as edi task assign does with a capability code. The assignee stays: ediProd
# (TryAssignToCapability of the TaskService of PAVE.Service in CargoWise) changes only the capability.
function Set-PaveTaskCapability {
	param([object]$Session, [string]$TaskId, [string]$CapabilityId, [string]$Code)
	$null = Invoke-PaveChange $Session "/cw1api/pave/tasks/$TaskId/assignment/capability" ([ordered]@{ CapabilityId = $CapabilityId }) "give the task $TaskId the capability $Code" -Method 'PUT'
}

# Removes the assignee of a task (TryDeleteAssignmentStaff of the TaskService of PAVE.Service in CargoWise): the task keeps
# its capability, ediProd gives it the status OPN, and a staff member with the capability takes it from the board.
function Remove-PaveTaskStaff {
	param([object]$Session, [string]$TaskId)
	$null = Invoke-PaveChange $Session "/cw1api/pave/tasks/$TaskId/assignment/staff" $null "remove the assignee of the task $TaskId" -Method 'DELETE'
}

# A task line for messages, such as "157 Coding of Functionality (MRW, CLS)".
function Format-PaveTask {
	param([object]$Task, [switch]$OmitStatus)
	$details = @(
		if ($Task.P9_GS_NKAssignedStaffMember) { $Task.P9_GS_NKAssignedStaffMember }
		if (-not $OmitStatus -and $Task.P9_Status) { $Task.P9_Status }
	) -join ', '
	"$($Task.P9_Sequence) $(ConvertTo-PaveText $Task.P9_Description)$(if ($details) { " ($details)" })"
}

# The answer of PAVE for the job with this key, such as the key of the PAVE incident in the link of an incident, or the
# job of a task (P9_ParentID): its code (the number of the job) and its status. $null when PAVE has no job with the key
# (HTTP 404 or 422); another failure, such as HTTP 503, throws, so that the run does not report a job that exists as
# missing.
function Get-PaveJob {
	param([object]$Session, [string]$Key)
	try {
		Invoke-Glow $Session 'GET' "/PAVE/jobs/$Key/by-entity-id" -What "the PAVE job $Key"
	} catch [System.UnauthorizedAccessException] {
		throw
	} catch {
		if ($_.Exception.Message -match '\(HTTP (?:404|422)\)') { return $null }
		throw
	}
}

# The job of a workflow, such as WI01118777 or CS01234567, or $null. Only a GUID goes into a query. The OData set of the
# workflows has no workflow of an incident: then the PAVE job of JobId, the job of the task (P9_ParentID), gives the
# number.
function Get-PaveWorkflowJob {
	param([object]$Session, [object]$WorkflowId, [object]$JobId)
	$guid = [guid]::Empty
	if ([guid]::TryParse([string]$WorkflowId, [ref]$guid)) {
		$header = @(Get-PaveODataRecords $Session '/odata/BufferManagement/ProcessHeaders' -Filter "FH_PK eq $guid" -Select 'FH_PK', 'FH_JobCode' -Top 1 -What 'the workflow of the task') | Select-Object -First 1
		$code = ConvertTo-PaveText $header.FH_JobCode
		if ($code) { return $code }
	}
	if (-not [guid]::TryParse([string]$JobId, [ref]$guid)) { return $null }
	ConvertTo-PaveText (Get-PaveJob $Session $guid.ToString()).code
}

# ---- Completion and notes of a task ----
# FinishPatchback completes the Manually Patch task of a patch, and adds the link of its pull request to the notes of the
# review and DAT tasks after it.

# The completion check of a task, as the Complete dialog of ediProd reads it: isContainmentBarrierAnswerRequired (with
# containmentBarrierDetails for a review task), actualDurationInMinutes, and isActualDurationRequired.
function Get-PaveTaskCompletionCheck {
	param([object]$Session, [string]$TaskId)
	Invoke-Glow $Session 'GET' "/cw1api/pave/tasks/$TaskId/complete/pre-check" -What 'the completion check of the task'
}

# Completes a task without a quality containment barrier, such as a coding task, with its actual duration in minutes.
# A review task needs the answer of its containment barrier: the call throws before a change, and CompleteReview
# completes such a task. It does not start the task: ediProd completes a working, suspended, or assigned task that has
# an assignee or a group (TryComplete of the TaskLifecycleService of PAVE.Service in CargoWise), and refuses another one.
function Complete-PaveTask {
	param([object]$Session, [string]$TaskId, [int]$Minutes)
	$check = Get-PaveTaskCompletionCheck $Session $TaskId
	if ($check.isContainmentBarrierAnswerRequired) { throw "The task $TaskId needs the answer of a containment barrier: ediProd does not complete it with only a duration." }
	$null = Invoke-PaveChange $Session "/cw1api/pave/tasks/$TaskId/complete" ([ordered]@{ ActualDurationInMinutes = $Minutes }) 'complete the task'
}

# Whether the notes of a task have a link: its address, not as the start of a longer address, such as the address of the
# pull request 123 in the link of the pull request 1234. The rest of a link, such as /files, counts as the link.
function Test-PaveTaskNotesLink {
	param([object]$Session, [string]$TaskId, [string]$Url)
	$notes = Read-PaveTaskNotes $Session $TaskId "ediProd has no task $TaskId." 'Test-PaveTaskNotesLink'
	foreach ($form in @($Url, [Net.WebUtility]::HtmlEncode($Url) | Select-Object -Unique)) {
		if ([regex]::IsMatch($notes, "$([regex]::Escape($form))(?![\w-])", 'IgnoreCase')) { return $true }
	}
	$false
}

# Adds a link to the notes of a task, once: a paragraph with the link and its Title (or else its address), as
# Common\DesignJob.ps1 adds the link of a pull request (edi task notes append, which puts the paragraph before the notes
# that the task has). Returns whether it added the link: $false when the notes have the address already.
function Add-PaveTaskNotesLink {
	param([object]$Session, [string]$TaskId, [string]$Url, [string]$Title)
	if (Test-PaveTaskNotesLink $Session $TaskId $Url) { return $false }
	$label = [Net.WebUtility]::HtmlEncode($(if ($Title) { $Title } else { $Url }))
	$null = Invoke-EdiCliChecked @('task', 'notes', 'append', $TaskId, '--content', "<p><a href=""$([Net.WebUtility]::HtmlEncode($Url))"">$label</a></p>") "add the link $Url to the notes of the task $TaskId"
	$true
}

# ---- Job folders ----
# The folder of an ediProd job in the temp folder of the user: ediProd.WIs\<number>_<title>, such as
# WI01118777_CCA_Control_Tower_EDW_Foundation. It holds Context\ (GetContext), GitHub.PRs\<repository>\<number>\
# (GetPR -Job), and Review\ (AspectReview), which no script deletes.

# The name of a new folder: the number, and the words of the title without the number, joined by "_", 40 characters at
# most, cut after a word. A short name keeps the paths of the files in the folder below 260 characters. The words are
# ASCII, letters without their accents: a script gets the path of the folder from the output of another PowerShell,
# whose encoding can be a code page.
function ConvertTo-JobFolderName {
	param([string]$Number, [string]$Title)
	# The title of a pull request starts with the number, such as "WI01118777 - Name".
	$text = [string]$Title -replace "^\s*\[?$([regex]::Escape($Number))\]?[\s\-:_–—]*", ''
	$text = [regex]::Replace($text.Normalize([Text.NormalizationForm]::FormD), '\p{Mn}', '')
	$name = ''
	foreach ($word in @([regex]::Matches($text, '[A-Za-z0-9]+') | ForEach-Object Value)) {
		$next = if ($name) { "$($name)_$word" } else { $word }
		if ($next.Length -gt 40) {
			if (-not $name) { $name = $word.Substring(0, 40) }
			break
		}
		$name = $next
	}
	if ($name) { "$($Number)_$name" } else { $Number }
}

# The folder of a job that exists, or $null. A run finds the folder by the number, whatever its title.
function Find-JobFolder {
	param([string]$Number)
	if ($Number -notmatch '^[A-Za-z0-9-]+\z') { throw "'$Number' is not the number of an ediProd job." }
	$root = Join-Path (Get-WorkDataFolder) 'ediProd.WIs'
	$folder = Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
		Where-Object { $_.Name -eq $Number -or $_.Name.StartsWith("$($Number)_", [StringComparison]::OrdinalIgnoreCase) } |
		Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1
	if ($folder) { $folder.FullName }
}

# The folder of a job, which the call creates when it is missing. A run finds the folder by the number: the title only
# names a new folder. Thus a folder keeps its name when the title changes, and no rename breaks a run that writes into it.
function Get-JobFolder {
	param([string]$Number, [string]$Title)
	# The number goes into a filter of the file system and into the name of a lock: a job number, or the key of a task.
	if ($Number -notmatch '^[A-Za-z0-9-]+\z') { throw "'$Number' is not the number of an ediProd job." }
	$root = Join-Path (Get-WorkDataFolder) 'ediProd.WIs'
	# Two runs that find no folder at the same time would make two folders.
	$lock = [System.Threading.Mutex]::new($false, (Get-SharedLockName "ediProd.WIs.$($Number.ToUpperInvariant())"))
	$locked = $false
	try {
		try { $locked = $lock.WaitOne(30000) } catch [System.Threading.AbandonedMutexException] { $locked = $true }
		$folder = Find-JobFolder $Number
		if ($folder) { return $folder }
		$path = Join-Path $root (ConvertTo-JobFolderName $Number $Title)
		$null = New-Item -ItemType Directory -Path $path -Force
		$path
	} finally {
		if ($locked) { $lock.ReleaseMutex() }
		$lock.Dispose()
	}
}

# The text after the number of a job in a title, such as the title of a pull request, or $null when the title does not
# contain the number.
function Get-JobTitle {
	param([string]$Number, [string]$Text)
	$match = [regex]::Match([string]$Text, "(?<![A-Za-z0-9])$([regex]::Escape($Number))(?!\d)", 'IgnoreCase')
	if ($match.Success) { $Text.Substring($match.Index + $match.Length) }
}
