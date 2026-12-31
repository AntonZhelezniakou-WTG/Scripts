<#
.SYNOPSIS
Brings the main branch (master or main) of the selected local clones up to date with its remote.

.DESCRIPTION
PullAll updates the clones of the list of PullAllSetup. First it shows the list with all clones marked: Space marks or
clears a line, - clears all marks, + marks all lines, Enter starts, Esc leaves. Enter without a mark takes the line at
the cursor, as fzf gives it.

The main branch is the local master or main; with both, the one that origin/HEAD names. Its remote and its name there
come from branch.<name>.remote and branch.<name>.merge, as git pull takes them, else origin and the same name. PullAll
fetches only that branch, 8 clones at a time, with a refspec in the command: the fetch settings of the clones do not
change. Then it updates the clones one by one, in the order of their paths. The scripts folder comes last, after the
questions about the conflicts, because the resolvers run from it: PullAll resolves no conflict in it. It never switches
a branch:
  - The branch is checked out nowhere: git update-ref moves it. No file changes.
  - The branch is checked out, in the main copy or in a worktree: git merge --ff-only updates that checkout. The local
    changes stay. When they touch the files of the update, PullAll first checks with git merge-tree whether the changes
    can come back. Without a conflict, it stashes them, updates the checkout, and restores them with their staged state.
  - With a conflict, the clone stays as it is until the end of the run. Then PullAll asks: Codex resolves the conflicts
    (Common\ResolveConflicts.ps1 -Stash), you resolve them manually (conflicts.ps1), or the clone stays as it
    is. To undo a started resolution, PullAll gives the branch its commit back and restores your changes. When the
    checkout of a started restore has changes of other files, PullAll asks no question: an undo would discard them.
    When the files of the restore of an earlier run changed after its conflicts, PullAll saves the checkout as a stash
    entry before an action on it. The entry stays, and PullAll names it, unless the checkout has the same files after
    the action.
A branch that has commits that its remote does not have stays as it is. So does a checkout with a merge, a rebase, a
cherry-pick, a revert, or a bisect in progress, with an index.lock, or in which build2 builds.

A main copy of a repository with a baseline (Configuration\Paths.json), such as CargoWise, is never in the list:
baseline and pump update it. In the main copy of a repository whose builds pump copies, such as DevTools, an update of
the checkout makes the build2 marks out of date: PullAll tells it.

When PullAll stashed changes and could not restore them, such as after its process was stopped, the file
pullall-stash.json in the Git folder of the checkout names the stash entry. The next run tells it, and offers to
restore the changes. When the checkout is on another branch or commit, or has other changes then, it only tells what
to do. A restore with conflicts, or
whose conflicts Codex resolved before it ended, gets the question about the conflicts again.

A run without questions (-NonInteractive, or redirected input) shows no list and asks nothing: it takes all clones of
the list, and leaves a clone whose local changes touch the files of the update as it is. Its result goes to
LastRun.json in the PullAll folder. The next interactive run shows which clones need attention.
On Linux the folder is $XDG_STATE_HOME/Scripts/PullAll or ~/.local/state/Scripts/PullAll.
On Windows it is %LOCALAPPDATA%\Scripts\PullAll. For the Task
Scheduler: pwsh -NoProfile -File <scripts folder>\PullAll.ps1 -NonInteractive.

The exit code is the number of the clones that need a look: not updated, failed, or with conflicts.

.PARAMETER NonInteractive
Show no list and ask nothing. Leave the clones whose local changes touch the files of the update as they are.

.PARAMETER WhatIf
Fetch, and tell what PullAll would do. No branch and no checkout changes.

