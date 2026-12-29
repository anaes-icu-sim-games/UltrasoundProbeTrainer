extends SubViewportContainer
## 3D view of the probe on the phantom: the probe as your hand holds it, the beam (image plane) going
## into the see-through phantom, the needle and its hub, and the fake nerve.
## Drag with the mouse to orbit, scroll to zoom, or use the view buttons.
## Simulation axes (mm): +x right, +y away from you, +z down. Godot: X = x, Y = -z (up), Z = -y.

const Sim := preload("res://scripts/sim.gd")
const UI := preload("res://scripts/ui.gd")

var sim: Sim
var vp: SubViewport
var cam: Camera3D
var probe: Node3D
var beam: MeshInstance3D
var block: MeshInstance3D
var bm: BoxMesh
var beam_edge: MeshInstance3D
var needle_parts: Array[MeshInstance3D] = []
var outside: MeshInstance3D
var hub: MeshInstance3D
var tip_ball: MeshInstance3D
var tip_mat: StandardMaterial3D
var nerve: MeshInstance3D
var artery: MeshInstance3D
var veins: Array[MeshInstance3D] = []
## Shown with the machine's midline: marks on the middle of the probe, and the line down the beam.
var mid_marks: Array[MeshInstance3D] = []

var yaw := 28.0
var pitch := 32.0
var dist := 150.0
var target := Vector3(0, 10, 0)
var dragging := false
## False hides the needle, beam, tip and nerve (only the probe and phantom show).
var show_targets := true
## True keeps the tip ball one colour, so it does not say whether the tip is in the image.
var neutral_tip := false
var probe_head: MeshInstance3D
var probe_length := 42.0
var plan := false

static func g(v: Vector3) -> Vector3:
	return Vector3(v.x, -v.z, -v.y)

static func _mat(c: Color, unshaded := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	if c.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m

func setup(s: Sim) -> void:
	sim = s
	stretch = true
	vp = SubViewport.new()
	vp.msaa_3d = Viewport.MSAA_DISABLED if (OS.has_feature("web_android") or OS.has_feature("web_ios") or OS.has_feature("mobile")) else Viewport.MSAA_4X
	vp.own_world_3d = true
	add_child(vp)
	var root := Node3D.new()
	vp.add_child(root)

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = UI.PANEL
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.58, 0.62)
	e.ambient_light_energy = 0.8
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -30, 0)
	sun.light_energy = 1.1
	root.add_child(sun)

	cam = Camera3D.new()
	cam.near = 1.0
	cam.far = 2000.0
	cam.fov = 40.0
	root.add_child(cam)

	# Phantom: a see-through block with a gridded top surface (10 mm squares).
	block = MeshInstance3D.new()
	bm = BoxMesh.new()
	bm.size = Vector3(110, 45, 90)
	block.mesh = bm
	block.position = Vector3(0, -22.5, 0)
	block.material_override = _mat(Color(0.75, 0.62, 0.5, 0.14))
	root.add_child(block)
	var top := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(110, 90)
	top.mesh = pm
	var sm := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_never, unshaded;
