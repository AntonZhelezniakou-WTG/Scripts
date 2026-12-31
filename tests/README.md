# Tests

`tests\Run-Tests.ps1 [<name>, ...]` runs each `tests\<name>.Tests.ps1` in a new pwsh, four at a time, and its exit code is the number of failed tests.
`tests\TestHelpers.ps1` gives the scratch root, the scratch copy of the scripts (with a scratch `Paths.json`), scratch repositories, scratch `TMP`, `CLAUDE_CONFIG_DIR`, and `CODEX_HOME`, and the checks.
A test works only in its scratch folders, with stubs in wrapper scripts: never ediProd, GitHub, the clones, or the files of the user.
After a change of a command with tests, run its tests, and add a check for a new behavior.
For the other commands, verify a change by invoking the affected `.cmd` against a real repo (or a scratch clone via `-WorkDir`).

In Linux, the tests use the same files. [Common/Platform.md](../Common/Platform.md) gives the differences.

## Replacements of programs

- Do not delete, move, or change the name of a program, such as `qgl.exe`, `QuickGetLatest.exe`, `cmd.exe`, or `wt.exe`.
- Do not make a copy of a program with another name.
- Do not build a test `.exe` file with the name of a program, for example with `csc.exe`.
- These actions cause alerts of the security team.
- Replace the function that finds the program, runs it, or reads its processes.
- These functions are `Resolve-Qgl` in `build` and `build2`, `Get-QglRuns` in `build2`, `Get-TerminalProgram` in `common.ps1`, and `Find-AgyProgram`, `Invoke-AgyProcess`, and `Invoke-CodexRateLimitsRead` in `Common/AgentQuota.ps1`.
- In the test process, use `Mock` of Pester 5.
- Before a `Mock` of a function that only the script defines, define an empty function with that name.
- For a child process, such as a run with redirected input, use a wrapper script.
- It sets a global alias, such as `Set-Alias Get-TerminalProgram Get-TestTerminal -Scope Global`, and then runs the script.
- PowerShell uses an alias before a function with the same name, also before a function that the script defines.
- The replacement of a program gives the path of a script with another name.
- This script records its arguments in a file and ends with `exit <code>`.
- A script gets its arguments as an array, without the limit of 8191 characters of a cmd.exe command line.

## What the tests cover

- Each test file starts with a comment that tells what it covers. Write this comment for a new test.
