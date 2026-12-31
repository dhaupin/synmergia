# Minimal scale shard / coordinator project (T151-SYN-16B6T)

A minimal Godot project for the mesh scale harness shard and coordinator
processes. It runs the real `NetworkManager` (ENet server + scoped broadcast),
real `CoordinatorService` (coordinator tick + TCP bus), real `TcpShardBus`,
real `GameConfig` and real `GameLog`, without booting the full game's 114
autoloads and 902 resources.

Run a shard or coordinator with the absolute entry-script path:

```
godot --headless --path srv/scale_shard \
  --script "$PWD/game/tests/support/mesh_coordinator.gd" -- --shards=1 --hold=8
godot --headless --path srv/scale_shard \
  --script "$PWD/game/tests/support/mesh_shard.gd" -- --shard_id=shard_1 ...
```

`core` and `adapters` are symlinks to the shared game directories so the real
scripts resolve their `res://core/...` and `res://adapters/...` preloads.
No import cache is needed: the minimal autoloads avoid the full project's
global class cache (`Scope`/rules engine etc.).

Autoloads loaded: `GameLog`, `CoordinatorService`, `GameConfig`,
`NetworkManager` (all real). Inert stubs: `AppFirewall` (keeps
`configure`/`can_connect`/`register_connection` for NetworkManager and the
harness per-IP cap lift), `InputManager`, `InteractionLayer`, `ChatService`,
`LoginService`, `NotificationService`, `TickService`. None of the stub
behavior sits on the scale shard/coordinator transport path.

## Production shard boot profile (T157-SYN-ZPJ83)

`scripts/mesh_prod_shard_project.sh <outdir>` stages the real production
`game/` tree (symlinked entries, copied `project.godot`, shared `.godot`
cache) and writes an `override.cfg` for every autoload in the real
`game/project.godot`. The policy is owned by
`scripts/check_mesh_prod_profile.py`:

- Real production autoloads (5): `GameLog`, `CoordinatorService`, `GameConfig`,
  `AppFirewall`, `NetworkManager`.
- Hook stubs (6): `ChatService`, `InputManager`, `InteractionLayer`,
  `LoginService`, `NotificationService`, `TickService`. `AppFirewall` is real
  and calls `NotificationService.notify()` on ban/block/admin-alert paths, so
  `stub_notification_service.gd` keeps that interface present.
- Every other autoload (103 currently; 104 with `MESH_PROD_KEEP_TICK=1`
  keeping real `TickService`) becomes `stub_noop.gd`.

The profile derives its autoload rows from the real `game/project.godot` on
every staging run. Run the drift check after any autoload or kept transport
script change:

```
python3 scripts/check_mesh_prod_profile.py
```

The check stages a temporary project and verifies: the override has the same
autoload names and order as the real project; real kept values match the
production paths; hooks and generic stubs resolve to existing stub files; no
kept real script in the preload closure references an unclassified autoload
or a hook method the stub lacks; and the staged project boots headlessly with
all autoload nodes present at the expected script paths and API methods
available. It exits non-zero on drift and leaves no temp dir in the repo.

Measured local (2 cores / 3.9 GiB, Godot 4.7.2 headless, no `.godot` cache):

- minimal shard with 30 peers: 147,032-147,088 KB RSS
- minimal coordinator with 2 shards / 4 peers: 146,828-146,848 KB RSS
- minimal guest with 30 peers: 134,776 KB RSS
- full-project shard on the same host: ~286,564 KB RSS; full coordinator
  ~285,532 KB RSS

The minimal processes sit close to the ~134 MB local headless Godot floor
(~102 MB shared engine/library pages plus ~31 MB anonymous memory). Two
minimal shards exchanged real foreign-source routes through the real TCP
broker and coordinator in a 2 x 2 probe (7 routes each way, 0 dropped).
