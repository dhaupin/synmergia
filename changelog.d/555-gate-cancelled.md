### A superseded CI run reads CANCELLED, not a failed gate

`Godot Tests`' aggregate job carried `if: always()`, so when the workflow's
`concurrency.cancel-in-progress` superseded a run (two runs sharing a ref -- a
push and a dispatch, or two lanes pushing seconds apart) every group came back
`cancelled` and the aggregate reported that as "a test group did not pass". The
check painted red on a branch nobody broke.

The job condition is now `!cancelled()`: a real failure still posts the required
name (a fail-fast cancelled sibling leaves the matrix job's result `failure`),
an empty matrix still passes, and a superseded run reads as cancelled.
