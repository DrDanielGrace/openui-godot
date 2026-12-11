class_name OpenUIRenderer
extends VBoxContainer

## Renders an evaluated OpenUI program into native Godot 4 Controls.
## Works in any 2D Control tree or inside a SubViewport (OpenUIWorldScreen3D).

signal host_event(event: Dictionary)
signal parse_updated(stats: Dictionary)
signal world_command(command_name: String, params: Dictionary)
signal state_changed(state_name: String, value: Variant)
signal program_rendered()

const Library = preload("res://addons/openui/core/openui_library.gd")
const Runtime = preload("res://addons/openui/core/openui_runtime.gd")
const Charts = preload("res://addons/openui/ui/openui_charts.gd")
const UITheme = preload("res://addons/openui/ui/openui_theme.gd")

var lib
var rt
var streaming = false
var blocked_urls: Array = []
var _prev_state = {}
var _rebuilding = false
var _rebuild_queued = false
var _debounce: Timer


func _init(library = null) -> void:
	lib = library if library != null else _default_library()
	rt = Runtime.new(lib)
	rt.host_event.connect(_on_rt_event)
	add_theme_constant_override("separation", 10)
	size_flags_vertical = Control.SIZE_EXPAND_FILL


static func _default_library():
	return Library.load_from_file("res://addons/openui/spec/standard_library.json")


func _ready() -> void:
	if theme == null:
		theme = UITheme.build()
	_debounce = Timer.new()
	_debounce.one_shot = true
	_debounce.wait_time = 0.15
	_debounce.timeout.connect(_rebuild_now)
	add_child(_debounce)
	if _rebuild_queued:
		call_deferred("_rebuild_now")


func reset() -> void:
	rt = Runtime.new(lib)
	rt.host_event.connect(_on_rt_event)
	_prev_state = {}
	_clear_children()


func _clear_children() -> void:
	for c in get_children():
		if c != _debounce:
			remove_child(c)
			c.queue_free()


# ---------------------------------------------------------------------------
# Entry points
# ---------------------------------------------------------------------------

func render_program(text: String) -> void:
	rt.mount(text)
	_rebuild_now()


func push_chunk(chunk: String) -> void:
	streaming = true
	rt.stream_chunk(chunk)
	_rebuild_now()


func end_stream() -> void:
	streaming = false
	rt.stream_end()
	_rebuild_now()


func current_result() -> Dictionary:
	return rt.result


# ---------------------------------------------------------------------------
# Rebuild
# ---------------------------------------------------------------------------

func _schedule_rebuild() -> void:
	if _debounce != null:
		_debounce.start()
	else:
		_rebuild_queued = true


func _rebuild_now() -> void:
	if _rebuilding or not is_inside_tree():
		_rebuild_queued = true
		return
	_rebuilding = true
	_rebuild_queued = false
	var t0 = Time.get_ticks_msec()
	_clear_children()
	var entry: String = rt.result.get("entry", "")
	var root_v = rt.result.get("tree_values", {}).get(entry)
	if typeof(root_v) == TYPE_DICTIONARY and root_v.get("__comp", false):
		var node = _build(root_v)
		if node != null:
			add_child(node)
	# Errors line.
	var errs: Array = rt.result.get("errors", [])
	if errs.size() > 0:
		var el = Label.new()
		el.text = "⚠ " + str(errs.size()) + " error(s): " + ", ".join(
			errs.map(func(e): return str(e.get("code"))))
		el.add_theme_color_override("font_color", UITheme.DANGER)
		el.add_theme_font_size_override("font_size", 11)
		add_child(el)
	var ms = Time.get_ticks_msec() - t0
	parse_updated.emit({
		"statements": rt.program.get("order", []).size(),
		"errors": errs.size(),
		"incomplete": rt.result.get("incomplete", false),
		"render_ms": ms,
		"streaming": streaming,
	})
	_diff_state()
	_rebuilding = false
	program_rendered.emit()
	if _rebuild_queued:
		call_deferred("_rebuild_now")


