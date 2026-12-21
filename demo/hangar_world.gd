class_name HangarWorld
extends Node3D

## Procedural 3D Orbital Planet & Ring Station showcase.
## Reacts live to OpenUI $state: $sun_elevation, $thruster_power, $bloom,
## $hull_tone — and to world-director actions (SetWorldLight, SetCamera,
## SetThrusters, SetAlertMode, SetHullTone, SpawnProbe).

signal world_state_changed(state_name: String, value: Variant)

const UITheme = preload("res://addons/openui/ui/openui_theme.gd")
const WorldScreen = preload("res://addons/openui/3d/openui_world_screen_3d.gd")

const PLANET_SHADER := """
shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;

uniform vec3 ocean_col : source_color = vec3(0.035, 0.09, 0.30);
uniform vec3 land_col : source_color = vec3(0.05, 0.24, 0.19);
uniform vec3 rim_col : source_color = vec3(0.30, 0.85, 0.72);
uniform float rim_strength = 1.8;

varying vec3 local_n;

void vertex() {
	local_n = normalize(VERTEX);
}

void fragment() {
	vec3 n = normalize(local_n);
	float c = sin(n.x * 5.1 + 1.7) * sin(n.y * 4.3 - 0.6) * sin(n.z * 5.7 + 0.9)
		+ 0.55 * sin(n.x * 9.7 - 2.1) * sin(n.y * 8.3 + 1.2) * sin(n.z * 10.1 + 0.4)
		+ 0.25 * sin(n.x * 17.3 + 0.5) * sin(n.z * 15.1 - 1.1);
	float land = smoothstep(0.16, 0.46, c);
	vec3 base = mix(ocean_col, land_col, land);
	float cap = smoothstep(0.80, 0.92, abs(n.y));
	base = mix(base, vec3(0.72, 0.80, 0.92), cap * 0.55);
	ALBEDO = base;
	ROUGHNESS = 0.55;
	SPECULAR = 0.45;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.4);
	EMISSION = rim_col * fres * rim_strength;
}
"""

var sun: DirectionalLight3D
var world_env: WorldEnvironment
var env: Environment
var sky_mat: ProceduralSkyMaterial
var camera: Camera3D
var planet: MeshInstance3D
var ring: MeshInstance3D
var ring_mat: StandardMaterial3D
var dust: GPUParticles3D
var satellite: Node3D
var sat_thruster: GPUParticles3D
var sat_light: OmniLight3D
var beacons: Array = []  # emissive materials that pulse on alert
var screen: Node3D
var probes: Array = []

var sun_elevation = 32.0
var thruster_power = 35.0
var bloom = 0.55
var alert_mode = "normal"
var _alert_t = 0.0
var _sat_ang = 0.6
var _cam_target = Vector3(0, 1.6, 0)
var _cam_yaw = -0.5
var _cam_pitch = 0.30
var _cam_dist = 10.0
var _cam_goal = {}
var _orbiting = false
var _panning = false

const CAM_PRESETS = {
	"wide": {"pos": Vector3(-4.5, 3.2, 8.6), "look": Vector3(0.5, 1.55, 0.0)},
	"zoom": {"pos": Vector3(2.55, 2.0, 5.7), "look": Vector3(2.7, 1.72, 1.9)},
	"orbit": {"pos": Vector3(-7.5, 4.6, 6.5), "look": Vector3(0.0, 1.7, 0.0)},
	# Aliases kept for tooling / older programs.
	"overview": {"pos": Vector3(-4.5, 3.2, 8.6), "look": Vector3(0.5, 1.55, 0.0)},
	"holo": {"pos": Vector3(2.55, 2.0, 5.7), "look": Vector3(2.7, 1.72, 1.9)},
	"flyby": {"pos": Vector3(-7.5, 4.6, 6.5), "look": Vector3(0.0, 1.7, 0.0)},
	"deck": {"pos": Vector3(-7.5, 4.6, 6.5), "look": Vector3(0.0, 1.7, 0.0)},
}


