# T0G2YG-SYN-CPTEN -- the parcel-trade panel: a sheet to START the exchange from

Task key: `T0G2YG-SYN-CPTEN`. Lane: Experiences. Link: #432.

## The gap, in one sentence

`ParcelTradeService` (T177) could open, deposit into, confirm, settle, cancel
and expire an escrowed exchange, and **no player could start one**: the only
door was `/ptrade open <player>` typed into chat, so the service's whole
surface was reachable by a script and invisible to a person.

## What this round adds

One panel, `game/ui/social/parcel_trade_ui.gd` (`ParcelTradeUI`, a `UIPanel`),
on the pattern the mailbox and the character transfer already use:

| part | what it does |
|---|---|
| **counterparty** | a named field plus `Open trade`; the field is prefilled when an open trade is resumed, so a reopened sheet lands on the same trade instead of opening a second |
| **your side** | the bag as a list (name, stack), `Add` stages a DRAFT row, and the parcel list shows both halves honestly: `(held)` rows are the trade's (they left the bag), `(ready)` rows are this sheet's draft |
| **gold** | the shared `QuantityStepper`, spoken through `configure_spoken` |
| **their side** | their items and gold, refreshed off the service's own signals, so the counterparty's deposit appears while the sheet is open -- the leg a player could not see any other way |
| **confirm once** | `Confirm` answers with the service's sentence ("waiting on ..."), and a second press cannot happen: the verb is disabled once your side is confirmed |
| **the receipt** | a line below the scroll, read off the ROW (`receipt_ids`), naming the `MailService` receipts the settle wrote |

## The gates, in the order a click passes them

1. **The panel id.** `ptrade` in `MenuManager.LAZY_PANELS` at z 500 -- one lazy
   build, the open-panel book, the z-stack and `open(player_id)`.
2. **The doors.** The menu bar carries a `Parcel Trade` row (a touch or web
   player has no key), and a bare `/ptrade` in chat opens the panel through the
   same `MenuManager.open_menu` call. The verbs
   (`open|deposit|confirm|cancel|list`) stay for scripts and the agent door;
   the panel calls the same service methods, so the two doors cannot disagree.
3. **No body, no verbs.** With no live body (or no service) the sheet NAMES the
   reason and every verb is disabled.
4. **A verb names its precondition.** Deposit is disabled until a trade is open
   and something is staged; Confirm until your side holds a deposit; and each
   disabled verb carries the reason on its tooltip, so a click is never answered
   with a refusal the sheet could have predicted.
5. **The service's own words.** A refusal (self trade, unknown counterparty,
   closed trade, double confirm) is shown as `refusal_words(reason)` -- the pane
   writes no second copy of the law.

## Receipts

`game/tests/test_parcel_trade_panel.gd` (filed in `[economy]`, beside
`test_parcel_trade`), seven legs, driven through the REAL buttons on the REAL
service with two real bodies, two real bags and the real `MailService`:

| leg | assertion |
|---|---|
| A | no body -> the sheet names it and all five verbs are disabled |
| B | Open writes one open trade in the service and the status is the service's sentence |
| C | Deposit escrows the draft: the bag loses the item, the purse loses the gold, the sheet shows it `(held)` and the draft is cleared |
| D | the counterparty's deposit APPEARS on the sheet through the service signal |
| E | confirm once -> waiting; their confirm -> the receipt line names both MailService receipts and the trade is completed |
| F | a disabled verb names its reason, and a self trade shows the service's refusal words and writes nothing |
| G | the panel is registered at z 500, the menu bar names it, `/ptrade` opens it through `MenuManager.open_menu` |

**Fails-first, three mutations, each restored:**

- the service-signal refresh made a no-op -> **D and E red**;
- the row-sourced receipt branch deleted -> **E red**;
- `_set_verb` never disabling -> **A, B and F red**.

**The gates that had to move with it:**

- `test_panel_a11y` surveys every `UIPanel` subclass and failed the day the
  panel landed ("every UIPanel subclass is surveyed by this gate"). The panel
  is now in `PANELS`; the survey passes with it built, every control named.
- `test_autoload_audit` measured **130,751** over a ceiling of 130,740. The
  panel is a LAZY screen and did NOT enter the closure: the eleven lines are
  `ChatService`'s `/ptrade` door. Ceiling raised to the measured 130,751 with
  that receipt in the comment.
- `scripts/testsets.conf` files the test in `[economy]`;
  `gen_fleet_packs.mjs` regenerated the packs; `--lint-sets` green
  (882 names, 932 runnable, 50 pinned).

Sets run: `--set economy --set ui --set smoke` (both failures above were the
only red, and both are green after their fix). `test_parcel_trade`,
`test_panel_a11y` and `test_autoload_audit` re-run individually: green.

## What this round deliberately does NOT do

- **No trade with an NPC vendor.** The counterparty is a player id, because the
  service's escrow is a two-sided exchange between bodies; a vendor shelf is
  `ShopUI`'s job and already exists.
- **No self-confirm on the other side.** The panel confirms only the local
  body's side; the counterparty confirms from their own sheet. A panel that
  could confirm for both would make the service's two-confirmation law a
  formality.
- **No feature flag.** The user's instruction was truncated at "keep it behind
  the s...". It was read as the panel gates above (z-stack, service seam, a11y
  rows) -- the layers every other panel rides. If the intent was a feature
  flag or a service gate (level, faction, a shard switch), that is one line in
  `_on_open` plus one data field, and it is not in this round.

## Files

- `game/ui/social/parcel_trade_ui.gd` (new)
- `game/tests/test_parcel_trade_panel.gd` (new)
- `game/ui/components/menu_manager.gd` -- `ptrade` in `LAZY_PANELS`
- `game/ui/components/main_menu_bar.gd` -- the `Parcel Trade` row
- `game/core/services/chat_service.gd` -- a bare `/ptrade` opens the panel
- `game/tests/test_panel_a11y.gd` -- the panel surveyed
- `game/tests/test_autoload_audit.gd` -- ceiling 130,751 (measured)
- `scripts/testsets.conf`, `packs/public/unfiled-fleet/main.mjs` (regenerated)
