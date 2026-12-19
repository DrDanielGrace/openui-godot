extends "res://tools/stream_dump.gd"

## Keep the same fact emitter as the pilot, but re-split even the four
## pre-chunked programs to exercise every single-character boundary.
func _initialize() -> void:
	var args = OS.get_cmdline_user_args()
	var width = int(args[0])
	assert(width in [1, 2, 4, 5])
	var fixtures = Library.load_from_file("res://tests/fixtures/1.0/library.json")
	var standard = Library.load_from_file("res://addons/openui/spec/standard_library.json")
	for path in args.slice(1):
		var lib = standard if path.begins_with("res://demo/") else fixtures
		var text = FileAccess.get_file_as_string(path)
		if path.ends_with("/chunks.json"):
			text = "".join(JSON.parse_string(text))
		var parser = Parser.new(lib)
		for pos in range(0, text.length(), width):
			var chunk = text.substr(pos, width)
			_emit(path, pos + chunk.length(), parser.push_chunk(chunk), lib, false)
		_emit(path, text.length(), parser.end_stream(), lib, true)
	print("DUMP_DONE")
	quit()
