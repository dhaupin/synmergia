## test_lobby_select_panel - AAA UI pass 10 gate for the character lobby
## (LobbyUI) and the character creation screen (CharacterSelect).
##
## The lobby was built as raw Buttons and wrapped Labels on a board that never
## seated itself (top-left corner over the HUD) and whose tabs could grow past
## the 800x450 clamp. Pass 10 seats the board (centred on 1280x720, clamped to
## the 92% box on 800x450), puts each tab in ONE DragScroll body, dresses every
## action in a theme variation at the tap floor, names each action for a screen
## reader, and shows a caption line for an empty list.
##
## Character select: both step headers take the shared TitleLabel variation,
## species cards are PrimaryButton CTAs, the picked class card draws a
## gold-bordered sheet and says "Selected", a "Change Species" door returns to
## the species strip (and resets the class pick), and the bottom-bar summary is
## a polite live region that speaks the exact pick.
##
## Run: godot --headless --path game --script res://tests/test_lobby_select_panel.gd
## Exit 0 = every leg observed. Failures print FAIL lines and exit 1.
extends SceneTree

## The summary's two lines, built from the SAME schema words the panel reads
## (`CharacterClass.role_label` / `identity_verb`): line one is the pick, line
## two is what it unlocks. A test that hard-codes a class's lane would pass
## while a re-authored class moved the panel.
func _lane_law(cls) -> String:
	var role_i: int = int(cls.role)
	var verb: String = CharacterClass.identity_verb(role_i)
	var lane: String = CharacterClass.role_label(role_i)
	return ("Role: %s -- the %s lane" % [lane, verb]) if verb != "" else ("Role: %s" % lane)


func _summary_law(cls) -> String:
	return "Selected: Human %s\n%s" % [str(cls.display_name), _lane_law(cls)]

const LOBBY_SCRIPT := "res://ui/components/lobby_ui.gd"
const SELECT_SCENE := "res://ui/menus/character_select.tscn"
const UIStyles := preload("res://ui/components/ui_styles.gd")

