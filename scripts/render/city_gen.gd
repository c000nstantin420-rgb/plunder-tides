extends RefCounted
## city_gen.gd — seeded harbour-town layout planner.
##
## Pure and deterministic: given the same rng state, port dictionary, shore direction and
## land sampler, `plan()` returns the same town every time. No engine nodes, no autoloads,
## no prints — port_town.gd feeds the result to buildings.gd and merges it.
##
## A plan is:
##   quay      : Array[Vector2]  closed stone-quay polygon (waterline -> inland -> back)
##   quay_line : Array[Vector2]  open waterline polyline (what the quay wall is built on)
##   roads     : Array[Array[Vector2]]  spine road plus one street per block row
##   plots     : Array[Dictionary]  {pos: Vector2, size: Vector2, rot: float, kind: String}
##               kind in house / warehouse / tavern / church / lighthouse / market /
##               guard / wall
##   crane     : Vector2  harbour crane standing on the quay deck (NOT_FOUND for a village)
##   breakwater: Array[Vector2]  rock mole across the harbour mouth ([] for a village)
##
## Rules that the tests pin down: the quay follows the coast (a 60 m coarse sweep, then a
## 6 m refine to the waterline), buildings never sit on water or on the quay, a spine road
## runs from the quay uphill, plot density comes from the port tier (8..90 plots), every
## port gets a lighthouse at the shore end, and naval/haven ports get a walled compound.
## Every port that is not a village also gets harbour furniture: a crane on the quay, a
## warehouse row of at least three and a breakwater off the harbour mouth.

const QUAY_STEP := 6.0          # fine shoreline spacing
const QUAY_GRID := 60.0         # coarse sweep that finds the coastal band
const SHORE_MAX := 720.0        # how far to walk inland looking for land
const QUAY_DEPTH := 9.0         # quay deck width
const MAX_PLOTS := 90
const MIN_PLOTS := 8
const MAX_QUAY_POINTS := 24
const NOT_FOUND := Vector2(INF, INF)

const KINDS := ["house", "warehouse", "tavern", "church", "lighthouse", "market", "guard", "wall"]


# --------------------------------------------------------------------- public API

