## NPCEntity -- unified NPC entity that reads offerings from NPCData.
## Unified NPC entity -- reads includes[] from NPCData and dispatches to the correct panel/service on interact.
## Each NPC has one or more offerings in npc_data.includes[].
## on_interact() reads the offering and routes to the appropriate panel.
extends "res://core/entities/entity.gd"
class_name NPCEntity

const NPCData = preload("res://core/schemas/npc_data.gd")
const ModelData = preload("res://core/schemas/model_data.gd")
const BodyFinish = preload("res://core/world/body_finish.gd")
const SkinMerge = preload("res://core/world/skin_merge.gd")
const NPCOffering = preload("res://core/schemas/npc_offering.gd")
const QuestGiverMarker = preload("res://core/world/quest_giver_marker.gd")
## Quest-giver badge poll: signals refresh immediately; this slow poll catches
## the local player changing after the NPC spawned.
const QUEST_MARKER_POLL: float = 0.5
var _quest_marker_poll: float = 0.0
var _quest_marker_bound: bool = false
# MenuManager and ShopUI are UI scripts (T097): preloading them here dragged
# the whole HUD/menu tree (menu_manager -> hud_layer -> chat_ui, shop_ui,
# ui_panel, ...) into the autoload compile at boot through SpawnService ->
# npc_entity. They load on the first interaction that opens a panel; every
# NPC that never opens one never pays for them.
const MENU_MANAGER_PATH := "res://ui/components/menu_manager.gd"
const SHOP_UI_PATH := "res://ui/components/shop_ui.gd"

static func _menu_manager() -> Script:
	return load(MENU_MANAGER_PATH) as Script

static func _shop_ui() -> Script:
	return load(SHOP_UI_PATH) as Script
## The door table for the service legs (see npc_menu_doors.gd). It is a file
## of its own with no autoload names, so a --script gate can read it without
## compiling this script (which names DataService).
const MenuDoors = preload("res://core/entities/npc_menu_doors.gd")

## Set by SpawnService when the entity is placed
var npc_data: NPCData = null

## Hitbox Profile System: cached profile (null until _ready resolves).
var _hitbox_profile_cache: HitboxProfile = null
var _model_anim: AnimationPlayer = null
## LOD chain (T097): level -> mounted root, the record it answers to, and each
## skinned variant's own player. Empty when the record authors no chain.
var _model_lod_roots: Dictionary = {}
var _model_lod_level: int = 0
var _lod_anims: Dictionary = {}
var _model_lod_data: ModelData = null
## THE STAND LAW has run for this body (see stand_on_radial).
var _stood_once: bool = false

func _ready() -> void:
	entity_type = EntityType.NPC
	relation = Relation.FRIENDLY
	add_to_group("offering_npcs")
	super._ready()
	if npc_data != null:
		npc_data.normalize_includes()
	_apply_hitbox_profile()
	_mount_model()
	_play_model_idle()
	_bind_quest_marker_signals()
	_refresh_quest_marker()


func _process(delta: float) -> void:
	if not _quest_marker_bound:
		_bind_quest_marker_signals()
	_quest_marker_poll += delta
	if _quest_marker_poll >= QUEST_MARKER_POLL:
		_quest_marker_poll = 0.0
		_refresh_quest_marker()


func _bind_quest_marker_signals() -> void:
	if _quest_marker_bound:
		return
	var qs := get_node_or_null("/root/QuestService")
	if qs == null:
		return
	_quest_marker_bound = true
	for sig in ["quest_accepted", "quest_completed", "quest_rewarded", "quest_reset", "quest_failed", "quest_unlocked"]:
		if qs.has_signal(sig) and not qs.is_connected(sig, _on_quest_marker_changed):
			qs.connect(sig, _on_quest_marker_changed)


func _on_quest_marker_changed(_a: Variant = null, _b: Variant = null, _c: Variant = null, _d: Variant = null) -> void:
	_refresh_quest_marker()


func _refresh_quest_marker() -> void:
	if npc_data == null:
		return
	QuestGiverMarker.refresh(self)


## The gold "!" above this NPC's head while they offer an available quest.
func quest_giver_marker() -> Label3D:
	return get_node_or_null(QuestGiverMarker.MARKER_NAME) as Label3D