func _diff_state() -> void:
	for k in rt.state.keys():
		if not _prev_state.has(k) or _prev_state[k] != rt.state[k]:
			state_changed.emit(k, rt.state[k])
	_prev_state = rt.state.duplicate(true)


func _on_rt_event(e: Dictionary) -> void:
	host_event.emit(e)
	match str(e.get("type")):
		"open_url":
			var url = str(e.get("params", {}).get("url", ""))
			if url.begins_with("https://"):
				OS.shell_open(url)
			else:
				blocked_urls.append(url)
				push_warning("OpenUI: blocked non-https url: " + url)
		_:
			var t = str(e.get("type"))
			if lib != null and lib.action_names.has(t):
				world_command.emit(t, e.get("params", {}))


# ---------------------------------------------------------------------------
# Component tree -> Control tree
# ---------------------------------------------------------------------------

func _build(comp: Dictionary) -> Control:
	var props: Dictionary = comp.get("props", {})
	match comp.get("type"):
		"Stack": return _stack(comp)
		"Card": return _card(comp)
		"CardHeader": return _card_header(props)
		"Tabs": return _tabs(comp)
		"Accordion": return _accordion(comp)
		"Divider":
			var d = HSeparator.new()
			d.custom_minimum_size.y = 8
			return d
		"TextContent": return _text_content(props)
		"Markdown": return _markdown(props)
		"Callout": return _callout(props)
		"Badge": return _badge(props)
		"Stat", "Metric": return _stat(props)
		"Progress": return _progress(props)
		"Table": return _table(comp)
		"List": return _list(comp)
		"TodoList": return _todo(props)
		"CodeBlock": return _code_block(props)
		"Form": return _form(comp)
		"FormControl": return _form_control(comp)
		"Input": return _input_field(comp, false)
		"TextArea": return _input_field(comp, true)
		"Select": return _select(comp)
		"Slider": return _slider(comp)
		"Toggle": return _toggle(comp)
		"Button": return _button(comp)
		"Buttons": return _buttons(comp)
		"BarChart", "HorizontalBarChart", "LineChart", "AreaChart", "PieChart", "RadarChart":
			return _chart(comp)
	return _unknown(comp)


static func _arr(v: Variant) -> Array:
	return v if v is Array else []


func _children_of(comp: Dictionary, prop = "children") -> Array:
	var out: Array = []
	for e in _arr(comp.get("props", {}).get(prop)):
		if typeof(e) == TYPE_DICTIONARY and e.get("__comp", false):
			var c = _build(e)
			if c != null:
				out.append(c)
	return out


func _stack(comp: Dictionary) -> Control:
	var dir = str(comp["props"].get("direction", "column"))
	var box: BoxContainer = HBoxContainer.new() if dir == "row" else VBoxContainer.new()
	box.add_theme_constant_override("separation", int(comp["props"].get("gap", 10)))
	for c in _children_of(comp):
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_child(c)
	return box


func _card(comp: Dictionary) -> Control:
	var props: Dictionary = comp["props"]
	var pc = PanelContainer.new()
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	pc.add_child(vb)
	if props.has("title") and str(props["title"]) != "":
		var t = Label.new()
		t.text = str(props["title"])
		t.add_theme_font_size_override("font_size", 16)
		t.add_theme_color_override("font_color", UITheme.TEXT)
		vb.add_child(t)
	for c in _children_of(comp):
		vb.add_child(c)
	return pc


func _card_header(props: Dictionary) -> Control:
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	var t = Label.new()
	t.text = str(props.get("title", ""))
	t.add_theme_font_size_override("font_size", 18)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(t)
	if props.has("subtitle"):
		var s = Label.new()
		s.text = str(props["subtitle"])
		s.add_theme_color_override("font_color", UITheme.MUTED)
		s.add_theme_font_size_override("font_size", 12)
		s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vb.add_child(s)
	return vb


