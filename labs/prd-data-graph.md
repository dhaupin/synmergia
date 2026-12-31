# Synmergia — The Data Graph: A Formal `.tres` Relation System

> **Status:** ACTIVE — the derivation, loader/lint graph and Codex publication
> have shipped, including the public orphan/dangling report (Step 3).
> Measured against `cairn` @ 2026-12-29 (`5b70edc4`): 1,429 records, 59 families,
> 125 declaration edges + 3 path edges, 55 leaf declarations, 5 baselines.
> (Creation baseline: `staging` @ 2026-11-17, 1097 records, 55 families, 67 schemas.)
> **Author:** Web Architecture Team
> **Purpose:** Replace the current implicit, hand-maintained web of `.tres`
> cross-references with a declared, machine-checkable relation graph — one source
> of truth that the runtime, the lints, the docs and the public Codex all read.
> **Law it obeys:** [`data-authoring-baseline.md`](./data-authoring-baseline.md) §0
> (`game/core/` owns *how*, `game/data/` owns *what*).

---

## 1. The problem, precisely

Synmergia's content is 1097 `.tres` records across 55 families. They reference each
other constantly — a quest names an NPC, a recipe names items, a loot table names a
currency, a gateway names two zones. **None of those relations are declared anywhere.**
They are conventions that exist only in the heads of authors and in the regexes of one
2272-line test.

That produces four concrete costs, all measured:

**1. Every consumer re-derives the same knowledge.** A directory→schema→id mapping is
rebuilt at least three times, in three languages, and the copies have already drifted:

| Copy | Where | State |
|---|---|---|
| Sync allowlist | `scripts/sync_godot_data.ts` | was a 37-name array; **fixed** 2026-11-17 (now a filesystem walk) |
| Loader wiring | `game/core/services/data_service.gd` | ~40 hand-written `_scan_directory(dir, type)` calls |
| Prose rules | `labs/data-authoring-baseline.md` §2, §4 | a table of prefixes and ref rules, enforced by hand |

**2. The enforcement is a hand-written parser.** `game/tests/test_data_naming_lint.gd`
is 2272 lines of bespoke regex per relation — `_string_array_field`, `_dict_keys_field`,
`_bracket_block`, `_quest_ids_in`, `_objective_regex`. Each new relation is another
hand-written scanner. This is the brittle, manual frame: it encodes knowledge that
should be *declared* as *code that guesses*.

**3. Two registries contradict each other.** `game/core/utils/id_registry.gd` reserves
`itm_`, `skl_`, `zn_`, `qst_`, `fct_` for content ids. `data-authoring-baseline.md` §2
mandates `item_`/`res_`/`wep_`, `zone_`, `quest_`, `faction_`. Both are "the law",
neither is authoritative, and `id_registry` is used by no content path.

**4. Real defects hide in the gaps.** A convention-only resolver (prototype,
`scripts/tresridge_probe.mjs`) extracts **344 relations** and immediately finds:

- **`currency_id` uses two incompatible conventions.** Schemas write
  `"currency_gold"`; every `loot_tables/*.tres` writes `"gold"`. Same field name,
  different resolution, nothing declares which is right — 5 dangling edges.
- **1 virtual id** (`item_id = "book_akkan_rune_chain_legendary"`) that legitimately
  resolves to no file; documented in prose (§4) and therefore invisible to any tool.

Neither would survive a declared graph.

---

## 2. The model

Three layers. Dependencies point one way only.

```
  game/core/schemas/*.gd          SHAPE     what fields exist and their GDScript types
        │  declares
        ▼
  game/core/data/relations.gd     EDGES     which fields point at which family
        │  binds
        ▼
  game/data/**/*.tres             VALUES    the shipped records
```

### 2.1 Family — the unit of everything

A **family** is one directory under `game/data/` bound to one schema. It is the single
concept that today is spelled four different ways (a sync category, a loader call, a
baseline table row, a Codex category). One Family record, read by all four.

```
Family {
  key:        "npc"                 # the directory, and the id stem
  schema:     NPCSchema             # class_name of the .gd in core/schemas/
  id_prefix:  "npc_"                # or "" for bare ids
  filename:   "id"                  # filename == id, always (baseline §2)
}
```

### 2.2 Edge — a declared relation

An **edge** is declared once, per `(schema, field)`, and read by everything.

