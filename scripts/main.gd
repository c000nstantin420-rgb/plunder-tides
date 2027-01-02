extends Node3D
## Plunder Tides — sailing loop, combat, looting, wanted system, port contact.
## Ship damage rules live in scripts/combat/ship_sim.gd; this file drives it.

const WaterBody = preload("res://scripts/render/water_body.gd")
const TerrainChunks = preload("res://scripts/render/terrain_chunks.gd")
const CameraRig = preload("res://scripts/render/camera_rig.gd")
const ShipMesh = preload("res://scripts/render/ship_mesh.gd")
const HUD = preload("res://scripts/ui/hud.gd")
const Chart = preload("res://scripts/ui/chart.gd")
const WakeTrail = preload("res://scripts/render/wake_trail.gd")
const CrewFigure = preload("res://scripts/render/crew_figure.gd")
const PortTown = preload("res://scripts/render/port_town.gd")
const ShipSim = preload("res://scripts/combat/ship_sim.gd")
const Duel = preload("res://scripts/combat/duel.gd")
const ShipRide = preload("res://scripts/render/ship_ride.gd")
const Ocean = preload("res://scripts/render/ocean.gd")
const CombatScreen = preload("res://scripts/ui/combat_screen.gd")
const PirateFlag = preload("res://scripts/render/pirate_flag.gd")
const PiratesMod = preload("res://scripts/ai/pirates.gd")
const CrewGenScript = preload("res://scripts/crew/crew_gen.gd")
const MerchantAI = preload("res://scripts/ai/merchant.gd")
const NavyAI = preload("res://scripts/ai/navy.gd")
const DirectorAI = preload("res://scripts/ai/director.gd")
const EngagementMod = preload("res://scripts/ai/engagement.gd")
const MarketMod = preload("res://scripts/econ/market.gd")
const YardMod = preload("res://scripts/econ/shipyard.gd")
const TavernMod = preload("res://scripts/econ/tavern.gd")
const GovMod = preload("res://scripts/econ/governor.gd")
const RosterMod = preload("res://scripts/crew/roster.gd")
const Treasure = preload("res://scripts/quest/treasure.gd")
const Expedition = preload("res://scripts/quest/expedition.gd")
const CombatFX = preload("res://scripts/render/combat_fx.gd")
const Lighting = preload("res://scripts/render/lighting.gd")
const MonsterMesh = preload("res://scripts/render/monster_mesh.gd")
const MonsterAI = preload("res://scripts/ai/monster.gd")
const SirenAI = preload("res://scripts/ai/siren.gd")
const Prisoner = preload("res://scripts/crew/prisoner.gd")
const Contracts = preload("res://scripts/quest/contracts.gd")
const Layout = preload("res://scripts/ship/layout.gd")
const RepMod = preload("res://scripts/econ/rep.gd")
const RegionEventsMod = preload("res://scripts/events/region_events.gd")
const EventResolve = preload("res://scripts/events/event_resolve.gd")
const WhaleSpawner = preload("res://scripts/world/whale_spawner.gd")
const Whaling = preload("res://scripts/combat/whaling.gd")
const WhaleMesh = preload("res://scripts/render/whale.gd")
const HarpoonFX = preload("res://scripts/render/harpoon_fx.gd")
const SettingsScreen = preload("res://scripts/ui/settings_screen.gd")
const Tutorial = preload("res://scripts/quest/tutorial.gd")
const TutorialScreen = preload("res://scripts/ui/tutorial_screen.gd")
const TitleMenu = preload("res://scripts/ui/title_menu.gd")

const GAME_MINUTES_PER_SEC := 1.0

## ONE COMBAT: the side view. The sailing map used to carry its own guns as well —
## PORT/STBD loosed round shot at a target hull while a separate 2D screen ran the duel —
## and the playtest could not tell which of the two was the real fight. Worse, a sea
## broadside could never open a duel, so the mission's step-6 card promised a gunfight the
## check could not accept. The sea guns are dead for good: the PORT/STBD controls are gone
## from the HUD and every sea-side firing path (`_fire_side`, `_enemy_fire`) sits behind
## this constant. What combat leaves on the sea view is only the DECISION — BOARD, ENGAGE
## (inside 400 m) or GRAPPLE (inside 25 m) — and every shot after that is fired on the
## side screen, where the fight can also be broken off.
const SEA_GUNS := false
const ENGAGE_RANGE_M := 400.0   # inside this the BOARD button reads ENGAGE
const GRAPPLE_RANGE_M := 25.0   # inside this it reads GRAPPLE and the duel opens locked
const BREAK_SEP_MIN_M := 180.0  # BREAK OFF leaves the two hulls at least this far apart
const BREAK_SEP_MAX_M := 260.0  # and never further apart than this
const BREAK_RELOAD_S := 12.0    # neither crew can bear guns again before this runs out


var world = null
var water
var terrain
var cam_rig
var hud
var chart
var wake
var crew_mat: StandardMaterial3D
var crew_root: Node3D
var towns: Dictionary = {}
## Streaming budget for the port towns. A cold build is 56-390 ms, and _sync_towns
## used to build EVERY port inside 1100 m in one physics tick: four towns, one
## ~650 ms frame. It now builds at most one town per call (the call itself moved to
## _process, so a physics catch-up cannot run it eight times in one rendered frame)
## and stops once the measured build time has eaten the frame's budget.
const TOWN_BUILD_BUDGET_MS := 8.0
var town_builds: int = 0
## Total measured build time of the last _sync_towns() call.
var town_build_ms: float = 0.0

var sim = null                 # ShipSim for the player
var shipdef: Dictionary = {}
var enemies: Array = []        # [{node, sim, def_id, kind, name, dead}]
var projectiles: Array = []
var splashes: Array = []
var wrecks: Array = []
var ports: Array = []
var port_nodes: Dictionary = {}

var world_time: float = 0.0
var log_lines: Array = []
var _spawn_t: float = 0.0
var _day_t: float = 0.0
var _rng := RandomNumberGenerator.new()
var _crew_gen = null
var combat = null
var duel = null
var _duel_target = null
var _pirates = null
var _flag_rng: RandomNumberGenerator = null
var _flag_mod = null
var _prompt: String = ""
var _ground_log_t: float = -10.0
var _omen_t: float = -100.0
var _board_cd: float = 0.0
## Seconds until the guns can bear again after a BREAK OFF (both crews reloading).
var _reload_t: float = 0.0
## AI-initiated engagement: the hostile side of the one combat. A hostile that gets
## in range bears down, telegraphs for 3 s and then opens the duel herself — without
## this the player could sail through every pirate and every patrol without a fight.
var _ai_engage = EngagementMod.new()
var _ai_engage_target = null
var _ai_prev_heading: float = 0.0
## The one-line warning the HUD carries while the telegraph runs ("he means to fight").
var _ai_warn: String = ""
## Duel volleys this action, latched so the mission sees the shot a duel ended on.
var _tut_duel_shots: int = 0

var _near_port: Dictionary = {}
var _chart_open: bool = false
var _captured: bool = false
var _director = null
var _navy_brain = null
var _price = null
var _yard_m = null
var _tavern_m = null
var _gov_m = null
var fate = null
const FATE_PATH := "res://scripts/loop/fate.gd"
var crew_screen = null
var _crew_t: float = 0.0
var _recent_loot: float = 0.0
var _roster = RosterMod.new()
var _treasure = Treasure.new()
var _exped = Expedition.new()
var wind = null
var course = null
const Cargo = preload("res://scripts/ship/cargo.gd")
const WIND_PATH := "res://scripts/sea/wind.gd"
const COURSE_PATH := "res://scripts/sea/course.gd"
var _last_heading: float = 0.0
var _luff_log_t: float = -50.0
var _wind_cache: Dictionary = {}
var _course_step_cache: Dictionary = {}
var _ride_len: float = 0.0  # hull length, cached from the player mesh AABB
## The player hull's own waterline model, cached per node: draft, freeboard, length,
## beam and the mesh waterline offset (see ship_ride.hull_info). Keyed on the node's
## instance id because a REFIT rebuilds PlayerShip with a different hull mesh, and a
## stale cache would pose the new ship with the old one's waterline.
var _ride_hull_cache: Dictionary = {}
var _wind_cache_t: float = -1.0

# combat feedback (scripts/render/combat_fx.gd) + sinking wrecks
var fx = null
var beasts: Array = []            # sea monsters / sirens as real entities (see _beast_step)
var _beast_mesh_cache: Dictionary = {}
var _beast_mats: Dictionary = {}
var _beast_cd: float = 0.0
var _beast_log_t: float = -100.0
var _beast_msg: String = ""
var _prisoner = null
var _contracts = null
var fx_pool: Array = []
var fx_views: Array = []          # [{p: Dictionary, node: MeshInstance3D}]
var sinkers: Array = []           # [{node, t, ttl, pos, heading, draft, spin}]
var _fx_smoke_cd: float = 0.0
var _fx_shared: Dictionary = {}   # kind -> {mesh, material} built once
var _light_rig: Dictionary = {}
var _events = null                # region events (scripts/events/region_events.gd)
var _event_t: float = 0.0         # game minutes since the last roll
const EVENT_ROLL_MINUTES := 95.0  # one roll per ~1.6 game hours of sailing
## Dismasting (contract round 3): below this much rig the mast is over the side — half
## the drive, half the helm, and the canvas lies across the deck in the renderer.
const DISMAST_SAIL := 0.15
const DISMAST_FACTOR := 0.5
## Stick dead zones: below these the stick counts as released, which is what hands
## the ship back to the helm's course throttle and course heading.
const THRUST_DEADZONE := 0.06
const HELM_DEADZONE := 0.06
## Fastest the autopilot may swing her, rad/s (~29 deg/s): without a rate limit the
## proportional term overshot and the held course oscillated.
const HELM_RATE_MAX := 0.5
const DISMAST_TILT := 1.05
var _dismast_log_t: float = -100.0

# --- whaling (scripts/world/whale_spawner.gd + scripts/combat/whaling.gd) --------
## The sea half of the loop: one pod manager, one MeshInstance3D per animal, one
## whaling.gd fight per whale that has an iron in her, and one visible iron + tow line
## per shot. Nothing here is decorative: the HUD hint, the HARPOON key and the cargo
## all read the same live state.
const WHALE_RECT := 4800.0            # the bound rect stepped around the ship, metres
const WHALE_HINT_DIST := 120.0        # surfaced whale within this range raises the hint
## How far a boat iron reaches. It used to be 25 m, which could NEVER be reached: the pod
## manager spooks a whale for ever whenever the boat is inside 60 m (SPOOK_DEAD_DIST),
## whatever the speed, so parking in iron range meant parking inside the radius that
## makes her run — measured 761 s at 40 m, hint '', ironed=false. 90 m is past the 60 m
## dead ring and inside the 140 m band where a slow approach (<= 4 kn) does not spook
## her, so a boat can close under the spook speed, slow down and throw. Measured: from
## 120 m at 4.8 kn, easing to 3.5 kn at 87 m, the iron is home in ~13 s (test_main_glue).
const HARPOON_RANGE_M := 90.0
const HARPOON_SPEED_KN := 4.0         # faster than that and she sounds instead
const KN_PER_MS := 1.9438
const MAX_HARPOONS_DRAWN := 6         # irons on screen at once (three per animal max)
## The tow line is drawn three times a hand's width. A 3.5 cm hemp line is correct and
## invisible: at chart distance (50 m) it projects to well under a pixel, so the player
## sees an iron with no line and reads it as a bug. 10 cm still reads as rope up close.
const HARPOON_LINE_WIDTH := 0.105
var _whale_sea = null                 # WhaleSpawner
var _whale_views: Dictionary = {}     # whale id -> {node, parts, built, length, scale}
var _whale_fights: Dictionary = {}    # whale id -> Whaling (created on the first iron)
var _harpoons: Array = []             # [{id, state, node, rope, index, damage}]
var _whale_hint: String = ""
var _whale_hint_id: String = ""
var _whale_hint_dist: float = -1.0
var _whale_body_mat: StandardMaterial3D = null
var _iron_mat: StandardMaterial3D = null
var _tow_mat: StandardMaterial3D = null
var _iron_meshes: Dictionary = {}     # seed -> ArrayMesh (the iron only varies by seed)

# --- settings (scripts/ui/settings_screen.gd) -----------------------------------
const CAM_BASE_DIST := 120.0          # CameraRig default, before the zoom preference
var settings_screen = null
var _settings: Dictionary = {}

# --- title menu (scripts/ui/title_menu.gd, playtest 2 B1) ------------------------
## The entry point. The NAME `title_menu` is part of the contract: onboarding's modal
## probe reads `main.title_menu` and treats an open title as a modal, so it is not
## renamed. It is a plain Node that owns its own CanvasLayer at layer 50.
var title_menu = null
## True when the boot read a save off disk (the menu then offers CONTINUE).
var _loaded_save: bool = false
## False while the title is the entry point: the sea does not move and the mission does
## not poll until one of CONTINUE / NEW VOYAGE is picked.
var _voyage_started: bool = false
## SETTINGS was picked from the title: closing the panel returns to the menu instead of
## the sea, because no voyage has started yet.
var _title_pending_settings: bool = false
## Dock radius from `_dock_logic`: the ship is "in" a port inside this, and sailing out
## of it is the leaving-a-port checkpoint the save is written on.
const DOCK_RADIUS_M := 80.0
var _was_in_port: bool = false

# --- tutorial (scripts/quest/tutorial.gd + scripts/ui/tutorial_screen.gd) -------
const TUT_ACK_S := 0.8                # the completed step stays on the card this long
const TUT_FOE_SPEED := 0.2            # m/s hull speed of the lesson hull: she is limping,
                                      # a fraction of the player's 4.8 m/s, so a full-sail
                                      # run-down closes 350 m -> 70 m in about a minute
const IRONS_LOG_GAP := 7.0            # seconds between "in irons" log lines
var _tut = null
var tutorial_screen = null
var _tut_ctx: Dictionary = {}
var _tut_active: bool = false         # a save that already finished the mission stays finished
var _tut_card_step: int = -1          # last step the card was opened for; HIDE sticks
var _tut_close_t: float = -1.0        # world_time to close the "complete" card at
var _shots_fired: int = 0             # volleys of the action; the duel counts its own (SEA_GUNS=false means only a test or the duel moves it)
var _tut_prize: bool = false          # a prize was actually taken this session
var _tut_boarding_won: bool = false   # a boarding party took a deck this session
var _tut_break_off: bool = false      # a BREAK OFF happened this session (the escape proof)
var _tut_foe_spawned: bool = false
## Player acts this step: the mission's first three steps used to close on state the
## autopilot delivered by itself (step 3 passed with ZERO input on the boot point of
## sail; step 1's 2.0 kn came from the helm's own 0.8 throttle; step 2 closed the
## frame AUTO-HELM was tapped). The lesson is paid for a real act by a hand on the
## controls, so main latches these here and publishes them through the ctx keys the
## module already reads (throttle / course_on / point_of_sail). They reset whenever
## the step changes.
var _tut_act_step: String = ""
var _tut_act_throttle: float = 0.0
var _tut_act_helm: bool = false
var _tut_act_helm_trim: bool = false
var _tut_act_has_target: bool = false
var _tut_act_target: Vector2 = Vector2.ZERO
var _tut_ack_i: int = -1              # step just earned, flashed on the card for TUT_ACK_S
var _tut_ack_until: float = -1.0
var _tip: String = ""                 # one-line HUD cue: irons, autopilot holding the chase
var _irons_log_t: float = -99.0

func _ready() -> void:
	# ONE entry point, and the save is read BEFORE anything on this scene is built: the
	# seed, the world, the crew and the purse all come from the save on disk, exactly as
	# a fresh boot builds them when there is none (playtest 2, B1: the save was ignored).
	_loaded_save = Game.load_game()
	if not _loaded_save:
		Game.new_game(Game.seed_value)
	# The purse summary (TitleMenu.summarize) reads the day off the player, and the save
	# carries both: keep the player's day honest for the whole session.
	Game.player["day"] = Game.day
	_rng.seed = 20261231
	_crew_gen = CrewGenScript.new(Game.seed_value)
	_director = DirectorAI.new(Game.seed_value)
	_navy_brain = NavyAI.new(Game.seed_value)
	_price = MarketMod.Price.new(DB.section("goods"), Game.seed_value)
	_yard_m = YardMod.Yard.new(DB.section("ships"), DB.section("upgrades"), DB.section("items"))
	_tavern_m = TavernMod.Tavern.new(DB.section("crew_archetypes"), CrewGenScript, Game.seed_value)
	_gov_m = GovMod.Governor.new(DB.section("navy_tiers"), Game.seed_value)
	if ResourceLoader.exists(FATE_PATH):
		fate = load(FATE_PATH).new()
	if ResourceLoader.exists(WIND_PATH):
		var WS = load(WIND_PATH)
		wind = WS.new(Game.seed_value)
		if wind.has_method("set_land_probe"):
			wind.set_land_probe(func(pt: Vector2) -> bool:
				return world != null and world.is_land(pt.x, pt.y))
		if wind.has_method("set_region_namer") and world != null and world.has_method("region"):
			wind.set_region_namer(Callable(world, "region"))
	# helm/course module (wave 6): owns the held course, the target and the route preview
	if ResourceLoader.exists(COURSE_PATH):
		var CS = load(COURSE_PATH)
		course = CS.new(wind, func(pt: Vector2) -> bool:
			return world != null and world.is_land(pt.x, pt.y))
		if sim != null and not sim.ship.is_empty():
			course.set_course_deg(rad_to_deg(float(sim.ship.heading)))
	_setup_env()
	fx = CombatFX.new(Game.seed_value)
	_fx_shared.clear()
	_prisoner = Prisoner.new(Game.seed_value)
	_contracts = Contracts.new(Game.seed_value)
	_events = RegionEventsMod.new()
	var WG = load("res://scripts/world/world_gen.gd")
	if WG != null:
		world = WG.new(Game.seed_value)
	cam_rig = CameraRig.new()
	add_child(cam_rig)
	water = WaterBody.new()
	add_child(water)
	water.setup(world)
	terrain = TerrainChunks.new()
	add_child(terrain)
	terrain.setup(world)
	wake = WakeTrail.new()
	add_child(wake)
	hud = HUD.new()
	hud.main = self
	add_child(hud)
	# the close button on every panel routes back here, so the HUD never touches game state
	hud.dialog_closed.connect(func(): hud.set_dialog({}))
	crew_screen = load("res://scripts/ui/crew_screen.gd").new()
	add_child(crew_screen)
	crew_screen.close()
	chart = Chart.new()
	chart.main = self
	add_child(chart)
	# side-view battle screen: closed until a ship is engaged
	combat = CombatScreen.new()
	combat.main = self
	add_child(combat)
	combat.close()
	_pirates = PiratesMod.new(Game.seed_value)
	_flag_rng = RandomNumberGenerator.new()
	_flag_rng.seed = Game.seed_value + 7
	_flag_mod = PirateFlag.new()
	crew_mat = CrewFigure.figure_material()
	_boot_player()
	if world != null:
		ports = world.ports()
	_sync_ports()
	_setup_whaling()
	_setup_settings()
	# The title is the entry point and owns the screen from here on: the sea behind it
	# has already been built (it must be, so CONTINUE can land in the right world), but
	# nothing moves and no card opens until a row is picked. `title_menu` is the name the
	# onboarding modal probe reads.
	title_menu = TitleMenu.new()
	title_menu.main = self
	add_child(title_menu)
	title_menu.picked.connect(_on_title_picked)
	_show_title(_loaded_save)
	_setup_tutorial()

func _setup_env() -> void:
	var rig: Dictionary = Lighting.build("golden_hour")
	var we := WorldEnvironment.new()
	we.environment = rig["environment"]
	we.name = "Rig"
	add_child(we)
	var sun: DirectionalLight3D = rig["sun"]
	sun.name = "Sun"
	add_child(sun)
	_light_rig = rig

# ------------------------------------------------------------------ player

func _boot_player() -> void:
	# A rebuild (NEW VOYAGE after a load) must not leave the old hull in the tree.
	_drop_player_visual()
	var crew: Array = Game.player.get("crew", [])
	if crew.is_empty():
		for i in 3:
			crew.append(_crew_gen.make(_rng, "deckhand", {"gender": "m" if i != 1 else "f"}))
		Game.player["crew"] = crew
	# The save carries the whole live ship dict (def_id, name, pos, hull, cargo): build
	# THIS hull and THIS berth, not always a stock skiff at the spawn point. A save with
	# no ship (an old file, or a fresh captain) builds the stock skiff as before.
	var saved: Dictionary = _saved_ship()
	var def_id: String = String(saved.get("def_id", "skiff"))
	if (DB.ship(def_id) as Dictionary).is_empty():
		def_id = "skiff"
	shipdef = _ship_def(def_id)
	var ship_name: String = String(saved.get("name", "Black Wake"))
	if ship_name == "":
		ship_name = "Black Wake"
	sim = ShipSim.new(Game.seed_value)
	sim.setup(shipdef, ship_name, crew)
	var gun_ids := _guns_for(shipdef)
	if not gun_ids.is_empty():
		sim.equip_cannons(gun_ids)
	sim.ship.pos = world.spawn_point() if world != null else Vector2.ZERO
	sim.ship.heading = 0.0
	sim.ship.sail_open = 0.0
	sim.ship["cargo_cap"] = int(shipdef.get("cargo", 8))
	_restore_ship(saved)
	Game.player["ship"] = sim.ship
	_spawn_player_visual()


## The ship dictionary the save restored, or {} for a fresh captain.
func _saved_ship() -> Dictionary:
	var s: Variant = Game.player.get("ship", null)
	if s is Dictionary:
		return s
	return {}


## Lay a restored ship dict over a freshly set-up sim. Only fields that are actually in
## the save are touched, and everything is clamped, so an old or odd file cannot hand the
## player a negative hull or an infinite position. `pos` is the one that matters most: a
## captain who quits in a harbour must load back into that harbour.
func _restore_ship(saved: Dictionary) -> void:
	if saved.is_empty():
		return
	var p: Variant = saved.get("pos", null)
	if p is Vector2:
		var pos: Vector2 = p
		if is_finite(pos.x) and is_finite(pos.y) and world != null and not world.is_land(pos.x, pos.y):
			sim.ship.pos = pos
	var hdg: float = float(saved.get("heading", sim.ship.get("heading", 0.0)))
	if is_finite(hdg):
		sim.ship.heading = wrapf(hdg, -PI, PI)
	var sail: float = float(saved.get("sail_open", 0.0))
	sim.ship.sail_open = clampf(sail, 0.0, 1.0)
	var sail_hp: float = float(saved.get("sail_hp", 1.0))
	sim.ship["sail_hp"] = clampf(sail_hp, 0.0, 1.0)
	var hmax: float = float(saved.get("hull_max", sim.ship.get("hull_max", 0.0)))
	if hmax > 0.0:
		sim.ship["hull_max"] = hmax
		sim.ship["hull"] = clampf(float(saved.get("hull", hmax)), 0.0, hmax)
	else:
		sim.ship["hull"] = clampf(float(saved.get("hull", sim.ship.get("hull", 0.0))), 0.0,
			float(sim.ship.get("hull_max", 0.0)))
	var cap: Variant = saved.get("cargo_cap", null)
	if cap != null and int(cap) > 0:
		sim.ship["cargo_cap"] = int(cap)
	var cargo: Variant = saved.get("cargo", null)
	if cargo is Dictionary:
		sim.ship["cargo"] = (cargo as Dictionary).duplicate(true)
	# a hull that was already going down must not load back as a fight waiting to happen
	if float(sim.ship.get("hull", 0.0)) <= 0.0:
		sim.ship["hull"] = maxf(1.0, float(sim.ship.get("hull_max", 1.0)) * 0.25)


## Free the live hull mesh (a NEW VOYAGE rebuilds PlayerShip and must not leave the old
## one floating beside the new one). Called before the sim is replaced.
func _drop_player_visual() -> void:
	if sim == null or sim.ship.is_empty():
		return
	var old = sim.ship.get("node", null)
	if old != null and is_instance_valid(old):
		var parent = old.get_parent()
		if parent != null:
			parent.remove_child(old)
		old.queue_free()
	crew_root = null

func _guns_for(def: Dictionary) -> Array:
	var out: Array = []
	var cal: int = int(def.get("cannon_max", 4))
	var slots: int = int(def.get("cannon_slots", 1))
	var cand: Array = [4, 6, 12, 18, 24, 32]
	var pick: int = 4
	for c in cand:
		if c <= cal:
			pick = c
	var cd: Dictionary = DB.cannon("cannon_%d_round" % pick)
	if cd.is_empty():
		return out
	for i in slots:
		var gun: Dictionary = cd.duplicate(true)
		# Every gun on every hull carries the round, chain and grape loads in her
		# locker (duel._eligible_guns reads `loads`). Without it CHAIN and GRAPE
		# answered "no_guns" on every player hull: the only gun dict equipped was
		# cannon_<n>_round and a round gun only served round shot.
		gun["loads"] = ["round", "chain", "grape"]
		out.append(gun)
	return out

func _ship_def(id: String) -> Dictionary:
	var d: Dictionary = DB.ship(id)
	if not d.is_empty():
		return d
	return {"id": "skiff", "name": "Fishing Skiff", "hull": 60.0, "crew_max": 4, "crew_min": 1,
		"cargo": 8, "speed": 5.0, "turn": 1.6, "cannon_slots": 1, "cannon_max": 4,
		"size": {"length": 6.5, "beam": 2.4, "masts": 1}, "tier": 0}

func _spawn_player_visual() -> void:
	var size: Dictionary = shipdef.get("size", {"length": 6.5, "beam": 2.4, "masts": 1})
	var guns: int = maxi(1, int(shipdef.get("cannon_slots", 1)))
	var built: Dictionary = ShipMesh.build(float(size.get("length", 6.5)), float(size.get("beam", 2.4)), int(size.get("masts", 1)), {
		"class": String(shipdef.get("id", "skiff")),
		"cannons": guns,
		"flag_colour": "#b8322a",
		"sail_hp": 1.0,
	})
	var n := Node3D.new()
	n.name = "PlayerShip"
	var hull := MeshInstance3D.new()
	hull.name = "Hull"
	hull.mesh = built["hull"]
	hull.material_override = ShipMesh.hull_material(true)
	# The built deck height, so the ride model can tell the deck from the masthead
	# the hull mesh AABB also carries (see _ride_hull / ship_ride.hull_info).
	hull.set_meta("deck_y", float(built.get("deck_y", -1.0)))
	n.add_child(hull)
	var sails := MeshInstance3D.new()
	sails.name = "Sails"
	sails.mesh = built["sails"]
	sails.material_override = ShipMesh.sail_material()
	n.add_child(sails)
	# A pirate ship always flies the black flag: small pennant at the stern, procedural mesh,
	# vertex colours only. It is the player's mark at chart range.
	if PirateFlag != null and built.has("length"):
		var jack := MeshInstance3D.new()
		jack.name = "PirateFlag"
		jack.mesh = _flag_mod.flag_mesh(_flag_rng, 1.7, 1.05)
		var jmat := StandardMaterial3D.new()
		jmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		jmat.vertex_color_use_as_albedo = true
		jmat.cull_mode = BaseMaterial3D.CULL_DISABLED
		jack.material_override = jmat
		# Anchor to the hull's own bounds: a hand-picked y read as "floating behind the
		# ship" because every hull class has a different deck height.
		var hb: AABB = (built["hull"] as Mesh).get_aabb()
		jack.position = Vector3(0.0, hb.position.y + hb.size.y * 0.74,
			hb.position.z + hb.size.z * 0.10)
		n.add_child(jack)
	crew_root = Node3D.new()
	crew_root.name = "Crew"
	n.add_child(crew_root)
	# Map-zoom marker: at dist 250 a 6.5 m hull projects to 12 x 53 px, which is a
	# brown dot on a navy sea. A thin gold ring under the hull keeps the player
	# findable from the chart distances; it fades out as the camera comes in close
	# (see _process). The dark outline underneath is not decoration: over a sand
	# beach or pale shallows the gold ring alone vanishes into the background.
	var marker := Node3D.new()
	marker.name = "Marker"
	# 2.2 m up: a wave crest tops out at 1.6 m, and a marker at 0.22 m lost segments
	# to every swell that passed under it (the ring read as broken).
	marker.position = Vector3(0.0, 2.2, 0.0)
	var half_l: float = float(size.get("length", 6.5)) * 0.5
	for spec in [
		{"name": "Outline", "inner": 1.16, "outer": 1.50, "col": Color(0.03, 0.05, 0.06)},
		{"name": "Ring", "inner": 1.24, "outer": 1.40, "col": Color(0.98, 0.84, 0.42)},
	]:
		var mi := MeshInstance3D.new()
		mi.name = String(spec["name"])
		var ring := TorusMesh.new()
		ring.inner_radius = half_l * float(spec["inner"])
		ring.outer_radius = half_l * float(spec["outer"])
		ring.rings = 40
		ring.ring_segments = 4
		mi.mesh = ring
		var mmat := StandardMaterial3D.new()
		mmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mmat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mmat.albedo_color = Color(spec["col"], 0.0)
		mmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		mi.material_override = mmat
		marker.add_child(mi)
	# Heading arrow: a flat gold wedge outside the ring, pointing down the bow (+X is
	# the hull's forward axis). At chart distances a 7.8 m hull is 12 px wide, so the
	# only honest way to read the face of the ship is this wedge: it tells the player
	# which way the boat is pointed without zooming in.
	var bow := MeshInstance3D.new()
	bow.name = "Bow"
	var bverts := PackedVector3Array([
		Vector3(7.6, 0.0, 0.0), Vector3(5.3, 0.0, 1.25), Vector3(5.3, 0.0, -1.25)
	])
	var barr: Array = []
	barr.resize(Mesh.ARRAY_MAX)
	barr[Mesh.ARRAY_VERTEX] = bverts
	barr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2])
	var bmesh := ArrayMesh.new()
	bmesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, barr)
	bow.mesh = bmesh
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	bmat.albedo_color = Color(0.98, 0.84, 0.42, 0.0)
	bmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	bow.material_override = bmat
	marker.add_child(bow)
	n.add_child(marker)
	add_child(n)
	sim.ship["built"] = built
	sim.ship["node"] = n

func _player_node() -> Node3D:
	var n = sim.ship.get("node", null)
	return n


## The player hull's own waterline model, read once off the Hull mesh AABB and cached
## per node. `length` is the mesh's LONG horizontal axis and `beam` the short one —
## the old code read size.z, which on these hulls is the 2.65 m beam, so a 7.5 m
## skiff was posed as a 14 m ship. `deck_y` (the built deck height) is published as
## deck_freeboard so a caller can tell the deck from the masthead the AABB also
## carries.
func _ride_hull(node: Node3D) -> Dictionary:
	if node == null or not is_instance_valid(node):
		return ShipRide.hull_info(AABB(), -1.0)
	var id: int = node.get_instance_id()
	if int(_ride_hull_cache.get("node_id", -1)) == id and not (_ride_hull_cache.get("hull", {}) as Dictionary).is_empty():
		return _ride_hull_cache["hull"]
	var aabb := AABB()
	var deck_y: float = -1.0
	var mi := node.find_child("Hull", true, false)
	if mi != null and mi is MeshInstance3D and (mi as MeshInstance3D).mesh != null:
		aabb = (mi as MeshInstance3D).mesh.get_aabb()
		deck_y = float((mi as MeshInstance3D).get_meta("deck_y", -1.0))
	var hull: Dictionary = ShipRide.hull_info(aabb, deck_y)
	_ride_hull_cache = {"node_id": id, "hull": hull}
	_ride_len = float(hull.get("length", 0.0))
	return hull


# ------------------------------------------------------------------ input

func _unhandled_input(event: InputEvent) -> void:
	# The entry point owns the keyboard before the pick (the title itself, or the settings
	# panel opened from it): a stray M, E or ESC behind it must not move the game that
	# has not started yet.
	if not _voyage_started:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_E:
				on_dock_pressed()
			KEY_ESCAPE:
				if settings_screen != null and settings_screen.is_open():
					settings_screen.close()
				elif crew_screen != null and crew_screen.is_open():
					crew_screen.close()
				elif chart != null and chart.is_open():
					chart.hide_chart()
				elif hud != null and not hud.dialog.is_empty():
					hud.set_dialog({})
			KEY_H:
				_whale_harpoon()
			KEY_X:
				_whale_cut(false)
			KEY_V:
				_whale_cut(true)
			KEY_M:
				_toggle_chart()
			KEY_C:
				_toggle_crew()
			KEY_F:
				if _dig_ready():
					_dig()
			KEY_T:
				_toggle_helm()
			KEY_G:
				if _is_chased():
					_jettison(0.25)
				else:
					_offer_jettison()

# ------------------------------------------------------------------ loop

