extends RefCounted
## The running career: calendar, fixtures, tables, promotion, cups and player stats.
## Load with preload("res://career/season.gd").
##
## Everything that must be saved is in `state` (plain data only, see save.gd).
## The world and squads are rebuilt from the seed, so they are cached here, not saved.
##
##   var career = Season.create(12345, "ENG-4-01")
##   var fixture = career.user_fixture()
##   var step = career.play_next()            # or play_next(result_of_the_played_match)
##   if career.is_over(): var summary = career.end_season()

const Generator := preload("res://career/generator.gd")
const Simulator := preload("res://career/simulator.gd")

const STATE_VERSION := 1
const FIRST_YEAR := 2026
const DIVISION_SIZE := 20
const ROUNDS := 38
const CUP_ROUNDS := 7
const MOVED := 3  # clubs promoted and relegated between two levels
const UNPLAYED := 255
## A cup round is played on the Wednesday after this league round; the final after the last one.
const CUP_AFTER_ROUND := [3, 8, 13, 22, 27, 32, 38]
const CUP_NAMES := ["Round 1", "Round of 64", "Round of 32", "Round of 16", "Quarter-finals",
	"Semi-finals", "Final"]

## Columns of state["stats"][player_id].
enum {APPS, STARTS, MINUTES, GOALS, ASSISTS, YELLOWS, REDS, RATING10, MOTM, CLEAN_SHEETS,
	SHOTS, ON_TARGET, PASSES, PASSES_DONE, TACKLES, SAVES, STAT_COUNT}
const STAT_NAMES := ["apps", "starts", "minutes", "goals", "assists", "yellows", "reds", "rating_total_x10",
	"motm", "clean_sheets", "shots", "on_target", "passes", "passes_done", "tackles", "saves"]

var state := {}
var world := {}

var _clubs := {}     # club id -> club dictionary of the generated world
var _rosters := {}   # club id -> Array of Simulator.Man
var _teams := {}     # club id -> Simulator.Team with everyone available
var _fixtures := {}  # division key -> rounds -> [[home id, away id]]
var _calendar := []


# ---------------------------------------------------------------- setup

static func create(world_seed: int, user_club: String, year := FIRST_YEAR):
	var career = load("res://career/season.gd").new()
	career.state = {
		"version": STATE_VERSION, "seed": world_seed, "year": year, "season": 1,
		"user_club": user_club, "step": 0, "divisions": {}, "formations": {}, "lineup": [],
		"squads": {}, "history": [], "injured": {}, "banned": {},
	}
	career._build_world()
	for country in career.world["countries"]:
		var levels := []
		for league in country["leagues"]:
			levels.append(league["clubs"].map(func(club): return club["id"]))
		career.state["divisions"][country["code"]] = levels
	career._reset_season()
	return career


## Continues a career from a saved state (see save.gd).
static func from_state(saved: Dictionary):
	var career = load("res://career/season.gd").new()
	career.state = saved
	career._build_world()
	career._calendar = _build_calendar(saved["year"])
	return career


func _build_world() -> void:
	world = Generator.generate_world(state["seed"])
	for club in Generator.all_clubs(world):
		_clubs[club["id"]] = club


func _reset_season() -> void:
	state["step"] = 0
	state["results"] = {}
	state["stats"] = {}
	state["injured"] = {}
	state["banned"] = {}
	state["cups"] = {}
	_fixtures = {}
	_calendar = _build_calendar(state["year"])
	for code in state["divisions"]:
		for level in 4:
			var scores := PackedByteArray()
			scores.resize(ROUNDS * DIVISION_SIZE)  # 10 matches x 2 goals per round
			scores.fill(UNPLAYED)
			state["results"][_key(code, level)] = scores
		var entrants := []
		for level in 4:
			entrants.append_array(state["divisions"][code][level])
		var cup := {"round": 0, "alive": entrants, "byes": [], "ties": [], "played": [], "winner": ""}
		state["cups"][code] = cup
		_draw_cup(code)


