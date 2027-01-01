# board and GetWIs

**`board`** and **`GetWIs`** read `~\ediProd.toml` through `Common/EdiProdSettings.ps1`.

## Behavior

- In Windows Terminal, `board` gives the tab the name of the open board and its color, which it resets when it ends.
- In Rex, the name has a square of this color, and the tab gets its earlier name when `board` ends.
- The file holds the staff code of `board`, the `[[command]]` tables that `Common/JobCommands.ps1` adds to the menus of the two commands, the `[[review]]` tables of `AspectReview`, and the `[tabColors]` table with the colors of the tabs of `board`, `AspectReview`, `Impl`, `Investigate`, and `Issue` (`Read-TabColorSettings`; without it, `#F1FF00`, `#00FF00` for an aspect review, `#1E90FF` for a code review, `#FF8C00` for `Impl`, `#9370DB` for `Investigate`, `#20B2AA` for the answers of `AspectReview -Questions`, and `#C43335` for `Issue`).
- `rboard` has the same keys of `[tabColors]`.
- `board -Help` describes the commands.
- A command with `run = "Impl"` and `args = ["-Task", "{TaskKey}"]` starts `Impl` for a task, and one with `run = "Investigate"` starts `Investigate`.
- A command with `mode = "tab"` opens a tab named after the job and the command, such as `WI01234567 — Aspect review`, with the color of its `tabColor`: `#RRGGBB`, or a key of `[tabColors]`.
- `rboard` of the ediTUI repository reads the same `[[command]]` tables: a change of their keys needs the same change there.
- The letter keys of the two menus also work in the Russian layout: give the keys of a new fzf list to `Add-JobMenuKeyPairs`, and the key that fzf returns to `Resolve-JobMenuKey`.

## Tests

- Test the two commands only with `-ConfigFile` set to a scratch file and with stub commands.
- Do not change the real `~\ediProd.toml`.
