param(
	[string]$Base,
	[switch]$Force,
	[string]$WorkDir,
	[switch]$WhatIf,
	[switch]$Rescan,
	[switch]$IncludeDependents,
	[switch]$NoPlan,
	[string]$BaseCommit,
	[switch]$Help
)

if ($IsLinux) { Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility } # The start in Common\Platform.ps1
$ErrorActionPreference = "Stop"
if ($Help) {
	@'
pump [base] [-WorkDir <folder>] [-Force] [-WhatIf] [-Rescan] [-IncludeDependents] [-NoPlan]
Merge the base branch into the current branch. Show the plan with -NoPlan or preview with -WhatIf.
For a checkout without a baseline entry, pull supplies -BaseCommit to merge the local base it just updated.
'@
	exit 0
}
. (Join-Path $PSScriptRoot "Common\common.ps1")

# pump [<base>] [-Force] [-WhatIf] [-Rescan] [-IncludeDependents] [-NoPlan]
# Merges the base branch into the current branch. In a repository with an entry in the baselines section of
# Paths.json, it merges the ready commit, whose build the source checkout has, and then brings the worktree to it:
# - CargoWise (an entry with a baseline): bin from the baseline, as CWPump does.
# - An entry without a baseline, such as DevTools: the main copy is the source. pump copies the bin folder of each
#   top target whose build mark (build2) is valid for the commit of the main copy. When the main copy is not on the
#   branch of the entry or has no build mark, pump merges origin/<base> and does not change the build output.
# Both kinds then copy the untracked content of the main copy by its inventory (pump asks one time about unknown
# content), and show the build plan: the steps that build what the branch changes. Then pump does them without a
# question. -Force does all without questions. -WhatIf shows the inventory, the build output, and the build plan, and
# changes nothing. -Rescan makes the inventory again. -IncludeDependents adds the projects that reference a changed
# project to the plan. -NoPlan shows the build plan and does not do it, and copies no package folders, such as
# node_modules: pull uses it, as it stashes the changes of the worktree for the merge.
# C:\git\WiseTechGlobal\.Baselines\Pump-plan.md has the design.
# Before the merge, pump lists the branches of origin and drops the fetch refspecs and the origin refs of the branches
# that origin deleted (Repair-FetchRefspecs): such a refspec stops each plain git fetch.
# git starts no merge that changes a file with uncommitted changes. pump then tells these files and asks: S stashes
# all uncommitted changes and puts them back after the merge, D moves the changes of these files to a stash entry, V
# shows them, and C cancels. -Force, and a run without a console, tell the files and end with exit code 1.

# When launched from PowerShell the cwd is already the repo, so $WorkDir is only
# passed by the .cmd shim (from cmd.exe). Ignore it if it isn't an existing path
# so a stray first positional argument can't break the cd.
if ($WorkDir -and (Test-Path -LiteralPath $WorkDir -PathType Container)) { Set-Location -LiteralPath $WorkDir }

git rev-parse --is-inside-work-tree 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) {
	Write-Host "Error: not a git repository." -ForegroundColor Red
	Wait-AnyKey
	exit 1
}
Assert-NotInBaseline
# A release worktree of Patchback keeps the code and the bin of its release: pump would merge master and copy the bin of
# master into it. A merge of another base, such as the release branch, stays possible.
if (-not $Base -or $Base -in @('main', 'master') -or $Base -eq (Get-BaselineConfig).branch) { Assert-NotReleaseWorktree 'pump' }

# A pause before the end of a run of a person; -WhatIf and -Force do not wait.
function Wait-Pause {
	if (-not $WhatIf -and -not $Force) { Wait-AnyKey }
}

# Drops the fetch refspecs and the origin refs of the branches that origin deleted, such as after the merge of their pull
# requests (Repair-FetchRefspecs): such a refspec stops each plain git fetch. The list of the branches of origin takes
# about 3 seconds in CargoWise. Without it, pump goes on and changes nothing.
function Repair-PumpRefspecs {
	$heads = Get-OriginHeads $root
	if ($null -eq $heads) {
		Write-Host "Could not list the branches of origin: pump does not check the fetch refspecs." -ForegroundColor DarkGray
		return
	}
	Repair-FetchRefspecs -Path $root -OriginHeads $heads
}

