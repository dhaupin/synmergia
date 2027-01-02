---
name: "skins"
description: "Make and check Synmergia's skins: the seven procedural terrain skin tiles and normal maps, the HUD icon skins, and the palette law for UI skins. Use when changing terrain tile look, HUD glyphs, or any UI colour/skin."
---

# Skins (terrain tiles, HUD icons, UI palette)

## Terrain skins (procedural, deterministic)

`scripts/gen_terrain_skins.py` mints seven tileable terrain tiles + normal
maps. Stdlib only (no Pillow); uses `gen_icons.write_png` as the one PNG
writer.

| Slot | Look |
| --- | --- |
| `grass` | leaf blades, clumped sward, dry flecks (keeps the shipped mean green) |
| `dirt` | packed earth, cracks, pebbles with contact shadows |
| `rock` | wavy strata bands, jagged fractures, lichen patches |
| `sand` | warped ripple bands, gold/dark specks |
| `litter` | forest floor: needles, leaf dabs, moss patches |
| `scree` | gravel with shadowed bases and lit crowns |
| `snow` | wind-drift ridges, cool blue hollows, ice glints |

Output per slot in `game/data/textures/terrain/`:
- `<slot>.png` -- 512 px RGBA; RGB = colour, alpha = the layer height map
  (0..1) for height-aware blending in `terrain_splat`.
- `<slot>_n.png` -- 512 px **RGB** tangent-space normal map (wrapping Sobel
  from that height field) for high-tier layer normals. It is opaque: no
  alpha channel (T061 dropped it to save pack size; the generator writes
  RGB with `write_png_rgb`, colour type 2).

Every field and stroke wraps at 512 px (seamless). Same seed -> same bytes.
Rules:
- Keep each tile's shipped mean colour so fog, palette and skin blend stay
  close; snow is a shaded albedo (not paper white) so ridges do not clip.
- Run the generator to write: `python3 scripts/gen_terrain_skins.py`
- Drift gate (writes nothing, exits 1 on any mismatch):
  `python3 scripts/gen_terrain_skins.py --check`
- Fixed 2026-12-22: the gate failed on all seven `_n.png` because T061
  re-encoded them RGB while the generator still wrote RGBA. The generator
  now writes RGB (pixels unchanged); `--check` prints "terrain skins match
  the generator" and exits 0. Never write the normals back to RGBA.
- Look at the tiles after a change; they are small (512 px) and repeat every
  6 m, so single-pixel speckle reads as noise.
- Related tests: `sh scripts/godot_test_runner.sh test_terrain_splat_skin
  probe_biome_skin test_export_texture_quality -j 1`. Deeper terrain look
  work is in `.agents/skills/terrain/SKILL.md`.

## HUD icon skins

`scripts/gen_hud_icons.py` mints the HUD's touch-cluster and minimap-strip
glyphs: white silhouette on transparent, 64x64, 4x supersampled; the button
tints them with `icon_normal_color`, so one file serves normal and high
contrast. Idempotent; `python3 scripts/gen_hud_icons.py --check` exits 1 on
drift; gate `test_hud_icons`.

## Palette law for UI skins

- Every UI colour comes from `UIStyles.COLORS` (one palette,
  `game/ui/components/ui_styles.gd`); a missing key THROWS. Never add a
  private colour table or raw `Color()` literals in `game/ui` panels.
- Type sizes come from `UIStyles.font_rung(step)`; spacing from
  `UIStyles.space(step)`; boxes from the `UIStyles` factories (one theme).
- Art-direction canon (colours, species skin families, HUD skin notes):
  `labs/art-direction.md`. Gates: `test_ui_theme`, `test_ui_buttons`,
  `test_ui_type_scale`.
