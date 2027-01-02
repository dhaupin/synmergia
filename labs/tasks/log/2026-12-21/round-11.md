# Session 2026-12-21 (mycelium lane, part 2) - main caught up, and the SQL arm's planner

Task key: `T069-SYN-96MXM`.

**Main caught up.** `origin/main` and `origin/staging` were already identical
(`7c34fa7e`, the staging fast-forward lane working as designed), so only `cairn`
was behind: merged `origin/main` into it (`eb993059`, clean, 134 files --
the AAA icon/asset round). The clone had been SHALLOW (6 commits, no merge
base), so `git fetch --unshallow` came first; a merge attempted on the shallow
clone would have read the two branches as unrelated histories.

**Then the planner.** Profiling a 20-key IN-select (0.246 ms in-process, against
a 0.039 ms `db.get_many`) found two static AST walks running on EVERY plain
SELECT -- `_needs_qualified` and `_needed_columns`, together 38% of the
statement. Both are pure functions of an immutable statement and the table it
reads, and the parse cache already hands back the same object per SQL text, so
`Engine._select_shape` now memoises the pair (holding both objects, so their ids
stay unique while cached). DDL clears it.

| leg | before | after |
|---|---|---|
| `WHERE key IN (20)` | 0.246 ms | 0.133 ms (1.85x) |
| `WHERE key = $1` | 0.061 ms | 0.047 ms |

Through the bridge's wire: `get_many` 0.71 -> 0.80 of pg-bridge's SQLite.
mycelium PR #217, 16 new legs (`test_sql_select_shape_memo.py`), SQL slice
1,965 passed (1 pre-existing failure: `pymysql` absent for the mysql receipt).

**The finding that reframes the lane:** in-process 0.133 ms, over the door
~0.9 ms -- so ~0.75 ms of every single-statement call is the HTTP hop, in BOTH
sidecars. The engine is no longer the story for single statements; batching is
(`/batch` is 16x the single-statement door, and `DictStore.set_many` already
uses it). Writes remain the store's per-row WAL encode, which is the Rust lane's
job.
