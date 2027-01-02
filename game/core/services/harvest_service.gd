## HarvestService - gatherable world nodes (S16.5.3, the live-delta thread).
##
## The world gives; the ledger remembers. A gatherable node spawns,
## a citizen harvests it, it depletes, the world grows it back. Every
## step is a WORLD DELTA in the one StateTree (the AncientDoor law):
##
##   harvest/<node_id>  set on depletion  {depleted, item_id, qty,
##                                          until, gen}
##                      erased on respawn (the cleared record stays
##                      auditable: who took it, and when it returned)
##
## PERSISTENCE (round 31): the delta is also the SAVE. `until` is the node's
## ready-at (unix seconds) and `gen` its depletion generation, so a node that
## registers again -- a zone reload, a save/load, a world re-boot -- comes back
## in the state the ledger recorded: still depleted with its REMAINING interval
## re-armed, or ready (and the record cleared by name) when the ready-at passed
## while nobody was watching. A reload never re-grants a yield: the restore
## path touches the node record, never a purse.
##
## Provenance is the point: actor = the harvester (human or synthetic,
## no special-casing -- the agent-citizen law), epoch = the S16.2 sky
## clock. A node's whole life is readable from its delta history.
##
## Nodes are registered at runtime (world scenes, events, probes);
## data-driven .tres placement comes when world scenes place nodes.
## The item granted is DataService truth (an Item .tres id) -- the
## service invents nothing. All grants ride the InventoryService
## purse chain, exactly like loot pickups.
extends Node

signal harvest_completed(player_id: String, node_id: String, item_id: String, quantity: int)
signal node_respawned(node_id: String)
## The one lifecycle signal a drawn face follows: a node became depleted
## (true) or the world gave it back (false). Emitted by harvest(), by the
## service's own respawn timer and by the clock hand -- one shape for all.
signal node_state_changed(node_id: String, depleted: bool)
## A node was registered (including the boot catalog). A view built before a
## late registration can sync() on this instead of waiting for a reboot.
signal node_installed(node_id: String)

const WORLD_DEFAULT := "main"

## One conversion, one anchor: a row's zone names its region pin (the same
## anchor the world places its zones on) and the spawner's planar->surface law
## turns authored metres into a shell point. No world position is authored, so
## a 100 m prototype planet and the 20 km shipped one place the same seam.
const RegionPins = preload("res://core/world/region_pins.gd")
const ZoneSpawnerRef = preload("res://core/world/zone_spawner.gd")
const LootTableResolver = preload("res://core/schemas/loot_table_resolver.gd")
const WorldHazard = preload("res://core/schemas/world_hazard.gd")

## node_id -> {
##   zone_id, world_id, item_id, quantity, pos, respawn_sec,
##   depleted_until (unix, 0 = ready), last_harvester
## }
var _nodes: Dictionary = {}

## node_id -> the loot table id its authored row named. The node's granted item
## is the row's item (this service rolls no second loot rail); the table id is
## kept so the authored table is NAMED by a live node instead of orphaned.
var _catalog_loot: Dictionary = {}

func _ready() -> void:
	pass  # autoload; registered-to on demand

