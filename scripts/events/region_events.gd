extends RefCounted
## Region events with decisions (contract round 2).
## roll(rng, region, ship) returns {} about 60 percent of the time, otherwise
## {"id", "title", "text", "kind", "options": [{id, label, cost, risk}], "applies": {danger, heat}}.
## "applies" holds deltas: danger raises the region danger, heat raises player wanted.
## Gating: storms need danger >= 0.4, plague needs cargo or low rations, mutiny needs
## low morale, navy_tip needs high wanted (read from ship.wanted, region.wanted or
## ship.heat, whichever the caller merges into the context). Everything is deterministic
## for a given rng.

const EVENT_CHANCE := 0.40
const STORM_DANGER := 0.4
const LOW_RATIONS := 8.0
const LOW_MORALE := 0.4
const WANTED_HIGH := 25.0

const EVENTS := {
	"storm_squall": {
		"title": "Squall Off {region}",
		"kind": "storm",
		"text": "Black water stacks to the north-east and the glass is falling. {ship} has an hour before the squall arrives, and not a moment more.",
		"options": [
			{"id": "reef_sails", "label": "Reef every sail and ride it out", "cost": "None", "risk": 0.22},
			{"id": "run_before", "label": "Run before the wind for the lee shore", "cost": "2 crew", "risk": 0.48},
			{"id": "bail_pray", "label": "Keep the canvas full and bail with the boatswain", "cost": "30 rations", "risk": 0.62}
		],
		"applies": {"danger": 0.12, "heat": 0.0}
	},
	"storm_maelstrom": {
		"title": "The Maelstrom's Rim",
		"kind": "storm",
		"text": "The current off {region} turns against the wind and the sea boils in a slow circle. A maelstrom is forming, and it is hungry.",
		"options": [
			{"id": "fight_current", "label": "Fight the current with every sail", "cost": "None", "risk": 0.60},
			{"id": "ride_rim", "label": "Ride the rim and let it pass beneath you", "cost": "1 sail", "risk": 0.40},
			{"id": "cut_anchors", "label": "Cut the anchors and drift clear", "cost": "anchors", "risk": 0.28}
		],
		"applies": {"danger": 0.18, "heat": 0.0}
	},
	"smuggler_contact": {
		"title": "Lamp Signals in the Dark",
		"kind": "smuggler",
		"text": "A rowing boat runs in under the lee of {region} with a lantern that blinks three times. Smugglers, and they know your name.",
		"options": [
			{"id": "buy_crates", "label": "Buy the crates and ask no questions", "cost": "60 gold", "risk": 0.18},
			{"id": "take_cut", "label": "Take the cut and say nothing", "cost": "None", "risk": 0.42},
			{"id": "hand_navy", "label": "Hand them to the navy and take the reward", "cost": "None", "risk": 0.12}
		],
		"applies": {"danger": 0.0, "heat": 6.0}
	},
	"smuggler_run": {
		"title": "An Excise Cutter on the Flank",
		"kind": "smuggler",
		"text": "An excise cutter has the wind on {ship} and a boarding party standing by. The hold is full of things the king would like to tax.",
		"options": [
			{"id": "run_off", "label": "Run the cutter off with a broadside", "cost": "powder", "risk": 0.50},
			{"id": "dump_cargo", "label": "Dump the contraband and outrun her", "cost": "cargo", "risk": 0.22},
			{"id": "pay_toll", "label": "Pay the officer and keep the cargo", "cost": "120 gold", "risk": 0.08}
		],
		"applies": {"danger": 0.0, "heat": 9.0}
	},
	"plague_ship": {
		"title": "A Ship With No Colours",
		"kind": "plague",
		"text": "A derelict drifts through {region} with her boats gone and her deck silent. Whatever took her crew is still aboard, and it is patient.",
		"options": [
			{"id": "board_strip", "label": "Board and strip her before she blows", "cost": "3 crew", "risk": 0.70},
			{"id": "burn_away", "label": "Burn her from a safe distance", "cost": "powder", "risk": 0.22},
			{"id": "mark_sail", "label": "Mark the water and sail on", "cost": "None", "risk": 0.0}
		],
		"applies": {"danger": 0.10, "heat": 2.0}
	},
	"wreck_flotsam": {
		"title": "Flotsam After a Blow",
		"kind": "wreck",
		"text": "A shattered hold washes past {ship}: barrels, chests and one very good chair. Someone died for all of it an hour ago.",
		"options": [
			{"id": "take_crates", "label": "Take what floats and leave the dead", "cost": "None", "risk": 0.30},
			{"id": "dive_box", "label": "Dive for the strongbox in the wreck", "cost": "air in your lungs", "risk": 0.62},
			{"id": "leave_gulls", "label": "Leave it to the gulls", "cost": "None", "risk": 0.0}
		],
		"applies": {"danger": 0.0, "heat": 1.0}
	},
	"wreck_hulk": {
		"title": "A Hulk on the Shoal",
		"kind": "wreck",
		"text": "A merchantman lies on the shoal off {region} with her back broken and her guns still mounted. She will not sail again, but her iron will.",
		"options": [
			{"id": "haul_off", "label": "Haul her off with the boats", "cost": "2 crew", "risk": 0.50},
			{"id": "strip_guns", "label": "Strip her guns and her rigging", "cost": "1 day", "risk": 0.35},
			{"id": "set_alight", "label": "Set her alight so the navy cannot have her", "cost": "pitch", "risk": 0.10}
		],
		"applies": {"danger": 0.0, "heat": 0.0}
	},
	"mutiny_whisper": {
		"title": "Whispers at the Watering Station",
		"kind": "mutiny",
		"text": "The crew of {ship} is quiet in the way that comes before a rope. Three men have been talking at the water casks, and one of them is scared.",
		"options": [
			{"id": "hang_ringleader", "label": "Hang the ringleader from the boom", "cost": "one man", "risk": 0.35},
			{"id": "share_plunder", "label": "Share the plunder ahead of the deal", "cost": "gold", "risk": 0.12},
			{"id": "let_tot", "label": "Let the tot flow and forget the whole thing", "cost": "rum", "risk": 0.25}
		],
		"applies": {"danger": 0.05, "heat": 4.0}
	},
	"navy_tip_cutter": {
		"title": "A Tip From the Customs House",
		"kind": "navy_tip",
		"text": "A navy cutter answers your signal off {region} and an officer comes aboard with a list of your named crimes. He is flexible about the price.",
		"options": [
			{"id": "pay_officer", "label": "Pay the officer and be elsewhere by dawn", "cost": "100 gold", "risk": 0.10},
			{"id": "scuttle_papers", "label": "Scuttle the papers and the witness", "cost": "one man", "risk": 0.35},
			{"id": "run_reef", "label": "Run for the reef and trust the lead line", "cost": "None", "risk": 0.58}
		],
		"applies": {"danger": 0.0, "heat": 10.0}
	},
	"navy_tip_prize": {
		"title": "A Prize Worth the Risk",
		"kind": "navy_tip",
		"text": "A merchantman lies becalmed off {region}, loaded and unaware. The navy has offered a reward for her captain's head, and the captain has a good tailor.",
		"options": [
			{"id": "take_prize", "label": "Take the prize before the wind returns", "cost": "None", "risk": 0.45},
			{"id": "warn_merchant", "label": "Warn the merchant and take his thanks", "cost": "None", "risk": 0.20},
			{"id": "sail_quiet", "label": "Sail quiet and leave the fat goose be", "cost": "None", "risk": 0.0}
		],
		"applies": {"danger": 0.05, "heat": 3.0}
	},
	"merchant_fleet_rich": {
		"title": "A Fleet With Two Escorts",
		"kind": "merchant_fleet",
		"text": "A rich convoy crawls across {region} under two escorts. The rear ship is heavy, the escorts are lazy, and the pay is good.",
		"options": [
			{"id": "strike_rear", "label": "Strike at the rear and take the fat ship", "cost": "None", "risk": 0.45},
			{"id": "shadow", "label": "Shadow the fleet and pick the stragglers", "cost": "1 day", "risk": 0.30},
			{"id": "lone_flyboat", "label": "Take the lone flyboat trailing behind", "cost": "None", "risk": 0.22}
		],
		"applies": {"danger": 0.0, "heat": 5.0}
	},
	"merchant_fleet_convoy": {
		"title": "The Convoy That Will Not Break",
		"kind": "merchant_fleet",
		"text": "The convoy off {region} sails in a tight square with a frigate at each corner. The escort commander has read his book and trusts it.",
		"options": [
			{"id": "break_escort", "label": "Break an escort before the fleet closes", "cost": "powder", "risk": 0.60},
			{"id": "board_slowest", "label": "Board the slowest ship in the square", "cost": "3 crew", "risk": 0.40},
			{"id": "hold_wait", "label": "Hold off and wait for a straggler", "cost": "1 day", "risk": 0.12}
		],
		"applies": {"danger": 0.0, "heat": 2.0}
	}
}

