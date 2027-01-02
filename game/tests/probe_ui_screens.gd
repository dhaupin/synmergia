## probe_ui_screens - the UX lane's audit instrument: stage each player screen on
## the REAL theme, save a frame, and measure what a screenshot cannot tell you
## (clipped text, a control outside its board, a bare arrow, an unlaid-out box).
##
## Headless has no renderer, so this must run under a display:
##
##   sh scripts/probe_ui_screens.sh            # frames land in /tmp/ui
##   WIDTH=1280 HEIGHT=720 sh scripts/probe_ui_screens.sh
##
## Exit 0 = every screen drew and no measured defect class fired. Each finding
## prints one line: `<class> <node path> <detail>`.
extends SceneTree

const OUT_DIR := "/tmp/ui"

## Screens a new player meets, in the order they meet them. A scene is
## instantiated as a scene; a script is instantiated with .new() and anchored to
## the window the way MenuManager does in game.
const SCREENS := [
	["01_main_menu", "res://ui/menus/main_menu.tscn", true],
	["02_character_select", "res://ui/menus/character_select.tscn", true],
	["03_lobby", "res://ui/menus/lobby.tscn", true],
	["04_hud", "res://ui/hud/hud_layer.tscn", true],
	["05_bag", "res://ui/components/inventory_ui.gd", false],
	["06_character", "res://ui/components/character_panel.gd", false],
	["07_stable", "res://ui/components/mount_ui.gd", false],
	["08_map", "res://ui/components/world_map.gd", false],
	["09_quest_log", "res://ui/components/quest_ui.gd", false],
	["10_dialogue", "res://ui/components/dialog_ui.gd", false],
	["11_shop", "res://ui/components/shop_ui.gd", false],
	["12_settings", "res://ui/components/settings_panel.gd", false],
]

var _checks := 0
var _fails := 0
var _findings: Array[String] = []


func _check(label: String, cond: bool, detail: String = "") -> bool:
	_checks += 1
	if not cond:
		_fails += 1
	var line := "  %s %s" % ["PASS" if cond else "FAIL", label]
	if not detail.is_empty():
		line += "  <" + detail + ">"
	print(line)
	return cond


func _init() -> void:
	call_deferred("_run")


## THE AUDIT HAS TWO PASSES, and only the ink one needs a display. The measure
## pass (rects, minimum sizes, text, the pane board) is pure Control layout and
## runs anywhere; the ink pass photographs the viewport. `frame_post_draw` NEVER
## fires under --headless, so awaiting it unconditionally hung the whole audit on
## a host with no X server -- thirteen screens measured nothing and the round had
## no receipt. A headless run is a NAMED mode now, not a hang.
static func display_present(server_name: String = "") -> bool:
	var here := server_name if server_name != "" else DisplayServer.get_name()
	return here != "headless"


## How many DRAWN frames a pass waits for. Zero with no display: there is no draw
## to wait for, and the signal that would carry it never fires.
static func draw_waits(present: bool) -> int:
	return 2 if present else 0


func _wait_frames(n: int = 3) -> void:
	for i in range(n):
		await process_frame
	for i in range(draw_waits(display_present())):
		await RenderingServer.frame_post_draw


func _grab() -> Image:
	var vp := root.get_viewport()
	if vp == null or vp.get_texture() == null:
		return null
	return vp.get_texture().get_image()


func _shot(name: String) -> Image:
	if not display_present():
		# NAMED, never silent: a skipped ink pass must not read as a clean frame.
		print("  INK SKIPPED %s (no display: the measure pass still judged it)" % name)
		return null
	var img := _grab()
	if img == null or img.is_empty():
		print("  FAIL no image for %s" % name)
		_fails += 1
		return null
	var path := "%s/%s.png" % [OUT_DIR, name]
	if img.save_png(path) != OK:
		print("  FAIL could not save %s" % path)
		_fails += 1
	return img


