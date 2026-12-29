## DetailGarnish -- T077-SYN-R7BHC: the live game caller for the rest of the
## 23 per-instance detail builders (issue #341).
##
## T069 gave the per-instance detail law (`PropLayer.place_detail` ->
## `_build_detail` -> `_build_flower` .. `_build_pinesapling`) ONE live caller,
## `GlobeWorld._dress_biome_landmarks`, which only reaches 10 of the 22 detail
## kinds. This builder closes the ring with two more paint-only callers:
##
##   PlazaSkirt     clumps of meadow/forest detail around the spawn plaza
##                  (r 14-46 m, inside the 75 m settlement reserve the chunk
##                  scatter keeps clear, outside the paving structures, the
##                  Concord pair and the worn trails): FLOWER, WILDFLOWER,
##                  TALLGRASS, BUSH, FERN, BERRY, STUMP, LOG, MUSHROOM,
##                  MYCELIUM, ORE.
##   ShoreTideline  clumps of SHELL, WRACK, REED, CATTAIL and MARISCO on the
##                  nearest coast to spawn, seated in the real wet band around
##                  the sea line the walk law reports.
##
## Every sprig goes through `PropLayer.place_detail` with a `detail_record`
## (no `site_id`, so nothing registers as harvestable: paint only). The layout
## is pure deterministic hash math from the two seed constants -- the same
## planet boots the same sprigs, and the tests can read `hub_plan`,
## `find_shore` and `shore_plan` without a scene. Tabs, no class_name; loaded
## by path (`entities/biome_landmark.gd` dialect).
extends RefCounted

const PropLayerRef = preload("res://core/world/prop_layer.gd")
const TerrainGenRef = preload("res://scenes/worlds/terrain_gen.gd")
const VillagePropsRef = preload("res://entities/village_props.gd")
const DressMerge = preload("res://core/world/dress_merge.gd")

## Layout seeds (two independent hash streams: hub skirt, shore tideline).
const HUB_SEED: int = 73053
const SHORE_SEED: int = 73117

## The hub skirt never crowds the hero's own feet (9 m) and never leaves the
## plaza's paved flat (46 m authored; capped by the planet paving below).
const HUB_INNER_M: float = 9.0
const HUB_OUTER_M: float = 52.0
## Clearance from an authored structure's own footprint and from a worn-trail
## chord (the shader ribbon law's tangent-plane distance, with slack).
const STRUCTURE_PAD_M: float = 2.5
const TRAIL_CLEAR_M: float = 3.0
const VILLAGE_SEAT_CLEAR_M: float = 8.5

## Shore search: the spawn apron holds dry ground out to SPAWN_APRON_OUTER_ANG
## (0.09 rad = 1800 m at the canon radius), so the scan starts at 1250 m and
## walks outward in 160 m steps on 12 bearings, then bisects the first wet/dry
## crossing down to ~2.4 m. Bounded: <= 12 x 30 + 12 x 9 walk-law reads.
const SHORE_SCAN_BEARINGS: int = 12
const SHORE_SCAN_START_M: float = 1250.0
const SHORE_SCAN_STEP_M: float = 160.0
const SHORE_SCAN_STEPS: int = 30
const SHORE_BISECT_STEPS: int = 9
## The wet band above the sea line the scan treats as shore (metres).
const SHORE_CROSS_HIGH_M: float = 0.12
## Tideline sprigs: at most 40 candidate spots along the coast tangent, two
## per kind minimum when the band allows it.
const SHORE_TIDE_SPOTS: int = 40
const SHORE_PER_KIND: int = 2

