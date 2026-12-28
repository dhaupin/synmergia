## MaterialShare -- one live material for every static draw whose material state is already identical.
##
## Measured on the boot globe (T096): 366 material instances in use, only 212
## distinct StandardMaterial3D states. The duplicates are static: detail
## props mint one StandardMaterial3D per placed flower/bush/ore/mushroom, the
## two ankhs mint one per box, and every merged dress structure mints its own
## wood/stone/gold/pitch material even when another structure already holds
## the same colour. Sharing ONE instance per identical state cuts the material
## resources the renderer holds (and its state changes) without moving a
## vertex, a draw or a colour.
##
## The rules that keep it safe, each a gate in `test_dress_merge`:
##   - StandardMaterial3D only. A ShaderMaterial, a material with a script or
##     with metadata is never touched (its parameters may be driven per draw);
##   - the key is the FULL stored state of the material (every
##     PROPERTY_USAGE_STORAGE property except the resource identity fields;
##     textures and sub-resources by instance id). Two materials share only
##     when every colour, scalar, flag, UV transform and texture agrees;
##   - the representative is the MOST-USED instance in the group (first seen
##     on a tie), so a builder's shared static material (`_SAND`, `_IRON`,
##     `_STONE_LIGHT`, ...) stays itself and only private duplicates point at
##     it;
##   - DYNAMIC OWNERS keep their own materials: nodes under a script that
##     writes a material at runtime or draws a custom pass (markers, sky
##     sun/moon/signs, blessed marks, harbor lamps, bodies/enemies/guards,
##     the player), nodes whose name a script pulses (`Glow`, `StarN`, `Mote`,
##     `Halo`, `SunDisc`, `BuoyLanternGlassN`) and the water pieces (pinned
##     probe handles). A dedupe that shared a pulsing glow material would
##     make one lamp's night flip change every lamp in the world;
##   - idempotent: a second pass over the same tree replaces nothing.
##
## `trim_shadow_casters(root)` is the companion cut: a draw that is
## transparent (water, glass, halo), unshaded, a near-black albedo emitter, or
## a glow/mote/stars card (`Glow`, `MoteN`, `StarN`) casts no meaningful
## shadow, so its shadow pass draw is turned off. Solid shaded stone/wood/cloth
## and glowing BUT solid crystal/rune dress keep casting. Measured on the boot
## globe: the water pieces and sky sun/stars were already OFF; the rule turns
## off the 4 marker glow strips and the 8 blessed-mark motes.
extends RefCounted

## Scripts that own material state at runtime (a per-frame pulse, a dusk lamp
## flip) or render through a custom path. Their subtrees are never
## re-materialed.
const DYNAMIC_SCRIPTS: Array = [
	"moon_gate.gd", "ancient_door.gd", "concord_stone.gd", "blessed_mark.gd",
	"sky_sun.gd", "sky_moon.gd", "sky_sign_renderer.gd", "harbor_lights.gd",
	"enemy.gd", "guard.gd", "npc_entity.gd", "globe_player.gd", "player_base.gd",
	"marker_body.gd",
]
## Node names a script rewrites every frame (or probe handles with their own
## material contract).
const DYNAMIC_NAMES: Array = ["Glow", "Mote", "Halo", "SunDisc", "BodyPlaceholder", "WaterShell"]
const DYNAMIC_PREFIXES: Array = ["WaterFalls_", "WaterCorridor_", "BuoyLanternGlass"]

## Material resource fields that differ between two otherwise identical
## materials and must NOT enter the state key.
const IDENTITY_PROPS: Array = [
	"resource_name", "resource_path", "resource_local_to_scene",
	"resource_scene_unique_id", "script",
]

## Near-black albedo at or below this luminance with emission on is an emitter
## (a glow strip painted dark): its silhouette shadow is noise.
const EMITTER_LUMINANCE_MAX: float = 0.18

## Node handles that are light, not solid: an additive/emissive glow strip or a
## floating mote card never casts a meaningful shadow.
const SHADOWLESS_NAMES: Array = ["Glow", "Mote"]


