## test_story_splash - the zone / boss arrival card and the service-interior
## panel backdrops (T073-SYN-3E35F).
##
## Checks, with no window needed:
##   * every zone, boss and interior the UI can name has its texture on disk;
##   * the banner shows the right art + words for a zone and for a boss, fades
##     in, holds and hides again, ignores zones without art, guards a repeat
##     zone inside its window, and shows a boss once per session;
##   * the spawn bridge (SpawnMetadata world boss) and the target resolver
##     pick the right boss id;
##   * UIPanel.set_interior_art attaches ONE backdrop behind the content box,
##     keeps it first, and stays silent for a missing file;
##   * hud_layer.tscn carries the SplashBanner node above the HUD panels.
extends SceneTree

const SpawnMetadataScript = preload("res://core/events/spawn_metadata.gd")


class FakePlayer:
	extends Node
	var entity_id: String = "p1"

var _passed := 0
var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("  ok    %s%s" % [name, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_failed += 1
		print("  FAIL  %s%s" % [name, ("  (" + detail + ")") if detail != "" else ""])


func _settle(n: int = 3) -> void:
	for _i in n:
		await process_frame


func _run() -> void:
	_test_art_on_disk()
	_test_static_resolvers()
	await _test_banner_playback()
	await _test_sources()
	await _test_initial_zone()
	await _test_panel_interior_art()
	_test_hud_scene_wiring()
	print("test_story_splash: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _test_art_on_disk() -> void:
	var SB = load("res://ui/components/splash_banner.gd")
	_check("the banner lists 20 zones", SB.ZONE_KEYS.size() == 20, str(SB.ZONE_KEYS.size()))
	var zone_ok := 0
	for zid in SB.ZONE_KEYS.keys():
		var p: String = SB.zone_art_path(zid)
		if p != "" and ResourceLoader.exists(p):
			zone_ok += 1
		else:
			_check("zone art %s" % zid, false, p)
	_check("every zone has its splash texture", zone_ok == SB.ZONE_KEYS.size(), "%d/%d" % [zone_ok, SB.ZONE_KEYS.size()])
	var ds := root.get_node_or_null("DataService")
	var line_ok := 0
	for zid in SB.ZONE_KEYS.keys():
		var row: Dictionary = ds.get_lore_for_zone(zid) if ds != null and ds.has_method("get_lore_for_zone") else {}
		if str(row.get("first_sight", "")) != "" and str(row.get("title", "")) != "":
			line_ok += 1
		else:
			_check("zone lore row %s" % zid, false, str(row.get("id", "")))
	_check("every zone has its authored lore title and one line", line_ok == SB.ZONE_KEYS.size(), str(line_ok))
	var boss_ok := 0
	for bid in SB.BOSS_LINES.keys():
		if ResourceLoader.exists(SB.boss_art_path(bid)):
			boss_ok += 1
	_check("every world boss has its splash texture (5)", boss_ok == 5 and SB.BOSS_LINES.size() == 5, "%d/%d" % [boss_ok, SB.BOSS_LINES.size()])
	var interiors := ["vault", "blacksmith", "academy", "storekeeper", "inn", "dwelling", "gateway"]
	var int_ok := 0
	for key in interiors:
		if ResourceLoader.exists("res://ui/textures/interiors/interior_%s.webp" % key):
			int_ok += 1
	_check("all seven service interiors have a backdrop", int_ok == interiors.size(), "%d/%d" % [int_ok, interiors.size()])
	_check("an unknown zone has no art path", SB.zone_art_path("zone_test_arena") == "")
	_check("an unknown boss has no art path", SB.boss_art_path("nope") == "")


func _test_static_resolvers() -> void:
	var SB = load("res://ui/components/splash_banner.gd")
	_check("boss id resolves from the arrival name",
		SB.resolve_boss_id([], "The Clockwork Saint") == "clockwork_saint",
		SB.resolve_boss_id([], "The Clockwork Saint"))
	_check("boss id resolves without the article",
		SB.resolve_boss_id([], "trench sentinel") == "trench_sentinel",
		SB.resolve_boss_id([], "trench sentinel"))
	_check("boss id resolves from an id candidate",
		SB.resolve_boss_id(["enemy_12", "forest_void_lord"], "Void Lord") == "forest_void_lord")
	_check("an unknown name resolves to nothing", SB.resolve_boss_id([], "Some Elite") == "")


func _new_banner():
	var SB = load("res://ui/components/splash_banner.gd")
	var layer := CanvasLayer.new()
	layer.name = "TestSplashLayer"
	root.add_child(layer)
	var b: Control = SB.new()
	b.name = "TestSplash"
	layer.add_child(b)
	b.size = Vector2(1280, 720)
	return b


func _free_banner(b: Node) -> void:
	var layer := b.get_parent()
	layer.queue_free()
	await _settle(2)


func _test_banner_playback() -> void:
	var b = _new_banner()
	await _settle(3)
	_check("a fresh banner is hidden and idle", not b.visible and not b.is_showing())
	_check("the banner never eats the mouse", b.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	_check("no art yet keeps the card hidden", not b.show_zone("zone_test_arena", "Test Arena"))
	_check("still idle after the refused zone", not b.is_showing())

	var ok: bool = b.show_zone("zone_starter_plains", "Meadowhaven")
	_check("zone card shows", ok and b.visible and b.is_showing(), b.current_key())
	_check("zone card stamps the zone name", b._title.text == "Meadowhaven", b._title.text)
	_check("zone card kicker says ENTERING", b._kicker.text == "ENTERING", b._kicker.text)
	var ds := root.get_node_or_null("DataService")
	var plains_lore: Dictionary = ds.get_lore_for_zone("zone_starter_plains") if ds != null and ds.has_method("get_lore_for_zone") else {}
	_check("zone card carries the zone's authored first-sight line",
		not plains_lore.is_empty() and b._sub.text == str(plains_lore.get("first_sight", "")), b._sub.text)
	_check("zone card title is the zone's authored lore title",
		not plains_lore.is_empty() and b._title.text == str(plains_lore.get("title", "")), b._title.text)
	_check("zone card paints its texture", b._art.get("_art") != null)
	_check("zone card sits inside the canvas", b._panel.size.x <= 1280.0 and b._panel.size.y <= 720.0,
		"%s at %s" % [str(b._panel.size), str(b._panel.position)])
	_check("the same zone cannot stack on itself", not b.show_zone("zone_starter_plains", "Meadowhaven"))

	b.advance(0.4)
	_check("fade-in completes to opaque", is_equal_approx(b.modulate.a, 1.0), str(b.modulate.a))
	b.advance(b.HOLD_ZONE_S + 0.05)
	_check("hold ends into the fade-out", b._state == 3, str(b._state))
	b.advance(b.FADE_OUT_S + 0.05)
	_check("the card hides after its hold", not b.visible and not b.is_showing())
	_check("a repeat entering the same zone is guarded", not b.show_zone("zone_starter_plains", "Meadowhaven"))

	ok = b.show_zone("zone_forest_meadow", "Gloamwood Meadow")
	_check("another zone replaces the cooldown", ok and b._title.text == "Gloamwood Meadow", b._title.text)
	# The loading cover: a card raised during a load waits for the cover to lift.
	var boot_layer := CanvasLayer.new()
	boot_layer.name = "BootLoadingLayer"
	root.add_child(boot_layer)
	var boot_cover := Control.new()
	boot_cover.name = "BootLoadingOverlay"
	boot_layer.add_child(boot_cover)
	boot_cover.visible = true
	b.advance(1.0)
	_check("a card under the loading cover does not burn its clock", b._state == 1 and is_equal_approx(b.modulate.a, 0.0),
		"state %d alpha %.2f" % [b._state, b.modulate.a])
	boot_cover.visible = false
	b.advance(0.5)
	_check("the card plays once the cover lifts", b._state == 2 and is_equal_approx(b.modulate.a, 1.0),
		"state %d alpha %.2f" % [b._state, b.modulate.a])
	boot_layer.queue_free()
	await _settle(1)
	b.advance(1.0 + b.HOLD_ZONE_S + 1.0)

	ok = b.show_boss("forest_void_lord")
	_check("boss intro shows", ok and b.visible and b.current_kind() == "boss", b.current_key())
	_check("boss intro names the boss", b._title.text == "The Forest Devourer", b._title.text)
	_check("boss kicker says WORLD BOSS", b._kicker.text == "WORLD BOSS", b._kicker.text)
	_check("boss intro carries its line", b._sub.text == b.BOSS_LINES["forest_void_lord"][1], b._sub.text)
	b.advance(1.0 + b.HOLD_BOSS_S + 1.0)
	_check("boss card hides after its hold", not b.visible)
	_check("a boss intro is once per session", not b.show_boss("forest_void_lord"))
	_check("an unknown boss never shows", not b.show_boss("crab_king"))
	_check("force re-shows a seen boss", b.show_boss("forest_void_lord", 0.1, true))
	b.advance(2.0)
	await _free_banner(b)


func _test_sources() -> void:
	var b = _new_banner()
	await _settle(3)
	# Spawn bridge: a world boss metadata resolves by arrival name.
	var md = SpawnMetadataScript.world_boss("The Trench Sentinel", "zone_sundered_sea", Vector3.ZERO, 45)
	b._on_entity_spawned(null, md)
	_check("world-boss spawn metadata raises its card", b.is_showing() and b.current_key() == "trench_sentinel", b.current_key())
	b.advance(1.0 + b.HOLD_BOSS_S + 1.0)
	# A plain enemy metadata never raises a card.
	var normal_md = SpawnMetadataScript.enemy("Root-Crab", "zone_starter_plains", Vector3.ZERO, 2)
	b._on_entity_spawned(null, normal_md)
	_check("a normal enemy spawn stays silent", not b.is_showing())
	# Target resolver: dict and object targets.
	_check("dict target resolves", b.show_boss_for_target({"display_name": "The Vault Warden", "entity_id": "enemy_77"})
		and b.current_key() == "vault_warden", b.current_key())
	b.advance(1.0 + b.HOLD_BOSS_S + 1.0)
	_check("dict target with entity_data id resolves",
		b.show_boss_for_target({"display_name": "Colossus", "entity_data": {"id": "mossbound_herald"}})
		and b.current_key() == "mossbound_herald", b.current_key())
	b.advance(1.0 + b.HOLD_BOSS_S + 1.0)
	_check("a non-boss target is ignored", not b.show_boss_for_target({"display_name": "Grey Wolf"}))
	_check("a null target is ignored", not b.show_boss_for_target(null))
	await _free_banner(b)


func _test_initial_zone() -> void:
	# Entering the world places the local player in a zone with no crossing
	# signal. The banner asks ZoneManager for that zone and shows its card
	# (it then waits under the loading cover until the world is on screen).
	var pm := root.get_node_or_null("PlayerManager")
	var zm := root.get_node_or_null("ZoneManager")
	_check("PlayerManager and ZoneManager are up for the probe", pm != null and zm != null)
	if pm == null or zm == null:
		return
	var zone = load("res://core/schemas/zone_data.gd").new()
	zone.id = "zone_dark_highlands"
	zone.display_name = "Dark Highlands"
	var prev_zone = zm._zones.get("zone_dark_highlands")
	zm._zones["zone_dark_highlands"] = zone
	var player := FakePlayer.new()
	player.entity_id = "splash_probe_player"
	pm.set_local_player(player)
	var b = _new_banner()
	await _settle(3)
	_check("the banner keeps its clock on until the first zone is known", b.is_processing())
	await _settle(2)
	_check("no zone yet keeps the card hidden", not b.is_showing())
	zm._entity_zones["splash_probe_player"] = "zone_dark_highlands"
	await _settle(3)
	_check("the zone the player loaded into shows its card", b.is_showing() and b.current_key() == "zone_dark_highlands",
		b.current_key())
	_check("the first-zone card names the zone", b._title.text == "Dark Highlands", b._title.text)
	_check("the first-zone card runs once", not b.show_zone("zone_dark_highlands", "Dark Highlands"))
	b.advance(1.0 + b.HOLD_ZONE_S + 1.0)
	await _settle(2)
	_check("after the first card the banner is idle again", not b.is_showing() and not b.is_processing())
	await _free_banner(b)
	pm.set_local_player(null)
	zm._entity_zones.erase("splash_probe_player")
	if prev_zone == null:
		zm._zones.erase("zone_dark_highlands")
	else:
		zm._zones["zone_dark_highlands"] = prev_zone
	player.free()


func _test_panel_interior_art() -> void:
	var UIPanelScript = load("res://ui/components/ui_panel.gd")
	var p: Control = UIPanelScript.new()
	p.name = "TestPanel"
	root.add_child(p)
	await _settle(4)
	p.set_interior_art("res://ui/textures/interiors/interior_vault.webp")
	await _settle(3)
	var panel := p.get_node_or_null("Panel")
	_check("the panel exists", panel != null)
	var art := p.get_node_or_null("Panel/InteriorArt")
	_check("interior art attaches inside the panel", art != null)
	_check("interior art is the first child (behind the content)", panel.get_child_count() > 0 and panel.get_child(0).name == "InteriorArt",
		str(panel.get_child(0).name) if panel.get_child_count() > 0 else "empty")
	_check("interior art carries its texture", art != null and art.get("_art") != null)
	_check("interior art is mouse-transparent", art != null and art.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	p.set_interior_art("res://ui/textures/interiors/interior_vault.webp")
	await _settle(2)
	var count := 0
	for c in panel.get_children():
		if c.name == "InteriorArt":
			count += 1
	_check("setting the same art twice keeps ONE backdrop", count == 1, str(count))
	_check("the standard header still builds next to the art", p.get_node_or_null("Panel/Main/Header") != null)
	p.queue_free()
	await _settle(2)

	var q: Control = UIPanelScript.new()
	q.name = "TestPanelNoArt"
	root.add_child(q)
	await _settle(2)
	q.set_interior_art("res://ui/textures/interiors/does_not_exist.webp")
	await _settle(2)
	_check("a missing interior file attaches nothing", q.get_node_or_null("Panel/InteriorArt") == null)
	q.queue_free()
	await _settle(2)


func _test_hud_scene_wiring() -> void:
	var f := FileAccess.open("res://ui/hud/hud_layer.tscn", FileAccess.READ)
	_check("hud_layer.tscn is readable", f != null)
	if f == null:
		return
	var src := f.get_as_text()
	f.close()
	_check("hud_layer.tscn mounts SplashBanner", src.find("name=\"SplashBanner\"") >= 0)
	_check("hud_layer.tscn points at splash_banner.gd", src.find("res://ui/components/splash_banner.gd") >= 0)
	var idx_node := src.find("name=\"SplashBanner\"")
	var idx_menu := src.find("name=\"MenuManager\"")
	_check("SplashBanner sits under the HUD layer, not inside MenuManager (declared after it)",
		idx_node > 0 and idx_menu > 0 and idx_node > idx_menu)
