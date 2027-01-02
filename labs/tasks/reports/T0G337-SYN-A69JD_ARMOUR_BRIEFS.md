# Armour briefs: two plate kits, split into the pieces a player wears (T0G337-SYN-A69JD)

The ask (dhaupin): carry the gear work forward -- the armour kits and the two
player-ready sets from the last briefs are the next batch, same crop-and-prompt
shape, then one real mesh proven through the pipe the way the iron sword was,
worn by something a player actually gets. Keep the no-image-service constraint
in mind and say plainly what is blocked on a key.

This file is that batch's reference half. The previous round
([`T0G2WA-SYN-9PF5E_GEAR_BRIEFS.md`](./T0G2WA-SYN-9PF5E_GEAR_BRIEFS.md)) briefed
eight objects as WHOLE kits; a kit is not a wearable. This round splits the two
armour kits into the pieces the equipment model actually has slots for, gives
each piece its own prompt and world size, and records what came back through the
door without an image service.

## What this round shipped, and what it did not

| half | state |
|---|---|
| The two kit crops | verified, 8/8 boxes land at 10-95 % ink (`python3 scripts/gear_crop_sheets.py --check`) |
| Per-piece briefs (this file) | 8 prompts with world sizes, targets and identity features |
| One real mesh through the door | **done, no image service**: `gear_armor_leather_chest`, 24 parts / 576 tris / lint clean, 0.438 x 0.505 x 0.340 m measured, mounted on the real body through `arm_leather_chest` |
| Its close-range art pass | **done** (T0G35H-SYN-1RHD1): stitched side seam + strap-joint buckle plate, 492 -> 576 tris, same door, same lint |
| The leather legs | **done** (T0G361-SYN-7GDZD): `gear_armor_leather_legs`, 21 parts / 604 tris / lint clean, **0.432 x 0.360 x 0.334 m measured**, worn by the smithy-sold `arm_leather_legs` |
| The leather boots | **done** (T0G393-SYN-QAKDN): `gear_armor_leather_boots`, 24 parts / 512 tris / lint clean, **0.165 x 0.420 x 0.305 m measured**, a mirrored PAIR off one asset, worn by the smithy-sold `arm_leather_boots` |
| The plate pieces themselves | **BLOCKED ON A KEY** -- see "What is blocked" below |

## The one thing the pipe proved without a key

The image-to-3D service is optional, and this round is the proof: a WEARABLE can
be authored in Sculta and go through the same door a service output would.
`gear_armor_leather_chest` is a leather jerkin -- a closed ring of four panels, two
shoulder straps, two belly lames, six brass studs and a belt -- built to the
armour fit law (centred on the attach point, front on sculta -Y) and imported by
`scripts/model_import.sh`. `probe_gear_library` mounts it on the real player body
through its item (17 meshes, one attachment) and pins its measured size.

**Why that item**: `arm_leather_chest` is level 1, `armor_type` leather, and it is
both carried by the bandit (`data/enemies/enemy_bandit.tres` `equipment_ids`) and
dropped by it (`data/loot_tables/loot_bandit.tres`). So the mesh is seen on a body
a player fights and lands in a player's bag in the first minutes -- the receipt
the round asked for, at the one tier every character reaches.

**What it replaced**: `gear_harness_canon`, a box. That is one of the
Minecraft-shaped stand-ins the whole lane exists to retire.

## What is blocked on a key, plainly

Two steps need the image service, and neither is faked here:

1. **The plate pieces.** The kits' look (layered lames, gold banding, a raised
   breastplate ridge, a cyan glyph) is a painted surface. Sculta's vocabulary is
   flat materials on polyhedra; authoring the Vanguard or Bulwark plate by hand
   gets the SILHOUETTE and not the surface, and a plate that reads as a grey box
   with a ridge is the placeholder problem again with more parts. A service run
   (`belt app run ...` with the cropped reference as `image_url`) produces the
   form; the door and the fit law are already in place for it.
2. **Any painted texture on any piece.** No service, no texture: the leather
   chest ships with sculta's own flat materials (leather, brass), which is honest
   at 0.4 m and wrong up close. A texture pass is a key-gated follow-up.

