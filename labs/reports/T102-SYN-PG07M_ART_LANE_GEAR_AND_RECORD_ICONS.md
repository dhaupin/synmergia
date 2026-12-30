# T102-SYN-PG07M -- art lane: 14 sculta gear models, gear wiring on 228 equipment records, 63 record icons, gear library + frame probes

Task key: `T102-SYN-PG07M`. Art/data pass that follows
[T101-SYN-MMETX](./T101-SYN-MMETX_HOUSING_MODELS_FOLD.md) and takes the next
unclaimed art, model and `.tres` gaps measured from the data itself.

## 1. What was missing (survey after T101)

`labs/TASKS.md` had no open art item after T101 (the open GitHub issues #193 /
#194 / #195 are already closed by shipped work; #339 / #337 are asset-weight
and tooling). The gaps were measured from the records:

- **Empty icon fields (51).** 28 title records (`game/data/titles/title_*.tres`)
  left `TitleData.icon_path` empty, 20 NPC records (`game/data/npc/npc_*.tres`)
  left `NPCData.icon_path` empty (the resolver `IconResolver.get_npc_icon`
  already reads `icon_path`), and 3 sign profiles
  (`game/data/signs/sign_*.tres`) left `SignProfile.icon_path` empty.
- **Placeholder icons (12).** The 12 canon gear items
  (`game/data/items/item_gear_*_canon.tres`) all pointed at
  `res://icons/items/sealed_crate.png`, a crate, as a placeholder.
- **No gear model on 238 equipment records.** `data/weapons` (108),
  `data/armors` (79) and `data/accessories` (51) carried no `gear_model_id`,
  `attach_bone`, `gear_fit`, `gear_region` or `gear_pair`: only the 12 canon
  items in `data/items` drew a model. The gear library held 12 models
  (`gear_sword_canon` ... `gear_harness_canon`), all box-built from
  `gear/gear_parts.json`, and there was no model for maces, spears, lances,
  scythes, bows, crossbows, wands, relics, leg armour, bracers, amulets,
  wrist bands, breathers or tablets.

## 2. The change

### 2.1 Fourteen sculta gear models

Three parallel subagents authored eight weapons and six armour/accessory
pieces as sculta sources (sculta 0.5.1, `eval --scene --critique --json`),
exported the GLBs and wrote one `ModelData` record each
(`kind = 1`, scale 1.0, source `game/data/art/src/<id>/<id>.sculta`,
generator `sculta 0.5.1 (npx -y sculta-3d eval --scene --critique)`,
license MIT). Every eval returned `ok: true`, `boolean_approximate: false`,
`lint.clean: true` (0 findings), every part watertight with 0 non-manifold
edges and no warnings.

