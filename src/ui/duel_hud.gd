extends "res://src/ui/hud.gd"
## Each player's colour follows them through a crossover. The meters follow screen order. Between them
## a strip of the street shows where both players and the parcels are, on screen or not, over the round
## and the storm's countdown.

const COLORS := DuelInput.COLORS
const STRIP_MARGIN := 570.0    # px from either edge of the screen to the strip: clear of the players' panels
const STRIP_Y := 88.0
const STRIP_SPAN := 150.0      # m of street the strip covers, round the middle; anyone further out sits at its end
const STORM_WARN_S := 20       # s before the storm its countdown turns amber

const PANEL_H := 130.0
const DRAWER_H := 52.0         # how much further a player's panel pulls down to show their upgrades...
const DRAWER_S := 3.0          # ...for this long after they take a parcel
const DRAWER_SLIDE_S := 0.25
var _gained: Array[StringName] = [&"", &""]   # by duel_slot: the upgrade each player took last,
var _show_s := [0.0, 0.0]                     # s their upgrades stay down for,
var _drawer := [0.0, 0.0]                     # and how far down they are, 0..1
var _round := Game.duel_match.round_number()
var _pick: DuelPick            # the loser choosing an upgrade between rounds, or null


func _ready() -> void:
	_setup_canvas()
	_meters = DrawBox.new(_draw_duel, Vector2.ZERO, true)
	_meters.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_meters)
	level.parcels.taken.connect(func(by: Player, u: StringName) -> void:
		_gained[by.duel_slot] = u
		_show_s[by.duel_slot] = DRAWER_S)
	# Either controller matters, even if the other one sent the most recent input.
	Input.joy_connection_changed.connect(_pad_changed)


func _pad_changed(_device: int, connected: bool) -> void:
	if not connected:
		_pause_when_away()


func _process(delta: float) -> void:
	_t += delta
	if not get_tree().paused:
		for i in 2:
			_show_s[i] -= delta
			_drawer[i] = move_toward(_drawer[i], 1.0 if _show_s[i] > 0.0 else 0.0, delta / DRAWER_SLIDE_S)
	if (not level.finished or _pick) and not Game._building and Input.is_action_just_pressed(&"pause"):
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
	_draw_strip(ci)


func _draw_strip(ci: Control) -> void:
	var x0 := STRIP_MARGIN
	var x1 := ci.size.x - STRIP_MARGIN
	var span := minf(STRIP_SPAN, level.end_x)
	var from: float = (level.end_x - span) * 0.5
	var at := func(x: float) -> float: return lerpf(x0, x1, clampf((x - from) / span, 0.0, 1.0))
	var stormy: bool = level.storm > 0.0
	var eta := ceili(Tun.f("duel_storm_at_s") - level.elapsed)
	var news := "STORM!  COVER LEAKS, NOTHING DRIES" if stormy else "STORM IN %s" % UIStyle.fmt_time(eta)
	var color := C_BAD if stormy and (level.storm >= 1.0 or sin(_t * 9.0) > 0.0) else (UIStyle.AMBER if eta <= STORM_WARN_S else C_TEXT)
	ci.draw_string(UIStyle.F_COND, Vector2(x0, STRIP_Y + 40), "ROUND %d   ·   %s" % [_round, news], HORIZONTAL_ALIGNMENT_CENTER,
		x1 - x0, UIStyle.text_size(26), color)
	ci.draw_line(Vector2(x0, STRIP_Y + 1), Vector2(x1, STRIP_Y + 1), Color(0, 0, 0, 0.5), 6.0, true)
	ci.draw_line(Vector2(x0, STRIP_Y), Vector2(x1, STRIP_Y), Color(1, 1, 1, 0.25), 4.0, true)
	for parcel: Node3D in level.parcels.lying.values():
		var c := Vector2(at.call(parcel.position.x), STRIP_Y)
		ci.draw_rect(Rect2(c - Vector2(9, 8), Vector2(18, 16)), UIStyle.INK)
		ci.draw_rect(Rect2(c - Vector2(7, 6), Vector2(14, 12)), UIStyle.GOLD)
	for p: Player in [level.player, level.player2]:
		var phase: float = level.elapsed * 7.0 if p.speed > 0.05 else 0.0
		var feet := Vector2(at.call(p.position.x), STRIP_Y - 1)
		UIStyle.draw_walker(ci, feet + Vector2(1, 2), 36.0, Color(0, 0, 0, 0.5), phase)
		UIStyle.draw_walker(ci, feet, 36.0, COLORS[p.duel_slot], phase)


