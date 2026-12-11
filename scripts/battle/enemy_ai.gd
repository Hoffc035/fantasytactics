class_name EnemyAI
extends RefCounted
## Simple enemy AI. Modes (set per unit in the map file):
##   aggressive - attack the best target in reach, otherwise march toward the nearest foe
##   guard      - attack anything that comes within reach, otherwise stay put
##   hold       - never move; attack only from where it stands
## Frontline Tactics' AI (ai.gd) is far richer (threat maps, focus fire, captures);
## this keeps its core idea of scoring every (destination, target) pair.

## Returns {"move_to": Vector2i, "target": int (or -1)}.
static func plan(state: BattleState, u: BattleUnit) -> Dictionary:
	var dest: Dictionary
	if u.ai_mode == "hold":
		dest = {u.pos: 0}
	else:
		dest = state.reachable(u)["dest"]

	var best_score := -INF
	var best := {}
	for p in dest:
		for t in state.targets_from(u, p):
			var score := _attack_score(state, u, t, p)
			if score > best_score:
				best_score = score
				best = {"move_to": p, "target": t.id}
	if not best.is_empty():
		return best
	if u.ai_mode != "aggressive":
		return {"move_to": u.pos, "target": -1}

	# Nothing in reach: walk toward the closest foe by movement cost.
	var goals: Array = []
	for f in state.units:
		if f.is_alive() and state.is_enemy(f, u):
			goals.append(f.pos)
	var field := Pathfinder.distance_field(state, u, goals)
	var best_p := u.pos
	var best_d: float = field.get(u.pos, INF)
	for p in dest:
		var d: float = field.get(p, INF)
		# Prefer closer cells; break ties with better terrain.
		if d < best_d or (d == best_d and state.terrain_at(p).defense > state.terrain_at(best_p).defense):
			best_d = d
			best_p = p
	return {"move_to": best_p, "target": -1}


static func _attack_score(state: BattleState, u: BattleUnit, t: BattleUnit, from: Vector2i) -> float:
	var f := Combat.forecast(state, u, t, from)
	var a: Dictionary = f["att"]
	var expected := float(a["dmg"]) * float(a["hit"]) / 100.0 * int(f["att_count"])
	var score := expected
	if int(a["dmg"]) * int(f["att_count"]) >= t.hp:
		score += 30.0 * float(a["hit"]) / 100.0  # chance to finish it
	if f["counter"]:
		var d: Dictionary = f["def"]
		score -= 0.5 * float(d["dmg"]) * float(d["hit"]) / 100.0 * int(f["def_count"])
	score += state.terrain_at(from).defense * 0.5 + state.terrain_at(from).avoid * 0.05
	return score
