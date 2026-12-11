class_name Abilities
extends RefCounted
## Skill tree abilities in battle. Definitions live in data/abilities.json; each one names
## an "effect", and the code for every effect is here (actives) or at the hook where it
## applies (passives: Combat, BattleState, Pathfinder, BattleUnit). To add an ability,
## add a JSON entry that reuses an effect with new numbers, then point a SkillNode at it.
##
## Passive effects and where they hook in:
##   range             BattleUnit.range_min/max
##   terrain_cost      BattleState.move_cost
##   hidden_on         BattleState.is_hidden_from (targeting)
##   stat_if_unmoved   Combat.strike (defender bonus)
##   momentum          Combat.strike (attacker bonus)
##   vantage_vs        Combat.resolve (strike order)
##   lethal_chance     Combat.resolve
##   poison_on_hit     Combat.resolve
##   survive_lethal    BattleState.damage_unit
##   splash_on_attack  BattleState._do_attack
##   intercept         BattleState.guard_redirect
##   refresh_on_kill   BattleState._after_offense
##   canto             BattleState._after_offense ("full": true = Hit and Run)
##   low_hp_frenzy     Combat.strike (Blood Rage)
##   unmoved_attack_bonus  Combat.strike (Steady Shot)
##   crit_bonus        Combat.strike (Swordmaster)
##   aura              Combat.aura_bonus, BattleState.start_phase (Sanctuary cleanse)
##   hidden_unless_attacked  BattleState.is_hidden_from (Hide)
##   vanish_on_kill    BattleState._after_offense, is_hidden_from
##   zone_of_control   Pathfinder.reachable (Hold the Line)
##   lifesteal         BattleState._do_attack (Bloodthirst)
## Active effects: attack, heal, teleport, rescue, drop, steal, unlock, taunt (see execute()).
## Attack options (attack_opts): crit_bonus, vs_res (hit Res, Dragon Breath), status_on_hit
## + status_turns (Ice, Pinning Shot). Teleport may set "status" on the user (Leap).

const ACTIVE_EFFECTS := ["attack", "heal", "teleport", "rescue", "drop", "steal", "unlock", "taunt"]


static func def(a: StringName) -> Dictionary:
	return GameData.abilities.get(String(a), {})


static func effect(a: StringName) -> String:
	return str(def(a).get("effect", ""))


static func display_name(a: StringName) -> String:
	return str(def(a).get("name", String(a).capitalize()))


static func description(a: StringName) -> String:
	return str(def(a).get("description", ""))


static func is_active(a: StringName) -> bool:
	return str(def(a).get("kind", "passive")) == "active"


## [min, max] range of an active ability for `u` (weapon range if the ability has none).
static func range_of(u: BattleUnit, a: StringName) -> Vector2i:
	var d := def(a)
	if d.has("range"):
		return Vector2i(int(d["range"][0]), int(d["range"][1]))
	return Vector2i(u.range_min(), u.range_max())


## Combat options an "attack" ability passes to Combat.resolve.
static func attack_opts(a: StringName) -> Dictionary:
	var d := def(a)
	var o := {}
	for k in ["single_strike", "no_counter", "might_bonus", "def_mult", "splash_pct", "radius",
			"crit_bonus", "vs_res", "status_on_hit", "status_turns"]:
		if d.has(k):
			o[k] = d[k]
	o["ability"] = a
	return o


## Why `u` can't use `a` right now, or "" if it can (targets aside).
static func block_reason(state: BattleState, u: BattleUnit, a: StringName) -> String:
	if a != &"drop" and not u.has_ability(a):
		return "doesn't know it"
	if a == &"drop" and u.carrying < 0:
		return "not carrying anyone"
	if not is_active(a):
		return "passive"
	if u.done or u.team != state.phase_team or not u.is_on_map():
		return "can't act"
	if u.canto_move >= 0:
		return "only movement left"
	if u.uses_left(a) == 0:
		return "already used this battle"
	var d := def(a)
	if bool(d.get("pre_move", false)) and u.moved:
		return "only before moving"
	if effect(a) in ["attack", "steal"] and u.has_status("disarmed"):
		return "disarmed"
	if effect(a) == "rescue" and u.carrying >= 0:
		return "already carrying someone"
	return ""