$root = Get-RepoRoot
# In a repository with an entry (Paths.json, baselines), the base is the ready commit of its branch, whose build the
# source checkout has, not origin/master.
$entry       = Get-BaselineConfig
$hasBaseline = [bool]($entry -and $entry.baseline)
$useEntry    = [bool]$entry -and (-not $Base -or $Base -eq $entry.branch)
# The main copy of an entry without a baseline is the source itself: it merges origin/<base>.
if ($useEntry -and -not $hasBaseline -and (Get-BaselineNormalizedPath $root) -ieq (Get-BaselineNormalizedPath $entry.mainCopy)) {
	$useEntry = $false
}
# Codex resolves the conflicts of the merge, and the script commits it: 0 committed, 1 aborted, 3 left in progress.
$resolver = Join-Path $PSScriptRoot "Common\ResolveConflicts.ps1"

$source      = $null   # the state of the main copy of an entry without a baseline
$readyCommit = $null
$inventory   = $null
$buildStates = @()

# Shows the untracked content of the main copy and, for an entry without a baseline, the build output of its top
# targets, and asks about unknown content (not with -WhatIf or -Force).
function Initialize-EntrySync {
	$script:inventory = Get-CheckoutInventory -Source $entry.mainCopy -Entry $entry -Rescan:$Rescan -NoSave:$WhatIf
	Write-Host ""
	if ($hasBaseline) {
		$recorded = Get-CheckoutBaselineCommit $root
		$what = if ($recorded -eq $readyCommit) { 'has the build of' } else { 'gets the baseline build of' }
		Write-Host "bin $what $(Get-BaselineShort $readyCommit)." -ForegroundColor Cyan
	} else {
		$script:buildStates = @(Get-SourceBuildStates $source $inventory.TopTargets)
		Show-SourceReport -State $source -BuildStates $buildStates -Root $root -KeepOwnBuilds:$NoPlan
	}
	# pull stashes the changes of the worktree for this run: its package files can differ from those that the package
	# folders need, so no package folder is copied now
	if ($NoPlan) {
		foreach ($item in @($inventory.Items | Where-Object { $_.Kind -eq 'copy' -and @(Get-InventoryPackageFiles $_).Count -gt 0 })) {
			$item.Kind = 'skip'
			$item.Reason = 'not in a run with -NoPlan, as from pull'
		}
	}
	Show-InventoryReport $inventory
	Resolve-InventoryQuestions -Inventory $inventory -NoQuestions:($WhatIf -or $Force)
}

# The Rels of the top targets whose bin folders the sync would replace.
function Get-WouldReplace {
	if ($hasBaseline) {
		if ((Get-CheckoutBaselineCommit $root) -ne $readyCommit) { return @('') }
		return @()
	}
	$records = Read-TargetBuilds $root
	return @($buildStates | Where-Object { $_.Valid -and -not (Test-CheckoutHasSourceBuild -Root $root -Records $records -BuildState $_) } |
		Where-Object { $own = Get-TargetBuildRecord $records $_.Target.Rel; -not ($NoPlan -and $own -and $own['origin'] -eq 'build2') } |
		ForEach-Object { $_.Target.Rel })
}

# Shows the build plan of the changes of the branch since $Since and does its steps without a question.
function Invoke-PumpBuildPlan {
	param([string[]]$Replaced, [string]$Since)
	# An error here must not stop the caller: pull pops its stash after this call
	try {
		Reset-TargetCaches
		$plan = Get-BuildPlan -Root $root -Base $Since -Entry $entry -Replaced $Replaced -ReadyCommit $readyCommit -IncludeDependents:$IncludeDependents -Predicted:$WhatIf -SourceRoot $(if (-not $hasBaseline) { $entry.mainCopy })
		Show-BuildPlan $plan
	} catch {
		Write-Host "Error: pump cannot make the build plan: $($_.Exception.Message)" -ForegroundColor Red
		return $(if ($NoPlan) { 0 } else { 1 })
	}
	# -NoPlan: nothing was to run, so an error of the plan is only a note
	if ($plan.Error) { return $(if ($NoPlan) { 0 } else { 1 }) }
	if ($plan.Steps.Count -eq 0 -or $WhatIf) { return 0 }
	if ($NoPlan) {
		Write-Host "The build plan did not run (-NoPlan). Run pump to do it." -ForegroundColor Yellow
		return 0
	}
	$completed = $false
	try { $completed = Invoke-BuildPlan $plan } catch { Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red }
	if ($completed) {
		try { Save-PlanRecords -Root $root -Entry $entry -Plan $plan } catch { Write-Host "Cannot write the plan records: $($_.Exception.Message)" -ForegroundColor Yellow }
		Write-Host "The build plan is complete." -ForegroundColor Green
		return 0
	}
	Wait-Pause
	return 1
}

