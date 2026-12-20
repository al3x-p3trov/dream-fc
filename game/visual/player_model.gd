extends Node3D
## A low-poly footballer built in code: one skinned mesh (one draw call) on eleven bones,
## animated by code. The origin is at the feet. The caller sets `position` only;
## facing, height and poses are handled inside.
##
## Actions for animate(): "" (idle, jog or sprint from the speed), "kick", "pass",
## "header", "slide", "lunge", "dive_left", "dive_right", "fall", "celebrate".
## Left and right are the player's own. A one-off action starts when the state changes
## to it and holds its last pose until the state changes again.

## Drawn a little bigger than life, so players read from the match camera.
const DISPLAY_SCALE := 1.4
## How long each one-off action takes to play, in seconds.
const DURATIONS := {
	"kick": 0.45, "pass": 0.35, "header": 0.65, "slide": 0.45, "lunge": 0.3,
	"dive_left": 0.75, "dive_right": 0.75, "fall": 0.55,
}

enum { HIPS, CHEST, HEAD, L_ARM, L_FORE, R_ARM, R_FORE, L_THIGH, L_SHIN, R_THIGH, R_SHIN, BONES }

const PARENTS := [-1, HIPS, CHEST, CHEST, L_ARM, CHEST, R_ARM, HIPS, L_THIGH, HIPS, R_THIGH]
const HIP_HEIGHT := 0.95
const BOOTS := [Color(0.08, 0.08, 0.09), Color(0.95, 0.95, 0.95), Color(0.9, 0.95, 0.15), Color(0.95, 0.35, 0.1)]

## Meshes are shared by every player with the same kit, skin, hair and build.
static var _cache := {}
static var _material: StandardMaterial3D

var _pivot: Node3D
var _skeleton: Skeleton3D
var _body: MeshInstance3D
var _pose: Array[Vector3] = []
var _target: Array[Vector3] = []
var _hips := Vector3.ZERO
var _hips_target := Vector3.ZERO
var _state := ""
var _time := 0.0
var _phase := 0.0
var _yaw := 0.0
var _started := false
var _height_scale := 1.0


## build: 0 lean, 1 average, 2 stocky. Safe to call again (a kit change).
func setup(shirt: Color, shorts: Color, height_cm: int, build: int, skin: Color, hair: Color) -> void:
	build = clampi(build, 0, 2)
	if _pivot == null:
		_pivot = Node3D.new()
		add_child(_pivot)
		_skeleton = Skeleton3D.new()
		_pivot.add_child(_skeleton)
		_body = MeshInstance3D.new()
		_skeleton.add_child(_body)
		_body.skeleton = NodePath("..")
		# Dives and slides reach far outside the standing shape.
		_body.custom_aabb = AABB(Vector3(-2.2, -0.5, -2.2), Vector3(4.4, 3.4, 4.4))
		_pose.resize(BONES)
		_target.resize(BONES)
		_pose.fill(Vector3.ZERO)
		_target.fill(Vector3.ZERO)
		# So that team mates do not run in step.
		_phase = randf() * TAU
		_time = randf() * 10.0

	var key := "%s|%s|%s|%s|%d" % [shirt.to_html(), shorts.to_html(), skin.to_html(), hair.to_html(), build]
	if not _cache.has(key):
		_cache[key] = _build_mesh(shirt, shorts, build, skin, hair)
	var joints := _joints(build)
	_skeleton.clear_bones()
	for i in BONES:
		_skeleton.add_bone("b%d" % i)
		var parent: int = PARENTS[i]
		if parent >= 0:
			_skeleton.set_bone_parent(i, parent)
		var rest := Transform3D(Basis(), joints[i] - (joints[parent] if parent >= 0 else Vector3.ZERO))
		_skeleton.set_bone_rest(i, rest)
		_skeleton.set_bone_pose_position(i, rest.origin)
	_body.mesh = _cache[key]
	_body.skin = _skeleton.create_skin_from_rest_transforms()

	var tall := clampf(height_cm / 180.0, 0.88, 1.14)
	_height_scale = tall
	var wide := lerpf(1.0, tall, 0.4)
	_skeleton.scale = Vector3(wide, tall, wide) * DISPLAY_SCALE


