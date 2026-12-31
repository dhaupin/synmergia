## SplashBanner - the HUD's one cinematic card: zone-entry and world-boss
## intro splashes.
##
## It paints a wide story render (res://ui/textures/zones/ or /bosses/,
## cut by scripts/gen_story_art.py) over a dark veil, stamps a kicker, the
## name and a one-line flavor line on it, holds, then fades itself out.
## Every colour comes from UIStyles.COLORS (the render is veiled through
## card_art.gd with the palette's background_dark).
##
## Two sources feed it, both connected here so no other file has to know
## the banner exists:
##   * ZoneManager.player_entered_zone -> zone splash (every zone with art)
##   * EventHub.entity_spawned (SpawnMetadata world boss) -> boss intro
## hud_integrator also calls show_boss_for_target() when a boss becomes the
## target, so a boss met in the open gets its intro even when the spawn
## announcement was missed.
##
## The node is mouse-transparent (a card must never eat a click) and never
## opens a panel, so the HUD's input and focus laws are unchanged.
extends Control
class_name SplashBanner

const UIStyles = preload("res://ui/components/ui_styles.gd")
const CardArtScript = preload("res://ui/components/card_art.gd")
const SpawnMetadataScript = preload("res://core/events/spawn_metadata.gd")

const ZONE_ART_FMT := "res://ui/textures/zones/splash_%s.webp"
const BOSS_ART_FMT := "res://ui/textures/bosses/splash_%s.webp"

## zone_id -> splash key (file splash_<key>.webp)
const ZONE_KEYS := {
	"zone_starter_plains": "starter_plains",
	"zone_forest_meadow": "gloamwood_meadow",
	"zone_village_center": "village_of_haven",
	"zone_dungeon_forest_depths": "forest_depths",
	"zone_dark_highlands": "dark_highlands",
	"zone_nexus_central": "nexus_central",
	"zone_arena_coliseum": "arena_coliseum",
	"zone_arena_sandpit": "arena_sandpit",
	"zone_biome_badlands_arch": "emberreach_arch",
	"zone_biome_jungle_shrine": "verdant_shrine",
	"zone_biome_savanna_totem": "golden_veldt_totem",
	"zone_biome_taiga_stela": "frostpine_stela",
	"zone_biome_tundra_cairn": "pale_cairn",
	"zone_biome_swamp_causeway": "drowned_causeway",
	"zone_deep_root_camp": "root_camp",
	"zone_dungeon_sunken_vault": "sunken_vault",
	"zone_gull_island": "gull_island",
	"zone_royale_valley": "sundered_valley",
	"zone_sun_pans": "sun_pans",
	"zone_sundered_sea": "sundered_sea",
}

## The zone card's own words come from the place's authored lore row
## (`world_content.lore_for_zone`): the title and the first-sight line. No
## second copy of the copy lives here -- the Codex reads the same record.

## boss_id -> [arrival name, the one line under it]
const BOSS_LINES := {
	"forest_void_lord": ["The Forest Devourer", "Roots grew through its hull. The Bloom drives it."],
	"clockwork_saint": ["The Clockwork Saint", "Half-woken. It keeps time for no one."],
	"mossbound_herald": ["The Mossbound Herald", "An ambulatory ruin. Leave it in peace."],
	"trench_sentinel": ["The Trench Sentinel", "Kelp-wrapped bone grown around an abyss pearl."],
	"vault_warden": ["The Vault Warden", "Contents secure, it writes. Every lap."],
}

const KICKER_ZONE := "ENTERING"
const KICKER_BOSS := "WORLD BOSS"

const FADE_IN_S := 0.35
const HOLD_ZONE_S := 3.4
const HOLD_BOSS_S := 4.6
const FADE_OUT_S := 0.6
## How long the banner waits for the local player to get a zone on world load.
const INITIAL_ZONE_WAIT_S := 20.0

