# PAVE buffer boards through the Glow API, with the sign-in of the edi CLI. Used by board and GetWIs -Board; GetWI-Context
# uses its Glow sessions and requests.
# edi reads boards through the same API, but it drops the buffer penetration that orders the cards of a zone,
# and the estimates, tags, and job keys.

$paveGlowBaseUrl = 'https://webservices.wisetechglobal.com/Glow'
$paveLinkBase = 'https://ediprod.cw.wisetechglobal.com/link/ShowEditForm'
$paveGuidPattern = '[0-9A-Fa-f]{8}-(?:[0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12}'
$paveLegacyHint = 'edi and the PAVE API read only boards of the new PAVE (Productivity Portal), not legacy Visual Boards; use the PAVE board of the same team.'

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
	if ($response.Status -eq 401) { throw [System.UnauthorizedAccessException]::new('ediProd ended the session.') }
	if ($response.Status -ge 300) { throw "ediProd could not return $What (HTTP $($response.Status)): $(Get-GlowMessage $response.Text)" }
	if ([string]::IsNullOrWhiteSpace($response.Text)) { return $null }
	ConvertFrom-Json -InputObject $response.Text -Depth 64 -NoEnumerate -DateKind String
}

# Opens a Glow session with the edi token, as edi does. Returns $null when there is no token or ediProd rejects it.
function Open-GlowSession {
	$token = $null
	try {
		$token = ([IO.File]::ReadAllText((Join-Path $env:USERPROFILE '.glow\token.json')) | ConvertFrom-Json).authenticationToken
	} catch {
		return $null
	}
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
