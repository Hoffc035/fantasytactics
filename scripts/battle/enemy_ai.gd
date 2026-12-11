class_name EnemyAI
extends RefCounted
## Simple enemy AI. Modes (set per unit in the map file):
##   aggressive - attack the best target in reach, otherwise march toward the nearest foe
##   guard      - attack anything that comes within reach, otherwise stay put
##   hold       - never moves; attacks only from where it stands
## Frontline Tactics' AI (ai.gd) is far richer (threat maps, focus fire, captures);
## this keeps its core idea of scoring every (destination, action) pair.
##
## Abilities: passives are picked up automatically through the forecast (range, Trample,
## Guardian, Stand Firm...). Actives it uses: attack abilities (Fireball, Volley, and the
## once-per-battle Impale / Meteor only when they should kill), Heal on hurt allies, and
## Blink as an extra way to reach a spot. After acting it makes a Canto move to the
## safest hex, and Rampage lets it act again. It never uses Rescue, Steal or Lockpick.
## Taunt: it taunts when 2+ foes are in reach, and taunted units go for the taunter.

## Returns {"move_to": Vector2i, "blink": bool, "action": Dictionary, "target": int}.
## "action" is the action to send after moving (attack / ability), or {} to wait.
## "target" is the basic attack target id or -1 (kept for older callers).
static func plan(state: BattleState, u: BattleUnit) -> Dictionary:
	var dest: Dictionary
	if u.ai_mode == "hold":
		dest = {u.pos: 0}
	else:
		dest = state.reachable(u)["dest"]
	var candidates := {}
	for p in dest:
		candidates[p] = false
	var blink := u.ability_with_effect("teleport")
	if blink != &"" and u.ai_mode != "hold" and Abilities.block_reason(state, u, blink) == "":
		for p in Abilities.targets(state, u, blink, u.pos)["cells"]:
			if not candidates.has(p):
				candidates[p] = true

	var taunter := int(u.statuses.get("taunted", {}).get("by", -1)) if u.has_status("taunted") else -1
	var best_score := -INF
	var best := {}
	for p in candidates:
		var terrain_bonus := state.terrain_at(p).defense * 0.5 + state.terrain_at(p).avoid * 0.05
		if candidates[p]:
			terrain_bonus -= 0.5  # prefer walking when it gets there too
		for opt in _options_from(state, u, p):
			var score: float = opt["score"] + terrain_bonus
			if taunter >= 0 and _targets_of(opt["action"]).has(taunter):
				score += 50.0  # taunted: go for the taunter when it can
			if score > best_score:
				best_score = score
				best = {"move_to": p, "blink": candidates[p], "action": opt["action"]}
	if not best.is_empty():
		best["target"] = int(best["action"].get("target", -1)) if best["action"].get("type", "") == "attack" else -1
		return best
	if u.ai_mode != "aggressive":
		return {"move_to": u.pos, "blink": false, "action": {}, "target": -1}

	# Nothing in reach: walk toward the closest foe by movement cost.
	var goals: Array = []
	for f in state.units:
		if f.is_on_map() and state.is_enemy(f, u):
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
	return {"move_to": best_p, "blink": false, "action": {}, "target": -1}


static func _targets_of(action: Dictionary) -> Array:
	if action.has("target"):
		return [int(action["target"])]
	return action.get("targets", [])


## Every action worth considering from `p`: [{"score", "action"}].
static func _options_from(state: BattleState, u: BattleUnit, p: Vector2i) -> Array:
	var out: Array = []
	for t in state.targets_from(u, p):
		out.append({"score": _attack_score(state, u, t, p, {}),
			"action": {"type": "attack", "unit": u.id, "target": t.id}})
	for ab in u.active_abilities():
		var d := Abilities.def(ab)
		if bool(d.get("pre_move", false)) or Abilities.block_reason(state, u, ab) != "":
			continue
		var tg := Abilities.targets(state, u, ab, p)
		match Abilities.effect(ab):
			"attack":
				var opts := Abilities.attack_opts(ab)
				var limited := u.uses_left(ab) > 0
				var scored: Array = []
				for t in tg["units"]:
					var s := _attack_score(state, u, t, p, opts)
					if limited and not _expects_kill(state, u, t, p, opts):
						continue
					scored.append([s, t])
				if scored.is_empty():
					continue
				scored.sort_custom(func(a, b): return a[0] > b[0])
				var n := mini(Abilities.target_count(ab), scored.size())
				var total := 0.0
				var ids: Array = []
				for i in range(n):
					total += float(scored[i][0])
					ids.append(scored[i][1].id)
				if n > 1:
					out.append({"score": total, "action": {"type": "ability", "unit": u.id, "ability": ab, "targets": ids}})
				else:
					for e in scored:
						out.append({"score": float(e[0]), "action": {"type": "ability", "unit": u.id, "ability": ab, "targets": [e[1].id]}})
			"taunt":
				if not tg["cells"].is_empty():
					var n := 0
					for e in state.units:
						if e.is_on_map() and state.is_enemy(e, u) and HexGrid.distance(e.pos, p) <= int(d.get("radius", 2)):
							n += 1
					# Worth it only when it shields a softer ally nearby.
					var shields := false
					for a in state.units:
						if a != u and a.is_on_map() and a.team == u.team and HexGrid.distance(a.pos, p) <= 3 \
								and a.stat("def") + a.stat("res") < u.stat("def") + u.stat("res") - 4:
							shields = true
							break
					if n >= 2 and shields and u.hp * 100 >= u.max_hp() * 50:
						out.append({"score": 4.0 * n, "action": {"type": "ability", "unit": u.id, "ability": ab, "cell": p}})
			"heal":
				for t in tg["units"]:
					var missing: int = t.max_hp() - t.hp
					if missing * 100 < t.max_hp() * 30:
						continue
					var amount := mini(missing, int(d.get("base", 8)) + u.stat(str(d.get("stat", "mag"))) * int(d.get("stat_pct", 50)) / 100)
					var score := amount * 1.2
					if t.hp * 100 <= t.max_hp() * 40:
						score += 5.0
					out.append({"score": score, "action": {"type": "ability", "unit": u.id, "ability": ab, "targets": [t.id]}})
	return out


