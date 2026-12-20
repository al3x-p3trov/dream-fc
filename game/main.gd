extends Node3D
## Phase 0 test scene: checks 3D speed, touch controls and offline play on the phone.

const HALF_LENGTH := 52.5
const HALF_WIDTH := 34.0
const GOAL_HALF := 3.66
const PLAYER_SPEED := 9.0
const STICK_RADIUS := 110.0

var me: Node3D
var others: Array[Node3D] = []
var homes: Array[Vector3] = []
var ball: MeshInstance3D
var ball_velocity := Vector3.ZERO
var camera: Camera3D
var info: Label
var stick_base: Panel
var stick_knob: Panel
var kick_button: Panel
var stick_finger := -1
var stick_vector := Vector2.ZERO
var facing := Vector3.RIGHT
var goals := 0
var clock := 0.0


func _ready() -> void:
	_build_world()
	_build_ui()


func _material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 1.0
	return m


func _box(size: Vector3, at: Vector3, color: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = _material(color)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
	add_child(node)


## A terrace of seats with a crowd and an advert board. Its front faces +Z before turning.
func _stand(at: Vector3, turn: float, width: float) -> void:
	var root := Node3D.new()
	root.position = at
	root.rotation.y = turn
	add_child(root)
	var rows := 8
	for row in rows:
		var step := BoxMesh.new()
		step.size = Vector3(width, 1.0 + row * 0.9, 1.6)
		step.material = _material(Color(0.32, 0.34, 0.42) if row % 2 == 0 else Color(0.27, 0.29, 0.37))
		var node := MeshInstance3D.new()
		node.mesh = step
		node.position = Vector3(0, step.size.y / 2.0, -1.5 - row * 1.6)
		root.add_child(node)

	# One MultiMesh draws the whole crowd in a single call, which keeps the phone fast.
	var fan := BoxMesh.new()
	fan.size = Vector3(0.55, 0.75, 0.4)
	var fan_material := _material(Color.WHITE)
	fan_material.vertex_color_use_as_albedo = true
	fan.material = fan_material
	var seats := int(width / 1.1)
	var crowd := MultiMesh.new()
	crowd.transform_format = MultiMesh.TRANSFORM_3D
	crowd.use_colors = true
	crowd.mesh = fan
	crowd.instance_count = seats * rows
	var colors := [Color(0.85, 0.2, 0.2), Color(0.2, 0.35, 0.8), Color(0.9, 0.85, 0.8),
		Color(0.95, 0.75, 0.15), Color(0.15, 0.15, 0.18)]
	for row in rows:
		for seat in seats:
			var i := row * seats + seat
			var spot := Vector3(-width / 2.0 + 0.55 + seat * 1.1, 1.35 + row * 0.9, -1.5 - row * 1.6)
			crowd.set_instance_transform(i, Transform3D(Basis(), spot))
			crowd.set_instance_color(i, colors[(seat * 7 + row * 3 + seat / 5) % colors.size()])
	var crowd_node := MultiMeshInstance3D.new()
	crowd_node.multimesh = crowd
	root.add_child(crowd_node)

	var boards := int(width / 10.0)
	for i in boards:
		var board := BoxMesh.new()
		board.size = Vector3(9.8, 1.1, 0.3)
		board.material = _material(Color(0.95, 0.75, 0.15) if i % 2 == 0 else Color(0.1, 0.18, 0.45))
		var node := MeshInstance3D.new()
		node.mesh = board
		node.position = Vector3(-width / 2.0 + 5.0 + i * 10.0, 0.55, 0)
		root.add_child(node)


func _player(shirt: Color, at: Vector3) -> Node3D:
	var root := Node3D.new()
	var body := CapsuleMesh.new()
	body.radius = 0.45
	body.height = 1.5
	body.material = _material(shirt)
	var body_node := MeshInstance3D.new()
	body_node.mesh = body
	body_node.position.y = 0.95
	root.add_child(body_node)
	var head := SphereMesh.new()
	head.radius = 0.28
	head.height = 0.56
	head.material = _material(Color(0.85, 0.65, 0.5))
	var head_node := MeshInstance3D.new()
	head_node.mesh = head
	head_node.position.y = 1.95
	root.add_child(head_node)
	root.position = at
	add_child(root)
	return root


func _build_world() -> void:
	# Grass stripes, then lines, goals and stands.
	for i in 14:
		var shade := Color(0.16, 0.5, 0.18) if i % 2 == 0 else Color(0.19, 0.56, 0.21)
		_box(Vector3(7.5, 0.2, 76), Vector3(-48.75 + i * 7.5, -0.1, 0), shade)
	var white := Color(0.95, 0.95, 0.95)
	for z in [-HALF_WIDTH, HALF_WIDTH]:
		_box(Vector3(HALF_LENGTH * 2, 0.02, 0.2), Vector3(0, 0.01, z), white)
	for x in [-HALF_LENGTH, 0.0, HALF_LENGTH]:
		_box(Vector3(0.2, 0.02, HALF_WIDTH * 2), Vector3(x, 0.01, 0), white)
	for side in [-1.0, 1.0]:
		for z in [-GOAL_HALF, GOAL_HALF]:
			_box(Vector3(0.15, 2.44, 0.15), Vector3(side * HALF_LENGTH, 1.22, z), white)
		_box(Vector3(0.15, 0.15, GOAL_HALF * 2), Vector3(side * HALF_LENGTH, 2.44, 0), white)
	# Dark ground under everything, so no sky shows between the pitch and the stands.
	_box(Vector3(220, 0.2, 180), Vector3(0, -0.3, -10), Color(0.12, 0.3, 0.14))
	_stand(Vector3(0, 0, -39), 0.0, 120.0)
	_stand(Vector3(-57, 0, 0), PI / 2.0, 76.0)
	_stand(Vector3(57, 0, 0), -PI / 2.0, 76.0)

	var spots := [Vector2(-47, 0), Vector2(-32, -20), Vector2(-34, -7), Vector2(-34, 7),
		Vector2(-32, 20), Vector2(-18, -14), Vector2(-20, 0), Vector2(-18, 14),
		Vector2(-6, -18), Vector2(-4, 0), Vector2(-6, 18)]
	for i in spots.size():
		var home := Vector3(spots[i].x, 0, spots[i].y)
		if i == 9:
			me = _player(Color(1.0, 0.8, 0.1), home)
		else:
			others.append(_player(Color(0.85, 0.12, 0.12), home))
			homes.append(home)
		var away := Vector3(-home.x, 0, home.z)
		others.append(_player(Color(0.1, 0.25, 0.85), away))
		homes.append(away)

	var sphere := SphereMesh.new()
	sphere.radius = 0.35
	sphere.height = 0.7
	sphere.material = _material(Color.WHITE)
	ball = MeshInstance3D.new()
	ball.mesh = sphere
	ball.position = Vector3(0, 0.35, 0)
	add_child(ball)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -30, 0)
	add_child(sun)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.45, 0.65, 0.85)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.6, 0.6, 0.65)
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	camera = Camera3D.new()
	camera.fov = 45
	camera.position = Vector3(0, 22, 30)
	camera.rotation_degrees = Vector3(-35, 0, 0)
	add_child(camera)