| id | Display name | Source | Parts | Materials | Tris | GLB bytes | Godot bounds W x H x D (m) |
|---|---|---|---|---|---|---|---|
| `gear_mace` | Iron Mace | `art/src/gear_mace/gear_mace.sculta` | 8 | 3 (brass, leather, steel) | 232 | 22,700 | 0.240 x 0.925 x 0.225 |
| `gear_spear` | Ash Spear | `art/src/gear_spear/gear_spear.sculta` | 8 | 3 (brass, leather, steel) | 152 | 14,384 | 0.144 x 2.315 x 0.079 |
| `gear_lance` | Couched Lance | `art/src/gear_lance/gear_lance.sculta` | 13 | 3 (brass, leather, steel) | 304 | 25,904 | 0.286 x 2.460 x 0.286 |
| `gear_scythe` | Reaper Scythe | `art/src/gear_scythe/gear_scythe.sculta` | 8 | 3 (brass, leather, steel) | 136 | 13,664 | 0.088 x 1.775 x 0.760 |
| `gear_bow` | Yew Longbow | `art/src/gear_bow/gear_bow.sculta` | 7 | 2 (brass, leather) | 132 | 13,196 | 0.048 x 1.306 x 0.229 |
| `gear_crossbow` | Steel Crossbow | `art/src/gear_crossbow/gear_crossbow.sculta` | 13 | 3 (brass, leather, steel) | 208 | 15,020 | 0.660 x 0.800 x 0.138 |
| `gear_wand` | Aether Wand | `art/src/gear_wand/gear_wand.sculta` | 12 | 5 (brass, cloth, leather, steel, wand_crystal) | 248 | 25,420 | 0.096 x 0.594 x 0.096 |
| `gear_relic` | Dawn Reliquary | `art/src/gear_relic/gear_relic.sculta` | 19 | 4 (brass, leather, relic_core, steel) | 660 | 31,592 | 0.353 x 0.794 x 0.104 |
| `gear_legs` | Steel Tassets | `art/src/gear_legs/gear_legs.sculta` | 16 | 3 (brass, leather, steel) | 192 | 10,900 | 0.383 x 0.417 x 0.315 |
| `gear_bracers` | Iron Bracers | `art/src/gear_bracers/gear_bracers.sculta` | 8 | 3 (brass, leather, steel) | 332 | 33,948 | 0.130 x 0.260 x 0.149 |
| `gear_amulet` | Haven Amulet | `art/src/gear_amulet/gear_amulet.sculta` | 6 | 2 (brass, haven_gem) | 204 | 10,948 | 0.214 x 0.205 x 0.230 |
| `gear_bracelet` | Rune Bracelet | `art/src/gear_bracelet/gear_bracelet.sculta` | 5 | 3 (brass, rune_glow, steel) | 480 | 23,436 | 0.126 x 0.058 x 0.126 |
| `gear_breather` | Tideworker Breather | `art/src/gear_breather/gear_breather.sculta` | 14 | 5 (brass, leather x2, steel, tide_glass) | 602 | 32,704 | 0.344 x 0.262 x 0.289 |
| `gear_tablet` | Ward Tablet | `art/src/gear_tablet/gear_tablet.sculta` | 13 | 3 (brass, rune_glow, slate) | 268 | 17,876 | 0.216 x 0.358 x 0.071 |

Totals: 150 parts, 4,150 triangles, 291,692 GLB bytes, 14 `.glb` + 14 `.tres`
+ 14 `.sculta` sources (`game/data/models/gear/`, `game/data/art/src/`).
The model registry moves 87 -> 101 records (`test_model_lod` pin updated with
the reason in its comment).

Conventions kept from the canon gear table (`gear/gear_parts.json` palette):
sculta Z-up, GLB export maps sculta (x, y, z) -> Godot (x, z, -y); weapons
carry the ORIGIN AT THE GRIP and run along sculta +Z; armour and accessory
pieces are centred on their attach point with the front on sculta -Y (Godot
+Z); paired pieces (bracers, bracelet) are radially symmetric around Z and
hang on a sided bone (`lower_arm_l`, `hand_l`). Extra accent materials beyond
the four canon ones: `wand_crystal` (teal), `relic_core` (emerald),
`haven_gem` (teal), `rune_glow` (teal), `tide_glass` (teal), `slate`.

Design one-liners (checked on the sculta 4-view renders, contact sheet
`labs/reports/T102-SYN-PG07M-gear_models.png`): six-flanged mace with brass
cap; leaf-bladed ash spear; couched lance with round steel vamplate and tip
cone; reaper scythe with a sweeping crescent blade; recurve longbow with
brass tip caps and a taut string; steel crossbow with prod, string runs,
latch, trigger and rail; wand with a brass cradle ring and octahedral teal
crystal; sun-disc reliquary with eight rays, claws and emerald core; tassets
with leather hip band, buckle, steel front/side/back plates; octagonal
forearm bracer with leather cuff, brass bands, splint plate and rivets;
brass torc with chain link and teal gem pendant; five-ring wrist band with a
glowing rune ring; leather skull-cap rebreather with brass-framed teal visor,
back strap and two air cylinders; grey slate tablet with brass corner caps,
carry loop and glowing rune inlays.

### 2.2 Equipment `.tres` wiring (228 records)

A scratch script (`artifacts/art_work/t097_wire.py`, untracked) inserted
`gear_model_id`, `attach_bone`, `gear_fit` (0 BONE, 1 GIRTH, 2 HEIGHT) and,
where used, `gear_region` / `gear_pair` after the item's type line, in the
same field order as the canon items. Nothing else in the records changed.

