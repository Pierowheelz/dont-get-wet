extends "res://src/ui/hud.gd"
## Each player's colour follows them through a crossover. The meters follow screen order.

const COLORS := [UIStyle.RAIN, UIStyle.AMBER]


func _ready() -> void:
	_setup_canvas()
	_meters = DrawBox.new(_draw_duel, Vector2.ZERO, true)
	_meters.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_meters)
	# Either controller matters, even if the other one sent the most recent input.
	Input.joy_connection_changed.connect(_pad_changed)


func _pad_changed(_device: int, connected: bool) -> void:
	if not connected:
		_pause_when_away()


func _process(delta: float) -> void:
	_t += delta
	if not level.finished and not Game._building and Input.is_action_just_pressed(&"pause"):
		_toggle_pause()


func _draw_duel(ci: Control) -> void:
	var a: Player = level.player
	var b: Player = level.player2
	var left := a if a.position.x <= b.position.x else b
	var right := b if left == a else a
	var l: Vector2 = level.duel_camera.screen_point(left)
	var r: Vector2 = level.duel_camera.screen_point(right)
	# Keep tags readable even when both walkers stand in the same spot.
	var spread := maxf(0.0, (70.0 - (r.x - l.x)) * 0.5)
	_draw_player(ci, left, 52.0, l + Vector2(-spread, 20))
	_draw_player(ci, right, ci.size.x - 472.0, r + Vector2(spread, 20))


func _draw_player(ci: Control, p: Player, x: float, tag: Vector2) -> void:
	var color: Color = COLORS[p.duel_slot]
	var name_tag := "P%d" % (p.duel_slot + 1)
	var shadow := Color(0, 0, 0, 0.8)
	var wet := p.wet / p.wet_max()
	var wet_color := color.lerp(C_BAD, 0.6 + 0.35 * sin(_t * 9.0)) if wet >= 0.8 else color
	_rounded(ci, Rect2(x - 18, 24, 456, 134), 8, Color(UIStyle.INK, 0.76))
	_caption(ci, Vector2(x, 80), name_tag, UIStyle.F_TITLE, 58, color, shadow)
	UIStyle.draw_drop(ci, Vector2(x + 23, 116), 38, C_TEXT, wet_color, wet)
	x += 68
	_caption(ci, Vector2(x, 62), "%d%% WET" % floori(wet * 100.0), UIStyle.F_COND, 30, C_TEXT, shadow)
	_bar(ci, Rect2(x, 74, 352, 15), wet, wet_color)
	var stamina := C_BAD if p.exhausted else C_TEXT
	_caption(ci, Vector2(x, 119), "EXHAUSTED" if p.exhausted else "STAMINA", UIStyle.F_COND, 20, stamina, shadow)
	_bar(ci, Rect2(x, 127, 158, 8), p.stamina / Tun.f("stamina_max"), stamina)
	_caption(ci, Vector2(x + 194, 119), "WATER", UIStyle.F_COND, 20, C_TEXT, shadow)
	var step := 162.0 / p.gun.capacity()
	for i in p.gun.capacity():
		_bar(ci, Rect2(x + 194 + i * step, 127, step - 4, 8), p.gun.shots - i, color)
	tag.y = minf(tag.y, ci.size.y - 54)
	_rounded(ci, Rect2(tag.x - 29, tag.y, 58, 38), 6, UIStyle.INK)
	ci.draw_colored_polygon(PackedVector2Array([tag + Vector2(-8, 0), tag + Vector2(0, -9), tag + Vector2(8, 0)]), color)
	ci.draw_string(UIStyle.F_BOLD, tag + Vector2(-29, 28), name_tag, HORIZONTAL_ALIGNMENT_CENTER, 58, 26, color)


func _toggle_pause() -> void:
	if _pause:
		_pause.queue_free()
		_pause = null
		get_tree().paused = false
		return
	get_tree().paused = true
	_sound.play(&"ui_confirm", -6.0)
	_pause = _panel("PAUSED", _street(), "First to 100% wet loses.", [
		["Resume", _toggle_pause],
		["Restart", _restart],
		["Change street", Game.goto_menu.bind(true)],
		["Main menu", Game.goto_menu],
	], true)


func _street() -> String:
	return "LOCAL DEATHMATCH   /   " + String(level.data.get("name", "")).to_upper()


func _restart() -> void:
	Game.play_deathmatch(level.level_id)


func show_winner(winner: int) -> void:
	var title := "DRAW" if winner == 0 else "PLAYER %d WINS" % winner
	var stats := "P1  %d%% wet     ·     P2  %d%% wet" % [
		floori(level.player.wet / Tun.f("wet_max") * 100.0),
		floori(level.player2.wet / Tun.f("wet_max") * 100.0)]
	_sound.play(&"win_sting", -4.0)
	_overlay = _panel(title, _street(), stats, [
		["Rematch", _restart],
		["Change street", Game.goto_menu.bind(true)],
		["Main menu", Game.goto_menu],
	], false)