```
Relation {
  field:    "giver_npc_id"
  target:   "npc"          # a Family key
  kind:     "ref"          # see below
  required: true           # dangling = build error
}
```

**Edge kinds** — the five shapes that actually occur in the corpus:

| Kind | Meaning | Example |
|---|---|---|
| `ref` | scalar id → family | `giver_npc_id → npc` |
| `refs` | array of ids → family | `required_quests → quests` |
| `nested` | path into an array-of-dicts | `entries[].item_id → items` |
| `virtual` | resolvable by pattern, no file | `book_<skill_id>_<tier> → skills` |
| `literal` | opaque, never resolved | `terrain_backend_id` |

`literal` is load-bearing: it is how a field that merely *looks* like a reference is
explicitly cleared, so the "no undeclared `_id` field" check can be absolute.

### 2.3 Resolution rule (the one convention that survives)

The prototype establishes that a single rule resolves most edges with no declaration:

> **The target family is the last family token in the field name, pluralised.**
> `giver_npc_id` → `npc` · `source_zone_id` → `zones` · `secondary_loot_table_id` → `loot_tables`

This is *inference*, not the contract. It exists to seed the declaration (ladder step
1) and to keep authoring pleasant. **The declared graph is authoritative**; the rule is
how we generate its first draft. Measured residue: the rule resolves **344 edges** and
leaves **14 fields** that must be declared by hand.

---

## 3. The artifacts

| Artifact | Role | Replaces |
|---|---|---|
| `game/core/data/relations.gd` | **The single source of truth.** Family + Relation tables, as data. | baseline §2/§4 prose, scattered mappings |
| `game/tools/data_graph.gd` | Generic walker: loads the graph, walks `game/data/`, returns resolved edges + dangling + orphans. | the 2272-line regex lint internals |
| `game/tests/test_data_graph.gd` | Thin assertions over the walker (prefix, filename==id, ref resolution, cycles, orphans). | `test_data_naming_lint.gd` scanners |
| `scripts/tresridge_probe.mjs` | Web-side extractor. Emits the graph for the Codex. | `sync_godot_data.ts` hardcoded category knowledge |
| `labs/data-authoring-baseline.md` §2/§4 | **Generated** from `relations.gd`. | hand-maintained tables |
| Codex "Related" panel | Public, navigable edges + an orphan/dangling report. | nothing today |

**One declaration, six consumers.** That is the whole point: the knowledge is written
once and cannot drift, because every consumer reads the same table.

---

## 4. The ladder

### Step 0 — EXTRACT (done, prototype)
`scripts/tresridge_probe.mjs` infers edges by the resolution rule and reports the residue.
Run it: `node scripts/tresridge_probe.mjs`. Current output: 344 edges, 14 undeclared
fields, 6 dangling.

### Step 1 — DECLARE
- [ ] Author `game/core/data/relations.gd`: one Family per directory, one Relation per
      `(schema, field)` edge.
- [ ] Migrate the **14 residue fields** (`secondary_loot_table_id`, `template_id`,
      `boss_template_id`, `equipment_ids`, `controller_id`, `feeds_thermal_id`,
      `deck_visual_id`, `roll_id`, `sku_id`, `dungeon_id`, `dialogue_id`, `effect_id`,
      `terrain_backend_id`, `horde_config_id`) — each either gets a target or is marked
      `literal`.
- [ ] **Resolve the `currency_id` split** (§1 cost 4): decide prefix-or-bare and make
      both the schemas and the loot tables obey it. This is a real bug, not a style
      question.
- [ ] Record the skill-book virtual pattern (`book_<skill_id>_<tier>`) as a `virtual`
      edge so it stops being prose.
- [ ] Reconcile `id_registry.gd` prefixes with the baseline, or delete the unused
      registry. Two laws cannot both be canonical.

### Step 2 — ENFORCE
- [ ] Implement `game/tools/data_graph.gd` (generic walker over the declared graph).
- [ ] Rewrite `test_data_naming_lint.gd` as assertions over the walker — target: a few
      hundred lines, no bespoke regex. Keep the same 30 check *names* so the gate
      contract in the baseline does not change.
- [ ] Add checks the regex frame could never do: **dangling refs**, **orphans**
      (records nothing references), **cycles** (quest chains, gateways) — the prototype
      already carries a `_ach_cycle_dfs`, which is a hint this is wanted.