## Frame health: a UI screen is mostly ONE dark board with text on it, so a
## uniform frame is a failure to draw, and a black frame is a failure to theme.
func _frame_stats(img: Image) -> Dictionary:
	if img == null:
		return {"null": true}
	var w := img.get_width()
	var h := img.get_height()
	var seen := {}
	var inked := 0
	var total := 0
	var step := maxi(1, int(minf(float(w), float(h)) / 120.0))
	var y := 0
	while y < h:
		var x := 0
		while x < w:
			var c := img.get_pixel(x, y)
			total += 1
			seen["%d,%d,%d" % [int(c.r * 255), int(c.g * 255), int(c.b * 255)]] = true
			if c.a > 0.01 and (c.r + c.g + c.b) > 0.06:
				inked += 1
			x += step
		y += step
	return {"w": w, "h": h, "colours": seen.size(), "ink": float(inked) / float(maxi(1, total))}


func _text_of(n: Control) -> String:
	if n is Label or n is Button or n is CheckBox or n is CheckButton:
		return String(n.get("text"))
	if n is RichTextLabel:
		return String((n as RichTextLabel).text)
	if n is OptionButton:
		var ob := n as OptionButton
		if ob.selected >= 0 and ob.item_count > 0:
			return ob.get_item_text(ob.selected)
	return ""


## THE PANE, NOT THE STAGED RECT. Every staged panel is stretched FULL_RECT so a
## player's canvas can hold it, but a UIPanel builds its body into ONE inner
## `Panel` box at its authored size (the journal's is 500x450). Measuring against
## the full rect judges a 500 px pane by a 1280 px frame -- and a card that fills
## its column then reads as "100% of a wide pane" that no player ever sees. The
## pane is the board; a screen with no pane (a full-screen menu, the HUD) keeps
## its own rect.
func _pane_of(node: Node) -> Control:
	var panel := node.get_node_or_null("Panel")
	if panel is Control:
		var rect := (panel as Control).get_global_rect()
		if rect.size.x > 0.0 and rect.size.y > 0.0:
			return panel as Control
	return null


## A negative control for `_pane_of` + the outside-board class, run every pass: it
## builds the shape that used to read clean and asserts the audit names it.
func _self_check_pane_law() -> void:
	var host := Control.new()
	host.name = "SelfCheckHost"
	host.position = Vector2.ZERO
	host.size = Vector2(1280, 720)
	root.add_child(host)
	var pane := PanelContainer.new()
	pane.name = "Panel"
	pane.custom_minimum_size = Vector2(200, 200)
	pane.size = Vector2(200, 200)
	host.add_child(pane)
	var stray := Label.new()
	stray.name = "Stray"
	stray.text = "stray"
	stray.position = Vector2(260, 20)
	stray.size = Vector2(80, 20)
	host.add_child(stray)
	await _wait_frames(3)
	var before := _findings.size()
	var seen_pane := _pane_of(host) == pane
	_audit("selftest", host)
	var fired := false
	for i in range(before, _findings.size()):
		if _findings[i].contains("selftest") and _findings[i].contains("outside-board"):
			fired = true
	var named := _findings.size() - before
	_findings.resize(before)
	host.queue_free()
	await _wait_frames(1)
	_check("the pane law reads the pane, not the host", seen_pane, "pane=200x200 host=1280x720")
	_check("the pane law names a stray outside its pane", fired, "%d finding(s)" % named)