## Rendering-rate work. The streaming calls used to sit at the end of
## _physics_process, where a slow frame can run several physics ticks — eight calls
## to _sync_towns on a 2 fps frame, i.e. every town again in a single rendered
## frame. Running them once per rendered frame is what "one town per frame" and
## "one heavy chunk per frame" actually mean to the player.
func _process(_delta: float) -> void:
	if sim == null or sim.ship.is_empty():
		return
	# SETTINGS picked from the title: no voyage has started, so closing the panel goes
	# back to the menu with a fresh summary instead of dropping the player into the sea.
	if _title_pending_settings:
		if settings_screen == null or not settings_screen.is_open():
			_title_pending_settings = false
			_show_title(_save_exists())
	# The entry point owns the screen before the pick: no town streams behind it, and the
	# HUD's own 0.75 s auto-onboarding timer must not leave the six-card overlay open
	# under it. The pick path opens onboarding on purpose (hud.show_onboarding_if_needed()).
	if not _voyage_started:
		if hud != null and hud.onboarding_open():
			hud.onboarding.close()
		return
	_sync_towns()
	_refresh_focus()

func _physics_process(delta: float) -> void:
	if sim == null or sim.ship.is_empty():
		return
	# Nothing moves while the title is up: the clock does not tick, the mission does not
	# poll and a held throttle cannot put the hull under way. The title's own
	# `_unhandled_input` still works (it is a Node, not a paused subtree). The gate is on
	# the LIVE loop only: a headless suite that took the node out of the engine's physics
	# loop and steps the sea by hand asked for that seam, so it is not frozen by the menu.
	if not _voyage_started and is_physics_processing():
		# The web bridge still gets its snapshot while the entry point is up (it needs
		# the title's rows to press one), but the voyage itself is frozen.
		_web_publish(delta)
		return
	world_time += delta
	# The mission reads live state every frame, so it gets to see the frame the duel
	# freezes the map on; it runs before that early-out on purpose.
	_tutorial_step(delta)
	# A duel owns both ships while the side-view fight is up: the sea map freezes so the
	# two clocks cannot fight over the same sims (duel.step() steps them itself).
	if _combat_open(delta):
		_tick_days(delta)
		return
	_drive_player(delta)
	sim.step(delta)
	_ai_step(delta)
	# The other half of one combat: a hostile that closes inside her own range bears
	# down, warns for 3 s and then opens the duel herself.
	_ai_engagement_step(delta)
	_beast_step(delta)
	_whale_step(delta)
	_spawn_enemies(delta)
	_update_projectiles(delta)
	_update_sinkers(delta)
	_fx_step(delta)
	_gore_tick(delta)
	_update_wrecks(delta)
	_dock_logic()
	_update_tip()
	_recover_corpse()
	_tick_days(delta)
	_heat_tick(delta)
	if crew_screen != null and crew_screen.is_open():
		_crew_t += delta
		if _crew_t >= 0.75:
			_crew_t = 0.0
			crew_screen.refresh(Game.player.get("crew", []), sim.ship, _crew_state())
	_sync_crew_figures()
	var node := _player_node()
	if node != null and is_instance_valid(node):
		# The hull rides the actual swell (see ship_ride.gd): the MESH WATERLINE -
		# not the keel and not the deck - is put on the sampled surface, pitched
		# about the beam axis and rolled about the length axis, and lifted only as
		# much as it takes to keep the deck dry.
		var ride_wind: float = float(Game.player.get("wind_speed", 10.0))
		var water_w := func(off: Vector2, tt: float, ww: float) -> float:
			return Ocean.height(sim.ship.pos + off, tt, ww)
		var ride: Dictionary = ShipRide.place(water_w, ride_wind, world_time * 1.0,
			_ride_hull(node), float(sim.ship.heading))
		node.position = Vector3(sim.ship.pos.x, float(ride["y"]), sim.ship.pos.y)
		node.rotation.y = PI * 0.5 - float(sim.ship.heading)
		# The hull is modelled with its LENGTH along local +x and its BEAM along +z,
		# so pitch is a rotation about z and roll a rotation about x - with the roll
		# negated because a positive rotation about +x puts the starboard side down
		# while ship_ride counts "+starboard up" as positive. These two used to be
		# swapped, which heeled the hull into the wave instead of pitching it.
		node.rotation.z = deg_to_rad(float(ride["pitch_axis_deg"]))
		node.rotation.x = deg_to_rad(float(ride["roll_axis_deg"]))
		var sails := node.get_node_or_null("Sails")
		if sails != null:
			var dismasted: bool = float(sim.ship.sail_hp) < DISMAST_SAIL
			sails.visible = float(sim.ship.sail_hp) > 0.05
			sails.scale = Vector3(1.0, clampf(float(sim.ship.sail_open), 0.15, 1.0), 1.0)
			sails.rotation.z = DISMAST_TILT if dismasted else 0.0
		var marker := node.get_node_or_null("Marker")
		if marker != null:
			var a: float = clampf((cam_rig.dist - 120.0) / 70.0, 0.0, 1.0)
			marker.visible = a > 0.01
			# Screen-constant ring: the torus keeps a >= 32 px radius at every zoom
			# instead of shrinking to 22 px at the chart limit. Without this the ring
			# itself turns into a hairline at dist 320.
			var ring_node := marker.get_node_or_null("Ring")
			if ring_node != null and ring_node.mesh is TorusMesh:
				var inner: float = maxf(float((ring_node.mesh as TorusMesh).inner_radius), 0.01)
				var vh: float = maxf(get_viewport().get_visible_rect().size.y, 1.0)
				var focal: float = (vh * 0.5) / tan(deg_to_rad(cam_rig.cam.fov * 0.5))
				var s: float = clampf(32.0 * cam_rig.dist / (inner * focal), 1.0, 2.4)
				marker.scale = Vector3(s, 1.0, s)
			for part in marker.get_children():
				var pm = part.material_override
				if pm == null:
					continue
				var col: Color = Color(0.03, 0.05, 0.06) if String(part.name) == "Outline" \
					else Color(0.98, 0.84, 0.42)
				pm.albedo_color = Color(col, a * (0.55 if String(part.name) == "Outline" else 0.92))
	if float(sim.ship.hull) <= 0.0 and not _captured:
		_capture_player()
	_web_publish(delta)

# ------------------------------------------------------------------ web test bridge

## Publishes a compact snapshot of the game state on `window.__pt` every 0.25 s when the
## game runs as a web export, so the Playwright/CDP webtest can assert on real numbers
## (position, speed, hull, gold, touch rectangles) instead of squinting at pixels.
## Never touches anything on desktop builds: OS.has_feature("web") is false there.
var _web_t: float = 0.0
var _web_on: bool = false

func _web_publish(delta: float) -> void:
	if not _web_on:
		if not OS.has_feature("web"):
			return
		_web_on = true
	_web_t -= delta
	if _web_t > 0.0:
		return
	_web_t = 0.25
	var s: Dictionary = sim.ship
	var sp: Vector2 = s.get("pos", Vector2.ZERO)
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var ws: Vector2 = DisplayServer.window_get_size()
	var jv: Vector2 = hud.joy_vec if hud != null else Vector2.ZERO
	var st: Dictionary = hud_state()
	var d: Dictionary = {
		"booted": true,
		"title": title_menu != null and title_menu.is_open(),
		"t": float(world_time),
		"fps": float(Engine.get_frames_per_second()),
		"viewport": [vp.x, vp.y], "window": [ws.x, ws.y],
		"pos": [sp.x, sp.y],
		"heading": float(s.get("heading", 0.0)),
		"speed": float(s.get("speed", 0.0)),
		"sail_open": float(s.get("sail_open", 1.0)),
		"sail_hp": float(s.get("sail_hp", 1.0)),
		"hull": float(s.get("hull", 0.0)), "hull_max": float(s.get("hull_max", 0.0)),
		"water": float(s.get("water", 0.0)),
		"gold": float(Game.player.get("gold", 0.0)),
		"renown": int(Game.player.get("renown", 0)),
		"crew": int(st.get("crew", 0)), "crew_max": int(st.get("crew_max", 0)),
		"day": int(Game.day), "clock": String(st.get("clock", "")),
		"region": String(st.get("region", "")),
		"point": String(st.get("point", "")),
		"captured": _captured,
		"dialog": not String(st.get("prompt", "")).is_empty(),
		"prompt": String(st.get("prompt", "")),
		"joy": [jv.x, jv.y],
		"dist": float(cam_rig.dist) if cam_rig != null else 0.0,
		"enemies": enemies.size(), "beasts": beasts.size(),
		"chart": chart != null and chart.is_open(),
		"crew_screen": crew_screen != null and crew_screen.is_open(),
		"dialog_open": hud != null and not hud.dialog.is_empty(),
		"rects": hud.touch_rects() if hud != null else {},
		"log": String((log_lines as Array)[0]) if (log_lines as Array).size() > 0 else "",
	}
	JavaScriptBridge.eval("window.__pt = " + JSON.stringify(d) + ";", true)

func _drive_player(delta: float) -> void:
	var joy: Vector2 = hud.joy_vec
	var joy_thr: float = -joy.y
	var turn_in: float = joy.x
	var spd: float = float(shipdef.get("speed", 5.0)) * float(Game.player.get("speed_mult", 1.0))
	# dismasted: half the drive and half the helm until the rig is repaired
	var dismast: float = DISMAST_FACTOR if float(sim.ship.get("sail_hp", 1.0)) < DISMAST_SAIL else 1.0
	if dismast < 1.0 and world_time - _dismast_log_t > 14.0:
		_dismast_log_t = world_time
		_add_log("Dismasted — the rig is over the side", Color(0.9, 0.55, 0.35))
	spd *= dismast
	# --- the helm gets her under way -----------------------------------------
	# A SET course used to hold a heading only: the throttle stayed shut, so the
	# player had to push the stick to get way on — and a push changes the heading
	# they just dialled. With a course on, the helm now opens the canvas to the
	# point-of-sail target, the stick only overrides WHILE it is pushed, and the
	# dialled course is never touched by a throttle push.
	var course_on: bool = bool(Game.player.get("course_on", false)) and course != null
	var thr_pushed: bool = absf(joy_thr) > THRUST_DEADZONE
	var turn_pushed: bool = absf(turn_in) > HELM_DEADZONE
	# A hand on the controls, for the mission's first three steps: the helm's own
	# throttle and the course it holds are not acts by the player.
	if thr_pushed:
		_tut_act_throttle = maxf(_tut_act_throttle, clampf(joy_thr, 0.0, 1.0))
	if turn_pushed:
		_tut_act_helm = true
	var hdg: float = float(sim.ship.heading)
	var wf: Dictionary = _wind_field()
	var force: float = 1.0
	var pos_name: String = "running"
	if wind != null:
		var wdir: Vector2 = wf.get("dir", Vector2(1, 0))
		pos_name = String(wind.point_of_sail(wdir, hdg))
		force = float(wind.speed_factor(float(wf.get("speed", 8.0)), pos_name, 1.0))
		if absf(angle_difference(hdg, _last_heading)) > 0.02 and absf(float(sim.ship.speed)) > 0.4:
			var tc: float = wind.tack_cost(_last_heading, hdg, wdir)
			if tc > 0.0:
				sim.ship.speed = maxf(0.0, float(sim.ship.speed) - tc)
				if world_time - _luff_log_t > 20.0:
					_luff_log_t = world_time
					_add_log("Sails luff as she comes about", Color(0.85, 0.8, 0.6))
	_last_heading = hdg
	var auto_thr: float = 0.0
	if course_on and course.has_method("autopilot_throttle"):
		auto_thr = float(course.call("autopilot_throttle", pos_name))
	var throttle: float = clampf(joy_thr, 0.0, 1.0)
	if course_on and not thr_pushed:
		# no stick on the throttle: the helm's own target. Releasing the stick hands
		# the ship back to the course instead of leaving her adrift.
		throttle = auto_thr
	sim.ship.sail_open = clampf(throttle, 0.0, 1.0)
	sim.ship.speed = move_toward(float(sim.ship.speed), throttle * spd * force * Cargo.speed_factor(sim.ship.cargo, int(sim.ship.get("cargo_cap", 8))), spd * 0.55 * delta)
	var frac: float = clampf(absf(float(sim.ship.speed)) / maxf(spd, 0.1), 0.0, 1.0)
	var turn_rate: float = float(shipdef.get("turn", 1.2)) * float(Game.player.get("turn_mult", 1.0)) * dismast * (0.25 + 0.75 * frac)
	if absf(float(sim.ship.speed)) > 0.05:
		# On a course the stick is a HELM OVERRIDE while it is pushed: she turns, the
		# dialled course does not move, and releasing her hands her back to the helm.
		if not course_on or turn_pushed:
			sim.ship.heading = float(sim.ship.heading) + turn_in * turn_rate * delta
	if course_on:
		# The helm module owns the course: steering through it keeps the target alive and
		# makes her beat upwind instead of shimmying on the meridian. The joystick never
		# nudges the course — `course.nudge_course()` is the explicit helm control (the
		# -1/+1/SET buttons), because a throttle push must not rotate the heading the
		# player just dialled.
		_course_step_cache = course.step(delta, sim.ship.pos, float(sim.ship.heading),
			absf(float(sim.ship.speed)) * 1.9438)
		Game.player["course"] = deg_to_rad(course.course_deg())
		var steer: float = clampf(float(_course_step_cache.get("steer", 0.0)), -0.35, 0.35)
		var err_a: float = wrapf(float(_course_step_cache.get("course", sim.ship.heading))
			- float(sim.ship.heading), -PI, PI)
		var gain: float = 1.0 if absf(err_a) < 0.15 else 0.7
		if not turn_pushed:
			# Rate-limited: the P term on its own swung the heading +-20 deg either side
			# of the course for ever (measured 19.9 deg off after 6 s on a 90 deg turn).
			sim.ship.heading = float(sim.ship.heading) + clampf(steer * gain + err_a * 0.8,
				-HELM_RATE_MAX, HELM_RATE_MAX) * delta
	elif bool(Game.player.get("course_on", false)):
		var crs: float = float(Game.player.get("course", sim.ship.heading))
		crs = wrapf(crs + turn_in * 0.55 * delta, -PI, PI)
		Game.player["course"] = crs
		var err: float = wrapf(crs - float(sim.ship.heading), -PI, PI)
		sim.ship.heading = float(sim.ship.heading) + clampf(err * 2.2, -1.0, 1.0) * float(shipdef.get("turn", 1.2)) * delta * (0.25 + 0.75 * frac)
	var dir := Vector2(sin(float(sim.ship.heading)), -cos(float(sim.ship.heading)))
	var next: Vector2 = sim.ship.pos + dir * float(sim.ship.speed) * delta
	if world != null and world.is_land(next.x, next.y):
		sim.ship.speed = -float(sim.ship.speed) * 0.2
		sim.apply_hit(1.2, "round", next, {"leak_chance": 0.0})
		if world_time - _ground_log_t > 2.5:
			_ground_log_t = world_time
			_add_log("Grounding — hull scraped", Color(0.9, 0.5, 0.3))
		# slide along the coast instead of stopping dead
		var slide_a: Vector2 = sim.ship.pos + Vector2(-dir.y, dir.x) * float(sim.ship.speed) * delta
		var slide_b: Vector2 = sim.ship.pos - Vector2(-dir.y, dir.x) * float(sim.ship.speed) * delta
		if not world.is_land(slide_a.x, slide_a.y):
			next = slide_a
		elif not world.is_land(slide_b.x, slide_b.y):
			next = slide_b
		else:
			next = sim.ship.pos
	sim.ship.pos = next
	if wind != null:
		var cur: Vector2 = wind.current(sim.ship.pos, Game.day)
		var wdir2: Vector2 = wf.get("dir", Vector2(1, 0))
		var lw: float = deg_to_rad(wind.leeway_angle(hdg, wdir2, absf(float(sim.ship.speed))))
		var drift: Vector2 = wdir2 * sin(lw) * absf(float(sim.ship.speed))
		var cand: Vector2 = sim.ship.pos + (cur + drift) * delta
		if world == null or not world.is_land(cand.x, cand.y):
			sim.ship.pos = cand
		Game.player["wind_speed"] = float(wf.get("speed", 0.0))
		Game.player["point_of_sail"] = pos_name
		Game.player["drift"] = (cur + drift).length()
		# In irons is a dead end with no explanation: the hull hangs at walking pace and
		# nothing says why. Say it, at most once every IRONS_LOG_GAP seconds.
		if pos_name == "in_irons" and absf(float(sim.ship.speed)) < 1.5 \
				and world_time - _irons_log_t > IRONS_LOG_GAP:
			_irons_log_t = world_time
			_add_log("In irons — the wind is dead ahead. Fall off to fill the sails.",
				Color(0.9, 0.7, 0.4))
	wake.push(sim.ship.pos - dir * 3.5, absf(float(sim.ship.speed)))
	wake.tick(delta)
	if hud.fire_flags.get("pump", false):
		sim.pump_bilge(0, delta)
	# The sea view does not fire (SEA_GUNS): `_fire_side` and the PORT/STBD controls it
	# belonged to are gone, so there is no sea-side broadside to gate here.
	# The single action button: BOARD, ENGAGE or GRAPPLE. Which one it is (and what a
	# press may do) comes from engage_action(); the HUD paints its label from the same
	# function, so the button can never promise a fight the press will not open.
	if hud.fire_flags.get("board", false) and _board_cd <= 0.0:
		_board_cd = 1.2
		hud.fire_flags["board"] = false
		_engage()
	_board_cd = maxf(0.0, _board_cd - delta)
	_reload_t = maxf(0.0, _reload_t - delta)


# ------------------------------------------------------------------ combat

## ONE source of truth for the action button. `main` reads this to decide what a press
## does, the HUD reads it to paint the label, and the mission's step-6 card speaks the
## same 400 m, so a button can never promise a fight the press will not open.
##   "none"     no hostile afloat / a fight is already running
##   "board"    she is further off than 400 m — the button explains why it does nothing
##   "engage"   inside 400 m: the press opens the side-view action
##   "grapple"  inside 25 m: the press opens it with the hulls already locked
func engage_action() -> String:
	if sim == null or sim.ship.is_empty():
		return "none"
	if duel != null or (combat != null and combat.is_open()):
		return "none"
	var e = _closest_enemy(1.0e9)
	if e == null:
		return "none"
	var d: float = sim.ship.pos.distance_to(e.sim.ship.pos)
	if d < GRAPPLE_RANGE_M:
		return "grapple"
	if d < ENGAGE_RANGE_M:
		return "engage"
	return "board"


## The label the HUD paints on the action button (also used by the tests).
func engage_label() -> String:
	match engage_action():
		"grapple":
			return "GRAPPLE"
		"engage":
			return "ENGAGE"
		_:
			return "BOARD"


## One muted line for the state under the button: why BOARD is inert, or what ENGAGE
## will do. The reload clock from a BREAK OFF wins over everything else.
func engage_hint() -> String:
	if _reload_t > 0.0:
		return "Guns reloading — %d s" % int(ceil(_reload_t))
	match engage_action():
		"grapple":
			return "Alongside — grapple and board"
		"engage":
			# short enough for the 210 px chip under the button at 11 px
			return "In range — opens the side fight"
		_:
			if _closest_enemy(1.0e9) == null:
				return "No ship in range"
			return "Too far — close to %d m" % int(ENGAGE_RANGE_M)


## The muted sea-view prompt that makes the consequence visible before the player reads
## a button: inside 400 m the water itself says ENGAGE, alongside says GRAPPLE, and past
## 400 m it says what is missing. Empty while a duel is open (the side screen has it),
## and empty when the nearest contact is not a fight the player can actually see: the
## mission's lesson hull waits 320..350 m off from the first frame — inside the 400 m
## this line speaks — so an ungated prompt read "ENEMY IN RANGE" on step 1 with nothing
## on the water.
func _engage_prompt() -> String:
	if sim == null or sim.ship.is_empty():
		return ""
	if duel != null or (combat != null and combat.is_open()):
		return ""
	var e = _prompt_target()
	if e == null:
		return ""
	var d: float = sim.ship.pos.distance_to((e.sim.ship as Dictionary).pos)
	if d < GRAPPLE_RANGE_M:
		return "ENEMY ALONGSIDE  ·  GRAPPLE"
	if d < ENGAGE_RANGE_M:
		return "ENEMY IN RANGE  ·  ENGAGE"
	# Past the engage range the prompt says NOTHING: the action button already reads
	# BOARD and its hint carries "Too far — close to 400 m", so a third line naming a
	# range the player cannot reach is noise on the water — and at step 1 it was the
	# only thing on screen naming an enemy nobody could see.
	return ""


## The nearest contact the sea prompt may speak about: afloat, hostile and — during
## the mission's first five steps — not its own lesson hull. This is deliberately NOT
## `engage_action()`'s source of truth: the action button's 400 m / 25 m rules (and the
## labels the HUD paints from them) are pinned by tests/test_engage.gd and must not
## move; only the prompt line reads this.
func _prompt_target():
	if sim == null or sim.ship.is_empty():
		return null
	var best = null
	var bd: float = 1.0e9
	for e in enemies:
		if not _contact_is_hostile(e):
			continue
		var d: float = sim.ship.pos.distance_to((e.sim.ship as Dictionary).pos)
		if d < bd:
			bd = d
			best = e
	return best


## A contact the player can actually fight, and therefore the only one the sea may
## announce. Two gates, both required:
##   1. afloat — not taken, not sunk, not sinking, hull left, sim alive. A hulk with
##      no hull left, a ship already going down and one that got away are all
##      "no enemy" for the prompt;
##   2. HOSTILE — kind pirate/navy, or a merchant the player has provoked (the same
##      `EngagementMod.is_hostile` the AI-initiation loop reads). A neutral,
##      unprovoked merchant sailing past is traffic, not an enemy: testing only
##      afloat-ness announced "ENEMY IN RANGE · ENGAGE" on tutorial step 1 for 35 of
##      35 frames from a merchant 399 m off, and the action button then offered a
##      fight against a hull that had done nothing.
func _contact_is_hostile(e) -> bool:
	if e == null or not (e is Dictionary):
		return false
	var d: Dictionary = e
	if bool(d.get("dead", false)) or bool(d.get("sinking", false)):
		return false
	if bool(d.get("escaped", false)) or bool(d.get("disabled", false)) or bool(d.get("gone", false)):
		return false
	var es = d.get("sim", null)
	if es == null:
		return false
	# es is a ShipSim (a RefCounted Object): Object.get() takes the property name
	# only, so the ship dict is read as a property, never with a default argument.
	var eship: Variant = es.get("ship")
	if eship == null or not (eship is Dictionary) or (eship as Dictionary).is_empty():
		return false
	if float((eship as Dictionary).get("hull", 0.0)) <= 0.0:
		return false
	if es.has_method("is_sinking") and bool(es.call("is_sinking")):
		return false
	# the mission's own lesson hull is scenery until step 6 asks the player to fight
	if bool(d.get("tutorial_foe", false)) and _tut_lesson_is_scenery():
		return false
	# Hostility, not afloat-ness: a neutral merchant is not an enemy.
	if _ai_engage == null:
		return false
	if not _ai_engage.is_hostile(String(d.get("kind", "")), bool(d.get("provoked", false))):
		return false
	return true


## Can this hull actually be fought? ONE predicate, read by the AI engagement loop
## (before it telegraphs) and by _open_duel (before it builds the side screen), so a
## contact that cannot be fought is skipped silently instead of ending in the log
## line "No fight with that hull".
##
## An OPPONENT is rejected only for a real reason:
##   * gone / sinking / no hull left / escaped,
##   * a def the data does not know — a whale, a wreck, a hull the spawner could not
##     resolve to ships.gd,
##   * a hulk with neither a gun to fight with nor a hand to board with,
##   * a harbour hulk, under the guns of a port,
##   * the mission's own lesson hull before step 6.
## The PLAYER's hull is NEVER rejected (see _player_duelable): she is always dragged
## into a fight she is in, and a one-gun skiff with three hands is exactly the early
## lesson — rejecting her is why the enemy "could not attack me at all" while the log
## complained about a hull that could not fight.
func _enemy_duelable(e, player_press: bool = false) -> bool:
	if e == null or not (e is Dictionary):
		return false
	var d: Dictionary = e
	if bool(d.get("dead", false)) or bool(d.get("sinking", false)):
		return false
	if bool(d.get("escaped", false)) or bool(d.get("disabled", false)) or bool(d.get("gone", false)):
		return false
	var es = d.get("sim", null)
	if es == null:
		return false
	# never the player's own hull
	if sim != null and es == sim:
		return false
	var eship: Variant = es.get("ship")
	if eship == null or not (eship is Dictionary):
		return false
	var s: Dictionary = eship
	if s.is_empty() or float(s.get("hull", 0.0)) <= 0.0:
		return false
	if es.has_method("is_sinking") and bool(es.call("is_sinking")):
		return false
	# a hull the data does not know (whale, wreck, unresolved id): _open_duel cannot
	# build a duel from it, so it is not a target
	if (DB.ship(String(d.get("def_id", ""))) as Dictionary).is_empty():
		return false
	# The mission's lesson hull is not a target the AI may pick before step 6 — but a
	# PLAYER who presses ENGAGE on her gets her fight: the gate is about what the AI
	# chooses, not about refusing the player a duel she asked for.
	if bool(d.get("tutorial_foe", false)) and _tut_lesson_is_scenery() and not player_press:
		return false
	# harbour hulk: she is under the port's guns, not at sea
	if _in_harbour(s.get("pos", Vector2.ZERO)):
		return false
	# guns OR boarding: a hull that can do neither is not a fight
	var guns: int = (s.get("cannons", []) as Array).size()
	var hands: int = (s.get("crew", []) as Array).size()
	if guns <= 0 and hands <= 0:
		return false
	return true


## The player's own hull is always duelable — a fight the player is dragged into
## cannot be declined, and she can always be boarded even with no guns. Published as
## a function so the rule is one place, and so a test can hold it there.
func _player_duelable() -> bool:
	return sim != null and not sim.ship.is_empty()


## Is a hull lying IN a harbour — at the quay, under the port's guns — rather than at
## sea off it? The DOCK prompt's 80 m is too wide for this: a chase 259 m off can pass
## inside 80 m of a port and is still a fight. 25 m is the radius where a hull is
## actually moored, and the player-side gate (main._near_port) is what keeps a fight
## from opening over a port dialog.
const HARBOUR_GUARD_M := 25.0


func _in_harbour(p: Vector2) -> bool:
	if not is_finite(p.x) or not is_finite(p.y):
		return false
	for pt in ports:
		if p.distance_to((pt as Dictionary).get("pos", Vector2.ZERO)) < HARBOUR_GUARD_M:
			return true
	return false


## True while the mission card is up and the mission has not reached its engage step
## (step 6 = index 5). The lesson hull exists to be fought in step 6; before that she
## is a neutral merchant 330 m off that the player has not been shown, so announcing
## her as an enemy in range is a lie. The card — not the mere fact that a mission is
## loaded — is what makes her scenery, which is why the gate is the card's own state:
## a mission that is loaded but no longer showing (closed card, or a test that drives
## the helm rules directly) keeps the range rules exactly as they were.
const TUT_ENGAGE_INDEX: int = 5  # 0-based index of the "close and engage" step


func _tut_lesson_is_scenery() -> bool:
	if _tut == null or not _tut_active:
		return false
	if _tut.index() >= TUT_ENGAGE_INDEX:
		return false
	return tutorial_screen != null and tutorial_screen.is_open()


## Metres to the nearest living enemy, -1 when there is none. The HUD prints this number
## and the mission's step-6 check reads the same figure from the same list — so it also
## skips the contacts the prompt skips, and reads -1 while the lesson hull is scenery.
func _enemy_dist_m() -> float:
	if sim == null or sim.ship.is_empty():
		return -1.0
	var e = _prompt_target()
	if e == null:
		return -1.0
	return sim.ship.pos.distance_to((e.sim.ship as Dictionary).pos)


## The action button. Inside 400 m it opens the side-view fight with that ship; inside
## 25 m the hulls are already alongside, so the duel starts grappled. Outside 400 m it
## says what is missing instead of pretending to do something.
func _engage() -> void:
	var act: String = engage_action()
	if act == "none":
		_add_log("No ship to fight", Color(0.7, 0.7, 0.6))
		return
	if act == "board":
		_add_log("Too far — close to %d m and press ENGAGE" % int(ENGAGE_RANGE_M),
			Color(0.85, 0.72, 0.4))
		return
	if _reload_t > 0.0:
		_add_log("Guns reloading — %d s before they bear" % int(ceil(_reload_t)),
			Color(0.78, 0.74, 0.6))
		return
	var e = _closest_enemy(ENGAGE_RANGE_M)
	if e == null:
		_add_log("She is out of reach", Color(0.7, 0.7, 0.6))
		return
	_open_duel(e)
	if act == "grapple" and duel != null:
		var g: Dictionary = duel.grapple()
		if bool(g.get("ok", false)):
			_add_log("Grappling irons out — the two hulls are locked", Color(0.95, 0.7, 0.4))


# ------------------------------------------- hostile captains start fights too

## One frame of the OTHER half of one combat. `engage_action()` is the player's way
## in: a press inside 400 m. This is the way in from the other side of the water — a
## hostile that closes inside her faction's range (navy 180 m, pirates 220 m,
## provoked merchant 200 m) bears down, warns for 3 s and then opens the same duel
## herself. Without it a hostile sail was a free pass: never press ENGAGE and sail on.
func _ai_engagement_step(delta: float) -> void:
	if _ai_engage == null or sim == null or sim.ship.is_empty():
		return
	_ai_engage.tick(delta)
	var foe_speed: float = float(sim.ship.speed)
	# The player's helm this frame is the chase's only real variable: a captain
	# turning into the wind is a captain the pursuer can catch.
	var turn_rate: float = 0.0
	if delta > 0.0001:
		turn_rate = absf(wrapf(float(sim.ship.heading) - _ai_prev_heading, -PI, PI)) / delta
	_ai_prev_heading = float(sim.ship.heading)
	# A fight is already running — the player's press or one opened here. The duel
	# owns both sims, so nothing here may add a second one.
	if duel != null or (combat != null and combat.is_open()):
		_cancel_ai_telegraph()
		return

	# 1 — the warning runs. Nobody opens a duel during it, not even the captain who
	#     asked for it: these 3 s are the run the player is given.
	if _ai_engage.telegraphing():
		var t = _ai_engage_target
		if not _ai_target_alive(t) or not _enemy_duelable(t):
			_cancel_ai_telegraph()
			return
		(t as Dictionary)["approach"] = true
		_ai_warn = _ai_engage_warning(t)
		if not _ai_engage.ready_to_open():
			return
		# The warning is spent: the side screen opens on this frame.
		var d_open: float = sim.ship.pos.distance_to((t as Dictionary).sim.ship.pos)
		_cancel_ai_telegraph()
		if d_open <= ENGAGE_RANGE_M:
			_open_duel(t)
		return

	_ai_warn = ""
	if _ai_engage.blocked():
		# 15 s after a fight, 25 s after a BREAK OFF: she does not come straight back
		# at the same range, and a chase she has lost is still a chase she can drop.
		return
	# No fight is started over a dialog, a chart, the crew screen or inside a harbour:
	# the player is busy, and a screen opened underneath one is not a fight, it is a
	# bug. She still bears down out there — she just waits for the player to be at sea.
	if _ai_engage_held_by_ui():
		return

	# 2 — nothing is fighting and nothing is cooling down: the closest willing
	#     hostile bears down, and inside her faction's range she asks for the duel.
	var best = null
	var best_d: float = INF
	for e in enemies:
		if bool((e as Dictionary).get("dead", false)):
			continue
		# A hull that cannot be fought is not a target: no approach, no telegraph, no
		# log line. This is the gate that keeps a whale, a wreck, a harbour hulk or a
		# hull the data does not know out of the one-combat path entirely.
		if not _enemy_duelable(e):
			(e as Dictionary)["approach"] = false
			continue
		var kind: String = String((e as Dictionary).get("kind", ""))
		var provoked: bool = bool((e as Dictionary).get("provoked", false))
		if not _ai_engage.is_hostile(kind, provoked):
			(e as Dictionary)["approach"] = false
			continue
		var ed: float = sim.ship.pos.distance_to((e as Dictionary).sim.ship.pos)
		var in_chase: bool = bool((e as Dictionary).get("approach", false))
		var close_enough: bool = _ai_engage.should_approach(kind, provoked, ed)
		if not close_enough and not in_chase:
			(e as Dictionary)["approach"] = false
			continue
		var rate: float = _ai_range_rate(e, ed, delta)
		var own_speed: float = float((e as Dictionary).get("speed", 5.0))
		# A chase she has plainly lost — outrun, still opening the range — is dropped
		# at 320 m with a line in the log, not followed to the edge of the map.
		if in_chase and _ai_engage.should_give_up(kind, provoked, ed, own_speed,
				foe_speed, turn_rate, rate):
			(e as Dictionary)["approach"] = false
			_add_log("%s — %s" % [String((e as Dictionary).get("name", "The sail")),
				EngagementMod.FALL_OFF_LINE], Color(0.8, 0.78, 0.6))
			continue
		(e as Dictionary)["approach"] = true
		# Only a captain who can actually hold the chase asks for the fight: inside her
		# faction's range AND faster, or facing a player who is stopped or turning.
		if ed <= _ai_engage.threshold_for(kind) and _ai_engage.should_initiate(kind,
				provoked, ed, own_speed, foe_speed, turn_rate, rate, false) \
				and (best == null or ed < best_d):
			best = e
			best_d = ed
	if best != null and _ai_engage.begin_telegraph(String((best as Dictionary).get("kind", ""))):
		_ai_engage_target = best
		_ai_warn = _ai_engage_warning(best)
		_add_log(EngagementMod.BEARS_DOWN_LINE % String((best as Dictionary).get("name", "The sail")),
			Color(0.95, 0.62, 0.32))
		var guns_line: String = _ai_engage_guns_line(best)
		if guns_line != "":
			_add_log(guns_line, Color(0.9, 0.5, 0.35))


