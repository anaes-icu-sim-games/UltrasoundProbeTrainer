extends RefCounted
## Geometry of the probe, its beam, the needle and the fake nerve, all in millimetres.
## World axes follow the recording guide: +x right along the probe at zero (marker on the left),
## +y away from the operator, +z down into the phantom.
## Probe angles: turn + = clockwise from above, heel + = right end down, rock + = far edge down.

var cfg: Dictionary

# Probe pose.
var pos := Vector2.ZERO
var turn := 0.0
var heel := 0.0
var rock := 0.0
var pressure := 0.35

# Beam basis, rebuilt by update_basis(): u = along the image (lateral), n = across (slab normal),
# w = beam direction into the tissue.
var origin := Vector3.ZERO
var u := Vector3(1, 0, 0)
var n := Vector3(0, 1, 0)
var w := Vector3(0, 0, 1)
# Direction the sound actually travels, used for how brightly the needle reflects. Heel-toe tilts
# this by the full angle, but only partly moves the image (see update_basis).
var w_ac := Vector3(0, 0, 1)

# Needle, in tissue coordinates (uncompressed). The needle is always straight: a redirect re-aims the
# whole needle about the skin entry point, limited by how deep it is (see redirect_allowance).
# The path arrays hold one straight segment; they are kept as arrays so the drawing code is general.
var entry := Vector3(-25, 0, 0)
var dir := Vector3(1, 0, 0)
var length := 14.0
## True once the needle has been pushed against the nerve, until it is drawn back or turned away. The
## needle never goes in: it stops at the edge.
var at_nerve := false
var needle_angle := 30.0
var needle_yaw := 0.0
## The middle of the range the needle can be aimed in: 0 in plane, 90 for one that crosses the beam.
var yaw_mid := 0.0
var seg_start: Array[Vector3] = []
var seg_dir: Array[Vector3] = []
var seg_at: Array[float] = []
const MAX_SEGMENTS := 16
# Direction of the track the needle made in the tissue, set while it is near the skin.
var track_dir := Vector3(1, 0, 0)

# Fake nerve: a cylinder running along y (so it is seen in short axis when the needle is in plane).
var nerve_c := Vector3(12, 0, 22)
var nerve_r := 3.0

# Neurovascular bundle next to the nerve, also running along y. The artery pulses and does not
# compress; the vein flattens as probe pressure rises.
var artery_c := Vector3(17.5, 0, 26.5)
var artery_r0 := 2.0
var vein_cs: Array[Vector3] = []
var vein_r0s: Array[float] = []
var time := 0.0
# Speckle decorrelation from sliding along the probe (mm of equivalent out-of-plane shift).
var speckle_shift := 0.0

var width := 38.0
var depth := 34.0

# Machine settings.
var depth_i := 0
var gain := 50.0
var freq_i := 0
var freq_mhz := 12.0
## Shows the centre line on the image and the matching mark on the probe.
var midline := false
## Radius (mm) of a curved probe's face, or 0 for the linear probe. Only the probe pictures use it.
var curve_r := 0.0
var curve_half := 0.0
## Colour flow (Doppler), and its box on the image in mm (x = 0 at the probe centre, y = depth).
var colour := false
var colour_box := Rect2()

func setup(c: Dictionary) -> void:
	cfg = c
	width = float(cfg["image"]["width_mm"])
	reset_machine()
	place_targets(0.0)
	reset_probe()
	reset_needle()

## Puts the nerve and vessels where data/sandbox.json has them, moved down by deeper (mm).
func place_targets(deeper: float) -> void:
	var down := Vector3(0, 0, deeper)
	var nv: Dictionary = cfg["nerve"]
	nerve_c = _v3(nv["centre_mm"]) + down
	nerve_r = float(nv["radius_mm"])
	var vs: Dictionary = cfg.get("vessels", {})
	if vs.has("artery"):
		artery_c = _v3(vs["artery"]["centre_mm"]) + down
		artery_r0 = float(vs["artery"]["radius_mm"])
	vein_cs.clear()
	vein_r0s.clear()
	for v in vs.get("veins", []):
		vein_cs.append(_v3(v["centre_mm"]) + down)
		vein_r0s.append(float(v["radius_mm"]))