func roll(rng: RandomNumberGenerator, region: Dictionary, ship: Dictionary) -> Dictionary:
	if rng == null:
		return {}
	var danger: float = clampf(float(region.get("danger", 0.0)), 0.0, 1.0)
	if rng.randf() >= EVENT_CHANCE:
		return {}
	var wanted: float = float(ship.get("wanted", region.get("wanted", ship.get("heat", 0.0))))
	var morale: float = float(ship.get("morale", 0.7))
	var rations: float = float(ship.get("rations", 10.0))
	var cargo_slots: int = _cargo_slots(ship)
	var allowed: Array = []
	var keys: Array = EVENTS.keys()
	keys.sort()
	for key in keys:
		if _allowed(String(key), danger, cargo_slots, rations, morale, wanted):
			allowed.append(String(key))
	if allowed.is_empty():
		return {}
	var pick: String = allowed[rng.randi_range(0, allowed.size() - 1)]
	var ev: Dictionary = EVENTS[pick]
	var region_name: String = String(region.get("name", "these waters"))
	var ship_name: String = String(ship.get("name", "the ship"))
	var text: String = String(ev["text"]).replace("{region}", region_name).replace("{ship}", ship_name)
	var options: Array = []
	for opt in ev["options"]:
		options.append({
			"id": String(opt["id"]),
			"label": String(opt["label"]),
			"cost": String(opt["cost"]),
			"risk": float(opt["risk"])
		})
	var applies: Dictionary = ev["applies"]
	return {
		"id": pick,
		"title": String(ev["title"]),
		"text": text,
		"kind": String(ev["kind"]),
		"options": options,
		"applies": {"danger": float(applies["danger"]), "heat": float(applies["heat"])}
	}

func _cargo_slots(ship: Dictionary) -> int:
	var cargo = ship.get("cargo", {})
	if typeof(cargo) == TYPE_DICTIONARY or typeof(cargo) == TYPE_ARRAY:
		return cargo.size()
	if typeof(cargo) == TYPE_INT or typeof(cargo) == TYPE_FLOAT:
		return int(cargo)
	return 0

func _allowed(id: String, danger: float, cargo_slots: int, rations: float, morale: float, wanted: float) -> bool:
	match id:
		"storm_squall", "storm_maelstrom":
			return danger >= STORM_DANGER
		"plague_ship":
			return cargo_slots > 0 or rations < LOW_RATIONS
		"mutiny_whisper":
			return morale < LOW_MORALE
		"navy_tip_cutter", "navy_tip_prize":
			return wanted >= WANTED_HIGH
		_:
			return true

func event_count() -> int:
	return EVENTS.size()