## Register one gatherable node. Returns the node id ("" refused:
## unknown item, missing ids). world_id resolves from ZoneData when
## the zone is known, else main. S14.7: min/max_depth_m (0 = not
## depth-gated) declare the node's WATER band (meters below the
## volume's waterline) -- data side of the deep-harvest law; the
## gate itself runs in harvest() against the ACTOR's sampled depth.
func register_node(node_id: String, zone_id: String, item_id: String, pos: Vector3, quantity: int = 1, respawn_sec: float = 60.0, min_depth_m: float = 0.0, max_depth_m: float = 0.0, options: Dictionary = {}) -> String:
	var nid := str(node_id).strip_edges()
	if nid.is_empty() or str(item_id).strip_edges().is_empty():
		return ""
	if DataService == null or DataService.get_item(item_id) == null:
		GameLog.warn("HarvestService: node '%s' refused, unknown item '%s'" % [nid, item_id])
		return ""
	var kind := str(options.get("kind", "node")).strip_edges()
	if not ["node", "cache"].has(kind):
		kind = "node"
	var display_name := str(options.get("display_name", "")).strip_edges()
	if display_name == "":
		display_name = str(item_id)
	_nodes[nid] = {
		"zone_id": str(zone_id),
		"world_id": _world_for_zone(zone_id),
		"item_id": str(item_id),
		"quantity": maxi(1, quantity),
		"pos": pos,
		"respawn_sec": maxf(0.0, respawn_sec),
		"depleted_until": 0.0,
		"last_harvester": "",
		"min_depth_m": maxf(0.0, min_depth_m),
		"max_depth_m": maxf(0.0, max_depth_m),
		"respawn_gen": 0,
		"kind": kind,
		"display_name": display_name,
		"requires_hazard": str(options.get("requires_hazard", "")).strip_edges(),
		"min_hazard_ward": clampf(float(options.get("min_hazard_ward", 0.0)), 0.0, 0.9),
		"requires_faction": str(options.get("requires_faction", "")).strip_edges(),
		"min_faction_rank": maxi(0, int(options.get("min_faction_rank", 0))),
	}
	_restore_from_world(nid, _nodes[nid])
	node_installed.emit(nid)
	return nid

## Install the authored gatherable catalog (data/balance/harvest_nodes.tres).
##
## The WORLD BOOT is the one caller: a row is a site, and this door turns it
## into a live node. Nothing here invents a position, an item or a respawn -- a
## row naming a zone with no region pin, an item DataService does not hold or a
## loot table the resolver cannot load is REFUSED by name, and the rest of the
## batch still installs (one bad row costs that row, never the catalog).
##
## Returns {installed: int, already: int, refused: [String]}; a refused entry
## reads "<row id or #index>: <reason>". Installing the same catalog twice is
## how a world re-boots, so a node already live counts as `already`, not an
## error.
func install_catalog(rows: Array) -> Dictionary:
	var report := {"installed": 0, "already": 0, "refused": []}
	var refused: Array = report["refused"]
	var ds = get_node_or_null("/root/DataService")
	for index in rows.size():
		var raw = rows[index]
		if not (raw is Dictionary):
			refused.append("#%d: not-a-row" % index)
			continue
		var row: Dictionary = raw
		var nid := str(row.get("id", "")).strip_edges()
		if nid.is_empty():
			refused.append("#%d: no-id" % index)
			continue
		if _catalog_loot.has(nid):
			report["already"] = int(report["already"]) + 1
			continue
		var item_id := str(row.get("item_id", "")).strip_edges()
		if ds == null or not ds.has_method("get_item") or ds.get_item(item_id) == null:
			refused.append("%s: unknown-item '%s'" % [nid, item_id])
			continue
		var loot_id := str(row.get("loot_table_id", "")).strip_edges()
		if LootTableResolver.load_table(loot_id) == null:
			refused.append("%s: unknown-loot-table '%s'" % [nid, loot_id])
			continue
		var zone_id := str(row.get("zone_id", "")).strip_edges()
		var anchor_v: Variant = RegionPins.landmark_direction(zone_id)
		if not (anchor_v is Vector3):
			refused.append("%s: unknown-zone '%s' (no region pin)" % [nid, zone_id])
			continue
		var offset_v: Variant = row.get("offset_m", null)
		if not (offset_v is Vector3):
			refused.append("%s: no-offset" % nid)
			continue
		var kind := str(row.get("kind", "node")).strip_edges()
		if not ["node", "cache"].has(kind):
			refused.append("%s: unknown-kind '%s'" % [nid, kind])
			continue
		var hazard := str(row.get("requires_hazard", "")).strip_edges()
		if hazard != "" and not WorldHazard.is_hazard(hazard):
			refused.append("%s: unknown-hazard '%s'" % [nid, hazard])
			continue
		var faction_id := str(row.get("requires_faction", "")).strip_edges()
		if faction_id != "":
			if ds == null or not ds.has_method("get_faction") or ds.get_faction(faction_id) == null:
				refused.append("%s: unknown-faction '%s'" % [nid, faction_id])
				continue
		var min_rank := int(row.get("min_faction_rank", 0))
		if min_rank < 0 or (min_rank > 0 and faction_id == ""):
			refused.append("%s: bad-faction-rank %d" % [nid, min_rank])
			continue
		var ward_v: Variant = row.get("min_hazard_ward", 0.0)
		if not (ward_v is int or ward_v is float):
			refused.append("%s: bad-min-hazard-ward '%s'" % [nid, str(ward_v)])
			continue
		var min_ward := float(ward_v)
		if min_ward < 0.0 or min_ward > 0.9:
			refused.append("%s: bad-min-hazard-ward %s" % [nid, str(min_ward)])
			continue
		if min_ward > 0.0 and hazard == "":
			refused.append("%s: min-hazard-ward-without-hazard" % nid)
			continue
		var offset: Vector3 = offset_v
		var anchor: Vector3 = (anchor_v as Vector3).normalized()
		var pos: Vector3 = ZoneSpawnerRef.planar_to_surface(offset, anchor, ZoneSpawnerRef.world_radius())
		var registered := register_node(nid, zone_id, item_id, pos,
			int(row.get("quantity", 1)), float(row.get("respawn_sec", 0.0)),
			float(row.get("min_depth_m", 0.0)), float(row.get("max_depth_m", 0.0)), {
				"kind": kind,
				"display_name": str(row.get("display_name", item_id)),
				"requires_hazard": hazard,
				"min_hazard_ward": min_ward,
				"requires_faction": faction_id,
				"min_faction_rank": min_rank,
			})
		if registered.is_empty():
			refused.append("%s: refused-registration" % nid)
			continue
		_catalog_loot[nid] = loot_id
		report["installed"] = int(report["installed"]) + 1
	if not refused.is_empty():
		GameLog.warn("HarvestService: harvest catalog refused %s" % str(refused))
	return report


