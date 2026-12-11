class_name HangarWorld
extends Node3D

## Procedural 3D Aerospace Orbital Hangar.
## Reacts live to OpenUI $state: $sun_elevation, $thruster_power, $bloom,
## $hull_tone — and to world_director actions (SetWorldLight, SetCamera,
## SetThrusters, SetAlertMode, SetHullTone, SpawnProbe).

signal world_state_changed(state_name: String, value: Variant)

const UITheme = preload("res://addons/openui/ui/openui_theme.gd")
const WorldScreen = preload("res://addons/openui/3d/openui_world_screen_3d.gd")

var sun: DirectionalLight3D
var world_env: WorldEnvironment
var env: Environment
var camera: Camera3D
var ship: Node3D
var dish: Node3D
var thrusters: Array = []
var strips: Array = []
var screen: Node3D
var probes: Array = []

var sun_elevation = 32.0
var thruster_power = 35.0
var bloom = 0.55
var alert_mode = "normal"
var _alert_t = 0.0
var _cam_target = Vector3(0, 1.2, 0)
var _cam_yaw = -0.7
var _cam_pitch = 0.32
var _cam_dist = 9.0
var _cam_goal = {}
var _orbiting = false

const CAM_PRESETS = {
	"overview": {"pos": Vector3(7.5, 4.2, 7.5), "look": Vector3(0, 1.4, 0)},
	"holo": {"pos": Vector3(3.6, 2.0, 3.2), "look": Vector3(2.9, 1.15, -0.6)},
	"flyby": {"pos": Vector3(-6.5, 2.4, 5.5), "look": Vector3(0, 1.6, 0)},
	"deck": {"pos": Vector3(0.2, 1.0, -5.2), "look": Vector3(0, 1.5, 0)},
}


func _ready() -> void:
	_build_environment()
	_build_deck()
	_build_ship()
	_build_screen()
	_build_camera()


func _mat(albedo: Color, metallic = 0.0, rough = 0.5, emit = Color.BLACK, emit_e = 0.0) -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.albedo_color = albedo
	m.metallic = metallic
	m.roughness = rough
	if emit_e > 0.0:
		m.emission_enabled = true
		m.emission = emit
		m.emission_energy_multiplier = emit_e
	return m


func _build_environment() -> void:
	env = Environment.new()
	var sky = Sky.new()
	var pm = ProceduralSkyMaterial.new()
	pm.sky_top_color = Color("#060A18")
	pm.sky_horizon_color = Color("#101B3C")
	pm.ground_bottom_color = Color("#04050A")
	pm.ground_horizon_color = Color("#0B1024")
	pm.sun_angle_max = 30.0
	pm.sun_curve = 0.09
	sky.sky_material = pm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.glow_enabled = true
	env.glow_intensity = bloom
	env.glow_strength = 1.1
	env.glow_bloom = bloom * 0.4
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.05
	world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	sun = DirectionalLight3D.new()
	sun.light_energy = 2.2
	sun.light_color = Color("#FFE7C4")
	sun.shadow_enabled = true
	sun.rotation_degrees = Vector3(-sun_elevation, -35, 0)
	add_child(sun)

	var fill = OmniLight3D.new()
	fill.light_color = UITheme.COBALT_HI
	fill.light_energy = 0.55
	fill.omni_range = 14.0
	fill.position = Vector3(0, 5.5, 2.0)
	add_child(fill)

	# Cool cobalt overhead rim light so the hull pops off the dark sky.
	var rim = OmniLight3D.new()
	rim.light_color = Color("#9DB8FF")
	rim.light_energy = 1.6
	rim.omni_range = 7.0
	rim.omni_attenuation = 1.4
	rim.position = Vector3(0, 4.6, -0.6)
	add_child(rim)


