extends Control
## Clickable arrows drawn around the probe in the 3D view. Press and hold an arrow to move the probe
## (or needle) that way; release to stop. The arrows follow the probe and the camera, so each one
## points the way the probe will actually move on screen. Clicks that miss an arrow fall through to
## the 3D view (drag to turn the camera).

const Sim := preload("res://scripts/sim.gd")
const UI := preload("res://scripts/ui.gd")

var sim: Sim
var view  # view3d.gd
var items: Array = []
var held := ""
var hover := ""
## Which arrow each finger is holding. The mouse only follows the first finger on the screen, so a
## second one (while the first holds the needle button) has to be heard as a touch.
var touches := {}
## Which movements show arrows. One probe movement at a time keeps the view clear; the needle
## arrows always show. A level can also limit which movements are offered.
var enabled := {"slide": true, "turn": false, "rock": false, "heel": false, "press": false, "needle": true}

## When not empty, only these arrows show (for example just the two that slide across).
var only_ids: Array = []

func show_group(group: String) -> void:
	for k in ["slide", "turn", "rock", "heel", "press"]:
		enabled[k] = k == group
	held = ""
	touches.clear()

var radius := 19.0
## Space between arrows that would otherwise touch.
var spacing := 4.0

## Thumb-sized on a phone, smaller for a mouse.
func size_for(portrait: bool) -> void:
	radius = 37.0 if portrait else (28.0 if DisplayServer.is_touchscreen_available() else 19.0)
	spacing = 14.0 if portrait else 4.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP

static func g(v: Vector3) -> Vector3:
	return Vector3(v.x, -v.z, -v.y)

## How the held arrow moves things, as [along, across, turn, rock, heel, pressure, needle].
func held_input() -> Array:
	var r := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	match held:
		"along+": r[0] = 1.0
		"along-": r[0] = -1.0
		"across+": r[1] = 1.0
		"across-": r[1] = -1.0
		"turn+": r[2] = 1.0
		"turn-": r[2] = -1.0
		"rock+": r[3] = 1.0
		"rock-": r[3] = -1.0
		"heel+": r[4] = 1.0
		"heel-": r[4] = -1.0
		"press+": r[5] = 1.0
		"press-": r[5] = -1.0
		"adv+": r[6] = 1.0
		"adv-": r[6] = -1.0
	return r

func _project(p: Vector3) -> Vector2:
	return view.cam.unproject_position(g(p))

func _add(id: String, group: String, kind: String, anchor: Vector3, dir3: Vector3, label: String) -> void:
	if not enabled.get(group, true) or (not only_ids.is_empty() and not id in only_ids):
		return
	if view.cam.is_position_behind(g(anchor)):
		return
	var pos := _project(anchor)
	var d := _project(anchor + dir3 * 6.0) - pos
	if d.length() < 2.0:
		d = Vector2(0, -1) if kind != "turn" else Vector2(1, 0)
	items.append({"id": id, "group": group, "pos": pos, "dir": d.normalized(), "kind": kind, "label": label})

func _rebuild() -> void:
	items.clear()
	if sim == null or view == null or view.cam == null:
		return
	var ax: Array = sim.hand_axes()
	var u: Vector3 = ax[0]
	var n: Vector3 = ax[1]
	var up: Vector3 = -ax[2]
	var o: Vector3 = sim.origin
	var fp: Array = sim.cfg["probe"]["footprint_mm"]
	var hl := float(fp[0]) * 0.5
	var hw := float(fp[1]) * 0.5
	# Slide: flat arrows just off each side of the probe head.
	_add("along+", "slide", "line", o + u * (hl + 14.0) + up * 4.0, u, "slide")
	_add("along-", "slide", "line", o - u * (hl + 14.0) + up * 4.0, -u, "slide")
	_add("across+", "slide", "line", o + n * (hw + 20.0) + up * 2.0, n, "slide")
	_add("across-", "slide", "line", o - n * (hw + 20.0) + up * 2.0, -n, "slide")
	# Tilt: arrows pointing down at the edge that goes down.
	_add("heel+", "heel", "line", o + u * (hl + 6.0) + up * 30.0, -up, "right end down")
	_add("heel-", "heel", "line", o - u * (hl + 6.0) + up * 30.0, -up, "left end down")
	_add("rock+", "rock", "line", o + n * (hw + 14.0) + up * 30.0, -up, "far edge down")
	_add("rock-", "rock", "line", o - n * (hw + 14.0) + up * 30.0, -up, "near edge down")
	# Rotate: curved arrows either side of the top of the handle.
	_add("turn+", "turn", "turn", o + up * 58.0 + u * 18.0, u, "clockwise")
	_add("turn-", "turn", "turn", o + up * 58.0 - u * 18.0, -u, "anticlockwise")
	# Pressure: on top of the handle.
	_add("press+", "press", "line", o + up * 66.0, -up, "press")
	_add("press-", "press", "line", o + up * 84.0, up, "ease off")
	# Needle: along the needle, at the hub.
	var d0: Vector3 = sim.dir
	var out_len := maxf(0.0, float(sim.cfg["needle"]["max_length_mm"]) - sim.length)
	var hub: Vector3 = sim.entry - d0 * (out_len + 16.0)
	_add("adv+", "needle", "line", hub + Vector3(0, 0, -10), d0, "advance")
	_add("adv-", "needle", "line", hub + Vector3(0, 0, -10) - d0 * 14.0, -d0, "back")
	_fit_groups()
	# Rotation arrows: show clockwise (from above) on the right, anticlockwise on the left.
	for it in items:
		if it["id"] == "turn+":
			it["cw"] = true
		elif it["id"] == "turn-":
			it["cw"] = false
	_spread()

