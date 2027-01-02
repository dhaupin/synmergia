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
2. **The door.** The menu bar carries a `Parcel Trade` row (a touch or web
   player has no key), and `_get_panel` -- the one reader every door ends in --
   answers the built panel. See "Two dead doors this round found" below: the
   chat door the first cut added never opened anything and is deleted.
3. **No body, no verbs.** With no live body (or no service) the sheet NAMES the
   reason and every verb is disabled.
4. **A verb names its precondition.** Deposit is disabled until a trade is open
   and something is staged; Confirm until your side holds a deposit; and each
   disabled verb carries the reason on its tooltip, so a click is never answered
   with a refusal the sheet could have predicted.
5. **The service's own words.** A refusal (self trade, unknown counterparty,
   closed trade, double confirm) is shown as `refusal_words(reason)` -- the pane
   writes no second copy of the law.

## Two dead doors this round found, and the law each one taught

**1. `/root/MenuManager` does not exist.** The first cut opened the panel from
`ChatService` with `get_node_or_null("/root/MenuManager")` and `open_menu`. But
`MenuManager` is not an autoload: it is a `CanvasLayer` child of `HudLayer`
with a `class_name` and a STATIC `instance`/`open_menu`. The path resolved to
null, so a bare `/ptrade` silently fell back to the service and no panel ever
opened. `settings_panel.gd` already documents the same path as one "that does
not [exist]", and `action_menu.gd` records the earlier fix. Worse, an autoload
may not reach that screen by class name either -- `ui/components/menu_manager.gd`
is in `AUTOLOAD_CLOSURE_BANNED`, so the correct shape does not exist for a chat
command. The door is DELETED, not shipped: the panel is opened from the menu
bar row, which is the visible door, and the `/ptrade` verbs stay for scripts and
the agent door. Deleting it also keeps this round's autoload closure delta at
ZERO (see the measurement below), so no ceiling moves on our side.

**2. A `LAZY_PANELS` entry is not a reachable panel.** `_get_panel` has an
explicit `match` ladder with a `_: return null` default, and `_open_menu_internal`
answers a null with `_refuse_menu` ("No panel named 'ptrade'."). The first cut
added the registry entry and the menu row and NOTHING ELSE, so the panel was
BUILT on the first ask and then refused -- a row that does nothing, the exact
"a door that is never opened" shape this repo keeps finding. A lazy panel needs
four touch points in `menu_manager.gd`: the `LAZY_PANELS` entry, the member
(`var _ptrade_panel: Control`), the `_store_panel` case and the `_get_panel`
case. All four are in, and leg G now proves the LAST one by CALLING it.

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
| G | the panel is registered at z 500, the menu bar names it, and `_get_panel("ptrade")` really ANSWERS the built `ParcelTradeUI` at z 500 (built once, second ask the same node) -- and `ChatService` carries no `/root/MenuManager` door |

**Fails-first, four mutations, each restored:**

- the service-signal refresh made a no-op -> **D and E red**;
- the row-sourced receipt branch deleted -> **E red**;
- `_set_verb` never disabling -> **A, B and F red**;
- the `"ptrade": return _ptrade_panel` case deleted from `_get_panel`, registry
  entry and menu row left in place -> **G red** with "a LAZY_PANELS id with no
  match case is refused", which is the defect the first cut shipped.

**The gate that had to move, and the one that did not:**

- `test_panel_a11y` surveys every `UIPanel` subclass and failed the day the
  panel landed ("every UIPanel subclass is surveyed by this gate"). The panel
  is now in `PANELS`; the survey passes with it built, every control named.
- `test_autoload_audit` did NOT have to move, and the reason is the deleted
  chat door: with it, this round added 17 lines to `ChatService` (an autoload,
  so in the boot closure) and the ceiling had to follow. With it gone, the
  closure inputs are BYTE-IDENTICAL to cairn -- `git diff origin/cairn -- game/core
  game/adapters game/entities game/scenes` is empty -- and the measured closure on
  this head is **131,097** against cairn's own **131,100** ceiling: PASS, no
  bump from this side, so this round cannot collide with the DATA lane's ceiling
  work.
- `scripts/testsets.conf` files the test in `[economy]`;
  `gen_fleet_packs.mjs` regenerated the packs; `--lint-sets` green
  (882 names, 932 runnable, 50 pinned).

Sets run on the merged head: `--set economy --set ui --set smoke`; and
individually `test_parcel_trade`, `test_parcel_trade_panel` (7/7),
`test_panel_a11y`, `test_autoload_audit` (131,097 <= 131,100).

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
- `game/tests/test_panel_a11y.gd` -- the panel surveyed
- `game/ui/components/menu_manager.gd` -- all four lazy touch points (registry,
  member, `_store_panel`, `_get_panel`)
- NOT touched: `game/core/services/chat_service.gd` (the dead door, deleted
  before it shipped) and `game/tests/test_autoload_audit.gd` (no ceiling move)
- `scripts/testsets.conf`, `packs/public/unfiled-fleet/main.mjs` (regenerated)