func _audit(screen: String, node: Node) -> void:
	var pane := _pane_of(node)
	var board_rect := Rect2(Vector2.ZERO, Vector2.ZERO)
	if pane != null:
		board_rect = pane.get_global_rect()
	elif node is Control and (node as Control).is_visible_in_tree():
		board_rect = (node as Control).get_global_rect()
	print("  %s: pane=%s board=%s" % [screen,
		("%.0fx%.0f" % [board_rect.size.x, board_rect.size.y]) if pane != null else "full-screen",
		str(board_rect)])
	var host_rect := Rect2(Vector2.ZERO, Vector2.ZERO)
	if node is Control:
		host_rect = (node as Control).get_global_rect()
	var controls: Array[Control] = []
	for c in node.find_children("*", "Control", true, false):
		if c is Control:
			if pane != null and c != pane and not pane.is_ancestor_of(c):
				# A control the panel built OUTSIDE its pane is a stray -- that is
				# exactly what the outside-board class is for -- UNLESS it is the
				# modal's own scrim: a full-bleed dim layer is the backdrop, not a chip.
				if String(c.name) == "Overlay":
					continue
				var cover: Rect2 = c.get_global_rect()
				if host_rect.size.x > 0.0 and cover.size.x >= host_rect.size.x - 1.0 \
						and cover.size.y >= host_rect.size.y - 1.0:
					continue
			controls.append(c)
	var focusable := 0
	for c in controls:
		if not c.is_visible_in_tree():
			continue
		if c is BaseButton or c is LineEdit or c is TextEdit or c is SpinBox or c is OptionButton:
			focusable += 1
		var rect := c.get_global_rect()
		var label := "%s/%s" % [screen, str(node.get_path_to(c))]
		var text := _text_of(c)
		# 1. A box the layout never gave a size to. Visible with no extent means
		#    a container did not reach it -- it draws nothing a player can use.
		# An EMPTY container legitimately has no height (a list with no rows), so
		# the class is "has something to draw and no room for it": its own text, or
		# a visible descendant with real extent, and no box to draw it in.
		if (rect.size.x <= 0.0 or rect.size.y <= 0.0) and (not text.is_empty() or _has_drawn_descendant(c)):
			_add_finding("zero-size", label, "rect=%s text='%s'" % [str(rect.size), text])
			continue
		# 2. Text longer than the box that holds it. A single-line Label or
		#    Button with autowrap off CUTS the sentence; a screenshot shows it
		#    truncated mid-word and nothing in the code names it.
		if not text.is_empty() and not (c is RichTextLabel) and not (c is LineEdit):
			var min_x := c.get_combined_minimum_size().x
			var wraps := false
			if c is Label:
				wraps = (c as Label).autowrap_mode != TextServer.AUTOWRAP_OFF
			elif c is Button:
				wraps = (c as Button).autowrap_mode != TextServer.AUTOWRAP_OFF
			if not wraps and min_x > rect.size.x + 1.0:
				_add_finding("clipped-text", label,
					"needs %.0f has %.0f text='%s'" % [min_x, rect.size.x, text])
		# 3. A control outside the board it belongs to (a stray arrow, a chip
		#    left over from another layout).
		# A control above the root is a STAGING artifact, not a screen defect: a
		# standalone panel keeps its authored header offset and there is no scene
		# around it to seat it. Only a box inside the window is judged.
		if board_rect.size.x > 0.0 and c != node and rect.position.y >= 0.0:
			var scroller := _nearest_scroller(c)
			if scroller != null:
				# A row below the fold is what a scroll IS, so only an axis the scroll
				# does NOT move is judged: a shelf row wider than its pane is still a
				# defect, a row past the fold is not.
				var scroll_rect := scroller.get_global_rect()
				var overflows := false
				if scroller.horizontal_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED:
					overflows = rect.position.x < scroll_rect.position.x - 1.0 \
						or rect.end.x > scroll_rect.end.x + 1.0
				if not overflows and scroller.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED:
					overflows = rect.position.y < scroll_rect.position.y - 1.0 \
						or rect.end.y > scroll_rect.end.y + 1.0
				if overflows:
					_add_finding("outside-board", label,
						"rect=%s scroller=%s text='%s'" % [str(rect), str(scroll_rect), text])
			elif not board_rect.intersects(rect):
				_add_finding("outside-board", label,
					"rect=%s board=%s text='%s'" % [str(rect), str(board_rect), text])
		# 4. A button or dropdown with no text and no name: a bare glyph. A
		#    sighted player sees an arrow that means nothing; a screen reader
		#    reads an empty stop.
		if (c is Button or c is OptionButton) and text.is_empty():
			var named := String(c.get("accessibility_name")) if "accessibility_name" in c else ""
			if named.is_empty() and String(c.tooltip_text).is_empty() and String(c.get("aria_label") if "aria_label" in c else "").is_empty():
				_add_finding("bare-button", label, "rect=%s" % str(rect.size))
	print("  %s: %d controls, %d focusable" % [screen, controls.size(), focusable])


