extends SceneTree
## Drives the sandbox with simulated key presses and prints the state, to catch script errors.
##   Godot --headless --path . --script res://tools/smoke_test.gd

const Sandbox = preload("res://scripts/sandbox.gd")
const DataLoader = preload("res://scripts/data_loader.gd")

func _initialize() -> void:
	_run.call_deferred()

func _key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)

func _hold(code: Key, frames: int) -> void:
	_key(code, true)
	for i in range(frames):
		await process_frame
	_key(code, false)
	await process_frame

func _run() -> void:
	var s = Sandbox.new()
	s.setup(DataLoader.load_json("res://data/sandbox.json"))
	root.add_child(s)
	await process_frame
	for code in [KEY_SPACE, KEY_W, KEY_UP, KEY_RIGHT, KEY_E, KEY_R, KEY_D, KEY_J, KEY_B]:
		await _hold(code, 20)
		print(OS.get_keycode_string(code), ": pos ", s.sim.pos, " turn ", snappedf(s.sim.turn, 0.1), " heel ", snappedf(s.sim.heel, 0.1), " rock ", snappedf(s.sim.rock, 0.1), " p ", snappedf(s.sim.pressure, 0.01), " len ", snappedf(s.sim.length, 0.1), " blind ", snappedf(s.blind_mm, 0.1), " | ", s.tip_label.text)
	await _hold(KEY_T, 1)
	for target in [4.0, 10.0, 20.0, 35.0]:
		s.sim.reset_needle()
		s.sim.set_length(target)
		await _hold(KEY_I, 600)
		print("depth ", target, " mm: allowance ", snappedf(s.sim.redirect_allowance(), 0.1), " used ", snappedf(s.sim.redirect_used(), 0.1), " angle ", snappedf(s.sim.needle_angle, 0.1), " segs ", s.sim.seg_start.size(), " | ", s.info_label.text.get_slice("Redirect: ", 1))
	await _hold(KEY_B, 900)
	print("withdrawn: len ", snappedf(s.sim.length, 0.1), " segs ", s.sim.seg_start.size(), " angle ", snappedf(s.sim.needle_angle, 0.1))
	await _hold(KEY_I, 300)
	print("re-angled near skin: angle ", snappedf(s.sim.needle_angle, 0.1), " segs ", s.sim.seg_start.size())
	await _hold(KEY_N, 1)
	print("after N: ", s.tip_label.text, " yaw ", snappedf(s.sim.needle_yaw, 0.1), " entry ", s.sim.entry)
	await _hold(KEY_TAB, 1)
	print("guide visible ", s.guide_box.visible)
	quit()
