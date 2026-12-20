extends SceneTree
## Headless tests for training, retraining and the youth academy:
## tools\godot\Godot_v4.8-stable_win64_console.exe --headless --path game --script res://tests/training_test.gd

const Training := preload("res://career/training.gd")
const Academy := preload("res://career/academy.gd")
const Generator := preload("res://career/generator.gd")
const Ratings := preload("res://career/ratings.gd")

var failures := 0
var checks := 0


func _initialize() -> void:
	test_same_seed_same_week()
	test_input_is_not_changed()
	test_focus_trains_its_attributes()
	test_rest_trains_nothing()
	test_facilities_and_coach_help()
	test_young_grow_faster_than_older()
	test_growth_stops_at_potential()
	test_decline_with_age()
	test_fatigue_and_recovery()
	test_injury_keeps_player_out()
	test_retraining_completes_on_time()
	test_retraining_rejects_bad_moves()
	test_youth_rating_sets_potential()
	test_intake_is_deterministic_and_sized()
	test_age_groups()
	test_squad_cap_and_order()
	test_develop_year_ages_and_releases()
	test_promotion()
	print("%d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func check(condition: bool, what: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL: " + what)


func _attrs(value: int) -> Dictionary:
	var d := {}
	for a in Generator.ATTRIBUTES:
		d[a] = value
	return d


func _player(age: int, potential: int, value := 10, position := "CM") -> Dictionary:
	return Training.new_player_state("TEST-1", position, age, _attrs(value), potential)


func _week(focus := "passing", minutes := 0.0, facilities := 3, coach := 10, intensity := "normal") -> Dictionary:
	return {"focus": focus, "intensity": intensity, "minutes": minutes, "facilities": facilities, "coach": coach}


## Whole points plus the fraction still building up, summed over the given attributes (all if empty).
func _total(state: Dictionary, only: Array = []) -> float:
	var total := 0.0
	for a in Generator.ATTRIBUTES:
		if only.is_empty() or only.has(a):
			total += float(state["attributes"][a]) + float(state["progress"][a])
	return total


## Average growth per attribute between a start and an end state, over the given attributes (all if empty).
func _avg_gain(start: Dictionary, end: Dictionary, only: Array = []) -> float:
	var names := []
	for a in Generator.ATTRIBUTES:
		if only.is_empty() or only.has(a):
			names.append(a)
	return (_total(end, names) - _total(start, names)) / names.size()


func _attr_sum(state: Dictionary, only: Array = []) -> int:
	var total := 0
	for a in Generator.ATTRIBUTES:
		if only.is_empty() or only.has(a):
			total += int(state["attributes"][a])
	return total


func _run_weeks(state: Dictionary, week: Dictionary, weeks: int, seed_value := 1) -> Dictionary:
	var s := state
	for w in weeks:
		s = Training.weekly_update(s, week, seed_value, w)["state"]
	return s


func _others(focus_list: Array) -> Array:
	var others := []
	for a in Generator.ATTRIBUTES:
		if not focus_list.has(a):
			others.append(a)
	return others


func test_same_seed_same_week() -> void:
	var p := _player(16, 80, 10)
	var a := Training.weekly_update(p, _week("attack", 0.5, 4, 14, "hard"), 42, 7)
	var b := Training.weekly_update(p, _week("attack", 0.5, 4, 14, "hard"), 42, 7)
	check(a == b, "same seed, week and player give the same result")
	var s1 := _run_weeks(p, _week("attack", 0.5, 4, 14, "hard"), 30, 42)
	var s2 := _run_weeks(p, _week("attack", 0.5, 4, 14, "hard"), 30, 42)
	check(s1 == s2, "same seed gives the same 30 weeks")


func test_input_is_not_changed() -> void:
	var p := _player(18, 75, 9)
	var before := p.duplicate(true)
	Training.weekly_update(p, _week("physical", 1.0, 5, 20, "hard"), 5, 3)
	check(p == before, "weekly_update does not change its input")
	var s := Training.start_retraining(p, "CM")
	check(s == p, "retraining to the same position changes nothing")


