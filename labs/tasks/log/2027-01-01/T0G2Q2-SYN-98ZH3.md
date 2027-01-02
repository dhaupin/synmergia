# T0G2Q2-SYN-98ZH3 -- a superseded run is CANCELLED, not a failed gate

Merging #554 showed it: `gate` carried `if: always()`, so when
`concurrency.cancel-in-progress` superseded a run (two runs on one ref -- a push
and a workflow_dispatch, or two lanes pushing seconds apart) every group came
back `cancelled`, the aggregate read that as "a test group did not pass", and the
`Godot Tests` check painted RED on a branch nobody broke. The fix is the job
condition: `!cancelled()`. A failure still posts the required name (a fail-fast
cancelled SIBLING leaves the matrix job's result `failure`), an empty matrix
still passes, and a superseded run now reads what it is -- cancelled -- instead
of accusing the tree.
