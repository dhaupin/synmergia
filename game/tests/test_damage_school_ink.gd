## test_damage_school_ink.gd - a damage float is written in its OWN school's ink.
##
## Round 115 named this lie and left it: `DamageNumbers` carried a private
## `SCHOOL_COLORS` table of four raw `Color()` literals (`physical`, `magical`,
## `magic`, `true`), and every other school fell through to the physical red --
## so a fireball, a frost nova, a poison tick and a sword swing all drew the
## same number. A school with an ink is a PALETTE entry now, read through ONE
## function (`UIStyles.school_color`), and the canonical spelling resolves
## through `StatId.canonical_school` so the display and the resistance lane
## agree about what a hit is.
##
## LEGS:
##   1. VOCABULARY -- every canonical school (`StatId.DAMAGE_SCHOOLS`), the
##      reflected school, and every spelling a `.tres` under `res://data`
##      authors resolves to a real palette entry. A new spelling in data fails
##      here instead of drawing an unknown ink.
##   2. DISTINCT   -- no school draws the physical red, and no two schools share
##      an ink (one colour for two schools is one school with two names).
##   3. READER     -- an alias (`magic`), a shouted spelling (` FIRE `), an empty
##      school (a weapon hit) and an unknown school (`storm`) all answer by the
##      one law; the unknown one is NOT red.
##   4. SOURCE     -- `damage_numbers.gd` keeps no school table of its own and
##      asks the palette.
##   5. MOUNTED    -- the real layer, with a camera: a fire hit DRAWS fire ink, a
##      physical hit draws physical ink, and a crit still overrides both.
##
##   bash scripts/godot_test_runner.sh test_damage_school_ink
##
## Exit 0 = every check holds.
extends SceneTree

const UIStyles = preload("res://ui/components/ui_styles.gd")
const StatId = preload("res://core/schemas/stat_id.gd")
const DamageNumbersScript = preload("res://ui/components/damage_numbers.gd")
const DAMAGE_NUMBERS := "res://ui/components/damage_numbers.gd"
const DATA_ROOT := "res://data"
const MIN_CHECKS: int = 12

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	_leg_vocabulary()
	_leg_distinct()
	_leg_reader()
	_leg_source()
	await _leg_mounted()
	_finish()


func _finish() -> void:
	print("DAMAGE_SCHOOL_INK: %d passed, %d failed" % [_pass, _fail])
	if _pass < MIN_CHECKS and _fail == 0:
		print("FAIL: only %d checks ran, the gate needs at least %d (a leg died silently)"
			% [_pass, MIN_CHECKS])
		quit(2)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % what)
	else:
		_fail += 1
		print("FAIL: %s" % what)


## 1. Every school a hit can carry has an ink -- the nine canonical schools, the
## reflected school, and every spelling the data authors.
func _leg_vocabulary() -> void:
	_check(UIStyles.SCHOOL_COLOR_KEYS.size() >= StatId.DAMAGE_SCHOOLS.size() + 2,
		"the ink map covers the %d canonical schools plus the extra spellings (%d keys)"
			% [StatId.DAMAGE_SCHOOLS.size(), UIStyles.SCHOOL_COLOR_KEYS.size()])
	var spellings: Array = []
	for school in StatId.DAMAGE_SCHOOLS:
		spellings.append(str(school))
	spellings.append(StatId.REFLECT_SCHOOL)
	var spelled := _schools_in_data()
	for school in spelled.keys():
		if not spellings.has(school):
			spellings.append(school)
	_check(spellings.size() >= 11,
		"the vocabulary is %d spellings (9 canonical + reflected + the data's own)" % spellings.size())
	_check(spelled.size() >= 3,
		"the data scan found %d authored school spellings (%s)"
			% [spelled.size(), str(spelled.keys())])

	var missing: Array = []
	var dead_palette: Array = []
	for school in spellings:
		var key := StatId.canonical_school(school)
		if key == "":
			key = str(school).to_lower().strip_edges()
		if not UIStyles.SCHOOL_COLOR_KEYS.has(key):
			missing.append(school)
			continue
		if not UIStyles.COLORS.has(str(UIStyles.SCHOOL_COLOR_KEYS[key])):
			dead_palette.append("%s -> %s" % [school, str(UIStyles.SCHOOL_COLOR_KEYS[key])])
	_check(missing.is_empty(), "every authored school resolves to an ink (missing: %s)" % str(missing))
	_check(dead_palette.is_empty(),
		"every ink key names a real palette entry (dead: %s)" % str(dead_palette))


## 2. No school borrows another school's ink.
func _leg_distinct() -> void:
	var physical: Color = UIStyles.school_color("physical")
	var borrowed: Array = []
	for school in ["fire", "frost", "lightning", "poison", "arcane", "holy", "shadow", "magical"]:
		if UIStyles.school_color(school) == physical:
			borrowed.append(school)
	_check(borrowed.is_empty(),
		"no school draws the physical red any more (borrowed: %s)" % str(borrowed))

	var seen: Dictionary = {}
	var doubled: Array = []
	for school in UIStyles.SCHOOL_COLOR_KEYS.keys():
		var ink: Color = UIStyles.school_color(str(school))
		if seen.has(ink):
			doubled.append("%s == %s" % [school, str(seen[ink])])
		else:
			seen[ink] = str(school)
	_check(doubled.is_empty(), "every school is its own ink (doubled: %s)" % str(doubled))

	var fire: Color = UIStyles.school_color("fire")
	var frost: Color = UIStyles.school_color("frost")
	_check(fire.r > frost.r and frost.b > fire.b,
		"fire reads warm (%s) and frost reads cold (%s)"
			% [fire.to_html(false), frost.to_html(false)])


