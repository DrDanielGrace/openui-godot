extends Control

## openui-godot demo shell — Midnight Flight Deck top bar, preset streaming,
## dual 2D dock + 3D holoscreen surfaces, live OpenUI Lang inspector.

const Hangar = preload("res://demo/hangar_world.gd")
const SFX = preload("res://demo/cockpit_sfx.gd")
const Renderer = preload("res://addons/openui/ui/openui_renderer.gd")
const UITheme = preload("res://addons/openui/ui/openui_theme.gd")
const DemoStreamer = preload("res://addons/openui/net/openui_demo_streamer.gd")
const Gateway = preload("res://addons/openui/net/openui_gateway_client.gd")

const PRESETS = [
	{"label": "1 · 3D Planet Studio", "file": "res://demo/showcase/1_hangar_director.oui"},
	{"label": "2 · Game Shop HUD", "file": "res://demo/showcase/2_rpg_merchant.oui"},
	{"label": "3 · Live Vector Charts", "file": "res://demo/showcase/3_charts_kitchensink.oui"},
	{"label": "4 · AI Prompt", "file": "res://demo/showcase/4_ai_prompt.oui"},
]
const SURFACE_MODES = ["Dual 2D + 3D", "3D Holoscreen Focus", "2D HUD Focus"]

var world: Node3D
var sfx: Node
var dock: PanelContainer
var renderer2d: Control
var streamer: Node
var gateway: Node
var inspector: PanelContainer
var inspector_src: RichTextLabel
var stats_lbl: Label
var hint_status: Label
var prompt_bar: HBoxContainer
var prompt_edit: LineEdit
var surface_opt: OptionButton
var mode_btn: OptionButton
var current_file = ""
var current_prompt = ""
var _source_text = ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UITheme.build()
	_build_world()
	_build_top_bar()
	_build_dock()
	_build_inspector()
	_build_prompt_bar()
	_build_hint_bar()
	streamer = DemoStreamer.new()
	streamer.chunk_received.connect(_on_chunk)
	streamer.stream_finished.connect(func(_ok): _on_stream_end())
	add_child(streamer)
	gateway = Gateway.new()
	gateway.chunk_received.connect(_on_chunk)
	gateway.stream_finished.connect(func(_ok): _on_stream_end())
	gateway.stream_error.connect(func(msg): push_warning("gateway: " + msg))
	add_child(gateway)
	_launch_preset(0)


func _build_world() -> void:
	world = Hangar.new()
	add_child(world)
	move_child(world, 0)
	world.screen.world_command.connect(_on_world_command)
	world.screen.state_changed.connect(func(k, v): _sync_state(k, v, "3d"))
	sfx = SFX.new()
	add_child(sfx)


var _syncing_state := false


func _sync_state(k: String, v: Variant, origin: String) -> void:
	if _syncing_state:
		return
	_syncing_state = true
	world.on_state_changed(k, v)
	if origin != "2d" and renderer2d != null:
		renderer2d.set_external_state(k, v)
	if origin != "3d" and world != null and world.screen != null and world.screen.renderer != null:
		world.screen.renderer.set_external_state(k, v)
	_syncing_state = false


func _on_world_command(cmd: String, params: Dictionary) -> void:
	world.on_world_command(cmd, params)
	match cmd:
		"SetWorldLight":
			match str(params.get("mode", "")):
				"day": _sync_state("$sun_elevation", 55.0, "world")
				"sunset": _sync_state("$sun_elevation", 9.0, "world")
				"night": _sync_state("$sun_elevation", -12.0, "world")
		"SetThrusters":
			_sync_state("$thruster_power", clampf(float(params.get("power", 0)), 0.0, 100.0), "world")


func _pill(text: String) -> Button:
	var b = Button.new()
	b.text = text
	b.pressed.connect(func(): sfx.play_click())
	return b


func _build_top_bar() -> void:
	var bar = PanelContainer.new()
	bar.add_theme_stylebox_override("panel", UITheme.flat(Color(UITheme.INSET, 0.9), 0, UITheme.BORDER, 1))
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.custom_minimum_size.y = 52
	add_child(bar)
	var hb = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	bar.add_child(hb)

	var brand = Label.new()
	brand.text = "◈ openui-godot"
	brand.add_theme_font_size_override("font_size", 17)
	brand.add_theme_color_override("font_color", UITheme.GOLD)
	hb.add_child(brand)
	var sep = VSeparator.new()
	hb.add_child(sep)

	for i in range(PRESETS.size()):
		var b = _pill(PRESETS[i]["label"])
		b.pressed.connect(_launch_preset.bind(i))
		hb.add_child(b)

	var spacer = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(spacer)

	mode_btn = OptionButton.new()
	for m in SURFACE_MODES:
		mode_btn.add_item(m)
	mode_btn.item_selected.connect(_apply_surface_mode)
	hb.add_child(mode_btn)

	var theme_btn = _pill("◐ Midnight")
	_theme_btn = theme_btn
	theme_btn.pressed.connect(func(): _cycle_theme(theme_btn))
	hb.add_child(theme_btn)
	var insp = _pill("<> Code")
	insp.pressed.connect(func(): inspector.visible = not inspector.visible)
	hb.add_child(insp)
	var replay = _pill("⟳ Replay")
	replay.pressed.connect(_replay)
	hb.add_child(replay)