func _build_deck() -> void:
	# Dark metallic deck plane.
	var floor_mi = MeshInstance3D.new()
	var plane = PlaneMesh.new()
	plane.size = Vector2(40, 40)
	floor_mi.mesh = plane
	floor_mi.material_override = _mat(Color("#141926"), 0.85, 0.4)
	add_child(floor_mi)

	# Cobalt/gold grid lines via ImmediateMesh.
	var im = ImmediateMesh.new()
	var line_mat = StandardMaterial3D.new()
	line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line_mat.albedo_color = Color(UITheme.COBALT, 0.35)
	im.surface_begin(Mesh.PRIMITIVE_LINES, line_mat)
	for i in range(-10, 11):
		im.surface_add_vertex(Vector3(i * 2.0, 0.011, -20))
		im.surface_add_vertex(Vector3(i * 2.0, 0.011, 20))
		im.surface_add_vertex(Vector3(-20, 0.011, i * 2.0))
		im.surface_add_vertex(Vector3(20, 0.011, i * 2.0))
	im.surface_end()
	var grid_mi = MeshInstance3D.new()
	grid_mi.mesh = im
	add_child(grid_mi)

	# Landing pad ring.
	var pad = MeshInstance3D.new()
	var cyl = CylinderMesh.new()
	cyl.top_radius = 2.6
	cyl.bottom_radius = 2.6
	cyl.height = 0.06
	pad.mesh = cyl
	pad.material_override = _mat(Color("#1B2333"), 0.8, 0.45)
	pad.position = Vector3(0, 0.03, 0)
	add_child(pad)
	var ring = MeshInstance3D.new()
	var tor = TorusMesh.new()
	tor.inner_radius = 2.62
	tor.outer_radius = 2.72
	ring.mesh = tor
	ring.material_override = _mat(UITheme.GOLD.darkened(0.2), 0.3, 0.4, UITheme.GOLD, 1.6)
	ring.position = Vector3(0, 0.075, 0)
	add_child(ring)

	# Perimeter accent light strips (alert-mode recolor targets).
	for i in range(4):
		var strip = MeshInstance3D.new()
		var sb = BoxMesh.new()
		sb.size = Vector3(6.0, 0.06, 0.06)
		strip.mesh = sb
		var sm = _mat(UITheme.COBALT, 0.2, 0.4, UITheme.COBALT_HI, 2.0)
		strip.material_override = sm
		var ang = i * PI * 0.5 + PI * 0.25
		strip.position = Vector3(cos(ang) * 5.4, 0.12, sin(ang) * 5.4)
		strip.rotation.y = -ang
		add_child(strip)
		strips.append(sm)


func _build_ship() -> void:
	ship = Node3D.new()
	ship.position = Vector3(0, 1.5, 0)
	add_child(ship)

	var hull_mat = _mat(Color(0.28, 0.34, 0.44), 0.72, 0.28)
	hull_mat.set("metallic_specular", 0.8)
	ship.set_meta("hull_mat", hull_mat)

	# Fuselage.
	var fus = MeshInstance3D.new()
	var cap = CapsuleMesh.new()
	cap.radius = 0.55
	cap.height = 3.6
	fus.mesh = cap
	fus.material_override = hull_mat
	fus.rotation_degrees.x = 90
	ship.add_child(fus)

	# Nose cone.
	var nose = MeshInstance3D.new()
	var cone = CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.55
	cone.height = 1.0
	nose.mesh = cone
	nose.material_override = hull_mat
	nose.rotation_degrees.x = -90
	nose.position = Vector3(0, 0, 2.3)
	ship.add_child(nose)

	# Cockpit dome.
	var dome = MeshInstance3D.new()
	var sph = SphereMesh.new()
	sph.radius = 0.42
	sph.height = 0.6
	dome.mesh = sph
	var glass = StandardMaterial3D.new()
	glass.albedo_color = Color("#93ADFF")
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color.a = 0.55
	glass.metallic = 0.4
	glass.roughness = 0.08
	dome.material_override = glass
	dome.position = Vector3(0, 0.52, 0.9)
	ship.add_child(dome)

	# Swept wings.
	for side in [-1, 1]:
		var wing = MeshInstance3D.new()
		var wb = BoxMesh.new()
		wb.size = Vector3(2.2, 0.08, 1.1)
		wing.mesh = wb
		wing.material_override = hull_mat
		wing.position = Vector3(side * 1.3, -0.1, -0.55)
		wing.rotation_degrees.y = side * 18
		ship.add_child(wing)
		# Solar panel on each wing.
		var panel = MeshInstance3D.new()
		var pb = BoxMesh.new()
		pb.size = Vector3(1.6, 0.04, 0.9)
		panel.mesh = pb
		panel.material_override = _mat(Color("#12305E"), 0.6, 0.2, UITheme.COBALT, 0.7)
		panel.position = Vector3(side * 1.45, -0.05, -0.55)
		panel.rotation_degrees.y = side * 18
		ship.add_child(panel)
		# Tail fin.
	var fin = MeshInstance3D.new()
	var fb = BoxMesh.new()
	fb.size = Vector3(0.08, 0.9, 0.8)
	fin.mesh = fb
	fin.material_override = hull_mat
	fin.position = Vector3(0, 0.55, -1.5)
	ship.add_child(fin)

	# Rotating comms dish.
	dish = Node3D.new()
	dish.position = Vector3(0, 0.72, -1.1)
	ship.add_child(dish)
	var dish_mi = MeshInstance3D.new()
	var dsph = SphereMesh.new()
	dsph.radius = 0.22
	dsph.height = 0.2
	dish_mi.mesh = dsph
	dish_mi.material_override = _mat(Color("#9BA7BE"), 0.85, 0.3)
	dish_mi.scale = Vector3(1, 0.45, 1)
	dish.add_child(dish_mi)

	# Twin GPUParticles3D thruster plumes.
	for side in [-1, 1]:
		var p = GPUParticles3D.new()
		p.amount = 220
		p.lifetime = 0.9
		p.explosiveness = 0.0
		p.randomness = 0.25
		var pm = ParticleProcessMaterial.new()
		pm.direction = Vector3(0, 0, 1)
		pm.spread = 9.0
		pm.initial_velocity_min = 3.0
		pm.initial_velocity_max = 5.5
		pm.gravity = Vector3.ZERO
		pm.scale_min = 0.05
		pm.scale_max = 0.22
		var grad = Gradient.new()
		grad.set_color(0, Color("#FFD466"))
		grad.set_color(1, Color("#3557B7", 0.0))
		var gt = GradientTexture1D.new()
		gt.gradient = grad
		pm.color_ramp = gt
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 0.12
		p.process_material = pm
		var quad = QuadMesh.new()
		quad.size = Vector2(0.28, 0.28)
		var qm = StandardMaterial3D.new()
		qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		qm.vertex_color_use_as_albedo = true
		qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		qm.billboard_keep_scale = true
		p.draw_pass_1 = quad
		p.material_override = qm
		p.position = Vector3(side * 0.32, -0.05, -1.95)
		ship.add_child(p)
		thrusters.append(p)
	# Point light at the nozzle.
	var tl = OmniLight3D.new()
	tl.light_color = UITheme.GOLD
	tl.light_energy = 1.2
	tl.omni_range = 4.0
	tl.position = Vector3(0, -0.05, -2.1)
	ship.add_child(tl)
	ship.set_meta("thrust_light", tl)


