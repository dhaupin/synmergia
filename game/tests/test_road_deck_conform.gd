## test_road_deck_conform.gd -- the road deck ribbon hugs the ground it is drawn on.
##
## Measured (round 11 preview, capitol): `ClipmapDeck` floated up to 39.9 m
## above the terrain and cut 25.8 m into it near the plaza. Every quad corner
## took the centreline node bed height, so the 128 m ribbon was a flat sheet
## hovering over the hillside -- a giant pale band across the sky at the
## capitol and the harbor.
##
## The law now:
##   D1  every deck vertex sits DECK_LIFT above the walk law at its OWN
##       corner direction (feet, planks and ground agree);
##   D2  no deck vertex lies past DECK_REACH_ANG of the snapped centre (the
##       coarse rings cannot carry a ribbon built on the analytic law);
##   D3  the deck really covers the capitol approach: a capitol-centred build
##       draws quads within the fine reach.
## Run: godot --headless --path . --script res://tests/test_road_deck_conform.gd
extends SceneTree

var _pass: int = 0
var _fail: int = 0


func _check(label: String, ok: bool) -> void:
	if ok:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var Clipmap = load("res://scenes/worlds/globe_clipmap.gd")
	var TerrainGen = load("res://scenes/worlds/terrain_gen.gd")
	var R: float = 20000.0
	var world := Node3D.new()
	root.add_child(world)
	var cm = Clipmap.new()
	cm.configure(R, 7.0, world)
	cm.terrain_on = true
	var cap: Vector3 = TerrainGen.capitol_plaza_dir().normalized()
	cm.update(cap * (R + 30.0))
	var deck: MeshInstance3D = cm._deck_mesh
	var has_deck: bool = deck != null and deck.mesh != null and deck.mesh.get_surface_count() > 0
	_check("D0 the clipmap build draws a road deck", has_deck)
	if not has_deck:
		print("test_road_deck_conform: %d passed, %d failed" % [_pass, _fail])
		quit(1)
		return

	var verts: PackedVector3Array = deck.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var reach: float = float(Clipmap.DECK_REACH_ANG)
	var worst_h: float = 0.0
	var over_reach: int = 0
	var near_plaza: int = 0
	for v in verts:
		var dir: Vector3 = v.normalized()
		var drawn_h: float = v.length() - R - float(cm.draw_lift)
		var walk_h: float = float(cm.walk_surface_h(dir))
		worst_h = maxf(worst_h, absf(drawn_h - float(Clipmap.DECK_LIFT) - walk_h))
		if dir.angle_to(cm._center_dir) > reach + 0.002:
			over_reach += 1
		if dir.angle_to(cap) * R < 120.0:
			near_plaza += 1
	_check("D1 every deck vertex rides the walk law at its own corner (worst %.3f m, %d verts)" % [worst_h, verts.size()],
		worst_h <= 0.02 and verts.size() > 0)
	_check("D2 every deck vertex lies inside the deck reach (%.0f m at 20 km; %d past)" % [reach * R, over_reach],
		over_reach == 0)
	_check("D3 the capitol approach carries deck planks (within 120 m: %d verts)" % near_plaza,
		near_plaza > 0)

	# D4: ANOTHER THREAD'S BYPASS WINDOW MUST NOT CHANGE THE DECK LAW.
	# The waterfall/tracing workers run terrain bypass windows on their own
	# threads; the old process-wide counter made the main thread build the
	# deck on the pre-shape law while a non-bypass walk reads the shaped law.
	var ready := Semaphore.new()
	var release := Semaphore.new()
	var t := Thread.new()
	t.start(Callable(self, "_hold_bypass").bind(ready, release))
	ready.wait()
	var world2 := Node3D.new()
	root.add_child(world2)
	var cm2 = Clipmap.new()
	cm2.configure(R, 7.0, world2)
	cm2.terrain_on = true
	cm2.update(cap * (R + 30.0))
	release.post()
	t.wait_to_finish()
	var deck2: MeshInstance3D = cm2._deck_mesh
	var worst2: float = 0.0
	var deck_dirs: Array[Vector3] = []
	var normal_hs: Array[float] = []
	if deck2 != null and deck2.mesh != null:
		for v in deck2.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			var dir2: Vector3 = v.normalized()
			var drawn2: float = v.length() - R - float(cm2.draw_lift) - float(Clipmap.DECK_LIFT)
			var nh2: float = float(cm2.walk_surface_h(dir2))
			worst2 = maxf(worst2, absf(drawn2 - nh2))
			deck_dirs.append(dir2)
			normal_hs.append(nh2)
	_check("D4 a bypass window on another thread does not change the deck law (worst %.3f m)" % worst2,
		deck2 != null and deck2.mesh != null and worst2 <= 0.02)
	var max_law_diff: float = 0.0
	TerrainGen.push_shape_bypass()
	for i in range(deck_dirs.size()):
		max_law_diff = maxf(max_law_diff, absf(float(cm2.walk_surface_h(deck_dirs[i])) - normal_hs[i]))
	TerrainGen.pop_shape_bypass()
	_check("D4b the bypass law is a different law on the deck corners (%.3f m)" % max_law_diff,
		max_law_diff > 0.05)

	print("test_road_deck_conform: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _hold_bypass(ready: Semaphore, release: Semaphore) -> void:
	var TerrainGen = load("res://scenes/worlds/terrain_gen.gd")
	TerrainGen.push_shape_bypass()
	ready.post()
	release.wait()
	TerrainGen.pop_shape_bypass()
