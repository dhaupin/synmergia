### Fixed

- **Party friendly fire in hitbox sweeps (T093-SYN-5M5SH).** Hero bodies carry
  `team_id = 0`, so the sweep team guard never protected a dungeon party:
  the DPS's Whirlwind ring hit the tank for 100-135 and killed it
  (`test_room_party_clear` leg F flake, "slain by party_dps").
  `CombatSystem._party_blocks_hit` now skips entities in the same
  `PartyService` party as the hitbox owner (duck-typed `/root/PartyService`;
  a bench without the service is unchanged).
- **Zero-damage hitboxes dealt attack-power damage (T093-SYN-5M5SH).**
  `CombatSystem._apply_hit` now rolls and applies damage only when the skill
  has a damage payload (`get_damage_range().y > 0`); a zero-band skill (Taunt,
  Shield Wall, Battle Cry, Renew cast on an ally) still sweeps for its effects
  but deals no damage and emits no damage events. Before: Taunt 40 to its own
  healer, DPS and the boss; Renew 40 to the tank it was mending.

### Changed

- **`test_room_party_clear` (T093-SYN-5M5SH).** Header replaced (the 5x/clock
  hypothesis was wrong) with the measured cause. New leg G counts party-on-party
  hits and zero-band-skill hits from `CombatSystem.damage_dealt` (both must be
  0). Leg E is staged before the burn (tank basic tap engages the boss, the boss
  lands a real blow, the healer mends with its own heal): the burn stun-locks
  the boss, so 1 of 4 parallel runs measured zero boss swings in 8 s.
- **`test_seat_binding` (T093-SYN-5M5SH).** Waits for the spawned / respawned
  body to settle on its seat in PHYSICS frames (`_settle_body`, 5 frames under
  2 mm, cap 360 frames) before marking the wolf; measured: the body rest at
  physics frame 99 after a 1.6 m snap that three process frames can skip (idle
  host) or run after the mark (loaded host). Handshake budget 15 s; peer
  departure waits on state (`_drive_until`, 5 s) instead of 80 fixed polls.

### Receipts

- `test_room_party_clear` + `test_seat_binding` (`-j 2`): pass, 7/0 and 44/0.
- After the fix: 35 `test_room_party_clear` runs green (runner 1, 4 parallel,
  30 instrumented probes). Burn 8-10 sim s and tank min HP 116-190 in 34 of
  them; one parallel run took 29.8 sim s with tank min HP 26 (all alive, leg G
  clean) and was not reproduced.
- `test_seat_binding`: 44/0 solo 27 s, 44/0 under 4 CPU burners 61 s, 44/0 in
  the runner.
- Tests are not load-sensitive through the clock any more: the clock stays at
  1x and the fix is in the game law.
