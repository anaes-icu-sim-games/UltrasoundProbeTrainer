extends SceneTree
## Renders the pressure and rotate lessons (labels on, vein open and collapsed) to PNGs.
##   Godot --path . --script res://tools/snapshot_vessels.gd -- <out_dir>

const Sandbox = preload("res://scripts/sandbox.gd")
const DataLoader = preload("res://scripts/data_loader.gd")

func _initialize() -> void:
	_run.call_deferred()

func _shot(name: String, out: String) -> void:
	for i in range(6):
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("saved ", name)

func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	var cfg = DataLoader.load_json("res://data/sandbox.json")
	var lessons = DataLoader.load_json("res://data/lessons.json")
	var s = Sandbox.new()
	s.setup(cfg, lessons["packages"][1]["lessons"][4], true)
	root.add_child(s)
	s._toggle_labels()
	await _shot("press_open_labels", out)
	s.sim.pressure = 1.0
	await _shot("press_vein_collapsed", out)
	print("vein open at 0.9: ", s.sim.vein_open(), "  artery r now: ", s.sim.artery_r())
	s.queue_free()
	s = Sandbox.new()
	s.setup(cfg, lessons["packages"][1]["lessons"][2], true)
	root.add_child(s)
	await _shot("turn_start", out)
	s.sim.turn = 6.0
	s.sim.update_basis()
	await _shot("turn_6deg", out)
	print("tip in view at 6 deg: ", s.sim.tip_in_view(), " shaft ", s.sim.shaft_visible())
	s.queue_free()
	quit()
