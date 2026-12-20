## probe_terrain_uv_frame -- the terrain skin's ground plane must not be
## degenerate at the boot seat.
##
## Round 59 read the frames: "ground shows radial striations and two long dark
## seams". The cause is arithmetic, not a shader mystery: the skin projected the
## world position as `pos.xz`, and SPAWN_CENTER is Vector3(1, 0, 0) -- the
## planet's +X axis. One UV axis is then CONSTANT over the whole near field (x
## does not change as the player walks east/north), so the tile is sampled along
## a line and every skin smears into rays from the seat.
##
## U1 measures that, in metres of UV per metre of ground, for the OLD basis
## (world x/z) and the NEW one (the seat's own east/north tangent frame). U2
## pins the wiring: the shader's top projections read the frame's plane and the
## clipmap binds both uniforms, so the fix cannot be silently dropped.
##
## Run: godot --headless --path game --script res://tests/probe_terrain_uv_frame.gd
extends SceneTree

const TerrainGen = preload("res://scenes/worlds/terrain_gen.gd")

const RADIUS_M := 20000.0
## One metre of ground arc, the unit the shader's u_tile_meters speaks.
const STEP_M := 1.0
const SHADER_PATH := "res://data/shaders/terrain_splat.gdshader"
const CLIPMAP_PATH := "res://scenes/worlds/globe_clipmap.gd"

var _fails: int = 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var up: Vector3 = TerrainGen.SPAWN_CENTER
	var east: Vector3 = Vector3(0, 1, 0).cross(up).normalized()
	var north: Vector3 = up.cross(east).normalized()
	var seat: Vector3 = up * RADIUS_M
	var old_u := Vector2(
		(_step(seat, east) as Vector3).x - seat.x,
		(_step(seat, east) as Vector3).z - seat.z)
	var old_v := Vector2(
		(_step(seat, north) as Vector3).x - seat.x,
		(_step(seat, north) as Vector3).z - seat.z)
	var new_u := Vector2(
		(_step(seat, east) as Vector3).dot(east) - seat.dot(east),
		(_step(seat, east) as Vector3).dot(north) - seat.dot(north))
	var new_v := Vector2(
		(_step(seat, north) as Vector3).dot(east) - seat.dot(east),
		(_step(seat, north) as Vector3).dot(north) - seat.dot(north))
	var old_a: float = old_u.length()
	var old_b: float = old_v.length()
	var new_a: float = new_u.length()
	var new_b: float = new_v.length()
	print("U1 UV metres per metre of ground at the boot seat:")
	print("   old basis pos.xz      east step %.3f m   north step %.3f m" % [old_a, old_b])
	print("   new basis east/north  east step %.3f m   north step %.3f m" % [new_a, new_b])
	_ok("U1a the OLD basis is degenerate on one axis (the smear's cause)", minf(old_a, old_b) < 0.05,
		"minimum axis %.3f m" % minf(old_a, old_b))
	_ok("U1b the NEW basis is orthonormal on both axes", absf(new_a - STEP_M) < 0.001 and absf(new_b - STEP_M) < 0.001,
		"%.3f / %.3f m" % [new_a, new_b])
	var shader: String = _read(SHADER_PATH)
	var clip: String = _read(CLIPMAP_PATH)
	_ok("U2a the shader builds the ground plane from the frame uniforms (planet-relative ppos)",
		shader.contains("u_frame_east") and shader.contains("u_frame_north")
		and shader.contains("vec3 ppos = pos - u_planet_center")
		and shader.contains("vec2 ground = vec2(dot(ppos, u_frame_east), dot(ppos, u_frame_north))"))
	_ok("U2b every top projection reads the plane, never pos.xz",
		shader.contains("_soft(tex_layers, L_GRASS, ground / u_tile_meters")
		and shader.contains("_soft(tex_layers, L_DIRT, ground / u_tile_meters")
		and shader.contains("_soft(tex_layers, L_SAND, ground / u_tile_meters")
		and shader.contains("_soft(tex_layers, L_LITTER, ground / u_tile_meters")
		and shader.contains("_soft(tex_layers, L_SCREE, ground / u_tile_meters")
		and shader.contains("_layer(tex_layers, L_SNOW, ground /")
		and shader.contains("_tri(tex_layers, L_ROCK, ground,")
		and not shader.contains("_layer(tex_layers, L_GRASS, pos.xz")
		and not shader.contains("_macro_tone(pos.xz")
		and not shader.contains("pos.xz /"))
	_ok("U2c the clipmap binds the clipmap centre's own tangent frame (spawn fallback)",
		clip.contains("u_frame_east") and clip.contains("u_frame_north")
		and clip.contains("_spawn_dir()") and clip.contains("func _push_ground_frame")
		and clip.contains("_push_ground_frame(_center_dir)"))
	# U3: the near-field detail normal (pebbles/grit relief) is declared, bound
	# and shipped, and it fades with distance so the far ring stays calm.
	_ok("U3a the shader declares the detail normal tile and strength",
		shader.contains("uniform sampler2D tex_detail_n") and shader.contains("uniform float u_detail_normal"))
	_ok("U3b the detail normal perturbs NORMAL and fades with distance",
		shader.contains("texture(tex_detail_n, duv)") and shader.contains("u_detail_normal * dfade")
		and shader.contains("near_fade"))
	_ok("U3c the clipmap binds the detail tile and its tier strength",
		clip.contains("tex_detail_n") and clip.contains("u_detail_normal")
		and clip.contains("detail_n.png"))
	var detail_tex: Texture2D = load("res://data/textures/terrain/detail_n.png")
	_ok("U3d the detail normal tile loads at 256px",
		detail_tex != null and detail_tex.get_size() == Vector2(256, 256))
	print("probe_terrain_uv_frame: %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	quit(0 if _fails == 0 else 1)


## One metre of ground arc from `p` along `tangent`, at the same radius.
func _step(p: Vector3, tangent: Vector3) -> Vector3:
	var d: Vector3 = p.normalized()
	return (d * cos(STEP_M / RADIUS_M) + tangent * sin(STEP_M / RADIUS_M)).normalized() * RADIUS_M


func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text: String = f.get_as_text()
	f.close()
	return text


func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		print("  ok    %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
	else:
		_fails += 1
		print("  FAIL  %s%s" % [label, ("  (" + detail + ")") if detail != "" else ""])
