extends RefCounted
## Pure rating maths: FM attributes (1 to 20) to a FIFA-style overall (1 to 99).
## No nodes, no UI. Load with preload("res://career/ratings.gd").
##
## Attributes are never changed here. The overall is derived from them, or,
## for real players with a FIFA overall, taken from FIFA and then moved by
## the same amount the FM-based overall moves as the player develops.

const ATTRIBUTES := [
	"finishing", "long_shots", "first_touch", "dribbling", "passing", "crossing",
	"heading", "tackling", "marking", "positioning", "decisions", "vision",
	"composure", "off_the_ball", "work_rate", "teamwork", "aggression", "pace",
	"acceleration", "stamina", "strength", "agility", "balance", "jumping",
	"reflexes", "handling", "one_on_ones", "aerial_reach", "kicking", "command_of_area",
]

const POSITIONS := ["GK", "RB", "LB", "CB", "CDM", "CM", "CAM", "RM", "LM", "RW", "LW", "ST"]

## Per-position weights in percent. Every table sums to 100.
## ST is the worked example from PLAN.md. The others are our judgement call.
const WEIGHTS := {
	"GK": {"reflexes": 25, "handling": 20, "one_on_ones": 15, "aerial_reach": 10,
		"command_of_area": 10, "kicking": 10, "positioning": 10},
	"RB": {"tackling": 15, "marking": 15, "positioning": 10, "pace": 10, "acceleration": 10,
		"stamina": 10, "crossing": 10, "passing": 5, "strength": 5, "work_rate": 5, "teamwork": 5},
	"LB": {"tackling": 15, "marking": 15, "positioning": 10, "pace": 10, "acceleration": 10,
		"stamina": 10, "crossing": 10, "passing": 5, "strength": 5, "work_rate": 5, "teamwork": 5},
	"CB": {"tackling": 20, "marking": 20, "heading": 15, "positioning": 10, "strength": 15,
		"jumping": 10, "aggression": 5, "composure": 5},
	"CDM": {"tackling": 15, "marking": 10, "positioning": 10, "passing": 15, "decisions": 10,
		"vision": 5, "work_rate": 10, "strength": 10, "aggression": 5, "stamina": 5, "teamwork": 5},
	"CM": {"passing": 20, "vision": 15, "stamina": 10, "decisions": 10, "first_touch": 10,
		"dribbling": 5, "tackling": 5, "work_rate": 10, "teamwork": 5, "composure": 5, "long_shots": 5},
	"CAM": {"passing": 15, "vision": 15, "dribbling": 15, "first_touch": 10, "off_the_ball": 10,
		"composure": 10, "long_shots": 10, "agility": 5, "balance": 5, "finishing": 5},
	"RM": {"crossing": 15, "dribbling": 15, "pace": 10, "acceleration": 10, "agility": 10,
		"passing": 10, "stamina": 10, "first_touch": 5, "vision": 5, "off_the_ball": 5, "work_rate": 5},
	"LM": {"crossing": 15, "dribbling": 15, "pace": 10, "acceleration": 10, "agility": 10,
		"passing": 10, "stamina": 10, "first_touch": 5, "vision": 5, "off_the_ball": 5, "work_rate": 5},
	"RW": {"dribbling": 15, "pace": 15, "acceleration": 15, "finishing": 10, "off_the_ball": 10,
		"crossing": 10, "agility": 5, "first_touch": 5, "composure": 5, "long_shots": 5, "balance": 5},
	"LW": {"dribbling": 15, "pace": 15, "acceleration": 15, "finishing": 10, "off_the_ball": 10,
		"crossing": 10, "agility": 5, "first_touch": 5, "composure": 5, "long_shots": 5, "balance": 5},
	"ST": {"finishing": 25, "composure": 15, "off_the_ball": 15, "pace": 15, "acceleration": 10,
		"first_touch": 10, "strength": 10},
}

## Used when a player has no value for an attribute.
const DEFAULT_ATTRIBUTE := 10
const MIN_OVERALL := 1
const MAX_OVERALL := 99


## Weighted average of the attributes for a position, on the 1 to 20 scale.
## Attribute values are clamped to 1 to 20 for the sum. The input dictionary is not changed.
static func weighted_average(attributes: Dictionary, position: String) -> float:
	if not WEIGHTS.has(position):
		push_error("no rating weights for position: %s" % position)
		return 0.0
	var table: Dictionary = WEIGHTS[position]
	var total := 0.0
	var weight_sum := 0.0
	for attribute in table:
		# Generated players carry fewer attributes: rate them on the ones they have.
		if not attributes.has(attribute):
			continue
		var weight: float = table[attribute]
		var value := clampf(float(attributes.get(attribute, DEFAULT_ATTRIBUTE)), 1.0, 20.0)
		total += weight * value
		weight_sum += weight
	return total / weight_sum if weight_sum > 0.0 else float(DEFAULT_ATTRIBUTE)


## Overall from attributes alone (FM-based): weighted average x 5, rounded, 1 to 99.
static func fm_overall(attributes: Dictionary, position: String) -> int:
	return clampi(roundi(weighted_average(attributes, position) * 5.0), MIN_OVERALL, MAX_OVERALL)


## The overall to show on the card.
## fifa_overall: the FIFA overall, or -1 when there is none. Then the FM-based overall is shown.
## baseline: the FM attributes when fifa_overall was taken. If empty, the current attributes are used,
## so the FIFA number is shown unchanged until the player develops.
## Development moves the shown overall by the same whole-point change as the FM-based overall.
static func shown_overall(attributes: Dictionary, position: String, fifa_overall := -1, baseline := {}) -> int:
	var fm_now := fm_overall(attributes, position)
	if fifa_overall < 0:
		return fm_now
	var base: Dictionary = baseline if not baseline.is_empty() else attributes
	var fm_then := fm_overall(base, position)
	return clampi(fifa_overall + fm_now - fm_then, MIN_OVERALL, MAX_OVERALL)
