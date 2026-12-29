extends Control
## Practice screen: the free sandbox, or one lesson from data/lessons.json.
## Controls: keyboard (and gamepad) or press-and-hold arrows round the probe in the 3D view, chosen
## with the Controls button (arrows suit phones and tablets). The layout stacks vertically on a
## portrait screen. Nothing is timed, in line with the perc trache design rules.

signal back_requested
signal next_requested

const UI := preload("res://scripts/ui.gd")
const Sim := preload("res://scripts/sim.gd")
const USImage := preload("res://scripts/us_image.gd")
const View3D := preload("res://scripts/view3d.gd")
const MachinePanel := preload("res://scripts/machine_panel.gd")
const NeedleTrack := preload("res://scripts/needle_track.gd")
const CreepTrack := preload("res://scripts/creep_track.gd")
const ProbeArrows := preload("res://scripts/probe_arrows.gd")

const CONTROLS_FILE := "user://controls.txt"
const PROGRESS_FILE := "user://progress.json"
const ALL_MOVES := ["slide", "turn", "rock", "heel", "press", "needle"]
const LESSON_KEYS := {"slide": "Slide: W away, S towards you, A/D along", "turn": "Rotate: Q/E", "rock": "Fan / rock: Up/Down",
	"heel": "Heel-toe: Left/Right", "press": "Pressure: R more, F less", "needle": "Needle: Space advance, B withdraw"}
const MOVE_NAMES := {"slide": "Slide", "turn": "Rotate", "rock": "Fan / rock", "heel": "Heel-toe", "press": "Pressure"}

var sim: Sim
var img
var machine
var left: VBoxContainer
var view3d
var arrows
var row: BoxContainer
var page: Control
var right: VBoxContainer
var guide_box: Control
var moves_row: HBoxContainer
var move_buttons := {}
var tip_label: Label
var info_label: Label
var safety_label: Label
var probe_label: Label
var help_label: Label
var controls_button: Button
var lesson_title: Label
var intro_label: Label
var restart_button: Button
var step_label: Label
var feedback_label: Label
var confirm_button: Button
var next_button: Button
var rng := RandomNumberGenerator.new()

var lesson: Dictionary = {}
var has_next := false
## Machine controls this lesson shows. Empty for lessons that keep the starting settings.
var controls: Array = []
var hud: Control
var cams: Control
var stage: Control
var allowed: Array = ALL_MOVES.duplicate()
var show_3d := true
var step_i := 0
var hold_t := 0.0
var done := false
var wrong_calls := 0
var control_mode := "keys"

# What has happened this attempt.
var slide_used := 0.0
var angle_used := 0.0
var pressure_used := 0.0
var blind_mm := 0.0
var nerve_entries := 0
var vessel_entries := 0
var was_in_vessel := ""
var labels_button: Button
var plane_button: Button
var was_in_nerve := false
## Shown over the image while the needle is against the nerve.
var nerve_warning: Control
const AT_NERVE := "Stop and withdraw: the needle has reached the nerve."

# Lessons where the needle advances by itself while the learner follows it with the probe.
var follow: Dictionary = {}
## True when the learner holds a button to advance the needle, instead of it moving by itself.
var hands_on := false
## True for a needle that crosses the beam and is advanced in small steps, with the beam kept just ahead.
var creep := false
## How long both hands have been still, and where the probe was.
var idle_t := 0.0
var advancing := false
var idle_pose := Vector3.ZERO
var back_button: Button
## The advance or back button now held down: +1 or -1 for each.
var needle_holds := {}
var still_t := 0.0
## Accidental probe movements still to come, and the one happening now.
var slips: Array = []
var slip: Dictionary = {}
var running := false
var arrived := false
var go_button: Button
var go_pressed_at := -1000
var go_held := false

# On a phone the instructions are a card over the probe, put away once read. A short prompt stays.
var card: PanelContainer
var card_open := true
var card_intro: Label
var card_step: Label
var card_restart: Button
var prompt_row: Control
var prompt_label: Label
var menu_button: Button
var track
var track_box: Control
var track_label: Label

# Lessons with several needles that cross the beam, found one after another without the 3D view. A right
# answer shows the 3D view until the learner asks for the next needle.
var revealed := false
var reveal_t := 0.0
var guide_note: Control
var beyond_step := -1

var gyro_on := false
var gyro_device := -1

func setup(cfg: Dictionary, a_lesson: Dictionary = {}, a_has_next := false) -> void:
	sim = Sim.new()
	sim.setup(cfg)
	rng.randomize()
	lesson = a_lesson
	has_next = a_has_next
	control_mode = _load_control_mode()
	if not lesson.is_empty():
		allowed = lesson.get("movements", ALL_MOVES)
		show_3d = bool(lesson.get("show_3d", true))
		controls = lesson.get("controls", [])
		follow = lesson.get("follow", {})
		hands_on = bool(follow.get("hands_on", false))
		creep = bool(follow.get("creep", false))
		_pick_beyond()
		_apply_lesson_setup()
	_build()
	_apply_control_mode()
	_show_step()
	_sync()

func _apply_lesson_setup() -> void:
	sim.reset_machine()
	sim.place_targets(float(lesson.get("nerve_deeper_mm", 0.0)))
	var nd: Dictionary = lesson.get("needle", {})
	if nd.has("crossing"):
		_cross_lesson_needle(nd["crossing"])
	elif nd.get("random", false):
		# Re-roll until the tip starts out of view, so there is something to find.
		for i in range(30):
			sim.lose_needle(rng)
			sim.reset_probe()
			if not sim.tip_in_view():
				break
	else:
		sim.reset_needle()
		if nd.has("entry_y_mm"):
			sim.entry.y = float(nd["entry_y_mm"])
		if nd.has("angle_deg"):
			sim.needle_angle = float(nd["angle_deg"])
		if nd.has("yaw_deg"):
			sim.needle_yaw = float(nd["yaw_deg"])
		if nd.has("yaw_either_way_deg"):
			var yr: Array = nd["yaw_either_way_deg"]
			sim.needle_yaw = rng.randf_range(float(yr[0]), float(yr[1])) * _either()
		sim.update_needle_dir()
		sim._straight_path()
		sim.set_length(float(nd.get("length_mm", sim.length)))
	var pd: Dictionary = lesson.get("probe", {})
	sim.pos = Vector2(float(pd.get("x", 0.0)), float(pd.get("y", 0.0)))
	if pd.has("from_tip_mm"):
		sim.pos.y = sim.tip().y + _start_from_tip(pd["from_tip_mm"])
	sim.turn = float(pd.get("turn", 0.0))
	sim.heel = float(pd.get("heel", 0.0))
	sim.rock = float(pd.get("rock", 0.0))
	sim.pressure = float(pd.get("pressure", sim.pressure))
	sim.update_basis()
	_plan_slips()

## Sets up a needle that crosses the beam. Each value is a number, or a pair to pick between at random.
func _cross_lesson_needle(c: Dictionary) -> void:
	sim.cross_needle()
	sim.entry.x = _pick(c.get("entry_x_mm", sim.entry.x))
	sim.needle_angle = _pick(c.get("angle_deg", sim.needle_angle))
	sim.update_needle_dir()
	sim._straight_path()
	# With no depth given, the tip starts in the beam of a probe at its starting position.
	sim.set_length(_pick(c["tip_depth_mm"]) / sim.dir.z if c.has("tip_depth_mm") else -sim.entry.y / sim.dir.y)

func _pick(v) -> float:
	return rng.randf_range(float(v[0]), float(v[1])) if v is Array else float(v)

## Where the probe starts, in mm beyond the tip (minus = short of it, over the shaft). With a "beyond"
## range, one of the needles after the first starts there instead.
func _start_from_tip(d: Dictionary) -> float:
	if d.has("beyond") and step_i == beyond_step:
		return _pick(d["beyond"])
	# Stay over the shaft: a steep needle covers less ground.
	return maxf(_pick(d["short"]), (sim.entry.y - sim.tip().y) * 0.7)

