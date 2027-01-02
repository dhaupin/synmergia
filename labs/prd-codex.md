# Synmergia — The Codex: Full Data Viewer & Community Balance PRD

> **Status:** ACTIVE — the generic viewer ships; the community/balance surface is DESIGN.
> Status checked 2026-11-17.
> **Target Engine:** Godot 4.7.2
> **Author:** Web Architecture Team
> **Purpose:** Specify the public Codex as an unfiltered, machine-honest view of every
> `.tres` file the game ships, and the community-balance loop it exists to serve.

---

## 1. Thesis

Synmergia is open source. Every `.tres` file in `game/data/` is shipped content, and
players are entitled to see all of it — not a curated subset we decided was
presentable.

There is a second, harder reason. **We cannot balance this game as efficiently as the
players can.** A community of thousands running the numbers on `combat_balance.tres`
will find the degenerate build, the runaway curve, the stat that never pays off —
faster than any internal playtest. But only if the numbers are *visible*. The Codex
exists to hand players the evidence: the exact constant, the exact file, the exact
line. That turns "this feels off" into a legitimate, reproducible balance issue.

**The Codex is not a marketing page. It is the data layer of an open-source game, made
public.** Two laws follow:

1. **Nothing skipped.** Every `.tres` under `game/data/` appears. No category
   allowlist, no curated field list, no "we'll add that later."
2. **No hand-copied truth.** Every label, enum rung and count is derived from the
   source at build time. A value that is retyped in TypeScript is a value that will
   one day be wrong.

---

## 2. What Shipped (2026-11-17)

### 2.1 Producer — `scripts/sync_godot_data.ts`

- **Category discovery is a filesystem walk.** Every directory under `game/data/`
  holding at least one `.tres` becomes a payload key. Previously a hardcoded array of
  37 names silently excluded 19 populated directories (119 files): `balance`,
  `calibration`, `spawn_tables`, `hitbox_profiles`, `movement_profiles`,
  `npc_offerings`, `roots`, `targets`, `landmarks`, and more. Adding a directory now
  requires no code change.
- **`GodotDataPayload` is an open index signature**, so the type cannot reintroduce a
  field allowlist.
- **Keys are collision-proof.** Id-less resources key by their path within the
  category (`roots/world/environment`), and a duplicate key can never overwrite a
  sibling. Four `roots/*/environment.tres` files previously collapsed to one.
- **Canonical enum vocabulary** is read from `game/core/schemas/*.gd` (`enum` blocks +
  `@export var f: EnumType`) and emitted as `payload.vocab`. Ambiguous field names
  (`kind`, `category`, `source`) resolve per-class, never globally.

### 2.2 Consumer — `src/lib/codex.ts`, `src/pages/CodexPage.tsx`

- One entry per source file, every authored field, engine enum labels for enum-typed
  values, arrays/dicts as collapsible lists/maps, colours as swatches.
- Entry ids are namespaced by category (`balance:combat_balance`), so the all-category
  list has no React-key or selection collisions.
- **Related panel.** Every entry shows declared outgoing links and reverse links
  (what points here), grouped by relation family and direction, each a link to the
  target Codex entry. It reads the declaration embedded as `graph` in
  `godot_data.json` from `game/data/relations.json` and walks the records' own
  authored fields, so a new family or edge appears with no hand list. A record with
  no edges says "No declared links to or from this record." instead of an empty box.
- **Data graph page (`/codex/graph`).** Reads the same embedded `graph` declaration
  and shows family record/edge counts, orphan records (with targeted-family ones
  marked "check first" unless declared leaves with a reason), dangling references
  with their baselines, and the totals. Edge counts include the path-valued
  `model_path` edges in `pathEdges`; the tresridge lint walks the same records plus
  those path edges. "Data graph" links from the Codex header.

### 2.3 Guard — `scripts/verify_codex.mjs`

Gated into `npm run build`. Eleven checks, including the load-bearing one:

- **`nothing skipped: every game/data/**/*.tres is in the payload`** — walks the tree
  and asserts each file reached the payload. Verified to fail on the exact bug class
  it guards (drop `balance` → 10 missing, red).
- Enum fidelity: `ResourceType` is the engine ladder; every class `resource_type` is in
  range; `focal_stat_1/2` present.

### 2.4 Current coverage

**55 categories, 1097 entries** — the full tree. `combat_balance.tres` alone exposes
36 tuning constants (hit/dodge/parry/block curves, armour curve, level-power band,
regen rates).

---

## 3. Balance Surface (the point of the exercise)

The balance files are the highest-value Codex content and should be the most
legible. Today they render as a flat field list, which is honest but not yet
*usable* for a balance argument.

**Design goals:**

- **Grouped, not flat.** `combat_balance.tres` should read as
  *Avoidance* (hit/dodge/parry/block), *Mitigation* (armour curve, cap),
  *Scaling* (level power), *Regeneration* — not 36 unordered rows.
- **Stable deep links.** Every field needs a permalink
  (`/codex/balance/combat_balance#dodge_cap`) so a player can cite one constant in an
  issue. This is the whole evidence chain.
- **Diff view.** "What changed between two game versions" for a given file. Balance
  complaints are almost always about a *change*; surfacing the diff is the strongest
  possible evidence.
- **Raw + rendered.** Show the number as authored, with any derived display
  (percentage, per-level) alongside — never instead.

---

## 4. Community Loop (DESIGN)

The Codex is the input to a feedback pipeline. Target shape:

1. **See** — a player finds a constant in the Codex.
2. **Cite** — a stable permalink, with file path and value, copied into an issue.
3. **Propose** — a structured balance-issue template pre-filled with the file, field
   and current value, plus the player's proposed value and rationale.
4. **Discuss** — balance issues are first-class, labelled, and public.
5. **Ship** — an accepted change edits the `.tres`; the next sync and Codex deploy
   close the loop automatically, and the diff view shows what moved.

**Principle:** the pipeline must never require a maintainer to transcribe a number by
hand. Every step reads the same `.tres` source of truth.

---

## 5. Next Steps

### P0 — correctness (parked, must land before promotion)
- [ ] **Audit `roots/` id semantics.** All 17 files are id-less; the path-based key is
      a display workaround. Decide whether roots should carry authored ids, or whether
      the path key is canonical. Affects any future root editor.
- [ ] **Re-check the alias injection.** `sync_godot_data.ts` injects bare
      base-archetype class aliases (`warrior` ← `human_warrior`). This inflates
      `counts.classes` to 39 from 21 authored files (18 playable + 3 GM), and
      read that number as "playable classes". Either mark the alias explicitly
      (`_aliasOf`) or exclude it from counts. Decide with the gamestruct lane.
- [ ] **Verify the 8 cross-category id collisions are genuinely distinct content**,
      not a data-authoring error (e.g. `first_blood`, `explorer`, `trader` appearing in
      two categories).

### P1 — balance usability
- [ ] Field grouping for balance schemas (Section 3).
- [ ] Stable per-field permalinks.
- [ ] Codex-aware balance-issue template.

### P2 — community surface
- [ ] Version-to-version diff view.
- [ ] "Raw" export (`/codex.json`) so the community can analyse the tree offline.
- [ ] Cross-link Codex entries to the systems that consume them (`labs/prd-combat.md`,
      `labs/prd-economy.md`).

### Housekeeping
- [ ] Update `labs/README.md` index to list this doc.
- [ ] `src/components/admin/AdminDashboardView.tsx` still reads `godotData.classes` and
      `godotData.weapons` by name; confirm it benefits from (or is unaffected by) the
      open payload.

---

## 6. Change Log

