extends Node3D
## Draws the match and feeds it the player's input.

var state := MatchState.new(Time.get_ticks_usec())
var controls: Controls
var camera: Camera3D
var ball_node: MeshInstance3D
var marker: MeshInstance3D
var nodes: Array[Node3D] = []
var info: Label
var stamina_bar: ColorRect


func _ready() -> void:
	add_child(Pitch.new())
	for p in state.players:
		nodes.append(_figure(Color(0.85, 0.12, 0.12) if p.team == 0 else Color(0.1, 0.25, 0.85)))
	var sphere := SphereMesh.new()
	sphere.radius = Ball.RADIUS
	sphere.height = Ball.RADIUS * 2.0
	sphere.material = _material(Color.WHITE)
	ball_node = _mesh(sphere, self)
	var ring := TorusMesh.new()
	ring.inner_radius = 0.7
	ring.outer_radius = 0.95
	ring.material = _material(Color(1.0, 0.85, 0.1))
	marker = _mesh(ring, self)

	camera = Camera3D.new()
	camera.fov = 45
	camera.position = Vector3(0, 22, 30)
	camera.rotation_degrees = Vector3(-35, 0, 0)
	add_child(camera)

	controls = Controls.new()
	add_child(controls)
	controls.pass_pressed.connect(_on_pass)
	controls.through_pressed.connect(func(): state.pass_ball(controls.move, true))
	controls.shoot_released.connect(_on_shoot)
	info = Label.new()
	info.position = Vector2(90, 20)
	info.add_theme_font_size_override("font_size", 30)
	info.add_theme_constant_override("outline_size", 10)
	info.add_theme_color_override("font_outline_color", Color.BLACK)
	controls.add_child(info)
	stamina_bar = ColorRect.new()
	stamina_bar.position = Vector2(90, 66)
	stamina_bar.color = Color(0.3, 0.9, 0.4)
	controls.add_child(stamina_bar)


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	return material


func _mesh(mesh: Mesh, parent: Node, height := 0.0) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position.y = height
	parent.add_child(node)
	return node


func _figure(shirt: Color) -> Node3D:
	var root := Node3D.new()
	var body := CapsuleMesh.new()
	body.radius = 0.45
	body.height = 1.5
	body.material = _material(shirt)
	_mesh(body, root, 0.95)
	var head := SphereMesh.new()
	head.radius = 0.28
	head.height = 0.56
	head.material = _material(Color(0.85, 0.65, 0.5))
	_mesh(head, root, 1.95)
	add_child(root)
	return root


func _on_pass() -> void:
	if state.user_has_ball():
		state.pass_ball(controls.move, false)
	else:
		state.switch_player()


func _on_shoot(power: float) -> void:
	if state.user_has_ball():
		state.shoot(controls.move, power)
	else:
		state.tackle()


func _physics_process(delta: float) -> void:
	state.step(delta, controls.move, controls.sprint)


func _process(delta: float) -> void:
	for i in nodes.size():
		nodes[i].position = state.players[i].position
	ball_node.position = state.ball.position
	var me := state.players[state.controlled]
	marker.position = me.position + Vector3(0, 0.1, 0)
	controls.set_attacking(state.user_has_ball())
	var target := Vector3(clampf(state.ball.position.x, -38, 38), 22, state.ball.position.z * 0.6 + 30)
	camera.position = camera.position.lerp(target, 1.0 - exp(-4.0 * delta))
	info.text = "You %d - %d Them    FPS %d" % [state.score[0], state.score[1], Engine.get_frames_per_second()]
	stamina_bar.size = Vector2(220.0 * me.stamina, 10)
