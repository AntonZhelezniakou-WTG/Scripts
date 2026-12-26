using System.IO;
using System.Windows.Forms;

namespace Code;

partial class PickWorkspaceForm : Form
{
	public PickWorkspaceForm(string[] files)
	{
		InitializeComponent();
		foreach (var f in files) lstWorkspaces.Items.Add(Path.GetFileName(f));
		lstWorkspaces.SelectedIndex = 0;
	}

	public int SelectedIndex => lstWorkspaces.SelectedIndex;

	private void lstWorkspaces_DoubleClick(object sender, System.EventArgs e)
	{
		DialogResult = DialogResult.OK;
		Close();
	}
}