# ---------------------------------------------------------------- calendar and fixtures

## Entries {"day", "type": "league" or "cup", "round" (from 0)}. A day is days since 1970-01-01.
func calendar() -> Array:
	return _calendar


static func _build_calendar(year: int) -> Array:
	var day := _day(year, 8, 8)
	while _weekday(day) != 6:
		day += 1
	var entries := []
	var cup_round := 0
	for round_no in ROUNDS:
		entries.append({"day": day, "type": "league", "round": round_no})
		if cup_round < CUP_ROUNDS and CUP_AFTER_ROUND[cup_round] == round_no + 1:
			var cup_day := day + 4 if round_no + 1 < ROUNDS else day + 7
			entries.append({"day": cup_day, "type": "cup", "round": cup_round})
			cup_round += 1
		day += 7
		if round_no == 18:
			day += 14  # winter break
	return entries


static func _day(year: int, month: int, day: int) -> int:
	return int(Time.get_unix_time_from_datetime_dict(
		{"year": year, "month": month, "day": day, "hour": 12, "minute": 0, "second": 0}) / 86400)


static func _weekday(day: int) -> int:
	return (day + 4) % 7  # 0 Sunday, 6 Saturday


static func date_string(day: int) -> String:
	return Time.get_date_string_from_unix_time(day * 86400)


func is_over() -> bool:
	return state["step"] >= _calendar.size()


## Day of the next matchday, or of the last one when the season is over.
func current_day() -> int:
	return _calendar[mini(state["step"], _calendar.size() - 1)]["day"]


## Double round-robin of one division (level 0 is the top): 38 rounds of 10 [home, away].
func fixtures(code: String, level: int) -> Array:
	var key := _key(code, level)
	if _fixtures.has(key):
		return _fixtures[key]
	var ids: Array = state["divisions"][code][level].duplicate()
	var rng := RandomNumberGenerator.new()
	rng.seed = _mix([state["seed"], state["year"], key.hash()])
	_shuffle(ids, rng)
	var first_half := []
	var n := ids.size()
	var ring := ids.slice(1)
	for round_no in n - 1:
		var order := [ids[0]] + ring
		var matches := []
		for i in n / 2:
			var a: String = order[i]
			var b: String = order[n - 1 - i]
			# Alternate so nobody gets long runs at home or away.
			var swap: bool = (round_no % 2 == 1) if i == 0 else (i % 2 == 1)
			matches.append([b, a] if swap else [a, b])
		first_half.append(matches)
		ring.push_front(ring.pop_back())
	var rounds := first_half.duplicate()
	for matches in first_half:
		rounds.append(matches.map(func(m): return [m[1], m[0]]))
	_fixtures[key] = rounds
	return rounds


## Result of a league fixture as [home goals, away goals], or [] if not played.
func league_score(code: String, level: int, round_no: int, match_no: int) -> Array:
	var scores: PackedByteArray = state["results"][_key(code, level)]
	var at := (round_no * 10 + match_no) * 2
	return [] if scores[at] == UNPLAYED else [scores[at], scores[at + 1]]


## Country code and level (0 to 3) of the division a club plays in now.
func division_of(club_id: String) -> Array:
	for code in state["divisions"]:
		for level in 4:
			if club_id in state["divisions"][code][level]:
				return [code, level]
	return []


func club(club_id: String) -> Dictionary:
	return _clubs.get(club_id, {})


## The user's match on the next matchday:
## {"day", "type", "round", "home", "away"}, or {} when there is none.
func user_fixture() -> Dictionary:
	if is_over():
		return {}
	var entry: Dictionary = _calendar[state["step"]]
	var user: String = state["user_club"]
	var division := division_of(user)
	if division.is_empty():
		return {}
	var matches: Array
	if entry["type"] == "league":
		matches = fixtures(division[0], division[1])[entry["round"]]
	else:
		matches = state["cups"][division[0]]["ties"]
	for m in matches:
		if m[0] == user or m[1] == user:
			return {"day": entry["day"], "type": entry["type"], "round": entry["round"],
				"home": m[0], "away": m[1]}
	return {}


