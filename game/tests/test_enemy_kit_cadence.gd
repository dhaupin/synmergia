## test_enemy_kit_cadence.gd - one monster attack is ONE hit, at the authored
## pace, for the authored money.
##
## Round 70 reported "a wolf's first blow lands for 28 in 0.75 s against an
## authored band of 11-17, and 4 blows arrive in 3.0 s", and read it as the kit
## skill AND the plain swing both landing for one swing. This receipt measures
## that claim instead of assuming it:
##
##   1. ONE HIT: twenty forced bites on one target produce exactly twenty
##      damage events -- one per attack, never two. `_perform_attack` returns
##      after a landed kit cast, so the swing below it cannot also land.
##
##   2. WHERE 28 COMES FROM: `Skill.calculate_damage` adds the caster's own
##      `get_attack_power()` (the body band roll) to the skill's authored
##      value. A wolf's bite authors 16 and the wolf rolls 11-17, so one bite
##      is worth 27-33 before mitigation. That is ONE hit carrying the authored
##      value PLUS the body band, not two hits. The door's own
##      `damage_dealt` is read here, because the delivered event is the number
##      AFTER armor -- two different numbers, both stated.
##
##   3. THE FALLBACK: with the bite held on cooldown the plain swing lands the
##      body band alone (11-17 before mitigation), so the kit is a real bonus
##      and not a second copy of the swing.
##
##   4. CADENCE: the brain's clock is `attack_cooldown / cadence`, and
##      `configure_from_data` sets `attack_cooldown = 1.0 / attack_speed`.
##      Stepping the real `_update_combat` for 4 s at an authored 1.0
##      attacks/sec must deliver 5 attacks, about one second apart.
##
##   5. ONE CAST PER ATTACK even with two ready kits: a two-kit body
##      (gull_nestmaw authors bite + cleave) emits exactly one
##      `skill_executed` per attack.
##
##   6. THE REACH LEDGER: a kit whose authored range is shorter than its
##      template's `attack_range` can never fire at the distance the brain
##      stops at (`_update_combat` enters COMBAT at `attack_range`, and
##      `_cast_ready_skill` refuses a target beyond the skill's range). Nine
##      shipped rows are in that state today; they are listed here BY NAME so
##      a new dead kit fails this gate instead of shipping silent, and so the
##      day one is fixed the ledger must be updated with it.
##
##   cd game && godot --headless --path . --script res://tests/test_enemy_kit_cadence.gd
##
## Exit 0 = every check observed.
extends SceneTree

var _pass := 0
var _fail := 0

var EnemyScript: GDScript
var EnemyAIScript: GDScript
var DS: Node
var CS: Node
var Hub: Node


func _initialize() -> void:
	await process_frame
	await _run()
	print("EnemyKitCadence: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS: %s %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL: %s %s" % [label, detail])


func _make_enemy(data, at: Vector3, health_override: int = 0) -> Node3D:
	var e: Node3D = EnemyScript.new()
	e.enemy_data = data
	if health_override > 0:
		e.starting_health = health_override
	root.add_child(e)
	e.global_position = at
	return e


## A target with NO mitigation and the SAME level as the biter, so the door's
## `damage_dealt` is the attack's own roll. The shipped dummy carries 25 armor
## on purpose (so a player can see mitigation); this fixture removes it to
## measure the attacker, which is what this gate is about.
func _bare_target() -> Resource:
	var data: Resource = DS.get_enemy("training_dummy").duplicate()
	data.armor = 0
	data.resistance = 0
	data.level = 3
	return data


