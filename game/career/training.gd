extends RefCounted
## Weekly training, fatigue, injuries and position retraining. Pure data logic, no nodes.
## Load with preload("res://career/training.gd").
##
## A player is a Dictionary "state":
##   {"id", "position", "age", "build" ("lean", "average", "stocky"), "potential" (1 to 99),
##    "injury_proneness" (1 to 20, hidden), "attributes" {18 keys from generator.gd, 1 to 20},
##    "fatigue" (0 to 100), "injury_weeks" (weeks still out), "progress" {attribute: float},
##    "retraining" ({} or {"from", "to", "months"})}
## A week is a Dictionary "week": {"focus", "intensity", "minutes" (0 to 1, share of match time),
##    "facilities" (1 to 5), "coach" (1 to 20)}. Missing or unknown values get defaults.
##
## weekly_update() never changes its input. It returns {"state": new_state, "report": {...}}.
## The same seed, week index and player id always give the same result.
##
## Growth: each week an attribute moves a fraction of a point toward the ceiling set by the
## potential (potential / 5, so 99 is 19.8 on the 1 to 20 scale). Fractions build up in
## "progress" until a whole point is gained or lost. Growth is biggest when young and stops at 30.

const Generator := preload("res://career/generator.gd")
const Ratings := preload("res://career/ratings.gd")
const Positions := preload("res://career/positions.gd")

const WEEKS_PER_MONTH := 4.0
const DEFAULT_PRONENESS := 10
const BUILDS := ["lean", "average", "stocky"]

## Attributes that a focus trains. "rest" trains nothing.
const FOCUS_ATTRIBUTES := {
	"attack": ["finishing", "off_the_ball", "composure", "heading"],
	"passing": ["passing", "vision", "first_touch", "dribbling"],
	"defence": ["tackling", "marking", "positioning", "heading"],
	"physical": ["pace", "acceleration", "stamina", "strength", "agility"],
	"goalkeeping": ["handling", "reflexes", "positioning", "composure"],
	"rest": [],
}
const FOCUSES := ["attack", "passing", "defence", "physical", "goalkeeping", "rest"]

## Growth, fatigue and injury multipliers per intensity.
const INTENSITY := {
	"light": {"growth": 0.7, "fatigue": 0.5, "injury": 0.6},
	"normal": {"growth": 1.0, "fatigue": 1.0, "injury": 1.0},
	"hard": {"growth": 1.3, "fatigue": 1.6, "injury": 1.8},
}

## Lean players tire more slowly. Stocky players are not penalised here: they win challenges instead.
const BUILD_FATIGUE := {"lean": 0.85, "average": 1.0, "stocky": 1.0}

const PHYSICAL := ["pace", "acceleration", "stamina", "strength", "agility"]

const BASE_GROWTH := 0.03        # points per week, before multipliers
const MATCH_GROWTH := 0.5        # extra per week at full match time
const OTHER_TRAINING_SHARE := 0.2  # non-focus attributes still get this share of training
const PHYSICAL_DECLINE := 0.004  # per week, per year over 29 (age 30 gives 0.004)
const TECHNICAL_DECLINE := 0.002 # per week, per year over 32 (age 33 gives 0.002)
const BASE_INJURY := 0.002       # chance per week for a proneness of 10, normal intensity
const MAX_INJURY_WEEKS := 6
const FATIGUE_TRAINING := 10.0   # fatigue per week of normal training
const FATIGUE_MATCH := 12.0      # fatigue per week at full match time
const RECOVERY := 20.0           # fatigue recovered per week
const RECOVERY_REST := 35.0      # fatigue recovered per week on rest focus, or when injured


## Random number generator from the seed and some integers. Same inputs, same numbers.
static func make_rng(world_seed: int, parts: Array) -> RandomNumberGenerator:
	var h: int = 1469598103
	for v in [world_seed] + parts:
		h = posmod(h * 31 + posmod(int(v), 2147483647) + 7, 2147483647)
	var rng := RandomNumberGenerator.new()
	rng.seed = h
	return rng


## Highest attribute value a player with this potential can reach, on the 1 to 20 scale.
static func potential_ceiling(potential: int) -> float:
	return clampf(float(potential) / 5.0, 1.0, 20.0)


