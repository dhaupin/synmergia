# PRD - Player Mail, Parcels, Cash on Delivery and Expiry

> **Status:** ACTIVE (2026-12-29, T130-SYN-FTCCZ). Canonical for
> `MailService`, player mailboxes, attached item parcels, cash on delivery and
> expiry returns. Housing deeds are a different layer:
> [`prd-housing.md`](./prd-housing.md).

A mailbox is named by the player id and survives a restart. A mail holds a
letter, an attached item parcel, an optional cash amount and an optional cash
on delivery (COD) price. `game/core/services/mail_service.gd` is the authority.
Autoload name is `MailService`; it has no `class_name`.

## As-built surface

| Capability | Entry point | Notes |
|---|---|---|
| Mailbox read | `list_mailbox(player_id)`, `mailbox_count(player_id)`, `format_mailbox(player_id)` | One list with sender, subject, whether anything is attached, parcel count, cash, COD, state (unclaimed / claimed / returned) and days left |
| Send (one door) | `send_mail(player, recipient_id, subject, letter, parcel, cash, cod_price)` | Validates first; parcel is an array of `{item_id, quantity}`; takes gold and parcel items from the sender only after every check passes |
| Claim (one door) | `claim_mail(player, mail_id)` | Delivers letter, parcel and cash; a COD mail debits the claimer and credits the sender in one step |
| Expiry | `process_expiry()`, `set_test_now(unix)`, `advance_test_clock(seconds)` | Unclaimed mail older than `EXPIRY_DAYS` (7) returns to the sender with parcel and cash intact |
| Receipts | `receipts_for(player_id)`, `latest_receipt_for(player_id)`, `get_receipt(id)`, `format_receipt(receipt)` | Every send, claim, expiry and refusal writes one durable record both parties can read |
| Panel | `game/ui/components/mail_ui.gd` (`MailUI`, panel id `mail`) | Mailbox list with Claim, Send letter modal, Last receipt and Claim receipt modal; menu bar row "Mail" |
| World post | `game/data/mail_posts/mail_post_*.tres` (`MailPostData`), `DataService.get_all_mail_posts()`, `GlobeWorld._build_hub_readables()`, `ReadableProp` | One authored postbox per hub zone (11 records); pressing E on it calls `MenuManager.open_mail(player_id)` to open the Mail pane without a send/claim door of its own |

## Storage

One key for the whole mailbox book (`mail:mailboxes`: player_id -> array of
mail records) and one key for the receipt book (`mail:receipts`, cap 200).
Refusals write a receipt and never touch a mailbox, a purse or a bag.

A mail record: `{id, sender_id, sender_name, recipient_id, recipient_name,
holder_id, subject, letter, parcel, cash, cod, cod_price, sent_at, expires_at,
status, returned, returned_at, claimed_at, sent_receipt_id, claim_receipt_id,
expiry_receipt_id}`.

## Limits and refusals

- `MAX_MAILBOX` = 10 unclaimed mails per mailbox. A returned parcel always
  comes back, so a return may stand one over the cap rather than drop a thing.
- `MAX_PARCEL_ITEMS` = 10 items per parcel (sum of quantities).
- `MAX_GOLD_AMOUNT` = 1,000,000 gold for attached cash and a COD price.
- `EXPIRY_DAYS` = 7 days.

| Refusal code | When |
|---|---|
| `unknown_recipient` | Recipient id is blank or matches no live body, mailbox or bag |
| `empty_mail` | Letter is blank and the parcel is empty |
| `parcel_too_large` | Parcel holds more than 10 items |
| `invalid_parcel` | Parcel entry is malformed or names an unknown item |
| `invalid_amount` | Negative cash/COD or over 1,000,000 gold |
| `cod_requires_parcel` | A COD price is set with no parcel |
| `insufficient_gold` | Sender cannot cover the attached cash, or claimer cannot cover the COD price |
| `mailbox_full` | Recipient mailbox already holds 10 mails |
| `parcel_missing` | Sender bag does not hold the parcel items |
| `no_inventory` / `bag_full` | Receiver has no bag or cannot hold the parcel |
| `unknown_mail` / `not_recipient` | Mail id does not exist or sits in someone else's mailbox |
| `already_claimed` | The mail was already claimed |
| `sender_unavailable` / `no_purse` | Sender or receiver has no purse for the gold |
| `transfer_failed` | Gold debit or credit failed; the mail did not move |

Refusal sentences live in `MailService.MAIL_WORDS`; `refusal_words(code)` is
the one reader for a panel or chat line.

## Cash on delivery and expiry

- A sender sets `cod_price > 0` on a mail with a parcel. Sending moves no gold
  for the COD price. `claim_mail` validates the claimer's purse and the
  sender's purse, then debits the claimer and credits the sender in one step
  and hands over the parcel. A short purse is refused `insufficient_gold`; the
  mail stays unclaimed and the parcel stays held. A second claim is refused
  `already_claimed` and moves nothing.
- When `expires_at` passes on an unclaimed, non-returned mail, `process_expiry`
  moves it back to the sender's mailbox with `returned = true`, the parcel and
  cash intact, and writes an `expiry` receipt readable by sender and receiver.
  The sender claims the returned mail like any other (no COD charge).
- Expiry runs on service start and before mailbox reads, sends and claims.

## Commands

| Command | What it does |
|---|---|
| `/mail` | Lists your mailbox (sender, subject, attachment, cash, COD, state, days left) |
| `/sendmail <to> <subject> <letter> [cash=N] [cod=N] [parcel=item_id:qty,...]` | Sends one mail through `send_mail` |
| `/claimmail <mail_id>` | Claims a mail through `claim_mail` |
| `/mailreceipt [n]` | Reads your latest mail receipt, or receipt #n if you are a party to it |

Commands are routed in `ChatService` to `MailService.handle_mail_command`.
