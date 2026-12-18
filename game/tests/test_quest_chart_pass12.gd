## test_quest_chart_pass12.gd - AAA UI pass 12 gates for the quest journal,
## the Concord Chronicle and the world chart.
##
## What is pinned, each fail-first on the tree that shipped it:
##
##   1 THE JOURNAL'S ACTION BUTTONS SAT UNDER THE TAP FLOOR. Accept Quest,
##     Turn In and Abandon were raw Button.new() with only the theme's 36 px
##     minimum (the action row carried a hard-coded 40 px literal), so on a
##     1280x720 glass they drew under the 44 px finger floor and never re-read
##     it on resize. They are built by one factory at the live floor now and
##     refreshed on open/resize with the tab row.
##   2 THE CHRONICLE BAKED ITS BOOT FLOOR. The mystery answer field and Speak
##     button read UIStyles.tap_floor() once at build; a small boot glass left
##     a 113 px floor in them at 1280x720. They re-read the floor on refresh
##     and on window resize now.
##   3 ENTER IN THE ANSWER FIELD DID NOTHING. A player who typed the answer
##     and pressed Return saw no attempt; Enter now runs the same door as
##     Speak.
##   4 THE WORLD CHART'S OCEAN COLOUR WAS TWO LITERALS. build() and sample()
##     each spelled Color(0.07, 0.20, 0.30); one OCEAN_COLOR constant owns it.
##
## Run: godot --headless --path game --script res://tests/test_quest_chart_pass12.gd
## Exit 0 = every leg passed.
extends SceneTree

const UIStyles := preload("res://ui/components/ui_styles.gd")
const QuestData := preload("res://core/schemas/quest_data.gd")

const CHRONICLE_UI := "res://ui/components/chronicle_ui.gd"
const WORLD_CHART := "res://ui/components/world_chart.gd"
const QUEST_ID := "quest_wolves_hunt"
const PLAYER := "quest_chart_pass12_player"
const READER := "chronicle_reader"
const UNLOCKED_MYSTERY := "mystery_the_first_vault"
const STALE_PORTRAIT_FLOOR := 112.6

var _pass: int = 0
var _fail: int = 0
var _ds: Node = null
var _qs: Node = null
var _pm: Node = null
var _sign: Node = null
var _acts: Node = null
var _prev_local = null


func _initialize() -> void:
	await process_frame
	await process_frame
	await _run()
	print("QUEST_CHART_PASS12: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _check(what: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s%s" % [what, "" if detail == "" else "  (" + detail + ")"])
	else:
		_fail += 1
		print("  FAIL  %s%s" % [what, "" if detail == "" else "  (" + detail + ")"])


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _run() -> void:
	_ds = root.get_node_or_null("DataService")
	_qs = root.get_node_or_null("QuestService")
	_pm = root.get_node_or_null("PlayerManager")
	_sign = root.get_node_or_null("SignService")
	_acts = root.get_node_or_null("ActsService")
	_check("the quest, chronicle and chart services mount",
		_ds != null and _qs != null and _pm != null and _sign != null and _acts != null)
	if _ds == null or _qs == null or _pm == null or _sign == null or _acts == null:
		return
	if not _ds._loaded:
		_ds.load_all_data()
	await _leg_quest_actions()
	await _leg_chronicle()
	_leg_world_chart()


