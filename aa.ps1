param(
	[Parameter(Position = 0)]
	[string]$Name
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($Name)) {
	$Name = "Agents"
}

$title = "🤖 $Name"
$workingDirectory = (Get-Location).Path

# In Rex, the four panes open in a new tab of this session: a window of the app shows a session, and has no panes.
. (Join-Path $PSScriptRoot "Common/Platform.ps1")
. (Join-Path $PSScriptRoot "Common/Rex.ps1")
$rex = Get-RexProgram
if ($rex) {
	$pane = @{ Terminal = $rex; Directory = $workingDirectory; Command = @((Get-Process -Id $PID).Path, "-NoLogo", "-NoExit") }
	$answer = Open-RexTab @pane -Title $title
	if ($answer.Code) { throw "rex did not open a tab (exit code $($answer.Code)): $($answer.Text)" }
	$left = $answer.Result.block_ids[0]
	$bottom = $middle = $null
	try {
		# The header of a pane takes more rows than in Windows Terminal.
		$bottom = Add-RexPane @pane -Block $left -Side below -Share 0.12
		$middle = Add-RexPane @pane -Block $left -Side right -Share 0.6667
		$right = Add-RexPane @pane -Block $middle -Side right -Share 0.5
	} catch {
		# The tab closes with its last pane, and you are again in the tab of the error.
		foreach ($block in @($middle, $bottom, $left | Where-Object { $_ })) { $null = Invoke-Rex $rex @("block", "close", $block) }
		throw
	}
	Set-RexDividers $rex @(
		[pscustomobject]@{ Direction = "vertical"; Before = $left; After = $bottom; Share = 0.88 }
		[pscustomobject]@{ Direction = "horizontal"; Before = $left; After = $middle; Share = 0.3333 }
		[pscustomobject]@{ Direction = "horizontal"; Before = $middle; After = $right; Share = 0.5 }
	)
	return
}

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