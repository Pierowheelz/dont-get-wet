extends Node
## Level soundscape. Rain layers follow intensity; under cover the open-rain bed is muffled and
## the awning patter comes up; the umbrella drums when open in the rain; music loses its top end
## as the walker gets wetter. Missing files are skipped silently (audio is optional content).

const DIR := "res://assets/audio/"

var level: Node
var _loops := {}
var _sfx_pool: Array[AudioStreamPlayer] = []
var _prev_open := [0.0, 0.0]
var _open_dir := [0, 0]
var _music_filter: AudioEffectLowPassFilter
var _rain_filter: AudioEffectLowPassFilter
var _cache := {}
var _heard := {}               # [body, blocked, attack] -> when its last hit sounded
var _elapsed := 0.0
var _card := 0.0               # 0 on the street, 1 behind the result card
const HIT_GAP_S := 0.5
const TENSE_FROM := 5         # streets of this difficulty and up play the tenser score


func _ready() -> void:
	_setup_buses()
	_loop("rain_light", "rain_light_loop", "Rain")
	_loop("rain_heavy", "rain_heavy_loop", "Rain")
	_loop("awning", "rain_on_awning_loop", "SFX")
	_loop("umbrella", "rain_on_umbrella_loop", "SFX")
	_loop("gutter_umb", "gutter_on_umbrella_loop", "SFX")
	_loop("wind", "wind_loop", "SFX")
	_loop("traffic", "traffic_distant_loop", "SFX")
	var node: Dictionary = Game.nodes.get(level.level_id, {})
	_loop("music", "music_tail_loop" if int(node.get("difficulty", 1)) >= TENSE_FROM else "music_level_loop", "Music")
	for i in 8:
		var p := AudioStreamPlayer.new()
		p.bus = &"SFX"
		add_child(p)
		_sfx_pool.append(p)
	for g in level.gutters:
		var s := _stream("gutter_loop")
		if s:
			var p3 := AudioStreamPlayer3D.new()
			p3.stream = s
			p3.bus = &"SFX"
			p3.max_distance = 14.0
			p3.unit_size = 2.0
			p3.position = Vector3(g, 1.2, 1.6)
			p3.autoplay = true
			level.world.add_child(p3)
	_listen(level.player)
	if level.player2:
		_listen(level.player2)
	for ph in level.phones:
		_add_phone(float(ph["x"]))
	for car in level.cars:
		car.approaching.connect(func() -> void: _play_3d("car_pass", car, 4.0))
		car.splashed_puddle.connect(func(at: Vector3) -> void: _play_3d_at("car_splash", at, 2.0))
	for f in level.data.get("features", []):
		if f["type"] in ["fire_barrel", "vent"]:
			_warm_spot("fire_barrel_loop" if f["type"] == "fire_barrel" else "warm_vent_loop", float(f["x"]))


## Water arriving on someone, called by DropletBurst as it lands: on their canopy, or on them. The
## several bursts of one splash share `attack` 0 and count as one arrival; each shot has its own.
func water_hit(body: WetBody, blocked: bool, share: float, attack: int) -> void:
	var key := [body.get_instance_id(), blocked, attack]
	if not body is Player or _elapsed - float(_heard.get(key, -9.0)) < HIT_GAP_S:
		return
	_heard[key] = _elapsed
	if blocked:
		play("puddle_splash", -3.0, 1.3)
	else:
		play("car_splash", lerpf(-12.0, -1.0, clampf(share, 0.0, 1.0)), 1.4)


func _warm_spot(file: String, x: float) -> void:
	var s := _stream(file)
	if s == null:
		return
	var p3 := AudioStreamPlayer3D.new()
	p3.stream = s
	p3.bus = &"SFX"
	p3.volume_db = 7.0
	p3.unit_size = 2.4
	p3.max_distance = 16.0
	p3.position = Vector3(x, 0.8, 1.2)
	p3.autoplay = true
	level.world.add_child(p3)


func _listen(pl: Player) -> void:
	pl.footstep.connect(func(running: bool) -> void:
		play(("footstep_run_%d" if running else "footstep_wet_%d") % randi_range(1, 4), -8.0 if not running else -5.0, randf_range(0.92, 1.08))
		var soaked := clampf((pl.wet / pl.wet_max() - 0.45) / 0.45, 0.0, 1.0)
		if soaked > 0.0:
			play("squelch_%d" % randi_range(1, 4), lerpf(-20.0, -9.0, soaked), randf_range(0.88, 1.08)))
	pl.puddle_stepped.connect(func(_p: Vector3, running: bool) -> void: play("puddle_splash", 0.0 if running else -4.0))
	if level.deathmatch:
		return
	pl.defeated.connect(func() -> void:
		if pl.fail_cause == &"car":
			play("car_hit", 0.0)
		play("umbrella_drop", -2.0)
		get_tree().create_timer(1.2).timeout.connect(func() -> void: play("fail_sting", -3.0)))
	pl.arrived.connect(func() -> void:
		get_tree().create_timer(1.6).timeout.connect(func() -> void: play("door_open", -4.0))
		get_tree().create_timer(2.4).timeout.connect(func() -> void: play("win_sting", -4.0)))


