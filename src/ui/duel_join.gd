extends VBoxContainer
## The local deathmatch's join screen, a page of the title menu. Each player joins with their own
## device (A on a gamepad, Space on the left keys, Enter on the right keys), takes the first free side,
## and moves between P1 and P2 with their own left / right; moving onto the other player's side swaps
## them. With both sides taken, either player confirms. B takes a gamepad out again; Esc, or B on a pad
## that hasn't joined, leaves. The sides end up in DuelInput.seats.

signal started
signal cancelled

const STICK_PUSH := 0.6          # a left stick pushed this far sideways is one move, until it's let go
const COLORS := [UIStyle.RAIN, UIStyle.AMBER]

var sound: UISound
var seats: Array[int] = [DuelInput.AUTO, DuelInput.AUTO]
var _cards: Array[Label] = []
var _status: Label
var _stick := {}                 # pad -> -1 / 0 / +1, the side its stick is held to


func _ready() -> void:
	add_theme_constant_override("separation", 26)
	# Coming back from the street picker: the players are still seated.
	var pads := Input.get_connected_joypads()
	if DuelInput.seats.all(func(s: int) -> bool: return s < DuelInput.AUTO or pads.has(s)):
		seats = DuelInput.seats.duplicate()
	add_child(UIStyle.label("LOCAL DEATHMATCH   /   JOIN", &"HeaderSmall", 0, UIStyle.AMBER))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 28)
	add_child(row)
	for i in 2:
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(500, 150)
		row.add_child(card)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 14)
		card.add_child(box)
		box.add_child(UIStyle.label("PLAYER %d" % (i + 1), &"HeaderSmall", 0, COLORS[i]))
		var who := UIStyle.label("", &"BodyLabel", 26)
		box.add_child(who)
		_cards.append(who)
	_status = UIStyle.label("", &"BodyLabel", 26)
	add_child(_status)
	add_child(UIStyle.label("Join:  A on a gamepad  ·  Space (A / D keys)  ·  Enter (← / → keys)\n"
		+ "Left / right to switch sides  ·  B to drop out  ·  Esc to go back", &"BodyLabel", 22, UIStyle.MUTED))
	Input.joy_connection_changed.connect(_pad_changed)
	_refresh()


func _input(event: InputEvent) -> void:
	var press := DuelInput.join_event(event)
	var m := event as InputEventJoypadMotion
	if m and m.axis == JOY_AXIS_LEFT_X:
		var held: int = _stick.get(m.device, 0)
		var side := held
		if absf(m.axis_value) >= STICK_PUSH:
			side = 1 if m.axis_value > 0.0 else -1
		elif absf(m.axis_value) < STICK_PUSH * 0.5:
			side = 0
		if side != held and side != 0:
			press = [m.device, &"left" if side < 0 else &"right"]
		_stick[m.device] = side
	if press.is_empty():
		if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"pause"):
			get_viewport().set_input_as_handled()
			cancelled.emit()
		return
	get_viewport().set_input_as_handled()
	handle(press[0], press[1])


## One join-screen press from `device` (a DuelInput seat value).
func handle(device: int, action: StringName) -> void:
	var at := seats.find(device)
	match action:
		&"join":
			if at < 0:
				var free := seats.find(DuelInput.AUTO)
				if free < 0:
					return
				seats[free] = device
				_play(&"ui_confirm")
			elif not seats.has(DuelInput.AUTO):
				DuelInput.seats = seats.duplicate()
				_play(&"ui_confirm")
				started.emit()
				return
		&"back":
			if at < 0:
				cancelled.emit()
				return
			seats[at] = DuelInput.AUTO
			_play(&"ui_back")
		&"left", &"right":
			var to := 0 if action == &"left" else 1
			if at < 0 or at == to:
				return
			seats[at] = seats[to]
			seats[to] = device
			_play(&"ui_move")
	_refresh()


func _pad_changed(device: int, connected: bool) -> void:
	if not connected and seats.has(device):
		seats[seats.find(device)] = DuelInput.AUTO
		_refresh()


func _refresh() -> void:
	for i in 2:
		var seat := seats[i]
		_cards[i].text = "Press A, Space or Enter to join" if seat == DuelInput.AUTO else DuelInput.device_name(seat)
		_cards[i].modulate = UIStyle.MUTED if seat == DuelInput.AUTO else UIStyle.CREAM
	var n := seats.count(DuelInput.AUTO)
	_status.text = ["Both in. Press A, Space or Enter to pick a street.", "Waiting for one more player.",
		"Waiting for players."][n]
	_status.modulate = UIStyle.AMBER if n == 0 else UIStyle.CREAM


func _play(s: StringName) -> void:
	if sound:
		sound.play(s)
