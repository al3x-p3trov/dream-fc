extends RefCounted
## The look shared by the front-end screens.

const BACKGROUND := Color(0.04, 0.09, 0.13)
const PANEL := Color(0.09, 0.16, 0.22)
const PRESSED := Color(0.13, 0.25, 0.33)
const ACCENT := Color(0.16, 0.72, 0.38)
const ACCENT_PRESSED := Color(0.11, 0.55, 0.29)
const TEXT := Color(0.95, 0.97, 0.98)
const MUTED := Color(0.62, 0.72, 0.78)
## Smallest height of anything a finger has to hit, in logical pixels.
const TOUCH := 90.0


static func box(color: Color, border := Color.TRANSPARENT) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(14)
	style.set_content_margin_all(14)
	style.border_color = border
	style.set_border_width_all(3 if border.a > 0.0 else 0)
	return style


static func theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 28
	theme.set_color("font_color", "Label", TEXT)
	# A finger leaves "hover" stuck on a touch screen, so it looks the same as idle.
	_button_look(theme, "Button", box(PANEL), box(PRESSED), TEXT)
	# The chosen option of a row, and the main action of a screen.
	theme.set_type_variation("Choice", "Button")
	_button_look(theme, "Choice", box(PANEL), box(ACCENT, TEXT), TEXT)
	theme.set_type_variation("Primary", "Button")
	_button_look(theme, "Primary", box(ACCENT), box(ACCENT_PRESSED), TEXT)
	return theme


static func _button_look(theme: Theme, type: String, idle: StyleBox, pressed: StyleBox, font: Color) -> void:
	theme.set_stylebox("normal", type, idle)
	theme.set_stylebox("hover", type, idle)
	theme.set_stylebox("pressed", type, pressed)
	theme.set_stylebox("hover_pressed", type, pressed)
	theme.set_stylebox("focus", type, StyleBoxEmpty.new())
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		theme.set_color(state, type, font)


static func label(text: String, size := 28, color := TEXT) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return label


static func button(text: String, action := Callable(), variation := "") -> Button:
	var button := Button.new()
	button.text = text
	button.theme_type_variation = variation
	button.custom_minimum_size = Vector2(160, TOUCH)
	button.focus_mode = Control.FOCUS_NONE
	if action.is_valid():
		button.pressed.connect(action)
	return button


static func row(separation := 14) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", separation)
	return row


static func column(separation := 14) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", separation)
	return column


## A row of which exactly one button is chosen. options maps each shown text to its value.
static func choices(options: Dictionary, chosen: Variant, pick: Callable) -> HBoxContainer:
	var buttons := row()
	var group := ButtonGroup.new()
	for text: String in options:
		var value: Variant = options[text]
		var choice := button(text, pick.bind(value), "Choice")
		choice.toggle_mode = true
		choice.button_group = group
		choice.button_pressed = value == chosen
		choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		buttons.add_child(choice)
	return buttons
