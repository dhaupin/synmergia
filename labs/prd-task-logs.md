# The log treadmill: one file per lane per day

**Status:** SHIPPED repo-side (2027-01-01, T0G2R6-SYN-0FEVS) as the
design below with the file keyed by the ROUND instead of the lane -- every task
key in this repo is lane `SYN`, so a per-lane file would put every round back in
one file. `scripts/tasks_log.py` owns the append, the split and the day index,
and `scripts/tasks_gate.sh` regenerates the indexes. The CLI-side pieces
(`log --lane`, `index --logs`, the lane-file header's log path) stay filed as
[dhaupin/appstruct#138](https://github.com/dhaupin/appstruct/issues/138).

**Task key:** `T166-SYN-9WZCJ`.

## The problem, measured

Every merge into `cairn` conflicts with every open PR that appends a log
section. In one round (T163/T164) the same three files conflicted and were
union-resolved **four times**:

```
CONFLICT (content): labs/tasks/log/2026-12-31.md
CONFLICT (content): labs/tasks/SYN.md
CONFLICT (content): labs/tasks/README.md
```

`SYN.md` and `README.md` are *rows* -- a row lands in a table and the merge is
usually clean once the two rows are adjacent. The log is the treadmill: every
round appends a `## <date>x -- <KEY> -- <title>` section to the **same day
file**, at the **same end-of-file line**, so git can never merge two of them.

It is not a discipline problem. `creadev-tasks log` writes exactly one path:

```js
// @creadev.org/tasks dist/cli.js
const path = join(dir, 'log', `${date}.md`);
writeAtomic(path, appendLog(existing, date, entry));
```

Two branches that both append are, by construction, two writers of one file.

## What was rejected, and why

- **`merge=union` in `.gitattributes`.** The obvious one-liner. Rejected: the
  merge happens on GitHub, and GitHub's server-side merge does not honour
  custom merge drivers (only `text`/`binary`/`linguist-*`). It also silently
  corrupts a file where either side *edited* rather than appended, which is a
  worse failure than a conflict because nobody sees it.
- **"Append in the round's last PR only."** Reduces the window; does not remove
  it. Two lanes still finish in the same hour.
- **One log file per round, linked from the day file.** Still one file per day
  for the links, so the index becomes the treadmill instead of the log.

## The design: a directory per day, a file per lane, a generated index

```
labs/tasks/log/
  2026-12-31.md            <- GENERATED index (do not edit)
  2026-12-31/
    scale.md               <- appended by scale/* branches only
    terrain.md             <- appended by terrain/* branches only
    world.md
```

- **The key is the WORK lane (the branch prefix), not the task-key lane.**
  This repo's task keys are all lane `SYN`; keying on that would put every
  round back in one file. The colliding lanes are the branch families --
  `scale/`, `terrain/`, `world/`, `ui/` -- so the file name is that prefix.
- **A lane's file is only ever appended by that lane's branches.** Two lanes
  cannot touch the same bytes, so a cross-lane merge has no log hunk at all.
  Two branches of the *same* lane still conflict, and that is correct: they
  are one lane's history and their order matters.
- **`log/<date>.md` stays a real path, and becomes generated.** It is the
  index: the day's lanes, each with its section headings and a link into the
  lane file. `creadev-tasks index --logs` rewrites it; a hand edit is
  overwritten by the next append, so the file cannot drift. `labs/TASKS.md`
  and `AGENTS.md` both point at `log/<date>.md`, and they stay true.
- **Append and index are one command.** `creadev-tasks log --lane scale`
  appends to `log/<date>/scale.md` **and** regenerates `log/<date>.md` in the
  same write, so a commit can never carry a stale index.

## What the CLI needs (`@creadev.org/tasks`)

Filed on appstruct. Four pieces, in order of need:

1. **`log --lane <slug>`** -- write `log/<date>/<slug>.md` instead of
   `log/<date>.md`. `<slug>` is `[a-z0-9][a-z0-9-]*`. No `--lane` keeps
   today's behaviour exactly (`log/<date>.md`), so a single-lane repo is
   unaffected and this is not a breaking change.
2. **`index --logs`** -- regenerate `log/<date>.md` from
   `log/<date>/*.md`: one section per lane, its headings in file order, each
   linking to the lane file. Idempotent; `--check` fails on a stale index
   (same shape as `export --check`).
3. **`check`** -- a lane file's sections must all carry that lane's task key
   (`## <date>x -- T165-SYN-657XV -- ...` -> lane `scale` for a `scale/`
   branch is *not* checkable from the file alone, so the rule is weaker and
   honest: every section heading in a lane file must carry a task key, and the
   day index must list every lane file that exists). A day index that names a
   lane file which does not exist, or misses one that does, is an error.
4. **`log --split <date>`** (optional, one-shot) -- move an existing
   `log/<date>.md` into `log/<date>/<slug>.md` by a `--lane` map, then write
   the index. Existing day files are append-only history and are NOT rewritten;
   a date is split once, by hand, when someone wants it.

## What shipped, and what is left

The layout is in the tree and the conversion is done:

```
labs/tasks/log/<date>.md          <- GENERATED index (do not edit)
labs/tasks/log/<date>/<round>.md  <- one round, written once
```

- `scripts/tasks_log.py append --key K --title T` writes the round file (body on
  stdin) and regenerates the day index in the same write.
- `scripts/tasks_log.py index --all [--check]` regenerates (or verifies) every
  day index; `scripts/tasks_gate.sh` runs it, so a stale index is repaired with
  a warning instead of blocking a merge.
- `scripts/tasks_log.py split --date D` is the one-shot conversion: 41 dated
  files became 573 round files with every heading and body line verified
  present.
- The old "resolve a union, then `fmt`" rule is dead: two rounds are two files,
  so there is no shared hunk to union.

Still upstream (`@creadev.org/tasks`): `log --lane <slug>`, `index --logs`, and
the lane-file header's `log/<date>.md` line, all on
[dhaupin/appstruct#138](https://github.com/dhaupin/appstruct/issues/138).

## Adoption, once the CLI ships

1. `log --lane <prefix>` in the round-notes step of every lane brief.
2. `index --logs` in `scripts/tasks_gate.sh` after `fmt`.
3. Split the current day's file (`log --split 2026-12-31`) as the worked
   example, so the shape is in the tree and not only in this document.

## Known defect in the CLI: `release` does not release a reservation

Measured 2027-01-02 on `@creadev.org/tasks@0.5.0` (T0G3WJ-SYN-4CF3X).

`labs/tasks/reserved.json` is the allocation ledger. A key is minted `held`;
the gate (`dist/validate.js`) answers

```
T0G3VD-SYN-DGZED is done but its reservation is still held; release it or drop the entry [stale-reservation]
```

whenever a `done` task's entry is not `"state": "released"`. The command that
message names cannot satisfy it:

```
$ node .../tasks/dist/cli.js release T0G3VD-SYN-DGZED
T0G3VD-SYN-DGZED done unowned (nobody held it)
$ python3 -c "import json;print([r['state'] for r in json.load(open('labs/tasks/reserved.json'))['reservations'] if r['id']=='T0G3VD-SYN-DGZED'])"
['held']
```

Three findings, in the order that makes them actionable:

1. **`release` only drops the OWNER, and only when a row has one.** After
   `set --status done` the owner is already cleared, so the command is a no-op
   on reservation state while its name and the gate's message both promise
   otherwise.
2. **`claim` refuses a `done` row** ("reopen it with `set --status todo` before
   claiming"), so the re-claim-then-release workaround is a three-step dance
   that also rewrites the row's status.
3. **`add` is the one door that consumes a reservation**
   (`consumeReservation()` in `dist/cli.js`: `add()` flips `held -> released`
   after it writes the row). A key minted and then filed by `add` needs no
   release at all -- the defect only bites a row written any other way
   (`set`, a hand edit, or a lane file restored from history), which is exactly
   what a merge resolution produces.

### The patch (appstruct, not this repo)

`reserved.json` and its state machine are the CLI's. Two candidate fixes, the
second better:

```js
// in release: end the reservation whether or not an owner was left
markReservation(dir, id, 'released');

// in close / set --status done: the same consume `add` already calls,
// because "the task is finished" is the same fact however the row got there
consumeReservation(dir, id);
```

The first closes the gate warning; the second covers every door. This belongs
in appstruct beside #138/#139 (the store-tooling issues this repo already files
there). The repo-side alternative -- a lane file rewritten from history, or a
hand edit of `held` -- is the workaround this round had to use twice
(T0G3VD-SYN-DGZED and, before it, any row restored by a merge union), so it
should not be normalised as policy.
