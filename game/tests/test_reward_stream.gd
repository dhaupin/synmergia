## test_reward_stream.gd - ONE reward chain, and a seeded run replays.
##
## The measured open item (labs/mvp-status.md): "The slice's own purse is not
## deterministic (1173 vs 1425 gold before a given beat, two runs the same day),
## because the loot rolls are live." The cause was two owners of the same roll:
## `KillRewards` used the global `randi_range` (seeded by nothing) and every
## `LootTable.roll_drop(null)` built its own `RandomNumberGenerator` and called
## `randomize()`. So no run could be repeated, and no purse could be quoted.
##
## The fix is one owner: `LootService.reward_rng(scope)` derives a scoped,
## replayable stream from a CosmicRng chain, every reward roll asks it, and
## `use_deterministic_rewards(seed)` fixes the chain so a slice can quote a
## purse. A live session never calls the seed door: the chain is stirred at
## boot, so real play stays unpredictable.
##
## LEGS:
##   1. REPLAY   -- the same seed pays the same numbers twice, on the real chain.
##   2. SEED     -- a different seed pays different numbers (the seed is used).
##   3. TABLE    -- a real loot table rolled through the stream replays exactly
##                  (items AND currency, which is the money half of a purse).
##   4. COUNTER  -- the seed door resets the roll counter and each roll moves it.
##   5. SOURCE   -- the kill roll and the drop roll both pass through the stream,
##                  and the slice seeds it and prints its purse.
##
##   bash scripts/godot_test_runner.sh test_reward_stream
##
## Exit 0 = every check holds.
extends SceneTree

const LOOT_SERVICE := "res://core/services/loot_service.gd"
const KILL_REWARDS := "res://core/services/kill_rewards.gd"
const LOOT_DROP := "res://core/combat/loot_drop.gd"
const SLICE := "res://tests/play_vertical_slice.gd"
const TABLE_PATH := "res://data/loot_tables/loot_wolf.tres"
const ROLLS: int = 12
const MIN_CHECKS: int = 10

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	# NOT preloaded: a service script reads the GameLog autoload, which does not
	# resolve at parse time in script mode. The service is mounted here.
	var svc := root.get_node_or_null(NodePath("LootService"))
	_check(svc != null, "the mounted LootService owns the reward chain")
	if svc == null:
		_finish()
		return
	_leg_replay(svc)
	_leg_seed_changes_it(svc)
	_leg_table_replay(svc)
	_leg_counter(svc)
	_leg_source()
	_finish()


func _finish() -> void:
	print("REWARD_STREAM: %d passed, %d failed" % [_pass, _fail])
	if _pass < MIN_CHECKS and _fail == 0:
		print("FAIL: only %d checks ran, the gate needs at least %d (a leg died silently)"
			% [_pass, MIN_CHECKS])
		quit(2)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % what)
	else:
		_fail += 1
		print("FAIL: %s" % what)


## The numbers a run draws, in order, for two scopes that matter to a purse.
func _rolls(svc: Node, seed_value: int) -> String:
	svc.use_deterministic_rewards(seed_value)
	var out: PackedStringArray = PackedStringArray()
	for i in range(ROLLS):
		out.append(str(svc.reward_rng("kill_gold").randi_range(0, 1000)))
		out.append(str(svc.reward_rng("loot_drop/loot_wolf").randi_range(0, 1000)))
	return "|".join(out)


## 1. The seed is the whole claim: same seed, same rolls, twice.
func _leg_replay(svc: Node) -> void:
	var first := _rolls(svc, 7)
	var second := _rolls(svc, 7)
	_check(first == second, "the same seed pays the same %d numbers twice" % (ROLLS * 2))
	_check(first.split("|").size() == ROLLS * 2,
		"both scopes really rolled (got %d numbers)" % first.split("|").size())
	# Two scopes must not share a sequence, or every kill after the first roll
	# would pay the same gold as the loot beside it.
	var kill_only: PackedStringArray = PackedStringArray()
	var loot_only: PackedStringArray = PackedStringArray()
	svc.use_deterministic_rewards(11)
	for i in range(ROLLS):
		kill_only.append(str(svc.reward_rng("kill_gold").randi_range(0, 1000)))
		loot_only.append(str(svc.reward_rng("loot/x").randi_range(0, 1000)))
	_check("|".join(kill_only) != "|".join(loot_only),
		"two scopes never share a sequence")


## 2. A different seed is a different run.
func _leg_seed_changes_it(svc: Node) -> void:
	_check(_rolls(svc, 7) != _rolls(svc, 8), "a different seed pays different numbers")


## 3. A real table rolled through the stream replays exactly -- items AND money.
func _leg_table_replay(svc: Node) -> void:
	var table = load(TABLE_PATH)
	_check(table != null, "the wolf loot table resolves")
	if table == null:
		return
	var same: bool = _table_rolls(svc, table, 3) == _table_rolls(svc, table, 3)
	_check(same, "a real loot table rolled on the stream replays: items and currency")
	var a := _table_rolls(svc, table, 19)
	var b := _table_rolls(svc, table, 91)
	_check(a != b, "the table roll really consumes the seed (two seeds, two setts)")


func _table_rolls(svc: Node, table, seed_value: int) -> Array:
	svc.use_deterministic_rewards(seed_value)
	var out: Array = []
	for i in range(3):
		var roll: Dictionary = table.roll_drop(svc.reward_rng("loot_drop/loot_wolf"))
		out.append("%s|%s" % [str(roll.get("items", [])), str(roll.get("currency", {}))])
	return out


## 4. The receipt a purse claim rests on: which roll of the run this is.
func _leg_counter(svc: Node) -> void:
	svc.use_deterministic_rewards(5)
	_check(int(svc.reward_roll_count()) == 0, "the seed door resets the roll counter")
	svc.reward_rng("kill_gold")
	svc.reward_rng("loot/a")
	_check(int(svc.reward_roll_count()) == 2, "each roll moves the counter (%d)"
		% int(svc.reward_roll_count()))


## 5. Every roll on the reward path asks the one chain, and the slice seeds it.
func _leg_source() -> void:
	var kr := FileAccess.get_file_as_string(KILL_REWARDS)
	_check(kr.find("_reward_stream(\"kill_gold\")") != -1,
		"the kill-money roll asks the reward stream")
	_check(kr.find("gold = gold_rng.randi_range") != -1,
		"the gold is rolled ON the stream, not on the global RNG")
	var ld := FileAccess.get_file_as_string(LOOT_DROP)
	_check(ld.find("table.roll_drop(reward_rng, drop_mult)") != -1,
		"the drop path hands its roll to the stream")
	_check(ld.find("roll_drop(null, drop_mult)") == -1, "no drop path seeds itself any more")
	var ls := FileAccess.get_file_as_string(LOOT_SERVICE)
	_check(ls.find("func reward_rng") != -1 and ls.find("func use_deterministic_rewards") != -1,
		"the service exposes the chain and the seed door")
	_check(ls.find("CosmicRngScript.new()") != -1 and ls.find("CosmicRngScript.new(true)") != -1,
		"a live chain is stirred at boot; only the seed door freezes it")
	var sl := FileAccess.get_file_as_string(SLICE)
	_check(sl.find("use_deterministic_rewards(") != -1 and sl.find("[purse]") != -1,
		"the slice seeds the chain and prints its purse")
