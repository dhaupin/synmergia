## ModelStreamService -- web model streaming (#336).
##
## On native, packed_for() is the old synchronous load(), so nothing changes.
## On web, the actor GLBs are excluded from the pack; packed_for() answers from
## a cache and request() fetches /game/models into it, emitting model_ready so
## a body that mounted before its bytes arrived can retry. A failed fetch is a
## silent miss (the body keeps its placeholder), never a crash.
extends Node
class_name ModelStreamDispatcher

signal model_ready(path: String)

const FETCH_TIMEOUT_S := 30.0

var _cache: Dictionary = {}      # path -> PackedScene
var _inflight: Dictionary = {}   # path -> true


## The record's asset as an instantiable scene, or null while it streams.
func packed_for(path: String) -> PackedScene:
	if path.is_empty():
		return null
	if not OS.has_feature("web"):
		if _cache.has(path):
			return _cache[path]
		var packed := load(path) as PackedScene
		if packed != null:
			_cache[path] = packed
		return packed
	return _cache.get(path)


## Ask for a streamed asset. No-op on native, when already cached/in flight, or
## for a family that stays packed.
func request(path: String) -> void:
	if not OS.has_feature("web") or path.is_empty():
		return
	if _cache.has(path) or _inflight.has(path):
		return
	if not ModelStreamLaw.is_streamed(path):
		return
	_inflight[path] = true
	_fetch(path)


func _fetch(path: String) -> void:
	var http := HTTPRequest.new()
	http.timeout = FETCH_TIMEOUT_S
	add_child(http)
	if http.request(ModelStreamLaw.web_url_for(path)) != OK:
		http.queue_free()
		_inflight.erase(path)
		return
	var resp: Array = await http.request_completed
	http.queue_free()
	_inflight.erase(path)
	if int(resp[0]) != HTTPRequest.RESULT_SUCCESS or int(resp[1]) != 200:
		return
	var bytes = resp[3]
	if not (bytes is PackedByteArray):
		return
	var packed := ModelStreamLaw.packed_from_glb(bytes)
	if packed == null:
		return
	_cache[path] = packed
	model_ready.emit(path)


## Test seam: install a scene as if a fetch had landed.
func install_for_test(path: String, packed: PackedScene) -> void:
	_cache[path] = packed
	model_ready.emit(path)


func forget(path: String) -> void:
	_cache.erase(path)
