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
const Widgets = preload("res://addons/openui/ui/openui_widgets.gd")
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


## Hot-switches the palette without resetting the runtime: every reactive
## $state value survives because controls are rebuilt reading the live store.
func hot_retheme(pname: String) -> void:
	UITheme.apply_palette(pname)
	theme = UITheme.build()
	_rebuild_now()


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


func set_external_state(state_name: String, value: Variant) -> void:
	if rt == null or not rt.state.has(state_name):
		return
	if rt.state[state_name] == value:
		return
	rt.state[state_name] = value
	_prev_state[state_name] = value
	rt._reevaluate(false)
	_rebuild_now()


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
	# Streaming skeleton: the pending tail means more content is on its way.
	if streaming and rt.result.get("incomplete", false):
		add_child(Widgets.OpenUISkeleton.new(3))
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
		"Row": return _row(comp)
		"Box": return _box(comp)
		"Grid": return _grid(comp)
		"Carousel": return _carousel(comp)
		"Popover": return _popover(comp)
		"Spacer":
			var sp = Control.new()
			var sz = float(props.get("size", 12))
			sp.custom_minimum_size = Vector2(sz, sz)
			return sp
		"Separator":
			var sep = HSeparator.new()
			sep.custom_minimum_size.y = 8
			return sep
		"SectionBlock", "ListBlock": return _section_block(comp)
		"FollowUpBlock": return _followup_block(comp)
		"Steps": return _steps(comp)
		"TagBlock": return _tag_block(comp)
		"Tag": return _tag(props)
		"Title", "Text", "Caption", "Label": return _typography(comp)
		"Link": return _link(props)
		"Quote": return _quote(props)
		"Code": return _code_inline(props)
		"Math": return _math(props)
		"MarkDownRenderer": return _markdown(props)
		"TextCallout": return _callout(props)
		"Image": return _image(props, false)
		"ImageBlock": return _image(props, true)
		"ImageGallery": return _image_gallery(comp)
		"Icon": return _icon(props)
		"Flashcard": return _flashcard(props)
		"Celebration": return _celebration(props)
		"IconButton": return _icon_button(comp)
		"Pressable": return _pressable(comp)
		"Checkbox": return _checkbox(comp)
		"CheckBoxGroup": return _check_group(comp)
		"RadioGroup": return _radio_group(comp)
		"SwitchGroup": return _switch_group(comp)
		"DatePicker": return _date_picker(comp)
		"Timer": return _timer_control(comp)
		"Chart": return _chart_unified(comp)
		"ScatterChart": return _scatter(comp)
		"Svg": return _svg(comp)
		# Consumed by their parents — never built standalone.
		"CarouselItem", "FollowUpItem", "StepsItem", "CheckBoxItem", "RadioItem", "SwitchItem", "G", "Rect", "Circle", "Ellipse", "Line", "Path", "Polygon", "Polyline", "SvgText":
			return null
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
	tc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for item in _arr(comp["props"].get("items")):
		if typeof(item) != TYPE_DICTIONARY or not item.get("__comp", false):
			continue
		var vb = VBoxContainer.new()
		vb.name = str(item["props"].get("label", "Tab"))
		vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vb.add_theme_constant_override("separation", 8)
		for c in _children_of(item):
			vb.add_child(c)
		tc.add_child(vb)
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
	if streaming and rt.result.get("incomplete", false) and cols.is_empty():
		return Widgets.OpenUISkeleton.new(4)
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
	if streaming and rt.result.get("incomplete", false) and _arr(props.get("series", props.get("values"))).is_empty():
		return Widgets.OpenUISkeleton.new(2, 170.0)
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
# Extended components — layout / containers
# ---------------------------------------------------------------------------

func _row(comp: Dictionary) -> Control:
	var box = HBoxContainer.new()
	box.add_theme_constant_override("separation", int(comp["props"].get("gap", 10)))
	for c in _children_of(comp):
		box.add_child(c)
	return box


func _box(comp: Dictionary) -> Control:
	var pc = PanelContainer.new()
	pc.add_theme_stylebox_override("panel", UITheme.flat(UITheme.SURFACE, 10, UITheme.BORDER, 1, false, int(comp["props"].get("padding", 12))))
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	pc.add_child(vb)
	for c in _children_of(comp):
		vb.add_child(c)
	return pc