**The key** is an inference.sh account (`INFERENCE_API_KEY`), read by `belt`;
`.agents/skills/art-tooling/SKILL.md` sec. 1 carries the install and login lines.
A host with the Freebuff built-in image tool needs no key at all -- that host can
run these prompts today.

## The crop half: the kit boxes, and why there are no per-piece crops

`--check` today:

```
  armor_vanguard_plate          278x 307 ink= 47% ok
  armor_bulwark_plate           284x 598 ink= 60% ok
```

The two kit boxes are the reference for every piece below, and **a per-piece crop
is not worth authoring**: both kits are painted ON A BODY in a fighting stance
(the Vanguard with a sword and shield, the Bulwark with a hammer and tower
shield), so a sub-box around a thigh is a foreshortened thigh with a hand in
front of it. The crop's job -- "one object on a plain field" -- is done by the
PROMPT for these pieces, not by a tighter box. That is the same trap the weapon
round recorded from the other side: a gripped weapon and its hand are one
silhouette.

**Two facts the sheet settles, and one it contradicts:**

- The Vanguard kit is on `28_human_classes.webp` as a young human in grey-blue
  plate with a maroon tabard; the cyan glyph is on the SHIELD, not the breastplate.
  The old brief's "small cyan glyph on the breastplate's right side" is not in the
  sheet -- drop it or move it to the shield piece.
- The Bulwark kit is on `30_akkan_classes.webp`: brown-blackened steel with gold
  banding, oversized pauldrons with gold rims, a segmented fauld, sabatons with
  gold toe caps -- all visible.
- **The Bulwark's helm is NOT in the sheet.** The figure is bare-headed with
  braids. The old brief described "a flat-visored great helm with a gold brow
  ridge"; that is an invention, not a reference. Either author it from the
  description (and say so) or leave the kit helm-less. A prompt that describes an
  object the sheet does not hold is how a mesh nobody wants gets made.

## The style lock (unchanged, and it must not fork)

> Painted concept-sheet style, matte surfaces with fine material grain, restrained
> palette, crisp edge highlights, soft even studio light from the upper left, no
> outlines, no glow, no vignette, no text, no border. **One single object, isolated
> on a pure white background, three-quarter view, the whole object inside the frame
> with clean margin, no hands, no character, no ground shadow.**

Every armour prompt adds the same clause, because every kit reference is a worn
kit: **"the armour piece alone, no body, no weapon, no shield; hollow where the
body would be"**. A service asked for "plate armour" on a knight reference returns
a knight statue, and a statue cannot be worn.

## The eight pieces

Sizes are the AUTHORED world size, quoted in metres so the mesh is built at scale
1.0 rather than scaled later. Each piece is its own mesh and its own record, per
the slot split the equipment model already has (`gear_chest`, `gear_legs`,
`gear_boots`, `gear_bracers`, `gear_pauldrons_canon`).

### Vanguard kit (human Warrior plate) -- sheet `28_human_classes.webp`

| piece | mesh id | target record | authored size (w x h x d) |
|---|---|---|---|
| chest | `gear_armor_vanguard_chest` | `arm_guardian_chest` (Haven Wall Plate) | 0.46 x 0.50 x 0.30 m |
| legs | `gear_armor_vanguard_legs` | `arm_leather_legs` shape, new record | 0.42 x 0.36 x 0.32 m |
| boots | `gear_armor_vanguard_boots` | `arm_leather_boots` shape, new record | 0.16 x 0.42 x 0.30 m |
| bracers | `gear_armor_vanguard_bracers` | `arm_iron_armguards` shape, new record | 0.14 x 0.34 x 0.16 m |

**1. `gear_armor_vanguard_chest` -- breastplate**

> A human plate breastplate: a raised central ridge running collar to waist, a
> flared neck guard, an articulated waist skirt of two lames, steel with a darker
> blue-black edge and worn steel highlights. 0.46 m across the chest, 0.50 m tall.

Identity feature that must survive: **the central ridge**. Without it the piece is
a curved box.

