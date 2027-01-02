## Generic data-graph walker over game/data/relations.json.
##
## One walker for every declared relation: it reads the declaration, loads each
## declared family's records, extracts the values of every declared edge, and
## reports dangling refs, orphans, cycles, and schema/field coverage drift.
## No per-family scanner lives here; a new edge in relations.json is walked
## without a code change.
extends RefCounted

const ResourceScan = preload("res://core/frame/srv/resource_scan.gd")
const DECL_PATH := "res://data/relations.json"

var families: Dictionary = {}      # key -> row
var edges: Array = []              # edge rows
var baselines: Array = []
var virtual_families: Dictionary = {}
var records: Dictionary = {}       # family -> Array of {id, path, rel, res, text}
var ids: Dictionary = {}           # family -> {id: true}
var by_id: Dictionary = {}         # family -> {id: record}
var schema_files: Dictionary = {}  # class_name/basename -> res path
var schema_fields: Dictionary = {} # class_name/basename -> {field: true}
var load_errors: Array = []

func load_declaration(path: String = DECL_PATH) -> bool:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		return false
	var decl: Dictionary = parsed
	families.clear()
	for f in decl.get("families", []):
		families[str(f.get("key", ""))] = f
	edges = []
	edges.append_array(decl.get("edges", []))
	edges.append_array(decl.get("pathEdges", []))
	edges.append_array(decl.get("deepEdges", []))
	baselines = decl.get("baselines", [])
	virtual_families = decl.get("virtualFamilies", {}) if decl.get("virtualFamilies", {}) is Dictionary else {}
	_index_schemas()
	return true

func _index_schemas() -> void:
	schema_files.clear()
	for p in _gd_paths("res://core"):
		var txt := FileAccess.get_file_as_string(p)
		var m := RegEx.new()
		m.compile("(?m)^class_name\\s+([A-Za-z_][A-Za-z0-9_]*)")
		var hit := m.search(txt)
		var base: String = str(p).get_file().get_basename()
		schema_files[base] = p
		if hit != null:
			schema_files[hit.get_string(1)] = p
	schema_fields.clear()

func _schema_key(cls: String) -> String:
	if schema_files.has(cls):
		return cls
	# Class names such as WeatherEventData map to weather_event_data.gd.
	var snake := ""
	for i in range(cls.length()):
		var ch := cls[i]
		if i > 0 and ch == ch.to_upper() and ch != ch.to_lower() and cls[i - 1] != "_":
			snake += "_"
		snake += ch.to_lower()
	if schema_files.has(snake):
		return snake
	return ""

func schema_fields_of(schema: String) -> Dictionary:
	var key := _schema_key(schema)
	if key == "":
		return {}
	if schema_fields.has(key):
		return schema_fields[key]
	var out := {}
	# Walk the `extends` chain: a schema that extends another (GliderData
	# extends MountData) inherits every field its parent declares. Read only
	# the direct exports would call an inherited field a phantom.
	var seen := {}
	var cur := schema
	var hops := 0
	while cur != "" and hops < 8:
		var ck := _schema_key(cur)
		if ck == "" or seen.has(ck):
			break
		seen[ck] = true
		var txt := FileAccess.get_file_as_string(str(schema_files[ck]))
		var re := RegEx.new()
		re.compile("(?m)^(?:@export\\w*(?:\\([^)]*\\))?\\s+var|var)\\s+([A-Za-z_][A-Za-z0-9_]*)")
		for m in re.search_all(txt):
			out[m.get_string(1)] = true
		var pre := RegEx.new()
		pre.compile("(?m)^extends\\s+([A-Za-z_][A-Za-z0-9_]*)")
		var ph := pre.search(txt)
		cur = ph.get_string(1) if ph != null else ""
		hops += 1
	schema_fields[key] = out
	return out

func _gd_paths(dir_path: String) -> Array:
	var out: Array = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	dir.list_dir_begin()
	var f := dir.get_next()
	while f != "":
		if f.begins_with("."):
			f = dir.get_next()
			continue
		var full := dir_path + "/" + f
		if dir.current_is_dir():
			out.append_array(_gd_paths(full))
		elif f.ends_with(".gd"):
			out.append(full)
		f = dir.get_next()
	return out

## Load every declared family's records once.
func build_index() -> void:
	records.clear()
	ids.clear()
	by_id.clear()
	load_errors.clear()
	for fam in families.keys():
		var fkey := str(fam)
		var list: Array = []
		var pool := {}
		var map := {}
		for p in ResourceScan.list_resources("res://data/" + fkey):
			var res: Resource = load(p)
			if res == null:
				load_errors.append(p)
				continue
			var rid := _record_id(res, p)
			var rel := p.trim_prefix("res://data/")
			var rec := {"id": rid, "path": p, "rel": rel, "family": fkey, "res": res}
			list.append(rec)
			pool[rid] = true
			if not map.has(rid):
				map[rid] = rec
		records[fkey] = list
		ids[fkey] = pool
		by_id[fkey] = map

