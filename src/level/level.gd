class_name Level
extends Node3D
## Runs one level: builds the street from JSON, owns world queries used by the player
## (rain, wind, drying, ground height), the camera, and the fail / finish flow.

const ROAD_Y := LevelBuilder.ROAD_Y

var data: Dictionary
var level_id := ""
var length := 100.0
var end_x := 90.0
var par_time := 60.0
var elapsed := 0.0
var finished := false
var resumed := false           # this Level started from a checkpoint
var checkpoints: Array = []    # x of each checkpoint, ascending

var gutters: Array = []        # x positions, as LevelBuilder resolved them
var gutter_visuals: Array = [] # [x, column MeshInstance3D, splash GPUParticles3D, source height]
var puddles: Array = []        # [x0, x1, deep]
var sun_zones: Array = []      # [x0, x1] rain-free span (the break, widened to meet nearby cover)
var dry_zones: Array = []      # [x0, x1, rate, needs_closed_umbrella]
var crossings: Array = []      # [x0, x1]
var tree_spans: Array = []     # [x0, x1] of every lot with `cover: "trees"`, in x order
var dry_falloff := NAN         # the level's `dry.falloff` (how fast drying slows as he dries), NAN: the tunable
var cars: Array = []           # CarHazard nodes
var track: Track              # the elevated monorail, or null
var phones: Array = []         # {x, keep, line} of every ringing payphone, in prop order
var attackers: Node            # the level's `attackers` (attackers.gd), or null
var camera_bias := 0.0         # metres the camera eases from its lead: back (<0) so someone behind stays in shot, or ahead
var camera_pull := 0.0         # metres the camera eases out from the street (a wider view), 0 = normal
var drive_bys: DriveBy         # the level's `drive_bys` (cars that pass from behind), or null
var courier: Courier           # the level's scripted pedestrian to keep in frame, or null
var henchmen: Node             # the level's `henchmen` (henchmen.gd), or null
var runners: Node              # the level's `runners` (runners.gd), or null
var helicopters: Helicopter    # the level's `helicopters` (shuttles whose rotor wash drives the rain in under cover), or null
var squalls: Squall            # the level's `squalls` (gusts down the lane that shake the trees' water down), or null

var player: Player
var deathmatch := false
var player2: Player
var duel_camera: DuelCamera
var parcels: DuelParcels        # the upgrades lying about a deathmatch street, or null
var storm := 0.0               # 0..1 how far a deathmatch round's storm has risen: heavier rain, leaking cover, nothing dries
var sun_breaks: Array = []     # [SpotLight3D, its energy, [the shaft and dry patch meshes]] of every sun break
var camera: Camera3D
var rain_fx: RainFX
var hud: Node
var audio: Node
var world: Node3D
var builder: LevelBuilder
var _rain_curve: Array
var _wind_curve: Array
var _gusts := false
var _cam_locked := false
var _cam_x := 0.0
var _cam_bias := 0.0
var _cam_pull := 0.0
var _t := 0.0


func _ready() -> void:
	Tun.reload()
	deathmatch = Game.deathmatch
	set_physics_process(deathmatch)
	level_id = Game.current_level if Game.current_level != "" else Game.start_node
	Game.current_level = level_id
	data = Game.level_data(level_id)
	length = data.get("length", 100.0)
	end_x = data.get("end_x", length - 10.0)
	par_time = end_x / float(data.get("par_speed", Tun.f("par_speed")))
	_rain_curve = data.get("rain", [[0, 1], [1, 1]])
	_wind_curve = data.get("wind", [[0, 0], [1, 0]])
	_gusts = data.get("gusts", false)
	for c in data.get("crossings", []):
		crossings.append([float(c["x"]), float(c["x"]) + float(c["w"])])
	if not deathmatch:
		checkpoints = data.get("checkpoints", [])
	dry_falloff = float(data.get("dry", {}).get("falloff", NAN))
	for l in data.get("lots", []):
		if l.get("cover", "") == "trees":
			tree_spans.append([float(l["x"]), float(l["x"]) + float(l["w"])])

	var pre: Dictionary = Game.prebuilt
	Game.prebuilt = {}
	if pre.get("id", "") == level_id:
		# Built on a worker thread by Game.play_level while the loading card played.
		data = pre["data"]
		world = pre["world"]
		builder = pre["builder"]
		add_child(world)
	else:
		world = Node3D.new()
		world.name = "World"
		add_child(world)
		builder = LevelBuilder.new()
		var t0 := Time.get_ticks_msec()
		builder.build(world, data)
		if OS.get_cmdline_user_args().has("--fps-log"):
			print("build: %d ms" % (Time.get_ticks_msec() - t0))
	if builder.inn_door_x > 0.0:
		end_x = builder.inn_door_x
		par_time = end_x / float(data.get("par_speed", Tun.f("par_speed")))
	_parse_features()
	_setup_environment()
	_setup_shop_lights()

	if deathmatch:
		var at := duel_spawns()
		player = _duelist(0, at.x)
		player2 = _duelist(1, at.y)
		parcels = DuelParcels.new()
		parcels.name = "Parcels"
		parcels.level = self
		add_child(parcels)
		# Resolve both players together after their weather and all in-flight shots this tick.
		process_physics_priority = 100
	else:
		_start_walk()

	camera = Camera3D.new()
	camera.fov = cam("fov")
	camera.far = 400.0 if data.has("camera") else 200.0
	add_child(camera)
	camera.make_current()
	add_child(DynamicResolution.new())
	if deathmatch:
		duel_camera = DuelCamera.new()
		duel_camera.level = self
		add_child(duel_camera)
		duel_camera.update_view(0.0)
	else:
		_setup_walk_camera()

	var feats := preload("res://src/level/features.gd").new()
	feats.build(self, world, data)
	if track:
		var trains := preload("res://src/level/viaduct_trains.gd").new()
		trains.level = self
		add_child(trains)

	if deathmatch:
		hud = preload("res://src/ui/duel_hud.gd").new()
	else:
		_add_encounters()
		hud = preload("res://src/ui/hud.gd").new()
		_load_hints()
	hud.level = self
	add_child(hud)
	Game.hide_loading()   # the HUD starts on black and fades in
	if Game.settings.get("painterly", true):
		add_child(preload("res://src/fx/post_fx.gd").new())
	if ResourceLoader.exists("res://src/audio/level_audio.gd"):
		audio = load("res://src/audio/level_audio.gd").new()
		audio.level = self
		add_child(audio)


