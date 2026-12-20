extends SceneTree
## Headless tests for the transfer market and club finance maths:
## tools\godot\Godot_v4.8-stable_win64_console.exe --headless --path game --script res://tests/market_test.gd

const Market := preload("res://career/market.gd")
const Finance := preload("res://career/finance.gd")
const Ratings := preload("res://career/ratings.gd")

var failures := 0
var checks := 0


func _initialize() -> void:
	test_value_rises_with_overall()
	test_value_falls_with_age()
	test_potential_adds_value_when_young()
	test_contract_length_and_free_agents()
	test_league_level_lowers_value_and_wage()
	test_value_from_attributes()
	test_wage_rises_with_overall()
	test_release_clause()
	test_deal_is_deterministic()
	test_club_counter_and_accept()
	test_insult_and_walk_away()
	test_over_budget_uses_no_round()
	test_player_contract_talks()
	test_signing_bonus_counts_toward_wage()
	test_medical_and_signing()
	test_free_agent_skips_club_talks()
	test_release_clause_deal()
	test_instalments_add_up()
	test_add_ons_sell_on_buy_back()
	test_loans()
	test_windows()
	test_finance_attendance_and_gate()
	test_finance_tv_and_prizes()
	test_finance_weekly_costs_and_balance()
	test_finance_budgets_and_overdraft()
	test_finance_season_end()
	print("%d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func check(condition: bool, what: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL: " + what)


func _player(extra: Dictionary = {}) -> Dictionary:
	var p := {
		"id": "P1", "position": "ST", "overall": 75, "potential": 75, "age": 27,
		"contract_years": 3, "league_level": 1, "injured": false,
	}
	for k in extra:
		p[k] = extra[k]
	return p


func _all(value: int) -> Dictionary:
	var d := {}
	for attribute in Ratings.ATTRIBUTES:
		d[attribute] = value
	return d


func _striker() -> Dictionary:
	return {"finishing": 16, "composure": 14, "off_the_ball": 15, "pace": 17,
		"acceleration": 16, "first_touch": 13, "strength": 12}


## A deal with a seller, first club offer at the buyer's budget, ready for club talks.
func _club_deal(seed_value: int = 7, budget: int = 500000000) -> Dictionary:
	return Market.start_deal(_player(), "BUY", "SELL", seed_value, budget)


# ---- value and wage ----

func test_value_rises_with_overall() -> void:
	var previous := -1
	var rising := true
	for overall in range(40, 99):
		var v: int = Market.player_value(_player({"overall": overall, "potential": overall}))
		if previous >= 0:
			rising = rising and v > previous
		previous = v
	check(rising, "value rises with overall")
	check(Market.player_value(_player()) == Market.player_value(_player()), "value is deterministic")
	check(Market.player_value(_player()) % Market.MONEY_STEP == 0, "value is whole thousands")


func test_value_falls_with_age() -> void:
	var v27: int = Market.player_value(_player({"age": 27}))
	var v29: int = Market.player_value(_player({"age": 29}))
	var v31: int = Market.player_value(_player({"age": 31}))
	var v34: int = Market.player_value(_player({"age": 34}))
	check(v27 == v29, "flat to 29")
	check(v31 < v29, "falls after 29")
	check(v34 < v31, "falls faster after 32")
	check(Market.age_factor(33) < Market.age_factor(31), "age factor drops")
	check(Market.age_factor(40) >= 0.05, "age factor never under 5%")


func test_potential_adds_value_when_young() -> void:
	var same: int = Market.player_value(_player({"age": 19, "overall": 60, "potential": 60}))
	var gifted: int = Market.player_value(_player({"age": 19, "overall": 60, "potential": 85}))
	check(gifted > same, "young player with high potential is worth more")
	var old_gap: int = Market.player_value(_player({"age": 30, "overall": 60, "potential": 85}))
	var old_same: int = Market.player_value(_player({"age": 30, "overall": 60, "potential": 60}))
	check(old_gap == old_same, "no potential bonus from 27 up")