# ---------------------------------------------------------------- squads

## Full player dictionaries of a club. Changed squads (transfers, growth) are kept in state.
func squad(club_id: String) -> Array:
	if state["squads"].has(club_id):
		return state["squads"][club_id]
	return Generator.generate_squad(state["seed"], _clubs[club_id])


## Replaces a squad; it is saved from then on.
func set_squad(club_id: String, players: Array) -> void:
	state["squads"][club_id] = players
	_rosters.erase(club_id)
	_teams.erase(club_id)


func formation(club_id: String) -> String:
	if state["formations"].has(club_id):
		return state["formations"][club_id]
	var names := Simulator.FORMATIONS.keys()
	return names[posmod(club_id.hash(), names.size())]


func set_formation(club_id: String, name: String) -> void:
	state["formations"][club_id] = name
	_teams.erase(club_id)


## Ids of the club's injured and banned players on a day.
func unavailable(club_id: String, day: int) -> Dictionary:
	var out := {}
	var hurt: Dictionary = state["injured"].get(club_id, {})
	for id in hurt:
		if hurt[id] > day:
			out[id] = true
	var banned: Dictionary = state["banned"].get(club_id, {})
	for id in banned:
		out[id] = true
	return out


## The team a club would field on a day.
func match_team(club_id: String, day: int):
	var out := {}
	if state["injured"].has(club_id) or state["banned"].has(club_id):
		out = unavailable(club_id, day)
	var is_user: bool = club_id == state["user_club"]
	if out.is_empty() and not is_user and _teams.has(club_id):
		return _teams[club_id]
	if not _rosters.has(club_id):
		_rosters[club_id] = Simulator.make_roster(squad(club_id))
	var team = Simulator.make_team(club_id, _rosters[club_id], formation(club_id), out,
		state["lineup"] if is_user else [])
	if out.is_empty() and not is_user:
		_teams[club_id] = team
	return team


# ---------------------------------------------------------------- playing

## The match the simulator would play for this fixture, without recording it.
func simulate_fixture(fixture: Dictionary, detailed := true) -> Dictionary:
	return _simulate(fixture["home"], fixture["away"], fixture["day"], fixture["type"] == "cup",
		fixture["type"] == "cup" and fixture["round"] == CUP_ROUNDS - 1, detailed)


func _simulate(home: String, away: String, day: int, knockout: bool, neutral: bool, detailed: bool) -> Dictionary:
	var match_seed := _mix([state["seed"], day, home.hash(), away.hash()])
	return Simulator.play(match_team(home, day), match_team(away, day), match_seed,
		{"detailed": detailed, "knockout": knockout, "neutral": neutral})


