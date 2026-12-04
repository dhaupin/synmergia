## test_world_state - the first co-located gate for WorldState.
##
## The primitive had only probes touching it, and both of the laws below were
## written down in prose and proven nowhere:
##
##   1. ERASE IS A DELTA. Clearing a key does not remove the row; it replaces
##      the value with {"cleared": true} that names the hand that cleared it,
##      and stays listed. A later set overwrites the tombstone, so a
##      re-harvestable node comes back to life.
##   2. "/" IS THE SEPARATOR, NOT A REJECTION. "harvest" and "harvest/iron_1"
##      are different paths and neither clobbers the other. The header used to
##      claim "/" was sanitized away while SAFE_CHARS keeps it; these legs
##      encode the real law so the doc cannot drift back.
##
## Break-first was proven for (1) by neutering the tombstone write in
## erase_world_state: legs 2 and 3 fail ("FAIL and it says cleared", "FAIL and
## the CLEARER is the hand on record") and pass again once restored.
extends SceneTree

const WorldState = preload("res://core/frame/srv/world_state.gd")

const WORLD := "verdance"
const OTHER_WORLD := "cinder"

## Every leg this suite intends to run. The count is pinned because Godot turns
## a runtime error inside a function into a silent early return: a suite can run
## half its legs and still exit 0 (test_action_slots learned this the hard way).
const EXPECTED_LEGS := 33

var _state: WorldState = null
var _pass := 0
var _fail := 0


func _initialize() -> void:
	print("=== WORLD STATE ===")
	_state = WorldState.new()
	_test_erase_is_a_delta()
	_test_revival()
	_test_refusals()
	_test_sanitize()
	_test_nesting()
	_test_isolation()
	_test_summary()
	_finish()


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s  %s" % [label, detail])
	else:
		_fail += 1
		push_error("  FAIL  %s  %s" % [label, detail])
		print("  FAIL  %s  %s" % [label, detail])


## --- 1. erase is a delta ---------------------------------------------------

func _test_erase_is_a_delta() -> void:
	print("--- erase is a delta, not a deletion ---")
	_state.set_world_state(WORLD, "harvest", {"yield": 3}, "ranger_7", 100.0)
	_ok("a set lands", not _state.get_world_state(WORLD, "harvest").is_empty())
	_state.erase_world_state(WORLD, "harvest", "ranger_9", 104.0)

	var cleared := _state.get_world_state(WORLD, "harvest")
	_ok("the key is still listed after the erase",
		_state.world_state_keys(WORLD).has("harvest"), str(_state.world_state_keys(WORLD)))
	_ok("the record says cleared", bool(cleared.get("payload", {}).get("cleared", false)),
		str(cleared.get("payload", {})))
	_ok("the CLEARER is the hand on record", String(cleared.get("actor", "")) == "ranger_9",
		String(cleared.get("actor", "")))
	_ok("the cleared epoch is the clear's, not the set's",
		absf(float(cleared.get("epoch", 0.0)) - 104.0) < 0.001, str(cleared.get("epoch", 0.0)))
	_ok("the live payload is gone with it", not cleared.get("payload", {}).has("yield"),
		str(cleared.get("payload", {})))


func _test_revival() -> void:
	print("--- a later set revives a cleared key ---")
	_state.erase_world_state(WORLD, "gate_north", "warden", 105.0)
	_state.set_world_state(WORLD, "gate_north", {"open": true}, "player_1", 106.0)
	var back := _state.get_world_state(WORLD, "gate_north")
	_ok("the tombstone is overwritten",
		not bool(back.get("payload", {}).get("cleared", false)), str(back.get("payload", {})))
	_ok("the reviving payload is the value", bool(back.get("payload", {}).get("open", false)))
	_ok("the reviving hand is the actor", String(back.get("actor", "")) == "player_1")
	_ok("the key is listed once", _count_key(WORLD, "gate_north") == 1,
		str(_count_key(WORLD, "gate_north")))


## --- 2. refusals -----------------------------------------------------------