## Share of normal growth at each age: fast when young, none from 31.
static func age_growth_factor(age: int) -> float:
	if age <= 16:
		return 1.5
	if age <= 18:
		return 1.3
	if age <= 21:
		return 1.0
	if age <= 25:
		return 0.7
	if age <= 29:
		return 0.35
	if age <= 30:
		return 0.1
	return 0.0


## A fresh player state. Missing attributes default to 10, values are clamped to 1 to 20.
static func new_player_state(id: String, position: String, age: int, attributes: Dictionary,
		potential: int, build := "average", injury_proneness := DEFAULT_PRONENESS) -> Dictionary:
	var attrs := {}
	var progress := {}
	for a in Generator.ATTRIBUTES:
		attrs[a] = clampi(int(attributes.get(a, 10)), 1, 20)
		progress[a] = 0.0
	return {
		"id": id,
		"position": position,
		"age": age,
		"build": build if BUILDS.has(build) else "average",
		"potential": clampi(potential, 1, 99),
		"injury_proneness": clampi(injury_proneness, 1, 20),
		"attributes": attrs,
		"fatigue": 0.0,
		"injury_weeks": 0,
		"progress": progress,
		"retraining": {},
	}


## Same player one year older. Training and decline are applied week by week, not here.
static func age_one_year(state: Dictionary) -> Dictionary:
	var s: Dictionary = state.duplicate(true)
	s["age"] = int(s["age"]) + 1
	return s


static func is_injured(state: Dictionary) -> bool:
	return int(state.get("injury_weeks", 0)) > 0


## Plays one training week. Returns {"state": new_state, "report": {...}}.
## report: {"injured" (out this week), "new_injury", "changes" {attribute: whole points gained or lost}, "fatigue"}.
static func weekly_update(state: Dictionary, week: Dictionary, world_seed: int, week_index: int) -> Dictionary:
	var s: Dictionary = state.duplicate(true)
	var w := _week(week)
	var rng := make_rng(world_seed, [week_index, str(s.get("id", "")).hash()])
	var inten: Dictionary = INTENSITY[w["intensity"]]
	var resting: bool = w["focus"] == "rest"
	var age: int = int(s["age"])
	var fatigue: float = float(s["fatigue"])
	var prone := float(s.get("injury_proneness", DEFAULT_PRONENESS))
	var build_factor: float = BUILD_FATIGUE.get(s.get("build", "average"), 1.0)
	var report := {"injured": false, "new_injury": false, "changes": {}, "fatigue": 0.0}

	# Injury: a player who is out does not train or play. Otherwise a new one may happen.
	var out := false
	var new_injury := false
	if int(s["injury_weeks"]) > 0:
		out = true
		s["injury_weeks"] = int(s["injury_weeks"]) - 1
	else:
		var chance := BASE_INJURY * (prone / DEFAULT_PRONENESS) * float(inten["injury"]) \
			* (1.0 + fatigue / 50.0) * (1.0 + float(w["minutes"]))
		if rng.randf() < chance:
			out = true
			new_injury = true
			var weeks := rng.randi_range(1, MAX_INJURY_WEEKS) + (1 if w["intensity"] == "hard" else 0)
			s["injury_weeks"] = weeks - 1  # this week is the first one out
	report["injured"] = out
	report["new_injury"] = new_injury

	# Fatigue: training and matches add load, rest and recovery take it away.
	var gain := 0.0
	if not out:
		if not resting:
			gain += FATIGUE_TRAINING * float(inten["fatigue"])
		gain += FATIGUE_MATCH * float(w["minutes"])
		gain *= build_factor
	var recovery := RECOVERY_REST if (resting or out) else RECOVERY
	fatigue = clampf(fatigue + gain - recovery, 0.0, 100.0)
	s["fatigue"] = fatigue
	report["fatigue"] = fatigue

	# Attributes: training and match time push up, age pulls physical and technical ones down.
	var attrs: Dictionary = s["attributes"]
	var progress: Dictionary = s["progress"]
	var before: Dictionary = attrs.duplicate()
	var ceiling := potential_ceiling(int(s["potential"]))
	var age_factor := age_growth_factor(age)
	var environment := (0.8 + 0.1 * float(w["facilities"])) * (0.8 + 0.02 * float(w["coach"])) \
		* (1.0 - fatigue / 200.0)
	var focus_list: Array = FOCUS_ATTRIBUTES[w["focus"]]
	for a in Generator.ATTRIBUTES:
		var delta := 0.0
		if not out:
			var train := 0.0
			if not resting:
				train = float(inten["growth"]) if focus_list.has(a) else OTHER_TRAINING_SHARE * float(inten["growth"])
			delta += BASE_GROWTH * age_factor * environment * (train + MATCH_GROWTH * float(w["minutes"]))
		if age >= 30 and PHYSICAL.has(a):
			delta -= PHYSICAL_DECLINE * float(age - 29)
		elif age >= 33:
			delta -= TECHNICAL_DECLINE * float(age - 32)
		var p: float = float(progress[a]) + delta
		var value: int = int(attrs[a])
		if p >= 1.0:
			if float(value) < ceiling:
				value += 1
				p -= 1.0
			else:
				p = minf(p, 0.99)  # no banking growth above the ceiling
		elif p <= -1.0:
			if value > 1:
				value -= 1
				p += 1.0
			else:
				p = maxf(p, -0.99)
		attrs[a] = value
		progress[a] = p
	for a in Generator.ATTRIBUTES:
		if attrs[a] != before[a]:
			report["changes"][a] = int(attrs[a]) - int(before[a])

	# Position retraining: a month is 4 weeks of normal (non-rest, healthy) training.
	var r: Dictionary = s["retraining"]
	if not r.is_empty() and not out and not resting:
		if not Positions.is_learned(r["from"], r["to"], float(r["months"])):
			r["months"] = float(r["months"]) + 1.0 / WEEKS_PER_MONTH

	return {"state": s, "report": report}


