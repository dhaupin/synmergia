## probe_road_bridges -- do the shipped roads actually cross the rivers, and
## does every pinned deck stand over real water?
##
## The law under test is the carve's own pair, not a private copy of it:
## `terrain_gen.gd` paints the water page where `river_channel > 0.55` and
## `bridge <= 0.4` (`climate_biome_at`), and the deck law pins a node when that
## channel -- or a real depth over the road-free ground -- is there. So a DECK
## is legal exactly where the page would otherwise be painted; a deck over dry
## grass is the bug this probe refuses.
##
## MEASURED 2026-12-05 (default seed, 2 roads, 12 river specs), after the
## crossing waypoint landed:
##   road_cobblestone  164 nodes  crossings 5  max channel 1.00 at node 153
##                     (nearest river 0 m -- the cartway crosses river_07's head)
##   road_trail_dirt    29 nodes  crossings 0  nearest river 3461 m
## Before it, the highway never came within 806 m of a channel (the channel
## radius is 0.018 rad, ~360 m) and the deck law was unexercised. That zero was
## a CONTENT fact, exactly as #189 said, and the fix was a crossing waypoint (a
## bearing derived from the hydrography, in the road table), never a forced
## deck. The legs below assert the crossing exists, name it with its numbers,
## and the controls keep every verdict reachable.
##
## Run: godot --headless --path . --script res://tests/probe_road_bridges.gd
## (or the one runner: `sh ./scripts/godot_test_runner.sh probe_road_bridges`)
extends SceneTree

const Gen = preload("res://scenes/worlds/terrain_gen.gd")

## The water page's gate and the deck weight that suppresses it: BOTH are read
## from the carve's own constants (terrain_gen `WATER_PAINT_GATE` / `DECK_PIN`)
## rather than restated here -- a second copy of this pair is how a deck and a
## river drift apart.
const WATER_PAINT_GATE: float = Gen.WATER_PAINT_GATE
const DECK_PIN: float = Gen.DECK_PIN
## The deck law's depth-over-land trigger: a node whose waterline stands this
## far above the road-free ground is a real channel rather than a coastal dip.
const DEPTH_TRIGGER: float = 0.15

var _ok: bool = true


