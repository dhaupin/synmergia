## Receipt: the data-graph table and the residue field set are pinned.
##
## Step 1 of labs/prd-tres.md is the declaration. This test freezes the
## cleaned artifacts so they cannot drift back:
##   - game/data/relations.json: 58 families, 132 edges + 3 path edges + 1 deep edge, exact canonical set
##     (sha256 of the sorted rows) and the dialogue_variants row with no
##     bogus id prefix.
##   - game/core/data/relation_families.gd is the same table the loader reads.
##   - the 14 residue fields: 11 kept (each still wired to a consumer) and
##     3 removed (feeds_thermal_id, deck_visual_id, dungeon_id) with no
##     schema export, record line or relation edge left.
##   - the currency_id split: the LootTable record names its currency once
##     (`currency_id`), currency_drops rows carry only amounts/rates, the
##     edge is loot_tables.currency_id -> currencies, and roll_drop still
##     returns gold under the runtime key "gold".
##   - every .tres-bearing directory under data/ is a declared family.
extends SceneTree

const Families = preload("res://core/data/relation_families.gd")
const DECL_PATH := "res://data/relations.json"
const FAMILY_COUNT := 62
const EDGE_COUNT := 161
const LEAF_COUNT := 100
const FAMILY_HASH := "f413a70347c61b4e56236d847bd3e1546c8c0e1ce8be15009d6bb41d62f1fc53"
## Round 14 added mail_posts delivery/parcel/quest edges and events.affected_zones;
## round 16 added titles.unlock_faction; round 17 adds lore_sources.landmark_id
## and the gliders family schema is GliderData (GliderData extends MountData).
## Round 18 adds gliders.model_path -> models (cuts the 6 glider model leaves)
## and quests.objectives.record_id -> oceans (one swim quest names its pool).
## tea_kelp_broth is linked by the Causeway Reliquary loot table (100 leaves).
## Round 20 adds two literal anchors (lore_sources/worlds.landmark_anchor_id).
const EDGE_HASH := "1900b4051d6b2767f4485bc389292f28995c0481cadeee6485a7b09056eaec21"

const KEPT_RESIDUE := {
	"enemies.secondary_loot_table_id": ["ref", "loot_tables"],
	"spawn_tables.entries.template_id": ["nested", "enemies"],
	"world_content.enemy_batches.template_id": ["nested", "enemies"],
	"world_content.lore.zone_id": ["nested", "zones"],
	"world_content.lore.band_id": ["nested", "biomes"],
	"hordes.boss_template_id": ["ref", "enemies+world_bosses"],
	"world_bosses.boss_template_id": ["ref", "enemies+world_bosses"],
	"hordes.waves.boss_template_id": ["nested", "enemies+world_bosses"],
	"enemies.equipment_ids": ["refs", "weapons+armors"],
	"territories.controller_id": ["ref", "factions"],
	"skills.effects.effect_id": ["nested", "status_effects"],
	"dialogue_variants.dialogue_id": ["ref", "dialogues"],
	"npc.includes.dialogue_id": ["nested", "dialogues"],
	"balance.rolls.roll_id": ["literal", ""],
	"balance.skus.sku_id": ["literal", ""],
	"worlds.terrain_backend_id": ["literal", ""],
	"worlds.landmark_anchor_id": ["literal", ""],
	"lore_sources.landmark_anchor_id": ["literal", ""],
	"zones.horde_config_id": ["ref", "hordes"],
	"factions.rival_faction_id": ["literal", ""],
}

const REMOVED_RESIDUE := {
	"feeds_thermal_id": ["res://core/schemas/thermal_updraft.gd", "res://data/thermals"],
	"deck_visual_id": ["res://core/schemas/road_data.gd", "res://data/roads"],
	"dungeon_id": ["res://core/schemas/gateway_data.gd", "res://data/gateways"],
}

var _checks: int = 0
var _fails: int = 0

func _init() -> void:
	call_deferred("_run")

