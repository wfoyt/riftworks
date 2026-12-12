class_name WorldEnv
extends RefCounted
## Builds the Environment for a chamber "mood".

static func make(mood: Dictionary) -> Environment:
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = mood.get("sky_top", Color(0.20, 0.34, 0.58))
	sm.sky_horizon_color = mood.get("sky_horizon", Color(0.62, 0.66, 0.70))
	sm.ground_bottom_color = Color(0.05, 0.05, 0.06)
	sm.ground_horizon_color = mood.get("sky_horizon", Color(0.62, 0.66, 0.70)) * 0.6
	sm.sun_angle_max = 18.0
	sm.sun_curve = 0.08
	sm.sky_energy_multiplier = mood.get("sky_energy", 1.0)
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	env.ambient_light_energy = mood.get("ambient", 0.25)
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = mood.get("exposure", 1.0)
	env.tonemap_white = 12.0

	# Screen-space ray-marched reflections (the hardware RT pass refines these).
	env.ssr_enabled = true
	env.ssr_max_steps = 128
	env.ssr_fade_in = 0.1
	env.ssr_fade_out = 2.5
	env.ssr_depth_tolerance = 0.25

	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 2.2
	env.ssao_power = 1.6
	env.ssao_detail = 0.6
	env.ssao_light_affect = 0.15
	env.ssao_ao_channel_affect = 0.6

	env.ssil_enabled = true
	env.ssil_radius = 4.0
	env.ssil_intensity = 1.0

	var gi: int = Game.settings.get("gi", 2)
	if gi > 0:
		env.sdfgi_enabled = true
		env.sdfgi_use_occlusion = true
		env.sdfgi_read_sky_light = true
		env.sdfgi_bounce_feedback = 0.6
		env.sdfgi_cascades = 4 if gi >= 2 else 3
		env.sdfgi_min_cell_size = 0.12 if gi >= 2 else 0.2
		env.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_100_PERCENT
		env.sdfgi_energy = mood.get("gi_energy", 1.0)
		env.sdfgi_normal_bias = 1.1
		env.sdfgi_probe_bias = 1.1

	env.glow_enabled = true
	env.glow_normalized = true
	env.glow_intensity = 0.45
	env.glow_strength = 1.0
	env.glow_bloom = 0.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.glow_hdr_threshold = 1.6
	env.glow_hdr_scale = 2.0
	env.glow_hdr_luminance_cap = 16.0
	for i in 7:
		env.set_glow_level(i, [0.0, 0.0, 0.35, 0.8, 1.0, 0.8, 0.6][i])

	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = mood.get("fog", 0.006)
	var fog_alb: Color = mood.get("fog_albedo", Color(0.85, 0.88, 0.92))
	if mood.has("accent"):
		fog_alb = fog_alb.lerp(mood.accent, 0.12)
	env.volumetric_fog_albedo = fog_alb
	env.volumetric_fog_anisotropy = 0.4
	env.volumetric_fog_length = 80.0
	env.volumetric_fog_detail_spread = 1.5
	env.volumetric_fog_gi_inject = 0.6
	env.volumetric_fog_ambient_inject = 0.0
	env.volumetric_fog_sky_affect = 0.0
	env.volumetric_fog_temporal_reprojection_enabled = true
	env.volumetric_fog_temporal_reprojection_amount = 0.85

	if Game.cmd.has("directonly"):
		# debug: direct lighting only (RT calibration)
		env.volumetric_fog_enabled = false
		env.ambient_light_energy = 0.0
		env.ssil_enabled = false
		env.ssao_enabled = false
		env.sdfgi_enabled = false
	if Game.cmd.has("noglow"):
		env.glow_enabled = false
	env.adjustment_enabled = true
	env.adjustment_contrast = mood.get("contrast", 1.06)
	env.adjustment_saturation = mood.get("saturation", 1.08)
	env.adjustment_brightness = 1.0
	return env

## Rift (portal) cameras render linear HDR without tonemap/glow; the main camera
## tonemaps everything once so views through rifts match the room exactly.
static func make_portal_env(main_env: Environment) -> Environment:
	var e: Environment = main_env.duplicate()
	e.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	e.tonemap_exposure = 1.0
	e.tonemap_white = 1.0
	e.glow_enabled = false
	e.adjustment_enabled = false
	var off: String = Game.cmd.get("pvoff", "")
	for f in off.split(",", false):
		match f:
			"gi": e.sdfgi_enabled = false
			"ssr": e.ssr_enabled = false
			"ssao": e.ssao_enabled = false
			"ssil": e.ssil_enabled = false
			"fog": e.volumetric_fog_enabled = false
	return e