## The loot table a node's authored row named ("" for a runtime-registered
## node). The one read a gate or a panel needs to see the table is not orphaned.
func loot_table_for(node_id: String) -> String:
	return str(_catalog_loot.get(str(node_id), ""))


## A copy of one live node's record (zone, yield, position, respawn, band).
func node_record(node_id: String) -> Dictionary:
	var node: Dictionary = _nodes.get(str(node_id), {})
	return node.duplicate(true)


## The harvest: one gate chain, same shape as every other service
## answer {ok, message}. Depletes the node, grants the item through
## the purse, writes the world delta with provenance.
func harvest(player_id: String, node_id: String) -> Dictionary:
	var pid := str(player_id).strip_edges()
	var nid := str(node_id).strip_edges()
	if pid.is_empty() or not _nodes.has(nid):
		return {"ok": false, "reason": "unknown_node"}
	var node: Dictionary = _nodes[nid]
	# THE DEPTH BAND LAW (S14.7): a depth-banded node yields only to a
	# body truly sampling inside its band. The actor's position is the
	# BODY truth (PlayerManager -- local body, the same duck the world
	# wiring will walk), the sampler is OceanService's own discipline
	# (plane OR radial waterline; the world sea measures radial). No
	# body / no sample / a dry or rock sample refuses BY NAME, fail
	# closed: the deep garden cannot be taken blind from the shore.
	var band_min: float = float(node.get("min_depth_m", 0.0))
	var band_max: float = float(node.get("max_depth_m", 0.0))
	if band_min > 0.0 or band_max > 0.0:
		var depth: float = _actor_depth(pid)
		if depth < 0.0:
			return {"ok": false, "reason": "not_in_water"}
		if depth < band_min:
			return {"ok": false, "reason": "too_shallow", "depth_m": snappedf(depth, 0.1)}
		if band_max > 0.0 and depth > band_max:
			return {"ok": false, "reason": "too_deep", "depth_m": snappedf(depth, 0.1)}
	# A cache's authored seal: a focused biome hazard ward, or standing with a
	# faction. The threshold is what makes the seal mean something: a general
	# tablet (0.04-0.07 against a hazard it does not focus) is below it, while
	# the focused tablet (0.14+) clears it. The old > 0.0 check let the starter
	# Wayfarer tablet open every hazard cache for free.
	var hazard := str(node.get("requires_hazard", ""))
	if hazard != "":
		var body = _actor_body(pid)
		var ward: float = WorldHazard.ward_for(body, hazard) if body != null else 0.0
		var min_ward := float(node.get("min_hazard_ward", 0.0))
		if body == null or ward <= 0.0 or ward < min_ward:
			return {"ok": false, "reason": "hazard_ward_required", "hazard": hazard,
				"ward": snappedf(ward, 0.01), "min_ward": min_ward}
	var faction_id := str(node.get("requires_faction", ""))
	var min_rank := int(node.get("min_faction_rank", 0))
	if faction_id != "" and min_rank > 0:
		var fm = get_node_or_null("/root/FactionManager")
		if fm == null or not fm.has_method("rank_index") or not fm.has_method("get_reputation"):
			return {"ok": false, "reason": "faction_rank_required", "faction_id": faction_id, "min_rank": min_rank}
		var rep := int(fm.get_reputation(pid, faction_id))
		var cur_rank := int(fm.rank_index(faction_id, rep))
		if cur_rank < min_rank:
			return {"ok": false, "reason": "faction_rank_required", "faction_id": faction_id,
				"min_rank": min_rank, "rank": cur_rank}
	var now := _unix_now()
	var until: float = float(node.get("depleted_until", 0.0))
	if until > 0.0 and now < until:
		return {"ok": false, "reason": "depleted", "respawn_in": until - now}
	if QoSService and QoSService.has_method("rate_limit") and not QoSService.rate_limit(pid, "harvest"):
		return {"ok": false, "reason": "rate_limited"}

	# The grant rides the lawful purse chain. A citizen with no bag
	# (deep script mode, logged-out) is refused -- the world does not
	# drop items into the void.
	var inv = _purse(pid)
	if inv == null or not inv.has_method("add_item"):
		return {"ok": false, "reason": "no_inventory"}
	var item = DataService.get_item(str(node["item_id"]))
	if item == null:
		return {"ok": false, "reason": "unknown_item"}
	var qty: int = maxi(1, int(node.get("quantity", 1)))
	if not inv.add_item(item, qty):
		return {"ok": false, "reason": "inventory_full"}

	# The authored table is the EXTRA, not a replacement: the row's item and
	# quantity are the guaranteed yield (a seam always pays its ore), and the
	# table rolls through the SAME purse right behind it. A node with no table
	# behaves exactly as it did before there were tables at all.
	var bonus: Dictionary = _roll_bonus(inv, nid)

	# Deplete + provenance delta (actor = harvester, epoch = sky clock).
	node["depleted_until"] = now + float(node.get("respawn_sec", 0.0))
	node["last_harvester"] = pid
	# Each depletion gets its own generation: a node harvested again before
	# its first interval elapses must not be freed early by the older timer.
	node["respawn_gen"] = int(node.get("respawn_gen", 0)) + 1
	_write_delta(nid, node, pid, false)
	_schedule_respawn(nid, float(node.get("respawn_sec", 0.0)), int(node["respawn_gen"]))

	node_state_changed.emit(nid, true)
	harvest_completed.emit(pid, nid, str(node["item_id"]), qty)
	GameLog.info("HarvestService: %s harvested %s (%s x%d, table %s -> %d bonus)" % [
		pid, nid, str(node["item_id"]), qty, str(bonus.get("loot_table", "")),
		(bonus.get("items", []) as Array).size()])
	return {"ok": true, "item_id": str(node["item_id"]), "quantity": qty,
		"kind": str(node.get("kind", "node")),
		"display_name": str(node.get("display_name", node["item_id"])),
		"loot_table": str(bonus.get("loot_table", "")),
		"bonus": bonus.get("items", []),
		"gold": int(bonus.get("gold", 0))}