func _grid(comp: Dictionary) -> Control:
	var props: Dictionary = comp["props"]
	var g = GridContainer.new()
	g.columns = maxi(1, int(props.get("columns", 2)))
	var gap = int(props.get("gap", 10))
	g.add_theme_constant_override("h_separation", gap)
	g.add_theme_constant_override("v_separation", gap)
	for c in _children_of(comp):
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		g.add_child(c)
	return g


func _carousel(comp: Dictionary) -> Control:
	var sc = ScrollContainer.new()
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.custom_minimum_size.y = 170
	var hb = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	hb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for item in _arr(comp["props"].get("items")):
		if typeof(item) != TYPE_DICTIONARY or not item.get("__comp", false):
			continue
		var pc = PanelContainer.new()
		pc.add_theme_stylebox_override("panel", UITheme.flat(UITheme.SURFACE, 10, UITheme.BORDER, 1, false, 12))
		pc.custom_minimum_size.x = 200
		var vb = VBoxContainer.new()
		vb.add_theme_constant_override("separation", 6)
		for c in _children_of(item):
			vb.add_child(c)
		pc.add_child(vb)
		hb.add_child(pc)
	sc.add_child(hb)
	return sc


func _popover(comp: Dictionary) -> Control:
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	var hdr = Button.new()
	var label = str(comp["props"].get("label", "More"))
	hdr.text = "▸ " + label
	hdr.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var body = PanelContainer.new()
	body.add_theme_stylebox_override("panel", UITheme.flat(UITheme.INSET, 8, UITheme.BORDER_STRONG, 1, true, 10))
	body.visible = false
	var inner = VBoxContainer.new()
	inner.add_theme_constant_override("separation", 6)
	for c in _children_of(comp):
		inner.add_child(c)
	body.add_child(inner)
	hdr.pressed.connect(func():
		body.visible = not body.visible
		hdr.text = ("▾ " if body.visible else "▸ ") + label)
	vb.add_child(hdr)
	vb.add_child(body)
	return vb


func _section_block(comp: Dictionary) -> Control:
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	var t = Label.new()
	t.text = str(comp["props"].get("title", ""))
	t.add_theme_font_size_override("font_size", 15)
	t.add_theme_color_override("font_color", UITheme.GOLD)
	vb.add_child(t)
	var sep = HSeparator.new()
	vb.add_child(sep)
	for c in _children_of(comp):
		vb.add_child(c)
	return vb


func _followup_block(comp: Dictionary) -> Control:
	var flow = HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 8)
	for item in _arr(comp["props"].get("items")):
		if typeof(item) != TYPE_DICTIONARY or not item.get("__comp", false):
			continue
		var b = Button.new()
		b.text = str(item["props"].get("text", ""))
		var prompt = str(item["props"].get("prompt", item["props"].get("text", "")))
		b.add_theme_stylebox_override("normal", UITheme.flat(Color(UITheme.COBALT, 0.18), 16, Color(UITheme.COBALT_HI, 0.5), 1, false, 10))
		b.pressed.connect(func():
			rt.host_event.emit({"type": "continue_conversation", "humanFriendlyMessage": prompt, "params": {}, "form": null})
			_rebuild_now())
		flow.add_child(b)
	return flow


func _steps(comp: Dictionary) -> Control:
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	var n := 0
	for item in _arr(comp["props"].get("items")):
		if typeof(item) != TYPE_DICTIONARY or not item.get("__comp", false):
			continue
		n += 1
		var row = HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var num = Label.new()
		num.text = str(n)
		num.add_theme_font_size_override("font_size", 13)
		num.add_theme_color_override("font_color", UITheme.INSET)
		var back = PanelContainer.new()
		var sb = UITheme.flat(UITheme.GOLD, 12, Color(0, 0, 0, 0), 0, false, 6)
		sb.content_margin_top = 2
		sb.content_margin_bottom = 2
		back.add_theme_stylebox_override("panel", sb)
		back.add_child(num)
		row.add_child(back)
		var col = VBoxContainer.new()
		col.add_theme_constant_override("separation", 2)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var title = Label.new()
		title.text = str(item["props"].get("title", ""))
		title.add_theme_font_size_override("font_size", 14)
		title.add_theme_color_override("font_color", UITheme.TEXT)
		col.add_child(title)
		if item["props"].get("text") != null:
			var sub = Label.new()
			sub.text = str(item["props"]["text"])
			sub.add_theme_font_size_override("font_size", 12)
			sub.add_theme_color_override("font_color", UITheme.MUTED)
			sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			col.add_child(sub)
		for c in _children_of(item):
			col.add_child(c)
		row.add_child(col)
		vb.add_child(row)
	return vb


