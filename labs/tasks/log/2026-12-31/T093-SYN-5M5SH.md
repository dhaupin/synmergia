# RESOLVED (T093-SYN-5M5SH) -- test_room_party_clear: the party killed its own tank

Task key: see the 2026-12-26 T093 session section below (was unallocated).

**Root cause (measured 2026-12-26; not RNG and not the clock).** Party members hurt
each other. Every hero body carries `team_id = 0` (no arena side), so the hitbox
team guard (`entity.team_id == hitbox.team_id and hitbox.team_id != 0`) never
protected a dungeon party: the DPS's Whirlwind ring (4.5 m around the boss) hit
the tank for 100-135 and killed it ("You have been slain by party_dps", "Karma -5
(Killed by party_dps)"). Every zero-damage skill's hitbox also dealt its caster's
attack power to every body in reach, because `Skill.calculate_damage` adds attack
power even when the damage band is (0, 0): the tank's 8 m Taunt hit its healer,
its DPS and the boss for 40, and the healer's Renew cast on the tank hit the tank
for 40. Probes: a solo run failed leg F (boss 450 -> 106 HP in 18.6 sim s, tank
dead at 14 HP, alive=[healer, dps]); one instrumented probe failed the same way
(whirlwind 135 killed the tank at t=10.02); a 4-way parallel batch passed 4/4
with tank min HP 124-129. The test runs at 1x; the clock hypothesis below was
wrong.

**Fix.** `CombatSystem._party_blocks_hit` (a hitbox sweep skips entities in the
same PartyService party as the owner) and `CombatSystem._apply_hit` (a skill with
a zero damage band sweeps for its effects but rolls and deals no damage). Test:
new leg G pins both in the live fight (party hits=0, zero-band-skill hits=0 from
`CombatSystem.damage_dealt`); leg E is staged before the burn (the burn stun-locks
the boss -- Shield Toss 1.5 s, Guardian Bash 1.5 s, Shield Bash 2.0 s -- so
whether the boss got one swing was a roll: 1 of 4 parallel runs measured zero boss
swings in 8 s; the tank's basic tap now engages the brain, the brain lands a real
blow, the healer mends with its own heal). After the fix: 35 runs green (runner, 4
parallel, 30 probes); burn 8-10 sim s with tank min HP 116-190 in 34 of them, one
parallel run at 29.8 sim s with tank min HP 26 (all alive, leg G clean, not
reproduced).

Old hypothesis (2026-12-24, superseded): "load-sensitive through `time_scale`" --
CI failed on legs E and F, six local RNG seeds passed at 5x, and frame-clock drift
under `max_physics_steps_per_frame` was suspected. The failure reproduces solo at
1x and the probe shows friendly fire; the 1x clock stays.

Report: [`labs/reports/T093-SYN-5M5SH_LOAD_SENSITIVE_TEST_FLAKES.md`](../../../reports/T093-SYN-5M5SH_LOAD_SENSITIVE_TEST_FLAKES.md).
