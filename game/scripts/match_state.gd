class_name MatchState
extends RefCounted
## The match itself: players, ball, possession and actions. Team 0 (the user) attacks +x.

const REACH := 1.1
const TACKLE_REACH := 2.2
const SPOTS := [Vector2(-47, 0), Vector2(-32, -20), Vector2(-34, -7), Vector2(-34, 7),
	Vector2(-32, 20), Vector2(-18, -14), Vector2(-20, 0), Vector2(-18, 14),
	Vector2(-6, -18), Vector2(-2, 0), Vector2(-6, 18)]

var players: Array[Footballer] = []
var ball := Ball.new()
## Index of the player with the ball, or -1 when it is loose.
var owner := -1
var controlled := 0
var receiver := -1
## Where a through ball was aimed, so the receiver runs on instead of coming back for it.
var run_to := Vector3.INF
var score := [0, 0]
var ai_enabled := true
var rng := RandomNumberGenerator.new()


func _init(seed_value := 0) -> void:
	rng.seed = seed_value
	# Even indices are the user's team, odd are opponents. Index 0 is the user's striker.
	var order := [9, 0, 1, 2, 3, 4, 5, 6, 7, 8, 10]
	for spot_index in order:
		var spot: Vector2 = SPOTS[spot_index]
		players.append(Footballer.new(0, Vector3(spot.x, 0, spot.y)))
		players.append(Footballer.new(1, Vector3(-spot.x, 0, spot.y)))
	kickoff()


func kickoff() -> void:
	for p in players:
		p.position = p.home
		p.velocity = Vector3.ZERO
		p.stunned = 0.0
		p.touch_wait = 0.0
	ball.position = Vector3(0, Ball.RADIUS, 0)
	ball.velocity = Vector3.ZERO
	owner = -1
	receiver = -1
	controlled = 0


func user_has_ball() -> bool:
	return owner >= 0 and players[owner].team == 0


func step(delta: float, move: Vector2, sprint: bool) -> void:
	for i in players.size():
		var p := players[i]
		var scale := 0.92 if i == owner else 1.0
		if i == controlled and move.length() >= 0.15:
			p.step(delta, move, sprint, scale)
		elif i == receiver:
			var running_on := run_to != Vector3.INF and _flat(ball.position, run_to) > 6.0
			p.step(delta, _towards(p, run_to if running_on else _meeting_point(p)), false)
		elif ai_enabled and i != controlled:
			_think(i, delta, scale)
		else:
			p.step(delta, Vector2.ZERO, false, scale)
	if owner >= 0:
		_carry(delta)
	else:
		var scored := ball.step(delta)
		if scored != 0:
			score[0 if scored > 0 else 1] += 1
			kickoff()
			return
		_collect()


func _carry(delta: float) -> void:
	var p := players[owner]
	var lead: float = 0.8 + 0.35 * clampf(p.velocity.length() / p.top_speed() - 0.9, 0.0, 0.4) \
		+ (20 - p.attributes.dribbling) * 0.01
	var spot: Vector3 = p.position + p.facing * lead
	spot.y = Ball.RADIUS
	var previous := ball.position
	ball.position = previous.lerp(spot, 1.0 - exp(-25.0 * delta))
	ball.velocity = p.velocity


func _collect() -> void:
	if ball.position.y > 1.6:
		return
	var best := -1
	var best_distance := REACH
	for i in players.size():
		var p := players[i]
		if p.stunned > 0.0 or p.touch_wait > 0.0:
			continue
		var distance := _flat(p.position, ball.position)
		if distance < best_distance:
			best = i
			best_distance = distance
	if best >= 0:
		owner = best
		receiver = -1
		if players[best].team == 0:
			controlled = best


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _towards(p: Footballer, target: Vector3) -> Vector2:
	var offset := Vector2(target.x - p.position.x, target.z - p.position.z)
	return offset.limit_length(1.0) if offset.length() > 0.3 else Vector2.ZERO


## Where a runner can cut off the loose ball, looking a little ahead.
func _meeting_point(p: Footballer) -> Vector3:
	var ahead := clampf(_flat(p.position, ball.position) / 25.0, 0.0, 0.8)
	return ball.position + ball.velocity * ahead


func _nearest(team: int, to: Vector3, excluding := -1) -> int:
	var best := -1
	var best_distance := INF
	for i in players.size():
		if players[i].team != team or i == excluding or players[i].stunned > 0.0:
			continue
		var distance := _flat(players[i].position, to)
		if distance < best_distance:
			best = i
			best_distance = distance
	return best


