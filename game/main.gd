extends Node3D
## Draws the match and feeds it the player's input.

const Front := preload("res://ui/front_end.gd")

## Chosen in the main menu; empty until then. Kept across scene reloads so "Play again" works.
static var options := {}

var state: MatchState
var menu: Menu
var aim_marker: MeshInstance3D
var controls: Controls
var camera: Camera3D
var ball_node: MeshInstance3D
var marker: MeshInstance3D
var nodes: Array[Node3D] = []
var info: Label
var player_info: Label
var banner: Label
var again: Button
var to_menu: Button
var stamina_bar: ColorRect


func _ready() -> void:
	if options.is_empty():
		set_process(false)
		set_physics_process(false)
		var front := Front.new()
		add_child(front)
		front.kick_off.connect(func(chosen: Dictionary):
			options = chosen
			get_tree().reload_current_scene())
		return
	state = MatchState.new(Time.get_ticks_usec(), options.ours, options.theirs, Menu.saved_difficulty())
	state.half_seconds = options.half_seconds
	add_child(Pitch.new())
	for p in state.players:
		var shirt := Color(0.85, 0.12, 0.12) if p.team == 0 else Color(0.1, 0.25, 0.85)
		if p.role == "GK":
			shirt = Color(0.95, 0.8, 0.1) if p.team == 0 else Color(0.1, 0.1, 0.1)
		var figure := _figure(shirt)
		var girth: float = [0.85, 1.0, 1.22][p.build]
		figure.scale = Vector3(girth, p.height / 181.0, girth)
		nodes.append(figure)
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
	controls.lob_pressed.connect(func(): state.lob(controls.move))
	controls.finesse_released.connect(func(power: float): state.finesse(controls.move, power))
	controls.slide_swiped.connect(state.slide)
	menu = Menu.new(controls)
	add_child(menu)
	state.preferred = Menu.saved_skills()
	menu.moves_changed.connect(func(moves: Dictionary): state.preferred = moves)
	menu.quit_pressed.connect(_quit_match)
	# Shows where a penalty is aimed.
	var disc := SphereMesh.new()
	disc.radius = 0.35
	disc.height = 0.7
	disc.material = _material(Color(1.0, 0.85, 0.1))
	aim_marker = _mesh(disc, self)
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
	to_menu = Button.new()
	to_menu.text = "Main menu"
	to_menu.add_theme_font_size_override("font_size", 36)
	to_menu.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	to_menu.grow_horizontal = Control.GROW_DIRECTION_BOTH
	to_menu.offset_top = 70
	to_menu.visible = false
	to_menu.pressed.connect(_quit_match)
	controls.add_child(to_menu)


func _quit_match() -> void:
	options = {}
	get_tree().reload_current_scene()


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
		state.switch_player(controls.move)


func _physics_process(delta: float) -> void:
	if menu.is_open():
		return
	state.pressing = controls.pressing
	state.team_press = controls.team_press
	state.step(delta, controls.move, controls.sprint)


func _process(delta: float) -> void:
	for i in nodes.size():
		var p := state.players[i]
		nodes[i].position = p.position
		nodes[i].visible = not p.sent_off
		# A lunge leans the body forward, so a tackle can be seen.
		var size := nodes[i].scale
		nodes[i].rotation = Vector3.ZERO
		var lean := 1.4 if p.slide > 0.0 else (1.0 if p.lunge > 0.0 else 0.0)
		if lean > 0.0 and Vector2(p.facing.x, p.facing.z).length() > 0.1:
			nodes[i].rotate(Vector3.UP.cross(p.facing).normalized(), lean)
			nodes[i].scale = size
	ball_node.position = state.ball.position
	var me := state.players[state.controlled]
	marker.position = me.position + Vector3(0, 0.1, 0)
	controls.set_attacking(state.user_has_ball())
	var target := Vector3(clampf(state.ball.position.x, -38, 38), 22, state.ball.position.z * 0.6 + 30)
	var penalty := state.restart == "penalty"
	aim_marker.visible = penalty
	if penalty:
		# Closer in, with a marker on the goal line where the stick is aiming.
		var goal := signf(state.ball.position.x) * Ball.HALF_LENGTH
		aim_marker.position = Vector3(goal, 1.0, state.penalty_aim * Ball.GOAL_HALF * 0.85)
		target = Vector3(goal - signf(goal) * 9.0, 13, 18)
	camera.position = camera.position.lerp(target, 1.0 - exp(-4.0 * delta))
	info.text = "You %d - %d Them    %d'    FPS %d" % [state.score[0], state.score[1], state.minute(), Engine.get_frames_per_second()]
	player_info.text = "%s %d   pace %d   %s   %d cm   %d-star skills" % [me.role, me.number, me.attributes.pace, me.style, me.height, me.skill_stars]
	stamina_bar.size = Vector2(220.0 * me.stamina, 10)
	banner.text = state.message if state.message_wait > 0.0 or state.finished else ""
	again.visible = state.finished
	to_menu.visible = state.finished