## The player is not at sea right now: a dialog, the chart, the crew screen or a
## harbour. A fight opened on top of one of those is a bug, not a fight.
func _ai_engage_held_by_ui() -> bool:
	if not _near_port.is_empty():
		return true
	if _chart_open:
		return true
	if crew_screen != null and crew_screen.is_open():
		return true
	if hud != null and not hud.dialog.is_empty():
		return true
	return false


## Metres per second the range to this hull is changing (+ = she is falling back).
## Kept per enemy, so a turn by one captain does not read as the other's speed.
func _ai_range_rate(e, dist: float, delta: float) -> float:
	var rate: float = 0.0
	var prev: Variant = (e as Dictionary).get("range_prev", null)
	if prev is float and delta > 0.0001:
		rate = (dist - float(prev)) / delta
	(e as Dictionary)["range_prev"] = dist
	return rate


## Is the duel the telegraph promised still possible? A ship that sank or vanished
## while the warning ran does not get a fight out of it.
func _ai_target_alive(e) -> bool:
	if e == null or not (e is Dictionary):
		return false
	var d: Dictionary = e
	if bool(d.get("dead", false)):
		return false
	if d.get("sim", null) == null:
		return false
	return true


## Drop the warning and the bears-down order. Called when the duel opens, when the
## player starts her own fight, and when a fight is already running.
func _cancel_ai_telegraph() -> void:
	var t = _ai_engage_target
	if t != null and t is Dictionary:
		(t as Dictionary)["approach"] = false
	_ai_engage_target = null
	_ai_warn = ""
	if _ai_engage != null:
		_ai_engage.clear_telegraph()


## The guns each side can actually serve, the same figure duel.broadside() reports
## (cannon slots with hp left, capped by the hands to serve them), so "he outguns you
## N guns to M" is not a hull score and not a promise the screen contradicts.
func _ai_gun_count(ship: Dictionary) -> int:
	var alive: int = 0
	var cannons: Array = ship.get("cannons", [])
	for c in cannons:
		if float((c as Dictionary).get("hp", 1.0)) > 0.0:
			alive += 1
	if alive <= 0:
		return 0
	var hands: int = 0
	for m in (ship.get("crew", []) as Array):
		if float((m as Dictionary).get("health", 0.0)) > 0.0:
			hands += 1
	return maxi(1, mini(alive, hands))


## The line the telegraph speaks when the fight is not worth picking: the same
## wording `_open_duel` uses once the screen is up, with RUN in place of the
## break-off advice. Empty when the guns are even enough to say nothing.
func _ai_engage_guns_line(e) -> String:
	if e == null or not (e is Dictionary):
		return ""
	var theirs: int = _ai_gun_count((e as Dictionary).sim.ship)
	var mine: int = _ai_gun_count(sim.ship)
	if _ai_engage.outgunned(theirs, mine):
		return _ai_engage.outgun_line(theirs, mine)
	return ""


## The one-line HUD warning for the telegraph: the outgun sentence when she is much
## stronger, otherwise the plain "he means to fight".
func _ai_engage_warning(e) -> String:
	var guns: String = _ai_engage_guns_line(e)
	if guns != "":
		return guns
	var who: String = String((e as Dictionary).get("name", "A sail")) if e is Dictionary else "A sail"
	return "%s bears down — he means to fight" % who


## Test/HUD face of the state machine: is a hostile warning right now, how long is
## left of it, what the chip says, and what the two cooldowns still hold.
func ai_telegraph_s() -> float:
	return _ai_engage.telegraph_left() if _ai_engage != null else 0.0


func ai_warning() -> String:
	return _ai_warn


func ai_duel_pending() -> bool:
	return _ai_engage != null and _ai_engage.telegraphing()


func ai_cooldowns() -> Dictionary:
	if _ai_engage == null:
		return {"duel": 0.0, "break": 0.0}
	return {"duel": _ai_engage.duel_cooldown(), "break": _ai_engage.break_cooldown()}


## The provocation path. A merchant does not start fights — she is a prize, not a
## brawler — but a player who has fired on her (opening the action) or grappled her
## is a lawful target from then on, and she will come for you.
func _provoke(e) -> void:
	if e == null or not (e is Dictionary):
		return
	(e as Dictionary)["provoked"] = true


func _spawn_tracer(from: Vector2, dir_deg: float, speed: float, target) -> void:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.32
	sm.height = 0.64
	sm.radial_segments = 5
	sm.rings = 2
	mi.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.09, 0.08, 0.07)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.55, 0.18)
	mat.emission_energy_multiplier = 1.6
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = mat
	mi.position = Vector3(from.x, 3.0, from.y)
	add_child(mi)
	var dir := Vector2(sin(deg_to_rad(dir_deg)), -cos(deg_to_rad(dir_deg)))
	var travel: float = 240.0
	if target != null:
		travel = from.distance_to(target.sim.ship.pos)
	projectiles.append({"node": mi, "pos": from, "dir": dir, "speed": speed, "t": 0.0, "range": maxf(30.0, travel + 20.0)})

func _update_projectiles(delta: float) -> void:
	var i: int = projectiles.size() - 1
	while i >= 0:
		var p: Dictionary = projectiles[i]
		var step: float = float(p["speed"]) * delta
		p["t"] = float(p["t"]) + step
		p["pos"] = p["pos"] + p["dir"] * step
		var u: float = clampf(float(p.t) / maxf(float(p.range), 1.0), 0.0, 1.0)
		p.node.position = Vector3(p.pos.x, 3.0 - 2.2 * u * u, p.pos.y)
		if float(p.t) >= float(p.range):
			_splash(p.pos)
			p.node.queue_free()
			projectiles.remove_at(i)
		i -= 1

func _splash(pos: Vector2) -> void:
	if fx != null:
		fx.splash(fx_pool, pos)
		_fx_grow_views()

## Black powder smoke at the broadside, offset half a beam along the firing direction.
func _muzzle_fx(at: Vector2, dir_deg: float, beam_half: float = -1.0) -> void:
	if fx == null:
		return
	var d := Vector2(sin(deg_to_rad(dir_deg)), -cos(deg_to_rad(dir_deg)))
	var bh: float = beam_half
	if bh <= 0.0:
		var size: Dictionary = shipdef.get("size", {}) if shipdef != null else {}
		bh = float(size.get("beam", 3.0)) * 0.5
	fx.muzzle(fx_pool, at + d * bh, dir_deg, 1.0)

func _hit_fx(pos: Vector2, kind: String = "round") -> void:
	if fx != null:
		fx.impact(fx_pool, pos, kind)
		_fx_grow_views()
	if kind == "grape":
		_spawn_gore(pos, "blood")

# ------------------------------------------------------------------ gore (contract round 3)
## Blood slicks on the water and bodies that go over the side (scripts: none — a handful of
## quads and a small box, so it costs nothing). A slick lasts 30 s and there are at most 24
## of them; a body floats 20 s, then sinks. Both are world-space on the water: the ships are
## drawn in a 3D scene and the contract's "per-ship decal" would need a dynamic child mesh
## per hull, which is the same picture for ten times the bookkeeping.
var gore: Array = []              # [{node, t, ttl, kind}]
var _gore_blood_mesh: Mesh = null
var _gore_body_mesh: Mesh = null
var _gore_blood_mat: StandardMaterial3D = null
var _gore_body_mat: StandardMaterial3D = null
var _bodies_seen: Dictionary = {}
const GORE_MAX_BLOOD := 24
const GORE_BLOOD_TTL := 30.0
const GORE_BODY_TTL := 20.0
const GORE_MAX_BODIES := 12

func _gore_meshes() -> void:
	if _gore_blood_mesh == null:
		# a flattened disc, not a quad: a rectangle reads as a taped-on card from above
		var q := SphereMesh.new()
		q.radius = 1.0
		q.height = 0.08
		q.radial_segments = 18
		q.rings = 4
		_gore_blood_mesh = q
		_gore_blood_mat = StandardMaterial3D.new()
		_gore_blood_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_gore_blood_mat.albedo_color = Color(0.34, 0.03, 0.03, 0.92)
		_gore_blood_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_gore_blood_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if _gore_body_mesh == null:
		var b := BoxMesh.new()
		b.size = Vector3(0.55, 0.32, 1.75)
		_gore_body_mesh = b
		_gore_body_mat = StandardMaterial3D.new()
		_gore_body_mat.albedo_color = Color(0.55, 0.36, 0.28)
		_gore_body_mat.roughness = 0.9

func _spawn_gore(pos: Vector2, kind: String) -> void:
	_gore_meshes()
	var n := 0
	var oldest: int = -1
	for i in gore.size():
		if String(gore[i]["kind"]) == kind:
			n += 1
			if oldest < 0:
				oldest = i
	var cap: int = GORE_MAX_BLOOD if kind == "blood" else GORE_MAX_BODIES
	if n >= cap and oldest >= 0:
		var dead = gore[oldest].get("node", null)
		if dead != null and is_instance_valid(dead):
			dead.queue_free()
		gore.remove_at(oldest)
	var mi := MeshInstance3D.new()
	mi.mesh = _gore_blood_mesh if kind == "blood" else _gore_body_mesh
	mi.material_override = _gore_blood_mat if kind == "blood" else _gore_body_mat
	var jx: float = _rng.randf_range(-1.6, 1.6)
	var jz: float = _rng.randf_range(-1.6, 1.6)
	# a little above mean sea level: the swell runs about a metre either way, so a slick at
	# y = 0 would be under the crests half the time
	var y: float = 0.6 + _rng.randf_range(0.0, 0.09) if kind == "blood" else 0.5
	mi.position = Vector3(pos.x + jx, y, pos.y + jz)
	mi.rotation.y = _rng.randf_range(0.0, TAU)
	# each slick its own size and oval: twenty-four identical discs read as a texture bug
	var sx: float = _rng.randf_range(2.2, 4.4) if kind == "blood" else 1.0
	var sz: float = _rng.randf_range(1.5, 3.0) if kind == "blood" else 1.0
	mi.scale = Vector3(sx, 1.0, sz)
	add_child(mi)
	gore.append({"node": mi, "t": 0.0, "ttl": GORE_BLOOD_TTL if kind == "blood" else GORE_BODY_TTL,
		"kind": kind, "sx": sx, "sz": sz})

func _gore_tick(delta: float) -> void:
	# a man whose health has run out goes over the side exactly once
	for c in Game.player.get("crew", []):
		if not (c is Dictionary):
			continue
		var cid: String = String((c as Dictionary).get("id", (c as Dictionary).get("name", "?")))
		var hp: float = float((c as Dictionary).get("health", 1.0))
		if hp <= 0.0 and not _bodies_seen.has(cid):
			_bodies_seen[cid] = true
			if sim != null:
				_spawn_gore(sim.ship.pos, "body")
			_add_log("%s goes over the side" % String((c as Dictionary).get("name", "A hand")), Color(0.85, 0.4, 0.35))
		elif hp > 0.0 and _bodies_seen.has(cid):
			_bodies_seen.erase(cid)
	for i in range(gore.size() - 1, -1, -1):
		var g: Dictionary = gore[i]
		g["t"] = float(g["t"]) + delta
		var node = g.get("node", null)
		var t: float = float(g["t"])
		var ttl: float = float(g["ttl"])
		if t >= ttl:
			if node != null and is_instance_valid(node):
				node.queue_free()
			gore.remove_at(i)
			continue
		if node != null and is_instance_valid(node):
			var fade: float = clampf((ttl - t) / (ttl * 0.25), 0.0, 1.0)
			node.scale = Vector3(float(g.get("sx", 1.0)) * fade, 1.0, float(g.get("sz", 1.0)) * fade)
			if String(g["kind"]) == "body":
				node.position.y = 0.5 - 0.05 * maxf(0.0, t - ttl * 0.7)

## One shared mesh+material per particle kind; alpha rides on node.transparency.
func _fx_kind(kind: String) -> Dictionary:
	if _fx_shared.has(kind):
		return _fx_shared[kind]
	var mesh: Mesh
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = false
	var billboard := false
	match kind:
		"smoke":
			var s := SphereMesh.new()
			# 1.7 m across: black-powder smoke has to read at 120 m, where a 1 m
			# puff is about eight pixels on the target display
			s.radius = 0.85
			s.height = 1.7
			s.radial_segments = 6
			s.rings = 3
			mesh = s
			# pale, sunlit grey — near-black smoke disappears against dark water
			mat.albedo_color = Color(0.68, 0.66, 0.62)
			mat.emission_enabled = true
			mat.emission = Color(0.42, 0.40, 0.37)
			mat.emission_energy_multiplier = 0.35
			mat.roughness = 1.0
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			billboard = true
		"bubble":
			var b := SphereMesh.new()
			b.radius = 0.5
			b.height = 1.0
			b.radial_segments = 5
			b.rings = 2
			mesh = b
			mat.albedo_color = Color(0.72, 0.86, 0.88)
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			billboard = true
		"spray":
			# spray arcs up to ~2 m above the waterline (combat_fx._height). As a bare
			# quad, flat or billboarded, it rendered as a hard-edged white square at
			# close range; a generated radial-falloff texture turns the card into a
			# soft round puff.
			var q := QuadMesh.new()
			q.size = Vector2(1.0, 1.0)
			mesh = q
			mat.albedo_texture = _fx_soft_texture()
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color = Color(0.94, 0.98, 1.0)
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			billboard = true
		"foam":
			# A flat QuadMesh read as a white square from close up (dist <= 80): the foam
			# is now a thin annulus lying on the water plane (XZ, y = 0), so the hole in
			# the middle shows the sea and the ring scales uniformly with the particle.
			mesh = CombatFX.foam_ring(0.24, 0.5, 28)
			mat.albedo_color = Color(0.86, 0.94, 0.95)
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED
		"spark", "ember":
			var e := SphereMesh.new()
			e.radius = 0.5
			e.height = 1.0
			e.radial_segments = 4
			e.rings = 2
			mesh = e
			mat.albedo_color = Color(1.0, 0.62, 0.22) if kind == "spark" else Color(1.0, 0.38, 0.10)
			mat.emission_enabled = true
			mat.emission = mat.albedo_color
			mat.emission_energy_multiplier = 2.2
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			billboard = true
		"splinter", "blood":
			var bx := BoxMesh.new()
			bx.size = Vector3(1.0, 0.16, 0.16)
			mesh = bx
			mat.albedo_color = Color(0.34, 0.22, 0.12) if kind == "splinter" else Color(0.35, 0.05, 0.04)
			mat.roughness = 0.95
			billboard = true
		_:
			var d := SphereMesh.new()
			d.radius = 0.5
			d.height = 1.0
			d.radial_segments = 4
			d.rings = 2
			mesh = d
			mat.albedo_color = Color(0.6, 0.6, 0.6)
			billboard = true
	if billboard:
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mat.billboard_keep_scale = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var rec := {"mesh": mesh, "mat": mat, "flat": false}
	_fx_shared[kind] = rec
	return rec

## Radial-falloff white blob, generated once: the spray card's texture. A bare QuadMesh
## has no alpha ramp, so it drew as a hard-edged white square at close range.
var _fx_soft_tex: Texture2D = null

func _fx_soft_texture() -> Texture2D:
	if _fx_soft_tex != null:
		return _fx_soft_tex
	var n: int = 64
	var img := Image.create_empty(n, n, false, Image.FORMAT_RGBA8)
	var c: float = float(n - 1) * 0.5
	for y in n:
		for x in n:
			var d: float = Vector2(float(x) - c, float(y) - c).length() / c
			var a: float = clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a * a))
	_fx_soft_tex = ImageTexture.create_from_image(img)
	return _fx_soft_tex

func _fx_make_node(p: Dictionary) -> MeshInstance3D:
	var kind: String = String(p.get("kind", "smoke"))
	var rec: Dictionary = _fx_kind(kind)
	var mi := MeshInstance3D.new()
	mi.mesh = rec["mesh"]
	mi.material_override = rec["mat"]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if bool(rec["flat"]):
		mi.rotation_degrees = Vector3(-90, 0, 0)
	add_child(mi)
	return mi

## Attach views for every pool particle that has none yet (new spawns sit at the tail).
func _fx_grow_views() -> void:
	while fx_views.size() < fx_pool.size():
		var p: Dictionary = fx_pool[fx_views.size()]
		fx_views.append({"p": p, "node": _fx_make_node(p)})

func _fx_step(delta: float) -> void:
	if fx == null:
		return
	fx.update(fx_pool, delta)
	# dead particles leave the pool first; free their views, oldest evictions as well
	var i: int = fx_views.size() - 1
	while i >= 0:
		var v: Dictionary = fx_views[i]
		var p: Dictionary = v["p"]
		if float(p.get("t", 0.0)) >= float(p.get("life", 1.0)):
			v["node"].queue_free()
			fx_views.remove_at(i)
		i -= 1
	while fx_views.size() > fx_pool.size():
		var v0: Dictionary = fx_views[0]
		v0["node"].queue_free()
		fx_views.remove_at(0)
	_fx_grow_views()
	for v in fx_views:
		var p: Dictionary = v["p"]
		var n: Node3D = v["node"]
		if n == null or not is_instance_valid(n):
			continue
		var h: Dictionary = fx.hint(p)
		n.position = h["pos3"]
		var sc: float = float(h["size"])
		# every kind now uses a mesh that is correct under uniform scale: foam is an XZ
		# annulus on the water plane and spray is a camera-facing card, so neither needs
		# the old flat-quad scale (sc, sc, 1.0). Spray keeps its spin as screen roll.
		n.scale = Vector3(sc, sc, sc)
		n.transparency = clampf(1.0 - float(h["alpha"]), 0.0, 1.0)
		if bool(h["flat"]) and String(p.get("kind", "")) == "spray":
			n.rotation_degrees.z = float(h["spin"]) * 0.5

# ------------------------------------------------------------------ boarding / loot

## Open the side-view duel against `e`. The screen owns the fight from here: the sea map
## freezes (_physics_process returns early) and duel.step() drives both ship sims.
func _open_duel(e) -> void:
	if e == null or duel != null or combat == null:
		return
	# A hull nobody can fight is not opened at all. The AI loop filters these before
	# it telegraphs; this guard is the last line, and it is SILENT: "No fight with
	# that hull" in the sea log was the old symptom of a hull that should never have
	# been picked in the first place. `player_press` lets the player fight the
	# mission's lesson hull whenever she likes — the step-6 gate only governs the AI.
	if not _enemy_duelable(e, true):
		return
	# A merchant never starts a fight — she is a prize, not a brawler — but the player
	# who opens the action on her has fired on her, and she remembers it: from here on
	# she is a lawful target and will come for you (the heat/aggro path).
	if String(e.get("kind", "")) == "merchant":
		_provoke(e)
	var edef: Dictionary = DB.ship(String(e.get("def_id", "")))
	if edef.is_empty():
		return
	duel = Duel.new(Game.seed_value + int(absf(float(sim.ship.pos.x) + float(sim.ship.pos.y))))
	duel.setup(shipdef, sim, edef, e.sim)
	var d: float = sim.ship.pos.distance_to(e.sim.ship.pos)
	# The duel's own floor is 25 m (RANGE_MIN): a GRAPPLE at 20 m has to arrive at
	# point-blank range, not at the old 60 m clamp which made grappling impossible.
	duel.set_range_m(clampf(d, Duel.RANGE_MIN, 320.0))
	_duel_target = e
	var mine: float = float(sim.ship.hull)
	var theirs: float = float(e.sim.ship.hull)
	var mg: Dictionary = duel.broadside("me")
	var tg: Dictionary = duel.broadside("them")
	# say the guns, not the hull: "outguns you 420 to 60" reads as a hull score and
	# hides the actual problem (1 gun against 13).
	if int(tg.get("guns", 0)) > maxi(1, int(mg.get("guns", 0))) * 2 or theirs > mine * 1.5:
		_add_log("He outguns you %d guns to %d — BREAK OFF gets you away" % [int(tg.get("guns", 0)), int(mg.get("guns", 0))],
			Color(0.9, 0.5, 0.35))
	else:
		_add_log("Action stations — %s" % String(e.get("name", "sail")), Color(0.95, 0.7, 0.4))
	combat.open(duel)


## True while the battle screen is up. Closes itself when the duel resolves.
func _combat_open(_delta: float) -> bool:
	if duel == null:
		if combat != null and combat.is_open():
			combat.close()
		return false
	if combat == null:
		# no screen to drive the duel: the action cannot stand, so it ends as broken off
		_finish_duel("fled")
		return false
	var dst: Dictionary = duel.state()
	var ended: String = String(dst.get("ended", ""))
	if combat.is_open():
		# the duel owns the fight; the mission still has to see what it decides
		_watch_duel(dst)
		if ended != "":
			_finish_duel(ended)
			return true
		return true
	# The screen closed itself — BREAK OFF (CEASE) or the X in the corner — while the
	# duel is still open. Something has to settle it or the two sims are left owned by a
	# duel nothing drives: whatever the duel already decided, and "fled" if it decided
	# nothing, is what the sea view gets.
	_watch_duel(dst)
	_finish_duel(ended if ended != "" else "fled")
	return false


func _finish_duel(ended: String) -> void:
	var e = _duel_target
	match ended:
		"win":
			if e != null:
				e["dead"] = true
				if e.get("node", null) != null and is_instance_valid(e["node"]):
					e["node"].visible = false
				_add_log("%s strikes her colours" % String(e.get("name", "The enemy")),
					Color(0.95, 0.82, 0.45))
				Game.player["renown"] = int(Game.player.get("renown", 0)) + 12
			_plunder(e) if e != null else null
		"prize":
			if e != null:
				e["captured"] = true
				if e.get("node", null) != null and is_instance_valid(e["node"]):
					e["node"].visible = false
			var haul: Dictionary = {}
			if duel != null and duel.has_method("last_prize"):
				haul = duel.last_prize()
			_apply_prize(haul)
		"lose":
			_add_log("She is finished — abandon ship", Color(0.9, 0.35, 0.3))
			sim.ship.hull = 0.0
			_duel_target = null
		"scuttled":
			var salvage: Dictionary = {}
			if duel != null and duel.has_method("last_prize"):
				salvage = duel.last_prize()
			_apply_prize(salvage)
			_add_log("The prize burns — salvage booked", Color(0.85, 0.6, 0.35))
		"fled":
			# BREAK OFF (the side screen's button) and a morale rout both end here: the
			# sea view shows the consequence instead of dropping you back into the same
			# knife fight — 180..260 m apart and 12 s before the guns bear again.
			var she_ran: bool = false
			if duel != null:
				var dlog: Array = duel.state().get("log", [])
				if not dlog.is_empty() and String(dlog[dlog.size() - 1]).find("enemy strikes off") != -1:
					she_ran = true
			_add_log("She strikes off and runs" if she_ran else "You break off the action",
				Color(0.8, 0.78, 0.6))
			_break_off(e)
	duel = null
	_duel_target = null
	if combat != null:
		combat.close()
	# The other side of the water waits as well: 15 s after any fight, 25 s after a
	# BREAK OFF. She will not come straight back at the range she left.
	if _ai_engage != null:
		_ai_engage.end_duel(ended == "fled")
	_ai_warn = ""


## Book a captured prize: purse, cargo into the hold (capacity rules apply), prisoners.
func _apply_prize(haul: Dictionary) -> void:
	if haul.is_empty():
		return
	var g: float = float(haul.get("gold", 0.0))
	if g > 0.0:
		Game.player["gold"] = float(Game.player.get("gold", 0)) + g
		_add_log("Prize money %d g" % int(g), Color(0.95, 0.85, 0.4))
	var taken: int = 0
	for item in haul.get("goods", []):
		if not (item is Dictionary):
			continue
		var gid: String = String(item.get("id", ""))
		var qty: float = float(item.get("qty", 0.0))
		if gid == "" or qty <= 0.0:
			continue
		taken += int(Cargo.add(sim.ship, float(shipdef.get("cargo", 6)), gid, qty))
	if taken > 0:
		_note_prize()
		_add_log("Cargo taken: %d units" % taken, Color(0.9, 0.82, 0.5))
	var pris: Array = haul.get("crew_taken", [])
	if pris.size() > 0:
		Game.player["prisoners"] = int(Game.player.get("prisoners", 0)) + pris.size()
		_add_log("%d prisoners — ransom in port" % pris.size(), Color(0.85, 0.8, 0.6))
	if String(haul.get("text", "")) != "":
		_add_log(String(haul["text"]), Color(0.95, 0.82, 0.45))


## Read the duel once per frame it is open: the carried deck is the mission's
## `boarding_won` latch, and the volley count is picked up here so a shot fired on the
## very frame the action ends is still counted.
func _watch_duel(dst: Dictionary) -> void:
	if dst.is_empty():
		return
	var b = dst.get("boarding", {})
	if b is Dictionary and String((b as Dictionary).get("winner", "")) == "me":
		_tut_boarding_won = true
	_tut_duel_shots = maxi(_tut_duel_shots, _duel_volleys(dst))


## BREAK OFF. The side screen ends the action and the sea view has to show the
## consequence: the two hulls are separated to a random distance inside 180..260 m
## (she pulls away while you gather the sails — nobody teleports) and neither crew can
## bear guns for 12 s. A fight you are losing is therefore escapable, and escaping costs
## you the range you had.
func _break_off(e) -> void:
	var sep: float = _rng.randf_range(BREAK_SEP_MIN_M, BREAK_SEP_MAX_M)
	if e != null and sim != null and not sim.ship.is_empty():
		var es: Dictionary = e.sim.ship
		var away: Vector2 = (es.pos - sim.ship.pos).normalized()
		if away.length() < 0.01:
			away = Vector2(1, 0)
		for i in 12:
			var cand: Vector2 = sim.ship.pos + away.rotated(float(i) * (TAU / 12.0)) * sep
			if world == null or not world.is_land(cand.x, cand.y):
				es.pos = cand
				var n = e.get("node", null)
				if n != null and is_instance_valid(n):
					n.position = Vector3(cand.x, 0.0, cand.y)
				break
	_reload_t = BREAK_RELOAD_S
	# The mission's ESCAPE lesson reads this latch when it polls the live state: a BREAK
	# OFF happened this session, so the step can close on the act itself and not on where
	# the two hulls happened to drift afterwards. clear_onboarded() puts it back to zero.
	_tut_break_off = true
	_add_log("Broke off — the guns need %d s before they bear again" % int(BREAK_RELOAD_S),
		Color(0.82, 0.78, 0.6))

func _plunder(e) -> void:
	if e == null:
		return
	var loot_gold: float = round(float(e.sim.ship.hull_max) * _rng.randf_range(1.6, 3.4))
	var split: Dictionary = {"to_stash": loot_gold * 0.65 * 0.25, "to_purse": loot_gold * 0.65 * 0.75}
	if fate != null:
		split = fate.stash_share(loot_gold * 0.65, 0.25)
	Game.player["gold"] = float(Game.player.get("gold", 0.0)) + float(split.get("to_purse", 0.0))
	Game.player["stash"] = float(Game.player.get("stash", 0.0)) + float(split.get("to_stash", 0.0))
	_recent_loot = minf(500.0, _recent_loot + float(split.get("to_purse", 0.0)) * 0.6)
	Game.player["renown"] = int(Game.player.get("renown", 0)) + 4
	Game.player["wanted"] = clampf(float(Game.player.get("wanted", 0.0)) + 9.0, 0.0, 100.0)
	_note_prize()
	var cargo: Dictionary = {}
	var goods: Dictionary = DB.section("goods")
	var ids: Array = goods.keys()
	var cap: int = int(sim.ship.get("cargo_cap", 8))
	var cg: Dictionary = sim.ship.cargo
	if not ids.is_empty():
		var gid: String = String(ids[_rng.randi_range(0, ids.size() - 1)])
		var want: int = _rng.randi_range(2, 6)
		var took: int = Cargo.add(cg, cap, gid, want)
		cargo[gid] = took
		if took < want:
			if took == 0:
				_add_log("Hold is full — you leave the %s on deck" % gid, Color(0.9, 0.6, 0.4))
				_offer_jettison()
			else:
				_add_log("Hold full: only %d of %d %s stowed" % [took, want, gid], Color(0.9, 0.75, 0.45))
	_add_log("Plundered %s: %d gold, %d stashed" % [String(e.name), int(split.get("to_purse", 0.0)), int(split.get("to_stash", 0.0))], Color(0.9, 0.8, 0.45))
	_contract_plunder_step()
	_take_prisoners(e)
	_plunder_rep(String(e.get("kind", "merchant")))
	e["dead"] = true
	_release_ship_node(e)

## Word of a plunder reaches every crown or neutral port within a day's sail; a pirate
## haven never thinks less of you for it. The reputation table lives in rep.gd.
func _plunder_rep(kind: String) -> void:
	var d: float = RepMod.delta_plunder(kind)
	if d == 0.0 or sim == null:
		return
	for p in ports:
		if String(p.get("faction", "neutral")) == "pirate":
			continue
		if sim.ship.pos.distance_to(p["pos"]) > 900.0:
			continue
		RepMod.add(Game.player, String(p["id"]), d)

func _release_ship_node(e) -> void:
	var n = e.get("node", null)
	if n != null and is_instance_valid(n):
		# send her down over 8 s instead of blinking out of existence
		sinkers.append({
			"node": n,
			"t": 0.0,
			"ttl": 8.0,
			"pos": n.position,
			"heading": n.rotation.y,
			"draft": float(e.get("draft", 1.6)),
			"length": float(e.get("length", 12.0)),
			"spin": (1.0 if _rng.randf() < 0.5 else -1.0) * _rng.randf_range(0.12, 0.34),
			"pitch": _rng.randf_range(0.06, 0.16),
			"fx_t": 0.0,
		})
		e["node"] = null

func _update_sinkers(delta: float) -> void:
	var i: int = sinkers.size() - 1
	while i >= 0:
		var s: Dictionary = sinkers[i]
		s["t"] = float(s["t"]) + delta
		var u: float = clampf(float(s["t"]) / float(s["ttl"]), 0.0, 1.0)
		var ease: float = u * u
		var n: Node3D = s["node"]
		if n == null or not is_instance_valid(n):
			sinkers.remove_at(i)
			i -= 1
			continue
		var pos: Vector3 = s["pos"]
		n.position = Vector3(pos.x, -float(s["draft"]) * ease - 0.4 * ease, pos.z)
		n.rotation.y = float(s["heading"])
		n.rotation.z = float(s["spin"]) * ease
		n.rotation.x = float(s["pitch"]) * ease
		var sails := n.get_node_or_null("Sails")
		if sails != null:
			sails.scale = Vector3(1.0, lerpf(1.0, 0.2, ease), 1.0)
		# foam collar + bubbles for the whole descent
		s["fx_t"] = float(s["fx_t"]) - delta
		if float(s["fx_t"]) <= 0.0 and fx != null and u < 0.95:
			s["fx_t"] = 0.22
			var wp := Vector2(pos.x, pos.z)
			fx.sinking(fx_pool, wp + Vector2(_rng.randf_range(-3, 3), _rng.randf_range(-3, 3)), float(s["heading"]))
		if u >= 1.0:
			if fx != null:
				fx.disintegrate(fx_pool, Vector2(pos.x, pos.z), 0.0)
			n.queue_free()
			sinkers.remove_at(i)
		i -= 1

func _closest_enemy(max_d: float):
	var best = null
	var bd: float = max_d
	for e in enemies:
		if bool(e.get("dead", false)):
			continue
		var d: float = sim.ship.pos.distance_to(e.sim.ship.pos)
		if d < bd:
			bd = d
			best = e
	return best