## Authored hub clumps: [bearing_deg (0 = east, +90 = north of spawn),
## radius_m, [kinds in the clump]]. Kinds chosen for the meadow around the
## plaza; the high-part kinds lead each clump and the single-mesh kinds fill
## it. Bearings keep the authored structures (hall 200, forge 44, signpost
## -36, store -14 deg) and the gate trails (+-92 deg) clear by geometry, and
## `_spot_ok` re-checks every sprig against the live frame seats anyway.
static func _hub_clumps() -> Array:
	var PL = PropLayerRef
	return [
		[78.0, 14.0, [PL.KIND_TALLGRASS, PL.KIND_WILDFLOWER, PL.KIND_FLOWER, PL.KIND_FLOWER]],
		[104.0, 18.0, [PL.KIND_WILDFLOWER, PL.KIND_TALLGRASS, PL.KIND_FLOWER]],
		[56.0, 19.5, [PL.KIND_FERN, PL.KIND_BUSH, PL.KIND_MUSHROOM]],
		[10.0, 15.0, [PL.KIND_BUSH, PL.KIND_TALLGRASS, PL.KIND_FLOWER]],
		[-24.0, 21.0, [PL.KIND_MUSHROOM, PL.KIND_MYCELIUM, PL.KIND_FLOWER]],
		[-60.0, 18.0, [PL.KIND_STUMP, PL.KIND_MUSHROOM, PL.KIND_FERN]],
		[-84.0, 15.5, [PL.KIND_LOG, PL.KIND_BERRY]],
		[-124.0, 23.0, [PL.KIND_BERRY, PL.KIND_FLOWER, PL.KIND_BUSH]],
		[-164.0, 27.0, [PL.KIND_LOG, PL.KIND_STUMP, PL.KIND_TALLGRASS]],
		[168.0, 24.0, [PL.KIND_ORE, PL.KIND_BUSH, PL.KIND_ORE]],
		[138.0, 22.0, [PL.KIND_FERN, PL.KIND_MYCELIUM, PL.KIND_MUSHROOM]],
		[114.0, 27.0, [PL.KIND_WILDFLOWER, PL.KIND_TALLGRASS, PL.KIND_FLOWER]],
		[28.0, 36.0, [PL.KIND_BUSH, PL.KIND_FLOWER]],
		[-8.0, 46.0, [PL.KIND_LOG, PL.KIND_FERN, PL.KIND_STUMP]],
		[-46.0, 38.0, [PL.KIND_MUSHROOM, PL.KIND_ORE, PL.KIND_BUSH]],
		[90.0, 42.0, [PL.KIND_WILDFLOWER, PL.KIND_TALLGRASS, PL.KIND_FLOWER]],
	]


## The five shore kinds in cycle order (the tideline reads sand -> wrack ->
## reeds -> cattails -> marisco along the coast).
static func shore_cycle() -> Array:
	var PL = PropLayerRef
	return [PL.KIND_SHELL, PL.KIND_WRACK, PL.KIND_REED, PL.KIND_CATTAIL, PL.KIND_MARISCO]


## A stable 0..1 hash for (seed, index) -- integer math only, so the layout is
## identical on every boot and every machine.
static func _hash01(seed_val: int, i: int) -> float:
	var h: int = (seed_val * 374761393 + i * 668265263) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	h = h ^ (h >> 16)
	return float(h & 0xffff) / 65535.0


## The tangent frame at `center`: east = bearing 0, north = bearing +90 deg
## (the `TerrainGen._tangent_reach` law).
static func _east_north(center: Vector3) -> Array:
	var up: Vector3 = center.normalized()
	var east: Vector3 = Vector3(0, 1, 0).cross(up)
	if east.length() < 0.001:
		east = Vector3(0, 0, 1).cross(up)
	east = east.normalized()
	var north: Vector3 = up.cross(east).normalized()
	return [east, north]


## Exact great-circle reach: `reach_m` metres from `center` at `bearing` rad.
static func _reach(center: Vector3, east: Vector3, north: Vector3, bearing: float,
		reach_m: float, planet_radius: float) -> Vector3:
	var a: float = reach_m / maxf(planet_radius, 1.0)
	var tangent: Vector3 = east * cos(bearing) + north * sin(bearing)
	return (center * cos(a) + tangent * sin(a)).normalized()


## The ground distance in metres between two surface directions.
static func _arc_m(a: Vector3, b: Vector3, planet_radius: float) -> float:
	return a.normalized().angle_to(b.normalized()) * planet_radius


