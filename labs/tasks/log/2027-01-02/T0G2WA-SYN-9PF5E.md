# T0G2WA-SYN-9PF5E -- the gear pipe carries a real mesh end to end

The ask from dhaupin: replace the Minecraft-shaped stand-ins (player models,
weapons, armour, enemies), starting with the piece that needs no image service --
**the 3D pipe for weapons and armour**: six weapons and a couple of armour sets
culled from the concept sheets, cropped as single objects into scratch (never the
repo), each with the prompt it needs.

Two halves shipped. The **reference half** is eight single-object crops off
`28_human_classes.webp` and `30_akkan_classes.webp` (six weapons, two armour
kits), reproducible from an authored box table by `scripts/gear_crop_sheets.py`,
with a per-item prompt in `labs/tasks/reports/T0G2WA-SYN-9PF5E_GEAR_BRIEFS.md`.
The **mesh half** is the pipe itself proven on a real object: a longsword
authored in Sculta (0.6.0), exported, through `scripts/model_import.sh`, into a
`ModelData` record, measured by the gear probe, and WORN by a shipped item.

## Why the door had to change first

`scripts/model_import.sh` was the one door, and it wrote `kind = 0` (ACTOR) on
every record. A gear model is `kind = 1` (PROP), carries the Sculta source
beside the art tree and names its generator -- the gear probe refuses a sculta
model whose provenance does not name one. So every gear author hand-edited the
`.tres` after the door, which is exactly the drift the door exists to prevent.
It now takes `--kind N`, `--source PATH`, `--generator STR` and `--display
NAME`, validates all four (kind is the closed enum, a named source must exist),
and `--check` compares them, so re-running the door is the audit.

Two smaller defects went with it: a re-run on an already-landed GLB self-copied
(`cp: ... are the same file`, exit 1) -- the idempotent path now says the asset
is landed -- and the usage line did not mention the new flags.

## The longsword, measured

`game/data/art/src/gear_sword_longsword/gear_sword_longsword.sculta` ->
`game/data/models/gear/gear_sword_longsword.glb` (33 KB) ->
`gear_sword_longsword.tres` (`kind = 1`, `source_path` the Sculta file,
`generator` sculta 0.6.0, MIT).

- sculta: `ok`, `boolean_approximate: false`, 5 parts all watertight, 0
  non-manifold edges, 312 triangles, lint clean. Blade 0.058 x 0.042 x 0.82,
  crossguard 0.296 wide, grip 0.166, wheel pommel.
- probe (in-engine): 0.296 x 1.062 x 0.066 m measured, origin inside its bounds
  (the attach point the fit law needs), **mounts on the real human male body
  through `wep_iron_sword` with 5 meshes at profile ratio 1.0000**.
- The look receipt is the sculta 4-view render (F / ISO-B / T / ISO): a tapered
  diamond blade, upswept crossguard, wrapped grip, wheel pommel -- not a box.

It replaces the stand-in on **`wep_iron_sword`**, which is the starter sword
(`game/data/balance/starter_kits.tres`) and drops in three loot tables -- so the
first weapon a new character sees is the real mesh, with no obtainability work
and no new item record.

## Pins moved with the library (both directions)

- `probe_gear_library`: 26 -> 27 records, `gear_sword_canon` 16 -> 15 (the
  iron sword was its only wearer), new size pin 0.296 x 1.062 x 0.066.
- `test_model_lod`: registry 120 -> 121.
- `probe_gear_frames`: LINEUP 8 -> 9, and the row's spacing/camera now derive
  from the LIST (size 8 reproduces the old geometry exactly: stride 4.34,
  camera z 4.0).

## Gates

`JOBS=2 sh scripts/godot_test_runner.sh test_gear_models test_gear_equip_path
test_gear_obtainable test_gear_sets test_data_naming_lint test_model_lod
probe_gear_library` -> 6 passed, 1 failed (`test_model_lod`'s count pin, moved
above), then `test_model_lod` green on its own. `probe_gear_library` itself: 230
checks, 0 failed.

**Not run, and said plainly:** `probe_gear_frames` needs a real renderer (Mesa
lavapipe under Xvfb) and this box has neither, so there is no in-engine frame of
the sword in hand this round -- the numbers above are the in-engine receipt and
the sculta PNG is the look receipt. The LINEUP edit is parse-checked
(`--check-only`) but not rendered.

## What is left (next rounds, in order)

1. The other five weapons and two armour kits: prompt (written) -> mesh ->
   door -> probe -> an item that wears it. The armour kits must split per worn
   slot (`_chest`/`_legs`/`_boots`/`_bracers`), one record each, or equipment
   has nothing to name.
2. The player bodies (male/female) and the enemies: a different pipe (skinned,
   rigged, clips) and the larger half of the placeholder ask.
3. A renderer on the art box, so `probe_gear_frames` can carry the look receipt
   instead of leaving it to the tool's own render.
