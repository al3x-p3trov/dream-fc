extends SceneTree
## Headless tests for the career rating and position maths:
## tools/godot/Godot_v4.8-stable_win64_console.exe --headless --path game --script res://tests/ratings_test.gd

const Ratings := preload("res://career/ratings.gd")
const Positions := preload("res://career/positions.gd")

var failures := 0
var checks := 0


func _initialize() -> void:
	test_weights_sum_to_100()
	test_striker_example()
	test_overall_is_capped_and_floored()
	test_attributes_are_not_changed()
	test_missing_and_out_of_range_attributes()
	test_fifa_overall_is_used_for_real_players()
	test_development_moves_fifa_overall_like_fm()
	test_every_pair_is_classified()
	test_named_examples()
	test_far_months()
	test_penalty_shrinks_linearly()
	test_effective_overall()
	print("%d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func check(condition: bool, what: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL: " + what)


func _all(value: int) -> Dictionary:
	var d := {}
	for attribute in Ratings.ATTRIBUTES:
		d[attribute] = value
	return d


func _striker() -> Dictionary:
	return {"finishing": 16, "composure": 14, "off_the_ball": 15, "pace": 17,
		"acceleration": 16, "first_touch": 13, "strength": 12}


func test_weights_sum_to_100() -> void:
	for position in Ratings.POSITIONS:
		check(Ratings.WEIGHTS.has(position), "weights exist for %s" % position)
		var sum := 0
		for attribute in Ratings.WEIGHTS[position]:
			check(Ratings.ATTRIBUTES.has(attribute), "%s uses a known attribute: %s" % [position, attribute])
			sum += Ratings.WEIGHTS[position][attribute]
		check(sum == 100, "%s weights sum to 100: %d" % [position, sum])
	check(Ratings.POSITIONS.size() == 12, "twelve positions")


func test_striker_example() -> void:
	check(is_equal_approx(Ratings.weighted_average(_striker(), "ST"), 15.0), "ST weighted average is 15.0")
	check(Ratings.fm_overall(_striker(), "ST") == 75, "ST overall is 75")
	check(Ratings.shown_overall(_striker(), "ST") == 75, "shown overall without FIFA is the FM overall")


func test_overall_is_capped_and_floored() -> void:
	check(Ratings.fm_overall(_all(20), "ST") == 99, "all 20s cap at 99")
	check(Ratings.fm_overall(_all(1), "ST") == 5, "all 1s give 5")
	check(Ratings.fm_overall(_all(20), "GK") == 99, "keeper all 20s cap at 99")


func test_attributes_are_not_changed() -> void:
	var mine := _striker()
	var before := mine.duplicate()
	Ratings.shown_overall(mine, "ST", 82, before)
	Ratings.fm_overall(mine, "ST")
	check(mine == before, "attributes dictionary untouched by FIFA overall and FM overall")


func test_missing_and_out_of_range_attributes() -> void:
	check(Ratings.fm_overall({}, "CB") == Ratings.fm_overall(_all(Ratings.DEFAULT_ATTRIBUTE), "CB"),
		"missing attributes count as the default")
	check(Ratings.fm_overall({"finishing": 18, "pace": 18}, "ST") == 90, "rated on the attributes it has")
	check(Ratings.fm_overall(_all(25), "ST") == Ratings.fm_overall(_all(20), "ST"), "above 20 counts as 20")
	check(Ratings.fm_overall(_all(0), "ST") == Ratings.fm_overall(_all(1), "ST"), "below 1 counts as 1")


func test_fifa_overall_is_used_for_real_players() -> void:
	check(Ratings.shown_overall(_striker(), "ST", 84) == 84, "FIFA overall is shown")
	check(Ratings.shown_overall(_striker(), "ST", 84, _striker()) == 84, "same attributes as baseline: FIFA unchanged")
	check(Ratings.shown_overall(_striker(), "ST", -1) == 75, "no FIFA overall uses the FM-based one")
	check(Ratings.shown_overall(_striker(), "ST", 0) == 1, "a FIFA overall of 0 is clamped to 1, not treated as none")


func test_development_moves_fifa_overall_like_fm() -> void:
	var then := _striker()
	var now := _striker()
	now["pace"] = 19
	now["finishing"] = 18
	var fm_then := Ratings.fm_overall(then, "ST")
	var fm_now := Ratings.fm_overall(now, "ST")
	check(fm_now > fm_then, "development raises the FM overall")
	check(Ratings.shown_overall(now, "ST", 84, then) == 84 + fm_now - fm_then,
		"FIFA 84 moves by the FM change: %d" % Ratings.shown_overall(now, "ST", 84, then))
	var declined := _striker()
	declined["pace"] = 12
	declined["finishing"] = 11
	check(Ratings.shown_overall(declined, "ST", 84, then) < 84, "decline lowers the shown overall")
	check(Ratings.shown_overall(_all(20), "ST", 98, _all(1)) == 99, "development is capped at 99")


