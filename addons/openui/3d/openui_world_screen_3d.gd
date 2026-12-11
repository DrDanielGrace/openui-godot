class_name OpenUIWorldScreen3D
extends Node3D

## A real OpenUIRenderer hosted in a SubViewport and projected onto a framed
## 3D holographic glass display — with full raycast-to-UV pointer input.

signal host_event(event: Dictionary)
signal world_command(command_name: String, params: Dictionary)
signal state_changed(state_name: String, value: Variant)

const Renderer = preload("res://addons/openui/ui/openui_renderer.gd")
const UITheme = preload("res://addons/openui/ui/openui_theme.gd")

@export var screen_size = Vector2(760, 920)
@export var panel_size = Vector2(1.52, 1.84)  # meters in world space

var viewport: SubViewport
var renderer: Control
var _last_uv = Vector2(-1, -1)


func _ready() -> void:
	# SubViewport hosts the live Control UI.
	viewport = SubViewport.new()
	viewport.size = Vector2i(screen_size)
	viewport.transparent_bg = true
	viewport.gui_embed_subwindows = true
	viewport.handle_input_locally = false
	add_child(viewport)

	var bg = ColorRect.new()
	bg.color = Color(UITheme.INSET, 0.92)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	viewport.add_child(bg)

	var scroll = ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	viewport.add_child(scroll)

	renderer = Renderer.new()
	renderer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	renderer.theme = UITheme.build()
	scroll.add_child(renderer)
	renderer.host_event.connect(func(e): host_event.emit(e))
	renderer.world_command.connect(func(n, p): world_command.emit(n, p))
	renderer.state_changed.connect(func(n, v): state_changed.emit(n, v))

	# Display panel: glass quad + metallic bezel + cobalt trim.
	var panel = MeshInstance3D.new()
	var quad = QuadMesh.new()
	quad.size = panel_size
	panel.mesh = quad
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(1, 1, 1)
	mat.emission_enabled = true
	mat.emission_texture = viewport.get_texture()
	mat.emission_energy_multiplier = 1.15
	mat.albedo_texture = viewport.get_texture()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	panel.material_override = mat
	panel.position = Vector3(0, panel_size.y * 0.5, 0)
	add_child(panel)

	var bezel = MeshInstance3D.new()
	var box = BoxMesh.new()
	box.size = Vector3(panel_size.x + 0.08, panel_size.y + 0.08, 0.05)
	bezel.mesh = box
	var bm = StandardMaterial3D.new()
	bm.albedo_color = Color("#0B0E15")
	bm.metallic = 0.9
	bm.roughness = 0.35
	bezel.material_override = bm
	bezel.position = Vector3(0, panel_size.y * 0.5, -0.03)
	add_child(bezel)

	var trim = MeshInstance3D.new()
	var tbox = BoxMesh.new()
	tbox.size = Vector3(panel_size.x + 0.02, 0.025, 0.02)
	trim.mesh = tbox
	var tm = StandardMaterial3D.new()
	tm.albedo_color = UITheme.COBALT
	tm.emission_enabled = true
	tm.emission = UITheme.COBALT_HI
	tm.emission_energy_multiplier = 2.2
	trim.material_override = tm
	trim.position = Vector3(0, 0.012, 0.02)
	add_child(trim)

	# Raycast input area over the panel face.
	var area = Area3D.new()
	var shape = CollisionShape3D.new()
	var bs = BoxShape3D.new()
	bs.size = Vector3(panel_size.x, panel_size.y, 0.08)
	shape.shape = bs
	area.add_child(shape)
	area.position = Vector3(0, panel_size.y * 0.5, 0)
	area.input_event.connect(_on_area_input)
	add_child(area)


func _on_area_input(_cam: Node, event: InputEvent, position: Vector3, _normal: Vector3, _shape_idx: int) -> void:
	# World-space hit -> panel UV -> SubViewport pixel.
	var local = to_local(position)
	var uv = Vector2(
		(local.x + panel_size.x * 0.5) / panel_size.x,
		1.0 - (local.y / panel_size.y))
	var px = uv * screen_size
	if event is InputEventMouseButton:
		var e = event as InputEventMouseButton
		var ne = InputEventMouseButton.new()
		ne.button_index = e.button_index
		ne.pressed = e.pressed
		ne.position = px
		ne.global_position = px
		viewport.push_input(ne, true)
	elif event is InputEventMouseMotion:
		var e = event as InputEventMouseMotion
		var ne = InputEventMouseMotion.new()
		ne.position = px
		ne.global_position = px
		ne.relative = (px - _last_uv) if _last_uv.x >= 0 else Vector2.ZERO
		viewport.push_input(ne, true)
	_last_uv = px


func render_program(text: String) -> void:
	renderer.render_program(text)


func push_chunk(chunk: String) -> void:
	renderer.push_chunk(chunk)


func end_stream() -> void:
	renderer.end_stream()


func reset() -> void:
	renderer.reset()
