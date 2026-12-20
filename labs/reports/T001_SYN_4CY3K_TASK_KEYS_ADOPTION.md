# T001-SYN-4CY3K -- task keys adoption

Task key: T001-SYN-4CY3K

Adopted Mycelium's portable `T<number>-<LANE>-<nonce>` task-key
protocol for new Synmergia work (issue #318). The lane token is
`SYN`; the nonce is five Crockford Base32 characters.

## What changed

- `scripts/task_ids.py` allocates and checks keys. `next --lane SYN`
  allocates before a branch; `check` rejects duplicate full keys,
  duplicate bases with different nonces, a key without a lane or
  nonce, and an artifact with no `labs/TASKS.md` mention.
- `tests/test_task_ids.py` covers the parser, the allocator and the
  duplicate checks (17 tests).
- `.github/workflows/task-ids.yml` runs `check --legacy` and the tests
  on every push and pull request.
- `AGENTS.md`, `CONTRIBUTING.md` and `labs/subagent-tasks.md` carry the
  launch-prompt rule: the main thread allocates; a worker stops
  without a key and never picks its own.

## Duplicate legacy session IDs

`labs/TASKS.md` labels a session with the first token of its `##`
heading. These labels repeat. They are **reported, not renamed**: the
file header freezes the headings because the archive points at them,
and the protocol keeps legacy IDs valid. The new keys are the unique
namespace going forward.

| session id | occurrences | lines |
| --- | ---: | --- |
| `2026-11-04` | 10 | 7596, 7636, 7684, 7702, 7720, 8197, 8307, 8338, 8478, 8489 |
| `2026-11-08` | 3 | 8503, 8511, 8519 |
| `2026-11-09` | 4 | 8282, 8382, 8430, 8468 |
| `2026-11-14` | 5 | 7508, 7514, 7521, 7529, 7675 |
| `2026-11-15` | 3 | 7615, 7629, 7658 |
| `2026-11-28a` | 2 | 7465, 7997 |
| `2026-11-28d` | 2 | 7911, 7923 |
| `2026-11-28e` | 2 | 7882, 7897 |
| `2026-11-29g` | 2 | 7763, 7793 |
| `2026-11-30b` | 2 | 7342, 8547 |
| `2026-12-01` | 3 | 5549, 8610, 8671 |
| `2026-12-01b` | 2 | 8624, 8680 |
| `2026-12-02g` | 2 | 7271, 7289 |
| `2026-12-02h` | 2 | 7251, 7261 |
| `2026-12-02j` | 2 | 7187, 7197 |
| `2026-12-02k` | 2 | 7140, 7150 |
| `2026-12-03b` | 3 | 6437, 6463, 6979 |
| `2026-12-03c` | 2 | 6271, 7010 |
| `2026-12-03d` | 4 | 6214, 6254, 6406, 6858 |
| `2026-12-03e` | 3 | 6192, 6368, 6817 |
| `2026-12-03f` | 3 | 6126, 6313, 6765 |
| `2026-12-03g` | 2 | 5975, 6719 |
| `2026-12-03h` | 3 | 5930, 6075, 6644 |
| `2026-12-03i` | 3 | 5893, 6013, 6601 |
| `2026-12-03j` | 3 | 5679, 5851, 6529 |
| `2026-12-03k` | 4 | 5579, 5629, 5816, 6490 |
| `2026-12-03l` | 2 | 5654, 5785 |
| `2026-12-03m` | 2 | 5511, 5750 |
| `2026-12-03n` | 2 | 5478, 5726 |
| `2026-12-03o` | 2 | 5423, 5457 |
| `2026-12-04p` | 2 | 4733, 5176 |
| `2026-12-04r` | 2 | 4989, 5134 |
| `2026-12-04s` | 2 | 4947, 5111 |
| `2026-12-15c` | 2 | 9814, 10027 |
| `2026-12-19` | 2 | 10070, 10118 |

## Duplicate legacy round numbers

The session round counter and the terrain feature round counter share
a number in one place. The two headings are different work; the
terrain heading should say `terrain round 15` in a future doc edit.

| round | occurrences | lines |
| ---: | ---: | --- |
| 15 | 2 | 4566, 10118 |

## Use

```bash
python3 scripts/task_ids.py next --lane SYN
python3 scripts/task_ids.py check
python3 scripts/task_ids.py check --legacy
```

The full key goes in the branch slug, PR title, commit subject,
report or receipt filename, and the `Task key:` line of the new
`labs/TASKS.md` session.