static func _expects_kill(state: BattleState, u: BattleUnit, t: BattleUnit, from: Vector2i, opts: Dictionary) -> bool:
	var g := state.guard_redirect(u, t)
	var o := opts.duplicate()
	if g != null:
		o["tgt_pos"] = t.pos
		t = g
	var f := Combat.forecast(state, u, t, from, o)
	return int(f["att"]["dmg"]) * int(f["att_count"]) >= t.hp and int(f["att"]["hit"]) >= 50


static func _attack_score(state: BattleState, u: BattleUnit, t: BattleUnit, from: Vector2i, opts: Dictionary) -> float:
	var o := opts.duplicate()
	var target_cell := t.pos
	var g := state.guard_redirect(u, t)
	if g != null:
		o["tgt_pos"] = t.pos  # the guardian swaps in and fights from the target's hex
		t = g
	var f := Combat.forecast(state, u, t, from, o)
	var a: Dictionary = f["att"]
	var hit := float(a["hit"]) / 100.0
	var expected := float(a["dmg"]) * hit * int(f["att_count"])
	var score := expected
	if int(a["dmg"]) * int(f["att_count"]) >= t.hp:
		score += 30.0 * hit  # chance to finish it
	if int(a["lethal"]) > 0:
		score += 30.0 * hit * float(a["lethal"]) / 100.0 * int(f["att_count"])
	if f["counter"]:
		var d: Dictionary = f["def"]
		score -= 0.5 * float(d["dmg"]) * float(d["hit"]) / 100.0 * int(f["def_count"])
	# Splash (Fireball, Cleave): expected damage to the target's neighbours.
	var splash_pct := int(o.get("splash_pct", 0))
	var radius := int(o.get("radius", 1))
	for sd in u.defs_with_effect("splash_on_attack"):
		if splash_pct == 0:
			splash_pct = int(sd.get("splash_pct", 50))
			radius = int(sd.get("radius", 1))
	if splash_pct > 0:
		for e in state.units:
			if e != t and e.is_on_map() and state.is_enemy(e, u) and HexGrid.distance(e.pos, target_cell) <= radius:
				var sdmg := int(Combat.strike(state, u, e, e.pos, o)["dmg"]) * splash_pct / 100
				score += hit * float(mini(sdmg, e.hp))
	return score


## After acting with Canto: the reachable hex fewest enemies can hit next turn.
static func plan_canto(state: BattleState, u: BattleUnit) -> Dictionary:
	var dest: Dictionary = state.reachable(u)["dest"]
	var danger := {}
	for e in state.units:
		if not e.is_on_map() or not state.is_enemy(e, u):
			continue
		var seen := {}
		for p in state.reachable(e)["dest"]:
			for q in HexGrid.ring_range(p, e.range_min(), e.range_max()):
				seen[q] = true
		for q in seen:
			danger[q] = int(danger.get(q, 0)) + 1
	var best_p := u.pos
	var best := [int(danger.get(u.pos, 0)), -state.terrain_at(u.pos).defense]
	for p in dest:
		var key := [int(danger.get(p, 0)), -state.terrain_at(p).defense]
		if key[0] < best[0] or (key[0] == best[0] and key[1] < best[1]):
			best = key
			best_p = p
	return {"move_to": best_p}


## Plays one unit's whole turn without animation (smoke test, simulations).
## Returns the list of action results, in order.
static func run_unit(state: BattleState, u: BattleUnit) -> Array:
	var results: Array = []
	for _i in range(6):  # Rampage can grant extra actions
		if state.winner >= 0 or not u.is_on_map() or u.done:
			break
		var p := plan(state, u)
		if p["blink"]:
			results.append(state.apply_action({"type": "ability", "unit": u.id,
				"ability": u.ability_with_effect("teleport"), "cell": p["move_to"]}))
		elif p["move_to"] != u.pos:
			results.append(state.apply_action({"type": "move", "unit": u.id, "to": p["move_to"]}))
		var res: Dictionary
		if p["action"].is_empty():
			res = state.apply_action({"type": "wait", "unit": u.id})
		else:
			res = state.apply_action(p["action"])
		results.append(res)
		if not res.get("ok", false):
			state.apply_action({"type": "wait", "unit": u.id})
			break
		if res.get("refresh", false):
			continue
		if res.get("canto", false):
			var c := plan_canto(state, u)
			if c["move_to"] != u.pos:
				results.append(state.apply_action({"type": "move", "unit": u.id, "to": c["move_to"]}))
			else:
				state.apply_action({"type": "wait", "unit": u.id})
		break
	return results
