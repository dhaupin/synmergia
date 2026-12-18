## ContainerUI - the container_opened consumer (MenuManager panel)
## SlotService's container_opened signal sat DEAD for the scaffolding
## era: the file it lives in was flat/unparseable (see slot_service.gd
## history note) and no endpoint ever emitted it. Both halves are live
## now: SlotService.open_container emits, and THIS panel consumes.
## MenuManager mounts it as the "container" registry row; any storage
## surface opened through the service (vault doors, furnishing chests,
## mount packs, loot bags) feeds a real UI instead of a silent emit.
## Read-only this round: render the store, one row per item -- the
## move/swap wiring is the next consumer round. Shell law: the panel
## builds inside UIPanel's standard "Panel/Main" content box via
## _setup_content() (the nine-subclass no-Panel sweep documenting
## how invisible panels were born from hand-rolled shells).

extends "res://ui/components/ui_panel.gd"

class_name ContainerUI

const ContainerConfig = preload("res://core/schemas/container_config_data.gd")
const IconResolver = preload("res://core/utils/icon_resolver.gd")

## Fires whenever show_container() lays out a store (HUD logging).
signal container_shown(key: String)

## The authored board. A store list is short (a chest holds a handful of
## rows), so the panel is a compact sheet: the old base 400x500 left a third of
## the board blank under a two-row list. The scroll body takes the difference
## when a store is full, and `_reseat_to_content` grows the board if the rows
## need more room.
const PANEL_W: float = 420.0
const PANEL_H: float = 240.0

## The store this panel is currently rendering, as a SlotService key.
var _container_key: String = ""

## Build-once content refs (inside the base Panel/Main shell). There is no
## title ref: the panel's title is the standard header's `Title`, reached
## through UIPanel.set_title() so the label and the SPOKEN name come from the
## same call (a second Label here was a duplicate title under the real one).
var _rows_box: VBoxContainer
## The list rides a drag-scroll body: a full vault or chest draws more rows
## than a 500 px panel holds, and without a scroll body the rows were laid out
## past the panel's bottom edge (clipped, unreachable).
var _scroll: ScrollContainer
## The count line above the list ("12 / 100 slots used").
var _summary_label: Label
## The capacity meter under the count line. Hidden when the store has no fixed
## capacity (a loot bag), so the bar never implies a limit that is not there.
var _fill_bar: ProgressBar

## Idempotent synchronous content build (on the standard Panel/Main
## shell when present). The fallback constructs the base's own
## canonical shell synchronously (the deferred _ready second pass is
## idempotent) so the node path always matches -- the old literal
## fallback left the store rows on an anonymous node and the standard
## header built a SECOND shell later on top.
## A container panel that has not been given a container yet still has an
## identity: `show_container` renames it to the store that opened.
func _setup_panel() -> void:
	set_title("Container")
	set_panel_size(Vector2(PANEL_W, PANEL_H))

func _ready() -> void:
	super._ready()
	set_panel_title("Container")

## Content builds LAZILY here: the base's _setup_content call is DEFERRED
## behind _ready, but show_container() used to hit a half-built shell when
## called synchronously right after add_child (the test receipt caught it).
## Idempotent one-shot build on first use, base shell or not -- and that is
## why no hook is overridden with a `pass` body.
func _ensure_content() -> void:
	if _rows_box != null:
		return
	if not has_node("Panel/Main"):
		_setup_base_panel()
	var main := get_node("Panel/Main") as VBoxContainer
	_rows_box = main.find_child("Rows", true, false) as VBoxContainer
	if _rows_box == null:
		_build_ui(main)
	else:
		_scroll = main.find_child("ContainerScroll", true, false) as ScrollContainer
		_summary_label = main.find_child("Summary", true, false) as Label
		_fill_bar = main.find_child("FillBar", true, false) as ProgressBar

