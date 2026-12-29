extends Control
## The ultrasound screen: a shader-drawn B-mode image kept at the real width:depth ratio,
## with a depth scale and orientation marker drawn on top.

const BMODE := preload("res://shaders/bmode.gdshader")

const UI := preload("res://scripts/ui.gd")
const Sim := preload("res://scripts/sim.gd")
var sim: Sim
var rect: ColorRect
var mat: ShaderMaterial
var push := 0.0
var frame := 0
var shown_depth := -1.0
var psf_base := 2
var show_labels := false
## Also name the needle, and the fascia when it is drawn (section 1 only).
var label_all := false
## When not empty, only these structures are named.
var label_only: Array = []
## Put a green box round the needle tip while it is in view. Only for screens that teach what the tip
## looks like: never where finding or following it is the task.
var show_tip := false
var overlay: Control

func setup(s: Sim) -> void:
	sim = s
	rect = ColorRect.new()
	mat = ShaderMaterial.new()
	mat.shader = BMODE
	rect.material = mat
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rect)
	overlay = Control.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.draw.connect(_draw_overlay)
	add_child(overlay)
	var tz: Dictionary = sim.cfg.get("tissue", {})
	mat.set_shader_parameter("fascia_top", float(tz.get("fascia_top_mm", 1.5)))
	mat.set_shader_parameter("fascia_bottom", float(tz.get("fascia_bottom_mm", 8.5)))
	mat.set_shader_parameter("fascia_strength", float(tz.get("fascia_strength", 0.0)))
	mat.set_shader_parameter("muscle_from", float(tz.get("muscle_from_mm", 99.0)))
	mat.set_shader_parameter("muscle_dark", float(tz.get("muscle_darkening", 0.0)))
	var im: Dictionary = sim.cfg["image"]
	mat.set_shader_parameter("width_mm", sim.width)
	mat.set_shader_parameter("curve_r", sim.curve_r)
	mat.set_shader_parameter("curve_half", sim.curve_half)
	mat.set_shader_parameter("focus_mm", float(im["focus_mm"]))
	mat.set_shader_parameter("sigma0", float(im["slab_sigma_at_focus_mm"]))
	mat.set_shader_parameter("sigma_growth", float(im["slab_sigma_growth_per_mm"]))
	var mc: Dictionary = sim.cfg["machine"]
	mat.set_shader_parameter("atten_db", float(mc["attenuation_db_per_cm_mhz"]))
	mat.set_shader_parameter("loss_limit_db", sim.loss_limit_db())
	mat.set_shader_parameter("fade_span_db", float(mc["fade_span_db"]))
	var phone := UI.on_phone() or OS.has_feature("mobile")
	var bv: Dictionary = sim.cfg["needle"]["bevel"]
	mat.set_shader_parameter("bevel_len", float(bv["length_mm"]))
	mat.set_shader_parameter("bevel_gap", float(bv["gap_mm"]))
	mat.set_shader_parameter("bevel_flatten", float(bv["flatten"]))
	mat.set_shader_parameter("bar_angles", Vector2(float(bv["bars_from_deg"]), float(bv["bars_full_deg"])))
	mat.set_shader_parameter("bar_step", float(bv["bar_step_mm"]))
	var cl: Dictionary = sim.cfg["needle"]["out_of_plane"]["look"]
	mat.set_shader_parameter("cross_look", Vector4(float(cl["width_mm"]), float(cl["shaft_height_mm"]), float(cl["tip_height_mm"]), float(cl["bar_step_mm"])))
	psf_base = 1 if phone else 2
	resized.connect(_layout)
	_layout()

## Local pixel -> image point (mm): x = lateral, 0 at the probe centre, y = depth. Null outside the image.
func to_mm(p: Vector2):
	var r := image_rect()
	if not r.has_point(p):
		return null
	var k := sim.depth / r.size.y
	return Vector2((p.x - r.position.x) * k - sim.width * 0.5, (p.y - r.position.y) * k)

