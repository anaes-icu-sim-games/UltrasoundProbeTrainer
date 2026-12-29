extends Node
## Autoload "Session": the anonymous code, the log of what is used, and sending feedback.
## Adapted from the perc trache trainer.
##   - The only identifier is a random code made on this device. No names, logins or IP addresses, and
##     never the name typed for the top ten.
##   - Web version: records wait in user://outbox.json until the feedback server named in
##     feedback_config.json (next to index.html) accepts them.
##   - Anywhere else (the Godot editor, a desktop build): nothing is sent. Records go to
##     user://feedback_local.jsonl on this computer.

const SESSION_FILE := "user://session.json"
const OUTBOX_FILE := "user://outbox.json"
const LOCAL_FILE := "user://feedback_local.jsonl"
const CODE_CHARS := "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
const OUTBOX_MAX := 300

var config: Dictionary = {}
var code := ""
var pre_done := false
## False when the person unticked the log. Feedback they choose to send still goes.
var share_log := true
var level = null
var confidence = null
var outbox: Array = []
var _http: HTTPRequest
var _sending := false
var _endpoint := ""

func _ready() -> void:
	var f := FileAccess.open("res://data/feedback.json", FileAccess.READ)
	var d = JSON.parse_string(f.get_as_text()) if f != null else null
	if d is Dictionary:
		config = d
	else:
		push_error("Could not load res://data/feedback.json; feedback is switched off.")
	_load_session()
	d = _read(OUTBOX_FILE)
	if d is Array:
		outbox = d
	_http = HTTPRequest.new()
	_http.timeout = 10.0
	add_child(_http)
	_http.request_completed.connect(_on_sent)
	if OS.has_feature("web") and enabled():
		_find_server()

func enabled() -> bool:
	return not config.is_empty()

func _read(path: String):
	var f := FileAccess.open(path, FileAccess.READ)
	return JSON.parse_string(f.get_as_text()) if f != null else null

func _write(path: String, what) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(what))

## The address is in a small file beside the page, so it can be changed without exporting again.
func _find_server() -> void:
	var page = JavaScriptBridge.eval("new URL('feedback_config.json', window.location.href).href", true)
	if page == null:
		return
	var h := HTTPRequest.new()
	h.timeout = 8.0
	add_child(h)
	h.request_completed.connect(func(result: int, status: int, _h: PackedStringArray, body: PackedByteArray):
		if result == HTTPRequest.RESULT_SUCCESS and status == 200:
			var d = JSON.parse_string(body.get_string_from_utf8())
			var url := str(d.get("server_url", "")).strip_edges() if d is Dictionary else ""
			if url != "":
				_endpoint = url.trim_suffix("/") + str(config["meta"]["submit_path"])
		h.queue_free()
		_flush())
	h.request(str(page))

# ------------------------------------------------------------------ who

func _new_code() -> String:
	var bytes := Crypto.new().generate_random_bytes(8)
	var s := ""
	for i in range(8):
		s += CODE_CHARS[bytes[i] % CODE_CHARS.length()]
	return s.substr(0, 4) + "-" + s.substr(4, 4)

func _load_session() -> void:
	var d = _read(SESSION_FILE)
	if d is Dictionary and str(d.get("code", "")) != "":
		code = str(d["code"])
		pre_done = bool(d.get("pre_done", false))
		share_log = bool(d.get("share_log", true))
		level = d.get("level")
		confidence = d.get("confidence")
	else:
		start_new_person()

func _save_session() -> void:
	_write(SESSION_FILE, {"code": code, "pre_done": pre_done, "share_log": share_log, "level": level, "confidence": confidence})

## For a shared computer, when a different person sits down.
func start_new_person() -> void:
	code = _new_code()
	pre_done = false
	share_log = true
	level = null
	confidence = null
	_save_session()

# ------------------------------------------------------------------ recording

func save_pre(a_level, a_confidence, share: bool, skipped: bool) -> void:
	level = a_level
	confidence = a_confidence
	share_log = share
	pre_done = true
	_save_session()
	if share_log:
		_record("pre", {"skipped": skipped, "level": level, "confidence": confidence})

func save_post(payload: Dictionary) -> void:
	_record("post", payload.merged(_about()))

## One line of the log: something the person has used, and how it went.
func log_use(payload: Dictionary) -> void:
	# Nothing is stored until the person has seen the notice.
	if share_log and pre_done:
		_record("activity", payload.merged(_about()))

## Repeated on each record, so that one spreadsheet can compare novices with experienced users.
func _about() -> Dictionary:
	var sz := DisplayServer.window_get_size()
	return {"level": level, "confidence_before": confidence, "layout": "phone" if sz.y > sz.x else "computer",
		"touch": DisplayServer.is_touchscreen_available()}

func _record(kind: String, payload: Dictionary) -> void:
	if not enabled():
		return
	var rec := {
		"record_id": Crypto.new().generate_random_bytes(12).hex_encode(),
		"kind": kind,
		"session_code": code,
		"game_version": str(ProjectSettings.get_setting("application/config/version", "dev")),
		"platform": OS.get_name(),
		"client_time": Time.get_datetime_string_from_system(true),
		"payload": payload,
	}
	if not OS.has_feature("web"):
		var f := FileAccess.open(LOCAL_FILE, FileAccess.READ_WRITE if FileAccess.file_exists(LOCAL_FILE) else FileAccess.WRITE)
		if f != null:
			f.seek_end()
			f.store_line(JSON.stringify(rec))
		return
	outbox.append(rec)
	# With no server to be reached, let the oldest log lines go rather than fill the device.
	while outbox.size() > OUTBOX_MAX:
		outbox.remove_at(1 if _sending else 0)
	_write(OUTBOX_FILE, outbox)
	_flush()

# ------------------------------------------------------------------ sending

func _flush() -> void:
	if _sending or outbox.is_empty() or _endpoint == "":
		return
	_sending = _http.request(_endpoint, PackedStringArray(["Content-Type: application/json"]),
		HTTPClient.METHOD_POST, JSON.stringify(outbox[0])) == OK

func _on_sent(result: int, status: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	_sending = false
	# 400 and 413 mean the server will never take this one, so it must not block the rest. After any
	# other failure the records wait for the next one, or the next visit.
	if result == HTTPRequest.RESULT_SUCCESS and status in [200, 201, 400, 413]:
		outbox.pop_front()
		_write(OUTBOX_FILE, outbox)
		_flush()
