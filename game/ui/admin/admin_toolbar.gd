## AdminToolbar - Quick access admin toolbar for HUD.
## Migrated onto UIWidget base class. F12 toggles the dashboard.
extends UIWidget
class_name AdminToolbar

## Runtime autoload lookup (script-mode-safe; the bare identifier
## fails compile when autoloads are absent -- script mode has no autoloads).
func _pm() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("PlayerManager")) if tree and tree.root else null

const UIStyles = preload("res://ui/components/ui_styles.gd")

# Typed loosely because AdminDashboard itself has a pre-existing parse
# error (deferred to a dedicated session). All access is duck-typed.
var _dashboard_instance: Control
var _toggle_btn: Button

## The tap floor of the live glass: the chip takes it, never a 40 px strip.
func _floor() -> float:
	return maxf(36.0, UIStyles.tap_floor())

func _setup_widget() -> void:
	# Default hidden until F12 toggles it. UIWidget defaults to
	# always_visible=true; flip it for this widget.
	set_always_visible(false)
	# Add a hotkey for F12.
	set_hotkey(KEY_F12)
	# Top-right strip, one tap floor tall: the chip inside is the same height,
	# so it never draws outside the strip the scene seats. Anchors and offsets
	# are written out: `set_anchors_preset` alone keeps the old rect (which on
	# a fresh Control is a zero-width box at the left edge).
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 0.0
	anchor_bottom = 0.0
	offset_left = -float(UIStyles.space("xl") * 5)
	offset_right = 0.0
	offset_top = float(UIStyles.space("md"))
	offset_bottom = offset_top + _floor()
	_build_toolbar()

func _build_toolbar() -> void:
	var hbox := HBoxContainer.new()
	hbox.name = "Layout"
	hbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(hbox)

	_toggle_btn = Button.new()
	_toggle_btn.name = "AdminToggle"
	_toggle_btn.text = "Admin"
	_toggle_btn.toggle_mode = true
	_toggle_btn.focus_mode = Control.FOCUS_ALL
	_toggle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_toggle_btn.custom_minimum_size = Vector2(float(UIStyles.space("xl") * 4 + UIStyles.space("sm")), _floor())
	_toggle_btn.tooltip_text = "Open or close the admin dashboard (F12)"
	UIStyles.apply_accessibility(_toggle_btn, "Admin dashboard",
		"Open or close the admin dashboard. F12 does the same.", Control.FOCUS_ALL)
	_toggle_btn.pressed.connect(_toggle_dashboard)
	hbox.add_child(_toggle_btn)

	UIStyles.apply_overlay_button(_toggle_btn, UIStyles.COLORS.border_highlight, 1, "sm", "sm")

func _toggle_dashboard() -> void:
	if _dashboard_instance and is_instance_valid(_dashboard_instance):
		_close_dashboard()
	else:
		_open_dashboard()

## The door the keyring names (`gate_warden_keys.opens` lists "admin_shell"):
## a body that does not hold every key never builds the panel. The gate is the
## authority here -- this door does not re-resolve roles or mounts.
func _ward_gate() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("WardGateService")) if tree and tree.root else null


func _admin_door_open() -> bool:
	var admin_id := _get_admin_id()
	if admin_id == "":
		return false
	var gate := _ward_gate()
	if gate == null or not gate.has_method("can_enter"):
		return false
	return bool(gate.can_enter(admin_id, "admin_shell"))


func _refuse_dashboard() -> void:
	if _toggle_btn != null and is_instance_valid(_toggle_btn):
		_toggle_btn.set_pressed_no_signal(false)
	GameLog.warn("AdminToolbar: admin_shell refused for %s (the keyring is closed)" % _get_admin_id())
	var notif := _notification_service()
	if notif != null and notif.has_method("notify"):
		notif.notify(0, "The admin shell is sealed: a Warden's body and the keyring open it.",
			"AdminToolbar", "admin_shell_refused", {})


func _notification_service() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath("NotificationService")) if tree and tree.root else null


func _open_dashboard() -> void:
	if not _admin_door_open():
		_refuse_dashboard()
		return
	if _toggle_btn != null and is_instance_valid(_toggle_btn):
		_toggle_btn.set_pressed_no_signal(true)
	# Build the same script-built UIPanel the MenuManager and the gates use.
	# The old .tscn root was a full-rect PanelContainer, so the dashboard drew
	# under the HUD and ignored the base panel seat. Mount it on the HUD layer
	# beside its toolbar so it paints above the HUD, then open it through the
	# panel's own lifecycle (UIPanel boots hidden).
	var dash_script := load("res://ui/admin/admin_dashboard.gd") as Script
	if dash_script != null:
		_dashboard_instance = dash_script.new()
		_dashboard_instance.name = "AdminDashboard"
		_dashboard_instance.z_index = 600
		_dashboard_instance.closed.connect(_on_dashboard_closed)
		_dashboard_instance.set_admin_id(_get_admin_id())
		var host: Node = get_parent()
		if host == null:
			host = get_tree().root
		host.add_child(_dashboard_instance)
		if _dashboard_instance.has_method("open"):
			_dashboard_instance.open(_get_admin_id())

func _close_dashboard() -> void:
	if _dashboard_instance and is_instance_valid(_dashboard_instance):
		_dashboard_instance.queue_free()
		_dashboard_instance = null
	if _toggle_btn != null and is_instance_valid(_toggle_btn):
		_toggle_btn.set_pressed_no_signal(false)

func _on_dashboard_closed() -> void:
	_close_dashboard()

func _get_admin_id() -> String:
	# Get current admin ID from game state.
	# This should be connected to your actual player session.
	if _pm() and _pm().local_player:
		var player: Node = _pm().local_player
		# Duck-typed: Player entities expose either `.id` (var) or
		# `get_id()` (method) depending on the entity class.
		if "id" in player and player.id is String and player.id != "":
			return player.id
		if player.has_method("get_id"):
			var id_val: Variant = player.call("get_id")
			if id_val is String and id_val != "":
				return id_val
	# Fail closed: an invented id ("admin_test") is a client claim, and the
	# keyring would then be asked about a body that does not exist.
	return ""