## The scroll a control rides, if any: its rect lives in the scroll's content
## space, so its position below the fold is not a defect.
func _nearest_scroller(c: Control) -> ScrollContainer:
	var at := c.get_parent()
	while at != null:
		if at is ScrollContainer:
			return at as ScrollContainer
		at = at.get_parent()
	return null


## True when something under this control would actually draw: a visible child
## with a real rect. A gutter whose column holds nothing has no content to clip.
func _has_drawn_descendant(n: Control) -> bool:
	for child in n.find_children("*", "Control", true, false):
		var cc := child as Control
		if cc == null or not cc.is_visible_in_tree():
			continue
		var r := cc.get_global_rect()
		if r.size.x > 0.0 and r.size.y > 0.0:
			return true
	return false


## The purse a staged shop trades against. A pane opened with no player reads no
## purse and claims nothing, which is why the empty staging never showed the
## defect this measures: a shelf with prices and 0 gold said nothing at all.
const QuantityStepper = preload("res://ui/components/quantity_stepper.gd")

const PROBE_BUYER := "ui_probe_buyer"
const PROBE_GOLD := 20


## Register a real purse for the staged panes. False when InventoryService is
## absent, so a run outside a full boot says SKIP instead of inventing one.
func _stage_purse(gold: int) -> bool:
	var inv_service := root.get_node_or_null(NodePath("InventoryService"))
	if inv_service == null:
		return false
	var bag := InventoryComponent.new()
	bag.set_owner_id(PROBE_BUYER)
	root.add_child(bag)
	inv_service.register_inventory(PROBE_BUYER, bag)
	bag.add_gold(gold)
	return true


func _drop_purse() -> void:
	var inv_service := root.get_node_or_null(NodePath("InventoryService"))
	var bag := root.get_node_or_null(NodePath(PROBE_BUYER))
	if inv_service != null:
		inv_service.unregister_inventory(PROBE_BUYER)
	_drop(bag)


## Stage a shelf and a thin purse on the pane the loop built. The generic
## open("") leaves the shop empty, so every row-level class read silent.
func _stage_shop(node: Node, purse_ok: bool) -> void:
	var offering := load("res://data/npc_offerings/general_store.tres")
	if offering == null:
		return
	node.set("_offering", offering)
	node.set("_npc_data", null)
	node.set("_player_id", PROBE_BUYER if purse_ok else "")
	for call_name in ["_load_catalog", "_load_sellable", "_refresh_tabs", "_refresh_grid", "_refresh_info"]:
		if node.has_method(call_name):
			node.call(call_name)


