# T177-SYN-F7N1Y -- parcel trading with escrow -- both sides deposit, both confirm, one step, a receipt each

The gap was one sentence long: mail is one-directional (send, then the other side claims, nothing comes back in the same transaction) and an in-person trade needs both players online within 15 m. Between them sat nothing.

The law: a parcel trade is the two-way version of a mail parcel, and it is ESCROW. A deposit leaves the depositor's bag and purse at once and is held in the trade row, so it cannot be spent twice and nothing reaches the counterparty until BOTH sides confirm; the second confirmation settles BOTH parcels in one call (`MailService.settle_exchange`) with one receipt per party and one commit, and a side that cannot receive refuses the WHOLE settle. Cancel (either party) and expiry (3 days) send every deposit home with a receipt.

One owner: the bag, purse and receipt laws stay in MailService, which grew four thin escrow doors (`take_goods`, `can_receive`, `give_goods`, `settle_exchange`) plus a public `escrow_receipt`; `ParcelTradeService` composes them, and trade receipts land in the SAME book players read with `/mailreceipt`. Rows ride the named, durable `parcel_trades` store (manifest + `DURABLE_STORES` + the gate's maps), so a held trade survives a restart.

Live door: `/ptrade [list | open <player> | <id> add <item> [n] | <id> gold <n> | <id> confirm | <id> cancel]`.

Receipts: `test_parcel_trade` (7 legs, `[economy]`) -- escrow out of the bag, one-step settle with two receipts, refusals by name, a settle into a side that cannot receive refused whole, cancel and expiry returning both deposits, and the named-store read-back. Fails-first measured: a deposit that skips `take_goods` turns 6 legs red. `test_mail_service`, `test_durable_stores`, `test_autoload_audit` (ceiling 130,638 with its receipt) and `test_parse_check` green. Report: `labs/tasks/reports/T177-SYN-F7N1Y_PARCEL_TRADE_ESCROW.md`.
