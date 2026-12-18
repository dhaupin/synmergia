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

	print("test_road_deck_conform: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