func _tag_block(comp: Dictionary) -> Control:
	var flow = HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 6)
	for item in _arr(comp["props"].get("tags")):
		if typeof(item) == TYPE_DICTIONARY and item.get("__comp", false):
			flow.add_child(_tag(item["props"]))
	return flow


func _tag(props: Dictionary) -> Control:
	var col = UITheme.COBALT_HI
	match str(props.get("color", "")):
		"green": col = UITheme.EMERALD
		"red": col = UITheme.DANGER
		"gold": col = UITheme.GOLD
		"gray", "": col = UITheme.MUTED
		_:
			var s = str(props.get("color"))
			if s.begins_with("#"):
				col = Color(s)
	var pc = PanelContainer.new()
	var sb = UITheme.flat(Color(col, 0.12), 12, Color(col, 0.45), 1, false, 8)
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	pc.add_theme_stylebox_override("panel", sb)
	var l = Label.new()
	l.text = str(props.get("text", ""))
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", col)
	pc.add_child(l)
	return pc


# ---------------------------------------------------------------------------
# Extended components — typography / media
# ---------------------------------------------------------------------------

func _typography(comp: Dictionary) -> Control:
	var props: Dictionary = comp["props"]
	var l = Label.new()
	l.text = str(props.get("text", ""))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	match comp["type"]:
		"Title":
			var lvl = int(props.get("level", 1))
			l.add_theme_font_size_override("font_size", 26 - lvl * 3)
			l.add_theme_color_override("font_color", UITheme.TEXT)
		"Caption":
			l.add_theme_font_size_override("font_size", 11)
			l.add_theme_color_override("font_color", UITheme.MUTED)
		"Label":
			l.add_theme_font_size_override("font_size", 14)
			l.add_theme_color_override("font_color", UITheme.TEXT)
		_:
			l.add_theme_color_override("font_color", UITheme.SECONDARY)
	return l


func _link(props: Dictionary) -> Control:
	var b = LinkButton.new()
	b.text = str(props.get("text", props.get("url", "")))
	var url = str(props.get("url", ""))
	b.add_theme_color_override("font_color", UITheme.COBALT_HI)
	b.add_theme_color_override("font_hover_color", UITheme.GOLD)
	b.pressed.connect(func():
		if url.begins_with("https://"):
			OS.shell_open(url)
		else:
			blocked_urls.append(url)
			push_warning("OpenUI: blocked non-https url: " + url))
	return b


func _quote(props: Dictionary) -> Control:
	var pc = PanelContainer.new()
	pc.add_theme_stylebox_override("panel", UITheme.accent_bar(UITheme.GOLD))
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	var l = Label.new()
	l.text = "“" + str(props.get("text", "")) + "”"
	l.add_theme_color_override("font_color", UITheme.SECONDARY)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(l)
	if props.get("author") != null:
		var a = Label.new()
		a.text = "— " + str(props["author"])
		a.add_theme_font_size_override("font_size", 11)
		a.add_theme_color_override("font_color", UITheme.MUTED)
		vb.add_child(a)
	pc.add_child(vb)
	return pc


func _code_inline(props: Dictionary) -> Control:
	var r = RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.text = "[bgcolor=#090C13][code][font_size=12]" + str(props.get("code", "")).xml_escape() + "[/font_size][/code][/bgcolor]"
	return r


