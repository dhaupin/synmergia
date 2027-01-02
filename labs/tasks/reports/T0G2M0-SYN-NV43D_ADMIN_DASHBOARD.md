# T0G2M0-SYN-NV43D -- the web admin dashboard rebuilt on the real ladder

Task key: T0G2M0-SYN-NV43D
Lane: EXPERIENCES
Branch: `experiences/T0G2M0-SYN-NV43D-dashboard` (stacks on #549, row T0G2JW-SYN-HAZST)
Date: 2027-01-01

## What the page was

`src/components/admin/AdminDashboardView.tsx` was 1,247 lines of invented ops
chrome: five tabs (shards, DB adapters, QoS, GM shell, data explorer), a shard
picker, and a console that ran `SELECT * FROM accounts` through
`synmergiaBridge` -- a Postgres bridge the game never serves. Its `/help` text
listed `/create_account`, `/kv_set`, `/sim_login`: commands that exist nowhere
in `AdminCommands`. It rendered "LIVE /SRV BRIDGE" over data the game did not
produce, and it held its own idea of what an operator is, disconnected from the
three-rank ladder #549 had just installed.

## What the page is now

One wire, the game's own agent door.

- `src/lib/adminDoor.ts` -- the transport and the shapes. `fetchAdminModel`
  reads `GET /observe` and takes its `admin` block; `runAdminCommand` posts
  `{id: "admin_command", verb: "admin_command", value: {command, argv}}` to
  `/act`. `rungsFromCatalog` derives the ladder from the catalog's own
  `needed_rank`/`needed_rank_label`, so the page never spells a rung.
- `src/components/admin/AdminDashboardView.tsx` -- presentational: the rung
  held, the three keys behind it (body / keyring / owner), every door the ward
  gate names with this body's verdict, and the real command registry with a run
  box that shows the server's sentence.
- `src/components/admin/AdminConsole.tsx` -- the container: door URL and token
  (memory only, never stored), fetch, run, re-read after a run.
- `src/pages/AdminGate.tsx` -- the existing operator gate now wraps the console.

Every number on the screen is the server's. A rung is never asserted by the
page: the door asks `AdminRank.of_player`, and `AdminCommands.execute_command`
answers, so a refusal is the game's own sentence and a console cannot buy a
rank by claiming one.

## Receipts

All three shots are the built page (`vite build`, served from `dist/`) talking
to a REAL headless door: `SYN_AGENT=1 SYN_AGENT_DOOR_PORT=3789 godot --headless
--server --path game/`.

1. `T0G2M0-SYN-NV43D-live-console.png` -- the console after the operator key,
   LIVE against `http://127.0.0.1:3789`: rung `none`, account level 0 of 200,
   no key held, both doors sealed, and the door's 29-command catalog with its
   rungs.
2. `T0G2M0-SYN-NV43D-live-refusal.png` -- the run box after clicking `run` on
   `/list_players`. The answer is the door's, not the page's:
   `/admin_command needs a live body`.
3. `T0G2M0-SYN-NV43D-rungs-guide-gm.png` -- the same component at each rung
   (Guide, Game Master, Admin). The catalog and the doors are the block the
   live door published; the rung fields are overridden so one screenshot per
   rung exists. This is a RENDER receipt, not a game-state receipt: the
   behaviour behind each rung is pinned by `game/tests/test_admin_door.gd`.

`test_admin_door` (35 legs) is the law: the catalog is the real registry, every
row's `needed_rank` is `AdminRank.required_for_level`, a GM-class body holding
the Skywarden reads Game Master and both doors open, a Guide keeps moderation
reach, `/shutdown` is refused on the level key, and the door's refusal names
the key that failed.

## Not claimed

- No pixels from a real browser against a PUBLIC door: the page reaches
  loopback by default (`VITE_AGENT_DOOR_URL` overrides), and a public deploy
  needs the door behind the same origin or a tunnel. The page says OFFLINE with
  the URL it tried when it cannot reach one.
- The gate is honest friction on a static host, not a security boundary
  (`src/lib/gate.ts` says so); the real boundary is the door's token and the
  game's own `admit`.
