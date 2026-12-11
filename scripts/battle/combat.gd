class_name Combat
extends RefCounted
## Fire Emblem-style combat. Numbers live in data/rules.json and data/weapons.json.
## From Frontline Tactics it keeps: terrain defense on the defender, a forecast before
## you commit, counterattacks only when the defender's range reaches, and XP per hit/kill.

## +1 if weapon a beats b in the triangle, -1 if it loses, 0 otherwise.
static func triangle(a: Dictionary, b: Dictionary) -> int:
	var tri: Dictionary = GameData.rules.get("weapon_triangle", {})
	var wa := str(a.get("type", ""))
	var wb := str(b.get("type", ""))
	if str(tri.get(wa, "")) == wb:
		return 1
	if str(tri.get(wb, "")) == wa:
		return -1
	return 0


static func is_effective(att: BattleUnit, tgt: BattleUnit) -> bool:
	for t in att.cls.traits:
		if t.begins_with("effective_vs_") and String(tgt.move_type()) == t.trim_prefix("effective_vs_"):
			return true
	return false


## One strike from `att` against `tgt` standing on `tgt_pos`.
## `opts` (all optional): att_pos (where the attacker stands), initiator (true when `att`
## started the fight), might_bonus, def_mult (ability numbers, see data/abilities.json).
## Returns {"dmg", "hit", "crit", "tri", "effective", "lethal"}.
static func strike(state: BattleState, att: BattleUnit, tgt: BattleUnit, tgt_pos: Vector2i, opts: Dictionary = {}) -> Dictionary:
	var r: Dictionary = GameData.rules
	var w: Dictionary = att.weapon()
	var tw: Dictionary = tgt.weapon()
	var tri := triangle(w, tw)
	var magic := str(w.get("damage", "physical")) == "magic"
	var initiator := bool(opts.get("initiator", false))
	var att_pos: Vector2i = opts.get("att_pos", att.pos)
	var terr: TerrainDef = state.terrain_at(tgt_pos)
	# Fliers get no cover from terrain.
	var terr_def := 0 if tgt.move_type() == &"flying" else terr.defense
	var terr_avoid := 0 if tgt.move_type() == &"flying" else terr.avoid
	var might := int(w.get("might", 0)) + int(opts.get("might_bonus", 0))
	if initiator:
		might += att.status_sum("might")  # Leap
	var eff := is_effective(att, tgt)
	if eff:
		might *= int(r.get("effective_multiplier", 2))
	var power := (att.stat("mag") if magic else att.stat("str")) + might + tri * int(r.get("triangle_damage", 1))
	var crit_bonus := int(opts.get("crit_bonus", 0))
	if initiator:
		# Trample: bonus for hexes moved this turn before starting the fight.
		for d in att.defs_with_effect("momentum"):
			var hexes := HexGrid.distance(att.turn_start_pos, att_pos)
			power += mini(hexes * int(d.get("per_hex", 1)), int(d.get("max", 5)))
		# Steady Shot: attacking from where it started the turn.
		if att_pos == att.turn_start_pos:
			for d in att.defs_with_effect("unmoved_attack_bonus"):
				power += int(d.get("damage", 0))
				crit_bonus += int(d.get("crit", 0))
	else:
		# Counter Stance: extra crit on counters.
		for d in att.defs_with_effect("vantage_vs"):
			crit_bonus += int(d.get("crit_bonus", 0))
	# Blood Rage: stronger while badly hurt.
	for d in att.defs_with_effect("low_hp_frenzy"):
		if att.hp * 100 < att.max_hp() * int(d.get("threshold_pct", 50)):
			power += int(d.get("damage", 0))
			crit_bonus += int(d.get("crit", 0))
	for d in att.defs_with_effect("crit_bonus"):  # Swordmaster
		crit_bonus += int(d.get("crit", 0))
	var def_stat := "res" if magic or bool(opts.get("vs_res", false)) else "def"
	var base_def := tgt.stat(def_stat)
	# Stand Firm: defender bonus while it hasn't moved this turn.
	if tgt_pos == tgt.turn_start_pos:
		for d in tgt.defs_with_effect("stat_if_unmoved"):
			base_def += int(d.get("stats", {}).get(def_stat, 0))
	base_def += aura_bonus(state, tgt, tgt_pos, def_stat)
	if opts.has("def_mult"):
		base_def = int(floor(base_def * float(opts["def_mult"])))
	var defense := base_def + terr_def
	var hit := int(w.get("hit", 80)) + att.stat("skl") * 2 + att.stat("lck") / 2 + tri * int(r.get("triangle_hit", 15))
	var avoid := tgt.stat("spd") * 2 + tgt.stat("lck") + terr_avoid
	var crit := int(w.get("crit", 0)) + att.stat("skl") / 2 - tgt.stat("lck") + crit_bonus
	return {
		"dmg": maxi(0, power - defense),
		"hit": clampi(hit - avoid, 0, 100),
		"crit": clampi(crit, 0, 100),
		"tri": tri,
		"effective": eff,
		"lethal": lethal_chance(att),
	}


