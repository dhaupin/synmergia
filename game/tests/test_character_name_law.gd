extends SceneTree
## The display name is unique within one account roster. The first holder
## keeps the base; a duplicate keeps the base and appends " 2", " 3", ...
## (case-insensitive, trimmed). The save boundary calls this before the blob
## is stored, and the lobby calls it when it loads a legacy roster.

var _passed := 0
var _failed := 0


func _init() -> void:
	var CD = load("res://core/schemas/character_data.gd")
	_assert(CD.unique_display_name("Hero", []) == "Hero",
			"a free name is kept")
	_assert(CD.unique_display_name("Hero", ["Hero"]) == "Hero 2",
			"one duplicate gets 2")
	_assert(CD.unique_display_name("Hero", ["Hero", "Hero 2"]) == "Hero 3",
			"the suffix climbs past the used ones")
	_assert(CD.unique_display_name("hero", ["Hero"]) == "hero 2",
			"the comparison is case-insensitive and the base keeps its case")
	_assert(CD.unique_display_name("", []) == "Hero",
			"an empty name falls back to Hero")
	_assert(CD.unique_display_name("  Hero  ", []) == "Hero",
			"the name is trimmed")
	_assert(CD.unique_display_name("Hero", ["Hero 2", "Hero"]) == "Hero 3",
			"a used suffix is skipped")
	_assert(CD.unique_display_name("Hero 2", ["Hero"]) == "Hero 2",
			"a suffixed base is free when its own name is not taken")
	_assert(CD.unique_display_name("Hero", ["Hero", "Hero 3"]) == "Hero 2",
			"a free lower suffix is reused")

	var roster: Array = []
	for i in range(5):
		roster.append(CD.unique_display_name("Hero", roster))
	_assert(roster == ["Hero", "Hero 2", "Hero 3", "Hero 4", "Hero 5"],
			"five default creations produce five unique names")

	print("Character name law: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _assert(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		push_error("FAIL: %s" % msg)
		print("FAIL: %s" % msg)
