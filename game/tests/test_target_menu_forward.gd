## test_target_menu_forward - the HUD TargetFrame's right-click ActionMenu
## hands its pick back to the local body.
##
## The live defect: target_frame._open_target_menu built an ActionMenu and never
## connected `action_selected`. Every row (Talk, Quests, Trade, Sigil Vault,
## Blacksmith...) closed the box and ran nothing, so the Sigil Vault (premium
## panel) could not be reached from a targeted NPC at all. The pick now goes to
## the local body's `handle_context_action`, which owns the whole vocabulary.
##
## Run headless (the runner takes the name without `.gd`):
##
##   sh ./scripts/godot_test_runner.sh test_target_menu_forward
##
## Exit 0 = every leg holds.
extends SceneTree

const FRAME_PATH := "res://ui/components/target_frame.gd"

var _pass := 0
var _fail := 0


class FakePlayer extends Node:
	var entity_id: String = "tgt_menu_player"
	var calls: Array = []

	func handle_context_action(action_id: String, target_id: String) -> void:
		calls.append([action_id, target_id])


func _initialize() -> void:
	await process_frame
	await _run()
	print("")
	print("TargetMenuForward: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label)


func _run() -> void:
	var pm = root.get_node_or_null("PlayerManager")
	_assert(pm != null, "PlayerManager autoload is present")
	var player := FakePlayer.new()
	root.add_child(player)
	if pm != null and pm.has_method("set_local_player"):
		pm.set_local_player(player)
	elif pm != null:
		pm.set("local_player", player)

	var script = load(FRAME_PATH)
	_assert(script != null, "target_frame.gd loads")
	if script == null:
		return
	var frame: Node = script.new()
	root.add_child(frame)
	await process_frame
	frame.set("_target_id", "entity_36")
	frame.set("_target_effects", {"target_data": {"entity_type": 4}})
	frame.call("_open_target_menu", Vector2(120, 160))

	var menu: Node = null
	for c in frame.get_children():
		if c.has_signal("action_selected") and c.has_method("show_menu"):
			menu = c
			break
	_assert(menu != null, "the right-click door builds an ActionMenu")
	if menu == null:
		return
	_assert(menu.action_selected.is_connected(frame._on_context_action_selected),
		"the menu's action_selected is wired to the frame's forwarder")

	menu.action_selected.emit("premium", "entity_36")
	menu.action_selected.emit("talk", "entity_36")
	await process_frame
	_assert(player.calls.size() == 2, "both picks reached the local body (%d)" % player.calls.size())
	_assert(player.calls.size() > 0 and player.calls[0] == ["premium", "entity_36"],
		"Sigil Vault pick arrives as (premium, target id)")
	_assert(player.calls.size() > 1 and player.calls[1] == ["talk", "entity_36"],
		"Talk pick arrives as (talk, target id)")

	# A second open must not stack a duplicate connection on the new menu, and
	# the old menus are closed by ActionMenu._close_other_menus.
	frame.call("_open_target_menu", Vector2(140, 180))
	await process_frame
	var menus: Array = []
	for c in frame.get_children():
		if c.has_signal("action_selected"):
			menus.append(c)
	_assert(menus.size() >= 1, "re-opening builds a menu again")
	var newest: Node = menus[menus.size() - 1] if menus.size() > 0 else null
	if newest != null:
		var conns: Array = newest.action_selected.get_connections()
		_assert(conns.size() == 1, "one listener on the new menu's signal (%d)" % conns.size())
		newest.action_selected.emit("blacksmith", "entity_36")
		await process_frame
		_assert(player.calls.size() == 3 and player.calls[2] == ["blacksmith", "entity_36"],
			"Blacksmith pick arrives as (blacksmith, target id)")

	frame.queue_free()
	await process_frame
	if pm != null and pm.has_method("clear_local_player"):
		pm.call("clear_local_player")
	player.queue_free()
	await process_frame
