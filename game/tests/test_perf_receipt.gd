## test_perf_receipt -- R0 of labs/OPTIMIZATION_NIGHT.md: one table, every round.
##
## The perf plan's rule is "no round without a receipt", and a receipt is only
## worth having if the same instrument produces it before and after. This boots
## the REAL globe, reports the table, and asserts the half a headless host can
## honestly prove:
##
##   * the structural draw bill (meshes / multimeshes / instances / materials)
##     is the same number on every machine, so it is asserted;
##   * wall-clock numbers (boot ms, frame cost) are reported as [info] and NEVER
##     asserted -- a loaded runner burns seconds without the code changing (the
##     flake law in labs/AGENTS_LOG.md);
##   * the counter is PROVEN live: adding one mesh with one new material must
##     move the bill by exactly one of each, or the leg would pass on a constant;
##   * the T099/T103 perf ceilings pin nodes / meshes / batches / instances /
##     materials / batched triangles / static mesh triangles so the
##     T096/T097/T099/T103 wins cannot drift back.
##
## draw_calls / primitives / video_mem_mb are 0 here BY DESIGN: a headless host
## runs the dummy renderer. The browser read (`play.mjs perf`, the in-page hook)
## is the receipt for those fields.
##
## Run: godot --headless --path game --script res://tests/test_perf_receipt.gd
extends SceneTree

const Receipt = preload("res://core/utils/perf_receipt.gd")

