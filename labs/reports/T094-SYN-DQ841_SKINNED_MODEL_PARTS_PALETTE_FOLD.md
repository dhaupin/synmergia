# T094-SYN-DQ841 -- the 192 Skeleton3D GLB model parts: census, per-material headroom (0), per-body palette fold, draw bill

Task key: `T094-SYN-DQ841`. Continues
[`T092-SYN-W8DJA`](./T092-SYN-W8DJA_CAPITOL_PANS_FERRY_NAMED_LEAF_FOLD.md)
(what remains: "Skeleton3D GLB model parts (~192 named mesh nodes, imported
model data)") and the R4/R1 line of [`labs/OPTIMIZATION_NIGHT.md`](../OPTIMIZATION_NIGHT.md).

## 1. Census: what the 192 nodes are

Headless boot of the default 20 km globe, `Receipt.draw_bill` and a walk of
every `MeshInstance3D` under a `Skeleton3D`.

- **192 named `MeshInstance3D` = 25 skinned bodies**, 30,680 vertices, 15,872
  triangles, 1 surface per part, 1 skin and 1 local transform per body.
- **They are already the OUTPUT of the per-material skinned fold.** The 192
  nodes carry `merged_from` sums of 1,042 plus 37 unfolded singletons =
  **1,079 source parts** (the T087 raw count), folded at mount through
  `SkinMerge.fold_if_enabled` (NPC, enemy level 0 + LOD, hero).
- **Per-material fold headroom: 0.** Every body has `parts == distinct active
  materials` (5-10 each), i.e. 0 groups of >= 2, 0 draws. Grouping by material
  VALUES instead of instance id also yields 0 pairs (the materials differ).
- 145 distinct material instances across the 192 parts (copies of one model
  share the finished copies: 4 guards -> 8 materials, 2 wolves -> 5, ...).

| model | bodies | parts |
|---|---|---|
| `npc_guard_village` | 4 | 8 each = 32 |
| `npc_herbalist_village` | 2 | 9 each = 18 |
| `npc_academy_trainer` | 2 | 8 each = 16 |
| `npc_blacksmith_village` | 2 | 6 each = 12 |
| `npc_tidewright_fenwick` | 1 | 8 |
| `npc_merchant_general` | 1 | 10 |
| `npc_jeweler_haven` | 1 | 9 |
| `npc_armory_capital` | 1 | 9 |
| `npc_black_market_fixer` | 1 | 9 |
| `npc_banker_capital` | 1 | 8 |
| `npc_merchant_capital` | 1 | 8 |
| `npc_elder_capital` | 1 | 8 |
| `npc_village_elder` | 1 | 8 |
| `npc_concord_herald` | 1 | 7 |
| `npc_banker_village` | 1 | 7 |
| `enemy_thistle_boar` | 1 | 7 |
| `enemy_wolf` | 2 | 5 each = 10 |
| `player_human_male` (hero) | 1 | 6 |
| **18 models** | **25 bodies** | **192 parts** |

The 25 bodies are the 21 village + capitol NPC bodies (169 parts), 3 wildlife
bodies (17) and the hero (6).

**Kept handles are not in this set.** Pier planks, atoll group nodes, pillar
capital/breach, tier nodes and the moor bollard/ring are static dress nodes
outside any `Skeleton3D`; the skinned fold and its palette stage only run
inside skinned bodies, so those handles stay named and untouched. The three
dress look gates were re-run and pass (see Gates).

## 2. What remains for the 192: a per-body material merge (palette stage)

All 192 active (finished + dressed) materials are `StandardMaterial3D` with
**no texture in any slot**; across the 145 distinct instances only these
differ: `albedo_color` (105 values), `roughness` (16), `metallic` (9),
`emission` (4 colours, `emission_enabled` true on 8 parts) and `resource_name`.
Everything else is constant: opaque, MIX blend, cull back, per-pixel shading,
`rim_enabled` 0.55 / tint 0.35, `metallic_specular` 0.5,
`emission_energy_multiplier` 1.0, UV1/UV2 identity.

So one `StandardMaterial3D` per body can carry all of it if the four varying
values are read from three 1-row palette textures (one texel per material):

| texture | RGBA8 texel | material slot |
|---|---|---|
| albedo | albedo rgb, 1 | `albedo_texture`, `albedo_color` white |
| ORM | 1, roughness, metallic, 1 | `roughness_texture` channel G, `metallic_texture` channel B, both scalars 1.0 |
| emission | additive emission rgb | `emission_texture`, `emission` black, energy 1.0, operator ADD |

Cross-checked against Godot 4.7.2 `scene/resources/material.cpp`: for ADD
`EMISSION = (emission.rgb + emission_tex) * emission_energy`; the
roughness / metallic textures are multiplied by their scalar; albedo is
`albedo.rgb * albedo_tex.rgb`. Every vertex of a folded surface gets the texel
centre of the material it replaced (`TEXTURE_FILTER_NEAREST`).

## 3. The change (`game/core/world/skin_merge.gd`, `game/tests/test_skin_merge.gd`)

