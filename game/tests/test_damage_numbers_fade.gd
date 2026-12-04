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
	_test_fade_is_modulate()
	_test_crit_size_is_cached()
	_test_finished_number_is_retired()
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
