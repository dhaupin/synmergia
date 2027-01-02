# Synmergia task board - retired

This board is closed. Work is tracked in the task store at
[`labs/tasks/`](./tasks/README.md), and the session notes that used to live
here were carried into `labs/tasks/log/<date>/<round>.md`, one file per round
(each day's `log/<date>.md` is the generated index of its rounds).

- The store's generated index: [`labs/tasks/README.md`](./tasks/README.md)
- The lane: [`labs/tasks/SYN.md`](./tasks/SYN.md)
- The id config: [`labs/tasks/tasks.config.json`](./tasks/tasks.config.json)
- Before the store: [`labs/TASKS_ARCHIVE.md`](./TASKS_ARCHIVE.md), plus every
  section of this board carried verbatim into the log. Git history is the
  record either way.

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