**2. `gear_armor_vanguard_legs` -- fauld, tassets and greaves**

> A matched set of plate leg armour laid as a pair: a three-lame fauld at the top,
> two pointed tassets hanging over the thighs, cuisses with a knee poleyn and a
> greave to the ankle. 0.42 m across the hips, 0.36 m tall as laid.

**3. `gear_armor_vanguard_boots` -- sabatons and greaves**

> A pair of steel sabatons with a pointed toe plate and three articulated toe
> lames, over a short greave. 0.16 m across one foot, 0.42 m tall as laid.

**4. `gear_armor_vanguard_bracers` -- vambraces and gauntlets**

> A pair of steel vambraces with a hinged cuff and a small winged elbow cop, plus
> articulated finger gauntlets. 0.14 m across one forearm, 0.34 m tall as laid.

### Bulwark kit (Akkan heavy plate) -- sheet `30_akkan_classes.webp`

| piece | mesh id | target record | authored size (w x h x d) |
|---|---|---|---|
| chest | `gear_armor_bulwark_chest` | `arm_starmetal_bulwark` shape, new record | 0.56 x 0.54 x 0.36 m |
| pauldrons | `gear_armor_bulwark_pauldrons` | `arm_bulwark_pauldrons` (exists, level 10) | 0.86 x 0.30 x 0.40 m |
| legs | `gear_armor_bulwark_legs` | new record | 0.50 x 0.38 x 0.36 m |
| boots | `gear_armor_bulwark_boots` | new record | 0.20 x 0.44 x 0.34 m |

**5. `gear_armor_bulwark_chest` -- barrel breastplate**

> A broad barrel breastplate of brown-blackened steel crossed by three gold bands,
> a heavy collar, and a segmented lower fauld. 0.56 m across the chest, 0.54 m tall.

Identity feature that must survive: **the three gold bands**. They are the kit's
read at any distance.

**6. `gear_armor_bulwark_pauldrons` -- oversized gold-rimmed pauldrons**

> A pair of oversized layered pauldrons with gold rims and a scalloped lower lame.
> 0.86 m across the pair, 0.30 m tall.

**7. `gear_armor_bulwark_legs` -- segmented fauld and greaves**

> A segmented plate fauld of four lames over a pair of heavy cuisses with knee
> cops and greaves. 0.50 m across, 0.38 m tall as laid.

**8. `gear_armor_bulwark_boots` -- gold-toed sabatons**

> A pair of heavy sabatons with gold toe caps and a thick ankle cuff. 0.20 m
> across one foot, 0.44 m tall as laid.

## What a mesh round still has to decide

- **Every plate target above is currently UNREACHABLE.** `arm_guardian_chest`
  (level 10) and `arm_bulwark_pauldrons` (level 10) are named by no vendor, quest,
  recipe, loot table or class kit -- grep finds them only in their own record. A
  mesh pointed at a record nobody can obtain is a placeholder nobody lost, which
  is the inverse of the law this lane follows. The plate round needs a DATA
  decision first: which vendor, quest or recipe hands a level-10 plate kit out.
  The leather chest dodged this entirely by dressing the level-1 item the bandit
  already carries and drops.
- **A kit is a look; a set is four records.** Split before modelling, or the mesh
  is a statue: the split is the one the equipment model already uses, and the
  briefs above are per piece for that reason.
- **Manifoldness is the door's question, not the artist's.** Sculta output is
  watertight by construction; a photogrammetry-style service output is not, and
  `probe_gear_library`'s volume/origin/mount legs measure the result rather than
  the intent. A service output that fails those legs is a retopo job.
- **The painted surface is a second pass.** The leather chest ships with flat
  sculta materials; so will any plate piece authored by hand. Texture is the
  key-gated half (see "What is blocked").

## The close-range pass (T0G35H-SYN-1RHD1)

The first chest read as a plain box at a metre. Two details fix that without
touching the silhouette, the fit law or the budget:

| detail | geometry | tris |
|---|---|---|
| stitched seam, LEFT side panel | a raised leather ridge 0.012 m proud, 0.04 m wide, 0.44 m tall (the panel's full height), with **four thread bars** across it, 0.06 m long and 6 mm of relief | 12 + 4 x 12 |
| closure plate, LEFT strap joint | a brass plate 0.09 x 0.014 x 0.06 m straddling the joint at z = 0.23, with **two rivets** | 12 + 2 x 12 |
| the right strap's stud | **removed** -- it sat exactly where the plate goes, and one part cannot be two | -12 |

**Budget: 492 -> 576 triangles (+17 %), 17 -> 24 parts, lint clean, 0 findings.**
Measured size 0.420 x 0.505 x 0.340 -> **0.438 x 0.505 x 0.340 m** (the seam adds
18 mm to the left); the size pin in `probe_gear_library` moved with it, and the
real-body mount still reports one attachment.

Two things the render settled:

- **Thread lies ON the seam, it does not stick out of it.** The first cut
  protruded 14 mm and read as four pins in the silhouette; 6 mm reads as stitches.
- **The plate is deliberately ASYMMETRIC.** A closure plate is one closure, not a
  matching pair -- the right strap keeps its stud, so the two shoulders read as
  "fastened on this side", which is what a jerkin does.

Still true, and still the key-gated half: the piece ships with sculta's own flat
materials. A stitched seam is geometry, not a texture; a *woven* leather surface
is a texture pass, and that needs the image service.

## Handoff to the Data lane: the plate records have no source

The plate round must not model for a record nobody can obtain. As of `cairn`
`6ef7ebeb`, three PLATE (`armor_type = 4`) records at level 10 are named by
nothing -- no vendor catalogue, quest reward, recipe, loot table, starter kit or
class starting equipment. `grep -rl <id> game/data --include=*.tres` finds each
one only in its own record file:

| record id | display name | level | rarity | slot | model it currently wears | references |
|---|---|---|---|---|---|---|
| `arm_guardian_chest` | Haven Wall Plate | **10** | 2 (epic) | 2 CHEST | `gear_armor_chest_canon` | **none** |
| `arm_bulwark_pauldrons` | Bulwark Anchor Plate | **10** | 2 (epic) | 6 SHOULDERS | `gear_pauldrons_canon` | **none** |
| `arm_warden_chest` | Warden Lockplate | **10** | 2 (epic) | 2 CHEST | `gear_armor_chest_canon` | **none** |

**What a Data fix needs to supply** (either is enough for one plate piece):

1. a **vendor row** -- e.g. `vendor_smithy_iron.tres` (which already sells
   `arm_iron_mail_chest` at quantity 2) or a Haven armorer, at a price that fits a
   level-10 epic; or
2. a **loot drop** -- e.g. a bandit-captain or Haven-guard table, the way
   `arm_leather_chest` is already on `loot_bandit`.

**Two cheaper paths the Data lane may prefer, both already reachable:**

- `arm_starmetal_bulwark` (level 18, mythic) is produced by
  `recipe_starmetal_bulwark.tres` and dropped in `loot_black_market_depths.tres`
  -- so the BULWARK CHEST could dress a reachable record today, at the cost of
  moving the kit from level 10 to 18.
- The Vanguard chest's slot is shared with `arm_guardian_chest` (unreachable) and
  `arm_starmetal_bulwark` (reachable), so the same choice exists there.

**A kit is four pieces, and one source fixes one piece.** If the intent is a whole
set, the Data row should name all four slots (chest / legs / boots / bracers) or
the plate round will model three meshes nobody can wear.

**Until that lands, this lane stays on the art pass** -- not on the plate.

## The leather legs (T0G361-SYN-7GDZD)

The second piece of the leather kit, built to the legs row of this brief and
through the same door.

| fact | value |
|---|---|
| authored world size (this brief, legs row) | 0.42 x 0.36 x 0.32 m |
| **measured** | **0.432 x 0.360 x 0.334 m** (x +12 mm, y exact, z +14 mm) |
| **part count** | **21** |
| **triangles** | **604** (the chest is 576, so the family holds) |
| lint | clean, 0 findings |
| door | `scripts/model_import.sh ... --kind 1`, same as the longsword and the chest |
| item that wears it | `arm_leather_legs` (Leather Legguards, level 3, **sold by `vendor_smithy_iron`**) |

**The shape** is a leather fauld of stitched lames, not two trouser legs: a hip
band with two brass rims, a buckle and tongue at the front, two front lames
with four brass studs, two side panels, a back panel, two straps over the
lames, a rivet on the RIGHT and the stitched seam with three thread bars on the
LEFT. That is the chest's language one slot down, and it is the shape the canon
`gear_legs` ("Steel Tassets", 0.383 x 0.417 x 0.315 m) already established.

**The fit law did not move.** Origin at the attach point inside the hip band,
`attach_bone = "hips"`, `gear_fit = GIRTH`, `gear_region = "hip"` -- the canon
`gear_legs` law, restated in the source header rather than invented. The item
record was already authored that way; only `gear_model_id` changed.

**Two lint lessons worth carrying into the plate round**, both caught by the
evaluator on the first two cuts:

- **A bevel pulls a face IN, so a part that butts against it interpenetrates.**
  The seam ridge was beveled at 3 mm and the thread bars, placed flush with the
  unbeveled plane, crossed into it (3 x `PART_INTERSECTION`). A thin detail
  strip stays unbeveled -- that is also what the chest does.
- **Thread bars sit OUTSIDE the ridge, not inside it.** My first placement put
  the bars in the ridge's own x span (`-0.212..-0.206` against a ridge at
  `-0.212..-0.200`), which is a volume overlap, not a seam. A stitch bar starts
  where the ridge ENDS and runs outward.

