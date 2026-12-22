extends SceneTree
## DuelCamera on a real deathmatch street, headless:
##   godot --headless --path . --script res://tests/duel_camera.gd -- --save=/tmp/dgw_duel.json [--level=ID]
## Walkers are placed by hand and the view snapped to them, so it checks framing, not easing.
## Untyped on purpose: under --script this compiles before the autoloads that every game script uses.

var failures := 0
var game: Node   # autoloads by path: this script compiles before they're registered
var tun: Node
var level: Node
var dc: Node
var duel_camera: GDScript   # DuelCamera
var rain_fx: GDScript       # RainFX


func check(cond: bool, msg: String) -> void:
	print("  ok   " if cond else "  FAIL ", msg)
	if not cond:
		failures += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	game = root.get_node("Game")
	tun = root.get_node("Tun")
	duel_camera = load("res://src/level/duel_camera.gd")
	rain_fx = load("res://src/fx/rain_fx.gd")
	var id := "main_street"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--level="):
			id = a.trim_prefix("--level=")
	root.size = Vector2i(1920, 1080)
	await _street(id)
	_check_spawn()
	var split_at := _check_seamless(_check_separation())
	_check_rejoin(split_at)
	_check_crossing()
	_check_render_paths(split_at)
	root.size = Vector2i(3440, 1440)
	await process_frame
	_check_spawn()
	_check_separation()
	level.queue_free()
	await process_frame
	await process_frame
	check(not root.disable_3d, "the root renders 3D again once the street is gone")
	print("PASSED" if failures == 0 else "FAILED (%d)" % failures)
	quit(1 if failures else 0)


func _street(id: String) -> void:
	game.current_level = id
	game.deathmatch = true
	level = load("res://src/level/level.tscn").instantiate()
	root.add_child(level)
	for i in 3:
		await process_frame
	dc = level.duel_camera
	for p in [level.player, level.player2]:
		p.set_physics_process(false)
		p.set_process(false)


## Puts the walkers `sep` apart, `a` on the left, about the street's middle, and snaps the view to them.
func _place(sep: float, a: Node = null, z := NAN) -> void:
	a = a if a else level.player
	var b: Node = level.player2 if a == level.player else level.player
	var mid: float = level.length * 0.5
	for pair in [[a, mid - sep * 0.5], [b, mid + sep * 0.5]]:
		var p: Node3D = pair[0]
		p.position = Vector3(pair[1], 0.0, tun.f("player_z") if is_nan(z) else z)
	dc.update_view(10.0)


func _screen() -> Vector2:
	return root.get_visible_rect().size


func _check_spawn() -> void:
	var w := _screen().x
	var at: Vector2 = level.duel_spawns()
	print("aspect %.2f: spawns %.2f, %.2f" % [w / _screen().y, at.x, at.y])
	level.player.position.x = at.x
	level.player2.position.x = at.y
	dc.update_view(10.0)
	var l: float = dc.screen_point(level.player).x / w
	var r: float = dc.screen_point(level.player2).x / w
	check(dc.split, "spawned walkers each have their own half")
	check(absf(l - duel_camera.INSET) < 0.03 and absf(1.0 - r - duel_camera.INSET) < 0.03,
		"spawned walkers stand about %d%% in from either edge (%.3f, %.3f)" % [duel_camera.INSET * 100, l, r])


## Walks the walkers apart: the view only backs out, never loses them, and splits once, left on the left.
## Returns the separation it split at.
func _check_separation() -> float:
	var size := _screen()
	var last_z := -INF
	var zoom_ok := true
	var framed_ok := true
	var halves_ok := true
	var split_at := INF
	var sep := 2.0
	while sep < 80.0:
		_place(sep)
		var a: Vector2 = dc.screen_point(level.player)
		var b: Vector2 = dc.screen_point(level.player2)
		framed_ok = framed_ok and a.x > 0.0 and b.x < size.x and a.y > 0.0 and b.y > 0.0 and a.y < size.y and b.y < size.y
		if dc.split:
			split_at = minf(split_at, sep)
			halves_ok = halves_ok and a.x < size.x * 0.5 and b.x > size.x * 0.5
		elif split_at == INF:
			zoom_ok = zoom_ok and level.camera.position.z >= last_z - 1e-4
			last_z = level.camera.position.z
		sep += 0.25
	check(zoom_ok, "the shared view only backs out as the walkers separate")
	check(framed_ok, "both walkers stay on screen from 2 m to 80 m apart")
	check(split_at < 80.0, "the view splits once they're %.2f m apart" % split_at)
	check(halves_ok, "split, the left walker is in the left half and the right in the right")
	_place(split_at + 40.0)
	var a: float = dc.screen_point(level.player).x / size.x
	var b: float = dc.screen_point(level.player2).x / size.x
	check(a > 0.05 and a < 0.4 and b > 0.6 and b < 0.95, "far apart, each half keeps its walker in view (%.3f, %.3f)" % [a, b])
	return split_at


