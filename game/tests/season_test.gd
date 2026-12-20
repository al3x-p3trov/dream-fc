extends SceneTree
## Headless tests for the simulator, season and save:
## godot --headless --path game --script res://tests/season_test.gd

const Generator := preload("res://career/generator.gd")
const Simulator := preload("res://career/simulator.gd")
const Season := preload("res://career/season.gd")
const SaveGame := preload("res://career/save.gd")

const SEED := 20260101
const USER := "ENG-4-01"
const PATH := "user://season_test.sav"

var failures := 0
var checks := 0


func _initialize() -> void:
	test_match()
	test_statistics()
	test_season()
	test_save()
	print("%d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func check(condition: bool, what: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL: " + what)


func _side(world: Dictionary, level: int, index: int) -> Dictionary:
	var club: Dictionary = world["countries"][0]["leagues"][level]["clubs"][index]
	return {"id": club["id"], "squad": Generator.generate_squad(SEED, club), "formation": "4-3-3"}


func test_match() -> void:
	var world := Generator.generate_world(SEED)
	var home := _side(world, 0, 0)
	var away := _side(world, 0, 1)
	var a := Simulator.simulate(home, away, 99)
	check(a == Simulator.simulate(home, away, 99), "same seed, same match")
	var quick := Simulator.simulate(home, away, 99, {"detailed": false})
	check(quick["score"] == a["score"] and quick["motm"] == a["motm"], "quick and detailed agree")
	check(not quick.has("stats"), "quick match has no team stats")
	for n in 300:
		var r := Simulator.simulate(home, away, n, {"knockout": n % 2 == 0})
		var goals := [0, 0]
		var scored := [0, 0]
		for event in r["events"]:
			if event["type"] == "goal":
				goals[event["side"]] += 1
				check(r["players"].has(event["player"]), "scorer played")
				check(event["assist"] != event["player"], "no self assist")
		for id in r["players"]:
			var p: Dictionary = r["players"][id]
			scored[p["side"]] += p["goals"]
			check(p["rating"] >= 3.0 and p["rating"] <= 10.0, "rating in range")
			check(p["minutes"] >= 0 and p["minutes"] <= 120, "minutes in range")
		check(goals == r["score"] and scored == r["score"], "goals add up")
		check(r["stats"]["shots"][0] >= r["stats"]["on_target"][0], "shots")
		if n % 2 == 0:
			check(r["winner"] >= 0, "knockout has a winner")
	var out := {}
	var first: String = Simulator.make_team("x", Simulator.make_roster(home["squad"])).xi[9].id
	out[first] = true
	var without := home.duplicate()
	without["out"] = out
	check(not Simulator.simulate(without, away, 1)["players"].has(first), "unavailable player not used")


func test_statistics() -> void:
	var world := Generator.generate_world(SEED)
	var teams := []
	for level in 4:
		for i in 20:
			var side := _side(world, level, i)
			var formation: String = Simulator.FORMATIONS.keys()[i % 3]
			teams.append(Simulator.make_team(side["id"], Simulator.make_roster(side["squad"]), formation))
	var games := 0
	var goals := 0
	var home_wins := 0
	var away_wins := 0
	for level in 4:
		for a in 20:
			for b in 20:
				if a == b:
					continue
				var r := Simulator.play(teams[level * 20 + a], teams[level * 20 + b], games, {"detailed": false})
				games += 1
				goals += r["score"][0] + r["score"][1]
				home_wins += int(r["winner"] == 0)
				away_wins += int(r["winner"] == 1)
	var per_match := float(goals) / games
	print("goals per match %.2f, home wins %.1f%%, draws %.1f%%, away wins %.1f%%" % [per_match,
		100.0 * home_wins / games, 100.0 * (games - home_wins - away_wins) / games, 100.0 * away_wins / games])
	check(per_match > 2.4 and per_match < 2.85, "about 2.6 goals a match")
	check(float(home_wins) / games > 0.40 and float(home_wins) / games < 0.50, "home win share")
	check(home_wins > away_wins * 1.2, "home advantage")
	var strong := 0
	var weak := 0
	for n in 400:
		var r := Simulator.play(teams[20 + n % 20], teams[n % 20], 5000 + n, {"detailed": false, "neutral": true})
		strong += int(r["winner"] == 1)
		weak += int(r["winner"] == 0)
	print("level 1 v level 2 on neutral ground: %d wins to %d of 400" % [strong, weak])
	check(strong > weak * 1.6, "stronger side wins more")


