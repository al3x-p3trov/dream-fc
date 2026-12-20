extends RefCounted
## Club finances: balance, wage budget, income from gates, TV and prizes, weekly costs.
## Pure data, no nodes. Money is whole euros (int).
##
## Nothing here changes its inputs: every function returns a new dictionary.
## Deterministic: attendance noise comes from week_seed, so the same inputs always give the same result.
##
## Usage (from a test or the game):
##   const Finance := preload("res://career/finance.gd")
##   var club: Dictionary = Finance.new_club({"level": 1, "reputation": 70, "capacity": 40000,
##       "ticket_price": 40, "balance": 50000000, "wage_budget": 400000, "transfer_budget": 60000000})
##   var result: Dictionary = Finance.play_week(club, 300000, 40000, true, "W", 7, 0)
##   club = result["club"]

const SEASON_WEEKS := 52
const LEVELS := 4
const CLUBS_PER_LEAGUE := 20
const TV_PER_SEASON := [60000000, 15000000, 4000000, 1000000]    ## by league level 1 to 4
const PRIZE_TOP := [30000000, 8000000, 3000000, 1000000]         ## league winner's prize; falls in a straight line to 0
const CUP_ROUND_PRIZE := 250000                                  ## per cup round won
const CUP_WINNER_BONUS := 2000000
const MATCHDAY_EXTRA := 6                                        ## euros per attendee on food and merchandise
const OVERDRAFT_LIMIT := 20000000                                ## how far the balance may fall below zero
const BASE_ATTENDANCE := 0.55                                    ## share of capacity before reputation and form
const ATTENDANCE_MIN := 0.3
const ATTENDANCE_MAX := 1.0
const FORM_WIN := 0.05
const FORM_LOSS := -0.05
const NOISE := 0.03                                              ## attendance varies by up to 3% either way, from the seed


## A club's finance record. Missing options take the defaults shown.
static func new_club(options: Dictionary) -> Dictionary:
	return {
		"level": clampi(int(options.get("level", 1)), 1, LEVELS),
		"reputation": clampi(int(options.get("reputation", 50)), 0, 100),
		"capacity": maxi(0, int(options.get("capacity", 20000))),
		"ticket_price": maxi(0, int(options.get("ticket_price", 30))),
		"balance": int(options.get("balance", 0)),
		"wage_budget": maxi(0, int(options.get("wage_budget", 100000))),
		"transfer_budget": maxi(0, int(options.get("transfer_budget", 0))),
		"upkeep": maxi(0, int(options.get("upkeep", 0))),
		"admin": maxi(0, int(options.get("admin", 10000))),
		"overdraft": maxi(0, int(options.get("overdraft", OVERDRAFT_LIMIT))),
	}


## People through the gate for one home match. form is "W", "D" or "L" (anything else counts as a draw).
static func attendance(capacity: int, reputation: int, form: String = "D", week_seed: int = 0) -> int:
	var form_mod: float = 0.0
	if form == "W":
		form_mod = FORM_WIN
	elif form == "L":
		form_mod = FORM_LOSS
	var rng := RandomNumberGenerator.new()
	rng.seed = posmod(week_seed, 2147483647)
	var noise: float = rng.randf_range(-NOISE, NOISE)
	var share: float = clampf(BASE_ATTENDANCE + float(reputation) / 300.0 + form_mod + noise,
		ATTENDANCE_MIN, ATTENDANCE_MAX)
	return roundi(float(capacity) * share)


## Ticket money plus matchday extras for a given attendance.
static func gate_income(attended: int, ticket_price: int) -> int:
	return attended * ticket_price + attended * MATCHDAY_EXTRA


## TV money for one week in a league level (paid across the season).
static func tv_weekly(level: int) -> int:
	return TV_PER_SEASON[clampi(level, 1, LEVELS) - 1] / SEASON_WEEKS


## League prize for a final position (1 is champion). Falls in a straight line to 0 at the bottom.
static func league_prize(level: int, position: int, clubs: int = CLUBS_PER_LEAGUE) -> int:
	if clubs < 2 or position < 1 or position > clubs:
		return 0
	var top: int = PRIZE_TOP[clampi(level, 1, LEVELS) - 1]
	return roundi(float(top) * float(clubs - position) / float(clubs - 1))


## Cup money: per round won, plus the winner's bonus when they win the final.
static func cup_prize(rounds_won: int, won_final: bool) -> int:
	var total: int = maxi(0, rounds_won) * CUP_ROUND_PRIZE
	if won_final:
		total += CUP_WINNER_BONUS
	return total


## Weekly outgoings: squad and staff wages, plus facility upkeep and admin.
static func weekly_costs(club: Dictionary, squad_wages: int, staff_wages: int) -> Dictionary:
	var wages: int = squad_wages + staff_wages
	var other: int = int(club["upkeep"]) + int(club["admin"])
	return {"wages": wages, "other": other, "total": wages + other}


## Weekly wage room left under the club's wage budget. Negative when over budget.
static func wage_room(club: Dictionary, squad_wages: int) -> int:
	return int(club["wage_budget"]) - squad_wages


static func wage_budget_ok(club: Dictionary, squad_wages: int) -> bool:
	return squad_wages <= int(club["wage_budget"])


## Can the club pay this amount now without going past its overdraft limit?
static func can_afford(club: Dictionary, amount: int) -> bool:
	return int(club["balance"]) - amount >= -int(club["overdraft"])


## Transfer check: the whole deal (every instalment) must fit the transfer budget,
## and the fee paid now must be affordable.
static func can_spend_on_transfer(club: Dictionary, total_fee: int, paid_now: int) -> bool:
	return total_fee <= int(club["transfer_budget"]) and can_afford(club, paid_now)


static func in_overdraft(club: Dictionary) -> bool:
	return int(club["balance"]) < 0


## Adds money to the balance. Pass a negative amount to pay out.
static func add_money(club: Dictionary, amount: int) -> Dictionary:
	var next: Dictionary = club.duplicate(true)
	next["balance"] = int(next["balance"]) + amount
	return next


## One week of the club's money. home_match decides whether there is a gate;
## extra_income is for sponsors and sales, not counted in the attendance rules.
## Returns {club, attendance, gate, tv, extra, income, costs, net}.
static func play_week(club: Dictionary, squad_wages: int, staff_wages: int, home_match: bool,
		form: String = "D", week_seed: int = 0, extra_income: int = 0) -> Dictionary:
	var attended := 0
	var gate := 0
	if home_match:
		attended = attendance(int(club["capacity"]), int(club["reputation"]), form, week_seed)
		gate = gate_income(attended, int(club["ticket_price"]))
	var tv: int = tv_weekly(int(club["level"]))
	var income: int = gate + tv + extra_income
	var costs: Dictionary = weekly_costs(club, squad_wages, staff_wages)
	var net: int = income - int(costs["total"])
	var next: Dictionary = add_money(club, net)
	return {
		"club": next,
		"attendance": attended,
		"gate": gate,
		"tv": tv,
		"extra": extra_income,
		"income": income,
		"costs": costs,
		"net": net,
	}


## Season end: league prize for the final position and cup money. Adds both to the balance.
## Returns {club, league_prize, cup_prize, total}.
static func season_end(club: Dictionary, position: int, clubs: int, cup_rounds_won: int,
		won_cup_final: bool) -> Dictionary:
	var league: int = league_prize(int(club["level"]), position, clubs)
	var cup: int = cup_prize(cup_rounds_won, won_cup_final)
	var total: int = league + cup
	return {
		"club": add_money(club, total),
		"league_prize": league,
		"cup_prize": cup,
		"total": total,
	}
