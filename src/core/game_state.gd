extends Node
## Persistent progression (settings and one run per direction) and scene flow.

const SAVE_VERSION := 2
const FEEDBACK_URL := "https://github.com/Pierowheelz/dont-get-wet/issues/new?template=feedback.yml"
const INDEX_PATH := "res://levels/index.json"
const AUTOPILOT_TRAIN_SEED := 1     # bot runs and tests roll the same trains, so their numbers compare
const GUN_FROM := 6                 # street number (Main Street is 1) from which the umbrella shot is armed

signal tokens_changed(tokens: int)

var nodes: Dictionary = {}          # id -> node dict from levels/index.json
var start_node := ""
var branch: Dictionary = {}         # id -> "" (the start node) / "left" / "right"
var runs: Dictionary = {}           # direction ("" while undecided) -> Run, every run in the save
var gun_unlocked := false           # some run has earned the umbrella shot; opens the deathmatch, and outlives that run
var run: Run                        # the active run; a fresh unsaved one when there are no runs
var current_level := ""             # level being played
var deathmatch := false             # local match, independent of the active run
var duel_match := DuelMatch.new()   # the deathmatch being played: its score and kept upgrades
var pick_duel_street := false       # return directly to the street picker after a match
var map_pick := ""                  # street last picked on the map; only finishing that one moves the run there
var save_path := "user://save.json"
var autopilot := false              # bot plays (testing)
var debug_start_x := -1.0           # --start-x=NN spawns the player further along (testing)
var debug_lazy := false             # --lazy: autopilot never opens the umbrella (testing defeat)
var trace_path := ""                # --trace=PATH: autopilot writes a JSON-lines run trace
var debug_human := false            # --human: autopilot with reaction delay & sloppier timing
var debug_auto_continue := false    # --auto-continue: result screen presses Continue (testing)
var debug_confirm_upgrade := &""    # --confirm-upgrade=light opens the map with that buy prompt up (testing)
var debug_tilt := NAN              # --tilt=-1..1 holds the umbrella open at that tilt (testing)
var debug_start_wet := 0.0          # --wet=NN starts the level already damp (testing)
var debug_clock := 0.0              # --clock=S starts the level clock at S, which times the trains (testing)
var debug_train_seed := -1          # --train-seed=N rolls the same train departures every attempt (testing)
var debug_wash_always := false      # --wash-always: a train's sheet falls everywhere on the track at once (testing)
var debug_resume_cp := -1          # --resume-checkpoint=N starts the level resumed from its checkpoint N (testing; --wet= sets the wetness)
var debug_aim := NAN               # --aim=-1..1 holds the furled umbrella raised and pointed there (testing)
var debug_fire := false             # --fire: the umbrella's shot held down (testing)
var debug_run := false              # --run: Hurry held right down (testing)
var debug_armed := false            # --armed: the umbrella shot works on any street (testing)
var debug_stop := NAN              # --stop[=S] holds Stop from S seconds in (testing)
var debug_stamina := NAN           # --stamina=N starts the level with N stamina (testing)
var last_result: Dictionary = {}
var checkpoint: Dictionary = {}     # latest checkpoint of the level being played (Level._take_checkpoint); memory only, never saved
var resuming := false               # play_level(id, true) asked the next Level to restore `checkpoint`
var checkpoint_restarts := 0        # checkpoint resumes since the level was last started over; each costs score
var settings := {"painterly": true, "music": 0.7, "sfx": 1.0, "narration": true, "touch_controls": false, "low_quality": false, "fullscreen": true,
		"graphics_checked": false}   # graphics_checked: GraphicsCheck has run, or the player set Low graphics
var achievements := Achievements.new()
var _narrator := AudioStreamPlayer.new()


