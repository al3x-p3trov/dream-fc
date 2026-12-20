extends RefCounted
## The pages of the "How to play" screen. They describe controls.gd and match_state.gd.

const Style = preload("res://ui/style.gd")
const Buttons = preload("res://scripts/controls.gd")
const Skills = preload("res://scripts/skill_moves.gd")

const PAGES := ["With the ball", "Defending", "Skill moves", "Good to know"]


static func build(page: String) -> Control:
	match page:
		"Defending":
			return _rows([
				["STICK", "", "Move your player. Let go and he jockeys between the ball and your goal."],
				["SPRINT", "sprint", "Hold to run faster. It drains stamina."],
				["TACKLE", "action", "Tap to lunge at the ball. Hold to close down. Swipe for a slide tackle."],
				["SWITCH", "pass", "Take over the best placed defender. Point the stick to choose."],
				["PRESS", "through", "Hold to send a second defender at the ball."],
			])
		"Skill moves":
			return _skills()
		"Good to know":
			return _rows([
				["PENALTY", "", "Aim with the stick, hold SHOOT for power. Too much goes over the bar."],
				["SAVE IT", "", "Facing a penalty, hold the stick towards the side your keeper should dive."],
				["SWITCHING", "", "Control also jumps by itself when the other team passes away from you."],
				["LAYOUT", "", "In a match: MENU, then Move buttons. Drag, resize, fade, then Done."],
				["MENU", "", "Pause, change skill moves or difficulty. A new difficulty restarts the match."],
			])
		_:
			return _rows([
				["STICK", "", "Move your player and aim passes and shots."],
				["SPRINT", "sprint", "Hold to run faster. Swipe from it for a skill move."],
				["SHOOT", "action", "Hold for power, let go to shoot. Swipe while holding for a finesse shot."],
				["PASS", "pass", "Tap to pass to a teammate. Swipe up for a lob or a cross."],
				["THROUGH", "through", "Play the ball into space ahead of a runner."],
			])


## Each row is [name, button id or "", what it does]; the name wears the button's colour.
static func _rows(rows: Array) -> Control:
	var list := Style.column(10)
	for entry: Array in rows:
		var line := Style.row(18)
		line.custom_minimum_size.y = 80
		var chip := PanelContainer.new()
		var color: Color = Buttons.COLORS.get(entry[1], Style.PRESSED)
		chip.add_theme_stylebox_override("panel", Style.box(Color(color, 1.0).darkened(0.25)))
		chip.custom_minimum_size.x = 210
		var name := Style.label(entry[0], 26)
		name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		chip.add_child(name)
		line.add_child(chip)
		var what := Style.label(entry[2], 26)
		what.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(what)
		list.add_child(line)
	return list


static func _skills() -> Control:
	var list := Style.column(14)
	var how := Style.label("With the ball, swipe from SPRINT: forward, back, left or right of the way your player faces. "
			+ "Choose the move for each swipe in the match MENU. A player without the stars does the basic move.", 26)
	how.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	list.add_child(how)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	for id: String in Skills.MOVES:
		var move: Dictionary = Skills.MOVES[id]
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", Style.box(Style.PANEL))
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_child(Style.label("%s  -  %d star" % [move.name, move.stars], 26))
		grid.add_child(card)
	list.add_child(grid)
	var usual := PackedStringArray()
	for slot: String in Skills.SLOTS:
		usual.append("%s: %s" % [slot, Skills.MOVES[Skills.DEFAULTS[slot]].name])
	var defaults := Style.label("To start with - " + ",  ".join(usual), 24, Style.MUTED)
	defaults.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	list.add_child(defaults)
	return list
