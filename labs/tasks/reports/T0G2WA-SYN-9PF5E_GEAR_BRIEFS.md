# Gear briefs: six weapons, two armour sets (T0G2WA-SYN-9PF5E)

The ask (dhaupin): stop shipping Minecraft-shaped stand-ins -- player models,
weapons, armour, enemies -- starting with the piece that needs no image service,
the 3D pipe for weapons and armour.

This is the reference half of that pipe: eight objects taken out of the canon
concept sheets, cropped as SINGLE objects, and given the prompt each one needs
before an image-to-3D run. The crops are reproducible from the box table below
(`python3 scripts/gear_crop_sheets.py`); they are scratch and are never
committed (`artifacts/art_work/gear_crops/`, gitignored). Nothing in this file is
a generator run: it is the hand-off that makes a run possible on a box WITH the
image service, and the prompt is the thing worth arguing about first.

## What was cropped, and what the sheets actually hold

| id | sheet | box (l,t,r,b) | ink | what it is |
|---|---|---|---|---|
| `wep_rifle_marksman` | 28_human_classes | 838,122,1058,232 | 35 % | the Marksman's long sniper rifle, both hands on it |
| `wep_sword_warrior` | 28_human_classes | 14,188,170,362 | 26 % | the Warrior's straight double-edged longsword |
| `wep_shield_round` | 28_human_classes | 256,164,354,344 | 70 % | the Warrior's warded round shield, cyan glyph ring |
| `wep_greatsword_runeblade` | 30_akkan_classes | 920,184,1144,346 | 44 % | the Runeblade's engraved two-hand greatsword |
| `wep_hammer_bulwark` | 30_akkan_classes | 0,396,130,552 | 47 % | the Bulwark's square-headed war hammer |
| `wep_staff_seer` | 30_akkan_classes | 640,358,720,730 | 47 % | the Seer's totem staff, bone-skull bird on the crown |
| `armor_vanguard_plate` | 28_human_classes | 82,84,360,391 | 47 % | the Warrior's full plate (the held sword and shield are NOT part of it) |
| `armor_bulwark_plate` | 30_akkan_classes | 56,82,340,680 | 60 % | the Akkan Bulwark's gold-banded brown steel kit |

`--check` reads 10-95 % ink per box: under 10 % means the box missed the object,
over 95 % means it swallowed the row's background. All eight read ok today.

**Two traps the crop round already hit**, so the next one does not:

- **A weapon and the hand holding it are one silhouette.** Every sheet weapon is
  gripped; the box keeps the hand. That is fine for a REFERENCE image and wrong
  for a mesh reference, which is why every prompt below says "no hands, no
  character, the object alone on white".
- **The bottom row bleeds into the one under it.** Widening
  `wep_sword_warrior` downward pulled in the next class's boot; the fix was to
  check ink per crop rather than trust the eye on a 1408x768 sheet.

## The prompt every sheet object shares

The style lock is the same for all eight -- the sheets are one painted,
low-noise look and a mesh must not invent a second one:

> Painted concept-sheet style, matte surfaces with fine material grain, restrained
> palette, crisp edge highlights, soft even studio light from the upper left, no
> outlines, no glow, no vignette, no text, no border. **One single object, isolated
> on a pure white background, three-quarter view, the whole object inside the frame
> with clean margin, no hands, no character, no ground shadow.**

Append the per-item line, keep the object's real proportions (they are quoted in
metres so the model is authored at world size, not scaled later).

## The eight briefs

### 1. `wep_rifle_marksman` -- sniper rifle (target item `wep_rifle`)

> A long-barrelled marksman's rifle: blued steel receiver and barrel, a
> brass-rimmed telescopic sight clamped over the receiver, a wooden stock with a
> cheek piece, a slim trigger guard and a short bipod folded under the muzzle.
> 1.35 m long, 0.09 m deep at the receiver.

Reference: `28_human_classes.webp` marksman panel. Watch the hands: the sheet's
marksman holds it at the wrist of the stock, and the mesh wants the gun alone.