func animate(delta: float, velocity: Vector3, facing: Vector3, state: String) -> void:
	if _pivot == null:
		return
	if state != _state:
		_state = state
		_time = 0.0
	_time += delta

	var look := Vector2(facing.x, facing.z)
	if look.length_squared() > 0.01:
		var yaw := atan2(look.x, look.y)
		_yaw = lerp_angle(_yaw, yaw, 1.0 - exp(-14.0 * delta)) if _started else yaw
		_started = true
	_pivot.rotation.y = _yaw

	_target.fill(Vector3.ZERO)
	_hips_target = Vector3.ZERO
	var rate := 28.0
	var flat := Vector2(velocity.x, velocity.z)
	match _state:
		"kick":
			_kick(1.0)
		"pass":
			_kick(0.55)
		"header":
			_header()
		"slide":
			_slide()
		"lunge":
			_lunge()
		"dive_left":
			_dive(1.0)
		"dive_right":
			_dive(-1.0)
		"fall":
			_fall()
		"celebrate":
			_celebrate()
		_:
			rate = 16.0
			var forward := Vector2(sin(_yaw), cos(_yaw))
			_move(delta, flat.length(), -1.0 if forward.dot(flat) < -0.5 else 1.0)

	var blend := 1.0 - exp(-rate * delta)
	for i in BONES:
		_pose[i] = _pose[i].lerp(_target[i], blend)
		_skeleton.set_bone_pose_rotation(i, Quaternion.from_euler(_pose[i]))
	_hips = _hips.lerp(_hips_target, blend)
	_skeleton.set_bone_pose_position(HIPS, Vector3(0, HIP_HEIGHT, 0) + _hips)


# Poses. Rotations are about the joint: on x, negative swings a hanging limb forward
# and positive leans the trunk forward; on z, positive moves toward the player's left.

## Idle, jog and sprint are one cycle: stride, lean and cadence grow with speed.
func _move(delta: float, speed: float, direction: float) -> void:
	if speed < 0.4:
		var breath := sin(_time * 2.2)
		_target[CHEST] = Vector3(0.03 + breath * 0.02, 0, 0)
		_target[L_ARM] = Vector3(0, 0, 0.12 + breath * 0.02)
		_target[R_ARM] = Vector3(0, 0, -0.12 - breath * 0.02)
		_target[L_FORE] = Vector3(-0.2, 0, 0)
		_target[R_FORE] = Vector3(-0.2, 0, 0)
		return
	var sprint := clampf((speed - 4.0) / 4.0, 0.0, 1.0)
	var effort := clampf(speed / 4.0, 0.25, 1.0)
	# Cycles a second (two steps each). Longer legs turn over more slowly.
	var cadence := (1.0 + minf(speed, 10.0) * 0.17) / sqrt(_height_scale)
	_phase = fposmod(_phase + delta * cadence * TAU * direction, TAU)
	var swing := sin(_phase)
	var stride := (0.55 + 0.45 * sprint) * effort
	_target[L_THIGH] = Vector3(-swing * stride - 0.15 * sprint, 0, 0)
	_target[R_THIGH] = Vector3(swing * stride - 0.15 * sprint, 0, 0)
	# The knee folds while its leg comes forward.
	var fold := (0.9 + 1.0 * sprint) * effort
	_target[L_SHIN] = Vector3(0.15 + maxf(0.0, cos(_phase)) * fold, 0, 0)
	_target[R_SHIN] = Vector3(0.15 + maxf(0.0, -cos(_phase)) * fold, 0, 0)
	var arms := (0.5 + 0.6 * sprint) * effort
	var elbow := -0.7 - 0.8 * sprint
	_target[L_ARM] = Vector3(swing * arms, 0, 0.14)
	_target[R_ARM] = Vector3(-swing * arms, 0, -0.14)
	_target[L_FORE] = Vector3(elbow, 0, 0)
	_target[R_FORE] = Vector3(elbow, 0, 0)
	_target[CHEST] = Vector3(0.06 * effort + 0.24 * sprint, swing * 0.14 * effort, 0)
	_target[HEAD] = Vector3(-0.15 * sprint, -swing * 0.1 * effort, 0)
	_hips_target.y = absf(cos(_phase)) * (0.05 + 0.04 * sprint) * effort - 0.03


