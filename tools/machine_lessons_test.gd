extends SceneTree
## Plays the machine lessons with real clicks, wrong answers included, checks that everything fits the
## screen, and saves a picture of each stage.
##   Godot --path . --script res://tools/machine_lessons_test.gd -- <out_dir> [phone]

const Sandbox = preload("res://scripts/sandbox.gd")
const ProbeChoice = preload("res://scripts/probe_choice.gd")
const DataLoader = preload("res://scripts/data_loader.gd")

var s
var out := ""
var fails := 0

func _initialize() -> void:
	_run.call_deferred()

func _expect(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", what)

func _wait(n: int) -> void:
	for i in range(n):
		await process_frame

func _click(c: Control) -> void:
	_expect(c.is_visible_in_tree(), "%s is not visible" % c.name)
	var at := c.get_global_rect().get_center()
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = at
		e.global_position = at
		root.push_input(e, true)
		await process_frame

func _shot(name: String) -> void:
	await _wait(4)
	var full := Rect2(Vector2.ZERO, root.get_visible_rect().size).grow(1.0)
	for c in s.find_children("*", "Control", true, false):
		if c.is_visible_in_tree() and (c is Button or c is Label) and not full.encloses(c.get_global_rect()):
			_expect(false, "%s: off the screen: %s" % [name, c.text.left(40)])
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))

func _open(cfg, l: Dictionary) -> void:
	if s != null:
		s.queue_free()
	s = Sandbox.new()
	s.setup(cfg, l, true)
	root.add_child(s)
	# Always test with the arrows, whatever control style an earlier run left saved.
	s.control_mode = "arrows"
	s._apply_control_mode()
	s.card_open = false  # the instructions have been read
	s._phone_text()
	await _wait(3)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	var phone := args.size() > 1
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(440, 800) if phone else Vector2i(1280, 720)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_size = root.size
	await process_frame
	var cfg = DataLoader.load_json("res://data/sandbox.json")
	var ls := {}
	for p in DataLoader.load_json("res://data/lessons.json")["packages"]:
		for l in p["lessons"]:
			ls[l["id"]] = l

	await _open(cfg, ls["m_depth"])
	await _shot("21_a_start")
	await _click(s.confirm_button)
	_expect(s.step_i == 0 and s.feedback_label.text != "", "2.1 wrong depth is refused with a hint")
	await _shot("21_b_wrong")
	for i in range(2):
		await _click(s.machine.depth_buttons[0])
	await _click(s.confirm_button)
	_expect(s.step_i == 1, "2.1 step 1 done")
	await _shot("21_c_deep_nerve")
	for i in range(2):
		await _click(s.machine.depth_buttons[1])
	await _click(s.confirm_button)
	_expect(s.done, "2.1 done")
	await _shot("21_d_done")

	await _open(cfg, ls["m_gain"])
	await _shot("22_a_dark")
	for i in range(6):
		await _click(s.machine.gain_buttons[1])
	await _click(s.confirm_button)
	_expect(s.step_i == 1, "2.2 step 1 done")
	await _shot("22_b_bright")
	await _click(s.confirm_button)
	_expect(not s.done, "2.2 too bright is refused")
	for i in range(8):
		await _click(s.machine.gain_buttons[0])
	_expect(s.feedback_label.text == "", "2.2 the old hint clears when the gain changes")
	await _shot("22_c_right")
	await _click(s.confirm_button)
	_expect(s.done, "2.2 done")

	await _open(cfg, ls["m_freq"])
	await _shot("23_a_low")
	await _click(s.machine.freq_buttons[0])
	await _click(s.confirm_button)
	_expect(s.step_i == 1, "2.3 step 1 done")
	await _shot("23_b_deep_high")
	await _click(s.confirm_button)
	_expect(not s.done, "2.3 High is refused for the deep nerve")
	await _click(s.machine.freq_buttons[2])
	await _shot("23_c_deep_low")
	await _click(s.machine.freq_buttons[1])
	await _shot("23_d_deep_medium")
	await _click(s.confirm_button)
	_expect(s.done, "2.3 done")

	s.queue_free()
	s = ProbeChoice.new()
	s.setup(cfg, ls["m_probe"], true)
	root.add_child(s)
	await _wait(3)
	await _shot("24_a_shallow")
	await _click(s.choose["curved"])
	_expect(not s.answered and s.feedback_label.text != "", "2.6 the wrong probe gets a hint")
	await _shot("24_b_wrong")
	await _click(s.choose["linear"])
	_expect(s.answered, "2.6 linear is right for the shallow nerve")
	await _click(s.next_button)
	await _shot("24_c_deep")
	await _click(s.choose["linear"])
	_expect(not s.answered, "2.6 linear is refused for the deep nerve")
	await _click(s.choose["curved"])
	await _shot("24_d_right")
	await _click(s.next_button)
	_expect(s.done, "2.6 done")
	await _shot("24_e_done")

	await _open(cfg, ls["m_midline"])
	await _shot("25_a_start")
	await _click(s.machine.midline_button)
	await create_timer(0.8).timeout
	await _wait(2)
	_expect(s.step_i == 1, "2.4 step 1 done")
	await _shot("25_b_line")
	_expect("to the right of the line" in s.feedback_label.text, "2.4 says how far the nerve is")
	await _click(s.machine.midline_button)
	await _wait(2)
	_expect("switched off" in s.feedback_label.text, "2.4 says the line is off")
	await _click(s.machine.midline_button)
	await _wait(2)
	for it in s.arrows.items:
		_expect(s.arrows.get_global_rect().intersection(root.get_visible_rect()).has_point(s.arrows.global_position + it["pos"]), "2.4 arrow %s is on the screen" % it["id"])
	# Hold the real slide arrow until the lesson finishes by itself.
	s.arrows.held = "along+"
	for i in range(60):
		await create_timer(0.1).timeout
		if absf(s.sim.to_image(s.sim.nerve_c).x) < 1.2:
			break
	s.arrows.held = ""
	await create_timer(0.8).timeout
	await _wait(2)
	_expect(s.done and s.next_button.visible, "2.4 done, with Next lesson showing")
	await _shot("25_c_done")

	await _open(cfg, ls["m_fix"])
	await _shot("27_a_start")
	await _click(s.confirm_button)
	await _shot("27_b_hint")
	for i in range(2):
		await _click(s.machine.depth_buttons[0])
	await _click(s.machine.freq_buttons[0])
	for i in range(8):
		await _click(s.machine.gain_buttons[0])
	await _click(s.confirm_button)
	_expect(s.done, "2.5 done")
	await _shot("27_c_done")
	await _click(s.find_children("*", "Button", true, false).filter(func(b): return b.text == "Restart" and b.is_visible_in_tree())[0])
	_expect(not s.done and s.sim.depth_i == 4 and s.sim.gain == 90.0, "2.5 restart puts the bad settings back")

	print("failures: ", fails)
	quit(1 if fails > 0 else 0)
