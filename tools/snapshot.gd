extends SceneTree
## Renders the sandbox in a set of probe poses and saves PNGs, for checking changes.
## Run (needs a window, not --headless):
##   Godot --path . --script res://tools/snapshot.gd -- <out_dir>

const Sandbox = preload("res://scripts/sandbox.gd")
const DataLoader = preload("res://scripts/data_loader.gd")

var s

func _initialize() -> void:
	_run.call_deferred()

func _shot(name: String, out: String) -> void:
	s.sim.update_basis()
	s._sync()
	for i in range(4):
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))
	print(name, ": tip_in_view=", s.sim.tip_in_view(), " shaft=", snappedf(s.sim.shaft_visible(), 0.01), " tip_img=", s.sim.to_image(s.sim.tip()), " nerve=", snappedf(s.sim.tip_to_nerve(), 0.1))

func _pose(x: float, y: float, turn: float, heel: float, rock: float, p: float = 0.35) -> void:
	s.sim.pos = Vector2(x, y)
	s.sim.turn = turn
	s.sim.heel = heel
	s.sim.rock = rock
	s.sim.pressure = p

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0] if args.size() > 0 else "user://"
	root.size = Vector2i(1280, 720)
	var cfg = DataLoader.load_json("res://data/sandbox.json")
	s = Sandbox.new()
	s.setup(cfg)
	root.add_child(s)
	s.set_process(false)
	s.sim.set_length(30.0)
	_pose(0, 0, 0, 0, 0)
	await _shot("01_aligned", out)
	# Click-and-hold the "slide along +" arrow through the real input path, then step the sandbox.
	for it in s.arrows.items:
		if it["id"] == "along+":
			var gp: Vector2 = s.arrows.get_global_transform() * it["pos"]
			var e := InputEventMouseButton.new()
			e.button_index = MOUSE_BUTTON_LEFT
			e.pressed = true
			e.position = gp
			e.global_position = gp
			root.push_input(e)
			await process_frame
			print("arrow held: ", s.arrows.held)
			s._process(0.5)
			print("after 0.5 s on the arrow, probe x = ", s.sim.pos.x)
			e = e.duplicate()
			e.pressed = false
			root.push_input(e)
			await process_frame
			print("released: '", s.arrows.held, "'")
	_pose(0, 2, 0, 0, 0)
	await _shot("02_slide_across_2mm", out)
	_pose(0, 0, 10, 0, 0)
	s.arrows.show_group("turn")
	await _shot("03_turn_10", out)
	s.arrows.show_group("slide")
	_pose(0, 0, 0, 15, 0)
	s.view3d.preset("front")
	await _shot("04_heel_toward_needle", out)
	s.view3d.preset("you")
	_pose(0, 0, 0, -15, 0)
	await _shot("04b_heel_away", out)
	_pose(0, 0, 0, 0, 6)
	s.arrows.show_group("rock")
	await _shot("05_rock_6", out)
	s.arrows.show_group("slide")
	s.sim.rock = 15.0
	s.view3d.preset("end")
	await _shot("05b_rock_15_end_view", out)
	s.view3d.preset("you")
	_pose(0, 0, 0, 0, 0, 0.0)
	await _shot("06_no_pressure", out)
	s.sim.set_length(36.0)
	_pose(0, 0, 0, 0, 0, 1.0)
	await _shot("07_firm_pressure_at_nerve", out)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	s.sim.lose_needle(rng)
	_pose(0, 0, 0, 0, 0)
	await _shot("08_lost_needle", out)
	s.sim.reset_needle()
	s.sim.set_length(12.0)
	s.sim.steer(8.0, 0.0)
	s.sim.set_length(32.0)
	_pose(0, 0, 0, 0, 0)
	await _shot("09_reangled", out)
	quit()
