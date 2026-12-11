extends SceneTree

## UI smoke test — verifies showcase programs parse clean, render real
## Controls (all 6 chart classes), $slider state propagates to world
## signals, and non-https URLs are blocked.

const Library = preload("res://addons/openui/core/openui_library.gd")
const Renderer = preload("res://addons/openui/ui/openui_renderer.gd")
const Charts = preload("res://addons/openui/ui/openui_charts.gd")

var lib
var checks = 0
var passed = 0


func _initialize() -> void:
	lib = Library.load_from_file("res://addons/openui/spec/standard_library.json")
	assert_true(lib.components.size() >= 30, "library loads 30+ components")

	var files = [
		"res://demo/showcase/1_hangar_director.oui",
		"res://demo/showcase/2_rpg_merchant.oui",
		"res://demo/showcase/3_charts_kitchensink.oui",
		"res://demo/showcase/4_ai_prompt.oui",
	]
	var programs = []
	for p in files:
		var f = FileAccess.open(p, FileAccess.READ)
		assert_true(f != null, "program exists: " + p)
		programs.append(f.get_as_text())

	# A renderer must live in the tree for Controls to build.
	var root_ctl = Control.new()
	root.add_child(root_ctl)
	var rend = Renderer.new(lib)
	root_ctl.add_child(rend)

	# 1) Every program parses + renders with zero errors.
	for i in range(programs.size()):
		rend.render_program(programs[i])
		await process_frame
		var errs: Array = rend.current_result().get("errors", [])
		assert_true(errs.size() == 0, "%s parses with 0 errors (got %d: %s)" % [
			files[i].get_file(), errs.size(), JSON.stringify(errs).substr(0, 200)])
		assert_true(_count_controls(rend) > 0, files[i].get_file() + " renders Controls")

	# 2) All 6 chart classes appear in the kitchen-sink render.
	rend.render_program(programs[2])
	await process_frame
	var found = {}
	_collect_charts(rend, found)
	for cn in ["OpenUIBarChart", "OpenUIHorizontalBarChart", "OpenUILineChart",
			"OpenUIAreaChart", "OpenUIPieChart", "OpenUIRadarChart"]:
		assert_true(found.get(cn, false), "chart renders: " + cn)

	# 3) $slider state -> world signal propagation.
	rend.render_program(programs[0])
	await process_frame
	var seen = {}
	rend.state_changed.connect(func(n, v): seen[n] = v)
	var slider = _find_slider(rend)
	assert_true(slider != null, "thruster slider exists")
	if slider != null:
		slider.value = 77.0
		await create_timer(0.3).timeout
		assert_true(seen.get("$thruster_power", -1) == 77.0, "$thruster_power propagates to 77 (seen: %s)" % str(seen))

	# 4) world_command fires for world-director actions.
	var cmds = []
	rend.world_command.connect(func(n, p): cmds.append(n))
	rend.render_program(programs[0])
	await process_frame
	var btn = _find_button_with_action(rend)
	assert_true(btn != null, "action button exists")
	if btn != null:
		btn.pressed.emit()
		await create_timer(0.05).timeout
		assert_true(cmds.size() > 0, "world_command emitted (got: %s)" % str(cmds))

	# 5) Non-https @OpenUrl is blocked.
	rend.render_program("""
root = Stack([
  Button("xss", @OpenUrl("javascript:alert(1)")),
  Button("file", @OpenUrl("file:///etc/passwd")),
  Button("ok", @OpenUrl("https://example.com"))
])
""")
	await process_frame
	var btns = []
	_collect_buttons(rend, btns)
	assert_true(btns.size() == 3, "3 url buttons render")
	for b in btns:
		if b.text != "ok":  # never actually open the real url in test
			b.pressed.emit()
	await create_timer(0.05).timeout
	assert_true(rend.blocked_urls.size() == 2, "javascript: and file: blocked (blocked: %s)" % str(rend.blocked_urls))

	print("")
	print("%d/%d UI smoke checks passing" % [passed, checks])
	quit(0 if passed == checks else 1)


func _collect_charts(node: Node, found: Dictionary) -> void:
	for c in node.get_children():
		if c is Charts.OpenUIBarChart:
			found["OpenUIBarChart"] = true
		elif c is Charts.OpenUIHorizontalBarChart:
			found["OpenUIHorizontalBarChart"] = true
		elif c is Charts.OpenUILineChart:
			found["OpenUILineChart"] = true
		elif c is Charts.OpenUIAreaChart:
			found["OpenUIAreaChart"] = true
		elif c is Charts.OpenUIPieChart:
			found["OpenUIPieChart"] = true
		elif c is Charts.OpenUIRadarChart:
			found["OpenUIRadarChart"] = true
		_collect_charts(c, found)


func _find_slider(node: Node) -> HSlider:
	for c in node.get_children():
		if c is HSlider and c.max_value == 100.0:
			return c
		var r = _find_slider(c)
		if r != null:
			return r
	return null


func _find_button_with_action(node: Node) -> Button:
	for c in node.get_children():
		if c is Button and c.text == "Ignite 100%":
			return c
		var r = _find_button_with_action(c)
		if r != null:
			return r
	return null


func _collect_buttons(node: Node, out: Array) -> void:
	for c in node.get_children():
		if c is Button:
			out.append(c)
		_collect_buttons(c, out)


func assert_true(cond: bool, label: String) -> void:
	checks += 1
	if cond:
		passed += 1
		print("  PASS  " + label)
	else:
		print("  FAIL  " + label)


func _count_controls(node: Node) -> int:
	var n = 0
	for c in node.get_children():
		if c is Control:
			n += 1
		n += _count_controls(c)
	return n
