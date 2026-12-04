## test_display_setting_readers - three account settings that used to be dead
## writes now have a reader, and the reader is proved on the REAL object.
##
## The defect class: the settings panel authored the row, nothing read the
## key, so the switch saved a value and changed nothing. Each leg here flips
## the setting and asserts the consumer moved:
##   show_damage_numbers -> DamageNumbers' family flags (and its live path)
##   player_nameplates   -> FloatingName.ensure (built, hidden, restamped)
##   show_minimap        -> HudLayer's Minimap visibility (and its live path)
## Every write uses save=false so a test run cannot leave a dirty account.
##
##   sh ./scripts/godot_test_runner.sh test_display_setting_readers -j 1
##
## Exit 0 = all checks pass. Failures print FAIL lines and exit 1.
extends SceneTree

const DamageNumbersScript = preload("res://ui/components/damage_numbers.gd")
const FloatingName = preload("res://entities/floating_name.gd")

var _pass := 0
var _fail := 0
var _pc: Node = null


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
	await _test_minimap()
	_finish()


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


## HudLayer owns the disk's visibility: the switch hid nothing before.
func _test_minimap() -> void:
	print("--- show_minimap -> HudLayer ---")
	_write_setting("show_minimap", false)
	var packed: PackedScene = load("res://ui/hud/hud_layer.tscn")
	_ok("hud_layer.tscn loads", packed != null)
	if packed == null:
		return
	var hud: Node = packed.instantiate()
	root.add_child(hud)
	await process_frame
	var minimap: Node = hud.find_child("Minimap", true, false)
	_ok("the HUD carries a Minimap", minimap != null)
	if minimap == null:
		hud.queue_free()
		return
	_ok("a disabled minimap is hidden", not bool(minimap.get("visible")))

	_write_setting("show_minimap", true)
	await process_frame
	_ok("turning it back on shows the disk", bool(minimap.get("visible")),
		"live via setting_changed")
	_write_setting("show_minimap", true)
	hud.queue_free()
	await process_frame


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
	print("=== DISPLAY SETTING READERS SUMMARY: %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