func _tabs(comp: Dictionary) -> Control:
	var tc = TabContainer.new()
	tc.custom_minimum_size = Vector2(0, 240)
	for item in _arr(comp["props"].get("items")):
		if typeof(item) != TYPE_DICTIONARY or not item.get("__comp", false):
			continue
		var holder = ScrollContainer.new()
		holder.name = str(item["props"].get("label", "Tab"))
		var vb = VBoxContainer.new()
		vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vb.add_theme_constant_override("separation", 8)
		for c in _children_of(item):
			vb.add_child(c)
		holder.add_child(vb)
		tc.add_child(holder)
	return tc


func _accordion(comp: Dictionary) -> Control:
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	for item in _arr(comp["props"].get("items")):
		if typeof(item) != TYPE_DICTIONARY or not item.get("__comp", false):
			continue
		var section = VBoxContainer.new()
		var hdr = Button.new()
		var title = str(item["props"].get("title", ""))
		hdr.text = "▸ " + title
		hdr.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var body = VBoxContainer.new()
		body.visible = false
		body.add_theme_constant_override("separation", 6)
		for c in _children_of(item):
			body.add_child(c)
		hdr.pressed.connect(func():
			body.visible = not body.visible
			hdr.text = ("▾ " if body.visible else "▸ ") + title)
		section.add_child(hdr)
		section.add_child(body)
		vb.add_child(section)
	return vb


func _text_content(props: Dictionary) -> Control:
	var l = Label.new()
	l.text = str(props.get("text", ""))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	match str(props.get("variant", "body")):
		"heading":
			l.add_theme_font_size_override("font_size", 22)
			l.add_theme_color_override("font_color", UITheme.TEXT)
		"caption":
			l.add_theme_font_size_override("font_size", 11)
			l.add_theme_color_override("font_color", UITheme.MUTED)
		_:
			l.add_theme_color_override("font_color", UITheme.SECONDARY)
	return l


func _markdown(props: Dictionary) -> Control:
	var r = RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.text = _md_to_bbcode(str(props.get("text", "")))
	return r


func _md_to_bbcode(md: String) -> String:
	var out = md
	var lines = out.split("\n")
	var res: Array = []
	for line in lines:
		var l = line
		if l.begins_with("### "):
			l = "[b]" + l.substr(4) + "[/b]"
		elif l.begins_with("## "):
			l = "[b]" + l.substr(3) + "[/b]"
		elif l.begins_with("# "):
			l = "[font_size=20][b]" + l.substr(2) + "[/b][/font_size]"
		res.append(l)
	out = "\n".join(res)
	var re = RegEx.new()
	re.compile("\\*\\*(.+?)\\*\\*")
	out = re.sub(out, "[b]$1[/b]", true)
	re.compile("`([^`]+)`")
	out = re.sub(out, "[code]$1[/code]", true)
	return out


func _callout(props: Dictionary) -> Control:
	var kind = str(props.get("kind", "info"))
	var accent = UITheme.COBALT_HI
	match kind:
		"ok": accent = UITheme.EMERALD
		"warn": accent = UITheme.WARN
		"danger": accent = UITheme.DANGER
	var pc = PanelContainer.new()
	pc.add_theme_stylebox_override("panel", UITheme.accent_bar(accent))
	var l = Label.new()
	l.text = str(props.get("text", ""))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_color_override("font_color", UITheme.SECONDARY)
	pc.add_child(l)
	return pc


func _badge(props: Dictionary) -> Control:
	var col = UITheme.MUTED
	match str(props.get("color", "gray")):
		"green": col = UITheme.EMERALD
		"red": col = UITheme.DANGER
		"gold": col = UITheme.GOLD
		"cobalt": col = UITheme.COBALT_HI
	var pc = PanelContainer.new()
	var sb = UITheme.flat(Color(col, 0.14), 20, Color(col, 0.55), 1, false, 10)
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	pc.add_theme_stylebox_override("panel", sb)
	var l = Label.new()
	l.text = str(props.get("text", ""))
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", col)
	pc.add_child(l)
	return pc