- [ ] Add a **coverage check**: every `@export var *_id` in a schema has a Relation or
      is marked `literal`. This is what makes the system self-maintaining — a new
      field cannot slip in undeclared.
- [ ] Wire the walker into the runtime: `data_service.gd`'s ~40 hand-written
      `_scan_directory` calls become a loop over the Family table.

### Step 3 — PUBLISH
- [x] Codex: render edges as a "Related" panel on every entry, both directions
      (T118-SYN-GZ67R). `sync_godot_data.ts` embeds `relations.json` as `graph`;
      `src/lib/codex.ts` walks it from the records' own fields; `CodexPage.tsx`
      groups outgoing and reverse links by family and says so plainly when a
      record has none. All links resolve to real Codex entries.
- [x] Public orphan/dangling report (`/codex/graph`) — the community sees the same
      graph we do, consistent with the unfiltered-view law in
      [`prd-codex.md`](./prd-codex.md). Shipped T121-SYN-61SP5: the page reads the
      embedded `graph` declaration and shows family record/edge counts, orphans,
      dangling references with their baselines, and the totals (59 families,
      1,423 records, 3,331 edge values including 3 path edges). Targeted-family
      orphans are marked "check first" unless declared leaves, which carry a
      reason and are not counted as likely gaps.
- [x] Step 5 graph cleanup (T122-SYN-C1BS5): declared `enemies.skills` and the
      three `model_path` path edges (`furnishings.model_path`, `houses.model_path`,
      `houses.interior_model_path`) through the `pathEdges` list; added 20 leaf
      declarations with reasons. Orphans 190 -> 160; check-first 97 -> 47.
- [x] Step 6 graph cleanup (T124-SYN-TSB5Y): declared
      `achievements.required_achievements` and
      `world_content.structures.target_world`; added 35 leaf declarations
      (unused status effects, code-owned achievements/classes/profiles, dead
      currency/horde/titles). Orphans 156 -> 147; check-first 46 -> 2 (the two
      `title_*` sink-id titles stay as a reported follow-up).
- [x] Generate `labs/data-authoring-baseline.md` §4 cross-reference tables from
      `relations.json` (T118-SYN-GZ67R) and §2's family/prefix table (T121-SYN-61SP5)
      with `scripts/check_data_graph_docs.mjs` failing on doc/graph drift in either
      section.

---

## 5. Why this is not another brittle frame

| Failure mode of the current system | How the graph removes it |
|---|---|
| Knowledge duplicated in N places, drifts | One table, N readers |
| New relation = new hand-written scanner | New relation = one table row |
| New family = edits in 3 languages | New family = dir + schema + Family row |
| Dangling refs invisible until runtime | A lint check, on every build |
| Undeclared `_id` fields accumulate | Coverage check fails the build |
| Prose documents the rules | Prose is generated from the rules |
| Agents must remember conventions | The graph is the convention |

The last row is the point of the request. Today, correct data depends on an author (or
an agent) *remembering* the baseline. Under the graph, correctness is a property of the
build: an undeclared reference, a dangling target, or a new family that forgot its row
fails CI, not a code review.

---

## 6. Open questions

- **Where does the graph live at runtime?** `relations.gd` as a preloaded const is
  simplest; a generated `.tres` would let designers edit it, but re-introduces
  generated-artifact drift. Lean: GDScript const, generated docs.
- **`nested` paths need a mini-spec.** `entries[].item_id` is a path expression; the
  grammar for it should be pinned before Step 1 so the walker and the extractor agree.
- **Does `template_id` / `boss_template_id` point at a family that exists?** The
  prototype could not resolve it; if there is no `templates/` family, these are either
  `literal` or a missing family.
- **Item families are five directories, one schema.** `Item` spans `weapons/ armors/
  accessories/ consumables/ resources/ items/`. The Family model must allow one schema
  → many directories, or the Codex's item split breaks.

---

## 7. Evidence (reproduce)

```
node scripts/tresridge_probe.mjs
  schemas with class_name: 67
  records: 1097 across 55 dirs
  relations extracted: 344
  dangling: 6
  fields with no target convention: 14
```

---

## 8. Change Log