## Right-footed. The ball has usually just gone, so the back swing is very short.
func _kick(power: float) -> void:
	var thigh: float
	var knee: float
	if _time < 0.07:
		thigh = 0.9 * power
		knee = 1.5 * power
	elif _time < 0.28:
		thigh = -1.35 * power
		knee = 0.15
	else:
		var back := 1.0 - clampf((_time - 0.28) / 0.17, 0.0, 1.0)
		thigh = -0.9 * power * back
		knee = 0.2 * back
	var weight := 1.0 - clampf((_time - 0.28) / 0.17, 0.0, 1.0)
	_target[R_THIGH] = Vector3(thigh, 0, 0)
	# A pass turns the foot out to use its inside.
	if power < 0.8:
		_target[R_THIGH].y = -0.7 * weight
	_target[R_SHIN] = Vector3(knee, 0, 0)
	_target[L_SHIN] = Vector3(0.25 * weight, 0, 0)
	_target[CHEST] = Vector3(0.15 * weight, 0.3 * power * weight, 0)
	_target[L_ARM] = Vector3(-0.5 * power * weight, 0, 1.2 * power * weight + 0.1)
	_target[R_ARM] = Vector3(0.6 * power * weight, 0, -0.5 * weight - 0.1)


func _header() -> void:
	var air := sin(PI * clampf(_time / DURATIONS.header, 0.0, 1.0))
	var snap := _time > 0.25 and _time < 0.45
	_hips_target.y = air * 0.6
	_target[CHEST] = Vector3(0.55 if snap else -0.35 * air, 0, 0)
	_target[HEAD] = Vector3(0.35 if snap else -0.25 * air, 0, 0)
	_target[L_ARM] = Vector3(-0.3 * air, 0, 1.1 * air + 0.1)
	_target[R_ARM] = Vector3(-0.3 * air, 0, -1.1 * air - 0.1)
	_target[L_FORE] = Vector3(-1.0 * air, 0, 0)
	_target[R_FORE] = Vector3(-1.0 * air, 0, 0)
	_target[L_SHIN] = Vector3(1.0 * air, 0, 0)
	_target[R_SHIN] = Vector3(1.0 * air, 0, 0)


## Leaning right back, one leg out ahead along the grass and the other tucked.
func _slide() -> void:
	_hips_target.y = -0.68
	_target[HIPS] = Vector3(-1.25, 0, 0)
	_target[CHEST] = Vector3(0.45, 0, 0)
	_target[HEAD] = Vector3(0.5, 0, 0)
	_target[R_THIGH] = Vector3(-0.15, 0, 0)
	_target[L_THIGH] = Vector3(-0.75, 0, 0.2)
	_target[L_SHIN] = Vector3(1.7, 0, 0)
	_target[L_ARM] = Vector3(0.7, 0, 1.0)
	_target[R_ARM] = Vector3(0.4, 0, -1.2)


