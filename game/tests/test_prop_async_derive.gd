## test_prop_async_derive.gd -- R5: the prop layer's chunk derive runs on
## WorkerThreadPool workers (core/world/gen_worker.gd); the main thread only
## polls the finished records, merges them into the LRU cache and inserts
## nodes.
##
## Legs:
##   A  a real-frame update() submits jobs and returns WITHOUT deriving: no
##      cache entry, no built chunk, nothing merged yet (negative control
##      against a silent synchronous fallback).
##   B  while the job is pending, real-frame ticks are cheap (reported).
##   C  the worker result is merged and the next ticks build the chunk.
##   D  the async chunk records are IDENTICAL to the synchronous staged derive
##      (drift stage + consume) for the same key, and inside the staged-vs-
##      direct tolerance of derive_fresh (drift/stones counts).
##   E  a chunk whose records are already cached is built on the tick with no
##      worker merge (the cache-hit path).
##   F  shutdown() reaps every in-flight job; a layer used again re-opens the
##      book lazily.
##   G  a real-frame prefetch tick submits the predicted cell to the worker
##      book (no synchronous warm) and the merged cell lands in the cache.
##
## Run: godot --headless --path game --script res://tests/test_prop_async_derive.gd
extends SceneTree

const PropLayer = preload("res://core/world/prop_layer.gd")
const PropChunk = preload("res://core/frame/geometry/prop_chunk.gd")
const Provider = preload("res://scenes/worlds/terrain_provider.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")

const RADIUS: float = 20000.0
const DEPTH: int = 6

var _pass: int = 0
var _fail: int = 0
var _parents: Array = []
var _layers: Array = []


func _init() -> void:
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


func _new_layer() -> Object:
	var parent := Node3D.new()
	get_root().add_child(parent)
	_parents.append(parent)
	var layer = PropLayer.new()
	layer.configure(Provider.new(), RADIUS, parent, DEPTH)
	_layers.append(layer)
	return layer


func _count_drift(data: Dictionary) -> int:
	var n: int = 0
	for rec in data.get("instances", []):
		if str(rec.get("site_id", "")).begins_with("fd_"):
			n += 1
	return n


