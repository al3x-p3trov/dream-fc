extends SceneTree
## Headless tests for the career generator:
## godot --headless --path game --script res://tests/generator_test.gd

const Generator := preload("res://career/generator.gd")
const Names := preload("res://career/names.gd")

const SEED := 20260101

var failures := 0
var checks := 0


func _initialize() -> void:
	var world := Generator.generate_world(SEED)
	test_countries_and_divisions(world)
	test_club_names_unique(world)
	test_same_seed_same_world()
	test_squad_shape(world)
	test_squad_deterministic(world)
	test_strength_by_level_and_country(world)
	test_goalkeepers(world)
	test_timing(world)
	print("%d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func check(condition: bool, what: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL: " + what)


func test_countries_and_divisions(world: Dictionary) -> void:
	var countries: Array = world["countries"]
	check(countries.size() == 11, "11 countries")
	var expected := ["England", "Italy", "Spain", "Germany", "France", "Portugal",
		"Belgium", "Netherlands", "Turkey", "Greece", "Bulgaria"]
	for i in expected.size():
		check(countries[i]["name"] == expected[i], "country %d is %s" % [i, expected[i]])
	for country in countries:
		var leagues: Array = country["leagues"]
		check(leagues.size() == 4, "%s has 4 levels" % country["name"])
		for league in leagues:
			check(league["clubs"].size() == Generator.CLUBS_PER_LEVEL,
				"%s level %d has %d clubs" % [country["name"], league["level"], Generator.CLUBS_PER_LEVEL])
	check(Generator.all_clubs(world).size() == 11 * 4 * Generator.CLUBS_PER_LEVEL, "880 clubs in total")


func test_club_names_unique(world: Dictionary) -> void:
	for country in world["countries"]:
		var seen := {}
		for league in country["leagues"]:
			for club in league["clubs"]:
				var name: String = club["name"]
				check(name.length() > 3, "club name is set: " + name)
				check(not seen.has(name), "club names unique in %s: %s" % [country["name"], name])
				seen[name] = true


func test_same_seed_same_world() -> void:
	var a := Generator.generate_world(SEED)
	var b := Generator.generate_world(SEED)
	check(var_to_str(a) == var_to_str(b), "same seed gives the same world")
	var c := Generator.generate_world(SEED + 1)
	check(var_to_str(a) != var_to_str(c), "a different seed gives a different world")


func test_squad_shape(world: Dictionary) -> void:
	var clubs := Generator.all_clubs(world)
	var expected := {}
	for entry in Generator.SQUAD_POSITIONS:
		expected[entry[0]] = entry[1]
	var sampled := 0
	for i in range(0, clubs.size(), 8):
		var squad := Generator.generate_squad(SEED, clubs[i])
		sampled += 1
		check(squad.size() == Generator.SQUAD_SIZE, "squad of 25 for " + clubs[i]["name"])
		var counts := {}
		for p in squad:
			counts[p["position"]] = counts.get(p["position"], 0) + 1
			check(p["age"] >= 16 and p["age"] <= 36, "age 16 to 36")
			check(p["height_cm"] >= 162 and p["height_cm"] <= 206, "height in range")
			check(p["weight_kg"] >= 58 and p["weight_kg"] <= 102, "weight in range")
			check(p["preferred_foot"] in ["left", "right"], "foot is left or right")
			check(p["potential"] >= 1 and p["potential"] <= 99, "potential 1 to 99")
			check(p["attributes"].size() == Generator.ATTRIBUTES.size(), "18 attributes")
			for attr in Generator.ATTRIBUTES:
				var v = p["attributes"].get(attr, null)
				check(v is int and v >= 1 and v <= 20, "attribute %s is an int 1 to 20" % attr)
			check(p["club_id"] == clubs[i]["id"], "player knows its club")
			check(p["name"] == p["first"] + " " + p["last"], "name is first and last")
		for pos in expected:
			check(counts.get(pos, 0) == expected[pos], "%d %s in squad" % [expected[pos], pos])
	check(sampled > 0, "sampled squads")


func test_squad_deterministic(world: Dictionary) -> void:
	var club: Dictionary = Generator.all_clubs(world)[37]
	var a := Generator.generate_squad(SEED, club)
	var b := Generator.generate_squad(SEED, club)
	check(var_to_str(a) == var_to_str(b), "same seed and club give the same squad")
	var other := Generator.generate_squad(SEED + 1, club)
	check(var_to_str(a) != var_to_str(other), "a different seed gives a different squad")


func _mean_attribute(clubs: Array) -> float:
	var total := 0.0
	var n := 0
	for club in clubs:
		for p in Generator.generate_squad(SEED, club):
			for attr in Generator.ATTRIBUTES:
				total += p["attributes"][attr]
				n += 1
	return total / maxf(n, 1)


func test_strength_by_level_and_country(world: Dictionary) -> void:
	var top := []
	var bottom := []
	for country in world["countries"]:
		top.append_array(country["leagues"][0]["clubs"])
		bottom.append_array(country["leagues"][3]["clubs"])
	var top_mean := _mean_attribute(top)
	var bottom_mean := _mean_attribute(bottom)
	print("mean attribute: top level %.2f, bottom level %.2f" % [top_mean, bottom_mean])
	check(top_mean > bottom_mean + 2.0, "top level players are clearly better than bottom level")

	var england := []
	var bulgaria := []
	for country in world["countries"]:
		if country["name"] == "England":
			england.append_array(country["leagues"][1]["clubs"])
		if country["name"] == "Bulgaria":
			bulgaria.append_array(country["leagues"][1]["clubs"])
	var eng_mean := _mean_attribute(england)
	var bul_mean := _mean_attribute(bulgaria)
	print("level 2 mean attribute: England %.2f, Bulgaria %.2f" % [eng_mean, bul_mean])
	check(eng_mean > bul_mean, "England level 2 is stronger than Bulgaria level 2")


func test_goalkeepers(world: Dictionary) -> void:
	var gk_handling := 0.0
	var gk_n := 0
	var outfield_handling := 0.0
	var outfield_n := 0
	for club in Generator.all_clubs(world).slice(0, 40):
		for p in Generator.generate_squad(SEED, club):
			if p["position"] == "GK":
				gk_handling += p["attributes"]["handling"]
				gk_n += 1
			else:
				outfield_handling += p["attributes"]["handling"]
				outfield_n += 1
	check(gk_handling / gk_n > outfield_handling / outfield_n + 5.0,
		"keepers handle the ball far better than outfield players")


func test_timing(world: Dictionary) -> void:
	var start := Time.get_ticks_msec()
	var all := Generator.generate_world(SEED)
	var players := 0
	for club in Generator.all_clubs(all):
		players += Generator.generate_squad(SEED, club).size()
	var ms := Time.get_ticks_msec() - start
	print("whole world (clubs and all %d squads, %d players): %d ms" % [Generator.all_clubs(all).size(), players, ms])
	check(ms < 2000, "whole world generates in under 2 seconds")
