## Receipt: content ref integrity -- loot-table AND npc-offering item/currency ids resolve.
##
## Guards the exact silent-break class the data layer cannot: a loot entry whose
## item_id names no item (a typo, or a removed item) drops nothing at runtime
## with no error; a currency_id that names no currency is dropped by the
## consumers. Book entries are the one exception -- book_<skill>_<tier> ids are
## runtime-expanded by GroundLootService, so they validate as skill+tier AND
## the skill must be upgradable (the runtime catalog gate; a signature would
## silently drop nothing).
##
## Round 3 adds the families nothing swept: recipes (an input/output id that
## names no item is a recipe nobody can craft, with no error), hordes (a
## template_id that names no enemy empties a wave), weather events (a
## stir_horde_config that names no horde is an event that stirs nothing, and a
## zone_id that names no zone fires where nobody stands), world bosses (a
## boss_template_id or zone_id that resolves to nothing is a boss that never
## exists), and achievements (a target_type that no code path ever reports is
## an achievement that can never advance -- the same dead-write class as a
## settings toggle with no reader).
##
## The npc-offering half guards catalog_items: a vendor entry whose item_id or
## currency_id names nothing is a shop row that can never be bought. The enemy
## half guards loot_table_id / secondary_loot_table_id: a typo'd table id makes
## an enemy silently drop nothing.
extends SceneTree

const GameTier = preload("res://core/schemas/game_tier.gd")
const TIERS: Array = GameTier.NAMES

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

