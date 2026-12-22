extends Node
## Headless gameplay tests: tools/test.sh, or one process with godot --headless --fixed-fps 60 --path . res://tests/run_tests.tscn
## Loaded and judged by tests/test_main.gd, which also fails the run on any logged error.

var failures := 0
var level: Node


func _ready() -> void:
	_run.call_deferred()


func check(cond: bool, msg: String) -> void:
	if cond:
		print("  ok   ", msg)
	else:
		failures += 1
		print("  FAIL ", msg)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _idle_frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Waits on game time, not the wall clock, so a --fixed-fps run doesn't sit idle.
func _seconds(secs: float) -> void:
	await get_tree().create_timer(secs).timeout


func _place(x: float, open: float, tilt := 0.0) -> float:
	var p: Player = level.player
	p.position = Vector3(x, level.ground_y(x), Tun.f("player_z"))
	p.open = open
	p.tilt = tilt
	p.visual.set_umbrella_pose(p.arm_raise(), tilt, 0.0)
	await _frames(3)
	p._update_umbrella()
	await get_tree().process_frame   # the canopy rebuilds its collider in _process
	for i in 2:   # raycasts see the moved canopy only after physics has stepped
		await get_tree().physics_frame
	return p._rain_exposure()


func _test_sun_drying() -> void:
	var sun: Array = []
	for f in level.data["features"]:
		if f["type"] == "sun":
			sun = [f["x"], f["x"] + f["w"]]
	if sun.is_empty():
		check(false, "main_street has a sun break to test")
		return
	var x: float = (sun[0] + sun[1]) * 0.5
	var shut: float = level.dry_rate(x, 0.0)
	check(shut > 0.0, "sun break, umbrella closed: dries at %.2f/s" % shut)
	check(level.dry_rate(x, 1.0) == 0.0, "sun break, umbrella open: the canopy shades him, no drying")
	var floor_rate: float = Tun.f("wet_max") * 0.01 / 5.0
	check(Player.dry_speed(shut, 0.95) == shut and Player.dry_speed(shut, 0.6) < shut * 0.1,
		"drying runs at full rate when soaked and slows sharply when fairly dry (%.3f/s at 60%%)" % Player.dry_speed(shut, 0.6))
	check(is_equal_approx(Player.dry_speed(shut, 0.0), floor_rate),
		"drying never drops below 1%% per 5 s (%.3f/s when bone dry)" % Player.dry_speed(shut, 0.0))
	check(Player.dry_speed(0.0, 0.0) == 0.0 and Player.dry_speed(0.05, 0.0) == 0.05,
		"the floor never dries him outside a warm spot or faster than the spot itself")
	check(not level.player._exposed_at(x), "autopilot treats the sunlit lot as safe, so it closes the umbrella")


func _test_feedback_url() -> void:
	var url := Game.feedback_url()
	check(url.contains("template=feedback.yml") and url.ends_with("&version=%s" % ProjectSettings.get_setting("application/config/version")),
		"feedback link opens the form with the version filled in")


## The score card's "beat your best by N" is the gap to the first score that pays another token.
func _test_next_token() -> void:
	var k := Tun.f("tokens_per_point")
	var exact := true
	for best in [0, 153, 154, 800, 900, 923]:
		var need := Game.points_to_next_token(best)
		exact = exact and need > 0 and floor((best + need) * k) == floor(best * k) + 1 and floor((best + need - 1) * k) == floor(best * k)
	check(exact, "points to the next token land exactly on the score that pays it")
	check(Game.points_to_next_token(1000) == 0, "a best with no paying score left above it asks for nothing")


## A street's `load` and `fail` lines from levels/index.json; streets without them keep the defaults.
func _test_street_text() -> void:
	const HUD := preload("res://src/ui/hud.gd")
	Game.nodes["_text_test"] = {"name": "Test Lane", "load": "Nobody followed you.", "fail": ["One.", "Two."]}
	Game._show_loading("_text_test")
	var name_lbl: Label = Game._loading.get_node("ColorRect/Label")
	var line_lbl: Label = Game._loading.get_node("ColorRect/Line")
	check(name_lbl.text == "Walking to Test Lane…" and line_lbl.text == "Nobody followed you.",
		"the loading card shows the street's load line under its name: %s / %s" % [name_lbl.text, line_lbl.text])
	var title_only := Game._show_loading("main_street")
	check(line_lbl.text == "" and title_only >= 2.0, "even a street name alone gets two seconds")
	check(Game.loading_seconds("One two three four five six seven eight nine.", 0.0) >= 4.0,
		"a longer caption with no recording gets time for its words")
	check(Game.loading_seconds("Short.", 5.0) > 5.0, "a long recording holds the card past the last word")
	Game.hide_loading()
	var seen := {}
	for i in 40:
		seen[HUD.fail_line("_text_test")] = true
	check(seen.keys().size() == 2 and seen.has("One.") and seen.has("Two."), "a street's fail lines replace the generic pool: %s" % [seen.keys()])
	seen = {}
	for i in 40:
		seen[HUD.fail_line("main_street")] = true
	check(seen.keys().all(func(l: String) -> bool: return HUD.FAIL_LINES.has(l)), "a street without fail lines draws from the generic pool")
	Game.nodes["_text_test"]["fail"] = {"wet": ["Damp."], "shot": ["Bang."]}
	check(HUD.fail_line("_text_test", &"shot") == "Bang." and HUD.fail_line("_text_test") == "Damp."
		and HUD.fail_line("_text_test", &"lost") == "", "fail lines keyed by cause: each cause draws its own, none for a cause without lines")
	Game.nodes.erase("_text_test")
	check(is_equal_approx(AudioServer.get_bus_volume_linear(0), 0.8), "master volume is 80%")
	var missing := []
	for id in Game.nodes:
		for card in ["load", "outro"]:
			if Game.nodes[id].has(card) and not ResourceLoader.exists("res://assets/audio/narration/%s_%s.ogg" % [id, card]):
				missing.append([id, card])
	check(missing.is_empty(), "all story cards have a voice clip, missing %s" % [missing])
	check(Game.settings["narration"], "card narration is on by default")
	var spoken := Game._show_loading("atomic_avenue")
	check(Game._narrator.playing and Game._narrator.stream.resource_path.ends_with("atomic_avenue_load.ogg"),
		"optional narration plays the matching loading line")
	check(spoken >= Game._narrator.stream.get_length() + 0.25, "the loading card covers the slower voice and its tail")
	Game.hide_loading()
	Game.narrate("atomic_avenue", "outro")
	check(Game._narrator.stream.resource_path.ends_with("atomic_avenue_outro.ogg"), "the outro uses its own clip")
	Game.settings["narration"] = false
	var silent := Game._show_loading("atomic_avenue")
	check(not Game._narrator.playing and is_equal_approx(silent, spoken), "muting narration preserves reading time")
	Game.settings["narration"] = true
	Game.resuming = true
	var resumed := Game._show_loading("atomic_avenue")
	check(not Game._narrator.playing and is_equal_approx(resumed, spoken), "checkpoint loads keep the card but skip the voice")
	Game.resuming = false
	Game.deathmatch = true
	var duel := Game._show_loading("atomic_avenue")
	check(not Game._narrator.playing and is_equal_approx(duel, Game.loading_seconds(Game.duel_match.caption(), 0.0)),
		"deathmatch times its own instruction without the campaign voice")
	Game.deathmatch = false
	Game.hide_loading()


## Main Street with extra level fields, loaded as its own street; the walker stays where the test puts him.
func _street_with(extra: Dictionary) -> Level:
	if is_instance_valid(level):   # a second street would also act on the keys a test presses
		level.queue_free()
		await _frames(2)
	var d: Dictionary = Game.level_data("main_street")
	d.merge(extra, true)
	var path := OS.get_temp_dir().path_join("dgw_street_%d.json" % OS.get_process_id())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(d))
	f.close()
	Game.nodes["_street_test"] = {"name": "Street Test", "file": path}
	Game.current_level = "_street_test"
	var lv: Level = load("res://src/level/level.tscn").instantiate()
	add_child(lv)
	lv.player.set_physics_process(false)
	await _frames(3)
	return lv


## A hit that soaks him fails the attempt for its cause; plain rain stays "wet".
func _test_fail_cause() -> void:
	var lv := await _street_with({})
	var p: Player = lv.player
	_unhook_defeat(p)
	p.wet = Tun.f("wet_max") - 1.0
	p.soak(5.0, &"shot")
	p._physics_process(1.0 / 60.0)
	check(p.state == Player.State.DEFEATED and p.fail_cause == &"shot", "a jet that soaks him fails as SHOT: %s" % p.fail_cause)
	await _drop_street(lv)
	lv = await _street_with({})
	p = lv.player
	_unhook_defeat(p)
	p.wet = Tun.f("wet_max") + 1.0
	p._physics_process(1.0 / 60.0)
	check(p.fail_cause == &"wet", "soaked by the weather fails as YOU GOT WET: %s" % p.fail_cause)
	await _drop_street(lv)


