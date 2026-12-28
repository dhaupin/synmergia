## test_clipmap_global_lattice.gd -- the terrain centre lattice works everywhere.
##
## `GlobeClipmap._snap_dir` folds a direction onto a fixed 4 m arc lattice
## about the spawn frame so the tessellation stays global and stable. The old
## fold added `d.east` / `d.north` straight back into the spawn tangent plane:
## that only reconstructs near the spawn. At the Sun Pans (125 deg away) the
## snapped centre landed 86 deg off, so every update re-centred, re-queued all
## rings, and the atoll drew no terrain at all.
##
##   L1  for a sweep of directions over the whole sphere the snapped centre is
##       within 1.5 lattice cells of the input (metres of arc);
##   L2  the lattice is idempotent (snap(snap(d)) == snap(d));
##   L3  the Sun Pans direction survives: a re-centre there lands on the pans
##       and a second update does NOT re-centre again;
##   L4  the cold build at the pans draws ground around the pans: the cap
##       mesh centre is within one ring of the pans direction, not 86 deg off.
## Run: godot --headless --path . --script res://tests/test_clipmap_global_lattice.gd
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
	var arc_m: float = 4.0
	var world := Node3D.new()
	root.add_child(world)
	var cm = Clipmap.new()
	cm.configure(R, 7.0, world)
	cm.terrain_on = true

	# L1: sweep directions over the sphere (including far and antipodal).
	var worst_m: float = 0.0
	var worst_dir := Vector3.ZERO
	var n: int = 0
	for i in range(12):
		var lat: float = deg_to_rad(-75.0 + 150.0 * float(i) / 11.0)
		for j in range(24):
			var lon: float = TAU * float(j) / 24.0
			var d: Vector3 = Vector3(cos(lat) * cos(lon), sin(lat), cos(lat) * sin(lon))
			var s: Vector3 = cm.call("_snap_dir", d)
			var err_m: float = s.angle_to(d) * R
			n += 1
			if err_m > worst_m:
				worst_m = err_m
				worst_dir = d
	_check("L1 %d directions snap within 1.5 cells (worst %.2f m, cell %.1f m)" % [n, worst_m, arc_m],
		worst_m <= arc_m * 1.5)

	# L2: idempotent.
	var pans: Vector3 = TerrainGen.sun_pans_dir().normalized()
	var s1: Vector3 = cm.call("_snap_dir", pans)
	var s2: Vector3 = cm.call("_snap_dir", s1)
	_check("L2 snap is idempotent", s1.angle_to(s2) * R < 0.01)

	# L3: the Sun Pans (the measured 86 deg failure).
	_check("L3 Sun Pans snap error is small (%.2f m, was ~30000 m)" % (s1.angle_to(pans) * R),
		s1.angle_to(pans) * R <= arc_m * 1.5)
	cm.update(pans * (R + 122.0))
	var c1: Vector3 = cm._center_dir
	_check("L3 the clipmap centre lands on the Sun Pans",
		c1.angle_to(pans) * R <= arc_m * 1.5)
	cm.update(pans * (R + 122.0))
	var c2: Vector3 = cm._center_dir
	_check("L3 a second update at the pans does NOT re-centre", c1.is_equal_approx(c2))

	# L4: the cold build puts the cap mesh around the pans, not 86 deg off.
	cm.build_all()
	var cap: MeshInstance3D = cm._cap_mesh
	var ok_center := false
	var cap_err_m := -1.0
	if cap != null and cap.mesh != null and cap.mesh.get_surface_count() > 0:
		var arr: Array = cap.mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var mean := Vector3.ZERO
		for p in verts:
			mean += p
		if verts.size() > 0:
			mean /= float(verts.size())
			cap_err_m = mean.normalized().angle_to(pans) * R
			ok_center = cap_err_m < 1500.0
	_check("L4 built cap mesh sits over the Sun Pans (centre %.0f m off, was ~30000 m)" % cap_err_m, ok_center)

	# L5: the courier near-field lattice is untouched: the cove snaps in place.
	var cove: Vector3 = TerrainGen.cove_bearing_dir(90.0, 0.049)
	var sc: Vector3 = cm.call("_snap_dir", cove)
	_check("L5 the cove still snaps within one cell (%.2f m)" % (sc.angle_to(cove) * R),
		sc.angle_to(cove) * R <= arc_m * 1.5)

	# L6: a teleport (jump far past the hysteresis ring) re-centres at once and
	# the cold rebuild runs ASYNC (R5): the derives run on WorkerThreadPool and
	# the cap / rings / detail patches install on the main thread over the next
	# budgeted ticks (mesh_pending() > 0 until the last one lands). The old
	# synchronous build_all() in that tick was the 4 s freeze. Pump the ticks
	# until the rebuild drains, then assert the installed cap is over `far`.
	var far: Vector3 = Vector3(-0.6, 0.5, 0.62).normalized()
	var tele_t0: int = Time.get_ticks_msec()
	cm.update(far * (R + 500.0))
	var tele_ms: int = Time.get_ticks_msec() - tele_t0
	var pump: int = 0
	while cm.mesh_pending() > 0 and pump < 4000:
		cm.update(far * (R + 500.0))
		await process_frame
		pump += 1
	_check("L6 the teleport update returns without the synchronous cold build (%d ms, rebuild pumped %d ticks, %d pending)" % [tele_ms, pump, cm.mesh_pending()],
		tele_ms < 2000 and cm.mesh_pending() == 0)
	var cj: Vector3 = cm._center_dir
	var cap_err_j: float = 99999.0
	if cap != null and cap.mesh != null and cap.mesh.get_surface_count() > 0:
		var arrj: Array = cap.mesh.surface_get_arrays(0)
		var vj: PackedVector3Array = arrj[Mesh.ARRAY_VERTEX]
		var mj := Vector3.ZERO
		for p in vj:
			mj += p
		if vj.size() > 0:
			mj /= float(vj.size())
			cap_err_j = mj.normalized().angle_to(far) * R
	_check("L6 a teleport re-centres on the far direction (%.1f m)" % (cj.angle_to(far) * R),
		cj.angle_to(far) * R <= arc_m * 1.5)
	_check("L6 the teleport rebuild installs the cap and detail patches (cap %.0f m off, %d detail patches, %d jobs left)" % [cap_err_j, cm.detail_patch_count(), cm._jobs.size()],
		cap_err_j < 1500.0 and cm.detail_patch_count() >= 1 and cm._jobs.is_empty())

	print("test_clipmap_global_lattice: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
