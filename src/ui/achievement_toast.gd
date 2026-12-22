class_name AchievementToast
extends CanvasLayer
## Announces an unlocked achievement in the bottom-right corner, over any screen. Several at once stack.

const SHOW_S := 5.0

var _stack: VBoxContainer
var _sound: UISound


func _ready() -> void:
	layer = 101   # over the loading card
	process_mode = Node.PROCESS_MODE_ALWAYS
	_sound = UISound.new()
	_sound.auto_focus_sound = false
	add_child(_sound)
	_stack = VBoxContainer.new()
	_stack.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_stack.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_stack.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_stack.offset_left = -44
	_stack.offset_right = -44
	_stack.offset_top = -44
	_stack.offset_bottom = -44
	_stack.add_theme_constant_override("separation", 12)
	_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stack)


func announce(title: String) -> void:
	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.size_flags_horizontal = Control.SIZE_SHRINK_END
	var sb := StyleBoxFlat.new()
	sb.bg_color = UIStyle.PANEL
	sb.border_color = UIStyle.GOLD
	sb.border_width_left = 4
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 22
	sb.content_margin_right = 34
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	card.add_theme_stylebox_override("panel", sb)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(row)
	row.add_child(UIStyle.medal(64.0, true))
	var text := VBoxContainer.new()
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	text.add_theme_constant_override("separation", -4)
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(text)
	text.add_child(UIStyle.label("ACHIEVEMENT UNLOCKED", &"CaptionLabel", 20, UIStyle.GOLD))
	text.add_child(UIStyle.label(title.to_upper(), &"HeaderSmall", 40))
	_stack.add_child(card)
	_sound.play(&"token")
	card.modulate.a = 0.0
	var tw := card.create_tween()
	tw.tween_property(card, "modulate:a", 1.0, 0.3)
	tw.tween_interval(SHOW_S)
	tw.tween_property(card, "modulate:a", 0.0, 0.6)
	tw.tween_callback(card.queue_free)
