### Added

- **Market panel bid controls (T104-SYN-PB802).** A listing row in the market
  panel now shows its offers without a chat verb: an offer summary ("No offers
  yet." / "1 offer, top 40 g" / "2 offers, top 70 g"), the offers highest
  first (`(you)` marks your own), a gold stepper floored at listing price + 1,
  an **Offer** button, and a **Withdraw** button (disabled with the reason
  "You have no offer on this listing." until you have bid). The seller's **Your
  listings** section carries an **Accept** button per offer; pressing it calls
  `MarketService.accept_offer`. An own listing in **For sale** shows the offers
  but no bid controls. Node names: `ListingEntry_<id>`, `MineEntry_<id>`,
  `OfferSummary_<id>`, `OfferStepper_<id>`, `Offer_<id>`, `Withdraw_<id>`,
  `OfferList_<id>`, `BidRow_<post_id>_<bidder_id>`, `Accept_<post_id>_<bidder_id>`.
  The status line shows the service's own sentence. Receipt:
  `game/tests/test_market_panel_bids.gd` (24/24, registered in
  `scripts/testsets.conf`).
- **AgentDriver `spawn_agent` verb (T104-SYN-PB802).** Dev/staging seam: spawns
  a second real player body through `/root/AgentBodyService.spawn` for
  two-player checks (stranger at the door, agent bidder); `handle` names the new
  body and is owned by the verb, not read as a principal. Receipts:
  `test_agent_driver.gd` 128/0 (handle/principal split) and the live browser
  stranger-door check.

### Changed

- **Housing plots re-seat on the live globe frame (T104-SYN-PB802).** Authored
  catalog plots are read at autoload boot before the globe exists; they sat
  20 km from the hero after the floating-origin shift. `HousingService.bind_planet_frame`
  (called by `GlobeWorld.surface_global_for_dir` / `_sync_housing_planet_frame`
  at housing boot and on every rebase) re-seats every plot on the live walk
  surface and rebuilds stale pre-globe restored houses once. Housing interiors
  and placed nodes parent under `world_root_main`; the interior lifts 400 m
  along the plot frame's own +Y (`interior_origin` reads `_plot_frame`).
  `test_globe_gates_guards` grew to 70 checks (0 failed).
- **House interior camera and light (T104-SYN-PB802).** The browser frame showed
  the room shell from outside: the globe walk seat (4.5 m back, 2.2 m up) sat
  behind the 3.6 m room wall and above its 2.0 m roof, the heading carried in
  from outside pointed the view at the village, the exit door panel covered the
  doorway and the night interior was black. Now `HousingService.interior_view`
  reports the room box and `clamp_house_camera` keeps the camera inside the room
  (or just outside the open front doorway while in the doorway lane);
  `GlobePlayer._frame_house_camera` applies it and restores the walk seat on
  leave; entering resets `look_yaw` / `look_pitch` to face into the room; the
  exit door is tucked open at 115 degrees (front door stays ajar at 72); the
  interior carries a warm ceiling `InteriorLamp`. Receipt:
  `test_housing_door_furnishings.gd` 51/0.

### Fixed

- **No world-zone banner inside a house interior (T104-SYN-PB802).** The room
  sits 400 m off the plot and landed inside other zones' discs ("Entered: Dark
  Highlands" fired on entry). `ZoneManager.check_seamless_transition` now
  returns null while the body stands in a house interior. Receipt:
  `test_globe_gates_guards.gd` housing leg (enter/leave through the real gate,
  `_in_house_interior` true, seamless transition null).
- **The enter sentence names the house (T104-SYN-PB802).** A scene plot with an
  empty display name said "You step inside ." on the live client; it now reads
  "You step inside your house." (owner) or "You step inside the house." (listed
  visitor); an authored plot uses its display name ("You step inside
  Hearthstone Meadow."). Receipt: `test_housing_door_furnishings.gd`.

### Notes

- Checked in the browser (local web serve, agent door, 1024x768 frames in
  `artifacts/lookover/`): enter and leave a house (toast text, prompt, position,
  no zone banner), place and move a wooden chair (both positions visible inside
  the lit room), the door refused to a spawned stranger ("The door is locked to
  you: only the owner and visitors on the list may enter..."), a market listing
  posted from the panel, a stranger's 40 gold offer, and the seller accepting
  that offer from the panel ("Accepted Hero's offer of 40 gold for Brass
  Fitting.", "Market proceeds waiting: 40 gold.", offer list empty after).
- Not checked in the browser: the buyer-side **Offer** / **Withdraw** buttons
  were not pressed on a second player's listing, because one browser client has
  one HUD/player and agent bodies have no panel UI; that path is covered by
  `test_market_panel_bids.gd` (24/24). The catalog plot `plot_hearthstone_meadow`
  overlaps the demo plot `plot_haven_1` disc once both sit on the live surface
  (buying near spawn can pick the catalog plot); not changed in this round.
