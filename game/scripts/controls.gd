class_name Controls
extends CanvasLayer
## Touch joystick and buttons, with keyboard fallbacks (arrows, X, Space, C, Shift).
## Default layout: the big button is always sprint; "action" shoots or tackles,
## "pass" passes or switches, "through" plays a through ball or calls a second presser.

signal pass_pressed
signal through_pressed
## Fired on release; power is 0 for a tap and 1 after HOLD_FOR_FULL_POWER seconds.
signal shoot_released(power: float)
signal tackle_pressed
## A swipe that started on the sprint button, in screen directions.
signal skill_swiped(direction: Vector2)

const SWIPE_DISTANCE := 60.0

const STICK_RADIUS := 110.0
const HOLD_FOR_FULL_POWER := 0.7

var move := Vector2.ZERO
var sprint := false
## True while the tackle button is held.
var pressing := false
## True while the press button is held: a second defender goes for the ball.
var team_press := false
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
	_stick_base = _circle(STICK_RADIUS, Color(1, 1, 1, 0.2))
	_stick_knob = _circle(50, Color(1, 1, 1, 0.55))
	_button("sprint", 80, Color(0.95, 0.3, 0.2, 0.65))
	_button("action", 70, Color(0.2, 0.6, 0.95, 0.65))
	_button("pass", 60, Color(0.95, 0.75, 0.15, 0.65))
	_button("through", 60, Color(0.2, 0.75, 0.35, 0.65))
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


func _circle(radius: float, color: Color) -> Panel:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(int(radius))
	var panel := Panel.new()
	panel.add_theme_stylebox_override("panel", style)
	panel.size = Vector2(radius, radius) * 2.0
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	return panel


func _button(id: String, radius: float, color: Color) -> void:
	var panel := _circle(radius, color)
	var text := Label.new()
	text.add_theme_font_size_override("font_size", 24)
	text.set_anchors_preset(Control.PRESET_FULL_RECT)
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(text)
	_buttons[id] = panel
	_labels[id] = text


func _place() -> void:
	var screen := get_viewport().get_visible_rect().size
	# Insets keep the controls clear of the iPhone's camera cutout and home bar.
	_stick_base.position = Vector2(110, screen.y - 290)
	var corner := Vector2(screen.x - 90, screen.y - 60)
	_buttons["sprint"].position = corner + Vector2(-160, -180)
	_buttons["action"].position = corner + Vector2(-330, -140)
	_buttons["pass"].position = corner + Vector2(-270, -290)
	_buttons["through"].position = corner + Vector2(-110, -315)
	_set_stick(Vector2.ZERO)


func _center(panel: Panel) -> Vector2:
	return panel.position + panel.size / 2.0


func _set_stick(value: Vector2) -> void:
	_stick = value
	_stick_knob.position = _center(_stick_base) + value * STICK_RADIUS - _stick_knob.size / 2.0


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_press(event.index, event.position)
		else:
			_release(event.index)
	elif event is InputEventScreenDrag:
		_drag(event.index, event.position)
	elif event is InputEventKey and not event.echo:
		match event.keycode:
			KEY_X:
				if event.pressed:
					pass_pressed.emit()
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
	if id == "stick":
		_set_stick(((at - _center(_stick_base)) / STICK_RADIUS).limit_length(1.0))
	elif id == "sprint" and _swipes.has(finger):
		var swipe: Vector2 = at - _swipes[finger]
		if swipe.length() >= SWIPE_DISTANCE:
			_swipes.erase(finger)
			skill_swiped.emit(swipe.normalized())


## Shoots with the ball and tackles without it.
func _act() -> void:
	if _attacking:
		_start_shot()
	else:
		tackle_pressed.emit()


func _press(finger: int, at: Vector2) -> void:
	for id in _buttons:
		if at.distance_to(_center(_buttons[id])) <= _buttons[id].size.x / 2.0 + 8.0:
			_fingers[finger] = id
			match id:
				"pass":
					pass_pressed.emit()
				"through":
					through_pressed.emit()
				"action":
					_act()
				"sprint":
					_swipes[finger] = at
			return
	if at.distance_to(_center(_stick_base)) < STICK_RADIUS * 2.0:
		_fingers[finger] = "stick"
		_set_stick(((at - _center(_stick_base)) / STICK_RADIUS).limit_length(1.0))


func _release(finger: int) -> void:
	var id: String = _fingers.get(finger, "")
	_fingers.erase(finger)
	_swipes.erase(finger)
	if id == "stick":
		_set_stick(Vector2.ZERO)
	elif id == "action":
		_finish_shot()


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _start_shot() -> void:
	_shot_started = _now()


func _finish_shot() -> void:
	if _shot_started < 0.0:
		return
	var power := clampf((_now() - _shot_started) / HOLD_FOR_FULL_POWER, 0.0, 1.0)
	_shot_started = -1.0
	shoot_released.emit(power)


func _process(_delta: float) -> void:
	move = _stick
	if move == Vector2.ZERO:
		move = Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	sprint = _fingers.values().has("sprint") or Input.is_key_pressed(KEY_SHIFT)
	pressing = not _attacking and (_fingers.values().has("action") or Input.is_key_pressed(KEY_SPACE))
	team_press = not _attacking and (_fingers.values().has("through") or Input.is_key_pressed(KEY_C))
	# Held buttons light up, so it is clear the touch registered.
	for id in _buttons:
		var held: bool = _fingers.values().has(id) or (id == "sprint" and sprint)
		_buttons[id].modulate = Color(1.7, 1.7, 1.7) if held else Color.WHITE
	var power := 0.0
	if _shot_started >= 0.0:
		power = clampf((_now() - _shot_started) / HOLD_FOR_FULL_POWER, 0.0, 1.0)
	_power_bar.position = _buttons["action"].position + Vector2(0, -22)
	_power_bar.size = Vector2(160.0 * power, 12)
