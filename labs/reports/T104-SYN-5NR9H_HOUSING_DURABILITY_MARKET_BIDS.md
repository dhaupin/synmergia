# T104-SYN-5NR9H -- engineering lane: housing durability, market bid escrow + panel controls, chat-route coverage gate

Task key: `T104-SYN-5NR9H`. Engineering pass on `cairn` after
[T102-SYN-PG07M](./T102-SYN-PG07M_ART_LANE_GEAR_AND_RECORD_ICONS.md), taking the
highest-value open follow-ups that the T098/T100/T101/T102 lanes flagged
outside art and performance.

The batch was allocated offline as `T103-SYN-16HN6`. While this work ran,
`origin/cairn` gained the perf lane `T103-SYN-DEXY5`; the task-id check allows
one key per `T<number>-<lane>` base (`T103-SYN`), so `origin/cairn` was merged
in and the batch was renumbered to `T104-SYN-5NR9H` before push (report and
changelog names follow).

## 1. What was open (survey after T102)

`labs/mvp-status.md` and `labs/prd-housing.md` still listed these items as
open:

- Housing guards, personal ankhs and placed stations were runtime-only: only
  the owner, `house_tier` and the decorative `furnishings` layout rode on the
  deed under `housing:owned`. A restart forgot stations, guard and ankh.
- A purchased scene-registered plot (`plot_haven_1` and similar) did not read
  the deed at `register_plot`, so its owner/house/layout vanished after a
  scene reload.
- Placing a personal ankh assigned `ankh.position = plot["center"]` before
  `_spawn_at` (which already adds the plot centre), so the ankh stood a second
  plot offset away from the plot centre.
- Market offers were pay-at-accept: a bidder's gold was not held, so the
  seller could accept only after a later purse check, a bidder could over-commit
  across listings, and losing/withdrawn offers had no gold movement.
- The Market panel had no way to bid, withdraw or accept an offer; bidding was
  chat-only.
- Housing commands had a history of service arms with no `ChatService` route
  (`/placestation`, `/removestation`, `/payupkeep`), and nothing gated that
  wiring or the market chat verbs against drift.

## 2. Changes

### 2.1 Housing durability (`game/core/services/housing_service.gd`)

- `_persist_layout(plot_id)` now writes `stations` (each
  `{furnishing_id, node_id, slot}`), `guard` (`{id, name}` or `{}`) and `ankh`
  (`{id}` or `{}`) onto the deed under `housing:owned` beside `house_tier` and
  `furnishings`. `_write_deed` initialises the three new fields.
- New `_apply_deed_to_plot(plot, plot_id)` stamps owner, `house_tier`,
  furnishings, stations, guard id/name and ankh id onto a freshly registered
  plot. It is called by `_register_catalog_plot` and by `register_plot`, so a
  scene-registered plot reads its persisted deed; `register_plot` defers
  `_restore_plot` when the plot is owned and the service is in the tree.
- New `_station_nodes`, `_guard_nodes` and `_ankh_nodes` tracking (freed in
  `_release_built_nodes` / `clear_test_state`). `place_station`,
  `remove_station`, `place_house_guard`, `place_personal_ankh` and
  `/dismissguard` update the tracking and persist the deed.
- New `_spawn_house_guard(plot, owner_id, guard_id, guard_name)` (shared by
  placement and restore: same id, name, personal scope, registered with
  `EntityService`) and `_spawn_personal_ankh(plot, owner_id, ankh_id)` (shared
  by placement and restore). The ankh's node-local position is zero, so the
  plot centre is applied once by `_spawn_at` -- the double-offset bug is fixed.
- `_restore_built_plots` now loops plots through `_restore_plot`, which
  restores the house node + interior when a tier is stored, then
  `_restore_stations` (keeps the stored `node_id`, re-seats each station at its
  yard seat), `_restore_guard` and `_restore_ankh` (idempotent: an already-live
  object is left alone). `/dismissguard` now also persists both the live and
  registry-lost branches.

### 2.2 Market bid escrow (`game/core/services/market_service.gd`)

- `place_offer` holds the offer gold at offer time: it debits the bidder's
  purse by the new amount (or only the difference when raising the bidder's
  own offer), refuses `no_gold` when the purse cannot cover the new hold, and
  stores `"escrow": true` on the offer entry; it returns `"held"`.
- New `_refund_escrow(bidder_id, amount)` and
  `_refund_offers(post_id, keep_bidder_id = "")`: refunds every escrow-marked
  offer except an optional winner, then drops the post's offers. Legacy offers
  saved without `"escrow": true` hold nothing and are only dropped.
- `withdraw_offer` refunds the bidder's held gold and returns `"refunded"`.
- `accept_offer`: an escrowed offer is not debited again at accept; the held
  gold becomes the seller's proceeds, losers are refunded through
  `_refund_offers(post_id, bidder_id)`, and bag/purse refusals (`no_purse`,
  `bag_full`) leave the listing, offers and held gold intact. Legacy
  non-escrow offers keep the old pay-at-accept path.
- `_expire_due`, `buy` and `cancel` refund held offers instead of just
  erasing them. `_load_board` resets `_returns` before loading.

### 2.3 Market panel bid controls (`game/ui/components/market_ui.gd`)

- New `BidSection` (hidden while no other seller has a listing, so the empty
  board keeps its no-scroll fit receipt): `BidPostPick` listing picker,
  `BidStepper` (floor = listing price + 1; opening value clears a standing top
  offer by 1) and `OfferButton`. All controls meet the tap floor and carry
  accessibility names.