## --- 1. the journal's action buttons take the live tap floor ---------------
func _leg_quest_actions() -> void:
	var floor_h: float = maxf(36.0, UIStyles.tap_floor())
	var fake = load("res://core/entities/entity.gd").new()
	fake.entity_id = PLAYER
	_prev_local = _pm.local_player
	_pm.local_player = fake
	_qs._player_quests.erase(PLAYER)

	var ui_script = load("res://ui/components/quest_ui.gd")
	var ui: Node = ui_script.new()
	ui.name = "QuestJournalPass12"
	root.add_child(ui)
	await _frames(2)
	var accepted: bool = bool(_qs.accept_quest(PLAYER, QUEST_ID))
	_check("the starter quest is accepted through the real service", accepted,
		"hero=%s floor=%.1f" % [str(fake.entity_id), floor_h])
	if not accepted:
		ui.queue_free()
		await _frames(1)
		return
	ui.call("_show_quest_detail", QUEST_ID)
	await _frames(2)

	var abandon: Button = null
	for child in (ui.get("_quest_detail") as Node).find_children("*", "Button", true, false):
		if (child as Button).text == "Abandon":
			abandon = child as Button
			break
	_check("the in-progress detail draws its Abandon button", abandon != null)
	if abandon != null:
		_check("Abandon wears the DangerButton variation", String(abandon.theme_type_variation) == "DangerButton",
			String(abandon.theme_type_variation))
		_check("Abandon's minimum is the live tap floor",
			abandon.custom_minimum_size.y >= floor_h - 0.01,
			"min=%.1f floor=%.1f" % [abandon.custom_minimum_size.y, floor_h])
		_check("Abandon DRAWS at least the live tap floor",
			abandon.size.y >= floor_h - 0.5,
			"size=%.1f floor=%.1f" % [abandon.size.y, floor_h])
		_check("Abandon is focusable and carries the shared focus ring",
			abandon.focus_mode == Control.FOCUS_ALL
				and abandon.has_theme_stylebox_override("focus"))
	var actions := (ui.get("_quest_detail") as Node).get_node_or_null("QuestActions") as HBoxContainer
	_check("the action row is named and takes the live tap floor",
		actions != null and actions.custom_minimum_size.y >= floor_h - 0.01,
		"row min=%.1f floor=%.1f" % [actions.custom_minimum_size.y if actions != null else -1.0, floor_h])

	# A stale portrait floor returns to the live one on the resize/open pass.
	if abandon != null:
		abandon.custom_minimum_size.y = STALE_PORTRAIT_FLOOR
		ui.call("_refresh_floor_sizes")
		_check("a stale 113 px floor on an action button returns to the live floor",
			absf(abandon.custom_minimum_size.y - floor_h) <= 0.5,
			"min=%.1f want=%.1f" % [abandon.custom_minimum_size.y, floor_h])

	# The one factory builds every action button state at that same floor.
	var giverless := QuestData.new()
	var accept_action: String = ui_script.journal_action(giverless, QuestData.QuestState.AVAILABLE)
	var turnin_action: String = ui_script.journal_action(giverless, QuestData.QuestState.COMPLETE)
	_check("a giverless quest still asks for Accept and Turn In buttons",
		accept_action == "accept" and turnin_action == "turn_in",
		"%s / %s" % [accept_action, turnin_action])
	var probe: Button = ui.call("_make_action_button", "Accept Quest", "PrimaryButton", Callable())
	_check("the action-button factory builds at the live floor with its variation",
		probe != null and String(probe.theme_type_variation) == "PrimaryButton"
			and probe.custom_minimum_size.y >= floor_h - 0.01 and probe.focus_mode == Control.FOCUS_ALL,
		"min=%.1f floor=%.1f" % [probe.custom_minimum_size.y if probe != null else -1.0, floor_h])
	if probe != null:
		probe.free()

	# An empty detail clears the tracked buttons.
	ui.call("_show_empty_detail")
	await _frames(1)
	_check("an empty detail forgets the old action buttons",
		(ui.get("_action_buttons") as Array).is_empty(),
		"tracked=%d" % (ui.get("_action_buttons") as Array).size())

	ui.queue_free()
	await _frames(2)
	_qs._player_quests.erase(PLAYER)
	_pm.local_player = _prev_local


## --- 2 + 3. the Chronicle re-reads its floor and hears Enter ----------------
func _reset_chronicle() -> void:
	for d in [1, 2, 3]:
		_sign._unlocked_days.erase(d)
	_acts._recorded.clear()
	_acts._next_fill.clear()
	_acts._rebuild_next_fill()
	_acts._solved.clear()


func _mystery_cards(ui: Node) -> Array:
	return (ui.get("_sections") as Node).find_children("MysteryCard_%s" % UNLOCKED_MYSTERY, "PanelContainer", true, false)


