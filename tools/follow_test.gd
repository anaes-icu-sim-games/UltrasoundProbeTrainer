extends SceneTree
## Plays the "Keep the needle in view" lessons with real key presses and clicks, three ways: doing
## nothing, sliding only, and lining the probe up. Checks the results, that stopping costs nothing,
## that everything fits the screen, and saves pictures.
##   Godot --path . --script res://tools/follow_test.gd -- <out_dir> [phone]

const Sandbox = preload("res://scripts/sandbox.gd")
const DataLoader = preload("res://scripts/data_loader.gd")
const DT := 0.05
## How long the pretend learner takes to notice that the tip has gone or come back.
const REACT_S := 0.6

var s
var out := ""
var fails := 0
var down := {}

func _initialize() -> void:
	_run.call_deferred()

func _expect(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
	print("ok   " if ok else "FAIL ", what)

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

func _click(c: Control) -> void:
	_expect(c.is_visible_in_tree(), "button '%s' can be clicked" % c.text)
	var at := c.get_global_rect().get_center()
	for on in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = on
		e.position = at
		e.global_position = at
		root.push_input(e, true)

func _shot(name: String) -> void:
	await _wait(4)
	var full := Rect2(Vector2.ZERO, root.get_visible_rect().size).grow(1.0)
	for c in s.find_children("*", "Control", true, false):
		if c.is_visible_in_tree() and (c is Button or c is Label or c == s.track) and not full.encloses(c.get_global_rect()):
			_expect(false, "%s: off the screen: %s" % [name, c.text.left(40) if "text" in c else "track"])
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))

func _open(cfg, l: Dictionary) -> void:
	if s != null:
		s.queue_free()
	s = Sandbox.new()
	s.setup(cfg, l, true)
	root.add_child(s)
	# The test moves time on itself, so a slow computer gives the same result.
	s.set_process(false)
	await _wait(3)

## Fraction (0..1) of the shaft under the probe that lies in the beam.
## Unlike sim.shaft_visible, shaft beyond the ends of the image does not count against it.
func shaft_in_beam() -> float:
	var vis := 0
	var tot := 0
	for i in range(61):
		var im: Vector3 = s.sim.to_image(s.sim.point_at(s.sim.length * float(i) / 60.0))
		if s.sim.in_image(im.x, im.y):
			tot += 1
			if absf(im.z) < s.sim.sigma(im.y) * 1.2:
				vis += 1
	return float(vis) / max(tot, 1)

## Plays to the end. Steers with the keys, looking only at where the tip lies beside the beam.
func _play(how: String, pause_s := 0.0, shots := "") -> Dictionary:
	var lost := 0.0
	var seen := 0.0
	var stops := 0
	var fixing := false
	var shot_lost := false
	var shot_found := false
	_click(s.go_button)
	_expect(s.running, "Go starts the needle")
	for i in range(4000):
		if s.done:
			break
		var tiv: bool = s.sim.tip_in_view()
		lost = 0.0 if tiv else lost + DT
		seen = seen + DT if tiv else 0.0
		if how != "nothing":
			if s.running and lost > REACT_S:
				if shots != "" and not shot_lost:
					s._sync()
					await _shot(shots + "_lost")
				_click(s.go_button)
				_expect(not s.running, "Stop halts the needle")
				if shots != "" and not shot_lost:
					shot_lost = true
					s._process(DT)
					await _shot(shots + "_stopped")
				stops += 1
				fixing = true
				var l0: float = s.sim.length
				for j in range(int(pause_s / DT)):
					s._process(DT)
				_expect(is_equal_approx(l0, s.sim.length), "the needle stays put while stopped")
			var z: float = s.sim.to_image(s.sim.tip()).z if fixing else 0.0
			_key(KEY_W, fixing and z > 0.15)
			_key(KEY_S, fixing and z < -0.15)
			var off: float = s.sim.turn + s.sim.needle_yaw if fixing and how == "line up" else 0.0
			_key(KEY_E, off < -0.3)
			_key(KEY_Q, off > 0.3)
			if fixing and absf(z) <= 0.15 and seen > REACT_S:
				if shots != "" and not shot_found:
					shot_found = true
					await _shot(shots + "_found")
				if absf(off) <= 0.3:
					fixing = false
					for k in [KEY_W, KEY_S, KEY_E, KEY_Q]:
						_key(k, false)
					_click(s.go_button)
		s._process(DT)
	for k in [KEY_W, KEY_S, KEY_E, KEY_Q]:
		_key(k, false)
	_expect(s.done, "%s: the lesson finishes" % how)
	print("     %s: stops %d, %s" % [how, stops, s.track.summary()])
	return {"blind": s.track.blind, "longest": s.track.longest, "travel": s.track.travel, "stops": stops, "across": s._across_deg(), "shaft": shaft_in_beam()}

func _told() -> String:
	var t := ""
	for l in s.find_children("*", "Label", true, false):
		if l.is_visible_in_tree():
			t += l.text + "\n"
	return t

