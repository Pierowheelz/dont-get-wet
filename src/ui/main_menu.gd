extends Control
## Title screen: a rainy street behind the title, the main menu, a replay list and settings.

const Backdrop := preload("res://src/ui/menu_backdrop.gd")
const Drips := preload("res://src/ui/title_drips.gd")
const PostFX := preload("res://src/fx/post_fx.gd")
const LEFT := 132.0
const COL_W := 560.0
const MAIN_Y := 490.0
const TITLE_Y := 150.0
const SUB_Y := 380.0
const SUB_TITLE_SCALE := 0.6
const MIN_TITLE_SCALE := 0.4  # a long list scrolls rather than shrink the title past this
const TITLE_GAP := 24.0
const HINTS_BOTTOM := 84.0   # hints sit this far above the bottom edge
const HINTS_H := 44.0
const FOOTER_GAP := 24.0
const CREDITS_SCROLL := 600.0   # px/s with a stick pushed all the way
const STICK_DEADZONE := 0.15

var _ui: CanvasLayer
var _root: Control
var _page: VBoxContainer
var _page_name := ""
var _title_box: VBoxContainer
var _fade: ColorRect
var _bg_fade: ColorRect
var _dialog: ConfirmDialog
var _post: CanvasLayer
var _sound: UISound
var _hints: KeyHints
var _busy := false
var _feedback: Button
var _backdrop: Node3D
var _outside: Tween             # to the achievement for leaving this screen up
var _credits_text: RichTextLabel
var _stick_y := {}   # JoyAxis -> last value, for scrolling the credits


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sound = UISound.new()
	add_child(_sound)
	_backdrop = Backdrop.new()
	add_child(_backdrop)
	_backdrop.loop_soon.connect(_dip_to_black)
	_set_painterly(bool(Game.settings.get("painterly", true)))

	_ui = CanvasLayer.new()
	_ui.layer = 5
	add_child(_ui)
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_root)
	# Backdrop-only fade (under the title and menu) for hiding the street loop.
	_bg_fade = ColorRect.new()
	_bg_fade.color = Color(0, 0, 0, 0)
	_bg_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_bg_fade)
	_shades()
	_build_title()

	_page = VBoxContainer.new()
	_page.position = Vector2(LEFT, MAIN_Y)
	_page.custom_minimum_size = Vector2(COL_W, 0)
	_page.add_theme_constant_override("separation", 12)
	_root.add_child(_page)

	_hints = KeyHints.new([["A", "Enter", "Select"], ["B", "Esc", "Back"]])
	_hints.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_hints.position = Vector2(LEFT, -84)
	_root.add_child(_hints)
	var ver := UIStyle.label("A game by Peter Wells  ·  v%s alpha" % ProjectSettings.get_setting("application/config/version", "0.1.0"), &"CaptionLabel")
	ver.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	ver.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	ver.position = Vector2(-520, -84)
	ver.custom_minimum_size = Vector2(460, 0)
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_root.add_child(ver)
	_feedback = Button.new()
	_feedback.text = "Send feedback"
	_feedback.theme_type_variation = &"SmallButton"
	_feedback.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_feedback.offset_left = -340
	_feedback.offset_right = -60
	_feedback.offset_top = -150
	_feedback.offset_bottom = -96
	_feedback.pressed.connect(func() -> void:
		if _busy or _dialog != null:
			return
		_sound.play(&"ui_confirm")
		_feedback.text = Game.open_feedback()
		_feedback.create_tween().tween_callback(func() -> void: _feedback.text = "Send feedback").set_delay(3.0))
	_feedback.mouse_entered.connect(func() -> void:
		if _dialog == null:
			_feedback.grab_focus())
	_root.add_child(_feedback)

	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 1)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_fade)
	create_tween().tween_property(_fade, "color:a", 0.0, 2.2).set_trans(Tween.TRANS_SINE)

	_outside = create_tween()
	_outside.tween_callback(Game.achievements.unlock.bind(&"outside")).set_delay(Achievements.OUTSIDE_S)

	UISound.start_menu_music(get_tree())
	var page := "deathmatch" if Game.pick_duel_street else "main"
	Game.pick_duel_street = false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--page="):
			page = a.trim_prefix("--page=")
	var pages := {"settings": _settings, "replay": _replay_list, "credits": _credits, "achievements": _achievements, "deathmatch": _deathmatch,
		"join": _duel_join}
	pages.get(page, _main_buttons).call()
	if GraphicsCheck.should_run():
		var check := GraphicsCheck.new()
		check.decided.connect(_on_graphics_checked)
		add_child(check)


