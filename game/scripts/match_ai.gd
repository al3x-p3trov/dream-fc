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
	elif p.role == "GK":
		move = _keeper(m, p)
	else:
		move = _without_ball(m, i)
		# Chasing back or closing down is done at full speed.
		sprint = m.flat(p.position, m.ball.position) < 15.0 and m.restart == "" and p.stamina > 0.3 \
			and (m.owner < 0 or m.players[m.owner].team != p.team)
	p.step(delta, move, sprint, scale)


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
			m.shoot_from(i, m.rng.randf_range(-1.15, 1.15), m.rng.randf_range(0.3, 1.0))
			return Vector2.ZERO
		if p.role == "GK" or pressure < 4.0 or m.rng.randf() < 0.3:
			# Unmarked players only give the ball up for a clearly better position.
			var target := m.best_pass(i, 0.3 if pressure < 4.0 else 1.6)
			if target >= 0:
				m.pass_to(i, target, pressure >= 4.0 and m.rng.randf() < 0.3)
				return Vector2.ZERO
		if pressure < (4.0 if p.position.x * direction < -38.0 else 2.5) and p.position.x * direction < 0.0 and (p.position.x * direction < -20.0 or absf(p.position.z) > 22.0):
			m.clear_ball(i)
			return Vector2.ZERO
	if p.role == "GK":
		return Vector2.ZERO
	# Carry the ball straight up the pitch, and only cut inside near the box.
	var move := m.towards(p, goal if m.flat(p.position, goal) < 30.0 else Vector3(goal.x, 0, p.position.z))
	if marker >= 0 and pressure < 5.0:
		var away := p.position - m.players[marker].position
		move = (move + Vector2(away.x, away.z).normalized() * 0.7).normalized()
	return move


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


static func _without_ball(m: MatchState, i: int) -> Vector2:
	var p := m.players[i]
	var direction := m.attack_direction(p.team)
	var team_has := m.owner >= 0 and m.players[m.owner].team == p.team
	var to_ball := m.flat(p.position, m.ball.position)
	if not team_has and m.restart == "":
		var skip := m.controlled if p.team == 0 and not m.auto_user else -1
		if i == m.nearest(p.team, m.ball.position, skip) or (m.owner >= 0 and to_ball < 7.0):
			if m.owner >= 0 and to_ball < 1.3 and p.touch_wait <= 0.0:
				m.attempt_tackle(i)
			return m.towards(p, m.meeting_point(p))
	var ball := m.ball.position
	var target := p.home + Vector3(ball.x * 0.6, 0, ball.z * 0.3)
	if team_has:
		target.x += direction * (20.0 if p.role == "FW" else 14.0)
		# Do not run offside.
		var limit := maxf(m.offside_line(p.team), ball.x * direction) - 0.5
		target.x = minf(target.x * direction, limit) * direction
	elif p.role == "DF":
		var rival := m.nearest(1 - p.team, target)
		if rival >= 0 and m.flat(m.players[rival].position, target) < 9.0:
			target = m.players[rival].position + Vector3(-direction * 1.5, 0, 0)
	target.x = clampf(target.x, -Ball.HALF_LENGTH + 4.0, Ball.HALF_LENGTH - 4.0)
	return m.towards(p, target) * 0.85