func _slip_lesson(cfg, l: Dictionary, phone: bool) -> void:
	print("--- p5_slip")
	await _open(cfg, l)
	s._set_control_mode("arrows" if phone else "keys")
	await _shot("53_a_start")
	var none: Dictionary = await _play("nothing")
	await _shot("53_d_result_nothing")
	_expect(none["blind"] > 8.0, "the slips are missed by doing nothing")
	for go in range(4):
		await _open(cfg, l)
		s._set_control_mode("arrows" if phone else "keys")
		var r: Dictionary = await _play("slide", 0.0, "53_b" if go == 0 else "")
		_expect(r["stops"] == 2, "both slips lose the tip, once each (%d stops)" % r["stops"])
		_expect(r["longest"] <= 2.0, "a prompt learner meets the 2 mm advice")
	await _shot("53_e_result")
	# The two slips look different: a slide loses the whole needle, a fan leaves the shallow part.
	for spec in [["slide", 14.0, 0], ["fan", 22.0, 1]]:
		await _open(cfg, l)
		s.sim.set_length(spec[1])
		s.slips = [s.slips[spec[2]]]
		s.slips[0]["at"] = 0.0
		for i in range(30):
			s._process(DT)
		_expect(not s.sim.tip_in_view(), "a %s slip loses the tip" % spec[0])
		_expect((shaft_in_beam() < 0.1) if spec[0] == "slide" else (shaft_in_beam() > 0.3), "after a %s slip %.0f%% of the shaft shows" % [spec[0], 100.0 * shaft_in_beam()])
		_expect(not _told().contains("tip not in view") and not _told().contains("not seen"), "nothing on the screen says the tip has gone")
		await _shot("53_c_after_" + spec[0])

func _both_lesson(cfg, l: Dictionary, phone: bool) -> void:
	print("--- p5_both")
	await _open(cfg, l)
	s._set_control_mode("arrows" if phone else "keys")
	await _shot("54_a_start")
	# Holding on regardless passes over the nerve and does not finish the lesson.
	_key(KEY_SPACE, true)
	var nearest := INF
	for i in range(700):
		s._process(DT)
		nearest = minf(nearest, s.sim.nerve_gap())
		if s.sim.tip().x > s.sim.nerve_c.x + 6.0:
			break
	_key(KEY_SPACE, false)
	_expect(s.nerve_entries == 0 and nearest >= 0.9 and not s.done, "advancing regardless passes the nerve by %.1f mm and does not finish" % nearest)
	_expect(s.feedback_label.text.contains("past the nerve"), "the learner is told the tip has gone past the nerve")
	await _shot("54_c_past_nerve")
	_key(KEY_B, true)
	for i in range(400):
		s._process(DT)
		if s.sim.tip().x < s.sim.nerve_c.x - 6.0:
			break
	_key(KEY_B, false)
	_expect(s.feedback_label.text == "", "going back clears the warning")
	var seen_yaw := {}
	for go in range(6):
		await _open(cfg, l)
		s._set_control_mode("arrows" if phone else "keys")
		var yaw: float = s.sim.needle_yaw
		seen_yaw[snappedf(yaw, 0.1)] = true
		_expect(absf(yaw) >= 4.0 and absf(yaw) <= 8.0 and s.slips.size() == 1, "needle angle %.1f, one slip" % yaw)
		var lost := 0.0
		var fixing := false
		for i in range(3000):
			if s.done:
				break
			var tiv: bool = s.sim.tip_in_view()
			lost = 0.0 if tiv else lost + DT
			if lost > REACT_S:
				fixing = true
			var z: float = s.sim.to_image(s.sim.tip()).z if fixing else 0.0
			if absf(z) < 0.15:
				fixing = false
			_key(KEY_W, z > 0.15)
			_key(KEY_S, z < -0.15)
			_key(KEY_SPACE, not fixing and s.sim.tip_to_nerve() > 1.35)
			if go == 0 and i == 150:
				await _shot("54_b_middle")
			s._process(DT)
		for k in [KEY_W, KEY_S, KEY_SPACE]:
			_key(k, false)
		print("     %s" % s.track_label.text)
		_expect(not s.track_label.text.contains("out of view"), "the result does not claim the tip was lost at the end")
		_expect(s.done and s.nerve_entries == 0, "stopping just above the nerve finishes the lesson")
	_expect(seen_yaw.size() > 3, "the needle is different each time")
	await _shot("54_e_result")

