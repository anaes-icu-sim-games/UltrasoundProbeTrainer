extends Control
## Lists the lessons of one menu section (a package in data/lessons.json). Done lessons get a tick.

signal start_requested(pkg: int, lesson: int)
signal back_requested

const UI := preload("res://scripts/ui.gd")
const PROGRESS_FILE := "user://progress.json"

var data: Dictionary
var pkg := 0

func setup(d: Dictionary, a_pkg: int) -> void:
	data = d
	pkg = a_pkg

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = UI.BG
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(sc)
	sc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 20)
	sc.add_child(m)
	var v := UI.vbox(12)
	m.add_child(v)
	var top := UI.hbox(10)
	v.add_child(top)
	top.add_child(UI.label(str(data["packages"][pkg]["title"]), 28))
	var back := UI.button("Menu", 16)
	back.pressed.connect(func(): back_requested.emit())
	top.add_child(back)
	var prog := {}
	var f := FileAccess.open(PROGRESS_FILE, FileAccess.READ)
	if f != null:
		var p = JSON.parse_string(f.get_as_text())
		if p is Dictionary:
			prog = p
	var pkgs: Array = data.get("packages", [])
	for pi in [pkg]:
		var pk: Dictionary = pkgs[pi]
		var panel := UI.panel()
		v.add_child(panel)
		var pv := UI.vbox(8)
		panel.add_child(pv)
		pv.add_child(UI.label(str(pk.get("intro", "")), 15, UI.MUTED))
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 8)
		flow.add_theme_constant_override("v_separation", 8)
		pv.add_child(flow)
		var ls: Array = pk["lessons"]
		for li in range(ls.size()):
			var l: Dictionary = ls[li]
			if l.get("hidden", false):
				continue
			var tick := "✓ " if prog.get(str(l["id"]), false) else ""
			var b := UI.button(tick + str(l["title"]), 16)
			b.custom_minimum_size = Vector2(0, 48)
			b.pressed.connect(func(): start_requested.emit(pi, li))
			flow.add_child(b)