func _build_screen() -> void:
	screen = WorldScreen.new()
	screen.position = Vector3(3.1, 0.15, -0.6)
	screen.rotation_degrees.y = -62
	add_child(screen)


func _build_camera() -> void:
	camera = Camera3D.new()
	camera.fov = 52
	camera.current = true
	add_child(camera)
	apply_camera_preset("overview", true)


func apply_camera_preset(preset: String, instant = false) -> void:
	var p: Dictionary = CAM_PRESETS.get(preset, CAM_PRESETS["overview"])
	var pos: Vector3 = p["pos"]
	var look: Vector3 = p["look"]
	var dir = (pos - look).normalized()
	_cam_goal = {
		"yaw": atan2(dir.x, dir.z),
		"pitch": asin(clampf(dir.y, -1.0, 1.0)),
		"dist": (pos - look).length(),
		"target": look,
	}
	if instant:
		_cam_yaw = _cam_goal["yaw"]
		_cam_pitch = _cam_goal["pitch"]
		_cam_dist = _cam_goal["dist"]
		_cam_target = _cam_goal["target"]
		_place_camera()


func _place_camera() -> void:
	var off = Vector3(
		sin(_cam_yaw) * cos(_cam_pitch),
		sin(_cam_pitch),
		cos(_cam_yaw) * cos(_cam_pitch)) * _cam_dist
	camera.position = _cam_target + off
	camera.look_at(_cam_target, Vector3.UP)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var e = event as InputEventMouseButton
		if e.button_index == MOUSE_BUTTON_RIGHT:
			_orbiting = e.pressed
		elif e.button_index == MOUSE_BUTTON_WHEEL_UP and e.pressed:
			_cam_dist = clampf(_cam_dist * 0.9, 3.0, 22.0)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN and e.pressed:
			_cam_dist = clampf(_cam_dist * 1.1, 3.0, 22.0)
	elif event is InputEventMouseMotion and _orbiting:
		var e = event as InputEventMouseMotion
		_cam_yaw -= e.relative.x * 0.005
		_cam_pitch = clampf(_cam_pitch + e.relative.y * 0.005, -0.2, 1.35)