func _key(k: Key, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = k
	ev.physical_keycode = k
	ev.pressed = down
	Input.parse_input_event(ev)


## After he gives up he trudges off for about 5 s; any press after a moment's grace skips to the
## fail card, which reports how far he got. The press that skips (even R) does nothing else.
func _test_walk_off() -> void:
	Game.autopilot = false   # under --autopilot a defeat quits
	var lv := await _street_with({})
	var p: Player = lv.player
	p.position.x = lv.end_x * 0.5
	p.wet = Tun.f("wet_max") + 1.0
	p._physics_process(1.0 / 60.0)
	var made := lv.progress()
	p.position.x -= 3.0   # the trudge back
	_key(KEY_R, true)
	await _idle_frames(2)
	_key(KEY_R, false)
	await _idle_frames(2)
	check(lv.hud._overlay == null and not Game._building, "a key down as he gives up neither skips the walk-off nor restarts")
	await _seconds(0.5)
	_key(KEY_R, true)
	await _idle_frames(3)
	_key(KEY_R, false)
	await _idle_frames(3)
	check(lv.hud._overlay != null and not Game._building, "R during the walk-off skips to the fail card without restarting")
	var made_txt := "Made it %d%% of the way" % int(made * 100.0)
	check(labels_of(lv.hud._overlay).any(func(l: String) -> bool: return l.begins_with(made_txt)),
		"the card says how far he got before trudging back: %s" % made_txt)
	await _drop_street(lv)

	lv = await _street_with({})
	p = lv.player
	p.wet = Tun.f("wet_max") + 1.0
	p._physics_process(1.0 / 60.0)
	await _seconds(0.5)
	_key(KEY_ENTER, true)
	await _idle_frames(3)
	_key(KEY_ENTER, false)
	await _idle_frames(3)
	check(lv.hud._overlay != null and not Game._building, "Enter skips to the card and doesn't press its focused button")
	await _drop_street(lv)

	lv = await _street_with({})
	p = lv.player
	p.wet = Tun.f("wet_max") + 1.0
	p._physics_process(1.0 / 60.0)
	var took := 0.0
	while lv.hud._overlay == null and took < 9.0:
		await get_tree().process_frame
		took += get_process_delta_time()
	check(took > 4.5 and took < 5.5, "left alone, the walk-off lasts about 5 s (%.1f s)" % took)
	await _drop_street(lv)
	Game.autopilot = true


func labels_of(n: Node, out: Array = []) -> Array:
	if n is Label:
		out.append((n as Label).text)
	for c in n.get_children():
		labels_of(c, out)
	return out


## A man to shoot at (or stand under), on the back lane at x, facing the walker. With `canopy` he
## holds his umbrella open and brought down at the walker as when he fires; `over` holds it upright
## overhead instead.
func _npc(x: float, canopy := false, over := false) -> NpcBody:
	var npc := NpcBody.new()
	npc.level = level
	level.add_child(npc)
	npc.position = Vector3(x, level.ground_y(x), 1.25)
	npc.rotation.y = PI if x > level.player.position.x else 0.0
	var aim := 0.0 if over or not canopy else WaterJet.AIM_TILT
	npc.visual.call("set_umbrella_pose", 1.0 if over else (WaterJet.AIM_RAISE if canopy else 0.0), aim, 0.0)
	npc.visual.call("set_umbrella_open", 1.0 if canopy or over else 0.0)
	npc.umbrella.set_state(1.0 if canopy or over else 0.0, Game.umbrella_radius(0), 0.0)
	for i in 3:
		await get_tree().process_frame
	await _frames(2)
	return npc


## One shot from the walker, umbrella furled and its shaft raised and aimed level-ish toward `side`
## (full tilt); returns the burst once it has landed.
func _fire(side := 1.0) -> DropletBurst:
	var p: Player = level.player
	var g: WaterGun = p.gun
	if p.open <= 0.0:
		p.aim = 1.0
		p.tilt = side * Tun.f("umbrella_max_tilt")
		for i in 3:
			await get_tree().process_frame   # the pose and the shaft follow
	g.shots = g.capacity()
	g.recoil = 0.0   # the walker's physics (which lets it settle) is off in these tests
	for i in 2:
		await get_tree().process_frame
	var b := g.fire()
	await b.done
	await get_tree().process_frame   # out of the burst's physics step before the test moves on
	return b


## `n` shots at a man, his wetness reset after each: [droplets his canopy stopped, droplets that
## reached him, mean wetness a shot]. Averaged, because one stray droplet on the head is a third of a hit.
func _shots_at(man: NpcBody, n: int) -> Array:
	var out := [0, 0, 0.0]
	for i in n:
		var b := await _fire()
		out[0] += b.stopped_by(man)
		out[1] += b.landed_on(man)
		out[2] += man.wet / n
		man.wet = 0.0
	return out


func _pad_axis(axis: JoyAxis, v: float, device := 0) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.device = device
	ev.axis = axis
	ev.axis_value = v
	Input.parse_input_event(ev)


## The umbrella trigger ignores the last bit of travel at each end, and opens partway in between.
func _test_trigger_ends() -> void:
	var lv := await _street_with({})
	var p: Player = lv.player
	_unhook_defeat(p)
	var covered_x := -1.0
	var open_x := -1.0
	for lot in lv.data["lots"]:
		if lot["cover"] == "awning" and not lot.has("tears") and lot["w"] >= 8 and covered_x < 0:
			covered_x = lot["x"] + 1.0
		if lot["cover"] == "none" and lot["w"] >= 4 and open_x < 0:
			open_x = lot["x"] + lot["w"] * 0.5
	Game.autopilot = false
	p.set_physics_process(true)
	Input.action_press(&"stop")
	_pad_axis(JOY_AXIS_TRIGGER_RIGHT, 0.10)
	p.position.x = covered_x
	p._prev_x = covered_x
	p.stamina = 40.0
	await _frames(60)
	check(p.open == 0.0 and p.stamina > 50.0, "a finger resting on RT leaves the umbrella shut and stamina recovering (open %.3f, stamina 40 -> %.1f)" % [p.open, p.stamina])
	_pad_axis(JOY_AXIS_TRIGGER_RIGHT, 0.5)
	await _frames(90)
	check(p.open > 0.3 and p.open < 0.7, "a half-pulled RT half-opens it: %.2f" % p.open)
	_pad_axis(JOY_AXIS_TRIGGER_RIGHT, 0.96)
	p.position.x = open_x
	p._prev_x = open_x
	await _frames(90)
	var wet_was := p.wet
	await _frames(60)
	check(p.open == 1.0 and p.wet == wet_was, "RT not quite bottomed out opens it fully, dry in the open (open %.3f, wet +%.2f)" % [p.open, p.wet - wet_was])
	_pad_axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	Input.action_release(&"stop")
	Game.autopilot = true
	await _drop_street(lv)


## Headless can't capture the mouse, so these set Inputs.mouse_tilt as sideways mouse motion would.
func _test_tilt_hand_off() -> void:
	Game.autopilot = false
	Input.action_press(&"stop")
	Input.action_press(&"umbrella")
	var lv := await _street_with({})
	var p: Player = lv.player
	_unhook_defeat(p)
	p.set_physics_process(true)
	Inputs.mouse_tilt = 0.5
	await _frames(90)
	check(p.tilt > 0.3, "the mouse tilts the open umbrella: %.2f rad" % p.tilt)
	_pad_axis(JOY_AXIS_RIGHT_X, 0.8)
	await _frames(10)
	_pad_axis(JOY_AXIS_RIGHT_X, 0.0)
	await _frames(90)
	check(absf(p.tilt) < 0.05, "once a stick has tilted it, the sticks at rest hold it upright: %.2f rad" % p.tilt)
	Inputs.mouse_tilt = -1.0
	await _drop_street(lv)
	lv = await _street_with({})
	p = lv.player
	_unhook_defeat(p)
	p.set_physics_process(true)
	await _frames(90)
	check(p.open == 1.0 and absf(p.tilt) < 0.05, "a restarted street starts with the umbrella upright: %.2f rad" % p.tilt)
	Inputs.mouse_tilt = 0.5
	await _frames(90)
	check(p.tilt > 0.3, "... and the mouse tilts it again: %.2f rad" % p.tilt)
	Input.action_release(&"umbrella")
	Input.action_release(&"stop")
	Game.autopilot = true
	await _drop_street(lv)


func _touch(lv: Level, at: Vector2, down: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.pressed = down
	ev.position = lv.get_viewport().get_final_transform() * at
	Input.parse_input_event(ev)
	await _idle_frames(2)


## Touch controls: hints name the on-screen buttons, a finger held through a restart lets go, and
## the pause button pauses.
func _test_touch_controls() -> void:
	Game.settings["touch_controls"] = true
	Game.autopilot = false
	var lv := await _street_with({})
	var p: Player = lv.player
	_unhook_defeat(p)
	p.set_physics_process(true)
	var tc: Control = lv.hud._touch
	tc._layout()
	await _touch(lv, tc._stop_rect.get_center(), true)
	lv.hud.hint("{umbrella} — open the umbrella.   Hold {stop} to stand still.")
	check(lv.hud._hint.text == "Hold UMBRELLA — open the umbrella.   Hold STOP to stand still.",
		"on touch, hints name the on-screen buttons: '%s'" % lv.hud._hint.text)
	await _touch(lv, tc._umb_rect.get_center(), true)
	await _drop_street(lv)
	lv = await _street_with({})
	p = lv.player
	_unhook_defeat(p)
	p.set_physics_process(true)
	await _frames(90)
	check(p.open == 0.0 and p.state == Player.State.WALK, "fingers held through a restart don't hold the new street's umbrella or stop (open %.2f)" % p.open)
	tc = lv.hud._touch
	tc._layout()
	await _touch(lv, tc._pause_rect.get_center(), true)
	await _touch(lv, tc._pause_rect.get_center(), false)
	check(get_tree().paused and lv.hud._pause != null, "the touch pause button pauses")
	await _touch(lv, tc._pause_rect.get_center(), true)
	await _touch(lv, tc._pause_rect.get_center(), false)
	check(not get_tree().paused, "... and tapping it again resumes")
	Game.settings["touch_controls"] = false
	Game.autopilot = true
	Inputs._set_device(&"keyboard")
	await _drop_street(lv)


## The walker's shot: range per Long Barrel tier, two clean hits soak a man (one at Pressure tier 3),
## a man's canopy stops it, and his canopy never keeps the rain off the walker. The water refills
## slowly by itself and fast stopped under a stream, and the shot is locked before the sixth street.
func _test_umbrella_shot() -> void:
	level = await _street_with({})
	var p: Player = level.player
	_unhook_defeat(p)
	check(not p.gun.armed and Game.street_number("main_street") == 1, "the test street isn't armed: %s" % p.gun.armed)
	var shots_was := p.gun.shots
	p.gun.step(0.5, true)
	check(p.gun.shots == shots_was and p.gun.recoil == 0.0, "unarmed, the fire button does nothing")
	check(Game.street_number("viaduct_road") == 5 and Game.street_number("atomic_avenue") == 5
		and Game.street_number("the_bypass") == 6 and Game.street_number("rocket_row") == 6,
		"streets are numbered from Main Street: the level-5 and level-6 streets on both paths")
	check(not Game.armed("viaduct_road") and not Game.armed("atomic_avenue") and Game.armed("the_bypass") and Game.armed("rocket_row"),
		"the shot is locked before level 6 and armed from it")
	p.gun.armed = true
	var x0 := 162.6
	await _place(x0, 0.0)
	await _fire()   # raises the furled shaft, so the muzzle below is where it fires from
	var upg_was: Dictionary = Game.run.upgrades.duplicate()
	var direct := Tun.f("gun_hit")
	for tier in 4:
		Game.run.upgrades[&"barrel"] = tier
		var reach := Game.gun_range()
		var mx := p.gun.muzzle().x
		var near := await _npc(mx + reach - 1.0)
		var near_landed := (await _fire()).landed_on(near)
		var near_wet := near.wet
		near.queue_free()
		var far := await _npc(mx + reach + 0.6)
		var far_landed := (await _fire()).landed_on(far)
		check(near_wet >= direct * 0.95 and far.wet == 0.0 and far_landed == 0,
			"Long Barrel tier %d: a man %.1f m off takes a full hit (%.1f, %d droplets), one %.1f m off stays dry" % [tier, reach - 1.0, near_wet, near_landed, reach + 0.6])
		far.queue_free()
	Game.run.upgrades[&"barrel"] = 0
	var man := await _npc(p.gun.muzzle().x + 3.0)
	await _fire()
	var one := man.wet
	await _fire()
	await _frames(2)
	check(one >= direct * 0.95 and one < man.wet_max() and man.wet >= man.wet_max() and not man.wettable(),
		"two direct hits soak a man: %.1f after one, %.1f of %.0f after two" % [one, man.wet, man.wet_max()])
	check(man.get_parent() == level and man._dropped_umbrella, "soaked, he drops his umbrella and walks off on his own")
	var at := man.position.x
	await get_tree().create_timer(2.5).timeout
	check(is_instance_valid(man) and man.position.x < at - 0.3 and man.global_basis.x.x < 0.0,
		"... turning round to trudge off the left (%.2f m so far)" % (at - man.position.x if is_instance_valid(man) else 0.0))
	if is_instance_valid(man):
		man.queue_free()
	Game.run.upgrades[&"pressure"] = 3
	man = await _npc(p.gun.muzzle().x + 3.0)
	await _fire()
	check(man.wet >= man.wet_max(), "Pressure tier 3: one direct hit soaks him (%.1f)" % man.wet)
	man.queue_free()
	Game.run.upgrades[&"pressure"] = 0
	man = await _npc(p.gun.muzzle().x + 3.0, true)
	var shield := await _shots_at(man, 3)
	check(shield[2] < direct * 0.35 and shield[0] > shield[1] * 8,
		"his canopy, brought down at the walker, stops the shot: %d droplets stopped, %d through, wet %.1f a shot" % shield)
	man.queue_free()
	man = await _npc(x0 + 2.5)
	await _fire(-1.0)
	check(man.wet == 0.0, "aimed behind, a man ahead stays dry")
	man.queue_free()
	man = await _npc(p.gun.muzzle().x - 3.0)
	await _fire(-1.0)
	check(man.wet >= direct * 0.95, "aimed behind, it soaks a man behind (%.1f)" % man.wet)
	man.queue_free()
	Game.run.upgrades = upg_was

	# Rain: a man under an open umbrella right over the walker keeps none of it off him.
	var rx := 43.5   # an open lot in the rain
	var bare := await _place(rx, 0.0)
	man = await _npc(rx, false, true)
	man.position.z = p.position.z
	await _frames(3)
	var head := p.sample_world(WetBody.SAMPLES[0][0])
	var q := PhysicsRayQueryParameters3D.create(head, head + Vector3.UP * 3.0, Umbrella.NPC_UMBRELLA_LAYER)
	var over := not p.get_world_3d().direct_space_state.intersect_ray(q).is_empty()
	var under := await _place(rx, 0.0)
	check(over and bare > 0.95 and absf(under - bare) < 0.001,
		"a man's open canopy over the walker's head (%s) keeps no rain off him: exposure %.2f, %.2f without it" % [over, under, bare])
	man.queue_free()

	# Refill: one a second stopped under a stream with the umbrella open; about one per 12.5 s with the
	# open canopy out in the rain; none furled or under cover.
	var gx: float = level.gutters[0]
	await _place(gx, 1.0)
	p.state = Player.State.STOPPED
	p._gutter_exposure()
	var stream := p.gun.refill_rate()
	p.state = Player.State.WALK
	await _place(rx, 1.0)
	var rain := p.gun.refill_rate()
	await _place(rx, 0.0)
	var furled := p.gun.refill_rate()
	var cx := -1.0
	for lot in level.data["lots"]:
		if lot["cover"] == "awning" and not lot.has("tears") and lot["w"] >= 4 and cx < 0.0:
			cx = lot["x"] + lot["w"] * 0.5
	await _place(cx, 1.0)
	var covered := p.gun.refill_rate()
	p.gun.shots = 0.0
	await _place(rx, 1.0)
	p.gun.step(12.5, false)
	check(absf(stream - 1.0) < 0.01 and absf(rain - 0.08) < 0.005 and furled == 0.0 and covered == 0.0
		and absf(p.gun.shots - 1.0) < 0.01,
		"refill: %.2f a second under a stream, %.2f open in the rain (one shot in 12.5 s), %.2f furled, %.2f under an awning" % [stream, rain, furled, covered])
	await _drop_street(level)

	var r := Run.new("left", Game.start_node)
	var run_was := Game.run
	Game.run = r
	r.completed = [Game.start_node, "canal_row", "mill_road", "kiln_street"]
	check(not Game.upgrade_offered(&"barrel") and not Game.upgrade_offered(&"pressure") and Game.upgrade_offered(&"sturdy"),
		"the shop holds back Long Barrel and Pressure until a level-5 street is walked")
	var was_unlocked := Game.gun_unlocked
	Game.gun_unlocked = false
	Game.finish_level("kiln_street", 0.0, 10.0, 10.0)
	check(not Game.gun_unlocked, "no deathmatch until a level-5 street is walked")
	Game.finish_level("viaduct_road", 0.0, 10.0, 10.0)
	check(Game.gun_unlocked, "... which unlocks it")
	Game.gun_unlocked = was_unlocked
	r.completed.append("viaduct_road")
	check(Game.upgrade_offered(&"barrel") and Game.upgrade_offered(&"pressure"), "... and offers them once it is")
	Game.run = run_was


## The level quits the game on defeat under --autopilot; tests that defeat him keep it running.
func _unhook_defeat(p: Player) -> void:
	for c in p.defeated.get_connections():
		p.defeated.disconnect(c["callable"])


func _drop_street(lv: Level) -> void:
	lv.queue_free()
	await _frames(2)
	DirAccess.remove_absolute(Game.nodes["_street_test"]["file"])
	Game.nodes.erase("_street_test")
	Game.current_level = "main_street"
	Game.checkpoint = {}


func _test_street_hints() -> void:
	var cp: float = level.checkpoints[0]
	var hints := {"hints": [{"x": cp + 6.0, "text": "Second.", "dur": 3.0}, {"x": cp - 6.0, "text": "First.", "dur": 3.0}]}
	var lv := await _street_with(hints)
	var p: Player = lv.player
	p.position.x = cp - 5.5
	await _idle_frames(2)
	check(lv.hud._hint_template == "First.", "a hint shows when the walker passes its x: '%s'" % lv.hud._hint_template)
	lv.hud._hint_template = ""
	p.position.x = cp - 8.0
	await _idle_frames(2)
	p.position.x = cp - 5.0
	await _idle_frames(2)
	check(lv.hud._hint_template != "First.", "walking back over a hint doesn't show it again")
	p.position.x = cp + 6.5
	await _idle_frames(2)
	check(lv.hud._hint_template == "Second.", "the next hint shows at its own x")
	await _drop_street(lv)

	Game.debug_resume_cp = 0
	lv = await _street_with(hints)
	Game.debug_resume_cp = -1
	p = lv.player
	check(is_equal_approx(p.position.x, cp) and lv.hud._hint_template != "First.",
		"resuming from a checkpoint past a hint doesn't show it")
	p.position.x = cp + 6.5
	await _idle_frames(2)
	check(lv.hud._hint_template == "Second.", "... and the hints after the checkpoint still show")
	await _drop_street(lv)


## Hints and the first-play tutorial run on play time: a pause holds them, and a hint on screen
## when you pause is back with its time left when you resume.
func _test_pause_holds_hints() -> void:
	var lv := await _street_with({})
	var hud: Node = lv.hud
	hud._show_tutorial()
	hud._toggle_pause()
	await _seconds(1.5)
	check(hud._hint_template == "", "a tutorial line due while paused doesn't show behind the pause panel")
	hud._toggle_pause()
	await _seconds(1.2)
	check(hud._hint_template.begins_with("Rain soaks you") and hud._hint_box.is_visible_in_tree(),
		"... it shows once play resumes: '%s'" % hud._hint_template)
	hud.hint("Held.", 2.0)
	await _idle_frames(3)
	hud._toggle_pause()
	check(not hud._hint_box.is_visible_in_tree(), "a hint on screen hides behind the pause panel")
	await _seconds(2.5)
	hud._toggle_pause()
	check(hud._hint_template == "Held." and hud._hint_box.is_visible_in_tree() and hud._hint_t > 2.8,
		"... and is back with its time left on resume (%.2f s)" % hud._hint_t)
	await _seconds(3.5)
	check(hud._hint_box.modulate.a == 0.0, "... then fades out, nothing stuck on screen (alpha %.2f)" % hud._hint_box.modulate.a)
	await _drop_street(lv)


## While a street builds behind the loading card, nothing pauses and no menu action fires.
func _test_no_pause_while_building() -> void:
	var lv := await _street_with({})
	Game._building = true
	Input.action_press(&"pause")
	await _idle_frames(2)
	Input.action_release(&"pause")
	await _idle_frames(1)
	check(lv.hud._pause == null, "the pause key does nothing behind the loading card")
	var scene := get_tree().current_scene
	Game.goto_map()
	Game.goto_menu()
	await _idle_frames(2)
	check(get_tree().current_scene == scene, "City map and Main menu do nothing while a street builds")
	Game._building = false
	await _drop_street(lv)


func _use_pad_zero() -> void:
	var press := InputEventJoypadButton.new()
	press.device = 0
	press.button_index = JOY_BUTTON_X
	press.pressed = true
	Input.parse_input_event(press)
	await _idle_frames(2)
	press = press.duplicate()
	press.pressed = false
	Input.parse_input_event(press)
	await _idle_frames(2)


## Losing the window, or unplugging the pad in use, pauses play; not once he has given up.
func _test_pause_when_away() -> void:
	var lv := await _street_with({})
	var hud: Node = lv.hud
	check(not hud.pause_when_away, "headless runs never pause for focus")
	hud.pause_when_away = true
	hud.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	await _idle_frames(2)
	check(get_tree().paused and hud._pause != null, "the window losing focus opens the pause panel")
	hud._toggle_pause()
	var dev_was: StringName = Inputs.last_device
	await _use_pad_zero()
	Input.joy_connection_changed.emit(1, false)
	await _idle_frames(2)
	check(not get_tree().paused, "unplugging a pad nobody is using doesn't pause")
	# The synthetic disconnect leaves no physical pads in a headless run. Use pad 0 again
	# so the next case actually tests losing the active device.
	await _use_pad_zero()
	Input.joy_connection_changed.emit(0, false)
	await _idle_frames(2)
	check(get_tree().paused and hud._pause != null, "unplugging the pad in use opens the pause panel")
	hud._toggle_pause()
	Inputs._set_device(dev_was)
	lv.player.state = Player.State.DEFEATED
	hud.propagate_notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	await _idle_frames(2)
	check(not get_tree().paused, "losing focus after he gives up doesn't pause")
	await _drop_street(lv)


## Runs `secs` of play with the walker at `walk_speed` (0 = holding stop); returns the closest the follower came.
func _walk(lv: Level, secs: float, walk_speed: float) -> float:
	var p: Player = lv.player
	var fol: Node3D = lv.get_node("Follower")
	p.state = Player.State.STOPPED if walk_speed == 0.0 else Player.State.WALK
	p.speed = walk_speed
	var closest := INF
	var t := 0.0
	while t < secs:
		await get_tree().process_frame
		t += get_process_delta_time()
		if fol.visible:
			closest = minf(closest, p.position.x - fol.position.x)
	return closest


## His back is in shot, but a metre behind him isn't.
func _hugs_left_edge(lv: Level, fol: Node3D) -> bool:
	var back := lv.camera.unproject_position(fol.global_position + Vector3(-0.3, 1.0, 0)).x
	var behind := lv.camera.unproject_position(fol.global_position + Vector3(-1.0, 1.0, 0)).x
	return back > 0.0 and behind < 0.0


func _test_follower() -> void:
	var window_was := get_window().size
	get_window().size = Vector2i(1920, 1080)   # headless defaults to a square window
	var lv := await _street_with({"follower": {"appear": [{"x": 20.0, "hold": 12.0}]},
		"figures": [{"x": 5.0}, {"x": 9.0, "facing": "away"}]})
	var p: Player = lv.player
	var fol: Node3D = lv.get_node("Follower")
	var figs: Array = lv.get_children().filter(func(c: Node) -> bool: return c.get("_figures") != null)[0]._figures
	var faces: Array = figs.map(func(fg: Array) -> Vector3: return (fg[0] as Node3D).global_basis.x.snappedf(0.01))
	check(faces == [Vector3(1, 0, 0), Vector3(0, 0, -1)], "figures face up the street, or with facing away toward the building: %s" % [faces])
	check(not fol.visible, "the follower is nowhere until the walker reaches his first appearance")
	p.position.x = 19.0
	var closest := await _walk(lv, 5.0, 1.3)
	check(fol.visible, "he walks in once the walker passes the appearance x")
	check(_hugs_left_edge(lv, fol), "he holds just inside the left edge of a 16:9 frame (%.1f m behind the walker)" % (p.position.x - fol.position.x))
	get_window().size = Vector2i(2520, 1080)
	closest = minf(closest, await _walk(lv, 4.0, 1.3))
	check(_hugs_left_edge(lv, fol), "... and of a 21:9 frame (%.1f m behind the walker)" % (p.position.x - fol.position.x))
	get_window().size = Vector2i(1920, 1080)
	closest = minf(closest, await _walk(lv, 2.0, 1.3))
	closest = minf(closest, await _walk(lv, 0.35, 0.0))
	check(fol.get("speed") > 0.5, "when the walker stops, he keeps walking a moment (%.2f m/s)" % fol.get("speed"))
	closest = minf(closest, await _walk(lv, 1.0, 0.0))
	check(fol.get("speed") < 0.05, "... then stops too (%.2f m/s)" % fol.get("speed"))
	closest = minf(closest, await _walk(lv, 1.5, 2.0))
	check(fol.get("speed") > 1.7, "when the walker hurries, he hurries (%.2f m/s)" % fol.get("speed"))
	closest = minf(closest, await _walk(lv, 12.0, 1.3))
	check(not fol.visible, "after his hold he drops back out of the frame")
	check(closest >= 2.95, "he never comes closer than 3 m (closest %.2f m)" % closest)
	await _drop_street(lv)

	Game.debug_resume_cp = 0
	lv = await _street_with({"follower": {"appear": [{"x": 20.0, "hold": 8.0}]}})
	Game.debug_resume_cp = -1
	await _walk(lv, 1.0, 1.3)
	check(not lv.get_node("Follower").visible, "resuming past an appearance doesn't replay it")
	await _drop_street(lv)

	# Main Street: an open lot at 63.5-68.5, then awnings to 80.5.
	var wide_was: int = Game.run.upgrades[&"wide"]
	Game.run.upgrades[&"wide"] = 3
	lv = await _street_with({"follower": {"appear": [{"x": 64.0, "hold": 30.0}]}})
	p = lv.player
	fol = lv.get_node("Follower")
	p.position.x = 63.5
	await _walk(lv, 6.2, 1.3)
	var umb: Umbrella = fol.get("_umbrella")
	check(umb.current_radius() > Tun.f("umbrella_radius") - 0.05 and umb.current_radius() < Game.umbrella_radius() - 0.1,
		"in the rain (x %.1f) he opens a starter-size umbrella, whatever the walker bought (rim %.2f m)" % [fol.position.x, umb.current_radius()])
	var holder := umb.get_parent().get_parent() as BoneAttachment3D
	check(holder != null and holder.bone_name == &"LeftHand", "... held in his left hand (%s)" % (holder.bone_name if holder else "no bone"))
	await _walk(lv, 7.0, 1.3)
	check(umb.current_radius() < 0.2, "under the awnings (x %.1f) he furls it again (rim %.2f m)" % [fol.position.x, umb.current_radius()])
	await _drop_street(lv)
	Game.run.upgrades[&"wide"] = wide_was
	get_window().size = window_was


## A defeated walker trudges back toward the follower, who stays where he stopped.
func _test_follower_walker_defeated() -> void:
	var window_was := get_window().size
	get_window().size = Vector2i(1920, 1080)
	var lv := await _street_with({"follower": {"appear": [{"x": 20.0, "hold": 12.0}]}})
	var p: Player = lv.player
	var fol: Node3D = lv.get_node("Follower")
	_unhook_defeat(p)
	p.position.x = 19.0
	await _walk(lv, 3.5, 1.3)
	p.fail(&"wet")
	p.set_physics_process(true)   # _street_with holds him still; let him trudge off
	await get_tree().create_timer(1.5).timeout
	var x0 := fol.position.x
	var moved := 0.0
	var nearest := INF
	var t := 0.0
	while t < 4.0:
		await get_tree().process_frame
		t += get_process_delta_time()
		moved = maxf(moved, absf(fol.position.x - x0))
		nearest = minf(nearest, p.position.x - fol.position.x)
	check(fol.visible and fol.get("speed") < 0.05 and nearest < 2.5 and moved < 0.01,
		"the defeated walker trudges back to %.1f m from him: he stands where he stopped (moved %.2f m)" % [nearest, moved])
	await _drop_street(lv)
	get_window().size = window_was


## Keeps the walker `gap` m behind the courier (0 = holding stop where he is) for `secs` of play, with
## the umbrella at `open` and `tilt`. Returns the seconds until `until` held, or -1.
func _tail(lv: Level, secs: float, gap: float, open := 0.0, tilt := 0.0, until := Callable()) -> float:
	var p: Player = lv.player
	var c: Node3D = lv.courier
	p.state = Player.State.STOPPED if gap == 0.0 else Player.State.WALK
	var t := 0.0
	while t < secs:
		if p.state == Player.State.WALK or p.state == Player.State.STOPPED:
			if gap > 0.0:
				p.position.x = c.position.x - gap
			p.open = open
			p.tilt = tilt
		await get_tree().process_frame
		t += get_process_delta_time()
		if until.is_valid() and until.call():
			return t
	return -1.0


const COURIER := {"courier": {"appear_x": 30.0, "door_x": 200.0, "stops": [{"x": 120.0, "dur": 2.0}, {"x": 70.0, "dur": 3.0}]}}


## Courier on Main Street: he steps out, glances when the walker is close, and ends the attempt as
## LOST, MADE or SHOT.
func _test_raincoat_figure() -> void:
	for facing: int in [1, -1]:
		var fig := RaincoatFigure.new()
		fig.facing = facing
		fig.pose = RaincoatFigure.Pose.WALK
		add_child(fig)
		await _idle_frames(3)
		var skel := fig.model.find_child("GeneralSkeleton", true, false) as Skeleton3D
		check(RaincoatFigure.PARTS.all(func(n: String) -> bool: return skel.find_child(n, false, false) is MeshInstance3D),
			"facing %d: the slicker's skirt, hood and buttons are skinned to his skeleton" % facing)
		var x0 := fig.position.x
		await get_tree().create_timer(1.0).timeout
		var moved := (fig.position.x - x0) * facing
		check(moved > 0.9 * fig.walk_speed and moved < 1.3 * fig.walk_speed, "facing %d: walking, he moves his way at walk_speed (%.2f m in 1 s)" % [facing, moved])
		check(fig.umbrella.global_position.z > fig.global_position.z + 0.1, "facing %d: carried in the camera-side hand (z %+.2f)" % [facing, fig.umbrella.global_position.z - fig.global_position.z])
		check(fig.umbrella.open == 0.0 and fig.umbrella._body.collision_layer == 0, "facing %d: furled, and no collider for the rain to hit" % facing)
		fig.queue_free()
	await _idle_frames(1)


func _test_courier() -> void:
	var lv := await _street_with(COURIER)
	var p: Player = lv.player
	var c: Node3D = lv.courier
	var max_tilt := Tun.f("umbrella_max_tilt")
	check(c != null and c.phase == c.Phase.WAIT and is_equal_approx(c.position.x, 30.0) and is_equal_approx(c.door_x, 200.0)
		and c.stops == [[70.0, 3.0], [120.0, 2.0]], "the courier field: he waits in his doorway at appear_x, stops sorted: %s" % [c.stops if c else null])
	p.position.x = 21.0
	await _tail(lv, 0.2, 0.0)
	check(c.phase == c.Phase.WAIT, "he stays in the doorway while the walker is far off")
	p.position.x = 23.0
	await _tail(lv, 3.5, 7.0)
	check(c.phase == c.Phase.WALK and is_equal_approx(c.position.z, c.LANE_Z) and lv._seen.has("courier"),
		"once the walker is near he steps out onto his lane, with the hint (phase %d)" % c.phase)
	var x0: float = c.position.x
	await _tail(lv, 2.0, 7.0)
	check(absf((c.position.x - x0) / 2.0 - c.PACE) < 0.05 and not c.glancing(), "he walks at %.2f m/s and doesn't glance at a walker 7 m back" % ((c.position.x - x0) / 2.0))

	# Glances: within GLANCE_DIST with his face showing, suspicion goes up when the turn completes.
	var began := await _tail(lv, 6.0, 3.5, 0.0, 0.0, func() -> bool: return c.glancing())
	check(began >= 0.0 and lv._seen.has("courier_glance"), "the walker 3.5 m behind: he starts a glance, with the hint")
	var done := await _tail(lv, 3.0, 3.5, 0.0, 0.0, func() -> bool: return c.suspicion > 0)
	check(c.suspicion == 1 and absf(done - (c.SLOW_S + c.TURN_S)) < 0.1,
		"the umbrella not tilted forward: +1 suspicion as the turn completes (%.2f s in)" % done)
	check(is_equal_approx(c.glance_dist(), c.GLANCE_DIST + c.GLANCE_DIST_UNEASY), "at suspicion 1 he glances from a metre further")
	var glanced := false
	var t := 0.0
	while t < 9.0:
		await _tail(lv, 0.1, 3.5, 1.0, max_tilt)
		t += 0.1
		glanced = glanced or c._glance_checked
	check(glanced and c.suspicion == 1, "the umbrella open and tilted fully forward: his next glance gains nothing (suspicion %d)" % c.suspicion)
	var hidden := Courier.face_hidden(p)
	p.tilt = max_tilt * 0.6
	check(hidden and not Courier.face_hidden(p), "only a full forward tilt hides the face")

	# The bots: hang back, and tilt forward while he glances.
	p.position.x = c.position.x - 3.0
	var ap: Array = c.steer_bot(p, [0.0, 0.5, 0.0, false])
	check(ap[3] and ap[1] == 0.0, "the bots hold stop when they're inside his glance distance")
	c._glance_t = 0.1
	ap = c.steer_bot(p, [0.0, 0.0, 0.0, false])
	check(ap[0] == 1.0 and ap[2] == 1.0, "... and open the umbrella tilted fully forward while he glances")
	c._glance_t = -1.0

	# LOST: off the right edge of the frame for 2 s.
	_unhook_defeat(p)
	var off_t := -1.0
	t = 0.0
	while t < 20.0 and p.state != Player.State.DEFEATED:
		await get_tree().process_frame
		t += get_process_delta_time()
		p.state = Player.State.STOPPED if p.state != Player.State.DEFEATED else p.state
		if off_t < 0.0 and c.position.x - 0.3 > c.frame_right():
			off_t = t
	check(p.fail_cause == &"lost" and off_t > 0.0 and absf(t - off_t - c.LOST_S) < 0.1,
		"the walker standing still: he walks out of frame, and %.2f s later the attempt fails as LOST" % (t - off_t))
	await _drop_street(lv)

	# MADE: the walker within 1.2 m of him.
	lv = await _street_with(COURIER)
	p = lv.player
	c = lv.courier
	_unhook_defeat(p)
	p.position.x = 23.0
	await _tail(lv, 3.5, 7.0)
	await _tail(lv, 0.3, 1.6)
	check(p.state != Player.State.DEFEATED, "1.6 m behind him is close, but not too close")
	await _tail(lv, 0.3, 1.0)
	check(p.state == Player.State.DEFEATED and p.fail_cause == &"made", "1 m behind him: YOU WERE MADE (%s)" % p.fail_cause)
	await _drop_street(lv)

	# SHOT: the 4th gain.
	lv = await _street_with(COURIER)
	p = lv.player
	c = lv.courier
	_unhook_defeat(p)
	p.position.x = 23.0
	await _tail(lv, 3.5, 7.0)
	c.suspicion = 3
	await _tail(lv, 8.0, 3.5, 0.0, 0.0, func() -> bool: return c.phase == c.Phase.AIM)
	check(c.phase == c.Phase.AIM and p.state != Player.State.DEFEATED, "the 4th gain: he turns to aim")
	p.wet = 0.0
	seed(13)
	await _tail(lv, 6.0, 0.0, 0.0, 0.0, func() -> bool: return p.state == Player.State.DEFEATED)
	check(p.fail_cause == &"shot" and p.wet >= 0.8 * Tun.f("wet_max"),
		"... and fires twice, each soaking like a car's splash (wet %.1f), then the attempt fails as SHOT (%s)" % [p.wet, p.fail_cause])
	await _drop_street(lv)

	# A checkpoint resume past his doorway puts him on his way just ahead, past the stops behind it.
	Game.debug_resume_cp = 0
	lv = await _street_with(COURIER)
	Game.debug_resume_cp = -1
	c = lv.courier
	check(c.phase == c.Phase.WALK and absf(c.position.x - lv.player.position.x - c.RESUME_GAP) < 0.5 and c._next_stop == 1,
		"resuming at x %.1f: he's already walking, %.1f m ahead, with the stop behind spent" % [lv.player.position.x, c.position.x - lv.player.position.x])
	await _drop_street(lv)

	# A resume where he would already be going in at his door: he has gone in, and never shows.
	Game.debug_resume_cp = 0
	lv = await _street_with({"courier": {"appear_x": 30.0, "door_x": 72.0, "stops": []}})
	Game.debug_resume_cp = -1
	c = lv.courier
	await _frames(10)
	check(c.phase == c.Phase.INSIDE and not c.visible and not c.tailing(),
		"resuming at x %.1f, %.1f m short of his door: he has gone in (%s)" % [lv.player.position.x, 72.0 - lv.player.position.x, c.Phase.keys()[c.phase]])
	await _drop_street(lv)


## The fatal look can come while he faces a shop window: he turns the short way to the walker and is
## facing him before the glint.
func _test_courier_aim_from_window() -> void:
	var lv := await _street_with({"courier": {"appear_x": 30.0, "door_x": 200.0, "stops": [{"x": 36.0, "dur": 3.0}]}})
	var p: Player = lv.player
	var c: Node3D = lv.courier
	_unhook_defeat(p)
	p.position.x = 23.0
	await _tail(lv, 3.5, 7.0)
	c.suspicion = 3
	await _tail(lv, 10.0, 7.0, 0.0, 0.0, func() -> bool: return c.phase == c.Phase.AIM)
	var at_window: bool = c.phase == c.Phase.AIM and c.global_basis.x.z < -0.9
	var turned := 0.0
	var facing_at_glint := NAN
	var was := c.rotation.y
	var t := 0.0
	while t < 1.0:
		await get_tree().process_frame
		t += get_process_delta_time()
		turned += absf(angle_difference(was, c.rotation.y))
		was = c.rotation.y
		if is_nan(facing_at_glint) and lv.get_children().any(func(n: Node) -> bool: return n is WaterJet):
			facing_at_glint = c.global_basis.x.x
	check(at_window and turned < PI and facing_at_glint < -0.98,
		"made at a shop window: he turns %.0f degrees to the walker, and faces him as the glint starts (%.2f)" % [rad_to_deg(turned), facing_at_glint])
	await _drop_street(lv)


## The walker runs up behind him in the last metres: he hurries to keep ahead, and still goes in
## at his door (about a metre wide).
func _test_courier_door_at_a_run() -> void:
	var lv := await _street_with({"courier": {"appear_x": 30.0, "door_x": 40.0, "stops": []}})
	var p: Player = lv.player
	var c: Node3D = lv.courier
	p.position.x = 23.0
	await _tail(lv, 3.5, 7.0)
	await _tail(lv, 6.0, 7.0, 0.0, 0.0, func() -> bool: return c.position.x >= c.door_x - c.FINAL_M)
	p.speed = Tun.f("run_speed")
	var fastest := 0.0
	var in_at := NAN
	var t := 0.0
	while t < 8.0 and c.visible:
		p.position.x = c.position.x - 2.0
		await get_tree().process_frame
		t += get_process_delta_time()
		fastest = maxf(fastest, c.speed)
		if is_nan(in_at) and c.position.z < 0.3:
			in_at = c.position.x
	check(fastest > 2.5 and not c.visible and absf(in_at - c.door_x) < 0.5,
		"the walker running 2 m behind: he hurries (%.1f m/s) and goes in %.2f m from the middle of his door" % [fastest, in_at - c.door_x])
	await _drop_street(lv)


## Reaching the inn at a run with the umbrella up, the walker furls it and goes in through the doors
## (1.8 m wide), and the street is scored as he was at the door.
func _test_walker_door_at_a_run() -> void:
	Game.autopilot = false   # under --autopilot the result quits
	var lv := await _street_with({})
	var p: Player = lv.player
	_unhook_defeat(p)
	Game.last_result = {}
	var at_door := {}
	p.arrived.connect(func() -> void: at_door.merge({"time": lv.elapsed, "wet": p.wet}))
	p.position.x = lv.end_x - 0.01
	p._prev_x = p.position.x
	p.speed = Tun.f("run_speed")
	p.open = 1.0
	p.wet = 5.0
	p.set_physics_process(true)
	var in_at := NAN
	var open_in := NAN
	var t := 0.0
	while t < 12.0 and Game.last_result.is_empty():
		await get_tree().physics_frame
		t += 1.0 / Engine.physics_ticks_per_second
		if is_nan(in_at) and p.position.z < 0.3:
			in_at = p.position.x - lv.end_x
			open_in = p.open
	check(absf(in_at) < 0.45 and open_in == 0.0,
		"arriving at a run with it open, he goes in %.2f m from the middle of the door with it furled (open %.2f)" % [in_at, open_in])
	var r: Dictionary = Game.last_result
	check(not at_door.is_empty() and not r.is_empty() and r["time"] == at_door["time"]
			and is_equal_approx(r["wet"], at_door["wet"] / Tun.f("wet_max") * 100.0),
		"the street is timed and scored as he reached the door: %s, at the door %s" % [r, at_door])
	Game.autopilot = true
	await _drop_street(lv)


## A passer-by on the back lane steps to the wall for any man on the pavement, not only the walker:
## one standing by the shopfronts, and one on the lane just behind the walker's.
func _test_passersby_step_aside() -> void:
	var lv := await _street_with({})
	var peds: Node = lv.get_children().filter(func(c: Node) -> bool: return c.get("_figures") != null)[0]
	var back: float = peds.LANE_BACK
	var x: float = lv.camera.position.x + 6.0
	var nearest: Array[float] = []
	for z: float in [0.75, 1.25]:
		var man := NpcBody.new()
		man.level = lv
		lv.add_child(man)
		man.position = Vector3(x, lv.ground_y(x), z)
		peds._every = 100.0   # one passer-by, now
		peds._next = 0.0
		await _idle_frames(2)
		var a: Array = peds._active[-1]
		var n: Node3D = a[0]
		a[2] = back
		n.position = Vector3(x + 2.6, 0.0, back)
		var near := INF
		var t := 0.0
		while t < 5.0 and n.position.x > x - 0.6:
			await get_tree().process_frame
			t += get_process_delta_time()
			var d := n.global_position - man.global_position
			near = minf(near, Vector2(d.x, d.z).length())
		nearest.append(near)
		man.queue_free()
	check(nearest[0] >= 0.45 and nearest[1] >= 0.45,
		"a passer-by walks round a man standing by the shopfronts (%.2f m clear) and one behind the walker (%.2f m)" % nearest)
	await _drop_street(lv)


func _test_checkpoints() -> void:
	var cps: Array = level.checkpoints
	check(cps.size() == 3 and cps[0] < cps[1] and cps[1] < cps[2], "main_street has three ascending checkpoints: %s" % [cps])
	var p: Player = level.player
	Game.checkpoint = {}
	p.wet = 12.5
	p.stamina = 61.0
	level.elapsed = 33.0
	p.stats["puddles"] = 3
	var x1: float = cps[0]
	p.position = Vector3(x1 + 0.2, level.ground_y(x1), Tun.f("player_z"))
	level._check_checkpoints()
	var cp: Dictionary = Game.checkpoint
	check(cp.get("id", "") == "main_street" and cp.get("index", -1) == 0 and is_equal_approx(cp.get("x", 0.0), x1),
		"walking past checkpoint 1 stores it on Game: %s" % [cp.get("x")])
	check(is_equal_approx(cp.get("wet", -1.0), 12.5) and is_equal_approx(cp.get("stamina", -1.0), 61.0)
		and is_equal_approx(cp.get("elapsed", -1.0), 33.0), "the snapshot holds the wetness, stamina and time of that moment")
	p.wet = 40.0
	p.stamina = 5.0
	p.position.x = cps[1] - 1.0
	level._check_checkpoints()
	check(Game.checkpoint.get("index", -1) == 0 and is_equal_approx(Game.checkpoint.get("wet", -1.0), 12.5),
		"later wetness doesn't overwrite a checkpoint not yet reached")
	p.position.x = cps[1] + 0.2
	level._check_checkpoints()
	check(Game.checkpoint.get("index", -1) == 1 and is_equal_approx(Game.checkpoint.get("wet", -1.0), 40.0),
		"reaching checkpoint 2 replaces the snapshot")

	var x2: float = cps[1]   # a puddle lies before it, so a resume must not "step" from the start into it
	Game.checkpoint = {"id": "main_street", "index": 1, "x": x2, "wet": 12.5, "stamina": 61.0, "exhausted": false,
		"elapsed": 33.0, "stats": p.stats.duplicate(), "seen": {"gutter": true, "car": true}}
	Game.resuming = true
	level.queue_free()
	await _frames(2)
	level = load("res://src/level/level.tscn").instantiate()
	add_child(level)
	p = level.player
	check(is_equal_approx(p.position.x, x2) and level.resumed, "a resumed level puts the walker on the checkpoint (x=%.2f)" % p.position.x)
	check(is_equal_approx(p.wet, 12.5) and is_equal_approx(p.stamina, 61.0), "... with the wetness and stamina he had")
	check(is_equal_approx(level.elapsed, 33.0) and level._seen.has("gutter") and level._seen.has("car") and p.stats["puddles"] == 3,
		"... and the clock, hint memory and stats")
	check(absf(level._cam_x - (p.position.x + Tun.f("camera_lead"))) < 0.5, "... with the camera already there (no pan)")
	check(level._next_cp == 2, "... and the next checkpoint is the third one")
	await _frames(10)
	check(is_equal_approx(p.wet, 12.5) and p.stats["puddles"] == 3, "the first steps after a resume stay dry (wet %.2f, puddles %d)" % [p.wet, p.stats["puddles"]])
	check(not Game.resuming, "the resume request is spent")

	# Checkpoint restarts: wetness capped at 80%, extra relief past the second resume of a segment.
	var wmax := Tun.f("wet_max")
	var soaked := {"id": "main_street", "index": 1, "x": x2, "wet": wmax * 0.96, "stamina": 61.0, "exhausted": false,
		"elapsed": 33.0, "stats": p.stats.duplicate(), "seen": {}}
	for c in [[1, 0.8], [2, 0.8], [3, 0.75], [4, 0.7]]:
		Game.checkpoint = soaked.duplicate(true)
		Game.checkpoint["restarts"] = c[0]
		level._restore_checkpoint()
		check(is_equal_approx(p.wet, wmax * c[1]), "a 96%%-wet checkpoint on resume %d starts %d%% wet (got %.1f%%)"
			% [c[0], int(c[1] * 100.0), p.wet / wmax * 100.0])
	Game.checkpoint = soaked.duplicate(true)
	Game.checkpoint["wet"] = wmax * 0.06
	Game.checkpoint["restarts"] = 5
	level._restore_checkpoint()
	check(is_equal_approx(p.wet, 0.0), "relief never makes him less than dry (%.2f)" % p.wet)
	Game.checkpoint["wet"] = wmax * 0.3
	Game.checkpoint["restarts"] = 2
	level._restore_checkpoint()
	check(is_equal_approx(p.wet, wmax * 0.3), "a damp checkpoint resumes as it was until the third resume (%.2f)" % p.wet)
	p.position.x = float(cps[2]) + 0.2
	p.state = Player.State.WALK
	level._check_checkpoints()
	check(Game.checkpoint.get("index", -1) == 2 and not Game.checkpoint.has("restarts"),
		"reaching the next checkpoint starts its segment's restart count over")
	Game.checkpoint = {}


## The water in the umbrella's shot is part of the checkpoint; starting the street over fills it.
func _test_checkpoint_water() -> void:
	var p: Player = level.player
	var cps: Array = level.checkpoints
	p.gun.shots = 1.5
	p.state = Player.State.WALK
	level._next_cp = 1
	p.position.x = float(cps[1]) + 0.2
	level._check_checkpoints()
	p.gun.shots = 0.0
	Game.resuming = true
	level.queue_free()
	await _frames(2)
	level = load("res://src/level/level.tscn").instantiate()
	add_child(level)
	check(level.resumed and is_equal_approx(level.player.gun.shots, 1.5),
		"a checkpoint resume has the water the umbrella held at the checkpoint (%.2f of %d)" % [level.player.gun.shots, level.player.gun.capacity()])
	level.queue_free()
	await _frames(2)
	level = load("res://src/level/level.tscn").instantiate()
	add_child(level)
	check(not level.resumed and is_equal_approx(level.player.gun.shots, level.player.gun.capacity()),
		"starting the street over fills it (%.2f)" % level.player.gun.shots)
	Game.checkpoint = {}
## A side-street car on Kiln Street. A walker who eases off before the kerb is held there, standing as
## if stopped, until the car has gone by, and the wave soaks him as fully as one who walked up. One who
## runs on is hit. One already past the kerb when it comes walks on.
func _test_side_street_car() -> void:
	var cx := -1.0
	for c in Game.level_data("kiln_street")["crossings"]:
		if c.get("car", false) and cx < 0.0:
			cx = float(c["x"])
	var walking := func(_short: float) -> float: return 0.0
	var walked := await _crossing_run(cx, cx - 16.0, walking)
	var eased := await _crossing_run(cx, cx - 16.0, func(short: float) -> float: return 1.0 if short > 1.5 else 0.0)
	check(not eased["overlap"] and eased["max_x"] <= cx - CarHazard.KERB_GAP + 0.01 and eased["held"] > 0,
		"easing off just before the crossing, he stops at the kerb (%.2f m short) and the car never reaches him" % (cx - eased["max_x"]))
	check(eased["states"] == [Player.State.STOPPED] and eased["stamina_up"],
		"held there he stands as if stopped, getting his breath back: states %s" % [eased["states"]])
	check(eased["splash"] >= walked["splash"] * 0.9 and eased["splash"] >= Tun.f("wet_car_splash") * 0.8,
		"the wave soaks him as fully as a walker's (eased off %.1f, walked %.1f)" % [eased["splash"], walked["splash"]])
	check(eased["after_x"] > cx + 2.0, "once it has gone by he walks on across")
	var past := await _crossing_run(cx, cx - CarHazard.KERB_GAP + 0.3, walking)
	check(past["held"] == 0 and past["after_x"] > cx + 2.0, "a walker already past the kerb when it comes isn't held")
	for from: float in [16.0, 9.0]:
		var ran := await _crossing_run(cx, cx - from, func(_short: float) -> float: return 1.0)
		check(ran["cause"] == &"car", "running on from %.0f m back, he is hit" % from)
		check(ran["upright"] < 0.1 and ran["after_x"] < cx + 1.7 - CarHazard.BODY_HALF_W,
			"... and is left lying on his back, clear of the car's path (heels %.2f m past the kerb)" % (ran["after_x"] - cx))


## Walks Kiln Street's crossing at cx, hurrying by `hurry` of how far short of it he is.
func _crossing_run(cx: float, from: float, hurry: Callable) -> Dictionary:
	Game.current_level = "kiln_street"
	Game.debug_start_x = from
	Game.autopilot = false
	var lv: Level = load("res://src/level/level.tscn").instantiate()
	add_child(lv)
	Game.debug_start_x = -1.0
	var p: Player = lv.player
	_unhook_defeat(p)
	var car: CarHazard = lv.cars.filter(func(c: CarHazard) -> bool: return is_equal_approx(c.crossing_x, cx))[0]
	var out := {"max_x": -INF, "overlap": false, "held": 0, "states": [], "stamina_up": true}
	var stamina := -1.0
	var t := 0.0
	while t < 20.0 and p.state != Player.State.DEFEATED and not (car.state == CarHazard.S.GONE and p.position.x > cx + 2.0):
		Inputs.touch_hurry = hurry.call(cx - p.position.x)
		Inputs._ramped.clear()   # the ramp runs on the real clock, which this outpaces
		await get_tree().physics_frame
		t += 1.0 / 60.0
		p.wet = 0.0
		if car.state != CarHazard.S.DRIVING:
			continue
		out["overlap"] = out["overlap"] or absf(car.position.z - p.position.z) < CarHazard.BODY_HALF_L and absf(car.position.x - p.position.x) < 0.95
		if car.wall_for(-INF) == INF:
			continue      # its body has gone by
		out["max_x"] = maxf(out["max_x"], p.position.x)
		if p.speed == 0.0:
			out["held"] += 1
			if not out["states"].has(p.state):
				out["states"].append(p.state)
			out["stamina_up"] = out["stamina_up"] and p.stamina >= stamina
			stamina = p.stamina
	await get_tree().create_timer(1.0).timeout
	out["cause"] = p.fail_cause if p.state == Player.State.DEFEATED else &""
	out["upright"] = p.visual.global_basis.y.y
	out["splash"] = p.stats["wet_splash"]
	out["after_x"] = p.position.x
	Inputs.touch_hurry = 0.0
	Game.autopilot = true
	lv.queue_free()
	await _frames(2)
	Game.current_level = "main_street"
	return out


## Every test, in run order. `-- --shard=K/N` runs every Nth from the Kth (tools/test.sh runs N at once).
func _tests() -> Array[Callable]:
	return [
		_test_exposure, _test_sun_drying, _test_feedback_url, _test_street_text, _test_next_token,
		_test_checkpoints, _test_checkpoint_water, _test_side_street_car, _test_street_hints,
		_test_pause_holds_hints, _test_no_pause_while_building, _test_pause_when_away, _test_follower,
		_test_follower_walker_defeated, _test_courier, _test_courier_aim_from_window,
		_test_courier_door_at_a_run, _test_walker_door_at_a_run, _test_passersby_step_aside,
		_test_raincoat_figure, _test_fail_cause, _test_walk_off, _test_trigger_ends, _test_tilt_hand_off,
		_test_touch_controls, _test_umbrella_shot, _test_viaduct, _test_viaduct_road,
		_test_pursuer_lamp_fades, _test_rocket_row, _test_the_bypass, _test_bypass_traffic_clear,
		_test_bypass_posted_reach, _test_skyway, _test_street_camera, _test_modern_lots,
		_test_courier_slicker, _test_helicopters, _test_squalls, _test_skyway_terminal, _test_quiet_drive_by, _test_runners, _test_long_lane,
		_test_dynamic_resolution, _test_menu_width,
		_test_credits_scroll, _test_slider_saves, _test_shop_fits, _test_small_screen_text, _test_tree_cover,
		_test_country_build, _test_suburban_build, _run_tests, _test_storefronts, _test_deathmatch,
		_test_lessons, _test_achievements_on_street, _test_achievement_streak, _test_achievement_feats, _test_achievement_jokes, _test_achievements_on_steam
	]


func _run() -> void:
	Game.current_level = "main_street"
	Game.autopilot = true
	level = load("res://src/level/level.tscn").instantiate()
	add_child(level)
	await _frames(5)
	level.player.set_physics_process(false)
	var tests := _tests()
	var shard := [0, 1]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shard="):
			shard = Array(a.trim_prefix("--shard=").split("/")).map(func(n: String) -> int: return n.to_int())
	for i in range(shard[0], tests.size(), shard[1]):
		await tests[i].call()
	get_parent().finish(failures)


func _test_storefronts() -> void:
	var lv := await _street_with({})
	var b: LevelBuilder = lv.builder
	var lit := 0
	var shut := 0
	var boarded := 0
	var dark := true
	var fitted := true
	var named := {"BARBER": "barber", "BIJOU": "cinema", "LAUNDROMAT": "laundromat",
		"THORNE & SONS": "umbrella", "RADIO & TV": "television", "FLORIST": "florist"}
	for lot: Dictionary in lv.data["lots"]:
		var style: String = lot["style"]
		if style != "shop_lit" and style not in LevelBuilder.Storefronts.CLOSED:
			continue
		var shop: Node3D
		for node in b.root.get_children():
			if node is Node3D and node.scene_file_path.begins_with("res://assets/buildings/") \
					and node.position.y == 0.0 and node.position.x >= lot["x"] and node.position.x < lot["x"] + lot["w"]:
				shop = node
				break
		if style == "shop_lit":
			lit += 1
			var tag: String = named.get(lot.get("sign", ""), "")
			if tag != "":
				var module := LevelBuilder.Storefronts.module(b, lot["sign"], lot["w"])
				fitted = fitted and shop != null and tag in module["tags"] and shop.scene_file_path == module["scene"] \
					and is_equal_approx(shop.scale.x * module["width"], lot["w"])
		else:
			shut += 1
			if style == "boarded":
				boarded += 1
			if shop == null:
				dark = false
				continue
			for lamp in shop.find_children("*", "Light3D", true, false):
				dark = dark and not lamp.visible
			for mi: MeshInstance3D in shop.find_children("*", "MeshInstance3D", true, false):
				for i in mi.mesh.get_surface_count():
					var mat := mi.get_active_material(i) as StandardMaterial3D
					dark = dark and (not mat or not mat.emission_enabled)
	check(lit > 0 and absi(lit - shut) <= 1 and boarded >= 4, "Main Street has %d lit and %d closed shops, %d boarded" % [lit, shut, boarded])
	check(dark, "closed shop units have no visible lamps or emissive materials")
	check(fitted, "the specialist displays fit their named premises")
	check(b.pavement.get_shader_parameter("cover_map") == lv.rain_fx._mat.get_shader_parameter("cover_map"),
		"pavement ripples follow the street's rain cover map")
	check(b.pavement.get_shader_parameter("albedo_tex") is Texture2D and
		b.pavement.get_shader_parameter("puddle_noise") is Texture2D,
		"the street keeps its paving texture and standing water mask under cover")
	await _drop_street(lv)


func _test_exposure() -> void:
	var p: Player = level.player
	var data: Dictionary = level.data
	var covered_x := -1.0
	var open_x := -1.0
	for lot in data["lots"]:
		if lot["cover"] == "awning" and not lot.has("tears") and lot["w"] >= 4 and covered_x < 0:
			covered_x = lot["x"] + lot["w"] * 0.5
		if lot["cover"] == "none" and lot["w"] >= 4 and open_x < 0:
			open_x = lot["x"] + lot["w"] * 0.5
	print("covered_x=", covered_x, " open_x=", open_x)
	var e := await _place(covered_x, 0.0)
	check(e < 0.05, "under awning, umbrella closed: exposure %.2f ~ 0" % e)
	e = await _place(open_x, 0.0)
	check(e > 0.95, "open sky, umbrella closed: exposure %.2f ~ 1" % e)
	e = await _place(open_x, 1.0)
	check(e < 0.4, "open sky, umbrella open: exposure %.2f < 0.4" % e)
	var sweep := []
	for o in [0.1, 0.2, 0.3, 0.4, 0.5, 0.7]:
		sweep.append("%.1f:%.2f" % [o, await _place(open_x, o)])
	print("  exposure by open amount: ", " ".join(sweep))
	var e_part := await _place(open_x, 0.65)   # canopy ~60% spread (Umbrella.canopy_spread)
	check(e_part > e and e_part < 0.95, "partly-open umbrella protects partially: %.2f" % e_part)
	# Car splash: real droplets. Near the crossing they soak him, a canopy tilted forward stops most of
	# them, and standing back out of the wave's reach he stays dry.
	var got: Array = []
	var collected := []
	p.gun.armed = true
	seed(42)   # droplet bursts are random: fix them so the check is stable
	for cfg in [[0.0, 0.0, 3.0], [1.0, 1.0, 3.0], [0.0, 0.0, 10.0]]:
		p.gun.shots = 0.0
		await _place(open_x, cfg[0], cfg[1] * Tun.f("umbrella_max_tilt"))
		var car := CarHazard.new()
		car.level = level
		car.crossing_x = p.position.x + cfg[2]
		level.add_child(car)
		var was: float = p.stats["wet_splash"]
		car._do_splash(p)
		await get_tree().create_timer(2.0).timeout
		got.append(p.stats["wet_splash"] - was)
		collected.append(p.gun.shots)
		car.queue_free()
	check(collected[0] == 0.0 and collected[1] > 0.0 and collected[1] < 0.5 and collected[2] == 0.0,
		"only caught car droplets add water: %s" % [collected])
	p.gun.armed = false
	p.gun.shots = p.gun.capacity()
	check(got[0] >= 0.6 * Tun.f("wet_car_splash") and got[0] <= Tun.f("wet_car_splash") and got[1] < got[0] * 0.3 and got[2] == 0.0,
		"car splash from its droplets: 3 m from the crossing %.1f, tilted forward %.1f, 10 m back %.1f" % got)
	print("umbrella center ", p.umbrella.canopy_center(), " player ", p.global_position, " radius ", p.umbrella.current_radius())


## Each attempt rolls its own train gaps within the street's range; a seed always rolls the same ones.
func _test_departures(data: Dictionary) -> void:
	var a := Track.parse(data["track"], [], 7)
	var b := Track.parse(data["track"], [], 7)
	var c := Track.parse(data["track"], [], 8)
	a.departure(900.0)
	var gaps := PackedFloat64Array()
	for i in range(1, a.departures.size()):
		gaps.append(a.departures[i] - a.departures[i - 1])
	var lo: float = Array(gaps).min()
	var hi: float = Array(gaps).max()
	check(lo >= a.gap_min and hi <= a.gap_max and hi - lo > (a.gap_max - a.gap_min) * 0.5,
		"%d train gaps all within %.0f-%.0f s and spread across it (%.1f-%.1f)" % [gaps.size(), a.gap_min, a.gap_max, lo, hi])
	var same := true
	var differs := false
	for t in range(0, 900, 7):
		same = same and a.wash_eta(100.0, t) == b.wash_eta(100.0, t)
		differs = differs or a.wash_eta(100.0, t) != c.wash_eta(100.0, t)
	check(same and differs, "a train seed always rolls the same trains, another seed different ones")
	check(a.noses(0.0).size() > 0, "trains are already on the track when the clock starts")


## When the next train's sheet starts falling at x, some way into the run.
func _next_sheet(x: float) -> float:
	var t0 := 40.0
	while level.wash_at(x, t0):
		t0 += 0.5
	return t0 + level.wash_eta(x, t0)


func _wash(x: float, open: float, tilt: float, t: float) -> float:
	await _place(x, open, tilt)
	level.elapsed = t
	return level.player._wash_exposure()


## Telstar Parade: a train's sheet of water is a pure function of the level clock and the attempt's
## rolled departures, and falls wherever the train is, from a deck where one hangs over him and from the train elsewhere. It falls straight
## down, so an upright umbrella or an awning stops it and a tilted umbrella doesn't.
func _test_viaduct() -> void:
	Game.current_level = "telstar_parade"
	if is_instance_valid(level):   # the street-hint test already freed it
		level.queue_free()
	await _frames(2)
	level = load("res://src/level/level.tscn").instantiate()
	add_child(level)
	await _frames(5)
	var p: Player = level.player
	p.set_physics_process(false)
	var tr: Track = level.track
	check(tr != null and not tr.decks.is_empty(), "telstar_parade has a track with deck spans")
	if tr == null or tr.decks.is_empty():
		return
	var deck: Array = tr.decks[0]
	var bare := -1.0       # open lot under the first deck
	var open_sky := -1.0   # open lot under bare beam
	var awning := -1.0     # awning under the first deck
	for lot in level.data["lots"]:
		var mid: float = lot["x"] + lot["w"] * 0.5
		var on_deck: bool = mid > deck[0] + 1.0 and mid < deck[1] - 1.0
		if lot["cover"] == "none" and lot["w"] >= 4.0 and mid > 20.0:
			if on_deck and bare < 0.0:
				bare = mid
			if not tr.deck_at(mid) and open_sky < 0.0:
				open_sky = mid
		if on_deck and lot["cover"] == "awning" and not lot.has("tears") and awning < 0.0:
			awning = mid
	var t_front := _next_sheet(bare)
	var t := t_front + 0.3
	check(level.wash_at(bare, t) and not level.wash_at(bare, t_front - 0.2) and not level.wash_at(bare, t_front + 1.2),
		"the sheet falls at x=%.1f for about a second after the train's nose passes" % bare)
	check(absf(level.wash_eta(bare, t_front - 1.5) - 1.5) < 0.01 and level.wash_eta(bare, t) == 0.0,
		"wash_eta counts down to the sheet and is 0 under it")
	var gap: float = level.wash_eta(bare, t_front + 1.0) + 1.0
	check(gap >= tr.gap_min - 0.01 and gap <= tr.gap_max + 0.01 and is_inf(level.wash_eta(tr.x1 + 5.0, t)),
		"the next sheet comes one train gap later (%.1f s); off the track there's none" % gap)
	_test_departures(level.data)
	var shut := await _wash(bare, 0.0, 0.0, t)
	check(shut > 0.95, "under the sheet with the umbrella shut: exposure %.2f ~ 1" % shut)
	var upright := await _wash(bare, 1.0, 0.0, t)
	check(upright < 0.1, "umbrella open and upright: exposure %.2f ~ 0" % upright)
	p.gun.shots = 0.0
	p._wash_exposure(0.5)
	check(p.gun.shots == 0.0, "train wash leaves unarmed umbrellas alone")
	p.gun.armed = true
	p._wash_exposure(0.5)
	check(is_equal_approx(p.gun.shots, 0.125), "half a second of train wash adds an eighth of a shot")
	await _wash(awning, 1.0, 0.0, _next_sheet(awning) + 0.3)
	p._wash_exposure(0.5)
	check(is_equal_approx(p.gun.shots, 0.125), "the awning catches the sheet before it can refill the canopy")
	p.gun.armed = false
	var tilted := await _wash(bare, 1.0, Tun.f("umbrella_max_tilt"), t)
	check(tilted > 0.3, "umbrella tilted fully forward: exposure %.2f, the sheet reaches him" % tilted)
	if awning > 0.0:
		var t_aw := _next_sheet(awning) + 0.3
		check(level.wash_at(awning, t_aw) and await _wash(awning, 0.0, 0.0, t_aw) == 0.0, "under an awning beneath the deck the sheet never reaches him")
	check(open_sky > 0.0, "telstar_parade has an open lot off the decks at x=%.1f" % open_sky)
	if open_sky > 0.0:
		var t_sky := _next_sheet(open_sky) + 0.3
		var sky_shut := await _wash(open_sky, 0.0, 0.0, t_sky)
		var sky_upright := await _wash(open_sky, 1.0, 0.0, t_sky)
		var sky_between := await _wash(open_sky, 0.0, 0.0, t_sky + 2.0)
		check(sky_shut > 0.95 and sky_upright < 0.1 and sky_between == 0.0,
			"off the decks the train's own sheet lands on him: shut %.2f, upright %.2f, between trains %.2f" % [sky_shut, sky_upright, sky_between])
	await _place(bare, 0.0, 0.0)
	level.elapsed = t
	check(level.player._wash_threat(1.8), "the bots see the sheet coming where he stands")
	level.elapsed = t_front - 5.0
	check(not level.player._wash_threat(1.8), "... and not while the next train is far off")

	var keep := -1
	var plain := -1
	for i in level.phones.size():
		if level.phones[i]["keep"]:
			keep = i
		elif plain < 0:
			plain = i
	check(keep >= 0 and level.phones[keep]["line"] != "", "the station phone keeps ringing and has a line")
	if keep < 0:
		return
	var kx: float = level.phones[keep]["x"]
	var px: float = level.phones[plain]["x"]
	check(level.phone_ringing(plain, px - 3.0) and not level.phone_ringing(plain, px + 1.0)
		and not level.phone_ringing(plain, px - Level.PHONE_HEAR - 1.0), "a plain payphone rings as he nears it and stops once he's past")
	check(level.phone_ringing(keep, kx + 6.0), "a `keep` phone rings on after he passes")
	p.position.x = kx + 0.5
	p.state = Player.State.STOPPED
	level._train_and_phone_hints(0.3)
	check(level.phone_ringing(keep, kx + 0.5), "a moment's stop beside it doesn't answer it")
	level._train_and_phone_hints(0.4)
	check(not level.phone_ringing(keep, kx + 0.5) and level._seen.has("phone@%d" % keep), "holding stop beside it answers it: the line shows and the ring stops")
	p.state = Player.State.WALK


## Fires one real WaterJet at the walker, standing at x with the umbrella open and tilted `tilt` of
## full, from where a pursuer 5.8 m behind holds his umbrella to fire (muzzle `muzzle_y` up). Returns
## what the pellets did.
func _shot(x: float, tilt: float, muzzle_y := 1.35) -> Dictionary:
	var p: Player = level.player
	for settle in 2:
		await _place(x, 1.0, tilt * Tun.f("umbrella_max_tilt"))
	p.jet_kick = 0.0
	var hit_was: float = p.stats["wet_hit"]
	var elev := PI * 0.5 - WaterJet.AIM_TILT
	var basis := Basis(Vector3(0, 0, 1), -(PI * 0.5 - elev))   # the shaft (local +Y) along +X, elev above level
	var from := p.global_position + Vector3(-5.8, muzzle_y, -0.35)
	var jet := WaterJet.fire(level, func() -> Transform3D: return Transform3D(basis, from), -1.0, 0.05)
	var blocked: bool = await jet.resolved
	return {"blocked": blocked, "landed": jet.burst.landed, "stopped": jet.burst.stopped,
		"wet": p.stats["wet_hit"] - hit_was, "kick": p.jet_kick}


## Viaduct Road: railway arches are cover from the rain and the sheet; jets from behind are blocked
## by a canopy tilted back toward them (and shove it, less with Sturdy Frame) or soak him as SHOT;
## the men who fire them hold fire under an arch and stay spent after a checkpoint resume.
func _test_viaduct_road() -> void:
	Game.current_level = "viaduct_road"
	if is_instance_valid(level):
		level.queue_free()
	await _frames(2)
	level = load("res://src/level/level.tscn").instantiate()
	add_child(level)
	await _frames(5)
	var p: Player = level.player
	p.set_physics_process(false)
	_unhook_defeat(p)
	var tr: Track = level.track
	check(tr != null and tr.railway() and not tr.decks.is_empty(), "viaduct_road has a railway with runs of arches")
	var arch: Array = tr.decks[1]
	var ax: float = (arch[0] + arch[1]) * 0.5
	check(tr.arch_at(ax) and not tr.arch_at(arch[1] + 3.0), "arch_at is true under the arches and false on the girders past them")
	var shut := await _place(ax, 0.0)
	check(shut < 0.05, "under a railway arch with the umbrella shut: rain exposure %.2f ~ 0" % shut)
	var t_sheet := _next_sheet(ax) + 0.3
	check(level.wash_at(ax, t_sheet) and await _wash(ax, 0.0, 0.0, t_sheet) == 0.0, "the train's sheet never reaches him under an arch")
	var open_x := -1.0
	for lot in level.data["lots"]:
		var mid: float = lot["x"] + lot["w"] * 0.5
		if lot["style"] == "vacant" and lot["w"] >= 4.0 and mid > 40.0 and not tr.deck_at(mid) and open_x < 0.0:
			open_x = mid
	var t_open := _next_sheet(open_x) + 0.3
	var bare := await _wash(open_x, 0.0, 0.0, t_open)
	check(bare > 0.95, "on an open girder span (x=%.1f) the sheet falls through onto him: exposure %.2f" % [open_x, bare])

	# Real shots from where a pursuer stands, umbrella down at his chest: what wets him is the pellets
	# that reach him. An upright canopy lets them by; one tilted back toward him stops them and is shoved.
	seed(12)
	var up := await _shot(open_x, 0.0)
	check(up["landed"] > 0 and up["wet"] > Tun.f("wet_jet_hit") * 0.6 and up["wet"] <= Tun.f("wet_jet_hit") + 0.01,
		"over an upright canopy the shot reaches him: %d pellets, wet %.1f (a full hit is %.0f)" % [up["landed"], up["wet"], Tun.f("wet_jet_hit")])
	p.gun.armed = true
	p.gun.shots = 0.0
	var back := await _shot(open_x, -0.85)
	check(p.gun.shots > 0.05 and p.gun.shots < 0.25, "a blocked pursuer shot returns %.3f shots" % p.gun.shots)
	p.gun.armed = false
	check(back["wet"] < up["wet"] * 0.35 and back["stopped"] > back["landed"] * 2 and back["kick"] > 0.5,
		"a canopy tilted well back toward him stops most of it (%d pellets stopped, %d through: wet %.1f) and is shoved (%.2f)" % [back["stopped"], back["landed"], back["wet"], back["kick"]])
	var sturdy_was: int = Game.run.upgrades[&"sturdy"]
	var kicks: Array = []
	for tier in [0, 3]:
		Game.run.upgrades[&"sturdy"] = tier
		kicks.append((await _shot(open_x, -0.85))["kick"])
	Game.run.upgrades[&"sturdy"] = sturdy_was
	check(kicks[1] < kicks[0] and absf(kicks[1] / kicks[0] - Game.jet_shove_mult(3)) < 0.15,
		"Sturdy Frame tier 3 takes about a quarter of the shove a bare frame does (%.2f vs %.2f)" % [kicks[1], kicks[0]])
	p.wet = Tun.f("wet_max") - 2.0
	await _shot(open_x, 0.0)
	p._physics_process(1.0 / 60.0)
	check(p.state == Player.State.DEFEATED and p.fail_cause == &"shot", "a shot that soaks him fails the attempt as SHOT: %s" % p.fail_cause)
	p.state = Player.State.WALK

	var att: Node = level.attackers
	check(att != null and att.phase == att.Phase.OFF and not att.visible, "nobody is behind him before the first attacker's x")
	att._begin(0)
	att._t = 2.0
	await _idle_frames(3)
	var edge: float = att._frame_edge()
	var tip: float = att._shadow.global_position.x + att._shadow.global_basis.x.length() * 0.5
	check(att.position.x < edge and att._shadow.visible and tip > edge + 4.0,
		"the warning: he is still out of shot (%.1f < %.1f) while his shadow already lies on the pavement in it" % [att.position.x, edge])
	att._set_phase(att.Phase.FIRE)
	att._shot_t = 0.0
	var shots: int = att.shots_left
	p.position.x = ax
	att._fire_control(0.016, p)
	check(att.jet == null and att.held == 1 and att.shots_left == shots - 1, "under an arch he holds his fire, and the held shot still counts")
	p.position.x = open_x
	att._shot_t = 0.0
	att._fire_control(0.016, p)
	check(att.incoming(), "out from under the arches he fires")
	att.jet.queue_free()
	att.jet = null
	# Outrun: once he has closed in he walks no faster than walking pace, and off the frame he gives up.
	att._set_phase(att.Phase.FIRE)
	att._closed = true
	att._out_t = 0.0
	att.position.x = att._frame_edge() - 3.0
	var shots_now: int = att.shots_left
	var t_out := 0.0
	var fastest := 0.0
	while t_out < 2.0 and att.phase == att.Phase.FIRE:
		await get_tree().process_frame
		t_out += get_process_delta_time()
		fastest = maxf(fastest, att.speed)
	check(att.phase != att.Phase.FIRE and absf(t_out - att.GIVE_UP_S) < 0.1 and fastest <= Tun.f("walk_speed") + 0.001 and att.shots_left == shots_now,
		"left behind out of the frame, he gives up after %.2f s (never faster than walking: %.2f m/s)" % [t_out, fastest])

	# Each man is a body the walker's shots can soak: two clean hits and he gives up on his own,
	# the attack ends, and the next man is a fresh one.
	att._begin(0)
	att._set_phase(att.Phase.FIRE)
	await _idle_frames(2)
	var first: NpcBody = att.man
	var half := first.wet_max() * 0.5
	first.soak(half, &"shot")
	await _frames(2)
	check(att.phase == att.Phase.FIRE and first.wet == half and first.get_parent() == att,
		"one hit leaves him half soaked (%.1f) and still on" % first.wet)
	first.soak(half, &"shot")
	await _frames(2)
	check(att.phase == att.Phase.OFF and not att.visible and att.man != first and att.man.wet == 0.0
		and first.get_parent() == level and first.visible and first._dropped_umbrella,
		"the second soaks him: he drops his umbrella and leaves on his own, and the next man is dry")
	first.queue_free()

	# A resume from the second checkpoint: the first two men are spent, the third still comes.
	var xs: Array = level.data["attackers"].map(func(a: Dictionary) -> float: return float(a["x"]))
	var cp_i := 0
	while cp_i < level.checkpoints.size() and float(level.checkpoints[cp_i]) < xs[1]:
		cp_i += 1
	check(cp_i < level.checkpoints.size() and float(level.checkpoints[cp_i]) < xs[2], "a checkpoint lies between the second and third men")
	level.queue_free()
	await _frames(2)
	Game.debug_resume_cp = cp_i
	level = load("res://src/level/level.tscn").instantiate()
	add_child(level)
	Game.debug_resume_cp = -1
	await _frames(3)
	p = level.player
	p.set_physics_process(false)
	att = level.attackers
	check(att._next == 2, "resuming past two men's x skips both (next is #%d)" % att._next)
	p.position.x = xs[1] + 2.0
	await _idle_frames(3)
	check(att.phase == att.Phase.OFF and att.index == -1, "... and walking back over one's x doesn't bring him")
	p.position.x = xs[2] + 0.5
	await _idle_frames(3)
	check(att.phase == att.Phase.WARN and att.index == 2, "the third still comes when the walker reaches his x")

	var r := Run.new("left", Game.start_node)
	r.completed = [Game.start_node, "canal_row", "mill_road", "kiln_street"]
	r.current_node = "kiln_street"
	var run_was := Game.run
	Game.run = r
	check(not Game.is_soon("viaduct_road") and Game.can_select("viaduct_road"), "the map opens Viaduct Road once Kiln Street is walked")
	r.completed = [Game.start_node, "canal_row", "mill_road"]
	r.current_node = "mill_road"
	check(not Game.can_select("viaduct_road"), "... and not before")
	Game.run = run_was


## A pursuer's lamp shadow and its pool of light fade out where he left them once he has gone, even
## when the next man, posted ahead, comes into view.
func _test_pursuer_lamp_fades() -> void:
	var q: Array = Game.level_data("the_bypass")["attackers"]
	var x0 := float(q[0]["x"])
	Game.current_level = "the_bypass"
	Game.debug_start_x = x0 - 2.0
	level = load("res://src/level/level.tscn").instantiate()
	add_child(level)
	Game.debug_start_x = -1.0
	await _frames(3)
	var p: Player = level.player
	p.set_physics_process(false)
	_unhook_defeat(p)
	var att: Node = level.attackers
	var sh: MeshInstance3D = att._shadow
	await _walker_at(x0 + 0.1)
	await _until(func() -> bool: return att.phase == att.Phase.FIRE, att.WARN_S + 1.0)
	var lit: float = att._pool.light_energy
	var at: float = sh.global_position.x
	att.man.soak(att.man.wet_max(), &"shot")
	await get_tree().create_timer(0.4).timeout
	var mid: float = att._pool.light_energy
	check(lit > 10.0 and sh.is_visible_in_tree() and mid > 2.0 and mid < lit * 0.9,
		"once he has gone his shadow and lamp fade rather than vanish (lamp %.1f, then %.1f)" % [lit, mid])
	await get_tree().create_timer(att.SHADOW_FADE).timeout
	check(att.posted and att.visible and not sh.is_visible_in_tree() and att._pool.light_energy == 0.0 and absf(sh.global_position.x - at) < 0.5,
		"... and are gone, where he left them, with the next man in view at his post")
	level.queue_free()
	await _frames(2)
	Game.current_level = "main_street"


## Puts the walker at x with the camera caught up, and lets the street run `frames` frames.
func _walker_at(x: float, frames := 3) -> void:
	var p: Player = level.player
	p.position = Vector3(x, level.ground_y(x), Tun.f("player_z"))
	level._cam_x = x + Tun.f("camera_lead")
	level._update_camera(1.0)
	await _idle_frames(frames)


## Real seconds until `cond` holds (INF if it doesn't within `limit`).
func _until(cond: Callable, limit: float) -> float:
	var t := 0.0
	while not cond.call():
		if t > limit:
			return INF
		await get_tree().process_frame
		t += get_process_delta_time()
	return t


## No part of a canopy fin may show in front of a sign from any camera position that has that part
## in frame, in views out to 21:9. Read off the built fins, not from FinBuilder's own sums.
func _check_fins_clear_signs() -> void:
	var cam_y := Tun.f("camera_height")
	var cam_z := Tun.f("player_z") + Tun.f("camera_distance")
	var view := tan(deg_to_rad(Tun.f("camera_fov")) * 0.5) * 21.0 / 9.0
	var fins := get_tree().get_nodes_in_group(FinBuilder.GROUP)
	var covering := 0
	var tallest := 0.0
	for fin: MeshInstance3D in fins:
		var near: Array = level.builder._sign_rects.filter(func(r: Rect2) -> bool:
			return r.position.x < fin.position.x + 6.0 and r.end.x > fin.position.x - 6.0)
		var covers := false
		for si in fin.mesh.get_surface_count():
			for v: Vector3 in fin.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]:
				var p := fin.global_transform * v
				tallest = maxf(tallest, p.y)
				var y := cam_y + (p.y - cam_y) * (cam_z - LevelBuilder.SIGN_Z) / (cam_z - p.z)
				var slide := (p.z - LevelBuilder.SIGN_Z) * view
				for r: Rect2 in near:
					if y > r.position.y and y < r.end.y and p.x + slide > r.position.x and p.x - slide < r.end.x:
						covers = true
		if covers:
			covering += 1
	check(fins.size() > 0 and covering == 0, "none of the %d canopy fins can stand in front of a sign as the camera passes (%d can)" % [fins.size(), covering])
	check(tallest > 3.5, "and they stand tall beside the signs: the tallest tops out at %.2f m" % tallest)


## Rocket Row: men who wait under the canopies and fire on a timer, the car that pulls out once one
## is dealt with, and the street on the map.
func _test_rocket_row() -> void:
	Game.current_level = "rocket_row"
	if is_instance_valid(level):
		level.queue_free()
	await _frames(2)
	level = load("res://src/level/level.tscn").instantiate()
	add_child(level)
	await _frames(5)
	var p: Player = level.player
	p.set_physics_process(false)
	p.speed = 0.0
	_unhook_defeat(p)
	check(p.gun.armed, "Rocket Row is armed")
	_check_fins_clear_signs()
	var hm: Node = level.henchmen
	check(hm != null and hm.men.size() == 5 and hm.men.all(func(m) -> bool:
		return m.body is NpcBody and m.body.umbrella.open == 0.0 and m.body.global_basis.x.x < -0.85),
		"five men wait at their x, umbrellas furled, facing back down the street")
	var m = hm.men[0]
	await _walker_at(m.x - hm.RANGE - 3.0, 30)
	check(m.phase == hm.Phase.WAIT and not hm.incoming() and not hm.armed(), "out of his range he only waits")
	var dealt: Array = []
	hm.dealt_with.connect(func(i: int) -> void: dealt.append(i))
	await _walker_at(m.x - 6.0)
	var first := await _until(func() -> bool: return m.incoming(), 4.0)
	check(m.phase == hm.Phase.FIRE and m.open == 1.0 and first < hm.OPEN_S + hm.FIRST_SHOT + 0.3 and level._seen.has("henchman"),
		"in range and in shot he opens up and his first glint comes %.2f s later, with the hint" % first)
	# The timer: each gap is the next of INTERVALS, nudged by up to JITTER, and runs only once the
	# last jet has landed.
	var gaps_ok := true
	for k in 6:
		hm._drop_jet(m)
		var i: int = m.next
		hm._fire(m)
		gaps_ok = gaps_ok and absf(m.shot_t - hm.INTERVALS[i]) <= hm.JITTER + 0.001 and m.next == (i + 1) % hm.INTERVALS.size()
	check(gaps_ok, "the gaps between shots cycle through %s, each within %.1f s" % [hm.INTERVALS, hm.JITTER])
	var held: float = m.shot_t
	await _idle_frames(10)
	check(m.incoming() and m.shot_t == held, "while his jet is glinting or in the air the next one waits")
	# Brought down to aim, his canopy stops the walker's shot; overhead between shots it lets it by.
	m.jet.glint_s = 100.0
	await get_tree().create_timer(0.5).timeout
	await _walker_at(m.x - 3.0)
	var shield := await _shots_at(m.body, 3)
	check(shield[0] > shield[1] * 8 and shield[2] < Tun.f("gun_hit") * 0.35,
		"aiming, his lowered canopy stops the shot (%d stopped, %d through, wet %.1f a shot)" % shield)
	check(not p._autopilot_fire(), "the bots hold their fire while his canopy is in the way")
	m.body.wet = 0.0
	m.body.visual.call("set_wetness", 0.0)
	hm._drop_jet(m)
	m.shot_t = 100.0
	await get_tree().create_timer(0.5).timeout
	check(p._autopilot_fire(), "... and fire once it is back over his head")
	await _fire()
	var one: float = m.body.wet
	await _fire()
	await _frames(2)
	check(one >= Tun.f("gun_hit") * 0.95 and m.phase == hm.Phase.DONE and not m.body.wettable() and dealt == [0] and not hm.armed(),
		"two clean hits between his shots soak him (%.1f after one): he gives up and is dealt with" % one)

	# Passed: he turns round, fires from behind while the walker is in range, and is dealt with.
	var m2 = hm.men[1]
	await _walker_at(m2.x - 5.0)
	await _until(func() -> bool: return m2.phase == hm.Phase.FIRE, 3.0)
	hm._drop_jet(m2)
	await _walker_at(m2.x + 2.5)
	m2.shot_t = 0.3
	var turned := await _until(func() -> bool: return absf(m2.body.rotation.y - hm._yaw(m2)) < 0.01, 2.0)
	var behind := await _until(func() -> bool: return m2.incoming(), 2.0)
	check(dealt == [0, 1] and turned < 1.0 and behind < 1.0 and hm.brace_side() <= 0.0,
		"past him, he is dealt with, turns round in %.2f s and fires from behind %.2f s later" % [turned, behind])
	hm._drop_jet(m2)
	await _walker_at(m2.x + hm.RANGE + 1.0)
	m2.shot_t = 0.0
	await _idle_frames(20)
	check(not m2.incoming(), "out of his range behind, he stops")

	# The car: parked dark beside a man in a slicker until the third man is dealt with.
	var pk: PickupCar
	for c in level.cars:
		if c is PickupCar:
			pk = c
	var cx: float = pk.crossing_x
	var slicker := pk.man
	check(pk.phase == PickupCar.P.PARKED and not pk.is_threat_for(cx - 5.0) and pk._lights.all(func(l: SpotLight3D) -> bool: return l.light_energy == 0.0)
		and slicker is RaincoatFigure and not WetBody.of_level(level).has(slicker as Node),
		"a car idles dark in the side street, the man in the slicker beside it, out of the shot's reach")
	await _walker_at(cx - 12.0)
	var early: bool = level._seen.has("slicker")
	await _walker_at(cx - 8.0)
	check(not early and level._seen.has("slicker"), "once he is in the frame, the line about his raincoat shows")
	check(level.camera_bias == pk.LOOK_AHEAD, "coming up to the crossing, the camera looks ahead to keep him in shot")
	var m3 = hm.men[pk.after]
	m3.body.soak(m3.body.wet_max(), &"shot")
	await _frames(2)
	check(pk.phase == PickupCar.P.BOARDING and pk.is_threat_for(cx - 5.0) and level.camera_bias == pk.LOOK_AHEAD,
		"once man #%d is soaked he heads for the car, in shot, and the engine turns over" % pk.after)
	var boarded := await _until(func() -> bool: return pk.phase == PickupCar.P.STARTING, 6.0)
	await _frames(2)
	check(not is_instance_valid(slicker) and boarded < 4.0 and level.camera_bias == 0.0, "he gets in (%.1f s) and the camera comes back" % boarded)
	await _walker_at(cx - 2.0)
	await get_tree().create_timer(pk.START_S + 0.3).timeout
	check(pk.phase == PickupCar.P.STARTING and pk._lights[0].light_energy > 7.0, "headlights on, it waits while the walker is at the kerb")
	await _walker_at(cx - 5.5)
	var was: float = p.stats["wet_splash"]
	var drove := await _until(func() -> bool: return pk._splashed, 3.0)
	var splashes: int = p.stats["splashes"]
	var heard := await _until(func() -> bool: return level.audio._sfx_pool.any(func(s: AudioStreamPlayer) -> bool:
		return s.playing and s.stream and s.stream.resource_path.ends_with("car_splash.ogg")), 1.4)
	check(heard < 1.4 and p.stats["splashes"] == splashes,
		"the splash is heard as it reaches him (%.2f s), before the last drop is spent" % heard)
	await get_tree().create_timer(1.5).timeout
	check(drove < 2.0 and p.stats["wet_splash"] - was > 5.0, "5.5 m short of the crossing it pulls out through the puddle at him (+%.1f wet)" % (p.stats["wet_splash"] - was))

	# A resume from the middle checkpoint leaves out the men behind it, and the car with them.
	level.queue_free()
	await _frames(2)
	Game.debug_resume_cp = 1
	level = load("res://src/level/level.tscn").instantiate()
	add_child(level)
	Game.debug_resume_cp = -1
	await _frames(3)
	hm = level.henchmen
	var gone: Array = hm.men.filter(func(mm) -> bool: return mm.body == null).map(func(mm) -> int: return mm.index)
	check(gone == [0, 1, 2] and level.cars.filter(func(c) -> bool: return c is PickupCar).all(func(c) -> bool: return c.phase == PickupCar.P.GONE),
		"resuming at %.1f m skips the men behind it %s and the car" % [level.player.position.x, gone])
	level.player.set_physics_process(false)

	var r := Run.new("right", Game.start_node)
	r.completed = [Game.start_node, "arcade_lane", "neon_junction", "telstar_parade", "atomic_avenue"]
	r.current_node = "atomic_avenue"
	var run_was := Game.run
	Game.run = r
	check(not Game.is_soon("rocket_row") and Game.can_select("rocket_row"), "the map opens Rocket Row once Atomic Avenue is walked")
	r.completed.pop_back()
	r.current_node = "telstar_parade"
	check(not Game.can_select("rocket_row"), "... and not before")
	Game.run = run_was
	check(preload("res://src/ui/hud.gd").fail_line("rocket_row", &"shot") == "Right through the lapels.", "Rocket Row's SHOT line")
	level.queue_free()
	await _frames(2)
	Game.current_level = "main_street"


## One drive-by pass with the walker held at x, his canopy tilted `tilt` (of full) the whole time:
## the wetness its splash and its shot put on him, the order they came in, and the camera's pull.
func _drive_by_pass(x: float, tilt: float) -> Dictionary:
	var p: Player = level.player
	var db: DriveBy = level.drive_bys
	db._next = db._queue.size()   # nothing sets off by itself while the walker is held past every x
	await _place(x, 1.0, tilt * Tun.f("umbrella_max_tilt"))
	p.jet_kick = 0.0
	p.speed = 0.0
	var splash_was: float = p.stats["wet_splash"]
	var hit_was: float = p.stats["wet_hit"]
	var cam_z0: float = level.camera.global_position.z
	db._begin()
	await _idle_frames(2)
	var out := {"car_out_of_shot": db.position.x + 2.6 < level.camera.global_position.x - 8.0, "splash_t": -1.0,
		"glint_t": -1.0, "glint_s": 0.0, "pull": 0.0, "brace": []}
	var t := 0.0
	while db.phase != DriveBy.Phase.AWAY and t < 12.0:
		await get_tree().process_frame
		t += get_process_delta_time()
		out["pull"] = maxf(out["pull"], level.camera.global_position.z - cam_z0)
		if out["splash_t"] < 0.0 and not db.splashes.is_empty():
			out["splash_t"] = t
		if out["glint_t"] < 0.0 and db.jet != null:
			out["glint_t"] = t
			out["glint_s"] = db.jet.glint_s
		var b := db.brace()
		if out["brace"].is_empty() or out["brace"][-1] != b:
			out["brace"].append(b)
	await get_tree().create_timer(1.2).timeout
	out["splash"] = p.stats["wet_splash"] - splash_was
	out["shot"] = p.stats["wet_hit"] - hit_was
	return out


## The Bypass: cars pass from behind on the near lane, the camera pulling out to show them; each
## splashes first (a canopy tilted back stops it), then its passenger glints and fires from ahead
## (tilted forward stops that), and a shot that soaks him fails as SHOT. A man waits posted under the
## petrol canopy, fires from ahead until passed, then follows at his own `gap`. A man in a slicker
## stands on the motel walkway, which is cover; the walker's shots don't wet him.
func _test_the_bypass() -> void:
	Game.current_level = "the_bypass"
	if is_instance_valid(level):
		level.queue_free()
	await _frames(2)
	level = load("res://src/level/level.tscn").instantiate()
	add_child(level)
	await _frames(5)
	var p: Player = level.player
	p.set_physics_process(false)
	_unhook_defeat(p)
	var db: DriveBy = level.drive_bys
	check(db != null and db._queue.size() == level.data["drive_bys"].size() and db.phase == DriveBy.Phase.OFF and not db.visible,
		"the_bypass has %d drive-bys, none on before the walker reaches one" % db._queue.size())
	var open_x := -1.0
	for lot in level.data["lots"]:
		if lot["style"] == "forecourt" and open_x < 0.0:
			open_x = float(lot["x"]) + float(lot["w"]) * 0.5
	seed(7)
	var up := await _drive_by_pass(open_x, 0.0)
	check(up["car_out_of_shot"] and up["pull"] > DriveBy.PULL * 0.6,
		"the warning starts with the car out of shot behind him, and the camera pulls out %.1f m to show the lane" % up["pull"])
	check(up["splash_t"] > 0.0 and up["glint_t"] > up["splash_t"] + 0.5 and absf(up["glint_s"] - 0.6) < 0.01,
		"the splash comes first (%.1f s), then a 0.6 s glint (%.1f s) and the shot" % [up["splash_t"], up["glint_t"]])
	check(up["splash"] > 6.0 and up["shot"] > Tun.f("wet_jet_hit") * 0.8,
		"upright, both reach him: splash %.1f, shot %.1f" % [up["splash"], up["shot"]])
	check(up["brace"].has(-1.0) and up["brace"].has(1.0) and up["brace"].find(-1.0) < up["brace"].find(1.0),
		"the bots are told back, then forward: %s" % [up["brace"]])
	p.gun.shots = 0.0
	var back := await _drive_by_pass(open_x, -0.7)
	check(p.gun.shots > 0.0 and p.gun.shots < 0.5, "a whole drive-by splash returns %.3f shots" % p.gun.shots)
	check(back["splash"] < up["splash"] * 0.2 and back["shot"] > Tun.f("wet_jet_hit") * 0.8,
		"tilted back, the canopy stops the splash (%.1f) but not the shot from ahead (%.1f)" % [back["splash"], back["shot"]])
	var fwd := await _drive_by_pass(open_x, 1.0)
	# A droplet or two can skim the rim (2.6 each); a shot that misses the canopy costs a full hit.
	check(fwd["shot"] < Tun.f("wet_jet_hit") * 0.5 and fwd["splash"] > up["splash"] * 0.5,
		"tilted forward, it stops the shot (%.1f) but not the splash from behind (%.1f)" % [fwd["shot"], fwd["splash"]])
	await get_tree().create_timer(2.5).timeout
	check(level.camera_pull == 0.0 and absf(level.camera.global_position.z - Tun.f("player_z") - Tun.f("camera_distance")) < 0.6,
		"once the car has gone the camera eases back in (z %.1f)" % level.camera.global_position.z)
	p.wet = Tun.f("wet_max") - 3.0
	await _drive_by_pass(open_x, -0.7)
	p._physics_process(1.0 / 60.0)
	check(p.state == Player.State.DEFEATED and p.fail_cause == &"shot", "a passenger's shot that soaks him fails as SHOT: %s" % p.fail_cause)
	p.state = Player.State.WALK
	p.wet = 0.0

	# The man posted beside the drainpipe, then following at his own gap.
	var att: Node = level.attackers
	var posted_i := -1
	for i in att._queue.size():
		if float(att._queue[i][3]) >= 0.0:
			posted_i = i
	check(posted_i > 0 and absf(float(att._queue[posted_i][3]) - level.gutters[0]) < 3.0 and level.gutters.size() == 1,
		"one man is posted within 3 m of the street's only drainpipe")
	# A man soaked with his shot in the air: it still lands, from where he fired it, even once the
	# next man is standing at his post ahead (the bots keep bracing back for it).
	p.position.x = open_x
	p._prev_x = open_x
	att._next = posted_i
	att._begin(0)
	att._set_phase(att.Phase.FIRE)
	att.position.x = p.position.x - 3.5
	att._shot_t = 0.0
	att._fire_control(0.016, p)
	while att.jet != null and is_instance_valid(att.jet) and att.jet.phase == WaterJet.Phase.GLINT:
		await get_tree().process_frame
	att.man.soak(att.man.wet_max(), &"shot")
	await _idle_frames(3)
	check(att.posted and att.incoming() and att.side() < 0.0,
		"soaked mid-shot, his shot still comes from behind while the next man stands posted ahead")
	while att.incoming():
		await get_tree().process_frame
	await _idle_frames(2)
	check(att.posted and att.visible and absf(att.position.x - float(att._queue[posted_i][3])) < 0.01 and att.man.wettable(),
		"with nobody else on he stands at his post, in plain sight and soakable")
	p.position.x = float(att._queue[posted_i][0]) + 0.1
	await _idle_frames(3)
	check(att.phase == att.Phase.FIRE and att.posted and att.speed == 0.0 and att.side() > 0.0,
		"when the walker reaches his x he fires from his post, ahead of the walker, without the warning")
	p.position.x = att.position.x + 1.0
	await _idle_frames(3)
	check(not att.posted and att.side() < 0.0 and absf(att.hold_gap() - float(level.data["attackers"][posted_i]["gap"])) < 0.01,
		"once passed he turns and follows, holding %.1f m back" % att.hold_gap())
	check(att.hold_gap() <= Tun.f("gun_range"), "... inside the base range of the walker's shot (%.1f m)" % Tun.f("gun_range"))
	att._leave()

	# The slicker on the motel walkway: under cover, and no body for the shot to wet.
	var figs: Array = level.get_children().filter(func(n: Node) -> bool: return n is RaincoatFigure)
	check(figs.size() == 1 and not WetBody.of_level(level).has(figs[0]),
		"one man in a slicker, who is no body the walker's shot can wet")
	var walk_x: float = figs[0].position.x
	var shut := await _place(walk_x, 0.0)
	check(shut < 0.05, "under the motel walkway with the umbrella shut: exposure %.2f" % shut)
	check(level.data["hints"].any(func(h: Dictionary) -> bool: return absf(float(h["x"]) - walk_x) < 4.0),
		"a hint shows as the walker reaches him")

	# A resume past the first drive-by's x skips it.
	var xs: Array = level.data["drive_bys"].map(func(d: Dictionary) -> float: return float(d["x"]))
	level.queue_free()
	await _frames(2)
	Game.debug_start_x = xs[0] + 1.0
	level = load("res://src/level/level.tscn").instantiate()
	add_child(level)
	Game.debug_start_x = -1.0
	await _frames(3)
	level.player.set_physics_process(false)
	check(level.drive_bys._next == 1, "starting past the first drive-by's x skips it")
	level.queue_free()
	await _frames(2)

	var r := Run.new("left", Game.start_node)
	r.completed = [Game.start_node, "canal_row", "mill_road", "kiln_street", "viaduct_road"]
	r.current_node = "viaduct_road"
	var run_was := Game.run
	Game.run = r
	check(not Game.is_soon("the_bypass") and Game.can_select("the_bypass") and Game.armed("the_bypass"),
		"the map opens The Bypass once Viaduct Road is walked, and it is armed")
	r.completed.erase("viaduct_road")
	r.current_node = "kiln_street"
	check(not Game.can_select("the_bypass"), "... and not before")
	Game.run = run_was


## The Bypass: scenery traffic stays off the near lane in time for a drive-by. A car that sets off
## just before the cut-off is gone by the time the drive-by comes, even with the walker running.
func _test_bypass_traffic_clear() -> void:
	var x0 := float(Game.level_data("the_bypass")["drive_bys"][0]["x"])
	var traffic := load("res://src/level/traffic.gd")
	var from: float = x0 - traffic.DRIVE_BY_CLEAR_M - 0.5
	Game.current_level = "the_bypass"
	Game.debug_start_x = from
	Game.autopilot = false
	Inputs.touch_hurry = 1.0
	Inputs._ramped.clear()
	level = load("res://src/level/level.tscn").instantiate()
	add_child(level)
	Game.debug_start_x = -1.0
	var p: Player = level.player
	_unhook_defeat(p)
	var tr: Node = level.get_children().filter(func(n: Node) -> bool: return n.get_script() == traffic)[0]
	await _idle_frames(3)
	tr._next = 0.0
	await _idle_frames(2)
	var spawned: int = tr._cars.size()
	var spawn_x := p.position.x
	var db: DriveBy = level.drive_bys
	var refused := false
	var t := 0.0
	while db.phase == DriveBy.Phase.OFF and p.position.x < x0 + 1.0 and t < 40.0:
		await get_tree().physics_frame
		t += 1.0 / 60.0
		p.wet = 0.0
		if p.position.x > x0 - traffic.DRIVE_BY_CLEAR_M + 1.0 and not refused:
			tr._next = 0.0
			await _idle_frames(2)
			refused = tr._next <= 0.0
	check(spawned == 1 and refused and db.phase != DriveBy.Phase.OFF and tr._cars.is_empty(),
		"a scenery car set off %.0f m short of the drive-by, none after; when the drive-by comes (walker at %.1f) the lane is clear"
		% [x0 - spawn_x, p.position.x])
	Inputs.touch_hurry = 0.0
	Game.autopilot = true
	level.queue_free()
	await _frames(2)
	Game.current_level = "main_street"


## The man posted by the drainpipe on The Bypass keeps his shots while the walker waits out of his
## reach, fires once he comes in range, and with his shots spent stays at his post.
func _test_bypass_posted_reach() -> void:
	var q: Array = Game.level_data("the_bypass")["attackers"].filter(func(a: Dictionary) -> bool: return a.has("wait"))
	var trigger := float(q[0]["x"])
	var post := float(q[0]["wait"])
	Game.current_level = "the_bypass"
	Game.debug_start_x = trigger - 2.0
	level = load("res://src/level/level.tscn").instantiate()
	add_child(level)
	Game.debug_start_x = -1.0
	await _frames(3)
	var p: Player = level.player
	p.set_physics_process(false)
	_unhook_defeat(p)
	var att: Node = level.attackers
	await _walker_at(trigger + 0.1)
	var shots: int = att.shots_left
	var waited := await _until(func() -> bool: return att.incoming(), 2.0 + 2.0 * att.SHOT_EVERY)
	check(post - p.position.x > att.RANGE and att.phase == att.Phase.FIRE and waited == INF and att.shots_left == shots,
		"waiting %.1f m short of his post, out of his reach, he holds all %d shots" % [post - p.position.x, shots])
	await _walker_at(post - att.RANGE + 1.0)
	var glint := await _until(func() -> bool: return att.incoming(), att.SHOT_EVERY + 0.5)
	check(glint < INF and att.shots_left == shots - 1, "once the walker is in reach he fires at his next moment (%.2f s)" % glint)
	att.shots_left = 0
	await _walker_at(post - 2.0)
	var left := await _until(func() -> bool: return att.phase == att.Phase.LEAVE, att.SHOT_EVERY + 2.0)
	var moved := 0.0
	p.speed = Tun.f("walk_speed")
	for x in range(-2, 10):
		await _walker_at(post + x, 10)
		moved = maxf(moved, absf(att.position.x - post))
	check(left < INF and moved < 0.01, "with his shots spent he stays at his post as the walker goes by (moved %.2f m)" % moved)
	level.queue_free()
	await _frames(2)
	Game.current_level = "main_street"


## Each observe() is one second of play: median frame and GPU time in ms.
func _test_dynamic_resolution() -> void:
	var dr := DynamicResolution.new()
	add_child(dr)
	dr.set_process(false)
	var last := DynamicResolution.STEPS.size() - 1
	var feed := func(frame: float, gpu: float, secs: int) -> void:
		for i in secs:
			dr.clock += 1.0
			dr.observe(frame, gpu)
	feed.call(16.7, 3.0, 10)
	check(dr.step == 0, "a GPU with headroom keeps full resolution")
	feed.call(33.3, 6.0, 5)
	check(dr.step == 0, "missing 60 fps with the GPU under budget (CPU-bound) keeps full resolution")
	feed.call(33.3, 22.0, 1)
	check(dr.step == 1 and is_equal_approx(get_viewport().scaling_3d_scale, DynamicResolution.STEPS[1]),
		"missing 60 fps with the GPU over budget lowers the resolution a step")
	feed.call(33.3, 22.0, 10)
	check(dr.step == last, "sustained misses go down to the floor and stop there")
	feed.call(16.7, 5.0, 3)
	check(dr.step == last, "three seconds of headroom isn't enough to step up")
	feed.call(16.7, 5.0, 1)
	check(dr.step == last - 1, "four seconds of headroom steps up")
	feed.call(33.3, 22.0, 1)
	check(dr.step == last, "a step up that misses again is undone")
	feed.call(16.7, 5.0, 30)
	check(dr.step == last, "... and stepping up stays locked for a while")
	feed.call(16.7, 5.0, 40)
	check(dr.step < last, "... then unlocks")
	var carried := dr.step
	remove_child(dr)
	check(is_equal_approx(get_viewport().scaling_3d_scale, 1.0), "leaving the street restores full resolution")
	dr.free()
	var dr2 := DynamicResolution.new()
	add_child(dr2)
	check(dr2.step == carried, "the next street starts at the step the last one ended on")
	dr2.free()
	get_viewport().scaling_3d_scale = 1.0


# --- title screen -----------------------------------------------------------------------------

func _open_menu() -> Control:
	var m: Control = load("res://src/ui/main_menu.tscn").instantiate()
	add_child(m)
	await _idle_frames(3)
	return m


func _menu_button(n: Node, text: String) -> Button:
	if n is Button and (n as Button).text == text and (n as Control).is_visible_in_tree():
		return n
	for c in n.get_children():
		var b := _menu_button(c, text)
		if b != null:
			return b
	return null


func _press(m: Control, text: String) -> void:
	_menu_button(m, text).pressed.emit()
	await _idle_frames(3)


func _test_menu_width() -> void:
	var m := await _open_menu()
	var before := _menu_button(m, "Quit").size.x
	for page in ["Credits", "Settings"]:
		await _press(m, page)
		await _press(m, "Back")
	check(_menu_button(m, "Quit").size.x == before,
		"main menu buttons keep their width after Credits and back: %d -> %d" % [before, _menu_button(m, "Quit").size.x])
	m.free()


func _test_credits_scroll() -> void:
	var m := await _open_menu()
	await _press(m, "Credits")
	var text: RichTextLabel = m.find_children("*", "RichTextLabel", true, false)[0]
	var back := _menu_button(m, "Back")
	back.grab_focus()
	var push := InputEventJoypadMotion.new()
	push.axis = JOY_AXIS_RIGHT_Y
	push.axis_value = 1.0
	Input.parse_input_event(push)
	await get_tree().create_timer(0.3).timeout
	push.axis_value = 0.0
	Input.parse_input_event(push)
	await _idle_frames(2)
	var scrolled := text.get_v_scroll_bar().value
	check(scrolled > 50.0, "pushing a stick down scrolls the credits: %d px" % scrolled)
	var up := InputEventAction.new()
	up.action = &"ui_up"
	up.pressed = true
	Input.parse_input_event(up)
	await _idle_frames(2)
	up.pressed = false
	Input.parse_input_event(up)
	await _idle_frames(1)
	check(back.has_focus() and text.get_v_scroll_bar().value < scrolled,
		"up on the credits scrolls back while Back keeps focus")
	m.free()

func _test_slider_saves() -> void:
	var real_path := Game.save_path
	Game.save_path = OS.get_temp_dir().path_join("dgw_slider_%d.json" % OS.get_process_id())
	Game.autopilot = false
	Game.settings["music"] = 0.5
	Game.save_game()
	var m := await _open_menu()
	await _press(m, "Settings")
	var music: HSlider = m.find_children("*", "HSlider", true, false)[0]
	music.grab_focus()
	await _idle_frames(1)
	var step := InputEventAction.new()
	step.action = &"ui_left"
	step.pressed = true
	Input.parse_input_event(step)
	await _idle_frames(2)
	step.pressed = false
	Input.parse_input_event(step)
	await _idle_frames(1)
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Game.save_path))
	check(is_equal_approx(float(saved["settings"]["music"]), music.value) and music.value < 0.5,
		"a music slider step is saved while you're still in Settings: %.2f" % music.value)
	m.free()
	DirAccess.remove_absolute(Game.save_path)
	Game.save_path = real_path
	Game.autopilot = true


