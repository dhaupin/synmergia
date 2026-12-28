## HousingService - plots, purchase, and placement of guards/ankhs.
##
## Housing + guards were built to share interfaces on purpose:
## PlacementAccess (core/schemas/placement_access.gd) is the single
## ownership-scope vocabulary, and placed objects (house guards,
## personal ankhs) are configured through the same evaluate() gate so
## guild halls / faction halls / personal houses all resolve access the
## same way.
##
## Flow: register_plot (world builder) -> purchase_plot (player pays)
## -> place_house_guard / place_personal_ankh. Plot, guard, ankh and
## default-house choices live in data/balance/housing_balance.tres.
## Every placed object lands inside the plot's access scope, so a
## guild-owned hall could later re-stamp access.scope = GUILD and the
## same guard/ankh rules follow automatically.
##
## Commands: /buyplot, /placeguard, /placeankh, /plotinfo, /buildhouse
## (wired in ChatService; this service exposes handle_housing_command).
## House TIERS (/buildhouse [tier]) are data: data/houses/*.tres read
## through DataService.get_house, so a new tier ships as a .tres.
extends Node

## THE PLOT CATALOG AND THE DEED (round 103).
##
## Before this, a plot existed only if a SCENE called `register_plot`, ownership
## lived only in `_plots` (a restart forgot every deed), and no surface listed a
## plot. The catalog is data now (`data/balance/housing_catalog.tres`, read
## through `DataService.get_housing_catalog()`) and the deed is one persisted
## record under ONE DictStore key -- the same store InventoryService,
## TradeService, TitleService and MarketService ride. Gold still moves through
## `_spend_gold`, the one purse path this service already used; there is no
## second ledger.
const DictStore = preload("res://adapters/persistence/dict_store.gd")
const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")

## The one store key: the whole deed book is one record, so a purchase and its
## owner can never be written on either side of a crash.
const OWNED_KEY: String = "housing:owned"
## plot_id -> [{visitor_id, visitor_name, at}], newest last. Persisted under
## its own key so the deed book keeps its shape.
const VISITORS_KEY: String = "housing:visitors"
## A plot keeps the newest MAX_VISITORS_PER_PLOT distinct visitors.
const MAX_VISITORS_PER_PLOT: int = 20

## The canon planet radius the seat math needs (the world record's radius; the
## boot world IS Synmergia at 20 km -- AGENTS.md).
const SEAT_PLANET_RADIUS: float = 20000.0
## How close a player must stand to a plot for the chat verbs to see it.
const PLOT_RADIUS_M: float = 12.0

const GuardDataScript = preload("res://core/schemas/guard_data.gd")
const PlacementAccessScript = preload("res://core/schemas/placement_access.gd")
# The guard actor script is loaded when a house guard is placed (T097), not
# with the autoload compile.
const GUARD_SCRIPT_PATH := "res://entities/guard.gd"
const SpawnMetadataScript = preload("res://core/events/spawn_metadata.gd")
const NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind
const ANKH_SCRIPT_PATH := "res://core/schemas/ankh.gd"  # runtime load (class_name Ankh)

## Placeable stations: the FUNCTIONAL furnishings whose provides_function
## is the station law. One door, mirroring NPCData.get_crafting_station:
## "blacksmith" = the smithy UI (repair), "crafting_forge"/
## "crafting_workbench"/"crafting_alchemy" = RecipeData.Station ids.
## A placed station crafts through the SAME CraftingService.craft gate
## as an NPC's bench -- the world place is a station host, never a
## second gate.
signal plot_purchased(player_id: String, plot_id: String, price: int)
signal object_placed(player_id: String, plot_id: String, object_type: String, object_id: String)
signal object_removed(player_id: String, plot_id: String, object_type: String, object_id: String)
signal house_built(player_id: String, plot_id: String, house_id: String)
## Round 108: an upkeep period was paid on a deed, and a non-owner visited a plot.
signal upkeep_paid(player_id: String, plot_id: String, amount: int)
signal plot_visited(plot_id: String, visitor_id: String)

const DATA_ID := "housing_balance"
var _balance_cache: HousingBalanceData = null

## Resolve the housing record through DataService. The service owns the
## gates; the record owns the gold costs and default choices.
func _balance_data() -> HousingBalanceData:
	if _balance_cache != null and _balance_cache.is_valid():
		return _balance_cache
	var ds = _svc("DataService")
	if ds == null or not ds.has_method("get_housing_balance"):
		return null
	_balance_cache = ds.get_housing_balance()
	if _balance_cache == null or not _balance_cache.is_valid():
		GameLog.warn("HousingService: balance record %s is missing or invalid" % DATA_ID)
		return null
	return _balance_cache

func get_default_plot_price() -> int:
	var balance := _balance_data()
	return balance.default_plot_price if balance != null else -1

func get_house_guard_cost() -> int:
	var balance := _balance_data()
	return balance.house_guard_cost if balance != null else -1

func get_personal_ankh_cost() -> int:
	var balance := _balance_data()
	return balance.personal_ankh_cost if balance != null else -1

func get_default_house_id() -> String:
	var balance := _balance_data()
	return balance.default_house_id if balance != null else ""

var _plots: Dictionary = {}        # plot_id -> Dictionary
var _test_overrides: Dictionary = {}  # service name -> node (test seams)
## plot_id -> {owner_id, bought_at, price, zone_id}. The persisted deed book;
## `_plots[plot_id].owner_id` is stamped FROM it, so one read serves both.
var _owned: Dictionary = {}
## The catalog was read (or refused) once; a second read cannot change it.
var _catalog_read: bool = false
var _catalog_problems: Array = []
## plot_id -> [{visitor_id, visitor_name, at}] (the persisted visitor list).
var _visitors: Dictionary = {}
## Test seam: a non-negative value pins `_now()` (Unix seconds).
var _test_now: int = -1

## The function -> RecipeData.Station map (the placed-station arm of
## the station law; NPCData.get_crafting_station is the NPC arm).
const STATION_FUNCTIONS: Dictionary = {
	"crafting_forge": 1,
	"crafting_workbench": 2,
	"crafting_alchemy": 3,
}

func _ready() -> void:
	_load_owned()
	_load_visitors()
	_ensure_catalog()
	GameLog.info("HousingService ready (%d plots, %d owned)" % [_plots.size(), _owned.size()])

## ------------------------------------------------------------------
## SERVICE RESOLUTION (lazy; test seams)
## ------------------------------------------------------------------

func _svc(service_name: String):
	if _test_overrides.has(service_name):
		return _test_overrides[service_name]
	return get_node_or_null(NodePath("/root/" + service_name))

## Test seam: force a service dependency to a stub.
func set_service_override(service_name: String, node) -> void:
	_test_overrides[service_name] = node

## Test seam: wipe all runtime state.
func clear_test_state() -> void:
	_plots.clear()
	_owned.clear()
	_visitors.clear()
	_test_overrides.clear()
	_catalog_read = false
	_catalog_problems = []
	_test_now = -1


## The housing clock in Unix seconds; `set_test_now` pins it for a receipt.
func _now() -> int:
	if _test_now >= 0:
		return _test_now
	return int(Time.get_unix_time_from_system())


