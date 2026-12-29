extends Control
## Joy-Con / gamepad motion sensor test. Shows each connected controller, whether Godot sees
## motion sensors on it, the live gyroscope and accelerometer readings, and angles integrated from
## the gyro, so the axis mapping in data/sandbox.json ("gyro") can be checked and flipped.
## Motion sensors work on Windows, macOS, Linux and iOS builds, not in the web build.

signal back_requested

const UI := preload("res://scripts/ui.gd")

var list_label: Label
var live_label: Label
var tilt: Control
var device := -1
var angles := Vector3.ZERO
var gyro := Vector3.ZERO
var grav := Vector3.ZERO

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = UI.BG
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 24)
	add_child(m)
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var v := UI.vbox(10)
	m.add_child(v)
	v.add_child(UI.label("Joy-Con and gamepad gyro test", 26))
	v.add_child(UI.label("Pair a Joy-Con with the Mac over Bluetooth first. Hold it still on the table and press Calibrate. Then tilt it like a probe and watch which angle moves. Motion sensors do not work in the web version.", 16, UI.MUTED))
	var row := UI.hbox(8)
	v.add_child(row)
	for spec in [["Next controller", _next], ["Calibrate (hold still 2 s)", _calibrate], ["Zero angles", _zero], ["Back (Esc)", func(): back_requested.emit()]]:
		var b := UI.button(spec[0], 16)
		b.pressed.connect(spec[1])
		row.add_child(b)
	list_label = UI.label("", 16)
	v.add_child(list_label)
	var h := UI.hbox(20)
	h.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(h)
	live_label = UI.label("", 18)
	live_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(live_label)
	tilt = Control.new()
	tilt.custom_minimum_size = Vector2(320, 320)
	tilt.draw.connect(_draw_tilt)
	h.add_child(tilt)
	Input.joy_connection_changed.connect(func(_d, _c): _pick_first())
	_pick_first()

func _pick_first() -> void:
	var pads := Input.get_connected_joypads()
	device = -1
	for d in pads:
		if Input.has_joy_motion_sensors(d):
			device = d
			break
	if device < 0 and pads.size() > 0:
		device = pads[0]
	_enable()

func _next() -> void:
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		return
	var i := pads.find(device)
	device = pads[(i + 1) % pads.size()]
	_enable()

func _enable() -> void:
	angles = Vector3.ZERO
	if device >= 0 and Input.has_joy_motion_sensors(device):
		Input.set_joy_motion_sensors_enabled(device, true)

func _calibrate() -> void:
	if device < 0 or not Input.has_joy_motion_sensors(device):
		return
	Input.start_joy_motion_sensors_calibration(device)
	await get_tree().create_timer(2.0).timeout
	Input.stop_joy_motion_sensors_calibration(device)
	angles = Vector3.ZERO

func _zero() -> void:
	angles = Vector3.ZERO

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		back_requested.emit()

func _exit_tree() -> void:
	for d in Input.get_connected_joypads():
		if Input.has_joy_motion_sensors(d):
			Input.set_joy_motion_sensors_enabled(d, false)

func _process(dt: float) -> void:
	var pads := Input.get_connected_joypads()
	var lines := []
	if pads.is_empty():
		lines.append("No controllers found.")
	for d in pads:
		lines.append("%s #%d  %s  motion sensors: %s" % ["→" if d == device else " ", d, Input.get_joy_name(d),
			"yes" if Input.has_joy_motion_sensors(d) else "no"])
	list_label.text = "\n".join(lines)
	if device < 0 or not Input.has_joy_motion_sensors(device):
		live_label.text = "No motion sensors on the selected controller."
		tilt.queue_redraw()
		return
	gyro = Input.get_joy_gyroscope(device)
	grav = Input.get_joy_gravity(device)
	var acc := Input.get_joy_accelerometer(device)
	angles += gyro * dt
	var cal := "calibrating..." if Input.is_joy_motion_sensors_calibrating(device) else ("calibrated" if Input.is_joy_motion_sensors_calibrated(device) else "not calibrated")
	live_label.text = ("Sensor rate: %.0f Hz   (%s)\n\nGyro (°/s)\n  x (pitch) %+7.1f\n  y (yaw)   %+7.1f\n  z (roll)  %+7.1f\n\n" +
		"Angle from gyro (°)\n  x %+7.1f\n  y %+7.1f\n  z %+7.1f\n\nAccelerometer (m/s²)  %+.1f  %+.1f  %+.1f\nGravity (m/s²)        %+.1f  %+.1f  %+.1f\n\n" +
		"In the sandbox (press G there) the default mapping is: rock = x, heel-toe = z, turn = y.\nChange data/sandbox.json \"gyro\" if a movement goes the wrong way.") % [
		Input.get_joy_motion_sensors_rate(device), cal,
		rad_to_deg(gyro.x), rad_to_deg(gyro.y), rad_to_deg(gyro.z),
		rad_to_deg(angles.x), rad_to_deg(angles.y), rad_to_deg(angles.z),
		acc.x, acc.y, acc.z, grav.x, grav.y, grav.z]
	tilt.queue_redraw()

## A bubble level from gravity, plus a needle showing the integrated yaw.
func _draw_tilt() -> void:
	var s := tilt.size
	var c := s * 0.5
	var r := minf(s.x, s.y) * 0.45
	tilt.draw_rect(Rect2(Vector2.ZERO, s), UI.PANEL)
	tilt.draw_arc(c, r, 0, TAU, 64, UI.MUTED, 2.0)
	tilt.draw_line(c - Vector2(r, 0), c + Vector2(r, 0), Color(UI.MUTED, 0.4), 1.0)
	tilt.draw_line(c - Vector2(0, r), c + Vector2(0, r), Color(UI.MUTED, 0.4), 1.0)
	if grav.length() > 0.1:
		var g := grav / 9.8
		tilt.draw_circle(c + Vector2(-g.x, g.z) * r, 12.0, UI.ACCENT)
	var a := -angles.y
	tilt.draw_line(c, c + Vector2(sin(a), -cos(a)) * r * 0.8, UI.WARN, 3.0)
