class_name Footballer
extends RefCounted
## One player's movement and attributes (1 to 20, as in PLAN.md). No rendering.

const DEFAULTS := {
	"pace": 14, "acceleration": 14, "stamina": 14,
	"dribbling": 12, "finishing": 12, "passing": 12, "tackling": 12, "keeping": 12,
}

var team: int
## "GK", "DF", "MF" or "FW".
var role := "MF"
var yellows := 0
var sent_off := false
## Computer players wait this long before their next decision with the ball.
var decision_wait := 0.0
## Seconds left of a skill move's burst, which the stick cannot steer.
var burst := 0.0
var skill_wait := 0.0
## Seconds left of a tackle lunge.
var lunge := 0.0
var number := 1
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


## Jogging speed in metres a second.
func top_speed() -> float:
	return 5.2 + attributes.pace * 0.2


## Sprinting separates players much more than jogging does.
func sprint_speed() -> float:
	return 6.0 + attributes.pace * 0.39


func step(delta: float, move: Vector2, sprint: bool, speed_scale := 1.0) -> void:
	touch_wait = maxf(0.0, touch_wait - delta)
	skill_wait = maxf(0.0, skill_wait - delta)
	if burst > 0.0:
		burst -= delta
		position += velocity * delta
		position.x = clampf(position.x, -Ball.HALF_LENGTH, Ball.HALF_LENGTH)
		position.z = clampf(position.z, -Ball.HALF_WIDTH, Ball.HALF_WIDTH)
		return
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
	var speed := (sprint_speed() if sprinting else top_speed()) * speed_scale
	var target := Vector3(move.x, 0, move.y) * speed
	velocity = velocity.move_toward(target, (12.0 + attributes.acceleration * 1.5) * delta)
	position += velocity * delta
	position.x = clampf(position.x, -Ball.HALF_LENGTH, Ball.HALF_LENGTH)
	position.z = clampf(position.z, -Ball.HALF_WIDTH, Ball.HALF_WIDTH)
	if velocity.length() > 0.5:
		facing = velocity.normalized()