func _record_id(res: Resource, path: String) -> String:
	var v: Variant = res.get("id")
	if v != null and str(v) != "":
		return str(v)
	return ResourceScan.resource_base(path.get_file()).to_lower()

## All non-empty strings inside a field value (array/dict nesting included).
func _collect_strings(v: Variant, out: Array) -> void:
	if v is String or v is StringName:
		var s := str(v)
		if s != "":
			out.append(s)
	elif v is Array:
		for x in v:
			_collect_strings(x, out)
	elif v is Dictionary:
		for x in v.values():
			_collect_strings(x, out)

## Values an edge reads from one record, as the declaration describes it.
func edge_values(rec: Dictionary, edge: Dictionary) -> Array:
	var out: Array = []
	var kind := str(edge.get("kind", ""))
	if kind == "literal":
		return out
	var family := str(edge.get("family", ""))
	var field := str(edge.get("field", "")).replace("[]", "")
	var res: Resource = rec.get("res")
	var parts := field.split(".")
	if parts.size() == 1:
		var v: Variant = res.get(parts[0])
		if v != null:
			_collect_strings(v, out)
	elif parts.size() >= 2:
		var parent: Variant = res.get(parts[0])
		_extract_path(parent, parts, 1, out)
	return out

## Walk parts[index..] through parent. Arrays fan out at every level; a dict
## without the next key searches its values (legacy nested-leaf shape), so a
## two-part path keeps its old result and a longer path (dialogue choice
## action_data.quest_id) walks each list level.
func _extract_path(parent: Variant, parts: PackedStringArray, index: int, out: Array) -> void:
	if index >= parts.size():
		return
	var part := parts[index]
	if parent is Dictionary:
		if parent.has(part):
			if index == parts.size() - 1:
				_collect_strings(parent[part], out)
			else:
				_extract_path(parent[part], parts, index + 1, out)
		else:
			for v in parent.values():
				_extract_path(v, parts, index, out)
	elif parent is Array:
		for x in parent:
			_extract_path(x, parts, index, out)

func _values_for_family(family: String, edge: Dictionary) -> Array:
	var out: Array = []
	for r in records.get(family, []):
		for v in edge_values(r, edge):
			out.append({"rec": r, "value": v})
	return out

func _target_families(edge: Dictionary) -> Array:
	var t: Variant = edge.get("target", "")
	if t is Array:
		return t
	return [str(t)]

func _resolve(edge: Dictionary, v: String) -> Array:
	# Returns the matching target families (empty = dangling).
	if str(edge.get("kind", "")) == "literal":
		return ["literal"]
	if str(edge.get("kind", "")) == "virtual":
		return _resolve_virtual(edge, v)
	if not _id_shaped(v):
		return []
	var hits: Array = []
	for t in _target_families(edge):
		if ids.get(str(t), {}).has(v):
			hits.append(str(t))
	return hits

## Virtual edge: the pattern's <stem> captures an id that must resolve in the
## mapped family (relations.json virtualFamilies). Mirrors tresridge's
## resolvesVirtual so the walker and the lint agree on path edges.
func _resolve_virtual(edge: Dictionary, v: String) -> Array:
	var pattern := str(edge.get("pattern", ""))
	if pattern == "":
		return []
	var target_fams := _target_families(edge)
	var tokens: Array = []
	var rest := pattern
	while rest.length() > 0:
		var i := rest.find("<")
		if i < 0:
			tokens.append({"lit": rest})
			break
		if i > 0:
			tokens.append({"lit": rest.substr(0, i)})
		var j := rest.find(">", i)
		if j < 0:
			tokens.append({"lit": rest.substr(i)})
			break
		tokens.append({"stem": rest.substr(i + 1, j - i - 1)})
		rest = rest.substr(j + 1)
	# Backtracking match, same shape as tresridge's resolvesVirtual.
	var memo: Dictionary = {}
	var result: Array = _match_virtual(tokens, target_fams, v, 0, 0, memo)
	return result

func _match_virtual(tokens: Array, target_fams: Array, v: String, ti: int, vi: int, memo: Dictionary) -> Array:
	if ti == tokens.size():
		return target_fams if vi == v.length() else []
	var key := ti * (v.length() + 1) + vi
	if memo.has(key):
		return memo[key]
	var t: Dictionary = tokens[ti]
	var out: Array = []
	if t.has("lit"):
		var lit := str(t["lit"])
		if v.substr(vi, lit.length()) == lit:
			out = _match_virtual(tokens, target_fams, v, ti + 1, vi + lit.length(), memo)
	else:
		var stem := str(t.get("stem", ""))
		var mapped := str(virtual_families.get(stem, ""))
		var fams: Array = []
		if mapped != "":
			fams = [mapped]
		elif target_fams.size() > 0:
			fams = target_fams
		for end in range(vi + 1, v.length() + 1):
			var capture := v.substr(vi, end - vi)
			if not _id_shaped(capture):
				continue
			var resolves := false
			for f in fams:
				if ids.get(str(f), {}).has(capture):
					resolves = true
					break
			if resolves:
				out = _match_virtual(tokens, target_fams, v, ti + 1, end, memo)
				if not out.is_empty():
					break
	memo[key] = out
	return out