- **Palette stage** (`_try_palette_fold`), tried before the per-material
  grouping in `_fold_body`: if every part of a body shares one skeleton, skin,
  parent, transform and draw state (visibility, shadow, layers, GI, cull
  range) and every surface's active material is palette-flat
  (`_is_palette_flat`: `StandardMaterial3D`, no `Texture` in any storage
  property, opaque, MIX blend, ADD emission or off, energy 1.0, no UV
  transform, not `emission_on_uv2`) and all siblings agree on every other
  storage property (`_palette_sig`), the body folds into ONE mesh
  (`<host>_merged`, `merged_from` = source surfaces) with the palette material.
  Anything else falls back to the per-material fold unchanged (textured body,
  transparent material, differing rim, offset part, non-Standard material).
- `_spawn_merged` factored out of both folds (same layer/GI/cull parity copy);
  `_concat` takes an optional per-item UV override.
- `SYN_SKIN_PALETTE=1/0` is the native A/B switch (`palette_enabled()`); with
  no override the stage follows `enabled()` / the quality law `skin_merge`
  (family mult 1.0 on every tier, so the web client gets it).
- `test_skin_merge`: leg A2 (live roster: 25 of 25 bodies are one palette
  draw), C/F updated (57 -> 1, `merged_from` = 57 surfaces), G rewritten
  (palette parity: every ACTIVE material matched within one 8-bit step, one
  texel per material, UVs use each texel), G2 (finish kept: rim/tint/specular/
  shading/cull, NEAREST, ADD emission), N (114 parts -> 1, verts exact),
  O (offset part refuses the palette stage, per-material fallback, 57 -> 11),
  P (`SYN_SKIN_PALETTE=0`: 57 -> 10 per material, active materials kept),
  Q/R (textured material / rim sibling: fallback 57 -> 11, odd part kept).

## 4. Receipts

### Draw bill (boot globe 20 km, `Receipt.draw_bill`, back-to-back, temp probe)

| | nodes | meshes | multimeshes | instances | materials |
|---|---|---|---|---|---|
| `SYN_SKIN_PALETTE=0` (per-material fold only) | 5,565 | 1,076 | 171 | 39,207 | 482 |
| **default (palette stage on)** | **5,398** | **909** | 171 | 39,204 | **362** |
| delta | **-167** | **-167 (-15.5%)** | 0 | -3 (stream noise) | **-120 (-24.9%)** |

Skinned part census in the same two boots: 25 bodies, **192 -> 25 parts**,
145 -> 25 materials, 25 palette nodes. Attribution is exact: 192 - 25 = 167
meshes; 145 - 25 = 120 materials. The bill is not comparable across minutes
(async prop streaming), so only this back-to-back pair is quoted. An earlier
census boot on the unchanged tree read 1,075 meshes / 480 materials.

### Gates

- `test_skin_merge`: **24 passed, 0 failed**.
- `test_perf_receipt`, `test_dress_merge`, `test_enemy_body_mount`,
  `test_hero_body_mount`: PASS (`-j 4`).
- `test_model_orientation`, `test_body_presentations`, `test_gear_visible_law`,
  `test_hero_framing`, `test_town_watch_round12`, `test_model_stream`,
  `test_npc_anim_roots`, `test_body_seat_law`: PASS (`-j 4`).
- `test_pans_atoll_round12`, `test_harbor_vessel_round10`,
  `test_capitol_pans_look` (kept-handle dress gates): PASS (`-j 3`).
- Note: `test_model_orientation` first failed on `enemy_slime.glb` in this
  checkout because the restored `.godot` import cache had no extracted
  `enemy_slime_PaletteBaseColor.webp` / `enemy_slime_PaletteMetallicRoughness.webp`
  siblings; a fresh `--import` regenerates them (untracked) and the test
  passes. The slime is the one textured model, so its body is refused by
  `_is_palette_flat` and falls back to the per-material fold.
- `python3 scripts/task_ids.py check`, `python3 scripts/check_docs_links.py`:
  pass.
- CI follow-up (run 52028989071): g1 failed `test_seat_binding` and g3 failed
  `test_threat_applied`; both are pre-existing fixture races unrelated to the
  fold (T094 touched only `skin_merge.gd`, `test_skin_merge.gd` and docs).
  `test_seat_binding`: the guest body's hit_chance is 0.9725 against a level-1
  mark (probed: 113 misses in 4,000 rolls), so each of its three casts has a
  2.75% whiff chance; the fixture now pins `hit_rating` on the body and its
  respawn (`_pin_hit_rating`). `test_threat_applied`: leg 6 read the delta after
  `await process_frame`, and the %-of-max regen on the 100000-HP sturdy boar
  heals 30-45 HP a tick (reproduced in 4 of 6 local runs under `-j 2`: landed
  58, read delta 14); it now reads delta and both tables synchronously before
  the frame, and its `ShieldStub` answers `is_active` / `is_expired()` so
  TickService's decay pass stops raising a script error every tick. Both:
  5/5 repeated parallel runs green, zero `is_expired` errors.

