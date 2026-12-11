## test_village_offers.gd - a village NPC who offers work is a person you can
## talk to, who can pay, and whose target is a body that exists.
##
## Round 45 authored the Warden Trainer's and the General Merchant's first
## quests. The law that makes a quest an MVP surface is not "a .tres exists":
## the giver is a mounted body, the giver has a dialogue to open, the turn-in is
## the same person, every KILL target is an authored enemy display_name, the
## icon resolves, and the purse is positive. Each leg fails BY NAME.
##
##   cd game && godot --headless --path . --script res://tests/test_village_offers.gd
##
## Exit 0 = every village offer holds every leg.
extends SceneTree

const VILLAGE_NPCS: Array[String] = [
	"npc_village_elder",
	"npc_merchant_general",
	"npc_skill_academy_village",
	"npc_blacksmith_village",
	"npc_herbalist_village",
	"npc_banker_village",
	"npc_tidewright_fenwick",
]
const WANTED: Array[String] = [
	"quest_drill_yard",
	"quest_market_ledger",
	# Round 52's chain: the herbalist's two-step mooncap thread.
	"quest_mooncap_beds",
	"quest_rooted_beds",
]

var _pass: int = 0
var _fail: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS: %s %s" % [label, detail])
	else:
		_fail += 1
		print("  FAIL: %s %s" % [label, detail])


func _run() -> void:
	await process_frame
	var ds = root.get_node_or_null("DataService")
	_ok("DataService present", ds != null)
	if ds == null:
		print("Village offers: %d passed, %d failed" % [_pass, _fail])
		quit(1)
		return
	var enemy_names: Dictionary = {}
	for f in DirAccess.get_files_at("res://data/enemies"):
		if not str(f).ends_with(".tres"):
			continue
		var ed = load("res://data/enemies/%s" % str(f))
		if ed != null and "display_name" in ed:
			enemy_names[str(ed.display_name)] = true
	# The marshal's trial dummies are FABRICATED at bout time and are
	# entity-free, so no data/enemies record names them. The name lives on
	# the bout host as its own constant; read it from there instead of typing
	# a second copy (the naming lint pins the same anomaly). Round 45 changed
	# the quest to a real enemy name to satisfy this sweep, which silently
	# broke the credit: the host still credits its own constant.
	var bout_host = root.get_node_or_null("BoutHostService")
	if bout_host != null and "TRIAL_DUMMY_NAME" in bout_host:
		enemy_names[str(bout_host.TRIAL_DUMMY_NAME)] = true
	_ok("the bout host names its fabricated trial dummies",
		bout_host != null and "TRIAL_DUMMY_NAME" in bout_host,
		"(%s)" % ("missing" if bout_host == null else "ok"))
	var dialogue_npcs: Dictionary = {}
	for f in DirAccess.get_files_at("res://data/dialogues"):
		if not str(f).ends_with(".tres"):
			continue
		var dd = load("res://data/dialogues/%s" % str(f))
		if dd != null and "npc_id" in dd:
			dialogue_npcs[str(dd.npc_id)] = true
	_ok("the enemy catalog yields display names", enemy_names.size() > 0,
		"(%d names)" % enemy_names.size())
	_ok("the dialogue catalog yields npc ids", dialogue_npcs.size() > 0,
		"(%d ids)" % dialogue_npcs.size())

	var found: Array = []
	for f in DirAccess.get_files_at("res://data/quests"):
		if not str(f).ends_with(".tres"):
			continue
		var q = load("res://data/quests/%s" % str(f))
		if q == null:
			continue
		var giver := str(q.giver_npc_id)
		if not giver in VILLAGE_NPCS:
			continue
		found.append(str(q.id))
		var npc = ds.get_npc(giver)
		_ok("%s: the giver resolves" % str(q.id), npc != null, "(%s)" % giver)
		if npc != null:
			_ok("%s: the giver mounts a body" % str(q.id), str(npc.model_id) != "",
				"(%s)" % str(npc.model_id))
			_ok("%s: the giver's body resolves" % str(q.id),
				str(npc.model_id) == "" or ds.get_model(str(npc.model_id)) != null)
		_ok("%s: the giver has a dialogue" % str(q.id), dialogue_npcs.has(giver))
		_ok("%s: the turn-in is the giver" % str(q.id),
			str(q.turn_in_npc_id) == giver, "(%s)" % str(q.turn_in_npc_id))
		var targets_ok: bool = true
		var targets_detail: Array = []
		for obj in q.objectives:
			if int(obj.get("type", 0)) != 0:
				continue
			var want := str(obj.get("target", ""))
			targets_detail.append(want)
			if not enemy_names.has(want):
				targets_ok = false
		_ok("%s: every kill target is an authored enemy" % str(q.id), targets_ok,
			"(%s)" % ", ".join(targets_detail))
		_ok("%s: the icon resolves" % str(q.id),
			str(q.icon_path) == "" or ResourceLoader.exists(str(q.icon_path)),
			"(%s)" % str(q.icon_path))
		# A purse may be gold-only or xp-only (an EXPLORE quest pays what it
		# taught, not coin), and QuestService folds BOTH forms -- the summary
		# exports and the `rewards` rows -- so either one may carry it. What a
		# purse may NOT be is empty.
		_ok("%s: the purse pays something" % str(q.id),
			int(q.gold_reward) + int(q.xp_reward) > 0 or (q.rewards as Array).size() > 0,
			"(gold %d, xp %d, %d reward rows)" % [
				int(q.gold_reward), int(q.xp_reward), (q.rewards as Array).size()])

	# The two round-45 offers must be IN the sweep, or deleting them would pass.
	for wanted in WANTED:
		_ok("%s is offered by a village NPC" % wanted, wanted in found)
	_ok("the village offers at least four quests", found.size() >= 4,
		"(%d: %s)" % [found.size(), ", ".join(found)])

	print("Village offers: %d passed, %d failed" % [_pass, _fail])
	quit(0 if _fail == 0 and _pass > 0 else 1)
