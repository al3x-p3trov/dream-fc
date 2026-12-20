class_name MatchState
extends RefCounted
## The match itself: players, ball, possession, actions and rules.
## Team 0 (the user) attacks +x for the whole match; even indices are team 0.

const REACH := 1.1
const TACKLE_REACH := 2.2
const CIRCLE := 9.15
const BOX_DEPTH := 16.5
const BOX_HALF_WIDTH := 20.16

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
## Lets the computer play the user's side too.
var auto_user := false
var rng := RandomNumberGenerator.new()
## "", "kickoff", "throw", "corner", "goalkick", "freekick" or "penalty".
var restart := ""
var restart_team := 0
var restart_wait := 0.0
var last_touch := 0
## Real seconds per half; shown on the clock as 45 minutes.
var half_seconds := 150.0
var clock := 0.0
var half := 1
var finished := false
## Seconds the match stands still after a goal or at half time.
var pause := 0.0
var message := ""
var message_wait := 0.0
var offside_players: Array[int] = []
var stats := {}
## True while the user holds the tackle button: the player closes down by himself.
var pressing := false
## True while the user holds the press button: a second defender goes for the ball.
var team_press := false


func _init(seed_value := 0, ours := "4-4-2", theirs := "4-4-2") -> void:
	rng.seed = seed_value
	for key in ["passes", "shots", "saves", "fouls", "yellows", "offsides", "corners", "throws"]:
		stats[key] = [0, 0]
	for slot in 11:
		for team in 2:
			var spot: Array = Formations.SHAPES[ours if team == 0 else theirs][slot]
			var p := Footballer.new(team, Vector3(spot[1] if team == 0 else -spot[1], 0, spot[2]))
			p.role = spot[0]
			p.number = slot + 1
			players.append(p)
	_give_attributes(seed_value)
	kickoff(0)


## Stand-in squads until real ones are loaded: every player differs, by role and by luck.
func _give_attributes(seed_value: int) -> void:
	var luck := RandomNumberGenerator.new()
	luck.seed = seed_value + 1000
	var strengths := {
		"GK": {"pace": 11, "acceleration": 11, "keeping": 14},
		"DF": {"tackling": 14, "pace": 13, "finishing": 9},
		"MF": {"passing": 14, "stamina": 15, "dribbling": 13},
		"FW": {"pace": 15, "acceleration": 15, "finishing": 14, "tackling": 8},
	}
	for p in players:
		p.attributes.merge(strengths[p.role], true)
		for key in p.attributes:
			p.attributes[key] = clampi(p.attributes[key] + luck.randi_range(-2, 2), 1, 20)


func attack_direction(team: int) -> int:
	return 1 if team == 0 else -1


func minute() -> int:
	return mini(int(clock / half_seconds * 45.0), 45 * half)


func user_has_ball() -> bool:
	return owner >= 0 and players[owner].team == 0


func _announce(text: String) -> void:
	message = text
	message_wait = 2.0


func _keeper_of(team: int) -> int:
	return 2 + team


func kickoff(team: int) -> void:
	for p in players:
		p.position = p.home
		p.velocity = Vector3.ZERO
		p.stunned = 0.0
		p.touch_wait = 0.0
		if p.team != team:
			var flat_home := Vector2(p.home.x, p.home.z)
			if flat_home.length() < CIRCLE + 0.5:
				flat_home = flat_home.normalized() * (CIRCLE + 0.5)
				p.position = Vector3(flat_home.x, 0, flat_home.y)
	var taker := team if not players[team].sent_off else nearest(team, Vector3.ZERO, _keeper_of(team))
	_give_restart("kickoff", team, Vector3(0, Ball.RADIUS, 0), taker, Vector3(attack_direction(team), 0, 0))


func _give_restart(kind: String, team: int, spot: Vector3, taker: int, facing: Vector3) -> void:
	restart = kind
	restart_team = team
	restart_wait = 0.0
	last_touch = team
	receiver = -1
	offside_players.clear()
	owner = taker
	var p := players[taker]
	p.facing = facing.normalized()
	p.velocity = Vector3.ZERO
	p.position = Vector3(spot.x, 0, spot.z) - p.facing * 0.8
	p.stunned = 0.0
	p.touch_wait = 0.0
	ball.position = spot
	ball.velocity = Vector3.ZERO
	if team == 0:
		controlled = taker