## Image area in local pixels.
func image_rect() -> Rect2:
	var pic: Vector2 = sim.picture_mm()
	var aspect: float = pic.x / pic.y
	var h := size.y - 24.0
	var wpx := h * aspect
	if wpx > size.x - 60.0:
		wpx = size.x - 60.0
		h = wpx / aspect
	# Centred when there is room to spare (20 px for the marker on the left, 40 px for the scale).
	return Rect2(Vector2(20.0 + maxf(0.0, (size.x - 60.0 - wpx) * 0.5), 16.0), Vector2(wpx, h))

func _layout() -> void:
	if rect == null:
		return
	var r := image_rect()
	rect.position = r.position
	rect.size = r.size
	queue_redraw()

func refresh() -> void:
	frame += 1
	if sim.depth != shown_depth:
		# A new depth changes the shape of the image: the probe is still 38 mm wide.
		shown_depth = sim.depth
		mat.set_shader_parameter("depth_mm", sim.depth)
		_layout()
	mat.set_shader_parameter("gain_shift", sim.gain_shift())
	mat.set_shader_parameter("freq_mhz", sim.freq_mhz)
	mat.set_shader_parameter("coarse", sim.coarse())
	# A wider blur needs more samples to stay smooth.
	mat.set_shader_parameter("psf_half", psf_base + (2 if sim.coarse() > 1.3 else 0))
	mat.set_shader_parameter("origin", sim.origin)
	mat.set_shader_parameter("axis_u", sim.u)
	mat.set_shader_parameter("axis_n", sim.n)
	mat.set_shader_parameter("axis_w", sim.w)
	mat.set_shader_parameter("beam_w", sim.w_ac)
	mat.set_shader_parameter("compression", sim.compression())
	var pts: PackedVector3Array = sim.path_points()
	mat.set_shader_parameter("path_n", pts.size())
	pts.resize(Sim.MAX_SEGMENTS + 1)
	mat.set_shader_parameter("path_pts", pts)
	mat.set_shader_parameter("needle_tip", sim.tip())
	mat.set_shader_parameter("needle_dir", sim.dir)
	mat.set_shader_parameter("needle_spec", sim.specular())
	mat.set_shader_parameter("needle_present", 1.0 if sim.length > 0.5 else 0.0)
	mat.set_shader_parameter("push", push)
	mat.set_shader_parameter("nerve_c", sim.nerve_c)
	mat.set_shader_parameter("nerve_r", sim.nerve_r)
	mat.set_shader_parameter("nerve_scale", sim.nerve_scale())
	mat.set_shader_parameter("artery_c", sim.artery_c)
	mat.set_shader_parameter("artery_r", sim.artery_radii())
	var vc := [Vector3(0, 0, -50), Vector3(0, 0, -50)]
	var vr := [Vector2(0.01, 0.01), Vector2(0.01, 0.01)]
	for i in range(mini(2, sim.vein_cs.size())):
		vc[i] = sim.vein_cs[i]
		vr[i] = sim.vein_radii(i)
	mat.set_shader_parameter("vein_c", vc[0])
	mat.set_shader_parameter("vein_r", vr[0])
	mat.set_shader_parameter("vein2_c", vc[1])
	mat.set_shader_parameter("vein2_r", vr[1])
	mat.set_shader_parameter("flow_on", 1.0 if sim.colour else 0.0)
	if sim.colour:
		var dc: Dictionary = sim.cfg["doppler"]
		var b := sim.colour_box
		mat.set_shader_parameter("flow_box", Vector4(b.position.x, b.position.y, b.end.x, b.end.y))
		var fv := sim.flow_speed()
		mat.set_shader_parameter("artery_v", fv.x)
		mat.set_shader_parameter("vein_v", fv.y)
		mat.set_shader_parameter("flow_scale", float(dc["scale_cm_s"]))
		mat.set_shader_parameter("wall_filter", float(dc["wall_filter_cm_s"]))
		mat.set_shader_parameter("flow_spread", float(dc["spread"]))
		mat.set_shader_parameter("flow_bleed", float(dc["bleed_mm"]))
		mat.set_shader_parameter("flow_frame", floorf(fmod(sim.time, 60.0) * float(dc["frames_per_s"])))
	mat.set_shader_parameter("contact", clampf(sim.pressure / 0.15, 0.0, 1.0))
	mat.set_shader_parameter("speckle_shift", sim.speckle_shift)
	mat.set_shader_parameter("frame_seed", float(frame % 997))
	overlay.queue_redraw()