func _lunge() -> void:
	_hips_target.y = -0.22
	_target[HIPS] = Vector3(0.25, 0, 0)
	_target[CHEST] = Vector3(0.35, 0, 0)
	_target[HEAD] = Vector3(-0.4, 0, 0)
	_target[R_THIGH] = Vector3(-1.35, 0, 0)
	_target[R_SHIN] = Vector3(0.2, 0, 0)
	_target[L_THIGH] = Vector3(0.45, 0, 0)
	_target[L_SHIN] = Vector3(0.9, 0, 0)
	_target[L_ARM] = Vector3(-0.6, 0, 0.8)
	_target[R_ARM] = Vector3(0.7, 0, -0.8)


## side is 1 for the player's left, -1 for the right. Crouch, take off, land flat.
func _dive(side: float) -> void:
	var flight := clampf((_time - 0.08) / 0.67, 0.0, 1.0)
	if _time < 0.08:
		_hips_target.y = -0.2
		_target[HIPS] = Vector3(0, 0, -side * 0.3)
		_target[L_SHIN] = Vector3(0.8, 0, 0)
		_target[R_SHIN] = Vector3(0.8, 0, 0)
		_target[L_THIGH] = Vector3(-0.5, 0, 0)
		_target[R_THIGH] = Vector3(-0.5, 0, 0)
	else:
		_hips_target.y = lerpf(0.0, -0.72, flight * flight) + sin(PI * flight) * 0.5
		_hips_target.x = side * 0.35 * flight
		_target[HIPS] = Vector3(0, 0, -side * 1.5 * minf(flight * 1.8, 1.0))
		# The trailing leg trails.
		_target[L_THIGH if side < 0.0 else R_THIGH] = Vector3(-0.3, 0, -side * 0.35)
		_target[L_SHIN if side < 0.0 else R_SHIN] = Vector3(0.7, 0, 0)
	# Both hands up past the head.
	_target[L_ARM] = Vector3(-0.2, 0, 2.85)
	_target[R_ARM] = Vector3(-0.2, 0, -2.85)


## Tripped: pitches forward onto the grass, arms out, and stays down.
func _fall() -> void:
	var down := clampf(_time / 0.35, 0.0, 1.0)
	_hips_target.y = -0.74 * down * down + sin(PI * down) * 0.15
	_target[HIPS] = Vector3(1.5 * down, 0, 0)
	_target[HEAD] = Vector3(-0.5 * down, 0, 0)
	_target[L_ARM] = Vector3(-2.5 * down, 0, 0.5)
	_target[R_ARM] = Vector3(-2.3 * down, 0, -0.6)
	_target[L_FORE] = Vector3(-0.4, 0, 0)
	_target[R_FORE] = Vector3(-0.6, 0, 0)
	_target[L_SHIN] = Vector3(0.9 * maxf(0.0, 1.0 - _time) + 0.2, 0, 0)
	_target[R_SHIN] = Vector3(0.4, 0, 0)


func _celebrate() -> void:
	var hop := absf(sin(_time * 6.0))
	_hips_target.y = hop * 0.22
	_target[CHEST] = Vector3(-0.15, 0, 0)
	_target[HEAD] = Vector3(-0.2, 0, 0)
	_target[L_ARM] = Vector3(0, 0, 2.6 + sin(_time * 12.0) * 0.2)
	_target[R_ARM] = Vector3(0, 0, -2.6 - sin(_time * 12.0) * 0.2)
	_target[L_SHIN] = Vector3(0.8 * hop, 0, 0)
	_target[R_SHIN] = Vector3(0.8 * hop, 0, 0)


# Mesh.

static func _joints(build: int) -> Array[Vector3]:
	var shoulder: float = [0.215, 0.25, 0.30][build]
	var hip: float = [0.09, 0.105, 0.125][build]
	return [
		Vector3(0, HIP_HEIGHT, 0), Vector3(0, 1.03, 0), Vector3(0, 1.53, 0),
		Vector3(shoulder, 1.42, 0), Vector3(shoulder + 0.02, 1.13, 0),
		Vector3(-shoulder, 1.42, 0), Vector3(-shoulder - 0.02, 1.13, 0),
		Vector3(hip, 0.93, 0), Vector3(hip, 0.50, 0),
		Vector3(-hip, 0.93, 0), Vector3(-hip, 0.50, 0),
	]