## Build the content into the given VBox (base "Main" or the fallback). The
## title is NOT built here: `Panel/Main/Header` already carries one, and adding
## a second Label to Main is how this panel showed two titles at once.
func _build_ui(shell: VBoxContainer) -> void:
	_summary_label = Label.new()
	_summary_label.name = "Summary"
	_summary_label.theme_type_variation = "CaptionLabel"
	_summary_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_label.clip_text = true
	_summary_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	shell.add_child(_summary_label)

	# The capacity meter: one pool bar under the count line, so "nearly full"
	# reads at a glance and not only from the numbers. The trough is the shared
	# pool-bar law, never a grey of its own.
	_fill_bar = ProgressBar.new()
	_fill_bar.name = "FillBar"
	_fill_bar.show_percentage = false
	_fill_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fill_bar.focus_mode = Control.FOCUS_NONE
	_fill_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fill_bar.custom_minimum_size.y = float(UIStyles.space("xs") * 2)
	_fill_bar.visible = false
	shell.add_child(_fill_bar)

	_scroll = preload("res://ui/components/drag_scroll.gd").new()
	_scroll.name = "ContainerScroll"
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.custom_minimum_size.y = float(UIStyles.space("xl")) * 4.0
	shell.add_child(_scroll)

	_rows_box = VBoxContainer.new()
	_rows_box.name = "Rows"
	_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Vertical expand makes the box fill the scroll viewport when its rows are
	# shorter than it (so the empty card centres), and keeps its own taller
	# minimum when a full store scrolls.
	_rows_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_rows_box.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	_scroll.add_child(_rows_box)

## UIPanel open path (menu_manager's _open_panel calls open(pid)).
func _on_open() -> void:
	_ensure_content()
	_refresh()

## Enter the panel with a key directly (the hud slot-open path).
## Does NOT open the panel by itself: hud_integrator routes through
## the MenuManager funnel so the back stack stays consistent.
func show_container(key: String, container_type: int = -1) -> void:
	_ensure_content()
	_container_key = key
	# set_title, not a label write: the header label AND the panel's spoken
	# name come from the same call, so a sighted and a blind player hear/read
	# the same title.
	set_title(_friendly_title(key))
	_apply_container_mark(container_type)
	_refresh()
	# A newly opened store starts at its first row, not wherever the last one
	# was scrolled to.
	if _scroll != null and is_instance_valid(_scroll):
		_scroll.scroll_vertical = 0
	container_shown.emit(key)

## The container's own mark in the header: opening the bank shows the bank, not
## a generic box. `container_type` used to be accepted and discarded, so the
## nine icons ContainerConfigData declares had no reader at all -- the field
## was art-less and consumer-less in the same breath.
func _apply_container_mark(container_type: int) -> void:
	if container_type < 0:
		return
	var config: Dictionary = ContainerConfig.get_container(container_type)
	var icon_path: String = str(config.get("icon", ""))
	if icon_path.is_empty():
		return
	set_header_icon(IconResolver.get_icon_for_path(icon_path))

## Is this panel currently rendering that key? (hud close routing.)
func is_showing(key: String) -> bool:
	return _container_key == key and visible

func _friendly_title(key: String) -> String:
	var parts := key.split(":")
	var ct := parts[1] if parts.size() > 1 else ""
	if ct == "":
		return "Container"
	var nice: String = ct.to_lower().capitalize()
	if parts.size() > 2 and parts[2] != "":
		nice += " (%s)" % parts[2]
	return nice

## Pull the service's store truth and lay it out. Runtime resolution:
## the bare class_name dies in headless script probes (the parse-law
## AGENTS.md documents), so SlotService loads over the wire here.
func _refresh() -> void:
	if _rows_box == null:
		return
	for child in _rows_box.get_children():
		_rows_box.remove_child(child)
		child.queue_free()
	if _container_key == "":
		_set_summary("")
		_set_fill(0, 0)
		_add_empty_state("No container open",
			"Open a chest, vault door, or storage to see what it holds.")
		return
	var slot_script: GDScript = load("res://core/services/slot_service.gd")
	if slot_script == null or not slot_script.can_instantiate():
		_set_summary("")
		_set_fill(0, 0)
		_add_empty_state("Storage unavailable",
			"The store service is not running. Close this panel and try again.")
		return
	var svc = slot_script.singleton()
	var capacity: int = int(svc.get_container_size(_container_key))
	var items: Array = svc.get_all_items(_container_key)
	var used: int = items.size()
	if capacity > 0:
		var full: bool = used >= capacity
		var text: String = "%d / %d slots used" % [used, capacity]
		if full:
			text += " - full"
		_set_summary(text, full)
	else:
		_set_summary("%d %s" % [used, "item" if used == 1 else "items"])
	_set_fill(used, capacity)
	if used == 0:
		_add_empty_state("This container is empty",
			"Items stored here will appear in this list.")
		return
	for item in items:
		if item == null:
			continue
		var qty: int = int(item.stack_size) if "stack_size" in item else 1
		var item_name: String = str(item.display_name) if "display_name" in item else str(item.id)
		_add_item_row(item_name, maxi(qty, 1), item)