func _draw() -> void:
	if sim == null:
		return
	var r := image_rect()
	draw_rect(Rect2(Vector2.ZERO, size), Color.BLACK)
	var px_per_mm := r.size.y / sim.picture_mm().y
	# On a curved picture, depth 0 is the lowest point of the face.
	var zero := r.position.y + (sim.curve_sag() if sim.curve_r > 0.0 else 0.0) * px_per_mm
	var font := get_theme_default_font()
	var x := r.end.x + 8.0
	var mm := 0
	while mm <= int(sim.depth):
		var y := zero + mm * px_per_mm
		var big := mm % 10 == 0
		draw_line(Vector2(x, y), Vector2(x + (12.0 if big else 6.0), y), Color(0.9, 0.9, 0.9), 2.0)
		if big:
			draw_string(font, Vector2(x + 16.0, y + 6.0), str(mm / 10), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.9, 0.9, 0.9))
		mm += 5
	# Orientation marker: the probe's marker end is on the left of the screen.
	draw_circle(r.position + Vector2(-10.0, 8.0), 5.0, Color(0.3, 0.65, 0.95))


func _draw_overlay() -> void:
	if sim == null:
		return
	var r := image_rect()
	if sim.midline:
		var x := r.get_center().x
		var y := r.position.y
		while y < r.end.y:
			overlay.draw_line(Vector2(x, y), Vector2(x, minf(y + 4.0, r.end.y)), Color(0.75, 0.9, 1.0, 0.75), 1.5)
			y += 11.0
	if sim.colour:
		_draw_colour(r)
	if show_tip:
		_draw_tip_box(r)
	if not show_labels:
		return
	_draw_labels(r, r.size.y / sim.depth, get_theme_default_font())

func _draw_tip_box(r: Rect2) -> void:
	if not sim.tip_in_view() or sim.tip_hidden_by() != "":
		return
	var k := r.size.y / sim.depth
	var ti := sim.to_image(sim.point_at(sim.length - 0.5))
	if sim.yaw_mid != 0.0:
		# The echo of a needle crossing the beam hangs just below the point where it crosses.
		ti = sim.to_image(sim.tip()) + Vector3(0.0, 0.7, 0.0)
	var at := r.position + Vector2((ti.x + sim.width * 0.5) * k, ti.y * k)
	var half := maxf(1.8 * k, 11.0)
	overlay.draw_rect(Rect2(at - Vector2(half, half), Vector2(half, half) * 2.0), UI.GOOD, false, 2.0)
	_text(get_theme_default_font(), at + Vector2(-half, -half - 6.0), "Needle tip", UI.GOOD)

## The colour box, and a bar showing which colour means towards the probe (top) and away (bottom).
func _draw_colour(r: Rect2) -> void:
	var k := r.size.y / sim.depth
	var b := Rect2(r.position + Vector2(sim.colour_box.position.x + sim.width * 0.5, sim.colour_box.position.y) * k, sim.colour_box.size * k)
	b = b.intersection(r)
	if b.has_area():
		overlay.draw_rect(b, Color(0.85, 0.88, 0.92, 0.8), false, 1.0)
	var top := r.position + Vector2(-15.0, 26.0)
	var warm := [Color(1.0, 0.82, 0.22), Color(0.93, 0.16, 0.04), Color(0.42, 0.02, 0.02)]
	var cool := [Color(0.03, 0.05, 0.45), Color(0.08, 0.30, 0.95), Color(0.35, 0.90, 1.0)]
	for i in range(64):
		var x := i / 31.5
		var ramp: Array = warm if x < 1.0 else cool
		var f := fmod(x, 1.0) * 2.0
		var j := mini(int(f), 1)
		overlay.draw_rect(Rect2(top + Vector2(0, i), Vector2(10, 1)), (ramp[j] as Color).lerp(ramp[j + 1], f - j))
	var font := get_theme_default_font()
	_text(font, Vector2(r.position.x + 6.0, r.end.y - 8.0), "Red: towards the probe   Blue: away", Color(0.9, 0.9, 0.9))

