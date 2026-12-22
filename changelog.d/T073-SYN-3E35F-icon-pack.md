### Added

- **Painted Gemini-style icons plus the icon art workflow
  (T073-SYN-3E35F).** 56 of the 67 flat 32 px placeholder icons under
  `game/icons/` are repainted in the hand-painted Gemini style and cut to
  RGBA 64 px (ferry 96 px): all 25 achievements, 11 furnishings, 16 items,
  `enemies/slime`, `events/xp_weekend`, `vehicles/ferry` and `quests/arena_trial`.
  Sources are archived as 512 px WebP + `manifest.json` under
  `game/data/art/src/icons/`.
- **`scripts/icon_art.py`** -- the workflow driver: fixed style reference
  sheet, one subject list (`SPECS`, 67 ids, titles, visual subjects, sizes),
  `--list [--pending] [--prompt]`, `--import` (archive + manifest), `--cut`
  (white-ground knockout, rim alpha matte, premultiplied resize, 90 % fill),
  `--review` contact sheet and `--check` gate (flat / size). Steps and rules
  are in `labs/prompts/icon_art_workflow.md`.
- The 11 remaining quest icons (`awakening`, `deep_toll`, `gloamwood_ledger`,
  `herb`, `pearl_dive`, `sentinel_wake`, `tide_salvage`, `tideline`,
  `waypoint`, `wolf_hunt`, `wreck`) stay flat until the image tool is
  available again; `items/breather_reed` is queued for one regeneration.