func _circle(radius: float, color: Color, parent: Node) -> Panel:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(int(radius))
	var panel := Panel.new()
	panel.add_theme_stylebox_override("panel", style)
	panel.size = Vector2(radius, radius) * 2.0
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(panel)
	return panel


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	info = Label.new()
	info.position = Vector2(90, 20)
	info.add_theme_font_size_override("font_size", 30)
	info.add_theme_constant_override("outline_size", 10)
	info.add_theme_color_override("font_outline_color", Color.BLACK)
	layer.add_child(info)
	stick_base = _circle(STICK_RADIUS, Color(1, 1, 1, 0.2), layer)
	stick_knob = _circle(50, Color(1, 1, 1, 0.55), layer)
	kick_button = _circle(85, Color(1, 0.3, 0.2, 0.6), layer)
	var text := Label.new()
	text.text = "KICK"
	text.add_theme_font_size_override("font_size", 34)
	text.set_anchors_preset(Control.PRESET_FULL_RECT)
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	kick_button.add_child(text)
	get_viewport().size_changed.connect(_place_controls)
	_place_controls()


func _place_controls() -> void:
	var screen := get_viewport().get_visible_rect().size
	stick_base.position = Vector2(110, screen.y - 280)
	kick_button.position = Vector2(screen.x - 290, screen.y - 250)
	_move_knob(Vector2.ZERO)


