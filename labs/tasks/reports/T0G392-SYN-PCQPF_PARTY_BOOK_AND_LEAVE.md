# T0G392-SYN-PCQPF -- the leader's invite book, and a leave that cannot strand a run

Receipt for the row. Everything below was measured on this branch.

## The defect

| what | where | state before |
|---|---|---|
| a sent invite's outcome | `PartyService.accept_invite` / `decline_invite` / the timeout | the record was ERASED, so the leader could not tell waiting from declined |
| the leader's book | `get_pending_invites(party_id)` | open rows only; a settled invite left no trace |
| Invite with no party | `party_ui._invite_named` -> `invite_player` | `false` plus a log line; the button did nothing for a solo player |
| inviting a member | `invite_player` | `false` plus a log line; the pane said "Could not invite" |
| leaving a live room | `leave_party` | no refusal: the leaver left the run's party, the rest kept a roster the room was opened for |
| the party's invites on disband | `disband_party` | left pointing at a party that no longer existed |
| a rig's party verbs | `agent_driver._verb_party_invite/_verb_party_leave` | second copies of the refusal sentences |

## The change

| file | change |
|---|---|
| `game/core/autoload/game_config.gd` | `Party.INVITE_SETTLED_KEEP_SECONDS` (120.0) -- how long a settled row stays readable |
| `game/core/services/party_service.gd` | invite records carry `state` + `note`; `_settle_invite` / `_settle_player_invites`; `party_invites(party_id)` (leader: open AND settled, newest first) and `invites_for(player_id)` (invitee: open only); `invite_state_label`; `REFUSAL` + `invite_refusal()` + `leave_refusal()` (one ladder each); `_process` prunes settled rows past the window; disband settles what it sent; `agent_driver` reads the same tables |
| `game/ui/social/party_ui.gd` | `_sent_row_text` (outcome words, note only for closures without a word); `_invite_named` auto-creates a party and states the refusal; `_on_leave` states `leave_refusal` before the press |
| `game/tests/test_party_invite_book.gd` | new, 8 legs / 64 assertions, filed in `[ui]` |
| `game/tests/test_party_leave_law.gd` | new, 6 legs / 29 assertions, filed in `[ui]` |
| `game/tests/test_party_invite_door.gd` | D3 asserts the new law (the leader's row reads its outcome; the invitee's list is still empty) |
| `game/tests/test_party_panel.gd` | the two-member leg asserts the settled row instead of the vanished one |
| `game/tests/probe_social_presence.gd` | the dungeon post petitions its own body (one target is one open invite) |
| `game/tests/test_autoload_audit.gd` | ceiling re-cut 131545 -> 131806 (+261), with its receipt line |
| `scripts/testsets.conf` | both gates filed in `[ui]`; fleet packs regenerated |

## Legs

`test_party_invite_book` -- 64 assertions, 0 failed:

| leg | assertion |
|---|---|
| B1 | the leader's open row reads `Sent to <mate>`; the invitee accepts; the row reads `- Accepted`; the invitee's incoming list is empty |
| B2 | a declined invite reads `- Declined`, joins nothing and cannot be accepted |
| B3 | an aged invite settles to `- Expired` (not erased), cannot be accepted, is not offered to the invitee |
| B4 | a target added as a member is refused BY NAME (`Already in your party.`), the pane states it, no open row is drawn |
| B5 | a second invite is refused by name (`Already invited.`), the pane states it, ONE open row |
| B6 | a join closes every other party's open invite to that body (`- joined another party`); the accepting party reads accepted |
| B7 | a disband closes the invites it sent; the invitee holds nothing and cannot answer |
| B8 | every row and every refusal FITS the 1280x720 board; the body fits the 800x450 floor (414 px); the board sits inside the canvas |

`test_party_leave_law` -- 29 assertions, 0 failed:

| leg | assertion |
|---|---|
| L1 | a member who is not the leader leaves; the party lives on |
| L2 | the leader leaving hands leadership to the member who stayed |
| L3 | the last member leaving DISBANDS the party and leaves nobody tracked |
| L4 | a body in a live room is refused with `in_room`, keeps its membership, and the pane states the same sentence |
| L5 | the refusal is gone once the body leaves the room, and the party door opens |
| L6 | the agent verb answers the same reason, and opens after the room exit |

## Runs

| run | result |
|---|---|
| `test_party_invite_book` | PASS (64 assertions) |
| `test_party_leave_law` | PASS (29 assertions) |
| `test_party_invite_door`, `test_party_panel` | PASS (updated to the new law) |
| `test_party_bars_panel`, `test_party_hud_live`, `test_party_instance`, `test_party_loot`, `test_party_death_notify`, `test_room_party_clear`, `test_party_roster`, `test_agent_party_bridge` | PASS (8/8) |
| `--set smoke` | PASS (28/28) |
| `--set ui` | PASS except `probe_playtest_r12` (A11, fails identically on base `52806514` in a clean worktree -- pre-existing) |
| `probe_social_presence` | PASS after the F leg's body was split |
| `--lint-sets` | PASS (890 names, 940 runnable, 50 pinned) |
| `scripts/tasks_gate.sh` | PASS (98 tasks, 7 open, 0 errors) |

## Fails-first

Reordering `invite_refusal` to ask the cooldown first turned B4 and B5 red
(`Too soon after your last invite.` where the law is `Already in your party.` /
`Already invited.`), which is how the ordering defect was found. Restoring the
erase-on-answer behaviour (deleting the record in `accept_invite`) turns B1's
`- Accepted` leg red.
