# test_world_band_arrivals.gd - THE BAND ARRIVAL RECEIPT (T126):
#
#   A. THE BAND LAW: the real moon provider names its three bands by direction
#      and the real GlobeMoon names them by position; the real GlobeUnderworld
#      places seats for all five outer bands and names each from its seat,
#      while the camp itself claims no band.
#   B. THE ARRIVAL CARD: entering a moon band (and each underworld outer band)
#      raises the real SplashBanner with that band's own lore title and
#      first-sight line, kind "band".
#   C. NO DOUBLE FIRE: polling the same band again in the session raises no
#      second card and adds no second ledger row; every place fires once.
#   D. TUNNEL / LOADING GUARD: a body passing through a band during a loading
#      cover, or holding stale moon coordinates while back on the main world,
#      does not raise a card or enter the ledger.
#   E. THE CHRONICLE: after the band visits the real ChronicleUI lists the
#      band title and its lore text under "Places You Have Walked".
#
# Receipt-lore: script-mode law -- real MoonProvider, real GlobeMoon and
# GlobeUnderworld scenes, real ZoneManager ledger, real SplashBanner, real
# ChronicleUI.
extends SceneTree

const MOON_SCENE := "res://scenes/worlds/globe_moon.tscn"
const UNDER_SCENE := "res://scenes/worlds/globe_underworld.tscn"
const PLAYER_ID := "band_arrival_probe"
const MOON_BANDS := ["biome_moon_regolith", "biome_moon_crater", "biome_moon_rim"]
const UNDER_BANDS := [
	"biome_underworld_crag_ring",
	"biome_underworld_dead_grove",
	"biome_underworld_mycelium_field",
	"biome_underworld_stalagmite_runs",
	"biome_underworld_odd_grasses",
]
const TILE_LIFT_MOON := 0.52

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


func _collect_labels(node: Node, out: Array) -> void:
	if node is Label:
		out.append((node as Label).text)
	for child in node.get_children():
		_collect_labels(child, out)


func _band_title(ds, band_id: String) -> String:
	var row: Dictionary = ds.get_lore_for_band(band_id)
	return str(row.get("title", ""))


func _band_sight(ds, band_id: String) -> String:
	var row: Dictionary = ds.get_lore_for_band(band_id)
	return str(row.get("first_sight", ""))


