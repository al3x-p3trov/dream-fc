extends RefCounted
## Generates made-up clubs and players for the career mode. Pure data, no nodes.
##
## Everything is deterministic: the same world seed always gives the same world,
## and each club's squad is built on demand from the seed (generate_squad).
## Only the clubs are built up front (cheap); squads are lazy.
##
## Usage (from a test or the game):
##   const Generator = preload("res://career/generator.gd")
##   var world := Generator.generate_world(12345)
##   var squad := Generator.generate_squad(12345, Generator.all_clubs(world)[0])

const Names := preload("res://career/names.gd")

const LEVELS := 4
const CLUBS_PER_LEVEL := 20
const SQUAD_SIZE := 25

## Positions and how many of each a squad of 25 has.
const SQUAD_POSITIONS := [
	["GK", 3], ["RB", 2], ["LB", 2], ["CB", 4], ["CDM", 2], ["CM", 3],
	["CAM", 2], ["RM", 1], ["LM", 1], ["RW", 1], ["LW", 1], ["ST", 3],
]

## The 18 attributes, scale 1 to 20.
const ATTRIBUTES := [
	"finishing", "composure", "off_the_ball", "pace", "acceleration", "first_touch",
	"strength", "passing", "vision", "dribbling", "tackling", "marking", "positioning",
	"stamina", "agility", "heading", "handling", "reflexes",
]

## Reputation of a league level (1 is the top). Country offsets are added on top.
const LEVEL_REPUTATION := [78, 64, 50, 38]

## Strength offset per country, same order as Names.COUNTRIES. Stronger leagues first.
const COUNTRY_STRENGTH := [3, 2, 2, 2, 1, 0, 0, 0, -1, -2, -3]

## Typical height in cm and weight target per position group.
const POSITION_HEIGHT := {
	"GK": 188, "CB": 187, "CDM": 182, "ST": 182, "RB": 178, "LB": 178,
	"CM": 178, "CAM": 178, "RM": 175, "LM": 175, "RW": 175, "LW": 175,
}

## Attribute boosts per position, added to the player's base level.
const POSITION_BOOSTS := {
	"CB": {"tackling": 3, "marking": 3, "heading": 3, "strength": 2, "positioning": 2,
		"finishing": -3, "dribbling": -3, "pace": -1},
	"RB": {"marking": 2, "tackling": 2, "stamina": 2, "pace": 2, "passing": 1},
	"LB": {"marking": 2, "tackling": 2, "stamina": 2, "pace": 2, "passing": 1},
	"CDM": {"tackling": 2, "positioning": 2, "passing": 2, "strength": 2, "finishing": -2},
	"CM": {"passing": 2, "vision": 2, "stamina": 2, "first_touch": 2},
	"CAM": {"vision": 2, "passing": 2, "dribbling": 2, "first_touch": 2, "composure": 2, "tackling": -3},
	"RM": {"pace": 2, "acceleration": 2, "dribbling": 2, "agility": 2, "tackling": -2},
	"LM": {"pace": 2, "acceleration": 2, "dribbling": 2, "agility": 2, "tackling": -2},
	"RW": {"pace": 3, "acceleration": 3, "dribbling": 3, "agility": 2, "finishing": 1, "tackling": -3, "heading": -2},
	"LW": {"pace": 3, "acceleration": 3, "dribbling": 3, "agility": 2, "finishing": 1, "tackling": -3, "heading": -2},
	"ST": {"finishing": 3, "off_the_ball": 3, "positioning": 2, "heading": 2, "composure": 2,
		"tackling": -4, "marking": -4, "handling": -6, "reflexes": -6},
}

## Goalkeepers: these attributes are high, the rest of the outfield ones low.
const GK_HIGH := ["handling", "reflexes", "positioning", "composure"]


## Builds the whole league structure. Clubs only, no players yet.
## Returns {"seed": int, "countries": [ {"name", "code", "index", "leagues": [ {"level", "clubs": [...]} x4 ]} ]}.
## A club is {"id", "name", "country", "country_index", "level", "index", "reputation"}.
static func generate_world(world_seed: int) -> Dictionary:
	var world := {"seed": world_seed, "countries": []}
	for ci in Names.COUNTRIES.size():
		var data: Dictionary = Names.COUNTRIES[ci]
		var rng := _rng(world_seed, [ci, 0])
		var names := _club_names(data, rng)
		var country := {"name": data["name"], "code": data["code"], "index": ci, "leagues": []}
		for level in range(1, LEVELS + 1):
			var league := {"level": level, "clubs": []}
			for k in CLUBS_PER_LEVEL:
				var reputation: int = LEVEL_REPUTATION[level - 1] + COUNTRY_STRENGTH[ci] + rng.randi_range(-3, 3)
				league["clubs"].append({
					"id": "%s-%d-%02d" % [data["code"], level, k + 1],
					"name": names[(level - 1) * CLUBS_PER_LEVEL + k],
					"country": data["name"],
					"country_index": ci,
					"level": level,
					"index": k + 1,
					"reputation": reputation,
				})
			country["leagues"].append(league)
		world["countries"].append(country)
	return world


