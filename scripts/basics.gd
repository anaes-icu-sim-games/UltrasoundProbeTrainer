extends Control
## Understanding the ultrasound image: the first section on the menu. Four ideas, one screen and one task each, every
## one of them skippable. Wording is in data/basics.json. Nothing is timed or scored.
##   1 slice   lose the needle by sliding, find it again, then match an image to a probe position
##   2 tissue  labels, press the veins closed, then tap each structure
##   3 angle   steeper approaches fade the needle, heel-toe brings some brightness back
##   4 marker  say which side the needle comes from, then with the probe turned round

signal back_requested
signal lessons_requested

const UI := preload("res://scripts/ui.gd")
const Sim := preload("res://scripts/sim.gd")
const USImage := preload("res://scripts/us_image.gd")
const View3D := preload("res://scripts/view3d.gd")
const ProbeArrows := preload("res://scripts/probe_arrows.gd")

const PROGRESS_FILE := "user://progress.json"
const STEPS := [["lose", "find", "pick"], ["labels", "press", "tap"], ["steepen", "heel"], ["same", "turned"]]
const FLAT_ANGLE := 15.0
const STEEP_ANGLE := 60.0
const ANGLE_STEP := 5.0
const HEEL_GAIN := 14.0
const NEEDLE_COLOUR := Color(1.0, 0.65, 0.25)
const TAP_REACH_MM := 1.8
const PICK_POSES := {
	"line": {"x": -4.0, "y": 0.0, "turn": 0.0},
	"across": {"x": -4.0, "y": 0.0, "turn": 35.0},
	"beside": {"x": -4.0, "y": 14.0, "turn": 0.0},
}
const PICK_SHOWS := {
	"line": "in line with the needle, so the whole shaft shows",
	"across": "turned across the needle, so only the short piece inside the slice shows",
	"beside": "in line but off to one side, so the needle is missing from the image",
}

var cfg: Dictionary
var data: Dictionary
var rng := RandomNumberGenerator.new()
var idea := 0
var step := 0
var idea_done := false
var opened := false
var hold_t := 0.0

var sim: Sim
var img
var view3d
var arrows
var row: BoxContainer
var right: VBoxContainer
var stage: Control
var cards: BoxContainer
var title_label: Label
var step_label: Label
var feedback_label: Label
var status_label: Label
var actions: HFlowContainer
var next_button: Button
var skip_button: Button
var chips: Array[Button] = []

# Per-idea state.
var pick_order: Array = []
var pick_answer := ""
var card_views: Array = []
var tap_queue: Array = []
var found: Array = []
var advancing := false
var after_advance := Callable()