## Share identical static materials under `root`. Returns
## {"groups", "replaced", "materials_before", "materials_after",
##  "skipped_dynamic", "skipped_nonstd"}.
static func dedupe_under(root: Node) -> Dictionary:
	var report: Dictionary = {"groups": 0, "replaced": 0, "materials_before": 0,
		"materials_after": 0, "skipped_dynamic": 0, "skipped_nonstd": 0}
	if root == null:
		return report
	var by_id: Dictionary = {}   # material instance id -> StandardMaterial3D
	var uses: Dictionary = {}    # material instance id -> Array of draw entries
	var order: Array = []        # first-seen instance ids
	_collect(root, by_id, uses, order, report)
	report["materials_before"] = order.size()
	# Group the distinct instances by full stored state.
	var groups: Dictionary = {}
	for id in order:
		var sig: String = _signature(by_id[id] as StandardMaterial3D)
		if not groups.has(sig):
			groups[sig] = []
		(groups[sig] as Array).append(id)
	var alive: Dictionary = {}
	for id in order:
		alive[id] = true
	for sig in groups:
		var ids: Array = groups[sig]
		if ids.size() < 2:
			continue
		# Representative = most-used instance (first seen on a tie).
		var rep: int = int(ids[0])
		var rep_uses: int = (uses[rep] as Array).size()
		for id in ids:
			var n_uses: int = (uses[id] as Array).size()
			if n_uses > rep_uses:
				rep = int(id)
				rep_uses = n_uses
		var rep_mat: Material = by_id[rep]
		for id in ids:
			if int(id) == rep:
				continue
			for entry in (uses[id] as Array):
				_assign(entry, rep_mat)
				report["replaced"] = int(report["replaced"]) + 1
			alive.erase(id)
		report["groups"] = int(report["groups"]) + 1
	report["materials_after"] = alive.size()
	return report


## Turn OFF shadow casting on transparent, unshaded and near-black emitter
## draws under `root`. Returns {"turned_off", "kept", "already_off"}.
static func trim_shadow_casters(root: Node) -> Dictionary:
	var report: Dictionary = {"turned_off": 0, "kept": 0, "already_off": 0}
	if root == null:
		return report
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		var gi: GeometryInstance3D = null
		if n is MultiMeshInstance3D:
			gi = n as MultiMeshInstance3D
		elif n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			gi = n as MeshInstance3D
		if gi == null:
			continue
		if gi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			report["already_off"] = int(report["already_off"]) + 1
			continue
		if _name_casts_no_shadow(n) or _material_casts_no_shadow(n):
			gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			report["turned_off"] = int(report["turned_off"]) + 1
		else:
			report["kept"] = int(report["kept"]) + 1
	return report


## True when every active material of the draw is a StandardMaterial3D that
## casts no meaningful shadow (see EMITTER_LUMINANCE_MAX).
static func _material_casts_no_shadow(n: Node) -> bool:
	var mats: Array = []
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			return false
		for i in range(mi.mesh.get_surface_count()):
			var m: Material = mi.get_active_material(i)
			if m != null:
				mats.append(m)
	elif n is MultiMeshInstance3D:
		var mmi := n as MultiMeshInstance3D
		if mmi.material_override != null:
			mats.append(mmi.material_override)
		elif mmi.multimesh != null and mmi.multimesh.mesh != null:
			for i in range(mmi.multimesh.mesh.get_surface_count()):
				var m2: Material = mmi.multimesh.mesh.surface_get_material(i)
				if m2 != null:
					mats.append(m2)
	if mats.is_empty():
		return false
	for m in mats:
		if not (m is StandardMaterial3D):
			return false
		if not _std_casts_no_shadow(m as StandardMaterial3D):
			return false
	return true


## A glow strip / mote / sky star handle casts no meaningful shadow.
static func _name_casts_no_shadow(n: Node) -> bool:
	var nm: String = String(n.name)
	if SHADOWLESS_NAMES.has(nm):
		return true
	if nm.begins_with("Mote") or nm.begins_with("Glow"):
		return true
	return _star_name(nm)


static func _std_casts_no_shadow(s: StandardMaterial3D) -> bool:
	if s.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		return true
	if s.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
		return true
	if s.emission_enabled and s.albedo_color.get_luminance() <= EMITTER_LUMINANCE_MAX:
		return true
	return false


