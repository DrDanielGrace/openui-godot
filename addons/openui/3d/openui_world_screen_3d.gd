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
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)

	var bg = ColorRect.new()
	bg.color = Color(UITheme.INSET, 0.92)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	panel.position = Vector3(0, panel_size.y * 0.5, 0.002)
	add_child(panel)

	# Back face: live double-sided projection so orbiting behind stays readable & interactive.
	var back_panel = MeshInstance3D.new()
	var back_quad = QuadMesh.new()
	back_quad.size = panel_size
	back_panel.mesh = back_quad
	back_panel.material_override = mat
	back_panel.position = Vector3(0, panel_size.y * 0.5, -0.058)
	back_panel.rotation_degrees = Vector3(0, 180, 0)
	add_child(back_panel)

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

	# Raycast input area over the panel face (for external Area3D raycasts).
	var area = Area3D.new()
	area.input_ray_pickable = true
	var shape = CollisionShape3D.new()
	var bs = BoxShape3D.new()
	bs.size = Vector3(panel_size.x, panel_size.y, 0.08)
	shape.shape = bs
	area.add_child(shape)
	area.position = Vector3(0, panel_size.y * 0.5, 0)
	add_child(area)


func _unhandled_input(event: InputEvent) -> void:
	if not visible or not is_inside_tree():
		return
	if not (event is InputEventMouseButton or event is InputEventMouseMotion):
		return
	var cam = get_viewport().get_camera_3d()
	if cam == null:
		return
	var screen_pos: Vector2 = get_viewport().get_mouse_position()
	var ray_o = cam.project_ray_origin(screen_pos)
	var ray_d = cam.project_ray_normal(screen_pos)
	var inv = global_transform.affine_inverse()
	var o = inv * ray_o
	var d = inv.basis * ray_d
	if absf(d.z) < 1e-5:
		return
	var t = -o.z / d.z
	if t <= 0.0:
		return
	var local = o + d * t
	var half_w = panel_size.x * 0.5
	if local.x < -half_w or local.x > half_w or local.y < 0.0 or local.y > panel_size.y:
		return
	var u = (local.x + half_w) / panel_size.x
	if d.z > 0.0:
		u = 1.0 - u  # Clicking from behind the double-sided screen.
	var uv = Vector2(u, 1.0 - (local.y / panel_size.y))
	var px = uv * screen_size
	if event is InputEventMouseButton:
		var e = event as InputEventMouseButton
		if e.button_index == MOUSE_BUTTON_RIGHT or e.button_index == MOUSE_BUTTON_MIDDLE:
			return  # Let right-drag orbit and middle-drag pan the 3D camera.
		var ne = InputEventMouseButton.new()
		ne.button_index = e.button_index
		ne.button_mask = e.button_mask
		ne.pressed = e.pressed
		ne.double_click = e.double_click
		ne.position = px
		ne.global_position = px
		viewport.push_input(ne, true)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		var e = event as InputEventMouseMotion
		var ne = InputEventMouseMotion.new()
		ne.button_mask = e.button_mask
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