const SPAWN_STEP := 0.25          # m between the spots duel_spawns tries
const SPAWN_SEARCH := 20.0         # m in toward the middle it looks for cover to start under
const SPAWN_BODY := [Vector3(-0.25, 0.4, 0.0), Vector3(0.25, 0.4, 0.0), Vector3(-0.25, 1.85, 0.0),
	Vector3(0.25, 1.85, 0.0), Vector3(0.0, 1.5, 0.25), Vector3(0.0, 1.5, -0.25)]


## Where the two duellists start, P1 left: duel_start_frac in from either end of the street, or closer
## to its middle where walking toward each other from there, umbrellas up, would take them longer than
## duel_approach_s. Each then starts under the first cover from there in toward the middle, or the
## first tree on a street with no cover nearby.
func duel_spawns() -> Vector2:
	var gap := minf((1.0 - 2.0 * Tun.f("duel_start_frac")) * end_x,
		2.0 * Tun.f("walk_speed_umbrella") * Tun.f("duel_approach_s"))
	return Vector2(_covered_from((end_x - gap) * 0.5, 1.0), _covered_from((end_x + gap) * 0.5, -1.0))


## The first covered spot from x along `dir`, else the first well under trees, else x itself.
func _covered_from(x: float, dir: float) -> float:
	for shelter: Callable in [is_covered, func(at: float) -> bool: return under_trees(at - 0.5) and under_trees(at + 0.5)]:
		for i in int(SPAWN_SEARCH / SPAWN_STEP) + 1:
			if shelter.call(x + dir * i * SPAWN_STEP):
				return x + dir * i * SPAWN_STEP
	return x


## Whether someone standing at x, umbrella down, is under solid cover from the way the rain falls
## there, clear of the gutter streams. Trees leak and sun breaks let slanted rain in at their edges,
## so neither counts.
func is_covered(x: float) -> bool:
	for g in gutters:
		if absf(x - g) < 0.7:
			return false
	var space := get_world_3d().direct_space_state
	var up := -rain_dir(x) * 30.0
	var at := Vector3(x, ground_y(x), Tun.f("player_z"))
	for s: Vector3 in SPAWN_BODY:
		var q := PhysicsRayQueryParameters3D.create(at + s, at + s + up, Player.COVER_MASK)
		q.hit_back_faces = true
		q.hit_from_inside = true
		if space.intersect_ray(q).is_empty():
			return false
	return true


func _duelist(slot: int, x: float) -> Player:
	var p := Player.new()
	p.name = "Player%d" % (slot + 1)
	p.level = self
	p.duel_slot = slot
	p.tiers = Game.duel_match.kept[slot].duplicate()
	p.position = Vector3(x, ground_y(x), Tun.f("player_z"))
	add_child(p)
	return p


func _start_walk() -> void:
	player = Player.new()
	player.name = "Player"
	player.level = self
	var debug_cp := Game.debug_resume_cp >= 0 and Game.debug_resume_cp < checkpoints.size()
	var resume: bool = debug_cp or (Game.resuming and Game.checkpoint.get("id", "") == level_id)
	var spawn_x := Game.debug_start_x if Game.debug_start_x > 0.0 else 1.5
	if debug_cp:
		spawn_x = float(checkpoints[Game.debug_resume_cp])
	elif resume:
		spawn_x = float(Game.checkpoint["x"])
	# Placed before entering the tree: the player's first step runs from where _ready saw him, and a
	# later move would sweep him through every puddle between the start and the checkpoint.
	player.position = Vector3(spawn_x, ground_y(spawn_x), Tun.f("player_z"))
	add_child(player)
	player.wet = Game.debug_start_wet
	elapsed = Game.debug_clock
	if debug_cp:
		_take_checkpoint(Game.debug_resume_cp)
	if resume:
		_restore_checkpoint()
	Game.resuming = false
	player.defeated.connect(_on_defeated)
	player.arrived.connect(_on_arrived)