static func plan(rng: RandomNumberGenerator, port: Dictionary, shore_dir: Vector2,
		land_at: Callable) -> Dictionary:
	var pos: Vector2 = Vector2.ZERO
	var pv = port.get("pos", Vector2.ZERO)
	if pv is Vector2:
		pos = pv
	var inland: Vector2 = shore_dir
	if inland.length() < 0.001:
		inland = Vector2(0.0, -1.0)
	inland = inland.normalized()
	var tier: int = clampi(int(port.get("size", 2)), 1, 5)
	var ptype: String = String(port.get("type", "trading"))
	var budget: int = clampi(_budget(rng, tier), MIN_PLOTS, MAX_PLOTS)

	# --- 1. shoreline anchor: nearest decent land, then inland follows that shore
	var shore: Vector2 = shore_anchor(land_at, pos, inland, SHORE_MAX)
	if not _ok(shore):
		return _empty_plan(pos, inland, tier, ptype, budget)
	var to_shore: Vector2 = shore - pos
	if to_shore.length() > 1.0:
		inland = to_shore.normalized()
	var along: Vector2 = Vector2(-inland.y, inland.x)
	var sea_rot: float = atan2(-inland.x, -inland.y)

	# --- 2. quay: coarse 60 m sweep bounds the coastal band, 6 m refine hugs the water
	var half: float = clampf(24.0 + float(tier) * 15.0, 30.0, 92.0)
	var line: Array[Vector2] = _coast_line(land_at, shore, inland, along, half)
	if line.size() < 2:
		var a: Vector2 = shore - along * 12.0
		var b: Vector2 = shore + along * 12.0
		if _is_land(land_at, a) and _is_land(land_at, b):
			line = [a, b]
	line = _trim_backed(land_at, line, inland)
	var quay_poly: Array[Vector2] = []
	if line.size() >= 2:
		for p in line:
			quay_poly.append(p)
		for i in range(line.size() - 1, -1, -1):
			quay_poly.append(line[i] + inland * QUAY_DEPTH)
	var quay_poly_packed := PackedVector2Array(quay_poly)
	var mid: Vector2 = _centre(line, shore)

	# --- 3. spine road route, laid out before the plots so they can keep clear of it
	var spine_pts: Array[Vector2] = [mid + inland * (QUAY_DEPTH + 1.5)]
	var sdir: Vector2 = inland
	var sp: Vector2 = spine_pts[0]
	for i in (3 + tier):
		sdir = sdir.rotated(rng.randf_range(-0.28, 0.28)).normalized()
		if sdir.dot(inland) < 0.55:
			sdir = (sdir + inland * 1.4).normalized()
		var np: Vector2 = sp + sdir * rng.randf_range(9.0, 16.0)
		if not _is_land(land_at, np):
			break
		spine_pts.append(np)
		sp = np

	# --- 4. plots
	var plots: Array = []
	var local: Array[Vector2] = []      # plot centres in the (along, inland) town frame
	var frame_o: Vector2 = mid
	var max_depth: float = clampf(30.0 + float(tier) * 20.0, 44.0, 132.0)
	var street_roads: Array = []

	# lighthouse at the shore end of the quay, always
	var lh: Vector2 = _shore_end(land_at, line, along, inland)
	if _ok(lh):
		_add(plots, local, frame_o, along, inland,
			{"pos": lh, "size": Vector2(5.6, 5.6), "rot": sea_rot, "kind": "lighthouse"})

	# walled compound for naval ports and pirate havens
	if ptype == "naval" or ptype == "haven":
		_compound(rng, land_at, plots, local, frame_o, along, inland, shore, sea_rot)

	# --- harbour furniture: a crane on the quay deck (no plot needed, it stands on the wall
	# head) and a breakwater off the harbour mouth, both placed before the housing so they
	# always get their ground. Villages stay a beat-up anchorage with no gear at all.
	var crane_p: Vector2 = NOT_FOUND
	var breakwater: Array[Vector2] = []
	if ptype != "village" and line.size() >= 2:
		crane_p = _crane_spot(land_at, line, inland)
		breakwater = _breakwater_for(land_at, line, inland, along, tier)

	# market square and tavern right on the quay, church up the spine
	var mkt: Vector2 = _free_spot(land_at, quay_poly_packed, plots, local, frame_o, along, inland,
		mid + inland * (QUAY_DEPTH + 4.0), Vector2(11.0, 9.0), sea_rot, spine_pts)
	if _ok(mkt):
		_add(plots, local, frame_o, along, inland,
			{"pos": mkt, "size": Vector2(11.0, 9.0), "rot": sea_rot, "kind": "market"})
	var tv: Vector2 = _free_spot(land_at, quay_poly_packed, plots, local, frame_o, along, inland,
		mid + along * rng.randf_range(9.0, 16.0) + inland * (QUAY_DEPTH + 4.5),
		Vector2(8.0, 8.0), sea_rot, spine_pts)
	if _ok(tv):
		_add(plots, local, frame_o, along, inland,
			{"pos": tv, "size": Vector2(8.0, 8.0), "rot": sea_rot, "kind": "tavern"})
	if tier >= 2 and spine_pts.size() >= 3:
		var cp: Vector2 = spine_pts[mini(2, spine_pts.size() - 1)] + along * 7.0
		var ch: Vector2 = _free_spot(land_at, quay_poly_packed, plots, local, frame_o, along, inland,
			cp, Vector2(10.0, 15.0), sea_rot, spine_pts)
		if _ok(ch):
			_add(plots, local, frame_o, along, inland,
				{"pos": ch, "size": Vector2(10.0, 15.0), "rot": sea_rot, "kind": "church"})

	# --- warehouse row: three big sheds fronting the quay. Placed after the civic plots so
	# a market square or a church never loses its ground to a warehouse.
	if ptype != "village" and line.size() >= 2:
		var row_w: Vector2 = Vector2(11.0, 8.0)
		for k in 3:
			if plots.size() >= budget:
				break
			var want: Vector2 = mid - along * 13.0 + along * (13.0 * float(k)) \
				+ inland * (QUAY_DEPTH + 6.5)
			var got: Vector2 = _free_spot(land_at, quay_poly_packed, plots, local, frame_o,
				along, inland, want, row_w, sea_rot, spine_pts)
			if _ok(got):
				_add(plots, local, frame_o, along, inland,
					{"pos": got, "size": row_w, "rot": sea_rot, "kind": "warehouse"})

	# block rows: one coast-parallel street per row, plots fronting it
	var row_gap: float = 12.5
	var rows: int = 0
	var row_depth: float = QUAY_DEPTH + 4.0
	while plots.size() < budget and rows < 11 and row_depth < max_depth and line.size() >= 2:
		var street: Array[Vector2] = []
		var i: int = 0
		while i < line.size():
			if plots.size() >= budget:
				break
			var base: Vector2 = line[i] + inland * row_depth
			var on_land: bool = _is_land(land_at, base)
			if on_land:
				street.append(base)
				var lot_w: float = rng.randf_range(5.8, 8.6)
				var lot_d: float = rng.randf_range(6.2, 8.8)
				if rng.randf() < 0.32:
					lot_w *= 1.45
					lot_d *= 1.25
				var jitter: Vector2 = along * rng.randf_range(-0.8, 0.8)
				var p: Vector2 = base + jitter
				var size := Vector2(lot_w, lot_d)
				var plot_rot: float = sea_rot + rng.randf_range(-0.05, 0.05)
				if _clear(land_at, quay_poly_packed, plots, local, frame_o, along, inland,
						p, size, 1.6, plot_rot, spine_pts):
					var kind: String = _kind_for(rng, tier, rows, ptype)
					_add(plots, local, frame_o, along, inland,
						{"pos": p, "size": size, "rot": plot_rot, "kind": kind})
			i += 2
		for run in _split_at_walls(street, plots, local, frame_o, along, inland):
			street_roads.append(run)
		row_depth += row_gap
		rows += 1

	# deterministic fill pass if the coast thinned the town out; the lots shrink as the
	# attempts run out so a cramped shore packs in small cottages instead of giving up
	var guard: int = 0
	while plots.size() < budget and guard < 700:
		guard += 1
		var p: Vector2 = mid + along * rng.randf_range(-half * 1.25, half * 1.25) \
			+ inland * rng.randf_range(QUAY_DEPTH + 5.0, max_depth)
		var shrink: float = clampf(float(guard) / 500.0, 0.0, 1.0)
		var size: Vector2 = Vector2(lerpf(7.4, 4.2, shrink), lerpf(7.6, 4.4, shrink))
		var frot: float = sea_rot + rng.randf_range(-0.12, 0.12)
		if _clear(land_at, quay_poly_packed, plots, local, frame_o, along, inland, p, size, 1.2, frot, spine_pts):
			_add(plots, local, frame_o, along, inland,
				{"pos": p, "size": size, "rot": frot, "kind": _kind_for(rng, tier, 3, ptype)})

	# exhaustive crawl: every shore point at every depth band, smallest lots first. This is
	# what turns a narrow spit into a town instead of a row of three sheds.
	if plots.size() < budget and line.size() >= 2:
		var crawl: int = 0
		var span_cells: int = 12
		var cell: int = 0
		while plots.size() < budget and crawl < line.size() * span_cells:
			crawl += 1
			var idx: int = crawl % line.size()
			var depth_v: float = QUAY_DEPTH + 3.5 + float(crawl / line.size()) * 4.5
			if depth_v > max_depth:
				continue
			var p2: Vector2 = line[idx] + inland * depth_v + along * rng.randf_range(-1.2, 1.2)
			var t2: float = clampf(float(cell) / float(line.size() * span_cells), 0.0, 1.0)
			var size2: Vector2 = Vector2(lerpf(5.6, 4.0, t2), lerpf(6.0, 4.2, t2))
			if _clear(land_at, quay_poly_packed, plots, local, frame_o, along, inland,
					p2, size2, 0.8, sea_rot, spine_pts):
				_add(plots, local, frame_o, along, inland,
					{"pos": p2, "size": size2, "rot": sea_rot,
					"kind": _kind_for(rng, tier, 2, ptype)})
			cell += 1

	# last resort: a huddle of small huts spiralling out from the quay head, so no port
	# is ever a single shed even on a cramped spit of land
	var huddle: int = 0
	while plots.size() < MIN_PLOTS and huddle < 400:
		var ang: float = float(huddle) * 2.39996
		var rad: float = 9.0 + sqrt(float(huddle)) * 5.0
		var p: Vector2 = mid + (along * cos(ang) + inland * sin(ang)) * rad
		var size: Vector2 = Vector2(4.4, 4.8)
		if _clear(land_at, quay_poly_packed, plots, local, frame_o, along, inland,
				p, size, 0.7, sea_rot, spine_pts):
			_add(plots, local, frame_o, along, inland,
				{"pos": p, "size": size, "rot": sea_rot, "kind": "house"})
		huddle += 1

	# a non-village port always shows a warehouse row: on a cramped spit where three clear
	# lots could not be found, the nearest houses are re-roofed as warehouses instead of
	# leaving the waterfront bare
	if ptype != "village":
		var have: int = 0
		for p in plots:
			if String(p["kind"]) == "warehouse":
				have += 1
		for p in plots:
			if have >= 3:
				break
			if String(p["kind"]) == "house":
				p["kind"] = "warehouse"
				have += 1

	# --- roads: the spine first (it starts at the quay head), then the block streets,
	# each cut where it would run through a walled compound
	var roads: Array = []
	var spine_runs: Array = _split_at_walls(spine_pts, plots, local, frame_o, along, inland)
	for run in spine_runs:
		roads.append(run)
	# The block rows run parallel to the quay. Without the two fixes below every one of
	# them ends in open grass and none of them touches another: the screenshot read
	# "every street ends abruptly in the middle of the terrain". So: trim each run back
	# to the last house it passes, then stitch neighbouring rows with a cross street.
	var row_runs: Array = []
	for sr in street_roads:
		var t: Array = _trim_to_plots(sr, plots, 7.0)
		if t.size() >= 2:
			row_runs.append(t)
			roads.append(t)
	for i in range(0, row_runs.size() - 1):
		var link: Array = _link_runs(row_runs[i], row_runs[i + 1], 26.0)
		if link.size() >= 2:
			roads.append(link)
	if spine_runs.size() > 0 and row_runs.size() > 0:
		var head: Array = _link_runs(spine_runs[0], row_runs[0], 34.0)
		if head.size() >= 2:
			roads.append(head)

	var wh_count: int = 0
	for p in plots:
		if String(p["kind"]) == "warehouse":
			wh_count += 1

	return {
		"quay": quay_poly,
		"quay_line": line,
		"quay_depth": QUAY_DEPTH,
		"roads": roads,
		"plots": plots,
		"anchor": shore,
		"mid": mid,
		"inland": inland,
		"along": along,
		"sea_rot": sea_rot,
		"crane": crane_p,
		"breakwater": breakwater,
		"warehouses": wh_count,
		"tier": tier,
		"type": ptype,
		"budget": budget,
		"count": plots.size(),
		"span": half,
		"max_depth": max_depth,
	}