## Machine settings and target depth that a lesson step starts from.
func _apply_set(st: Dictionary) -> void:
	if st.has("depth_step"):
		sim.set_depth_step(int(st["depth_step"]))
	if st.has("gain"):
		sim.set_gain(float(st["gain"]))
	if st.has("frequency"):
		sim.set_frequency(int(st["frequency"]))
	if st.has("midline"):
		sim.midline = bool(st["midline"])
	if st.has("deeper_mm"):
		sim.place_targets(float(st["deeper_mm"]))
	if machine != null:
		machine.refresh()

static func _load_control_mode() -> String:
	if UI.on_phone():
		return "arrows"
	var f := FileAccess.open(CONTROLS_FILE, FileAccess.READ)
	if f != null:
		var m := f.get_as_text().strip_edges()
		if m in ["keys", "arrows"]:
			return m
	return "arrows" if DisplayServer.is_touchscreen_available() else "keys"

func _set_control_mode(m: String) -> void:
	control_mode = m
	var f := FileAccess.open(CONTROLS_FILE, FileAccess.WRITE)
	if f != null:
		f.store_string(m)
	_apply_control_mode()

func _apply_control_mode() -> void:
	var arrows_on := control_mode == "arrows"
	arrows.visible = arrows_on
	arrows.held = ""
	moves_row.visible = arrows_on and _probe_moves().size() > 1
	help_label.visible = not arrows_on
	controls_button.text = "Controls: tap arrows" if arrows_on else "Controls: keyboard"
	arrows.size_for(size.y > size.x)

## Swaps between a needle along the beam and one that crosses it, each at its starting position.
func _toggle_plane() -> void:
	sim.reset_probe()
	if sim.yaw_mid == 0.0:
		sim.cross_needle()
		view3d.preset("crossing")
	else:
		sim.reset_needle()
		view3d.preset("you")
	_reset_counts()

func _toggle_labels() -> void:
	img.show_labels = not img.show_labels
	labels_button.text = "Labels: on" if img.show_labels else "Labels: off"
	img.show_tip = img.show_labels and _tip_may_show()

## Labels box the needle tip, except where finding or following it is the task.
func _tip_may_show() -> bool:
	if not show_3d or not follow.is_empty():
		return false
	for st in _steps():
		if str(st["check"].get("type", "")) == "confirm_tip":
			return false
	return true

func _probe_moves() -> Array:
	var r := []
	for k in ["slide", "turn", "rock", "heel", "press"]:
		if k in allowed:
			r.append(k)
	return r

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
	page = root
	margin.add_child(root)
	row = BoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(row)

	img = USImage.new()
	img.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	img.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left = UI.vbox(8)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.5
	row.add_child(left)
	left.add_child(img)
	img.setup(sim)
	_build_nerve_warning()
	# Machine controls. Lessons on other subjects keep the starting settings and show none.
	if lesson.is_empty() or not controls.is_empty():
		machine = MachinePanel.new()
		left.add_child(machine)
		machine.setup(sim, controls)
		# The last hint was about the old settings.
		if not lesson.is_empty():
			machine.changed.connect(func(): feedback_label.text = "")

	# A big button under the image: Go and Stop for a needle that moves by itself, or hold to advance.
	if not follow.is_empty():
		var needle_row := UI.hbox(8)
		left.add_child(needle_row)
		go_button = _big_button(needle_row)
		if hands_on:
			back_button = _big_button(needle_row)
			back_button.size_flags_horizontal = Control.SIZE_FILL
			back_button.custom_minimum_size.x = 110
			_hold_button(go_button, 1.0)
			_hold_button(back_button, -1.0)
		else:
			# Acts on the press, not the release: a late Stop is a longer blind stretch.
			go_button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
			go_button.pressed.connect(_press_go)
			go_button.button_up.connect(func(): go_held = false)

	right = UI.vbox(8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(right)

	# Top bar: title, control mode, menu.
	var bar := UI.hbox(8)
	right.add_child(bar)
	var title := "Sandbox: find the tip, keep it in view" if lesson.is_empty() else str(lesson.get("title", "Lesson"))
	lesson_title = UI.label(title, 20, UI.TEXT)
	bar.add_child(lesson_title)
	controls_button = UI.button("", 14)
	controls_button.custom_minimum_size = Vector2(0, 36)
	controls_button.focus_mode = Control.FOCUS_NONE
	controls_button.pressed.connect(func(): _set_control_mode("keys" if control_mode == "arrows" else "arrows"))
	bar.add_child(controls_button)
	controls_button.visible = not allowed.is_empty() and not UI.on_phone()
	labels_button = UI.button("Labels: off", 14)
	labels_button.custom_minimum_size = Vector2(0, 36)
	labels_button.focus_mode = Control.FOCUS_NONE
	labels_button.pressed.connect(_toggle_labels)
	bar.add_child(labels_button)
	var menu_b := UI.button("Menu", 14)
	menu_b.custom_minimum_size = Vector2(0, 36)
	menu_b.focus_mode = Control.FOCUS_NONE
	menu_b.pressed.connect(func(): back_requested.emit())
	bar.add_child(menu_b)
	menu_button = menu_b

	# Lesson panel: the current step, feedback and buttons.
	if not lesson.is_empty():
		var lp := UI.panel(Color(0.12, 0.2, 0.28))
		right.add_child(lp)
		var lv := UI.vbox(6)
		lp.add_child(lv)
		prompt_row = UI.hbox(8)
		lv.add_child(prompt_row)
		prompt_label = UI.label("", 16, UI.TEXT)
		prompt_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		prompt_row.add_child(prompt_label)
		var more := UI.button("More", 15)
		more.custom_minimum_size = Vector2(64, 48)
		more.alignment = HORIZONTAL_ALIGNMENT_CENTER
		more.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		more.focus_mode = Control.FOCUS_NONE
		more.pressed.connect(func():
			card_open = true
			_phone_text())
		prompt_row.add_child(more)
		if str(lesson.get("intro", "")) != "":
			intro_label = UI.label(str(lesson["intro"]), 14, UI.MUTED)
			lv.add_child(intro_label)
		step_label = UI.label("", 17, UI.TEXT)
		lv.add_child(step_label)
		feedback_label = UI.label("", 15, UI.WARN)
		lv.add_child(feedback_label)
		var lb := UI.hbox(8)
		lv.add_child(lb)
		confirm_button = UI.button("I can see the tip", 16)
		confirm_button.focus_mode = Control.FOCUS_NONE
		confirm_button.pressed.connect(_on_confirm)
		lb.add_child(confirm_button)
		var restart := UI.button("Restart", 16)
		restart.focus_mode = Control.FOCUS_NONE
		restart.pressed.connect(_restart)
		lb.add_child(restart)
		restart_button = restart
		next_button = UI.button("Next lesson", 16)
		next_button.focus_mode = Control.FOCUS_NONE
		next_button.pressed.connect(func(): next_requested.emit())
		next_button.visible = false
		lb.add_child(next_button)

	# 3D view with the arrows laid over it.
	var guide := UI.vbox(4)
	guide_box = guide
	guide.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(guide)
	moves_row = UI.hbox(6)
	guide.add_child(moves_row)
	moves_row.add_child(UI.label("Arrows for:", 14, UI.MUTED, false))
	var mg := ButtonGroup.new()
	var first := ""
	for k in _probe_moves():
		if first == "":
			first = k
		var mb := UI.button(MOVE_NAMES[k], 14)
		mb.custom_minimum_size = Vector2(0, 34)
		mb.toggle_mode = true
		mb.button_group = mg
		mb.focus_mode = Control.FOCUS_NONE
		mb.button_pressed = k == first
		mb.pressed.connect(func(): arrows.show_group(k))
		moves_row.add_child(mb)
		move_buttons[k] = mb
	stage = Control.new()
	stage.custom_minimum_size = Vector2(300, 220)
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	guide.add_child(stage)
	view3d = View3D.new()
	stage.add_child(view3d)
	view3d.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view3d.setup(sim)
	view3d.show_targets = show_3d
	arrows = ProbeArrows.new()
	arrows.sim = sim
	arrows.view = view3d
	stage.add_child(arrows)
	if sim.yaw_mid != 0.0:
		view3d.preset("crossing")
	arrows.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	arrows.show_group(first)
	arrows.enabled["needle"] = "needle" in allowed and not hands_on
	if not show_3d:
		guide_note = _note("Guide hidden: use the image to find the needle.")
		stage.add_child(guide_note)
	cams = UI.hbox(6)
	guide.add_child(cams)
	cams.add_child(UI.label("View:", 13, UI.MUTED, false))
	for spec in [["Yours", "you"], ["Front", "front"], ["End", "end"], ["Above", "above"]]:
		var b := UI.button(spec[0], 13)
		b.custom_minimum_size = Vector2(0, 32)
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(view3d.preset.bind(spec[1]))
		cams.add_child(b)
	if lesson.is_empty():
		plane_button = UI.button("Needle: in plane", 13)
		plane_button.custom_minimum_size = Vector2(0, 32)
		plane_button.focus_mode = Control.FOCUS_NONE
		plane_button.pressed.connect(_toggle_plane)
		cams.add_child(plane_button)

	# The result of a follow lesson takes the 3D view's place once the needle has arrived.
	if not follow.is_empty():
		track_box = UI.panel()
		track_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
		track_box.visible = false
		right.add_child(track_box)
		var tv := UI.vbox(8)
		track_box.add_child(tv)
		track_label = UI.label("", 17, UI.TEXT)
		tv.add_child(track_label)
		track = CreepTrack.new() if creep else NeedleTrack.new()
		track.custom_minimum_size = Vector2(0, 170)
		track.size_flags_vertical = Control.SIZE_EXPAND_FILL
		tv.add_child(track)
		track.reset(sim)

	hud = UI.panel()
	# The machine lessons ask the learner to judge the image, so nothing else says how it looks.
	hud.visible = controls.is_empty()
	right.add_child(hud)
	var hv := UI.vbox(4)
	hud.add_child(hv)
	tip_label = UI.label("", 18, UI.TEXT)
	hv.add_child(tip_label)
	info_label = UI.label("", 14, UI.TEXT)
	hv.add_child(info_label)
	safety_label = UI.label("", 14, UI.WARN)
	hv.add_child(safety_label)
	probe_label = UI.label("", 13, UI.MUTED)
	hv.add_child(probe_label)
	tip_label.visible = show_3d
	info_label.visible = show_3d

	var keys := "Slide: W/S across, A/D along   Rotate: Q/E   Fan / rock: Up/Down   Heel-toe: Left/Right   Pressure: R/F   Fine: hold Shift\nNeedle: Space advance, B withdraw"
	if lesson.is_empty():
		keys += ", I/K steeper/flatter, J/L aim   N lose the needle   T needle in plane   O out of plane   0 reset probe\nMachine: [ ] depth, - = gain, 1 2 3 frequency, M midline%s   Tab hide 3D view   G gyro" % (", V colour flow" if bool(sim.cfg["doppler"]["show"]) else "")
	elif not controls.is_empty():
		var parts := ["Slide: W/S across, A/D along"] if "slide" in allowed else []
		for spec in [["depth", "Depth: [ ]"], ["gain", "Gain: - ="], ["frequency", "Frequency: 1 2 3"], ["midline", "Midline: M"]]:
			if spec[0] in controls:
				parts.append(spec[1])
		keys = "   ".join(parts) + ("" if "midline" in controls else "   Enter: check my settings")
	elif not follow.is_empty():
		keys = "%s   Slide: W/S across, A/D along%s%s   Fine: hold Shift" % [
			"Hold Space: advance   Hold B: back" if hands_on else "Space: Go / Stop",
			"   Rotate: Q/E" if "turn" in allowed else "", "   Fan / rock: Up/Down" if "rock" in allowed else ""]
	elif lesson.has("slide_mm_s"):
		keys = "Slide: W away from you, S towards you, A/D along   Fine: hold Shift"
		if _many_needles():
			keys += "   Enter: I can see the tip"
	else:
		# Only the movements this lesson allows.
		var ks := []
		for k in LESSON_KEYS:
			if k in allowed:
				ks.append(LESSON_KEYS[k])
		keys = "Hold a key to move.   " + "   ".join(ks) + "   Fine: hold Shift"
		for st in _steps():
			if str(st["check"].get("type", "")) == "confirm_tip":
				keys += "   Enter: I can see the tip"
				break
	keys += "   Esc menu"
	help_label = UI.label(keys, 13, UI.MUTED)
	root.add_child(help_label)
	if not lesson.is_empty():
		_build_card()
	resized.connect(_relayout)
	_relayout()

func _note(text: String) -> Control:
	var l := UI.label(text, 13, UI.MUTED)
	l.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	l.offset_bottom = 40
	l.offset_left = 8
	l.offset_top = 4
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

## The full instructions, over the lower part of a phone's screen. Nothing underneath moves when they go.
func _build_card() -> void:
	card = UI.panel(Color(0.12, 0.2, 0.28))
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(card)
	card.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	card.offset_left = 10
	card.offset_right = -10
	card.offset_bottom = -10
	card.offset_top = -10
	var v := UI.vbox(12)
	card.add_child(v)
	card_intro = UI.label(str(lesson.get("intro", "")), 16, UI.MUTED)
	card_intro.visible = card_intro.text != ""
	v.add_child(card_intro)
	card_step = UI.label("", 18, UI.TEXT)
	v.add_child(card_step)
	var h := UI.hbox(12)
	v.add_child(h)
	var hide_b := UI.button("Hide instructions", 18)
	hide_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.42, 0.62)
	sb.set_corner_radius_all(8)
	for st in ["normal", "hover", "pressed"]:
		hide_b.add_theme_stylebox_override(st, sb)
	hide_b.pressed.connect(func():
		card_open = false
		_phone_text())
	card_restart = UI.button("Restart", 16)
	card_restart.custom_minimum_size.x = 96
	card_restart.pressed.connect(func():
		card_open = false
		_restart()
		_phone_text())
	for b in [hide_b, card_restart]:
		b.custom_minimum_size.y = 54
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.focus_mode = Control.FOCUS_NONE
		h.add_child(b)