## On a small screen the arrows can land on top of each other, and a thumb would press the wrong one.
func _spread() -> void:
	var gap := radius * 2.0 + spacing
	for turn in range(6):
		for i in range(items.size()):
			for j in range(i + 1, items.size()):
				var d: Vector2 = items[j]["pos"] - items[i]["pos"]
				var short := gap - d.length()
				if short <= 0.0:
					continue
				var way := d.normalized() if d.length() > 0.5 else Vector2.RIGHT
				items[i]["pos"] -= way * short * 0.5
				items[j]["pos"] += way * short * 0.5
		# Leave room for the label under each arrow.
		for it in items:
			it["pos"] = it["pos"].clamp(Vector2(radius, radius), (size - Vector2(radius, radius + 14.0)).max(Vector2(radius, radius)))

## Move each movement's arrows together so they all sit inside the 3D view (zoomed-in views
## would otherwise push pressure arrows off the top).
func _fit_groups() -> void:
	var m := radius + 4.0
	var groups := {}
	for it in items:
		groups[it["group"]] = true
	for gname in groups.keys():
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for it in items:
			if it["group"] == gname:
				lo = lo.min(it["pos"])
				hi = hi.max(it["pos"])
		var shift := Vector2.ZERO
		if lo.x < m:
			shift.x = m - lo.x
		elif hi.x > size.x - m:
			shift.x = size.x - m - hi.x
		if lo.y < m:
			shift.y = m - lo.y
		elif hi.y > size.y - m - 14.0:
			shift.y = size.y - m - 14.0 - hi.y
		if shift != Vector2.ZERO:
			for it in items:
				if it["group"] == gname:
					it["pos"] += shift

func _process(_dt: float) -> void:
	if not is_visible_in_tree():
		return
	_rebuild()
	queue_redraw()

func _hit(p: Vector2) -> String:
	var best := ""
	var bd := radius + 4.0
	for it in items:
		var d: float = p.distance_to(it["pos"])
		if d < bd:
			bd = d
			best = it["id"]
	return best

func _has_point(p: Vector2) -> bool:
	# Only the arrows themselves: a held arrow still hears its own release, wherever that happens.
	return _hit(p) != ""

func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		touches.erase(event.index)
		if event.pressed:
			var hit := _hit(event.position)
			if hit != "":
				touches[event.index] = hit
		held = touches.values()[-1] if not touches.is_empty() else ""
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			held = _hit(event.position)
		else:
			held = touches.values()[-1] if not touches.is_empty() else ""
		accept_event()
	elif event is InputEventMouseMotion:
		hover = _hit(event.position)

func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		hover = ""

func _draw() -> void:
	var font := get_theme_default_font()
	for it in items:
		var pos: Vector2 = it["pos"]
		var on: bool = it["id"] == held
		var hot: bool = it["id"] == hover
		var bg := Color(0.05, 0.07, 0.1, 0.55 if not on else 0.8)
		var col := UI.ACCENT if not on else UI.WARN
		if hot and not on:
			col = col.lightened(0.35)
		draw_circle(pos, radius, bg)
		draw_arc(pos, radius, 0, TAU, 32, Color(col, 0.8), 1.5)
		if it["kind"] == "turn":
			_draw_turn(pos, it.get("cw", true), col, radius / 17.0)
		else:
			_draw_arrow(pos, it["dir"], col, radius / 17.0)
		var lbl: String = it["label"]
		var w := font.get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		draw_string_outline(font, pos + Vector2(-w * 0.5, radius + 12.0), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, 4, Color(0, 0, 0, 0.7))
		draw_string(font, pos + Vector2(-w * 0.5, radius + 12.0), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(UI.TEXT, 0.85))

func _draw_arrow(c: Vector2, d: Vector2, col: Color, k: float) -> void:
	var a := c - d * 9.0 * k
	var b := c + d * 5.0 * k
	draw_line(a, b, col, 3.0 * k)
	var nrm := Vector2(-d.y, d.x)
	draw_colored_polygon(PackedVector2Array([c + d * 11.0 * k, b + nrm * 6.0 * k, b - nrm * 6.0 * k]), col)

func _draw_turn(c: Vector2, cw: bool, col: Color, k: float) -> void:
	var r := 9.0 * k
	var a0 := deg_to_rad(200.0)
	var a1 := deg_to_rad(470.0)
	draw_arc(c, r, a0, a1, 24, col, 3.0 * k)
	var end_a := a1 if cw else a0
	var p := c + Vector2(cos(end_a), sin(end_a)) * r
	var t := Vector2(-sin(end_a), cos(end_a)) * (1.0 if cw else -1.0)
	var nrm := Vector2(-t.y, t.x)
	draw_colored_polygon(PackedVector2Array([p + t * 6.0 * k, p + nrm * 5.0 * k, p - nrm * 5.0 * k]), col)
