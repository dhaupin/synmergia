## GraphicsPresetsData - the authored graphics ladders (data/balance).
##
## The Graphics tab authored twelve settings nothing read. Four of them
## (`resolution`, `window_mode`, `bloom_effects`, `antialiasing`) were not even
## in `AccountSettingsData.KEYS`, so the panel wrote keys the shape gate would
## refuse. The rest were dead writes: a control whose value reached no engine
## property.
##
## The fix splits the same way every settings record in this repo does:
##
##   * The KEYS and the applying BEHAVIOUR live in core -- `GraphicsService`
##     reads an account setting and hands the resolved value to the engine.
##   * The LADDERS are DATA. "Ultra" is a row: a render scale, a mesh LOD
##     threshold, a shadow atlas size. A designer retunes a tier without
##     editing a service, and the panel's dropdown labels come from the SAME
##     rows, so an index in a saved account setting can never point at a label
##     the service does not agree with.
##
## NO FALLBACK LADDER IN CODE. A missing or malformed record means `current()`
## is null, every `labels()` / `row()` answers empty, and `GraphicsService`
## logs a named refusal and leaves the engine at its boot state. A half-read
## ladder (three tiers from data, one from a hardcoded default) would be a
## second catalog -- exactly what this record replaced.
extends Resource
class_name GraphicsPresetsData

const DATA_ID: String = "graphics_presets"
const RECORD_PATH: String = "res://data/balance/graphics_presets.tres"

## The five ladders, in authoring order. A list name that is not here is
## unknown: `labels()` and `row()` answer empty rather than guessing.
const LISTS: Array[String] = [
	"resolutions", "window_modes", "quality_tiers", "aa_modes", "shadow_tiers",
]

## The engine enums a row may name. Kept here so the validator can REFUSE a
## row that points at a mode the Viewport / light does not have.
const MSAA_RUNGS: Array[int] = [
	Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_8X,
]
const WINDOW_MODES: Array[int] = [
	DisplayServer.WINDOW_MODE_WINDOWED,
	DisplayServer.WINDOW_MODE_MINIMIZED,
	DisplayServer.WINDOW_MODE_MAXIMIZED,
	DisplayServer.WINDOW_MODE_FULLSCREEN,
	DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN,
]
const SHADOW_MODES: Array[int] = [
	DirectionalLight3D.SHADOW_ORTHOGONAL,
	DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
	DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS,
]

@export var id: String = DATA_ID

## rows {id, label, size: Vector2i}
@export var resolutions: Array[Dictionary] = []
## rows {id, label, mode: int, borderless: bool}
@export var window_modes: Array[Dictionary] = []
## rows {id, label, render_scale: float, mesh_lod_threshold: float}
@export var quality_tiers: Array[Dictionary] = []
## rows {id, label, msaa: int}
@export var aa_modes: Array[Dictionary] = []
## rows {id, label, atlas_size: int, shadow_mode: int, blur: float}
@export var shadow_tiers: Array[Dictionary] = []

static var _current: GraphicsPresetsData = null
## One resolution attempt, ever. This is NOT a fallback ladder: the only thing
## it can resolve is the authored .tres, so a reader with no DataService (a
## script-mode probe, a tool) sees the same rows a booted game does.
static var _resolved: bool = false


## Install a validated record. A malformed record is refused and the previous
## record is kept -- a half-loaded ladder is worse than an old one.
static func install(record: GraphicsPresetsData) -> bool:
	if record == null or not record.is_valid():
		return false
	_current = record
	_resolved = true
	return true


static func _resolve() -> GraphicsPresetsData:
	if _current != null or _resolved:
		return _current
	_resolved = true
	if ResourceLoader.exists(RECORD_PATH):
		var record = ResourceLoader.load(RECORD_PATH)
		if record != null and record.has_method("is_valid") and record.is_valid():
			_current = record
	return _current


static func current() -> GraphicsPresetsData:
	return _resolve()


## The ladder NAMED by `list_name`, or [] when the record (or the name) is
## missing. Rows are the authored dictionaries -- callers read `label`,
## `size`, `mode`, ...
static func rows_of(list_name: String) -> Array:
	var record := _resolve()
	if record == null:
		return []
	return record.list_rows(list_name)


## A dropdown's labels, in authored order. Empty without a record, so a panel
## that builds from this cannot invent an option the service cannot apply.
static func labels(list_name: String) -> PackedStringArray:
	var out := PackedStringArray()
	for row in rows_of(list_name):
		if row is Dictionary:
			out.append(str(row.get("label", "")))
	return out