func _stat(props: Dictionary) -> Control:
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var l = Label.new()
	l.text = str(props.get("label", ""))
	l.add_theme_color_override("font_color", UITheme.MUTED)
	l.add_theme_font_size_override("font_size", 11)
	l.clip_text = false
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(l)
	var v = Label.new()
	var unit = str(props.get("unit", ""))
	v.text = _fmt(props.get("value")) + (" " + unit if unit != "" else "")
	v.add_theme_font_size_override("font_size", 22)
	v.add_theme_color_override("font_color", UITheme.GOLD)
	v.clip_text = false
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(v)
	if props.has("delta"):
		var d = Label.new()
		d.text = _fmt(props["delta"])
		d.add_theme_font_size_override("font_size", 11)
		d.add_theme_color_override("font_color", UITheme.EMERALD)
		vb.add_child(d)
	return vb


func _progress(props: Dictionary) -> Control:
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	if props.has("label"):
		var l = Label.new()
		l.text = str(props["label"])
		l.add_theme_color_override("font_color", UITheme.MUTED)
		l.add_theme_font_size_override("font_size", 11)
		vb.add_child(l)
	var pb = ProgressBar.new()
	pb.min_value = 0
	pb.max_value = 100
	pb.value = float(props.get("value", 0))
	pb.show_percentage = true
	pb.custom_minimum_size.y = 18
	vb.add_child(pb)
	return vb


func _table(comp: Dictionary) -> Control:
	var cols: Array = _arr(comp["props"].get("columns"))
	var grid = GridContainer.new()
	grid.columns = max(1, cols.size())
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 4)
	var rows = 0
	for c in cols:
		rows = max(rows, _arr(c["props"].get("data")).size())
	for c in cols:
		var h = Label.new()
		h.text = str(c["props"].get("label", ""))
		h.add_theme_font_size_override("font_size", 11)
		h.add_theme_color_override("font_color", UITheme.GOLD)
		grid.add_child(h)
	for r in range(rows):
		for c in cols:
			var data: Array = _arr(c["props"].get("data"))
			var cell = Label.new()
			cell.text = _fmt(data[r]) if r < data.size() else ""
			cell.add_theme_color_override("font_color", UITheme.SECONDARY)
			cell.add_theme_font_size_override("font_size", 12)
			grid.add_child(cell)
	return grid


func _list(comp: Dictionary) -> Control:
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	for item in _arr(comp["props"].get("items")):
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var l = Label.new()
		var icon = str(item["props"].get("icon", "•"))
		l.text = icon + "  " + str(item["props"].get("text", ""))
		l.add_theme_color_override("font_color", UITheme.SECONDARY)
		vb.add_child(l)
	return vb


func _todo(props: Dictionary) -> Control:
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	for item in _arr(props.get("items")):
		var cb = CheckBox.new()
		if typeof(item) == TYPE_DICTIONARY:
			cb.text = str(item.get("text", ""))
			cb.button_pressed = item.get("done", false) == true
		else:
			cb.text = str(item)
		cb.disabled = false
		cb.add_theme_color_override("font_color", UITheme.SECONDARY)
		vb.add_child(cb)
	return vb


func _code_block(props: Dictionary) -> Control:
	var pc = PanelContainer.new()
	pc.add_theme_stylebox_override("panel", UITheme.flat(UITheme.INSET, 8, UITheme.BORDER, 1, false, 10))
	var r = RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	var code = str(props.get("code", ""))
	r.text = "[code][font_size=12]" + code.xml_escape() + "[/font_size][/code]"
	pc.add_child(r)
	return pc


func _form(comp: Dictionary) -> Control:
	var pc = PanelContainer.new()
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	pc.add_child(vb)
	for c in _children_of(comp):
		vb.add_child(c)
	return pc


func _form_control(comp: Dictionary) -> Control:
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	var l = Label.new()
	l.text = str(comp["props"].get("label", ""))
	l.add_theme_color_override("font_color", UITheme.MUTED)
	l.add_theme_font_size_override("font_size", 11)
	vb.add_child(l)
	for c in _children_of(comp):
		vb.add_child(c)
	return vb