## Shows the short prompt on a phone, and everything on a computer. Runs last, so it has the final say.
func _phone_text() -> void:
	if prompt_row == null:
		return
	var phone := size.y > size.x and not done
	prompt_row.visible = phone
	card.visible = phone and card_open
	# Long instructions reach up over the short prompt: leave it blank rather than cut in half.
	var covered: bool = card.visible and card.get_global_rect().intersects(prompt_row.get_global_rect())
	prompt_row.modulate.a = 0.0 if covered else 1.0
	if not phone:
		if done and size.y > size.x:
			step_label.visible = true
			restart_button.visible = true
		return
	var steps := _steps()
	var st: Dictionary = steps[step_i]
	card_step.text = step_label.text
	var hint := feedback_label.text
	# While following a needle, the live hint is the prompt.
	var live := hint != "" and not follow.is_empty()
	prompt_label.text = hint if live else ("%s %d of %d: " % [lesson.get("step_word", "Step"), step_i + 1, steps.size()] if steps.size() > 1 else "") + str(st.get("short", st["text"]))
	prompt_label.add_theme_color_override("font_color", feedback_label.get_theme_color("font_color") if live else UI.TEXT)
	feedback_label.visible = hint != "" and not live
	feedback_label.custom_minimum_size.y = 0
	if intro_label != null:
		intro_label.visible = false
	step_label.visible = false
	restart_button.visible = false

