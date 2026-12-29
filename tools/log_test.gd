extends SceneTree
## The anonymous log: one "opened" row per go, one "ended" row when it is finished or left, joined by
## visit, and nothing at all when the person unticked the log. Run with --headless.

const LOG := "user://feedback_local.jsonl"
var fails := 0
var seen := 0

func _init() -> void:
	_run.call_deferred()

func _expect(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
	print("ok   " if ok else "FAIL ", what)

## The rows added since the last call, as "id event completed", checking that visits pair up.
func _new_rows() -> Array:
	var out := []
	var all := FileAccess.get_file_as_string(LOG).split("\n", false) if FileAccess.file_exists(LOG) else PackedStringArray()
	for i in range(seen, all.size()):
		out.append(JSON.parse_string(all[i])["payload"])
	seen = all.size()
	return out

func _is(rows: Array, want: Array, what: String) -> void:
	var got := []
	for r in rows:
		got.append("%s %s%s" % [r["id"], r["event"], "" if not r.has("completed") else (" done" if r["completed"] else " left")])
	var pairs := true
	for i in range(rows.size()):
		if rows[i]["event"] == "ended":
			pairs = pairs and i > 0 and rows[i]["visit"] == rows[i - 1]["visit"] and rows[i - 1]["event"] == "opened"
	_expect(got == want and pairs, "%s: %s" % [what, got])

func _run() -> void:
	var ses = root.get_node("Session")
	ses.pre_done = true
	ses.share_log = true
	var m = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	await process_frame
	_new_rows()
	m.start_lesson(1, 0)
	_is(_new_rows(), ["p1_slide opened"], "opening a lesson")
	m.show_menu()
	_left("p1_slide")
	m.start_lesson(1, 0)
	m.current._restart()
	_is(_new_rows(), ["p1_slide opened"], "restarting part way is the same go")
	m.current.step_i = m.current._steps().size() - 1
	m.current._advance_step()
	_left("p1_slide", true)
	m.current._restart()
	_is(_new_rows(), ["p1_slide opened"], "restarting after finishing is a new go")
	m.start_lesson(1, 1)
	var r := _new_rows()
	_expect(r.size() == 2 and r[0]["event"] == "ended" and r[0]["id"] == "p1_slide" and r[1]["event"] == "opened" and r[0]["visit"] != r[1]["visit"], "going to the next lesson ends one and opens the other")
	m.show_sandbox()
	r = _new_rows()
	_expect(r.size() == 2 and r[1]["id"] == "sandbox" and r[1]["event"] == "opened", "the sandbox")
	m.show_menu()
	_new_rows()
	m.show_basics()
	r = _new_rows()
	_expect(r.size() == 1 and r[0]["type"] == "basics" and r[0]["event"] == "opened", "a basics idea")
	m.show_menu()
	_new_rows()
	m.show_hunt()
	m.current.start_round()
	r = _new_rows()
	_expect(r.size() == 1 and r[0]["type"] == "final_game" and r[0]["event"] == "opened", "the final game")
	m.show_menu()
	r = _new_rows()
	_expect(r.size() == 1 and r[0]["event"] == "ended" and not r[0]["completed"], "leaving the final game")
	ses.share_log = false
	m.start_lesson(1, 0)
	m.show_menu()
	m.show_hunt()
	m.current.start_round()
	m.show_menu()
	_expect(_new_rows().is_empty(), "nothing is logged with the box unticked")
	print("failures: ", fails)
	quit(1 if fails > 0 else 0)

func _left(id: String, finished := false) -> void:
	var r := _new_rows()
	_expect(r.size() == 1 and r[0]["id"] == id and r[0]["event"] == "ended" and r[0]["completed"] == finished and r[0]["visit"] == UIScript.visit, "%s %s" % [id, "finished" if finished else "left"])

const UIScript := preload("res://scripts/ui.gd")
