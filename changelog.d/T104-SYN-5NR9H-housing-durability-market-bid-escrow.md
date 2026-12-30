### Added

- **Housing durability (T104-SYN-5NR9H).** The deed under `housing:owned` now
  also stores placed `stations` (`furnishing_id`, `node_id`, `slot`), `guard`
  (`id`, `name`) and `ankh` (`id`) beside `house_tier` and `furnishings`.
  `_persist_layout` writes them on every mutation; a restarted service
  rebuilds the station nodes at their yard seats (same node ids), the house
  guard (same id/name/owner scope, re-registered with `EntityService`) and the
  personal ankh (same id/zone/scope). Scene-registered plots read the same deed
  at `register_plot` through `_apply_deed_to_plot`.
- **Market bid escrow (`MarketService`).** `place_offer` holds the bidder's
  gold at offer time (a raised offer holds only the difference; `no_gold`
  when the purse cannot cover it). Withdraw, a losing accept, buying outright,
  cancelling and expiry refund held gold; `accept_offer` moves the held gold
  into the seller's proceeds without a second debit. Legacy offers saved
  without `"escrow": true` keep the pay-at-accept path.
- **Market panel bid controls (`market_ui.gd`).** A `BidSection` (hidden when
  no other seller has a listing) with listing picker, bid stepper (floor =
  listing price + 1, clearing a standing top offer by 1) and Offer button;
  per-listing `Bids_<id>` line with top offer and Withdraw button for the
  viewer's own bid; per-offer Accept rows in "Your listings".
- **Chat-route coverage gate.** New `game/tests/test_chat_route_coverage.gd`
  pins the housing command arms to their `ChatService` routes and the
  `labs/prd-housing.md` Commands table, and the four market chat verbs to the
  `MarketService` methods they call.

### Changed

- `HousingService._restore_built_plots` now delegates to `_restore_plot` and
  restores stations, guard and ankh in addition to the house, door, interior
  and furnishings; `/dismissguard` persists the cleared guard slot.
- `MarketService.buy`, `cancel` and `_expire_due` refund held offers instead
  of only dropping them; `_load_board` resets the parked-returns map.
- The listing and "your listings" row structures used by existing panel tests
  are unchanged; bid lines and offer rows are added as sibling controls.

### Fixed

- The personal ankh no longer double-offsets when placed: its node-local
  position is zero and `_spawn_at` applies the plot centre once.
- Scene-registered plots re-registered after a reload no longer forget their
  persisted owner, house tier, layout, stations, guard or ankh.

### Tests

- New `game/tests/test_housing_persistence.gd` (17 checks, 0 failed).
- `game/tests/test_market_bidding.gd` rewritten for escrow (25 checks, 0
  failed).
- New `game/tests/test_market_bid_panel.gd` (13 checks, 0 failed).
- New `game/tests/test_chat_route_coverage.gd` (8 checks, 0 failed).
- All three new tests registered in `scripts/testsets.conf`; market and housing
  regression tests and probes remain green.