## Plays every match of the next matchday. The user's division and the user's cup tie are
## simulated in detail, the rest quickly. Pass the outcome of a match the user played, in the
## simulator's result shape, as user_result.
## Returns {"day", "type", "round", "matches": count, "user_match": result or {}}.
func play_next(user_result := {}) -> Dictionary:
	if is_over():
		return {}
	var entry: Dictionary = _calendar[state["step"]]
	var day: int = entry["day"]
	var user: String = state["user_club"]
	var summary := {"day": day, "type": entry["type"], "round": entry["round"],
		"matches": 0, "user_match": {}}
	_heal(day)
	if entry["type"] == "league":
		var round_no: int = entry["round"]
		for code in state["divisions"]:
			for level in 4:
				var detailed: bool = user in state["divisions"][code][level]
				var scores: PackedByteArray = state["results"][_key(code, level)]
				var matches: Array = fixtures(code, level)[round_no]
				for i in matches.size():
					var home: String = matches[i][0]
					var away: String = matches[i][1]
					var is_user := home == user or away == user
					var result: Dictionary = user_result if is_user and not user_result.is_empty() \
						else _simulate(home, away, day, false, false, detailed)
					_record(result, day)
					var at := (round_no * 10 + i) * 2
					scores[at] = result["score"][0]
					scores[at + 1] = result["score"][1]
					summary["matches"] += 1
					if is_user:
						summary["user_match"] = result
				state["results"][_key(code, level)] = scores
	else:
		for code in state["cups"]:
			var cup: Dictionary = state["cups"][code]
			var winners := []
			var played := []
			for tie in cup["ties"]:
				var home: String = tie[0]
				var away: String = tie[1]
				var is_user := home == user or away == user
				var result: Dictionary = user_result if is_user and not user_result.is_empty() \
					else _simulate(home, away, day, true, entry["round"] == CUP_ROUNDS - 1, is_user)
				_record(result, day)
				var winner: int = result["winner"]
				if winner < 0:
					winner = 0  # a played match must decide its ties; never leave one open
				winners.append(tie[winner])
				var penalties: Array = result.get("penalties", [])
				played.append([home, away, result["score"][0], result["score"][1],
					penalties[0] if penalties.size() == 2 else 0, penalties[1] if penalties.size() == 2 else 0])
				summary["matches"] += 1
				if is_user:
					summary["user_match"] = result
			cup["played"].append(played)
			cup["alive"] = cup["byes"] + winners
			cup["round"] += 1
			_draw_cup(code)
	state["step"] += 1
	return summary


## Plays on until the next matchday would be after `day` (holiday). Returns the matchdays played.
func play_until(day: int) -> int:
	var count := 0
	while not is_over() and _calendar[state["step"]]["day"] <= day:
		play_next()
		count += 1
	return count


## Sets the ties of the cup's current round. Round 1 cuts 80 clubs to 64: the 32 lowest play.
func _draw_cup(code: String) -> void:
	var cup: Dictionary = state["cups"][code]
	var alive: Array = cup["alive"].duplicate()
	cup["ties"] = []
	cup["byes"] = []
	if alive.size() < 2:
		cup["winner"] = alive[0] if alive.size() == 1 else ""
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = _mix([state["seed"], state["year"], code.hash(), cup["round"], 77])
	var power := 1
	while power * 2 <= alive.size():
		power *= 2
	var playing := alive
	if alive.size() > power:
		# alive is ordered top level first, so the byes go to the higher levels.
		var count := (alive.size() - power) * 2
		cup["byes"] = alive.slice(0, alive.size() - count)
		playing = alive.slice(alive.size() - count)
	_shuffle(playing, rng)
	for i in range(0, playing.size(), 2):
		cup["ties"].append([playing[i], playing[i + 1]])


## {"winner": id or "", "round": next round index, "ties": [[home, away]],
##  "played": per round [[home, away, home goals, away goals, home pens, away pens]]}
func cup(code: String) -> Dictionary:
	return state["cups"][code]


func _heal(day: int) -> void:
	var injured: Dictionary = state["injured"]
	for club_id in injured.keys():
		var hurt: Dictionary = injured[club_id]
		for id in hurt.keys():
			if hurt[id] <= day:
				hurt.erase(id)
		if hurt.is_empty():
			injured.erase(club_id)


