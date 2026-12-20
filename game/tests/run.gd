extends SceneTree
## Headless tests: godot --headless --path game --script res://tests/run.gd

var failures := 0
var checks := 0
const DT := 1.0 / 60.0


func _initialize() -> void:
	for method in get_method_list():
		if method.name.begins_with("test_"):
			call(method.name)
	print("%d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func check(condition: bool, what: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL: " + what)


func _run(m: MatchState, seconds: float, move := Vector2.ZERO, sprint := false) -> void:
	for i in int(seconds / DT):
		m.step(DT, move, sprint)


## A match with everyone parked far away except the players a test places.
func _empty_match() -> MatchState:
	var m := MatchState.new(1)
	m.ai_enabled = false
	for i in m.players.size():
		m.players[i].position = Vector3(-50.0 + i * 0.1, 0, 33)
	m.ball.position = Vector3(0, Ball.RADIUS, 0)
	m.owner = -1
	return m


func _give(m: MatchState, i: int, at: Vector3) -> void:
	m.players[i].position = at
	m.ball.position = at + m.players[i].facing * 0.9 + Vector3.UP * Ball.RADIUS
	m.owner = i
	if m.players[i].team == 0:
		m.controlled = i
	m.step(DT, Vector2.ZERO, false)


func test_ball_falls_bounces_and_stops() -> void:
	var b := Ball.new()
	b.position = Vector3(0, 5, 0)
	b.velocity = Vector3(4, 0, 0)
	for i in 900:
		b.step(DT)
	check(is_equal_approx(b.position.y, Ball.RADIUS), "ball rests on the grass")
	check(b.velocity.length() < 0.2, "ball stops rolling")


func test_ball_goal_and_wall() -> void:
	var b := Ball.new()
	b.position = Vector3(51, Ball.RADIUS, 0)
	b.velocity = Vector3(30, 0, 0)
	var scored := 0
	for i in 30:
		scored += b.step(DT)
	check(scored == 1, "ball crossing between the right posts scores once")
	b = Ball.new()
	b.position = Vector3(51, Ball.RADIUS, 10)
	b.velocity = Vector3(30, 0, 0)
	for i in 30:
		check(b.step(DT) == 0, "wide of the posts is no goal")
	check(b.position.x <= Ball.HALF_LENGTH, "wide ball stays in")


func test_player_accelerates_to_top_speed_from_attributes() -> void:
	var slow := Footballer.new(0, Vector3.ZERO, {"pace": 8, "acceleration": 8})
	var fast := Footballer.new(0, Vector3.ZERO, {"pace": 18, "acceleration": 18})
	slow.step(DT, Vector2.RIGHT, false)
	check(slow.velocity.length() < slow.top_speed(), "does not reach top speed instantly")
	for i in 120:
		slow.step(DT, Vector2.RIGHT, false)
		fast.step(DT, Vector2.RIGHT, false)
	check(fast.position.x > slow.position.x + 3.0, "pace matters")


func test_sprint_uses_stamina() -> void:
	var p := Footballer.new(0, Vector3.ZERO)
	for i in 120:
		p.step(DT, Vector2.RIGHT, true)
	check(p.velocity.length() > p.top_speed() * 1.15, "sprinting is faster")
	check(p.stamina < 0.9, "sprinting tires")
	for i in 1800:
		p.step(DT, Vector2.LEFT if i % 120 < 60 else Vector2.RIGHT, true)
	check(p.stamina <= 0.05, "stamina runs out")
	for i in 120:
		p.step(DT, Vector2.UP, true)
	check(p.velocity.length() < p.top_speed() * 1.1, "no sprint when exhausted")


func test_dribbling_keeps_ball_close() -> void:
	var m := _empty_match()
	_give(m, 0, Vector3(-10, 0, 0))
	_run(m, 1.5, Vector2.RIGHT)
	var gap: float = Vector2(m.ball.position.x - m.players[0].position.x, m.ball.position.z - m.players[0].position.z).length()
	check(m.owner == 0 and gap < 1.3, "ball stays at the feet")