func _stick_center() -> Vector2:
	return stick_base.position + stick_base.size / 2.0


func _move_knob(vector: Vector2) -> void:
	stick_vector = vector
	stick_knob.position = _stick_center() + vector * STICK_RADIUS - stick_knob.size / 2.0


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			if kick_button.get_global_rect().has_point(event.position):
				_kick()
			elif event.position.distance_to(_stick_center()) < STICK_RADIUS * 2.0:
				stick_finger = event.index
				_drag_stick(event.position)
		elif event.index == stick_finger:
			stick_finger = -1
			_move_knob(Vector2.ZERO)
	elif event is InputEventScreenDrag and event.index == stick_finger:
		_drag_stick(event.position)
	elif event.is_action_pressed("ui_accept"):
		_kick()


func _drag_stick(at: Vector2) -> void:
	_move_knob(((at - _stick_center()) / STICK_RADIUS).limit_length(1.0))


func _kick() -> void:
	if me.position.distance_to(Vector3(ball.position.x, 0, ball.position.z)) < 2.0:
		ball_velocity = facing * 28.0 + Vector3.UP * 4.0


func _physics_process(delta: float) -> void:
	clock += delta
	var move := stick_vector
	if stick_finger == -1:
		move = Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	if move.length() > 0.15:
		var direction := Vector3(move.x, 0, move.y)
		facing = direction.normalized()
		me.position += direction * PLAYER_SPEED * delta
		me.position.x = clampf(me.position.x, -HALF_LENGTH, HALF_LENGTH)
		me.position.z = clampf(me.position.z, -HALF_WIDTH, HALF_WIDTH)
		# Dribble: a touched ball is pushed just ahead of the player.
		if ball.position.y < 1.0 and me.position.distance_to(Vector3(ball.position.x, 0, ball.position.z)) < 1.2:
			ball_velocity = facing * PLAYER_SPEED * 1.25

	# The other players drift around their positions so the phone has a full pitch to draw.
	for i in others.size():
		var drift := Vector3(sin(clock + i), 0, cos(clock * 0.7 + i)) * 3.0
		var follow := Vector3(ball.position.x, 0, ball.position.z) * 0.3
		others[i].position = others[i].position.move_toward(homes[i] + drift + follow, 6.0 * delta)

	ball_velocity.y -= 20.0 * delta
	ball.position += ball_velocity * delta
	if ball.position.y < 0.35:
		ball.position.y = 0.35
		ball_velocity.y = -ball_velocity.y * 0.5 if ball_velocity.y < -2.0 else 0.0
		ball_velocity *= Vector3(1.0 - 0.9 * delta, 1.0, 1.0 - 0.9 * delta)
	if absf(ball.position.z) > HALF_WIDTH:
		ball.position.z = signf(ball.position.z) * HALF_WIDTH
		ball_velocity.z *= -0.6
	if absf(ball.position.x) > HALF_LENGTH:
		if absf(ball.position.z) < GOAL_HALF and ball.position.y < 2.44:
			goals += 1
			ball.position = Vector3(0, 0.35, 0)
			ball_velocity = Vector3.ZERO
		else:
			ball.position.x = signf(ball.position.x) * HALF_LENGTH
			ball_velocity.x *= -0.6


func _process(delta: float) -> void:
	var target := Vector3(clampf(ball.position.x, -38, 38), 22, ball.position.z * 0.6 + 30)
	camera.position = camera.position.lerp(target, 1.0 - exp(-4.0 * delta))
	info.text = "FPS %d    Goals %d" % [Engine.get_frames_per_second(), goals]
