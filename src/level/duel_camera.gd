class_name DuelCamera
extends Node
## The deathmatch camera. One shared view frames both walkers and backs out as they move apart. Once
## they're further apart than that view can hold, it tears down the middle into a left and a right
## half, and joins again as they close. At the tear each half shows exactly its half of the shared
## frame, from the same eye, so nothing jumps; further apart, each half turns to face its own walker.
## The leftmost walker is always in the left half.
##
## Shared, the root viewport renders level.camera as usual. Split, two half-width SubViewports render
## the same World3D and the root renders no 3D. Each half has its own rain.

const INSET := 0.12          # share of the screen's width between a walker and its edge: at spawn, and at the widest shared view
const MAX_ZOOM := 1.75       # the shared view backs out to this many times its spawn distance before it splits
const TARGET_Y := 1.0        # the height on a walker that the framing measures to (the chest)
const LABEL_Y := 2.35        # screen_point's height above the feet: just over an open umbrella
const FOLLOW := 6.0          # 1/s: how quickly the framing catches the walkers up (as the campaign camera)
const REJOIN_M := 0.6        # a split view joins again this much closer than the separation it split at
const SETTLE_M := 6.0        # past the split, the halves turn to face their walkers over this much more separation
const WARM_M := 1.0          # both render paths run within this of the split, so neither starts from cold history
const DIVIDER_PX := 4.0
const DIVIDER_FADE_M := 1.5  # the divider fades in over this much separation past the split
## Root viewport settings the halves copy every frame (dynamic resolution changes scaling_3d_scale).
const SYNCED := [&"msaa_3d", &"screen_space_aa", &"use_taa", &"use_debanding", &"scaling_3d_mode",
	&"scaling_3d_scale", &"fsr_sharpness", &"texture_mipmap_bias", &"mesh_lod_threshold",
	&"use_occlusion_culling", &"positional_shadow_atlas_size", &"positional_shadow_atlas_16_bits",
	&"anisotropic_filtering_level"]

var level: Level
var split := false

var _halves: Array[SubViewport] = []   # left, right
var _cams: Array[Camera3D] = []         # one in each half
var _rains: Array[RainFX] = []          # level.player's, level.player2's
var _rain_aspect := 0.0                 # the screen aspect the rain boxes were sized for
var _layer: CanvasLayer
var _divider: ColorRect
var _framed := PackedFloat64Array([0.0, 0.0])   # each walker's eased x, player then player2
var _primed := false


## A street's lens as the framing needs it: level.cam's settings for a screen `aspect` wide.
class Lens:
	var tan_v: float          # tan of half the vertical field of view
	var aspect: float         # full screen width / height
	var pitch: float          # radians
	var height: float
	var distance: float
	var depth0: float         # forward distance from the unpulled eye to a walker's chest
	var depth_per_pull: float # and how much each metre of pull adds to it
	var pull_max: float

	func _init(level: Level, screen_aspect: float) -> void:
		tan_v = tan(deg_to_rad(level.cam("fov")) * 0.5)
		aspect = screen_aspect
		pitch = deg_to_rad(level.cam("pitch"))
		height = level.cam("height")
		distance = level.cam("distance")
		depth0 = (TARGET_Y - height) * sin(pitch) + distance * cos(pitch)
		depth_per_pull = cos(pitch) - Level.CAM_PULL_RISE * sin(pitch)
		pull_max = depth0 * (MAX_ZOOM - 1.0) / depth_per_pull

	func depth(pull: float) -> float:
		return depth0 + pull * depth_per_pull

	## Half the full screen's width, in metres, at `d` in front of the eye.
	func half_width(d: float) -> float:
		return d * tan_v * aspect

	## How far apart the walkers can stand, each INSET in from its edge, `d` in front of the eye.
	func span(d: float) -> float:
		return 2.0 * half_width(d) * (1.0 - 2.0 * INSET)

	func eye(x: float, pull: float) -> Vector3:
		return Vector3(x, height + pull * Level.CAM_PULL_RISE, Tun.f("player_z") + distance + pull)


## How far either side of the middle of the street to place the walkers: each INSET in from its edge
## of the shared view at the street's own lens, before the view has backed out at all.
static func spawn_offset(lv: Level) -> float:
	var l := Lens.new(lv, _aspect_of(lv.get_viewport()))
	return l.span(l.depth0) * 0.5


## How far apart the walkers stand when the shared view splits, at the current screen aspect.
static func split_separation(lv: Level) -> float:
	var l := Lens.new(lv, _aspect_of(lv.get_viewport()))
	return l.span(l.depth(l.pull_max))