## The hit table pinned to a plain hit: no miss, dodge, parry, block, crit or
## level-power drift. Fixture only -- every number below is the damage path's.
func _pin_hit_table() -> void:
	var balance := CombatBalanceData.new()
	balance.hit_base = 1.0
	balance.hit_floor = 1.0
	balance.hit_level_penalty_per_level = 0.0
	balance.dodge_base = 0.0
	balance.dodge_per_agility = 0.0
	balance.dodge_level_bonus = 0.0
	balance.dodge_cap = 0.0
	balance.parry_base = 0.0
	balance.parry_per_strength = 0.0
	balance.parry_level_bonus = 0.0
	balance.parry_cap = 0.0
	balance.block_base = 0.0
	balance.block_per_vitality = 0.0
	balance.block_cap = 0.0
	balance.level_power_per_level = 0.0
	CombatMath._balance_cache = balance


func _run() -> void:
	seed(20261212)
	EnemyScript = load("res://entities/enemy.gd")
	EnemyAIScript = load("res://core/ai/enemy_ai.gd")
	DS = root.get_node_or_null("DataService")
	CS = root.get_node_or_null("CombatSystem")
	Hub = root.get_node_or_null("EventHub")
	_ok("Enemy + EnemyAI scripts load", EnemyScript != null and EnemyAIScript != null)
	_ok("DataService, CombatSystem and EventHub present",
		DS != null and CS != null and Hub != null)
	if EnemyScript == null or EnemyAIScript == null or DS == null or CS == null:
		return
	await process_frame
	_pin_hit_table()

	var wolf = DS.get_enemy("wolf")
	var bite_schema = DS.get_skill("monster_bite")
	_ok("the wolf authors monster_bite", wolf != null and bite_schema != null)
	if wolf == null or bite_schema == null:
		return
	var authored: int = int(bite_schema.effects[0].get("value", 0))
	var body_lo: int = int(wolf.attack_damage_min)
	var body_hi: int = int(wolf.attack_damage_max)

	# --- 1. ONE ATTACK IS ONE HIT (through the brain the game really uses).
	var biter: Node3D = _make_enemy(wolf, Vector3.ZERO)
	await process_frame
	var ai: Node = EnemyAIScript.new()
	biter.attach_ai(ai)
	ai.configure_from_data(wolf)
	# Crit is clamped off through the ONE formula (base + axis * rate + delta).
	if biter.stats is Dictionary:
		biter.stats["crit_chance"] = -1.0
	var target: Node3D = _make_enemy(_bare_target(), Vector3(1.5, 0, 0), 900000)
	await process_frame
	ai._target = target

	var hits: Array = []
	Hub.damage_dealt.connect(func(_src, tgt, amount, _school, _crit):
		if tgt == target:
			hits.append(int(amount)))
	ai._load_skills()
	var bite: Skill = null
	for s in ai._skills:
		if str(s.skill_id) == "monster_bite":
			bite = s
	_ok("the wolf's kit materialized", bite != null and ai._skills.size() == 1,
		"(skills %d)" % ai._skills.size())
	if bite == null:
		return

	var per_attack: Array = []
	for i in 20:
		hits.clear()
		bite.remaining_cooldown = 0.0
		ai._perform_attack()
		await process_frame
		per_attack.append(hits.size())
	var doubled: Array = []
	for i in per_attack.size():
		if int(per_attack[i]) != 1:
			doubled.append("attack %d -> %d event(s)" % [i, int(per_attack[i])])
	_ok("twenty forced bites each land exactly ONE hit", doubled.is_empty(),
		"(events per attack: %s)" % str(per_attack.slice(0, 5) + per_attack.slice(-3)))

	# --- 2. THE BITE'S VALUE: authored value + ONE body band roll.
	# The door's own `damage_dealt` is the pre-mitigation number; the event the
	# world hears is the number after armor (stated separately below).
	var door_amounts: Array = []
	var heard: Array = []
	for i in 12:
		hits.clear()
		bite.remaining_cooldown = 0.0
		var verdict: Dictionary = CS.execute_skill(biter, bite, target)
		await process_frame
		door_amounts.append(int(verdict.get("damage_dealt", -1)))
		var got: int = int(hits[0]) if hits.size() > 0 else -1
		heard.append(got)
	var lo: int = authored + body_lo
	var hi: int = authored + body_hi
	var outside: Array = []
	for d in door_amounts:
		var a: int = int(d)
		if a < lo or a > hi:
			outside.append("%d" % a)
	_ok("a bite is worth authored %d + body band %d..%d = %d..%d" % [
		authored, body_lo, body_hi, lo, hi],
		outside.is_empty(),
		"(12 casts: %s; outside: %s)" % [str(door_amounts), ", ".join(outside)])
	var mitigated: Array = []
	for i in heard.size():
		var got2: int = int(heard[i])
		var door: int = int(door_amounts[i])
		if got2 < 1 or got2 > door:
			mitigated.append("%d (door %d)" % [got2, door])
	_ok("the delivered number is the door's number, armour may only lower it",
		mitigated.is_empty(),
		"(delivered %s vs door %s)" % [str(heard), str(door_amounts)])
	# A bite is not the swing wearing a name: it must beat the body band alone.
	var weak: Array = []
	for got3 in heard:
		if int(got3) <= body_hi:
			weak.append("%d" % int(got3))
	_ok("a bite lands above the plain body band (> %d)" % body_hi, weak.is_empty(),
		"(delivered %s)" % str(heard))

	# --- 3. THE FALLBACK SWING CARRIES THE BODY BAND ALONE.
	var swing_hits: Array = []
	for i in 12:
		hits.clear()
		bite.remaining_cooldown = 999.0
		ai._perform_attack()
		await process_frame
		if hits.size() > 0:
			swing_hits.append(int(hits[0]))
	var over: Array = []
	for s in swing_hits:
		if int(s) > body_hi or int(s) < 1:
			over.append("%d" % int(s))
	_ok("a cooling kit falls back to the plain swing (band %d..%d, before armour)" % [
		body_lo, body_hi],
		over.is_empty(),
		"(%d swings: %s)" % [swing_hits.size(), str(swing_hits)])

	# --- 4. CADENCE: the authored pace on the authored clock.
	var pacers: Node3D = _make_enemy(wolf, Vector3(0, 50, 0))
	await process_frame
	var pace_ai: Node = EnemyAIScript.new()
	pacers.attach_ai(pace_ai)
	pace_ai.configure_from_data(wolf)
	if pacers.stats is Dictionary:
		pacers.stats["crit_chance"] = -1.0
	var paced_target: Node3D = _make_enemy(_bare_target(), Vector3(1.5, 50, 0), 900000)
	await process_frame
	pace_ai._target = paced_target
	pace_ai.state = pace_ai.AIState.COMBAT
	var bow: Array = []
	Hub.damage_dealt.connect(func(_src, tgt, amount, _school, _crit):
		if tgt == paced_target and amount > 0:
			bow.append(int(amount)))
	_ok("the pace is the authored attacks per second",
		is_equal_approx(float(pace_ai.attack_cooldown), 1.0 / float(wolf.attack_speed)),
		"(attack_cooldown %.3f s at attack_speed %.2f)" % [
			float(pace_ai.attack_cooldown), float(wolf.attack_speed)])
	var beat: Array = []
	for step in 40:
		var before: int = bow.size()
		pace_ai._update_combat(0.1)
		await process_frame
		if bow.size() > before:
			beat.append(step)
	_ok("4 s at 1.0 attacks/sec delivers 5 attacks", beat.size() == 5,
		"(blows %d at steps %s of 0.1 s)" % [beat.size(), str(beat)])
	var gaps: Array = []
	for i in range(1, beat.size()):
		gaps.append(float(int(beat[i]) - int(beat[i - 1])) * 0.1)
	var gap_ok := true
	for g in gaps:
		if absf(float(g) - 1.0) > 0.2:
			gap_ok = false
	_ok("the gap between attacks is the authored 1.0 s", gap_ok,
		"(gaps %s s; amounts %s)" % [str(gaps), str(bow)])
	# The first blow is the kit cast; every later one (the bite cools for 6 s)
	# must be the plain swing, i.e. never above the body band.
	var late_over: Array = []
	for i in range(1, bow.size()):
		if int(bow[i]) > body_hi:
			late_over.append("%d" % int(bow[i]))
	_ok("the blows after the bite are plain swings, not a second bite",
		late_over.is_empty(), "(later amounts %s)" % str(bow.slice(1)))

	# --- 5. TWO READY KITS, ONE CAST PER ATTACK.
	var two = DS.get_enemy("gull_nestmaw")
	if two == null:
		_ok("the two-kit body exists", false)
	else:
		var twin: Node3D = _make_enemy(two, Vector3(0, 100, 0))
		await process_frame
		var twin_ai: Node = EnemyAIScript.new()
		twin.attach_ai(twin_ai)
		twin_ai.configure_from_data(two)
		var twin_target: Node3D = _make_enemy(_bare_target(), Vector3(1.5, 100, 0), 900000)
		await process_frame
		twin_ai._target = twin_target
		twin_ai._load_skills()
		_ok("the two-kit body materializes both skills", twin_ai._skills.size() == 2,
			"(skills %d)" % twin_ai._skills.size())
		var casts: Array = []
		CS.skill_executed.connect(func(caster_arg, skill_arg, _targets):
			if caster_arg == twin:
				casts.append(str(skill_arg.skill_id)))
		twin_ai._perform_attack()
		await process_frame
		_ok("one attack casts exactly ONE skill even with two ready", casts.size() == 1,
			"(casts %s)" % str(casts))

	# --- 6. THE REACH LEDGER: a kit the brain never stands close enough to use.
	var dead: Array = []
	var templates_dir := DirAccess.open("res://data/enemies")
	if templates_dir != null:
		for f in templates_dir.get_files():
			if not f.ends_with(".tres"):
				continue
			var data = load("res://data/enemies/%s" % f)
			if data == null or not ("skills" in data):
				continue
			for sid in (data.skills as Array):
				var schema = DS.get_skill(str(sid))
				if schema == null:
					continue
				if float(schema.range) < float(data.attack_range):
					dead.append("%s/%s (reach %.1f < stop %.1f)" % [
						str(data.id), str(sid), float(schema.range), float(data.attack_range)])
	var known := [
		"gloamwood_stalker/monster_bite (reach 2.2 < stop 2.5)",
		"gull_nestmaw/monster_bite (reach 2.2 < stop 2.5)",
		"mirage_hound/monster_bite (reach 2.2 < stop 2.5)",
		"mossbound_herald/monster_bite (reach 2.2 < stop 3.5)",
		"sporebound_matriarch/monster_grip (reach 3.0 < stop 4.0)",
		"sporebound_matriarch/monster_slam (reach 3.5 < stop 4.0)",
		"void_lord/monster_howl (reach 8.0 < stop 40.0)",
		"void_lord/monster_slam (reach 3.5 < stop 40.0)",
		"void_lord/monster_void_bolt (reach 12.0 < stop 40.0)",
	]
	var now_sorted := dead.duplicate()
	now_sorted.sort()
	var known_sorted := known.duplicate()
	known_sorted.sort()
	_ok("the unreachable-kit census matches the ledger (no silent new dead kit)",
		now_sorted == known_sorted,
		"(%d rows; now: %s)" % [now_sorted.size(), ", ".join(now_sorted)])
	print("  NOTE: a kit under its template's stop distance cannot fire there.")
	print("        The fix is one law in enemy_ai.gd (stop where the ready attack")
	print("        reaches, not at a single authored distance), or the template's")
	print("        attack_range. Ledger rows: %d." % known.size())

	# Guards the vacuous-pass trap: a script error exits 0 with a small count.
	_ok("all planned legs ran to the end", _pass >= 12, "(%d checks)" % _pass)