const GREEK := {
	"alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ε",
	"zeta": "ζ", "eta": "η", "theta": "θ", "iota": "ι", "kappa": "κ",
	"lambda": "λ", "mu": "μ", "nu": "ν", "xi": "ξ", "pi": "π", "rho": "ρ",
	"sigma": "σ", "tau": "τ", "phi": "φ", "chi": "χ", "psi": "ψ", "omega": "ω",
	"Gamma": "Γ", "Delta": "Δ", "Theta": "Θ", "Lambda": "Λ", "Xi": "Ξ",
	"Pi": "Π", "Sigma": "Σ", "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω",
}
const SUPERS := {"0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹", "+": "⁺", "-": "⁻", "n": "ⁿ", "i": "ⁱ", "x": "ˣ", "t": "ᵗ"}
const SUBS := {"0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄", "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉", "+": "₊", "-": "₋", "n": "ₙ", "i": "ᵢ", "x": "ₓ", "t": "ₜ", "a": "ₐ", "e": "ₑ", "o": "ₒ"}


func _math(props: Dictionary) -> Control:
	var pc = PanelContainer.new()
	pc.add_theme_stylebox_override("panel", UITheme.flat(UITheme.INSET, 8, UITheme.BORDER, 1, false, 10))
	var l = Label.new()
	l.text = _tex_to_unicode(str(props.get("tex", "")))
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", UITheme.GOLD)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pc.add_child(l)
	return pc


## Unicode TeX renderer: \frac{a}{b} -> a/b, \sqrt{x} -> √(x), \pi -> π,
## x^2 / x^(n+1) superscripts, x_i / x_(i+1) subscripts.
func _tex_to_unicode(tex: String) -> String:
	var out = tex
	# Iterate frac/sqrt innermost-first (no nesting depth limit in practice).
	var guard := 0
	while guard < 24:
		guard += 1
		var changed := false
		var re = RegEx.new()
		re.compile("\\frac\\{([^{}]*)\\}\\{([^{}]*)\\}")
		var res = re.search(out)
		if res != null:
			out = out.substr(0, res.get_start()) + "(" + res.get_string(1) + ")/(" + res.get_string(2) + ")" + out.substr(res.get_end())
			changed = true
			continue
		re.compile("\\sqrt\\{([^{}]*)\\}")
		res = re.search(out)
		if res != null:
			out = out.substr(0, res.get_start()) + "√(" + res.get_string(1) + ")" + out.substr(res.get_end())
			changed = true
			continue
		break
	# Greek letters.
	for name in GREEK:
		out = out.replace("\\" + name, GREEK[name])
	# Common operators.
	out = out.replace("\\times", "×").replace("\\cdot", "·").replace("\\pm", "±")
	out = out.replace("\\leq", "≤").replace("\\geq", "≥").replace("\\neq", "≠")
	out = out.replace("\\infty", "∞").replace("\\sum", "Σ").replace("\\int", "∫")
	out = out.replace("\\approx", "≈").replace("\\rightarrow", "→").replace("\\leftarrow", "←")
	# Superscripts ^x and ^(xyz).
	var re2 = RegEx.new()
	re2.compile("\\^\\(([^)]*)\\)")
	while true:
		var m = re2.search(out)
		if m == null:
			break
		out = out.substr(0, m.get_start()) + _sup(m.get_string(1)) + out.substr(m.get_end())
	re2.compile("\\^\\{([^{}]*)\\}")
	while true:
		var m = re2.search(out)
		if m == null:
			break
		out = out.substr(0, m.get_start()) + _sup(m.get_string(1)) + out.substr(m.get_end())
	re2.compile("\\^(\\S)")
	while true:
		var m = re2.search(out)
		if m == null:
			break
		out = out.substr(0, m.get_start()) + _sup(m.get_string(1)) + out.substr(m.get_end())
	# Subscripts.
	re2.compile("_\\(([^)]*)\\)")
	while true:
		var m = re2.search(out)
		if m == null:
			break
		out = out.substr(0, m.get_start()) + _sub(m.get_string(1)) + out.substr(m.get_end())
	re2.compile("_\\{([^{}]*)\\}")
	while true:
		var m = re2.search(out)
		if m == null:
			break
		out = out.substr(0, m.get_start()) + _sub(m.get_string(1)) + out.substr(m.get_end())
	re2.compile("_(\\S)")
	while true:
		var m = re2.search(out)
		if m == null:
			break
		out = out.substr(0, m.get_start()) + _sub(m.get_string(1)) + out.substr(m.get_end())
	out = out.replace("\\", "")
	return out


