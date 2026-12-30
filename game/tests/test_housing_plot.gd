## test_housing_plot.gd - the plot catalog, the deed, and the panel.
##
## The gap this pins: HousingService could sell a plot only if a SCENE had
## called `register_plot` first, ownership lived in memory (a restart forgot
## every deed) and no surface listed a plot at all. What is graded here:
##
##   A. THE CATALOG.  `data/balance/housing_catalog.tres` is a valid record:
##      three plots, each with a real zone, a price and a seat on the globe.
##   B. THE SALE.     Buying takes the price EXACTLY once and writes a deed.
##   C. THE STORE.    A second service instance reading the same DictStore key
##      (a restart in miniature) knows who owns the plot.
##   D. THE REFUSALS. Already yours, already someone else's, one plot to a name,
##      not enough gold, an unknown id -- each answers its own code and sentence.
##   E. THE PANEL.    The built pane lists every authored plot, its Buy button
##      buys through the service, and the status line carries the service's own
##      sentence.
##   F. THE DOOR.     KeybindLaw routes `open_housing` to the `housing` panel on
##      a key nothing else claims.
##   K. THE GLOBE FRAME (T101 live pass). The live client showed the demo plot
##      unpurchasable beside its own yard ("No purchasable plot here.") and
##      would have stood a house SIDEWAYS on the planet: the registered centre
##      was planet-relative while the world root carries the floating-origin
##      rebase, and placed nodes were parented to the scene with no frame. A
##      globe plot now parents into the world root (`world_root_main`), +Y is
##      the surface up at the plot centre, +Z the plot's facing; stations sit
##      in the front yard flanking the door path; `shift_world_origin` moves
##      every stored centre with the rebase. Planar trees keep identity.
##   G. THE FRAME.    A live 800x450 frame (round 104) found four things the
##      other sections could not see: the zone column printed raw ids
##      (`zone_starter_plains`); a SCENE's ring appeared in the list as
##      `plot_haven_1` at a 50000-gold default; a Buy on an unaffordable plot
##      looked live and said nothing; and the deed and status lines drew NO
##      pixels because the scroll claimed the whole body (the labels landed at
##      y ~2969 on a 720-tall canvas). Each leg below fails without its fix.
##      The layout leg grades the CANVAS, not the panel: a PanelContainer's
##      minimum size is a floor, so a blown-out panel grows to fit its children
##      and every child is "inside" it -- the first draft of this leg passed on
##      the broken layout for exactly that reason. (In a `--script` run there is no DataService, so the
##      zone words are `ZoneLabelLaw`'s id-made-readable answer; a running game
##      prefers the record's own display name through the same law.)
##
##   J. THE SKIN VOCABULARY (2026-12-18 AAA pass). The pane spoke two visual
##      languages: the hint, the world-plot note and the row metadata wore a
##      private secondary-ink override at body size next to primary-ink plot
##      names, the Buy button was a raw default Button drawn 39 px tall (under
##      the 44 px tap floor) and not the theme's PrimaryButton, the idle status
##      hint sat in primary ink like content and a reopen kept last visit's
##      green sentence, and the status line was not a live region. Now: hints
##      and metadata wear MutedLabel, Buy is PrimaryButton at the tap floor,
##      every open resets the status line to its muted hint, and the status
##      line is an assertive live region.
##
##   I. THE THIRD FRAME (round 105). Three defects in the pane's SKIN:
##      (a) the hint broke a word -- line 1 ended `... on it with /` and line 2
##      began `buildhouse.`, because a WORD_SMART wrap may split at punctuation;
##      (b) a locked Buy drew as bare grey text with no box, so only the red
##      reason line said it could not be pressed; (c) a point inside the pane
##      read `(26,26,38)..(28,28,40)` with another pane open and `(25,25,37)`
##      alone. The wrap is WORDS now (the command is one token and stays whole),
##      every wrapping label in the board is measured token by token with the
##      real font, the locked button carries a border plate from the dim rung,
##      and the fill is graded against the theme's ONE surface constant. That
##      constant is alpha 0.98 -- the frame's 1-4 levels of ghost text were a
##      SECOND PANE drawn behind this one (a stacking defect in the menu
##      manager, not a fill this pane chose); a 1.0 here would be a second law.
##
##   H. THE SECOND FRAME (round 104b). Three defects survived the first fix and
##      are graded here: the pane stood 2955 units tall (a wrapped Label was
##      measured at width 0, its one-pixel-column height became the panel's), the
##      list's viewport was SHORTER than its rows so the third plot's zone and
##      upkeep were cut mid-glyph, and a locked Buy answered only through a
##      tooltip -- a touch player got no words at all. The panel is now sized by
##      its content and centred, the list is as tall as its rows up to a cap, and
##      a locked row carries the reason as VISIBLE text.
##
## Run:
##   godot --headless --path game --script res://tests/test_housing_plot.gd
##
## Exit 0 = every leg passed, 1 = a leg failed, 2 = too few legs ran (a compile
## error still exits 0, so the run itself must be graded).
extends SceneTree