func _test_small_screen_text() -> void:
	check(Game.is_small_screen(Vector2(1280, 800)) and Game.is_small_screen(Vector2(1366, 768))
		and not Game.is_small_screen(Vector2(1920, 1080)) and not Game.is_small_screen(Vector2(3440, 1440)),
		"a Steam Deck or small laptop screen counts as small; 1080p and wider monitors don't")
	var theme := ThemeDB.get_project_theme()
	var sizes := {}
	for type in theme.get_type_list():
		if theme.has_font_size("font_size", type):
			sizes[type] = theme.get_font_size("font_size", type)
	UIStyle.use_small_screen_text()
	var window := get_tree().root.size
	get_tree().root.size = Vector2i(1366, 768)   # 16:9 leaves the least height
	var m: Control = load("res://src/ui/map_screen.tscn").instantiate()
	add_child(m)
	await _idle_frames(3)
	check(m._shop_panel.get_global_rect().end.y <= m._map.get_global_rect().end.y,
		"the shop still fits beside the map with small-screen text")
	var smallest := 999
	for l: Label in m.find_children("*", "Label", true, false):
		if l.is_visible_in_tree() and l.text != "":
			smallest = mini(smallest, l.get_theme_font_size("font_size"))
	check(smallest >= UIStyle.SMALL_SCREEN_TEXT, "on a small screen no map or shop text is under %d: smallest %d" % [UIStyle.SMALL_SCREEN_TEXT, smallest])
	m.free()
	get_tree().root.size = window
	UIStyle.min_text = 0
	for type: StringName in sizes:
		theme.set_font_size("font_size", type, sizes[type])