## Portrait screens (phones) stack the image above the 3D view and panel.
func _relayout() -> void:
	if row == null:
		return
	var portrait := size.y > size.x
	row.vertical = portrait
	right.custom_minimum_size = Vector2(0, 0) if portrait else Vector2(470, 0)
	if prompt_row != null:
		step_label.visible = true
		feedback_label.visible = true
		restart_button.visible = true
		for b in [confirm_button, restart_button, next_button]:
			b.custom_minimum_size = Vector2(100, 54) if portrait else Vector2(0, 44)
			b.alignment = HORIZONTAL_ALIGNMENT_CENTER if portrait else HORIZONTAL_ALIGNMENT_LEFT
		confirm_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL if portrait else Control.SIZE_FILL
	if machine != null and not lesson.is_empty():
		machine.size_for(portrait)
	for b in [labels_button, menu_button]:
		b.custom_minimum_size = Vector2(64 if portrait else 0, 46 if portrait else 36)
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER if portrait else HORIZONTAL_ALIGNMENT_LEFT
	for b in move_buttons.values():
		b.custom_minimum_size.y = 50 if portrait else 34
		b.add_theme_font_size_override("font_size", 16 if portrait else 14)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL if portrait else Control.SIZE_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER if portrait else HORIZONTAL_ALIGNMENT_LEFT
	moves_row.get_child(0).visible = not portrait
	left.size_flags_stretch_ratio = 0.9 if portrait else 1.5
	# On a phone the image matters most: keep it big and drop the probe numbers.
	img.custom_minimum_size = Vector2(0, 330) if portrait else Vector2(0, 0)
	if probe_label != null:
		probe_label.visible = not portrait
	# Nothing moves in the settings lessons, so on a phone the 3D view gives way to the controls.
	if not controls.is_empty():
		guide_box.visible = not (portrait and allowed.is_empty())
		cams.visible = not portrait
		if portrait and not allowed.is_empty():
			img.custom_minimum_size = Vector2(0, 250)
			stage.custom_minimum_size = Vector2(300, 170)
	if not follow.is_empty():
		probe_label.visible = false
		cams.visible = not portrait
		labels_button.visible = not portrait
		feedback_label.custom_minimum_size = Vector2(0, 46 if show_3d else 23)
		stage.custom_minimum_size = Vector2(300, 200)
		if portrait:
			lesson_title.add_theme_font_size_override("font_size", 17)
			track_label.add_theme_font_size_override("font_size", 15)
			img.custom_minimum_size = Vector2(0, 250)
			stage.custom_minimum_size = Vector2(300, 150)
		_show_follow()
	# Lessons with a needle that crosses the beam: leave out what the task does not need, so it all fits.
	if not lesson.is_empty() and follow.is_empty() and sim.yaw_mid != 0.0:
		probe_label.visible = false
		cams.visible = not portrait
		labels_button.visible = not portrait
		feedback_label.custom_minimum_size = Vector2(0, 44)
		stage.custom_minimum_size = Vector2(300, 200)
		if portrait:
			lesson_title.add_theme_font_size_override("font_size", 17)
			step_label.add_theme_font_size_override("font_size", 15)
			feedback_label.add_theme_font_size_override("font_size", 14)
			img.custom_minimum_size = Vector2(0, 250)
			stage.custom_minimum_size = Vector2(300, 140)
		_show_crossing()
	# Beside the probe, not behind it.
	if guide_note != null:
		guide_note.anchor_right = 0.4 if portrait else 1.0
		# On a phone the needle's arrows need that corner, and the lesson text says it already.
		if arrows != null and arrows.enabled["needle"]:
			guide_note.visible = not portrait
	if _plain():
		_show_plain()
	if arrows != null:
		arrows.size_for(portrait)
	if view3d != null and portrait:
		view3d.dist = 115.0
		view3d._update_camera()

## The free sandbox, and lessons with no layout of their own above.
func _plain() -> bool:
	return controls.is_empty() and follow.is_empty() and (lesson.is_empty() or sim.yaw_mid == 0.0)

## On a phone, leave out what the task does not need, so that the arrows stay on the screen.
func _show_plain() -> void:
	var portrait := size.y > size.x
	cams.visible = not portrait
	info_label.visible = show_3d and not portrait
	lesson_title.add_theme_font_size_override("font_size", 17 if portrait else 20)
	if portrait:
		stage.custom_minimum_size = Vector2(300, 190)
		if lesson.is_empty():
			lesson_title.text = "Free sandbox"
	if intro_label != null:
		intro_label.visible = not portrait or (step_i == 0 and not done)

## Phones differ in height, and browsers take some of it. Where the page is too tall, the image gives
## way first, then the 3D view, so that nothing falls off the bottom.
func _keep_on_screen() -> void:
	if size.y <= size.x:
		return
	var over: float = page.get_combined_minimum_size().y + 20.0 - size.y
	if over <= 0.5:
		return
	var h: float = img.custom_minimum_size.y
	if h > 210.0:
		img.custom_minimum_size.y = maxf(210.0, h - over)
	elif done and track != null:
		track.custom_minimum_size.y = maxf(90.0, track.custom_minimum_size.y - over)
	elif stage.custom_minimum_size.y > 140.0:
		stage.custom_minimum_size.y = maxf(140.0, stage.custom_minimum_size.y - over)

# ---------------------------------------------------------------- lesson steps

func _steps() -> Array:
	return lesson.get("steps", [])

func _show_step() -> void:
	if lesson.is_empty():
		return
	var steps := _steps()
	if not follow.is_empty():
		_show_follow()
	if sim.yaw_mid != 0.0 and follow.is_empty():
		_show_crossing()
	if _plain():
		_show_plain()
	if done:
		step_label.text = "Done. " + str(lesson.get("done_text", _summary()))
		if _many_needles():
			step_label.text += " Wrong calls: %d." % wrong_calls
		step_label.add_theme_color_override("font_color", UI.GOOD)
		confirm_button.visible = false
		next_button.visible = has_next
		return
	var st: Dictionary = steps[step_i]
	var n := steps.size()
	step_label.text = ("%s %d of %d: " % [lesson.get("step_word", "Step"), step_i + 1, n] if n > 1 else "") + str(st["text"])
	step_label.add_theme_color_override("font_color", UI.TEXT)
	var kind := str(st["check"].get("type", ""))
	confirm_button.visible = kind in ["confirm_tip", "confirm_settings"]
	confirm_button.text = "This looks right" if kind == "confirm_settings" else ("Next needle" if revealed else "I can see the tip")
	_apply_set(st.get("set", {}))

func _feedback(text: String, col: Color = UI.WARN) -> void:
	feedback_label.text = text
	feedback_label.add_theme_color_override("font_color", col)

## What is still wrong with the machine settings, as a hint for the learner. Empty when all is well.
func _settings_problem(c: Dictionary) -> String:
	for sub in c["checks"]:
		match str(sub["type"]):
			"nerve_depth":
				var y: float = sim.to_image(sim.nerve_c).y
				var r: float = sim.nerve_scale().y * sim.nerve_r * sim.compression()
				if (y + r) / sim.depth > float(sub["max_bottom"]):
					return str(sub["too_shallow"])
				if y / sim.depth < float(sub["min_centre"]):
					return str(sub["too_deep"])
			"gain":
				if sim.gain < float(sub["min"]):
					return str(sub["low"])
				if sim.gain > float(sub["max"]):
					return str(sub["high"])
			"frequency":
				if sim.freq_i != int(sub["is"]):
					return str(sub["hints"][sim.freq_i])
	return ""

func _summary() -> String:
	var parts := ["Probe movement: slide %.0f mm, angles %.0f°, pressure %d%%." % [slide_used, angle_used, int(round(pressure_used * 100.0))]]
	if "needle" in allowed:
		parts.append("Advanced with the tip not in view: %.1f mm. Times it reached the nerve: %d. Vessel entries: %d." % [blind_mm, nerve_entries, vessel_entries])
	if wrong_calls > 0:
		parts.append("'I can see the tip' pressed when it wasn't: %d." % wrong_calls)
	return " ".join(parts)

func _check(c: Dictionary) -> bool:
	var tiv: bool = sim.tip_in_view()
	var shaft: float = sim.shaft_visible()
	match str(c.get("type", "")):
		"tip_in_view":
			return tiv
		"tip_lost":
			return not tiv and shaft < 0.05
		"tip_gone":
			return not tiv
		"beyond_tip":
			return not tiv and not sim.tip_past_beam()
		"shaft_partial":
			return not tiv and shaft >= 0.05 and shaft <= 0.7
		"shaft":
			return shaft >= float(c.get("min", 0.0)) and shaft <= float(c.get("max", 1.0))
		"pose":
			var v := 0.0
			match str(c["key"]):
				"x": v = sim.pos.x
				"y": v = sim.pos.y
				"turn": v = sim.turn
				"heel": v = sim.heel
				"rock": v = sim.rock
				"pressure": v = sim.pressure
			if c.has("min") and v < float(c["min"]):
				return false
			if c.has("max") and v > float(c["max"]):
				return false
			if c.has("abs_min") and absf(v) < float(c["abs_min"]):
				return false
			if c.has("abs_max") and absf(v) > float(c["abs_max"]):
				return false
			return true
		"labels":
			return img.show_labels
		"midline":
			return sim.midline
		"nerve_on_line":
			return absf(sim.to_image(sim.nerve_c).x) <= float(c["max_mm"])
		"confirm_settings":
			return _settings_problem(c) == ""
		"vein_collapsed":
			return sim.vein_open() <= float(c.get("max", 0.25))
		"vein_open":
			return sim.vein_open() >= float(c.get("min", 0.85))
		"reach_nerve":
			var d: float = sim.tip_to_nerve()
			return tiv and not sim.at_nerve and d <= float(sim.cfg["nerve"]["near_mm"])
		"follow":
			return arrived
		"all":
			for sub in c.get("checks", []):
				if not _check(sub):
					return false
			return true
	return false