## Adds a result to the season stats, injuries and suspensions.
func _record(result: Dictionary, day: int) -> void:
	var ids := [result["home"], result["away"]]
	# Bans already running are served by this match.
	for club_id in ids:
		if state["banned"].has(club_id):
			var banned: Dictionary = state["banned"][club_id]
			for id in banned.keys():
				banned[id] -= 1
				if banned[id] <= 0:
					banned.erase(id)
			if banned.is_empty():
				state["banned"].erase(club_id)
	var stats: Dictionary = state["stats"]
	var players: Dictionary = result.get("players", {})
	var motm: String = result.get("motm", "")
	for id in players:
		var p: Dictionary = players[id]
		var row = stats.get(id)
		if row == null:
			row = []
			row.resize(STAT_COUNT)
			row.fill(0)
			stats[id] = row
		row[APPS] += 1
		row[STARTS] += int(p["started"])
		row[MINUTES] += p["minutes"]
		row[GOALS] += p["goals"]
		row[ASSISTS] += p["assists"]
		row[RATING10] += roundi(p["rating"] * 10.0)
		if id == motm:
			row[MOTM] += 1
		if p["position"] == "GK" and p["minutes"] >= 60 and result["score"][1 - p["side"]] == 0:
			row[CLEAN_SHEETS] += 1
		if p["yellow"] > 0:
			row[YELLOWS] += p["yellow"]
			# A ban at every fifth yellow card.
			if p["yellow"] == 1 and p["red"] == 0 and row[YELLOWS] % 5 == 0:
				_ban(ids[p["side"]], id, 1)
		if p["red"] > 0:
			row[REDS] += 1
			_ban(ids[p["side"]], id, 1 if p["yellow"] >= 2 else 3)
		if p.has("passes"):
			row[SHOTS] += p["shots"]
			row[ON_TARGET] += p["on_target"]
			row[PASSES] += p["passes"]
			row[PASSES_DONE] += p["passes_done"]
			row[TACKLES] += p["tackles"]
			row[SAVES] += p["saves"]
	for event in result.get("events", []):
		if event["type"] == "injury":
			var club_id: String = ids[event["side"]]
			if not state["injured"].has(club_id):
				state["injured"][club_id] = {}
			state["injured"][club_id][event["player"]] = day + event["days"]


func _ban(club_id: String, id: String, matches: int) -> void:
	if not state["banned"].has(club_id):
		state["banned"][club_id] = {}
	state["banned"][club_id][id] = state["banned"][club_id].get(id, 0) + matches


# ---------------------------------------------------------------- tables and stats

## Sorted rows {"club", "played", "won", "drawn", "lost", "for", "against", "goal_difference",
## "points"}. Ties: points, goal difference, goals scored, wins, head-to-head points, then
## head-to-head goal difference, then club id.
func table(code: String, level: int) -> Array:
	var rows := {}
	for id in state["divisions"][code][level]:
		rows[id] = {"club": id, "played": 0, "won": 0, "drawn": 0, "lost": 0, "for": 0,
			"against": 0, "goal_difference": 0, "points": 0}
	var rounds := fixtures(code, level)
	var scores: PackedByteArray = state["results"][_key(code, level)]
	var meetings := {}  # "home|away" -> [home goals, away goals]
	for round_no in ROUNDS:
		for i in 10:
			var at := (round_no * 10 + i) * 2
			if scores[at] == UNPLAYED:
				continue
			var pair: Array = rounds[round_no][i]
			meetings[pair[0] + "|" + pair[1]] = [scores[at], scores[at + 1]]
			_add_to_row(rows[pair[0]], scores[at], scores[at + 1])
			_add_to_row(rows[pair[1]], scores[at + 1], scores[at])
	var sorted := rows.values()
	sorted.sort_custom(func(a, b): return _above(a, b, meetings))
	return sorted


static func _add_to_row(row: Dictionary, scored: int, conceded: int) -> void:
	row["played"] += 1
	row["for"] += scored
	row["against"] += conceded
	row["goal_difference"] += scored - conceded
	if scored > conceded:
		row["won"] += 1
		row["points"] += 3
	elif scored == conceded:
		row["drawn"] += 1
		row["points"] += 1
	else:
		row["lost"] += 1


static func _above(a: Dictionary, b: Dictionary, meetings: Dictionary) -> bool:
	for column in ["points", "goal_difference", "for", "won"]:
		if a[column] != b[column]:
			return a[column] > b[column]
	var points := 0  # a minus b over their two games
	var goals := 0
	for game in [[a["club"] + "|" + b["club"], 1], [b["club"] + "|" + a["club"], -1]]:
		if meetings.has(game[0]):
			var score: Array = meetings[game[0]]
			var diff: int = (score[0] - score[1]) * game[1]
			goals += diff
			points += signi(diff) * 3
	if points != 0:
		return points > 0
	if goals != 0:
		return goals > 0
	return a["club"] < b["club"]


