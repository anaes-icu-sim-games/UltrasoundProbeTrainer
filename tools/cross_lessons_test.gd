extends SceneTree
## Plays lessons 7.1 and 7.2 (a needle that crosses the beam) with real keys and clicks, wrong calls
## included, and saves a picture of each stage.
##   Godot --path . --script res://tools/cross_lessons_test.gd -- <out_dir> [phone]

const Sandbox = preload("res://scripts/sandbox.gd")
const DataLoader = preload("res://scripts/data_loader.gd")

var s
var out := ""
var fails := 0

func _initialize() -> void:
	_run.call_deferred()

func _expect(what: String, ok: bool) -> void:
	print("ok    " if ok else "FAIL  ", what)
	if not ok:
		fails += 1

func _key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)

## Holds a key until the condition is met, or gives up.
func _hold_until(code: Key, cond: Callable) -> bool:
	_key(code, true)
	for i in range(1500):
		await process_frame
		if cond.call():
			break
	_key(code, false)
	await process_frame
	return cond.call()

func _click(b: Button) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = root.get_screen_transform() * b.get_global_rect().get_center()
		e.global_position = e.position
		Input.parse_input_event(e)
		await process_frame

func _shot(name: String) -> void:
	for i in range(3):
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))

func _fits(what: String) -> void:
	var low: float = s.right.get_combined_minimum_size().y + s.right.get_global_rect().position.y
	_expect("%s fits the screen (%.0f of %.0f)" % [what, low, s.size.y], low <= s.size.y + 1.0)

func _open(id: String) -> void:
	for p in DataLoader.load_json("res://data/lessons.json")["packages"]:
		for l in p["lessons"]:
			if l["id"] == id:
				s = Sandbox.new()
				s.setup(DataLoader.load_json("res://data/sandbox.json"), l, false)
				root.add_child(s)
				s.card_open = false  # the instructions have been read
				s._phone_text()
	await process_frame
	await process_frame

func _gone() -> bool:
	return s.sim.shaft_visible() == 0.0 and not s.sim.tip_in_view()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(440, 800) if args.size() > 1 else Vector2i(1280, 720)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_size = root.size
	await process_frame

	await _open("p7_mark")
	await _shot("71_a_start")
	_fits("7.1")
	_expect("7.1 starts over the shaft", s.sim.tip_past_beam() and s.sim.shaft_visible() > 0.0)
	var from: Vector2 = s.sim.pos
	_key(KEY_D, true)
	_key(KEY_Q, true)
	_key(KEY_SPACE, true)
	var len0: float = s.sim.length
	for i in range(20):
		await process_frame
	for k in [KEY_D, KEY_Q, KEY_SPACE]:
		_key(k, false)
	_expect("only sliding is allowed", s.sim.turn == 0.0 and s.sim.length == len0 and s.sim.pos.x > from.x)
	await _hold_until(KEY_S, func(): return s.sim.pos.y < s.sim.entry.y - 1.5)
	_expect("going off the wrong end gives a hint and does not count", s.step_i == 0 and s.feedback_label.text.contains("wrong way"))
	await _shot("71_b_wrong_way")
	_expect("sliding away finishes step 1", await _hold_until(KEY_W, func(): return s.step_i == 1))
	_expect("with the needle out of the beam", _gone())
	await _shot("71_c_vanished")
	_expect("sliding back finishes the lesson", await _hold_until(KEY_S, func(): return s.done))
	_expect("with the tip in the beam", s.sim.tip_in_view())
	await _shot("71_d_done")
	_fits("7.1 done")
	s.queue_free()
	await process_frame

	await _open("p7_tip_or_shaft")
	await _shot("72_a_start")
	_fits("7.2")
	for i in range(3):
		_expect("needle %d: nothing shows where the tip is" % (i + 1), not s.view3d.show_targets and not s.tip_label.visible and not s.info_label.visible and not s.sim.tip_in_view())
		_expect("needle %d is counted" % (i + 1), s.step_label.text.begins_with("Needle %d of 3" % (i + 1)))
		if i == 0:
			await _click(s.confirm_button)
			_expect("calling shaft the tip is wrong", s.wrong_calls == 1 and s.step_i == 0 and s.feedback_label.text.contains("shaft") and not s.view3d.show_targets)
			await _shot("72_b_wrong")
			_fits("7.2 wrong call")
		if s.sim.tip_past_beam():
			await _hold_until(KEY_W, _gone)
		if i == 0:
			await _click(s.confirm_button)
			_expect("calling nothing the tip is wrong", s.wrong_calls == 2 and s.feedback_label.text.contains("no needle"))
		_expect("sliding back finds the tip", await _hold_until(KEY_S, func(): return s.sim.tip_in_view()))
		await _shot("72_c_tip_%d" % (i + 1))
		await _click(s.confirm_button)
		_expect("a right call shows the 3D view", s.view3d.show_targets and s.revealed and s.tip_label.visible and s.hud.visible == (s.size.x > s.size.y))
		await _shot("72_d_shown_%d" % (i + 1))
		_fits("7.2 shown")
		if i < 2:
			_expect("the button now says Next needle", s.confirm_button.text == "Next needle" and s.step_i == i)
			s.reveal_t = 0.0
			await _click(s.confirm_button)
			_expect("a double click does not skip it", s.revealed)
			s.reveal_t = 1.0
			await _click(s.confirm_button)
			_expect("Next needle hides it again", not s.revealed and s.step_i == i + 1)
	_expect("7.2 is done, with the wrong calls", s.done and s.step_label.text.contains("Wrong calls: 2"))
	await _click(s.restart_button)
	_expect("Restart hides the needle and starts again", not s.done and s.step_i == 0 and s.wrong_calls == 0 and not s.view3d.show_targets and s.sim.tip_past_beam())

	# Many random starts: never on the tip, the needle always reachable, and clear of the nerve and vessels.
	var bad := 0
	var beyond := 0
	for i in range(300):
		s.step_i = i % 3
		if s.step_i == 0:
			s._pick_beyond()
		s._apply_lesson_setup()
		var t: Vector3 = s.sim.tip()
		var past: bool = not s.sim.tip_past_beam()
		beyond += 1 if past else 0
		if s.sim.tip_in_view() or s.sim.tip_to_nerve() < 1.0 or s.sim.tip_in_vessel() != "" or t.y > 25.0 or t.z * s.sim.compression() > s.sim.depth - 5.0:
			bad += 1
		if past != (s.step_i == s.beyond_step) or (not past and s.sim.shaft_visible() == 0.0):
			bad += 1
	_expect("300 random needles are all fair (%d start beyond the tip)" % beyond, bad == 0 and beyond == 100)
	print("fails: ", fails)
	quit(1 if fails > 0 else 0)