func setup(a_cfg: Dictionary, a_data: Dictionary, first := 0) -> void:
	cfg = a_cfg
	data = a_data
	rng.randomize()
	sim = Sim.new()
	sim.setup(cfg)
	_build()
	start_idea(first)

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

	var bar := UI.hbox(6)
	root.add_child(bar)
	title_label = UI.label("", 20)
	bar.add_child(title_label)
	for i in range(4):
		var c := _button(str(i + 1), start_idea.bind(i), 15)
		c.custom_minimum_size = Vector2(38, 38)
		c.tooltip_text = str(data["ideas"][i]["title"])
		bar.add_child(c)
		chips.append(c)
	var menu_b := _button("Menu", func(): back_requested.emit(), 15)
	menu_b.custom_minimum_size = Vector2(0, 38)
	bar.add_child(menu_b)

	row = BoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(row)
	img = USImage.new()
	img.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	img.size_flags_vertical = Control.SIZE_EXPAND_FILL
	img.gui_input.connect(_on_image_input)
	row.add_child(img)
	img.setup(sim)

	right = UI.vbox(8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(right)
	var panel := UI.panel(Color(0.12, 0.2, 0.28))
	right.add_child(panel)
	var pv := UI.vbox(6)
	panel.add_child(pv)
	step_label = UI.label("", 17)
	pv.add_child(step_label)
	feedback_label = UI.label("", 15, UI.WARN)
	pv.add_child(feedback_label)
	actions = HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", 8)
	actions.add_theme_constant_override("v_separation", 8)
	pv.add_child(actions)
	next_button = _button("Next", next_idea, 17)
	next_button.custom_minimum_size = Vector2(110, 44)
	actions.add_child(next_button)
	skip_button = _button("Skip this one", next_idea, 14)
	skip_button.flat = true
	actions.add_child(skip_button)

	stage = Control.new()
	stage.custom_minimum_size = Vector2(300, 200)
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(stage)
	view3d = View3D.new()
	stage.add_child(view3d)
	view3d.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view3d.setup(sim)
	view3d.colour_needle(NEEDLE_COLOUR)
	arrows = ProbeArrows.new()
	arrows.sim = sim
	arrows.view = view3d
	stage.add_child(arrows)
	arrows.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cards = BoxContainer.new()
	cards.add_theme_constant_override("separation", 8)
	cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cards.visible = false
	right.add_child(cards)
	status_label = UI.label("", 14, UI.MUTED)
	right.add_child(status_label)
	resized.connect(_relayout)
	_relayout()

func _button(text: String, f: Callable, font := 16) -> Button:
	var b := UI.button(text, font)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(f)
	return b

func _action(text: String, f: Callable) -> Button:
	var b := _button(text, f, 17)
	b.custom_minimum_size = Vector2(110, 46)
	actions.add_child(b)
	actions.move_child(b, actions.get_child_count() - 3)
	return b

## Phones held upright: image on top, then the task, then the 3D view.
func _relayout() -> void:
	var portrait := size.y > size.x
	row.vertical = portrait
	# On a phone the image keeps one size, so it does not jump as the text below it changes.
	img.size_flags_vertical = Control.SIZE_FILL if portrait else Control.SIZE_EXPAND_FILL
	img.size_flags_stretch_ratio = 1.5
	img.custom_minimum_size = Vector2(0, 300) if portrait else Vector2(0, 0)
	stage.custom_minimum_size = Vector2(300, 170) if portrait else Vector2(300, 200)
	step_label.add_theme_font_size_override("font_size", 16 if portrait else 17)
	_set_title()
	right.custom_minimum_size = Vector2(0, 0) if portrait else Vector2(470, 0)
	cards.vertical = true
	arrows.size_for(portrait)
	title_label.add_theme_font_size_override("font_size", 16 if portrait else 22)
	_aim_camera()

func _set_title() -> void:
	var t := str(data["ideas"][idea]["title"])
	title_label.text = t if size.y > size.x else "%d of 4: %s" % [idea + 1, t]

func _aim_camera() -> void:
	view3d.preset("you")
	if idea == 3:
		# Face on, so the marker shows at whichever end of the probe it is.
		view3d.yaw = 0.0
		view3d.pitch = 20.0
	if size.y > size.x:
		view3d.dist = 125.0
	view3d._update_camera()

# ---------------------------------------------------------------- moving between ideas and steps

func start_idea(i: int) -> void:
	log_leaving()
	opened = true
	idea = clampi(i, 0, 3)
	idea_done = false
	UI.log_open("basics", str(data["ideas"][idea]["id"]), str(data["ideas"][idea]["title"]))
	advancing = false
	found.clear()
	sim.reset_probe()
	_put_needle(30.0)
	img.show_labels = false
	img.show_tip = false
	img.label_all = idea == 1
	img.label_only = []
	img.push = 0.0
	_set_title()
	_aim_camera()
	_mark_chips()
	match idea:
		2:
			_put_needle(FLAT_ANGLE)
		3:
			sim.set_length(2.0)
	_start_step(0)

func next_idea() -> void:
	if idea < 3:
		start_idea(idea + 1)
	else:
		_finish()

func _mark_chips() -> void:
	var prog := _progress()
	for i in range(4):
		var is_done: bool = prog.get(str(data["ideas"][i]["id"]), false)
		chips[i].text = "✓" if is_done and i != idea else str(i + 1)
		chips[i].add_theme_color_override("font_color", UI.ACCENT if i == idea else (UI.GOOD if is_done else UI.MUTED))

## Straight in-plane needle at this angle from the usual entry point, stopping short of the nerve.
func _put_needle(angle: float) -> void:
	sim.reset_needle()
	sim.needle_angle = angle
	sim.update_needle_dir()
	sim._straight_path()
	var a := deg_to_rad(angle)
	sim.set_length(minf(26.0 / cos(a), 26.0 / sin(a)))

func _step_id() -> String:
	return STEPS[idea][step]

func _text() -> String:
	return str(data["ideas"][idea]["steps"][_step_id()])

func _clear_actions() -> void:
	for c in actions.get_children():
		if c != next_button and c != skip_button:
			actions.remove_child(c)
			c.queue_free()

func _start_step(i: int) -> void:
	step = i
	hold_t = 0.0
	_clear_actions()
	_say("")
	step_label.add_theme_color_override("font_color", UI.TEXT)
	next_button.visible = false
	skip_button.visible = true
	arrows.visible = false
	arrows.held = ""
	_show_cards(false)
	var t := _text()
	match _step_id():
		"lose", "find":
			img.show_tip = _step_id() == "lose"
			_arrows_for("slide", ["across+", "across-"])
		"pick":
			_start_pick()
		"labels":
			_action("Show labels", func():
				img.show_labels = true
				img.show_tip = true
				_start_step(1))
		"press":
			_arrows_for("press", [])
		"tap":
			sim.reset_probe()
			img.show_labels = false
			img.show_tip = false
			tap_queue = ["nerve", "artery", "vein", "needle", "needle tip"]
			if sim.has_fascia():
				tap_queue.append("fascia")
			_shuffle(tap_queue)
			t = t % tap_queue[0]
		"steepen":
			img.show_tip = true
			t = t % int(STEEP_ANGLE)
			_action("Flatter", _tilt_needle.bind(-ANGLE_STEP))
			_action("Steeper", _tilt_needle.bind(ANGLE_STEP))
		"heel":
			_arrows_for("heel", [])
		"same", "turned":
			if _step_id() == "turned":
				sim.set_length(2.0)
				sim.turn = 180.0
				sim.update_basis()
			_action("Left", _answer_side.bind("left"))
			_action("Right", _answer_side.bind("right"))
	step_label.text = t
	_sync()

func _arrows_for(group: String, ids: Array) -> void:
	arrows.visible = true
	arrows.show_group(group)
	arrows.enabled["needle"] = false
	arrows.only_ids = ids

func _shuffle(a: Array) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = a[i]
		a[i] = a[j]
		a[j] = tmp

## Adds this idea to the anonymous log.
func _log_idea(completed: bool) -> void:
	UI.log_use({"type": "basics", "id": str(data["ideas"][idea]["id"]), "title": str(data["ideas"][idea]["title"]), "completed": completed})

func log_leaving() -> void:
	if opened and not idea_done:
		_log_idea(false)

## The task is done: show the message to take away.
func _complete(lead: String) -> void:
	_log_idea(true)
	idea_done = true
	_clear_actions()
	arrows.visible = false
	arrows.held = ""
	step_label.text = "Remember: " + str(data["ideas"][idea]["takeaway"])
	step_label.add_theme_color_override("font_color", UI.GOOD)
	_say(lead, true)
	next_button.text = "Next" if idea < 3 else "Finish"
	next_button.visible = true
	skip_button.visible = false
	var prog := _progress()
	prog[str(data["ideas"][idea]["id"])] = true
	var f := FileAccess.open(PROGRESS_FILE, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(prog))
		f.close()
	_mark_chips()

func _progress() -> Dictionary:
	var f := FileAccess.open(PROGRESS_FILE, FileAccess.READ)
	if f != null:
		var p = JSON.parse_string(f.get_as_text())
		if p is Dictionary:
			return p
	return {}

func _say(text: String, good := false) -> void:
	feedback_label.visible = text != ""
	feedback_label.text = text
	feedback_label.add_theme_color_override("font_color", UI.TEXT if good else UI.WARN)

func _finish() -> void:
	set_process(false)
	for c in get_children():
		if c is MarginContainer:
			c.queue_free()
	var center := CenterContainer.new()
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var v := UI.vbox(14)
	v.custom_minimum_size = Vector2(minf(680.0, size.x - 32.0), 0)
	center.add_child(v)
	v.add_child(UI.label("Four things to remember", 28))
	for it in data["ideas"]:
		var p := UI.panel()
		v.add_child(p)
		var pv := UI.vbox(2)
		p.add_child(pv)
		pv.add_child(UI.label(str(it["title"]), 17))
		pv.add_child(UI.label(str(it["takeaway"]), 15, UI.MUTED))
	var h := UI.hbox(10)
	v.add_child(h)
	h.add_child(_button("Go on to the machine settings", func(): lessons_requested.emit(), 18))
	h.add_child(_button("Menu", func(): back_requested.emit(), 18))
	row = null

# ---------------------------------------------------------------- idea 1: which position made this?

func _start_pick() -> void:
	pick_order = PICK_POSES.keys()
	_shuffle(pick_order)
	pick_answer = pick_order[rng.randi_range(0, 2)]
	_pose(sim, pick_answer)
	UI.clear_children(cards)
	card_views.clear()
	for k in pick_order:
		var s := Sim.new()
		s.setup(cfg)
		s.set_length(26.0 / cos(deg_to_rad(30.0)))
		_pose(s, k)
		var holder := Control.new()
		holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
		holder.custom_minimum_size = Vector2(300, 58)
		cards.add_child(holder)
		var v3 := View3D.new()
		v3.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(v3)
		v3.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		v3.setup(s)
		v3.plan_view(NEEDLE_COLOUR)
		v3.refresh()
		var b := _button("", _on_pick.bind(k), 22)
		var clear := StyleBoxFlat.new()
		clear.bg_color = Color(0, 0, 0, 0)
		clear.border_color = Color(UI.MUTED, 0.5)
		clear.set_border_width_all(2)
		clear.set_corner_radius_all(6)
		clear.set_content_margin_all(8)
		var hot: StyleBoxFlat = clear.duplicate()
		hot.border_color = UI.ACCENT
		b.add_theme_stylebox_override("normal", clear)
		b.add_theme_stylebox_override("hover", hot)
		b.add_theme_stylebox_override("pressed", hot)
		holder.add_child(b)
		b.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var letter := UI.label("ABC"[card_views.size()], 22, UI.TEXT, false)
		letter.position = Vector2(8, 2)
		letter.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(letter)
		card_views.append({"key": k, "view": v3, "button": b, "box": clear})
	_show_cards(true)

func _pose(s: Sim, k: String) -> void:
	var p: Dictionary = PICK_POSES[k]
	s.reset_probe()
	s.pos = Vector2(p["x"], p["y"])
	s.turn = p["turn"]
	s.update_basis()

func _show_cards(on: bool) -> void:
	cards.visible = on
	stage.visible = not on
	if not on:
		UI.clear_children(cards)
		card_views.clear()

func _on_pick(k: String) -> void:
	if idea_done:
		return
	for c in card_views:
		if c["key"] == k:
			var col: Color = UI.GOOD if k == pick_answer else UI.BAD
			for st in ["normal", "hover", "pressed"]:
				var sb: StyleBoxFlat = c["button"].get_theme_stylebox(st)
				sb.border_color = col
				sb.set_border_width_all(3)
	if k == pick_answer:
		_complete("Yes. The probe is %s." % PICK_SHOWS[k])
	else:
		_say("Not that one. There the probe is %s." % PICK_SHOWS[k])

# ---------------------------------------------------------------- idea 2: tap the structure

func _on_image_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	if idea != 1 or _step_id() != "tap" or idea_done:
		return
	var p = img.to_mm(event.position)
	if p != null:
		_on_tap(p)

## A tap counts if it lands on the structure, or close to it and not on another one.
func _on_tap(p: Vector2) -> void:
	var d := sim.structure_distances(p.x, p.y)
	var want: String = tap_queue[0]
	var on := ""
	for k in ["needle", "vein", "artery", "nerve", "fascia"]:
		if d[k] <= 0.0:
			on = k
			break
	if want == "needle tip" and on == "needle" and d[want] > TAP_REACH_MM:
		_say("That is the shaft. The tip is the end of the needle, deep in the tissue. Try again.")
		return
	if on == want or (d[want] <= TAP_REACH_MM and (on in ["", "fascia"] or want == "needle tip")):
		found.append(want.capitalize() if want != "needle tip" else "Needle tip")
		if want == "needle tip":
			img.show_tip = true
		tap_queue.pop_front()
		img.label_only = found
		img.show_labels = true
		if tap_queue.is_empty():
			_complete("All found.")
		else:
			step_label.text = "Tap the %s." % tap_queue[0]
			_say("Yes, that is %s." % _named(want), true)
	elif on != "":
		_say("That is %s. Try again: tap the %s." % [_named(on), want])
	else:
		_say("That is muscle, or the edge of something. Try again: tap the %s." % want)

static func _named(s: String) -> String:
	return {"artery": "an artery", "fascia": "fascia"}.get(s, "a " + s)

# ---------------------------------------------------------------- idea 3: angle

func _tilt_needle(d: float) -> void:
	_put_needle(clampf(sim.needle_angle + d, FLAT_ANGLE, STEEP_ANGLE))
	if sim.needle_angle >= STEEP_ANGLE - 0.1:
		_start_step(1)
	_sync()

# ---------------------------------------------------------------- idea 4: which side?

func _answer_side(side: String) -> void:
	var right_side: String = "left" if _step_id() == "same" else "right"
	var ok := side == right_side
	_clear_actions()
	advancing = true
	_say("Watch the needle go in.", true)
	after_advance = func():
		var why := ""
		if _step_id() == "same":
			why = "The needle is on the marker side of the probe, so it comes in on the dot side of the screen, the left."
			step_label.text = ("Yes. " if ok else "Not this time. ") + why
			_say("")
			_action("Turn the probe round", _start_step.bind(1))
		else:
			why = "The marker is now at the far end from the needle, so the needle comes in on the side away from the dot, the right."
			_complete(("Yes. " if ok else "Not this time. ") + why)

# ---------------------------------------------------------------- every frame

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_ESCAPE:
				back_requested.emit()
			KEY_ENTER, KEY_KP_ENTER:
				if row != null and next_button.visible:
					next_idea()

static func _k(code: Key) -> float:
	return 1.0 if Input.is_physical_key_pressed(code) else 0.0

func _process(dt: float) -> void:
	if sim == null or row == null:
		return
	sim.time += dt
	var pc: Dictionary = cfg["probe"]
	var ha: Array = arrows.held_input()
	if arrows.visible:
		match _step_id():
			"lose", "find":
				var lim := 12.0
				var v: float = clampf(ha[1] + _k(KEY_W) - _k(KEY_S), -1.0, 1.0)
				sim.pos.y = clampf(sim.pos.y + v * float(pc["slide_speed_mm_s"]) * 0.5 * dt, -lim, lim)
			"press":
				var v: float = clampf(ha[5] + _k(KEY_R) - _k(KEY_F), -1.0, 1.0)
				sim.pressure = clampf(sim.pressure + v * float(pc["pressure_speed_per_s"]) * 0.5 * dt, 0.0, 1.0)
			"heel":
				var v: float = clampf(ha[4] + _k(KEY_RIGHT) - _k(KEY_LEFT), -1.0, 1.0)
				var hl := float(pc["limits"]["heel_deg"])
				sim.heel = clampf(sim.heel + v * float(pc["angle_speed_deg_s"]) * 0.6 * dt, -hl, hl)
		sim.update_basis()
	if advancing:
		var full := 26.0 / cos(deg_to_rad(30.0))
		sim.set_length(minf(full, sim.length + 12.0 * dt))
		img.push = minf(1.0, img.push + dt * 5.0)
		if sim.length >= full:
			advancing = false
			after_advance.call()
	else:
		img.push = maxf(0.0, img.push - dt * 2.5)
	_check(dt)
	_sync()

## Moves on once the goal has been held for a moment.
func _check(dt: float) -> void:
	if idea_done:
		return
	var ok := false
	match _step_id():
		"lose":
			ok = not sim.tip_in_view() and sim.shaft_visible() < 0.02
		"find":
			ok = sim.tip_in_view() and sim.shaft_visible() > 0.7
		"press":
			ok = sim.vein_open() <= 0.15
		"heel":
			ok = sim.incidence_deg() <= STEEP_ANGLE - HEEL_GAIN
	hold_t = hold_t + dt if ok else 0.0
	# Finding the needle counts at once: held any longer, a moving probe would slide past it again.
	if hold_t < (0.1 if _step_id() == "find" else 0.6):
		return
	match _step_id():
		"heel":
			_complete("Brighter again. The needle itself did not move: the probe now meets it at %d° instead of %d°." % [int(round(sim.incidence_deg())), int(STEEP_ANGLE)])
		_:
			_start_step(step + 1)

func _sync() -> void:
	img.refresh()
	view3d.refresh()
	var t := ""
	match _step_id():
		"lose", "find", "press", "heel":
			if not idea_done:
				t = "Press and hold an arrow." if size.y > size.x else str(data["ideas"][idea]["keys"])
	if idea == 2:
		t = "Needle at %d° to the probe face, all in the beam. %s" % [int(round(sim.incidence_deg())), t]
	status_label.text = t
	status_label.visible = t != ""