func _ready() -> void:
	AudioServer.set_bus_volume_linear(AudioServer.get_bus_index(&"Master"), 0.8)
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -1.0
	AudioServer.add_bus_effect(0, limiter, 0)
	add_child(_narrator)
	add_child(achievements)
	_load_index()
	var args := OS.get_cmdline_user_args()
	_fps_log = args.has("--fps-log")
	autopilot = args.has("--autopilot")
	debug_lazy = args.has("--lazy")
	debug_human = args.has("--human")
	debug_wash_always = args.has("--wash-always")
	debug_auto_continue = args.has("--auto-continue")
	debug_armed = args.has("--armed")
	debug_fire = args.has("--fire")
	debug_run = args.has("--run")
	if args.has("--stop"):
		debug_stop = 0.0
	if args.has("--low"):
		settings["low_quality"] = true
	for a in args:
		if a.begins_with("--trace="):
			trace_path = a.substr(8)
		if a.begins_with("--level="):
			current_level = a.substr(8)
		if a.begins_with("--start-x="):
			debug_start_x = float(a.substr(10))
		if a.begins_with("--save="):
			save_path = a.substr(7)
		if a.begins_with("--confirm-upgrade="):
			debug_confirm_upgrade = StringName(a.substr(18))
		if a.begins_with("--tilt="):
			debug_tilt = float(a.substr(7))
		if a.begins_with("--aim="):
			debug_aim = float(a.substr(6))
		if a.begins_with("--stop="):
			debug_stop = float(a.substr(7))
		if a.begins_with("--stamina="):
			debug_stamina = float(a.substr(10))
		if a.begins_with("--resume-checkpoint="):
			debug_resume_cp = int(a.substr(20))
		if a.begins_with("--wet="):
			debug_start_wet = float(a.substr(6))
		if a.begins_with("--clock="):
			debug_clock = float(a.substr(8))
		if a.begins_with("--train-seed="):
			debug_train_seed = int(a.substr(13))
		if a.begins_with("--shots="):
			for t in a.substr(8).split(","):
				_shots.append(float(t))
		if a.begins_with("--shot-dir="):
			_shot_dir = a.substr(11)
		if a.begins_with("--profile="):
			add_child(preload("res://src/core/perf_probe.gd").new())
	deathmatch = args.has("--deathmatch") and current_level != ""
	load_game()   # after args: the autopilot must never read or write the player's save
	if not autopilot:
		achievements.connect_steam()
		achievements.check_upgrades()   # bought before there was an achievement for it
	apply_small_screen(args)
	# Exported builds follow the setting; editor runs (screenshots, bots) stay windowed.
	if OS.has_feature("template"):
		apply_fullscreen(bool(settings["fullscreen"]))
	for a in args:
		if a.begins_with("--upgrades="):   # testing: set every upgrade tier
			for k in Run.UPGRADES:
				run.upgrades[k] = clampi(int(a.substr(11)), 0, 3)
	if current_level != "":
		get_tree().process_frame.connect(_jump_to_level, CONNECT_ONE_SHOT)


## Text on a screen that draws the 1080p canvas this small or smaller (Steam Deck: 0.67) gets a
## size floor. `--small-screen` forces it, for screenshots at a small --resolution on a big monitor.
const SMALL_SCREEN_SCALE := 0.75


static func is_small_screen(screen: Vector2) -> bool:
	return minf(screen.x / 1920.0, screen.y / 1080.0) < SMALL_SCREEN_SCALE


func apply_small_screen(args: PackedStringArray) -> void:
	if args.has("--small-screen") or (DisplayServer.get_name() != "headless"
			and is_small_screen(Vector2(DisplayServer.screen_get_size()))):
		UIStyle.use_small_screen_text()


func apply_fullscreen(on: bool) -> void:
	if on:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		# KDE keeps its panel above a fullscreen window that isn't focused (e.g. after focus-stealing
		# prevention on launch).
		DisplayServer.window_move_to_foreground()
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	# Leaving fullscreen, the window manager keeps it screen-sized (KDE reports it maximized), so
	# give it a real window.
	var screen := DisplayServer.screen_get_usable_rect()
	var size := Vector2i(Vector2(screen.size) * 0.75)
	DisplayServer.window_set_size(size)
	DisplayServer.window_set_position(screen.position + (screen.size - size) / 2)


