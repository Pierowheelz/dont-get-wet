class_name DuelInput
extends RefCounted
## One local deathmatch player's controls (Player.duel_slot 0 or 1): their own gamepad and their own
## keyboard set, read straight off the devices, so neither player's input can reach the other and
## none of the campaign's actions (Inputs) are involved. Directions are the street's, not the
## walker's: left is -X whichever way he faces.
##   pad:       left stick walk, right stick aim / tilt, RT open, LT hurry, RB fire
##   keys, P1:  A / D walk, Q / E aim, Space open, Shift hurry, F fire
##   keys, P2:  ← / → walk, J / L aim, I open, K hurry, O fire
## Each slot plays with the device seated in it on the join screen (`seats`): one gamepad, or one of
## the two keyboard sets. A slot left AUTO (no join screen: tests, --deathmatch) has both its own key
## set and a pad: the first two pads connected, in slot order. Such a slot keeps its pad while it stays
## connected; one whose pad went away takes the next free pad to connect (Godot hands a reconnected
## pad its old id back when it is free), and plays on its keyboard set meanwhile.

const STICK_DEADZONE := 0.15
const TRIGGER_DEADZONE := 0.08
const AIM_REST := 0.3            # a right stick pushed less than this far leaves the furled shaft down
const STICK_PUSH := 0.6          # a left stick pushed this far sideways is one move on a menu, until it's let go
const COLORS := [UIStyle.RAIN, UIStyle.AMBER]   # P1's and P2's, wherever they are named
const RAMP := 10.0               # keys reach full in ~0.1 s, like Inputs

const KEYS: Array[Dictionary] = [
	{"left": KEY_A, "right": KEY_D, "aim_left": KEY_Q, "aim_right": KEY_E, "open": KEY_SPACE, "hurry": KEY_SHIFT, "fire": KEY_F},
	{"left": KEY_LEFT, "right": KEY_RIGHT, "aim_left": KEY_J, "aim_right": KEY_L, "open": KEY_I, "hurry": KEY_K, "fire": KEY_O},
]

## Seat values: a gamepad's device id (>= 0), or one of these.
const AUTO := -1                 # the slot's own key set and an automatically assigned pad
const KEYS_LEFT := -2            # the left key set (A / D, Space ...) only
const KEYS_RIGHT := -3           # the right key set (← / →, I ...) only

static var seats: Array[int] = [AUTO, AUTO]
static var _pads: Array[int] = [-1, -1]
static var _pushed := {}         # pad -> -1 / 0 / +1, the side its left stick is held to on a menu

var slot: int
## Filled by poll(), once per physics frame.
var walk := 0.0                  # -1..1 along the street (+ toward +X)
var open := 0.0                  # 0..1
var hurry := 0.0                 # 0..1
var fire := false
var tilt := 0.0                  # -1..1 the open canopy's lean (+ toward +X)
var aim_x := 0.0                 # the furled shaft's aim: sideways (+ toward +X) and up, see aim()
var aim_up := 0.0
var aim_by_stick := false
var _keys: Dictionary
var _eased := {}


func _init(p_slot: int) -> void:
	slot = p_slot
	_keys = KEYS[p_slot]


## What a seat value is called on screen.
static func device_name(seat: int) -> String:
	match seat:
		KEYS_LEFT:
			return "Keyboard  A / D"
		KEYS_RIGHT:
			return "Keyboard  ← / →"
		AUTO:
			return ""
	var pad := Input.get_joy_name(seat)
	return "Gamepad %d" % (seat + 1) + ("  ·  " + pad if pad != "" else "")


## How a seat's player picks something from a row on screen.
static func pick_keys(seat: int) -> String:
	match seat:
		KEYS_LEFT:
			return "A / D to choose  ·  Space to keep it"
		KEYS_RIGHT:
			return "← / → to choose  ·  Enter to keep it"
	return "Left / right to choose  ·  A to keep it"


## The device a join-screen press came from, and what it asked for: [seat value, action] with action
## one of &"join" (A, Space for the left keys, Enter for the right), &"back" (B), &"left", &"right";
## [] for anything else. Moves come from the D-pad, the left stick (one per push) and arrow / A D keys.
static func join_event(event: InputEvent) -> Array:
	var b := event as InputEventJoypadButton
	if b and b.pressed:
		var act: StringName = {JOY_BUTTON_A: &"join", JOY_BUTTON_START: &"join", JOY_BUTTON_B: &"back",
			JOY_BUTTON_DPAD_LEFT: &"left", JOY_BUTTON_DPAD_RIGHT: &"right"}.get(b.button_index, &"")
		return [b.device, act] if act != &"" else []
	var m := event as InputEventJoypadMotion
	if m and m.axis == JOY_AXIS_LEFT_X:
		var held: int = _pushed.get(m.device, 0)
		var side := held
		if absf(m.axis_value) >= STICK_PUSH:
			side = 1 if m.axis_value > 0.0 else -1
		elif absf(m.axis_value) < STICK_PUSH * 0.5:
			side = 0
		_pushed[m.device] = side
		return [m.device, &"left" if side < 0 else &"right"] if side != held and side != 0 else []
	var k := event as InputEventKey
	if k and k.pressed and not k.echo:
		match k.physical_keycode:
			KEY_SPACE:
				return [KEYS_LEFT, &"join"]
			KEY_A:
				return [KEYS_LEFT, &"left"]
			KEY_D:
				return [KEYS_LEFT, &"right"]
			KEY_ENTER, KEY_KP_ENTER:
				return [KEYS_RIGHT, &"join"]
			KEY_LEFT:
				return [KEYS_RIGHT, &"left"]
			KEY_RIGHT:
				return [KEYS_RIGHT, &"right"]
	return []


