using System;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Windows.Forms;

namespace Code;

static class Program
{
	const string VSCode = @"C:\Program Files\Microsoft VS Code\bin\code.cmd";

	[STAThread]
	static void Main()
	{
		if (!File.Exists(VSCode))
		{
			InitForms();
			MessageBox.Show($"VS Code not found at:\n{VSCode}", "Code", MessageBoxButtons.OK, MessageBoxIcon.Error);
			return;
		}

		var arg = Environment.GetCommandLineArgs().Length > 1
			? Environment.GetCommandLineArgs()[1]
			: null;

		if (arg is not null && arg.EndsWith(".code-workspace", StringComparison.OrdinalIgnoreCase) && File.Exists(arg))
		{
			Launch("-n", arg);
			return;
		}

		var cwd = arg is not null && Directory.Exists(arg)
			? arg
			: arg is not null && File.Exists(arg)
				? Path.GetDirectoryName(arg)!
				: Directory.GetCurrentDirectory();

		var repoRoot = GetGitRoot(cwd);

		if (repoRoot is null)
		{
			Launch("-n", cwd);
			return;
		}

		var files = Directory.GetFiles(repoRoot, "*.code-workspace", SearchOption.TopDirectoryOnly);
		Array.Sort(files, StringComparer.OrdinalIgnoreCase);

		switch (files.Length)
		{
			case 0:
				InitForms();
				CreateWorkspace(repoRoot);
				break;
			case 1:
				Launch("-n", files[0]);
				break;
			default:
				InitForms();
				PickWorkspace(files);
				break;
		}
	}

	static void InitForms()
	{
		Application.EnableVisualStyles();
		Application.SetCompatibleTextRenderingDefault(false);
		Application.SetHighDpiMode(HighDpiMode.PerMonitorV2);
	}

	static string? GetGitRoot(string cwd)
	{
		try
		{
			using var p = Process.Start(new ProcessStartInfo("git", "rev-parse --show-toplevel")
			{
				RedirectStandardOutput = true,
				RedirectStandardError = true,
				UseShellExecute = false,
				CreateNoWindow = true,
				WorkingDirectory = cwd,
			})!;
			var output = p.StandardOutput.ReadToEnd().Trim();
			p.WaitForExit();
			return p.ExitCode == 0 && output.Length > 0
				? output.Replace('/', '\\')
				: null;
		}
		catch { return null; }
	}

	static void Launch(params string[] args)
	{
		var psi = new ProcessStartInfo(VSCode)
		{
			UseShellExecute = true,
			WindowStyle = ProcessWindowStyle.Hidden,
		};
		foreach (var a in args) psi.ArgumentList.Add(a);
		using var _ = Process.Start(psi);
	}

	static void CreateWorkspace(string repoRoot)
	{
		var repoName = Path.GetFileName(repoRoot);
		using var form = new CreateWorkspaceForm(repoRoot);
		var result = form.ShowDialog();

		switch (result)
		{
			case DialogResult.OK:
			{
				var path = Path.Combine(repoRoot, $"{form.WorkspaceName}.code-workspace");
				var json = $"{{\r\n\t\"folders\": [\r\n\t\t{{\r\n\t\t\t\"path\": \".\"\r\n\t\t}}\r\n\t],\r\n\t\"settings\": {{\r\n\t\t\"window.title\": \"{repoName}\"\r\n\t}}\r\n}}\r\n";
				File.WriteAllText(path, json, new UTF8Encoding(false));
				Launch("-n", path);
				break;
			}
			case DialogResult.Ignore:
				Launch("-n", repoRoot);
				break;
		}
	}

	static void PickWorkspace(string[] files)
	{
		using var form = new PickWorkspaceForm(files);
		if (form.ShowDialog() == DialogResult.OK && form.SelectedIndex >= 0)
			Launch("-n", files[form.SelectedIndex]);
	}
}