## Payphones marked `"ring": true` ring while Level.phone_ringing says so. A lamp in the booth
## flashes with each ring, so you can see which one is calling.
var _phones: Array = []        # [player, next ring time, lamp], in Level.phones order
const PHONE_CADENCE := 3.0
const PHONE_FLASH := 1.0       # the double ring lasts this long


func _add_phone(x: float) -> void:
	var p3 := AudioStreamPlayer3D.new()
	p3.stream = _stream("phone_ring")
	p3.bus = &"SFX"
	p3.max_distance = 26.0
	p3.unit_size = 3.0
	p3.volume_db = -6.0
	p3.position = Vector3(x, 1.6, 0.5)
	level.world.add_child(p3)
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.72, 0.35)
	lamp.light_energy = 0.0
	lamp.omni_range = 1.8
	lamp.light_volumetric_fog_energy = 0.0
	lamp.position = Vector3(x, 2.2, 0.75)
	level.world.add_child(lamp)
	_phones.append([p3, 0.0, lamp])


func _ring_phones(delta: float, px: float) -> void:
	for i in _phones.size():
		var ph: Array = _phones[i]
		var p3: AudioStreamPlayer3D = ph[0]
		var lamp: OmniLight3D = ph[2]
		if not level.phone_ringing(i, px):
			if p3.playing:
				p3.stop()
			ph[1] = 0.0
			lamp.light_energy = 0.0
			continue
		ph[1] -= delta
		if ph[1] <= 0.0:
			ph[1] = PHONE_CADENCE
			p3.play()
		var since: float = PHONE_CADENCE - ph[1]
		var burst := since < 0.4 or (since > 0.6 and since < PHONE_FLASH)
		lamp.light_energy = move_toward(lamp.light_energy, 2.0 if burst else 0.0, 20.0 * delta)


func _setup_buses() -> void:
	for bus_name in ["Music", "SFX", "Rain"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			AudioServer.add_bus()
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, &"Master")
			var lp := AudioEffectLowPassFilter.new()
			lp.cutoff_hz = 20000.0
			AudioServer.add_bus_effect(idx, lp)
	_music_filter = AudioServer.get_bus_effect(AudioServer.get_bus_index("Music"), 0)
	_rain_filter = AudioServer.get_bus_effect(AudioServer.get_bus_index("Rain"), 0)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), linear_to_db(Game.settings.get("music", 0.7)))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("SFX"), linear_to_db(Game.settings.get("sfx", 1.0)))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Rain"), linear_to_db(Game.settings.get("sfx", 1.0)))