func _ready() -> void:
	_build_environment()
	_build_starfield()
	_build_planet()
	_build_ring()
	_build_satellite()
	_build_beacons()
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
	sky_mat = ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("#060A18")
	sky_mat.sky_horizon_color = Color("#101B3C")
	sky_mat.ground_bottom_color = Color("#04050A")
	sky_mat.ground_horizon_color = Color("#0B1024")
	sky_mat.sun_angle_max = 30.0
	sky_mat.sun_curve = 0.09
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.glow_enabled = true
	env.glow_intensity = bloom
	env.glow_strength = 1.15
	env.glow_bloom = bloom * 0.4
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.05
	world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	sun = DirectionalLight3D.new()
	sun.light_energy = 2.2
	sun.light_color = Color("#FFE7C4")
	sun.rotation_degrees = Vector3(-sun_elevation, -35, 0)
	add_child(sun)

	# Cool cobalt fill so the dark side never crushes to black.
	var fill = OmniLight3D.new()
	fill.light_color = UITheme.COBALT_HI
	fill.light_energy = 0.5
	fill.omni_range = 18.0
	fill.position = Vector3(0, 5.5, 2.0)
	add_child(fill)


func _build_starfield() -> void:
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var star = SphereMesh.new()
	star.radius = 0.05
	star.height = 0.1
	star.radial_segments = 6
	star.rings = 3
	mm.mesh = star
	mm.use_colors = true
	mm.instance_count = 700
	var rng = RandomNumberGenerator.new()
	rng.seed = 42
	for i in range(700):
		var dir = Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.15, 1), rng.randf_range(-1, 1)).normalized()
		var s = rng.randf_range(0.35, 1.6)
		var t = Transform3D(Basis().scaled(Vector3(s, s, s)), dir * 58.0)
		mm.set_instance_transform(i, t)
		var b = rng.randf_range(0.5, 1.0)
		mm.set_instance_color(i, Color(b, b, b * rng.randf_range(0.85, 1.1)))
	var sm = StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.vertex_color_use_as_albedo = true
	sm.emission_enabled = true
	sm.emission = Color.WHITE
	sm.emission_energy_multiplier = 1.4
	star.material = sm
	var mi = MultiMeshInstance3D.new()
	mi.multimesh = mm
	add_child(mi)


func _build_planet() -> void:
	planet = MeshInstance3D.new()
	var sph = SphereMesh.new()
	sph.radius = 1.45
	sph.height = 2.9
	sph.radial_segments = 96
	sph.rings = 48
	planet.mesh = sph
	var shader = Shader.new()
	shader.code = PLANET_SHADER
	var sm = ShaderMaterial.new()
	sm.shader = shader
	planet.material_override = sm
	planet.position = Vector3(-1.5, 1.8, -1.4)
	add_child(planet)


func _build_ring() -> void:
	# Tilted golden orbital ring around the planet.
	ring = MeshInstance3D.new()
	var tor = TorusMesh.new()
	tor.inner_radius = 1.95
	tor.outer_radius = 2.18
	tor.ring_segments = 128
	tor.rings = 12
	ring.mesh = tor
	ring_mat = _mat(Color("#8A6A22"), 0.4, 0.35, UITheme.GOLD, 1.7)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.albedo_color.a = 0.85
	ring.material_override = ring_mat
	ring.position = planet.position
	ring.rotation_degrees = Vector3(72, 0, 12)
	add_child(ring)

	# Orbiting dust particles along the ring.
	dust = GPUParticles3D.new()
	dust.amount = 320
	dust.lifetime = 4.0
	dust.preprocess = 4.0
	var pm = ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3(0, 1, 0)
	pm.emission_ring_radius = 2.06
	pm.emission_ring_inner_radius = 1.98
	pm.emission_ring_height = 0.05
	pm.direction = Vector3(0, 0, 0)
	pm.spread = 0.0
	pm.initial_velocity_min = 0.0
	pm.initial_velocity_max = 0.06
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.015
	pm.scale_max = 0.05
	var grad = Gradient.new()
	grad.set_color(0, Color(UITheme.GOLD, 0.9))
	grad.set_color(1, Color(UITheme.COBALT_HI, 0.0))
	var gt = GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	dust.process_material = pm
	var quad = QuadMesh.new()
	quad.size = Vector2(0.06, 0.06)
	var qm = StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.vertex_color_use_as_albedo = true
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.billboard_keep_scale = true
	dust.draw_pass_1 = quad
	dust.material_override = qm
	dust.position = planet.position
	dust.rotation_degrees = Vector3(72, 0, 12)
	add_child(dust)


