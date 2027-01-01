# The bridge of the Crikey requests from WSL to Windows: New-CrikeyBridgeHandler of Common\Crikey.ps1 with
# Common\CrikeyBridge.linux.cs, and Common\CrikeyBridge.ps1, the other side. The two sides run in PowerShell of this
# system. The other side is a scratch copy with a client without a sign-in, and a local HTTP server of the test gives the
# answers: no request goes to Crikey, and no program of Windows starts from WSL.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'CrikeyBridge'
$null = Set-TestEnvironment $root
$copy = Copy-TestScripts (Join-Path $root 'scripts')
. $testBarrier
. (Join-Path $copy 'Common\common.ps1')

# ---- The stubs ----
$testPwsh = (Get-Process -Id $PID).Path
$bridges = Join-Path $root 'bridges'
$null = New-Item -ItemType Directory -Force $bridges
Copy-Item -LiteralPath (Join-Path $copy 'Common\CrikeyBridge.ps1') -Destination $bridges
Set-Content -LiteralPath (Join-Path $bridges 'Crikey.ps1') -Encoding utf8 -Value @"
[IO.File]::AppendAllText('$(Join-Path $root 'starts.txt')', "`$PID``n")
function New-CrikeyClient {
	`$handler = [System.Net.Http.HttpClientHandler]::new()
	`$handler.AllowAutoRedirect = `$false
	[System.Net.Http.HttpClient]::new(`$handler)
}
"@
$script:bridge = Join-Path $bridges 'CrikeyBridge.ps1'
$script:windowsPwsh = $testPwsh
function Get-TestWindowsPwsh { $script:windowsPwsh }
Set-Alias Get-WindowsPwsh Get-TestWindowsPwsh -Scope Global
function ConvertTo-WindowsPath { param([string]$Path) $script:bridge }
function New-TestClient {
	$client = [System.Net.Http.HttpClient]::new((New-CrikeyBridgeHandler))
	$client.Timeout = [timespan]::FromSeconds(30)
	$client
}

# ---- The server ----
$probe = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
$probe.Start()
$port = $probe.LocalEndpoint.Port
$probe.Stop()
$listener = [System.Net.HttpListener]::new()
$listener.Prefixes.Add("http://localhost:$port/")
$listener.Start()
$server = [powershell]::Create().AddScript({
	param($listener)
	while ($listener.IsListening) {
		$context = try { $listener.GetContext() } catch { break }
		$path = $context.Request.Url.AbsolutePath
		$text = switch -Wildcard ($path) {
			'/api/aspectreview' { '{"AspectInfo":{"Name":"Aspect — ждёт"}}' }
			'/api/aspectreview/saveAspectData' { "$($context.Request.HttpMethod)|$($context.Request.ContentType)|" + [IO.StreamReader]::new($context.Request.InputStream, [Text.Encoding]::UTF8).ReadToEnd() }
			'/denied' { $context.Response.StatusCode = 401; 'denied' }
			'/moved' { $context.Response.StatusCode = 302; $context.Response.Headers['Location'] = 'http://other.test/'; '' }
			'/slow' { Start-Sleep -Seconds 3; 'slow' }
			default { $path + $context.Request.Url.Query }
		}
		try {
			$bytes = [Text.Encoding]::UTF8.GetBytes($text)
			$context.Response.ContentType = 'application/json; charset=utf-8'
			$context.Response.OutputStream.Write($bytes, 0, $bytes.Length)
			$context.Response.Close()
		} catch { }
	}
}).AddArgument($listener)
$null = $server.BeginInvoke()
$crikey = [uri]"http://localhost:$port"
$id = '11111111-2222-3333-4444-555555555555'
function Show-Response { param([object]$Response) ConvertTo-Json $Response -Compress }
function Get-Starts { @(Get-Content -LiteralPath (Join-Path $root 'starts.txt') -ErrorAction SilentlyContinue) }

