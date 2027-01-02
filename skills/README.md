# Skills

Reusable how-to packets for agents working in this repo. Each skill is one
folder with a `SKILL.md` file: a short YAML head (`name`, `description`) and
the instructions under it.

The skills themselves live in **[`.agents/skills/`](../.agents/skills/)**, because
that is the only place an agent runtime loads repo skills from: OpenHands reads
`.agents/skills/<name>/SKILL.md` (older builds read `.openhands/skills/`). A
folder under `skills/` is invisible to it, and a symlink does not work either --
the loader skips a skill path that resolves through one. This file stays here
as the index.

| Skill | Use it for |
| --- | --- |
| [`art-tooling/`](../.agents/skills/art-tooling/SKILL.md) | Art generation umbrella: image services and tactics, sculta 3D, rules |
| [`models/`](../.agents/skills/models/SKILL.md) | 3D models: sculta or Blender -> GLB -> model_import -> ModelData -> probe -> place in the world |
| [`images/`](../.agents/skills/images/SKILL.md) | Story stills, interiors, concept sheets, card art and key art |
| [`icons/`](../.agents/skills/icons/SKILL.md) | Icon pack: painted Gemini-style icons, white-ground cutout, manifest, gates |
| [`skins/`](../.agents/skills/skins/SKILL.md) | Terrain skin tiles and normals, HUD icon skins, palette law |
| [`terrain/`](../.agents/skills/terrain/SKILL.md) | Terrain look: clipmap pipeline, splat shader channels, tile/normal laws, quality levers, gates |
| [`biome/`](../.agents/skills/biome/SKILL.md) | Biomes: climate fields, biome ids and palette, densities, landmarks, underworld biome bands |
| [`props/`](../.agents/skills/props/SKILL.md) | Props: VillageProps batches, PropCollider bodies, Concord E-interact pattern, solidity receipts |

## Format

- One folder per skill, named in lowercase with hyphens (`art-tooling`,
  `models`), under `.agents/skills/`.
- `SKILL.md` starts with:

  ```
  ---
  name: "<folder name>"
  description: "<when to use it, one paragraph>"
  ---
  ```

- **Quote both values.** A bare `description: Art tooling for X: the rest` is a
  mapping value inside a plain scalar, so the head is not valid YAML and a
  loader registers nothing -- all eight skills shipped that way while the folder
  was unloaded. `name` must equal the folder name.
- `python3 scripts/check_skills.py` is the gate (docs-ci runs it): every head
  parses, every name matches its folder, and no value holds a bare `": "`.

- Keep every step true to the repo: name the real script, path and gate.
- Long records stay in `labs/` ([`labs/art-tooling.md`](../labs/art-tooling.md),
  [`labs/prompts/icon_art_workflow.md`](../labs/prompts/icon_art_workflow.md),
  [`labs/prd-models.md`](../labs/prd-models.md)); a skill links to them
  instead of copying them.
- Update the skill in the same change that changes the workflow it describes.

## Adding a skill

1. Make `.agents/skills/<name>/SKILL.md` with the head above.
2. Add a row to the table in this README.
3. If it should be offered in every chat, save the same text as an account
   skill (`cloud_manage_skills` save, name = folder name).

## Where an agent sees it

A repo skill is read from the checkout when a conversation starts, so a running
conversation keeps the copy it booted with: a new or moved skill, and any edit to
an existing one, reaches an agent only when a NEW conversation starts.
