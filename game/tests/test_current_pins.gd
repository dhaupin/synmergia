## test_current_pins.gd - receipt: authored ocean currents reach a map.
##
## OceanVolume has carried current_direction + current_strength since S14
## (the haven shelf runs east at 0.4, the sundered sea at 0.5, the underglow
## lake at 0.35) and OceanService pushes swimmers with them, but a current is
## a property of a water VOLUME, so no map had anything to draw. The fix is
## an authored `map_anchor` per volume (local frame, the volume's own
## floor_center numbers) plus ONE projection: core/world/current_pins.gd.
##
##   C1. a placed volume pins at its map_anchor, kind current, its own name,
##       its direction normalized and its strength passed through
##   C2. refusals: null / no id / no anchor (Vector3.ZERO) / still water
##       (strength <= 0) / a push with no direction / no map_anchor field
##   C3. the direction is normalized from authored data, not re-authored
##   C4. the SHIPPED catalog through OceanService: the layer is not empty, no
##       pin sits at the origin, the planet-wide sea and the still cistern are
##       out, and the shelf pins at its own floor_center running east
##   C5. the underglow lake's lava current is a real one and carries its
##       underworld height (a surface layer can range-filter it)
##   C6. one projection: the module reads OceanService.all_volumes() and every
##       pin id rides CURRENT_ so a surface can sweep exactly its own set
##
## Run: godot --headless --path game --script res://tests/test_current_pins.gd
extends SceneTree


## A stand-in for one authored volume: only the fields the law reads.
func _volume(id: String, anchor: Vector3, direction: Vector3, strength: float,
		label: String = "") -> Dictionary:
	return {
		"id": id,
		"display_name": label,
		"map_anchor": anchor,
		"current_direction": direction,
		"current_strength": strength,
	}


var _fails: int = 0
var _checks: int = 0
var _pins: GDScript


func _initialize() -> void:
	# Autoload-lag law: services and the child _ready pass live AFTER
	# _initialize, so the body runs deferred.
	_run.call_deferred()


func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)