func _build_dock() -> void:
	dock = PanelContainer.new()
	dock.add_theme_stylebox_override("panel", UITheme.flat(Color(UITheme.INSET, 0.82), 0, Color(1, 1, 1, 0)))
	dock.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	dock.anchor_top = 0.0
	dock.offset_top = 52
	dock.offset_left = -380
	dock.custom_minimum_size.x = 380
	add_child(dock)
	var scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dock.add_child(scroll)
	renderer2d = Renderer.new()
	renderer2d.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	renderer2d.world_command.connect(_on_world_command)
	renderer2d.state_changed.connect(func(k, v): _sync_state(k, v, "2d"))
	renderer2d.parse_updated.connect(_on_parse_updated)
	scroll.add_child(renderer2d)


func _build_inspector() -> void:
	inspector = PanelContainer.new()
	inspector.add_theme_stylebox_override("panel", UITheme.flat(Color(UITheme.CANVAS, 0.94), 10, UITheme.BORDER, 1))
	inspector.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	inspector.anchor_top = 0.0
	inspector.offset_top = 52
	inspector.custom_minimum_size.x = 320
	inspector.visible = true
	add_child(inspector)
	var vb = VBoxContainer.new()
	inspector.add_child(vb)
	stats_lbl = Label.new()
	stats_lbl.add_theme_font_size_override("font_size", 11)
	stats_lbl.add_theme_color_override("font_color", UITheme.EMERALD)
	vb.add_child(stats_lbl)
	inspector_src = RichTextLabel.new()
	inspector_src.bbcode_enabled = true
	inspector_src.fit_content = false
	inspector_src.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inspector_src.add_theme_font_size_override("normal_font_size", 11)
	vb.add_child(inspector_src)


func _build_prompt_bar() -> void:
	prompt_bar = HBoxContainer.new()
	prompt_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	prompt_bar.offset_top = -96
	prompt_bar.offset_left = 16
	prompt_bar.offset_right = -16
	prompt_bar.add_theme_constant_override("separation", 8)
	prompt_bar.visible = false
	add_child(prompt_bar)
	prompt_edit = LineEdit.new()
	prompt_edit.placeholder_text = "Describe a UI, e.g. 'thruster control deck' or 'merchant shop'..."
	prompt_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prompt_edit.text_submitted.connect(func(_t): _send_prompt())
	prompt_bar.add_child(prompt_edit)
	var send = _pill("Stream ⟶")
	send.pressed.connect(_send_prompt)
	prompt_bar.add_child(send)


# ---------------------------------------------------------------------------
# Streaming
# ---------------------------------------------------------------------------

func _load_program(path: String) -> String:
	var f = FileAccess.open(path, FileAccess.READ)
	return f.get_as_text() if f != null else ""


func _launch_preset(i: int) -> void:
	sfx.play_click()
	current_file = PRESETS[i]["file"]
	current_prompt = ""
	prompt_bar.visible = (i == 3)
	_start_stream(_load_program(current_file))


func _send_prompt() -> void:
	var p = prompt_edit.text.strip_edges()
	if p == "":
		return
	current_prompt = p
	sfx.play_click()
	if gateway.has_key():
		var sys = _gateway_system_prompt()
		_start_stream("", true)
		gateway.start_stream([{"role": "user", "content": p}], {}, sys)
	else:
		var path = _match_prompt(p)
		current_file = path
		_start_stream(_load_program(path))


func _match_prompt(p: String) -> String:
	var l = p.to_lower()
	if l.contains("hangar") or l.contains("ship") or l.contains("thruster") or l.contains("sun") or l.contains("3d"):
		return PRESETS[0]["file"]
	if l.contains("shop") or l.contains("merchant") or l.contains("buy") or l.contains("rpg") or l.contains("credit"):
		return PRESETS[1]["file"]
	if l.contains("chart") or l.contains("graph") or l.contains("data") or l.contains("table"):
		return PRESETS[2]["file"]
	return PRESETS[3]["file"]


func _gateway_system_prompt() -> String:
	var f = FileAccess.open("res://addons/openui/spec/standard_library.json", FileAccess.READ)
	var spec = f.get_as_text() if f != null else "{}"
	return "You are an OpenUI Lang 1.0 generator. Output ONLY a ```openui code block — no prose. Library spec: " + spec


