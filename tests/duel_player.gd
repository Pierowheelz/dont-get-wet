extends SceneTree
## Local deathmatch walkers on a plain test street, without Level:
##   godot --headless --fixed-fps 60 --path . -s res://tests/duel_player.gd
## Prints ok / FAIL per check and exits 1 on any failure.

const PLAYER := "res://src/player/player.gd"
const CONTROLS := "res://src/core/duel_input.gd"


## Everything a Player asks of its level, on a flat street: rain everywhere, no wind, no hazards.
class TestStreet extends Node3D:
	var level_id := "duel_test"
	var end_x := 30.0
	var elapsed := 0.0
	var finished := false
	var rain := 1.0
	var storm := 0.0
	var gutters := []
	var puddles := []
	var tree_spans := []
	var cars := []
	var track: Node = null
	var helicopters: Node = null
	var squalls: Node = null
	var courier: Node = null
	var dry_falloff := NAN

	func _physics_process(delta: float) -> void:
		elapsed += delta

	func wind(_x: float, _with_squalls := true) -> float: return 0.0
	func rain_dir(_x: float) -> Vector3: return Vector3.DOWN
	func rain_intensity(_x: float) -> float: return rain
	func rotor_at(_x: float, _t: float) -> float: return 0.0
	func gust_push(_x: float, _t: float) -> float: return 0.0
	func dry_rate(_x: float, _open: float) -> float: return 0.0
	func ground_y(_x: float) -> float: return 0.0
	func under_trees(_x: float) -> bool: return false


var failures := 0
var street: TestStreet
var p1: Node
var p2: Node


func _initialize() -> void:
	_run()


