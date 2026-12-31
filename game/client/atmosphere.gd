class_name Atmosphere
extends Node3D
## Sun, moon, sky, fog, cloud shadows, rain and lightning. The time of day and the
## storm come from the sim, so every player would see the same weather.

# hour, sun/moon colour, light energy, sky top, horizon, ambient energy
const KEYS := [
	[0.0, Color(0.56, 0.70, 1.00), 0.95, Color(0.050, 0.100, 0.210), Color(0.130, 0.220, 0.350), 1.90],
	[4.8, Color(0.56, 0.70, 1.00), 0.85, Color(0.070, 0.120, 0.250), Color(0.210, 0.260, 0.390), 1.60],
	[6.3, Color(1.00, 0.62, 0.38), 1.25, Color(0.260, 0.400, 0.640), Color(0.950, 0.700, 0.540), 1.05],
	[8.5, Color(1.00, 0.89, 0.72), 1.45, Color(0.230, 0.480, 0.740), Color(0.780, 0.860, 0.880), 0.74],
	[13.0, Color(1.00, 0.96, 0.87), 1.60, Color(0.210, 0.480, 0.780), Color(0.740, 0.860, 0.910), 0.76],
	[16.5, Color(1.00, 0.86, 0.64), 1.50, Color(0.240, 0.460, 0.700), Color(0.860, 0.830, 0.760), 0.74],
	[18.6, Color(1.00, 0.60, 0.36), 1.40, Color(0.280, 0.330, 0.580), Color(0.940, 0.610, 0.460), 1.05],
	[20.2, Color(0.55, 0.62, 0.95), 0.75, Color(0.090, 0.130, 0.280), Color(0.270, 0.270, 0.420), 1.50],
	[24.0, Color(0.56, 0.70, 1.00), 0.95, Color(0.050, 0.100, 0.210), Color(0.130, 0.220, 0.350), 1.90]]

const RAIN_DEPTH := 90.0

var night := 0.0
var _sun := DirectionalLight3D.new()
var _env := Environment.new()
var _sky := ProceduralSkyMaterial.new()
var _mats: Array[ShaderMaterial] = []
var _rain: GPUParticles3D
var _drift := Vector2(0.13, 0.41)
var _flash := 0.0
var _max_shadow := 300.0
var _next_flash := 4.0

func setup(low: bool) -> void:
	_sun.shadow_enabled = true
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL if low else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_max_shadow = 190.0 if low else 300.0
	_sun.directional_shadow_max_distance = _max_shadow
	_sun.directional_shadow_fade_start = 0.9
	_sun.shadow_bias = 0.22 # thin, curved sails speckle themselves at the default 0.1
	_sun.shadow_normal_bias = 3.0
	_sun.shadow_opacity = 0.85
	add_child(_sun)
	var sky := Sky.new()
	sky.sky_material = _sky
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	_env.background_mode = Environment.BG_SKY
	_env.sky = sky
	# A flat ambient colour: cheaper than relighting from the sky as it changes.
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_env.tonemap_white = 1.6
	_env.fog_enabled = true
	_env.fog_mode = Environment.FOG_MODE_DEPTH
	_env.fog_depth_curve = 1.06
	_env.fog_sky_affect = 0.25
	_env.adjustment_enabled = true
	_env.adjustment_saturation = 1.04
	_env.adjustment_contrast = 1.04
	if not low:
		_env.glow_enabled = true
		_env.glow_intensity = 0.63
		_env.glow_hdr_threshold = 1.5
	if not low and RenderingServer.get_current_rendering_method() == "forward_plus":
		_env.ssao_enabled = true
		_env.ssao_radius = 1.6
		_env.ssao_intensity = 1.6
	var we := WorldEnvironment.new()
	we.environment = _env
	add_child(we)
	_make_rain(260 if low else 700)

## Spend the whole shadow map on what the camera can see: `depths` is the nearest
## and farthest sea in view. Zoomed out or tilted low it falls back to the limit.
func fit_shadows(depths: Vector2) -> void:
	var reach := minf(depths.y * 1.15, _max_shadow) # the last tenth is the fade
	_sun.directional_shadow_max_distance = reach
	_sun.directional_shadow_split_1 = clampf(lerpf(depths.x, reach, 0.4) / reach, 0.1, 0.9)

