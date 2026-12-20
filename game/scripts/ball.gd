class_name Ball
extends RefCounted
## Ball physics on the ground plane (x along the pitch, z across, y up). No rendering.

const RADIUS := 0.35
const HALF_LENGTH := 52.5
const HALF_WIDTH := 34.0
const GOAL_HALF := 3.66
const GOAL_HEIGHT := 2.44
const GRAVITY := 20.0
const ROLL_DRAG := 0.9

var position := Vector3(0, RADIUS, 0)
var velocity := Vector3.ZERO
## Sideways pull from spin, while the ball is in flight.
var curve := Vector3.ZERO


## Returns +1 for a goal at the +x end, -1 at the -x end, otherwise 0.
## The ball may leave the pitch; MatchState decides the restart.
func step(delta: float) -> int:
	velocity.y -= GRAVITY * delta
	velocity += curve * delta
	position += velocity * delta
	if position.y <= RADIUS:
		position.y = RADIUS
		velocity.y = -velocity.y * 0.5 if velocity.y < -2.0 else 0.0
		var drag := exp(-ROLL_DRAG * delta)
		velocity.x *= drag
		velocity.z *= drag
	if absf(position.x) > HALF_LENGTH and absf(position.z) < GOAL_HALF and position.y < GOAL_HEIGHT:
		var side := int(signf(position.x))
		velocity = Vector3.ZERO
		position = Vector3(0, RADIUS, 0)
		return side
	return 0
