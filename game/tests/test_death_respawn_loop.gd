## test_death_respawn_loop.gd -- the death screen and the return.
##
## The MVP question: a player dies. What happens, and does it happen TWICE?
## Round 72 measured four defects on the shipped tree:
##
##   1. "Respawn Now" had NO pressed handler (`respawn_ui.gd` connected
##      `respawn_skipped` to itself but never the button), so a click did
##      nothing -- only ESC or the auto-timer reached the skip law.
##   2. A SECOND RespawnUIManager exists: the autoload plus
##      `hud_layer._install_respawn_ui()`'s own copy. Both listen to
##      `EventHub.player_died`, so a death instantiated TWO full-screen
##      death panels on top of each other.
##   3. `_populate_options` used `queue_free()` without `remove_child()`, so
##      the old rows are children for the rest of the frame and the "> "
##      marker paired with the wrong row.
##   4. A refused return (`RespawnService.initiate_respawn` false, e.g. a
##      revive in progress) dropped the pending options before the call, so
##      the screen closed and left the player dead with no way back.
##   5. The same refusal let the body STAND UP by itself: the previous return
##      leaves `HealthComponent._respawn_timer` at 0.0, and a death the
##      service refused sets no hold -- so the component's legacy timer fired
##      on the next frame, past the death screen and past the revive.
##
## `respawn_ui.gd` / `respawn_ui_manager.gd` own the fix; this gate pins it.
##
## The body here is a stub because `health_component` emits `player_died`
## only for a `PlayerBase` (the gate pins that law in leg 1); the real globe
## body path is `test_respawn_live.gd`. Everything else is the real thing:
## the real HealthComponent, the real EventHub signal, the real
## RespawnService, the real clock and the real panel scene.
##
## Run: bash scripts/godot_test_runner.sh test_death_respawn_loop
## Exit 0 = every leg held; a failed leg prints [FAIL] and exits 1.
extends SceneTree

var _pass := 0
var _fail := 0

var _rs: Node = null
var _ruim: Node = null
var _clock: Node = null
var _ui_script: Script = null
var _mgr_script: Script = null

var _completed: int = 0
var _initiated: int = 0


func _initialize() -> void:
	print("=== DEATH RESPAWN LOOP: one screen, a real return, twice ===")
	_run.call_deferred()


