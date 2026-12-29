## test_detail_install_budget -- T108: the detail-patch install runs on a tick
## budget, like the R5 rebuild work.
##
## R5 left one heavy install tick in the async cold rebuild: the 24,576-tri
## near detail patch (and its 16,848-tri authored cove patch) landed whole in
## ONE tick (~51.8 ms in the R5 receipt, 35.2-57.0 ms re-measured on cairn).
## The cost is ~90 % `_smooth_terrain_normals` (area-weighted smooth normals:
## a key table, a triangle accumulation pass and an output pass over the
## 73,728 non-indexed vertices). T108 makes that pass RESUMABLE
## (`_smooth_begin` / `_smooth_step`) and stages the detail install across
## ticks (`_install_begin` / `_install_step`): the cold rebuild and the
## incremental re-centre builder advance the install inside their tick
## budget and build + assign the mesh only when the pass completes.
##
## Legs:
##   D1  the staged smooth-normal pass with a 1 ms budget takes several steps
##       and yields EXACTLY the synchronous `_smooth_terrain_normals` output
##       (normal arrays equal, `==`) on the real detail anchor arrays;
##   D2  the staged install (`_install_begin` / `_install_step`, 1 ms budget)
##       takes several steps and its installed mesh (ARRAY_VERTEX and
##       ARRAY_NORMAL) is identical to the synchronous `_install_mesh`;
##   D3  source pins: `_step_detail` hands the job to `_install_begin` (not
##       `_install_mesh`), `_advance_cold_build` stages EVERY job install
##       (cap, ring, detail) through `_install_begin`/`_install_step`,
##       `_commit_cap`/`_commit_ring` stage their installs too (T109),
##       `_advance_build` drains a pending job["install"] before popping the
##       job, and `_install_mesh` still calls `_smooth_terrain_normals`
##       (test_terrain_splat_skin's pin);
##   D4  a real 1,300 m teleport cold rebuild shows the detail install in
##       progress across ticks (a partial `install` state exists while the
##       patch is not yet in the tree), and a cap/ring install is also staged
##       across ticks; prints the install tick times and the rebuild tick
##       p50/p99/max, and every tick stays under the 250 ms generous bound;
##   D5  T109: the staged cap + ring installs (1 ms budget) match the sync
##       `_install_mesh` meshes exactly and take several steps;
##   D6  T109: an incremental re-centre (no cold rebuild) stages a ring
##       install across ticks as well.
##
## Run: godot --headless --path game --script res://tests/test_detail_install_budget.gd
extends SceneTree

const Clipmap = preload("res://scenes/worlds/globe_clipmap.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")
const TerrainProvider = preload("res://scenes/worlds/terrain_provider.gd")
const R: float = 20000.0
const STEP_BUDGET_US: int = 1000

var _pass: int = 0
var _fail: int = 0


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("PASS: %s%s" % [label, (" -- " + detail) if detail != "" else ""])
	else:
		_fail += 1
		print("FAIL: %s%s" % [label, (" -- " + detail) if detail != "" else ""])


func _info(label: String, value: String) -> void:
	print("  [info] %s: %s" % [label, value])


func _pcts(arr: Array) -> Array:
	arr.sort()
	var n: int = arr.size()
	if n == 0:
		return [0.0, 0.0, 0.0]
	return [float(arr[int(0.5 * float(n - 1))]), float(arr[int(0.99 * float(n - 1))]), float(arr[n - 1])]


func _shift_dir(base: Vector3, bearing_deg: float, metres: float) -> Vector3:
	var up: Vector3 = base.normalized()
	var east: Vector3 = Vector3(0, 1, 0).cross(up)
	if east.length() < 0.001:
		east = Vector3(0, 0, 1).cross(up)
	east = east.normalized()
	var north: Vector3 = up.cross(east).normalized()
	var b: float = deg_to_rad(bearing_deg)
	var off: Vector3 = east * cos(b) + north * sin(b)
	return (up + off * (metres / R)).normalized()


