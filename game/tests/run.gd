extends SceneTree
## Headless tests: godot --headless --path game --script res://tests/run.gd

var failures := 0
var checks := 0
const DT := 1.0 / 60.0


func _initialize() -> void:
	# Wait for the first frame, so nodes added by tests are really in the tree.
	process_frame.connect(_run_all, CONNECT_ONE_SHOT)


func _run_all() -> void:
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
	m.restart = ""
	for i in m.players.size():
		# Each side waits in the far corner it attacks away from, so passes are onside.
		m.players[i].position = Vector3((-50.0 if i % 2 == 0 else 50.0) + i * 0.05, 0, 33)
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
	check(b.position.x > Ball.HALF_LENGTH, "wide ball leaves the pitch")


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
		m.restart = ""
		for p in m.players:
			p.position = Vector3(-50, 0, 33)
		_give(m, 1, Vector3(0, 0, 0))
		m.controlled = 0
		m.players[0].position = Vector3(-1.5, 0, 0)
		m.tackle()
		if m.players[1].stunned > 0.0:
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
	m.restart = ""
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
		m.restart = ""
		m.players[1].position = Vector3(0, 0, 0)
		m.ball.position = Vector3(-0.9, Ball.RADIUS, 0)
		m.owner = 1
		for i in 360:
			m.step(DT, Vector2.ZERO, false)
			if m.owner >= 0 and m.players[m.owner].team == 0:
				won += 1
				break
	check(won >= 10, "defenders stop an attack often enough: %d of 20" % won)


func test_sprint_is_clearly_faster_and_differs_by_player() -> void:
	var slow := Footballer.new(0, Vector3.ZERO, {"pace": 8})
	var fast := Footballer.new(0, Vector3.ZERO, {"pace": 18})
	check(fast.sprint_speed() > fast.top_speed() * 1.25, "sprinting is obvious")
	check(fast.sprint_speed() < 10.5, "but not frantic")
	check(fast.sprint_speed() > slow.sprint_speed() + 2.0, "quick players are clearly quicker")
	var m := MatchState.new(4)
	var paces := {}
	for p in m.players:
		paces[p.attributes.pace] = true
	check(paces.size() >= 4, "players differ")


func test_passes_arrive_quickly_and_accurately() -> void:
	var arrived := 0
	var slowest := 0.0
	for seed_value in 60:
		var m := _empty_match()
		m.rng.seed = seed_value
		var distance := 8.0 + seed_value % 6 * 5.0
		m.players[4].position = Vector3(distance - 15.0, 0, seed_value % 5 * 4.0 - 8.0)
		_give(m, 0, Vector3(-15, 0, 0))
		m.pass_to(0, 4, false)
		for i in 150:
			m.step(DT, Vector2.ZERO, false)
			if m.owner == 4:
				arrived += 1
				slowest = maxf(slowest, i * DT)
				break
	check(arrived >= 58, "unopposed passes arrive: %d of 60" % arrived)
	check(slowest < 1.5, "and quickly: %.2f s at worst" % slowest)


func test_stick_does_not_drag_the_receiver_off_the_pass() -> void:
	var m := _empty_match()
	m.players[4].position = Vector3(15, 0, 0)
	_give(m, 0, Vector3(0, 0, 0))
	m.pass_ball(Vector2.RIGHT, false)
	_run(m, 1.5, Vector2.UP)
	check(m.owner == 4, "receiver collects although the stick points elsewhere")


func test_tackle_lunges_from_a_few_metres() -> void:
	var won := 0
	for seed_value in 30:
		var m := _empty_match()
		m.rng.seed = seed_value
		m.players[0].attributes.tackling = 12
		m.players[1].attributes.dribbling = 12
		m.players[0].build = 1
		m.players[1].build = 1
		_give(m, 1, Vector3(0, 0, 0))
		m.controlled = 0
		m.players[0].position = Vector3(-4.0, 0, 0)
		m.tackle()
		_run(m, 0.5)
		if m.owner != 1:
			won += 1
	check(won >= 15, "the lunge takes the ball off the carrier often: %d of 30" % won)