func _set_piece(kind: String, team: int, spot: Vector3) -> void:
	var direction := attack_direction(team)
	spot.y = Ball.RADIUS
	var goal := Vector3(Ball.HALF_LENGTH * direction, 0, 0)
	var facing := goal - spot
	var taker: int
	match kind:
		"goalkick":
			taker = _keeper_of(team)
			facing = Vector3(direction, 0, 0)
		"penalty":
			taker = team if not players[team].sent_off else nearest(team, spot, _keeper_of(team))
		_:
			taker = nearest(team, spot, _keeper_of(team))
			if kind == "throw":
				facing = Vector3(direction * 0.5, 0, -signf(spot.z))
			elif kind == "corner":
				facing = goal - Vector3(direction * 9.0, 0, 0) - spot
	if taker < 0:
		return
	_give_restart(kind, team, spot, taker, facing)
	if kind == "penalty":
		var keeper := players[_keeper_of(1 - team)]
		keeper.position = goal - Vector3(direction * 0.3, 0, 0)
		var waiting := 0
		for i in players.size():
			if i != taker and players[i] != keeper:
				players[i].position = Vector3(goal.x - direction * (BOX_DEPTH + 2.0), 0, -18.0 + waiting * 1.8)
				waiting += 1
		return
	if kind == "corner":
		# Attackers and defenders gather in front of goal.
		var placed := [0, 0]
		for i in players.size():
			var p := players[i]
			if i != taker and p.role != "GK" and not p.sent_off and (p.role != "DF") == (p.team == team):
				var n: int = placed[p.team]
				p.position = Vector3(goal.x - direction * (6.0 + 3.0 * (n % 3) + p.team), 0, -7.0 + 2.8 * n)
				placed[p.team] += 1
	var space := 3.0 if kind == "throw" else CIRCLE
	for p in players:
		if p.team != team and flat(p.position, spot) < space:
			var away := Vector3(p.position.x - spot.x, 0, p.position.z - spot.z)
			if away.length() < 0.1:
				away = Vector3(-direction, 0, 0)
			p.position = spot + away.normalized() * space
			p.position.y = 0.0


func step(delta: float, move: Vector2, sprint: bool) -> void:
	message_wait = maxf(0.0, message_wait - delta)
	if finished:
		return
	if pause > 0.0:
		pause -= delta
		return
	clock += delta
	if clock >= half_seconds * half:
		_end_half()
		return
	if restart != "":
		restart_wait += delta
	var helper := _press_helper() if team_press else -1
	for i in players.size():
		var p := players[i]
		if p.sent_off:
			continue
		var speed := 0.92 if i == owner else 1.0
		var user := i == controlled and not auto_user
		if restart != "" and i == owner:
			p.step(delta, Vector2.ZERO, false)
			if (not user and restart_wait > 1.0) or restart_wait > 6.0:
				_take_restart()
		elif i == receiver and owner < 0:
			# The receiver goes to the ball by himself, so the stick cannot drag him off the pass.
			var running_on := run_to != Vector3.INF and flat(ball.position, run_to) > 6.0
			p.step(delta, towards(p, run_to if running_on else meeting_point(p)), sprint or not user)
		elif p.lunge > 0.0:
			_lunge(i, delta)
		elif user and move.length() >= 0.15:
			p.step(delta, move, sprint, speed)
			if pressing:
				_challenge(i)
		elif user and pressing and owner >= 0 and players[owner].team != p.team:
			p.step(delta, towards(p, meeting_point(p)), true)
			_challenge(i)
		elif i == helper:
			p.step(delta, towards(p, meeting_point(p)), true)
			_challenge(i)
		elif ai_enabled and (not user or (p.role == "GK" and i != owner)):
			MatchAI.think(self, i, delta, speed)
		else:
			p.step(delta, Vector2.ZERO, false, speed)
	if restart != "":
		return
	if owner >= 0:
		_carry(delta)
		return
	var scored := ball.step(delta)
	if scored != 0:
		var team := 0 if scored > 0 else 1
		score[team] += 1
		_announce("GOAL!")
		kickoff(1 - team)
		pause = 1.5
		return
	_keeper_saves()
	if owner < 0:
		_collect()
	if owner < 0:
		_check_out()


