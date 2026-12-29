extends SceneTree
## Checks every lesson in data/lessons.json can be completed: for each step it searches the lesson's
## allowed movements for a probe pose (and needle depth) that passes the step's check.
##   Godot --headless --path . --script res://tools/lesson_test.gd

const Sandbox = preload("res://scripts/sandbox.gd")
const DataLoader = preload("res://scripts/data_loader.gd")

const RANGES := {
	"y": [-10.0, 20.0, 0.25], "x": [-10.0, 10.0, 0.5], "turn": [-40.0, 40.0, 1.0],
	"rock": [-20.0, 20.0, 0.5], "heel": [-20.0, 20.0, 1.0], "pressure": [0.0, 1.0, 0.02]}
const MOVE_KEYS := {"slide": ["y", "x"], "turn": ["turn"], "rock": ["rock"], "heel": ["heel"], "press": ["pressure"]}

var s
var fails := 0

func _initialize() -> void:
	_run.call_deferred()

func _getv(k: String) -> float:
	match k:
		"x": return s.sim.pos.x
		"y": return s.sim.pos.y
		"turn": return s.sim.turn
		"rock": return s.sim.rock
		"heel": return s.sim.heel
	return s.sim.pressure

func _setv(k: String, v: float) -> void:
	match k:
		"x": s.sim.pos.x = v
		"y": s.sim.pos.y = v
		"turn": s.sim.turn = v
		"rock": s.sim.rock = v
		"heel": s.sim.heel = v
		"pressure": s.sim.pressure = v
	s.sim.update_basis()

func _keys() -> Array:
	var r := []
	for m in s.allowed:
		r.append_array(MOVE_KEYS.get(m, []))
	return r

func _ok(c: Dictionary) -> bool:
	if str(c["type"]) == "confirm_tip":
		return s.sim.tip_in_view()
	if str(c["type"]) == "labels" and not s.img.show_labels:
		s._toggle_labels()
	if str(c["type"]) == "midline":
		s.sim.midline = true
	return s._check(c)

## Machine settings: the starting ones must be wrong, and some of the settings the lesson's controls
## can reach must be right. Prints how many are.
func _settings(c: Dictionary) -> bool:
	if s._check(c):
		print("FAIL starts with the right settings")
		return false
	var d0: int = s.sim.depth_i
	var g0: float = s.sim.gain
	var f0: int = s.sim.freq_i
	var right := []
	for d in (range(5) if "depth" in s.controls else [d0]):
		for gi in (range(21) if "gain" in s.controls else [-1]):
			for f in (range(3) if "frequency" in s.controls else [f0]):
				s.sim.set_depth_step(d)
				s.sim.set_gain(g0 if gi < 0 else gi * 5.0)
				s.sim.set_frequency(f)
				if s._check(c):
					right.append([d, s.sim.gain, f])
				elif s._settings_problem(c) == "":
					return false
	print("     right settings (depth step, gain, frequency): ", right)
	if right.is_empty():
		return false
	s.sim.set_depth_step(right[0][0])
	s.sim.set_gain(right[0][1])
	s.sim.set_frequency(right[0][2])
	return true

## Nearest single-movement change that passes; then pairs of movements.
func _search(c: Dictionary) -> bool:
	if _ok(c):
		return true
	var keys := _keys()
	var best := []
	for k in keys:
		var r: Array = RANGES[k]
		var v0 := _getv(k)
		var v: float = r[0]
		while v <= r[1] + 0.0001:
			_setv(k, v)
			if _ok(c):
				best.append([absf(v - v0), k, v])
			v += r[2]
		_setv(k, v0)
	if best.is_empty():
		for i in range(keys.size()):
			for j in range(i + 1, keys.size()):
				var a: String = keys[i]
				var b: String = keys[j]
				var a0 := _getv(a)
				var b0 := _getv(b)
				var ra: Array = RANGES[a]
				var rb: Array = RANGES[b]
				var va: float = ra[0]
				while va <= ra[1]:
					var vb: float = rb[0]
					while vb <= rb[1]:
						_setv(a, va)
						_setv(b, vb)
						if _ok(c):
							return true
						vb += rb[2] * 2.0
					va += ra[2] * 2.0
				_setv(a, a0)
				_setv(b, b0)
		return false
	best.sort_custom(func(p, q): return p[0] < q[0])
	_setv(best[0][1], best[0][2])
	return true

## Advance the needle in 0.5 mm steps, re-finding the tip whenever it is lost.
func _reach_nerve(c: Dictionary) -> bool:
	var tip_only := {"type": "tip_in_view"}
	for i in range(200):
		if s._check(c):
			return true
		if not s.sim.tip_in_view():
			if not _search(tip_only):
				return false
		s.sim.set_length(s.sim.length + 0.5)
		if s.sim.at_nerve or s._past_nerve():
			return false
	return false

## Lets the needle move by itself, re-finding the tip whenever it is lost.
func _follow() -> bool:
	s.running = true
	for i in range(1000):
		if s.arrived:
			return true
		s._slip_tick(0.1)
		if not s.sim.tip_in_view() and not _search({"type": "tip_in_view"}):
			return false
		if s.hands_on:
			var go: bool = s.sim.tip_to_nerve() > s._near_mm() - 0.15
			if go:
				s.sim.set_length(s.sim.length + 0.2)
			s._hands_tick(0.1, go)
		else:
			s._follow_tick(0.1)
	return false

func _run() -> void:
	var cfg = DataLoader.load_json("res://data/sandbox.json")
	var lessons = DataLoader.load_json("res://data/lessons.json")
	for pk in lessons["packages"]:
		for l in pk["lessons"]:
			if l.has("kind"):
				continue  # machine_lessons_test.gd plays the probe choice
			s = Sandbox.new()
			s.setup(cfg, l, true)
			root.add_child(s)
			s.set_process(false)
			var ok := true
			for si in range(l["steps"].size()):
				var c: Dictionary = l["steps"][si]["check"]
				var got := false
				match str(c["type"]):
					"reach_nerve":
						got = _reach_nerve(c)
					"follow":
						got = _follow()
					"confirm_settings":
						got = _settings(c)
					_:
						got = _search(c)
				if not got:
					print("FAIL ", l["id"], " step ", si + 1, " ", c)
					ok = false
					fails += 1
					break
				if str(c["type"]) in ["confirm_tip", "confirm_settings"]:
					s._on_confirm()
					if s.revealed and not s.done:
						s.reveal_t = 1.0
						s._on_confirm()  # Next needle
				else:
					s._step_tick(0.5)
			if ok and not s.done:
				print("FAIL ", l["id"], " did not finish")
				fails += 1
			elif ok:
				print("ok   ", l["id"], " done=", s.done, " | ", s.step_label.text.left(140))
			s.queue_free()
			await process_frame
	print("failures: ", fails)
	quit()