func _check(label: String, cond: bool) -> void:
	_checks += 1
	if cond:
		print("  PASS " + label)
	else:
		_fails += 1
		print("  FAIL " + label)

func _sorted_hash(lines: Array) -> String:
	lines.sort()
	var blob := ""
	for i in range(lines.size()):
		if i > 0:
			blob += "\n"
		blob += str(lines[i])
	return blob.sha256_text()

func _edge_rows(edges: Array) -> Dictionary:
	var out := {}
	for e in edges:
		var fam := str(e.get("family", ""))
		var field := str(e.get("field", ""))
		var target: Variant = e.get("target", "")
		var target_s := ""
		if target is Array:
			var parts: Array = []
			for t in target:
				parts.append(str(t))
			target_s = "+".join(parts)
		else:
			target_s = str(target)
		out[fam + "." + field] = [str(e.get("kind", "")), target_s, bool(e.get("required", false))]
	return out

func _tres_files_under(path: String, out: Array) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name != "." and name != "..":
			var full := path + "/" + name
			if dir.current_is_dir():
				_tres_files_under(full, out)
			elif name.ends_with(".tres"):
				out.append(full)
		name = dir.get_next()

func _text_has_field(text: String, field: String) -> bool:
	return text.contains("\"" + field + "\"") or text.contains(field + " =")

