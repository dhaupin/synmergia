## probe_layer_collisions -- the CROSS-LAYER law: no surface interpenetrates.
## Run: godot --headless --path . --script res://tests/probe_layer_collisions.gd
##
## The height stack is one chain (terrain_gen._terrain_height_carved):
##   base -> hydro_lake_carve -> river_channel -> road_height_override
## and the water surface is a SECOND surface read off the pre-road field.
## Every layer was probed alone; nothing checked that they agree where they
## MEET. This probe measures the five ways two surfaces can occupy one place.
##
## Sampling is PATH-DRIVEN, not a globe sweep: the road corridor is a few
## metres wide, so a uniform sphere sample hits it ~7 times in 6000 and
## cannot judge it. Road and river samples walk their own polylines; a
## Fibonacci sweep covers the open field (water/ground sanity).
##
## The measured quantity is the APPLIED surface -- the height the walker
## actually stands on -- never the raw deck: road_height_override lerps the
## ground toward the deck by the corridor weight, so at a corridor fade edge
## (weight 0.1) the deck is 90% unapplied and a raw-deck check reports a
## "submerged bridge" that does not exist.
##
##   C1 SUBMERGED DECK   on a real deck (corridor and deck both > 0.5) the
##                       applied surface is at or below the waterline.
##   C2 FLOODED BED      a road floor (corridor > 0.5, no deck) under water.
##   C3 DRY CHANNEL      at a channel CENTRELINE (> 0.9) the bed sits above
##                       its own water table -- a trench with no water.
##   C4 ROAD IN CHANNEL  a road corridor inside a river channel with no deck.
##   C5 BURIED WATER     the water plane sits UNDER the ground it belongs to
##                       (invisible but still swimmable).
##   C6 BURIED DECK      a deck below the pre-road ground it bridges.
##
## Exit 0 = no violations. Exit 1 = at least one, printed with its worst site.

extends SceneTree

const Gen = preload("res://scenes/worlds/terrain_gen.gd")

## Deck clearance the walker needs above the waterline (m).
const DECK_CLEARANCE := 0.35
## A road floor closer than this to the waterline is flooded (m).
const BED_FLOOD_MARGIN := 0.15
## Standing water only counts as a flood when it stands this far over the
## road-free ground -- the deck law's own depth-over-land guard.
const DECK_DEPTH_GUARD := 0.15
## A river ribbon must sit at least this far above the ground (m).
const RIVER_BURIED_MARGIN := 0.05
## Water this far under bare ground is buried, not a shore (m).
const BURIED_TOLERANCE := 0.25
## Steps per road/river segment.
const STEPS := 6
## Fibonacci samples over the open field.
const FIELD_SAMPLES := 4000

var _fail := 0
var _counts := {}
var _worst := {}


func _init() -> void:
	call_deferred("_run")


func _hit(kind: String, d: Vector3, amount: float, detail: String) -> void:
	_counts[kind] = int(_counts.get(kind, 0)) + 1
	var w = _worst.get(kind)
	if w == null or amount > float(w["amount"]):
		_worst[kind] = {"amount": amount, "dir": d, "detail": detail}


func _slerp_step(p0: Vector3, p1: Vector3, t: float) -> Vector3:
	var axis: Vector3 = p0.cross(p1)
	if axis.length() < 1.0e-9:
		return p0
	return p0.rotated(axis.normalized(), p0.angle_to(p1) * t).normalized()


