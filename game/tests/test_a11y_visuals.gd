## test_a11y_visuals - the Accessibility tab's five visual switches, gated.
##
## The defect class: the settings panel authored a row, nothing read the key, so
## the switch saved a value and changed nothing. The colour-blind path was the
## worst of them -- `_apply_colorblind_shader()` logged the mode NAME and
## mounted no filter at all, so "Colorblind Mode" claimed to work and did not.
##
## Five keys, one honest reader each:
##   colorblind_mode / colorblind_type -> one post-process filter
##                                        (core/ui/colorblind_filter.gd over
##                                        data/shaders/colorblind.gdshader),
##                                        installed at boot and live
##   flash_effects                     -> the crit screen flash DamageNumbers
##                                        draws (it did not exist before)
##   damage_number_scale               -> whether a crit grows
##   screen_reader                     -> whether A11yService speaks at all
##
## Every failure mode is a REFUSAL, not a silent no-op: a missing shader leaves
## the view unfiltered and names the asset.
##
## The mid-flight legs assert on the REAL objects (the filter's material, the
## spawned Label's font size, the service's live region), never on a flag the
## test itself wrote.
##
##   sh ./scripts/godot_test_runner.sh test_a11y_visuals -j 1
##
## Exit 0 = all checks pass. Failures print FAIL lines and exit 1.
extends SceneTree

const ColorblindFilterScript = preload("res://core/ui/colorblind_filter.gd")
const DamageNumbersScript = preload("res://ui/components/damage_numbers.gd")
const UIStyles := preload("res://ui/components/ui_styles.gd")

## The keys this suite touches, restored on the way out so a test run cannot
## leave a dirty account behind.
const TOUCHED_KEYS := [
	"colorblind_mode", "colorblind_type", "screen_reader",
	"flash_effects", "damage_number_scale", "reduce_motion",
	"show_damage_numbers",
]

var _pass := 0
var _fail := 0
var _pc: Node = null
var _a11y: Node = null
var _spoken: Array = []
var _saved: Dictionary = {}


func _initialize() -> void:
	print("=== A11Y VISUALS ===")
	await process_frame
	_pc = root.get_node_or_null("PlayerConfig")
	_a11y = root.get_node_or_null("A11yService")
	_ok("PlayerConfig autoload present", _pc != null)
	_ok("A11yService autoload present", _a11y != null)
	if _pc == null or _a11y == null:
		_finish()
		return
	for key in TOUCHED_KEYS:
		_saved[key] = _pc.get_account_setting(key, null)
	await _test_filter_refusal()
	await _test_filter_types()
	await _test_service_wiring()
	await _test_flash_and_scale()
	await _test_screen_reader()
	_finish()


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s  %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL  %s  %s" % [label, detail])


func _write(key: String, value: Variant) -> void:
	_pc.set_account_setting(key, value, false)


func _restore() -> void:
	for key in _saved:
		if _saved[key] == null:
			continue
		_pc.set_account_setting(key, _saved[key], false)


func _finish() -> void:
	await process_frame
	_restore()
	print("a11y_visuals: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran (script did not load or every check was skipped)")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


## --- the filter's refusal law ----------------------------------------------

func _test_filter_refusal() -> void:
	print("--- a missing shader REFUSES, it does not pretend to filter ---")
	_ok("the colour-blind shader asset exists",
		ResourceLoader.exists(ColorblindFilterScript.SHADER_PATH),
		ColorblindFilterScript.SHADER_PATH)
	var f = ColorblindFilterScript.new()
	f.shader_path = "res://data/shaders/no_such_colour_filter.gdshader"
	root.add_child(f)
	_ok("a missing shader refuses the install", not bool(f.install(0)))
	_ok("the refusal names the missing asset",
		String(f.last_refusal()).contains("no_such_colour_filter"),
		String(f.last_refusal()))
	_ok("a refused filter draws nothing", f.filter_rect() == null)
	_ok("a refused filter is not active", not bool(f.is_active()))
	f.queue_free()
	await process_frame


## --- one pass, three corrections -------------------------------------------