const OPEN_WORLD_M: float = 20000.0
const FRAME_SAMPLES: int = 120
## The web wire lives OUTSIDE the Godot project root (repo/web), so it is
## reached through the project path, never res://.
const WIRE_HASH_NAME: String = "game.pck.hash"
## T099/T103/T107 perf ceilings: each ceiling is the measured after value at
## this test's own seat (2026-12-28) plus ~10-25% headroom for streamed
## chunks; the earlier bill is named beside each so a regression is read off
## the line. T107 (R5, WorkerThreadPool chunk generation) derives chunks off
## the main thread, so the fixed 120-frame seat holds more streamed chunks
## than the T103 synchronous seat did (cairn 25df7e34 at this seat: nodes
## 3,675 / meshes 926 / multimeshes 119 / instances 39,330 / batch tris
## 352,754; clean-worktree T107 runs read 3,801-3,821 / 953-958 /
## 192-203 / 39,944-40,044 / 392,132-398,620). The bill keeps growing after
## the seat while chunks stream (T107: 386 batches at +840 frames), so these
## ceilings bound the seat reading only.
## The mesh ceiling moved on 2026-12-31 because content rows consumed the
## headroom, and the measurement says which. The T107 seat (25df7e34) reads
## 926 meshes under its own 950 ceiling; 2239daf3 reads 1105; 113a9de1 --
## #494's six sewn gliders -- reads 1106, so the gliders cost ONE mesh and the
## +179 arrived across the rows between T107 and 2239daf3: T159 mounts, T159
## notice boards, T160 quartermasters, the mail posts (4cb7c024), T161 rider
## gear and T161 rival standing. The ceiling is 1106 + 12 %.
## The NODE and MESH-TRIANGLE ceilings moved on 2027-01-02, and a census named
## the movers the same way the material note does. The seat is deterministic on
## a quiet host (three local runs read nodes 4,302 / 4,302 / 4,302 and mesh tris
## 418,579-418,771, and CI read 4,290 / 418,735 on the same tree), so this was
## content, not load: a census diffed between the last green staging seat
## (3e2018d7: nodes 3,751 / meshes 941 / 321 materials / 377,478 tris) and
## dd706b9c (4,230 / 1,224 / 372 / 418,579) names what arrived --
## `landmark_biome_swamp_causeway` (0 -> 6 meshes / 20,156 tris) and
## `landmark_biome_badlands_arch` (0 -> 4 / 10,278) from the CauseWay and
## Emberreach seating, the merged-dress groups that absorb the props they seat
## (`MergedDress0` 14,428 -> 29,586, `MergedDress1` 7,984 -> 26,240), and the
## capitol belt that T174 moved from 9 km off its radial onto the ground a
## player walks. The old ceilings (4,250 / 410,000) were pinned before those
## landed. Both new values are the measured seat + ~10 %, the same discipline
## the mesh and material ceilings use.
## The MESH and MATERIAL ceilings moved with them, because the same content ate
## their headroom: meshes read 1,242 against a 1,240 ceiling (it was passing AT
## the ceiling, which is how a budget reports nothing until it reports a red),
## and materials 372 against 380. The rounds that landed between the two seats
## are the ones to read: the CauseWay and Emberreach seating, T174's capitol
## belt, #549's admin model and its three ranks, and the freebuff data rows
## (#557/#568). Every ceiling here is still measured + ~10-12 %; none was raised
## to fit a number that had drifted without a name attached.
## The MATERIAL ceiling moved the same way, and a one-off census named the
## movers (one line per distinct material -- owner node, shader, albedo -- at
## this same seat, diffed between two trees). T163 read 337; cairn 0006ae47
## read 341, and all four rows belonged to ee0be16d (T0G0HZ CauseWay +
## Emberreach seating): Emberreach's terrain-conforming apron and seated slabs
## add `_BAD_BASE` and `_BAD_EDGE`, the marsh basin adds `_SWA_BANK`, the
## verdant shrine cache adds its own timber, and the contact shadows add one
## more -- except that material was `_BAD_SHADOW` and `_SWA_SHADOW`, TWO
## instances of the SAME `_make_shadow()` (it takes no arguments), so that
## duplicate went.
## #533 then replaced the four badlands stone materials with one procedural
## stone shader, so the seat reads 337 again -- the same number T163 read,
## arrived at differently. The ceiling stays at 337 + 12 % = 380 rather than
## tightening to the current reading, because STREAMING MOVES THIS SEAT: the
## same journey measured 1149, 1161 and 1164 meshes on different runs, and a
## material travels with a chunk that streams in.
const CEIL_NODES: int = 4750          # T097: 3,695; T099: 3,634; T103: 3,650; T107 3,801-3,821; 2027-01-02: 4,302
const CEIL_MESHES: int = 1380         # T097: 901; T099: 903; T103: 913; T107 seat 926; 2026-12-31: 1106; 2027-01-02: 1,242
const CEIL_MULTIMESHES: int = 260     # T097: 180; T099: 116; T103: 116; T107 measured 192-203
const CEIL_MM_INSTANCES: int = 44000  # T097: 39,286; T099: 39,311; T103: 39,308; T107 measured 39,944-40,044
const CEIL_MATERIALS: int = 420       # T097: 313; T099: 313; T103: 320; T107: 323; T163: 337; 2026-12-31: 337; 2027-01-02: 372
const CEIL_BATCH_TRIS: int = 460000   # T097: 348,356; T099: 349,892; T103: 349,850; T107 measured 392,132-398,620
const CEIL_MESH_TRIS: int = 460000    # T103: 611,474 at boot before the caps, 376,974 at this seat; T107 377,622-377,682; 2027-01-02: 418,771

var _pass: int = 0
var _fail: int = 0
var _boot_ms: int = 0


func _init() -> void:
	_boot_ms = Time.get_ticks_msec()
	call_deferred("_run")


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("PASS: %s%s" % [label, (" -- " + detail) if detail != "" else ""])
	else:
		_fail += 1
		print("FAIL: %s%s" % [label, (" -- " + detail) if detail != "" else ""])


func _info(label: String, value: String) -> void:
	print("  [info] %s: %s" % [label, value])