## Starts retraining a player to a new position. Returns the state unchanged if the move is not
## valid (unknown position, or the same position). Only one retraining at a time: a new one replaces it.
static func start_retraining(state: Dictionary, to: String) -> Dictionary:
	var s: Dictionary = state.duplicate(true)
	var from: String = s["position"]
	if not (Ratings.POSITIONS.has(from) and Ratings.POSITIONS.has(to)) or from == to:
		return s
	s["retraining"] = {"from": from, "to": to, "months": 0.0}
	return s


## Progress of the current retraining. Inactive when there is none.
## Returns {"active", "from", "to", "tier", "months_trained", "months_to_learn", "months_left", "learned", "factor"}.
static func retraining_status(state: Dictionary) -> Dictionary:
	var r: Dictionary = state.get("retraining", {})
	if r.is_empty():
		return {"active": false, "from": "", "to": "", "tier": "", "months_trained": 0.0,
			"months_to_learn": 0, "months_left": 0.0, "learned": false, "factor": 1.0}
	var from: String = r["from"]
	var to: String = r["to"]
	var months: float = float(r["months"])
	return {
		"active": true,
		"from": from,
		"to": to,
		"tier": Positions.classify(from, to)["tier"],
		"months_trained": months,
		"months_to_learn": Positions.months_to_learn(from, to),
		"months_left": Positions.months_remaining(from, to, months),
		"learned": Positions.is_learned(from, to, months),
		"factor": Positions.factor_after(from, to, months),
	}


## Training focus a coach would pick for a position when the player has no plan of his own.
static func default_focus(position: String) -> String:
	if position == "GK":
		return "goalkeeping"
	if position in ["RB", "LB", "CB", "CDM"]:
		return "defence"
	if position in ["ST", "RW", "LW"]:
		return "attack"
	return "passing"


static func _week(week: Dictionary) -> Dictionary:
	var focus: String = week.get("focus", "passing")
	if not FOCUS_ATTRIBUTES.has(focus):
		focus = "passing"
	var intensity: String = week.get("intensity", "normal")
	if not INTENSITY.has(intensity):
		intensity = "normal"
	return {
		"focus": focus,
		"intensity": intensity,
		"minutes": clampf(float(week.get("minutes", 0.0)), 0.0, 1.0),
		"facilities": clampi(int(week.get("facilities", 3)), 1, 5),
		"coach": clampi(int(week.get("coach", 10)), 1, 20),
	}
