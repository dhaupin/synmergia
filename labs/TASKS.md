# Synmergia task board - retired

This board is closed. Work is tracked in the task store at
[`labs/tasks/`](./tasks/SYN.md), and the session notes that used to live
here were carried into `labs/tasks/log/<date>/<round>.md`, one file per round
(each day's `log/<date>.md` is the generated index of its rounds).

- The lane: [`labs/tasks/SYN.md`](./tasks/SYN.md)
- The id config: [`labs/tasks/tasks.config.json`](./tasks/tasks.config.json)
- Before the store: [`labs/TASKS_ARCHIVE.md`](./TASKS_ARCHIVE.md), plus every
  section of this board carried verbatim into the log. Git history is the
  record either way.

The store's index (`labs/tasks/README.md`) and each day's log index
(`labs/tasks/log/<date>.md`) are GENERATED and no longer tracked: they are
derived from the rows and the round files, `scripts/tasks_gate.sh` rewrites
them before it checks, and as tracked files they put a one-line-per-lane
summary in every PR's diff -- so every merge rewrote them and every open PR
conflicted (T0G360-SYN-J5Z58). Write them locally with the gate:

```sh
sh scripts/tasks_gate.sh        # regenerates both indexes, then checks --strict
```

(`npx @creadev.org/tasks index` is the silent no-op AGENTS.md warns about; the
gate resolves the real CLI and is the only honest door.)

## Filing work

Mint the key with the CLI -- never by hand, and never with a number:

```sh
npx @creadev.org/tasks@0.5.0 add --lane SYN --title "one clear goal" --link '#1234'
npx @creadev.org/tasks@0.5.0 list --lane SYN
```

Keys are the **slot** family (`T0G06Q-SYN-VX2AK`): the token after `T` is a
minute slot, so two agents in two clones cannot mint the same key. The config
that says so is `labs/tasks/tasks.config.json`, and it still reads the serial
history (`T###-SYN-<nonce>`).

## Claiming work

`creadev-tasks next` is the normal way a lane picks work. The row is the brief:
its title states the goal, its links carry the context, its id is the key.

```sh
creadev-tasks next labs/tasks --claim SYN-SCALE   # claimable rows, claimed in one call
creadev-tasks close <KEY> --link '#565'           # close with the PR that shipped it
```

Four rules, and they are the whole process: **one row at a time**, **claim
before work**, **close with the PR link**, and **run the focused gate sets for
the touched files before merging** (`scripts/test_select.sh` names them; JOBS=2,
one set at a time; the full sweep is CI's). A row that cannot be started as
written gets its TITLE fixed (`creadev-tasks set <KEY> --title "..."`), never a
brief written somewhere else.

## The gate

```sh
sh scripts/tasks_gate.sh
```

That is `npx @creadev.org/tasks@0.5.0 check labs/tasks --strict`, and CI runs
the same thing from `.github/workflows/task-ids.yml`. `scripts/task_ids.py`
stays as the legacy checker (an artifact still needs a mention somewhere, and
the frozen session ids still must not collide); its allocator is superseded by
the CLI.

What shipped belongs in `labs/tasks/log/<date>/<round>.md`, not in a row.
