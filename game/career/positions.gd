extends RefCounted
## Position familiarity and retraining, pure logic. No nodes, no UI.
## Load with preload("res://career/positions.gd").
##
## classify(from, to) gives the tier of every pair of positions:
##   same     100% of overall, 0 months
##   slight   90%, 1 month          (listed pairs, e.g. CM to CAM)
##   little   75%, 3 months         (listed pairs, e.g. CB to CDM)
##   far      50%, 4 to 12 months   (everything else outfield)
##   keeper   50%, 36 months        (outfield to GK, or GK to outfield)
## Far months: 4, plus 2 per line crossed beyond the first, plus 2 for changing side, capped at 12.
##
## While a player trains, the penalty shrinks linearly to nothing at the tier's month count.

const Ratings := preload("res://career/ratings.gd")

const TIER_SAME := "same"
const TIER_SLIGHT := "slight"
const TIER_LITTLE := "little"
const TIER_FAR := "far"
const TIER_KEEPER := "keeper"
const TIER_UNKNOWN := "unknown"

## Factor and months for the fixed tiers. Far is worked out per pair.
const TIER_RULES := {
	"same": {"factor": 1.0, "months": 0},
	"slight": {"factor": 0.9, "months": 1},
	"little": {"factor": 0.75, "months": 3},
	"keeper": {"factor": 0.5, "months": 36},
}

## Pitch line: 1 defence, 2 midfield, 3 attack. Goalkeepers are not on a line.
const LINE := {
	"RB": 1, "LB": 1, "CB": 1,
	"CDM": 2, "CM": 2, "CAM": 2, "RM": 2, "LM": 2,
	"RW": 3, "LW": 3, "ST": 3,
}

## Side: -1 left, 0 centre, 1 right.
const SIDE := {
	"LB": -1, "LM": -1, "LW": -1,
	"CB": 0, "CDM": 0, "CM": 0, "CAM": 0, "ST": 0,
	"RB": 1, "RM": 1, "RW": 1,
}

## Unordered pairs that are close enough for the slight and little tiers.
## Any outfield pair not listed here is far.
const SLIGHT_PAIRS := [
	["CM", "CAM"], ["CDM", "CM"], ["CM", "RM"], ["CM", "LM"],
	["RM", "RW"], ["LM", "LW"], ["RM", "LM"], ["RW", "LW"],
	["RB", "RM"], ["LB", "LM"],
]
const LITTLE_PAIRS := [
	["CB", "CDM"], ["RB", "LB"], ["CB", "RB"], ["CB", "LB"],
	["CAM", "RM"], ["CAM", "LM"], ["CDM", "CAM"],
	["CAM", "ST"], ["RW", "ST"], ["LW", "ST"],
]


## Tier, familiarity factor (0 to 1) and months to learn for playing 'to' while the natural position is 'from'.
## Returns {"tier": String, "factor": float, "months": int}.
static func classify(from: String, to: String) -> Dictionary:
	if not (Ratings.POSITIONS.has(from) and Ratings.POSITIONS.has(to)):
		push_error("unknown position pair: %s to %s" % [from, to])
		return {"tier": TIER_UNKNOWN, "factor": 0.0, "months": 0}
	if from == to:
		return _fixed(TIER_SAME)
	if from == "GK" or to == "GK":
		return _fixed(TIER_KEEPER)
	if _listed(SLIGHT_PAIRS, from, to):
		return _fixed(TIER_SLIGHT)
	if _listed(LITTLE_PAIRS, from, to):
		return _fixed(TIER_LITTLE)
	var extra_lines := maxi(absi(LINE[from] - LINE[to]) - 1, 0)
	var side_change := 2 if SIDE[from] * SIDE[to] < 0 else 0
	var months := clampi(4 + 2 * extra_lines + side_change, 4, 12)
	return {"tier": TIER_FAR, "factor": 0.5, "months": months}


## Familiarity factor after 'months_trained' months of training, shrinking linearly to 1.0.
static func factor_after(from: String, to: String, months_trained: float) -> float:
	var c: Dictionary = classify(from, to)
	if c["tier"] == TIER_UNKNOWN:
		return 0.0
	var months: int = c["months"]
	if months == 0:
		return 1.0
	var progress := clampf(months_trained / float(months), 0.0, 1.0)
	return lerpf(float(c["factor"]), 1.0, progress)


## Whole months the retraining takes from zero.
static func months_to_learn(from: String, to: String) -> int:
	return classify(from, to)["months"]


## Months still to go, never negative.
static func months_remaining(from: String, to: String, months_trained: float) -> float:
	return maxf(0.0, float(months_to_learn(from, to)) - months_trained)


static func is_learned(from: String, to: String, months_trained: float) -> bool:
	return months_remaining(from, to, months_trained) <= 0.0


## The overall a player plays at in a position: his overall times the familiarity factor, rounded.
static func effective_overall(overall: int, from: String, to: String, months_trained := 0.0) -> int:
	return roundi(overall * factor_after(from, to, months_trained))


static func _fixed(tier: String) -> Dictionary:
	var rule: Dictionary = TIER_RULES[tier]
	return {"tier": tier, "factor": float(rule["factor"]), "months": int(rule["months"])}


static func _listed(pairs: Array, a: String, b: String) -> bool:
	for pair in pairs:
		if (pair[0] == a and pair[1] == b) or (pair[0] == b and pair[1] == a):
			return true
	return false
