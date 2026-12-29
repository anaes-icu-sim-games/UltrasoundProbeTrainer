extends Control
## Entry point. Shows the menu and switches between the sandbox and the gyro test.

const UI := preload("res://scripts/ui.gd")
const DataLoader := preload("res://scripts/data_loader.gd")
const Sandbox := preload("res://scripts/sandbox.gd")
const GyroTest := preload("res://scripts/gyro_test.gd")
const Basics := preload("res://scripts/basics.gd")
const ProbeChoice := preload("res://scripts/probe_choice.gd")
const TipHunt := preload("res://scripts/tip_hunt.gd")
const FeedbackScreen := preload("res://scripts/feedback_screen.gd")
const LessonsScreen := preload("res://scripts/lessons_screen.gd")

var cfg = null
var lessons = null
var basics = null
var hunt = null
var current: Control = null
var upright: CanvasLayer = null
var stay_sideways := false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	get_tree().root.size_changed.connect(_fit_screen)
	_fit_screen()
	cfg = DataLoader.load_json("res://data/sandbox.json")
	lessons = DataLoader.load_json("res://data/lessons.json")
	basics = DataLoader.load_json("res://data/basics.json")
	hunt = DataLoader.load_json("res://data/tip_hunt.json")
	if Session.enabled() and not Session.pre_done:
		_show_feedback("pre", _open_first)
	else:
		_open_first()

func _open_first() -> void:
	# A web link ending in ?sandbox opens the sandbox straight away.
	if cfg != null and lessons != null and basics != null and OS.has_feature("web"):
		var q := str(JavaScriptBridge.eval("location.search"))
		if q.contains("sandbox"):
			show_sandbox()
			return
		if q.contains("basics"):
			show_basics(clampi(int(q.get_slice("basics=", 1).get_slice("&", 0)) - 1, 0, 3) if q.contains("basics=") else 0)
			return
		if q.contains("lesson="):
			var want := q.get_slice("lesson=", 1).get_slice("&", 0) + " "
			for pi in range(lessons["packages"].size()):
				var ls: Array = lessons["packages"][pi]["lessons"]
				for li in range(ls.size()):
					if str(ls[li]["title"]).begins_with(want) and not ls[li].get("hidden", false):
						start_lesson(pi, li)
						return
	show_menu()

## Phones held upright get a narrow design size so text and arrows stay finger-sized;
## landscape screens use the normal 1280 x 720 design size.
func _fit_screen() -> void:
	var win := get_tree().root
	var sz := DisplayServer.window_get_size()
	var want := Vector2i(440, 800) if sz.y > sz.x else Vector2i(1280, 720)
	if win.content_scale_size != want:
		win.content_scale_size = want
	_ask_upright(sz)

## A phone held sideways shows everything, but too small to read or tap comfortably.
func _ask_upright(sz: Vector2i) -> void:
	var px := DisplayServer.screen_get_scale() if OS.has_feature("web") else 1.0
	var sideways := UI.on_phone() and sz.x > sz.y and sz.y / px < 500.0
	if not sideways:
		if upright != null:
			upright.queue_free()
			upright = null
		return
	if upright != null or stay_sideways:
		return
	upright = CanvasLayer.new()
	add_child(upright)
	var bg := ColorRect.new()
	bg.color = UI.BG
	upright.add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var c := CenterContainer.new()
	upright.add_child(c)
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var v := UI.vbox(24)
	v.custom_minimum_size = Vector2(760, 0)
	c.add_child(v)
	v.add_child(UI.label("Please turn your phone upright", 46))
	v.add_child(UI.label("The buttons and text are easier to use that way round.", 28, UI.MUTED))
	var b := UI.button("Carry on sideways", 28)
	b.custom_minimum_size = Vector2(0, 90)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.pressed.connect(func():
		stay_sideways = true
		upright.queue_free()
		upright = null)
	v.add_child(b)

func _show(c: Control) -> void:
	if current != null:
		if current.has_method("log_leaving"):
			current.log_leaving()
		remove_child(current)
		current.queue_free()
	current = c
	add_child(c)
	if c.has_method("log_opening"):
		c.log_opening()