func _step_tick(dt: float) -> void:
	if lesson.is_empty() or done:
		return
	var st: Dictionary = _steps()[step_i]
	var c: Dictionary = st["check"]
	if str(c.get("type", "")) in ["confirm_tip", "confirm_settings"]:
		return
	if _check(c):
		hold_t += dt
		if hold_t >= 0.4:
			_advance_step()
			return
	else:
		hold_t = 0.0
	if st.has("off_needle"):
		# The mark also vanishes at the other end, where the needle has not yet gone in.
		_feedback(str(st["off_needle"]) if sim.pos.y < sim.entry.y - 0.7 else "")
	for sub in c.get("checks", []):
		if str(sub.get("type", "")) == "nerve_on_line":
			_feedback(_line_hint(float(sub["max_mm"])))
	if creep:
		var was := feedback_label.text
		_creep_hint()
		if feedback_label.text != was:
			_show_follow()
	elif str(c.get("type", "")) == "follow":
		_feedback(_follow_hint(), UI.GOOD if sim.tip_in_view() and not hands_on else UI.WARN)
	elif str(c.get("type", "")) == "reach_nerve":
		feedback_label.add_theme_color_override("font_color", UI.WARN)
		if sim.tip_in_vessel() != "":
			feedback_label.text = "The tip is in the %s. Withdraw." % sim.tip_in_vessel()
		elif sim.at_nerve:
			feedback_label.text = AT_NERVE
		elif _past_nerve():
			feedback_label.text = "The tip has gone past the nerve. Withdraw."
		elif not sim.tip_in_view():
			feedback_label.text = "Tip not in view: stop advancing and find it with the probe."
		else:
			feedback_label.text = ""

# ---------------------------------------------------------------- a needle that moves by itself

func _big_button(parent: Control) -> Button:
	var b := UI.button("", 20)
	b.custom_minimum_size = Vector2(0, 58)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.focus_mode = Control.FOCUS_NONE
	parent.add_child(b)
	return b

## Moves the needle for as long as the mouse or a finger holds the button.
func _hold_button(b: Button, way: float) -> void:
	b.button_down.connect(func():
		needle_holds[b] = way
		card_open = false)
	b.button_up.connect(func(): needle_holds.erase(b))

func _held_needle() -> float:
	var v := 0.0
	for h in needle_holds.values():
		v += h
	return v

## A touch reaches a button that acts on the press twice, once as a finger and once as a mouse, so one
## tap would start the needle and stop it again. The second of the pair is ignored.
func _press_go() -> void:
	var now := Time.get_ticks_msec()
	if go_held and now - go_pressed_at < 120:
		return
	go_held = true
	go_pressed_at = now
	_toggle_running()

func _toggle_running() -> void:
	if hands_on or done or arrived:
		return
	running = not running
	card_open = false
	_show_follow()

func _show_follow() -> void:
	if hands_on:
		go_button.text = "Hold to advance"
		back_button.text = "Back"
		back_button.disabled = arrived
		back_button.visible = not done
		_colour_button(back_button, UI.MUTED.darkened(0.3))
	else:
		go_button.text = "Stop" if running else ("Go" if track.travel > 0.0 else "Go: start the needle")
	go_button.disabled = arrived
	go_button.visible = not done
	_colour_button(go_button, UI.BAD if running else UI.GOOD)
	guide_box.visible = not done
	# A phone has room for one message at a time: the task first, then the hints, then the result.
	var portrait := size.y > size.x
	var started: bool = track.travel > 0.0 or running
	# With the image alone to go by, nothing else may say where the tip is.
	hud.visible = not done and not portrait and show_3d
	if creep:
		info_label.visible = false  # the prompts say how far is left
		if portrait:
			# Short phones: nothing may push the arrows off the bottom, so a prompt takes the task's place.
			step_label.add_theme_font_size_override("font_size", 15)
			track.custom_minimum_size.y = 130.0
	intro_label.visible = not (portrait and started)
	step_label.visible = done or not show_3d or not (portrait and started)
	feedback_label.visible = not done and (started or not portrait)
	restart_button.visible = started or not portrait
	if creep and portrait and not show_3d and not done:
		feedback_label.visible = started and feedback_label.text != ""
		step_label.visible = not feedback_label.visible
		restart_button.visible = started and size.y >= 760.0
	track_box.visible = done
	if done:
		var limit := float(follow["advice_mm"])
		track_label.text = track.summary()
		if track.longest > limit:
			track_label.text += " Aim for no stretch over %.0f mm." % limit
		if track.last != NeedleTrack.TIP and not hands_on:
			track_label.text += " The needle ended just above the nerve with its tip out of view."
		if hands_on:
			track_label.text += " Times it reached the nerve: %d. Vessel entries: %d." % [nerve_entries, vessel_entries]

func _colour_button(b: Button, bg: Color) -> void:
	for st in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg.darkened({"normal": 0.35, "hover": 0.25, "pressed": 0.5}[st])
		sb.set_corner_radius_all(8)
		b.add_theme_stylebox_override(st, sb)

## Moves the needle on for dt seconds. It halts by itself just short of the nerve.
func _follow_tick(dt: float) -> void:
	if not running or arrived:
		return
	sim.set_length(sim.length + float(follow["needle_mm_s"]) * dt)
	if sim.tip_to_nerve() <= float(follow["stop_short_mm"]):
		arrived = true
		running = false
		_show_follow()

## When the learner advances the needle, the lesson ends once they have stopped beside the nerve with
## the tip in view. Passing by does not count.
func _hands_tick(dt: float, moved: bool) -> void:
	if arrived:
		return
	var d: float = sim.tip_to_nerve()
	var beside: bool = not sim.at_nerve and d <= _near_mm() and sim.tip_in_view()
	still_t = still_t + dt if beside and not moved else 0.0
	var pose := Vector3(sim.pos.x, sim.pos.y, sim.rock)
	idle_t = 0.0 if moved or not pose.is_equal_approx(idle_pose) else idle_t + dt
	idle_pose = pose
	if still_t >= 0.6:
		arrived = true
		_show_follow()

func _either() -> float:
	return 1.0 if rng.randf() < 0.5 else -1.0

## Works out when this attempt's slips come. A lesson can use all of its slips or a few at random.
func _plan_slips() -> void:
	slip = {}
	slips = []
	for sl in follow.get("slips", []):
		var at: Array = sl["at_mm"]
		var one: Dictionary = sl.duplicate()
		one["at"] = rng.randf_range(float(at[0]), float(at[1]))
		slips.append(one)
	while slips.size() > int(follow.get("slips_used", slips.size())):
		slips.remove_at(rng.randi_range(0, slips.size() - 1))

## The probe hand slips: a small slide or fan that nobody asked for, eased over slip_s seconds.
func _slip_tick(dt: float) -> void:
	if slip.is_empty():
		for sl in slips:
			if sim.length >= float(sl["at"]):
				slip = sl
				slips.erase(sl)
				slip["t"] = 0.0
				slip["way"] = _slip_way(slip)
				break
	if slip.is_empty():
		return
	var t0: float = slip["t"]
	var t1 := minf(1.0, t0 + dt / float(follow["slip_s"]))
	slip["t"] = t1
	_slip_probe(slip, slip["way"] * (smoothstep(0.0, 1.0, t1) - smoothstep(0.0, 1.0, t0)))
	if t1 >= 1.0:
		slip = {}