## Walk `root` once and bucket every static draw's StandardMaterial3D entry.
static func _collect(root: Node, by_id: Dictionary, uses: Dictionary, order: Array, report: Dictionary) -> void:
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c in n.get_children():
			stack.append(c)
		var dynamic: bool = _is_dynamic(n)
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh == null:
				continue
			if mi.material_override != null:
				_add(mi, mi.material_override, "override", -1, dynamic, by_id, uses, order, report)
			else:
				for i in range(mi.mesh.get_surface_count()):
					var sm: Material = mi.mesh.surface_get_material(i)
					if sm != null:
						_add(mi, sm, "surface", i, dynamic, by_id, uses, order, report)
		elif n is MultiMeshInstance3D:
			var mmi := n as MultiMeshInstance3D
			if mmi.material_override != null:
				_add(mmi, mmi.material_override, "mm_override", -1, dynamic, by_id, uses, order, report)
			elif mmi.multimesh != null and mmi.multimesh.mesh != null \
					and mmi.multimesh.mesh.get_surface_count() == 1:
				var mm: Material = mmi.multimesh.mesh.surface_get_material(0)
				if mm != null:
					_add(mmi, mm, "mm_surface", 0, dynamic, by_id, uses, order, report)


static func _add(node: GeometryInstance3D, mat: Material, kind: String, surface: int, dynamic: bool,
		by_id: Dictionary, uses: Dictionary, order: Array, report: Dictionary) -> void:
	if dynamic:
		report["skipped_dynamic"] = int(report["skipped_dynamic"]) + 1
		return
	if not (mat is StandardMaterial3D) or mat.get_script() != null or not mat.get_meta_list().is_empty():
		report["skipped_nonstd"] = int(report["skipped_nonstd"]) + 1
		return
	var id: int = mat.get_instance_id()
	if not by_id.has(id):
		by_id[id] = mat
		uses[id] = []
		order.append(id)
	(uses[id] as Array).append({"node": node, "kind": kind, "surface": surface})


static func _assign(entry: Dictionary, rep: Material) -> void:
	var node: GeometryInstance3D = entry["node"]
	if not is_instance_valid(node):
		return
	match str(entry["kind"]):
		"override":
			(node as MeshInstance3D).material_override = rep
		"surface":
			(node as MeshInstance3D).set_surface_override_material(int(entry["surface"]), rep)
		"mm_override":
			(node as MultiMeshInstance3D).material_override = rep
		"mm_surface":
			(node as MultiMeshInstance3D).material_override = rep


## A dynamic node or a node under a dynamic script keeps its own materials.
static func _is_dynamic(n: Node) -> bool:
	var cur: Node = n
	while cur != null:
		var nm: String = String(cur.name)
		for dn in DYNAMIC_NAMES:
			if nm == dn:
				return true
		for dp in DYNAMIC_PREFIXES:
			if nm.begins_with(dp):
				return true
		if _star_name(nm):
			return true
		var s = cur.get_script()
		if s != null:
			var file: String = str(s.resource_path).get_file()
			if DYNAMIC_SCRIPTS.has(file):
				return true
		cur = cur.get_parent()
	return false


## Sky sign stars are named Star0..StarN.
static func _star_name(nm: String) -> bool:
	if not nm.begins_with("Star"):
		return false
	var rest: String = nm.substr(4)
	if rest.is_empty():
		return false
	for i in range(rest.length()):
		var ch: String = rest[i]
		if ch < "0" or ch > "9":
			return false
	return true


## The full stored state of a StandardMaterial3D, identity fields excluded;
## textures and sub-resources are keyed by instance id.
static func _signature(m: StandardMaterial3D) -> String:
	var parts: PackedStringArray = []
	for p in m.get_property_list():
		if int(p["usage"]) & PROPERTY_USAGE_STORAGE == 0:
			continue
		var n: String = str(p["name"])
		if IDENTITY_PROPS.has(n):
			continue
		var v = m.get(n)
		if v is Resource:
			parts.append("%s=res%d" % [n, (v as Resource).get_instance_id() if v != null else 0])
		else:
			parts.append("%s=%s" % [n, str(v)])
	return "|".join(parts)