## The count line above the list. Hidden when the panel has no store yet, so an
## unopened panel does not show a stray "0 / 0 slots used".
func _set_summary(text: String, full: bool = false) -> void:
	if _summary_label == null or not is_instance_valid(_summary_label):
		return
	_summary_label.text = text
	_summary_label.visible = text != ""
	# A full store says so in the caution ink; the CaptionLabel default returns
	# for every other state.
	if full:
		_summary_label.add_theme_color_override("font_color", UIStyles.COLORS.caution)
	else:
		_summary_label.remove_theme_color_override("font_color")

## The capacity meter. Painted through the one pool-bar law; the fill turns
## caution when the store is full. A store with no capacity hides the bar and
## leaves the count line to state the item total.
func _set_fill(used: int, capacity: int) -> void:
	if _fill_bar == null or not is_instance_valid(_fill_bar):
		return
	var has_meter: bool = capacity > 0
	_fill_bar.visible = has_meter
	if not has_meter:
		return
	_fill_bar.max_value = float(capacity)
	_fill_bar.value = float(clampi(used, 0, capacity))
	var fill_color: Color = UIStyles.COLORS.caution if used >= capacity else UIStyles.COLORS.accent_gold
	UIStyles.apply_pool_bar(_fill_bar, fill_color, UIStyles.COLORS.background)

## One stored item: an icon cell framed in the item's rarity colour, the name
## taking the row and ellipsising when it is long, the count a fixed right-hand
## column in the gold text token (shown only when the stack holds more than
## one). The whole row carries the full name as its tooltip.
func _add_item_row(item_name: String, qty: int, item = null) -> void:
	var row := HBoxContainer.new()
	row.name = "ItemRow"
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", UIStyles.space("sm"))
	row.tooltip_text = item_name if qty <= 1 else "%s x%d" % [item_name, qty]

	if item is Resource:
		var cell: float = float(UIStyles.space("xl") + UIStyles.space("xs"))
		row.custom_minimum_size.y = cell
		var rarity_color: Color = UIStyles.COLORS.border
		if "rarity" in item and item.has_method("get_rarity_color"):
			rarity_color = item.get_rarity_color()
		var frame := PanelContainer.new()
		frame.name = "ItemIconFrame"
		frame.custom_minimum_size = Vector2(cell, cell)
		frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
			UIStyles.COLORS.background_dark, rarity_color, 1, "sm", "xs"))
		var icon := TextureRect.new()
		icon.name = "ItemIcon"
		icon.texture = IconResolver.get_item_icon(item)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.add_child(icon)
		row.add_child(frame)

	var name_label := Label.new()
	name_label.name = "ItemName"
	name_label.text = item_name
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(name_label)
	var qty_label := Label.new()
	qty_label.name = "ItemQty"
	qty_label.text = "x%d" % qty
	qty_label.visible = qty > 1
	qty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	qty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	qty_label.add_theme_color_override("font_color", UIStyles.COLORS.text_gold)
	row.add_child(qty_label)
	_rows_box.add_child(row)

## The empty (or unavailable) state: a titled card with the next step, the
## same shape the market and guild lists use. Before this the panel drew a bare
## parenthesised note in the body font.
func _add_empty_state(title_text: String, hint_text: String) -> void:
	var center := CenterContainer.new()
	center.name = "EmptyState"
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := PanelContainer.new()
	card.name = "EmptyCard"
	card.theme_type_variation = "CardPanel"
	card.custom_minimum_size.x = float(UIStyles.space("xl") * 12)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", int(UIStyles.space("xs")))
	card.add_child(box)
	var title := Label.new()
	title.name = "EmptyTitle"
	title.text = title_text
	UIStyles.apply_panel_title(title)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(title)
	var hint := Label.new()
	hint.name = "EmptyHint"
	hint.text = hint_text
	hint.theme_type_variation = "CaptionLabel"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(hint)
	_rows_box.add_child(center)