## At the split each half shows exactly its half of the shared view, at every depth, not just the walkers'.
## Returns the exact separation it splits at, within a micrometre.
func _check_seamless(found: float) -> float:
	var lo := found - 0.25
	var hi := found
	for i in 20:
		var probe := (lo + hi) * 0.5
		_place(lo - 2.0)
		_place(probe)
		if dc.split:
			hi = probe
		else:
			lo = probe
	var worst := 0.0
	for z in [tun.f("player_z"), -3.0, 5.0]:
		_place(lo - 2.0, null, z)
		_place(lo, null, z)
		var shared := [dc.screen_point(level.player), dc.screen_point(level.player2)]
		var was_split: bool = dc.split
		_place(hi, null, z)
		check(not was_split and dc.split, "z %.1f: shared at %.6f m apart, split at %.6f m" % [z, lo, hi])
		worst = maxf(worst, maxf(shared[0].distance_to(dc.screen_point(level.player)),
			shared[1].distance_to(dc.screen_point(level.player2))))
	check(worst < 1.0, "nothing jumps as the view splits (worst %.4f px, at 3 depths)" % worst)
	return hi


func _check_rejoin(split_at: float) -> void:
	_place(split_at + 3.0)
	_place(split_at - duel_camera.REJOIN_M * 0.5)
	check(dc.split, "a split view holds just under the separation it split at")
	var before: Vector2 = dc.screen_point(level.player)
	_place(split_at - duel_camera.REJOIN_M - 0.05)
	check(not dc.split, "it joins again once they close by %.1f m" % duel_camera.REJOIN_M)
	_place(split_at - duel_camera.REJOIN_M * 0.5)
	check(not dc.split, "and stays joined until they pass the split separation again")
	check(before.distance_to(dc.screen_point(level.player)) < 2.0, "joining is as seamless as splitting")


func _check_crossing() -> void:
	_place(4.0, level.player2)
	check(not dc.split and dc.screen_point(level.player2).x < dc.screen_point(level.player).x,
		"walkers who swap sides swap on screen")
	_place(60.0, level.player2)
	check(dc.split and dc.screen_point(level.player2).x < _screen().x * 0.5,
		"after a swap, the walker now on the left gets the left half")
	var rains := dc.get_children().filter(func(n: Node) -> bool: return n.get_script() == rain_fx)
	var b: float = rains[0].box_view.x * rain_fx.BOX.x
	var own := true
	for r: Node in rains:
		own = own and absf(r.anchor_x - r.player.position.x) < b
	check(rains.size() == 2 and level.rain_fx in rains, "two rains, one of them level.rain_fx")
	check(own, "split, each walker stands in their own rain")
	_place(4.0)
	check(absf(rains[0].anchor_x - rains[1].anchor_x) >= 2.0 * b - 1e-3, "shared, the two rains tile without overlapping")


func _check_render_paths(split_at: float) -> void:
	var halves := dc.find_children("*", "SubViewport", false, false)
	_place(4.0)
	check(not root.disable_3d and halves.all(func(v: SubViewport) -> bool: return v.render_target_update_mode == SubViewport.UPDATE_DISABLED),
		"close together, only the root renders 3D")
	_place(split_at + 10.0)
	check(root.disable_3d and halves.all(func(v: SubViewport) -> bool: return v.render_target_update_mode == SubViewport.UPDATE_ALWAYS),
		"far apart, only the halves render 3D")
	var sizes: Array = halves.map(func(v: SubViewport) -> int: return v.size.x)
	check(sizes[0] + sizes[1] == root.size.x and halves[0].size.y == root.size.y, "the halves split the window's pixels %s" % [sizes])
