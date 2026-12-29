extends SceneTree
## Plays through Ultrasound basics with real clicks and key presses, checks each step moves on, and
## saves a picture of every step.
##   Godot --path . --script res://tools/basics_test.gd -- <out_dir> [phone]

const Basics = preload("res://scripts/basics.gd")
const DataLoader = preload("res://scripts/data_loader.gd")

var s
var out := ""
var fails := 0
var need := Vector2.ZERO

func _initialize() -> void:
	_run.call_deferred()

func _expect(what: String, got, want) -> void:
	print("ok   " if got == want else "FAIL ", what, "" if got == want else ": got %s, want %s" % [got, want])
	if got != want:
		fails += 1

func _shot(name: String) -> void:
	for i in range(4):
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))
	var m: Vector2 = s.get_combined_minimum_size()
	for c in s.get_children():
		if c is Control:
			m = m.max(c.get_combined_minimum_size())
	if m.x > root.content_scale_size.x or m.y > root.content_scale_size.y:
		fails += 1
		print("FAIL ", name, " does not fit: needs ", m)

func _click(p: Vector2, frames := 1) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = p
		e.global_position = p
		root.push_input(e, true)
		for i in range(frames if down else 1):
			await process_frame

func _press(b: Control) -> void:
	await _click(b.get_global_rect().get_center())

## Holds an arrow until the step changes (or gives up).
func _hold(id: String) -> void:
	await process_frame
	await process_frame
	var step: int = s.step
	for it in s.arrows.items:
		if it["id"] == id:
			var p: Vector2 = s.arrows.get_global_transform() * it["pos"]
			var e := InputEventMouseButton.new()
			e.button_index = MOUSE_BUTTON_LEFT
			e.pressed = true
			e.position = p
			e.global_position = p
			root.push_input(e, true)
			for i in range(900):
				await process_frame
				if s.step != step or s.idea_done:
					break
			var e2: InputEventMouseButton = e.duplicate()
			e2.pressed = false
			root.push_input(e2, true)
			await process_frame
			return
	fails += 1
	print("FAIL no arrow ", id)

func _tap(what: String) -> void:
	var sm = s.sim
	var q: Vector3
	match what:
		"nerve": q = sm.nerve_c
		"artery": q = sm.artery_c
		"vein": q = sm.vein_cs[0]
		"needle": q = sm.point_at(sm.length * 0.7)
		"needle tip": q = sm.tip()
		"shaft": q = sm.point_at(sm.length * 0.5)
		"muscle": q = Vector3(-12, 0, 24)
	var t: Vector3 = sm.to_image(q)
	var r: Rect2 = s.img.image_rect()
	var k: float = r.size.y / sm.depth
	await _click(s.img.get_global_transform() * (r.position + Vector2((t.x + sm.width * 0.5) * k, t.y * k)))

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	var sz := Vector2i(440, 800) if args.size() > 1 else Vector2i(1280, 720)
	root.mode = Window.MODE_WINDOWED
	root.size = sz
	root.content_scale_size = sz
	DirAccess.remove_absolute("user://progress.json")
	s = Basics.new()
	s.setup(DataLoader.load_json("res://data/sandbox.json"), DataLoader.load_json("res://data/basics.json"))
	root.add_child(s)
	await _shot("1a_lose")
	await _hold("across+")
	_expect("sliding loses the needle", s._step_id(), "find")
	await _shot("1b_find")
	await _hold("across-")
	_expect("sliding back finds it", s._step_id(), "pick")
	for want in ["line", "across", "beside"]:
		s._start_step(2)
		for i in range(200):
			if s.pick_answer == want:
				break
			s._start_step(2)
		await _shot("1c_pick_" + want)
	for c in s.card_views:
		if c["key"] != s.pick_answer:
			await _press(c["button"])
			break
	_expect("wrong position does not finish", s.idea_done, false)
	await _shot("1d_pick_wrong")
	for c in s.card_views:
		if c["key"] == s.pick_answer:
			await _press(c["button"])
	_expect("right position finishes idea 1", s.idea_done, true)
	await _shot("1e_done")
	await _press(s.next_button)
	_expect("next goes to idea 2", s.idea, 1)
	await _shot("2a_start")
	await _press(s.actions.get_child(0))
	_expect("labels on", s.img.show_labels, true)
	await _shot("2b_labels")
	await _hold("press+")
	_expect("pressing closes the veins", s._step_id(), "tap")
	await _shot("2c_tap")
	await _tap("muscle")
	_expect("muscle is not a structure asked for", s.found.size(), 0)
	await _shot("2d_wrong")
	for i in range(5):
		if s.tap_queue[0] == "needle tip":
			await _tap("shaft")
			_expect("shaft is not the tip", s.found.size(), i)
			await _shot("2d_shaft")
		await _tap(s.tap_queue[0])
		_expect("tap %d counts" % (i + 1), s.found.size(), i + 1)
		if i == 2:
			await _shot("2e_three_found")
	_expect("idea 2 done", s.idea_done, true)
	await _shot("2f_done")
	await _press(s.next_button)
	await _shot("3a_15")
	for i in range(9):
		await _press(s.actions.get_child(1))
		if i in [2, 5]:
			await _shot("3a_%d" % int(s.sim.needle_angle))
	_expect("steep needle", s._step_id(), "heel")
	_expect("shaft stays in the beam", s.sim.tip_in_view(), true)
	await _shot("3b_heel")
	await _hold("heel+")
	_expect("heel-toe finishes idea 3", s.idea_done, true)
	await _shot("3c_done")
	await _press(s.next_button)
	await _shot("4a_same")
	await _press(s.actions.get_child(0))
	for i in range(400):
		await process_frame
		if not s.advancing:
			break
	await _shot("4b_same_answer")
	_expect("needle is on the left", s.sim.to_image(s.sim.entry).x < 0.0, true)
	await _press(s.actions.get_child(0))
	_expect("probe turned", s._step_id(), "turned")
	await _shot("4c_turned")
	await _press(s.actions.get_child(0))
	for i in range(400):
		await process_frame
		if not s.advancing:
			break
	_expect("needle is on the right", s.sim.to_image(s.sim.entry).x > 0.0, true)
	_expect("idea 4 done", s.idea_done, true)
	await _shot("4d_done")
	await _press(s.next_button)
	await _shot("5_finish")
	print("failures: ", fails)
	quit(1 if fails > 0 else 0)
