# test_world_next_place_hint.gd - THE IN-WORLD NEXT-UNWALKED HINT RECEIPT (T136):
#
#   A. ONE HELPER, ONE LEDGER: the arrival readout (real SplashBanner) reads
#      DataService.next_unwalked_hint() over the same ZoneManager visit ledger
#      the Chronicle and Codex read, so the in-world line names the same place
#      word for word: "Next unwalked: <title>" or "Every place here is walked."
#   B. A ZONE CARD: arriving in a zone raises the card with that zone's lore
#      title and first-sight line plus a NextUnwalkedHint line equal to the
#      helper for the ledger after the visit.
#   C. A BAND CARD: a band arrival raises the card with the same shared hint;
#      a ledger with every main zone walked names the first moon band.
#   D. FRESH SAVE AND ALL WALKED: an empty ledger names Meadowhaven (the first
#      suggestion), and an all-walked ledger says "Every place here is walked."
#      cleanly on a band card. No custom hint data -- the card line is the
#      shared helper's answer, not a second copy of the copy.
#
# Receipt-lore: script-mode law -- real DataService, real ZoneManager, real
# PlayerManager local player, real SplashBanner on a CanvasLayer.
extends SceneTree

const PLAYER_ID := "next_place_hint_probe"
const ZONE_A := "zone_starter_plains"
const ZONE_B := "zone_forest_meadow"
const ZONE_C := "zone_village_center"
const BAND := "biome_moon_regolith"

var _pass: int = 0
var _fail: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS " + label + ("" if detail == "" else " (" + detail + ")"))
	else:
		_fail += 1
		print("  FAIL " + label + ("" if detail == "" else " (" + detail + ")"))


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _all_place_ids(ds) -> Array:
	var out: Array = []
	for row in ds.get_all_lore():
		var pid := str(row.get("zone_id", ""))
		if pid == "":
			pid = str(row.get("band_id", ""))
		if pid != "":
			out.append(pid)
	return out


