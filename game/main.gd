extends Node3D
## Draws the match and feeds it the player's input.

var state := MatchState.new(Time.get_ticks_usec())
var controls: Controls
var camera: Camera3D
var ball_node: MeshInstance3D
var marker: MeshInstance3D
var nodes: Array[Node3D] = []
var info: Label
var player_info: Label
var banner: Label
var again: Button
var stamina_bar: ColorRect


func _ready() -> void:
	add_child(Pitch.new())
	for p in state.players:
		var shirt := Color(0.85, 0.12, 0.12) if p.team == 0 else Color(0.1, 0.25, 0.85)
		if p.role == "GK":
			shirt = Color(0.95, 0.8, 0.1) if p.team == 0 else Color(0.1, 0.1, 0.1)
		nodes.append(_figure(shirt))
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
	controls.shoot_released.connect(func(power: float): state.shoot(controls.move, power))
	controls.tackle_pressed.connect(state.tackle)
	controls.skill_swiped.connect(state.skill)
	info = _label(Vector2(90, 20), 30)
	player_info = _label(Vector2(90, 80), 22)
	banner = _label(Vector2.ZERO, 56)
	banner.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	banner.offset_top = 110
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stamina_bar = ColorRect.new()
	stamina_bar.position = Vector2(90, 66)
	stamina_bar.color = Color(0.3, 0.9, 0.4)
	controls.add_child(stamina_bar)
	again = Button.new()
	again.text = "Play again"
	again.add_theme_font_size_override("font_size", 36)
	again.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	again.grow_horizontal = Control.GROW_DIRECTION_BOTH
	again.visible = false
	again.pressed.connect(func(): get_tree().reload_current_scene())
	controls.add_child(again)


func _label(at: Vector2, font_size: int) -> Label:
	var label := Label.new()
	label.position = at
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_constant_override("outline_size", 10)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	controls.add_child(label)
	return label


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


func _physics_process(delta: float) -> void:
	state.pressing = controls.pressing
	state.team_press = controls.team_press
	state.step(delta, controls.move, controls.sprint)


func _process(delta: float) -> void:
	for i in nodes.size():
		var p := state.players[i]
		nodes[i].position = p.position
		nodes[i].visible = not p.sent_off
		# A lunge leans the body forward, so a tackle can be seen.
		nodes[i].rotation = Vector3.ZERO
		if p.lunge > 0.0 and Vector2(p.facing.x, p.facing.z).length() > 0.1:
			nodes[i].rotate(Vector3.UP.cross(p.facing).normalized(), 1.0)
	ball_node.position = state.ball.position
	var me := state.players[state.controlled]
	marker.position = me.position + Vector3(0, 0.1, 0)
	controls.set_attacking(state.user_has_ball())
	var target := Vector3(clampf(state.ball.position.x, -38, 38), 22, state.ball.position.z * 0.6 + 30)
	camera.position = camera.position.lerp(target, 1.0 - exp(-4.0 * delta))
	info.text = "You %d - %d Them    %d'    FPS %d" % [state.score[0], state.score[1], state.minute(), Engine.get_frames_per_second()]
	player_info.text = "%s %d   pace %d" % [me.role, me.number, me.attributes.pace]
	stamina_bar.size = Vector2(220.0 * me.stamina, 10)
	banner.text = state.message if state.message_wait > 0.0 or state.finished else ""
	again.visible = state.finished
