extends PanelContainer
## The ultrasound machine's controls, under the image: depth and gain steppers, frequency, midline,
## colour flow and a reset. A lesson can show only some of them.
## Every range and step comes from "machine" in data/sandbox.json.

## The learner changed a setting.
signal changed

const UI := preload("res://scripts/ui.gd")
const Sim := preload("res://scripts/sim.gd")

var sim: Sim
var depth_value: Label
var gain_value: Label
var depth_buttons: Array[Button] = []
var gain_buttons: Array[Button] = []
var freq_buttons: Array[Button] = []
var midline_button: Button
var colour_button: Button

## controls: which to show, out of depth, gain, frequency, midline, colour and reset. Empty shows them all.
func setup(s: Sim, controls: Array = []) -> void:
	sim = s
	var sb := StyleBoxFlat.new()
	sb.bg_color = UI.PANEL
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(8)
	add_theme_stylebox_override("panel", sb)
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 10)
	flow.add_theme_constant_override("v_separation", 8)
	add_child(flow)
	depth_value = _stepper(flow, "Depth", 56.0, change_depth, depth_buttons)
	gain_value = _stepper(flow, "Gain", 38.0, change_gain, gain_buttons)
	var fh := UI.hbox(6)
	flow.add_child(fh)
	var group := ButtonGroup.new()
	var fs: Array = sim.cfg["machine"]["frequencies"]
	for i in range(fs.size()):
		var b := _button("%s\n%d MHz" % [fs[i]["name"], int(fs[i]["mhz"])], 58.0)
		b.toggle_mode = true
		b.button_group = group
		b.add_theme_font_size_override("font_size", 13)
		b.add_theme_constant_override("line_spacing", -2)
		_light_when_on(b)
		b.pressed.connect(change_frequency.bind(i))
		fh.add_child(b)
		freq_buttons.append(b)
	midline_button = _switch(flow, "Midline", toggle_midline)
	colour_button = _switch(flow, "Colour", toggle_colour)
	var reset := _button("Reset", 56.0)
	reset.add_theme_font_size_override("font_size", 15)
	reset.pressed.connect(func():
		sim.reset_machine()
		refresh())
	flow.add_child(reset)
	colour_button.visible = bool(sim.cfg["doppler"]["show"])
	if not controls.is_empty():
		depth_value.get_parent().visible = "depth" in controls
		gain_value.get_parent().visible = "gain" in controls
		fh.visible = "frequency" in controls
		midline_button.visible = "midline" in controls
		colour_button.visible = colour_button.visible and "colour" in controls
		reset.visible = "reset" in controls
	refresh()

## In the lessons, thumb-sized buttons on a phone.
func size_for(portrait: bool) -> void:
	for b in depth_buttons + gain_buttons:
		b.custom_minimum_size = Vector2(62, 58) if portrait else Vector2(44, 44)
		b.add_theme_font_size_override("font_size", 26 if portrait else 18)
	for b in freq_buttons:
		b.custom_minimum_size = Vector2(110, 58) if portrait else Vector2(58, 44)
		b.add_theme_font_size_override("font_size", 15 if portrait else 13)
	midline_button.custom_minimum_size = Vector2(140, 58) if portrait else Vector2(62, 44)

## A button that stays on until pressed again.
func _switch(parent: Control, title: String, toggle: Callable) -> Button:
	var b := _button(title, 62.0)
	b.add_theme_font_size_override("font_size", 15)
	b.toggle_mode = true
	_light_when_on(b)
	b.pressed.connect(toggle)
	parent.add_child(b)
	return b

## Blue while the button is switched on.
func _light_when_on(b: Button) -> void:
	var on := StyleBoxFlat.new()
	on.bg_color = UI.ACCENT.darkened(0.45)
	on.set_corner_radius_all(4)
	b.add_theme_stylebox_override("pressed", on)
	b.add_theme_stylebox_override("hover_pressed", on)

func _button(text: String, w: float) -> Button:
	var b := UI.button(text, 18)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.custom_minimum_size = Vector2(w, 44)
	b.focus_mode = Control.FOCUS_NONE
	return b

## [-] name and value [+]; the two buttons are added to `made`.
func _stepper(parent: Control, title: String, value_w: float, change: Callable, made: Array[Button]) -> Label:
	var h := UI.hbox(6)
	parent.add_child(h)
	h.tooltip_text = title
	var down := _button("\u2212", 44.0)
	down.pressed.connect(change.bind(-1))
	h.add_child(down)
	var v := UI.label("", 15, UI.TEXT, false)
	v.add_theme_constant_override("line_spacing", -1)
	v.custom_minimum_size = Vector2(value_w, 0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h.add_child(v)
	var up := _button("+", 44.0)
	up.pressed.connect(change.bind(1))
	h.add_child(up)
	made.assign([down, up])
	return v

func change_depth(d: int) -> void:
	sim.set_depth_step(sim.depth_i + d)
	refresh()
	changed.emit()

func change_gain(d: int) -> void:
	sim.set_gain(sim.gain + d * float(sim.cfg["machine"]["gain_step"]))
	refresh()
	changed.emit()

func change_frequency(i: int) -> void:
	sim.set_frequency(i)
	refresh()
	changed.emit()

func toggle_midline() -> void:
	sim.midline = not sim.midline
	refresh()

func toggle_colour() -> void:
	sim.colour = not sim.colour
	refresh()

func refresh() -> void:
	colour_button.set_pressed_no_signal(sim.colour)
	midline_button.set_pressed_no_signal(sim.midline)
	for i in range(freq_buttons.size()):
		freq_buttons[i].set_pressed_no_signal(i == sim.freq_i)
	depth_value.text = "Depth\n%.1f cm" % (sim.depth / 10.0)
	gain_value.text = "Gain\n%d" % int(round(sim.gain))
	depth_buttons[0].disabled = sim.depth_i == 0
	depth_buttons[1].disabled = sim.depth_i == (sim.cfg["machine"]["depth_steps_mm"] as Array).size() - 1
	gain_buttons[0].disabled = sim.gain <= 0.0
	gain_buttons[1].disabled = sim.gain >= 100.0
