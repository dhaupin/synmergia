## VisitorGroundLaw - the ONE ground seat law for a body visiting a conjured
## globe (the moon, the Deep Root). The clipmap draws terrain at
## radius + tile_lift + provider.walk_height(dir) and the pad collider follows
## it, so the visitor's radial snap must ride that SAME drawn surface:
## ground_offset = tile_lift and a snap_height_provider reading the globe's
## heightfield in world_root-local direction. The body's previous laws are
## saved in meta so leaving the globe restores the main world's walk provider.
## Tabs, ASCII only; static helpers, no autoload, no class_name.
extends RefCounted

const META_GROUND_OFFSET := "visitor_prev_ground_offset"
const META_SNAP_PROVIDER := "visitor_prev_snap_height_provider"


static func install(body: Node, world_root: Node3D, provider, tile_lift: float) -> void:
	if body == null or not is_instance_valid(body):
		return
	if "ground_offset" in body:
		if not body.has_meta(META_GROUND_OFFSET):
			body.set_meta(META_GROUND_OFFSET, body.get("ground_offset"))
		body.set("ground_offset", tile_lift)
	if "snap_height_provider" in body:
		if not body.has_meta(META_SNAP_PROVIDER):
			body.set_meta(META_SNAP_PROVIDER, body.get("snap_height_provider"))
		var wr_ref: Node3D = world_root
		var prov_ref = provider
		body.set("snap_height_provider", func(wpos: Vector3) -> float:
			if prov_ref == null or wr_ref == null or not is_instance_valid(wr_ref):
				return 0.0
			var d: Vector3 = (wpos - wr_ref.global_position).normalized()
			return float(prov_ref.walk_height(d)))


static func restore(body: Node) -> void:
	if body == null or not is_instance_valid(body):
		return
	if body.has_meta(META_GROUND_OFFSET):
		if "ground_offset" in body:
			body.set("ground_offset", body.get_meta(META_GROUND_OFFSET))
		body.remove_meta(META_GROUND_OFFSET)
	if body.has_meta(META_SNAP_PROVIDER):
		if "snap_height_provider" in body:
			body.set("snap_height_provider", body.get_meta(META_SNAP_PROVIDER))
		body.remove_meta(META_SNAP_PROVIDER)