.PARAMETER Help
Show this help.
#>
param(
	[switch]$NonInteractive,
	[switch]$WhatIf,
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Common\common.ps1")

if ($Help) {
	Get-Help -Name $PSCommandPath -Detailed
	exit 0
}

# ---- The parts that a person does: the tests replace them ----

function Test-PullAllConsole {
	-not [Console]::IsInputRedirected
}

# The keys of the lines that the user marks, or $null after Esc. An item has Key and Text.
function Select-PullAllClones {
	param([object[]]$Items)
	if (-not (Ensure-Fzf)) { throw "PullAll needs fzf for its list." }
	$fzfArgs = @(
		'--multi', '--sync'
		'--style=minimal', '--height=80%', '--no-info', '--layout=reverse'
		'--pointer=>', '--gutter= ', '--marker=>'
		'--color=pointer:green,fg+:green:bold,bg+:-1'
		'--header=Space=toggle  -=none  +=all  Enter=start  Esc=cancel'
		'--header-first'
		"--delimiter=`t"
		'--with-nth=1'
		'--bind=start:select-all+hide-input'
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

# One of the keys, such as C: the key, not the character, so that the keys work in the Russian layout too.
function Read-PullConflictChoice {
	param([string]$Prompt, [string[]]$Keys)
	Write-Host "$Prompt " -ForegroundColor Yellow -NoNewline
	while ($true) {
		$key = [Console]::ReadKey($true).Key.ToString()
		if ($key -in $Keys) {
			Write-Host $key
			return $key.ToUpperInvariant()
		}
	}
}

# Codex resolves the conflicts of the restore of the stash commit: 0 resolved and the stash entry dropped, 1 undone (the
# branch has its commit back, and the changes are back), 3 left.
function Invoke-PullStashResolver {
	param([string]$Worktree, [string]$Stash)
	Push-Location -LiteralPath $Worktree
	try {
		# Out-Host: an output line of the script would come before the exit code in the result.
		& (Join-Path $PSScriptRoot 'Common\ResolveConflicts.ps1') -Stash $Stash | Out-Host
		$LASTEXITCODE
	} finally {
		Pop-Location
	}
}

# GitExtensions: 0 resolved, 1 aborted (conflicts.ps1 then discards the changes of the checkout). conflicts.ps1 checks
# only some kinds of conflicts, so PullAll checks them again and drops the stash entry itself.
function Invoke-PullManualResolution {
	param([string]$Worktree)
	Push-Location -LiteralPath $Worktree
	try {
		# Out-Host: an output line of the script would come before the exit code in the result.
		& (Join-Path $PSScriptRoot 'conflicts.ps1') -Mode stash | Out-Host
		$LASTEXITCODE
	} finally {
		Pop-Location
	}
}

# ---- git ----

# Runs git in a folder. Lines: the output; Message: the first lines of the errors, or else of the output.
function Invoke-PullGit {
	param([string]$Path, [string[]]$Arguments)
	$ErrorActionPreference = "Continue"
	$all = @(& git -C $Path @Arguments 2>&1)
	$code = $LASTEXITCODE
	$ErrorActionPreference = "Stop"
	$lines = @($all | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" })
	$errors = @($all | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" })
	$message = (@($errors + $lines) | Where-Object { $_.Trim() } | Select-Object -First 3) -join ' '
	[pscustomobject]@{ Code = $code; Lines = $lines; Message = $message }
}

function Get-PullShort {
	param([string]$Commit)
	$Commit.Substring(0, [Math]::Min(7, $Commit.Length))
}

function Format-PullFiles {
	param([string[]]$Files)
	$shown = @($Files | Select-Object -First 5) -join ', '
	if ($Files.Count -gt 5) { $shown += " and $($Files.Count - 5) more" }
	$shown
}

function Get-PullGitDir {
	param([string]$Worktree)
	$dir = (Invoke-PullGit $Worktree @('rev-parse', '--absolute-git-dir')).Lines | Select-Object -First 1
	if ($dir) { [IO.Path]::GetFullPath($dir.Replace('/', [IO.Path]::DirectorySeparatorChar)) }
}

# The git operation in progress in a checkout, from the files of its Git folder, or $null.
function Get-PullOperation {
	param([string]$GitDir)
	foreach ($item in @(@('MERGE_HEAD', 'a merge'), @('CHERRY_PICK_HEAD', 'a cherry-pick'), @('REVERT_HEAD', 'a revert'), @('rebase-merge', 'a rebase'), @('rebase-apply', 'a rebase'), @('BISECT_LOG', 'a bisect'))) {
		if (Test-Path -LiteralPath (Join-Path $GitDir $item[0])) { return $item[1] }
	}
	$null
}

# Whether a checkout rebases or bisects the branch: its HEAD is then detached, and no checkout has the branch, but git
# would write the branch at the end.
function Get-PullBusyBranch {
	param([string]$CommonDir, [string]$Branch)
	$dirs = @($CommonDir) + @(Get-ChildItem -LiteralPath (Join-Path $CommonDir 'worktrees') -Directory -ErrorAction SilentlyContinue | ForEach-Object FullName)
	foreach ($dir in $dirs) {
		foreach ($name in 'rebase-merge', 'rebase-apply') {
			$file = Join-Path $dir "$name\head-name"
			if ((Test-Path -LiteralPath $file -PathType Leaf) -and (Get-Content -LiteralPath $file -Raw).Trim() -eq "refs/heads/$Branch") { return 'being rebased' }
		}
		$file = Join-Path $dir 'BISECT_START'
		if ((Test-Path -LiteralPath $file -PathType Leaf) -and (Get-Content -LiteralPath $file -Raw).Trim() -eq $Branch) { return 'being bisected' }
	}
	$null
}

# The files with local changes (staged or not) that the update changes too.
function Get-PullOverlap {
	param([string]$Worktree, [string]$Old, [string]$New)
	$local = Invoke-PullGit $Worktree @('-c', 'core.quotePath=false', 'diff', '--name-only', '--no-renames', 'HEAD')
	$incoming = Invoke-PullGit $Worktree @('-c', 'core.quotePath=false', 'diff', '--name-only', '--no-renames', $Old, $New)
	$set = [System.Collections.Generic.HashSet[string]]::new([string[]]@($incoming.Lines), [StringComparer]::OrdinalIgnoreCase)
	, @($local.Lines | Where-Object { $_ -and $set.Contains($_) })
}

# Whether the local changes come back after the update, without a change of the checkout: git stash create makes the
# stash commit without a stash entry, and git merge-tree merges it as git stash apply does. Files: the conflicted files.
function Get-PullStashConflicts {
	param([string]$Worktree, [string]$Old, [string]$New)
	$create = Invoke-PullGit $Worktree @('stash', 'create')
	if ($create.Code) { return [pscustomobject]@{ Files = @(); Problem = "git stash create failed: $($create.Message)" } }
	$commit = $create.Lines | Where-Object { $_ } | Select-Object -Last 1
	if (-not $commit) { return [pscustomobject]@{ Files = @(); Problem = $null } }
	$tree = Invoke-PullGit $Worktree @('-c', 'core.quotePath=false', 'merge-tree', '--write-tree', '--name-only', '--no-messages', "--merge-base=$Old", $New, $commit)
	if ($tree.Code -eq 0) { return [pscustomobject]@{ Files = @(); Problem = $null } }
	if ($tree.Code -ne 1) { return [pscustomobject]@{ Files = @(); Problem = "git merge-tree failed: $($tree.Message)" } }
	[pscustomobject]@{ Files = @($tree.Lines | Select-Object -Skip 1 | Where-Object { $_ } | Sort-Object -Unique); Problem = $null }
}

function Get-PullUnmerged {
	param([string]$Worktree)
	$files = Invoke-PullGit $Worktree @('-c', 'core.quotePath=false', 'diff', '--name-only', '--diff-filter=U')
	, @($files.Lines | Where-Object { $_ } | Sort-Object -Unique)
}

# The stash entry of a stash commit, such as stash@{0}, or $null.
function Get-PullStashEntry {
	param([string]$Worktree, [string]$Stash)
	foreach ($line in (Invoke-PullGit $Worktree @('stash', 'list', '--format=%gd%x09%H')).Lines) {
		$fields = $line.Split("`t")
		if ($fields.Count -eq 2 -and $fields[1] -eq $Stash) { return $fields[0] }
	}
	$null
}

function Remove-PullStashEntry {
	param([string]$Worktree, [string]$Stash)
	$entry = Get-PullStashEntry $Worktree $Stash
	if ($entry) { $null = Invoke-PullGit $Worktree @('stash', 'drop', '--quiet', $entry) }
}

# Applies a stash commit with its staged state, or without it when git cannot apply the staged state, and drops its
# entry. Returns Applied, Conflict (the entry stays), or the message of git.
function Restore-PullStash {
	param([string]$Worktree, [string]$Stash)
	$apply = Invoke-PullGit $Worktree @('stash', 'apply', '--quiet', '--index', $Stash)
	if ($apply.Code -and -not (Get-PullUnmerged $Worktree).Count) {
		# git stops before a change when the staged state does not apply ("Try without --index").
		$clean = Invoke-PullGit $Worktree @('diff', '--quiet', 'HEAD')
		if ($clean.Code -eq 0) { $apply = Invoke-PullGit $Worktree @('stash', 'apply', '--quiet', $Stash) }
	}
	if ($apply.Code) {
		if ((Get-PullUnmerged $Worktree).Count) { return 'Conflict' }
		return $apply.Message
	}
	Remove-PullStashEntry $Worktree $Stash
	'Applied'
}

# ---- The mark of stashed changes ----
# pullall-stash.json in the Git folder of a checkout: PullAll stashed its changes and has not restored them yet.

function Save-PullMarker {
	param([object]$Result)
	$data = [ordered]@{ branch = $Result.Branch; worktree = $Result.Worktree; old = $Result.Old; new = $Result.New; stash = $Result.Stash; conflictTree = $Result.ConflictTree; time = (Get-Date).ToString('o') }
	[IO.File]::WriteAllText((Join-Path $Result.GitDir 'pullall-stash.json'), (ConvertTo-Json $data))
}

function Remove-PullMarker {
	param([object]$Result)
	Remove-Item -LiteralPath (Join-Path $Result.GitDir 'pullall-stash.json') -Force -ErrorAction SilentlyContinue
	# The files of the resolver of Codex, when the restore ended without it, such as in GitExtensions.
	Remove-Item -LiteralPath (Join-Path $Result.GitDir 'stash-merge') -Recurse -Force -ErrorAction SilentlyContinue
}

# The marks in the main copies and the worktrees of the clones, as results of the clones.
function Find-PullMarkers {
	param([object[]]$Clones)
	foreach ($clone in $Clones) {
		$common = Join-Path $clone.Path '.git'
		$dirs = @($common) + @(Get-ChildItem -LiteralPath (Join-Path $common 'worktrees') -Directory -ErrorAction SilentlyContinue | ForEach-Object FullName)
		foreach ($dir in $dirs) {
			$file = Join-Path $dir 'pullall-stash.json'
			if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { continue }
			$data = try { Get-Content -LiteralPath $file -Raw | ConvertFrom-Json } catch { $null }
			if (-not $data.stash -or -not $data.worktree) { continue }
			$result = New-PullResult $clone $data.branch
			$result.Worktree = $data.worktree
			$result.GitDir = $dir
			$result.Old = $data.old
			$result.New = $data.new
			$result.Stash = $data.stash
			$result.ConflictTree = $data.conflictTree
			$result
		}
	}
}

# ---- Results ----

function New-PullResult {
	param([object]$Clone, [string]$Branch)
	[pscustomobject]@{
		Key = $Clone.Key; Clone = $Clone; Branch = $Branch; Status = $null; Message = ''; Attention = $false; Range = $null; Warning = $null
		Worktree = $null; GitDir = $null; Old = $null; New = $null; Stash = $null; Files = @(); Started = $false; Backup = $null; ConflictTree = $null
	}
}

function Set-PullResult {
	param([object]$Result, [string]$Status, [string]$Message)
	$Result.Status = $Status
	$Result.Message = $Message
	$Result.Attention = $Status -in 'Skipped', 'Failed', 'Conflict', 'Undone', 'Left'
	$Result
}

$pullLabels = @{ Updated = 'updated'; Moved = 'moved'; Current = 'current'; Ahead = 'ahead'; Planned = 'would'; Restored = 'restored'; Skipped = 'skipped'; Failed = 'failed'; Conflict = 'conflict'; Undone = 'undone'; Left = 'left' }
$pullColors = @{ Updated = 'Green'; Moved = 'Green'; Current = 'DarkGray'; Ahead = 'Cyan'; Planned = 'Cyan'; Restored = 'Green'; Skipped = 'Yellow'; Failed = 'Red'; Conflict = 'Yellow'; Undone = 'Yellow'; Left = 'Yellow' }

function Write-PullResult {
	param([object]$Result)
	$details = @($Result.Branch, $Result.Range, $Result.Message) | Where-Object { $_ }
	Write-Host ("{0,-9}{1}" -f $pullLabels[$Result.Status], $Result.Key) -ForegroundColor $pullColors[$Result.Status] -NoNewline
	Write-Host "  $($details -join '  ')" -ForegroundColor Gray
	if ($Result.Warning) { Write-Host "         $($Result.Warning)" -ForegroundColor Yellow }
}

# An update of the main copy of a repository whose builds pump copies, such as DevTools: its build marks are now of
# another commit.
function Set-PullBuildWarning {
	param([object]$Result)
	$entry = Get-CloneBaselineEntry $Result.Clone.Path
	if ($entry -and -not $entry.baseline -and $Result.Worktree -and (Get-BaselineNormalizedPath $Result.Worktree) -ieq (Get-BaselineNormalizedPath $Result.Clone.Path)) {
		$Result.Warning = "Its build2 marks are out of date now: pump copies no bin folder from it until build2 builds there."
	}
}

# ---- The update ----

# Stashes the local changes of the checkout, updates the checkout, and restores the changes. The mark keeps the stash
# commit until the changes are back. Ctrl+C before the update ends restores the changes.
function Invoke-PullStashUpdate {
	param([object]$Result)
	$worktree = $Result.Worktree
	$before = (Invoke-PullGit $worktree @('rev-parse', '-q', '--verify', 'refs/stash')).Lines | Select-Object -First 1
	$push = Invoke-PullGit $worktree @('stash', 'push', '--quiet', '-m', "PullAll: the changes before the update of $($Result.Branch) to $(Get-PullShort $Result.New)")
	$stash = (Invoke-PullGit $worktree @('rev-parse', '-q', '--verify', 'refs/stash')).Lines | Select-Object -First 1
	if (-not $stash -or $stash -eq $before) { return Set-PullResult $Result Failed "git stash saved nothing: $($push.Message)" }
	$Result.Stash = $stash
	Save-PullMarker $Result
	$phase = 'stashed'
	try {
		$merge = Invoke-PullGit $worktree @('merge', '--ff-only', '--no-autostash', '--quiet', $Result.New)
		if ($merge.Code) {
			$restore = Restore-PullStash $worktree $stash
			$phase = 'done'
			if ($restore -eq 'Applied') {
				Remove-PullMarker $Result
				return Set-PullResult $Result Skipped "git did not update the checkout: $($merge.Message). Your changes are back."
			}
			return Set-PullResult $Result Failed "git did not update the checkout: $($merge.Message). Your changes are in the stash commit $stash."
		}
		$phase = 'restoring'
		$restore = Restore-PullStash $worktree $stash
		$phase = 'done'
		if ($restore -eq 'Applied') {
			Remove-PullMarker $Result
			$null = Set-PullResult $Result Updated "your local changes are back"
			Set-PullBuildWarning $Result
			return $Result
		}
		if ($restore -eq 'Conflict') {
			$Result.Started = $true
			$Result.Files = Get-PullUnmerged $worktree
			Save-PullConflictTree $Result
			return Set-PullResult $Result Conflict "your local changes conflict with the update in: $(Format-PullFiles $Result.Files)"
		}
		Set-PullResult $Result Failed "git could not restore your changes: $restore. They are in the stash commit $stash."
	} finally {
		if ($phase -eq 'stashed') {
			# Stopped before the update ended: the stash commit applies to the commit before or after the update.
			try {
				if ((Restore-PullStash $worktree $stash) -eq 'Applied') { Remove-PullMarker $Result }
			} catch { }
		}
	}
}

# Whether the checkout is still on the branch of the result, at one of the commits. The user can switch the branch or
# commit after an earlier run: a restore or an undo would then change another branch, or drop the new commit.
function Test-PullCheckoutAt {
	param([object]$Result, [string[]]$Commits)
	$head = (Invoke-PullGit $Result.Worktree @('symbolic-ref', '-q', 'HEAD')).Lines | Select-Object -First 1
	$commit = (Invoke-PullGit $Result.Worktree @('rev-parse', '-q', '--verify', 'HEAD')).Lines | Select-Object -First 1
	$head -eq "refs/heads/$($Result.Branch)" -and $commit -and $commit -in $Commits
}

# The text for a checkout that is not where PullAll left it.
function Get-PullMovedText {
	param([object]$Result)
	$entry = Get-PullStashEntry $Result.Worktree $Result.Stash
	"the checkout of $($Result.Worktree) is not on $($Result.Branch) at $(Get-PullShort $Result.New) now, so PullAll does not touch it. Your changes are in $entry ($(Get-PullShort $Result.Stash)): git stash pop $entry restores them, and git stash drop $entry drops them when you have them"
}

# The changed files of the checkout that the stash commit does not change: changes made after the restore stopped. An
# undo, and an abort in GitExtensions, would discard them.
function Get-PullOtherChanges {
	param([object]$Result)
	$stashFiles = Invoke-PullGit $Result.Worktree @('-c', 'core.quotePath=false', 'diff', '--name-only', '--no-renames', $Result.Old, $Result.Stash)
	$changed = Invoke-PullGit $Result.Worktree @('-c', 'core.quotePath=false', 'diff', '--name-only', '--no-renames', 'HEAD')
	$set = [System.Collections.Generic.HashSet[string]]::new([string[]]@($stashFiles.Lines), [StringComparer]::OrdinalIgnoreCase)
	, @($changed.Lines | Where-Object { $_ -and -not $set.Contains($_) })
}

function Get-PullOtherText {
	param([object]$Result, [string[]]$Files)
	$entry = Get-PullStashEntry $Result.Worktree $Result.Stash
	"the checkout of $($Result.Worktree) has other changes too, in: $(Format-PullFiles $Files). PullAll does not touch it: resolve the conflicts yourself, and then run git stash drop $entry"
}

# The tree of the files of the checkout, or $null. A copy of its index takes the files: the index of the checkout can
# have conflicts, and the copy keeps the times of the files, so that git reads only the changed files.
function Get-PullCheckoutTree {
	param([object]$Result)
	$index = Join-Path $Result.GitDir "pullall-$PID.index"
	$had = Test-Path Env:GIT_INDEX_FILE
	$saved = $env:GIT_INDEX_FILE
	try {
		[IO.File]::Copy((Join-Path $Result.GitDir 'index'), $index, $true)
		$env:GIT_INDEX_FILE = $index
		if ((Invoke-PullGit $Result.Worktree @('add', '-u')).Code) { return $null }
		$tree = Invoke-PullGit $Result.Worktree @('write-tree')
		if (-not $tree.Code) { $tree.Lines | Select-Object -First 1 }
	} catch {
		$null
	} finally {
		# git refuses an empty GIT_INDEX_FILE: remove the variable when it was not there.
		if ($had) { $env:GIT_INDEX_FILE = $saved } else { Remove-Item Env:GIT_INDEX_FILE -ErrorAction SilentlyContinue }
		Remove-Item -LiteralPath $index -Force -ErrorAction SilentlyContinue
	}
}

# Keeps the tree of the checkout right after the conflicts of a restore in the mark: a later run sees whether the user
# changed the files since then.
function Save-PullConflictTree {
	param([object]$Result)
	$Result.ConflictTree = Get-PullCheckoutTree $Result
	Save-PullMarker $Result
}

# Saves the checkout as a stash entry before an action that can discard its files, such as an undo. A restore of an
# earlier run can have new work of the user in the files of the restore. Returns $false when git cannot save it.
function Save-PullCheckout {
	param([object]$Result, [string]$Action)
	$tree = Get-PullCheckoutTree $Result
	if (-not $tree) { return $false }
	$text = "PullAll: the checkout of $($Result.Branch) before $Action"
	$index = Invoke-PullGit $Result.Worktree @('commit-tree', 'HEAD^{tree}', '-p', 'HEAD', '-m', "index on $($Result.Branch)")
	if ($index.Code) { return $false }
	$work = Invoke-PullGit $Result.Worktree @('commit-tree', $tree, '-p', 'HEAD', '-p', $index.Lines[0], '-m', $text)
	if ($work.Code) { return $false }
	if ((Invoke-PullGit $Result.Worktree @('stash', 'store', '-m', $text, $work.Lines[0])).Code) { return $false }
	$Result.Backup = $work.Lines[0]
	$true
}

# Undoes an update whose restore stopped on conflicts: the branch gets its commit back, and the changes come back.
function Undo-PullStashUpdate {
	param([object]$Result)
	if (-not (Test-PullCheckoutAt $Result @($Result.New))) { return Set-PullResult $Result Left (Get-PullMovedText $Result) }
	$other = Get-PullOtherChanges $Result
	if ($other.Count) { return Set-PullResult $Result Left (Get-PullOtherText $Result $other) }
	$reset = Invoke-PullGit $Result.Worktree @('reset', '--hard', '--quiet', $Result.Old)
	if ($reset.Code) { return Set-PullResult $Result Failed "git reset failed: $($reset.Message). Your changes are in the stash commit $($Result.Stash)." }
	$restore = Restore-PullStash $Result.Worktree $Result.Stash
	if ($restore -ne 'Applied') { return Set-PullResult $Result Failed "git could not restore your changes: $restore. They are in the stash commit $($Result.Stash)." }
	Remove-PullMarker $Result
	Set-PullResult $Result Undone "not updated: $($Result.Branch) is back at $(Get-PullShort $Result.Old), and your changes are back"
}

# Updates the main branch of a clone after its fetch. Returns the result.
function Update-PullClone {
	param([object]$Main, [object]$Fetch)
	$clone = $Main.Clone
	$result = New-PullResult $clone $Main.Branch
	if ($Main.Problem) { return Set-PullResult $result Skipped $Main.Problem }
	$branch = $Main.Branch
	$remoteName = "$($Main.Remote)/$($Main.RemoteBranch)"
	if ($Fetch.Code) {
		$text = @($Fetch.Error -split '\r?\n' | Where-Object { $_ -match '^(fatal|error):' } | Select-Object -First 1)[0]
		if (-not $text) { $text = Get-FirstLine $Fetch.Error }
		if ($Fetch.Error -match "couldn't find remote ref") {
			$head = Invoke-PullGit $clone.Path @('ls-remote', '--symref', $Main.Remote, 'HEAD')
			if ($head.Code -eq 0 -and ($head.Lines -join "`n") -match 'ref: refs/heads/(\S+)\s+HEAD') { $text = "$($Main.Remote) has no branch $($Main.RemoteBranch): its default branch is $($Matches[1])" }
		}
		return Set-PullResult $result Failed "the fetch failed: $text"
	}
	$state = (Invoke-PullGit $clone.Path @('for-each-ref', '--format=%(objectname)%09%(worktreepath)', "refs/heads/$branch")).Lines | Select-Object -First 1
	$fields = "$state".Split("`t")
	$old = $fields[0]
	if (-not $old) { return Set-PullResult $result Failed "the branch $branch is not there" }
	$gitWorktree = if ($fields.Count -gt 1 -and $fields[1]) { [IO.Path]::GetFullPath($fields[1].Replace('/', [IO.Path]::DirectorySeparatorChar)) }
	# The name below worktreeBase, as build2 and the other scripts name a worktree.
	$worktree = ConvertTo-WtBasePath $gitWorktree
	$new = (Invoke-PullGit $clone.Path @('rev-parse', '--verify', '-q', "refs/remotes/$remoteName^{commit}")).Lines | Select-Object -First 1
	if (-not $new) { return Set-PullResult $result Failed "refs/remotes/$remoteName is not there after the fetch" }
	$result.Old = $old
	$result.New = $new
	if ($old -eq $new) { return Set-PullResult $result Current '' }
	$counts = "$((Invoke-PullGit $clone.Path @('rev-list', '--left-right', '--count', "$old...$new")).Lines | Select-Object -First 1)".Trim() -split '\s+'
	$ahead = [int]$counts[0]
	$behind = [int]$counts[1]
	if (-not $behind) { return Set-PullResult $result Ahead "$ahead local commit$(if ($ahead -ne 1) { 's' }) not on $remoteName" }
	$result.Range = "$(Get-PullShort $old)..$(Get-PullShort $new) (+$behind)"
	if ($ahead) { return Set-PullResult $result Skipped "$branch and $remoteName diverged: $ahead local and $behind new commits" }

	if (-not $worktree) {
		$busy = Get-PullBusyBranch (Join-Path $clone.Path '.git') $branch
		if ($busy) { return Set-PullResult $result Skipped "$branch is $busy in a checkout" }
		if ($WhatIf) { return Set-PullResult $result Planned "would move ${branch}: no checkout has it" }
		$move = Invoke-PullGit $clone.Path @('update-ref', '-m', "PullAll: fast-forward to $remoteName", "refs/heads/$branch", $new, $old)
		if ($move.Code) { return Set-PullResult $result Failed "git update-ref failed: $($move.Message)" }
		return Set-PullResult $result Moved "no checkout has ${branch}: no file changed"
	}

	$result.Worktree = $worktree
	if (-not (Test-Path -LiteralPath $worktree -PathType Container)) { return Set-PullResult $result Skipped "the checkout of $branch is not there: $worktree (git worktree prune removes its record)" }
	$gitDir = Get-PullGitDir $worktree
	if (-not $gitDir) { return Set-PullResult $result Failed "git does not find the Git folder of $worktree" }
	$result.GitDir = $gitDir
	$operation = Get-PullOperation $gitDir
	if ($operation) { return Set-PullResult $result Skipped "$operation is in progress in $worktree" }
	if (Test-Path -LiteralPath (Join-Path $gitDir 'index.lock')) { return Set-PullResult $result Skipped "another git command works in $worktree (index.lock)" }
	if ((Test-CheckoutBuilding $worktree) -or ($gitWorktree -ine $worktree -and (Test-CheckoutBuilding $gitWorktree))) { return Set-PullResult $result Skipped "build2 builds in $worktree" }
	$where = if ((Get-BaselineNormalizedPath $worktree) -ieq (Get-BaselineNormalizedPath $clone.Path)) { 'the main copy' } else { $worktree }

	if ($WhatIf) {
		$overlap = Get-PullOverlap $worktree $old $new
		if (-not $overlap.Count) { return Set-PullResult $result Planned "would update the checkout of $where" }
		if ($UnattendedRun) { return Set-PullResult $result Skipped "the local changes in $where touch files of the update: $(Format-PullFiles $overlap)" }
		$prediction = Get-PullStashConflicts $worktree $old $new
		if ($prediction.Problem) { return Set-PullResult $result Skipped $prediction.Problem }
		if ($prediction.Files.Count) { return Set-PullResult $result Planned "would ask: your local changes in $where conflict with the update in: $(Format-PullFiles $prediction.Files)" }
		return Set-PullResult $result Planned "would stash your local changes in $where, update the checkout, and restore them"
	}

	$merge = Invoke-PullGit $worktree @('merge', '--ff-only', '--no-autostash', '--quiet', $new)
	if (-not $merge.Code) {
		$null = Set-PullResult $result Updated "the checkout of $where"
		Set-PullBuildWarning $result
		return $result
	}
	$overlap = Get-PullOverlap $worktree $old $new
	if (-not $overlap.Count) { return Set-PullResult $result Skipped "git did not update the checkout of $($where): $($merge.Message)" }
	$result.Files = $overlap
	if ($UnattendedRun) { return Set-PullResult $result Skipped "the local changes in $where touch files of the update: $(Format-PullFiles $overlap). Run PullAll with questions." }
	$prediction = Get-PullStashConflicts $worktree $old $new
	if ($prediction.Problem) { return Set-PullResult $result Skipped $prediction.Problem }
	if ($prediction.Files.Count) {
		$result.Files = $prediction.Files
		return Set-PullResult $result Conflict "your local changes in $where conflict with the update in: $(Format-PullFiles $prediction.Files)"
	}
	Invoke-PullStashUpdate $result
}

# The question about the conflicts of a clone, at the end of the run. A saved checkout stays unless the checkout has the
# same files after the action.
function Resolve-PullConflict {
	param([object]$Result)
	$null = Invoke-PullConflictQuestion $Result
	if (-not $Result.Backup) { return $Result }
	$entry = Get-PullStashEntry $Result.Worktree $Result.Backup
	if (-not $entry) { return $Result }
	$saved = (Invoke-PullGit $Result.Worktree @('rev-parse', "$($Result.Backup)^{tree}")).Lines | Select-Object -First 1
	if ((Get-PullCheckoutTree $Result) -eq $saved) {
		Remove-PullStashEntry $Result.Worktree $Result.Backup
		return $Result
	}
	$Result.Message += ". PullAll saved the checkout as it was before in $entry ($(Get-PullShort $Result.Backup)): git stash drop $entry drops it when you do not need it"
	$Result
}

# The resolvers run from the scripts folder: with conflicts in its own files, they cannot start. For that folder, the
# question offers only to undo or to leave the conflicts.
function Invoke-PullConflictQuestion {
	param([object]$Result)
	Write-Host ""
	Write-Host "$($Result.Key): $($Result.Message)" -ForegroundColor Cyan
	$own = $Result.Clone.Path -and (Get-BaselineNormalizedPath $Result.Clone.Path) -ieq $scriptsRoot
	if (-not $Result.Started) {
		if ($own) { return Set-PullResult $Result Skipped "not updated: $($Result.Message). The resolvers of PullAll run from this folder: update it yourself, such as with pull" }
		$choice = Read-PullConflictChoice '[C] Codex resolves them   [M] you resolve them manually   [S] skip: the clone stays as it is' @('C', 'M', 'S')
		if ($choice -eq 'S') { return Set-PullResult $Result Skipped "not updated: $($Result.Message)" }
		# The checkout can have changed during the run.
		if (-not (Test-PullCheckoutAt $Result @($Result.Old))) { return Set-PullResult $Result Skipped "the checkout changed during the run: run PullAll again" }
		$null = Invoke-PullStashUpdate $Result
		if ($Result.Status -ne 'Conflict') { return $Result }
	} else {
		if (-not (Test-PullCheckoutAt $Result @($Result.New))) { return Set-PullResult $Result Left (Get-PullMovedText $Result) }
		# A restore of an earlier run: the user can have worked in the checkout since then.
		$other = Get-PullOtherChanges $Result
		if ($other.Count) { return Set-PullResult $Result Left (Get-PullOtherText $Result $other) }
		$undo = "[U] undo: $($Result.Branch) gets back its commit, and your changes come back   [L] leave the conflicts"
		$choice = if ($own) { Read-PullConflictChoice $undo @('U', 'L') } else { Read-PullConflictChoice "[C] Codex resolves them   [M] you resolve them manually   $undo" @('C', 'M', 'U', 'L') }
		if ($choice -eq 'L') { return Set-PullResult $Result Left "the conflicts stay in $($Result.Worktree): PullAll run again asks again" }
		# The user can have worked in the files of the restore since its conflicts: an undo, an abort of a resolver, and a
		# resolution from the versions of the conflict can discard that work.
		$action = if ($choice -eq 'U') { 'the undo' } else { 'the resolution' }
		$changed = -not $Result.ConflictTree -or (Get-PullCheckoutTree $Result) -ne $Result.ConflictTree
		if ($changed -and -not (Save-PullCheckout $Result $action)) { return Set-PullResult $Result Left "PullAll could not save the checkout of $($Result.Worktree) before $action, so the conflicts stay there" }
		if ($choice -eq 'U') { return Undo-PullStashUpdate $Result }
	}

	if ($choice -eq 'C') {
		$code = Invoke-PullStashResolver $Result.Worktree $Result.Stash
		$entry = Get-PullStashEntry $Result.Worktree $Result.Stash
		if ($code -eq 0 -and -not $entry) {
			Remove-PullMarker $Result
			$null = Set-PullResult $Result Updated 'Codex resolved the conflicts: your local changes are back'
			Set-PullBuildWarning $Result
			return $Result
		}
		if ($code -eq 1 -and -not $entry) {
			Remove-PullMarker $Result
			return Set-PullResult $Result Undone "not updated: $($Result.Branch) is back at $(Get-PullShort $Result.Old), and your changes are back"
		}
		return Set-PullResult $Result Left "the conflicts stay in $($Result.Worktree): PullAll run again continues them"
	}

	$code = Invoke-PullManualResolution $Result.Worktree
	$unmerged = Get-PullUnmerged $Result.Worktree
	if ($code -eq 0 -and $unmerged.Count) { return Set-PullResult $Result Left "the conflicts stay in $($Result.Worktree), in: $(Format-PullFiles $unmerged): PullAll run again asks again" }
	if ($code -eq 0) {
		# The changes stay as changes of the checkout, not staged.
		$null = Invoke-PullGit $Result.Worktree @('reset', '--quiet')
		Remove-PullStashEntry $Result.Worktree $Result.Stash
		Remove-PullMarker $Result
		$null = Set-PullResult $Result Updated 'the conflicts are resolved: your local changes are back'
		Set-PullBuildWarning $Result
		return $Result
	}
	Undo-PullStashUpdate $Result
}

# ---- The run ----

$UnattendedRun = $NonInteractive -or -not (Test-PullAllConsole)

# One run at a time: two runs would stash and restore the same changes.
try {
	$runLock = [System.Threading.Mutex]::new($false, 'Global\Scripts.PullAll')
	try { $ownsLock = $runLock.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $ownsLock = $true }
} catch [System.UnauthorizedAccessException] {
	# An elevated run, or a run of another user, has it.
	$ownsLock = $false
}
if (-not $ownsLock) {
	Write-Host "Another PullAll runs now." -ForegroundColor Yellow
	exit 1
}

# The bare name PullAll runs this script in the current session, which would keep the mutex until its end.
try {
	$list = Read-PullAllList
	if ($null -eq $list) {
		Write-Host "No list of clones yet: run PullAllSetup first." -ForegroundColor Yellow
		exit 1
	}
	if ($WhatIf) { Write-Host "-WhatIf: PullAll fetches, and changes no branch and no checkout." -ForegroundColor Cyan }

	$lastRunFile = Join-Path (Get-PullAllFolder) 'LastRun.json'
	$lastRun = try { Get-Content -LiteralPath $lastRunFile -Raw -ErrorAction Stop | ConvertFrom-Json } catch { $null }
	if ($lastRun.unattended -and -not $UnattendedRun) {
		$left = @($lastRun.results | Where-Object attention)
		if ($left.Count) {
			Write-Host "The run without questions at $(([datetime]$lastRun.time).ToString('g')) left $($left.Count) clones to look at:" -ForegroundColor Yellow
			foreach ($item in $left) { Write-Host "  $($item.key): $($item.message)" -ForegroundColor Yellow }
		}
	}

	$results = [System.Collections.Generic.List[object]]::new()
	$conflicts = [System.Collections.Generic.List[object]]::new()
	$scriptsRoot = Get-BaselineNormalizedPath $PSScriptRoot
	$ownMains = @()
	$clones = @(Get-LocalClones)
	$byKey = [System.Collections.Generic.Dictionary[string, object]]::new([StringComparer]::OrdinalIgnoreCase)
	foreach ($clone in $clones) { $byKey[$clone.Key] = $clone }

	$candidates = [System.Collections.Generic.List[object]]::new()
	foreach ($clone in $clones) {
		if (-not ($list.ContainsKey($clone.Key) -and $list[$clone.Key])) { continue }
		if ((Get-CloneBaselineEntry $clone.Path).baseline) {
			Write-Host "$($clone.Key): baseline and pump update it, not PullAll." -ForegroundColor DarkGray
			continue
		}
		$candidates.Add($clone)
	}
	$new = @($clones | Where-Object { -not $list.ContainsKey($_.Key) -and -not (Get-CloneBaselineEntry $_.Path).baseline } | ForEach-Object Key)
	if ($new.Count) { Write-Host "New clones, not in the list: $($new -join ', '). PullAllSetup adds them." -ForegroundColor DarkGray }
	foreach ($key in @($list.Keys | Where-Object { $list[$_] -and -not $byKey.ContainsKey($_) } | Sort-Object)) {
		$result = New-PullResult ([pscustomobject]@{ Key = $key; Path = $null }) $null
		$results.Add((Set-PullResult $result Failed "the folder is not there: PullAllSetup removes it from the list"))
		Write-PullResult $result
	}

	# Changes that an earlier run stashed and did not restore.
	$marked = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
	foreach ($result in @(Find-PullMarkers @($candidates))) {
		if (-not (Get-PullStashEntry $result.Worktree $result.Stash)) {
			# The user restored or dropped them.
			Remove-PullMarker $result
			continue
		}
		$results.Add($result)
		$entry = Get-PullStashEntry $result.Worktree $result.Stash
		$unmerged = Get-PullUnmerged $result.Worktree
		# The conflicts of the restore are resolved when the resolver of Codex has a record of this stash commit.
		$record = try { Get-Content -LiteralPath (Join-Path $result.GitDir 'stash-merge\session.json') -Raw -ErrorAction Stop | ConvertFrom-Json } catch { $null }
		$started = $unmerged.Count -or $record.stash -eq $result.Stash
		# A started restore is at the new commit; changes that did not come back can be at the commit before or after it.
		if (-not (Test-PullCheckoutAt $result $(if ($started) { @($result.New) } else { @($result.Old, $result.New) }))) {
			$null = Set-PullResult $result Skipped "an earlier PullAll stashed your local changes, and $(Get-PullMovedText $result)"
			Write-PullResult $result
			$null = $marked.Add($result.Clone.Path)
			continue
		}
		if ($started) {
			$result.Started = $true
			$result.Files = $unmerged
			$text = if ($unmerged.Count) { "stopped on conflicts in: $(Format-PullFiles $unmerged)" } else { 'did not end: Codex resolved the conflicts, and the stash entry stays' }
			$null = Set-PullResult $result Conflict "the restore of your local changes in $($result.Worktree) $text"
			Write-PullResult $result
			$conflicts.Add($result)
			$null = $marked.Add($result.Clone.Path)
			continue
		}
		$null = Set-PullResult $result Skipped "an earlier PullAll left your local changes of $($result.Worktree) in $entry ($(Get-PullShort $result.Stash))"
		$dirty = [bool](Invoke-PullGit $result.Worktree @('diff', '--quiet', 'HEAD')).Code
		if ($dirty) {
			# Another change of the checkout, or the changes of the stash entry, which an earlier run applied and did not drop:
			# an apply now would fail, and an undo would discard them.
			$result.Message += ", and the checkout has changes now. When they are these changes, run git stash drop $entry there; else git stash pop $entry after you commit or stash the others."
		}
		Write-PullResult $result
		if ($dirty -or $UnattendedRun -or $WhatIf -or -not (Confirm-Action "Restore them now?")) {
			$null = $marked.Add($result.Clone.Path)
			continue
		}
		$restore = Restore-PullStash $result.Worktree $result.Stash
		if ($restore -eq 'Applied') {
			Remove-PullMarker $result
			# The list and the update take the clone in this run.
			$null = Set-PullResult $result Restored "your local changes in $($result.Worktree) are back"
		} elseif ($restore -eq 'Conflict') {
			$result.Started = $true
			$result.Files = Get-PullUnmerged $result.Worktree
			Save-PullConflictTree $result
			$null = Set-PullResult $result Conflict "the restore of your local changes in $($result.Worktree) stopped on conflicts in: $(Format-PullFiles $result.Files)"
			$conflicts.Add($result)
			$null = $marked.Add($result.Clone.Path)
		} else {
			$null = Set-PullResult $result Failed "git could not restore your local changes: $restore"
			$null = $marked.Add($result.Clone.Path)
		}
		Write-PullResult $result
	}

	$chosen = @($candidates | Where-Object { -not $marked.Contains($_.Path) })
	if ($chosen.Count -and -not $UnattendedRun) {
		$width = (@($chosen | ForEach-Object { $_.Key.Length }) + 10 | Measure-Object -Maximum).Maximum
		$items = foreach ($clone in $chosen) {
			# The current branch of the main copy, from its HEAD file: no git for the list.
			$head = Get-Content -LiteralPath (Join-Path $clone.Path '.git\HEAD') -TotalCount 1 -ErrorAction SilentlyContinue
			$current = if ($head -match '^ref: refs/heads/(.+)$') { $Matches[1] } else { 'detached HEAD' }
			[pscustomobject]@{ Key = $clone.Key; Text = "$($clone.Key.PadRight($width)) $current" }
		}
		$keys = Select-PullAllClones @($items)
		if ($null -eq $keys) {
			$chosen = @()
		} else {
			$picked = [System.Collections.Generic.HashSet[string]]::new([string[]]@($keys), [StringComparer]::OrdinalIgnoreCase)
			$chosen = @($chosen | Where-Object { $picked.Contains($_.Key) })
		}
	}

	if ($chosen.Count) {
		$mains = @(Get-CloneMainBranches $chosen)
		$git = Find-Program 'git'
		$jobs = @($mains | Where-Object { -not $_.Problem } | ForEach-Object {
			[pscustomobject]@{ Key = $_.Clone.Path; Arguments = @('-C', $_.Clone.Path, 'fetch', '--no-auto-maintenance', $_.Remote, "+refs/heads/$($_.RemoteBranch):refs/remotes/$($_.Remote)/$($_.RemoteBranch)") }
		})
		$total = $jobs.Count
		$fetches = Invoke-NativeBatch -Program $git -Jobs $jobs -Throttle 8 -TimeoutSeconds 300 -Progress {
			param($done)
			Write-Progress -Activity 'PullAll fetches the main branches' -Status "$done of $total" -PercentComplete ([int](100 * $done / [Math]::Max(1, $total)))
		}
		Write-Progress -Activity 'PullAll fetches the main branches' -Completed

		$ownMains = @($mains | Where-Object { (Get-BaselineNormalizedPath $_.Clone.Path) -ieq $scriptsRoot })
		foreach ($main in @($mains | Where-Object { $_ -notin $ownMains } | Sort-Object { $_.Clone.Key })) {
			$result = Update-PullClone $main $fetches[$main.Clone.Path]
			Write-PullResult $result
			$results.Add($result)
			if ($result.Status -eq 'Conflict') { $conflicts.Add($result) }
		}
	}

	# The questions come before the update of the scripts folder: the resolvers run from it.
	$questions = -not $UnattendedRun -and -not $WhatIf
	if ($questions) {
		foreach ($result in $conflicts) {
			$null = Resolve-PullConflict $result
			Write-PullResult $result
		}
	}
	foreach ($main in $ownMains) {
		$result = Update-PullClone $main $fetches[$main.Clone.Path]
		Write-PullResult $result
		$results.Add($result)
		if ($result.Status -eq 'Conflict' -and $questions) {
			$null = Resolve-PullConflict $result
			Write-PullResult $result
		}
	}

	$attention = @($results | Where-Object Attention)
	$counts = $results | Group-Object Status | ForEach-Object { "$($pullLabels[$_.Name]) $($_.Count)" }
	Write-Host ""
	Write-Host "PullAll: $(if ($counts) { $counts -join ', ' } else { 'nothing to do' })." -ForegroundColor $(if ($attention.Count) { 'Yellow' } else { 'Green' })
	if ($attention.Count) {
		Write-Host "To look at:" -ForegroundColor Yellow
		foreach ($result in $attention) { Write-Host "  $($result.Key): $($result.Message)" -ForegroundColor Yellow }
	}
	foreach ($result in @($results | Where-Object Warning)) { Write-Host "$($result.Key): $($result.Warning)" -ForegroundColor Yellow }

	if (-not $WhatIf) {
		$record = [ordered]@{
			time = (Get-Date).ToString('o')
			unattended = [bool]$UnattendedRun
			results = @($results | ForEach-Object { [ordered]@{ key = $_.Key; status = $_.Status; message = $_.Message; attention = $_.Attention } })
		}
		$null = New-Item -ItemType Directory -Force -Path (Get-PullAllFolder)
		[IO.File]::WriteAllText($lastRunFile, (ConvertTo-Json $record -Depth 4))
	}
	exit $attention.Count
} finally {
	$runLock.ReleaseMutex()
	$runLock.Dispose()
}