const PANEL_MAX_W := 1040.0
const SIDE_MARGIN := 48.0
const TOP_BOTTOM_MARGIN := 40.0
const PANEL_PAD := 36.0
## Hero title = the display rung times this (derived, not a literal size).
const HERO_TITLE_SCALE := 1.75
const RULE_W := 96.0
const RULE_H := 3.0
const RULE_ALPHA := 0.9

signal splash_shown(kind: String, key: String)
signal splash_finished(key: String)

var _scrim: ColorRect = null
var _panel: Control = null
var _backdrop: Panel = null
var _art: Control = null
var _textbox: VBoxContainer = null
var _kicker: Label = null
var _title: Label = null
var _rule: ColorRect = null
var _sub: Label = null
var _hint: Label = null

var _state: int = 0  # 0 idle, 1 fade in, 2 hold, 3 fade out
var _t: float = 0.0
var _hold: float = HOLD_ZONE_S
var _key: String = ""
var _kind: String = ""
var _seen_boss: Dictionary = {}
## A zone arrival card shows once per zone per session (T125): the first time
## a player arrives, not every crossing and not a repeat inside a timer.
var _seen_zone: Dictionary = {}
var _connections_done: bool = false
var _initial_zone_checked: bool = false
var _initial_zone_wait: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	modulate.a = 0.0
	set_process(false)
	_build()
	resized.connect(_layout)
	_connect_sources()
	# Entering the world places the player in a zone with no crossing signal:
	# keep the clock on until that first zone is known (see _try_show_initial_zone).
	if not _initial_zone_checked:
		set_process(true)


# == PUBLIC API ==============================================================

static func zone_key(zone_id: String) -> String:
	return str(ZONE_KEYS.get(zone_id, ""))


static func zone_art_path(zone_id: String) -> String:
	var key := zone_key(zone_id)
	if key == "":
		return ""
	return ZONE_ART_FMT % key


static func boss_art_path(boss_id: String) -> String:
	if not BOSS_LINES.has(boss_id):
		return ""
	return BOSS_ART_FMT % boss_id


## Resolve a boss id from candidate ids and/or an arrival name.
static func resolve_boss_id(candidates: Array, display_name: String = "") -> String:
	for c in candidates:
		var cid := str(c)
		if cid != "" and BOSS_LINES.has(cid):
			return cid
	if display_name != "":
		var want := _plain_name(display_name)
		for bid in BOSS_LINES.keys():
			if _plain_name(str(BOSS_LINES[bid][0])) == want:
				return bid
	return ""


static func _plain_name(s: String) -> String:
	var out := s.strip_edges().to_lower()
	if out.begins_with("the "):
		out = out.substr(4)
	return out


## The authored lore row for a zone, or {} when the data has none.
func zone_lore(zone_id: String) -> Dictionary:
	var ds := get_node_or_null("/root/DataService")
	if ds != null and ds.has_method("get_lore_for_zone"):
		return ds.get_lore_for_zone(zone_id)
	return {}


## The authored lore row for a band, or {} when the data has none.
func band_lore(band_id: String) -> Dictionary:
	var ds := get_node_or_null("/root/DataService")
	if ds != null and ds.has_method("get_lore_for_band"):
		return ds.get_lore_for_band(band_id)
	return {}


## The shared next-unwalked line (T136): the same helper and the same visit
## ledger the Chronicle and Codex read, so the arrival readout names the same
## place. Empty when the services are absent (a bare banner in a unit probe).
func next_unwalked_hint_line() -> String:
	var ds := get_node_or_null("/root/DataService")
	if ds == null or not ds.has_method("next_unwalked_hint"):
		return ""
	var visited: Array = []
	var pm := get_node_or_null("/root/PlayerManager")
	var player = pm.get("local_player") if pm != null else null
	var zm := get_node_or_null("/root/ZoneManager")
	if player != null and is_instance_valid(player) and zm != null and zm.has_method("visited_place_ids"):
		var eid := str(player.entity_id) if "entity_id" in player else ""
		visited = zm.visited_place_ids(eid)
	return str(ds.next_unwalked_hint(visited))