func _test_shop_fits() -> void:
	var was := Game.run
	var r := Run.new("left", Game.start_node)
	r.completed = Game.map_order().filter(func(id: String) -> bool: return Game.branch[id] != "right" and not Game.is_soon(id))
	r.current_node = r.completed[0]
	r.tokens = 40
	r.upgrades[&"light"] = 3
	Game.run = r
	var window := get_tree().root.size
	get_tree().root.size = Vector2i(1920, 1080)   # headless starts at 64x64
	var m: Control = load("res://src/ui/map_screen.tscn").instantiate()
	add_child(m)
	await _idle_frames(4)
	var shop: Rect2 = m._shop_panel.get_global_rect()
	var frame: Rect2 = m._map.get_global_rect()
	var screen := get_viewport().get_visible_rect()
	check(m._shop_buttons.size() == 5 and shop.end.y <= frame.end.y and shop.end.x <= screen.end.x - m.MARGIN + 0.5,
		"the shop with all five upgrades ends level with the map (%d / %d) and keeps its margin (%d / %d)" \
		% [shop.end.y, frame.end.y, shop.end.x, screen.end.x - m.MARGIN])
	m.free()
	get_tree().root.size = window
	Game.run = was

# --- runs: one per direction out of the start street ------------------------------------------

func _run_tests() -> void:
	var g := {
		"s": {"map_pos": [0.5, 0.5], "neighbors": ["a", "b"]},
		"a": {"map_pos": [0.3, 0.5], "neighbors": ["s", "c", "c2"]},
		"c": {"map_pos": [0.1, 0.5], "neighbors": ["a"]},
		"c2": {"map_pos": [0.6, 0.2], "neighbors": ["a"]},
		"b": {"map_pos": [0.7, 0.5], "neighbors": ["s", "d"]},
		"d": {"map_pos": [0.9, 0.5], "neighbors": ["b", "e"]},
		"e": {"map_pos": [0.95, 0.5], "neighbors": ["d"]},
	}
	var br := Game.derive_branches(g, "s")
	check(br == {"s": "", "a": "left", "c": "left", "c2": "left", "b": "right", "d": "right", "e": "right"},
		"branches follow the start neighbour a street is reached through: %s" % br)

	var start := Game.start_node
	var lefts: Array = Game.nodes.keys().filter(func(id: String) -> bool: return Game.branch[id] == "left")
	var rights: Array = Game.nodes.keys().filter(func(id: String) -> bool: return Game.branch[id] == "right")
	var lnb: String = Game.neighbors(start).filter(func(id: String) -> bool: return Game.branch[id] == "left")[0]
	var rnb: String = Game.neighbors(start).filter(func(id: String) -> bool: return Game.branch[id] == "right")[0]
	check(Game.branch[start] == "" and lefts.size() >= 2 and rights.size() >= 1, "city map has the start between two sides")

	var undecided := Run.new("", start)
	undecided.completed = [start]
	Game.runs = {"": undecided}
	Game.run = undecided
	check(Game.can_select(lnb) and Game.can_select(rnb), "undecided run can head either way from the start")
	Game.choose(start)
	check(Game.run.direction == "" and Game.runs.keys() == [""], "replaying the start street doesn't pick a direction")
	Game.choose(rnb)
	check(Game.run == undecided and Game.run.direction == "right" and Game.runs.keys() == ["right"],
		"first street off the start commits the undecided run to that side: %s" % [Game.runs.keys()])
	check(Game.run.completed == [start], "committed run keeps its progress")
	check(not Game.can_select(lnb) and Game.can_select(rnb) and Game.can_select(start),
		"a right run can't select the left branch, still selects the start and the right")
	Game.run.completed = [start, rnb]
	Game.run.current_node = rnb
	Game.choose(lnb)
	check(Game.run.direction == "right", "a committed run never changes direction")

	var dir := OS.get_temp_dir().path_join("dgw_tests_%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(dir)
	Game.save_path = dir.path_join("save.json")
	Game.autopilot = false

	var legacy := func(current: String, walked: Array) -> void:
		var f := FileAccess.open(Game.save_path, FileAccess.WRITE)
		f.store_string(JSON.stringify({"current_node": current, "completed": walked, "tokens": 9,
			"best": {start: {"score": 800, "wet": 10.0, "time": 40.0, "grade": "B"}},
			"upgrades": {"sturdy": 1, "wide": 0, "light": 2}, "settings": {"music": 0.3}}))
		f.close()
		Game.load_game()
	legacy.call(rnb, [start, lnb, rnb])
	check(Game.settings["narration"], "saves without a narration preference keep the default")
	check(Game.runs.keys() == ["right"] and Game.run.direction == "right" and Game.run.current_node == rnb,
		"old save on both sides migrates to current_node's side: %s" % [Game.runs.keys()])
	check(Game.run.tokens == 9 and Game.run.upgrades[&"light"] == 2 and Game.run.best.has(start) and Game.settings["music"] == 0.3,
		"old save keeps tokens, upgrades, bests and settings")
	legacy.call(start, [start, lefts[0], lefts[1], rights[0]])
	check(Game.runs.keys() == ["left"] and Game.run.current_node == start,
		"old save back on the start migrates to the side with more streets walked: %s" % [Game.runs.keys()])
	legacy.call(start, [start])
	check(Game.runs.keys() == [""], "old save with only the start migrates to an undecided run")

	# Each checkpoint restart takes 5% off the level score, additively; a full restart clears the count.
	Game.reset_progress()
	Game.new_run("")
	Game.checkpoint_restarts = 3
	var pen := Game.finish_level(start, 0.0, 10.0, 10.0)
	check(int(pen["score"]) == 850 and int(pen["penalty"]) == 150 and int(pen["restarts"]) == 3,
		"three checkpoint restarts score 85%% of a perfect run: %s" % [pen])
	Game.checkpoint_restarts = 0

	# Walking the map moves you; replaying an earlier street from the main menu doesn't.
	Game.reset_progress()
	Game.new_run("")
	Game.finish_level(start, 0.0, 10.0, 10.0)
	var lnb2: String = Game.neighbors(lnb).filter(func(id: String) -> bool: return id != start)[0]
	for id: String in [lnb, lnb2]:
		Game.choose(id)
		Game.finish_level(id, 0.0, 10.0, 10.0)
	check(Game.run.current_node == lnb2, "finishing streets picked on the map walks you to them: %s" % Game.run.current_node)
	Game.finish_level(lnb, 0.0, 10.0, 10.0)
	check(Game.run.current_node == lnb2, "a street replayed from the menu leaves you where you were: %s" % Game.run.current_node)

	# The replay list offers both runs' streets; each replays under the run that walked it.
	Game.reset_progress()
	Game.new_run("left")
	Game.run.completed = [start, lnb]
	Game.run.current_node = lnb
	Game.new_run("right")
	Game.run.completed = [start, rnb]
	check(Game.replay_run(lnb) == Game.runs["left"] and Game.replay_run(rnb) == Game.runs["right"],
		"each side's street replays under its own run, whichever run is active")
	check(Game.replay_run(start) == Game.run and Game.replay_run(lnb2) == null,
		"the start street replays under the active run; an unwalked street isn't offered")
	Game.resume_run(Game.replay_run(lnb).direction)
	Game.finish_level(lnb, 0.0, 10.0, 10.0)
	check(Game.runs["left"].best.has(lnb) and Game.runs["right"].best.is_empty(),
		"a replay scores on its own run and leaves the other alone")
	Game.resume_run("right")
	Game.run.completed = []
	check(Game.replay_run(start) == Game.runs["left"], "the start street stays on offer when only the other run has walked it")

	Game.reset_progress()
	Game.new_run("left")
	Game.run.tokens = 7
	Game.run.completed = [start, lnb]
	Game.run.current_node = lnb
	Game.run.best = {lnb: {"score": 912, "wet": 4.0, "time": 51.0, "grade": "A"}}
	Game.run.upgrades[&"sturdy"] = 2
	Game.new_run("right")
	Game.run.tokens = 3
	Game.run.completed = [start]
	Game.settings["narration"] = false
	Game.save_game()
	Game.settings["narration"] = true
	Game.runs = {}
	Game.load_game()
	check(not Game.settings["narration"], "a saved preference to mute narration survives reloading")
	Game.settings["narration"] = true
	var l: Run = Game.runs.get("left")
	var r: Run = Game.runs.get("right")
	check(l != null and r != null and Game.run == r, "both runs reload, the last one played is active")
	check(l.tokens == 7 and l.current_node == lnb and l.completed == [start, lnb] and int(l.best[lnb]["score"]) == 912 \
		and l.upgrades[&"sturdy"] == 2, "left run reloads with its own progress")
	check(r.tokens == 3 and r.completed == [start] and r.upgrades[&"sturdy"] == 0, "right run reloads with its own progress")
	Game.resume_run("left")
	Game.run.current_node = start
	check(Game.can_select(lnb) and not Game.can_select(rnb), "a reloaded left run, back on the start, still locks out the right branch")

	# Upgrades and tokens stay with their direction through the real flow, reloading from disk between
	# steps: an undecided first run buys on the start street and commits right, then a left run starts,
	# buys and finishes a street, and play switches back and forth.
	var reload := func() -> void:
		Game.save_game()
		Game.runs = {}
		Game.load_game()
	var upg := func(r: Run) -> Array:
		return Run.UPGRADES.map(func(k: StringName) -> int: return int(r.upgrades[k]))
	Game.new_run("left")
	Game.run.completed = [start, "canal_row", "mill_road", "kiln_street", "viaduct_road"]
	reload.call()
	check(Game.gun_unlocked, "a save whose left run has earned the gun opens the deathmatch")
	Game.new_run("left")
	reload.call()
	check(Game.gun_unlocked, "and starting that run over keeps it open")
	Game.reset_progress()
	reload.call()
	check(not Game.gun_unlocked, "resetting progress locks it again")
	Game.new_run("")
	Game.finish_level(start, 0.0, 10.0, 10.0)
	Game.run.tokens = 20
	Game.buy_upgrade(&"wide")
	Game.choose(rnb)
	reload.call()
	var right_upg: Array = upg.call(Game.runs["right"])
	var right_tokens: int = Game.runs["right"].tokens
	check(right_upg == [0, 1, 0, 0, 0], "undecided run's upgrade commits with it to the right: %s" % [right_upg])
	Game.new_run("left")
	check(upg.call(Game.run) == [0, 0, 0, 0, 0] and Game.run.tokens == 0, "a new left run starts with no upgrades or tokens")
	Game.run.tokens = 20
	Game.buy_upgrade(&"sturdy")
	Game.buy_upgrade(&"light")
	Game.finish_level(start, 0.0, 10.0, 10.0)
	Game.choose(lnb)
	reload.call()
	check(Game.run.direction == "left" and upg.call(Game.run) == [1, 0, 1, 0, 0], "left run keeps its own upgrades: %s" % [upg.call(Game.run)])
	check(upg.call(Game.runs["right"]) == right_upg and Game.runs["right"].tokens == right_tokens,
		"buying and scoring on the left leaves the right run untouched: %s" % [upg.call(Game.runs["right"])])
	Game.resume_run("right")
	Game.run.tokens += 20
	Game.buy_upgrade(&"wide")
	reload.call()
	check(Game.run.direction == "right" and upg.call(Game.run) == [0, 2, 0, 0, 0], "right run upgrades on top of its own: %s" % [upg.call(Game.run)])
	check(upg.call(Game.runs["left"]) == [1, 0, 1, 0, 0], "and the left run still has only its own: %s" % [upg.call(Game.runs["left"])])
	Game.resume_run("left")
	check(Game.umbrella_radius() == Game.umbrella_radius(0) and Game.umbrella_drain_mult() == Game.umbrella_drain_mult(1),
		"the walker uses the active run's upgrades after switching")

	# Coming-soon streets: on the map in road order, never selectable, not counted as reachable.
	var order := Game.map_order()
	check(order.size() == Game.nodes.size() and order.has(start), "map order lists every street once: %s" % [order])
	var si := order.find(start)
	check(order.slice(0, si).all(func(id: String) -> bool: return Game.branch[id] == "left")
		and order.slice(si + 1).all(func(id: String) -> bool: return Game.branch[id] == "right"),
		"map order runs left side, start, right side")
	check(order[si - 1] == lnb and order[si + 1] == rnb, "the start's neighbours sit either side of it in map order")
	var soon: Array = Game.nodes.keys().filter(func(id: String) -> bool: return Game.is_soon(id))
	check(not soon.is_empty(), "the map shows streets that aren't built yet")
	var everywhere := Run.new("left", start)
	everywhere.completed = Game.nodes.keys()
	Game.run = everywhere
	for id: String in soon:
		everywhere.current_node = Game.neighbors(id)[0]
		check(not Game.can_select(id), "coming-soon %s can't be picked even from next door" % id)
		check(not Game.nodes[id].has("file") and Game.branch.has(id), "coming-soon %s has a side but no level file" % id)
	var built_left := Game.nodes.keys().filter(func(id: String) -> bool:
		return not Game.is_soon(id) and Game.branch[id] in ["", "left"]).size()
	check(Game.reachable_count(everywhere) == built_left, "streets-walked count leaves out coming-soon streets")

	# Atomic Avenue opens on the right once Telstar Parade is walked.
	var job := Run.new("right", start)
	job.completed = [start, "arcade_lane", "neon_junction"]
	job.current_node = "neon_junction"
	Game.run = job
	check(Game.branch["atomic_avenue"] == "right" and not Game.is_soon("atomic_avenue") and not Game.can_select("atomic_avenue"),
		"atomic_avenue is built, on the right, and locked before Telstar Parade")
	job.completed.append("telstar_parade")
	job.current_node = "telstar_parade"
	check(Game.can_select("atomic_avenue"), "... and selectable once Telstar Parade is walked")

	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
	Game.autopilot = true
	Game.runs = {}
	Game.run = Run.new("", start)


# --- The courier's look: Fairweather in the yellow slicker ------------------------------------------

const SLICKER_COURIER := {"courier": {"appear_x": 30.0, "door_x": 200.0, "stops": [{"x": 120.0, "dur": 2.0}], "look": "slicker"}}


## `look: "slicker"`: dressed as the man in the yellow slicker, the umbrella furled like a cane in his
## camera-side fist. He glances and gains suspicion as ever, and on the 4th gain shoulders the furled
## umbrella and fires from its tip.
func _test_courier_slicker() -> void:
	var lv := await _street_with(SLICKER_COURIER)
	var p: Player = lv.player
	var c: Courier = lv.courier
	var skel := c._model.find_child("GeneralSkeleton", true, false) as Skeleton3D
	check(c.slicker and RaincoatFigure.PARTS.all(func(n: String) -> bool: return skel.find_child(n, false, false) is MeshInstance3D)
		and skel.find_child("fedora", false, false) == null, "look slicker: the slicker's skirt, hood and buttons, and no fedora")
	_unhook_defeat(p)
	p.position.x = 23.0
	await _tail(lv, 3.5, 7.0)
	var tip_down := c._umbrella.global_basis.y.y
	var hand_z := c._umbrella.global_position.z - c.global_position.z
	check(c.phase == c.Phase.WALK and c._umbrella.open == 0.0 and tip_down < -0.8 and hand_z > 0.1
		and String(lv.hud._hint_template).contains("Fairweather"),
		"he steps out with the umbrella furled, hanging tip down (%.2f) from his camera-side fist (z %+.2f), and the hint names him" % [tip_down, hand_z])
	var widest := {"open": 0.0}
	var gained := await _tail(lv, 8.0, 3.5, 0.0, 0.0, func() -> bool:
		widest.open = maxf(widest.open, c._umbrella.open)
		return c.suspicion > 0)
	check(gained >= 0.0 and c.suspicion == 1 and widest.open == 0.0,
		"the walker 3.5 m behind, face showing: he glances back and gains suspicion, the umbrella still furled")

	# The 4th gain: the furled umbrella shouldered, the shot from its tip.
	c.suspicion = 3
	await _tail(lv, 12.0, 3.5, 0.0, 0.0, func() -> bool: return c.phase == c.Phase.AIM)
	check(c.phase == c.Phase.AIM, "the 4th gain: he turns to aim")
	var jets := []
	await _tail(lv, 2.0, 0.0, 0.0, 0.0, func() -> bool:
		jets.assign(lv.get_children().filter(func(n: Node) -> bool: return n is WaterJet))
		return not jets.is_empty())
	var muzzle: Transform3D = jets[0].muzzle.call() if not jets.is_empty() else Transform3D()
	var tip := c._umbrella.global_transform * Vector3(0.0, Umbrella.SHAFT_LEN + 0.09, 0.0)
	var shaft := c._umbrella.global_basis.y.normalized()
	check(not jets.is_empty() and muzzle.origin.distance_to(tip) < 0.01 and c._umbrella.open == 0.0
		and shaft.x < -0.8 and muzzle.origin.x < c.global_position.x - 0.5 and muzzle.origin.y > c.global_position.y + 1.1,
		"the glint at the furled umbrella's tip, shouldered and pointed back at the walker (shaft %s, tip %.2f m up)" % [shaft, muzzle.origin.y - c.global_position.y])
	p.wet = 0.0
	seed(13)
	await _tail(lv, 6.0, 0.0, 0.0, 0.0, func() -> bool: return p.state == Player.State.DEFEATED)
	check(p.fail_cause == &"shot" and p.wet >= 0.8 * Tun.f("wet_max"),
		"... both barrels, then the attempt fails as SHOT (%s, wet %.1f)" % [p.fail_cause, p.wet])
	await _drop_street(lv)

	# Atomic Avenue's courier keeps his brown suit, fedora and the yellow umbrella he opens.
	var spec: Dictionary = Game.level_data("atomic_avenue")["courier"]
	lv = await _street_with({"courier": spec})
	c = lv.courier
	skel = c._model.find_child("GeneralSkeleton", true, false) as Skeleton3D
	check(not c.slicker and not spec.has("look") and skel.find_child("fedora", false, false) is MeshInstance3D
		and RaincoatFigure.PARTS.all(func(n: String) -> bool: return skel.find_child(n, false, false) == null)
		and c._umbrella.canopy_color == Courier.UMBRELLA_YELLOW and c._cane == null,
		"Atomic Avenue's courier: fedora, brown suit and the yellow umbrella, no slicker")
	await _tail(lv, 3.5, 7.0)
	check(c.phase == c.Phase.WALK and c._umbrella.open > 0.9
		and lv.hud._hint_template == "That's him. Keep him in sight, and keep your distance.",
		"... he opens it as he steps out, with the old hint (phase %d, open %.2f, %s)" % [c.phase, c._umbrella.open, lv.hud._hint_template])
	await _drop_street(lv)


# --- Skyway Terminal: skyways, the street camera, the glass city ------------------------------------

## The walker's rain exposure at x on the street lv, umbrella shut.
func _bare_exposure(lv: Level, x: float) -> float:
	var p: Player = lv.player
	p.position = Vector3(x, lv.ground_y(x), Tun.f("player_z"))
	p.open = 0.0
	await _frames(3)
	p._update_umbrella()
	await get_tree().process_frame
	for i in 2:
		await get_tree().physics_frame
	return p._rain_exposure()


## A skyway is cover: no rain under it, and the visual rain stops on its roof and never falls inside
## it. It is high, so wind-slanted rain reaches further in under its upwind end than under an awning.
func _test_skyway() -> void:
	# Open ground but for a skyway from 30 to 70 and an awning from 100 to 140.
	var street := {"crossings": [], "features": [], "skyways": [{"x0": 30.0, "x1": 70.0}], "lots": [
		{"x": 0.0, "w": 100.0, "style": "vacant", "cover": "none", "floors": 0},
		{"x": 100.0, "w": 40.0, "style": "wall", "cover": "awning", "floors": 2},
		{"x": 140.0, "w": 133.0, "style": "vacant", "cover": "none", "floors": 0}]}
	var lv := await _street_with(street)
	var mid := await _bare_exposure(lv, 50.0)
	var outside := await _bare_exposure(lv, 85.0)
	check(mid < 0.05 and outside > 0.95, "under a skyway, umbrella shut: exposure %.2f ~ 0 (open sky %.2f)" % [mid, outside])
	var cover: Array = lv.builder.cover_map()
	var img: Image = (cover[0] as ImageTexture).get_image()
	var rect: Vector4 = cover[1]
	var px := img.get_pixel(int((50.0 - rect.x) * LevelBuilder.COVER_RES), int((1.6 - rect.y) * LevelBuilder.COVER_RES_Z))
	check(is_equal_approx(px.g, LevelBuilder.COVER_VOLUME) and is_equal_approx(px.r, SkywayBuilder.ROOF_Y),
		"the rain's cover map marks the skyway solid up to its roof (%.1f, %.2f), so drops stop on it" % [px.g, px.r])
	var cols := SkywayBuilder.column_xs(0.0, 60.0, [[20.0, 32.0]], [{"id": "lamp_post", "x": 45.0}])
	var gaps: Array = []
	for i in range(1, cols.size()):
		gaps.append(cols[i] - cols[i - 1])
	check(cols.all(func(c: float) -> bool: return (c < 19.4 or c > 32.6) and absf(c - 45.0) >= 0.6)
		and gaps.all(func(g: float) -> bool: return g <= SkywayBuilder.COLUMN_EVERY + 0.01 or g > 12.0),
		"skyway columns stand clear of the side street's road and the lamp post, at most %.0f m apart elsewhere: %s" % [SkywayBuilder.COLUMN_EVERY, cols])
	await _drop_street(lv)
	# A strong tailwind slants the rain in from behind: just inside the skyway's near end he is wet,
	# wetter than as far inside an awning's end, and a few metres further in he is dry again.
	street["wind"] = [[0.0, 0.6], [1.0, 0.6]]
	lv = await _street_with(street)
	var edge := await _bare_exposure(lv, 31.0)
	var deep := await _bare_exposure(lv, 36.0)
	var awning := await _bare_exposure(lv, 101.0)
	check(edge > 0.3 and edge > awning + 0.2 and deep < 0.05,
		"slanted rain gets in at a skyway's end: 1 m in %.2f (an awning's %.2f), 6 m in %.2f" % [edge, awning, deep])
	await _drop_street(lv)


## A street's `camera` replaces the camera tunables for it; the rain box grows with the view.
func _test_street_camera() -> void:
	var cam := {"distance": 11.0, "height": 3.2, "fov": 55.0, "pitch": 6.0, "lead": 3.0}
	var lv := await _street_with({"camera": cam})
	lv._update_camera(1.0)
	var c := lv.camera
	var p: Player = lv.player
	check(is_equal_approx(c.fov, 55.0) and absf(c.position.z - (Tun.f("player_z") + 11.0)) < 0.01
		and absf(c.position.y - 3.2) < 0.01 and is_equal_approx(c.rotation.x, deg_to_rad(6.0)),
		"the street's camera is the one it asks for: fov %.0f, z %.2f, y %.2f, pitch %.1f" % [c.fov, c.position.z, c.position.y, rad_to_deg(c.rotation.x)])
	for i in 120:
		lv._update_camera(1.0 / 30.0)
	check(absf(c.position.x - (p.position.x + 3.0)) < 0.2, "and leads the walker by its own lead: %.2f" % (c.position.x - p.position.x))
	check(lv.in_frame(c.position.x + 8.0, Tun.f("player_z")), "the wider view keeps 8 m either side of its centre in frame")
	var v: Vector2 = lv.rain_fx.view_scale()
	check(v.x > 1.3 and v.y > 0.0, "the rain box widens (x%.2f) and rises (+%.1f m) to fill the wider view" % [v.x, v.y])
	await _drop_street(lv)
	lv = await _street_with({})
	check(lv.rain_fx.view_scale() == Vector2(1.0, 0.0) and lv.rain_fx._rain.amount == (7000 if Game.settings.get("low_quality", false) else 16000),
		"a street without a camera override keeps the default rain box and drop count")
	await _drop_street(lv)


## The glass city's lot styles build from the level data alone, with a skyline and the retro kit's inn.
func _test_modern_lots() -> void:
	var d := {"id": "_modern_test", "length": 70.0, "aesthetic": "modern", "neon": 0.0,
		"lots": [
			{"x": 0.0, "w": 10.0, "style": "glass_tower", "cover": "none", "floors": 12, "sign": "AERO"},
			{"x": 10.0, "w": 12.0, "style": "lobby", "cover": "none", "floors": 10, "sign": "TERMINAL"},
			{"x": 22.0, "w": 14.0, "style": "plaza", "cover": "none", "floors": 6},
			{"x": 40.0, "w": 8.0, "style": "inn", "cover": "awning", "floors": 4, "sign": "HOTEL"}],
		"crossings": [{"x": 36.0, "w": 4.0}], "skyways": [{"x0": 0.0, "x1": 22.0}]}
	var root := Node3D.new()
	add_child(root)
	var lb := LevelBuilder.new()
	lb.build(root, d)
	var curtains := 0
	var skylines := 0
	for n in root.get_children():
		var mi := n as MeshInstance3D
		var path: String = (mi.material_override as ShaderMaterial).shader.resource_path if mi and mi.material_override is ShaderMaterial else ""
		curtains += int(path.ends_with("curtain_wall.gdshader"))
		skylines += int(path.ends_with("skyline.gdshader"))
	check(curtains >= 4, "a glass tower, a lobby, its flank beside the plaza and the side street's far end draw curtain walls (%d meshes)" % curtains)
	check(skylines == 2, "the skyline behind them is one mesh, the plaza's tower in the haze another (%d)" % skylines)
	check(lb.inn_door_x > 40.0 and lb.inn_door_x < 48.0, "the inn still sets the door on a modern street: x %.1f" % lb.inn_door_x)
	check(lb.lit_windows.size() >= 2, "lit lobbies light the pavement (%d)" % lb.lit_windows.size())
	root.queue_free()
	await _frames(2)


# --- helicopters (Skyway Terminal) ------------------------------------------------------------------

const HELIS := {"helicopters": [{"x": 40.0, "dir": -1}, {"x": 100.0, "dir": 1, "speed": 7.0, "hover_x": 130.0, "hover_s": 3.0}]}


## The share of the walker's body the rotor wash reaches at x, umbrella `open` and `tilt`, at level time t.
func _rotor(x: float, open: float, tilt: float, t: float) -> float:
	await _place(x, open, tilt)
	level.elapsed = t
	return level.player._rotor_exposure()


func _ground_flights(hc: Helicopter) -> void:
	for f: Dictionary in hc.flights:
		if f["node"]:
			f["node"].queue_free()
	hc.flights.clear()
	level.camera_pull = 0.0
	await _idle_frames(2)


## Rides the bot (or the lazy bot) through one helicopter pass from x: entry 0 is launched `lead`
## seconds early so its wash meets him under the Bijou arcade. Returns what the pass did to him.
func _rotor_pass(hc: Helicopter, x: float, lead: float, lazy: bool) -> Dictionary:
	await _ground_flights(hc)
	var p: Player = level.player
	await _place(x, 0.0)
	p.wet = 0.0
	p.stamina = Tun.f("stamina_max")
	p.speed = Tun.f("walk_speed")
	p.state = Player.State.WALK
	p.stats["wet_rotor"] = 0.0
	Game.debug_lazy = lazy
	var f := hc.launch(0, level.elapsed - lead)
	var out := {"rested_in_it": false, "open_in_it": 1.0, "pulled": false}
	p.set_physics_process(true)
	var t := 0.0
	while level.elapsed < f["t0"] + f["end"] and t < 14.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		if level.rotor_at(p.position.x, level.elapsed) > 0.0:
			out["open_in_it"] = minf(out["open_in_it"], p.open)
			out["rested_in_it"] = out["rested_in_it"] or p.state == Player.State.STOPPED and p.open < 0.9
		out["pulled"] = out["pulled"] or level.camera_pull == Helicopter.PULL
	p.set_physics_process(false)
	Game.debug_lazy = false
	await _idle_frames(2)
	out["wet"] = p.stats["wet_rotor"]
	out["pull_after"] = level.camera_pull
	return out


## Skyway Terminal's helicopters. Each flight is a pure function of the level clock from its launch,
## so Level.rotor_at predicts it; its wash drives the rain in under any cover, and only the open
## canopy straight above him keeps it off; outside the footprint nothing reaches him. The bot opens
## up ahead of it and gets through dry, and a resume past a trigger skips that helicopter.
func _test_helicopters() -> void:
	level = await _street_with(HELIS)
	var p: Player = level.player
	_unhook_defeat(p)
	var hc: Helicopter = level.helicopters
	check(hc != null and hc.entries.size() == 2 and hc.flights.is_empty() and hc.next_x() == 40.0,
		"the street has two helicopters and none flies before the walker reaches one")
	if hc == null:
		await _drop_street(level)
		return
	var arcade := -1.0
	var awning := -1.0
	for lot in level.data["lots"]:
		var mid: float = float(lot["x"]) + float(lot["w"]) * 0.5
		if lot["cover"] == "arcade" and lot["w"] >= 6.0 and arcade < 0.0:
			arcade = mid
		if lot["cover"] == "awning" and not lot.has("tears") and lot["w"] >= 5.0 and mid > 30.0 and awning < 0.0:
			awning = mid

	# The flight, from ahead at the default speed: where it is and when its wash reaches a spot.
	var f := hc.launch(0, 10.0)
	check(is_equal_approx(hc.x_at(f, 10.0), 40.0 + Helicopter.START_OFF)
		and is_equal_approx(hc.x_at(f, 15.0), 40.0 + Helicopter.START_OFF - 5.0 * Helicopter.SPEED),
		"from ahead it comes in %d m past its trigger and flies toward him at %.0f m/s" % [Helicopter.START_OFF, Helicopter.SPEED])
	var t_over := hc.time_over(f, arcade)
	check(level.rotor_at(arcade, t_over) == 1.0 and level.rotor_at(arcade, t_over - 2.0) == 0.0 and level.rotor_at(arcade, t_over + 2.0) == 0.0,
		"its wash is on a spot as it passes over (t=%.1f) and not 2 s either side" % t_over)
	var lead := Helicopter.WASH_REACH / Helicopter.SPEED
	check(absf(level.rotor_eta(arcade, t_over - 2.0) - (2.0 - lead)) < 0.02 and level.rotor_eta(arcade, t_over) == 0.0
		and is_inf(level.rotor_eta(arcade, t_over + 2.0)), "rotor_eta counts down to the wash, is 0 in it and INF once it has gone over")
	var shut := await _rotor(arcade, 0.0, 0.0, t_over)
	var rain := p._rain_exposure()
	check(rain < 0.05 and shut > 0.95, "under the arcade the rain can't reach him (%.2f), the wash soaks him with the umbrella shut (%.2f)" % [rain, shut])
	if awning > 0.0:
		var aw := await _rotor(awning, 0.0, 0.0, hc.time_over(f, awning))
		check(aw > 0.95, "... and under an awning (%.2f)" % aw)
	var up := await _rotor(arcade, 1.0, 0.0, t_over)
	check(up < 0.1, "the canopy open and upright keeps the wash off: %.2f" % up)
	p.gun.armed = true
	p.gun.shots = 0.0
	p._rotor_exposure(1.0)
	check(is_equal_approx(p.gun.shots, 0.15), "rotor wash refills the open umbrella even under the arcade")
	p.gun.armed = false
	var tilted := await _rotor(arcade, 1.0, Tun.f("umbrella_max_tilt"), t_over)
	check(tilted > 0.3, "tilted fully over, it lets the wash in: %.2f" % tilted)
	var beside := await _rotor(arcade + Helicopter.WASH_REACH + 1.0, 0.0, 0.0, t_over)
	check(beside == 0.0, "a step outside the footprint nothing reaches him: %.2f" % beside)
	# The open canopy fights the downdraught: stamina drains faster in the wash than out of it.
	await _place(arcade, 1.0)
	p.state = Player.State.WALK
	Game.debug_tilt = 0.0
	var drop := []
	for at in [t_over, t_over + 3.0]:
		p.stamina = 80.0
		for i in 30:
			level.elapsed = at
			p._physics_process(1.0 / 60.0)
		drop.append(80.0 - p.stamina)
	Game.debug_tilt = NAN
	check(absf(drop[0] - drop[1] - Tun.f("stamina_drain_rotor") * 0.5) < 0.2,
		"open in the wash, stamina drains %.1f a second more" % ((drop[0] - drop[1]) * 2.0))

	# From behind, with a hover: it stops over hover_x for hover_s, then flies on.
	var g := hc.launch(1, 0.0)
	var t_h := hc.time_over(g, 130.0)
	check(is_equal_approx(hc.x_at(g, 0.0), 100.0 - Helicopter.START_OFF) and absf(hc.x_at(g, t_h + 1.5) - 130.0) < 0.001
		and level.rotor_at(130.0, t_h + 2.9) == 1.0 and hc.x_at(g, t_h + 6.0) > 131.0,
		"from behind it hovers over 130 for 3 s and flies on")
	# What is drawn is where gameplay says it is.
	await _ground_flights(hc)
	var live := hc.launch(0, level.elapsed - 4.0)
	await _idle_frames(3)
	var node: Node3D = live["node"]
	check(node != null and absf(node.position.x - hc.x_at(live, level.elapsed)) < 0.15,
		"the helicopter is drawn where rotor_at puts it (%.2f vs %.2f)" % [node.position.x if node else NAN, hc.x_at(live, level.elapsed)])

	# The bots open up ahead of the wash, hold the canopy upright through it and never rest in it.
	var start := arcade - 8.0
	var bot := await _rotor_pass(hc, start, 6.0, false)
	check(bot["wet"] < 1.0 and bot["open_in_it"] > 0.9 and not bot["rested_in_it"],
		"the bot meets the wash with the umbrella up and gets through dry: wet %.2f, least open %.2f in it" % [bot["wet"], bot["open_in_it"]])
	check(bot["pulled"] and bot["pull_after"] == 0.0, "the camera eases out while it passes and back in once it has gone")
	check(level._seen.has("rotor"), "the first one shows its hint")
	var lazy := await _rotor_pass(hc, start, 6.0, true)
	check(lazy["wet"] > 4.0, "with the umbrella shut under the same arcade the wash wets him %.1f" % lazy["wet"])
	await _drop_street(level)

	# A checkpoint resume (or --start-x) past a trigger leaves that helicopter out.
	Game.debug_start_x = 41.0
	level = await _street_with(HELIS)
	Game.debug_start_x = -1.0
	check(level.helicopters._next == 1 and level.helicopters.next_x() == 100.0, "starting past the first trigger skips that helicopter")
	await _drop_street(level)
	level = load("res://src/level/level.tscn").instantiate()
	add_child(level)
	await _frames(5)
	level.player.set_physics_process(false)


# --- Skyway Terminal ------------------------------------------------------------------------------

## The street itself: seventh from Main Street toward the city, so armed; it opens once Rocket Row is
## walked; it is played from further back; most of it is under cover; and every set piece is on it:
## the skyways, five helicopters, Fairweather in his slicker, his three men and two drive-bys.
func _test_skyway_terminal() -> void:
	Game.current_level = "skyway_terminal"
	if is_instance_valid(level):
		level.queue_free()
	await _frames(2)
	level = load("res://src/level/level.tscn").instantiate()
	add_child(level)
	await _frames(5)
	var p: Player = level.player
	p.set_physics_process(false)
	p.speed = 0.0
	_unhook_defeat(p)
	var d: Dictionary = level.data
	check(Game.street_number("skyway_terminal") == 7 and p.gun.armed, "Skyway Terminal is street 7 and armed")
	check(level.cam("distance") > Tun.f("camera_distance") + 2.0 and is_equal_approx(level.camera.fov, float(d["camera"]["fov"])),
		"it is played from further back (%.1f m, fov %.0f)" % [level.cam("distance"), level.camera.fov])
	# Share of the walking line under a skyway or an awning: the street is meant to be mostly dry.
	var covered := 0
	var n := 0
	var x := 0.05
	while x < level.end_x:
		n += 1
		var under: bool = d["skyways"].any(func(s: Dictionary) -> bool: return x >= float(s["x0"]) and x < float(s["x1"]))
		if not under:
			under = d["lots"].any(func(l: Dictionary) -> bool:
				return l.get("cover", "none") == "awning" and x >= float(l["x"]) and x < float(l["x"]) + float(l["w"]))
		covered += 1 if under else 0
		x += 0.1
	check(float(covered) / n >= 0.6, "at least 60%% of the street is under cover: %.0f%%" % (100.0 * covered / n))
	check(level.helicopters != null and level.helicopters.entries.size() == 5
		and level.helicopters.entries.any(func(e: Dictionary) -> bool: return not is_nan(float(e["hover_x"]))),
		"five helicopters, one of them hovering")
	var door_x := float(d["courier"]["door_x"])
	check(level.courier != null and level.courier.slicker and door_x < level.end_x - 50.0
		and d["props"].any(func(pr: Dictionary) -> bool: return pr["id"] == "revolving_door" and is_equal_approx(float(pr["x"]), door_x)),
		"Fairweather in his slicker, going in at the terminal's revolving door, well short of the hotel")
	# The tail is out in the rain in places: hanging back costs something.
	var tail_open := 0.0
	x = float(d["courier"]["appear_x"])
	while x < door_x:
		if not d["skyways"].any(func(s: Dictionary) -> bool: return x >= float(s["x0"]) and x < float(s["x1"])):
			tail_open += 0.1
		x += 0.1
	check(tail_open >= 20.0, "the tail crosses open sky, not one long skyway: %.1f m" % tail_open)
	# The passengers in the galleries are the street's passers-by, not stand-ins.
	var walkers := level.find_children("*", "Node3D", true, false).filter(func(n: Node) -> bool:
		return n.get_script() == preload("res://src/level/skyway_walkers.gd"))
	var peds: Array = []
	for w: Node in walkers:
		peds.append_array(w.get_children())
	check(not peds.is_empty() and peds.all(func(n: Node) -> bool:
		return n.has_method("set_walking") and n.get("umbrella") == false),
		"%d passengers walk the galleries, each a passer-by model, umbrella left behind" % peds.size())
	check(level.henchmen != null and level.henchmen.men.size() == 3 and level.drive_bys != null,
		"three of his men and the drive-bys")
	# Every downpipe stands clear of every man's reach, so a walker bracing for a jet is never in a stream.
	var close: Array = []
	for g in level.gutters:
		for m in level.henchmen.men:
			if absf(float(g) - float(m.x)) < level.henchmen.RANGE + 1.0:
				close.append([g, m.x])
	check(close.is_empty(), "no downpipe within a man's reach: %s" % [close])

	var r := Run.new("right", Game.start_node)
	r.completed = [Game.start_node, "arcade_lane", "neon_junction", "telstar_parade", "atomic_avenue", "rocket_row"]
	r.current_node = "rocket_row"
	var run_was := Game.run
	Game.run = r
	check(not Game.is_soon("skyway_terminal") and Game.can_select("skyway_terminal"), "the map opens Skyway Terminal once Rocket Row is walked")
	r.completed.pop_back()
	r.current_node = "atomic_avenue"
	check(not Game.can_select("skyway_terminal"), "... and not before")
	Game.run = run_was
	var hud := preload("res://src/ui/hud.gd")
	check(hud.fail_line("skyway_terminal", &"shot") == "Right through the lapels." and hud.fail_line("skyway_terminal", &"lost") != ""
		and hud.fail_line("skyway_terminal", &"made") != "", "Skyway Terminal's fail lines")
	var node: Dictionary = Game.nodes["skyway_terminal"]
	check(String(node["outro"][-1]).contains("The Zenith") and Game.is_soon("the_zenith"), "the outro points on to The Zenith, still to come")
	level.queue_free()
	await _frames(2)
	Game.current_level = "main_street"



# --- squalls (Long Lane) -----------------------------------------------------------------------------

const SQUALLS := [{"x": 61.0, "dur": 3.0}, {"x": 120.0}]


## Main Street with gusts, and its 5 m vacant lot at 63.5 under trees (cover "trees").
func _squall_street() -> Level:
	var lots: Array = Game.level_data("main_street")["lots"].duplicate(true)
	for lot in lots:
		if is_equal_approx(float(lot["x"]), 63.5):
			lot["cover"] = "trees"
	return await _street_with({"squalls": SQUALLS, "lots": lots})


## The share of the walker's body the trees' shower reaches at x, umbrella `open` and `tilt`, at level time t.
func _shower(x: float, open: float, tilt: float, t: float) -> float:
	await _place(x, open, tilt)
	level.elapsed = t
	return level.player._shower_exposure()


func _calm(sq: Squall) -> void:
	for g: Dictionary in sq.gusts:
		if g["fx"]:
			for n: Node in g["fx"].values():
				n.queue_free()
	sq.gusts.clear()
	await _idle_frames(2)


## Walks the bot (lazy: umbrella shut) from under the awning at 59 through the trees, letting the
## first squall trigger as he passes 61 the way it does in play. Returns what the gust did to him.
func _gust_pass(sq: Squall, lazy: bool, human := false) -> Dictionary:
	await _calm(sq)
	sq._next = 0
	var p: Player = level.player
	await _place(59.0, 0.0)
	p.wet = 0.0
	p.stamina = Tun.f("stamina_max")
	p.speed = Tun.f("walk_speed")
	p.state = Player.State.WALK
	p.stats["wet_shower"] = 0.0
	level._seen.erase("gust")
	Game.debug_lazy = lazy
	Game.debug_human = human
	var out := {"least_open": 1.0, "rested": false, "in_it": 0.0, "most_tilt": 0.0}
	p.set_physics_process(true)
	var t := 0.0
	while t < 10.0 and p.position.x < 70.0:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		if level.under_trees(p.position.x) and level.gust_at(p.position.x, level.elapsed) > 0.0:
			out["in_it"] += get_physics_process_delta_time()
			out["least_open"] = minf(out["least_open"], p.open)
			out["most_tilt"] = maxf(out["most_tilt"], absf(p.tilt))
			out["rested"] = out["rested"] or p.state == Player.State.STOPPED
	p.set_physics_process(false)
	Game.debug_lazy = false
	Game.debug_human = false
	out["wet"] = p.stats["wet_shower"]
	out["launched"] = sq.gusts.size() == 1
	out["hinted"] = level._seen.has("gust")
	return out


## Long Lane's squalls. Each gust is a pure function of the level clock from its trigger, so
## Level.gust_at predicts it; in it the rain slants, the trees shed their water on whoever is under
## them (only the open canopy straight above keeps it off) and an open umbrella costs stamina and is
## shoved about. The foliage thrashes by its x, the bots open up upright ahead of it under trees, and
## a resume past a trigger skips that gust.
func _test_squalls() -> void:
	level = await _squall_street()
	var p: Player = level.player
	_unhook_defeat(p)
	var sq: Squall = level.squalls
	check(sq != null and sq.entries.size() == 2 and sq.gusts.is_empty() and sq.next_x() == 61.0 and level.tree_spans == [[63.5, 68.5]],
		"the street has two squalls, none blowing before the walker reaches one, and one lot of trees")
	if sq == null:
		await _drop_street(level)
		return
	# Something for the gust to thrash: trees whose shader has the `gust` uniform, and a node without one.
	var sh := Shader.new()
	sh.code = "shader_type spatial;\nuniform float gust = 0.0;\nuniform float gust_dir = 0.0;\nvoid fragment() { ALBEDO = vec3(gust); }\n"
	var shared := ShaderMaterial.new()
	shared.shader = sh
	var trees: Array[MeshInstance3D] = []
	for x in [66.0, 100.0]:
		var tree := MeshInstance3D.new()
		tree.mesh = BoxMesh.new()
		tree.material_override = shared
		tree.position = Vector3(x, 5.0, 0.5)
		tree.add_to_group(&"foliage")
		level.world.add_child(tree)
		trees.append(tree)
	var plain := Node3D.new()
	plain.add_to_group(&"foliage")
	level.world.add_child(plain)

	# The gust, from ahead (the street has no wind): it sets off START_OFF upwind of its trigger and
	# its front reaches each spot at SPEED; there it blows for `dur`.
	var g := sq.launch(0, 10.0)
	var arrive := 10.0 + (61.0 + Squall.START_OFF - 66.0) / Squall.SPEED
	check(g["dir"] == -1.0 and level.gust_at(66.0, arrive - 0.05) == 0.0 and level.gust_at(66.0, arrive + Squall.RISE + 0.1) == 1.0
		and level.gust_at(66.0, arrive + 2.6) > 0.0 and level.gust_at(66.0, arrive + 2.6) < 1.0 and level.gust_at(66.0, arrive + 3.05) == 0.0,
		"its front reaches x 66 at t=%.2f, blows full there within %.1f s and dies away by 3 s on" % [arrive, Squall.RISE])
	check(absf(level.gust_eta(66.0, arrive - 1.0) - 1.0) < 0.001 and level.gust_eta(66.0, arrive + 1.0) == 0.0
		and is_inf(level.gust_eta(66.0, arrive + 3.5)) and level.gust_at(61.0 + Squall.START_OFF + 1.0, arrive) == 0.0,
		"gust_eta counts down to it, is 0 in it and INF once it has gone; nothing blows upwind of where it set off")
	level.elapsed = arrive + 1.0
	var slant := -Vector3(Tun.f("gust_wind") * 0.9, -1.0, 0.0).normalized().x   # the gust's wind alone, from ahead
	check(level.wind(66.0, false) == 0.0 and absf(level.wind(66.0) + Tun.f("gust_wind")) < 0.001 and absf(level.rain_dir(66.0).x - slant) < 0.01 and slant < -0.3,
		"in it the wind blows %.1f from ahead and the rain slants hard" % Tun.f("gust_wind"))

	# The trees' shower: only under the trees, only in the gust; only the canopy straight above keeps it off.
	var t_full := arrive + 1.0
	var shut := await _shower(66.0, 0.0, 0.0, t_full)
	var up := await _shower(66.0, 1.0, 0.0, t_full)
	var tilted := await _shower(66.0, 1.0, Tun.f("umbrella_max_tilt"), t_full)
	check(shut > 0.95 and up < 0.1 and tilted > 0.3,
		"under the trees the gust shakes their water down on him: shut %.2f, open upright %.2f, tilted over %.2f" % [shut, up, tilted])
	var calm := await _shower(66.0, 0.0, 0.0, arrive - 0.5)
	var awning := await _shower(61.0, 0.0, 0.0, 10.0 + Squall.START_OFF / Squall.SPEED + 1.0)
	check(calm == 0.0 and awning == 0.0, "nothing falls before the gust (%.2f) or under the awning beside the trees in it (%.2f)" % [calm, awning])

	# An open canopy in the gust fights it: stamina drains faster, and it is shoved over the way it blows.
	await _place(66.0, 1.0)
	p.state = Player.State.WALK
	p.wet = 0.0
	Game.debug_tilt = 0.0
	var drop := []
	var kick := []
	var sturdy_was: int = Game.run.upgrades[&"sturdy"]
	for case in [[t_full, 0], [t_full + 20.0, 0], [t_full, 3]]:
		Game.run.upgrades[&"sturdy"] = case[1]
		p.stamina = 80.0
		p.gust_kick = 0.0
		p.gust_droop = 0.0
		for i in 30:
			level.elapsed = case[0]
			p._physics_process(1.0 / 60.0)
		drop.append(80.0 - p.stamina)
		kick.append(p.gust_kick)
	Game.run.upgrades[&"sturdy"] = sturdy_was
	Game.debug_tilt = NAN
	check(absf(drop[0] - drop[1] - Tun.f("stamina_drain_gust") * 0.5) < 0.2,
		"open in the gust, stamina drains %.1f a second more" % ((drop[0] - drop[1]) * 2.0))
	check(kick[0] < -0.15 and kick[1] == 0.0 and kick[2] < 0.0 and kick[2] > kick[0] * 0.5,
		"the gust shoves the canopy back toward him (%.2f rad), Sturdy Frame holds it steadier (%.2f)" % [kick[0], kick[2]])
	p.wet = 0.0

	# The trees thrash by their own x: the one in the gust, not the one beyond it; each has its own material.
	sq._extra = 0.0
	level.elapsed = t_full
	await _idle_frames(1)
	var m0 := trees[0].material_override as ShaderMaterial
	var m1 := trees[1].material_override as ShaderMaterial
	check(m0 != shared and m0 != m1 and float(m0.get_shader_parameter("gust")) > 0.8 and float(m1.get_shader_parameter("gust")) < 0.01
		and float(m0.get_shader_parameter("gust_dir")) == -1.0,
		"the tree in the gust thrashes (%.2f), the one past it doesn't (%.2f)" % [float(m0.get_shader_parameter("gust")), float(m1.get_shader_parameter("gust"))])
	sq._extra = 0.0
	level.elapsed = t_full + 20.0
	await _idle_frames(1)
	check(float(m0.get_shader_parameter("gust")) < 0.01, "and it is still once the gust has gone")

	# The bots: the gust triggers as he passes 61 and meets him under the trees.
	var bot := await _gust_pass(sq, false)
	check(bot["launched"] and bot["hinted"] and bot["in_it"] > 1.0, "the walker sets the gust off, it shows its hint and meets him under the trees (%.1f s)" % bot["in_it"])
	check(bot["wet"] < 1.0 and bot["least_open"] > 0.9 and bot["most_tilt"] < 0.1 and not bot["rested"],
		"the bot meets it with the umbrella up and upright, not tilted into the slanting rain (%.2f rad): the shower wets him %.2f, least open %.2f in it"
		% [bot["most_tilt"], bot["wet"], bot["least_open"]])
	var human := await _gust_pass(sq, false, true)
	check(human["wet"] < 1.5, "the human bot too, a reaction time late: %.2f" % human["wet"])
	var lazy := await _gust_pass(sq, true)
	check(lazy["wet"] > 6.0, "with the umbrella shut the trees' shower wets him %.1f" % lazy["wet"])
	await _drop_street(level)

	# A checkpoint resume (or --start-x) past a trigger leaves that gust out.
	Game.debug_start_x = 62.0
	level = await _squall_street()
	Game.debug_start_x = -1.0
	check(level.squalls._next == 1 and level.squalls.next_x() == 120.0, "starting past the first trigger skips that gust")
	await _drop_street(level)
	level = load("res://src/level/level.tscn").instantiate()
	add_child(level)
	await _frames(5)
	level.player.set_physics_process(false)


# --- Long Lane: Fairweather's quiet car and the runners (on a copy of The Bypass) -------------

## A copy of The Bypass with `extra` merged in (a null value drops that key), as the level under test.
func _lane_with(extra: Dictionary) -> Level:
	if is_instance_valid(level):
		level.queue_free()
		await _frames(2)
	var d: Dictionary = Game.level_data("the_bypass")
	d.merge(extra, true)
	for k in extra:
		if extra[k] == null:
			d.erase(k)
	var path := OS.get_temp_dir().path_join("dgw_lane_%d.json" % OS.get_process_id())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(d))
	f.close()
	Game.nodes["_lane_test"] = {"name": "Lane Test", "file": path}
	Game.current_level = "_lane_test"
	level = load("res://src/level/level.tscn").instantiate()
	add_child(level)
	await _frames(5)
	level.player.set_physics_process(false)
	_unhook_defeat(level.player)
	return level


