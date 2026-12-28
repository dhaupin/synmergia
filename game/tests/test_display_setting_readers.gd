## test_display_setting_readers - five account settings that used to be dead
## writes now have a reader, and the reader is proved on the REAL object.
##
## The defect class: the settings panel authored the row, nothing read the
## key, so the switch saved a value and changed nothing. Each leg here flips
## the setting and asserts the consumer moved:
##   show_damage_numbers -> DamageNumbers' family flags (and its live path)
##   player_nameplates   -> FloatingName.ensure (built, hidden, restamped)
##   show_minimap        -> HudLayer's Minimap visibility (and its live path)
##   show_fps_counter    -> HudLayer's FpsCounter readout (hidden, shown,
##                          and actually rendering a frame rate)
##   show_health_bars    -> HudLayer's HPBar nodes: TargetFrame's bar AND its
##                          numeric readout, BossHealthBar's bar, every party
##                          member's bar -- while the widgets themselves stay
##                          up (the gate reaches the BAR, not the widget).
## Every write uses save=false so a test run cannot leave a dirty account.
##
##   sh ./scripts/godot_test_runner.sh test_display_setting_readers -j 1
##
## Exit 0 = all checks pass. Failures print FAIL lines and exit 1.
extends SceneTree

const DamageNumbersScript = preload("res://ui/components/damage_numbers.gd")
const FloatingName = preload("res://entities/floating_name.gd")
const UIPanelScript = preload("res://ui/components/ui_panel.gd")

var _pass := 0
var _fail := 0
var _pc: Node = null
## ONE HudLayer for every HUD leg. HudLayer keeps a static `instance`, so a
## second instantiated HUD queues itself free; reinstantiating per leg would
## quietly test a node that had already deleted itself.
var _hud: Node = null


func _initialize() -> void:
	print("=== DISPLAY SETTING READERS ===")
	await process_frame
	_pc = root.get_node_or_null("PlayerConfig")
	_ok("PlayerConfig autoload present", _pc != null)
	if _pc == null:
		_finish()
		return
	await _test_damage_numbers()
	await _test_nameplates()
	await _test_panel_text_scale()
	await _test_hud_display()
	await _finish()


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s  %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL  %s  %s" % [label, detail])


func _write_setting(key: String, value: Variant) -> void:
	_pc.set_account_setting(key, value, false)


## The flags behind show_damage/show_heal/show_miss follow the setting at boot
## and live, because a player toggles it mid-session.
func _test_damage_numbers() -> void:
	print("--- show_damage_numbers -> DamageNumbers ---")
	_write_setting("show_damage_numbers", false)
	var dn: CanvasLayer = DamageNumbersScript.new()
	root.add_child(dn)
	await process_frame
	_ok("boots with the numbers off", not bool(dn.get("_show_damage")),
		"_show_damage=%s" % str(dn.get("_show_damage")))
	_ok("healing floats follow the same switch", not bool(dn.get("_show_healing")))
	_ok("miss floats follow the same switch", not bool(dn.get("_show_miss")))

	# The negative control: no setting_changed path would leave this false.
	_write_setting("show_damage_numbers", true)
	await process_frame
	_ok("turning it back on restores the numbers", bool(dn.get("_show_damage")),
		"live via setting_changed")
	dn.queue_free()
	await process_frame