## Show the zone-entry card. False when the zone has no art (test zones and
## any zone without a splash stay silent), or after the zone's first card this
## session. The title and first-sight line are read from the zone's own lore
## row, the same data the Codex and the Chronicle read.
func show_zone(zone_id: String, display_name: String, hold: float = HOLD_ZONE_S) -> bool:
	var art_path := zone_art_path(zone_id)
	if art_path == "" or not ResourceLoader.exists(art_path):
		return false
	if _seen_zone.has(zone_id):
		return false
	var row: Dictionary = zone_lore(zone_id)
	var title := str(row.get("title", "")).strip_edges()
	if title == "":
		title = display_name.strip_edges()
	if title == "":
		title = str(ZONE_KEYS[zone_id]).capitalize()
	var sub := str(row.get("first_sight", "")).strip_edges()
	var hint := next_unwalked_hint_line()
	if not _play(zone_id, "zone", KICKER_ZONE, title, sub, art_path, hold, hint):
		return false
	_seen_zone[zone_id] = true
	return true


## Show a band-entry card (T126): the same card as a zone arrival, spoken from
## the band's own lore row (title + first_sight). A band has no painted render,
## so it stands on the plain card surface. Once per band per session.
func show_band(band_id: String, display_name: String = "", hold: float = HOLD_ZONE_S) -> bool:
	var bid := band_id.strip_edges()
	if bid == "" or _seen_zone.has(bid):
		return false
	var row: Dictionary = band_lore(bid)
	if row.is_empty():
		return false
	var title := str(row.get("title", "")).strip_edges()
	if title == "":
		title = display_name.strip_edges()
	if title == "":
		title = bid.capitalize()
	var sub := str(row.get("first_sight", "")).strip_edges()
	var hint := next_unwalked_hint_line()
	if not _play(bid, "band", KICKER_ZONE, title, sub, "", hold, hint):
		return false
	_seen_zone[bid] = true
	return true


## Show a world-boss arrival card. Once per boss per session (an arrival
## card, not a recurring toast). `force` re-shows on request.
func show_boss(boss_id: String, hold: float = HOLD_BOSS_S, force: bool = false) -> bool:
	if not BOSS_LINES.has(boss_id):
		return false
	if _seen_boss.has(boss_id) and not force:
		return false
	var art_path := boss_art_path(boss_id)
	if not ResourceLoader.exists(art_path):
		return false
	var row: Array = BOSS_LINES[boss_id]
	if not _play(boss_id, "boss", KICKER_BOSS, str(row[0]), str(row[1]), art_path, hold):
		return false
	_seen_boss[boss_id] = true
	return true


## Boss-target hook (hud_integrator). Accepts a Dictionary or an object and
## reads whatever id/name fields it carries.
func show_boss_for_target(target) -> bool:
	if target == null:
		return false
	var ids: Array = []
	var display := ""
	if target is Dictionary:
		display = str(target.get("display_name", target.get("name", "")))
		ids.append(str(target.get("entity_id", "")))
		ids.append(str(target.get("boss_template_id", "")))
		ids.append(str(target.get("template_id", "")))
		var d = target.get("entity_data", null)
		if d != null:
			for k in ["id", "boss_template_id", "template_id"]:
				if k in d:
					ids.append(str(d[k]))
			if display == "" and "display_name" in d:
				display = str(d.display_name)
	else:
		if "display_name" in target:
			display = str(target.display_name)
		for k in ["entity_id", "boss_template_id", "template_id", "display_name"]:
			if k in target:
				ids.append(str(target.get(k)))
		if "entity_data" in target and target.entity_data != null:
			var ed = target.entity_data
			for k in ["id", "boss_template_id", "template_id"]:
				if k in ed:
					ids.append(str(ed[k]))
			if display == "" and "display_name" in ed:
				display = str(ed.display_name)
	var boss_id := resolve_boss_id(ids, display)
	if boss_id == "":
		return false
	return show_boss(boss_id)


