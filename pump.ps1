param(
	[string]$Base,
	[switch]$Force,
	[string]$WorkDir,
	[switch]$WhatIf,
	[switch]$Rescan,
	[switch]$IncludeDependents,
	[switch]$NoPlan
)

$ErrorActionPreference = "Stop"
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
# D:\GitHub\WiseTechGlobal\.Baselines\Pump-plan.md has the design.
# Before the merge, pump lists the branches of origin and drops the fetch refspecs and the origin refs of the branches
# that origin deleted (Repair-FetchRefspecs): such a refspec stops each plain git fetch.

# When launched from PowerShell the cwd is already the repo, so $WorkDir is only
# passed by the .cmd shim (from cmd.exe). Ignore it if it isn't an existing path
# so a stray first positional argument can't break the cd.
if ($WorkDir -and (Test-Path -LiteralPath $WorkDir -PathType Container)) { Set-Location $WorkDir }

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
if ($pendingMerge) {
	if ($WhatIf) {
		Write-Host "What if: a merge into '$currentBranch' is in progress, and pump finishes it first." -ForegroundColor Cyan
	} else {
		Write-Host "A merge into '$currentBranch' is in progress: pump finishes it." -ForegroundColor Cyan
		& $resolver
		if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
		if (-not $useEntry) { exit 0 }
		$continued = $true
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
	Write-Host ""
	Write-Host "== Merging '$baseBranch' at $short into '$currentBranch' ==" -ForegroundColor Cyan
	$ErrorActionPreference = "Continue"
	git merge $readyCommit --no-edit --quiet --no-stat -m "Merge branch '$baseBranch' into $currentBranch"
	$mergeExit = $LASTEXITCODE
	$ErrorActionPreference = "Stop"
	if ($mergeExit -eq 0) {
		Write-Host "Merge completed successfully." -ForegroundColor Green
		exit (Invoke-EntrySync)
	}
	$ErrorActionPreference = "Continue"
	$unmerged = @(git diff --name-only --diff-filter=U 2>$null)
	$ErrorActionPreference = "Stop"
	if ($unmerged.Count -eq 0) {
		Write-Host "Merge failed (see the message above). Nothing was changed." -ForegroundColor Red
		Wait-AnyKey
		exit $mergeExit
	}
	& $resolver -Target "'$baseBranch' at $short"
	if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
	exit (Invoke-EntrySync)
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

Write-Host ""
Write-Host "== Merging '$mergeRef' into '$currentBranch' ==" -ForegroundColor Cyan

$ErrorActionPreference = "Continue"
git merge $mergeRef --no-edit --quiet --no-stat
$mergeExit = $LASTEXITCODE
$ErrorActionPreference = "Stop"

if ($mergeExit -eq 0) {
	Write-Host "Merge completed successfully." -ForegroundColor Green
	exit 0
}

# A non-zero exit means either real conflicts or a plain failure (e.g. a dirty
# working tree that git refused to overwrite). Only launch the conflict resolver
# when there are genuinely unmerged paths; otherwise report git's own message.
$ErrorActionPreference = "Continue"
$unmerged = @(git diff --name-only --diff-filter=U 2>$null)
$ErrorActionPreference = "Stop"

if ($unmerged.Count -eq 0) {
	Write-Host "Merge failed (see the message above). Nothing was changed." -ForegroundColor Red
	Wait-AnyKey
	exit $mergeExit
}

& $resolver -Target "'$mergeRef'"
exit $LASTEXITCODE
