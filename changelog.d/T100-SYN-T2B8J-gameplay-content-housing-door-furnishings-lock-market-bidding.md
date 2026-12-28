### Added

- **Housing plot door and interior (T100-SYN-T2B8J).** A built house now carries
  a real `HouseDoor` (`game/entities/house_door.gd`, group `house_doors`) on its
  front wall. Pressing E on it calls `HousingService.enter_house`: the body
  moves into the house interior, its own planar space lifted 400 m off the plot
  along the plot's radial (`house_interiors` group; floor, walls, doorway gap,
  ceiling and an exit `HouseDoor`). E on the exit door calls `leave_house`:
  the body returns to the spot it came from and the globe seat comes back.
  `globe_player` adds the `house_doors` prompt and E leg; a refusal is toasted.
- **Decorative furnishing placement (T100-SYN-T2B8J).** `place_furnishing`,
  `move_furnishing` and `take_furnishing` place a Hearth Kit decorative item
  (placeable, not a craft station) at a spot `(x, z)` inside the room, move it
  to a new spot, or take it back into the bag. The layout rides on the deed
  under `furnishings` beside `house_tier` (persisted under `housing:owned`), and
  `_restore_built_plots` rebuilds the house, door, interior and furnishing nodes
  after a reload. Chat verbs: `/placefurnishing <id> [x z]`,
  `/movefurnishing <n> <x z>`, `/takefurnishing <n>`.
- **The door is locked to the owner and the visitor list (T100-SYN-T2B8J).**
  `can_enter_house` passes the owner as `owner`, and a non-owner only after a
  visit noted them on the plot's visitor list (`visitor`). Refusals name their
  reason: `unknown_plot`, `unowned`, `no_house`, `not_on_list` (plus
  `already_inside`, `not_inside`, `not_owner`, `not_decorative`,
  `out_of_bounds`, `no_such_furnishing`, `no_inventory`, `item_not_in_bag`,
  `bag_full`).
- **Market bidding (T100-SYN-T2B8J).** `MarketService.place_offer` takes a
  buyer's offer strictly above the listing price (one offer per bidder; a
  higher offer replaces it; lower/equal refused `bid_too_low`; seller refused
  `own_post`). `offers_for` lists offers highest first. `accept_offer` (seller
  only) closes the listing, debits the offer amount from the bidder's purse,
  moves the item to their bag, credits the seller's proceeds and emits
  `offer_accepted`; a bidder who can no longer pay refuses `no_gold` and the
  listing stays up. `withdraw_offer` takes a bidder's own offer off. Offers
  persist with `market:board` and drop when a listing is bought, cancelled or
  expires. Listing rows carry `offer_count` and `top_offer`. Chat verbs:
  `/marketoffer <post_id> <gold>`, `/marketoffers <post_id>`,
  `/marketwithdraw <post_id>`, `/marketaccept <post_id> <bidder_id>`.

### Changed

- `ChatService` now routes `/placestation`, `/removestation` and `/payupkeep`
  (which `HousingService.handle_housing_command` already answered) in addition
  to the new `/placefurnishing`, `/movefurnishing`, `/takefurnishing`,
  `/marketoffer`, `/marketoffers`, `/marketwithdraw` and `/marketaccept`.
- `/plotinfo` reports `furnishings: N` and `house: <tier>`, and works from
  inside the house interior.

### Tests

- New `game/tests/test_housing_door_furnishings.gd` (41 checks, 0 failed):
  the real front/exit doors, interior space and return, the owner/visitor lock
  and every refusal reason, place/move/take, chat verbs, deed persistence and a
  restarted service rebuilding the house and layout.
- New `game/tests/test_market_bidding.gd` (24 checks, 0 failed): offers above
  listing price, one offer per bidder, withdraw, accept (item, purse, proceeds,
  signal, single accept), drops on buy/cancel/expiry, persistence across a
  restart, and the four chat verbs.
- Both tests registered in `scripts/testsets.conf`.
