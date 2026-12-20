class_name Menu
extends CanvasLayer
## The pause menu: difficulty and moving the on-screen buttons.

signal moves_changed(moves: Dictionary)
signal quit_pressed

const LEVELS := ["Amateur", "Professional", "World Class"]
const SETTINGS := "user://settings.cfg"

var controls: Controls
var _open: Button
var _main: VBoxContainer
var _edit: HBoxContainer
var _level: Button
var _skills: VBoxContainer


static func saved_difficulty() -> int:
	var file := ConfigFile.new()
	file.load(SETTINGS)
	return clampi(file.get_value("match", "difficulty", 1), 0, LEVELS.size() - 1)


static func saved_skills() -> Dictionary:
	var file := ConfigFile.new()
	file.load(SETTINGS)
	var moves := SkillMoves.DEFAULTS.duplicate()
	for slot in SkillMoves.SLOTS:
		var move: String = file.get_value("skills", slot, moves[slot])
		if SkillMoves.MOVES.has(move):
			moves[slot] = move
	return moves


func _init(p_controls: Controls) -> void:
	controls = p_controls
	layer = 2


func is_open() -> bool:
	return _main.visible or _edit.visible or _skills.visible


func _ready() -> void:
	_open = _button(self, "MENU", func(): _show(true, false))
	_open.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_open.offset_left = -190
	_open.offset_right = -70
	_open.offset_top = 14
	_main = VBoxContainer.new()
	_main.add_theme_constant_override("separation", 16)
	_main.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_main.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_main.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(_main)
	_level = _button(_main, "", _next_level)
	_level.text = "Difficulty: " + LEVELS[saved_difficulty()]
	_button(_main, "Skill moves", _show_skills)
	_button(_main, "Move buttons", func(): _show(false, true))
	_button(_main, "Quit match", func(): quit_pressed.emit())
	_button(_main, "Resume", func(): _show(false, false))
	_skills = VBoxContainer.new()
	_skills.add_theme_constant_override("separation", 14)
	_skills.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_skills.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_skills.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(_skills)
	for slot in SkillMoves.SLOTS:
		var button := _button(_skills, "", Callable())
		button.pressed.connect(_next_move.bind(slot, button))
		_label_move(slot, button)
	_button(_skills, "Back", func(): _show(true, false))
	_edit = HBoxContainer.new()
	_edit.add_theme_constant_override("separation", 12)
	_edit.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_edit.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_edit.offset_top = 90
	add_child(_edit)
	_button(_edit, "Bigger", func(): controls.resize_selected(1.12))
	_button(_edit, "Smaller", func(): controls.resize_selected(0.89))
	_button(_edit, "See-through", func(): controls.cycle_opacity())
	_button(_edit, "Reset", func(): controls.reset_layout())
	_button(_edit, "Done", _finish_editing)
	_show(false, false)


func _button(parent: Node, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.add_theme_font_size_override("font_size", 30)
	if action.is_valid():
		button.pressed.connect(action)
	parent.add_child(button)
	return button


func _show(menu: bool, editing: bool) -> void:
	_main.visible = menu
	_skills.visible = false
	_edit.visible = editing
	_open.visible = not menu and not editing
	controls.release_all()
	controls.blocked = menu
	controls.editing = editing


func _show_skills() -> void:
	_main.visible = false
	_skills.visible = true


func _label_move(slot: String, button: Button) -> void:
	var move: Dictionary = SkillMoves.MOVES[saved_skills()[slot]]
	button.text = "Swipe %s: %s (%d-star)" % [slot, move.name, move.stars]


func _next_move(slot: String, button: Button) -> void:
	var ids := SkillMoves.MOVES.keys()
	var file := ConfigFile.new()
	file.load(SETTINGS)
	file.set_value("skills", slot, ids[(ids.find(saved_skills()[slot]) + 1) % ids.size()])
	file.save(SETTINGS)
	_label_move(slot, button)
	moves_changed.emit(saved_skills())


func _finish_editing() -> void:
	controls.save_layout()
	_show(false, false)


## A new difficulty starts a new match.
func _next_level() -> void:
	var file := ConfigFile.new()
	file.load(SETTINGS)
	file.set_value("match", "difficulty", (saved_difficulty() + 1) % LEVELS.size())
	file.save(SETTINGS)
	get_tree().reload_current_scene()
