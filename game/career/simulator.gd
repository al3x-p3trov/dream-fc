extends RefCounted
## Simulates a match between two squads. Pure data, no nodes, deterministic from a seed.
## Load with preload("res://career/simulator.gd").
##
##   var result := Simulator.simulate(
##       {"id": "ENG-1-01", "squad": home_squad, "formation": "4-3-3"},
##       {"id": "ENG-1-02", "squad": away_squad}, 1234)
##
## "Quick" and "detailed" matches share one core, so the same seed gives the same
## score, scorers, cards, injuries and ratings; detailed only adds team and player stats.

const Ratings := preload("res://career/ratings.gd")
const Positions := preload("res://career/positions.gd")

## Slot positions of each formation (same names as scripts/formations.gd). Keeper first.
const FORMATIONS := {
	"4-4-2": ["GK", "RB", "CB", "CB", "LB", "RM", "CM", "CM", "LM", "ST", "ST"],
	"4-3-3": ["GK", "RB", "CB", "CB", "LB", "CM", "CDM", "CM", "RW", "ST", "LW"],
	"4-2-3-1": ["GK", "RB", "CB", "CB", "LB", "CDM", "CDM", "RM", "CAM", "LM", "ST"],
}
const DEFAULT_FORMATION := "4-3-3"

## How much each slot counts for [attack, midfield, defence].
const ROLE := {
	"GK": [0.0, 0.0, 0.0], "RB": [0.2, 0.3, 0.85], "LB": [0.2, 0.3, 0.85], "CB": [0.0, 0.1, 1.0],
	"CDM": [0.1, 0.8, 0.7], "CM": [0.35, 1.0, 0.35], "CAM": [0.7, 0.8, 0.1], "RM": [0.55, 0.7, 0.3],
	"LM": [0.55, 0.7, 0.3], "RW": [0.9, 0.3, 0.1], "LW": [0.9, 0.3, 0.1], "ST": [1.0, 0.1, 0.0],
}
## Total weights of an average formation. More than this in a line is a bonus, less a penalty.
const ROLE_AVERAGE := [3.9, 4.6, 4.9]
const SHAPE_BONUS := 1.1

## Relative chance of scoring, assisting and being booked, by slot.
const GOAL_WEIGHT := {"GK": 0.0, "RB": 0.5, "LB": 0.5, "CB": 0.55, "CDM": 0.6, "CM": 1.1,
	"CAM": 2.0, "RM": 1.6, "LM": 1.6, "RW": 2.6, "LW": 2.6, "ST": 4.0}
const ASSIST_WEIGHT := {"GK": 0.1, "RB": 1.3, "LB": 1.3, "CB": 0.4, "CDM": 1.0, "CM": 2.0,
	"CAM": 3.2, "RM": 2.6, "LM": 2.6, "RW": 2.6, "LW": 2.6, "ST": 1.4}
const CARD_WEIGHT := {"GK": 0.2, "RB": 1.2, "LB": 1.2, "CB": 1.5, "CDM": 1.8, "CM": 1.3,
	"CAM": 0.8, "RM": 0.9, "LM": 0.9, "RW": 0.7, "LW": 0.7, "ST": 0.8}
const PASS_WEIGHT := {"GK": 0.6, "RB": 1.1, "LB": 1.1, "CB": 1.2, "CDM": 1.4, "CM": 1.5,
	"CAM": 1.2, "RM": 0.9, "LM": 0.9, "RW": 0.7, "LW": 0.7, "ST": 0.5}
const TACKLE_MEAN := {"GK": 0.0, "RB": 2.0, "LB": 2.0, "CB": 1.8, "CDM": 2.6, "CM": 1.9,
	"CAM": 1.0, "RM": 1.3, "LM": 1.3, "RW": 0.8, "LW": 0.8, "ST": 0.5}

## Goal model, calibrated in tests/season_test.gd to about 2.6 goals a match.
const HOME_GOALS := 1.90
const AWAY_GOALS := 1.48
const STRENGTH_SLOPE := 0.047
const MAX_SUBS := 5