# ------------------------------------------------------------------------ internals

static func _empty_plan(pos: Vector2, inland: Vector2, tier: int,
		ptype: String, budget: int) -> Dictionary:
	return {
		"quay": [], "quay_line": [], "quay_depth": QUAY_DEPTH, "roads": [], "plots": [],
		"anchor": pos, "mid": pos, "inland": inland, "along": Vector2(-inland.y, inland.x),
		"sea_rot": atan2(-inland.x, -inland.y), "crane": NOT_FOUND, "breakwater": [],
		"warehouses": 0, "tier": tier, "type": ptype,
		"budget": budget, "count": 0, "span": 0.0, "max_depth": 0.0,
	}


static func _budget(rng: RandomNumberGenerator, tier: int) -> int:
	match tier:
		1:
			return rng.randi_range(9, 20)
		2:
			return rng.randi_range(22, 44)
		3:
			return rng.randi_range(46, 66)
		4:
			return rng.randi_range(60, 84)
		_:
			return rng.randi_range(70, 90)


static func _land(land_at: Callable, p: Vector2) -> float:
	if not land_at.is_valid():
		return 1.0
	var v = land_at.call(p)
	if v is bool:
		return 1.0 if v else 0.0
	if v is Vector2:
		return v.y
	if v is Vector3:
		return v.y
	return float(v)


