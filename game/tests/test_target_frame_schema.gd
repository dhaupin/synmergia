## test_target_frame_schema - the target frame must read the target's schema,
## not guess one from a bitflag.
##
## `TargetInfo` has carried `schema_id` all along. The frame threw it away and
## ran a hardcoded match on `entity_type` (PLAYER -> player, NPC -> npc,
## anything else -> enemy), so an ankh, a loot bag, a dwelling or a gateway was
## rendered as an ENEMY: a health bar at a default 100/100, an "HP: 100 / 100"
## readout, a tooltip carrying health, and a screen reader announcing a
## percentage of health for a thing that has none.
##
## The authored data was already right and unread: `target_ankh.tres`,
## `target_loot.tres` and `target_dwelling.tres` each author
## `show_health = false`, and `target_schema.gd` documents the field as "Show
## health bar in tooltip". Nothing in `game/` read it.
##
## This gate:
##   1. a payload's own `schema_id` wins;
##   2. a payload without one resolves through TargetingManager's own
##      entity_type -> schema map, so the UI holds no second copy of that map;
##   3. `show_health = false` hides the bar and the HP readout and removes
##      health from the tooltip, while `true` keeps them;
##   4. every shipped target record behaves on a real frame the way its own
##      `.tres` says -- with a floor, so a sweep that loads nothing cannot read
##      as green.
##
## The negative control is the frame as it shipped: with the hardcoded match,
## an ankh payload resolves to "enemy", `_show_health` stays true and the bar
## stays visible.
##
## Run headless (the runner takes the name without `.gd`):
##
##   sh ./scripts/godot_test_runner.sh test_target_frame_schema -j 1
##
## Exit 0 = every leg holds.
extends SceneTree

const FRAME_PATH := "res://ui/components/target_frame.gd"
const TARGET_DIR := "res://data/targets"

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	# MUST be awaited: _run() suspends on process_frame, and calling a coroutine
	# without await lets _initialize run on to the summary and quit while the
	# gate is two legs old -- which reads as a PASS with a zero failure count.
	# The first cut of this file did exactly that, and the floor below is what
	# caught it.
	await _run()
	# A run that instantiates nothing must not read as green.
	_assert(_pass + _fail >= 20, "the whole gate ran (%d legs)" % (_pass + _fail))
	print("")
	print("TargetFrameSchema: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)


func _assert(cond: bool, label: String) -> void:
	if cond:
		_pass += 1
		print("  PASS " + label)
	else:
		_fail += 1
		print("  FAIL " + label)


func _run() -> void:
	var tm := root.get_node_or_null("TargetingManager")
	_assert(tm != null, "TargetingManager is present (the frame asks it, it does not keep a copy)")
	if tm == null:
		return

	var script = load(FRAME_PATH)
	_assert(script != null, "the target frame script loads")
	if script == null:
		return
	var frame: Node = script.new()
	root.add_child(frame)
	await process_frame
	_assert(frame.has_method("set_target"), "a real frame is in the tree")

	# 1. The payload's own schema id wins.
	frame.set_target({
		"id": "ankh_probe", "name": "Bound Ankh", "schema_id": "ankh",
		"health": 50, "max_health": 50,
	})
	_assert(String(frame._target_schema_id) == "ankh",
			"a payload's schema_id wins (ankh, not the enemy default)")
	_assert(frame._show_health == false, "ankh authors show_health = false, and the frame reads it")
	_assert(frame._hp_bar != null and not frame._hp_bar.visible, "the health bar is hidden for an ankh")
	_assert(frame._hp_label == null or not frame._hp_label.visible, "the HP readout is hidden too")
	var ankh_tip: Dictionary = frame._target_tooltip_data()
	_assert(not ankh_tip.has("health") and not ankh_tip.has("max_health"),
			"the tooltip carries no health for an ankh")
	_assert(String(frame.get("accessibility_name")).find("percent health") < 0,
			"the spoken label does not announce a health percentage for an ankh")

	# 2. An enemy keeps every readout.
	frame.set_target({
		"id": "enemy_probe", "name": "Thistle Boar", "schema_id": "enemy",
		"health": 30, "max_health": 60,
	})
	_assert(frame._show_health == true, "an enemy authors show_health = true")
	_assert(frame._hp_bar.visible, "an enemy keeps its health bar")
	_assert(frame._hp_label != null and frame._hp_label.visible, "an enemy keeps its HP readout")
	var enemy_tip: Dictionary = frame._target_tooltip_data()
	_assert(int(enemy_tip.get("health", -1)) == 30 and int(enemy_tip.get("max_health", -1)) == 60,
			"an enemy's tooltip carries its real health")
	_assert(String(frame.get("accessibility_name")).find("percent health") >= 0,
			"the spoken label still announces an enemy's health")

	# 3. No schema id on the payload: ask the manager, do not guess "enemy".
	var loot_path := TARGET_DIR + "/target_loot.tres"
	var loot = load(loot_path)
	_assert(loot != null, "the loot target record loads")
	if loot != null:
		frame.set_target({"id": "loot_probe", "name": "Satchel", "entity_type": int(loot.entity_type)})
		_assert(String(frame._target_schema_id) == String(loot.id),
				"a payload with only an entity_type resolves through the manager (%s)" % String(loot.id))
		_assert(frame._show_health == bool(loot.show_health),
				"and it takes the record's own show_health value")

	# 4. Every shipped target record behaves the way it authors.
	var dir := DirAccess.open(TARGET_DIR)
	_assert(dir != null, "the target record directory opens")
	if dir == null:
		return
	var checked := 0
	var hidden := 0
	var mismatched: Array = []
	for file_name in dir.get_files():
		if not file_name.ends_with(".tres"):
			continue
		var record = load(TARGET_DIR + "/" + file_name)
		if record == null or String(record.id) == "":
			continue
		checked += 1
		frame.set_target({"id": "sweep_" + String(record.id), "name": String(record.display_name),
				"schema_id": String(record.id)})
		if not bool(record.show_health):
			hidden += 1
		if frame._show_health != bool(record.show_health):
			mismatched.append("%s (record %s, frame %s)" % [file_name,
					str(record.show_health), str(frame._show_health)])
	_assert(checked >= 6, "every shipped target record was walked (%d records)" % checked)
	_assert(hidden >= 3, "at least three records author show_health = false (%d)" % hidden)
	_assert(mismatched.is_empty(),
			"every target record's show_health is honoured" + ("" if mismatched.is_empty()
					else ": " + ", ".join(mismatched)))

	frame.clear_target()
	_assert(frame._show_health == true, "clearing a target restores the default")