## A disabled plate is never built; an existing one is hidden; re-enabling
## restamps the same node (no second label).
func _test_nameplates() -> void:
	print("--- player_nameplates -> FloatingName ---")
	var host := Node3D.new()
	host.name = "PlateHost"
	root.add_child(host)

	_write_setting("player_nameplates", false)
	var off: Label3D = FloatingName.ensure(host, "Wrathful Wolf [3]", "enemy")
	_ok("a disabled plate is not built", off == null)
	_ok("no NameLabel child is created", host.get_node_or_null("NameLabel") == null)

	_write_setting("player_nameplates", true)
	var on: Label3D = FloatingName.ensure(host, "Wrathful Wolf [3]", "enemy")
	_ok("an enabled plate is built", on != null and on.name == "NameLabel")
	_ok("the plate carries the composed text", on != null and on.text == "Wrathful Wolf [3]",
		"text=%s" % (on.text if on != null else "<none>"))

	_write_setting("player_nameplates", false)
	FloatingName.ensure(host, "Wrathful Wolf [3]", "enemy")
	var hidden: Label3D = host.get_node_or_null("NameLabel") as Label3D
	_ok("disabling hides the standing plate", hidden != null and not hidden.visible)

	_write_setting("player_nameplates", true)
	FloatingName.ensure(host, "Wrathful Wolf [3]", "enemy")
	_ok("re-enabling shows it again", hidden != null and hidden.visible)
	_ok("re-enabling does not stack a second plate", _count_plates(host) == 1,
		"%d plate(s)" % _count_plates(host))
	host.queue_free()
	await process_frame


## ONE KEY FOR TEXT SIZE: UIPanel fed `UIStyles.apply_text_scaling` from the
## account setting `ui_scale` (the whole-canvas scale) while every broadcast
## and UIStyles.get_text_scale() read `ui_text_scale`. A panel therefore booted
## at one size and was re-stamped at another as soon as any broadcast fired --
## two sliders, two keys, one concept. The panel must boot at the TEXT key and
## ignore the canvas key.
func _test_panel_text_scale() -> void:
	print("--- ui_text_scale -> UIPanel ---")
	_write_setting("ui_text_scale", 1.2)
	_write_setting("ui_scale", 0.9)
	var panel: Control = UIPanelScript.new()
	root.add_child(panel)
	await process_frame
	var seen: float = float(panel.get("_text_scale"))
	_ok("a panel boots at the TEXT key", absf(seen - 1.2) < 0.001, "_text_scale=%s" % str(seen))
	_ok("the canvas key does not move it", absf(seen - 0.9) > 0.001)
	_write_setting("ui_text_scale", 1.0)
	_write_setting("ui_scale", 1.0)
	panel.queue_free()
	await process_frame


## Build the one HUD the display legs share, once.
func _ensure_hud() -> Node:
	if _hud != null and is_instance_valid(_hud):
		return _hud
	var packed: PackedScene = load("res://ui/hud/hud_layer.tscn")
	_ok("hud_layer.tscn loads", packed != null)
	if packed == null:
		return null
	_hud = packed.instantiate()
	root.add_child(_hud)
	await process_frame
	return _hud


## The three HUD-side display rows, on one HUD.
func _test_hud_display() -> void:
	var hud: Node = await _ensure_hud()
	_ok("the HUD builds", hud != null)
	if hud == null:
		return
	await _test_minimap(hud)
	await _test_fps_counter(hud)
	await _test_health_bars(hud)


## HudLayer owns the disk's visibility: the switch hid nothing before.
func _test_minimap(hud: Node) -> void:
	print("--- show_minimap -> HudLayer ---")
	_write_setting("show_minimap", false)
	await process_frame
	var minimap: Node = hud.find_child("Minimap", true, false)
	_ok("the HUD carries a Minimap", minimap != null)
	if minimap == null:
		return
	_ok("a disabled minimap is hidden", not bool(minimap.get("visible")))
	_ok("a disabled minimap stops its per-frame tick", not bool(minimap.is_processing()))

	_write_setting("show_minimap", true)
	await process_frame
	_ok("turning it back on shows the disk", bool(minimap.get("visible")),
		"live via setting_changed")
	_ok("turning it back on restarts the tick", bool(minimap.is_processing()))
	_write_setting("show_minimap", true)


