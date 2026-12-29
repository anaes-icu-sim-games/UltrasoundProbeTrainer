extends SceneTree
## The needle must never enter the nerve, wherever it starts and whatever the learner does.
## Run with --headless.

const Sandbox := preload("res://scripts/sandbox.gd")
const Sim := preload("res://scripts/sim.gd")
const Rules := preload("res://scripts/tip_hunt_rules.gd")
const TRIES := 60
var fails := 0
var closest := INF

func _init() -> void:
	_run.call_deferred()

func _expect(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
	print("ok   " if ok else "FAIL ", what)

## The closest any part of the needle comes, with the nerve at its widest.
func _gap(sim: Sim) -> float:
	var g := INF
	var ns: Vector2 = sim.nerve_scale() * sim.nerve_r
	for i in range(201):
		var p: Vector3 = sim.point_at(sim.length * i / 200.0)
		g = minf(g, Sim._ellipse_dist(Vector2(p.x - sim.nerve_c.x, p.z - sim.nerve_c.z), ns))
	return g

func _run() -> void:
	var cfg = JSON.parse_string(FileAccess.get_file_as_string("res://data/sandbox.json"))
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/lessons.json"))
	var pass_by := float(cfg["nerve"]["pass_by_mm"])
	for p in d["packages"]:
		for l in p["lessons"]:
			if l.get("steps", []).is_empty():
				continue
			var start := INF
			var ahead := INF
			var pushed := INF
			var s = Sandbox.new()
			s.setup(cfg, l, true)
			root.add_child(s)
			s.set_process(false)
			var moves: bool = "needle" in s.allowed or not s.follow.is_empty()
			for i in range(TRIES):
				s.step_i = i % l["steps"].size()
				s._apply_lesson_setup()
				start = minf(start, _gap(s.sim))
				ahead = minf(ahead, s.sim.nerve_gap(50.0))
				for j in range(600):
					s.sim.set_length(s.sim.length + 0.1)
				for pr in [0.0, 0.5, 1.0]:
					s.sim.pressure = pr
					pushed = minf(pushed, _gap(s.sim))
			closest = minf(closest, pushed)
			_expect(start >= 0.9 and pushed > 0.3, "%s: starts %.1f mm away, closest when pushed %.1f mm" % [l["title"], start, pushed])
			if moves and not s.creep:
				_expect(ahead >= pass_by, "%s: its line misses the nerve by %.1f mm" % [l["title"], ahead])
			s.queue_free()
			await process_frame
	# The final game: every type of needle, all of it clear of the nerve.
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var hunt = JSON.parse_string(FileAccess.get_file_as_string("res://data/tip_hunt.json"))
	var sim := Sim.new()
	sim.setup(cfg)
	var rules := Rules.new(sim, hunt)
	for t in hunt["needles"]:
		var g := INF
		for i in range(300):
			rules.hide_needle(t, rng)
			g = minf(g, _gap(sim))
		_expect(g >= 0.95, "final game, %s: never closer than %.1f mm" % [t["name"], g])
	# The sandbox: a lost needle can be advanced; then random pushing, turning and pressing.
	var line := INF
	for i in range(500):
		sim.lose_needle(rng)
		line = minf(line, sim.nerve_gap(50.0))
	_expect(line >= pass_by, "sandbox, 500 lost needles: every line misses the nerve, by %.1f mm or more" % line)
	var worst := INF
	var hits := 0
	for i in range(400):
		if i % 2 == 0:
			sim.reset_needle()
		else:
			sim.cross_needle()
			sim.entry.x = rng.randf_range(0.0, 10.0)
		sim.set_length(4.0)
		var aim := Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * 2.0
		for j in range(60):
			sim.steer(aim.x, aim.y)
		for j in range(500):
			var was := sim.at_nerve
			match rng.randi_range(0, 9):
				0: sim.steer(rng.randf_range(-3, 3), rng.randf_range(-3, 3))
				1: sim.pressure = rng.randf()
				2: sim.set_length(maxf(2.0, sim.length - rng.randf_range(0, 4)))
				_: sim.set_length(minf(50.0, sim.length + rng.randf_range(0, 0.6)))
			hits += int(sim.at_nerve and not was)
			worst = minf(worst, sim.nerve_gap() )
			if j % 25 == 0:
				worst = minf(worst, _gap(sim))
	_expect(hits > 100 and worst > 0.3, "sandbox, 200,000 random moves: pushed against the nerve %d times, never closer than %.2f mm" % [hits, worst])
	print("failures: ", fails)
	quit(1 if fails > 0 else 0)