func test_holding_tackle_closes_down() -> void:
	var m := _empty_match()
	_give(m, 1, Vector3(8, 0, 0))
	m.controlled = 0
	m.players[0].position = Vector3(0, 0, 0)
	m.pressing = true
	_run(m, 2.5)
	check(m.owner != 1, "the pressing player reaches the carrier and challenges")


func test_press_button_brings_a_second_defender() -> void:
	var m := _empty_match()
	_give(m, 1, Vector3(0, 0, 0))
	m.controlled = 0
	m.players[4].position = Vector3(-8, 0, 0)
	_run(m, 1.0)
	check(absf(m.players[4].position.x + 8.0) < 0.1, "stays put without the button")
	m.team_press = true
	_run(m, 1.5)
	check(m.owner != 1 or m.flat(m.players[4].position, m.ball.position) < 2.0, "helper closes the carrier down")


func test_momentum_and_first_touch() -> void:
	var p := Footballer.new(0, Vector3.ZERO)
	for i in 120:
		p.step(DT, Vector2.RIGHT, true)
	var frames := 0
	while p.velocity.x > -5.0 and frames < 200:
		p.step(DT, Vector2.LEFT, true)
		frames += 1
	check(frames * DT > 0.4, "turning round at full speed takes time: %.2f s" % (frames * DT))
	var m := _empty_match()
	m.players[4].position = Vector3(20, 0, 0)
	_give(m, 0, Vector3(0, 0, 0))
	m.pass_ball(Vector2.RIGHT, false)
	for i in 120:
		m.step(DT, Vector2.ZERO, false)
		if m.owner == 4:
			break
	check(m.owner == 4 and m.players[4].settle > 0.0, "a firm pass needs a first touch")


func test_lob_goes_over_a_defender() -> void:
	var m := _empty_match()
	m.players[4].position = Vector3(22, 0, 0)
	_give(m, 0, Vector3(0, 0, 0))
	m.players[1].position = Vector3(10, 0, 0)
	m.players[3].position = Vector3(50, 0, 0)
	m.lob(Vector2.RIGHT)
	_run(m, 2.0)
	check(m.owner == 4, "the lob reaches the teammate past the defender: owner %d" % m.owner)


func test_finesse_curves_into_the_goal() -> void:
	var goals := 0
	var bent := false
	for seed_value in 20:
		var m := _empty_match()
		m.rng.seed = seed_value
		_give(m, 0, Vector3(34, 0, 8))
		m.finesse(Vector2.ZERO, 0.5)
		bent = m.ball.curve.z > 0.0
		_run(m, 1.5)
		goals += m.score[0]
	check(bent, "spin pulls the ball back towards the far post")
	check(goals >= 15, "with no keeper a finesse shot goes in: %d of 20" % goals)


func test_slide_tackle() -> void:
	var won := 0
	var fouls := 0
	for seed_value in 30:
		var m := _empty_match()
		m.rng.seed = seed_value
		_give(m, 1, Vector3(0, 0, 0))
		m.controlled = 0
		m.players[0].position = Vector3(-4, 0, 0)
		m.slide(Vector2.RIGHT)
		check(m.players[0].slide > 0.0, "sliding")
		_run(m, 0.6)
		won += 1 if m.restart == "" and m.owner != 1 else 0
		fouls += m.stats.fouls[0]
	check(won >= 12, "slides from in front often win the ball: %d of 30" % won)
	check(fouls > 0, "and sometimes foul")


func test_difficulty_changes_the_opponents() -> void:
	var easy := MatchState.new(7, "4-4-2", "4-4-2", 0)
	var hard := MatchState.new(7, "4-4-2", "4-4-2", 2)
	check(hard.players[1].attributes.pace > easy.players[1].attributes.pace, "better opponents")
	check(hard.players[0].attributes.pace == easy.players[0].attributes.pace, "our team unchanged")


func test_buttons_can_be_moved_and_are_remembered() -> void:
	var path := "user://test_moved.cfg"
	DirAccess.remove_absolute(path)
	var c := Controls.new()
	c.config_path = path
	root.add_child(c)
	var before := c._center(c._buttons["action"])
	c.editing = true
	_touch(c, 0, before, true)
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	drag.position = before + Vector2(-200, -100)
	c._input(drag)
	_touch(c, 0, drag.position, false)
	c.resize_selected(1.2)
	c.save_layout()
	var again := Controls.new()
	again.config_path = path
	root.add_child(again)
	check(again._center(again._buttons["action"]).distance_to(before + Vector2(-200, -100)) < 1.0, "position saved")
	check(again._buttons["action"].size.x > 160.0, "size saved")
	again.reset_layout()
	check(again._center(again._buttons["action"]).distance_to(before) < 1.0, "reset")
	c.queue_free()
	again.queue_free()