## THE STAND LAW (the sideways capitol, measured in the real world): a body's
## up is the LOCAL RADIAL, never world +Y. The roster places a capitol NPC
## under `capitol_monolith`, whose own node basis is a tangent frame, and
## `GlobeWorld._align_radial` writes a LOCAL basis -- so the monolith's
## rotation composed with it and all nine capitol bodies stood 87.1-87.3 deg
## off their own radial while the eight village bodies measured 0.0 deg.
## A body that derives its own up from its seat cannot be wrong by parenting,
## and it is the same one-frame stand `Enemy._stand_at_rest` does (the spawn
## door sets `global_position` AFTER `add_child`, so `_ready` is too early).
func _physics_process(_delta: float) -> void:
	_apply_model_lod()
	if _stood_once:
		return
	_stood_once = true
	stand_on_radial(surface_up())


## Stand this body on `up`, KEEPING the yaw it was authored with. The face is
## the body's -Z (the model's +Z after the mount's half turn), so the body's
## own -Z is projected onto the new horizon and kept: an NPC the world turned
## is never spun by being stood up. The basis math lives in `SeatLaw`, the one
## owner -- the hero body stands with the same call.
func stand_on_radial(up: Vector3) -> void:
	SeatLaw.stand(self, up)


## The body's up: the local planet radial when a planet frame exists (spherical
## world), else classic Y -- the ONE law (`SeatLaw.planet_up`), the same call
## `Enemy._surface_up` makes. This was a second copy of the frame, read through
## the local player, and it kept the zero-centre defect: it treated a centre of
## (0,0,0) as "no frame", so on a globe whose centre IS the origin (the 1200 m
## moon, the 100 m bench) every NPC lay on world +Y.
func surface_up() -> Vector3:
	return SeatLaw.planet_up(self)


## Hitbox Profile System: apply npc_data.hitbox_profile_id (default
## hitbox_npc) to the scene-authored CollisionShape3D, or build one.
## Keeps NPC capsule size a data edit instead of a per-scene edit.
func _apply_hitbox_profile() -> void:
	if DataService == null:
		return
	var profile_id := "hitbox_npc"
	if npc_data != null:
		var requested = npc_data.get("hitbox_profile_id")
		if requested != null and not str(requested).is_empty():
			profile_id = str(requested)
	var profile: HitboxProfile = DataService.get_hitbox_profile(profile_id)
	if profile == null:
		return
	_hitbox_profile_cache = profile
	var shape_node := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if shape_node == null:
		# Deferred: _ready-time tree setup can reject sync adds.
		shape_node = CollisionShape3D.new()
		shape_node.name = "CollisionShape3D"
		add_child.call_deferred(shape_node)
	shape_node.shape = profile.build_shape(1.0)
	var dims: Dictionary = profile.get_dims(1.0)
	shape_node.position = Vector3(0.0, float(dims["offset"]), 0.0)


## ============================================================================
## NPC DRESS (round 10): the deterministic garment accent.
##
## The GLB bodies are shared builder families whose authored cloth materials
## sit near grey, so a street of villagers read as the same pale mannequin
## repeated. The accent is a pure function of the NPC's own id and model:
## three family palettes (village earthy, capitol navy/crimson, travel
## indigo/terracotta/forest) plus a small deterministic hue/sat/value jitter.
## `BodyFinish.dress` applies it to the cloth family only.
## ============================================================================
const DRESS_FAMILY_VILLAGE: String = "village"
const DRESS_FAMILY_CAPITOL: String = "capitol"
const DRESS_FAMILY_TRAVEL: String = "travel"

## HSV triples (hue, saturation, value) per family.
const DRESS_PALETTES: Dictionary = {
	"village": [
		Vector3(0.27, 0.44, 0.52),   # moss green
		Vector3(0.06, 0.46, 0.50),   # russet
		Vector3(0.20, 0.30, 0.56),   # sage
		Vector3(0.58, 0.34, 0.48),   # slate blue
		Vector3(0.11, 0.48, 0.56),   # ochre
		Vector3(0.33, 0.38, 0.46),   # fern
	],
	"capitol": [
		Vector3(0.62, 0.52, 0.42),   # royal navy
		Vector3(0.99, 0.52, 0.46),   # crimson
		Vector3(0.93, 0.45, 0.40),   # wine
		Vector3(0.50, 0.46, 0.42),   # deep teal
		Vector3(0.75, 0.42, 0.42),   # royal purple
		Vector3(0.10, 0.46, 0.52),   # antique gold-brown
	],
	"travel": [
		Vector3(0.64, 0.42, 0.44),   # indigo
		Vector3(0.03, 0.46, 0.50),   # terracotta
		Vector3(0.36, 0.40, 0.42),   # forest
		Vector3(0.55, 0.42, 0.48),   # sea blue
		Vector3(0.09, 0.34, 0.54),   # sand
		Vector3(0.80, 0.36, 0.42),   # aubergine
	],
}