static func _is_land(land_at: Callable, p: Vector2) -> bool:
	return _land(land_at, p) > 0.15


static func _ok(p: Vector2) -> bool:
	return not is_inf(p.x)


static func _march(land_at: Callable, from: Vector2, dir: Vector2, max_dist: float,
		step: float) -> Vector2:
	var n: int = int(ceil(max_dist / step))
	var d: Vector2 = dir.normalized()
	for i in n + 1:
		var p: Vector2 = from + d * (step * float(i))
		if _is_land(land_at, p):
			return p
	return NOT_FOUND


## Pick the town's shore. The nearest land is the right default, but a 20 m rock is not a
## town site, so a handful of directions are probed and scored by how much land surrounds
## them. Distance still counts, so a town never wanders off from its anchorage.
static func shore_anchor(land_at: Callable, pos: Vector2, shore_dir: Vector2,
		max_r: float) -> Vector2:
	var dirs: Array = []
	var first: Vector2 = shore_dir
	if first.length() < 0.001:
		first = Vector2(0.0, -1.0)
	dirs.append(first.normalized())
	for k in 9:
		var a: float = TAU * float(k) / 9.0 + 0.35
		dirs.append(Vector2(cos(a), sin(a)))
	var best: Vector2 = NOT_FOUND
	var best_score: float = -INF
	for d in dirs:
		var p: Vector2 = _march_fine(land_at, pos, d, max_r, 12.0, 3.0)
		if not _ok(p):
			continue
		var mass: float = _land_mass(land_at, p)
		var score: float = mass * 100.0 - p.distance_to(pos) * 0.10
		if score > best_score:
			best_score = score
			best = p
	return best


