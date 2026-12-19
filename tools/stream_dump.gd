extends SceneTree

## Dumps normalized per-prefix streaming-parse facts as JSONL to stdout.
## Compared against @openuidev/lang-core by tools/stream_equality.mjs.
##
##   Godot --headless --path . --script res://tools/stream_dump.gd -- <files...>

const Parser := preload("res://addons/openui/core/openui_parser.gd")
const Evaluator := preload("res://addons/openui/core/openui_evaluator.gd")
const Library := preload("res://addons/openui/core/openui_library.gd")

const CHUNK := 7


func _initialize() -> void:
	var args = OS.get_cmdline_user_args()
	var width = 3 if OS.get_environment("OPENUI_DUMP_CHUNK") == "3" else CHUNK
	var fixture_lib = Library.load_from_file("res://tests/fixtures/1.0/library.json")
	var std_lib = Library.load_from_file("res://addons/openui/spec/standard_library.json")
	for path in args:
		var lib = std_lib if path.begins_with("res://demo/") else fixture_lib
		var f = FileAccess.open(path, FileAccess.READ)
		if f == null:
			continue
		var text = f.get_as_text()
		var parser = Parser.new(lib)
		var pos = 0
		var chunks: Array = []
		if path.ends_with("/chunks.json"):
			chunks = JSON.parse_string(text)
		else:
			for offset in range(0, text.length(), width):
				chunks.append(text.substr(offset, width))
		for chunk in chunks:
			pos += chunk.length()
			var prog = parser.push_chunk(chunk)
			_emit(path, pos, prog, lib, false)
		var final_prog = parser.end_stream()
		_emit(path, pos, final_prog, lib, true)
	print("DUMP_DONE")
	quit()


func _emit(path: String, prefix: int, prog: Dictionary, lib, final: bool) -> void:
	var e = Evaluator.new(lib)
	var out = e.evaluate(prog, {"streaming": not final})
	var codes: Array = []
	for er in out.get("errors", []):
		codes.append(str(er.get("code")))
	codes.sort()
	var unres: Array = out.get("unresolved", []).duplicate()
	unres.sort()
	var orph: Array = out.get("orphans", []).duplicate()
	orph.sort()
	var tree_types: Array = []
	var entry: String = out.get("entry", "")
	var root_v = out.get("tree_values", {}).get(entry)
	if typeof(root_v) == TYPE_DICTIONARY and root_v.get("__comp", false):
		_walk_types(root_v, tree_types)
	print(JSON.stringify({
		"file": path,
		"prefix": prefix,
		"final": final,
		"stmts": prog["statement_count"],
		"incomplete": out.get("incomplete", false),
		"unresolved": unres,
		"orphaned": orph,
		"errors": codes,
		"has_root": root_v != null,
		"published_root": out.get("root") != null,
		"tree": tree_types,
	}))


func _walk_types(comp: Dictionary, out: Array) -> void:
	out.append(str(comp.get("type", "?")))
	for pv in comp.get("props", {}).values():
		if typeof(pv) == TYPE_DICTIONARY and pv.get("__comp", false):
			_walk_types(pv, out)
		elif typeof(pv) == TYPE_ARRAY:
			for e in pv:
				if typeof(e) == TYPE_DICTIONARY and e.get("__comp", false):
					_walk_types(e, out)