## Test seam: pin the housing clock to `unix_now` seconds.
func set_test_now(unix_now: int) -> void:
	_test_now = unix_now


## Test seam: move the pinned clock forward `seconds`.
func advance_test_clock(seconds: int) -> void:
	if _test_now < 0:
		_test_now = int(Time.get_unix_time_from_system())
	_test_now += seconds

## ------------------------------------------------------------------
## PLOTS
## ------------------------------------------------------------------

## Register a purchasable plot. Call from scene/world builders.
## access is a PlacementAccess (defaults to personal-on-purchase).
##
## A plot registered by a SCENE (`authored: false`) is a ring sold at the ring
## itself -- `/buyplot` standing on it. It carries no authored display name and
## no authored price, so the browser pane (`housing_ui.gd`) lists only the
## CATALOG plots: round 104, a live 800x450 frame showed the pane's first row as
## `plot_haven_1` in a 50000-gold default beside three named and priced plots,
## which reads as a bug to a player. The flag is what lets the pane tell the two
## kinds apart without guessing from the id.
func register_plot(plot_id: String, zone_id: String, center: Vector3, radius: float = 12.0, price: int = -1, display_name: String = "") -> Dictionary:
	var resolved_price := price
	if resolved_price < 0:
		resolved_price = get_default_plot_price()
	if resolved_price < 0:
		GameLog.warn("HousingService: plot price unavailable; refusing to register %s" % plot_id)
		return {}
	var plot := {
		"id": plot_id,
		"zone_id": zone_id,
		"center": center,
		"radius": radius,
		"price": resolved_price,
		"owner_id": "",
		"guard_id": "",
		"ankh_id": "",
		"authored": false,
		"display_name": display_name,
		"upkeep_gold": 0,
	}
	_plots[plot_id] = plot
	return plot

## Test seam: register a plot already owned by a player (skips cost).
func register_test_plot(plot_id: String, zone_id: String, owner_id: String, center: Vector3 = Vector3.ZERO, radius: float = 12.0) -> Dictionary:
	var plot := register_plot(plot_id, zone_id, center, radius, 0)
	plot["owner_id"] = owner_id
	return plot

func get_plot(plot_id: String) -> Dictionary:
	_ensure_catalog()
	return _plots.get(plot_id, {})

func get_plots() -> Dictionary:
	_ensure_catalog()
	return _plots

## The plots the DATA authored. The pane's list is this read, so a scene's own
## ring can never appear beside them as a nameless default-priced row.
func authored_plots() -> Dictionary:
	_ensure_catalog()
	var out: Dictionary = {}
	for plot_id in _plots:
		if bool(_plots[plot_id].get("authored", false)):
			out[plot_id] = _plots[plot_id]
	return out

func world_plot_count() -> int:
	_ensure_catalog()
	return _plots.size() - authored_plots().size()

## The words for one refused deed, so a panel can state a refusal BEFORE a press
## (a Buy button that looks live on a purse that cannot pay is a lie).
func refusal_words(code: String) -> String:
	return str(PURCHASE_WORDS.get(code, "The deed cannot be sold."))

func get_plots_for_player(player_id: String) -> Array:
	_ensure_catalog()
	var owned: Array = []
	for plot_id in _plots:
		if str(_plots[plot_id]["owner_id"]) == player_id:
			owned.append(_plots[plot_id])
	return owned

## Nearest plot whose radius contains the position. owned_filter:
## "" = any, "owned" = owned plots only, "unowned" = purchasable only.
func get_nearest_plot(pos: Vector3, owned_filter: String = "") -> Dictionary:
	var best: Dictionary = {}
	var best_dist := INF
	for plot_id in _plots:
		var plot: Dictionary = _plots[plot_id]
		if owned_filter == "owned" and str(plot["owner_id"]) == "":
			continue
		if owned_filter == "unowned" and str(plot["owner_id"]) != "":
			continue
		var center: Vector3 = plot["center"]
		var dist := center.distance_to(pos)
		if dist <= float(plot["radius"]) and dist < best_dist:
			best_dist = dist
			best = plot
	return best

## ------------------------------------------------------------------
## PURCHASE
## ------------------------------------------------------------------

## Try to buy the plot for the player. Deducts gold via the duck-typed
## `gold` property (the player body and PlayerManager both carry it).
func purchase_plot(player, plot_id: String) -> Dictionary:
	if player == null or not ("entity_id" in player):
		return {"ok": false, "reason": "invalid_player"}
	var pid := str(player.entity_id)
	var plot: Dictionary = _plots.get(plot_id, {})
	if plot.is_empty():
		return {"ok": false, "reason": "unknown_plot"}
	if str(plot["owner_id"]) != "":
		return {"ok": false, "reason": "already_owned"}
	if not get_plots_for_player(pid).is_empty():
		return {"ok": false, "reason": "already_owns_plot"}
	var price := int(plot["price"])
	if not _spend_gold(player, price):
		return {"ok": false, "reason": "insufficient_gold"}
	plot["owner_id"] = pid
	# Ownership scope follows the deed: personal by default (owner +
	# any explicit allow list already on the plot's access).
	if plot.has("access") and plot["access"] != null:
		plot["access"].owner_id = pid
	# The DEED is written and persisted here, so a purchase made through any
	# door (chat verb, panel, a scene's own call) survives a restart.
	_write_deed(plot_id, pid, price, str(plot.get("zone_id", "")), int(plot.get("upkeep_gold", 0)))
	_save_owned()
	plot_purchased.emit(pid, plot_id, price)
	GameLog.info("HousingService: %s purchased plot %s for %d gold" % [pid, plot_id, price])
	return {"ok": true, "plot": plot}

## ------------------------------------------------------------------
## PLACEMENT (guards + ankhs share the same validation)
## ------------------------------------------------------------------

## Shared validation. Returns "" when allowed, else a denial reason.
func _validate_placement(player, plot_id: String, cost: int, kind: String) -> String:
	if player == null or not ("entity_id" in player):
		return "invalid_player"
	var plot: Dictionary = _plots.get(plot_id, {})
	if plot.is_empty():
		return "unknown_plot"
	if str(plot["owner_id"]) != str(player.entity_id):
		return "not_owner"
	var existing := "guard_id" if kind == "guard" else "ankh_id"
	if str(plot[existing]) != "":
		return "already_placed"
	if not _spend_gold(player, cost):
		return "insufficient_gold"
	return ""

