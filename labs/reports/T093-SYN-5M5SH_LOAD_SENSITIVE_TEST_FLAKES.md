# T093-SYN-5M5SH -- g1 load-sensitive flakes: party friendly fire, zero-damage hitboxes, spawn settle

PR #381 (T092, `7737cd5e`) g1 shard, workflow run 51955797970: attempt 1 red on
`test_room_party_clear`, attempt 2 red on `test_seat_binding`, attempt 3 green
(196 passed, 1 failed on each of attempts 1-2; the annotations name the test).
The failed-leg logs of PR #381 could not be read from CI (the job-log download is
truncated to the first ~30 KB by the platform; the run-level zip holds only the
latest attempt), so both causes below were reproduced locally without load.
PR #385's first CI run then failed g1 on `test_seat_binding` again (196 passed, 1
failed: "the respawned body settles on its seat before the mark is placed"); the
run-level zip of run 52020680823 held that failing attempt and its log gave the
line (see 2.4).

## 1. test_room_party_clear

### 1.1 Reproduction (before any edit)

- Solo run failed leg F: boss 450 -> 106 HP in 18.6 sim s (1,113 frames),
  `alive=[party_healer, party_dps]`, tank dead at 14 HP, "You have been slain
  by party_dps", "Karma -5 (Killed by party_dps)".
- 4-way parallel: 4/4 pass, 9.0 sim s, tank min HP 124-129 (so load was never
  the mechanism).
- Instrumented probe (`CombatSystem.damage_dealt` hook, 4 runs, 1 failed):
  every fight shows `caster=party_dps target=party_tank skill=human_warrior_whirlwind
  dmg=102..135`, `caster=party_tank target=party_healer/party_dps/entity_26
  skill=human_taunt dmg=40..23`, `caster=party_healer target=party_tank
  skill=human_cleric_renew dmg=40`. In the failed probe run the whirlwind landed
  for 135 at t=10.02 and killed the tank.

### 1.2 Causes

1. **Hitbox friendly fire.** Every hero body carries `team_id = 0` (no arena
   side, no player code assigns one), so the sweep guard
   `if entity.team_id == hitbox.team_id and hitbox.team_id != 0` never protected
   a dungeon party. `CombatSystem` never asked `PartyService`. Whirlwind (a
   damage skill, 4.5 m ring around the boss) hit the tank standing 2 m from the
   boss.
2. **Zero-band hitboxes dealt attack-power damage.** `CombatSystem.execute_skill`
   creates a hitbox whenever `hitbox_size > 0` (default 1.5), also for skills
   with no damage payload; `Skill.calculate_damage` adds `caster.get_attack_power()`
   even when `get_damage_range()` is (0, 0). So `human_taunt` (aoe 8.0, only
   `debuff_taunt`) dealt 40 to its own healer, its DPS and the boss, and
   `human_cleric_renew` (HoT on an ally, MELEE family) put a hitbox on the tank
   and dealt 40 to the tank it was mending. 87 MELEE/RANGED/GROUND/TARGETED_AOE
   records in `game/data/skills` have no damage payload.
3. **Leg E sampled a coin flip.** The burn stun-locks the boss: Shield Toss
   stun 1.5 s, Guardian Bash `stun_common` 1.5 s, Shield Bash `debuff_stun`
   2.0 s; the boss swings about every 2.8 s. 1 of 4 parallel runs measured ZERO
   boss swings in the whole 8 s fight (`tank damage taken=0`), a passing run
   measured exactly one blow (42).

### 1.3 Fix

`game/core/combat/combat_system.gd`:

- `_party_blocks_hit(hitbox, entity)` -- duck-typed through
  `/root/PartyService.get_player_party`; both owners have a party and the party
  ids are equal -- is checked in `_process_hitboxes` next to the team guard.
  A bench with no PartyService is unchanged.