const StoreProbe = preload("res://tests/store_probe.gd")
const HOUSING_SVC := "res://core/services/housing_service.gd"

const SERVICE_PATH := "res://core/services/housing_service.gd"
const PANEL_PATH := "res://ui/components/housing_ui.gd"
const CATALOG_PATH := "res://data/balance/housing_catalog.tres"
const DictStore = preload("res://adapters/persistence/dict_store.gd")
const KeybindLaw = preload("res://core/input/keybind_law.gd")
const ZoneLabelLaw = preload("res://core/world/zone_label_law.gd")
const UITheme = preload("res://core/ui/ui_theme.gd")
const MIN_CHECKS: int = 40

var _pass: int = 0
var _fail: int = 0
var _svc: Node = null


## A body with a purse: exactly what `_spend_gold` duck-types.
class Body:
	extends Node
	var entity_id: String = ""
	var gold: int = 0
	signal gold_changed(value)


## The catalog stub. The real read is `DataService.get_housing_catalog()`; a
## `--script` run has no booted DataService, and the service's own seam exists
## for this (`set_service_override`).
class CatalogStub:
	extends RefCounted
	var record = null
	func get_housing_catalog():
		return record


func _initialize() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("PASS  ", label, "" if detail == "" else " -- " + detail)
	else:
		_fail += 1
		printerr("FAIL  ", label, "" if detail == "" else " -- " + detail)