func is_showing() -> bool:
	return _state != 0


func current_key() -> String:
	return _key if _state != 0 else ""


func current_kind() -> String:
	return _kind if _state != 0 else ""


# == BUILD / LAYOUT ==========================================================

func _build() -> void:
	_scrim = ColorRect.new()
	_scrim.name = "Scrim"
	_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var scrim_col: Color = UIStyles.COLORS.background_dark
	scrim_col.a = 0.6
	_scrim.color = scrim_col
	add_child(_scrim)
	_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_panel = Control.new()
	_panel.name = "Panel"
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.clip_contents = true
	add_child(_panel)

	# A band card owns no painted render (T126): the same card layout stands on
	# the plain palette card surface instead of borrowing another place's art.
	_backdrop = Panel.new()
	_backdrop.name = "Backdrop"
	_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop.add_theme_stylebox_override("panel", UIStyles.create_panel_style(
		UIStyles.COLORS.background, UIStyles.COLORS.accent_gold, 2, "lg", "md"))
	_backdrop.visible = false
	_panel.add_child(_backdrop)
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_art = CardArtScript.new()
	_art.name = "Art"
	_art.set("top_veil", 0.18)
	_art.set("foot_veil", 0.95)
	_art.set("focus", Vector2(0.5, 0.42))
	_panel.add_child(_art)
	_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_textbox = VBoxContainer.new()
	_textbox.name = "Text"
	_textbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_textbox.add_theme_constant_override("separation", UIStyles.space("xs"))
	_panel.add_child(_textbox)

	_kicker = Label.new()
	_kicker.name = "Kicker"
	_kicker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_kicker.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	_kicker.add_theme_color_override("font_color", UIStyles.COLORS.accent_gold)
	_textbox.add_child(_kicker)

	_title = Label.new()
	_title.name = "Title"
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title.theme_type_variation = "DisplayLabel"
	_title.add_theme_font_size_override("font_size", int(UIStyles.font_rung("display") * HERO_TITLE_SCALE))
	_textbox.add_child(_title)

	_rule = ColorRect.new()
	_rule.name = "Rule"
	_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rule.custom_minimum_size = Vector2(RULE_W, RULE_H)
	_rule.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var rule_col: Color = UIStyles.COLORS.accent_gold
	rule_col.a = RULE_ALPHA
	_rule.color = rule_col
	_textbox.add_child(_rule)

	_sub = Label.new()
	_sub.name = "Sub"
	_sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_sub.add_theme_font_size_override("font_size", UIStyles.font_rung("body"))
	_sub.add_theme_color_override("font_color", UIStyles.COLORS.text_primary)
	_textbox.add_child(_sub)

	_hint = Label.new()
	_hint.name = "NextUnwalkedHint"
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.add_theme_font_size_override("font_size", UIStyles.font_rung("small"))
	_hint.add_theme_color_override("font_color", UIStyles.COLORS.text_secondary)
	_hint.visible = false
	_textbox.add_child(_hint)