| Family | Rule | Model | Bone | Fit | Records |
|---|---|---|---|---|---|
| weapons | weapon_type 1 SWORD | `gear_sword_canon` | `hand_r` | BONE | 16 |
| weapons | 2 AXE | `gear_axe_canon` | `hand_r` | BONE | 6 |
| weapons | 3 MACE | `gear_mace` | `hand_r` | BONE | 8 |
| weapons | 4 DAGGER | `gear_dagger_canon` | `hand_r` | BONE | 11 |
| weapons | 5 BOW | `gear_bow` | `hand_r` | BONE | 8 |
| weapons | 6 CROSSBOW | `gear_crossbow` | `hand_r` | BONE | 8 |
| weapons | 7 STAFF | `gear_staff_canon` | `hand_r` | BONE | 23 |
| weapons | 8 WAND | `gear_wand` | `hand_r` | BONE | 10 |
| weapons | 9 SPEAR | `gear_spear` | `hand_r` | BONE | 6 |
| weapons | 10 SHIELD (slot 8) | `gear_shield_canon` | `hand_l` | BONE | 7 |
| weapons | 11 LANCE | `gear_lance` | `hand_r` | BONE | 2 |
| weapons | 12 SCYTHE | `gear_scythe` | `hand_r` | BONE | 1 |
| weapons | 13 RELIC | `gear_relic` | `hand_r` | BONE | 2 |
| armors | slot 1 HEAD (11 records) minus the diving helm | `gear_helm_canon` | `head` | BONE | 10 |
| armors | accessory_type 7 UNDERWATER_HELM (`arm_diving_helm`) | `gear_breather` | `head` | BONE | 1 |
| armors | slot 2 CHEST, type 1 CLOTH / 2 LEATHER | `gear_harness_canon` | `chest` | GIRTH `chest` | 12 |
| armors | slot 2 CHEST, type 3 MAIL / 4 PLATE | `gear_armor_chest_canon` | `chest` | GIRTH `chest` | 14 |
| armors | slot 3 LEGS | `gear_legs` | `hips` | GIRTH `hip` | 12 |
| armors | slot 4 FEET | `gear_boots_canon` | `foot_l` | BONE, pair | 9 |
| armors | slot 5 GLOVES | `gear_bracers` | `lower_arm_l` | BONE, pair | 10 |
| armors | slot 6 SHOULDERS | `gear_pauldrons_canon` | `clavicle_l` | BONE, pair | 7 |
| armors | slot 8 + weapon_type 10 (wall shields) | `gear_shield_canon` | `hand_l` | BONE | 2 |
| armors | slot 13 BELT | `gear_girdle_canon` | `hips` | GIRTH `hip` | 1 |
| armors | slot 14 ARMS | `gear_bracers` | `lower_arm_l` | BONE, pair | 1 |
| accessories | type 2 NECKLACE | `gear_amulet` | `neck` | BONE | 8 |
| accessories | type 3 BRACELET | `gear_bracelet` | `hand_l` | BONE, pair | 8 |
| accessories | type 4 CLOAK | `gear_cloak_canon` | `spine` | HEIGHT | 7 |
| accessories | type 5 BELT | `gear_girdle_canon` | `hips` | GIRTH `hip` | 6 |
| accessories | type 6 BREATHER | `gear_breather` | `head` | BONE | 4 |
| accessories | type 8 TABLET | `gear_tablet` | `hand_l` | BONE | 8 |
| accessories | type 1 RING | (none) | - | - | 10 left as-is |

Wired: 108 weapons + 79 armors + 41 accessories = 228 records, covering all
26 gear models (12 canon + 14 new). The 10 ring records keep no model: the
canon skeleton has no finger bone (the hand bone origin is the wrist).

### 2.3 Sixty-three record icons

`scripts/icon_art.py` SPECS grew 463 -> 526 entries:

- **28 titles** `titles/<name>` -> `game/icons/titles/<name>.png`, wired into
  `TitleData.icon_path` (path `res://icons/titles/<name>.png`).
- **20 NPCs** `npcs/<name>` -> `game/icons/npcs/<name>.png` (new folder),
  wired into `NPCData.icon_path`.
- **3 signs** `signs/the_awakening`, `signs/the_sunken_choir`,
  `signs/the_wandering_grove`, wired into `SignProfile.icon_path`.
- **12 canon gear items** `items/{sword,axe,dagger,staff,shield,breastplate,
  helm,pauldrons,boots,girdle,cloak,harness}_canon`, replacing the
  `sealed_crate.png` placeholder in `item_gear_*_canon.tres`.

