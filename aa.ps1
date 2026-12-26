param(
	[Parameter(Position = 0)]
	[string]$Name
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($Name)) {
	$Name = "Agents"
}

$title = "🤖 $Name"
$workingDirectory = (Get-Location).Path
$wt = (Get-Command wt.exe -ErrorAction Stop).Source

$bottomPaneFraction = "0.08"

$paneCommand = @(
	"pwsh.exe",
	"-NoLogo",
	"-NoExit"
)

$commonPaneArguments = @(
	"--title", $title,
	"--suppressApplicationTitle",
	"--startingDirectory", $workingDirectory
)

$arguments = @(
	"--maximized",
	"--window", "new",

	"new-tab"
) + $commonPaneArguments + $paneCommand + @(

	";",
	"split-pane",
	"--horizontal",
	"--size", $bottomPaneFraction
) + $commonPaneArguments + $paneCommand + @(

	";",
	"move-focus", "up",

	";",
	"split-pane",
	"--vertical",
	"--size", "0.6667"
) + $commonPaneArguments + $paneCommand + @(

	";",
	"split-pane",
	"--vertical",
	"--size", "0.5"
) + $commonPaneArguments + $paneCommand + @(

	";",
	"move-focus", "first"
)

$startInfo = [System.Diagnostics.ProcessStartInfo]::new()
$startInfo.FileName = $wt
$startInfo.UseShellExecute = $false

foreach ($argument in $arguments) {
	[void]$startInfo.ArgumentList.Add($argument)
}

[void][System.Diagnostics.Process]::Start($startInfo)