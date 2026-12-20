## test_world_labels -- what the world DRAWS over a body obeys the one scale,
## the one palette and the body's own face.
##
## The 800x450 night frame read this round showed two things a player sees and
## no gate judged:
##
##   1. A villager's nameplate read `Town Guard [1]` in SALMON, about 20 px
##      tall with no backing, louder than the dark guard body it named. Three
##      defects in one plate (entities/floating_name.gd):
##        - the size was a hand-typed 18/20/24/32 ladder, not a type rung
##          (`npc` read 20 px, a value `UIStyles.font_rung` does not hold);
##        - the ink was five private `Color()` literals against the palette;
##        - the kind was the CALLER's guess, stamped by `Enemy._ready` before a
##          `Guard` could say it is an NPC, so the guard wore the hostile ink
##          with a level bracket.
##   2. A BRIGHT SOLID GREEN ELLIPSE floated over the grass beside the hut with
##      no shadow and no explanation. It is `TargetingManager`'s target ring:
##      unshaded (correct for a ground decal) but pulsing to emission 3.0 while
##      the builder re-created its material, its 32-segment mesh AND its tween
##      on EVERY targeting update, so at night it read as a glowing blob. The
##      seat and the glow are named law now (`highlight_seat`, the HIGHLIGHT_*
##      constants), and the nodes are built once.
##
## Run: godot --headless --path game --script res://tests/test_world_labels.gd
extends SceneTree

const FloatingName = preload("res://entities/floating_name.gd")
const TargetScript = preload("res://core/targeting/targeting_manager.gd")
const TargetFrameScript = preload("res://ui/components/target_frame.gd")

## Entity.EntityType / Relation values the law reads (a body that says it is an
## NPC, or says it is friendly, is not a hostile plate).
const TYPE_ENEMY := 2
const TYPE_NPC := 3
const RELATION_FRIENDLY := 1
const RELATION_HOSTILE := 2

var _pass := 0
var _fail := 0


func _initialize() -> void:
	await process_frame
	await _run()
	print("world_labels: %d passed, %d failed" % [_pass, _fail])
	if _pass == 0:
		print("FAIL: no assertions ran")
		quit(1)
		return
	quit(0 if _fail == 0 else 1)


func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("PASS: %s" % what)
	else:
		_fail += 1
		print("FAIL: %s" % what)


## A body shaped like the registry expects, with the two identity fields a
## plate reads.
func _probe_body(body_name: String, entity_type: int, relation: int) -> Node3D:
	var script := GDScript.new()
	script.source_code = "extends Node3D\nvar entity_type: int = 0\nvar relation: int = 0\n"
	script.reload()
	var body := Node3D.new()
	body.set_script(script)
	body.name = body_name
	body.set("entity_type", entity_type)
	body.set("relation", relation)
	root.add_child(body)
	return body