The icons were painted with the built-in image tool from the style reference
sheet (`artifacts/art_work/icons/style_ref_sheet.png`, 6 shipped icons) in
prompted 4 x 4 / 4 x 3 / 2 x 2 white-ground sheets (plan:
`artifacts/art_work/icons/sheet_plan_t097.txt`), imported with
`icon_art.py --import-sheet`, cut with `--cut` and reviewed on
`--review-only` sheets. Archive: `game/data/art/src/icons/*.webp` 462 -> 525
files; `manifest.json` 462 -> 525 rows. `icon_art.py --check`: 526 listed, 0
still flat, 0 bad.

Defects found and fixed while reviewing the cuts: the first `titles/waymaker`
and `titles/wardens_word` cells merged in the 12-title sheet (regenerated in a
2 x 2 sheet, single-cell raws imported with `--import`, re-cut with --force);
`titles/last_light` and `npcs/blacksmith_village` were re-authored in the same
sheet to read clearer (lighthouse with a flame in its lantern room; anvil with
hammer and golden horseshoe). Review sheets viewed:
`labs/reports/T102-SYN-PG07M-icons_titles.png`,
`...-icons_npcs.png`, `...-icons_signs_gear.png`.

### 2.4 Gates

- **`game/tests/probe_gear_library.gd`** (new, in the `[world]` set of
  `scripts/testsets.conf`): 216 checks, 0 failed.
  - A. records: 26 `.tres` in `res://data/models/gear`; each of the 14 new
    ids resolves a `ModelData` via DataService, validates, is kind 1, names
    `res://data/models/gear/<id>.glb`, imports as a PackedScene, keeps its
    `.sculta` source, and carries sculta provenance + MIT.
  - B. meshes: volume > 0, origin inside the bounds, and the measured Godot
    bounds match the authored size within 0.05 m (all 14).
  - C. items: all 108 weapons / 79 armors / 41 accessories name a recorded
    model with a GLB on disk, a canon bone (20-bone skeleton), an implemented
    fit mode, an authored girth region for GIRTH (and no region for BONE /
    HEIGHT), a mirror bone on every pair; `GearMount.fit_ratio` accepts every
    wired item on human/male; 10 rings stay model-less; the 12 canon items
    still resolve.
  - D. coverage: per-model item counts pinned for all 26 models.
  - E. mounts: one item per new model mounts on the real human male body
    through `GearMount` at the profile's own ratio (node name = model id,
    meshes > 0); the pairs mount two attachments on `[lower_arm_l,
    lower_arm_r]` and `[hand_l, hand_r]`.
- **`game/tests/probe_gear_frames.gd`** (new, pixel receipt pinned in
  `[untriaged]`; needs a renderer): 63 checks, 0 failed. Mounts the real
  human male body, equips kits through `GearMount` and shoots 1280 x 720 A/B
  frames (gear hidden vs shown) under Vulkan llvmpipe + Xvfb: `melee`,
  `ranged`, `bow`, `lineup` (8 new weapon GLBs). Ink deltas 7.70 / 6.84 /
  5.87 / 3.04 %.
- **`game/tests/test_model_lod.gd`**: registry pin 87 -> 101 with the reason
  in the comment. Passed 92 / 0.
- `scripts/testsets.conf` lint: 799 names declared, 838 runnable tests on
  disk, 39 pinned `[untriaged]`; set lint OK.
- `npx -y tsx scripts/sync_godot_data.ts`: `src/data/godot_data.json`
  regenerated (models 101, titles 28, npcs 20, signs 3).

## 3. Look frames (viewed)

Gear models: the 14 sculta 4-view renders viewed individually
(`artifacts/art_work/gear/<id>.png`) and as the contact sheet
`labs/reports/T102-SYN-PG07M-gear_models.png` (4 columns, in id order above).
Icons: the three review sheets named in 2.3.

In-engine frames (viewed, 1280 x 720):
`labs/reports/T102-SYN-PG07M-live_melee.png` (mace, legs, bracers, amulet +
canon cloak/helm/boots), `...-live_ranged.png` (crossbow, breather, bracelet,
tablet + canon harness/legs), `...-live_bow.png` (longbow, legs, amulet +
canon chest/boots), `...-live_lineup_weapons.png` (the eight new weapons side
by side, 28 degrees turned), and the bare-body baseline
`...-live_melee_bare.png`.