func test_season() -> void:
	var career = Season.create(SEED, USER)
	check(career.calendar().size() == 45, "38 league and 7 cup matchdays")
	for i in range(1, career.calendar().size()):
		check(career.calendar()[i]["day"] > career.calendar()[i - 1]["day"], "calendar in order")
	print("season from %s to %s" % [Season.date_string(career.calendar()[0]["day"]),
		Season.date_string(career.calendar()[-1]["day"])])
	var rounds: Array = career.fixtures("ENG", 0)
	check(rounds.size() == 38, "38 rounds")
	var seen := {}
	var homes := {}
	for matches in rounds:
		var in_round := {}
		for m in matches:
			in_round[m[0]] = true
			in_round[m[1]] = true
			seen[m[0] + m[1]] = true
			homes[m[0]] = homes.get(m[0], 0) + 1
		check(in_round.size() == 20, "everyone plays once a round")
	check(seen.size() == 380, "every pair home and away")
	for id in homes:
		check(homes[id] == 19, "19 home games")
	check(career.user_fixture().has("home"), "user has a fixture")

	var times := []
	var expected: Dictionary = career.simulate_fixture(career.user_fixture())
	var start := Time.get_ticks_msec()
	var first: Dictionary = career.play_next()
	var cold := Time.get_ticks_msec() - start
	check(first["matches"] == 440, "440 league matches in a week")
	check(first["user_match"]["score"] == expected["score"], "preview matches the played result")
	var league_goals := 0
	var played := 1
	while not career.is_over():
		start = Time.get_ticks_msec()
		var step: Dictionary = career.play_next()
		if step["type"] == "league":
			times.append(Time.get_ticks_msec() - start)
		played += 1
	times.sort()
	print("first week %d ms (builds all squads), later weeks median %d ms, worst %d ms" % [
		cold, times[times.size() / 2], times[-1]])
	check(times[times.size() / 2] < 1000, "a week under a second")
	check(played == 45, "45 matchdays")

	var table: Array = career.table("ENG", 3)
	var points := 0
	for row in table:
		check(row["played"] == 38, "38 played")
		league_goals += row["for"]
		points += row["points"]
	check(points >= 760 and points <= 1140, "points total")
	for i in range(1, table.size()):
		check(table[i - 1]["points"] >= table[i]["points"], "table sorted")
	for code in career.state["cups"]:
		var cup: Dictionary = career.cup(code)
		check(cup["winner"] != "" and cup["played"].size() == 7, "cup finished " + code)
		check(cup["played"][0].size() == 16 and cup["played"][6].size() == 1, "cup round sizes")
	var scorers: Array = career.leaders(Season.GOALS, 5, career.state["divisions"]["ENG"][0])
	check(scorers.size() == 5 and scorers[0][1] >= 12 and scorers[0][1] <= 50,
		"top scorer is realistic: %s" % [scorers[0]])
	var stats: Dictionary = career.player_stats(scorers[0][0])
	check(stats["apps"] > 20 and stats["average_rating"] > 5.5, "scorer stats")
	print("ENG1 top scorer %d goals, %d apps, rating %.2f; ENG4 champions %d points" % [
		scorers[0][1], stats["apps"], stats["average_rating"], table[0]["points"]])

	var top: Array = career.table("ENG", 0).map(func(r): return r["club"])
	var second: Array = career.table("ENG", 1).map(func(r): return r["club"])
	SaveGame.delete_save(PATH)
	check(SaveGame.save_career(career.state, PATH) == OK, "full season saves")
	print("save file %d KB" % (FileAccess.get_file_as_bytes(PATH).size() / 1024))
	var summary: Dictionary = career.end_season()
	check(summary["promoted"].size() == 99 and summary["relegated"].size() == 99, "3 up and down")
	var divisions: Array = career.state["divisions"]["ENG"]
	for level in 4:
		check(divisions[level].size() == 20, "still 20 clubs")
	for i in 3:
		check(second[i] in divisions[0], "promoted")
		check(top[17 + i] in divisions[1], "relegated")
	check(career.state["year"] == Season.FIRST_YEAR + 1 and career.state["stats"].is_empty(), "new season")
	check(career.state["history"].size() == 1,
		"history")
	career.play_next()
	check(career.table("ENG", 0)[0]["played"] == 1, "second season plays")


func test_save() -> void:
	SaveGame.delete_save(PATH)
	check(SaveGame.load_career(PATH).is_empty(), "no save yet")
	var career = Season.create(SEED, USER)
	for i in 4:
		career.play_next()
	check(SaveGame.save_career(career.state, PATH) == OK, "saves")
	var loaded := SaveGame.load_career(PATH)
	check(loaded == career.state, "loads what was saved")
	var again = Season.from_state(loaded)
	again.play_next()
	career.play_next()
	check(again.state == career.state, "a loaded career continues identically")
	check(SaveGame.save_career(career.state, PATH) == OK, "saves again")
	check(FileAccess.file_exists(PATH + ".bak"), "backup kept")
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string("broken")
	file.close()
	check(SaveGame.load_career(PATH)["step"] == 4, "damaged save falls back to backup")
	check(SaveGame.save_career(career.state, PATH) == OK, "saving over a damaged file works")
	check(SaveGame.load_career(PATH + ".bak")["step"] == 4, "damaged file did not replace the backup")
	SaveGame.delete_save(PATH)