## Fraction of land in a small neighbourhood, 0 (a rock) .. 1 (open country).
static func _land_mass(land_at: Callable, p: Vector2) -> float:
	var hits: int = 1 if _is_land(land_at, p) else 0
	var total: int = 1
	for r in [20.0, 52.0]:
		for k in 8:
			var a: float = TAU * float(k) / 8.0
			total += 1
			if _is_land(land_at, p + Vector2(cos(a), sin(a)) * float(r)):
				hits += 1
	return float(hits) / float(total)


## March to the first land sample, coarse then refined to ~1 m inside the bracket.
static func _march_fine(land_at: Callable, from: Vector2, dir: Vector2, max_dist: float,
		coarse: float, fine: float) -> Vector2:
	var d: Vector2 = dir.normalized()
	var step: float = maxf(coarse, fine)
	var n: int = int(ceil(max_dist / step))
	for i in n + 1:
		var p: Vector2 = from + d * (step * float(i))
		if not _is_land(land_at, p):
			continue
		var a: Vector2 = p - d * step
		var sub: int = int(ceil(step / maxf(fine, 0.25)))
		for k in sub:
			var q: Vector2 = a + d * (fine * float(k))
			if _is_land(land_at, q):
				return q
		return p
	return NOT_FOUND


## Walk the coast: a 60 m sweep first finds where land starts along the shore, then the
## span is refined at 6 m. Each fine sample marches from the previous waterline (the
## coast changes slowly), falling back to a full seaward-to-landward march, so one bad
## sample cannot shift the whole quay.
static func _coast_line(land_at: Callable, shore: Vector2, inland: Vector2, along: Vector2,
		half: float) -> Array[Vector2]:
	# 60 m coarse sweep — the coastal band
	var coarse: Array = []
	var o: float = -half - QUAY_GRID
	while o <= half + QUAY_GRID + 0.01:
		var w: Vector2 = _march_fine(land_at, shore + along * o - inland * 85.0, inland,
			160.0, 6.0, 2.0)
		if _ok(w):
			coarse.append([o, w])
		o += QUAY_GRID
	var out: Array[Vector2] = []
	if coarse.is_empty():
		return out
	var of: float = float(coarse[0][0])
	var hint: Vector2 = coarse[0][1]
	# 6 m fine sweep, chained from the previous waterline
	while of <= half + QUAY_GRID + 0.01:
		var expect: Vector2 = shore + along * of
		var p: Vector2 = NOT_FOUND
		var h2: Vector2 = _march(land_at, hint + along * QUAY_STEP - inland * 12.0, inland, 46.0, 2.0)
		if _ok(h2) and absf((h2 - expect).dot(along)) <= QUAY_STEP * 2.0 \
				and not _is_land(land_at, h2 - inland * 8.0):
			p = h2
		if not _ok(p):
			p = _march_fine(land_at, expect - inland * 85.0, inland, 160.0, 5.0, 1.0)
			if _ok(p) and _is_land(land_at, p - inland * 8.0):
				p = NOT_FOUND
		if _ok(p):
			out.append(p)
			hint = p
		of += QUAY_STEP
	# split into contiguous runs; a single missed sample must not cut the quay in two,
	# so a gap of up to two steps is bridged by a straight segment
	var runs: Array = []
	var run: Array[Vector2] = []
	var last: Vector2 = NOT_FOUND
	for p in out:
		if _ok(last) and p.distance_to(last) > QUAY_STEP * 2.5:
			if run.size() >= 2:
				runs.append(run)
			run = []
		run.append(p)
		last = p
	if run.size() >= 2:
		runs.append(run)
	# prefer the long run whose middle sits nearest the anchorage, so the town is centred
	# on the port instead of sliding off down the coast
	var best: Array[Vector2] = []
	var best_score: float = INF
	for r in runs:
		var rm: Vector2 = _centre(r, shore)
		var score: float = rm.distance_to(shore) + maxf(0.0, 14.0 - float(r.size())) * 6.0
		if score < best_score:
			best_score = score
			best = r
	if best.size() > MAX_QUAY_POINTS:
		var start_i: int = maxi(0, (best.size() - MAX_QUAY_POINTS) / 2)
		best = best.slice(start_i, start_i + MAX_QUAY_POINTS)
	return best


static func _centre(line: Array, fallback: Vector2) -> Vector2:
	if line.is_empty():
		return fallback
	var s := Vector2.ZERO
	for p in line:
		s += p
	return s / float(line.size())


