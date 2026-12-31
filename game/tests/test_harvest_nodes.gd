# test_harvest_nodes.gd - round 25 lane D: the gatherable nodes are DATA.
#
# The gap this gate closes: `HarvestService.register_node` had no shipped
# caller, so every live node came from a probe. Two authored loot tables
# (`loot_copper_seam`, `loot_salvage_yard`) named no enemy and no node, so
# their rows never rolled -- the vendor shelf was copper's only door.
#
#   A. THE CATALOG IS CONTENT: data/balance/harvest_nodes.tres loads, every row
#      authors the required keys, and every row's item and loot table RESOLVE.
#   B. THE ORPHANS ARE NAMED: an installed node names loot_copper_seam and one
#      names loot_salvage_yard (the sweep reddens if either goes orphaned
#      again), and the two sites stand at DIFFERENT points on the shell.
#   C. REFUSALS ARE NAMED: a row with an unknown zone, an unknown item or an
#      unknown loot table is refused by name and registers nothing.
#   D. THE GATHER: the seam pays real copper ore through the purse chain,
#      depletes, refuses a second harvest BY NAME, reports the interval the
#      data authored, and pays again once the clock hand frees it. A hazard
#      cache needs a FOCUSED ward threshold (>= 0.10): the starter/general
#      tablet (0.05) and a cross-domain tablet (0.04) are refused, while the
#      heat/cold focused tablets (0.14) open them.
#   F. THE NODES ARE DRAWN: the view seats one named mesh per live node on the
#      DRAWN surface (record pos + the prop layer's ground_lift), radially,
#      and rebuilding is idempotent. A zero-lift negative control proves the
#      lift is applied rather than baked in.
#   G. THE TABLE ROLLS: harvest() rolls the node's authored loot table through
#      the one purse chain and reports it; the authored item x quantity stays
#      the guaranteed yield, and a table-less node behaves as before.
#   H. THE DRAWN LIFE FOLLOWS THE STATE: a harvested node's mesh hides and the
#      respawn (the timer AND the clock hand) gives it back, a node installed
#      after the build appears through sync() and through the service's own
#      signal, and the gold a roll reports is the gold the purse actually took.
#   I. THE STATE SURVIVES A RELOAD: the depletion delta carries its ready-at,
#      a FRESH service registering the same node comes up depleted with the
#      remaining interval re-armed and the view draws it hidden, a sibling comes
#      up ready, a record whose ready-at already passed comes up ready and is
#      cleared by name, the reload pays no gold, and the deep-garden binder
#      binds ONCE and still shears/grows the plant it watches.
#   E. THE DOOR IS WIRED: the globe boot calls the one install door.
#
# Script mode law: autoloads at runtime (DataService, HarvestService,
# InventoryService, PlayerManager); schema scripts load() in the body.
extends SceneTree

var _fails: int = 0
var _checks: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)


