# fetch, purge, and narrow fetch settings

**Narrow fetch settings**: origin of CargoWise has about 25 000 branches.

## Refspecs

- A clone has a fetch refspec without a wildcard for each branch that it works with: `clone` and `Invoke-InvestigationClone` clone with `--single-branch`, `Fetch-Branch` fetches one branch with its refspec, and `Ensure-FetchRefspec` adds the refspec of a branch that a script pushes or fetches.
- Never run a plain `git fetch` in a script, and never add a refspec with a wildcard.
- A refspec of a branch that origin deleted, such as after the merge of its pull request, stops each plain `git fetch` ("couldn't find remote ref"), also of Fork and VS Code: `Repair-FetchRefspecs` removes such refspecs and the remote-tracking refs of these branches, with the list of `Get-OriginHeads` (one `git ls-remote --heads origin`: about 3 seconds in CargoWise).

## Refs that stay

- Only the refs of the branches of the clone go: of a refspec, of a local branch, or of the upstream of a local branch.
- Other refs stay, such as `refs/remotes/origin/pr/<number>`, which agents fetch for a review.
- A local branch with commits that its old origin ref does not have keeps that ref: `delete` compares the branch with it, and warns before it deletes commits that were never pushed.
- The refs of `main`, `master`, and the branch of `origin/HEAD`, and the settings `branch.<name>.*`, stay.

## Commands and deletion of refs

- `create`, `branches`, and `fetch` call `Repair-FetchRefspecs` after their list of the branches of origin, and `pump` before its merge.
- `Remove-RemoteRefs` deletes refs in one transaction of `git update-ref --stdin` (the lines end with LF: git refuses a CR): a `git update-ref -d` for each ref writes `packed-refs` each time, about 15 refs a second in a full clone of CargoWise.
- `purge` makes a clone narrow: it deletes the remote-tracking refs of origin except those of the main branch, of the local branches that origin has, and of a local branch with commits that were never pushed, and gives origin the refspecs of the main branch and of the local branches that origin has only.
- It stops in a baseline.
- `baseline` keeps the remote of the baseline narrow (`Repair-BaselineRemote`).