## 5. Rendered frames (palette ON vs per-material OFF, 800x450)

Setup: Godot 4.7.2, Vulkan llvmpipe (lavapipe) under Xvfb, the real client
(`godot --path game --rendering-driver vulkan --resolution 800x450`) with the
agent door on port 3789, `SYN_AGENT=1 SYN_SKY_PHASE=0.25`. Two boots of the
same tree: `SYN_SKIN_PALETTE=1` (palette fold ON) and `SYN_SKIN_PALETTE=0`
(per-material fold). Both driven through the same door recipe: `Start playing`
-> `Continue offline` -> `Create New` -> `Choose Human` -> `Play Warrior` ->
`Enter World`; `POST /see` at the spawn seat right after `world_ready`;
`go_to {"npc":"npc_village_elder","stand":3.0}` then
`look {"yaw":520,"pitch":-70}` for the elder; `go_to {"at": <3 m from the
wolf-2 seat>}` then `go_to {"handle":"world:entity_38","stand":3.2}` (the
wolf aggros and charges on arrival) for the wolf.

| body (folds to 1 draw) | palette ON (`SYN_SKIN_PALETTE=1`) | per-material OFF (`SYN_SKIN_PALETTE=0`) | 3x crop strip (left ON, right OFF) |
|---|---|---|---|
| hero `player_human_male` (6 -> 1) | [hero-on](./T094-SYN-DQ841-hero-on.png), frame 4290 | [hero-off](./T094-SYN-DQ841-hero-off.png), frame 1657 | [hero-ab](./T094-SYN-DQ841-hero-ab.png) |
| NPC `npc_village_elder` (8 -> 1) | [elder-on](./T094-SYN-DQ841-elder-on.png), frame 4388 | [elder-off](./T094-SYN-DQ841-elder-off.png), frame 1660 | [elder-ab](./T094-SYN-DQ841-elder-ab.png) |
| wildlife `enemy_wolf` (5 -> 1) | [wolf-on](./T094-SYN-DQ841-wolf-on.png), frame 4534 | [wolf-off](./T094-SYN-DQ841-wolf-off.png), frame 1667 | [wolf-ab](./T094-SYN-DQ841-wolf-ab.png) |

What I saw: the palette-folded bodies keep the per-material colours.

- **Hero** (from behind at the spawn seat, same camera in both frames): the
  blue tunic, grey-white hair, skin, tan shoulder pads and brown boots read
  the same. The tunic pixels sit in the same box, (386,267)-(413,320), in
  both frames (1,218 px), mean `#6387ae` ON vs `#6387af` OFF. Hero body box
  mean abs diff 2.2/255, 96.7% of pixels within 6/255 per channel; top exact
  colours ON `#6185ad`, `#6387ae`, `#655d55`, `#bbb5ad`; OFF `#655d56`,
  `#6185ad`, `#6387af`, `#bbb5ad`.
- **Village Elder** (pale green robe, darker green sleeves, hat, staff, white
  hair; hero beside it): same crop boxes in both frames, mean colour ON vs
  OFF: robe low `#97c49e` vs `#99c6a0`, robe upper `#759e77` vs `#77a079`, hat
  `#7d9775` vs `#7e9876`, staff `#4f674b` vs `#50674b` (all within 2.2/255
  per channel).
- **Wolf** (`enemy_wolf`, grey body, darker back ridge, dark muzzle, amber
  eye): the frames are from different angles and light (ON is a close-up in
  shade, the camera sits against the charging wolf; OFF is a 3 m side view in
  sun), so only the colour families are compared: body `#a6a6af` ON vs
  `#aaaab3` OFF, ridge `#7d7d7d` in both, shaded greys `#798191`-`#868b98`
  ON, amber eye `#b29627`/`#b29728` ON vs `#d7bb41` OFF. Same reads.

The two frames of a pair are NOT pixel-identical scenes: grass sways, the
HUD names differ (`Hero 9` vs `Hero 11`: each boot created its own offline
character; the body model is the same), the ON elder and wolf frames carry
the `HORDE - Meadowhaven` event banner, and the wolf pair has HP 57 vs 70.
These are HUD/time differences, not body differences.

## 6. Caveats / not verified

- Rendered frames: section 5 (real client, 800x450, palette ON vs OFF; hero,
  NPC and wildlife colours match). Still open: a GPU/high-resolution review
  and a browser frame. Headless palette parity stays numeric: each folded
  material's albedo, roughness, metallic and emission are reproduced within
  one 8-bit step (`Image.set_pixel` on RGBA8 truncates, error < 1/255).
- Emission: all 8 emissive parts have energy 1.0 and the default ADD operator,
  the only case the palette encodes; any other emission setup falls back.
- The slime's webp textures are untracked generated files; they are not part
  of this change.

## 7. What remains after this

The palette stage removes the last fold headroom inside skinned bodies on the
boot roster (25 draws for 25 bodies). The 909-mesh bill is now 25 skinned
meshes + 884 other meshes (kept handles, atoll group nodes, tier nodes, pier
planks, singles, water, sky).