## The table's roll, granted through the one purse chain. Returns
## {loot_table, items, gold}: `loot_table` is "" for a node whose row named no
## table (the pre-table behaviour), and every item entry is what the bag
## actually took (a full bag skips a bonus, it never drops the base yield).
func _roll_bonus(inv, nid: String) -> Dictionary:
	var out := {"loot_table": "", "items": [], "gold": 0}
	var loot_id := loot_table_for(nid)
	if loot_id.is_empty():
		return out
	var table = LootTableResolver.load_table(loot_id)
	if table == null:
		return out
	var roll: Dictionary = table.roll_drop()
	out["loot_table"] = loot_id
	var ds = get_node_or_null("/root/DataService")
	for entry in (roll.get("items", []) as Array):
		if not (entry is Dictionary):
			continue
		var iid := str((entry as Dictionary).get("item_id", ""))
		var qty := maxi(1, int((entry as Dictionary).get("quantity", 1)))
		if iid.is_empty() or ds == null or not ds.has_method("get_item"):
			continue
		var item = ds.get_item(iid)
		if item == null:
			continue
		if inv.add_item(item, qty):
			(out["items"] as Array).append({"item_id": iid, "quantity": qty})
	var currency: Dictionary = roll.get("currency", {})
	var gold := int(currency.get("gold", 0))
	if gold > 0 and inv.has_method("add_gold"):
		inv.add_gold(gold)
		out["gold"] = gold
	return out