func test_focus_trains_its_attributes() -> void:
	var p := _player(17, 99, 8)
	var s := _run_weeks(p, _week("passing", 0.0), 60)
	var focus: Array = Training.FOCUS_ATTRIBUTES["passing"]
	var focus_gain := _avg_gain(p, s, focus)
	var other_gain := _avg_gain(p, s, _others(focus))
	check(focus_gain > 0.0, "passing focus gives growth to passing attributes")
	check(focus_gain > other_gain * 3.0, "focused attributes grow far more than others (%.2f vs %.2f)" % [focus_gain, other_gain])
	check(_attr_sum(s) > _attr_sum(p), "whole points were gained over 60 weeks")


func test_rest_trains_nothing() -> void:
	var p := _player(17, 99, 8)
	var rest := _run_weeks(p, _week("rest", 0.0), 20)
	var train := _run_weeks(p, _week("passing", 0.0), 20)
	check(_avg_gain(p, rest) == 0.0, "rest with no match time gives no growth")
	check(_avg_gain(p, rest) < _avg_gain(p, train), "rest grows less than training")


func test_facilities_and_coach_help() -> void:
	var p := _player(17, 99, 8)
	var poor := _run_weeks(p, _week("defence", 0.0, 1, 3), 40)
	var good := _run_weeks(p, _week("defence", 0.0, 5, 20), 40)
	check(_avg_gain(p, good) > _avg_gain(p, poor), "better facilities and coach give more growth")


func test_young_grow_faster_than_older() -> void:
	check(Training.age_growth_factor(16) > Training.age_growth_factor(21), "growth factor falls with age")
	check(Training.age_growth_factor(21) > Training.age_growth_factor(26), "growth factor falls after 21")
	check(Training.age_growth_factor(31) == 0.0, "no growth from 31")
	var young := _player(16, 99, 8)
	var older := _player(26, 99, 8)
	var young_end := _run_weeks(young, _week("passing", 0.5), 20)
	var older_end := _run_weeks(older, _week("passing", 0.5), 20)
	check(_avg_gain(young, young_end) > _avg_gain(older, older_end), "a 16-year-old gains more than a 26-year-old")


func test_growth_stops_at_potential() -> void:
	var p := _player(16, 50, 8)  # ceiling 10
	var s := _run_weeks(p, _week("passing", 1.0, 5, 20, "hard"), 200)
	var ceiling := ceili(Training.potential_ceiling(50))
	var ok := true
	for a in Generator.ATTRIBUTES:
		if int(s["attributes"][a]) > ceiling:
			ok = false
	check(ok, "no attribute goes above the potential ceiling (%d)" % ceiling)
	check(_attr_sum(s) > _attr_sum(p), "attributes still rise up to the ceiling")


func test_decline_with_age() -> void:
	var p := _player(34, 60, 15)
	var s := _run_weeks(p, _week("rest", 0.0), 52)
	var physical := ["pace", "acceleration", "stamina", "strength", "agility"]
	check(_attr_sum(s, physical) <= _attr_sum(p, physical) - 2, "physical attributes fall by age 34 over a year")
	check(_attr_sum(s) < _attr_sum(p), "some attributes fall by a whole point or more")


func test_fatigue_and_recovery() -> void:
	var p := _player(25, 70, 12)
	p["fatigue"] = 50.0
	var hard: Dictionary = Training.weekly_update(p, _week("attack", 1.0, 3, 10, "hard"), 1, 0)["state"]
	var rest: Dictionary = Training.weekly_update(p, _week("rest", 0.0), 1, 0)["state"]
	check(float(hard["fatigue"]) > 50.0, "hard training with a full match adds fatigue")
	check(float(rest["fatigue"]) < 50.0, "a rest week takes fatigue away")
	check(float(hard["fatigue"]) <= 100.0 and float(rest["fatigue"]) >= 0.0, "fatigue stays between 0 and 100")
	var lean := p.duplicate(true)
	lean["build"] = "lean"
	var lean_next: Dictionary = Training.weekly_update(lean, _week("attack", 1.0, 3, 10, "hard"), 1, 0)["state"]
	check(float(lean_next["fatigue"]) < float(hard["fatigue"]), "lean players tire more slowly")


