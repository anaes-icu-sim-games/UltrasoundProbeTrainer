extends Control
## The final game: five hidden needles, image only. Move the probe until the tip and the full shaft
## are in view together, then press "Got it". Points reward economical movement, never speed.

signal back_requested
signal feedback_requested

const UI := preload("res://scripts/ui.gd")
const Sim := preload("res://scripts/sim.gd")
const USImage := preload("res://scripts/us_image.gd")
const View3D := preload("res://scripts/view3d.gd")
const ProbeArrows := preload("res://scripts/probe_arrows.gd")
const Sandbox := preload("res://scripts/sandbox.gd")
const Rules := preload("res://scripts/tip_hunt_rules.gd")
const Board := preload("res://scripts/tip_hunt_board.gd")

## Pressure is left out: it does not help to find a needle.
const MOVES := {"slide": "Slide", "turn": "Rotate", "rock": "Fan / rock", "heel": "Heel-toe"}
const HINTS := {
	Rules.NO_TIP: "Not yet: the tip is not in view.",
	Rules.TOO_LITTLE_UNDER_PROBE: "Not yet: slide along, so that more of the needle is under the probe.",
	Rules.SHAFT_NOT_LINED_UP: "Not yet: the tip is in view, but not the full shaft.",
}

enum { START, HUNTING, SHOWN, FINISHED }

var sim: Sim
var rules: Rules
var board: Board
var rng := RandomNumberGenerator.new()
var state := START
var control_mode := "keys"

# The round.
var needles: Array = []
var needle_i := 0
var score := 0
var streak := 0
var finds := 0
# The needle being hunted.
var shortest := {}
var start_turn := 0.0
var slide_used := 0.0
var angle_used := 0.0
var wrong_calls := 0
## One entry for each needle of the round so far, for the log.
var tally: Array = []

var play_page: Control
var row: BoxContainer
var left: VBoxContainer
var right: VBoxContainer
var img
var view3d
var arrows
var stage: Control
var moves_row: Control
var status_label: Label
var move_label: Label
var message: Label
var got_button: Button
var skip_button: Button
var controls_button: Button
var help_label: Label
var card_page: Control
var card: VBoxContainer
var name_edit: LineEdit

func setup(cfg: Dictionary, hunt: Dictionary, board_file := "") -> void:
	sim = Sim.new()
	sim.setup(cfg)
	sim.reset_machine()
	sim.place_targets(0.0)
	sim.reset_probe()
	sim.reset_needle()
	rules = Rules.new(sim, hunt)
	board = Board.new(hunt["board"], board_file)
	rng.randomize()
	control_mode = Sandbox._load_control_mode()
	_build()
	_apply_control_mode()
	_show_start()

# ---------------------------------------------------------------- the round