# --- layout -----------------------------------------------------------------------------------

func _shades() -> void:
	# Darken the left of the frame (title + menu) and the bottom edge, keep the street visible.
	var left := TextureRect.new()
	left.texture = _gradient(Vector2(0, 0), Vector2(1, 0), [
		[0.0, Color(UIStyle.INK, 0.95)], [0.55, Color(UIStyle.INK, 0.86)], [1.0, Color(UIStyle.INK, 0.0)]])
	left.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	left.offset_right = 1300
	left.stretch_mode = TextureRect.STRETCH_SCALE
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(left)
	# Soft radial pool of shadow behind the title so lit shop signs don't ghost through it.
	var halo := TextureRect.new()
	var hg := _gradient(Vector2(0.5, 0.5), Vector2(1.0, 0.5), [
		[0.0, Color(UIStyle.INK, 0.8)], [0.6, Color(UIStyle.INK, 0.55)], [1.0, Color(UIStyle.INK, 0.0)]])
	hg.fill = GradientTexture2D.FILL_RADIAL
	halo.texture = hg
	halo.stretch_mode = TextureRect.STRETCH_SCALE
	halo.position = Vector2(-160, 40)
	halo.size = Vector2(1500, 480)
	halo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(halo)
	var bottom := TextureRect.new()
	bottom.texture = _gradient(Vector2(0, 1), Vector2(0, 0), [
		[0.0, Color(UIStyle.INK, 0.85)], [1.0, Color(UIStyle.INK, 0.0)]])
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_top = -220
	bottom.stretch_mode = TextureRect.STRETCH_SCALE
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(bottom)


func _gradient(from: Vector2, to: Vector2, stops: Array) -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array()
	g.colors = PackedColorArray()
	for s: Array in stops:
		g.add_point(float(s[0]), s[1])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill_from = from
	t.fill_to = to
	t.width = 256
	t.height = 256
	return t


func _build_title() -> void:
	_title_box = VBoxContainer.new()
	_title_box.position = Vector2(LEFT, 150)
	_title_box.add_theme_constant_override("separation", 0)
	_root.add_child(_title_box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 34)
	_title_box.add_child(row)
	row.add_child(UIStyle.label("DON'T GET", &"TitleLabel"))
	var wet := UIStyle.label("WET", &"TitleLabel", 0, UIStyle.RAIN)
	row.add_child(wet)
	var drips := Drips.new()
	drips.set_anchors_preset(Control.PRESET_FULL_RECT)
	drips.offset_bottom = -30
	wet.add_child(drips)
	var tag := UIStyle.label("You aren't dressed for it.", &"ItalicLabel")
	_title_box.add_child(tag)
	# entrance
	_title_box.modulate.a = 0.0
	var tw := create_tween().set_parallel()
	tw.tween_property(_title_box, "modulate:a", 1.0, 1.6).set_delay(0.5)
	tw.tween_property(_title_box, "position:y", 150.0, 1.6).from(176.0).set_delay(0.5) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _dip_to_black() -> void:
	# Cover the walker looping back to the start of the street.
	var tw := create_tween()
	tw.tween_property(_bg_fade, "color:a", 1.0, 1.4)
	tw.tween_interval(0.9)
	tw.tween_property(_bg_fade, "color:a", 0.0, 1.6)


func _on_graphics_checked(low: bool, _gpu_ms: float) -> void:
	if not low:
		return
	_apply_quality()
	if _page_name == "settings":
		_settings()
	var note := UIStyle.label("Low graphics is on for smoother play on this computer. Change it in Settings.", &"CaptionLabel", 22, UIStyle.CREAM)
	note.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	note.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	note.offset_left = -60.0
	note.offset_right = -60.0
	note.offset_top = 48.0
	note.add_theme_constant_override("outline_size", 8)
	note.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	note.modulate.a = 0.0
	_root.add_child(note)
	var tw := note.create_tween()
	tw.tween_property(note, "modulate:a", 1.0, 0.8)
	tw.tween_interval(7.0)
	tw.tween_property(note, "modulate:a", 0.0, 1.2)
	tw.tween_callback(note.queue_free)


