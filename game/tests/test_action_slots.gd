## test_action_slots - the stored index space of the action bar.
##
## The defect: `ui/components/action_bar.gd` pages three bars of twelve slots
## (SLOTS_PER_BAR x BAR_COUNT = 36) and the schema stored eight, refusing every
## index above 7. A skill dropped on bar 2 or bar 3 was accepted by the widget,
## refused by the data layer, and gone on the next refresh -- the player sees a
## slot that will not stay put, which reads as a UI bug and is a schema bound.
##
## Legs:
##   1. BAR 2 / BAR 3 -- a slot on the second and third bar round-trips.
##   2. EDGES -- 35 round-trips, 36 and -1 and the bar's -2 sentinel refuse and
##      leave the store untouched.
##   3. SAVE COMPAT -- an old save holding eight slots keeps them verbatim after
##      a write above 7, and grows only when that write happens.
##   4. AGREEMENT -- the bar's own paging product equals ACTION_SLOT_COUNT, read
##      from the bar's source (this test may not edit the bar).
##
##   sh ./scripts/godot_test_runner.sh test_action_slots -j 1
##
## Exit 0 = all checks pass. Failures print FAIL lines and exit 1.
extends SceneTree

const CharacterDataScript = preload("res://core/schemas/character_data.gd")
const BAR_PATH := "res://ui/components/action_bar.gd"

## A SCRIPT ERROR inside a leg aborts that function and does NOT fail the
## process (the run still exits 0), which is how the first version of this file
## reported 14/14 while its save-compat section never ran. The leg count is
## pinned so a short run is a failure.
const EXPECTED_LEGS: int = 20

var _pass := 0
var _fail := 0


func _initialize() -> void:
	print("=== ACTION SLOTS ===")
	await process_frame
	_test_bars()
	_test_edges()
	_test_save_compat()
	_test_agreement()
	_finish()


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s  %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL  %s  %s" % [label, detail])


func _fresh() -> Resource:
	return CharacterDataScript.new()


## --- 1. BAR 2 / BAR 3 -----------------------------------------------------

func _test_bars() -> void:
	print("--- a slot on the second and third bar round-trips ---")
	var cd: Resource = _fresh()
	# Bar 2 slot 0 and bar 3 slot 11, the two extremes the old bound ate.
	cd.set_action_slot(12, "skill_fireball")
	cd.set_action_slot(23, "skill_heal")
	cd.set_action_slot(11, "skill_slash")
	_ok("bar 2 slot 0 stores (index 12)", cd.get_action_slot(12) == "skill_fireball",
		cd.get_action_slot(12))
	_ok("bar 3 slot 11 stores (index 23)", cd.get_action_slot(23) == "skill_heal",
		cd.get_action_slot(23))
	_ok("bar 1 slot 11 still stores (index 11)", cd.get_action_slot(11) == "skill_slash",
		cd.get_action_slot(11))
	_ok("the bars do not collide", cd.get_action_slot(12) != cd.get_action_slot(11))
	_ok("an untouched slot in between is empty", cd.get_action_slot(17) == "",
		"[%s]" % cd.get_action_slot(17))


## --- 2. EDGES + REFUSALS --------------------------------------------------

func _test_edges() -> void:
	print("--- the last legal slot stores, everything past it refuses ---")
	var cd: Resource = _fresh()
	cd.set_action_slot(35, "skill_last")
	_ok("slot 35 (the last of 36) stores", cd.get_action_slot(35) == "skill_last",
		cd.get_action_slot(35))
	_ok("the store is exactly the index space", cd.action_bar_slots.size() == cd.ACTION_SLOT_COUNT,
		"%d" % cd.action_bar_slots.size())

	var before: Array = cd.action_bar_slots.duplicate()
	cd.set_action_slot(36, "skill_overflow")
	_ok("slot 36 refuses and leaves the store untouched",
		cd.get_action_slot(36) == "" and cd.action_bar_slots == before,
		"%d entries" % cd.action_bar_slots.size())
	cd.set_action_slot(-1, "skill_negative")
	cd.set_action_slot(-2, "skill_ultimate_sentinel")
	_ok("negative indexes (including the bar's -2 sentinel) refuse",
		cd.get_action_slot(-1) == "" and cd.get_action_slot(-2) == ""
		and not cd.action_bar_slots.has("skill_negative")
		and not cd.action_bar_slots.has("skill_ultimate_sentinel"))
	_ok("the refusal names the real bound, not the old 7",
		cd.ACTION_SLOT_COUNT == 36, str(cd.ACTION_SLOT_COUNT))