func test_contract_length_and_free_agents() -> void:
	var one: int = Market.player_value(_player({"contract_years": 1}))
	var three: int = Market.player_value(_player({"contract_years": 3}))
	var five: int = Market.player_value(_player({"contract_years": 5}))
	check(one < three and three < five, "longer contract worth more")
	check(Market.player_value(_player({"contract_years": 0})) == 0, "no contract left is worth 0")
	check(Market.weekly_wage(_player({"contract_years": 0})) > 0, "wage still set when out of contract")


func test_league_level_lowers_value_and_wage() -> void:
	var l1: int = Market.player_value(_player({"league_level": 1}))
	var l2: int = Market.player_value(_player({"league_level": 2}))
	var l4: int = Market.player_value(_player({"league_level": 4}))
	check(l1 > l2 and l2 > l4, "value falls with league level")
	var w1: int = Market.weekly_wage(_player({"league_level": 1}))
	var w3: int = Market.weekly_wage(_player({"league_level": 3}))
	check(w1 > w3, "wage falls with league level")


func test_value_from_attributes() -> void:
	var from_attrs := {"id": "P2", "position": "ST", "age": 27, "contract_years": 3,
		"league_level": 1, "attributes": _striker()}
	var fm: int = Ratings.fm_overall(_striker(), "ST")
	check(Market.current_overall(from_attrs) == fm, "overall from attributes uses the FM rating")
	check(Market.player_value(from_attrs) == Market.player_value(_player({"overall": fm, "potential": fm})),
		"value from attributes matches the same overall")


func test_wage_rises_with_overall() -> void:
	var previous := -1
	var rising := true
	for overall in range(40, 99):
		var w: int = Market.weekly_wage(_player({"overall": overall}))
		if previous >= 0:
			rising = rising and w > previous
		previous = w
	check(rising, "wage rises with overall")
	check(Market.weekly_wage(_player()) % Market.WAGE_STEP == 0, "wage is a whole number of wage steps")


func test_release_clause() -> void:
	var value: int = Market.player_value(_player({"contract_years": 3}))
	var clause: int = Market.release_clause(_player({"contract_years": 3}))
	check(absi(clause - int(float(value) * Market.RELEASE_MULT)) <= Market.MONEY_STEP,
		"release clause is 2.5 times value, to the nearest thousand")
	check(Market.release_clause(_player({"contract_years": 1})) == 0, "one-year contract has no release clause")
	check(Market.release_clause(_player({"contract_years": 0})) == 0, "no contract, no release clause")


# ---- deals ----

func test_deal_is_deterministic() -> void:
	var a := _club_deal(99)
	var b := _club_deal(99)
	check(a == b, "same seed gives the same deal")
	var same_offer_a := Market.club_offer(a, 1000000)
	var same_offer_b := Market.club_offer(b, 1000000)
	check(same_offer_a == same_offer_b, "same offers give the same result")
	var any_different := false
	for s in range(1, 20):
		if Market.start_deal(_player(), "BUY", "SELL", s, 1)["ask"] != a["ask"]:
			any_different = true
	check(any_different, "different seeds can give different asks")


func test_club_counter_and_accept() -> void:
	var deal := _club_deal(7)
	var value: int = int(deal["value"])
	var ask: int = int(deal["ask"])
	check(ask >= int(float(value) * Market.ASK_MIN) - Market.MONEY_STEP and ask <= int(float(value) * Market.ASK_MAX) + Market.MONEY_STEP,
		"ask is 105% to 130% of value")
	var offer := int(float(value) * 0.8)
	var countered := Market.club_offer(deal, offer)
	check(countered["reason"] == "counter", "low offer gets a counter")
	check(int(countered["ask"]) > offer and int(countered["ask"]) < ask, "counter sits between the offer and the old ask")
	check(countered["stage"] == Market.STAGE_CLUB, "still in club talks after a counter")
	var accepted := Market.club_offer(countered, int(countered["ask"]))
	check(accepted["stage"] == Market.STAGE_PLAYER and accepted["reason"] == "accepted", "meeting the ask is accepted")
	check(int(accepted["fee"]) == int(countered["ask"]), "fee is the agreed amount")
	check(int(deal["club_rounds"]) == 0 and int(countered["club_rounds"]) == 1, "rounds are counted")