## Low graphics changed: rebuild the backdrop's environment and the painterly filter (its radius).
func _apply_quality() -> void:
	_backdrop.refresh_quality()
	if _post != null:
		_set_painterly(false)
		_set_painterly(true)


func _set_painterly(on: bool) -> void:
	if on and _post == null:
		_post = PostFX.new()
		add_child(_post)
	elif not on and _post != null:
		_post.queue_free()
		_post = null


# --- pages ------------------------------------------------------------------------------------

func _clear(page_name: String) -> void:
	_page_name = page_name
	_credits_text = null
	_feedback.visible = page_name == "main"
	_sound.hush()
	for c in _page.get_children():
		_page.remove_child(c)
		c.queue_free()
	_page.reset_size()   # a container only grows to fit: drop the width a wide page left behind


func _btn(text: String, cb: Callable, variation: StringName = &"", sound: StringName = &"ui_confirm", parent: Control = _page) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(COL_W, 70)
	if variation != &"":
		b.theme_type_variation = variation
	b.pressed.connect(func() -> void:
		if _busy or _dialog != null:
			return
		_sound.play(sound)
		if cb.is_valid():
			cb.call())
	b.mouse_entered.connect(func() -> void:
		if _dialog == null:
			b.grab_focus())
	parent.add_child(b)
	return b


## Places the page from its measured height. The main page sits at MAIN_Y under the full title. A
## sub-page goes as low as it can under a shrunken title while keeping clear of the key hints; if it is
## still too tall the title shrinks further.
func _fit_page() -> void:
	var title_h := _title_box.get_combined_minimum_size().y
	var main := _page_name == "main"
	var y := minf(MAIN_Y if main else SUB_Y, _page_limit() - _page.get_combined_minimum_size().y)
	var title_scale := clampf((y - TITLE_GAP - TITLE_Y) / title_h, 0.0, 1.0 if main else SUB_TITLE_SCALE)
	var tw := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_title_box, "scale", Vector2.ONE * title_scale, 0.35)
	tw.tween_property(_page, "position:y", y, 0.35)
	# The tagline is unreadable once the title shrinks this far.
	tw.tween_property(_title_box.get_child(1), "modulate:a", 1.0 if title_scale > 0.45 else 0.0, 0.35)


## The lowest a sub-page may reach, clear of the key hints.
func _page_limit() -> float:
	return _root.size.y - HINTS_BOTTOM - HINTS_H - FOOTER_GAP


func _animate_page() -> void:
	_fit_page()
	var i := 0
	for c in _page.get_children():
		if c is Control:
			var ctl := c as Control
			ctl.modulate.a = 0.0
			var tw := create_tween()
			tw.tween_interval(0.04 * i)
			tw.tween_property(ctl, "modulate:a", 1.0, 0.25)
			i += 1


func _main_buttons() -> void:
	_clear("main")
	var first: Button
	if Game.runs.is_empty():
		first = _btn("Start walking", _start_run.bind(""))
	elif Game.runs.has(""):
		first = _btn("Continue", _continue_run.bind(""))
		_page.add_child(_progress(Game.runs[""], "%d of %d streets walked   ·   %d tokens"))
	else:
		first = _slots()
	if Game.map_order().any(func(id: String) -> bool: return Game.replay_run(id) != null):
		_btn("Replay a street", _replay_list)
	if Game.gun_unlocked:
		_btn("Local deathmatch", _duel_join)
	_btn("Settings", _settings)
	if Game.achievements.in_game():
		var pair := HBoxContainer.new()
		pair.add_theme_constant_override("separation", 12)
		_page.add_child(pair)
		for b: Button in [_btn("Achievements", _achievements, &"", &"ui_confirm", pair), _btn("Credits", _credits, &"", &"ui_confirm", pair)]:
			b.custom_minimum_size.x = (COL_W - 12.0) * 0.5
	else:
		_btn("Credits", _credits)
	var quit := _btn("Quit", func() -> void: get_tree().quit(), &"", &"ui_back")
	# The feedback button lives in the footer; down from Quit reaches it, and it wraps to the top.
	quit.focus_neighbor_bottom = _feedback.get_path()
	_feedback.focus_neighbor_top = quit.get_path()
	_feedback.focus_neighbor_left = quit.get_path()
	_feedback.focus_neighbor_bottom = first.get_path()
	first.focus_neighbor_top = _feedback.get_path()
	first.grab_focus.call_deferred()
	_animate_page()