## The closest outfield teammate to an opponent with the ball, apart from the user's player.
func _press_helper() -> int:
	if restart != "" or owner < 0 or players[owner].team == 0:
		return -1
	var best := -1
	var best_distance := INF
	for i in players.size():
		var p := players[i]
		if p.team == 0 and i != controlled and p.role != "GK" and not p.sent_off and p.stunned <= 0.0 \
				and flat(p.position, ball.position) < best_distance:
			best = i
			best_distance = flat(p.position, ball.position)
	return best


func _challenge(i: int) -> void:
	var p := players[i]
	if owner >= 0 and players[owner].team != p.team and p.touch_wait <= 0.0 and p.stunned <= 0.0 \
			and flat(p.position, ball.position) < 1.5:
		attempt_tackle(i)


func _lunge(i: int, delta: float) -> void:
	var p := players[i]
	p.lunge -= delta
	var direction := (ball.position - p.position).slide(Vector3.UP).normalized()
	p.velocity = direction * p.sprint_speed() * 1.3
	p.position += p.velocity * delta
	p.facing = direction
	if owner >= 0 and players[owner].team != p.team and flat(p.position, ball.position) < 1.8:
		p.lunge = 0.0
		p.touch_wait = 0.0
		attempt_tackle(i)


func _end_half() -> void:
	clock = half_seconds * half
	if half == 1:
		half = 2
		_announce("HALF TIME")
		kickoff(1)
		pause = 3.0
	else:
		finished = true
		_announce("FULL TIME")


func _take_restart() -> void:
	var taker := owner
	if restart == "penalty":
		shoot_from(taker, rng.randf_range(-1.0, 1.0), rng.randf_range(0.3, 0.7))
		return
	var target := best_pass(taker)
	if target < 0:
		target = nearest(players[taker].team, ball.position, taker)
	pass_to(taker, target, false)


func _carry(delta: float) -> void:
	var p := players[owner]
	var lead: float = 0.8 + 0.35 * clampf(p.velocity.length() / p.top_speed() - 0.9, 0.0, 0.4) \
		+ (20 - p.attributes.dribbling) * 0.01
	var spot: Vector3 = p.position + p.facing * lead
	spot.y = Ball.RADIUS
	ball.position = ball.position.lerp(spot, 1.0 - exp(-25.0 * delta))
	ball.velocity = p.velocity
	last_touch = p.team


func _take_ball(i: int) -> void:
	owner = i
	receiver = -1
	last_touch = players[i].team
	players[i].decision_wait = 1.2 if players[i].role == "GK" else 0.25
	offside_players.clear()
	if players[i].team == 0:
		controlled = i


func _collect() -> void:
	if ball.position.y > 1.6:
		return
	var best := -1
	var best_distance := REACH
	for i in players.size():
		var p := players[i]
		if p.sent_off or p.stunned > 0.0 or p.touch_wait > 0.0:
			continue
		var distance := flat(p.position, ball.position) - (0.7 if i == receiver else 0.0)
		if distance < best_distance:
			best = i
			best_distance = distance
	if best < 0:
		return
	if best in offside_players:
		var team := players[best].team
		stats.offsides[team] += 1
		_set_piece("freekick", 1 - team, players[best].position)
		_announce("OFFSIDE")
		return
	if best != receiver and flat(ball.velocity, Vector3.ZERO) > 19.0:
		# Too fast to control: it cannons off him.
		var p := players[best]
		ball.velocity = ball.velocity.rotated(Vector3.UP, rng.randf_range(-2.4, 2.4)) * 0.55 + Vector3.UP * 3.0
		last_touch = p.team
		p.touch_wait = 0.5
		offside_players.clear()
		return
	_take_ball(best)


func _keeper_saves() -> void:
	var speed := ball.velocity.length()
	if speed < 9.0 or ball.position.y > 2.6:
		return
	for team in 2:
		var i := _keeper_of(team)
		var p := players[i]
		var own_goal := -attack_direction(team) * Ball.HALF_LENGTH
		var distance := flat(p.position, ball.position)
		if p.sent_off or p.stunned > 0.0 or p.touch_wait > 0.0 or distance > 3.2 \
				or ball.velocity.x * own_goal <= 0.0 or absf(p.position.x - own_goal) > BOX_DEPTH:
			continue
		var chance: float = clampf(1.05 - (speed - 22.0) * 0.012 - (distance - 0.6) * 0.17
			+ (p.attributes.keeping - 12) * 0.02, 0.1, 0.95)
		if rng.randf() > chance:
			p.touch_wait = 0.8
			continue
		stats.saves[team] += 1
		if speed < 21.0 or rng.randf() < 0.3:
			_take_ball(i)
		else:
			# Pushed wide, often behind for a corner.
			var side := 1.0 if ball.position.z >= p.position.z else -1.0
			ball.velocity = Vector3(ball.velocity.x * rng.randf_range(0.05, 0.3), 4.0, side * 18.0)
			last_touch = team
			p.touch_wait = 0.6
		return