## Machine settings back to their starting values.
func reset_machine() -> void:
	var mc: Dictionary = cfg["machine"]
	set_depth_step(int(mc["start_depth_step"]))
	set_gain(float(mc["start_gain"]))
	set_frequency(int(mc["start_frequency"]))
	midline = false
	colour = false
	var bx: Array = cfg["doppler"]["box_mm"]
	colour_box = Rect2(float(bx[0]), float(bx[1]), float(bx[2]), float(bx[3]))

func set_depth_step(i: int) -> void:
	var steps: Array = cfg["machine"]["depth_steps_mm"]
	depth_i = clampi(i, 0, steps.size() - 1)
	depth = float(steps[depth_i])

func set_gain(v: float) -> void:
	gain = clampf(v, 0.0, 100.0)

## Brightness added to (or taken from) the picture by the gain setting; 0 at the starting gain.
func gain_shift() -> float:
	var mc: Dictionary = cfg["machine"]
	var g0 := float(mc["start_gain"])
	if gain >= g0:
		return float(mc["brightest_shift"]) * pow((gain - g0) / maxf(100.0 - g0, 1.0), float(mc["gain_curve_up"]))
	return -float(mc["darkest_shift"]) * pow((g0 - gain) / maxf(g0, 1.0), float(mc["gain_curve_down"]))

## There-and-back loss (dB) the machine can make up for, set by where the highest frequency gives out.
func loss_limit_db() -> float:
	var mc: Dictionary = cfg["machine"]
	return 2.0 * float(mc["attenuation_db_per_cm_mhz"]) * float(mc["fade_reference_mhz"]) * float(mc["fade_reference_depth_mm"]) * 0.1

## How far structures at image depth t (mm) have sunk into the speckle at this frequency (0 to 1).
func faded(t: float) -> float:
	var mc: Dictionary = cfg["machine"]
	var db := 2.0 * float(mc["attenuation_db_per_cm_mhz"]) * freq_mhz * t * 0.1 - loss_limit_db()
	return smoothstep(0.0, 1.0, maxf(0.0, db) / float(mc["fade_span_db"]))

func set_frequency(i: int) -> void:
	var fs: Array = cfg["machine"]["frequencies"]
	freq_i = clampi(i, 0, fs.size() - 1)
	freq_mhz = float(fs[freq_i]["mhz"])

## Size of the finest detail compared with the highest frequency: detail follows wavelength.
func coarse() -> float:
	return float(cfg["machine"]["fade_reference_mhz"]) / freq_mhz

## Whether the settings would let you make out a tip that is in the beam: "" if so, else what is wrong
## ("dark", "bright" or "deep"). An estimate from the brightness the image shader gives the tip.
func tip_hidden_by() -> String:
	var t := to_image(tip()).y
	var f := faded(t)
	var tip_v := 0.8 * (0.45 + 0.55 * sqrt(specular())) * (1.0 - f)
	if tip_v < 0.15:
		return "deep"
	if tip_v + gain_shift() < 0.15:
		return "dark"
	if gain_shift() > float(cfg["machine"]["tip_buried_shift"]):
		return "bright"
	return ""

static func _v3(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))

func reset_probe() -> void:
	pos = Vector2.ZERO
	turn = 0.0
	heel = 0.0
	rock = 0.0
	pressure = float(cfg["probe"]["start_pressure"])
	update_basis()

func reset_needle() -> void:
	var nd: Dictionary = cfg["needle"]
	entry = _v3(nd["entry_mm"])
	needle_angle = float(nd["angle_deg"])
	yaw_mid = 0.0
	needle_yaw = float(nd["yaw_deg"])
	length = float(nd["start_length_mm"])
	at_nerve = false
	update_needle_dir()
	_straight_path()

## Puts the needle a little out of plane so the tip has to be found.
func lose_needle(rng: RandomNumberGenerator) -> void:
	var nd: Dictionary = cfg["needle"]
	yaw_mid = 0.0
	at_nerve = false
	entry = _v3(nd["entry_mm"])
	var off := float(nd["lost_entry_offset_mm"])
	entry.y = rng.randf_range(-off, off)
	var yaw := float(nd["lost_yaw_deg"])
	needle_yaw = rng.randf_range(-yaw, yaw)
	if absf(needle_yaw) < yaw * 0.4:
		needle_yaw = signf(needle_yaw + 0.001) * yaw * 0.4
	var ar: Array = nd["lost_angle_range_deg"]
	# It can be advanced in the sandbox, so the whole line it is aimed along has to miss the nerve.
	for i in range(200):
		needle_angle = rng.randf_range(float(ar[0]), float(ar[1]))
		update_needle_dir()
		if nerve_gap(float(nd["max_length_mm"])) >= float(cfg["nerve"]["pass_by_mm"]):
			break
	length = rng.randf_range(18.0, 30.0)
	_straight_path()