func _drop_lane() -> void:
	level.queue_free()
	await _frames(2)
	DirAccess.remove_absolute(Game.nodes["_lane_test"]["file"])
	Game.nodes.erase("_lane_test")
	Game.current_level = "main_street"
	Game.checkpoint = {}


func _bypass_open_x() -> float:
	for lot in Game.level_data("the_bypass")["lots"]:
		if lot["style"] == "forecourt":
			return float(lot["x"]) + float(lot["w"]) * 0.5
	return -1.0


## One pass of drive-by entry `i` with the walker held at x, his canopy open and tilted `tilt` (of
## full): when it was first heard and the camera began to pull out, against its first splash; what
## the bots were told before it was heard; the bot's tilt either side of that; and what it cost.
func _quiet_pass(x: float, i: int, tilt: float) -> Dictionary:
	var p: Player = level.player
	var db: DriveBy = level.drive_bys
	db._next = db._queue.size()   # nothing sets off by itself while the walker is held past every x
	await _place(x, 1.0, tilt * Tun.f("umbrella_max_tilt"))
	p.jet_kick = 0.0
	p.speed = 0.0
	var splash_was: float = p.stats["wet_splash"]
	var hit_was: float = p.stats["wet_hit"]
	db._next = i
	db._begin()
	db._next = db._queue.size()
	var out := {"heard_t": -1.0, "pull_t": -1.0, "splash_t": -1.0, "told_early": false, "coming_heard": true, "bot_early": 1.0,
		"bot_heard": 1.0, "look": 0.0, "jet": false, "hint": level._seen.has("drive_by"),
		"beams": db._beams.any(func(b: SpotLight3D) -> bool: return b.visible), "hat": db._car.driver.visible,
		"fairweather": db._fairweather != null and db._fairweather.visible}
	var t := 0.0
	while db.phase != DriveBy.Phase.AWAY and t < 12.0:
		await get_tree().process_frame
		var dt := get_process_delta_time()
		t += dt
		if out["heard_t"] < 0.0 and db._hiss.playing:
			out["heard_t"] = t
		if out["pull_t"] < 0.0 and level.camera_pull > 0.0:
			out["pull_t"] = t
		if out["splash_t"] < 0.0 and not db.splashes.is_empty():
			out["splash_t"] = t
		var tl: float = p._autopilot(dt)[2]
		if out["heard_t"] < 0.0:
			out["told_early"] = out["told_early"] or db.coming() or db.brace() != 0.0
			out["bot_early"] = minf(out["bot_early"], tl)
		elif out["splash_t"] < 0.0:
			out["coming_heard"] = out["coming_heard"] and db.coming()
			out["bot_heard"] = minf(out["bot_heard"], tl)
		if absf(db.position.x + DriveBy.CAR.DRIVER.x - x) < 0.6:
			out["look"] = db._look
		out["jet"] = out["jet"] or db.jet != null
	out["away"] = db.phase == DriveBy.Phase.AWAY
	await get_tree().create_timer(1.2).timeout
	out["splash"] = p.stats["wet_splash"] - splash_was
	out["shot"] = p.stats["wet_hit"] - hit_was
	return out