func _run() -> void:
	await process_frame
	var boot = load("res://tests/support/globe_boot.gd")
	if boot == null:
		_check("A the globe boot helper loads", false, "res://tests/support/globe_boot.gd missing")
		_finish()
		return
	var t_globe: int = Time.get_ticks_msec()
	var globe: Node = await boot.boot(self, OPEN_WORLD_M, "")
	var globe_ms: int = Time.get_ticks_msec() - t_globe
	var hero = boot.player(globe) if globe != null else null
	_check("A the real globe boots with its own scene player", globe != null and hero != null,
			"globe=%s player=%s" % [str(globe != null), str(hero != null)])
	if globe == null:
		_finish()
		return

	# -- B the runtime block: every field present, correct type -------------
	var block: Dictionary = Receipt.block()
	var want: Array = ["fps", "frame_ms", "memory_mb", "objects", "nodes",
			"draw_calls", "primitives", "video_mem_mb"]
	var missing: Array = []
	for k in want:
		if not block.has(k):
			missing.append(k)
	_check("B the runtime block carries every field the door and the page report",
			missing.is_empty(), "missing=%s" % str(missing))
	_info("engine start -> this test", "%d ms" % _boot_ms)
	_info("globe boot", "%d ms" % globe_ms)

	# -- C the steady-state frame cost (info only) --------------------------
	var deltas: Array[float] = []
	for i in range(FRAME_SAMPLES):
		var t0: int = Time.get_ticks_usec()
		await process_frame
		deltas.append(float(Time.get_ticks_usec() - t0) / 1000.0)
	deltas.sort()
	var p50: float = deltas[int(0.50 * float(deltas.size() - 1))]
	var p99: float = deltas[int(0.99 * float(deltas.size() - 1))]
	_info("frame CPU p50 / p99 (%d frames, dummy renderer)" % FRAME_SAMPLES,
			"%.2f ms / %.2f ms" % [p50, p99])
	_check("C the frame pump really ran and produced a finite p50",
			deltas.size() == FRAME_SAMPLES and is_finite(p50) and p50 >= 0.0,
			"%d samples, p50 %.2f ms" % [deltas.size(), p50])

	# -- D the structural draw bill (asserted: same number everywhere) ------
	# Settle the async build lanes before the asserted bill: T109 stages the
	# cap/ring installs on the tick budget, so a cold-build job or a prop
	# batch can land between D and E and move the bill by more than the
	# probe's +1 (observed: meshes +4 on a loaded host). Wait for the lanes
	# to report no pending work AND the bill to hold still for 3 frames.
	var clipmap = globe.get("clipmap")
	var settle_deadline: int = Time.get_ticks_msec() + 60000
	var settle_frames: int = 0
	var settle_stable: int = 0
	var settle_prev: Dictionary = {}
	while Time.get_ticks_msec() < settle_deadline and settle_stable < 3:
		var pending: int = 0
		if clipmap != null and clipmap.has_method("mesh_pending"):
			pending = int(clipmap.mesh_pending())
		var settle_now: Dictionary = Receipt.draw_bill(globe)
		if pending == 0 and settle_now == settle_prev:
			settle_stable += 1
		else:
			settle_stable = 0
		settle_prev = settle_now
		if settle_stable >= 3:
			break
		await process_frame
		settle_frames += 1
	_info("build lanes settled before the draw bill", "%d frames (stable=%d, pending=%d)" % [settle_frames, settle_stable, int(clipmap.mesh_pending()) if clipmap != null else 0])
	# A SETTLE THAT TIMED OUT MEASURES A PARTIAL BILL, and a partial bill is
	# always SMALLER than the world it stands in -- so a loaded host would pass
	# every ceiling below by never finishing the stream. The seat is a reading
	# only once the lanes say they are done, and that is asserted, not assumed.
	_check("D0 the build lanes settled before the bill (a partial bill is not a reading)",
			settle_stable >= 3, "frames=%d stable=%d of 3" % [settle_frames, settle_stable])
	var bill: Dictionary = Receipt.draw_bill(globe)
	_info("draw bill", "nodes=%d meshes=%d multimeshes=%d instances=%d materials=%d" % [
			int(bill["nodes"]), int(bill["meshes"]), int(bill["multimeshes"]),
			int(bill["multimesh_instances"]), int(bill["materials"])])
	var drawn: int = int(bill["meshes"]) + int(bill["multimeshes"])
	_check("D the live globe carries a real draw bill (batches or meshes present)",
			drawn > 0 and int(bill["materials"]) > 0,
			"meshes=%d multimeshes=%d materials=%d" % [
					int(bill["meshes"]), int(bill["multimeshes"]), int(bill["materials"])])
	_check("D2 the batched families carry many instances (a batch is not one prop)",
			int(bill["multimesh_instances"]) > int(bill["multimeshes"]),
			"%d instances across %d batches" % [int(bill["multimesh_instances"]), int(bill["multimeshes"])])

	# -- E fails-first: the counter is LIVE, not a constant -----------------
	# THE PROBE'S DELTA IS MEASURED AGAINST A FRESH BASELINE, up to three
	# times. The lanes are time-sliced, so the single frame the probe lives
	# through can also carry a chunk install: that read meshes +3 / materials
	# +1 with the material being the probe's, and charged two streamed meshes
	# to a counter that was working fine. A retry re-baselines AFTER the chunk
	# lands instead of widening the tolerance, so a counter that cannot move
	# still fails all three times.
	var d_mesh: int = 0
	var d_mat: int = 0
	var e_attempts: int = 0
	while e_attempts < 3:
		e_attempts += 1
		var e_base: Dictionary = Receipt.draw_bill(globe)
		var probe := MeshInstance3D.new()
		probe.name = "PerfReceiptProbe"
		probe.mesh = QuadMesh.new()
		var probe_mat := StandardMaterial3D.new()
		probe_mat.albedo_color = Color(0.123, 0.456, 0.789)
		probe.material_override = probe_mat
		globe.add_child(probe)
		await process_frame
		var after: Dictionary = Receipt.draw_bill(globe)
		d_mesh = int(after["meshes"]) - int(e_base["meshes"])
		d_mat = int(after["materials"]) - int(e_base["materials"])
		probe.queue_free()
		await process_frame
		if d_mesh == 1 and d_mat == 1:
			break
	_check("E one added mesh with one new material moves the bill by exactly one of each",
			d_mesh == 1 and d_mat == 1,
			"meshes +%d, materials +%d in %d attempt(s) (a counter that cannot move proves nothing)" % [
					d_mesh, d_mat, e_attempts])

