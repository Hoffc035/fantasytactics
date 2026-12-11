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
## Returns {"dmg", "hit", "crit", "tri", "effective"}.
static func strike(state: BattleState, att: BattleUnit, tgt: BattleUnit, tgt_pos: Vector2i) -> Dictionary:
	var r: Dictionary = GameData.rules
	var w: Dictionary = att.weapon()
	var tw: Dictionary = tgt.weapon()
	var tri := triangle(w, tw)
	var magic := str(w.get("damage", "physical")) == "magic"
	var terr: TerrainDef = state.terrain_at(tgt_pos)
	var might := int(w.get("might", 0))
	var eff := is_effective(att, tgt)
	if eff:
		might *= int(r.get("effective_multiplier", 2))
	var power := (att.stat("mag") if magic else att.stat("str")) + might + tri * int(r.get("triangle_damage", 1))
	var defense := (tgt.stat("res") if magic else tgt.stat("def")) + terr.defense
	var hit := int(w.get("hit", 80)) + att.stat("skl") * 2 + att.stat("lck") / 2 + tri * int(r.get("triangle_hit", 15))
	var avoid := tgt.stat("spd") * 2 + tgt.stat("lck") + terr.avoid
	var crit := int(w.get("crit", 0)) + att.stat("skl") / 2 - tgt.stat("lck")
	return {
		"dmg": maxi(0, power - defense),
		"hit": clampi(hit - avoid, 0, 100),
		"crit": clampi(crit, 0, 100),
		"tri": tri,
		"effective": eff,
	}


static func can_counter(tgt: BattleUnit, att_pos: Vector2i) -> bool:
	var d := HexGrid.distance(tgt.pos, att_pos)
	return tgt.is_alive() and d >= tgt.range_min() and d <= tgt.range_max()


static func doubles(a: BattleUnit, b: BattleUnit) -> bool:
	return a.stat("spd") >= b.stat("spd") + int(GameData.rules.get("double_threshold", 4))


## Preview of a fight if `att` attacks `tgt` from `att_pos`.
static func forecast(state: BattleState, att: BattleUnit, tgt: BattleUnit, att_pos: Vector2i) -> Dictionary:
	var f := {
		"att": strike(state, att, tgt, tgt.pos),
		"att_count": 2 if doubles(att, tgt) else 1,
		"counter": can_counter(tgt, att_pos),
		"def": {},
		"def_count": 0,
	}
	if f["counter"]:
		f["def"] = strike(state, tgt, att, att_pos)
		f["def_count"] = 2 if doubles(tgt, att) else 1
	return f


static func roll_hit(state: BattleState, chance: int) -> bool:
	if bool(GameData.rules.get("true_hit", true)):
		# Two-roll average ("true hit"): high odds land more often, low odds less.
		return (state.rng.randi_range(0, 99) + state.rng.randi_range(0, 99)) / 2 < chance
	return state.rng.randi_range(0, 99) < chance


## Run the fight. Applies damage and returns
## {"strikes": [{by, target, hit, crit, dmg}], "att_died", "def_died"}.
static func resolve(state: BattleState, att: BattleUnit, tgt: BattleUnit) -> Dictionary:
	var f := forecast(state, att, tgt, att.pos)
	var order: Array = [[att, tgt, f["att"]]]
	if f["counter"]:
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
		var dmg := 0
		if hit:
			dmg = int(s["dmg"]) * (int(GameData.rules.get("crit_multiplier", 3)) if crit else 1)
			dmg = mini(dmg, b.hp)
			b.hp -= dmg
		strikes.append({"by": a.id, "target": b.id, "hit": hit, "crit": crit, "dmg": dmg})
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