Both are the same class of mistake: a butt joint is a *face* meeting a *face*,
so every offset has to be computed from the face the part actually touches.

## The leather boots (T0G393-SYN-QAKDN)

The third piece of the leather kit, built to the boots row of this brief and
through the same door.

| fact | value |
|---|---|
| authored world size (this brief, boots row) | 0.16 x 0.42 x 0.30 m |
| **measured** | **0.165 x 0.420 x 0.305 m** (x +5 mm, height exact, depth +5 mm) |
| **part count** | **24** |
| **triangles** | **512** (chest 576, legguards 604 -- the family holds) |
| lint | clean, 0 findings **on the first build** |
| door | `scripts/model_import.sh ... --kind 1` |
| item that wears it | `arm_leather_boots` (Leather Boots, level 2, **sold by `vendor_smithy_iron`**) |
| mount | ONE asset on `foot_l`, `gear_fit = BONE`, `gear_pair = true` -- the skeleton spec mirrors it onto `foot_r` |

**The shape**: a sole, a stitched welt, the vamp, a tall shaft, a folded cuff
with a brass rim, a heel counter, an instep strap with its buckle, a lace
placket with three thread bars and six brass eyelets, three thread bars across
the toe, and two rivets on the cuff.

**The fit law did not move, and the pair is the reason this slot is different.**
The canon `gear_boots_canon` authors a SINGLE boot with `attach_bone "foot_l"`,
`gear_fit BONE` and `gear_pair true`; the mirror bone comes from
`rigstruct/skeleton.json`, not from the model. So the file authors one boot and
the item record's `gear_pair` makes the pair -- the probe's own leg says it
back: *"is a pair: two attachments on ["foot_l", "foot_r"]"*. **Do not author
two boots in the mesh**: a mirrored asset would then mirror into four.

The origin is the ANKLE, which is the frame the canon boot uses (sole 0.08 m
below it, shaft to 0.34 m above it) -- `GearMount` scales the whole thing by the
foot bone's length ratio from there.

**The lesson this slot adds to the family notes**: a PAIRED slot is not a
symmetric piece of one body. Everything that must read as "the outside of each
boot" belongs in the single asset only if it is on the boot's own midline; an
asymmetric detail placed on one side mirrors to the other side of the matching
boot, which is why the lace placket, the eyelets and the toe seam all sit on the
midline here and only the cuff rivets are mirrored pairs.

## The bulwark pauldrons (T0G3W0-SYN-YTKTP)