func _sup(sup: String) -> String:
	var out := ""
	for i in range(sup.length()):
		out += str(SUPERS.get(sup[i], sup[i]))
	return out


func _sub(sb: String) -> String:
	var out := ""
	for i in range(sb.length()):
		out += str(SUBS.get(sb[i], sb[i]))
	return out


func _image(props: Dictionary, captioned: bool) -> Control:
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	var src = str(props.get("src", ""))
	var h = float(props.get("height", 120))
	var node: Control = null
	if src.begins_with("res://") and ResourceLoader.exists(src):
		var tex = load(src)
		if tex is Texture2D:
			var tr = TextureRect.new()
			tr.texture = tex
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			tr.custom_minimum_size.y = h
			tr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			node = tr
	if node == null:
		node = Widgets.OpenUIImagePlaceholder.new(str(props.get("alt", src)), h)
	vb.add_child(node)
	if captioned and props.get("caption") != null:
		var c = Label.new()
		c.text = str(props["caption"])
		c.add_theme_font_size_override("font_size", 11)
		c.add_theme_color_override("font_color", UITheme.MUTED)
		vb.add_child(c)
	return vb


func _image_gallery(comp: Dictionary) -> Control:
	var props: Dictionary = comp["props"]
	var g = GridContainer.new()
	g.columns = maxi(1, int(props.get("columns", 3)))
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 8)
	for e in _arr(props.get("images")):
		var ip: Dictionary
		if typeof(e) == TYPE_DICTIONARY:
			ip = {"src": e.get("src", ""), "alt": e.get("alt", ""), "height": 90}
		else:
			ip = {"src": str(e), "height": 90}
		var img = _image(ip, false)
		img.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		g.add_child(img)
	return g


func _icon(props: Dictionary) -> Control:
	var col = UITheme.GOLD
	if props.get("color") != null and str(props.get("color")) != "":
		match str(props.get("color")):
			"green": col = UITheme.EMERALD
			"red": col = UITheme.DANGER
			"cobalt": col = UITheme.COBALT_HI
			"gold": col = UITheme.GOLD
			_:
				if str(props.get("color")).begins_with("#"):
					col = Color(str(props.get("color")))
	var wrap = HBoxContainer.new()
	var ic = Widgets.OpenUIIcon.new(str(props.get("name", "star")), col, float(props.get("size", 22)))
	wrap.add_child(ic)
	return wrap


func _flashcard(props: Dictionary) -> Control:
	var b = Button.new()
	var front = str(props.get("front", ""))
	var back = str(props.get("back", ""))
	b.text = front
	b.custom_minimum_size = Vector2(0, 74)
	b.add_theme_font_size_override("font_size", 15)
	var flipped = [false]
	b.pressed.connect(func():
		flipped[0] = not flipped[0]
		b.text = back if flipped[0] else front
		if flipped[0]:
			b.add_theme_color_override("font_color", UITheme.GOLD)
		else:
			b.remove_theme_color_override("font_color"))
	return b


func _celebration(props: Dictionary) -> Control:
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	vb.add_child(Widgets.OpenUIConfetti.new())
	if props.get("text") != null and str(props.get("text")) != "":
		var l = Label.new()
		l.text = "🎉 " + str(props.get("text"))
		l.add_theme_font_size_override("font_size", 15)
		l.add_theme_color_override("font_color", UITheme.GOLD)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vb.add_child(l)
	return vb


# ---------------------------------------------------------------------------
# Extended components — interactive controls
# ---------------------------------------------------------------------------