# Brings the build output and the untracked content of the worktree to the ready commit, which the branch must
# contain, and then runs the build plan.
function Invoke-EntrySync {
	# The conflict resolution can complete another merge that was in progress: the build output must match the code.
	$ErrorActionPreference = "Continue"
	git merge-base --is-ancestor $readyCommit HEAD 2>$null
	$contains = $LASTEXITCODE -eq 0
	$ErrorActionPreference = "Stop"
	if (-not $contains) {
		Write-Host "'$currentBranch' does not contain the ready commit $(Get-BaselineShort $readyCommit). Run pump again." -ForegroundColor Yellow
		Wait-Pause
		return 1
	}
	try {
		$failedBins = @()
		if ($hasBaseline) {
			$binReplaced = Sync-BaselineCheckout -Baseline $entry -Root $root -Commit $readyCommit -Inventory $inventory
			$replaced = @(if ($binReplaced -eq $true) { '' })
		} else {
			Reset-TargetCaches
			# The merge and its conflict resolution can take minutes, and build2 can change the main copy in that time: the
			# build states for the merged commit come from the marks of now
			$fresh = Get-SourceCheckoutState $entry
			$fresh.Commit = $readyCommit
			$states = @(Get-SourceBuildStates $fresh @(Get-TopTargets $fresh.Root))
			$sync = Sync-SourceCheckout -Entry $entry -Root $root -State $fresh -BuildStates $states -Inventory $inventory -KeepOwnBuilds:$NoPlan
			$replaced = @($sync.Replaced)
			$failedBins = @($sync.Failed)
		}
	} catch {
		Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
		Write-Host "The merge is complete. Run CWPump to update the build output and the other content." -ForegroundColor Yellow
		Wait-Pause
		return 1
	}
	if ($failedBins.Count -gt 0) {
		Write-Host "These bin folders do not have the build of $(Get-BaselineShort $readyCommit): $($failedBins -join ', '). Close the programs that use them, then run pump again." -ForegroundColor Yellow
		$null = Invoke-PumpBuildPlan -Replaced $replaced -Since $readyCommit
		Wait-Pause
		return 1
	}
	Write-Host "The build output has the build of $(Get-BaselineShort $readyCommit)." -ForegroundColor Green
	return (Invoke-PumpBuildPlan -Replaced $replaced -Since $readyCommit)
}

# ---- Uncommitted changes in the way of the merge ----
# git starts no merge that changes a file with uncommitted changes. It also starts no merge with staged changes, except
# a fast-forward. Before the merge, pump tells these files and asks what to do: stash all uncommitted changes and put
# them back after the merge, move the changes of these files to a stash entry and leave them there, or cancel. -Force,
# and a run without a console, tell the files and end. pump-stash.json in the Git folder of the checkout names the stash
# commit until the changes are back: pump run again puts them back, such as after a merge that stayed in progress. Codex
# resolves the conflicts of the changes with the merge (Common\ResolveConflicts.ps1 -Stash).

$pumpStashMark = 'pump-stash.json'
# The files that a list of the files in the way shows.
$pumpFileLimit = 15

# Whether a person can answer the question about the changes in the way. The tests replace it.
function Test-PumpConsole {
	-not [Console]::IsInputRedirected
}

# The first output line of git in the checkout, or $null.
function Get-PumpGitLine {
	param([string[]]$Arguments)
	(Invoke-StashGit $root $Arguments).Lines | Where-Object { $_ } | Select-Object -First 1
}

function Get-PumpStashMarkPath {
	$dir = Get-PumpGitLine @('rev-parse', '--absolute-git-dir')
	if ($dir) { Join-Path ([IO.Path]::GetFullPath($dir.Replace('/', [IO.Path]::DirectorySeparatorChar))) $pumpStashMark }
}