## Which palette family an NPC belongs to, read off its own id first (the
## blacksmith/herbalist/trainer models are shared between the village and the
## capitol, so the id is the truth), then its model id.
static func dress_family(npc_id: String, model_id: String) -> String:
	var idn: String = npc_id.to_lower()
	if idn.contains("capital"):
		return DRESS_FAMILY_CAPITOL
	if idn.contains("village") or idn.contains("fenwick"):
		return DRESS_FAMILY_VILLAGE
	var mid: String = model_id.to_lower()
	if mid.contains("capital"):
		return DRESS_FAMILY_CAPITOL
	if mid.contains("village") or mid.contains("fenwick"):
		return DRESS_FAMILY_VILLAGE
	return DRESS_FAMILY_TRAVEL


## The deterministic accent colour for one NPC (alpha 1.0). Same id + model
## always answers the same colour; a different id picks a different palette
## stop and a small bounded hue/sat/value jitter.
static func dress_accent(npc_id: String, model_id: String) -> Color:
	var fam: String = dress_family(npc_id, model_id)
	var pal: Array = DRESS_PALETTES.get(fam, DRESS_PALETTES["travel"])
	var key: String = npc_id + "|" + model_id
	var h: int = key.hash()
	var base: Vector3 = pal[absi(h) % pal.size()]
	var j1: float = float((h >> 8) & 0xFF) / 255.0
	var j2: float = float((h >> 16) & 0xFF) / 255.0
	var hue: float = fposmod(base.x + (j1 - 0.5) * 0.05, 1.0)
	var sat: float = clampf(base.y * (0.9 + 0.22 * j2), 0.15, 0.9)
	var val: float = clampf(base.z * (0.92 + 0.16 * j1), 0.2, 0.85)
	return Color.from_hsv(hue, sat, val, 1.0)


## Mount the NPC's ModelData body. A scene without a model_id keeps its
## authored composition; a bad id is a data error, never a path fallback.
func _mount_model() -> void:
	if npc_data == null or npc_data.model_id.is_empty() or DataService == null:
		return
	if get_node_or_null("ModelRoot") != null:
		return
	var model: ModelData = DataService.get_model(npc_data.model_id)
	if model == null:
		GameLog.warn("NPCEntity: model_id not found: " + npc_data.model_id)
		return
	if model.asset_path.is_empty():
		GameLog.warn("NPCEntity: model asset path is empty")
		return
	var svc := get_node_or_null("/root/ModelStreamService") as ModelStreamDispatcher
	var packed: PackedScene = null
	if svc != null:
		packed = svc.packed_for(model.asset_path)
	else:
		packed = load(model.asset_path) as PackedScene
	if packed == null:
		if svc != null and ModelStreamLaw.is_streamed(model.asset_path):
			# Web streams the actor GLBs (#336): ask for the bytes and retry on
			# model_ready. The placeholder composition stands in until then.
			if not svc.model_ready.is_connected(_on_model_ready):
				svc.model_ready.connect(_on_model_ready)
			svc.request(model.asset_path)
			return
		if not ResourceLoader.exists(model.asset_path):
			GameLog.warn("NPCEntity: model asset missing: " + model.asset_path)
			return
		GameLog.warn("NPCEntity: model asset failed to load: " + model.asset_path)
		return
	var root := Node3D.new()
	root.name = "ModelRoot"
	add_child(root)
	var inst := packed.instantiate()
	inst.name = model.id
	# Before the player enters the tree: an absolute root_node baked by a
	# previous runtime override would resolve to nothing here and the engine
	# would warn "invalid root_node path" on the first frame.
	_normalize_anim_roots(inst)
	root.add_child(inst)
	# THE BODY FINISH: albedo lift + fresnel rim + the body light layer, so a
	# villager seen against the sun reads as a figure, not a black box.
	BodyFinish.finish(inst)
	# THE NPC DRESS (round 10): the garment cloth takes a deterministic accent
	# from the NPC's own id + model, so a street reads as dressed individuals.
	# Geometry, scale, facing and animation are untouched.
	var accent: Color = dress_accent(str(npc_data.id), str(npc_data.model_id))
	BodyFinish.dress(inst, accent)
	# THE SKINNED FOLD. A body imports as 40-216 parts that share ONE Skin, so
	# folding them per material is pure surface concatenation (whole roster
	# folded at mount, vertices exact, 0 refusals). SkinMerge.fold_if_enabled
	# is the ONE mount door: it follows the quality law (data/quality
	# `skin_merge`) so the WEB client gets it too, and honours SYN_SKIN_MERGE=1/0
	# for a native A/B frame. The enemy and hero mounts call the same door.
	SkinMerge.fold_if_enabled(inst)
	root.scale = Vector3.ONE * model.scale
	# Face travel -Z like every other entity. The GLBs are authored with the
	# face on +Z (the JSON/glTF axis flip of Blender's -Y front), so both other
	# actor mounts turn the root a half turn: Enemy._mount_base_model and
	# PlayerBodyModel. Without it an NPC stands with its back to the player.
	root.rotation.y = PI
	_model_anim = _find_anim_player(inst)
	_model_lod_data = model
	_mount_lod_chain(model)
	# THE SCENE MESH IS A FALLBACK, NOT THE BODY. Every villager scene ships a
	# bare cylinder named BodyMesh (the elder, the merchant, the deep warden),
	# and a mount that leaves it drawn puts a robe through the person -- the
	# same defect the hero's gold ball (round 35) and the guard's capsule
	# (round 41) had, one actor class over. One hide pass, the law Enemy
	# already applies to its own authored placeholder.
	_hide_placeholder_bodies()


