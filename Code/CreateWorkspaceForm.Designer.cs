using System.Drawing;
using System.Windows.Forms;

namespace Code;

partial class CreateWorkspaceForm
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
		lblPath = new Label();
		lblName = new Label();
		txtName = new TextBox();
		lblSuffix = new Label();
		btnOk = new Button();
		btnFolder = new Button();
		btnCancel = new Button();
		SuspendLayout();
		//
		// lblPath
		//
		lblPath.Location = new Point(14, 10);
		lblPath.Size = new Size(492, 40);
		//
		// lblName
		//
		lblName.AutoSize = true;
		lblName.Location = new Point(14, 62);
		lblName.Text = "Name:";
		//
		// txtName
		//
		txtName.Location = new Point(62, 59);
		txtName.Text = "main";
		txtName.Width = 320;
		//
		// lblSuffix
		//
		lblSuffix.AutoSize = true;
		lblSuffix.ForeColor = SystemColors.GrayText;
		lblSuffix.Location = new Point(388, 62);
		lblSuffix.Text = ".code-workspace";
		//
		// btnOk
		//
		btnOk.DialogResult = DialogResult.OK;
		btnOk.Location = new Point(14, 110);
		btnOk.Text = "Create && Open";
		btnOk.Width = 130;
		//
		// btnFolder
		//
		btnFolder.DialogResult = DialogResult.Ignore;
		btnFolder.Location = new Point(152, 110);
		btnFolder.Text = "Open Folder";
		btnFolder.Width = 130;
		//
		// btnCancel
		//
		btnCancel.DialogResult = DialogResult.Cancel;
		btnCancel.Location = new Point(414, 110);
		btnCancel.Text = "Cancel";
		btnCancel.Width = 92;
		//
		// CreateWorkspaceForm
		//
		AcceptButton = btnOk;
		AutoScaleDimensions = new SizeF(7F, 15F);
		AutoScaleMode = AutoScaleMode.Font;
		CancelButton = btnCancel;
		ClientSize = new Size(520, 155);
		Controls.AddRange(new Control[] { lblPath, lblName, txtName, lblSuffix, btnOk, btnFolder, btnCancel });
		FormBorderStyle = FormBorderStyle.FixedDialog;
		MaximizeBox = false;
		MinimizeBox = false;
		ShowInTaskbar = true;
		StartPosition = FormStartPosition.CenterScreen;
		Text = "Create Workspace";
		ResumeLayout(false);
		PerformLayout();
	}

	#endregion

	private Label lblPath;
	private Label lblName;
	private TextBox txtName;
	private Label lblSuffix;
	private Button btnOk;
	private Button btnFolder;
	private Button btnCancel;
}