## "← Continue" / "Continue →" side by side, one per direction, each with its progress and a New run
## button once it has a save. Returns the button to focus first.
func _slots() -> Button:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_page.add_child(row)
	var mains: Array[Button] = []
	var restarts: Array[Button] = []
	var first: Button
	for side: String in Run.DIRECTIONS:
		var r: Run = Game.runs.get(side)
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 4)
		row.add_child(col)
		var word := "Continue" if r else "Start"
		var b := _btn("← " + word if side == "left" else word + " →",
			_continue_run.bind(side) if r else _start_run.bind(side), &"", &"ui_confirm", col)
		b.custom_minimum_size.x = (COL_W - 12.0) * 0.5
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT if side == "left" else HORIZONTAL_ALIGNMENT_RIGHT
		mains.append(b)
		if r == null:
			continue
		if r == Game.run or first == null:
			first = b
		var info := _progress(r, "%d of %d streets · %d tokens", side == "right")
		info.add_theme_constant_override("margin_bottom", 0)
		col.add_child(info)
		var nr := _btn("New run…", _confirm_new_run.bind(side), &"SmallButton", &"ui_confirm", col)
		nr.custom_minimum_size = Vector2(b.custom_minimum_size.x, 44)
		nr.alignment = b.alignment
		restarts.append(nr)
	for pair: Array[Button] in [mains, restarts]:
		if pair.size() == 2:
			pair[0].focus_neighbor_right = pair[1].get_path()
			pair[1].focus_neighbor_left = pair[0].get_path()
	return first


func _progress(r: Run, fmt: String, right := false) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_right" if right else "margin_left", 30)
	m.add_theme_constant_override("margin_bottom", 6)
	var l := UIStyle.label(fmt % [r.completed.size(), Game.reachable_count(r), r.tokens], &"MutedLabel")
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if right else HORIZONTAL_ALIGNMENT_LEFT
	m.add_child(l)
	return m


func _start_run(side: String) -> void:
	Game.new_run(side)
	_go_map()


func _continue_run(side: String) -> void:
	Game.resume_run(side)
	_go_map()


func _go_map() -> void:
	if Game.run.completed.is_empty():
		_leave(func() -> void: Game.play_level(Game.start_node), true)
	else:
		_leave(Game.goto_map, false)


func _leave(cb: Callable, stop_music: bool) -> void:
	_busy = true
	if stop_music:
		UISound.stop_menu_music(get_tree(), 0.8)
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, 0.45)
	tw.tween_callback(cb)


## Who plays which side, before the street. See DuelJoin.
func _duel_join() -> void:
	_clear("join")
	var join := preload("res://src/ui/duel_join.gd").new()
	join.sound = _sound
	join.started.connect(_deathmatch)
	join.cancelled.connect(func() -> void:
		_sound.play(&"ui_back")
		_main_buttons())
	_page.add_child(join)
	_animate_page()