## One player ready for matches. Built once, reused for every match of the season.
class Man:
	var id: String
	var position: String
	var overall: int
	var finishing: float
	var passing: float
	var tackling: float


## The XI and bench of one side for one match.
class Team:
	var id: String
	var formation: String
	var xi: Array = []      # Man per slot
	var slots: Array = []   # slot position per XI index
	var ovr: PackedFloat32Array = PackedFloat32Array()  # overall in that slot
	var bench: Array = []   # Man
	var attack := 0.0
	var midfield := 0.0
	var defence := 0.0
	var keeper := 0.0


## Overall of a generator or imported player: "overall" if it has one, otherwise the
## position weights of ratings.gd over the attributes the player actually has.
static func overall_of(player: Dictionary) -> int:
	if player.has("overall"):
		return int(player["overall"])
	var table: Dictionary = Ratings.WEIGHTS[player["position"]]
	var attributes: Dictionary = player["attributes"]
	var total := 0.0
	var weight_sum := 0.0
	for attribute in table:
		if attributes.has(attribute):
			var weight: float = table[attribute]
			total += weight * float(attributes[attribute])
			weight_sum += weight
	if weight_sum == 0.0:
		return 50
	return clampi(roundi(total / weight_sum * 5.0), 1, 99)


static func make_roster(squad: Array) -> Array:
	var roster := []
	for player in squad:
		var man := Man.new()
		var attributes: Dictionary = player.get("attributes", {})
		man.id = player["id"]
		man.position = player["position"]
		man.overall = overall_of(player)
		man.finishing = attributes.get("finishing", 10)
		man.passing = attributes.get("passing", 10)
		man.tackling = attributes.get("tackling", 10)
		roster.append(man)
	return roster


## Picks the XI and bench. 'out' holds ids of injured or banned players.
## 'lineup' may give 11 ids in slot order; missing or unavailable ones are filled automatically.
static func make_team(team_id: String, roster: Array, formation := DEFAULT_FORMATION,
		out := {}, lineup := []) -> Team:
	var team := Team.new()
	team.id = team_id
	team.formation = formation if FORMATIONS.has(formation) else DEFAULT_FORMATION
	team.slots = FORMATIONS[team.formation]
	var free := []
	for man in roster:
		if not out.has(man.id):
			free.append(man)
	if free.size() < 11:
		free = roster.duplicate()
	free.sort_custom(func(a, b): return a.overall > b.overall or (a.overall == b.overall and a.id < b.id))
	team.xi.resize(11)
	team.ovr.resize(11)
	for i in mini(lineup.size(), 11):
		for man in free:
			if man.id == lineup[i]:
				team.xi[i] = man
				free.erase(man)
				break
	# Specialists first: everyone in his own position, then the best fit for what is left.
	for i in 11:
		if team.xi[i] != null:
			continue
		for man in free:
			if man.position == team.slots[i]:
				team.xi[i] = man
				free.erase(man)
				break
	for i in 11:
		if team.xi[i] != null:
			continue
		var best: Man = null
		var best_score := -1.0
		for man in free:
			var score: float = man.overall * _familiarity(man.position, team.slots[i])
			if score > best_score:
				best = man
				best_score = score
		team.xi[i] = best
		free.erase(best)
	for i in 11:
		team.ovr[i] = team.xi[i].overall * _familiarity(team.xi[i].position, team.slots[i])
	# Bench: a keeper, then the best of the rest.
	for man in free:
		if man.position == "GK":
			team.bench.append(man)
			break
	for man in free:
		if team.bench.size() >= 9:
			break
		if man.position != "GK":
			team.bench.append(man)
	_set_strength(team)
	return team


static var _familiarity_cache := {}


static func _familiarity(from: String, to: String) -> float:
	if from == to:
		return 1.0
	var key := from + to
	var value: float = _familiarity_cache.get(key, -1.0)
	if value < 0.0:
		value = Positions.classify(from, to)["factor"]
		_familiarity_cache[key] = value
	return value