func _stream(name: String) -> AudioStream:
	if _cache.has(name):
		return _cache[name]
	var s: AudioStream = null
	for ext in [".ogg", ".wav"]:
		if ResourceLoader.exists(DIR + name + ext):
			s = load(DIR + name + ext)
			break
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = name.ends_with("_loop")
	elif s is AudioStreamWAV and name.ends_with("_loop"):
		(s as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
		(s as AudioStreamWAV).loop_end = int((s as AudioStreamWAV).get_length() * (s as AudioStreamWAV).mix_rate)
	_cache[name] = s
	return s


func _loop(key: String, file: String, bus: String) -> void:
	var s := _stream(file)
	if s == null:
		return
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.bus = bus
	p.volume_db = -80.0
	add_child(p)
	p.play(randf() * maxf(s.get_length() - 1.0, 0.0))
	_loops[key] = p


func _set_loop(key: String, linear: float, delta: float, speed := 3.0) -> void:
	if not _loops.has(key):
		return
	var p: AudioStreamPlayer = _loops[key]
	var cur := db_to_linear(p.volume_db)
	cur = move_toward(cur, clampf(linear, 0.0, 1.5), speed * delta)
	p.volume_db = linear_to_db(maxf(cur, 0.0001))


func play(name: String, db := 0.0, pitch := 1.0) -> void:
	var s := _stream(name)
	if s == null:
		return
	for p in _sfx_pool:
		if not p.playing:
			p.stream = s
			p.volume_db = db
			p.pitch_scale = pitch
			p.play()
			return


func _play_3d(name: String, parent: Node3D, db: float) -> void:
	var s := _stream(name)
	if s == null:
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = s
	p.bus = &"SFX"
	p.volume_db = db
	p.max_distance = 60.0
	p.unit_size = 6.0
	parent.add_child(p)
	p.play()
	p.finished.connect(p.queue_free)


func _play_3d_at(name: String, at: Vector3, db: float) -> void:
	var holder := Node3D.new()
	level.world.add_child(holder)
	holder.global_position = at
	_play_3d(name, holder, db)
	get_tree().create_timer(4.0).timeout.connect(holder.queue_free)


func car_pass(car: Node3D) -> void:
	_play_3d("car_pass", car, 0.0)


func _process(delta: float) -> void:
	var pl: Player = level.player
	if pl == null:
		return
	var x := pl.position.x
	_ring_phones(delta, x)
	var inten: float = level.rain_intensity(x)
	var sheltered := pl.sheltered
	var patter := pl.umbrella.open * inten if not sheltered else 0.0
	var drum := pl.gutter_on_umbrella * pl.umbrella.open
	var wind := absf(level.wind(x))
	var wet := pl.wet
	var other: Player = level.player2
	if other:
		var rain: float = level.rain_intensity(other.position.x)
		if not other.sheltered:
			patter = maxf(patter, other.umbrella.open * rain)
		drum = maxf(drum, other.gutter_on_umbrella * other.umbrella.open)
		wind = maxf(wind, absf(level.wind(other.position.x)))
		inten = maxf(inten, rain)
		wet = maxf(wet, other.wet)
		sheltered = sheltered and other.sheltered
		_umbrella_sound(other, 1)
	wind = maxf(wind, level.storm * 0.6)
	var heavy := clampf((inten - 0.8) / 0.5, 0.0, 1.0)
	var under_umbrella := pl.umbrella.open > 0.3 and (not other or other.umbrella.open > 0.3)
	_elapsed += delta
	# Behind the result card the street drops away, and further while the narrator speaks.
	_card = move_toward(_card, 1.0 if level.finished or (level.hud and level.hud.card_up()) else 0.0, delta / 1.5)
	var away := lerpf(1.0, 0.45, _card)
	# In a sun break the rain either side is still falling, so its sound thins instead of stopping.
	var near := maxf(inten, 0.3 * level.rain_intensity_raw(x)) * away
	# Open-rain bed: always present, muffled when sheltered / under the umbrella.
	_set_loop("rain_light", near * (1.0 - heavy * 0.6) * 0.8, delta)
	_set_loop("rain_heavy", near * heavy * 0.9, delta)
	if _rain_filter:
		var target := 20000.0
		if sheltered:
			target = 2200.0
		elif under_umbrella:
			target = 5000.0
		_rain_filter.cutoff_hz = lerpf(_rain_filter.cutoff_hz, target, 1.0 - exp(-5.0 * delta))
	_set_loop("awning", (0.75 if sheltered else 0.0) * inten * away, delta)
	# A rotor or a train drives water onto the canopy under any roof.
	patter = maxf(patter, 1.25 * pl.wash_on_umbrella * pl.umbrella.open)
	if other:
		patter = maxf(patter, 1.25 * other.wash_on_umbrella * other.umbrella.open)
	_set_loop("umbrella", patter * 0.9 * away, delta, 6.0)
	# A gutter stream drumming on the canopy: fast attack, quick release as he walks out of it.
	_set_loop("gutter_umb", drum * 1.3, delta, 9.0)
	_set_loop("wind", wind * 1.2, delta)
	_set_loop("traffic", 0.25 * away, delta)
	var defeated := pl.state == Player.State.DEFEATED
	_set_loop("music", 0.0 if defeated else 0.55 * lerpf(1.0, 0.5 if Game.narrating() else 0.8, _card), delta, 0.6)
	if _music_filter:
		wet /= Tun.f("wet_max")
		_music_filter.cutoff_hz = 9000.0 * pow(420.0 / 9000.0, clampf(wet, 0.0, 1.0))
	_umbrella_sound(pl, 0)


func _umbrella_sound(pl: Player, slot: int) -> void:
	# Umbrella open/close sound when the motion starts in a new direction.
	var d := signf(pl.open - _prev_open[slot])
	if d != 0.0 and int(d) != _open_dir[slot]:
		_open_dir[slot] = int(d)
		if d > 0.0 and _prev_open[slot] < 0.5:
			play("umbrella_open", -4.0, randf_range(0.95, 1.05))
		elif d < 0.0 and _prev_open[slot] > 0.5:
			play("umbrella_close", -5.0, randf_range(0.95, 1.05))
	_prev_open[slot] = pl.open