## The row at `index`, or {} when the record is missing or the index is out of
## range. A named refusal is the caller's job: this returns nothing at all.
static func row(list_name: String, index: int) -> Dictionary:
	var rows := rows_of(list_name)
	if index < 0 or index >= rows.size():
		return {}
	var picked = rows[index]
	return picked if picked is Dictionary else {}


## Resolve one of the five lists by name; unknown names answer [].
func list_rows(list_name: String) -> Array:
	match list_name:
		"resolutions":
			return resolutions
		"window_modes":
			return window_modes
		"quality_tiers":
			return quality_tiers
		"aa_modes":
			return aa_modes
		"shadow_tiers":
			return shadow_tiers
	return []


## Every problem with this record as ONE named reason; "" means usable. The
## first problem wins, because a caller reading a log line needs the row, not
## a wall of them.
func validation_error() -> String:
	if id != DATA_ID:
		return "id is '%s', expected '%s'" % [id, DATA_ID]
	for list_name in LISTS:
		var rows := list_rows(list_name)
		if rows.is_empty():
			return "%s authors no rows (an empty ladder is not a record)" % list_name
		var seen_ids: Array = []
		var seen_labels: Array = []
		for index in rows.size():
			var problem := _row_problem(list_name, index, rows[index], seen_ids, seen_labels)
			if not problem.is_empty():
				return problem
	return ""


func _row_problem(list_name: String, index: int, row, seen_ids: Array, seen_labels: Array) -> String:
	var where := "%s[%d]" % [list_name, index]
	if not (row is Dictionary):
		return "%s is not a row" % where
	var data: Dictionary = row
	var row_id = data.get("id", null)
	if not (row_id is String) or String(row_id).strip_edges().is_empty():
		return "%s.id is empty (a row without an id cannot be saved)" % where
	if seen_ids.has(row_id):
		return "%s.id repeats '%s'" % [where, row_id]
	seen_ids.append(row_id)
	var label = data.get("label", null)
	if not (label is String) or String(label).strip_edges().is_empty():
		return "%s.label is empty (a dropdown cannot show it)" % where
	if seen_labels.has(label):
		return "%s.label repeats '%s'" % [where, label]
	seen_labels.append(label)
	match list_name:
		"resolutions":
			var size = data.get("size", null)
			if not (size is Vector2i):
				return "%s.size is %s, expected a Vector2i" % [where, type_string(typeof(size))]
			if int(size.x) <= 0 or int(size.y) <= 0:
				return "%s.size is %s, both components must be > 0" % [where, str(size)]
		"window_modes":
			var mode = data.get("mode", null)
			if not (mode is int) or not WINDOW_MODES.has(int(mode)):
				return "%s.mode is %s, expected a DisplayServer.WINDOW_MODE_* value" % [where, mode]
			if not (data.get("borderless", null) is bool):
				return "%s.borderless is not a bool" % where
		"quality_tiers":
			var render_scale = data.get("render_scale", null)
			if not (render_scale is float or render_scale is int):
				return "%s.render_scale is not a number" % where
			if float(render_scale) <= 0.0 or float(render_scale) > 1.0:
				return "%s.render_scale is %s, expected (0, 1]" % [where, render_scale]
			var lod = data.get("mesh_lod_threshold", null)
			if not (lod is float or lod is int):
				return "%s.mesh_lod_threshold is not a number" % where
			if float(lod) < 0.0:
				return "%s.mesh_lod_threshold is %s, expected >= 0" % [where, lod]
		"aa_modes":
			var msaa = data.get("msaa", null)
			if not (msaa is int) or not MSAA_RUNGS.has(int(msaa)):
				return "%s.msaa is %s, expected a Viewport.MSAA_* value" % [where, msaa]
		"shadow_tiers":
			var atlas = data.get("atlas_size", null)
			if not (atlas is int) or int(atlas) <= 0:
				return "%s.atlas_size is %s, expected an int > 0" % [where, atlas]
			var shadow_mode = data.get("shadow_mode", null)
			if not (shadow_mode is int) or not SHADOW_MODES.has(int(shadow_mode)):
				return "%s.shadow_mode is %s, expected a DirectionalLight3D.SHADOW_* value" % [where, shadow_mode]
			var blur = data.get("blur", null)
			if not (blur is float or blur is int):
				return "%s.blur is not a number" % where
			if float(blur) < 0.0:
				return "%s.blur is %s, expected >= 0" % [where, blur]
	return ""


func is_valid() -> bool:
	return validation_error().is_empty()
