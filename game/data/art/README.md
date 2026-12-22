# Art workspace

Canonical home for source art, GPU scratch output, and reference renders under
`game/data`. The directory carries `.gdignore`, so Godot does not import it into
the game.

| Path | What lives there | Tracked |
|---|---|---|
| `src/` | `.blend` sources, reference images, and textures used to build models | Yes |
| `src/concept/` | The 48 concept-art sheets (WebP) + `manifest.json` + `README.md`; source for `scripts/gen_concept_art.py` | Yes |
| `src/generated/` | 28 generated story stills (zones, world bosses, interiors) + 3 interior crops from sheets 45-47, WebP + `manifest.json`; source for `scripts/gen_story_art.py` | Yes |
| `src/waystone/waystone.sculta` | Sculta-Pipe source for the waystone prop (`res://data/models/props/waystone.glb`) | Yes |
| `out/` | GPU-generated `.glb` and texture scratch, before normalization | No |
| `screenshots/` | Rendered model references and review images | Yes |

Only the exported `.glb` belongs in `game/data/models/<family>/<data_id>.glb`;
the source and scratch stay here. The five enemy GLBs, the blacksmith, and the
calibration block are a prototype pass; the target `ModelData` schema and
pipeline are in [`labs/prd-models.md`](../../../labs/prd-models.md).