func _run() -> void:
	# The plate toggle is the LOCAL viewer's setting; a run that inherits a
	# disabled one would grade a hidden plate. Ask for it on, as the settings
	# panel does.
	var pc := root.get_node_or_null("PlayerConfig")
	if pc != null and pc.has_method("set_account_setting"):
		pc.set_account_setting("player_nameplates", true, false)
	_check(FloatingName.plates_enabled(), "nameplates are enabled for this run")

	# --- A. THE SIZE IS A TYPE RUNG ---------------------------------------
	for row in [["player", 0], ["npc", TYPE_NPC], ["enemy", TYPE_ENEMY]]:
		var body := _probe_body("Rung %s" % str(row[0]), int(row[1]), 0)
		var label: Label3D = FloatingName.ensure(body, "Body [1]", str(row[0]))
		_check(label != null, "a %s plate is built" % str(row[0]))
		if label == null:
			continue
		_check(UIStyles.snap_font(label.font_size) == label.font_size,
			"the %s plate's %d px is a type rung, not a literal (snap %d)" % [
				str(row[0]), label.font_size, UIStyles.snap_font(label.font_size)])
		var rung := String(FloatingName.KIND_RUNG.get(str(row[0]), "body"))
		_check(label.font_size == UIStyles.font_rung(rung),
			"the %s plate reads the %s rung (%d)" % [str(row[0]), rung, label.font_size])
		body.queue_free()

	var boss_body := _probe_body("Boss", TYPE_ENEMY, RELATION_HOSTILE)
	var boss_label: Label3D = FloatingName.ensure(boss_body, "Boss", "boss")
	var elite_body := _probe_body("Elite", TYPE_ENEMY, RELATION_HOSTILE)
	var elite_label: Label3D = FloatingName.ensure(elite_body, "Elite", "elite")
	_check(boss_label != null and elite_label != null
			and boss_label.font_size > elite_label.font_size,
		"a boss plate still reads larger than an elite one (%s vs %s)" % [
			str(boss_label.font_size if boss_label != null else -1),
			str(elite_label.font_size if elite_label != null else -1)])
	boss_body.queue_free()
	elite_body.queue_free()

	# --- B. THE INK IS THE PALETTE, AND THE BACKING IS THE LABEL SHADOW ----
	var npc_body := _probe_body("Elder", TYPE_NPC, RELATION_FRIENDLY)
	var npc_label: Label3D = FloatingName.ensure(npc_body, "Village Elder", "npc")
	_check(npc_label != null and npc_label.modulate.is_equal_approx(UIStyles.COLORS.text_gold),
		"an NPC plate is written in the palette's text_gold (%s)" % str(
			npc_label.modulate if npc_label != null else Color.BLACK))
	var hostile := _probe_body("Wolf", TYPE_ENEMY, RELATION_HOSTILE)
	var hostile_label: Label3D = FloatingName.ensure(hostile, "Wolf [3]", "enemy")
	_check(hostile_label != null and hostile_label.modulate.is_equal_approx(UIStyles.COLORS.error),
		"a hostile plate is written in the palette's error (%s)" % str(
			hostile_label.modulate if hostile_label != null else Color.BLACK))
	_check(npc_label != null and npc_label.outline_size >= FloatingName.MIN_OUTLINE,
		"the plate carries a backing outline (%d px)" % (
			npc_label.outline_size if npc_label != null else 0))
	_check(npc_label != null
			and npc_label.outline_modulate.is_equal_approx(UIStyles.COLORS.shadow),
		"the backing is the one authored label shadow (%s)" % str(
			npc_label.outline_modulate if npc_label != null else Color.BLACK))

	# --- C. THE FACE IS THE BODY'S, NOT THE CALLER'S GUESS -----------------
	# The measured defect: `Enemy._ready` stamped "enemy", a `Guard` then set
	# entity_type = NPC, and the plate kept the hostile salmon.
	_check(FloatingName.plate_kind_for(npc_body, "enemy") == "npc",
		"a body that says it is an NPC is not given the hostile plate")
	_check(FloatingName.plate_kind_for(hostile, "enemy") == "enemy",
		"a genuinely hostile body keeps the hostile plate (the law is not a blanket)")
	var restamped: Label3D = FloatingName.ensure(npc_body, "Town Guard [1]", "enemy")
	_check(restamped != null and restamped.modulate.is_equal_approx(UIStyles.COLORS.text_gold),
		"a guard's restamp reads the NPC ink, not the hostile salmon (%s)" % str(
			restamped.modulate if restamped != null else Color.BLACK))
	_check(FloatingName.plate_kind_for(boss_body, "boss") == "boss",
		"an AUTHORED face (boss) passes through the face law")

	# The words a surface walk reads: name plus level, in one string.
	var words: String = FloatingName.compose_text("Town Guard", 1)
	_check(words.contains("Town Guard") and words.contains("1"),
		"the plate's text names the body and its level ('%s')" % words)
	_check(restamped != null and restamped.text == words,
		"the built plate carries those exact words ('%s')" % (
			restamped.text if restamped != null else ""))

	# --- F. SCENE-AUTHORED PLATES BILLBOARD TOO (no mirrored names) --------
	# The underworld frame showed "Deep Warden" mirrored when the NPC faced
	# away: its scene-authored NameLabel shipped with billboard OFF and
	# double_sided ON, and ensure() set those two properties only on labels it
	# created itself. Every scene-authored plate must now become a camera-facing
	# single-face label.
	for scene_path in ["res://scenes/npcs/deep_warden.tscn", "res://scenes/npcs/npc_base.tscn",
			"res://scenes/npcs/merchant_general.tscn", "res://scenes/npcs/blacksmith_village.tscn",
			"res://scenes/npcs/village_elder.tscn"]:
		var spacked: PackedScene = load(scene_path)
		if spacked == null:
			_check(false, "scene %s loads" % scene_path)
			continue
		var sbody: Node3D = spacked.instantiate() as Node3D
		var slabel: Label3D = sbody.get_node_or_null("NameLabel") as Label3D
		_check(slabel != null and slabel.billboard == BaseMaterial3D.BILLBOARD_DISABLED,
			"%s authors an unbillboarded NameLabel (the old defect)" % scene_path.get_file())
		var sshow: Label3D = FloatingName.ensure(sbody, "Deep Warden", "npc")
		_check(sshow != null and sshow == slabel
				and sshow.billboard == BaseMaterial3D.BILLBOARD_ENABLED
				and not sshow.double_sided,
			"%s plate is billboarded and single-sided after ensure (faces the camera from any side)" % scene_path.get_file())
		sbody.free()

	npc_body.queue_free()
	hostile.queue_free()
	await process_frame

	# --- E. A READOUT'S INK GRADES WITH THE RATIO -------------------------
	# The 800x450 frame showed a guard at FULL health reading `HP: 300 / 300`
	# in the danger red. The plate itself draws no HP (it is name + level), so
	# the law lives where the number is drawn -- `TargetFrame.health_ink_key` --
	# and both the bar's fill and the readout's ink read it. Three rungs, three
	# palette keys, no second ramp.
	for row in [[100, 100, "success"], [60, 100, "success"], [30, 100, "warning"],
			[25, 100, "error"], [5, 100, "error"]]:
		var key: String = TargetFrameScript.health_ink_key(int(row[0]), int(row[1]))
		_check(key == String(row[2]),
			"%d of %d health answers the '%s' band (got '%s')" % [
				int(row[0]), int(row[1]), str(row[2]), key])
		_check(UIStyles.COLORS.has(key),
			"the '%s' band is a real palette key (%s)" % [key, str(UIStyles.COLORS.get(key, Color.BLACK))])
	_check(TargetFrameScript.health_ink_key(0, 0) == "success",
		"a body with no maximum cannot read as dying (the law floors at healthy)")
	var bands: Array = []
	for ratio in [1.0, 0.4, 0.1]:
		var k: String = TargetFrameScript.health_ink_key(int(round(ratio * 100.0)), 100)
		if not bands.has(k):
			bands.append(k)
	_check(bands.size() == 3, "the three ratios answer three distinct bands (%s)" % str(bands))

	# --- D. THE TARGET RING IS SEATED, AND ITS GLOW IS BOUNDED ------------
	# The lift runs along the body's OWN up (the radial on the globe), not world
	# +Y: this seat is ~25.4 deg north of the pole, so the two lifts differ.
	var ring_body := Vector3(3.0, 7.5, -2.0)
	var ring_radial: Vector3 = ring_body.normalized()
	var seat: Vector3 = TargetScript.highlight_seat(ring_body)
	var seat_off: Vector3 = seat - ring_body
	_check(absf(seat_off.length() - TargetScript.HIGHLIGHT_LIFT) <= 0.0001
			and seat_off.normalized().dot(ring_radial) > 0.999,
		"the ring sits at the body's own contact point + %.2f m along its radial (%s)" % [
			TargetScript.HIGHLIGHT_LIFT, str(seat)])
	var world_y_seat := Vector3(ring_body.x, ring_body.y + TargetScript.HIGHLIGHT_LIFT, ring_body.z)
	var world_y_off: Vector3 = world_y_seat - ring_body
	_check(world_y_off.angle_to(seat_off) > 0.02,
		"a world-Y lift would be %.1f deg and %.3f m off the radial seat -- the negative control" % [
			rad_to_deg(world_y_off.angle_to(seat_off)), (world_y_seat - seat).length()])
	_check(TargetScript.HIGHLIGHT_ALPHA <= 0.3,
		"the ring's ink is a decal alpha (%.2f)" % TargetScript.HIGHLIGHT_ALPHA)
	_check(TargetScript.HIGHLIGHT_PULSE_HIGH <= 1.5,
		"the pulse cannot reach the old 3.0 glow (ceiling %.2f)" % TargetScript.HIGHLIGHT_PULSE_HIGH)
	_check(TargetScript.HIGHLIGHT_PULSE_LOW < TargetScript.HIGHLIGHT_PULSE_HIGH,
		"the pulse still moves (%.2f -> %.2f)" % [
			TargetScript.HIGHLIGHT_PULSE_LOW, TargetScript.HIGHLIGHT_PULSE_HIGH])

	var tm := root.get_node_or_null("TargetingManager")
	_check(tm != null, "the live targeting manager is in the tree")
	if tm != null:
		tm._create_or_update_highlight_mesh(Vector3(1.0, 2.0, 3.0), Color(0.2, 0.9, 0.3), 1.0, TYPE_ENEMY)
		var mesh_one: Object = tm.get("_highlight_mesh")
		var mat_one: Object = tm.get("_highlight_material")
		var tween_one: Object = tm.get("_highlight_tween")
		await process_frame
		# A second targeting update for the SAME radius must reuse all three.
		tm._create_or_update_highlight_mesh(Vector3(4.0, 5.0, 6.0), Color(0.2, 0.9, 0.3), 1.0, TYPE_ENEMY)
		await process_frame
		_check(mesh_one != null and mesh_one == tm.get("_highlight_mesh"),
			"a repeated targeting update reuses the ONE ring mesh")
		_check(mat_one != null and mat_one == tm.get("_highlight_material"),
			"a repeated targeting update reuses the ONE material")
		_check(tween_one != null and tween_one == tm.get("_highlight_tween"),
			"a repeated targeting update does not restart the pulse (no strobe)")
		var node: Node3D = tm.get("_highlight_node")
		var ring_at := Vector3(4.0, 5.0, 6.0)
		var want_seat: Vector3 = ring_at + ring_at.normalized() * TargetScript.HIGHLIGHT_LIFT
		_check(node != null and node.is_inside_tree()
				and node.global_position.is_equal_approx(want_seat),
			"the ring follows the target's own seat, lifted along its radial (%s)" % str(
				node.global_position if node != null else Vector3.ZERO))
		var mat: StandardMaterial3D = tm.get("_highlight_material")
		_check(mat != null and mat.albedo_color.a <= 0.3,
			"the built ring's ink is a decal alpha (%.2f)" % (
				mat.albedo_color.a if mat != null else 1.0))
		_check(mat != null and mat.emission_energy_multiplier <= 1.5,
			"the built ring's glow is bounded (%.2f)" % (
				mat.emission_energy_multiplier if mat != null else 99.0))
		# A radius CHANGE is the one case that rebuilds the mesh (and only it).
		tm._create_or_update_highlight_mesh(Vector3(4.0, 5.0, 6.0), Color(0.2, 0.9, 0.3), 2.0, TYPE_ENEMY)
		await process_frame
		_check(tm.get("_highlight_mesh") == mesh_one and is_equal_approx(
				float(tm.get("_highlight_radius")), 2.0),
			"a radius change rebuilds the ring at the new size (%.2f m)" % float(
				tm.get("_highlight_radius")))
		tm._hide_3d_highlight()
		_check(not bool(tm.is_highlight_visible()),
			"clearing the target hides the ring")
