## test_ultimate_slot - the `ultimate` action casts the character's signature.
##
## The defect class: `key_ultimate` was authored in Settings > Controls, saved
## into PlayerConfig, bound into InputMap -- and consumed by nothing. The bar
## mapped ability_1..12 to its twelve slots and had no ultimate at all, so the
## row was a dead write wearing a pretty keycap.
##
## Laws pinned here:
##   1. the numbered map is still 1 -> 0 ... 12 -> 11 (no off-by-one), and the
##      ultimate is NOT slot 12;
##   2. the ultimate is one slot outside the page ring, findable by name;
##   3. an empty ultimate refuses BY NAME instead of flashing and casting
##      nothing;
##   4. a signature skill in the skillbar is cast at its own index.
##
## Run: godot --headless --path . --script res://tests/test_ultimate_slot.gd
## Exit 0 = all checks pass. Failures print FAIL lines and exit 1.
extends SceneTree

const ActionBarScript = preload("res://ui/components/action_bar.gd")

## The runtime Skill shape the skillbar holds: an id and a type (core/combat/
## skill.gd has no icon path -- the schema does, and the bar looks that up).
class StubSkill extends RefCounted:
	var skill_id: String = ""
	var skill_type: int = 0

	func _init(id: String = "") -> void:
		skill_id = id


class StubPlayer extends Node:
	var skillbar: Array = []
	var used: Array = []

	func use_skill(slot: int) -> void:
		used.append(slot)


var _passed := 0
var _failed := 0
var _completed := false


func _initialize() -> void:
	await process_frame
	await _run()
	if not _completed:
		# A leg that aborted mid-run must not read as a pass.
		_failed += 1
		print("  FAIL  the run reached its last leg")
	print("test_ultimate_slot: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  ok    %s%s" % [name, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_failed += 1
		print("  FAIL  %s%s" % [name, ("  (" + detail + ")") if detail != "" else ""])


func _run() -> void:
	_test_numbered_map()
	_test_ultimate_is_its_own_slot()
	_test_signature_marker()
	await _test_bar_builds_the_slot()
	await _test_refusals_and_cast()
	_completed = true


## 1. The numbered map, unchanged.
func _test_numbered_map() -> void:
	var ok := true
	var detail := ""
	for n in range(1, 13):
		var want: int = n - 1
		var got: int = ActionBarScript.slot_for_action("ability_%d" % n)
		if got != want:
			ok = false
			detail = "ability_%d -> %d (want %d)" % [n, got, want]
	_check("ability_1..12 keep slots 0..11", ok, detail)


## 2. The ultimate names its own slot, and nothing else names that slot.
func _test_ultimate_is_its_own_slot() -> void:
	var ultimate: int = ActionBarScript.slot_for_action(ActionBarScript.ULTIMATE_ACTION)
	_check("the ultimate action names a slot", ultimate == ActionBarScript.ULTIMATE_SLOT, str(ultimate))
	_check("the ultimate is not one of the twelve", ActionBarScript.ULTIMATE_SLOT < 0)
	var numbered_collision := false
	for n in range(1, 13):
		if ActionBarScript.slot_for_action("ability_%d" % n) == ActionBarScript.ULTIMATE_SLOT:
			numbered_collision = true
	_check("no numbered action claims the ultimate slot", not numbered_collision)
	var unknown: Array = ["", "jump", "ability_0", "ability_13", "Ultimate", "ultimates", "interact"]
	var named_none := true
	for action in unknown:
		if ActionBarScript.slot_for_action(String(action)) != -1:
			named_none = false
	_check("an unknown action names no slot", named_none)


## 3. The signature marker is the data convention, not a guess.
func _test_signature_marker() -> void:
	_check("a _sig skill id is a signature", ActionBarScript.is_signature_skill_id("human_warrior_sig"))
	_check("an accented suffix id is not", not ActionBarScript.is_signature_skill_id("human_strike"))
	_check("an empty id is not", not ActionBarScript.is_signature_skill_id(""))
	_check("a bare sig is not (the separator matters)", not ActionBarScript.is_signature_skill_id("sig"))


## 4. The bar builds exactly one ultimate slot, outside the ring.
func _test_bar_builds_the_slot() -> void:
	var bar = ActionBarScript.new()
	bar.name = "ActionBarProbe"
	root.add_child(bar)
	await process_frame

	var ring: Array = bar.get("_slots")
	_check("the bar still builds twelve ring slots", ring.size() == 12, "%d" % ring.size())
	var ultimate: Control = bar.find_child("UltimateSlot", true, false)
	_check("the bar builds one UltimateSlot", ultimate != null)
	if ultimate == null:
		bar.queue_free()
		return
	_check("the UltimateSlot is outside the paging ring", not ring.has(ultimate))
	_check("the bar holds it as the ultimate, not a ring slot",
		bar.get("_ultimate_slot") == ultimate)
	var ring_names_ok := true
	for i in range(ring.size()):
		var slot: Control = ring[i]
		if slot == null or slot.name != String("Slot_%d" % i):
			ring_names_ok = false
	_check("the ring is still named Slot_0..Slot_11", ring_names_ok)
	_check("nothing casts before a press", String(bar.get("last_ultimate_refusal")) == "")
	bar.queue_free()
	await process_frame


## 5 + 6. No signature refuses by name; a signature casts at its own index.
func _test_refusals_and_cast() -> void:
	var bar = ActionBarScript.new()
	bar.name = "ActionBarProbe2"
	root.add_child(bar)
	await process_frame

	_check("no stub player is mounted yet", get_nodes_in_group("players").is_empty())
	bar.call("use_ultimate")
	var refusal: String = bar.get("last_ultimate_refusal")
	_check("an empty ultimate refuses by name",
		refusal != "" and refusal.contains("signature"), refusal)

	var player := StubPlayer.new()
	player.name = "UltimateStub"
	player.add_to_group("players")
	player.skillbar = [StubSkill.new("human_strike"), StubSkill.new("human_warrior_sig")]
	root.add_child(player)
	await process_frame

	bar.call("use_ultimate")
	_check("the signature casts at its own skillbar index", player.used == [1], str(player.used))
	_check("a cast clears the refusal", String(bar.get("last_ultimate_refusal")) == "")

	player.used.clear()
	bar.call("_on_player_input", ActionBarScript.ULTIMATE_ACTION, true)
	_check("the ultimate ACTION routes to the signature", player.used == [1], str(player.used))
	bar.call("_on_player_input", "ability_1", true)
	_check("ability_1 still casts slot 0", player.used == [1, 0], str(player.used))
	bar.call("_on_player_input", "jump", true)
	_check("an unmapped action casts nothing", player.used.size() == 2, str(player.used))

	# Let the slot's flash timer and its tween resolve before the tree goes
	# away, so the run does not exit holding a pending SceneTreeTimer.
	await create_timer(0.4).timeout
	player.free()
	bar.free()
	await process_frame
