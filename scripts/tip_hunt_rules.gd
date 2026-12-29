extends RefCounted
## The rules of the final game: hides needles, decides when one is found, and works out the points.
## All its numbers are in data/tip_hunt.json.

const Sim := preload("res://scripts/sim.gd")

enum { FOUND, NO_TIP, TOO_LITTLE_UNDER_PROBE, SHAFT_NOT_LINED_UP }
const SAMPLES := 60

var sim: Sim
var rules: Dictionary

func _init(a_sim: Sim, a_rules: Dictionary) -> void:
	sim = a_sim
	rules = a_rules

## Hides a needle of one type with its tip out of view and clear of the nerve and vessels, and puts
## the probe at its start. A piece of shaft shows, unless this type is the one where nothing does.
func hide_needle(type: Dictionary, rng: RandomNumberGenerator) -> void:
	for i in range(500):
		sim.reset_probe()
		sim.reset_needle()
		sim.entry.y = _either_way(type["offset_mm"], rng)
		sim.needle_yaw = _either_way(type["yaw_deg"], rng)
		sim.needle_angle = _between(type["angle_deg"], rng)
		sim.update_needle_dir()
		sim._straight_path()
		sim.set_length(_between(type["length_mm"], rng))
		sim.turn = _either_way(type["probe_turn_deg"], rng)
		sim.update_basis()
		var shows := shaft_showing() >= float(rules["shaft_showing_mm"])
		if shows == bool(type.get("nothing_shows", false)):
			continue
		if not sim.tip_in_view() and sim.tip_in_vessel() == "" and sim.tip_to_nerve() >= float(rules["clear_of_nerve_mm"]):
			return
	push_error("No good position found for needle type " + str(type["id"]))

static func _between(r: Array, rng: RandomNumberGenerator) -> float:
	return rng.randf_range(float(r[0]), float(r[1]))

static func _either_way(r: Array, rng: RandomNumberGenerator) -> float:
	return _between(r, rng) * (1.0 if rng.randf() < 0.5 else -1.0)

## Length of needle (mm) in the image and the beam now.
func shaft_showing() -> float:
	var seen := 0
	for i in range(SAMPLES + 1):
		var p := sim.to_image(sim.point_at(sim.length * float(i) / SAMPLES))
		if sim.in_image(p.x, p.y) and absf(p.z) < sim.sigma(p.y) * 1.2:
			seen += 1
	return sim.length * seen / (SAMPLES + 1)

## FOUND, or what is still missing. This is not sim.shaft_visible(), which also counts the part of the
## needle beyond the ends of the image and so never reaches 90%.
func check() -> int:
	if not sim.tip_in_view():
		return NO_TIP
	var under := 0
	var in_beam := 0
	for i in range(SAMPLES + 1):
		var p := sim.to_image(sim.point_at(sim.length * float(i) / SAMPLES))
		if sim.in_image(p.x, p.y):
			under += 1
			if absf(p.z) < sim.sigma(p.y) * 1.2:
				in_beam += 1
	if float(under) / (SAMPLES + 1) < float(rules["finish"]["needle_under_probe"]):
		return TOO_LITTLE_UNDER_PROBE
	if float(in_beam) / maxi(under, 1) < float(rules["finish"]["shaft_in_beam"]):
		return SHAFT_NOT_LINED_UP
	return FOUND

## Puts the probe squarely over the needle, with its middle where it started. Returns how far that is
## from the probe's starting place, in the same form as shortest_correction().
func line_up(start_turn: float) -> Dictionary:
	sim.reset_probe()
	sim.pos.y = sim.entry.y - sim.entry.x * tan(deg_to_rad(sim.needle_yaw))
	sim.turn = -sim.needle_yaw
	sim.update_basis()
	return {"across": sim.pos.y, "turn": sim.turn - start_turn,
		"mm": movement(absf(sim.pos.y), absf(sim.turn - start_turn))}

## Slide and angles as one figure, in mm.
func movement(slide_mm: float, angles_deg: float) -> float:
	return slide_mm + angles_deg / float(rules["score"]["deg_per_mm"])

## The shortest slide across plus rotation that finds the needle from where the probe is now, as
## {"across": mm, "turn": deg, "mm": movement}. "allowance" is the movement that still earns full marks.
## Leaves the probe where it was.
func shortest_correction() -> Dictionary:
	var pos := sim.pos
	var turn := sim.turn
	var across := sim.across_h()
	var best := {"across": 0.0, "turn": 0.0, "mm": INF}
	for ti in range(-40, 41):
		for yi in range(-24, 25):
			var mm := movement(absf(yi * 0.5), absf(ti))
			if mm >= best["mm"]:
				continue
			sim.pos = pos + across * yi * 0.5
			sim.turn = turn + ti
			sim.update_basis()
			if check() == FOUND:
				best = {"across": yi * 0.5, "turn": float(ti), "mm": mm}
	sim.pos = pos
	sim.turn = turn
	sim.update_basis()
	var shows := shaft_showing() >= float(rules["shaft_showing_mm"])
	best["allowance"] = best["mm"] + float(rules["score"]["spare_mm" if shows else "blind_spare_mm"])
	return best

## Points for economy of movement, before wrong calls and the streak.
func economy(used_mm: float, allowance_mm: float) -> int:
	return roundi(float(rules["score"]["economy"]) * minf(1.0, allowance_mm / maxf(used_mm, 0.001)))

## How much a run of clean finds multiplies the next needle's points.
func multiplier(streak: int) -> float:
	var sc: Dictionary = rules["score"]
	return 1.0 + minf(streak * float(sc["streak_step"]), float(sc["streak_max"]))

func points(used_mm: float, allowance_mm: float, wrong_calls: int, streak: int) -> int:
	var sc: Dictionary = rules["score"]
	var base := int(sc["found"]) + economy(used_mm, allowance_mm) - wrong_calls * int(sc["wrong_call"])
	return roundi(maxi(base, 0) * multiplier(streak))
