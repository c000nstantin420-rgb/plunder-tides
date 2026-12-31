extends RefCounted
## Light rig for Plunder Tides.
##
## One Environment + one DirectionalLight3D per build, driven by a preset dict of
## plain numbers so the look can be asserted in a headless test (no renderer needed).
## The scene (main.gd `_setup_env`) owns the nodes; this module only builds resources.

const PRESETS := {
	"golden_hour": {
		"sun_pitch": -20.0,         # degrees, negative = above the horizon
		"sun_yaw": -38.0,
		"sun_energy": 1.55,
		"sun_colour": Color(1.0, 0.74, 0.46),
		"ambient_colour": Color(0.44, 0.52, 0.64),
		"ambient_energy": 0.72,
		"bg_top": Color(0.16, 0.24, 0.42),
		"bg_horizon": Color(0.88, 0.66, 0.46),
		"fog_colour": Color(0.52, 0.56, 0.60),
		"fog_density": 0.00018,
		"fog_height": 0.0,
		"tonemap": "filmic",
		"exposure": 1.05,
	},
	"noon": {
		"sun_pitch": -62.0,
		"sun_yaw": -38.0,
		"sun_energy": 1.15,
		"sun_colour": Color(1.0, 0.96, 0.88),
		"ambient_colour": Color(0.55, 0.68, 0.78),
		"ambient_energy": 0.85,
		"bg_top": Color(0.20, 0.44, 0.72),
		"bg_horizon": Color(0.72, 0.84, 0.92),
		"fog_colour": Color(0.62, 0.76, 0.86),
		"fog_density": 0.0009,
		"fog_height": 0.0,
		"tonemap": "filmic",
		"exposure": 1.0,
	},
	"overcast": {
		"sun_pitch": -40.0,
		"sun_yaw": -20.0,
		"sun_energy": 0.45,
		"sun_colour": Color(0.80, 0.85, 0.92),
		"ambient_colour": Color(0.58, 0.63, 0.70),
		"ambient_energy": 1.05,
		"bg_top": Color(0.32, 0.38, 0.46),
		"bg_horizon": Color(0.60, 0.64, 0.68),
		"fog_colour": Color(0.55, 0.60, 0.66),
		"fog_density": 0.0026,
		"fog_height": 0.0,
		"tonemap": "filmic",
		"exposure": 0.95,
	},
	"night": {
		"sun_pitch": -8.0,
		"sun_yaw": 120.0,
		"sun_energy": 0.18,
		"sun_colour": Color(0.55, 0.66, 0.95),
		"ambient_colour": Color(0.14, 0.18, 0.30),
		"ambient_energy": 0.40,
		"bg_top": Color(0.01, 0.02, 0.06),
		"bg_horizon": Color(0.05, 0.08, 0.16),
		"fog_colour": Color(0.05, 0.08, 0.15),
		"fog_density": 0.0018,
		"fog_height": 0.0,
		"tonemap": "filmic",
		"exposure": 1.15,
	},
}

const DEFAULT_PRESET := "golden_hour"


static func has_preset(id: String) -> bool:
	return PRESETS.has(id)


static func preset_ids() -> Array:
	return PRESETS.keys()


## Plain numbers only — safe to assert in a headless test.
static func params(id: String = DEFAULT_PRESET) -> Dictionary:
	var key: String = id if PRESETS.has(id) else DEFAULT_PRESET
	var src: Dictionary = PRESETS[key]
	var out: Dictionary = src.duplicate(true)
	out["id"] = key
	return out


## Builds fresh resources every call (never shares an Environment between rigs).
static func build(id: String = DEFAULT_PRESET) -> Dictionary:
	var p: Dictionary = params(id)
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = p["bg_top"]
	sky_mat.sky_horizon_color = p["bg_horizon"]
	sky_mat.ground_bottom_color = (p["bg_top"] as Color).darkened(0.55)
	sky_mat.ground_horizon_color = p["bg_horizon"]
	sky_mat.sun_angle_max = 22.0
	sky_mat.sun_curve = 0.14
	sky_mat.sky_curve = 0.12
	sky_mat.sky_energy_multiplier = 0.85
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_color = p["ambient_colour"]
	env.ambient_light_energy = float(p["ambient_energy"])
	env.ambient_light_sky_contribution = 0.45
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC if String(p["tonemap"]) == "filmic" else Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = float(p["exposure"])
	env.fog_enabled = true
	env.fog_light_color = p["fog_colour"]
	env.fog_light_energy = 0.85
	env.fog_density = float(p["fog_density"])
	env.fog_height = float(p["fog_height"])
	env.fog_sky_affect = 0.55
	env.ssao_enabled = false            # llvmpipe: SSAO would halve the framerate
	env.glow_enabled = false
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.06
	env.adjustment_contrast = 1.04

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(float(p["sun_pitch"]), float(p["sun_yaw"]), 0.0)
	sun.light_energy = float(p["sun_energy"])
	sun.light_color = p["sun_colour"]
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 260.0
	sun.directional_shadow_split_1 = 0.1
	sun.directional_shadow_split_2 = 0.3
	sun.directional_shadow_split_3 = 0.6
	sun.shadow_blur = 3.0
	# A hard rectangle where the shadow cascade ends was visible on the island in
	# the top-left of the frame; blending the splits hides the cascade boundary.
	sun.directional_shadow_blend_splits = true
	sun.light_angular_distance = 1.2

	return {
		"environment": env,
		"sun": sun,
		"sky_material": sky_mat,
		"facts": p,
	}


## Grey-body check: is this colour inside the 0..1 gamut the renderer accepts?
static func colour_ok(c: Color) -> bool:
	return c.r >= 0.0 and c.r <= 1.0 and c.g >= 0.0 and c.g <= 1.0 \
		and c.b >= 0.0 and c.b <= 1.0 and c.a >= 0.0 and c.a <= 1.0