## The pad (device id) each slot plays with after `connected` changes: a slot keeps a pad that is
## still connected, and empty slots take the lowest free ids in slot order. -1: no pad.
static func assign(pads: Array[int], connected: Array) -> Array[int]:
	var out: Array[int] = []
	for p in pads:
		out.append(p if connected.has(p) else -1)
	var free := connected.filter(func(d: int) -> bool: return not out.has(d))
	free.sort()
	for i in out.size():
		if out[i] < 0 and not free.is_empty():
			out[i] = free.pop_front()
	return out


## The pad slot `s` plays with right now, or -1.
static func pad_for(s: int) -> int:
	_pads = assign(_pads, Input.get_connected_joypads())
	return _pads[s]


## Reads this slot's controls; `pad` overrides its assigned pad (tests drive synthetic devices).
func poll(delta: float, pad := -2) -> void:
	var seat := seats[slot]
	_keys = KEYS[slot] if seat == AUTO else (KEYS[KEYS_LEFT - seat] if seat < AUTO else {})
	if pad == -2:
		pad = pad_for(slot) if seat == AUTO else maxi(seat, -1)
	var stick_x := _stick(pad, JOY_AXIS_LEFT_X)
	var keys_x := _ease(&"walk", _axis_keys(&"left", &"right"), delta)
	walk = stick_x if absf(stick_x) > absf(keys_x) else keys_x
	open = maxf(_trigger(pad, JOY_AXIS_TRIGGER_RIGHT), _ease(&"open", _down(&"open"), delta))
	hurry = maxf(_trigger(pad, JOY_AXIS_TRIGGER_LEFT), _ease(&"hurry", _down(&"hurry"), delta))
	fire = _down(&"fire") > 0.0 or pad >= 0 and Input.is_joy_button_pressed(pad, JOY_BUTTON_RIGHT_SHOULDER)
	var rx := _stick(pad, JOY_AXIS_RIGHT_X)
	var up := maxf(-_stick(pad, JOY_AXIS_RIGHT_Y), 0.0)
	var keys_aim := _ease(&"aim", _axis_keys(&"aim_left", &"aim_right"), delta)
	aim_by_stick = Vector2(rx, up).length() > AIM_REST
	aim_x = rx if aim_by_stick else keys_aim
	aim_up = up if aim_by_stick else 0.0
	tilt = rx if absf(rx) > absf(keys_aim) else keys_aim


## Where the furled shaft is aimed: radians from upright (+ toward +X, within max_tilt), or NAN with
## the aim at rest (it hangs at his side). The stick aims by its direction (sideways, or up
## overhead); the keys by how far they are pushed, as they tilt the open canopy.
func aim(max_tilt: float) -> float:
	if aim_by_stick:
		return clampf(atan2(aim_x, aim_up), -max_tilt, max_tilt)
	if absf(aim_x) > 0.05:
		return clampf(aim_x, -1.0, 1.0) * max_tilt
	return NAN


func _down(key: StringName) -> float:
	return 1.0 if _keys.has(key) and Input.is_physical_key_pressed(_keys[key]) else 0.0


func _axis_keys(neg: StringName, pos: StringName) -> float:
	return _down(pos) - _down(neg)


func _ease(name: StringName, target: float, delta: float) -> float:
	var v := move_toward(float(_eased.get(name, 0.0)), target, RAMP * delta)
	_eased[name] = v
	return v


static func _stick(pad: int, axis: JoyAxis) -> float:
	if pad < 0:
		return 0.0
	var v := Input.get_joy_axis(pad, axis)
	return signf(v) * inverse_lerp(STICK_DEADZONE, 1.0, clampf(absf(v), STICK_DEADZONE, 1.0))


static func _trigger(pad: int, axis: JoyAxis) -> float:
	if pad < 0:
		return 0.0
	return clampf(inverse_lerp(TRIGGER_DEADZONE, 1.0 - TRIGGER_DEADZONE, Input.get_joy_axis(pad, axis)), 0.0, 1.0)
