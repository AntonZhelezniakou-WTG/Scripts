# sql-connection, sql-database, and sql-browse

**`sql-connection`** keeps DPAPI-encrypted SQL Server profiles in `%LOCALAPPDATA%\SqlConnections`; **`sql-database`** keeps plain-text database aliases for them in its `Databases` subfolder.

## Use from WSL

- The three commands run in Windows PowerShell 7 (`pwsh.exe`) under the signed-in Windows user.
- Windows decrypts the saved profiles with the user's DPAPI keys.
- The launcher copies no credentials to Linux.
- The launcher keeps the terminal attached for the interactive tree and hidden input.
- For a separate store, give `-StorePath` a Windows path or a Linux folder accessible from Windows.
- The launcher maps the work volume to `W:` and converts other Linux paths with `wslpath`.

## Rules and tests

- Test both only with `-StorePath` set to a scratch folder and dummy connection strings; never read or change the real store.
- `sql-database discover` and `-Verify` connect to SQL Server: test them only against LocalDB (`(localdb)\MSSQLLocalDB` with Integrated Security).
- **`sql-browse`** is the interactive fzf tree over both, for the user only: it needs a console, and its test and database list connect to SQL Server.
- Test it with a scratch `-StorePath`, with `fzf` and `Read-Host` replaced by scripted functions, and connect only to LocalDB.
- Agent usage rules live in the `sql-connections` skill (`%USERPROFILE%\.agents\skills\sql-connections\SKILL.md`); update it when either command's behavior changes.