## Place a PERSONAL house guard on an owned plot. The 250k dream.
## The guard is owned by the buyer, friendly to the buyer, hostile
## (TRESPASS + ATTACKED) to everyone else near the plot.
func place_house_guard(player, plot_id: String, guard_name: String = "House Guard"):
	var cost := get_house_guard_cost()
	if cost < 0:
		GameLog.warn("HousingService: guard price unavailable")
		return null
	var reason := _validate_placement(player, plot_id, cost, "guard")
	if reason != "":
		return null
	var pid := str(player.entity_id)
	var plot: Dictionary = _plots[plot_id]

	var data: GuardData = GuardDataScript.house_guard(
		"house_guard_%s_%d" % [pid, Time.get_ticks_msec()],
		guard_name, pid, [pid])
	data.access = PlacementAccessScript.personal(pid)
	data.post_position = plot["center"]

	var guard_script: Script = load(GUARD_SCRIPT_PATH)
	if guard_script == null:
		return null
	var guard = guard_script.new()
	guard.entity_id = data.id
	guard.display_name = guard_name
	guard.guard_data = data
	guard.attach_guard_ai(data)
	if "level" in guard:
		guard.level = data.level
	if _spawn_at(guard, plot):
		plot["guard_id"] = data.id
		_register_with_entity_service(guard, plot["zone_id"])
		object_placed.emit(pid, plot_id, "guard", data.id)
		GameLog.info("HousingService: %s placed house guard on plot %s" % [pid, plot_id])
		return guard
	guard.queue_free()
	return null

## Place a PERSONAL ankh on an owned plot (private respawn point).
## Bind access is stamped with the same PlacementAccess scope, so the
## ankh is usable by the owner (and allowed ids) only.
func place_personal_ankh(player, plot_id: String):
	var cost := get_personal_ankh_cost()
	if cost < 0:
		GameLog.warn("HousingService: personal ankh price unavailable")
		return null
	var reason := _validate_placement(player, plot_id, cost, "ankh")
	if reason != "":
		return null
	var pid := str(player.entity_id)
	var plot: Dictionary = _plots[plot_id]

	var ankh_script = load(ANKH_SCRIPT_PATH)
	var ankh = ankh_script.new()
	var ankh_id := "ankh_plot_%s_%d" % [pid, Time.get_ticks_msec()]
	ankh.ankh_id = ankh_id
	ankh.display_name = "Personal Ankh"
	ankh.description = "A private resurrection ankh bound to your plot."
	ankh.zone_id = str(plot["zone_id"])
	ankh.ankh_type = ankh.AnkhType.PERSONAL
	ankh.access = PlacementAccessScript.personal(pid)
	ankh.position = plot["center"]

	if _spawn_at(ankh, plot):
		plot["ankh_id"] = ankh_id
		object_placed.emit(pid, plot_id, "ankh", ankh_id)
		GameLog.info("HousingService: %s placed personal ankh on plot %s" % [pid, plot_id])
		return ankh
	ankh.queue_free()
	return null

## Place a CRAFT/BUILD station (anvil, forge, workbench, cauldron) on
## an owned plot. furnishing_id is a FUNCTIONAL FurnishingData id from
## data/furnishings/. Two station kinds exist:
##   "blacksmith"          -> the repair station (opens BlacksmithUI)
##   "crafting_*"          -> a RecipeData.Station (opens WorkbenchUI
##                            at STATION_FUNCTIONS[function])
## The item is CONSUMED from the crafter's purse (a thing you placed is
## a thing you no longer carry), records the placed object on the plot
## under stations[function], and the interaction law lives in the data
## (is_interactable + interaction_type). Access is STAMPED with the
## plot's PlacementAccess like every other placed object.
func place_station(player, plot_id: String, furnishing_id: String) -> Dictionary:
	if player == null or not ("entity_id" in player):
		return {"ok": false, "reason": "invalid_player"}
	var pid := str(player.entity_id)
	var plot: Dictionary = _plots.get(plot_id, {})
	if plot.is_empty():
		return {"ok": false, "reason": "unknown_plot"}
	if str(plot["owner_id"]) != pid:
		return {"ok": false, "reason": "not_owner"}
	var ds = _svc("DataService")
	# The station law reads the ITEM catalog: placeable furnishings are
	# Item-scripted .tres (merged into _items by load_furnishings), and
	# get_item is the one door that resolves them (get_furnishing's pure
	# FurnishingData registry never carries these).
	var furnishing = ds.get_item(furnishing_id) if ds != null and ds.has_method("get_item") else null
	if furnishing == null or not bool(furnishing.get("is_placeable")):
		return {"ok": false, "reason": "unknown_furnishing"}
	var function := str(furnishing.get("provides_function"))
	if function != "blacksmith" and not STATION_FUNCTIONS.has(function):
		return {"ok": false, "reason": "not_a_station"}
	if not plot.has("stations") or plot["stations"] == null:
		plot["stations"] = {}
	var stations: Dictionary = plot["stations"]
	if stations.has(function):
		return {"ok": false, "reason": "station_slot_taken"}
	# The citizen's purse pays IN GOODS, not gold: consume ONE furnishing
	# item from the bag (all-or-nothing; duplicates never eat).
	var inv_svc = _svc("InventoryService")
	var bag = inv_svc.get_inventory(pid) if inv_svc != null and inv_svc.has_method("get_inventory") else null
	if bag == null or not bag.has_method("remove_item_by_id"):
		return {"ok": false, "reason": "no_inventory"}
	if not bag.remove_item_by_id(furnishing_id, 1):
		return {"ok": false, "reason": "item_not_in_bag"}

	# Place a visual anchor node at the plot (the station's world
	# body). Geometry is a plain pedestal box; the craft/repair UI
	# opens from the player's interaction with THIS node.
	var station_node := _build_station_node(furnishing_id, function, stations.size())
	if not _spawn_at(station_node, plot):
		station_node.queue_free()
		# Refund: the purse never loses the thing.
		var refund_item = ds.get_item(furnishing_id) if ds != null and ds.has_method("get_item") else null
		if refund_item != null and bag.has_method("add_item"):
			bag.add_item(refund_item, 1)
		return {"ok": false, "reason": "spawn_failed"}
	stations[function] = {
		"furnishing_id": furnishing_id,
		"node_id": station_node.name,
	}
	if plot.has("access") and plot["access"] != null:
		station_node.set_meta("placement_access", plot["access"])
	object_placed.emit(pid, plot_id, "station", furnishing_id)
	GameLog.info("HousingService: %s placed %s (%s) on plot %s" % [pid, furnishing_id, function, plot_id])
	return {"ok": true, "station": stations[function], "function": function}

## The station law read for a PLOT: which stations have been placed
## there ({function: true}), so interaction resolution answers
## "can this plot host a craft menu" through data truth, not position
## heuristics. "blacksmith" included -- the repair station is a station.
func get_plot_stations(plot_id: String) -> Dictionary:
	var out := {}
	for function in _plots.get(plot_id, {}).get("stations", {}):
		out[str(function)] = true
	return out