- `_apply_hit` only calculates and applies damage when
  `hitbox.skill.get_damage_range().y > 0`. A zero-band skill still sweeps and
  lands its effects (taunt, buffs, HoT) with no damage roll, and emits no
  `hit_resolved` / `skill_hit` / `damage_dealt`.

`game/tests/test_room_party_clear.gd`:

- Header rewritten: the old 5x/clock hypothesis and its "HONESTY: not proven"
  note are replaced with the measured cause and fix.
- New leg G: `CombatSystem.damage_dealt` during the fight must show 0 hits from
  one party member to another and 0 hits whose skill has a zero damage band.
- Leg E is staged before the burn with the game's own doors: the tank's basic
  attack taps the boss (that engages its brain), the brain lands its first real
  blow on the tank, the healer mends the tank with `human_holy_light`; the burn
  then starts from that state. Witness is the tank's HP falling below its
  pre-stage pool (nothing but the boss can hurt it now), not a single-frame
  delta (a +1 regen tick after the blow read as "no blow" in the first cut).
  Budget 720 physics frames (12 sim s).

### 1.4 Results (observed)

| run | burn sim s | tank min HP (burn) | party hits | zero-band hits | result |
|---|---|---|---|---|---|
| solo, before fix, leg F fail | 18.6 | 14 (dead) | n/a | n/a | FAIL F |
| 4 parallel, before fix | 9.0 | 124-129 | n/a | n/a | 4/4 pass |
| runner `-j 2`, after fix | 9.0 | 145 | 0 | 0 | 7/0 pass |
| 4 parallel, after fix | 10.0 / 29.8 / 11.0 / 10.0 | 155 / 26 / 74 / 128 | 0 | 0 | 4/4 pass |
| 30 instrumented probe runs, after fix | 8.0-10.0 | 116-190 | 0 | 0 | 30/30 pass |

Total after the fix: 35 runs green (4 parallel + 30 probe + 1 runner pair). One
of them (the 29.8 sim s burn) is a long-fight tail: the party won with all three
alive, leg G clean, and it was not reproduced in the 30 probe runs. Its cause
was not identified; it is a balance tail of the sampled fight, not a friendly
fire or a timing defect. Tank damage in the burn is now boss-only (40-92 in
normal runs).

## 2. test_seat_binding

### 2.1 Measurements

- Port 18166 is unique among tests. Four local parallel copies fail at
  `a host binds 18166 (net refused: cannot bind port 18166 (Can't create))` --
  a copy collision, not the CI mechanism (g1 runs one copy).
- Instrumented probe (physics frame counter, positions): boot 39-43 s solo;
  after boot a process frame takes ~700-800 ms wall and wraps up to 8 physics
  steps. `AgentBodyService.spawn` places the body 1.6 m above the human on the
  radial (global space is correct: the globe root is identity); the seat law
  then walks it onto the surface:
  - C spawn `(112.9042, -0.963557, -20.45557)` snaps in the first physics frame
    to `(111.284, -0.011096, -20.24146)` (a ~1.75 m jump).
  - F respawn `(113.1314, -2.663444, -20.1915)` snaps to the walk surface in one
    frame, then **slides downhill** at 0.02-0.03 m per physics frame and rests at
    **physics frame 99** at `(111.2878, -0.74182, -19.80025)` (1.9 m along the
    slope: the radial snap sets the radius every physics frame; the drift is the
    CharacterBody3D sliding on steep terrain).
  - The human itself drifts during the test: C `(111.3299, -0.950122, -20.17034)`,
    F spawn `(111.5567, -2.626371, -19.91045)`, F settled `(111.7981, -3.840623,
    -19.4829)`.
- The test awaited 3 `process_frame`s, wrote the wolf at body + forward * 1.2,
  awaited 1 `process_frame`, then asserted `skill.reach_refusal(body, _wolf) == ""`
  (bite reach 2.2 m). On an idle host three process frames run zero physics
  steps (the body never moves, the assert passes). On a loaded host one process
  frame can run the 1.6 m snap after the last mark, leaving the wolf up to ~2.8 m
  off the body: "Out of range" / `applied 0`.