## Is `dir` clear of every worn-trail chord in the shader's tangent plane at
## the spawn hub (relative vectors, `WORN_TRAIL_*` law) plus `TRAIL_CLEAR_M`?
static func trail_clear(dir: Vector3, segments: Array, planet_radius: float) -> bool:
	var up: Vector3 = TerrainGenRef.SPAWN_CENTER.normalized()
	var torel: Vector3 = dir.normalized() - up
	for seg in segments:
		var a: Vector3 = (seg["a"] as Vector3) - up
		var b: Vector3 = (seg["b"] as Vector3) - up
		var ab: Vector3 = b - a
		var l2: float = ab.length_squared()
		var t: float = 0.0
		if l2 > 1e-18:
			t = clampf((torel - a).dot(ab) / l2, 0.0, 1.0)
		var d_m: float = (torel - (a + ab * t)).length() * planet_radius
		if d_m < float(seg.get("half_m", 0.0)) + TRAIL_CLEAR_M:
			return false
	return true


## The clear discs the hub skirt must stay out of: the built authored plaza
## structures (`village_frames` seats, footprint + pad) and the village /
## Concord prop belt (`VillageProps.structure_seats`, fixed clear).
static func _avoid_seats(planet_radius: float, frame_seats: Array) -> Array:
	var spawn: Vector3 = TerrainGenRef.SPAWN_CENTER
	var en: Array = _east_north(spawn)
	var east: Vector3 = en[0]
	var north: Vector3 = en[1]
	var out: Array = []
	for seat in frame_seats:
		if not (seat is Dictionary):
			continue
		var s: Dictionary = seat
		if not bool(s.get("built", false)):
			continue
		var br: float = deg_to_rad(float(s.get("bearing_deg", 0.0)))
		var d: Vector3 = _reach(spawn, east, north, br, float(s.get("distance_m", 0.0)), planet_radius)
		out.append({"dir": d, "clear_m": float(s.get("footprint_m", 0.0)) + STRUCTURE_PAD_M})
	for seat_dir in VillagePropsRef.structure_seats(planet_radius):
		out.append({"dir": (seat_dir as Vector3).normalized(), "clear_m": VILLAGE_SEAT_CLEAR_M})
	return out


## One sprig spot is legal when it stands inside the skirt ring, outside every
## structure clear disc, and off every worn-trail chord.
static func _spot_ok(dir: Vector3, planet_radius: float, avoid: Array, segments: Array) -> bool:
	var spawn: Vector3 = TerrainGenRef.SPAWN_CENTER
	var r_m: float = _arc_m(dir, spawn, planet_radius)
	if r_m < HUB_INNER_M or r_m > HUB_OUTER_M:
		return false
	for a in avoid:
		if _arc_m(dir, a["dir"] as Vector3, planet_radius) < float(a["clear_m"]):
			return false
	return trail_clear(dir, segments, planet_radius)


## THE HUB SKIRT PLAN (pure): [{kind, dir, yaw, tint, hue, clump}].
## Deterministic from HUB_SEED; `frame_seats` are the `village_frames` report
## seats (rows with `built == true`). A small planet whose paving is narrower
## than the skirt ring keeps only the sprigs its own radius can carry.
static func hub_plan(planet_radius: float, frame_seats: Array = []) -> Array:
	var out: Array = []
	if planet_radius <= 0.0:
		return out
	var spawn: Vector3 = TerrainGenRef.SPAWN_CENTER
	var en: Array = _east_north(spawn)
	var east: Vector3 = en[0]
	var north: Vector3 = en[1]
	var avoid: Array = _avoid_seats(planet_radius, frame_seats)
	var segments: Array = TerrainGenRef.worn_trail_segments(TerrainGenRef.world_seed_bytes())
	var clumps: Array = _hub_clumps()
	for ci in range(clumps.size()):
		var row: Array = clumps[ci]
		var kinds: Array = row[2]
		var jb: float = (_hash01(HUB_SEED, ci * 7) - 0.5) * 0.05
		var jr: float = (_hash01(HUB_SEED, ci * 7 + 1) - 0.5) * 1.6
		var cdir: Vector3 = _reach(spawn, east, north, deg_to_rad(float(row[0])) + jb,
			maxf(HUB_INNER_M + 1.0, float(row[1]) + jr), planet_radius)
		var cen: Array = _east_north(cdir)
		var ce: Vector3 = cen[0]
		var cn: Vector3 = cen[1]
		for k in range(kinds.size()):
			var idx: int = ci * 16 + k
			var ang: float = TAU * float(k) / float(kinds.size()) + _hash01(HUB_SEED, idx * 3) * 1.3
			var spread: float = (0.45 + 0.85 * _hash01(HUB_SEED, idx * 3 + 1)) * (1.0 + 0.45 * float(k % 2))
			var ndir: Vector3 = _reach(cdir, ce, cn, ang, spread, planet_radius)
			if not _spot_ok(ndir, planet_radius, avoid, segments):
				continue
			out.append({
				"kind": int(kinds[k]),
				"dir": ndir,
				"yaw": _hash01(HUB_SEED, idx * 3 + 2) * TAU,
				"tint": 0.30 + 0.40 * _hash01(HUB_SEED, idx * 5),
				"hue": 0.35 + 0.30 * _hash01(HUB_SEED, idx * 5 + 1),
				"pal": (ci + k) % 4,
				"clump": ci,
			})
	return out