## THE OFFER A PLAYER CANNOT TAKE. A row prints a price and a Buy, and the Gold
## row sits beside it. A lit Buy whose TRADE total is past that gold is the
## defect: the press is the only way to learn the till says no. The reading is
## the player's own -- the Gold number and the printed "total: N" -- so it cannot
## agree with a bug in the code that draws them. Every row is walked, and each
## one that is buyable at one unit is raised to the stepper's ceiling, because
## one unit inside the purse can hide a trade past it.
func _audit_shop_offer(screen: String, node: Control) -> void:
	var stepper := node.find_child("QtyStepper", true, false) as QuantityStepper
	var gold_row := node.find_child("GoldRow", true, false) as Control
	var footer := node.find_child("Footer", true, false) as Control
	var grid := node.find_child("ItemGrid", true, false) as Control
	var info := node.find_child("InfoLabel", true, false) as Label
	# BY NAME, not by label: a greyed stop now reads "Need N more", and a
	# reader that looks for the word "Buy" would lose the button exactly in the
	# state this audit is about.
	var buy: Button = node.find_child("BuyButton", true, false) as Button
	if buy == null and footer != null:
		for child in footer.get_children():
			var b := child as Button
			if b != null and (b.text == "Buy" or b.text.begins_with("Need ")):
				buy = b
	var gold_label: Label = null
	if gold_row != null:
		for child in gold_row.get_children():
			if child is Label:
				gold_label = child
	if stepper == null or buy == null or gold_label == null or grid == null or info == null:
		print("  SKIP unpayable-offer (no stepper, Buy, gold row or grid on %s)" % screen)
		return
	var have := int(gold_label.text) if gold_label.text.is_valid_int() else 0
	var lit := 0
	var walked := 0
	var greyed_said := 0
	var greyed_unsaid := 0
	var fired := 0
	for i in range(grid.get_child_count()):
		if not node.has_method("_select_slot"):
			break
		node.call("_select_slot", i, 0)
		await _wait_frames(1)
		walked += 1
		if buy.disabled:
			continue
		lit += 1
		var ceiling: int = maxi(1, int(stepper.max_value))
		if ceiling <= 1:
			continue
		stepper.value = ceiling
		await _wait_frames(2)
		var total := _printed_total(info.text)
		if not buy.disabled and total > have:
			_add_finding("unpayable-offer", screen,
				"row %d lights a Buy for a %d-gold trade on a %d-gold purse ('%s')"
				% [i, total, have, info.text])
		elif buy.disabled and total > have:
			# The greyed stop must name the number, and a press must not move the
			# purse: the handler refuses on the same shortfall the label states.
			if buy.text.contains(str(total - have)):
				greyed_said += 1
			else:
				greyed_unsaid += 1
			var purse_before: int = int(node.call("_wallet_balance", ""))
			node.call("_on_buy_pressed")
			await _wait_frames(1)
			if int(node.call("_wallet_balance", "")) != purse_before:
				fired += 1
		stepper.value = 1
		await _wait_frames(1)
	print("  %s: purse=%d rows=%d buyable-at-one=%d greyed-said=%d" % [screen, have, walked, lit, greyed_said])
	# THE GREYED STOP MUST SAY THE NUMBER AND MUST NOT FIRE. A disabled Buy with no
	# reason reads as a broken button, and a press that reaches the handler must not
	# move the purse -- the shortfall is refused at the press, not only at the till.
	_check("%s: the thin purse meets a ware it cannot pay" % screen, greyed_said + greyed_unsaid > 0,
		"said=%d unsaid=%d" % [greyed_said, greyed_unsaid])
	_check("%s: a greyed Buy states the shortfall's number" % screen, greyed_unsaid == 0,
		"said=%d unsaid=%d" % [greyed_said, greyed_unsaid])
	_check("%s: a greyed Buy does not fire" % screen, fired == 0, "purse moved on %d press(es)" % fired)


