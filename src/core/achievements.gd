class_name Achievements
extends Node
## The achievements: which are unlocked, how they are announced, and the clean streak behind "pro".
## Game owns the one instance and keeps its state in the save file. Without a store the game shows
## them itself (AchievementToast, the main menu's page). Once Steam answers for every id in LIST,
## `steam` is set: unlocks go to Steam and the in-game display is off.
## The keys of LIST are the API names to enter in Steamworks.

const LIST := {
	&"got_wet": ["I got wet", "Reach shelter 100% wet."],
	&"patient": ["I am patient", "Dry off more than 50% in one go."],
	&"dry": ["I am dry", "Reach shelter 0% wet."],
	&"roadkill": ["I am roadkill", "Get hit by a car."],
	&"pro": ["I am pro", "Finish 5 different streets in a row without a restart."],
	&"early": ["I am early", "Get an S grade."],
	&"exhausted": ["I am exhausted", "Run out of stamina 5 times on one street and still finish it."],
	&"stubborn": ["I am stubborn", "Finish a street after 8 checkpoint restarts."],
	&"equipped": ["I am equipped", "Fully upgrade the umbrella."],
	&"popular": ["I am popular", "Answer a ringing payphone."],
	&"not_moving": ["I am not moving", "Stand still for 3 minutes."],
	&"fashionably_late": ["I am fashionably late", "Take twice the par time to finish a street."],
	&"so_close": ["I am so close", "Get soaked in the last 5% of a street."],
	&"outside": ["I am outside", "Leave the title screen up for 10 minutes."],
	&"slow_learner": ["I am a slow learner", "Get caught on Atomic Avenue 3 times in a row."],
	&"armed": ["I am armed", "Soak someone with the umbrella."],
}
## Named only once unlocked (tick Hidden in Steamworks): the first three are for players to stumble on,
## the others give the story away.
const SECRET := [&"roadkill", &"so_close", &"outside", &"slow_learner", &"armed"]
const PATIENT_SHARE := 0.5     # of wet_max, dried off in one spell
const PRO_STREETS := 5
const EXHAUSTED_TIMES := 5
const STUBBORN_RESTARTS := 8
const NOT_MOVING_S := 180.0
const LATE_PARS := 2.0         # times the par time
const SO_CLOSE := 0.95         # of the way along the street
const OUTSIDE_S := 600.0
const CAUGHT_ON := "atomic_avenue"
const CAUGHT_BY := [&"made", &"shot"]   # seen tailing too close, or noticed once too often
const CAUGHT_TIMES := 3

var steam: Object              # the GodotSteam singleton, once it is the one showing achievements
var unlocked: Array[StringName] = []
var clean: Array[String] = []  # streets finished in a row without a restart; empty while a street is being walked
var _carried: Array[String] = []   # `clean` as it was when this street began, given back on finishing it
var caught := 0                # attempts at CAUGHT_ON in a row that ended in being caught
var _toast: AchievementToast


func in_game() -> bool:
	return steam == null


func unlock(id: StringName) -> void:
	if Game.autopilot or unlocked.has(id):
		return
	unlocked.append(id)
	Game.save_game()
	if steam:
		_send([id])
		return
	if _toast == null:
		_toast = AchievementToast.new()
		add_child(_toast)
	_toast.announce(LIST[id][0])


## Any way of leaving a street but finishing it (restart, checkpoint, the map, quitting) costs the
## streak, so it is given up here and only finishing hands it back.
func street_started() -> void:
	if Game.autopilot:
		return
	_carried = clean
	clean = []
	if not _carried.is_empty():
		Game.save_game()


## `result` is Game.finish_level's, `stats` the walker's (Player.stats).
func street_finished(result: Dictionary, stats: Dictionary) -> void:
	if Game.autopilot:
		return
	clean = _carried
	_carried = []
	if result["restarts"] > 0:
		clean = []
	elif not clean.has(result["id"]):
		clean.append(result["id"])
	if result["id"] == CAUGHT_ON:
		caught = 0
	Game.save_game()
	if clean.size() >= PRO_STREETS:
		unlock(&"pro")
	if result["grade"] == "S":
		unlock(&"early")
	if result["time"] >= result["par"] * LATE_PARS:
		unlock(&"fashionably_late")
	if stats["exhaustions"] >= EXHAUSTED_TIMES:
		unlock(&"exhausted")
	if result["restarts"] >= STUBBORN_RESTARTS:
		unlock(&"stubborn")
	match roundi(result["wet"]):   # as the score card shows it: a true 100 ends the walk, 99.5 gets him in
		0: unlock(&"dry")
		100: unlock(&"got_wet")


## `progress` is how far along the street (0..1) the walk ended for `cause`; `soaked`: he was 100% wet.
func street_failed(id: String, cause: StringName, soaked: bool, progress: float) -> void:
	if Game.autopilot:
		return
	if id == CAUGHT_ON:
		caught = caught + 1 if CAUGHT_BY.has(cause) else 0
		Game.save_game()
		if caught >= CAUGHT_TIMES:
			unlock(&"slow_learner")
	if cause == &"car":
		unlock(&"roadkill")
	if soaked and progress > SO_CLOSE:
		unlock(&"so_close")


## The shot's own upgrades aren't the umbrella's, and aren't on sale from the start.
func check_upgrades() -> void:
	for u: StringName in Run.UPGRADES:
		if not Run.GUN_UPGRADES.has(u) and Game.upgrade_cost(u) >= 0:
			return
	unlock(&"equipped")


## Hands achievements over to Steam if the GodotSteam extension is in the build, Steam is running and
## every achievement is published there. Anything unlocked before that is sent across.
func connect_steam() -> void:
	if not Engine.has_singleton("Steam"):
		return
	var s := Engine.get_singleton("Steam")
	if int(s.call("steamInitEx", 0, true)["status"]) != 0:
		return
	for id: StringName in LIST:
		if not s.call("getAchievement", String(id))["ret"]:
			return
	steam = s
	_send(unlocked)


func _send(ids: Array[StringName]) -> void:
	for id in ids:
		steam.call("setAchievement", String(id))
	if not ids.is_empty():
		steam.call("storeStats")


# --- save ---------------------------------------------------------------------

func to_dict() -> Dictionary:
	return {"unlocked": unlocked, "clean": clean, "caught": caught}


func restore(saved: Variant) -> void:
	unlocked = []
	clean = []
	caught = 0
	if not saved is Dictionary:
		return
	var times: Variant = saved.get("caught")
	if times is float or times is int:
		caught = int(times)
	var ids: Variant = saved.get("unlocked")
	if ids is Array:
		for id: StringName in LIST:
			if ids.has(String(id)):
				unlocked.append(id)
	var streets: Variant = saved.get("clean")
	if streets is Array:
		for id: Variant in streets:
			if id is String and Game.nodes.has(id):
				clean.append(id)
