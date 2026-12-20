extends RefCounted
## Youth academy: yearly intake, age groups, squads, a year of development and promotion.
## Pure data logic, no nodes. Load with preload("res://career/academy.gd").
##
## Deterministic: the same world seed, year, club and nation always give the same intake.
##
## A club is a Dictionary: {"id", "academy" (youth facilities, 1 to 5), "coaching" (junior coaching, 1 to 20),
## "recruitment" (youth recruitment, 1 to 5), "reach" (scouting area, 1 local to 5 international, default 3)}.
## Missing values get the defaults in CLUB_DEFAULTS.
##
## A nation's Youth Rating is 1 to 200 (FM's name). It sets the average potential of its new prospects;
## the club's academy, coaching, recruitment and reach move that average up or down.
## Prospects are plain training states (see training.gd) with a name, nation and personality added.

const Generator := preload("res://career/generator.gd")
const Names := preload("res://career/names.gd")
const Ratings := preload("res://career/ratings.gd")
const Training := preload("res://career/training.gd")

const GROUPS := ["U9", "U10", "U11", "U12", "U13", "U14", "U15", "U16", "U17", "U18", "U19", "U20", "U21"]
const RESERVE := "RESERVE"
const SQUAD_LIMIT := 25

const INTAKE_AGE := 9
const YOUTH_RATING_MIN := 1
const YOUTH_RATING_MAX := 200
const MEAN_BASE := 30.0          # average potential at Youth Rating 0
const MEAN_PER_RATING := 0.27    # so Youth Rating 200 gives 84 before club effects
const MEAN_MIN := 20.0
const MEAN_MAX := 95.0
const POTENTIAL_SPREAD := 8.0    # standard deviation of individual potential
const RARE_CHANCE := 0.02        # chance of a late-blooming gem
const RARE_BOOST := 10.0
const START_FRACTION := 0.45     # a 9-year-old's attributes are about 45% of his potential
const ATTRIBUTE_SPREAD := 1.2

const RELEASE_AGE := 16          # from this age, weak prospects are let go
const RELEASE_POTENTIAL := 55
const PROMOTE_AGE := 17
const PROMOTE_MARGIN := 10.0     # overall points below the first team's average still ready
const MAX_PROMOTIONS := 3

const CLUB_DEFAULTS := {"academy": 3, "coaching": 10, "recruitment": 3, "reach": 3}
const PERSONALITIES := ["professional", "ambitious", "determined", "inconsistent"]


## Average potential of new prospects for a nation's Youth Rating and a club's academy setup.
static func mean_potential(youth_rating: int, club: Dictionary) -> float:
	var rating := clampi(youth_rating, YOUTH_RATING_MIN, YOUTH_RATING_MAX)
	var academy := _club_value(club, "academy", 1, 5)
	var coaching := _club_value(club, "coaching", 1, 20)
	var recruitment := _club_value(club, "recruitment", 1, 5)
	var reach := _club_value(club, "reach", 1, 5)
	return clampf(MEAN_BASE + MEAN_PER_RATING * rating
		+ (academy - 3) * 2.0
		+ (coaching - 10) * 0.25
		+ (recruitment - 3) * 1.5
		+ (reach - 3) * 1.0, MEAN_MIN, MEAN_MAX)


## Prospects taken each year. Recruitment and reach find more players.
static func intake_size(club: Dictionary) -> int:
	return 4 + 2 * _club_value(club, "recruitment", 1, 5) + _club_value(club, "reach", 1, 5) / 2


## This year's intake for one club, all aged INTAKE_AGE. Same inputs give the same prospects.
## Each prospect: a training state plus "name", "first", "last", "club_id", "personality".
static func yearly_intake(world_seed: int, year: int, club: Dictionary, youth_rating: int,
		country_index: int) -> Array:
	var rng := Training.make_rng(world_seed, [year, str(club.get("id", "")).hash(), 7001])
	var data: Dictionary = Names.COUNTRIES[country_index]
	var mean := mean_potential(youth_rating, club)
	var prospects := []
	for n in intake_size(club):
		var pname := Generator.player_name(rng, data)
		var position: String = Ratings.POSITIONS[rng.randi_range(0, Ratings.POSITIONS.size() - 1)]
		var potential_f := mean + rng.randfn(0.0, POTENTIAL_SPREAD)
		if rng.randf() < RARE_CHANCE:
			potential_f += RARE_BOOST
		var potential := clampi(roundi(potential_f), 1, 99)
		var current := clampf(float(potential) / 5.0 * START_FRACTION, 1.0, 20.0)
		var attributes := {}
		for a in Generator.ATTRIBUTES:
			attributes[a] = clampi(roundi(current + rng.randfn(0.0, ATTRIBUTE_SPREAD)), 1, 20)
		var build: String = Training.BUILDS[rng.randi_range(0, Training.BUILDS.size() - 1)]
		var prospect := Training.new_player_state("%s-Y%d-%02d" % [club.get("id", "CLUB"), year, n + 1],
			position, INTAKE_AGE, attributes, potential, build, rng.randi_range(1, 20))
		prospect["name"] = pname["name"]
		prospect["first"] = pname["first"]
		prospect["last"] = pname["last"]
		prospect["club_id"] = club.get("id", "")
		prospect["personality"] = PERSONALITIES[rng.randi_range(0, PERSONALITIES.size() - 1)]
		prospects.append(prospect)
	return prospects