# The mark of stashed changes: stash (the stash commit), branch, target (the merged commit), and restoring (git stash
# apply stopped on conflicts, which are in the checkout). $null without a mark.
function Read-PumpStashMark {
	$path = Get-PumpStashMarkPath
	if (-not $path -or -not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
	try { Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -AsHashtable } catch { $null }
}

function Save-PumpStashMark {
	param([System.Collections.IDictionary]$Mark)
	[IO.File]::WriteAllText((Get-PumpStashMarkPath), (ConvertTo-Json -InputObject $Mark))
}

function Remove-PumpStashMark {
	$path = Get-PumpStashMarkPath
	if ($path) { Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue }
}

# The files whose uncommitted changes stop the merge of a commit. Changed: the files that the merge changes too. Staged:
# the other files with staged changes, which stop each merge that is not a fast-forward.
function Get-MergeBlockers {
	param([string]$Commit)
	$none = [pscustomobject]@{ Changed = @(); Staged = @(); All = @() }
	$names = @('-c', 'core.quotePath=false', 'diff', '--name-only', '--no-renames')
	# The changes of the checkout, and the staged changes: a file can have a staged change that the checkout does not have.
	$cached = @((Invoke-StashGit $root ($names + @('--cached', 'HEAD'))).Lines | Where-Object { $_ })
	$local = @(@((Invoke-StashGit $root ($names + 'HEAD')).Lines | Where-Object { $_ }) + $cached | Sort-Object -Unique)
	if (-not $local.Count) { return $none }
	$head = Get-PumpGitLine @('rev-parse', 'HEAD')
	$target = Get-PumpGitLine @('rev-parse', '-q', '--verify', "$Commit^{commit}")
	$base = Get-PumpGitLine @('merge-base', 'HEAD', $Commit)
	# Without a common commit, and when the branch has the commit, git starts no merge, and tells it.
	if (-not $target -or -not $base -or $base -eq $target) { return $none }
	$incoming = [System.Collections.Generic.HashSet[string]]::new([string[]]@((Invoke-StashGit $root ($names + @($base, $target))).Lines | Where-Object { $_ }), [StringComparer]::OrdinalIgnoreCase)
	$changed = @($local | Where-Object { $incoming.Contains($_) })
	$staged = @()
	if ($base -ne $head) {
		$seen = [System.Collections.Generic.HashSet[string]]::new([string[]]$changed, [StringComparer]::OrdinalIgnoreCase)
		$staged = @($cached | Where-Object { -not $seen.Contains($_) })
	}
	[pscustomobject]@{ Changed = $changed; Staged = $staged; All = @($changed + $staged) }
}

function Write-PumpFiles {
	param([string[]]$Files)
	foreach ($file in @($Files | Select-Object -First $pumpFileLimit)) { Write-Host "  $file" }
	if ($Files.Count -gt $pumpFileLimit) { Write-Host "  and $($Files.Count - $pumpFileLimit) more" -ForegroundColor DarkGray }
}

# Tells why the merge cannot start: the files of Get-MergeBlockers.
function Show-MergeBlockers {
	param([object]$Blockers, [string]$Name)
	Write-Host ""
	Write-Host "pump cannot merge $Name into '$currentBranch' now: uncommitted changes are in the way." -ForegroundColor Yellow
	if ($Blockers.Changed.Count) {
		$what = if ($Blockers.Changed.Count -eq 1) { 'this file, and the checkout has uncommitted changes of it' } else { "these $($Blockers.Changed.Count) files, and the checkout has uncommitted changes of them" }
		Write-Host "The merge changes $($what):"
		Write-PumpFiles $Blockers.Changed
	}
	if ($Blockers.Staged.Count) {
		$what = if ($Blockers.Staged.Count -eq 1) { 'this file has staged changes' } else { "these $($Blockers.Staged.Count) files have staged changes" }
		Write-Host "git starts this merge only without staged changes, and $($what):"
		Write-PumpFiles $Blockers.Staged
	}
}

# Shows the uncommitted changes of the files, of the first files of a long list.
function Show-BlockerChanges {
	param([string[]]$Files)
	$shown = @($Files | Select-Object -First $pumpFileLimit)
	$ErrorActionPreference = "Continue"
	git -C $root --no-pager --literal-pathspecs diff --color=always HEAD -- @shown | Out-Host
	$ErrorActionPreference = "Stop"
	if ($Files.Count -gt $shown.Count) { Write-Host "The other $($Files.Count - $shown.Count) files: git diff HEAD" -ForegroundColor DarkGray }
}

# Asks what to do with the uncommitted changes that stop the merge of a commit, and does it. Returns the stash commit
# with the changes that pump puts back after the merge, or $null when the merge can start without one. Cancel, and a run
# that cannot ask, end pump.
function Resolve-MergeBlockers {
	param([string]$Commit, [string]$Name)
	$blockers = Get-MergeBlockers $Commit
	if (-not $blockers.All.Count) { return $null }
	Show-MergeBlockers $blockers $Name
	if ($Force -or -not (Test-PumpConsole)) {
		Write-Host "Commit these changes, stash them (git stash), or discard them (git restore), and then run pump again. pump without -Force, in a console, asks what to do with them." -ForegroundColor Yellow
		exit 1
	}
	$files = @($blockers.All)
	$these = if ($files.Count -eq 1) { 'this file' } else { "these $($files.Count) files" }
	Write-Host ""
	Write-Host "  [S] Stash all uncommitted changes, merge, and put them back"
	Write-Host "  [D] Drop the changes of $($these): they go to a stash entry, and the merge runs without them"
	Write-Host "  [V] View the changes of $these"
	Write-Host "  [C] Cancel: pump changes nothing"
	while ($true) {
		$choice = Read-KeyChoice 'S, D, V, or C?' @('S', 'D', 'V', 'C', 'Escape')
		if ($choice -ne 'V') { break }
		Show-BlockerChanges $files
	}
	if ($choice -in 'C', 'Escape') {
		Write-Host "Cancelled." -ForegroundColor Yellow
		exit 0
	}
	$before = Get-NewestStashCommit $root
	if ($choice -eq 'S') {
		$push = Invoke-StashGit $root @('stash', 'push', '--quiet', '-m', "pump: the uncommitted changes before the merge of $Name into $currentBranch")
	} else {
		# A file with the paths: a long list does not go into a command line. The paths are literal, not patterns.
		$list = Join-Path ([IO.Path]::GetTempPath()) "pump-paths-$PID.txt"
		[IO.File]::WriteAllText($list, (($files -join "`n") + "`n"), [Text.UTF8Encoding]::new($false))
		try {
			$count = if ($files.Count -eq 1) { '1 file' } else { "$($files.Count) files" }
			$push = Invoke-StashGit $root @('--literal-pathspecs', 'stash', 'push', '--quiet', '-m', "pump: the changes of $count, dropped before the merge of $Name into $currentBranch", "--pathspec-from-file=$list")
		} finally {
			Remove-Item -LiteralPath $list -ErrorAction SilentlyContinue
		}
	}
	$stash = Get-NewestStashCommit $root
	if (-not $stash -or $stash -eq $before) {
		Write-Host "git stash saved nothing: $($push.Message)" -ForegroundColor Red
		Wait-AnyKey
		exit 1
	}
	$entry = Get-StashCommitEntry $root $stash
	if ($choice -eq 'D') {
		Write-Host "The changes of $these are in the stash entry $($entry): git stash pop ""$entry"" gives them back, and git stash drop ""$entry"" deletes them." -ForegroundColor Yellow
		return $null
	}
	Save-PumpStashMark ([ordered]@{ stash = $stash; branch = $currentBranch; target = (Get-PumpGitLine @('rev-parse', '-q', '--verify', "$Commit^{commit}")); time = (Get-Date).ToString('o') })
	Write-Host "Your uncommitted changes are in the stash entry $entry until the merge ends." -ForegroundColor DarkGray
	$stash
}

# Whether the branch is where pump put it for the stash commit: at the commit before the merge, at the merged commit (a
# fast-forward), or at a merge commit whose first parent is the commit before the merge. The abort of the resolver of
# Codex resets the branch to the commit before the merge: with other commits on the branch, it would discard them.
function Test-PumpStashPlace {
	param([string]$Stash, [string]$Target)
	$head = Get-PumpGitLine @('rev-parse', 'HEAD')
	$base = Get-PumpGitLine @('rev-parse', '-q', '--verify', "$Stash^1")
	if (-not $head -or -not $base) { return $false }
	if ($head -eq $base -or ($Target -and $head -eq $Target)) { return $true }
	$parents = @((Invoke-StashGit $root @('rev-parse', 'HEAD^@')).Lines | Where-Object { $_ })
	$parents.Count -ge 2 -and $parents[0] -eq $base
}

# Puts back the uncommitted changes of a stash commit of Resolve-MergeBlockers. Codex resolves their conflicts with the
# merge. Returns 0 when the changes are back, 1 when the merge is undone and the changes are back, and 3 when the
# conflicts or the stash entry stay: pump run again goes on.
function Restore-PumpChanges {
	param([string]$Stash)
	$mark = Read-PumpStashMark
	if (-not $mark -or $mark.stash -ne $Stash) { $mark = [ordered]@{ stash = $Stash; branch = $currentBranch } }
	$entry = Get-StashCommitEntry $root $Stash
	if (-not $entry) {
		# The entry went outside pump, such as with git stash pop.
		Remove-PumpStashMark
		return 0
	}
	if (-not $mark.restoring) {
		Write-Host "Restoring your uncommitted changes..." -ForegroundColor Cyan
		$result = Restore-StashCommit $root $Stash
		if ($result -eq 'Applied') {
			Remove-PumpStashMark
			Write-Host "Your uncommitted changes are back." -ForegroundColor Green
			return 0
		}
		if ($result -ne 'Conflict') {
			Write-Host "git could not put your uncommitted changes back: $result" -ForegroundColor Red
			Write-Host "They are in the stash entry $($entry): git stash pop ""$entry"" gives them back. pump run again tries again." -ForegroundColor Yellow
			return 3
		}
		$mark.restoring = $true
		Save-PumpStashMark $mark
		$unmerged = Get-UnmergedPaths $root
		Write-Host "Your uncommitted changes conflict with the merge in: $(($unmerged | Select-Object -First 5) -join ', ')$(if ($unmerged.Count -gt 5) { " and $($unmerged.Count - 5) more" })" -ForegroundColor Yellow
	}
	if (-not (Test-PumpStashPlace $Stash $mark.target)) {
		Remove-PumpStashMark
		Write-Host "The branch has other commits since pump stashed your uncommitted changes, so pump leaves their restore to you. Resolve the conflicts, and then delete the stash entry: git stash drop ""$entry""" -ForegroundColor Yellow
		return 3
	}
	# Out-Host: an output line of the script would come before the exit code in the result.
	& $resolver -Stash $Stash -Tool pump | Out-Host
	$code = $LASTEXITCODE
	if ($code -in 0, 1 -and -not (Get-StashCommitEntry $root $Stash)) { Remove-PumpStashMark }
	$code
}

# The stash commit of the mark of an earlier run on this branch, while its stash entry is there. A mark without its
# entry goes: the user restored or dropped the changes.
function Get-EarlierStash {
	$mark = Read-PumpStashMark
	if (-not $mark -or -not $mark.stash) { return $null }
	$entry = Get-StashCommitEntry $root $mark.stash
	if (-not $entry) {
		Remove-PumpStashMark
		return $null
	}
	if ($mark.branch -ne $currentBranch) {
		Write-Host "An earlier pump stashed your uncommitted changes of '$($mark.branch)' in the stash entry $entry. This is another branch: they stay there." -ForegroundColor Yellow
		return $null
	}
	$mark.stash
}

# Tells that the stashed changes wait for the end of a merge that stays in progress.
function Write-PumpStashWaits {
	param([string]$Stash)
	$entry = Get-StashCommitEntry $root $Stash
	if ($entry) { Write-Host "Your uncommitted changes stay in the stash entry $entry until the merge ends: pump run again finishes the merge and puts them back." -ForegroundColor Yellow }
}

# Merges a commit into the current branch. Before the merge, it asks about the uncommitted changes in its way
# (Resolve-MergeBlockers), and after it, it puts the stashed changes back. Codex resolves the conflicts of the merge.
# Name names the commit in the texts, such as 'origin/master'. Returns 0 when the merge is complete and the changes are
# back, or else the exit code of pump.
function Invoke-PumpMerge {
	param([string]$Commit, [string]$Name, [string]$Message)
	$stashed = Resolve-MergeBlockers $Commit $Name
	Write-Host ""
	Write-Host "== Merging $Name into '$currentBranch' ==" -ForegroundColor Cyan
	$arguments = @('merge', $Commit, '--no-edit', '--quiet', '--no-stat') + @(if ($Message) { '-m', $Message })
	$ErrorActionPreference = "Continue"
	git @arguments | Out-Host
	$mergeExit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"
	if ($mergeExit -eq 0) {
		Write-Host "Merge completed successfully." -ForegroundColor Green
	} else {
		# A non-zero exit means either real conflicts or a plain failure, such as untracked files that git refused to
		# overwrite. Only the unmerged paths go to the conflict resolver; otherwise git's own message tells the cause.
		$ErrorActionPreference = "Continue"
		$unmerged = @(git diff --name-only --diff-filter=U 2>$null)
		$ErrorActionPreference = "Stop"
		if ($unmerged.Count -eq 0) {
			Write-Host "Merge failed (see the message above). Nothing was changed." -ForegroundColor Red
			if ($stashed) { $null = Restore-PumpChanges $stashed }
			Wait-AnyKey
			return $mergeExit
		}
		& $resolver -Target $Name | Out-Host
		$code = $LASTEXITCODE
		if ($code -ne 0) {
			# 1: the merge is aborted, and the branch is at its commit again. 3: the merge stays in progress.
			if ($stashed -and $code -eq 1) { $null = Restore-PumpChanges $stashed } elseif ($stashed) { Write-PumpStashWaits $stashed }
			return $code
		}
	}
	if ($stashed) { return (Restore-PumpChanges $stashed) }
	0
}

$currentBranch = git symbolic-ref --short HEAD 2>$null
if (-not $currentBranch) {
	Write-Host "Error: cannot determine current branch (detached HEAD?)." -ForegroundColor Red
	Wait-AnyKey
	exit 1
}

if ($currentBranch -eq "master" -or $currentBranch -eq "main") {
	Write-Host "Already on '$currentBranch'. Nothing to merge." -ForegroundColor Yellow
	Wait-Pause
	exit 0
}

if ($useEntry -and -not $hasBaseline) {
	$source = Get-SourceCheckoutState $entry
	if ($source.Ready) {
		$readyCommit = $source.Commit
	} else {
		Write-Host "The main copy is not ready as the source of the build output: $($source.Reason)." -ForegroundColor Yellow
		Write-Host "pump merges origin/$($entry.branch) and does not change the build output." -ForegroundColor Yellow
		$useEntry = $false
	}
}

# A merge in progress: an earlier run stopped before the commit (Ctrl+C, or the user left the merge to resolve it).
# pump finishes it instead of a new merge; with an entry, the build output is updated after it.
$ErrorActionPreference = "Continue"
$pendingMerge = git rev-parse -q --verify MERGE_HEAD 2>$null
$ErrorActionPreference = "Stop"
$continued = $false
# The uncommitted changes that an earlier run stashed for its merge and did not put back: the run stopped, or its
# merge or its restore stayed in progress.
$earlierStash = Get-EarlierStash
if ($pendingMerge) {
	if ($WhatIf) {
		Write-Host "What if: a merge into '$currentBranch' is in progress, and pump finishes it first." -ForegroundColor Cyan
	} else {
		Write-Host "A merge into '$currentBranch' is in progress: pump finishes it." -ForegroundColor Cyan
		& $resolver
		$mergeCode = $LASTEXITCODE
		if ($earlierStash) {
			# 0: the merge is committed. 1: it is aborted, and the branch is at its commit again. 3: it stays in progress.
			if ($mergeCode -eq 3) {
				Write-PumpStashWaits $earlierStash
			} else {
				$restoreCode = Restore-PumpChanges $earlierStash | Select-Object -Last 1
				if ($mergeCode -eq 0 -and $restoreCode -ne 0) { exit $restoreCode }
			}
		}
		if ($mergeCode -ne 0) { exit $mergeCode }
		if (-not $useEntry) { exit 0 }
		$continued = $true
	}
} elseif ($earlierStash) {
	if ($WhatIf) {
		Write-Host "What if: pump first puts back the uncommitted changes that an earlier run stashed." -ForegroundColor Cyan
	} else {
		Write-Host "An earlier pump stashed your uncommitted changes for its merge: pump puts them back first." -ForegroundColor Cyan
		$restoreCode = Restore-PumpChanges $earlierStash | Select-Object -Last 1
		if ($restoreCode -ne 0) { exit $restoreCode }
	}
}

# Base branch to pull and merge: explicit argument, else local master/main.
if ($useEntry) {
	$baseBranch = $entry.branch
} elseif ($Base) {
	$baseBranch = $Base
} else {
	$baseBranch = Get-BaseBranch
	if (-not $baseBranch) {
		Write-Host "Error: neither 'master' nor 'main' found locally." -ForegroundColor Red
		Wait-AnyKey
		exit 1
	}
}

if ($baseBranch -eq $currentBranch) {
	Write-Host "'$baseBranch' is the current branch. Nothing to merge." -ForegroundColor Yellow
	Wait-Pause
	exit 0
}

if ($useEntry) {
	if ($hasBaseline) {
		try {
			$readyCommit = Get-ReadyBaselineCommit $entry
		} catch {
			Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
			Wait-AnyKey
			exit 1
		}
	}
	$short = Get-BaselineShort $readyCommit
	try {
		Initialize-EntrySync
	} catch {
		Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
		Wait-AnyKey
		exit 1
	}
	# The finished merge brought the ready commit: only the build output and the build plan are left.
	if ($continued) {
		$ErrorActionPreference = "Continue"
		git merge-base --is-ancestor $readyCommit HEAD 2>$null
		$contains = $LASTEXITCODE -eq 0
		$ErrorActionPreference = "Stop"
		if ($contains) { exit (Invoke-EntrySync) }
	}
	if ($WhatIf) {
		$ErrorActionPreference = "Continue"
		$since = "$(git merge-base HEAD $readyCommit 2>$null)".Trim()
		$ErrorActionPreference = "Stop"
		if (-not $since) { $since = $readyCommit }
		Write-Host ""
		Write-Host "What if: pump merges '$baseBranch' at $short into '$currentBranch', and then updates the build output." -ForegroundColor Cyan
		# The checkout has the commit of a baseline only after the merge of an earlier run.
		$blockers = Get-MergeBlockers $readyCommit
		if ($blockers.All.Count) {
			Show-MergeBlockers $blockers "'$baseBranch' at $short"
			Write-Host "What if: pump asks what to do with these changes before the merge." -ForegroundColor Cyan
		}
		$null = Invoke-PumpBuildPlan -Replaced (Get-WouldReplace) -Since $since
		exit 0
	}
	if (-not $Force) {
		$what = if ($hasBaseline) { "the baseline commit $short" } else { "$short of the main copy" }
		if (-not (Confirm-Action "Merge '$baseBranch' at $what into '$currentBranch', then update the build output?")) {
			Write-Host "Cancelled." -ForegroundColor Yellow
			exit 0
		}
	}
	Repair-PumpRefspecs
	if ($hasBaseline) {
		try {
			Update-BaselineRef $entry $readyCommit
		} catch {
			Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
			Wait-AnyKey
			exit 1
		}
	}
	$mergeCode = Invoke-PumpMerge -Commit $readyCommit -Name "'$baseBranch' at $short" -Message "Merge branch '$baseBranch' into $currentBranch" | Select-Object -Last 1
	# The build plan builds the uncommitted changes too: without them in the checkout, pump does not update the build output.
	if ($mergeCode -ne 0) { exit $mergeCode }
	exit (Invoke-EntrySync)
}

# pull already fetched the configured upstream. Its remote branch can have a
# different name. Merge exactly the commit that advanced the local base.
if ($BaseCommit) {
	$local = git rev-parse --verify "refs/heads/$baseBranch"
	if ($LASTEXITCODE -or $local -cne $BaseCommit) { throw "The local branch '$baseBranch' changed after pull." }
	if ($WhatIf) { Write-Host "What if: merge '$baseBranch' at $local into '$currentBranch'."; exit 0 }
	if (-not $Force -and -not (Confirm-Action "Merge '$baseBranch' into '$currentBranch'?" -Unattended No)) { exit 0 }
	exit (Invoke-PumpMerge -Commit $local -Name "'$baseBranch'" -Message "Merge branch '$baseBranch' into $currentBranch" | Select-Object -Last 1)
}

if ($WhatIf) {
	Write-Host "What if: pump pulls '$baseBranch' from origin and merges it into '$currentBranch'." -ForegroundColor Cyan
	exit 0
}

if (-not $Force) {
	if (-not (Confirm-Action "Pull '$baseBranch' from origin and merge into '$currentBranch'?")) {
		Write-Host "Cancelled." -ForegroundColor Yellow
		exit 0
	}
}

# Fetch the latest base from origin. Use the repo's per-branch refspec helpers so
# that origin/<base> is updated even in single-branch clones (a plain
# `git fetch origin <base>` would only move FETCH_HEAD there).
Write-Host ""
Write-Host "== Updating '$baseBranch' from origin ==" -ForegroundColor DarkGray
Fetch-Branch $baseBranch
# Register the refspec only for a base that origin has: for a local-only branch it
# would make every later plain `git fetch` fail.
if ($LASTEXITCODE -eq 0) { Ensure-FetchRefspec $baseBranch }
Repair-PumpRefspecs

# Decide what to merge: prefer the freshly-fetched origin ref, fall back to a
# local branch of the same name, otherwise there is nothing to merge.
$ErrorActionPreference = "Continue"
$hasOrigin = [bool](git rev-parse --verify --quiet "refs/remotes/origin/$baseBranch" 2>$null)
$hasLocal  = [bool](git rev-parse --verify --quiet "refs/heads/$baseBranch" 2>$null)
$ErrorActionPreference = "Stop"

if ($hasOrigin) {
	$mergeRef = "origin/$baseBranch"
} elseif ($hasLocal) {
	$mergeRef = $baseBranch
	Write-Host "Warning: '$baseBranch' not found on origin; merging local copy." -ForegroundColor Yellow
} else {
	Write-Host "Error: branch '$baseBranch' not found locally or on origin." -ForegroundColor Red
	Wait-AnyKey
	exit 1
}

exit (Invoke-PumpMerge -Commit $mergeRef -Name "'$mergeRef'" | Select-Object -Last 1)