## Puts the needle out of plane: it enters beside the middle of the probe, on the near side, and
## crosses the beam. It starts with its tip in the beam (probe at its starting position).
func cross_needle() -> void:
	var nd: Dictionary = cfg["needle"]["out_of_plane"]
	entry = _v3(nd["entry_mm"])
	yaw_mid = 90.0
	needle_yaw = 90.0
	needle_angle = float(nd["angle_deg"])
	length = float(nd["start_length_mm"])
	at_nerve = false
	update_needle_dir()
	_straight_path()

func update_needle_dir() -> void:
	var a := deg_to_rad(needle_angle)
	var y := deg_to_rad(needle_yaw)
	dir = Vector3(cos(a) * cos(y), cos(a) * sin(y), sin(a)).normalized()

func _straight_path() -> void:
	seg_start = [entry]
	seg_dir = [dir]
	seg_at = [0.0]
	track_dir = dir

func _angles_from(d: Vector3) -> void:
	needle_angle = rad_to_deg(asin(clampf(d.z, -1.0, 1.0)))
	needle_yaw = rad_to_deg(atan2(d.y, d.x))

## The closest (mm) the inserted needle, or a needle this long in this direction, comes to the nerve.
func nerve_gap(l := -1.0) -> float:
	var c := Vector2(nerve_c.x - entry.x, nerve_c.z - entry.z)
	var d := Vector2(dir.x, dir.z)
	var along := clampf(c.dot(d) / maxf(d.length_squared(), 0.0001), 0.0, length if l < 0.0 else l)
	return (c - d * along).length() - nerve_r

## How far the needle can go in this direction before it reaches the edge of the nerve (INF if it passes
## by). The edge allows for the thickness of the needle and for the nerve widening under pressure, so
## pressing the probe can never bring the nerve onto the needle.
func free_length(d3: Vector3) -> float:
	var nv: Dictionary = cfg["nerve"]
	var wide := _squash(float(nv.get("squash_at_full_pressure", 1.0))).x
	var r := Vector2(nerve_r * wide, nerve_r) + Vector2.ONE * float(nv["edge_crossing_mm"] if yaw_mid != 0.0 else nv["edge_mm"])
	var o := Vector2(entry.x - nerve_c.x, entry.z - nerve_c.z) / r
	var d := Vector2(d3.x, d3.z) / r
	var a := d.length_squared()
	var b := o.dot(d)
	var disc := b * b - a * (o.length_squared() - 1.0)
	if disc <= 0.0 or b >= 0.0:
		return INF
	return (-b - sqrt(disc)) / a

## Sets the inserted length, stopping at the edge of the nerve.
func set_length(l: float) -> void:
	var most := free_length(dir)
	if l >= most:
		at_nerve = true
		l = most
	elif l < most - 0.5:
		at_nerve = false
	length = l
	if length <= float(cfg["needle"]["free_redirect_mm"]):
		_straight_path_keep_dir()

func _straight_path_keep_dir() -> void:
	_straight_path()

## How far (deg) the needle can be turned away from the track it entered on, at the current depth:
## large near the skin, shrinking the deeper it is. To re-angle a lot, withdraw towards the skin.
func redirect_allowance() -> float:
	var nd: Dictionary = cfg["needle"]
	var near := float(nd["redirect_near_deg"])
	var deep := float(nd["redirect_deep_deg"])
	var free_l := float(nd["free_redirect_mm"])
	return deep + (near - deep) * exp(-maxf(0.0, length - free_l) / float(nd["redirect_falloff_mm"]))

## Current angle (deg) between the needle and the track it entered on.
func redirect_used() -> float:
	return rad_to_deg(dir.angle_to(track_dir))

