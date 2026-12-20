extends RefCounted
## Transfer market maths: player value and wage, staged deals, contract talks,
## clauses, loans and transfer windows. Pure data, no nodes.
##
## Money is whole euros (int). Nothing here changes its inputs: every function
## returns a new dictionary. A deal is deterministic: the same player, clubs and
## seed always play out the same way.
##
## Deal stages: club_talks (fee) -> player_talks (wage, years) -> medical -> signed,
## and collapsed at any point. Free agents (seller_id "") start at player_talks.
##
## Usage (from a test or the game):
##   const Market := preload("res://career/market.gd")
##   var value: int = Market.player_value(player)
##   var deal: Dictionary = Market.start_deal(player, "BUYER", "SELLER", 42, 30000000)
##   deal = Market.club_offer(deal, 12000000)

const Ratings := preload("res://career/ratings.gd")

const STAGE_CLUB := "club_talks"
const STAGE_PLAYER := "player_talks"
const STAGE_MEDICAL := "medical"
const STAGE_SIGNED := "signed"
const STAGE_COLLAPSED := "collapsed"

const MONEY_STEP := 1000
const WAGE_STEP := 10                           ## fine enough that low wages still rise with overall
const LEAGUE_FACTOR := [1.0, 0.75, 0.55, 0.4]   ## by league level 1 to 4
const VALUE_BASE := 10000.0                     ## value of an overall-40 player, level 1, age 27
const VALUE_GROWTH := 1.17                      ## value multiplies by this per overall point
const WAGE_BASE := 500.0                        ## weekly wage of an overall-40 player
const WAGE_GROWTH := 1.12                       ## weekly wage multiplies by this per overall point
const PEAK_AGE := 27
const ASK_MIN := 1.05                           ## seller's first ask: value x 1.05 to 1.30
const ASK_MAX := 1.30
const AMBITION_MIN := 0.95                      ## player's wage demand: wage x 0.95 to 1.25
const AMBITION_MAX := 1.25
const INSULT_RATIO := 0.5                       ## an offer below this share of value ends talks at once
const MAX_CLUB_ROUNDS := 3
const MAX_PLAYER_ROUNDS := 3
const MIN_YEARS := 1
const MAX_YEARS := 5
const AGENT_FEE_MAX_SHARE := 0.10               ## agent fee at most 10% of total salary
const RELEASE_MULT := 2.5                       ## release clause = value x 2.5
const RELEASE_MIN_YEARS := 2                    ## clauses need at least 2 years left
const LOAN_FEE_SHARE := 0.05                    ## loan fee for a full year, share of value
const LOAN_MAX_MONTHS := 12
const SEASON_WEEKS := 52
const SUMMER_WINDOW := [0, 6]                   ## season weeks, inclusive; last week is deadline day
const WINTER_WINDOW := [22, 23]


## Overall used for value and wage: the stored overall, or worked out from attributes.
static func current_overall(player: Dictionary) -> int:
	if player.has("overall"):
		return clampi(int(player["overall"]), 1, 99)
	if player.has("attributes"):
		return Ratings.fm_overall(player["attributes"], str(player.get("position", "CM")))
	return 40


## Overall pulled toward potential for young players (up to half the gap at 19, none from 27).
static func expected_overall(overall: int, potential: int, age: int) -> float:
	var youth: float = clampf(float(PEAK_AGE - age) / 8.0, 0.0, 1.0)
	var gap: float = maxf(0.0, float(potential - overall))
	return float(overall) + gap * youth * 0.5


## Value multiplier by age: flat to 29, then falling; steep from 33.
static func age_factor(age: int) -> float:
	var f: float = 1.0
	if age > 29 and age <= 32:
		f = 1.0 - 0.06 * float(age - 29)
	elif age > 32:
		f = 0.82 - 0.12 * float(age - 32)
	return maxf(0.05, f)


## Value multiplier by years left on the contract: 0.8 for one year, 1.2 for five.
static func contract_factor(years: int) -> float:
	return 0.7 + 0.1 * float(clampi(years, 0, MAX_YEARS))


static func league_factor(level: int) -> float:
	return LEAGUE_FACTOR[clampi(level, 1, LEAGUE_FACTOR.size()) - 1]


