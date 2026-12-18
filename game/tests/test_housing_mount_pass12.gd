## test_housing_mount_pass12.gd - AAA UI pass 12: the Rooms board, the plot
## board and the stable.
##
## A 1280x720 layout probe of the three panes measured:
##   * RoomBoardUI's Join and Leave buttons drew 39 px tall on the stock theme
##     plate (under the 44 px finger floor), the live Join wore no theme
##     variation, a locked "Locked"/"You are here" button drew as bare text
##     with no plate, and the status line (where a Join or Leave answer lands)
##     was no live region;
##   * HousingUI's plot title was an unwrapped Label -- a long plot name widened
##     the row past the scroll's viewport, which has horizontal scrolling
##     disabled -- and its Buy floor / muted lines did not follow the shared
##     36 px canvas minimum / authored column width;
##   * MountUI's status line was no live region and its row buttons used the raw
##     tap floor instead of max(36, tap_floor).
##
## Run: godot --headless --path game --script res://tests/test_housing_mount_pass12.gd
## Exit 0 = every leg passed.
extends SceneTree

const DEPTHS: String = "zone_dungeon_forest_depths"
const VAULT: String = "zone_dungeon_sunken_vault"
const UIStyles := preload("res://ui/components/ui_styles.gd")
const UITheme := preload("res://core/ui/ui_theme.gd")

## A fake housing service: the panel reads only these five doors.
class FakeHousing:
	extends Node
	var plots: Dictionary = {}
	var world_plots: int = 0
	func catalog_problems() -> Array:
		return []
	func authored_plots() -> Dictionary:
		return plots
	func world_plot_count() -> int:
		return world_plots
	func owned_by(_player_id: String) -> Array:
		return []
	func refusal_words(_code: String) -> String:
		return "You cannot afford this deed."

class PurseBody:
	extends Node
	var entity_id: String = ""
	var display_name: String = "Probe"
	var level: int = 1
	var gold: int = 0

var _pass: int = 0
var _fail: int = 0
var _bodies: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_fail += 1
		printerr("FAIL  ", label, "" if detail == "" else " -- " + detail)


func _frames(n: int = 2) -> void:
	for i in range(n):
		await process_frame


func _floor() -> float:
	return maxf(36.0, UIStyles.tap_floor())


func _hero(pid: String, level: int) -> Node:
	var PlayerScript = load("res://entities/player/player_base.gd")
	var body = PlayerScript.new()
	body.display_name = pid
	body.entity_id = pid
	body.level = level
	root.add_child(body)
	await process_frame
	var es = root.get_node_or_null("EntityService")
	if es != null:
		es.register_entity(body, null, pid)
	_bodies.append(body)
	return body


func _row_button(panel, zone_id: String) -> Button:
	if panel == null:
		return null
	var box: Node = panel.get_node_or_null("Panel/Main/RoomScroll/RoomList/RoomRow_%s" % zone_id)
	if box == null:
		return null
	for child in box.get_children():
		if child is HBoxContainer:
			for sub in child.get_children():
				if sub is Button:
					return sub
	return null


func _run() -> void:
	await _frames(2)
	root.size = Vector2i(1280, 720)
	UITheme.apply_root(root)
	await _frames(2)
	var zm = root.get_node_or_null("ZoneManager")
	var svc = root.get_node_or_null("InstanceService")
	var pm = root.get_node_or_null("PlayerManager")
	var rides = root.get_node_or_null("RideService")
	_check(zm != null and svc != null and pm != null and rides != null,
		"the autoloads the three panes read are present")
	if zm == null or svc == null or pm == null or rides == null:
		_finish()
		return
	var layer := CanvasLayer.new()
	layer.name = "Pass12Layer"
	root.add_child(layer)

	await _leg_room_board(layer, zm, svc, pm)
	await _leg_housing(layer)
	await _leg_mount(layer, rides, pm)
	_finish()