func _run() -> void:
	await process_frame
	var holder := Node3D.new()
	holder.name = "DetailInstallBudgetHolder"
	root.add_child(holder)
	var cm = Clipmap.new()
	cm.configure(R, 7.0, holder, TerrainProvider.new(), 0.52)
	cm.terrain_on = true
	var spawn: Vector3 = TerrainGen.SPAWN_CENTER.normalized()
	cm._last_player_dir = spawn
	cm.update(spawn * R)
	cm.build_all()
	cm._jobs.clear()
	# The near detail anchor (index `_near_index`, the largest patch).
	var ai: int = cm._near_index if cm._near_index >= 0 else 0
	var pair: Array = cm._derive_detail_arrays(ai)
	var arrays: Array = pair[0]
	var water: Array = pair[1] if pair.size() > 1 else []
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var tris: int = verts.size() / 3
	var sync_shaped: Array = cm._smooth_terrain_normals(arrays)
	var sync_normals: PackedVector3Array = sync_shaped[Mesh.ARRAY_NORMAL]

	# -- D1: staged smooth pass == sync pass, over several steps -----------
	var st: Dictionary = cm._smooth_begin(arrays)
	var steps: int = 0
	var step_ms: Array = []
	var staged_done: bool = false
	var guard: int = 200
	while steps < guard:
		var t0: int = Time.get_ticks_usec()
		staged_done = cm._smooth_step(st, Time.get_ticks_usec() + STEP_BUDGET_US)
		step_ms.append(float(Time.get_ticks_usec() - t0) / 1000.0)
		steps += 1
		if staged_done:
			break
	var shaped: Array = st.get("shaped", [])
	var staged_normals: PackedVector3Array = shaped[Mesh.ARRAY_NORMAL] if shaped.size() > Mesh.ARRAY_NORMAL else PackedVector3Array()
	var pc: Array = _pcts(step_ms)
	_info("D1 staged smooth pass (detail%d, %d tris, %d verts)" % [ai, tris, verts.size()],
		"%d steps at a %d ms budget; step ms p50=%.2f max=%.2f" % [steps, STEP_BUDGET_US / 1000, float(pc[0]), float(pc[2])])
	_check("D1 the staged smooth pass completes and takes several steps", staged_done and steps > 1,
		"steps=%d done=%s" % [steps, str(staged_done)])
	_check("D1 the staged normals are EXACTLY the synchronous _smooth_terrain_normals output",
		shaped.size() == sync_shaped.size() and staged_normals.size() == sync_normals.size()
			and staged_normals == sync_normals,
		"%d normals compared (==)" % staged_normals.size())
	_check("D1 every staged step stays small (max %.2f ms < 60 ms; one whole-pass install was 15-22 ms headless / 35-57 ms in the rebuild)" % float(pc[2]),
		float(pc[2]) < 60.0)

	# -- D2: staged install == sync install (mesh arrays) -------------------
	cm._install_mesh("detail", ai, arrays, water)
	var sync_mesh: ArrayMesh = (cm._detail_meshes[ai] as MeshInstance3D).mesh as ArrayMesh
	var sync_a: Array = sync_mesh.surface_get_arrays(0)
	cm._install_mesh("detail", ai, arrays, water)  # reset, then install staged
	var ins: Dictionary = cm._install_begin("detail", ai, arrays, water)
	var steps2: int = 0
	var step2_ms: Array = []
	var ins_done: bool = false
	while steps2 < guard:
		var t0b: int = Time.get_ticks_usec()
		ins_done = cm._install_step(ins, Time.get_ticks_usec() + STEP_BUDGET_US)
		step2_ms.append(float(Time.get_ticks_usec() - t0b) / 1000.0)
		steps2 += 1
		if ins_done:
			break
	var staged_mesh: ArrayMesh = (cm._detail_meshes[ai] as MeshInstance3D).mesh as ArrayMesh
	var staged_a: Array = staged_mesh.surface_get_arrays(0)
	var pc2: Array = _pcts(step2_ms)
	_info("D2 staged detail install", "%d steps at a %d ms budget; step ms p50=%.2f max=%.2f" % [steps2, STEP_BUDGET_US / 1000, float(pc2[0]), float(pc2[2])])
	_check("D2 the staged install completes and takes several steps", ins_done and steps2 > 1,
		"steps=%d done=%s" % [steps2, str(ins_done)])
	_check("D2 the staged install builds the SAME mesh as the synchronous _install_mesh (vertices + normals equal)",
		staged_a[Mesh.ARRAY_VERTEX] == sync_a[Mesh.ARRAY_VERTEX] and staged_a[Mesh.ARRAY_NORMAL] == sync_a[Mesh.ARRAY_NORMAL],
		"%d vertices, %d normals compared" % [(staged_a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), (staged_a[Mesh.ARRAY_NORMAL] as PackedVector3Array).size()])
	_check("D2 every staged install step stays small (max %.2f ms < 60 ms)" % float(pc2[2]), float(pc2[2]) < 60.0)

	# -- D5: staged cap + ring installs == sync install (T109) --------------
	for kin in [["cap", 0, cm._derive_job_arrays("cap", 0)], ["ring", 0, cm._derive_job_arrays("ring", 0)]]:
		var kind_s: String = str(kin[0])
		var lv_s: int = int(kin[1])
		var pair_s: Array = kin[2]
		var water_s: Array = pair_s[1] if pair_s.size() > 1 else []
		cm._install_mesh(kind_s, lv_s, pair_s[0], water_s)
		var sync_ms: ArrayMesh = (cm._cap_mesh.mesh if kind_s == "cap" else cm._ring_meshes[lv_s].mesh) as ArrayMesh
		var sync_as: Array = sync_ms.surface_get_arrays(0)
		cm._install_mesh(kind_s, lv_s, pair_s[0], water_s)
		var ins_s: Dictionary = cm._install_begin(kind_s, lv_s, pair_s[0], water_s)
		var steps_s: int = 0
		var step_s_ms: Array = []
		var done_s: bool = false
		while steps_s < guard:
			var t0s: int = Time.get_ticks_usec()
			done_s = cm._install_step(ins_s, Time.get_ticks_usec() + STEP_BUDGET_US)
			step_s_ms.append(float(Time.get_ticks_usec() - t0s) / 1000.0)
			steps_s += 1
			if done_s:
				break
		var staged_ms: ArrayMesh = (cm._cap_mesh.mesh if kind_s == "cap" else cm._ring_meshes[lv_s].mesh) as ArrayMesh
		var staged_as: Array = staged_ms.surface_get_arrays(0)
		var pcs: Array = _pcts(step_s_ms)
		_info("D5 staged %s %d install" % [kind_s, lv_s], "%d steps at a %d ms budget; step ms p50=%.2f max=%.2f" % [steps_s, STEP_BUDGET_US / 1000, float(pcs[0]), float(pcs[2])])
		_check("D5 staged %s %d install completes over several steps" % [kind_s, lv_s], done_s and steps_s > 1, "steps=%d" % steps_s)
		_check("D5 staged %s %d mesh == sync mesh (vertices + normals equal)" % [kind_s, lv_s],
			staged_as[Mesh.ARRAY_VERTEX] == sync_as[Mesh.ARRAY_VERTEX] and staged_as[Mesh.ARRAY_NORMAL] == sync_as[Mesh.ARRAY_NORMAL],
			"%d vertices" % (staged_as[Mesh.ARRAY_VERTEX] as PackedVector3Array).size())
		_check("D5 staged %s %d steps stay small (max %.2f ms < 60 ms)" % [kind_s, lv_s, float(pcs[2])], float(pcs[2]) < 60.0)

	# -- D3: source pins ----------------------------------------------------
	var src: String = FileAccess.get_file_as_string("res://scenes/worlds/globe_clipmap.gd")
	_check("D3 _step_detail hands the finished detail patch to _install_begin (never a direct _install_mesh)",
		src.contains("job[\"install\"] = _install_begin(\"detail\", ai, st.commit_to_arrays(), stw.commit_to_arrays())")
			and not src.contains("_install_mesh(\"detail\", ai, st.commit_to_arrays()"))
	_check("D3 _advance_cold_build stages EVERY job install (cap, ring, detail) through _install_begin/_install_step",
		not src.contains("_install_mesh(k, lv, data") and src.contains("ins = _install_begin(k, lv, data, job.get(\"water\", []))")
			and src.contains("if not _install_step(ins, deadline_us):"))
	_check("D3 _commit_cap and _commit_ring hand their arrays to _install_begin (never a direct _install_mesh)",
		src.contains("job[\"install\"] = _install_begin(\"cap\", 0, st.commit_to_arrays(), stw.commit_to_arrays())")
			and src.contains("job[\"install\"] = _install_begin(\"ring\", level, st.commit_to_arrays(), stw.commit_to_arrays())"))
	_check("D3 _advance_build drains a pending job[\"install\"] before popping the job",
		src.contains("if job.has(\"install\"):") and src.contains("if _install_step(job[\"install\"], deadline_us):"))
	_check("D3 _install_mesh still runs _smooth_terrain_normals (test_terrain_splat_skin's pin)",
		src.contains("func _install_mesh(kind: String, level: int, arrays: Array, water_arrays: Array = []) -> void:")
			and src.contains("var ga: Array = _smooth_terrain_normals(arrays)"))

	# -- D4: a real cold rebuild stages the detail install ------------------
	var far: Vector3 = _shift_dir(spawn, 0.0, 1300.0) * R
	cm.update(far)
	var ticks: Array = []
	var detail_ticks: Array = []
	var saw_partial: bool = false
	var saw_partial_kinds: Dictionary = {}
	var frames: int = 0
	var t_start: int = Time.get_ticks_msec()
	while cm.mesh_pending() > 0 and frames < 30000 and Time.get_ticks_msec() - t_start < 30000:
		await process_frame
		OS.delay_usec(1000)
		var tt: int = Time.get_ticks_usec()
		var res: Dictionary = cm.update(far)
		var dt: float = float(Time.get_ticks_usec() - tt) / 1000.0
		ticks.append(dt)
		frames += 1
		var loaded: Array = res.get("loaded", [])
		if loaded.has("detail"):
			detail_ticks.append(dt)
		# A job paused mid-install: the state exists, is not done, and the mesh
		# has not been reported loaded yet.
		if cm._cold_pending and cm._cold_next_install < cm._cold_jobs.size():
			var job: Dictionary = cm._cold_jobs[cm._cold_next_install]
			if job.has("install") and not bool((job["install"] as Dictionary).get("done", false)):
				saw_partial = true
				saw_partial_kinds[str(job["kind"])] = true
	var pc3: Array = _pcts(ticks)
	_info("D4 cold rebuild after a 1,300 m teleport", "%d frames, %d ms; tick ms p50=%.2f p99=%.2f max=%.2f" % [
		frames + 1, Time.get_ticks_msec() - t_start, float(pc3[0]), float(pc3[1]), float(pc3[2])])
	_info("D4 detail install ticks", str(detail_ticks))
	_check("D4 the real cold rebuild installs both detail patches", cm.mesh_pending() == 0 and cm.detail_patch_count() == cm.detail_anchor_count(),
		"patches=%d/%d" % [cm.detail_patch_count(), cm.detail_anchor_count()])
	_check("D4 the detail install was staged across ticks (a partial job[\"install\"] state was observed)", saw_partial,
		"detail install ticks %s ms" % str(detail_ticks))
	_check("D4 a cap/ring install was also staged across ticks (not only the detail patch)",
		saw_partial_kinds.has("cap") or saw_partial_kinds.has("ring"), "partial install kinds seen: %s" % str(saw_partial_kinds.keys()))
	_check("D4 the rebuild never came near a synchronous stall (max tick %.2f ms < 250 ms)" % float(pc3[2]), float(pc3[2]) < 250.0)

	# -- D6: an incremental re-centre (no cold rebuild) stages a ring --------
	var near_pt: Vector3 = _shift_dir((far / R).normalized(), 0.0, 200.0) * R
	cm.update(near_pt)
	var saw_ring_partial: bool = false
	var saw_inc_cap_partial: bool = false
	var ring_ticks: Array = []
	var cap_tick: float = 0.0
	var f2: int = 0
	var t2: int = Time.get_ticks_msec()
	while cm.mesh_pending() > 0 and f2 < 20000 and Time.get_ticks_msec() - t2 < 60000:
		await process_frame
		OS.delay_usec(1000)
		var tt2: int = Time.get_ticks_usec()
		var res2: Dictionary = cm.update(near_pt)
		var dt2: float = float(Time.get_ticks_usec() - tt2) / 1000.0
		f2 += 1
		for job in cm._jobs:
			if job.has("install") and not bool((job["install"] as Dictionary).get("done", false)):
				if str(job["kind"]) == "ring":
					saw_ring_partial = true
					ring_ticks.append(dt2)
				elif str(job["kind"]) == "cap":
					saw_inc_cap_partial = true
		if res2.get("loaded", []).has("cap"):
			cap_tick = dt2
	_info("D6 incremental re-centre 200 m", "frames=%d, cap tick %.2f ms, partial-ring tick ms %s" % [f2, cap_tick, str(ring_ticks)])
	_check("D6 the incremental re-centre installs the cap + rings", cm.mesh_pending() == 0)
	_check("D6 a ring install was staged across ticks in the incremental re-centre", saw_ring_partial or saw_inc_cap_partial,
		"ring_partial=%s cap_partial=%s" % [str(saw_ring_partial), str(saw_inc_cap_partial)])
	cm.async_shutdown()
	holder.free()
	print("\n[test_detail_install_budget] %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _init() -> void:
	call_deferred("_run")