func _touch(c: Control, at: Vector2, finger: int, on: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = finger
	e.position = c.get_global_transform_with_canvas() * at
	e.pressed = on
	root.push_input(e, true)
	# The engine turns the first finger, and only that one, into the mouse as well.
	if finger == 0:
		var m := InputEventMouseButton.new()
		m.button_index = MOUSE_BUTTON_LEFT
		m.pressed = on
		m.position = e.position
		m.global_position = e.position
		root.push_input(m, true)

func _arrow(id: String) -> Vector2:
	for it in s.arrows.items:
		if it["id"] == id:
			return it["pos"]
	_expect(false, "arrow %s shows" % id)
	return Vector2.ZERO

func _two_fingers(cfg, ls: Dictionary) -> void:
	print("--- two fingers")
	for first in ["needle", "probe"]:
		await _open(cfg, ls["p5_both"])
		s._set_control_mode("arrows")
		await _wait(3)
		var needle_f := 0 if first == "needle" else 1
		var mid: Vector2 = s.go_button.size * 0.5
		var arrow := _arrow("across+")
		if first == "needle":
			_touch(s.go_button, mid, 0, true)
			_touch(s.arrows, arrow, 1, true)
		else:
			_touch(s.arrows, arrow, 0, true)
			_touch(s.go_button, mid, 1, true)
		var l0: float = s.sim.length
		var y0: float = s.sim.pos.y
		for i in range(10):
			s._process(DT)
		_expect(s.sim.length > l0 + 0.8 and s.sim.pos.y > y0 + 0.8, "%s finger first: needle and probe move together" % first)
		_touch(s.go_button, mid, needle_f, false)
		l0 = s.sim.length
		y0 = s.sim.pos.y
		for i in range(10):
			s._process(DT)
		_expect(is_equal_approx(s.sim.length, l0) and s.sim.pos.y > y0 + 0.8, "%s finger first: lifting off the needle leaves the probe moving" % first)
		_touch(s.arrows, arrow, 1 - needle_f, false)
		y0 = s.sim.pos.y
		for i in range(10):
			s._process(DT)
		_expect(is_equal_approx(s.sim.pos.y, y0), "%s finger first: lifting off the arrow stops the probe" % first)
	# With the first finger on the needle, a second one can still pick another movement.
	_touch(s.go_button, s.go_button.size * 0.5, 0, true)
	_touch(s.move_buttons["rock"], s.move_buttons["rock"].size * 0.5, 1, true)
	_touch(s.move_buttons["rock"], s.move_buttons["rock"].size * 0.5, 1, false)
	_expect(s.arrows.enabled["rock"] and not s.arrows.enabled["slide"] and s.move_buttons["rock"].button_pressed, "a second finger picks Fan / rock")
	_touch(s.go_button, s.go_button.size * 0.5, 0, false)
	await _open(cfg, ls["p5_follow"])
	s._set_control_mode("arrows")
	await _wait(3)
	_click(s.go_button)
	_touch(s.arrows, _arrow("across+"), 0, true)
	_touch(s.go_button, s.go_button.size * 0.5, 1, true)
	_expect(not s.running, "Stop works while another finger holds an arrow")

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

	for spec in [["p5_follow", "51"], ["p5_line_up", "52"]]:
		print("--- ", spec[0])
		var l: Dictionary = ls[spec[0]]
		await _open(cfg, l)
		s._set_control_mode("arrows" if phone else "keys")
		await _shot(spec[1] + "_a_start")
		_expect(not s.running and s.track.travel == 0.0, "the needle waits for Go")
		var none: Dictionary = await _play("nothing")
		await _shot(spec[1] + "_d_result_nothing")
		_click(s.find_children("*", "Button", true, false).filter(func(b): return b.text == "Restart")[0])
		await _wait(2)
		_expect(not s.done and s.track.travel == 0.0 and is_equal_approx(s.sim.length, 8.0) and s.go_button.is_visible_in_tree() and not s.go_button.disabled, "Restart starts afresh")
		var slide: Dictionary = await _play("slide", 0.0, spec[1] + "_b")
		await _shot(spec[1] + "_e_result_slide")
		await _open(cfg, l)
		var slow: Dictionary = await _play("slide", 20.0)
		_expect(absf(slow["blind"] - slide["blind"]) < 0.2 and absf(slow["travel"] - slide["travel"]) < 0.2, "waiting while stopped costs nothing")
		_expect(none["blind"] > 0.7 * none["travel"], "doing nothing gives a poor result")
		_expect(slide["longest"] <= 2.0, "a prompt learner meets the 2 mm advice")
		if "turn" in s.allowed:
			await _open(cfg, l)
			var line: Dictionary = await _play("line up")
			await _shot(spec[1] + "_f_result_line_up")
			_expect(line["across"] < 1.0 and slide["across"] > 5.0, "the hint knows when the probe is lined up")
			_expect(line["stops"] < slide["stops"] and line["blind"] < slide["blind"], "lining up beats sliding alone")
			_expect(line["shaft"] > 0.9 and slide["shaft"] < 0.9, "lining up shows the whole shaft, sliding does not (%.2f, %.2f)" % [line["shaft"], slide["shaft"]])
		# Space bar does the same as the button.
		await _open(cfg, l)
		s.set_process(true)
		_key(KEY_SPACE, true)
		_key(KEY_SPACE, false)
		await _wait(2)
		_expect(s.running, "Space starts the needle")
		_key(KEY_SPACE, true)
		_key(KEY_SPACE, false)
		await _wait(2)
		_expect(not s.running, "Space stops the needle")
	await _slip_lesson(cfg, ls["p5_slip"], phone)
	await _both_lesson(cfg, ls["p5_both"], phone)
	await _two_fingers(cfg, ls)
	print("failures: ", fails)
	quit(1 if fails > 0 else 0)
