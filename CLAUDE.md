# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Personal Git/worktree/build helper scripts (PowerShell 7 + `.cmd` shims) for a Windows + Windows Terminal environment, wrapping `git`, `gh`, `fzf`, and MSBuild. Keep changes minimal, focused, and consistent with the conventions below.

A detailed conventions reference already exists at `.github/copilot-instructions.md` — read it; the points below are the load-bearing parts plus things only visible across multiple files.

## Architecture

- **`.cmd` shim + `.ps1` implementation pairs.** Each command (`repo`, `branches`, `commit`, `push`, `pull`, `pump`, `stash`, `build`, `clone`, `create`, `delete`, `drop`, `fetch`, `get`, `purge`, `changes`, `conflicts`, `sql-connection`, `sql-database`, `sql-browse`) is a `*.cmd` wrapper that forwards to the matching `*.ps1` via `pwsh -NoProfile -ExecutionPolicy Bypass -File`. Shims are minimal; some add a `git rev-parse --is-inside-work-tree` guard and pass `%CD%`/`%~1` as the first args (most `.ps1` take `-WorkDir` first).
- **`Common/common.ps1` is the single dot-source entry point.** It sources `Git.ps1`, `Vcs.ps1`, `Stash.ps1`, `FzfTree.ps1`, `copy-wt-extras.ps1`, `SqlConnections.ps1`, `Pave.ps1`, `EdiProdSettings.ps1`, `JobCommands.ps1`. Every `.ps1` begins with `param(...)`, then `$ErrorActionPreference = "Stop"`, then `. (Join-Path $PSScriptRoot "Common\common.ps1")`. Never dot-source files in `Common/` individually — always go through `common.ps1`. `repo.completion.ps1` provides shell argument completion (not auto-sourced).
- **`Configuration/` holds JSON config and generated caches.** `Paths.json` (clone/worktree base dirs, `defaultOwner`, `ownerAliases`, `worktreeAliases`), `Repositories.json`, `Build.json` (per-repo MSBuild targets + recent list). `RecentRepos.json` and `RepoCache.json` are generated (recent picks, cached `gh repo list`) — treat as data, not source; `RepoCache.json` has no auto-expiry (refresh with `-ForceRefresh`).

## Critical patterns (follow these exactly)

- **ErrorActionPreference toggling** is pervasive and load-bearing: with `Stop` as the default, any `git`/`gh` call whose non-zero exit is a *control-flow signal* (probing for a branch, PR, remote ref) must be wrapped `$ErrorActionPreference = "Continue"` … run … check `$LASTEXITCODE` … `$ErrorActionPreference = "Stop"`. Do this for every external command whose failure you expect.
- **Path resolution goes through helpers, never hard-coded.** Use `Get-PathsConfig`, `Get-RepoRoot` (preserves symlinks — do *not* use `git rev-parse --show-toplevel` for the working root), `Get-WtPath`/`Get-ExistingWtPath` (worktree paths), `Get-MainWorktreePath`. Worktrees live under `worktreeBase` as `{base}\{repo}\{branch}`; `worktreeAliases` can override the folder and enable short (≤30-char) names.
- **`main`/`master` are a pair** — always check both: `$branch -in @('main','master')`. Protected from deletion; PR creation and base-branch logic special-case them.
- **Windows Terminal integration** is gated on `$env:WT_SESSION`. When set, results open in a new tab via `wt --window 0 new-tab --title <t> --startingDirectory <d> pwsh -NoLogo [-NoExit -File <tempscript>]`; otherwise the script prints a `cd` hint. Worktree creation writes a temp `pwsh` script to `$env:TEMP` and runs it in the new tab. Preserve both branches in any UX change.
- **Shared interaction helpers** (in `common.ps1`) — reuse, don't reinvent: `Confirm-Action` (Y/n, default Y), `Wait-AnyKey`, `Ensure-Fzf` (offers winget install), `Invoke-Fzf` / the inline fzf style `--style=minimal --no-info --layout=reverse --pointer=">" --gutter=" " --color="pointer:green,fg+:green:bold,bg+:-1"`, `Invoke-PrCreate` (post-push PR offer, skips main/master & existing PRs).
- **Credentials:** `.gituser` files in repo ancestors are applied via `Apply-GitUser`, which routes github.com auth through `!gh auth git-credential` when `[github] user` is set. Don't bypass it in new clone/init flows.

## Style

- **Tabs, not spaces**, for indentation in `.ps1` files. Functions `PascalCase`, script-locals `camelCase`. Prefer returning objects; use `Write-Host` only for colored user-facing status.

## Git workflow (this repo only)

- **Work directly on `main` and push to `main`.** Do **not** create feature branches or pull requests for changes to this repository — commit to `main` and push there. (This overrides any default "branch first / open a PR" behavior.) Note this applies to *this* scripts repo; the scripts themselves still create branches/PRs for the WTG repos they operate on.

## Running / testing

- Commands run by name from any cwd (the repo is on `PATH`); the `.cmd` is the entry point. Most `.ps1` accept a leading `-WorkDir` to target a specific repo.
- **No build, lint, test suite, or CI.** Verify a change by invoking the affected `.cmd` against a real repo (or a scratch clone via `-WorkDir`). `build.ps1` shells out to a hard-coded MSBuild path and reads targets from `Configuration/Build.json`.
- **`sql-connection`** keeps DPAPI-encrypted SQL Server profiles in `%LOCALAPPDATA%\SqlConnections`; **`sql-database`** keeps plain-text database aliases for them in its `Databases` subfolder. Test both only with `-StorePath` set to a scratch folder and dummy connection strings; never read or change the real store. `sql-database discover` and `-Verify` connect to SQL Server: test them only against LocalDB (`(localdb)\MSSQLLocalDB` with Integrated Security). **`sql-browse`** is the interactive fzf tree over both, for the user only: it needs a console, and its test and database list connect to SQL Server. Test it with a scratch `-StorePath`, with `fzf` and `Read-Host` replaced by scripted functions, and connect only to LocalDB. Agent usage rules live in the `sql-connections` skill (`%USERPROFILE%\.agents\skills\sql-connections\SKILL.md`); update it when either command's behavior changes.
- **`board`** and **`GetWIs`** read `~\ediProd.toml` through `Common/EdiProdSettings.ps1`. The file holds the staff code of `board`, and the `[[command]]` tables that `Common/JobCommands.ps1` adds to the menus of the two commands. `board -Help` describes the commands. Test the two commands only with `-ConfigFile` set to a scratch file and with stub commands. Do not change the real `~\ediProd.toml`.
- External deps: `git`, `gh`, `fzf`, `pwsh` 7+ (7.1+ for `sql-connection`, `sql-database`, and `sql-browse`), Windows Terminal (optional), MSBuild (only for `build`), GitExtensions (optional, for merge-conflict UI).
