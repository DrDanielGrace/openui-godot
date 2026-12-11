extends SceneTree

## Level 1 conformance runner: runs every program/streaming/editing/validation
## fixture under tests/fixtures/1.0 and exits 0 only at 100%.
##
##   Godot --headless --path . --script res://tests/run_conformance.gd

const Parser := preload("res://addons/openui/core/openui_parser.gd")
const Evaluator := preload("res://addons/openui/core/openui_evaluator.gd")
const Library := preload("res://addons/openui/core/openui_library.gd")

const FIXTURES := "res://tests/fixtures/1.0"

var lib
var parser
var total := 0
var passed := 0
var failures: Array = []


func _init() -> void:
	lib = Library.load_from_file(FIXTURES + "/library.json")
	lib.register_function("Upper", func(args): return str(args[0]).to_upper() if args.size() > 0 else "")
	parser = Parser.new(lib)
	for area in ["grammar", "entry", "errors", "evaluation", "state", "streaming", "actions", "editing"]:
		_run_area(area)
	print("\n%d/%d Level 1 conformance fixtures passing" % [passed, total])
	for f in failures:
		print("  FAIL %s: %s" % [f[0], f[1]])
	quit(0 if passed == total else 1)


func _run_area(area: String) -> void:
	var dir := DirAccess.open(FIXTURES + "/" + area)
	if dir == null:
		return
	var names := dir.get_directories()
	names.sort()
	for case_name in names:
		var base := "%s/%s/%s" % [FIXTURES, area, case_name]
		if FileAccess.file_exists(base + "/validation.json"):
			_run_validation(base, area + "/" + case_name)
			continue
		var expected = _read_json(base + "/expected.json")
		if expected == null:
			continue
		if FileAccess.file_exists(base + "/chunks.json"):
			_run_streaming(base, expected, area + "/" + case_name)
		elif FileAccess.file_exists(base + "/patch.oui"):
			_run_editing(base, expected, area + "/" + case_name)
		elif FileAccess.file_exists(base + "/input.oui"):
			_run_program(base + "/input.oui", expected, area + "/" + case_name)
		# roundtrip check
		if case_name.find("roundtrip") >= 0:
			_run_roundtrip(base, area + "/" + case_name)


func _run_program(input_path: String, expected: Dictionary, name: String) -> void:
	var text := _read_text(input_path)
	var got := _run_text(text)
	_check(name, got, expected)


func _run_streaming(base: String, expected: Dictionary, name: String) -> void:
	var chunks: Array = _read_json(base + "/chunks.json")
	# Streamed result after last chunk + end_stream.
	parser.reset_stream()
	var program = {}
	for c in chunks:
		program = parser.push_chunk(str(c))
	program = parser.end_stream()
	var got := _eval_program(program)
	_check(name + " (streamed)", got, expected)
	# Batch parse of the joined chunks must give the same result.
	var joined := ""
	for c in chunks:
		joined += str(c)
	var got2 := _run_text(joined)
	_check(name + " (batch-equiv)", got2, expected)
	if not _deep_eq(got, got2):
		total += 1
		failures.append([name + " (stream==batch)", "streamed result differs from batch"])


func _run_editing(base: String, expected: Dictionary, name: String) -> void:
	var current := _read_text(base + "/input.oui")
	var patch := _read_text(base + "/patch.oui")
	var merged = parser.merge_patch(current, patch)
	var program = parser.parse(merged, true)
	var got := _eval_program(program)
	got["statements"] = program["order"]
	_check(name, got, expected)


func _run_validation(base: String, name: String) -> void:
	var data: Dictionary = _read_json(base + "/validation.json")
	total += 1
	var bad := ""
	for i in range(data.get("cases", []).size()):
		var c: Dictionary = data["cases"][i]
		var ok: bool = Evaluator.check_rules(c["rules"], c["value"])
		if ok != c["valid"]:
			bad = "case %d rules=%s value=%s expected valid=%s got %s" % [
				i, JSON.stringify(c["rules"]), JSON.stringify(c["value"]), c["valid"], ok]
			break
	if bad == "":
		passed += 1
	else:
		failures.append([name, bad])


func _run_roundtrip(base: String, name: String) -> void:
	# serialize the rendered tree, parse again, expect the same root
	var text := _read_text(base + "/input.oui")
	var program = parser.parse(text, true)
	var ev = Evaluator.new(lib)
	var res = ev.evaluate(program)
	var root_v = res["tree_values"].get(res["entry"])
	if root_v == null:
		return
	var ser = parser.serialize_tree(root_v, program["stmts"], res["entry"])
	var got := _run_text(ser)
	var expected: Dictionary = _read_json(base + "/expected.json")
	total += 1
	if _deep_eq(got["root"], expected.get("root")):
		passed += 1
	else:
		failures.append([name + " (roundtrip-serialized)", "serialized: " + ser])


# ---------------------------------------------------------------------------

