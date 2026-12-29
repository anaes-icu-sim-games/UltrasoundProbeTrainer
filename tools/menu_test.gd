extends SceneTree
## Opens every section from the main menu and comes back, and saves a picture of the menu.
##   Godot --path . --script res://tools/menu_test.gd -- <out_dir> [phone]

func _initialize() -> void:
	_run.call_deferred()

func _find(n: Node, text: String) -> Button:
	for b in n.find_children("*", "Button", true, false):
		if b.text.contains(text):
			return b
	return null

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(440, 800) if args.size() > 1 else Vector2i(1280, 720)
	await process_frame
	var m = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	for i in range(5):
		await process_frame
	# The questions come first on a new device.
	if not root.get_node("Session").pre_done:
		root.get_texture().get_image().save_png(args[0].path_join("0_questions.png"))
		_find(m, "Skip the questions").pressed.emit()
		for i in range(3):
			await process_frame
	root.get_texture().get_image().save_png(args[0].path_join("0_menu.png"))
	var fails := 0
	for spec in [["1   ", "basics.gd", ""], ["2   ", "lessons_screen.gd", "2.1"], ["3   ", "lessons_screen.gd", "3.1"], ["4   ", "lessons_screen.gd", "4.1"], ["5   ", "lessons_screen.gd", "5.1"], ["6   ", "lessons_screen.gd", "6.1"], ["7   ", "lessons_screen.gd", "7.1"], ["8   ", "tip_hunt.gd", ""], ["Free sandbox", "sandbox.gd", ""], ["gyro", "gyro_test.gd", ""]]:
		_find(m, spec[0]).pressed.emit()
		await process_frame
		await process_frame
		var ok: bool = m.current.get_script() != null and m.current.get_script().resource_path.ends_with(spec[1])
		if ok and spec[2] != "":
			var b := _find(m.current, spec[2])
			ok = b != null
			if ok:
				if spec[2] in ["2.1", "5.1", "6.1", "7.1"]:
					root.get_texture().get_image().save_png(args[0].path_join("0_lessons_%s.png" % spec[2][0]))
				b.pressed.emit()
				await process_frame
				ok = m.current.get_script().resource_path.ends_with("sandbox.gd")
				m.current.back_requested.emit()
				await process_frame
				ok = ok and _find(m.current, spec[2]) != null
		print("ok   " if ok else "FAIL ", spec[0])
		fails += 0 if ok else 1
		m.current.back_requested.emit()
		await process_frame
	# Next lesson skips a hidden one: 2.3 leads to 2.4 Midline, and the last lesson has nothing after it.
	var ps: Array = m.lessons["packages"]
	var after: Vector2i = m._next_lesson(0, 2)
	if ps[after.x]["lessons"][after.y]["id"] != "m_midline" or m._next_lesson(ps.size() - 1, (ps[-1]["lessons"] as Array).size() - 1).x != -1:
		fails += 1
		print("FAIL next lesson")
	m.show_lessons(0)
	await process_frame
	if _find(m.current, "Probe selection") != null or _find(m.current, "2.5") == null:
		fails += 1
		print("FAIL probe selection should be hidden and 2.5 shown")
	m.current.back_requested.emit()
	await process_frame
	print("failures: ", fails)
	quit(1 if fails > 0 else 0)
