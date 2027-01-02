# T0G392-SYN-PCQPF -- the leader's invite book, and a leave that cannot strand a run

T187-SYN-NCKZQ gave the INVITEE a door: the pane lists the invites addressed to
you and Accept/Decline answer them. The leader's half was still one word, `Sent
to X`, and it was written on top of a ledger that ERASED: `accept_invite`,
`decline_invite` and the timeout each deleted the record, so the inviter could
not tell "still waiting" from "said no", and a settled invite left no trace at
all. Two smaller holes sat in the same pane. `_invite_named` called
`PartyService.invite_player` with no party of your own and the door answered
`false` with a log line, so the Invite button did nothing for the one player who
would use it; and inviting a body already in your party was pressed into the
same void. `leave_party` had no refusal at all, so a member standing inside a
live dungeon could leave the party and leave the rest of the run holding a
roster the room was opened for.

## The invite book is an outcome, not a deletion

`PartyService` now keeps every invite it has sent as a small record with a
STATE: `open`, `accepted`, `declined`, `expired`, `closed`. An answer or a
timeout SETTLES the record instead of erasing it (`_settle_invite`), and a
settled record stays readable for `GameConfig.Party.INVITE_SETTLED_KEEP_SECONDS`
(120 s, `INVITE_SETTLED_KEEP_SECONDS` in the service) before it is pruned -- a
book that never forgets is a leak, and one that forgets at once is the defect
this row exists for. The pruning happens in `_process`, so nothing has to call a
sweep.

Two readers, one per side of the loop:

- `party_invites(party_id)` -- the LEADER's book: every row the party sent,
  open and settled, newest first, each carrying `state`, its label and the note
  that explains a closure ("joined another party", "the party disbanded").
- `invites_for(player_id)` -- the invitee's incoming list, OPEN rows only (an
  answered invite is not a question).

Both sort on the record's own float stamp. They used to sort on a whole-second
`age_s`, so two invites sent in the same second ordered arbitrarily and the pane
could answer a different row than the one the player picked.

An invite is closed by the party when its target joins ANOTHER party
(`_settle_player_invites`), and every open invite a party sent is settled when
the party DISBANDS -- before this, a disband left invites pointing at a party
that no longer existed.

## One refusal ladder, asked by the service AND the pane

`invite_refusal(from_id, to_id)` is the single list of reasons an invite cannot
be sent, in the order that answers the question honestly: no name, yourself,
restricted, not in a party, that party is gone, full, already in your party,
already in a party, already invited, not accepting invites -- and the TIMING
token (`Too soon after your last invite.`) LAST. The cooldown asked first hid
"Already in your party" behind "Too soon", which is a true refusal for the wrong
reason; the gate `test_party_invite_book` caught it as a red leg (B4/B5), and the
ladder was reordered rather than the leg loosened. `invite_player` asks the same
ladder before it writes anything, and the pane's Invite dialog asks it before it
presses, so the sentence on screen and the state of the world cannot disagree.

`leave_refusal(player_id)` is the same shape for leaving: `in_room` when the body
stands in a live room (`ZoneManager.is_body_in_room`), and the pane states it
before the press instead of pressing into nothing. `agent_driver`'s
`_verb_party_invite` / `_verb_party_leave` answer from the same two tables, so a
rig and a player are told the same thing.

## The pane

- A sent row reads its outcome: `Sent to <name>` while open, then `Sent to
  <name> - Accepted` / `- Declined` / `- Expired`, and `- joined another party`
  / `- the party disbanded` for the closures that have no word of their own.
- `_invite_named` opens a party for a leader who has none (the door said no
  otherwise) and auto-creates the invite book with it.
- `_on_leave` states `leave_refusal` before pressing; the service refuses the
  same way, so the sentence is never a guess.

## The gates

`test_party_invite_book` (new, 8 legs / 64 assertions) builds the real pane over
the real service: accepted, declined and expired rows read their outcome; a
target already in the party is not offered and the reason is named on the pane;
a second invite is refused by name with one open row, not two; a join closes
every other party's invite to that body; a disband closes the ones it sent; and
the new sentences FIT -- every row and every refusal is measured against the
1280x720 board and the body against the 800x450 floor (414 px), because a
clipped `CaptionLabel` states nothing.

`test_party_leave_law` (new, 6 legs / 29 assertions) builds real bodies and a
real room: a member leaves and the party lives, the leader leaving hands
leadership on, the last member leaving disbands, a body in a live room is
REFUSED with `in_room` and keeps its membership (the pane states the same
sentence), the door opens once the body leaves the room, and the agent verb
answers the same reason.

Both are filed in `[ui]` beside `test_party_panel` / `test_party_invite_door`;
`--lint-sets` is green and the fleet packs are regenerated.

## What the change moved in the existing gates, and why that is right

| gate | old assertion | new assertion |
|---|---|---|
| `test_party_invite_door` D3 | "the answered invite is gone from the list" | the leader's row reads `- Accepted`; the INVITEE's list is still empty (nothing left to answer) |
| `test_party_panel` (two members) | "the accepted invite leaves the pending list for the caption" | the row STAYS as `Sent to <mate> - Accepted`; the caption's wording is still asserted |
| `probe_social_presence` F | a second petition to the SAME fighter fires | a dungeon post petitions its own body, because one target is one open invite |

Those three were written against the erase-on-answer law this row replaces; the
guards keep their teeth (each still asserts the state it was built for), they
just assert the new law.

`probe_playtest_r12` A11 ("canvas is north-up") fails on this branch AND on the
base commit `52806514` in a clean worktree -- pre-existing, a minimap canvas
law, untouched by this row.

## The autoload closure

`PartyService` is an autoload, so the book is boot code: the closure measured
**131,806** against cairn's budget of 131,545 (+261, the same delta measured on both heads). `AUTOLOAD_CLOSURE_LINE_CEILING`
moved with its own receipt line; no new file and no UI screen entered the
closure (`party_ui.gd`, which draws all of it, is outside it).