func _deathmatch() -> void:
	_clear("deathmatch")
	_page.add_child(UIStyle.label("LOCAL DEATHMATCH   /   PICK A STREET", &"HeaderSmall", 0, UIStyle.AMBER))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 36)
	_page.add_child(row)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 10)
	row.add_child(grid)
	var pick := Game.current_level if Game.nodes.has(Game.current_level) else Game.start_node
	var streets := Game.map_order().filter(func(id: String) -> bool: return not Game.is_soon(id))
	streets.sort_custom(func(a: String, b: String) -> bool: return Game.street_number(a) < Game.street_number(b))
	for id: String in streets:
		var b := _btn(Game.nodes[id]["name"], _leave.bind(Game.play_deathmatch.bind(id), true), &"RowButton", &"ui_confirm", grid)
		b.custom_minimum_size = Vector2(320, 64)
		if id == pick:
			b.grab_focus.call_deferred()
	_btn("Back", _duel_join, &"SmallButton", &"ui_back", grid).custom_minimum_size = Vector2(320, 64)

	var card := PanelContainer.new()
	card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(card)
	var guide := VBoxContainer.new()
	guide.add_theme_constant_override("separation", 12)
	card.add_child(guide)
	guide.add_child(UIStyle.label("BEST OF FIVE ROUNDS. 100% WET LOSES ONE.", &"HeaderSmall"))
	guide.add_child(UIStyle.label("Open your umbrella in the rain to refill.\nStand under cover to dry off.\nWalk over a parcel to take its upgrade for the round.\nLose a round and you pick an upgrade to keep.\nAfter two minutes a storm rises: cover leaks and nothing dries.", &"BodyLabel", 24))
	guide.add_child(HSeparator.new())
	var parcels := GridContainer.new()
	parcels.columns = 2
	parcels.add_theme_constant_override("h_separation", 32)
	guide.add_child(parcels)
	for u: StringName in Run.UPGRADES:
		parcels.add_child(UIStyle.label(DuelParcels.label(u), &"BodyLabel", 24, UIStyle.AMBER))
		parcels.add_child(UIStyle.label(DuelParcels.effect(u), &"BodyLabel", 24))
	guide.add_child(HSeparator.new())
	var keys := GridContainer.new()
	keys.columns = 4
	keys.add_theme_constant_override("h_separation", 32)
	keys.add_theme_constant_override("v_separation", 8)
	guide.add_child(keys)
	for line: Array in [["", "GAMEPAD", "LEFT KEYS", "RIGHT KEYS"], ["Walk", "Left stick", "A / D", "← / →"],
			["Aim / tilt", "Right stick", "Q / E", "J / L"], ["Umbrella", "RT", "Space", "I"],
			["Hurry", "LT", "Shift", "K"], ["Fire", "RB", "F", "O"]]:
		for col in line.size():
			keys.add_child(UIStyle.label(line[col], &"BodyLabel", 24, UIStyle.CREAM if col > 0 else UIStyle.MUTED))
	guide.add_child(HSeparator.new())
	for i in 2:
		var who := DuelInput.device_name(DuelInput.seats[i])
		guide.add_child(UIStyle.label("P%d   %s" % [i + 1, who if who != "" else "own keys or the next gamepad"],
			&"BodyLabel", 24, [UIStyle.RAIN, UIStyle.AMBER][i]))
	_animate_page()


func _replay_list() -> void:
	_clear("replay")
	var heading := UIStyle.label("REPLAY A STREET", &"HeaderSmall", 0, UIStyle.AMBER)
	_page.add_child(heading)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	_page.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN   # keep the rows clear of the scrollbar
	list.add_theme_constant_override("separation", _page.get_theme_constant("separation"))
	scroll.add_child(list)
	var first: Button = null
	for id: String in Game.map_order():   # left end -> start -> right end, both runs
		var r := Game.replay_run(id)
		if r == null:
			continue
		var n: Dictionary = Game.nodes.get(id, {})
		var b := _row(String(n.get("name", id)), r.best.get(id, {}), func() -> void:
			_leave(func() -> void:
				Game.resume_run(r.direction)
				Game.play_level(id), true), list)
		if first == null:
			first = b
	var back := _btn("Back", _main_buttons, &"", &"ui_back")
	var room := _page_limit() - (TITLE_Y + TITLE_GAP + _title_box.get_combined_minimum_size().y * MIN_TITLE_SCALE) \
		- heading.get_combined_minimum_size().y - back.custom_minimum_size.y - 2 * _page.get_theme_constant("separation")
	var rows := list.get_combined_minimum_size()
	var bar_w := scroll.get_v_scroll_bar().get_combined_minimum_size().x + 10.0 if rows.y > room else 0.0
	scroll.custom_minimum_size = Vector2(rows.x + bar_w, minf(rows.y, room))
	(first if first else back).grab_focus.call_deferred()
	_animate_page()