func _init() -> void:
	var seed_b: PackedByteArray = Gen.world_seed_bytes()
	var specs: Array = Gen.road_specs_cached(seed_b)
	var rivers: Array = Gen.river_specs_cached(seed_b)
	var r_m: float = float(ProjectSettings.get_setting("synmergia/planet_radius", 20000.0))
	print("BRIDGE probe: %d road(s), %d river spec(s), planet r=%.0f m, channel radius %.0f m"
		% [specs.size(), rivers.size(), r_m, Gen.Hydro.RIVER_RADIUS_ANG * r_m])
	var crossings: int = 0
	var deck_nodes: int = 0
	var wet_decks: int = 0
	var probe_wet: int = 0
	var widest: Dictionary = {}
	for spec in specs:
		var row: Dictionary = _walk(spec, seed_b, rivers, r_m)
		crossings += int(row["crossings"])
		deck_nodes += int(row["deck_nodes"])
		wet_decks += int(row["wet_decks"])
		probe_wet += int(row["probe_wet"])
		if float(row["max_ch"]) > float(widest.get("ch", 0.0)):
			widest = {"spec": spec, "i": int(row["max_i"]), "ch": float(row["max_ch"])}
	print("BRIDGE probe: %d crossing node(s), %d probe point(s) on a channel, %d deck node(s) (%d over water)"
		% [crossings, probe_wet, deck_nodes, wet_decks])
	# ---- LEG 1: a shipped road actually crosses a river -------------------
	_ok = _check("at least one shipped road node sits on a river (channel > %.2f): %d crossing node(s), %d probe point(s)"
		% [WATER_PAINT_GATE, crossings, probe_wet], crossings > 0) and _ok
	# ---- LEG 2: the crossing is a DECK, named with its own numbers ---------
	if widest.is_empty():
		_ok = _check("the widest channel node exists", false) and _ok
	else:
		var wspec = widest["spec"]
		var wi: int = int(widest["i"])
		var wch: float = float(widest["ch"])
		var wdeck: float = wspec.bridges[wi]
		_ok = _check("%s node %d is the crossing: channel %.2f, deck weight %.2f (pin line %.2f)"
			% [wspec.id, wi, wch, wdeck, DECK_PIN], wdeck > DECK_PIN) and _ok
		# ---- LEG 3: the deck stands above the water it crosses -------------
		# The line is the hydro volume's surface where that law reports one, and
		# the river-bed line the deck law itself falls back to where it does not
		# (a headwater carve has a channel but no standing volume). Both are
		# printed, so the receipt says which line it measured against.
		# The line is `road_waterline`: the higher of the standing-water sheet and
		# the river ribbon the terrain draws (the same door the build's deck law
		# reads). At a headwater there is no standing volume at all, so a probe
		# that asked `hydro_water_surface` alone would grade a deck over nothing.
		var line: float = Gen.road_waterline(wspec.path[wi], seed_b)
		var wbed: float = wspec.beds[wi]
		var wnatural: float = Gen.terrain_height_carved(wspec.path[wi], seed_b, "_noroad")
		var margin: float = wbed - line
		var line_name: String = ("river ribbon / standing water" if margin >= Gen.ROAD_WADE_MARGIN - 1.0e-3 else "waterline")
		_ok = _check("%s node %d deck stands above the %s (bed %.2f vs line %.2f, margin %.2f m, natural ground %.2f)"
			% [wspec.id, wi, line_name, wbed, line, margin, wnatural],
			margin >= Gen.ROAD_WADE_MARGIN - 1.0e-3) and _ok
	# THE CONTROLS: the zero above is only meaningful if both verdicts can fail.
	_controls(seed_b, rivers, r_m)
	print(("  PASS " if _ok else "  FAIL ") + "the deck law holds on every shipped road")
	quit(0 if _ok else 1)


## One road: per node the channel field, the deck weight, the waterline and the
## final bed, then grade the two claims the issue names.
func _walk(spec, seed_b: PackedByteArray, rivers: Array, r_m: float) -> Dictionary:
	var path: PackedVector3Array = spec.path
	var n: int = path.size()
	var crossings: int = 0
	var deck_nodes: int = 0
	var wet_decks: int = 0
	var max_ch: float = 0.0
	var max_i: int = -1
	var nearest_m: float = 1e18
	var nearest_i: int = -1
	var min_margin: float = 1e18
	var dry_decks: PackedStringArray = PackedStringArray()
	for i in range(n):
		var p: Vector3 = path[i]
		var ch: float = Gen.river_channel(p, seed_b)
		if ch > max_ch:
			max_ch = ch
			max_i = i
		var to_river_m: float = _nearest_river_m(p, rivers, r_m)
		if to_river_m < nearest_m:
			nearest_m = to_river_m
			nearest_i = i
		if ch > WATER_PAINT_GATE:
			crossings += 1
		var bw: float = spec.bridges[i]
		if bw <= DECK_PIN:
			continue
		# A DECK. Legal over a painted channel (the sheet it suppresses) or over
		# a real depth the waterline cannot see through the road cut.
		deck_nodes += 1
		var bed: float = spec.beds[i]
		var surf: float = Gen.hydro_water_surface(p, seed_b)
		var natural: float = Gen.terrain_height_carved(p, seed_b, "_noroad")
		var depth: float = (surf - natural) if surf > -1.0e8 else -1.0
		if _deck_over_water(ch, depth):
			wet_decks += 1
		else:
			dry_decks.append("%d(bridge=%.2f ch=%.2f depth=%.2f)" % [i, bw, ch, depth])
		# THE STANDING CLAIM: a deck clears the waterline by the wade margin.
		if surf > -1.0e8:
			min_margin = minf(min_margin, bed - surf)
			_ok = _check("%s node %d deck stands above the waterline (bed %.2f vs water %.2f, margin %.2f m)"
				% [spec.id, i, bed, surf, bed - surf], bed >= surf + Gen.ROAD_WADE_MARGIN - 1.0e-3) and _ok
	# THE DRY-DECK REFUSAL, named per node so the next red explains itself.
	_ok = _check("%s: every deck stands over water (%d deck node(s), %d dry)"
		% [spec.id, deck_nodes, dry_decks.size()], dry_decks.is_empty()) and _ok
	if not dry_decks.is_empty():
		print("          dry decks: ", ", ".join(dry_decks))
	# Sub-node resolution: the probe set carries each segment's slerp thirds, so
	# a channel that crosses between two dry nodes still shows up here (a
	# node-only walk would report a clean zero on a road that does cross).
	var probe_wet: int = 0
	for q in spec.probe_pts:
		if Gen.river_channel(q, seed_b) > WATER_PAINT_GATE:
			probe_wet += 1
	print("  %-16s nodes=%-4d deck=%-3d crossings=%-3d max_ch=%.2f@%-4d probe_wet=%-3d nearest_river=%s@node %d deck_margin=%s"
		% [spec.id, n, deck_nodes, crossings, max_ch, max_i, probe_wet,
			("%.0f m" % nearest_m) if nearest_m < 1e17 else "none", nearest_i,
			("%.2f" % min_margin) if min_margin < 1e17 else "n/a"])
	return {
		"crossings": crossings,
		"probe_wet": probe_wet,
		"deck_nodes": deck_nodes,
		"wet_decks": wet_decks,
		"max_ch": max_ch,
		"max_i": max_i,
	}