## A quiet drive-by with Fairweather at the wheel and no passenger: no headlights, no sound, no hint
## and no camera pull while it comes up out of shot; the first sound is the tyre hiss 0.6 to 0.8 s
## before a low splash from beside that the canopy can't keep off whichever way it tilts; he turns
## to watch the walker as he passes, and it drives on with no shot. The bots aren't told of it until
## the hiss. A plain entry on the same street still warns as before.
func _test_quiet_drive_by() -> void:
	var open_x := _bypass_open_x()
	await _lane_with({"drive_bys": [{"x": 2.0, "quiet": true, "shot": false, "driver": "slicker"}, {"x": 3.0}],
		"attackers": null})
	var db: DriveBy = level.drive_bys
	check(db._queue.size() == 2 and db._queue[0]["quiet"] and not db._queue[0]["shot"] and db._queue[0]["slicker"]
		and not db._queue[1]["quiet"] and db._queue[1]["shot"] and not db._queue[1]["slicker"],
		"drive_bys take quiet, shot and driver")
	seed(11)
	var up := await _quiet_pass(open_x, 0, 0.0)
	check(not up["beams"] and not up["hat"] and up["fairweather"] and not up["hint"],
		"a quiet car comes with its headlights off, no hint, and Fairweather at the wheel")
	var lead: float = up["splash_t"] - up["heard_t"]
	check(up["heard_t"] > 0.8 and lead > 0.55 and lead < 0.85,
		"nothing is heard until its tyres hiss %.2f s before the splash" % lead)
	check(up["pull_t"] >= up["heard_t"],
		"the camera holds until the hiss (it eases out %.2f s before the splash)" % (up["splash_t"] - up["pull_t"]))
	check(not up["told_early"] and up["coming_heard"] and up["bot_early"] > -0.5 and up["bot_heard"] > -0.5,
		"the bots are told nothing before the hiss, then that it is coming; they don't tilt into a sheet no tilt keeps off (%.2f, %.2f)" % [up["bot_early"], up["bot_heard"]])
	check(absf(up["look"]) > 1.0, "Fairweather turns to watch the walker as he draws level (%.2f rad)" % up["look"])
	check(not up["jet"] and up["away"] and up["shot"] == 0.0, "no passenger and no shot: it drives on")
	var back := await _quiet_pass(open_x, 0, -0.7)
	var fwd := await _quiet_pass(open_x, 0, 0.85)
	print("  quiet splash: upright %.1f, tilted back %.1f, forward %.1f" % [up["splash"], back["splash"], fwd["splash"]])
	check(up["splash"] > 5.0 and back["splash"] > 2.5 and fwd["splash"] > 2.5,
		"its low sheet gets in under the canopy upright (%.1f), tilted back (%.1f) or forward (%.1f)" % [up["splash"], back["splash"], fwd["splash"]])
	await get_tree().create_timer(2.5).timeout
	var plain := await _quiet_pass(open_x, 1, 0.0)
	check(plain["beams"] and plain["hat"] and not plain["fairweather"] and plain["hint"] and plain["heard_t"] < 0.1
		and plain["pull_t"] < 0.1 and plain["jet"],
		"a plain entry still comes lit and heard from out of shot, with its hint, the pull and the passenger's shot")
	await get_tree().create_timer(2.5).timeout
	await _drop_lane()


## One runner, entry `i`, with the walker held at x, canopy open and tilted `tilt` (of full).
func _runner_pass(x: float, i: int, tilt: float, stop_on_landing := false) -> Dictionary:
	var p: Player = level.player
	var rn: Node = level.runners
	rn._next = rn._queue.size()   # nothing sets off by itself while the walker is held past every x
	await _place(x, 1.0, tilt * Tun.f("umbrella_max_tilt"))
	p.jet_kick = 0.0
	p.speed = 0.0
	await _seconds(1.0)   # the camera catches up with the walker set down here
	var hit_was: float = p.stats["wet_hit"]
	var out := {"threat_before": rn.threat(), "in_frame_t": -1.0, "glint_t": -1.0, "glint_s": 0.0, "amount": 0.0,
		"fired_ahead": 0.0, "bot_back": 1.0, "bot_fwd": -1.0, "gone_t": -1.0, "landed_t": -1.0, "raise_t": -1.0}
	rn._begin(i)
	out["out_of_shot"] = not level.in_frame(rn.position.x, rn.LANE_Z, 0.0)
	await _idle_frames(2)
	out["steps"] = rn._steps.playing
	out["threat"] = rn.threat()
	var t := 0.0
	while rn.on() and t < 10.0:
		await get_tree().process_frame
		var dt := get_process_delta_time()
		t += dt
		if out["in_frame_t"] < 0.0 and level.in_frame(rn.position.x, rn.LANE_Z, 0.0):
			out["in_frame_t"] = t
		if out["glint_t"] < 0.0 and rn.jet != null:
			out["glint_t"] = t
			out["glint_s"] = rn.jet.glint_s
			out["amount"] = rn.jet.amount
		if rn.jet != null and is_instance_valid(rn.jet) and rn.jet.phase == WaterJet.Phase.TRAVEL and out["fired_ahead"] == 0.0:
			out["fired_ahead"] = rn.position.x - x
		if out["landed_t"] < 0.0 and rn.jet != null and (not is_instance_valid(rn.jet) or rn.jet.phase == WaterJet.Phase.SPENT):
			out["landed_t"] = t
			if stop_on_landing:
				break
		var tl: float = p._autopilot(dt)[2]
		if rn.position.x < x - 1.0:
			out["bot_back"] = minf(out["bot_back"], tl)
		elif rn.jet != null:
			out["bot_fwd"] = maxf(out["bot_fwd"], tl)
		if out["raise_t"] < 0.0 and rn.brace():
			out["raise_t"] = t
	out["gone_t"] = t if not rn.on() else -1.0
	out["threat_after"] = rn.threat()
	if stop_on_landing:
		return out
	await get_tree().create_timer(1.0).timeout
	out["shot"] = p.stats["wet_hit"] - hit_was
	return out