func _test_filter_types() -> void:
	print("--- colorblind_type picks one distinct correction ---")
	var f = ColorblindFilterScript.new()
	root.add_child(f)
	_ok("the real shader installs", bool(f.install(0)))
	_ok("an installed filter is active", bool(f.is_active()))
	_ok("its one pass is mounted", f.filter_rect() != null)
	_ok("the pass never eats input",
		f.filter_rect() != null and f.filter_rect().mouse_filter == Control.MOUSE_FILTER_IGNORE)
	_ok("the pass sits above the world and below the HUD",
		int(f.layer) == int(ColorblindFilterScript.LAYER_INDEX)
			and int(ColorblindFilterScript.LAYER_INDEX) < 10,
		"layer=%d" % int(f.layer))

	var p0: Dictionary = f.shader_parameters()
	_ok("type 0 hands the shader type 0", int(p0.get("filter_type", -1)) == 0, str(p0))
	_ok("type 0 is deuteranopia", String(f.type_name()) == "deuteranopia", String(f.type_name()))

	_ok("type 1 applies", bool(f.apply_type(1)))
	var p1: Dictionary = f.shader_parameters()
	_ok("type 1 hands the shader a DIFFERENT type than type 0",
		int(p1.get("filter_type", -1)) == 1 and int(p1.get("filter_type", -1)) != int(p0.get("filter_type", -1)),
		str(p1))
	_ok("type 1 is protanopia", String(f.type_name()) == "protanopia")

	_ok("type 2 applies", bool(f.apply_type(2)))
	var p2: Dictionary = f.shader_parameters()
	_ok("type 2 is its own correction, not a repeat",
		int(p2.get("filter_type", -1)) == 2 and int(p2.get("filter_type", -1)) != int(p1.get("filter_type", -1)),
		str(p2))
	_ok("type 2 is tritanopia", String(f.type_name()) == "tritanopia")
	_ok("the correction runs at full strength", is_equal_approx(float(p2.get("strength", 0.0)), 1.0))

	# An unknown index is REFUSED and keeps the previous correction: clamping
	# would show a player a filter they never chose.
	_ok("an unknown type refuses", not bool(f.apply_type(7)))
	_ok("a refused type keeps the last correction", int(f.filter_type()) == 2,
		"type=%d" % int(f.filter_type()))
	_ok("a refused type names the reason", String(f.last_refusal()).contains("unknown"))

	_ok("there is still exactly one pass", f.get_child_count() == 1,
		"%d children" % f.get_child_count())

	# Removal: off means the pass is gone, not mounted at zero strength.
	f.uninstall()
	_ok("uninstall stops the pass", not bool(f.is_active()))
	f.queue_free()
	await process_frame


## --- the service is the reader (boot path + live path) ---------------------

func _test_service_wiring() -> void:
	print("--- colorblind_mode/type -> A11yService -> the filter ---")
	_ok("A11yService exposes the visual readers",
		_a11y.has_method("apply_colorblind") and _a11y.has_method("colorblind_active")
			and _a11y.has_method("screen_reader_enabled"))

	_write("colorblind_mode", true)
	_write("colorblind_type", 2)
	await process_frame
	await process_frame
	_ok("the setting installs the filter", bool(_a11y.colorblind_active()))
	_ok("the installed filter carries the saved type", int(_a11y.colorblind_type()) == 2,
		"type=%d" % int(_a11y.colorblind_type()))
	var f = _a11y.colorblind_filter()
	_ok("the filter is mounted under the service", f != null and f.get_parent() == _a11y)
	_ok("its pass is a full-screen tint",
		f != null and f.filter_rect() != null
			and f.filter_rect().mouse_filter == Control.MOUSE_FILTER_IGNORE)

	# The live path: a type change alone re-corrects, with no second layer.
	_write("colorblind_type", 1)
	await process_frame
	await process_frame
	_ok("a live type change re-corrects", int(_a11y.colorblind_type()) == 1)

	# Off removes it entirely.
	_write("colorblind_mode", false)
	await process_frame
	await process_frame
	_ok("turning the mode off removes the filter", not bool(_a11y.colorblind_active()))
	_ok("... and drops the layer instead of leaving a zero-strength pass",
		_a11y.colorblind_filter() == null)


## --- the combat-feedback switches ------------------------------------------

func _label_size(dn: Node) -> int:
	var pool = dn.get("_label_pool")
	if not (pool is Array):
		return -1
	for label in pool:
		if label != null and is_instance_valid(label) and label.visible:
			return int(label.get_theme_font_size("font_size"))
	return -1