## THE SHORE FINDER (pure reads of the walk law): the nearest dry->wet
## crossing around the spawn hub, bisected to ~2.4 m. Returns {} when no coast
## is found inside the bounded scan (an all-land or all-sea seed skips
## quietly). Result: {dir, dry, h, bearing, r_m}.
static func find_shore(planet_radius: float, sea: float, walk_h: Callable) -> Dictionary:
	var best: Dictionary = {}
	if planet_radius <= 0.0 or not walk_h.is_valid():
		return best
	var spawn: Vector3 = TerrainGenRef.SPAWN_CENTER
	var en: Array = _east_north(spawn)
	var east: Vector3 = en[0]
	var north: Vector3 = en[1]
	var spawn_h: float = float(walk_h.call(spawn))
	if spawn_h < sea + SHORE_CROSS_HIGH_M:
		return best
	var best_r: float = 1.0e18
	var cap_r: float = maxf(SHORE_SCAN_START_M + SHORE_SCAN_STEP_M * float(SHORE_SCAN_STEPS),
		SHORE_SCAN_START_M + 1.0)
	for bi in range(SHORE_SCAN_BEARINGS):
		var bearing: float = TAU * float(bi) / float(SHORE_SCAN_BEARINGS) + 0.13
		var prev_dir: Vector3 = spawn
		var prev_h: float = spawn_h
		var r: float = SHORE_SCAN_START_M
		for _s in range(SHORE_SCAN_STEPS):
			if r >= best_r:
				break
			if r / planet_radius > 3.0:
				break
			var d: Vector3 = _reach(spawn, east, north, bearing, r, planet_radius)
			var h: float = float(walk_h.call(d))
			if h < sea + SHORE_CROSS_HIGH_M and prev_h >= sea + SHORE_CROSS_HIGH_M:
				var lo: Vector3 = prev_dir
				var hi: Vector3 = d
				for _i in range(SHORE_BISECT_STEPS):
					var mid: Vector3 = lo.slerp(hi, 0.5).normalized()
					if float(walk_h.call(mid)) < sea + SHORE_CROSS_HIGH_M:
						hi = mid
					else:
						lo = mid
				best = {"dir": hi, "dry": lo, "h": float(walk_h.call(hi)), "bearing": bearing, "r_m": r}
				best_r = r
				break
			prev_dir = d
			prev_h = h
			r += SHORE_SCAN_STEP_M
	return best