func _run() -> void:
	var ds = root.get_node_or_null("DataService")
	_check("DataService autoload present", ds != null)
	if ds == null:
		quit(1)
		return

	var bad_items: Array = []
	var bad_books: Array = []
	var bad_curr: Array = []
	var tables: int = 0
	var dir := DirAccess.open("res://data/loot_tables")
	if dir == null:
		_check("data/loot_tables exists", false)
		quit(1)
		return
	dir.list_dir_begin()
	var fn := dir.get_next()
	while fn != "":
		if fn.ends_with(".tres"):
			tables += 1
			var t = load("res://data/loot_tables/" + fn)
			if t == null:
				bad_items.append(fn + " (load failed)")
			else:
				for e in t.entries:
					var iid: String = str(e.get("item_id", ""))
					if iid.is_empty():
						if e.has("currency_id"):
							bad_items.append("%s: currency row (currency_id=%s) misplaced in entries; move it to currency_drops" % [fn, str(e.get("currency_id", ""))])
						else:
							bad_items.append("%s: entry with empty item_id" % fn)
						continue
					if iid.begins_with("book_"):
						# book_<skill_id>_<tier> -- tier is the trailing token.
						var parts := iid.split("_")
						var tier: String = parts[parts.size() - 1] if parts.size() > 0 else ""
						var skill_id: String = iid.trim_prefix("book_").trim_suffix("_" + tier)
						# The runtime gate is SkillAcademyService's catalog, which
						# holds UPGRADABLE skills only: create_book returns null
						# for a non-upgradable skill (a signature), so
						# GroundLootService skips the drop with only a warn --
						# the same silent-break class as a phantom item id.
						var sk = ds.get_skill(skill_id) if ds.has_method("get_skill") else null
						var upgradable: bool = sk != null and bool(sk.get("upgradable"))
						if not TIERS.has(tier) or not upgradable:
							bad_books.append("%s: %s" % [fn, iid])
					elif ds.get_item(iid) == null:
						bad_items.append("%s: %s" % [fn, iid])
				# The table names its currency once, as a record id. The runtime
				# alias (loot_table.gd normalizes currency_gold -> gold for the
				# result key) is a READER convenience, not an authoring
				# allowance. Rows carry only amounts; a row that still embeds a
				# currency_id is the old glued shape.
				var tcid: String = str(t.currency_id)
				if not t.currency_drops.is_empty() and tcid.is_empty():
					bad_curr.append("%s: currency_drops with empty table currency_id" % fn)
				if not tcid.is_empty() and ds.get_currency(tcid) == null:
					bad_curr.append("%s: %s" % [fn, tcid])
				for cd in t.currency_drops:
					if cd.has("currency_id"):
						bad_curr.append("%s: currency_drops row embeds currency_id; move it to the table" % fn)
		fn = dir.get_next()

	_check("every loot-table entry item id resolves through DataService (%d tables)" % tables, bad_items.is_empty())
	if not bad_items.is_empty():
		print("    phantom items: " + str(bad_items))
	_check("every runtime book_ entry names a real skill + tier", bad_books.is_empty())
	if not bad_books.is_empty():
		print("    bad books: " + str(bad_books))
	_check("every loot currency id resolves", bad_curr.is_empty())
	if not bad_curr.is_empty():
		print("    phantom currencies: " + str(bad_curr))

	var off_bad_items: Array = []
	var off_bad_curr: Array = []
	var odir := DirAccess.open("res://data/npc_offerings")
	if odir != null:
		odir.list_dir_begin()
		var of := odir.get_next()
		while of != "":
			if of.ends_with(".tres"):
				var o = load("res://data/npc_offerings/" + of)
				if o != null and "catalog_items" in o:
					for it in o.catalog_items:
						var oiid: String = str(it.get("item_id", ""))
						if not oiid.is_empty() and ds.get_item(oiid) == null:
							off_bad_items.append("%s: %s" % [of, oiid])
						var ocid: String = str(it.get("currency_id", ""))
						if not ocid.is_empty() and ds.get_currency(ocid) == null:
							off_bad_curr.append("%s: %s" % [of, ocid])
				of = odir.get_next()
	_check("every offering catalog_items item_id resolves", off_bad_items.is_empty())
	if not off_bad_items.is_empty():
		print("    phantom offering items: " + str(off_bad_items))
	_check("every offering catalog_items currency_id resolves", off_bad_curr.is_empty())
	if not off_bad_curr.is_empty():
		print("    phantom offering currencies: " + str(off_bad_curr))

	var e_bad: Array = []
	var edir := DirAccess.open("res://data/enemies")
	if edir != null:
		edir.list_dir_begin()
		var ef := edir.get_next()
		while ef != "":
			if ef.ends_with(".tres"):
				var e = load("res://data/enemies/" + ef)
				if e != null:
					for key in ["loot_table_id", "secondary_loot_table_id"]:
						var tid: String = str(e.get(key))
						if not tid.is_empty():
							# The resolver tolerates a bare id or a full res:// path.
							var tpath: String = tid if tid.begins_with("res://") else "res://data/loot_tables/" + tid + ".tres"
							if not FileAccess.file_exists(tpath):
								e_bad.append("%s: %s=%s" % [ef, key, tid])
				ef = edir.get_next()
	_check("every enemy loot_table_id resolves", e_bad.is_empty())
	if not e_bad.is_empty():
		print("    phantom enemy loot refs: " + str(e_bad))

	# Spawn tables (the zone spawn rung): every entry's template_id must
	# resolve to a real enemy, and every zone_id must name a real zone.
	# A phantom here is a spawn point that silently places nothing.
	var st_bad_enemy: Array = []
	var st_bad_zone: Array = []
	var st_count: int = 0
	var sdir := DirAccess.open("res://data/spawn_tables")
	if sdir != null:
		sdir.list_dir_begin()
		var sf := sdir.get_next()
		while sf != "":
			if sf.ends_with(".tres"):
				st_count += 1
				var st = load("res://data/spawn_tables/" + sf)
				if st == null:
					st_bad_enemy.append(sf + " (load failed)")
				else:
					var zid: String = str(st.get("zone_id"))
					if not zid.is_empty() and ds.get_zone(zid) == null:
						st_bad_zone.append("%s -> %s" % [sf, zid])
					for e in st.get("entries"):
						if not (e is Dictionary):
							continue
						var etid: String = str(e.get("template_id", ""))
						if etid.is_empty():
							st_bad_enemy.append("%s: entry with empty template_id" % sf)
						elif ds.get_enemy(etid) == null:
							st_bad_enemy.append("%s: %s" % [sf, etid])
				sf = sdir.get_next()
	_check("every spawn-table entry template_id resolves (%d tables)" % st_count, st_bad_enemy.is_empty())
	if not st_bad_enemy.is_empty():
		print("    phantom spawn enemies: " + str(st_bad_enemy))
	_check("every spawn-table zone_id resolves", st_bad_zone.is_empty())
	if not st_bad_zone.is_empty():
		print("    phantom spawn zones: " + str(st_bad_zone))

	# --- Recipes: an input, byproduct or output that names no item is a
	# recipe nobody can craft. The failure is silent: the craft station simply
	# drops the row.
	var recipe_bad: Array = []
	var recipe_count: int = 0
	var rdir := DirAccess.open("res://data/recipes")
	if rdir != null:
		rdir.list_dir_begin()
		var rf := rdir.get_next()
		while rf != "":
			if rf.ends_with(".tres"):
				var rec = load("res://data/recipes/" + rf)
				if rec == null:
					recipe_bad.append(rf + " (load failed)")
				else:
					recipe_count += 1
					recipe_bad.append_array(_recipe_bad(rec, ds))
			rf = rdir.get_next()
	_check("every recipe input/byproduct/output item id resolves (%d recipes)" % recipe_count, recipe_bad.is_empty())
	if not recipe_bad.is_empty():
		print("    bad recipes: " + str(recipe_bad))
	# Fails-first control: the checker must reject a doctored recipe.
	var recipe_ids: Dictionary = _records_by_id("res://data/recipes")
	var doctored = recipe_ids.values()[0] if not recipe_ids.is_empty() else null
	var phony: Resource = doctored.duplicate() if doctored != null else null
	if phony != null:
		phony.set("output", {"item_id": "item_no_such_thing", "qty": 1})
		_check("recipe checker rejects a phantom output (control)", not _recipe_bad(phony, ds).is_empty())

	# --- Hordes: every wave spawn and the optional boss must name a real enemy.
	var enemies: Dictionary = _ids_in_dir("res://data/enemies")
	var horde_bad: Array = []
	var horde_ids: Dictionary = _records_by_id("res://data/hordes")
	for hid in horde_ids:
		var horde = horde_ids[hid]
		for w in _arr(horde, "waves"):
			if not (w is Dictionary):
				continue
			for s in w.get("spawns", []):
				if not (s is Dictionary):
					continue
				var tid := str(s.get("template_id", ""))
				if tid.is_empty() or not enemies.has(tid):
					horde_bad.append("%s: wave spawn -> %s" % [hid, tid])
				elif int(s.get("count", 0)) <= 0:
					horde_bad.append("%s: wave spawn %s count %d" % [hid, tid, int(s.get("count", 0))])
		var btid := _s(horde, "boss_template_id")
		if not btid.is_empty() and not enemies.has(btid):
			horde_bad.append("%s: boss -> %s" % [hid, btid])
	_check("every horde wave/boss template_id resolves (%d hordes, %d enemies)" % [horde_ids.size(), enemies.size()], horde_bad.is_empty())
	if not horde_bad.is_empty():
		print("    bad hordes: " + str(horde_bad))

	# --- Weather events: a zone or a horde that does not exist means the event
	# fires nowhere or stirs nothing.
	var zones: Dictionary = _ids_in_dir("res://data/zones")
	var weather_bad: Array = []
	var weather_ids: Dictionary = _records_by_id("res://data/weather_events")
	for wid in weather_ids:
		var wev = weather_ids[wid]
		for zid in _arr(wev, "zone_ids"):
			if not zones.has(str(zid)):
				weather_bad.append("%s: zone -> %s" % [wid, str(zid)])
		var shc := _s(wev, "stir_horde_config")
		if not shc.is_empty() and not horde_ids.has(shc):
			weather_bad.append("%s: stir_horde_config -> %s" % [wid, shc])
	_check("every weather-event zone_id and stir_horde_config resolves (%d events)" % weather_ids.size(), weather_bad.is_empty())
	if not weather_bad.is_empty():
		print("    bad weather events: " + str(weather_bad))

	# --- World bosses: the template and the zone are the two refs that decide
	# whether the boss can exist at all.
	var wb_bad: Array = []
	var wb_ids: Dictionary = _records_by_id("res://data/world_bosses")
	for bid in wb_ids:
		var wb = wb_ids[bid]
		var wbt := _s(wb, "boss_template_id")
		if wbt.is_empty() or not enemies.has(wbt):
			wb_bad.append("%s: boss_template_id -> %s" % [bid, wbt])
		var wbz := _s(wb, "zone_id")
		if wbz.is_empty() or not zones.has(wbz):
			wb_bad.append("%s: zone_id -> %s" % [bid, wbz])
	_check("every world boss template/zone ref resolves (%d bosses)" % wb_ids.size(), wb_bad.is_empty())
	if not wb_bad.is_empty():
		print("    bad world bosses: " + str(wb_bad))

	# --- Achievements: a target_type no code path ever reports is an
	# achievement that can never advance. The category set is read out of the
	# code's own .track()/.unlock_event() call sites, never a second list.
	var emitted: Dictionary = _emitted_achievement_categories()
	_check("achievement categories are read from code call sites (%d categories)" % emitted.size(), emitted.size() >= 20)
	# The reader must handle a call as the FIRST argument (ach.track(str(pid),
	# "bloom")) as well as a plain identifier; a naive regex missed exactly that
	# site, which is why this control exists.
	_check("category scan reads a nested-call first argument (bloom via str(pid))", emitted.has("bloom"))
	var ach_bad: Array = []
	var ach_ids: Dictionary = _records_by_id("res://data/achievements")
	for aid in ach_ids:
		var ach = ach_ids[aid]
		var tt := _s(ach, "target_type")
		if tt.is_empty():
			ach_bad.append("%s: empty target_type (never advances)" % aid)
		elif not emitted.has(tt):
			ach_bad.append("%s: target_type '%s' is reported by no code path" % [aid, tt])
		if _i(ach, "target") <= 0:
			ach_bad.append("%s: target %d" % [aid, _i(ach, "target")])
		for iid in _arr(ach, "item_rewards"):
			if ds.get_item(str(iid)) == null:
				ach_bad.append("%s: item_reward -> %s" % [aid, str(iid)])
	_check("every achievement target_type is reported by code and its rewards resolve (%d achievements, %d categories)" % [ach_ids.size(), emitted.size()], ach_bad.is_empty())
	if not ach_bad.is_empty():
		print("    bad achievements: " + str(ach_bad))

	print("--- CONTENT REF INTEGRITY: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)

## Resource.get() takes one argument in 4.7.2 -- a default arg is a runtime
## "Invalid call". These three keep the readers honest about a missing field.
func _s(res, key: String) -> String:
	if res == null:
		return ""
	var v = res.get(key)
	return "" if v == null else str(v)

func _i(res, key: String) -> int:
	if res == null:
		return 0
	var v = res.get(key)
	return 0 if v == null else int(v)

func _arr(res, key: String) -> Array:
	if res == null:
		return []
	var v = res.get(key)
	return [] if v == null else v

## A craft output or byproduct resolves as an ITEM or a MOUNT-type record
## (gliders, water mounts): CraftingService._grant accepts exactly those two
## families, because a wing is owned through the RideService ledger, not the
## bag. The gate mirrors that law instead of inventing a narrower one.
func _item_or_mount(ds, id: String) -> bool:
	if ds == null:
		return false
	if ds.get_item(id) != null:
		return true
	return ds.get_mount(id) != null if ds.has_method("get_mount") else false

## Every `.tres` in a family directory, keyed by its record id.
func _records_by_id(dir_path: String) -> Dictionary:
	var out: Dictionary = {}
	var d := DirAccess.open(dir_path)
	if d == null:
		return out
	d.list_dir_begin()
	var fn := d.get_next()
	while fn != "":
		if fn.ends_with(".tres"):
			var r = load(dir_path + "/" + fn)
			if r != null:
				out[str(r.get("id"))] = r
		fn = d.get_next()
	return out

## Bare ids authored in a family directory (the id field, not the filename).
func _ids_in_dir(dir_path: String) -> Dictionary:
	var ids: Dictionary = {}
	for k in _records_by_id(dir_path):
		ids[k] = true
	return ids

## A recipe's refs, judged against items. Pure so the negative control can
## hand it a doctored copy.
func _recipe_bad(rec, ds) -> Array:
	var bad: Array = []
	var rid := _s(rec, "id")
	for key in ["inputs", "byproducts"]:
		for e in _arr(rec, key):
			if not (e is Dictionary):
				bad.append("%s: %s row is not a dict" % [rid, key])
				continue
			var iid := str(e.get("item_id", ""))
			if iid.is_empty() or not _item_or_mount(ds, iid):
				bad.append("%s: %s -> %s" % [rid, key, iid])
			elif int(e.get("qty", 0)) <= 0:
				bad.append("%s: %s qty %d for %s" % [rid, key, int(e.get("qty", 0)), iid])
	var out: Dictionary = rec.get("output") if rec.get("output") != null else {}
	var oid := str(out.get("item_id", ""))
	if oid.is_empty() or not _item_or_mount(ds, oid):
		bad.append("%s: output -> %s" % [rid, oid])
	elif int(out.get("qty", 0)) <= 0:
		bad.append("%s: output qty %d" % [rid, int(out.get("qty", 0))])
	return bad

## The achievement categories the CODE reports: the first string literal after
## the first depth-0 comma of every `.track(` / `.unlock_event(` call. A regex
## over a flattened file was the obvious version and is the wrong one: the lazy
## `[^;{}]*?` backtracks across a whole flattened .gd and the gate took 240 s
## against a 4 s budget. This scan is linear and bounded.
func _emitted_achievement_categories() -> Dictionary:
	var out: Dictionary = {}
	var roots: Array = ["res://core", "res://ui", "res://adapters"]
	# The listener bridge lives in core, but a category emitted from ui or an
	# adapter is just as real -- read all three roots, never one.
	for root in roots:
		for path in _gd_files_under(root):
			var f := FileAccess.open(path, FileAccess.READ)
			if f == null:
				continue
			var text := f.get_as_text()
			for needle in [".track(", ".unlock_event("]:
				var at := text.find(needle)
				while at >= 0:
					var cat := _category_after(text, at + needle.length())
					if cat != "":
						out[cat] = true
					at = text.find(needle, at + needle.length())
	return out

## The first quoted lowercase identifier after the first depth-0 comma of the
## call whose body starts at `i`. Returns "" when the call has no such literal.
## 300 characters is generous for our call shapes and stops the scan running
## into the next statement.
func _category_after(text: String, i: int) -> String:
	var depth := 1
	var seen_comma := false
	var end: int = mini(text.length(), i + 300)
	while i < end:
		var ch := text[i]
		if ch == "(":
			depth += 1
		elif ch == ")":
			depth -= 1
			if depth == 0:
				return ""
		elif ch == "," and depth == 1:
			seen_comma = true
		elif seen_comma and ch == "\"":
			var j := text.find("\"", i + 1)
			if j < 0:
				return ""
			var lit := text.substr(i + 1, j - i - 1)
			if lit.is_empty() or lit.length() > 32:
				return ""
			for c in lit:
				var code: int = c.unicode_at(0)
				if not ((code >= 97 and code <= 122) or code == 95):
					return ""
			return lit
		i += 1
	return ""

func _gd_files_under(dir_path: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(dir_path)
	if d == null:
		return out
	d.list_dir_begin()
	var fn := d.get_next()
	while fn != "":
		var p := dir_path + "/" + fn
		if d.current_is_dir():
			if not fn.begins_with("."):
				out.append_array(_gd_files_under(p))
		elif fn.ends_with(".gd"):
			out.append(p)
		fn = d.get_next()
	return out