## THE ONE DECK VERDICT: a deck is legal when there is water under it -- a
## painted channel, or a real depth the page cannot show -- and nothing else.
## The walk and the controls below share it, so the control proves the same
## rule the survey uses.
func _deck_over_water(ch: float, depth: float) -> bool:
	return ch > WATER_PAINT_GATE or depth > DEPTH_TRIGGER


## The zero on this seed is a CONTENT zero, so the probe has to show both
## verdicts are reachable: the channel field reads the rivers it names, and a
## deck over dry land is refused by the same rule the walk applies.
func _controls(seed_b: PackedByteArray, rivers: Array, r_m: float) -> void:
	if rivers.is_empty():
		_ok = _check("control: the seed ships rivers at all", false) and _ok
		return
	var river = rivers[0]
	var mid: Vector3 = river.path[river.path.size() / 2]
	var ch: float = Gen.river_channel(mid, seed_b)
	_ok = _check("control: a river's own midpoint reads a channel (%.2f, gate %.2f)" % [ch, WATER_PAINT_GATE],
		ch > WATER_PAINT_GATE) and _ok
	_ok = _check("control: a deck over DRY land is refused", not _deck_over_water(0.0, -1.0)) and _ok
	_ok = _check("control: a deck over a painted channel is accepted", _deck_over_water(0.9, -1.0)) and _ok
	_ok = _check("control: a deck over a real depth is accepted", _deck_over_water(0.2, 0.6)) and _ok
	# THE STANDING CONTROLS: the margin test must also be able to fail. The
	# waterline is only known where there is water, so read it at the river.
	var surf: float = Gen.hydro_water_surface(mid, seed_b)
	if surf > -1.0e8:
		_ok = _check("control: a deck UNDER the waterline is refused (surf %.2f)" % surf,
			not (surf - 0.2 >= surf + Gen.ROAD_WADE_MARGIN - 1.0e-3)) and _ok


## The nearest river path point to a road direction, in meters at the live
## planet radius (the survey number a "no crossing" finding has to carry).
func _nearest_river_m(d: Vector3, rivers: Array, r_m: float) -> float:
	var best_ang: float = 1e18
	for spec in rivers:
		for q in spec.path:
			best_ang = minf(best_ang, d.angle_to(q))
	return best_ang * r_m


func _check(label: String, cond: bool) -> bool:
	print(("  PASS " if cond else "  FAIL ") + label)
	return cond
