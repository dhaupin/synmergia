# PRD - Housing and Plots

> **Status:** ACTIVE (2026-11-14). Canonical for `HousingService`, player
> housing plots, house tiers, house guards, personal ankhs and placed
> stations. Territory ownership is a different layer:
> [`territory-system.md`](./territory-system.md). Guild organization:
> [`prd-guild.md`](./prd-guild.md). The paid homestead overlay is
> [`prd-monetization.md`](./prd-monetization.md) sec. 19; this document is
> the base service that overlay assumes.

A housing plot is a small player-owned parcel inside a zone. It is **not** a
territory: plots are personal, registered by a scene or world builder,
priced in gold, and held by one player. A territory groups zones and can be
claimed by a guild or contested in a faction war. Do not model plots as
`TerritoryData`, and do not let `/claim` touch a plot.

Naming is deliberate: **housing** owns plots, houses, guards, ankhs and
stations (`HousingService`). The placeable `.tres` family is
**furnishings** (`data/furnishings/`, `furn_*`, `FurnishingData`). Do not
use "dwelling" for either concept.

The current build is a real service with a narrow, chat-driven surface and a
durable deed (house, door, interior, furnishings, placed stations, house guard
and personal ankh all restore after a restart). It is not the full `prd.md`
feature list.

## As-built surface

`game/core/services/housing_service.gd` is the authority. Autoload name is
`HousingService`; it has no `class_name`.

| Capability | Entry point | Notes |
|---|---|---|
| Register a plot | `register_plot(plot_id, zone_id, center, radius, price)` | Scene/world-builder owned; no authored plot catalog yet |
| Buy a plot | `purchase_plot(player, plot_id)` | Deducts the plot price; one plot per player |
| Look up | `get_plot`, `get_plots`, `get_plots_for_player`, `get_nearest_plot` | Radius-based nearest lookup; filters `owned` / `unowned` |
| Build a house | `build_house(player, plot_id, house_id)` | One house per plot; reads `HouseData` |
| Place a guard | `place_house_guard(player, plot_id, name)` | 250,000 gold; one guard per plot |
| Place an ankh | `place_personal_ankh(player, plot_id)` | 100,000 gold; one ankh per plot |
| Place a station | `place_station(player, plot_id, furnishing_id)` | Consumes one placeable furnishing item; one slot per function |
| Remove a station | `remove_station(player, plot_id, function)` | Refunds the furnishing item |
| Plot status | `get_plot_stations` | Returns `{function: true}` for the plot |
| Station resolve | `resolve_nearby_station(player)` | Nearest placed station within its data radius |
| Authored catalog + deed (round 103) | `buy_plot`, `authored_plots`, `owned_by`, `owned_record` | Plots from `data/balance/housing_catalog.tres`; the deed persists under `housing:owned` |
| Upkeep charge (round 108) | `upkeep_due`, `upkeep_owed`, `pay_upkeep` | One period (`upkeep_period_hours` in `housing_balance.tres`, 168 h) for the plot's `upkeep_gold`; `upkeep_paid_until` on the deed; blocks `build_house` with `upkeep_due` while overdue |
| Visitor list (round 108) | `visit_plot`, `note_visitor`, `visitors_for`, `visitor_count` | Non-owners only, deduped, newest first, capped at 20, persisted under `housing:visitors` |
| Plot door + interior (round 109) | `enter_house`, `leave_house`, `HouseDoor` (`game/entities/house_door.gd`) | A front door node on the built house; E enters a planar interior 400 m off the plot (`house_interiors` group) with its own exit door back to where the body came from |
| Door lock (round 109) | `can_enter_house` | Owner always passes (`owner`); a non-owner passes only when noted on the visitor list (`visitor`); refusals name `unknown_plot` / `unowned` / `no_house` / `not_on_list` |
| Decorative furnishings (round 109) | `place_furnishing`, `move_furnishing`, `take_furnishing`, `furnishings_for` | Placeable Hearth Kit items that are not craft stations; spot `(x, z)` inside the room; bag item consumed/refunded; layout persisted on the deed under `furnishings` |
| Layout restore (round 109; T104-SYN-5NR9H) | `_restore_built_plots`, `_restore_plot` | A restarted service reads the deed and rebuilds the house, door, interior, furnishing nodes, placed station nodes at their yard seats, the house guard (same id/name, registered) and the personal ankh (same id/zone/access) |
| Placed-object durability (T104-SYN-5NR9H) | `_persist_layout`, `_apply_deed_to_plot` | The deed stores `stations` (`furnishing_id` + `slot` + `node_id`), `guard` (`id` + `name`) and `ankh` (`id`) beside `house_tier` and `furnishings`; a scene-registered plot reads the deed at `register_plot` |
| Ownership policy (T127-SYN-1RD7A) | `list_plot_for_sale`, `unlist_plot`, `buy_listed_plot`, `demolish_plot`, `demolish_deed`, `relocate_building`, `receipts_for`, `get_receipt`, `format_receipt` | Whole-deed sale/relocate/demolish on the durable deed; receipts persist under `housing:receipts`; refusals leave deed, gold and stored things unchanged |

