# T176-SYN-3CZ2M -- a visual PR carries frames, and the frames are taken one way

The standing item (S1): a change to terrain, a landmark, a prop family or a
panel is a claim about what is DRAWN, and a diff cannot show it. There is now
one script that takes the pictures, built from the parts the repo already had.

- **`scripts/gl_stage.sh` is the ONE staging owner.** `play_native.sh` and
  `shot_scene.sh` both source it (`gl_stage_env W H`, `gl_stage_run W H cmd`).
  `play_native.sh` was carrying its own copy of the Mesa staging plus a broken
  `REPO_ROOT=$(CDPATH=...)"` quote and a duplicated block; both went with the
  extraction (-90 lines, +8).
- **It stages the display too, because this sandbox has none.** No Xvfb, no
  root: the script apt-downloads the host's OWN suite (`--print-uris`, one
  package per query) into `/tmp/play-gl/root` and extracts it. Two traps paid
  for here and worth keeping: a hardcoded Ubuntu noble source was wrong twice
  (this host is Debian trixie, and a foreign suite links against a glibc it has
  not got) -- it now copies the host's sources; and a staged Xvfb invokes
  `XKB_BIN_DIR + "xkbcomp"` from a COMPILE-TIME path, so with no
  `/usr/bin/xkbcomp` the keymap compile is a fatal startup error. The fix that
  needs no root repoints that string in a COPY of the binary (`/usr/bin` ->
  `/tmp/b`, same byte count) rather than asking for a mount.
- **`scripts/shot_scene.sh`** walks the first-boot journey, places the body with
  `go_to` (never walks it), waits out any `Loading ...` overlay, settles, and
  copies the engine's own frame to `$OUT` (default `~/syn_shots/<date>/<lane>`,
  OUTSIDE the repo). Six fixed spots (`plaza village capitol pans causeway
  arch`), `--list` to print them, `--probe <name>` for a probe's own frames.
- **Door shape learned while proving it** (the AGENTS note said `action`; the
  live rows say otherwise): a surface row's spoken label is `name`, its verbs
  are `actions`, and a UI press is `{"id": ..., "verb": "activate"}`. The
  first-boot walk that works offline is `Start playing` -> `Continue offline`
  -> (`Create New` -> `Choose Human` -> `Play Warrior` -> `Enter World`) ->
  **`Play selected character`**, which is the stop that actually enters the
  world.
- **A slow verb is not a refusal.** Entering the world and `go_to` outlive the
  door's HTTP budget on lavapipe (504, measured at 1 fps); the driver decides on
  STATE, and a `see` that times out polls the capture dir for the PNG it still
  wrote.

Measured receipts (800x450, lavapipe, `SETTLE=15`): `plaza.png` 211,520 bytes
and `village.png` 206,393 bytes in `~/syn_shots/final/` -- a Meadowhaven plaza
frame with the HUD, minimap and quest tracker, and a village frame with the hero
and a Town Guard. Both read back with vision; neither is committed. An earlier
frame caught the login loading screen, which is why the overlay wait exists --
a frame of the loader is not a frame of the place. `capitol` (the 20 km monolith
view) still needs a second attempt at this frame rate; that is the honest state
of the heaviest spot, not a code defect.

Gates: `sh -n` clean on all three scripts; `tasks_gate.sh` PASS; the `smoke` set
27 passed / 0 failed (no GDScript changed, so the closure ceiling is untouched).
PR #574.