func _leg_chronicle() -> void:
	await _frames(2)
	if _sign.has_method("ensure_initialized"):
		_sign.ensure_initialized()
	if _acts.has_method("ensure_initialized"):
		_acts.ensure_initialized()
	_reset_chronicle()

	var script: Script = load(CHRONICLE_UI)
	var ui: Node = script.new()
	root.add_child(ui)
	await _frames(2)
	ui.open(READER)
	await _frames(2)
	# Day 1 open: the first-vault mystery unlocks and draws its answer card.
	_sign._unlocked_days[1] = true
	_acts._on_door_opened(1)
	ui.call("refresh")
	await _frames(2)

	var floor_h: float = maxf(float(ui.get("TAB_MIN")), UIStyles.tap_floor())
	var input := ui.find_child("AnswerInput_%s" % UNLOCKED_MYSTERY, true, false) as LineEdit
	var speak := ui.find_child("SpeakButton", true, false) as Button
	_check("the chronicle floor: the unlocked mystery's answer field and Speak button draw",
		input != null and speak != null)
	if input == null or speak == null:
		ui.queue_free()
		await _frames(1)
		return
	_check("the answer field and Speak keep the live tap floor",
		input.custom_minimum_size.y >= floor_h - 0.01 and speak.custom_minimum_size.y >= floor_h - 0.01,
		"input=%.1f speak=%.1f floor=%.1f" % [input.custom_minimum_size.y, speak.custom_minimum_size.y, floor_h])
	var vp := ui.get_viewport()
	_check("the chronicle listens for the window's resize to re-read its floor",
		vp != null and vp.size_changed.is_connected(Callable(ui, "_refresh_floor")))
	# The measured portrait-window numbers: 113 px controls on a 1280x720 glass.
	input.custom_minimum_size.y = STALE_PORTRAIT_FLOOR
	speak.custom_minimum_size.y = STALE_PORTRAIT_FLOOR
	ui.resized.emit()
	_check("a stale 113 px floor returns to the live floor on resize",
		absf(input.custom_minimum_size.y - floor_h) <= 0.5 and absf(speak.custom_minimum_size.y - floor_h) <= 0.5,
		"input=%.1f speak=%.1f want=%.1f" % [input.custom_minimum_size.y, speak.custom_minimum_size.y, floor_h])

	# Enter in the answer field speaks the answer (same door as the button).
	_check("the answer field carries an Enter handler",
		not input.text_submitted.get_connections().is_empty(),
		str(input.text_submitted.get_connections().size()))
	input.text = "not the words the sky said"
	input.text_submitted.emit(input.text)
	await _frames(2)
	_check("Enter in the answer field makes an attempt without leaving the card",
		_mystery_cards(ui).size() == 1 and not _acts.is_mystery_solved(UNLOCKED_MYSTERY, READER),
		"cards=%d solved=%s" % [_mystery_cards(ui).size(), str(_acts.is_mystery_solved(UNLOCKED_MYSTERY, READER))])
	# A blank Enter is ignored and changes nothing.
	var input2 := ui.find_child("AnswerInput_%s" % UNLOCKED_MYSTERY, true, false) as LineEdit
	if input2 != null:
		input2.text = "   "
		input2.text_submitted.emit(input2.text)
		await _frames(1)
	_check("a blank Enter keeps the single card and records nothing",
		_mystery_cards(ui).size() == 1 and not _acts.is_mystery_solved(UNLOCKED_MYSTERY, READER))

	_reset_chronicle()
	ui.queue_free()
	await _frames(2)


## --- 4. the world chart's ocean colour is one constant ----------------------
func _leg_world_chart() -> void:
	var script: Script = load(WORLD_CHART)
	_check("world_chart.gd loads", script != null)
	if script == null:
		return
	var constants: Dictionary = script.get_script_constant_map()
	_check("the chart publishes one OCEAN_COLOR constant", constants.has("OCEAN_COLOR"))
	if not constants.has("OCEAN_COLOR"):
		return
	var ocean: Color = constants["OCEAN_COLOR"]
	var missing: Color = script.call("sample", null, 0.5, 0.5)
	_check("sampling a missing chart answers the OCEAN_COLOR constant",
		missing.is_equal_approx(ocean), "%s vs %s" % [str(missing), str(ocean)])
	var src: String = str((script as GDScript).source_code)
	var literal_count: int = src.count("Color(0.07, 0.20, 0.30)")
	_check("the ocean colour literal appears exactly once (the constant)", literal_count == 1,
		"literal_count=%d" % literal_count)