func _run_text(text: String) -> Dictionary:
	return _eval_program(parser.parse(text, true))


func _eval_program(program: Dictionary) -> Dictionary:
	var ev = Evaluator.new(lib)
	var res = ev.evaluate(program)
	return {
		"root": res["root"],
		"errors": res["errors"],
		"unresolved": res["unresolved"],
		"orphans": res["orphans"],
		"incomplete": res["incomplete"],
		"state": res["state"],
		"tree_values": res["tree_values"],
		"entry": res["entry"],
		"program": program,
	}


func _check(name: String, got: Dictionary, expected: Dictionary) -> void:
	total += 1
	var why := _diff(got, expected)
	if why == "":
		passed += 1
	else:
		failures.append([name, why])


func _diff(got: Dictionary, expected: Dictionary) -> String:
	if expected.has("root") and not _deep_eq(got["root"], expected["root"]):
		return "root: got %s want %s" % [JSON.stringify(got["root"]), JSON.stringify(expected["root"])]
	if expected.has("errors"):
		var why = _errors_diff(got["errors"], expected["errors"])
		if why != "":
			return why
	if expected.has("unresolved") and not _set_eq(got["unresolved"], expected["unresolved"]):
		return "unresolved: got %s want %s" % [JSON.stringify(got["unresolved"]), JSON.stringify(expected["unresolved"])]
	if expected.has("orphans") and not _set_eq(got["orphans"], expected["orphans"]):
		return "orphans: got %s want %s" % [JSON.stringify(got["orphans"]), JSON.stringify(expected["orphans"])]
	if expected.has("incomplete") and got["incomplete"] != expected["incomplete"]:
		return "incomplete: got %s want %s" % [got["incomplete"], expected["incomplete"]]
	if expected.has("state") and not _dict_eq(got["state"], expected["state"]):
		return "state: got %s want %s" % [JSON.stringify(got["state"]), JSON.stringify(expected["state"])]
	if expected.has("statements") and got.get("statements") != expected["statements"]:
		return "statements: got %s want %s" % [JSON.stringify(got.get("statements")), JSON.stringify(expected["statements"])]
	if expected.has("errorObjects"):
		for i in range(expected["errorObjects"].size()):
			var want: Dictionary = expected["errorObjects"][i]
			var matched := false
			for e in got["errors"]:
				var ok := true
				for k in want.keys():
					if e.get(k) != want[k]:
						ok = false
						break
				if ok:
					matched = true
					break
			if not matched:
				return "errorObjects[%d]: no error object matching %s in %s" % [
					i, JSON.stringify(want), JSON.stringify(got["errors"])]
	return ""


## errors compared as a multiset of {code, statementId}; a missing
## statementId in the expected entry matches any statement.
func _errors_diff(got_errors: Array, want_errors: Array) -> String:
	var remaining = got_errors.duplicate()
	for w in want_errors:
		var found := -1
		for i in range(remaining.size()):
			var e: Dictionary = remaining[i]
			if e.get("code") == w.get("code") \
					and (not w.has("statementId") or e.get("statementId") == w["statementId"]):
				found = i
				break
		if found < 0:
			return "errors: missing %s in %s" % [JSON.stringify(w), _err_summary(got_errors)]
		remaining.remove_at(found)
	if not remaining.is_empty():
		return "errors: unexpected %s" % _err_summary(remaining)
	return ""


func _err_summary(errs: Array) -> String:
	var parts: Array = []
	for e in errs:
		parts.append(JSON.stringify({"code": e.get("code"), "statementId": e.get("statementId")}))
	return "[" + ", ".join(parts) + "]"


func _set_eq(got: Array, want: Array) -> bool:
	if got.size() != want.size():
		return false
	for x in want:
		if not got.has(x):
			return false
	return true


func _dict_eq(got: Dictionary, want: Dictionary) -> bool:
	if got.size() != want.size():
		return false
	for k in want.keys():
		if not got.has(k) or not _deep_eq(got[k], want[k]):
			return false
	return true


static func _deep_eq(a: Variant, b: Variant) -> bool:
	if a == null or b == null:
		return a == null and b == null
	var ta := typeof(a)
	var tb := typeof(b)
	if (ta in [TYPE_INT, TYPE_FLOAT]) and (tb in [TYPE_INT, TYPE_FLOAT]):
		return float(a) == float(b)
	if ta != tb:
		return false
	match ta:
		TYPE_ARRAY:
			if a.size() != b.size():
				return false
			for i in range(a.size()):
				if not _deep_eq(a[i], b[i]):
					return false
			return true
		TYPE_DICTIONARY:
			if a.size() != b.size():
				return false
			for k in a.keys():
				if not b.has(k) or not _deep_eq(a[k], b[k]):
					return false
			return true
	return a == b


func _read_json(path: String) -> Variant:
	var t := _read_text(path)
	return JSON.parse_string(t)


func _read_text(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_as_text() if f != null else ""