func check(cond: bool, msg: String) -> void:
	print("  ok   " if cond else "  FAIL ", msg)
	if not cond:
		failures += 1


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _key(k: Key, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = k
	ev.physical_keycode = k
	ev.pressed = down
	Input.parse_input_event(ev)


func _hold(keys: Array, frames: int) -> void:
	for k in keys:
		_key(k, true)
	await _frames(frames)
	for k in keys:
		_key(k, false)
	await _frames(40)   # long enough to slow to a stop


func _spawn(slot: int, x: float) -> Node:
	var p: Node = load(PLAYER).new()
	p.duel_slot = slot
	p.level = street
	p.position = Vector3(x, 0.0, root.get_node("Tun").f("player_z"))
	street.add_child(p)
	return p


func _new_street(x1: float, x2: float) -> void:
	if street:
		street.queue_free()
		await _frames(2)
	street = TestStreet.new()
	root.add_child(street)
	p1 = _spawn(0, x1)
	p2 = _spawn(1, x2)
	await _frames(3)


func _run() -> void:
	await process_frame   # the autoloads are ready from here
	var tun: Node = root.get_node("Tun")
	var wet_max: float = tun.f("wet_max")
	_test_pad_slots()

	await _new_street(5.0, 15.0)
	street.rain = 0.0
	check(p1.facing == 1.0 and p2.facing == -1.0 and is_equal_approx(p2.rotation.y, -PI),
		"they start facing each other: %+.0f / %+.0f" % [p1.facing, p2.facing])
	check(p1.gun.armed and p2.gun.armed, "both are armed")

	var x1: float = p1.position.x
	var x2: float = p2.position.x
	await _hold([KEY_D, KEY_LEFT], 60)
	check(p1.position.x > x1 + 0.5 and p2.position.x < x2 - 0.5,
		"D walks P1 toward +X and ← walks P2 toward -X: %.2f → %.2f, %.2f → %.2f" % [x1, p1.position.x, x2, p2.position.x])
	x1 = p1.position.x
	x2 = p2.position.x
	await _hold([KEY_RIGHT], 30)
	check(p1.position.x == x1 and p2.facing == 1.0, "→ turns P2 round and leaves P1 where he is")

	await _new_street(9.0, 11.0)
	street.rain = 0.0
	var max_speed := 0.0
	var cycle := 0.0
	_key(KEY_D, true)
	_key(KEY_LEFT, true)
	for i in 150:
		await physics_frame
		max_speed = maxf(max_speed, minf(p1.speed, p2.speed))
		cycle = maxf(cycle, minf(p1.visual._speed, p2.visual._speed))
	_key(KEY_D, false)
	_key(KEY_LEFT, false)
	await _frames(30)
	check(p1.position.x > 11.5 and p2.position.x < 8.5 and p1.facing == 1.0 and p2.facing == -1.0,
		"they walk through each other and on, still facing their way: P1 %.2f, P2 %.2f" % [p1.position.x, p2.position.x])
	check(max_speed > 1.0 and is_equal_approx(cycle, max_speed), "both walk at full pace and their walk cycles play at it: %.2f m/s" % max_speed)

	var rot_seen := []
	_key(KEY_A, true)
	for i in 90:
		await physics_frame
		rot_seen.append(p1.rotation.y)
	_key(KEY_A, false)
	await _frames(20)
	var x_turned: float = p1.position.x
	check(p1.facing == -1.0 and is_equal_approx(p1.rotation.y, -PI) and rot_seen.any(func(r: float) -> bool: return absf(r + PI * 0.5) < 0.3),
		"walking back he turns round through facing the camera and ends facing -X")
	await _hold([KEY_A], 40)
	check(p1.position.x < x_turned - 0.3, "then walks off toward -X: %.2f → %.2f" % [x_turned, p1.position.x])

	await _new_street(10.0, 20.0)
	street.rain = 0.0
	_key(KEY_E, true)
	_key(KEY_L, true)
	await _frames(40)
	var aim1: float = p1.gun.barrel().x
	var aim2: float = p2.gun.barrel().x
	check(aim1 > 0.5 and aim2 > 0.5, "E and L both aim the furled shaft toward +X, whichever way each faces: %.2f, %.2f" % [aim1, aim2])
	_key(KEY_SPACE, true)
	_key(KEY_I, true)
	await _frames(150)   # fully open: a canopy still opening is tipped forward whatever the tilt
	check(p1.tilt > 0.0 and p2.tilt < 0.0 and p1.open == 1.0 and p2.open == 1.0,
		"open, the same push tips P1's canopy ahead (%.2f) and P2's behind him (%.2f)" % [p1.tilt, p2.tilt])
	var e_l := _leans()
	_key(KEY_E, false)
	_key(KEY_L, false)
	_key(KEY_Q, true)
	_key(KEY_J, true)
	await _frames(60)
	var q_j := _leans()
	for k in [KEY_Q, KEY_J, KEY_SPACE, KEY_I]:
		_key(k, false)
	check(q_j[0] < -0.3 and e_l[1] < -0.3, "Q leans P1's canopy toward -X (%.2f m), L leans P2's toward +X (%.2f m)" % [-q_j[0], -e_l[1]])
	check(absf(e_l[0] - q_j[1]) < 0.05 and absf(q_j[0] - e_l[1]) < 0.05,
		"each walker's canopy mirrors the other's: tipped ahead %.2f / %.2f m, behind %.2f / %.2f m" % [e_l[0], q_j[1], -q_j[0], -e_l[1]])

	await _new_street(10.0, 13.0)
	street.rain = 0.0
	var bursts := {}
	p1.gun.fired.connect(func(b: Node) -> void: bursts[1] = b)
	p2.gun.fired.connect(func(b: Node) -> void: bursts[2] = b)
	await _hold([KEY_F, KEY_O], 30)
	check(bursts.has(1) and bursts.has(2), "F and O each fire their own walker's shot")
	if bursts.has(1) and bursts.has(2):
		check(_mean_vx(bursts[1]) > 0.0 and _mean_vx(bursts[2]) < 0.0,
			"each shot flies the way its walker faces: %+.1f, %+.1f m/s" % [_mean_vx(bursts[1]), _mean_vx(bursts[2])])
	await _frames(60)
	check(p1.wet > 0.0 and p2.wet > 0.0 and absf(p1.wet - p2.wet) <= 0.5 * maxf(p1.wet, p2.wet),
		"face to face, each shot soaks the other alike: P1 %.1f, P2 %.1f" % [p1.wet, p2.wet])

	var defeated := []
	p2.defeated.connect(func() -> void: defeated.append(2))
	p2.wet = wet_max - 1.0
	p2.soak(5.0, &"shot")
	await _frames(2)
	check(defeated == [2] and p2.fail_cause == &"shot", "soaked to wet_max by a shot, P2 is defeated, for SHOT")
	var stood: float = p2.position.x
	await _frames(150)
	check(p2.position.x > stood + 0.2, "and trudges off behind him, away from P1: %.2f → %.2f" % [stood, p2.position.x])

	await _new_street(0.8, 29.6)
	street.rain = 0.0
	await _hold([KEY_A, KEY_RIGHT, KEY_SHIFT, KEY_K], 120)
	check(is_equal_approx(p1.position.x, p1.DUEL_EDGE) and is_equal_approx(p2.position.x, street.end_x),
		"held at the ends of the street: %.2f, %.2f" % [p1.position.x, p2.position.x])
	check(p2.state != p2.State.ENTERING and p2.state != p2.State.DONE, "and the far end is no door")

	await _new_street(10.0, 20.0)
	street.rain = 1.0
	for p: Node in [p1, p2]:
		p.open = 1.0
		p.gun.shots = 0.0
	_key(KEY_SPACE, true)
	_key(KEY_I, true)
	await _frames(20)
	var e1: float = p1._rain_exposure()
	var e2: float = p2._rain_exposure()
	await _frames(120)
	_key(KEY_SPACE, false)
	_key(KEY_I, false)
	check(absf(e1 - e2) < 0.02 and e1 < 0.3, "the open canopy covers either way he faces alike: exposure %.2f, %.2f" % [e1, e2])
	check(p1.gun.shots > 0.0 and is_equal_approx(p1.gun.shots, p2.gun.shots),
		"and refills both shots alike in the rain: %.2f, %.2f" % [p1.gun.shots, p2.gun.shots])
	await _frames(60)
	check(p1.wet > 0.0 and is_equal_approx(p1.wet, p2.wet), "furled in the rain, both get wet alike: %.2f, %.2f" % [p1.wet, p2.wet])

	await _test_rules(tun)
	await _test_shove()
	await _test_storm(tun)

	street.queue_free()
	await _frames(2)
	print("\n%s" % ("PASSED" if failures == 0 else "FAILED: %d failed check%s" % [failures, "" if failures == 1 else "s"]))
	quit(0 if failures == 0 else 1)


func _test_rules(tun: Node) -> void:
	await _new_street(10.0, 20.0)
	p1.open = 1.0
	p1.stamina = 50.0
	p1.gun.shots = 0.0
	_key(KEY_SPACE, true)
	await _frames(12)
	var s0: float = p1.stamina
	var w0: float = p1.gun.shots
	await _frames(60)
	_key(KEY_SPACE, false)
	check(p1.state == p1.State.STOPPED and absf(s0 - p1.stamina - tun.f("stamina_drain_umbrella")) < 0.1,
		"standing still with the umbrella up costs as much as walking with it: %.2f a second" % (s0 - p1.stamina))
	check(absf(p1.gun.shots - w0 - 4.0 * tun.f("gun_refill_rain")) < 0.01, "plain rain refills four times as fast: %.2f a second" % (p1.gun.shots - w0))

	await _new_street(5.0, 25.0)
	street.rain = 0.0
	_key(KEY_D, true)
	_key(KEY_SHIFT, true)
	await _frames(30)
	s0 = p1.stamina
	await _frames(60)
	_key(KEY_D, false)
	_key(KEY_SHIFT, false)
	check(absf(s0 - p1.stamina - 0.4 * tun.f("stamina_drain_run")) < 0.1, "running costs 60%% less: %.2f a second" % (s0 - p1.stamina))

	await _new_street(10.0, 20.0)
	await _roof_over_p1()
	for start: float in [40.0, 8.0]:
		p1.wet = start
		await _frames(60)
		check(absf(start - p1.wet - 0.5) < 0.02, "under cover he dries 0.5 a second from %.0f wet: %.2f" % [start, start - p1.wet])


## P1 fires twice, a cadence apart, at P2's canopy held toward him: the first shot is blocked and knocks it
## back, so the second gets through, unless P2's frame is sturdy.
func _test_shove() -> void:
	for tier: int in [0, 1, 3]:
		await _new_street(10.0, 13.0)
		street.rain = 0.0
		p2.tiers[&"sturdy"] = tier
		for k in [KEY_E, KEY_I, KEY_J]:
			_key(k, true)
		await _frames(150)
		var wet := []
		for i in 2:
			var burst: Node = p1.gun.fire()
			await _frames(21)
			wet.append(burst.given_to(p2))
		for k in [KEY_E, KEY_I, KEY_J]:
			_key(k, false)
		check(wet[0] < 12.0,   # a stray droplet or two can slip round it
			 "a canopy held toward the shot blocks it at sturdy %d: %.1f wet" % [tier, wet[0]])
		if tier == 0:
			check(wet[1] >= 8.0, "but is knocked back, so a quick second shot gets through: %.1f wet" % wet[1])
		else:
			check(wet[1] < 12.0, "and holds against a quick second one: %.1f wet" % wet[1])
		await _frames(45)
		check(p2.jet_kick == 0.0, "it is back up within a second")


func _roof_over_p1() -> void:
	var roof := StaticBody3D.new()
	roof.collision_layer = 1 << 1
	var col := CollisionShape3D.new()
	col.shape = BoxShape3D.new()
	col.shape.size = Vector3(4.0, 0.2, 6.0)
	roof.add_child(col)
	roof.position = Vector3(10.0, 3.0, p1.position.z)
	street.add_child(roof)
	await _frames(3)


## At the storm's height nobody waits it out: not under cover, nor under cover and an umbrella by turns.
func _test_storm(tun: Node) -> void:
	await _new_street(10.0, 20.0)
	await _roof_over_p1()
	street.rain = tun.f("duel_storm_rain")
	await _frames(60)
	check(p1.wet == 0.0, "before the storm, cover keeps heavy rain off")
	street.storm = 1.0
	p1.wet = 10.0
	await _frames(60)
	var rate: float = p1.wet - 10.0
	check(rate > 3.0 and rate < 0.5 * street.rain * tun.f("wet_rain_rate"), "in it, rain drives in under cover: %.1f a second" % rate)
	p1.wet = 0.0
	p1.stamina = 100.0
	var t := 0
	var up := true
	while p1.state != p1.State.DEFEATED and t < 300 * 60:
		if t % 30 == 0:
			if p1.stamina < 5.0 or p1.exhausted:
				up = false
			elif p1.stamina > 95.0:
				up = true
			_key(KEY_SPACE, up)
		await physics_frame
		t += 1
	_key(KEY_SPACE, false)
	check(t < 180 * 60, "resting between spells under the umbrella there, he is soaked in %d s" % (t / 60))


## [P1's canopy lean toward +X, P2's toward -X]: each walker's lean ahead, as he faces.
func _leans() -> Array:
	return [snappedf(p1.umbrella.canopy_center().x - p1.position.x, 0.01), snappedf(p2.position.x - p2.umbrella.canopy_center().x, 0.01)]


func _mean_vx(burst: Node) -> float:
	var vel: PackedVector3Array = burst._vel
	var s := 0.0
	for v in vel:
		s += v.x
	return s / maxf(vel.size(), 1.0)


func _test_pad_slots() -> void:
	var c: GDScript = load(CONTROLS)
	var none: Array[int] = [-1, -1]
	var both: Array[int] = c.assign(none, [3, 1])
	check(both == [1, 3], "the first two pads go to P1 and P2 in id order: %s" % [both])
	var lost: Array[int] = c.assign(both, [3])
	check(lost == [-1, 3], "P1's pad unplugged: P2 keeps his: %s" % [lost])
	check(c.assign(lost, [3, 1]) == both, "plugged back in, it is P1's again")
	check(c.assign(lost, [3, 5]) == [5, 3], "or P1 takes the next free pad to connect")
	check(c.assign(both, [1, 3, 7]) == both, "a third pad changes nothing")
