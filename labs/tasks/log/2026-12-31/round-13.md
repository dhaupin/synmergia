# Round: the HUD speaks, and a dead call becomes a gate (2026-12-05)

- **Six HUD widgets were focusable and silent.** `buff_bar`, `minimap`,
  `party_frames`, `target_frame`, `boss_health_bar`, `main_menu_bar` set
  `focus_mode = Control.FOCUS_ALL` and nothing else. They are not UIPanel
  subclasses, so the panel survey never saw them: a keyboard or screen-reader
  user tabbed onto the map, the party stack or the boss bar and heard nothing.
  Each names itself now, and the four that MOVE carry the number in the name at
  the single render point they already had ("Void Lord: 50 percent health", the
  effects row's FILTERED counts, the party roster size, the target's name and
  health, and "No target" when it empties).
- **A name set once at `_ready` is a name that goes stale**, so the legs drive
  the value and read the name back rather than asserting at build time.
  Negative controls fired: dropping `minimap`'s `apply_accessibility` fails the
  runtime leg, and dropping the `update_health` call leaves the bar announcing
  "Boss Name: 0 percent health" after a hit.
- **The seed receipt's manifest hash folded nothing.** `LoginService._compute_manifest_hash()`
  read `ZoneManager.get_loaded_zones()` -- a method no ZoneManager ever had --
  behind `has_method`, so it never raised and the loop walked an empty array.
  Two servers with different worlds signed the same hash.
  `ZoneManager.get_zone_ids()` is the one accessor and it is SORTED: Dictionary
  key order is insertion order, and registration order must not reach a content
  hash.
- **`test_ui_service_calls` is the class gate.** Every bare `<Autoload>.<method>(`
  in `res://ui`, `res://core` and `res://entities` is resolved against the LIVE
  autoload instance, so base classes and static shims answer for themselves.
  1522 calls, 0 offenders. Two lessons baked in: strip comments (the
  blacksmith's explanation of `PlayerManager.has_player()` read as a defect
  until they were stripped), and accept an adjacent `has_method("x")` guard as
  the documented defensive idiom -- the guard is what the gate asks for, and an
  UNGUARDED missing method is the bug. Positive control: injecting
  `GameManager.get_player_entity("x")` into `minimap.gd` fails the scan.
- **`test_world_manifest_hash`** pins the law on the spawned path: a new zone
  changes the hash, the same set is stable twice, ids come back sorted.
  Negative control: restoring the dead read fails "a new zone CHANGES the hash".
- Both gates are in the smoke set (plus ui/world), and the fleet packs were
  regenerated from `scripts/testsets.conf`.