func _check_out() -> void:
	var at := ball.position
	var other := 1 - last_touch
	var z_side := signf(at.z) if at.z != 0.0 else 1.0
	if absf(at.z) > Ball.HALF_WIDTH:
		stats.throws[other] += 1
		_set_piece("throw", other, Vector3(clampf(at.x, -51.0, 51.0), 0, z_side * Ball.HALF_WIDTH))
		_announce("THROW-IN")
	elif absf(at.x) > Ball.HALF_LENGTH:
		var side := signf(at.x)
		var defender := 0 if side < 0.0 else 1
		if last_touch == defender:
			stats.corners[1 - defender] += 1
			_set_piece("corner", 1 - defender,
				Vector3(side * (Ball.HALF_LENGTH - 0.3), 0, z_side * (Ball.HALF_WIDTH - 0.3)))
			_announce("CORNER")
		else:
			_set_piece("goalkick", defender, Vector3(side * (Ball.HALF_LENGTH - 5.5), 0, z_side * 6.0))
			_announce("GOAL KICK")


func flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func towards(p: Footballer, target: Vector3) -> Vector2:
	var offset := Vector2(target.x - p.position.x, target.z - p.position.z)
	return offset.limit_length(1.0) if offset.length() > 0.3 else Vector2.ZERO


## Where a runner can cut off the loose ball, looking a little ahead.
func meeting_point(p: Footballer) -> Vector3:
	var ahead := clampf(flat(p.position, ball.position) / 25.0, 0.0, 0.8)
	return ball.position + ball.velocity * ahead


func nearest(team: int, to: Vector3, excluding := -1) -> int:
	var best := -1
	var best_distance := INF
	for i in players.size():
		var p := players[i]
		if p.team != team or i == excluding or p.sent_off or p.stunned > 0.0:
			continue
		var distance := flat(p.position, to)
		if distance < best_distance:
			best = i
			best_distance = distance
	return best


## Depth of the second-last opponent, measured in the attacking side's direction.
func offside_line(attacking_team: int) -> float:
	var direction := attack_direction(attacking_team)
	var depths: Array[float] = []
	for p in players:
		if p.team != attacking_team and not p.sent_off:
			depths.append(p.position.x * direction)
	depths.sort()
	return maxf(depths[-2], 0.0) if depths.size() > 1 else 0.0


func _lane_blocked(from: Footballer, to: Vector3) -> bool:
	var offset := to - from.position
	for rival in players:
		if rival.team != from.team and not rival.sent_off:
			var along := clampf((rival.position - from.position).dot(offset) / offset.length_squared(), 0.0, 1.0)
			if along > 0.1 and along < 0.9 and flat(from.position + offset * along, rival.position) < 1.5:
				return true
	return false


## The most useful teammate to pass to, or -1 when holding the ball is better.
func best_pass(i: int, needed := 0.0) -> int:
	var p := players[i]
	var direction := attack_direction(p.team)
	var line := maxf(offside_line(p.team), ball.position.x * direction)
	var best := -1
	var best_value := needed if restart == "" and p.role != "GK" else -INF
	for j in players.size():
		var q := players[j]
		if j == i or q.team != p.team or q.sent_off or q.role == "GK":
			continue
		var offset := q.position - p.position
		var length := offset.length()
		if length < 4.0:
			continue
		var marker := nearest(1 - p.team, q.position)
		var space := 10.0 if marker < 0 else minf(flat(players[marker].position, q.position), 10.0)
		var value := offset.x * direction / 10.0 + space / 7.0 - maxf(0.0, length - 25.0) / 8.0
		if _lane_blocked(p, q.position):
			value -= 1.5
		if restart != "throw" and restart != "corner" and q.position.x * direction > line:
			value -= 4.0
		if value > best_value:
			best = j
			best_value = value
	return best