static func _set_strength(team: Team) -> void:
	var total := [0.0, 0.0, 0.0]
	var weight := [0.0, 0.0, 0.0]
	for i in 11:
		var role: Array = ROLE[team.slots[i]]
		for line in 3:
			total[line] += role[line] * team.ovr[i]
			weight[line] += role[line]
	team.attack = total[0] / weight[0] + (weight[0] - ROLE_AVERAGE[0]) * SHAPE_BONUS
	team.midfield = total[1] / weight[1] + (weight[1] - ROLE_AVERAGE[1]) * SHAPE_BONUS
	team.defence = total[2] / weight[2] + (weight[2] - ROLE_AVERAGE[2]) * SHAPE_BONUS
	team.keeper = team.ovr[0]


## Expected goals of 'team' against 'other'.
static func expected_goals(team: Team, other: Team, at_home: bool, neutral := false) -> float:
	var push: float = team.attack * 0.6 + team.midfield * 0.4
	var stop: float = other.defence * 0.55 + other.keeper * 0.2 + other.midfield * 0.25
	var control: float = team.midfield - other.midfield
	var base := HOME_GOALS if at_home else AWAY_GOALS
	if neutral:
		base = (HOME_GOALS + AWAY_GOALS) * 0.5
	return clampf(base * exp(STRENGTH_SLOPE * (push - stop) + 0.006 * control), 0.12, 5.5)


## home and away: {"id", "squad": [player], "formation" (optional), "out" (optional {id: true}),
## "lineup" (optional 11 ids)}. opts: "detailed" (default true), "knockout", "neutral".
static func simulate(home: Dictionary, away: Dictionary, match_seed: int, opts := {}) -> Dictionary:
	var teams := []
	for side in [home, away]:
		teams.append(make_team(side["id"], make_roster(side["squad"]),
			side.get("formation", DEFAULT_FORMATION), side.get("out", {}), side.get("lineup", [])))
	return play(teams[0], teams[1], match_seed, opts)


## The match itself, between two prepared teams. Result:
## {"home", "away", "score": [h, a], "extra_time", "penalties": [] or [h, a], "winner": 0, 1 or -1,
##  "events" (in time order when detailed): [{"minute", "type": "goal"/"yellow"/"red"/"injury"/"sub", "side", "player",
##              goal: "assist" (may be ""), "penalty"; sub: "on"; injury: "days"}],
##  "players": {id: {"side", "position", "started", "minutes", "goals", "assists", "yellow", "red",
##              "rating", detailed also "shots", "on_target", "passes", "passes_done", "tackles", "saves"}},
##  "motm": id, detailed also "stats": {"possession", "shots", "on_target", "xg", "corners", "fouls"} as [h, a]}
static func play(home: Team, away: Team, match_seed: int, opts := {}) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = match_seed
	var teams := [home, away]
	var knockout: bool = opts.get("knockout", false)
	var neutral: bool = opts.get("neutral", false)
	var players := {}
	var events := []
	# Each side: [man, slot position, overall in slot, from minute, to minute, record]
	var sides := [[], []]
	for s in 2:
		var team: Team = teams[s]
		for i in 11:
			_field(sides[s], players, s, team.xi[i], team.slots[i], team.ovr[i], 0, true)

	var reds := [0.0, 0.0]  # share of the match played a man short
	for s in 2:
		_discipline(rng, s, sides[s], events, reds)
	for s in 2:
		_changes(rng, s, teams[s], sides[s], players, events)

	var lambda := [expected_goals(home, away, true, neutral), expected_goals(away, home, false, neutral)]
	for s in 2:
		lambda[s] *= (1.0 - 0.35 * reds[s]) * (1.0 + 0.3 * reds[1 - s])
	var score := [0, 0]
	for s in 2:
		var goals := mini(_poisson(rng, lambda[s]), 9)
		for g in goals:
			_goal(rng, s, sides[s], events, rng.randi_range(1, 93))
		score[s] = goals

	var extra_time := false
	var penalties := []
	if knockout and score[0] == score[1]:
		extra_time = true
		for s in 2:
			for man in sides[s]:
				if man[4] == 90:
					man[4] = 120
					man[5]["minutes"] = 120 - man[3]
			var goals := _poisson(rng, lambda[s] / 3.2)
			for g in goals:
				_goal(rng, s, sides[s], events, rng.randi_range(94, 120))
			score[s] += goals
		if score[0] == score[1]:
			penalties = _shootout(rng, home, away)
	var winner := -1
	if score[0] != score[1]:
		winner = 0 if score[0] > score[1] else 1
	elif not penalties.is_empty():
		winner = 0 if penalties[0] > penalties[1] else 1

	var motm := _rate(rng, sides, score)
	if opts.get("detailed", true):
		events.sort_custom(func(a, b): return a["minute"] < b["minute"])
	var result := {
		"home": home.id, "away": away.id, "score": score, "extra_time": extra_time,
		"penalties": penalties, "winner": winner, "events": events, "players": players, "motm": motm,
	}
	if opts.get("detailed", true):
		result["stats"] = _detail(rng, teams, sides, score, lambda)
	return result