## `--level=ID` launches straight into a level (exported builds can't override the main scene).
func _jump_to_level() -> void:
	var cs := get_tree().current_scene
	if cs and cs.scene_file_path == "res://src/ui/main_menu.tscn":
		_load_street(current_level, false, deathmatch)


# --- debug screenshots: --shots=1.0,2.5 --shot-dir=/abs/path (quits after the last) ----------

var _shots: Array = []
var _shot_dir := ""
var _shot_t := 0.0
var _shot_i := 0


var _fps_t := 0.0
var _fps_log := false


func _process(delta: float) -> void:
	if _fps_log and delta > 0.05:
		var lvl := get_tree().current_scene
		var px: float = lvl.player.position.x if lvl and lvl.get("player") else -1.0
		print("HITCH %.0f ms at t=%.1f x=%.1f" % [delta * 1000.0, Time.get_ticks_msec() / 1000.0, px])
	if _fps_log:
		_fps_t += delta
		if _fps_t > 2.0:
			_fps_t = 0.0
			print("FPS %d  draw_calls %d  objects %d  vram %.0fMB" % [Engine.get_frames_per_second(),
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
				RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0])
	if _shots.is_empty():
		return
	_shot_t += delta
	if _shot_i < _shots.size() and _shot_t >= float(_shots[_shot_i]):
		var img := get_viewport().get_texture().get_image()
		img.save_png("%s/shot_%02d.png" % [_shot_dir, _shot_i])
		_shot_i += 1
		if _shot_i >= _shots.size():
			get_tree().quit()


func _load_index() -> void:
	var f := FileAccess.open(INDEX_PATH, FileAccess.READ)
	if f == null:
		push_error("missing %s" % INDEX_PATH)
		return
	var d: Dictionary = JSON.parse_string(f.get_as_text())
	start_node = d.get("start", "")
	for n in d.get("nodes", []):
		nodes[n["id"]] = n
	branch = derive_branches(nodes, start_node)


## Which side of the start each node lies on: the start's neighbour it's reached through, labelled
## left/right by that neighbour's map x against the start's.
static func derive_branches(graph: Dictionary, start: String) -> Dictionary:
	var out := {start: ""}
	if not graph.has(start):
		return out
	var sx := float(graph[start]["map_pos"][0])
	var queue: Array = []
	for nb: String in graph[start].get("neighbors", []):
		if graph.has(nb) and not out.has(nb):
			out[nb] = "left" if float(graph[nb]["map_pos"][0]) < sx else "right"
			queue.append(nb)
	while not queue.is_empty():
		var id: String = queue.pop_front()
		for nb: String in graph[id].get("neighbors", []):
			if graph.has(nb) and not out.has(nb):
				out[nb] = out[id]
				queue.append(nb)
	return out


func level_data(id: String) -> Dictionary:
	var node: Dictionary = nodes.get(id, {})
	var path: String = node.get("file", "res://levels/%s.json" % id)
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("missing level file %s" % path)
		return {}
	var d: Variant = JSON.parse_string(f.get_as_text())
	return d if d is Dictionary else {}


func neighbors(id: String) -> Array:
	return nodes.get(id, {}).get("neighbors", [])


## A street's place on its path: Main Street is 1, its neighbours 2, and so on outward (0 if off the map).
func street_number(id: String) -> int:
	var dist := {start_node: 1}
	var queue: Array = [start_node]
	while not queue.is_empty():
		var at: String = queue.pop_front()
		for nb: String in neighbors(at):
			if nodes.has(nb) and not dist.has(nb):
				dist[nb] = dist[at] + 1
				queue.append(nb)
	return dist.get(id, 0)


## The walker can fire the umbrella shot on this street.
func armed(id: String) -> bool:
	return debug_armed or street_number(id) >= GUN_FROM


## The shop offers the shot's upgrades once the run has walked the street before the first armed one.
func gun_upgrades_open() -> bool:
	return _earned_gun(run)


