# OPEN ITEMS

- **Core-to-data extraction (2026-11-15):** `game/data/` is the canonical
  content root. Schemas, services and behavior stay in `game/core`; definable
  values, paths, catalogs and assets move to `game/data`. Models are
  `ModelData` records under `game/data/models/`; actors use `model_id` and
  `DataService` resolves the asset. See `data-authoring-baseline.md` sec 0
  and the ordering/leave-alone list in `data-engine-separation.md` (first
  slices: the Fixer's roll board in `data/balance/black_market.tres`, the
  starter kit tables in `data/balance/starter_kits.tres`, the Academy
  prices in `data/balance/academy_balance.tres`, the housing economy in
  `data/balance/housing_balance.tres`, bout rewards in
  `data/balance/bout_rewards.tres`, and agent slot prices in
  `data/balance/agent_slots.tres`).
- **Terrain fold:** CLOSED. `clipmap-fold-survey.md` A1-A4 and B1 are folded
  or removed, with the receipts recorded there; residual "streamer" mentions
  are historical prose, not live work.
- **Retired probe snapshot:** the old root `dev_temp/` lives at
  `labs/archive/agent-probes-2026-10-11/`; its stale `get("streamer")` calls
  are historical, not live work. Current world receipts live in
  `game/tools/diagnostics/receipts/`. The live
  `bench_coldboot_wall.gd` still prints a `STREAMER_MS` label.
- **Terminology:** ~75 prose mentions of "streamer" across game code; fix the
  ones in lines you touch, per `legacy-inventory.md` sec A.
- **Docs round:** SHIPPED on `main`; the portal is live at
  docs.creadev.org/synmergia. The labs index is consolidated and the lore
  STATUS blocks are in place; remaining work is maintenance, not a branch.
- **World-building series:** DONE 2026-11-14. Original plan archived; current
  index + corrected tick/spherical references + explicit REFERENCE banners for
  risks/research. `-arch` and `-tick` remain authoritative.