func _capture_player() -> void:
	_captured = true
	var death_pos: Vector2 = sim.ship.pos
	var roll: Dictionary = {"escaped": false, "chance": 0.22, "survivors": 1, "reason": "The sea took the deck before the boat was clear."}
	if fate != null:
		roll = fate.escape_roll(sim.crew_alive(), true, _rng)
	# the purse goes down with the ship; only the hidden reserve survives
	var purse: float = float(Game.player.get("gold", 0.0))
	Game.player["gold"] = 0.0
	if fate != null:
		Game.player["corpse"] = fate.corpse_marker(death_pos, purse, sim.ship.cargo, Game.day)
	else:
		Game.player["corpse"] = {"pos": death_pos, "gold": purse, "cargo": {}, "day": Game.day,
			"stale_after": Game.day + 3.0, "label": "Sunken purse"}
	if bool(roll.get("escaped", false)):
		_adrift(int(roll.get("survivors", 1)), String(roll.get("reason", "")))
		return
	_capture_flow(String(roll.get("reason", "")))

func _adrift(survivors: int, reason: String) -> void:
	var alive: Array = []
	for m in Game.player.get("crew", []):
		if float((m as Dictionary).get("health", 1.0)) > 0.05:
			alive.append(m)
	if alive.size() > survivors:
		alive.resize(survivors)
	if alive.is_empty():
		alive = [_crew_gen.make(_rng, "deckhand", {})]
	Game.player["crew"] = alive
	shipdef = _ship_def("fisher")
	sim.setup(shipdef, "Stolen Fisher", alive)
	if not _guns_for(shipdef).is_empty():
		sim.equip_cannons(_guns_for(shipdef))
	sim.ship["cargo_cap"] = int(shipdef.get("cargo", 8))
	sim.ship.hull = 22.0
	sim.ship.pos = _safe_point_near(sim.ship.pos, 90.0)
	Game.player["ship"] = sim.ship
	_spawn_player_visual()
	Game.player["wanted"] = maxf(0.0, float(Game.player.get("wanted", 0.0)) - 20.0)
	Game.player["renown"] = int(Game.player.get("renown", 0)) + 2
	_captured = false
	_add_log("The ship went down — you took the boat", Color(0.9, 0.6, 0.35))
	hud.set_dialog({"title": "The boat is away",
		"text": "%s  %d souls clamber in with you. The purse is still on the deck below, and somebody will be drinking your share before the tide turns." % [reason, alive.size()],
		"options": [{"label": "Row", "cb": func(): hud.set_dialog({})}]})

func _capture_flow(reason: String) -> void:
	var stash: float = float(Game.player.get("stash", 0.0))
	var out: Dictionary = {"fate": "gallows", "ransom": 0.0, "reason": reason}
	if fate != null:
		out = fate.capture_outcome(int(Game.player.get("renown", 0)), Game.player.get("crew", []), stash)
	var fate_str: String = String(out.get("fate", "gallows"))
	var ransom: float = float(out.get("ransom", 0.0))
	if fate_str == "fled":
		_restart_local("Your name opens a door in the Provost's house: they let you walk out with the shirt on your back and no ship at all")
		Game.player["renown"] = int(int(Game.player.get("renown", 0)) * 0.85)
		_add_log("Fled the yardarm on your name alone", Color(0.85, 0.8, 0.55))
		return
	if fate_str == "ransom" and stash >= ransom and ransom > 0.0:
		hud.set_dialog({"title": "The yardarm waits",
			"text": "They have your ship and your crew. The Provost will hang you at dawn unless somebody with a name speaks for you. Your hidden reserve buys exactly one conversation.",
			"options": [
				{"label": "Ransom  %dg" % int(ransom), "cb": func(): _pay_ransom(ransom)},
				{"label": "Say nothing", "cb": func(): _gallows()},
			]})
	else:
		_gallows()

func _pay_ransom(cost: float) -> void:
	Game.player["stash"] = maxf(0.0, float(Game.player.get("stash", 0.0)) - cost)
	_restart_local("The Provost takes your money and your ship, and hands you back your life")

func _gallows() -> void:
	if fate != null:
		var res: Dictionary = fate.restart_penalty(Game.player)
		var p2: Dictionary = res.get("player", Game.player)
		for k in p2.keys():
			Game.player[k] = p2[k]
	else:
		Game.player["renown"] = int(int(Game.player.get("renown", 0)) * 0.5)
		Game.player["gold"] = 0.0
	_restart_local("They hang you from the yardarm and leave the rope swinging over the water")
	_add_log("You died. The name survives.", Color(0.9, 0.3, 0.25))

func _restart_local(why: String) -> void:
	var crew: Array = []
	for m in Game.player.get("crew", []):
		if float((m as Dictionary).get("health", 1.0)) > 0.05:
			crew.append(m)
	if crew.is_empty():
		crew = [_crew_gen.make(_rng, "deckhand", {})]
	Game.player["crew"] = crew
	shipdef = _ship_def("fisher")
	sim.setup(shipdef, "Stolen Fisher", crew)
	if not _guns_for(shipdef).is_empty():
		sim.equip_cannons(_guns_for(shipdef))
	sim.ship["cargo_cap"] = int(shipdef.get("cargo", 8))
	sim.ship.hull = float(sim.ship.hull_max) * 0.6
	var haven: Dictionary = _nearest_haven()
	sim.ship.pos = haven.get("pos", world.spawn_point() if world != null else Vector2.ZERO)
	sim.ship.pos = _safe_point_near(sim.ship.pos, 40.0)
	Game.player["ship"] = sim.ship
	Game.player["wanted"] = 0.0
	_spawn_player_visual()
	_captured = false
	hud.set_dialog({"title": "A stolen hull",
		"text": "%s  You wake up in a fishing village with a stolen boat, %d gold in a hidden place and a name that is a little less famous than it was." % [why, int(float(Game.player.get("stash", 0.0)))],
		"options": [{"label": "Start again", "cb": func(): hud.set_dialog({})}]})

func _nearest_haven() -> Dictionary:
	var best: Dictionary = {}
	var bd: float = 1e12
	for p in ports:
		var d: float = sim.ship.pos.distance_to(p["pos"])
		if d < bd:
			bd = d
			best = p
	return best

func _safe_point_near(pos: Vector2, radius: float) -> Vector2:
	for i in 16:
		var ang: float = _rng.randf() * TAU
		var r: float = _rng.randf_range(radius * 0.4, radius)
		var p: Vector2 = pos + Vector2(cos(ang), sin(ang)) * r
		if world == null or not world.is_land(p.x, p.y):
			return p
	return pos

# ------------------------------------------------------------------ enemy AI

func _ai_step(delta: float) -> void:
	var player_ship: Dictionary = sim.ship
	for e in enemies:
		if bool(e.get("dead", false)):
			continue
		var es: Dictionary = e.sim.ship
		var d: float = player_ship.pos.distance_to(es.pos)
		var throttle: float = 0.55
		var turn: float = 0.0
		var ai = e.get("ai", null)
		if ai != null:
			var ctx: Dictionary = {
				"dt": delta, "self": es, "player": player_ship,
				"player_renown": int(Game.player.get("renown", 0)),
				"distance": d, "region": _region(), "state": e.get("ai_state", {}),
				"player_hostile": true,
			}
			var act: Dictionary = ai.think(delta, ctx)
			e["ai_state"] = ctx["state"]
			throttle = clampf(float(act.get("throttle", 0.55)), 0.0, 1.0)
			turn = clampf(float(act.get("turn", 0.0)), -1.0, 1.0)
			var mode: String = String(act.get("mode", "wander"))
			if mode == "flee" and absf(turn) < 0.05:
				turn = _steer_towards(es, es.pos * 2.0 - player_ship.pos)
			e["last_mode"] = mode
			# A hostile that has priced the fight BEARS DOWN instead of holding the
			# band she likes: full canvas and the bow at the player. A merchant only
			# turns like that once she has been fired on (the aggro path `_provoke`
			# opens); a pirate or a patrol that is running knows better and keeps
			# running even when the flag says she meant to fight.
			if bool(e.get("approach", false)) and not bool(e.get("dead", false)):
				if String(e.get("kind", "")) == "merchant" or (mode != "flee" and mode != "retreat"):
					throttle = maxf(throttle, 0.95)
					turn = _steer_towards(es, player_ship.pos)
			if bool(act.get("surrender", false)):
				_plunder(e)
				continue
			if bool(act.get("fire", false)) and d < 240.0 and SEA_GUNS:
				# DEAD behind the one constant: with one combat the enemy does not
				# trade broadsides while you sail — she closes, and the fight is a
				# decision (BOARD / ENGAGE / GRAPPLE) that opens the side screen.
				_enemy_fire(e)
			# She may order "board" inside 35 m; that pressure is a PROMPT (the
			# GRAPPLE button lights up), not a second fight resolved here.
		_enemy_move(e, throttle, turn, delta)
		if float(es.hull) <= 0.0:
			e["dead"] = true
			_release_ship_node(e)
			_add_log("%s is a wreck" % String(e.name), Color(0.8, 0.6, 0.4))

func _steer_towards(es: Dictionary, target: Vector2) -> float:
	var to_t: Vector2 = target - es.pos
	var want: float = atan2(to_t.x, -to_t.y)
	var diff: float = wrapf(want - float(es.heading), -PI, PI)
	return clampf(diff * 1.6, -1.0, 1.0)

func _enemy_move(e, throttle: float, turn: float, delta: float) -> void:
	var es: Dictionary = e.sim.ship
	var dmult: float = DISMAST_FACTOR if float(es.get("sail_hp", 1.0)) < DISMAST_SAIL else 1.0
	var def_speed: float = float(e.get("speed", 5.0)) * dmult
	es.speed = move_toward(float(es.speed), throttle * def_speed, def_speed * 0.5 * delta)
	if absf(float(es.speed)) > 0.05:
		es.heading = float(es.heading) + turn * float(e.get("turn", 1.1)) * dmult * delta
	var dir := Vector2(sin(float(es.heading)), -cos(float(es.heading)))
	var next: Vector2 = es.pos + dir * float(es.speed) * delta
	if world != null and world.is_land(next.x, next.y):
		es.speed = 0.0
		es.heading = float(es.heading) + 1.2 * delta
		return
	es.pos = next
	var n = e.get("node", null)
	if n != null and is_instance_valid(n):
		n.position = Vector3(es.pos.x, 0.0, es.pos.y)
		n.rotation.y = PI * 0.5 - float(es.heading)
		var sails: Node = n.get_node_or_null("Sails")
		if sails != null:
			sails.visible = float(es.sail_hp) > 0.05
			sails.scale = Vector3(1.0, clampf(float(es.sail_hp) * 0.7 + 0.3, 0.3, 1.0), 1.0)
			sails.rotation.z = DISMAST_TILT if dmult < 1.0 else 0.0

func _enemy_fire(e) -> void:
	var es: Dictionary = e.sim.ship
	var d: float = sim.ship.pos.distance_to(es.pos)
	if d > 200.0:
		return
	var fired: int = 0
	for i in es.cannons.size():
		var c: Dictionary = es.cannons[i]
		if float(c["cooldown"]) <= 0.0 and bool(c["loaded"]):
			var to_p: Vector2 = sim.ship.pos - es.pos
			var res: Dictionary = e.sim.fire(i, rad_to_deg(atan2(to_p.x, -to_p.y)), d)
			if bool(res.get("ok", false)):
				fired += 1
	if fired == 0:
		return
	var edir: float = rad_to_deg(atan2(sim.ship.pos.x - es.pos.x, -(sim.ship.pos.y - es.pos.y)))
	_spawn_tracer(es.pos, edir, 90.0, null)
	var edef: Dictionary = DB.ship(String(e.get("def_id", "")))
	var esize: Dictionary = edef.get("size", {})
	_muzzle_fx(es.pos, edir, float(esize.get("beam", 4.0)) * 0.5)
	if _rng.randf() < clampf(1.2 - d / 260.0, 0.15, 0.9):
		sim.apply_hit(6.0, "round", sim.ship.pos, {"leak_chance": 0.5})
		_hit_fx(sim.ship.pos, "round")

# ------------------------------------------------------------------ beasts

func _beast_count() -> int:
	var n: int = 0
	for b in beasts:
		if b.get("node") != null and is_instance_valid(b["node"]):
			n += 1
	return n

func _beast_model(mk: String) -> Dictionary:
	if _beast_mesh_cache.has(mk):
		return _beast_mesh_cache[mk]
	var built: Dictionary = MonsterMesh.build(mk, Game.seed_value)
	_beast_mesh_cache[mk] = built
	return built

func _beast_material(mk: String) -> StandardMaterial3D:
	if _beast_mats.has(mk):
		return _beast_mats[mk]
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.82
	m.metallic = 0.04
	if mk == "siren":
		m.rim_enabled = true
		m.rim = 0.5
		m.rim_tint = 0.6
	else:
		m.rim_enabled = true
		m.rim = 0.22
	_beast_mats[mk] = m
	return m

## Spawn a real sea beast: "monster" -> kraken, "siren" -> siren. One at a time.
func _spawn_beast(kind: String, pos: Vector2) -> void:
	var mk: String = "kraken" if kind == "monster" else "siren"
	var built: Dictionary = _beast_model(mk)
	var mat: StandardMaterial3D = _beast_material(mk)
	var node := Node3D.new()
	node.name = "Beast_" + mk
	var body := MeshInstance3D.new()
	body.mesh = built["body"]
	body.material_override = mat
	node.add_child(body)
	var parts: Array = []
	var pd_list: Array = built.get("parts", [])
	for i in pd_list.size():
		var pd: Dictionary = pd_list[i]
		var pm := MeshInstance3D.new()
		pm.mesh = pd["mesh"]
		pm.material_override = mat
		pm.position = pd.get("offset", Vector3.ZERO)
		node.add_child(pm)
		parts.append({"node": pm, "phase": float(pd.get("phase", 0.0)),
			"amp": float(pd.get("amp", 0.2)), "speed": float(pd.get("speed", 1.0))})
	node.position = Vector3(pos.x, 0.0, pos.y)
	node.scale = Vector3(1.15, 1.5, 1.15) if mk == "kraken" else Vector3(1.1, 1.25, 1.1)
	add_child(node)
	var ai = MonsterAI.new(_rng.randi()) if mk == "kraken" else SirenAI.new(_rng.randi())
	beasts.append({
		"node": node, "parts": parts, "kind": mk, "pos": pos,
		"heading": _rng.randf() * TAU, "speed": 0.0, "ai": ai, "state": {},
		"radius": float(built.get("radius", 8.0)), "hits": 0, "t": 0.0,
		"retreat_t": 0.0, "attack_cd": 0.0, "message": "", "wake_t": 0.0,
	})
	_beast_cd = 0.0
	_beast_churn_start(mk, float(built.get("radius", 8.0)))
	_add_log("The sea boils — something vast breaks the surface." if mk == "kraken" else "A wordless song curls over the water.", Color(0.66, 0.5, 0.85))
	_beast_msg = "The sea boils — something vast breaks the surface." if mk == "kraken" else "A wordless song curls over the water."

func _crew_charisma() -> float:
	var crew: Array = Game.player.get("crew", [])
	if crew.is_empty():
		return 0.5
	var total: float = 0.0
	for m in crew:
		var skills: Dictionary = (m as Dictionary).get("skills", {})
		total += clampf(float(skills.get("charisma", 0.0)), 0.0, 1.0)
	return total / float(crew.size())

## One frame of the beast loop: AI think, movement, attacks, song, despawn.
func _beast_step(delta: float) -> void:
	_beast_cd = maxf(0.0, _beast_cd - delta)
	if beasts.is_empty():
		return
	var crew_skill: float = _crew_charisma()
	var i: int = beasts.size() - 1
	while i >= 0:
		var b: Dictionary = beasts[i]
		b["t"] = float(b["t"]) + delta
		b["attack_cd"] = maxf(0.0, float(b.get("attack_cd", 0.0)) - delta)
		var node = b.get("node", null)
		if node == null or not is_instance_valid(node):
			beasts.remove_at(i)
			_beast_churn_free()
			i -= 1
			continue
		var bpos: Vector2 = b["pos"]
		var bhdg: float = float(b["heading"])
		var dist: float = bpos.distance_to(sim.ship.pos)
		var self_d: Dictionary = {"pos": bpos, "heading": bhdg}
		var ctx: Dictionary = {
			"dt": delta, "self": self_d, "player": sim.ship, "distance": dist,
			"state": b["state"], "damage_taken": int(b["hits"]),
			"crew_skill": crew_skill,
			"is_land": func(pt: Vector2) -> bool:
				return world != null and world.is_land(pt.x, pt.y),
			"to_open_water": func(pt: Vector2) -> Vector2:
				return world.nearest_open_water(pt.x, pt.y, 300.0) if world != null else pt,
		}
		var act: Dictionary = b["ai"].think(delta, ctx)
		b["state"] = ctx["state"]
		var mode: String = String(act.get("mode", "lurk"))
		var msg: String = String(act.get("message", ""))
		if msg != "" and msg != _beast_msg and world_time - _beast_log_t > 8.0:
			_beast_msg = msg
			_beast_log_t = world_time
			_add_log(msg, Color(0.7, 0.62, 0.86))
		# movement
		var mhat: float = float(act.get("throttle", 0.0))
		var mturn: float = float(act.get("turn", 0.0))
		var mspd: float = 6.8 if String(b["kind"]) == "kraken" else 3.4
		b["speed"] = move_toward(float(b["speed"]), mhat * mspd, mspd * 0.8 * delta)
		b["heading"] = bhdg + mturn * 1.1 * delta
		var dir := Vector2(sin(float(b["heading"])), -cos(float(b["heading"])))
		var next: Vector2 = bpos + dir * float(b["speed"]) * delta
		if world == null or not world.is_land(next.x, next.y):
			b["pos"] = next
		else:
			b["speed"] = 0.0
		# wake: water thrown up where the body moves
		b["wake_t"] = float(b.get("wake_t", 0.0)) - delta
		if float(b["speed"]) > 1.2 and float(b["wake_t"]) <= 0.0 and fx != null:
			b["wake_t"] = 0.3
			var rr: float = float(b["radius"]) * 0.7
			fx.splash(fx_pool, b["pos"] + Vector2(_rng.randf_range(-rr, rr), _rng.randf_range(-rr, rr)))
			_fx_grow_views()
		# kraken: the foam collar rides the water even while the body circles slowly
		if String(b["kind"]) == "kraken":
			_beast_churn_step(b, delta)
		# kraken: mauls the hull at close range
		if mode == "attack" and dist < float(b["radius"]) + 18.0 and float(b["attack_cd"]) <= 0.0:
			b["attack_cd"] = 2.4
			sim.apply_hit(5.0, "round", sim.ship.pos, {"leak_chance": 0.5})
			_hit_fx(sim.ship.pos, "grape")
			_splash(sim.ship.pos)
			_shake(0.85)
			_add_log("Tentacles smash the hull — 5 damage", Color(0.9, 0.5, 0.4))
		# siren: pulls at the helm and takes the weak-willed over the side
		if mode == "lure":
			var pull: float = clampf(float(act.get("pull", 0.0)), 0.0, 1.0)
			if pull > 0.05:
				var to_s: Vector2 = (b["pos"] - sim.ship.pos).normalized()
				sim.ship.pos = sim.ship.pos + to_s * pull * 6.0 * delta
			var deserters: int = int(act.get("deserters", 0))
			for k in deserters:
				_siren_deserter()
		# despawn
		var gone: bool = false
		if String(b["kind"]) == "siren" and b["ai"].has_method("is_gone") and bool(b["ai"].is_gone()):
			gone = true
		if gone or mode == "retreat" or dist > 900.0:
			b["retreat_t"] = float(b["retreat_t"]) + delta
		else:
			b["retreat_t"] = 0.0
		if float(b["retreat_t"]) > 9.0 or dist > 900.0:
			if mode == "retreat" and String(b["kind"]) == "kraken":
				Game.player["renown"] = int(Game.player.get("renown", 0)) + 10
				_add_log("The kraken sounds and is gone. +10 renown", Color(0.85, 0.8, 0.5))
			if String(b["kind"]) == "siren" and gone:
				_add_log("The song fades under the swell", Color(0.7, 0.62, 0.86))
			beasts.remove_at(i)
			_beast_churn_free()
			i -= 1
			continue
		# animate
		var t: float = float(b["t"])
		node.position = Vector3(float(b["pos"].x), sin(t * 1.3) * 0.14, float(b["pos"].y))
		node.rotation.y = -float(b["heading"])
		node.rotation.z = sin(t * 0.9) * 0.045
		for part in b["parts"]:
			var pn = part["node"]
			if pn != null and is_instance_valid(pn):
				pn.rotation.x = sin(t * float(part["speed"]) + float(part["phase"])) * float(part["amp"])
				pn.rotation.z = cos(t * float(part["speed"]) * 0.7 + float(part["phase"])) * float(part["amp"]) * 0.6
		i -= 1

## ---------------------------------------------------------------- kraken churn
## Foam the kraken drags through the water while it circles. The wake only fires
## above 1.2 m/s, so a kraken idling at the surface left bare water around its
## body and the tentacles read as props floating on a clean sheet. Two thin
## CombatFX rings ride just above the swell at the body radius, counter-rotating,
## and a splash breaks on the ring edge twice a second even at zero speed.
## The rings sit at 2.1 / 2.4 m because the water sums to a 1.6 m crest: at the
## waterline the opaque sea swallowed them completely (the map marker needed the
## same lift, and a first version at 0.5 / 0.75 m was invisible in a live shot).
var _churn: Array = []
var _churn_t: float = 0.0


func _beast_churn_start(mk: String, radius: float) -> void:
	_beast_churn_free()
	if mk != "kraken":
		return
	var spec := [
		{"inner": 0.55, "outer": 1.0, "alpha": 0.22, "spin": 0.30, "y": 1.15, "holes": 0.55},
		{"inner": 0.86, "outer": 1.20, "alpha": 0.13, "spin": -0.22, "y": 1.35, "holes": 0.70},
	]
	for s in spec:
		var mi := MeshInstance3D.new()
		mi.mesh = CombatFX.foam_ring(float(s["inner"]), float(s["outer"]), 44, float(s["holes"]))
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(0.86, 0.94, 0.95, float(s["alpha"]))
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		mi.material_override = m
		mi.position = Vector3(0.0, float(s["y"]), 0.0)
		mi.scale = Vector3(radius * 1.5, 1.0, radius * 1.5)
		add_child(mi)
		_churn.append({"node": mi, "mat": m, "base_alpha": float(s["alpha"]),
			"spin": float(s["spin"]), "y": float(s["y"])})


func _beast_churn_free() -> void:
	for c in _churn:
		var mi = c.get("node", null)
		if mi != null and is_instance_valid(mi):
			mi.queue_free()
	_churn.clear()
	_churn_t = 0.0


func _beast_churn_step(b: Dictionary, delta: float) -> void:
	if _churn.is_empty():
		return
	var pos: Vector2 = b["pos"]
	var radius: float = float(b["radius"])
	var t: float = float(b["t"])
	_churn_t += delta
	var active: float = clampf(float(b["speed"]) / 4.0, 0.22, 1.0)
	for c in _churn:
		var mi = c.get("node", null)
		if mi == null or not is_instance_valid(mi):
			continue
		mi.position = Vector3(pos.x, float(c["y"]), pos.y)
		mi.rotation.y = t * float(c["spin"])
		var pulse: float = 1.0 + 0.10 * sin(t * 1.7 + float(c["spin"]) * 6.0)
		mi.scale = Vector3(radius * 1.5 * pulse, 1.0, radius * 1.5 * pulse)
		var m = c.get("mat", null)
		if m != null:
			var a: float = float(c["base_alpha"]) * (0.5 + 0.5 * active) \
				* (0.75 + 0.25 * sin(t * 2.3))
			m.albedo_color = Color(0.86, 0.94, 0.95, a)
	# a splash on the ring edge even when the body is standing still: two per
	# second is what actually reads as boiling water (the arcs only frame it)
	if _churn_t > 0.28:
		_churn_t = 0.0
		var ang: float = t * 2.1 + float(_rng.randi_range(0, 6)) * 0.9
		var off := Vector2(cos(ang), sin(ang)) * radius * 1.02
		if fx != null:
			fx.splash(fx_pool, pos + off)
			_fx_grow_views()


func _siren_deserter() -> void:
	var crew: Array = Game.player.get("crew", [])
	var alive: Array = []
	for m in crew:
		if float((m as Dictionary).get("health", 1.0)) > 0.3:
			alive.append(m)
	if alive.size() <= 2:
		return
	var pick: Dictionary = alive[_rng.randi_range(0, alive.size() - 1)]
	crew.erase(pick)
	Game.player["crew"] = crew
	sim.ship.crew = crew
	if crew_screen != null and crew_screen.is_open():
		crew_screen.refresh(crew, sim.ship, _crew_state())
	_add_log("%s walked into the water, eyes open, smiling" % String(pick.get("name", "A hand")), Color(0.7, 0.6, 0.85))

# ------------------------------------------------------------------ whaling

## The sea half of the whaling loop, driven from here: the pod manager decides where
## the animals are and when they come up, this file draws them, takes the harpoon, runs
## the fight against whaling.gd and books the oil. Everything is stepped from
## _physics_process so the harpoon, the tow line and the cargo all read one state.

func _setup_whaling() -> void:
	var seed_v: int = Game.seed_value + 31
	_whale_sea = WhaleSpawner.new(seed_v)
	_whale_sea.setup({
		"seed": seed_v,
		"renown": float(Game.player.get("renown", 0.0)),
		"ports": ports,
		"max_pods": 3,
		# a whale is never placed on land: the pod manager asks the world
		"is_water": func(pt: Vector2) -> bool:
			return world != null and not world.is_land(pt.x, pt.y),
	})
	# vertex-coloured meshes need one material per part kind; the whale is a single
	# vertex-coloured soup, so one body material covers body, jaw, fluke and flippers
	_whale_body_mat = StandardMaterial3D.new()
	_whale_body_mat.vertex_color_use_as_albedo = true
	_whale_body_mat.albedo_color = Color(0.42, 0.46, 0.52)  # blue-grey tint, kills the tan wash
	_whale_body_mat.roughness = 0.88
	# the scene sun is golden hour (1.0/0.74/0.46): on a dark cool albedo its warm light reads
	# brown on the back. A small cool emission keeps the dorsal band blue at every angle.
	_whale_body_mat.emission_enabled = true
	_whale_body_mat.emission = Color(0.06, 0.09, 0.13)
	_whale_body_mat.emission_energy_multiplier = 1.0
	_whale_body_mat.metallic = 0.0
	_iron_mat = StandardMaterial3D.new()
	_iron_mat.vertex_color_use_as_albedo = true
	_iron_mat.roughness = 0.5
	_iron_mat.metallic = 0.4
	_tow_mat = StandardMaterial3D.new()
	_tow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_tow_mat.albedo_color = Color(0.46, 0.36, 0.22)
	_tow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED


## Per frame: step the sea, then follow it with the views, the fights, the irons and
## the hint. One call, so a scene that pauses the map pauses the whaling too.
func _whale_step(delta: float) -> void:
	if _whale_sea == null or sim == null or sim.ship.is_empty():
		return
	var pos: Vector2 = sim.ship.pos
	var kn: float = absf(float(sim.ship.speed)) * KN_PER_MS
	# The sea speaks m/s (wind.field() is 0..22 m/s, a fresh breeze is 8..12) and the pod
	# manager's gale gate reads KNOTS (`WIND_SPOOK_KN`, a gale at 32 kn = 16.5 m/s). The
	# shell used to hand it the raw m/s, so the gate read 16 m/s as "16"; converting to
	# knots without moving the threshold would have put every surfaced whale down on an
	# ordinary day (the field runs 8..12 m/s = 15..23 kn). One conversion here, and the
	# gate at a real gale: both ends of the hand-off now speak knots.
	var wind_kn: float = float(Game.player.get("wind_speed", 8.0)) * KN_PER_MS
	var rect := Rect2(pos - Vector2(WHALE_RECT, WHALE_RECT) * 0.5,
		Vector2(WHALE_RECT, WHALE_RECT))
	var events: Array = _whale_sea.step(delta, pos, kn, wind_kn, rect)
	for e in events:
		if e is Dictionary:
			_whale_event(e)
	_whale_sync_views(delta)
	_whale_sync_fights(delta)
	_whale_sync_harpoons()
	_whale_sync_hint()


## One transition of the sea half: a spout, a splash, a line of log, or a clean-up.
func _whale_event(e: Dictionary) -> void:
	var kind: String = String(e.get("type", ""))
	var at: Vector2 = e.get("pos", Vector2.ZERO)
	var dist: float = float(e.get("dist", -1.0))
	var length: float = float(e.get("length", 16.0))
	match kind:
		"surfaced":
			_spout(at, length)
			if dist >= 0.0:
				# the range and the bearing: at 1200 m she is off the minimap, so the log
				# line is the only thing that tells the player which way to sail
				_add_log("A whale breaks the surface — %d m %s" % [int(dist), _bearing_name(sim.ship.pos, at)],
					Color(0.74, 0.86, 0.92))
		"dive":
			# the sound she takes after a surface: foam where she went down
			_splash(at)
		"flee":
			_spout(at, length)
			_add_log("She is off — the boat came in too fast", Color(0.9, 0.66, 0.42))
		"escaped":
			_whale_gone(String(e.get("id", "")), "The whale shook the irons and went down for good")
		"dead":
			_whale_gone(String(e.get("id", "")), "")


## The spout of a surfaced animal: a tall splash at her head plus the body of spray.
## Kept cheap — it is a puff, not a water simulation.
func _spout(at: Vector2, length: float) -> void:
	if fx == null:
		return
	var r: float = clampf(length * 0.12, 1.2, 3.2)
	fx.splash(fx_pool, at)
	fx.splash(fx_pool, at + Vector2(_rng.randf_range(-r, r), _rng.randf_range(-r, r)))
	_fx_grow_views()


func _whale_sync_views(delta: float) -> void:
	var live: Dictionary = {}
	for pod in _whale_sea.pods():
		if not (pod is Dictionary):
			continue
		for w in (pod as Dictionary).get("whales", []):
			if not (w is Dictionary):
				continue
			var ww: Dictionary = w
			var id: String = String(ww.get("id", ""))
			if id == "":
				continue
			live[id] = true
			var view: Dictionary = _whale_view(id, ww)
			if view.is_empty():
				continue
			_place_whale(view, ww, delta)
	for id in _whale_views.keys():
		if not live.has(id):
			_whale_free_view(String(id))


## Build the animal once, the first time the sea reports her. The mesh library draws a
## 12..22 m whale of its own; the pod's length (which grew with renown) is applied as a
## uniform scale, so a 20 m mother and a 7 m calf come from one mesh. Parts are the
## jaw, the fluke and the two flippers, each pivoting at its own offset.
func _whale_view(id: String, w: Dictionary) -> Dictionary:
	if _whale_views.has(id):
		return _whale_views[id]
	var length: float = float(w.get("length", 16.0))
	var built: Dictionary = WhaleMesh.build(absi(("whale_" + id).hash()) % 2147483647 + 1)
	if built.is_empty():
		return {}
	var node := Node3D.new()
	node.name = "Whale_" + id
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = built["mesh"]
	body.material_override = _whale_body_mat
	node.add_child(body)
	var parts: Array = []
	for pd in built.get("parts", []):
		if not (pd is Dictionary):
			continue
		var spec: Dictionary = pd
		var mi := MeshInstance3D.new()
		mi.name = String(spec.get("name", "part"))
		mi.mesh = spec.get("mesh", null)
		mi.material_override = _whale_body_mat
		mi.position = spec.get("offset", Vector3.ZERO)
		node.add_child(mi)
		parts.append({
			"node": mi,
			"name": String(spec.get("name", "")),
			"phase": float(spec.get("phase", 0.0)),
			"amp": float(spec.get("amp", 0.2)),
			"speed": float(spec.get("speed", 1.0)),
		})
	# scale = the pod's length over the length the mesh was built at
	var s: float = clampf(length / maxf(float(built.get("length", 16.0)), 1.0), 0.15, 3.0)
	node.scale = Vector3(s, s, s)
	add_child(node)
	var view: Dictionary = {
		"node": node, "parts": parts, "built": built, "length": length, "scale": s,
		"calf": bool(w.get("calf", false)),
	}
	_whale_views[id] = view
	return view


