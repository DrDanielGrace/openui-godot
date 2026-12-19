extends "res://tools/stream_dump.gd"

## Replay the very same strings at the end of ASCII word runs. This is a
## sampling heuristic, not a language tokenizer.
func _initialize() -> void:
	var fixtures = Library.load_from_file("res://tests/fixtures/1.0/library.json")
	var standard = Library.load_from_file("res://addons/openui/spec/standard_library.json")
	var plan = JSON.parse_string(FileAccess.get_file_as_string("res://.streamscope/word-plan.json"))
	for item in plan:
		var path = "res://" + item.file
		var lib = standard if path.begins_with("res://demo/") else fixtures
		var parser = Parser.new(lib)
		var pos = 0
		for chunk in item.chunks:
			pos += chunk.length()
			_emit(path, pos, parser.push_chunk(chunk), lib, false)
		_emit(path, pos, parser.end_stream(), lib, true)
	print("DUMP_DONE")
	quit()