func _earned_gun(r: Run) -> bool:
	return r.completed.any(func(id: String) -> bool: return street_number(id) >= GUN_FROM - 1)


func upgrade_offered(u: StringName) -> bool:
	return not Run.GUN_UPGRADES.has(u) or gun_upgrades_open()


## True for a street on the other side of the start from the active run's direction.
func other_way(id: String) -> bool:
	var side: String = branch.get(id, "")
	return run.direction != "" and side != "" and side != run.direction


## A street on the map that isn't built yet: shown, never playable.
func is_soon(id: String) -> bool:
	return bool(nodes.get(id, {}).get("soon", false))


func can_select(id: String) -> bool:
	if other_way(id) or is_soon(id):
		return false
	if not run.completed.has(run.current_node):
		return id == run.current_node     # finish where you are before moving on
	return id == run.current_node or neighbors(run.current_node).has(id)


## Streets a run can walk now: the start plus its direction's built side (all of them while undecided).
func reachable_count(r: Run) -> int:
	return nodes.keys().filter(func(id: String) -> bool:
		return not is_soon(id) and (r.direction == "" or branch.get(id, "") in ["", r.direction])).size()


## Every street in walking order along the map: the left side from its far end, the start, then the
## right side outward. Each side is a chain, so walking it from the start's neighbour gives its order.
func map_order() -> Array:
	var out: Array = []
	for nb: String in neighbors(start_node):
		var chain: Array = []
		var prev := start_node
		var id := nb
		while id != "":
			chain.append(id)
			var next := ""
			for n: String in neighbors(id):
				if n != prev and nodes.has(n) and not chain.has(n):
					next = n
			prev = id
			id = next
		if branch.get(nb, "") == "left":
			chain.reverse()
			out = chain + [start_node] + out
		else:
			out.append_array(chain)
	if not out.has(start_node):
		out.push_front(start_node)
	return out


# --- runs ---------------------------------------------------------------------

## Starts a fresh run in `dir` ("" = undecided), replacing any saved run there, and makes it active.
func new_run(dir: String) -> void:
	run = Run.new(dir, start_node)
	runs[dir] = run
	save_game()


## The run a replay of street `id` plays and scores under: its side's run, or for the start street the
## active run when it has walked it. Null when no run has walked it.
func replay_run(id: String) -> Run:
	var side: String = branch.get(id, "")
	if side == "" and run.completed.has(id):
		return run
	for r: Run in runs.values():
		if (side == "" or r.direction == side) and r.completed.has(id):
			return r
	return null


func resume_run(dir: String) -> void:
	run = runs[dir]
	save_game()


## The player picked a street on the map: an undecided run commits to that street's side.
func choose(id: String) -> void:
	map_pick = id
	var side: String = branch.get(id, "")
	if run.direction != "" or side == "":
		return
	runs.erase("")
	run.direction = side
	runs[side] = run
	save_game()


# --- upgrades -----------------------------------------------------------------

func upgrade_level(u: StringName) -> int:
	return int(run.upgrades.get(u, 0))


func upgrade_cost(u: StringName) -> int:
	var lvl := upgrade_level(u)
	var costs := Tun.arr("upgrade_costs")
	return int(costs[lvl]) if lvl < costs.size() else -1


func buy_upgrade(u: StringName) -> bool:
	var c := upgrade_cost(u)
	if c < 0 or run.tokens < c:
		return false
	run.tokens -= c
	run.upgrades[u] = upgrade_level(u) + 1
	tokens_changed.emit(run.tokens)
	save_game()
	achievements.check_upgrades()
	return true


## Each takes an upgrade level (default: the current one) so the shop can preview the next tier.
func umbrella_drain_mult(level := -1) -> float:
	return float(Tun.arr("upgrade_sturdy_drain_mult")[_lvl(&"sturdy", level)])


func umbrella_radius(level := -1) -> float:
	return Tun.f("umbrella_radius") + float(Tun.arr("upgrade_wide_radius_add")[_lvl(&"wide", level)])


