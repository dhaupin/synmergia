## Receipt: the loader scans only declared families and derives every category
## from the declaration.
##
## Step 2 of labs/prd-tres.md is "the loader reads the declaration". This gates
## it: game/core/data/relation_families.gd is GENERATED from
## game/data/relations.json (key, schema, id prefix, category), DataService
## scans declared families through one `_scan_family` door, and its category
## list is the generated CATEGORIES table, never a hand list in code.
##
## Without it, the loader is a second family/category list: a new data directory
## is simply never loaded, and a directory renamed on one side only is an empty
## registry at boot with no error.
extends SceneTree

const Families = preload("res://core/data/relation_families.gd")
const DS_PATH := "res://core/services/data_service.gd"
const DECL_PATH := "res://data/relations.json"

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

func _declared() -> Dictionary:
	var out := {}
	for row in Families.FAMILIES:
		out[str(row.get("key", ""))] = row
	return out

## Every literal `_scan_family("x"` / `_scan_family("x", "subdir"` call.
func _scan_family_keys(src: String) -> PackedStringArray:
	var out := PackedStringArray()
	var needle := "_scan_family(\""
	var at := src.find(needle)
	while at >= 0:
		var start := at + needle.length()
		var stop := src.find("\"", start)
		if stop <= start:
			break
		out.append(src.substr(start, stop - start))
		at = src.find(needle, stop)
	return out

func _run() -> void:
	var declared := _declared()
	_check("generated table is present", not declared.is_empty())
	_check("FAMILY_COUNT matches the table", declared.size() == Families.FAMILY_COUNT)

	var raw := FileAccess.get_file_as_string(DECL_PATH)
	var parsed: Variant = JSON.parse_string(raw)
	_check("relations.json parses", parsed is Dictionary)
	if parsed is Dictionary:
		var decl: Dictionary = parsed
		var from_json := {}
		for row in decl.get("families", []):
			from_json[str(row.get("key", ""))] = row
		var same_keys: bool = from_json.size() == declared.size()
		for key in from_json:
			if not declared.has(key):
				same_keys = false
		_check("generated table and relations.json declare the same families", same_keys)
		var drifted: Array = []
		var cat_bad: Array = []
		var by_cat := {}
		for row in decl.get("families", []):
			var ck := str(row.get("category", ""))
			if ck != "":
				if not by_cat.has(ck):
					by_cat[ck] = []
				by_cat[ck].append(str(row.get("key", "")))
		for key in from_json:
			if not declared.has(key):
				continue
			var a: Dictionary = from_json[key]
			var b: Dictionary = declared[key]
			if str(a.get("schema", "")) != str(b.get("schema", "")) \
					or str(a.get("idPrefix", "")) != str(b.get("id_prefix", "")) \
					or str(a.get("category", "")) != str(b.get("category", "")):
				drifted.append(key)
			var cval := str(a.get("category", ""))
			if cval != "" and not Families.CATEGORIES.has(cval):
				cat_bad.append(key)
		_check("no family row differs between the two artifacts", drifted.is_empty())
		if not drifted.is_empty():
			print("    drifted rows: " + str(drifted))
		_check("every family category is a declared category", cat_bad.is_empty())
		if not cat_bad.is_empty():
			print("    bad categories: " + str(cat_bad))
		var decl_cats: Array = by_cat.keys()
		decl_cats.sort()
		var gen_cats: Array = Families.CATEGORIES.duplicate()
		gen_cats.sort()
		_check("the generated CATEGORIES matches the families' categories", str(decl_cats) == str(gen_cats))
		var map_bad: Array = []
		for ck in decl_cats:
			var want: Array = by_cat[ck].duplicate()
			want.sort()
			var got: Array = Families.CATEGORY_FAMILIES.get(ck, []).duplicate()
			if str(want) != str(got):
				map_bad.append(ck)
		_check("the generated CATEGORY_FAMILIES matches the declaration", map_bad.is_empty())
		if not map_bad.is_empty():
			print("    category map drift: " + str(map_bad))

	var missing_dir: Array = []
	for key in declared:
		if DirAccess.open("res://data/" + key) == null:
			missing_dir.append(key)
	_check("every declared family is a real directory", missing_dir.is_empty())
	if not missing_dir.is_empty():
		print("    missing dirs: " + str(missing_dir))

	# The other direction: a directory that holds .tres records must be in the
	# relation table, or a new family ships with no declaration row.
	var undeclared_dirs: Array = []
	var data_dir := DirAccess.open("res://data")
	if data_dir != null:
		data_dir.list_dir_begin()
		var dname := data_dir.get_next()
		while dname != "":
			if dname != "." and dname != ".." and data_dir.current_is_dir():
				var has_tres := false
				var stack: Array = ["res://data/" + dname]
				while not stack.is_empty() and not has_tres:
					var cur: String = stack.pop_back()
					var sub := DirAccess.open(cur)
					if sub == null:
						continue
					sub.list_dir_begin()
					var fname := sub.get_next()
					while fname != "":
						if fname != "." and fname != "..":
							if sub.current_is_dir():
								stack.append(cur + "/" + fname)
							elif fname.ends_with(".tres"):
								has_tres = true
						fname = sub.get_next()
				if has_tres and not declared.has(dname):
					undeclared_dirs.append(dname)
			dname = data_dir.get_next()
	_check("every data directory holding .tres records is a declared family", undeclared_dirs.is_empty())
	if not undeclared_dirs.is_empty():
		print("    undeclared dirs: " + str(undeclared_dirs))

	var src := FileAccess.get_file_as_string(DS_PATH)
	_check("data_service source is readable", not src.is_empty())
	_check("the hand path scan (_scan_directory) is gone", not src.contains("_scan_directory("))
	_check("the hand category map (CATEGORY_LOADERS) is gone", not src.contains("CATEGORY_LOADERS"))
	_check("the declared-family scan door exists", src.contains("func _scan_family("))
	var targets := _scan_family_keys(src)
	_check("the source leg found the family scan calls (non-vacuous)", targets.size() >= 2)
	var undeclared: Array = []
	for target in targets:
		if not declared.has(target):
			undeclared.append(target)
	_check("every scanned directory is a declared family", undeclared.is_empty())
	if not undeclared.is_empty():
		print("    undeclared scans: " + str(undeclared))
	var missing_loader: Array = []
	for cat in Families.CATEGORIES:
		if not src.contains("func load_" + str(cat) + "("):
			missing_loader.append(cat)
	_check("every declared category has a load_<category> method", missing_loader.is_empty())
	if not missing_loader.is_empty():
		print("    categories without loader: " + str(missing_loader))

	# Negative controls: the gate can fail, and the runtime helper agrees.
	_check("negative control: an invented family is not declared", not declared.has("not_a_family"))
	_check("negative control: 'zones' is declared", declared.has("zones"))
	var ds = root.get_node_or_null("DataService")
	_check("DataService autoload present", ds != null)
	if ds != null:
		_check("DataService accepts a declared family", ds.is_declared_family("zones"))
		_check("DataService refuses an invented family", not ds.is_declared_family("not_a_family"))

	print("--- DATA FAMILY PARITY: %d passed, %d failed ---" % [_checks - _fails, _fails])
	quit(0 if _fails == 0 else 1)
