extends SceneTree
## Switches on colour flow in the sandbox, checks what it does, and renders it with the probe upright,
## fanned each way, between beats, and with the veins pressed closed.
##   Godot --path . --script res://tools/snapshot_doppler.gd -- <out_dir>

const Sandbox = preload("res://scripts/sandbox.gd")
const DataLoader = preload("res://scripts/data_loader.gd")

var s
var fails := 0

func _initialize() -> void:
	_run.call_deferred()

func _expect(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
		print("FAIL ", what)

## Counts red and blue pixels inside a circle (image mm) or, with r = 0, in the whole image.
func _count(im: Image, at: Vector2, r: float) -> Vector2i:
	var rect: Rect2 = s.img.image_rect()
	var k: float = rect.size.y / s.sim.depth
	var red := 0
	var blue := 0
	for y in range(int(rect.size.y) - 30):
		for x in range(int(rect.size.x)):
			var mm := Vector2(x / k - s.sim.width * 0.5, y / k)
			if r > 0.0 and mm.distance_to(at) > r:
				continue
			var c := im.get_pixelv(Vector2i(s.img.global_position + rect.position) + Vector2i(x, y))
			if c.r > c.b + 0.2:
				red += 1
			elif c.b > c.r + 0.2:
				blue += 1
	return Vector2i(red, blue)

func _shot(name: String, out: String, rock: float, pressure: float, beat: float) -> Array:
	s.sim.rock = rock
	s.sim.pressure = pressure
	s.sim.time = 60.0 / 72.0 * (12.0 + beat)
	s.sim.update_basis()
	s._sync()
	for i in range(3):
		await process_frame
	var im := root.get_texture().get_image()
	im.save_png(out.path_join(name + ".png"))
	var r := []
	for c in [[s.sim.nerve_c, 2.2], [s.sim.artery_c, 2.4], [s.sim.vein_cs[1], 1.6]]:
		var p = s.sim.cross_section(c[0], 1.0)
		r.append(_count(im, p, c[1]))
	print(name, "  nerve ", r[0], "  artery ", r[1], "  vein ", r[2], "   (red, blue pixels)")
	_expect(r[0] == Vector2i.ZERO, name + ": the nerve has no colour")
	return r

func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0]
	s = Sandbox.new()
	var cfg = DataLoader.load_json("res://data/sandbox.json")
	# Hidden from learners for now.
	cfg["doppler"]["show"] = true
	s.setup(cfg)
	root.add_child(s)
	s.set_process(false)
	s.sim.set_length(24.0)
	await process_frame
	var b: Button = s.machine.colour_button
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = b.get_global_rect().get_center()
		e.global_position = e.position
		root.push_input(e)
		await process_frame
	_expect(s.sim.colour, "the Colour button switches it on")
	var up: Array = await _shot("c_upright", out, 0.0, 0.35, 0.15)
	await _shot("c_4", out, 4.0, 0.35, 0.15)
	var f1: Array = await _shot("c_fan+12", out, 12.0, 0.35, 0.15)
	var f2: Array = await _shot("c_fan-12", out, -12.0, 0.35, 0.15)
	var rest: Array = await _shot("c_between_beats", out, 12.0, 0.35, 0.95)
	var far: Array = await _shot("c_fan+20", out, 20.0, 0.35, 0.15)
	var shut: Array = await _shot("c_pressed", out, 20.0, 1.0, 0.15)
	var a1: Vector2i = f1[1]
	var a2: Vector2i = f2[1]
	_expect(up[1].x + up[1].y < (a1.x + a1.y) / 4, "almost no colour with the probe upright")
	_expect((a1.x > a1.y * 5 and a2.y > a2.x * 5) or (a1.y > a1.x * 5 and a2.x > a2.y * 5), "fanning the other way swaps red and blue")
	_expect(rest[1].x + rest[1].y < a1.x + a1.y, "less arterial colour between beats")
	_expect(far[2].x + far[2].y > 100, "the vein colours when fanned enough")
	_expect(shut[2].x + shut[2].y < 20, "pressing the vein closed stops its colour")
	# Drag the box away: the vessels lose their colour.
	s.sim.rock = 12.0
	s.sim.pressure = 0.35
	var old: Rect2 = s.sim.colour_box
	s.sim.move_colour_box(Vector2(-10, 8))
	var gone: Array = await _shot("c_box_moved", out, 12.0, 0.35, 0.15)
	_expect(gone[1] == Vector2i.ZERO, "no colour outside the box")
	s.sim.colour_box = old
	s.sim.colour = false
	var off: Array = await _shot("c_off", out, 12.0, 0.35, 0.15)
	_expect(off[1] == Vector2i.ZERO, "no colour when switched off")
	print("failures: ", fails)
	quit(1 if fails > 0 else 0)