The FIRST plate piece, built to the pauldrons row of this brief and through the
same door. It is the first piece of the kit a player can actually BUY: the Data
lane gave `arm_bulwark_pauldrons` a real source in T190-DATA-99PKF.

| fact | value |
|---|---|
| authored world size (this brief, pauldrons row) | 0.86 x 0.30 x 0.40 m, "0.86 m across the pair, 0.30 m tall" |
| **measured, in the asset's own frame** | **0.400 x 0.400 x 0.300 m** -- 0.40 across the shoulder, 0.40 front to back, 0.30 tall |
| **measured, WORN on human/male** | **pair spans 0.884 m** across the shoulders, 0.355 m tall, 0.422 m deep (the brief's 0.86, within 24 mm) |
| **part count** | **23** |
| **triangles** | **596** (chest 576, legguards 604, boots 512 -- the family holds) |
| lint | clean, 0 findings (13 interpenetrations on the first build, all closed by moving parts to butt joints) |
| door | `scripts/model_import.sh ... --kind 1` |
| item that wears it | `arm_bulwark_pauldrons` (Bulwark Anchor Plate, level 10, plate) |
| **where a player gets it** | Dagr, `npc_highlands_quartermaster` ("Highlands Horde Stores"), `min_rank 2` = Gate-Warden -- `data/npc_offerings/vendor_quartermaster_akkan.tres` |
| mount | ONE asset on `clavicle_l`, `gear_fit = BONE`, `gear_pair = true` -- the skeleton spec mirrors it onto `clavicle_r` |

**The shape**: a dark cap with a raised crest, three gold rims, two lames below
it, four scalloped teeth under the lower lame, an inner neck lip, a strap with
its buckle, and five rivets. The two identity features of the brief survive at
any distance: **the gold rims** and **the scalloped lower lame**.

**Two sizes, and why both are stated.** The brief authors "0.86 m across the
pair", and no single asset can show a pair: `gear_pair` mounts the SAME asset on
both clavicles. So the asset is one pauldron (0.40 across the shoulder -- the
pair span minus the 0.12 m between the clavicle heads) and the pair span is a
MEASUREMENT of what is worn. `probe_gear_library` pins both: the file's
0.400 x 0.400 x 0.300 m and the worn 0.86 m (got 0.884).

**The lesson this slot adds: the clavicle frame is not the torso frame.**
A `BoneAttachment3D` inherits the BONE's basis, and the chest bone is identity
while the clavicle is not. Measured on the real human/male body
(`get_bone_global_pose`):

| bone | origin | local X | local Y | local Z |
|---|---|---|---|---|
| `clavicle_l` | (0.060, 1.467, -0.052) | world +Z (front) | world +X (**outboard**) | world +Y (up) |
| `chest` | (0.000, 1.299, -0.028) | world +X | world +Y | world +Z |

So the leather chest is authored with sculta x = width and sculta z = height,
while a pauldron must be authored with sculta z = OUTBOARD and sculta y = DOWN.
A shoulder piece authored in the torso frame runs its height along the arm. The
source header records this table so the next shoulder piece does not rediscover
it.

**The origin is the clavicle head, and the shell hangs outboard of it.** The
canon `gear_pauldrons_canon` is centred on the origin (0.20 wide at a bone
0.06 m off the spine), so it sits over the collarbone rather than on the
shoulder. This piece starts 0.03 m inboard and runs 0.37 m outboard: the attach
point stays INSIDE the bounds (the probe's "holds the origin inside its bounds
(the attach point)" leg) while the shell rides the deltoid.

**The fit law did not move**: one asset, `attach_bone "clavicle_l"`,
`gear_fit BONE`, `gear_pair true`, mirrored by `rigstruct/skeleton.json`. The
probe says it back: *"is a pair: two attachments on ["clavicle_l",
"clavicle_r"]"*.

**Pins that moved with the facts**: the gear model folder 30 -> 31 records, the
registry 124 -> 125, `gear_pauldrons_canon` wearers 7 -> 6 (this item left the
canon box), `gear_armor_bulwark_pauldrons` 1.
