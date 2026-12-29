extends SceneTree
## Renders the machine settings to PNGs, and presses the panel's buttons and keys to check they work.
##   Godot --path . --script res://tools/snapshot_machine.gd -- <out_dir> [phone]

const Sandbox = preload("res://scripts/sandbox.gd")
const DataLoader = preload("res://scripts/data_loader.gd")

var s
var fails := 0

func _initialize() -> void:
	_run.call_deferred()

func _shot(name: String, out: String) -> void:
	s._sync()
	for i in range(3):
		await process_frame
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))
	print(name, ": ", s.tip_label.text)

func _expect(what: String, got, want) -> void:
	if got != want:
		fails += 1
		print("FAIL ", what, ": got ", got, ", want ", want)

func _press(b: Button) -> void:
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = b.get_global_rect().get_center()
		e.global_position = e.position
		root.push_input(e)
		await process_frame

func _key(code: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.pressed = down
		root.push_input(e)
		await process_frame

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[0]
	var phone := args.size() > 1
	if phone:
		root.size = Vector2i(440, 800)
		root.content_scale_size = Vector2i(440, 800)
	s = Sandbox.new()
	s.setup(DataLoader.load_json("res://data/sandbox.json"))
	root.add_child(s)
	s.set_process(false)
	s.sim.set_length(30.0)
	await _shot("m_start", out)
	if phone:
		quit()
		return
	var m = s.machine
	await _press(m.depth_buttons[1])
	_expect("depth + button", s.sim.depth, 45.0)
	await _press(m.gain_buttons[1])
	_expect("gain + button", s.sim.gain, 55.0)
	await _key(KEY_BRACKETLEFT)
	_expect("[ key", s.sim.depth, 34.0)
	await _key(KEY_MINUS)
	await _key(KEY_MINUS)
	_expect("- key", s.sim.gain, 45.0)
	await _key(KEY_EQUAL)
	await _key(KEY_BRACKETRIGHT)
	await _key(KEY_BRACKETRIGHT)
	await _key(KEY_BRACKETRIGHT)
	_expect("] stops at the deepest", s.sim.depth, 60.0)
	await _key(KEY_3)
	_expect("3 key", s.sim.freq_mhz, 5.0)
	await _press(m.freq_buttons[1])
	_expect("Medium button", s.sim.freq_mhz, 8.0)
	s.sim.reset_machine()
	m.refresh()
	_expect("reset", [s.sim.depth, s.sim.gain, s.sim.freq_mhz, m.freq_buttons[0].button_pressed], [34.0, 50.0, 12.0, true])
	for i in range(5):
		s.sim.set_depth_step(i)
		m.refresh()
		await _shot("m_depth_%d" % int(s.sim.depth), out)
	s.sim.set_gain(75)
	m.refresh()
	await _shot("m_depth_60_gain75", out)
	s.sim.reset_machine()
	for g in [0, 20, 30, 40, 60, 70, 80, 100]:
		s.sim.set_gain(g)
		m.refresh()
		await _shot("m_gain_%03d" % g, out)
	# Each frequency at the starting depth, then on a bundle moved down to 4.5 cm.
	for deep in [false, true]:
		s.sim.reset_machine()
		if deep:
			s.sim.set_depth_step(4)
			var down := Vector3(0, 0, 45.0 - s.sim.nerve_c.z)
			s.sim.nerve_c += down
			s.sim.artery_c += down
			for i in range(s.sim.vein_cs.size()):
				s.sim.vein_cs[i] += down
		for i in range(3):
			s.sim.set_frequency(i)
			m.refresh()
			await _shot("m_freq_%d%s" % [int(s.sim.freq_mhz), "_deep" if deep else ""], out)
	print("failures: ", fails)
	quit()