## A runner sprints up from behind out of shot with only his footsteps to warn of him, fires one
## quick telegraphed jet back at the walker once just past him, and runs on out of shot. The bots
## hear him from the first footstep (never before) and tilt toward him. The walker's shot can soak
## him; an entry's `hit` and `hint` are his own; a shot that soaks the walker fails as SHOT; a
## resume past his x skips him.
func _test_runners() -> void:
	var open_x := _bypass_open_x()
	await _lane_with({"runners": [{"x": 2.0}, {"x": 3.0, "hit": 10.0, "hint": "Here he comes."}, {"x": 4.0}],
		"attackers": null, "drive_bys": null})
	var rn: Node = level.runners
	check(rn != null and rn._queue.size() == 3 and not rn.on() and not rn.visible, "three runners, none on before the walker reaches one")
	seed(5)
	var up := await _runner_pass(open_x, 0, 0.0)
	check(not up["threat_before"] and up["out_of_shot"] and up["steps"] and up["threat"],
		"he starts out of shot behind, his footsteps the first sign, and only then do the bots know of him")
	check(up["in_frame_t"] > 0.6 and up["in_frame_t"] < 1.3, "he runs into the frame %.2f s after his first footstep" % up["in_frame_t"])
	check(absf(up["glint_s"] - 0.3) < 0.01 and up["fired_ahead"] > 2.0 and up["fired_ahead"] < 3.2,
		"a 0.3 s glint, and the shot leaves as he is %.1f m past the walker" % up["fired_ahead"])
	check(absf(up["amount"] - Tun.f("wet_runner_hit")) < 0.01 and up["shot"] > Tun.f("wet_runner_hit") * 0.6,
		"upright, his jet (wet_runner_hit %.0f) lands: %.1f" % [Tun.f("wet_runner_hit"), up["shot"]])
	check(up["bot_back"] > -0.5 and up["bot_fwd"] > 0.8 and absf(up["glint_t"] - up["raise_t"]) < 0.05,
		"the bots hold the canopy up as he comes (%.2f) and tilt toward him from the glint (%.2f)" % [up["bot_back"], up["bot_fwd"]])
	check(up["gone_t"] > 0.0 and up["gone_t"] < 6.0 and not up["threat_after"] and not rn.visible,
		"he runs on out of the right of the frame and is gone (%.1f s)" % up["gone_t"])
	check(level._seen.has("runner"), "the first one shows the runner hint")
	var fwd := await _runner_pass(open_x, 0, 0.85)
	var back := await _runner_pass(open_x, 0, -0.85)
	print("  runner jet: upright %.1f, tilted forward %.1f, back %.1f (fired %.1f m ahead)" % [up["shot"], fwd["shot"], back["shot"], up["fired_ahead"]])
	check(fwd["shot"] < up["shot"] * 0.5 and back["shot"] > up["shot"] * 0.8,
		"tilted forward the canopy stops it (%.1f against %.1f upright); tilted back, it doesn't (%.1f)" % [fwd["shot"], up["shot"], back["shot"]])
	var own := await _runner_pass(open_x, 1, 0.0)
	check(absf(own["amount"] - 10.0) < 0.01, "an entry's hit is his own: %.0f" % own["amount"])
	# The walker's shot soaks him like any of their men: he gives up and the run is over.
	await _place(open_x, 1.0)
	rn._begin(2)
	await _idle_frames(2)
	var man: NpcBody = rn.man
	check(man.wettable() and WetBody.of_level(level).has(man), "he is a body the walker's shot can wet")
	man.soak(man.wet_max(), &"shot")
	await _idle_frames(3)
	check(not rn.on() and rn.man != man and man.get_parent() == level, "soaked, he gives up and the run is over")
	var p: Player = level.player
	p.wet = Tun.f("wet_max") - 3.0
	await _runner_pass(open_x, 0, 0.0, true)
	p._physics_process(1.0 / 60.0)
	check(p.state == Player.State.DEFEATED and p.fail_cause == &"shot", "a runner's jet that soaks him fails as SHOT: %s" % p.fail_cause)
	p.state = Player.State.WALK
	p.wet = 0.0
	await get_tree().create_timer(2.5).timeout
	# A resume past the first runner's x skips him.
	level.queue_free()
	await _frames(2)
	Game.debug_start_x = 2.5
	level = load("res://src/level/level.tscn").instantiate()
	add_child(level)
	Game.debug_start_x = -1.0
	await _frames(3)
	level.player.set_physics_process(false)
	check(level.runners._next == 1, "starting past the first runner's x skips him")
	await _drop_lane()


# --- trees as cover and the country (Long Lane / The County Road) ----------------------------------

## A lot with `cover: "trees"` on any street: the crown lets tree_leak of the rain through to a walker
## with the umbrella shut and none past the open umbrella. A lot whose style draws no tree still gets
## TreeCover's crown, and the rain's cover map thins the drops beneath it.
func _test_tree_cover() -> void:
	var lots: Array = Game.level_data("main_street")["lots"].duplicate(true)
	var tx := -1.0
	for l: Dictionary in lots:
		if is_equal_approx(float(l["x"]), 63.5):
			l["cover"] = "trees"
			tx = float(l["x"]) + float(l["w"]) * 0.5
	level = await _street_with({"lots": lots})
	var lv: Level = level
	check(tx > 0.0 and lv.under_trees(tx) and not lv.under_trees(tx - 10.0), "Level.under_trees knows the tree lot at x %.1f" % tx)
	var shut := await _place(tx, 0.0)
	check(absf(shut - Tun.f("tree_leak")) < 0.03, "under a tree with the umbrella shut, tree_leak of the rain gets through: exposure %.2f" % shut)
	var opened := await _place(tx, 1.0)
	check(opened < 0.01, "under a tree with the umbrella open none does: exposure %.3f" % opened)
	var bare := await _place(43.5, 0.0)
	check(bare > 0.95, "an open lot elsewhere is still open sky: exposure %.2f" % bare)
	check(lv.builder.tree_covers.size() == 1 and not lv.player.sheltered, "a vacant lot with cover trees gets TreeCover's crown; a crown isn't shelter to rest under")
	var foliage := get_tree().get_nodes_in_group(TreeCover.FOLIAGE_GROUP)
	var shaken := foliage.filter(func(n: Node) -> bool:
		var mi := n as MeshInstance3D
		var sm := mi.material_override as ShaderMaterial if mi else null
		return sm != null and sm.shader.get_shader_uniform_list().any(func(u: Dictionary) -> bool: return u["name"] == "gust"))
	check(not foliage.is_empty() and shaken.size() == foliage.size(), "every foliage node has its own material with a gust uniform (%d)" % foliage.size())
	var cm: Array = lv.builder.cover_map()
	var img: Image = (cm[0] as ImageTexture).get_image()
	var rect: Vector4 = cm[1]
	var px := int((tx - rect.x) * LevelBuilder.COVER_RES)
	var c := img.get_pixel(px, int((1.6 - rect.y) * LevelBuilder.COVER_RES_Z))
	var c_cam := img.get_pixel(px, int((8.0 - rect.y) * LevelBuilder.COVER_RES_Z))
	check(is_equal_approx(c.g, LevelBuilder.COVER_TREE) and is_equal_approx(c.r, TreeCover.UNDERSIDE) and is_equal_approx(c_cam.g, LevelBuilder.COVER_TREE),
		"the rain's cover map marks the crown over the path and out to the camera (G %.1f, R %.2f)" % [c.g, c.r])
	await _drop_street(lv)


## Every country lot style builds; cover sits where the docs say; behind the hedge is field the rain
## falls on; the pub's door is 4 m into its lot; the awning table has styles for a country street.
func _test_country_build() -> void:
	var d := {"id": "_country_test", "length": 90.0, "aesthetic": "country", "neon": 0.0, "wind": [[0, 0.1], [1, 0.1]],
		"lots": [
			{"x": 0.0, "w": 6.0, "style": "bus_shelter", "cover": "shelter"},
			{"x": 6.0, "w": 8.0, "style": "hedge", "cover": "none"},
			{"x": 14.0, "w": 12.0, "style": "tree", "cover": "trees"},
			{"x": 26.0, "w": 8.0, "style": "field_gate", "cover": "none"},
			{"x": 34.0, "w": 6.0, "style": "stone_wall", "cover": "none"},
			{"x": 40.0, "w": 12.0, "style": "barn", "cover": "barn"},
			{"x": 52.0, "w": 4.0, "style": "lychgate", "cover": "shelter"},
			{"x": 56.0, "w": 8.0, "style": "cottage", "cover": "porch", "floors": 1},
			{"x": 70.0, "w": 12.0, "style": "inn", "cover": "porch", "sign": "THE PLOUGH", "floors": 1}],
		"crossings": [{"x": 64.0, "w": 6.0}],
		"props": [{"id": "milestone", "x": 8.0}, {"id": "signpost", "x": 36.0}, {"id": "milk_churn_stand", "x": 30.0}]}
	var root := Node3D.new()
	root.position = Vector3(0.0, 0.0, -600.0)   # well clear of anything else in the physics world
	add_child(root)
	var lb := LevelBuilder.new()
	lb.build(root, d)
	await _frames(3)
	check(is_equal_approx(lb.inn_door_x, 74.0), "the pub's door is 4 m into its lot, like the kit inn's: x %.1f" % lb.inn_door_x)
	var space := root.get_world_3d().direct_space_state
	var up := func(x: float, mask: int) -> float:
		var q := PhysicsRayQueryParameters3D.create(Vector3(x, 1.5, -600.0 + 1.6), Vector3(x, 30.0, -600.0 + 1.6), mask)
		q.hit_from_inside = true
		var hit := space.intersect_ray(q)
		return hit["position"].y if hit else INF
	var cover := Player.COVER_MASK
	var got := [up.call(3.0, cover), up.call(10.0, cover), up.call(20.0, cover), up.call(20.0, TreeCover.LAYER), up.call(46.0, cover),
		up.call(54.0, cover), up.call(60.0, cover), up.call(58.2, cover), up.call(74.0, cover)]
	check(absf(got[0] - CountryBuilder.SHELTER_Y) < 0.05 and is_inf(got[1]) and is_inf(got[2]) and absf(got[3] - TreeCover.UNDERSIDE) < 0.05
		and absf(got[4] - CountryBuilder.BARN_Y) < 0.05 and absf(got[5] - CountryBuilder.SHELTER_Y) < 0.05,
		"shelter, barn and lychgate are cover over the path, the hedge and the tree's crown are not: %s" % [got.slice(0, 6)])
	check(absf(got[6] - CountryBuilder.PORCH_Y) < 0.05 and is_inf(got[7]) and absf(got[8] - CountryBuilder.PORCH_Y) < 0.05,
		"a cottage's porch covers its door and not the rest of the front, and the pub's covers its door: %s" % [got.slice(6)])
	var own := CountryBuilder.porch_span({"x": 0.0, "w": 10.0, "style": "cottage", "porch": [0.5, 9.5]})
	var pub := CountryBuilder.porch_span({"x": 0.0, "w": 12.0, "style": "inn"})
	check(is_equal_approx(own[0], 0.5) and is_equal_approx(own[1], 9.5) and is_equal_approx(pub[0], 2.7) and is_equal_approx(pub[1], 5.3),
		"porch spans: a lot's own, else 2.6 m on the door: %s %s" % [own, pub])
	var cm: Array = lb.cover_map()
	var img: Image = (cm[0] as ImageTexture).get_image()
	var rect: Vector4 = cm[1]
	var at := func(x: float, z: float) -> Color:
		return img.get_pixel(int((x - rect.x) * LevelBuilder.COVER_RES), int((z - rect.y) * LevelBuilder.COVER_RES_Z))
	check(is_zero_approx(at.call(10.0, -2.5).b) and absf(at.call(10.0, -0.5).b - CountryBuilder.HEDGE_H) < 0.01
		and at.call(60.0, -2.5).b > 20.0 and is_zero_approx(at.call(30.0, -0.5).b),
		"behind the hedge is field the rain falls on, it lands on the hedge top and in the gate's gap, a cottage hides it")
	check(is_equal_approx(at.call(3.0, 1.6).g, LevelBuilder.COVER_SHELL) and is_equal_approx(at.call(20.0, 1.6).g, LevelBuilder.COVER_TREE),
		"in the cover map the shelter's roof is a shell and the tree a crown")
	var foliage := root.find_children("*", "MeshInstance3D", true, false).filter(func(n: Node) -> bool: return n.is_in_group(TreeCover.FOLIAGE_GROUP))
	var hedge_bits := foliage.filter(func(n: Node) -> bool: return float(n.get_meta("x0")) >= 6.0 and float(n.get_meta("x1")) <= 14.0)
	check(hedge_bits.size() >= 2 and hedge_bits.all(func(n: Node) -> bool: return float(n.get_meta("x1")) - float(n.get_meta("x0")) <= CountryBuilder.HEDGE_PIECE + 0.01),
		"a hedge is in pieces of up to %.0f m so a gust moves it piecewise (%d in 8 m)" % [CountryBuilder.HEDGE_PIECE, hedge_bits.size()])
	var country_styles: Array = LevelBuilder.AWNING_STYLES.keys().filter(func(k: String) -> bool:
		var aes: Array = LevelBuilder.AWNING_STYLES[k]["aesthetics"]
		return aes.is_empty() or aes.has("country"))
	check(country_styles.size() >= 4, "the awning table has styles for a country street: %s" % [country_styles])
	root.queue_free()
	await _frames(2)


# --- the suburbs (aesthetic "suburban") -----------------------------------------------------------------

## Every suburban lot style builds; the bus shelter's and the hall porch's cover is CountryBuilder's,
## the overbridge's is its own and covers the street out past the camera; a house is no cover; street
## trees bring TreeCover's crown and sway in a gust; the pub's door is 4 m into its lot; the awning
## table has styles for a suburban street; the same lot styles on another street are left to the kit.
func _test_suburban_build() -> void:
	var d := {"id": "_suburb_test", "length": 140.0, "aesthetic": "suburban", "neon": 0.0, "wind": [[0, 0.1], [1, 0.1]],
		"lots": [
			{"x": 0.0, "w": 6.0, "style": "shop_lit", "cover": "awning", "sign": "MILK BAR", "awning_color": "green", "floors": 0},
			{"x": 6.0, "w": 14.0, "style": "house", "cover": "trees", "state": "lived", "drive": "left", "car": "sedan"},
			{"x": 20.0, "w": 12.0, "style": "house", "cover": "none", "state": "boarded", "walls": "weatherboard", "fence": "hedge", "drive": "none", "sign": "SOLD"},
			{"x": 32.0, "w": 4.0, "style": "bus_shelter", "cover": "shelter"},
			{"x": 36.0, "w": 10.0, "style": "vacant_block", "cover": "none", "thin": 1.0},
			{"x": 46.0, "w": 16.0, "style": "flats", "cover": "none", "floors": 2, "sign": "SUNNYSIDE"},
			{"x": 62.0, "w": 14.0, "style": "park", "cover": "trees"},
			{"x": 76.0, "w": 10.0, "style": "church_hall", "cover": "porch", "sign": "HALL"},
			{"x": 86.0, "w": 9.0, "style": "overbridge", "cover": "bridge"},
			{"x": 95.0, "w": 12.0, "style": "house", "cover": "none", "state": "empty", "drive": "right", "car": "wreck", "thin": 0.6},
			{"x": 113.0, "w": 8.0, "style": "inn", "cover": "awning", "sign": "ROYAL HOTEL", "awning_color": "green", "floors": 1}],
		"crossings": [{"x": 107.0, "w": 6.0}],
		"features": [{"type": "sun", "x": 36.0, "w": 10.0}],
		"props": [{"id": "lamp_post", "x": 4.0}, {"id": "power_pole", "x": 28.0}, {"id": "lamp_post", "x": 52.0, "lamp": "out"},
			{"id": "lamp_post", "x": 75.0, "lamp": "flicker"}]}
	var root := Node3D.new()
	root.position = Vector3(0.0, 0.0, -800.0)   # well clear of anything else in the physics world
	add_child(root)
	var lb := LevelBuilder.new()
	lb.build(root, d)
	await _frames(3)
	check(is_equal_approx(lb.inn_door_x, 117.0), "the suburban pub's door is 4 m into its lot, like the kit inn's: x %.1f" % lb.inn_door_x)
	var space := root.get_world_3d().direct_space_state
	var up := func(x: float, mask: int, z := 1.6) -> float:
		var q := PhysicsRayQueryParameters3D.create(Vector3(x, 1.5, -800.0 + z), Vector3(x, 30.0, -800.0 + z), mask)
		q.hit_from_inside = true
		var hit := space.intersect_ray(q)
		return hit["position"].y if hit else INF
	var cover := Player.COVER_MASK
	var got := [up.call(34.0, cover), up.call(81.0, cover), up.call(77.0, cover), up.call(90.5, cover), up.call(90.5, cover, 8.0),
		up.call(26.0, cover), up.call(13.0, cover), up.call(13.0, TreeCover.LAYER), up.call(69.0, TreeCover.LAYER)]
	check(absf(got[0] - CountryBuilder.SHELTER_Y) < 0.05 and absf(got[1] - CountryBuilder.PORCH_Y) < 0.05 and is_inf(got[2]),
		"the bus shelter and the hall's porch at its door are cover (CountryBuilder's), the rest of the hall front isn't: %s" % [got.slice(0, 3)])
	check(absf(got[3] - SuburbanBuilder.BRIDGE_Y) < 0.05 and absf(got[4] - SuburbanBuilder.BRIDGE_Y) < 0.05,
		"the overbridge is cover over the footpath and on over the road: %s" % [got.slice(3, 5)])
	check(is_inf(got[5]) and is_inf(got[6]) and absf(got[7] - TreeCover.UNDERSIDE) < 0.05 and absf(got[8] - TreeCover.UNDERSIDE) < 0.05,
		"a house is open sky; street trees over a house and a park are TreeCover's crown, not full cover: %s" % [got.slice(5)])
	check(lb.tree_covers.size() == 2, "each trees lot gets one crown, not the suburb's and LevelBuilder's both (%d)" % lb.tree_covers.size())
	var foliage := root.find_children("*", "MeshInstance3D", true, false).filter(func(n: Node) -> bool: return n.is_in_group(TreeCover.FOLIAGE_GROUP))
	var shaken := foliage.filter(func(n: Node) -> bool:
		var sm := (n as MeshInstance3D).material_override as ShaderMaterial
		return sm != null and sm.shader.get_shader_uniform_list().any(func(u: Dictionary) -> bool: return u["name"] == "gust") and n.has_meta("x0"))
	var on_strip := foliage.filter(func(n: Node) -> bool:
		return absf((n as Node3D).global_position.z + 800.0 - SuburbanBuilder.TREE_Z) < 0.2 and float(n.get_meta("x0")) >= 6.0 and float(n.get_meta("x1")) <= 20.01)
	check(foliage.size() >= 6 and shaken.size() == foliage.size(), "street trees, park trees, shrubs, hedges and long grass all sway in a gust (%d of %d)" % [shaken.size(), foliage.size()])
	check(on_strip.size() >= 1, "the house's street tree stands in the front garden, behind the walker (%d)" % on_strip.size())
	check(lb.lit_windows.size() >= 3, "a lived-in house, the flats and the pub show lit windows (%d)" % lb.lit_windows.size())
	var dw := SuburbanBuilder.driveways(lb)
	check(dw.size() == 2 and dw[0][0] > 6.0 and dw[0][1] < 10.0 and dw[1][0] > 103.0, "driveways cross the nature strip at each carport: %s" % [dw])
	var cm: Array = lb.cover_map()
	var img: Image = (cm[0] as ImageTexture).get_image()
	var rect: Vector4 = cm[1]
	var at := func(x: float, z: float) -> Color:
		return img.get_pixel(int((x - rect.x) * LevelBuilder.COVER_RES), int((z - rect.y) * LevelBuilder.COVER_RES_Z))
	check(is_equal_approx(at.call(90.5, 1.6).g, LevelBuilder.COVER_HIDE) and is_equal_approx(at.call(90.5, 10.0).g, LevelBuilder.COVER_HIDE)
		and is_equal_approx(at.call(34.0, 1.6).g, LevelBuilder.COVER_SHELL) and is_zero_approx(at.call(26.0, 1.6).g),
		"in the cover map the overbridge hides the rain out to the camera, the shelter is a shell, a house front is open")
	var styles: Array = LevelBuilder.AWNING_STYLES.keys().filter(func(k: String) -> bool:
		var aes: Array = LevelBuilder.AWNING_STYLES[k]["aesthetics"]
		return LevelBuilder.AWNING_STYLES[k]["eras"].has("60s") and (aes.is_empty() or aes.has("suburban")))
	check(styles.size() >= 4 and styles.has("tin"), "the awning table has verandas for a suburban street: %s" % [styles])
	var other := LevelBuilder.new()
	other.data = {"aesthetic": "rundown"}
	check(not SuburbanBuilder.draws(other, "house") and not SuburbanBuilder.draws(other, "inn") and SuburbanBuilder.draws(lb, "inn"),
		"only a suburban street draws its own lots; elsewhere the kit's inn stays")
	root.queue_free()
	await _frames(2)


# --- Long Lane -------------------------------------------------------------------------------------

## Long Lane, street 7 toward the country: a rundown suburb with little real cover, where the street
## trees and the sun carry the walker and the gusts, the runners and Fairweather's quiet car wet him
## whatever he does. The map opens it after The Bypass; The County Road is still to come.
func _test_long_lane() -> void:
	Game.current_level = "long_lane"
	if is_instance_valid(level):
		level.queue_free()
	await _frames(2)
	level = load("res://src/level/level.tscn").instantiate()
	add_child(level)
	await _frames(5)
	var p: Player = level.player
	p.set_physics_process(false)
	p.speed = 0.0
	_unhook_defeat(p)
	var d: Dictionary = level.data
	check(Game.street_number("long_lane") == 7 and p.gun.armed and d["aesthetic"] == "suburban", "Long Lane is street 7, armed, in the suburbs")
	# The share of the walking line under full cover, under trees and in the sun.
	var full := 0
	var trees := 0
	var sun := 0
	var n := 0
	var x := 0.05
	while x < level.end_x:
		n += 1
		var lot: Dictionary = {}
		for l: Dictionary in d["lots"]:
			if x >= float(l["x"]) and x < float(l["x"]) + float(l["w"]):
				lot = l
		var cov: String = lot.get("cover", "none")
		if level.sun_zones.any(func(z: Array) -> bool: return x > z[0] and x < z[1]):
			sun += 1
		elif cov == "trees":
			trees += 1
		elif cov != "none":
			full += 1
		x += 0.1
	check(float(full) / n < 0.2 and float(trees) / n > 0.25 and float(sun) / n > 0.2,
		"little real cover (%.0f%%); street trees (%.0f%%) and the sun (%.0f%%) carry him" % [100.0 * full / n, 100.0 * trees / n, 100.0 * sun / n])
	check(level.tree_spans.size() >= 10 and level.under_trees(float(level.tree_spans[0][0]) + 1.0), "its trees are cover a walker can stand under")
	check(not is_nan(level.dry_falloff) and Player.dry_speed(Tun.f("dry_sun_rate"), 0.5, level.dry_falloff) > 5.0 * Player.dry_speed(Tun.f("dry_sun_rate"), 0.5),
		"the sun here dries a half-wet walker over five times as fast as elsewhere (%.2f/s against %.2f/s)"
		% [Player.dry_speed(Tun.f("dry_sun_rate"), 0.5, level.dry_falloff), Player.dry_speed(Tun.f("dry_sun_rate"), 0.5)])
	check(level.squalls != null and level.squalls.entries.size() == 3, "three gusts")
	check(level.runners != null and level.runners._queue.size() == 2, "two of their men run up from behind")
	var cars: Array = level.drive_bys._queue if level.drive_bys else []
	check(cars.size() == 3 and cars.all(func(c: Dictionary) -> bool: return c["quiet"] and not c["shot"] and c["slicker"]),
		"Fairweather's car comes three times, quiet, with him at the wheel and no shot")
	# Each runner's shot comes in a sun break, where turning the canopy to him costs no rain.
	for r: Dictionary in level.runners._queue:
		var shot_x := float(r["x"]) + 3.0
		check(level.rain_intensity(shot_x) == 0.0, "the runner from x %.0f fires as the walker walks in the sun" % float(r["x"]))

	var r := Run.new("left", Game.start_node)
	r.completed = [Game.start_node, "canal_row", "mill_road", "kiln_street", "viaduct_road", "the_bypass"]
	r.current_node = "the_bypass"
	var run_was := Game.run
	Game.run = r
	check(not Game.is_soon("long_lane") and Game.can_select("long_lane"), "the map opens Long Lane once The Bypass is walked")
	r.completed.pop_back()
	r.current_node = "viaduct_road"
	check(not Game.can_select("long_lane"), "... and not before")
	Game.run = run_was
	var hud := preload("res://src/ui/hud.gd")
	check(hud.fail_line("long_lane", &"shot") != "" and hud.fail_line("long_lane", &"wet") != "", "Long Lane's fail lines")
	var node: Dictionary = Game.nodes["long_lane"]
	check(String(node["outro"][-1]).contains("black car") and Game.is_soon("county_road"), "the outro leaves his car in the lane; The County Road is still to come")
	level.queue_free()
	await _frames(2)
	Game.current_level = "main_street"
	level = load("res://src/level/level.tscn").instantiate()
	add_child(level)
	await _frames(5)
	level.player.set_physics_process(false)


func _test_duel_pads() -> void:
	var pads := DuelInput.assign([-1, -1], [7, 3])
	check(pads == [3, 7] and DuelInput.assign(pads, [7, 9]) == [9, 7],
		"non-contiguous gamepad IDs keep their slots when one pad reconnects")
	# Synthetic events populate the per-device state without physical hardware.
	var moves := []
	for x: float in [0.3, 0.7, 1.0, 0.5, 0.1, -0.8]:
		var push := InputEventJoypadMotion.new()
		push.device = 9
		push.axis = JOY_AXIS_LEFT_X
		push.axis_value = x
		moves.append(DuelInput.join_event(push))
	check(moves == [[], [9, &"right"], [], [], [], [9, &"left"]], "a stick push is one move on a menu until it's let go: %s" % [moves])
	var first := DuelInput.new(0)
	var second := DuelInput.new(1)
	_pad_axis(JOY_AXIS_LEFT_X, -0.6, 3)
	_pad_axis(JOY_AXIS_LEFT_X, 1.0, 7)
	_pad_axis(JOY_AXIS_RIGHT_X, -1.0, 7)
	_pad_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0, 3)
	_pad_axis(JOY_AXIS_TRIGGER_LEFT, 1.0, 7)
	var fire := InputEventJoypadButton.new()
	fire.device = 7
	fire.button_index = JOY_BUTTON_RIGHT_SHOULDER
	fire.pressed = true
	Input.parse_input_event(fire)
	Input.flush_buffered_events()
	first.poll(1.0 / 60.0, pads[0])
	second.poll(1.0 / 60.0, pads[1])
	check(first.walk < 0.0 and first.walk > -1.0 and second.walk == 1.0 and first.tilt == 0.0 and second.tilt == -1.0,
		"left sticks walk independently without steering the umbrellas")
	check(first.open == 1.0 and first.hurry == 0.0 and not first.fire
		and second.open == 0.0 and second.hurry == 1.0 and second.fire, "RT, LT and RB stay on their own pads")
	for device in pads:
		for axis in [JOY_AXIS_LEFT_X, JOY_AXIS_RIGHT_X, JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]:
			_pad_axis(axis, 0.0, device)
	fire.pressed = false
	Input.parse_input_event(fire)
	Input.flush_buffered_events()