func test_injury_keeps_player_out() -> void:
	var p := _player(20, 70, 12)
	p["injury_weeks"] = 2
	var r1 := Training.weekly_update(p, _week("attack", 1.0, 5, 20, "hard"), 9, 0)
	check(r1["report"]["injured"] == true, "a player with weeks left out is out this week")
	check(r1["report"]["changes"].is_empty(), "an injured player gains nothing")
	check(int(r1["state"]["injury_weeks"]) == 1, "injury weeks count down")
	var r2 := Training.weekly_update(r1["state"], _week("attack", 1.0, 5, 20, "hard"), 9, 1)
	check(r2["report"]["injured"] == true and int(r2["state"]["injury_weeks"]) == 0, "second week still out")
	var r3 := Training.weekly_update(r2["state"], _week("attack", 0.0), 9, 2)
	check(r3["report"]["injured"] == false, "back to fit after the injury weeks")
	check(Training.is_injured(p) and not Training.is_injured(r3["state"]), "is_injured reflects the weeks left")


func test_retraining_completes_on_time() -> void:
	var p := _player(24, 75, 12, "CB")
	var s := Training.start_retraining(p, "CDM")
	var st := Training.retraining_status(s)
	check(st["active"] == true and st["tier"] == "little", "CB to CDM is a little move")
	check(st["months_to_learn"] == 3, "CB to CDM takes 3 months")
	check(is_equal_approx(float(st["factor"]), 0.75), "starts at 75% familiarity")
	s = _run_weeks(s, _week("defence", 0.0), 11)
	check(not Training.retraining_status(s)["learned"], "not learned after 11 weeks")
	s = Training.weekly_update(s, _week("defence", 0.0), 1, 99)["state"]
	check(Training.retraining_status(s)["learned"], "learned after 12 weeks (3 months)")
	check(is_equal_approx(float(Training.retraining_status(s)["factor"]), 1.0), "full familiarity once learned")
	var none := Training.retraining_status(p)
	check(none["active"] == false and float(none["factor"]) == 1.0, "no retraining means no penalty")


func test_retraining_rejects_bad_moves() -> void:
	var p := _player(24, 75, 12, "CM")
	check(Training.start_retraining(p, "XX")["retraining"].is_empty(), "unknown position is refused")
	var gk := Training.start_retraining(p, "GK")
	check(Training.retraining_status(gk)["months_to_learn"] == 36, "outfield to goalkeeper takes 36 months")
	check(Training.retraining_status(gk)["tier"] == "keeper", "outfield to goalkeeper is the keeper tier")
	var far := Training.start_retraining(_player(24, 75, 12, "CB"), "ST")
	var months: int = Training.retraining_status(far)["months_to_learn"]
	check(months >= 4 and months <= 12, "far moves take 4 to 12 months (got %d)" % months)


func test_youth_rating_sets_potential() -> void:
	var club := {"id": "ENG-1-01", "academy": 3, "coaching": 10, "recruitment": 3, "reach": 3}
	check(Academy.mean_potential(200, club) > Academy.mean_potential(1, club) + 40.0,
		"Youth Rating 200 gives much higher potential than 1")
	var strong := {"id": "X", "academy": 5, "coaching": 20, "recruitment": 5, "reach": 5}
	var weak := {"id": "X", "academy": 1, "coaching": 3, "recruitment": 1, "reach": 1}
	check(Academy.mean_potential(100, strong) > Academy.mean_potential(100, weak),
		"club academy, coaching, recruitment and reach raise potential")
	var high_sum := 0
	var low_sum := 0
	for y in 10:
		for p in Academy.yearly_intake(7, y, club, 190, 0):
			high_sum += int(p["potential"])
		for p in Academy.yearly_intake(7, y, club, 20, 0):
			low_sum += int(p["potential"])
	check(high_sum > low_sum, "a high Youth Rating gives better prospects over ten intakes")


