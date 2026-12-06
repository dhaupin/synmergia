## test_first_offer -- a giver a player never speaks to is not a giver.
##
## The village hunt used to be GRANTED at boot (`globe_world.STARTER_QUESTS`),
## which made the elder's offer decorative: the quest was already in the log,
## so `check_quest_availability` answered "Already in progress" to the very
## door the offer used. The boot grant is now only the sky daily (an objective
## bridge that must have a live quest to credit) and the opening state.
##
## Legs:
##   1 FRESH   a fresh hero does NOT hold the hunt, and still holds the daily
##             and the opening state.
##   2 GIVER   the elder's authored offering names the hunt (through the one
##             NPCData door, not a re-scan of `includes`).
##   3 OFFER   the availability door says the hunt can be accepted, and the log
##             is still empty -- an offer is not an acceptance.
##   4 ACCEPT  accepting through the same door the offer uses puts it in the log
##             and the journal reads its own 0/10.
##   5 SECOND  the offer door and the grant agree: nothing else was handed over.
##
## Run:
##   godot --headless --path game --script res://tests/test_first_offer.gd
##
## Exit 0 = every leg passed. Any FAIL line exits 1.
extends "res://tests/support/slice_harness.gd"

const FIRST_QUEST: String = "quest_wolves_hunt"
const DAILY: String = "quest_watch_the_sky"
const OPENING: String = "quest_main_awakening"
const GIVER: String = "npc_village_elder"


func watchdog_seconds() -> float:
	return 90.0


func title() -> String:
	return "FIRST OFFER"


func stages() -> void:
	var pid := str(_player.entity_id)

	# --- 1. FRESH ---------------------------------------------------------
	_enter("fresh")
	var held: Dictionary = _qs.get_player_quests(pid)
	_check("first offer -- a fresh hero does NOT hold the village hunt",
		not held.has(FIRST_QUEST),
		"held=%s" % str(held.keys()))
	_check("first offer -- the daily and the opening state still ride the boot grant",
		held.has(DAILY) and held.has(OPENING),
		"held=%s" % str(held.keys()))

	# --- 2. GIVER ---------------------------------------------------------
	_enter("giver")
	var npc = _ds.get_npc(GIVER) if _ds.has_method("get_npc") else null
	var offer_ids: Array = []
	if npc != null and npc.has_method("get_quest_offer_ids"):
		offer_ids = npc.get_quest_offer_ids()
	_check("first offer -- the giver's authored offering names the hunt",
		npc != null and offer_ids.has(FIRST_QUEST),
		"giver=%s offers=%s" % [GIVER, str(offer_ids)])

	# --- 3. OFFER ---------------------------------------------------------
	_enter("offer")
	var avail: Dictionary = _qs.check_quest_availability(pid, FIRST_QUEST)
	var still_empty: Dictionary = _qs.get_player_quests(pid)
	_check("first offer -- the door can accept it, and an offer is not an acceptance",
		bool(avail.get("available", false)) and not still_empty.has(FIRST_QUEST),
		"available=%s reason='%s' held=%s" % [
			str(avail.get("available", false)), str(avail.get("reason", "")),
			str(still_empty.keys())])

	# --- 4. ACCEPT --------------------------------------------------------
	_enter("accept")
	var accepted := bool(_qs.accept_quest(pid, FIRST_QUEST))
	var after: Dictionary = _qs.get_player_quests(pid)
	var jp_text := ""
	var pm = root.get_node_or_null("PlayerManager")
	var jp_script = load("res://ui/components/quest_ui.gd")
	if pm != null and jp_script != null:
		# The journal reads PlayerManager.local_player (the HUD's convention).
		pm.local_player = _player
		var ui = jp_script.new()
		root.add_child(ui)
		await process_frame
		await process_frame
		ui._on_open()
		ui._on_quest_selected(FIRST_QUEST)
		await process_frame
		await process_frame
		jp_text = _detail_text(ui._quest_detail)
		ui.queue_free()
		await process_frame
	_check("first offer -- accepting through the offer's door puts it in the log",
		accepted and after.has(FIRST_QUEST),
		"accepted=%s held=%s" % [str(accepted), str(after.keys())])
	_check("first offer -- the journal reads the accepted hunt at 0/10",
		jp_text.contains("Kill Wolf: 0/10"),
		"detail='%s'" % jp_text.strip_edges())

	# --- 5. SECOND --------------------------------------------------------
	_enter("second")
	var second: Dictionary = _qs.check_quest_availability(pid, FIRST_QUEST)
	_check("first offer -- the same quest cannot be accepted twice",
		not bool(second.get("available", false))
			and str(second.get("reason", "")).to_lower().contains("already"),
		"available=%s reason='%s'" % [
			str(second.get("available", false)), str(second.get("reason", ""))])
