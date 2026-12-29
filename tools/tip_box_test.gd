extends SceneTree
## Turns Labels on in the sandbox and every lesson, and checks the tip box is allowed only where
## finding or following the tip is not the task.
##   Godot --headless --path . --script res://tools/tip_box_test.gd

const Sandbox = preload("res://scripts/sandbox.gd")
const DataLoader = preload("res://scripts/data_loader.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var cfg = DataLoader.load_json("res://data/sandbox.json")
	var fails := 0
	var all := [["", {}]]
	for p in DataLoader.load_json("res://data/lessons.json")["packages"]:
		for l in p["lessons"]:
			if l.has("steps") or l.has("follow"):
				all.append([str(l["title"]), l])
	for it in all:
		var s = Sandbox.new()
		s.setup(cfg, it[1])
		root.add_child(s)
		await process_frame
		s._toggle_labels()
		var t: String = it[0]
		var want: bool = not (t.begins_with("5.") or t.begins_with("6.") or t.begins_with("4.3") or t.begins_with("7.2") or t.begins_with("7.3") or t.begins_with("7.4"))
		if s.img.show_tip != want:
			fails += 1
		print("ok   " if s.img.show_tip == want else "FAIL ", t if t != "" else "sandbox", " tip box ", s.img.show_tip)
		s.queue_free()
		await process_frame
	print("failures: ", fails)
	quit(1 if fails > 0 else 0)
