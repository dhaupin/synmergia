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
const DressMerge = preload("res://core/world/dress_merge.gd")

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
## Round 109: the plot door, the interior and decorative furnishings.
signal house_entered(player_id: String, plot_id: String)
signal house_left(player_id: String, plot_id: String)
signal furnishing_placed(player_id: String, plot_id: String, index: int, furnishing_id: String)
signal furnishing_moved(player_id: String, plot_id: String, index: int)
signal furnishing_taken(player_id: String, plot_id: String, index: int, furnishing_id: String)

## Round 109 constants: the door node script, the house interior is its own
## planar space lifted off the plot, and the node groups the E chain reads.
const HOUSE_DOOR_SCRIPT_PATH := "res://entities/house_door.gd"
const HOUSE_DOOR_GROUP := "house_doors"
const INTERIOR_GROUP := "house_interiors"
const FURNISHING_GROUP := "placed_furnishings"
## The interior sits straight out along the plot's radial, this far from the
## plot centre: far enough to be its own space, close enough to stay inside
## the planet frame's numbers. Same lift for every plot, so it is deterministic.
const INTERIOR_LIFT_M: float = 400.0
## The clear floor margin kept between a furniture footprint and the wall.
const INTERIOR_WALL_MARGIN_M: float = 0.5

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
## Round 109 runtime state: live house nodes, interiors and furnishing nodes
## by plot, and which body stands inside which interior (player_id ->
## {plot_id, outside_pos}).
var _house_nodes: Dictionary = {}
var _interior_nodes: Dictionary = {}
var _furnishing_nodes: Dictionary = {}
var _inside: Dictionary = {}
## T104-SYN-5NR9H: the live placed objects this service owns (stations, guard,
## personal ankh), so a test reset frees them and a restart finds the live ones.
## plot_id -> {function: node} for stations, plot_id -> node for guard and ankh.
var _station_nodes: Dictionary = {}
var _guard_nodes: Dictionary = {}
var _ankh_nodes: Dictionary = {}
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
	# A house whose tier the deed remembers is rebuilt once the tree is up, so
	# the door, the interior and the stored layout survive a reload.
	call_deferred("_restore_built_plots")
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

## Test seam: wipe all runtime state and free every node this service built.
func clear_test_state() -> void:
	_release_built_nodes()
	_plots.clear()
	_owned.clear()
	_visitors.clear()
	_inside.clear()
	_test_overrides.clear()
	_catalog_read = false
	_catalog_problems = []
	_test_now = -1


## Free every house, interior and furnishing node this service spawned. A node
## already freed by the tree is skipped; the dictionaries clear either way.
func _release_built_nodes() -> void:
	for plot_id in _interior_nodes:
		var interior = _interior_nodes[plot_id]
		if interior != null and is_instance_valid(interior):
			interior.queue_free()
	for plot_id in _house_nodes:
		var house = _house_nodes[plot_id]
		if house != null and is_instance_valid(house):
			house.queue_free()
	for plot_id in _station_nodes:
		var by_fn: Dictionary = _station_nodes[plot_id]
		for fn in by_fn:
			var snode = by_fn[fn]
			if snode != null and is_instance_valid(snode):
				snode.queue_free()
	for plot_id in _guard_nodes:
		var gnode = _guard_nodes[plot_id]
		if gnode != null and is_instance_valid(gnode):
			gnode.queue_free()
	for plot_id in _ankh_nodes:
		var anode = _ankh_nodes[plot_id]
		if anode != null and is_instance_valid(anode):
			anode.queue_free()
	_house_nodes.clear()
	_interior_nodes.clear()
	_furnishing_nodes.clear()
	_station_nodes.clear()
	_guard_nodes.clear()
	_ankh_nodes.clear()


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
##
## `center` is in the WORLD frame (`player.global_position`): on a globe that
## is the world root's position plus the planet-relative surface point, and
## the world root's rebase shifts it (`shift_world_origin`).
## `facing` is the world-space direction the plot's front faces -- the house
## door and the station yard (+Z of the plot frame), projected onto the ground
## plane at the centre. Zero leaves the frame's default tangent.
func register_plot(plot_id: String, zone_id: String, center: Vector3, radius: float = 12.0, price: int = -1, display_name: String = "", facing: Vector3 = Vector3.ZERO) -> Dictionary:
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
		"facing": facing,
		"radius": radius,
		"price": resolved_price,
		"owner_id": "",
		"guard_id": "",
		"guard_name": "",
		"ankh_id": "",
		"authored": false,
		"display_name": display_name,
		"upkeep_gold": 0,
		"house_tier": "",
		"furnishings": [],
		"stations": {},
	}
	_plots[plot_id] = plot
	# A scene plot (the demo ring) is re-registered on every world boot: stamp
	# the persisted deed on it and rebuild its built state, the same as a
	# catalog plot. Without this a restart forgot a purchased demo plot.
	_apply_deed_to_plot(plot, plot_id)
	if _owned.has(plot_id) and is_inside_tree():
		call_deferred("_restore_plot", plot_id)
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
	var guard_id := "house_guard_%s_%d" % [pid, Time.get_ticks_msec()]
	var guard = _spawn_house_guard(plot, pid, guard_id, guard_name)
	if guard == null:
		return null
	plot["guard_id"] = guard_id
	plot["guard_name"] = guard_name
	_guard_nodes[plot_id] = guard
	_persist_layout(plot_id)
	object_placed.emit(pid, plot_id, "guard", guard_id)
	GameLog.info("HousingService: %s placed house guard on plot %s" % [pid, plot_id])
	return guard


## Build, seat and register one personal house guard for a plot. Used by
## place_house_guard and by the restart restore, so both paths create the same
## actor with a stable id and the owner's personal access scope.
func _spawn_house_guard(plot: Dictionary, owner_id: String, guard_id: String, guard_name: String):
	var data: GuardData = GuardDataScript.house_guard(guard_id, guard_name, owner_id, [owner_id])
	data.access = PlacementAccessScript.personal(owner_id)
	data.post_position = plot["center"]
	var guard_script: Script = load(GUARD_SCRIPT_PATH)
	if guard_script == null:
		return null
	var guard = guard_script.new()
	guard.name = guard_id
	guard.entity_id = data.id
	guard.display_name = guard_name
	guard.guard_data = data
	guard.attach_guard_ai(data)
	if "level" in guard:
		guard.level = data.level
	if _spawn_at(guard, plot):
		_register_with_entity_service(guard, str(plot.get("zone_id", "")))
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
	var ankh_id := "ankh_plot_%s_%d" % [pid, Time.get_ticks_msec()]
	var ankh = _spawn_personal_ankh(plot, pid, ankh_id)
	if ankh == null:
		return null
	plot["ankh_id"] = ankh_id
	_ankh_nodes[plot_id] = ankh
	_persist_layout(plot_id)
	object_placed.emit(pid, plot_id, "ankh", ankh_id)
	GameLog.info("HousingService: %s placed personal ankh on plot %s" % [pid, plot_id])
	return ankh