func _run() -> void:
	await process_frame
	var spawn_dir: Vector3 = TerrainGen.SPAWN_CENTER.normalized()
	var pos: Vector3 = spawn_dir * RADIUS
	var spawn_key: int = PropChunk.chunk_for_dir(spawn_dir, DEPTH)

	# Warm the shared terrain law once on a throwaway layer (face bucket, rock
	# field sectors, height/biome caches) and report the old all-main-thread
	# cold derive cost for comparison; legs A-F then run on a WARM provider.
	var warm_layer = _new_layer()
	var tw: int = Time.get_ticks_usec()
	warm_layer._derive_chunk(spawn_key)
	var cold_derive_ms: float = float(Time.get_ticks_usec() - tw) / 1000.0
	_info("cold synchronous derive of the spawn chunk on the main thread (old path, warm-up)", "%.1f ms" % cold_derive_ms)
	warm_layer.shutdown()

	var layer = _new_layer()

	# -- A: a real-frame update submits jobs and derives nothing inline -----
	var t0: int = Time.get_ticks_usec()
	layer.update(pos)
	var first_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	_info("first update on a warm provider (snapshot prep + submit)", "%.1f ms" % first_ms)
	_check("A1 a real-frame update() submits worker jobs",
		layer._worker != null and layer._worker.in_flight() > 0,
		"in_flight=%d submitted=%d" % [layer._worker.in_flight() if layer._worker != null else -1,
			layer._worker.submitted_total() if layer._worker != null else -1])
	_check("A2 negative control: that update derived nothing synchronously (no cache entry, no built chunk, nothing merged)",
		layer._cache.is_empty() and layer._built.is_empty() and layer._async_merged == 0,
		"cache=%d built=%d merged=%d" % [layer._cache.size(), layer._built.size(), layer._async_merged])

	# -- B/C: pending ticks stay cheap; the result lands and builds ---------
	var pending_ms: Array = []
	var ticks: int = 0
	var build_ms: float = -1.0
	for i in range(900):
		await physics_frame
		var frame_ms: float = _timed_update(layer, pos)
		ticks += 1
		if layer._async_merged == 0:
			pending_ms.append(frame_ms)
		else:
			build_ms = frame_ms
			break
		if layer._built.size() > 0 and layer._async_merged > 0:
			break
	var max_pending: float = 0.0
	var sum_pending: float = 0.0
	for v in pending_ms:
		max_pending = maxf(max_pending, float(v))
		sum_pending += float(v)
	var mean_pending: float = sum_pending / float(maxi(pending_ms.size(), 1))
	_info("pending ticks (worker in flight, no merge yet)", "%d ticks, mean %.2f ms, max %.2f ms" % [pending_ms.size(), mean_pending, max_pending])
	_info("first tick that merged a worker result", "%.2f ms (includes the chunk node insert)" % build_ms)
	_check("B real-frame ticks while the derive is pending stay short (< 60 ms each, mean < 15 ms)",
		pending_ms.size() > 0 and max_pending < 60.0 and mean_pending < 15.0,
		"%d ticks, mean %.2f ms, max %.2f ms" % [pending_ms.size(), mean_pending, max_pending])
	_check("C the worker records are merged and chunks get built",
		layer._async_merged > 0 and layer.built_count() > 0,
		"merged=%d built=%d after %d ticks" % [layer._async_merged, layer.built_count(), ticks])
	if layer._built.is_empty() or layer._async_merged == 0:
		_finish()
		return

	# -- D: the async records equal the synchronous staged derive ------------
	var k: int = int(layer._built.keys()[0])
	_check("D0 the built chunk's records came from the worker cache", layer._cache.has(k),
		"key=%d cache=%d" % [k, layer._cache.size()])
	var got: Dictionary = layer._cache.get(k, {})
	# Synchronous staged derive of the same key on a second layer: the
	# historical streaming path (_drift_step then _derive_chunk consuming the
	# staged prep). RNG order and filters are the same, so the records must be
	# byte-identical.
	var sync_layer = _new_layer()
	sync_layer._drift_step(k, 0)
	var want: Dictionary = sync_layer._derive_chunk(k, true)
	var same_inst: bool = var_to_str(got.get("instances", [])) == var_to_str(want.get("instances", []))
	var same_tufts: bool = var_to_str(got.get("tufts", [])) == var_to_str(want.get("tufts", []))
	var same_stones: bool = var_to_str(got.get("stones", [])) == var_to_str(want.get("stones", []))
	_info("chunk record counts", "instances=%d tufts=%d stones=%d drift=%d" % [
		(got.get("instances", []) as Array).size(), (got.get("tufts", []) as Array).size(),
		(got.get("stones", []) as Array).size(), _count_drift(got)])
	_check("D1 the async chunk records are identical to the synchronous staged derive (instances, tufts, stones)",
		same_inst and same_tufts and same_stones,
		"instances=%s tufts=%s stones=%s" % [str(same_inst), str(same_tufts), str(same_stones)])
	_check("D2 the comparison is non-vacuous (records, stones and drift present)",
		(got.get("instances", []) as Array).size() > 50 and (got.get("stones", []) as Array).size() > 10
			and _count_drift(got) > 0)
	# The direct (non-staged) derive is the same law up to the documented
	# occupancy filter (a staged site inside a rock is dropped, never replaced).
	var fresh: Dictionary = layer.derive_fresh(k)
	var fresh_drift: int = _count_drift(fresh)
	var async_drift: int = _count_drift(got)
	var fresh_stones: int = (fresh.get("stones", []) as Array).size()
	var async_stones: int = (got.get("stones", []) as Array).size()
	_check("D3 async drift/stones match derive_fresh inside the staged-vs-direct tolerance",
		async_drift >= int(floor(float(fresh_drift) * 0.9)) - 1 and async_drift <= fresh_drift
			and async_stones >= int(floor(float(fresh_stones) * 0.9)) and async_stones <= fresh_stones,
		"drift %d/%d stones %d/%d" % [async_drift, fresh_drift, async_stones, fresh_stones])
	sync_layer.shutdown()

	# -- E: the cache-hit path builds without a worker merge -----------------
	var layer2 = _new_layer()
	var centre_km: int = int(PropChunk.chunk_center_dir(spawn_key, DEPTH).dot(spawn_dir) * 1000.0)
	_check("E0 the spawn chunk sits at the front of the queue from its own centre",
		PropChunk.chunk_for_dir(PropChunk.chunk_center_dir(spawn_key, DEPTH), DEPTH) == spawn_key,
		"centre dot=%d/1000" % centre_km)
	layer2._derive_chunk(spawn_key)  # synchronous prime: the records are cached
	await physics_frame
	layer2.update(PropChunk.chunk_center_dir(spawn_key, DEPTH) * RADIUS)
	_check("E a cached chunk is built on the tick with no worker merge",
		layer2._built.has(spawn_key) and layer2._async_merged == 0,
		"built=%s merged=%d" % [str(layer2._built.has(spawn_key)), layer2._async_merged])
	layer2.shutdown()

	# -- F: shutdown reaps in-flight jobs; the layer re-opens lazily ---------
	var layer3 = _new_layer()
	layer3.update(pos)
	var w3 = layer3._worker
	_check("F1 a fresh layer has jobs in flight", w3 != null and w3.in_flight() > 0,
		"in_flight=%d" % [w3.in_flight() if w3 != null else -1])
	layer3.shutdown()
	_check("F2 shutdown() drains the book (in-flight 0, worker released)",
		layer3._worker == null and w3.in_flight() == 0,
		"worker=%s in_flight=%d" % [str(layer3._worker == null), w3.in_flight()])
	await physics_frame
	layer3.update(pos)
	_check("F3 the layer opens a fresh book when updated again after shutdown",
		layer3._worker != null and layer3._worker != w3 and layer3._worker.in_flight() > 0)
	layer3.shutdown()

	# -- G: a real-frame prefetch tick warms the predicted cell via a worker --
	var layer4 = _new_layer()
	layer4.enable_prefetch("async_prefetch")
	layer4._in_frame_tick = true
	var base: Vector3 = Vector3(0.3, 0.4, 0.5).normalized()
	for i in range(12):
		layer4._prefetch_step((base + Vector3(0.01 * i, 0.0, 0.0)).normalized(), 1000.0)
	var pf_submitted: int = layer4._worker.submitted_total() if layer4._worker != null else 0
	var pf_sync_cache: int = layer4._cache.size()
	for i in range(900):
		if layer4._async_merged > 0:
			break
		await physics_frame
		layer4._advance_build(base * RADIUS)
	var all_cached: bool = not layer4._prefetched.is_empty()
	for pk in layer4._prefetched.keys():
		if not layer4._cache.has(pk):
			all_cached = false
	_check("G a real-frame prefetch tick submits the predicted cell to the worker book (no synchronous warm) and the merged cell is cached",
		pf_submitted > 0 and pf_sync_cache == 0 and all_cached,
		"submitted=%d sync_cache=%d warmed=%d" % [pf_submitted, pf_sync_cache, layer4._prefetched.size()])
	layer4.shutdown()
	layer.shutdown()
	_finish()


func _timed_update(layer, pos: Vector3) -> float:
	var t0: int = Time.get_ticks_usec()
	layer.update(pos)
	return float(Time.get_ticks_usec() - t0) / 1000.0


func _finish() -> void:
	for layer in _layers:
		if layer != null:
			layer.shutdown()
	for p in _parents:
		if p != null and is_instance_valid(p):
			p.free()
	_parents.clear()
	_layers.clear()
	print("\n[test_prop_async_derive] %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
