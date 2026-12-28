### Added

- **Fourteen sculta-authored gear models (T097-SYN-PG07M).** Sources
  `game/data/art/src/<id>/<id>.sculta` build
  `game/data/models/gear/<id>.{glb,tres}` (`kind = 1`, scale 1.0, source /
  generator `sculta 0.5.1 (npx -y sculta-3d eval --scene --critique)` /
  license MIT; eval `ok`, lint clean, every part watertight, 0 non-manifold
  edges). Weapons: `gear_mace` Iron Mace (8 parts / 232 tris), `gear_spear`
  Ash Spear (8 / 152), `gear_lance` Couched Lance (13 / 304), `gear_scythe`
  Reaper Scythe (8 / 136), `gear_bow` Yew Longbow (7 / 132), `gear_crossbow`
  Steel Crossbow (13 / 208), `gear_wand` Aether Wand (12 / 248), `gear_relic`
  Dawn Reliquary (19 / 660). Armour and accessories: `gear_legs` Steel Tassets
  (16 / 192), `gear_bracers` Iron Bracers (8 / 332, pair), `gear_amulet` Haven
  Amulet (6 / 204), `gear_bracelet` Rune Bracelet (5 / 480, pair),
  `gear_breather` Tideworker Breather (14 / 602), `gear_tablet` Ward Tablet
  (13 / 268). 150 parts, 4,150 triangles, 291,692 GLB bytes. The model registry
  holds 101 records (`test_model_lod` pin 87 -> 101).
- **Gear wiring on 228 equipment records (T097-SYN-PG07M).** All 108 weapons,
  79 armors and 41 accessories in `data/weapons`, `data/armors`,
  `data/accessories` now name `gear_model_id`, `attach_bone`, `gear_fit`
  (0 BONE, 1 GIRTH, 2 HEIGHT) and, where used, `gear_region` / `gear_pair`,
  in the field order of the canon items: weapons by `weapon_type` (bow,
  crossbow, wand, relic, spear, lance, scythe and mace are the new models;
  shields ride `hand_l`), armors by `equip_slot` (legs -> `gear_legs` hips
  GIRTH hip; gloves and slot 14 arms -> `gear_bracers` pair; the diving helm
  -> `gear_breather`; cloth/leather chests -> `gear_harness_canon`), accessories
  by `accessory_type` (necklace -> `gear_amulet`, bracelet -> `gear_bracelet`
  pair, breather -> `gear_breather`, tablet -> `gear_tablet`). The 10 ring
  records stay model-less (no finger bone in the canon skeleton).
- **Sixty-three painted record icons (T097-SYN-PG07M).** `scripts/icon_art.py`
  SPECS 463 -> 526: 28 titles (`titles/<name>`), 20 NPCs (`npcs/<name>`, new
  `game/icons/npcs/`), 3 signs (`signs/<name>`), 12 canon gear items
  (`items/*_canon`, replacing the `sealed_crate.png` placeholder). The 28
  `TitleData.icon_path`, 20 `NPCData.icon_path`, 3 `SignProfile.icon_path` and
  12 `item_gear_*_canon.tres` icon paths are wired to the new PNGs; archive
  and manifest hold 525 icons.
- **Probe `game/tests/probe_gear_library.gd`** (in the `[world]` set): 216
  checks, 0 failed. Records, measured mesh bounds and origin, item wiring
  (bone, fit, region, pair, fit_ratio), pinned per-model coverage for the 26
  gear models, and one real mount per new model on the human male body.
- **Pixel receipt `game/tests/probe_gear_frames.gd`** (pinned in
  `[untriaged]`; needs a renderer): 63 passed, 0 failed; A/B frames at
  1280 x 720 for the melee, ranged and bow kits and the eight-weapon lineup,
  ink 7.70 / 6.84 / 5.87 / 3.04 %.
