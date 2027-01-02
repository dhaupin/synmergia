# T177-SYN-F7N1Y -- parcel trading with escrow: both sides deposit, both confirm, the goods move in one step

Task key: `T177-SYN-F7N1Y`. Lane: Experiences. Link: #432 (the mail parcel pattern this rides).

## The gap, in one sentence

Mail is one-directional -- you send, the other side claims, and there is no way
to get something back in the same transaction -- while an in-person trade needs
both players online and within `TradeService.TRADE_RANGE` (15 m). Between them
sat nothing: no way to exchange two parcels with someone who is offline.

## The law this round installs

**A parcel trade is the two-way version of a mail parcel, and it is escrow.**

1. **ESCROW.** A deposit LEAVES the depositor's bag and purse at the moment it
   is made and is held in the trade row. Neither side can spend it again while
   the other side thinks, and nothing reaches the counterparty until BOTH sides
   confirm. This is what separates it from a "trust me" handshake.
2. **ONE STEP.** When the second confirmation lands, BOTH parcels move in one
   call -- `MailService.settle_exchange` -- with one receipt per party and one
   commit. If either side cannot receive, the WHOLE settle refuses and nothing
   moves; a failed second leg undoes the first. A trade cannot half-happen.
3. **A CLOSED TRADE SENDS THE GOODS HOME.** Cancel (either party, before the
   settle) and expiry (3 days, on the service's own clock) both return every
   deposit to its owner with a receipt. A deposit is never stranded.

## One owner for bag, purse and receipts

The bag, purse and receipt laws already had a home: `MailService`. Copying its
`_read_gold` / `_debit_gold` / `_credit_gold` / `_bag_of` / `_write_receipt`
into a trade service would have been the exact "second copy of a law" defect
this repo keeps paying for. So `MailService` grew four thin ESCROW DOORS
(`take_goods`, `can_receive`, `give_goods`, `settle_exchange`) plus a public
`escrow_receipt`, and `ParcelTradeService` composes them. The trade's receipts
land in the SAME receipt book players already read with `/mailreceipt`.

## The rows ride a named, durable store

`parcel_trades` (in `BackendFactory.DURABLE_STORES`, named consumer
`res://core/services/parcel_trade_service.gd`, prefix `parcel_trade:`). An
escrow row is the record of who is owed what, so a trade that died with the
process would strand two deposits. One `save_batch` per event, one `get_many`
per load, and the counter is read back as an int (`get_many` answers null for a
key nobody wrote yet -- `int(null)` is a hard error, not a zero).

## The live door

`/ptrade` (chat), routed through `ChatService` to
`ParcelTradeService.handle_trade_command`:

```
/ptrade                       list your open trades and both sides
/ptrade open <player>         open a trade that names the other player
/ptrade <id> add <item> [n]   deposit an item
/ptrade <id> gold <n>         deposit gold
/ptrade <id> confirm          confirm (the second one settles)
/ptrade <id> cancel           close it; both deposits go home
```

The counterparty does NOT have to be online: the trade waits on the book until
they deposit, confirm, or it expires.

## Receipts

`game/tests/test_parcel_trade.gd`, filed in `[economy]`, **7 legs green**:

| leg | rule |
|---|---|
| 1 | a deposit LEAVES the bag and purse and is HELD in the trade row (escrow) |
| 2 | both confirmations settle in ONE step: both parcels, both gold legs, two `trade` receipts, trade completed |
| 3 | non-party, empty confirm, over-bag deposit, unknown/self counterparty and double confirm are refused by name |
| 4 | a settle into a side that cannot receive is refused WHOLE and moves nothing (cannot half-happen) |
| 5 | cancel returns both deposits with a `trade_return` receipt, and nothing moved between the parties |
| 6 | an expired trade returns both deposits on its own clock |
| 7 | the escrow row rides the NAMED store, is absent from the unnamed one, and reads back in a fresh service |

**Fails-first, measured**: with `deposit` patched to skip `take_goods` (a deposit
that does not escrow), the same suite goes **6 legs red** -- the escrow leg, the
gold legs, the over-bag refusal, the held-on-refusal leg, cancel and expiry --
and the file was restored byte-identical afterwards.

## Known limit, stated rather than hidden

The deposit's window is the same one `send_mail` has: the goods leave the bag
(InventoryService persists that) and the trade row commits immediately after. A
process death inside that window would lose the deposit; closing it needs a
two-phase row (a "pending" deposit reconciled on boot), which is a change to
both services and out of this row's scope. Mail carries the identical window
today, so this is not a regression -- it is the shared shape, named here so the
next round can close both at once.

## Gates run here

- `test_parcel_trade` (new, `[economy]`), `test_mail_service` (unchanged, green).
- `--set economy --set smoke` (JOBS=2): the store gate, the autoload closure and
  the parse gate all green.
- `--lint-sets`: 880 names declared, every runnable test filed or pinned.
- `scripts/tasks_gate.sh`.