## Re-aims the straight needle by d_angle (steeper +) and d_yaw (deg), pivoting about the skin entry.
## Near the skin it is free. Deeper in, it can only turn redirect_allowance() away from its track;
## turning back towards the track is always allowed. Returns the degrees actually used.
func steer(d_angle: float, d_yaw: float) -> float:
	if d_angle == 0.0 and d_yaw == 0.0:
		return 0.0
	var free := length <= float(cfg["needle"]["free_redirect_mm"])
	var old_angle := needle_angle
	var old_yaw := needle_yaw
	var old_dir := dir
	needle_angle = clampf(needle_angle + d_angle, 10.0, 70.0)
	needle_yaw = clampf(needle_yaw + d_yaw, yaw_mid - 30.0, yaw_mid + 30.0)
	update_needle_dir()
	if not free:
		var dev := rad_to_deg(dir.angle_to(track_dir))
		var old_dev := rad_to_deg(old_dir.angle_to(track_dir))
		if dev > redirect_allowance() and dev >= old_dev:
			needle_angle = old_angle
			needle_yaw = old_yaw
			dir = old_dir
			return 0.0
	# Turning must not sweep the needle into the nerve either.
	if length > free_length(dir):
		needle_angle = old_angle
		needle_yaw = old_yaw
		dir = old_dir
		at_nerve = true
		return 0.0
	if length < free_length(dir) - 0.5:
		at_nerve = false
	seg_dir[0] = dir
	if free:
		track_dir = dir
	return absf(d_angle) + absf(d_yaw)

## Point on the needle path at inserted length l.
func point_at(l: float) -> Vector3:
	return entry + dir * l

## Path vertices from the entry to the tip.
func path_points() -> PackedVector3Array:
	var pts := PackedVector3Array(seg_start)
	pts.append(tip())
	return pts

## Probe axes [along, across, beam] for a given share of the heel-toe angle.
func _axes(heel_frac: float) -> Array:
	var uu := Vector3(1, 0, 0)
	var nn := Vector3(0, 1, 0)
	var ww := Vector3(0, 0, 1)
	# Rock: about the probe's long axis, far edge down tips the beam towards the operator.
	var r := deg_to_rad(rock)
	nn = nn.rotated(uu, r)
	ww = ww.rotated(uu, r)
	# Heel-toe: about the slab normal, right end down tips the beam to the left.
	var h := -deg_to_rad(heel) * heel_frac
	uu = uu.rotated(nn, h)
	ww = ww.rotated(nn, h)
	# Turn: about the vertical, clockwise from above.
	var t := -deg_to_rad(turn)
	var z := Vector3(0, 0, 1)
	return [uu.rotated(z, t), nn.rotated(z, t), ww.rotated(z, t)]

## Axes of the probe as the hand holds it (the full heel-toe angle), for drawing the probe.
func hand_axes() -> Array:
	return _axes(1.0)

func update_basis() -> void:
	# On the phantom clips (10-12) the tissue moves with the probe during heel-toe, so the needle barely
	# moves on screen: heel-toe mostly changes the angle the sound meets the needle (brightness).
	# So the image uses only part of the heel angle, and the sound direction uses all of it.
	var frac := float(cfg["probe"].get("heel_image_fraction", 0.2))
	var ax := _axes(frac)
	u = ax[0]
	n = ax[1]
	w = ax[2]
	w_ac = hand_axes()[2]
	origin = Vector3(pos.x, pos.y, 0.0)

func compression() -> float:
	return 1.0 - float(cfg["probe"]["max_compression"]) * pressure

## Horizontal unit vectors for sliding along and across the probe.
func along_h() -> Vector2:
	var t := -deg_to_rad(turn)
	return Vector2(cos(t), sin(t))

func across_h() -> Vector2:
	var t := -deg_to_rad(turn)
	return Vector2(-sin(t), cos(t))

func tip() -> Vector3:
	return entry + dir * length

## Tissue point -> image coordinates: x = lateral s, y = depth t, z = distance out of the slab.
func to_image(q: Vector3) -> Vector3:
	var p := Vector3(q.x, q.y, q.z * compression())
	var d := p - origin
	return Vector3(d.dot(u), d.dot(w), d.dot(n))

func sigma(t: float) -> float:
	var im: Dictionary = cfg["image"]
	return float(im["slab_sigma_at_focus_mm"]) + float(im["slab_sigma_growth_per_mm"]) * absf(t - float(im["focus_mm"]))

func in_image(s: float, t: float) -> bool:
	return absf(s) <= width * 0.5 and t >= 0.0 and t <= depth

## How well the shaft reflects back to the probe: 1 when it lies flat to the beam, low when steep.
func specular() -> float:
	var c := dir.dot(w_ac)
	return clampf(pow(1.0 - c * c, 2.0), 0.0, 1.0)

