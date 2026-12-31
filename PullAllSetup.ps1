<#
.SYNOPSIS
Selects the local clones whose main branch PullAll brings up to date.

.DESCRIPTION
PullAllSetup lists the local clones of all owners: the folders with a .git folder in githubBase (Configuration\Paths.json),
three folders deep at most, and in the folders of ownerAliases. A folder whose name starts with a dot, such as .knowledge,
counts. A worktree, a baseline, and the main copy of a repository with a baseline, such as CargoWise, are not in the list:
baseline and pump change that main copy.

The list shows the marks of the last setup. A new clone, which the last setup did not see, is marked, with "(new)".
The main copy of a repository whose builds pump copies, such as DevTools, shows a note: a pull there makes the build
marks of build2 out of date.

Keys: Space marks or clears a line, - clears all marks, + marks all lines, Enter saves, Esc leaves without a change.
Enter without a mark saves the line at the cursor only, as fzf gives it.

The list goes to Repositories.json in $XDG_STATE_HOME/Scripts/PullAll or ~/.local/state/Scripts/PullAll on Linux.
On Windows the folder is %LOCALAPPDATA%\Scripts\PullAll. A clone whose folder is gone leaves the list.

.PARAMETER Help
Show this help.
#>
param(
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Common\common.ps1")

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	exit 0
}

# The keys of the lines that the user marks, or $null after Esc. An item has Key, Selected, and Text.
function Select-PullAllSetup {
	param([object[]]$Items)
	if (-not (Ensure-Fzf)) { throw "PullAllSetup needs fzf for its list." }
	$start = if (@($Items | Where-Object { -not $_.Selected }).Count -eq 0) { 'select-all' } else {
		# fzf marks the lines at the start through their positions, from 1. --sync: the list is there before start.
		$marks = for ($i = 0; $i -lt $Items.Count; $i++) { if ($Items[$i].Selected) { "pos($($i + 1))+select" } }
		(@($marks) + 'first') -join '+'
	}
	$fzfArgs = @(
		'--multi', '--sync'
		'--style=minimal', '--height=80%', '--no-info', '--layout=reverse'
		'--pointer=>', '--gutter= ', '--marker=>'
		'--color=pointer:green,fg+:green:bold,bg+:-1'
		'--header=Space=toggle  -=none  +=all  Enter=save  Esc=cancel'
		'--header-first'
		"--delimiter=`t"
		'--with-nth=1'
		"--bind=start:$start+hide-input"
		'--bind=space:toggle'
		'--bind=-:deselect-all'
		'--bind=+:select-all'
	)
	$ErrorActionPreference = "Continue"
	$lines = @($Items | ForEach-Object { "$($_.Text)`t$($_.Key)" } | fzf @fzfArgs)
	$fzfExit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"
	if ($fzfExit -ne 0) { return $null }
	, @($lines | ForEach-Object { ($_ -split "`t")[-1] })
}

$clones = @(Get-LocalClones)
$list = Read-PullAllList
$items = [System.Collections.Generic.List[object]]::new()
$width = (@($clones | ForEach-Object { $_.Key.Length }) + 10 | Measure-Object -Maximum).Maximum
foreach ($clone in $clones) {
	$entry = Get-CloneBaselineEntry $clone.Path
	if ($entry.baseline) {
		Write-Host "$($clone.Key): baseline and pump update it, so it is not in the list." -ForegroundColor DarkGray
		continue
	}
	$known = $null -ne $list -and $list.ContainsKey($clone.Key)
	$notes = @(
		if (-not $known) { '(new)' }
		if ($entry) { '(pump copies its builds: a pull makes its build2 marks out of date)' }
	)
	$items.Add([pscustomobject]@{
		Key = $clone.Key
		Selected = $(if ($known) { $list[$clone.Key] } else { $true })
		Text = "$($clone.Key.PadRight($width)) $($notes -join ' ')".TrimEnd()
	})
}
if (-not $items.Count) {
	Write-Host "No clones in $((Get-PathsConfig).githubBase)." -ForegroundColor Yellow
	exit 1
}

$chosen = Select-PullAllSetup @($items)
if ($null -eq $chosen) {
	Write-Host "Nothing changed." -ForegroundColor DarkGray
	exit 0
}
$selected = [System.Collections.Generic.HashSet[string]]::new([string[]]@($chosen), [StringComparer]::OrdinalIgnoreCase)
$newList = [ordered]@{}
foreach ($item in $items) { $newList[$item.Key] = $selected.Contains($item.Key) }
Save-PullAllList $newList

$gone = @(if ($null -ne $list) { $list.Keys | Where-Object { -not $newList.Contains($_) } })
$on = @($items | Where-Object { $newList[$_.Key] }).Count
Write-Host "PullAll updates $on of $($items.Count) clones." -ForegroundColor Green
if ($gone.Count) { Write-Host "Not found, removed from the list: $($gone -join ', ')" -ForegroundColor DarkGray }
exit 0