### 2. `wep_sword_warrior` -- longsword (target item `wep_iron_sword`)

> A straight double-edged longsword: a diamond-section tapered blade, a steel
> crossguard with slightly upswept tips, a wrapped leather grip and a round
> wheel pommel. 1.06 m overall, 0.30 m across the guard.

**This one is already DONE as an authored Sculta source** -- the round's door
proof (`gear_sword_longsword`, 5 watertight parts, 0.296 x 1.062 x 0.066 m
measured, mounted on the real body through `wep_iron_sword`). The prompt is kept
so the reference can be regenerated if a mesh with more blade detail is wanted.

### 3. `wep_shield_round` -- warded round shield (target item `shield_round`)

> A round warded shield seen face-on to three-quarter: banded plank face under a
> steel rim, a central iron boss, and a ring of six cyan rune glyphs inset just
> inside the rim. 0.92 m across, 0.11 m at the boss.

The glyph ring is the class identity (the Warrior's ward). It must survive as
geometry or as an emissive material -- a plain disc reads as a placeholder again.

### 4. `wep_greatsword_runeblade` -- engraved greatsword (target item `wep_runeblade`)

> A two-handed greatsword: a broad wedge-section blade with a deep fuller, faint
> engraved runes running along the fuller, a straight quillon block, a long
> two-hand grip and a faceted pommel. 1.62 m overall, 0.13 m blade width.

### 5. `wep_hammer_bulwark` -- war hammer (target item `wep_hammer`)

> A one-hand war hammer: a square-section steel head with a flat striking face and
> a short rear spike, an iron langet, a wrapped haft and a ring pommel. 0.78 m
> overall, 0.19 m across the head.

### 6. `wep_staff_seer` -- totem staff (target item `wep_staff`, two-hand)

> A tall totem staff: a dark wooden shaft bound with three bronze sleeves, a
> carved bone bird skull lashed to the crown with a bead loop beneath it, and a
> short iron ferrule at the foot. 1.85 m overall, 0.14 m across the skull.

### 7. `armor_vanguard_plate` -- plate kit, Warrior (target: `armor_vanguard_*`)

> A full plate armour kit laid as a matched set: a breastplate with a raised
> central ridge, pauldrons with layered lames, articulated vambraces and
> gauntlets, a fauld of three lames with tassets, greaves and sabatons. Steel with
> a darker blue-black edge, a small cyan glyph on the breastplate's right side.
> Torso 0.70 m across the shoulders, 0.62 m tall.

Prompt note: the sheet shows this set being WORN and holding a sword and shield.
The crop keeps the body because the plate's shape is only legible on a body; the
prompt must say "the armour kit alone, no body, no weapon" or the mesh comes back
as a knight statue.

### 8. `armor_bulwark_plate` -- plate kit, Akkan Bulwark (target: `armor_bulwark_*`)

> A heavy Akkan plate kit: a broad barrel breastplate of brown-blackened steel with
> three gold bands, oversized pauldrons with gold rims, a segmented fauld, and
> sabatons with gold toe caps; the helm is a flat-visored great helm with a gold
> brow ridge. Shoulders 0.86 m, 0.70 m tall.

Same note as the Vanguard: kit only, no body, no shield.

## What a mesh round still has to decide (not settled here)

- **Where the armour pieces split.** One mesh per kit is fine for a look pass and
  wrong for equipment: `gear_breather` / `gear_chest` show the house shape -- one
  part per worn slot (`chest`, `legs`, `boots`, `bracers`), each its own record
  so `gear_model_id` on the item names the piece it replaces. A kit round should
  emit `armor_vanguard_chest`, `_legs`, `_boots`, `_bracers`, not one blob.
- **Whether the image-to-3D output is manifold enough for the door.** Sculta
  authored sources are watertight by construction; a photogrammetry-style service
  is not, and `probe_gear_library`'s volume/origin legs measure the result, not
  the intent. A service output that fails those legs is a retopo job, not a
  record.
- **The enemy and player-model half of the ask** is a different pipe (skinned
  bodies, rigs, animation clips) and is deliberately not in this brief.