The demo plot is registered in `game/scenes/worlds/globe_world.gd` as
`plot_haven_1` near the spawn surface, with a 50,000 gold price. There is no
`data/plots/` directory and no plot resource schema; authored plots live in
`data/balance/housing_catalog.tres` (round 103; four plots since round 27,
the fourth being `plot_nexus_gantry` in Nexus Central at 4,500 gold and 45
upkeep) and the housing panel (`game/ui/components/housing_ui.gd`, round 104)
lists them beside the ring.

## Commands

| Command | Result |
|---|---|
| `/buyplot` | Buys the nearest unowned plot the player is standing in |
| `/plotinfo` | Prints plot id, owner/sale state, price and placed station functions |
| `/buildhouse [tier]` | Raises `house_cottage` by default, or a `data/houses/` tier id |
| `/placeguard [name]` | Places the personal house guard on the owned plot |
| `/placeankh` | Places the personal respawn ankh on the owned plot |
| `/dismissguard` | Frees the guard slot; no gold refund |
| `/placestation <furnishing_id>` | Consumes a functional furnishing item and places its station |
| `/removestation` | Removes the first placed station and refunds the item |
| `/payupkeep` | Pays one upkeep period on the owned plot the player stands on (round 108) |
| `/placefurnishing <furnishing_id> [x z]` | Places a decorative furnishing at spot `(x, z)` inside your house (round 109) |
| `/movefurnishing <n> <x z>` | Moves furnishing #n to a new spot inside the room (round 109) |
| `/takefurnishing <n>` | Takes furnishing #n back into your bag (round 109) |
| `/sellplot <gold>` | Lists your whole deed for sale at the price you name (T127-SYN-1RD7A) |
| `/unlistplot` | Takes your own deed off the sale board (T127-SYN-1RD7A) |
| `/buydeed <plot_id>` | Buys another player's listed deed; gold and the whole deed move together (T127-SYN-1RD7A) |
| `/demolish` | Demolishes your whole deed and its stored objects (T127-SYN-1RD7A) |
| `/relocate <x> <z>` | Moves the building on your own plot to a plot-space seat (T127-SYN-1RD7A) |
| `/housereceipt [n]` | Reads your latest housing receipt, or receipt #n if you are a party to it (T127-SYN-1RD7A) |

All commands are routed through `ChatService` into
`HousingService.handle_housing_command`. The service resolves the nearest
owned plot from the sender's current position. `/plotinfo` on an owned plot
notes a non-owner as a visitor and reports upkeep due and visitor count. The
housing panel (`game/ui/components/housing_ui.gd`) is the second surface: its
owned line shows `Paid.` or `Due now: N gold (/payupkeep).` plus the visitor
names. There is no per-plot permission command.

## House tiers

Three tiers are authored in `game/data/houses/` and read through
`DataService.get_house` / `get_all_houses`. Geometry is procedural; every tier
uses the same wall/floor/gable builder parameterized by the data.