## Print the whole height chain at one direction, plus the nearest road node's
## bed and bridge weight. A violation is only actionable once you know WHICH
## law produced the surface.
func _dump_stack(seed_b: PackedByteArray, d: Vector3, label: String) -> void:
	var base_h: float = Gen._terrain_height_base(d, seed_b)
	var noroad: float = Gen.terrain_height_carved(d, seed_b, "_noroad")
	var final_h: float = Gen.terrain_height(d, seed_b)
	var hydro: float = Gen.hydro_water_surface(d, seed_b)
	var ch: float = Gen.river_channel(d, seed_b)
	var rs: Vector3 = Gen.road_state_at(d, seed_b)
	var river: float = maxf(base_h, 0.0) - Gen.RIVER_SINK_M
	print("  STACK %s at (%.3f, %.3f, %.3f)" % [label, d.x, d.y, d.z])
	print("    base %.2f  noroad %.2f  final %.2f  hydro %.2f  river %.2f  channel %.2f"
		% [base_h, noroad, final_h, hydro, river, ch])
	print("    road corridor %.2f  deck %.2f  walk %.2f" % [rs.x, rs.y, rs.z])
	var best := 1.0e9
	var bi := -1
	var bspec = null
	for spec in Gen.road_specs_cached(seed_b):
		for i in range(spec.path.size()):
			var a: float = spec.path[i].angle_to(d)
			if a < best:
				best = a
				bi = i
				bspec = spec
	if bspec != null and bi >= 0:
		print("    nearest node %d/%d (ang %.5f): bed %.2f bridge %.2f"
			% [bi, bspec.path.size(), best, bspec.beds[bi], bspec.bridges[bi]])