## A quay deck with water behind it is a causeway, not a harbour. Trim the waterline to the
## longest run whose points carry land behind the deck (QUAY_DEPTH + 4 m inland), so the
## stone wall always stands against a shore instead of bridging a bay or a thin islet.
## Falls back to the untrimmed line when no run is backed — a village on a sand spit still
## gets its quay rather than nothing.
static func _trim_backed(land_at: Callable, line: Array, inland: Vector2) -> Array[Vector2]:
	var best: Array[Vector2] = []
	if line.size() < 2:
		return line
	var runs: Array = []
	var run: Array[Vector2] = []
	for p in line:
		if _is_land(land_at, p + inland * (QUAY_DEPTH + 4.0)):
			run.append(p)
		else:
			if run.size() >= 2:
				runs.append(run)
			run = []
	if run.size() >= 2:
		runs.append(run)
	for r in runs:
		if r.size() > best.size():
			best = r
	if best.is_empty():
		return line
	return best


## Lighthouse site: at the shore end of the quay, just behind the quay head so the tower
## stands with the town instead of alone on the beach.
static func _shore_end(land_at: Callable, line: Array, along: Vector2,
		inland: Vector2) -> Vector2:
	if line.is_empty():
		return NOT_FOUND
	var end_p: Vector2 = line[line.size() - 1]
	var off: float = QUAY_DEPTH + 3.0
	for cand in [end_p + along * 4.0 + inland * off, end_p - along * 3.0 + inland * off,
			end_p + inland * (off + 3.0)]:
		if _is_land(land_at, cand):
			return cand
	var w: Vector2 = _march(land_at, end_p + along * 6.0, inland, 60.0, 3.0)
	if _ok(w):
		return w
	return NOT_FOUND


static func _local(p: Vector2, frame_o: Vector2, along: Vector2, inland: Vector2) -> Vector2:
	var d: Vector2 = p - frame_o
	return Vector2(d.dot(along), d.dot(inland))


static func _add(plots: Array, local: Array[Vector2], frame_o: Vector2, along: Vector2,
		inland: Vector2, plot: Dictionary) -> void:
	plots.append(plot)
	local.append(_local(plot["pos"], frame_o, along, inland))


## Rect test in the town frame: every plot shares sea_rot, so an axis-aligned test in the
## (along, inland) frame is an accurate footprint test.
static func _overlaps(local: Array[Vector2], plots: Array, lp: Vector2, size: Vector2,
		gap: float) -> bool:
	for i in plots.size():
		var other: Vector2 = Vector2(plots[i]["size"]) * 0.5 + size * 0.5 + Vector2(gap, gap)
		if absf(lp.x - local[i].x) < other.x and absf(lp.y - local[i].y) < other.y:
			return true
	return false


static func _corners(p: Vector2, size: Vector2, rot: float) -> Array[Vector2]:
	var ax := Vector2(cos(rot), -sin(rot))
	var az := Vector2(sin(rot), cos(rot))
	var hx: float = size.x * 0.5
	var hz: float = size.y * 0.5
	return [p + ax * hx + az * hz, p + ax * hx - az * hz,
		p - ax * hx + az * hz, p - ax * hx - az * hz]


static func _clear(land_at: Callable, quay_poly: PackedVector2Array, plots: Array,
		local: Array[Vector2], frame_o: Vector2, along: Vector2, inland: Vector2,
		p: Vector2, size: Vector2, gap: float, rot: float = 0.0,
		spine: Array = []) -> bool:
	# cheapest rejection first: the overlap test needs no terrain sample at all, and in a
	# dense town it kills most candidates before they cost a height() call
	if _overlaps(local, plots, _local(p, frame_o, along, inland), size, gap):
		return false
	if not spine.is_empty() and _near_spine(p, spine) < size.length() * 0.5 + 3.2:
		return false
	if not _is_land(land_at, p):
		return false
	var corners: Array[Vector2] = _corners(p, size, rot)
	if quay_poly.size() >= 3:
		if Geometry2D.is_point_in_polygon(p, quay_poly):
			return false
		for c in corners:
			if Geometry2D.is_point_in_polygon(c, quay_poly):
				return false
	for c in corners:
		if not _is_land(land_at, c):
			return false
	return true


static func _free_spot(land_at: Callable, quay_poly: PackedVector2Array, plots: Array,
		local: Array[Vector2], frame_o: Vector2, along: Vector2, inland: Vector2,
		want: Vector2, size: Vector2, rot: float, spine: Array = []) -> Vector2:
	if _clear(land_at, quay_poly, plots, local, frame_o, along, inland, want, size, 1.4, rot, spine):
		return want
	for r in range(1, 6):
		for d in [along, -along]:
			var p: Vector2 = want + d * (4.0 * float(r))
			if _clear(land_at, quay_poly, plots, local, frame_o, along, inland, p, size, 1.4, rot, spine):
				return p
	for r in range(1, 5):
		var p2: Vector2 = want + inland * (4.0 * float(r))
		if _clear(land_at, quay_poly, plots, local, frame_o, along, inland, p2, size, 1.4, rot, spine):
			return p2
	return NOT_FOUND


