# T184-SYN-E43R5 -- an incoming parcel trade reaches the other side

## The gap the panel left open

`ParcelTradeService` announced every step through `_notify`, and `_notify` was a toast. A toast needs a live body: a player who was away when a deposit landed learned nothing at all, so a trade could sit in escrow waiting on someone who never knew it existed. The panel (#586) gave the trade a face, but only to a player who already thought to open it.

## What changed

| file | change |
|---|---|
| `game/core/services/parcel_trade_service.gd` | `_notify` -- the ONE helper every step already calls -- answers a LIVE body with the toast and an ABSENT player with a letter. Every step it already announced (open, deposit, confirm, complete, cancel, expire) becomes durable for an absent player by construction. |
| `game/core/services/mail_service.gd` | `system_note(recipient_id, subject, letter, sender_name)` -- the door a SERVICE writes a mailbox note through: no parcel, no cash, no sender bag, no `_recipient_known` (the escrow row already named and validated the recipient). Commits with the row set via the named `"mail"` store and writes a `system_note` receipt. |
| `game/tests/test_parcel_trade_notice.gd` | new, 5 legs, filed in `[economy]` |
| `game/tests/test_autoload_audit.gd` | ceiling 131,100 -> **131,159** (measured 131,159; +62 over cairn's 131,097) with the receipt in the comment |

## The laws this pins

1. **One helper, both channels.** The recipient's body decides the channel, and the channels never double up: a live body is toasted and NOT lettered; an absent player is lettered and NOT toasted.
2. **A full mailbox never fails a step that already happened.** The note is refused, logged, and the deposit still lands in escrow.
3. **The actor is never noted.** Your own press is answered on your own sheet.
4. **The note is durable because it is committed.** `system_note` goes through `_commit()` with the mailbox book, so it is in the named store the moment it is written (`N3`). The process-level restart receipt for that store is `game/tests/durable_restart.gd`; this round pins the write door.

## Receipts

| leg | assertion |
|---|---|
| N1 | a live counterparty gets the toast and no letter |
| N2 | an away player gets a letter per step, naming the trade and the deposit (gold included) |
| N3 | the letters are in the named `"mail"` store's mailbox book (`mail:mailboxes`) |
| N4 | a full mailbox loses the note and never the deposit; the escrow still holds the gold |
| N5 | the actor is never lettered or toasted about their own press |

**Fails-first:** restoring the toast-only `_notify` turns N2 red ("got 0" letters) and N3 red (nothing in the store).

Run: `test_parcel_trade_notice` 5/5, `test_autoload_audit` (131,159 <= 131,159), `test_parcel_trade_panel`, `test_parcel_trade`, `test_mail_service`, `--set economy --set smoke` (85 passed, 0 failed), `--lint-sets` (884 names, 934 runnable, 50 pinned), fleet packs regenerated.

## Deliberately not in this round

- **No notification for a live player's own action** -- the actor's own sheet is the answer.
- **No digest**: one letter per step is the granularity the escrow already has; a per-trade digest would need a delivery/read state this service does not own.
- **No claim-on-login**: the letter sits in the mailbox the player already reads, and `MailService` owns claim/expiry. A trade note with nothing attached has nothing to claim.
