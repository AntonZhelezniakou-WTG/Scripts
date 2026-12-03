# Set-AgentTabColor and Write-AgentTabColorAgain of Common\AgentWork.ps1: the color of the tab of the top pane (OSC 4
# for entry 264), which the top pane writes again each second, because Windows Terminal gives that entry the color of
# the profile after each change of the keyboard layout or of its settings file. A color as #RRGGBB, in lower case; no
# write for an empty color or another form, and then no write again either. A child process writes them: its output is
# the text that the test reads.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'TabColor'
$agentWork = Join-Path $testScripts 'Common\AgentWork.ps1'

# The output of a child process that sets the color, and writes it again twice, with | between the writes.
function Invoke-TabColor {
	param([string]$Color)
	$code = ". '$($agentWork.Replace("'", "''"))'; Set-AgentTabColor '$($Color.Replace("'", "''"))'; [Console]::Write('|'); Write-AgentTabColorAgain; [Console]::Write('|'); Write-AgentTabColorAgain"
	@(& $testPwsh -NoProfile -NonInteractive -Command $code) -join "`n"
}

$esc = [char]27
$sequence = "$esc]4;264;rgb:c4/33/35$esc\"
$text = Invoke-TabColor '#C43335'
Assert-Test 'a color: the sequence, and the same sequence again at each write' ($text -ceq "$sequence|$sequence|$sequence") $text
foreach ($color in '', 'red', '#C4333', '#C43335 ') {
	$text = Invoke-TabColor $color
	Assert-Test "no color for '$color': no write, also not again" ($text -ceq '||') $text
}

Complete-Test