func _row(title: String, best: Dictionary, cb: Callable, parent: Control) -> Button:
	var b := _btn("", cb, &"RowButton", &"ui_confirm", parent)
	b.custom_minimum_size = Vector2(COL_W + 160, 84)
	var h := HBoxContainer.new()
	h.set_anchors_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 26
	h.offset_right = -22
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_theme_constant_override("separation", 22)
	b.add_child(h)
	var name_box := VBoxContainer.new()
	name_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_box.alignment = BoxContainer.ALIGNMENT_CENTER
	name_box.add_theme_constant_override("separation", -4)
	name_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(name_box)
	name_box.add_child(UIStyle.label(title.to_upper(), &"HeaderSmall", 36))
	if not best.is_empty():
		name_box.add_child(UIStyle.label("%d%% wet   ·   %s" % [int(best.get("wet", 0)), UIStyle.fmt_time(float(best.get("time", 0)))], &"MutedLabel", 20))
	var score := UIStyle.label(str(int(best.get("score", 0))) if not best.is_empty() else "—", &"StatLabel", 34)
	score.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(score)
	var g := String(best.get("grade", "-"))
	var grade := UIStyle.label(g, &"HeaderLabel", 58, UIStyle.grade_color(g))
	grade.custom_minimum_size = Vector2(48, 0)
	grade.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	grade.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(grade)
	for c in [score, grade]:
		(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


func _achievements() -> void:
	_clear("achievements")
	var got := Game.achievements.unlocked
	_page.add_child(UIStyle.label("ACHIEVEMENTS   /   %d OF %d" % [got.size(), Achievements.LIST.size()], &"HeaderSmall", 0, UIStyle.AMBER))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 40)
	grid.add_theme_constant_override("v_separation", 8)
	_page.add_child(grid)
	for id: StringName in Achievements.LIST:
		var earned := got.has(id)
		var secret := Achievements.SECRET.has(id) and not earned
		var title: String = "Secret" if secret else Achievements.LIST[id][0]
		var how: String = "You'll know when you get there." if secret else Achievements.LIST[id][1]
		if id == &"pro" and not earned and not Game.achievements.clean.is_empty():
			how += " %d so far." % Game.achievements.clean.size()
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 22)
		grid.add_child(row)
		row.add_child(UIStyle.medal(56.0, earned))
		var text := VBoxContainer.new()
		text.alignment = BoxContainer.ALIGNMENT_CENTER
		text.add_theme_constant_override("separation", -4)
		row.add_child(text)
		text.add_child(UIStyle.label(title.to_upper(), &"HeaderSmall", 30, UIStyle.CREAM if earned else UIStyle.MUTED))
		text.add_child(UIStyle.label(how, &"MutedLabel", 20))
	var back := _btn("Back", _main_buttons, &"", &"ui_back")
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	back.grab_focus.call_deferred()
	_animate_page()


func _credits() -> void:
	_clear("credits")
	_page.add_child(UIStyle.label("CREDITS", &"HeaderSmall", 0, UIStyle.AMBER))
	var rt := RichTextLabel.new()
	rt.bbcode_enabled = false
	rt.fit_content = false
	rt.scroll_active = true
	rt.custom_minimum_size = Vector2(760, 360)
	rt.focus_mode = Control.FOCUS_NONE   # Back keeps focus; up and down scroll the text instead
	rt.text = FileAccess.get_file_as_string("res://data/credits.txt") if FileAccess.file_exists("res://data/credits.txt") else ""
	rt.add_theme_font_size_override("normal_font_size", 22)
	_page.add_child(rt)
	_credits_text = rt
	var back := _btn("Back", _main_buttons, &"", &"ui_back")
	back.grab_focus.call_deferred()
	_animate_page()


func _settings() -> void:
	_clear("settings")
	_page.add_child(UIStyle.label("SETTINGS", &"HeaderSmall", 0, UIStyle.AMBER))
	var p := _toggle_row("Painterly filter", "painterly", func(on: bool) -> void: _set_painterly(on))
	_toggle_row("Fullscreen", "fullscreen", Game.apply_fullscreen)
	_toggle_row("Touch controls", "touch_controls", Callable())
	_toggle_row("Low graphics (Steam Deck / laptops)", "low_quality", func(_on: bool) -> void:
		Game.settings["graphics_checked"] = true
		Game.save_game()
		_apply_quality())
	_toggle_row("Card narration", "narration", Callable())
	_slider_row("Music", "music")
	_slider_row("Sound effects", "sfx")
	var reset := _btn("Reset progress…", _confirm_reset, &"RowButton")
	reset.add_theme_color_override("font_color", Color(UIStyle.DANGER, 0.9))
	reset.add_theme_color_override("font_focus_color", UIStyle.DANGER)
	reset.add_theme_color_override("font_hover_color", UIStyle.DANGER)
	_btn("Back", func() -> void:
		Game.save_game()
		_main_buttons(), &"", &"ui_back")
	p.grab_focus.call_deferred()
	_animate_page()


