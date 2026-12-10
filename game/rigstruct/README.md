# rigstruct

One rig, one clip vocabulary, one emote contract -- for every body in the game,
built in Blender, graded by a validator that needs neither Blender nor Godot.

`rigstruct` lives inside `game/` today so the runtime can read it at
`res://rigstruct/`. It is written to be lifted out into its own project later
(and published as a package), which is why the neutral part imports nothing
from the game and the Godot part is one thin adapter.

## The four files that matter

| file | owns | read by |
|---|---|---|
| `skeleton.json` | the canonical bones, their parents, rest offsets, the gear `fit_bones` slots and the named bone groups | `validate.py`, the Blender builder, `RigStruct` (runtime) |
| `clips.json` | the canonical clip catalog AND the selection contract: id, `kind` (loop/one_shot), locomotion speed band, one-shot priority + interrupts, frame span, the bones each clip drives | `validate.py`, the Blender builder, `RigStruct`, `RigAnimator` |
| `emotes.json` | the social verbs: id, verb, clip, label, loop, interruptible, cooldown | `RigStruct`, `EmoteService` |
| `validate.py` | the conformance law over a `.glb` (stdlib only) | CI, a laptop, the Blender builder after export |

## The contract a body must satisfy

1. **Skinned.** A rigid mesh parented to a bone cannot deform; a clip would
   slide the whole body. A body with no `skins` is refused.
2. **The 20 canonical bones, all of them.** `root, hips, spine, chest, neck,
   head, clavicle_l/r, upper_arm_l/r, lower_arm_l/r, hand_l/r, thigh_l/r,
   shin_l/r, foot_l/r`. The list is **closed**: an extra bone is a violation
   (add it to `skeleton.json` deliberately, or drop it), because "a richer
   skeleton" is how two models stop being the same rig.
3. **The canonical hierarchy.** Each bone hangs from the parent the spec
   names. A flat skeleton (every joint under the armature) still animates
   simple clips, but it is not this rig and it is refused.
4. **The eight canonical clips:** `idle`, `walk`, `run`, `attack`, `cast`,
   `hurt`, `emote_wave`, `emote_bow`. The three loops are locomotion states
   and carry the speed band they cover; the five one-shots carry a priority
   and an `interrupts` flag. A body may carry MORE clips (they are reported
   as notes), never fewer.
5. **Clips that animate.** A clip whose samplers all sit at t=0 (or a name
   with no channels at all) is refused: it exists only as a name.
6. **Every animated channel targets a skin joint.** A clip that animates the
   armature object itself is a clip that moves nothing.

The selection contract is data too. `idle` covers 0-0.5 m/s, `walk` 0.5-7.5
(the globe body's authored walk speed is 6.0) and `run` 7.5 and up (its sprint
is 9.3); the bands must tile 0..infinity with no gap, because a speed that
falls in a gap would animate nothing. One-shots rank `hurt` 40 > `cast` 30 >
`attack` 20 > emotes 10, and only `hurt` declares that it interrupts -- a
swing never cuts a cast. `RigAnimator` (`game/core/rig/rig_animator.gd`) is
the only reader: a threshold written in gameplay code is a second copy of
this document, and `test_rig_animator` proves it by mutating the record and
watching the selection move.

Clips are **never aliased per body type**. A female body plays the same
`walk` as a male one: body type is proportions, not a second clip set. That
rule is what keeps gear, emotes and combat timing body-type-independent.

## Grading a model

```
python3 game/rigstruct/validate.py game/data/models/players          # a directory
python3 game/rigstruct/validate.py --json --allow-missing-clips x.glb # survey mode
```

Exit 0 = conforms, 1 = violations (each names the model, the bone or clip and
what was expected), 2 = bad invocation or an unreadable spec.
`--allow-missing-clips` downgrades a missing canon clip to a note, for
surveying bodies that predate the catalog; the hierarchy and the bone set are
still graded strictly.

## Building a fixture (no art required)

```
blender --background --factory-startup \
  --python game/rigstruct/blender/build.py -- --out /tmp/rigstruct_fixture/rigstruct_fixture.glb
```

`blender/build.py` reads the same two documents, builds a 20-bone armature, a
box per bone weighted 1.0 to it, one action per canonical clip, exports one
GLB with every action named, and then grades the result with `validate.py`.
It is the pipeline's own receipt: if it prints `RIGSTRUCT_FIXTURE OK`, the
documents, the builder and the validator agree.

It takes `--height-scale` so a body type can be built from the same rig
without touching a bone name.

## The runtime side

- `game/core/rig/rigstruct.gd` (`RigStruct`) loads the three documents once
  and answers bone / clip / emote / fit-bone lookups. Unknown ids return `{}`
  and record a **named** refusal in `last_refusal`.
- `game/core/rig/emote_service.gd` (`EmoteService`) owns the emote rules:
  resolve the verb, refuse unknown ones with the known list, enforce the
  authored cooldown, refuse to start an emote while a non-interruptible one
  is playing, and refuse **by name** when the body does not carry the clip.
  It plays through `PlayerBodyModel.find_animation_player`, the one door to a
  body's AnimationPlayer.
- The chat surface (`ui/components/chat_ui.gd`, `/me`) routes through
  `EmoteService`; `ChatService.send_emote` sends the chat line only once the
  emote actually started, so a refusal is never announced to the room as if
  it happened.

## Extraction contract (what moves, what stays)

**Moves:** the three `.json` documents, `validate.py`, and `blender/`. They
have no dependency on Godot, on this game's services, or on each other's
internals -- `validate.py` is stdlib only, and `blender/` needs Blender only
to build.

**Stays:** `game/core/rig/*.gd` (the Godot adapter) and the gear-fit
consumer. They are the seam: a consumer supplies a skeleton, asks for a clip,
and gets a refusal string back.

**The npm shape later:** the documents are already data; the package would
export the skeleton constants, a `validate(body)` that takes a GLB buffer, and
a `fitBone(slot)` lookup, with the Blender builder shipped as an optional
`bin`. The one thing to invert first is that `EmoteService` is instantiated by
the chat surface -- in a package the emote runtime should subscribe to an
event, not be called directly (see the note in `emote_service.gd`).

## Current state (2026-12-06, later the same day)

`python3 game/rigstruct/validate.py game/data/models/players` answers
**6/6 conform**: twenty bones, eight clips, 276 triangles per body, for all
three species in both body types.

That is new. The first run refused every shipped body and was right: each
carried 21 joints (the 20 canon plus a stray `Bone` that
`bpy.ops.object.armature_add()` seeds) and `head`, both upper arms, both hands
and both thighs hung off the armature root instead of their parent bone. The
canon generator now builds its armature from data
(`bpy.data.armatures.new` + `objects.new`), not from that operator, and the six
bodies were regenerated (byte-identical on a second run, so the generator is
deterministic).

The other generators (`gen_enemy_models.py` and the five legacy single-model
scripts) still call `armature_add`; their rigs are not canon, so they violate
nothing here, and the hygiene sweep (`validate.py --no-stray-bones`) is what
catches their leftover bone instead.

## Building a body for this rig

`scripts/gen_player_models.py` is the reference consumer: it reads body profiles
from `game/data/body/profiles.json`, builds the armature the spec names, weights
one bone per part, authors the eight clips, and exports one GLB per profile. A
contributor's path from a clean clone (install, generate, import, grade) is in
[CONTRIBUTING.md](../../CONTRIBUTING.md#models-rigs-and-animation).