## Share of a blocked jet's shove the canopy still takes (Sturdy Frame resists it).
func jet_shove_mult(level := -1) -> float:
	return float(Tun.arr("upgrade_sturdy_jet_shove")[_lvl(&"sturdy", level)])


func umbrella_open_time(level := -1) -> float:
	return Tun.f("umbrella_open_time") * float(Tun.arr("upgrade_light_time_mult")[_lvl(&"light", level)])


## Metres the umbrella shot carries before it is spent (Long Barrel adds to it).
func gun_range(level := -1) -> float:
	return Tun.f("gun_range") + float(Tun.arr("upgrade_barrel_range_add")[_lvl(&"barrel", level)])


## What a direct hit does, as a multiple of gun_hit (Pressure).
func gun_pressure_mult(level := -1) -> float:
	return float(Tun.arr("upgrade_pressure_mult")[_lvl(&"pressure", level)])


func _lvl(u: StringName, level: int) -> int:
	return level if level >= 0 else upgrade_level(u)


# --- scoring ------------------------------------------------------------------

static func grade_for(score: int) -> String:
	if score >= 950: return "S"
	if score >= 880: return "A"
	if score >= 780: return "B"
	if score >= 650: return "C"
	return "D"


## Returns the result dictionary, updates bests and tokens.
func finish_level(id: String, wetness: float, time: float, par: float) -> Dictionary:
	var wet_pct := clampf(wetness / Tun.f("wet_max") * 100.0, 0.0, 100.0)   # stored/displayed as %
	var dry := 1.0 - wet_pct / 100.0
	var time_ratio := clampf(par / maxf(time, 0.01), 0.0, 1.0)
	var raw := Tun.f("score_dry_weight") * dry + Tun.f("score_time_weight") * time_ratio
	# Each checkpoint resume this attempt takes a flat share off the score (additive, not compounding).
	var keep := maxf(0.0, 1.0 - checkpoint_restarts * Tun.f("checkpoint_score_penalty"))
	var score := int(round(raw * keep))
	var prev: Dictionary = run.best.get(id, {})
	var prev_score: int = int(prev.get("score", 0))
	# Tokens scale with score, paid only for improving on your best score for this street.
	var k := Tun.f("tokens_per_point")
	var earned := maxi(0, int(floor(score * k)) - int(floor(prev_score * k)))
	run.tokens += earned
	var is_best := score > prev_score
	if is_best:
		run.best[id] = {"score": score, "wet": wet_pct, "time": time, "grade": grade_for(score)}
	if not run.completed.has(id):
		run.completed.append(id)
	gun_unlocked = gun_unlocked or gun_upgrades_open()
	if id == map_pick:
		run.current_node = id
	checkpoint = {}
	last_result = {"id": id, "score": score, "wet": wet_pct, "time": time, "par": par,
		"grade": grade_for(score), "tokens": earned, "best": is_best, "prev_score": prev_score,
		"restarts": checkpoint_restarts, "penalty": int(round(raw)) - score}
	save_game()
	tokens_changed.emit(run.tokens)
	return last_result


## Points above `best` that pay the next token on a street; 0 when no score left on it pays another.
func points_to_next_token(best: int) -> int:
	var k := Tun.f("tokens_per_point")
	var paid := int(floor(best * k))
	for score in range(best + 1, int(Tun.f("score_dry_weight") + Tun.f("score_time_weight")) + 1):
		if int(floor(score * k)) > paid:
			return score - best
	return 0


# --- persistence --------------------------------------------------------------

func save_game() -> void:
	if autopilot:
		return
	var d := {"version": SAVE_VERSION, "settings": settings, "active": run.direction, "gun_unlocked": gun_unlocked,
		"runs": runs.values().map(func(r: Run) -> Dictionary: return r.to_dict()),
		"achievements": achievements.to_dict()}
	# Write to a temp file then swap it in, so a crash mid-write can't corrupt the save.
	var tmp := save_path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_warning("save: cannot write %s" % tmp)
		return
	f.store_string(JSON.stringify(d, "  "))
	f.close()
	DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(save_path))