## Market value in euros. Zero when the contract has run out (a free agent).
## Player keys: overall or attributes+position, potential, age, contract_years, league_level.
static func player_value(player: Dictionary) -> int:
	var years: int = int(player.get("contract_years", 3))
	if years <= 0:
		return 0
	var overall: int = current_overall(player)
	var potential: int = int(player.get("potential", overall))
	var age: int = int(player.get("age", 27))
	var level: int = int(player.get("league_level", 1))
	var expected: float = expected_overall(overall, potential, age)
	var raw: float = VALUE_BASE * pow(VALUE_GROWTH, expected - 40.0)
	raw *= age_factor(age) * contract_factor(years) * league_factor(level)
	return maxi(MONEY_STEP, _round_money(raw))


## Weekly wage in euros, from the current overall and league level.
static func weekly_wage(player: Dictionary) -> int:
	var overall: int = current_overall(player)
	var level: int = int(player.get("league_level", 1))
	var raw: float = WAGE_BASE * pow(WAGE_GROWTH, float(overall) - 40.0) * league_factor(level)
	return maxi(WAGE_STEP, _round_step(raw, WAGE_STEP))


## Release clause in euros, or 0 when there is none (contract under 2 years, or no value).
static func release_clause(player: Dictionary) -> int:
	if int(player.get("contract_years", 3)) < RELEASE_MIN_YEARS:
		return 0
	var value: int = player_value(player)
	if value <= 0:
		return 0
	return _round_money(float(value) * RELEASE_MULT)


## Starts a deal. seller_id "" means a free agent: no fee, straight to player talks.
## buyer_budget is the most the buying club can pay in fee.
static func start_deal(player: Dictionary, buyer_id: String, seller_id: String,
		deal_seed: int, buyer_budget: int) -> Dictionary:
	var rng := _rng(deal_seed)
	var value: int = player_value(player)
	var ask := 0
	if seller_id != "":
		var mult: float = rng.randf_range(ASK_MIN, ASK_MAX)
		ask = maxi(MONEY_STEP, _round_money(float(value) * mult))
	var demand: Dictionary = _player_demand(player, rng)
	return {
		"stage": STAGE_PLAYER if seller_id == "" else STAGE_CLUB,
		"result": "",
		"reason": "",
		"player_id": str(player.get("id", "")),
		"buyer_id": buyer_id,
		"seller_id": seller_id,
		"value": value,
		"buyer_budget": buyer_budget,
		"ask": ask,
		"fee": 0,
		"club_rounds": 0,
		"player_rounds": 0,
		"demand_wage": int(demand["wage"]),
		"demand_years": int(demand["years"]),
		"contract": {},
		"instalments": [],
	}


## Buyer offers a fee. Met or beaten: agreed, on to player talks. Lower: the seller counters
## halfway, or walks away after MAX_CLUB_ROUNDS offers, or at once for an insulting offer.
## An offer over the buyer's budget is refused and does not use a round.
static func club_offer(deal: Dictionary, amount: int) -> Dictionary:
	var d: Dictionary = deal.duplicate(true)
	if str(d["stage"]) != STAGE_CLUB:
		return _note(d, "wrong_stage")
	if amount > int(d["buyer_budget"]):
		return _note(d, "over_budget")
	d["club_rounds"] = int(d["club_rounds"]) + 1
	var ask: int = int(d["ask"])
	if amount >= ask:
		return _agree_fee(d, amount, "accepted")
	if float(amount) < INSULT_RATIO * float(int(d["value"])):
		return _collapse(d, "insulted")
	if int(d["club_rounds"]) >= MAX_CLUB_ROUNDS:
		return _collapse(d, "walked_away")
	var counter: int = clampi(_round_money((float(amount) + float(ask)) / 2.0), amount + 1, ask)
	d["ask"] = counter
	return _note(d, "counter")