static func _field(side: Array, players: Dictionary, s: int, man: Man, slot: String,
		ovr: float, minute: int, started: bool) -> void:
	var record := {"side": s, "position": slot, "started": started, "minutes": 90 - minute,
		"goals": 0, "assists": 0, "yellow": 0, "red": 0, "rating": 0.0}
	players[man.id] = record
	side.append([man, slot, ovr, minute, 90, record])


static func _discipline(rng: RandomNumberGenerator, s: int, side: Array, events: Array, reds: Array) -> void:
	var yellows := mini(_poisson(rng, 1.75), 6)
	for n in yellows:
		var man = _pick(rng, side, CARD_WEIGHT, 0, -1)
		if man == null:
			continue
		var minute := rng.randi_range(8, 90)
		var record: Dictionary = man[5]
		if record["yellow"] == 0:
			record["yellow"] = 1
			events.append({"minute": minute, "type": "yellow", "side": s, "player": man[0].id})
		elif rng.randf() < 0.25:
			# Second yellow.
			record["yellow"] = 2
			_send_off(s, man, maxi(minute, 45), events, reds)
	if rng.randf() < 0.045:
		var man = _pick(rng, side, CARD_WEIGHT, 0, -1)
		if man != null and man[5]["red"] == 0:
			_send_off(s, man, rng.randi_range(10, 90), events, reds)


static func _send_off(s: int, man: Array, minute: int, events: Array, reds: Array) -> void:
	man[4] = minute
	man[5]["minutes"] = minute
	man[5]["red"] = 1
	reds[s] += (90 - minute) / 90.0
	events.append({"minute": minute, "type": "red", "side": s, "player": man[0].id})


## Substitutions, including the replacement of an injured player.
static func _changes(rng: RandomNumberGenerator, s: int, team: Team, side: Array,
		players: Dictionary, events: Array) -> void:
	var bench := team.bench.duplicate()
	var used := 0
	if rng.randf() < 0.17:
		var index := rng.randi_range(0, 10)
		var man: Array = side[index]
		if man[5]["red"] == 0:
			var minute := rng.randi_range(5, 88)
			var roll := rng.randf()
			var days := rng.randi_range(5, 14)
			if roll > 0.92:
				days = rng.randi_range(90, 220)
			elif roll > 0.65:
				days = rng.randi_range(21, 60)
			events.append({"minute": minute, "type": "injury", "side": s, "player": man[0].id, "days": days})
			if _replace(s, side, players, events, bench, index, minute):
				used += 1
			else:
				man[4] = minute
				man[5]["minutes"] = minute
	var planned := rng.randi_range(3, MAX_SUBS) - used
	for n in planned:
		var index := rng.randi_range(1, 10)
		var man: Array = side[index]
		if man[4] != 90 or man[3] != 0:
			continue
		_replace(s, side, players, events, bench, index, rng.randi_range(55, 87))