## A streamed model landed (#336): re-mount once if this body is still bare.
func _on_model_ready(path: String) -> void:
	if npc_data == null or DataService == null:
		return
	var model: ModelData = DataService.get_model(npc_data.model_id)
	if model == null:
		return
	if model.asset_path == path:
		_mount_model()
		return
	# A streamed LOD variant landed after the base: build the level now and
	# take the level this distance earns in the same frame.
	if model.has_lod() and path in model.lod_asset_paths and get_node_or_null("ModelRoot") != null:
		_mount_lod_chain(model)
		_apply_model_lod()


## Hide every scene-authored MeshInstance3D once a body is in the tree. The
## NAME is not the test: a direct mesh child of an NPC is a placeholder by
## definition, because the record is the only body path (ModelData). The
## blacksmith scene ships no placeholder at all, which is why this is a loop
## and not a lookup of one node name.
func _hide_placeholder_bodies() -> void:
	for child in get_children():
		if child is MeshInstance3D:
			(child as MeshInstance3D).visible = false


## A .glb AnimationPlayer's root_node is where its track paths start
## (`rig_blacksmith/Skeleton3D:arm_r`), so it must stay RELATIVE to the
## imported model root. A runtime override with `get_path()` is absolute and
## dies the moment the model is re-parented (the village moves under
## WorldRoot) -- the "invalid root_node path" boot warning. Point every
## player at the imported root by depth, never by an absolute path.
func _normalize_anim_roots(top: Node) -> void:
	for ap in _anim_players(top):
		var depth := 0
		var n: Node = ap
		while n != null and n != top:
			n = n.get_parent()
			depth += 1
		if n == top and depth > 0:
			ap.root_node = NodePath("../".repeat(depth - 1) + "..")


func _anim_players(n: Node, out: Array = []) -> Array:
	if n is AnimationPlayer:
		out.append(n)
	for c in n.get_children():
		_anim_players(c, out)
	return out