## THE TIDELINE PLAN (pure reads of the walk law): [{kind, dir, yaw, tint,
## hue, h}] along the shore tangent at `shore["dir"]`. Each candidate walks
## the wet band around the sea line (seaward -2.4 .. landward +3.0 m in 0.6 m
## steps) until it finds ground inside its kind's band: reeds, cattails and
## marisco stand in the shallows (sea -0.22 .. +0.55 m), shells and wrack on
## the dry sand line (sea +0.05 .. +0.95 m). The rarest kind goes next, so
## all five kinds land when the band exists.
static func shore_plan(planet_radius: float, shore: Dictionary, sea: float, walk_h: Callable) -> Array:
	var out: Array = []
	if shore.is_empty() or planet_radius <= 0.0 or not walk_h.is_valid():
		return out
	var PL = PropLayerRef
	var cycle: Array = shore_cycle()
	var counts: Dictionary = {}
	for kd in cycle:
		counts[int(kd)] = 0
	var cdir: Vector3 = (shore["dir"] as Vector3).normalized()
	var en: Array = _east_north(cdir)
	var east: Vector3 = en[0]
	var north: Vector3 = en[1]
	var placed_total: int = 0
	for i in range(SHORE_TIDE_SPOTS):
		if placed_total >= cycle.size() * SHORE_PER_KIND:
			break
		# Rarest kind first, cycle order breaks ties.
		var best_k: int = int(cycle[0])
		var best_n: int = int(counts[best_k])
		for kd in cycle:
			if int(counts[int(kd)]) < best_n:
				best_k = int(kd)
				best_n = int(counts[best_k])
		if best_n >= SHORE_PER_KIND:
			break
		var side: float = 1.0 if i % 2 == 1 else -1.0
		var s_m: float = float((i + 1) / 2) * 1.6 * side
		var inset_m: float = -1.8 + 3.6 * _hash01(SHORE_SEED, i * 3)
		# A point on the coast tangent frame: `east` runs along the shore,
		# `north` is the cdir-side tangent (seaward is -north).
		var base: Vector3 = (cdir + (east * s_m + north * inset_m) / planet_radius).normalized()
		var radial: Vector3 = base.normalized()
		var seaward: Vector3 = cdir - radial * cdir.dot(radial)
		if seaward.length() < 0.000001:
			continue
		seaward = seaward.normalized()
		var in_water: bool = best_k == PL.KIND_REED or best_k == PL.KIND_CATTAIL or best_k == PL.KIND_MARISCO
		var low: float = -0.22 if in_water else 0.05
		var high: float = 0.55 if in_water else 0.95
		var spot := Vector3.ZERO
		var spot_h: float = 0.0
		var found: bool = false
		for j in range(10):
			var shift: float = -2.4 + 0.6 * float(j)
			var cand: Vector3 = _reach(base, seaward, seaward, 0.0, shift, planet_radius)
			var h: float = float(walk_h.call(cand))
			if h >= sea + low and h <= sea + high:
				spot = cand
				spot_h = h
				found = true
				break
		if not found:
			continue
		out.append({
			"kind": best_k,
			"dir": spot,
			"h": spot_h,
			"yaw": _hash01(SHORE_SEED, i * 5 + 1) * TAU,
			"tint": 0.30 + 0.40 * _hash01(SHORE_SEED, i * 5 + 2),
			"hue": 0.35 + 0.30 * _hash01(SHORE_SEED, i * 5 + 3),
		})
		counts[best_k] = int(counts[best_k]) + 1
		placed_total += 1
	return out


static func _bump_kind(kinds: Dictionary, kind: int) -> void:
	kinds[kind] = int(kinds.get(kind, 0)) + 1


