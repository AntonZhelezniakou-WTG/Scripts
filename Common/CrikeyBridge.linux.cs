// The requests of an HttpClient in WSL through pwsh.exe of Windows, which has the Windows sign-in for Crikey
// (New-CrikeyClient of Crikey.ps1). CrikeyBridge.ps1 is the other side and describes the lines of JSON. The process
// starts at the first request, serves the requests one at a time, and ends with the HttpClient.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;

public sealed class CrikeyBridgeHandler : HttpMessageHandler {
	private readonly string program;
	private readonly string[] arguments;
	private readonly SemaphoreSlim turn = new SemaphoreSlim(1, 1);
	private Process process;
	private Task<string> problem;

	public CrikeyBridgeHandler(string program, string[] arguments) {
		this.program = program;
		this.arguments = arguments;
	}

	protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellation) {
		await turn.WaitAsync(cancellation).ConfigureAwait(false);
		try {
			var message = new Dictionary<string, string> { ["method"] = request.Method.Method, ["url"] = request.RequestUri.AbsoluteUri };
			if (request.Content != null) {
				message["type"] = request.Content.Headers.ContentType?.ToString();
				message["body"] = Convert.ToBase64String(await request.Content.ReadAsByteArrayAsync(cancellation).ConfigureAwait(false));
			}
			string line;
			try {
				if (process == null) Start();
				await process.StandardInput.WriteLineAsync(JsonSerializer.Serialize(message).AsMemory(), cancellation).ConfigureAwait(false);
				await process.StandardInput.FlushAsync(cancellation).ConfigureAwait(false);
				line = await process.StandardOutput.ReadLineAsync(cancellation).ConfigureAwait(false);
				if (line == null) throw new HttpRequestException(await GetProblem().ConfigureAwait(false));
			} catch {
				// The answer of a stopped request would be the answer of the next one: that one gets a new process.
				Stop();
				throw;
			}
			return Read(line, request);
		} finally {
			turn.Release();
		}
	}

	private void Start() {
		var info = new ProcessStartInfo(program) {
			UseShellExecute = false, RedirectStandardInput = true, RedirectStandardOutput = true, RedirectStandardError = true
		};
		foreach (var argument in arguments) info.ArgumentList.Add(argument);
		info.StandardInputEncoding = info.StandardOutputEncoding = info.StandardErrorEncoding = new UTF8Encoding(false);
		process = Process.Start(info);
		problem = process.StandardError.ReadToEndAsync();
	}

	private async Task<string> GetProblem() {
		var error = await problem.ConfigureAwait(false);
		await process.WaitForExitAsync().ConfigureAwait(false);
		var text = error.Split('\n').Select(part => part.Trim()).FirstOrDefault(part => part.Length > 0);
		return $"the bridge to Windows ended with exit code {process.ExitCode}{(text == null ? "." : ": " + text)}";
	}

	private static HttpResponseMessage Read(string line, HttpRequestMessage request) {
		using var document = JsonDocument.Parse(line);
		var answer = document.RootElement;
		if (answer.TryGetProperty("error", out var error)) throw new HttpRequestException(error.GetString());
		var content = new ByteArrayContent(Convert.FromBase64String(answer.GetProperty("body").GetString()));
		if (MediaTypeHeaderValue.TryParse(answer.GetProperty("type").GetString(), out var type)) content.Headers.ContentType = type;
		var response = new HttpResponseMessage((HttpStatusCode)answer.GetProperty("status").GetInt32()) { Content = content, RequestMessage = request };
		var location = answer.GetProperty("location").GetString();
		if (!string.IsNullOrEmpty(location)) response.Headers.TryAddWithoutValidation("Location", location);
		return response;
	}

	private void Stop() {
		var ended = Interlocked.Exchange(ref process, null);
		if (ended == null) return;
		try { ended.Kill(true); } catch { }
		ended.Dispose();
	}

	protected override void Dispose(bool disposing) {
		if (disposing) Stop();
		base.Dispose(disposing);
	}
}
