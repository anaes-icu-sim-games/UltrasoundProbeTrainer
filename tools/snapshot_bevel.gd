extends SceneTree
## Renders the needle end at the depths and angles of the phantom clips, for checking the bevel.
##   Godot --path . --script res://tools/snapshot_bevel.gd -- <out_dir>

const Sandbox = preload("res://scripts/sandbox.gd")
const DataLoader = preload("res://scripts/data_loader.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	var s = Sandbox.new()
	s.setup(DataLoader.load_json("res://data/sandbox.json"))
	root.add_child(s)
	s.set_process(false)
	# name, tip depth (mm), needle angle, frequency step, slide across (mm)
	for c in [["10mm_15", 10, 15, 0, 0], ["10mm_25", 10, 25, 0, 0], ["18mm_29", 18, 29, 0, 0], ["19mm_33", 19, 33, 0, 0],
			["28mm_35", 28, 35, 0, 0], ["28mm_44", 28, 44, 0, 0], ["10mm_25_low", 10, 25, 2, 0], ["10mm_44", 10, 44, 0, 0], ["10mm_25_off", 10, 25, 0, 0.7]]:
		var a := deg_to_rad(float(c[2]))
		var l: float = float(c[1]) / sin(a)
		s.sim.set_frequency(c[3])
		s.sim.pressure = 0.0
		s.sim.needle_angle = float(c[2])
		s.sim.needle_yaw = 0.0
		s.sim.entry = Vector3(6.0 - l * cos(a), 0, 0)
		s.sim.update_needle_dir()
		s.sim._straight_path()
		s.sim.length = l
		s.sim.pressure = 0.2
		s.sim.pos = Vector2(0, float(c[4]))
		# Clear of the nerve and vessels.
		s.sim.nerve_c.x = 60.0
		s.sim.artery_c.x = 60.0
		for i in range(s.sim.vein_cs.size()):
			s.sim.vein_cs[i].x = 60.0
		s.sim.update_basis()
		s._sync()
		for i in range(3):
			await process_frame
		var r: Rect2 = s.img.image_rect()
		var ti: Vector3 = s.sim.to_image(s.sim.tip())
		var k: float = r.size.y / s.sim.depth
		var at: Vector2 = s.img.global_position + r.position + Vector2((ti.x + 19.0) * k, ti.y * k)
		var im := root.get_texture().get_image()
		im.get_region(Rect2i(Vector2i(at) - Vector2i(int(6.3 * k), int(3.6 * k)), Vector2i(int(8.7 * k), int(7.2 * k)))).save_png(out.path_join("b_" + str(c[0]) + ".png"))
		im.save_png(out.path_join("bf_" + str(c[0]) + ".png"))
	quit()