func _run() -> void:
	await process_frame
	await process_frame
	var ds = root.get_node_or_null("DataService")
	var zm = root.get_node_or_null("ZoneManager")
	var pm = root.get_node_or_null("PlayerManager")
	var scope = root.get_node_or_null("ScopeService")
	_check(ds != null and zm != null and pm != null and scope != null,
		"DataService, ZoneManager, PlayerManager and ScopeService present")
	if ds == null or zm == null or pm == null or scope == null:
		_finish()
		return

	# --- A. THE BAND LAW ----------------------------------------------------
	var moon_packed = load(MOON_SCENE)
	_check(moon_packed != null, "moon scene loads")
	if moon_packed == null:
		_finish()
		return
	var moon: Node3D = moon_packed.instantiate()
	root.add_child(moon)
	await _frames(3)
	var moon_provider = moon.get("_provider")
	var moon_root: Node3D = moon.get("world_root")
	var moon_radius: float = float(moon.get("planet_radius"))
	var bad_moon := []
	for spec in [
		[Vector3(0, 1, 0), "biome_moon_crater"],
		[Vector3(sin(0.38), cos(0.38), 0.0), "biome_moon_rim"],
		[Vector3(0, 0, 1), "biome_moon_regolith"],
	]:
		var got := str(moon_provider.band_id(spec[0])) if moon_provider != null else ""
		if got != str(spec[1]):
			bad_moon.append("%s -> %s" % [str(spec[0]), got])
	_check(bad_moon.is_empty(), "the real moon provider names its three bands by direction", str(bad_moon))
	var landing_dir: Vector3 = moon_provider.landing_dir()
	var landing_pos: Vector3 = moon_root.global_position + landing_dir * (moon_radius + TILE_LIFT_MOON + float(moon_provider.walk_height(landing_dir)) + 1.0)
	var moon_ids := {}
	for d in [Vector3(0, 1, 0), Vector3(sin(0.38), cos(0.38), 0.0), Vector3(0, 0, 1)]:
		var p: Vector3 = moon_root.global_position + d * moon_radius
		var bid := str(moon.band_id_at(p))
		if bid != "":
			moon_ids[bid] = true
	_check(moon_ids.size() == 3 and moon_ids.has("biome_moon_crater") and moon_ids.has("biome_moon_rim") and moon_ids.has("biome_moon_regolith"),
		"the real moon globe resolves all three standable bands by position", str(moon_ids.keys()))
	var landing_band := str(moon.band_id_at(landing_pos))

	var under_packed = load(UNDER_SCENE)
	_check(under_packed != null, "underworld scene loads")
	if under_packed == null:
		_finish()
		return
	var under: Node3D = under_packed.instantiate()
	root.add_child(under)
	await _frames(3)
	var under_root: Node3D = under.get("world_root")
	var under_camp: Vector3 = under_root.global_position + Vector3(0, 2000, 0)
	var under_seats := {}
	var missing_under := []
	for bid in UNDER_BANDS:
		var seats: Array = under.band_seat_positions(bid)
		under_seats[bid] = seats
		if seats.is_empty():
			missing_under.append(bid)
		elif str(under.band_id_at(seats[0])) != bid:
			missing_under.append("%s found %s" % [bid, str(under.band_id_at(seats[0]))])
	_check(missing_under.is_empty(),
		"the real underworld globe places seats and resolves all five outer bands", str(missing_under))
	_check(str(under.band_id_at(under_camp)) == "",
		"the underworld camp itself claims no outer band", str(under.band_id_at(under_camp)))

	# --- B/C/D. THE ARRIVAL CARD, LEDGER, AND GUARDS ------------------------
	var PlayerScript = load("res://entities/player/player_base.gd")
	var body = PlayerScript.new()
	body.entity_id = PLAYER_ID
	body.display_name = "Band Arrival Probe"
	body.level = 60
	body.name = "BandArrivalProbeBody"
	root.add_child(body)
	await process_frame
	pm.set_local_player(body)
	zm.clear_session_visits(PLAYER_ID)
	body.set_physics_process(false)

	var layer := CanvasLayer.new()
	layer.name = "BandArrivalSplashLayer"
	root.add_child(layer)
	var banner: Control = load("res://ui/components/splash_banner.gd").new()
	banner.name = "BandArrivalSplash"
	layer.add_child(banner)
	banner.size = Vector2(1280, 720)
	await _frames(3)

	var main_root := Node3D.new()
	main_root.name = "BandArrivalMainRoot"
	root.add_child(main_root)

	# Enter the moon: the landing flat stands in the Rim band.
	var entered := bool(scope.enter_world_scope(PLAYER_ID, "moon", moon_root, true))
	body.global_position = landing_pos
	await process_frame
	_check(entered and str(scope.world_of(PLAYER_ID)) == "moon",
		"the probe enters the moon world scope", "scope=%s" % str(scope.world_of(PLAYER_ID)))
	zm._poll_band_arrivals()
	await process_frame
	_check(landing_band == "biome_moon_rim", "the moon landing flat resolves to the Rim band", landing_band)
	_check(banner.is_showing() and banner.current_key() == "biome_moon_rim" and banner.current_kind() == "band",
		"entering the moon Rim band raises the band arrival card", "key=%s kind=%s" % [banner.current_key(), banner.current_kind()])
	_check(banner._title.text == _band_title(ds, "biome_moon_rim") and banner._sub.text == _band_sight(ds, "biome_moon_rim"),
		"the band card carries that band's own lore title and first-sight line",
		"%s / %s" % [banner._title.text, banner._sub.text])
	_check(banner._backdrop.visible and not banner._art.visible,
		"a band card stands on the plain card surface (no borrowed place art)")
	banner.advance(1.0 + banner.HOLD_ZONE_S + 1.0)
	await process_frame
	_check(not banner.is_showing(), "the band arrival card hides after its hold")
	# Same band again: no second card, no second ledger row.
	zm._poll_band_arrivals()
	_check(not banner.is_showing(), "a second poll in the same band raises no second card")
	_check(zm.poll_band_arrival(body) == "", "the same band cannot fire twice in a session")

	# Loading cover: moving to the crater band under a loading overlay fires nothing.
	body.global_position = moon_root.global_position + Vector3(0, 1, 0) * (moon_radius + 4.0)
	var boot_layer := CanvasLayer.new()
	boot_layer.name = "BootLoadingLayer"
	root.add_child(boot_layer)
	var overlay := Control.new()
	overlay.name = "BootLoadingOverlay"
	overlay.visible = true
	boot_layer.add_child(overlay)
	zm._poll_band_arrivals()
	_check(not banner.is_showing() and not zm.visited_place_ids(PLAYER_ID).has("biome_moon_crater"),
		"a band crossed under a loading cover raises no card and enters no ledger")
	overlay.visible = false
	zm._poll_band_arrivals()
	await process_frame
	_check(banner.is_showing() and banner.current_key() == "biome_moon_crater",
		"after the loading cover lifts, standing in the crater band raises its card", banner.current_key())
	_check(banner._title.text == _band_title(ds, "biome_moon_crater") and banner._sub.text == _band_sight(ds, "biome_moon_crater"),
		"the crater band card carries its own title and first-sight line")
	banner.advance(1.0 + banner.HOLD_ZONE_S + 1.0)
	await process_frame
	boot_layer.queue_free()

	# Transit: stale moon coordinates while back on the main world fire nothing.
	var left := bool(scope.exit_to_world(PLAYER_ID, "main", main_root, true))
	body.global_position = main_root.global_position + Vector3(0, moon_radius, 0)
	zm._poll_band_arrivals()
	_check(left and str(scope.world_of(PLAYER_ID)) == "main" and not banner.is_showing() \
			and not zm.visited_place_ids(PLAYER_ID).has("biome_moon_regolith"),
		"a body holding a moon band's coordinates on the main world raises no card")

	# Back on the moon, the regolith band is the third distinct moon band.
	scope.enter_world_scope(PLAYER_ID, "moon", moon_root, true)
	body.global_position = moon_root.global_position + Vector3(0, 0, 1) * (moon_radius + 4.0)
	zm._poll_band_arrivals()
	await process_frame
	_check(banner.is_showing() and banner.current_key() == "biome_moon_regolith" \
			and banner._title.text == _band_title(ds, "biome_moon_regolith") \
			and banner._sub.text == _band_sight(ds, "biome_moon_regolith"),
		"the regolith band raises its own title and first-sight line", banner.current_key())
	banner.advance(1.0 + banner.HOLD_ZONE_S + 1.0)
	await process_frame

	# Every underworld outer band fires once with its own card.
	scope.enter_world_scope(PLAYER_ID, "underworld", under_root, true)
	var under_bad := []
	for bid in UNDER_BANDS:
		var seats: Array = under_seats.get(bid, [])
		if seats.is_empty():
			under_bad.append("%s no seat" % bid)
			continue
		body.global_position = seats[0]
		zm._poll_band_arrivals()
		await process_frame
		if not banner.is_showing() or banner.current_key() != bid or banner.current_kind() != "band":
			under_bad.append("%s card key=%s" % [bid, banner.current_key()])
		elif banner._title.text != _band_title(ds, bid) or banner._sub.text != _band_sight(ds, bid):
			under_bad.append("%s card text" % bid)
		banner.advance(1.0 + banner.HOLD_ZONE_S + 1.0)
		await process_frame
		if _band_refired(banner, zm, PLAYER_ID, body):
			under_bad.append("%s double" % bid)
	_check(under_bad.is_empty(),
		"all five underworld outer bands raise their own cards once with their own lore", str(under_bad))

	# One ledger, visit order, no duplicate place ids.
	var ordered: Array = zm.visited_place_ids(PLAYER_ID)
	var expected_order: Array = ["biome_moon_rim", "biome_moon_crater", "biome_moon_regolith"]
	expected_order.append_array(UNDER_BANDS)
	var unique := {}
	for pid in ordered:
		unique[pid] = true
	_check(ordered == expected_order,
		"the session ledger lists all eight bands once in visit order", "%d entries %s" % [ordered.size(), str(ordered)])
	_check(unique.size() == ordered.size(), "no place fires twice in one session")

	# --- E. THE CHRONICLE ---------------------------------------------------
	var sign_svc = root.get_node_or_null("SignService")
	var acts_svc = root.get_node_or_null("ActsService")
	if sign_svc != null and sign_svc.has_method("ensure_initialized"):
		sign_svc.ensure_initialized()
	if acts_svc != null and acts_svc.has_method("ensure_initialized"):
		acts_svc.ensure_initialized()
	var chronicle: Control = load("res://ui/components/chronicle_ui.gd").new()
	chronicle.name = "BandArrivalChronicle"
	root.add_child(chronicle)
	await _frames(2)
	chronicle.open(PLAYER_ID)
	await _frames(2)
	var labels: Array = []
	_collect_labels(chronicle._sections, labels)
	var rim_row: Dictionary = ds.get_lore_for_band("biome_moon_rim")
	var crag_row: Dictionary = ds.get_lore_for_band("biome_underworld_crag_ring")
	_check(labels.has("Places You Have Walked"), "the Chronicle lists the places you have walked")
	_check(labels.has("%s [seen]" % str(rim_row.get("title", ""))) and labels.has(str(rim_row.get("overview", ""))),
		"the Chronicle lists a walked moon band with its lore text and seen mark", str(rim_row.get("title", "")))
	_check(labels.has("%s [seen]" % str(crag_row.get("title", ""))) and labels.has(str(crag_row.get("overview", ""))),
		"the Chronicle lists a walked underworld band with its lore text and seen mark", str(crag_row.get("title", "")))
	var all_band_titles := true
	for bid in expected_order:
		if not labels.has("%s [seen]" % _band_title(ds, bid)):
			all_band_titles = false
	_check(all_band_titles, "the Chronicle lists all eight walked bands by their lore titles")

	# --- CLEANUP ------------------------------------------------------------
	if str(scope.world_of(PLAYER_ID)) != "main":
		scope.exit_to_world(PLAYER_ID, "main", main_root, true)
	if body.get_parent() != null:
		body.get_parent().remove_child(body)
	root.add_child(body)
	pm.set_local_player(null)
	zm.clear_session_visits(PLAYER_ID)
	if scope.has_method("_scopes"):
		scope._scopes.erase(PLAYER_ID)
	chronicle.queue_free()
	layer.queue_free()
	body.queue_free()
	moon.queue_free()
	under.queue_free()
	main_root.queue_free()
	await _frames(2)
	_finish()


func _band_refired(banner, zm, player_id: String, body) -> bool:
	var before: int = int(zm.visited_place_ids(player_id).size())
	zm._poll_band_arrivals()
	return banner.is_showing() or zm.visited_place_ids(player_id).size() != before \
		or zm.poll_band_arrival(body) != ""


func _finish() -> void:
	print("--- WORLD BAND ARRIVALS RECEIPT: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
