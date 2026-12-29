# T127-SYN-1RD7A -- experiences lane round 2: housing ownership policy on the durable deed

Task key: `T127-SYN-1RD7A` (`task_ids.py next --lane SYN --offline`; absent
from `cairn` at `993a26f5`). Branch cut from `cairn` at `993a26f5` (world
round 9, PR #428). The deed was already durable under `housing:owned`; this
round makes sale, relocation and demolition real on that deed.

## What was not real before

- A plot had no sale state. An owner could not name a price, and another
  player could not buy an owned plot. `buy_plot` refused every owned plot
  (`already_owned`), so a deed could never change hands.
- A player could not demolish a deed or move a building. Nothing described
  what happens to the house, station, furnishing, guard or ankh on a transfer
  or a teardown.
- There was no receipt for a property action, so neither party could read
  what moved, for how much, or why an action was refused.
- The guard and ankh access scopes were stamped at placement only; a new
  owner would not have received them.

## What is real now

- **Whole-deed model.** Each deed record carries `deed_id` (default: the plot
  id; plots sharing a `deed_id` form one multi-plot deed), `for_sale`,
  `sale_price` and `building_offset` (`{x, y, z}` in plot space). Every
  policy action reads the whole deed group.
- **Sale.** `list_plot_for_sale(player, plot_id, price)` lets the owner name
  a price (1..1,000,000 gold); `unlist_plot` clears it. `buy_listed_plot`
  validates the buyer's purse and the seller's purse first, then debits the
  buyer and credits the seller in one step and moves every record in the deed
  group (owner, house tier, furnishings, stations, guard, ankh, upkeep
  window). Live guard and ankh access scopes are re-stamped to the buyer and
  the plot's visitor list is cleared. Refusals: `self_sale`, `not_owner`,
  `not_for_sale`, `insufficient_gold`, `invalid_price`, `seller_unavailable`,
  `transfer_failed`. Gold uses the body's purse when the body carries one
  (the test / live-body path) or `InventoryService.get_gold/modify_gold` (the
  one purse) when it does not.
- **Relocate.** `relocate_building(player, plot_id, offset)` moves the owner's
  house to a plot-space seat within the plot radius, re-seats the live house
  and stores `building_offset` on every record of the deed. A non-owner is
  refused `not_owner` (the "someone else's building" case); an out-of-range
  seat is refused `invalid_spot`.
- **Demolish.** `demolish_plot(player, plot_id)` destroys a single-plot deed.
  When the deed covers more than one plot it refuses `partial_deed` and leaves
  both plots, the house and gold untouched. `demolish_deed(player, deed_id)`
  destroys the whole deed (every plot, house, furnishing, station, guard and
  ankh) and resets each plot to unowned. There is no gold refund for razed
  objects.
- **Receipts.** Every success and every refusal writes one durable record to
  `housing:receipts` (cap 200): `{id, kind, ok, reason, sentence, at, plot_id,
  deed_id, actor_id, counterparty_id, seller_id, buyer_id, price, moved}`.
  `receipts_for(player_id)` returns every receipt a player is a party to;
  `get_receipt(id)` and `format_receipt(receipt)` read one. A refusal
  validates before touching gold, deed or stored objects, so nothing moves
  when an action is refused.
- **Chat and panel.** New commands `/sellplot <gold>`, `/unlistplot`,
  `/buydeed <plot_id>`, `/demolish`, `/relocate <x> <z>`, `/housereceipt [n]`
  (routed in `ChatService`, documented in `labs/prd-housing.md`). The housing
  panel adds Sell (price modal), Unlist, Buy deed, Demolish (confirmation
  modal), a Transfer/Demolish/Housing receipt modal and a Last receipt button.
  `InteractionModal.show_modal/show_content` gained an optional
  `input_placeholder` so the sale field reads "Price in gold".

## Receipt test

`game/tests/test_housing_ownership.gd` (`[economy]`, 25 checks, 0 failed):

- **A** builds a dressed deed: `house_cottage`, an anvil station, a bed
  furnishing, a house guard and a personal ankh.
- **B** lists the deed at 1234 gold and checks four refusals (self-sale,
  listing a deed you do not own, short purse, buying an unlisted deed). Each
  refusal leaves the deed snapshot and both purses unchanged and writes a
  receipt with its code.
- **C** sells to a buyer: buyer 5000 -> 3766, seller 897500 -> 898734 (no gold
  minted), the whole deed moves (owner, house, furnishing, station, guard,
  ankh), live guard/ankh access follows the buyer, and one transfer receipt is
  readable by seller and buyer and names gold and every moved thing.
- **D** refuses a-relocate for a non-owner (house does not move) and an
  out-of-range seat; the owner then moves the house to (2, 2) and the deed
  stores the seat.
- **E** starts a fresh service on the same store: new owner, house tier,
  furnishing, station, guard (buyer scope), ankh, relocated house seat and the
  transfer receipt (both parties) all come back.
- **F** sets up a two-plot deed and checks that demolishing one plot is
  refused `partial_deed` (both plots, house and gold stay), then demolishing
  the whole deed removes both plots and writes one demolish receipt.

## Frames viewed (1280x720, Xvfb + lavapipe Vulkan)

A temporary probe drove the real `HousingUI` over a real `HousingService`
(the probe was deleted after the frames were viewed):

1. **Sale panel for an owned plot** (`sale_panel.png`): modal over the Housing
   board, title "Sell Hearthstone Meadow", the sentence "Name a price in gold.
   The buyer pays you in one step, and the whole deed moves: every plot, the
   house, furnishings, stations, guard and ankh.", a focused price field
   showing 1800, Cancel and a green "List for sale" button. Confirming listed
   the deed at 1800 gold and the status line read "Hearthstone Meadow is up
   for sale at 1800 gold."
2. **Completed transfer receipt** (`transfer_receipt.png`): modal titled
   "Transfer receipt" with "Done (sale)", "Sold Hearthstone Meadow to Tomas
   Buyer for 1800 gold; the whole deed moved.", "Receipt #2 at 1700000000",
   "Seller: frame_seller | Buyer: frame_buyer | Price: 1800 gold", "Moved:
   1 plot(s), house: house_cottage" and a single green "Close" door. The first
   frame showed a redundant Cancel beside Close; the receipt modal now uses
   `show_content` with no Cancel and the frame was re-shot and viewed.
3. **Demolish confirmation** (`demolish_confirmation.png`): modal titled
   "Demolish Hearthstone Meadow?" with "This destroys the whole deed. The
   plot, house, furnishings, stations, house guard and ankh are removed. This
   cannot be undone.", a Ghost Cancel and a red DangerButton "Demolish"; the
   owned row behind it shows Sell and Demolish and the Last receipt button.
   Closing the modal left the deed with the buyer.

## Gates

- import rc=0 (0 script/parse errors); smoke 25/0.
- Housing focused batch 8/8: `test_housing_plot`, `test_housing_persistence`,
  `test_housing_gaps`, `test_housing_door_furnishings`,
  `test_housing_mount_pass12`, `test_housing_ownership`,
  `test_chat_route_coverage`, `test_house_catalog`.
- Guild / economy / graph / notification-chat batch 12/12:
  `test_guild_durability`, `test_guild_roster`, `test_guild_panel`,
  `test_guild_online_notify`, `test_economy_wallet_rows`,
  `test_economy_vault_refusal`, `test_vault_balance`,
  `test_data_graph_receipt`, `test_data_graph_walker`,
  `test_notification_settings`, `test_notification_center`,
  `test_chat_settings`, `test_interaction_modal` 35/0. No mail service or
  test exists in the tree yet (see round 3 below); the notification/chat
  tests stand in that area. CI g1 first failed `test_interaction_modal`
  because the new placeholder label uppercased every word (field name read
  "Player Name" instead of "Player name"); only the first letter is
  uppercased now and it passes.
- `--lint-sets`, `check_docs_links.py`, `task_ids.py check`, `sync:data`,
  `check:data`, tresridge lint and graph check: results in the TASKS.md
  section and the final summary.

## What round 3 should be

**Durable player mail with parcels and COD** (the open market gap noted in
TASKS): a named durable mailbox store, one send door with clean refusals,
gold-on-delivery settled through the one purse, whole-send receipt, and a
mail panel with send/claim frames. It pairs naturally with this round's
receipt pattern and closes the last economy surface with no durable home.
Housing storage chests and guild halls come after that.
