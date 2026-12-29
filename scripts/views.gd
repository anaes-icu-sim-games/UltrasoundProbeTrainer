extends Control
## Guide diagrams beside the ultrasound image.
## mode "top": the phantom from above, with the probe footprint, where the beam is at the tip's depth,
## the needle and the nerve. mode "end": a slice across the probe, looking along its long axis,
## showing the beam slab, rock tilt, needle tip and nerve.

const UI := preload("res://scripts/ui.gd")

const Sim := preload("res://scripts/sim.gd")
var sim: Sim
var mode := "top"
var title := ""

const SKIN := Color(0.25, 0.22, 0.2)
const BEAM := Color(0.3, 0.65, 0.95, 0.35)
const NEEDLE := Color(1.0, 0.65, 0.25)
const NERVE := Color(0.95, 0.85, 0.35, 0.55)

func _draw() -> void:
	if sim == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), UI.PANEL)
	var font := get_theme_default_font()
	draw_string(font, Vector2(8, 18), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UI.MUTED)
	if mode == "top":
		_draw_top()
	else:
		_draw_end()

func _draw_top() -> void:
	# 1 view unit = 1 mm, centred on the world origin, 90 mm across.
	var scale := minf(size.x, size.y - 24.0) / 90.0
	var c := Vector2(size.x * 0.5, 24.0 + (size.y - 24.0) * 0.5)
	var to_px := func(x: float, y: float) -> Vector2:
		return c + Vector2(x, -y) * scale
	# Nerve band (runs along y).
	var nx0: float = sim.nerve_c.x - sim.nerve_r
	var p0: Vector2 = to_px.call(nx0, 40.0)
	var p1: Vector2 = to_px.call(nx0 + sim.nerve_r * 2.0, -40.0)
	draw_rect(Rect2(p0, p1 - p0), NERVE)
	# Probe footprint.
	var fp: Array = sim.cfg["probe"]["footprint_mm"]
	var a: Vector2 = sim.along_h()
	var b: Vector2 = sim.across_h()
	var hl := float(fp[0]) * 0.5
	var hw := float(fp[1]) * 0.5
	var pts := PackedVector2Array()
	for k in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var q: Vector2 = sim.pos + a * hl * k.x + b * hw * k.y
		pts.append(to_px.call(q.x, q.y))
	draw_colored_polygon(pts, Color(0.55, 0.6, 0.65, 0.5))
	pts.append(pts[0])
	draw_polyline(pts, Color(0.8, 0.85, 0.9), 1.5)
	var mk: Vector2 = sim.pos - a * (hl - 2.0)
	draw_circle(to_px.call(mk.x, mk.y), 3.0, Color(0.3, 0.65, 0.95))
	# Beam line at the skin and at the tip's depth (shows how tilt moves the plane at depth).
	var tip: Vector3 = sim.tip()
	var ti: Vector3 = sim.to_image(tip)
	var dt: float = clampf(ti.y, 0.0, sim.depth)
	for depth_t in [0.0, dt]:
		var e0: Vector3 = sim.origin + sim.u * (-sim.width * 0.5) + sim.w * depth_t
		var e1: Vector3 = sim.origin + sim.u * (sim.width * 0.5) + sim.w * depth_t
		draw_line(to_px.call(e0.x, e0.y), to_px.call(e1.x, e1.y), Color(0.3, 0.65, 0.95, 0.9 if depth_t == 0.0 else 0.5), 2.0 if depth_t == 0.0 else 1.0)
	# Needle.
	var np := PackedVector2Array()
	for q in sim.path_points():
		np.append(to_px.call(q.x, q.y))
	draw_polyline(np, NEEDLE, 2.0)
	draw_circle(to_px.call(tip.x, tip.y), 3.0, NEEDLE)
	var font := get_theme_default_font()
	draw_string(font, to_px.call(-42.0, 40.0) + Vector2(0, 12), "far", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UI.MUTED)
	draw_string(font, to_px.call(-42.0, -40.0), "you", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UI.MUTED)

func _draw_end() -> void:
	# Horizontal = across the probe (mm, + far side), vertical = depth (mm). 40 mm wide, 34 mm deep.
	# The slice is taken where the tip is along the probe, so the nerve shows as the tip nears it.
	var top := 44.0
	var scale := minf(size.x / 40.0, (size.y - top - 6.0) / 35.0)
	var c := Vector2(size.x * 0.5, top)
	var b2: Vector2 = sim.across_h()
	var b := Vector3(b2.x, b2.y, 0.0)
	var a2: Vector2 = sim.along_h()
	var ti: Vector3 = sim.to_image(sim.tip())
	var o: Vector3 = sim.origin + Vector3(a2.x, a2.y, 0.0) * clampf(ti.x, -sim.width * 0.5, sim.width * 0.5)
	var cmp: float = sim.compression()
	var to_px := func(p: Vector3) -> Vector2:
		var d := p - o
		return c + Vector2(d.dot(b), d.z) * scale
	# Nerve cross-section in this slice (tissue squashed by pressure).
	var cell := 1.0
	var aa := -20.0
	while aa < 20.0:
		var z := 0.5
		while z < 35.0:
			var p := o + b * aa + Vector3(0, 0, z)
			var tq := Vector3(p.x, p.y, p.z / cmp)
			if Vector2(tq.x - sim.nerve_c.x, tq.z - sim.nerve_c.z).length() < sim.nerve_r:
				draw_rect(Rect2(c + Vector2(aa, z) * scale - Vector2(0.5, 0.5) * cell * scale, Vector2(cell, cell) * scale), NERVE)
			z += cell
		aa += cell
	# Skin.
	draw_line(c + Vector2(-20, 0) * scale, c + Vector2(20, 0) * scale, SKIN.lightened(0.5), 2.0)
	# Beam slab: centre line plus +/- sigma either side, following rock.
	var wv: Vector3 = sim.w
	var nv: Vector3 = sim.n
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	var t := 0.0
	while t <= sim.depth + 0.01:
		var sg: float = sim.sigma(t)
		var p: Vector3 = o + wv * t
		left.append(to_px.call(p - nv * sg))
		right.append(to_px.call(p + nv * sg))
		t += 2.0
	var poly := PackedVector2Array(left)
	for i in range(right.size() - 1, -1, -1):
		poly.append(right[i])
	draw_colored_polygon(poly, BEAM)
	# Probe head on the skin, tilted with rock.
	var pr := PackedVector2Array()
	for k in [Vector2(-4.5, 0), Vector2(4.5, 0), Vector2(4.5, -3), Vector2(-4.5, -3)]:
		pr.append(to_px.call(o + nv * k.x - wv * (-k.y)))
	draw_colored_polygon(pr, Color(0.55, 0.6, 0.65, 0.8))
	# Needle shaft and tip projected into this slice (compressed like the image).
	var tp: Vector3 = sim.tip()
	var tp_c := Vector3(tp.x, tp.y, tp.z * cmp)
	var np := PackedVector2Array()
	for q in sim.path_points():
		np.append(to_px.call(Vector3(q.x, q.y, q.z * cmp)))
	draw_polyline(np, Color(NEEDLE, 0.5), 1.5)
	draw_circle(to_px.call(tp_c), 3.5, NEEDLE)
	var font := get_theme_default_font()
	draw_string(font, Vector2(8, size.y - 8), "you", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UI.MUTED)
	draw_string(font, Vector2(size.x - 24, size.y - 8), "far", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UI.MUTED)