## Every whitespace token of a wrapping label that is WIDER than the width the
## label was given, measured with the label's own font and size. A token that
## does not fit is a word the box has to break or shear.
func _wide_tokens(label: Label) -> Array:
	var worst: Array = []
	var font: Font = label.get_theme_font("font")
	var size: int = label.get_theme_font_size("font_size")
	if font == null or size <= 0:
		return worst
	var allotted: float = maxf(label.size.x, label.custom_minimum_size.x)
	if allotted <= 0.0:
		allotted = label.get_combined_minimum_size().x
	for raw in label.text.split(" "):
		var token := String(raw).strip_edges()
		if token == "":
			continue
		var w: float = font.get_string_size(token, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		if w > allotted + 0.5:
			worst.append("%s=%.0f>%.0f" % [token, w, allotted])
	return worst


func _finish() -> void:
	print("")
	if _pass + _fail < MIN_CHECKS:
		print("=== HOUSING: only %d of %d legs ran (a compile error exits 0) ===" % [_pass + _fail, MIN_CHECKS])
		quit(2)
		return
	if _fail == 0:
		print("=== HOUSING: %d/%d checks passed ===" % [_pass, _pass])
		quit(0)
	else:
		print("=== HOUSING: %d passed, %d failed ===" % [_pass, _fail])
		quit(1)


func _body(pid: String, gold: int) -> Node:
	var body := Body.new()
	body.name = "body_" + pid
	body.entity_id = pid
	body.gold = gold
	root.add_child(body)
	return body


func _run() -> void:
	await process_frame

	# --- A. the catalog ----------------------------------------------------
	var record = load(CATALOG_PATH)
	_check(record != null, "the housing catalog record loads", CATALOG_PATH)
	if record == null:
		_finish()
		return
	var problems: Array = record.problems()
	_check(problems.is_empty(), "the record is valid (no fault in any row)",
		"problems=%s" % str(problems))
	_check(record.plots.size() == 3, "it lists three plots",
		"plots=%d ids=%s" % [record.plots.size(), str(record.ids())])
	var zones_ok := true
	var zone_detail := ""
	for row in record.plots:
		var zone_id := str(row.get("zone_id", ""))
		var path := "res://data/zones/%s.tres" % zone_id
		if not ResourceLoader.exists(path):
			zones_ok = false
			zone_detail += " missing:%s" % zone_id
	_check(zones_ok, "every plot names a zone that exists in data/zones",
		zone_detail if zone_detail != "" else "all zones resolve")

	# The service, with the catalog handed in through its own seam.
	var Svc = load(SERVICE_PATH)
	_svc = Svc.new()
	_svc.name = "HousingService"
	root.add_child(_svc)
	await process_frame
	# A shared store keeps a deed from an earlier run; start clean, then hand
	# the catalog back (clear_test_state wipes the seams too).
	StoreProbe.of(HOUSING_SVC).set_kv("housing:owned", {})
	_svc.clear_test_state()
	var stub := CatalogStub.new()
	stub.record = record
	_svc.set_service_override("DataService", stub)

	var plots: Dictionary = _svc.get_plots()
	_check(plots.size() == 3, "the service registers every authored plot",
		"registered=%d" % plots.size())
	var first_id := str(record.plots[0].get("id", ""))
	var first_price := int(record.plots[0].get("price", 0))
	var first_zone := str(record.plots[0].get("zone_id", ""))
	var seat_ok := true
	var seat_detail := ""
	for plot_id in plots:
		var seat_dir: Vector3 = plots[plot_id].get("seat_dir", Vector3.ZERO)
		var center: Vector3 = plots[plot_id].get("center", Vector3.ZERO)
		if absf(seat_dir.length() - 1.0) > 0.001 or absf(center.length() - 20000.0) > 1.0:
			seat_ok = false
			seat_detail += " %s=%s" % [plot_id, str(center)]
	_check(seat_ok, "each plot sits on the globe (a unit seat at the canon radius)",
		seat_detail if seat_detail != "" else "all seats on the 20 km shell")

	# --- B. the sale -------------------------------------------------------
	var alice := _body("housing_alice", first_price + 500)
	var bought: Dictionary = _svc.buy_plot(alice, first_id)
	_check(bool(bought.get("ok", false)), "buy -- the sale completes",
		"sentence='%s'" % str(bought.get("sentence", "")))
	_check(int(alice.gold) == 500, "buy -- the price is taken EXACTLY once",
		"gold=%d price=%d" % [int(alice.gold), first_price])
	var deed: Dictionary = _svc.owned_record(first_id)
	_check(str(deed.get("owner_id", "")) == "housing_alice"
			and str(deed.get("zone_id", "")) == first_zone,
		"buy -- a deed is written with the owner and the zone",
		"deed=%s" % str(deed))
	_check(_svc.owned_by("housing_alice").size() == 1,
		"buy -- the owner holds exactly one deed")

	# --- C. the store (a restart in miniature) -----------------------------
	var second = Svc.new()
	second.name = "HousingServiceRestart"
	root.add_child(second)
	await process_frame
	var stub2 := CatalogStub.new()
	stub2.record = record
	second.set_service_override("DataService", stub2)
	second._load_all()
	var restarted: Dictionary = second.get_plots()
	_check(str(restarted.get(first_id, {}).get("owner_id", "")) == "housing_alice",
		"restart -- a second instance reads the deed from the store",
		"owner='%s'" % str(restarted.get(first_id, {}).get("owner_id", "")))
	second.queue_free()

	# --- D. the refusals ---------------------------------------------------
	var again: Dictionary = _svc.buy_plot(alice, first_id)
	_check(str(again.get("reason", "")) == "already_yours",
		"refuse -- the same body cannot buy its own deed again",
		"reason='%s'" % str(again.get("reason", "")))
	var second_id := str(record.plots[1].get("id", ""))
	var other: Dictionary = _svc.buy_plot(alice, second_id)
	_check(str(other.get("reason", "")) == "already_owns_plot",
		"refuse -- one plot to a name", "reason='%s'" % str(other.get("reason", "")))
	var bob := _body("housing_bob", 100000)
	var stolen: Dictionary = _svc.buy_plot(bob, first_id)
	_check(str(stolen.get("reason", "")) == "already_owned",
		"refuse -- another body cannot buy an owned plot",
		"reason='%s'" % str(stolen.get("reason", "")))
	var pauper := _body("housing_pauper", 10)
	var poor: Dictionary = _svc.buy_plot(pauper, second_id)
	_check(str(poor.get("reason", "")) == "insufficient_gold"
			and int(pauper.gold) == 10,
		"refuse -- not enough gold, and no gold moves",
		"reason='%s' gold=%d" % [str(poor.get("reason", "")), int(pauper.gold)])
	var unknown: Dictionary = _svc.buy_plot(bob, "plot_no_such_place")
	_check(str(unknown.get("reason", "")) == "unknown_plot"
			and str(unknown.get("sentence", "")) != "",
		"refuse -- an unknown id answers a code AND a sentence",
		"sentence='%s'" % str(unknown.get("sentence", "")))
	_check(str(_svc.owned_record(second_id).get("owner_id", "")) == "",
		"refuse -- a refused sale writes no deed")

	# --- E. the panel ------------------------------------------------------
	var Panel = load(PANEL_PATH)
	_check(Panel != null, "the housing panel script loads", PANEL_PATH)
	var panel = Panel.new() if Panel != null else null
	if panel != null:
		root.add_child(panel)
		await process_frame
		await process_frame
		# The seam: a `--script` run cannot name this node "HousingService" (the
		# autoload owns that name and Godot renames the newcomer), so the panel is
		# told which service to read.
		panel.set_housing_service(_svc)
		panel.set_player_body(bob)
		panel.open("housing_bob")
		await process_frame
		panel.refresh()
		await process_frame
		_check(panel.row_count() == 3, "panel -- one row per authored plot",
			"rows=%d" % panel.row_count())
		panel._on_buy_pressed(second_id)
		await process_frame
		var words: String = panel.status_line()
		_check(words.contains("yours for"),
			"panel -- the Buy button buys through the service and says so",
			"status='%s'" % words)
		_check(panel.owned_line().contains(str(record.plots[1].get("display_name", ""))),
			"panel -- the owned line names the plot the body now holds",
			"line='%s'" % panel.owned_line())
		panel.queue_free()

	# --- G. what the frame proved -----------------------------------------
	# A SCENE's own ring: no authored name, a default price. The board lists the
	# catalog, so this must not appear as a nameless 50000-gold row.
	var world_plot: Dictionary = _svc.register_plot("plot_haven_1", "zone_village_center",
		Vector3(0.0, 20000.0, 0.0), 10.0, 50000)
	_check(not world_plot.is_empty(), "frame -- a scene may still register its own ring",
		"plot=%s" % str(world_plot.get("id", "")))
	_check(_svc.authored_plots().size() == 3 and _svc.world_plot_count() == 1,
		"frame -- the catalog's plots and a scene ring are told apart",
		"authored=%d world=%d" % [_svc.authored_plots().size(), _svc.world_plot_count()])

	var frame_panel = Panel.new() if Panel != null else null
	if frame_panel != null:
		root.add_child(frame_panel)
		await process_frame
		await process_frame
		var poor_body := _body("housing_frame_poor", 10)
		frame_panel.set_housing_service(_svc)
		frame_panel.set_player_body(poor_body)
		frame_panel.open("housing_frame_poor")
		await process_frame
		frame_panel.refresh()
		await process_frame
		await process_frame

		# G1/G2: names and zones a player can read.
		var raw_ids := 0
		var raw_zone_ids := 0
		var wrong_zones: Array = []
		for row in record.plots:
			var pid := str(row.get("id", ""))
			var title_text: String = frame_panel.row_title_text(pid)
			var sub_text: String = frame_panel.row_sub_text(pid)
			# The expected words are the RECORD's when it resolves (the law's own
			# rule: authored data wins), else the id made readable. Read the record
			# here, independently of the pane.
			var wanted: String = ZoneLabelLaw.text(str(row.get("zone_id", "")))
			var zone_path := "res://data/zones/%s.tres" % str(row.get("zone_id", ""))
			if ResourceLoader.exists(zone_path):
				var zrec = load(zone_path)
				if zrec != null and "display_name" in zrec and str(zrec.display_name) != "":
					wanted = str(zrec.display_name)
			if title_text == pid or title_text.contains("plot_"):
				raw_ids += 1
			if sub_text.contains("zone_"):
				raw_zone_ids += 1
			if not sub_text.contains(wanted):
				wrong_zones.append("%s='%s' wanted '%s'" % [pid, sub_text, wanted])
		_check(raw_ids == 0, "frame -- no row is named by its raw plot id",
			"rows_named_by_id=%d first_title='%s'" % [raw_ids,
				frame_panel.row_title_text(first_id)])
		_check(raw_zone_ids == 0 and wrong_zones.is_empty(),
			"frame -- every zone reads ZoneLabelLaw's words, never 'zone_...'",
			"raw=%d wrong=%s" % [raw_zone_ids, str(wrong_zones)])

		# G3: the price is the catalog's own.
		var price_ok := true
		var price_detail := ""
		for row in record.plots:
			var pid := str(row.get("id", ""))
			var shown: String = frame_panel.row_price_text(pid)
			var want := "%d g" % int(row.get("price", 0))
			if shown != want:
				price_ok = false
				price_detail += " %s='%s' wanted '%s'" % [pid, shown, want]
		_check(price_ok, "frame -- each row shows the catalog's price",
			price_detail if price_detail != "" else "prices match the record")

		# G4: a known-short purse LOCKS the button and carries the sentence,
		# and a press still answers with the service's own words. The THIRD plot:
		# the first two were sold by earlier sections, so they carry no Buy.
		var third_id := str(record.plots[2].get("id", ""))
		var poor_buy = frame_panel.buy_button(third_id)
		var wanted_refusal: String = _svc.refusal_words("insufficient_gold")
		_check(poor_buy != null and poor_buy.disabled
				and poor_buy.tooltip_text.contains(wanted_refusal),
			"frame -- an unaffordable Buy is disabled and names the refusal",
			"disabled=%s tooltip='%s'" % [str(poor_buy.disabled if poor_buy != null else true),
				str(poor_buy.tooltip_text if poor_buy != null else "")])
		frame_panel._on_buy_pressed(third_id)
		await process_frame
		_check(frame_panel.status_line().contains(wanted_refusal),
			"frame -- a refused Buy writes the sentence on the status line",
			"status='%s'" % frame_panel.status_line())

		# G5: the deed and status lines draw inside the CANVAS the frame shows.
		# The 800x450 window draws this 1280x720 canvas, so a line below the canvas
		# is a line no player sees -- which is exactly what the frame showed when
		# the scroll claimed the body (the two labels landed at y ~2969). The panel
		# rect alone cannot carry this leg: a PanelContainer's minimum size is a
		# FLOOR, so a content-blown panel grows to fit its own children and every
		# child is trivially "inside" it.
		root.size = Vector2i(1280, 720)
		await process_frame
		await process_frame
		var canvas: Rect2 = root.get_visible_rect()
		var box: Rect2 = frame_panel.panel_rect()
		var deed_rect: Rect2 = frame_panel.owned_rect()
		var status_rect: Rect2 = frame_panel.status_rect()
		var inside := box.size.x > 0.0 and box.size.y > 0.0 \
			and deed_rect.size.y > 0.0 and status_rect.size.y > 0.0 \
			and box.encloses(deed_rect) and box.encloses(status_rect) \
			and canvas.encloses(deed_rect) and canvas.encloses(status_rect)
		_check(inside, "frame -- the deed and status lines draw inside the canvas",
			"canvas=%s panel=%s deed=%s status=%s" % [str(canvas), str(box),
				str(deed_rect), str(status_rect)])

		# G6: the scene ring is NOT a row, and the board says where it is sold.
		_check(frame_panel.row_count() == 3,
			"frame -- a scene ring is not listed as a catalog row",
			"rows=%d" % frame_panel.row_count())
		_check(frame_panel.note_line().contains("world plot")
				and frame_panel.row_title_text("plot_haven_1") == "",
			"frame -- the board says a world plot is sold at its own ring",
			"note='%s' node=%s vis=%s world=%d authored=%d plots=%d" % [frame_panel.note_line(),
				str(frame_panel._note),
				str(frame_panel._note.visible) if frame_panel._note != null else "n/a",
				_svc.world_plot_count(), _svc.authored_plots().size(), _svc.get_plots().size()])

		# --- H. the second frame (round 104b) ------------------------------
		# H1: no row is cut. The list's viewport is as tall as its rows (to a cap),
		# and a wrapped sub line cannot be sheared off at the right edge.
		var view: Rect2 = frame_panel.scroll_rect().grow(1.0)
		var cut := 0
		var cut_detail := ""
		for row in record.plots:
			var pid_h := str(row.get("id", ""))
			var row_h: Rect2 = frame_panel.row_rect(pid_h)
			var sub_h: Rect2 = frame_panel.row_sub_rect(pid_h)
			if row_h.size.x <= 0.0 or sub_h.size.x <= 0.0 \
					or not view.encloses(row_h) or not view.encloses(sub_h):
				cut += 1
				cut_detail += " %s row=%s sub=%s view=%s" % [pid_h, str(row_h),
					str(sub_h), str(view)]
		_check(cut == 0, "frame -- no plot row is cut by the list's viewport",
			cut_detail if cut_detail != "" else "%d rows inside %s" % [record.plots.size(),
				str(frame_panel.scroll_rect())])

		# H2: the pane is sized by its CONTENT, not stretched to the canvas.
		var body_min: float = frame_panel.get_content().get_combined_minimum_size().y
		var pad: float = UIStyles.space("lg") * 2.0
		var box_h: float = frame_panel.panel_rect().size.y
		_check(box_h > 0.0 and box_h <= body_min + pad + 1.0
				and box_h < canvas.size.y * 0.75,
			"frame -- the panel is content-sized, not a canvas-height slab",
			"panel_h=%.1f content_min=%.1f pad=%.1f canvas_h=%.1f" % [box_h, body_min,
				pad, canvas.size.y])

		# H3: a locked Buy says WHY on the row, visibly, in the service's words.
		var lock_words: String = frame_panel.locked_reason_text(third_id)
		var lock_rect: Rect2 = frame_panel.locked_reason_rect(third_id)
		_check(lock_words.contains(wanted_refusal) and lock_rect.size.y > 0.0 \
				and frame_panel.panel_rect().grow(1.0).encloses(lock_rect),
			"frame -- a locked row carries the reason as VISIBLE text",
			"words='%s' wanted='%s' rect=%s panel=%s" % [lock_words, wanted_refusal,
				str(lock_rect), str(frame_panel.panel_rect())])

		# H4: a plot the purse CAN pay draws its Buy IN THE ROW. The button used
		# to be added only inside the locked branch, so an affordable plot showed
		# a price and no way to buy it.
		var rich := _body("housing_frame_rich", int(record.plots[2].get("price", 0)) + 500)
		frame_panel.set_player_body(rich)
		frame_panel.refresh()
		await process_frame
		await process_frame
		var rich_buy = frame_panel.buy_button(third_id)
		_check(rich_buy != null and rich_buy.get_parent() != null and not rich_buy.disabled \
				and frame_panel.locked_reason_text(third_id) == "",
			"frame -- an affordable plot draws a live Buy in its row",
			"buy=%s parent=%s disabled=%s locked='%s'" % [str(rich_buy),
				str(rich_buy.get_parent() if rich_buy != null else null),
				str(rich_buy.disabled if rich_buy != null else true),
				frame_panel.locked_reason_text(third_id)])
		# --- I. the third frame (round 105): the pane's skin ------------------
		# Back to the short purse: the locked branch is what this section grades.
		frame_panel.set_player_body(poor_body)
		frame_panel.refresh()
		await process_frame
		await process_frame

		# I1: the hint carries the command as ONE token, whichever way it wraps.
		var hint: Label = frame_panel.hint_label()
		var hint_text: String = hint.text if hint != null else ""
		_check(hint != null and hint.autowrap_mode == TextServer.AUTOWRAP_WORD \
				and hint_text.split(" ").has("/buildhouse"),
			"skin -- the hint wraps at WORDS and keeps /buildhouse in one piece",
			"hint='%s' mode=%s (WORD=%d, WORD_SMART=%d)" % [hint_text,
				str(hint.autowrap_mode if hint != null else -1),
				TextServer.AUTOWRAP_WORD, TextServer.AUTOWRAP_WORD_SMART])

		# I2/I3: EVERY wrapping label in the pane, not only the hint -- a smart
		# wrap anywhere is the same defect, and a token wider than its label is a
		# word that would be sheared or pushed out of the box.
		var labels: Array = frame_panel.wrapped_labels()
		var smart: Array = []
		var sheared: Array = []
		for label in labels:
			if label.autowrap_mode != TextServer.AUTOWRAP_WORD:
				smart.append("%s=%d" % [str(label.name), label.autowrap_mode])
			for bad in _wide_tokens(label):
				sheared.append("%s:%s" % [str(label.name), bad])
		_check(smart.is_empty() and not labels.is_empty(),
			"skin -- no label in the board wraps inside a word (all WORD)",
			"labels=%d smart=%s" % [labels.size(), str(smart)])
		_check(sheared.is_empty(),
			"skin -- every token fits the width its label was given",
			"sheared=%s" % str(sheared))

		# I4: a locked Buy is a CONTROL, not a word: an explicit disabled plate
		# from the palette, and the disabled text colour.
		var locked_buy = frame_panel.buy_button(third_id)
		var plate = locked_buy.get_theme_stylebox("disabled") if locked_buy != null else null
		var plate_ok: bool = plate is StyleBoxFlat \
			and (plate as StyleBoxFlat).border_width_top >= 1 \
			and (plate as StyleBoxFlat).bg_color == UIStyles.COLORS.background_dark
		var ink: Color = locked_buy.get_theme_color("font_disabled_color") if locked_buy != null else Color.TRANSPARENT
		_check(locked_buy != null and locked_buy.disabled and plate_ok \
				and ink == UIStyles.COLORS.text_disabled,
			"skin -- a locked Buy is drawn as a disabled control, not as text",
			"disabled=%s plate=%s bg=%s border=%d ink=%s" % [
				str(locked_buy.disabled if locked_buy != null else true), str(plate),
				str((plate as StyleBoxFlat).bg_color if plate is StyleBoxFlat else Color.TRANSPARENT),
				int((plate as StyleBoxFlat).border_width_top if plate is StyleBoxFlat else -1),
				str(ink)])

		# I5: the fill is the theme's ONE surface, so this board cannot drift
		# from every other panel's (the constant is the thing, not a literal).
		var fill: Color = frame_panel.panel_fill()
		_check(fill == UIStyles.COLORS.background,
			"skin -- the pane draws the theme's own panel surface",
			"fill=%s theme=%s alpha=%.2f" % [str(fill), str(UIStyles.COLORS.background),
				fill.a])

		# --- J. the AAA pass (2026-12-18): the skin vocabulary ----------------
		# The game's window theme, so a variation name resolves to the theme's
		# own box and ink (the earlier legs only needed the panel's own stylebox).
		UITheme.apply_root(root)
		frame_panel.open("housing_frame_poor")
		await process_frame
		await process_frame

		# J1: a fresh open shows the idle hint, in muted ink (not content ink).
		_check(frame_panel.status_line() == "Choose a plot and press Buy."
				and frame_panel._status.get_theme_color("font_color") == UIStyles.COLORS.text_secondary,
			"vocab -- a fresh open shows the idle status hint in muted ink",
			"status='%s' ink=%s" % [frame_panel.status_line(),
				str(frame_panel._status.get_theme_color("font_color"))])
		# J2: a refused Buy turns the line to the error ink, and a reopen clears
		# the old sentence back to the muted hint.
		frame_panel._on_buy_pressed(third_id)
		await process_frame
		_check(frame_panel.status_line().contains(wanted_refusal)
				and frame_panel._status.get_theme_color("font_color") == UIStyles.COLORS.error,
			"vocab -- a refused Buy turns the status line to the error ink",
			"status='%s' ink=%s" % [frame_panel.status_line(),
				str(frame_panel._status.get_theme_color("font_color"))])
		frame_panel.close()
		await process_frame
		frame_panel.open("housing_frame_poor")
		await process_frame
		await process_frame
		_check(frame_panel.status_line() == "Choose a plot and press Buy."
				and frame_panel._status.get_theme_color("font_color") == UIStyles.COLORS.text_secondary,
			"vocab -- reopening the board clears last visit's sentence",
			"status='%s' ink=%s" % [frame_panel.status_line(),
				str(frame_panel._status.get_theme_color("font_color"))])
		_check(int(frame_panel._status.get("accessibility_live")) == UIStyles.LIVE_ASSERTIVE,
			"vocab -- the status line is an assertive live region",
			"live=%s" % str(frame_panel._status.get("accessibility_live")))

		# J3: hints and metadata wear the MutedLabel vocabulary.
		var j_hint: Label = frame_panel.hint_label()
		var j_sub: Label = frame_panel.row_sub_label(third_id)
		_check(j_hint != null and j_hint.theme_type_variation == "MutedLabel"
				and j_sub != null and j_sub.theme_type_variation == "MutedLabel"
				and frame_panel._note.theme_type_variation == "MutedLabel",
			"vocab -- the hint, the note and the row metadata wear MutedLabel",
			"hint=%s sub=%s note=%s" % [str(j_hint.theme_type_variation if j_hint != null else "n/a"),
				str(j_sub.theme_type_variation if j_sub != null else "n/a"),
				str(frame_panel._note.theme_type_variation)])

		# J4: an affordable Buy is the theme's PrimaryButton and reaches the tap
		# floor (the default plate drew 39 px tall).
		frame_panel.set_player_body(rich)
		frame_panel.refresh()
		await process_frame
		await process_frame
		var j_buy = frame_panel.buy_button(third_id)
		_check(j_buy != null and j_buy.theme_type_variation == "PrimaryButton"
				and not j_buy.disabled and j_buy.size.y >= UIStyles.tap_floor() - 0.01,
			"vocab -- an affordable Buy wears PrimaryButton and reaches the tap floor",
			"var=%s h=%.1f floor=%.1f" % [str(j_buy.theme_type_variation if j_buy != null else "n/a"),
				j_buy.size.y if j_buy != null else -1.0, UIStyles.tap_floor()])
		frame_panel.queue_free()

	# --- F. the door -------------------------------------------------------
	_check(KeybindLaw.panel_for("open_housing") == "housing",
		"door -- the law routes 'open_housing' to the 'housing' panel",
		"panel=%s" % KeybindLaw.panel_for("open_housing"))
	_check(KeybindLaw.other_key("open_housing") == KEY_0,
		"door -- 0 is its key", "key=%d" % KeybindLaw.other_key("open_housing"))
	# `owner_of_key` skips SETTINGS rows only, so a row that lives in
	# OTHER_BINDINGS cannot ask it about itself. The law's own two doors answer
	# the real question: the key resolves to ONE action, and the whole table has
	# no duplicate (outside the deliberate SHARED_KEYS shares).
	_check(KeybindLaw.other_action_for_key(KEY_0) == "open_housing",
		"door -- the key resolves to housing and to nothing else",
		"action='%s'" % KeybindLaw.other_action_for_key(KEY_0))
	_check(KeybindLaw.duplicate_keys().is_empty(),
		"door -- no two bindings claim one key",
		"duplicates=%s" % str(KeybindLaw.duplicate_keys()))

	# --- K. the globe frame (T101 live pass) -------------------------------
	# Planar tree (no world_root_main node): identity basis under the root.
	var planar_plot: Dictionary = _svc.register_test_plot("probe_planar_frame", "zone_village_center", "housing_alice", Vector3(200, 0, 0), 12.0)
	var planar_node := Node3D.new()
	planar_node.name = "probe_planar_node"
	planar_node.position = Vector3(1.5, 0, 0)
	_svc._spawn_at(planar_node, planar_plot)
	_check(planar_node.get_parent() == root and planar_node.global_position.is_equal_approx(Vector3(201.5, 0, 0)),
		"frame -- planar tree: a spawned node lands at plot centre + offset under the root",
		"parent=%s pos=%s" % [str(planar_node.get_parent()), str(planar_node.global_position)])
	planar_node.queue_free()
	await process_frame

	# Globe tree: a world root 20 km west of the plot, the plot on its +X shell.
	var wroot := Node3D.new()
	wroot.name = "WorldRootProbe"
	wroot.add_to_group("world_root_main")
	root.add_child(wroot)
	wroot.position = Vector3(-20000, 0, 0)
	var gcenter := Vector3(10, 8, -5)
	var gfacing := Vector3(-1, -0.6, 0.4)  # toward the plaza; not unit, not square to up
	var gplot: Dictionary = _svc.register_plot("probe_globe_frame", "zone_village_center", gcenter, 10.0, 50000, "", gfacing)
	var gframe: Dictionary = _svc._plot_frame(gplot)
	var gup: Vector3 = (gcenter - wroot.position).normalized()
	var gfront: Vector3 = (gfacing - gup * gfacing.dot(gup)).normalized()
	var gbasis: Basis = gframe.get("basis", Basis.IDENTITY)
	_check(gframe.get("parent") == wroot,
		"globe frame -- the plot frame parents into the world root (rides the rebase)")
	_check(gbasis.y.is_equal_approx(gup) and gbasis.z.is_equal_approx(gfront)
			and gbasis.x.is_equal_approx(gup.cross(gfront)) and absf(gbasis.determinant() - 1.0) < 0.001,
		"globe frame -- +Y is the surface up at the centre, +Z the plot's facing, +X right-handed",
		"y=%s z=%s det=%.3f" % [str(gbasis.y.snapped(Vector3.ONE * 0.001)), str(gbasis.z.snapped(Vector3.ONE * 0.001)), gbasis.determinant()])
	_check(_svc._station_yard_seat(gplot, 0).is_equal_approx(Vector3(1.8, 0, 3.5))
			and _svc._station_yard_seat(gplot, 1).is_equal_approx(Vector3(3.3, 0, 3.5))
			and _svc._station_yard_seat(gplot, 2).is_equal_approx(Vector3(-1.8, 0, 3.5))
			and _svc._station_yard_seat(gplot, 3).is_equal_approx(Vector3(-3.3, 0, 3.5)),
		"yard -- four station seats flank the door path, 1.5 m in front of the default wall",
		"seats=%s %s %s %s" % [str(_svc._station_yard_seat(gplot, 0)), str(_svc._station_yard_seat(gplot, 1)),
			str(_svc._station_yard_seat(gplot, 2)), str(_svc._station_yard_seat(gplot, 3))])
	_check(_svc._free_station_slot({}) == 0
			and _svc._free_station_slot({"a": {"slot": 0}, "b": {"slot": 1}}) == 2
			and _svc._free_station_slot({"a": {"slot": 0}, "c": {"slot": 2}}) == 1,
		"yard -- a freed seat is reused by the next station")

	# A placed node takes the plot frame: upright on the planet, 3.5 m in front
	# of the centre (+Z), 1.8 m to its right (+X).
	var seat: Vector3 = _svc._station_yard_seat(gplot, 0)
	var snode := Node3D.new()
	snode.name = "station_probe_frame"
	snode.position = seat
	_check(_svc._spawn_at(snode, gplot), "globe frame -- a station spawns")
	_check(snode.get_parent() == wroot,
		"globe frame -- the placed station hangs off the world root")
	# 1 cm tolerance: global_position is float32 and the world root sits 20 km
	# from the origin, where one step is ~2 mm.
	_check(snode.global_position.distance_to(gcenter + gbasis * seat) < 0.01
			and snode.global_transform.basis.y.dot(gup) > 0.9999,
		"globe frame -- the station stands upright at the plot centre + turned yard offset",
		"pos=%s want=%s" % [str(snode.global_position.snapped(Vector3.ONE * 0.001)),
			str((gcenter + gbasis * seat).snapped(Vector3.ONE * 0.001))])
	var rel: Vector3 = snode.global_position - gcenter
	_check(absf(rel.dot(gbasis.z) - 3.5) < 0.001 and absf(rel.dot(gbasis.x) - 1.8) < 0.001
			and absf(rel.dot(gbasis.y)) < 0.001,
		"globe frame -- the station is 3.5 m in FRONT of the centre, 1.8 m right, on the ground plane",
		"front=%.3f right=%.3f up=%.3f" % [rel.dot(gbasis.z), rel.dot(gbasis.x), rel.dot(gbasis.y)])
	_check(_svc._find_placed_node("station_probe_frame") == snode,
		"globe frame -- removal lookup finds a node parented under the world root")

	# Floating-origin rebase: the world root and every stored centre move
	# together; a node under the root rides along and keeps its upright frame.
	var rdelta := Vector3(-42.0, 0.0, 17.0)
	var rbefore: Vector3 = snode.global_position
	wroot.position += rdelta
	_svc.shift_world_origin(rdelta)
	_check((gplot["center"] as Vector3).distance_to(gcenter + rdelta) < 0.01,
		"rebase -- shift_world_origin moves the stored plot centre with the world root",
		"center=%s" % str(gplot["center"]))
	_check(snode.global_position.distance_to(rbefore + rdelta) < 0.01
			and (_svc._plot_frame(gplot).get("basis", Basis.IDENTITY) as Basis).y.dot(gup) > 0.9999,
		"rebase -- the station rides the world root and keeps its upright frame",
		"pos=%s" % str(snode.global_position.snapped(Vector3.ONE * 0.001)))

	snode.queue_free()
	await process_frame
	_check(_svc._find_placed_node("station_probe_frame") == null,
		"globe frame -- a freed station no longer resolves")
	wroot.queue_free()
	await process_frame
	_svc._plots.erase("probe_globe_frame")
	_svc._plots.erase("probe_planar_frame")

	# Leave the shared store clean for the next run.
	StoreProbe.of(HOUSING_SVC).set_kv("housing:owned", {})
	_finish()
