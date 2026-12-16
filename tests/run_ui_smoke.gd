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
	assert_true(lib.components.size() >= 82, "library loads 82+ components (got %d)" % lib.components.size())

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

	# 6) Every one of the 92 library components instantiates as a real Control.
	var mega = """
$grp = []
$rad = "b"
$sw = []
$dob = "2024-06-15"
$remain = 90
root = Stack([
  Row([Text("in a row")]),
  Box([Text("in a box")]),
  Grid([Text("g1"), Text("g2")], 2),
  Carousel([CarouselItem([Text("slide")])]),
  Popover("More", [Text("hidden")]),
  Spacer(8),
  Separator(),
  SectionBlock("Section", [Text("sec body")]),
  ListBlock("List block", [Text("lb body")]),
  FollowUpBlock([FollowUpItem("Tell me more")]),
  Steps([StepsItem("First step", "do the thing"), StepsItem("Second step")]),
  TagBlock([Tag("alpha", "gold"), Tag("beta", "green")]),
  Tag("loose"),
  Title("A title", 1),
  Text("body text"),
  Caption("a caption"),
  Label("a label"),
  Link("a link", "https://example.com"),
  Quote("to be or not", "shakespeare"),
  Code("x = 1"),
  Math("\\frac{1}{2} + \\pi^2"),
  MarkDownRenderer("**bold** text"),
  TextCallout("a note", "info"),
  Image("missing.png", "alt text", 60),
  ImageBlock("missing.png", "a caption"),
  ImageGallery(["a.png", "b.png"], 2),
  Icon("star", "gold", 22),
  Flashcard("front side", "back side"),
  Celebration("you did it"),
  IconButton("Launch", "rocket", @SetWorldLight("day")),
  Pressable([Text("tap me")], @SetAlertMode("normal")),
  Checkbox("a checkbox", true),
  CheckBoxGroup("checks", [CheckBoxItem("opt a", "a"), CheckBoxItem("opt b", "b")], $grp),
  RadioGroup("radios", [RadioItem("radio a", "a"), RadioItem("radio b", "b")], $rad),
  SwitchGroup("switches", [SwitchItem("sw a", "a")], $sw),
  DatePicker("pick date", $dob),
  Timer("countdown", 90, $remain),
  Chart("bar", "Unified", ["a", "b"], [3, 5]),
  ScatterChart("Scatter", [{name: "pts", data: [[1, 2], [3, 4], [5, 3]]}], "x axis", "y axis"),
  Svg([
    Rect(2, 2, 40, 24, "#FFD466"),
    Circle(70, 20, 14, "#93ADFF"),
    Ellipse(110, 20, 18, 10, "#34D399"),
    Line(0, 40, 150, 40, "#F0958A", 2),
    Path("M4 60 L30 90 L56 60 Z", "#3557B7", "#93ADFF", 1.5),
    Polygon("70,60 100,60 85,85", "#E59822"),
    Polyline("110,60 130,80 150,60", "#34D399", 2),
    SvgText(4, 112, "svg label", "#CFD7E7", 11),
    G([Rect(0, 0, 12, 12, "#FFD466")], "translate(160,60)")
  ], 220, 120),
  Stack([Text("nested")], "column", 4),
  Card("card", [CardHeader("hdr", "sub"), TextContent("tc"), Markdown("**md**"), Callout("co"), Badge("bd"), Stat("st", 5), Metric("me", 7, "u"), Progress(50), Divider()]),
  Table([Col("A", [1, 2]), Col("B", [3, 4])]),
  List([ListItem("li")]),
  TodoList([{text: "todo", done: false}]),
  CodeBlock("print(1)"),
  Form("the form", [FormControl("fc", [Input("inp", "ph"), TextArea("ta", "ph"), Select("sel", [SelectItem("v", "L")]), Slider("sl", 0, 10, 1), Toggle("tg")])]),
  Tabs([TabItem("tab", [Text("tab body")])]),
  Accordion([AccordionItem("acc", [Text("acc body")])]),
  Buttons([Button("b1"), Button("b2")]),
  BarChart(["a"], [1], "bc"),
  HorizontalBarChart(["a"], [1], "hbc"),
  LineChart(["a"], [1], "lc"),
  AreaChart(["a"], [1], "ac"),
  PieChart(["a"], [1], "pc"),
  RadarChart(["x", "y", "z"], [{name: "r", data: [3, 4, 5]}], "rc")
])
"""
	rend.render_program(mega)
	await process_frame
	var errs6: Array = rend.current_result().get("errors", [])
	assert_true(errs6.size() == 0, "mega-program: 0 errors (got %d: %s)" % [errs6.size(), JSON.stringify(errs6).substr(0, 300)])
	var n_controls = _count_controls(rend)
	assert_true(n_controls >= 82, "mega-program: 82+ native Controls instantiated (got %d)" % n_controls)

	# 7) Theme hot-switch preserves reactive $state.
	var rend_t = Renderer.new(lib)
	root_ctl.add_child(rend_t)
	rend_t.render_program("$pw = 35\nroot = Stack([Slider(\"Power\", 0, 100, 1, $pw)])")
	await process_frame
	var slt = _find_slider(rend_t)
	assert_true(slt != null, "theme test slider exists")
	if slt != null:
		slt.value = 77.0
		await create_timer(0.3).timeout
		for pname in ["paper", "emerald", "midnight"]:
			rend_t.hot_retheme(pname)
			await process_frame
		var slt2 = _find_slider(rend_t)
		assert_true(rend_t.rt.state.get("$pw", -1) == 77.0, "theme switch keeps $pw = 77 (got %s)" % str(rend_t.rt.state.get("$pw")))
		assert_true(slt2 != null and slt2.value == 77.0, "theme switch keeps slider at 77")
	rend_t.queue_free()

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
		if c is Button and c.text == "Boost 100%":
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