func load_game() -> void:
	runs = {}
	gun_unlocked = false
	run = Run.new("", start_node)
	if autopilot or not FileAccess.file_exists(save_path):
		return
	var f := FileAccess.open(save_path, FileAccess.READ)
	var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
	if not d is Dictionary:
		# Keep the unreadable file for recovery instead of silently overwriting it.
		DirAccess.copy_absolute(ProjectSettings.globalize_path(save_path), ProjectSettings.globalize_path(save_path + ".bak"))
		push_warning("save: unreadable save backed up to %s.bak" % save_path.get_file())
		return
	var st: Variant = d.get("settings")
	if st is Dictionary:
		for k in settings:
			if st.has(k) and typeof(st[k]) == typeof(settings[k]):
				settings[k] = st[k]
	achievements.restore(d.get("achievements"))
	var saved: Variant = d.get("runs") if d.has("version") else _legacy_runs(d)
	for rd: Variant in (saved if saved is Array else []):
		var r: Run = Run.from_dict(rd, nodes, start_node) if rd is Dictionary else null
		if r != null and not runs.has(r.direction):
			runs[r.direction] = r
	# Saves from before the flag was kept earn it from their runs.
	gun_unlocked = str(d.get("gun_unlocked", false)) == "true" or runs.values().any(_earned_gun)
	if runs.size() > 1:
		runs.erase("")    # an undecided run only exists before any direction does
	var active: Variant = d.get("active", "")
	if active is String and runs.has(active):
		run = runs[active]
	elif not runs.is_empty():
		run = runs.values()[0]


## The pre-runs save held one run's fields at the top level; it becomes the run for the side it was on.
func _legacy_runs(d: Dictionary) -> Array:
	var walked: Variant = d.get("completed")
	if not walked is Array or walked.is_empty():
		return []
	var r := d.duplicate()
	r["direction"] = legacy_side(str(d.get("current_node", "")), walked, branch)
	return [r]


## The side an old single-run save played on: current_node's side, else the side with more walked
## streets (right on a tie), else undecided.
static func legacy_side(current: String, walked: Array, sides: Dictionary) -> String:
	if sides.get(current, "") != "":
		return sides[current]
	var left := walked.filter(func(id: Variant) -> bool: return sides.get(id, "") == "left").size()
	var right := walked.filter(func(id: Variant) -> bool: return sides.get(id, "") == "right").size()
	if left + right == 0:
		return ""
	return "left" if left > right else "right"


## Forgets every run. Settings and achievements stay.
func reset_progress() -> void:
	runs = {}
	gun_unlocked = false
	run = Run.new("", start_node)
	save_game()


# --- scene flow ---------------------------------------------------------------

## Loads a level. With `from_checkpoint` it keeps `checkpoint` for the new Level to restore; any other
## way in (restart, the map, the menu) starts the street over and forgets it.
func play_level(id: String, from_checkpoint := false) -> void:
	_load_street(id, from_checkpoint, false)


## Starts a new deathmatch on a street.
func play_deathmatch(id: String) -> void:
	if _building:
		return
	duel_match = DuelMatch.new()
	_load_street(id, false, true)


## The match's next round, or this one over again.
func play_round() -> void:
	_load_street(current_level, false, true)


