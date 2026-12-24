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
##     move the bill by exactly one of each, or the leg would pass on a constant.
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
	var globe: Node = await boot.boot(self, OPEN_WORLD_M)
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
	var probe := MeshInstance3D.new()
	probe.name = "PerfReceiptProbe"
	probe.mesh = QuadMesh.new()
	var probe_mat := StandardMaterial3D.new()
	probe_mat.albedo_color = Color(0.123, 0.456, 0.789)
	probe.material_override = probe_mat
	globe.add_child(probe)
	await process_frame
	var after: Dictionary = Receipt.draw_bill(globe)
	var d_mesh: int = int(after["meshes"]) - int(bill["meshes"])
	var d_mat: int = int(after["materials"]) - int(bill["materials"])
	_check("E one added mesh with one new material moves the bill by exactly one of each",
			d_mesh == 1 and d_mat == 1,
			"meshes +%d, materials +%d (a counter that cannot move proves nothing)" % [d_mesh, d_mat])
	probe.queue_free()
	await process_frame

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

	print(Receipt.format_block(block))
	_finish()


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
