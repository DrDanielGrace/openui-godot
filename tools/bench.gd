extends SceneTree

## Main-thread streaming benchmark: measures per-push parse+evaluate ms while
## streaming generated programs in 7-byte chunks, plus renderer reconcile cost.
##
##   Godot --headless --path . --script res://tools/bench.gd

const Parser := preload("res://addons/openui/core/openui_parser.gd")
const Evaluator := preload("res://addons/openui/core/openui_evaluator.gd")
const Library := preload("res://addons/openui/core/openui_library.gd")
const Renderer := preload("res://addons/openui/ui/openui_renderer.gd")

const CHUNK := 35


func _gen_program(nstmts: int) -> String:
	var lines: Array = []
	var refs: Array = []
	for i in range(nstmts):
		lines.append("s%d = Text(\"Row %d: \" + str(%d * 7 + 3), \"body\")" % [i, i, i])
		refs.append("s%d" % i)
	lines.append("root = Stack([%s])" % ", ".join(refs))
	return "\n".join(lines) + "\n"


func _percentile(sorted_arr: Array, q: float) -> float:
	var idx := int(ceil(q * sorted_arr.size())) - 1
	return sorted_arr[clampi(idx, 0, sorted_arr.size() - 1)]


func _bench(nstmts: int, lib) -> Dictionary:
	var text := _gen_program(nstmts)
	var parser = Parser.new(lib)
	var parse_times: Array = []
	var eval_times: Array = []
	var pos := 0
	while pos < text.length():
		var nxt: int = mini(pos + CHUNK, text.length())
		var t0 := Time.get_ticks_usec()
		var prog = parser.push_chunk(text.substr(pos, nxt - pos))
		var t1 := Time.get_ticks_usec()
		var e = Evaluator.new(lib)
		e.evaluate(prog, {"streaming": true})
		var t2 := Time.get_ticks_usec()
		parse_times.append((t1 - t0) / 1000.0)
		eval_times.append((t2 - t1) / 1000.0)
		pos = nxt
	var prog = parser.end_stream()
	# Renderer reconcile of the final tree (headless Control build).
	var renderer = Renderer.new()
	var t3 := Time.get_ticks_usec()
	renderer.render_program(text)
	var t4 := Time.get_ticks_usec()
	renderer.free()
	parse_times.sort()
	eval_times.sort()
	var total: float = 0.0
	for t in parse_times:
		total += t
	return {
		"statements": nstmts,
		"bytes": text.length(),
		"pushes": parse_times.size(),
		"parse_p50": _percentile(parse_times, 0.5),
		"parse_p95": _percentile(parse_times, 0.95),
		"parse_max": parse_times[parse_times.size() - 1],
		"eval_p50": _percentile(eval_times, 0.5),
		"eval_p95": _percentile(eval_times, 0.95),
		"eval_max": eval_times[eval_times.size() - 1],
		"render_ms": (t4 - t3) / 1000.0,
		"total_parse_ms": total,
	}


func _initialize() -> void:
	var lib = Library.load_from_file("res://addons/openui/spec/standard_library.json")
	print("bench_mode,statements,bytes,pushes,parse_p50,parse_p95,parse_max,eval_p50,eval_p95,eval_max,render_ms")
	for n in [200, 1000]:
		var r = _bench(n, lib)
		print("stream,%d,%d,%d,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.2f" % [
			r["statements"], r["bytes"], r["pushes"],
			r["parse_p50"], r["parse_p95"], r["parse_max"],
			r["eval_p50"], r["eval_p95"], r["eval_max"], r["render_ms"]])
	print("BENCH_DONE")
	quit()
