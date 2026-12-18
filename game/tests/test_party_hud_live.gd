## test_party_hud_live.gd -- the party column's LIVE producer (HudIntegrator).
##
## Defect it pins: PartyFrames.update_party() had no runtime caller at all.
## PartyService held a real party, the HUD never heard of it, so no party card
## drew, the party panel and the column disagreed, and the combat log never
## docked under the column in a live world. The integrator now binds the party
## signals and rebuilds the rows from PartyService + the members' live bodies
## at 2 Hz; this test drives that door with a real PartyService party on the
## real HUD scene.
##
## Run: godot --headless --path game --script res://tests/test_party_hud_live.gd
## Exit 0 = every leg passed.
extends SceneTree

const HUD_SCENE := "res://ui/hud/hud_layer.tscn"

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await process_frame
	await _set_canvas(1280, 720)
	await _run()
	print("PARTY_HUD_LIVE: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fail += 1
		print("  FAIL  %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


## Same law as test_combat_hud_panel: the headless window and the content size
## move together, then the anchored HUD is measured on the settled canvas.
func _set_canvas(w: int, h: int) -> void:
	root.size = Vector2i(w, h)
	root.content_scale_size = Vector2i(w, h)
	for i in range(4):
		await process_frame


## The fields EntityService.register_entity + PartyService read on a body.
func _body_script() -> GDScript:
	var s := GDScript.new()
	s.source_code = "extends Node3D\n" \
		+ "var entity_id: String = \"\"\n" \
		+ "var entity_type: int = 1\n" \
		+ "var display_name: String = \"Body\"\n" \
		+ "var level: int = 1\n" \
		+ "var faction: String = \"\"\n" \
		+ "var seed: int = 0\n" \
		+ "var current_health: int = 100\n" \
		+ "var max_health: int = 100\n" \
		+ "var current_mana: int = 50\n" \
		+ "var max_mana: int = 100\n" \
		+ "var character_class: String = \"\"\n" \
		+ "var experience: int = 0\n" \
		+ "var gold: int = 0\n" \
		+ "var experience_to_next_level: int = 1000\n"
	s.reload()
	return s


func _make_body(id: String, display: String, level: int, class_id: String, at: Vector3) -> Node3D:
	var body := Node3D.new()
	body.set_script(_body_script())
	body.name = id
	body.set("entity_id", id)
	body.set("display_name", display)
	body.set("level", level)
	body.set("character_class", class_id)
	body.position = at
	return body


func _run() -> void:
	var ps := root.get_node_or_null("PartyService")
	var es := root.get_node_or_null("EntityService")
	var pm := root.get_node_or_null("PlayerManager")
	_check(ps != null and es != null and pm != null, "PartyService, EntityService and PlayerManager are mounted")
	if ps == null or es == null or pm == null:
		return
	var hero := _make_body("hero_party_test", "Aria", 3, "human_warrior", Vector3.ZERO)
	var friend := _make_body("friend_party_test", "Town Guard", 5, "", Vector3(30, 0, 0))
	root.add_child(hero)
	root.add_child(friend)
	es.register_entity(hero, null, "hero_party_test")
	es.register_entity(friend, null, "friend_party_test")
	pm.set("local_player", hero)

	var packed: PackedScene = load(HUD_SCENE)
	var hud: Node = packed.instantiate()
	hud.name = "HudLayer"
	root.add_child(hud)
	(hud as CanvasLayer).show()
	await _frames(6)
	if hud.has_method("_apply_hud_layout"):
		hud.call("_apply_hud_layout")
	await _frames(2)

	var party := hud.find_child("PartyFrames", true, false) as Control
	var log := hud.find_child("CombatLog", true, false) as Control
	_check(party != null and log != null, "the HUD carries PartyFrames and CombatLog")
	if party == null or log == null:
		hud.queue_free()
		await _frames(2)
		return
	_check(not party.visible, "no party yet: the column stays hidden")

	# Open the party and seat the member through the service's public doors.
	var pid: String = ps.create_party("hero_party_test")
	_check(pid != "", "PartyService opens a party for the local hero")
	await _frames(2)
	_check(party.visible and party.get_member_count() == 1,
		"party_created draws the leader's card", "count %d" % party.get_member_count())
	var added: Dictionary = ps.add_member(pid, "friend_party_test", "hero_party_test")
	_check(bool(added.get("ok", false)), "the leader seats the member through add_member")
	await _frames(2)
	_check(party.get_member_count() == 2,
		"player_joined_party adds the member's card", "count %d" % party.get_member_count())

	# The rows read the live bodies, not placeholders.
	var row0 := party.get_node_or_null("PartyContainer/MemberFrame_0") as Control
	var row1 := party.get_node_or_null("PartyContainer/MemberFrame_1") as Control
	_check(row0 != null and row0.visible and row1 != null and row1.visible, "both member rows draw")
	if row0 != null and row1 != null:
		var n0 := row0.find_child("NameLabel", true, false) as Label
		var n1 := row1.find_child("NameLabel", true, false) as Label
		var l1 := row1.find_child("LevelLabel", true, false) as Label
		var d1 := row1.find_child("DistanceLabel", true, false) as Label
		var hp1 := row1.find_child("HPLabel", true, false) as Label
		var lead0 := row0.find_child("LeaderIcon", true, false) as Label
		_check(n0 != null and n0.text == "Aria", "the leader row names the hero", n0.text if n0 != null else "<none>")
		_check(lead0 != null and lead0.text == "Leader", "the leader row wears the Leader word", lead0.text if lead0 != null else "")
		_check(n1 != null and n1.text == "Town Guard", "the member row names the member's body", n1.text if n1 != null else "<none>")
		_check(l1 != null and l1.text == "Lv 5", "the member row reads the body's level", l1.text if l1 != null else "<none>")
		_check(hp1 != null and hp1.text == "100/100", "the member row reads the body's health", hp1.text if hp1 != null else "<none>")
		_check(d1 != null and d1.text != "", "the member row reads a live distance", d1.text if d1 != null else "<none>")

	# The column is content-tall and the log docks right under it.
	var pr: Rect2 = party.get_global_rect()
	var lr: Rect2 = log.get_global_rect()
	_check(pr.end.y < 60.0 + 340.0 - 0.5, "the party column is only as tall as its rows", str(pr))
	_check(not lr.intersects(pr) and absf(lr.position.y - (pr.end.y + 8.0)) <= 1.0,
		"the combat log docks right under the party cards", "log %s party %s" % [str(lr), str(pr)])

	# A health change on a body reaches its row without a party signal.
	friend.set("current_health", 40)
	await create_timer(0.7).timeout
	await _frames(2)
	if row1 != null:
		var hp1b := row1.find_child("HPLabel", true, false) as Label
		_check(hp1b != null and hp1b.text == "40/100",
			"the 2 Hz refresh carries a health change into the row", hp1b.text if hp1b != null else "<none>")

	# A member with no live body stays on the column as Offline, never dropped.
	es.unregister_by_id("friend_party_test")
	await create_timer(0.7).timeout
	await _frames(2)
	_check(party.get_member_count() == 2, "a member with no body stays on the column",
		"count %d" % party.get_member_count())
	if row1 != null:
		var st1 := row1.find_child("StateLabel", true, false) as Label
		_check(st1 != null and st1.text == "Offline", "the missing body reads Offline", st1.text if st1 != null else "<none>")

	# Leaving empties the party: the column hides and the log returns home.
	ps.leave_party("hero_party_test")
	await _frames(3)
	_check(not party.visible, "an empty party hides the column")
	var restored: Rect2 = log.get_global_rect()
	_check(absf(restored.position.y - 108.0) <= 0.5 and absf(restored.size.y - 340.0) <= 0.5,
		"with the party gone the log returns to its slot (10, 108) 340x340", str(restored))

	hud.queue_free()
	await _frames(2)
	pm.set("local_player", null)
	friend.queue_free()
	hero.queue_free()
	await _frames(2)