func _setup_walk_camera() -> void:
	_cam_x = player.position.x + cam("lead")
	_update_camera(1.0)
	if OS.get_cmdline_user_args().has("--player-close"):   # screenshot aid: a close camera on the walker
		var close := Camera3D.new()
		close.fov = 30.0
		player.add_child(close)
		close.position = Vector3(0.2, 1.05, 4.6)
		close.make_current.call_deferred()

	var t1 := Time.get_ticks_msec()
	rain_fx = RainFX.new()
	rain_fx.level = self
	rain_fx.camera = camera
	add_child(rain_fx)
	if OS.get_cmdline_user_args().has("--fps-log"):
		print("rain/cover map: %d ms" % (Time.get_ticks_msec() - t1))


## Only the campaign has traffic, pedestrians and player-triggered encounters.
func _add_encounters() -> void:
	for c in data.get("crossings", []):
		if c.get("car", false):
			var car := CarHazard.new()
			car.level = self
			car.crossing_x = float(c["x"])
			car.crossing_w = float(c["w"])
			world.add_child(car)
			cars.append(car)
			car.approaching.connect(_on_car_approaching)

	var peds := preload("res://src/level/pedestrians.gd").new()
	peds.level = self
	add_child(peds)
	if data.has("attackers"):
		attackers = preload("res://src/level/attackers.gd").new()
		attackers.name = "Attackers"
		attackers.level = self
		add_child(attackers)
	if data.has("henchmen"):
		henchmen = preload("res://src/level/henchmen.gd").new()
		henchmen.name = "Henchmen"
		henchmen.level = self
		add_child(henchmen)
	if data.has("pickup"):
		var pk := PickupCar.new()
		pk.level = self
		pk.crossing_x = float(data["pickup"]["x"])
		pk.after = int(data["pickup"].get("after", 0))
		for c in data.get("crossings", []):
			if absf(float(c["x"]) - pk.crossing_x) < 0.01:
				pk.crossing_w = float(c["w"])
		world.add_child(pk)
		cars.append(pk)
		pk.approaching.connect(_on_car_approaching)
	if data.has("drive_bys"):
		drive_bys = DriveBy.new()
		drive_bys.name = "DriveBys"
		drive_bys.level = self
		add_child(drive_bys)
	if data.has("runners"):
		runners = preload("res://src/level/runners.gd").new()
		runners.name = "Runners"
		runners.level = self
		add_child(runners)
	if data.has("helicopters"):
		helicopters = Helicopter.new()
		helicopters.name = "Helicopters"
		helicopters.level = self
		add_child(helicopters)
	if data.has("squalls"):
		squalls = Squall.new()
		squalls.name = "Squalls"
		squalls.level = self
		add_child(squalls)
	if data.has("follower"):
		var follower := preload("res://src/level/follower.gd").new()
		follower.name = "Follower"
		follower.level = self
		add_child(follower)
	if data.has("courier"):
		courier = Courier.new()
		courier.name = "Courier"
		courier.level = self
		add_child(courier)
	RaincoatFigure.place_all(self)

	var traffic := preload("res://src/level/traffic.gd").new()
	traffic.level = self
	add_child(traffic)


func _parse_features() -> void:
	for f in data.get("features", []):
		var x: float = f["x"]
		match f["type"]:
			"puddle":
				puddles.append([x - f.get("w", 1.0) * 0.5, x + f.get("w", 1.0) * 0.5, f.get("deep", false)])
			"sun":
				sun_zones.append([x, x + float(f["w"])])
				dry_zones.append([x, x + float(f["w"]), Tun.f("dry_sun_rate"), true])
			"vent":
				var w: float = f.get("w", 1.6)
				dry_zones.append([x - w * 0.5, x + w * 0.5, Tun.f("dry_vent_rate"), false])
			"fire_barrel":
				var w2: float = f.get("w", 1.8)
				dry_zones.append([x - w2 * 0.5, x + w2 * 0.5, Tun.f("dry_vent_rate") * 1.2, false])
	for g in builder.gutters:
		gutters.append(g["x"])
	track = builder.track
	_join_sun_to_cover()
	if deathmatch:
		return
	for pr in data.get("props", []):
		if pr.get("id", "") == "phone_booth" and pr.get("ring", false):
			phones.append({"x": float(pr["x"]), "keep": bool(pr.get("keep", false)), "line": String(pr.get("line", ""))})


## Sun breaks sit inset in an open lot, leaving a strip of rain between the break and the awning
## next to it — walking from the sun into the shelter got you briefly soaked at the awning's edge.
## Widen each break's rain-free span (not its drying) to meet cover that starts close by, running
## SUN_COVER_OVERLAP under it so the whole body is sheltered before the rain resumes.
const SUN_COVER_GAP := 2.0
const SUN_COVER_OVERLAP := 0.5


func _join_sun_to_cover() -> void:
	for z in sun_zones:
		for lot in data.get("lots", []):
			if String(lot.get("cover", "none")) == "none":
				continue
			var l0: float = lot["x"]
			var l1: float = l0 + float(lot["w"])
			if l0 >= z[1] and l0 - z[1] < SUN_COVER_GAP:
				z[1] = l0 + SUN_COVER_OVERLAP
			elif l1 <= z[0] and z[0] - l1 < SUN_COVER_GAP:
				z[0] = l1 - SUN_COVER_OVERLAP


