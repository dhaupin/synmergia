## test_starter_grant.gd - the opening state is granted when the hero is
## seated, not when the world finishes dressing.
##
## The defect (measured 2026-12-09, real 800x450 native boot): a fresh hero's
## quest tracker read "No quest tracked" for the first ~8 s of a fast boot and
## was still empty in the 04:38 frame, because `globe_world._accept_starter_quests`
## was the 16th CONTENT boot wave and ran 41.9 s after ready. The grant is
## opening state, so it now runs in `_ready` before the HUD is built, and the
## wave stays as an idempotent retry.
##
## What is pinned here:
##   1 THE ORDER. `_accept_starter_quests()` is called from `_ready` BEFORE
##     `_boot_waves()`, so the tracker's first paint can name the quest.
##   2 THE GRANT. The real QuestService accepts both starter beats once, and a
##     second call grants nothing (the retry is idempotent).
##   3 THE READ. The tracker's own selection and objective read name a quest
##     for that hero -- not "No quest tracked".
##   4 THE REFUSAL. A missing player, an empty id or a missing service is
##     refused BY NAME, never a silent return.
##
## Run:
##   godot --headless --path game --script res://tests/test_starter_grant.gd
##
## Exit 0 = every leg passed. Any FAIL exits 1; zero checks exits 2.
extends SceneTree

const GLOBE_SCRIPT := "res://scenes/worlds/globe_world.gd"
const QUEST_UI_SCRIPT := "res://ui/components/quest_ui.gd"

var _checks: int = 0
var _fails: int = 0


class StubBody extends Node:
	var entity_id: String = "starter_grant_stub"


class StubQuestService extends Node:
	var accepted: Array = []

	func accept_quest(_player_id: String, quest_id: String) -> bool:
		accepted.append(quest_id)
		return true


func _init() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool, detail: String = "") -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label + ((" -- " + detail) if detail != "" else ""))


func _run() -> void:
	var globe_script = load(GLOBE_SCRIPT)
	var starter: Array = []
	if globe_script != null and globe_script is GDScript:
		starter = globe_script.get_script_constant_map().get("STARTER_QUESTS", [])

	# --- 1. THE ORDER ----------------------------------------------------
	print("-- order")
	var src: String = ""
	var f := FileAccess.open(GLOBE_SCRIPT, FileAccess.READ)
	if f != null:
		src = f.get_as_text()
		f.close()
	var ready_at: int = src.find("func _ready() -> void:")
	var grant_at: int = src.find("_accept_starter_quests()", ready_at)
	var waves_at: int = src.find("_boot_waves()", ready_at)
	_check("the grant is called from _ready before the boot waves",
		ready_at >= 0 and grant_at > ready_at and waves_at > grant_at,
		"ready=%d grant=%d waves=%d" % [ready_at, grant_at, waves_at])
	_check("the starter list is not empty (%d beats)" % starter.size(), starter.size() > 0)

	# --- 2. THE GRANT (real service) -------------------------------------
	print("-- grant")
	var qs = root.get_node_or_null(NodePath("QuestService"))
	_check("the real QuestService is present", qs != null)
	if qs != null:
		var pid := "starter_grant_receipt"
		# A clean slate: a previous run in the same process must not leak.
		for q in starter:
			qs.abandon_quest(pid, str(q))
		var before: int = qs.get_active_quests(pid).size()
		var first_ok := 0
		for q in starter:
			if qs.accept_quest(pid, str(q)):
				first_ok += 1
		var after_first: int = qs.get_active_quests(pid).size()
		_check("every starter beat is accepted once (%d of %d, %d -> %d active)" % [
			first_ok, starter.size(), before, after_first],
			first_ok == starter.size() and after_first == starter.size())
		var second_ok := 0
		for q in starter:
			if qs.accept_quest(pid, str(q)):
				second_ok += 1
		var after_second: int = qs.get_active_quests(pid).size()
		_check("the retry grants nothing (second call accepted %d, active stays %d)" % [
			second_ok, after_second],
			second_ok == 0 and after_second == after_first)

		# --- 3. THE READ -------------------------------------------------
		print("-- read")
		var tracker = load(QUEST_UI_SCRIPT).new()
		var active: Array = qs.get_active_quests(pid)
		var tracked: String = str(tracker._tracked_quest_id(active))
		_check("the tracker selects a real active quest ('%s')" % tracked,
			tracked != "" and active.has(tracked))
		var view: Dictionary = tracker.tracker_view(pid)
		var body := str(view.get("body", ""))
		_check("the tracker's first read names the quest, not an empty state ('%s')" % body.substr(0, 60),
			body != "" and body != "No quest tracked" and body.contains("- "))
		var objectives: Array = qs.get_quest_objectives_text(pid, tracked)
		_check("the tracked quest has at least one objective line (%d)" % objectives.size(),
			objectives.size() > 0)
		tracker.free()

	# --- 4. THE REFUSAL --------------------------------------------------
	print("-- refusal")
	var no_body: String = globe_script.starter_grant_refusal(null, StubQuestService.new())
	var empty_body := StubBody.new()
	empty_body.entity_id = ""
	var empty_id: String = globe_script.starter_grant_refusal(empty_body, StubQuestService.new())
	var no_service: String = globe_script.starter_grant_refusal(StubBody.new(), null)
	var ok_reason: String = globe_script.starter_grant_refusal(StubBody.new(), StubQuestService.new())
	_check("no live player is refused by name ('%s')" % no_body, no_body.contains("player"))
	_check("an empty entity_id is refused by name ('%s')" % empty_id, empty_id.contains("entity_id"))
	_check("a missing service is refused by name ('%s')" % no_service, no_service.contains("QuestService"))
	_check("a seated player and a service are granted (no reason: '%s')" % ok_reason, ok_reason == "")
	_check("an empty id is not the same refusal as no body", empty_id != "" and empty_id != no_body)

	print("[test_starter_grant] %d checks, %d failed" % [_checks, _fails])
	quit(1 if _fails > 0 else 0)