## Every club in the world, top level first within each country.
static func all_clubs(world: Dictionary) -> Array:
	var clubs := []
	for country in world["countries"]:
		for league in country["leagues"]:
			clubs.append_array(league["clubs"])
	return clubs


## Squad of 25 for one club, built from the seed. Same seed and club give the same squad.
## Each player: {"id", "name", "first", "last", "club_id", "position", "age", "height_cm",
## "weight_kg", "preferred_foot" ("left"/"right"), "attributes" {18 keys, 1 to 20}, "potential" (1 to 99)}.
static func generate_squad(world_seed: int, club: Dictionary) -> Array:
	var rng := _rng(world_seed, [club["country_index"], club["level"], club["index"], 1])
	var data: Dictionary = Names.COUNTRIES[club["country_index"]]
	var team_mean: float = 4.5 + club["reputation"] * 0.11
	var squad := []
	var number := 0
	for entry in SQUAD_POSITIONS:
		for n in entry[1]:
			number += 1
			squad.append(_player(rng, data, club, entry[0], team_mean, number))
	return squad


## Full name from the country's pools. Exposed for tests and the UI.
static func player_name(rng: RandomNumberGenerator, data: Dictionary) -> Dictionary:
	var first: String = data["first"][rng.randi_range(0, data["first"].size() - 1)]
	var last: String = data["last"][rng.randi_range(0, data["last"].size() - 1)]
	return {"first": first, "last": last, "name": first + " " + last}


static func _player(rng: RandomNumberGenerator, data: Dictionary, club: Dictionary,
		position: String, team_mean: float, number: int) -> Dictionary:
	var pname := player_name(rng, data)
	var age: int = clampi(roundi(rng.randfn(26.0, 4.5)), 16, 36)
	# Young players start lower, players past 30 decline.
	var age_adj: float = clampf((age - 16) * 0.12, 0.0, 1.3) - maxf(0.0, (age - 30) * 0.12)
	var quality: float = team_mean + rng.randfn(0.0, 1.6) + age_adj

	var attributes := {}
	var total := 0
	for attr in ATTRIBUTES:
		var boost := _boost(position, attr)
		var value := clampi(roundi(quality + boost + rng.randfn(0.0, 2.0)), 1, 20)
		attributes[attr] = value
		total += value
	var average := float(total) / ATTRIBUTES.size()

	# Potential: current level plus room for young players, on a 1 to 99 scale.
	var current := average * 5.0
	var bonus := maxf(0.0, 27.0 - age) * rng.randf_range(0.6, 1.6)
	var potential := clampi(roundi(current + bonus), clampi(roundi(current), 1, 99), 99)

	var height := clampi(roundi(POSITION_HEIGHT[position] + rng.randfn(0.0, 6.0)), 162, 206)
	var weight := clampi(roundi((height - 100) * 0.9 + rng.randfn(0.0, 5.0)), 58, 102)
	var left_chance := 0.25
	if position in ["LB", "LM", "LW"]:
		left_chance = 0.45
	elif position in ["RB", "RM", "RW"]:
		left_chance = 0.1
	var foot := "left" if rng.randf() < left_chance else "right"

	return {
		"id": "%s-%02d" % [club["id"], number],
		"name": pname["name"],
		"first": pname["first"],
		"last": pname["last"],
		"club_id": club["id"],
		"position": position,
		"age": age,
		"height_cm": height,
		"weight_kg": weight,
		"preferred_foot": foot,
		"attributes": attributes,
		"potential": potential,
	}


static func _boost(position: String, attr: String) -> float:
	if position == "GK":
		return 5.0 if attr in GK_HIGH else -5.0
	var table: Dictionary = POSITION_BOOSTS.get(position, {})
	return float(table.get(attr, 0))


## Club names: every (town, template) pair in shuffled order, so names never repeat in a country.
static func _club_names(data: Dictionary, rng: RandomNumberGenerator) -> Array:
	var pool := []
	for town in data["towns"]:
		for template in data["templates"]:
			pool.append(template % town)
	for i in range(pool.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = pool[i]
		pool[i] = pool[j]
		pool[j] = tmp
	return pool


## Random number generator from the world seed and some integers. Stable across runs.
static func _rng(world_seed: int, parts: Array) -> RandomNumberGenerator:
	var h: int = 1469598103
	for v in [world_seed] + parts:
		h = posmod(h * 31 + posmod(int(v), 2147483647) + 7, 2147483647)
	var rng := RandomNumberGenerator.new()
	rng.seed = h
	return rng