func test_insult_and_walk_away() -> void:
	var deal := _club_deal(7)
	var value: int = int(deal["value"])
	var insult := Market.club_offer(deal, int(float(value) * 0.3))
	check(insult["stage"] == Market.STAGE_COLLAPSED and insult["reason"] == "insulted", "insult ends talks at once")
	var d := _club_deal(7)
	var low := int(float(int(d["value"])) * 0.6)
	for i in Market.MAX_CLUB_ROUNDS:
		d = Market.club_offer(d, low)
	check(d["stage"] == Market.STAGE_COLLAPSED and d["reason"] == "walked_away", "seller walks away after three offers")
	check(d["result"] == "collapsed", "collapsed result recorded")


func test_over_budget_uses_no_round() -> void:
	var deal := _club_deal(7, 1000)
	var after := Market.club_offer(deal, 2000)
	check(after["reason"] == "over_budget" and int(after["club_rounds"]) == 0, "over budget refused, no round used")
	check(after["stage"] == Market.STAGE_CLUB, "still in club talks after over budget")


func test_player_contract_talks() -> void:
	var deal := Market.start_deal(_player(), "BUY", "", 5, 0)
	check(deal["stage"] == Market.STAGE_PLAYER, "free agent starts at player talks")
	var demand: int = int(deal["demand_wage"])
	var years: int = int(deal["demand_years"])
	var low := Market.player_offer(deal, demand - 1000, years, 0, 0)
	check(low["reason"] == "wage_too_low" and low["stage"] == Market.STAGE_PLAYER, "wage below demand refused")
	var short := Market.player_offer(deal, demand + 1000, 1, 0, 0)
	check(short["reason"] == "too_short", "contract shorter than the player wants refused: %s" % short["reason"])
	var bad_len := Market.player_offer(deal, demand, 9, 0, 0)
	check(bad_len["reason"] == "bad_length", "contract longer than five years refused")
	var big_fee := Market.player_offer(deal, demand, years, 0, demand * years)
	check(big_fee["reason"] == "agent_fee_too_high", "agent fee over 10% of salary refused")
	var d := deal
	for i in Market.MAX_PLAYER_ROUNDS:
		d = Market.player_offer(d, demand - 1000, years, 0, 0)
	check(d["stage"] == Market.STAGE_COLLAPSED and d["reason"] == "player_refused", "player refuses after three offers")


func test_signing_bonus_counts_toward_wage() -> void:
	var deal := Market.start_deal(_player(), "BUY", "", 5, 0)
	var demand: int = int(deal["demand_wage"])
	var years: int = int(deal["demand_years"])
	var bonus := 1000 * years
	var done := Market.player_offer(deal, demand - 1000, years, bonus, 0)
	check(done["stage"] == Market.STAGE_MEDICAL, "bonus makes up the wage gap")
	check(int(done["contract"]["wage"]) == demand - 1000, "contract keeps the wage offered")


func test_medical_and_signing() -> void:
	var deal := Market.start_deal(_player(), "BUY", "", 5, 0)
	var ok := Market.player_offer(deal, int(deal["demand_wage"]), int(deal["demand_years"]), 0, 0)
	var injured := Market.resolve_medical(ok, _player({"injured": true}))
	check(injured["stage"] == Market.STAGE_COLLAPSED and injured["reason"] == "failed_medical", "injured player fails medical")
	var signed := Market.resolve_medical(ok, _player())
	check(signed["stage"] == Market.STAGE_SIGNED and signed["result"] == "signed", "passed medical signs")
	check(Market.is_over(signed) and not Market.is_over(ok), "is_over tells finished deals")
	check(Market.resolve_medical(deal, _player())["reason"] == "wrong_stage", "medical needs the medical stage")


func test_free_agent_skips_club_talks() -> void:
	var deal := Market.start_deal(_player(), "BUY", "", 3, 1)
	check(int(deal["fee"]) == 0 and int(deal["ask"]) == 0, "free agent has no fee")
	check(Market.club_offer(deal, 5)["reason"] == "wrong_stage", "no club offer for a free agent")


