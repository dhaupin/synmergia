## probe_walk_mesh_gap - the play-day clipping measurement.
## Within a small angular window around the player at the 20 km
## planet scale, pair the DRAWN clipmap triangles (mesh truth) with the
## ANALYTIC walk law the player pad / props / spawns ride, and report
## the gap: positive = the drawn surface sits ABOVE where placements
## land ("player under the terrain"), negative = placements float.
##
## This is a CENSUS diagnostic (no assertions): it prints the worst gap
## and a sample of pairs. The clipmap is the sole renderer now; the drawn
## ground is its cap + ring meshes.
## Run headless:   godot --headless --path . --script res://tests/probe_walk_mesh_gap.gd
extends SceneTree

const GLOBE_SCENE := "res://scenes/worlds/globe_world.tscn"
const RADIUS_SETTING: String = "synmergia/world/planet_radius"
const RADIUS := 20000.0
const NEAR_ANG := 0.05  # ~1 km ground arc around the player dir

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


func _run() -> void:
	ProjectSettings.set_setting(RADIUS_SETTING, RADIUS)
	var packed: PackedScene = load(GLOBE_SCENE)
	_globe = packed.instantiate()
	root.add_child(_globe)
	for _i in range(6):
		await process_frame
	for _i in range(60):
		await root.get_tree().physics_frame

	var clipmap = _globe.get("clipmap")
	# The clipmap builds off-thread; wait (bounded) for the derive lane
	# before reading meshes.
	var drainage := 0
	while clipmap.pending_jobs() > 0 and drainage < 1800:
		await root.get_tree().physics_frame
		drainage += 1
	var player = _globe.get("player")
	var planet_center: Vector3 = _globe.get("planet_center")
	var radius_pl: float = _globe.get("planet_radius")
	var pdir: Vector3 = (player.global_position - planet_center).normalized()

	print("player r-planet=", (player.global_position - planet_center).length() - radius_pl)
	print("player dir=", pdir)

	var n_shown := 0
	# PLAY_BOUND_M: how far the drawn ground may sit above or below the law a
	# body walks on. Beyond a metre is a clipping bug a player can see.
	var play_bound := 1.0
	var compared := 0
	var worst := 0.0
	for mi in clipmap.ground_meshes():
		if mi == null or mi.mesh == null:
			continue
		var xf: Transform3D = mi.global_transform
		var mesh: Mesh = mi.mesh
		for si in range(mesh.get_surface_count()):
			var arrays: Array = mesh.surface_get_arrays(si)
			if arrays == null:
				continue
			var verts_v = arrays[Mesh.ARRAY_VERTEX]
			if verts_v == null:
				continue
			var verts: PackedVector3Array = verts_v
			var idx_v = arrays[Mesh.ARRAY_INDEX]
			var idx: PackedInt32Array = PackedInt32Array(idx_v) if idx_v != null \
				else PackedInt32Array()
			var faces: PackedInt32Array = PackedInt32Array(idx) if idx.size() > 0 \
				else PackedInt32Array(range(verts.size()))
			for t in range(0, faces.size() - 2, 3):
				var wp: Vector3 = xf * verts[faces[t]]
				var dir: Vector3 = (wp - planet_center).normalized()
				var ang: float = dir.angle_to(pdir)
				if ang > NEAR_ANG:
					continue
				var drawn_h: float = (wp - planet_center).length() - radius_pl
				var law_h: float = clipmap.walk_surface_h(dir)
				var gap: float = drawn_h - law_h
				compared += 1
				worst = maxf(worst, absf(gap))
				if n_shown < 24:
					n_shown += 1
					print("  dir=%v drawn=%8.2f law=%8.2f gap=%+8.2f" \
						% [dir, drawn_h, law_h, gap])
	print("NEAR_TRIANGLES compared; worst |gap| = %0.2f m" % worst)
	_check("the census compared real drawn triangles", compared > 0, "triangles=%d" % compared)
	_check("the drawn ground stays within %.1f m of the walk law" % play_bound,
		worst <= play_bound, "worst |gap| = %.2f m" % worst)
	Receipts.finish(_passes, _fails, "probe_walk_mesh_gap")
