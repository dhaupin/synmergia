## probe_prop_density - the visibility audit for the player report
## "I haven't seen trees or rocks on the starter plains."
## Boots the globe at the planet scale and answers the two candidate
## causes separately:
##   1) CHUNK CENSUS: how many props DO the PropLayer's built chunks
##      carry, and what are the nearest ones to the boot (GROUND DISTANCE)?
##   2) BAND CENSUS: how many props land in cumulative arcs
##      (<=0.03, <=0.06, <=0.12, <=0.25 rad around the boot)?
## If chunks carry props but every band is empty, the scatter DENSITY
## is the gap; if chunks are empty near the boot, placement is.
##
## This is a CENSUS diagnostic (no assertions). The clipmap's PropLayer
## is the sole flora path now (chunks named "PropChunk_%d").
## Run headless:   godot --headless --path . --script res://tests/probe_prop_density.gd
extends SceneTree

const GLOBE_SCENE := "res://scenes/worlds/globe_world.tscn"
const RADIUS_SETTING: String = "synmergia/world/planet_radius"
const RADIUS := 20000.0
const BANDS := [0.03, 0.06, 0.12, 0.25]

var _globe: Node3D


const Receipts = preload("res://tests/support/test_receipts.gd")
var _passes: int = 0
var _fails: int = 0


## A census is only useful if it says whether what it counted is right, so
## every probe here asserts the invariant it measures and exits non-zero when
## it does not hold. `Receipts.finish` also refuses a run with zero checks.
func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passes += 1
		print("PASS: %s -- %s" % [label, detail])
	else:
		_fails += 1
		print("FAIL: %s -- %s" % [label, detail])

func _init() -> void:
	call_deferred("_run")


## Walk the world tree and count every placed detail sprig by its
## "dress_kind" / "dress_source" meta (set by GlobeWorld._dress_biome_landmarks
## and entities/detail_garnish.gd on the node PropLayer.place_detail returned).
func _collect_dress(node: Node, kinds: Dictionary, sources: Dictionary) -> void:
	if node.has_meta("dress_kind"):
		var k: int = int(node.get_meta("dress_kind"))
		kinds[k] = int(kinds.get(k, 0)) + 1
		var src: String = str(node.get_meta("dress_source")) if node.has_meta("dress_source") else "?"
		sources[src] = int(sources.get(src, 0)) + 1
	for ch in node.get_children():
		_collect_dress(ch, kinds, sources)


func _kind_of(base: String) -> String:
	if base.begins_with("Boulder"):
		return "boulder"
	if base.begins_with("Rock"):
		return "rock"
	if base.begins_with("Tree"):
		return "tree"
	return "detail"


func _looks_detail(base: String) -> bool:
	for pre in ["Cattail", "Ore", "Bush", "Tuft", "Flower", "Reed", "Detail", "Shell", "Wrack", "Cactus", "Fern", "Mushroom", "Mycelium"]:
		if base.begins_with(pre):
			return true
	return false