## Drag on the image to move the colour box.
func _gui_input(event: InputEvent) -> void:
	if sim == null or not sim.colour:
		return
	var held: bool = (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) or (event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT != 0)
	if held:
		var p = to_mm(event.position)
		if p != null:
			sim.move_colour_box(p)
			accept_event()

## Names of the structures where the beam crosses them (not the needle, so find-the-tip stays fair).
func _draw_labels(r: Rect2, px_per_mm: float, font: Font) -> void:
	var items := [
		["Nerve", sim.nerve_c, sim.nerve_r, Color(1.0, 0.85, 0.35), sim.nerve_scale() * sim.nerve_r],
		["Artery", sim.artery_c, sim.artery_r(), Color(1.0, 0.45, 0.4), sim.artery_radii()],
	]
	for i in range(sim.vein_cs.size()):
		items.append(["Vein", sim.vein_cs[i], sim.vein_radii(i).x, Color(0.45, 0.7, 1.0), sim.vein_radii(i)])
	for it in items:
		var p = sim.cross_section(it[1], it[2])
		if p == null:
			continue
		var sp := r.position + Vector2((p.x + sim.width * 0.5) * px_per_mm, p.y * px_per_mm)
		var rad: float = it[2] * px_per_mm
		var col: Color = it[3]
		var txt: String = it[0]
		if not _wanted(txt):
			continue
		var tw := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		# Veins sit below the artery and nerve, so label them underneath; the others above.
		var below: bool = txt == "Vein"
		var rr := Vector2(rad, rad)
		if it.size() > 4:
			var vr: Vector2 = it[4]
			rr = Vector2(vr.x, maxf(vr.y, 0.15) * sim.compression()) * px_per_mm
		var lp := sp + Vector2(-tw * 0.5, (rr.y + 16.0) if below else (-rr.y - 6.0))
		var ring := PackedVector2Array()
		for k in range(33):
			var a := TAU * k / 32.0
			ring.append(sp + Vector2(cos(a) * (rr.x + 2.0), sin(a) * (rr.y + 2.0)))
		overlay.draw_polyline(ring, Color(col, 0.8), 1.5)
		overlay.draw_string_outline(font, lp, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color(0, 0, 0, 0.85))
		overlay.draw_string(font, lp, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, col)
	if label_all:
		var mm := func(st: Vector2) -> Vector2:
			return r.position + Vector2((st.x + sim.width * 0.5) * px_per_mm, st.y * px_per_mm)
		if _wanted("Fascia") and sim.has_fascia():
			var top: float = sim.fascia_range().x * sim.compression()
			var bottom: float = sim.fascia_range().y * sim.compression()
			var bx: Vector2 = mm.call(Vector2(sim.width * 0.5 - 1.5, top))
			var by: Vector2 = mm.call(Vector2(sim.width * 0.5 - 1.5, bottom))
			var fc := Color(0.6, 0.95, 0.7)
			overlay.draw_polyline(PackedVector2Array([bx - Vector2(6, 0), bx, by, by - Vector2(6, 0)]), Color(fc, 0.8), 1.5)
			_text(font, (bx + by) * 0.5 + Vector2(-58, 5), "Fascia", fc)
		if _wanted("Needle"):
			var ti := sim.to_image(sim.point_at(sim.length * 0.55))
			_text(font, mm.call(Vector2(ti.x, ti.y)) + Vector2(-62, 18), "Needle", Color(1.0, 0.65, 0.25))

func _wanted(txt: String) -> bool:
	return label_only.is_empty() or txt in label_only

func _text(font: Font, at: Vector2, txt: String, col: Color) -> void:
	overlay.draw_string_outline(font, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color(0, 0, 0, 0.85))
	overlay.draw_string(font, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, col)
