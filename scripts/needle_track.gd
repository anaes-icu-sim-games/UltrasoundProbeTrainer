extends Control
## What the image showed while the needle advanced: records each piece of forward travel, and draws
## the needle's path from the side with every part marked tip in view, shaft only or nothing.

const UI := preload("res://scripts/ui.gd")
const Sim := preload("res://scripts/sim.gd")

enum { TIP, SHAFT, NOTHING }
const NAMES := ["Tip in view", "Shaft only, no tip", "Needle not seen"]
const COLOURS := [UI.GOOD, UI.WARN, UI.BAD]
## Line widths differ as well as colours, so the parts can be told apart without colour.
const WIDTHS := [8.0, 5.0, 2.5]
const BIN_MM := 0.25

var sim: Sim
var start := 0.0
## Furthest the needle has been in: it may have been withdrawn since.
var reach := 0.0
var bins: Array[int] = []
var travel := 0.0
var blind := 0.0
var longest := 0.0
var run := 0.0
var last := TIP

func reset(a_sim: Sim) -> void:
	sim = a_sim
	start = sim.length
	reach = start
	bins.clear()
	travel = 0.0
	blind = 0.0
	longest = 0.0
	run = 0.0
	last = TIP
	queue_redraw()

## Call after the needle has advanced by mm. Going over the same ground twice keeps the worse look.
func add(mm: float) -> void:
	last = TIP if sim.tip_in_view() else (SHAFT if sim.shaft_visible() > 0.05 else NOTHING)
	travel += mm
	reach = maxf(reach, sim.length)
	if last == TIP:
		run = 0.0
	else:
		blind += mm
		run += mm
		longest = maxf(longest, run)
	var i := int((sim.length - start) / BIN_MM)
	while i >= bins.size() and i >= 0:
		bins.append(last)
	if i >= 0:
		bins[i] = maxi(bins[i], last)
	queue_redraw()

func summary() -> String:
	if blind < 0.05:
		return "Advanced blind: none of %.0f mm. The tip was in view all the way." % travel
	return "Advanced blind: %.1f mm of %.0f. Longest blind stretch: %.1f mm." % [blind, travel, longest]

func _draw() -> void:
	if sim == null:
		return
	var font := get_theme_default_font()
	var a := sim.entry
	var c := sim.nerve_c
	var r := sim.nerve_r
	var lo := Vector2(a.x - 2.0, -1.0)
	var hi := Vector2(c.x + r + 1.0, c.z + r + 1.0)
	# The key goes beside the picture, or under it when there is no room.
	var key_w := 170.0
	var beside := size.x > 380.0
	var room := Vector2(size.x - (key_w if beside else 0.0), size.y - (0.0 if beside else 62.0))
	var k := minf(room.x / (hi.x - lo.x), room.y / (hi.y - lo.y))
	var at := func(p: Vector3) -> Vector2: return (Vector2(p.x, p.z) - lo) * k
	var skin_y: float = at.call(Vector3.ZERO).y
	draw_line(Vector2(0, skin_y), Vector2((hi.x - lo.x) * k, skin_y), UI.MUTED, 2.0)
	draw_string(font, Vector2((hi.x - lo.x) * k - 28.0, skin_y + 14.0), "skin", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UI.MUTED)
	draw_circle(at.call(c), r * k, Color(UI.ACCENT, 0.25))
	draw_arc(at.call(c), r * k, 0, TAU, 40, UI.ACCENT, 1.5)
	var nw := font.get_string_size("nerve", HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	draw_string(font, at.call(c) + Vector2(-nw * 0.5, 4.0), "nerve", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UI.TEXT)
	draw_line(at.call(a), at.call(sim.point_at(start)), Color(UI.MUTED, 0.6), 3.0)
	var i := 0
	while i < bins.size():
		var j := i
		while j < bins.size() and bins[j] == bins[i]:
			j += 1
		var l1 := minf(start + j * BIN_MM, reach)
		draw_line(at.call(sim.point_at(start + i * BIN_MM)), at.call(sim.point_at(l1)), COLOURS[bins[i]], WIDTHS[bins[i]])
		i = j
	for n in range(NAMES.size()):
		var y := (18.0 + 22.0 * n) if beside else (size.y - 50.0 + 20.0 * n)
		var x := size.x - key_w if beside else 4.0
		draw_line(Vector2(x, y), Vector2(x + 26.0, y), COLOURS[n], WIDTHS[n])
		draw_string(font, Vector2(x + 34.0, y + 5.0), NAMES[n], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UI.TEXT)
