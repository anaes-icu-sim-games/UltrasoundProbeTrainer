extends SceneTree
## Checks the final game's rules and plays whole rounds with real key presses and clicks.
##   Godot --path . --script res://tools/tip_hunt_test.gd -- <out_dir> [phone]

const TipHunt = preload("res://scripts/tip_hunt.gd")
const Rules = preload("res://scripts/tip_hunt_rules.gd")
const Board = preload("res://scripts/tip_hunt_board.gd")
const Sim = preload("res://scripts/sim.gd")
const DataLoader = preload("res://scripts/data_loader.gd")
const DT := 0.02
const BOARD_FILE := "user://tip_hunt_test_scores.json"

var h
var out := ""
var fails := 0

func _initialize() -> void:
	_run.call_deferred()

func _expect(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
	print("ok   " if ok else "FAIL ", what)

func _wait(n: int) -> void:
	for i in range(n):
		await process_frame

func _key(code: Key, on: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = on
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func _click_at(at: Vector2, on: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = on
	e.position = at
	e.global_position = at
	root.push_input(e, true)

func _click(text: String) -> void:
	for b in h.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and b.text == text:
			var at: Vector2 = b.get_global_rect().get_center()
			_click_at(at, true)
			_click_at(at, false)
			return
	_expect(false, "button '%s' can be clicked" % text)

func _shot(name: String) -> void:
	await _wait(4)
	var full := Rect2(Vector2.ZERO, root.get_visible_rect().size).grow(1.0)
	for c in h.find_children("*", "Control", true, false):
		if c.is_visible_in_tree() and (c is Button or c is Label or c is LineEdit or c == h.stage) and not full.encloses(c.get_global_rect()):
			_expect(false, "%s: off the screen: %s" % [name, c.text.left(40) if "text" in c else "3D view"])
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))

## Holds a key until a probe value reaches where it should go. Time is stepped here, so a slow
## computer gives the same result.
func _hold(code: Key, value: Callable, goal: float) -> void:
	var way := signf(goal - value.call())
	_key(code, true)
	for i in range(2000):
		if (goal - value.call()) * way <= 0.0:
			break
		h._process(DT)
	_key(code, false)

func _test_rules(cfg: Dictionary, hunt: Dictionary) -> void:
	var sim := Sim.new()
	sim.setup(cfg)
	sim.place_targets(0.0)
	var r := Rules.new(sim, hunt)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for type in hunt["needles"]:
		var bad := 0
		var lo := INF
		var hi := 0.0
		for i in range(40):
			r.hide_needle(type, rng)
			var c := r.shortest_correction()
			if sim.tip_in_view() or c["mm"] == INF or sim.tip_in_vessel() != "" or sim.tip_to_nerve() < 1.0:
				bad += 1
			var blind: bool = type.get("nothing_shows", false)
			var spare: float = c["allowance"] - c["mm"]
			if (r.shaft_showing() < 2.0) != blind or not is_equal_approx(spare, 10.0 if blind else 2.0):
				bad += 1
			lo = minf(lo, c["mm"])
			hi = maxf(hi, c["mm"])
		_expect(bad == 0, "40 '%s' needles start hidden with the right spare movement, clear of the nerve and vessels, and can be found (shortest %.1f to %.1f mm)" % [type["id"], lo, hi])
	# Sliding along until only the needle's end is under the probe must not count.
	var slipped := 0
	for yaw in range(8, 31):
		sim.reset_probe()
		sim.reset_needle()
		sim.needle_yaw = yaw
		sim.update_needle_dir()
		sim.set_length(30.0)
		for x in range(-6, 20):
			for y in range(-10, 41):
				sim.pos = Vector2(x, y * 0.4)
				sim.update_basis()
				if r.check() == Rules.FOUND:
					slipped += 1
	_expect(slipped == 0, "a needle 8 to 30 degrees off the probe never counts as found, wherever the probe slides")
	_expect(r.points(14.0, 14.0, 0, 0) == 1000, "movement within the allowance earns 1,000")
	_expect(r.points(28.0, 14.0, 0, 0) == 650 and r.points(28.0, 14.0, 1, 0) == 550, "the design document's example: 650, or 550 with a wrong call")
	_expect(r.points(28.0, 14.0, 20, 4) == 0, "points never go below 0")
	var total := 0
	for i in range(5):
		total += r.points(1.0, 1.0, 0, i)
	_expect(total == 6000, "a perfect round is 6,000")

func _test_board(hunt: Dictionary) -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(BOARD_FILE))
	var b := Board.new(hunt["board"], BOARD_FILE)
	var rng := RandomNumberGenerator.new()
	var longest := 0
	for a in hunt["board"]["first"]:
		for c in hunt["board"]["second"]:
			longest = maxi(longest, ("%s %s 99" % [a, c]).length())
	_expect(longest <= int(hunt["board"]["name_length"]), "every made-up name fits (longest %d)" % longest)
	_expect(b.add("Nobody", 0) == -1, "a score of 0 is not kept")
	for i in range(12):
		b.add(b.made_up_name(rng), 1000 + i * 100)
	_expect(b.scores.size() == 10 and b.scores[0]["score"] == 2100 and b.scores[9]["score"] == 1200, "only the best ten are kept, best first")
	_expect(b.add("Late\nand far too long a name", 2100) == 1, "an equal score goes below the earlier one")
	_expect(b.add("Too low", 1200) == -1, "a score that only equals tenth place does not get on")
	var again := Board.new(hunt["board"], BOARD_FILE)
	_expect(again.scores == b.scores and again.scores[1]["name"] == "Late and far too", "the board is still there next time, with names tidied")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(BOARD_FILE))

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://"
	var phone := args.has("phone")
	var cfg = DataLoader.load_json("res://data/sandbox.json")
	var hunt = DataLoader.load_json("res://data/tip_hunt.json")
	if not phone:
		_test_rules(cfg, hunt)
		_test_board(hunt)
	root.size = Vector2i(440, 800) if phone else Vector2i(1280, 720)
	root.content_scale_size = root.size
	h = TipHunt.new()
	h.setup(cfg, hunt, BOARD_FILE)
	h.rng.seed = 3
	h.control_mode = "arrows" if phone else "keys"
	h._apply_control_mode()
	h.set_process(false)
	root.add_child(h)
	await _shot("hunt_start")
	_click("Start")
	await _wait(2)
	_expect(h.state == h.HUNTING, "Start hides the first needle")
	_expect(not h.view3d.show_targets and not h.img.show_tip, "no 3D needle and no tip box while hunting")
	await _shot("hunt_hidden")
	if phone:
		await _wait(2)
		var y0: Vector2 = h.sim.pos
		for it in h.arrows.items:
			if it["id"] == "across+":
				_click_at(h.arrows.get_global_transform() * it["pos"], true)
				break
		for i in range(20):
			h._process(DT)
		_click_at(Vector2(5, 5), false)
		_expect(h.sim.pos != y0 and h.slide_used > 1.0, "holding an arrow slides the probe and is counted")
	_click("Got it")
	_expect(h.wrong_calls == 1 and h.state == h.HUNTING, "a wrong 'Got it' is counted and the hunt goes on")
	await _shot("hunt_wrong")
	var expected := 0
	for i in range(5):
		if i == 3:
			_click("Skip")
			_expect(h.rules.check() == Rules.FOUND, "Skip puts the probe where the needle can be seen")
			_expect(h.streak == 0 and h.score == expected, "a skipped needle scores 0 and ends the streak")
			await _shot("hunt_skipped")
			_click("Next needle")
			continue
		# Slide until the middle of the probe is over the needle's line, then rotate to match it.
		var off := func() -> float: return h.sim.pos.y - h.sim.entry.y - (h.sim.pos.x - h.sim.entry.x) * tan(deg_to_rad(h.sim.needle_yaw))
		_hold(KEY_W if off.call() < 0.0 else KEY_S, off, 0.0)
		_hold(KEY_E if h.sim.turn < -h.sim.needle_yaw else KEY_Q, func(): return h.sim.turn, -h.sim.needle_yaw)
		var due: int = h.rules.points(h.rules.movement(h.slide_used, h.angle_used), h.shortest["allowance"], h.wrong_calls, h.streak)
		if phone:
			_click("Got it")
		else:
			h._unhandled_input(_enter())
		_expect(h.state == h.SHOWN, "needle %d (%s) is found with the keys" % [i + 1, h.needles[i]["id"]])
		expected += due
		_expect(h.score == expected, "needle %d scores %d" % [i + 1, due])
		_expect(h.view3d.show_targets, "the needle is shown afterwards")
		await _shot("hunt_found_%d" % (i + 1))
		_click("Next needle" if i < 4 else "See your score")
		await _wait(1)
	_expect(h.state == h.FINISHED and h.finds == 4, "the round ends after five needles")
	await _shot("hunt_finish")
	if h.name_edit == null:
		_expect(false, "the score can be saved")
		quit(1)
		return
	var before: String = h.name_edit.text
	_click("Shuffle")
	_expect(h.name_edit.text != before, "Shuffle gives another name")
	h.name_edit.text = "Wobbly Probe 42"
	_click("Save")
	_expect(h.board.scores.size() == 1 and h.board.scores[0] == {"name": "Wobbly Probe 42", "score": expected, "date": Time.get_date_string_from_system()}, "the score is saved under the chosen name")
	for i in range(9):
		h.board.add(h.board.made_up_name(h.rng), 1500 + 300 * i)
	h._show_start()
	await _shot("hunt_board")
	_click("Start")
	_expect(h.state == h.HUNTING and h.score == 0, "a new round starts from 0")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(BOARD_FILE))
	print("%d failed" % fails)
	quit(1 if fails > 0 else 0)

func _enter() -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = KEY_ENTER
	e.pressed = true
	return e