func _run() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DECL_PATH))
	_check("relations.json parses", parsed is Dictionary)
	if not (parsed is Dictionary):
		_finish()
		return
	var decl: Dictionary = parsed
	var families: Array = decl.get("families", [])
	var edges: Array = []
	edges.append_array(decl.get("edges", []))
	edges.append_array(decl.get("pathEdges", []))
	edges.append_array(decl.get("deepEdges", []))
	var baselines: Array = decl.get("baselines", [])
	var leaves: Array = decl.get("leaves", [])
	_check("relations.json has %d families" % FAMILY_COUNT, families.size() == FAMILY_COUNT)
	_check("relations.json has %d edges" % EDGE_COUNT, edges.size() == EDGE_COUNT)
	_check("relations.json has 0 baselines (last dangling closed)", baselines.size() == 0)
	_check("relations.json declares %d leaves by design" % LEAF_COUNT, leaves.size() == LEAF_COUNT)
	var bad_leaves: Array = []
	for l in leaves:
		if str(l.get("record", "")) == "" or str(l.get("reason", "")).strip_edges() == "":
			bad_leaves.append(l)
	_check("every declared leaf carries a record path and a non-empty reason", bad_leaves.is_empty())
	# Negative control: dropping enemies.skills from the declaration fails the pin.
	var dropped: Array = []
	for e in edges:
		if str(e.get("family", "")) == "enemies" and str(e.get("field", "")) == "skills":
			continue
		dropped.append(e)
	_check("negative control: dropping enemies.skills drops the pinned edge count", dropped.size() == EDGE_COUNT - 1)

	var fam_lines: Array = []
	for f in families:
		fam_lines.append("%s|%s|%s" % [str(f.get("key", "")), str(f.get("schema", "")), str(f.get("idPrefix", ""))])
	_check("the family table matches the pinned set", _sorted_hash(fam_lines) == FAMILY_HASH)
	var edge_lines: Array = []
	for e in edges:
		var target: Variant = e.get("target", "")
		var target_s := ""
		if target is Array:
			var parts: Array = []
			for t in target:
				parts.append(str(t))
			target_s = "+".join(parts)
		else:
			target_s = str(target)
		edge_lines.append("%s.%s|%s|%s|%s" % [
			str(e.get("family", "")), str(e.get("field", "")), str(e.get("kind", "")),
			target_s, "1" if bool(e.get("required", false)) else "0"])
	_check("the edge table matches the pinned set", _sorted_hash(edge_lines) == EDGE_HASH)

	var by_key := {}
	for f in families:
		by_key[str(f.get("key", ""))] = f
	var dv: Dictionary = by_key.get("dialogue_variants", {})
	_check("dialogue_variants is declared with an empty id prefix (filename == id)",
		str(dv.get("schema", "")) == "DialogueVariantData" and str(dv.get("idPrefix", "x")) == "")
	_check("the generated family table has the same count",
		Families.FAMILY_COUNT == FAMILY_COUNT and Families.FAMILIES.size() == FAMILY_COUNT)

	var edge_map := _edge_rows(edges)
	for key in KEPT_RESIDUE:
		var want: Array = KEPT_RESIDUE[key]
		var got: Array = edge_map.get(key, [])
		var is_literal: bool = want[0] == "literal"
		_check("kept residue edge %s -> %s" % [key, want[0]],
			not got.is_empty() and got[0] == want[0] and got[1] == want[1]
			and bool(got[2]) == (not is_literal))

	_check("dialogue variants carry an optional weather_event -> weather_events ref",
		edge_map.get("dialogue_variants.weather_event", []) == ["ref", "weather_events", false])
	_check("dialogue variants carry an optional lore_zone -> zones ref (T126)",
		edge_map.get("dialogue_variants.lore_zone", []) == ["ref", "zones", false])
	_check("dialogue variants carry an optional last_band -> biomes ref (T131)",
		edge_map.get("dialogue_variants.last_band", []) == ["ref", "biomes", false])
	_check("dialogue nodes carry an optional place_id -> zones/biomes nested edge (T151)",
		edge_map.get("dialogues.nodes.place_id", []) == ["nested", "zones+biomes", false])
	_check("dialogue hand-off nodes carry an optional quest_states.quest_id -> quests deep edge (round 24)",
		edge_map.get("dialogues.nodes.quest_states.quest_id", []) == ["nested", "quests", false])
	_check("named NPCs carry an optional faction_id -> factions banner edge (round 23)",
		edge_map.get("npc.faction_id", []) == ["ref", "factions", false])
	_check("quest steps carry an optional record_id -> item/enemy/place/recipe/ocean families nested edge (T156)",
		edge_map.get("quests.objectives.record_id", []) == ["nested", "weapons+armors+accessories+resources+items+consumables+gliders+enemies+zones+biomes+npc+recipes+oceans+lore_sources", false])
	_check("gliders carry a model_path -> models path edge (round 18)",
		edge_map.get("gliders.model_path", []) == ["virtual", "models", true])
	_check("quest records carry an optional faction_reward -> factions ref (T157)",
		edge_map.get("quests.faction_reward", []) == ["ref", "factions", false])
	_check("mail posts carry a literal once-only delivery key (round 14)",
		edge_map.get("mail_posts.delivery_id", []) == ["literal", "", false])
	_check("mail posts carry optional parcel item refs and quest gate (round 14)",
		edge_map.get("mail_posts.parcel.item_id", []) == ["nested", "weapons+armors+accessories+resources+items+consumables+gliders", false]
			and edge_map.get("mail_posts.requires_quest", []) == ["ref", "quests", false])
	_check("events carry optional affected_zones refs (round 14)",
		edge_map.get("events.affected_zones", []) == ["refs", "zones", false])

	_check("currency split: loot_tables.currency_id -> currencies ref",
		edge_map.get("loot_tables.currency_id", []) == ["ref", "currencies", true])
	_check("currency split: old nested edge is gone",
		not edge_map.has("loot_tables.currency_drops.currency_id"))

	var loot_src := FileAccess.get_file_as_string("res://core/schemas/loot_table.gd")
	_check("loot_table schema exports currency_id", loot_src.contains("@export var currency_id: String"))
	_check("loot_table roll_drop reads currency_id, not a row key",
		loot_src.contains("var cid: String = currency_id") and not loot_src.contains("d.get(\"currency_id\""))

	var loot_files: Array = []
	_tres_files_under("res://data/loot_tables", loot_files)
	var split_bad: Array = []
	var carrying := 0
	var non_gold := 0
	var allowed_currencies := ["currency_gold", "currency_conduit_shard"]
	for path in loot_files:
		var rec = load(str(path))
		if rec == null:
			split_bad.append("%s (load failed)" % path)
			continue
		var drops: Array = rec.currency_drops
		if drops.is_empty():
			continue
		carrying += 1
		if str(rec.currency_id) == "currency_conduit_shard":
			non_gold += 1
		if not allowed_currencies.has(str(rec.currency_id)):
			split_bad.append("%s: currency_id='%s'" % [path, str(rec.currency_id)])
		for row in drops:
			if row.has("currency_id"):
				split_bad.append("%s: row still embeds currency_id" % path)
	_check("all 14 currency-carrying loot tables name their currency once on the record (1 conduit shard) and no row embeds it",
		carrying == 14 and non_gold == 1 and split_bad.is_empty())
	if not split_bad.is_empty():
		print("    split issues: " + str(split_bad))

	var wolf = load("res://data/loot_tables/loot_wolf.tres")
	_check("loot_wolf loads", wolf != null)
	if wolf != null:
		wolf.currency_drops[0]["is_guaranteed"] = true
		var rng := RandomNumberGenerator.new()
		rng.seed = 12345
		var rolled: Dictionary = wolf.roll_drop(rng)
		var curr: Dictionary = rolled.get("currency", {})
		_check("roll_drop keeps the runtime key gold (amount in 2..8)",
			curr.has("gold") and int(curr.get("gold", 0)) >= 2 and int(curr.get("gold", 0)) <= 8
			and not curr.has("currency_gold"))

	for field in REMOVED_RESIDUE:
		var spec: Array = REMOVED_RESIDUE[field]
		var schema_src := FileAccess.get_file_as_string(str(spec[0]))
		_check("removed residue %s has no schema export" % field,
			not schema_src.contains("var " + str(field)))
		var files: Array = []
		_tres_files_under(str(spec[1]), files)
		var hits: Array = []
		for path in files:
			if _text_has_field(FileAccess.get_file_as_string(str(path)), str(field)):
				hits.append(path)
		_check("removed residue %s has no record or edge left" % field,
			hits.is_empty() and not edge_map.has("thermals." + str(field))
			and not edge_map.has("roads." + str(field)) and not edge_map.has("gateways." + str(field)))
		if not hits.is_empty():
			print("    stale records: " + str(hits))

	var kept_field_exports := [
		"enemy_data.gd:secondary_loot_table_id", "enemy_data.gd:equipment_ids",
		"territory_data.gd:controller_id", "world_data.gd:terrain_backend_id",
		"zone_data.gd:horde_config_id", "world_boss_data.gd:boss_template_id",
		"horde_data.gd:boss_template_id", "dialogue_variant_data.gd:dialogue_id",
	]
	var missing_exports: Array = []
	for item in kept_field_exports:
		var parts: PackedStringArray = str(item).split(":")
		var src := FileAccess.get_file_as_string("res://core/schemas/" + parts[0])
		if not src.contains("var " + parts[1]):
			missing_exports.append(item)
	_check("kept residue fields stay declared on their schemas", missing_exports.is_empty())

	var declared := {}
	for f in families:
		declared[str(f.get("key", ""))] = true
	var dirs_bad: Array = []
	var data_dir := DirAccess.open("res://data")
	if data_dir != null:
		data_dir.list_dir_begin()
		var dname := data_dir.get_next()
		while dname != "":
			if dname != "." and dname != ".." and data_dir.current_is_dir():
				var files: Array = []
				_tres_files_under("res://data/" + dname, files)
				if not files.is_empty() and not declared.has(dname):
					dirs_bad.append(dname)
			dname = data_dir.get_next()
	_check("every .tres-bearing data directory is a declared family", dirs_bad.is_empty())
	if not dirs_bad.is_empty():
		print("    undeclared dirs: " + str(dirs_bad))

	_finish()

func _finish() -> void:
	print("--- DATA GRAPH RECEIPT: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)