func _icon_button(comp: Dictionary) -> Control:
	var props: Dictionary = comp["props"]
	var stmt = str(comp.get("__stmt", ""))
	var hb = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 0)
	var b = Button.new()
	b.text = str(props.get("label", ""))
	var glyph := ""
	match str(props.get("icon", "")):
		"star": glyph = "★ "
		"check": glyph = "✓ "
		"alert": glyph = "⚠ "
		"bolt": glyph = "⚡ "
		"plane": glyph = "✈ "
		"rocket": glyph = "🚀 "
		"heart": glyph = "♥ "
		"info": glyph = "ℹ "
		"play": glyph = "▶ "
		"send": glyph = "➤ "
		"sun": glyph = "☀ "
		"moon": glyph = "☾ "
		"camera": glyph = "📷 "
	b.text = glyph + str(props.get("label", ""))
	var uid = int(comp.get("__uid", -1))
	b.pressed.connect(func():
		if stmt != "":
			rt.click(stmt)
		else:
			rt.click_uid(uid)
		_rebuild_now())
	hb.add_child(b)
	return hb


func _pressable(comp: Dictionary) -> Control:
	var b = Button.new()
	b.text = ""
	b.flat = true
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var inner = VBoxContainer.new()
	inner.add_theme_constant_override("separation", 6)
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in _children_of(comp):
		inner.add_child(c)
	b.add_child(inner)
	var stmt = str(comp.get("__stmt", ""))
	var uid = int(comp.get("__uid", -1))
	b.pressed.connect(func():
		if stmt != "":
			rt.click(stmt)
		else:
			rt.click_uid(uid)
		_rebuild_now())
	return b


func _checkbox(comp: Dictionary) -> Control:
	var props: Dictionary = comp["props"]
	var stmt = str(comp.get("__stmt", ""))
	var cb = CheckBox.new()
	cb.text = str(props.get("label", ""))
	cb.button_pressed = _bound_value(props.get("value")) == true
	cb.toggled.connect(func(on):
		_apply_input(comp, stmt, on, false))
	return cb


func _group_binding(comp: Dictionary) -> String:
	var vp = comp["props"].get("value")
	if typeof(vp) == TYPE_DICTIONARY and vp.has("$binding"):
		return str(vp["$binding"])
	return ""


func _check_group(comp: Dictionary) -> Control:
	var props: Dictionary = comp["props"]
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	var l = Label.new()
	l.text = str(props.get("name", ""))
	l.add_theme_color_override("font_color", UITheme.MUTED)
	l.add_theme_font_size_override("font_size", 11)
	vb.add_child(l)
	var binding = _group_binding(comp)
	var current = _bound_value(props.get("value"))
	if typeof(current) != TYPE_ARRAY:
		current = []
	for item in _arr(props.get("items")):
		if typeof(item) != TYPE_DICTIONARY or not item.get("__comp", false):
			continue
		var val = str(item["props"].get("value", ""))
		var cb = CheckBox.new()
		cb.text = str(item["props"].get("label", val))
		cb.button_pressed = current.has(val)
		cb.toggled.connect(func(on):
			if binding == "":
				return
			var arr: Array = rt.state.get(binding, [])
			arr = arr.duplicate()
			if on and not arr.has(val):
				arr.append(val)
			elif not on:
				arr.erase(val)
			rt.state[binding] = arr
			rt._rerun_queries_for(binding)
			rt._reevaluate(false)
			_rebuild_now())
		vb.add_child(cb)
	return vb


func _radio_group(comp: Dictionary) -> Control:
	var props: Dictionary = comp["props"]
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	var l = Label.new()
	l.text = str(props.get("name", ""))
	l.add_theme_color_override("font_color", UITheme.MUTED)
	l.add_theme_font_size_override("font_size", 11)
	vb.add_child(l)
	var binding = _group_binding(comp)
	var current = str(_bound_value(props.get("value")))
	var group := ButtonGroup.new()
	for item in _arr(props.get("items")):
		if typeof(item) != TYPE_DICTIONARY or not item.get("__comp", false):
			continue
		var val = str(item["props"].get("value", ""))
		var rb = CheckBox.new()
		rb.text = str(item["props"].get("label", val))
		rb.button_group = group
		rb.button_pressed = current == val
		rb.toggled.connect(func(on):
			if not on or binding == "":
				return
			rt.state[binding] = val
			rt._rerun_queries_for(binding)
			rt._reevaluate(false)
			_rebuild_now())
		vb.add_child(rb)
	return vb