## Remove a placed station from YOUR plot: frees the node, clears the
## slot, and REFUNDS the furnishing item to the bag (a placed thing is
## yours to take back -- unlike the guard, who was paid in gold).
func remove_station(player, plot_id: String, function: String) -> Dictionary:
	if player == null or not ("entity_id" in player):
		return {"ok": false, "reason": "invalid_player"}
	var pid := str(player.entity_id)
	var plot: Dictionary = _plots.get(plot_id, {})
	if plot.is_empty():
		return {"ok": false, "reason": "unknown_plot"}
	if str(plot["owner_id"]) != pid:
		return {"ok": false, "reason": "not_owner"}
	var stations: Dictionary = plot.get("stations", {})
	if not stations.has(function):
		return {"ok": false, "reason": "not_placed"}
	var entry: Dictionary = stations[function]
	var node_id := str(entry.get("node_id", ""))
	var parent: Node = get_tree().current_scene if is_inside_tree() else null
	if parent != null:
		var node = parent.get_node_or_null(node_id)
		if node != null and is_instance_valid(node):
			node.queue_free()
	stations.erase(function)
	# Refund the furnishing item (placed from the PURSE in Item shape,
	# so it returns in Item shape through get_item).
	var ds = _svc("DataService")
	var inv_svc2 = _svc("InventoryService")
	var bag2 = inv_svc2.get_inventory(pid) if inv_svc2 != null and inv_svc2.has_method("get_inventory") else null
	var furnishing_id := str(entry.get("furnishing_id", ""))
	var as_item = ds.get_item(furnishing_id) if ds != null and ds.has_method("get_item") else null
	if bag2 != null and as_item != null and bag2.has_method("add_item"):
		bag2.add_item(as_item, 1)
	object_removed.emit(pid, plot_id, "station", furnishing_id)
	GameLog.info("HousingService: %s removed station %s from plot %s" % [pid, function, plot_id])
	return {"ok": true}

## The placed station's world node: a simple pedestal; visuals upgrade
## later, the INTERACTION is what's load-bearing (the node is what
## interaction resolution targets). Joins the "placed_stations" group
## so the E-key chain resolves it; named deterministically so
## remove_station can find it after a save/reload. Each extra station
## offsets 1.5 m on X from the plot center so two stations in one hall
## never coincide (the nearest-node law would tie) and never overlap.
func _build_station_node(furnishing_id: String, function: String, slot_index: int = 0) -> StaticBody3D:
	var node := StaticBody3D.new()
	node.name = "station_%s_%d" % [function, Time.get_ticks_msec()]
	node.set_meta("furnishing_id", furnishing_id)
	node.set_meta("provides_function", function)
	node.add_to_group("placed_stations")
	node.position = Vector3(float(slot_index) * 1.5, 0, 0)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.0, 1.0, 1.0)
	shape.shape = box
	node.add_child(shape)
	var mesh := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = Vector3(1.0, 1.0, 1.0)
	var mat := StandardMaterial3D.new()
	# Forge/anvil get smithy charcoal; the rest get carpenter oak.
	mat.albedo_color = Color(0.25, 0.22, 0.2) if function == "blacksmith" or function == "crafting_forge" else Color(0.55, 0.38, 0.22)
	box_mesh.material = mat
	mesh.mesh = box_mesh
	node.add_child(mesh)
	return node


## The E-key resolve: the nearest placed station within interaction
## radius of the player (the node's own item data carries the radius
## law; default 1.5 m matches every .tres). Returns {ok, node,
## function, furnishing_id, interaction_type} or {ok: false} -- the ONE
## resolving door for `_use_nearby_station` in the player body, so
## the walk-up-and-press law never re-derives from position guesses
## or a second meta read.
func resolve_nearby_station(player, max_radius: float = -1.0) -> Dictionary:
	if player == null or not ("global_position" in player):
		return {"ok": false}
	var origin: Vector3 = player.global_position
	var best: Node = null
	var best_dist := INF
	for node in get_tree().get_nodes_in_group("placed_stations"):
		if not is_instance_valid(node) or not (node is Node3D):
			continue
		# Radius law from the node's own furnishing data (the .tres truth).
		var furnishing_id := str(node.get_meta("furnishing_id", ""))
		var ds = _svc("DataService")
		var item = ds.get_item(furnishing_id) if ds != null and ds.has_method("get_item") else null
		var radius := 1.5
		if item != null:
			# Typed Item: one-arg Object.get + null-coalesce (the
			# established law; the two-arg Variant form throws here).
			var r_raw = item.get("interaction_radius")
			if r_raw != null and float(r_raw) > 0.0:
				radius = float(r_raw)
		if max_radius > 0.0:
			radius = minf(radius, max_radius)
		var dist: float = (node as Node3D).global_position.distance_to(origin)
		if dist <= radius and dist < best_dist:
			best_dist = dist
			best = node
	if best == null:
		return {"ok": false}
	return {
		"ok": true,
		"node": best,
		"function": str(best.get_meta("provides_function", "")),
		"furnishing_id": str(best.get_meta("furnishing_id", "")),
		"interaction_type": "craft",  # refined below by the caller if needed
	}

## Shared spawn: parent to the scene (or root in script mode), put the
## object at the plot center.
func _spawn_at(node: Node3D, plot: Dictionary) -> bool:
	var tree := get_tree() if is_inside_tree() else null
	if tree == null:
		return false
	var parent: Node = tree.current_scene
	if parent == null:
		parent = tree.root
	parent.add_child(node)
	# ADD the node's own local offset (stations slot 1.5 m apart on X;
	# a bare overwrite used to stack every station on the same tile,
	# which tied the nearest-node law). The offset was composed by the
	# builder; here it lands relative to the plot center.
	node.position = plot["center"] + node.position
	return true

func _register_with_entity_service(entity, zone_id: String) -> void:
	var es = _svc("EntityService")
	if es == null or not es.has_method("register_entity"):
		return
	var metadata = SpawnMetadataScript.enemy(
		entity.display_name, zone_id, entity.global_position, entity.level)
	es.register_entity(entity, metadata)

## ------------------------------------------------------------------
## GOLD (duck-typed: the player body + test stubs)
## ------------------------------------------------------------------

func _spend_gold(player, amount: int) -> bool:
	if player == null or amount < 0:
		return false
	if not ("gold" in player):
		return false
	if int(player.gold) < amount:
		return false
	player.gold = int(player.gold) - amount
	if "gold_changed" in player and player.gold_changed is Signal:
		player.gold_changed.emit(player.gold)
	return true

## ------------------------------------------------------------------
## THE PLOT CATALOG (data) AND THE DEED (one persisted record)
## ------------------------------------------------------------------

## The words a player reads for every refused deed. One table, so the panel and
## the chat verb cannot say two different things (the house shape: a code for
## machines, a sentence for the player).
const PURCHASE_WORDS: Dictionary = {
	"invalid_player": "Only a body standing in the world can hold a deed.",
	"unknown_plot": "No plot is for sale under that name.",
	"already_yours": "You already hold this deed.",
	"already_owned": "This plot already belongs to someone else.",
	"already_owns_plot": "You already hold a deed. One plot to a name.",
	"insufficient_gold": "You cannot afford this deed.",
	"catalog_invalid": "The housing catalog cannot be read, so no deed can be sold.",
}


## Read the catalog ONCE and register every authored plot. A malformed or
## missing record registers NOTHING and names why: there is no plot in code.
func _ensure_catalog() -> void:
	if _catalog_read:
		return
	_catalog_read = true
	var ds = _svc("DataService")
	var catalog = ds.get_housing_catalog() if ds != null and ds.has_method("get_housing_catalog") else null
	if catalog == null:
		_catalog_problems = ["no housing catalog record"]
		GameLog.warn("HousingService: no plot catalog; nothing is for sale")
		return
	_catalog_problems = catalog.problems()
	if not _catalog_problems.is_empty():
		for problem in _catalog_problems:
			GameLog.warn("HousingService: catalog: " + str(problem))
		return
	for row in catalog.plots:
		_register_catalog_plot(row)
	GameLog.info("HousingService: catalog read, %d plots for sale" % _plots.size())