# -- F the memory bill (info + a sanity floor) -------------------------
	_info("memory / objects", "static=%.2f MB peak=%.2f MB objects=%d nodes=%d" % [
			float(block["memory_mb"]),
			snapped(Performance.get_monitor(Performance.MEMORY_STATIC_MAX) / Receipt.BYTES_MB, 0.01),
			int(block["objects"]), int(block["nodes"])])
	_check("F the memory bill is real (static memory and object count are positive)",
			float(block["memory_mb"]) > 0.0 and int(block["objects"]) > 0,
			"%.2f MB, %d objects" % [float(block["memory_mb"]), int(block["objects"])])

	# -- G the wire bill: what THIS checkout carries -----------------------
	# game.wasm and game.pck are served from R2, not tracked (the pck hash is the
	# only tracked wire fact). A receipt that invented a size would be worse than
	# one that says "not in this checkout".
	# res:// globalizes WITH a trailing slash, so get_base_dir() alone strips only
	# that slash and answers ".../game" -- the repo root is one level above it.
	var web_dir: String = ProjectSettings.globalize_path("res://").rstrip("/").get_base_dir().path_join("web")
	var wasm_bytes: int = _file_bytes(web_dir.path_join("game.wasm"))
	var pck_bytes: int = _file_bytes(web_dir.path_join("game.pck"))
	var hash_text: String = _read_text(web_dir.path_join(WIRE_HASH_NAME)).strip_edges()
	_info("wire", "wasm=%s pck=%s pck_hash=%s" % [
			("%d B" % wasm_bytes) if wasm_bytes >= 0 else "not in checkout",
			("%d B" % pck_bytes) if pck_bytes >= 0 else "not in checkout",
			hash_text.substr(0, 12) if hash_text != "" else "MISSING"])
	_check("G the tracked pck hash is present (the one wire fact git carries)",
			hash_text.length() == 64, "hash='%s'" % hash_text.substr(0, 12))

	# -- H the perf ceiling: the T096/T097/T099 wins cannot drift back ------
	var batch_tris: int = _batch_tris(globe)
	_info("batch primitives", "%d tris across %d batches" % [batch_tris, int(bill["multimeshes"])])
	_check("H1 nodes stay under the T099 ceiling", int(bill["nodes"]) <= CEIL_NODES,
			"nodes=%d ceiling=%d" % [int(bill["nodes"]), CEIL_NODES])
	_check("H2 meshes stay under the T099 ceiling", int(bill["meshes"]) <= CEIL_MESHES,
			"meshes=%d ceiling=%d" % [int(bill["meshes"]), CEIL_MESHES])
	_check("H3 MultiMesh batches stay under the T099 ceiling", int(bill["multimeshes"]) <= CEIL_MULTIMESHES,
			"multimeshes=%d ceiling=%d" % [int(bill["multimeshes"]), CEIL_MULTIMESHES])
	_check("H4 MultiMesh instances stay under the T099 ceiling", int(bill["multimesh_instances"]) <= CEIL_MM_INSTANCES,
			"instances=%d ceiling=%d" % [int(bill["multimesh_instances"]), CEIL_MM_INSTANCES])
	_check("H5 distinct materials stay under the T099 ceiling", int(bill["materials"]) <= CEIL_MATERIALS,
			"materials=%d ceiling=%d" % [int(bill["materials"]), CEIL_MATERIALS])
	_check("H6 batched primitives stay under the T099 ceiling", batch_tris <= CEIL_BATCH_TRIS,
			"batch_tris=%d ceiling=%d" % [batch_tris, CEIL_BATCH_TRIS])
	var mesh_tris: int = _mesh_tris(globe)
	_info("static mesh triangles", "%d tris across %d meshes" % [mesh_tris, int(bill["meshes"])])
	_check("H7 static mesh triangles stay under the T103 ceiling", mesh_tris <= CEIL_MESH_TRIS,
			"mesh_tris=%d ceiling=%d" % [mesh_tris, CEIL_MESH_TRIS])
	var tickers: int = _active_tickers(globe)
	_info("active process tickers (info only; sky clock and timers vary)", "%d" % tickers)

	print(Receipt.format_block(block))
	_finish()


