## GenWorker -- a bounded WorkerThreadPool job book for pure chunk derives (R5).
##
## PropLayer's chunk derive is a pure function of (world_seed, chunk key, ground
## provider): this helper moves that math onto WorkerThreadPool workers while
## the main thread only polls finished results, merges them into its own cache
## and inserts scene nodes. It owns the task lifecycle and nothing else:
##
##   * submit(key, work) -- add ONE WorkerThreadPool task, at most
##     `max_inflight` at a time, never two live tasks for the same key.
##     `work` is a Callable invoked on the worker thread with ONE extra
##     argument, PREPENDED before any args `work` already bound (Godot's
##     Callable.bind() stacks later binds in front): a result slot Dictionary
##     the job fills (`slot["result"] = ...`). The callable's return value is
##     NOT read: in Godot 4 `WorkerThreadPool.wait_for_task_completion()`
##     answers an Error code, not the callable's result, so the slot is the
##     hand-off.
##   * poll() -- NON-BLOCKING, main thread only: collects every completed task
##     into [{"key": key, "result": slot result}] in submission order and frees
##     its book entry. Never waits on an unfinished task.
##   * shutdown() -- blocks until every in-flight task has finished (call from
##     the owner's teardown so no task outlives the layer it reads).
##
## Thread law: the worker callable must not touch the scene tree, the layer's
## dictionaries, or any Dictionary the main thread writes. The result slot is
## written by the worker and read by the main thread ONLY after poll() saw the
## task's completion flag (the pool's own synchronisation is the hand-off).
##
## No autoload, no class_name: consumers preload the const (like prop_layer).
extends RefCounted

const DEFAULT_MAX_INFLIGHT: int = 4

var _max_inflight: int = DEFAULT_MAX_INFLIGHT
var _slots: Dictionary = {}        # key -> {"id": int, "slot": Dictionary}
var _order: Array = []             # keys in submission order
var _submitted: int = 0
var _collected: int = 0
var _closed: bool = false
var _next_tag: int = 1


func configure(max_inflight: int = DEFAULT_MAX_INFLIGHT) -> void:
	_max_inflight = maxi(1, max_inflight)


func max_inflight() -> int:
	return _max_inflight


func in_flight() -> int:
	return _slots.size()


func full() -> bool:
	return _slots.size() >= _max_inflight


func has_key(key: int) -> bool:
	return _slots.has(key)


func submitted_total() -> int:
	return _submitted


func collected_total() -> int:
	return _collected


func is_closed() -> bool:
	return _closed


## Submit one pure job for `key`. `work` is called on a worker thread with ONE
## extra argument PREPENDED to its bound args: the result slot Dictionary (the
## job stores its answer in slot["result"]). Returns false when closed, full,
## or `key` already has a live task.
func submit(key: int, work: Callable) -> bool:
	if _closed or _slots.has(key) or full():
		return false
	if not work.is_valid():
		return false
	var slot: Dictionary = {"result": null}
	var tag: String = "prop_derive_%d" % _next_tag
	_next_tag += 1
	var id: int = WorkerThreadPool.add_task(work.bind(slot), false, tag)
	_slots[key] = {"id": id, "slot": slot}
	_order.append(key)
	_submitted += 1
	return true


## Non-blocking poll: collect every completed task, in submission order.
## Each entry is {"key": key, "result": Variant}; `result` is the slot's
## "result" (null when the job failed to fill it).
func poll() -> Array:
	var out: Array = []
	if _slots.is_empty():
		return out
	var finished: Array = []
	for k in _order:
		if not _slots.has(k):
			continue
		var entry: Dictionary = _slots[k]
		var id: int = int(entry["id"])
		if WorkerThreadPool.is_task_completed(id):
			WorkerThreadPool.wait_for_task_completion(id)
			_slots.erase(k)
			finished.append(k)
			_collected += 1
			out.append({"key": int(k), "result": (entry["slot"] as Dictionary).get("result", null)})
	for k in finished:
		_order.erase(k)
	return out


## Block until every in-flight task has finished and clear the book. Safe to
## call more than once. Pending results are discarded; the owner must call it
## (or drop every reference to this book) before discarding data the tasks read.
func shutdown() -> void:
	_closed = true
	for k in _order:
		if _slots.has(k):
			var id: int = int((_slots[k] as Dictionary)["id"])
			WorkerThreadPool.wait_for_task_completion(id)
	_slots.clear()
	_order.clear()
