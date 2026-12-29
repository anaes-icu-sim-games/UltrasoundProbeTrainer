extends Control
## The questions before the first use ("pre") and the feedback form ("post"). Nothing is compulsory.
## All wording is in data/feedback.json.

signal finished

const UI := preload("res://scripts/ui.gd")

var mode := "pre"
var answers := {}
var boxes := {}
var share: CheckBox
var scroll: ScrollContainer
var body: VBoxContainer

func setup(a_mode: String) -> void:
	mode = a_mode
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = UI.BG
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var centre := CenterContainer.new()
	centre.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	centre.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(centre)
	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 12)
	centre.add_child(pad)
	body = UI.vbox(12)
	pad.add_child(body)
	resized.connect(_fit)
	_fit()
	if mode == "pre":
		_build_pre()
	else:
		_build_post()

func _fit() -> void:
	body.custom_minimum_size.x = minf(size.x - 40.0, 720.0)

func _head(p: Dictionary) -> void:
	body.add_child(UI.label(str(p["title"]), 28))
	body.add_child(UI.label(str(p["intro"]), 16))

func _notice() -> void:
	body.add_child(UI.label("%s Your code: %s." % [Session.config["meta"]["notice"], Session.code], 13, UI.MUTED))

func _build_pre() -> void:
	var p: Dictionary = Session.config["pre"]
	_head(p)
	_ask("level", str(p["level_question"]), p["level_options"].map(func(o): return o["text"]), p["level_options"].map(func(o): return o["id"]), 1, 1)
	_ask("confidence", str(p["confidence_question"]), range(1, 11), range(1, 11), 5)
	share = CheckBox.new()
	share.text = str(Session.config["meta"]["share_text"])
	share.button_pressed = true
	# The standard empty box is too dark to see on this background.
	var box := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
	box.fill_rect(Rect2i(1, 1, 14, 14), UI.TEXT)
	box.fill_rect(Rect2i(3, 3, 10, 10), UI.BG)
	share.add_theme_icon_override("unchecked", ImageTexture.create_from_image(box))
	share.add_theme_font_size_override("font_size", 15)
	share.custom_minimum_size.y = 44
	share.mouse_filter = Control.MOUSE_FILTER_PASS
	body.add_child(share)
	_foot("Start", "Skip the questions")
	_notice()

func _build_post() -> void:
	var p: Dictionary = Session.config["post"]
	_head(p)
	_ask("confidence", str(p["confidence_question"]), range(1, 11), range(1, 11), 5)
	var words: Array = p["scale"]
	# Numbers in one row on a phone, where the words would make a very long page.
	var sz := DisplayServer.window_get_size()
	if sz.y > sz.x:
		body.add_child(UI.label("For each of these, 1 = %s and %d = %s." % [str(words[0]).to_lower(), words.size(), str(words[-1]).to_lower()], 15, UI.MUTED))
		words = range(1, words.size() + 1)
	for it in p["items"]:
		_ask(str(it["id"]), str(it["text"]), words, range(1, words.size() + 1), 5)
	for ft in p["free_text"]:
		body.add_child(UI.label(str(ft["text"]), 17))
		var te := TextEdit.new()
		te.custom_minimum_size.y = 84
		te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
		te.add_theme_font_size_override("font_size", 16)
		te.focus_entered.connect(_lift.bind(te))
		body.add_child(te)
		boxes[str(ft["id"])] = te
	_foot("Send feedback", "Cancel")
	_notice()
	if UI.on_phone():
		# Room to lift the last box clear of the phone's keyboard.
		var room := Control.new()
		room.custom_minimum_size.y = 380
		body.add_child(room)

## A phone's keyboard covers the lower half of the screen, so bring the box being typed in to the top.
func _lift(te: Control) -> void:
	if UI.on_phone():
		scroll.scroll_vertical += int(te.global_position.y - 60.0)

## A question with one row of choices, or several on a narrow screen. No text means no question.
func _ask(key: String, text: String, words: Array, values: Array, phone_columns: int, wide_columns := 0) -> void:
	if text == "":
		return
	body.add_child(UI.label(text, 17))
	var sz := DisplayServer.window_get_size()
	var g := GridContainer.new()
	g.columns = phone_columns if sz.y > sz.x else (wide_columns if wide_columns > 0 else words.size())
	g.add_theme_constant_override("h_separation", 6)
	g.add_theme_constant_override("v_separation", 6)
	body.add_child(g)
	var group := ButtonGroup.new()
	group.allow_unpress = true
	for i in range(words.size()):
		var b := UI.button(str(words[i]), 15)
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.toggle_mode = true
		b.button_group = group
		b.mouse_filter = Control.MOUSE_FILTER_PASS
		b.add_theme_stylebox_override("normal", _box(UI.PANEL))
		b.add_theme_stylebox_override("hover", _box(UI.PANEL.lightened(0.08)))
		for s in ["pressed", "hover_pressed"]:
			b.add_theme_stylebox_override(s, _box(Color(0.13, 0.42, 0.62)))
		var v = values[i]
		b.toggled.connect(func(on: bool):
			if on:
				answers[key] = v
			elif answers.get(key) == v:
				answers.erase(key))
		g.add_child(b)

func _box(c: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	return sb

func _foot(ok_text: String, skip_text: String) -> void:
	var h := UI.hbox(8)
	body.add_child(h)
	var ok := UI.button(ok_text, 19)
	ok.custom_minimum_size.y = 50
	ok.alignment = HORIZONTAL_ALIGNMENT_CENTER
	ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for s in ["normal", "hover", "pressed"]:
		ok.add_theme_stylebox_override(s, _box(Color(0.13, 0.42, 0.62)))
	ok.pressed.connect(_send)
	h.add_child(ok)
	var skip := UI.button(skip_text, 15)
	skip.pressed.connect(_skip)
	h.add_child(skip)

func _skip() -> void:
	if mode == "pre":
		Session.save_pre(null, null, share.button_pressed, true)
	finished.emit()

func _send() -> void:
	if mode == "pre":
		Session.save_pre(answers.get("level"), answers.get("confidence"), share.button_pressed, answers.is_empty())
		finished.emit()
		return
	var post: Dictionary = Session.config["post"]
	var out := {"confidence_after": answers.get("confidence")}
	for it in post["items"]:
		out[str(it["id"])] = answers.get(str(it["id"]))
	for k in boxes:
		out["text_" + k] = (boxes[k] as TextEdit).text.strip_edges().left(int(Session.config["meta"]["max_free_text"]))
	Session.save_post(out)
	UI.clear_children(body)
	body.add_child(UI.label("Thank you", 28, UI.GOOD))
	body.add_child(UI.label("Your feedback is anonymous.", 16))
	var b := UI.button("Back to menu", 19)
	b.pressed.connect(func(): finished.emit())
	body.add_child(b)
	scroll.scroll_vertical = 0