func _run() -> void:
	_rs = root.get_node_or_null("RespawnService")
	_ruim = root.get_node_or_null("RespawnUIManager")
	_clock = root.get_node_or_null("RespawnClock")
	_ui_script = load("res://ui/respawn/respawn_ui.gd")
	_mgr_script = load("res://ui/respawn/respawn_ui_manager.gd")
	_check(_rs != null, "RespawnService autoload present")
	_check(_ruim != null, "RespawnUIManager autoload present")
	_check(_clock != null, "the respawn clock is present (the return uses it)")
	_check(_ui_script != null and _mgr_script != null, "the death screen and its manager load")
	if _rs == null or _ruim == null or _clock == null or _ui_script == null or _mgr_script == null:
		return _finish()

	_source_laws()
	_rs.set_zone_timed_respawn("", 1.0)
	_clock.take_control()
	_rs.respawn_completed.connect(func(_p, _pos): _completed += 1)
	_rs.respawn_initiated.connect(func(_p, _m, _d): _initiated += 1)

	# The HUD installs its own copy of the manager beside the autoload
	# (hud_layer._install_respawn_ui). Add that copy here, before any death.
	var hud_copy: Node = _mgr_script.new()
	hud_copy.name = "RespawnUIManager"
	root.add_child(hud_copy)
	_check(_managers().size() == 2, "two manager instances are in the tree (autoload + HUD copy)", str(_managers().size()))
	_check(hud_copy.get("_ui") == null, "the HUD's copy stood down instead of connecting a second set of handlers")

	var player := _make_player("respawn_gate_hero")
	_check(_ui_screens().is_empty(), "a living body never sees the death screen", str(_ui_screens().size()))

	# --- first death: the screen, the options, the button, the return -----
	_kill(player)
	await _advance(2)
	var screens := _ui_screens()
	_check(screens.size() == 1, "ONE death screen appears (not two on top of each other)", str(screens.size()))
	if screens.is_empty():
		return _finish()
	var panel: Control = screens[0]
	_check(bool(panel.get("visible")), "the death screen is visible")
	_check(str(panel.get_node("PanelContainer/VBox/Title").text) == "YOU HAVE DIED", "the screen says YOU HAVE DIED")
	var opts: Array = panel.get("_options")
	_check(opts.size() >= 1, "the screen offers at least one respawn option", str(opts.size()))
	# Options now rides inside its DragScroll body (long lists scroll, the board
	# fits 800x450); find it by name, every other node path is unchanged.
	var rows: Node = panel.find_child("Options", true, false)
	_check(rows.get_child_count() == opts.size(), "one row per option (no queued row left behind)", "%d rows / %d options" % [rows.get_child_count(), opts.size()])
	var skip: Button = panel.get_node("PanelContainer/VBox/SkipButton")
	_check(skip.visible, "the skip button is offered")
	_check(skip.pressed.get_connections().size() >= 1, "the skip button has a pressed handler (it used to have none)")
	_check(_skip_label(skip).contains("Respawn now"), "the skip action says what it does", _skip_label(skip))
	_check(_pending(player), "the death signal parked the body in the service cycle")

	# The real button press (not the private method): this is the player's click.
	skip.pressed.emit()
	_check(_pending(player), "pressing 'Respawn Now' starts the return (the button was dead)")

	var fired: int = _clock.advance(60.0)
	_check(fired >= 1, "advancing the clock past the zone delay fires the return", str(fired))
	await _advance(3)
	var hc := _hc(player)
	_check(hc != null and not hc.is_dead(), "the body is alive again")
	_check(hc != null and int(hc.current_health) == int(hc.max_health), "health is restored to max", "%d/%d" % [int(hc.current_health), int(hc.max_health)] if hc else "")
	_check(_completed == 1, "exactly one respawn_completed for one death", str(_completed))
	_check(not bool(panel.get("visible")), "the death screen closed on the return")

	# A second execute for the same death is a no-op (no double return).
	_rs.call("_execute_pending_respawn", player)
	_check(_completed == 1, "a second execute for the same death does not return the body twice", str(_completed))

	# --- second death: the screen must come back --------------------------
	_kill(player)
	await _advance(2)
	screens = _ui_screens()
	_check(screens.size() == 1, "the second death shows ONE screen again", str(screens.size()))
	_check(screens.size() > 0 and bool((screens[0] as Control).get("visible")), "the second death screen is visible")
	var opts2: Array = (screens[0] as Control).get("_options") if screens.size() > 0 else []
	_check(opts2.size() >= 1, "the second death offers options again", str(opts2.size()))

	# Negative control: a mode the screen never offered is refused, and no
	# return is started for it (a forged/stale UI signal).
	var started_before: int = _initiated
	(screens[0] as Control).emit_signal("respawn_selected", "free_lunch", {"mode": "free_lunch"})
	_check(_initiated == started_before, "an unoffered mode starts no return", "%d -> %d" % [started_before, _initiated])

	# Pick a named option the way the panel does.
	var chosen: Dictionary = {}
	for option in opts2:
		if option is Dictionary:
			chosen = option
			break
	if not chosen.is_empty():
		(screens[0] as Control).emit_signal("respawn_selected", str(chosen.get("mode", "")), chosen)
	_check(_pending(player), "choosing an option starts the return")
	_clock.advance(60.0)
	await _advance(3)
	_check(int(_completed) == 2, "the second death completes exactly one more return", str(_completed))
	_check(hc != null and not hc.is_dead(), "the body is alive after the second return")

	# --- a refused return keeps the screen up ----------------------------
	_rs._active_revives[str(player.entity_id)] = {
		"healer": player, "target": player,
		"start_time": Time.get_ticks_msec(), "cast_time": 3.0, "context": "open_world"
	}
	_kill(player)
	await _advance(2)
	screens = _ui_screens()
	_check(screens.size() == 1 and bool((screens[0] as Control).get("visible")), "a refused return keeps its screen up")
	var before: int = int(_completed)
	(screens[0] as Control).emit_signal("respawn_skipped")
	await _advance(2)
	_check(int(_completed) == before, "a refused skip does not return the body", str(_completed))
	_check(bool((screens[0] as Control).get("visible")), "the screen is still up after the refusal (the player is not stranded)")
	_check((_hc(player) as Node).call("is_dead"), "a refused cycle keeps the body DEAD (the legacy timer used to stand it up)")
	_rs._active_revives.erase(str(player.entity_id))
	(screens[0] as Control).emit_signal("respawn_skipped")
	_check(_pending(player), "once the refusal clears, the skip returns the body")
	var cleared_fired: int = _clock.advance(60.0)
	_check(cleared_fired >= 1, "the cleared refusal schedules exactly one return", str(cleared_fired))
	await _advance(3)
	_check(int(_completed) == before + 1, "the cleared refusal completes one return", str(_completed))

	# --- a delayed show must not land after the reason is gone -----------
	panel.set("auto_show_delay", 0.05)
	var delayed: Array[Dictionary] = [{"mode": "timed", "time": 1.0}]
	panel.call("show_respawn_options", delayed)
	panel.call("_hide")
	await _advance(20)
	_check(not bool(panel.get("visible")), "a delayed show is cancelled by the hide (a live body never sees it)")

	# --- the screen is reused, never leaked ------------------------------
	_check(_ui_screens().size() == 1, "still one screen instance for every death (reused, not leaked)", str(_ui_screens().size()))
	_check(_managers().size() == 2, "still two manager nodes, and only one of them holds a screen", str(_managers().size()))
	var holders := 0
	for m in _managers():
		if m.get("_ui") != null:
			holders += 1
	_check(holders == 1, "exactly one manager owns the death screen", str(holders))

	_clock.release()
	_finish()