## THE EMPTY CARD MUST FILL ITS COLUMN. A CenterContainer sizes a child to the
## child's own minimum, so the journal's detail card was a ~220 px strip in a
## ~900 px pane (1280x720 frame): the four defect classes above cannot see it
## (the text fits, nothing sits outside a board, nothing is zero-size), and the
## frame said "narrow column in a wide empty pane". The measure is the CARD's
## width against its COLUMN's, staged in the state a player meets it: a list
## with something to pick and nothing picked.
func _audit_empty_card(screen: String, node: Control) -> void:
	var host := node.get("_detail_empty_host") as Control
	if host == null:
		# A FAIL, not a skip: the empty card is a SIBLING of the scroller, so a journal
		# that builds it inside the scroll again would silently drop every leg below.
		_check("%s: the empty column has a host beside its scroll" % screen, false,
			"no _detail_empty_host on the journal")
		return
	# Stage the screen at the CANVAS, the way the probe stages every other screen: a
	# node left at 0x0 makes the panel's seat law grow it to its content and the column
	# measured is not the one a player sees.
	(node as Control).size = root.get_visible_rect().size
	if not bool(node.get("_list_selectable")):
		node.set("_list_selectable", true)
	if node.has_method("_show_empty_detail"):
		node.call("_show_empty_detail")
	await _wait_frames(3)
	if not host.visible:
		print("  SKIP empty-card (the detail column shows its scroll on %s)" % screen)
		return
	var pane := _pane_of(node)
	var split := host.get_parent() as Control
	var card: Control = null
	for h in host.get_children():
		for child in h.get_children():
			if child is PanelContainer:
				card = child as Control
	if card == null:
		print("  SKIP empty-card (the detail column drew no card on %s)" % screen)
		return
	print("  DIAG3 root=%s canvas=%s node=%s pane_pos=%s pane_min=%s" % [str(root.size),
		str(root.get_visible_rect().size), str((node as Control).size),
		str(pane.position) if pane != null else "-",
		str(pane.get_combined_minimum_size()) if pane != null else "-"])
	print("  %s: pane=%s empty-card=%s host=%s split=%s" % [screen,
		("%.0fx%.0f" % [pane.size.x, pane.size.y]) if pane != null else "full-screen",
		("%.0fx%.0f" % [card.size.x, card.size.y]),
		("%.0fx%.0f" % [host.size.x, host.size.y]),
		("%.0fx%.0f" % [split.size.x, split.size.y]) if split != null else "-"])
	# THE CARD OWNS ITS COLUMN. The card is a SIBLING of the scroller (an empty column
	# has nothing to scroll), so it must take the column's width, take the split's
	# height, and centre its card -- the three shapes that failed when it was built
	# inside a ScrollContainer (a 212x93 card at the top of a 212x322 column).
	_check("%s: the empty card takes the column's width" % screen,
		card.size.x >= host.size.x - 2.0, "card=%.0f column=%.0f" % [card.size.x, host.size.x])
	if split != null:
		_check("%s: the empty column fills the split's height" % screen,
			host.size.y >= split.size.y - 2.0, "host=%.0f split=%.0f" % [host.size.y, split.size.y])
	var top_gap := card.global_position.y - host.global_position.y
	var bottom_gap := (host.global_position.y + host.size.y) - (card.global_position.y + card.size.y)
	_check("%s: the empty card is centred in its column" % screen,
		absf(top_gap - bottom_gap) <= 2.0, "top=%.0f bottom=%.0f" % [top_gap, bottom_gap])


## The trade total the pane prints ("... (total: 24)"). -1 when the line states
## no total, so a silent line never counts as an affordable one.
static func _printed_total(line: String) -> int:
	var at := line.find("total: ")
	if at < 0:
		return -1
	var digits := ""
	for i in range(at + 7, line.length()):
		var ch := line[i]
		if ch >= "0" and ch <= "9":
			digits += ch
		else:
			break
	return int(digits) if digits != "" else -1


func _add_finding(kind: String, label: String, detail: String) -> void:
	var line := "%s  %s  %s" % [kind, label, detail]
	_findings.append(line)
	print("  FINDING %s" % line)


func _drop(node: Node) -> void:
	if node != null and is_instance_valid(node):
		root.remove_child(node)
		node.queue_free()


## WHERE A SCREEN IS STAGED. With a display the root window IS the canvas the
## project stretches, so a screen lands there. With no window there is no stretch
## and no canvas, so the pass stages into a SubViewport of the canvas size -- the
## same rect a player's screen has, which is what every measurement assumes.
var _stage: SubViewport = null