func _input_field(comp: Dictionary, multiline: bool) -> Control:
	var props: Dictionary = comp["props"]
	var stmt = str(comp.get("__stmt", ""))
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	var l = Label.new()
	l.text = str(props.get("name", ""))
	l.add_theme_color_override("font_color", UITheme.MUTED)
	l.add_theme_font_size_override("font_size", 11)
	vb.add_child(l)
	var bound_val = _bound_value(props.get("value"))
	if multiline:
		var te = TextEdit.new()
		te.placeholder_text = str(props.get("placeholder", ""))
		te.custom_minimum_size.y = 28 * max(2, int(props.get("rows", 3)))
		te.text = str(bound_val) if bound_val != null else ""
		te.scroll_fit_content_height = true
		te.text_changed.connect(func():
			_apply_input(comp, stmt, te.text, true))
		vb.add_child(te)
	else:
		var le = LineEdit.new()
		le.placeholder_text = str(props.get("placeholder", ""))
		le.text = str(bound_val) if bound_val != null else ""
		le.text_changed.connect(func(t):
			_apply_input(comp, stmt, t, true))
		vb.add_child(le)
	return vb


func _select(comp: Dictionary) -> Control:
	var props: Dictionary = comp["props"]
	var stmt = str(comp.get("__stmt", ""))
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	var l = Label.new()
	l.text = str(props.get("name", ""))
	l.add_theme_color_override("font_color", UITheme.MUTED)
	l.add_theme_font_size_override("font_size", 11)
	vb.add_child(l)
	var ob = OptionButton.new()
	var current = str(_bound_value(props.get("value")))
	var sel = -1
	var values: Array = []
	var i = 0
	for item in _arr(props.get("items")):
		if typeof(item) == TYPE_DICTIONARY and item.get("__comp", false):
			var v = str(item["props"].get("value", ""))
			values.append(v)
			ob.add_item(str(item["props"].get("label", v)))
			if v == current:
				sel = i
			i += 1
	ob.selected = sel
	ob.item_selected.connect(func(idx):
		_apply_input(comp, stmt, values[idx], false))
	vb.add_child(ob)
	return vb


func _slider(comp: Dictionary) -> Control:
	var props: Dictionary = comp["props"]
	var stmt = str(comp.get("__stmt", ""))
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	var hb = HBoxContainer.new()
	var l = Label.new()
	l.text = str(props.get("name", ""))
	l.add_theme_color_override("font_color", UITheme.MUTED)
	l.add_theme_font_size_override("font_size", 11)
	hb.add_child(l)
	var val_lbl = Label.new()
	val_lbl.add_theme_color_override("font_color", UITheme.GOLD)
	val_lbl.add_theme_font_size_override("font_size", 11)
	hb.add_child(val_lbl)
	vb.add_child(hb)
	var sl = HSlider.new()
	sl.custom_minimum_size.y = 24
	sl.min_value = float(props.get("min", 0))
	sl.max_value = float(props.get("max", 100))
	sl.step = float(props.get("step", 1))
	var v = _bound_value(props.get("value"))
	sl.value = float(v) if v != null else sl.min_value
	val_lbl.text = _fmt(sl.value)
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.value_changed.connect(func(f):
		val_lbl.text = _fmt(f)
		_apply_input(comp, stmt, f, true))
	vb.add_child(sl)
	return vb


func _toggle(comp: Dictionary) -> Control:
	var props: Dictionary = comp["props"]
	var stmt = str(comp.get("__stmt", ""))
	var cb = CheckButton.new()
	cb.text = str(props.get("label", props.get("name", "")))
	cb.button_pressed = _bound_value(props.get("value")) == true
	cb.toggled.connect(func(on):
		_apply_input(comp, stmt, on, false))
	return cb