func test_switching_picks_a_useful_defender() -> void:
	var m := _empty_match()
	_give(m, 1, Vector3(0, 0, 0))
	m.controlled = 0
	m.players[4].position = Vector3(3, 0, 0)    # nearer, but already beaten
	m.players[6].position = Vector3(-7, 0, 0)   # goal side
	m.players[8].position = Vector3(-12, 0, 14)
	m.switch_player()
	check(m.controlled == 6, "the goal-side defender, not the beaten one: %d" % m.controlled)
	m.controlled = 0
	m.switch_player(Vector2.DOWN)
	check(m.controlled == 8, "the stick chooses a direction: %d" % m.controlled)


func test_control_follows_their_passes() -> void:
	var m := _empty_match()
	m.players[3].position = Vector3(20, 0, 20)
	m.players[5].position = Vector3(-20, 0, -15)
	m.players[6].position = Vector3(-26, 0, -15)
	_give(m, 1, Vector3(0, 0, 0))
	m.controlled = 0
	m.players[0].position = Vector3(1, 0, 3)
	m.pass_to(1, 5, false)
	check(m.controlled == 6, "switches to the defender behind the receiver: %d" % m.controlled)


func test_idle_defender_still_holds_his_ground() -> void:
	var m := MatchState.new(2)
	m.restart = ""
	_give(m, 1, Vector3(0, 0, 0))
	m.controlled = 0
	m.players[0].position = Vector3(-15, 0, 4)
	var start := m.flat(m.players[0].position, m.ball.position)
	_run(m, 1.0)
	check(m.owner < 0 or m.players[m.owner].team == 0 or m.flat(m.players[0].position, m.ball.position) < start,
		"moves to get goal side without the stick")


func test_attackers_make_runs_and_offer_passes() -> void:
	var options := 0
	var deep := 0
	for seed_value in 10:
		var m := MatchState.new(seed_value)
		m.restart = ""
		m.auto_user = true
		_give(m, 4, Vector3(0, 0, 0))
		for i in range(1, 22, 2):
			m.players[i].stunned = 100.0
		for i in 150:
			# Hold the carrier in the middle while the others move around him.
			m.players[4].decision_wait = 10.0
			m.players[4].position = Vector3.ZERO
			m.players[4].velocity = Vector3.ZERO
			m.step(DT, Vector2.ZERO, false)
			if m.owner != 4:
				break
		for i in range(0, 22, 2):
			var p := m.players[i]
			if i != 4 and p.role != "GK":
				options += 1 if p.position.distance_to(m.players[4].position) < 18.0 else 0
				deep += 1 if p.position.x > 8.0 else 0
	check(options >= 25, "teammates come to support: %d" % options)
	check(deep >= 15, "and others run forward: %d" % deep)


func test_hard_shots() -> void:
	var m := _empty_match()
	_give(m, 0, Vector3(20, 0, 0))
	m.shoot(Vector2.ZERO, 1.0)
	check(m.ball.velocity.length() > 42.0, "full power is a rocket")
	_give(m, 0, Vector3(20, 0, 0))
	m.shoot(Vector2.ZERO, 0.0)
	check(m.ball.velocity.length() > 26.0, "even a tap has bite")


func _penalty(seed_value: int) -> MatchState:
	var m := _empty_match()
	m.rng.seed = seed_value
	m.players[0].position = Vector3(45, 0, 0)
	m.foul(1, 0, false)
	return m