func _layout() -> void:
	if _panel == null:
		return
	var w := size.x
	var h := size.y
	if w <= 0.0 or h <= 0.0:
		return
	var aspect := 16.0 / 9.0
	var pw: float = minf(PANEL_MAX_W, w - 2.0 * SIDE_MARGIN)
	var ph: float = pw / aspect
	var max_h: float = h - 2.0 * TOP_BOTTOM_MARGIN
	if ph > max_h:
		ph = maxf(max_h, 120.0)
		pw = ph * aspect
	_panel.position = Vector2(round((w - pw) * 0.5), round((h - ph) * 0.5))
	_panel.size = Vector2(pw, ph)
	# Text block sits at the bottom-left of the card, over the heaviest veil.
	var inner_w: float = maxf(pw - 2.0 * PANEL_PAD, 80.0)
	_sub.custom_minimum_size = Vector2(inner_w, 0.0)
	_title.custom_minimum_size = Vector2(inner_w, 0.0)
	_kicker.custom_minimum_size = Vector2(inner_w, 0.0)
	_hint.custom_minimum_size = Vector2(inner_w, 0.0)
	_textbox.custom_minimum_size = Vector2(inner_w, 0.0)
	_textbox.position = Vector2(PANEL_PAD, 0.0)
	_textbox.size = Vector2(inner_w, 10.0)
	var th: float = _textbox.get_combined_minimum_size().y
	_textbox.size = Vector2(inner_w, th)
	_textbox.position = Vector2(PANEL_PAD, maxf(PANEL_PAD, ph - PANEL_PAD - th))


# == PLAYBACK ================================================================

func _play(key: String, kind: String, kicker: String, title: String, sub: String, art_path: String, hold: float, hint: String = "") -> bool:
	var tex: Texture2D = null
	if art_path != "":
		tex = load(art_path) as Texture2D
		if tex == null:
			return false
	_key = key
	_kind = kind
	_hold = maxf(0.0, hold)
	_kicker.text = kicker
	_title.text = title
	_sub.text = sub
	_hint.text = hint
	_hint.visible = hint != ""
	_art.call("set_art", tex)
	_art.visible = tex != null
	if _backdrop != null:
		_backdrop.visible = tex == null
	UIStyles.apply_accessibility(self, title, sub if hint == "" else "%s %s" % [sub, hint])
	_layout()
	visible = true
	modulate.a = 0.0
	_t = 0.0
	_state = 1
	set_process(true)
	splash_shown.emit(kind, key)
	return true


func _process(delta: float) -> void:
	if not _initial_zone_checked:
		_initial_zone_wait += delta
		if _try_show_initial_zone() or _initial_zone_wait >= INITIAL_ZONE_WAIT_S:
			_initial_zone_checked = true
		if _state == 0:
			if _initial_zone_checked:
				set_process(false)
			return
	# A card never plays behind the loading screen: while the boot overlay
	# (or the HUD's own LoadingUI) still covers the HUD, fade-in and hold wait.
	# Entering the world fires player_entered_zone inside the swap, seconds
	# before the overlay lifts, so without this the zone card finished unseen.
	if (_state == 1 or _state == 2) and _covered_by_loading():
		return
	match _state:
		1:
			_t += delta
			modulate.a = clampf(_t / FADE_IN_S, 0.0, 1.0)
			if _t >= FADE_IN_S:
				_state = 2
				_t = 0.0
		2:
			_t += delta
			if _t >= _hold:
				_state = 3
				_t = 0.0
		3:
			_t += delta
			modulate.a = clampf(1.0 - _t / FADE_OUT_S, 0.0, 1.0)
			if _t >= FADE_OUT_S:
				_finish()
		_:
			set_process(false)


## True while a loading overlay sits in front of the HUD layer: the
## persistent boot overlay (GameManager) or the HUD's own LoadingUI.
func _covered_by_loading() -> bool:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return false
	var boot := tree.root.get_node_or_null("BootLoadingLayer/BootLoadingOverlay") as CanvasItem
	if boot != null and boot.visible:
		return true
	var par := get_parent()
	if par != null:
		var hud_loading := par.get_node_or_null("LoadingUI") as CanvasItem
		if hud_loading != null and hud_loading.visible:
			return true
	return false