| Id | Display | Tier | Cost | Footprint | Wall height | Features |
|---|---|---|---|---|---|---|
| `house_claim` | Claim | 0 | 250,000 | 4 x 4 | 2.0 | wake clasp, bedroll |
| `house_cottage` | Cottage | 1 | 750,000 | 6 x 6 | 3.0 | chimney, sedum roof, conduit post |
| `house_hall` | Hall | 2 | 1,500,000 | 8 x 7 | 4.5 | stable bay, bell tower, gold finial, herb racks |

`HouseData` carries `cost`, `footprint`, `wall_height`, `door_width`,
`roof_pitch`, colors, `icon_path`, `model_path` and `features`. The tiers climb
in cost and wall height; `test_house_catalog` enforces the ladder. An unknown
tier does not crash: the service charges the fallback `HOUSE_COST` (750,000)
and builds the built-in cottage geometry, while stamping the requested tier
id. `build_house` stamps `plot.house_id` with the node name and
`plot.house_tier` with the data id.

`model_path` is currently blank on all three tiers. The procedural builder is
the real renderer; authored meshes are a seam, not a used path. `features` is
authored and checked by the catalog receipt, but the geometry builder does not
consume it.

## Placement access

`game/core/schemas/placement_access.gd` is the one ownership-scope vocabulary
shared by guards, ankhs, furnishings and future guild/faction halls:

| Scope | Who passes |
|---|---|
| `WORLD` | Everyone, except `deny_ids` |
| `PERSONAL` | Owner and `allowed_ids` |
| `GUILD` | Owner, allow list and same `guild_id` |
| `FACTION` | Owner, allow list and same `faction_id` |

`deny_ids` beats every scope, including `WORLD`; the owner always passes
before the scope check. Builders exist for `personal`, `guild`, `faction` and
`world`.

The current housing build is narrower than the vocabulary:

- House guards and personal ankhs are stamped `PERSONAL` with the buyer.
- A house structure itself has no access gate. Plot purchase does not create
  a `PlacementAccess`; entering the doorway is not permission-checked.
- Guild and faction scopes have builders and tests but no housing caller. A
  guild hall would need a plot owner kind, a guild access stamp and a
  permission path before the vocabulary becomes a real guild-house feature.

Round 109 adds the house door gate: `can_enter_house` passes the owner and any
non-owner on the plot's own visitor list (the list `visit_plot` / `/plotinfo`
writes), and refuses everyone else `not_on_list` with a sentence. The chain of
house access enforcement is closed for the plot door; guard/ankh placement
access is unchanged.

## Guards and ankhs

A house guard is a `GuardData`-driven NPC/enemy hybrid. `house_guard`
sets `PERSONAL` duty, the owner and allow list. `place_house_guard` attaches a
live `GuardAI`, posts it at the plot center, registers it with `EntityService`
and records `plot.guard_id`. The guard is friendly to the owner and allow
list; trespassers are valid targets and the guard keeps a permanent grudge
until an admin pardon. One guard per plot; dismissal clears the slot and does
not refund the 250,000 gold.

A personal ankh is created from `game/core/schemas/ankh.gd` with
`AnkhType.PERSONAL`, `PlacementAccess.personal(owner)` and the plot's zone.
`plot.ankh_id` records it. Binding sets `player.respawn_ankh_id` and the health
component's bind position, so `RespawnService` can offer the ankh respawn
mode. One ankh per plot; the 100,000 gold is not refunded on removal (there is
no removal command for the ankh yet). The ankh node sits at the plot centre:
its node-local position is zero and `_spawn_at` applies the centre once
(before T104-SYN-5NR9H the ankh was double-offset by the world centre).

Both the guard and the ankh persist on the deed (`guard: {id, name}` and
`ankh: {id}`) and are rebuilt on restart with the same ids, names and access
scope; the restored guard is re-registered with `EntityService`, and
`/dismissguard` after a restart frees the restored guard, clears the deed slot
and allows a new guard to be placed.

## Stations and furniture

`data/furnishings/` has eleven placeable item resources. The station law only
accepts functional ones:

| `provides_function` | Station |
|---|---|
| `blacksmith` | Iron Anvil / Coal Forge repair station |
| `crafting_forge` | Coal Forge |
| `crafting_workbench` | Oak Workbench |
| `crafting_alchemy` | Brew Cauldron |