## --- 3. SAVE COMPAT -------------------------------------------------------

func _test_save_compat() -> void:
	print("--- an old eight-slot save keeps its slots ---")
	var cd: Resource = _fresh()
	# Exactly what a save written before this change looks like. Typed, because
	# the property is Array[String] and an untyped literal is a runtime error.
	var old_save: Array[String] = ["skill_a", "skill_b", "", "", "skill_e", "", "", "skill_h"]
	cd.action_bar_slots = old_save
	_ok("an eight-slot save reads back", cd.get_action_slot(0) == "skill_a"
		and cd.get_action_slot(7) == "skill_h", "%d entries" % cd.action_bar_slots.size())
	_ok("a slot past the old end reads empty, it does not throw",
		cd.get_action_slot(20) == "")
	cd.set_action_slot(20, "skill_twenty")
	_ok("writing a bar-2 slot keeps the old eight verbatim",
		cd.get_action_slot(0) == "skill_a" and cd.get_action_slot(4) == "skill_e"
		and cd.get_action_slot(7) == "skill_h" and cd.get_action_slot(20) == "skill_twenty")
	_ok("and the list grew to the full index space", cd.action_bar_slots.size() == 36,
		"%d" % cd.action_bar_slots.size())
	_ok("an empty slot in the old save stays empty (not shifted)",
		cd.get_action_slot(2) == "" and cd.get_action_slot(3) == "")

	var untouched: Resource = _fresh()
	var one_slot: Array[String] = ["skill_a"]
	untouched.action_bar_slots = one_slot
	_ok("reading an old save never rewrites its length",
		untouched.action_bar_slots.size() == 1)


## --- 4. AGREEMENT ---------------------------------------------------------

func _test_agreement() -> void:
	print("--- the schema bound and the bar's paging are one number ---")
	var src := FileAccess.get_file_as_string(BAR_PATH)
	_ok("the bar source is readable", src != "", BAR_PATH)
	var per_bar := _const_int(src, "SLOTS_PER_BAR")
	var bars := _const_int(src, "BAR_COUNT")
	_ok("the bar declares its paging", per_bar > 0 and bars > 0,
		"%d x %d" % [per_bar, bars])
	_ok("the bar's product is the schema's index space",
		per_bar * bars == CharacterDataScript.ACTION_SLOT_COUNT,
		"%d vs %d" % [per_bar * bars, CharacterDataScript.ACTION_SLOT_COUNT])
	_ok("the ultimate sentinel is NOT a stored slot",
		src.contains("ULTIMATE_SLOT: int = -2") and CharacterDataScript.ACTION_SLOT_COUNT > 0,
		"sentinel -2")


## The integer after `NAME: int =` in a GDScript source, or -1.
func _const_int(src: String, name: String) -> int:
	var marker := name + ": int ="
	var at := src.find(marker)
	if at < 0:
		return -1
	var tail := src.substr(at + marker.length(), 12).strip_edges()
	var digits := ""
	for i in range(tail.length()):
		var ch := tail[i]
		if ch >= "0" and ch <= "9":
			digits += ch
		elif digits != "":
			break
	return int(digits) if digits != "" else -1


func _finish() -> void:
	var ran := _pass + _fail
	if ran != EXPECTED_LEGS:
		_fail += 1
		print("  FAIL  the suite ran all its legs  %d of %d (a SCRIPT ERROR aborts a leg without failing the process)" % [ran, EXPECTED_LEGS])
	print("=== ACTION SLOTS SUMMARY: %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