func test_intake_is_deterministic_and_sized() -> void:
	var club := {"id": "ITA-1-03", "academy": 4, "coaching": 12, "recruitment": 4, "reach": 3}
	var a := Academy.yearly_intake(99, 2030, club, 120, 1)
	var b := Academy.yearly_intake(99, 2030, club, 120, 1)
	check(a == b, "same seed and year give the same intake")
	check(a.size() == Academy.intake_size(club), "intake size matches the club")
	check(a.size() >= 6 and a.size() <= 16, "intake is between 6 and 16 (got %d)" % a.size())
	var ids := {}
	var all_ok := true
	for p in a:
		ids[p["id"]] = true
		if int(p["age"]) != Academy.INTAKE_AGE or int(p["potential"]) < 1 or int(p["potential"]) > 99:
			all_ok = false
		for attr in Generator.ATTRIBUTES:
			var v := int(p["attributes"][attr])
			if v < 1 or v > 20:
				all_ok = false
	check(all_ok, "every prospect is aged 9, has potential 1 to 99 and attributes 1 to 20")
	check(ids.size() == a.size(), "every prospect has a unique id")
	check(Academy.yearly_intake(99, 2031, club, 120, 1) != a, "next year gives a different intake")


func test_age_groups() -> void:
	check(Academy.group_for_age(7) == "U9", "under 9 is U9")
	check(Academy.group_for_age(9) == "U9", "9 is U9")
	check(Academy.group_for_age(15) == "U15", "15 is U15")
	check(Academy.group_for_age(21) == "U21", "21 is U21")
	check(Academy.group_for_age(22) == Academy.RESERVE, "22 and older is the reserve")
	check(Academy.GROUPS.size() == 13, "U9 to U21 are 13 groups")


func test_squad_cap_and_order() -> void:
	var prospects := []
	for i in 30:
		var p := _player(18, 40 + i, 8)
		p["id"] = "P-%02d" % i
		prospects.append(p)
	var built := Academy.build_squads(prospects)
	var u18: Array = built["groups"]["U18"]
	check(u18.size() == Academy.SQUAD_LIMIT, "a group is capped at 25")
	check(built["surplus"].size() == 5, "the other 5 are surplus")
	check(int(u18[0]["potential"]) >= int(u18[u18.size() - 1]["potential"]), "squad is ordered strongest first")
	check(int(u18[0]["potential"]) == 69, "the strongest prospect is first")
	var surplus_potentials := []
	for p in built["surplus"]:
		surplus_potentials.append(int(p["potential"]))
	check(surplus_potentials.max() < int(u18[u18.size() - 1]["potential"]), "the weakest are the surplus")


func test_develop_year_ages_and_releases() -> void:
	var club := {"id": "BUL-1-01", "academy": 2, "coaching": 8, "recruitment": 2, "reach": 2}
	var young := _player(9, 70, 8)
	var weak_teen := _player(15, 40, 8)
	var result := Academy.develop_year([young, weak_teen], club, 5, 2031)
	check(result["prospects"].size() == 1 and int(result["prospects"][0]["age"]) == 10, "a 9-year-old becomes 10")
	check(result["released"].size() == 1 and int(result["released"][0]["age"]) == 16,
		"a weak 15-year-old is released at 16")
	check(int(young["age"]) == 9, "develop_year does not change its input")


func test_promotion() -> void:
	var ready := _player(18, 80, 13)      # overall about 65
	var too_young := _player(16, 90, 16)  # strong, but under 17
	var weak := _player(19, 50, 5)        # far below the team
	check(Academy.ready_for_first_team(ready, 70.0), "18-year-old near the team's level is ready")
	check(not Academy.ready_for_first_team(too_young, 70.0), "under 17 is never ready")
	check(not Academy.ready_for_first_team(weak, 70.0), "a far weaker player is not ready")
	var result := Academy.promote([ready, too_young, weak], 60.0, 1)
	check(result["promoted"].size() == 1 and result["promoted"][0] == ready, "only the ready player is promoted")
	check(result["remaining"].size() == 2, "the other two stay in the academy")
	var many := [_player(18, 70, 13), _player(18, 71, 14), _player(18, 72, 15)]
	check(Academy.promote(many, 50.0, 2)["promoted"].size() == 2, "promotions are capped")
	check(Academy.overall_estimate(_attrs(10)) == 50.0, "overall estimate is the average times 5")
	check(Ratings.POSITIONS.has("GK"), "uses the ratings position list")