func test_release_clause_deal() -> void:
	var clause: int = Market.release_clause(_player())
	var deal := Market.start_deal(_player(), "BUY", "SELL", 4, clause)
	var paid := Market.use_release_clause(deal, clause)
	check(paid["stage"] == Market.STAGE_PLAYER and int(paid["fee"]) == clause, "release clause pays the clause")
	check(paid["reason"] == "release_clause", "reason says release clause")
	var poor := Market.start_deal(_player(), "BUY", "SELL", 4, clause - 1)
	check(Market.use_release_clause(poor, clause)["reason"] == "over_budget", "release clause over budget refused")
	check(Market.use_release_clause(deal, 0)["reason"] == "no_clause", "zero clause does nothing")


# ---- money and terms ----

func test_instalments_add_up() -> void:
	for fee in [10000000, 1234567, 1, 0]:
		for years in [0, 1, 3, 4]:
			var plan: Array = Market.instalment_plan(fee, years)
			var total := 0
			for p in plan:
				total += int(p["amount"])
			check(total == fee, "instalments of %d over %d years add up: %d" % [fee, years, total])
	var plan: Array = Market.instalment_plan(10000000, 3)
	check(int(plan[0]["amount"]) == 5000000 and int(plan[0]["season_offset"]) == 0, "half paid up front")
	check(plan.size() == 4, "upfront plus one payment a year")


func test_add_ons_sell_on_buy_back() -> void:
	var bonus := Market.make_add_on(2000000, "appearances", 20)
	check(Market.add_on_paid(bonus, 19) == 0 and Market.add_on_paid(bonus, 20) == 2000000, "appearance add-on pays at 20")
	check(Market.add_on_expected(bonus, 0.5) == 1000000, "expected add-on at a 50% chance")
	check(Market.add_on_expected(bonus, 2.0) == 2000000, "chance is capped at 100%")
	check(Market.sell_on_payment(10000000, 15) == 1500000, "15% sell-on of 10m is 1.5m")
	check(Market.sell_on_payment(10000000, 90) == 5000000, "sell-on percentage capped at 50")
	var buy := Market.buy_back_price(10000000)
	check(int(buy["price"]) == 15000000 and int(buy["until_years"]) == 2, "buy-back at 1.5 times for two years")


func test_loans() -> void:
	var six := Market.loan_terms(_player(), 6, 50, 0, 10)
	var value: int = Market.player_value(_player())
	check(six["ok"] and int(six["fee"]) == Market._round_money(float(value) * Market.LOAN_FEE_SHARE * 0.5),
		"six month loan fee is half the yearly share")
	check(int(six["weekly_wage"]) == Market.weekly_wage(_player()) / 2, "borrower pays half the wage")
	check(int(six["min_appearances"]) == 10, "minimum appearances kept")
	check(not Market.loan_terms(_player(), 0)["ok"], "zero month loan refused")
	check(not Market.loan_terms(_player(), 13)["ok"], "over twelve months refused")
	check(int(Market.loan_terms(_player(), 3, 150)["wage_share_pct"]) == 100, "wage share capped at 100")
	var option := Market.loan_terms(_player(), 12, 50, 4000000)
	check(int(option["option_price"]) == 4000000, "loan with option to buy keeps the price")


func test_windows() -> void:
	check(Market.window_name(0) == "summer" and Market.window_name(6) == "summer", "summer window weeks 0 to 6")
	check(Market.window_name(10) == "closed", "closed mid season")
	check(Market.window_name(22) == "winter" and Market.window_name(23) == "winter", "winter window")
	check(Market.window_name(52) == "summer", "windows wrap each season")
	check(Market.is_deadline_day(6) and Market.is_deadline_day(23) and not Market.is_deadline_day(5),
		"deadline day is the last week of each window")
	check(Market.window_open(3) and not Market.window_open(15), "window_open")


# ---- finance ----

func _club(extra: Dictionary = {}) -> Dictionary:
	var options := {"level": 1, "reputation": 60, "capacity": 40000, "ticket_price": 40,
		"balance": 50000000, "wage_budget": 400000, "transfer_budget": 60000000,
		"upkeep": 10000, "admin": 5000}
	for k in extra:
		options[k] = extra[k]
	return Finance.new_club(options)


