class_name MatchAI
extends RefCounted
## Decisions for computer-controlled players.


static func think(m: MatchState, i: int, delta: float, scale: float) -> void:
	var p := m.players[i]
	p.decision_wait = maxf(0.0, p.decision_wait - delta)
	var move := Vector2.ZERO
	var sprint := false
	if i == m.owner:
		move = _with_ball(m, i)
		# Burst into open grass.
		sprint = _space(m, p.team, p.position + Vector3(m.attack_direction(p.team) * 8.0, 0, 0)) > 7.0 and p.stamina > 0.4
	elif p.role == "GK":
		move = _keeper(m, p)
	else:
		var plan := _without_ball(m, i)
		var target: Vector3 = plan[0]
		move = m.towards(p, target) * (1.0 if plan[1] else 0.85)
		sprint = plan[1] and m.restart == "" and p.stamina > 0.25 and m.flat(p.position, target) > 3.0
	p.step(delta, move, sprint, scale)


## Metres from a spot to the nearest opponent of the given team.
static func _space(m: MatchState, team: int, spot: Vector3) -> float:
	var rival := m.nearest(1 - team, spot)
	return 30.0 if rival < 0 else m.flat(m.players[rival].position, spot)


static func _with_ball(m: MatchState, i: int) -> Vector2:
	var p := m.players[i]
	var direction := m.attack_direction(p.team)
	var goal := Vector3(Ball.HALF_LENGTH * direction, 0, 0)
	var marker := m.nearest(1 - p.team, p.position)
	var pressure := 99.0 if marker < 0 else m.flat(m.players[marker].position, p.position)
	if p.decision_wait <= 0.0:
		p.decision_wait = 0.4
		var range_to_goal := m.flat(p.position, goal)
		if p.role != "GK" and range_to_goal < 24.0 and absf(p.position.z) < 18.0 \
				and (range_to_goal < 13.0 or m.rng.randf() < 0.25):
			var keeper := m.players[3 - p.team]
			var side := -1.0 if keeper.position.z > 0.0 else 1.0
			m.shoot_from(i, side * m.rng.randf_range(0.4, 1.15), m.rng.randf_range(0.3, 1.0))
			return Vector2.ZERO
		if p.role == "GK" or pressure < 4.0 or m.rng.randf() < 0.3:
			# Unmarked players only give the ball up for a clearly better position.
			var target := m.best_pass(i, 0.3 if pressure < 4.0 else 1.6)
			if target >= 0:
				m.pass_to(i, target, m.players[target].role == "FW" and m.rng.randf() < 0.45)
				return Vector2.ZERO
		if pressure < (4.0 if p.position.x * direction < -38.0 else 2.5) and p.position.x * direction < 0.0 and (p.position.x * direction < -20.0 or absf(p.position.z) > 22.0):
			m.clear_ball(i)
			return Vector2.ZERO
	if p.role == "GK":
		return Vector2.ZERO
	# Dribble the most open way that still gains ground.
	var aim := goal if m.flat(p.position, goal) < 30.0 else Vector3(goal.x, 0, p.position.z)
	var ahead := m.towards(p, aim)
	var best := ahead
	var best_value := -INF
	for turn in [-1.2, -0.6, 0.0, 0.6, 1.2]:
		var way: Vector2 = ahead.rotated(turn)
		var spot := p.position + Vector3(way.x, 0, way.y) * 5.0
		var value: float = minf(_space(m, p.team, spot), 8.0) - absf(turn) * 2.5
		if absf(spot.z) > Ball.HALF_WIDTH - 1.0 or absf(spot.x) > Ball.HALF_LENGTH - 1.0:
			value -= 8.0
		if value > best_value:
			best = way
			best_value = value
	return best


## Stays on a line in front of goal, between the ball and the middle of the net.
static func _keeper(m: MatchState, p: Footballer) -> Vector2:
	var direction := m.attack_direction(p.team)
	var line := -direction * (Ball.HALF_LENGTH - 1.5)
	var ball := m.ball.position
	var z := ball.z * 0.3
	if m.owner < 0 and m.ball.velocity.x * -direction > 8.0:
		z = ball.z + m.ball.velocity.z * ((line - ball.x) / m.ball.velocity.x)
	var target := Vector3(line, 0, clampf(z, -Ball.GOAL_HALF + 0.4, Ball.GOAL_HALF - 0.4))
	# Come out for a slow loose ball close to goal.
	if m.owner < 0 and m.flat(ball, Vector3(line, 0, 0)) < 12.0 and m.ball.velocity.length() < 9.0:
		target = ball
	return m.towards(p, target)


static func _without_ball(m: MatchState, i: int) -> Array:
	var p := m.players[i]
	if m.owner >= 0 and m.players[m.owner].team == p.team:
		return _attack(m, i)
	return _defend(m, i)


