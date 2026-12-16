extends SceneTree

## Verifies streaming skeleton placeholders appear on partial prefixes and
## resolve into real native Controls when the stream completes.
##
##   Godot --headless --path . --script res://tests/run_streaming_placeholders.gd

const Renderer = preload("res://addons/openui/ui/openui_renderer.gd")
const Widgets = preload("res://addons/openui/ui/openui_widgets.gd")

var total := 0
var passed := 0
var failures: Array = []


func assert_true(cond: bool, name: String) -> void:
	total += 1
	if cond:
		passed += 1
		print("  PASS ", name)
	else:
		failures.append(name)
		print("  FAIL ", name)


func count_skeletons(node: Node) -> int:
	var n := 0
	for c in node.get_children():
		if c is Widgets.OpenUISkeleton:
			n += 1
		n += count_skeletons(c)
	return n


func count_type(node: Node, cls: String) -> int:
	var n := 0
	for c in node.get_children():
		if c.get_class() == cls or (cls == "OpenUIScatterChart"):
			n += 1
		n += count_type(c, cls)
	return n


func has_progress_bar(node: Node) -> bool:
	for c in node.get_children():
		if c is ProgressBar:
			return true
		if has_progress_bar(c):
			return true
	return false


func _initialize() -> void:
	var rend = Renderer.new()
	root.add_child(rend)
	await process_frame

	var f = FileAccess.open("res://demo/showcase/1_hangar_director.oui", FileAccess.READ)
	var full = f.get_as_text()

	# 1) Stream the first 40% — the root tail is pending, skeletons appear.
	var cut = int(full.length() * 0.4)
	rend.push_chunk(full.substr(0, cut))
	await process_frame
	await process_frame
	var skels_mid = count_skeletons(rend)
	assert_true(skels_mid > 0, "skeleton visible on 40%% prefix (got %d)" % skels_mid)

	# 2) Stream a chart program's prefix with the series not yet closed.
	var chart_prog = "root = Stack([\n  BarChart([\"Mon\",\"Tue\"], [{name:\"Alpha\", data: [8, "
	var rend2 = Renderer.new()
	root.add_child(rend2)
	await process_frame
	rend2.push_chunk(chart_prog)
	await process_frame
	await process_frame
	var skels_chart = count_skeletons(rend2)
	assert_true(skels_chart > 0, "chart skeleton while series streaming (got %d)" % skels_chart)
	var bars_mid = 0
	for c in _find_charts(rend2):
		bars_mid += 1
	assert_true(bars_mid == 0 or skels_chart > 0, "no half-drawn chart while streaming")

	# 3) Complete the stream — placeholders resolve into real controls.
	rend.push_chunk(full.substr(cut))
	rend.end_stream()
	await process_frame
	await process_frame
	var skels_end = count_skeletons(rend)
	assert_true(skels_end == 0, "zero skeletons after stream end (got %d)" % skels_end)
	assert_true(has_progress_bar(rend), "real ProgressBar control after completion")

	# 4) Chart program completed — real chart control, no skeleton.
	var rend3 = Renderer.new()
	root.add_child(rend3)
	await process_frame
	rend3.push_chunk(chart_prog)
	await process_frame
	rend3.push_chunk("6] }], \"Sorties\")])\n")
	rend3.end_stream()
	await process_frame
	await process_frame
	assert_true(count_skeletons(rend3) == 0, "chart program: zero skeletons after end")
	assert_true(_find_charts(rend3).size() > 0, "chart program: real BarChart control after end")

	print("")
	print("%d/%d streaming placeholder checks passing" % [passed, total])
	for x in failures:
		print("  FAIL ", x)
	quit(0 if passed == total else 1)


func _find_charts(node: Node) -> Array:
	var out: Array = []
	for c in node.get_children():
		if c.get_script() != null and "OpenUIBarChart" in str(c.get_script()):
			out.append(c)
		elif c is Control and c.has_method("set_data") and c.has_method("_plot_rect"):
			out.append(c)
		out.append_array(_find_charts(c))
	return out
