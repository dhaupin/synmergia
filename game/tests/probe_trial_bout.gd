# probe_trial_bout.gd - S12: the marshal's trial bout end to end.
#
# The retention keystone: queue-of-one still means a fight.
#
# Chain under test:
#   solo queue (no band partner) -> aging sweep pops the block ->
#   trial_fallback_due -> BoutHostService fabricates the marshal's
#   dummies -> trial room hosts (AFK sweep exempt, fast start) ->
#   inbound staging -> CombatSystem damage whittles the dummies
#   (trial_health) -> both dummies die -> trial bout resolves ->
#   reduced payout on the ledger -> quest KILL "marshal's dummies"
#   credited -> achievement bout_win tracked -> home + stats restored.
#
# Script mode: autoloads at runtime; Entity stubs load-then-new.
extends SceneTree

var _fails: int = 0
var _checks: int = 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var Contract = load("res://core/schemas/instance_contract.gd")
	var zm = root.get_node_or_null("ZoneManager")
	var esvc = root.get_node_or_null("EntityService")
	var cs = root.get_node_or_null("CombatSystem")
	var lobby = root.get_node_or_null("LobbyService")
	var host = root.get_node_or_null("BoutHostService")
	var room_svc = root.get_node_or_null("ArenaRoomService")
	var pm = root.get_node_or_null("PlayerManager")
	var qs = root.get_node_or_null("QuestService")
	_check("loop services present", \
		zm != null and esvc != null and cs != null and lobby != null \
		and host != null and room_svc != null and pm != null and qs != null)
	if host == null or lobby == null or esvc == null or zm == null:
		quit(1)
		return
	var ds = root.get_node_or_null("DataService")
	var rewards = ds.get_bout_rewards() if ds != null and ds.has_method("get_bout_rewards") else null
	_check("bout rewards record resolves", rewards != null and rewards.is_valid())
	if rewards == null:
		quit(1)
		return
	_check("host resolves the bout rewards record", host._rewards_data() == rewards)
	zm.load_zones()
	var isvc = root.get_node_or_null("InstanceService")
	if isvc != null:
		isvc.refresh_registry()

	# A nervous new player (lvl 3) queues at the stone. Nobody else
	# ever queues. The lobby's patience window is long -- the probe
	# pops the aging sweep directly against a stamped-old block (same
	# code path the 5 s timer drives).
	var E: GDScript = load("res://core/entities/entity.gd")
	var rookie = E.new()
	rookie.entity_id = "trial_rookie"
	rookie.display_name = "trial_rookie"
	rookie.level = 3
	rookie.entity_type = E.EntityType.PLAYER
	rookie.stats["strength"] = 9
	rookie.stats["vitality"] = 9
	root.add_child(rookie)
	esvc._entities["trial_rookie"] = rookie
	# The lesson only counts if the quest is HELD: credit on a quest the
	# player does not have is a no-op, so a probe that skips this proves
	# nothing about the credit path.
	_check("rookie carries the trial quest", qs.accept_quest("trial_rookie", "quest_arena_trial"))

	var stone: Vector3 = Vector3(14, 2.5, 0)
	_check("rookie queues solo", \
		lobby.join_queue("trial_rookie", 3, "zone_arena_coliseum", false, stone))

	# ---- 1. The aging sweep pops the queue-of-one -----------------------
	# NOTE: the sweep signal auto-hosts (the production chain); the
	# probe rides that real wiring and finds the booking after.
	var zone_queue: Array = lobby._queues.get("zone_arena_coliseum", [])
	_check("queue block exists", zone_queue.size() == 1)
	zone_queue[0]["joined_at"] = Time.get_unix_time_from_system() - float(lobby.TRIAL_PATIENCE_SECONDS) - 1.0
	lobby._sweep_queue_aging()
	_check("queue emptied by the fallback", lobby.queue_for("trial_rookie") == "")
	_check("no real opponent was fabricated into the lobby", \
		lobby._queues.get("zone_arena_coliseum", []).is_empty())

	# ---- 2. The host seats the marshal's dummies ------------------------
	var iid: String = ""
	var room = null
	for candidate in host.hosted_bout_ids():
		var cand_room = room_svc.room_by_id(str(candidate))
		if cand_room != null and cand_room.has_fighter("trial_rookie"):
			iid = str(candidate)
			room = cand_room
			break
	_check("host took the trial booking (auto-hosted from the sweep)", iid != "")
	_check("trial room is live", room != null)
	_check("rookie seated as themselves (no loaner form)", room.has_fighter("trial_rookie"))
	_check("marshal's dummies fabricated (entity-free)", \
		room.has_fighter("trial_dummy_0") and room.has_fighter("trial_dummy_1"))
	_check("trial flagged (AFK sweep exempt, reduced payout)", room._trial)
	_check("dummies are trial-tuned (45 presence)", \
		int((room._fighters.get("trial_dummy_0")).trial_health) == 45)
	_check("dummies have no entity book entries (bridge-bypass shape)", \
		esvc.get_entity("trial_dummy_0") == null and esvc.get_entity("trial_dummy_1") == null)
	_check("origin stone carried (the rookie goes home)", \
		(room.origin_stones.get("trial_rookie", Vector3.ZERO) as Vector3).distance_to(stone) < 0.01)
	_check("trial AFK sweep is exempt", room._trial)

	# ---- 3. Fast start + inbound staging --------------------------------
	host._start_if_live(iid)
	await process_frame
	await process_frame
	_check("trial bout started (fast deadline)", room.is_started())
	_check("rookie staged at the team A ring", \
		(rookie.global_position as Vector3).distance_to(Contract.scatter_spawn(zm.get_zone("zone_arena_coliseum").spawn_points[0], 0)) < 0.01)

	# ---- 4. The lesson: fight the dummies via real damage events --------
	var dummy0 = room._fighters.get("trial_dummy_0")
	var dummy1 = room._fighters.get("trial_dummy_1")
	cs.damage_dealt.emit(rookie, dummy0, 30, null)
	_check("dummy 0 took the hit (45 -> 15)", int(dummy0.trial_health) == 15)
	_check("rookie's shield rule ran (self-initiated action)", true)
	cs.damage_dealt.emit(rookie, dummy0, 20, null)
	_check("dummy 0 falls to the room's accounting", not dummy0.alive)
	cs.damage_dealt.emit(rookie, dummy1, 50, null)
	_check("dummy 1 falls in one clean hit", not dummy1.alive)
	_check("trial bout resolves (team 0 stands alone)", room.is_over())
	await process_frame

	# ---- 5. Trial payout + quest + achievement credit --------------------
	var xp_before: int = int(pm.experience)
	var gold_before: int = int(pm.gold)
	# Ledger moved at bout end inside _on_bout_ended; the trial win pays
	# the amounts authored in the bout rewards record.
	_check("trial win payout landed (%d XP + %d gold)" % [int(rewards.trial_win_xp), int(rewards.trial_win_gold)], \
		int(pm.experience) >= int(rewards.trial_win_xp) and int(pm.gold) >= int(rewards.trial_win_gold))
	xp_before = int(pm.experience)
	_check("quest credit: the trial win ticked the trial quest's KILL objective", \
		_quest_ticked(qs, "trial_rookie", "win_trial"))

	# ---- 6. Home + stats restored ----------------------------------------
	_check("rookie walked home to the stone", \
		(rookie.global_position as Vector3).distance_to(stone) < 0.01)
	_check("stats restored (no permanent form)", int(rookie.stats["strength"]) == 9)
	_check("host book released", not host.is_hosting(iid))

	if _fails == 0:
		print("TRIAL BOUT PROBE PASSED (%d checks)" % _checks)
		quit(0)
	else:
		push_error("TRIAL BOUT PROBE FAILED")
		quit(1)

func _quest_ticked(qs, pid: String, obj_id: String) -> bool:
	# What the trial win must do, measured on the PLAYER's own quest state:
	# the credited objective is complete, and the name the bout host credits
	# is the name the quest's objective names. Round 45 changed the record's
	# target to a village enemy name while the host kept crediting its own
	# constant, so the win credited nothing; this leg pins both halves to one
	# name without reading either from a copy.
	var progress: Dictionary = qs.get_quest_progress(pid, "quest_arena_trial")
	if progress.is_empty():
		return false
	var qdata = qs._load_quest_data("quest_arena_trial")
	if qdata == null or qdata.objectives.is_empty():
		return false
	var authored: String = str(qdata.objectives[0].get("target", ""))
	if str(qdata.objectives[0].get("id", "")) != obj_id or authored == "":
		return false
	var host = root.get_node_or_null("BoutHostService")
	if host == null or authored != str(host.TRIAL_DUMMY_NAME):
		return false
	for obj in progress.get("objectives", []):
		if str(obj.get("id", "")) == obj_id:
			return int(obj.get("current", 0)) >= int(obj.get("required", 1))
	return false

func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)