`place_station` consumes one item from the player's bag, builds a pedestal
node in the `placed_stations` group, stamps the plot's `stations[function]`
(`furnishing_id`, `node_id`, `slot`) and exposes it through
`resolve_nearby_station`. `remove_station` frees the node, refunds the item and
saves the deed. Each placed station rides on the deed and is rebuilt at its
yard seat after a restart; the stored node id is kept, so `remove_station`
still finds the restored node. This is the functional-station arm of the
crafting law; the interaction opens the same `CraftingService.craft` gate an
NPC bench uses.

Decorative Hearth Kit items (`furn_fireplace_stone`, `furn_wooden_chair`,
`furn_plank_bed`, `furn_bookshelf`, `furn_potted_megaseed`,
`furn_coat_rack`, `furn_lantern_post`) are placeable since round 109 through
the separate decorative path: `place_furnishing`, `move_furnishing` and
`take_furnishing` accept any placeable item whose `provides_function` is not a
craft/repair station (`is_decorative_furnishing`), seat a box node (item's
`furnishing_size` and `color`) as a child of the interior root in group
`placed_furnishings`, and keep the layout on the deed. Refusals name
`not_decorative` for station items, `out_of_bounds` for a spot outside the
room's clear floor, and `no_house` when no house stands yet.

`FurnishingData.maintenance_cost` and `Item.maintenance_cost` still have no
reader. Upkeep is charged instead per plot from data: each deed carries
`upkeep_paid_until` (round 108), started at purchase for one period of
`upkeep_period_hours` (168 h) and extended by `pay_upkeep` for the plot's own
`upkeep_gold` (25 / 40 / 60 in the catalog). While an upkeep is due,
`build_house` refuses `upkeep_due`.

## Persistence and authority

The **deed** persists under `housing:owned`: owner, price, zone, purchase time,
`upkeep_paid_until` (round 108), `house_tier` and the `furnishings` layout
array (`[{uid, furnishing_id, x, z}]`) since round 109, and since
T104-SYN-5NR9H the placed `stations` dictionary (`function -> {furnishing_id,
node_id, slot}`), `guard` (`{id, name}`) and `ankh` (`{id}`). The visitor list
persists under `housing:visitors`. A restarted service reads the deed at
catalog registration, and `_restore_built_plots` rebuilds the house node, its
front `HouseDoor`, the interior room, every furnishing node at its stored
spot, every station node at its yard seat, the house guard and the personal
ankh. Every mutation that changes the built state writes the deed through
`_persist_layout`.

A **scene-registered plot** (such as `plot_haven_1`) reads the same deed at
`register_plot`: owner, `house_tier`, furnishings, stations, guard and ankh are
stamped onto the plot record, and its built state is restored once the
service is in the tree.

Still runtime-only: the interior tracking (`_inside`, which player is inside
which room) and the account-level home bind survive only as far as the player
/ `RespawnService` state persists. There is still no storage chest, teleport
home or guild house.

## Ownership policy (T127-SYN-1RD7A)

The deed carries `deed_id` (default: the plot id; plots that share a `deed_id`
form one multi-plot deed), `for_sale`, `sale_price` and `building_offset`
(`{x, y, z}` in plot space). Every ownership action acts on the WHOLE deed:

- **Sale.** `list_plot_for_sale(player, plot_id, price)` lets the owner name a
  price (1..1,000,000 gold); `unlist_plot` clears it. `buy_listed_plot(buyer,
  plot_id)` validates the buyer's purse first, then debits the buyer and credits
  the seller in one step and moves every record in the deed group (owner,
  house, furnishings, stations, guard, ankh, upkeep window) to the buyer. Live
  guard and ankh access scopes are re-stamped to the buyer, the door visitor
  list is cleared, and the plot is taken off the sale board. A refusal
  (`self_sale`, `not_for_sale`, `not_owner`, `insufficient_gold`,
  `seller_unavailable`, `transfer_failed`) moves no gold and writes no deed.
- **Relocate.** `relocate_building(player, plot_id, offset)` moves the house on
  the owner's plot to a new plot-space seat within the plot radius, stores
  `building_offset` on every record of the deed, and re-seats the live house.
  A non-owner is refused `not_owner`; that refusal is the "someone else's
  building" case.