func _place_whale(view: Dictionary, w: Dictionary, _delta: float) -> void:
	var node: Node3D = view["node"]
	if node == null or not is_instance_valid(node):
		return
	var chapter: String = String(w.get("chapter", "cruise"))
	var p: Vector2 = w.get("pos", Vector2.ZERO)
	var heading: float = float(w.get("heading", 0.0))
	var t: float = world_time
	# she is genuinely under the water while cruising and gone while sounding; only a
	# surfaced animal (or one fast to the boat) breaks the surface
	var draft: float = 1.4 if chapter == "cruise" else 0.0
	node.visible = chapter != "dive"
	node.position = Vector3(p.x, _whale_surface(p) - draft + sin(t * 1.1 + p.x * 0.05) * 0.10, p.y)
	# the mesh runs head-first down +Z, the world heading runs +X at zero, so the same
	# quarter-turn the ships use puts her bow where she is swimming
	node.rotation.y = PI * 0.5 - heading
	node.rotation.x = sin(t * 0.9 + p.y * 0.07) * 0.05
	var phase: float = 1.0 if String(w.get("state", "")) == "flee" else 0.0
	for part in view["parts"]:
		var pn: Node3D = (part as Dictionary)["node"]
		if pn == null or not is_instance_valid(pn):
			continue
		var ph: float = t * float(part["speed"]) + float(part["phase"]) + phase
		var amp: float = float(part["amp"])
		match String(part["name"]):
			"fluke":
				pn.rotation.y = sin(ph) * amp
			"jaw":
				pn.rotation.x = 0.12 + sin(ph * 0.5) * amp * 0.35
			_:
				var side: float = -1.0 if String(part["name"]).ends_with("_l") else 1.0
				pn.rotation.z = sin(ph) * amp * side


func _whale_free_view(id: String) -> void:
	if not _whale_views.has(id):
		return
	var view: Dictionary = _whale_views[id]
	var node: Variant = view.get("node", null)
	if node != null and is_instance_valid(node):
		node.queue_free()
	_whale_views.erase(id)


## Drop everything that belonged to one animal: her body, her fight and her irons.
func _whale_gone(id: String, line: String) -> void:
	if id == "":
		return
	_whale_free_view(id)
	_whale_fights.erase(id)
	_whale_harpoons_drop(id)
	if line != "":
		_add_log(line, Color(0.85, 0.7, 0.45))


# ------------------------------------------------------------------- the fight

## The whaling model for one animal. It starts in cruise with a 60..180 s surfacing
## clock, but the player can only reach a whale that is already up, so her clock is run
## forward once, on the first iron, until she surfaces. From then on it is the model
## that owns her: harpoons, soundings, the strike and the yield.
func _whale_fight(id: String, w: Dictionary):
	if _whale_fights.has(id):
		return _whale_fights[id]
	var f = Whaling.new(absi(("fight_" + id).hash()) % 2147483647 + 1)
	f.setup({
		"length": float(w.get("length", 16.0)),
		"speed_kn": maxf(float(w.get("speed_kn", 2.0)), 1.0),
		"tryworks": Whaling.tryworks_level(sim.ship),
	})
	var guard: int = 0
	while f.state() == Whaling.CRUISE and guard < 400:
		f.step(1.0)
		guard += 1
	_whale_fights[id] = f
	return f


func _whale_sync_fights(delta: float) -> void:
	for id in _whale_fights.keys():
		var f = _whale_fights[id]
		if f == null:
			_whale_fights.erase(id)
			continue
		var events: Array = f.step(delta)
		for e in events:
			if e is Dictionary:
				_whale_fight_event(String(id), e, f)
		# Fast to the boat she lashes back. strike() carries its own cooldown and queues
		# the hit as an event, so the damage lands through the same event path as the
		# harpoon: never twice for one blow.
		if f.attached() > 0:
			f.strike()
		# A verb can end her between steps (the last iron kills her in _whale_harpoon),
		# so the end of the fight is read off the model every frame, not off a transition.
		if bool(f.dead()):
			_whale_land(String(id), f)
			continue
		if bool(f.escaped()):
			_whale_release(String(id))


## She worked the last iron out: the whale keeps swimming, the boat loses the fight and
## the lines. Nothing is harvested.
func _whale_release(id: String) -> void:
	if not _whale_fights.has(id):
		return
	_whale_fights.erase(id)
	_whale_harpoons_drop(id)
	_add_log("She worked the irons out and went down", Color(0.9, 0.6, 0.4))


func _whale_fight_event(id: String, e: Dictionary, f) -> void:
	var kind: String = String(e.get("type", ""))
	var w: Dictionary = _whale_sea.whale(id)
	var at: Vector2 = w.get("pos", sim.ship.pos) if not w.is_empty() else sim.ship.pos
	match kind:
		"harpoon":
			_hit_fx(at, "round")
			_splash(at)
			_add_log("The iron is home — %d in her" % int(e.get("attached", f.attached())),
				Color(0.95, 0.78, 0.42))
		"lance":
			_hit_fx(at, "round")
			_add_log("The lance goes in — she is finished", Color(0.95, 0.7, 0.4))
		"strike":
			_whale_strike_hit(id, e)
		"shake":
			_add_log("She shakes an iron out and sounds", Color(0.9, 0.6, 0.4))
			# the iron she worked loose keeps its place in her flank but stops being the
			# one the line is made fast to
			for i in range(_harpoons.size() - 1, -1, -1):
				var hp: Dictionary = _harpoons[i]
				if String(hp.get("id", "")) != id:
					continue
				hp["state"] = HarpoonFX.with_lost(hp["state"],
					world_time - float((hp["state"] as Dictionary).get("born", 0.0)))
				break
		"lost":
			_add_log("The irons are all out — she is free", Color(0.9, 0.5, 0.35))
		"cut":
			# CUT [X]: every line is cut, she sounds and the boat pays for it
			_splash(at)
			_whale_harpoons_drop(id)
			var cut_n: int = int(e.get("count", 0))
			_add_log("The lines part — %d iron%s out of her" % [cut_n, "" if cut_n == 1 else "s"],
				Color(0.88, 0.84, 0.6))
		"cut_one":
			# CUT ONE [V]: only the newest iron is cut; the rest stay fast
			_drop_newest_harpoon(id)
			_add_log("One line is cut — %d still fast" % int(e.get("remaining", 0)),
				Color(0.88, 0.84, 0.6))
		"escape":
			# she got clear of the boat: the fight ends, the whale goes on swimming
			_whale_release(id)


## A fastened whale strikes back: hull damage, leaks and wounded hands, exactly as the
## model rolled them.
func _whale_strike_hit(id: String, e: Dictionary) -> void:
	if not bool(e.get("hit", false)):
		_add_log("The whale lashes — the boat gets clear", Color(0.85, 0.8, 0.6))
		return
	var hull: int = int(e.get("hull", 0))
	var crew_n: int = int(e.get("crew", 0))
	sim.apply_hit(float(hull), "round", sim.ship.pos, {"leak_chance": 0.6})
	_hit_fx(sim.ship.pos, "round")
	_shake(0.7)
	_whale_hurt_crew(crew_n)
	_add_log("The whale breaks across the boat — %d hull, %d hurt" % [hull, crew_n],
		Color(0.92, 0.42, 0.32))


## Hands the whale broke across the rail. The ship's roster is the one the fight and the
## muster screen read (ShipSim copies it out of Game.player at setup), so the injury is
## written there and mirrored back onto the same person in the player's roster by id.
func _whale_hurt_crew(n: int) -> void:
	if n <= 0 or sim == null:
		return
	var roster: Array = sim.ship.get("crew", [])
	var hurt: int = 0
	for m in roster:
		if hurt >= n:
			break
		if not (m is Dictionary):
			continue
		var member: Dictionary = m
		if float(member.get("health", 0.0)) <= 0.05:
			continue
		member["health"] = maxf(0.0, float(member.get("health", 1.0)) - _rng.randf_range(0.25, 0.45))
		_mirror_crew_health(String(member.get("id", "")), float(member["health"]))
		hurt += 1
	if hurt > 0 and crew_screen != null and crew_screen.is_open():
		crew_screen.refresh(roster, sim.ship, _crew_state())


## Keep the two rosters telling the same story: a hurt hand is hurt in both.
func _mirror_crew_health(id: String, health: float) -> void:
	if id == "":
		return
	var crew: Array = Game.player.get("crew", [])
	for m in crew:
		if m is Dictionary and String((m as Dictionary).get("id", "")) == id:
			(m as Dictionary)["health"] = health
			return


## She is dead: the tryworks scale the yield, the hold takes what it can, and the sea
## forgets her. HOLD_FLOOR is 12 units, so a skiff of 8 always leaves some behind.
func _whale_land(id: String, f) -> void:
	var res: Dictionary = f.processing(Whaling.tryworks_level(sim.ship))
	var level: int = int(res.get("tryworks", 0))
	var cap: int = int(sim.ship.get("cargo_cap", 8))
	var goods: Dictionary = res.get("goods", {})
	var ids: Array = [Whaling.GOOD_OIL, Whaling.GOOD_BALEEN, Whaling.GOOD_BONE, Whaling.GOOD_MEAT]
	var taken: int = 0
	var left: int = 0
	for gid in ids:
		var qty: int = int(goods.get(gid, 0))
		if qty <= 0:
			continue
		var put: int = Cargo.add(sim.ship.cargo, cap, String(gid), qty)
		taken += put
		left += qty - put
	_add_log("Whale landed — %d units of oil, bone and baleen" % taken, Color(0.95, 0.85, 0.5))
	if level > 0:
		_add_log("Tryworks %d: the yield is %d%% richer" % [level, int(round(float(Whaling.TRYWORKS_MULT[level]) * 100.0) - 100)],
			Color(0.9, 0.8, 0.55))
	if left > 0:
		_add_log("Hold full — %d units left in the water" % left, Color(0.9, 0.6, 0.4))
	Game.player["renown"] = int(Game.player.get("renown", 0)) + 8
	_whale_sea.kill(id)
	_whale_free_view(id)
	_whale_fights.erase(id)
	_whale_harpoons_drop(id)


# ------------------------------------------------------------------- harpooning

## HARPOON: one iron at the nearest whale inside HARPOON_RANGE_M, and only at 4 kn or
## less — a faster approach sounds her instead of fastening her.
func _whale_harpoon() -> void:
	if sim == null or sim.ship.is_empty() or _whale_sea == null:
		return
	var target: Dictionary = {}
	var best_d: float = HARPOON_RANGE_M
	for pod in _whale_sea.pods():
		if not (pod is Dictionary):
			continue
		for w in (pod as Dictionary).get("whales", []):
			if not (w is Dictionary):
				continue
			var ww: Dictionary = w
			var d: float = sim.ship.pos.distance_to(ww.get("pos", sim.ship.pos))
			if d < best_d:
				best_d = d
				target = ww
	if target.is_empty():
		_add_log("No whale within %d m — a boat iron does not reach further" % int(HARPOON_RANGE_M),
			Color(0.8, 0.8, 0.7))
		return
	var id: String = String(target.get("id", ""))
	var f = _whale_fight(id, target)
	if f == null:
		return
	var kn: float = absf(float(sim.ship.speed)) * KN_PER_MS
	var res: Dictionary = f.harpoon(best_d, kn)
	if not bool(res.get("ok", false)):
		match String(res.get("reason", "")):
			"too_fast":
				_splash(target.get("pos", sim.ship.pos))
				_add_log("Too fast — she sounds and runs (%d kn over ground)" % int(round(kn)),
					Color(0.9, 0.55, 0.35))
			"reloading":
				_add_log("The iron is not back in the rack yet", Color(0.85, 0.82, 0.7))
			"sounding":
				_add_log("She is under — wait for the spout", Color(0.8, 0.8, 0.7))
			"submerged":
				_add_log("Nothing to hit — she is deep", Color(0.8, 0.8, 0.7))
			"out_of_range":
				_add_log("She is past the reach of an iron", Color(0.8, 0.8, 0.7))
			_:
				_add_log("No shot: %s" % String(res.get("reason", "blocked")),
					Color(0.85, 0.8, 0.7))
		return
	# fast to the boat: the sea half hears about it, the iron goes in, the line pays out
	_whale_sea.struck(id)
	_launch_harpoon(id, target, float(res.get("damage", 0.0)))
	_shake(0.35)
	_add_log("Harpoon in! %d in her — she runs" % int(res.get("harpoons", 1)),
		Color(0.98, 0.82, 0.45))


## CUT [X] / CUT ONE [V]: the axe. Once an iron is in her the boat is tied to a two-ton
## animal that tows it and strikes back, and this is the way out of a fight that has gone
## wrong. It was wired to nothing — whaling.cut_line() / cut_one() had no caller in any
## scene file, and H was the only whaling key — so a player in a bad fight had no way to
## take an axe to the line. One cut is logged from the model's own event
## (_whale_fight_event) on the next step, so a cut made by either verb, or by a future
## screen, logs exactly one line.
func _whale_cut(one: bool) -> void:
	if sim == null or sim.ship.is_empty() or _whale_sea == null:
		return
	var id: String = _whale_ironed_id()
	if id == "":
		_add_log("Nothing to cut — no iron is in her", Color(0.8, 0.8, 0.7))
		return
	var f = _whale_fights.get(id, null)
	if f == null:
		_add_log("Nothing to cut — the line is gone", Color(0.8, 0.8, 0.7))
		return
	var res: Dictionary = f.cut_one() if one else f.cut_line()
	if not bool(res.get("ok", false)):
		_add_log("Cannot cut: %s" % String(res.get("reason", "blocked")), Color(0.85, 0.8, 0.7))
		return
	_shake(0.25)


## The whale the boat is fast to (nearest fight with at least one iron still in her),
## "" when there is nothing to cut. Always read from the model, never from the drawn
## irons, so a cut that already dropped them cannot be repeated off stale geometry.
func _whale_ironed_id() -> String:
	var best_id: String = ""
	var best_d: float = INF
	for key in _whale_fights.keys():
		var f = _whale_fights[key]
		if f == null or int(f.attached()) <= 0:
			continue
		var id: String = String(key)
		var w: Dictionary = _whale_sea.whale(id)
		if w.is_empty():
			continue
		var d: float = sim.ship.pos.distance_to(w.get("pos", sim.ship.pos))
		if d < best_d:
			best_d = d
			best_id = id
	return best_id


func _launch_harpoon(id: String, w: Dictionary, damage: float) -> void:
	var boat: Vector3 = _whale_boat_anchor()
	var whale: Vector3 = _whale_world(w)
	var index: int = _harpoons_for(id).size() + 1
	var st: Dictionary = HarpoonFX.launch(boat, whale, world_time, {
		"whale_radius": clampf(float(w.get("length", 16.0)) * 0.14, 1.5, 3.2),
		"index": index,
	})
	var mi := MeshInstance3D.new()
	mi.name = "Harpoon"
	mi.mesh = _iron_mesh(int(st.get("seed", 1)))
	mi.material_override = _iron_mat
	mi.top_level = true
	mi.transform = HarpoonFX.xform_at(st, 0.0)
	add_child(mi)
	# the line: one ImmediateMesh rebuilt every frame, so the rope is always exactly
	# boat-to-iron instead of a cached arc that drifts
	var rope := MeshInstance3D.new()
	rope.name = "TowLine"
	var im := ImmediateMesh.new()
	rope.mesh = im
	rope.material_override = _tow_mat
	rope.top_level = true
	rope.visible = false
	add_child(rope)
	_harpoons.append({"id": id, "state": st, "node": mi, "rope": rope, "index": index,
		"damage": damage})
	if _harpoons.size() > MAX_HARPOONS_DRAWN:
		var old: Dictionary = _harpoons.pop_front()
		_free_harpoon(old)


## Irons differ only in the length the seed draws, so one mesh per seed is enough.
func _iron_mesh(seed_v: int) -> ArrayMesh:
	if _iron_meshes.has(seed_v):
		return _iron_meshes[seed_v]
	var m: ArrayMesh = HarpoonFX.mesh(seed_v)
	_iron_meshes[seed_v] = m
	return m


func _whale_boat_anchor() -> Vector3:
	return Vector3(sim.ship.pos.x, 1.05, sim.ship.pos.y)


## Compass point from one place to another, in the game's own heading convention
## (0 = north, +X = east): "NE 45°", the same words the helm panel uses.
func _bearing_name(from: Vector2, to: Vector2) -> String:
	var d: Vector2 = to - from
	if d.length_squared() < 1.0:
		return ""
	return _course_name(atan2(d.x, -d.y))


## Where the sea is under a whale, so the body, the iron and the line all agree about
## which wave she is lying in.
func _whale_surface(p: Vector2) -> float:
	return Ocean.height(p, world_time * 1.0, float(Game.player.get("wind_speed", 10.0)))


func _whale_world(w: Dictionary) -> Vector3:
	var p: Vector2 = w.get("pos", Vector2.ZERO)
	return Vector3(p.x, _whale_surface(p), p.y)


## An embedded iron rides her flank: every frame the anchors are re-derived from where
## the boat and the whale actually are, so the shaft sits on her skin and the tow line
## runs from the boat to the lashing instead of to a stale point in the water.
func _harpoon_follow(st: Dictionary, boat: Vector3, whale: Vector3) -> void:
	var flat := Vector3(whale.x - boat.x, 0.0, whale.z - boat.z)
	if flat.length_squared() < 1e-6:
		return
	var dir: Vector3 = flat / flat.length()
	var body_r: float = clampf(float(st.get("whale_radius", HarpoonFX.FLANK_RADIUS)), 0.0, HarpoonFX.FLANK_MAX)
	var flank: float = clampf(body_r - HarpoonFX.FLANK_PENETRATION, 0.15, HarpoonFX.FLANK_MAX)
	st["boat"] = boat
	st["whale"] = whale
	st["dir"] = dir
	st["impact"] = whale - dir * flank + Vector3.UP * HarpoonFX.FLANK_UP
	st["dist"] = flat.length()
	var bow: Variant = st.get("bow", null)
	if bow is Vector3:
		st["chord"] = (st["impact"] as Vector3) - (bow as Vector3)


func _whale_sync_harpoons() -> void:
	for i in range(_harpoons.size() - 1, -1, -1):
		var hp: Dictionary = _harpoons[i]
		var id: String = String(hp.get("id", ""))
		var w: Dictionary = _whale_sea.whale(id)
		if w.is_empty() or not _whale_views.has(id):
			_free_harpoon(hp)
			_harpoons.remove_at(i)
			continue
		var st: Dictionary = hp["state"]
		var born: float = float(st.get("born", 0.0))
		var age: float = maxf(world_time - born, 0.0)
		var flight: float = maxf(float(st.get("flight", 0.4)), 0.01)
		var boat: Vector3 = _whale_boat_anchor()
		var whale: Vector3 = _whale_world(w)
		# in flight the iron keeps the arc it was thrown on; once it is home it rides her
		if age >= flight:
			_harpoon_follow(st, boat, whale)
		var node: Variant = hp.get("node", null)
		if node != null and is_instance_valid(node):
			(node as Node3D).transform = HarpoonFX.xform_at(st, age)
		var rope: Variant = hp.get("rope", null)
		if rope == null or not is_instance_valid(rope):
			continue
		var rn: MeshInstance3D = rope
		if age < flight:
			rn.visible = false
			continue
		# the line is dead straight while she is sounding under the tow, slack at the top
		var sag: float = HarpoonFX.sag_for(String(w.get("chapter", "")))
		var anchor: Vector3 = HarpoonFX.line_anchor(st)
		rn.visible = _fill_rope(rn, boat, anchor, sag)


func _fill_rope(rn: MeshInstance3D, from: Vector3, to: Vector3, sag: float) -> bool:
	var im: ImmediateMesh = rn.mesh as ImmediateMesh
	if im == null:
		return false
	im.clear_surfaces()
	var pts: PackedVector3Array = HarpoonFX.rope_ribbon_points(from, to, sag, world_time,
		HARPOON_LINE_WIDTH)
	if pts.size() < 3:
		return false
	# A heavy tow line lies on the sea, and the sea is not flat: every vertex is lifted
	# onto the swell (the same Ocean.height the hull rides) plus a hand's width, so the
	# line neither dips into a wave trough nor hangs in the air over a crest.
	var wind: float = float(Game.player.get("wind_speed", 10.0))
	for i in pts.size():
		var wp := Vector2(pts[i].x, pts[i].z)
		var surface: float = Ocean.height(wp, world_time * 1.0, wind) + 0.06
		if pts[i].y < surface:
			pts[i].y = surface
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for p in pts:
		im.surface_add_vertex(p)
	im.surface_end()
	return true


func _free_harpoon(hp: Dictionary) -> void:
	for key in ["node", "rope"]:
		var n: Variant = hp.get(key, null)
		if n != null and is_instance_valid(n):
			n.queue_free()


func _whale_harpoons_drop(id: String) -> void:
	for i in range(_harpoons.size() - 1, -1, -1):
		if String((_harpoons[i] as Dictionary).get("id", "")) == id:
			_free_harpoon(_harpoons[i])
			_harpoons.remove_at(i)


## CUT ONE: the newest iron drawn for this whale is the one whose line parts. The list
## is kept in the order the irons were thrown, so the last entry for the id is the newest.
func _drop_newest_harpoon(id: String) -> void:
	for i in range(_harpoons.size() - 1, -1, -1):
		if String((_harpoons[i] as Dictionary).get("id", "")) == id:
			_free_harpoon(_harpoons[i])
			_harpoons.remove_at(i)
			return


func _harpoons_for(id: String) -> Array:
	var out: Array = []
	for hp in _harpoons:
		if String((hp as Dictionary).get("id", "")) == id:
			out.append(hp)
	return out


# ------------------------------------------------------------------- the hint

## The HUD line. Two states, in the order the fight needs them:
##   * a whale with an iron in her: the axe — CUT [X] / CUT ONE [V], the only way out of
##     a fight that has gone wrong, and until this line existed reachable from no key;
##   * a surfaced whale inside 120 m: the iron — HARPOON [H] at her.
func _whale_sync_hint() -> void:
	var best: Dictionary = {}
	var best_d: float = WHALE_HINT_DIST
	var fast_id: String = ""
	var fast_d: float = INF
	for pod in _whale_sea.pods():
		if not (pod is Dictionary):
			continue
		for w in (pod as Dictionary).get("whales", []):
			if not (w is Dictionary):
				continue
			var ww: Dictionary = w
			var id: String = String(ww.get("id", ""))
			var d: float = sim.ship.pos.distance_to(ww.get("pos", sim.ship.pos))
			var ff = _whale_fights.get(id, null)
			if ff != null and int(ff.attached()) > 0 and d < fast_d:
				fast_d = d
				fast_id = id
			if String(ww.get("chapter", "")) != "surface":
				continue
			if d < best_d:
				best_d = d
				best = ww
	if fast_id != "":
		_whale_hint_id = fast_id
		_whale_hint_dist = fast_d
		_whale_hint = "FAST TO THE WHALE · CUT [X] / CUT ONE [V]"
		return
	if best.is_empty():
		_whale_hint = ""
		_whale_hint_id = ""
		_whale_hint_dist = -1.0
		return
	_whale_hint_id = String(best.get("id", ""))
	_whale_hint_dist = best_d
	_whale_hint = "WHALE %d m · HARPOON [H]" % int(round(best_d))


## The hint the HUD draws, in one string: the HUD's button visibility is state, not
## paint, and is synced every frame rather than inside the draw pass.
func whale_hint() -> String:
	return _whale_hint


## True while the mission's card is on screen: the HUD steps its cues around it instead
## of drawing under it.
func tutorial_card_open() -> bool:
	return tutorial_screen != null and tutorial_screen.is_open()


## True while a line is fast to the boat — the CUT [X] / CUT ONE [V] touch controls the
## HUD would build read this one predicate, so a button never offers a cut the model
## will refuse (playtest 2: both cut verbs were keyboard-only).
func whale_cut_ready() -> bool:
	return _whale_ironed_id() != ""


## Read side for the web bridge and the headless glue tests: one callable snapshot of
## everything the whaling half is doing right now.
func whale_state() -> Dictionary:
	var pods: Array = []
	var whales: Array = []
	if _whale_sea != null:
		for pod in _whale_sea.pods():
			pods.append(String((pod as Dictionary).get("id", "")))
			for w in (pod as Dictionary).get("whales", []):
				var ww: Dictionary = w
				whales.append({
					"id": String(ww.get("id", "")),
					"chapter": String(ww.get("chapter", "")),
					"length": float(ww.get("length", 0.0)),
					"calf": bool(ww.get("calf", false)),
				})
	return {
		"pods": pods,
		"whales": whales,
		"views": _whale_views.size(),
		"fights": _whale_fights.size(),
		"harpoons": _harpoons.size(),
		"cut_ready": whale_cut_ready(),
		"hint": _whale_hint,
		"hint_dist": _whale_hint_dist,
		"hint_id": _whale_hint_id,
	}


# ------------------------------------------------------------------ settings

## Boot the settings panel and the one preference that outlives the session: the camera
## zoom. The panel owns its own buttons and its own two-step RESET gate; this side only
## answers reset_game(), apply_settings() and clear_onboarded().
func _setup_settings() -> void:
	settings_screen = SettingsScreen.new()
	settings_screen.main = self
	add_child(settings_screen)
	settings_screen.close()
	_settings = SettingsScreen.load_settings(settings_screen.settings_path)
	_apply_boot_zoom()


## The stored zoom applies to the camera at boot; afterwards a change scales whatever
## the player has zoomed to, so the +/- buttons keep meaning what they said.
func _apply_boot_zoom() -> void:
	if cam_rig == null:
		return
	cam_rig.dist = clampf(CAM_BASE_DIST * settings_zoom(), cam_rig.zoom_min, cam_rig.zoom_max)


func settings_shake() -> bool:
	return bool(_settings.get("shake", true))


func settings_zoom() -> float:
	return clampf(float(_settings.get("zoom", 1.0)), 0.6, 1.6)


## Every impact in the game goes through here, so SCREEN SHAKE OFF is honoured by the
## guns and by the kraken alike.
func _shake(amount: float) -> void:
	if not settings_shake():
		return
	if cam_rig != null and is_instance_valid(cam_rig):
		cam_rig.add_shake(amount)


## Called by the panel whenever a control is committed.
func apply_settings(d: Dictionary) -> void:
	if d.is_empty():
		return
	var old_zoom: float = settings_zoom()
	_settings = SettingsScreen.normalize(d)
	var new_zoom: float = settings_zoom()
	if absf(new_zoom - old_zoom) < 0.001 or cam_rig == null:
		return
	cam_rig.dist = clampf(cam_rig.dist * (new_zoom / maxf(old_zoom, 0.01)),
		cam_rig.zoom_min, cam_rig.zoom_max)


func _toggle_settings() -> void:
	if settings_screen == null:
		return
	if settings_screen.is_open():
		settings_screen.close()
		return
	settings_screen.open(_settings)


# ------------------------------------------------------------------ title menu
# The entry point (playtest 2, B1). Everything here is reachable from a title row:
# CONTINUE loads, NEW VOYAGE wipes, SETTINGS returns to the menu, QUIT leaves. The sea
# is already built behind the menu, so a CONTINUE does not have to rebuild the world.

## Show the title with the summary the disk supports: `has_save` false publishes
## NEW VOYAGE / SETTINGS / QUIT and no CONTINUE row.
func _show_title(has_save: bool) -> void:
	if title_menu == null:
		return
	var summary: Dictionary = {}
	if has_save:
		summary = TitleMenu.summarize(Game.player, Game.day, _title_port_name())
	title_menu.show(true, summary)


## The port the captain is in, for the one-line save summary (empty at sea).
func _title_port_name() -> String:
	if sim == null or sim.ship.is_empty():
		return ""
	var best: String = ""
	var bd: float = DOCK_RADIUS_M
	for p in ports:
		var d: float = sim.ship.pos.distance_to((p as Dictionary).get("pos", Vector2.ZERO))
		if d < bd:
			bd = d
			best = String((p as Dictionary).get("name", ""))
	return best


func _save_exists() -> bool:
	return FileAccess.file_exists(String(Game.SAVE_PATH))


## One row press. The menu stays up until this hides it, so a picked action that cannot
## run (no save to continue) leaves the menu exactly as it was.
func _on_title_picked(action: String) -> void:
	match action:
		"continue":
			_continue_voyage()
		"new":
			_new_voyage()
		"settings":
			_title_settings()
		"quit":
			get_tree().quit()


## CONTINUE: read the save again (it is the same file the boot read, so this is the
## captain the summary described), re-link the live hull to the restored player, then
## hand the screen to the sea and let the six-card onboarding open for a captain who has
## never seen it.
func _continue_voyage() -> void:
	if not Game.load_game():
		Game.new_game(Game.seed_value)
	Game.player["day"] = Game.day
	_relink_player()
	_dismiss_title()


## The restored player dictionary is a fresh object after `Game.load_game()`: its "ship"
## is the SAVE'S copy, while the running simulation is the live one. Re-link so a later
## save writes the ship that is actually afloat, and the ship's crew is the player's.
func _relink_player() -> void:
	if sim == null or sim.ship.is_empty():
		return
	Game.player["ship"] = sim.ship
	var crew: Variant = Game.player.get("crew", null)
	if crew is Array and not (crew as Array).is_empty():
		sim.ship["crew"] = crew


## NEW VOYAGE: the save goes, a fresh captain on the same seed is built, and NOTHING is
## written back here — the first checkpoint (a day tick, leaving a port, quitting) is
## what creates the save.
func _new_voyage() -> void:
	_wipe_save()
	Game.new_game(Game.seed_value)
	_boot_player()
	# A new captain gets the ten-step mission again even when the save that was loaded
	# had already finished it: clear_onboarded resets the mission, the session latches
	# and re-spawns the step-6 lesson hull.
	if _tut != null:
		clear_onboarded()
	_dismiss_title()


func _title_settings() -> void:
	if settings_screen == null:
		return
	_title_pending_settings = true
	if title_menu != null:
		title_menu.show(false)
	settings_screen.open(_settings)


## The voyage has begun: the title goes away for good and onboarding opens for a save
## that has never seen it (it returns false and does nothing otherwise).
func _dismiss_title() -> void:
	_title_pending_settings = false
	if title_menu != null:
		title_menu.show(false)
	_voyage_started = true
	if hud != null:
		hud.show_onboarding_if_needed()


## One checkpoint write. Called from the day tick, from leaving a port and from a quit.
## The live hull's `node` (a Node3D) and `built` (meshes) are RUNTIME state: JSON would
## stringify them into text (8 KB of "PlayerShip:<Node3D#...>"), so they are lifted out
## for the write and put straight back.
func save_checkpoint(why: String = "") -> void:
	if Game.player.is_empty():
		return
	var node: Variant = null
	var built: Variant = null
	var ship: Dictionary = Game.player.get("ship", {}) if Game.player.get("ship") is Dictionary else {}
	if not ship.is_empty():
		node = ship.get("node", null)
		built = ship.get("built", null)
		ship.erase("node")
		ship.erase("built")
	Game.save_game()
	if not ship.is_empty():
		if node != null:
			ship["node"] = node
		if built != null:
			ship["built"] = built
	if why != "":
		_add_log("Voyage saved — %s" % why, Color(0.75, 0.8, 0.7))


## Window close / quit: a voyage that has actually started is written, so the next boot
## has something to CONTINUE. Nothing is written from the title menu itself.
func save_on_quit() -> void:
	if _voyage_started:
		save_checkpoint()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_on_quit()


## RESET GAME: the save goes, a fresh captain on the same seed is written, and the scene
## is reloaded so the sea, the whale pods and the tutorial all start from nothing again.
func reset_game() -> void:
	_wipe_save()
	_fresh_game()
	if is_inside_tree() and get_tree().current_scene == self:
		get_tree().reload_current_scene()


## Delete the save file. A missing file is already wiped, so that reads as success.
func _wipe_save() -> bool:
	var path: String = String(Game.SAVE_PATH)
	if path == "" or not FileAccess.file_exists(path):
		return true
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(path)) == OK


## A brand-new game on the same seed, written straight back to disk.
func _fresh_game() -> void:
	Game.new_game(Game.seed_value)
	Game.save_game()


## REPLAY TUTORIAL from the settings panel: re-arm the mission and let the card open.
## A replay is a fresh lesson: the session latches (prize, won boarding), the step-6 foe
## flag and the card flash all go back to zero, and a new lesson hull is spawned — the old
## one is long plundered, and without this step 6 retargeted whatever ambient hull was
## nearest (measured: a galleon at 480 m that could kill the player).
func clear_onboarded() -> void:
	Game.player["onboarded"] = false
	var flags: Dictionary = _player_flags()
	flags.erase("onboarded")
	flags.erase("tutorial_done")
	_tut_active = true
	if _tut != null:
		_tut.reset()
	_tut_close_t = -1.0
	_tut_card_step = -1
	_tut_prize = false
	_tut_boarding_won = false
	_tut_break_off = false
	_tut_duel_shots = 0
	_tut_act_step = ""
	_tut_act_throttle = 0.0
	_tut_act_helm = false
	_tut_act_helm_trim = false
	_tut_act_has_target = false
	_tut_ack_i = -1
	_tut_ack_until = -1.0
	_tip = ""
	_tut_foe_spawned = false
	_spawn_tutorial_foe()
	if tutorial_screen != null and tutorial_screen.is_open():
		tutorial_screen.close()


