# SYN #513 -- `test_export_texture_quality`: the verdict

Issue #513 asked for a verdict or a pinned exemption with a stated reason.
**Verdict: PASS.** No exemption is needed.

## Why the question was open

The test grades `game/export_presets.cfg` (Web presets must force VRAM
compression and stream terrain/audio/GLBs; native presets must do neither) plus
the dead-web-asset guards. It has been in `[smoke]` -- the gate every change
pays -- since #342, but no round had recorded its own answer, so "is it green
on cairn" was folklore.

## Receipt

Through the ONE runner (`JOBS=2 GODOT_BIN=~/tools/godot/godot sh
scripts/godot_test_runner.sh test_export_texture_quality`, wall 7 s):

```
[runner]    PASS test_export_texture_quality
[runner] 1 passed, 0 failed (0 unresolvable names)
```

Direct run (`--script res://tests/test_export_texture_quality.gd`): **34
PASSED, 0 FAILED, exit 0**, including:

```
PASSED: Web preset 'Web' forces VRAM compression (for_desktop=true)
PASSED: Web preset 'Web' streams terrain from R2 (terrain excluded from pck, #342)
PASSED: Web preset 'Web' streams audio from R2 (audio excluded from pck, #336)
PASSED: Web preset 'Web' streams actor GLBs from R2 (only *.glb excluded, ModelData records stay packed, #336)
PASSED: Web preset 'Web Default' forces VRAM compression (for_desktop=true)
PASSED: dead-web-asset guard: res://ui/textures/classes/card_*.webp (18 files) has no runtime reader
```

## Where the verdict is enforced

`scripts/testsets.conf` line 21: `test_export_texture_quality` is in `[smoke]`,
so `godot-ci.yml` runs it on every PR (smoke + the area set from
`scripts/test_select.sh`). No `godot-ci.yml` change is proposed: the test is
already inside the gate, and the receipt above is what the issue asked for.

If a future Web preset edit turns it red, the failing line names the preset and
the key, and the fix is one line in `game/export_presets.cfg`.