func _switch_group(comp: Dictionary) -> Control:
	var props: Dictionary = comp["props"]
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	var l = Label.new()
	l.text = str(props.get("name", ""))
	l.add_theme_color_override("font_color", UITheme.MUTED)
	l.add_theme_font_size_override("font_size", 11)
	vb.add_child(l)
	var binding = _group_binding(comp)
	var current = _bound_value(props.get("value"))
	if typeof(current) != TYPE_ARRAY:
		current = []
	for item in _arr(props.get("items")):
		if typeof(item) != TYPE_DICTIONARY or not item.get("__comp", false):
			continue
		var val = str(item["props"].get("value", ""))
		var sw = CheckButton.new()
		sw.text = str(item["props"].get("label", val))
		sw.button_pressed = current.has(val)
		sw.toggled.connect(func(on):
			if binding == "":
				return
			var arr: Array = rt.state.get(binding, [])
			arr = arr.duplicate()
			if on and not arr.has(val):
				arr.append(val)
			elif not on:
				arr.erase(val)
			rt.state[binding] = arr
			rt._rerun_queries_for(binding)
			rt._reevaluate(false)
			_rebuild_now())
		vb.add_child(sw)
	return vb


func _date_picker(comp: Dictionary) -> Control:
	var props: Dictionary = comp["props"]
	var stmt = str(comp.get("__stmt", ""))
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	var l = Label.new()
	l.text = str(props.get("name", ""))
	l.add_theme_color_override("font_color", UITheme.MUTED)
	l.add_theme_font_size_override("font_size", 11)
	vb.add_child(l)
	var bound = _bound_value(props.get("value"))
	var now = Time.get_datetime_dict_from_system()
	var year = int(now["year"])
	var month = int(now["month"])
	var sel_day := 0
	if typeof(bound) == TYPE_STRING and str(bound).length() >= 10:
		var parts = str(bound).split("-")
		if parts.size() >= 3 and parts[0].is_valid_int():
			year = int(parts[0])
			month = int(parts[1])
			sel_day = int(parts[2])
	var b = Button.new()
	b.text = str(bound) if bound != null and str(bound) != "" else "Pick a date…"
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	vb.add_child(b)

	var popup = PopupPanel.new()
	var pb = VBoxContainer.new()
	pb.add_theme_constant_override("separation", 6)
	popup.add_child(pb)
	var nav = HBoxContainer.new()
	var prev_b = Button.new()
	prev_b.text = "‹"
	var title_l = Label.new()
	title_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_l.add_theme_color_override("font_color", UITheme.GOLD)
	var next_b = Button.new()
	next_b.text = "›"
	nav.add_child(prev_b)
	nav.add_child(title_l)
	nav.add_child(next_b)
	pb.add_child(nav)
	var grid = GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 2)
	grid.add_theme_constant_override("v_separation", 2)
	pb.add_child(grid)
	vb.add_child(popup)

	var state = {"y": year, "m": month}
	var months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

	var rebuild_grid
	rebuild_grid = func():
		for c in grid.get_children():
			grid.remove_child(c)
			c.queue_free()
		title_l.text = "%s %d" % [months[state["m"] - 1], state["y"]]
		for wd in ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]:
			var wl = Label.new()
			wl.text = wd
			wl.add_theme_font_size_override("font_size", 10)
			wl.add_theme_color_override("font_color", UITheme.MUTED)
			wl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			grid.add_child(wl)
		var first = Time.get_datetime_dict_from_datetime_string("%04d-%02d-01T00:00:00" % [state["y"], state["m"]], false)
		# Godot weekday: 0=Sunday in dict; compute via unix time offset.
		var ut = Time.get_unix_time_from_datetime_dict(first)
		var wd0 = int(Time.get_datetime_dict_from_unix_time(int(ut))["weekday"])  # 0=Sun
		var lead = (wd0 + 6) % 7  # Monday-first leading blanks
		for i in range(lead):
			grid.add_child(Control.new())
		var dim = [31, 29 if (int(state["y"]) % 4 == 0 and int(state["y"]) % 100 != 0) or int(state["y"]) % 400 == 0 else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][state["m"] - 1]
		for dayn in range(1, dim + 1):
			var db = Button.new()
			db.text = str(dayn)
			db.custom_minimum_size = Vector2(34, 26)
			if dayn == sel_day:
				db.add_theme_stylebox_override("normal", UITheme.flat(UITheme.COBALT, 6, UITheme.COBALT_HI, 1, false, 4))
			var iso = "%04d-%02d-%02d" % [state["y"], state["m"], dayn]
			db.pressed.connect(func():
				b.text = iso
				sel_day = dayn
				popup.hide()
				_apply_input(comp, stmt, iso, false))
			grid.add_child(db)
	prev_b.pressed.connect(func():
		state["m"] -= 1
		if state["m"] < 1:
			state["m"] = 12
			state["y"] -= 1
		rebuild_grid.call())
	next_b.pressed.connect(func():
		state["m"] += 1
		if state["m"] > 12:
			state["m"] = 1
			state["y"] += 1
		rebuild_grid.call())
	b.pressed.connect(func():
		rebuild_grid.call()
		popup.popup(Rect2i(b.get_screen_position(), Vector2i(270, 250))))
	return vb