# ------------------------------------------------------------------ tutorial

## The ten-step mission and the card that presents it. Nothing here holds a script of
## its own: every frame the live state is packed into the ctx the module asks for, and
## the module advances itself. Rewards are paid through Tutorial.apply_reward once per
## step; completion is written to player.flags.tutorial_done so it survives the save.
func _setup_tutorial() -> void:
	_tut = Tutorial.new()
	tutorial_screen = TutorialScreen.new()
	add_child(tutorial_screen)
	tutorial_screen.close()
	# a save that already carries the flag keeps it: the mission is not polled, so no
	# reward can be paid twice and the card does not come back over a finished game
	_tut_active = not bool(_player_flags().get("tutorial_done", false))
	if not _tut_active:
		return
	_spawn_tutorial_foe()


func _player_flags() -> Dictionary:
	var f: Variant = Game.player.get("flags", null)
	if f is Dictionary:
		return f
	var fresh: Dictionary = {}
	Game.player["flags"] = fresh
	return fresh


## Step 6 ("close and engage") needs a hull to close on, and a new captain has none: one
## weak merchant waits 320..350 m off at boot. She is a lesson, not a fight — light hull,
## a two-hand crew a boarding party can take, and a hull speed of 0.2 m/s against the
## player's 4.8, so a full-sail run-down closes 350 m in about a minute. Measured with the
## stock fisher (5.4 m/s, faster than the skiff): 343.6 m -> 67 m took 252.8 s of wall
## clock, and the 4-pdr round shot does no sail damage, so shooting her could not help.
func _spawn_tutorial_foe() -> void:
	if _tut_foe_spawned:
		return
	# a replay spawns a fresh lesson: the previous one is sent down instead of sailing
	# beside the new one, so step 6 can never retarget a second lesson hull
	for old in enemies:
		var o: Dictionary = old
		if bool(o.get("tutorial_foe", false)) and not bool(o.get("dead", false)):
			o["dead"] = true
			_release_ship_node(o)
	_tut_foe_spawned = true
	var before: int = enemies.size()
	_spawn_ship("merchant", "fisher", _spawn_point_around(320.0, 350.0))
	for i in range(before, enemies.size()):
		var e: Dictionary = enemies[i]
		e.sim.ship["hull"] = minf(float(e.sim.ship.get("hull", 42.0)), 42.0)
		e.sim.ship["hull_max"] = minf(float(e.sim.ship.get("hull_max", 42.0)), 42.0)
		# _enemy_move reads this per frame as her top speed, and the merchant brain runs
		# her at 0.85..1.0 of it: a limping hull the player can run down.
		e["speed"] = TUT_FOE_SPEED
		# three hands against three is a coin flip; the lesson hull carries two, so the
		# 75% gate still passes on a retry after a repulse.
		e.sim.ship["crew"] = (e.sim.crew_alive() as Array).slice(0, 2)
		e["tutorial_foe"] = true


## One poll per frame, called right after the clock advances and before the duel freezes
## the map: the mission must see the frames the duel eats.
func _tutorial_step(delta: float) -> void:
	if _tut == null or not _tut_active or sim == null or sim.ship.is_empty():
		return
	var ctx: Dictionary = _tutorial_ctx(delta)
	_tut_ctx = ctx
	var res: Dictionary = _tut.poll(ctx)
	# hold the step the player just earned on the card for TUT_ACK_S before the next one
	# opens, so a pass is acknowledged instead of being overwritten on its own frame
	var adv: Array = res.get("advanced", []) as Array
	if not adv.is_empty():
		var ids: Array = _tut.step_ids()
		_tut_ack_i = ids.find(String(adv[adv.size() - 1]))
		_tut_ack_until = world_time + TUT_ACK_S
	for ev in (res.get("rewards", []) as Array):
		if not (ev is Dictionary):
			continue
		var reward: Dictionary = (ev as Dictionary).get("reward", {})
		var applied: Dictionary = Tutorial.apply_reward(Game.player, reward)
		if applied.is_empty():
			continue
		_add_log("Tutorial: %s" % _reward_line(applied), Color(0.92, 0.86, 0.55))
	var done: bool = bool(res.get("done", false))
	if done and not bool(_player_flags().get("tutorial_done", false)):
		var flags: Dictionary = _player_flags()
		flags["tutorial_done"] = true
		flags["tutorial_rewards"] = _tut.reward_total()
		flags["tutorial_day"] = Game.day
		_add_log("Tutorial complete — the sea is yours", Color(0.95, 0.85, 0.5))
	_tut_sync_card()


func _reward_line(applied: Dictionary) -> String:
	var parts: Array = []
	for k in ["gold", "renown", "rations", "water"]:
		if not applied.has(k):
			continue
		var v: Variant = applied[k]
		if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
			continue
		if float(v) == 0.0:
			continue
		parts.append("%+d %s" % [int(round(float(v))), String(k).to_upper()])
	return "  ".join(PackedStringArray(parts))


## The card follows the mission without ever driving it: a new step opens the card, the
## step after that refreshes it, and HIDE stays hidden until the next step.
func _tut_sync_card() -> void:
	if tutorial_screen == null or _tut == null:
		return
	# The entry point owns the screen before the pick: the card may be polled, but it
	# does not open itself over (or behind) the title or the settings panel it opened. A
	# card the player already has up keeps refreshing exactly as before — only the
	# OPENING is held back.
	if not tutorial_screen.is_open() and not _voyage_started:
		return
	# the pass frame keeps the COMPLETED step on screen for TUT_ACK_S; the next step opens
	# after that, so the player always sees the step they earned before the new one
	if _tut_ack_i >= 0:
		if world_time < _tut_ack_until:
			if tutorial_screen.is_open():
				tutorial_screen.refresh(_tut_ack_state(), 1.0)
			return
		_tut_ack_i = -1
	var st: Dictionary = _tut.state()
	if _tut.done():
		if _tut_close_t < 0.0:
			_tut_close_t = world_time + 8.0
		if tutorial_screen.is_open() and world_time >= _tut_close_t:
			tutorial_screen.close()
			return
		if tutorial_screen.is_open():
			tutorial_screen.refresh(st, 1.0)
		else:
			tutorial_screen.open(st, 1.0)
		return
	var step_i: int = int(st.get("step", 1))
	if step_i != _tut_card_step:
		_tut_card_step = step_i
		tutorial_screen.open(st, float(_tut.meter(_tut_ctx)))
	elif tutorial_screen.is_open():
		tutorial_screen.sync(_tut, _tut_ctx)


## The card state for the step the player just earned: what the 0.8 s flash draws.
func _tut_ack_state() -> Dictionary:
	if _tut == null or _tut_ack_i < 0:
		return {}
	var steps: Array = _tut.steps()
	if _tut_ack_i >= steps.size():
		return {}
	var s: Dictionary = steps[_tut_ack_i]
	var rw: Dictionary = {}
	if s.get("reward", null) is Dictionary:
		rw = (s["reward"] as Dictionary).duplicate(true)
	return {
		"step": _tut_ack_i + 1,
		"index": _tut_ack_i,
		"total": _tut.total(),
		"id": String(s.get("id", "")),
		"title": String(s.get("title", "")),
		"text": String(s.get("text", "")),
		"target": String(s.get("target", "")),
		"reward": rw,
		"done": false,
		"ack": true,
		"rewards_claimed": _tut.rewards_claimed(),
		"reward_total": _tut.reward_total(),
	}


## The live state the mission reads. Every key the module documents is here; the ones a
## single instant cannot carry (the hold on a fast point of sail, the chart being opened,
## the crew screen being opened) are latched inside tutorial.gd from this same dict.
##
## The first three lessons are gated on an ACT BY THE PLAYER, latched here and reset
## whenever the step changes (see `_tut_sync_acts`): the ctx `throttle` is the throttle
## the player pushed this step (not the canvas the helm opens on her own), `course_on`
## is a held course the player has trimmed this step (not the AUTO-HELM tap that snaps
## to the current heading), and `point_of_sail` is the live point only while the player
## has handled the helm or the wheel this step. The autopilot therefore cannot complete
## a lesson for the player: with no hand on the controls all three read empty and no
## step advances (pins in tests/test_main_glue.gd).
func _tutorial_ctx(delta: float) -> Dictionary:
	_tut_sync_acts()
	var kn: float = absf(float(sim.ship.speed)) * KN_PER_MS
	var course_on: bool = bool(Game.player.get("course_on", false))
	var helm_err: float = 0.0
	if course_on:
		var want: float = float(Game.player.get("course", sim.ship.heading))
		helm_err = rad_to_deg(absf(angle_difference(float(sim.ship.heading), want)))
	var enemy_id: String = ""
	var enemy_d: float = -1.0
	var enemy = _closest_enemy(1.0e9)
	if enemy != null:
		enemy_id = String(enemy.get("def_id", ""))
		enemy_d = sim.ship.pos.distance_to(enemy.sim.ship.pos)
	var dstate: Dictionary = duel.state() if duel != null else {}
	var dboard: Dictionary = {}
	var raw_board = dstate.get("boarding", {})
	if raw_board is Dictionary:
		dboard = raw_board
	return {
		"dt": clampf(delta, 0.0, 1.0),
		"throttle": clampf(_tut_act_throttle, 0.0, 1.0),
		"speed_kn": kn,
		"course_on": course_on and _tut_act_helm_trim,
		"helm_err_deg": helm_err,
		"point_of_sail": String(Game.player.get("point_of_sail", "")) if _tut_act_helm else "",
		"chart_open": chart != null and chart.is_open(),
		"course_port": _course_port_id(),
		"crew_open": crew_screen != null and crew_screen.is_open(),
		"rations": float(Game.player.get("rations", 0.0)),
		"water": float(Game.player.get("water", 0.0)),
		"crew_living": (sim.crew_alive() as Array).size(),
		"enemy_id": enemy_id,
		"enemy_dist_m": enemy_d,
		# one combat: `engaged` is the side-view action being open, nothing else
		"engaged": duel != null,
		"shots_fired": _shots_fired + _tut_duel_shots,
		"boarding": duel != null and bool(dboard.get("active", false)),
		"boarding_won": _tut_boarding_won,
		"prize_taken": _tut_prize or bool(dstate.get("prize", false)),
		"struck": bool(dstate.get("strikes", false)),
		# The ESCAPE lesson's exact proofs, published so it does not have to guess from
		# the 180..260 m separation: reload_s is main's BREAK OFF gun clock (only ever set
		# by a BREAK OFF) and break_off is the latch _break_off() writes.
		"reload_s": _reload_t,
		"break_off": _tut_break_off,
		# At the harbour, and which one: derived from the same _near_port the DOCK
		# prompt and hud_state() already read (80 m), so the chart/course lesson can
		# close only when the player has actually brought her into a port.
		"at_port": not _near_port.is_empty(),
		"arrived_port": String(_near_port.get("id", "")),
		"cargo_used": Cargo.used(sim.ship.cargo),
	}


## Resets the player-act latches when the mission moves to a new step, and treats a
## course target that has just appeared (a port tapped on the chart, or SET — the
## chart's tap hands the target straight to course.gd) as a helm act. Called from
## _tutorial_ctx, which every poll and every test reads through.
func _tut_sync_acts() -> void:
	var id: String = ""
	if _tut != null:
		id = String(_tut.current().get("id", ""))
	if id != _tut_act_step:
		_tut_act_step = id
		_tut_act_throttle = 0.0
		_tut_act_helm = false
		_tut_act_helm_trim = false
		_tut_act_has_target = false
	var has_target: bool = course != null and course.has_target()
	if has_target:
		var tgt: Vector2 = course.target()
		if not _tut_act_has_target or tgt.distance_to(_tut_act_target) > 0.5:
			_tut_act_helm = true
			_tut_act_helm_trim = true
		_tut_act_target = tgt
	_tut_act_has_target = has_target


## The id of the port a plotted course ends at, "" when the helm has no target.
func _course_port_id() -> String:
	if course == null or not course.has_target():
		return ""
	var tgt: Vector2 = course.target()
	var best: String = ""
	var best_d: float = 240.0
	for p in ports:
		var d: float = tgt.distance_to(p.get("pos", Vector2.INF))
		if d < best_d:
			best_d = d
			best = String(p.get("id", ""))
	return best


## Volleys the player has loosed in this action. Counted from the duel's own counter,
## NOT from its log: a volley that misses every ball writes no "Broadside lands" line,
## so a log-count step only ever credited HITS (the BROADSIDE lesson stayed at 6/7
## through two real FIRE presses at 284 m).
func _duel_volleys(state: Dictionary) -> int:
	var v: Variant = state.get("volleys", {})
	if v is Dictionary:
		return int((v as Dictionary).get("me", 0))
	return 0


## A prize taken this session: plunder, a captured hull, or a duel won at the rail.
func _note_prize() -> void:
	_tut_prize = true


# ------------------------------------------------------------------ spawning

func _spawn_enemies(delta: float) -> void:
	_spawn_t -= delta
	if _spawn_t > 0.0:
		return
	_spawn_t = 5.0
	var alive: int = 0
	for e in enemies:
		if not bool(e.get("dead", false)):
			alive += 1
	var wanted: float = float(Game.player.get("wanted", 0.0))
	var heat: float = _heat_of()
	if wanted >= 60.0 and alive < 7:
		var fleet: Array = _navy_brain.fleet_for(wanted, heat, DB.section("navy_tiers"))
		if fleet.size() > 0:
			var n: int = mini(2, fleet.size())
			for i in n:
				var nid: String = _fleet_id(fleet[i])
				if nid != "":
					_spawn_ship("naval", nid, _spawn_point_around(340.0, 470.0))
			_add_log("Hunter fleet on your trail", Color(0.9, 0.35, 0.3))
			return
	if alive >= 4:
		return
	# rival pirates hunt on their own account: not the navy, not a merchant. They only
	# show up once the player is worth something to them.
	if alive < 4 and _rng.randf() < 0.45:
		var fleet_p: Array = _pirates.fleet_for(float(Game.player.get("renown", 0)), heat, {})
		if not fleet_p.is_empty():
			# fleet_for() answers with ship ids as STRINGS ("sloop"), not dicts: the
			# old `var pick: Dictionary = fleet_p[i]` threw on every one and left an
			# empty dict, so the spawn got the id "{}" — a hull the player could see
			# and never fight ("No fight with that hull").
			var pid: String = _fleet_id(fleet_p[_rng.randi_range(0, fleet_p.size() - 1)])
			if pid == "":
				return
			_spawn_ship("pirate", pid, _spawn_point_around(300.0, 420.0))
			_add_log("A rival sail is closing — %s" % pid.replace("_", " "), Color(0.9, 0.55, 0.35))
			return
	var intents: Array = _director.ambient(_rng.randi(), _region(), wanted, heat, DB.section("navy_tiers"), {"day_frac": fmod(world_time * 60.0, 86400.0) / 86400.0})
	if intents.is_empty():
		return
	var it: Dictionary = intents[0]
	var kind: String = String(it.get("kind", "merchant"))
	var dist: float = float(it.get("distance", 360.0))
	var pos: Vector2 = _spawn_point_around(dist * 0.85, dist * 1.15)
	if kind == "naval":
		var sid_n: String = _fleet_id(it.get("ship_id", ""))
		if sid_n == "":
			sid_n = _naval_def()
		_spawn_ship("naval", sid_n, pos)
	elif kind == "monster" or kind == "siren":
		if _beast_count() >= 1:
			return
		_spawn_beast(kind, pos)
	else:
		var sid: String = _fleet_id(it.get("ship_id", ""))
		if sid == "":
			sid = _merchant_def()
		_spawn_ship("merchant", sid, pos)

func _heat_of() -> float:
	return clampf(float(Game.player.get("wanted", 0.0)) * 1.2, 0.0, 100.0)

func _merchant_def() -> String:
	var pool := ["fisher", "sloop_a", "sloop_b"]
	return String(pool[_rng.randi_range(0, pool.size() - 1)])

func _naval_def() -> String:
	return "naval_cutter" if float(Game.player.get("wanted", 0.0)) < 60.0 else "naval_frigate"

func _spawn_point_around(rmin: float, rmax: float) -> Vector2:
	for i in 12:
		var ang: float = _rng.randf() * TAU
		var r: float = _rng.randf_range(rmin, rmax)
		var p: Vector2 = sim.ship.pos + Vector2(cos(ang), sin(ang)) * r
		if world != null and not world.is_land(p.x, p.y):
			return p
	return sim.ship.pos + Vector2(rmax, 0)

## The ship id a fleet roster entry stands for, resolved against ships.gd. A roster
## can hand a plain id ("sloop_a") or a dict with an "id" key — and the pirate tier
## table ships CLASS names ("sloop", "brig", "frigate"), which are NOT ids in
## ships.gd. Handing one of those to _spawn_ship used to mint a hull with a valid
## skiff DEf but the unknown def_id, and `_open_duel` then refused it for ever:
## "No fight with that hull" at the start of every game. Unknown ids resolve to ""
## and the spawn is skipped instead of creating a hull nobody can fight.
func _fleet_id(v: Variant) -> String:
	if v is String:
		return _resolve_ship_id(String(v))
	if v is Dictionary:
		return _resolve_ship_id(String((v as Dictionary).get("id", "")))
	return ""


## A roster/class name -> a real ships.gd id, or "" when nothing in the data matches.
func _resolve_ship_id(id: String) -> String:
	var s: String = id.strip_edges()
	if s == "":
		return ""
	if not (DB.ship(s) as Dictionary).is_empty():
		return s
	match s:
		"sloop":
			return "sloop_a" if not (DB.ship("sloop_a") as Dictionary).is_empty() else ""
		"brig":
			return "brig_a" if not (DB.ship("brig_a") as Dictionary).is_empty() else ""
		"frigate":
			return "frigate_a" if not (DB.ship("frigate_a") as Dictionary).is_empty() else ""
		"galleon":
			return "galleon_a" if not (DB.ship("galleon_a") as Dictionary).is_empty() else ""
		"line":
			return "line_a" if not (DB.ship("line_a") as Dictionary).is_empty() else ""
		"flagship":
			return "flagship" if not (DB.ship("flagship") as Dictionary).is_empty() else ""
	return ""


func _spawn_ship(kind: String, def_id: String, pos: Vector2) -> void:
	var resolved: String = _resolve_ship_id(def_id)
	if resolved == "":
		# No hull in the data for that id: nothing is spawned. A hull built from the
		# fallback def but carrying an unknown def_id is a contact the player can see
		# and never fight, which is worse than no contact at all.
		push_warning("spawn: unknown ship id '%s' (%s) skipped" % [def_id, kind])
		return
	def_id = resolved
	var def: Dictionary = DB.ship(def_id)
	if def.is_empty():
		return
	var s = ShipSim.new(_rng.randi())
	s.setup(def, _ship_name(), _enemy_crew(mini(int(def.get("crew_max", 4)), 3 + int(def.get("tier", 0)) * 2)))
	if not _guns_for(def).is_empty():
		s.equip_cannons(_guns_for(def))
	s.ship.pos = pos
	s.ship.heading = _rng.randf() * TAU
	var node := Node3D.new()
	var size: Dictionary = def.get("size", {"length": 12.0, "beam": 3.6, "masts": 1})
	var flag_col: String = "#b8322a"
	if kind == "naval":
		flag_col = "#2a4a8a"
	elif kind == "merchant":
		flag_col = "#c8a04a"
	elif kind == "pirate":
		flag_col = "#1a1a1a"
	var built: Dictionary = ShipMesh.build(float(size.get("length", 12.0)), float(size.get("beam", 3.6)), int(size.get("masts", 1)), {
		"class": def_id,
		"cannons": maxi(1, int(def.get("cannon_slots", 1))),
		"flag_colour": flag_col,
	})
	var hull := MeshInstance3D.new()
	hull.mesh = built["hull"]
	hull.material_override = ShipMesh.hull_material(true)
	node.add_child(hull)
	var sails := MeshInstance3D.new()
	sails.name = "Sails"
	sails.mesh = built["sails"]
	sails.material_override = ShipMesh.sail_material()
	node.add_child(sails)
	if built.has("flag") and built["flag"] != null:
		var flag := MeshInstance3D.new()
		flag.name = "Flag"
		flag.mesh = built["flag"]
		flag.material_override = ShipMesh.sail_material()
		node.add_child(flag)
	node.position = Vector3(pos.x, 0.0, pos.y)
	add_child(node)
	enemies.append({
		"node": node, "sim": s, "kind": kind, "def_id": def_id,
		"name": s.ship.name, "speed": float(def.get("speed", 5.0)),
		"turn": float(def.get("turn", 1.1)), "dead": false,
		"draft": float(built.get("draft", 1.5)), "length": float(built.get("length", 12.0)),
		"ai": _make_ai(kind, def), "ai_state": {},
		# hostile engagement state: has the player fired on her, and is she closing in
		"provoked": false, "approach": false,
	})

func _make_ai(kind: String, def: Dictionary):
	if kind == "naval":
		return NavyAI.new(_rng.randi())
	if kind == "pirate":
		# rival captain: chases when he outguns you, sheers off when he does not
		return PirateCaptain.new(_pirates, _pirate_captain(def))
	return MerchantAI.new(def, _rng.randi())


## A rival captain is a small adapter: it turns the pirate brain's order dict into the
## throttle/turn/mode the ship loop already understands.
class PirateCaptain:
	var brain = null
	var captain: Dictionary = {}
	var mem: Dictionary = {}

	func _init(b, cap) -> void:
		brain = b
		captain = cap if cap is Dictionary else {}

	func think(dt: float, ctx: Dictionary) -> Dictionary:
		var c2: Dictionary = ctx.duplicate()
		c2["dt"] = dt
		c2["captain"] = captain
		c2["state"] = mem
		var act: Dictionary = brain.think(c2) if brain != null else {}
		mem = c2.get("state", {}) if c2.get("state", null) is Dictionary else {}
		var move: String = String(act.get("move", "hold"))
		var es: Dictionary = ctx.get("self", {})
		var want: float = float(act.get("desired_heading", float(es.get("heading", 0.0))))
		var turn: float = wrapf(want - float(es.get("heading", 0.0)), -PI, PI)
		return {
			"throttle": clampf(float(act.get("desired_speed", 0.6)), 0.0, 1.0),
			"turn": clampf(turn, -1.0, 1.0),
			"mode": move if move in ["flee", "board"] else "chase",
			"fire": move == "close" or move == "board",
		}


func _pirate_captain(def: Dictionary) -> Dictionary:
	var names := ["Red", "Black", "One-Eyed", "Iron", "Salt", "Candle", "Gallows", "Widow"]
	var n: String = String(names[_rng.randi_range(0, names.size() - 1)])
	var tier: int = int(def.get("tier", 1))
	return {"name": "%s %s" % [n, ["Kane", "Voss", "Moray", "Brigg", "Salt", "Hook"][_rng.randi_range(0, 5)]],
		"tier": clampi(tier, 0, 6), "greed": _rng.randf_range(0.8, 1.2)}

func _enemy_crew(n: int) -> Array:
	var out: Array = []
	var archs := ["deckhand", "gunner", "fighter"]
	for i in clampi(n, 2, 10):
		out.append(_crew_gen.make(_rng, String(archs[i % archs.size()]), {}))
	return out

func _ship_name() -> String:
	var first := ["Salty", "Broken", "Golden", "Black", "Red", "Mad", "Saint", "Crooked"]
	var second := ["Maiden", "Gull", "Promise", "Fortune", "Widow", "Raven", "Cutter", "Dove"]
	return "%s %s" % [String(first[_rng.randi_range(0, first.size() - 1)]), String(second[_rng.randi_range(0, second.size() - 1)])]

# ------------------------------------------------------------------ world, ports

func _sync_ports() -> void:
	if world == null:
		return
	for p in ports:
		var id: String = String(p["id"])
		if port_nodes.has(id):
			continue
		var n := Node3D.new()
		var pos: Vector2 = p["pos"]
		n.position = Vector3(pos.x, 0.0, pos.y)
		add_child(n)
		var lab := Label3D.new()
		lab.text = String(p["name"])
		lab.font_size = 44
		lab.pixel_size = 0.02
		var land: Vector2 = world.nearest_land(pos.x, pos.y, 700.0)
		lab.position = Vector3(land.x - pos.x, 9.0, land.y - pos.y)
		lab.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lab.modulate = Color(0.95, 0.87, 0.62)
		lab.outline_size = 8
		lab.outline_modulate = Color(0.05, 0.05, 0.06, 0.85)
		n.add_child(lab)
		port_nodes[id] = n

func _sync_towns() -> void:
	if world == null:
		return
	town_build_ms = 0.0
	# One town per frame, full stop: a cold build is 56-390 ms, so the old
	# "every port inside 1100 m in one call" put four towns (and ~650 ms) on a
	# single frame. The budget is the second guard: once the builds measured this
	# call have eaten TOWN_BUILD_BUDGET_MS, the rest waits for the next frame.
	var spent: float = 0.0
	var built: int = 0
	for p in ports:
		if built >= 1 or spent >= TOWN_BUILD_BUDGET_MS:
			break
		var id: String = String(p["id"])
		if towns.has(id):
			continue
		if sim.ship.pos.distance_to(p["pos"]) > 1100.0:
			continue
		var t0: int = Time.get_ticks_usec()
		var mesh: ArrayMesh = PortTown.build(world, p)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		add_child(mi)
		towns[id] = mi
		town_builds += 1
		built += 1
		spent += float(Time.get_ticks_usec() - t0) / 1000.0
	town_build_ms = spent

func _dock_logic() -> void:
	_near_port = {}
	_prompt = ""
	var best: Dictionary = {}
	var bd: float = DOCK_RADIUS_M
	for p in ports:
		var d: float = sim.ship.pos.distance_to(p["pos"])
		if d < bd:
			bd = d
			best = p
	if not best.is_empty():
		_near_port = best
		_prompt = "DOCK  ·  %s" % String(best["name"])
	# Leaving a port is a checkpoint: the purse, the day and the berth are all written,
	# so the next boot can CONTINUE where the captain cast off.
	var in_port: bool = not _near_port.is_empty()
	if _was_in_port and not in_port:
		save_checkpoint()
	_was_in_port = in_port


## One line of on-screen guidance for the two states a new captain has no way to read:
## in irons (she will not go and nothing says why) and a chase the AUTO-HELM is fighting
## (the wheel owns the course, so the stick only nudges and the range never closes —
## measured 130 s at 323 m with AUTO on). Drawn by the HUD at 14 px from hud_state()["tip"].
func _update_tip() -> void:
	_tip = ""
	if sim == null or sim.ship.is_empty():
		return
	# A hostile that has just decided to fight outranks the sailing advice: this chip
	# is the HUD warning of the 3 s telegraph, and it carries the outgun sentence when
	# the fight is one the player should run from.
	if _ai_warn != "":
		_tip = _ai_warn
		return
	if String(Game.player.get("point_of_sail", "")) == "in_irons":
		_tip = "IN IRONS  ·  wind dead ahead — fall off the wind"
		return
	if _tut == null or not _tut_active or _tut.done():
		return
	if String(_tut.current().get("id", "")) != "engage":
		return
	if not bool(Game.player.get("course_on", false)):
		return
	var d: float = float(_tut_ctx.get("enemy_dist_m", -1.0))
	if d < 0.0 or d > 120.0:
		_tip = "AUTO-HELM  ·  tap it off to steer at the enemy"

func on_dock_pressed() -> void:
	if _near_port.is_empty():
		return
	if Game.player.has("contract_active"):
		Game.player["contract_visits"] = int(Game.player.get("contract_visits", 0)) + 1
	_open_port_dialog(_near_port)

func _open_port_dialog(p: Dictionary) -> void:
	sim.ship.speed = 0.0
	var svc: Array = p.get("services", [])
	var opts: Array = []
	if svc.has("market"):
		opts.append({"label": "Market", "cb": func(): _market_screen(p)})
	if svc.has("shipyard"):
		opts.append({"label": "Shipyard", "cb": func(): _yard_screen(p)})
	if svc.has("tavern"):
		opts.append({"label": "Tavern", "cb": func(): _tavern_screen(p)})
	if svc.has("governor"):
		opts.append({"label": "Governor", "cb": func(): _gov_screen(p)})
	opts.append({"label": "Charts & shore", "cb": func(): _chart_screen(p)})
	if (Game.player.get("prisoners", []) as Array).size() > 0:
		opts.append({"label": "Prisoners  (%d)" % (Game.player.get("prisoners", []) as Array).size(), "cb": func(): _prisoner_screen(p)})
	opts.append({"label": "Set sail", "cb": func(): hud.set_dialog({})})
	var f: String = String(p.get("faction", "neutral"))
	var pid: String = String(p.get("id", "port"))
	var rep: float = RepMod.rep_of(Game.player, pid)
	var standing: String = "Neutral"
	if RepMod.market_closed(rep):
		standing = "Hated"
	elif rep >= 60.0:
		standing = "Harbour friend"
	elif rep >= 25.0:
		standing = "Welcome"
	elif rep <= -40.0:
		standing = "Watched"
	elif rep < 0.0:
		standing = "Cold"
	var text: String = "The quay stinks of tar, salt and other men's business. %s colours hang over the warehouses, and the harbourmaster counts your guns before your face.\nStanding here: %s (%d)." % [f.capitalize(), standing, int(rep)]
	if RepMod.market_closed(rep):
		text += " The market is shut against you — prices run 25 per cent over the board."
	hud.set_dialog({"title": String(p["name"]), "text": text, "options": opts})

func _market_dialog(p: Dictionary) -> void:
	var goods: Dictionary = DB.section("goods")
	var keys: Array = goods.keys()
	var options: Array = []
	var offers: Array = []
	for i in 4:
		offers.append(String(keys[_rng.randi_range(0, keys.size() - 1)]))
	for gid in offers:
		var g: Dictionary = goods.get(gid, {})
		var price: float = float(g.get("base_price", 10.0)) * _rng.randf_range(0.85, 1.25)
		options.append({"label": "%s  %dg" % [String(g.get("name", gid)), int(price)],
			"cb": func():
				var g2: Dictionary = DB.section("goods").get(gid, {})
				var pr: float = float(g2.get("base_price", 10.0)) * _rng.randf_range(0.85, 1.25)
				if float(Game.player.get("gold", 0.0)) >= pr:
					Game.player["gold"] = float(Game.player.get("gold", 0.0)) - pr
					var cg: Dictionary = sim.ship.cargo
					cg[gid] = int(cg.get(gid, 0)) + 1
					_add_log("Bought 1 %s for %d gold" % [String(g2.get("name", gid)), int(pr)], Color(0.85, 0.85, 0.7))
				else:
					_add_log("Not enough gold", Color(0.85, 0.5, 0.4))})
	options.append({"label": "Back", "cb": func(): _open_port_dialog(p)})
	hud.set_dialog({"title": "Market — " + String(p["name"]),
		"text": "Crates, casks and a rumour of scandal. Prices drift with the wind and the war.",
		"options": options})

func _yard_dialog(p: Dictionary) -> void:
	var ships: Array = DB.section("ships").values()
	var options: Array = []
	for def in ships:
		if int(def.get("tier", 0)) > int(p.get("size", 1)) + 1:
			continue
		var cost: float = float(def.get("cost", 0))
		if cost <= 0.0:
			continue
		options.append({"label": "%s  %dg" % [String(def.get("name", "Ship")), int(cost)],
			"cb": func():
				if float(Game.player.get("gold", 0.0)) >= cost:
					_buy_ship(def)
				else:
					_add_log("Not enough gold for that hull", Color(0.85, 0.5, 0.4))})
		if options.size() >= 4:
			break
	options.append({"label": "Back", "cb": func(): _open_port_dialog(p)})
	hud.set_dialog({"title": "Shipyard — " + String(p["name"]),
		"text": "The yard swings its cranes. A bigger hull means more guns, more berths — and more mouths to feed.",
		"options": options})

func _buy_ship(def: Dictionary) -> void:
	Game.player["gold"] = float(Game.player.get("gold", 0.0)) - float(def.get("cost", 0))
	shipdef = def
	var crew: Array = Game.player.get("crew", [])
	sim.setup(def, String(def.get("name", "New hull")), crew)
	if not _guns_for(def).is_empty():
		sim.equip_cannons(_guns_for(def))
	sim.ship.pos = _near_port.get("pos", sim.ship.pos)
	_spawn_player_visual()
	_add_log("Bought %s" % String(def.get("name", "ship")), Color(0.9, 0.85, 0.5))

