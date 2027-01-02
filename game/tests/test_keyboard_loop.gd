## test_keyboard_loop.gd - the loop a player with no mouse must be able to play.
##
## Round 100's audit read the tables and found four holes; this gate proves each
## one closed, on the real services, not on a copy of the rules:
##
##   A. ATTACK HAS A KEY. `key_attack` shipped `NO_KEY`, project.godot's `attack`
##      action carried NO event (`events: []`), and the only press came from the
##      InputManager's left-click edge. A keyboard player could cast 1-8 and the
##      ultimate but could not SWING.
##   B. THE KEY IS REALLY BOUND. `InputManager.apply_keybind` installs the row's
##      key into InputMap (that is the door the body polls) and into its own
##      dispatch table (the door the targeting/skill fan-out reads).
##   C. A KEY PRESS SWINGS. A dummy stands in front of a booted globe body; the
##      key is parsed as a real input event and the dummy loses health.
##   D. THE CONTROL: with the action's key events erased, the same press takes
##      nothing -- so leg C is measuring the BINDING, not something else.
##   E. THE BAG IS USABLE FROM THE KEYBOARD. A focused cell answers `ui_accept`
##      (select) and the arrows step the 5-column grid, clamped at both ends.
##
## Run: sh ./scripts/godot_test_runner.sh test_keyboard_loop
## Exit 0 = every leg passed.
extends SceneTree

const KeybindLaw = preload("res://core/input/keybind_law.gd")
const GlobeBoot = preload("res://tests/support/globe_boot.gd")
const PlayerScript = preload("res://entities/globe_player.gd")
const InventoryScript = preload("res://ui/components/inventory_ui.gd")

## The dummy's seat: inside the basic attack's own reach, straight ahead.
const DUMMY_M: float = 1.4
## Frames to let one swing resolve (the body's own cooldown is shorter).
const SWING_FRAMES: int = 60
## A press is retried this many times: a whiff or a gate refusal is legitimate.
const PRESS_TRIES: int = 3
## A gate that runs one leg must not read green.
const MIN_LEGS: int = 14
## The bag grid's own shape (inventory_ui.COLS).
const BAG_COLS: int = 5

