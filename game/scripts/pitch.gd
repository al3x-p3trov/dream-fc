class_name Pitch
extends Node3D
## Grass, lines, goals, stands and lighting. Visual only.

const HALF_LENGTH := Ball.HALF_LENGTH
const HALF_WIDTH := Ball.HALF_WIDTH
const GOAL_HALF := Ball.GOAL_HALF


func _ready() -> void:
	_build_world()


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