- Each for-sale row with offers draws a sibling `Bids_<post_id>` line:
  `"N bid(s) so far, top X g"`, and when the viewer holds an offer,
  `"Your bid: X g"` plus `Withdraw_<post_id>`. The original
  `Listing_<post_id>` row and its direct labels are unchanged.
- Each listing in "Your listings" draws `Offer_<post_id>_<bidder_id>` rows
  (`"<name> offers <n> g"`) with `AcceptOffer_<post_id>_<bidder_id>`.
- Pressing Offer / Withdraw / Accept calls `place_offer` / `withdraw_offer` /
  `accept_offer`, shows the service sentence in the status line and refreshes
  the board.

### 2.4 Chat-route coverage gate (`game/tests/test_chat_route_coverage.gd`)

- New source gate that parses the command arms in
  `HousingService.handle_housing_command` and the housing routes in
  `ChatService`: every arm must have a route to the same command, with no
  dead routes (a bijection; 12 commands). The `labs/prd-housing.md` Commands
  table must list the same 12 commands. The four market chat verbs
  (`marketoffer`, `marketoffers`, `marketwithdraw`, `marketaccept`) must be
  routed and their handlers must call the matching `MarketService` methods
  (`place_offer`, `offers_for`, `withdraw_offer`, `accept_offer`), which must
  exist on the service.

## 3. Tests and checks

All commands ran with Godot 4.7.2 headless after `--import` (rc 0). The
new/rewritten tests and the market/housing regression batch were re-run on the
merged tree after `origin/cairn` was merged in. Each test was also run through
`scripts/vacuous_check.sh` (all returned 0, i.e. a real receipt, not a
compile-error exit).

### New / rewritten tests

| Test | Result |
|---|---|
| `game/tests/test_housing_persistence.gd` (new) | 17 passed, 0 failed |
| `game/tests/test_market_bidding.gd` (rewritten for escrow) | 25 passed, 0 failed |
| `game/tests/test_market_bid_panel.gd` (new) | 13 / 13 checks passed |
| `game/tests/test_chat_route_coverage.gd` (new) | 8 passed, 0 failed |

### Regression tests

| Test | Result |
|---|---|
| `test_market_ui` | 37 / 37 checks passed |
| `test_market_panel` | 31 / 31 checks passed |
| `test_market_gaps` | 26 passed, 0 failed |
| `test_housing_plot` | 63 / 63 checks passed |
| `test_housing_gaps` | 30 passed, 0 failed |
| `test_housing_door_furnishings` | 41 passed, 0 failed |
| `test_house_catalog` | 48 passed, 0 failed |
| `test_placement_system` | 65 passed, 0 failed |
| `test_housing_mount_pass12` | 20 passed, 0 failed |
| `probe_placeable_stations` | 25 checks passed |
| `probe_housing_models` | 65 passed, 0 failed |
| `test_globe_gates_guards` | 56 checks, 0 failed |
| `test_agent_verbs` | 43 passed, 0 failed |
| `test_data_naming_lint` | 79 passed, 0 failed |
| `test_parse_check` | 1423 compiled, 1 baselined, 0 BROKEN |

### Gates

- `python3 scripts/task_ids.py check --legacy`: OK on the merged tree:
  `task keys ok (88 rows, max T104)`; legacy session-id warnings only.
- `python3 scripts/check_docs_links.py`: Markdown links OK.
- `npx tsx scripts/sync_godot_data.ts --check`: the web mirror is current
  (no `game/data/**/*.tres` change in this task).
- `sh scripts/godot_test_runner.sh --lint-sets`: set lint OK (new tests
  registered in `scripts/testsets.conf`).
- `git diff --check`: clean.

## 4. Limits and what is still open

- **Market.** Offers now hold gold in escrow and the panel can bid, withdraw
  and accept. Market mail, cash-on-delivery and buy orders are still not
  built. Offers saved before escrow (no `"escrow": true` flag) keep the old
  pay-at-accept path for compatibility.
- **Housing.** Stations, guard and ankh are durable on the deed; the house,
  door, interior and decorative layout were already durable. Still open:
  storage chest, teleport-home, guild house, and relocation / sale /
  abandonment / demolition. One plot per player and one house per plot remain
  hard rules; there is still no ankh removal command; the interior `_inside`
  tracking and account-level home bind remain session/account state.
- **Chat gate.** `test_chat_route_coverage.gd` is a source-level wiring gate:
  it pins routes, docs and method calls, but it does not type housing commands
  through a live chat session (the housing doors are exercised at the service
  level in `test_housing_persistence.gd` and siblings). The market chat verbs
  are also exercised live in `test_market_bidding.gd`.
- **Panel test.** `test_market_bid_panel.gd` grades the panel headless on a
  themed 1280x720 canvas (node structure, visibility, tap floors and service
  outcomes); it was not viewed in a live browser frame.
- **Data sync.** No data or `.tres` file changed; the sync gate confirms the
  web mirror is still current.

## 5. Files touched

- `game/core/services/housing_service.gd`
- `game/core/services/market_service.gd`
- `game/ui/components/market_ui.gd`
- `game/tests/test_housing_persistence.gd` (new)
- `game/tests/test_market_bidding.gd` (rewritten)
- `game/tests/test_market_bid_panel.gd` (new)
- `game/tests/test_chat_route_coverage.gd` (new)
- `scripts/testsets.conf`
- `labs/prd-housing.md`, `labs/mvp-status.md`, `labs/TASKS.md`
- `changelog.d/T104-SYN-5NR9H-housing-durability-market-bid-escrow.md`
- `labs/reports/T104-SYN-5NR9H_HOUSING_DURABILITY_MARKET_BIDS.md` (this file)