$client = New-TestClient
try {
	# ---- The answers ----
	$data = Get-AspectReviewData $client $crikey $id
	Assert-Test 'get: the data of the aspect review, with its letters' ($data.AspectInfo.Name -eq 'Aspect — ждёт') (Show-Response $data)
	$content = [System.Net.Http.StringContent]::new('{"Comments":"ждёт"}', [Text.Encoding]::UTF8, 'application/json')
	$r = Read-CrikeyResponse ($client.PostAsync("$($crikey)api/aspectreview/saveAspectData", $content))
	Assert-Test 'post: the server gets the method, the type, and the content' ($r.Status -eq 200 -and $r.Text -eq 'POST|application/json; charset=utf-8|{"Comments":"ждёт"}') (Show-Response $r)
	$r = Read-CrikeyResponse ($client.GetAsync("$($crikey)denied"))
	Assert-Test 'an HTTP error keeps its status and its text' ($r.Status -eq 401 -and $r.Text -eq 'denied' -and -not $r.Error) (Show-Response $r)
	$r = Read-CrikeyResponse ($client.GetAsync("$($crikey)moved"))
	Assert-Test 'a redirect comes back with its location' ($r.Status -eq 302 -and $r.Location -eq 'http://other.test/') (Show-Response $r)

	# ---- More requests, and a request that fails ----
	$tasks = @(1..4 | ForEach-Object { $client.GetAsync("$($crikey)echo?query=a%26b%20$_") })
	$texts = @($tasks | ForEach-Object { (Read-CrikeyResponse $_).Text })
	Assert-Test 'requests at the same time: each gets its own answer, and the query stays' (($texts -join ' ') -eq '/echo?query=a%26b%201 /echo?query=a%26b%202 /echo?query=a%26b%203 /echo?query=a%26b%204') ($texts -join ' ')
	$r = Read-CrikeyResponse ($client.GetAsync('http://localhost:1/'))
	Assert-Test 'no connection: the error has the reason' ($r.Status -eq 0 -and $r.Error -match '^Crikey did not answer: \S' -and $r.Error -notmatch 'the bridge') (Show-Response $r)
	Assert-Test 'one process serves all requests of a client' ((Get-Starts).Count -eq 1) ((Get-Starts) -join ' ')

	# ---- A stopped request ----
	$stop = [System.Threading.CancellationTokenSource]::new(500)
	$r = Read-CrikeyResponse ($client.GetAsync("$($crikey)slow", $stop.Token))
	$next = Read-CrikeyResponse ($client.GetAsync("$($crikey)echo"))
	Assert-Test 'after a stopped request, the next one gets its own answer from a new process' ($r.Status -eq 0 -and $r.Error -and $next.Text -eq '/echo' -and (Get-Starts).Count -eq 2) "$(Show-Response $r) $(Show-Response $next)"
} finally {
	$client.Dispose()
}
$deadline = (Get-Date).AddSeconds(10)
do {
	$running = @(Get-Starts | Where-Object { Get-Process -Id $_ -ErrorAction SilentlyContinue })
	if ($running.Count) { Start-Sleep -Milliseconds 100 }
} while ($running.Count -and (Get-Date) -lt $deadline)
Assert-Test 'the process ends with the client' (-not $running.Count) ($running -join ' ')

# ---- A bridge that does not work ----
$script:bridge = Join-Path $bridges 'broken.ps1'
Set-Content -LiteralPath $script:bridge -Encoding utf8 -Value "[Console]::Error.WriteLine('no sign-in'); exit 3"
$client = New-TestClient
try { $r = Read-CrikeyResponse ($client.GetAsync("$($crikey)echo")) } finally { $client.Dispose() }
Assert-Test 'a bridge without an answer: the error has its exit code and its text' ($r.Error -match 'ended with exit code 3: no sign-in') (Show-Response $r)
$script:windowsPwsh = $null
$problem = try { $null = New-CrikeyBridgeHandler; 'no error' } catch { $_.Exception.Message }
Assert-Test 'without pwsh.exe, the error names it' ($problem -match '^pwsh\.exe of Windows is not on PATH') $problem

$listener.Stop()
$server.Dispose()
Complete-Test
