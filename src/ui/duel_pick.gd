class_name DuelPick
extends VBoxContainer
## Between rounds of a deathmatch: the round's loser picks an upgrade to keep, with their own device
## only, so the winner's mashing can't pick for them. A mouse works for either.

signal picked(upgrade: StringName)

const GRACE_S := 0.8             # presses left over from the round don't count
const CARD := Vector2(250, 150)

var slot := 0
var sound: UISound
var at := 0
var _cards: Array[PanelContainer] = []
var _t := 0.0
var _done := false


func _ready() -> void:
	add_theme_constant_override("separation", 18)
	var head := UIStyle.label("PLAYER %d, PICK AN UPGRADE TO KEEP" % (slot + 1), &"HeaderSmall", 0, DuelInput.COLORS[slot])
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(head)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(row)
	for i in Run.UPGRADES.size():
		row.add_child(_card(i))
	var how := UIStyle.label(DuelInput.pick_keys(DuelInput.seats[slot]), &"BodyLabel", 22, UIStyle.MUTED)
	how.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(how)
	_refresh()


func _card(i: int) -> PanelContainer:
	var u: StringName = Run.UPGRADES[i]
	var card := PanelContainer.new()
	card.custom_minimum_size = CARD
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(box)
	box.add_child(UIStyle.label(DuelParcels.label(u), &"HeaderSmall"))
	var what := UIStyle.label(DuelParcels.effect(u), &"BodyLabel", 22)
	what.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(what)
	var has := int(Game.duel_match.kept[slot].get(u, 0))
	if has > 0:
		box.add_child(UIStyle.label("You keep %d already" % has, &"BodyLabel", 20, UIStyle.GOLD))
	card.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			at = i
			_refresh()
			_confirm())
	_cards.append(card)
	return card


func _process(delta: float) -> void:
	_t += delta


func _input(event: InputEvent) -> void:
	# Start pauses, though on the join screen it also joins.
	if not is_visible_in_tree() or event.is_action_pressed(&"pause"):
		return
	var press := DuelInput.join_event(event)
	if not press.is_empty():
		get_viewport().set_input_as_handled()
		handle(press[0], press[1])


## One press from `device` (a DuelInput seat value). Only the loser's counts, or anyone's if theirs is gone.
func handle(device: int, action: StringName) -> void:
	var seat := DuelInput.seats[slot]
	if device != seat and seat != DuelInput.AUTO and (seat < 0 or Input.get_connected_joypads().has(seat)):
		return
	match action:
		&"join":
			_confirm()
		&"left", &"right":
			at = posmod(at + (-1 if action == &"left" else 1), _cards.size())
			sound.play(&"ui_move")
			_refresh()


func _confirm() -> void:
	if _done or _t < GRACE_S:
		return
	_done = true
	sound.play(&"token", -4.0, 1.15)
	picked.emit(Run.UPGRADES[at])


func _refresh() -> void:
	for i in _cards.size():
		_cards[i].self_modulate = DuelInput.COLORS[slot] * 2.2 if i == at else Color.WHITE
		_cards[i].modulate.a = 1.0 if i == at else 0.55