What the frames showed:

- First capture pass sat on the +Z side of the stage and photographed the
  body from BEHIND (a mounted body faces -Z), which hid the face, visor and
  amulet. The camera moved to the -Z side.
- `gear_bracers` climbed the UPPER arm: the `lower_arm` bone's local +Y
  points at the wrist, so a cuff built toward sculta -Z ran up the limb. The
  source was flipped (cuff at the elbow end near z 0, wrist flare at z +0.23,
  cone radii swapped), re-evaluated (ok, lint clean, same bounds) and
  re-imported; the second frame shows the bracers on both forearms with the
  leather cuff at the elbow and the flare at the wrist.
- Final frames: the mace and crossbow hang in the right hand, the longbow
  stave and string stand beside the arm, the lineup shows all eight weapons
  (flanged mace, leaf spear, vamplate lance, crescent scythe, recurve bow
  with string, crossbow with prod and string, crystal wand, sun-disc relic);
  the tassets show the leather hip band with brass buckle and the front steel
  plate; the bracers sit on the forearms; the bracelet pair shows two glowing
  teal wrist bands; the tablet hangs at the left hand; the harness adds the
  leather chest rig; the breather draws its brass-framed teal visor and tanks
  and the helm its dome and crest.

## 4. Limits and follow-ups

- **Body rest-pose offset (found by the frames, not a T102 change).** On the
  shipped `player_human_male` body the spine chain's rest pose tilts 20
  degrees forward: the rest origins of chest / neck / head are 0.12 / 0.20 /
  0.23 m ahead of the body axis while the head mesh sits on the axis. Head and
  neck gear follows the bone, so the canon helm and the new `gear_breather`
  and `gear_amulet` sit ahead of the face and neck in the rest pose (the helm
  in the melee frame does exactly this). Fixing it belongs to the body rig
  (scripts/gen_player_models.py / the six player GLBs), not to the gear
  models; the gear follows the canon skeleton convention like the canon set.
- `gear_tablet`, `gear_bow`, `gear_scythe`: the hand and arm bone frames are
  not world-aligned (hand +Y points at the fingers), so the tablet's face
  tilts up-back and the bow/scythe curves lie in the depth plane; in the
  lineup frame they were turned 28 degrees to read.
- `gear_breather` cap radius is 0.104 m against a 0.22 m block head, so the
  leather cap is inside the head and only the visor frame, tanks and shoulder
  strap read on the body.
- Rings (10 records) have no model: no finger bone in the canon skeleton.
- Title icons: `TitleData.icon_path` is wired and the PNGs exist, but
  `game/ui/components/title_ui.gd` rows still show text + Worn badge + Equip
  button with no icon widget. `IconResolver.get_npc_icon` reads
  `NPCData.icon_path` but has no caller yet; `SignProfile.icon_path` is
  declared in the schema and unused by UI.
- The 14 new models are not in `gear_parts.json`: that table is the box-built
  canon set that `test_gear_models` measures; the sculta models are gated by
  `probe_gear_library` instead. No LOD chain on the new gear records.
- `scripts/icon_art.py` archive/manifest now hold 525 icons (63 new `.webp`
  plus the manifest rows).

## 5. Checks run (all passed)

- `probe_gear_library` 216 checks, 0 failed (`[world]`).
- `probe_gear_frames` 63 passed, 0 failed (Vulkan llvmpipe + Xvfb, 1280x720).
- `test_model_lod` 92 / 0; `test_icon_paths` 21 / 0; `test_gear_models` 448
  checks, 0 FAIL; `test_gear_equip_path` 54 / 0; `test_gear_visible_law` 25 /
  0; `test_gear_obtainable` 15 / 0; `test_gear_sets` 39 PASS, 0 FAIL;
  `test_body_presentations` 114 / 0; `test_titles_panel` 54 / 0;
  `test_data_naming_lint` 79 / 0.
- `sh scripts/godot_test_runner.sh --lint-sets`: OK.
- `python3 scripts/task_ids.py check`: OK. `python3 scripts/check_docs_links.py`:
  Markdown links OK.
- `icon_art.py --check`: 526 listed, 0 still flat, 0 bad.