func _register_catalog_plot(row: Dictionary) -> void:
	var plot_id := str(row.get("id", ""))
	var seat := seat_dir_for(float(row.get("bearing_deg", 0.0)),
		float(row.get("reach_rad", 0.0)))
	var plot := {
		"id": plot_id,
		"zone_id": str(row.get("zone_id", "")),
		"authored": true,
		"center": seat * SEAT_PLANET_RADIUS,
		"seat_dir": seat,
		"radius": PLOT_RADIUS_M,
		"price": int(row.get("price", -1)),
		"upkeep_gold": int(row.get("upkeep_gold", 0)),
		"display_name": str(row.get("display_name", plot_id)),
		"description": str(row.get("description", "")),
		"owner_id": "",
		"guard_id": "",
		"ankh_id": "",
	}
	# A deed bought before this process started is stamped on at registration,
	# so `get_nearest_plot(pos, "owned")` and the panel read one truth.
	var deed: Dictionary = _owned.get(plot_id, {})
	if not deed.is_empty():
		plot["owner_id"] = str(deed.get("owner_id", ""))
	_plots[plot_id] = plot


## The seat for one authored plot: a direction on the BOOT frame, computed with
## the same frame the village props use (`TerrainGen.SPAWN_CENTER` is the one
## owner of the spawn centre; east and north are its cross products -- the same
## two lines village_props.gd runs, and the alternative was a second centre).
static func seat_dir_for(bearing_deg: float, reach_rad: float) -> Vector3:
	var spawn: Vector3 = TerrainGen.SPAWN_CENTER
	var east: Vector3 = Vector3(0, 1, 0).cross(spawn).normalized()
	var north: Vector3 = spawn.cross(east).normalized()
	var bearing: float = deg_to_rad(bearing_deg)
	return (spawn + east * (reach_rad * cos(bearing)) \
		+ north * (reach_rad * sin(bearing))).normalized()


## Buy an authored plot. THE one purchase door: the panel and the chat verb both
## come through here, so the gates, the price, the deed and the persistence can
## never drift apart. Returns {ok, sentence, ...} -- never a bare bool.
func buy_plot(player, plot_id: String) -> Dictionary:
	if player == null or not ("entity_id" in player):
		return _refusal("invalid_player", "")
	_ensure_catalog()
	var plot: Dictionary = _plots.get(plot_id, {})
	if plot.is_empty():
		return _refusal("unknown_plot", plot_id)
	var pid := str(player.entity_id)
	var owner := str(plot.get("owner_id", ""))
	if owner == pid:
		return _refusal("already_yours", plot_id)
	if owner != "":
		return _refusal("already_owned", plot_id)
	if not get_plots_for_player(pid).is_empty():
		return _refusal("already_owns_plot", plot_id)
	var price := int(plot.get("price", -1))
	if price < 0:
		return _refusal("catalog_invalid", plot_id)
	if not _spend_gold(player, price):
		return _refusal("insufficient_gold", plot_id)
	plot["owner_id"] = pid
	_write_deed(plot_id, pid, price, str(plot.get("zone_id", "")), int(plot.get("upkeep_gold", 0)))
	_save_owned()
	plot_purchased.emit(pid, plot_id, price)
	var plot_name := str(plot.get("display_name", plot_id))
	GameLog.info("HousingService: %s bought %s for %d gold" % [pid, plot_id, price])
	return {
		"ok": true,
		"reason": "",
		"sentence": "%s is yours for %d gold." % [plot_name, price],
		"plot_id": plot_id,
		"price": price,
		"plot": plot,
	}


func _refusal(code: String, plot_id: String) -> Dictionary:
	var sentence := str(PURCHASE_WORDS.get(code, "The deed cannot be sold."))
	if plot_id != "":
		sentence = "%s (%s)" % [sentence, plot_id]
	return {"ok": false, "reason": code, "sentence": sentence, "plot_id": plot_id}


## The persisted deed for one plot, {} when unowned.
func owned_record(plot_id: String) -> Dictionary:
	return _owned.get(plot_id, {}).duplicate(true)


## Every deed one player holds (persisted form).
func owned_by(player_id: String) -> Array:
	var out: Array = []
	for plot_id in _owned:
		var deed: Dictionary = _owned[plot_id]
		if str(deed.get("owner_id", "")) == player_id:
			out.append(deed)
	return out


## The faults the catalog had, so a boot log or a gate can print them.
func catalog_problems() -> Array:
	_ensure_catalog()
	return _catalog_problems.duplicate()


func _write_deed(plot_id: String, owner_id: String, price: int, zone_id: String, upkeep_gold: int = 0) -> void:
	var period: int = _upkeep_period_sec() if upkeep_gold > 0 else 0
	var bought_at: int = _now()
	_owned[plot_id] = {
		"plot_id": plot_id,
		"owner_id": owner_id,
		"price": price,
		"zone_id": zone_id,
		"bought_at": bought_at,
		# Round 108: the upkeep window the purchase paid for. 0 = no upkeep.
		"upkeep_paid_until": (bought_at + period) if period > 0 else 0,
	}


## ------------------------------------------------------------------
## UPKEEP (round 108): one gold period per deed, read on the housing clock
## ------------------------------------------------------------------

## How many seconds ONE upkeep payment covers (0 when the balance is missing).
func _upkeep_period_sec() -> int:
	var balance := _balance_data()
	if balance == null:
		return 0
	return int(balance.upkeep_period_hours) * 3600


## The Unix time the deed's upkeep is paid through (0 = no upkeep on this plot).
func upkeep_paid_until(plot_id: String) -> int:
	var deed: Dictionary = _owned.get(plot_id, {})
	if deed.is_empty():
		return 0
	var until := int(deed.get("upkeep_paid_until", 0))
	if until > 0:
		return until
	# A deed written before upkeep existed: its window starts at the purchase.
	var period := _upkeep_period_sec()
	return int(deed.get("bought_at", 0)) + period


## True when the plot carries a gold upkeep AND its paid window has passed.
func upkeep_due(plot_id: String) -> bool:
	_ensure_catalog()
	var plot: Dictionary = _plots.get(plot_id, {})
	if plot.is_empty() or str(_owned.get(plot_id, {}).get("owner_id", "")) == "":
		return false
	if int(plot.get("upkeep_gold", 0)) <= 0:
		return false
	if _upkeep_period_sec() <= 0:
		return false
	return _now() >= upkeep_paid_until(plot_id)


## Gold owed right now on a plot (0 when no upkeep is due); one period, no stacking.
func upkeep_owed(plot_id: String) -> int:
	if not upkeep_due(plot_id):
		return 0
	return int(_plots.get(plot_id, {}).get("upkeep_gold", 0))


