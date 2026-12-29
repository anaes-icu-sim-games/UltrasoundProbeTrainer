extends "res://scripts/needle_track.gd"
## The result of advancing a needle that crosses the beam. The tip is always unseen for a moment before it
## reaches the beam, so that is not an error; advancing after it has passed through the beam is.

const STATES := ["Tip in the beam", "Not yet at the beam", "Past the beam"]
const STATE_COLOURS := [UI.GOOD, UI.MUTED, UI.BAD]
const STATE_WIDTHS := [8.0, 5.0, 2.5]
const AHEAD := 1
const PAST := 2

## Call after the needle has advanced by mm. blind is what was advanced past the beam, and longest is
## the furthest the needle went without its tip being seen.
func add(mm: float) -> void:
	last = TIP if sim.tip_in_view() else (PAST if sim.tip_past_beam() else AHEAD)
	travel += mm
	reach = maxf(reach, sim.length)
	run = 0.0 if last == TIP else run + mm
	longest = maxf(longest, run)
	if last == PAST:
		blind += mm
	var i := int((sim.length - start) / BIN_MM)
	while i >= bins.size() and i >= 0:
		bins.append(last)
	if i >= 0:
		bins[i] = maxi(bins[i], last)
	queue_redraw()

func summary() -> String:
	return "Advanced after the tip had passed the beam: %s. Longest advance without seeing the tip: %.1f mm." % [
		"none" if blind < 0.05 else "%.1f mm" % blind, longest]

## The needle's path seen from the end of the probe, where the nerve runs across the picture.
func _draw() -> void:
	if sim == null:
		return
	var font := get_theme_default_font()
	var lo := Vector2(sim.entry.y - 1.0, -1.0)
	var hi := Vector2(maxf(sim.point_at(reach).y + 4.0, 10.0), sim.nerve_c.z + sim.nerve_r + 1.0)
	var key_w := 170.0
	var beside := size.x > 380.0
	var room := Vector2(size.x - (key_w if beside else 0.0), size.y - (0.0 if beside else 62.0))
	var k := minf(room.x / (hi.x - lo.x), room.y / (hi.y - lo.y))
	var at := func(p: Vector3) -> Vector2: return (Vector2(p.y, p.z) - lo) * k
	var right_x := (hi.x - lo.x) * k
	var skin_y: float = -lo.y * k
	draw_line(Vector2(0, skin_y), Vector2(right_x, skin_y), UI.MUTED, 2.0)
	draw_string(font, Vector2(right_x - 28.0, skin_y + 14.0), "skin", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UI.MUTED)
	var top: float = (sim.nerve_c.z - sim.nerve_r - lo.y) * k
	draw_rect(Rect2(0, top, right_x, sim.nerve_r * 2.0 * k), Color(UI.ACCENT, 0.25))
	draw_string(font, Vector2(6.0, top + sim.nerve_r * k + 4.0), "nerve", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UI.TEXT)
	draw_line(at.call(sim.entry), at.call(sim.point_at(start)), Color(UI.MUTED, 0.6), 3.0)
	var i := 0
	while i < bins.size():
		var j := i
		while j < bins.size() and bins[j] == bins[i]:
			j += 1
		draw_line(at.call(sim.point_at(start + i * BIN_MM)), at.call(sim.point_at(minf(start + j * BIN_MM, reach))), STATE_COLOURS[bins[i]], STATE_WIDTHS[bins[i]])
		i = j
	for n in range(STATES.size()):
		var y := (18.0 + 22.0 * n) if beside else (size.y - 50.0 + 20.0 * n)
		var x := size.x - key_w if beside else 4.0
		draw_line(Vector2(x, y), Vector2(x + 26.0, y), STATE_COLOURS[n], STATE_WIDTHS[n])
		draw_string(font, Vector2(x + 34.0, y + 5.0), STATES[n], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UI.TEXT)
