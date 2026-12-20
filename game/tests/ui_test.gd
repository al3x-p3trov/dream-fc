extends SceneTree
## Headless tests of the menus: godot --headless --path game --script res://tests/ui_test.gd

const CONFIG := "user://ui_test.cfg"

var failures := 0
var checks := 0
var front_end: GDScript
var help_pages: GDScript


func _initialize() -> void:
	process_frame.connect(_run, CONNECT_ONE_SHOT)


func check(condition: bool, what: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("FAIL: " + what)


func _run() -> void:
	front_end = load("res://ui/front_end.gd")
	help_pages = load("res://ui/help_pages.gd")
	DirAccess.remove_absolute(CONFIG)
	var other := ConfigFile.new()
	other.set_value("skills", "forward", "roulette")
	other.save(CONFIG)

	var menu: CanvasLayer = _open()
	var sent: Array[Dictionary] = []
	menu.kick_off.connect(func(options: Dictionary): sent.append(options))

	check(menu.screen == "main", "starts on the main menu")
	for name in ["Quick Match", "Career", "Classic Teams", "Settings"]:
		check(_find(menu, name) != null, "main menu has " + name)
	_tap(menu, "Career")
	check(menu.screen == "soon", "Career says coming soon")
	_tap(menu, "< Back")
	_tap(menu, "Classic Teams")
	check(menu.screen == "soon", "Classic says coming soon")
	_tap(menu, "< Back")
	_tap(menu, "Settings")
	check(menu.screen == "settings", "Settings opens")
	_tap(menu, "How to play")
	for page: String in help_pages.PAGES:
		_tap(menu, page)
		check(menu.screen == "help" and _find(menu, page).button_pressed, "help page " + page)
		await _check_layout(menu, "help " + page)
	_tap(menu, "< Back")
	check(menu.screen == "settings", "help goes back to where it came from")
	await _check_layout(menu, "settings")
	_tap(menu, "< Back")
	await _check_layout(menu, "main")

	_tap(menu, "Quick Match")
	check(menu.screen == "setup", "Quick Match opens the setup")
	_tap(menu, "World Class")
	_tap(menu, "4-3-3")
	# The second 4-2-3-1 button is the opponents' row.
	_tap(menu, "4-2-3-1", 1)
	_tap(menu, "4:00")
	await _check_layout(menu, "setup")
	_tap(menu, "KICK OFF")
	check(sent.size() == 1, "kick off is sent once")
	check(sent.size() == 1 and sent[0] == {"difficulty": 2, "ours": "4-3-3", "theirs": "4-2-3-1", "half_seconds": 240.0},
			"kick off carries the choices: %s" % [sent])
	check(sent.size() == 1 and typeof(sent[0].difficulty) == TYPE_INT and typeof(sent[0].half_seconds) == TYPE_FLOAT,
			"option types")

	var saved := ConfigFile.new()
	saved.load(CONFIG)
	check(saved.get_value("match", "difficulty", -1) == 2, "difficulty is saved")
	check(saved.get_value("skills", "forward", "") == "roulette", "other settings are kept")
	menu.free()
	var again: CanvasLayer = _open()
	check(again.difficulty == 2 and again.ours == "4-3-3" and again.theirs == "4-2-3-1" and again.half_seconds == 240.0,
			"choices come back")
	again.free()

	DirAccess.remove_absolute(CONFIG)
	print("%d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)


func _open() -> CanvasLayer:
	var menu: CanvasLayer = front_end.new()
	menu.config_path = CONFIG
	root.add_child(menu)
	return menu


func _buttons(node: Node, found: Array[Button] = []) -> Array[Button]:
	if node is Button and not node.is_queued_for_deletion():
		found.append(node)
	for child in node.get_children():
		if not child.is_queued_for_deletion():
			_buttons(child, found)
	return found


func _find(menu: Node, text: String, nth := 0) -> Button:
	for button in _buttons(menu):
		if button.text == text:
			if nth == 0:
				return button
			nth -= 1
	return null


func _tap(menu: Node, text: String, nth := 0) -> void:
	var button := _find(menu, text, nth)
	check(button != null, "button " + text)
	if button == null:
		return
	if button.toggle_mode:
		button.button_pressed = true
	button.pressed.emit()


## Everything must sit inside the safe area on a 16:9 screen and on the wider iPhone one.
func _check_layout(menu: CanvasLayer, what: String) -> void:
	for width in [1280, 1560]:
		root.content_scale_size = Vector2i.ZERO
		root.size = Vector2i(width, 720)
		for i in 3:
			await process_frame
		var screen := root.get_visible_rect().size
		check(screen == Vector2(width, 720), "%s: test screen is %s" % [what, screen])
		var safe := Rect2(120, 24, screen.x - 240, screen.y - 64).grow(0.5)
		var body: Control = menu.content.get_child(menu.content.get_child_count() - 1)
		check(safe.encloses(body.get_global_rect()), "%s at %d fits: %s" % [what, width, body.get_global_rect()])
		for button in _buttons(menu):
			check(button.size.y >= 90.0, "%s: %s is %d tall" % [what, button.text, button.size.y])
			check(safe.encloses(button.get_global_rect()), "%s at %d: %s is inside" % [what, width, button.text])
