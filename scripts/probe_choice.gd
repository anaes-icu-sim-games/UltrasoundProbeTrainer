extends Control
## Probe selection: the same target seen with a linear and a curved probe, and a choice between them.
## The questions, and what each probe is set to, are in data/lessons.json. Nothing is timed or scored.

signal back_requested
signal next_requested

const UI := preload("res://scripts/ui.gd")
const Sim := preload("res://scripts/sim.gd")
const USImage := preload("res://scripts/us_image.gd")
const Sandbox := preload("res://scripts/sandbox.gd")
const PROBES := ["linear", "curved"]
const NAMES := {"linear": "Linear", "curved": "Curved"}

var cfg: Dictionary
var lesson: Dictionary
var has_next := false
var question := 0
var answered := false
var done := false

var pictures: BoxContainer
var step_label: Label
var feedback_label: Label
var choose := {}
var images: Array = []
var next_button: Button

func setup(a_cfg: Dictionary, a_lesson: Dictionary, a_has_next := false) -> void:
	cfg = a_cfg
	lesson = a_lesson
	has_next = a_has_next
	_build()
	_show_question()

func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = UI.BG
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var root := UI.vbox(8)
	margin.add_child(root)
	var bar := UI.hbox(8)
	root.add_child(bar)
	bar.add_child(UI.label(str(lesson["title"]), 20))
	bar.add_child(_button("Menu", func(): back_requested.emit(), 14))

	pictures = BoxContainer.new()
	pictures.add_theme_constant_override("separation", 10)
	pictures.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(pictures)

	var panel := UI.panel(Color(0.12, 0.2, 0.28))
	root.add_child(panel)
	var pv := UI.vbox(6)
	panel.add_child(pv)
	pv.add_child(UI.label(str(lesson["intro"]), 14, UI.MUTED))
	step_label = UI.label("", 17)
	pv.add_child(step_label)
	feedback_label = UI.label("", 15, UI.WARN)
	pv.add_child(feedback_label)
	var row := UI.hbox(8)
	pv.add_child(row)
	for k in PROBES:
		choose[k] = _button(NAMES[k], _on_choose.bind(k), 17)
		row.add_child(choose[k])
	next_button = _button("Next", _on_next, 17)
	row.add_child(next_button)
	resized.connect(_relayout)
	_relayout()

func _button(text: String, pressed: Callable, font: int) -> Button:
	var b := UI.button(text, font)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.custom_minimum_size = Vector2(80, 44)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(pressed)
	return b

## Side by side on a wide screen, one above the other on a phone.
func _relayout() -> void:
	pictures.vertical = size.y > size.x

func _show_question() -> void:
	var qs: Array = lesson["questions"]
	var q: Dictionary = qs[question]
	answered = false
	step_label.text = "Question %d of %d: %s" % [question + 1, qs.size(), q["text"]]
	step_label.add_theme_color_override("font_color", UI.TEXT)
	feedback_label.text = ""
	next_button.visible = false
	UI.clear_children(pictures)
	images.clear()
	for k in PROBES:
		choose[k].visible = true
		choose[k].disabled = false
		var v := UI.vbox(2)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.size_flags_vertical = Control.SIZE_EXPAND_FILL
		pictures.add_child(v)
		var cap := UI.label("%s, %d MHz" % [NAMES[k], int(q["probes"][k]["mhz"])], 15)
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(cap)
		var img := USImage.new()
		img.size_flags_vertical = Control.SIZE_EXPAND_FILL
		v.add_child(img)
		img.setup(_scan(q, k))
		images.append(img)

## The target of question q as probe k sees it.
func _scan(q: Dictionary, k: String) -> Sim:
	var sim := Sim.new()
	sim.setup(cfg)
	sim.set_length(0.0)
	var p: Dictionary = q["probes"][k]
	sim.depth = float(p["depth_mm"])
	sim.freq_mhz = float(p["mhz"])
	if k == "curved":
		sim.set_curved(float(lesson["curved"]["face_radius_mm"]), float(lesson["curved"]["fan_deg"]))
	var at := func(a: Array) -> Vector3: return Vector3(float(a[0]), 0.0, float(a[1]))
	sim.nerve_c = at.call(q["nerve"])
	sim.nerve_r = float(q["nerve"][2])
	sim.artery_c = at.call(q["artery"])
	sim.artery_r0 = float(q["artery"][2])
	sim.vein_cs.assign([at.call(q["vein"])])
	sim.vein_r0s.assign([float(q["vein"][2])])
	return sim

func _on_choose(k: String) -> void:
	if answered:
		return
	var q: Dictionary = lesson["questions"][question]
	if k != str(q["answer"]):
		feedback_label.text = str(q["wrong"])
		feedback_label.add_theme_color_override("font_color", UI.WARN)
		return
	answered = true
	feedback_label.text = str(q["right"])
	feedback_label.add_theme_color_override("font_color", UI.GOOD)
	for b in PROBES:
		choose[b].disabled = true
	next_button.text = "Next"
	next_button.visible = true

func _on_next() -> void:
	if done:
		next_requested.emit()
	elif question + 1 < (lesson["questions"] as Array).size():
		question += 1
		_show_question()
	else:
		done = true
		Sandbox.mark_done(str(lesson["id"]))
		step_label.text = "Done. " + str(lesson["done_text"])
		step_label.add_theme_color_override("font_color", UI.GOOD)
		feedback_label.text = ""
		for b in PROBES:
			choose[b].visible = false
		next_button.text = "Next lesson"
		next_button.visible = has_next

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		back_requested.emit()

func _process(dt: float) -> void:
	for img in images:
		img.sim.time += dt
		img.refresh()
