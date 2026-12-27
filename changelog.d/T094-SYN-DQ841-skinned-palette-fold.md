### Changed

- **Skinned bodies fold to one palette draw each (T094-SYN-DQ841).**
  `SkinMerge` (`game/core/world/skin_merge.gd`) gets a palette stage after the
  per-material fold: a body whose remaining parts are all flat
  `StandardMaterial3D` (no textures; siblings differ only in albedo,
  roughness, metallic and emission) folds into ONE mesh whose material reads
  those values from three 1-row palette textures (one texel per material;
  roughness in G, metallic in B, additive emission). A textured, transparent
  or otherwise differing material falls back to the per-material fold.
  `SYN_SKIN_PALETTE=1/0` is the native A/B switch; otherwise it follows the
  `skin_merge` quality law. Boot roster: 25 bodies, 192 -> 25 parts,
  145 -> 25 materials.
- **`test_skin_merge` (T094-SYN-DQ841).** Legs A2 (roster is one palette draw
  per body), G (palette reproduces every ACTIVE material within one 8-bit
  step; one texel per material), G2 (finish kept: rim/tint/specular/shading/
  cull, NEAREST, ADD emission), C/F/N updated (57 -> 1, `merged_from` = all
  source surfaces, 114-part body -> 1), O (offset part refuses the palette),
  P (`SYN_SKIN_PALETTE=0`: per-material fold, active materials kept), Q/R
  (textured material and rim-differing sibling fall back). 24 passed, 0 failed.

### Fixed

- **CI fixture races found on the T094 push (T094-SYN-DQ841).**
  `test_seat_binding` pins the guest body's `hit_rating` (hit_chance 0.9725
  against a level-1 mark left a 2.75% whiff per cast, so a landed leg read
  `464 -> 464`); `test_threat_applied` reads leg 6's delta and both tables
  before the awaited frame (%-of-max regen on the 100000-HP fixture heals
  30-45 HP a tick) and its `ShieldStub` answers `is_active` / `is_expired()`
  so the tick decay pass stops raising. Test fixtures only; no game code
  changed.

### Receipts

- Census (boot globe, 20 km): the 192 named mesh nodes under `Skeleton3D` are
  25 already-folded skinned bodies (21 NPC bodies, 3 wildlife, 1 hero;
  18 models; 1,042 `merged_from` + 37 singletons = 1,079 source parts;
  30,680 verts; 145 materials). Per-material fold headroom: 0 (every part is
  a distinct material).
- Draw bill, back-to-back (`Receipt.draw_bill`): `SYN_SKIN_PALETTE=0`
  nodes 5,565 / meshes 1,076 / multimeshes 171 / instances 39,207 /
  materials 482; default nodes 5,398 / meshes 909 / multimeshes 171 /
  instances 39,204 / materials 362. Delta: meshes -167 (-15.5%, = 192 - 25),
  nodes -167, materials -120 (= 145 - 25).
- Rendered frames (real client, Vulkan llvmpipe under Xvfb, 800x450,
  `SYN_SKY_PHASE=0.25`, agent door), `SYN_SKIN_PALETTE=1` vs `0`:
  `labs/reports/T094-SYN-DQ841-{hero,elder,wolf}-{on,off,ab}.png`. Hero tunic
  box (386,267)-(413,320) in both frames (1,218 px), mean `#6387ae` ON vs
  `#6387af` OFF (body box mean abs diff 2.2/255); elder robe low `#97c49e` vs
  `#99c6a0`, upper `#759e77` vs `#77a079`, hat `#7d9775` vs `#7e9876`, staff
  `#4f674b` vs `#50674b` (<= 2.2/255); wolf body `#a6a6af` vs `#aaaab3`,
  ridge `#7d7d7d` both, amber eye `#b29627`/`#b29728` vs `#d7bb41` (frames
  from different angles/light). HUD name, horde banner and HP differ between
  boots; colours match.
- Related tests: `test_perf_receipt`, `test_dress_merge`,
  `test_enemy_body_mount`, `test_hero_body_mount`, `test_model_orientation`,
  `test_body_presentations`, `test_gear_visible_law`, `test_hero_framing`,
  `test_town_watch_round12`, `test_model_stream`, `test_npc_anim_roots`,
  `test_body_seat_law`, `test_pans_atoll_round12`, `test_harbor_vessel_round10`,
  `test_capitol_pans_look` all PASS.
- Not verified: a GPU/high-resolution frame or a browser frame (frames are
  the native client at 800x450 under llvmpipe); headless palette parity is
  numeric within one 8-bit step.
