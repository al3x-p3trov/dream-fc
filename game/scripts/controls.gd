class_name Controls
extends CanvasLayer
## Touch joystick and buttons, with keyboard fallbacks (arrows, X, Space, C, V, Shift).
## Default layout: the big button is always sprint; "action" shoots or tackles,
## "pass" passes or switches, "through" plays a through ball or calls a second presser.
## Every control can be moved and resized; the layout is saved on the device.

signal pass_pressed
signal lob_pressed
signal through_pressed
## Fired on release; power is 0 for a tap and 1 after HOLD_FOR_FULL_POWER seconds.
signal shoot_released(power: float)
## A swipe on the shoot button.
signal finesse_released(power: float)
signal tackle_pressed
## A swipe on the tackle button, in screen directions.
signal slide_swiped(direction: Vector2)
## A swipe that started on the sprint button, in screen directions.
signal skill_swiped(direction: Vector2)

const SWIPE_DISTANCE := 60.0
const HOLD_FOR_FULL_POWER := 0.6
## Centre of each control, from the bottom left (stick) or bottom right (buttons), and its radius.
const DEFAULTS := {
	"stick": [Vector2(220, -180), 110.0],
	"sprint": [Vector2(-170, -160), 80.0],
	"action": [Vector2(-350, -130), 70.0],
	"pass": [Vector2(-300, -290), 60.0],
	"through": [Vector2(-140, -315), 60.0],
}
const COLORS := {
	"sprint": Color(0.95, 0.3, 0.2, 0.65),
	"action": Color(0.2, 0.6, 0.95, 0.65),
	"pass": Color(0.95, 0.75, 0.15, 0.65),
	"through": Color(0.2, 0.75, 0.35, 0.65),
}

var config_path := "user://layout.cfg"
var move := Vector2.ZERO
var sprint := false
## True while the tackle button is held.
var pressing := false
## True while the press button is held: a second defender goes for the ball.
var team_press := false
## Set while a menu is open, so touches do nothing.
var blocked := false
## Set while the player is moving the buttons around.
var editing := false
var selected := "sprint"
var opacity := 1.0
var _layout := {}
var _attacking := true
var _swipes := {}
var _stick_base: Panel
var _stick_knob: Panel
var _buttons := {}
var _labels := {}
var _fingers := {}
var _stick := Vector2.ZERO
var _shot_started := -1.0
var _power_bar: ColorRect


func _ready() -> void:
	# On a phone, mouse emulation only risks phantom touches that drop a held button.
	if DisplayServer.is_touchscreen_available():
		Input.emulate_touch_from_mouse = false
	_load_layout()
	_stick_base = _circle(Color(1, 1, 1, 0.2))
	_stick_knob = _circle(Color(1, 1, 1, 0.55))
	for id in COLORS:
		_button(id)
	_power_bar = ColorRect.new()
	_power_bar.color = Color(1, 0.85, 0.1)
	_power_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_power_bar)
	set_attacking(true)
	get_viewport().size_changed.connect(_place)
	_place()


## The same buttons do the defending jobs when the other side has the ball.
func set_attacking(has_ball: bool) -> void:
	_attacking = has_ball
	_labels["action"].text = "SHOOT" if has_ball else "TACKLE"
	_labels["pass"].text = "PASS" if has_ball else "SWITCH"
	_labels["through"].text = "THROUGH" if has_ball else "PRESS"
	_labels["sprint"].text = "SPRINT\nswipe: skill"


func _circle(color: Color) -> Panel:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(400)
	var panel := Panel.new()
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	return panel


func _button(id: String) -> void:
	var panel := _circle(COLORS[id])
	var text := Label.new()
	text.add_theme_font_size_override("font_size", 24)
	text.set_anchors_preset(Control.PRESET_FULL_RECT)
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(text)
	_buttons[id] = panel
	_labels[id] = text


func _anchor(id: String) -> Vector2:
	var screen := get_viewport().get_visible_rect().size
	return Vector2(0.0 if id == "stick" else screen.x, screen.y)


func _radius(id: String) -> float:
	return _layout[id][1]


func _place_one(panel: Panel, center: Vector2, radius: float) -> void:
	panel.size = Vector2(radius, radius) * 2.0
	panel.position = center - panel.size / 2.0


func _place() -> void:
	_place_one(_stick_base, _anchor("stick") + _layout["stick"][0], _radius("stick"))
	for id in _buttons:
		_place_one(_buttons[id], _anchor(id) + _layout[id][0], _radius(id))
	_stick_knob.size = Vector2.ONE * _radius("stick") * 0.9
	_set_stick(Vector2.ZERO)
	_tint()


func _center(panel: Panel) -> Vector2:
	return panel.position + panel.size / 2.0


func _set_stick(value: Vector2) -> void:
	_stick = value
	_stick_knob.position = _center(_stick_base) + value * _radius("stick") - _stick_knob.size / 2.0


func _tint() -> void:
	_stick_base.modulate.a = opacity
	_stick_knob.modulate.a = opacity
	# Held buttons light up, so it is clear the touch registered.
	for id in _buttons:
		var held: bool = _fingers.values().has(id) or (id == "sprint" and sprint) or (editing and id == selected)
		var shade := 1.7 if held else 1.0
		_buttons[id].modulate = Color(shade, shade, shade, opacity)


