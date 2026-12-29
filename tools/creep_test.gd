extends SceneTree
## Plays lessons 7.3 and 7.4 (small steps with a needle that crosses the beam) with real keys and clicks:
## the taught way, holding on regardless, and too far ahead. Checks the results and saves pictures.
##   Godot --path . --script res://tools/creep_test.gd -- <out_dir> [phone|short]

const Sandbox = preload("res://scripts/sandbox.gd")
const DataLoader = preload("res://scripts/data_loader.gd")
const DT := 0.05
const REACT_S := 0.3

var s
var cfg
var out := ""
var phone := false
var fails := 0
var down := {}

func _initialize() -> void:
	_run.call_deferred()

func _expect(ok: bool, what: String) -> void:
	print("ok   " if ok else "FAIL ", what)
	if not ok:
		fails += 1

func _wait(n: int) -> void:
	for i in range(n):
		await process_frame

func _key(code: Key, on: bool) -> void:
	if bool(down.get(code, false)) == on:
		return
	down[code] = on
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = on
	Input.parse_input_event(e)
	Input.flush_buffered_events()

## On a phone, Restart is on the instructions card.
func _restart_b() -> Control:
	if s.restart_button.is_visible_in_tree():
		return s.restart_button
	s.card_open = true
	s._phone_text()
	return s.card_restart

func _mouse(c: Control, on: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = on
	e.position = c.get_global_rect().get_center()
	e.global_position = e.position
	root.push_input(e, true)

func _shot(name: String) -> void:
	for i in range(4):
		s._sync()
		s._keep_on_screen()
		await process_frame
	await _wait(4)
	var full := Rect2(Vector2.ZERO, root.get_visible_rect().size).grow(1.0)
	for c in s.find_children("*", "Control", true, false):
		if c.is_visible_in_tree() and (c is Button or c is Label or c == s.track or c == s.stage) and not full.encloses(c.get_global_rect()):
			_expect(false, "%s: off the screen: %s" % [name, c.text.left(40) if "text" in c else str(c)])
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))

func _open(l: Dictionary) -> void:
	for k in down.keys():
		_key(k, false)
	if s != null:
		s.queue_free()
	s = Sandbox.new()
	s.setup(cfg, l, true)
	root.add_child(s)
	s._set_control_mode("arrows" if phone else "keys")
	# The test moves time on itself, so a slow computer gives the same result.
	s.set_process(false)
	await _wait(3)

func _hold(code: Key, until: Callable, limit := 400) -> bool:
	_key(code, true)
	for i in range(limit):
		s._process(DT)
		if until.call():
			break
	_key(code, false)
	return until.call()

func _rest(sec: float) -> void:
	for i in range(int(sec / DT)):
		s._process(DT)

func _gap() -> float:
	return -s.sim.to_image(s.sim.tip()).z