# --- world queries --------------------------------------------------------------------------

func _curve(curve: Array, x: float) -> float:
	var p := clampf(x / maxf(end_x, 1.0), 0.0, 1.0)
	for i in range(1, curve.size()):
		if p <= float(curve[i][0]):
			var a: Array = curve[i - 1]
			var b: Array = curve[i]
			var t := (p - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.0001)
			return lerpf(float(a[1]), float(b[1]), t)
	return float(curve[-1][1])


func rain_intensity_raw(x: float) -> float:
	return _curve(_rain_curve, x) * lerpf(1.0, Tun.f("duel_storm_rain"), storm)


func rain_intensity(x: float) -> float:
	for z in sun_zones:
		if x > z[0] and x < z[1]:
			return rain_intensity_raw(x) * storm   # the storm clouds it over
	return rain_intensity_raw(x)


## Whether x is under a lot's trees (`cover: "trees"`), whose canopy keeps most of the rain off.
func under_trees(x: float) -> bool:
	for s in tree_spans:
		if x >= s[0] and x <= s[1]:
			return true
	return false


## Signed wind strength 0..~1 (+ blows toward +X = tailwind). In a squall's gust it adds `gust_wind`
## times the gust's strength in the gust's direction, unless `with_squalls` is false.
func wind(x: float, with_squalls := true) -> float:
	var w := _curve(_wind_curve, x)
	if _gusts:
		w *= 1.0 + 0.4 * sin(_t * 0.9) * sin(_t * 0.37 + 1.3)
	if with_squalls and squalls:
		w += squalls.push_at(x, elapsed) * Tun.f("gust_wind")
	return w


func rain_dir(x: float) -> Vector3:
	return Vector3(wind(x) * 0.9, -1.0, 0.0).normalized()


## The sun only dries what the umbrella isn't shading; vents and barrels warm you either way.
func dry_rate(x: float, umbrella_open: float) -> float:
	var r := 0.0
	for z in dry_zones:
		if x > z[0] and x < z[1]:
			r += z[2] * (1.0 - umbrella_open if z[3] else 1.0)
	return r * (1.0 - storm)


## Whether world x on lane z is inside the frame (with `margin` to spare). The frame is taken as at
## least 16:9, since a headless run's window is square, so the bots see what a player would.
func in_frame(x: float, z: float, margin := 0.3) -> bool:
	var vp := get_viewport().get_visible_rect().size
	var aspect := maxf(vp.x / maxf(vp.y, 1.0), 16.0 / 9.0)
	var half := (camera.global_position.z - z) * tan(deg_to_rad(camera.fov) * 0.5) * aspect
	return absf(x - camera.global_position.x) < half - margin


func ground_y(x: float) -> float:
	for c in crossings:
		if x > c[0] + 0.3 and x < c[1] - 0.3:
			return ROAD_Y
	return 0.0


func car_threat(x: float) -> bool:
	for c in cars:
		if c.is_threat_for(x):
			return true
	return false


## Whether a train's sheet of water is falling at x at level-clock time t. Callers pass `elapsed`.
func wash_at(x: float, t: float) -> bool:
	return track != null and (track.wash_at(x, t) or Game.debug_wash_always and track.on_track(x))


## Seconds until a train's sheet next falls at x (0 while it is falling there, INF off the track).
func wash_eta(x: float, t: float) -> float:
	return track.wash_eta(x, t) if track else INF


## 0..1 how hard a helicopter's rotor wash is driving the rain in at x at level-clock time t (callers
## pass `elapsed`). Inside it cover is no shelter. A launched helicopter's future is known, so a later
## t predicts it; one not yet launched reads 0.
func rotor_at(x: float, t: float) -> float:
	return helicopters.rotor_at(x, t) if helicopters else 0.0


## Seconds until a launched helicopter's wash reaches x (0 while it is on x, INF if none will).
func rotor_eta(x: float, t: float) -> float:
	return helicopters.rotor_eta(x, t) if helicopters else INF


## 0..1 how hard a squall's gust is blowing at x at level-clock time t (callers pass `elapsed`). A
## triggered gust's future is known, so a later t predicts it; one not yet triggered reads 0.
func gust_at(x: float, t: float) -> float:
	return squalls.gust_at(x, t) if squalls else 0.0


## The gust at x at level-clock time t, signed by the way it blows (+ toward +X).
func gust_push(x: float, t: float) -> float:
	return squalls.push_at(x, t) if squalls else 0.0


## Seconds until a triggered gust reaches x (0 while one is on x, INF if none will).
func gust_eta(x: float, t: float) -> float:
	return squalls.gust_eta(x, t) if squalls else INF


## A payphone rings from PHONE_HEAR before the walker reaches it until he passes it (or, with `keep`,
## on after that), unless he answers it (holds stop beside it).
const PHONE_HEAR := 18.0
const PHONE_PAST := 0.75       # he is still in front of the booth this far past its middle