func _kick(velocity: Vector3) -> void:
	if owner < 0:
		return
	var p := players[owner]
	var exempt := restart == "throw" or restart == "corner" or restart == "goalkick"
	offside_players.clear()
	if not exempt:
		var direction := attack_direction(p.team)
		var line := maxf(offside_line(p.team), ball.position.x * direction)
		for j in players.size():
			if j != owner and players[j].team == p.team and players[j].position.x * direction > line + 0.1:
				offside_players.append(j)
	p.touch_wait = 0.4
	last_touch = p.team
	ball.velocity = velocity
	owner = -1
	restart = ""


func pass_to(from_index: int, to_index: int, through: bool) -> void:
	if owner != from_index or to_index < 0:
		return
	var from := players[from_index]
	var mate := players[to_index]
	var target := mate.position
	var speed := 20.0
	for attempt in 2:
		var distance := flat(target, ball.position)
		# Fast enough to arrive at about 14 metres a second after rolling friction.
		speed = clampf(14.0 + Ball.ROLL_DRAG * distance, 18.0, 40.0)
		var time := -log(1.0 - minf(Ball.ROLL_DRAG * distance / speed, 0.9)) / Ball.ROLL_DRAG
		target = mate.position + mate.velocity * time * 0.8
	if through:
		target.x = clampf(target.x + 9.0 * attack_direction(from.team), -Ball.HALF_LENGTH + 2.0, Ball.HALF_LENGTH - 2.0)
		speed = clampf(12.0 + Ball.ROLL_DRAG * flat(target, ball.position), 18.0, 40.0)
	var line := target - ball.position
	line.y = 0.0
	var error: float = (20 - from.attributes.passing) * 0.0015
	var marker := nearest(1 - from.team, from.position)
	if restart == "" and marker >= 0 and flat(players[marker].position, from.position) < 2.5:
		error += 0.03
	var lift := Vector3.UP * (6.0 if restart == "corner" or restart == "goalkick" else 0.0)
	stats.passes[from.team] += 1
	_kick(line.normalized().rotated(Vector3.UP, rng.randf_range(-error, error)) * speed + lift)
	receiver = to_index
	if from.team == 0:
		controlled = to_index
	run_to = target if through else Vector3.INF


## A hurried long ball upfield, which may well go out of play.
func clear_ball(i: int) -> void:
	if owner != i:
		return
	var direction := Vector3(attack_direction(players[i].team), 0, 0)
	var p := players[i]
	if p.position.x * direction.x < -38.0 and absf(p.position.z) > 6.0:
		# Cornered by his own goal line: safety first, behind for a corner.
		_kick((-direction + Vector3(0, 0, signf(p.position.z))).normalized() * 24.0 + Vector3.UP * 4.0)
		return
	_kick(direction.rotated(Vector3.UP, rng.randf_range(-1.1, 1.1)) * rng.randf_range(22.0, 30.0) + Vector3.UP * 7.0)


## The user's pass: the teammate closest to where the stick points.
func pass_ball(aim: Vector2, through: bool) -> void:
	if not user_has_ball():
		return
	var from := players[owner]
	var direction := Vector3(aim.x, 0, aim.y).normalized() if aim.length() > 0.15 else from.facing
	var best := -1
	var best_value := -INF
	for i in players.size():
		if i == owner or players[i].team != from.team or players[i].sent_off:
			continue
		var offset := players[i].position - from.position
		var value := direction.dot(offset.normalized()) * 3.0 - offset.length() / 40.0
		if _lane_blocked(from, players[i].position):
			value -= 1.0
		if value > best_value:
			best = i
			best_value = value
	pass_to(owner, best, through)


## side runs from -1 to 1 across the goal mouth; power from 0 (tap) to 1 (held).
func shoot_from(i: int, side: float, power: float) -> void:
	if owner != i:
		return
	var from := players[i]
	var goal_x := (Ball.HALF_LENGTH + 1.0) * attack_direction(from.team)
	var target := Vector3(goal_x, 0, clampf(side, -1.15, 1.15) * Ball.GOAL_HALF * 0.85)
	var line := target - ball.position
	line.y = 0.0
	var error: float = (20 - from.attributes.finishing) * 0.01 * (1.0 + power * 0.6)
	var marker := nearest(1 - from.team, from.position)
	if marker >= 0 and flat(players[marker].position, from.position) < 2.5:
		error += 0.08
	var direction := line.normalized().rotated(Vector3.UP, rng.randf_range(-error, error))
	stats.shots[from.team] += 1
	_kick(direction * (20.0 + 14.0 * power) + Vector3.UP * (1.0 + 4.0 * power))
	receiver = -1


