# The checks of the tests of login-a and update-a. TestHelpers.ps1 has the shared parts of the other tests.
function Assert-Equal($Actual, $Expected) {
	if ($Actual -cne $Expected) { throw "Expected '$Expected', got '$Actual'" }
}

# A piped, captured, or redirected stdout is not a terminal, so Claude Code would not open the browser.
# Allow only plain control flow between the call and the top level of the script.
function Assert-OutputNotCaptured($Command) {
	if (-not $Command) { throw 'The call was not found in the script.' }
	for ($node = $Command; $node -isnot [System.Management.Automation.Language.NamedBlockAst]; $node = $node.Parent) {
		$isPlain = switch ($node.GetType().Name) {
			'CommandAst' { $node.Redirections.Count -eq 0 }
			'PipelineAst' { $node.PipelineElements.Count -eq 1 }
			{ $_ -in 'StatementBlockAst', 'TryStatementAst', 'ForEachStatementAst', 'IfStatementAst' } { $true }
			default { $false }
		}
		if (-not $isPlain) { throw "Output is captured by: $($node.Extent.Text.Split("`n")[0])" }
	}
	# A caller can capture the output of a function, so the call must be in the script body.
	if ($node.Parent.Parent) { throw 'The call must be in the script body, not in a function.' }
}