## Valid choices for `a` if `u` stood at `from`:
## {"units": Array[BattleUnit], "cells": Array[Vector2i]}.
static func targets(state: BattleState, u: BattleUnit, a: StringName, from: Vector2i) -> Dictionary:
	var units: Array[BattleUnit] = []
	var cells: Array[Vector2i] = []
	var d := def(a)
	var rng := range_of(u, a)
	match effect(a):
		"attack":
			for o in state.units:
				if o.is_on_map() and state.is_enemy(o, u) and not state.is_hidden_from(o, from):
					var dist := HexGrid.distance(from, o.pos)
					if dist >= rng.x and dist <= rng.y:
						units.append(o)
			units = state.apply_taunt(u, units)
		"taunt":
			for o in state.units:
				if o.is_on_map() and state.is_enemy(o, u) and HexGrid.distance(from, o.pos) <= int(d.get("radius", 2)):
					cells.append(from)
					break
		"heal":
			for o in state.units:
				if o != u and o.is_on_map() and o.team == u.team and o.hp < o.max_hp():
					var dist := HexGrid.distance(from, o.pos)
					if dist >= rng.x and dist <= rng.y:
						units.append(o)
		"rescue":
			for o in state.units:
				if o != u and o.is_on_map() and o.team == u.team and o.carrying < 0:
					var dist := HexGrid.distance(from, o.pos)
					if dist >= rng.x and dist <= rng.y:
						units.append(o)
		"steal":
			for o in state.units:
				if o.is_on_map() and state.is_enemy(o, u) and not state.is_hidden_from(o, from):
					var dist := HexGrid.distance(from, o.pos)
					if dist < rng.x or dist > rng.y:
						continue
					if bool(d.get("requires_faster", false)) and u.stat("spd") <= o.stat("spd"):
						continue
					units.append(o)
		"teleport":
			for p in HexGrid.ring_range(from, rng.x, rng.y):
				if state.in_bounds(p) and state.unit_at(p) == null and state.move_cost(u, p) < Pathfinder.BLOCKED:
					cells.append(p)
		"drop":
			var carried := state.unit_by_id(u.carrying)
			if carried != null:
				for p in HexGrid.ring_range(from, rng.x, rng.y):
					if state.in_bounds(p) and state.unit_at(p) == null and state.move_cost(carried, p) < Pathfinder.BLOCKED:
						cells.append(p)
		"unlock":
			var opens: Dictionary = d.get("opens", {})
			for p in HexGrid.ring_range(from, rng.x, rng.y):
				if state.in_bounds(p) and opens.has(String(state.terrain_at(p).id)):
					cells.append(p)
	return {"units": units, "cells": cells}


## True if the ability needs cells (rather than units) as targets.
static func targets_cells(a: StringName) -> bool:
	return effect(a) in ["teleport", "drop", "unlock", "taunt"]


## How many unit targets the ability takes (Volley: 2).
static func target_count(a: StringName) -> int:
	return maxi(1, int(def(a).get("targets", 1)))