func _slip_probe(sl: Dictionary, share: float) -> void:
	sim.pos += sim.across_h() * float(sl.get("slide_mm", 0.0)) * share
	sim.rock += float(sl.get("fan_deg", 0.0)) * share
	sim.update_basis()

## Slips go whichever way takes the beam further from the tip, or either way when it makes no odds.
func _slip_way(sl: Dictionary) -> float:
	var off := []
	for way in [1.0, -1.0]:
		_slip_probe(sl, way)
		off.append(absf(sim.to_image(sim.tip()).z))
		_slip_probe(sl, -way)
	if absf(off[0] - off[1]) < 0.2:
		return _either()
	return 1.0 if off[0] > off[1] else -1.0

## What to do next, from the lesson's own wording.
func _follow_hint() -> String:
	if arrived:
		return ""
	if hands_on:
		if sim.tip_in_vessel() != "":
			return "The tip is in the %s. Go back a little." % sim.tip_in_vessel()
		if sim.at_nerve:
			return AT_NERVE
		return "The tip has gone past the nerve. Go back." if _past_nerve() else ""
	if not follow.has("hints"):
		return ""
	var h: Dictionary = follow["hints"]
	if not sim.tip_in_view():
		return str(h["lost_moving"] if running else h["lost_stopped"])
	if running or track.travel <= 0.0:
		return "Tip in view." if running else ""
	if h.has("found_across") and _across_deg() > 2.0:
		return str(h["found_across"])
	return str(h["found"])

## What to do next when advancing in small steps. With the 3D view on, every part of the cycle is
## prompted. With the image alone, the learner is told only what they could not work out.
func _creep_hint() -> void:
	if arrived:
		_feedback("")
		return
	var d: float = sim.tip_to_nerve()
	if sim.tip_in_vessel() != "":
		_feedback("The tip is in the %s. Go back a little." % sim.tip_in_vessel())
	elif sim.at_nerve:
		_feedback(AT_NERVE, UI.BAD)
	elif not show_3d:
		_feedback("Not finished yet. Is that mark the tip? Slide away from you to check." if idle_t > 2.0 and _shaft_by_nerve() else "")
	elif sim.tip_in_view():
		var near := _near_mm()
		if d <= near:
			_feedback("The tip is just above the nerve. Stop here.", UI.GOOD)
		elif idle_t <= 0.0 and advancing:
			_feedback("The mark is back: that is the tip. Stop.", UI.GOOD)
		else:
			_feedback("That is the tip, with %d mm still to go. Slide the probe about 1 mm away from you." % ceili(d - near), UI.GOOD)
	elif sim.tip_past_beam():
		_feedback("Stop: the tip has gone past the beam, so this mark is shaft. Slide away from you until you reach the tip.")
	else:
		var gap := absf(sim.to_image(sim.tip()).z)
		if gap > float(follow["too_far_mm"]):
			_feedback("The beam is %.0f mm ahead of the tip, which is a long way to advance unseen. Slide back a little." % gap)
		else:
			_feedback("The beam is just ahead of the tip. Advance slowly until the mark appears.", UI.GOOD)

## How close to the nerve (mm) is close enough to stop.
func _near_mm() -> float:
	return float(follow.get("near_mm", sim.cfg["nerve"]["near_mm"]))

## True for an in-plane needle whose tip is beyond the nerve.
func _past_nerve() -> bool:
	return sim.tip_to_nerve() > float(sim.cfg["nerve"]["near_mm"]) and sim.tip().x > sim.nerve_c.x

## The warning over the image. A real needle would not stop by itself, and the learner has to know that.
func _build_nerve_warning() -> void:
	nerve_warning = UI.panel(Color(0.55, 0.1, 0.1, 0.95))
	nerve_warning.mouse_filter = Control.MOUSE_FILTER_IGNORE
	img.add_child(nerve_warning)
	nerve_warning.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	nerve_warning.visible = false
	var l := UI.label("STOP. The needle has reached the nerve: withdraw. A real needle would not stop by itself, and going in can damage the nerve.", 15)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nerve_warning.add_child(l)

## True when the mark beside the nerve is shaft, with the tip already deeper.
func _shaft_by_nerve() -> bool:
	if not sim.tip_past_beam():
		return false
	var p: Vector3 = sim.point_at(sim.length - sim.to_image(sim.tip()).z / sim.dir.dot(sim.n))
	var d := Vector2(p.x - sim.nerve_c.x, p.z - sim.nerve_c.z).length() - sim.nerve_r
	return d <= _near_mm()

## Angle (deg) between the needle and the plane of the beam: 0 when the probe is lined up with it.
func _across_deg() -> float:
	return rad_to_deg(asin(clampf(absf(sim.dir.dot(sim.n)), 0.0, 1.0)))

## How far the nerve still is from the midline, so the learner knows the step is not finished.
func _line_hint(max_mm: float) -> String:
	if not sim.midline:
		return "The line is switched off. Press Midline to turn it back on."
	var x: float = sim.to_image(sim.nerve_c).x
	if absf(x) <= max_mm:
		return "That's it. Hold it there."
	return "Not there yet: the nerve is %d mm to the %s of the line." % [ceili(absf(x)), "right" if x > 0.0 else "left"]

func _advance_step() -> void:
	hold_t = 0.0
	_feedback(str(_steps()[step_i].get("why", "")), UI.GOOD)
	step_i += 1
	if step_i >= _steps().size():
		done = true
		_log_use(true)
		mark_done(str(lesson.get("id", "")))
	_show_step()

func _on_confirm() -> void:
	if done:
		return
	var c: Dictionary = _steps()[step_i]["check"]
	if str(c["type"]) == "confirm_settings":
		var problem := _settings_problem(c)
		if problem == "":
			_advance_step()
		else:
			_feedback(problem)
		return
	if _many_needles():
		_confirm_crossing()
	elif sim.tip_in_view():
		feedback_label.text = ""
		_advance_step()
	else:
		wrong_calls += 1
		_feedback("Not yet: that isn't the tip. It may be the shaft crossing the beam. Keep looking.")

## A phone has no room for everything at once: the introduction goes once the lesson is under way, and
## the needle's numbers are left out.
func _show_crossing() -> void:
	var portrait := size.y > size.x
	intro_label.visible = not portrait or (step_i == 0 and wrong_calls == 0 and not revealed and not done)
	hud.visible = not portrait and (show_3d or revealed)
	feedback_label.visible = not done or feedback_label.text != ""

func _many_needles() -> bool:
	return lesson.has("reveal")

## Which of the later needles the probe starts beyond, so that "slide away" is not always the answer.
func _pick_beyond() -> void:
	beyond_step = rng.randi_range(1, maxi(1, _steps().size() - 1))

## "I can see the tip" for needles that cross the beam, or "Next needle" once one has been found.
func _confirm_crossing() -> void:
	var words: Dictionary = lesson["reveal"]
	if revealed:
		# Ignore the second half of a double click, which would skip the reveal.
		if reveal_t < 0.5:
			return
		_set_revealed(false)
		_advance_step()
		_apply_lesson_setup()
		_feedback("")
	elif sim.tip_in_view():
		_set_revealed(true)
		if step_i == _steps().size() - 1:
			_advance_step()
		else:
			_show_step()
		_feedback(str(words["right"]), UI.GOOD)
	else:
		wrong_calls += 1
		var on_shaft: bool = sim.shaft_visible() > 0.0
		_feedback(str(words["shaft"] if on_shaft else words["nothing"]))
		_show_crossing()

func _set_revealed(on: bool) -> void:
	revealed = on
	reveal_t = 0.0
	view3d.show_targets = on
	guide_note.visible = not on
	tip_label.visible = on
	info_label.visible = on

func _restart() -> void:
	# Starting again after finishing is a new go. Before that it is still the same one.
	if done:
		log_opening()
	step_i = 0
	if _many_needles():
		_set_revealed(false)
		_pick_beyond()
	sim.reset_probe()
	_apply_lesson_setup()
	running = false
	arrived = false
	still_t = 0.0
	idle_t = 0.0
	needle_holds.clear()
	if track != null:
		track.reset(sim)
	_reset_counts()
	done = false
	wrong_calls = 0
	feedback_label.text = ""
	next_button.visible = false
	_show_step()