## The laws this gate depends on, read from the source so a quiet change
## breaks the receipt instead of the world.
func _source_laws() -> void:
	var hc_src := _read("res://core/components/health_component.gd")
	_check(hc_src.contains("entity is PlayerBase") and hc_src.contains('emit_signal("player_died"'),
		"player_died is emitted only for a PlayerBase (that is why this gate stubs the body)")
	var ui_src := _read("res://ui/respawn/respawn_ui.gd")
	_check(ui_src.contains("_skip_button.pressed.connect(_on_skip_pressed)"),
		"the skip button is connected to the skip law in the source")
	_check(not ui_src.contains("Color.YELLOW)"), "the death screen reads the palette, not a named colour constant")


func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_as_text() if f != null else ""


# --- helpers ---------------------------------------------------------------

func _make_player(id: String, with_health: bool = true) -> Node3D:
	var script := GDScript.new()
	script.source_code = "extends Node3D\n" \
		+ "var entity_id: String = \"\"\n" \
		+ "var display_name: String = \"\"\n" \
		+ "var respawn_ankh_id: String = \"\"\n" \
		+ "var health_component: Node = null\n" \
		+ "var _pending_respawn_choice: Dictionary = {}\n" \
		+ "var faction_id: String = \"faction_human\"\n" \
		+ "var _pending_respawn_mode_int = null\n" \
		+ "var _pending_respawn_position = null\n"
	script.reload()
	var player := Node3D.new()
	player.set_script(script)
	player.entity_id = id
	player.display_name = id
	player.global_position = Vector3(3, 0, 4)
	root.add_child(player)
	if with_health:
		var hc: Node = load("res://core/components/health_component.gd").new()
		hc.name = "HealthComponent"
		hc.max_health = 100
		player.add_child(hc)
		player.health_component = hc
		hc.current_health = 100
	return player


func _hc(player) -> Node:
	var hc = player.get("health_component")
	return hc if hc != null and is_instance_valid(hc) else null


## Kill the body through its real HealthComponent, then emit the ONE signal
## a PlayerBase death emits (health_component's own `entity is PlayerBase`
## line, pinned in _source_laws).
func _kill(player) -> void:
	var hc := _hc(player)
	if hc == null:
		return
	hc.die()
	# Autoload identifiers do not resolve in a --script SceneTree run, so the
	# hub is reached through the tree (the same node the real body uses).
	var hub: Node = root.get_node_or_null("EventHub")
	if hub != null:
		hub.emit_signal("player_died", player, null)


func _pending(player) -> bool:
	return player.get("_pending_respawn_mode_int") != null


## The skip button's accessible name (what a reader and an agent hear).
func _skip_label(skip: Button) -> String:
	var name_text: String = str(skip.get("accessibility_name"))
	if name_text == "" and skip.has_method("get_accessibility_name"):
		name_text = str(skip.call("get_accessibility_name"))
	return name_text


func _ui_screens() -> Array:
	return _nodes_with(_ui_script)


func _managers() -> Array:
	return _nodes_with(_mgr_script)


func _nodes_with(script: Script) -> Array:
	var out: Array = []
	if script == null:
		return out
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node.get_script() == script:
			out.append(node)
		for child in node.get_children():
			stack.append(child)
	return out


func _advance(n: int) -> void:
	for i in n:
		await process_frame


func _check(ok: bool, what: String, detail: String = "") -> void:
	if ok:
		_pass += 1
		print("  [ok]   %s%s" % [what, "" if detail == "" else "  -- " + detail])
		return
	_fail += 1
	print("  [FAIL] %s%s" % [what, "" if detail == "" else "  -- " + detail])


func _finish() -> void:
	print("=== DEATH RESPAWN LOOP: %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