## Angle between the needle and the probe face (0 = parallel to the face, easiest to see).
func incidence_deg() -> float:
	return rad_to_deg(asin(clampf(absf(dir.dot(w_ac)), 0.0, 1.0)))

func tip_in_view() -> bool:
	var ti := to_image(tip())
	return in_image(ti.x, ti.y) and absf(ti.z) < sigma(ti.y) * 1.2

## True once the tip has gone through the beam and out of the other side (for a needle that crosses it),
## so what the image shows is shaft and the tip is deeper.
func tip_past_beam() -> bool:
	var ti := to_image(tip())
	return ti.z * signf(dir.dot(n)) > sigma(ti.y) * 1.2

## Fraction (0..1) of the inserted shaft that lies inside the slab and the image.
func shaft_visible() -> float:
	var vis := 0
	var tot := 0
	var steps := 40
	for i in range(steps + 1):
		var q := point_at(length * float(i) / steps)
		if q.z < 0.0:
			continue
		tot += 1
		var im := to_image(q)
		if in_image(im.x, im.y) and absf(im.z) < sigma(im.y) * 1.2:
			vis += 1
	return float(vis) / max(tot, 1)

## Distance from the tip to the nerve surface (negative = inside the nerve).
func tip_to_nerve() -> float:
	var t := tip()
	var d := Vector2(t.x - nerve_c.x, t.z - nerve_c.z).length()
	var ns := nerve_scale()
	var e := Vector2((t.x - nerve_c.x) / ns.x, (t.z - nerve_c.z) / ns.y).length()
	return e - nerve_r

func tip_inside_skin() -> bool:
	return tip().z > 0.0


## How much each structure squashes with pressure: (width factor, height factor).
## Veins collapse, the artery flattens only partly, the nerve only a little.
func _squash(h: float) -> Vector2:
	return Vector2(1.0 + 0.35 * (1.0 - h), h)

func nerve_scale() -> Vector2:
	var f := float(cfg["nerve"].get("squash_at_full_pressure", 1.0))
	return _squash(lerpf(1.0, f, smoothstep(0.35, 1.0, pressure)))

## Artery half-width and half-height (mm) now, with its pulse and partial flattening.
func artery_radii() -> Vector2:
	var a: Dictionary = cfg.get("vessels", {}).get("artery", {})
	var h := lerpf(1.0, float(a.get("height_at_full_pressure", 1.0)), smoothstep(float(a.get("squash_start_pressure", 0.55)), 1.0, pressure))
	return _squash(h) * artery_r()

## Artery radius now: a sharp systolic upstroke and slower fall, about 72 a minute.
func artery_r() -> float:
	var a: Dictionary = cfg.get("vessels", {}).get("artery", {})
	return artery_r0 * (1.0 + float(a.get("pulse_fraction", 0.12)) * _pulse())

## The heartbeat, 0 (between beats) to 1 (peak).
func _pulse() -> float:
	var a: Dictionary = cfg.get("vessels", {}).get("artery", {})
	var ph := fmod(time * float(a.get("pulse_bpm", 72.0)) / 60.0, 1.0)
	return ph / 0.15 if ph < 0.15 else exp(-(ph - 0.15) / 0.22)

## Blood speed now (cm/s) along +y: x = artery, y = veins, which run the other way and stop when closed.
func flow_speed() -> Vector2:
	var dc: Dictionary = cfg["doppler"]
	var rest := float(dc["artery_between_beats"])
	var vein := float(dc["vein_cm_s"]) * (1.0 + 0.2 * sin(time * 1.5)) * smoothstep(0.15, 0.6, vein_open())
	return Vector2(float(dc["artery_peak_cm_s"]) * (rest + (1.0 - rest) * _pulse()), -vein)

## Makes this a curved probe: face radius (mm) and the whole angle it covers (deg).
func set_curved(radius: float, fan_deg: float) -> void:
	curve_r = radius
	curve_half = deg_to_rad(fan_deg * 0.5)
	width = 2.0 * curve_r * curve_half

## Width and height (mm) of the picture the probe makes.
func picture_mm() -> Vector2:
	if curve_r <= 0.0:
		return Vector2(width, depth)
	return Vector2(2.0 * (curve_r + depth) * sin(curve_half), depth + curve_sag())

## How far (mm) the ends of a curved face sit above its middle on the screen.
func curve_sag() -> float:
	return curve_r * (1.0 - cos(curve_half))