func _button(comp: Dictionary) -> Control:
	var props: Dictionary = comp["props"]
	var stmt = str(comp.get("__stmt", ""))
	var b = Button.new()
	b.text = str(props.get("label", "Button"))
	var variant = str(props.get("variant", "secondary"))
	match variant:
		"primary":
			b.add_theme_stylebox_override("normal", UITheme.flat(UITheme.COBALT, 9, UITheme.COBALT_HI, 1, false, 12))
			b.add_theme_stylebox_override("hover", UITheme.flat(UITheme.COBALT.lightened(0.12), 9, UITheme.COBALT_HI, 1, false, 12))
			b.add_theme_stylebox_override("pressed", UITheme.flat(UITheme.COBALT.darkened(0.2), 9, UITheme.COBALT_HI, 1, false, 12))
		"danger":
			b.add_theme_stylebox_override("normal", UITheme.flat(Color(UITheme.RED_ALERT, 0.85), 9, UITheme.DANGER, 1, false, 12))
			b.add_theme_stylebox_override("hover", UITheme.flat(UITheme.RED_ALERT, 9, UITheme.DANGER, 1, false, 12))
	var uid = int(comp.get("__uid", -1))
	b.pressed.connect(func():
		if stmt != "":
			rt.click(stmt)
		else:
			rt.click_uid(uid)
		_rebuild_now())
	return b


func _buttons(comp: Dictionary) -> Control:
	var hb = HFlowContainer.new()
	hb.add_theme_constant_override("h_separation", 8)
	hb.add_theme_constant_override("v_separation", 8)
	hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for c in _children_of(comp):
		hb.add_child(c)
	return hb


func _chart(comp: Dictionary) -> Control:
	var props: Dictionary = comp["props"]
	var title = str(props.get("title", ""))
	var labels: Array = _arr(props.get("labels", props.get("axes")))
	var series_raw: Array = _arr(props.get("series"))
	var c: Control
	match comp["type"]:
		"BarChart": c = Charts.OpenUIBarChart.new()
		"HorizontalBarChart": c = Charts.OpenUIHorizontalBarChart.new()
		"LineChart": c = Charts.OpenUILineChart.new()
		"AreaChart": c = Charts.OpenUIAreaChart.new()
		"PieChart":
			c = Charts.OpenUIPieChart.new()
			series_raw = props.get("values", [])
		"RadarChart":
			c = Charts.OpenUIRadarChart.new()
			labels = props.get("axes", [])
	c.set_data(title, labels, Charts.series_of(series_raw))
	return c


func _unknown(comp: Dictionary) -> Control:
	var l = Label.new()
	l.text = "⚠ " + str(comp.get("type", "?"))
	l.add_theme_color_override("font_color", UITheme.DANGER)
	return l


# ---------------------------------------------------------------------------
# Reactive input plumbing
# ---------------------------------------------------------------------------

func _bound_value(v: Variant) -> Variant:
	# A $binding marker reads the live store; a plain value passes through.
	if typeof(v) == TYPE_DICTIONARY and v.has("$binding"):
		return rt.state.get(v["$binding"])
	return v


func _apply_input(comp: Dictionary, stmt: String, value: Variant, debounced: bool) -> void:
	if _rebuilding:
		return
	var vp = comp["props"].get("value")
	if typeof(vp) == TYPE_DICTIONARY and vp.has("$binding"):
		var name: String = vp["$binding"]
		rt.state[name] = value
		rt._rerun_queries_for(name)
		rt._reevaluate(false)
	else:
		var text = value if typeof(value) == TYPE_STRING else _fmt(value)
		if stmt != "":
			rt.input_type(stmt, text)
		else:
			rt.input_type_uid(int(comp.get("__uid", -1)), text)
	if debounced:
		_schedule_rebuild()
	else:
		_rebuild_now()


func _fmt(v: Variant) -> String:
	match typeof(v):
		TYPE_NIL:
			return ""
		TYPE_BOOL:
			return "true" if v else "false"
		TYPE_INT:
			return str(v)
		TYPE_FLOAT:
			return str(int(v)) if v == floorf(v) else "%.2f" % v
		TYPE_STRING:
			return v
		TYPE_ARRAY:
			var parts: Array = []
			for e in v:
				parts.append(_fmt(e))
			return ", ".join(parts)
	return JSON.stringify(v)