## True once the local player has a zone in ZoneManager. Called every frame
## while the banner is idle right after world load.
func _try_show_initial_zone() -> bool:
	var pm := get_node_or_null("/root/PlayerManager")
	if pm == null:
		return false
	var player = pm.get("local_player")
	if player == null or not is_instance_valid(player):
		return false
	var zm := get_node_or_null("/root/ZoneManager")
	if zm == null:
		return false
	var zone = null
	if zm.has_method("get_entity_zone"):
		zone = zm.get_entity_zone(player)
	if zone == null and zm.has_method("get_entity_zone_id") and zm.has_method("get_zone"):
		var zid := str(zm.get_entity_zone_id(player))
		if zid != "":
			zone = zm.get_zone(zid)
	if zone == null or str(zone.get("id")) == "":
		return false
	_on_player_entered_zone(player, zone)
	return true


func _finish() -> void:
	var done_key := _key
	_state = 0
	_t = 0.0
	_key = ""
	_kind = ""
	visible = false
	modulate.a = 0.0
	set_process(false)
	splash_finished.emit(done_key)


## Test / script seam: advance the card clock without waiting real frames.
## Steps in small slices so one big call crosses fade-in, hold and fade-out
## exactly as real frames would.
func advance(delta: float) -> void:
	var left := maxf(delta, 0.0)
	while left > 0.0 and _state != 0:
		var step: float = minf(left, 0.05)
		_process(step)
		left -= step


# == SOURCES =================================================================

func _connect_sources() -> void:
	if _connections_done:
		return
	_connections_done = true
	var zm := get_node_or_null("/root/ZoneManager")
	if zm != null and zm.has_signal("player_entered_zone") \
			and not zm.player_entered_zone.is_connected(_on_player_entered_zone):
		zm.player_entered_zone.connect(_on_player_entered_zone)
	if zm != null and zm.has_signal("player_first_entered_band") \
			and not zm.player_first_entered_band.is_connected(_on_player_first_entered_band):
		zm.player_first_entered_band.connect(_on_player_first_entered_band)
	var hub := get_node_or_null("/root/EventHub")
	if hub != null and hub.has_signal("entity_spawned") \
			and not hub.entity_spawned.is_connected(_on_entity_spawned):
		hub.entity_spawned.connect(_on_entity_spawned)


func _on_player_entered_zone(player, zone) -> void:
	if zone == null:
		return
	var zone_id: String = str(zone.get("id"))
	if zone_id == "" or not ZONE_KEYS.has(zone_id):
		return
	var pm := get_node_or_null("/root/PlayerManager")
	var local_id: String = ""
	if pm != null and pm.has_method("get_local_player_id"):
		local_id = str(pm.get_local_player_id())
	var pid: String = str(player.get("entity_id")) if player != null else ""
	if local_id != "" and pid != "" and pid != local_id:
		return
	var display: String = ""
	var raw_display = zone.get("display_name")
	if raw_display != null:
		display = str(raw_display).strip_edges()
	if display == "" or display == "Unknown Zone":
		display = str(ZONE_KEYS[zone_id]).capitalize()
	show_zone(zone_id, display)


func _on_player_first_entered_band(player, band_id: String) -> void:
	if str(band_id) == "":
		return
	var pm := get_node_or_null("/root/PlayerManager")
	var local_id: String = ""
	if pm != null and pm.has_method("get_local_player_id"):
		local_id = str(pm.get_local_player_id())
	var pid: String = str(player.get("entity_id")) if player != null else ""
	if local_id != "" and pid != "" and pid != local_id:
		return
	show_band(str(band_id))


func _on_entity_spawned(entity, metadata) -> void:
	if metadata == null or not ("spawn_type" in metadata):
		return
	if int(metadata.spawn_type) != int(SpawnMetadataScript.SpawnType.WORLD_BOSS):
		return
	var display: String = str(metadata.display_name) if "display_name" in metadata else ""
	var ids: Array = []
	if "entity_id" in metadata:
		ids.append(str(metadata.entity_id))
	if entity != null and "entity_data" in entity and entity.entity_data != null \
			and "id" in entity.entity_data:
		ids.append(str(entity.entity_data.id))
	var boss_id := resolve_boss_id(ids, display)
	if boss_id == "":
		return
	show_boss(boss_id)