func _build_satellite() -> void:
	satellite = Node3D.new()
	add_child(satellite)

	var body = MeshInstance3D.new()
	var bb = BoxMesh.new()
	bb.size = Vector3(0.22, 0.22, 0.34)
	body.mesh = bb
	body.material_override = _mat(Color(0.72, 0.76, 0.84), 0.85, 0.25)
	satellite.add_child(body)

	for side in [-1, 1]:
		var panel = MeshInstance3D.new()
		var pb = BoxMesh.new()
		pb.size = Vector3(0.55, 0.015, 0.26)
		panel.mesh = pb
		panel.material_override = _mat(Color("#12305E"), 0.6, 0.2, UITheme.COBALT, 0.9)
		panel.position = Vector3(side * 0.42, 0, 0)
		satellite.add_child(panel)

	# Glowing thruster trail.
	sat_thruster = GPUParticles3D.new()
	sat_thruster.amount = 140
	sat_thruster.lifetime = 0.7
	sat_thruster.explosiveness = 0.0
	sat_thruster.randomness = 0.2
	var pm = ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 0, 1)
	pm.spread = 8.0
	pm.initial_velocity_min = 1.4
	pm.initial_velocity_max = 2.6
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.02
	pm.scale_max = 0.09
	var grad = Gradient.new()
	grad.set_color(0, Color("#FFD466"))
	grad.set_color(1, Color("#3557B7", 0.0))
	var gt = GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt
	sat_thruster.process_material = pm
	var quad = QuadMesh.new()
	quad.size = Vector2(0.12, 0.12)
	var qm = StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.vertex_color_use_as_albedo = true
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.billboard_keep_scale = true
	sat_thruster.draw_pass_1 = quad
	sat_thruster.material_override = qm
	sat_thruster.position = Vector3(0, 0, -0.22)
	satellite.add_child(sat_thruster)

	sat_light = OmniLight3D.new()
	sat_light.light_color = UITheme.GOLD
	sat_light.light_energy = 0.8
	sat_light.omni_range = 2.5
	satellite.add_child(sat_light)


func _build_beacons() -> void:
	# Three small glowing beacons riding the orbital ring.
	for i in range(3):
		var b = MeshInstance3D.new()
		var s = SphereMesh.new()
		s.radius = 0.07
		s.height = 0.14
		b.mesh = s
		var bm = _mat(UITheme.COBALT_HI, 0.2, 0.3, UITheme.COBALT_HI, 3.0)
		b.material_override = bm
		b.position = planet.position
		add_child(b)
		beacons.append({"node": b, "mat": bm, "ang": i * TAU / 3.0})

	# Ground rim-light pillars that flare crimson on Red Alert.
	for i in range(4):
		var p = MeshInstance3D.new()
		var sb = BoxMesh.new()
		sb.size = Vector3(0.08, 0.9, 0.08)
		p.mesh = sb
		var pm = _mat(UITheme.COBALT, 0.2, 0.4, UITheme.COBALT_HI, 2.0)
		p.material_override = pm
		var ang = i * PI * 0.5 + PI * 0.25
		p.position = Vector3(cos(ang) * 4.6, 0.45, sin(ang) * 4.6)
		add_child(p)
		beacons.append({"node": p, "mat": pm, "ang": -1.0})  # ang<0 = static


