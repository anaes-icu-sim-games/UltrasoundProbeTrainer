extends RefCounted
## The final game's top ten, kept on this device only. Nothing is sent anywhere.

var file := ""
var rules: Dictionary
## Best first, each {"name", "score", "date"}.
var scores: Array = []
var last_name := ""

func _init(a_rules: Dictionary, a_file := "") -> void:
	rules = a_rules
	file = a_file if a_file != "" else str(rules["file"])
	var f := FileAccess.open(file, FileAccess.READ)
	if f == null:
		return
	var d = JSON.parse_string(f.get_as_text())
	if d is Dictionary:
		last_name = clean(str(d.get("last_name", "")))
		for e in d.get("scores", []):
			if e is Dictionary and e.has_all(["name", "score", "date"]):
				scores.append({"name": clean(str(e["name"])), "score": int(e["score"]), "date": str(e["date"])})

func made_up_name(rng: RandomNumberGenerator) -> String:
	var a: Array = rules["first"]
	var b: Array = rules["second"]
	return "%s %s %d" % [a[rng.randi() % a.size()], b[rng.randi() % b.size()], rng.randi_range(1, 99)]

## One line of ordinary text, no longer than the board allows.
func clean(text: String) -> String:
	var t := ""
	for ch in text:
		t += ch if ch.unicode_at(0) >= 32 and ch.unicode_at(0) != 127 else " "
	return t.strip_edges().left(int(rules["name_length"])).strip_edges()

## Would this score get on the board?
func makes_it(score: int) -> bool:
	return score > 0 and (scores.size() < int(rules["size"]) or score > int(scores[-1]["score"]))

## Adds a score and saves. Returns its place (0 = top), or -1 if it did not make the board.
## An equal score goes below the one that was there first.
func add(name: String, score: int) -> int:
	if not makes_it(score):
		return -1
	var at := 0
	while at < scores.size() and int(scores[at]["score"]) >= score:
		at += 1
	last_name = clean(name)
	scores.insert(at, {"name": last_name, "score": score, "date": Time.get_date_string_from_system()})
	scores.resize(mini(scores.size(), int(rules["size"])))
	var f := FileAccess.open(file, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"scores": scores, "last_name": last_name}, "\t"))
	return at
