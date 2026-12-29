extends SceneTree
## Real finger taps on a phone-sized window. A finger tap reaches the game twice, as a touch and as a
## mouse click made from it, so each button must still act once. Add "desk" to check that a computer
## keeps all of its instructions on show.

const Sandbox := preload("res://scripts/sandbox.gd")
const UI := preload("res://scripts/ui.gd")
var fails := 0
var s

func _init() -> void:
	_run.call_deferred()

func _expect(ok: bool, what: String) -> void:
	print("ok   " if ok else "FAIL ", what)
	if not ok:
		fails += 1

func _wait(n: int) -> void:
	for i in range(n):
		await process_frame

func _finger(at: Vector2, on: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = 0
	e.position = at
	e.pressed = on
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func _tap(c: Control, frames := 2) -> void:
	var at := c.get_global_transform_with_canvas() * (c.size * 0.5)
	_finger(at, true)
	await _wait(frames)
	_finger(at, false)
	await _wait(2)

func _run() -> void:
	var desk := "desk" in OS.get_cmdline_user_args()
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1280, 720) if desk else Vector2i(440, 749)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_size = root.size
	var cfg = JSON.parse_string(FileAccess.get_file_as_string("res://data/sandbox.json"))
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/lessons.json"))
	await _wait(3)
	for p in d["packages"]:
		for l in p["lessons"]:
			if l.get("steps", []).is_empty() or l.get("hidden", false):
				continue
			s = Sandbox.new()
			s.setup(cfg, l, true)
			root.add_child(s)
			await _wait(4)
			if desk:
				await _desk(str(l["title"]))
			else:
				await _phone(str(l["title"]))
			s.queue_free()
			await _wait(1)
	print("failures: ", fails)
	quit(1 if fails > 0 else 0)

func _desk(t: String) -> void:
	_expect(not s.card.visible and not s.prompt_row.visible, t + ": no card or short prompt on a computer")
	_expect(s.step_label.is_visible_in_tree() and s.intro_label.is_visible_in_tree(), t + ": instructions on show")
	if s.go_button != null and not s.hands_on:
		s._toggle_running()
		await _wait(10)
		_expect(s.step_label.is_visible_in_tree() and s.intro_label.is_visible_in_tree(), t + ": still on show once the needle moves")

## The result, Restart and Next lesson all show once a lesson is over.
func _finish(t: String) -> void:
	s.arrived = true
	s.step_i = s._steps().size() - 1
	s._advance_step()
	s._phone_text()
	_expect(s.step_label.is_visible_in_tree() and s.step_label.text.begins_with("Done"), t + ": the result shows")
	_expect(s.restart_button.is_visible_in_tree() and s.next_button.is_visible_in_tree() and not s.card.visible, t + ": Restart and Next show")

func _phone(t: String) -> void:
	_expect(s.card.visible and s.prompt_row.is_visible_in_tree(), t + ": instructions open, with the short prompt")
	_expect(s.card.get_global_rect().position.y > 0.0, t + ": the card fits")
	var page: float = s.page.get_combined_minimum_size().y + 20.0
	_expect(page <= s.size.y + 0.6, "%s: the page fits (%.0f of %.0f)" % [t, page, s.size.y])
	var hide_b: Control = s.card_restart.get_parent().get_child(0)
	await _tap(hide_b)
	_expect(not s.card.visible and s.prompt_label.text != "", t + ": put away, prompt stays")
	var more: Control = s.prompt_row.get_child(1)
	await _tap(more)
	_expect(s.card.visible, t + ": More brings them back")
	await _tap(hide_b)
	for b in [s.labels_button]:
		if b.is_visible_in_tree():
			var was: bool = s.img.show_labels
			await _tap(b)
			_expect(s.img.show_labels != was, t + ": Labels acts once")
	if s.machine != null and s.machine.gain_value.get_parent().visible:
		var g: float = s.sim.gain
		await _tap(s.machine.gain_buttons[0 if g > 50.0 else 1])
		_expect(is_equal_approx(absf(s.sim.gain - g), float(s.sim.cfg["machine"]["gain_step"])), t + ": one gain step for one tap")
	if s.machine != null and s.machine.midline_button.is_visible_in_tree():
		await _tap(s.machine.midline_button)
		_expect(s.sim.midline, t + ": Midline acts once")
	if s.confirm_button.is_visible_in_tree() and not s.sim.tip_in_view():
		var w: int = s.wrong_calls
		await _tap(s.confirm_button)
		_expect(s.wrong_calls == w + 1, t + ": one wrong call for one tap")
	if s.go_button == null:
		_finish(t)
		return
	if s.hands_on:
		var l0: float = s.sim.length
		await _tap(s.go_button, 20)
		var l1: float = s.sim.length
		_expect(l1 > l0, t + ": hold advances")
		await _wait(10)
		_expect(is_equal_approx(s.sim.length, l1), t + ": letting go stops")
		_finish(t)
		return
	for hold in [1, 30]:
		var l0: float = s.sim.length
		await _tap(s.go_button, hold)
		_expect(s.running and s.go_button.text == "Stop", "%s: Go starts the needle (%d frame tap)" % [t, hold])
		var c: Color = s.go_button.get_theme_stylebox("normal").bg_color
		_expect(c.r > c.g * 1.8, t + ": Stop is red")
		await create_timer(0.2).timeout
		_expect(s.sim.length > l0, t + ": the needle moves")
		await _tap(s.go_button, hold)
		_expect(not s.running, t + ": Stop stops it")
		c = s.go_button.get_theme_stylebox("normal").bg_color
		_expect(c.g > c.r * 1.8, t + ": Go is green")
		await create_timer(0.2).timeout
	_finish(t)