func phone_ringing(i: int, px: float) -> bool:
	var ph: Dictionary = phones[i]
	if _seen.has("phone@%d" % i) or ph["x"] - px > PHONE_HEAR:
		return false
	return px <= ph["x"] + PHONE_PAST or ph["keep"]


func progress() -> float:
	return clampf(player.position.x / end_x, 0.0, 1.0) if player else 0.0


# --- loop -----------------------------------------------------------------------------------

## Raises a deathmatch round's storm on time.
func _raise_storm() -> void:
	storm = clampf((elapsed - Tun.f("duel_storm_at_s")) / Tun.f("duel_storm_rise_s"), 0.0, 1.0)
	for s: Array in sun_breaks:
		s[0].light_energy = s[1] * (1.0 - storm)
		for mesh: GeometryInstance3D in s[2]:
			mesh.transparency = storm


## Last physics task of a duel. A shot can fill the meter after Player's own wetness step.
func _physics_process(_delta: float) -> void:
	if finished:
		return
	var out1 := player.wet >= player.wet_max()
	var out2 := player2.wet >= player2.wet_max()
	if not out1 and not out2:
		return
	finished = true
	get_tree().paused = true
	var winner := -1 if out1 and out2 else int(out1)
	if winner >= 0:
		Game.duel_match.wins[winner] += 1
	hud.show_round(winner)


func _process(delta: float) -> void:
	_t += delta
	if deathmatch:
		elapsed += delta
		_raise_storm()
		duel_camera.update_view(delta)
		_update_gutter_streams()
		if Input.is_action_just_pressed(&"restart"):
			Game.play_round()
		return
	if player and player.state != Player.State.DEFEATED and player.state != Player.State.DONE and not finished:
		elapsed += delta
	_update_camera(delta)
	if player:
		_first_encounters()
		_street_hints()
		_train_and_phone_hints(delta)
		_update_gutter_streams()
		_check_checkpoints()
		if player.dry_spell > Tun.f("wet_max") * Achievements.PATIENT_SHARE:
			Game.achievements.unlock(&"patient")
		_still_s = _still_s + delta if player.state == Player.State.STOPPED else 0.0
		if _still_s >= Achievements.NOT_MOVING_S:
			Game.achievements.unlock(&"not_moving")
	if Game.autopilot and Game.trace_path != "" and player:
		_write_trace()
	if Game.autopilot and player and int(_t / 10.0) != int((_t - delta) / 10.0):
		print("t=%.0f x=%.1f wet=%.1f sta=%.1f open=%.2f state=%d" % [_t, player.position.x, player.wet, player.stamina, player.open, player.state])
	if Input.is_action_just_pressed(&"restart") and not get_tree().paused and not _walking_off:
		Game.play_level(level_id)


var _trace_file: FileAccess
var _trace_next_x := 0.0


func _write_trace() -> void:
	if _trace_file == null:
		_trace_file = FileAccess.open(Game.trace_path, FileAccess.WRITE)
		if _trace_file == null:
			push_error("cannot open trace file " + Game.trace_path)
			Game.trace_path = ""
			return
	var done: bool = player.state == Player.State.DONE or player.state == Player.State.DEFEATED
	if player.position.x < _trace_next_x and not done:
		return
	_trace_next_x = player.position.x + 0.25
	var row := {"t": snappedf(_t, 0.01), "x": snappedf(player.position.x, 0.01), "wet": snappedf(player.wet, 0.01),
		"stamina": snappedf(player.stamina, 0.1), "open": snappedf(player.open, 0.01), "tilt": snappedf(player.tilt, 0.01),
		"sheltered": player.sheltered, "speed": snappedf(player.speed, 0.01), "hurry": snappedf(player.hurry, 0.01),
		"exhausted": player.exhausted, "state": int(player.state), "stats": player.stats.duplicate()}
	_trace_file.store_line(JSON.stringify(row))
	_trace_file.flush()


## When the umbrella is catching a gutter stream, cut the falling column off at the canopy and
## move its splash up onto the umbrella, so what you see matches what you hear.
func _update_gutter_streams() -> void:
	for gv in gutter_visuals:
		var gx: float = gv[0]
		var col: MeshInstance3D = gv[1]
		var sp: GPUParticles3D = gv[2]
		var top: float = gv[3]
		var bottom := _gutter_bottom(player, gx)
		if player2:
			bottom = maxf(bottom, _gutter_bottom(player2, gx))
		var h := top - bottom
		col.scale.y = h
		col.position.y = bottom + h * 0.5
		sp.position.y = bottom + 0.03


func _gutter_bottom(p: Player, gx: float) -> float:
	if absf(gx - p.position.x) >= 1.6 or p.gutter_on_umbrella <= 0.0:
		return 0.02
	var c := p.umbrella.canopy_center()
	var r := maxf(p.umbrella.current_radius(), 0.01)
	var d := clampf(absf(gx - c.x) / r, 0.0, 1.0)
	return c.y + 0.15 - 0.3 * d * d


var _seen := {}
var _next_cp := 0