func _build_screen() -> void:
	screen = WorldScreen.new()
	screen.panel_size = Vector2(2.4, 2.8)
	screen.screen_size = Vector2(720, 880)
	screen.position = Vector3(2.7, 0.35, 1.9)
	screen.rotation_degrees = Vector3(-4, -30, 0)
	add_child(screen)


func _build_camera() -> void:
	camera = Camera3D.new()
	camera.fov = 50
	camera.current = true
	add_child(camera)
	apply_camera_preset("wide", true)


func apply_camera_preset(preset: String, instant = false) -> void:
	var p: Dictionary = CAM_PRESETS.get(preset, CAM_PRESETS["wide"])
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
			if e.pressed:
				_cam_goal = {}
				if e.shift_pressed:
					_panning = true
					_orbiting = false
				else:
					_orbiting = true
					_panning = false
			else:
				_orbiting = false
				_panning = false
		elif e.button_index == MOUSE_BUTTON_MIDDLE:
			_panning = e.pressed
			if e.pressed:
				_cam_goal = {}
		elif e.button_index == MOUSE_BUTTON_WHEEL_UP and e.pressed:
			_cam_goal = {}
			_cam_dist = clampf(_cam_dist * 0.9, 2.2, 22.0)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN and e.pressed:
			_cam_goal = {}
			_cam_dist = clampf(_cam_dist * 1.1, 2.2, 22.0)
	elif event is InputEventMouseMotion:
		var e = event as InputEventMouseMotion
		if _panning:
			var scale = _cam_dist * 0.0016
			_cam_target -= camera.global_transform.basis.x * (e.relative.x * scale)
			_cam_target += camera.global_transform.basis.y * (e.relative.y * scale)
		elif _orbiting:
			_cam_yaw -= e.relative.x * 0.005
			_cam_pitch = clampf(_cam_pitch + e.relative.y * 0.005, -0.35, 1.35)