## Build and seat one personal ankh on a plot. Used by place_personal_ankh
## and by the restart restore. Node-local position is ZERO (the plot's centre
## is applied by `_spawn_at`); setting it to the world centre double-offset the
## ankh before T104-SYN-5NR9H.
func _spawn_personal_ankh(plot: Dictionary, owner_id: String, ankh_id: String):
	var ankh_script = load(ANKH_SCRIPT_PATH)
	if ankh_script == null:
		return null
	var ankh = ankh_script.new()
	ankh.name = ankh_id
	ankh.ankh_id = ankh_id
	ankh.display_name = "Personal Ankh"
	ankh.description = "A private resurrection ankh bound to your plot."
	ankh.zone_id = str(plot["zone_id"])
	ankh.ankh_type = ankh.AnkhType.PERSONAL
	ankh.access = PlacementAccessScript.personal(owner_id)
	ankh.position = Vector3.ZERO
	if _spawn_at(ankh, plot):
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

	# Seat the station in the plot's FRONT yard (flanking the door path, in
	# front of the house wall) instead of on the plot centre, where a built
	# house stands. One row per slot, so two stations never coincide.
	var slot := _free_station_slot(stations)
	var station_node := _build_station_node(furnishing_id, function, slot)
	station_node.position = _station_yard_seat(plot, slot)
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
		"slot": slot,
	}
	if plot.has("access") and plot["access"] != null:
		station_node.set_meta("placement_access", plot["access"])
	if not _station_nodes.has(plot_id):
		_station_nodes[plot_id] = {}
	_station_nodes[plot_id][function] = station_node
	_persist_layout(plot_id)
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
	var node: Node = _find_placed_node(node_id)
	if node != null:
		node.queue_free()
	stations.erase(function)
	if _station_nodes.has(plot_id):
		(_station_nodes[plot_id] as Dictionary).erase(function)
	# Refund the furnishing item (placed from the PURSE in Item shape,
	# so it returns in Item shape through get_item).
	var ds = _svc("DataService")
	var inv_svc2 = _svc("InventoryService")
	var bag2 = inv_svc2.get_inventory(pid) if inv_svc2 != null and inv_svc2.has_method("get_inventory") else null
	var furnishing_id := str(entry.get("furnishing_id", ""))
	var as_item = ds.get_item(furnishing_id) if ds != null and ds.has_method("get_item") else null
	if bag2 != null and as_item != null and bag2.has_method("add_item"):
		bag2.add_item(as_item, 1)
	_persist_layout(plot_id)
	object_removed.emit(pid, plot_id, "station", furnishing_id)
	GameLog.info("HousingService: %s removed station %s from plot %s" % [pid, function, plot_id])
	return {"ok": true}

## The station node. Joins the "placed_stations" group so the E-key chain
## resolves it; named deterministically so remove_station can find it after a
## save/reload. The BARE builder seats the node at `slot * 1.5 m` on X from
## the plot centre (the display-row law the probes read); `place_station`
## then overrides that with the station's seat in the plot's front yard
## (`_station_yard_seat`).
##
## VISUAL: when the furnishing's shipped ModelData prop resolves (the sculta
## GLB in data/models/props/), the station mounts it folded per material
## (DressMerge.merge_imported) and sizes its collision box from the folded
## mesh AABB, so the station is solid where it visually stands. No model
## resolves -> the old 1x1x1 placeholder box stays (same colour rule).
func _build_station_node(furnishing_id: String, function: String, slot_index: int = 0) -> StaticBody3D:
	var node := StaticBody3D.new()
	node.name = "station_%s_%d" % [function, Time.get_ticks_msec()]
	node.set_meta("furnishing_id", furnishing_id)
	node.set_meta("provides_function", function)
	node.add_to_group("placed_stations")
	node.position = Vector3(float(slot_index) * 1.5, 0, 0)
	var model_root := _mount_model(node, furnishing_id)
	if model_root != null:
		return _attach_station_collider(node, _mesh_aabb_under(node))
	_attach_station_collider(node, AABB(Vector3(-0.5, -0.5, -0.5), Vector3.ONE))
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


## The station's one BoxShape3D, sized from the model's own AABB (never
## thinner than 0.2 m a side; the placeholder passes its 1 m cube).
func _attach_station_collider(node: StaticBody3D, aabb: AABB) -> StaticBody3D:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(aabb.size.x, 0.2), maxf(aabb.size.y, 0.2), maxf(aabb.size.z, 0.2))
	shape.shape = box
	shape.position = aabb.get_center()
	node.add_child(shape)
	return node


## Plot-space X of each station slot in the front-yard row: slots 0 and 1
## right of the door path (nearest first), slots 2 and 3 left of it. The
## widest station (the 1.7 m workbench) clears a 1.6 m doorway at |x| = 1.8
## with 0.15 m to spare, and the four never overlap (closest gap 0.18 m).
const STATION_YARD_X: Array[float] = [1.8, 3.3, -1.8, -3.3]
## How far the row stands in front of the house's front wall (metres, +Z).
const STATION_YARD_Z: float = 1.5

## Plot-space seat of station `slot`: the front yard, `STATION_YARD_Z` metres
## in front of the house wall, flanking the door path. The built tier's
## footprint sizes the row; with no house built yet the default tier does.
## (+Z is the plot's front: the house door faces the plaza.)
func _station_yard_seat(plot: Dictionary, slot: int) -> Vector3:
	var half_d: float = 2.0
	var hdata = _resolve_house_data(str(plot.get("house_tier", "")))
	if hdata == null:
		hdata = _resolve_house_data(get_default_house_id())
	if hdata != null:
		half_d = float(hdata.footprint.z) / 2.0
	var idx: int = clampi(slot, 0, STATION_YARD_X.size() - 1)
	return Vector3(STATION_YARD_X[idx], 0.0, half_d + STATION_YARD_Z)


## Lowest free yard slot (0..3) for a new station: a removed station frees its
## seat for the next placement instead of doubling up on an occupied one.
func _free_station_slot(stations: Dictionary) -> int:
	var used: Array = []
	for fn in stations:
		var entry = stations[fn]
		if entry is Dictionary and entry.has("slot"):
			used.append(int(entry["slot"]))
	var slot: int = 0
	while used.has(slot):
		slot += 1
	return slot


## Re-seat every placed station after the plot's house tier changes: the yard
## row stands in front of the wall of the house that is actually built.
func _reseat_stations(plot: Dictionary) -> void:
	var stations: Dictionary = plot.get("stations", {})
	var idx: int = 0
	for fn in stations:
		var entry = stations[fn]
		if entry is Dictionary:
			var node: Node = _find_placed_node(str(entry.get("node_id", "")))
			if node is Node3D:
				var slot: int = int(entry.get("slot", idx))
				_seat_node(node as Node3D, plot, _station_yard_seat(plot, slot))
		idx += 1


## Mount a shipped ModelData GLB under `host`, folded per material into a
## child Node3D named "ModelRoot". Null when the DataService, the record, or
## the GLB scene does not resolve (the caller keeps its placeholder visual).
func _mount_model(host: Node3D, model_id: String) -> Node3D:
	var ds = _svc("DataService")
	if ds == null or not ds.has_method("get_model"):
		return null
	var model = ds.get_model(model_id)
	if model == null:
		return null
	var asset_raw = model.get("asset_path")
	var asset := str(asset_raw if asset_raw != null else "")
	if asset.is_empty() or not ResourceLoader.exists(asset):
		return null
	var packed = load(asset)
	if not (packed is PackedScene) or not (packed as PackedScene).can_instantiate():
		return null
	var scale_raw = model.get("scale")
	var model_scale: float = float(scale_raw) if scale_raw != null else 1.0
	return _mount_scene(host, packed as PackedScene, model_scale)


## Mount an authored GLB scene named by a record's own path field (HouseData
## model_path). Same fold and ModelRoot shape as `_mount_model`.
func _mount_model_from_path(host: Node3D, model_path: String) -> Node3D:
	var path := model_path.strip_edges()
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	var packed = load(path)
	if not (packed is PackedScene) or not (packed as PackedScene).can_instantiate():
		return null
	return _mount_scene(host, packed as PackedScene, 1.0)