func test_finance_attendance_and_gate() -> void:
	var a: int = Finance.attendance(40000, 60, "W", 7)
	check(a <= 40000 and a >= int(40000 * 0.3), "attendance within capacity and the floor")
	check(Finance.attendance(40000, 90, "D", 7) > Finance.attendance(40000, 20, "D", 7), "better reputation, bigger crowd")
	check(Finance.attendance(40000, 60, "W", 7) >= Finance.attendance(40000, 60, "L", 7), "winning draws a bigger crowd")
	check(Finance.attendance(40000, 60, "W", 7) == Finance.attendance(40000, 60, "W", 7), "attendance deterministic from seed")
	check(Finance.attendance(40000, 100, "W", 1) <= 40000, "never above capacity")
	check(Finance.gate_income(1000, 40) == 1000 * 40 + 1000 * Finance.MATCHDAY_EXTRA, "gate is tickets plus matchday extras")


func test_finance_tv_and_prizes() -> void:
	check(Finance.tv_weekly(1) == 60000000 / 52, "weekly TV from level 1")
	check(Finance.tv_weekly(1) > Finance.tv_weekly(2), "top league pays most TV")
	check(Finance.league_prize(1, 1) == 30000000, "champion's prize")
	check(Finance.league_prize(1, 20) == 0, "bottom club gets nothing")
	check(Finance.league_prize(1, 2) > Finance.league_prize(1, 10), "higher finish pays more")
	check(Finance.league_prize(1, 0) == 0 and Finance.league_prize(1, 21) == 0, "impossible position pays nothing")
	check(Finance.cup_prize(3, false) == 3 * Finance.CUP_ROUND_PRIZE, "cup rounds pay per round")
	check(Finance.cup_prize(4, true) == 4 * Finance.CUP_ROUND_PRIZE + Finance.CUP_WINNER_BONUS, "cup winner bonus")


func test_finance_weekly_costs_and_balance() -> void:
	var club := _club()
	var costs: Dictionary = Finance.weekly_costs(club, 300000, 40000)
	check(int(costs["wages"]) == 340000 and int(costs["other"]) == 15000 and int(costs["total"]) == 355000,
		"weekly costs add wages, upkeep and admin")
	var before := club.duplicate(true)
	var home: Dictionary = Finance.play_week(club, 300000, 40000, true, "W", 7, 0)
	check(club == before, "play_week does not change the club it is given")
	var expected_net: int = int(home["income"]) - int(costs["total"])
	check(int(home["net"]) == expected_net, "net is income minus costs")
	check(int(home["club"]["balance"]) == int(club["balance"]) + expected_net, "balance moves by the net")
	check(int(home["gate"]) > 0 and int(home["attendance"]) > 0, "home match brings a gate")
	var away: Dictionary = Finance.play_week(club, 300000, 40000, false, "W", 7, 0)
	check(int(away["gate"]) == 0 and int(away["attendance"]) == 0, "away match has no gate")
	check(int(away["income"]) == int(away["tv"]), "away week income is TV only")
	check(Finance.wage_budget_ok(club, 400000) and not Finance.wage_budget_ok(club, 400001), "wage budget boundary")
	check(Finance.wage_room(club, 300000) == 100000, "wage room left")


func test_finance_budgets_and_overdraft() -> void:
	var club := _club({"balance": 0, "overdraft": 20000000})
	check(Finance.can_afford(club, 20000000), "may spend down to the overdraft limit")
	check(not Finance.can_afford(club, 20000001), "not past the overdraft limit")
	check(Finance.can_spend_on_transfer(club, 60000000, 20000000), "fits the transfer budget and overdraft")
	check(not Finance.can_spend_on_transfer(club, 60000001, 1), "total over the transfer budget refused")
	var paid := Finance.add_money(club, -5000000)
	check(int(paid["balance"]) == -5000000 and Finance.in_overdraft(paid), "paying out lowers the balance")
	check(int(club["balance"]) == 0, "add_money does not change its input")


func test_finance_season_end() -> void:
	var club := _club({"level": 2})
	var end: Dictionary = Finance.season_end(club, 1, 20, 3, true)
	var expected: int = Finance.league_prize(2, 1, 20) + Finance.cup_prize(3, true)
	check(int(end["total"]) == expected, "season end pays league and cup money")
	check(int(end["club"]["balance"]) == int(club["balance"]) + expected, "balance rises by the total")
	check(int(Finance.season_end(club, 20, 20, 0, false)["total"]) == 0, "last place and no cup pays nothing")