static func _build_mesh(shirt: Color, shorts: Color, build: int, skin: Color, hair: Color) -> ArrayMesh:
	var data := {
		"v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray(),
		"b": PackedInt32Array(), "w": PackedFloat32Array(),
	}
	var joints := _joints(build)
	var limb: float = [0.84, 1.0, 1.24][build]
	var chest: float = [0.155, 0.19, 0.245][build]
	var waist: float = [0.12, 0.15, 0.22][build]
	var depth: float = [0.085, 0.105, 0.15][build]
	var boot: Color = BOOTS[absi(hash([skin, hair, build])) % BOOTS.size()]
	var trim := shirt.lerp(Color.BLACK if shirt.get_luminance() > 0.45 else Color.WHITE, 0.6)

	# Each ring is (height, half width, half depth).
	_loft(data, HIPS, shorts, 0, 0, [Vector3(0.86, waist * 0.9, depth), Vector3(0.96, waist * 1.04, depth * 1.08), Vector3(1.05, waist, depth)], 8)
	_loft(data, CHEST, shirt, 0, 0, [Vector3(1.02, waist * 1.05, depth * 1.06), Vector3(1.16, waist, depth),
		Vector3(1.34, chest, depth * 1.12), Vector3(1.45, chest * 1.12, depth), Vector3(1.50, chest * 0.55, depth * 0.7)], 8)
	_loft(data, CHEST, trim, 0, 0, [Vector3(1.485, 0.085, 0.078), Vector3(1.52, 0.068, 0.066)], 8)
	_loft(data, CHEST, skin, 0, 0, [Vector3(1.50, 0.056 * limb, 0.056 * limb), Vector3(1.58, 0.052 * limb, 0.052 * limb)], 6)

	_loft(data, HEAD, skin, 0, 0, [Vector3(1.545, 0.065, 0.07), Vector3(1.60, 0.11, 0.115),
		Vector3(1.69, 0.128, 0.132), Vector3(1.77, 0.108, 0.115), Vector3(1.81, 0.055, 0.06)], 8)
	_loft(data, HEAD, hair, 0, -0.008, [Vector3(1.73, 0.138, 0.14), Vector3(1.785, 0.118, 0.124), Vector3(1.835, 0.05, 0.055)], 8)
	_loft(data, HEAD, hair, 0, -0.06, [Vector3(1.60, 0.085, 0.065), Vector3(1.66, 0.13, 0.085), Vector3(1.74, 0.13, 0.085)], 8)
	for x in [-0.045, 0.045]:
		_loft(data, HEAD, Color(0.08, 0.06, 0.05), x, 0.128, [Vector3(1.675, 0.016, 0.01), Vector3(1.70, 0.016, 0.01)], 4)

	for side in 2:
		var arm := L_ARM if side == 0 else R_ARM
		var sx: float = joints[arm].x
		# Thin arms vanish at the match camera's distance.
		var thick := limb * 1.15
		_loft(data, arm, shirt, sx, 0, [Vector3(1.27, 0.057 * thick, 0.057 * thick), Vector3(1.40, 0.07 * thick, 0.07 * thick), Vector3(1.47, 0.045, 0.045)], 6)
		_loft(data, arm, skin, sx, 0, [Vector3(1.11, 0.041 * thick, 0.041 * thick), Vector3(1.29, 0.05 * thick, 0.05 * thick)], 6)
		var fx: float = joints[arm + 1].x
		_loft(data, arm + 1, skin, fx, 0, [Vector3(0.87, 0.031 * thick, 0.031 * thick), Vector3(1.06, 0.045 * thick, 0.045 * thick), Vector3(1.15, 0.041 * thick, 0.041 * thick)], 6)
		_loft(data, arm + 1, skin, fx, 0.005, [Vector3(0.78, 0.026, 0.032), Vector3(0.83, 0.038, 0.046), Vector3(0.88, 0.028, 0.034)], 6)

		var leg := L_THIGH if side == 0 else R_THIGH
		var hx: float = joints[leg].x
		_loft(data, leg, shorts, hx, 0, [Vector3(0.66, 0.084 * limb, 0.088 * limb), Vector3(0.96, 0.095 * limb, 0.10 * limb)], 6)
		_loft(data, leg, skin, hx, 0, [Vector3(0.48, 0.053 * limb, 0.055 * limb), Vector3(0.68, 0.072 * limb, 0.076 * limb)], 6)
		_loft(data, leg + 1, skin, hx, 0, [Vector3(0.43, 0.052 * limb, 0.054 * limb), Vector3(0.52, 0.054 * limb, 0.056 * limb)], 6)
		_loft(data, leg + 1, shirt, hx, -0.005, [Vector3(0.08, 0.04 * limb, 0.042 * limb), Vector3(0.31, 0.066 * limb, 0.072 * limb), Vector3(0.45, 0.056 * limb, 0.06 * limb)], 6)
		_loft(data, leg + 1, trim, hx, -0.005, [Vector3(0.41, 0.061 * limb, 0.065 * limb), Vector3(0.455, 0.06 * limb, 0.064 * limb)], 6)
		_loft(data, leg + 1, boot, hx, 0.045, [Vector3(0.0, 0.062, 0.13), Vector3(0.055, 0.064, 0.128), Vector3(0.11, 0.048, 0.075)], 8)

	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.vertex_color_is_srgb = true
		_material.roughness = 1.0
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = data.v
	arrays[Mesh.ARRAY_NORMAL] = data.n
	arrays[Mesh.ARRAY_COLOR] = data.c
	arrays[Mesh.ARRAY_BONES] = data.b
	arrays[Mesh.ARRAY_WEIGHTS] = data.w
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _material)
	return mesh


