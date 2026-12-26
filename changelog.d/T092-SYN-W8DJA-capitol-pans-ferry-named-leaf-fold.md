### Changed

- **Capitol quarters + monolith dress fold (T092-SYN-W8DJA).** The round-10
  leaves (Quoin, ShingleCourse, EaveBracket, FlowerBox, HallCupola,
  LampStandard, HangingBanner, ShaftWreath, ReliefTablet, EdgeBand,
  SunRayFin, CrownMedallion) are unnamed and fold per material inside their
  quarter or tier node (`CapitolPlinth`, `CapitolShaft`, `CapitolCapstone` keep
  structural names). A quarter goes 50-52 -> 15-16 named mesh nodes, the whole
  capitol 319 -> 140 mesh nodes; dress weight unchanged (1,004; ConcordHall
  144, the three houses 125 each). `test_capitol_pans_look` M2/M3/M4 now
  count dress weight per material (tier and quarter census, banner and lamp
  AABB geometry).
- **Sun Pans dress fold (T092-SYN-W8DJA).** Round-10 leaves (OfferingBowl,
  Waystone, EdgeBand, SunRay, CrownFrieze, HaloFin, CapstoneDisc) and the
  atoll-dress leaves (Shard, Streamer, Reed, PlaqueFrame/Face, GlyphBar,
  BrazierBowl/Ember/Prong) fold per material; `PansPlinth`, `PansShaft`,
  `PansCapstone`, the atoll dress groups, item group nodes, bollard/ring and
  pillar capital/breach keep names. Pans: 417 -> 206 draw-bearing mesh nodes
  (all mesh nodes 426 -> 214), dress weight 702 unchanged, `PansAtollDress`
  287 -> 155 mesh nodes; `test_pans_atoll_round12` counts weight per material
  (A2..A8) and `test_capitol_pans_look` M5/M6 pin the tier census and the
  waystone AABB.
- **Ferry sail dress fold (T092-SYN-W8DJA).** `ReefBand` / `SailPatch` leaves
  in `_sail_detail` fold under `SailDetail` (3 nodes per vessel: canvas shade
  3, rope 8, patch 3; weight 14); `test_harbor_vessel_round10` R1/R2 count
  `_CANVAS_SHADE` 3 and `_PATCH` 3 per vessel instead of the names.
- **Boot draw bill (T092-SYN-W8DJA).** `test_perf_receipt` back-to-back
  (base `4e9411a1` vs this tree): meshes 1,475 -> 1,079 (-396, -26.8%),
  nodes 5,992 -> 5,587 (-405), materials 482 -> 482; multimeshes 189 -> 185
  and instances 39,370 -> 39,319 are stream noise. Attribution: houses -141,
  capitol round-10 dress -38 (+3 named tier meshes), pans round-10 + atoll
  -211, ferry sails -8.
- **Web export receipt, templates now installed.** A fresh
  `--export-release "Web"` of this tree (templates in
  `~/.local/share/godot/export_templates/4.7.2.stable`) produces
  `game.wasm` 38,820,072 B (byte-identical size to the live wire: official
  4.7.2 web template, no smaller official build exists -- trimming wasm still
  needs a custom engine build) and `game.pck` 34,092,516 B vs the live
  wire's 39,785,376 B (-5,692,860 B, -14.3%: the T089 pack trim reaches the
  wire on the next deploy).
- **Godot outside /tmp.** Engine at `~/tools/godot/godot` (4.7.2.stable
  official, symlinked `~/.local/bin/godot`), export templates at
  `~/.local/share/godot/export_templates/4.7.2.stable`; both survive the
  /tmp wipe.