func _run() -> void:
	var seed_b: PackedByteArray = Gen.world_seed_bytes()
	Gen.hydrology_prime(seed_b)

	var road_samples := 0
	var river_samples := 0
	var field_samples := 0

	# ---- C1/C2/C4/C6: walk every road corridor --------------------------
	var road_specs: Array = Gen.road_specs_cached(seed_b)
	for spec in road_specs:
		var n: int = spec.path.size()
		for i in range(n - 1):
			var p0: Vector3 = spec.path[i]
			var p1: Vector3 = spec.path[i + 1]
			for s in range(STEPS + 1):
				var d: Vector3 = _slerp_step(p0, p1, float(s) / float(STEPS))
				var rs: Vector3 = Gen.road_state_at(d, seed_b)
				if rs.x <= 0.5:
					continue
				road_samples += 1
				var h: float = Gen.terrain_height(d, seed_b)
				var hn: float = Gen.terrain_height_carved(d, seed_b, "_noroad")
				var water: float = Gen.hydro_water_surface(d, seed_b)
				var deck: bool = rs.y > 0.5
				var channel: float = Gen.river_channel(d, seed_b)
				# THE VISIBLE WATERLINE: a river draws its own ribbon at
				# (base rim - RIVER_SINK_M) and the volume law draws its sheet
				# at hydro_water_surface, so a crossing must clear whichever is
				# higher. That rule now lives in `road_waterline` -- the build's
				# deck law and waterline floor read the same door -- and this
				# probe reads it instead of keeping a second copy (the copy is
				# how a probe and the build disagreed about which water a bridge
				# is over; measured 2026-12-05, deck 2.55 m under the ribbon).
				water = Gen.road_waterline(d, seed_b)
				var wet: bool = water > -1.0e8

				if deck and wet:
					var clear: float = h - water
					if clear < DECK_CLEARANCE:
						_hit("C1 submerged deck", d, DECK_CLEARANCE - clear,
							"walk %.2f water %.2f corridor %.2f" % [h, water, rs.x])
				if not deck and wet:
					# FLOODING IS A DEPTH, NOT A COINCIDENCE. The hydro dry gate
					# sinks the surface to the GROUND (a zero-depth waterline), so
					# a dry apron node reads `floor == water` and the old rule
					# called it flooded by exactly BED_FLOOD_MARGIN (measured
					# 2026-12-05: 8 such sites, worst 0.15 m, all on the apron
					# where no road is regraded). Water only floods a floor when it
					# actually stands over the road-free ground -- the same depth
					# guard the deck law uses.
					var depth_here: float = water - Gen.terrain_height_carved(d, seed_b, "_noroad")
					if depth_here > DECK_DEPTH_GUARD and h < water + BED_FLOOD_MARGIN:
						_hit("C2 flooded road bed", d, (water + BED_FLOOD_MARGIN) - h,
							"floor %.2f water %.2f depth %.2f corridor %.2f" % [h, water, depth_here, rs.x])
				if channel > 0.5 and not deck:
					_hit("C4 road in river channel", d, channel * rs.x,
						"channel %.2f corridor %.2f" % [channel, rs.x])
				if deck and h < hn - BURIED_TOLERANCE:
					_hit("C6 buried deck", d, (hn - BURIED_TOLERANCE) - h,
						"walk %.2f pre-road ground %.2f" % [h, hn])

	# ---- C3: every river ribbon must sit ABOVE the ground it runs through ---
	# A river does NOT use the water table (that is the standing-water law);
	# it draws a ribbon at (base rim - RIVER_SINK_M). So the collision to
	# measure is the ribbon sinking into the terrain, not the bed versus a
	# table the river never reads.
	var planet_r: float = float(ProjectSettings.get_setting("synmergia/planet_radius", 20000.0))
	for def in Gen.river_corridor_defs(seed_b):
		var rpath: PackedVector3Array = def["path"]
		var rsurf: PackedFloat32Array = def["surface"]
		for i in range(rpath.size()):
			var d: Vector3 = rpath[i].normalized()
			river_samples += 1
			var h: float = Gen.terrain_height(d, seed_b)
			var surf_h: float = float(rsurf[i]) - planet_r
			# A RIVER UNDER A BRIDGE IS NOT A BURIED RIVER. The drawn surface at a
			# deck-pinned node is the DECK, which stands over the water on purpose
			# (measured 2026-12-05 at the new crossing: deck 61.43 over ribbon
			# 60.53). Only the ground a river runs through can bury it.
			var rstate: Vector3 = Gen.road_state_at(d, seed_b)
			var under_deck: bool = rstate.x > 0.5 and rstate.y > Gen.DECK_PIN
			if under_deck:
				continue
			if h > surf_h - RIVER_BURIED_MARGIN:
				_hit("C3 buried river", d, h - (surf_h - RIVER_BURIED_MARGIN),
					"ground %.2f ribbon %.2f" % [h, surf_h])

	# ---- C5: the open field, water must not be buried --------------------
	var golden := PI * (3.0 - sqrt(5.0))
	for i in range(FIELD_SAMPLES):
		var y := 1.0 - (float(i) + 0.5) / float(FIELD_SAMPLES) * 2.0
		var r := sqrt(maxf(0.0, 1.0 - y * y))
		var theta := golden * float(i)
		var d := Vector3(cos(theta) * r, y, sin(theta) * r).normalized()
		var water: float = Gen.hydro_water_surface(d, seed_b)
		if water <= -1.0e8:
			continue
		field_samples += 1
		var h: float = Gen.terrain_height(d, seed_b)
		if water < h - BURIED_TOLERANCE:
			_hit("C5 buried water", d, (h - BURIED_TOLERANCE) - water,
				"water %.2f ground %.2f" % [water, h])

	print("probe_layer_collisions: %d road, %d river-centreline, %d wet field samples"
		% [road_samples, river_samples, field_samples])
	var kinds := [
		"C1 submerged deck", "C2 flooded road bed", "C3 buried river",
		"C4 road in river channel", "C5 buried water", "C6 buried deck",
	]
	for kind in kinds:
		var n: int = int(_counts.get(kind, 0))
		var line := "  %s %-24s %d" % ["PASS" if n == 0 else "FAIL", kind, n]
		var w = _worst.get(kind)
		if n > 0 and w != null:
			var dv: Vector3 = w["dir"]
			line += "  worst %.2f m at (%.2f, %.2f, %.2f) [%s]" % [
				float(w["amount"]), dv.x, dv.y, dv.z, String(w["detail"])]
			_fail += 1
		print(line)

	for kind in ["C1 submerged deck", "C2 flooded road bed", "C5 buried water"]:
		var w = _worst.get(kind)
		if w != null:
			_dump_stack(seed_b, w["dir"], kind)

	print("probe_layer_collisions: %s" % ("PASS" if _fail == 0 else "FAIL (%d kinds)" % _fail))
	quit(0 if _fail == 0 else 1)