## A closed tube through elliptical rings, low to high, all weighted to one bone.
static func _loft(data: Dictionary, bone: int, color: Color, x: float, z: float, rings: Array, sides: int) -> void:
	var points := []
	for ring: Vector3 in rings:
		var loop := PackedVector3Array()
		for s in sides:
			var angle := TAU * (s + 0.5) / sides
			loop.append(Vector3(x + sin(angle) * ring.y, ring.x, z + cos(angle) * ring.z))
		points.append(loop)
	for r in rings.size() - 1:
		var middle := Vector3(x, (rings[r].x + rings[r + 1].x) * 0.5, z)
		for s in sides:
			var t := (s + 1) % sides
			_triangle(data, bone, color, middle, points[r][s], points[r][t], points[r + 1][t])
			_triangle(data, bone, color, middle, points[r][s], points[r + 1][t], points[r + 1][s])
	var inside := Vector3(x, (rings[0].x + rings[-1].x) * 0.5, z)
	for end in [0, rings.size() - 1]:
		for s in range(1, sides - 1):
			_triangle(data, bone, color, inside, points[end][0], points[end][s], points[end][s + 1])


## Flat shaded. The winding is fixed up so the face points away from `inside`.
static func _triangle(data: Dictionary, bone: int, color: Color, inside: Vector3, a: Vector3, b: Vector3, c: Vector3) -> void:
	var normal := (b - a).cross(c - a)
	if normal.length_squared() < 1e-12:
		return
	normal = normal.normalized()
	# Godot's front faces wind clockwise.
	if normal.dot((a + b + c) / 3.0 - inside) < 0.0:
		normal = -normal
	else:
		var swap := b
		b = c
		c = swap
	for p in [a, b, c]:
		data.v.append(p)
		data.n.append(normal)
		data.c.append(color)
		data.b.append_array(PackedInt32Array([bone, 0, 0, 0]))
		data.w.append_array(PackedFloat32Array([1.0, 0.0, 0.0, 0.0]))
