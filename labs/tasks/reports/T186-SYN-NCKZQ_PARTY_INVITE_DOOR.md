# T186-SYN-NCKZQ -- a party invite can be answered

Receipt for the row. Everything below was measured on this branch.

## The defect

| what | where | state before |
|---|---|---|
| the pending section's subject | `party_ui.gd` `_refresh_pending` | `get_pending_invites(party_id)` -- the PARTY's SENT rows, i.e. the leader's view |
| the section's visibility | `party_ui.gd` `_refresh_all` | `_pending_label.visible = in_party`, list hidden without a party -- the invitee's own state |
| the accept door | `PartyService.accept_invite` | 0 live callers; every call site was a test or a probe |
| the decline door | `PartyService.decline_invite` | oldest-invite only; no way to answer a picked row |

## The change

| file | change |
|---|---|
| `game/core/services/party_service.gd` | `invites_for(player_id)` -- the invitee's rows (id, from, from_name, party, age, expired), oldest first; `_name_of` (body display name, id fallback); `decline_invite(to_id, only_invite_id := "")` |
| `game/ui/social/party_ui.gd` | one list, both directions (`From <name>` / `Sent to <name>`); section visible with rows regardless of party; "No party yet" card yields to a waiting invite; the ANSWER row (Accept `PrimaryButton` / Decline `GhostButton`) enabled only for a selected received row; status line answers |
| `game/tests/test_party_invite_door.gd` | new, 5 legs (21 assertions), filed in `[ui]` |
| `game/tests/test_party_panel.gd` | the leader's sent row now reads `Sent to <name>` (the direction-stated row) |

## Legs

| leg | assertion |
|---|---|
| D1 | the invitee's pending list is VISIBLE with no party; the row reads `From <inviter>`; the card yields; the heading shows |
| D2 | the answer row appears; Accept and Decline start DISABLED; picking a received row enables both |
| D3 | Accept puts the invitee in the inviter's party; the row clears; the answer row hides |
| D4 | Decline clears the invite and joins nothing |
| D5 | a SENT row never arms the buttons (the answer row is hidden for a leader) |

**Fails-first:** with the invitee rows disabled (`if false and ps.has_method("invites_for")`) the gate reports 8 FAIL (D1 x5, D2 x3) and 0 passed legs' worth of those checks; restored, 21/21 PASS.

## Runs

- `test_party_invite_door` -- 21/21 PASS (6 s)
- `--set ui --set smoke` + `test_party_death_notify test_social_settings test_notification_frame test_autoload_audit`
- `--lint-sets` -- OK (886 declared, 936 runnable, 50 pinned)
- `node scripts/gen_fleet_packs.mjs` -- 9 packs
- `scripts/tasks_gate.sh` -- PASS

## Autoload closure

**131,170 -> 131,209 (+39)** on the rebased tree, measured at 131,209. `PartyService` is an autoload, so `invites_for` (+24) and `_name_of` (+14) are boot code; the `decline_invite` door adds the rest. `AUTOLOAD_CLOSURE_LINE_CEILING` moved to 131,209 with its receipt comment, and `test_autoload_audit` passes (314 files, 131,209 lines). `party_ui.gd` is outside the closure.