func _run() -> void:
	await process_frame
	await process_frame
	var ds = root.get_node_or_null("DataService")
	var zm = root.get_node_or_null("ZoneManager")
	var pm = root.get_node_or_null("PlayerManager")
	_check(ds != null and zm != null and pm != null,
		"DataService, ZoneManager and PlayerManager present")
	if ds == null or zm == null or pm == null:
		_finish()
		return
	var ds_script: String = FileAccess.get_file_as_string("res://core/services/data_service.gd")
	var banner_script: String = FileAccess.get_file_as_string("res://ui/components/splash_banner.gd")
	_check(ds_script.find("func next_unwalked_hint(visited_ids: Array) -> String") >= 0 \
			and banner_script.find("ds.next_unwalked_hint(visited)") >= 0,
		"the arrival readout asks the shared DataService next_unwalked_hint helper")

	for zid in [ZONE_A, ZONE_B, ZONE_C]:
		if zm.get_zone(zid) == null:
			zm.register_zone(ds.get_zone(zid))
	var PlayerScript = load("res://entities/player/player_base.gd")
	var body = PlayerScript.new()
	body.entity_id = PLAYER_ID
	body.display_name = "Next Place Hint Probe"
	body.level = 60
	body.name = "NextPlaceHintProbeBody"
	root.add_child(body)
	await process_frame
	pm.set_local_player(body)
	zm.clear_session_visits(PLAYER_ID)

	var layer := CanvasLayer.new()
	layer.name = "NextPlaceHintSplashLayer"
	root.add_child(layer)
	var banner: Control = load("res://ui/components/splash_banner.gd").new()
	banner.name = "NextPlaceHintSplash"
	layer.add_child(banner)
	banner.size = Vector2(1280, 720)
	await _frames(3)

	# --- A. FRESH SAVE: AN EMPTY LEDGER GETS THE FIRST SUGGESTION ------------
	var empty_hint := str(ds.next_unwalked_hint([]))
	var fresh_line := str(banner.next_unwalked_hint_line())
	_check(empty_hint == "Next unwalked: Meadowhaven" and fresh_line == empty_hint,
		"a fresh save (empty ledger) names Meadowhaven through the shared helper",
		"empty='%s' banner='%s'" % [empty_hint, fresh_line])

	# --- B. A ZONE CARD ------------------------------------------------------
	var entered_a: bool = zm.entity_enter_zone(body, zm.get_zone(ZONE_A))
	await process_frame
	var ledger_a: Array = zm.visited_place_ids(PLAYER_ID)
	var want_a := str(ds.next_unwalked_hint(ledger_a))
	var hint_a := banner.get_node_or_null("Panel/Text/NextUnwalkedHint") as Label
	_check(entered_a and banner.is_showing() and banner.current_kind() == "zone" \
			and banner.current_key() == ZONE_A and hint_a != null and hint_a.visible \
			and hint_a.text == want_a and want_a == "Next unwalked: Haven",
		"the zone arrival card shows the shared next-unwalked line for its ledger",
		"ledger=%s hint='%s'" % [str(ledger_a), hint_a.text if hint_a != null else "<none>"])
	banner.advance(1.0 + banner.HOLD_ZONE_S + 1.0)
	await process_frame

	var entered_b: bool = zm.entity_enter_zone(body, zm.get_zone(ZONE_B))
	await process_frame
	var ledger_b: Array = zm.visited_place_ids(PLAYER_ID)
	var want_b := str(ds.next_unwalked_hint(ledger_b))
	var hint_b := banner.get_node_or_null("Panel/Text/NextUnwalkedHint") as Label
	_check(entered_b and banner.is_showing() and banner.current_key() == ZONE_B \
			and hint_b != null and hint_b.text == want_b \
			and want_b == "Next unwalked: Haven",
		"a second zone arrival keeps the shared hint on the next unwalked place",
		"ledger=%s hint='%s'" % [str(ledger_b), hint_b.text if hint_b != null else "<none>"])
	banner.advance(1.0 + banner.HOLD_ZONE_S + 1.0)
	await process_frame

	# --- C. A BAND CARD ------------------------------------------------------
	zm.clear_session_visits(PLAYER_ID)
	zm.note_place_visit("biome_moon_crater", PLAYER_ID)
	zm.player_first_entered_band.emit(body, "biome_moon_crater")
	await process_frame
	var ledger_c: Array = zm.visited_place_ids(PLAYER_ID)
	var want_c := str(ds.next_unwalked_hint(ledger_c))
	var hint_c := banner.get_node_or_null("Panel/Text/NextUnwalkedHint") as Label
	_check(banner.is_showing() and banner.current_kind() == "band" \
			and banner.current_key() == "biome_moon_crater" \
			and banner._sub.text == str(ds.get_lore_for_band("biome_moon_crater").get("first_sight", "")) \
			and hint_c != null and hint_c.text == want_c and want_c == "Next unwalked: Meadowhaven",
		"the band arrival card carries its own first-sight line and the shared hint",
		"ledger=%s hint='%s'" % [str(ledger_c), hint_c.text if hint_c != null else "<none>"])
	banner.advance(1.0 + banner.HOLD_ZONE_S + 1.0)
	await process_frame

	# Every main zone walked: the next place is the first moon band, named on a zone card.
	zm.clear_session_visits(PLAYER_ID)
	for pid in _all_place_ids(ds):
		var row: Dictionary = ds.get_lore_for_zone(str(pid))
		if not row.is_empty():
			zm.note_place_visit(str(pid), PLAYER_ID)
	var ledger_d: Array = zm.visited_place_ids(PLAYER_ID)
	var want_d := str(ds.next_unwalked_hint(ledger_d))
	var shown_d: bool = banner.show_zone(ZONE_C, "Haven")
	await process_frame
	var hint_d := banner.get_node_or_null("Panel/Text/NextUnwalkedHint") as Label
	_check(shown_d and want_d == "Next unwalked: The Regolith" \
			and hint_d != null and hint_d.text == want_d,
		"after every main zone the card names the first moon band as the next unwalked place",
		"ledger=%d hint='%s'" % [ledger_d.size(), hint_d.text if hint_d != null else "<none>"])
	banner.advance(1.0 + banner.HOLD_ZONE_S + 1.0)
	await process_frame

	# --- D. ALL WALKED: A CLEAN LINE, NO EMPTY TITLE ------------------------
	zm.clear_session_visits(PLAYER_ID)
	for pid in _all_place_ids(ds):
		zm.note_place_visit(str(pid), PLAYER_ID)
	var all_ids: Array = zm.visited_place_ids(PLAYER_ID)
	var done_hint := str(ds.next_unwalked_hint(all_ids))
	var shown_done: bool = banner.show_band("biome_moon_rim")
	await process_frame
	var hint_done := banner.get_node_or_null("Panel/Text/NextUnwalkedHint") as Label
	_check(showing_ok(shown_done, banner) and done_hint == "Every place here is walked." \
			and hint_done != null and hint_done.visible and hint_done.text == done_hint \
			and hint_done.text.find(":") < 0,
		"an all-walked ledger says Every place here is walked. cleanly on the card",
		"hint='%s' ledger=%d" % [hint_done.text if hint_done != null else "<none>", all_ids.size()])
	banner.advance(1.0 + banner.HOLD_ZONE_S + 1.0)
	await process_frame

	# --- CLEANUP ------------------------------------------------------------
	pm.set_local_player(null)
	zm.entity_exit_zone(body)
	zm.clear_session_visits(PLAYER_ID)
	layer.queue_free()
	body.queue_free()
	await _frames(2)
	_finish()


func showing_ok(shown: bool, banner) -> bool:
	return shown and banner.is_showing() and banner.current_kind() == "band" \
		and banner.current_key() == "biome_moon_rim"


func _finish() -> void:
	print("--- WORLD NEXT PLACE HINT RECEIPT: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
