# Skills

Reusable how-to packets for agents working in this repo. Each skill is one
folder with a `SKILL.md` file: a short YAML head (`name`, `description`) and
the instructions under it. The same text can be saved as an account skill so
every chat and device sees it.

| Skill | Use it for |
| --- | --- |
| [`art-tooling/`](./art-tooling/SKILL.md) | Art generation umbrella: image services and tactics, sculta 3D, rules |
| [`models/`](./models/SKILL.md) | 3D models: sculta or Blender -> GLB -> model_import -> ModelData -> probe -> place in the world |
| [`images/`](./images/SKILL.md) | Story stills, interiors, concept sheets, card art and key art |
| [`icons/`](./icons/SKILL.md) | Icon pack: painted Gemini-style icons, white-ground cutout, manifest, gates |
| [`skins/`](./skins/SKILL.md) | Terrain skin tiles and normals, HUD icon skins, palette law |
| [`terrain/`](./terrain/SKILL.md) | Terrain look: clipmap pipeline, splat shader channels, tile/normal laws, quality levers, gates |
| [`biome/`](./biome/SKILL.md) | Biomes: climate fields, biome ids and palette, densities, landmarks, underworld biome bands |
| [`props/`](./props/SKILL.md) | Props: VillageProps batches, PropCollider bodies, Concord E-interact pattern, solidity receipts |

## Format

- One folder per skill, named in lowercase with hyphens (`art-tooling`,
  `models`).
- `SKILL.md` starts with:

  ```
  ---
  name: <folder name>
  description: <when to use it, one paragraph>
  ---
  ```

- Keep every step true to the repo: name the real script, path and gate.
- Long records stay in `labs/` ([`labs/art-tooling.md`](../labs/art-tooling.md),
  [`labs/prompts/icon_art_workflow.md`](../labs/prompts/icon_art_workflow.md),
  [`labs/prd-models.md`](../labs/prd-models.md)); a skill links to them
  instead of copying them.
- Update the skill in the same change that changes the workflow it describes.

## Adding a skill

1. Make `skills/<name>/SKILL.md` with the head above.
2. Add a row to the table in this README.
3. If it should be offered in every chat, save the same text as an account
   skill (`cloud_manage_skills` save, name = folder name).