func _id_shaped(v: String) -> bool:
	if v == "":
		return false
	var re := RegEx.new()
	re.compile("^[a-z0-9][a-z0-9_.:-]*$")
	return re.search(v) != null

func _baseline_for(code: String, rel: String, field: String) -> bool:
	for b in baselines:
		if str(b.get("code", "")) != code:
			continue
		if str(b.get("record", "")) == rel and str(b.get("field", "")) == field:
			return true
	return false

## Dangling refs: every non-empty value of a non-literal edge must resolve into
## one of its target families. Baselined rows are returned separately.
func dangling_refs() -> Dictionary:
	var hard: Array = []
	var baselined: Array = []
	for e in edges:
		if str(e.get("kind", "")) == "literal":
			continue
		var family := str(e.get("family", ""))
		var field := str(e.get("field", ""))
		for item in _values_for_family(family, e):
			var rec: Dictionary = item["rec"]
			var v := str(item["value"])
			if _resolve(e, v).is_empty():
				var row := {"family": family, "field": field, "record": rec["rel"], "id": rec["id"], "target": v}
				if _baseline_for("dangling-ref", str(rec["rel"]), field):
					baselined.append(row)
				else:
					hard.append(row)
	return {"hard": hard, "baselined": baselined}

func _count_occurrences(hay: String, needle: String) -> int:
	if needle == "":
		return 0
	var n := 0
	var at := 0
	while true:
		at = hay.find(needle, at)
		if at < 0:
			break
		n += 1
		at += needle.length()
	return n

func _dir_text(dir_path: String, out: Dictionary) -> String:
	var blob := ""
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return blob
	dir.list_dir_begin()
	var f := dir.get_next()
	while f != "":
		if f.begins_with("."):
			f = dir.get_next()
			continue
		var full := dir_path + "/" + f
		if dir.current_is_dir():
			blob += _dir_text(full, out)
		elif f.ends_with(".tres") or f.ends_with(".gd"):
			blob += FileAccess.get_file_as_string(full) + "\n"
		f = dir.get_next()
	return blob

## Orphans: a record in a family that some declared edge targets, but which no
## record, code site, or display-name door references. Consumer-owned families
## that no edge targets are roots and are not orphans. `exempt` names records
## owned by another gate (like the item orphan exemptions).
func orphans(exempt: Dictionary = {}) -> Array:
	var incoming: Dictionary = {}  # family -> {id: true}
	for e in edges:
		if str(e.get("kind", "")) == "literal":
			continue
		var family := str(e.get("family", ""))
		for item in _values_for_family(family, e):
			for t in _resolve(e, str(item["value"])):
				if t == "literal":
					continue
				if not incoming.has(t):
					incoming[t] = {}
				incoming[t][str(item["value"])] = true
	# Reference corpus: every data record plus non-test code. A record named
	# outside its own family (or in code) has a door even when no edge sees it.
	var all_text := ""
	var fam_text: Dictionary = {}
	var fams_needed := {}
	for fam in incoming.keys():
		fams_needed[str(fam)] = true
	for fam in families.keys():
		var txt := _dir_text("res://data/" + str(fam), {})
		all_text += txt
		if fams_needed.has(str(fam)):
			fam_text[str(fam)] = txt
	var code_text := ""
	for root_dir in ["res://core", "res://entities", "res://scenes", "res://ui"]:
		code_text += _dir_text(root_dir, {})
	all_text += code_text
	var out: Array = []
	for fam in incoming.keys():
		var own: String = fam_text.get(str(fam), "")
		for r in records.get(str(fam), []):
			var rid := str(r["id"])
			if incoming[fam].has(rid) or exempt.has(rid):
				continue
			var dname := str(r["res"].get("display_name")) if r["res"].get("display_name") != null else ""
			var seen := _count_occurrences(all_text, rid) > _count_occurrences(own, rid)
			if not seen and dname != "":
				seen = _count_occurrences(all_text, dname) > _count_occurrences(own, dname)
			if not seen:
				out.append({"family": str(fam), "id": r["id"], "record": r["rel"]})
	return out