func _leg_room_board(layer: CanvasLayer, zm: Node, svc: Node, pm: Node) -> void:
	zm.register_zone(load("res://data/zones/%s.tres" % DEPTHS))
	zm.register_zone(load("res://data/zones/%s.tres" % VAULT))
	zm.create_instance(DEPTHS)
	zm.create_instance(VAULT)
	var hero = await _hero("p12_rooms_hero", 60)
	var low = await _hero("p12_rooms_low", 1)
	pm.set_local_player(hero)
	var RM = load("res://ui/components/room_board_ui.gd")
	var panel = RM.new()
	panel.name = "P12Rooms"
	layer.add_child(panel)
	await _frames(2)
	panel.open_board("")
	await _frames(3)
	var floor_units: float = _floor()
	_check(floor_units >= 44.0 - 0.01, "the headless glass floor is 44 units", str(floor_units))

	# A permitted row: the live Join is a PrimaryButton at the finger floor.
	var join_btn: Button = _row_button(panel, DEPTHS)
	_check(join_btn != null and not join_btn.disabled,
		"a permitted room draws a live Join button")
	if join_btn != null:
		_check(join_btn.theme_type_variation == "PrimaryButton",
			"the live Join wears the theme's PrimaryButton plate", join_btn.theme_type_variation)
		_check(join_btn.get_global_rect().size.y >= floor_units - 0.01,
			"the live Join reaches the tap floor", "h=%.1f floor=%.1f" % [join_btn.get_global_rect().size.y, floor_units])
	var leave_btn: Button = panel.find_child("LeaveRoomButton", true, false) as Button
	_check(leave_btn != null and leave_btn.theme_type_variation == "DangerButton",
		"Leave room wears the DangerButton family")
	if leave_btn != null:
		_check(leave_btn.get_combined_minimum_size().y >= floor_units - 0.01,
			"Leave room reaches the tap floor", "h=%.1f floor=%.1f" % [leave_btn.get_combined_minimum_size().y, floor_units])

	# A refused row: disabled at the floor, dressed as a disabled control.
	pm.set_local_player(low)
	panel.open_board("")
	await _frames(3)
	var locked_btn: Button = _row_button(panel, DEPTHS)
	_check(locked_btn != null and locked_btn.disabled and locked_btn.text == "Locked",
		"a level-1 hero sees the Locked button")
	if locked_btn != null:
		_check(locked_btn.get_global_rect().size.y >= floor_units - 0.01,
			"the Locked button reaches the tap floor", "h=%.1f floor=%.1f" % [locked_btn.get_global_rect().size.y, floor_units])
		var plate = locked_btn.get_theme_stylebox("disabled")
		var plate_ok: bool = plate is StyleBoxFlat \
			and (plate as StyleBoxFlat).bg_color == UIStyles.COLORS.background_dark \
			and (plate as StyleBoxFlat).border_width_top >= 1
		_check(plate_ok, "the Locked button carries a palette disabled plate, not bare text")
		_check(locked_btn.get_theme_color("font_disabled_color") == UIStyles.COLORS.text_disabled,
			"and its label takes the disabled ink")
	var status_lbl: Label = panel.find_child("StatusRow", true, false) as Label
	_check(status_lbl != null and int(status_lbl.get("accessibility_live")) == UIStyles.LIVE_ASSERTIVE,
		"the board's status line is an assertive live region",
		"live=%s" % str(status_lbl.get("accessibility_live") if status_lbl != null else "n/a"))
	panel.queue_free()
	await _frames(1)