| Date | Author | Summary |
|------|--------|---------|
| 2026-11-17 | Web Architecture Team | Initial creation. Measured the implicit relation web (344 edges, 14 undeclared fields, 6 dangling) via `scripts/tresridge_probe.mjs`; specified the Family/Relation model, the five edge kinds, the resolution rule, and a four-step ladder (extract → declare → enforce → publish). |
| 2026-12-29 | Web Architecture Team | Step 3 panel + generated tables shipped (T118-SYN-GZ67R): every Codex entry gets a graph-driven Related panel with outgoing and reverse links; baseline §4 is generated from `relations.json` and gated; `sync_godot_data.ts` reads the generated `codexCategory` table. |
| 2026-12-29 | Web Architecture Team | Step 4 public report shipped (T121-SYN-61SP5): `/codex/graph` publishes family record/edge counts, orphans, and dangling references with baselines from the embedded declaration; baseline §2 is generated from `relations.json` and checked with §4. |
| 2026-12-29 | Web Architecture Team | Step 5 graph cleanup (T122-SYN-C1BS5): declared `enemies.skills` and 3 path edges for `model_path`, added 20 leaf declarations with reasons; walker and Codex resolve path edges; orphans 190 -> 160, check-first 97 -> 47. No `.tres` changed. |
| 2026-12-29 | Web Architecture Team | Step 6 graph cleanup (T124-SYN-TSB5Y): declared `achievements.required_achievements` and `world_content.structures.target_world`; added 35 leaf declarations (unused status effects, code-owned achievements/classes/hitbox/movement profiles, dead currency/horde/titles); orphans 156 -> 147, check-first 46 -> 2 (the two `title_*` sink-id titles remain a follow-up). No `.tres` changed. |
| 2026-12-29 | Web Architecture Team | Round 7 dead-content wiring/cuts (T135-SYN-XCNH1): wired 8 status effects, conduit shard loot/sink, haven_siege weather event, guild founder and level-50 veteran titles; cut 3 dead records; unified title sink ids to bare TitleData ids. Regenerated graph: 1449 records, 3565 Codex edges, orphans 146 -> 130, check-first 2 -> 0, leaves 55 -> 41, dangling 13 -> 11. |
| 2026-12-29 | Web Architecture Team | Round 8 baseline cleanup and config tranche (T137-SYN-P9ZRD): closed 11 dangling values (respawn sink rows -> item_soulbind_ticket, six authored SkillBook loot records, three title route labels cut); audited 67 orphans (2 stale containers cut, 65 code-owned config leaves). Graph: 1453 records, 3570 Codex edges, orphans 130 -> 127, check-first 0, leaves 41 -> 105, dangling 11 -> 0, baselines 5 -> 0. |
| 2026-12-29 | Web Architecture Team | Round 9 finished the orphan tranche (T140-SYN-KX3ND): audited the last 22 non-leaf orphans; cut 16 test-only/unread records (5 calibration tiers, 4 parameter samples, seed/state samples, unwired scope hierarchy + 4 environments) and declared 6 runtime-config leaves (3 parameters, 3 instance TTL definitions). Graph: 58 families, 1443 records, 3597 Codex edges, orphans 127 -> 111, check-first 0, leaves 105 -> 111, non-leaf orphans 22 -> 0, dangling 0, baselines 0. |
| 2026-12-30 | Web Architecture Team | Round 10 leaf manifest guard and dead-reader scan (T141-SYN-M8BQZ): audited all 111 leaves, cut 7 dead runtime-config records (`item_tallow_candle`, `block_ref_cube` + smoke `.glb`, `target_dwelling`, `gate_qos_trade`, `gate_qos_item_action`, `arena`, `raid`) and corrected 4 reader metadata entries. Added `game/data/leaf_manifest.json` (104 leaves with reader file + symbol, reason, round) and `scripts/check_leaf_manifest.mjs`; proven to fail on a new leaf, a gone record, missing reader file/symbol, and a leaf with a real edge. Graph: 58 families, 1436 records, 3597 Codex edges, orphans 111 -> 104, leaves 104, non-leaf orphans 0, dangling 0, baselines `[]`. |
| 2026-12-30 | Web Architecture Team | Round 11 leaf reachability guard and quest audit (T157-SYN-757ME): added `scripts/leaf_reachability.mjs` boot graph (autoloads + main scene + literal script/scene refs, class_name, autoloads, scene resources); guard fails on unreachable reader file, no-callsite symbol, missing file/symbol, new undeclared leaf, leaf gaining edge (6 break proofs). Caught and fixed: 4 container/quality leaves now called explicitly in `DataService._load_category`; `world_bench` re-declared on `WorldRegistry.load_worlds`. Audited 9 round-22 quests; added optional `quests.faction_reward -> factions` edge (2 links). Graph: 58 families, 1516 records, 4410 Codex edges, 104 orphans/leaves, 0 non-leaf orphans, 0 dangling, baselines `[]`. |
| 2026-12-30 | Web Architecture Team | Round 12 world boards and lore (T159-SYN-T12QY): added `notice_boards` and `lore_sources` families (22 records) with 5 curated edges to zones, quests, npc and factions; 15 new quest records and 5 deep-linked giver trees. Graph: 60 families, 1559 records, 5213 Codex edges, orphans 104 -> 104, leaves 104, check-first 0, dangling 0, baselines `[]`. |
| 2026-12-30 | Web Architecture Team | Round 13 faction consequences (T160-SYN-D313V): added `reputation_sources` family (8 records) with 5 curated edges (faction, npc, item, lore) and `npc_offerings.faction_id -> factions` (4 links); 4 quartermasters, 6 gated quests, extended giver trees and faction rank ladders. Graph: 61 families, 1596 records, 5760 Codex edges, orphans 104 -> 103, leaves 104 -> 103 (faction_neutral gained an incoming edge), check-first 0, dangling 0, baselines `[]`. |
| 2026-12-31 | Web Architecture Team | Round 14 rival standing and rank-gated places (T161-SYN-EK3E2): curated `factions.rival_faction_id` as a literal (mutual rival ring is deliberately symmetric, so not a DAG edge); four new gateway records with faction-rank requirements and `refusal_text` (gateways 11 -> 15). Graph: 61 families, 1600 records, 5772 Codex edges, orphans 103, leaves 103, check-first 0, dangling 0, baselines `[]`; declaration 61 families, 143 edges + 4 path + 1 deep (148). |
| 2026-12-31 | Web Architecture Team | Round 15 world systems content (T0G06T-SYN-2MQPM): added `mail_posts` family (11 records) with curated `mail_posts.zone_id -> zones`; `quests.title_reward -> titles` (optional) and `quests` in the `titles.unlock_source` target union; 3 Nexus Central quests and `title_relay_kin`. Graph: 62 families, 1615 records, 5894 Codex edges, orphans 103, leaves 103, check-first 0, dangling 0, baselines `[]`; declaration 62 families, 145 edges + 4 path + 1 deep (150). |
| 2026-12-31 | Web Architecture Team | Round 16 swamp biome site (T0G09F-SYN-P6RNN): added one zone, landmark, lore row, notice board, lore source, mail post, NPC, dialogue tree and three-step quest chain for The Drowned Causeway; declaration 62 families, 145 edges + 4 path + 1 deep (150) and 109 leaves (the six glider ModelData rows merged from the glider-art change declared leaves, reader `GliderVisual.model_for`). Graph: 62 families, 1648 records, 6215 Codex edges, orphans 109, leaves 109, check-first 0, dangling 0, baselines `[]` (after merging the glider-art and data-depth changes). |
| 2026-12-31 | Web Architecture Team | Round 29 Emberreach Arch hub (T0G0DB-SYN-XN3YJ): added notice board, lore source, mail post, NPC, dialogue tree, three-step quest chain, badlands-gated harvest row and Maren's Causeway node; declaration unchanged at 62 families, 150 edges and 109 leaves. Graph: 62 families, 1656 records, 6355 Codex edges, orphans 109, leaves 109, check-first 0, dangling 0, baselines `[]`; tresridge lint 62 families, 1656 records, 6226 edges, 0 violations/0 warnings. |
| 2026-12-31 | Web Architecture Team | Round 30 Pale Cairn hub (T0G0F6-SYN-AK5V0): added the 14th notice board, 14th lore source, 14th mail post, NPC, dialogue tree and three-step quest chain for The Pale Cairn, plus a tundra cold law; declaration unchanged at 62 families, 150 edges and 109 leaves. On merged cairn (with `#509` R12 data rows and `#512`): graph 62 families, 1688 records, 6808 Codex edges, orphans 109, leaves 109, check-first 0, dangling 0, baselines `[]`; tresridge lint 62 families, 1688 records, 6661 edges, 0 violations/0 warnings. |