| Date | Author | Summary |
|------|--------|---------|
| 2026-11-17 | Web Architecture Team | Initial creation. Codex became a generic `.tres` viewer; category discovery moved to a filesystem walk (37 → 55 categories, 978 → 1097 entries); canonical enum vocabulary read from `.gd` schemas; `verify_codex.mjs` guard added to the build. Balance/community surface specified as DESIGN. |
| 2026-12-29 | Web Architecture Team | T118-SYN-GZ67R: every entry gained a graph-driven Related panel (outgoing + reverse links grouped by family, plain empty state for a leaf). `sync_godot_data.ts` embeds `relations.json` as `graph` and reads the generated `codexCategory` table. Receipt: `scripts/test_codex_graph.mjs`. |
| 2026-12-29 | Web Architecture Team | T121-SYN-61SP5: added `/codex/graph` public data-graph report from the embedded declaration (family counts, orphans with plain "check first" flag, dangling refs with baselines, totals); fixed the `.tres` sync parser to keep nested multiline arrays/dicts whole; baseline §2 family/prefix table is generated and gated with §4. |
| 2026-12-29 | Web Architecture Team | T122-SYN-C1BS5: Codex reads `pathEdges` (`model_path` -> `models` by path stem) and declared `leaves` (reasons shown on `/codex/graph`, leaves not marked check-first); link counts updated; receipt 11/0. |
| 2026-12-29 | Web Architecture Team | T124-SYN-TSB5Y: `/codex/graph` now derives 147 orphans / 2 check-first / 55 leaves from the regenerated declaration (new `achievements.required_achievements` and `world_content.structures.target_world` edges, 35 new leaf reasons); receipt 11/0. |
| 2026-12-29 | Web Architecture Team | Round 7 dead-content wiring/cuts (T135-SYN-XCNH1): `/codex/graph` derives 130 orphans / 0 check-first / 41 leaves / 11 baselined dangling from the regenerated declaration; wired status effects and bare-id title sinks now resolve as real Related links; receipt 14/0. |
| 2026-12-29 | Web Architecture Team | Round 8 baseline cleanup and config tranche (T137-SYN-P9ZRD): `/codex/graph` derives 127 orphans / 0 check-first / 105 leaves / 0 baselined dangling from the regenerated declaration; respawn sink rows and authored skill books now resolve as real Related links, title route labels cut; receipt 14/0. |
| 2026-12-29 | Web Architecture Team | Round 9 finished the orphan tranche (T140-SYN-KX3ND): audited the last 22 non-leaf orphans (5 calibration tiers + 17 roots records), cut 16 test-only/unread records and declared 6 runtime-config leaves. `/codex/graph` derives 58 families / 1443 records / 3597 edges / 111 orphans / 111 leaves / 0 check-first / 0 dangling; receipt 14/0. |
| 2026-12-30 | Web Architecture Team | Round 10 leaf manifest guard (T141-SYN-M8BQZ): added checked-in `game/data/leaf_manifest.json` (104 leaves: path, reader file + symbol, reason, round) and a tree-reading drift guard chained into `check:data`; cut 7 dead leaves. `/codex/graph` derives 58 families / 1436 records / 3597 edges / 104 orphans / 104 leaves / 0 check-first / 0 dangling; receipt 14/0. |
| 2026-12-30 | Web Architecture Team | Round 11 leaf reachability guard (T157-SYN-757ME): `check_leaf_manifest.mjs` now proves every manifest reader file is reachable from runtime boot (`scripts/leaf_reachability.mjs`: 114 autoloads + main scene) and its symbol has a boot-reachable callsite; 104/104 pass; 4 loader leaves wired explicit callsites, world_bench reader re-declared to WorldRegistry.load_worlds. Added `quests.faction_reward -> factions` edge. `/codex/graph` derives 58 families / 1516 records / 4410 edges / 104 orphans / 104 leaves / 0 dangling; receipt 16/0. |
| 2026-12-30 | Web Architecture Team | Round 12 world boards and lore (T159-SYN-T12QY): declared `notice_boards.zone_id -> zones` and `lore_sources.{zone_id,quest_id,npc_id,faction_id}`; 11 notice boards and 11 lore sources added as linked records (not leaves). `/codex/graph` derives 60 families / 1559 records / 5213 edges / 104 orphans / 104 leaves / 0 dangling; `test:codex-graph` 17/0. |
| 2026-12-30 | Web Architecture Team | Round 13 faction consequences (T160-SYN-D313V): declared `npc_offerings.faction_id -> factions` and `reputation_sources.{faction_id,npc_id,item_id,lore_source_id}`; 4 quartermaster NPCs, 4 vendor offerings, 4 dialogue trees, 8 reputation sources, 6 gated quests and 4 lore/faction updates added as linked records (not new leaves; `faction_neutral` leaf removed). `/codex/graph` derives 61 families / 1596 records / 5760 edges / 103 orphans / 103 leaves / 0 dangling; `test:codex-graph` 17/0. |
| 2026-12-31 | Web Architecture Team | Round 14 rival standing and rank-gated places (T161-SYN-EK3E2): added `rival_faction_id` on the four faction records (curated literal: symmetric Human<->Akkan and Synthetic<->Neutral ring) and four rank-2 gateway records (`gate_human_archive`, `gate_akkan_pale_cairn`, `gate_synthetic_frostpine_relay`, `gate_neutral_free_totem`, gateways 15) with `refusal_text`; rank reaction fields on existing quartermaster roots. `/codex/graph` derives 61 families / 1600 records / 5772 edges / 103 orphans / 103 leaves / 0 dangling; `test:codex-graph` 17/0. |
| 2026-12-31 | Web Architecture Team | Round 15 world systems content (T0G06T-SYN-2MQPM): declared `mail_posts.zone_id -> zones`, `quests.title_reward -> titles` (optional) and added `quests` to `titles.unlock_source` targets; 11 mail posts, 3 Nexus Central quests, 1 quest-granted title (`relay_kin`) and a 4th housing catalog plot added as linked records (not leaves). `/codex/graph` derives 62 families / 1615 records / 5894 edges / 103 orphans / 103 leaves / 0 dangling; `test:codex-graph` 17/0. |
| 2026-12-31 | Web Architecture Team | Round 16 swamp biome site (T0G09F-SYN-P6RNN): added the 20th zone, 15th landmark, 28th lore row, 12th notice board, 12th lore source, 12th mail post, 1 NPC, 1 dialogue tree and 3 quests for The Drowned Causeway as linked records (not leaves). `/codex/graph` derives 62 families / 1648 records / 6215 edges / 109 orphans / 109 leaves / 0 dangling; `test:codex-graph` 17/0. Also declared the six glider ModelData rows from the merged glider-art change as leaves (reader `GliderVisual.model_for`; declaration leaves 103 -> 109) and re-pinned the merged data-depth graph totals. |
| 2026-12-31 | Web Architecture Team | Round 29 Emberreach Arch hub (T0G0DB-SYN-XN3YJ): added the 13th notice board, 13th lore source, 13th mail post, 38th NPC, 38th dialogue tree, 3 quests (91 total), a badlands heat law and a badlands-gated harvest row; moved the badlands arch place to two voices (28 beats) and closed Maren's Drowned Causeway link. `/codex/graph` derives 62 families / 1656 records / 6355 edges / 109 orphans / 109 leaves / 0 dangling; `test:codex-graph` 17/0. |
| 2026-12-31 | Web Architecture Team | Round 30 Pale Cairn hub (T0G0F6-SYN-AK5V0): added the 14th notice board, 14th lore source, 14th mail post, 1 NPC, 1 dialogue tree, 3 quests and a tundra cold law; moved The Pale Cairn place to two voices (29 beats). On merged cairn (with `#509` R12 data rows and `#512`): npcs 41, dialogues 41, quests 100. `/codex/graph` derives 62 families / 1688 records / 6808 edges / 109 orphans / 109 leaves / 0 dangling; `test:codex-graph` 17/0. |