- **Demolish.** `demolish_plot(player, plot_id)` destroys a single-plot deed;
  when the deed covers more than one plot it refuses `partial_deed` and leaves
  everything intact. `demolish_deed(player, deed_id)` destroys the whole deed
  (every plot, house, furnishing, station, guard and ankh) and resets each plot
  to unowned. There is no gold refund for razed objects.
- **Receipts.** Every success and every refusal writes one record to
  `housing:receipts` (capped at 200): `{id, kind, ok, reason, sentence, at,
  plot_id, deed_id, actor_id, counterparty_id, seller_id, buyer_id, price,
  moved, ...}`. `receipts_for(player_id)` returns every receipt the player is a
  party to (actor, counterparty, seller or buyer); `get_receipt(id)` and
  `format_receipt(receipt)` read one; `/housereceipt` and the panel's Last
  receipt button show them. The housing panel adds Sell (price modal), Unlist,
  Buy deed, Demolish (confirmation modal) and the Transfer receipt modal.

## Receipts

- `game/tests/test_house_catalog.gd` (in `DEFAULT_SET`): house identity,
  filename==id, icon resolution, tier cost/height ladder, structural features,
  Hearth Kit data resolution, and `build_house` charging the tier cost and
  stamping `house_tier` (including the unknown-tier fallback).
- `game/tests/test_globe_gates_guards.gd` (in `DEFAULT_SET`): the demo
  `plot_haven_1` is registered on the globe in `zone_village_center` with a
  positive price.
- `game/tests/test_placement_system.gd` (not in `DEFAULT_SET`): plot
  registration/lookup, purchase gold and one-plot-per-player, non-owner
  denial, exact guard/ankh costs, guard ownership, ankh scope stamping and
  GuardAI personal targeting.
- `game/tests/test_guard_system.gd` (not in `DEFAULT_SET`): guard data
  factories, per-player hostility, watch-group sharing, permanent grudges,
  faction hostility and entity defaults.

- `game/tests/test_housing_door_furnishings.gd` (round 109): the front and
  exit `HouseDoor` nodes, entering the interior's own planar space and leaving
  back to the outside spot, the owner/visitor lock and its refusal reasons
  (`not_on_list`, `unowned`, `no_house`, `unknown_plot`), decorative
  place/move/take with bag and layout checks, the chat verbs, the deed's
  `house_tier` + `furnishings` under `housing:owned`, and a restarted service
  rebuilding the house, door, interior and furnishing nodes.

- `game/tests/test_housing_persistence.gd` (T104-SYN-5NR9H, 17 checks):
  stations, guard and ankh written to the deed under `housing:owned`; the ankh
  seated at the plot centre; a restarted service rebuilding both station
  nodes at their yard seats, the guard (same id/name/owner scope, registered)
  and the ankh (same id/zone/owner scope); `remove_station` and
  `/dismissguard` against restored objects; re-placing a freed guard slot; and
  a scene-registered plot reading its persisted owner on a fresh service.
- `game/tests/test_housing_ownership.gd` (T127-SYN-1RD7A): a sale that moves
  gold and the whole deed together with a transfer receipt both parties can
  read, a sale refused for lack of gold (and self-sale / not-owner /
  not-listed refusals) leaving gold, deed and stored things unchanged, a
  one-plot demolish of a two-plot deed refused, a relocate refused for someone
  else's building, a relocation stored and restored, and a restart that shows
  the new owner, stored objects and receipt.
- `game/tests/test_chat_route_coverage.gd` (T104-SYN-5NR9H, 8 checks): every
  `HousingService.handle_housing_command` arm has a `ChatService` housing route
  to the same command (a bijection), the Commands table in this document
  matches those routes, and the four market chat verbs route to handlers that
  call `MarketService.place_offer`, `offers_for`, `withdraw_offer` and
  `accept_offer`.

There is no receipt for teleport home, storage, guild houses or relocation.
Those are not shipped.

## Known gaps