## Moves the colour box to be centred on an image point (mm), keeping it inside the image.
func move_colour_box(centre: Vector2) -> void:
	var p := centre - colour_box.size * 0.5
	colour_box.position = Vector2(clampf(p.x, -width * 0.5, width * 0.5 - colour_box.size.x), clampf(p.y, 0.0, maxf(0.0, depth - colour_box.size.y)))

## How open the vein is: 1 = round, near 0 = flattened by the probe.
func vein_open() -> float:
	var v: Dictionary = cfg.get("vessels", {})
	var a := float(v.get("vein_collapse_start_pressure", 0.45))
	var b := float(v.get("vein_collapse_full_pressure", 0.85))
	var mn := float(v.get("vein_min_height_fraction", 0.08))
	return lerpf(1.0, mn, smoothstep(a, b, pressure))

## Vein half-height and half-width (mm): it flattens and spreads a little as it collapses.
func vein_radii(i: int) -> Vector2:
	return _squash(vein_open()) * vein_r0s[i]

## True when the tip is inside the artery or the vein lumen.
func tip_in_vessel() -> String:
	var t := tip()
	var ar := artery_radii()
	if Vector2((t.x - artery_c.x) / ar.x, (t.z - artery_c.z) / ar.y).length() < 1.0:
		return "artery"
	for i in range(vein_cs.size()):
		var vr := vein_radii(i)
		var dx := (t.x - vein_cs[i].x) / vr.x
		var dz := (t.z - vein_cs[i].z) / maxf(vr.y, 0.05)
		if dx * dx + dz * dz < 1.0:
			return "vein"
	return ""

## Where a structure running along y crosses the image: Vector2(s, t) in image mm, or null if the
## beam misses it. half_w is how far either side of its centre line it reaches (its radius).
func cross_section(c: Vector3, half_w: float):
	var cmp := compression()
	var p0 := Vector3(c.x, 0.0, c.z * cmp)
	var e0 := (p0 - origin).dot(n)
	var y := 0.0
	if absf(n.y) > 0.15:
		y = -e0 / n.y
	elif absf(e0) > half_w:
		return null
	var p := Vector3(c.x, y, c.z * cmp) - origin
	var sx := p.dot(u)
	var tz := p.dot(w)
	if absf(sx) > width * 0.5 or tz < 0.0 or tz > depth:
		return null
	return Vector2(sx, tz)

## Depths (mm, x = top, y = bottom) between which the fascial layers lie.
func fascia_range() -> Vector2:
	var tz: Dictionary = cfg.get("tissue", {})
	return Vector2(float(tz.get("fascia_top_mm", 1.5)), float(tz.get("fascia_bottom_mm", 8.5)))

## False while the fascial layers are switched off (tissue.fascia_strength 0 in data/sandbox.json).
func has_fascia() -> bool:
	return float(cfg.get("tissue", {}).get("fascia_strength", 0.0)) > 0.0

static func _ellipse_dist(d: Vector2, r: Vector2) -> float:
	var k := (d / r).length()
	return (k - 1.0) * d.length() / maxf(k, 0.001)

## How far (mm, negative = inside) an image point is from each structure: a dictionary with the keys
## nerve, artery, vein, needle, needle tip and fascia.
func structure_distances(s: float, t: float) -> Dictionary:
	var p := origin + u * s + w * t
	var q := Vector3(p.x, p.y, p.z / compression())
	var r := {}
	r["nerve"] = _ellipse_dist(Vector2(q.x - nerve_c.x, q.z - nerve_c.z), nerve_scale() * nerve_r)
	r["artery"] = _ellipse_dist(Vector2(q.x - artery_c.x, q.z - artery_c.z), artery_radii())
	r["vein"] = INF
	for i in range(vein_cs.size()):
		r["vein"] = minf(r["vein"], _ellipse_dist(Vector2(q.x - vein_cs[i].x, q.z - vein_cs[i].z), vein_radii(i)))
	# Needle: only the part inside the beam counts, which the caller makes sure is all of it.
	var along := clampf((q - entry).dot(dir), 0.0, length)
	r["needle"] = (q - point_at(along)).length() - 0.6
	var f := fascia_range()
	r["needle tip"] = (q - tip()).length() - 1.0
	r["fascia"] = maxf(f.x - q.z, q.z - f.y) if has_fascia() else INF
	return r