void fragment() {
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 gpos = abs(fract(wp.xz / 10.0 + 0.5) - 0.5) * 10.0;
	float line = 1.0 - smoothstep(0.15, 0.45, min(gpos.x, gpos.y));
	ALBEDO = mix(vec3(0.82, 0.70, 0.58), vec3(0.95, 0.9, 0.85), line);
	ALPHA = 0.28 + 0.3 * line;
}
"""
	sm.shader = sh
	top.material_override = sm
	root.add_child(top)

	# Nerve: runs along y (Godot Z).
	nerve = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.height = 90.0
	nerve.mesh = cm
	nerve.material_override = _mat(Color(0.95, 0.82, 0.3, 0.75))
	nerve.rotation_degrees = Vector3(90, 0, 0)
	root.add_child(nerve)
	artery = _vessel(root, Color(0.9, 0.2, 0.2, 0.7))
	for i in range(sim.vein_cs.size()):
		veins.append(_vessel(root, Color(0.25, 0.45, 0.95, 0.7)))

	# Beam: the image plane, 38 mm wide and 34 mm deep, hanging under the probe face.
	beam = MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(1, 1)
	beam.mesh = qm
	beam.material_override = _mat(Color(0.3, 0.65, 0.95, 0.35), true)
	root.add_child(beam)

	# Probe: face at the origin of its own frame, X along the footprint, Y up the handle.
	probe = Node3D.new()
	root.add_child(probe)
	var fp: Array = sim.cfg["probe"]["footprint_mm"]
	_build_probe(float(fp[0]), float(fp[1]))

	# Needle: up to MAX_SEGMENTS straight pieces in tissue, the part outside the skin, and a hub.
	var steel := _mat(Color(0.85, 0.87, 0.9))
	steel.metallic = 0.6
	steel.roughness = 0.3
	for i in range(Sim.MAX_SEGMENTS):
		var m := MeshInstance3D.new()
		var c := CylinderMesh.new()
		c.top_radius = 0.6
		c.bottom_radius = 0.6
		c.height = 1.0
		c.radial_segments = 8
		m.mesh = c
		m.material_override = steel
		root.add_child(m)
		needle_parts.append(m)
	outside = MeshInstance3D.new()
	var oc := CylinderMesh.new()
	oc.top_radius = 0.6
	oc.bottom_radius = 0.6
	oc.height = 1.0
	oc.radial_segments = 8
	outside.mesh = oc
	outside.material_override = steel
	root.add_child(outside)
	hub = MeshInstance3D.new()
	var hc := CylinderMesh.new()
	hc.top_radius = 1.6
	hc.bottom_radius = 2.4
	hc.height = 12.0
	hub.mesh = hc
	hub.material_override = _mat(Color(0.35, 0.6, 0.9))
	root.add_child(hub)
	tip_ball = MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radius = 1.3
	sp.height = 2.6
	tip_ball.mesh = sp
	tip_mat = _mat(UI.GOOD, true)
	tip_ball.material_override = tip_mat
	root.add_child(tip_ball)
	_update_camera()

## Draws the needle in one bright colour, so it is easy to follow in a small view.
func colour_needle(c: Color) -> void:
	var m := _mat(c, true)
	for p in needle_parts:
		p.material_override = m
	outside.material_override = m

## Probe casing with the orientation marker: a thin blue line set into it near its left end.
## `part` places the mesh on the probe; `alpha` under 1 makes the casing see-through, not the stripe.
static func _painted(part: Transform3D, length: float, alpha := 1.0) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """shader_type spatial;
uniform mat4 part;
uniform vec3 casing;
uniform vec3 stripe;
uniform vec2 band;
uniform float alpha = 1.0;
varying float along;
void vertex() {
	along = (part * vec4(VERTEX, 1.0)).x;
}
void fragment() {
	float on = step(band.x, along) * step(along, band.y);
	// A shallow groove either side, so the line looks moulded into the casing.
	float edge = smoothstep(0.9, 0.0, min(abs(along - band.x), abs(along - band.y)));
	ALBEDO = mix(casing * (1.0 - 0.35 * edge), stripe, on);
	EMISSION = stripe * on * 0.45;
	ROUGHNESS = 0.45;
	%s
}
""" % ("ALPHA = mix(alpha, 1.0, on);" if alpha < 1.0 else "")
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("part", part)
	m.set_shader_parameter("casing", Vector3(0.86, 0.87, 0.89))
	m.set_shader_parameter("stripe", Vector3(UI.ACCENT.r, UI.ACCENT.g, UI.ACCENT.b))
	m.set_shader_parameter("band", Vector2(-length * 0.5 + 4.0, -length * 0.5 + 6.2))
	m.set_shader_parameter("alpha", alpha)
	return m

## A plan of the probe and needle, looking straight down: the handle is left off and the casing is
## see-through, so where the slice lies over the needle is plain even in a small picture.
func plan_view(needle: Color) -> void:
	plan = true
	for c in probe.get_children():
		c.visible = c == probe_head
	probe_head.material_override = _painted(probe_head.transform, probe_length, 0.45)
	var slice := MeshInstance3D.new()
	var bx := BoxMesh.new()
	bx.size = Vector3(sim.width, 0.4, 3.0)
	slice.mesh = bx
	slice.material_override = _mat(Color(0.62, 0.90, 1.0, 0.6), true)
	probe.add_child(slice)
	colour_needle(needle)
	for m in needle_parts + ([outside] as Array[MeshInstance3D]):
		var c: CylinderMesh = m.mesh
		c.top_radius = 0.9
		c.bottom_radius = 0.9
	# Drawn over the probe, so the part under it still shows.
	var top: StandardMaterial3D = outside.material_override
	top.no_depth_test = true
	top.render_priority = 2
	top.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 37.0
	target = Vector3(-10, 0, -2.5)
	yaw = 0.0
	pitch = 89.9
	dist = 200.0
	_update_camera()

## Places a unit-height cylinder between two Godot-space points.
static func _span(m: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var d := b - a
	var l := d.length()
	if l < 0.01:
		m.visible = false
		return
	m.visible = true
	var y := d / l
	var x := y.cross(Vector3(0, 0, 1))
	if x.length() < 0.1:
		x = y.cross(Vector3(1, 0, 0))
	x = x.normalized()
	var z := x.cross(y)
	m.transform = Transform3D(Basis(x, y * l, z), (a + b) * 0.5)

func refresh() -> void:
	if sim == null:
		return
	# Probe as the hand holds it (full heel-toe angle).
	var ax: Array = sim.hand_axes()
	var px: Vector3 = g(ax[0])
	var py: Vector3 = g(-ax[2])
	var pz := px.cross(py)
	probe.transform = Transform3D(Basis(px, py, pz), g(sim.origin))
	# The phantom is always deeper than the image.
	var block_h := maxf(45.0, sim.depth + 5.0)
	if bm.size.y != block_h:
		bm.size = Vector3(110, block_h, 90)
		block.position = Vector3(0, -block_h * 0.5, 0)
	# Beam, drawn where the sound goes from the probe face (full tilt, so it lines up with the probe).
	var cmp: float = sim.compression()
	var bx: Vector3 = g(ax[0]) * sim.width
	var by: Vector3 = g(-ax[2]) * sim.depth
	var centre: Vector3 = g(sim.origin + ax[2] * (sim.depth * 0.5))
	beam.transform = Transform3D(Basis(bx, by, bx.cross(by).normalized()), centre)
	# Nerve (squashed upwards a little by pressure, like the image).
	nerve.position = Vector3(sim.nerve_c.x, -sim.nerve_c.z * cmp, -sim.nerve_c.y)
	var ns: Vector2 = sim.nerve_scale() * sim.nerve_r
	nerve.scale = Vector3(ns.x * 2.0, 1.0, ns.y * 2.0 * cmp)
	var ar: Vector2 = sim.artery_radii()
	artery.position = Vector3(sim.artery_c.x, -sim.artery_c.z * cmp, -sim.artery_c.y)
	artery.scale = Vector3(ar.x * 2.0, 1.0, ar.y * 2.0 * cmp)
	for i in range(veins.size()):
		var vr: Vector2 = sim.vein_radii(i)
		var vc: Vector3 = sim.vein_cs[i]
		veins[i].position = Vector3(vc.x, -vc.z * cmp, -vc.y)
		veins[i].scale = Vector3(vr.x * 2.0, 1.0, maxf(vr.y, 0.1) * 2.0 * cmp)
	# Needle.
	var pts: PackedVector3Array = sim.path_points()
	for i in range(needle_parts.size()):
		if i < pts.size() - 1:
			var a := pts[i]
			var b := pts[i + 1]
			_span(needle_parts[i], g(Vector3(a.x, a.y, a.z * cmp)), g(Vector3(b.x, b.y, b.z * cmp)))
		else:
			needle_parts[i].visible = false
	var d0: Vector3 = sim.seg_dir[0]
	var out_len := maxf(0.0, float(sim.cfg["needle"]["max_length_mm"]) - sim.length)
	var back: Vector3 = sim.entry - d0 * out_len
	_span(outside, g(back), g(sim.entry))
	var hub_end: Vector3 = back - d0 * 12.0
	_span(hub, g(hub_end), g(back))
	hub.scale = Vector3.ONE
	var hy := (g(back) - g(hub_end)).normalized()
	var hx := hy.cross(Vector3(0, 0, 1))
	if hx.length() < 0.1:
		hx = hy.cross(Vector3(1, 0, 0))
	hx = hx.normalized()
	hub.transform = Transform3D(Basis(hx, hy, hx.cross(hy)), (g(back) + g(hub_end)) * 0.5)
	for m in mid_marks:
		m.visible = sim.midline
	if show_targets and sim.midline:
		mid_marks[2].scale = Vector3(1.0, sim.depth, 1.0)
		mid_marks[2].position = Vector3(0, -sim.depth * 0.5, 0)
	else:
		mid_marks[2].visible = false
	beam.visible = show_targets
	nerve.visible = show_targets
	artery.visible = show_targets
	for v in veins:
		v.visible = show_targets
	if plan:
		beam.visible = false
		nerve.visible = false
		artery.visible = false
		for v in veins:
			v.visible = false
	tip_ball.visible = show_targets and not plan
	outside.visible = show_targets
	hub.visible = show_targets
	# A lesson without a needle sets its length to 0.
	if not show_targets or sim.length < 0.5:
		for m in needle_parts:
			m.visible = false
		outside.visible = false
		hub.visible = false
		tip_ball.visible = false
	var t: Vector3 = sim.tip()
	tip_ball.position = g(Vector3(t.x, t.y, t.z * cmp))
	if neutral_tip:
		tip_mat.albedo_color = Color(0.85, 0.87, 0.9)
	else:
		tip_mat.albedo_color = UI.GOOD if sim.tip_in_view() else UI.BAD

## Camera presets: "you" = where the operator stands, "front" = low from your side (shows heel-toe and
## depth), "end" = from the right end of the probe (shows rock and the beam slab), "above",
## "crossing" = low from the side, so the probe does not hide an out-of-plane needle.
func preset(name: String) -> void:
	var p: Array = {"you": [28.0, 32.0, 150.0], "front": [0.0, 6.0, 150.0], "end": [90.0, 12.0, 120.0], "crossing": [60.0, 18.0, 150.0], "above": [0.0, 89.0, 170.0]}.get(name, [28.0, 32.0, 150.0])
	yaw = p[0]
	pitch = p[1]
	dist = p[2]
	_update_camera()

func _update_camera() -> void:
	var p := deg_to_rad(pitch)
	var y := deg_to_rad(yaw)
	var offset := Vector3(sin(y) * cos(p), sin(p), cos(y) * cos(p)) * dist
	var up := Vector3.UP if pitch < 85.0 else Vector3(0, 0, -1)
	cam.transform = Transform3D(Basis.looking_at(-offset, up), target + offset)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed
			accept_event()
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			dist = maxf(60.0, dist * 0.92)
			_update_camera()
			accept_event()
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			dist = minf(400.0, dist / 0.92)
			_update_camera()
			accept_event()
	elif event is InputEventMouseMotion and dragging:
		yaw -= event.relative.x * 0.4
		pitch = clampf(pitch + event.relative.y * 0.3, -10.0, 89.0)
		_update_camera()
		accept_event()


func _vessel(root: Node3D, col: Color) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.height = 90.0
	cm.top_radius = 0.5
	cm.bottom_radius = 0.5
	m.mesh = cm
	m.material_override = _mat(col)
	m.rotation_degrees = Vector3(90, 0, 0)
	root.add_child(m)
	return m


## A linear probe: a flat lens, a head with rounded ends a little wider than the footprint, a neck
## tapering into an oval handle, a strain relief and the cable. The marker is a thin blue line
## on the end of the head that matches the left of the screen.
func _build_probe(fw: float, fd: float) -> void:
	var grip := _mat(Color(0.74, 0.76, 0.8))
	grip.roughness = 0.6
	var dark := _mat(Color(0.16, 0.17, 0.19))
	# Lens (the footprint on the skin).
	var lens := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(fw, 1.2, fd)
	lens.mesh = lm
	lens.position = Vector3(0, 0.6, 0)
	lens.material_override = dark
	probe.add_child(lens)
	# Head: a capsule lying along the footprint gives the rounded ends.
	var head := MeshInstance3D.new()
	var hw := fw + 4.0
	var hd := fd + 3.0
	var hh := 13.0
	var cm := CapsuleMesh.new()
	cm.radius = hh * 0.5
	cm.height = hw
	cm.radial_segments = 32
	head.mesh = cm
	# Capsule axis is Y: turn it to lie along X, then stretch.
	head.transform = Transform3D(Basis(Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, hd / hh)), Vector3(0, 1.2 + hh * 0.5, 0))
	head.material_override = _painted(head.transform, hw)
	probe.add_child(head)
	probe_head = head
	probe_length = hw
	# Neck: tapers from the head into the handle.
	var neck := MeshInstance3D.new()
	var nm := CylinderMesh.new()
	nm.bottom_radius = 0.5
	nm.top_radius = 0.5 * 0.55
	nm.height = 1.0
	nm.radial_segments = 32
	neck.mesh = nm
	neck.transform = Transform3D(Basis(Vector3(hw * 0.92, 0, 0), Vector3(0, 16.0, 0), Vector3(0, 0, hd * 0.95)), Vector3(0, 1.2 + hh + 6.0, 0))
	neck.material_override = _painted(neck.transform, hw)
	probe.add_child(neck)
	# Handle: an oval grip.
	var handle := MeshInstance3D.new()
	var gm := CylinderMesh.new()
	gm.top_radius = 0.5 * 0.9
	gm.bottom_radius = 0.5
	gm.height = 1.0
	gm.radial_segments = 32
	handle.mesh = gm
	var gw := hw * 0.92 * 0.55
	var gd := hd * 0.95 * 0.55 + 3.0
	handle.transform = Transform3D(Basis(Vector3(gw, 0, 0), Vector3(0, 34.0, 0), Vector3(0, 0, gd)), Vector3(0, 1.2 + hh + 14.0 + 17.0, 0))
	handle.material_override = grip
	probe.add_child(handle)
	var top_y := 1.2 + hh + 14.0 + 34.0
	# Strain relief and cable.
	var relief := MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = 2.0
	rm.bottom_radius = 4.0
	rm.height = 12.0
	relief.mesh = rm
	relief.position = Vector3(0, top_y + 6.0, 0)
	relief.material_override = dark
	probe.add_child(relief)
	var cable := MeshInstance3D.new()
	var cbm := CylinderMesh.new()
	cbm.top_radius = 1.6
	cbm.bottom_radius = 1.6
	cbm.height = 30.0
	cable.mesh = cbm
	cable.position = Vector3(0, top_y + 12.0 + 15.0, 0)
	cable.material_override = dark
	probe.add_child(cable)
	# Midline marks: a short line on the front and back of the head, and a thin one down the beam.
	for spec in [[Vector3(1.2, 9.0, 0.8), Vector3(0, 1.2 + hh * 0.5, hd * 0.5)], [Vector3(1.2, 9.0, 0.8), Vector3(0, 1.2 + hh * 0.5, -hd * 0.5)], [Vector3(0.5, 1.0, 0.5), Vector3.ZERO]]:
		var mm := MeshInstance3D.new()
		var mb := BoxMesh.new()
		mb.size = spec[0]
		mm.mesh = mb
		mm.position = spec[1]
		mm.material_override = _mat(Color(0.05, 0.3, 0.75) if mid_marks.size() < 2 else Color(0.75, 0.9, 1.0), true)
		mm.visible = false
		probe.add_child(mm)
		mid_marks.append(mm)