func _timer_control(comp: Dictionary) -> Control:
	var props: Dictionary = comp["props"]
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	var l = Label.new()
	l.text = str(props.get("name", ""))
	l.add_theme_color_override("font_color", UITheme.MUTED)
	l.add_theme_font_size_override("font_size", 11)
	vb.add_child(l)
	var cd = Widgets.OpenUICountdown.new(float(props.get("seconds", 60)))
	var binding = _group_binding(comp)
	if binding == "":
		# Also allow value?: $binding on the Timer's own value prop name.
		var vp = props.get("value")
		if typeof(vp) == TYPE_DICTIONARY and vp.has("$binding"):
			binding = str(vp["$binding"])
	if binding != "":
		cd.tick.connect(func(rem):
			rt.state[binding] = rem)
	vb.add_child(cd)
	return vb


# ---------------------------------------------------------------------------
# Extended components — unified chart / scatter / svg
# ---------------------------------------------------------------------------

func _chart_unified(comp: Dictionary) -> Control:
	var props: Dictionary = comp["props"]
	var kind = str(props.get("kind", "bar")).to_lower()
	var mapped = comp.duplicate(true)
	match kind:
		"bar", "vertical-bar": mapped["type"] = "BarChart"
		"horizontal-bar", "hbar": mapped["type"] = "HorizontalBarChart"
		"line": mapped["type"] = "LineChart"
		"area": mapped["type"] = "AreaChart"
		"pie", "donut": mapped["type"] = "PieChart"
		"radar": mapped["type"] = "RadarChart"
		"scatter": mapped["type"] = "ScatterChart"
		_: mapped["type"] = "BarChart"
	if mapped["type"] == "PieChart" and not mapped["props"].has("values"):
		mapped["props"]["values"] = mapped["props"].get("series", [])
	if mapped["type"] == "ScatterChart":
		return _scatter(mapped)
	return _chart(mapped)


func _scatter(comp: Dictionary) -> Control:
	var props: Dictionary = comp["props"]
	var c = Charts.OpenUIScatterChart.new()
	c.set_axis_labels(str(props.get("xLabel", "")), str(props.get("yLabel", "")))
	c.set_data(str(props.get("title", "")), [], Charts.series_of(props.get("series", [])))
	return c


func _svg(comp: Dictionary) -> Control:
	var props: Dictionary = comp["props"]
	var shapes: Array = []
	for e in _arr(props.get("children")):
		if typeof(e) == TYPE_DICTIONARY and e.get("__comp", false):
			shapes.append(_svg_shape(e))
	var w = float(props.get("width", 200))
	var h = float(props.get("height", 120))
	return Widgets.OpenUISvgCanvas.new(shapes, w, h)


func _svg_shape(comp: Dictionary) -> Dictionary:
	var out = comp.duplicate(true)
	var kids: Array = []
	for e in _arr(comp.get("props", {}).get("children")):
		if typeof(e) == TYPE_DICTIONARY and e.get("__comp", false):
			kids.append(_svg_shape(e))
	out["__svg_children"] = kids
	return out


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