func start_round() -> void:
	UI.log_open("final_game", "tip_hunt", "Final game")
	needles = rules.rules["needles"].duplicate()
	for i in range(needles.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = needles[i]
		needles[i] = needles[j]
		needles[j] = t
	needle_i = 0
	score = 0
	streak = 0
	finds = 0
	tally = []
	card_page.visible = false
	play_page.visible = true
	_next_needle()

func _next_needle() -> void:
	rules.hide_needle(needles[needle_i], rng)
	shortest = rules.shortest_correction()
	start_turn = sim.turn
	slide_used = 0.0
	angle_used = 0.0
	wrong_calls = 0
	state = HUNTING
	view3d.show_targets = false
	img.show_tip = false
	got_button.text = "Got it"
	skip_button.visible = true
	_say("Find the tip and line up the full shaft.", UI.TEXT)
	_apply_control_mode()
	_sync()

func got_it() -> void:
	var r := rules.check()
	if r != Rules.FOUND:
		wrong_calls += 1
		_say(HINTS[r] + " −%d" % int(rules.rules["score"]["wrong_call"]), UI.WARN)
		return
	var used := rules.movement(slide_used, angle_used)
	var mult := rules.multiplier(streak)
	var pts := rules.points(used, shortest["allowance"], wrong_calls, streak)
	var sc: Dictionary = rules.rules["score"]
	var sum := "%d found + %d movement" % [int(sc["found"]), rules.economy(used, shortest["allowance"])]
	if wrong_calls > 0:
		sum += " − %d wrong" % (wrong_calls * int(sc["wrong_call"]))
	if mult > 1.0:
		sum = "(%s) × %.1f streak" % [sum, mult]
	_note(true, pts, used)
	score += pts
	finds += 1
	streak = streak + 1 if wrong_calls == 0 else 0
	_reveal("Found: %s points\n%s\nYou moved %.1f mm. Shortest was %.1f mm: %s." % [
		commas(pts), sum, used, shortest["mm"], _in_words(shortest)], UI.GOOD)

func skip() -> void:
	_note(false, 0, rules.movement(slide_used, angle_used))
	streak = 0
	var c := rules.line_up(start_turn)
	_reveal("Skipped: 0 points\nThe probe is now lined up with the needle.\nFrom the start: %s." % _in_words(c), UI.WARN)

func _note(found: bool, pts: int, used: float) -> void:
	tally.append({"needle": str(needles[needle_i]["id"]), "found": found, "points": pts, "moved_mm": snappedf(used, 0.1),
		"shortest_mm": snappedf(shortest["mm"], 0.1), "wrong_calls": wrong_calls})

## Adds the round to the anonymous log. The name typed for the top ten is never part of it.
func _log_round(completed: bool) -> void:
	var sum := {"moved_mm": 0.0, "shortest_mm": 0.0, "wrong_calls": 0}
	for t in tally:
		for k in sum:
			sum[k] += t[k]
	UI.log_use({"type": "final_game", "id": "tip_hunt", "completed": completed, "score": score, "found": finds,
		"needles_done": tally.size(), "moved_mm": snappedf(sum["moved_mm"], 0.1), "shortest_mm": snappedf(sum["shortest_mm"], 0.1),
		"wrong_calls": sum["wrong_calls"], "scoring": str(rules.rules["board"]["file"]).get_file(), "controls": control_mode, "needles": tally})

func log_leaving() -> void:
	if state in [HUNTING, SHOWN]:
		_log_round(false)

## Shows where the needle was, in the 3D view and on the image.
func _reveal(text: String, col: Color) -> void:
	state = SHOWN
	view3d.show_targets = true
	img.show_tip = true
	skip_button.visible = false
	got_button.text = "Next needle" if needle_i < needles.size() - 1 else "See your score"
	_say(text, col)
	_apply_control_mode()
	_sync()

func _in_words(c: Dictionary) -> String:
	var parts := []
	if absf(c["across"]) >= 0.05:
		parts.append("slide %.1f mm %s you" % [absf(c["across"]), "away from" if c["across"] > 0.0 else "towards"])
	if absf(c["turn"]) >= 0.5:
		parts.append("rotate %.0f° %s" % [absf(c["turn"]), "clockwise" if c["turn"] > 0.0 else "anticlockwise"])
	return ", ".join(parts)

## The big button: "Got it" while hunting, then on to the next needle or the score.
func _on_main_button() -> void:
	if state == HUNTING:
		got_it()
	elif state == SHOWN:
		needle_i += 1
		if needle_i < needles.size():
			_next_needle()
		else:
			_show_finish()

# ---------------------------------------------------------------- start and finish

static func commas(n: int) -> String:
	var s := str(n)
	return s if n < 1000 else s.left(-3) + "," + s.right(3)

func _open_card() -> void:
	play_page.visible = false
	card_page.visible = true
	UI.clear_children(card)
	name_edit = null

func _show_start() -> void:
	state = START
	_open_card()
	card.add_child(UI.label("Final game: Tip Hunt", 28))
	card.add_child(UI.label("Five hidden needles, image only. Move the probe until you see the tip and the full shaft together, then press “Got it”.", 17))
	card.add_child(UI.label("Move less to score more, so look before you move. A wrong “Got it” costs %d points. Clean finds in a row build a streak. Nothing is timed." % int(rules.rules["score"]["wrong_call"]), 15, UI.MUTED))
	_card_buttons("Start")
	_add_board(-1)

func _show_finish() -> void:
	state = FINISHED
	_log_round(true)
	_open_card()
	card.add_child(UI.label("%s points" % commas(score), 34, UI.GOOD))
	card.add_child(UI.label("Needles found: %d of %d" % [finds, needles.size()], 17))
	if not board.makes_it(score):
		_card_buttons("Play again")
		_add_board(-1)
		return
	card.add_child(UI.label("You made the top ten. Pick a name: keep this one, shuffle, or type your own. Please don’t use a real person’s name.", 15, UI.MUTED))
	var h := UI.hbox(8)
	card.add_child(h)
	name_edit = LineEdit.new()
	name_edit.max_length = int(board.rules["name_length"])
	name_edit.text = board.last_name if board.last_name != "" else board.made_up_name(rng)
	name_edit.add_theme_font_size_override("font_size", 18)
	name_edit.custom_minimum_size = Vector2(0, 48)
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.text_submitted.connect(func(_t): save_score())
	h.add_child(name_edit)
	var sh := _button("Shuffle", 17)
	sh.pressed.connect(func(): name_edit.text = board.made_up_name(rng))
	h.add_child(sh)
	var sv := _button("Save", 17)
	sv.pressed.connect(save_score)
	_make_main(sv)
	h.add_child(sv)
	_card_buttons("Play again without saving", false)
	_add_board(-1)

func save_score() -> void:
	var n := board.clean(name_edit.text)
	var at := board.add(n if n != "" else board.made_up_name(rng), score)
	_open_card()
	card.add_child(UI.label("%s points" % commas(score), 34, UI.GOOD))
	card.add_child(UI.label("Number %d on this device" % (at + 1), 17))
	_card_buttons("Play again")
	_add_board(at)

func _card_buttons(play_text: String, main := true) -> void:
	var h := UI.hbox(8)
	card.add_child(h)
	var play := _button(play_text, 19)
	play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	play.alignment = HORIZONTAL_ALIGNMENT_CENTER
	if main:
		_make_main(play)
	play.pressed.connect(start_round)
	h.add_child(play)
	var menu := _button("Menu", 17)
	menu.pressed.connect(func(): back_requested.emit())
	h.add_child(menu)
	if state == FINISHED and UI.session() != null and UI.session().enabled():
		var fb := _button("Give feedback (anonymous)", 15)
		fb.pressed.connect(func(): feedback_requested.emit())
		card.add_child(fb)

func _add_board(mine: int) -> void:
	var p := UI.panel()
	card.add_child(p)
	var v := UI.vbox(4)
	p.add_child(v)
	v.add_child(UI.label("Top ten on this device", 17, UI.ACCENT))
	if board.scores.is_empty():
		v.add_child(UI.label("No scores yet.", 15, UI.MUTED))
	for i in range(board.scores.size()):
		var e: Dictionary = board.scores[i]
		var col := UI.GOOD if i == mine else UI.TEXT
		var h := UI.hbox(8)
		v.add_child(h)
		var place := UI.label("%d" % (i + 1), 16, UI.MUTED, false)
		place.custom_minimum_size.x = 26
		h.add_child(place)
		var who := UI.label(str(e["name"]), 16, col, false)
		who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(who)
		h.add_child(UI.label(commas(int(e["score"])), 16, col, false))
	v.add_child(UI.label("Just for fun. Not a measure of competence.", 13, UI.MUTED))

# ---------------------------------------------------------------- layout

func _button(text: String, font: int) -> Button:
	var b := UI.button(text, font)
	b.custom_minimum_size = Vector2(0, 48)
	b.focus_mode = Control.FOCUS_NONE
	return b

## The one button on each screen that moves the game on.
func _make_main(b: Button) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.42, 0.62)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	for s in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(s, sb)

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

	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	margin.add_child(sc)
	card_page = sc
	var centre := CenterContainer.new()
	centre.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	centre.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.add_child(centre)
	card = UI.vbox(12)
	centre.add_child(card)

	var page := UI.vbox(8)
	margin.add_child(page)
	play_page = page
	row = BoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(row)

	left = UI.vbox(8)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(left)
	img = USImage.new()
	img.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	img.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(img)
	img.setup(sim)
	var buttons := UI.hbox(8)
	left.add_child(buttons)
	got_button = _button("Got it", 20)
	got_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	got_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_make_main(got_button)
	got_button.pressed.connect(_on_main_button)
	buttons.add_child(got_button)
	skip_button = _button("Skip", 17)
	skip_button.pressed.connect(skip)
	buttons.add_child(skip_button)

	right = UI.vbox(8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(right)
	var bar := UI.hbox(8)
	right.add_child(bar)
	status_label = UI.label("", 18)
	bar.add_child(status_label)
	controls_button = _button("", 14)
	controls_button.pressed.connect(_toggle_controls)
	controls_button.visible = not UI.on_phone()
	bar.add_child(controls_button)
	var menu := _button("Menu", 14)
	menu.pressed.connect(func(): back_requested.emit())
	bar.add_child(menu)
	move_label = UI.label("", 15, UI.MUTED)
	right.add_child(move_label)
	var mp := UI.panel(Color(0.12, 0.2, 0.28))
	right.add_child(mp)
	message = UI.label("", 16)
	mp.add_child(message)

	moves_row = UI.hbox(6)
	right.add_child(moves_row)
	var group := ButtonGroup.new()
	for k in MOVES:
		var b := _button(MOVES[k], 15)
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = k == "slide"
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.pressed.connect(func(): arrows.show_group(k))
		moves_row.add_child(b)
	stage = Control.new()
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(stage)
	view3d = View3D.new()
	stage.add_child(view3d)
	view3d.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view3d.setup(sim)
	arrows = ProbeArrows.new()
	arrows.sim = sim
	arrows.view = view3d
	stage.add_child(arrows)
	arrows.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	arrows.show_group("slide")
	arrows.enabled["needle"] = false

	help_label = UI.label("Slide: W/S across, A/D along   Rotate: Q/E   Fan / rock: Up/Down   Heel-toe: Left/Right   Fine: hold Shift   Enter: Got it   Esc: menu", 13, UI.MUTED)
	page.add_child(help_label)
	resized.connect(_relayout)
	_relayout()

## Phones held upright stack the image above the probe.
func _relayout() -> void:
	var portrait := size.y > size.x
	row.vertical = portrait
	left.size_flags_stretch_ratio = 0.9 if portrait else 1.5
	right.custom_minimum_size = Vector2(0, 0) if portrait else Vector2(470, 0)
	img.custom_minimum_size = Vector2(0, 255) if portrait else Vector2.ZERO
	stage.custom_minimum_size = Vector2(300, 180)
	status_label.add_theme_font_size_override("font_size", 15 if portrait else 18)
	message.add_theme_font_size_override("font_size", 14 if portrait else 16)
	card.custom_minimum_size = Vector2(minf(size.x - 32.0, 560.0), 0)
	arrows.size_for(portrait)
	for b in moves_row.get_children():
		b.custom_minimum_size.y = 50 if portrait else 44
	if portrait:
		view3d.dist = 115.0
		view3d._update_camera()

func _toggle_controls() -> void:
	control_mode = "keys" if control_mode == "arrows" else "arrows"
	var f := FileAccess.open(Sandbox.CONTROLS_FILE, FileAccess.WRITE)
	if f != null:
		f.store_string(control_mode)
	_apply_control_mode()

func _apply_control_mode() -> void:
	var on := control_mode == "arrows"
	controls_button.text = "Controls: arrows" if on else "Controls: keyboard"
	arrows.visible = on and state == HUNTING
	arrows.held = ""
	arrows.touches.clear()
	moves_row.visible = on and state == HUNTING
	# Hints are short; a result needs four lines.
	message.custom_minimum_size.y = 26.0 if state == HUNTING else 98.0
	help_label.visible = not on

func _say(text: String, col: Color) -> void:
	message.text = text
	message.add_theme_color_override("font_color", col)

# ---------------------------------------------------------------- moving the probe

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.physical_keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		back_requested.emit()
	elif event.physical_keycode in [KEY_ENTER, KEY_KP_ENTER] and state in [HUNTING, SHOWN]:
		get_viewport().set_input_as_handled()
		_on_main_button()

func _process(dt: float) -> void:
	if sim == null or not state in [HUNTING, SHOWN]:
		return
	sim.time += dt
	if state == HUNTING:
		_move_probe(dt)
	_sync()

func _move_probe(dt: float) -> void:
	var pc: Dictionary = sim.cfg["probe"]
	var lim: Dictionary = pc["limits"]
	var f: float = float(pc["fine_factor"]) if Input.is_key_pressed(KEY_SHIFT) else 1.0
	var slide_v := float(pc["slide_speed_mm_s"]) * f * dt
	var ang_v := float(pc["angle_speed_deg_s"]) * f * dt
	var h: Array = arrows.held_input()
	var along: float = Sandbox._k(KEY_D) - Sandbox._k(KEY_A) + h[0]
	var across: float = Sandbox._k(KEY_W) - Sandbox._k(KEY_S) + h[1]
	var old_pos := sim.pos
	var sl := float(lim["slide_mm"])
	sim.pos += (sim.along_h() * along + sim.across_h() * across) * slide_v
	sim.pos = sim.pos.clamp(Vector2(-sl, -sl), Vector2(sl, sl))
	slide_used += (sim.pos - old_pos).length()
	# As in the lessons: the grain shimmers when sliding along as well as across.
	sim.speckle_shift += absf((sim.pos - old_pos).dot(sim.along_h())) * float(pc["along_speckle_change"])
	var old := Vector3(sim.turn, sim.rock, sim.heel)
	sim.turn = _angle(sim.turn, Sandbox._k(KEY_E) - Sandbox._k(KEY_Q) + h[2], ang_v, lim["turn_deg"])
	sim.rock = _angle(sim.rock, Sandbox._k(KEY_UP) - Sandbox._k(KEY_DOWN) + h[3], ang_v, lim["rock_deg"])
	sim.heel = _angle(sim.heel, Sandbox._k(KEY_RIGHT) - Sandbox._k(KEY_LEFT) + h[4], ang_v, lim["heel_deg"])
	var d := (Vector3(sim.turn, sim.rock, sim.heel) - old).abs()
	angle_used += d.x + d.y + d.z
	sim.update_basis()

static func _angle(now: float, way: float, step: float, limit: float) -> float:
	return clampf(now + way * step, -limit, limit)

func _sync() -> void:
	img.refresh()
	view3d.refresh()
	status_label.text = "Needle %d of %d   Score %s" % [needle_i + 1, needles.size(), commas(score)]
	var mult := rules.multiplier(streak)
	var used := rules.movement(slide_used, angle_used)
	move_label.text = "Moved %.0f mm" % used
	if state == HUNTING:
		move_label.text += "   Worth %s now" % commas(rules.points(used, shortest["allowance"], wrong_calls, streak))
	if mult > 1.0:
		move_label.text += "   Streak × %.1f" % mult