func _load_street(id: String, from_checkpoint: bool, duel: bool) -> void:
	if _building:
		return
	deathmatch = duel
	resuming = not duel and from_checkpoint and checkpoint.get("id", "") == id
	if resuming:
		checkpoint_restarts += 1
		checkpoint["restarts"] = int(checkpoint.get("restarts", 0)) + 1   # this segment's; a new snapshot starts at 0
	else:
		checkpoint = {}
		checkpoint_restarts = 0
	if not duel:
		achievements.street_started()
	_building = true
	# Closing the window mid-build must wait: shutting the engine down under the build / loader
	# threads crashes or deadlocks it. _notification defers the quit until they finish.
	get_tree().auto_accept_quit = false
	current_level = id
	var card_seconds := _show_loading(id)
	# Freeze whatever is behind the card (e.g. the level being restarted) while we build, and keep
	# its focused buttons from firing from the keyboard or a pad.
	get_tree().paused = true
	get_viewport().gui_disable_input = true
	await get_tree().process_frame
	# Count time spent building towards the minimum, starting with the card's first frame.
	var card_until := Time.get_ticks_msec() + ceili(card_seconds * 1000.0)
	# Build the street on a worker thread (off-tree node construction is thread-safe) so the
	# loading card keeps animating; the level picks the finished world up in its _ready.
	Tun.reload()
	var data := level_data(id)
	var world := Node3D.new()
	world.name = "World"
	var builder := LevelBuilder.new()
	var scenes := _level_scenes()
	for path in scenes:
		ResourceLoader.load_threaded_request(path)
	var fps_was := Engine.max_fps
	Engine.max_fps = LOADING_FPS     # leave the build thread the renderer most of the time
	var task := WorkerThreadPool.add_task(builder.build.bind(world, data), true, "build level")
	while not WorkerThreadPool.is_task_completed(task):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(task)
	# Character scenes loaded on loader threads meanwhile; hold them until the level has used
	# them (its load() calls hit the cache instead of blocking).
	_held = []
	for path in scenes:
		_held.append(ResourceLoader.load_threaded_get(path))
	# Keep the walker animating, input locked and the street clock stopped on fast loads.
	while not _quit_pending and Time.get_ticks_msec() < card_until:
		await get_tree().process_frame
	Engine.max_fps = fps_was
	var scene := _held[0] as PackedScene     # level.tscn is first in _level_scenes()
	get_tree().auto_accept_quit = true
	if _quit_pending:
		_held = []
		world.free()
		get_tree().quit()
		return
	prebuilt = {"id": id, "data": data, "world": world, "builder": builder}
	get_tree().paused = false
	get_viewport().gui_disable_input = false
	_building = false
	get_tree().change_scene_to_packed(scene)


## A street built in the background by play_level, consumed by Level._ready.
var prebuilt := {}
var _held: Array = []
const LOADING_FPS := 20
var _building := false
var _quit_pending := false


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and _building:
		_quit_pending = true      # play_level quits once the background build is done
var _loading: CanvasLayer


## Allow a second for the street name and three words per second for the line.
## Even when muted, leave the card up for the full recording plus a short beat.
static func loading_seconds(line: String, voice_seconds: float) -> float:
	var reading := 1.0 + line.split(" ", false).size() / 3.0
	return maxf(2.0, maxf(reading, voice_seconds + 0.25))