func show_menu() -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = UI.BG
	root.add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(sc)
	sc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.add_child(center)
	var portrait := get_tree().root.content_scale_size.y > get_tree().root.content_scale_size.x
	var v := UI.vbox(8)
	v.custom_minimum_size = Vector2(408 if portrait else 720, 0)
	center.add_child(v)
	v.add_child(UI.label("Ultrasound Probe Trainer", 28 if portrait else 34))
	v.add_child(UI.label("Learn to move the probe to find the needle tip and keep it in view as you advance. New to this? Start at 1 and work down. Version %s." % ProjectSettings.get_setting("application/config/version"), 15, UI.MUTED))
	if cfg == null or lessons == null or basics == null:
		v.add_child(UI.label("Could not load data/sandbox.json, data/lessons.json or data/basics.json.", 18, UI.BAD))
		_show(root)
		return
	# The learning pathway, in order. An empty Callable marks a section that is not built yet.
	var sections := [
		["Understanding the ultrasound image", show_basics],
		["Optimising the settings of the machine", show_lessons.bind(_pkg("machine"))],
		["Understanding probe movements", show_lessons.bind(_pkg("p1"))],
		["Advancing the needle", show_lessons.bind(_pkg("p2"))],
		["Keep the needle in view", show_lessons.bind(_pkg("p5"))],
		["Find the tip", show_lessons.bind(_pkg("p3"))],
		["Out of plane", show_lessons.bind(_pkg("p7"))],
		["Final game", show_hunt if hunt != null else Callable()],
	]
	var font := 17 if portrait else 19
	for i in range(sections.size()):
		var f: Callable = sections[i][1]
		var b := UI.wrapped_button("%d   %s%s" % [i + 1, sections[i][0], "" if f.is_valid() else "  (coming later)"], font)
		b.custom_minimum_size = Vector2(0, 46)
		b.disabled = not f.is_valid()
		if f.is_valid():
			b.pressed.connect(f)
		v.add_child(b)
		if i == 0:
			b.grab_focus.call_deferred()
	var extra := HFlowContainer.new()
	extra.add_theme_constant_override("h_separation", 8)
	extra.add_theme_constant_override("v_separation", 8)
	v.add_child(extra)
	var extras := [["Free sandbox", show_sandbox]]
	if Session.enabled():
		extras.append(["Give feedback (anonymous)", _show_feedback.bind("post", show_menu)])
		extras.append(["Different person? Start fresh", func():
			Session.start_new_person()
			_show_feedback("pre", show_menu)])
	# Browsers cannot read a gamepad's motion sensors.
	if not OS.has_feature("web"):
		extras.append(["Joy-Con / gamepad gyro test (desktop only)", show_gyro])
	for spec in extras:
		var b := UI.button(spec[0], 15)
		b.pressed.connect(spec[1])
		extra.add_child(b)
	v.add_child(UI.label("For education only. Does not replace supervised training or local guidance. Created by Matthew Palethorpe. CC BY-NC 4.0.", 13, UI.MUTED))
	_show(root)

func _show_feedback(mode: String, then: Callable) -> void:
	var f := FeedbackScreen.new()
	f.setup(mode)
	f.finished.connect(then)
	_show(f)

func show_basics(first := 0) -> void:
	var s := Basics.new()
	s.setup(cfg, basics, first)
	s.back_requested.connect(show_menu)
	s.lessons_requested.connect(show_lessons.bind(_pkg("machine")))
	_show(s)

## Position of a lesson package in data/lessons.json.
func _pkg(id: String) -> int:
	for i in range(lessons["packages"].size()):
		if lessons["packages"][i]["id"] == id:
			return i
	return 0

func show_hunt() -> void:
	var h := TipHunt.new()
	h.setup(cfg, hunt)
	h.back_requested.connect(show_menu)
	h.feedback_requested.connect(_show_feedback.bind("post", show_menu))
	_show(h)

func show_sandbox() -> void:
	var s := Sandbox.new()
	s.setup(cfg)
	s.back_requested.connect(show_menu)
	_show(s)

func show_lessons(pkg := 0) -> void:
	var l := LessonsScreen.new()
	l.setup(lessons, pkg)
	l.back_requested.connect(show_menu)
	l.start_requested.connect(start_lesson)
	_show(l)

## The lesson after this one that is not hidden, as (package, lesson), or (-1, -1) after the last.
func _next_lesson(pi: int, li: int) -> Vector2i:
	var pkgs: Array = lessons["packages"]
	while pi < pkgs.size():
		li += 1
		if li >= (pkgs[pi]["lessons"] as Array).size():
			pi += 1
			li = -1
		elif not pkgs[pi]["lessons"][li].get("hidden", false):
			return Vector2i(pi, li)
	return Vector2i(-1, -1)

func start_lesson(pi: int, li: int) -> void:
	var ls: Array = lessons["packages"][pi]["lessons"]
	var next := _next_lesson(pi, li)
	var s: Control = ProbeChoice.new() if str(ls[li].get("kind", "")) == "probe_choice" else Sandbox.new()
	s.setup(cfg, ls[li], next.x >= 0)
	s.back_requested.connect(show_lessons.bind(pi))
	s.next_requested.connect(func(): start_lesson(next.x, next.y))
	_show(s)

func show_gyro() -> void:
	var g := GyroTest.new()
	g.back_requested.connect(show_menu)
	_show(g)