## The Graphics tab's "Show FPS Counter" promised a readout and produced
## nothing. Off = hidden and the refresh timer stopped; on = visible AND the
## label actually renders a frame rate (a label that shows nothing would pass
## a visibility-only leg for the wrong reason).
func _test_fps_counter(hud: Node) -> void:
	print("--- show_fps_counter -> HudLayer ---")
	var label: Label = hud.find_child("FpsCounter", true, false) as Label
	_ok("the HUD carries an FPS readout", label != null)
	if label == null:
		return

	_write_setting("show_fps_counter", false)
	await process_frame
	_ok("a disabled readout is hidden", not label.visible)

	_write_setting("show_fps_counter", true)
	await process_frame
	_ok("turning it on shows the readout", label.visible, "live via setting_changed")
	# One refresh tick (0.25 s) plus slack: the text is written by the timer,
	# not by the setter, so this is the leg that proves the readout renders.
	await create_timer(0.40).timeout
	_ok("the readout renders a frame rate", label.text.ends_with(" FPS") and label.text.length() > 4,
		"text=%s" % label.text)
	_write_setting("show_fps_counter", false)


## "Show Health Bars" gates the BAR each widget presents. TargetFrame and
## BossHealthBar also carry a name/level/phase and a party member keeps its
## name and distance, so hiding the whole widget would be the wrong reach --
## cost the player the target's name to hide its HP. There are no floating
## enemy health bars in this build (the HUD's three widgets are the setting's
## full reach).
func _test_health_bars(hud: Node) -> void:
	print("--- show_health_bars -> HudLayer ---")
	var target: Node = hud.get_node_or_null("TargetFrame")
	var boss: Node = hud.get_node_or_null("BossHealthBar")
	var party: Node = hud.get_node_or_null("PartyFrames")
	_ok("the HUD carries the three bar widgets", target != null and boss != null and party != null)
	if target == null or boss == null or party == null:
		return

	var t_bar: Control = target.find_child("HPBar", true, false) as Control
	var t_label: Control = target.find_child("HPLabel", true, false) as Control
	var b_bar: Control = boss.find_child("HPBar", true, false) as Control
	var p_bars: Array = party.find_children("HPBar", "", true, false)
	_ok("TargetFrame builds its bar and readout", t_bar != null and t_label != null)
	_ok("BossHealthBar builds its bar", b_bar != null)
	_ok("PartyFrames builds a bar per member slot", p_bars.size() > 0,
		"%d bar(s)" % p_bars.size())

	# The target frame's own visibility is not ours to move: capture it so the
	# leg fails if the gate hides the widget instead of the bar.
	var frame_visible_before: bool = bool(target.get("visible"))
	_write_setting("show_health_bars", false)
	await process_frame
	_ok("a disabled target bar is hidden", t_bar != null and not t_bar.visible)
	_ok("its numeric readout follows the bar", t_label != null and not t_label.visible)
	_ok("the target frame's own visibility is untouched",
		bool(target.get("visible")) == frame_visible_before)
	_ok("a disabled boss bar is hidden", b_bar != null and not b_bar.visible)
	_ok("every party member's bar is hidden", _all_hidden(p_bars), "%d bar(s)" % p_bars.size())

	_write_setting("show_health_bars", true)
	await process_frame
	_ok("turning it back on shows the target bar", t_bar != null and t_bar.visible,
		"live via setting_changed")
	_ok("and the target readout", t_label != null and t_label.visible)
	_ok("and the boss bar", b_bar != null and b_bar.visible)
	_ok("and the party bars", not _all_hidden(p_bars))


func _all_hidden(controls: Array) -> bool:
	for c in controls:
		if c is CanvasItem and c.visible:
			return false
	return true


func _count_plates(host: Node3D) -> int:
	var n := 0
	for child in host.get_children():
		if child is Label3D and child.name.begins_with("NameLabel"):
			n += 1
	return n


func _finish() -> void:
	# Leave the account store clean for whatever runs next.
	if _pc != null:
		_write_setting("show_damage_numbers", true)
		_write_setting("player_nameplates", true)
		_write_setting("show_minimap", true)
		_write_setting("show_fps_counter", false)
		_write_setting("show_health_bars", true)
		_write_setting("ui_text_scale", 1.0)
		_write_setting("ui_scale", 1.0)
	if _hud != null and is_instance_valid(_hud):
		_hud.queue_free()
		_hud = null
		# A quit in the same frame as queue_free leaves the whole HUD subtree
		# alive at exit (the ObjectDB leak warning). One frame lets it go.
		await process_frame
	print("=== DISPLAY SETTING READERS SUMMARY: %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
