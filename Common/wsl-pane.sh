# Starts PowerShell in a tab or a pane of Windows Terminal under WSL (Get-PaneShell of Platform.ps1). wsl.exe runs it
# with `bash -l`: the profile of the user gives PATH, which `wsl.exe --exec` does not.
exec pwsh "$@"