func log_opening() -> void:
	UI.log_open("sandbox" if lesson.is_empty() else "lesson", str(lesson.get("id", "sandbox")), str(lesson.get("title", "Free sandbox")))

## Adds this attempt to the anonymous log.
func _log_use(completed: bool) -> void:
	var u := {"type": "sandbox" if lesson.is_empty() else "lesson", "id": str(lesson.get("id", "sandbox")),
		"title": str(lesson.get("title", "Free sandbox")), "completed": completed, "controls": control_mode,
		"slide_mm": snappedf(slide_used, 0.1), "angle_deg": roundi(angle_used), "wrong_calls": wrong_calls,
		"blind_mm": snappedf(blind_mm, 0.1), "nerve_entries": nerve_entries, "vessel_entries": vessel_entries}
	if not lesson.is_empty():
		u["steps_done"] = step_i
		u["steps"] = _steps().size()
	if track != null:
		u["longest_blind_mm"] = snappedf(track.longest, 0.1)
	UI.log_use(u)

func log_leaving() -> void:
	if not done:
		_log_use(false)

## Ticks a lesson off in the menu.
static func mark_done(id: String) -> void:
	var prog := {}
	var f := FileAccess.open(PROGRESS_FILE, FileAccess.READ)
	if f != null:
		var p = JSON.parse_string(f.get_as_text())
		if p is Dictionary:
			prog = p
	prog[id] = true
	f = FileAccess.open(PROGRESS_FILE, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(prog))

# ---------------------------------------------------------------- input

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		get_viewport().set_input_as_handled()
		var free := lesson.is_empty()
		match event.physical_keycode:
			KEY_ESCAPE:
				back_requested.emit()
			KEY_ENTER, KEY_KP_ENTER:
				if confirm_button != null and confirm_button.visible:
					_on_confirm()
			KEY_SPACE:
				if not follow.is_empty():
					_toggle_running()
			KEY_N:
				if free:
					new_lost_needle()
			KEY_O:
				if free:
					_toggle_plane()
			KEY_T:
				if free:
					sim.reset_needle()
					_reset_counts()
			KEY_0, KEY_HOME, KEY_KP_0:
				if free:
					sim.reset_probe()
			KEY_TAB:
				if free:
					guide_box.visible = not guide_box.visible
					tip_label.visible = guide_box.visible
			KEY_BRACKETLEFT:
				if _has_control("depth"):
					machine.change_depth(-1)
			KEY_BRACKETRIGHT:
				if _has_control("depth"):
					machine.change_depth(1)
			KEY_MINUS, KEY_KP_SUBTRACT:
				if _has_control("gain"):
					machine.change_gain(-1)
			KEY_EQUAL, KEY_KP_ADD:
				if _has_control("gain"):
					machine.change_gain(1)
			KEY_1, KEY_2, KEY_3:
				if _has_control("frequency"):
					machine.change_frequency(event.physical_keycode - KEY_1)
			KEY_V:
				if _has_control("colour") and bool(sim.cfg["doppler"]["show"]):
					machine.toggle_colour()
			KEY_M:
				if _has_control("midline"):
					machine.toggle_midline()
			KEY_G:
				_toggle_gyro()
			KEY_C:
				sim.heel = 0.0
				sim.rock = 0.0
				sim.turn = 0.0
	elif event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_A:
				if not follow.is_empty() and not hands_on:
					_toggle_running()
			JOY_BUTTON_Y:
				if lesson.is_empty():
					new_lost_needle()
			JOY_BUTTON_START:
				if lesson.is_empty():
					sim.reset_probe()
			JOY_BUTTON_BACK:
				back_requested.emit()

func _has_control(c: String) -> bool:
	return machine != null and (controls.is_empty() or c in controls)

func new_lost_needle() -> void:
	sim.lose_needle(rng)
	_reset_counts()

func _reset_counts() -> void:
	slide_used = 0.0
	angle_used = 0.0
	pressure_used = 0.0
	blind_mm = 0.0
	nerve_entries = 0
	was_in_nerve = false
	vessel_entries = 0
	was_in_vessel = ""

func _toggle_gyro() -> void:
	if gyro_on:
		gyro_on = false
		if gyro_device >= 0:
			Input.set_joy_motion_sensors_enabled(gyro_device, false)
		gyro_device = -1
		return
	for d in Input.get_connected_joypads():
		if Input.has_joy_motion_sensors(d):
			gyro_device = d
			Input.set_joy_motion_sensors_enabled(d, true)
			gyro_on = true
			return

static func _k(code: Key) -> float:
	return 1.0 if Input.is_physical_key_pressed(code) else 0.0

static func _dead(v: float) -> float:
	return 0.0 if absf(v) < 0.15 else v

func _ok(move: String) -> float:
	return 1.0 if move in allowed else 0.0

func _process(dt: float) -> void:
	if sim == null:
		return
	sim.time += dt
	reveal_t += dt
	var pc: Dictionary = sim.cfg["probe"]
	var nc: Dictionary = sim.cfg["needle"]
	var lim: Dictionary = pc["limits"]
	var fine := Input.is_key_pressed(KEY_SHIFT) or Input.is_joy_button_pressed(0, JOY_BUTTON_X)
	var f: float = float(pc["fine_factor"]) if fine else 1.0
	var slide_v: float = float(follow.get("slide_mm_s", lesson.get("slide_mm_s", pc["slide_speed_mm_s"]))) * f * dt
	var ang_v: float = float(follow.get("angle_deg_s", pc["angle_speed_deg_s"])) * f * dt

	var along := _k(KEY_D) - _k(KEY_A) + _dead(Input.get_joy_axis(0, JOY_AXIS_LEFT_X))
	var across := _k(KEY_W) - _k(KEY_S) - _dead(Input.get_joy_axis(0, JOY_AXIS_LEFT_Y))
	var d_turn := _k(KEY_E) - _k(KEY_Q)
	if Input.is_joy_button_pressed(0, JOY_BUTTON_RIGHT_SHOULDER):
		d_turn += 1.0
	if Input.is_joy_button_pressed(0, JOY_BUTTON_LEFT_SHOULDER):
		d_turn -= 1.0
	var d_rock := _k(KEY_UP) - _k(KEY_DOWN) - _dead(Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
	var d_heel := _k(KEY_RIGHT) - _k(KEY_LEFT) + _dead(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X))
	var d_press := _k(KEY_R) - _k(KEY_F) + Input.get_joy_axis(0, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(0, JOY_AXIS_TRIGGER_LEFT)

	# Press-and-hold arrows round the probe.
	var ha: Array = arrows.held_input()
	along = (along + ha[0]) * _ok("slide")
	across = (across + ha[1]) * _ok("slide")
	d_turn = (d_turn + ha[2]) * _ok("turn")
	d_rock = (d_rock + ha[3]) * _ok("rock")
	d_heel = (d_heel + ha[4]) * _ok("heel")
	d_press = (d_press + ha[5]) * _ok("press")

	if not follow.is_empty() and not done:
		_slip_tick(dt)
	var old_pos: Vector2 = sim.pos
	var move: Vector2 = sim.along_h() * along + sim.across_h() * across
	sim.pos += move * slide_v
	var sl := float(lim["slide_mm"])
	sim.pos = sim.pos.clamp(Vector2(-sl, -sl), Vector2(sl, sl))
	slide_used += (sim.pos - old_pos).length()
	# Real speckle does not just slide sideways: the scatterers producing each echo change, so the
	# grain shimmers as it does when sliding across. Fascia, nerve and vessels still track rigidly.
	sim.speckle_shift += absf((sim.pos - old_pos).dot(sim.along_h())) * float(pc.get("along_speckle_change", 0.6))

	var old_angles := Vector3(sim.turn, sim.heel, sim.rock)
	sim.turn += d_turn * ang_v
	sim.heel += d_heel * ang_v
	sim.rock += d_rock * ang_v
	if gyro_on and gyro_device >= 0:
		_apply_gyro(dt)
	sim.turn = clampf(sim.turn, -float(lim["turn_deg"]), float(lim["turn_deg"]))
	sim.heel = clampf(sim.heel, -float(lim["heel_deg"]), float(lim["heel_deg"]))
	sim.rock = clampf(sim.rock, -float(lim["rock_deg"]), float(lim["rock_deg"]))
	var na := Vector3(sim.turn, sim.heel, sim.rock) - old_angles
	angle_used += absf(na.x) + absf(na.y) + absf(na.z)

	var old_p: float = sim.pressure
	sim.pressure = clampf(sim.pressure + d_press * float(pc["pressure_speed_per_s"]) * f * dt, 0.0, 1.0)
	pressure_used += absf(sim.pressure - old_p)
	sim.update_basis()

	# Needle.
	var adv := _k(KEY_SPACE) - _k(KEY_B)
	if Input.is_joy_button_pressed(0, JOY_BUTTON_A):
		adv += 1.0
	if Input.is_joy_button_pressed(0, JOY_BUTTON_B):
		adv -= 1.0
	adv = (adv + ha[6] + _held_needle()) * _ok("needle")
	if hands_on:
		adv = 0.0 if arrived else clampf(adv, -1.0, 1.0)
	if lesson.is_empty():
		var steer_v: float = float(nc["steer_speed_deg_s"]) * f * dt
		var d_ang := _k(KEY_I) - _k(KEY_K)
		var d_yaw := _k(KEY_L) - _k(KEY_J)
		if Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_UP):
			d_ang += 1.0
		if Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_DOWN):
			d_ang -= 1.0
		if Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_RIGHT):
			d_yaw += 1.0
		if Input.is_joy_button_pressed(0, JOY_BUTTON_DPAD_LEFT):
			d_yaw -= 1.0
		if d_ang != 0.0 or d_yaw != 0.0:
			# J aims left and L right from where the operator stands, whichever way the needle points.
			sim.steer(d_ang * steer_v, d_yaw * steer_v * (1.0 if sim.yaw_mid == 0.0 else -1.0))
	var old_len: float = sim.length
	if "needle" in allowed:
		sim.set_length(clampf(sim.length + adv * float(follow.get("needle_mm_s", nc["advance_speed_mm_s"])) * f * dt, 2.0, float(nc["max_length_mm"])))
	if not follow.is_empty():
		_follow_tick(dt)
	var dl: float = sim.length - old_len
	if hands_on:
		advancing = adv > 0.0
		_hands_tick(dt, adv != 0.0)
		if dl > 0.0 and track.travel == 0.0:
			_show_follow.call_deferred()
	if dl > 0.0:
		if track != null:
			track.add(dl)
		img.push = minf(1.0, img.push + dt * 5.0)
		# Out of plane, the tip is always unseen just before it reaches the beam. The error is to carry
		# on once it has passed through.
		if sim.tip_past_beam() if sim.yaw_mid != 0.0 else not sim.tip_in_view():
			blind_mm += dl
	else:
		img.push = maxf(0.0, img.push - dt * 2.5)
	# The needle is stopped at the edge of the nerve, but pushing it there is still an error.
	var in_nerve: bool = sim.at_nerve
	if in_nerve and not was_in_nerve:
		nerve_entries += 1
	was_in_nerve = in_nerve
	nerve_warning.visible = in_nerve
	# Drawing back through a vessel along the same track is not a new entry.
	var in_vessel: String = sim.tip_in_vessel()
	if in_vessel != "" and in_vessel != was_in_vessel and dl >= 0.0:
		vessel_entries += 1
	was_in_vessel = in_vessel
	_step_tick(dt)
	_sync()