static func _aspect_of(vp: Viewport) -> float:
	var s := vp.get_visible_rect().size
	return s.x / s.y if s.y > 0.0 else 16.0 / 9.0


func _ready() -> void:
	_layer = CanvasLayer.new()
	_layer.name = "SplitScreen"
	_layer.layer = -1   # under everything 2D, the painterly filter included
	_layer.visible = false
	add_child(_layer)
	var root := get_viewport()
	for i in 2:
		var vp := SubViewport.new()
		vp.name = "Left" if i == 0 else "Right"
		vp.world_3d = root.world_3d
		vp.audio_listener_enable_3d = false
		vp.gui_disable_input = true
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		vp.add_to_group(DynamicResolution.GROUP)
		add_child(vp)
		var cam := Camera3D.new()
		cam.far = level.camera.far
		cam.near = level.camera.near
		cam.cull_mask = level.camera.cull_mask
		vp.add_child(cam)
		cam.make_current()
		var tex := TextureRect.new()
		tex.texture = vp.get_texture()
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_SCALE
		tex.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tex.anchor_left = 0.5 * i
		tex.anchor_right = 0.5 * (i + 1)
		tex.anchor_bottom = 1.0
		_layer.add_child(tex)
		_halves.append(vp)
		_cams.append(cam)
	_divider = ColorRect.new()
	_divider.color = Color(0.03, 0.035, 0.05, 0.0)
	_divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_divider.anchor_left = 0.5
	_divider.anchor_right = 0.5
	_divider.anchor_bottom = 1.0
	_divider.offset_left = -DIVIDER_PX * 0.5
	_divider.offset_right = DIVIDER_PX * 0.5
	_layer.add_child(_divider)
	_make_rain()


func _exit_tree() -> void:
	get_viewport().disable_3d = false   # the root outlives the street: the menu behind it is 3D


## One rain per walker, each sized for half the screen at the widest shared view, so the pair tiles the
## shared view and each covers one half once split. Rebuilt when the screen gets wider than that.
func _make_rain() -> void:
	for r in _rains:
		r.queue_free()
	_rains.clear()
	_rain_aspect = maxf(_aspect_of(get_viewport()), 16.0 / 9.0)
	var l := Lens.new(level, _rain_aspect)
	var eye := l.eye(0.0, l.pull_max)
	var view := RainFX.view_for(eye.z - Tun.f("player_z"), eye.y, level.cam("fov"), level.cam("pitch"),
		_rain_aspect * 0.5 / (16.0 / 9.0))
	for p: Player in [level.player, level.player2]:
		var r := RainFX.new()
		r.name = "Rain%d" % (_rains.size() + 1)
		r.level = level
		r.player = p
		r.camera = _cams[_rains.size()]
		r.box_view = Vector2(view.x, maxf(view.y, 0.0))
		add_child(r)
		_rains.append(r)
	level.rain_fx = _rains[0]


## Call once per frame from Level._process (and once right after adding this, with delta 0, to frame
## the walkers where they stand).
func update_view(delta: float) -> void:
	var walkers: Array[Player] = [level.player, level.player2]
	var k := 1.0 - exp(-FOLLOW * delta) if _primed else 1.0
	_primed = true
	for i in 2:
		_framed[i] = lerpf(_framed[i], walkers[i].position.x, k)
	var vp := get_viewport()
	var l := Lens.new(level, _aspect_of(vp))
	if l.aspect > _rain_aspect * 1.02:
		_make_rain()
	var left := 0 if _framed[0] <= _framed[1] else 1   # index into walkers
	var xl := _framed[left]
	var xr := _framed[1 - left]
	var sep := xr - xl
	var mid := (xl + xr) * 0.5
	var split_at := l.span(l.depth(l.pull_max))
	split = sep > split_at - (REJOIN_M if split else 0.0)

	var pull := clampf((sep / l.span(1.0) - l.depth0) / l.depth_per_pull, 0.0, l.pull_max)
	var d := l.depth(pull)
	var rot := Vector3(l.pitch, 0.0, 0.0)
	level.camera.position = l.eye(mid, pull)
	level.camera.rotation = rot

	# Each half: the eye, and how far its view's centre sits from straight ahead, at the walkers' depth.
	var hw := l.half_width(d) * 0.5   # half of one half's width
	var eyes: Array[Vector3] = []
	var shifts: Array[float] = []
	if sep <= split_at:
		for side: float in [-1.0, 1.0]:
			eyes.append(l.eye(mid, pull))
			shifts.append(side * hw)
	else:
		# Each walker keeps the spot on screen they had at the split: INSET from the outer edge.
		var settle := smoothstep(split_at, split_at + SETTLE_M, sep)
		var lead := hw * (1.0 - 4.0 * INSET)
		for side: float in [-1.0, 1.0]:
			var centre := (xl + lead) if side < 0.0 else (xr - lead)
			var shift := side * hw * (1.0 - settle)
			eyes.append(l.eye(centre - shift, pull))
			shifts.append(shift)
	var size := 2.0 * level.camera.near * l.tan_v
	for i in 2:
		var cam := _cams[i]
		cam.position = eyes[i]
		cam.rotation = rot
		cam.set_frustum(size, Vector2(shifts[i] * cam.near / d, 0.0), level.camera.near, level.camera.far)

	_place_rain(l, eyes, shifts, d, left)
	_fade_posts(walkers, eyes, left)
	_set_render_paths(vp, sep, split_at)
	_divider.color.a = smoothstep(split_at, split_at + DIVIDER_FADE_M, sep) if split else 0.0


