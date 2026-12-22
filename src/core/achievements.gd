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
	&"roadkill": ["I am roadkill", "Take the full force of a car's splash."],
	&"pro": ["I am pro", "Finish 5 different streets in a row without a restart."],
}
const PATIENT_SHARE := 0.5     # of wet_max, dried off in one spell
const ROADKILL_SHARE := 0.8    # of wet_car_splash: nothing much was in the way
const PRO_STREETS := 5

var steam: Object              # the GodotSteam singleton, once it is the one showing achievements
var unlocked: Array[StringName] = []
var clean: Array[String] = []  # streets finished in a row without a restart; empty while a street is being walked
var _carried: Array[String] = []   # `clean` as it was when this street began, given back on finishing it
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


func street_finished(id: String, wet_pct: float, checkpoint_restarts: int) -> void:
	if Game.autopilot:
		return
	clean = _carried
	_carried = []
	if checkpoint_restarts > 0:
		clean = []
	elif not clean.has(id):
		clean.append(id)
	if clean.size() >= PRO_STREETS:
		unlock(&"pro")
	match roundi(wet_pct):   # as the score card shows it: a true 100 ends the walk, 99.5 gets him in
		0: unlock(&"dry")
		100: unlock(&"got_wet")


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
	return {"unlocked": unlocked, "clean": clean}


func restore(saved: Variant) -> void:
	unlocked = []
	clean = []
	if not saved is Dictionary:
		return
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