## Node state reads (UI + tests).
func is_depleted(node_id: String) -> bool:
	var node: Dictionary = _nodes.get(str(node_id), {})
	var until: float = float(node.get("depleted_until", 0.0))
	return until > 0.0 and _unix_now() < until

func respawn_in(node_id: String) -> float:
	var node: Dictionary = _nodes.get(str(node_id), {})
	var until: float = float(node.get("depleted_until", 0.0))
	var left := until - _unix_now()
	return left if left > 0.0 else 0.0

func node_ids() -> Array:
	return _nodes.keys()

## Test/dev hook: force a node ready now (the probe's clock hand).
## It is a respawn in every way a listener can see: the world gives the node
## back, so the drawn face must come with it.
func force_ready(node_id: String) -> void:
	var node: Dictionary = _nodes.get(str(node_id), {})
	if node.is_empty():
		return
	var was_depleted: bool = float(node.get("depleted_until", 0.0)) > _unix_now()
	node["depleted_until"] = 0.0
	if was_depleted:
		# The clock hand is a respawn in every way the LEDGER can see too: a
		# saved depletion must not come back after the world already freed it.
		_write_delta(str(node_id), node, "world", true)
		node_state_changed.emit(str(node_id), false)
		node_respawned.emit(str(node_id))

## Respawn = the world gives back. The delta ERASES (cleared record:
## the audit keeps who took it and when it returned).
func _schedule_respawn(nid: String, respawn_sec: float, generation: int = 0) -> void:
	if respawn_sec <= 0.0:
		return
	var tree := get_tree()
	if tree == null:
		return
	tree.create_timer(respawn_sec).timeout.connect(func():
		var node: Dictionary = _nodes.get(nid, {})
		if node.is_empty():
			return
		# ONE giving-back per depletion: an older timer (the node was
		# harvested again before its first interval elapsed) must not clear
		# the fresh depletion, and a node the clock hand already freed must
		# not be freed twice.
		if int(node.get("respawn_gen", 0)) != generation:
			return
		if float(node.get("depleted_until", 0.0)) <= 0.0:
			return
		node["depleted_until"] = 0.0
		node["last_harvester"] = ""
		_write_delta(nid, node, "world", true)
		node_state_changed.emit(nid, false)
		node_respawned.emit(nid))

## The one-book write: same chain as the door. world_id comes from
## the node's registration (ZoneData truth, cached at register).
func _write_delta(nid: String, node: Dictionary, actor: String, cleared: bool) -> void:
	var ws = _world_state_ledger()
	if ws == null:
		return  # deep script mode: the world still gives, the ledger skips
	var epoch: float = -1.0
	if SignService != null and SignService.has_method("sky_epoch_days"):
		epoch = SignService.sky_epoch_days()
	var key := "harvest/%s" % nid
	if cleared:
		ws.erase_world_state(str(node["world_id"]), key, actor, epoch)
	else:
		ws.set_world_state(str(node["world_id"]), key, {
			"depleted": true,
			"item_id": str(node["item_id"]),
			"qty": maxi(1, int(node.get("quantity", 1))),
			# The save: when the world gives this node back, and which
			# depletion owns that promise (a stale timer must not clear a
			# fresh one after a reload either).
			"until": float(node.get("depleted_until", 0.0)),
			"respawn_sec": float(node.get("respawn_sec", 0.0)),
			"gen": int(node.get("respawn_gen", 0)),
		}, actor, epoch)