## Runs an active ability. The action was already validated by BattleState.
## `chosen` is an Array of BattleUnit, `cell` a Vector2i (cell abilities).
static func execute(state: BattleState, u: BattleUnit, a: StringName, chosen: Array, cell: Vector2i) -> Dictionary:
	var d := def(a)
	var res := {"ok": true, "ability": String(a), "strikes": [], "level_ups": [], "events": []}
	state.add_log("%s uses %s" % [u.display_name, display_name(a)])
	match effect(a):
		"attack":
			var killed := false
			for t in chosen:
				if not t.is_alive() or not u.is_alive():
					continue
				var r := state._do_attack(u, t, attack_opts(a))
				res["strikes"].append_array(r["strikes"])
				res["level_ups"].append_array(r["level_ups"])
				res["events"].append_array(r.get("events", []))
				killed = killed or bool(r.get("killed", false))
			u.spend_use(a)
			res["killed"] = killed
			state._after_offense(u, killed, res)
		"heal":
			var t: BattleUnit = chosen[0]
			var power := int(d.get("base", 8)) + u.stat(str(d.get("stat", "mag"))) * int(d.get("stat_pct", 50)) / 100
			var healed: Array[BattleUnit] = [t]
			if d.has("splash_radius"):  # Mass Heal: allies next to the target too
				for o in state.units:
					if o != t and o.is_on_map() and o.team == u.team and HexGrid.distance(o.pos, t.pos) <= int(d["splash_radius"]):
						healed.append(o)
			for h in healed:
				var amount := mini(power, h.max_hp() - h.hp)
				if amount <= 0:
					continue
				h.hp += amount
				res["events"].append({"cell": h.pos, "text": "+%d" % amount, "color": "#7dff7d"})
				state.add_log("%s recovers %d HP" % [h.display_name, amount])
			state._grant_xp(u, int(d.get("xp", 0)), res)
			u.spend_use(a)
			state._after_offense(u, false, res)
		"teleport":
			u.pos = cell
			u.moved = true
			u.move_spent = 0
			u.spend_use(a)
			if d.has("status"):  # Leap: empowered attack this turn
				state.add_status(u, str(d["status"]), int(d.get("status_turns", 1)))
			res["path"] = [cell]
			res["teleport"] = true
		"rescue":
			var t: BattleUnit = chosen[0]
			u.carrying = t.id
			t.carried_by = u.id
			t.pos = u.pos
			state.add_log("%s picks up %s" % [u.display_name, t.display_name])
			u.spend_use(a)
			state._after_offense(u, false, res)
		"drop":
			var t := state.unit_by_id(u.carrying)
			u.carrying = -1
			t.carried_by = -1
			t.pos = cell
			t.turn_start_pos = cell
			state.add_log("%s sets down %s" % [u.display_name, t.display_name])
			u.spend_use(a)
			state._after_offense(u, false, res)
		"steal":
			var t: BattleUnit = chosen[0]
			var gold := int(d.get("gold", 0))
			state.loot_gold += gold
			var st := str(d.get("status", ""))
			if st != "":
				state.add_status(t, st, int(d.get("status_turns", 1)))
			res["events"].append({"cell": t.pos, "text": "Stolen!", "color": "#ffd75e"})
			state.add_log("%s steals %d gold and %s's weapon" % [u.display_name, gold, t.display_name])
			state._grant_xp(u, 10, res)
			u.spend_use(a)
			state._after_offense(u, false, res)
		"taunt":
			var n := 0
			for o in state.units:
				if o.is_on_map() and state.is_enemy(o, u) and HexGrid.distance(o.pos, u.pos) <= int(d.get("radius", 2)):
					state.add_status(o, "taunted", int(d.get("turns", 1)), {"by": u.id})
					res["events"].append({"cell": o.pos, "text": "Taunted", "color": "#ff8a8a"})
					n += 1
			state.add_log("%s taunts %d enem%s" % [u.display_name, n, "y" if n == 1 else "ies"])
			state._grant_xp(u, 5 * n, res)
			u.spend_use(a)
			state._after_offense(u, false, res)
		"unlock":
			var t := state.terrain_at(cell)
			var into := str(d.get("opens", {}).get(String(t.id), "plain"))
			state.set_terrain(cell, StringName(into))
			if String(t.id) == "chest":
				var gold := int(d.get("chest_gold", 0))
				state.loot_gold += gold
				res["events"].append({"cell": cell, "text": "+%d gold" % gold, "color": "#ffd75e"})
				state.add_log("%s opens a chest: %d gold" % [u.display_name, gold])
			else:
				state.add_log("%s unlocks the %s" % [u.display_name, t.display_name.to_lower()])
			u.spend_use(a)
			state._after_offense(u, false, res)
	return res
