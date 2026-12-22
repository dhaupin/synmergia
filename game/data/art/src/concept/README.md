# Synmergia Concept Art Archive

The current concept-art canon, imported from the shared Drive folder
("Synmergia Concept Art", 48 sheets) so the style bible
(`labs/art-direction.md`) and every art-lane job have a tracked, in-repo source.

- `manifest.json` indexes every sheet: `index`, `file`, `source_id` (Drive file
  id), `source_file`, `title`, `kind`, `concepts`, `summary`, `width`,
  `height`, `bytes`.
- Sheets are lossless-resolution WebP (quality 90, Pillow method 6); originals
  were 1408x768 / 1376x768 PNGs. This directory carries `.gdignore` from the
  parent `game/data/art/`, so Godot never imports it into the game.
- `kind` is one of: `world`, `ecosystem`, `species`, `classes`, `keyart`,
  `interior`, `agents`, `ui`, `brand`.

Style law lives in `labs/art-direction.md`. Baked text inside renders is
decorative unless this file's manifest summary names it as canon.