## Buyer pays a release clause (from release_clause). No talks; refused if over budget.
static func use_release_clause(deal: Dictionary, clause: int) -> Dictionary:
	var d: Dictionary = deal.duplicate(true)
	if str(d["stage"]) != STAGE_CLUB:
		return _note(d, "wrong_stage")
	if clause <= 0:
		return _note(d, "no_clause")
	if clause > int(d["buyer_budget"]):
		return _note(d, "over_budget")
	return _agree_fee(d, clause, "release_clause")


## Buyer or seller ends the deal.
static func walk_away(deal: Dictionary, reason: String = "buyer_walked_away") -> Dictionary:
	var d: Dictionary = deal.duplicate(true)
	if str(d["stage"]) == STAGE_SIGNED or str(d["stage"]) == STAGE_COLLAPSED:
		return _note(d, "already_over")
	return _collapse(d, reason)


## Player's side of the contract. wage is per week, years is the length, signing_bonus is
## paid up front and counts toward the wage (bonus / years a week). agent_fee is the agent's cost.
## The player wants a wage (demand_wage) and a length (at least demand_years - 1).
static func player_offer(deal: Dictionary, wage: int, years: int,
		signing_bonus: int, agent_fee: int) -> Dictionary:
	var d: Dictionary = deal.duplicate(true)
	if str(d["stage"]) != STAGE_PLAYER:
		return _note(d, "wrong_stage")
	d["player_rounds"] = int(d["player_rounds"]) + 1
	if wage < 0 or signing_bonus < 0 or agent_fee < 0:
		return _refuse_player(d, "bad_terms")
	if years < MIN_YEARS or years > MAX_YEARS:
		return _refuse_player(d, "bad_length")
	var min_years: int = maxi(MIN_YEARS, int(d["demand_years"]) - 1)
	if years < min_years:
		return _refuse_player(d, "too_short")
	var total_salary: int = wage * years
	if float(agent_fee) > AGENT_FEE_MAX_SHARE * float(total_salary):
		return _refuse_player(d, "agent_fee_too_high")
	var effective: int = wage + signing_bonus / years
	if effective < int(d["demand_wage"]):
		return _refuse_player(d, "wage_too_low")
	d["contract"] = {"wage": wage, "years": years, "signing_bonus": signing_bonus, "agent_fee": agent_fee}
	d["stage"] = STAGE_MEDICAL
	d["reason"] = "accepted"
	return d


## Medical. An injured player fails it. A passed medical signs the deal and sets the instalments.
static func resolve_medical(deal: Dictionary, player: Dictionary) -> Dictionary:
	var d: Dictionary = deal.duplicate(true)
	if str(d["stage"]) != STAGE_MEDICAL:
		return _note(d, "wrong_stage")
	if bool(player.get("injured", false)):
		return _collapse(d, "failed_medical")
	d["stage"] = STAGE_SIGNED
	d["result"] = "signed"
	d["reason"] = "signed"
	var years: int = int(d["contract"].get("years", 0))
	d["instalments"] = instalment_plan(int(d["fee"]), years)
	return d


static func is_over(deal: Dictionary) -> bool:
	return str(deal["stage"]) == STAGE_SIGNED or str(deal["stage"]) == STAGE_COLLAPSED


## Pays the fee in instalments: half up front, the rest split across the contract's years.
## The amounts always add up to the fee exactly. Each entry: {season_offset, amount}.
static func instalment_plan(fee: int, years: int, upfront_share: float = 0.5) -> Array:
	var plan: Array = []
	if fee <= 0:
		return plan
	if years <= 0:
		plan.append({"season_offset": 0, "amount": fee})
		return plan
	var upfront: int = roundi(float(fee) * upfront_share)
	plan.append({"season_offset": 0, "amount": upfront})
	var rest: int = fee - upfront
	var each: int = rest / years
	for i in range(1, years + 1):
		var amount: int = each
		if i == years:
			amount = rest - each * (years - 1)
		plan.append({"season_offset": i, "amount": amount})
	return plan


## A conditional payment. kind: "appearances", "goals" or "trophy" (for a trophy, threshold is 1).
static func make_add_on(amount: int, kind: String, threshold: int) -> Dictionary:
	return {"amount": amount, "kind": kind, "threshold": threshold}