func _test_refusals() -> void:
	print("--- refusals are by name, never a silent write ---")
	_ok("an empty world refuses", _state.set_world_state("", "k", {"v": 1}, "a") == "")
	_ok("an empty key refuses", _state.set_world_state(WORLD, "", {"v": 1}, "a") == "")
	_ok("an empty payload refuses",
		_state.set_world_state(WORLD, "k", {}, "a") == "")
	_ok("an empty erase key refuses", _state.erase_world_state(WORLD, "", "a") == "")
	_ok("a refused write left nothing behind", _state.world_state_keys("").is_empty(),
		str(_state.world_state_keys("")))
	_ok("an unknown world has no keys", _state.world_state_keys("nowhere").is_empty())
	_ok("an unknown key reads {}", _state.get_world_state(WORLD, "never_set").is_empty())
	_ok("an unknown summary reads {}", _state.world_summary("nowhere").is_empty())


## --- 3. sanitize -----------------------------------------------------------

func _test_sanitize() -> void:
	print("--- the safe alphabet keeps the separator and drops the rest ---")
	_ok("/ is kept (it is the separator, not a rejection)",
		WorldState.safe_key("harvest/iron_1") == "harvest/iron_1",
		WorldState.safe_key("harvest/iron_1"))
	_ok("an at-sign is stripped", WorldState.safe_key("iron@1") == "iron1",
		WorldState.safe_key("iron@1"))
	_ok("a space is stripped", WorldState.safe_key("iron 1") == "iron1")
	_ok("the set returns the sanitized key",
		_state.set_world_state(WORLD, "ore@2", {"v": 1}, "a") == "ore2",
		_state.set_world_state(WORLD, "ore@3", {"v": 1}, "a"))


## --- 4. "/" nesting --------------------------------------------------------

func _test_nesting() -> void:
	print("--- a parent key and a child key coexist ---")
	_state.set_world_state(WORLD, "harvest", {"total": 2}, "a", 200.0)
	_state.set_world_state(WORLD, "harvest/iron_1", {"node": 1}, "b", 201.0)
	var parent := _state.get_world_state(WORLD, "harvest")
	var child := _state.get_world_state(WORLD, "harvest/iron_1")
	_ok("the parent keeps its own payload", int(parent.get("payload", {}).get("total", -1)) == 2,
		str(parent.get("payload", {})))
	_ok("the child is a different path", int(child.get("payload", {}).get("node", -1)) == 1,
		str(child.get("payload", {})))
	_ok("both are listed", _state.world_state_keys(WORLD).has("harvest")
		and _state.world_state_keys(WORLD).has("harvest/iron_1"),
		str(_state.world_state_keys(WORLD)))
	_state.erase_world_state(WORLD, "harvest/iron_1", "c", 202.0)
	_ok("clearing the child leaves the parent live",
		int(_state.get_world_state(WORLD, "harvest").get("payload", {}).get("total", -1)) == 2)
	_ok("and the child is a tombstone, not a hole",
		bool(_state.get_world_state(WORLD, "harvest/iron_1")
			.get("payload", {}).get("cleared", false)))


## --- 5. worlds -------------------------------------------------------------

func _test_isolation() -> void:
	print("--- one world's state is not another's ---")
	_state.set_world_state(OTHER_WORLD, "harvest", {"total": 99}, "z", 300.0)
	_ok("the other world reads its own value",
		int(_state.get_world_state(OTHER_WORLD, "harvest").get("payload", {}).get("total", -1)) == 99)
	_ok("and the first world is untouched",
		int(_state.get_world_state(WORLD, "harvest").get("payload", {}).get("total", -1)) == 2)


## --- 6. summary ------------------------------------------------------------

func _test_summary() -> void:
	print("--- the registry mirror is not a state delta ---")
	var before := _state.world_state_keys(WORLD).size()
	_ok("a summary stamps", _state.stamp_world_summary(WORLD, {"seed": 42, "tiles": 9}))
	_ok("it reads back", int(_state.world_summary(WORLD).get("seed", -1)) == 42,
		str(_state.world_summary(WORLD)))
	_ok("an empty summary refuses", not _state.stamp_world_summary(WORLD, {}))
	_ok("it is not listed as a state key",
		_state.world_state_keys(WORLD).size() == before,
		"%d -> %d" % [before, _state.world_state_keys(WORLD).size()])


func _count_key(world_id: String, key: String) -> int:
	var n := 0
	for k in _state.world_state_keys(world_id):
		if String(k) == key:
			n += 1
	return n


func _finish() -> void:
	var ran := _pass + _fail
	_ok("every intended leg ran", ran == EXPECTED_LEGS,
		"%d of %d -- a runtime error silently skips the rest, so the count is the gate"
			% [ran, EXPECTED_LEGS])
	print("=== WORLD STATE SUMMARY: %d passed, %d failed ===" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
