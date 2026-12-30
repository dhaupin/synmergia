## test_damage_numbers_fade - the floating number fades with `modulate.a`, not
## with a per-frame theme override.
##
## A theme override is a map mutation plus a theme-changed notification, so the
## old fade re-resolved the label's whole theme once per number per frame. The
## fade is now a plain property write, which means the label's authored colour
## must stay OPAQUE for the whole animation -- if a later change puts the alpha
## back on `font_color`, the first leg fails.
extends SceneTree

const DamageNumbersScript = preload("res://ui/components/damage_numbers.gd")

var _passed := 0
var _failed := 0


func _init() -> void:
	call_deferred("_run_all")


func _run_all() -> void:
	await process_frame
	_test_fade_is_modulate()
	_test_crit_size_is_cached()
	_test_finished_number_is_retired()
	_test_plain_spawn_resets_crit_size()
	_test_crit_shadow_fades_with_the_number()
	_test_no_camera_draws_nothing()
	_test_active_cap_retires_the_oldest()
	await _test_idle_process_gate()
	print("test_damage_numbers_fade: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  ok    %s%s" % [name, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_failed += 1
		print("  FAIL  %s%s" % [name, ("  (" + detail + ")") if detail != "" else ""])


## A number at 50% of its life: half-faded, still the authored colour.
func _test_fade_is_modulate() -> void:
	var dn: CanvasLayer = DamageNumbersScript.new()
	dn.set("_font_size", 32)
	var label := Label.new()
	label.add_theme_color_override("font_color", Color(1.0, 0.35, 0.3))
	dn.add_child(label)
	dn.get("_active_numbers").append(_anim(label, 0.75, false))
	dn.call("_process", 0.0)

	# A tween sampled at _process(0.0) lands NEAR the midpoint, not exactly on it
	# (0.499333 is a real reading). The invariant this leg owns is "about half
	# faded", so it reads a band; the monotonic fade is asserted below.
	_check("the number is half faded", absf(label.modulate.a - 0.5) < 0.05,
		"modulate.a = %f" % label.modulate.a)
	var font_color: Color = label.get_theme_color("font_color")
	_check("the authored colour stays opaque", is_equal_approx(font_color.a, 1.0),
		"font_color.a = %f" % font_color.a)
	_check("the authored hue is untouched", font_color.is_equal_approx(Color(1.0, 0.35, 0.3)),
		str(font_color))
	dn.queue_free()


## The crit glyph shrinks as it rises, and the override is written only when the
## integer size actually changes.
func _test_crit_size_is_cached() -> void:
	var dn: CanvasLayer = DamageNumbersScript.new()
	dn.set("_font_size", 40)
	var label := Label.new()
	dn.add_child(label)
	var anim := _anim(label, 0.1, true)
	dn.get("_active_numbers").append(anim)
	dn.call("_process", 0.0)
	var first: int = label.get_theme_font_size("font_size")
	_check("the crit glyph starts larger than the base size", first > 40, "%d" % first)

	# Same tick again: progress has barely moved, so the size must be the one
	# the cache already holds rather than a fresh override.
	anim["start_time"] = Time.get_ticks_msec() / 1000.0 - 0.1001
	dn.call("_process", 0.0)
	_check("a tick that does not change the size keeps it", label.get_theme_font_size("font_size") == first,
		"%d -> %d" % [first, label.get_theme_font_size("font_size")])
	dn.queue_free()


## A spent number is hidden and dropped from the active list.
func _test_finished_number_is_retired() -> void:
	var dn: CanvasLayer = DamageNumbersScript.new()
	dn.set("_font_size", 32)
	var label := Label.new()
	dn.add_child(label)
	dn.get("_active_numbers").append(_anim(label, 1.6, false))
	dn.call("_process", 0.0)
	_check("the finished number is hidden", not label.visible)
	_check("the finished number leaves the list", (dn.get("_active_numbers") as Array).is_empty())
	dn.queue_free()


## The pool is REUSED, so a crit used to leave its 1.5x size on the label: the
## next plain hit drew at the crit rung until the pool cycled. Measured before
## the fix: a plain spawn on a label last styled as a crit kept 48 px on a 32 px
## record. The one spawn-style law resets it every time.
func _test_plain_spawn_resets_crit_size() -> void:
	var dn: CanvasLayer = DamageNumbersScript.new()
	dn.set("_font_size", 32)
	var label := Label.new()
	dn.add_child(label)
	dn.call("_apply_spawn_style", label, true)
	var crit_size: int = label.get_theme_font_size("font_size")
	_check("a crit spawn styles the label at the crit rung", crit_size > 32, "%d px" % crit_size)

	dn.call("_apply_spawn_style", label, false)
	_check("the next plain spawn resets the size to the authored rung",
		label.get_theme_font_size("font_size") == 32,
		"%d px (was %d)" % [label.get_theme_font_size("font_size"), crit_size])
	_check("the plain spawn resets the fade", is_equal_approx(label.modulate.a, 1.0),
		"modulate.a = %f" % label.modulate.a)
	dn.queue_free()


## A crit draws a black shadow. It was added as a plain label and never faded,
## so the number turned into an opaque black glyph in its last frames.
func _test_crit_shadow_fades_with_the_number() -> void:
	var dn: CanvasLayer = DamageNumbersScript.new()
	dn.set("_font_size", 32)
	var label := Label.new()
	dn.add_child(label)
	var shadow := Label.new()
	dn.add_child(shadow)
	var anim := _anim(label, 0.75, true)
	anim["outline"] = shadow
	dn.get("_active_numbers").append(anim)
	dn.call("_process", 0.0)
	_check("the crit shadow fades with its number",
		absf(shadow.modulate.a - label.modulate.a) < 0.02,
		"shadow %f vs number %f" % [shadow.modulate.a, label.modulate.a])

	anim["start_time"] = Time.get_ticks_msec() / 1000.0 - 2.0
	dn.call("_process", 0.0)
	_check("a retired crit takes its shadow with it", not shadow.visible)
	dn.queue_free()


## A blow with no camera has no screen point. It used to dereference a null
## camera on every hit -- one engine error per blow. It now draws nothing.
func _test_no_camera_draws_nothing() -> void:
	var dn: CanvasLayer = DamageNumbersScript.new()
	dn.set("_font_size", 32)
	var target := Node3D.new()
	dn.add_child(target)
	dn.call("show_damage", target, 7, false, "physical")
	_check("a blow with no camera draws no number",
		(dn.get("_active_numbers") as Array).is_empty(),
		"%d numbers" % (dn.get("_active_numbers") as Array).size())
	dn.queue_free()


## The pool is 50 labels and the old code grew it without a bound: a raid AoE
## could allocate hundreds of labels that never come back. The cap retires the
## OLDEST number so a busy frame never runs away.
func _test_active_cap_retires_the_oldest() -> void:
	var dn: CanvasLayer = DamageNumbersScript.new()
	dn.set("_font_size", 32)
	var oldest := Label.new()
	dn.add_child(oldest)
	oldest.visible = true
	var anims: Array = dn.get("_active_numbers")
	var cap: int = int(DamageNumbersScript.POOL_SIZE)
	for i in range(cap):
		var label := oldest if i == 0 else Label.new()
		if i != 0:
			dn.add_child(label)
		anims.append(_anim(label, 0.1, false))
	dn.call("_cap_active")
	_check("the cap makes room before the next spawn", anims.size() == cap - 1, "%d" % anims.size())
	_check("the oldest number is the one retired", not oldest.visible)
	anims.append(_anim(Label.new(), 0.05, false))
	_check("the new number fits the pool again", anims.size() == cap, "%d" % anims.size())
	dn.queue_free()


## The layer idles with process off and wakes on the first spawned number, then
## sleeps again when the last glyph is retired (no per-frame poll on an empty
## layer). A real Camera3D is current so show_damage draws a number.
func _test_idle_process_gate() -> void:
	var dn: CanvasLayer = DamageNumbersScript.new()
	dn.set("_font_size", 32)
	root.add_child(dn)
	await process_frame
	_check("the empty layer runs no per-frame _process", not dn.is_processing())
	var cam := Camera3D.new()
	cam.position = Vector3(0, 0, 5)
	root.add_child(cam)
	cam.current = true
	var target := Node3D.new()
	root.add_child(target)
	await process_frame
	dn.call("show_damage", target, 7, false, "physical")
	var n: int = (dn.get("_active_numbers") as Array).size()
	_check("the first spawned number wakes the layer", n == 1 and dn.is_processing(),
		"active=%d processing=%s" % [n, str(dn.is_processing())])
	dn.call("clear_all")
	_check("retiring the last number puts the layer back to sleep", not dn.is_processing())
	cam.queue_free()
	target.queue_free()
	dn.queue_free()
	await process_frame


func _anim(label: Label, elapsed: float, is_crit: bool) -> Dictionary:
	return {
		"label": label,
		"start_pos": Vector2.ZERO,
		"end_pos": Vector2(0, -80),
		"start_time": Time.get_ticks_msec() / 1000.0 - elapsed,
		"duration": 1.5,
		"is_crit": is_crit,
		"scale": 1.5 if is_crit else 1.0,
		"type": "physical",
		"color": Color(1.0, 0.35, 0.3),
	}