var _pass: int = 0
var _fail: int = 0
var _im: Node = null
var _globe: Node = null
var _player: Node = null
var _dummy: Node = null
var _attack_key: int = -1
var _saved_events: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	print("=== KEYBOARD LOOP ===")
	_im = root.get_node_or_null("InputManager")
	_ok("InputManager is live", _im != null)
	if _im == null:
		_finish()
		return

	# --- A. the law binds attack -----------------------------------------
	_attack_key = KeybindLaw.default_for("key_attack")
	_ok("A attack owns a real key", _attack_key > 0,
		"key_attack=%d (NO_KEY is -1)" % _attack_key)
	_ok("A the row drives the attack action",
		KeybindLaw.action_for("key_attack") == "attack",
		KeybindLaw.action_for("key_attack"))
	_ok("A no other binding owns that key",
		KeybindLaw.owner_of_key(_attack_key, "key_attack") == "",
		"owner='%s'" % KeybindLaw.owner_of_key(_attack_key, "key_attack"))
	_ok("A it is not a panel stop either",
		KeybindLaw.other_action_for_key(_attack_key) == "",
		"other='%s'" % KeybindLaw.other_action_for_key(_attack_key))
	_ok("A the whole table is still clash-free", KeybindLaw.duplicate_keys().is_empty(),
		str(KeybindLaw.duplicate_keys()))
	# THE SECOND COPY: the authored account defaults are a data record, and it
	# held `key_attack: -1` while the law said Z -- so the boot read -1 from the
	# record and bound NO event (measured: `events=0`, `get_keybind=[]`). One
	# row disagreeing makes the law inert, so the difference is graded here for
	# EVERY row, not just this one.
	var record = load("res://data/balance/account_settings_defaults.tres")
	var authored: Dictionary = record.defaults if record != null else {}
	var disagreements: Array = []
	for setting_key in KeybindLaw.setting_keys():
		var key := String(setting_key)
		if not authored.has(key):
			continue
		if int(authored[key]) != KeybindLaw.default_for(key):
			disagreements.append("%s record=%d law=%d" % [key, int(authored[key]), KeybindLaw.default_for(key)])
	_ok("A the authored defaults record agrees with the law", disagreements.is_empty(),
		str(disagreements))

	# --- B. the binding is installed --------------------------------------
	await process_frame
	var events: Array = InputMap.action_get_events("attack") if InputMap.has_action("attack") else []
	var has_key := false
	for ev in events:
		if ev is InputEventKey and int((ev as InputEventKey).physical_keycode) == _attack_key:
			has_key = true
	_saved_events = events.duplicate()
	_ok("B the attack action exists in InputMap", InputMap.has_action("attack"))
	_ok("B its event list carries the law's key", has_key,
		"key=%d events=%d" % [_attack_key, events.size()])
	_ok("B the dispatch table answers the same key",
		_im.has_method("get_keybind") and Array(_im.get_keybind("attack")).has(_attack_key),
		str(_im.get_keybind("attack") if _im.has_method("get_keybind") else "<no door>"))

	# --- C/D. a key press swings, and the control does not -----------------
	print("--- the press really swings ---")
	# The stage is a 100 m globe with NO world record: the documented natural
	# shell. The keyboard law needs a body and a dummy, not a paved world.
	_globe = await GlobeBoot.boot(self, 100.0, "")
	_ok("the 100 m stage boots (the natural shell, no world record)", _globe != null)
	if _globe == null:
		_finish()
		return
	_player = GlobeBoot.player(_globe)
	await process_frame
	_ok("the globe holds a local player body",
		_player != null and is_instance_valid(_player) and "entity_id" in _player,
		str(_player.entity_id) if _player != null and "entity_id" in _player else "<null>")
	if _player == null:
		_finish()
		return
	var pm := root.get_node_or_null("PlayerManager")
	if pm != null:
		pm.local_player = _player
	var tm := root.get_node_or_null("TargetingManager")
	var ss := root.get_node_or_null("SpawnService")
	var zm := root.get_node_or_null("ZoneManager")
	_ok("the spawn and targeting doors are live", ss != null and tm != null and zm != null,
		"SpawnService=%s TargetingManager=%s ZoneManager=%s" % [str(ss != null), str(tm != null), str(zm != null)])
	if ss == null or tm == null or zm == null:
		_finish()
		return

	var up: Vector3 = _player.planet_up()
	var forward: Vector3 = _body_forward(up)
	_player.look_yaw = float(PlayerScript.facing_yaw(up, forward))
	await physics_frame
	var zone_id := str(zm.get_entity_zone_id(_player))
	_dummy = ss.spawn_enemy_direct("training_dummy",
		_player.global_position + forward * DUMMY_M, zone_id, 0, -1, false)
	var registered := await _wait_registered(_dummy)
	_ok("a training dummy stands in front of the body", registered and _dummy != null,
		"dummy=%s zone='%s'" % [str(_dummy), zone_id])
	if not registered:
		_finish()
		return
	tm.set_target(str(_dummy.entity_id), "enemy", str(_dummy.get("display_name")),
		_dummy.global_position, _dummy, int(_dummy.entity_type))
	await process_frame

	# A small-globe boot can leave the hero's health component DEAD-LATCHED (`_is_dead`
	# is a latch, and the cast door refuses a dead body with `You cannot cast
	# right now.`). That is the product behaving correctly; it is not a keyboard
	# fact. Revive through the component's own door so the swing below measures
	# the key, and say so in the log.
	var hc = _player.get("health_component")
	if hc != null and hc.has_method("is_dead") and bool(hc.is_dead()):
		if hc.has_method("revive_in_place"):
			hc.revive_in_place()
		await process_frame
		print("  [stage] the stage hero arrived dead-latched; revived through HealthComponent so the swing can be judged")
	var basic = _player.get("basic_attack")
	var refusal := ""
	if basic != null and basic.has_method("cast_refusal"):
		refusal = str(basic.cast_refusal(_player, _dummy))
	print("  [diag] can_cast=%s refusal='%s' hp=%s mana=%s cd=%s" % [
		str(basic.can_cast(_player) if basic != null else "<no skill>"), refusal,
		str(hc.get("current_health") if hc != null else "?"),
		str(_player.get("current_mana")),
		str(basic.get("remaining_cooldown") if basic != null else "?")])

	# C1 THE BINDING, HELD. A parsed key must hold the action down, and the
	# release must let it up: that is the state the body polls every frame.
	_parse_key(true)
	await process_frame
	var held: bool = Input.is_action_pressed("attack")
	_parse_key(false)
	await process_frame
	var released: bool = not Input.is_action_pressed("attack")
	_ok("C the attack key holds the action the body polls", held and released,
		"held=%s released=%s key=%d" % [str(held), str(released), _attack_key])

	# C2 THE SWING. A parsed key press, then the body's OWN poll
	# (`is_action_just_pressed("attack")` -> `_try_attack`) must take health off
	# the dummy in front of it. Nothing calls the swing directly.
	var hp_before := _health_of(_dummy)
	_ok("the dummy starts at full health", hp_before > 0, "hp=%d" % hp_before)
	_player.look_yaw = float(PlayerScript.facing_yaw(_player.planet_up(), forward))
	await physics_frame
	var taken := await _press_attack_key()
	var hp_after := _health_of(_dummy)
	_ok("C a parsed attack key takes health off the live enemy",
		taken > 0 and hp_after >= 0 and hp_after < hp_before,
		"hp %d -> %d (took %d)" % [hp_before, hp_after, taken])

	# D THE CONTROL. With the action's key events erased, the same key raises no
	# edge, and the same swing door against the same dummy takes nothing more.
	# The BINDING is the thing under test, so removing it must remove the effect.
	InputMap.action_erase_events("attack")
	await process_frame
	var hp_control := _health_of(_dummy)
	_parse_key(true)
	await process_frame
	var control_edge: bool = Input.is_action_pressed("attack")
	_parse_key(false)
	await process_frame
	_ok("D the control: with no key bound the same key holds nothing", not control_edge,
		"is_action_pressed('attack')=%s" % str(control_edge))
	var control_took := await _press_attack_key()
	var hp_control_after := _health_of(_dummy)
	# `>=`, not `==`: the training dummy regenerates (0.01 x 5000 = 50 HP/s), so
	# its health CLIMBS between two reads. The claim is that the press takes
	# nothing -- a swing takes 50+, which regen cannot hide -- so the test is
	# "never below where it started".
	_ok("D and the same press takes nothing (the key is the measure)",
		control_took == 0 and hp_control_after >= hp_control,
		"hp %d -> %d (took %d; the dummy regenerates)" % [hp_control, hp_control_after, control_took])
	# Restore the law's binding for every later reader in this run.
	_im.apply_keybind("key_attack")
	await process_frame
	_ok("D the binding is restored after the control",
		Array(_im.get_keybind("attack")).has(_attack_key)
		or _event_list_has_key(InputMap.action_get_events("attack"), _attack_key),
		str(_im.get_keybind("attack")))

	# --- E. the bag from the keyboard -------------------------------------
	print("--- the bag from the keyboard ---")
	var ui = InventoryScript.new()
	ui.name = "KeyboardBag"
	root.add_child(ui)
	ui.visible = true
	await process_frame
	await process_frame
	_ok("the bag builds its grid", int(ui._slots.size()) >= BAG_COLS * 2,
		"%d cells" % int(ui._slots.size()))
	if int(ui._slots.size()) < BAG_COLS * 2:
		_finish()
		return
	_ok("the bag starts with nothing selected", int(ui._selected_slot) == -1,
		str(ui._selected_slot))
	ui._on_slot_input(3, _key_event(KEY_ENTER))
	_ok("E Enter selects the focused cell", int(ui._selected_slot) == 3,
		"selected=%d" % int(ui._selected_slot))
	ui._on_slot_input(3, _key_event(KEY_RIGHT))
	_ok("E an arrow steps right", int(ui._selected_slot) == 4,
		"selected=%d" % int(ui._selected_slot))
	ui._on_slot_input(4, _key_event(KEY_DOWN))
	_ok("E an arrow steps down a whole row", int(ui._selected_slot) == 4 + BAG_COLS,
		"selected=%d (expected %d)" % [int(ui._selected_slot), 4 + BAG_COLS])
	ui._on_slot_input(0, _key_event(KEY_LEFT))
	_ok("E the grid does not run off the left edge", int(ui._selected_slot) == 0,
		"selected=%d" % int(ui._selected_slot))
	var last: int = int(ui._slots.size()) - 1
	ui._on_slot_input(last, _key_event(KEY_RIGHT))
	_ok("E the grid does not run off the right end", int(ui._selected_slot) == last,
		"selected=%d last=%d" % [int(ui._selected_slot), last])

	# --- F. the panes and the row stamps the audit named --------------------
	# Both panes existed with no door. A key now names one, and the bar reads
	# the law for every row including the two that printed a literal.
	_ok("F the agent roster and the report form each own a panel stop",
		KeybindLaw.panel_for("open_agents") == "agents"
		and KeybindLaw.panel_for("open_report") == "report",
		"agents=%s report=%s" % [KeybindLaw.panel_for("open_agents"), KeybindLaw.panel_for("open_report")])
	_ok("F and neither key is already a body verb",
		KeybindLaw.other_action_for_key(KeybindLaw.other_key("open_agents")) == "open_agents"
		and KeybindLaw.other_action_for_key(KeybindLaw.other_key("open_report")) == "open_report",
		"F10=%s F11=%s" % [str(KeybindLaw.other_key("open_agents")), str(KeybindLaw.other_key("open_report"))])
	var bar := _without_comments(FileAccess.get_file_as_string("res://ui/components/main_menu_bar.gd"))
	_ok("F the admin and debug rows ask the law for their key",
		bar.contains("key_label_for_panel(\"admin\"") and bar.contains("key_label_for_panel(\"debug\""),
		"the row builder reads the law")
	_ok("F and no row still prints a move key as its own",
		not bar.contains("\"[A]\"") and not bar.contains("\"[D]\""),
		"literal [A]/[D] stamps are gone")
	_ok("F ESC's two meanings are declared with a tie-break",
		KeybindLaw.SHARED_KEYS.has(KEY_ESCAPE)
		and String(KeybindLaw.SHARED_KEYS[KEY_ESCAPE]).contains("pause")
		and String(KeybindLaw.SHARED_KEYS[KEY_ESCAPE]).contains("close"),
		String(KeybindLaw.SHARED_KEYS.get(KEY_ESCAPE, "")))

	_finish()