func _run() -> void:
	_pins = load("res://core/world/current_pins.gd")
	if _pins == null:
		push_error("FAIL: current_pins.gd did not load")
		quit(1)
		return

	# C1: one placed volume.
	var shelf := _volume("ocean_probe", Vector3(3000.0, 0.0, 0.0), Vector3(1.0, 0.0, 0.0), 0.4,
		"The Probe Shelf")
	var pin: Dictionary = _pins.pin_for(shelf)
	_check("a placed volume pins", not pin.is_empty())
	_check("the pin id carries the current prefix",
		str(pin.get("id", "")).begins_with(_pins.CURRENT_PREFIX))
	_check("the pin id is the prefix plus the volume id",
		str(pin.get("id", "")) == "CURRENT_ocean_probe")
	_check("the pin is a current", str(pin.get("kind", "")) == _pins.KIND_CURRENT)
	var got: Variant = pin.get("position")
	_check("the pin sits at the authored map_anchor",
		got is Vector3 and (got as Vector3).distance_to(Vector3(3000.0, 0.0, 0.0)) < 0.001)
	_check("the pin carries the authored name",
		str(pin.get("label", "")) == "The Probe Shelf")
	_check("the strength is passed through",
		absf(float(pin.get("strength", 0.0)) - 0.4) < 0.0001)
	var dir_v: Variant = pin.get("direction")
	_check("the direction is the authored one",
		dir_v is Vector3 and (dir_v as Vector3).distance_to(Vector3(1.0, 0.0, 0.0)) < 0.001)
	_check("the pin reports which volume it came from",
		str(pin.get("volume_id", "")) == "ocean_probe")

	# C2: refusals -- every one of these is a shipped case, not a hypothetical.
	_check("a null volume refuses", _pins.pin_for(null).is_empty())
	var no_id := shelf.duplicate()
	no_id["id"] = ""
	_check("an empty id refuses", _pins.pin_for(no_id).is_empty())
	var at_core := _volume("ocean_core", Vector3.ZERO, Vector3(1.0, 0.0, 0.0), 0.5)
	_check("a volume anchored at (0,0,0) is NO pin", _pins.pin_for(at_core).is_empty())
	var still := _volume("ocean_still", Vector3(12.0, 2002.4, 0.0), Vector3(0.0, 0.0, 0.0), 0.0)
	_check("still water is not a current", _pins.pin_for(still).is_empty())
	var no_push := _volume("ocean_nopush", Vector3(10.0, 0.0, 0.0), Vector3.ZERO, 0.4)
	_check("a strength with no direction refuses", _pins.pin_for(no_push).is_empty())
	var no_anchor := shelf.duplicate()
	no_anchor.erase("map_anchor")
	_check("a volume with no map_anchor field refuses", _pins.pin_for(no_anchor).is_empty())
	_check("the layer is a list of pins only",
		_pins.pins([shelf, at_core, still, no_push]).size() == 1)

	# C3: the authored vector is normalized here, once.
	var diagonal := _volume("ocean_diagonal", Vector3(-26.0, 1.0, 20.0), Vector3(3.0, 0.0, 4.0), 0.35)
	var dpin: Dictionary = _pins.pin_for(diagonal)
	var ddir_v: Variant = dpin.get("direction")
	var ddir: Vector3 = ddir_v if ddir_v is Vector3 else Vector3.ZERO
	_check("a diagonal direction is normalized to a unit vector",
		absf(ddir.length() - 1.0) < 0.001
		and absf(ddir.x - 0.6) < 0.001 and absf(ddir.z - 0.8) < 0.001)

	# C4: the shipped catalog, through the service's own book.
	var ocean_service: Node = root.get_node_or_null("OceanService")
	_check("OceanService is up for the probe", ocean_service != null)
	var book: Array = []
	if ocean_service != null:
		if ocean_service.has_method("ensure_loaded"):
			ocean_service.call("ensure_loaded")
		if ocean_service.has_method("all_volumes"):
			book = ocean_service.call("all_volumes")
	_check("the shipped book has volumes (%d)" % book.size(), book.size() >= 5)
	var shipped: Array = _pins.pins(book)
	_check("the shipped layer is NOT empty (%d pins)" % shipped.size(), shipped.size() >= 1)
	var origin_pin := false
	var empty_label := false
	var bad_prefix := false
	var ids: Array = []
	for p in shipped:
		var v: Variant = p.get("position")
		if v is Vector3 and (v as Vector3).length_squared() < 0.000001:
			origin_pin = true
		if str(p.get("label", "")) == "":
			empty_label = true
		if not str(p.get("id", "")).begins_with(_pins.CURRENT_PREFIX):
			bad_prefix = true
		ids.append(str(p.get("id", "")))
	_check("no shipped pin sits at the world origin", not origin_pin)
	_check("every shipped pin is named", not empty_label)
	_check("every shipped pin rides the current prefix", not bad_prefix)
	_check("the Haven Shelf is in the layer", ids.has("CURRENT_ocean_haven_shelf"))
	_check("the planet-wide Sundered Sea is out (its floor_center is the core)",
		not ids.has("CURRENT_ocean_sundered_sea"))
	_check("the still Glow Cistern is out (no current to draw)",
		not ids.has("CURRENT_ocean_deep_root_pool"))
	_check("the lunar crater is out (no anchor, no current)",
		not ids.has("CURRENT_ocean_lunar_crater"))
	var shelf_pin: Dictionary = {}
	for p in shipped:
		if str(p.get("id", "")) == "CURRENT_ocean_haven_shelf":
			shelf_pin = p
	var shelf_pos_v: Variant = shelf_pin.get("position")
	_check("the shelf pins at its own floor_center (%s)" % str(shelf_pos_v),
		shelf_pos_v is Vector3 and (shelf_pos_v as Vector3).distance_to(Vector3(3000.0, 0.0, 0.0)) < 0.001)
	var shelf_dir_v: Variant = shelf_pin.get("direction")
	_check("the shelf runs east at 0.4, as authored",
		shelf_dir_v is Vector3 and (shelf_dir_v as Vector3).distance_to(Vector3(1.0, 0.0, 0.0)) < 0.001
		and absf(float(shelf_pin.get("strength", 0.0)) - 0.4) < 0.0001)

	# C5: the lava lake's current is real, and it lives in the underworld's
	# frame -- a surface layer must range-filter it rather than relabel it.
	var lava_pin: Dictionary = {}
	for p in shipped:
		if str(p.get("id", "")) == "CURRENT_lava_underglow_lake":
			lava_pin = p
	_check("the underglow lake's lava current is in the book", not lava_pin.is_empty())
	var lava_pos_v: Variant = lava_pin.get("position")
	_check("the lava current carries its underworld height (%s)" % str(lava_pos_v),
		lava_pos_v is Vector3 and (lava_pos_v as Vector3).y > 1900.0)

	# C6: one projection, one prefix.
	var src := FileAccess.get_file_as_string("res://core/world/current_pins.gd")
	_check("the module reads the service's own book",
		src.contains("all_volumes"))
	_check("the module reaches the service through a node-path lookup, not a bare autoload",
		src.contains("_service(\"OceanService\")"))
	_check("the prefix is the one a surface sweeps", _pins.CURRENT_PREFIX == "CURRENT_")

	_finish()


func _finish() -> void:
	print("--- CURRENT PINS: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)