## 3. The one reader: alias, case and the two fallbacks.
func _leg_reader() -> void:
	_check(UIStyles.COLORS.has("school_fire") and UIStyles.COLORS.has("school_poison"),
		"the palette itself carries the school inks")
	_check(UIStyles.school_color("magic") == UIStyles.school_color("magical"),
		"the authored alias `magic` draws the magical ink")
	_check(UIStyles.school_color(" FIRE ") == UIStyles.COLORS["school_fire"],
		"a shouted spelling with spaces still resolves (%s)"
			% UIStyles.school_color(" FIRE ").to_html(false))
	_check(UIStyles.school_color("") == UIStyles.school_color(UIStyles.SCHOOL_DEFAULT),
		"a hit with no authored school draws the weapon default (%s)" % UIStyles.SCHOOL_DEFAULT)
	var unknown: Color = UIStyles.school_color("storm")
	_check(unknown == UIStyles.COLORS[UIStyles.SCHOOL_COLOR_UNKNOWN]
			and unknown != UIStyles.school_color("physical"),
		"an unknown school draws the muted ink, not the physical red (%s)" % unknown.to_html(false))


## 4. The float's own file keeps no school table.
func _leg_source() -> void:
	var src := FileAccess.get_file_as_string(DAMAGE_NUMBERS)
	_check(src.find("SCHOOL_COLORS") == -1,
		"damage_numbers.gd keeps no private school table")
	_check(src.find("UIStyles.school_color(") != -1,
		"the float asks the palette for its ink")
	_check(src.find("Color(1.0, 0.28, 0.25)") == -1,
		"the old physical literal is gone from the float")


## 5. The mounted layer, with a camera: the number that is DRAWN carries the ink.
func _leg_mounted() -> void:
	var camera := Camera3D.new()
	camera.name = "GateCamera"
	root.add_child(camera)
	camera.global_position = Vector3(0, 0, 5)
	camera.look_at(Vector3.ZERO, Vector3.UP)
	camera.make_current()
	await process_frame
	var target := Node3D.new()
	target.name = "GateTarget"
	root.add_child(target)
	var dn: CanvasLayer = DamageNumbersScript.new()
	dn.name = "GateDamageNumbers"
	root.add_child(dn)
	await process_frame

	dn.call("show_damage", target, 12, false, "fire")
	var fire_label := _last_label(dn)
	_check(fire_label != null, "a fire hit draws a number in a viewport with a camera")
	if fire_label != null:
		_check(fire_label.get_theme_color("font_color") == UIStyles.COLORS["school_fire"],
			"the fire number is drawn in the fire ink (%s)"
				% fire_label.get_theme_color("font_color").to_html(false))

	dn.call("show_damage", target, 12, false, "physical")
	var weapon_label := _last_label(dn)
	if weapon_label != null:
		_check(weapon_label.get_theme_color("font_color") == UIStyles.COLORS["school_physical"],
			"the weapon hit beside it is drawn in the physical ink (%s)"
				% weapon_label.get_theme_color("font_color").to_html(false))

	dn.call("show_damage", target, 12, true, "fire")
	var crit_label := _last_label(dn)
	if crit_label != null:
		_check(crit_label.get_theme_color("font_color") == DamageNumbersScript.CRIT_COLOR,
			"a crit still overrides the school ink (%s)"
				% crit_label.get_theme_color("font_color").to_html(false))
	dn.call("clear_all")
	dn.queue_free()
	target.queue_free()
	camera.queue_free()
	await process_frame


## The label of the newest active float.
func _last_label(dn: Node) -> Label:
	var anims: Array = dn.get("_active_numbers")
	if anims.is_empty():
		return null
	return anims[anims.size() - 1].get("label") as Label


## Every school spelling a `.tres` under `res://data` authors, as
## `spelling -> count`. Both fields count: a status effect says `school`, a
## skill or a projectile says `damage_type`.
func _schools_in_data() -> Dictionary:
	var found: Dictionary = {}
	var school_re := RegEx.new()
	school_re.compile("\\bschool = \"([a-z_]+)\"")
	var damage_re := RegEx.new()
	damage_re.compile("\\bdamage_type = \"([a-z_]+)\"")
	for path in _tres_files(DATA_ROOT):
		var text := FileAccess.get_file_as_string(path)
		if text == "":
			continue
		for re in [school_re, damage_re]:
			for m in re.search_all(text):
				var spelling: String = m.get_string(1)
				found[spelling] = int(found.get(spelling, 0)) + 1
	return found


func _tres_files(dir_path: String, out: Array = []) -> Array:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	for file_name in dir.get_files():
		if file_name.ends_with(".tres"):
			out.append("%s/%s" % [dir_path, file_name])
	for sub in dir.get_directories():
		_tres_files("%s/%s" % [dir_path, sub], out)
	return out
