## ModelStreamLaw -- the pure half of web model streaming (#336).
##
## The actor GLBs (~3.5 MB across players/enemies/npcs) are excluded from the
## web pack and fetched on demand from /game/models (functions/game/models.js
## -> R2 -> bundled dist/game/data/models). This class owns the two pieces a
## headless test can prove: the served URL and the GLB -> PackedScene decode.
## The fetch and cache live in ModelStreamService.
##
## Only the three ACTOR families stream. Gear (0.05 MB) and markers (0.93 MB)
## stay in the pack: gear mounts synchronously on every equip and markers are
## static world props, so neither pays for an async door.
extends RefCounted
class_name ModelStreamLaw

const MODEL_ROOT := "res://data/models/"
const STREAM_FAMILIES := ["players", "enemies", "npcs"]
const URL_BASE := "/game/models?s="

## res://data/models/<family>/<name>.glb -> [<origin>]/game/models?s=<family>/<name>
## The relative name is unencoded on purpose (the audio lane does the same):
## names are [a-z0-9_] + '/', safe in a query string, and the Function
## validates the shape so a dot or escape can never reach the R2 key.
## `origin` is window.location.origin (WebStreamUrl.page_origin): HTTPRequest
## refuses a bare path on web, so the fetch MUST pass it. A blank origin keeps
## the relative path for headless tests.
static func web_url_for(path: String, origin: String = "") -> String:
	return WebStreamUrl.absolute(URL_BASE + path.trim_prefix(MODEL_ROOT).trim_suffix(".glb"), origin)

## Is this asset one the web client streams (rather than packs)?
static func is_streamed(path: String) -> bool:
	if not path.begins_with(MODEL_ROOT) or not path.ends_with(".glb"):
		return false
	var rest := path.trim_prefix(MODEL_ROOT)
	return rest.get_slice("/", 0) in STREAM_FAMILIES

## Parse GLB bytes into a scene node, or null when the bytes are not a GLB.
## The shipped models embed their images (bufferView, no external URI), so an
## empty base path is enough; `base_path` is there for a future external asset.
static func decode_glb(bytes: PackedByteArray, base_path: String = "") -> Node:
	if bytes.is_empty():
		return null
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_buffer(bytes, base_path, st) != OK:
		return null
	return doc.generate_scene(st)

## Parse GLB bytes into a PackedScene an actor can instantiate per spawn.
## Skeleton3D, AnimationPlayer and the authored clips survive pack()/instantiate
## (pinned by test_model_stream on the real NPC bytes).
static func packed_from_glb(bytes: PackedByteArray, base_path: String = "") -> PackedScene:
	var node := decode_glb(bytes, base_path)
	if node == null:
		return null
	var packed := PackedScene.new()
	var err := packed.pack(node)
	node.free()
	if err != OK:
		return null
	return packed