## Sanctuary / Shield Aura: stat bonus `u` gets at `pos` from allies' auras (not its own).
static func aura_bonus(state: BattleState, u: BattleUnit, pos: Vector2i, stat_key: String) -> int:
	var total := 0
	for o in state.units:
		if o == u or not o.is_on_map() or o.team != u.team:
			continue
		for d in o.defs_with_effect("aura"):
			if HexGrid.distance(o.pos, pos) <= int(d.get("radius", 1)):
				total += int(d.get("stats", {}).get(stat_key, 0))
	return total


## Assassinate: % chance per hit to defeat the target outright.
static func lethal_chance(u: BattleUnit) -> int:
	var c := 0
	for d in u.defs_with_effect("lethal_chance"):
		c += int(d.get("base", 0)) + u.stat(str(d.get("stat", "skl"))) * int(d.get("stat_pct", 50)) / 100
	return clampi(c, 0, 100)


static func can_counter(tgt: BattleUnit, att_pos: Vector2i, tgt_pos: Vector2i = Vector2i(-9999, -9999)) -> bool:
	if tgt_pos == Vector2i(-9999, -9999):
		tgt_pos = tgt.pos
	var d := HexGrid.distance(tgt_pos, att_pos)
	return tgt.is_alive() and not tgt.has_status("disarmed") and d >= tgt.range_min() and d <= tgt.range_max()


static func doubles(a: BattleUnit, b: BattleUnit) -> bool:
	return a.stat("spd") >= b.stat("spd") + int(GameData.rules.get("double_threshold", 4))


## Brace / Counter Stance: the defender strikes first against this attacker.
static func has_vantage(tgt: BattleUnit, att: BattleUnit) -> bool:
	for d in tgt.defs_with_effect("vantage_vs"):
		var mt := str(d.get("move_type", ""))
		if mt == "any" or String(att.move_type()) == mt:
			return true
	return false


## Preview of a fight if `att` attacks `tgt` from `att_pos`. `opts` as in strike(), plus
## single_strike / no_counter, and tgt_pos (where the defender will stand, for Guardian).
static func forecast(state: BattleState, att: BattleUnit, tgt: BattleUnit, att_pos: Vector2i, opts: Dictionary = {}) -> Dictionary:
	var tgt_pos: Vector2i = opts.get("tgt_pos", tgt.pos)
	var ao := opts.duplicate()
	ao["att_pos"] = att_pos
	ao["initiator"] = true
	var f := {
		"att": strike(state, att, tgt, tgt_pos, ao),
		"att_count": 2 if doubles(att, tgt) and not bool(opts.get("single_strike", false)) else 1,
		"counter": not bool(opts.get("no_counter", false)) and can_counter(tgt, att_pos, tgt_pos),
		"def": {},
		"def_count": 0,
		"vantage": false,
		"poison": not att.defs_with_effect("poison_on_hit").is_empty(),
	}
	if f["counter"]:
		f["def"] = strike(state, tgt, att, att_pos, {"att_pos": tgt_pos})
		f["def_count"] = 2 if doubles(tgt, att) else 1
		f["vantage"] = has_vantage(tgt, att)
	return f


