# T005-SYN-JBNXV -- the AFK backstop reaches a bout, and the board follows

Task key: T005-SYN-JBNXV

The round-139 AFK backstop read only the dungeon session book. A bout is a
scene, not a dungeon room, so the Haven Coliseum kept an idle body forever:
measured live, 100 s idle left the Rooms board reading
"In this room: Haven Coliseum -- 1/12 here". This round gives the bout the same
book and makes the open board follow the return.

## The code

- `InstanceService._bout_sessions` sits beside `_dungeon_sessions`.
- `join_bout` calls `_open_bout_session` after `_seat_bout_party`, so the
  session opens only on an admitted join.
- `_sweep_dungeon_sessions` sweeps both books with the same
  `InstanceContract.afk_kick_seconds(zone)` window (and the authored
  `instance_time_limit` when set).
- `note_instance_activity` pokes both books, so the movement and landed-blow
  doors reset a bout's clock the same way they reset a dungeon's.
- `_forget_session_member` drops from both books; a voluntary exit cannot
  leave a stale bout member for the sweep.
- `_return_members` takes the book. When the last member leaves it chooses
  `_close_empty_bout` (`BoutHostService.close_room` + `ZoneManager.destroy_instance`)
  for a bout and `_close_room_instance` (horde stop + destroy) for a dungeon;
  `_is_bout` is the one discriminator. A return now also leaves the room's
  render scope (`_exit_room_scope`), which the voluntary exit already did.
- `_close_empty_bout` answers whether it closed (the return path asks), and
  the `_age_bout_session` seam mirrors `_age_dungeon_session`.

## The gate

`test_arena_afk_kick` (registered in the world set) runs on the real globe boot
and the real bout front door:

- A the services load;
- B the coliseum is a bout and the globe boots with its player;
- C `join_bout` books the session and seats the body in the room;
- D a note of activity after a 200 s age keeps the body;
- E 90.5 s idle returns the body home, closes the bout and destroys the room.

Touched suites re-run green: `test_room_afk_damage`, `test_room_render_scope`,
`test_instance_join`, `test_peer_instance_view`, `test_room_hud_state`,
`test_housing_mount_pass12`, `test_parse_check`. `test_dungeon_seat` showed one
transient P8b `is_on_floor` flag on the hero while the party and boss were on
the same floor; it passed on re-run.

## The live proof

The native rig (Godot 4.7.2 on the rootless Xvfb + lavapipe, 1280x720) drove
Hero 2 into the Haven Coliseum. The board read
"In this room: Haven Coliseum -- 1/12 here" at 04:50:20; at 04:51:52 the hero
was home at the Haven spawn and the board read `CLOSED -- 0/12 here`, with no
press: the return refreshed the open board. Receipt:
`artifacts/look/T005_SYN_JBNXV_arena_afk_return_live_1280x720.png`.

The first live run (before the board fix) returned the hero home but left the
board stale until a "Leave room" press. `RoomBoardUI._connect_room_signals`
now listens to `InstanceService.dungeon_return_requested` and
`ArenaRoomService.room_closed`; an open board re-reads and resets its status to
"Choose a room." The receipt above is the fixed behaviour.

## The open limitation: the Gloamwood live clear

The requested live Gloamwood clear (level 10, then idle 90 s for the dungeon
AFK return) is NOT viable on this host. At 1280x720 and at 800x450 the room's
horde and boss saturate the software renderer: after the join the process sits
at 7+ GB and `observe` times out, so the solo fight cannot be driven through
the door. This is a host limit, not a code failure. The headless gates remain:

- `test_room_afk_damage` F -- the real boss blow resets the clock, then 90.5 s
  idle returns the hero and closes the room;
- `test_room_party_clear` -- a level-10 party clears the room's Clockwork
  Saint through the real room fight.

The T004 1280x720 stills (`T004_SYN_QJETJ_gloamwood_room_l10_*.png`) cover the
room's look. A host GPU or a test-room harness (no horde, short window) is the
next step for a live dungeon clear/idle.

## The name law

The lobby listed `Hero` and `Hero 2` on real saves, and the live arena body was
`Hero 2`: T002's `unique_display_name` works outside the test.