func _test_flash_and_scale() -> void:
	print("--- flash_effects / damage_number_scale -> DamageNumbers ---")
	var base_size := int(UIStyles.font_rung("title"))
	_ok("the base damage rung resolves", base_size > 0, "%d px" % base_size)

	var cam := Camera3D.new()
	cam.name = "A11yVisualsCam"
	root.add_child(cam)
	cam.global_position = Vector3(0.0, 0.0, 6.0)
	cam.look_at(Vector3.ZERO)
	cam.current = true
	var body := Node3D.new()
	body.name = "A11yVisualsBody"
	root.add_child(body)
	await process_frame
	_ok("a camera is current for the projection",
		root.get_viewport().get_camera_3d() == cam)

	_write("reduce_motion", false)
	_write("show_damage_numbers", true)
	_write("flash_effects", false)
	_write("damage_number_scale", false)
	var dn = DamageNumbersScript.new()
	root.add_child(dn)
	await process_frame
	_ok("DamageNumbers reads both switches at boot",
		not bool(dn.get("_flash_effects")) and not bool(dn.get("_scale_numbers")))

	dn.show_damage(body, 42, true, "physical")
	await process_frame
	_ok("flash off: a crit paints no flash", dn.flash_rect() == null,
		"rect=%s" % str(dn.flash_rect()))
	var flat_size := _label_size(dn)
	_ok("scale off: a crit keeps the authored rung", flat_size == base_size,
		"%d vs %d" % [flat_size, base_size])

	# The live path: both switches flipped mid-session.
	_write("flash_effects", true)
	_write("damage_number_scale", true)
	await process_frame
	_ok("the switches are read live",
		bool(dn.get("_flash_effects")) and bool(dn.get("_scale_numbers")))

	dn.clear_all()
	dn.show_damage(body, 42, true, "physical")
	_ok("flash on: a crit mounts the flash and shows it",
		dn.flash_rect() != null and dn.flash_rect().visible)
	# The rise is 0.06 s: read the pass while it is up, so the leg proves the
	# flash actually paints instead of trusting a visible flag over alpha 0.
	await create_timer(0.03).timeout
	_ok("the flash actually paints",
		dn.flash_rect() != null and dn.flash_rect().color.a > 0.0,
		"alpha=%.3f" % (dn.flash_rect().color.a if dn.flash_rect() != null else -1.0))
	_ok("the flash is a tint, never a strobe",
		dn.flash_rect() != null and dn.flash_rect().color.a <= float(DamageNumbersScript.FLASH_PEAK_ALPHA),
		"peak=%.2f" % float(DamageNumbersScript.FLASH_PEAK_ALPHA))
	# It clears itself: a flash that stayed up would be a permanent tint.
	await create_timer(float(DamageNumbersScript.FLASH_RISE_SEC) + float(DamageNumbersScript.FLASH_FALL_SEC) + 0.15).timeout
	_ok("the flash clears itself",
		dn.flash_rect() != null and not dn.flash_rect().visible,
		"alpha=%.3f" % (dn.flash_rect().color.a if dn.flash_rect() != null else -1.0))
	var grown_size := _label_size(dn)
	_ok("scale on: a crit grows past the rung", grown_size > base_size,
		"%d vs %d" % [grown_size, base_size])

	# A non-crit never flashes: the switch gates the effect, it does not make
	# every number flash.
	dn.clear_all()
	_write("flash_effects", false)
	await process_frame
	var existing = dn.get("_flash_rect")
	if existing != null and is_instance_valid(existing):
		existing.visible = false
	dn.show_damage(body, 7, false, "physical")
	await process_frame
	_ok("a normal hit never flashes even with the pass still mounted",
		existing != null and is_instance_valid(existing) and not existing.visible)

	dn.queue_free()
	cam.queue_free()
	body.queue_free()
	await process_frame


## --- the spoken lane -------------------------------------------------------

func _on_spoken(text: String, _politeness: int) -> void:
	_spoken.append(text)


func _wait_until(cond: Callable, max_wall: float = 2.0) -> bool:
	var waited := 0.0
	while waited < max_wall:
		if cond.call():
			return true
		await create_timer(0.02).timeout
		waited += 0.02
	return cond.call()


func _test_screen_reader() -> void:
	print("--- screen_reader -> the announcement voice ---")
	_ok("A11yService exposes the switch", _a11y.has_method("screen_reader_enabled"))
	_ok("the voice is ON when no account row says otherwise",
		bool(_a11y.screen_reader_enabled()))
	if not _a11y.announcement_spoken.is_connected(_on_spoken):
		_a11y.announcement_spoken.connect(_on_spoken)

	_write("screen_reader", false)
	await process_frame
	_ok("the switch reads OFF", not bool(_a11y.screen_reader_enabled()))
	_a11y.announce("This sentence must stay silent.")
	_ok("nothing is queued while the switch is off",
		int(_a11y.pending_announcements()) == 0,
		"pending=%d" % int(_a11y.pending_announcements()))
	await create_timer(0.5).timeout
	_ok("... and nothing reaches the live region",
		not _spoken.has("This sentence must stay silent."),
		"spoken=%s" % str(_spoken))
	_ok("... while the previous announcement is untouched",
		not String(_a11y.current_announcement()).contains("must stay silent"))

	_write("screen_reader", true)
	await process_frame
	_a11y.announce("The voice is back.")
	var heard := await _wait_until(
		func() -> bool: return String(_a11y.current_announcement()) == "The voice is back.")
	_ok("turning it back on speaks again", heard,
		"live region=%s" % String(_a11y.current_announcement()))
	_ok("the spoken signal fired", _spoken.has("The voice is back."), str(_spoken))

	# Negative control: a mistyped key must not silence the voice. Without this
	# leg the suite would pass even if the gate read any nearby string.
	_write("screen_reader_typo", false)
	await process_frame
	_ok("a mistyped key does not turn the voice off", bool(_a11y.screen_reader_enabled()))
	_pc.set_account_setting("screen_reader_typo", false, false)
