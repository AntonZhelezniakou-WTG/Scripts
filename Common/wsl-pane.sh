# Starts PowerShell in a tab or a pane of Windows Terminal or Rex under WSL (Get-PaneShell of Platform.ps1). wsl.exe or
# the Rex server of Linux runs it with `bash -l`: the profile of the user gives PATH, which `wsl.exe --exec` does not.
exec pwsh "$@"