func _apply_sky() -> void:
	# Sky tint follows sun elevation: deep-space night -> golden sunset -> cobalt day.
	var e = sun_elevation
	if e < 0.0:
		sky_mat.sky_top_color = Color("#04060F")
		sky_mat.sky_horizon_color = Color("#0A1230")
		sky_mat.ground_horizon_color = Color("#070B1A")
		sun.light_energy = 0.18
		sun.light_color = Color("#8FB0FF")
	elif e < 20.0:
		var k = e / 20.0
		sky_mat.sky_top_color = Color("#0B1030").lerp(Color("#1A2B5E"), k)
		sky_mat.sky_horizon_color = Color("#3A2B14").lerp(Color("#C97A2B"), 0.55 + k * 0.4)
		sky_mat.ground_horizon_color = Color("#1A1208")
		sun.light_energy = 1.2 + e * 0.05
		sun.light_color = Color("#FFB36B").lerp(Color("#FFE7C4"), k)
	else:
		sky_mat.sky_top_color = Color("#122452")
		sky_mat.sky_horizon_color = Color("#2B4A8E")
		sky_mat.ground_horizon_color = Color("#0C1330")
		sun.light_energy = 2.3
		sun.light_color = Color("#FFE7C4")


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

	# Planet + ring rotation.
	if planet != null:
		planet.rotation.y += delta * 0.05
	if ring != null:
		ring.rotation.z += delta * 0.02

	# Satellite orbit + thruster flare.
	_sat_ang += delta * 0.35
	if satellite != null:
		var r = 2.6
		var p = Vector3(cos(_sat_ang) * r, sin(_sat_ang * 0.9) * 0.35, sin(_sat_ang) * r)
		satellite.position = planet.position + Vector3(p.x, p.y, p.z).rotated(Vector3(1, 0, 0), deg_to_rad(72))
		var ahead = planet.position + Vector3(cos(_sat_ang + 0.1) * r, sin((_sat_ang + 0.1) * 0.9) * 0.35, sin(_sat_ang + 0.1) * r).rotated(Vector3(1, 0, 0), deg_to_rad(72))
		satellite.look_at(ahead, Vector3.UP)

	var t = thruster_power / 100.0
	if sat_thruster != null:
		sat_thruster.emitting = t > 0.02
		sat_thruster.amount_ratio = clampf(0.1 + t, 0.0, 1.0)
		var pm = sat_thruster.process_material as ParticleProcessMaterial
		pm.initial_velocity_min = 0.8 + t * 3.4
		pm.initial_velocity_max = 1.4 + t * 4.6
		pm.scale_max = 0.05 + t * 0.14
	if sat_light != null:
		sat_light.light_energy = 0.2 + t * 2.2

	# Sun + sky + bloom.
	sun.rotation_degrees = Vector3(-clampf(sun_elevation, -30, 90), -35, 0)
	_apply_sky()
	env.glow_intensity = bloom
	env.glow_bloom = bloom * 0.45

	# Alert pulse: beacons, pillars, orbital ring.
	_alert_t += delta * 6.0
	var pulse = 1.5 + sin(_alert_t) * 1.1
	for bc in beacons:
		var bm: StandardMaterial3D = bc["mat"]
		if alert_mode == "red":
			bm.emission = Color("#FF5348")
			bm.albedo_color = Color("#6E1A16")
			bm.emission_energy_multiplier = pulse
		else:
			bm.emission = UITheme.COBALT_HI
			bm.albedo_color = UITheme.COBALT
			bm.emission_energy_multiplier = 2.2
	if ring_mat != null:
		if alert_mode == "red":
			ring_mat.emission = Color("#FF5348")
			ring_mat.emission_energy_multiplier = pulse
		else:
			ring_mat.emission = UITheme.GOLD
			ring_mat.emission_energy_multiplier = 1.7

	# Ring beacons ride the tilted orbit.
	for bc in beacons:
		if bc["ang"] < 0.0:
			continue
		bc["ang"] += delta * 0.35
		var a: float = bc["ang"]
		var pos = Vector3(cos(a) * 2.06, 0, sin(a) * 2.06).rotated(Vector3(1, 0, 0), deg_to_rad(72))
		bc["node"].position = planet.position + pos

	# Spawned probes orbit.
	for pr in probes:
		pr["ang"] += delta * pr["speed"]
		pr["node"].position = planet.position + Vector3(cos(pr["ang"]) * pr["r"], pr["h"], sin(pr["ang"]) * pr["r"])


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
			apply_camera_preset(str(params.get("preset", "wide")))
		"SetThrusters":
			thruster_power = clampf(float(params.get("power", 0)), 0.0, 100.0)
		"SetAlertMode":
			alert_mode = str(params.get("mode", "normal"))
		"SetHullTone":
			set_hull_tone(str(params.get("tone", "cobalt")))
		"SpawnProbe":
			spawn_probe(str(params.get("name", "PROBE")))


func set_hull_tone(tone: String) -> void:
	# Repurposed: accents the orbital ring + satellite panels.
	var col = UITheme.GOLD
	match tone:
		"gold": col = UITheme.GOLD
		"emerald": col = UITheme.EMERALD
		"crimson": col = Color("#E5484D")
		_: col = UITheme.COBALT_HI
	if ring_mat != null:
		ring_mat.emission = col
		ring_mat.albedo_color = col.darkened(0.4)


func spawn_probe(pname: String) -> void:
	var p = MeshInstance3D.new()
	var s = SphereMesh.new()
	s.radius = 0.12
	p.mesh = s
	p.material_override = _mat(UITheme.GOLD, 0.4, 0.3, UITheme.GOLD, 2.4)
	p.name = "Probe_" + pname
	add_child(p)
	probes.append({"node": p, "ang": randf() * TAU, "speed": 0.5 + randf() * 0.5,
		"r": 3.0 + randf() * 1.0, "h": 0.4 + randf() * 1.2})