static func _replace(s: int, side: Array, players: Dictionary, events: Array,
		bench: Array, index: int, minute: int) -> bool:
	var man: Array = side[index]
	var slot: String = man[1]
	var best: Man = null
	var best_score := -1.0
	for candidate in bench:
		if (candidate.position == "GK") != (slot == "GK"):
			continue
		var score: float = candidate.overall * _familiarity(candidate.position, slot)
		if score > best_score:
			best = candidate
			best_score = score
	if best == null:
		return false
	bench.erase(best)
	man[4] = minute
	man[5]["minutes"] = minute
	_field(side, players, s, best, slot, best_score, minute, false)
	events.append({"minute": minute, "type": "sub", "side": s, "player": man[0].id, "on": best.id})
	return true


## Random player on the pitch at 'minute' (0 for any), weighted by slot, never 'skip'.
## With 'skill' 1 finishing counts, with 2 passing.
static func _pick(rng: RandomNumberGenerator, side: Array, table: Dictionary, minute: int,
		skill: int, skip = null) -> Variant:
	var weights := PackedFloat32Array()
	weights.resize(side.size())
	var total := 0.0
	for i in side.size():
		var man: Array = side[i]
		if man == skip or (minute > 0 and (minute < man[3] or (minute > man[4] and man[4] < 90))):
			continue
		var weight: float = table[man[1]]
		if skill == 1:
			weight *= man[0].finishing * man[0].finishing * man[2] * 0.0001
		elif skill == 2:
			weight *= man[0].passing * man[0].passing * man[2] * 0.0001
		weights[i] = weight
		total += weight
	if total <= 0.0:
		return null
	var roll := rng.randf() * total
	for i in side.size():
		roll -= weights[i]
		if roll <= 0.0 and weights[i] > 0.0:
			return side[i]
	return null


static func _goal(rng: RandomNumberGenerator, s: int, side: Array, events: Array, minute: int) -> void:
	var scorer = _pick(rng, side, GOAL_WEIGHT, minute, 1)
	if scorer == null:
		return
	scorer[5]["goals"] += 1
	var event := {"minute": minute, "type": "goal", "side": s, "player": scorer[0].id,
		"assist": "", "penalty": false}
	var roll := rng.randf()
	if roll < 0.08:
		event["penalty"] = true
	elif roll < 0.80:
		var helper = _pick(rng, side, ASSIST_WEIGHT, minute, 2, scorer)
		if helper != null:
			helper[5]["assists"] += 1
			event["assist"] = helper[0].id
	events.append(event)


static func _shootout(rng: RandomNumberGenerator, home: Team, away: Team) -> Array:
	var chance := [clampf(0.76 - (away.keeper - home.attack) * 0.003, 0.6, 0.9),
		clampf(0.76 - (home.keeper - away.attack) * 0.003, 0.6, 0.9)]
	var score := [0, 0]
	for kick in 5:
		for s in 2:
			if rng.randf() < chance[s]:
				score[s] += 1
	var round_no := 0
	while score[0] == score[1]:
		var a: bool = rng.randf() < chance[0]
		var b: bool = rng.randf() < chance[1]
		score[0] += int(a)
		score[1] += int(b)
		round_no += 1
		if round_no > 30 and score[0] == score[1]:
			score[rng.randi_range(0, 1)] += 1
	return score


