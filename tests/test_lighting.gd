extends SceneTree
## Lighting rig checks. Runs headless: builds the Environment/DirectionalLight3D
## resources and asserts their numbers, never a pixel.

const Lighting = preload("res://scripts/render/lighting.gd")

var passes: int = 0
var fails: int = 0


func _initialize() -> void:
	call_deferred("_run")


func check(name: String, ok: bool, detail: String = "") -> void:
	if ok:
		passes += 1
		print("PASS  %s" % name)
	else:
		fails += 1
		print("FAIL  %s   [%s]" % [name, detail])


func _run() -> void:
	var ids: Array = Lighting.preset_ids()
	check("presets>=4", ids.size() >= 4, "got %d" % ids.size())
	for need in ["golden_hour", "noon", "overcast", "night"]:
		check("preset %s exists" % need, Lighting.has_preset(need))

	# ---- every preset is a legal rig ------------------------------------
	for id in ids:
		var rid: String = String(id)
		var built: Dictionary = Lighting.build(rid)
		var env: Environment = built["environment"]
		var sun: DirectionalLight3D = built["sun"]
		var facts: Dictionary = built["facts"]
		check("%s has env+sun" % rid, env != null and sun != null)
		check("%s env is fresh" % rid, env != Lighting.build(rid)["environment"])
		check("%s sky assigned" % rid, env.background_mode == Environment.BG_SKY and env.sky != null)
		check("%s fog on" % rid, env.fog_enabled)
		check("%s fog density sane" % rid, float(env.fog_density) > 0.0 and float(env.fog_density) < 0.02,
			"%.5f" % float(env.fog_density))
		check("%s sun energy>0" % rid, sun.light_energy > 0.0, "%.2f" % sun.light_energy)
		check("%s sun above horizon" % rid, float(facts["sun_pitch"]) < 0.0, "%.1f" % float(facts["sun_pitch"]))
		check("%s sun colour gamut" % rid, Lighting.colour_ok(sun.light_color))
		check("%s ambient gamut" % rid, Lighting.colour_ok(env.ambient_light_color))
		check("%s shadow on" % rid, sun.shadow_enabled)
		check("%s shadow dist" % rid, sun.directional_shadow_max_distance >= 200.0)
		check("%s no glow/ssao" % rid, not env.glow_enabled and not env.ssao_enabled)

	# ---- golden hour is warm, low and hazy ------------------------------
	var gh: Dictionary = Lighting.params("golden_hour")
	var ghs: Color = gh["sun_colour"]
	check("gh sun warm (r>b)", ghs.r > ghs.b + 0.3, "%s" % str(ghs))
	check("gh sun warm (r>g)", ghs.r > ghs.g + 0.12, "%s" % str(ghs))
	var ghenv: Environment = Lighting.build("golden_hour")["environment"]
	check("gh ambient lower than noon",
		float(ghenv.ambient_light_energy) < float(Lighting.build("noon")["environment"].ambient_light_energy))
	check("gh fog warmer than noon",
		((gh["fog_colour"] as Color).r - (gh["fog_colour"] as Color).b) > ((Lighting.params("noon")["fog_colour"] as Color).r - (Lighting.params("noon")["fog_colour"] as Color).b))
	check("gh horizon warmer than zenith",
		(gh["bg_horizon"] as Color).r > (gh["bg_top"] as Color).r)
	check("gh exposure>=1", float(gh["exposure"]) >= 1.0)
	# The sun used to sit at 13 deg: a 20 m mast then threw an 86 m shadow across a
	# 420 m sea patch and read as a stray hairline at map zoom (two vision rounds
	# named it, on the live frame). 20 deg shortens it to 55 m and the measured
	# contrast against the water dropped from 23 % to 15 % — and the blur went 1.6
	# -> 3.0 so the penumbra is soft instead of a one-texel line.
	var gh_pitch: float = float(gh["sun_pitch"])
	var mast_shadow: float = 20.0 / tan(deg_to_rad(-gh_pitch))
	check("gh sun is high enough that a mast shadow stays short",
		-gh_pitch >= 20.0 and mast_shadow < 60.0,
		"%.1f deg -> %.1f m" % [gh_pitch, mast_shadow])
	# the visible sea sits 200-420 m from the camera at dist 250..320. A warm-grey fog at
	# density 0.00055 mixed ~20 % neutral into every water pixel and turned the ocean
	# charcoal (measured sRGB 80,78,77 before the fix, 29,39,56 after). Pin the transmittance
	# at the far edge of the water patch so the sea keeps its colour.
	var fg: float = float(ghenv.fog_density)
	var sea_m: float = 420.0
	var transmit: float = exp(-fg * sea_m)
	check("gh fog leaves >=90 percent at the far water edge", transmit >= 0.90, "%.3f at %.0f m" % [transmit, sea_m])
	var fcol: Color = gh["fog_colour"] as Color
	check("gh fog is not warm-neutral (b>=r)", fcol.b >= fcol.r, str(fcol))
	check("gh fog is cool enough to keep water blue", fcol.b - fcol.r >= -0.10, "%.2f" % (fcol.b - fcol.r))

	# ---- night is dark ---------------------------------------------------
	var night: Environment = Lighting.build("night")["environment"]
	check("night sun is dim", float(Lighting.build("night")["facts"]["sun_energy"]) < 0.3)
	check("night ambient dim", night.ambient_light_energy < 0.6)
	check("night bg dark", (Lighting.params("night")["bg_top"] as Color).v < 0.1)

	# ---- unknown id falls back, never crashes ---------------------------
	var fb: Dictionary = Lighting.params("does_not_exist")
	check("unknown id falls back", String(fb["id"]) == Lighting.DEFAULT_PRESET, String(fb["id"]))
	check("unknown build ok", Lighting.build("nope")["sun"] != null)

	# ---- determinism: same preset -> identical numbers ------------------
	var a: Dictionary = Lighting.params("golden_hour")
	var b: Dictionary = Lighting.params("golden_hour")
	check("params deterministic", a == b)
	var s1: DirectionalLight3D = Lighting.build("golden_hour")["sun"]
	var s2: DirectionalLight3D = Lighting.build("golden_hour")["sun"]
	check("sun rotation deterministic", s1.rotation_degrees.is_equal_approx(s2.rotation_degrees))
	check("sun energy deterministic", is_equal_approx(s1.light_energy, s2.light_energy))

	print("RESULT passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
