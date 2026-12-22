class_name RainFX
extends Node3D
## Camera-following rain: streak particles that die on contact with a height-field collider
## (so they stop on awnings/umbrella), ground splashes, and a foreground blur layer.

var level: Node
var camera: Camera3D
var player: Node                    # whose umbrella stops these drops and whose puddle steps splash; level.player if unset
var box_view := Vector2.ZERO        # set before _ready to size the box for a view other than the street's (see view_scale)
var anchor_x := NAN                 # the main layer's centre x, when a split view places it rather than the camera
var near_x := NAN                   # the foreground layer's centre x, likewise
var _rain: GPUParticles3D
var _near: GPUParticles3D
var _splash: GPUParticles3D
var _mat: ShaderMaterial
var _near_mat: ShaderMaterial
var _debris: GPUParticles3D
var _zones_set := false
var _debris_mat: ParticleProcessMaterial
var _rain_y := 6.5                  # centre of the main layer's box, raised for a taller view

const BOX := Vector3(16.0, 7.0, 5.5)   # the main layer's half extents under the default camera
const BOX_Z := 1.0                     # its centre in z
const NEAR_BOX := Vector3(6.0, 4.5, 1.2)   # the foreground layer's half extents
const NEAR_Z := 2.2                     # and its centre's distance in front of the camera
const MAX_GROW := 1.8                  # a wider view gets at most this many times the drops
const MIN_GROW := 0.25                 # and a narrower box (one half of a split screen) proportionally fewer


## Detach the splash sub-emitter before anything is freed: tearing down a GPUParticles3D whose
## sub-emitter has already gone is a known engine crash on scene change.
func _exit_tree() -> void:
	for p in [_rain, _near, _debris]:
		if is_instance_valid(p):
			p.emitting = false
	if is_instance_valid(_rain):
		_rain.sub_emitter = NodePath()


func _ready() -> void:
	var shader: Shader = load("res://src/fx/rain.gdshader")
	_splash = _make_splash()
	add_child(_splash)
	if player == null:
		player = level.get("player")
	if player:
		player.puddle_stepped.connect(_step_splash)

	_mat = ShaderMaterial.new()
	_mat.shader = shader
	var low: bool = Game.settings.get("low_quality", false)
	# A street with a wider camera gets a bigger box with proportionally more drops, a little thicker so
	# they still read at that distance; every other street gets exactly the default layer.
	var view := box_view if box_view.x > 0.0 else view_scale()
	var ext := Vector3(BOX.x * view.x, BOX.y + view.y * 0.5, BOX.z)
	_rain_y = 6.5 + view.y * 0.5
	var grow := clampf(view.x * ext.y / BOX.y, MIN_GROW, MAX_GROW)
	_rain = _make_layer(_mat, int((7000 if low else 16000) * grow), ext, 0.38 * sqrt(view.x), 0.011 * pow(view.x, 0.7), 0.36)
	add_child(_rain)
	_rain.sub_emitter = _rain.get_path_to(_splash)

	# Foreground layer: fewer, longer, softer streaks close to the camera.
	_near_mat = ShaderMaterial.new()
	_near_mat.shader = shader
	_near = _make_layer(_near_mat, 900, NEAR_BOX, 0.68, 0.014, 0.095)
	add_child(_near)

	_debris = _make_debris()
	add_child(_debris)

	var cover: Array = level.builder.cover_map()
	for m in [_mat, _near_mat]:
		m.set_shader_parameter("volume_floor", SkywayBuilder.SOFFIT_Y)
		m.set_shader_parameter("cover_map", cover[0])
		m.set_shader_parameter("cover_rect", cover[1])
		m.set_shader_parameter("player_plane_z", Tun.f("player_z"))
		m.set_shader_parameter("sky_y", Player.RAIN_SKY_Y)
		m.set_shader_parameter("tree_leak", Tun.f("tree_leak"))


## How much more the street's camera sees than the default one at the back of the main rain box:
## x, the ratio of the view's widths there; y, how many metres higher its top edge reaches. (1, 0)
## on every street without a `camera` override, and on the title screen.
func view_scale() -> Vector2:
	if not level.has_method("cam"):
		return Vector2(1.0, 0.0)   # the title screen's rain, under the default camera
	var v := view_for(level.cam("distance"), level.cam("height"), level.cam("fov"), level.cam("pitch"))
	return Vector2(maxf(v.x, 1.0), maxf(v.y, 0.0))


## view_scale for a camera `distance` from the player plane, at `height`, with vertical `fov` and
## `pitch` in degrees, whose view is `width` times as wide for its height as the default one's.
static func view_for(distance: float, height: float, fov: float, pitch: float, width := 1.0) -> Vector2:
	var back := BOX_Z - BOX.z
	var pz := Tun.f("player_z")
	var d0 := pz + Tun.f("camera_distance") - back
	var d1 := pz + distance - back
	var f0 := deg_to_rad(Tun.f("camera_fov")) * 0.5
	var f1 := deg_to_rad(fov) * 0.5
	var kx := tan(f1) * d1 * width / (tan(f0) * d0)
	var top0 := Tun.f("camera_height") + d0 * tan(f0 + deg_to_rad(Tun.f("camera_pitch_deg")))
	var top1 := height + d1 * tan(f1 + deg_to_rad(pitch))
	return Vector2(kx, top1 - top0)