## Cycles: follow one ref edge field through same-field hops, exactly the chain
## shape the standard defines. A two-way inverse pair is one link, not a cycle.
func cycles() -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	for e in edges:
		if str(e.get("kind", "")) != "ref" or e.get("required", true) == false:
			continue
		var family := str(e.get("family", ""))
		var field := str(e.get("field", ""))
		for rec in records.get(family, []):
			var start := family + "/" + str(rec["id"])
			var path: Array = [start]
			var on_path: Dictionary = {start: 0}
			var cur_rec: Dictionary = rec
			var cur_family := family
			while true:
				var vals: Array = edge_values(cur_rec, {"family": cur_family, "field": field, "kind": "ref", "target": e.get("target", "")})
				var next_key := ""
				var next_family := ""
				var next_rec: Dictionary = {}
				for v in vals:
					for t in _target_families(e):
						if ids.get(t, {}).has(v):
							var cand: Dictionary = by_id[t][v]
							var k: String = t + "/" + str(cand["id"])
							if next_key == "":
								next_key = k
								next_rec = cand
								next_family = t
							break
					if next_key != "":
						break
				if next_key == "":
					break
				if on_path.has(next_key):
					var ring: Array = path.slice(on_path[next_key])
					var names: Array = []
					for n in ring:
						names.append(str(n))
					var key := _sorted_ring(ring)
					if not seen.has(key):
						seen[key] = true
						out.append({"field": field, "ring": names})
					break
				on_path[next_key] = path.size()
				path.append(next_key)
				cur_rec = next_rec
				cur_family = next_family
	return out

func _sorted_ring(ring: Array) -> String:
	var copy: Array = []
	for r in ring:
		copy.append(str(r))
	copy.sort()
	return "<->".join(copy)

## Top-level property names actually present in a .tres [resource] body.
func _record_fields(rec: Dictionary) -> Array:
	var out: Array = []
	var txt := FileAccess.get_file_as_string(str(rec["path"]))
	var body_start := txt.find("[resource]")
	if body_start < 0:
		return out
	var re := RegEx.new()
	re.compile("(?m)^([A-Za-z_][A-Za-z0-9_]*)\\s*=")
	for m in re.search_all(txt.substr(body_start)):
		var k := m.get_string(1)
		if k != "script" and not out.has(k):
			out.append(k)
	return out

## Schema-field coverage:
##  - every schema-bearing family's edge field starts with a declared property
##  - every record field is declared on its family's schema (no phantom field)
##  - every record field ending _id/_ids has an edge row for that family
## Dead edges (declared, currently empty in the tree) are reported for info only.
func schema_field_findings() -> Dictionary:
	var bad_edges: Array = []
	var uncovered: Array = []
	var phantom: Array = []
	var dead_edges: Array = []
	for e in edges:
		var family := str(e.get("family", ""))
		var field := str(e.get("field", "")).replace("[]", "")
		var top := field.split(".")[0]
		if records.get(family, []).is_empty():
			bad_edges.append("%s.%s: no records in family" % [family, field])
		var row: Dictionary = families.get(family, {})
		var schema := str(row.get("schema", ""))
		if schema != "":
			var fields := schema_fields_of(schema)
			if fields.is_empty():
				bad_edges.append("%s.%s: schema %s not found" % [family, field, schema])
			elif not fields.has(top):
				bad_edges.append("%s.%s: field %s not declared on %s" % [family, field, top, schema])
		if str(e.get("kind", "")) != "literal":
			var any := false
			for r in records.get(family, []):
				if not edge_values(r, e).is_empty():
					any = true
					break
			if not any:
				dead_edges.append("%s.%s" % [family, field])
	for fam in families.keys():
		var fkey := str(fam)
		var row: Dictionary = families[fkey]
		var schema := str(row.get("schema", ""))
		var fields := schema_fields_of(schema) if schema != "" else {}
		var declared := {}
		for e in edges:
			if str(e.get("family", "")) == fkey:
				declared[str(e.get("field", "")).replace("[]", "").split(".")[0]] = true
		var schema_ok := true
		if schema != "":
			var skey := _schema_key(schema)
			if skey != "":
				var schema_base := str(schema_files[skey]).get_file().get_basename()
				for rec in records.get(fkey, []):
					var sc = rec["res"].get_script()
					if sc == null or str(sc.resource_path).get_file().get_basename() != schema_base:
						schema_ok = false
						break
		for rec in records.get(fkey, []):
			for fld in _record_fields(rec):
				if schema_ok and not fields.is_empty() and not fields.has(fld):
					phantom.append("%s: %s (schema %s)" % [rec["rel"], fld, schema])
				if (str(fld).ends_with("_id") or str(fld).ends_with("_ids")) and not declared.has(fld):
					uncovered.append("%s: %s (no edge for %s)" % [rec["rel"], fld, fkey])
	return {"bad_edges": bad_edges, "uncovered": uncovered, "phantom": phantom, "dead_edges": dead_edges}