## Materials listed here follow the clouds and the night.
func track(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("sea_tex", preload("res://client/textures/sea.png"))
	_mats.append(mat)

func untrack(mat: ShaderMaterial) -> void:
	_mats.erase(mat)

func update(delta: float, sim: SimWorld, rig: CameraRig, sea: Vector2) -> void:
	var h := sim.hour
	var i := 0
	while i < KEYS.size() - 2 and h > float(KEYS[i + 1][0]):
		i += 1
	var a: Array = KEYS[i]
	var b: Array = KEYS[i + 1]
	var t := clampf(inverse_lerp(a[0], b[0], h), 0.0, 1.0)
	var storm := sim.storm
	night = 1.0 - smoothstep(4.8, 6.8, h) + smoothstep(18.3, 20.2, h)
	var light: Color = (a[1] as Color).lerp(b[1], t)
	var top: Color = (a[3] as Color).lerp(b[3], t).lerp(Color(0.16, 0.20, 0.25) * (1.0 - night * 0.75), storm * 0.8)
	var horizon: Color = (a[4] as Color).lerp(b[4], t).lerp(Color(0.40, 0.46, 0.50) * (1.0 - night * 0.75), storm * 0.8)

	# Sun by day, moon by night; the light dims to nothing while they swap over.
	var by_day := h > 5.6 and h < 19.2
	var arc := inverse_lerp(5.6, 19.2, h) if by_day else fposmod(h - 19.2, 24.0) / 10.4
	var elevation := maxf(sin(arc * PI) * (62.0 if by_day else 50.0), 16.0)
	_sun.rotation_degrees = Vector3(-elevation, lerpf(-118.0, 42.0, arc), 0)
	var swap := smoothstep(0.0, 0.05, minf(arc, 1.0 - arc))

	_next_flash -= delta
	if storm > 0.55 and _next_flash <= 0.0:
		_flash = randf_range(0.6, 1.0)
		_next_flash = randf_range(0.12, 0.2) if randf() < 0.35 else randf_range(5.0, 13.0)
	_flash = move_toward(_flash, 0.0, delta * 3.5)

	_sun.light_color = light.lerp(Color(0.8, 0.88, 1.0), _flash)
	_sun.light_energy = lerpf(a[2], b[2], t) * swap * (1.0 - storm * 0.55) + _flash * 2.2
	_sky.sky_top_color = top
	_sky.sky_horizon_color = horizon
	_sky.ground_horizon_color = horizon
	_sky.ground_bottom_color = top.darkened(0.3)
	_env.ambient_light_color = top.lerp(horizon, 0.55).lerp(Color.WHITE, 0.12)
	_env.ambient_light_energy = lerpf(a[5], b[5], t) + _flash * 0.6
	_env.fog_light_color = horizon
	_env.fog_depth_begin = lerpf(138.0, 68.0, storm)
	_env.fog_depth_end = lerpf(720.0, 420.0, storm)

	_drift += Vector2.from_angle(sim.wind_to) * -delta * 0.0085 * sim.wind_strength
	var clouds := Vector4(_drift.x, _drift.y, lerpf(0.43, 0.92, storm), lerpf(0.43, 0.19, night))
	# Unlit effects have no sun of their own, so tint them to match the scene.
	var lum := clampf(_sun.light_energy * 0.42 + _env.ambient_light_energy * 0.42, 0.0, 1.0)
	var tint := (light.lerp(_env.ambient_light_color, 0.35) * lerpf(lum, 0.34, night)).lerp(Color.WHITE, 0.35 * (1.0 - night))
	for m in _mats:
		m.set_shader_parameter("clouds", clouds)
		m.set_shader_parameter("night", night)
		m.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
		m.set_shader_parameter("sea_focus", sea)
		m.set_shader_parameter("sky_color", horizon)
		m.set_shader_parameter("storm", storm)

	_rain.emitting = storm > 0.25
	_rain.visible = _rain.visible or _rain.emitting
	_rain.amount_ratio = clampf((storm - 0.2) * 1.3, 0.05, 1.0)
	_aim_rain(sim.wind_to, storm, rig)

## Rain fills the camera's view, not a spot on the sea, so it covers the screen at
## any zoom and tilt. It is built for RAIN_DEPTH metres and scaled to the zoom.
func _aim_rain(wind_to: float, storm: float, rig: CameraRig) -> void:
	var size := clampf(rig.distance * 1.1, 45.0, 120.0) / RAIN_DEPTH
	var view := rig.cam.global_basis.orthonormalized()
	_rain.global_transform = Transform3D(view.scaled(Vector3.ONE * size), rig.cam.global_position)
	var wind := Vector2.from_angle(wind_to) * 14.0 * storm
	var fall := view.inverse() * Vector3(wind.x, -46, wind.y).normalized()
	var pm := _rain.process_material as ParticleProcessMaterial
	pm.direction = fall
	# Half the view at mid depth, and room for drops that fall in from outside.
	var tall := tan(deg_to_rad(rig.cam.fov * 0.5)) * RAIN_DEPTH
	var screen := get_viewport().get_visible_rect().size
	pm.emission_box_extents = Vector3(tall * screen.x / maxf(screen.y, 1.0), tall, RAIN_DEPTH * 0.42)
	pm.emission_shape_offset = Vector3(0, 0, -RAIN_DEPTH * 0.58) - fall * 50.0 * float(_rain.lifetime) * 0.5

func _make_rain(amount: int) -> void:
	_rain = GPUParticles3D.new()
	_rain.amount = amount
	_rain.lifetime = 0.8
	_rain.emitting = false
	_rain.visible = false
	_rain.local_coords = true
	_rain.visibility_aabb = AABB(Vector3(-160, -120, -160), Vector3(320, 240, 320))
	_rain.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Y_TO_VELOCITY
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.spread = 1.5
	pm.initial_velocity_min = 46.0
	pm.initial_velocity_max = 54.0
	pm.gravity = Vector3.ZERO
	_rain.process_material = pm
	var streak := BoxMesh.new()
	streak.size = Vector3(0.035, 1.7, 0.035)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.78, 0.88, 0.95, 0.33)
	streak.material = mat
	_rain.draw_pass_1 = streak
	add_child(_rain)