func _make_layer(mat: ShaderMaterial, amount: int, extents: Vector3, length: float, width: float, alpha: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = (extents.y * 2.0 + 2.0) / 8.0
	p.preprocess = p.lifetime
	p.fixed_fps = 0
	p.local_coords = false
	p.process_material = mat
	p.visibility_aabb = AABB(-extents * 2.0 - Vector3(0, 4, 0), extents * 4.0 + Vector3(0, 8, 0))
	p.collision_base_size = 0.02
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mat.set_shader_parameter("box_extents", extents)
	mat.set_shader_parameter("streak_length", length)
	var q := QuadMesh.new()
	q.size = Vector2(1.0, 1.0)
	mat.set_shader_parameter("streak_width", width)
	var dm := ShaderMaterial.new()
	dm.shader = preload("res://src/fx/rain_streak.gdshader")
	dm.set_shader_parameter("opacity", alpha)
	q.material = dm
	p.draw_pass_1 = q
	return p


func _step_splash(at: Vector3, running: bool) -> void:
	for i in (32 if running else 18):
		var a := i * 2.4
		var offset := Vector3(cos(a), 0, sin(a)) * 0.12
		_splash.emit_particle(Transform3D(Basis(), at + offset + Vector3.UP * 0.025),
			offset * (8.0 if running else 5.0), Color.WHITE, Color.WHITE,
			GPUParticles3D.EMIT_FLAG_POSITION | GPUParticles3D.EMIT_FLAG_VELOCITY)


func _make_splash() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 4000
	p.lifetime = 0.28
	p.emitting = true
	p.local_coords = false
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 55.0
	pm.initial_velocity_min = 0.6
	pm.initial_velocity_max = 1.5
	pm.gravity = Vector3(0, -9.8, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.2
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.025, 0.025)
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	dm.albedo_color = Color(0.7, 0.78, 0.9, 0.5)
	dm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	q.material = dm
	p.draw_pass_1 = q
	p.visibility_aabb = AABB(Vector3(-30, -5, -20), Vector3(60, 20, 40))
	return p


## Wind-blown litter: scraps of newspaper and leaves tumbling along the street.
func _make_debris() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 40
	p.lifetime = 4.0
	p.local_coords = false
	_debris_mat = ParticleProcessMaterial.new()
	_debris_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_debris_mat.emission_box_extents = Vector3(1.0, 1.6, 2.0)
	_debris_mat.direction = Vector3(1, 0.3, 0)
	_debris_mat.spread = 25.0
	_debris_mat.initial_velocity_min = 3.0
	_debris_mat.initial_velocity_max = 6.0
	_debris_mat.gravity = Vector3(0, -0.8, 0)
	_debris_mat.angular_velocity_min = -360.0
	_debris_mat.angular_velocity_max = 360.0
	_debris_mat.turbulence_enabled = true
	_debris_mat.turbulence_noise_strength = 2.0
	_debris_mat.turbulence_noise_scale = 3.0
	_debris_mat.scale_min = 0.5
	_debris_mat.scale_max = 1.5
	_debris_mat.particle_flag_rotate_y = true
	p.process_material = _debris_mat
	var q := QuadMesh.new()
	q.size = Vector2(0.14, 0.1)
	var dm := StandardMaterial3D.new()
	dm.albedo_color = Color(0.62, 0.58, 0.48)
	dm.roughness = 0.9
	dm.cull_mode = BaseMaterial3D.CULL_DISABLED
	q.material = dm
	p.draw_pass_1 = q
	p.visibility_aabb = AABB(Vector3(-30, -3, -6), Vector3(60, 10, 12))
	return p


func _process(_delta: float) -> void:
	if camera == null or level == null:
		return
	var cx := camera.global_position.x if is_nan(anchor_x) else anchor_x
	var dir: Vector3 = level.rain_dir(cx)
	var inten: float = level.rain_intensity_raw(cx)
	_rain.global_position = Vector3(cx, _rain_y, BOX_Z)
	_near.global_position = Vector3(camera.global_position.x if is_nan(near_x) else near_x, 3.0, camera.global_position.z - NEAR_Z)
	for m in [_mat, _near_mat]:
		m.set_shader_parameter("fall_dir", dir)
		m.set_shader_parameter("intensity", inten)
		m.set_shader_parameter("cam_pos", camera.global_position)
		m.set_shader_parameter("cover_leak", level.storm * Tun.f("duel_storm_leak"))
		if level.storm >= 0.5:
			m.set_shader_parameter("sun_zone_count", 0)
	var w: float = level.wind(cx)
	_debris.amount_ratio = clampf((absf(w) - 0.12) * 1.6, 0.0, 1.0)
	_debris.emitting = absf(w) > 0.12
	var side := signf(w) if w != 0.0 else 1.0
	_debris.global_position = Vector3(cx - side * 14.0, 0.8, 2.0)
	_debris_mat.direction = Vector3(side, 0.25, 0)
	_debris_mat.initial_velocity_min = 3.0 + absf(w) * 6.0
	_debris_mat.initial_velocity_max = 5.0 + absf(w) * 9.0
	var umb := Vector4(0, -100, 0, 0)
	var pl := player
	if pl and pl.umbrella and pl.umbrella.open > 0.05 and not pl._dropped_umbrella:
		var c: Vector3 = pl.umbrella.canopy_center()
		umb = Vector4(c.x, c.y + 0.1, c.z, pl.umbrella.current_radius())
	_mat.set_shader_parameter("umbrella", umb)
	_near_mat.set_shader_parameter("umbrella", umb)
	if not _zones_set:
		_zones_set = true
		_set_sun_zones()


func _set_sun_zones() -> void:
	var zones: Array = level.sun_zones
	var arr := PackedVector4Array()
	for z in zones.slice(0, 8):
		arr.append(Vector4(z[0], z[1], 0, 0))
	while arr.size() < 8:
		arr.append(Vector4(1e9, 1e9, 0, 0))
	for m in [_mat, _near_mat]:
		m.set_shader_parameter("sun_zones", arr)
		m.set_shader_parameter("sun_zone_count", mini(zones.size(), 8))