func _test_deathmatch() -> void:
	_test_duel_pads()
	if is_instance_valid(level):
		level.free()
	Game.gun_unlocked = false
	var menu := await _open_menu()
	check(_menu_button(menu, "Local deathmatch") == null, "no deathmatch on the menu before the gun is unlocked")
	menu.free()
	Game.gun_unlocked = true
	menu = await _open_menu()
	await _press(menu, "Local deathmatch")
	var join: Node = menu.find_children("*", "VBoxContainer", true, false).filter(
		func(n: Node) -> bool: return n.has_signal(&"started")).front()
	check(_menu_button(menu, "Main Street") == null, "local deathmatch opens on the join screen")
	join.handle(4, &"join")
	join.handle(DuelInput.KEYS_RIGHT, &"join")
	join.handle(DuelInput.KEYS_LEFT, &"join")
	check(join.seats == [4, DuelInput.KEYS_RIGHT], "the first two devices to join take P1 and P2; a third waits")
	join.handle(DuelInput.KEYS_RIGHT, &"left")
	check(join.seats == [DuelInput.KEYS_RIGHT, 4], "moving onto the other side swaps the players")
	join.handle(4, &"back")
	join.handle(DuelInput.KEYS_LEFT, &"join")
	join.handle(DuelInput.KEYS_LEFT, &"right")
	check(join.seats == [DuelInput.KEYS_RIGHT, DuelInput.KEYS_LEFT], "B drops a pad out and the free side can be taken")
	join.handle(DuelInput.KEYS_LEFT, &"join")
	await _frames(2)
	check(DuelInput.seats == [DuelInput.KEYS_RIGHT, DuelInput.KEYS_LEFT] and _menu_button(menu, "Main Street") != null,
		"with both in, confirming seats them and opens the street picker")
	var right_keys := DuelInput.new(0)
	_key(KEY_D, true)
	Input.flush_buffered_events()
	right_keys.poll(1.0)
	var with_d := right_keys.walk
	_key(KEY_D, false)
	_key(KEY_RIGHT, true)
	Input.flush_buffered_events()
	right_keys.poll(1.0)
	_key(KEY_RIGHT, false)
	Input.flush_buffered_events()
	check(with_d == 0.0 and right_keys.walk == 1.0, "P1 seated on the right keys walks with them, not the left keys")
	DuelInput.seats = [DuelInput.AUTO, DuelInput.AUTO]
	for id: String in Game.map_order():
		var button := _menu_button(menu, Game.nodes[id]["name"])
		check((button == null) == Game.is_soon(id), "deathmatch offers every built street only: " + id)
	menu.free()

	var was := Game.run
	Game.run = Run.new("left", "canal_row")
	Game.run.upgrades[&"pressure"] = 3
	var before := Game.run.to_dict().duplicate(true)
	Game.autopilot = false
	Game.deathmatch = true
	Game.checkpoint = {}
	Game.current_level = "main_street"
	var lv := Level.new()
	add_child(lv)
	var p := lv.player
	var q := lv.player2
	var start := Vector2(p.position.x, q.position.x)
	await _frames(5)
	check(start == lv.duel_spawns() and p.position.x == start.x and q.position.x == start.y
		and p.state == Player.State.STOPPED and q.state == Player.State.STOPPED,
		"two idle sticks hold both players where they started")
	check(p._rain_exposure() == 0.0 and q._rain_exposure() == 0.0 and start.y - start.x > 40.0,
		"both start under cover, well apart (%.1f, %.1f)" % [start.x, start.y])
	check(p.gun.armed and q.gun.armed and Run.UPGRADES.all(func(u: StringName) -> bool: return p.tier(u) == 0 and q.tier(u) == 0),
		"both players start armed with no upgrades, whatever the run has bought")
	check(lv.duel_camera.split and lv.cars.is_empty() and lv.checkpoints.is_empty(),
		"split views without traffic or campaign checkpoints")
	var cam := lv.duel_camera
	var width := get_viewport().get_visible_rect().size.x
	var left_x := cam.screen_point(p).x / width
	var right_x := cam.screen_point(q).x / width
	check(left_x > 0.0 and left_x < 0.4 and right_x > 0.6 and right_x < 1.0,
		"both start on screen, either side of the middle (%.2f, %.2f)" % [left_x, right_x])
	lv.hud._toggle_pause()
	var clock := lv.elapsed
	await _idle_frames(3)
	check(lv.elapsed == clock and _menu_button(lv.hud, "Change street") != null, "duel pause freezes the street")
	lv.hud._toggle_pause()
	_key(KEY_D, true)
	await _frames(20)
	_key(KEY_D, false)
	check(p.position.x > start.x and q.position.x == start.y,
		"player one moves without moving player two")
	_key(KEY_LEFT, true)
	await _frames(20)
	_key(KEY_LEFT, false)
	check(q.position.x < start.y, "player two can walk left independently")
	await _frames(21)
	p.set_physics_process(false)
	q.set_physics_process(false)
	p.position.x = 5.0
	q.position.x = lv.end_x
	await _idle_frames(45)
	check(cam.split and cam.screen_point(p).x < width * 0.5 and cam.screen_point(q).x > width * 0.5,
		"wide separation splits the view in street order")
	p.position.x = 7.0
	q.position.x = 6.0
	await _idle_frames(45)
	check(not cam.split and cam.screen_point(q).x < cam.screen_point(p).x, "crossing merges the cameras")
	p.position.x = lv.end_x
	await _idle_frames(45)
	check(cam.split and cam.screen_point(q).x < width * 0.5 and cam.screen_point(p).x > width * 0.5,
		"splitting after a crossover puts player two on the left")
	await _test_parcels(lv)
	# Fire through the actual input, pose, droplet collision and end-of-tick resolution.
	p.position.x = 6.0
	q.position.x = 9.0
	p.wet = 0.0
	q.wet = 0.0
	p.set_physics_process(true)
	q.set_physics_process(true)
	_key(KEY_E, true)
	_key(KEY_F, true)
	for i in 60:   # the first shot leaves as the shaft levels and can sail over; three that land would end the round
		if q.stats.wet_hit > 0.0:
			break
		await _frames(1)
	_key(KEY_F, false)
	check(q.stats.wet_hit > 0.0 and p.stats.wet_hit == 0.0, "a shot wets the opponent and spares its shooter")
	await _frames(30)
	q.wet = 0.0
	var clean := p.gun.fire()
	await _frames(30)
	_key(KEY_E, false)
	check(clean.given_to(q) > 0.36 * q.wet_max() and clean.given_to(q) <= 0.4 * q.wet_max() + 0.001,
		"a clean hit is worth 40%% (%.1f of %.0f)" % [clean.given_to(q), q.wet_max()])
	p.tiers[&"pressure"] = 1
	check(is_equal_approx(p.gun.fire().amount, 0.5 * q.wet_max()), "and 50% with a tier of pressure")
	p.tiers.clear()
	q.wet = 0.0
	p.gun.shots = p.gun.capacity()
	await _frames(40)
	_key(KEY_J, true)
	_key(KEY_O, true)
	await _frames(60)
	_key(KEY_O, false)
	_key(KEY_J, false)
	check(p.stats.wet_hit > 0.0, "player two can return fire to the left")
	# Hold the shield toward P1 with both walkers under cover, so rain cannot refill it.
	p.wet = 0.0
	q.wet = 0.0
	_key(KEY_E, true)
	_key(KEY_I, true)
	_key(KEY_J, true)
	await _frames(120)
	q.gun.shots = 0.0
	var before_shot := p.gun.shots
	var volley := p.gun.fire()
	await _frames(30)
	check(volley.stopped_by(q) > 0 and q.gun.shots > 0.1 and q.gun.shots <= 0.251
		and is_equal_approx(p.gun.shots, before_shot - 1.0),
		"blocking the other player's shot refills only the defender (%.3f shots)" % q.gun.shots)
	q.gun.shots = q.gun.capacity() - 0.01
	q.gun.collect(0.25)
	check(q.gun.shots == q.gun.capacity(), "a splash cannot overfill the umbrella")
	for k in [KEY_E, KEY_I, KEY_J]:
		_key(k, false)
	q.soak(q.wet_max(), &"shot")
	await _idle_frames(3)
	check(lv.finished and get_tree().paused and labels_of(lv.hud).has("PLAYER 1 WINS") and Game.duel_match.wins == [1, 0],
		"100% wet freezes the street and wins the other player the round")
	await _test_rounds(lv)
	get_tree().paused = false
	lv.free()
	await _test_storm()
	Game.duel_match = DuelMatch.new()

	for id in ["telstar_parade", "skyway_terminal", "long_lane"]:
		Game.current_level = id
		lv = Level.new()
		add_child(lv)
		await _frames(4)
		check(lv.cars.is_empty() and not lv.attackers and not lv.helicopters and not lv.henchmen
			and not lv.courier and not lv.drive_bys and not lv.runners and not lv.squalls
			and lv.phones.is_empty() and WetBody.of_level(lv).size() == 2, "no player-triggered encounters on " + id)
		check(maxf(lv.player._rain_exposure(), lv.player2._rain_exposure()) <= (Tun.f("tree_leak") + 0.001 if id == "long_lane" else 0.0),
			"both start sheltered on %s (under its trees on Long Lane)" % id)
		if id == "telstar_parade":
			var x := lv.player2.position.x
			var eta := lv.wash_eta(x, lv.elapsed)
			check(is_finite(eta) and lv.wash_at(x, lv.elapsed + eta + 0.01), "timed train wash still reaches player two")
			lv.player.soak(lv.player.wet_max(), &"shot")
			lv.player2.soak(lv.player2.wet_max(), &"shot")
			await _idle_frames(3)
			check(lv.finished and labels_of(lv.hud).has("DRAW") and Game.duel_match.wins == [0, 0]
				and _menu_button(lv.hud, "Play it again") != null, "both players soaked in the same tick draw, and nobody takes the round")
			get_tree().paused = false
		lv.free()
	check(Game.checkpoint.is_empty() and Game.run.to_dict() == before, "deathmatch leaves campaign progress alone")
	Game.deathmatch = false
	Game.autopilot = true
	Game.current_level = Game.start_node
	Game.run = was


## From P1's first round won: P2 picks, both start the next round with what they have kept, and a third win ends it.
func _test_rounds(lv: Level) -> void:
	var pick: DuelPick = lv.hud._pick
	var chosen := []
	for c: Dictionary in pick.picked.get_connections():
		pick.picked.disconnect(c["callable"])   # the street stays up for the checks below
	pick.picked.connect(func(u: StringName) -> void: chosen.append(u))
	DuelInput.seats = [DuelInput.KEYS_LEFT, DuelInput.KEYS_RIGHT]
	pick.handle(DuelInput.KEYS_RIGHT, &"join")
	check(chosen.is_empty(), "a press left over from the round picks nothing")
	pick._process(DuelPick.GRACE_S)
	pick.handle(DuelInput.KEYS_LEFT, &"right")
	pick.handle(DuelInput.KEYS_LEFT, &"join")
	check(pick.at == 0 and chosen.is_empty(), "the winner's keys can't pick for the loser")
	lv.hud._toggle_pause()
	_key(KEY_RIGHT, true)
	Input.flush_buffered_events()
	_key(KEY_RIGHT, false)
	check(pick.at == 0 and _menu_button(lv.hud, "Main menu") != null, "pausing over the pick holds it still")
	lv.hud._toggle_pause()
	check(get_tree().paused and pick.is_visible_in_tree(), "resuming goes back to the pick, street still frozen")
	await _idle_frames(2)
	_key(KEY_RIGHT, true)
	_key(KEY_ENTER, true)
	Input.flush_buffered_events()
	_key(KEY_RIGHT, false)
	_key(KEY_ENTER, false)
	check(chosen == [Run.UPGRADES[1]], "the loser's own keys choose and keep one: %s" % [chosen])
	DuelInput.seats = [DuelInput.AUTO, DuelInput.AUTO]
	Game.duel_match.keep(1, chosen[0] if chosen else Run.UPGRADES[1])

	get_tree().paused = false
	var next := Level.new()
	add_child(next)
	await _frames(3)
	check(next.player2.tier(Run.UPGRADES[1]) == 1 and Run.UPGRADES.all(func(u: StringName) -> bool: return next.player.tier(u) == 0),
		"the next round starts with the kept upgrade and none of the last one's parcels")
	next.player2.tiers[&"light"] = 2
	check(Game.duel_match.kept[1] == {Run.UPGRADES[1]: 1}, "a parcel's tier isn't kept past its round")
	Game._show_loading("main_street")
	var card := labels_of(Game._loading)
	Game.hide_loading()
	check(card.has("P1 starts with no upgrades\nP2 starts with Wide 1"), "the round's loading card lists what each has kept: %s" % [card])
	Game.duel_match.wins = [2, 1]
	next.player2.soak(next.player2.wet_max(), &"shot")
	await _idle_frames(3)
	check(Game.duel_match.winner() == 0 and labels_of(next.hud).has("PLAYER 1 WINS THE MATCH") and next.hud._pick == null
		and _menu_button(next.hud, "Rematch") != null, "a third round won takes the match and offers a rematch")
	check(labels_of(next.hud).any(func(t: String) -> bool: return t.contains("P2   100% wet   ·   Wide 1, Light 2")),
		"and its card lists what each finished with: %s" % [labels_of(next.hud)])
	get_tree().paused = false
	next.free()


## A round's storm on Main Street: it rises on time, and by its height nothing is dry or dries.
func _test_storm() -> void:
	Game.duel_match = DuelMatch.new()
	Game.current_level = "main_street"
	var lv := Level.new()
	add_child(lv)
	await _frames(3)
	var sun: float = (lv.sun_zones[0][0] + lv.sun_zones[0][1]) * 0.5
	var open_x: float = lv.parcels.lying.values()[0].position.x
	var rain := lv.rain_intensity(open_x)
	lv.elapsed = Tun.f("duel_storm_at_s") - 1.0
	lv._raise_storm()
	check(lv.storm == 0.0 and lv.rain_intensity(sun) == 0.0 and lv.dry_rate(sun, 0.0) > 0.0, "no storm for the first %d s" % int(Tun.f("duel_storm_at_s")))
	lv.elapsed = Tun.f("duel_storm_at_s") + Tun.f("duel_storm_rise_s") * 0.5
	lv._raise_storm()
	check(is_equal_approx(lv.storm, 0.5), "then it rises steadily")
	lv.elapsed += Tun.f("duel_storm_rise_s")
	lv._raise_storm()
	check(is_equal_approx(lv.rain_intensity(open_x), rain * Tun.f("duel_storm_rain")), "at its height the rain is %.1f times as heavy" % Tun.f("duel_storm_rain"))
	check(lv.rain_intensity(sun) > 0.0 and lv.dry_rate(sun, 0.0) == 0.0 and lv.sun_breaks.all(func(s: Array) -> bool: return s[0].light_energy == 0.0),
		"the sun has gone in, and it rains there too")
	await _frames(3)
	check(lv.player._rain_exposure() > 0.0, "and rain drives in under the awning P1 started below")
	lv.free()


func _test_parcels(lv: Level) -> void:
	var p := lv.player
	var q := lv.player2
	var dp := lv.parcels
	var out := dp.lying.values().map(func(n: Node3D) -> float: return n.position.x)
	check(out.size() == 3 and out.all(func(x: float) -> bool: return lv.rain_intensity(x) > 0.0 and not lv.is_covered(x)),
		"three parcels start out in the rain: %s" % [out])
	var u: StringName = dp.lying.keys()[0]
	var x: float = dp.lying[u].position.x
	q.position.x = x + 2.0
	p.position.x = x
	await _frames(2)
	check(p.tier(u) == 1 and q.tier(u) == 0 and not dp.lying.has(u), "walking over a parcel upgrades that player only: " + u)
	await _frames(30)
	check(lv.hud._drawer == [1.0, 0.0], "and pulls down that player's upgrades only: %s" % [lv.hud._drawer])
	await _frames(int(lv.hud.DRAWER_S * 60.0) + 10)
	check(lv.hud._drawer == [0.0, 0.0], "which go back up a few seconds later: %s" % [lv.hud._drawer])
	# Out of reach of everything, the street fills back up to its limit and no further.
	p.position.x = 1.0
	q.position.x = lv.end_x - 1.0
	await _frames(int(Tun.f("duel_parcel_every_s") * 60.0) + 5)
	check(dp.lying.size() == 3, "another lands within %d s" % int(Tun.f("duel_parcel_every_s")))
	await _frames(int(Tun.f("duel_parcel_every_s") * 60.0) + 5)
	check(dp.lying.size() == 3, "and never more than three lie about")
	var kind: StringName = dp.lying.keys()[0]
	p.tiers[kind] = DuelParcels.TIER_MAX
	p.position.x = dp.lying[kind].position.x
	await _frames(2)
	check(dp.lying.has(kind) and p.tier(kind) == DuelParcels.TIER_MAX, "a player with every tier leaves it for the other")
	p.tiers.clear()
	for up: StringName in [&"barrel", &"wide", &"light", &"sturdy", &"pressure"]:
		q.tiers[up] = 1
	check(q.gun.reach() > p.gun.reach() and Game.gun_range() == Tun.f("gun_range"), "a barrel lengthens only its owner's reach")
	q.tiers.clear()
	# Nothing left to pick up mid-test.
	for n: Node3D in dp.lying.values():
		n.queue_free()
	dp.lying.clear()
	dp.set_physics_process(false)


## Feature captions play on the street that introduces the feature on each side of the start, every
## time it is walked: a failed attempt or an earlier finish doesn't use them up. Other streets stay quiet.
func _test_lessons() -> void:
	var was := Game.run
	var lv := await _street_with({})
	for side in Run.DIRECTIONS:
		for attempt in ["first attempt", "retry", "replay"]:
			if attempt == "first attempt":
				Game.run = Run.new(side, Game.start_node)
			else:   # what a restart of the game would load
				Game.run = Run.from_dict(JSON.parse_string(JSON.stringify(Game.run.to_dict())), Game.nodes, Game.start_node)
			if attempt == "replay":
				Game.run.completed = Game.branch.keys()
			var wrong := []
			for id: String in Game.branch:
				if Game.branch[id] not in ["", side]:
					continue
				lv.level_id = id
				lv._seen.clear()
				for key: String in Level.INTRO_STREETS:
					lv.hud._hint_template = ""
					lv.teach_once(key, "Lesson.")
					if (lv.hud._hint_template == "Lesson.") != (id in Level.INTRO_STREETS[key]):
						wrong.append("%s:%s" % [id, key])
			check(wrong.is_empty(), "%s, %s: each feature is captioned on its introductory street only, wrong %s" % [side, attempt, wrong])
	lv.level_id = "atomic_avenue"
	lv._seen.clear()
	lv.teach_once("courier", "Once.")
	lv.hud._hint_template = ""
	lv.teach_once("courier", "Once.")
	check(lv.hud._hint_template == "", "a feature is captioned once per attempt")
	Game.run = was
	await _drop_street(lv)


# --- achievements -----------------------------------------------------------------------------

## Runs `body` as a player would play, on a throwaway save with nothing unlocked.
func _with_fresh_achievements(body: Callable) -> void:
	var real_path := Game.save_path
	var clear := func() -> void:
		Game.achievements.restore(null)
		Game.achievements._carried = []
	Game.save_path = OS.get_temp_dir().path_join("dgw_achievements_%d.json" % OS.get_process_id())
	Game.autopilot = false
	clear.call()
	await body.call()
	clear.call()
	DirAccess.remove_absolute(Game.save_path)
	Game.save_path = real_path
	Game.autopilot = true


func _toasts() -> Array:
	return labels_of(Game.achievements._toast) if Game.achievements._toast else []


## Soaked, splashed and dried on real streets.
func _test_achievements_on_street() -> void:
	await _with_fresh_achievements(func() -> void:
		var a := Game.achievements
		var lv := await _street_with({})
		var p: Player = lv.player
		var zone: Array = lv.sun_zones[0]
		p.position.x = (zone[0] + zone[1]) * 0.5
		p.open = 0.0
		p.wet = Tun.f("wet_max") * 0.95
		Game.debug_stop = 0.0
		await get_tree().physics_frame
		var secs := 0.0
		while p.wet > Tun.f("wet_max") * 0.5 and secs < 300.0:
			p._physics_process(1.0 / 60.0)
			secs += 1.0 / 60.0
		await _idle_frames(2)
		check(not a.unlocked.has(&"patient"), "drying from 95%% to %.0f%% isn't yet half" % (p.wet / Tun.f("wet_max") * 100.0))
		var half := p.wet
		var in_sun := p.position.x
		p.position.x = zone[1] + 1.0   # a step out of the sun ends the spell
		p._physics_process(1.0 / 60.0)
		p.position.x = in_sun
		for i in 2400:
			p._physics_process(1.0 / 60.0)
		await _idle_frames(2)
		check(p.wet < half and not a.unlocked.has(&"patient"), "two shorter spells don't add up")
		p.wet = Tun.f("wet_max") * 0.95
		secs = 0.0
		while p.wet > Tun.f("wet_max") * 0.44 and secs < 300.0:
			p._physics_process(1.0 / 60.0)
			secs += 1.0 / 60.0
		await _idle_frames(2)
		check(a.unlocked == [&"patient"], "drying off half at once unlocks it, after %.0f s in the sun: %s" % [secs, a.unlocked])
		Game.debug_stop = NAN
		await _drop_street(lv)

		lv = await _street_with({})
		lv.player.wet = Tun.f("wet_max") + 1.0
		lv.player._physics_process(1.0 / 60.0)
		await _idle_frames(2)
		check(lv.player.state == Player.State.DEFEATED and not a.unlocked.has(&"got_wet"), "getting soaked on the way isn't reaching shelter 100% wet")
		await _drop_street(lv)

		lv = await _street_with({})
		lv.player.position.x = lv.end_x
		lv.player.wet = Tun.f("wet_max") * 0.997
		lv.player.set_physics_process(true)
		for i in 1200:
			if a.unlocked.has(&"got_wet"):
				break
			await get_tree().physics_frame
		await _idle_frames(2)
		check(a.unlocked.has(&"got_wet") and _toasts().has("I GOT WET") and labels_of(lv.hud).has("100% wet"),
			"reaching shelter with the score card at 100%% wet unlocks and announces it: %s" % [_toasts()])
		await _drop_street(lv)

		lv = await _street_with({})
		lv.player.splash_done(Tun.f("wet_car_splash"))
		check(not a.unlocked.has(&"roadkill"), "a car's splash alone isn't roadkill")
		lv.player.run_over(1.0)
		await _seconds(Level.LIE_S + 0.5)
		check(a.unlocked.has(&"roadkill") and labels_of(lv.hud._overlay).has("ROADKILL")
			and preload("res://src/ui/hud.gd").CAR_LINES.any(func(l: String) -> bool: return labels_of(lv.hud._overlay).has(l)),
			"being hit by a car is, and brings up its own fail card: %s" % [labels_of(lv.hud._overlay) if lv.hud._overlay else []])
		await _drop_street(lv)
		var was := a.unlocked.duplicate()
		Game.load_game()
		check(a.unlocked.size() == was.size() and was.all(func(id: StringName) -> bool: return a.unlocked.has(id)),
			"unlocked achievements reload from the save: %s" % [a.unlocked])
		Game.reset_progress()
		Game.load_game()
		check(a.unlocked.size() == was.size(), "resetting progress keeps them"))


func _test_achievement_streak() -> void:
	await _with_fresh_achievements(func() -> void:
		var a := Game.achievements
		var streets := Game.map_order().filter(func(id: String) -> bool: return not Game.is_soon(id))
		var walk := func(id: String, wet: float, restarts := 0) -> void:
			a.street_started()
			a.street_finished({"id": id, "wet": wet, "restarts": restarts, "grade": "B", "time": 100.0, "par": 100.0}, {"exhaustions": 0})
		walk.call(streets[0], 0.6)
		walk.call(streets[0], 99.4)
		check(a.unlocked.is_empty(), "a street finished 1% wet isn't dry, nor one at 99% soaked")
		walk.call(streets[0], 0.4)
		check(a.unlocked == [&"dry"], "a street the score card calls 0% wet is")
		for i in range(1, 4):
			walk.call(streets[i], 30.0)
		walk.call(streets[1], 30.0)
		check(a.clean.size() == 4 and not a.unlocked.has(&"pro"), "replaying a street doesn't count twice: %s" % [a.clean])
		a.street_started()   # gives up on this one...
		walk.call(streets[4], 30.0)
		check(a.clean == [streets[4]] and not a.unlocked.has(&"pro"), "restarting a street starts the count again: %s" % [a.clean])
		walk.call(streets[0], 30.0, 1)
		check(a.clean.is_empty(), "a street finished from a checkpoint ends the count")
		for i in 4:
			walk.call(streets[i], 30.0)
		Game.save_game()
		Game.load_game()
		a.street_started()
		Game.load_game()     # quit in the middle of the fifth
		check(a.clean.is_empty(), "quitting in the middle of a street ends the count")
		a._carried = []
		for i in 4:
			walk.call(streets[i], 30.0)
		Game.save_game()
		Game.load_game()     # quit between streets
		walk.call(streets[4], 30.0)
		check(a.unlocked.has(&"pro"), "five in a row unlocks it, across a quit between streets"))


## What each of the others takes, one short of it and then enough.
func _test_achievement_feats() -> void:
	await _with_fresh_achievements(func() -> void:
		var a := Game.achievements
		var finish := func(changes: Dictionary) -> Array:
			a.restore(null)
			var got := {"id": "main_street", "wet": 30.0, "restarts": 0, "grade": "A", "time": 199.0, "par": 100.0, "exhaustions": 4}
			got.merge(changes, true)
			a.street_finished(got, got)
			return a.unlocked
		check(finish.call({"restarts": 7}).is_empty(), "an ordinary finish earns nothing: %s" % [a.unlocked])
		check(finish.call({"grade": "S"}) == [&"early"], "an S grade is early")
		check(finish.call({"time": 200.0}) == [&"fashionably_late"], "twice the par time is fashionably late")
		check(finish.call({"exhaustions": 5}) == [&"exhausted"], "running out of stamina 5 times is exhausted")
		check(finish.call({"restarts": 8}) == [&"stubborn"], "8 checkpoint restarts are stubborn")

		a.restore(null)
		var run_was: Run = Game.run
		Game.run = Run.new("left", run_was.current_node)
		Game.run.tokens = 1000
		for u: StringName in [&"sturdy", &"wide", &"light"]:
			for tier in 3:
				check(not a.unlocked.has(&"equipped"), "not yet fully equipped: %s" % [Game.run.upgrades])
				Game.buy_upgrade(u)
		check(a.unlocked == [&"equipped"], "every tier of the umbrella's three upgrades is equipped")
		Game.run = run_was

		a.restore(null)
		var lv := await _street_with({})
		level = lv
		var p: Player = lv.player
		_unhook_defeat(p)
		p.stamina = 0.01
		p.open = 1.0
		p.state = Player.State.WALK
		Game.debug_tilt = 0.0
		for i in 3:
			p._physics_process(1.0 / 60.0)
		Game.debug_tilt = NAN
		check(p.exhausted and p.stats["exhaustions"] == 1, "running out of stamina counts once: %s" % p.stats["exhaustions"])
		p.gun.armed = true
		await _place(162.6, 0.0)
		await _fire()
		var man := await _npc(p.gun.muzzle().x + 3.0)
		man.soak(man.wet_max() * 0.4, &"splash")
		await _fire()
		await _seconds(1.0)
		check(man.wettable() and not a.unlocked.has(&"armed"), "a shot that leaves him standing isn't armed (wet %.1f)" % man.wet)
		await _fire()
		await _seconds(1.0)
		check(a.unlocked.has(&"armed"), "soaking a man with the shot is")
		await _drop_street(lv))


## The ones for messing about: phones, standing still, failing the same way, the title screen.
func _test_achievement_jokes() -> void:
	await _with_fresh_achievements(func() -> void:
		var a := Game.achievements
		var fail := func(cause: StringName, id := "atomic_avenue") -> void: a.street_failed(id, cause, false, 0.5)
		for cause: StringName in [&"made", &"shot", &"lost", &"made", &"shot"]:
			fail.call(cause)
		fail.call(&"shot", "rocket_row")
		check(a.unlocked.is_empty() and a.caught == 2, "losing him in between starts the count again, other streets don't count: %d" % a.caught)
		Game.load_game()
		fail.call(&"made")
		check(a.unlocked == [&"slow_learner"], "caught on Atomic Avenue 3 times in a row, across a reload, is a slow learner")
		a.restore(null)
		a.street_failed("main_street", &"wet", true, 0.95)
		check(a.unlocked.is_empty(), "soaked 95% of the way along isn't so close")
		a.street_failed("main_street", &"wet", true, 0.96)
		check(a.unlocked == [&"so_close"], "soaked 96% of the way along is")

		a.restore(null)
		var lv := await _street_with({})
		var p: Player = lv.player
		p.position.x = lv.phones[0]["x"] + 0.5
		p.state = Player.State.WALK
		await _seconds(5.5)
		check(lv.phone_ringing(0, p.position.x) and a.unlocked.is_empty(), "a phone rings on while he is in front of it, walking")
		p.state = Player.State.STOPPED
		await _seconds(4.5)
		check(lv.phone_ringing(0, p.position.x) and a.unlocked.is_empty(), "stopping there for 4.5 s doesn't answer it")
		await _seconds(1.0)
		check(not lv.phone_ringing(0, p.position.x) and a.unlocked == [&"popular"], "5 s does, and it stops ringing")
		lv._still_s = Achievements.NOT_MOVING_S - 1.0
		p.state = Player.State.WALK
		await _idle_frames(2)
		p.state = Player.State.STOPPED
		await _seconds(1.5)
		check(not a.unlocked.has(&"not_moving"), "a step starts the 3 minutes again")
		lv._still_s = Achievements.NOT_MOVING_S - 1.0
		await _seconds(1.5)
		check(a.unlocked.has(&"not_moving"), "3 minutes standing still is not moving")
		await _drop_street(lv)

		var m := await _open_menu()
		m._outside.custom_step(Achievements.OUTSIDE_S - 30.0)
		check(not a.unlocked.has(&"outside"), "the title screen left up for under 10 minutes isn't outside")
		m._outside.custom_step(31.0)
		check(a.unlocked.has(&"outside"), "10 minutes is")
		m.free())


## Stands in for the GodotSteam singleton.
class FakeSteam extends Object:
	var status := 0
	var published: Array = Achievements.LIST.keys().map(func(id: StringName) -> String: return String(id))
	var earned: Array = []
	var stored := 0

	func steamInitEx(_app_id := 0, _embed_callbacks := false) -> Dictionary:
		return {"status": status, "verbal": ""}

	func getAchievement(id: String) -> Dictionary:
		return {"ret": published.has(id), "achieved": earned.has(id)}

	func setAchievement(id: String) -> bool:
		earned.append(id)
		return published.has(id)

	func storeStats() -> bool:
		stored += 1
		return true


## The game's own achievements show until Steam can show every one of them, then never.
func _test_achievements_on_steam() -> void:
	await _with_fresh_achievements(func() -> void:
		var a := Game.achievements
		var page_shown := func() -> bool:
			var m := await _open_menu()
			var on := _menu_button(m, "Achievements") != null
			m.free()
			return on
		a.connect_steam()
		check(a.in_game() and await page_shown.call(), "without Steam the main menu has an Achievements page")
		a.unlock(&"dry")
		var fake := FakeSteam.new()
		Engine.register_singleton("Steam", fake)
		fake.status = 2
		a.connect_steam()
		check(a.in_game(), "Steam not running: the game keeps its own")
		fake.status = 0
		fake.published.pop_back()
		a.connect_steam()
		check(a.in_game() and fake.earned.is_empty(), "achievements not all published on Steam: the game keeps its own")
		fake.published = Achievements.LIST.keys().map(func(id: StringName) -> String: return String(id))
		a.connect_steam()
		check(not a.in_game() and fake.earned == ["dry"] and fake.stored == 1, "once they are, Steam gets what was already unlocked: %s" % [fake.earned])
		check(not await page_shown.call(), "and the Achievements page is gone")
		var before := _toasts().size()
		a.unlock(&"pro")
		check(fake.earned == ["dry", "pro"] and fake.stored == 2 and _toasts().size() == before, "a new unlock goes to Steam with no toast")
		a.steam = null
		Engine.unregister_singleton("Steam")
		fake.free())
