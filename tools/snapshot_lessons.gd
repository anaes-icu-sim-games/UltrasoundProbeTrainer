extends SceneTree
## Renders lesson screens (desktop and phone portrait) to PNGs and clicks an arrow, for checking.
##   Godot --path . --script res://tools/snapshot_lessons.gd -- <out_dir>

const Sandbox = preload("res://scripts/sandbox.gd")
const DataLoader = preload("res://scripts/data_loader.gd")

func _initialize() -> void:
	_run.call_deferred()

func _shot(s, name: String, out: String) -> void:
	for i in range(6):
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("saved ", name)

func _lesson(cfg, lessons, pi: int, li: int):
	var s = Sandbox.new()
	s.setup(cfg, lessons["packages"][pi]["lessons"][li], true)
	s._set_control_mode("arrows")
	root.add_child(s)
	return s

func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	var cfg = DataLoader.load_json("res://data/sandbox.json")
	var lessons = DataLoader.load_json("res://data/lessons.json")
	var w := root.size
	var s = _lesson(cfg, lessons, 1, 0)
	await _shot(s, "L1_slide_arrows", out)
	# Click and hold the far-side slide arrow for a few frames.
	for it in s.arrows.items:
		if it["id"] == "across+":
			var gp: Vector2 = s.arrows.get_global_transform() * it["pos"]
			var e := InputEventMouseButton.new()
			e.button_index = MOUSE_BUTTON_LEFT
			e.pressed = true
			e.position = gp
			e.global_position = gp
			root.push_input(e)
			await process_frame
			print("held: ", s.arrows.held)
			for i in range(40):
				await process_frame
			var e2: InputEventMouseButton = e.duplicate()
			e2.pressed = false
			root.push_input(e2)
			await process_frame
			print("after holding: probe y = ", snappedf(s.sim.pos.y, 0.01), "  step: ", s.step_label.text.left(60))
	await _shot(s, "L1_slide_after_hold", out)
	s.queue_free()
	s = _lesson(cfg, lessons, 2, 1)
	s.sim.set_length(30.0)
	await _shot(s, "L2_drift", out)
	s.queue_free()
	s = _lesson(cfg, lessons, 4, 1)
	await _shot(s, "L3_angled_no_guide", out)
	s._on_confirm()
	await _shot(s, "L3_wrong_call", out)
	s.queue_free()
	quit()
