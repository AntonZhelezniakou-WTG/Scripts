# GetReviewTaskPR

**`GetReviewTaskPR`** finds the pull requests of an ediProd review task, such as a code review: the GitHub links in the notes of the task, or else in the notes of the last completed SH0 task (Queue for DAT Test Run) of its workflow, of the SH0 tasks of the workflow that are not completed (5 at most, the last in the sequence first; a canceled task does not count), of the earlier closed tasks of the same type in the workflow (the review before an iteration; a design review has no SH0 task), or of the last completed SH0 task of its job when the workflow has none.

## Pull requests that count

- The developer gives the links in the SH0 task before DAT tests the pull requests.
- Links of an SH0 task that is not completed give a `warning` in the record of `-Format Json`: DAT did not complete its test run.
- `AspectReview` starts the review as usual, and shows the warning in the row of the pull requests of its top pane.
- The links in the records of cw-reviewer reviews (`CW-REVIEWER … : Containment Barrier [...]`) do not count.
- cw-reviewer adds its record to the first open CBC or CBF task of the job, also after a review of the PRs of another workflow.
- A code review or a functional review (CBC or CBF) reviews only the implementation.
- The PRs of the repositories of specifications and designs, such as `Customs.Specifications`, are for information, unless the task has no other PRs.
- These PRs and the other links of the notes of the task are in `otherPullRequests` of `-Format Json`.
- `-Ignore` takes the links of PRs that do not count, such as the PRs of other jobs that `OpenTaskPR` finds: notes with only these links count as notes without a link, and in a code or functional review, notes whose implementation PRs are all ignored give no PR, so that their specification does not count as a design under review (`tests/GetReviewTaskPR.Tests.ps1`, with stub ediProd reads).

## Reads of ediProd

- `GetReviewTaskPR` reads the task, the SH0 tasks, and the earlier tasks through the OData of the PAVE API, with the sign-in of the edi CLI.
- The job of the task comes from its workflow in that OData, or else from the PAVE job of the task (`/PAVE/jobs/<P9_ParentID>/by-entity-id`), as `Get-PaveWorkflowJob` does: the OData has no workflow of an incident.
- `GetReviewTaskPR -Help` gives its arguments, output, and exit codes.
- `Common/Pave.ps1` holds the sign-in and the task reads that it shares with `GetAspectTaskPR`.

## Tests

- `GetReviewTaskPR` only reads ediProd: test it with real tasks and `-NoLogin`, and test the other cases with a copy of the script that defines stub `Open-PaveTaskSession`, `Close-GlowSession`, `Get-PaveODataRecords`, `Get-PaveJob`, and `Read-PaveTaskNotes` functions after it loads `Common/common.ps1`: the real `Close-GlowSession` sends a request to ediProd.