func _check_checkpoints() -> void:
	if finished or (player.state != Player.State.WALK and player.state != Player.State.STOPPED):
		return
	while _next_cp < checkpoints.size() and player.position.x >= float(checkpoints[_next_cp]):
		_take_checkpoint(_next_cp)


## Remembers the walker's state at checkpoint `i` so a failed run can resume from it.
func _take_checkpoint(i: int) -> void:
	Game.checkpoint = {"id": level_id, "index": i, "x": float(checkpoints[i]), "wet": player.wet,
		"stamina": player.stamina, "exhausted": player.exhausted, "elapsed": elapsed, "stats": player.stats.duplicate(),
		"seen": _seen.duplicate(), "shots": player.gun.shots}
	if courier:
		Game.checkpoint["courier"] = courier.suspicion
	_next_cp = i + 1


## Restores the walker's state from `Game.checkpoint`; _ready already spawned him at its x.
func _restore_checkpoint() -> void:
	var cp := Game.checkpoint
	# A resume never starts more than 80% wet; past the second resume of the same segment each one
	# takes another 5% off, so a bad snapshot can't trap a stubborn player.
	var wet_max := Tun.f("wet_max")
	var relief_steps := maxi(0, int(cp.get("restarts", 0)) - int(Tun.f("checkpoint_relief_after")))
	player.wet = maxf(0.0, minf(cp["wet"], wet_max * Tun.f("checkpoint_wet_cap")) - relief_steps * Tun.f("checkpoint_relief") * wet_max)
	player.stamina = cp["stamina"]
	player.exhausted = cp["exhausted"]
	player.stats = cp["stats"].duplicate()
	player.gun.shots = cp.get("shots", player.gun.shots)
	elapsed = cp["elapsed"]
	_seen = cp["seen"].duplicate()
	_next_cp = int(cp["index"]) + 1
	resumed = true


var _hints: Array = []   # [x, text, duration] from the level's `hints`, ascending x
var _next_hint := 0


## A checkpoint resume spawns the walker past some hints; those stay spent.
func _load_hints() -> void:
	for h in data.get("hints", []):
		_hints.append([float(h["x"]), String(h["text"]), float(h.get("dur", 4.0))])
	_hints.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	while _next_hint < _hints.size() and _hints[_next_hint][0] <= player.position.x:
		_next_hint += 1


## Each of the level's `hints` shows once, as the walker passes its x.
func _street_hints() -> void:
	while _next_hint < _hints.size() and player.position.x >= _hints[_next_hint][0]:
		var h: Array = _hints[_next_hint]
		_next_hint += 1
		if hud:
			hud.hint(h[1], h[2])


## A hint for a one-off event, remembered with the first-encounter hints so a resume keeps it spent.
func hint_once(key: String, text: String, dur := 4.0) -> void:
	if _seen.has(key) or hud == null:
		return
	_seen[key] = true
	hud.hint(text, dur)


## The street on each side of the start that introduces a feature: the only one to caption it.
const INTRO_STREETS := {
	"gutter": ["main_street"], "sun": ["main_street"], "stop": ["main_street"],
	"wind": ["canal_row", "neon_junction"], "car": ["mill_road", "arcade_lane"],
	"train": ["viaduct_road", "telstar_parade"], "gun": ["the_bypass", "rocket_row"],
	"drive_by": ["the_bypass", "atomic_avenue"],
	"pursuer": ["viaduct_road"], "pursuer_tilt": ["viaduct_road"],
	"courier": ["atomic_avenue"], "courier_window": ["atomic_avenue"], "courier_glance": ["atomic_avenue"],
	"henchman": ["rocket_row"], "rotor": ["skyway_terminal"], "gust": ["long_lane"], "runner": ["long_lane"],
}


## A hint for a feature in INTRO_STREETS, once per attempt on its introductory street. A failed attempt
## or an earlier finish doesn't use it up: the player is about to need it again.
func teach_once(key: String, text: String, dur := 4.0) -> void:
	if Game.branch.has(level_id) and level_id not in INTRO_STREETS[key]:
		_seen[key] = true
		return
	hint_once(key, text, dur)


func _first_encounters() -> void:
	if hud == null or not hud.has_method("hint") or player.state != Player.State.WALK:
		return
	var x := player.position.x
	if not _seen.has("gutter"):
		for g in gutters:
			if g - x > 0.0 and g - x < 5.0:
				teach_once("gutter", "Overflowing gutter — keep the umbrella upright.", 3.5)
				break
	if not _seen.has("sun"):
		for z in sun_zones:
			if z[0] - x > 0.0 and z[0] - x < 4.0:
				teach_once("sun", "A break in the clouds. Close the umbrella and let the sun dry you off.", 3.5)
				break
	if not _seen.has("wind") and absf(wind(x, false)) > 0.18:
		teach_once("wind", "The wind is slanting the rain — tilt the umbrella into it ({tilt}).", 4.0)
	if player.gun.armed and elapsed > 1.5:
		teach_once("gun", "There's a reason the umbrella is heavy. ({fire})", 5.0)
	if player.stamina <= Tun.f("stop_threshold") * Tun.f("stamina_max") and player.sheltered:
		teach_once("stop", "Puffed out? Hold {stop} to stand still under cover and catch your breath.", 3.5)