func shoot(aim: Vector2, power: float) -> void:
	if user_has_ball():
		shoot_from(owner, aim.y, power)


## The user's tackle: lunge at the ball from a few metres out.
func tackle() -> void:
	var p := players[controlled]
	if p.stunned > 0.0 or restart != "" or owner < 0 or players[owner].team == p.team:
		return
	var distance := flat(p.position, ball.position)
	if distance < TACKLE_REACH:
		p.facing = (ball.position - p.position).slide(Vector3.UP).normalized()
		attempt_tackle(controlled)
	elif distance < 5.0:
		p.lunge = 0.3


## A move from swiping the sprint button, in pitch directions.
func skill(swipe: Vector2) -> void:
	if not user_has_ball() or restart != "" or swipe.length() < 0.1:
		return
	var p := players[owner]
	if p.skill_wait > 0.0:
		return
	var forward := Vector2(p.facing.x, p.facing.z).normalized()
	var along := forward.dot(swipe.normalized())
	p.skill_wait = 0.9
	if along > 0.7:
		var index := owner
		_announce("KNOCK ON")
		_kick(p.facing * (p.sprint_speed() + 7.0))
		p.touch_wait = 0.2
		receiver = index
		run_to = Vector3.INF
	elif along < -0.7:
		_announce("DRAG BACK")
		p.facing = -p.facing
		p.velocity = p.facing * 7.0
		p.burst = 0.25
	else:
		_announce("STEP OVER")
		var side := Vector2(-forward.y, forward.x) * signf(forward.cross(swipe))
		p.velocity = Vector3(side.x, 0, side.y) * p.top_speed() * 1.3
		p.facing = (p.facing + Vector3(side.x, 0, side.y)).normalized()
		p.burst = 0.25
	var marker := nearest(1 - p.team, p.position)
	if marker >= 0 and flat(players[marker].position, p.position) < 3.0 \
			and rng.randf() < 0.4 + (p.attributes.dribbling - 12) * 0.04:
		players[marker].stunned = 0.8


func attempt_tackle(i: int) -> void:
	if owner < 0 or restart != "":
		return
	var tackler := players[i]
	var holder_index := owner
	var holder := players[owner]
	var base := 0.65 if i == controlled and not auto_user else 0.5
	var chance := clampf(base + (tackler.attributes.tackling - holder.attributes.dribbling) * 0.03, 0.15, 0.9)
	tackler.touch_wait = 0.9
	if rng.randf() < chance:
		holder.stunned = 0.6
		_take_ball(i)
		tackler.touch_wait = 0.0
		# Often the ball is only knocked loose.
		if rng.randf() < 0.35:
			_kick(Vector3.RIGHT.rotated(Vector3.UP, rng.randf_range(-PI, PI)) * rng.randf_range(9.0, 18.0))
			offside_players.clear()
		return
	var behind := holder.facing.dot(tackler.position - holder.position) < 0.0
	if rng.randf() < (0.2 if behind else 0.07):
		foul(i, holder_index, behind)
	else:
		tackler.stunned = 0.35


func foul(by: int, on: int, behind: bool) -> void:
	var fouler := players[by]
	var victim := players[on]
	stats.fouls[fouler.team] += 1
	var spot := victim.position
	var own_goal := -attack_direction(fouler.team) * Ball.HALF_LENGTH
	if absf(spot.x - own_goal) < BOX_DEPTH and absf(spot.z) < BOX_HALF_WIDTH:
		_set_piece("penalty", victim.team, Vector3(own_goal + attack_direction(fouler.team) * 11.0, 0, 0))
		_announce("PENALTY!")
	else:
		_set_piece("freekick", victim.team, spot)
		_announce("FOUL")
	var roll := rng.randf()
	if roll < 0.01:
		fouler.yellows = 1
		book(by)
	elif roll < (0.3 if behind else 0.12):
		book(by)


func book(i: int) -> void:
	var p := players[i]
	p.yellows += 1
	stats.yellows[p.team] += 1
	if p.yellows < 2:
		_announce("YELLOW CARD")
		return
	p.sent_off = true
	_announce("RED CARD")
	if controlled == i:
		switch_player()


func switch_player() -> void:
	var next := nearest(0, ball.position, controlled)
	if next >= 0:
		controlled = next