func test_penalties() -> void:
	var m := _penalty(1)
	m.ai_enabled = true
	var others: Array[Vector3] = []
	for p in m.players:
		others.append(p.position)
	_run(m, 3.0, Vector2.DOWN)
	var moved := 0
	for i in 22:
		moved += 1 if m.players[i].position.distance_to(others[i]) > 0.1 else 0
	check(m.restart == "penalty" and moved == 0, "everyone waits for the kick: %d moved" % moved)
	check(m.penalty_aim > 0.9, "the stick aims")
	var goals := 0
	for seed_value in 60:
		m = _penalty(seed_value)
		_run(m, 0.2, Vector2(0, 1 if seed_value % 2 == 0 else -1))
		m.shoot(Vector2.ZERO, 0.6)
		_run(m, 1.2)
		goals += m.score[0]
	check(goals >= 36 and goals <= 56, "most penalties score, some are saved: %d of 60" % goals)
	m = _penalty(3)
	m.shoot(Vector2.ZERO, 1.0)
	_run(m, 1.2)
	check(m.score[0] == 0, "full power goes over")


func test_chosen_skill_moves_and_stars() -> void:
	var m := _empty_match()
	_give(m, 0, Vector3(0, 0, 0))
	m.players[0].skill_stars = 4
	m.preferred["forward"] = "rainbow"
	m.skill(Vector2.RIGHT)
	check(m.message == "RAINBOW FLICK" and m.ball.velocity.y > 5.0, "the chosen move")
	m = _empty_match()
	_give(m, 0, Vector3(0, 0, 0))
	m.players[0].skill_stars = 1
	m.preferred["forward"] = "rainbow"
	m.skill(Vector2.RIGHT)
	check(m.message == "KNOCK ON", "not enough stars falls back to the basic move")
	for move in SkillMoves.MOVES:
		m = _empty_match()
		_give(m, 0, Vector3(0, 0, 0))
		m.players[0].skill_stars = 4
		m.preferred["right"] = move
		m.skill(Vector2.DOWN)
		_run(m, 2.5, Vector2(0.01, 0))
		check(m.players[0].position.length() < 30.0 and m.players[0].skill_wait == 0.0, "%s runs" % move)


func test_body_types() -> void:
	var m := MatchState.new(11)
	var builds := {}
	var styles := {}
	for p in m.players:
		builds[p.build] = true
		styles[p.style] = true
	check(builds.size() == 3 and styles.size() == 3, "different bodies")
	var quick := Footballer.new(0, Vector3.ZERO)
	var long := Footballer.new(0, Vector3.ZERO)
	quick.style = "Explosive"
	long.style = "Lengthy"
	for i in 15:
		quick.step(DT, Vector2.RIGHT, true)
		long.step(DT, Vector2.RIGHT, true)
	check(quick.position.x > long.position.x, "explosive players get away first")
	check(long.sprint_speed() > quick.sprint_speed(), "lengthy players are faster flat out")


func test_skill_moves() -> void:
	var m := _empty_match()
	_give(m, 0, Vector3(0, 0, 0))
	m.skill(Vector2.DOWN)
	check(m.players[0].burst > 0.0, "step over bursts sideways")
	_run(m, 0.3)
	check(m.players[0].position.z > 1.0 and m.owner == 0, "moved with the ball: %s" % m.players[0].position)
	_run(m, 1.0)
	m.players[0].facing = Vector3.RIGHT
	m.skill(Vector2.LEFT)
	check(m.players[0].facing.x < -0.9, "drag back turns him round")
	_run(m, 1.2)
	m.players[0].facing = Vector3.RIGHT
	m.skill(Vector2.RIGHT)
	check(m.owner == -1 and m.ball.velocity.x > 12.0, "knock on pushes it ahead")
	_run(m, 3.0, Vector2.RIGHT, true)
	check(m.owner == 0, "and he runs onto it")


