using System.Drawing;
using System.Windows.Forms;

namespace Code;

partial class PickWorkspaceForm
{
	private System.ComponentModel.IContainer components = null;

	protected override void Dispose(bool disposing)
	{
		if (disposing && (components != null))
			components.Dispose();
		base.Dispose(disposing);
	}

	#region Windows Form Designer generated code

	private void InitializeComponent()
	{
		lstWorkspaces = new ListBox();
		btnOk = new Button();
		btnCancel = new Button();
		SuspendLayout();
		//
		// lstWorkspaces
		//
		lstWorkspaces.Location = new Point(14, 14);
		lstWorkspaces.Size = new Size(392, 230);
		lstWorkspaces.DoubleClick += lstWorkspaces_DoubleClick;
		//
		// btnOk
		//
		btnOk.DialogResult = DialogResult.OK;
		btnOk.Location = new Point(14, 256);
		btnOk.Text = "Open";
		btnOk.Width = 110;
		//
		// btnCancel
		//
		btnCancel.DialogResult = DialogResult.Cancel;
		btnCancel.Location = new Point(296, 256);
		btnCancel.Text = "Cancel";
		btnCancel.Width = 110;
		//
		// PickWorkspaceForm
		//
		AcceptButton = btnOk;
		AutoScaleDimensions = new SizeF(7F, 15F);
		AutoScaleMode = AutoScaleMode.Font;
		CancelButton = btnCancel;
		ClientSize = new Size(420, 300);
		Controls.AddRange(new Control[] { lstWorkspaces, btnOk, btnCancel });
		FormBorderStyle = FormBorderStyle.FixedDialog;
		MaximizeBox = false;
		MinimizeBox = false;
		StartPosition = FormStartPosition.CenterScreen;
		Text = "Select Workspace";
		ResumeLayout(false);
	}

	#endregion

	private ListBox lstWorkspaces;
	private Button btnOk;
	private Button btnCancel;
}
