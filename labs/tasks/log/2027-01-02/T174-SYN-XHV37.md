# T174-SYN-XHV37 -- one ground-seat law, and the capitol belt that stood 9 km off it

A prop is placed at a DIRECTION; the ground law says how high the DRAWN ground
stands there. Two hand-set shapes had survived that law in `village_props`:
a WORLD anchor written into a node whose parent already stands somewhere (the
capitol's ankh, moon gate, bout stones and Concord shrine measured
8,913.8-9,039.6 m off the capitol -- the round-29 pier shape one door over),
and the up written from the world radial under a rotated parent.

`core/world/ground_seat.gd` is the ONE helper -- `seat_h`, `world`,
`local` (it adds `SeatLaw.planet_center_of` before `to_local`, because the
floating origin puts the world root a whole radius from the world origin),
`radial_basis` / `radial_basis_local`, and `residual` for a reader that has to
judge a seat. `village_props` uses it at all four belt sites and drops its
private `_align_radial` copy of the frame law.

`tests/probe_ground_riding.gd` (world set) is the gate, and it grades the LAW
rather than a hand-set Y:

- A -- 19 named props re-derive onto the walk law (residual 0.00 m), with the
  two authored offsets declared as bands (`ArenaGateway` +1.00 m, the trigger
  volume's lift; `PierBeacon` +1.97 m, it stands on the pier deck).
- B -- the four authored pads are verified as features of the LAW, so a prop
  standing on one reads the law like anywhere else: the plaza flat (spread
  0.00 m), the graded capitol bench (3.65 m, with a 110.4 m natural-relief
  control beyond it), the cove's shelf profile (1.43 m) and the atoll's rise
  (130.4 m).
- C -- negative control: a hand-set seat fails by the law's own height
  (-28.0 m); the helper's seat passes at -0.000 m.
- D -- a static ratchet over 603 shipped scripts: no script seats content on a
  globe without reading a ground law (allowlist: the helper itself and three
  script-local discs -- a minimap bake, a chat ring, a mote ring).

Fail-first: reverting the builder reproduces exactly the four residuals
(+9,029.1 / +8,962.3 / +9,039.6 / +8,913.8 m; 45 passed, 4 failed).
`probe_starter_village`, `test_prop_ground_agreement`, `test_world_orientation`,
`test_npc_stand`, `test_body_seat_law` and `test_village_look` stay green;
`--lint-sets` OK, fleet packs regenerated, tasks gate PASS. PR #562.

Found on the way: cairn itself measured 129,811 lines against
`test_autoload_audit`'s 129,800 ceiling (#561 landed 11 lines past it), which
reddened every PR's `godot (g5)`. The fix landed on cairn in #557 (129,850),
and this branch carries no closure cost -- the seat helper is reached by
`load()`, not `preload()`.