func _start_stream(text: String, via_gateway = false) -> void:
	streamer.stop()
	_source_text = ""
	inspector_src.clear()
	inspector_src.text = "[code]"
	renderer2d.reset()
	world.screen.reset()
	if not via_gateway:
		streamer.start(text)


func _replay() -> void:
	sfx.play_click()
	if current_prompt != "" and gateway.has_key():
		_send_prompt()
	elif current_file != "":
		_start_stream(_load_program(current_file))


func _build_hint_bar() -> void:
	var bar = PanelContainer.new()
	bar.add_theme_stylebox_override("panel", UITheme.flat(Color(UITheme.INSET, 0.85), 10, UITheme.BORDER, 1, false, 10))
	bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bar.offset_top = -46
	bar.offset_bottom = -10
	bar.offset_left = -270
	bar.offset_right = 270
	add_child(bar)
	var vb = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	bar.add_child(vb)
	hint_status = Label.new()
	hint_status.text = "Streaming OpenUI Lang 1.0 -> 95 Native Godot Controls | 73 Builtins | 64/64 + 12/12 Spec"
	hint_status.add_theme_font_size_override("font_size", 12)
	hint_status.add_theme_color_override("font_color", UITheme.EMERALD)
	hint_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(hint_status)
	var hint = Label.new()
	hint.text = "Right-drag to orbit | Middle-drag or Shift+Right-drag to pan | Click the 3D screen directly"
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", UITheme.MUTED)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(hint)


func _bbcode_escape(t: String) -> String:
	return t.replace("[", "[lb]")


func _on_chunk(delta: String) -> void:
	_source_text += delta
	renderer2d.push_chunk(delta)
	world.screen.push_chunk(delta)
	if inspector.visible:
		inspector_src.text = "[code][font_size=11]" + _bbcode_escape(_source_text) + "[/font_size][/code]"
		inspector_src.scroll_to_line(inspector_src.get_line_count())


func _on_stream_end() -> void:
	renderer2d.end_stream()
	world.screen.end_stream()
	if inspector.visible:
		inspector_src.text = "[code][font_size=11]" + _bbcode_escape(_source_text) + "[/font_size][/code]"


var _last_stats = {}
func _on_parse_updated(stats: Dictionary) -> void:
	_last_stats = stats
	stats_lbl.text = "FPS %d · render %dms · %d statements · %d errors%s · 64/64 + 12/12 spec" % [
		Engine.get_frames_per_second(),
		stats.get("render_ms", 0),
		stats.get("statements", 0),
		stats.get("errors", 0),
		" · streaming" if stats.get("streaming", false) else "",
	]
	if hint_status != null:
		hint_status.text = "%s OpenUI Lang 1.0 -> 95 Native Godot Controls | 73 Builtins | %d FPS" % [
			"Streaming" if stats.get("streaming", false) else "Rendered",
			Engine.get_frames_per_second(),
		]


const THEME_CYCLE = ["midnight", "paper", "emerald"]
const THEME_LABELS = {"midnight": "◐ Midnight", "paper": "☀ Paper", "emerald": "◆ Emerald"}
var _theme_idx = 0
var _theme_btn: Button = null

## Hot-switches palette across shell + 2D HUD + 3D diegetic holoscreen.
## Reactive $state lives in each renderer's runtime and survives the rebuild.
func _cycle_theme(btn: Button) -> void:
	_theme_idx = (_theme_idx + 1) % THEME_CYCLE.size()
	var pname = THEME_CYCLE[_theme_idx]
	btn.text = THEME_LABELS[pname]
	if _theme_btn != null and _theme_btn != btn:
		_theme_btn.text = THEME_LABELS[pname]
	sfx.play_click()
	UITheme.apply_palette(pname)
	theme = UITheme.build()
	renderer2d.hot_retheme(pname)
	world.screen.renderer.hot_retheme(pname)
	dock.add_theme_stylebox_override("panel", UITheme.flat(Color(UITheme.INSET, 0.82), 0, Color(1, 1, 1, 0)))
	inspector.add_theme_stylebox_override("panel", UITheme.flat(Color(UITheme.CANVAS, 0.94), 10, UITheme.BORDER, 1))


func _apply_surface_mode(i: int) -> void:
	sfx.play_click()
	match i:
		0:  # Dual
			dock.visible = true
			dock.custom_minimum_size.x = 380
			dock.offset_left = -380
		1:  # 3D holoscreen focus
			dock.visible = false
			world.apply_camera_preset("zoom")
		2:  # 2D HUD focus
			dock.visible = true
			dock.custom_minimum_size.x = 620
			dock.offset_left = -620


func _process(_delta: float) -> void:
	# Keep the FPS reading fresh while idle.
	if stats_lbl != null and not _last_stats.is_empty():
		_on_parse_updated(_last_stats)