func _touch(c: Controls, finger: int, at: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = finger
	event.position = at
	event.pressed = pressed
	c._input(event)


func test_two_fingers_move_sprint_and_swipe() -> void:
	var c := Controls.new()
	c.config_path = "user://test_layout.cfg"
	DirAccess.remove_absolute(c.config_path)
	root.add_child(c)
	var stick := c._center(c._stick_base)
	var button := c._center(c._buttons["sprint"])
	var swipes: Array[Vector2] = []
	c.skill_swiped.connect(func(d: Vector2): swipes.append(d))
	_touch(c, 0, stick + Vector2(100, 0), true)
	_touch(c, 1, button, true)
	c._process(DT)
	check(c.move.x > 0.8 and c.sprint, "stick and sprint together")
	var drag := InputEventScreenDrag.new()
	drag.index = 1
	drag.position = button + Vector2(0, -90)
	c._input(drag)
	c._process(DT)
	check(swipes.size() == 1 and swipes[0].y < -0.9 and c.sprint, "swipe up on sprint is a skill, still sprinting")
	_touch(c, 1, button, false)
	c._process(DT)
	check(not c.sprint, "released")
	var tackles: Array[int] = []
	c.tackle_pressed.connect(func(): tackles.append(1))
	c.set_attacking(false)
	_touch(c, 2, c._center(c._buttons["action"]), true)
	c._process(DT)
	check(tackles.size() == 1 and c.pressing, "tackle fires on touch and holding presses")
	_touch(c, 2, c._center(c._buttons["action"]), false)
	_touch(c, 3, c._center(c._buttons["through"]), true)
	c._process(DT)
	check(c.team_press and not c.pressing, "green holds the second presser when defending")
	check(c._labels["through"].text == "PRESS" and c._labels["pass"].text == "SWITCH", "defending labels")
	check(c._buttons["sprint"].size.x > c._buttons["action"].size.x, "sprint is the big button")
	c.queue_free()


func test_goal_resets_to_kickoff() -> void:
	var m := _empty_match()
	_give(m, 0, Vector3(40, 0, 0))
	m.shoot(Vector2.ZERO, 0.5)
	for i in 120:
		m.step(DT, Vector2.ZERO, false)
		if m.score[0] == 1:
			break
	check(m.score[0] == 1 and m.restart == "kickoff" and m.restart_team == 1, "conceding side kicks off")
	check(absf(m.ball.position.x) < 1.0, "ball back on the spot")


func test_kickoff_positions() -> void:
	var m := MatchState.new(1, "4-3-3", "4-2-3-1")
	check(m.players.size() == 22 and m.restart == "kickoff" and m.owner == 0, "we kick off")
	for i in 22:
		var p := m.players[i]
		check(p.position.x * (1 if p.team == 0 else -1) <= 0.0, "everyone starts in their own half")
		if p.team == 1:
			check(Vector2(p.position.x, p.position.z).length() >= 9.0, "opponents outside the circle")
	check(m.players[2].role == "GK" and m.players[3].role == "GK", "keepers")


func _shot_at_keeper(seed_value: int, aim_z: float, power: float) -> MatchState:
	var m := _empty_match()
	m.rng.seed = seed_value
	m.players[3].position = Vector3(51, 0, 0)
	_give(m, 0, Vector3(32, 0, 0))
	m.shoot(Vector2(0, aim_z), power)
	_run(m, 1.5)
	return m


func test_keeper_saves_some_and_not_all() -> void:
	var soft := 0
	var corner := 0
	for seed_value in 30:
		soft += 1 if _shot_at_keeper(seed_value, 0.0, 0.2).score[0] == 0 else 0
		corner += 1 if _shot_at_keeper(seed_value, 1.0, 1.0).score[0] == 1 else 0
	check(soft >= 20, "soft central shots are mostly saved: %d of 30" % soft)
	check(corner >= 10, "hard shots into the corner often score: %d of 30" % corner)


func test_keeper_stays_between_ball_and_goal() -> void:
	var m := _empty_match()
	m.ai_enabled = true
	for i in m.players.size():
		m.players[i].stunned = 0.0 if i == 3 else 100.0
	m.players[3].position = Vector3(50, 0, 0)
	m.ball.position = Vector3(30, Ball.RADIUS, 15)
	_run(m, 2.0)
	var keeper := m.players[3].position
	check(keeper.x > 47.0 and keeper.z > 0.8 and keeper.z < Ball.GOAL_HALF, "keeper covers the near side: %s" % keeper)


func _ball_out(from: Vector3, velocity: Vector3, last_team: int) -> MatchState:
	var m := _empty_match()
	m.last_touch = last_team
	m.ball.position = from
	m.ball.velocity = velocity
	_run(m, 0.4)
	return m


func test_restarts() -> void:
	var m := _ball_out(Vector3(0, Ball.RADIUS, 33), Vector3(0, 0, 20), 0)
	check(m.restart == "throw" and m.restart_team == 1, "throw-in to the other side")
	m = _ball_out(Vector3(51, Ball.RADIUS, 12), Vector3(20, 0, 0), 0)
	check(m.restart == "goalkick" and m.restart_team == 1 and m.owner == 3, "attacker put it out: goal kick")
	m = _ball_out(Vector3(51, Ball.RADIUS, 12), Vector3(20, 0, 0), 1)
	check(m.restart == "corner" and m.restart_team == 0 and m.ball.position.x > 50.0, "defender put it out: corner")


func test_user_takes_a_restart() -> void:
	var m := _ball_out(Vector3(0, Ball.RADIUS, 33), Vector3(0, 0, 20), 1)
	var spot := m.ball.position
	_run(m, 1.0, Vector2.UP)
	check(m.restart == "throw" and m.ball.position.distance_to(spot) < 0.1, "ball waits for the taker")
	m.pass_ball(Vector2.UP, false)
	check(m.restart == "" and m.owner == -1, "passing takes the throw")


func test_fouls_free_kicks_penalties_and_cards() -> void:
	var m := _empty_match()
	m.players[1].position = Vector3(0, 0, 0)
	m.foul(0, 1, false)
	check(m.restart == "freekick" and m.restart_team == 1, "free kick")
	m = _empty_match()
	m.players[0].position = Vector3(45, 0, 5)
	m.foul(1, 0, false)
	check(m.restart == "penalty" and m.restart_team == 0 and is_equal_approx(m.ball.position.x, 41.5), "penalty in the box")
	for i in 22:
		if i != m.owner and i != 3:
			check(m.players[i].position.x < 36.0, "box is cleared")
	m.book(5)
	m.players[5].yellows = 1
	check(not m.players[5].sent_off, "one yellow stays on")
	m.book(5)
	check(m.players[5].sent_off, "two yellows is off")


func _offside_case(receiver_x: float) -> MatchState:
	var m := _empty_match()
	for i in range(1, 22, 2):
		m.players[i].position = Vector3(51.0 if i == 3 else 15.0, 0, 30)
	m.players[4].position = Vector3(receiver_x, 0, 0)
	_give(m, 0, Vector3(5, 0, 0))
	m.pass_ball(Vector2.RIGHT, false)
	for i in 120:
		m.step(DT, Vector2.ZERO, false)
		if m.owner >= 0:
			break
	return m


func test_offside() -> void:
	var m := _offside_case(30.0)
	check(m.restart == "freekick" and m.restart_team == 1 and m.stats.offsides[0] == 1, "beyond the last defender")
	m = _offside_case(13.0)
	check(m.owner == 4 and m.stats.offsides[0] == 0, "level or behind is fine")


func test_halves_and_full_time() -> void:
	var m := MatchState.new(2)
	m.half_seconds = 3.0
	_run(m, 3.5)
	check(m.half == 2 and m.minute() == 45 and m.restart_team == 1, "half time, they kick off")
	_run(m, 10.0)
	check(m.finished and m.minute() == 90, "full time")
	var position := m.ball.position
	_run(m, 1.0)
	check(m.ball.position == position, "nothing moves after the whistle")


func test_computer_matches_look_like_football() -> void:
	var total := {"goals": 0, "passes": 0, "shots": 0, "fouls": 0, "throws": 0, "corners": 0, "saves": 0, "offsides": 0}
	var games := 8
	for seed_value in games:
		var m := MatchState.new(seed_value)
		m.auto_user = true
		for i in 60 * 400:
			m.step(DT, Vector2.ZERO, false)
			if m.finished:
				break
		check(m.finished, "the match ends")
		total.goals += m.score[0] + m.score[1]
		for key in m.stats:
			if total.has(key):
				total[key] += m.stats[key][0] + m.stats[key][1]
	for key in total:
		total[key] = float(total[key]) / games
	print("per match: ", total)
	check(total.goals > 0.5 and total.goals < 6.0, "believable goals")
	check(total.throws > 0.5 and total.corners > 0.3, "the ball goes out sometimes")
	check(total.passes > 40.0, "they pass")
	check(total.shots > 4.0, "they shoot")
	check(total.saves > 0.5, "keepers work")
	check(total.fouls > 0.5 and total.fouls < 30.0, "some fouls")
