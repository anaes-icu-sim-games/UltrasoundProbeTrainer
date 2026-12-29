extends SceneTree
## Checks the sandbox's out-of-plane needle with real key presses, and renders it with the probe before,
## at and beyond the tip, for comparing with phantom clip 32.
##   Godot --path . --script res://tools/snapshot_cross.gd -- <out_dir>

const Sandbox = preload("res://scripts/sandbox.gd")
const DataLoader = preload("res://scripts/data_loader.gd")

var s
var fails := 0

func _initialize() -> void:
	_run.call_deferred()

func _expect(what: String, ok: bool) -> void:
	print("ok    " if ok else "FAIL  ", what)
	if not ok:
		fails += 1

func _key(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)

func _press(code: Key) -> void:
	_key(code, true)
	await process_frame
	_key(code, false)
	await process_frame

## Holds a key until the condition is met, or gives up after a few seconds' worth of frames.
func _hold_until(code: Key, cond: Callable) -> bool:
	_key(code, true)
	for i in range(900):
		await process_frame
		if cond.call():
			break
	_key(code, false)
	await process_frame
	return cond.call()

func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	s = Sandbox.new()
	s.setup(DataLoader.load_json("res://data/sandbox.json"))
	root.add_child(s)
	await process_frame
	await _press(KEY_O)
	_expect("O puts the needle out of plane, tip in the beam", s.sim.yaw_mid == 90.0 and s.sim.tip_in_view())
	_expect("the button says so", s.plane_button.text == "Needle: out of plane")
	# Small steps: probe ahead, tip gone, advance, tip back.
	_expect("probe ahead of the tip loses it", await _hold_until(KEY_W, func(): return s.tip_label.text == "Needle not in view"))
	_expect("advancing brings the tip back", await _hold_until(KEY_SPACE, func(): return s.sim.tip_in_view()))
	_expect("and is not counted as an error", s.blind_mm == 0.0)
	_expect("advancing on is counted", await _hold_until(KEY_SPACE, func(): return s.blind_mm > 1.0))
	_expect("the image then shows shaft", s.tip_label.text == "Shaft seen, tip not in view")
	var x: float = s.sim.tip().x
	await _hold_until(KEY_L, func(): return s.sim.tip().x > x + 0.3)
	_expect("L aims the tip to the right", s.sim.tip().x > x + 0.2)
	_expect("the needle stays straight", s.sim.path_points().size() == 2)
	await _press(KEY_O)
	_expect("O again puts it back in plane", s.sim.yaw_mid == 0.0 and absf(s.sim.dir.y) < 0.001 and s.sim.tip_in_view())

	await _press(KEY_O)
	s.set_process(false)
	for a in [35.0, 45.0, 55.0]:
		for d in [-4.0, -1.5, 0.0, 1.5]:
			s.sim.needle_angle = a
			s.sim.length = 14.0 / sin(deg_to_rad(a))
			s.sim.update_needle_dir()
			s.sim._straight_path()
			s.sim.pos = Vector2(0, s.sim.tip().y + d)
			s.sim.update_basis()
			s._sync()
			for i in range(2):
				await process_frame
			root.get_texture().get_image().save_png(out.path_join("cross_%d_%s.png" % [a, str(d)]))
			var seen: String = s.tip_label.text
			_expect("%d deg, probe %+.1f mm from the tip: %s" % [a, d, seen], seen == ("Tip in view" if d == 0.0 else ("Shaft seen, tip not in view" if d < 0.0 else "Needle not in view")))
	print("fails: ", fails)
	quit(1 if fails > 0 else 0)
