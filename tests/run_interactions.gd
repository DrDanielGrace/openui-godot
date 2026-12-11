extends SceneTree

## Level 2 conformance runner: mounts every interactions.json fixture through
## OpenUIRuntime and replays tool/click/type steps.
##
##   Godot --headless --path . --script res://tests/run_interactions.gd

const Library := preload("res://addons/openui/core/openui_library.gd")
const Runtime := preload("res://addons/openui/core/openui_runtime.gd")

const FIXTURES := "res://tests/fixtures/1.0"

var lib
var total := 0
var passed := 0
var failures: Array = []


func _init() -> void:
	lib = Library.load_from_file(FIXTURES + "/library.json")
	lib.register_function("Upper", func(args): return str(args[0]).to_upper() if args.size() > 0 else "")
	for area in ["state", "actions"]:
		_run_area(area)
	print("\n%d/%d Level 2 interaction fixtures passing" % [passed, total])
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
		if FileAccess.file_exists(base + "/interactions.json"):
			_run_case(base, area + "/" + case_name)


func _run_case(base: String, name: String) -> void:
	total += 1
	var spec: Dictionary = _read_json(base + "/interactions.json")
	var text := _read_text(base + "/input.oui")
	var rt = Runtime.new(lib)

	# Tool interactions before the first user interaction apply before mount.
	var steps: Array = spec.get("interactions", [])
	var i := 0
	while i < steps.size() and steps[i].has("tool"):
		rt.set_tool_result(str(steps[i]["tool"]), steps[i].get("result"))
		i += 1
	rt.mount(text)
	for j in range(i, steps.size()):
		var step: Dictionary = steps[j]
		if step.has("tool"):
			rt.set_tool_result(str(step["tool"]), step.get("result"))
		elif step.has("type"):
			rt.input_type(str(step["type"][0]), str(step["type"][1]))
		elif step.has("click"):
			rt.click(str(step["click"]))

	var expected: Dictionary = spec.get("expected", {})
	var why := ""
	if expected.has("events"):
		for k in range(expected["events"].size()):
			var want: Dictionary = expected["events"][k]
			if k >= rt.events.size():
				why = "events[%d] missing (got %s)" % [k, JSON.stringify(rt.events)]
				break
			var got: Dictionary = rt.events[k]
			for key in want.keys():
				var want_v = want[key]
				if key == "formName" and want_v == null and not got.has("formName"):
					continue
				if not _deep_eq(got.get(key), want_v):
					why = "events[%d].%s: got %s want %s" % [k, key, JSON.stringify(got.get(key)), JSON.stringify(want_v)]
					break
			if why != "":
				break
		if why == "" and rt.events.size() > expected["events"].size():
			why = "extra events: %s" % JSON.stringify(rt.events)
	if why == "" and expected.has("state"):
		for k in expected["state"].keys():
			if not _deep_eq(rt.state.get(k), expected["state"][k]):
				why = "state %s: got %s want %s" % [k, JSON.stringify(rt.state.get(k)), JSON.stringify(expected["state"][k])]
				break
	if why == "" and expected.has("toolCalls"):
		var want_calls: Array = expected["toolCalls"]
		if rt.tool_calls.size() != want_calls.size():
			why = "toolCalls count: got %s want %s" % [JSON.stringify(rt.tool_calls), JSON.stringify(want_calls)]
		else:
			for k in range(want_calls.size()):
				if rt.tool_calls[k].get("tool") != want_calls[k].get("tool") \
						or not _deep_eq(rt.tool_calls[k].get("args"), want_calls[k].get("args")):
					why = "toolCalls[%d]: got %s want %s" % [k, JSON.stringify(rt.tool_calls[k]), JSON.stringify(want_calls[k])]
					break
	if why == "":
		passed += 1
	else:
		failures.append([name, why])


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
	return JSON.parse_string(_read_text(path))


func _read_text(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_as_text() if f != null else ""