## Pay one upkeep period on your own plot. Returns {ok, reason, message, amount}.
## Refusals name their cause: invalid_player, unknown_plot, not_owner, no_upkeep,
## no_balance, not_due, insufficient_gold.
func pay_upkeep(player, plot_id: String) -> Dictionary:
	if player == null or not ("entity_id" in player):
		return {"ok": false, "reason": "invalid_player",
			"message": "Only a body standing in the world can pay upkeep."}
	_ensure_catalog()
	var pid := str(player.entity_id)
	var plot: Dictionary = _plots.get(plot_id, {})
	if plot.is_empty():
		return {"ok": false, "reason": "unknown_plot", "message": "No plot is known under that name."}
	if str(plot.get("owner_id", "")) != pid:
		return {"ok": false, "reason": "not_owner", "message": "Only the deed holder can pay this upkeep."}
	var amount := int(plot.get("upkeep_gold", 0))
	if amount <= 0:
		return {"ok": false, "reason": "no_upkeep", "message": "This plot carries no upkeep."}
	var period := _upkeep_period_sec()
	if period <= 0:
		return {"ok": false, "reason": "no_balance",
			"message": "The upkeep clock is not set, so upkeep cannot be paid."}
	if not upkeep_due(plot_id):
		return {"ok": false, "reason": "not_due", "message": "Upkeep is already paid on this plot."}
	if not _spend_gold(player, amount):
		return {"ok": false, "reason": "insufficient_gold",
			"message": "You need %d gold to pay the upkeep." % amount}
	var deed: Dictionary = _owned.get(plot_id, {})
	var base_at: int = maxi(_now(), upkeep_paid_until(plot_id))
	deed["upkeep_paid_until"] = base_at + period
	_owned[plot_id] = deed
	_save_owned()
	upkeep_paid.emit(pid, plot_id, amount)
	GameLog.info("HousingService: %s paid %d gold upkeep on %s" % [pid, amount, plot_id])
	return {"ok": true, "reason": "", "amount": amount,
		"message": "Paid %d gold upkeep on %s; covered for %d h." % [
			amount, str(plot.get("display_name", plot_id)), int(period / 3600)]}


## ------------------------------------------------------------------
## VISITORS (round 108): a non-owner standing on an owned plot is noted
## ------------------------------------------------------------------

## Record a non-owner's visit to an owned plot (deduped per visitor, newest
## last, capped at MAX_VISITORS_PER_PLOT). Returns true when recorded.
func note_visitor(plot_id: String, visitor_id: String, visitor_name: String = "") -> bool:
	_ensure_catalog()
	var plot: Dictionary = _plots.get(plot_id, {})
	if plot.is_empty():
		return false
	var owner := str(plot.get("owner_id", ""))
	if owner == "" or visitor_id == "" or visitor_id == owner:
		return false
	var list: Array = _visitors.get(plot_id, [])
	var kept: Array = []
	for entry in list:
		if str(entry.get("visitor_id", "")) != visitor_id:
			kept.append(entry)
	var shown := visitor_name.strip_edges()
	if shown == "":
		shown = visitor_id
	kept.append({"visitor_id": visitor_id, "visitor_name": shown, "at": _now()})
	while kept.size() > MAX_VISITORS_PER_PLOT:
		kept.pop_front()
	_visitors[plot_id] = kept
	_save_visitors()
	plot_visited.emit(plot_id, visitor_id)
	return true


## The public visit door: a body standing on an owned plot makes itself known.
## Returns {ok, reason, message}.
func visit_plot(visitor, plot_id: String) -> Dictionary:
	if visitor == null or not ("entity_id" in visitor):
		return {"ok": false, "reason": "invalid_player",
			"message": "Only a body in the world can visit a plot."}
	_ensure_catalog()
	var plot: Dictionary = _plots.get(plot_id, {})
	if plot.is_empty():
		return {"ok": false, "reason": "unknown_plot", "message": "No plot is known under that name."}
	var owner := str(plot.get("owner_id", ""))
	if owner == "":
		return {"ok": false, "reason": "unowned", "message": "Nobody owns this plot yet."}
	var vid := str(visitor.entity_id)
	if owner == vid:
		return {"ok": false, "reason": "own_plot", "message": "This is your own plot."}
	var vname := str(visitor.display_name) if "display_name" in visitor else ""
	note_visitor(plot_id, vid, vname)
	return {"ok": true, "reason": "",
		"message": "Your visit to %s is noted." % str(plot.get("display_name", plot_id))}


## Visitors of a plot, newest first (copies).
func visitors_for(plot_id: String) -> Array:
	var list: Array = (_visitors.get(plot_id, []) as Array).duplicate(true)
	list.reverse()
	return list


func visitor_count(plot_id: String) -> int:
	return (_visitors.get(plot_id, []) as Array).size()


func _save_visitors() -> void:
	var store := DictStore.new()
	store.set_kv(VISITORS_KEY, _visitors)


func _load_visitors() -> void:
	_visitors.clear()
	var store := DictStore.new()
	var raw: Variant = store.get_kv(VISITORS_KEY)
	if not (raw is Dictionary):
		return
	for plot_id in (raw as Dictionary):
		var rows: Variant = (raw as Dictionary)[plot_id]
		if rows is Array:
			_visitors[str(plot_id)] = (rows as Array).duplicate(true)


## The deed book, through the store every other service rides.
func _save_owned() -> void:
	var store := DictStore.new()
	store.set_kv(OWNED_KEY, _owned)


func _load_owned() -> void:
	_owned.clear()
	var store := DictStore.new()
	var raw: Variant = store.get_kv(OWNED_KEY)
	if not (raw is Dictionary):
		return
	for plot_id in (raw as Dictionary):
		var deed: Variant = (raw as Dictionary)[plot_id]
		if not (deed is Dictionary):
			continue
		if str((deed as Dictionary).get("owner_id", "")) == "":
			continue
		_owned[str(plot_id)] = (deed as Dictionary).duplicate(true)


## ------------------------------------------------------------------
## CHAT COMMANDS (/buyplot /placeguard /placeankh /plotinfo)
## ------------------------------------------------------------------

func handle_housing_command(sender_id: String, command: String, args: Array) -> bool:
	var es = _svc("EntityService")
	var player = es.get_entity(sender_id) if es != null and es.has_method("get_entity") else null
	if player == null:
		return false
	var pos: Vector3 = player.global_position if "global_position" in player else Vector3.ZERO

	match command:
		"buyplot":
			var plot := get_nearest_plot(pos, "unowned")
			if plot.is_empty():
				_notify(sender_id, "No purchasable plot here.")
				return true
			var result := purchase_plot(player, str(plot["id"]))
			if result["ok"]:
				_notify(sender_id, "Plot %s purchased for %d gold." % [str(plot["id"]), int(plot["price"])])
			else:
				_notify(sender_id, "Purchase failed: %s." % str(result["reason"]))
			return true
		"placeguard":
			return _cmd_place(sender_id, player, pos, "guard", args)
		"placeankh":
			return _cmd_place(sender_id, player, pos, "ankh", args)
		"dismissguard":
			return _cmd_dismiss_guard(sender_id, player, pos)
		"buildhouse":
			return _cmd_build_house(sender_id, player, pos, args)
		"placestation":
			return _cmd_place_station(sender_id, player, pos, args)
		"removestation":
			return _cmd_remove_station(sender_id, player, pos)
		"payupkeep":
			return _cmd_pay_upkeep(sender_id, player, pos)
		"plotinfo":
			var plot := get_nearest_plot(pos, "")
			if plot.is_empty():
				_notify(sender_id, "No plot nearby.")
				return true
			var owner := str(plot["owner_id"])
			var plot_id_s := str(plot["id"])
			# A non-owner standing on an owned plot is a visitor (round 108).
			if owner != "" and owner != sender_id:
				var vname := str(player.display_name) if "display_name" in player else ""
				note_visitor(plot_id_s, sender_id, vname)
			var desc := "Plot %s: %s, price %d" % [
				plot_id_s,
				"owned by %s" % owner if owner != "" else "for sale",
				int(plot["price"])]
			if owner != "" and upkeep_due(plot_id_s):
				desc += " | upkeep due: %d gold (/payupkeep)" % upkeep_owed(plot_id_s)
			if owner != "" and visitor_count(plot_id_s) > 0:
				desc += " | visitors: %d" % visitor_count(plot_id_s)
			var stations: Dictionary = plot.get("stations", {})
			if not stations.is_empty():
				desc += " | stations: " + ", ".join(stations.keys())
			_notify(sender_id, desc)
			return true
		_:
			return false