const PHONE_ANSWER_M := 1.5
const PHONE_ANSWER_S := 0.6    # to hear a phone's `line`
const PHONE_LISTEN_S := 5.0    # to stop any phone ringing, and be popular
var _phone_at := -1            # the phone that was ringing beside him when he stopped
var _phone_hold := 0.0
var _still_s := 0.0            # how long he has stood still


## The first train's warning, and a phone's `line` once he holds stop beside it while it rings
## (which answers it).
func _train_and_phone_hints(delta: float) -> void:
	if hud == null or not hud.has_method("hint"):
		return
	var x := player.position.x
	if not _seen.has("train") and player.state == Player.State.WALK and wash_eta(x, elapsed) <= Track.WARN_S:
		teach_once("train", "Trains splash as they pass. Hold the umbrella upright, or stop under an awning.", 4.5)
	if player.state != Player.State.STOPPED:
		_phone_at = -1
		_phone_hold = 0.0
		return
	for i in phones.size():
		if _phone_at < 0 and absf(phones[i]["x"] - x) < PHONE_ANSWER_M and phone_ringing(i, x):
			_phone_at = i
	if _phone_at < 0:
		return
	_phone_hold += delta
	var key := "phone@%d" % _phone_at
	var line: String = phones[_phone_at]["line"]
	if _phone_hold >= PHONE_ANSWER_S and line != "" and not _seen.has(key):
		_seen[key] = true
		hud.hint(line, 5.0)
	if _phone_hold >= PHONE_LISTEN_S:
		_seen[key] = true
		Game.achievements.unlock(&"popular")


const CAM_PULL_EASE := 2.2     # 1/s: how quickly the camera eases out or back in for camera_pull
const CAM_PULL_RISE := 0.12    # and rises this much per metre, so the pavement stays mid-frame
## The level field `camera` overrides these tunables for one street (a wider shot of a tall street).
const CAM_KEYS := {"distance": "camera_distance", "height": "camera_height", "fov": "camera_fov",
	"pitch": "camera_pitch_deg", "lead": "camera_lead"}


## The street's camera setting `key` (a CAM_KEYS key): its `camera` override, else the tunable.
func cam(key: String) -> float:
	var c: Dictionary = data.get("camera", {})
	return float(c[key]) if c.has(key) else Tun.f(CAM_KEYS[key])


func _update_camera(delta: float) -> void:
	if player == null or camera == null:
		return
	if not _cam_locked:
		_cam_bias = move_toward(_cam_bias, camera_bias, 1.6 * delta)
		var target := player.position.x + cam("lead") + _cam_bias
		_cam_x = lerpf(_cam_x, target, 1.0 - exp(-6.0 * delta))
		_cam_pull = lerpf(_cam_pull, camera_pull, 1.0 - exp(-CAM_PULL_EASE * delta))
	var z := Tun.f("player_z") + cam("distance") + _cam_pull
	camera.position = Vector3(_cam_x, cam("height") + _cam_pull * CAM_PULL_RISE, z)
	camera.rotation = Vector3(deg_to_rad(cam("pitch")), 0, 0)
	# Fade only posts on the camera-to-walker sightline. World x alone is off by
	# half a metre with the camera leading the walker, and more under a camera pull.
	var line := (player.position.x - _cam_x) / (z - player.position.z)
	for post in builder.foreground_posts:
		var pos := post.global_position
		var dx := absf(pos.x - (_cam_x + line * (z - pos.z)))
		var fade := 0.84 * (1.0 - smoothstep(0.16, 0.54, dx))
		if post.transparency != fade:
			post.transparency = fade


# --- flow -----------------------------------------------------------------------------------

func _on_car_approaching() -> void:
	teach_once("car", "Headlights! Tilt the umbrella forward to block the splash ({tilt_forward})", 3.5)


const WALK_OFF_S := 5.0
const LIE_S := 2.5              # run over, he lies there this long instead
const WALK_OFF_GRACE_S := 0.3   # a button held or mashed as he gives up doesn't skip it unseen
var _walking_off := false
var _walk_off_t := 0.0
var _skip_walk_off := false


func _on_defeated() -> void:
	_cam_locked = true
	var run_over := player.fail_cause == &"car"
	Game.achievements.street_failed(level_id, player.fail_cause, player.wet >= Tun.f("wet_max"), progress())
	if hud and hud.has_method("close_pause"):
		hud.close_pause()
	if Game.autopilot and Game._shots.is_empty():
		print("AUTOPILOT_DEFEATED x=%.1f t=%.1f stats=%s" % [player.position.x, elapsed, JSON.stringify(player.stats)])
		get_tree().quit()
		return
	var made := progress()
	# He trudges off the frozen screen (or lies in it) before the fail card; any press skips to it.
	var wait := LIE_S if run_over else WALK_OFF_S
	_walking_off = true
	_walk_off_t = 0.0
	_skip_walk_off = false
	while _walk_off_t < wait and not _skip_walk_off:
		await get_tree().process_frame
		if not is_inside_tree():
			return
		if not get_tree().paused:
			_walk_off_t += get_process_delta_time()
	hud.show_fail(made)
	# Through this frame, so the press that skipped doesn't also restart the street.
	await get_tree().process_frame
	_walking_off = false