## Instantiate `packed` inside a "ModelRoot" child of `host` and fold its
## imported parts into one mesh per material. Returns the ModelRoot.
func _mount_scene(host: Node3D, packed: PackedScene, model_scale: float) -> Node3D:
	var inst := packed.instantiate()
	if not (inst is Node3D):
		if inst != null:
			inst.free()
		return null
	var root_node := Node3D.new()
	root_node.name = "ModelRoot"
	root_node.add_child(inst)
	if model_scale > 0.0 and not is_equal_approx(model_scale, 1.0):
		root_node.scale = Vector3(model_scale, model_scale, model_scale)
	host.add_child(root_node)
	DressMerge.merge_imported(root_node)
	return root_node


## Union AABB of every MeshInstance3D under `host`, in host-local space (a
## merged fold node has identity transform and its mesh AABB is already in
## that space). Empty AABB when no mesh exists.
static func _mesh_aabb_under(host: Node3D) -> AABB:
	var have := false
	var out := AABB()
	var stack: Array = [[host, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var n: Node = item[0]
		var xf: Transform3D = item[1]
		for c in n.get_children():
			var cxf: Transform3D = xf
			if c is Node3D:
				cxf = xf * (c as Node3D).transform
			if c is MeshInstance3D:
				var mi := c as MeshInstance3D
				if mi.mesh != null and mi.mesh.get_surface_count() > 0:
					var a: AABB = cxf * mi.mesh.get_aabb()
					out = a if not have else out.merge(a)
					have = true
			stack.append([c, cxf])
	return out if have else AABB()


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

## Shared spawn: parent the node into the plot's frame and seat it.
## Planar worlds (no world_root_main node in the tree): parent = the current
## scene (root in script mode), basis = identity, position = plot centre +
## the node's own plot-space offset -- the layout the probes read.
## Globe worlds: parent = the world root (so the node rides the
## floating-origin rebase), +Y = the planet-surface up at the plot centre and
## +Z = the plot's facing, so a house stands on the ground with its door
## facing the plaza and a station off to the side of the door lands in the
## yard, not underground or on its side.
func _spawn_at(node: Node3D, plot: Dictionary) -> bool:
	var frame := _plot_frame(plot)
	var parent: Node = frame.get("parent")
	if parent == null:
		return false
	# The node's pre-spawn position is its PLOT-SPACE offset (the yard seat of
	# a station, zero for a house, guard or ankh). Read it before add_child:
	# the seat writes the full transform from it.
	var local_offset: Vector3 = node.position
	parent.add_child(node)
	_seat_node(node, plot, local_offset)
	return true


## Write `node`'s transform for a plot-space offset: the plot frame's basis and
## the plot centre plus the offset turned by that basis.
func _seat_node(node: Node3D, plot: Dictionary, local_offset: Vector3) -> void:
	var frame := _plot_frame(plot)
	var basis: Basis = frame.get("basis", Basis.IDENTITY)
	var center: Vector3 = plot["center"]
	node.global_transform = Transform3D(basis, center + basis * local_offset)


## The seat frame of a plot: {parent, basis}.
## - Planar: {current scene or tree root, Basis.IDENTITY}.
## - Globe (a world_root_main node is in the tree): {world root, basis} where
##   local +Y is the surface up at the plot centre (radially out from the
##   world root, which sits at the planet centre -- a globe house placed with
##   world +Y up stood sideways on the spawn side of the planet) and local +Z
##   is the plot's `facing` projected onto that ground plane. Zero facing
##   falls back to a deterministic tangent.
func _plot_frame(plot: Dictionary) -> Dictionary:
	var tree := get_tree() if is_inside_tree() else null
	var parent: Node = tree.current_scene if tree != null else null
	if parent == null and tree != null:
		parent = tree.root
	var wroot: Node3D = null
	if tree != null:
		for n in tree.get_nodes_in_group("world_root_main"):
			if n is Node3D and (n as Node3D).is_inside_tree():
				wroot = n
				break
	if wroot == null:
		return {"parent": parent, "basis": Basis.IDENTITY}
	var center: Vector3 = plot.get("center", Vector3.ZERO)
	var up: Vector3 = center - wroot.global_position
	if up.length_squared() < 0.0001:
		return {"parent": wroot, "basis": Basis.IDENTITY}
	up = up.normalized()
	var front: Vector3 = plot.get("facing", Vector3.ZERO)
	front = front - up * front.dot(up)
	if front.length_squared() < 0.0001:
		front = Vector3(0, 0, 1) - up * up.z
		if front.length_squared() < 0.0001:
			front = Vector3(1, 0, 0) - up * up.x
	front = front.normalized()
	var right: Vector3 = up.cross(front).normalized()
	return {"parent": wroot, "basis": Basis(right, up, front)}


## Floating-origin rebase: plot centres are kept in the WORLD frame (the one
## `player.global_position` speaks), so when the world root moves by `delta`
## every stored centre moves with it. Nodes under the world root ride the
## shift on their own.
func shift_world_origin(delta: Vector3) -> void:
	_ensure_catalog()
	for plot_id in _plots:
		var plot: Dictionary = _plots[plot_id]
		if plot.has("center"):
			plot["center"] = (plot["center"] as Vector3) + delta


## The placed node with this name: under the world root first (globe), then
## the current scene, then the tree root (script-mode probes), so removal
## finds a node wherever the plot frame parented it.
func _find_placed_node(node_id: String) -> Node:
	var tree := get_tree() if is_inside_tree() else null
	if tree == null or node_id == "":
		return null
	for n in tree.get_nodes_in_group("world_root_main"):
		if n is Node3D and (n as Node3D).is_inside_tree():
			var hit = (n as Node3D).get_node_or_null(node_id)
			if hit != null and is_instance_valid(hit):
				return hit
	if tree.current_scene != null:
		var hit2 = tree.current_scene.get_node_or_null(node_id)
		if hit2 != null and is_instance_valid(hit2):
			return hit2
	var hit3 = tree.root.get_node_or_null(node_id)
	return hit3 if hit3 != null and is_instance_valid(hit3) else null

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
		"guard_name": "",
		"ankh_id": "",
		"house_tier": "",
		"furnishings": [],
		"stations": {},
	}
	# A deed bought before this process started is stamped on at registration,
	# so `get_nearest_plot(pos, "owned")` and the panel read one truth.
	_apply_deed_to_plot(plot, plot_id)
	_plots[plot_id] = plot


## Stamp a persisted deed onto a freshly registered plot: the owner, the house
## tier, the furnishing layout, the placed stations and the guard / ankh slots.
## One reader for catalog plots and scene-registered plots alike.
func _apply_deed_to_plot(plot: Dictionary, plot_id: String) -> void:
	var deed: Dictionary = _owned.get(plot_id, {})
	if deed.is_empty():
		return
	plot["owner_id"] = str(deed.get("owner_id", ""))
	plot["house_tier"] = str(deed.get("house_tier", ""))
	var saved_furn: Variant = deed.get("furnishings", [])
	if saved_furn is Array:
		plot["furnishings"] = (saved_furn as Array).duplicate(true)
	var saved_stations: Variant = deed.get("stations", {})
	if saved_stations is Dictionary:
		plot["stations"] = (saved_stations as Dictionary).duplicate(true)
	var saved_guard: Variant = deed.get("guard", {})
	if saved_guard is Dictionary:
		plot["guard_id"] = str((saved_guard as Dictionary).get("id", ""))
		plot["guard_name"] = str((saved_guard as Dictionary).get("name", ""))
	var saved_ankh: Variant = deed.get("ankh", {})
	if saved_ankh is Dictionary:
		plot["ankh_id"] = str((saved_ankh as Dictionary).get("id", ""))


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
		# Round 109: the house tier and the furnishing layout ride with the
		# deed, so a reload restores the house and every placed furnishing.
		"house_tier": "",
		"furnishings": [],
		# T104-SYN-5NR9H: placed stations, house guard and personal ankh also
		# ride with the deed, so a reload restores every placed object.
		"stations": {},
		"guard": {},
		"ankh": {},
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
## THE PLOT DOOR, THE INTERIOR AND FURNISHINGS (round 109)
##
## The house is no longer a shell you only walk around. A real HouseDoor on the
## front wall asks `enter_house`; the door names its refusal reason (unowned,
## no_house, not_on_list) and only the owner or a visitor on the plot's list
## passes. Inside is its own planar space, lifted `INTERIOR_LIFT_M` off the plot
## along its radial, with an exit HouseDoor back to where the body came in.
## Decorative furnishings (Hearth Kit items that are placeable and not a craft
## station) are placed at a spot, moved, and taken back into the bag; the
## layout rides on the persisted deed under `furnishings` beside `house_tier`.
## ------------------------------------------------------------------

## Where a house interior stands in the world: straight out along the plot's
## radial by INTERIOR_LIFT_M, so every plot's room is its own space. When the
## plot centre cannot give a radial (a test plot at the origin) the lift is +Y.
func interior_origin(plot_id: String) -> Vector3:
	_ensure_catalog()
	var plot: Dictionary = _plots.get(plot_id, {})
	if plot.is_empty():
		return Vector3.ZERO
	var center: Vector3 = plot.get("center", Vector3.ZERO)
	var up: Vector3 = center.normalized() if center.length() > 1.0 else Vector3.UP
	return center + up * INTERIOR_LIFT_M


## The interior's inner half extents (x = half width, y = half depth).
func _interior_half_extent(plot_id: String) -> Vector2:
	var tier := str(_plots.get(plot_id, {}).get("house_tier", ""))
	var data = _resolve_house_data(tier) if tier != "" else null
	if data == null:
		return Vector2(2.0, 2.0)
	return Vector2(maxf(0.5, float(data.footprint.x) * 0.5 - 0.2),
		maxf(0.5, float(data.footprint.z) * 0.5 - 0.2))


## The clear floor half extents a furnishing may occupy (wall margin removed).
func interior_clear_half(plot_id: String) -> Vector2:
	var half := _interior_half_extent(plot_id)
	return Vector2(maxf(0.2, half.x - INTERIOR_WALL_MARGIN_M),
		maxf(0.2, half.y - INTERIOR_WALL_MARGIN_M))


## The layout stored for a plot (copies): [{uid, furnishing_id, x, z}].
func furnishings_for(plot_id: String) -> Array:
	_ensure_catalog()
	var layout = _plots.get(plot_id, {}).get("furnishings", [])
	return (layout as Array).duplicate(true) if layout is Array else []


## True when the item is a DECORATIVE furnishing: placeable, and NOT one of
## the functional craft/repair stations (`place_station` owns those).
func is_decorative_furnishing(furnishing_id: String) -> bool:
	var ds = _svc("DataService")
	var item = ds.get_item(furnishing_id) if ds != null and ds.has_method("get_item") else null
	if item == null or not bool(item.get("is_placeable")):
		return false
	var function := str(item.get("provides_function"))
	return function != "blacksmith" and not STATION_FUNCTIONS.has(function)


## The access gate for the plot door. Returns {ok, reason, message, role}:
## role is "owner" or "visitor" on a pass. Every refusal names its reason:
## invalid_player, unknown_plot, unowned, no_house, not_on_list.
func can_enter_house(player, plot_id: String) -> Dictionary:
	if player == null or not ("entity_id" in player):
		return _house_no("invalid_player", "Only a body in the world can open the door.")
	_ensure_catalog()
	var plot: Dictionary = _plots.get(plot_id, {})
	if plot.is_empty():
		return _house_no("unknown_plot", "No plot is known under that name.")
	var owner := str(plot.get("owner_id", ""))
	if owner == "":
		return _house_no("unowned", "No house stands here: nobody holds this deed.")
	if str(plot.get("house_tier", "")) == "":
		return _house_no("no_house", "No house stands on this plot yet.")
	var pid := str(player.entity_id)
	if pid == owner:
		return {"ok": true, "reason": "", "message": "", "role": "owner"}
	for entry in visitors_for(plot_id):
		if str(entry.get("visitor_id", "")) == pid:
			return {"ok": true, "reason": "", "message": "", "role": "visitor"}
	return _house_no("not_on_list",
		"The door is locked to you: only the owner and visitors on the list may enter. Stand on the plot and use /plotinfo to be noted as a visitor.")


func _house_no(code: String, message: String) -> Dictionary:
	return {"ok": false, "reason": code, "message": message}


## True when the body is standing in a house interior.
func is_inside(player_id: String) -> bool:
	return _inside.has(player_id)


## The plot whose interior the body stands in, or "".
func inside_plot(player_id: String) -> String:
	return str((_inside.get(player_id, {}) as Dictionary).get("plot_id", ""))


## Enter the house on `plot_id` through its real door. The gate above decides;
## a pass moves the body into the interior's own space (planar seat, exit door
## in front of it) and remembers where it stood outside.
func enter_house(player, plot_id: String) -> Dictionary:
	var gate: Dictionary = can_enter_house(player, plot_id)
	if not bool(gate.get("ok", false)):
		return gate
	var pid := str(player.entity_id)
	if _inside.has(pid):
		return _house_no("already_inside", "You are already inside a house.")
	var plot: Dictionary = _plots[plot_id]
	var interior := _ensure_interior(plot_id)
	if interior == null:
		return _house_no("spawn_failed", "The doorway does not open. (spawn failed)")
	var outside_pos: Vector3 = player.get("global_position") if ("global_position" in player) else plot["center"]
	_inside[pid] = {"plot_id": plot_id, "outside_pos": outside_pos}
	var half := _interior_half_extent(plot_id)
	var spawn: Vector3 = interior.global_position + Vector3(0.0, 1.1, half.y - 0.9)
	# A house interior is a PLANAR space: the body carries its own seat flag
	# (the same one a dungeon room declares), so SeatLaw hands it world +Y and
	# the globes radial snap lets go while it stands inside.
	if "planar_seat" in player:
		player.planar_seat = true
	if "velocity" in player:
		player.velocity = Vector3.ZERO
	if player is Node3D:
		(player as Node3D).global_position = spawn
		SeatLaw.stand(player, Vector3.UP)
		SeatLaw.face(player, Vector3(0, 0, -1), Vector3.UP)
	house_entered.emit(pid, plot_id)
	var name_text := str(plot.get("display_name", plot_id))
	var role := str(gate.get("role", ""))
	var msg := ("You step inside %s." % name_text) if role == "owner" else ("You step inside %s as a listed visitor." % name_text)
	return {"ok": true, "reason": "", "plot_id": plot_id, "inside": true, "role": role, "message": msg}


## Leave the house interior through its exit door: back to the spot the body
## stood on before entering, with the globe seat handed back to the radial.
func leave_house(player) -> Dictionary:
	if player == null or not ("entity_id" in player):
		return _house_no("invalid_player", "Only a body in the world can leave the house.")
	var pid := str(player.entity_id)
	var record: Dictionary = _inside.get(pid, {})
	if record.is_empty():
		return _house_no("not_inside", "You are not inside a house.")
	var plot_id := str(record.get("plot_id", ""))
	_inside.erase(pid)
	if "planar_seat" in player:
		player.planar_seat = false
	if "velocity" in player:
		player.velocity = Vector3.ZERO
	if player is Node3D:
		var outside: Vector3 = record.get("outside_pos", _plots.get(plot_id, {}).get("center", Vector3.ZERO))
		(player as Node3D).global_position = outside
		SeatLaw.stand(player, SeatLaw.planet_up(player))
	house_left.emit(pid, plot_id)
	return {"ok": true, "reason": "", "plot_id": plot_id, "inside": false,
		"message": "You step back outside."}


## Build the interior once for a plot that has a house. Null until a house
## stands there or when the plot cannot be built in the tree.
func _ensure_interior(plot_id: String) -> Node3D:
	var live = _interior_nodes.get(plot_id, null)
	if live != null and is_instance_valid(live):
		return live
	var plot: Dictionary = _plots.get(plot_id, {})
	var tier := str(plot.get("house_tier", ""))
	if plot.is_empty() or tier == "":
		return null
	var data = _resolve_house_data(tier)
	if data == null:
		return null
	var node := _build_interior_node(plot_id, data)
	if not _add_to_world(node, interior_origin(plot_id)):
		node.free()
		return null
	_interior_nodes[plot_id] = node
	_sync_furnishings(plot_id)
	return node


## Parent a built node into the live world at `at` (the scene when there is one,
## else the root) -- the same parent law `_spawn_at` follows for plot objects.
func _add_to_world(node: Node3D, at: Vector3) -> bool:
	var tree := get_tree() if is_inside_tree() else null
	if tree == null:
		return false
	var parent: Node = tree.current_scene
	if parent == null:
		parent = tree.root
	if parent == null:
		return false
	parent.add_child(node)
	node.position = at
	return true


## The room shell: floor, four walls with a front doorway, a ceiling and the
## exit HouseDoor. Its own Node3D root at the plot's interior origin, in the
## "house_interiors" group. Geometry follows the HouseData tier's footprint and
## wall height, like the outside structure.
##
## VISUAL: when the tier names an authored interior shell in
## HouseData.interior_model_path (data/models/props/interior_<tier>.glb), the
## model mounts folded as a "ModelRoot" child and the boxes below stay
## collision-only (BoxShape3D, no mesh). No model resolves -> the procedural
## flat-coloured box room draws exactly as before.
func _build_interior_node(plot_id: String, data: HouseData) -> Node3D:
	var root := Node3D.new()
	root.name = "house_interior_%s" % plot_id
	root.add_to_group(INTERIOR_GROUP)
	root.set_meta("plot_id", plot_id)
	var authored: bool = _mount_model_from_path(root, str(data.interior_model_path)) != null
	var t: float = 0.2
	var w: float = maxf(2.0, float(data.footprint.x) - 0.4)
	var d: float = maxf(2.0, float(data.footprint.z) - 0.4)
	var half_w := w * 0.5
	var half_d := d * 0.5
	var wall_h: float = maxf(1.6, float(data.wall_height))
	var door_w: float = clampf(float(data.door_width), 0.8, w - 0.4)
	var door_h: float = minf(2.0, wall_h)
	var lintel_h: float = maxf(0.0, wall_h - door_h)
	var floor_col: Color = data.wall_color.darkened(0.3)
	var wall_col: Color = data.wall_color.lightened(0.12)
	var roof_col: Color = data.roof_color.darkened(0.15)
	var front_piece_w: float = (w - door_w) * 0.5
	var pieces: Array = [
		# [size, local centre, colour]
		[Vector3(w + t * 2.0, 0.2, d + t * 2.0), Vector3(0, -0.1, 0), floor_col],
		[Vector3(w, wall_h, t), Vector3(0, wall_h * 0.5, -(half_d + t * 0.5)), wall_col],
		[Vector3(t, wall_h, d), Vector3(-(half_w + t * 0.5), wall_h * 0.5, 0), wall_col],
		[Vector3(t, wall_h, d), Vector3(half_w + t * 0.5, wall_h * 0.5, 0), wall_col],
		[Vector3(front_piece_w, wall_h, t), Vector3(-(door_w * 0.5 + front_piece_w * 0.5), wall_h * 0.5, half_d + t * 0.5), wall_col],
		[Vector3(front_piece_w, wall_h, t), Vector3(door_w * 0.5 + front_piece_w * 0.5, wall_h * 0.5, half_d + t * 0.5), wall_col],
		[Vector3(w + t * 2.0, 0.2, d + t * 2.0), Vector3(0, wall_h + 0.1, 0), roof_col],
	]
	if lintel_h > 0.05:
		pieces.append([Vector3(door_w, lintel_h, t), Vector3(0, door_h + lintel_h * 0.5, half_d + t * 0.5), wall_col])
	for i in pieces.size():
		var size: Vector3 = pieces[i][0]
		var body := StaticBody3D.new()
		body.name = "piece_%d" % i
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		body.add_child(shape)
		if not authored:
			var mesh := MeshInstance3D.new()
			var box_mesh := BoxMesh.new()
			box_mesh.size = size
			var mat := StandardMaterial3D.new()
			mat.albedo_color = pieces[i][2]
			box_mesh.material = mat
			mesh.mesh = box_mesh
			body.add_child(mesh)
		body.position = pieces[i][1]
		root.add_child(body)
	# The exit door, in the front gap, facing into the room.
	var door_script: Script = load(HOUSE_DOOR_SCRIPT_PATH)
	if door_script != null:
		var door = door_script.new()
		door.name = "ExitDoor"
		door.plot_id = plot_id
		door.inside = true
		door.panel_color = Color(0.62, 0.48, 0.3, 1.0)
		door.position = Vector3(0, door_h * 0.5, half_d + t * 0.5)
		root.add_child(door)
	return root


## Keep the live furnishing nodes in step with the plot's stored layout: drop
## nodes whose entry is gone, build missing ones, and seat every node at its
## entry's spot. Nodes live as children of the interior root.
func _sync_furnishings(plot_id: String) -> void:
	var interior = _interior_nodes.get(plot_id, null)
	if interior == null or not is_instance_valid(interior):
		return
	var layout: Array = _plots.get(plot_id, {}).get("furnishings", [])
	var live: Dictionary = _furnishing_nodes.get(plot_id, {})
	var wanted: Dictionary = {}
	for entry in layout:
		wanted[int(entry.get("uid", 0))] = entry
	for uid in live.keys():
		if wanted.has(uid):
			continue
		var stale = live[uid]
		if stale != null and is_instance_valid(stale):
			stale.remove_from_group(FURNISHING_GROUP)
			stale.queue_free()
		live.erase(uid)
	for uid in wanted:
		var entry: Dictionary = wanted[uid]
		var node = live.get(uid, null)
		if node == null or not is_instance_valid(node):
			node = _build_furnishing_node(plot_id, entry)
			interior.add_child(node)
			live[uid] = node
		node.position = Vector3(float(entry.get("x", 0.0)), float(node.get_meta("half_height", 0.5)), float(entry.get("z", 0.0)))
	_furnishing_nodes[plot_id] = live


## The furniture's own size from its item data (a unit box when unauthored).
func _furnishing_size(item) -> Vector3:
	if item != null:
		var raw = item.get("furnishing_size")
		if raw is Vector3 and (raw as Vector3).length_squared() > 0.0001:
			return raw as Vector3
	return Vector3(0.8, 0.8, 0.8)


## One furniture node in the "placed_furnishings" group with its furnishing id
## and plot stamped. When the item names an authored prop GLB (Item.model_path
## -> data/models/props/furn_*.glb), the model is mounted folded per material
## on the room floor and the item's furnishing_size stays the collision box
## (the placement law reads that size). No model resolves -> the old box of
## the item's size and colour stays.
func _build_furnishing_node(plot_id: String, entry: Dictionary) -> StaticBody3D:
	var furnishing_id := str(entry.get("furnishing_id", ""))
	var ds = _svc("DataService")
	var item = ds.get_item(furnishing_id) if ds != null and ds.has_method("get_item") else null
	var size: Vector3 = _furnishing_size(item)
	var node := StaticBody3D.new()
	node.name = "furnishing_%s_%d" % [plot_id, int(entry.get("uid", 0))]
	node.add_to_group(FURNISHING_GROUP)
	node.set_meta("furnishing_id", furnishing_id)
	node.set_meta("plot_id", plot_id)
	node.set_meta("uid", int(entry.get("uid", 0)))
	node.set_meta("half_height", size.y * 0.5)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	node.add_child(shape)
	# The node origin is the collider centre (floor at local -half_height) and
	# an authored prop sits on y = 0, so lower the folded model to the floor.
	var model_root: Node3D = null
	if item != null:
		var raw_path = item.get("model_path")
		if raw_path != null:
			model_root = _mount_model_from_path(node, str(raw_path))
	if model_root != null:
		model_root.position.y = -size.y * 0.5
	else:
		var mesh := MeshInstance3D.new()
		var box_mesh := BoxMesh.new()
		box_mesh.size = size
		var mat := StandardMaterial3D.new()
		var col := Color(0.55, 0.38, 0.22, 1.0)
		if item != null:
			var raw_col = item.get("color")
			if raw_col is Color:
				col = raw_col
		mat.albedo_color = col
		box_mesh.material = mat
		mesh.mesh = box_mesh
		node.add_child(mesh)
	node.position = Vector3(float(entry.get("x", 0.0)), size.y * 0.5, float(entry.get("z", 0.0)))
	return node


## True when a furnishing of this id at `spot` (x, z metres from the room
## centre) fits inside the clear floor of the house on `plot_id`.
func _spot_fits(plot_id: String, furnishing_id: String, spot: Vector2) -> bool:
	var ds = _svc("DataService")
	var item = ds.get_item(furnishing_id) if ds != null and ds.has_method("get_item") else null
	var size := _furnishing_size(item)
	var clear := interior_clear_half(plot_id)
	return absf(spot.x) + size.x * 0.5 <= clear.x + 0.0001 \
		and absf(spot.y) + size.z * 0.5 <= clear.y + 0.0001


## The bag of a player, or null.
func _bag_of(player_id: String):
	var inv_svc = _svc("InventoryService")
	if inv_svc == null or not inv_svc.has_method("get_inventory"):
		return null
	return inv_svc.get_inventory(player_id)


## Put a decorative furnishing in a spot inside your house. Consumes ONE item
## from the bag; the layout entry rides the deed and persists. Returns
## {ok, reason, message, index, uid}. Refusals: invalid_player, unknown_plot,
## not_owner, no_house, unknown_furnishing, not_decorative, out_of_bounds,
## no_inventory, item_not_in_bag, spawn_failed.
func place_furnishing(player, plot_id: String, furnishing_id: String, spot: Vector2 = Vector2.ZERO) -> Dictionary:
	if player == null or not ("entity_id" in player):
		return _house_no("invalid_player", "Only a body standing in the world can place a furnishing.")
	var pid := str(player.entity_id)
	_ensure_catalog()
	var plot: Dictionary = _plots.get(plot_id, {})
	if plot.is_empty():
		return _house_no("unknown_plot", "No plot is known under that name.")
	if str(plot.get("owner_id", "")) != pid:
		return _house_no("not_owner", "Only the deed holder can furnish this house.")
	if str(plot.get("house_tier", "")) == "":
		return _house_no("no_house", "Build a house before you furnish it.")
	var ds = _svc("DataService")
	var item = ds.get_item(furnishing_id) if ds != null and ds.has_method("get_item") else null
	if item == null or not bool(item.get("is_placeable")):
		return _house_no("unknown_furnishing", "No such furnishing: %s." % furnishing_id)
	if not is_decorative_furnishing(furnishing_id):
		return _house_no("not_decorative", "%s is a station, not a furnishing. Use /placestation." % str(item.get("display_name")))
	if not _spot_fits(plot_id, furnishing_id, spot):
		return _house_no("out_of_bounds", "That spot is outside the room or against the wall.")
	var bag = _bag_of(pid)
	if bag == null or not bag.has_method("remove_item_by_id"):
		return _house_no("no_inventory", "You have no bag to place from.")
	if not bag.remove_item_by_id(furnishing_id, 1):
		return _house_no("item_not_in_bag", "You are not carrying a %s." % furnishing_id)
	var interior := _ensure_interior(plot_id)
	if interior == null:
		if bag.has_method("add_item"):
			bag.add_item(item, 1)
		return _house_no("spawn_failed", "The room could not be built, so nothing was placed.")
	if not (plot.get("furnishings", []) is Array):
		plot["furnishings"] = []
	var layout: Array = plot["furnishings"]
	var uid := 1
	for entry in layout:
		uid = maxi(uid, int(entry.get("uid", 0)) + 1)
	layout.append({
		"uid": uid,
		"furnishing_id": furnishing_id,
		"x": float(spot.x),
		"z": float(spot.y),
	})
	var index := layout.size() - 1
	_persist_layout(plot_id)
	_sync_furnishings(plot_id)
	furnishing_placed.emit(pid, plot_id, index, furnishing_id)
	GameLog.info("HousingService: %s placed %s at #%d on %s" % [pid, furnishing_id, index + 1, plot_id])
	return {"ok": true, "reason": "", "index": index, "uid": uid, "furnishing_id": furnishing_id,
		"message": "Placed %s at (%.1f, %.1f) as furnishing #%d." % [str(item.get("display_name")), spot.x, spot.y, index + 1]}


## Move an already placed furnishing to a new spot inside the room. Zero-based
## `index` into `furnishings_for(plot_id)` (chat shows it 1-based).
func move_furnishing(player, plot_id: String, index: int, spot: Vector2) -> Dictionary:
	if player == null or not ("entity_id" in player):
		return _house_no("invalid_player", "Only a body standing in the world can move a furnishing.")
	var pid := str(player.entity_id)
	_ensure_catalog()
	var plot: Dictionary = _plots.get(plot_id, {})
	if plot.is_empty():
		return _house_no("unknown_plot", "No plot is known under that name.")
	if str(plot.get("owner_id", "")) != pid:
		return _house_no("not_owner", "Only the deed holder can move this house's furnishings.")
	var layout: Array = plot.get("furnishings", [])
	if index < 0 or index >= layout.size():
		return _house_no("no_such_furnishing", "No furnishing sits at that spot number.")
	var entry: Dictionary = layout[index]
	var furnishing_id := str(entry.get("furnishing_id", ""))
	if not _spot_fits(plot_id, furnishing_id, spot):
		return _house_no("out_of_bounds", "That spot is outside the room or against the wall.")
	entry["x"] = float(spot.x)
	entry["z"] = float(spot.y)
	layout[index] = entry
	plot["furnishings"] = layout
	_persist_layout(plot_id)
	_sync_furnishings(plot_id)
	furnishing_moved.emit(pid, plot_id, index)
	return {"ok": true, "reason": "", "index": index, "furnishing_id": furnishing_id,
		"message": "Moved furnishing #%d to (%.1f, %.1f)." % [index + 1, spot.x, spot.y]}


## Take a placed furnishing back into your bag. Refuses when the bag lacks room.
## Zero-based `index` like move_furnishing.
func take_furnishing(player, plot_id: String, index: int) -> Dictionary:
	if player == null or not ("entity_id" in player):
		return _house_no("invalid_player", "Only a body standing in the world can take a furnishing back.")
	var pid := str(player.entity_id)
	_ensure_catalog()
	var plot: Dictionary = _plots.get(plot_id, {})
	if plot.is_empty():
		return _house_no("unknown_plot", "No plot is known under that name.")
	if str(plot.get("owner_id", "")) != pid:
		return _house_no("not_owner", "Only the deed holder can take this house's furnishings.")
	var layout: Array = plot.get("furnishings", [])
	if index < 0 or index >= layout.size():
		return _house_no("no_such_furnishing", "No furnishing sits at that spot number.")
	var entry: Dictionary = layout[index]
	var furnishing_id := str(entry.get("furnishing_id", ""))
	var ds = _svc("DataService")
	var item = ds.get_item(furnishing_id) if ds != null and ds.has_method("get_item") else null
	var bag = _bag_of(pid)
	if bag == null or not bag.has_method("add_item"):
		return _house_no("no_inventory", "You have no bag to take it back into.")
	if item != null and bag.has_method("can_add") and not bag.can_add(item, 1):
		return _house_no("bag_full", "%s would not fit back in your bag." % str(item.get("display_name")))
	layout.remove_at(index)
	plot["furnishings"] = layout
	_persist_layout(plot_id)
	_sync_furnishings(plot_id)
	if item != null:
		bag.add_item(item, 1)
	furnishing_taken.emit(pid, plot_id, index, furnishing_id)
	return {"ok": true, "reason": "", "furnishing_id": furnishing_id,
		"message": "Took %s back into your bag." % (str(item.get("display_name")) if item != null else furnishing_id)}


## Write the plot's built state into its persisted deed: the house tier, the
## furnishing layout, the placed stations (furnishing id + slot + node id) and
## the guard / ankh slots. A plot with no deed (the test seam
## `register_test_plot`) stays runtime-only.
func _persist_layout(plot_id: String) -> void:
	var plot: Dictionary = _plots.get(plot_id, {})
	if plot.is_empty():
		return
	var deed: Dictionary = _owned.get(plot_id, {})
	if deed.is_empty():
		return
	deed["house_tier"] = str(plot.get("house_tier", ""))
	var layout = plot.get("furnishings", [])
	deed["furnishings"] = (layout as Array).duplicate(true) if layout is Array else []
	var saved_stations: Variant = plot.get("stations", {})
	deed["stations"] = (saved_stations as Dictionary).duplicate(true) if saved_stations is Dictionary else {}
	var guard_id := str(plot.get("guard_id", ""))
	deed["guard"] = {"id": guard_id, "name": str(plot.get("guard_name", ""))} if guard_id != "" else {}
	var ankh_id := str(plot.get("ankh_id", ""))
	deed["ankh"] = {"id": ankh_id} if ankh_id != "" else {}
	_owned[plot_id] = deed
	_save_owned()


## Rebuild the house (outside structure + door) for a plot from its deed.
func _ensure_house_built(plot_id: String) -> Node3D:
	var live = _house_nodes.get(plot_id, null)
	if live != null and is_instance_valid(live):
		return live
	var plot: Dictionary = _plots.get(plot_id, {})
	var tier := str(plot.get("house_tier", ""))
	if plot.is_empty() or tier == "":
		return null
	var data = _resolve_house_data(tier)
	if data == null:
		return null
	var house := _build_house_node(plot_id, plot["center"], data)
	if not _spawn_at(house, plot):
		house.free()
		return null
	plot["house_id"] = house.name
	_house_nodes[plot_id] = house
	return house


## Boot restore: every owned plot gets its built state back -- the house node,
## its front door and interior when a tier is stored, every placed station,
## the house guard and the personal ankh. Idempotent: an already-live object is
## left alone.
func _restore_built_plots() -> void:
	if not is_inside_tree():
		return
	for plot_id in _plots.keys():
		_restore_plot(str(plot_id))


## Restore one plot's built state from the plot record (which the deed filled
## at registration). Safe to call more than once.
func _restore_plot(plot_id: String) -> void:
	if not is_inside_tree():
		return
	var plot: Dictionary = _plots.get(plot_id, {})
	if plot.is_empty() or str(plot.get("owner_id", "")) == "":
		return
	if str(plot.get("house_tier", "")) != "" and _ensure_house_built(plot_id) != null:
		_ensure_interior(plot_id)
	_restore_stations(plot)
	_restore_guard(plot)
	_restore_ankh(plot)


## Rebuild every stored station node at its yard seat (the node name is kept
## from the stored node_id so remove_station still finds it after a reload).
func _restore_stations(plot: Dictionary) -> void:
	var plot_id := str(plot.get("id", ""))
	var stations: Dictionary = plot.get("stations", {})
	if stations.is_empty():
		return
	for function in stations.keys():
		var entry: Variant = stations[function]
		if not (entry is Dictionary):
			continue
		var fn := str(function)
		var furnishing_id := str((entry as Dictionary).get("furnishing_id", ""))
		if furnishing_id == "":
			continue
		var node_id := str((entry as Dictionary).get("node_id", ""))
		var live = _find_placed_node(node_id) if node_id != "" else null
		if live == null or not is_instance_valid(live):
			var slot: int = int((entry as Dictionary).get("slot", 0))
			var station_node := _build_station_node(furnishing_id, fn, slot)
			if node_id != "":
				station_node.name = node_id
			station_node.position = _station_yard_seat(plot, slot)
			if not _spawn_at(station_node, plot):
				station_node.free()
				continue
			if node_id == "" or station_node.name != node_id:
				(entry as Dictionary)["node_id"] = station_node.name
				stations[function] = entry
			live = station_node
		var kept_id := str((entry as Dictionary).get("node_id", ""))
		if kept_id != "" and not _station_nodes.has(plot_id):
			_station_nodes[plot_id] = {}
		if _station_nodes.has(plot_id):
			(_station_nodes[plot_id] as Dictionary)[fn] = live
		if plot.has("access") and plot["access"] != null and live.has_method("set_meta"):
			live.set_meta("placement_access", plot["access"])


## Rebuild the stored house guard (same id, name and owner) and register it.
func _restore_guard(plot: Dictionary) -> void:
	var plot_id := str(plot.get("id", ""))
	var guard_id := str(plot.get("guard_id", ""))
	if guard_id == "":
		return
	var live = _guard_nodes.get(plot_id, null)
	if live != null and is_instance_valid(live):
		return
	var owner_id := str(plot.get("owner_id", ""))
	var guard_name := str(plot.get("guard_name", ""))
	if guard_name == "":
		guard_name = "House Guard"
	var guard = _spawn_house_guard(plot, owner_id, guard_id, guard_name)
	if guard != null:
		_guard_nodes[plot_id] = guard


## Rebuild the stored personal ankh with the same id, access scope and zone.
func _restore_ankh(plot: Dictionary) -> void:
	var plot_id := str(plot.get("id", ""))
	var ankh_id := str(plot.get("ankh_id", ""))
	if ankh_id == "":
		return
	var live = _ankh_nodes.get(plot_id, null)
	if live != null and is_instance_valid(live):
		return
	var ankh = _spawn_personal_ankh(plot, str(plot.get("owner_id", "")), ankh_id)
	if ankh != null:
		_ankh_nodes[plot_id] = ankh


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
		"placefurnishing":
			return _cmd_place_furnishing(sender_id, player, args)
		"movefurnishing":
			return _cmd_move_furnishing(sender_id, player, args)
		"takefurnishing":
			return _cmd_take_furnishing(sender_id, player, args)
		"plotinfo":
			var plot := get_nearest_plot(pos, "")
			# Inside the house the plot is 400 m under the room, so read the
			# interior record instead of answering "No plot nearby".
			if plot.is_empty() and _inside.has(sender_id):
				plot = _plots.get(inside_plot(sender_id), {})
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
			var layout: Array = plot.get("furnishings", [])
			if not layout.is_empty():
				desc += " | furnishings: %d" % layout.size()
			if str(plot.get("house_tier", "")) != "":
				desc += " | house: %s" % str(plot.get("house_tier", ""))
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

## The sender's own plot (one plot to a name), or {} when they hold no deed.
## The furnishing commands use this instead of standing position, so they work
## both on the plot and inside the house interior.
func _owned_plot_for(sender_id: String) -> Dictionary:
	_ensure_catalog()
	var mine: Array = get_plots_for_player(sender_id)
	return mine[0] if not mine.is_empty() else {}


## /placefurnishing <furnishing_id> [x z]: put a decorative furnishing in a
## spot inside your house (x, z metres from the room centre).
func _cmd_place_furnishing(sender_id: String, player, args: Array) -> bool:
	if args.is_empty() or str(args[0]).strip_edges().is_empty():
		_notify(sender_id, "Usage: placefurnishing <furnishing_id> [x z]")
		return true
	var plot := _owned_plot_for(sender_id)
	if plot.is_empty():
		_notify(sender_id, "You hold no deed.")
		return true
	var spot := Vector2.ZERO
	if args.size() >= 3:
		var xs := str(args[1])
		var zs := str(args[2])
		if not xs.is_valid_float() or not zs.is_valid_float():
			_notify(sender_id, "Spot must be two numbers in metres (x z).")
			return true
		spot = Vector2(xs.to_float(), zs.to_float())
	var result := place_furnishing(player, str(plot["id"]), str(args[0]).strip_edges(), spot)
	_notify(sender_id, str(result.get("message", result.get("reason", ""))))
	return true


## /movefurnishing <n> <x z>: move furnishing #n (as listed in /plotinfo order)
## to a new spot inside the room.
func _cmd_move_furnishing(sender_id: String, player, args: Array) -> bool:
	if args.size() < 3 or not str(args[0]).is_valid_int() \
			or not str(args[1]).is_valid_float() or not str(args[2]).is_valid_float():
		_notify(sender_id, "Usage: movefurnishing <n> <x z>")
		return true
	var plot := _owned_plot_for(sender_id)
	if plot.is_empty():
		_notify(sender_id, "You hold no deed.")
		return true
	var index := str(args[0]).to_int() - 1
	var spot := Vector2(str(args[1]).to_float(), str(args[2]).to_float())
	var result := move_furnishing(player, str(plot["id"]), index, spot)
	_notify(sender_id, str(result.get("message", result.get("reason", ""))))
	return true


## /takefurnishing <n>: take furnishing #n back into your bag.
func _cmd_take_furnishing(sender_id: String, player, args: Array) -> bool:
	if args.is_empty() or not str(args[0]).is_valid_int():
		_notify(sender_id, "Usage: takefurnishing <n>")
		return true
	var plot := _owned_plot_for(sender_id)
	if plot.is_empty():
		_notify(sender_id, "You hold no deed.")
		return true
	var index := str(args[0]).to_int() - 1
	var result := take_furnishing(player, str(plot["id"]), index)
	_notify(sender_id, str(result.get("message", result.get("reason", ""))))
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
		plot["guard_name"] = ""
		_guard_nodes.erase(str(plot["id"]))
		_persist_layout(str(plot["id"]))
		_notify(sender_id, "Guard slot cleared.")
		return true
	if es != null and es.has_method("unregister_by_id"):
		es.unregister_by_id(guard_id, "dismissed")
	guard.queue_free()
	plot["guard_id"] = ""
	plot["guard_name"] = ""
	_guard_nodes.erase(str(plot["id"]))
	_persist_layout(str(plot["id"]))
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
	# The yard row is sized by the built tier, so re-seat any station placed
	# before the house went up.
	_reseat_stations(plot)
	_house_nodes[plot_id] = house
	_persist_layout(plot_id)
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
##
## VISUAL: when the tier names an authored model in HouseData.model_path (the
## seam house_data.gd declares), the model mounts folded as a "ModelRoot"
## child and the collision boxes below stay collision-only. No model resolves
## -> the procedural box house draws exactly as before.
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

	var authored: bool = _mount_model_from_path(house, str(data.model_path)) != null
	var wood := StandardMaterial3D.new()
	wood.albedo_color = wall_col

	var t: float = 0.2  # wall thickness
	var half_w := w / 2.0
	var half_d := d / 2.0
	var wall_mid_y := floor_t + wall_h / 2.0
	var front_piece_w := (w - door_w) / 2.0
	var door_top := floor_t + 2.0
	var lintel_top := floor_t + wall_h - t
	# A tier whose wall is no taller than its door (the claim: floor 0.15 +
	# wall 2.0 = 2.15 m top against a 2.15 m door top) has NO lintel to build.
	# Clamp to 0 so the BoxShape3D never gets a negative height (an engine
	# error that left an engine-default box hanging in the doorway).
	var lintel_h: float = maxf(lintel_top - door_top, 0.0)

	var parts: Array = [
		# [size, center-y from ground, material]
		[Vector3(w, floor_t, d), floor_t / 2.0, wood],           # floor
		[Vector3(w, wall_h, t), wall_mid_y, wood],               # back wall (-Z)
		[Vector3(t, wall_h, d), wall_mid_y, wood],               # left wall (-X)
		[Vector3(t, wall_h, d), wall_mid_y, wood],               # right wall (+X)
		[Vector3(front_piece_w, wall_h, t), wall_mid_y, wood],   # front left of door
		[Vector3(front_piece_w, wall_h, t), wall_mid_y, wood],   # front right of door
	]
	var offsets: Array = [
		Vector3(0, 0, 0),
		Vector3(0, 0, -(half_d - t / 2.0)),
		Vector3(-(half_w - t / 2.0), 0, 0),
		Vector3(half_w - t / 2.0, 0, 0),
		Vector3(-(door_w / 2.0 + front_piece_w / 2.0), 0, half_d - t / 2.0),
		Vector3(door_w / 2.0 + front_piece_w / 2.0, 0, half_d - t / 2.0),
	]
	# The door lintel exists only when the wall stands taller than the door;
	# a full-height doorway (the claim tent) gets no piece instead of a
	# zero-height collision box.
	if lintel_h > 0.001:
		parts.append([Vector3(door_w, lintel_h, t), door_top + lintel_h / 2.0, wood])
		offsets.append(Vector3(0, 0, half_d - t / 2.0))
	for i in parts.size():
		var size: Vector3 = parts[i][0]
		var piece := StaticBody3D.new()
		piece.name = "piece_%d" % i
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		piece.add_child(shape)
		if not authored:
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
		if not authored:
			var rmesh := MeshInstance3D.new()
			var rmesh_box := BoxMesh.new()
			rmesh_box.size = Vector3(slab_w, 0.15, slab_d)
			rmesh_box.material = roof_mat
			rmesh.mesh = rmesh_box
			slab.add_child(rmesh)
		slab.rotation = Vector3(0, 0, side * pitch)
		slab.position = Vector3(side * half_w * 0.51667, floor_t + wall_h + 0.65, 0)
		house.add_child(slab)
	# Round 109: the plot door rides the front wall, in the doorway gap. Pressing
	# E on it asks HousingService.enter_house, so the door and its gate are one.
	var door_script: Script = load(HOUSE_DOOR_SCRIPT_PATH)
	if door_script != null:
		var door = door_script.new()
		door.name = "HouseDoor"
		door.plot_id = house_id
		door.inside = false
		door.position = Vector3(0, floor_t + 1.0, half_d + 0.06)
		house.add_child(door)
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
