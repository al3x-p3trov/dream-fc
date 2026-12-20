extends SceneTree
## Checks the footballer model. Run:
## godot --headless --path game --script res://tests/model_test.gd

const Model := preload("res://visual/player_model.gd")
const STATES := ["", "kick", "pass", "header", "slide", "lunge", "dive_left", "dive_right", "fall", "celebrate"]

var failures := 0


func _check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: " + what)


## Composed by hand: the skeleton only updates its own copy once the tree is running.
func _global(skeleton: Skeleton3D, bone: int) -> Transform3D:
	var pose := skeleton.get_bone_pose(bone)
	var parent := skeleton.get_bone_parent(bone)
	return pose if parent < 0 else _global(skeleton, parent) * pose


func _initialize() -> void:
	var players := []
	for i in 22:
		var model := Model.new()
		root.add_child(model)
		var skin := Color(0.85, 0.65, 0.5) if i % 2 == 0 else Color(0.45, 0.3, 0.2)
		model.setup(Color.RED if i < 11 else Color.BLUE, Color.WHITE, 168 + i, i % 3, skin, Color.BLACK)
		players.append(model)

	var model: Node3D = players[0]
	var nodes := model.find_children("*", "", true, false).size() + 1
	var meshes := model.find_children("*", "MeshInstance3D", true, false)
	var mesh: ArrayMesh = meshes[0].mesh
	var vertices: int = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size()
	_check(meshes.size() == 1 and mesh.get_surface_count() == 1, "one surface per player")
	var box := mesh.get_aabb()
	_check(absf(box.position.y) < 0.01 and box.end.y > 1.78 and box.end.y < 1.86, "stands 1.8 m on its feet: %s" % box)
	print("nodes per player %d, surfaces %d, vertices %d, different meshes for 22: %d" % [nodes, mesh.get_surface_count(), vertices, Model._cache.size()])

	var skeleton: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	for state in STATES:
		for frame in 90:
			model.animate(1.0 / 60.0, Vector3(0, 0, 7), Vector3(0, 0, 1), state)
		var lowest := 100.0
		var head := _global(skeleton, Model.HEAD).origin
		for bone in [Model.L_SHIN, Model.R_SHIN]:
			# The sole, 0.5 m below the knee.
			lowest = minf(lowest, (_global(skeleton, bone) * Vector3(0, -0.5, 0)).y)
		_check(head.is_finite() and head.y > 0.0, "head above ground in " + state)
		print("%-11s head %s  lowest foot %.2f" % [state if state != "" else "(run)", head.snapped(Vector3.ONE * 0.01), lowest])

	var start := Time.get_ticks_usec()
	for frame in 200:
		for i in players.size():
			players[i].animate(1.0 / 60.0, Vector3(i % 9, 0, 2), Vector3(1, 0, 0), STATES[(i / 3) % STATES.size()])
	print("animating 22 players: %.2f ms a frame" % ((Time.get_ticks_usec() - start) / 200000.0))
	start = Time.get_ticks_usec()
	for i in 22:
		players[i].setup(Color.GREEN, Color.BLACK, 180, i % 3, Color(0.7, 0.5, 0.4), Color.BROWN)
	print("setting up 22 players with a new kit: %.1f ms" % ((Time.get_ticks_usec() - start) / 1000.0))
	print("OK" if failures == 0 else "%d failures" % failures)
	quit(1 if failures > 0 else 0)