func test_every_pair_is_classified() -> void:
	var tiers := [Positions.TIER_SAME, Positions.TIER_SLIGHT, Positions.TIER_LITTLE,
		Positions.TIER_FAR, Positions.TIER_KEEPER]
	var counts := {}
	for from in Ratings.POSITIONS:
		for to in Ratings.POSITIONS:
			var c := Positions.classify(from, to)
			var tier: String = c["tier"]
			check(tiers.has(tier), "%s to %s has a known tier: %s" % [from, to, tier])
			var back := Positions.classify(to, from)
			check(back["tier"] == tier and back["months"] == c["months"] and is_equal_approx(back["factor"], c["factor"]),
				"%s and %s classify the same both ways" % [from, to])
			check(c["factor"] >= 0.5 and c["factor"] <= 1.0, "%s to %s factor is 50 to 100%%" % [from, to])
			counts[tier] = counts.get(tier, 0) + 1
			if from == to:
				check(tier == Positions.TIER_SAME and c["months"] == 0, "same position is same")
			elif from == "GK" or to == "GK":
				check(tier == Positions.TIER_KEEPER and c["factor"] == 0.5 and c["months"] == 36,
					"%s to %s: keeper rule" % [from, to])
			else:
				check(tier in [Positions.TIER_SLIGHT, Positions.TIER_LITTLE, Positions.TIER_FAR],
					"%s to %s is an outfield tier" % [from, to])
	check(counts.get(Positions.TIER_KEEPER, 0) == 22, "22 keeper pairs (both ways)")
	check(counts.get(Positions.TIER_SAME, 0) == 12, "12 same pairs")
	check(counts.get(Positions.TIER_FAR, 0) > 0, "far pairs exist")
	print("tier counts over all ordered pairs: ", counts)


func test_named_examples() -> void:
	var cm_cam := Positions.classify("CM", "CAM")
	check(cm_cam["tier"] == Positions.TIER_SLIGHT and is_equal_approx(cm_cam["factor"], 0.9) and cm_cam["months"] == 1,
		"CM to CAM: slight, 90%, 1 month")
	var cb_cdm := Positions.classify("CB", "CDM")
	check(cb_cdm["tier"] == Positions.TIER_LITTLE and is_equal_approx(cb_cdm["factor"], 0.75) and cb_cdm["months"] == 3,
		"CB to CDM: little, 75%, 3 months")
	var cb_st := Positions.classify("CB", "ST")
	check(cb_st["tier"] == Positions.TIER_FAR and is_equal_approx(cb_st["factor"], 0.5) and cb_st["months"] >= 4 and cb_st["months"] <= 12,
		"CB to ST: far, 50%%, 4 to 12 months: %d" % cb_st["months"])
	var gk := Positions.classify("ST", "GK")
	check(gk["tier"] == Positions.TIER_KEEPER and is_equal_approx(gk["factor"], 0.5) and gk["months"] == 36,
		"ST to GK: 50%, 36 months")
	check(Positions.classify("CB", "XX")["tier"] == Positions.TIER_UNKNOWN, "unknown position is flagged")


func test_far_months() -> void:
	# Same line, no side change: 4 months.
	check(Positions.months_to_learn("CB", "CB") == 0, "same position takes no time")
	check(Positions.classify("CM", "RW")["tier"] == Positions.TIER_FAR and Positions.months_to_learn("CM", "RW") == 4,
		"CM to RW is far, one line, no side change: 4 months")
	check(Positions.months_to_learn("CDM", "CAM") == 3, "CDM to CAM is listed as little")
	# Defence to attack: crosses two lines, so 4 + 2 = 6 with no side change.
	check(Positions.months_to_learn("CB", "ST") == 6, "CB to ST: 6 months")
	# Side change adds 2: RB (right) to LW (left) crosses two lines, changes side: 4 + 2 + 2 = 8.
	check(Positions.months_to_learn("RB", "LW") == 8, "RB to LW: 8 months")
	# Maximum range, never above 12.
	var longest := 0
	for from in Ratings.POSITIONS:
		for to in Ratings.POSITIONS:
			if Positions.classify(from, to)["tier"] == Positions.TIER_FAR:
				var m := Positions.months_to_learn(from, to)
				longest = maxi(longest, m)
				check(m >= 4 and m <= 12, "%s to %s far months in 4 to 12: %d" % [from, to, m])
	check(longest <= 12, "far never exceeds 12 months")


func test_penalty_shrinks_linearly() -> void:
	check(is_equal_approx(Positions.factor_after("CB", "ST", 0.0), 0.5), "starts at 50%")
	check(is_equal_approx(Positions.factor_after("CB", "ST", 3.0), 0.75), "halfway through 6 months: 75%")
	check(is_equal_approx(Positions.factor_after("CB", "ST", 6.0), 1.0), "fully learned at 6 months")
	check(is_equal_approx(Positions.factor_after("CB", "ST", 60.0), 1.0), "stays at 100% after learning")
	var previous := -1.0
	var steady := true
	for i in 37:
		var f := Positions.factor_after("CB", "GK", float(i))
		if i > 0:
			steady = steady and is_equal_approx(f - previous, 0.5 / 36.0)
		previous = f
	check(steady, "keeper penalty shrinks by the same amount each month")
	check(is_equal_approx(Positions.factor_after("CM", "CAM", 0.5), 0.95), "slight tier halfway: 95%")
	check(Positions.is_learned("CM", "CAM", 1.0) and not Positions.is_learned("CM", "CAM", 0.5), "learned after one month")
	check(is_equal_approx(Positions.months_remaining("CB", "ST", 2.0), 4.0), "months remaining")
	check(Positions.factor_after("CM", "XX", 1.0) == 0.0, "unknown position gives no rating")


func test_effective_overall() -> void:
	check(Positions.effective_overall(80, "CM", "CAM") == 72, "CM to CAM plays at 90%: 72")
	check(Positions.effective_overall(80, "CB", "CDM") == 60, "CB to CDM plays at 75%: 60")
	check(Positions.effective_overall(80, "CM", "CAM", 1.0) == 80, "learned: full overall")
	check(Positions.effective_overall(80, "CB", "ST") == 40, "far at start: 40")
	check(Positions.effective_overall(80, "CB", "ST", 6.0) == 80, "far after 6 months: full overall")
	check(Positions.effective_overall(80, "CM", "CM") == 80, "same position: full overall")