## Walled compound for crown naval yards and pirate havens: four curtain walls with a gate
## gap on the seaward side, two guard posts and a barracks inside.
static func _compound(rng: RandomNumberGenerator, land_at: Callable, plots: Array,
		local: Array[Vector2], frame_o: Vector2, along: Vector2, inland: Vector2,
		shore: Vector2, sea_rot: float) -> void:
	var cw: float = 30.0
	var cd: float = 24.0
	var centre: Vector2 = shore + inland * (QUAY_DEPTH + 40.0) \
		+ along * rng.randf_range(-12.0, 12.0)
	var corners: Array[Vector2] = _corners(centre, Vector2(cw, cd), sea_rot)
	for c in corners:
		if not _is_land(land_at, c):
			return
	# sea-facing wall with a gate in the middle
	var seg: float = cw * 0.5 - 3.2
	for side in [-1.0, 1.0]:
		var p: Vector2 = centre - inland * (cd * 0.5) + along * (side * (cw * 0.25 + 1.6))
		_add(plots, local, frame_o, along, inland,
			{"pos": p, "size": Vector2(seg, 1.6), "rot": sea_rot, "kind": "wall"})
	# back wall and flanks
	_add(plots, local, frame_o, along, inland,
		{"pos": centre + inland * (cd * 0.5), "size": Vector2(cw, 1.6), "rot": sea_rot, "kind": "wall"})
	for side2 in [-1.0, 1.0]:
		_add(plots, local, frame_o, along, inland,
			{"pos": centre + along * (side2 * cw * 0.5), "size": Vector2(cd, 1.6),
			"rot": sea_rot + PI * 0.5, "kind": "wall"})
	# gate posts, a barracks and a guard house inside
	_add(plots, local, frame_o, along, inland,
		{"pos": centre - inland * (cd * 0.5) + along * (cw * 0.5 - 1.4),
		"size": Vector2(4.0, 4.0), "rot": sea_rot, "kind": "guard"})
	_add(plots, local, frame_o, along, inland,
		{"pos": centre - inland * (cd * 0.5) - along * (cw * 0.5 - 1.4),
		"size": Vector2(4.0, 4.0), "rot": sea_rot, "kind": "guard"})
	_add(plots, local, frame_o, along, inland,
		{"pos": centre + inland * 3.0, "size": Vector2(9.0, 6.0), "rot": sea_rot,
		"kind": "guard"})
	_add(plots, local, frame_o, along, inland,
		{"pos": centre - inland * 6.5 + along * 6.5, "size": Vector2(7.0, 6.0),
		"rot": sea_rot, "kind": "house"})
	_add(plots, local, frame_o, along, inland,
		{"pos": centre - inland * 6.5 - along * 6.5, "size": Vector2(7.0, 6.0),
		"rot": sea_rot, "kind": "house"})


## Harbour crane site: on the quay deck, near one end of the wall so the jib reaches a
## ship's hatch without standing in the middle of the jetty. It stands on the deck itself,
## so it never fights a housing plot for ground.
static func _crane_spot(land_at: Callable, line: Array, inland: Vector2) -> Vector2:
	if line.size() < 3:
		return NOT_FOUND
	var i: int = mini(1, line.size() - 1)
	var base: Vector2 = Vector2(line[i]) + inland * (QUAY_DEPTH * 0.55)
	if _is_land(land_at, base):
		return base
	return NOT_FOUND


## Rock mole across the harbour mouth. It starts a few metres off one end of the quay and
## curves along the mouth; a station is only kept while it is in open water, so the mole
## never climbs the beach. Both ends are tried and the longer run wins.
static func _breakwater(land_at: Callable, line: Array, inland: Vector2,
		along: Vector2) -> Array[Vector2]:
	return _breakwater_for(land_at, line, inland, along, 2)


## Rock mole across the harbour mouth. Its length follows the port tier (18..44 m) instead
## of a fixed 68 m wall that dwarfed a tier-1 anchorage, it is sampled every 3 m and it
## stops with 4 m of clearance from any land — so it can never bridge to a neighbouring
## islet. The curve is quadratic: out to sea first, then along the coast, the way a mole
## hooks round a roadstead.
static func _breakwater_for(land_at: Callable, line: Array, inland: Vector2,
		along: Vector2, tier: int) -> Array[Vector2]:
	var best: Array[Vector2] = []
	if line.size() < 2:
		return best
	var reach: float = clampf(16.0 + float(tier) * 6.0, 18.0, 44.0)
	var sea: Vector2 = -inland
	var step: float = 3.0
	var n: int = int(ceil(reach / step)) + 1
	for end_i in [line.size() - 1, 0]:
		var head: Vector2 = line[end_i]
		var run: Array[Vector2] = []
		for k in n:
			var t: float = float(k) / float(maxi(n - 1, 1))
			# the first station already stands 6 m off the quay head: a mole that starts on the
			# beach reads as a stone jetty, and its own foot would fail the land clearance
			var p: Vector2 = head + sea * (6.0 + reach * (0.05 + 0.50 * t)) + along * (reach * 0.75 * t * t)
			if _near_land(land_at, p, 3.0):
				break
			run.append(p)
		if run.size() > best.size():
			best = run
	if best.size() < 4:
		return []
	return best


