# sql-connection, sql-database, and sql-browse

**`sql-connection`** keeps DPAPI-encrypted SQL Server profiles in `%LOCALAPPDATA%\SqlConnections`; **`sql-database`** keeps plain-text database aliases for them in its `Databases` subfolder.

## Rules and tests

- Test both only with `-StorePath` set to a scratch folder and dummy connection strings; never read or change the real store.
- `sql-database discover` and `-Verify` connect to SQL Server: test them only against LocalDB (`(localdb)\MSSQLLocalDB` with Integrated Security).
- **`sql-browse`** is the interactive fzf tree over both, for the user only: it needs a console, and its test and database list connect to SQL Server.
- Test it with a scratch `-StorePath`, with `fzf` and `Read-Host` replaced by scripted functions, and connect only to LocalDB.
- Agent usage rules live in the `sql-connections` skill (`%USERPROFILE%\.agents\skills\sql-connections\SKILL.md`); update it when either command's behavior changes.
