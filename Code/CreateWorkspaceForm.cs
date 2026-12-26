using System;
using System.Windows.Forms;

namespace Code;

partial class CreateWorkspaceForm : Form
{
	public CreateWorkspaceForm(string repoRoot)
	{
		InitializeComponent();
		lblPath.Text = $"No .code-workspace found in:\n{repoRoot}";
		ActiveControl = txtName;
		txtName.SelectAll();
	}

	public string WorkspaceName
	{
		get
		{
			var name = txtName.Text.Trim();
			if (name.EndsWith(".code-workspace", StringComparison.OrdinalIgnoreCase))
				name = name[..^".code-workspace".Length];
			return name.Length == 0 ? "main" : name;
		}
	}
}