func _load_layout() -> void:
	var file := ConfigFile.new()
	file.load(config_path)
	for id in DEFAULTS:
		_layout[id] = [file.get_value(id, "offset", DEFAULTS[id][0]), file.get_value(id, "radius", DEFAULTS[id][1])]
	opacity = file.get_value("all", "opacity", 1.0)


func save_layout() -> void:
	var file := ConfigFile.new()
	for id in _layout:
		file.set_value(id, "offset", _layout[id][0])
		file.set_value(id, "radius", _layout[id][1])
	file.set_value("all", "opacity", opacity)
	file.save(config_path)


func reset_layout() -> void:
	for id in DEFAULTS:
		_layout[id] = DEFAULTS[id].duplicate()
	opacity = 1.0
	_place()


func resize_selected(factor: float) -> void:
	_layout[selected][1] = clampf(_radius(selected) * factor, 40.0, 150.0)
	_place()


func cycle_opacity() -> void:
	opacity = 1.0 if opacity < 0.45 else opacity - 0.2
	_tint()


func release_all() -> void:
	_fingers.clear()
	_swipes.clear()
	_shot_started = -1.0
	_set_stick(Vector2.ZERO)


func _input(event: InputEvent) -> void:
	if blocked:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_press(event.index, event.position)
		else:
			_release(event.index)
	elif event is InputEventScreenDrag:
		_drag(event.index, event.position)
	elif event is InputEventKey and not event.echo and not editing:
		match event.keycode:
			KEY_X:
				if event.pressed:
					pass_pressed.emit()
			KEY_V:
				if event.pressed:
					lob_pressed.emit()
			KEY_C:
				if event.pressed:
					through_pressed.emit()
			KEY_SPACE:
				if event.pressed:
					_act()
				else:
					_finish_shot()


func _drag(finger: int, at: Vector2) -> void:
	var id: String = _fingers.get(finger, "")
	if editing:
		if id != "":
			var screen := get_viewport().get_visible_rect().size
			_layout[id][0] = at.clamp(Vector2.ZERO, screen) - _anchor(id)
			_place()
	elif id == "stick":
		_set_stick(((at - _center(_stick_base)) / _radius("stick")).limit_length(1.0))
	elif _swipes.has(finger):
		var swipe: Vector2 = at - _swipes[finger]
		if swipe.length() >= SWIPE_DISTANCE:
			_swipes.erase(finger)
			_swiped(id, swipe.normalized())


func _swiped(id: String, direction: Vector2) -> void:
	match id:
		"sprint":
			skill_swiped.emit(direction)
		"pass":
			if direction.y < -0.5:
				lob_pressed.emit()
		"action":
			if not _attacking:
				slide_swiped.emit(direction)
			elif _shot_started >= 0.0:
				var power := _power()
				_shot_started = -1.0
				finesse_released.emit(power)


## Shoots with the ball and tackles without it.
func _act() -> void:
	if _attacking:
		_shot_started = _now()
	else:
		tackle_pressed.emit()


func _press(finger: int, at: Vector2) -> void:
	var ids := _buttons.keys()
	if editing:
		ids.append("stick")
	for id in ids:
		var panel: Panel = _stick_base if id == "stick" else _buttons[id]
		if at.distance_to(_center(panel)) <= panel.size.x / 2.0 + 8.0:
			_fingers[finger] = id
			if editing:
				selected = id
				_tint()
				return
			if id == "through":
				through_pressed.emit()
				return
			if id == "action":
				_act()
			# These wait to see whether the touch turns into a swipe.
			_swipes[finger] = at
			return
	if not editing and at.distance_to(_center(_stick_base)) < _radius("stick") * 2.0:
		_fingers[finger] = "stick"
		_set_stick(((at - _center(_stick_base)) / _radius("stick")).limit_length(1.0))


func _release(finger: int) -> void:
	var id: String = _fingers.get(finger, "")
	var was_tap := _swipes.has(finger)
	_fingers.erase(finger)
	_swipes.erase(finger)
	if editing:
		return
	if id == "stick":
		_set_stick(Vector2.ZERO)
	elif id == "pass" and was_tap:
		pass_pressed.emit()
	elif id == "action":
		_finish_shot()


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _power() -> float:
	return clampf((_now() - _shot_started) / HOLD_FOR_FULL_POWER, 0.0, 1.0)


func _finish_shot() -> void:
	if _shot_started < 0.0:
		return
	var power := _power()
	_shot_started = -1.0
	shoot_released.emit(power)


func _process(_delta: float) -> void:
	move = _stick
	if move == Vector2.ZERO:
		move = Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	sprint = _fingers.values().has("sprint") or Input.is_key_pressed(KEY_SHIFT)
	pressing = not _attacking and (_fingers.values().has("action") or Input.is_key_pressed(KEY_SPACE))
	team_press = not _attacking and (_fingers.values().has("through") or Input.is_key_pressed(KEY_C))
	_tint()
	var action: Panel = _buttons["action"]
	_power_bar.position = action.position + Vector2(0, -22)
	_power_bar.size = Vector2(action.size.x * (_power() if _shot_started >= 0.0 else 0.0), 12)