## /payupkeep: pay one upkeep period on the plot you stand on. The housing
## panel's owned line points at this command while an upkeep is due.
func _cmd_pay_upkeep(sender_id: String, player, pos: Vector3) -> bool:
	var plot := get_nearest_plot(pos, "owned")
	if plot.is_empty() or str(plot["owner_id"]) != sender_id:
		_notify(sender_id, "You must stand on your own plot to pay upkeep.")
		return true
	var result := pay_upkeep(player, str(plot["id"]))
	_notify(sender_id, str(result.get("message", "")))
	return true

## /placestation <furnishing_id>: place a FUNCTIONAL furnishing (anvil,
## forge, workbench, cauldron) on YOUR plot. The item is consumed from
## the purse; the interaction then opens the craft/repair UI at that
## station (same gate as an NPC bench).
func _cmd_place_station(sender_id: String, player, pos: Vector3, args: Array) -> bool:
	var plot := get_nearest_plot(pos, "owned")
	if plot.is_empty() or str(plot["owner_id"]) != sender_id:
		_notify(sender_id, "You must stand on your own plot.")
		return true
	if args.is_empty() or str(args[0]).strip_edges().is_empty():
		_notify(sender_id, "Usage: placestation <furnishing_id>")
		return true
	var furnishing_id := str(args[0]).strip_edges()
	var result := place_station(player, str(plot["id"]), furnishing_id)
	if result.get("ok", false):
		_notify(sender_id, "%s placed. %s your hall now hosts it." % [furnishing_id, str(result.get("function", ""))])
	else:
		var why := str(result.get("reason", "failed"))
		var friendly: Dictionary = {
			"unknown_furnishing": "No such furnishing: %s" % furnishing_id,
			"not_a_station": "%s is not a functional station." % furnishing_id,
			"station_slot_taken": "This plot already hosts that kind of station.",
			"item_not_in_bag": "You are not carrying a %s." % furnishing_id,
		}
		_notify(sender_id, str(friendly.get(why, "Place failed: %s." % why)))
	return true

## /removestation <function>: take a placed station back (item
## refunded to the purse).
func _cmd_remove_station(sender_id: String, player, pos: Vector3) -> bool:
	var plot := get_nearest_plot(pos, "owned")
	if plot.is_empty() or str(plot["owner_id"]) != sender_id:
		_notify(sender_id, "You must stand on your own plot.")
		return true
	var stations: Dictionary = plot.get("stations", {})
	if stations.is_empty():
		_notify(sender_id, "You have no stations here.")
		return true
	# Without args, remove the first station (a plot tends to host one).
	var function := str(stations.keys()[0])
	var result := remove_station(player, str(plot["id"]), function)
	if result.get("ok", false):
		_notify(sender_id, "%s station taken back (item refunded)." % function)
	else:
		_notify(sender_id, "Remove failed: %s." % str(result.get("reason", "failed")))
	return true

func _cmd_place(sender_id: String, player, pos: Vector3, kind: String, args: Array) -> bool:
	var plot := get_nearest_plot(pos, "owned")
	if plot.is_empty() or str(plot["owner_id"]) != sender_id:
		_notify(sender_id, "You must stand on your own plot.")
		return true
	var placed = null
	if kind == "guard":
		var guard_name := str(args[0]) if not args.is_empty() else "House Guard"
		placed = place_house_guard(player, str(plot["id"]), guard_name)
	else:
		placed = place_personal_ankh(player, str(plot["id"]))
	if placed == null:
		_notify(sender_id, "Placement failed (not owner, already placed, or not enough gold).")
	return true

## Dismiss the house guard on YOUR plot: unregisters it from the
## EntityService, frees the node, clears the plot's guard slot. No
## refund (the guard was paid for; fair-weather employers eat the cost).
func _cmd_dismiss_guard(sender_id: String, player, pos: Vector3) -> bool:
	var plot := get_nearest_plot(pos, "owned")
	if plot.is_empty() or str(plot["owner_id"]) != sender_id:
		_notify(sender_id, "You must stand on your own plot.")
		return true
	var guard_id := str(plot.get("guard_id", ""))
	if guard_id == "":
		_notify(sender_id, "You have no house guard here.")
		return true
	var es = _svc("EntityService")
	var guard = null
	if es != null and es.has_method("get_entity"):
		guard = es.get_entity(guard_id)
	if guard == null or not is_instance_valid(guard):
		# Registry lost the node (scene reload): just clear the slot.
		plot["guard_id"] = ""
		_notify(sender_id, "Guard slot cleared.")
		return true
	if es != null and es.has_method("unregister_by_id"):
		es.unregister_by_id(guard_id, "dismissed")
	guard.queue_free()
	plot["guard_id"] = ""
	object_removed.emit(sender_id, str(plot["id"]), "guard", guard_id)
	_notify(sender_id, "House guard dismissed.")
	GameLog.info("HousingService: %s dismissed house guard %s on plot %s" % [sender_id, guard_id, str(plot["id"])])
	return true

## ------------------------------------------------------------------
## THE HOUSE ITSELF: a 3D structure you can walk into.
## ------------------------------------------------------------------