## True when any of five samples (the point plus four at `r`) is land. A mole that ends a
## metre off a beach reads as a bridge; this keeps the masonry in open water.
static func _near_land(land_at: Callable, p: Vector2, r: float) -> bool:
	if _is_land(land_at, p):
		return true
	for d in [Vector2(r, 0.0), Vector2(-r, 0.0), Vector2(0.0, r), Vector2(0.0, -r)]:
		if _is_land(land_at, p + d):
			return true
	return false


## Shortest distance from p to a polyline, used to keep a street corridor clear.
static func _near_spine(p: Vector2, spine: Array) -> float:
	var best: float = INF
	for i in maxi(0, spine.size() - 1):
		var a: Vector2 = spine[i]
		var b: Vector2 = spine[i + 1]
		var ab: Vector2 = b - a
		var t: float = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
	return best


## True when a point falls inside a wall plot's footprint (plus a margin), so a street can
## be cut there instead of running through the garrison wall.
static func _in_wall_zone(plots: Array, local: Array[Vector2], p: Vector2,
		frame_o: Vector2, along: Vector2, inland: Vector2) -> bool:
	var lp: Vector2 = _local(p, frame_o, along, inland)
	for i in plots.size():
		if String(plots[i]["kind"]) != "wall":
			continue
		var hs: Vector2 = Vector2(plots[i]["size"]) * 0.5 + Vector2(0.8, 0.8)
		if absf(lp.x - local[i].x) < hs.x and absf(lp.y - local[i].y) < hs.y:
			return true
	return false


## Cut the ends off a street run until it starts and ends within `margin` of a plot, so a
## lane stops at a doorstep instead of in a field. `run` stays untouched.
static func _trim_to_plots(run: Array, plots: Array, margin: float) -> Array:
	if run.size() < 2 or plots.is_empty():
		return run
	var first: int = -1
	var last: int = -1
	for i in run.size():
		var p: Vector2 = run[i]
		var hit: bool = false
		for pl in plots:
			if p.distance_to(pl["pos"]) <= margin + float(pl["size"].x) * 0.5:
				hit = true
				break
		if hit:
			if first < 0:
				first = i
			last = i
	if first < 0 or last - first < 1:
		return run
	return run.slice(first, last + 1)


## Shortest run between two parallel street rows, or [] when they are too far apart for a
## believable cross street. Ties break towards the quay end, so the connector sits at a
## predictable place instead of jumping around with the seed.
static func _link_runs(a: Array, b: Array, max_d: float) -> Array:
	var best: Array = []
	var best_d: float = max_d
	for i in a.size():
		var p: Vector2 = a[i]
		for j in b.size():
			var q: Vector2 = b[j]
			var d: float = p.distance_to(q)
			if d < best_d:
				best_d = d
				best = [p, q]
	return best


## Split a polyline into runs that stay outside the walls; each run with 2+ points is a
## street of its own.
static func _split_at_walls(points: Array[Vector2], plots: Array, local: Array[Vector2],
		frame_o: Vector2, along: Vector2, inland: Vector2) -> Array:
	var out: Array = []
	var run: Array[Vector2] = []
	for p in points:
		if _in_wall_zone(plots, local, p, frame_o, along, inland):
			if run.size() >= 2:
				out.append(run)
			run = []
			continue
		run.append(p)
	if run.size() >= 2:
		out.append(run)
	return out


static func _kind_for(rng: RandomNumberGenerator, tier: int, row: int, ptype: String) -> String:
	# wharves get busier the bigger the port: warehouses crowd the first two rows
	var wh: float = 0.5 + float(tier) * 0.06
	if row == 0 and rng.randf() < wh:
		return "warehouse"
	var t: float = rng.randf()
	if ptype == "naval" and t < 0.07:
		return "guard"
	if ptype == "haven" and t < 0.06:
		return "tavern"
	if t < 0.07 and row <= 1:
		return "tavern"
	if t < 0.16 + float(tier) * 0.03 and row <= 2:
		return "warehouse"
	return "house"