func _tavern_dialog(p: Dictionary) -> void:
	var options: Array = []
	var pods: Array = _crew_gen.crew_pool(_rng, "deckhand", 2)
	pods.append_array(_crew_gen.crew_pool(_rng, "gunner", 1))
	for m in pods:
		var m2: Dictionary = m
		options.append({"label": "Hire %s" % String(m2.get("name", "?")).split(" ")[0],
			"cb": func():
				var c: Dictionary = _crew_gen.make(_rng, String(m2.get("archetype", "deckhand")), {})
				var cl: Array = Game.player.get("crew", [])
				cl.append(c)
				Game.player["crew"] = cl
				sim.ship.crew = cl
				_add_log("%s signs on" % String(c.get("name", "A hand")), Color(0.85, 0.85, 0.7))})
	options.append({"label": "Back", "cb": func(): _open_port_dialog(p)})
	hud.set_dialog({"title": "Tavern — " + String(p["name"]),
		"text": "\"Rum's cheap and the talk's cheaper.\" They look for work the Crown would call theft, and they take shares instead of wages.",
		"options": options})

func _gov_dialog(p: Dictionary) -> void:
	var bribe: float = round(float(Game.player.get("wanted", 0.0)) * 22.0 + 50.0)
	var options: Array = [
		{"label": "Bribe %dg" % int(bribe), "cb": func():
			if float(Game.player.get("gold", 0.0)) >= bribe:
				Game.player["gold"] = float(Game.player.get("gold", 0.0)) - bribe
				Game.player["wanted"] = maxf(0.0, float(Game.player.get("wanted", 0.0)) - 35.0)
				_add_log("The Governor looks the other way", Color(0.85, 0.85, 0.7))
			else:
				_add_log("You cannot afford his silence", Color(0.85, 0.5, 0.4))},
		{"label": "Back", "cb": func(): _open_port_dialog(p)},
	]
	hud.set_dialog({"title": "Governor — " + String(p["name"]),
		"text": "A portrait of the Empress, a chart with too many red marks, and a man who prices silence by the barrel.",
		"options": options})

# ------------------------------------------------------------------ days, heat, hud

func _tick_days(delta: float) -> void:
	_day_t += delta * GAME_MINUTES_PER_SEC
	# region events: a roll every ~1.6 game hours while under way, only when nothing else is
	# asking the player a question (a port dialog, a fight, a sinking ship)
	_event_t += delta * GAME_MINUTES_PER_SEC
	if _event_t >= EVENT_ROLL_MINUTES:
		_event_t = 0.0
		_try_region_event()
	if _day_t < 60.0:
		return
	_day_t -= 60.0
	Game.day = Game.day + 1.0 / 24.0
	Game.player["day"] = Game.day
	Game.player["title"] = String(RepMod.title_for(int(Game.player.get("renown", 0))).get("title", "Deckhand"))
	var crew: Array = Game.player.get("crew", [])
	var per_day: float = 0.12 * float(crew.size())
	Game.player["rations"] = maxf(0.0, float(Game.player.get("rations", 0.0)) - per_day)
	Game.player["water"] = maxf(0.0, float(Game.player.get("water", 0.0)) - per_day * 1.3)
	if float(Game.player.get("rations", 0.0)) <= 0.0:
		for c in crew:
			c["morale"] = maxf(0.0, float(c.get("morale", 0.7)) - 0.02)
		if _rng.randf() < 0.25:
			_add_log("Bellies empty — the crew mutters", Color(0.9, 0.55, 0.35))
	var ratio: float = clampf(float(Game.player.get("rations", 0.0)) / maxf(1.0, 0.12 * float(crew.size()) * 3.0), 0.0, 1.0)
	var risk: float = _roster.mutiny_risk(crew, float(Game.player.get("gold", 0.0)), ratio, _recent_loot)
	Game.player["mutiny_risk"] = risk
	if _rng.randf() < risk / 24.0:
		_mutiny(risk)
	_step_expeditions()
	# The day is the checkpoint (playtest 2, B1: progress was never written during play,
	# so a save could never be continued): one write per game day, not per frame.
	save_checkpoint()

func _mutiny(risk: float) -> void:
	var crew: Array = Game.player.get("crew", [])
	if crew.size() <= 1:
		return
	var idx: int = _rng.randi_range(0, crew.size() - 1)
	var leaver: Dictionary = crew[idx]
	var stolen: float = float(Game.player.get("gold", 0.0)) * 0.30
	Game.player["gold"] = maxf(0.0, float(Game.player.get("gold", 0.0)) - stolen)
	crew.remove_at(idx)
	Game.player["crew"] = crew
	sim.ship.crew = crew
	_add_log("Mutiny: %s took %d gold and a boat" % [String(leaver.get("name", "A sailor")), int(stolen)], Color(0.9, 0.4, 0.3))
	if crew_screen != null and crew_screen.is_open():
		crew_screen.refresh(crew, sim.ship, _crew_state())
	hud.set_dialog({"title": "Mutiny",
		"text": "%s had enough. He takes a boat, thirty percent of the purse, and every word about how you sail. Risk was %d percent." % [String(leaver.get("name", "A sailor")), int(risk * 100.0)],
		"options": [{"label": "Let him go", "cb": func(): hud.set_dialog({})}]})

# ------------------------------------------------------------------ region events (round 2)

## Roll a region event and, when one comes up, ask the player what to do. Quietly does
## nothing while a dialog is already open, in a fight, sinking or captured.
func _try_region_event() -> void:
	if _events == null or sim == null or sim.ship.is_empty() or hud == null:
		return
	if _captured or duel != null or sim.is_sinking():
		return
	if not hud.dialog.is_empty():
		return
	var ctx: Dictionary = _event_ctx(_rng.randi())
	var ev: Dictionary = _events.roll(_rng, _region(), ctx)
	if ev.is_empty():
		return
	_show_region_event(ev)

func _show_region_event(ev: Dictionary) -> void:
	var opts: Array = []
	var seed_int: int = _rng.randi()
	for o in ev.get("options", []):
		if not (o is Dictionary):
			continue
		var oid: String = String((o as Dictionary).get("id", ""))
		var cost: String = String((o as Dictionary).get("cost", "None"))
		var label: String = String((o as Dictionary).get("label", oid))
		if cost != "" and cost != "None":
			label += "  — " + cost
		opts.append({"label": label, "cb": func(): _resolve_region_event(ev, oid, seed_int)})
	if opts.is_empty():
		return
	hud.set_dialog({"title": String(ev.get("title", "At sea")),
		"text": String(ev.get("text", "")), "options": opts})

func _event_ctx(seed_int: int) -> Dictionary:
	var crew: Array = Game.player.get("crew", [])
	var morale: float = 0.7
	if not crew.is_empty():
		var m: float = 0.0
		for c in crew:
			m += float(c.get("morale", 0.7))
		morale = m / float(crew.size())
	return {
		"seed": seed_int,
		"crew": crew,
		"gold": float(Game.player.get("gold", 0.0)),
		"rations": float(Game.player.get("rations", 0.0)),
		"hull_frac": float(sim.ship.get("hull", 1.0)) / maxf(1.0, float(sim.ship.get("hull_max", 1.0))),
		"sail_frac": float(sim.ship.get("sail_hp", 1.0)),
		"cargo": sim.ship.get("cargo", {}),
		"morale": morale,
		"renown": int(Game.player.get("renown", 0)),
		"wanted": float(Game.player.get("wanted", 0.0))
	}

func _resolve_region_event(ev: Dictionary, oid: String, seed_int: int) -> void:
	var res: Dictionary = EventResolve.resolve(ev, oid, _event_ctx(seed_int))
	if not bool(res.get("ok", false)):
		_add_log(String(res.get("error", "No order was given")), Color(0.85, 0.5, 0.4))
		hud.set_dialog({})
		return
	_apply_event_deltas(res.get("deltas", {}))
	var text: String = String(res.get("text", ""))
	_add_log(text, Color(0.82, 0.80, 0.70))
	hud.set_dialog({"title": String(ev.get("title", "At sea")), "text": text,
		"options": [{"label": "Carry on", "cb": func(): hud.set_dialog({})}]})

func _apply_event_deltas(d: Dictionary) -> void:
	Game.player["gold"] = maxf(0.0, float(Game.player.get("gold", 0.0)) + float(d.get("gold", 0.0)))
	Game.player["rations"] = maxf(0.0, float(Game.player.get("rations", 0.0)) + float(d.get("rations", 0.0)))
	Game.player["wanted"] = clampf(float(Game.player.get("wanted", 0.0)) + float(d.get("heat", 0.0)), 0.0, 100.0)
	Game.player["renown"] = maxi(0, int(Game.player.get("renown", 0)) + int(round(float(d.get("renown", 0.0)))))
	var hull_d: float = float(d.get("hull", 0.0))
	if hull_d != 0.0:
		sim.ship.hull = clampf(float(sim.ship.hull) + hull_d, 1.0, float(sim.ship.hull_max))
	var crew: Array = Game.player.get("crew", [])
	var lost: int = mini(int(d.get("crew_lost", 0)), maxi(0, crew.size() - 1))
	for i in lost:
		var idx: int = _rng.randi_range(0, crew.size() - 1)
		var gone: Dictionary = crew[idx]
		crew.remove_at(idx)
		_add_log("%s is lost with the weather" % String(gone.get("name", "A hand")), Color(0.85, 0.45, 0.35))
	Game.player["crew"] = crew
	sim.ship.crew = crew
	var mor: float = float(d.get("morale", 0.0))
	if mor != 0.0:
		for c in crew:
			c["morale"] = clampf(float(c.get("morale", 0.7)) + mor, 0.0, 1.0)
	var cl: int = int(d.get("cargo_lost", 0))
	var cargo: Dictionary = sim.ship.get("cargo", {})
	for i in cl:
		var keys: Array = cargo.keys()
		if keys.is_empty():
			break
		var k: String = String(keys[_rng.randi_range(0, keys.size() - 1)])
		cargo[k] = int(cargo[k]) - 1
		if int(cargo[k]) <= 0:
			cargo.erase(k)

func _chart_screen(p: Dictionary) -> void:
	var cost: int = 140
	var maps: Array = Game.player.get("maps", [])
	var options: Array = [{"label": "Buy a chart  %dg" % cost, "cb": func(): _buy_chart(cost)}]
	if not maps.is_empty():
		options.append({"label": "Sell a chart  %dg" % (cost / 2), "cb": func(): _sell_chart(cost / 2)})
	options.append({"label": "Landing party", "cb": func(): _landing_dialog(p)})
	options.append({"label": "Back", "cb": func(): _open_port_dialog(p)})
	var active = Game.player.get("active_map", null)
	var line: String = "Charts of the coast, sold by men who have never been there. A good one costs more than the rum you will drink looking for it."
	if active is Dictionary:
		line = "%s  %s" % [String((active as Dictionary).get("name", "Chart")), _treasure.hint(active)]
	hud.set_dialog({"title": "Charts — " + String(p["name"]), "text": line, "options": options})

func _buy_chart(cost: int) -> void:
	if float(Game.player.get("gold", 0.0)) < float(cost):
		_add_log("Not enough gold for a chart", Color(0.85, 0.5, 0.4))
		return
	Game.player["gold"] = float(Game.player.get("gold", 0.0)) - float(cost)
	var target: Vector2 = _random_land_point(1400.0)
	var m: Dictionary = _treasure.make_map(target, _rng.randi_range(180, 900), Game.day, _rng)
	var maps: Array = Game.player.get("maps", [])
	maps.append(m)
	Game.player["maps"] = maps
	Game.player["active_map"] = m
	_add_log("Bought %s — %s" % [String(m.get("name", "a chart")), _treasure.hint(m)], Color(0.85, 0.85, 0.7))

func _sell_chart(cost: int) -> void:
	var maps: Array = Game.player.get("maps", [])
	if maps.is_empty():
		return
	maps.remove_at(0)
	Game.player["maps"] = maps
	Game.player["gold"] = float(Game.player.get("gold", 0.0)) + float(cost)
	if Game.player.get("active_map") == null or not maps.has(Game.player.get("active_map")):
		Game.player["active_map"] = maps[0] if not maps.is_empty() else null
	_add_log("Sold a chart for %d gold" % cost, Color(0.85, 0.85, 0.7))

func _random_land_point(max_dist: float) -> Vector2:
	for i in 40:
		var ang: float = _rng.randf() * TAU
		var r: float = _rng.randf_range(150.0, max_dist)
		var p: Vector2 = sim.ship.pos + Vector2(cos(ang), sin(ang)) * r
		if world != null and world.is_land(p.x, p.y):
			return p
	if world != null:
		return world.nearest_land(sim.ship.pos.x, sim.ship.pos.y)
	return sim.ship.pos

func _dig_ready() -> bool:
	var m = Game.player.get("active_map", null)
	if not (m is Dictionary):
		return false
	var md: Dictionary = m
	if bool(md.get("dug", false)) or bool(md.get("found", false)):
		return false
	return sim.ship.pos.distance_to(md.get("pos", Vector2.ZERO)) <= 35.0

func _dig() -> void:
	var m = Game.player.get("active_map", null)
	if not (m is Dictionary):
		return
	var md: Dictionary = m
	var tool: float = 1.0
	var crew: Array = Game.player.get("crew", [])
	for mm in crew:
		if mm is Dictionary and String((mm as Dictionary).get("archetype", "")) == "carpenter":
			tool = 1.25
	var r: Dictionary = _treasure.dig_at(md, sim.ship.pos, tool)
	if bool(r.get("ok", false)):
		var gold: int = int(r.get("gold", 0))
		var split: Dictionary = {"to_stash": gold * 0.25, "to_purse": gold * 0.75}
		if fate != null:
			split = fate.stash_share(float(gold), 0.25)
		Game.player["gold"] = float(Game.player.get("gold", 0.0)) + float(split.get("to_purse", 0.0))
		Game.player["stash"] = float(Game.player.get("stash", 0.0)) + float(split.get("to_stash", 0.0))
		Game.player["renown"] = int(Game.player.get("renown", 0)) + 3
		_add_log("Dug up %d gold" % gold, Color(0.95, 0.85, 0.4))
		hud.set_dialog({"title": "The sand gives it up",
			"text": "%d gold in a oilskin sack, exactly where the chart lied about it. %d went into the hidden reserve before anyone else saw." % [gold, int(split.get("to_stash", 0.0))],
			"options": [{"label": "Pocket it", "cb": func(): hud.set_dialog({})}]})
	else:
		_add_log(String(r.get("reason", "Nothing here")), Color(0.8, 0.7, 0.5))

func _landing_dialog(p: Dictionary) -> void:
	var crew: Array = Game.player.get("crew", [])
	var fitr: Dictionary = _exped.fit(crew, sim.ship)
	if not bool(fitr.get("ok", false)):
		_add_log(String(fitr.get("reason", "no party")), Color(0.85, 0.5, 0.4))
		return
	var allowed: int = int(fitr.get("allowed", 2))
	var options: Array = []
	var target: Vector2 = _random_land_point(900.0)
	options.append({"label": "Send 2 hands", "cb": func(): _dispatch_party(p, 2, target)})
	if allowed >= 4:
		options.append({"label": "Send 4 hands", "cb": func(): _dispatch_party(p, 4, target)})
	options.append({"label": "Back", "cb": func(): _chart_screen(p)})
	hud.set_dialog({"title": "Shore party",
		"text": "There is a cove south of here with fresh water and old walls. Two hours out, back before dark — if the jungle does not take its share first.",
		"options": options})

func _dispatch_party(_p: Dictionary, n: int, target: Vector2) -> void:
	var crew: Array = Game.player.get("crew", [])
	var indices: Array = []
	for i in crew.size():
		if indices.size() >= n:
			break
		if float((crew[i] as Dictionary).get("health", 1.0)) > 0.05:
			indices.append(i)
	if indices.size() < 2:
		_add_log("Not enough fit hands for a shore party", Color(0.85, 0.5, 0.4))
		return
	var gear: Array = ["rope", "cutlass"]
	var ex: Dictionary = _exped.dispatch(crew, indices, target, gear, _rng, Game.day)
	var exps: Array = Game.player.get("expeditions", [])
	exps.append(ex)
	Game.player["expeditions"] = exps
	_add_log("Shore party away — %d hands, back within %d hours" % [indices.size(), int(ex.get("eta_hours", 3.0))], Color(0.8, 0.85, 0.75))

func _step_expeditions() -> void:
	var exps: Array = Game.player.get("expeditions", [])
	if exps.is_empty():
		return
	var ctx: Dictionary = {"danger": clampf(float(_region().get("danger", 0.3)), 0.0, 1.0), "has_ammo": true, "traits": []}
	var keep: Array = []
	for ex in exps:
		if not (ex is Dictionary):
			continue
		var e2: Dictionary = _exped.step(ex, 1.0, ctx, _rng)
		if String(e2.get("state", "")) == "home":
			_landing_return(e2)
		else:
			keep.append(e2)
	Game.player["expeditions"] = keep

func _landing_return(exp: Dictionary) -> void:
	var res: Dictionary = exp.get("result", {})
	var gold: int = int(res.get("gold", 0))
	Game.player["gold"] = float(Game.player.get("gold", 0.0)) + float(gold)
	var pris: int = int(res.get("prisoners", 0))
	var crew: Array = Game.player.get("crew", [])
	for i in pris:
		if crew.size() >= int(sim.ship.get("crew_max", 4)):
			break
		var pris_member: Dictionary = _crew_gen.make(_rng, "deckhand", {"loyalty_min": 0.0})
		pris_member["loyalty"] = 0.15
		pris_member["name"] = String(pris_member.get("name", "Prisoner"))
		crew.append(pris_member)
	Game.player["crew"] = crew
	sim.ship.crew = crew
	_add_log("Shore party back: %d gold, %d prisoners" % [gold, pris], Color(0.9, 0.85, 0.55))
	# write the party's wounds and deaths back onto the roster
	var members: Array = exp.get("members", [])
	var dead_now: int = 0
	for mm in members:
		if not (mm is Dictionary):
			continue
		var mid: String = String((mm as Dictionary).get("id", ""))
		var hp: float = float((mm as Dictionary).get("health", 1.0))
		if mid == "":
			continue
		for c in crew:
			if String((c as Dictionary).get("id", "")) == mid:
				(c as Dictionary)["health"] = hp
				if hp <= 0.05:
					(c as Dictionary)["dead"] = true
					dead_now += 1
				break
	if dead_now > 0:
		_add_log("%d hands did not come back" % dead_now, Color(0.9, 0.45, 0.35))
	if crew_screen != null and crew_screen.is_open():
		crew_screen.refresh(crew, sim.ship, _crew_state())
	hud.set_dialog({"title": "The shore party is back",
		"text": _exped.outcome_line(res),
		"options": [{"label": "Count it", "cb": func(): hud.set_dialog({})}]})

func _captain_look() -> Dictionary:
	var crew: Array = Game.player.get("crew", [])
	for m in crew:
		if m is Dictionary and float((m as Dictionary).get("health", 1.0)) > 0.05:
			var look = (m as Dictionary).get("look", {})
			if look is Dictionary:
				return look
	return {}

func _corpse_distance() -> float:
	var c = Game.player.get("corpse", null)
	if c == null or not (c is Dictionary):
		return -1.0
	return sim.ship.pos.distance_to((c as Dictionary).get("pos", Vector2.ZERO))

func _recover_corpse() -> void:
	var c = Game.player.get("corpse", null)
	if c == null or not (c is Dictionary):
		return
	var m: Dictionary = c
	var dist: float = sim.ship.pos.distance_to(m.get("pos", Vector2.ZERO))
	if Game.day >= float(m.get("stale_after", 1e9)):
		Game.player.erase("corpse")
		_add_log("Your old purse is gone — someone else found it", Color(0.7, 0.5, 0.4))
		return
	if dist <= 40.0:
		Game.player["gold"] = float(Game.player.get("gold", 0.0)) + float(m.get("gold", 0.0))
		var cargo = m.get("cargo", {})
		if cargo is Dictionary:
			var cg: Dictionary = sim.ship.cargo
			for k in (cargo as Dictionary).keys():
				cg[k] = int(cg.get(k, 0)) + int(cargo[k])
		Game.player.erase("corpse")
		_add_log("Recovered %d gold from the wreck" % int(m.get("gold", 0.0)), Color(0.9, 0.85, 0.5))

func _heat_tick(delta: float) -> void:
	var w: float = float(Game.player.get("wanted", 0.0))
	if w > 0.0 and _near_port.is_empty():
		Game.player["wanted"] = maxf(0.0, w - 0.006 * delta * 10.0)

func _is_chased() -> bool:
	if _closest_enemy(400.0) != null:
		return true
	return float(Game.player.get("wanted", 0.0)) > 40.0

func _offer_jettison() -> void:
	var cap: int = int(sim.ship.get("cargo_cap", 8))
	hud.set_dialog({"title": "The hold is full",
		"text": "%d of %d crates stowed. Something has to go over the side — or you leave loot behind." % [Cargo.used(sim.ship.cargo), cap],
		"options": [
			{"label": "Throw a quarter overboard", "cb": func(): _jettison(0.25)},
			{"label": "Throw half overboard", "cb": func(): _jettison(0.5)},
			{"label": "Keep it, sail heavy", "cb": func(): hud.set_dialog({})}]})

func _jettison(frac: float) -> void:
	var r: Dictionary = Cargo.jettison(sim.ship.cargo, frac)
	var thrown: int = int(r.get("thrown", 0))
	if thrown <= 0:
		_add_log("Nothing to throw overboard", Color(0.8, 0.8, 0.7))
		return
	var lost_kn: float = float(shipdef.get("speed", 5.0)) * Cargo.FULL_LOAD_PENALTY * Cargo.load_ratio(sim.ship.cargo, int(sim.ship.get("cargo_cap", 8)))
	_add_log("Over the side: %d crates (%s) — %.1f kn lighter" % [thrown, ", ".join(r.get("goods", [])), lost_kn], Color(0.85, 0.8, 0.55))
	_recent_loot = maxf(0.0, _recent_loot - 8.0)
	if hud.dialog.get("title", "") == "The hold is full":
		hud.set_dialog({})

func _toggle_helm() -> void:
	var on: bool = bool(Game.player.get("course_on", false))
	if on:
		Game.player["course_on"] = false
		_add_log("Helm freed — you steer", Color(0.8, 0.8, 0.7))
	else:
		Game.player["course_on"] = true
		Game.player["course"] = float(sim.ship.heading)
		_add_log("Helm lashed — she holds %s" % _course_name(float(sim.ship.heading)), Color(0.8, 0.85, 0.7))

func _course_name(hdg: float) -> String:
	var deg: float = fposmod(rad_to_deg(hdg), 360.0)
	var pts: Array = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]
	return "%s %d°" % [String(pts[int(round(deg / 22.5)) % 16]), int(round(deg))]

func _wind_field() -> Dictionary:
	if wind == null:
		return {"dir": Vector2(1, 0), "speed": 8.0, "gust": 0.0, "deg": 90.0, "name": "No wind"}
	if world_time - _wind_cache_t < 0.25 and not _wind_cache.is_empty():
		return _wind_cache
	_wind_cache_t = world_time
	_wind_cache = wind.field(sim.ship.pos, Game.day * 24.0)
	return _wind_cache

func _region() -> Dictionary:
	if world == null:
		return {"name": "Open Sea", "danger": 0.0, "faction": "neutral"}
	return world.region(sim.ship.pos.x, sim.ship.pos.y)

func _refresh_focus() -> void:
	cam_rig.set_focus(Vector3(sim.ship.pos.x, 0.0, sim.ship.pos.y))
	water.set_focus(sim.ship.pos)
	terrain.update(sim.ship.pos, 3)
	# the sea follows the wind: swell height, whitecaps and drift all read from it
	if wind != null and water.has_method("set_wind"):
		var wf: Dictionary = _wind_field()
		water.set_wind(float(wf.get("speed", 10.0)), wf.get("dir", Vector2(1, 0)))
		water.set_wave_time(world_time * 1.0)
	# the glint has to follow the actual sun, not a shipped constant: read the rig's
	# light and hand the azimuth/elevation to the water so the specular lands where it should
	if water.has_method("set_sun") and _light_rig.has("sun") and is_instance_valid(_light_rig["sun"]):
		var sdir: Vector3 = -(_light_rig["sun"] as Node3D).global_transform.basis.z
		water.set_sun(rad_to_deg(atan2(sdir.x, -sdir.z)), rad_to_deg(asin(clampf(sdir.y, -1.0, 1.0))))

func _add_log(text: String, color: Color = Color(0.9, 0.88, 0.8)) -> void:
	log_lines.push_front(text)
	if log_lines.size() > 4:
		log_lines.resize(4)

func zoom_camera(f: float) -> void:
	cam_rig.zoom_by(f)

func _toggle_crew() -> void:
	if crew_screen == null:
		return
	if crew_screen.is_open():
		crew_screen.close()
		return
	crew_screen.open(Game.player.get("crew", []), sim.ship, _crew_state())

func _crew_state() -> Dictionary:
	sim.ship["rations"] = float(Game.player.get("rations", 0.0))
	sim.ship["water_store"] = float(Game.player.get("water", 0.0))
	return {
		"gold": float(Game.player.get("gold", 0.0)),
		"recent_loot": _recent_loot,
		"day": Game.day,
		"clock": _clock_string(),
		"captain": String(sim.ship.get("name", "Captain")),
	}

func _clock_string() -> String:
	var mins: int = int(fmod(float(Game.player.get("clock_min", 480.0)), 1440.0))
	return "%02d:%02d" % [mins / 60, mins % 60]

func _toggle_chart() -> void:
	if chart == null:
		return
	if chart.is_open():
		chart.hide_chart()
		return
	var list: Array = []
	for e in enemies:
		if bool(e.get("dead", false)):
			continue
		list.append({"pos": e.sim.ship.pos, "naval": String(e.kind) == "naval",
			"def_id": String(e.def_id), "heading": float(e.sim.ship.heading),
			"kind": String(e.kind), "name": String(e.name)})
	chart.refresh(world, sim.ship.pos, float(sim.ship.heading), list)
	chart.show_chart()

func _sync_crew_figures() -> void:
	if crew_root == null or not is_instance_valid(crew_root):
		return
	var want: int = clampi((sim.crew_alive() as Array).size(), 0, 14)
	var have: int = crew_root.get_child_count()
	while have > want:
		var last := crew_root.get_child(have - 1)
		crew_root.remove_child(last)
		last.queue_free()
		have -= 1
	if have < want:
		var built: Dictionary = sim.ship.get("built", {})
		var deck_y: float = float(built.get("deck_y", 0.6))
		var L: float = float(built.get("length", 7.0))
		for i in range(have, want):
			var fig := MeshInstance3D.new()
			fig.mesh = CrewFigure.build(CrewFigure.sample_look(i))["mesh"]
			fig.material_override = crew_mat
			fig.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var t: float = (float(i) + 0.5) / float(want) - 0.5
			fig.position = Vector3(t * L * 0.55, deck_y, 0.22 if i % 2 == 0 else -0.22)
			fig.rotation.y = randf_range(-0.6, 0.6)
			crew_root.add_child(fig)
	crew_root.visible = cam_rig.dist < 110.0

func _update_wrecks(delta: float) -> void:
	var i: int = wrecks.size() - 1
	while i >= 0:
		var w: Dictionary = wrecks[i]
		w["t"] = float(w["t"]) + delta
		w["node"].position += Vector3(w["slope"].x, -1.2, w["slope"].y) * delta
		if float(w["t"]) > float(w["ttl"]):
			w["node"].queue_free()
			wrecks.remove_at(i)
		i -= 1

# ------------------------------------------------------------------ econ screens

func _market_screen(p: Dictionary, fresh_visit: bool = true) -> void:
	if fresh_visit:
		_price.begin_visit()
	var rep: float = RepMod.rep_of(Game.player, String(p.get("id", "port")))
	if RepMod.market_closed(rep):
		hud.set_dialog({"title": "Market — " + String(p["name"]),
			"text": "The factors see your name on the harbour list and the shutters come down. Nobody here will buy from you or sell to you until your standing recovers (it is %d)." % int(round(rep)),
			"options": [{"label": "Back", "cb": func(): _open_port_dialog(p)}]})
		return
	_price.rep_mult = RepMod.price_mult(rep)
	_price.sell_bonus = 1.0
	var goods: Dictionary = DB.section("goods")
	var offers: Array = []
	for gid in goods.keys():
		if _price.stock(p, String(gid)) > 0:
			offers.append([String(gid), _price.price(p, String(gid), true)])
	offers.sort_custom(func(a, b): return float(a[1]) < float(b[1]))
	var options: Array = []
	for i in mini(5, offers.size()):
		var gid: String = offers[i][0]
		var pr: float = float(offers[i][1])
		var gname: String = String(goods.get(gid, {}).get("name", gid))
		options.append({"label": "%s  %dg" % [gname, int(pr)], "cb": func(): _buy_good(p, gid, gname)})
	var cargo: Dictionary = sim.ship.get("cargo", {})
	if cargo.size() > 0:
		options.append({"label": "Sell all cargo", "cb": func(): _sell_cargo(p)})
	options.append({"label": "Back", "cb": func(): _open_port_dialog(p)})
	var standing: String = "Standing here: %+d%s." % [int(round(rep)), ", and they price by it" if rep < -60.0 else (", and they price by it" if rep >= 60.0 else "")]
	hud.set_dialog({"title": "Market — " + String(p["name"]),
		"text": "Crates, casks and a rumour of scandal. Prices move with every ship that ties up, and the harbourmaster takes his cut before the stuff hits the quay. " + standing,
		"options": options})

func _buy_good(p: Dictionary, gid: String, gname: String) -> void:
	Game.player["ship"] = sim.ship
	var r: Dictionary = _price.buy(Game.player, p, gid, 1, false)
	if bool(r.get("ok", false)):
		_add_log("Bought 1 %s for %d gold" % [gname, int(r.get("cost", 0))], Color(0.85, 0.85, 0.7))
		# Rebuild the sheet the player is looking at: a purchase changes the hold, so
		# the "Sell all cargo" row has to be there on the same screen. It used to be
		# reachable only by closing the Market and opening it again.
		_market_screen(p, false)
	else:
		_add_log(String(r.get("error", "No deal")), Color(0.85, 0.5, 0.4))

func _sell_cargo(p: Dictionary) -> void:
	var cargo: Dictionary = sim.ship.get("cargo", {})
	var total: int = 0
	var bonus: float = RepMod.contraband_bonus(int(Game.player.get("renown", 0)))
	for gid in cargo.keys():
		var qty: int = int(cargo[gid])
		if qty <= 0:
			continue
		Game.player["ship"] = sim.ship
		_price.sell_bonus = 1.0 + (bonus if _price.is_contraband(String(gid)) else 0.0)
		var r: Dictionary = _price.sell(Game.player, p, String(gid), qty, false)
		if bool(r.get("ok", false)):
			total += int(r.get("revenue", 0))
	_price.sell_bonus = 1.0
	if total > 0:
		_add_log("Sold the lot for %d gold" % total, Color(0.85, 0.85, 0.7))
		# The hold is empty now: the sell row goes with it (same sheet rebuild as a buy).
		_market_screen(p, false)
	else:
		_add_log("Nobody is buying today", Color(0.85, 0.5, 0.4))

func _yard_screen(p: Dictionary) -> void:
	var ids: Array = _yard_m.available(DB.section("ships"), p, int(Game.player.get("renown", 0)), float(Game.player.get("gold", 0.0)))
	var own: String = String(shipdef.get("id", ""))
	var options: Array = []
	for sid in ids:
		# The yard does not sell the player her own hull back at her: "Coastal Skiff
		# 0g" used to sit at the top of the list, a zero-priced row that replaced the
		# ship she was already standing on.
		if String(sid) == own:
			continue
		var def: Dictionary = DB.ship(String(sid))
		if def.is_empty():
			continue
		var cost: float = _yard_m.price(def, p)
		var sname: String = String(def.get("name", sid))
		options.append({"label": "%s  %dg" % [sname, int(cost)], "cb": func(): _buy_ship_econ(p, String(sid), sname)})
		if options.size() >= 4:
			break
	var rc: float = _yard_m.repair_cost(sim.ship, p)
	if rc > 0.5:
		options.append({"label": "Repair  %dg" % int(rc), "cb": func(): _repair_ship(p, rc)})
	options.append({"label": "Fit-out", "cb": func(): _fitout_screen(p)})
	options.append({"label": "Refits", "cb": func(): _upgrades_screen(p)})
	if options.size() < 2:
		options.append({"label": "Nothing in the yard", "cb": func(): _open_port_dialog(p)})
	options.append({"label": "Back", "cb": func(): _open_port_dialog(p)})
	hud.set_dialog({"title": "Shipyard — " + String(p["name"]),
		"text": "The yard swings its cranes over half-finished ribs of oak. A bigger hull means more guns, more berths — and more mouths to feed.",
		"options": options})