func test_loose_ball_is_collected() -> void:
	var m := _empty_match()
	m.players[0].position = Vector3(0.5, 0, 0)
	m.step(DT, Vector2.ZERO, false)
	check(m.owner == 0, "nearby player collects a loose ball")


func test_pass_reaches_teammate_and_switches() -> void:
	var m := _empty_match()
	m.players[2].position = Vector3(20, 0, 0)
	_give(m, 0, Vector3(0, 0, 0))
	m.pass_ball(Vector2.RIGHT, false)
	check(m.owner == -1 and m.controlled == 2, "control moves to the receiver")
	_run(m, 2.0)
	check(m.owner == 2, "the pass arrives")


func test_through_ball_goes_ahead_of_receiver() -> void:
	var m := _empty_match()
	m.players[2].position = Vector3(10, 0, 0)
	_give(m, 0, Vector3(-5, 0, 0))
	m.pass_ball(Vector2.RIGHT, true)
	var furthest := 0.0
	for i in 40:
		m.step(DT, Vector2.ZERO, false)
		furthest = maxf(furthest, m.ball.position.x)
	check(furthest > 11.0 or m.players[2].position.x > 11.0, "receiver runs onto a ball played ahead")
	_run(m, 2.0)
	check(m.owner == 2, "receiver collects it")


func test_shot_power_and_goal() -> void:
	var weak := _empty_match()
	_give(weak, 0, Vector3(30, 0, 0))
	weak.shoot(Vector2.ZERO, 0.0)
	var strong := _empty_match()
	_give(strong, 0, Vector3(30, 0, 0))
	strong.shoot(Vector2.ZERO, 1.0)
	check(strong.ball.velocity.length() > weak.ball.velocity.length() + 8.0, "holding adds power")
	_run(strong, 2.0)
	check(strong.score[0] == 1, "a central shot from 22 m scores with no keeper")


func test_tackle_can_win_or_miss() -> void:
	var wins := 0
	for seed_value in 40:
		var m := MatchState.new(seed_value)
		m.ai_enabled = false
		for p in m.players:
			p.position = Vector3(-50, 0, 33)
		_give(m, 1, Vector3(0, 0, 0))
		m.controlled = 0
		m.players[0].position = Vector3(-1.5, 0, 0)
		m.tackle()
		if m.owner == 0:
			wins += 1
	check(wins > 8 and wins < 32, "tackles sometimes work, sometimes not: %d of 40" % wins)


func test_switch_picks_closest_teammate() -> void:
	var m := _empty_match()
	m.controlled = 0
	m.players[4].position = Vector3(2, 0, 2)
	m.switch_player()
	check(m.controlled == 4, "switches to the teammate nearest the ball")


func test_opponents_take_an_unguarded_ball_and_attack() -> void:
	var m := MatchState.new(3)
	m.ball.position = Vector3(10, Ball.RADIUS, 0)
	m.owner = -1
	for p in m.players:
		if p.team == 0:
			p.position = Vector3(50, 0, 33)
			p.stunned = 100.0
	_run(m, 12.0)
	check(m.score[1] >= 1, "opponents win the ball, run at goal and score")


func test_teammates_win_the_ball_back() -> void:
	var won := 0
	for seed_value in 20:
		var m := MatchState.new(seed_value)
		m.players[1].position = Vector3(0, 0, 0)
		m.ball.position = Vector3(-0.9, Ball.RADIUS, 0)
		m.owner = 1
		for i in 360:
			m.step(DT, Vector2.ZERO, false)
			if m.owner >= 0 and m.players[m.owner].team == 0:
				won += 1
				break
	check(won >= 10, "defenders stop an attack often enough: %d of 20" % won)


func test_goal_resets_to_kickoff() -> void:
	var m := _empty_match()
	_give(m, 0, Vector3(40, 0, 0))
	m.shoot(Vector2.ZERO, 0.5)
	_run(m, 2.0)
	check(m.score[0] == 1 and absf(m.players[0].position.x) <= 50.0 and absf(m.ball.position.x) < 1.0, "kickoff after a goal")