- **Plot catalog and deed persistence are CLOSED (rounds 103 and 108).**
  Authored plots live in `data/balance/housing_catalog.tres`; deeds persist
  under `housing:owned` (with `upkeep_paid_until`); visitors persist under
  `housing:visitors`; the panel exists (`housing_ui.gd`). The demo scene plot
  (`plot_haven_1`) is still a scene registration.
- **Upkeep charge and visitor list are CLOSED (round 108).**
  `test_housing_gaps.gd` is the receipt.
- **Plot door, decorative furnishings and house access enforcement are CLOSED
  (round 109, T100-SYN-T2B8J).** `test_housing_door_furnishings.gd` is the
  receipt.
- **Placed-object durability is CLOSED (T104-SYN-5NR9H).** Placed stations,
  the house guard and the personal ankh are stored on the deed and restored on
  restart; scene-registered plots read their deed at `register_plot`. The
  personal ankh double-offset bug is fixed. `test_housing_persistence.gd` is
  the receipt.
- No interior/exterior customization, no storage chest, no teleport-home
  command and no guild house.
- **Ownership policy is CLOSED (T127-SYN-1RD7A).** Sale, relocation and
  demolition act on the whole durable deed with clean refusals and durable
  receipts. `test_housing_ownership.gd` is the receipt. One plot per player and
  one house per plot remain the rules for a fresh purchase; a player who buys
  another player's listed deed holds that deed as a second deed (or a
  multi-plot deed when it covers several plots). Abandonment has no command.
- `prd.md` sec. 8 lists four house types (small/medium/large/mansion) and
  several P1 features that do not exist; the data has three tiers
  (Claim/Cottage/Hall) and the service has the narrower surface above.
- House tier `features` and `model_path` are authored but unread; do not treat
  them as mechanics.
- `prd-monetization.md` sec. 19's deed move, clock door, hallmark and
  chartered homestead are a designed overlay, not current behavior. This
  document is the base they must build on.

## Natural next steps (sequence, not design)

Housing is not being designed further here. If the next implementer picks it
up, this is the dependency order the current service implies; each step still
needs the product decision listed under Open decisions.

1. **Give plots a durable identity (closed for catalog plots, round 103).**
   Authored plots live in `data/balance/housing_catalog.tres`; the demo scene
   plot `plot_haven_1` is still a scene registration and reads its deed at
   `register_plot`.
2. **Persist the plot record (closed, T104-SYN-5NR9H).** Owner, house tier,
   furnishings, stations, guard and ankh are stored through the adapter layer
   and restored on registration. A restart does not duplicate or erase a
   plot. Do not put plot ownership on `TerritoryData`.
3. **Decide the door law.** Either enforce `PlacementAccess` on the house
   structure or explicitly make plot ownership the only entry rule. Do this
   before interiors, guild halls or shared furnishings are added.
4. **Expose the stable surface.** Chat commands work today; add a housing
   panel or command help only after the plot record and access rule are
   settled. A UI on top of a session-only plot would hide the persistence gap.
5. **Resolve the decorative-furniture promise.** Either add a general
   placement path for the Hearth Kit items or remove the claim that they are
   placeable. Functional stations remain a separate arm.
6. **Then take ownership policy.** Sale, relocation, abandonment, demolition,
   refunds and guild halls are one ownership-policy pass, not drive-by edits
   to the plot service.

Keep `HousingService` the single housing authority while doing this. The
service is now durable on a narrow surface; the next step is ownership policy,
not a broad rewrite.

## Open decisions

1. Define a persistent plot record and a durable house/guard/ankh/station
   overlay. Decide whether the plot catalog is authored data or scene-owned.
2. Decide whether the house structure uses `PlacementAccess` for entry, or
   whether plot ownership alone is the door law.
3. Add a general furniture path or delete the Hearth Kit promise. Functional
   stations are not furniture.
4. Decide the guild-hall shape: guild-owned plot, guild access stamp, rank
   gate, and what happens to placed objects when the guild disbands.
5. Decide relocation/sale/abandonment and the refund rules before charging
   more gold for a homestead.
6. Keep housing out of territory claims. If a future guild hall needs
   territory-scale ownership, link it through a separate record, not by
   overloading `TerritoryData`.
