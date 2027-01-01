# The Windows side of the Crikey requests of the scripts in WSL (New-CrikeyClient of Common\Crikey.ps1). Crikey accepts
# only the Windows sign-in, which a program of Linux does not have: pwsh.exe runs this file and sends the requests. It
# gets one line of JSON for each request on standard input: method, url, and for a request with content its type and its
# body in base64. It writes one line for each answer: status, location, type, and body in base64, or error, the reason
# why Crikey did not answer. It ends at the end of standard input. No port is open: only the pipe of the caller can use
# the sign-in.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Crikey.ps1')
[Console]::InputEncoding = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

$client = New-CrikeyClient
while ($null -ne ($line = [Console]::In.ReadLine())) {
	$message = $null
	$response = $null
	$answer = try {
		$request = $line | ConvertFrom-Json
		$message = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::new($request.method), [uri]$request.url)
		if ($null -ne $request.body) {
			$message.Content = [System.Net.Http.ByteArrayContent]::new([Convert]::FromBase64String($request.body))
			if ($request.type) { $message.Content.Headers.ContentType = [System.Net.Http.Headers.MediaTypeHeaderValue]::Parse($request.type) }
		}
		$response = $client.SendAsync($message).GetAwaiter().GetResult()
		[ordered]@{
			status = [int]$response.StatusCode
			location = [string]$response.Headers.Location
			type = [string]$response.Content.Headers.ContentType
			body = [Convert]::ToBase64String($response.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult())
		}
	} catch {
		@{ error = $_.Exception.GetBaseException().Message }
	} finally {
		if ($response) { $response.Dispose() }
		if ($message) { $message.Dispose() }
	}
	[Console]::Out.WriteLine((ConvertTo-Json -Compress -EscapeHandling EscapeNonAscii -InputObject $answer))
	[Console]::Out.Flush()
}
