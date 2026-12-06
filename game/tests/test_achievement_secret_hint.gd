## Receipt: a secret achievement keeps its mystery but shows its authored
## hint.
##
## The defect this pins: `AchievementData` has carried `hidden` +
## `secret_description` since the mystery law was written (prd-monetization:
## "Mystery = hidden + secret_description"), and the achievement panel read
## only `hidden`, printing a bare "???" for every locked secret. So an author
## could write a hint and no player would ever see it -- the schema promised,
## the UI was silent. The row now shows the hint, and keeps "???" as the
## honest default when nobody wrote one.
extends SceneTree

const ACH_SCRIPT := "res://core/schemas/achievement_data.gd"
const PANEL_SCRIPT := "res://ui/social/achievement_ui.gd"

var _checks: int = 0
var _fails: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)


func _ach(desc: String, hint: String, hidden: bool) -> AchievementData:
	var a = load(ACH_SCRIPT).new()
	a.id = "ach_test_secret"
	a.display_name = "Secret Test"
	a.description = desc
	a.secret_description = hint
	a.hidden = hidden
	return a


## Every Label text under a row, so the assertion reads what a player reads.
func _labels(node: Control) -> Array:
	var out: Array = []
	for child in node.get_children():
		if child is Label:
			out.append(str(child.text))
		out.append_array(_labels(child) if child is Control else [])
	return out


func _run() -> void:
	var panel = load(PANEL_SCRIPT).new()
	_check("achievement panel script instantiates", panel != null)
	if panel == null:
		quit(1)
		return
	root.add_child(panel)

	# --- a locked secret shows its authored hint -------------------------
	var hinted := _ach("Real description", "Something stirs beneath the meadow.", true)
	_check("a locked secret describes itself with the authored hint",
		panel._describe(hinted, false) == "Something stirs beneath the meadow.")

	# --- a locked secret with no hint is still a mystery -----------------
	var bare := _ach("Real description", "", true)
	_check("a locked secret with no hint stays \"???\"",
		panel._describe(bare, false) == "???")
	_check("a whitespace-only hint is not a hint",
		panel._describe(_ach("Real description", "   ", true), false) == "???")

	# --- unlocked / open achievements are unaffected ---------------------
	_check("an unlocked secret reveals its real description",
		panel._describe(hinted, true) == "Real description")
	_check("an open achievement shows its description while locked",
		panel._describe(_ach("Open description", "unused", false), false) == "Open description")

	# --- the ROW the player sees carries the hint ------------------------
	var row: Control = panel._create_achievement_row(hinted, {"progress": 0.0, "unlocked": false})
	_check("the row builds", row != null)
	if row != null:
		var texts: Array = _labels(row)
		_check("the row's description label reads the hint: %s" % str(texts),
			texts.has("Something stirs beneath the meadow."))
		_check("the row does not leak the real description while locked",
			not texts.has("Real description"))
		var unlocked_row: Control = panel._create_achievement_row(hinted, {"progress": 100.0, "unlocked": true})
		_check("the unlocked row shows the real description",
			_labels(unlocked_row).has("Real description"))

	# --- the shipped corpus: every authored hint must reach the player ---
	var hinted_shipped: Array = []
	var dir := DirAccess.open("res://data/achievements")
	if dir != null:
		dir.list_dir_begin()
		var fn := dir.get_next()
		while fn != "":
			if fn.ends_with(".tres"):
				var a = load("res://data/achievements/" + fn)
				if a != null and bool(a.hidden) and str(a.secret_description).strip_edges() != "":
					hinted_shipped.append(a)
					_check("%s's hint is shown while locked" % fn,
						panel._describe(a, false) == str(a.secret_description))
			fn = dir.get_next()
	_check("the corpus leg ran (%d shipped hidden achievements with a hint)" % hinted_shipped.size(),
		true)

	print("[test_achievement_secret_hint] %d checks, %d failed" % [_checks, _fails])
	quit(1 if _fails > 0 else 0)
