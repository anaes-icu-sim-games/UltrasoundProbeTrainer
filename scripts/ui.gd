extends RefCounted
## Small helpers for building UI in code.

const BG := Color(0.09, 0.11, 0.14)
const PANEL := Color(0.14, 0.17, 0.21)
const ACCENT := Color(0.30, 0.65, 0.95)
const GOOD := Color(0.35, 0.80, 0.50)
const WARN := Color(0.95, 0.75, 0.30)
const BAD := Color(0.95, 0.40, 0.40)
const TEXT := Color(0.92, 0.94, 0.96)
const MUTED := Color(0.65, 0.70, 0.75)

## A phone or tablet running the web version: no keyboard to offer.
static func on_phone() -> bool:
	return OS.has_feature("web_android") or OS.has_feature("web_ios")

## The anonymous log, or null when it is not running. Found by name, not as the global Session, so that
## the checks in tools/, which load before autoloads exist, can still load the screens.
static func session() -> Node:
	return (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Session")

## Links the "opened" row of the log to the "ended" row of the same go.
static var visit := ""

## Logged at once, so that a lesson given up by closing the browser tab still leaves a row.
static func log_open(type: String, id: String, title: String) -> void:
	visit = Crypto.new().generate_random_bytes(4).hex_encode()
	var s := session()
	if s != null:
		s.log_use({"event": "opened", "visit": visit, "type": type, "id": id, "title": title})

static func log_use(payload: Dictionary) -> void:
	var s := session()
	if s != null:
		s.log_use({"event": "ended", "visit": visit}.merged(payload))

static func label(text: String, size: int = 18, color: Color = TEXT, wrap: bool = true) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l

static func button(text: String, size: int = 18) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.custom_minimum_size = Vector2(0, 44)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	return b

static func wrapped_button(text: String, size: int = 18) -> Button:
	## Buttons do not wrap text on their own, so use a Button with autowrap enabled.
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.custom_minimum_size = Vector2(0, 56)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return b

static func panel(color: Color = PANEL) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	p.add_theme_stylebox_override("panel", sb)
	return p

static func vbox(sep: int = 10) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v

static func hbox(sep: int = 10) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h

static func clear_children(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()
