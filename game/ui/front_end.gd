class_name FrontEnd
extends CanvasLayer
## The menus before a match: main menu, Quick Match setup, settings and controls help.
## Emits kick_off with "difficulty" (int 0-2), "ours", "theirs" (keys of Formations.SHAPES)
## and "half_seconds" (float). The caller frees this node.

signal kick_off(options: Dictionary)

const Style = preload("res://ui/style.gd")
const HelpPages = preload("res://ui/help_pages.gd")
const Shapes = preload("res://scripts/formations.gd")

const LEVELS := ["Amateur", "Professional", "World Class"]
## Real seconds per half.
const HALVES := [90.0, 150.0, 240.0, 360.0]
## Room left at each edge: the sides clear the iPhone camera cutout, the bottom the home bar.
const MARGINS := {"left": 120, "right": 120, "top": 24, "bottom": 40}

var config_path := "user://settings.cfg"
## "main", "setup", "settings", "help" or "soon".
var screen := ""
var difficulty := 1
var ours := "4-4-2"
var theirs := "4-4-2"
var half_seconds := 150.0
var content: MarginContainer
var _body: VBoxContainer


func _ready() -> void:
	layer = 10
	_load()
	var root := Control.new()
	root.theme = Style.theme()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	var back := ColorRect.new()
	back.color = Style.BACKGROUND
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(back)
	content = MarginContainer.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in MARGINS:
		content.add_theme_constant_override("margin_" + side, MARGINS[side])
	root.add_child(content)
	show_main()


func show_main() -> void:
	_new_screen("main")
	_body.alignment = BoxContainer.ALIGNMENT_CENTER
	var title := Style.label("DREAM FC", 84)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_body.add_child(title)
	var tagline := Style.label("Your club. Your career. Offline.", 26, Style.MUTED)
	tagline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_body.add_child(tagline)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 18)
	_body.add_child(grid)
	_tile(grid, "Quick Match", show_setup, "Primary")
	_tile(grid, "Career", show_soon.bind("Career", "Manage a club season after season: transfers, academy, stadium."))
	_tile(grid, "Classic Teams", show_soon.bind("Classic Teams", "Play with squads of fictional legends."))
	_tile(grid, "Settings", show_settings)


func show_setup() -> void:
	_new_screen("setup")
	var header := _header("Quick Match", show_main)
	header.add_child(Style.button("How to play", show_help.bind(show_setup)))
	_option("Difficulty", _levels())
	var shapes := {}
	for shape: String in Shapes.SHAPES:
		shapes[shape] = shape
	_option("Your shape", Style.choices(shapes, ours, _set_ours))
	_option("Their shape", Style.choices(shapes, theirs, _set_theirs))
	_option("Half length", _halves())
	var start := Style.button("KICK OFF", _start, "Primary")
	start.add_theme_font_size_override("font_size", 40)
	start.custom_minimum_size.y = 100
	_body.add_child(start)


func show_settings() -> void:
	_new_screen("settings")
	_header("Settings", show_main)
	_option("Difficulty", _levels())
	_option("Half length", _halves())
	_body.add_child(Style.button("How to play", show_help.bind(show_settings)))
	var note := Style.label("Skill moves and button layout are changed from the MENU button during a match.", 24, Style.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(note)


## back is the screen to return to.
func show_help(back: Callable, page: String = HelpPages.PAGES[0]) -> void:
	_new_screen("help")
	_header("How to play", back)
	var pages := {}
	for name: String in HelpPages.PAGES:
		pages[name] = name
	_body.add_child(Style.choices(pages, page, func(next: String): show_help(back, next)))
	_body.add_child(HelpPages.build(page))


func show_soon(title: String, what: String) -> void:
	_new_screen("soon")
	_header(title, show_main)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Style.box(Style.PANEL))
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var text := Style.label("Coming soon\n\n" + what, 34)
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(text)
	_body.add_child(panel)


func _new_screen(name: String) -> void:
	screen = name
	if _body != null:
		content.remove_child(_body)
		# The button that asked for the change is still emitting, so free it later.
		_body.queue_free()
	_body = Style.column()
	content.add_child(_body)


func _header(title: String, back: Callable) -> HBoxContainer:
	var header := Style.row(24)
	header.add_child(Style.button("< Back", back))
	var label := Style.label(title, 44)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(label)
	_body.add_child(header)
	return header


func _tile(grid: GridContainer, text: String, action: Callable, variation := "") -> void:
	var tile := Style.button(text, action, variation)
	tile.custom_minimum_size.y = 150
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile.add_theme_font_size_override("font_size", 38)
	grid.add_child(tile)


func _option(title: String, choices: Control) -> void:
	var line := Style.row()
	var label := Style.label(title, 28, Style.MUTED)
	label.custom_minimum_size.x = 220
	line.add_child(label)
	choices.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(choices)
	_body.add_child(line)


func _levels() -> HBoxContainer:
	var levels := {}
	for i in LEVELS.size():
		levels[LEVELS[i]] = i
	return Style.choices(levels, difficulty, _set_difficulty)


func _halves() -> HBoxContainer:
	var halves := {}
	for seconds: float in HALVES:
		halves["%d:%02d" % [int(seconds) / 60, int(seconds) % 60]] = seconds
	return Style.choices(halves, half_seconds, _set_half)


func _set_difficulty(value: int) -> void:
	difficulty = value
	_save("difficulty", value)


func _set_ours(value: String) -> void:
	ours = value
	_save("ours", value)


func _set_theirs(value: String) -> void:
	theirs = value
	_save("theirs", value)


func _set_half(value: float) -> void:
	half_seconds = value
	_save("half_seconds", value)


func _start() -> void:
	# Saved even if untouched, so the match's own menu reads the same difficulty.
	_save("difficulty", difficulty)
	kick_off.emit({"difficulty": difficulty, "ours": ours, "theirs": theirs, "half_seconds": half_seconds})


func _load() -> void:
	var file := ConfigFile.new()
	file.load(config_path)
	difficulty = clampi(file.get_value("match", "difficulty", difficulty), 0, LEVELS.size() - 1)
	var shape: String = file.get_value("match", "ours", ours)
	if Shapes.SHAPES.has(shape):
		ours = shape
	shape = file.get_value("match", "theirs", theirs)
	if Shapes.SHAPES.has(shape):
		theirs = shape
	var half: float = file.get_value("match", "half_seconds", half_seconds)
	if half in HALVES:
		half_seconds = half


## Loads first, so the other sections of the file (skill moves) are kept.
func _save(key: String, value: Variant) -> void:
	var file := ConfigFile.new()
	file.load(config_path)
	file.set_value("match", key, value)
	file.save(config_path)