## Stand-in AI for phase 1: one chaser per team, everyone else keeps their shape.
func _think(i: int, delta: float, scale: float) -> void:
	var p := players[i]
	var move := Vector2.ZERO
	if i == owner:
		var goal := Vector3(Ball.HALF_LENGTH if p.team == 0 else -Ball.HALF_LENGTH, 0, 0)
		move = _towards(p, goal)
		if p.team == 1 and _flat(p.position, goal) < 20.0:
			_kick((goal - p.position).normalized() * 26.0 + Vector3.UP * 2.0)
	elif (owner < 0 or players[owner].team != p.team) and (
			i == _nearest(p.team, ball.position, controlled if p.team == 0 else -1)
			or (owner >= 0 and _flat(p.position, ball.position) < 8.0)):
		move = _towards(p, _meeting_point(p))
		if owner >= 0 and players[owner].team != p.team and _flat(p.position, ball.position) < 1.3 and p.touch_wait <= 0.0:
			_attempt_tackle(i)
	else:
		var shift := Vector3(ball.position.x * 0.35, 0, ball.position.z * 0.2)
		move = _towards(p, p.home + shift) * 0.7
	p.step(delta, move, false, scale)


func _kick(velocity: Vector3) -> void:
	if owner < 0:
		return
	players[owner].touch_wait = 0.4
	ball.velocity = velocity
	owner = -1


func pass_ball(aim: Vector2, through: bool) -> void:
	if not user_has_ball():
		return
	var from := players[owner]
	var direction := Vector3(aim.x, 0, aim.y).normalized() if aim.length() > 0.15 else from.facing
	var best := -1
	var best_score := -INF
	for i in players.size():
		if i == owner or players[i].team != from.team:
			continue
		var offset := players[i].position - from.position
		var value := direction.dot(offset.normalized()) * 3.0 - offset.length() / 40.0
		if value > best_score:
			best = i
			best_score = value
	if best < 0:
		return
	var target := players[best].position + players[best].velocity * 0.4
	if through:
		target.x = clampf(target.x + 9.0, -Ball.HALF_LENGTH + 2.0, Ball.HALF_LENGTH - 2.0)
	var line := target - ball.position
	line.y = 0.0
	var error: float = (20 - from.attributes.passing) * 0.004
	var speed := clampf(line.length() * 1.1 + 8.0, 12.0, 32.0)
	_kick(line.normalized().rotated(Vector3.UP, rng.randf_range(-error, error)) * speed)
	receiver = best
	controlled = best
	run_to = target if through else Vector3.INF


## power runs from 0 (tap) to 1 (held). aim.y bends the shot towards a post.
func shoot(aim: Vector2, power: float) -> void:
	if not user_has_ball():
		return
	var from := players[owner]
	var target := Vector3(Ball.HALF_LENGTH + 1.0, 0, clampf(aim.y, -1.0, 1.0) * Ball.GOAL_HALF * 0.85)
	var line := target - ball.position
	line.y = 0.0
	var error: float = (20 - from.attributes.finishing) * 0.004 * (1.0 + power)
	var direction := line.normalized().rotated(Vector3.UP, rng.randf_range(-error, error))
	_kick(direction * (20.0 + 14.0 * power) + Vector3.UP * (1.0 + 4.0 * power))
	receiver = -1


func tackle() -> void:
	var p := players[controlled]
	if p.stunned > 0.0:
		return
	if owner >= 0 and players[owner].team != p.team and _flat(p.position, ball.position) < TACKLE_REACH:
		p.facing = (ball.position - p.position).slide(Vector3.UP).normalized()
		_attempt_tackle(controlled)


func _attempt_tackle(i: int) -> void:
	var tackler := players[i]
	var holder := players[owner]
	var chance := clampf(0.5 + (tackler.attributes.tackling - holder.attributes.dribbling) * 0.03, 0.15, 0.9)
	tackler.touch_wait = 0.9
	if rng.randf() < chance:
		holder.stunned = 0.6
		tackler.touch_wait = 0.0
		owner = i
		if tackler.team == 0:
			controlled = i
	else:
		tackler.stunned = 0.6


func switch_player() -> void:
	var next := _nearest(0, ball.position, controlled)
	if next >= 0:
		controlled = next
