# Load from the interactive Linux PowerShell profile.
function Invoke-ScriptsNavigation {
	param([string]$Program)
	$file = [IO.Path]::GetTempFileName()
	try {
		# Stop at the first executable before searching the Windows folders on PATH.
		$command = $ExecutionContext.InvokeCommand.GetCommand($Program, [Management.Automation.CommandTypes]::Application)
		if (-not $command) { throw "Cannot find $Program on PATH." }
		& $command.Source @args -CdFile $file
		if ($LASTEXITCODE -eq 0) {
			$target = [IO.File]::ReadAllText($file)
			if ($target) { Microsoft.PowerShell.Management\Set-Location -LiteralPath $target }
		}
	} finally {
		[IO.File]::Delete($file)
	}
}

function global:repo { Invoke-ScriptsNavigation repo @args }
function global:clone { Invoke-ScriptsNavigation clone @args }
function global:repo.ps1 { Invoke-ScriptsNavigation repo @args }
function global:clone.ps1 { Invoke-ScriptsNavigation clone @args }