## Show the loading card and return its minimum display time in seconds.
func _show_loading(id: String) -> float:
	if _loading == null:
		_loading = CanvasLayer.new()
		_loading.layer = 100
		_loading.process_mode = Node.PROCESS_MODE_ALWAYS
		var bg := ColorRect.new()
		bg.name = "ColorRect"
		bg.color = Color(0.02, 0.022, 0.03)
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		_loading.add_child(bg)
		var lbl := Label.new()
		lbl.name = "Label"
		lbl.set_anchors_preset(Control.PRESET_CENTER)
		lbl.grow_horizontal = Control.GROW_DIRECTION_BOTH
		lbl.grow_vertical = Control.GROW_DIRECTION_BOTH
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", 40)
		lbl.add_theme_color_override("font_color", Color(0.9, 0.88, 0.82, 0.85))
		bg.add_child(lbl)
		var line := Label.new()
		line.name = "Line"
		line.set_anchors_preset(Control.PRESET_CENTER)
		line.grow_horizontal = Control.GROW_DIRECTION_BOTH
		line.grow_vertical = Control.GROW_DIRECTION_BOTH
		line.position.y += 52.0
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		line.add_theme_font_override("font", UIStyle.F_ITALIC)
		line.add_theme_font_size_override("font_size", 26)
		line.add_theme_color_override("font_color", Color(0.9, 0.88, 0.82, 0.5))
		bg.add_child(line)
		var kept := line.duplicate() as Label   # a deathmatch round's kept upgrades
		kept.name = "Kept"
		kept.position.y += 84.0
		bg.add_child(kept)
		# The little walker from the map, strolling along above the street name.
		var walker := preload("res://src/ui/loading_walker.gd").new()
		walker.name = "Walker"
		walker.set_anchors_preset(Control.PRESET_CENTER)
		walker.position.y -= 70.0
		bg.add_child(walker)
		add_child(_loading)
	var node: Dictionary = nodes.get(id, {})
	var street := String(node.get("name", ""))
	(_loading.get_node("ColorRect/Label") as Label).text = ("Walking to %s…" % street) if street != "" else "Loading…"
	if deathmatch and duel_match.round_number() > 1:
		(_loading.get_node("ColorRect/Label") as Label).text = "%s   /   Round %d" % [street, duel_match.round_number()]
	var caption := duel_match.caption() if deathmatch else String(node.get("load", ""))
	(_loading.get_node("ColorRect/Line") as Label).text = caption
	(_loading.get_node("ColorRect/Kept") as Label).text = duel_match.kept_text() if deathmatch else ""
	_loading.visible = true
	_narrator.stop()
	var voice_seconds := 0.0
	if not deathmatch and not caption.is_empty():
		_narrator.process_mode = Node.PROCESS_MODE_ALWAYS
		voice_seconds = narrate(id, "load")
	return loading_seconds(caption, voice_seconds)


## Return the clip length for card timing, independent of playback settings.
func narrate(id: String, card: String) -> float:
	var path := "res://assets/audio/narration/%s_%s.ogg" % [id, card]
	if not ResourceLoader.exists(path):
		return 0.0
	var clip := load(path) as AudioStream
	if settings["narration"] and settings["sfx"] > 0.0 and not (card == "load" and resuming):
		_narrator.stream = clip
		_narrator.volume_linear = settings["sfx"]
		_narrator.play()
	return clip.get_length()


func narrating() -> bool:
	return _narrator.playing


func hide_loading() -> void:
	_narrator.process_mode = Node.PROCESS_MODE_PAUSABLE
	if _loading:
		_loading.visible = false
	_held = []


## Scenes a level needs at startup: loaded on threads by play_level while the street builds.
func _level_scenes() -> PackedStringArray:
	var out := PackedStringArray(["res://src/level/level.tscn", Player.CHARACTER_SCENE])
	if deathmatch:
		return out
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/characters/pedestrians/peds.json"))
	if d is Array:
		for p in d:
			if ResourceLoader.exists(String(p.get("scene", ""))):
				out.append(String(p["scene"]))
	return out


func goto_map() -> void:
	if _building:
		return
	_narrator.stop()
	deathmatch = false
	checkpoint = {}
	get_tree().paused = false
	get_tree().change_scene_to_file("res://src/ui/map_screen.tscn")


## Seed for this attempt's train departures: a fresh roll for a player, fixed for bots and tests.
func train_seed() -> int:
	if debug_train_seed >= 0:
		return debug_train_seed
	return AUTOPILOT_TRAIN_SEED if autopilot else randi()


## The feedback issue form, with the game version prefilled into its `version` field.
func feedback_url() -> String:
	return FEEDBACK_URL + "&version=" + String(ProjectSettings.get_setting("application/config/version", "")).uri_encode()


## Returns what the button should say: with no browser (Steam Deck Game Mode) the link is copied instead.
func open_feedback() -> String:
	if OS.shell_open(feedback_url()) == OK:
		return "Opened in browser"
	DisplayServer.clipboard_set(feedback_url())
	return "Link copied"


func goto_menu(choose_street := false) -> void:
	if _building:
		return
	_narrator.stop()
	deathmatch = false
	pick_duel_street = choose_street
	checkpoint = {}
	map_pick = ""
	get_tree().paused = false
	get_tree().change_scene_to_file("res://src/ui/main_menu.tscn")