func _find_anim_player(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for c in n.get_children():
		var found := _find_anim_player(c)
		if found != null:
			return found
	return null


## Play the idle clip on the mounted or scene-authored model. Silence is
## fine when there is no skinned body.
func _play_model_idle() -> void:
	var ap := _model_anim
	if ap == null or not is_instance_valid(ap):
		var root := get_node_or_null("ModelRoot")
		if root != null:
			ap = _find_anim_player(root)
	if ap == null or not ap.has_animation("idle"):
		return
	# The mount already points the player at the imported model root; a
	# scene-authored model is normalized against the NPC itself. Only a root
	# that does not resolve is repointed -- never overwrite a good one.
	if ap.get_node_or_null(ap.root_node) == null:
		var model_root := get_node_or_null("ModelRoot")
		var anchor: Node = self
		if model_root != null and model_root.get_child_count() > 0:
			anchor = model_root.get_child(0)
		_normalize_anim_roots(anchor)
	ap.play("idle")
	_sync_lod_anim()


## Build the record's LOD chain now, hidden (T097): the same law Enemy uses.
## Every level mounts the record's declared variant through the SAME mount
## door as level 0 (BodyFinish, dress accent, SkinMerge), turned and scaled
## like the base body. A record with no chain mounts nothing.
func _mount_lod_chain(model: ModelData) -> void:
	if model == null or not model.has_lod():
		return
	var svc := get_node_or_null("/root/ModelStreamService") as ModelStreamDispatcher
	var accent: Color = dress_accent(str(npc_data.id), str(npc_data.model_id)) if npc_data != null else Color.WHITE
	for level in range(1, model.lod_level_count()):
		if _model_lod_roots.has(level):
			continue
		var lod_path: String = model.lod_asset_for(level)
		var packed: PackedScene = null
		if svc != null:
			packed = svc.packed_for(lod_path)
			if packed == null:
				if ModelStreamLaw.is_streamed(lod_path):
					if not svc.model_ready.is_connected(_on_model_ready):
						svc.model_ready.connect(_on_model_ready)
					svc.request(lod_path)
					continue
				if not ResourceLoader.exists(lod_path):
					GameLog.warn("NPCEntity: LOD %d asset missing for %s: %s" % [level, model.id, lod_path])
					continue
		else:
			if not ResourceLoader.exists(lod_path):
				GameLog.warn("NPCEntity: LOD %d asset missing for %s: %s" % [level, model.id, lod_path])
				continue
			packed = load(lod_path) as PackedScene
		if packed == null:
			GameLog.warn("NPCEntity: LOD %d failed to load for %s: %s" % [level, model.id, lod_path])
			continue
		var root := Node3D.new()
		root.name = "ModelRootLOD%d" % level
		add_child(root)
		var inst := packed.instantiate()
		inst.name = "%s_lod%d" % [model.id, level]
		_normalize_anim_roots(inst)
		root.add_child(inst)
		BodyFinish.finish(inst)
		BodyFinish.dress(inst, accent)
		SkinMerge.fold_if_enabled(inst)
		root.scale = Vector3.ONE * model.scale
		root.rotation.y = PI
		root.visible = false
		_model_lod_roots[level] = root
		var ap := _find_anim_player(inst)
		if ap != null:
			_lod_anims[level] = ap
	if not _model_lod_roots.is_empty():
		GameLog.info("NPCEntity: mounted LOD chain for %s (%d levels)" % [model.id, model.lod_level_count()])


## Show only the level this camera distance earns (ModelData.lod_for_distance).
func _apply_model_lod() -> void:
	if _model_lod_roots.is_empty() or _model_lod_data == null:
		return
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		return
	var want: int = _model_lod_data.lod_for_distance(global_position.distance_to(cam.global_position))
	# A level whose asset did not land falls back to the nearest mounted one.
	while want > 0 and not _model_lod_roots.has(want):
		want -= 1
	if want == _model_lod_level:
		return
	_model_lod_level = want
	var base := get_node_or_null("ModelRoot")
	if base != null:
		base.visible = want == 0
	for level in _model_lod_roots.keys():
		_model_lod_roots[level].visible = int(level) == want
		var ap: AnimationPlayer = _lod_anims.get(int(level))
		if ap != null and is_instance_valid(ap) and int(level) != want and ap.is_playing():
			ap.stop()
	_sync_lod_anim()


## The level the swap currently shows (0 = full detail). Observable so a probe
## can assert the switch without reading private state.
func current_model_lod_level() -> int:
	return _model_lod_level


## Play the base body's current clip on the shown variant from the same time,
## so a far NPC still plays its idle (T097 actor LOD).
func _sync_lod_anim() -> void:
	if _model_lod_level <= 0 or _model_anim == null or not is_instance_valid(_model_anim):
		return
	var ap: AnimationPlayer = _lod_anims.get(_model_lod_level)
	if ap == null or not is_instance_valid(ap):
		return
	var clip: String = _model_anim.current_animation
	if clip.is_empty() or not ap.has_animation(clip):
		return
	if ap.current_animation != clip or not ap.is_playing():
		ap.play(clip)
		ap.seek(_model_anim.current_animation_position, true)



## THE ONE INCLUDE A PRESS OPENS: `includes[0]`, the entry the prompt names.
##
## `on_interact` used to dispatch EVERY include in turn, so one press on the
## village smithy opened the shop, the smithy panel, the forge bench, a
## dialogue and the quest log -- five panels stacked behind one key, each one
## covering the last. The prompt had already picked ONE door (`includes[0]`),
## so the key and the prompt disagreed about what the press does. They read the
## same entry now: what the prompt says is what the key does.
##
## The other offerings are not lost. They are the target's context-menu rows
## (`ActionMenu._filter_npc_actions` publishes Trade / Craft / Talk / Quests for
## the offerings the body authors), which is where a player picks a door on
## purpose instead of getting all of them at once.
func primary_include() -> Dictionary:
	if npc_data == null or npc_data.includes.is_empty():
		return {}
	return npc_data.includes[0]


## Build interaction prompt from the ONE include a press opens.
##
## BOTH authored shapes resolve here. The canonical data/npc records write an
## INLINE entry (`{"type": "dialogue", "dialogue_id": ...}`); the other shape
## points at a `data/npc_offerings` record ("offering"). The read only
## understood the ref shape, so the elder -- the first body a new player is
## told to talk to -- answered the generic "[E] Interact". A generic verb also
## names the BODY now: the tracker says "Talk to Village Elder", so the prompt
## says who it means instead of a bare "[E] Talk".
func get_interaction_prompt() -> String:
	var first := primary_include()
	if first.is_empty():
		return _named_prompt("[E] Talk")
	var kind := str(first.get("type", ""))
	var service := str(first.get("service_id", ""))
	if kind == "offering":
		var offering := _load_offering(str(first.get("ref_id", "")))
		if offering == null:
			return _named_prompt("[E] Interact")
		kind = str(offering.get("type"))
		service = str(offering.get("service_id")) if "service_id" in offering else ""
	return _prompt_words(kind, service)


## The verb a body of this kind opens, in words a player can act on. A venue
## verb ("Open Shop", "Access Bank") already says what the press does; a
## generic one ("Talk") takes the body's own name.
func _prompt_words(kind: String, service_id: String) -> String:
	match kind:
		"dialogue": return _named_prompt("[E] Talk")
		"quest": return "[E] View Quests"
		"vendor": return "[E] Open Shop"
		"bank": return "[E] Access Bank"
		"service":
			match service_id:
				"BlacksmithService": return "[E] Talk to Blacksmith"
				"SkillAcademyService": return "[E] Open Skill Academy"
				"PremiumShopService": return "[E] Open Sigil Vault"
				"BankService": return "[E] Access Bank"
				"TavernService": return "[E] Enter Tavern"
				"CraftingService": return "[E] Use the Bench"
				"ReforgeService": return "[E] Open Reforge"
				"EnchantService": return "[E] Open Enchant"
				_: return "[E] Use Service"
	return _named_prompt("[E] Interact")


## A generic verb plus this body's name ("[E] Talk to Village Elder").
func _named_prompt(words: String) -> String:
	var who: String = str(display_name).strip_edges() if "display_name" in self else ""
	return "%s to %s" % [words, who] if who != "" else words


## Load an offering resource from data/npc_offerings/<ref_id>.tres.
## Only ref_id entries point at offering files; inline entries
## (dialogue_id / quest_ids / service_id directly on the include
## dictionary) are the canonical data/npc/*.tres shape.
func _load_offering(ref_id: String) -> Resource:
	if ref_id.is_empty():
		return null
	var path := "res://data/npc_offerings/%s.tres" % ref_id
	var res := load(path)
	if res == null:
		push_warning("NPCEntity: Failed to load offering: " + path)
	return res


## True when this NPC has a live vendor offering (a "vendor"-type entry
## in includes[], ref-based or inline). The minimap's MARKER_VENDOR read
## this off an undeclared "services" field that no longer exists -- the
## real vendor truth is the offering model, so resolve it here.
func is_vendor() -> bool:
	if npc_data == null:
		return false
	for inc: Dictionary in npc_data.includes:
		var t := str(inc.get("type", ""))
		if t == "vendor":
			return true
		if t == "offering":
			var offering := _load_offering(str(inc.get("ref_id", "")))
			if offering != null and str(offering.get("type")) == "vendor":
				return true
	return false


## Called when player presses E on this NPC.
## Reads includes[] and opens the appropriate panel.
##
## `player` is a NODE, not `Entity`: the body that walks the open world is
## GlobeWorldPlayer (a CharacterBody3D), so the old `player: Entity` annotation
## made every `call("on_interact", body)` throw "not a subclass of the expected
## argument class" -- the act answered "the verb did nothing" and no agent or
## screen reader could talk to an NPC (round 59's mission-critical quest). The
## body is duck-typed on `entity_id`, which is what every call site reads.
## ONE PRESS, ONE DOOR. See `primary_include()` for the law and for why the
## other offerings live in the context menu.
func on_interact(player: Node) -> void:
	if npc_data == null:
		push_warning("NPCEntity: No NPC data on entity %s" % entity_id)
		return
	# DELIVER hand-over door (round 108): a press on an NPC standing in for a
	# pending DELIVER objective hands the parcel over first (ErrandService
	# takes it out of the bag and emits delivery_made -> QuestService credits
	# DELIVER). Only when something was actually handed over is the press
	# spent; otherwise it falls through to the NPC's ordinary single door.
	var es: Node = get_node_or_null("/root/ErrandService") if is_inside_tree() else null
	if es != null and es.has_method("try_deliver") and "entity_id" in player:
		var hand: Dictionary = es.try_deliver(str(player.entity_id), entity_id)
		if bool(hand.get("ok", false)):
			return
	var inc := primary_include()
	if inc.is_empty():
		push_warning("NPCEntity: %s has no offering to open" % entity_id)
		return
	_dispatch_include(inc, player)


## Route ONE include (a ref-based offering or an inline include) to its door.
func _dispatch_include(inc: Dictionary, player: Node) -> void:
	var type: String = inc.get("type", "")
	if type == "offering":
		var ref_id := str(inc.get("ref_id", ""))
		var offering := _load_offering(ref_id)
		if offering:
			_dispatch_offering(offering, player)
		else:
			push_warning("NPCEntity: offering '%s' does not load on NPC %s" % [ref_id, entity_id])
		return
	_dispatch_inline_offering(inc, player)


## Wrap an inline include dictionary into an NPCOffering resource so it
## can flow through the _dispatch_offering/_dispatch_service resource
## path (service_id, vault_type, etc.). Returns null when the include
## carries no service_id.
func _inline_inc_to_offering(inc: Dictionary) -> Resource:
	var OfferingClass := load("res://core/schemas/npc_offering.gd")
	var offering: Resource = OfferingClass.new() if OfferingClass else null
	if offering == null:
		return null
	offering.type = str(inc.get("type", ""))
	offering.service_id = str(inc.get("service_id", ""))
	var params: Variant = inc.get("service_params")
	if params is Dictionary:
		offering.service_params = params
	return offering


## Route an INLINE include (from data/npc/*.tres: {type: "dialogue",
## dialogue_id}, {type: "vendor", ref_id}, {type: "quest", quest_ids},
## {type: "service", service_id}, {type: "bank"}). The ref-based
## npc_offering.tres path is handled by _dispatch_offering; this covers
## the shape the playable world actually ships with.
func _dispatch_inline_offering(inc: Dictionary, player: Node) -> void:
	var type: String = inc.get("type", "")
	match type:
		"dialogue":
			var dlg_id := str(inc.get("dialogue_id", ""))
			if not dlg_id.is_empty() and DialogService:
				DialogService.start_dialogue(entity_id, dlg_id)
			else:
				push_warning("NPCEntity: dialogue include missing dialogue_id on NPC %s" % entity_id)
		"vendor":
			var offering := _load_offering(str(inc.get("ref_id", "")))
			if offering:
				_dispatch_offering(offering, player)
			else:
				push_warning("NPCEntity: vendor include missing ref_id on NPC %s" % entity_id)
		"quest":
			var mm_quest: Script = _menu_manager()
			if mm_quest != null:
				mm_quest.open_menu("quests")
		"bank":
			var mm_bank: Script = _menu_manager()
			if mm_bank != null:
				mm_bank.open_menu("bank")
		"service":
			_dispatch_service(_inline_inc_to_offering(inc), player)
		_:
			push_warning("NPCEntity: Unknown include type: %s on NPC %s" % [type, entity_id])


## Route an offering resource to the right panel/service.
func _dispatch_offering(offering: Resource, player: Node) -> void:
	match offering.type:
		"vendor":
			var offering_res := offering as Resource
			var npc_pos := global_position if is_instance_valid(self) else Vector3.ZERO
			var shop_ui: Script = _shop_ui()
			if shop_ui != null:
				shop_ui.open_for_offering(
					str(player.entity_id) if player else "",
					offering_res,
					npc_data,
					npc_pos
				)

		"service":
			_dispatch_service(offering, player)

		"bank":
			var mm_bank: Script = _menu_manager()
			if mm_bank != null:
				mm_bank.open_menu("bank")

		"quest":
			var mm_quest: Script = _menu_manager()
			if mm_quest != null:
				mm_quest.open_menu("quests")

		"dialogue":
			if not offering.dialogue_id.is_empty() and DialogService:
				DialogService.start_dialogue(entity_id, offering.dialogue_id)
			else:
				push_warning("NPCEntity: dialogue offering missing dialogue_id on NPC %s" % entity_id)

		_:
			push_warning("NPCEntity: Unknown offering type: " + str(offering.type))


## Open the door the table names for a service id. ONE owner for the answer:
## the leg either opens a panel the MenuManager registry really builds, or it
## speaks its own sentence. A leg can never call `open_menu` with an id nobody
## registered (round 92's silent-then-refusing `reforge`/`enchant`/`tavern`).
func _open_service_door(service_id: String) -> bool:
	var door := MenuDoors.door_for(service_id)
	var panel_id := str(door.get("panel_id", ""))
	if panel_id != "":
		var mm: Script = _menu_manager()
		if mm != null:
			mm.open_menu(panel_id, global_position)
			return true
		_speak_unserved(service_id)
		return false
	_speak_unserved(service_id)
	return false


## Speak a leg's sentence through the ONE notification funnel, keyed so a
## repeated press is one toast instead of a stack.
func _speak_unserved(service_id: String) -> void:
	var door := MenuDoors.door_for(service_id)
	var words := str(door.get("words", ""))
	if words.is_empty():
		push_warning("NPCEntity: no door and no words for '%s'" % service_id)
		return
	var who: String = str(npc_data.display_name) if npc_data != null else "This one"
	var note = get_node_or_null("/root/NotificationService")
	if note == null or not note.has_method("notify"):
		push_warning("NPCEntity: " + words)
		return
	var NotifKind = preload("res://core/notifications/notification_kind.gd").NotifKind
	note.notify(NotifKind.CUSTOM, "%s: %s" % [who, words], "NPCEntity",
		"npc_unserved_%s" % service_id, {}, "")


## Route service offerings to the appropriate existing panel.
func _dispatch_service(offering: Resource, player: Node) -> void:
	# Explicit String: `player` is duck-typed (Node), so `:=` has no type to read.
	var player_id: String = str(player.entity_id) if player else ""

	match offering.service_id:
		"BlacksmithService":
			if PlayerManager:
				PlayerManager.open_blacksmith_ui(player_id, npc_data)

		"SkillAcademyService":
			if PlayerManager:
				PlayerManager.open_skill_academy_ui(player_id, npc_data)

		"PremiumShopService":
			# The premium vault rides the MenuManager registry (the
			# same law as the smithy: service gate + walk-away close).
			var mm_premium: Script = _menu_manager()
			if mm_premium != null:
				var npc_pos := global_position if is_instance_valid(self) else Vector3.ZERO
				mm_premium.open_menu("premium", npc_pos)

		"BankService":
			var mm_bank: Script = _menu_manager()
			if mm_bank != null:
				mm_bank.open_menu("bank")

		"ReforgeService":
			# The smithy OWNS the forge verb (`BlacksmithService.attempt_upgrade`)
			# and carries the target/sacrifice/ore picker, so the leg opens the
			# panel the door table names (npc_menu_doors.gd). The bare `reforge`
			# menu id named a panel nobody ever registered.
			_open_service_door("ReforgeService")

		"EnchantService":
			# No enchant service exists in the tree, so this leg cannot open a
			# panel that does not exist. It says so, in its own words.
			_open_service_door("EnchantService")

		"TavernService":
			_open_service_door("TavernService")

		"CraftingService":
			# A forge or a workbench is a STATION, not a verb: the record authors
			# `service_params.station` and the body opens its bench AT that
			# station (one door: `open_crafting_station`). Before this leg the id
			# fell through to the "Unknown service_id" warning, so the two shipped
			# bench records had no door at all: only a test loaded them.
			var bench_params: Dictionary = offering.get("service_params")
			var bench_station: int = int(bench_params.get("station", -1))
			if bench_station < 0:
				push_warning("NPCEntity: CraftingService offering '%s' authors no station"
					% str(offering.get("id")))
			elif player != null and player.has_method("open_crafting_station"):
				player.call("open_crafting_station", bench_station)
			else:
				push_warning("NPCEntity: body cannot open a crafting station on NPC %s"
					% entity_id)

		"FerryService":
			# The dock gets its own door (S16.10): the dock panel reads
			# FerryService truth live (schedule, boarding window, the
			# skiff's ticket law). One gate chain, same as blacksmith.
			var mm_dock: Script = _menu_manager()
			if mm_dock != null:
				mm_dock.open_menu("dock")
			var dock_panel = mm_dock.get_panel_node("dock") if mm_dock != null else null
			if dock_panel != null and dock_panel.has_method("open_for_player"):
				dock_panel.open_for_player(player_id)

		_:
			push_warning("NPCEntity: Unknown service_id: " + str(offering.service_id))