## Age group for an age: U9 to U21 by age (younger than 9 is U9), older than 21 is the reserve.
static func group_for_age(age: int) -> String:
	if age > 21:
		return RESERVE
	return "U%d" % clampi(age, 9, 21)


## Splits prospects into age groups, strongest first, capped at SQUAD_LIMIT per group.
## Returns {"groups": {group: Array}, "surplus": Array} where surplus are the prospects who do not fit.
static func build_squads(prospects: Array) -> Dictionary:
	var groups := {}
	for g in GROUPS:
		groups[g] = []
	groups[RESERVE] = []
	for p in prospects:
		groups[group_for_age(int(p["age"]))].append(p)
	var surplus := []
	for g in groups:
		var list: Array = groups[g]
		list.sort_custom(func(a, b): return _stronger(a, b))
		if list.size() > SQUAD_LIMIT:
			surplus.append_array(list.slice(SQUAD_LIMIT))
			groups[g] = list.slice(0, SQUAD_LIMIT)
	return {"groups": groups, "surplus": surplus}


## Plays one full year of training for each prospect (52 weeks, using the club's facilities and coaching),
## then ages them by one year. Prospects aged RELEASE_AGE or more with low potential are released.
## Returns {"prospects": kept, "released": released}.
static func develop_year(prospects: Array, club: Dictionary, world_seed: int, year: int) -> Dictionary:
	var kept := []
	var released := []
	for p in prospects:
		var s: Dictionary = p.duplicate(true)
		var age := int(s["age"])
		var minutes := 0.0 if age < RELEASE_AGE else 0.3
		var week := {
			"focus": Training.default_focus(s["position"]),
			"intensity": "normal",
			"minutes": minutes,
			"facilities": _club_value(club, "academy", 1, 5),
			"coach": _club_value(club, "coaching", 1, 20),
		}
		for w in 52:
			s = Training.weekly_update(s, week, world_seed, year * 52 + w)["state"]
		s = Training.age_one_year(s)
		if int(s["age"]) >= RELEASE_AGE and int(s["potential"]) < RELEASE_POTENTIAL:
			released.append(s)
		else:
			kept.append(s)
	return {"prospects": kept, "released": released}


## Average of the 18 attributes on the 1 to 20 scale, times 5: the same scale as an overall (roughly 1 to 99).
static func overall_estimate(attributes: Dictionary) -> float:
	var total := 0.0
	for a in Generator.ATTRIBUTES:
		total += clampf(float(attributes.get(a, 10)), 1.0, 20.0)
	return total / Generator.ATTRIBUTES.size() * 5.0


## A prospect is ready for the first team at PROMOTE_AGE or older, when his overall is near the team's.
static func ready_for_first_team(prospect: Dictionary, first_team_overall: float) -> bool:
	return int(prospect["age"]) >= PROMOTE_AGE \
		and overall_estimate(prospect["attributes"]) >= first_team_overall - PROMOTE_MARGIN


## Promotes up to max_promotions ready prospects, strongest first. Returns {"promoted", "remaining"}.
static func promote(prospects: Array, first_team_overall: float, max_promotions := MAX_PROMOTIONS) -> Dictionary:
	var ready := []
	var remaining := []
	for p in prospects:
		if ready_for_first_team(p, first_team_overall):
			ready.append(p)
		else:
			remaining.append(p)
	ready.sort_custom(func(a, b): return _stronger_overall(a, b))
	var promoted := ready.slice(0, max_promotions)
	remaining.append_array(ready.slice(max_promotions))
	return {"promoted": promoted, "remaining": remaining}


static func _stronger(a: Dictionary, b: Dictionary) -> bool:
	if int(a["potential"]) != int(b["potential"]):
		return int(a["potential"]) > int(b["potential"])
	return str(a["id"]) < str(b["id"])


static func _stronger_overall(a: Dictionary, b: Dictionary) -> bool:
	var oa := overall_estimate(a["attributes"])
	var ob := overall_estimate(b["attributes"])
	if oa != ob:
		return oa > ob
	return str(a["id"]) < str(b["id"])


static func _club_value(club: Dictionary, key: String, lo: int, hi: int) -> int:
	return clampi(int(club.get(key, CLUB_DEFAULTS[key])), lo, hi)