## Paid in full once achieved reaches the threshold, otherwise nothing.
static func add_on_paid(add_on: Dictionary, achieved: int) -> int:
	if achieved >= int(add_on["threshold"]):
		return int(add_on["amount"])
	return 0


## Expected value of an add-on for a club that thinks it has this chance (0 to 1) of paying.
static func add_on_expected(add_on: Dictionary, chance: float) -> int:
	return _round_money(float(add_on["amount"]) * clampf(chance, 0.0, 1.0))


## Share of the seller's next fee, pct from 0 to 50.
static func sell_on_payment(next_fee: int, pct: int) -> int:
	return roundi(float(next_fee) * float(clampi(pct, 0, 50)) / 100.0)


## Buy-back price: the sale fee times multiplier, usable for until_years years.
static func buy_back_price(sale_fee: int, multiplier: float = 1.5, years: int = 2) -> Dictionary:
	return {"price": _round_money(float(sale_fee) * multiplier), "until_years": maxi(1, years)}


## Loan terms. The borrower pays the loan fee and wage_share_pct of the wage.
## option_price above 0 is an option to buy at that price. min_appearances is a playing-time clause.
static func loan_terms(player: Dictionary, months: int, wage_share_pct: int = 50,
		option_price: int = 0, min_appearances: int = 0) -> Dictionary:
	var ok: bool = months >= 1 and months <= LOAN_MAX_MONTHS
	var share: int = clampi(wage_share_pct, 0, 100)
	var value: int = player_value(player)
	var fee: int = 0
	if ok:
		fee = _round_money(float(value) * LOAN_FEE_SHARE * float(months) / 12.0)
	return {
		"ok": ok,
		"reason": "" if ok else "bad_length",
		"months": months,
		"fee": fee,
		"wage_share_pct": share,
		"weekly_wage": weekly_wage(player) * share / 100,
		"option_price": maxi(0, option_price),
		"min_appearances": maxi(0, min_appearances),
	}


## "summer", "winter" or "closed" for a week of the season (wraps every 52 weeks).
static func window_name(week: int) -> String:
	var w: int = posmod(week, SEASON_WEEKS)
	if w >= SUMMER_WINDOW[0] and w <= SUMMER_WINDOW[1]:
		return "summer"
	if w >= WINTER_WINDOW[0] and w <= WINTER_WINDOW[1]:
		return "winter"
	return "closed"


static func window_open(week: int) -> bool:
	return window_name(week) != "closed"


## True on the last week of either window.
static func is_deadline_day(week: int) -> bool:
	var w: int = posmod(week, SEASON_WEEKS)
	return w == SUMMER_WINDOW[1] or w == WINTER_WINDOW[1]


# ---- helpers ----

static func _player_demand(player: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var ambition: float = rng.randf_range(AMBITION_MIN, AMBITION_MAX)
	var age: int = int(player.get("age", 27))
	var years: int = 2
	if age <= 23:
		years = 5
	elif age <= 29:
		years = 4
	elif age <= 32:
		years = 3
	var wage: int = _round_step(float(weekly_wage(player)) * ambition, WAGE_STEP)
	return {"wage": wage, "years": years}


static func _agree_fee(d: Dictionary, fee: int, reason: String) -> Dictionary:
	d["fee"] = fee
	d["ask"] = fee
	d["stage"] = STAGE_PLAYER
	d["reason"] = reason
	return d


static func _refuse_player(d: Dictionary, reason: String) -> Dictionary:
	if int(d["player_rounds"]) >= MAX_PLAYER_ROUNDS:
		return _collapse(d, "player_refused")
	return _note(d, reason)


static func _collapse(d: Dictionary, reason: String) -> Dictionary:
	d["stage"] = STAGE_COLLAPSED
	d["result"] = "collapsed"
	d["reason"] = reason
	return d


static func _note(d: Dictionary, reason: String) -> Dictionary:
	d["reason"] = reason
	return d


static func _round_money(value: float) -> int:
	return _round_step(value, MONEY_STEP)


static func _round_step(value: float, step: int) -> int:
	return roundi(value / float(step)) * step


## Random number generator from a seed. Same seed, same numbers.
static func _rng(deal_seed: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = posmod(deal_seed, 2147483647)
	return rng
