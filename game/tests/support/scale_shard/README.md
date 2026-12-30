# Minimal scale shard / coordinator project (T151-SYN-16B6T)

A minimal Godot project for the mesh scale harness shard and coordinator
processes. It runs the real `NetworkManager` (ENet server + scoped broadcast),
real `CoordinatorService` (coordinator tick + TCP bus), real `TcpShardBus`,
real `GameConfig` and real `GameLog`, without booting the full game's 108
autoloads and 902 resources.

Run a shard or coordinator with the absolute entry-script path:

```
godot --headless --path game/tests/support/scale_shard \
  --script "$PWD/game/tests/support/mesh_coordinator.gd" -- --shards=1 --hold=8
godot --headless --path game/tests/support/scale_shard \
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
`LoginService`, `TickService`. None of the stub behavior sits on the scale
shard/coordinator transport path.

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
