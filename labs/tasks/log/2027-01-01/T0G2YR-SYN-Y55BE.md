## T0G2YR-SYN-Y55BE -- the 100 m bench stage is retired; every boot call site names its ground

**What was wrong.** `globe_boot.boot(tree, radius, world)` defaulted `radius` to
100 m -- the prototype shell -- while the shipped planet is `world_main` at
20 km. The default was never inert: 33 call sites relied on it, so every content
test (combat, loot tables, onboarding, respawn, scene enemies) staged its NPCs
and seats on a shell none of them stands on. AGENTS.md already records the
cost: the town roster is authored in metres on the 20 km sphere, lands ~600 m
out on a 100 m globe, and measures 82-140 deg off a radial it does not stand on.

**What changed.** The arity is three REQUIRED arguments, so a stage is a named
decision at every site:

- `SHIPPED_WORLD = "world_main"`, `SHIPPED_RADIUS = 20000.0`, and
  `boot_shipped(tree)` for content tests (`test_combat_live`,
  `test_loot_tables_live`, `test_onboarding_live`, `test_respawn_live`,
  `test_scene_enemy_respawn`).
- `HERO_STAGE_M = 100.0` for the tests that measure the BODY on the shell the
  globe scene builds by itself (globe input parity, seat binding, agent driver,
  body door/lifecycle spec, keyboard loop, play-slice harness).
- `""` (an explicit small shell) for every other site.

**The gate.** `test_stage_law` (filed in smoke + world) asserts the shipped
constants, `boot_shipped`'s own stage, the five content tests' stage,
`HERO_STAGE_M` at the small-shell sites, NO default parameter on `boot`, and
scans all 39 `boot(` call sites in `game/tests` to fail a two-argument one. It
reads code, not doc comments (the header example writes `.boot(self)`).

**Receipts.** `test_stage_law` 25 legs PASS; combat / loot / onboarding /
respawn / scene respawn / seat binding / keyboard loop 7/7 PASS on the new
stages; smoke 28/28 PASS; set lint (880 names / 930 runnable / 50 pinned) and
tier lint PASS. PR #584.
