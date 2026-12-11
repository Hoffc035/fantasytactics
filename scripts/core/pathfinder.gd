class_name Pathfinder
extends RefCounted
## Movement range and paths on the hex grid. The bucketed Dijkstra is the same approach
## Frontline Tactics uses in game.gd (reachable / goal_distance), reworked for BattleState.

const BLOCKED := 99


## Every cell `unit` can reach this turn.
## Returns {"dest": {Vector2i: cost}, "prev": {Vector2i: Vector2i}}.
## "dest" holds only cells the unit may stop on (empty, or its own cell);
## "prev" lets you rebuild the path to any of them with path_to().
static func reachable(state: BattleState, unit: BattleUnit) -> Dictionary:
	var mv: int = unit.move()
	var start: Vector2i = unit.pos
	var dist := {start: 0}
	var prev := {}
	var buckets: Array = []
	buckets.resize(mv + 1)
	for i in range(mv + 1):
		buckets[i] = []
	buckets[0].append(start)
	var passes_enemies := unit.has_trait("pass")
	# Hold the Line: cells next to an enemy with zone of control end movement.
	var zoc := {}
	for o in state.units:
		if o.is_on_map() and state.is_enemy(o, unit) and o.ability_with_effect("zone_of_control") != &"":
			for n in HexGrid.neighbors(o.pos):
				zoc[n] = true

	for d in range(mv + 1):
		var bucket: Array = buckets[d]
		var i := 0
		while i < bucket.size():
			var cur: Vector2i = bucket[i]
			i += 1
			if int(dist[cur]) != d:
				continue
			if cur != start and zoc.has(cur):
				continue
			for n in HexGrid.neighbors(cur):
				if not state.in_bounds(n):
					continue
				var c := state.move_cost(unit, n)
				if c >= BLOCKED:
					continue
				var nd := d + c
				if nd > mv:
					continue
				if dist.has(n) and nd >= int(dist[n]):
					continue
				var other: BattleUnit = state.unit_at(n)
				if other != null and state.is_enemy(other, unit) and not passes_enemies:
					continue
				dist[n] = nd
				prev[n] = cur
				buckets[nd].append(n)

	var dest := {}
	for p in dist:
		var o: BattleUnit = state.unit_at(p)
		if o == null or o == unit:
			dest[p] = dist[p]
	return {"dest": dest, "prev": prev}


## Path from start to goal (both included) using the "prev" map from reachable().
static func path_to(prev: Dictionary, start: Vector2i, goal: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = [goal]
	var cur := goal
	var guard := 0
	while cur != start and prev.has(cur) and guard < 1000:
		cur = prev[cur]
		path.push_front(cur)
		guard += 1
	if cur != start:
		return [start]
	return path


## Cells a unit could attack after moving anywhere in `dest` (for the red overlay).
static func attack_cells(state: BattleState, unit: BattleUnit, dest: Dictionary) -> Dictionary:
	var res := {}
	var rmin := unit.range_min()
	var rmax := unit.range_max()
	for p in dest:
		for q in HexGrid.ring_range(p, rmin, rmax):
			if state.in_bounds(q) and not dest.has(q):
				res[q] = true
	return res


## Movement cost from every cell to the nearest goal cell for this unit's move type,
## ignoring other units. Used by the AI to walk toward targets that are out of reach.
static func distance_field(state: BattleState, unit: BattleUnit, goals: Array) -> Dictionary:
	var dist := {}
	var buckets: Array = [[]]
	for g in goals:
		dist[g] = 0
		buckets[0].append(g)
	var d := 0
	while d < buckets.size():
		var bucket: Array = buckets[d]
		var i := 0
		while i < bucket.size():
			var cur: Vector2i = bucket[i]
			i += 1
			if int(dist[cur]) != d:
				continue
			# Stepping from a neighbour into `cur` costs cur's terrain.
			var enter := state.move_cost(unit, cur)
			if enter >= BLOCKED:
				enter = 1  # goal cells may sit on terrain this unit can't enter
			for n in HexGrid.neighbors(cur):
				if not state.in_bounds(n) or state.move_cost(unit, n) >= BLOCKED:
					continue
				var nd := d + enter
				if not dist.has(n) or nd < int(dist[n]):
					dist[n] = nd
					while buckets.size() <= nd:
						buckets.append([])
					buckets[nd].append(n)
		d += 1
	return dist