## Refits: the chandlery row of the yard (galley, tryworks, and whatever the data adds).
## The Tryworks is what the whaling loop reads — `Whaling.tryworks_level(sim.ship)` — so
## without this screen the whole yield bonus was unreachable.
func _upgrades_screen(p: Dictionary) -> void:
	Game.player["ship"] = sim.ship
	var defs: Dictionary = DB.section("upgrades")
	var fitted: Array = sim.ship.get("upgrades", [])
	var options: Array = []
	for id in defs.keys():
		var def: Variant = defs[id]
		if not (def is Dictionary):
			continue
		var gid: String = String(id)
		if String((def as Dictionary).get("applies", "ship")) != "ship":
			continue
		if fitted.has(gid):
			continue
		var cost: int = int(_yard_m.upgrade_price(gid))
		var label: String = "%s  %dg" % [String((def as Dictionary).get("name", gid)), cost]
		options.append({"label": label, "cb": func(): _install_upgrade(p, gid)})
		if options.size() >= 4:
			break
	if options.is_empty():
		options.append({"label": "Nothing left to fit", "cb": func(): _yard_screen(p)})
	options.append({"label": "Back", "cb": func(): _yard_screen(p)})
	hud.set_dialog({"title": "Refits — " + String(p["name"]),
		"text": "A chandlery of refits: a tryworks aft renders blubber at sea instead of rotting it in the hold, a galley makes salt pork edible. Each is fitted once, for good.",
		"options": options})


func _install_upgrade(p: Dictionary, id: String) -> void:
	Game.player["ship"] = sim.ship
	var r: Dictionary = _yard_m.install_upgrade(Game.player, id, p)
	if not bool(r.get("ok", false)):
		_add_log(String(r.get("error", "No refit here")), Color(0.9, 0.5, 0.4))
		_upgrades_screen(p)
		return
	var name: String = String((DB.section("upgrades").get(id, {}) as Dictionary).get("name", id))
	_add_log("Fitted: %s (%.0fg)" % [name, float(r.get("cost", 0.0))], Color(0.85, 0.85, 0.7))
	var level: int = Whaling.tryworks_level(sim.ship)
	if level > 0:
		_add_log("Tryworks %d — blubber renders at sea: whale yield +%d%%" % [
			level, int(round((float(Whaling.TRYWORKS_MULT[level]) - 1.0) * 100.0))],
			Color(0.9, 0.82, 0.5))
	_upgrades_screen(p)

func _buy_ship_econ(p: Dictionary, sid: String, sname: String) -> void:
	Game.player["ship"] = sim.ship
	var r: Dictionary = _yard_m.buy(Game.player, p, sid)
	if not bool(r.get("ok", false)):
		_add_log(String(r.get("error", "No deal")), Color(0.85, 0.5, 0.4))
		return
	var ns: Dictionary = r.get("new_ship", {})
	shipdef = DB.ship(sid)
	var crew: Array = Game.player.get("crew", [])
	sim.setup(shipdef, String(ns.get("name", sname)), crew)
	if not _guns_for(shipdef).is_empty():
		sim.equip_cannons(_guns_for(shipdef))
	sim.ship["cargo_cap"] = int(shipdef.get("cargo", 8))
	if ns.get("cargo") is Dictionary:
		sim.ship.cargo = (ns["cargo"] as Dictionary).duplicate(true)
	sim.ship.pos = p["pos"]
	_spawn_player_visual()
	_apply_fitout(false)
	_add_log("Bought %s" % sname, Color(0.9, 0.85, 0.5))

func _repair_ship(p: Dictionary, _quote: float) -> void:
	Game.player["ship"] = sim.ship
	var r: Dictionary = _yard_m.repair(Game.player, p)
	if bool(r.get("ok", false)):
		_add_log("Hull patched for %d gold" % int(r.get("cost", 0)), Color(0.8, 0.85, 0.7))
	else:
		_add_log(String(r.get("error", "No work today")), Color(0.85, 0.5, 0.4))

func _tavern_screen(p: Dictionary) -> void:
	var options: Array = []
	var pool: Array = _tavern_m.crew_for_hire(p, int(Game.player.get("renown", 0)), 3, _rng)
	var cheap: float = RepMod.crew_price_mult(RepMod.rep_of(Game.player, String(p.get("id", "port"))))
	for m in pool:
		if not (m is Dictionary):
			continue
		var member: Dictionary = m
		var cost: float = _tavern_m.hire_cost(member) * cheap
		var first: String = String(member.get("name", "A hand")).split(" ")[0]
		options.append({"label": "Hire %s  %dg" % [first, int(cost)], "cb": func(): _hire_member(member, cost)})
	options.append({"label": "Buy a round of rum", "cb": func(): _grog()})
	options.append({"label": "Contract board", "cb": func(): _contracts_screen(p)})
	options.append({"label": "Back", "cb": func(): _open_port_dialog(p)})
	hud.set_dialog({"title": "Tavern — " + String(p["name"]),
		"text": "\"Rum's cheap and the talk's cheaper.\" They look for work the Crown would call theft, and they take shares instead of wages. A round of rum lifts the mood and sinks the aim.",
		"options": options})

func _hire_member(member: Dictionary, cost: float) -> void:
	if float(Game.player.get("gold", 0.0)) < cost:
		_add_log("Not enough gold for the signing purse", Color(0.85, 0.5, 0.4))
		return
	Game.player["gold"] = float(Game.player.get("gold", 0.0)) - cost
	var cl: Array = Game.player.get("crew", [])
	cl.append(member)
	Game.player["crew"] = cl
	sim.ship.crew = cl
	_add_log("%s signs on" % String(member.get("name", "A hand")), Color(0.85, 0.85, 0.7))

func _grog() -> void:
	var r: Dictionary = _tavern_m.grog_issue(Game.player, sim.ship.crew)
	_add_log("Rum served to %d souls, morale %+d" % [int(r.get("crew_served", 0)), int(float(r.get("morale_after", 0.0)) * 100.0) - 100], Color(0.9, 0.8, 0.5))

func _gov_screen(p: Dictionary) -> void:
	var cost: float = _gov_m.bribe_cost(float(Game.player.get("wanted", 0.0)), int(Game.player.get("renown", 0))) * RepMod.bribe_mult(int(Game.player.get("renown", 0)))
	var options: Array = [
		{"label": "Bribe  %dg" % int(cost), "cb": func(): _bribe(cost)},
		{"label": "Back", "cb": func(): _open_port_dialog(p)},
	]
	hud.set_dialog({"title": "Governor — " + String(p["name"]),
		"text": "A portrait of the Empress, a chart with too many red marks, and a man who prices silence by the barrel.",
		"options": options})

func _bribe(cost: float) -> void:
	var r: Dictionary = _gov_m.bribe(Game.player, float(Game.player.get("wanted", 0.0)), String(_region().get("id", "")))
	if bool(r.get("ok", false)):
		# a Corsair's name is worth a discount: the governor's book charges full price, so
		# hand back the difference between what was on the placard and what he took
		var took: float = float(r.get("cost", cost))
		if took > cost:
			Game.player["gold"] = float(Game.player.get("gold", 0.0)) + (took - cost)
		_add_log("The Governor looks the other way for %d gold" % int(cost), Color(0.85, 0.85, 0.7))
	else:
		_add_log(String(r.get("error", "His price is higher")), Color(0.85, 0.5, 0.4))

# ------------------------------------------------------------------ prisoners, contracts, fit-out

## The enemy crew below decks: as many as the cabins hold, ransomed later on a quay.
func _take_prisoners(e) -> void:
	if e == null:
		return
	var cap: int = _prisoner_cap()
	if cap <= 0:
		return
	var pris: Array = Game.player.get("prisoners", [])
	var crew: Array = e.sim.ship.crew
	var taken: int = 0
	for m in crew:
		if pris.size() >= cap:
			break
		var md: Dictionary = m
		if float(md.get("health", 1.0)) <= 0.05:
			continue
		var p: Dictionary = md.duplicate(true)
		p["prisoner"] = true
		p["ransom"] = _prisoner.ransom_value(p)
		pris.append(p)
		taken += 1
	if taken > 0:
		Game.player["prisoners"] = pris
		if pris.size() >= cap:
			_add_log("%d prisoners taken below — the irons are full" % taken, Color(0.8, 0.78, 0.62))
		else:
			_add_log("%d prisoners taken below" % taken, Color(0.8, 0.78, 0.62))

func _prisoner_cap() -> int:
	var lay = Layout.new(shipdef)
	var alloc: Dictionary = lay.apply(Game.player.get("alloc", lay.default_alloc()))
	var st: Dictionary = lay.stats(alloc)
	return int(st.get("prisoner_cap", 0))

func _prisoner_screen(p: Dictionary) -> void:
	var pris: Array = Game.player.get("prisoners", [])
	var cap: int = _prisoner_cap()
	var options: Array = []
	for m in pris:
		var who: Dictionary = m
		var first: String = String(who.get("name", "A prisoner")).split(" ")[0]
		var r: float = _prisoner.ransom_value(who)
		options.append({"label": "%s  ransom %dg" % [first, int(r)], "cb": func(): _prisoner_detail(p, who)})
	if pris.size() > cap:
		var over: int = pris.size() - cap
		options.append({"label": "Maroon %d over the berths" % over, "cb": func(): _prisoner_maroon_excess(p)})
	options.append({"label": "Back", "cb": func(): _open_port_dialog(p)})
	var text: String = "%d souls in irons, room for %d. A ransom is paid by a factor on the quay; a pressed man signs at 0.15 loyalty; a slave dealer only deals where the black market has a door." % [pris.size(), cap]
	hud.set_dialog({"title": "Prisoners — " + String(p["name"]), "text": text, "options": options})

func _prisoner_detail(p: Dictionary, m: Dictionary) -> void:
	var first: String = String(m.get("name", "A prisoner")).split(" ")[0]
	var ransom: float = _prisoner.ransom_value(m)
	var svc: Array = p.get("services", [])
	var options: Array = [
		{"label": "Ransom  %dg" % int(ransom), "cb": func(): _prisoner_ransom(p, m)},
		{"label": "Press into service", "cb": func(): _prisoner_impress(p, m)},
		{"label": "Maroon (heat +2, +1 renown)", "cb": func(): _prisoner_maroon(p, m)},
		{"label": "Back", "cb": func(): _prisoner_screen(p)},
	]
	if svc.has("black_market"):
		var price: float = _prisoner.slave_price(m, int(Game.player.get("renown", 0)), true)
		options.append({"label": "Sell  %dg" % int(price), "cb": func(): _prisoner_sell(p, m)})
	hud.set_dialog({"title": "In irons — " + first,
		"text": "%s, %s. Skill: gunner %.2f, sailor %.2f. Injury: %s." % [String(m.get("name", "A prisoner")), String(m.get("archetype", "hand")), float(m.get("skills", {}).get("gunner", 0.0)), float(m.get("skills", {}).get("sailor", 0.0)), String(m.get("injury", "none"))],
		"options": options})

func _prisoner_remove(m: Dictionary) -> void:
	var pris: Array = Game.player.get("prisoners", [])
	pris.erase(m)
	Game.player["prisoners"] = pris

func _prisoner_ransom(p: Dictionary, m: Dictionary) -> void:
	var r: Dictionary = _prisoner.apply_ransom(Game.player, m)
	_prisoner_remove(m)
	RepMod.add(Game.player, String(p.get("id", "port")), 3.0)
	_add_log(String(r.get("text", "Ransom paid")), Color(0.85, 0.85, 0.6))
	_prisoner_screen(p)

func _prisoner_impress(p: Dictionary, m: Dictionary) -> void:
	var st: Dictionary = Layout.new(shipdef).stats(Layout.new(shipdef).apply(Game.player.get("alloc", {})))
	var cap: int = int(st.get("crew_max", 4))
	if (sim.crew_alive() as Array).size() >= cap:
		_add_log("No berth left for him — not even a hammock", Color(0.85, 0.6, 0.4))
		_prisoner_screen(p)
		return
	var c: Dictionary = _prisoner.impress(m)
	var crew: Array = Game.player.get("crew", [])
	crew.append(c)
	Game.player["crew"] = crew
	sim.ship.crew = crew
	_prisoner_remove(m)
	_add_log("%s is pressed into service (loyalty 0.15)" % String(m.get("name", "A prisoner")), Color(0.8, 0.8, 0.7))
	_prisoner_screen(p)

func _prisoner_sell(p: Dictionary, m: Dictionary) -> void:
	var price: float = _prisoner.slave_price(m, int(Game.player.get("renown", 0)), true)
	Game.player["gold"] = float(Game.player.get("gold", 0.0)) + price
	var svc: Array = p.get("services", [])
	var fav: String = String(p.get("faction", "neutral"))
	if fav == "crown":
		Game.player["wanted"] = clampf(float(Game.player.get("wanted", 0.0)) + 6.0, 0.0, 100.0)
	_prisoner_remove(m)
	_add_log("%s sold for %d gold at the back door" % [String(m.get("name", "A prisoner")).split(" ")[0], int(price)], Color(0.85, 0.85, 0.6))
	_prisoner_screen(p)

func _prisoner_maroon(p: Dictionary, m: Dictionary) -> void:
	var r: Dictionary = _prisoner.maroon(m)
	Game.player["wanted"] = clampf(float(Game.player.get("wanted", 0.0)) + float(r.get("heat", 2.0)) * 1.5, 0.0, 100.0)
	Game.player["renown"] = int(Game.player.get("renown", 0)) + int(r.get("renown", 1))
	_prisoner_remove(m)
	RepMod.add(Game.player, String(p.get("id", "port")), -2.0)
	_add_log(String(r.get("text", "Marooned")), Color(0.85, 0.7, 0.5))
	_prisoner_screen(p)

func _prisoner_maroon_excess(p: Dictionary) -> void:
	var pris: Array = Game.player.get("prisoners", [])
	var cap: int = _prisoner_cap()
	var n: int = 0
	while pris.size() > cap and n < 12:
		var m: Dictionary = pris[pris.size() - 1]
		var r: Dictionary = _prisoner.maroon(m)
		Game.player["wanted"] = clampf(float(Game.player.get("wanted", 0.0)) + float(r.get("heat", 2.0)) * 1.5, 0.0, 100.0)
		Game.player["renown"] = int(Game.player.get("renown", 0)) + int(r.get("renown", 1))
		pris.remove_at(pris.size() - 1)
		n += 1
	Game.player["prisoners"] = pris
	_add_log("%d marooned to make room in the irons" % n, Color(0.85, 0.7, 0.5))
	_prisoner_screen(p)

# --- contract board

func _contract_ready(c: Dictionary) -> bool:
	var kind: String = String(c.get("kind", "bounty"))
	if kind == "escort":
		return int(Game.player.get("contract_visits", 0)) >= 1
	if kind == "smuggle":
		var gid: String = String(c.get("target", "")).replace("cargo_", "")
		return int(sim.ship.cargo.get(gid, 0)) >= 5
	return int(Game.player.get("contract_progress", 0)) >= 2

func _contracts_screen(p: Dictionary) -> void:
	var active: Dictionary = Game.player.get("contract_active", {})
	var options: Array = []
	var text: String = ""
	if active.is_empty():
		var board_list: Array = _contracts.board(p, int(Game.player.get("renown", 0)))
		for c in board_list:
			var cc: Dictionary = c
			var title: String = String(cc.get("title", "Job"))
			var reward: float = float(cc.get("reward", 0.0))
			options.append({"label": "%s  %dg" % [title, int(reward)], "cb": func(): _contract_take(p, cc)})
		text = "Pins and tape on the wall: %d offers. Take one, do the work, and bring the story back to this bar. One contract at a time." % board_list.size()
	else:
		var at: String = String(active.get("title", "Contract"))
		var ready: bool = _contract_ready(active)
		options.append({"label": "Turn in %s" % at if ready else "Turn in %s (not yet)" % at, "cb": func(): _contract_turn_in(p)})
		options.append({"label": "Abandon it", "cb": func(): _contract_abandon(p)})
		text = "%s  %s" % [String(active.get("desc", "")), "The keeper opens the book — the work is done." if ready else "Not finished yet."]
	options.append({"label": "Back", "cb": func(): _open_port_dialog(p)})
	hud.set_dialog({"title": "Contract board — " + String(p["name"]), "text": text, "options": options})

func _contract_take(p: Dictionary, c: Dictionary) -> void:
	if not _contracts.accept(Game.player, c):
		_add_log("Not yet — that one wants a bigger name, or the last fragment", Color(0.85, 0.6, 0.4))
		_contracts_screen(p)
		return
	var cc: Dictionary = c.duplicate(true)
	Game.player["contract_active"] = cc
	Game.player["contract_title"] = String(cc.get("title", ""))
	Game.player["contract_progress"] = 0
	Game.player["contract_visits"] = 0
	_add_log("Contract taken: %s (%dg on delivery)" % [String(cc.get("title", "Job")), int(cc.get("reward", 0))], Color(0.85, 0.85, 0.6))
	_contracts_screen(p)

func _contract_turn_in(p: Dictionary) -> void:
	var c: Dictionary = Game.player.get("contract_active", {})
	if c.is_empty():
		_contracts_screen(p)
		return
	if not _contract_ready(c):
		_add_log("The job is not done yet", Color(0.85, 0.6, 0.4))
		_contracts_screen(p)
		return
	var r: Dictionary = _contracts.complete(Game.player, c)
	Game.player.erase("contract_active")
	Game.player.erase("contract_title")
	Game.player.erase("contract_progress")
	Game.player.erase("contract_visits")
	_add_log(String(r.get("text", "Paid.")), Color(0.9, 0.85, 0.55))
	hud.set_dialog({"title": "Contract paid",
		"text": String(r.get("text", "")),
		"options": [
			{"label": "Back to the board", "cb": func(): _contracts_screen(p)},
			{"label": "Back to the quay", "cb": func(): _open_port_dialog(p)}]})

func _contract_abandon(p: Dictionary) -> void:
	Game.player.erase("contract_active")
	Game.player.erase("contract_title")
	Game.player.erase("contract_progress")
	Game.player.erase("contract_visits")
	_add_log("The contract is abandoned; the keeper tears the page", Color(0.8, 0.7, 0.6))
	_contracts_screen(p)

func _contract_plunder_step() -> void:
	if Game.player.get("contract_active", {}) != null and Game.player.has("contract_active"):
		Game.player["contract_progress"] = int(Game.player.get("contract_progress", 0)) + 1

# --- fit-out (deck space allocation)

func _fitout_screen(p: Dictionary) -> void:
	var lay = Layout.new(shipdef)
	var alloc: Dictionary = lay.apply(Game.player.get("alloc", lay.default_alloc()))
	Game.player["alloc"] = alloc
	var st: Dictionary = lay.stats(alloc)
	var cats: Array = [["cannon_bays", "Cannon bays"], ["crew_berths", "Berths"], ["cargo_holds", "Holds"], ["cabins", "Cabins"], ["sail_deck", "Sail deck"]]
	var options: Array = []
	for c in cats:
		var key: String = c[0]
		var nm: String = c[1]
		options.append({"label": "+ %s  (%d)" % [nm, int(alloc.get(key, 0))], "cb": func(): _fitout_bump(p, key, 1)})
		options.append({"label": "- %s" % nm, "cb": func(): _fitout_bump(p, key, -1)})
	options.append({"label": "Yard plan (reset)", "cb": func(): _fitout_reset(p)})
	options.append({"label": "Back", "cb": func(): _open_port_dialog(p)})
	var text: String = "Deck space %d of %d used.  %d guns, %d berths, hold %d, %d irons, speed x%.2f, turn x%.2f." % [lay.used(alloc), lay.space_total(), int(st.get("cannon_slots", 0)), int(st.get("crew_max", 0)), int(st.get("cargo", 0)), int(st.get("prisoner_cap", 0)), float(st.get("speed_mult", 1.0)), float(st.get("turn_mult", 1.0))]
	hud.set_dialog({"title": "Fit-out — " + String(p["name"]), "text": text, "options": options})

func _fitout_bump(p: Dictionary, key: String, delta: int) -> void:
	var lay = Layout.new(shipdef)
	var alloc: Dictionary = lay.apply(Game.player.get("alloc", lay.default_alloc()))
	var na: Dictionary = alloc.duplicate(true)
	na[key] = int(na.get(key, 0)) + delta
	if not lay.is_legal(na):
		_add_log("No deck space left for that" if delta > 0 else "Cannot take that away", Color(0.85, 0.6, 0.4))
		_fitout_screen(p)
		return
	Game.player["alloc"] = na
	_apply_fitout(true)
	_fitout_screen(p)

func _fitout_reset(p: Dictionary) -> void:
	var lay = Layout.new(shipdef)
	Game.player["alloc"] = lay.default_alloc()
	_apply_fitout(true)
	_fitout_screen(p)

func _apply_fitout(announce: bool = true) -> Dictionary:
	var lay = Layout.new(shipdef)
	var alloc: Dictionary = lay.apply(Game.player.get("alloc", lay.default_alloc()))
	Game.player["alloc"] = alloc
	var st: Dictionary = lay.stats(alloc)
	sim.ship["crew_max"] = int(st.get("crew_max", 4))
	sim.ship["cargo_cap"] = int(st.get("cargo", 8))
	sim.ship["ration_cap"] = int(st.get("ration_cap", 24))
	Game.player["speed_mult"] = float(st.get("speed_mult", 1.0))
	Game.player["turn_mult"] = float(st.get("turn_mult", 1.0))
	Game.player["morale_bonus"] = float(st.get("morale", 0.0))
	_refit_guns(int(st.get("cannon_slots", shipdef.get("cannon_slots", 1))))
	if announce:
		_add_log("Refitted: %d guns, %d berths, hold %d, speed x%.2f" % [int(st.get("cannon_slots", 0)), int(st.get("crew_max", 0)), int(st.get("cargo", 0)), float(st.get("speed_mult", 1.0))], Color(0.85, 0.85, 0.6))
	return st

func _refit_guns(want: int) -> void:
	var guns: Array = _guns_for(shipdef)
	if guns.is_empty() or want <= 0:
		return
	sim.equip_cannons(guns.slice(0, mini(want, guns.size())))

# ------------------------------------------------------------------ hud state

## Route preview for the HUD: screen-space polyline for the sea view plus blip units
## (metres / 700) for the minimap. Empty when there is no target, so the HUD draws nothing.
func _route_state() -> Dictionary:
	if course == null or sim == null or sim.ship.is_empty() or cam_rig == null:
		return {}
	if not course.has_target():
		return {}
	var pts: Array = course.route_points(sim.ship.pos, 24)
	if pts.size() < 2:
		return {}
	var sp: Array = []
	var rel: Array = []
	for p in pts:
		var w: Vector2 = p
		sp.append(cam_rig.cam.unproject_position(Vector3(w.x, 0.0, w.y)))
		rel.append((w - sim.ship.pos) / 700.0)
	return {"points": sp, "rel": rel}


func _course_target_dist() -> float:
	if course == null or not course.has_target():
		return -1.0
	return sim.ship.pos.distance_to(course.target())


func _course_nudge(delta_deg: float) -> void:
	if course == null:
		return
	course.nudge_course(delta_deg)
	course.clear_target()
	# -1 / +1 / -5 / +5 / SET are the helm the player works: a real act for the
	# mission's helm lessons. AUTO-HELM (and the course the helm holds) is not.
	_tut_act_helm = true
	_tut_act_helm_trim = true
	Game.player["course"] = deg_to_rad(course.course_deg())
	Game.player["course_on"] = true
	course.set_autopilot(true)
	_add_log("Course %s" % _course_name(float(Game.player["course"])), Color(0.8, 0.85, 0.7))


func _course_autopilot(on: bool) -> void:
	Game.player["course_on"] = on
	if course != null:
		course.set_autopilot(on)
		if on:
			course.set_course_deg(rad_to_deg(float(sim.ship.heading)))
		Game.player["course"] = deg_to_rad(course.course_deg())
	_add_log("Autopilot on — she holds %s" % _course_name(float(sim.ship.heading)) if on
		else "Autopilot off — you steer", Color(0.8, 0.85, 0.7))


## SET: plot a course to the active chart, else to the nearest port.
func _course_set() -> void:
	if course == null:
		return
	# A course the player plotted (SET, or a port tapped on the chart) is a helm act;
	# the course the autopilot then holds is not.
	_tut_act_helm = true
	_tut_act_helm_trim = true
	var tgt: Variant = Game.player.get("course_target", null)
	if tgt is Vector2:
		course.set_target(tgt)
	else:
		var am: Dictionary = Game.player.get("active_map", {})
		if am is Dictionary and am.get("pos", null) is Vector2:
			course.set_target(am["pos"])
		else:
			# no chart target: aim at the closest known port, that is what a sailor would do
			var best_p: Dictionary = {}
			var best_d: float = 1e9
			for p in ports:
				var d: float = sim.ship.pos.distance_to(p["pos"])
				if d < best_d:
					best_d = d
					best_p = p
			if not best_p.is_empty():
				course.set_target(best_p["pos"])
			else:
				course.set_course_deg(rad_to_deg(float(sim.ship.heading)))
	course.set_autopilot(true)
	Game.player["course_on"] = true
	Game.player["course"] = deg_to_rad(course.course_deg())
	_add_log("Course set — %s" % _course_name(float(Game.player["course"])), Color(0.8, 0.85, 0.7))


func hud_state() -> Dictionary:
	if sim == null or sim.ship.is_empty():
		return {}
	var s: Dictionary = sim.ship
	var region := _region()
	var blips: Array = []
	for p in ports:
		var rel: Vector2 = (p["pos"] - s.pos) / 700.0
		if absf(rel.x) < 1.0 and absf(rel.y) < 1.0:
			blips.append({"p": rel, "c": Color(0.85, 0.69, 0.29), "r": 3.5})
	for e in enemies:
		if bool(e.get("dead", false)):
			continue
		var rel2: Vector2 = (e.sim.ship.pos - s.pos) / 700.0
		if absf(rel2.x) < 1.0 and absf(rel2.y) < 1.0:
			var col: Color = Color(0.85, 0.3, 0.25) if String(e.kind) == "naval" else Color(0.75, 0.6, 0.3)
			var esize: Dictionary = DB.ship(String(e.def_id)).get("size", {})
			var elen: float = float(esize.get("length", 12.0))
			blips.append({"p": rel2, "c": col, "r": clampf(1.5 + elen * 0.055, 2.0, 6.0),
				"tri": true, "hdg": float(e.sim.ship.heading), "len": elen})
	for b in beasts:
		var relb: Vector2 = (b["pos"] - s.pos) / 700.0
		if absf(relb.x) < 1.0 and absf(relb.y) < 1.0:
			blips.append({"p": relb, "c": Color(0.62, 0.45, 0.85), "r": 4.5})
	# whales on the minimap: a surfaced animal is a pale dot, a cruising one a dim one,
	# so the hint and the blip agree about where she is
	if _whale_sea != null:
		for pod in _whale_sea.pods():
			if not (pod is Dictionary):
				continue
			for w in (pod as Dictionary).get("whales", []):
				if not (w is Dictionary):
					continue
				var ww: Dictionary = w
				var relw: Vector2 = (ww.get("pos", s.pos) - s.pos) / 700.0
				if absf(relw.x) >= 1.0 or absf(relw.y) >= 1.0:
					continue
				var surfaced: bool = String(ww.get("chapter", "")) == "surface"
				blips.append({
					"p": relw,
					"c": Color(0.86, 0.90, 0.93) if surfaced else Color(0.42, 0.52, 0.58),
					"r": 3.2 if surfaced else 2.2,
				})
	Game.player["ship_def"] = String(shipdef.get("id", "skiff"))
	var psize: Dictionary = shipdef.get("size", {})
	blips.append({"p": Vector2.ZERO, "c": Color(0.9, 0.95, 0.9), "r": 3.0, "tri": true,
		"hdg": float(s.heading), "len": float(psize.get("length", 6.5))})
	var secs: float = fmod(world_time * 60.0, 86400.0)
	var clock: String = "%02d:%02d" % [int(secs / 3600.0) % 24, int(fmod(secs, 3600.0) / 60.0)]
	return {
		"gold": Game.player.get("gold", 0.0),
		"renown": Game.player.get("renown", 0),
		"wanted": Game.player.get("wanted", 0.0),
		"crew": (sim.crew_alive() as Array).size(), "crew_max": s.get("crew_max", 0),
		"day": int(Game.day), "clock": clock,
		"hull": s.hull, "hull_max": s.hull_max,
		"sail_hp": s.sail_hp, "water": s.water,
		"leaks": (s.leaks as Array).size(), "pumpers": 1 if hud.fire_flags.get("pump", false) else 0,
		"ship_name": s.name, "ship_class": String(shipdef.get("name", "")),
		"region": region.get("name", "Open Sea"), "danger": region.get("danger", 0.0),
		"blips": blips, "prompt": _prompt,
		# --- one combat: the sea view shows the decision and its consequence ---
		# `action` is the same string the button label is painted from, `enemy_dist_m`
		# the figure the step-6 card speaks, `reload_s` the BREAK OFF gun clock.
		"in_combat": duel != null,
		"action": engage_action(),
		"action_label": engage_label(),
		"action_hint": engage_hint(),
		"engage_prompt": _engage_prompt(),
		"engage_range": ENGAGE_RANGE_M,
		"grapple_range": GRAPPLE_RANGE_M,
		"enemy_dist_m": _enemy_dist_m(),
		"reload_s": _reload_t,
		# --- the hostile half of the one combat (AI-initiated engagement) ---
		# `ai_telegraph` is the 3 s window before she opens the side screen herself,
		# `ai_warning` the chip text (the outgun sentence when she is much stronger),
		# the two cooldown figures are what still stops her coming straight back.
		"ai_telegraph": ai_duel_pending(),
		"ai_telegraph_s": ai_telegraph_s(),
		"ai_warning": _ai_warn,
		"ai_duel_cd": float(ai_cooldowns().get("duel", 0.0)),
		"ai_break_cd": float(ai_cooldowns().get("break", 0.0)),
		"log": log_lines, "speed": s.speed,
		"dig_ready": _dig_ready(),
		"stash": float(Game.player.get("stash", 0.0)),
		"deaths": int(Game.player.get("deaths", 0)),
		"corpse_dist": _corpse_distance(),
		"captain_look": _captain_look(),
		"wind": _wind_cache,
		"point": String(Game.player.get("point_of_sail", "running")),
		"drift": float(Game.player.get("drift", 0.0)),
		"course_on": bool(Game.player.get("course_on", false)),
		"course": _course_name(float(Game.player.get("course", sim.ship.heading))),
		# The helm's own course as a compass angle 0..360, wrapped. course.course_deg()
		# already wraps; this is the same figure for the HUD (hud.gd reads it instead of
		# falling back to the player's own heading).
		"course_deg": fposmod(course.course_deg(), 360.0) if course != null
			else fposmod(rad_to_deg(float(Game.player.get("course", sim.ship.heading))), 360.0),
		"rations": int(Game.player.get("rations", 0.0)),
		"water_store": int(Game.player.get("water", 0.0)),
		"days_food": float(Game.player.get("rations", 0.0)) / maxf(0.01, 0.12 * float(Game.player.get("crew", []).size())),
		"days_water": float(Game.player.get("water", 0.0)) / maxf(0.01, 0.12 * 1.3 * float(Game.player.get("crew", []).size())),
		"mutiny_risk": float(Game.player.get("mutiny_risk", 0.0)),
		"cargo_used": Cargo.used(sim.ship.cargo),
		"cargo_cap": int(sim.ship.get("cargo_cap", 8)),
		"cargo_ratio": Cargo.load_ratio(sim.ship.cargo, int(sim.ship.get("cargo_cap", 8))),
		"kn_lost": float(shipdef.get("speed", 5.0)) * Cargo.FULL_LOAD_PENALTY * Cargo.load_ratio(sim.ship.cargo, int(sim.ship.get("cargo_cap", 8))),
		"chased": _is_chased(),
		"prisoners": (Game.player.get("prisoners", []) as Array).size(),
		"contract": String(Game.player.get("contract_title", "")),
		"title": String(RepMod.title_for(int(Game.player.get("renown", 0))).get("title", "Deckhand")),
		"at_port": not _near_port.is_empty(),
		"port_name": String(_near_port.get("name", "")),
		"route": _route_state(),
		"eta_s": float(_course_step_cache.get("eta_s", -1.0)),
		"vmg": float(_course_step_cache.get("vmg", 0.0)),
		"target_dist": _course_target_dist(),
		"rep_here": RepMod.rep_of(Game.player, String(_near_port.get("id", "port"))) if not _near_port.is_empty() else -999.0,
		"whale_hint": _whale_hint,
		"whale_hint_dist": _whale_hint_dist,
		"whale_hint_id": _whale_hint_id,
		"harpoon_range": HARPOON_RANGE_M,
		"tip": _tip,
		"tutorial_step": int(_tut.index() + 1) if _tut != null else 0,
		"tutorial_done": bool(_tut.done()) if _tut != null else true,
	}
