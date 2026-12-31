# The local clones of all owners, the main branch of a clone, and the list of the clones whose main branch PullAll
# brings up to date (PullAllSetup writes it).

# The local clones in githubBase and in the folders of ownerAliases outside it: the folders with a .git folder of their
# own, three folders deep at most. The search does not go into a clone. A .git file is a worktree or a submodule, not a
# clone. A folder whose name starts with a dot, such as .knowledge, counts. The baselines and worktreeBase do not count:
# only cwsync and the baseline command change a baseline. Key is the path from githubBase with /, such as
# WiseTechGlobal/Personal/Scripts, or the full path of a clone outside githubBase. The clones are in the order of Key.
function Get-LocalClones {
	$config = Get-PathsConfig
	$githubBase = Get-BaselineNormalizedPath ([string]$config.githubBase)
	$skip = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
	foreach ($entry in Get-BaselineEntries) {
		if ($entry.baseline) { $null = $skip.Add((Get-BaselineNormalizedPath $entry.baseline)) }
	}
	if ($config.worktreeBase) { $null = $skip.Add((Get-BaselineNormalizedPath $config.worktreeBase)) }
	$roots = @($githubBase) + @(@($config.ownerAliases) | Where-Object { $_.localPath } | ForEach-Object { Get-BaselineNormalizedPath $_.localPath } |
		Where-Object { -not (Test-PathUnder $_ $githubBase) })
	$found = [System.Collections.Generic.Dictionary[string, object]]::new([StringComparer]::OrdinalIgnoreCase)
	foreach ($root in $roots) {
		if (-not (Test-Path -LiteralPath $root -PathType Container)) { continue }
		$level = @($root)
		for ($depth = 1; $depth -le 3 -and $level.Count; $depth++) {
			$next = [System.Collections.Generic.List[string]]::new()
			foreach ($folder in $level) {
				foreach ($child in @(Get-ChildItem -LiteralPath $folder -Directory -Force -ErrorAction SilentlyContinue)) {
					$path = $child.FullName
					if ($child.Name -eq '.git' -or $skip.Contains($path)) { continue }
					# Scratch clones and links to other checkouts do not belong in the WSL update list.
					if ($IsLinux -and (($folder -ceq $githubBase -and $child.Name -ceq 'tmp') -or $child.LinkType)) { continue }
					if (Test-Path -LiteralPath (Join-Path $path '.git') -PathType Container) {
						if (-not $found.ContainsKey($path)) {
							$key = if (Test-PathUnder $path $githubBase) { [IO.Path]::GetRelativePath($githubBase, $path).Replace('\', '/') } else { $path }
							$found[$path] = [pscustomobject]@{ Key = $key; Path = $path; Name = $child.Name }
						}
						continue
					}
					# A link can lead back to a folder above it.
					if ($child.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
					$next.Add($path)
				}
			}
			$level = @($next)
		}
	}
	@($found.Values | Sort-Object Key)
}

# The baselines entry whose main copy is the clone, or $null. An entry with a baseline, such as CargoWise, changes its
# main copy only through baseline and pump: PullAll never changes it. Another clone of the same repository, such as
# CargoWise.Test, is an ordinary clone.
function Get-CloneBaselineEntry {
	param([string]$Path)
	$full = Get-BaselineNormalizedPath $Path
	foreach ($entry in Get-BaselineEntries) {
		if ($entry.mainCopy -and (Get-BaselineNormalizedPath $entry.mainCopy) -ieq $full) { return $entry }
	}
	$null
}

# The main branch of each clone, with one git for-each-ref and one git config for each clone, 16 runs at a time.
# - Branch: the local master or main; with both, the one that origin/HEAD names.
# - Remote and RemoteBranch: branch.<branch>.remote and branch.<branch>.merge, as git pull takes them, else origin and
#   the name of the branch.
# - Local: the commit of the branch. Worktree: the checkout in which the branch is checked out, or $null.
# - Problem: why the clone has no main branch to update, or $null.
function Get-CloneMainBranches {
	param([object[]]$Clones)
	$git = Find-Program 'git'
	if (-not $git) { throw 'git is not on PATH.' }
	$jobs = foreach ($clone in $Clones) {
		[pscustomobject]@{ Key = "refs|$($clone.Path)"; Arguments = @('-C', $clone.Path, 'for-each-ref', '--format=%(refname)%09%(objectname)%09%(symref)%09%(worktreepath)', 'refs/heads/master', 'refs/heads/main', 'refs/remotes/origin/HEAD') }
		[pscustomobject]@{ Key = "config|$($clone.Path)"; Arguments = @('-C', $clone.Path, 'config', '--get-regexp', '^branch\.(master|main)\.(remote|merge)$') }
	}
	$results = Invoke-NativeBatch -Program $git -Jobs @($jobs) -Throttle 16 -TimeoutSeconds 60
	foreach ($clone in $Clones) {
		$main = [pscustomobject]@{ Clone = $clone; Branch = $null; Remote = $null; RemoteBranch = $null; Local = $null; Worktree = $null; Problem = $null }
		$refs = $results["refs|$($clone.Path)"]
		if ($refs.Code) {
			$main.Problem = "git could not read the branches: $(Get-FirstLine $refs.Error)"
			$main
			continue
		}
		$locals = [ordered]@{}
		$originHead = $null
		foreach ($line in ([Text.Encoding]::UTF8.GetString($refs.Bytes) -split '\r?\n')) {
			$fields = $line.Split("`t")
			if ($fields.Count -lt 4) { continue }
			if ($fields[0] -match '^refs/heads/(master|main)$') { $locals[$Matches[1]] = [pscustomobject]@{ Commit = $fields[1]; Worktree = $fields[3] } }
			elseif ($fields[0] -eq 'refs/remotes/origin/HEAD' -and $fields[2] -match '^refs/remotes/origin/(.+)$') { $originHead = $Matches[1] }
		}
		$branch = if ($locals.Count -eq 1) { @($locals.Keys)[0] } elseif ($locals.Count -eq 2 -and $originHead -in $locals.Keys) { $originHead }
		if (-not $branch) {
			$main.Problem = if ($locals.Count) { 'it has both master and main, and origin/HEAD does not tell which one is the main branch' } else { 'it has no local master or main' }
			$main
			continue
		}
		$settings = @{}
		$config = $results["config|$($clone.Path)"]
		foreach ($line in ([Text.Encoding]::UTF8.GetString($config.Bytes) -split '\r?\n')) {
			if ($line -match '^branch\.(master|main)\.(remote|merge) (.+)$' -and $Matches[1] -ceq $branch) { $settings[$Matches[2]] = $Matches[3].Trim() }
		}
		$main.Branch = $branch
		$main.Local = $locals[$branch].Commit
		$worktree = $locals[$branch].Worktree
		if ($worktree) { $main.Worktree = [IO.Path]::GetFullPath($worktree.Replace('/', [IO.Path]::DirectorySeparatorChar)) }
		$main.Remote = if ($settings.remote) { $settings.remote } else { 'origin' }
		$main.RemoteBranch = if ($settings.merge) { $settings.merge -replace '^refs/heads/' } else { $branch }
		if ($main.Remote -eq '.') { $main.Problem = "$branch follows the local branch $($main.RemoteBranch), not a remote" }
		$main
	}
}

# ---- The list of PullAll ----
# %LOCALAPPDATA%\Scripts\PullAll\Repositories.json: { "repositories": { "<key>": true | false } }. The list is a choice
# for this computer, which PullAllSetup writes: a file in the scripts folder would be a change of a tracked file. A clone
# without a record is new. LastRun.json in the same folder has the result of the last run of PullAll.

function Get-PullAllFolder {
	Join-Path (Get-LocalDataFolder) 'Scripts\PullAll'
}

# The list: key -> whether PullAll updates the clone, or $null when PullAllSetup has not written it yet.
function Read-PullAllList {
	$path = Join-Path (Get-PullAllFolder) 'Repositories.json'
	if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
	$data = Get-Content -LiteralPath $path -Raw -Encoding utf8 | ConvertFrom-Json
	$list = [System.Collections.Generic.Dictionary[string, bool]]::new([StringComparer]::OrdinalIgnoreCase)
	foreach ($property in @($data.repositories.PSObject.Properties)) { $list[$property.Name] = [bool]$property.Value }
	, $list
}

function Save-PullAllList {
	param([System.Collections.IDictionary]$List)
	$folder = Get-PullAllFolder
	$null = New-Item -ItemType Directory -Force -Path $folder
	$repositories = [ordered]@{}
	foreach ($key in @($List.Keys | Sort-Object)) { $repositories[$key] = [bool]$List[$key] }
	[IO.File]::WriteAllText((Join-Path $folder 'Repositories.json'), (ConvertTo-Json @{ repositories = $repositories } -Depth 3))
}