static func roll_hit(state: BattleState, chance: int) -> bool:
	if bool(GameData.rules.get("true_hit", true)):
		# Two-roll average ("true hit"): high odds land more often, low odds less.
		return (state.rng.randi_range(0, 99) + state.rng.randi_range(0, 99)) / 2 < chance
	return state.rng.randi_range(0, 99) < chance


## Run the fight. Applies damage (through BattleState.damage_unit, so Last Stand works)
## and on-hit abilities, and returns
## {"strikes": [{by, target, hit, crit, dmg, lethal, saved, poisoned}], "att_died", "def_died"}.
static func resolve(state: BattleState, att: BattleUnit, tgt: BattleUnit, opts: Dictionary = {}) -> Dictionary:
	var f := forecast(state, att, tgt, att.pos, opts)
	var order: Array = []
	if f["counter"] and f["vantage"]:
		order.append([tgt, att, f["def"]])
	order.append([att, tgt, f["att"]])
	if f["counter"] and not f["vantage"]:
		order.append([tgt, att, f["def"]])
	if int(f["att_count"]) > 1:
		order.append([att, tgt, f["att"]])
	if f["counter"] and int(f["def_count"]) > 1:
		order.append([tgt, att, f["def"]])
	var strikes: Array = []
	for step in order:
		var a: BattleUnit = step[0]
		var b: BattleUnit = step[1]
		var s: Dictionary = step[2]
		if not a.is_alive() or not b.is_alive():
			break
		var hit := roll_hit(state, int(s["hit"]))
		var crit := hit and state.rng.randi_range(0, 99) < int(s["crit"])
		var lethal := hit and int(s["lethal"]) > 0 and state.rng.randi_range(0, 99) < int(s["lethal"])
		var dmg := 0
		var saved := false
		var poisoned := false
		if hit:
			dmg = int(s["dmg"]) * (int(GameData.rules.get("crit_multiplier", 3)) if crit else 1)
			if lethal:
				dmg = b.hp
			var dr := state.damage_unit(b, dmg)
			dmg = int(dr["dmg"])
			saved = bool(dr["saved"])
			if b.is_alive():
				for pd in a.defs_with_effect("poison_on_hit"):
					var pdmg := int(pd.get("damage", 3))
					if pdmg >= int(b.statuses.get("poison", {}).get("damage", 0)):
						state.add_status(b, "poison", int(pd.get("turns", 3)), {"damage": pdmg})
					poisoned = true
				# Ice / Pinning Shot: the ability's status lands on a hit by the attacker.
				if a == att and opts.has("status_on_hit"):
					state.add_status(b, str(opts["status_on_hit"]), int(opts.get("status_turns", 1)))
		strikes.append({"by": a.id, "target": b.id, "hit": hit, "crit": crit, "dmg": dmg,
			"lethal": lethal, "saved": saved, "poisoned": poisoned})
	return {"strikes": strikes, "att_died": not att.is_alive(), "def_died": not tgt.is_alive()}


## XP `u` earns from one fight with `foe` (Fire Emblem-like curve; numbers in rules.json).
static func xp_for(u: BattleUnit, foe: BattleUnit, dealt_damage: bool, killed: bool) -> int:
	var x: Dictionary = GameData.rules.get("xp", {})
	var diff := foe.level - u.level
	var amount: int
	if killed:
		amount = int(x.get("kill_base", 30)) + diff * int(x.get("kill_level_diff", 3))
	elif dealt_damage:
		amount = int(x.get("hit_base", 10)) + diff * int(x.get("hit_level_diff", 1))
	else:
		amount = int(x.get("miss", 1))
	return clampi(amount, 1, 100)