## Each walker's rain follows their half: centred on what the half sees at the back of the rain box,
## and side by side, never overlapping, while the halves see the same street.
func _place_rain(l: Lens, eyes: Array[Vector3], shifts: Array[float], d: float, left: int) -> void:
	var pz := Tun.f("player_z")
	var ez := eyes[0].z
	var back := RainFX.BOX_Z - RainFX.BOX.z
	var main := _tile(eyes, shifts, (ez - back) / (ez - pz), _rains[0].box_view.x * RainFX.BOX.x)
	var near := _tile(eyes, shifts, RainFX.NEAR_Z / (ez - pz), RainFX.NEAR_BOX.x)
	for side in 2:
		var r := _rains[left if side == 0 else 1 - left]
		r.camera = _cams[side]
		r.anchor_x = main[side]
		r.near_x = near[side]


## Centres for two boxes `half` wide that cover the left and right halves' views at `ratio` times the
## walkers' depth: on each view's centre, or pushed apart to meet at the middle while the views overlap.
func _tile(eyes: Array[Vector3], shifts: Array[float], ratio: float, half: float) -> Array[float]:
	var cl := eyes[0].x + shifts[0] * ratio
	var cr := eyes[1].x + shifts[1] * ratio
	var meet := (cl + cr) * 0.5
	return [minf(cl, meet - half), maxf(cr, meet + half)]


## Fades the foreground posts on either walker's sightline, as Level does for the one walker.
func _fade_posts(walkers: Array[Player], eyes: Array[Vector3], left: int) -> void:
	for post in level.builder.foreground_posts:
		var pos := post.global_position
		var fade := 0.0
		for i in 2:
			var eye := eyes[0 if i == left else 1]
			var p := walkers[i].position
			var line := (p.x - eye.x) / (eye.z - p.z)
			var dx := absf(pos.x - (eye.x + line * (eye.z - pos.z)))
			fade = maxf(fade, 0.84 * (1.0 - smoothstep(0.16, 0.54, dx)))
		if post.transparency != fade:
			post.transparency = fade


## Shows the halves while split. Near the split both paths render, so whichever takes over has history.
func _set_render_paths(root: Viewport, sep: float, split_at: float) -> void:
	root.disable_3d = split and sep > split_at + WARM_M
	var halves_on := split or sep > split_at - WARM_M
	var size := root.get_visible_rect().size
	if root is Window:
		size = Vector2((root as Window).size)
	for i in 2:
		var vp := _halves[i]
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if halves_on else SubViewport.UPDATE_DISABLED
		if not halves_on:
			continue
		var w := floori(size.x * 0.5)
		var want := Vector2i(w if i == 0 else int(size.x) - w, int(size.y))
		if vp.size != want:
			vp.size = want
		for prop in SYNCED:
			var v: Variant = root.get(prop)
			if vp.get(prop) != v:
				vp.set(prop, v)
	_layer.visible = split


## Where `p` stands on screen, in root viewport coordinates: LABEL_Y over their feet, in whichever
## half shows them.
func screen_point(p: Player) -> Vector2:
	var at := p.global_position + Vector3.UP * LABEL_Y
	if not split:
		return level.camera.unproject_position(at)
	var left := 0 if _framed[0] <= _framed[1] else 1
	var side := 0 if p == [level.player, level.player2][left] else 1
	var vp := _halves[side]
	var q := _cams[side].unproject_position(at)
	var screen := get_viewport().get_visible_rect().size
	var half := Vector2(screen.x * 0.5, screen.y)
	return Vector2(half.x * side, 0.0) + q * half / Vector2(vp.size)