func _toggle_row(text: String, key: String, on_change: Callable) -> Button:
	var b := _btn(text, Callable(), &"RowButton")
	var val := UIStyle.label("", &"HeaderSmall", 34)
	val.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	val.offset_left = -120
	val.offset_right = -22
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	val.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(val)
	var refresh := func() -> void:
		var on := bool(Game.settings.get(key, false))
		val.text = "ON" if on else "OFF"
		val.add_theme_color_override("font_color", UIStyle.AMBER if on else UIStyle.MUTED)
	refresh.call()
	b.pressed.connect(func() -> void:
		if _dialog != null:
			return
		Game.settings[key] = not bool(Game.settings.get(key, false))
		Game.save_game()
		refresh.call()
		if on_change.is_valid():
			on_change.call(bool(Game.settings[key])))
	return b


func _slider_row(text: String, key: String) -> HSlider:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.066, 0.082, 0.8)
	sb.border_color = Color(1, 1, 1, 0.08)
	sb.border_width_bottom = 1
	sb.content_margin_left = 18
	sb.content_margin_right = 22
	sb.content_margin_top = 16
	sb.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", sb)
	panel.custom_minimum_size = Vector2(COL_W, 70)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 22)
	panel.add_child(h)
	var lbl := UIStyle.label(text, &"", 26)
	lbl.add_theme_font_override("font", UIStyle.F_BOLD)
	lbl.custom_minimum_size = Vector2(200, 0)
	h.add_child(lbl)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = float(Game.settings.get(key, 1.0))
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(s)
	var val := UIStyle.label("%d%%" % int(round(s.value * 100.0)), &"StatLabel", 24)
	val.custom_minimum_size = Vector2(70, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(val)
	# A mouse drag saves once when it lets go; a key, stick or wheel step saves straight away.
	var dragging := [false]
	s.drag_started.connect(func() -> void: dragging[0] = true)
	s.drag_ended.connect(func(_changed: bool) -> void:
		dragging[0] = false
		Game.save_game())
	s.value_changed.connect(func(v: float) -> void:
		Game.settings[key] = v
		val.text = "%d%%" % int(round(v * 100.0))
		if not dragging[0]:
			Game.save_game()
		if key == "music":
			UISound.update_menu_music_volume(get_tree())
		else:
			_sound.play(&"ui_move"))
	s.focus_entered.connect(func() -> void: lbl.add_theme_color_override("font_color", UIStyle.AMBER))
	s.focus_exited.connect(func() -> void: lbl.remove_theme_color_override("font_color"))
	s.mouse_entered.connect(func() -> void:
		if _dialog == null:
			s.grab_focus())
	_page.add_child(panel)
	return s


# --- confirmations ----------------------------------------------------------------------------

func _open_dialog(title: String, text: String, ok_text: String, on_ok: Callable) -> void:
	_dialog = ConfirmDialog.open(_root, title, text, ok_text, on_ok)
	_dialog.closed.connect(func() -> void: _dialog = null)


func _confirm_reset() -> void:
	_open_dialog("RESET PROGRESS?", "All of your progress and saved runs will be lost. You keep your achievements.",
		"Reset", func() -> void:
			Game.reset_progress()
			_main_buttons())


func _confirm_new_run(side: String) -> void:
	var title := "NEW ← RUN?" if side == "left" else "NEW RUN →?"
	var text := "All of this run's progress will be lost."
	if Game.runs.size() > 1:
		text += " Your other run is kept."
	_open_dialog(title, text, "New run", _start_run.bind(side))


func _input(event: InputEvent) -> void:
	var m := event as InputEventJoypadMotion
	if m != null and (m.axis == JOY_AXIS_LEFT_Y or m.axis == JOY_AXIS_RIGHT_Y):
		_stick_y[m.axis] = m.axis_value


## Either stick, the D-pad or the arrow keys scroll the credits smoothly.
func _process(delta: float) -> void:
	if _credits_text == null:
		return
	var v := Input.get_axis(&"ui_up", &"ui_down")
	for y: float in _stick_y.values():
		if absf(y) > maxf(absf(v), STICK_DEADZONE):
			v = y
	if v != 0.0:
		_credits_text.get_v_scroll_bar().value += v * CREDITS_SCROLL * delta


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"ui_cancel") and not event.is_action_pressed(&"pause"):
		return
	get_viewport().set_input_as_handled()
	if _page_name != "main":
		_sound.play(&"ui_back")
		if _page_name == "settings":
			Game.save_game()
		if _page_name == "deathmatch":
			_duel_join()
		else:
			_main_buttons()