func _leg_housing(layer: CanvasLayer) -> void:
	var HS = load("res://ui/components/housing_ui.gd")
	var long_name := "The Very Long Hearthstone Meadow Estate Above the Old Mill Road"
	var fake := FakeHousing.new()
	fake.name = "P12FakeHousing"
	fake.plots = {
		"plot_p12_long": {
			"id": "plot_p12_long",
			"display_name": long_name,
			"zone_id": "zone_starter_plains",
			"price": 500,
			"upkeep_gold": 10,
			"owner_id": "",
		},
	}
	root.add_child(fake)
	var body := PurseBody.new()
	body.entity_id = "p12_housing_body"
	body.gold = 5000
	root.add_child(body)
	var panel = HS.new()
	panel.name = "P12Housing"
	layer.add_child(panel)
	await _frames(2)
	panel.set_housing_service(fake)
	panel.set_player_body(body)
	panel.open("p12_housing_body")
	await _frames(3)
	var floor_units: float = _floor()
	var buy: Button = panel.buy_button("plot_p12_long")
	_check(buy != null and not buy.disabled and buy.theme_type_variation == "PrimaryButton",
		"an affordable plot draws a live PrimaryButton Buy")
	if buy != null:
		_check(buy.get_global_rect().size.y >= floor_units - 0.01,
			"the plot board's Buy reaches the shared floor", "h=%.1f floor=%.1f" % [buy.get_global_rect().size.y, floor_units])
	var row: Control = panel._row_node("plot_p12_long")
	var title: Label = row.find_child("Name", true, false) as Label if row != null else null
	_check(title != null and title.clip_text \
		and title.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS \
		and title.tooltip_text == long_name,
		"a long plot title clips with an ellipsis and keeps its full name in the tooltip",
		"clip=%s overrun=%s" % [str(title.clip_text) if title != null else "n/a",
			str(title.text_overrun_behavior) if title != null else "n/a"])
	if title != null and panel._scroll != null:
		var scroll_rect: Rect2 = panel.scroll_rect().grow(1.0)
		_check(title.get_combined_minimum_size().x <= scroll_rect.size.x \
			and (row == null or scroll_rect.encloses(row.get_global_rect())),
			"the long title never widens the row past the scroll viewport",
			"title_min=%.1f view=%.1f row=%s" % [title.get_combined_minimum_size().x, scroll_rect.size.x,
				str(row.get_global_rect()) if row != null else "n/a"])

	# An empty catalog: the muted line carries an authored column width.
	fake.plots = {}
	panel.refresh()
	await _frames(2)
	var muted_label: Label = null
	for child in panel._rows.get_children():
		if child is Label and (child as Label).text == "No plot is for sale.":
			muted_label = child
	_check(muted_label != null and muted_label.custom_minimum_size.x > 0.0,
		"the empty-board line is given an authored column width",
		"min_x=%.1f" % (muted_label.custom_minimum_size.x if muted_label != null else -1.0))
	panel.queue_free()
	fake.queue_free()
	body.queue_free()
	await _frames(1)


func _leg_mount(layer: CanvasLayer, rides: Node, pm: Node) -> void:
	var pid := "p12_mount_rider"
	for mid in rides.owned_mount_ids(pid):
		rides.revoke_mount(pid, str(mid))
	rides.dismiss(pid)
	rides.grant_mount(pid, "mount_plains_runner")
	var body := PurseBody.new()
	body.entity_id = pid
	body.display_name = "Mounted Probe"
	body.gold = 0
	root.add_child(body)
	pm.set_local_player(body)
	var MU = load("res://ui/components/mount_ui.gd")
	var panel = MU.new()
	panel.name = "P12Mounts"
	layer.add_child(panel)
	await _frames(2)
	panel.open(pid)
	await _frames(4)
	var floor_units: float = _floor()
	var summon: Button = panel.get_panel().get_node_or_null(
		"Main/MountList/Row_mount_plains_runner/Summon_mount_plains_runner") as Button
	_check(summon != null, "the stable draws the granted mount's row")
	if summon != null:
		_check(summon.get_global_rect().size.y >= floor_units - 0.01 \
			and summon.custom_minimum_size.y >= floor_units - 0.01,
			"the stable's row button reaches the shared floor",
			"h=%.1f min=%.1f floor=%.1f" % [summon.get_global_rect().size.y, summon.custom_minimum_size.y, floor_units])
	var status_lbl: Label = panel.find_child("StableStatus", true, false) as Label
	_check(status_lbl != null and int(status_lbl.get("accessibility_live")) == UIStyles.LIVE_ASSERTIVE,
		"the stable's status line is an assertive live region",
		"live=%s" % str(status_lbl.get("accessibility_live") if status_lbl != null else "n/a"))
	panel.close()
	panel.queue_free()
	rides.dismiss(pid)
	rides.revoke_mount(pid, "mount_plains_runner")
	pm.set_local_player(null)
	body.queue_free()
	await _frames(1)


func _finish() -> void:
	# Free the probe bodies so no entity id survives into another leg.
	for b in _bodies:
		if is_instance_valid(b):
			b.queue_free()
	_bodies.clear()
	print("")
	if _pass + _fail < 15:
		print("=== HOUSING_MOUNT_PASS12: only %d legs ran ===" % (_pass + _fail))
		quit(2)
		return
	print("HOUSING_MOUNT_PASS12: %d passed, %d failed" % [_pass, _fail])
	quit(1 if _fail > 0 else 0)