func _process(delta: float) -> void:
	# Smooth camera interpolation toward preset goals.
	if not _cam_goal.is_empty():
		_cam_yaw = lerpf(_cam_yaw, _cam_goal["yaw"], minf(1.0, delta * 3.2))
		_cam_pitch = lerpf(_cam_pitch, _cam_goal["pitch"], minf(1.0, delta * 3.2))
		_cam_dist = lerpf(_cam_dist, _cam_goal["dist"], minf(1.0, delta * 3.2))
		_cam_target = _cam_target.lerp(_cam_goal["target"], minf(1.0, delta * 3.2))
		if _cam_target.distance_to(_cam_goal["target"]) < 0.01 and absf(_cam_dist - _cam_goal["dist"]) < 0.01:
			_cam_goal = {}
	_place_camera()

	# Dish sweep + ship hover bob.
	if dish != null:
		dish.rotation.y += delta * 0.8
	if ship != null:
		ship.position.y = 1.5 + sin(Time.get_ticks_msec() / 900.0) * 0.045

	# Thruster plumes scale with power.
	var t = thruster_power / 100.0
	for p in thrusters:
		var gp = p as GPUParticles3D
		gp.emitting = t > 0.02
		gp.amount_ratio = clampf(0.08 + t, 0.0, 1.0)
		var pm = gp.process_material as ParticleProcessMaterial
		pm.initial_velocity_min = 1.5 + t * 6.0
		pm.initial_velocity_max = 3.0 + t * 9.0
		pm.scale_max = 0.1 + t * 0.3
	if ship != null and ship.has_meta("thrust_light"):
		var tl: OmniLight3D = ship.get_meta("thrust_light")
		tl.light_energy = 0.2 + t * 2.4

	# Sun elevation -> rotation + warmth.
	var e = sun_elevation
	sun.rotation_degrees = Vector3(-clampf(e, -30, 90), -35, 0)
	if e < 0.0:
		sun.light_energy = 0.18
		sun.light_color = Color("#8FB0FF")
	elif e < 20.0:
		sun.light_energy = 1.2 + e * 0.05
		sun.light_color = Color("#FFB36B").lerp(Color("#FFE7C4"), e / 20.0)
	else:
		sun.light_energy = 2.3
		sun.light_color = Color("#FFE7C4")

	# Bloom.
	env.glow_intensity = bloom
	env.glow_bloom = bloom * 0.45

	# Alert strips pulse.
	_alert_t += delta * 6.0
	for sm in strips:
		if alert_mode == "red":
			var pulse = 1.4 + sin(_alert_t) * 1.1
			sm.emission = Color("#FF5348")
			sm.albedo_color = Color("#6E1A16")
			sm.emission_energy_multiplier = pulse
		else:
			sm.emission = UITheme.COBALT_HI
			sm.albedo_color = UITheme.COBALT
			sm.emission_energy_multiplier = 2.0

	# Probes orbit.
	for pr in probes:
		pr["ang"] += delta * pr["speed"]
		pr["node"].position = Vector3(cos(pr["ang"]) * pr["r"], pr["h"], sin(pr["ang"]) * pr["r"])


# ---------------------------------------------------------------------------
# World command + $state entry points
# ---------------------------------------------------------------------------

func on_state_changed(state_name: String, value: Variant) -> void:
	match state_name:
		"$sun_elevation": sun_elevation = float(value)
		"$thruster_power": thruster_power = float(value)
		"$bloom": bloom = float(value)
		"$hull_tone": set_hull_tone(str(value))
	world_state_changed.emit(state_name, value)


func on_world_command(cmd: String, params: Dictionary) -> void:
	match cmd:
		"SetWorldLight":
			match str(params.get("mode", "")):
				"day": sun_elevation = 55.0
				"sunset": sun_elevation = 9.0
				"night": sun_elevation = -12.0
		"SetCamera":
			apply_camera_preset(str(params.get("preset", "overview")))
		"SetThrusters":
			thruster_power = clampf(float(params.get("power", 0)), 0.0, 100.0)
		"SetAlertMode":
			alert_mode = str(params.get("mode", "normal"))
		"SetHullTone":
			set_hull_tone(str(params.get("tone", "cobalt")))
		"SpawnProbe":
			spawn_probe(str(params.get("name", "PROBE")))


func set_hull_tone(tone: String) -> void:
	if ship == null or not ship.has_meta("hull_mat"):
		return
	var m: StandardMaterial3D = ship.get_meta("hull_mat")
	match tone:
		"gold": m.albedo_color = Color("#7A5E28")
		"emerald": m.albedo_color = Color("#1F6350")
		"crimson": m.albedo_color = Color("#6E2838")
		_: m.albedo_color = Color(0.28, 0.34, 0.44)


func spawn_probe(pname: String) -> void:
	var p = MeshInstance3D.new()
	var s = SphereMesh.new()
	s.radius = 0.12
	p.mesh = s
	p.material_override = _mat(UITheme.GOLD, 0.4, 0.3, UITheme.GOLD, 2.4)
	p.name = "Probe_" + pname
	add_child(p)
	probes.append({"node": p, "ang": randf() * TAU, "speed": 0.5 + randf() * 0.5,
		"r": 3.4 + randf() * 1.2, "h": 1.6 + randf() * 1.4})