## The one save door: the same world-state ledger every other world delta
## rides. Null in deep script mode (no projection), which means the world still
## gives and the ledger skips -- never a second store.
func _world_state_ledger():
	var proj = get_node_or_null("/root/WorldStateProjection")
	if proj == null or not proj.has_method("world_state"):
		return null
	return proj.world_state()


## Adopt a saved depletion at registration. Three honest outcomes, each keyed
## off the record's own ready-at: still ahead -> the node comes back DEPLETED
## with its remaining interval re-armed; already passed (or a record with no
## ready-at, written before this law) -> the node comes back READY and the
## ledger is cleared by name; no record (or a cleared one) -> ready, untouched.
func _restore_from_world(nid: String, node: Dictionary) -> void:
	var ws = _world_state_ledger()
	if ws == null:
		return
	var world_id := str(node.get("world_id", WORLD_DEFAULT))
	var key := "harvest/%s" % nid
	var saved: Dictionary = ws.get_world_state(world_id, key)
	if saved.is_empty():
		return
	var payload_v: Variant = saved.get("payload", {})
	if not (payload_v is Dictionary):
		return
	var payload: Dictionary = payload_v
	if not bool(payload.get("depleted", false)):
		return
	var until := float(payload.get("until", 0.0))
	var now := _unix_now()
	if until <= 0.0 or until <= now:
		# The ready-at passed while the world was down: the world gives it
		# back, and the auditable cleared record says who did.
		ws.erase_world_state(world_id, key, "world")
		return
	node["depleted_until"] = until
	node["last_harvester"] = str(saved.get("actor", ""))
	node["respawn_gen"] = int(payload.get("gen", 0))
	_schedule_respawn(nid, until - now, int(node["respawn_gen"]))
	node_state_changed.emit(nid, true)


func _purse(player_id: String):
	var inv_svc = get_node_or_null("/root/InventoryService")
	if inv_svc != null and inv_svc.has_method("get_inventory"):
		return inv_svc.get_inventory(player_id)
	return null


## The actor's water depth for the band gate (-1 = cannot judge: no
## local body / no sampler / mismatched id / unresolvable position).
## The body read is DUCK-TYPED (the same "global_position if Node3D
## else position" shape probe bodies present) so no schema tie.
## The live body for a player id (the local body first, then EntityService).
func _actor_body(actor_id: String):
	var pm = get_node_or_null("/root/PlayerManager")
	if pm != null and pm.has_method("get_local_player"):
		var body = pm.get_local_player()
		if body != null and str(body.get("entity_id")) == actor_id:
			return body
	var es = get_node_or_null("/root/EntityService")
	if es != null and es.has_method("get_entity"):
		var ent = es.get_entity(actor_id)
		if ent != null and is_instance_valid(ent):
			return ent
	return null


func _actor_depth(actor_id: String) -> float:
	var osc = get_node_or_null("/root/OceanService")
	if osc == null or not osc.has_method("sample_depth"):
		return -1.0
	var pm = get_node_or_null("/root/PlayerManager")
	if pm == null or not pm.has_method("get_local_player"):
		return -1.0
	var body: Node = pm.get_local_player()
	if body == null or str(body.get("entity_id")) != actor_id:
		return -1.0
	var pos := Vector3(INF, INF, INF)
	if body is Node3D:
		pos = body.global_position
	elif "position" in body:
		pos = body.get("position")
	if not is_finite(pos.x):
		return -1.0
	return float(osc.sample_depth(pos))

func _world_for_zone(zone_id: String) -> String:
	var zm = get_node_or_null("/root/ZoneManager")
	if zm != null and zm.has_method("get_zone"):
		var zone = zm.get_zone(str(zone_id))
		if zone != null and "world_id" in zone and str(zone.world_id) != "":
			return str(zone.world_id)
	return WORLD_DEFAULT

func _unix_now() -> float:
	return float(Time.get_unix_time_from_system())
