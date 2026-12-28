### Added

- **Quest objective bridges for ESCORT, DEFEND and DELIVER (T098-SYN-5N3RF).**
  The last three objective types had no event in the tree to count, so a quest
  using one was refused at the accept door. Each now rides a real door in
  `game/core/services/errand_service.gd` (autoload `ErrandService`):
  - DELIVER -- `ErrandService.try_deliver(player_id, npc_id)` is the hand-over
    (`NPCEntity.on_interact` and the globe body's `_try_deliver_nearby_npc`);
    it reads the parcel from `QuestService.pending_delivery`, takes it out of
    the bag, then emits `delivery_made` -> `QuestService` credits DELIVER for
    the receiving npc id. The parcel is authored on the objective as `item_id`.
  - ESCORT -- `ErrandService.begin_escort` (the E-press on a live `EscortPost`,
    `game/entities/escort_post.gd`): the carrier body follows the player each
    tick, leaving it 14 m behind breaks the walk (`left_behind`), and reaching
    the catalog destination with the carrier in tow emits `escort_completed`.
  - DEFEND -- `ErrandService.wake_site` (the E-press on a live `DefendSite`,
    `game/entities/defend_site.gd`): each whole second held inside the row's
    radius emits `defend_ticked`; stepping out pauses the hold, the last second
    emits `defend_completed`, a second wake is refused `already_stabilized`.
  - New data: `game/core/schemas/errand_catalog_data.gd` +
    `game/data/balance/errands.tres` (`errand_escort_seed_carrier`,
    `errand_defend_haven_stone`), read through `DataService.get_errand_catalog`
    / `get_errand`. `VillageProps.build_errand_sites` places the posts, stones
    and gold destination rings on the spawn frame from the catalog;
    `globe_world._build_concord_loop` calls it; `globe_player` adds the
    `defend_sites` / `escort_posts` prompt and E legs.
  - Quests: `quest_bridge_escort.tres`, `quest_bridge_defend.tres` (village
    elder) and `quest_bridge_deliver.tres` (general merchant; parcel
    `item_brass_fitting` to `npc_herbalist_village`). `objective_text` and
    `_target_display` read the errand's / NPC's own display words.
  - Receipt: `game/tests/test_quest_errand_bridges.gd` (59 checks, names the
    gate for each type); `test_quest_milestone_bridges` refusal leg now uses
    type 999; `test_data_naming_lint` validates ESCORT/DEFEND targets against
    the errand catalog and DELIVER targets against `data/npc` + `data/items`.

- **Market category browse and listing expiry (T098-SYN-5N3RF).**
  `MarketService.search(query, category)` filters on `Item.item_category`
  (-1 = all); `game/ui/components/market_ui.gd` adds a `CategoryPick` picker
  built from the enum. Listings are stamped `expires_at = created +
  listing_hours * 3600` from the new `MarketBalanceData`
  (`game/data/balance/market_balance.tres`, 72 h, read through
  `DataService.get_market_balance`); every door expires what is due, returns
  the held item to an online seller's bag, parks it in `pending_returns`
  (persisted with `market:board`) when the seller is offline or full, and
  `collect_returns` hands it back. Receipt: `game/tests/test_market_gaps.gd`.

- **Housing upkeep charge and visitor list (T098-SYN-5N3RF).**
  `HousingBalanceData.upkeep_period_hours` (168 h) + the catalog's
  `upkeep_gold` drive a per-deed upkeep window (`upkeep_paid_until` on the
  deed): `upkeep_due`, `upkeep_owed`, `pay_upkeep` (one period, charged
  through `_spend_gold`, persisted, blocks `build_house` with `upkeep_due`
  while overdue) and `/payupkeep`. Non-owning visits (`visit_plot`,
  `note_visitor`, `/plotinfo`) fill a per-plot visitor list (`visitors_for`,
  deduped, newest first, persisted under `housing:visitors`). The housing
  panel's owned line now says `Paid.` / `Due now: N gold (/payupkeep).` and
  names the visitors. Receipt: `game/tests/test_housing_gaps.gd`.
  Still open in the tracker: housing plot door and decorative furnishings
  placement; market mail/COD/bid.