func _run() -> void:
	ProjectSettings.set_setting(RADIUS_SETTING, RADIUS)
	var packed: PackedScene = load(GLOBE_SCENE)
	_globe = packed.instantiate()
	root.add_child(_globe)
	var t0 := Time.get_ticks_msec()
	print("BOOT_MS_instantiate=", Time.get_ticks_msec() - t0)
	for _i in range(6):
		await process_frame
	print("BOOT_MS_after6frames=", Time.get_ticks_msec() - t0)
	for _i in range(90):
		await root.get_tree().physics_frame
		if _i % 10 == 9:
			print("BOOT_MS_after", _i + 1, "physics=", Time.get_ticks_msec() - t0)
	# The flora derives on worker threads; the census waits for the pending
	# derive jobs to drain (bounded) before counting.
	var waited := 0
	while _globe.get("clipmap").pending_jobs() > 0 and waited < 1200:
		await root.get_tree().physics_frame
		waited += 1
	print("PENDING_DRAINED_after=", waited + 90, " frames, tmsec=", Time.get_ticks_msec() - t0)

	var clipmap = _globe.get("clipmap")
	var player = _globe.get("player")
	var planet_center: Vector3 = _globe.get("planet_center")
	var radius_pl: float = _globe.get("planet_radius")
	var pdir: Vector3 = (player.global_position - planet_center).normalized()
	var pl = clipmap.prop_layer()

	var band_counts: Dictionary = {}
	for b in BANDS:
		band_counts[b] = {"rock": 0, "boulder": 0, "tree": 0, "detail": 0, "grass": 0}
	var total := {"rock": 0, "boulder": 0, "tree": 0, "detail": 0, "grass": 0}
	var chunks_empty := 0
	var nearest: Array = []  # [ground_m, kind]
	var chunk_report: Array = []

	if pl != null:
		for k in pl._built.keys():
			var chunk = pl._built.get(k)
			if chunk == null or not is_instance_valid(chunk):
				continue
			var per := {"rock": 0, "boulder": 0, "tree": 0, "detail": 0, "grass": 0}
			if chunk.get_child_count() == 0:
				chunks_empty += 1
				chunk_report.append("chunk=%d EMPTY" % k)
				continue
			var name_samples: Array = []
			for ch in chunk.get_children():
				if ch is CollisionObject3D or not (ch is Node3D):
					continue
				var cname := String(ch.name)
				# The tuft field: one MultiMesh per chunk -- the blade mass
				# is its instance_count (count as detail).
				if cname == "Tufts":
					var tmm = ch.get("multimesh")
					if tmm != null:
						per["detail"] = int(per["detail"]) + int(tmm.instance_count)
						total["detail"] = int(total["detail"]) + int(tmm.instance_count)
					continue
				if cname == "Grass":
					var gmm = ch.get("multimesh")
					if gmm != null:
						per["grass"] = int(per["grass"]) + int(gmm.instance_count)
						total["grass"] = int(total["grass"]) + int(gmm.instance_count)
					continue
				# Boulders batch (issue #341): count the "Boulders" batch by
				# instances; the moss/collar batches are paint, not boulders.
				if cname == "Boulders" or cname == "MossCaps" or cname == "BoulderCollars":
					var bmm = ch.get("multimesh")
					if cname == "Boulders" and bmm != null:
						per["boulder"] = int(per["boulder"]) + int(bmm.instance_count)
						total["boulder"] = int(total["boulder"]) + int(bmm.instance_count)
					continue
				if name_samples.size() < 10:
					name_samples.append(cname)
				var kind := _kind_of(cname)
				if kind == "detail" and not _looks_detail(cname):
					continue
				per[kind] = int(per[kind]) + 1
				total[kind] = int(total[kind]) + 1
				var pw: Vector3 = (ch.global_position - planet_center).normalized()
				var ang: float = pw.angle_to(pdir)
				var ground_m: float = ang * radius_pl
				nearest.append([ground_m, kind])
				for b in BANDS:
					if ang <= float(b):
						band_counts[b][kind] = int(band_counts[b][kind]) + 1
						break
			chunk_report.append("chunk=%d %s names=%s" % [k, str(per), str(name_samples)])

	print("player r-planet=", (player.global_position - planet_center).length() - radius_pl,
		" BUILT_CHUNKS=", pl.built_count() if pl != null else 0)
	for line in chunk_report:
		print("  ", line)
	print("TOTALS=", str(total), " EMPTY_CHUNKS=", chunks_empty)
	nearest.sort_custom(func(a, b): return a[0] < b[0])
	for i in range(mini(12, nearest.size())):
		print("  NEAREST %02d: ground=%6.0f m kind=%s" % [i, nearest[i][0], nearest[i][1]])
	for b in BANDS:
		var bc: Dictionary = band_counts[b]
		print("BAND <=%4.2f rad (%5.0f m): rock=%d boulder=%d tree=%d detail=%d grass=%d" %
			[float(b), float(b) * radius_pl, bc["rock"], bc["boulder"], bc["tree"], bc["detail"], bc["grass"]])
	var built: int = int(pl.built_count()) if pl != null else 0
	var solids: int = int(total["tree"]) + int(total["rock"]) + int(total["boulder"])
	var near_band: Dictionary = band_counts[BANDS[0]]
	var near_sum: int = int(near_band["tree"]) + int(near_band["rock"]) + int(near_band["boulder"])
	# BIOME LANDMARK DRESS (issue #341): the globe's biome-landmark wave dressed
	# each landmark through PropLayer.place_detail (the per-instance detail
	# builders' live game caller).
	var dress_root: Node = _globe.find_child("BiomeLandmarkDress", true, false)
	var dressed: int = 0
	var drawn_dress: int = 0
	if dress_root != null:
		# T099: leaves batch into DressBatch<n> nodes under the root and wrappers
		# keep only their name + dress_kind meta, so count wrappers by the meta
		# and every GeometryInstance3D in the subtree (batches + singletons).
		for ch in dress_root.get_children():
			if ch.has_meta("dress_kind"):
				dressed += 1
		var dress_stack: Array = [dress_root]
		while not dress_stack.is_empty():
			var dress_node: Node = dress_stack.pop_back()
			if dress_node is GeometryInstance3D:
				drawn_dress += 1
			for sub in dress_node.get_children():
				dress_stack.append(sub)
	_check("the biome landmarks are dressed through place_detail",
		dress_root != null and dressed > 0 and drawn_dress > 0,
		"wrappers=%d drawn=%d" % [dressed, drawn_dress])
	# ISSUE #341, T077-SYN-R7BHC: ALL 22 detail kinds run live -- biome landmark
	# sprigs + the plaza skirt (`PlazaSkirt`) + the shore tideline
	# (`ShoreTideline`), every one placed through PropLayer.place_detail and
	# tagged with a "dress_kind" meta on the placed node.
	var kind_names: Dictionary = {
		"flower": 1, "mushroom": 2, "mycelium": 3, "shell": 4, "wrack": 5, "cattail": 6,
		"bush": 7, "ore": 8, "cactus": 9, "fern": 10, "log": 11, "reed": 12, "stump": 13,
		"berry": 14, "tallgrass": 15, "panscrub": 16, "lichen": 17, "marisco": 18,
		"wildflower": 19, "drygrass": 20, "broadleaf": 21, "pinesapling": 22,
	}
	var dress_kinds: Dictionary = {}
	var dress_sources: Dictionary = {"hub": 0, "shore": 0, "landmark": 0}
	_collect_dress(_globe, dress_kinds, dress_sources)
	var missing_kinds: Array = []
	for kname in kind_names.keys():
		if not dress_kinds.has(int(kind_names[kname])):
			missing_kinds.append(str(kname))
	_check("all 22 detail kinds are placed live through place_detail",
		missing_kinds.is_empty() and dress_kinds.size() == 22,
		"kinds=%d/22 missing=%s counts=%s" % [dress_kinds.size(), str(missing_kinds), str(dress_kinds)])
	_check("the plaza skirt and shore tideline garnish are live",
		int(dress_sources["hub"]) >= 20 and int(dress_sources["shore"]) >= 5,
		"hub=%d shore=%d landmark=%d" % [int(dress_sources["hub"]), int(dress_sources["shore"]), int(dress_sources["landmark"])])
	var garnish: Variant = _globe.get("world_garnish")
	if garnish is Dictionary and not (garnish as Dictionary).is_empty():
		var gd: Dictionary = garnish
		print("  GARNISH: hub=%d/%d shore=%d/%d shore_r_m=%.0f" % [int(gd.get("hub", 0)), int(gd.get("planned_hub", 0)), int(gd.get("shore", 0)), int(gd.get("planned_shore", 0)), float(gd.get("shore_r_m", -1.0))])
	_check("the prop layer built chunks", built > 0, "built_chunks=%d" % built)
	_check("the world carries trees or rocks", solids > 0, "trees+rocks+boulders=%d" % solids)
	_check("something solid stands within 600 m of the boot", near_sum > 0,
		"<=0.03 rad: %d" % near_sum)
	_check("the nearest prop is within the 600 m band", not nearest.is_empty() and float(nearest[0][0]) < 600.0,
		"nearest=%s" % str(nearest[0] if not nearest.is_empty() else "none"))
	Receipts.finish(_passes, _fails, "probe_prop_density")