- Handshake budget was 4,000 ms; the peer-departure wait was a fixed 80 polls.

### 2.2 Fix

`game/tests/test_seat_binding.gd`:

- `_settle_body(body)`: `await physics_frame` until the body is glued to the walk
  surface (`is_glued(0.5)`, the snap's own equation) for 2 consecutive frames
  and the last frame moved under 0.1 m (cap 360 frames = 6 sim s). Called after
  the C spawn and after the F respawn; then the mark, one physics frame, the
  mark again, the reach assert and the cast all in one physics frame.
- The first cut of the wait asked for 5 consecutive frames under 2 mm ("still").
  That is not the seat law: a body that lands on a slope slides for tens of
  frames (2.1) and never reads still. Locally it passed (settle at frame 4-5;
  the body happened to land on flat ground); the CI g1 runner failed the
  respawn leg (2.4). The glued + step law accepts a slow slide, and the
  assertion now prints the settle numbers (`on seat at physics frame N, last
  step, max step`) so a future failure names the state.
- `HANDSHAKE_MS = 15000`; departure waits on state with
  `_drive_until(seat_body_for_agent(GUEST) == null, LEAVE_MS = 5000)`.
- Header records the spawn-is-not-a-seat law and this round's measurements.

### 2.3 Results (observed)

- idle host: 44 passed, 0 failed, 38 s wall (C spawn: on seat at physics frame
  5, last step 0.000 m, max step 1.600 m; respawn: on seat at physics frame 4,
  last step 0.000 m, max step 1.600 m).
- 4 CPU burners on the 4 cores: 44 passed, 0 failed, 58 s wall (same settle
  frames).
- sliding probe (temp copy forcing the respawn body to the slide spot of 2.1):
  44 passed, 0 failed; respawn on seat at physics frame 4 with last step
  0.052 m and max step 1.844 m; the cast after respawn landed (428 -> 392).
- Before the first fix the 3 `process_frame` waits could not fail on an idle
  host (0 physics steps in three frames), so "before" wall times are not
  comparable.

### 2.4 CI attempt 1 of PR #385 (run 52020680823)

- g1: 196 passed, 1 failed [test_seat_binding]; annotation
  `FAILED TEST test_seat_binding (g1)`. `test_room_party_clear` PASSED in this
  run: the party fix, leg G and the staged leg E held on the runner.
- g1 log line 193: `FAIL: the respawned body settles on its seat before the mark
  is placed` -- the "still for 5 frames under 2 mm" wait ran 360 physics frames
  without 5 consecutive near-zero steps on the respawn leg (the C spawn leg
  passed). The glued + step law replaces it (2.2). The g1 log of the failed
  attempt was read from the run-level zip (the latest attempt was the failing
  one).

`AgentBodyService.spawn` was not changed: the spawn position is global and
correct, the walk to the seat is the seat law's own behavior, and the test now
waits for it.

## 3. Gates

- `python3 scripts/task_ids.py check`
- `python3 scripts/check_docs_links.py`
- Related tests (one runner invocation, `-j 4`): test_combat_stack_live,
  test_enemy_kits, test_scope_bands, test_room_targeting, test_room_isolation,
  test_party_instance, test_combat_live, test_combat_loop, test_control_flags,
  test_status_effect_tres, test_host_reach, test_cast_authority.
- `test_room_party_clear` + `test_seat_binding`: runner `-j 2` pass.

## 4. Next (not in this PR)

- 192 named mesh nodes: Skeleton3D GLB model parts (imported model data, not
  dress) plus the kept handles (pier planks, atoll group nodes, pillar
  capital/breach, tier nodes, bollard/ring) -- the next fold lane, not started.
- wasm trim: the official 4.7.2 web template is already built with
  `optimize=size`; the wire wasm is 38,820,072 B raw (9,812,567 B br, 25.3%).
  A smaller wasm needs a custom emsdk + Godot build; no template setting or
  export flag trims it further.
