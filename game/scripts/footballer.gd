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
## Seconds left of a slide tackle.
var slide := 0.0
## Seconds left of taking a fast ball under control.
var settle := 0.0
var number := 1
var height := 180
## 0 lean, 1 average, 2 stocky.
var build := 1
## "Explosive", "Controlled" or "Lengthy", as FC's acceleration types.
var style := "Controlled"
var skill_stars := 2
## Something to show on the player model, such as "kick" or "fall", and for how long.
var action := ""
var action_time := 0.0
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
	return 4.4 + attributes.pace * 0.16


## Sprinting separates players much more than jogging does.
func sprint_speed() -> float:
	var top: float = 5.2 + attributes.pace * 0.25
	return top * (0.97 if style == "Explosive" else (1.03 if style == "Lengthy" else 1.0))


func act(what: String, seconds: float) -> void:
	action = what
	action_time = seconds


func step(delta: float, move: Vector2, sprint: bool, speed_scale := 1.0) -> void:
	touch_wait = maxf(0.0, touch_wait - delta)
	skill_wait = maxf(0.0, skill_wait - delta)
	settle = maxf(0.0, settle - delta)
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
		stamina = maxf(0.0, stamina - delta / (8.0 + attributes.stamina * 0.5) * (0.85 if build == 0 else 1.0))
	else:
		stamina = minf(1.0, stamina + delta * (0.02 if sprint else 0.05))
	var speed := (sprint_speed() if sprinting else top_speed()) * speed_scale
	var target := Vector3(move.x, 0, move.y) * speed
	# Momentum: getting going takes longer than pulling up, and turning back means stopping first.
	var braking := target == Vector3.ZERO or velocity.dot(target) < 0.0
	var kick_off := 1.25 if style == "Explosive" else (0.8 if style == "Lengthy" else 1.0)
	var rate: float = 30.0 if braking else (8.0 + attributes.acceleration * 0.9) * kick_off
	velocity = velocity.move_toward(target, rate * delta)
	position += velocity * delta
	position.x = clampf(position.x, -Ball.HALF_LENGTH, Ball.HALF_LENGTH)
	position.z = clampf(position.z, -Ball.HALF_WIDTH, Ball.HALF_WIDTH)
	if velocity.length() > 0.5:
		facing = velocity.normalized()