## Place both garnishes under `world_root` through `layer.place_detail` and
## return the receipt: {hub, shore, kinds: {kind: n}, shore_dir, shore_r_m,
## planned_hub, planned_shore, fold_hub, fold_shore, batch_hub, batch_shore}.
## After placing, the auto-named leaves each wrapper holds fold ACROSS the
## wrappers (`DressMerge.fold_leaves`, draws saved in fold_hub / fold_shore)
## and the static MultiMeshInstance3D parts that share a mesh + material merge
## into one batch (`DressMerge.batch_multimeshes`, draws saved in batch_hub /
## batch_shore); the wrapper node stays with its `dress_kind` / `dress_source`
## meta. Paint only (no site_id, no harvest nodes, no colliders). Quiet no-op
## ({}) on a null layer / clipmap.
static func dress(world_root: Node3D, layer, clipmap, planet_radius: float,
		ground_lift: float, frame_seats: Array = []) -> Dictionary:
	var out: Dictionary = {"hub": 0, "shore": 0, "kinds": {}, "planned_hub": 0,
			"planned_shore": 0, "shore_dir": Vector3.ZERO, "shore_r_m": -1.0,
			"fold_hub": 0, "fold_shore": 0, "batch_hub": 0, "batch_shore": 0}
	if world_root == null or layer == null or clipmap == null:
		return out
	if not layer.has_method("place_detail") or not clipmap.has_method("walk_surface_h"):
		return out
	var PL = PropLayerRef
	var walk_h: Callable = Callable(clipmap, "walk_surface_h")
	var hub_root := Node3D.new()
	hub_root.name = "PlazaSkirt"
	world_root.add_child(hub_root)
	var hub: Array = hub_plan(planet_radius, frame_seats)
	out["planned_hub"] = hub.size()
	for rec in hub:
		var d: Vector3 = rec["dir"]
		var h: float = float(walk_h.call(d))
		var k: int = int(rec["kind"])
		var spec: Dictionary = PL.detail_record(k, d, h,
			{"yaw": float(rec["yaw"]), "tint": float(rec["tint"]), "hue": float(rec["hue"])})
		var node: Node3D = layer.place_detail(spec, hub_root)
		if node != null:
			node.set_meta("dress_kind", k)
			node.set_meta("dress_source", "hub")
			out["hub"] = int(out["hub"]) + 1
			_bump_kind(out["kinds"], k)
	# The per-wrapper fold in place_detail cannot fire: a wrapper holds one
	# leaf per material. Fold the auto-named leaves across the wrappers now
	# (each wrapper keeps its name, meta and MultiMesh children).
	var hub_fold: Dictionary = DressMerge.fold_leaves(hub_root)
	hub_root.set_meta("dress_fold", hub_fold)
	out["fold_hub"] = int(hub_fold["draws_saved"])
	# The wrappers keep their name + meta; their static MultiMesh parts that
	# share a mesh and a material merge into one batch per part shape.
	var hub_batch: Dictionary = DressMerge.batch_multimeshes(hub_root)
	hub_root.set_meta("dress_batch", hub_batch)
	out["batch_hub"] = int(hub_batch["draws_saved"])
	var shore_root := Node3D.new()
	shore_root.name = "ShoreTideline"
	world_root.add_child(shore_root)
	var seed_b: PackedByteArray = TerrainGenRef.world_seed_bytes()
	var ws: Variant = clipmap.get("world_seed")
	if ws is PackedByteArray and not (ws as PackedByteArray).is_empty():
		seed_b = ws as PackedByteArray
	var sea: float = TerrainGenRef.sea_level(seed_b)
	var shore: Dictionary = find_shore(planet_radius, sea, walk_h)
	if not shore.is_empty():
		var sdir: Vector3 = (shore["dir"] as Vector3).normalized()
		out["shore_dir"] = sdir
		out["shore_r_m"] = _arc_m(sdir, TerrainGenRef.SPAWN_CENTER, planet_radius)
		var tide: Array = shore_plan(planet_radius, shore, sea, walk_h)
		out["planned_shore"] = tide.size()
		for rec in tide:
			var k2: int = int(rec["kind"])
			var spec2: Dictionary = PL.detail_record(k2, rec["dir"] as Vector3, float(rec["h"]),
				{"yaw": float(rec["yaw"]), "tint": float(rec["tint"]), "hue": float(rec["hue"])})
			var node2: Node3D = layer.place_detail(spec2, shore_root)
			if node2 != null:
				node2.set_meta("dress_kind", k2)
				node2.set_meta("dress_source", "shore")
				out["shore"] = int(out["shore"]) + 1
				_bump_kind(out["kinds"], k2)
	var shore_fold: Dictionary = DressMerge.fold_leaves(shore_root)
	shore_root.set_meta("dress_fold", shore_fold)
	out["fold_shore"] = int(shore_fold["draws_saved"])
	var shore_batch: Dictionary = DressMerge.batch_multimeshes(shore_root)
	shore_root.set_meta("dress_batch", shore_batch)
	out["batch_shore"] = int(shore_batch["draws_saved"])
	if int(out["hub"]) == 0 and hub_root.get_child_count() == 0:
		world_root.remove_child(hub_root)
		hub_root.queue_free()
	if int(out["shore"]) == 0 and shore_root.get_child_count() == 0:
		world_root.remove_child(shore_root)
		shore_root.queue_free()
	return out