var _pass := 0
var _fail := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(cond: bool, what: String, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  ok    %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fail += 1
		print("  FAIL  %s%s" % [what, ("  (" + detail + ")") if detail != "" else ""])


func _finish() -> void:
	print("lobby_select_panel: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _floor() -> float:
	return maxf(36.0, UIStyles.tap_floor())


func _run() -> void:
	root.content_scale_size = Vector2i(1280, 720)
	root.size = Vector2i(1280, 720)
	await _frames(2)

	await _test_lobby()
	await _test_character_select()

	root.content_scale_size = Vector2i(1280, 720)
	root.size = Vector2i(1280, 720)
	await _frames(2)
	_finish()


## Every visible Button in the tree must wear a theme variation; OptionButton,
## CheckButton and shared widget stops are other owners.
func _unvaried_buttons(node: Node, out: Array) -> void:
	for child in node.get_children():
		if child is Button and not (child is OptionButton) and not (child is CheckButton):
			var btn := child as Button
			var parent := btn.get_parent()
			# CloseButton is the base UIPanel header chip (its own law, not the
			# lobby's); the shared QuantityStepper owns its two stops through the
			# default Button variation, so they are not lobby buttons.
			var parent_script := str(parent.get_script().resource_path) if parent != null and parent.get_script() != null else ""
			var shared_owned: bool = parent_script.ends_with("quantity_stepper.gd")
			var engine_owned: bool = String(btn.name).begins_with("@") or parent is TabBar \
				or String(btn.name) == "CloseButton" or shared_owned
			if not engine_owned and String(btn.theme_type_variation) == "":
				out.append(String(btn.name))
		_unvaried_buttons(child, out)


func _lobby_btn(ui: Node, node_name: String) -> Button:
	return ui.find_child(node_name, true, false) as Button


func _label_named(ui: Node, node_name: String) -> Label:
	return ui.find_child(node_name, true, false) as Label


func _find_by_name(node: Node, node_name: String) -> Array:
	var out: Array = []
	for child in node.get_children():
		if String(child.name) == node_name:
			out.append(child)
		out.append_array(_find_by_name(child, node_name))
	return out


# ---------------------------------------------------------------------------
# Lobby (LobbyUI)
# ---------------------------------------------------------------------------

func _test_lobby() -> void:
	var script: Script = load(LOBBY_SCRIPT)
	_check(script != null, "the lobby panel script loads")
	if script == null:
		return
	var ui = script.new()
	root.add_child(ui)
	await _frames(4)
	ui.open("")
	await _frames(4)

	var panel := ui.get_node_or_null("Panel") as PanelContainer
	_check(panel != null, "the lobby builds its standard Panel shell")
	if panel == null:
		ui.queue_free()
		return

	# --- Seat and centring at 1280x720 ---
	var canvas := Rect2(Vector2.ZERO, Vector2(1280, 720))
	var rect: Rect2 = panel.get_global_rect()
	_check(canvas.encloses(rect), "the board sits inside the 1280x720 canvas", str(rect))
	_check(absf(rect.get_center().x - 640.0) <= 2.0 and absf(rect.get_center().y - 360.0) <= 2.0,
		"the board is centred in the canvas (it used to draw at the top-left corner)",
		"centre=%s rect=%s" % [str(rect.get_center()), str(rect)])
	_check(absf(rect.size.x - 560.0) <= 1.0 and absf(rect.size.y - 540.0) <= 1.0,
		"the board takes its authored 560x540 size on 1280x720", str(rect.size))

	# --- Header ---
	var title := ui.get_node_or_null("Panel/Main/Header/Title") as Label
	_check(title != null and title.text == "The Lobby"
			and String(title.theme_type_variation) == "TitleLabel",
		"the header reads 'The Lobby' in the TitleLabel variation",
		title.text if title != null else "<no title>")
	var close_btn := ui.get_node_or_null("Panel/Main/Header/CloseButton") as Button
	_check(close_btn != null and String(close_btn.get("accessibility_name")) == "Close The Lobby",
		"the header carries the named close chip",
		String(close_btn.get("accessibility_name")) if close_btn != null else "<none>")

	# --- Four tab pages, each one DragScroll body, under the shared TabBar ---
	var tab_bar := ui.get_node_or_null("Panel/Main/TabBar") as HBoxContainer
	_check(tab_bar != null, "the panel carries the shared TabBar row")
	if tab_bar == null:
		ui.queue_free()
		return
	_check(tab_bar.get_child_count() == 4, "the lobby keeps its four tabs", str(tab_bar.get_child_count()))
	var want_titles: Array = ["Bouts", "Duels", "LFG", "People"]
	var want_scrolls: Array = ["BoutsScroll", "DuelsScroll", "LfgScroll", "PeopleScroll"]
	var tabs_ok := true
	var tabs_group: ButtonGroup = null
	for i in range(mini(tab_bar.get_child_count(), 4)):
		var stop := tab_bar.get_child(i) as Button
		_check(stop != null and stop.text.strip_edges() == str(want_titles[i]),
			"tab %d is titled %s" % [i, str(want_titles[i])], stop.text if stop != null else "<no stop>")
		if stop == null or String(stop.theme_type_variation) != "TabButton" or not stop.toggle_mode:
			tabs_ok = false
		elif tabs_group == null:
			tabs_group = stop.button_group
		elif stop.button_group != tabs_group:
			tabs_ok = false
	_check(tabs_ok and tabs_group != null and not tabs_group.allow_unpress,
		"every lobby tab is one exclusive TabButton stop in a shared ButtonGroup")
	_check(tab_bar.get_child_count() > 0 and (tab_bar.get_child(0) as Button).button_pressed,
		"the first tab starts lit")
	var pages_host := ui.get_node_or_null("Panel/Main/Pages") as VBoxContainer
	_check(pages_host != null, "the lobby mounts one page host beside the tab row")
	if pages_host == null:
		ui.queue_free()
		return
	_check(pages_host.get_child_count() == 4, "the page host holds four pages", str(pages_host.get_child_count()))
	var all_scroll := true
	var all_named := true
	for i in range(mini(pages_host.get_child_count(), 4)):
		var page := pages_host.get_child(i)
		if not (page is ScrollContainer) or String(page.name) != str(want_scrolls[i]):
			all_scroll = false
		# The page's content box is the tab's named body.
		if page.get_child_count() == 0 or not String(page.get_child(0).name).ends_with("Body"):
			all_named = false
	_check(all_scroll, "each tab page is one DragScroll body (the shared drag law)")
	_check(all_named, "each tab page mounts its named Body content box")
	var scroll_bar_ok := true
	for i in range(mini(pages_host.get_child_count(), 4)):
		var page := pages_host.get_child(i) as ScrollContainer
		if page == null or page.horizontal_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED:
			scroll_bar_ok = false
	_check(scroll_bar_ok, "the tab bodies lock horizontal scroll and scroll vertically")
	var visible_pages := 0
	for i in range(pages_host.get_child_count()):
		if (pages_host.get_child(i) as Control).visible:
			visible_pages += 1
	_check(visible_pages == 1 and (pages_host.get_child(0) as Control).visible,
		"only the first page is visible at open", "visible=%d" % visible_pages)
	if tab_bar.get_child_count() > 1:
		(tab_bar.get_child(1) as Button).pressed.emit()
		await _frames(1)
		_check((pages_host.get_child(1) as Control).visible
				and not (pages_host.get_child(0) as Control).visible
				and (tab_bar.get_child(1) as Button).button_pressed,
			"a tab press shows its own page and lights its own stop")
		(tab_bar.get_child(0) as Button).pressed.emit()
		await _frames(1)

	# --- Actions are themed buttons at the tap floor, named for a reader ---
	var queue_btn := _lobby_btn(ui, "QueueButton")
	var leave_btn := _lobby_btn(ui, "LeaveQueueButton")
	var challenge_btn := _lobby_btn(ui, "ChallengeButton")
	var post_btn := _lobby_btn(ui, "PostButton")
	_check(queue_btn != null and queue_btn.text == "Queue Up"
			and String(queue_btn.theme_type_variation) == "PrimaryButton",
		"Queue Up is a PrimaryButton",
		(queue_btn.text + " / " + String(queue_btn.theme_type_variation)) if queue_btn != null else "<none>")
	_check(leave_btn != null and String(leave_btn.theme_type_variation) == "GhostButton",
		"Leave Queue is a GhostButton")
	_check(challenge_btn != null and String(challenge_btn.theme_type_variation) == "PrimaryButton",
		"Send Challenge is a PrimaryButton")
	_check(post_btn != null and String(post_btn.theme_type_variation) == "PrimaryButton",
		"Post / Update is a PrimaryButton")
	var floor_h: float = _floor()
	var short_actions: Array = []
	for btn in [queue_btn, leave_btn, challenge_btn, post_btn]:
		if btn != null and btn.custom_minimum_size.y < floor_h:
			short_actions.append(btn.name)
	_check(short_actions.is_empty(), "every lobby action meets the tap floor", str(short_actions))
	var named_actions := true
	for btn in [queue_btn, leave_btn, challenge_btn, post_btn]:
		if btn == null or String(btn.get("accessibility_name")) != btn.text:
			named_actions = false
	_check(named_actions, "every lobby action speaks its own words")
	var unvaried: Array = []
	_unvaried_buttons(ui, unvaried)
	_check(unvaried.is_empty(), "no lobby button falls back to the stock theme", str(unvaried))

	# --- Status lines: caption variation, one live word on refusal/success ---
	var queue_status := _label_named(ui, "QueueStatus")
	_check(queue_status != null and String(queue_status.theme_type_variation) == "CaptionLabel",
		"the queue status line is a CaptionLabel")
	if queue_status != null:
		ui._duel_target.text = ""
		ui._on_challenge_pressed()
		_check(ui._duel_status.text != "", "an empty challenge names the refusal", ui._duel_status.text)
		_check(ui._duel_status.get_theme_color("font_color") == UIStyles.COLORS.error,
			"a refusal in the status line reads in the error ink")

	# --- Empty lists say so in a caption line ---
	ui.refresh()
	await _frames(2)
	var lfg_list: Node = ui.find_child("LfgList", true, false)
	var queue_feed: Node = ui.find_child("QueueFeed", true, false)
	_check(lfg_list != null and queue_feed != null, "the LFG list and the queue feed exist")
	if lfg_list != null:
		var notes := _find_by_name(lfg_list, "EmptyNote")
		_check(notes.size() == 1 and (notes[0] as Label).text != ""
				and String((notes[0] as Label).theme_type_variation) == "CaptionLabel",
			"an empty LFG board shows one caption note, not a blank hole")
	if queue_feed != null:
		var entries: Array = ui._lobby_service().queue_snapshot("zone_arena_coliseum")
		var qcards := _find_by_name(queue_feed, "QueueEmpty")
		_check((entries.is_empty() and qcards.size() == 1 and qcards[0] is PanelContainer
				and String((qcards[0] as PanelContainer).theme_type_variation) == "CardPanel")
				or (not entries.is_empty() and qcards.is_empty()),
			"the queue feed's empty card follows the service truth",
			"entries=%d cards=%d" % [entries.size(), qcards.size()])
		if entries.is_empty() and qcards.size() == 1:
			var qtitle := _label_named(queue_feed, "QueueEmptyTitle")
			var qhint := _label_named(queue_feed, "QueueEmptyHint")
			_check(qtitle != null and qtitle.text == "No one is queued for this mode"
					and String(qtitle.theme_type_variation) == "TitleLabel"
					and qhint != null and qhint.text == "Queue up above to be first in line.",
				"the queue empty state is a titled card with one next step",
				qtitle.text if qtitle != null else "<none>")

	# --- Real service row: a queued block lands as a card with one line ---
	var svc = ui._lobby_service()
	_check(svc != null, "the LobbyService autoload is present")
	if svc != null and queue_feed != null:
		var probe_id := "probe_lobby_panel_a"
		svc.leave_queue(probe_id)
		var joined: bool = svc.join_queue(probe_id, 20, "zone_arena_coliseum", true)
		_check(joined, "the probe queues for the Coliseum")
		ui.focus_zone("zone_arena_coliseum")
		ui.refresh()
		await _frames(2)
		var cards := _find_by_name(queue_feed, "RowCard")
		_check(cards.size() == 1 and cards[0] is PanelContainer
				and String((cards[0] as PanelContainer).theme_type_variation) == "CardPanel",
			"a queued block draws one CardPanel row", str(cards.size()))
		var entry_label := _label_named(queue_feed, "QueueEntry")
		_check(entry_label != null and entry_label.text.contains(ui._short_id(probe_id))
				and String(entry_label.theme_type_variation) == "CaptionLabel",
			"the queue row is one caption line naming the leader",
			entry_label.text if entry_label != null else "<none>")
		svc.leave_queue(probe_id)
		ui.refresh()
		await _frames(2)
		_check(_find_by_name(queue_feed, "QueueEmpty").size() == 1,
			"the empty card returns when the queue empties again")
		var blurb := _label_named(ui, "ModeBlurb")
		_check(blurb != null and blurb.text.contains("Groups in queue: 0") and not blurb.text.contains("Queue blocks"),
			"the mode blurb uses plain queue wording, not 'Queue blocks'", blurb.text if blurb != null else "<none>")
		# focus_zone is the gate entry: a real zone focuses Bouts, a bogus one refuses.
		(tab_bar.get_child(2) as Button).pressed.emit()
		await _frames(1)
		_check(ui.focus_zone("zone_arena_sandpit") and (pages_host.get_child(0) as Control).visible
				and (tab_bar.get_child(0) as Button).button_pressed,
			"focus_zone focuses the Bouts tab for a real zone")
		_check(not ui.focus_zone("zone_never_authored"),
			"focus_zone refuses an unknown zone")

	# --- LFG post row carries a GoldButton join ---
	if svc != null:
		var pid: String = str(svc.post_lfg("", "probe_lobby_panel_leader",
			"probe: need 2 for the wolf hollow", 10, 20))
		_check(pid != "", "the probe posts an LFG ad", pid)
		if pid != "" and lfg_list != null:
			ui.refresh()
			await _frames(2)
			var join_btn := _lobby_btn(ui, "AskJoinButton")
			_check(join_btn != null and String(join_btn.theme_type_variation) == "GoldButton"
					and join_btn.custom_minimum_size.y >= floor_h,
				"an LFG post row carries a GoldButton Ask to Join at the tap floor")
			var post_cards := _find_by_name(lfg_list, "RowCard")
			_check(post_cards.size() == 1, "the LFG post is one card row", str(post_cards.size()))
			svc.close_lfg(pid)
			ui.refresh()
			await _frames(2)
			_check(_find_by_name(lfg_list, "EmptyNote").size() == 1,
				"closing the last LFG post restores the empty note")

	# --- 800x450 canvas: the board clamps to the 92% box and still holds its tabs ---
	root.content_scale_size = Vector2i(800, 450)
	root.size = Vector2i(800, 450)
	await _frames(3)
	ui._seat_in_canvas()
	await _frames(3)
	var small_canvas := Rect2(Vector2.ZERO, Vector2(800, 450))
	var srect: Rect2 = panel.get_global_rect()
	_check(small_canvas.encloses(srect), "at 800x450 the lobby board stays inside the canvas", str(srect))
	_check(srect.size.y <= 414.5 and srect.size.y >= 240.0,
		"at 800x450 the board clamps to the 92% box (414 px max)", "h=%.1f" % srect.size.y)
	_check(srect.size.x <= 736.5, "at 800x450 the board clamps its width too", "w=%.1f" % srect.size.x)
	_check(absf(srect.get_center().x - 400.0) <= 2.0 and absf(srect.get_center().y - 225.0) <= 2.0,
		"at 800x450 the board is centred", "centre=%s" % str(srect.get_center()))
	_check(srect.grow(1.0).encloses(pages_host.get_global_rect()),
		"the tab pages stay inside the clamped board",
		"tabs=%s board=%s" % [str(pages_host.get_global_rect()), str(srect)])
	_check(panel.get_combined_minimum_size().y <= 414.5,
		"the board's content minimum fits the 800x450 clamp (no forced overflow)",
		"min=%.1f" % panel.get_combined_minimum_size().y)

	# Back to the shipped canvas: the authored size returns.
	root.content_scale_size = Vector2i(1280, 720)
	root.size = Vector2i(1280, 720)
	await _frames(3)
	ui._seat_in_canvas()
	await _frames(3)
	rect = panel.get_global_rect()
	_check(absf(rect.size.x - 560.0) <= 1.0 and absf(rect.size.y - 540.0) <= 1.0
			and absf(rect.get_center().x - 640.0) <= 2.0,
		"back on 1280x720 the board returns to its authored 560x540, centred", str(rect))

	ui.close()
	await _frames(2)
	_check(not ui.visible, "closing the lobby hides it again")

	ui.queue_free()
	await _frames(2)


# ---------------------------------------------------------------------------
# Character creation (CharacterSelect)
# ---------------------------------------------------------------------------

func _ascii_only(text: String) -> bool:
	for i in range(text.length()):
		if text.unicode_at(i) > 126:
			return false
	return true


func _test_character_select() -> void:
	var scene: PackedScene = load(SELECT_SCENE)
	_check(scene != null, "character_select.tscn loads")
	if scene == null:
		return
	var cs = scene.instantiate()
	root.add_child(cs)
	await _frames(4)

	var canvas := Rect2(Vector2.ZERO, Vector2(1280, 720))
	var title := cs.get_node_or_null("Title") as Label
	_check(title != null and title.text == "Create Your Hero",
		"the screen heading reads 'Create Your Hero'")
	var species_label := cs.get_node_or_null("SpeciesLabel") as Label
	_check(species_label != null and String(species_label.theme_type_variation) == "TitleLabel"
			and not species_label.has_theme_font_size_override("font_size"),
		"the species step header takes the shared TitleLabel variation (no local font override)",
		species_label.theme_type_variation if species_label != null else "<none>")

	var species_box := cs.get_node_or_null("SpeciesScroll/List/SpeciesContainer") as Control
	_check(species_box != null, "the species strip exists")
	if species_box == null:
		cs.queue_free()
		return
	var all_species: Array = CharacterData.get_all_species()
	_check(species_box.get_child_count() == all_species.size(),
		"one card per species is drawn", "%d of %d" % [species_box.get_child_count(), all_species.size()])

	# --- Species cards: PrimaryButton CTAs at the tap floor, named choices ---
	var floor_h: float = _floor()
	var species_bad: Array = []
	var species_short: Array = []
	var species_unnamed: Array = []
	for card in species_box.get_children():
		var btn := card.get_node_or_null("Margin/VBox/SelectBtn") as Button
		if btn == null or String(btn.theme_type_variation) != "PrimaryButton":
			species_bad.append(String(card.name))
			continue
		if btn.custom_minimum_size.y < floor_h:
			species_short.append(String(card.name))
		if not String(btn.get("accessibility_name")).begins_with("Choose "):
			species_unnamed.append(String(card.name))
	_check(species_bad.is_empty(), "every species card action is a PrimaryButton", str(species_bad))
	_check(species_short.is_empty(), "every species card action meets the tap floor", str(species_short))
	_check(species_unnamed.is_empty(), "every species card action speaks its own choice", str(species_unnamed))

	# The change-species door is hidden while the species strip is the step.
	var change_btn := cs.get_node_or_null("ChangeSpeciesButton") as Button
	_check(change_btn != null, "the screen carries a ChangeSpeciesButton")
	if change_btn != null:
		_check(not change_btn.visible, "Change Species is hidden while the species strip is shown")

	# --- Pick Human: class step ---
	cs._on_species_card_selected("human")
	await _frames(18)
	var header: Label = cs._class_header
	_check(header != null and is_instance_valid(header), "the class step draws its header")
	if header != null and is_instance_valid(header):
		_check(String(header.theme_type_variation) == "TitleLabel"
				and not header.has_theme_font_size_override("font_size")
				and not header.has_theme_color_override("font_color"),
			"the class header takes the TitleLabel variation and paints nothing itself",
			String(header.theme_type_variation))
		_check(header.text.begins_with("CHOOSE A CLASS") and header.text.contains("HUMAN"),
			"the class header names the step and the species", header.text)
		_check(_ascii_only(header.text), "the class header is plain ASCII", header.text)
	_check(species_label != null and not species_label.visible,
		"the species step header hides once a species is chosen")
	if change_btn != null:
		_check(change_btn.visible, "Change Species appears once the class step shows")
		_check(String(change_btn.theme_type_variation) == "GhostButton"
				and change_btn.custom_minimum_size.y >= floor_h,
			"Change Species is a GhostButton at the tap floor",
			"%s / %.0f" % [String(change_btn.theme_type_variation), change_btn.custom_minimum_size.y])
		_check(String(change_btn.get("accessibility_name")) == "Change Species",
			"Change Species speaks its own name")

	# The bottom bar: Back, Change Species and Enter World never overlap, and
	# the summary line holds its own row above them.
	var back_btn := cs.get_node_or_null("BackButton") as Button
	var play_btn := cs.get_node_or_null("PlayButton") as Button
	var summary := cs.get_node_or_null("SelectionSummary") as Label
	if change_btn != null and back_btn != null and play_btn != null:
		var c_rect: Rect2 = change_btn.get_global_rect()
		_check(canvas.encloses(c_rect), "Change Species sits inside the canvas", str(c_rect))
		_check(not c_rect.intersects(back_btn.get_global_rect()),
			"Change Species clears the Back button",
			"%s vs %s" % [str(c_rect), str(back_btn.get_global_rect())])
		_check(not c_rect.intersects(play_btn.get_global_rect()),
			"Change Species clears the Enter World button")
	if change_btn != null and summary != null:
		_check(not change_btn.get_global_rect().intersects(summary.get_global_rect()),
			"Change Species clears the selection summary line")

	# --- Class cards: GhostButton until picked; the strip still fits its window ---
	var cards: Array = cs._class_cards()
	var scroll := cs.get_node_or_null("SpeciesScroll") as ScrollContainer
	_check(cards.size() >= 2, "the human class strip has at least two cards", str(cards.size()))
	var class_bad: Array = []
	var class_short: Array = []
	for card in cards:
		var btn := card.get_node_or_null("Margin/VBox/SelectBtn") as Button
		if btn == null or String(btn.theme_type_variation) != "GhostButton":
			class_bad.append(String(card.name))
			continue
		if btn.custom_minimum_size.y < floor_h:
			class_short.append(String(card.name))
	_check(class_bad.is_empty(), "every unpicked class card action is a GhostButton", str(class_bad))
	_check(class_short.is_empty(), "every class card action meets the tap floor", str(class_short))
	if scroll != null and not cards.is_empty():
		_check(bool(cs._strip_inside(cards, scroll)),
			"the class strip stays wholly inside its scroll viewport")

	# --- Pick the first class: the card and the button answer together ---
	var human_classes: Array = CharacterData.get_available_classes_for_species("human")
	var first_cls = human_classes[0]
	var first_id: String = str(first_cls.id)
	cs._on_class_selected(first_id)
	await _frames(2)
	var chosen_card: Control = cards[0] as Control
	var chosen_btn := chosen_card.get_node_or_null("Margin/VBox/SelectBtn") as Button
	_check(chosen_btn != null and chosen_btn.text == "Selected"
			and String(chosen_btn.theme_type_variation) == "PrimaryButton",
		"the picked class card button reads 'Selected' as a PrimaryButton",
		(chosen_btn.text + " / " + String(chosen_btn.theme_type_variation)) if chosen_btn != null else "<none>")
	_check(chosen_card.has_theme_stylebox_override("panel"),
		"the picked class card wears the gold-bordered sheet (a theme factory style)")
	if chosen_card.has_theme_stylebox_override("panel"):
		var sb := chosen_card.get_theme_stylebox("panel") as StyleBoxFlat
		_check(sb != null and sb.border_color == UIStyles.COLORS.accent_gold and sb.border_width_left == 2,
			"the picked card's border is the 2 px accent gold",
			str(sb.border_color) if sb != null else "<no stylebox>")
	var other_card: Control = cards[1] as Control
	var other_btn := other_card.get_node_or_null("Margin/VBox/SelectBtn") as Button
	_check(other_btn != null and other_btn.text == "Select"
			and String(other_btn.theme_type_variation) == "GhostButton"
			and not other_card.has_theme_stylebox_override("panel"),
		"an unpicked class card stays a plain GhostButton Select card")
	_check(play_btn != null and not play_btn.disabled, "picking a class enables Enter World")
	if summary != null:
		_check(summary.text == _summary_law(first_cls),
			"the summary names the pick and the role lane it unlocks", summary.text)
		_check(summary.get_theme_color("font_color") == UIStyles.COLORS.accent_gold,
			"the summary turns accent gold once a full pick is made")
		_check(String(summary.get("accessibility_description")) == _lane_law(first_cls),
			"the summary speaks the consequence as its a11y description",
			String(summary.get("accessibility_description")))

	# --- Pick a different class: the answer MOVES, it never stacks ---
	if human_classes.size() >= 2:
		var second_cls = human_classes[1]
		cs._on_class_selected(str(second_cls.id))
		await _frames(2)
		_check(chosen_btn != null and chosen_btn.text == "Select"
				and String(chosen_btn.theme_type_variation) == "GhostButton"
				and not chosen_card.has_theme_stylebox_override("panel"),
			"the old class card gives up its Selected state and gold sheet")
		_check(other_btn != null and other_btn.text == "Selected"
				and String(other_btn.theme_type_variation) == "PrimaryButton"
				and other_card.has_theme_stylebox_override("panel"),
			"the newly picked class card takes the Selected state")
		if summary != null:
			_check(summary.text == _summary_law(second_cls),
				"the summary follows the new pick", summary.text)
		var data: CharacterData = cs._build_character_data()
		_check(str(data.species_id) == "human" and str(data.class_id) == str(second_cls.id)
				and str(data.body_type) == "male" and str(data.zone_id) != "",
			"the built character carries the new class, body and a real zone")

	# --- Change Species: back to the strip, picks reset, no stale header ---
	if change_btn != null:
		change_btn.pressed.emit()
		await _frames(6)
		_check(str(cs.selected_species_id) == "" and str(cs.selected_class_id) == "",
			"Change Species clears the species and class picks",
			"%s / %s" % [str(cs.selected_species_id), str(cs.selected_class_id)])
		_check(play_btn != null and play_btn.disabled,
			"Enter World is disabled again until a new class is picked")
		_check(not change_btn.visible, "Change Species hides again on the species strip")
		_check(cs._class_header == null or not is_instance_valid(cs._class_header),
			"the class header is gone from the species step")
		_check(cs._presentation_row == null or not is_instance_valid(cs._presentation_row),
			"the body picker is gone from the species step")
		_check(species_label != null and species_label.visible,
			"the species step header returns")
		var back_species := 0
		var stray: Array = []
		for child in species_box.get_children():
			if String(child.name).begins_with("species_"):
				back_species += 1
			else:
				stray.append(String(child.name))
		_check(back_species == all_species.size() and stray.is_empty(),
			"the species strip is rebuilt cleanly", "%d cards, stray=%s" % [back_species, str(stray)])
		if summary != null:
			# THE SUMMARY NAMES THE UNLOCK, NEVER THE HEADER. It used to read
			# "Choose a species" here and "Choose a class for your <species>" on the
			# strip -- the header's own instruction said twice (T180-SYN-QM4VT).
			# What this leg guards is unchanged: the line RESETS with the choice.
			_check(summary.text == "Enter World unlocks once a class is chosen"
					and String(summary.get("accessibility_name")) == summary.text,
				"the summary resets to the unlock line", summary.text)
		# A full second pass still works after the reset.
		cs._on_species_card_selected("human")
		await _frames(16)
		cs._on_class_selected(first_id)
		await _frames(2)
		_check(play_btn != null and not play_btn.disabled
				and change_btn.visible,
			"a second pick after Change Species enables Enter World and shows Change Species again")

	cs.queue_free()
	await _frames(2)