## Static mesh triangle bill: every MeshInstance3D's mesh triangles (the T103
## caps cut this from ~611k to ~377k at boot; dress-merged groups carry the
## capped prop cylinders).
func _mesh_tris(scene_root: Node) -> int:
	var total: int = 0
	var stack: Array[Node] = [scene_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			total += _one_mesh_tris((n as MeshInstance3D).mesh)
	return total


## Nodes whose process tick is ON right now (T103 sleeps idle actor components;
## reported as info only because sky and timer tickers follow the wall clock).
func _active_tickers(scene_root: Node) -> int:
	var n_on: int = 0
	var stack: Array[Node] = [scene_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n.is_processing():
			n_on += 1
	return n_on


func _one_mesh_tris(mesh: Mesh) -> int:
	var tris: int = 0
	for i in range(mesh.get_surface_count()):
		var arr: Array = mesh.surface_get_arrays(i)
		var idx = arr[Mesh.ARRAY_INDEX]
		if idx != null and idx.size() > 0:
			tris += int(idx.size()) / 3
		else:
			var verts = arr[Mesh.ARRAY_VERTEX]
			if verts != null:
				tris += int(verts.size()) / 3
	return tris


## Batched triangle bill: every MultiMeshInstance3D's mesh triangles times its
## instance count (the wildflower/stem bill lives here). An indexed mesh packs
## its vertex list, so the index array is read when present.
func _batch_tris(scene_root: Node) -> int:
	var total: int = 0
	var stack: Array[Node] = [scene_root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		if n is not MultiMeshInstance3D:
			continue
		var mm: MultiMesh = (n as MultiMeshInstance3D).multimesh
		if mm == null or mm.mesh == null or mm.instance_count <= 0:
			continue
		total += _one_mesh_tris(mm.mesh) * mm.instance_count
	return total


func _file_bytes(path: String) -> int:
	if not FileAccess.file_exists(path):
		return -1
	return int(FileAccess.get_file_as_bytes(path).size())


func _read_text(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	return "" if f == null else f.get_as_text()


func _finish() -> void:
	print("\n[test_perf_receipt] %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