func _apply_gyro(dt: float) -> void:
	var g := Input.get_joy_gyroscope(gyro_device)
	var gc: Dictionary = sim.cfg["gyro"]
	var pick := func(axis: String) -> float:
		match axis:
			"x":
				return g.x
			"y":
				return g.y
		return g.z
	sim.rock += float(gc["rock_sign"]) * rad_to_deg(pick.call(str(gc["rock_axis"]))) * dt * _ok("rock")
	sim.heel += float(gc["heel_sign"]) * rad_to_deg(pick.call(str(gc["heel_axis"]))) * dt * _ok("heel")
	sim.turn += float(gc["turn_sign"]) * rad_to_deg(pick.call(str(gc["turn_axis"]))) * dt * _ok("turn")

func _sync() -> void:
	_phone_text()
	_keep_on_screen()
	img.refresh()
	view3d.refresh()
	var tiv: bool = sim.tip_in_view()
	var shaft: float = sim.shaft_visible()
	if tiv:
		var hidden: String = sim.tip_hidden_by()
		if hidden == "":
			tip_label.text = "Tip in view"
			tip_label.add_theme_color_override("font_color", UI.GOOD)
		else:
			tip_label.text = {"dark": "Tip in the beam, but the gain is too low to see it",
				"bright": "Tip in the beam, but the gain is too high to pick it out",
				"deep": "Tip in the beam, but too deep to show up"}[hidden]
			tip_label.add_theme_color_override("font_color", UI.WARN)
	elif shaft > (0.05 if sim.yaw_mid == 0.0 else 0.0):
		tip_label.text = "Shaft seen, tip not in view"
		tip_label.add_theme_color_override("font_color", UI.WARN)
	else:
		tip_label.text = "Needle not in view"
		tip_label.add_theme_color_override("font_color", UI.BAD)
	var inc: float = sim.incidence_deg()
	var shaft_txt := "Shaft in view: %d%%" % int(round(shaft * 100.0)) if sim.yaw_mid == 0.0 else "Needle crossing the beam"
	var vis := "good" if inc < 35.0 else ("fair" if inc < 50.0 else "poor")
	var dn: float = sim.tip_to_nerve()
	var nerve_txt := "Needle at the nerve: withdraw" if sim.at_nerve else ("Tip next to the nerve (%.1f mm)" % dn if dn < float(sim.cfg["nerve"]["near_mm"]) else "Tip to nerve: %.1f mm" % dn)
	var txt := "%s   Needle %.0f° to the probe face (echo %s)\n%s   Inserted: %.0f mm" % [
		shaft_txt, inc, vis, nerve_txt, sim.length]
	if lesson.is_empty():
		var redirect := "free (near the skin)" if sim.length <= float(sim.cfg["needle"]["free_redirect_mm"]) else (
			"%.0f° of %.0f° used here" % [sim.redirect_used(), sim.redirect_allowance()])
		if sim.length > float(sim.cfg["needle"]["free_redirect_mm"]) and sim.redirect_used() >= sim.redirect_allowance() - 0.5:
			redirect += ", withdraw to re-angle more"
		txt += "   Redirect: " + redirect
	info_label.text = txt
	var warn := []
	if blind_mm > 0.05:
		warn.append(("Advanced %.1f mm with the tip not in view" if sim.yaw_mid == 0.0 else "Advanced %.1f mm after the tip had passed the beam") % blind_mm)
	if vessel_entries > 0:
		warn.append("Entered a vessel %d time%s" % [vessel_entries, "" if vessel_entries == 1 else "s"])
	if nerve_entries > 0:
		warn.append("Reached the nerve %d time%s" % [nerve_entries, "" if nerve_entries == 1 else "s"])
	safety_label.text = "Safety: " + ("none so far" if warn.is_empty() else ", ".join(warn))
	safety_label.add_theme_color_override("font_color", UI.MUTED if warn.is_empty() else UI.WARN)
	safety_label.visible = ("needle" in allowed or not follow.is_empty()) and not (size.y > size.x and warn.is_empty())
	if _plain() and size.y > size.x:
		hud.visible = tip_label.visible or safety_label.visible
	probe_label.text = "Probe  x %+.1f  y %+.1f mm   turn %+.0f°  heel %+.0f°  rock %+.0f°   pressure %d%%%s\nMovement used: slide %.0f mm, angles %.0f°, pressure %d%%" % [
		sim.pos.x, sim.pos.y, sim.turn, sim.heel, sim.rock, int(round(sim.pressure * 100.0)),
		"   gyro ON" if gyro_on else "", slide_used, angle_used, int(round(pressure_used * 100.0))]
	if plane_button != null:
		plane_button.text = "Needle: in plane" if sim.yaw_mid == 0.0 else "Needle: out of plane"
	if OS.is_debug_build():
		probe_label.text += "   %d fps" % int(Engine.get_frames_per_second())