## Parse the attack key as a real input event (down or up).
func _parse_key(pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = _attack_key
	ev.keycode = _attack_key
	ev.pressed = pressed
	Input.parse_input_event(ev)


## Parse the attack key down, let the body's own poll swing, and answer how much
## health the dummy lost. A whiff is a legitimate outcome of one press, so the
## press is repeated up to PRESS_TRIES times; nothing here calls the swing.
func _press_attack_key() -> int:
	if _dummy == null or not is_instance_valid(_dummy):
		return 0
	var hp0 := _health_of(_dummy)
	for attempt in range(PRESS_TRIES):
		_parse_key(true)
		await physics_frame
		await physics_frame
		_parse_key(false)
		for _i in range(SWING_FRAMES / PRESS_TRIES):
			await physics_frame
		if _dummy == null or not is_instance_valid(_dummy):
			return 0
		var now := _health_of(_dummy)
		if now >= 0 and now < hp0:
			return hp0 - now
		if attempt + 1 < PRESS_TRIES:
			# The body's own cooldown lives on the skill; clear it so the retry
			# is a real press, not a refused one.
			var sk = _player.get("basic_attack")
			if sk != null and "remaining_cooldown" in sk:
				sk.remaining_cooldown = 0.0
	return 0


func _body_forward(up: Vector3) -> Vector3:
	var tangent: Vector3 = Vector3(1, 0, 0) - up * Vector3(1, 0, 0).dot(up)
	if tangent.length_squared() < 0.01:
		tangent = Vector3(0, 0, 1) - up * Vector3(0, 0, 1).dot(up)
	return tangent.normalized()


func _health_of(body) -> int:
	if body == null or not is_instance_valid(body):
		return -1
	if "current_health" in body:
		return int(body.get("current_health"))
	var hc = body.get("health_component")
	if hc != null and "current_health" in hc:
		return int(hc.get("current_health"))
	return -1


func _wait_registered(body) -> bool:
	if body == null or not is_instance_valid(body):
		return false
	var es := root.get_node_or_null("EntityService")
	if es == null or not es.has_method("get_entity"):
		return true
	var id := str(body.get("entity_id"))
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		if es.get_entity(id) != null:
			return true
		await process_frame
	return false


func _event_list_has_key(events: Array, code: int) -> bool:
	for ev in events:
		if ev is InputEventKey and int((ev as InputEventKey).physical_keycode) == code:
			return true
	return false


## A source scan must read CODE, not the comment that explains the fix: the
## comment naming the old `[A]` stamp tripped this leg on its first run, which
## is the trap `test_ui_service_calls` documents. Strip each line's comment.
func _without_comments(source: String) -> String:
	var out: Array = []
	for line in source.split("\n"):
		var cut: int = line.find("#")
		out.append(line if cut < 0 else line.substr(0, cut))
	return "\n".join(out)


func _key_event(code: int) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = true
	return ev


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s  %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL  %s  %s" % [label, detail])


func _finish() -> void:
	if _im != null and _im.has_method("apply_keybind"):
		_im.apply_keybind("key_attack")
	if _globe != null and is_instance_valid(_globe):
		# `GlobeBoot.teardown` is a coroutine; the gate is done, so releasing
		# the tree is enough and a deferred free cannot trip on a half-torn
		# world during quit.
		_globe.queue_free()
	_globe = null
	if _pass + _fail < MIN_LEGS:
		_fail += 1
		print("  FAIL  the gate ran too few legs (%d < %d)" % [_pass + _fail, MIN_LEGS])
	print("=== KEYBOARD LOOP SUMMARY: %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