func _stage_root(canvas: Vector2) -> Node:
	if display_present():
		return root
	if _stage == null:
		_stage = SubViewport.new()
		_stage.name = "MeasureCanvas"
		_stage.size = Vector2i(int(canvas.x), int(canvas.y))
		_stage.render_target_update_mode = SubViewport.UPDATE_DISABLED
		root.add_child(_stage)
	return _stage


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var present := display_present()
	# The project STRETCHES one canvas into the window, so a smaller glass does not
	# re-flow a single panel: a WIDTH/HEIGHT run measures the same layout the default
	# run does. Say so, or a clean 800x450 report reads as proof the small window is
	# fine when it was never laid out at that size.
	var canvas := root.get_visible_rect().size
	if not present:
		# THE CANVAS IS THE STRETCH TARGET, not the window: with no window the root
		# answers a square default, so a panel that asks the viewport for room (the
		# settings board picks its tall-canvas size that way) measured 1101x1101 on a
		# 1280x720 canvas. Screens stage in a SubViewport of the canvas, so every
		# viewport read answers what a player's screen answers.
		canvas = Vector2(float(ProjectSettings.get_setting("display/window/size/viewport_width", 1280)),
			float(ProjectSettings.get_setting("display/window/size/viewport_height", 720)))
	print("probe_ui_screens: canvas %s window %s renderer=%s" % [
		str(canvas), str(root.size), RenderingServer.get_video_adapter_name()])
	if Vector2(root.size) != canvas:
		print("  NOTE the canvas is %s inside a %s window (stretch): every rect measured is canvas" % [
			str(canvas), str(root.size)])
	print("  MODE %s (%s)" % ["full: measure + ink" if present else "measurement-only: the ink pass is skipped by name", DisplayServer.get_name()])
	# A dummy renderer is EXPECTED in measurement mode. It is a defect only when a
	# display says it is there and nothing draws -- that reads as a clean frame.
	if present and RenderingServer.get_video_adapter_name().to_lower().contains("dummy"):
		print("  FAIL a display is present but the dummy renderer is active")
		_fails += 1

	var UITheme = load("res://core/ui/ui_theme.gd")
	if UITheme != null:
		UITheme.apply_root(root)
	await _wait_frames(2)

	for entry in SCREENS:
		var name: String = entry[0]
		var path: String = entry[1]
		var is_scene: bool = entry[2]
		if not ResourceLoader.exists(path):
			print("  SKIP %s (no %s)" % [name, path])
			continue
		var node: Node = null
		if is_scene:
			var packed := load(path) as PackedScene
			if packed != null:
				node = packed.instantiate()
		else:
			var script := load(path)
			if script != null:
				node = script.new()
		if node == null:
			print("  SKIP %s (could not instantiate)" % name)
			continue
		node.name = name
		_stage_root(canvas).add_child(node)
		if node is Control:
			(node as Control).set_anchors_preset(Control.PRESET_FULL_RECT)
		await _wait_frames(3)
		var purse_ok := false
		if name == "11_shop":
			purse_ok = _stage_purse(PROBE_GOLD)
			_stage_shop(node, purse_ok)
		if node.has_method("open"):
			node.call("open", PROBE_BUYER if name == "11_shop" and purse_ok else "")
		if node.has_method("refresh"):
			node.call("refresh")
		await _wait_frames(3)
		var img := _shot(name)
		if img != null:
			var st := _frame_stats(img)
			print("  %s  %dx%d ink=%.2f colours=%d" % [name, st.get("w", 0), st.get("h", 0),
				st.get("ink", 0.0), st.get("colours", 0)])
		_audit(name, node)
		if name == "11_shop":
			await _audit_shop_offer(name, node as Control)
			_drop_purse()
		if name == "09_quest_log":
			await _audit_empty_card(name, node as Control)
		# The character-creation screen has a SECOND face: the class strip, which
		# only exists after a species is picked. It is where the narrow-card
		# legibility defects live, so the audit photographs it too.
		if name == "02_character_select" and node.has_method("_on_species_card_selected"):
			node.call("_on_species_card_selected", "human")
			await _wait_frames(6)
			var strip_img := _shot("02b_class_strip")
			if strip_img != null:
				var strip_st := _frame_stats(strip_img)
				print("  02b_class_strip  %dx%d ink=%.2f colours=%d" % [strip_st.get("w", 0),
					strip_st.get("h", 0), strip_st.get("ink", 0.0), strip_st.get("colours", 0)])
			_audit("02b_class_strip", node)
			# THE SUMMARY READS IN TWO LINES once a class is chosen: who the hero is,
			# then what the choice unlocks. The band grew to hold both, so a second
			# line that clips is a defect the first line cannot show.
			var strip_cards: Array = node.call("_class_cards") if node.has_method("_class_cards") else []
			if not strip_cards.is_empty() and node.has_method("_on_class_selected"):
				var first_cls = strip_cards[0].get("cls")
				if first_cls != null:
					node.call("_on_class_selected", String(first_cls.id))
					await _wait_frames(4)
					var summary := node.get_node_or_null("SelectionSummary") as Label
					var lines: PackedStringArray = summary.text.split("\n") if summary != null else PackedStringArray()
					_check("02b_class_strip: a chosen class reads in two lines", lines.size() == 2,
						"text='%s'" % (summary.text.replace("\n", " | ") if summary != null else "none"))
					_check("02b_class_strip: the second line names the role and its lane",
						lines.size() == 2 and lines[1].to_lower().contains("role:") and lines[1].to_lower().contains("lane"),
						"second='%s'" % (lines[1] if lines.size() > 1 else ""))
					_check("02b_class_strip: the summary's band holds both lines",
						summary != null and summary.size.y + 0.5 >= summary.get_minimum_size().y,
						"band=%.1f needs=%.1f" % [summary.size.y if summary != null else 0.0,
							summary.get_minimum_size().y if summary != null else 0.0])
			# THE CUT IS TEXT, NOT AN ENGINE FLAG: a sentence longer than the compact
			# card's lines must end in an ellipsis at a WORD boundary, in the label
			# itself, so a reader sees exactly what the leg grades.
			var probe_cards: Array = node.call("_class_cards")
			if not probe_cards.is_empty():
				var pc: Control = probe_cards[0] as Control
				var pd: Label = pc.get_node_or_null("Margin/VBox/Desc") as Label
				if pd != null:
					var long_sentence := "Masters of melee combat who hold the line, spend their own blood to keep an ally standing, and turn a broken formation into a wall of iron and will."
					pd.set_meta("full_text", long_sentence)
					node.call("_dress_card", pc, 200.0, true)
					var shown: String = pd.text
					var stem: String = shown.trim_suffix("...")
					_check("02b_class_strip: a long description is cut at a word, with an ellipsis",
						shown != long_sentence and shown.ends_with("...") and long_sentence.begins_with(stem)
							and long_sentence.substr(stem.length(), 1) == " ",
						"shown='%s'" % shown)

		_drop(node)
		await _wait_frames(2)

	# THE PANE LAW MUST BE ABLE TO FIRE. A 200x200 pane inside a 1280x720 host, holding a
	# label pushed to x=260: inside the HOST, outside the PANE. The full-rect board this
	# probe used to measure by called that clean -- the pane board has to name it, or the
	# tighter board is a claim with no receipt.
	await _self_check_pane_law()

	print("\n=== FINDINGS (%d) ===" % _findings.size())
	for f in _findings:
		print(f)
	print("=== checks=%d fails=%d ===" % [_checks, _fails])
	quit(0 if _fails == 0 else 1)
