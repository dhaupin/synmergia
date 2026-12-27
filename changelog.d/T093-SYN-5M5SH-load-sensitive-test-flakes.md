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
  body to be ON its seat in PHYSICS frames (`_settle_body`: glued to the walk
  surface for 2 consecutive frames, last step under 0.1 m, cap 360 frames)
  before marking the wolf; the mark, reach assert and cast share one physics
  frame. Three process frames are not a settle (an idle host runs 0 physics
  steps; a loaded host can run the spawn's 1.6 m snap after the mark), and
  "still for 5 frames" is not the seat law either (a body that lands on a slope
  slides for tens of frames; CI g1 run 52020680823 failed the respawn leg on
  exactly that). Handshake budget 15 s; peer departure waits on state
  (`_drive_until`, 5 s) instead of 80 fixed polls. The settle assertion prints
  its numbers.

### Receipts

- `test_room_party_clear` + `test_seat_binding` (`-j 2`): pass, 7/0 and 44/0.
- After the fix: 35 `test_room_party_clear` runs green (runner 1, 4 parallel,
  30 instrumented probes). Burn 8-10 sim s and tank min HP 116-190 in 34 of
  them; one parallel run took 29.8 sim s with tank min HP 26 (all alive, leg G
  clean) and was not reproduced.
- `test_seat_binding`: 44/0 idle 38 s and 44/0 under 4 CPU burners 58 s with the
  glued + step settle (frames 4-5, max step 1.600 m); 44/0 in a temp probe that
  forces the respawned body onto the slide spot (last step 0.052 m, cast lands).
- CI g1 of PR #385 attempt 1: `test_room_party_clear` passed; `test_seat_binding`
  failed on the old "still" settle ("the respawned body settles on its seat
  before the mark is placed"), fixed in the follow-up commit.
- Tests are not load-sensitive through the clock any more: the clock stays at
  1x and the fix is in the game law.
