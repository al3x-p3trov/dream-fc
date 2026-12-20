class_name Footballer
extends RefCounted
## One player's movement and attributes (1 to 20, as in PLAN.md). No rendering.

const SPRINT_BOOST := 1.3
const DEFAULTS := {
	"pace": 14, "acceleration": 14, "stamina": 14,
	"dribbling": 12, "finishing": 12, "passing": 12, "tackling": 12,
}

var team: int
var home: Vector3
var position: Vector3
var velocity := Vector3.ZERO
var facing: Vector3
var attributes: Dictionary
var stamina := 1.0
## Seconds during which the player cannot move or touch the ball.
var stunned := 0.0
## Seconds during which the player cannot touch the ball (just kicked it).
var touch_wait := 0.0


func _init(p_team: int, p_home: Vector3, p_attributes := {}) -> void:
	team = p_team
	home = p_home
	position = p_home
	facing = Vector3.RIGHT if p_team == 0 else Vector3.LEFT
	attributes = DEFAULTS.duplicate()
	attributes.merge(p_attributes, true)


func top_speed() -> float:
	return 5.5 + attributes.pace * 0.25


func step(delta: float, move: Vector2, sprint: bool, speed_scale := 1.0) -> void:
	touch_wait = maxf(0.0, touch_wait - delta)
	if stunned > 0.0:
		stunned = maxf(0.0, stunned - delta)
		move = Vector2.ZERO
	move = move.limit_length(1.0)
	if move.length() < 0.15:
		move = Vector2.ZERO
	var sprinting := sprint and move != Vector2.ZERO and stamina > 0.05
	if sprinting:
		stamina = maxf(0.0, stamina - delta / (8.0 + attributes.stamina * 0.5))
	else:
		stamina = minf(1.0, stamina + delta * (0.02 if sprint else 0.05))
	var speed := top_speed() * speed_scale * (SPRINT_BOOST if sprinting else 1.0)
	var target := Vector3(move.x, 0, move.y) * speed
	velocity = velocity.move_toward(target, (12.0 + attributes.acceleration * 1.5) * delta)
	position += velocity * delta
	position.x = clampf(position.x, -Ball.HALF_LENGTH, Ball.HALF_LENGTH)
	position.z = clampf(position.z, -Ball.HALF_WIDTH, Ball.HALF_WIDTH)
	if velocity.length() > 0.5:
		facing = velocity.normalized()