func _draw_player(ci: Control, p: Player, x: float, tag: Vector2) -> void:
	var color: Color = COLORS[p.duel_slot]
	var name_tag := "P%d" % (p.duel_slot + 1)
	var shadow := Color(0, 0, 0, 0.8)
	var wet := p.wet / p.wet_max()
	var wet_color := color.lerp(C_BAD, 0.6 + 0.35 * sin(_t * 9.0)) if wet >= 0.8 else color
	var down := smoothstep(0.0, 1.0, _drawer[p.duel_slot])
	var panel := Rect2(x - 18, 24, 456, PANEL_H + DRAWER_H * down)
	_rounded(ci, panel, 8, Color(UIStyle.INK, 0.76))
	if down > 0.5:
		for i in Run.UPGRADES.size():
			_draw_tier(ci, p, Run.UPGRADES[i], Vector2(x + i * 86, panel.end.y - 28), color, down * 2.0 - 1.0)
	_caption(ci, Vector2(x, 80), name_tag, UIStyle.F_TITLE, 58, color, shadow)
	UIStyle.draw_drop(ci, Vector2(x + 23, 116), 38, C_TEXT, wet_color, wet)
	x += 68
	_caption(ci, Vector2(x, 62), "%d%% WET" % floori(wet * 100.0), UIStyle.F_COND, 30, C_TEXT, shadow)
	_bar(ci, Rect2(x, 74, 352, 15), wet, wet_color)
	for i in DuelMatch.WINS:
		UIStyle.draw_umbrella(ci, Vector2(x + 262 + i * 36, 52), 28.0, color if i < Game.duel_match.wins[p.duel_slot] else Color(1, 1, 1, 0.16))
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


## One upgrade in a player's pulled-down panel: its name over a pip for each tier. The one just gained flashes.
func _draw_tier(ci: Control, p: Player, u: StringName, at: Vector2, color: Color, alpha: float) -> void:
	var tier := p.tier(u)
	var lit := UIStyle.GOLD if u == _gained[p.duel_slot] and sin(_t * 16.0) > 0.0 else color
	_caption(ci, at, DuelParcels.label(u), UIStyle.F_COND, 18, Color(lit, alpha) if tier > 0 else Color(UIStyle.MUTED, UIStyle.MUTED.a * alpha),
		Color(0, 0, 0, 0.8 * alpha))
	for i in DuelParcels.TIER_MAX:
		ci.draw_rect(Rect2(at + Vector2(i * 22, 8), Vector2(18, 6)), Color(lit, alpha) if i < tier else Color(1, 1, 1, 0.14 * alpha))


func _toggle_pause() -> void:
	if _pause:
		_pause.queue_free()
		_pause = null
		get_tree().paused = level.finished   # between rounds the street stays frozen
		if _overlay:
			_overlay.show()
		return
	get_tree().paused = true
	if _overlay:
		_overlay.hide()
	_sound.play(&"ui_confirm", -6.0)
	_pause = _panel("PAUSED", _street(), Game.duel_match.caption(), [
		["Resume", _toggle_pause],
		["Restart match", _restart],
		["Change street", Game.goto_menu.bind(true)],
		["Main menu", Game.goto_menu],
	], true)


func _street() -> String:
	return "LOCAL DEATHMATCH   /   " + String(level.data.get("name", "")).to_upper()


func _restart() -> void:
	Game.play_deathmatch(level.level_id)


## The end of a round `winner` (a duel_slot, -1 for a draw) has won: the loser picks an upgrade and the next
## one starts, unless that was the match.
func show_round(winner: int) -> void:
	var duel := Game.duel_match
	var body := duel.score()
	for p: Player in [level.player, level.player2]:
		body += "\nP%d   %d%% wet   ·   %s" % [p.duel_slot + 1, floori(p.wet / p.wet_max() * 100.0), DuelMatch.upgrades_text(p.tiers)]
	var leave := [["Change street", Game.goto_menu.bind(true)], ["Main menu", Game.goto_menu]]
	var kicker := "ROUND %d   /   %s" % [_round, String(level.data.get("name", "")).to_upper()]
	_sound.play(&"win_sting", -4.0)
	if winner < 0:
		_overlay = _panel("DRAW", kicker, body, [["Play it again", Game.play_round]] + leave, false)
	elif duel.winner() >= 0:
		_overlay = _panel("PLAYER %d WINS THE MATCH" % (winner + 1), kicker, body, [["Rematch", _restart]] + leave, false)
	else:
		_overlay = _panel("PLAYER %d WINS" % (winner + 1), kicker, body, [], false)
		_pick = DuelPick.new()
		_pick.slot = 1 - winner
		_pick.sound = _sound
		_pick.picked.connect(func(u: StringName) -> void:
			duel.keep(1 - winner, u)
			_pick = null
			Game.play_round())
		_overlay.get_child(0).get_child(0).add_child(_pick)