func _input(event: InputEvent) -> void:
	if not _walking_off or _walk_off_t < WALK_OFF_GRACE_S:
		return
	var press := false
	if event is InputEventKey:
		press = event.pressed and not event.is_echo()
	elif event is InputEventMouseButton:
		press = event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]
	elif event is InputEventJoypadButton or event is InputEventScreenTouch:
		press = event.pressed
	elif event is InputEventJoypadMotion:   # the triggers
		press = Input.is_action_just_pressed(&"umbrella") or Input.is_action_just_pressed(&"hurry")
	if press:
		_skip_walk_off = true
		get_viewport().set_input_as_handled()


func _on_arrived() -> void:
	finished = true
	var wet := player.wet
	var t := elapsed
	while player.state != Player.State.DONE:
		await get_tree().process_frame
		if not is_inside_tree():
			return
	await get_tree().create_timer(0.6, false).timeout
	if not is_inside_tree():
		return
	var result := Game.finish_level(level_id, wet, t, par_time)
	Game.achievements.street_finished(result, player.stats)
	if Game.autopilot and Game._shots.is_empty():
		print("AUTOPILOT_RESULT ", JSON.stringify(result), " stats=", JSON.stringify(player.stats))
		get_tree().quit()
		return
	hud.show_result(result)


# --- environment ----------------------------------------------------------------------------

func _setup_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.05, 0.07, 0.12)
	sm.sky_horizon_color = Color(0.17, 0.2, 0.27)
	sm.ground_bottom_color = Color(0.03, 0.03, 0.04)
	sm.ground_horizon_color = Color(0.17, 0.2, 0.27)
	sm.sun_angle_max = 0.0
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.55
	env.ambient_light_sky_contribution = 0.8
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.1
	env.ssr_enabled = true
	env.ssr_max_steps = 48
	env.ssr_fade_in = 0.1
	env.ssr_fade_out = 2.0
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 0.9
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.028
	var neon: float = data.get("neon", 0.0)
	env.volumetric_fog_albedo = Color(0.55, 0.6, 0.7).lerp(Color(0.6, 0.5, 0.75), neon)
	env.volumetric_fog_emission = Color(0.03, 0.035, 0.05).lerp(Color(0.05, 0.02, 0.07), neon)
	env.volumetric_fog_anisotropy = 0.4
	env.volumetric_fog_length = 70.0
	env.fog_enabled = true
	env.fog_light_color = Color(0.16, 0.17, 0.21)
	env.fog_density = 0.012
	env.fog_aerial_perspective = 0.4
	env.adjustment_enabled = true
	env.adjustment_saturation = lerpf(0.82, 1.05, neon)
	env.adjustment_contrast = 1.05
	# Keep the two routes distinct, from sodium-lit terraces to the cold glass terminal.
	match data.get("aesthetic", ""):
		"rundown":
			env.volumetric_fog_albedo = Color(0.61, 0.56, 0.51)
			env.adjustment_saturation = 0.92
			env.ambient_light_energy = 0.75
		"industrial":
			env.fog_light_color = Color(0.12, 0.24, 0.26)
			env.volumetric_fog_albedo = Color(0.36, 0.63, 0.68)
			env.volumetric_fog_density = 0.037
		"outskirts":
			env.fog_light_color = Color(0.24, 0.27, 0.32)
			env.adjustment_saturation = 0.74
		"rundown_neon":
			env.volumetric_fog_albedo = Color(0.73, 0.49, 0.68)
		"neon":
			env.adjustment_saturation = 1.13
			env.glow_intensity = 0.84
		"modern":
			env.volumetric_fog_albedo = Color(0.42, 0.68, 0.87)
			env.volumetric_fog_density = 0.018
			env.ambient_light_energy = 0.74
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var moon := DirectionalLight3D.new()
	moon.light_color = Color(0.55, 0.66, 0.92).lerp(Color(0.5, 0.55, 1.0), float(data.get("neon", 0.0)))
	moon.light_energy = 0.5
	moon.rotation = Vector3(deg_to_rad(-55), deg_to_rad(-30), 0)
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 40.0
	moon.light_volumetric_fog_energy = 0.3
	if builder.country():
		CountryBuilder.environment(env, moon)
	add_child(moon)
	if data.get("aesthetic", "") == "suburban":
		SuburbanBuilder.mood(env, moon)   # a grey late afternoon: daylight, not night
	if Game.settings["low_quality"]:
		GraphicsCheck.apply_low(env, moon)


func _setup_shop_lights() -> void:
	for lw in builder.lit_windows:
		var om := OmniLight3D.new()
		om.light_color = lw[1]
		om.light_energy = 1.5
		om.omni_range = 5.0
		om.omni_attenuation = 1.2
		om.position = lw[0]
		om.light_volumetric_fog_energy = 1.5
		world.add_child(om)
		# Spill light onto the wet sidewalk.
		var spill := OmniLight3D.new()
		spill.light_color = lw[1]
		spill.light_energy = 0.45
		spill.omni_range = 4.0
		spill.position = Vector3(lw[0].x, 1.2, 1.2)
		world.add_child(spill)