## The taught cycle, judged by the image alone: ahead a little, advance until the mark shows, stop.
func _creep(move: Key, shots := "") -> int:
	var cycles := 0
	while not s.done and cycles < 40:
		cycles += 1
		if not await _hold(move, func(): return _gap() > 1.5 or s.done):
			break
		if shots != "" and cycles == 2:
			await _shot(shots + "_b_ahead")
		await _hold(KEY_SPACE, func(): return s.sim.tip_in_view() or s.done)
		# The learner takes a moment to stop.
		_key(KEY_SPACE, true)
		_rest(REACT_S)
		_key(KEY_SPACE, false)
		_rest(1.2)
		if shots != "" and cycles == 2:
			await _shot(shots + "_c_back")
	return cycles

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	phone = args.size() > 1
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(440, 700 if args[1] == "short" else 800) if phone else Vector2i(1280, 720)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_size = root.size
	await process_frame
	cfg = DataLoader.load_json("res://data/sandbox.json")
	var ls := {}
	for p in DataLoader.load_json("res://data/lessons.json")["packages"]:
		for l in p["lessons"]:
			ls[l["id"]] = l

	print("--- 7.3")
	await _open(ls["p7_steps"])
	await _shot("73_a_start")
	_expect(s.sim.tip_in_view() and s.view3d.show_targets, "7.3 starts with the tip in the beam and the 3D view on")
	var look: Vector4 = s.img.mat.get_shader_parameter("cross_look")
	_expect(look.y == look.z, "tip and shaft marks are the same height")
	s._process(DT)
	_expect(s.feedback_label.text.contains("still to go") and s.feedback_label.text.contains("Slide"), "it says what is left and what to do")
	await _hold(KEY_W, func(): return not s.sim.tip_in_view())
	_expect(s.feedback_label.text.contains("Advance slowly"), "with the beam ahead, it says to advance")
	await _hold(KEY_W, func(): return _gap() > 3.0)
	_expect(s.feedback_label.text.contains("long way"), "too far ahead is pointed out")
	await _open(ls["p7_steps"])
	var n: int = await _creep(KEY_W, "73")
	print("     %d cycles: %s" % [n, s.track_label.text])
	_expect(s.done and s.sim.tip_in_view() and s.sim.tip_to_nerve() >= 0.0 and s.sim.tip_to_nerve() <= 1.5, "small steps finish the lesson beside the nerve")
	_expect(s.track.blind == 0.0 and s.track.longest < 3.0 and s.nerve_entries == 0, "with no errors, inside the 3 mm advice")
	_expect(n >= 4 and n <= 12, "in a sensible number of steps (%d)" % n)
	await _shot("73_e_result")
	_mouse(_restart_b(), true)
	_mouse(_restart_b(), false)
	await _wait(2)
	_expect(not s.done and s.track.travel == 0.0 and s.track.longest == 0.0 and s.sim.tip_in_view(), "Restart starts afresh")
	# Holding on with the probe still: the button this time.
	_mouse(s.go_button, true)
	for i in range(60):
		s._process(DT)
	_expect(s.feedback_label.text.contains("this mark is shaft"), "advancing with the probe still is pointed out")
	await _shot("73_d_past")
	for i in range(140):
		s._process(DT)
		if s.sim.tip_to_nerve() < -0.5:
			break
	_mouse(s.go_button, false)
	_expect(s.nerve_entries == 1 and not s.done and s.feedback_label.text.contains("in the nerve"), "holding on enters the nerve and does not finish")
	await _hold(KEY_SPACE, func(): return s.sim.tip().z > s.sim.nerve_c.z and s.sim.tip_to_nerve() > 1.6)
	_expect(s.feedback_label.text.contains("deeper than the nerve"), "going deeper than the nerve is pointed out")
	await _hold(KEY_B, func(): return s.sim.tip_to_nerve() < -0.5)
	_expect(await _hold(KEY_B, func(): return s.sim.tip_to_nerve() > 0.3), "it can be withdrawn")
	_rest(1.0)
	_expect(not s.done, "but the lesson does not end while the tip is out of the beam")
	_expect(await _hold(KEY_W, func(): return s.sim.tip_in_view()), "sliding away finds the tip")
	_rest(1.0)
	print("     ", s.track_label.text)
	_expect(s.done and s.track_label.text.contains("passed the beam: ") and s.track.blind > 5.0 and s.track_label.text.contains("Aim for no stretch") and s.track_label.text.contains("Nerve entries: 1"), "the result shows all of it")
	await _shot("73_f_result_bad")

	print("--- 7.4")
	var angles := {}
	for go in range(8):
		await _open(ls["p7_image"])
		if go == 0:
			await _shot("74_a_start")
			_expect(not s.view3d.show_targets and not s.hud.visible, "7.4 hides the 3D view and the tip's state")
		var a: float = s.sim.needle_angle
		angles[snappedf(a, 0.5)] = true
		var c: int = await _creep(KEY_W, "74" if go == 0 else "")
		_expect(s.done and s.track.blind == 0.0 and s.track.longest < 3.0 and s.nerve_entries == 0, "%.0f deg: done in %d cycles, longest %.1f mm" % [a, c, s.track.longest])
	await _shot("74_e_result")
	_expect(angles.size() > 4, "the angle is different each time")
	# Fanning moves the beam ahead too, near edge down.
	await _open(ls["p7_image"])
	var g0 := _gap()
	await _hold(KEY_DOWN, func(): return absf(s.sim.rock) > 5.0)
	print("     fanning 5 deg with Down moves the beam %+.1f mm at the tip" % (_gap() - g0))
	_expect(absf(_gap() - g0) > 0.4 and s.sim.rock != 0.0, "fanning moves the beam")
	# Shaft beside the nerve is not a finish, and after a pause the learner is asked to check.
	await _open(ls["p7_image"])
	await _hold(KEY_W, func(): return s.sim.pos.y > (15.5 / tan(deg_to_rad(s.sim.needle_angle))) - 8.0)
	await _hold(KEY_SPACE, func(): return s.sim.tip_past_beam())
	_rest(0.2)
	_expect(s.sim.shaft_visible() > 0.0 and not s.done, "shaft beside the nerve does not finish the lesson")
	var early: String = s.feedback_label.text
	_rest(3.0)
	_expect(not early.contains("Is that mark") and (s.feedback_label.text.contains("Is that mark the tip") or s.feedback_label.text.contains("in the nerve")), "after a pause it asks: is that the tip? (%s)" % s.feedback_label.text)
	await _shot("74_d_shaft")
	print("failures: ", fails)
	quit(1 if fails > 0 else 0)
