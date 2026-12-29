# T130-SYN-FTCCZ -- experiences lane round 3: durable player mail, parcels, cash on delivery and expiry

Task key: `T130-SYN-FTCCZ`. Branch cut from `cairn` at `3d730fbe` (scale
round 3, PR #431). No `game/data` change; no gameplay numbers, ranks or
permissions changed.

## What was not real before

- There was no mail service, mailbox or parcel anywhere in the tree.
- A player could not send a letter or item to another player.
- There was no cash-on-delivery transfer and no expiry return with a receipt.

## What is real now

- **Mailbox.** New autoload `MailService`
  (`game/core/services/mail_service.gd`, no `class_name`). Each player has a
  mailbox named by player id, stored under one DictStore key
  `mail:mailboxes`. A mail record holds: `id`, `sender_id`, `sender_name`,
  `recipient_id`, `recipient_name`, `holder_id`, `subject`, `letter`,
  `parcel` (`[{item_id, quantity}]`), `cash`, `cod`, `cod_price`, `sent_at`,
  `expires_at`, `status` (`unclaimed` / `claimed`), `returned`, `returned_at`,
  `claimed_at` and the receipt ids. `list_mailbox(player_id)` returns one
  list with sender, subject, whether anything is attached, parcel count,
  cash, COD, state and days left. A restarted service reads the same mailbox
  and contents.
- **Sending (one door).** `send_mail(player, recipient_id, subject, letter,
  parcel, cash, cod_price)` validates everything before touching a purse, a
  bag or a mailbox. Attached cash and parcel items leave the sender only after
  every check passes. Refusal codes: `unknown_recipient`, `empty_mail` (blank
  letter and empty parcel), `insufficient_gold` (cash above the sender purse),
  `parcel_too_large` (parcel holds more than `MAX_PARCEL_ITEMS` = 10 items),
  `mailbox_full` (recipient holds `MAX_MAILBOX` = 10 unclaimed mails), plus
  `invalid_parcel`, `invalid_amount`, `cod_requires_parcel`, `parcel_missing`
  and `no_inventory`. Each refusal writes a receipt and leaves mailboxes, gold
  and bags unchanged.
- **Claiming.** `claim_mail(player, mail_id)` delivers the letter, the parcel
  items and the attached cash intact. A mail can be claimed once: a second
  claim is refused `already_claimed` and moves nothing.
- **Cash on delivery.** A sender sets `cod_price > 0` on a parcel; sending
  moves no gold for the price. Claiming validates the receiver's purse and the
  sender's purse, debits the receiver and credits the sender in one step, then
  hands over the parcel. A short purse is refused `insufficient_gold` with the
  parcel still held and no gold moved. The gold path is the body `.gold` when
  the body carries a purse, else `InventoryService.modify_gold`.
- **Expiry.** `EXPIRY_DAYS` = 7. `process_expiry()` (also run on service
  start and before mailbox reads, sends and claims) moves every unclaimed,
  non-returned mail past `expires_at` back to the sender's mailbox with
  `returned = true` and the parcel and cash intact. It writes one `expiry`
  receipt both sender and receiver can read. The sender claims the returned
  mail like any other (no COD charge).
- **Receipts.** `mail:receipts` (cap 200) holds one record per send, claim,
  expiry and refusal: `{id, kind, ok, reason, sentence, at, mail_id, subject,
  actor_id, counterparty_id, sender_id, recipient_id, parcel, parcel_items,
  cash, cod, cod_price, gold_moved, returned}`. `receipts_for(player_id)`,
  `latest_receipt_for`, `get_receipt(id)` and `format_receipt(receipt)` read
  them; both parties of a send/claim/expiry are included.
- **Surfaces.** Chat verbs `/mail`, `/sendmail`, `/claimmail`, `/mailreceipt`
  route through `ChatService` to `MailService.handle_mail_command` and are
  documented in [`labs/prd-mail.md`](../prd-mail.md). The new `MailUI` panel
  (`game/ui/components/mail_ui.gd`, panel id `mail`, menu bar row "Mail") has
  the mailbox list with Claim buttons, a Send letter modal (recipient,
  subject, letter, parcel, cash, COD price), a Last receipt button and a
  Claim receipt modal.

## Receipt test

`game/tests/test_mail_service.gd` (`[economy]`, 24 checks, 0 failed):

- **A** seeds a sender with beds/anvils and purses for sender, receiver,
  pauper and a full-box target.
- **B** sends a letter with two parcel items and 40 gold cash (sender
  1000 -> 960, bag counts drop); the receiver mailbox lists sender, subject
  and attachment, while a letter-only note lists `no attachment`. The claim
  delivers the letter text, both items and 40 gold; one receipt is readable
  by both parties.
- **C** checks clean refusals: unknown recipient, empty letter+parcel, cash
  over the purse and an 11-item parcel are refused with their reason and a
  receipt, leaving the mailbox snapshot, sender gold and bag byte-for-byte
  unchanged. A mailbox filled to 10 refuses the next send `mailbox_full`.
- **D** sends a COD parcel for 250 gold (no gold moves at send); the claim
  moves 250 gold from receiver to sender in one step and the parcel lands;
  the COD receipt is readable by both. A COD claim refused for a short purse
  (50 < 400) leaves the parcel held with no gold moved. A second claim is
  refused `already_claimed` and moves no gold or item.
- **E** sends an unclaimed mail with one anvil and 30 gold cash; nothing
  expires one day before the deadline; after 7 days the mail returns to the
  sender with parcel and cash intact and a two-party `expiry` receipt. The
  sender claims it and gets the anvil and 30 gold back intact.
- **F** starts a fresh service on the same store: the receiver mailbox shows
  the unclaimed parcel+letter+cash mail and the claimed mail, the sender
  mailbox shows the returned-then-claimed mail, and claim, COD and expiry
  receipts survive with both parties reading them.

## Frames viewed (1280x720, Xvfb + lavapipe Vulkan)

A temporary probe drove the real `MailUI` over a real `MailService` (the probe
was deleted after the frames were viewed):

1. **Mailbox list** (`mailbox_list.png`): panel titled "Mailbox", hint "Mail
   waits in your mailbox. Unclaimed mail returns to the sender after 7 days.",
   row "Welcome to the hall" / "From Mira Sender | no attachment" with a green
   Claim, row "Care package" / "From Mira Sender | attached: parcel: 1 item(s),
   cash: 15 gold, COD: 120 gold" with a green "Claim (120 g)", Send letter and
   Last receipt buttons, and status hint "Choose a letter and press Claim, or
   send one."
2. **Send panel** (`send_panel.png`): modal titled "Send a letter" with the
   sentence "Write a letter or attach a parcel. Add cash or a COD price.",
   filled fields Recipient "frame_friend", Subject "COD parcel", Letter
   "Please pay on delivery.", Parcel "furn_plank_bed x 1", Cash empty and COD
   price "250", with Cancel and a green Send. The first frame clipped the COD
   field below the scroll; the form now pairs recipient+subject and cash+COD
   price and was re-shot and viewed.
3. **Claim receipt** (`claim_receipt.png`): modal titled "Claim receipt" with
   "Done (claim)", "Tomas Receiver claimed mail #2 from frame_sender and paid
   120 gold.", "Receipt #3 at 1700000000", "Mail #2 | Subject: Care package",
   "From: frame_sender | To: frame_player", "Parcel: 1 x furn_plank_bed",
   "Cash: 15 gold | COD: 120 gold", "Gold moved: 120 gold" and one green
   Close. Claiming moved 120 gold (receiver 500 -> 395 after the 15 cash,
   sender 985 -> 1105).

## Gates

- import: 0 errors.
- smoke 25/0.
- focused batch 16/16: `test_mail_service`, `test_housing_ownership`,
  `test_housing_plot`, `test_housing_persistence`, `test_guild_durability`,
  `test_economy_wallet_rows`, `test_economy_vault_refusal`,
  `test_chat_route_coverage`, `test_chat_settings`, `test_data_graph_walker`,
  `test_data_graph_receipt`, `test_menu_keys`, `test_panel_openers`,
  `test_panel_a11y`, `test_ui_theme`, `test_ui_buttons`. CI g2 first failed
  `test_panel_a11y` because the new `MailUI` was not in its panel list;
  `mail_ui.gd` is registered there and the gate passes.
- `--lint-sets` OK (819 names, 872 runnable, 53 pinned).
- `check_docs_links.py` OK; `task_ids.py check` OK.
- `npm run sync:data` + `npm run check:data` OK (59 categories, web mirror
  current; the timestamp-only `src/data/godot_data.json` diff was reverted).
- tresridge 1.2.0 lint: 0 violations, 0 warnings (59 families, 1,436 records,
  3,490 edges); graph `--against`: 0 added, 0 removed, 0 changed, 1 not
  inferable.
- `git diff --check` clean.