func _run() -> void:
	var ds = root.get_node_or_null("DataService")
	var hs = root.get_node_or_null("HarvestService")
	var inv_svc = root.get_node_or_null("InventoryService")
	var pm = root.get_node_or_null("PlayerManager")
	_check("DataService + HarvestService + InventoryService + PlayerManager present",
		ds != null and hs != null and inv_svc != null and pm != null)
	if ds == null or hs == null or inv_svc == null or pm == null:
		quit(1)
		return
	if not ds._loaded:
		ds.load_all_data()

	var CatalogData = load("res://core/schemas/harvest_catalog_data.gd")
	var Resolver = load("res://core/schemas/loot_table_resolver.gd")
	var Spawner = load("res://core/world/zone_spawner.gd")
	var InvComp = load("res://core/components/inventory_component.gd")

	# ---- A. The catalog is content -----------------------------------------
	var rows: Array = ds.get_harvest_nodes() if ds.has_method("get_harvest_nodes") else []
	_check("the harvest catalog loads from data/balance (%d rows)" % rows.size(), rows.size() >= 2)
	var copper_row: Dictionary = {}
	var salvage_row: Dictionary = {}
	var ember_row: Dictionary = {}
	var missing_keys := []
	var bad_items := []
	var bad_tables := []
	for row in rows:
		if not (row is Dictionary):
			continue
		var r: Dictionary = row
		for key in CatalogData.REQUIRED_KEYS:
			if not r.has(key):
				missing_keys.append("%s.%s" % [str(r.get("id", "?")), key])
		if ds.get_item(str(r.get("item_id", ""))) == null:
			bad_items.append(str(r.get("item_id", "")))
		if Resolver.load_table(str(r.get("loot_table_id", ""))) == null:
			bad_tables.append(str(r.get("loot_table_id", "")))
		if str(r.get("id", "")) == "node_copper_seam":
			copper_row = r
		if str(r.get("id", "")) == "node_salvage_yard":
			salvage_row = r
		if str(r.get("id", "")) == "node_emberreach_iron_seam":
			ember_row = r
	_check("every row authors the required keys (%s)" % str(missing_keys), missing_keys.is_empty())
	_check("every row's item is data truth (%s)" % str(bad_items), bad_items.is_empty())
	_check("every row's loot table RESOLVES (%s)" % str(bad_tables), bad_tables.is_empty())
	_check("the copper seam names loot_copper_seam",
		str(copper_row.get("loot_table_id", "")) == "loot_copper_seam")
	_check("the salvage yard names loot_salvage_yard",
		str(salvage_row.get("loot_table_id", "")) == "loot_salvage_yard")
	_check("the Emberreach seam is gated to the badlands biome zone",
		str(ember_row.get("zone_id", "")) == "zone_biome_badlands_arch"
			and str(ember_row.get("item_id", "")) == "res_iron_ore"
			and str(ember_row.get("loot_table_id", "")) == "loot_pan_dust")
	_check("the catalog authors no absolute world position, only planar metres",
		copper_row.get("offset_m") is Vector3 and salvage_row.get("offset_m") is Vector3)
	var cache_rows: Array = []
	var cache_zones := {}
	var cache_gated := 0
	var cache_bad: Array = []
	for row in rows:
		if not (row is Dictionary):
			continue
		var r: Dictionary = row
		if str(r.get("kind", "node")) != "cache":
			continue
		cache_rows.append(r)
		var cid := str(r.get("id", "?"))
		var cz := str(r.get("zone_id", ""))
		if str(r.get("display_name", "")).strip_edges() == "":
			cache_bad.append("%s: no display_name" % cid)
		if cz == "" or cache_zones.has(cz):
			cache_bad.append("%s: bad or duplicate zone %s" % [cid, cz])
		cache_zones[cz] = cid
		if str(r.get("requires_hazard", "")) != "" or str(r.get("requires_faction", "")) != "":
			cache_gated += 1
		if str(r.get("requires_hazard", "")) != "" and float(r.get("min_hazard_ward", 0.0)) < 0.10:
			cache_bad.append("%s: hazard seal has no focused-ward threshold" % cid)
	_check("the catalog authors a handful of caches across regions (%d)" % cache_rows.size(),
		cache_rows.size() >= 6)
	_check("every cache has a display name, its own zone and real contents (%s)" % str(cache_bad),
		cache_bad.is_empty())
	_check("some caches are sealed by a hazard ward or faction (%d gated)" % cache_gated,
		cache_gated >= 3)

	# ---- B. The orphans are named by installed nodes ------------------------
	var report: Dictionary = {}
	if hs.has_method("install_catalog"):
		report = hs.install_catalog(rows)
	_check("the catalog installs through the one door (%s)" % str(report),
		int(report.get("installed", 0)) >= 3 and (report.get("refused", []) as Array).is_empty())
	_check("the copper seam's node names its table",
		_loot_for(hs, "node_copper_seam") == "loot_copper_seam")
	_check("the salvage yard's node names its table",
		_loot_for(hs, "node_salvage_yard") == "loot_salvage_yard")
	var ids: Array = hs.node_ids() if hs.has_method("node_ids") else []
	_check("all three authored sites are live nodes",
		ids.has("node_copper_seam") and ids.has("node_salvage_yard")
			and ids.has("node_emberreach_iron_seam"))
	var cache_installed := 0
	for raw_cache in cache_rows:
		if ids.has(str((raw_cache as Dictionary).get("id", ""))):
			cache_installed += 1
	_check("all %d authored caches are live nodes too" % cache_rows.size(),
		cache_installed == cache_rows.size())
	var highlands_cache: Dictionary = _record(hs, "cache_highlands_ash_oath")
	_check("a cache keeps its kind, name and faction seal (%s)" % str(highlands_cache),
		str(highlands_cache.get("kind", "")) == "cache"
			and str(highlands_cache.get("display_name", "")) == "Ash Oath Stores"
			and str(highlands_cache.get("requires_faction", "")) == "faction_akkan"
			and int(highlands_cache.get("min_faction_rank", 0)) == 1)
	var again: Dictionary = hs.install_catalog(rows) if hs.has_method("install_catalog") else {}
	_check("installing twice installs nothing twice (%s)" % str(again),
		int(again.get("installed", -1)) == 0 and int(again.get("already", 0)) == rows.size())

	var seam: Dictionary = _record(hs, "node_copper_seam")
	var yard: Dictionary = _record(hs, "node_salvage_yard")
	var seam_pos: Vector3 = seam.get("pos", Vector3.ZERO)
	var yard_pos: Vector3 = yard.get("pos", Vector3.ZERO)
	var shell: float = Spawner.world_radius()
	_check("the seam stands ON the shell, not at the world origin (%.1f m)" % seam_pos.length(),
		seam_pos.length() > shell and seam_pos.length() < shell + 2000.0)
	_check("the yard stands on its own zone's ground (%.1f m from the seam)"
			% seam_pos.distance_to(yard_pos), seam_pos.distance_to(yard_pos) > 100.0)
	_check("each node keeps the zone its row authored",
		str(seam.get("zone_id", "")) == "zone_starter_plains"
		and str(yard.get("zone_id", "")) == "zone_forest_meadow")
	_check("the zone resolves to a world for the delta ledger",
		str(seam.get("world_id", "")) != "" and str(yard.get("world_id", "")) != "")

	# ---- C. Refusals are named ---------------------------------------------
	var base := {
		"id": "node_ghost",
		"zone_id": "zone_starter_plains",
		"item_id": "res_copper_ore",
		"loot_table_id": "loot_copper_seam",
		"offset_m": Vector3(5, 0, 5),
		"quantity": 1,
		"respawn_sec": 60.0,
	}
	var bad_zone := base.duplicate(true)
	bad_zone["zone_id"] = "zone_nowhere"
	var bad_item := base.duplicate(true)
	bad_item["item_id"] = "res_not_a_real_item"
	var bad_table := base.duplicate(true)
	bad_table["loot_table_id"] = "loot_not_a_real_table"
	var no_id := base.duplicate(true)
	no_id["id"] = ""
	var bad_kind := base.duplicate(true)
	bad_kind["id"] = "node_ghost_kind"
	bad_kind["kind"] = "chest_of_holding"
	var bad_hazard := base.duplicate(true)
	bad_hazard["id"] = "node_ghost_hazard"
	bad_hazard["kind"] = "cache"
	bad_hazard["requires_hazard"] = "not_a_hazard"
	var bad_faction := base.duplicate(true)
	bad_faction["id"] = "node_ghost_faction"
	bad_faction["kind"] = "cache"
	bad_faction["requires_faction"] = "faction_missing"
	var bad_ward_no_hazard := base.duplicate(true)
	bad_ward_no_hazard["id"] = "node_ghost_ward_unsealed"
	bad_ward_no_hazard["kind"] = "cache"
	bad_ward_no_hazard["min_hazard_ward"] = 0.10
	var bad_ward_range := base.duplicate(true)
	bad_ward_range["id"] = "node_ghost_ward_range"
	bad_ward_range["kind"] = "cache"
	bad_ward_range["requires_hazard"] = "heat"
	bad_ward_range["min_hazard_ward"] = 1.5
	var refuse_zone: Dictionary = hs.install_catalog([bad_zone]) if hs.has_method("install_catalog") else {}
	var refuse_item: Dictionary = hs.install_catalog([bad_item]) if hs.has_method("install_catalog") else {}
	var refuse_table: Dictionary = hs.install_catalog([bad_table]) if hs.has_method("install_catalog") else {}
	var refuse_id: Dictionary = hs.install_catalog([no_id]) if hs.has_method("install_catalog") else {}
	var refuse_kind: Dictionary = hs.install_catalog([bad_kind]) if hs.has_method("install_catalog") else {}
	var refuse_hazard: Dictionary = hs.install_catalog([bad_hazard]) if hs.has_method("install_catalog") else {}
	var refuse_faction: Dictionary = hs.install_catalog([bad_faction]) if hs.has_method("install_catalog") else {}
	var refuse_ward_unsealed: Dictionary = hs.install_catalog([bad_ward_no_hazard]) if hs.has_method("install_catalog") else {}
	var refuse_ward_range: Dictionary = hs.install_catalog([bad_ward_range]) if hs.has_method("install_catalog") else {}
	_check("an unknown zone is refused by name (%s)" % str(refuse_zone.get("refused", [])),
		int(refuse_zone.get("installed", -1)) == 0 and _refused_with(refuse_zone, "unknown-zone"))
	_check("an unknown item is refused by name (%s)" % str(refuse_item.get("refused", [])),
		int(refuse_item.get("installed", -1)) == 0 and _refused_with(refuse_item, "unknown-item"))
	_check("an unknown loot table is refused by name (%s)" % str(refuse_table.get("refused", [])),
		int(refuse_table.get("installed", -1)) == 0 and _refused_with(refuse_table, "unknown-loot-table"))
	_check("a row with no id is refused by name (%s)" % str(refuse_id.get("refused", [])),
		int(refuse_id.get("installed", -1)) == 0 and _refused_with(refuse_id, "no-id"))
	_check("a cache with an unknown kind is refused by name (%s)" % str(refuse_kind.get("refused", [])),
		int(refuse_kind.get("installed", -1)) == 0 and _refused_with(refuse_kind, "unknown-kind"))
	_check("a cache with an unknown hazard is refused by name (%s)" % str(refuse_hazard.get("refused", [])),
		int(refuse_hazard.get("installed", -1)) == 0 and _refused_with(refuse_hazard, "unknown-hazard"))
	_check("a cache with an unknown faction is refused by name (%s)" % str(refuse_faction.get("refused", [])),
		int(refuse_faction.get("installed", -1)) == 0 and _refused_with(refuse_faction, "unknown-faction"))
	_check("a ward threshold without a hazard seal is refused by name (%s)" % str(refuse_ward_unsealed.get("refused", [])),
		int(refuse_ward_unsealed.get("installed", -1)) == 0 and _refused_with(refuse_ward_unsealed, "min-hazard-ward-without-hazard"))
	_check("an out-of-range ward threshold is refused by name (%s)" % str(refuse_ward_range.get("refused", [])),
		int(refuse_ward_range.get("installed", -1)) == 0 and _refused_with(refuse_ward_range, "bad-min-hazard-ward"))
	var after: Array = hs.node_ids() if hs.has_method("node_ids") else []
	_check("a refused row registers nothing (ghost absent)", not after.has("node_ghost"))

	# ---- D. The gather ------------------------------------------------------
	var body_script := GDScript.new()
	body_script.source_code = "extends Node3D\nvar entity_id: String = \"hn_gatherer\"\nvar wards: Dictionary = {}\nfunc get_world_ward(h: String) -> float:\n\treturn float(wards.get(h, 0.0))\n"
	body_script.reload()
	var body: Node3D = body_script.new()
	root.add_child(body)
	pm.set_local_player(body)
	body.global_position = seam_pos
	var bag = InvComp.new()
	bag.set_owner_id("hn_gatherer")
	inv_svc.register_inventory("hn_gatherer", bag)

	var first: Dictionary = hs.harvest("hn_gatherer", "node_copper_seam")
	_check("the seam pays its authored item (%s)" % str(first),
		bool(first.get("ok", false)) and str(first.get("item_id", "")) == "res_copper_ore")
	# The table's roll rides on top, so the bag holds AT LEAST the authored
	# base yield (the base is still guaranteed; a bonus can add more).
	_check("the authored base ore lands in the purse (%d)" % _count_id(bag, "res_copper_ore"),
		int(copper_row.get("quantity", 0)) >= 1
		and _count_id(bag, "res_copper_ore") >= int(copper_row.get("quantity", 0)))
	_check("the node depletes", hs.is_depleted("node_copper_seam"))
	var second: Dictionary = hs.harvest("hn_gatherer", "node_copper_seam")
	_check("a second harvest before the interval is refused BY NAME (%s)"
			% str(second.get("reason", "")), str(second.get("reason", "")) == "depleted")
	var wait: float = float(second.get("respawn_in", -1.0))
	_check("the refusal carries the wait the DATA authored (%.1f s)" % wait,
		wait > 0.0
		and absf(wait - float(copper_row.get("respawn_sec", 0.0))) < 1.5)
	_check("the node keeps the data's interval (%s s)" % str(seam.get("respawn_sec", -1.0)),
		absf(float(seam.get("respawn_sec", -1.0)) - float(copper_row.get("respawn_sec", 0.0))) < 0.001)
	# The clock hand the service ships for exactly this (its own test/dev hook):
	# no sleeping, and the timed path is the service's, not this gate's.
	hs.force_ready("node_copper_seam")
	var third: Dictionary = hs.harvest("hn_gatherer", "node_copper_seam")
	_check("freed by the clock hand, the seam pays again",
		bool(third.get("ok", false)) and _count_id(bag, "res_copper_ore") >=
			int(copper_row.get("quantity", 1)) * 2)
	_check("the node still names its table after a gather",
		_loot_for(hs, "node_copper_seam") == "loot_copper_seam")

	# ---- D2. Cache seals: hazard ward and faction standing ------------------
	var wayfarer_tab = ds.get_item("acc_tablet_wayfarer")
	var ember_tab = ds.get_item("acc_tablet_ember")
	var rime_tab = ds.get_item("acc_tablet_rime")
	_check("real tablet data: starter general %.2f and cross-domain %.2f fail the 0.10 gate; focused Ember heat %.2f / Rime cold %.2f pass" % [
			wayfarer_tab.get_world_ward("heat") if wayfarer_tab != null else -1.0,
			ember_tab.get_world_ward("cold") if ember_tab != null else -1.0,
			ember_tab.get_world_ward("heat") if ember_tab != null else -1.0,
			rime_tab.get_world_ward("cold") if rime_tab != null else -1.0],
		wayfarer_tab != null and ember_tab != null and rime_tab != null
			and wayfarer_tab.get_world_ward("heat") < 0.10
			and ember_tab.get_world_ward("cold") < 0.10
			and ember_tab.get_world_ward("heat") >= 0.10
			and rime_tab.get_world_ward("cold") >= 0.10)
	var unwarded: Dictionary = hs.harvest("hn_gatherer", "cache_emberreach_warden")
	_check("a heat-sealed cache refuses an unwarded body by name (%s)" % str(unwarded),
		not bool(unwarded.get("ok", true)) and str(unwarded.get("reason", "")) == "hazard_ward_required"
			and str(unwarded.get("hazard", "")) == "heat")
	body.wards["heat"] = 0.05
	var general_ward: Dictionary = hs.harvest("hn_gatherer", "cache_emberreach_warden")
	_check("a general 0.05 ward is refused by the focused seal (%s)" % str(general_ward),
		not bool(general_ward.get("ok", true)) and str(general_ward.get("reason", "")) == "hazard_ward_required"
			and float(general_ward.get("ward", -1.0)) < 0.10 and float(general_ward.get("min_ward", 0.0)) >= 0.10)
	body.wards["heat"] = 0.04
	var cross_domain: Dictionary = hs.harvest("hn_gatherer", "cache_emberreach_warden")
	_check("a cross-domain 0.04 ward is refused by the focused seal (%s)" % str(cross_domain),
		not bool(cross_domain.get("ok", true)) and str(cross_domain.get("reason", "")) == "hazard_ward_required")
	body.wards["heat"] = 0.14
	var warded: Dictionary = hs.harvest("hn_gatherer", "cache_emberreach_warden")
	_check("wearing a focused heat ward opens the cache and pays its contents (%s)" % str(warded),
		bool(warded.get("ok", false)) and str(warded.get("kind", "")) == "cache"
			and str(warded.get("display_name", "")) == "Emberreach Ward-Cache"
			and _count_id(bag, "res_iron_grit") >= 1)
	# Cold seal: same threshold, wrong element remains refused, focused Rime opens.
	body.wards["cold"] = 0.05
	var cold_general: Dictionary = hs.harvest("hn_gatherer", "cache_pale_cairn_offering")
	_check("the cold seal refuses a general 0.05 ward (%s)" % str(cold_general),
		not bool(cold_general.get("ok", true)) and str(cold_general.get("reason", "")) == "hazard_ward_required"
			and str(cold_general.get("hazard", "")) == "cold")
	body.wards["cold"] = 0.14
	var cold_warded: Dictionary = hs.harvest("hn_gatherer", "cache_pale_cairn_offering")
	_check("wearing a focused cold ward opens the cold cache (%s)" % str(cold_warded),
		bool(cold_warded.get("ok", false)) and str(cold_warded.get("kind", "")) == "cache"
			and _count_id(bag, "res_moon_dust") >= 1)
	body.wards.erase("cold")
	var fm = root.get_node_or_null("FactionManager")
	if fm != null and fm.has_method("set_reputation"):
		fm.set_reputation("hn_gatherer", "faction_akkan", 0)
		var low_rank: Dictionary = hs.harvest("hn_gatherer", "cache_highlands_ash_oath")
		_check("a faction-sealed cache refuses a neutral body by name (%s)" % str(low_rank),
			not bool(low_rank.get("ok", true)) and str(low_rank.get("reason", "")) == "faction_rank_required"
				and str(low_rank.get("faction_id", "")) == "faction_akkan")
		fm.set_reputation("hn_gatherer", "faction_akkan", 100)
		var trusted: Dictionary = hs.harvest("hn_gatherer", "cache_highlands_ash_oath")
		_check("earning the faction's first rank opens the cache (%s)" % str(trusted),
			bool(trusted.get("ok", false)) and _count_id(bag, "res_slag") >= 1)
		fm.set_reputation("hn_gatherer", "faction_akkan", 0)

	# ---- F. The nodes are drawn --------------------------------------------
	var View = load("res://scenes/worlds/harvest_nodes_view.gd")
	_check("the node view script loads", View != null)
	var holder := Node3D.new()
	holder.name = "HarvestViewProbe"
	root.add_child(holder)
	var lift := 0.52
	var view_root: Node3D = View.build(holder, hs, lift) if View != null else null
	_check("the view root builds under the world parent (HarvestNodes)",
		view_root != null and view_root.name == "HarvestNodes")
	var drew_ids: Array = hs.node_ids() if hs.has_method("node_ids") else []
	_check("the view root holds the live nodes (%d vs %d)" % [
			view_root.get_child_count() if view_root != null else -1, drew_ids.size()],
		view_root != null and view_root.get_child_count() == drew_ids.size())
	var mesh_bad: Array = []
	var seat_bad: Array = []
	var orient_bad: Array = []
	for raw_id in drew_ids:
		var nid := str(raw_id)
		var drawn: Node = view_root.get_node_or_null(nid) if view_root != null else null
		if drawn == null or not (drawn is MeshInstance3D) or (drawn as MeshInstance3D).mesh == null:
			mesh_bad.append(nid)
			continue
		var rec: Dictionary = _record(hs, nid)
		var pos: Vector3 = rec.get("pos", Vector3.ZERO)
		var want: Vector3 = pos.normalized() * (pos.length() + lift)
		if (drawn as Node3D).position.distance_to(want) > 0.1:
			seat_bad.append("%s %.3f" % [nid, (drawn as Node3D).position.distance_to(want)])
		var up: Vector3 = (drawn as Node3D).transform.basis.y.normalized()
		if up.dot(pos.normalized()) < 0.99:
			orient_bad.append(nid)
	_check("every live node is a real mesh (%s)" % str(mesh_bad), mesh_bad.is_empty())
	_check("every drawn node sits on the DRAWN surface (record + ground_lift) (%s)" % str(seat_bad),
		seat_bad.is_empty())
	_check("every drawn node stands radially out of the ground (%s)" % str(orient_bad),
		orient_bad.is_empty())
	# Negative control: with NO lift the seats fall back to the record point --
	# this proves the lift is applied, not a constant baked into the view.
	var flat_root: Node3D = View.build(holder, hs, 0.0) if View != null else null
	var flat_bad: Array = []
	for raw_id in drew_ids:
		var nid2 := str(raw_id)
		var flat: Node = flat_root.get_node_or_null(nid2) if flat_root != null else null
		if flat == null:
			flat_bad.append(nid2)
			continue
		var rec2: Dictionary = _record(hs, nid2)
		var pos2: Vector3 = rec2.get("pos", Vector3.ZERO)
		if (flat as Node3D).position.distance_to(pos2) > 0.1:
			flat_bad.append(nid2)
	_check("negative control: ground_lift 0 seats on the record point (%s)" % str(flat_bad),
		flat_root != null and flat_bad.is_empty())
	var rebuilt: Node3D = View.build(holder, hs, lift) if View != null else null
	_check("rebuilding the view is idempotent (%d root children)" %
			(rebuilt.get_child_count() if rebuilt != null else -1),
		rebuilt != null and rebuilt.get_child_count() == drew_ids.size()
		and holder.get_child_count() == 1)

	# ---- G. The authored table rolls ---------------------------------------
	hs.force_ready("node_copper_seam")
	var rolled: Dictionary = hs.harvest("hn_gatherer", "node_copper_seam")
	var bonus: Array = rolled.get("bonus", [])
	_check("the harvest names the table it rolled (%s)" % str(rolled.get("loot_table", "")),
		bool(rolled.get("ok", false)) and str(rolled.get("loot_table", "")) == "loot_copper_seam")
	# The table authors min_items_dropped = 1, so its floor guarantees at least
	# one pick on every roll -- the bonus can never be empty here.
	_check("the table pays at least its authored floor (%d bonus)" % bonus.size(),
		bonus.size() >= 1)
	var bonus_bad: Array = []
	for entry in bonus:
		if not (entry is Dictionary):
			bonus_bad.append(str(entry))
			continue
		var entry_dict: Dictionary = entry
		var iid := str(entry_dict.get("item_id", ""))
		var qty := maxi(1, int(entry_dict.get("quantity", 1)))
		if ds.get_item(iid) == null or _count_id(bag, iid) < qty:
			bonus_bad.append(iid)
	_check("every rolled bonus is data truth and landed in the purse (%s)" % str(bonus_bad),
		bonus_bad.is_empty())
	_check("the answer reports the rolled gold (>= 0)", int(rolled.get("gold", -1)) >= 0)
	# A node with no authored table keeps the pre-table answer exactly.
	var bare_id: String = hs.register_node("node_bare_probe", "zone_starter_plains",
		"res_copper_ore", seam_pos, 1, 0.0)
	var bare: Dictionary = hs.harvest("hn_gatherer", bare_id) if bare_id != "" else {}
	_check("a table-less node still pays its base item and rolls nothing (%s)" % str(bare),
		bare_id != "" and bool(bare.get("ok", false))
		and str(bare.get("loot_table", "")) == ""
		and (bare.get("bonus", []) as Array).is_empty())

	# ---- H. The drawn life follows the node's state -------------------------
	# Both authored sites ready, so a harvest is the ONLY thing that changes a
	# mesh's visibility in this section.
	hs.force_ready("node_copper_seam")
	hs.force_ready("node_salvage_yard")
	var live_view: Node3D = View.build(holder, hs, lift) if View != null else null
	var seam_drawn: Node3D = live_view.get_node_or_null("node_copper_seam") if live_view != null else null
	var yard_drawn: Node3D = live_view.get_node_or_null("node_salvage_yard") if live_view != null else null
	_check("a ready node is drawn visible (seam=%s yard=%s)" % [
			str(seam_drawn.visible if seam_drawn != null else null),
			str(yard_drawn.visible if yard_drawn != null else null)],
		seam_drawn != null and seam_drawn.visible and yard_drawn != null and yard_drawn.visible)
	var seam_wallet: int = inv_svc.get_gold("hn_gatherer")
	var seam_life: Dictionary = hs.harvest("hn_gatherer", "node_copper_seam")
	var gold_delta: int = inv_svc.get_gold("hn_gatherer") - seam_wallet
	_check("harvesting hides exactly that node's mesh (seam=%s yard=%s)" % [
			str(seam_drawn.visible if seam_drawn != null else null),
			str(yard_drawn.visible if yard_drawn != null else null)],
		bool(seam_life.get("ok", false)) and seam_drawn != null and not seam_drawn.visible
		and yard_drawn != null and yard_drawn.visible)
	# The reported gold is a BOOKING, not a note: the purse must move by it.
	_check("the reported gold is the gold the purse took (reported=%d delta=%d)" % [
			int(seam_life.get("gold", -1)), gold_delta],
		gold_delta == int(seam_life.get("gold", -1)))
	hs.force_ready("node_copper_seam")
	_check("the clock hand gives the mesh back (visible=%s depleted=%s)" % [
			str(seam_drawn.visible if seam_drawn != null else null),
			str(hs.is_depleted("node_copper_seam"))],
		seam_drawn != null and seam_drawn.visible and not hs.is_depleted("node_copper_seam"))
	# A node installed after the view was built: sync() is the explicit door.
	var late_id: String = hs.register_node("node_late_probe", "zone_starter_plains",
		"res_copper_ore", yard_pos, 1, 0.0)
	_check("the view exposes the explicit sync() door", live_view != null and live_view.has_method("sync"))
	if live_view != null and live_view.has_method("sync"):
		live_view.call("sync")
	_check("a node installed after the build is drawn by sync() (%d children of %d ids)" % [
			live_view.get_child_count() if live_view != null else -1,
			(hs.node_ids() as Array).size()],
		late_id != "" and live_view != null
		and live_view.get_child_count() == (hs.node_ids() as Array).size()
		and live_view.get_node_or_null(late_id) != null)
	# ... and a node installed with no explicit call: the service's own signal.
	var signal_id: String = hs.register_node("node_signal_probe", "zone_starter_plains",
		"res_copper_ore", yard_pos, 1, 0.0)
	_check("a node installed after the build is drawn by the service signal (%s)" % signal_id,
		signal_id != "" and live_view != null and live_view.get_node_or_null(signal_id) != null)
	# The REAL timed respawn, end to end (a 0.1 s authored interval), so the
	# lifecycle is proven by the service's own timer, not only the clock hand.
	var quick_id: String = hs.register_node("node_quick_probe", "zone_starter_plains",
		"res_copper_ore", yard_pos, 1, 0.1)
	if live_view != null and live_view.has_method("sync"):
		live_view.call("sync")
	var quick_drawn: Node3D = live_view.get_node_or_null(quick_id) if live_view != null else null
	var quick_first: Dictionary = hs.harvest("hn_gatherer", quick_id)
	var quick_hidden: bool = quick_drawn != null and not quick_drawn.visible
	await create_timer(0.4).timeout
	_check("the service's own timer gives the mesh back (hidden=%s now=%s depleted=%s)" % [
			str(quick_hidden), str(quick_drawn.visible if quick_drawn != null else null),
			str(hs.is_depleted(quick_id))],
		bool(quick_first.get("ok", false)) and quick_hidden and quick_drawn != null
		and quick_drawn.visible and not hs.is_depleted(quick_id))
	# The gold booking is provable without waiting on a coin flip: _roll_bonus is
	# the ONE function that books gold, so drive it on a purse that records. 30
	# calls makes "never rolled gold" a 1-in-2^30 event (the table authors a 50%
	# coin), where a single roll would be the weak leg.
	var purse_script := GDScript.new()
	purse_script.source_code = "extends RefCounted\nvar gold: int = 0\nvar items: Array = []\nfunc add_item(item, qty):\n\titems.append([str(item.id), qty])\n\treturn true\nfunc add_gold(amount):\n\tgold += amount\n"
	purse_script.reload()
	var purse = purse_script.new()
	var booking_bad: Array = []
	var gold_seen := 0
	for booking_i in range(30):
		var before_gold: int = int(purse.gold)
		var booked: Dictionary = hs._roll_bonus(purse, "node_copper_seam")
		var moved: int = int(purse.gold) - before_gold
		if moved != int(booked.get("gold", -1)):
			booking_bad.append("%d: booked=%d moved=%d" % [booking_i, int(booked.get("gold", -1)), moved])
		if int(booked.get("gold", 0)) > 0:
			gold_seen += 1
	_check("every booked gold roll moves the purse by exactly what it reports (%s)" % str(booking_bad),
		booking_bad.is_empty())
	_check("the seam really pays gold across 30 rolls (%d of 30; all-zero odds 1 in 2^30)" % gold_seen,
		gold_seen > 0)

	# ---- I. The state survives a reload -------------------------------------
	# The ledger is the save: harvest is a world delta, and the same record a
	# reload reads is the one the depletion wrote. A second, fresh service is
	# the reload -- same ledger, new registry, new record.
	var proj = root.get_node_or_null("WorldStateProjection")
	var ws = proj.world_state() if proj != null and proj.has_method("world_state") else null
	_check("the world-state ledger (the one save door) is readable", ws != null)
	var persist_id: String = hs.register_node("node_persist_seam", "zone_starter_plains",
		"res_copper_ore", seam_pos, 1, 600.0)
	hs.force_ready(persist_id)
	var persist_harvest: Dictionary = hs.harvest("hn_gatherer", persist_id)
	var persist_world := str(_record(hs, persist_id).get("world_id", "main"))
	var saved_delta: Dictionary = ws.get_world_state(persist_world, "harvest/%s" % persist_id) if ws != null else {}
	var saved_payload: Dictionary = saved_delta.get("payload", {}) if saved_delta.get("payload", {}) is Dictionary else {}
	_check("the depletion delta carries its saved ready-at (%s) and generation (%s)" % [
			str(saved_payload.get("until", 0.0)), str(saved_payload.get("gen", -1))],
		bool(persist_harvest.get("ok", false))
		and float(saved_payload.get("until", 0.0)) > 0.0
		and int(saved_payload.get("gen", 0)) > 0)
	var wallet_before_reload: int = inv_svc.get_gold("hn_gatherer")
	var FreshService = load("res://core/services/harvest_service.gd")
	var fresh = FreshService.new()
	fresh.name = "HarvestReloadProbe"
	root.add_child(fresh)
	var sibling_id: String = fresh.register_node("node_persist_yard", "zone_starter_plains",
		"res_copper_ore", yard_pos, 1, 600.0)
	var reload_id: String = fresh.register_node("node_persist_seam", "zone_starter_plains",
		"res_copper_ore", seam_pos, 1, 600.0)
	_check("a fresh service comes up with the saved node still DEPLETED (seam=%s)" % str(fresh.is_depleted(reload_id)),
		reload_id != "" and fresh.is_depleted(reload_id))
	_check("... and re-arms the REMAINING interval (%.1f s of 600)" % fresh.respawn_in(reload_id),
		fresh.respawn_in(reload_id) > 500.0 and fresh.respawn_in(reload_id) <= 600.0)
	_check("a sibling that was never harvested comes up READY",
		sibling_id != "" and not fresh.is_depleted(sibling_id))
	_check("the reload pays no gold (wallet %d -> %d)" % [wallet_before_reload, inv_svc.get_gold("hn_gatherer")],
		inv_svc.get_gold("hn_gatherer") == wallet_before_reload)
	var holder2 := Node3D.new()
	holder2.name = "HarvestReloadViewProbe"
	root.add_child(holder2)
	var reload_view: Node3D = View.build(holder2, fresh, lift) if View != null else null
	var reload_seam: Node3D = reload_view.get_node_or_null(reload_id) if reload_view != null else null
	var reload_yard: Node3D = reload_view.get_node_or_null(sibling_id) if reload_view != null else null
	_check("the reload DRAWS the saved state (seam visible=%s, sibling visible=%s)" % [
			str(reload_seam.visible if reload_seam != null else null),
			str(reload_yard.visible if reload_yard != null else null)],
		reload_seam != null and not reload_seam.visible
		and reload_yard != null and reload_yard.visible)
	# A record whose ready-at passed while the world was down: the node comes
	# back READY, and the ledger now says the WORLD gave it back.
	if ws != null:
		ws.set_world_state(persist_world, "harvest/node_persist_stale", {
			"depleted": true, "item_id": "res_copper_ore", "qty": 1,
			"until": float(Time.get_unix_time_from_system()) - 5.0, "gen": 1,
		}, "hs_human")
	var stale_id: String = fresh.register_node("node_persist_stale", "zone_starter_plains",
		"res_copper_ore", yard_pos, 1, 600.0)
	var stale_record: Dictionary = ws.get_world_state(persist_world, "harvest/node_persist_stale") if ws != null else {}
	var stale_payload: Dictionary = stale_record.get("payload", {}) if stale_record.get("payload", {}) is Dictionary else {}
	_check("a ready-at that already passed comes back READY (stale=%s)" % str(fresh.is_depleted(stale_id)),
		stale_id != "" and not fresh.is_depleted(stale_id))
	_check("... and the ledger records the world giving it back (%s, actor=%s)" % [
			str(stale_payload.get("cleared", false)), str(stale_record.get("actor", ""))],
		bool(stale_payload.get("cleared", false)) and str(stale_record.get("actor", "")) == "world")
	# The deep-garden binder watches the LIVE service and binds once per root:
	# a reload must not stack a second listener, and the plant it watches still
	# shears when taken and grows back on the respawn.
	var Binder = load("res://entities/deep_garden_binder.gd")
	var bind_before: int = hs.get_signal_connection_list("node_respawned").size()
	Binder.bind(root)
	var bind_once: int = hs.get_signal_connection_list("node_respawned").size()
	Binder.bind(root)
	var bind_twice: int = hs.get_signal_connection_list("node_respawned").size()
	_check("the deep-garden binder binds ONCE (%d -> %d -> %d)" % [bind_before, bind_once, bind_twice],
		bind_once == bind_before + 1 and bind_twice == bind_once)
	var grove := Node3D.new()
	grove.name = "PersistGroveProbe"
	grove.add_to_group("deep_garden")
	grove.set_meta("harvest_ids", [persist_id])
	var plant := MeshInstance3D.new()
	plant.name = "Plant0"
	plant.set_meta("plant_k", 0)
	var stump := MeshInstance3D.new()
	stump.name = "Stump0"
	stump.set_meta("plant_k", 0)
	grove.add_child(plant)
	grove.add_child(stump)
	root.add_child(grove)
	Binder.refresh(root)
	_check("a bound grove shears the plant the service says is taken (plant=%s stump=%s)" % [
			str(plant.visible), str(stump.visible)],
		not plant.visible and stump.visible)
	hs.force_ready(persist_id)
	_check("... and the respawn grows it back through the binder's own signal (plant=%s stump=%s)" % [
			str(plant.visible), str(stump.visible)],
		plant.visible and not stump.visible)
	grove.remove_from_group("deep_garden")
	grove.queue_free()
	root.remove_child(fresh)
	fresh.queue_free()
	root.remove_child(holder2)
	holder2.queue_free()

	# ---- E. The door is wired ----------------------------------------------
	var world_src := FileAccess.get_file_as_string("res://scenes/worlds/globe_world.gd")
	_check("the globe boot declares the install door",
		world_src.contains("func _install_authored_harvest("))
	_check("the globe boot CALLS it from _ready",
		world_src.contains("_install_authored_harvest()")
		and world_src.contains("install_catalog("))
	_check("the globe boot builds the drawn view from the renderer's own lift",
		world_src.contains("_install_harvest_view()")
		and world_src.contains("harvest_nodes_view.gd")
		and world_src.contains("prop_layer()")
		and world_src.contains("ground_lift"))

	inv_svc.unregister_inventory("hn_gatherer")

	if _fails == 0:
		print("HARVEST NODES RECEIPT PASSED (%d checks)" % _checks)
		quit(0)
	else:
		push_error("HARVEST NODES RECEIPT FAILED")
		quit(1)


func _loot_for(hs, node_id: String) -> String:
	if hs == null or not hs.has_method("loot_table_for"):
		return ""
	return str(hs.loot_table_for(node_id))


func _record(hs, node_id: String) -> Dictionary:
	if hs == null or not hs.has_method("node_record"):
		return {}
	var rec: Dictionary = hs.node_record(node_id)
	return rec


func _refused_with(report: Dictionary, reason: String) -> bool:
	for entry in (report.get("refused", []) as Array):
		if str(entry).contains(reason):
			return true
	return false


func _count_id(bag, item_id: String) -> int:
	var total := 0
	for slot in bag._inventory:
		if slot != null and str(slot.id) == item_id:
			total += maxi(1, int(slot.current_stack))
	return total