## Season stats of one player, by STAT_NAMES, plus "average_rating".
func player_stats(id: String) -> Dictionary:
	var row = state["stats"].get(id)
	var out := {}
	for i in STAT_COUNT:
		out[STAT_NAMES[i]] = 0 if row == null else row[i]
	out["average_rating"] = 0.0 if row == null else snappedf(row[RATING10] / 10.0 / row[APPS], 0.01)
	return out


## Best players by a stat column (season.GOALS, ASSISTS ...), as [[player id, value]].
## Give club ids (for example a division) to limit the list.
func leaders(column: int, count := 10, club_ids := []) -> Array:
	var wanted := {}
	for id in club_ids:
		wanted[id] = true
	var list := []
	for id in state["stats"]:
		var value: int = state["stats"][id][column]
		if value > 0 and (wanted.is_empty() or wanted.has(club_of(id))):
			list.append([id, value])
	list.sort_custom(func(a, b): return a[1] > b[1] or (a[1] == b[1] and a[0] < b[0]))
	return list.slice(0, count)


## Generated player ids are "<club id>-NN".
static func club_of(player_id: String) -> String:
	return player_id.left(player_id.rfind("-"))


# ---------------------------------------------------------------- end of season

## Promotes and relegates, records history and starts the next season.
## Returns {"year", "champions": {key: id}, "cup_winners": {code: id}, "promoted": [ids],
## "relegated": [ids], "user_division": [code, level], "user_position", "top_scorer": [id, goals]}.
func end_season() -> Dictionary:
	if not is_over():
		return {}
	var user: String = state["user_club"]
	var division := division_of(user)
	var summary := {"year": state["year"], "champions": {}, "cup_winners": {}, "promoted": [],
		"relegated": [], "user_division": division, "user_position": 0, "top_scorer": []}
	var best := leaders(GOALS, 1)
	if not best.is_empty():
		summary["top_scorer"] = best[0]
	var next := {}
	for code in state["divisions"]:
		var order := []
		for level in 4:
			var ids := table(code, level).map(func(row): return row["club"])
			order.append(ids)
			summary["champions"][_key(code, level)] = ids[0]
			if not division.is_empty() and code == division[0] and level == division[1]:
				summary["user_position"] = ids.find(user) + 1
		summary["cup_winners"][code] = state["cups"][code]["winner"]
		var levels := []
		for level in 4:
			var ids: Array = order[level]
			var top := MOVED if level > 0 else 0
			var bottom := MOVED if level < 3 else 0
			var members := ids.slice(top, ids.size() - bottom)
			if level > 0:
				var down: Array = order[level - 1].slice(order[level - 1].size() - MOVED)
				members = down + members
				summary["relegated"].append_array(down)
			if level < 3:
				var up: Array = order[level + 1].slice(0, MOVED)
				members.append_array(up)
				summary["promoted"].append_array(up)
			levels.append(members)
		next[code] = levels
	state["divisions"] = next
	state["history"].append({"year": summary["year"], "user_division": division,
		"user_position": summary["user_position"], "champions": summary["champions"],
		"cup_winners": summary["cup_winners"], "top_scorer": summary["top_scorer"]})
	state["year"] += 1
	state["season"] += 1
	_reset_season()
	return summary


# ---------------------------------------------------------------- helpers

static func _key(code: String, level: int) -> String:
	return "%s%d" % [code, level + 1]


static func _mix(parts: Array) -> int:
	var h := 1469598103
	for v in parts:
		h = posmod(h * 1000003 + int(v) + 7, 9007199254740881)
	return h


static func _shuffle(list: Array, rng: RandomNumberGenerator) -> void:
	for i in range(list.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = list[i]
		list[i] = list[j]
		list[j] = tmp