## Build a structure on the plot: floor, four walls with a doorway gap
## (front), and a gabled roof, all with StaticBody collision so the player
## physically enters and exists inside. Geometry, cost and colors come
## from the HouseData tier (data/houses/); the plot's house_id is stamped;
## one house per plot. An empty house_id resolves the record's default tier.
## An unknown tier is refused; there is no no-data fallback house.
func build_house(player, plot_id: String, house_id: String = "") -> Dictionary:
	if player == null or not ("entity_id" in player):
		return {"ok": false, "reason": "invalid_player"}
	var pid := str(player.entity_id)
	var plot: Dictionary = _plots.get(plot_id, {})
	if plot.is_empty():
		return {"ok": false, "reason": "unknown_plot"}
	if str(plot["owner_id"]) != pid:
		return {"ok": false, "reason": "not_owner"}
	if str(plot.get("house_id", "")) != "":
		return {"ok": false, "reason": "already_built"}
	# Round 108: an overdue upkeep blocks a new build until the deed is paid up.
	if upkeep_due(plot_id):
		return {"ok": false, "reason": "upkeep_due"}
	var tier := house_id.strip_edges()
	if tier.is_empty():
		tier = get_default_house_id()
	var house_data = _resolve_house_data(tier)
	if house_data == null:
		return {"ok": false, "reason": "unknown_house_tier"}
	var cost: int = int(house_data.cost)
	if not _spend_gold(player, cost):
		return {"ok": false, "reason": "insufficient_gold"}

	var house := _build_house_node(str(plot["id"]), plot["center"], house_data)
	if not _spawn_at(house, plot):
		house.queue_free()
		return {"ok": false, "reason": "spawn_failed"}
	plot["house_id"] = house.name
	plot["house_tier"] = tier
	house_built.emit(pid, plot_id, house.name)
	GameLog.info("HousingService: %s built %s on plot %s (%d gold)" % [pid, tier, plot_id, cost])
	return {"ok": true, "house_id": house.name, "tier": tier}


## The HouseData for a tier id, or null when DataService has no such house.
## Callers refuse the build; there is no built-in fallback tier.
func _resolve_house_data(house_id: String):
	var ds = _svc("DataService")
	if ds == null or not ds.has_method("get_house"):
		return null
	return ds.get_house(house_id)


## Construct the structure node from a HouseData tier. Geometry is
## parameterized by the tier's footprint / wall_height / door_width /
## roof_pitch; the cottage tier reproduces the original hand-tuned
## 6x6x3 numbers exactly.
func _build_house_node(house_id: String, center: Vector3, data: HouseData) -> StaticBody3D:
	var house := StaticBody3D.new()
	house.name = "house_%s" % house_id

	var w: float = float(data.footprint.x)
	var d: float = float(data.footprint.z)
	var floor_t: float = float(data.footprint.y)
	var wall_h: float = float(data.wall_height)
	var door_w: float = float(data.door_width)
	var pitch: float = float(data.roof_pitch)
	var wall_col: Color = data.wall_color
	var roof_col: Color = data.roof_color

	var wood := StandardMaterial3D.new()
	wood.albedo_color = wall_col

	var t: float = 0.2  # wall thickness
	var half_w := w / 2.0
	var half_d := d / 2.0
	var wall_mid_y := floor_t + wall_h / 2.0
	var front_piece_w := (w - door_w) / 2.0
	var door_top := floor_t + 2.0
	var lintel_top := floor_t + wall_h - t
	var lintel_h := lintel_top - door_top

	var parts: Array = [
		# [size, center-y from ground, material]
		[Vector3(w, floor_t, d), floor_t / 2.0, wood],           # floor
		[Vector3(w, wall_h, t), wall_mid_y, wood],               # back wall (-Z)
		[Vector3(t, wall_h, d), wall_mid_y, wood],               # left wall (-X)
		[Vector3(t, wall_h, d), wall_mid_y, wood],               # right wall (+X)
		[Vector3(front_piece_w, wall_h, t), wall_mid_y, wood],   # front left of door
		[Vector3(front_piece_w, wall_h, t), wall_mid_y, wood],   # front right of door
		[Vector3(door_w, lintel_h, t), door_top + lintel_h / 2.0, wood],  # door lintel
	]
	var offsets: Array = [
		Vector3(0, 0, 0),
		Vector3(0, 0, -(half_d - t / 2.0)),
		Vector3(-(half_w - t / 2.0), 0, 0),
		Vector3(half_w - t / 2.0, 0, 0),
		Vector3(-(door_w / 2.0 + front_piece_w / 2.0), 0, half_d - t / 2.0),
		Vector3(door_w / 2.0 + front_piece_w / 2.0, 0, half_d - t / 2.0),
		Vector3(0, 0, half_d - t / 2.0),
	]
	for i in parts.size():
		var size: Vector3 = parts[i][0]
		var piece := StaticBody3D.new()
		piece.name = "piece_%d" % i
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		piece.add_child(shape)
		var mesh := MeshInstance3D.new()
		var box_mesh := BoxMesh.new()
		box_mesh.size = size
		box_mesh.material = parts[i][2]
		mesh.mesh = box_mesh
		piece.add_child(mesh)
		house.add_child(piece)
		# Position: x/z from the layout, y = the piece's own center height.
		piece.position = Vector3(offsets[i].x, float(parts[i][1]), offsets[i].z)

	# Gabled roof: two slabs meeting at a ridge, no collision interior
	# issues since the player is below them.
	var roof_mat := StandardMaterial3D.new()
	roof_mat.albedo_color = roof_col
	var slab_w := half_w * 1.2
	var slab_d := d + 0.6
	for side in [-1.0, 1.0]:
		var slab := StaticBody3D.new()
		slab.name = "roof_%s" % ("neg" if side < 0 else "pos")
		var rshape := CollisionShape3D.new()
		var rbox := BoxShape3D.new()
		rbox.size = Vector3(slab_w, 0.15, slab_d)
		rshape.shape = rbox
		slab.add_child(rshape)
		var rmesh := MeshInstance3D.new()
		var rmesh_box := BoxMesh.new()
		rmesh_box.size = Vector3(slab_w, 0.15, slab_d)
		rmesh_box.material = roof_mat
		rmesh.mesh = rmesh_box
		slab.add_child(rmesh)
		slab.rotation = Vector3(0, 0, side * pitch)
		slab.position = Vector3(side * half_w * 0.51667, floor_t + wall_h + 0.65, 0)
		house.add_child(slab)
	return house


func _cmd_build_house(sender_id: String, player, pos: Vector3, args: Array = []) -> bool:
	var plot := get_nearest_plot(pos, "owned")
	if plot.is_empty() or str(plot["owner_id"]) != sender_id:
		_notify(sender_id, "You must stand on your own plot to build.")
		return true
	var tier := str(args[0]).strip_edges() if not args.is_empty() else get_default_house_id()
	var result := build_house(player, str(plot["id"]), tier)
	if result["ok"]:
		var hd = _resolve_house_data(tier)
		var label: String = str(hd.display_name) if hd != null else tier
		_notify(sender_id, "%s raised! Your home stands at last." % label)
	else:
		var why := str(result["reason"])
		if why == "already_built":
			_notify(sender_id, "You already have a house here.")
		elif why == "upkeep_due":
			_notify(sender_id, "Upkeep is due here. Pay it with /payupkeep first.")
		elif why == "insufficient_gold":
			var hd2 = _resolve_house_data(tier)
			var cost: int = int(hd2.cost) if hd2 != null else 0
			_notify(sender_id, "Not enough gold (%d needed)." % cost)
		else:
			_notify(sender_id, "Build failed: %s." % why)
	return true

## Player feedback. NotificationService may be absent in script mode.
func _notify(player_id: String, message: String) -> void:
	var ns = _svc("NotificationService")
	if ns != null and ns.has_method("notify"):
		ns.notify(NotifKind.AUTO_ACTION, message, "HousingService",
			"housing:%s:%s" % [player_id, message.hash()], {}, player_id)
	else:
		GameLog.info("HousingService [%s]: %s" % [player_id, message])