## Where the side's shape puts this player for the current ball position.
static func _shape(m: MatchState, p: Footballer, push: float) -> Vector3:
	var direction := m.attack_direction(p.team)
	var ball := m.ball.position
	var target := p.home + Vector3(ball.x * 0.6 + direction * push, 0, 0)
	# The whole block slides towards the side the ball is on.
	target.z = p.home.z * 0.85 + ball.z * 0.35
	target.x = clampf(target.x, -Ball.HALF_LENGTH + 4.0, Ball.HALF_LENGTH - 4.0)
	return target


static func _defend(m: MatchState, i: int) -> Array:
	var p := m.players[i]
	var direction := m.attack_direction(p.team)
	var ball := m.ball.position
	var own_goal := Vector3(-direction * Ball.HALF_LENGTH, 0, 0)
	var skip := m.controlled if p.team == 0 and not m.auto_user else -1
	var first := m.nearest(p.team, ball, skip)
	if m.restart == "":
		var to_ball := m.flat(p.position, ball)
		if i == first:
			# Close down from the goal side so the carrier cannot simply run past.
			if m.owner >= 0 and to_ball < 1.4 and p.touch_wait <= 0.0:
				m.attempt_tackle(i)
			if m.owner < 0:
				return [m.meeting_point(p), true]
			var inside := (own_goal - ball).slide(Vector3.UP).normalized()
			return [ball + inside * (1.0 if to_ball < 6.0 else 3.0), true]
		# A second man covers behind the first.
		if i == m.nearest(p.team, ball, first) and i != skip and m.flat(p.position, ball) < 20.0:
			if m.owner >= 0 and to_ball < 1.4 and p.touch_wait <= 0.0:
				m.attempt_tackle(i)
			return [ball + (own_goal - ball).slide(Vector3.UP).normalized() * 6.0, false]
	var target := _shape(m, p, 0.0)
	# Pick up the most dangerous opponent nearby, standing between him and the goal.
	if p.role != "FW":
		var rival := m.nearest(1 - p.team, target)
		if rival >= 0 and rival != m.owner and m.flat(m.players[rival].position, target) < (10.0 if p.role == "DF" else 7.0):
			var mark: Vector3 = m.players[rival].position
			target = mark + (own_goal - mark).slide(Vector3.UP).normalized() * 1.8
			# Caught out: get back at full speed.
	var behind := (p.position.x - ball.x) * direction > 3.0
	return [target, behind and p.role != "FW"]


static func _attack(m: MatchState, i: int) -> Array:
	var p := m.players[i]
	var direction := m.attack_direction(p.team)
	var holder := m.players[m.owner]
	var ball := m.ball.position
	var line := maxf(m.offside_line(p.team), ball.x * direction)
	var progress := ball.x * direction
	var target := _shape(m, p, 16.0 if p.role == "FW" else 13.0)
	var sprint := false
	# Three teammates come to offer a pass.
	var closer := 0
	for j in m.players.size():
		var other := m.players[j]
		if j != i and j != m.owner and other.team == p.team and other.role != "GK" and other.role != "FW" \
				and m.flat(other.position, holder.position) < m.flat(p.position, holder.position):
			closer += 1
	if p.role == "FW":
		# Run in behind the last defender; in the final third, attack the box.
		if progress > 22.0:
			target = Vector3(direction * (Ball.HALF_LENGTH - 8.0), 0, signf(p.home.z) * 4.0 - ball.z * 0.15)
		else:
			target.x = direction * (line - 0.5)
		sprint = p.number % 2 == 1
	elif closer < 3:
		# Offer a passing angle: the most open spot around the carrier.
		var best_value := -INF
		for offset in [Vector2(10, 8), Vector2(10, -8), Vector2(2, 12), Vector2(2, -12), Vector2(-8, 7), Vector2(-8, -7)]:
			var spot: Vector3 = holder.position + Vector3(offset.x * direction, 0, offset.y)
			var value: float = minf(_space(m, p.team, spot), 12.0) + offset.x * 0.25 - m.flat(p.position, spot) * 0.3
			if absf(spot.z) < Ball.HALF_WIDTH - 2.0 and absf(spot.x) < Ball.HALF_LENGTH - 3.0 and value > best_value:
				best_value = value
				target = spot
		sprint = m.flat(p.position, target) > 7.0
	elif absf(p.home.z) > 12.0:
		# Wide players stretch the pitch.
		target.z = signf(p.home.z) * (Ball.HALF_WIDTH - 6.0)
		sprint = progress > 0.0 and p.role == "MF"
	elif p.role == "MF" and progress > 25.0:
		target = Vector3(direction * (Ball.HALF_LENGTH - 17.0), 0, p.home.z)
	# Never wait offside.
	target.x = minf(target.x * direction, line - 0.5) * direction
	target.x = clampf(target.x, -Ball.HALF_LENGTH + 4.0, Ball.HALF_LENGTH - 4.0)
	return [target, sprint]