static func _rate(rng: RandomNumberGenerator, sides: Array, score: Array) -> String:
	var motm := ""
	var best := -1.0
	for s in 2:
		var side: Array = sides[s]
		var average := 0.0
		for man in side:
			average += man[2]
		average /= side.size()
		var diff: int = score[s] - score[1 - s]
		var team_bonus := clampf(diff * 0.18, -0.7, 0.7)
		var conceded: int = score[1 - s]
		for man in side:
			var record: Dictionary = man[5]
			var rating: float = 6.45 + team_bonus + (man[2] - average) * 0.025 + rng.randfn(0.0, 0.4)
			rating += record["goals"] * 0.9 + record["assists"] * 0.55
			if man[1] in ["GK", "CB", "RB", "LB"]:
				rating += 0.45 if conceded == 0 else -0.12 * conceded
			rating -= record["red"] * 1.4 + record["yellow"] * 0.15
			# Short cameos stay close to average.
			if record["minutes"] < 30:
				rating = lerpf(6.3, rating, 0.6)
			rating = clampf(snappedf(rating, 0.1), 3.0, 10.0)
			record["rating"] = rating
			if rating > best:
				best = rating
				motm = man[0].id
	return motm


static func _detail(rng: RandomNumberGenerator, teams: Array, sides: Array, score: Array, lambda: Array) -> Dictionary:
	var home: Team = teams[0]
	var away: Team = teams[1]
	var share := clampf(0.5 + (home.midfield - away.midfield) * 0.008 + rng.randfn(0.0, 0.035), 0.3, 0.7)
	var possession := roundi(share * 100.0)
	var stats := {"possession": [possession, 100 - possession], "shots": [0, 0], "on_target": [0, 0],
		"xg": [0.0, 0.0], "corners": [0, 0], "fouls": [0, 0]}
	for s in 2:
		var side: Array = sides[s]
		var shots: int = score[s] + _poisson(rng, 4.0 + lambda[s] * 5.0)
		var on_target: int = score[s] + roundi((shots - score[s]) * clampf(rng.randfn(0.28, 0.08), 0.05, 0.6))
		stats["shots"][s] = shots
		stats["on_target"][s] = on_target
		stats["xg"][s] = snappedf(maxf(0.05, lambda[s] * 0.7 + score[s] * 0.3 + rng.randfn(0.0, 0.2)), 0.01)
		stats["corners"][s] = _poisson(rng, shots * 0.4)
		stats["fouls"][s] = _poisson(rng, 11.0)
		var team_passes: float = 900.0 * (share if s == 0 else 1.0 - share)
		var pass_total := 0.0
		for man in side:
			pass_total += PASS_WEIGHT[man[1]] * man[5]["minutes"]
			var record: Dictionary = man[5]
			record["shots"] = record["goals"]
			record["on_target"] = record["goals"]
			record["saves"] = 0
		for man in side:
			var record: Dictionary = man[5]
			var passes := roundi(team_passes * PASS_WEIGHT[man[1]] * record["minutes"] / pass_total)
			var accuracy := clampf(0.6 + man[0].passing * 0.013 + rng.randfn(0.0, 0.04), 0.4, 0.96)
			record["passes"] = passes
			record["passes_done"] = roundi(passes * accuracy)
			record["tackles"] = _poisson(rng, TACKLE_MEAN[man[1]] * record["minutes"] / 90.0
				* (0.5 + man[0].tackling / 24.0))
		for n in shots - score[s]:
			var shooter = _pick(rng, side, GOAL_WEIGHT, rng.randi_range(1, 90), 1)
			if shooter != null:
				shooter[5]["shots"] += 1
				if n < on_target - score[s]:
					shooter[5]["on_target"] += 1
	for s in 2:
		var saves: int = stats["on_target"][1 - s] - score[1 - s]
		# The keeper who played longest gets the saves.
		var keeper = null
		for man in sides[s]:
			if man[1] == "GK" and (keeper == null or man[5]["minutes"] > keeper[5]["minutes"]):
				keeper = man
		if keeper != null:
			keeper[5]["saves"] = saves
	return stats


static func _poisson(rng: RandomNumberGenerator, mean: float) -> int:
	var limit := exp(-mean)
	var product := rng.randf()
	var count := 0
	while product > limit and count < 60:
		product *= rng.randf()
		count += 1
	return count
