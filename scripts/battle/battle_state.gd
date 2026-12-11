class_name BattleState
extends RefCounted
## All rules state for one battle, with no drawing or input. The scene reads it and
## changes it only through apply_action(), so the same actions could later come from
## the AI, a replay, or a co-op peer (see CoopSession).

signal log_added(text: String)

const PLAYER_TEAM := 0
const ENEMY_TEAM := 1

var map_id: String = ""
var map_name: String = ""
var width: int = 0
var height: int = 0
var terrain: Array[TerrainDef] = []
var units: Array[BattleUnit] = []
var phase_team: int = PLAYER_TEAM
var turn: int = 1
var winner: int = -1          ## -1 while the battle is running
var rng := RandomNumberGenerator.new()
var team_count: int = 2
var _next_id: int = 1
var _xp_log: Dictionary = {}  ## unit id -> XP gained this battle
var loot_gold: int = 0        ## gold picked up in battle (Steal, chests); added to the world


## Build a battle from a map Dictionary (data/maps/*.json).
## `roster` (Array[UnitRecord]) is deployed on the map's player_spawns; if it is empty
## the map's preset player_units are used instead (test maps).
static func from_map(map: Dictionary, roster: Array = [], enemy_level_bonus: int = 0, rng_seed: int = -1) -> BattleState:
	var s := BattleState.new()
	if rng_seed < 0:
		s.rng.randomize()
	else:
		s.rng.seed = rng_seed
	s.map_id = str(map.get("id", ""))
	s.map_name = str(map.get("name", s.map_id))
	var rows: Array = map.get("rows", [])
	s.height = rows.size()
	s.width = str(rows[0]).length() if s.height > 0 else 0
	for y in range(s.height):
		var row := str(rows[y])
		for x in range(s.width):
			var ch := row[x] if x < row.length() else "."
			var t: TerrainDef = GameData.terrain_by_symbol.get(ch, GameData.terrain_by_symbol.get("."))
			s.terrain.append(t)

	if roster.is_empty():
		for u in map.get("player_units", []):
			var rec := UnitRecord.create(StringName(u["class"]), str(u.get("name", "")), int(u.get("level", 1)), s.rng)
			if rec.display_name == "":
				rec.display_name = rec.cls().display_name
			var pu := s.add_unit_from_record(rec, PLAYER_TEAM, _vec(u["pos"]))
			_grant_map_abilities(pu, u)
	else:
		var spawns: Array = map.get("player_spawns", [])
		for i in range(mini(roster.size(), spawns.size())):
			s.add_unit_from_record(roster[i], PLAYER_TEAM, _vec(spawns[i]))

	for u in map.get("enemy_units", []):
		var e := s.add_enemy(StringName(u["class"]), _vec(u["pos"]), int(u.get("level", 1)) + enemy_level_bonus)
		e.ai_mode = str(u.get("ai", "aggressive"))
		if u.has("name"):
			e.display_name = str(u["name"])
		_grant_map_abilities(e, u)
	s.start_phase(PLAYER_TEAM)
	return s


## Map unit entries may list abilities directly: "abilities": ["canto", "heal"].
static func _grant_map_abilities(unit: BattleUnit, entry: Dictionary) -> void:
	for a in entry.get("abilities", []):
		if not GameData.abilities.has(str(a)):
			push_warning("Unknown ability '%s' in map unit" % a)
			continue
		unit.extra_abilities.append(StringName(a))
	unit.refresh_abilities()


static func _vec(a: Variant) -> Vector2i:
	return Vector2i(int(a[0]), int(a[1]))


# --- Queries -----------------------------------------------------------------

func in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < width and p.y < height


func terrain_at(p: Vector2i) -> TerrainDef:
	return terrain[p.y * width + p.x]


func unit_at(p: Vector2i) -> BattleUnit:
	for u in units:
		if u.pos == p and u.is_on_map():
			return u
	return null


func unit_by_id(id: int) -> BattleUnit:
	for u in units:
		if u.id == id:
			return u
	return null


func units_of(team: int) -> Array[BattleUnit]:
	var res: Array[BattleUnit] = []
	for u in units:
		if u.team == team and u.is_on_map():
			res.append(u)
	return res


## Living units of `team`, including carried ones.
func living_of(team: int) -> Array[BattleUnit]:
	var res: Array[BattleUnit] = []
	for u in units:
		if u.team == team and u.is_alive():
			res.append(u)
	return res


func is_enemy(a: BattleUnit, b: BattleUnit) -> bool:
	return a.team != b.team


func move_cost(unit: BattleUnit, p: Vector2i) -> int:
	var t := terrain_at(p)
	for d in unit.defs_with_effect("terrain_cost"):  # Forester
		var costs: Dictionary = d.get("costs", {})
		if costs.has(String(t.id)):
			return int(costs[String(t.id)])
	return t.cost_for(unit.move_type())


## Camouflage / Hide / Vanish: `u` can't be targeted from `from`.
func is_hidden_from(u: BattleUnit, from: Vector2i) -> bool:
	if u.has_status("vanished"):
		return true
	var dist := HexGrid.distance(from, u.pos)
	for d in u.defs_with_effect("hidden_on"):
		if (d.get("terrain", []) as Array).has(String(terrain_at(u.pos).id)) and dist > int(d.get("reveal_range", 1)):
			return true
	if not u.revealed:
		for d in u.defs_with_effect("hidden_unless_attacked"):
			if dist > int(d.get("reveal_range", 2)):
				return true
	return false


## Taunt: if `u` is taunted and its taunter is among `candidates`, only the taunter is left.
func apply_taunt(u: BattleUnit, candidates: Array[BattleUnit]) -> Array[BattleUnit]:
	if not u.has_status("taunted"):
		return candidates
	var by := unit_by_id(int(u.statuses["taunted"].get("by", -1)))
	if by != null and by.is_on_map() and candidates.has(by):
		var only: Array[BattleUnit] = [by]
		return only
	return candidates


func set_terrain(p: Vector2i, terrain_id: StringName) -> void:
	var t: TerrainDef = GameData.terrain.get(terrain_id)
	if t != null:
		terrain[p.y * width + p.x] = t


func reachable(unit: BattleUnit) -> Dictionary:
	return Pathfinder.reachable(self, unit)


## Enemies `unit` could attack if it stood at `pos`.
func targets_from(unit: BattleUnit, pos: Vector2i) -> Array[BattleUnit]:
	var res: Array[BattleUnit] = []
	if unit.has_status("disarmed"):
		return res
	for o in units:
		if not o.is_on_map() or not is_enemy(o, unit) or is_hidden_from(o, pos):
			continue
		var d := HexGrid.distance(pos, o.pos)
		if d >= unit.range_min() and d <= unit.range_max():
			res.append(o)
	return apply_taunt(unit, res)


## Cells any living unit of `team` could attack next turn (the "danger zone").
func threat_cells(team: int) -> Dictionary:
	var res := {}
	for u in units_of(team):
		var dest: Dictionary = reachable(u)["dest"]
		for p in dest:
			for q in HexGrid.ring_range(p, u.range_min(), u.range_max()):
				if in_bounds(q):
					res[q] = true
	return res


# --- Setup -------------------------------------------------------------------

func _new_unit(c: UnitClassDef, team: int, pos: Vector2i) -> BattleUnit:
	var u := BattleUnit.new()
	u.id = _next_id
	_next_id += 1
	u.cls = c
	u.team = team
	u.pos = pos
	u.turn_start_pos = pos
	units.append(u)
	u.refresh_abilities()
	return u


func add_unit_from_record(rec: UnitRecord, team: int, pos: Vector2i) -> BattleUnit:
	var u := _new_unit(rec.cls(), team, pos)
	u.record = rec
	u.display_name = rec.display_name
	u.sync_from_record()
	u.hp = u.max_hp()
	return u


func add_enemy(class_id: StringName, pos: Vector2i, level: int) -> BattleUnit:
	var c: UnitClassDef = GameData.classes[class_id]
	var u := _new_unit(c, ENEMY_TEAM, pos)
	u.level = level
	u.stats = c.stats_at_level(level)
	u.hp = u.max_hp()
	u.display_name = c.display_name
	return u


# --- Actions -----------------------------------------------------------------

## Apply one action and return a result Dictionary. Actions:
##   {"type": "move",   "unit": id, "to": Vector2i}   (also the Canto move after acting)
##   {"type": "undo_move", "unit": id}
##   {"type": "attack", "unit": id, "target": id}
##   {"type": "ability", "unit": id, "ability": StringName, "targets": [id, ...], "cell": Vector2i}
##   {"type": "wait",   "unit": id}
##   {"type": "end_phase"}
## Results may carry "refresh" (Rampage: the unit can act again) or "canto" (the unit
## may still move; send a "move" or "wait").
func apply_action(a: Dictionary) -> Dictionary:
	if winner >= 0:
		return {"ok": false, "error": "battle over"}
	var kind := str(a.get("type", ""))
	if kind == "end_phase":
		end_phase()
		return {"ok": true}
	var u := unit_by_id(int(a.get("unit", -1)))
	if u == null or not u.is_on_map() or u.done or u.team != phase_team:
		return {"ok": false, "error": "unit can't act"}
	match kind:
		"move":
			if u.moved and u.canto_move < 0:
				return {"ok": false, "error": "already moved"}
			var r := reachable(u)
			var to: Vector2i = a["to"]
			if not r["dest"].has(to):
				return {"ok": false, "error": "out of reach"}
			var path := Pathfinder.path_to(r["prev"], u.pos, to)
			var spent := int(r["dest"][to])
			u.pos = to
			if u.carrying >= 0:
				unit_by_id(u.carrying).pos = to
			if u.canto_move >= 0:
				_finish(u)
			else:
				u.moved = true
				u.move_spent = spent
			return {"ok": true, "path": path}
		"undo_move":
			if u.canto_move >= 0:
				return {"ok": false, "error": "can't undo after acting"}
			u.pos = u.turn_start_pos
			if u.carrying >= 0:
				unit_by_id(u.carrying).pos = u.pos
			u.moved = false
			u.move_spent = 0
			# Undoing a Blink / Leap gives the use back.
			for ab in u.abilities:
				if Abilities.effect(ab) == "teleport" and int(u.turn_uses.get(String(ab), 0)) > 0:
					if Abilities.def(ab).has("status"):
						u.statuses.erase(str(Abilities.def(ab)["status"]))
					u.turn_uses[String(ab)] = int(u.turn_uses[String(ab)]) - 1
					u.uses[String(ab)] = maxi(0, int(u.uses.get(String(ab), 0)) - 1)
			return {"ok": true}
		"wait":
			_finish(u)
			return {"ok": true}
		"attack":
			if u.canto_move >= 0:
				return {"ok": false, "error": "only movement left"}
			var t := unit_by_id(int(a.get("target", -1)))
			if t == null or not targets_from(u, u.pos).has(t):
				return {"ok": false, "error": "invalid target"}
			var res := _do_attack(u, t, {})
			res["ok"] = true
			_after_offense(u, bool(res.get("killed", false)), res)
			return res
		"ability":
			return _use_ability(u, a)
	return {"ok": false, "error": "unknown action %s" % kind}


func _use_ability(u: BattleUnit, a: Dictionary) -> Dictionary:
	var ab := StringName(a.get("ability", ""))
	var why := Abilities.block_reason(self, u, ab)
	if why != "":
		return {"ok": false, "error": "%s: %s" % [ab, why]}
	var valid := Abilities.targets(self, u, ab, u.pos)
	var chosen: Array = []
	var cell := Vector2i(-1, -1)
	if Abilities.targets_cells(ab):
		cell = a.get("cell", Vector2i(-1, -1))
		if not valid["cells"].has(cell):
			return {"ok": false, "error": "invalid cell"}
	else:
		for tid in a.get("targets", [a.get("target", -1)]):
			var t := unit_by_id(int(tid))
			if t == null or not valid["units"].has(t) or chosen.has(t):
				return {"ok": false, "error": "invalid target"}
			chosen.append(t)
		if chosen.is_empty() or chosen.size() > Abilities.target_count(ab):
			return {"ok": false, "error": "wrong number of targets"}
	return Abilities.execute(self, u, ab, chosen, cell)


func _finish(u: BattleUnit) -> void:
	u.moved = true
	u.done = true
	u.canto_move = -1


## After an attack or ability: Rampage refreshes the unit after a kill, Canto lets it
## move again with leftover movement, otherwise its turn is over.
func _after_offense(u: BattleUnit, killed: bool, res: Dictionary) -> void:
	if not u.is_alive() or winner >= 0:
		_finish(u)
		return
	var vanish := u.ability_with_effect("vanish_on_kill")
	if killed and vanish != &"":
		add_status(u, "vanished", int(Abilities.def(vanish).get("turns", 2)))
		res.get("events", []).append({"cell": u.pos, "text": "Vanish!", "color": "#a0a0ff"})
		add_log("%s vanishes into the shadows" % u.display_name)
	var rampage := u.ability_with_effect("refresh_on_kill")
	if killed and rampage != &"" and int(u.turn_uses.get(String(rampage), 0)) == 0 and u.team == phase_team:
		u.turn_uses[String(rampage)] = 1
		u.done = false
		u.moved = false
		u.move_spent = 0
		u.canto_move = -1
		u.turn_start_pos = u.pos
		res["refresh"] = true
		res.get("events", []).append({"cell": u.pos, "text": "Rampage!", "color": "#ff9a4a"})
		add_log("%s goes on a rampage and can act again" % u.display_name)
		return
	var canto := u.ability_with_effect("canto")
	for ab in u.abilities:  # Hit and Run (full movement) wins over plain Canto
		if Abilities.effect(ab) == "canto" and bool(Abilities.def(ab).get("full", false)):
			canto = ab
	if canto != &"":
		var full := bool(Abilities.def(canto).get("full", false))
		var left := u.move() if full else u.move() - u.move_spent
		if left > 0:
			u.moved = true
			u.done = false
			u.canto_move = left
			res["canto"] = true
			return
	_finish(u)


## Guardian: an ally next to `tgt` that will swap in and take the attack, or null.
func guard_redirect(att: BattleUnit, tgt: BattleUnit) -> BattleUnit:
	if not tgt.defs_with_effect("stat_if_unmoved").is_empty():
		return null  # Stand Firm units hold their ground
	for g in units:
		if g == tgt or not g.is_on_map() or g.team != tgt.team or HexGrid.distance(g.pos, tgt.pos) != 1:
			continue
		var ab := g.ability_with_effect("intercept")
		if ab == &"" or int(g.turn_uses.get(String(ab), 0)) > 0:
			continue
		if g.hp * 100 < g.max_hp() * int(Abilities.def(ab).get("min_hp_pct", 50)):
			continue
		return g
	return null


## Deal damage to `u`, honouring Last Stand. Returns {"dmg": actually dealt, "saved": bool}.
func damage_unit(u: BattleUnit, dmg: int) -> Dictionary:
	dmg = mini(dmg, u.hp)
	var saved := false
	if dmg >= u.hp and dmg > 0:
		for ls in u.abilities:  # Last Stand, Unyielding
			if Abilities.effect(ls) == "survive_lethal" and u.uses_left(ls) != 0:
				u.spend_use(ls)
				dmg = u.hp - 1
				saved = true
				add_log("%s refuses to fall! (%s)" % [u.display_name, Abilities.display_name(ls)])
				break
	u.hp -= dmg
	if not u.is_alive():
		_on_death(u)
	return {"dmg": dmg, "saved": saved}


func _on_death(u: BattleUnit) -> void:
	if u.carrying >= 0:
		var c := unit_by_id(u.carrying)
		u.carrying = -1
		if c != null:
			c.carried_by = -1
			c.pos = u.pos
			add_log("%s is dropped" % c.display_name)
	u.statuses.clear()


func add_status(u: BattleUnit, status: String, turns: int, extra: Dictionary = {}) -> void:
	var s := extra.duplicate()
	s["turns"] = maxi(turns, int(u.statuses.get(status, {}).get("turns", 0)))
	u.statuses[status] = s


func _grant_xp(u: BattleUnit, xp: int, res: Dictionary) -> void:
	if u.record == null or xp <= 0 or not u.is_alive():
		return
	_xp_log[u.id] = int(_xp_log.get(u.id, 0)) + xp
	var gains := u.record.add_xp(xp, rng)
	for g in gains:
		res["level_ups"].append({"unit": u.id, "level": u.record.level, "gains": g})
		add_log("%s reached level %d %s" % [u.display_name, u.record.level, _gains_text(g)])
	if not gains.is_empty():
		u.sync_from_record()


## A full fight (attack + counters) plus ability side effects. `opts` comes from
## Abilities.attack_opts() for attack abilities, or {} for a plain attack.
func _do_attack(att: BattleUnit, tgt: BattleUnit, opts: Dictionary) -> Dictionary:
	var events: Array = []
	var guard := guard_redirect(att, tgt)
	if guard != null:
		var ab := guard.ability_with_effect("intercept")
		guard.turn_uses[String(ab)] = 1
		var gp := guard.pos
		guard.pos = tgt.pos
		tgt.pos = gp
		add_log("%s steps in to guard %s" % [guard.display_name, tgt.display_name])
		events.append({"cell": guard.pos, "text": "Guard!", "color": "#9fd0ff"})
		tgt = guard
	var target_cell := tgt.pos
	att.revealed = true  # Hide: attacking gives its position away until its next turn
	var res := Combat.resolve(self, att, tgt, opts)
	res["events"] = events
	res["guarded_by"] = guard.id if guard != null else -1
	var dealt := {att.id: false, tgt.id: false}
	var hit_target := false
	for s in res["strikes"]:
		if int(s["dmg"]) > 0:
			dealt[int(s["by"])] = true
		if int(s["by"]) == att.id and s["hit"]:
			hit_target = true

	# Splash: Cleave (passive on any attack) or Fireball (ability opts).
	var splash_pct := int(opts.get("splash_pct", 0))
	var radius := int(opts.get("radius", 1))
	if splash_pct == 0:
		for d in att.defs_with_effect("splash_on_attack"):
			splash_pct = maxi(splash_pct, int(d.get("splash_pct", 50)))
			radius = int(d.get("radius", 1))
	var splash_kills: Array[BattleUnit] = []
	if splash_pct > 0 and hit_target and att.is_alive():
		for o in units.duplicate():
			if o == tgt or not o.is_on_map() or not is_enemy(o, att) or HexGrid.distance(o.pos, target_cell) > radius:
				continue
			var st := Combat.strike(self, att, o, o.pos, opts)
			var dmg := maxi(1, int(st["dmg"]) * splash_pct / 100) if int(st["dmg"]) > 0 else 0
			var dr := damage_unit(o, dmg)
			res["strikes"].append({"by": att.id, "target": o.id, "hit": true, "crit": false, "dmg": dr["dmg"],
				"lethal": false, "saved": dr["saved"], "poisoned": false, "splash": true})
			add_log("%s is caught in the blast for %d" % [o.display_name, dr["dmg"]])
			if not o.is_alive():
				splash_kills.append(o)

	# Bloodthirst: heal part of the damage dealt.
	for u in [att, tgt]:
		if not u.is_alive():
			continue
		for d in u.defs_with_effect("lifesteal"):
			var dealt_total := 0
			for s in res["strikes"]:
				if int(s["by"]) == u.id:
					dealt_total += int(s["dmg"])
			var heal := mini(dealt_total * int(d.get("pct", 50)) / 100, u.max_hp() - u.hp)
			if heal > 0:
				u.hp += heal
				events.append({"cell": u.pos, "text": "+%d" % heal, "color": "#7dff7d"})
				add_log("%s drains %d HP" % [u.display_name, heal])

	res["level_ups"] = []
	for pair in [[att, tgt], [tgt, att]]:
		var u: BattleUnit = pair[0]
		var foe: BattleUnit = pair[1]
		if u.record == null or not u.is_alive():
			continue
		var xp := Combat.xp_for(u, foe, dealt[u.id], not foe.is_alive())
		for k in splash_kills:
			if u == att:
				xp += Combat.xp_for(u, k, true, true)
		if not foe.is_alive():
			u.record.kills += 1
		if u == att:
			u.record.kills += splash_kills.size()
		res["xp_%d" % u.id] = xp
		_xp_log[u.id] = int(_xp_log.get(u.id, 0)) + xp
		var gains := u.record.add_xp(xp, rng)
		for g in gains:
			res["level_ups"].append({"unit": u.id, "level": u.record.level, "gains": g})
		if not gains.is_empty():
			u.sync_from_record()
	for s in res["strikes"]:
		if s.get("splash", false):
			continue
		var by := unit_by_id(int(s["by"]))
		var to := unit_by_id(int(s["target"]))
		if s["hit"]:
			var extra := ""
			if s["crit"]:
				extra += " (critical!)"
			if s["lethal"]:
				extra += " (assassinate!)"
			if s["poisoned"]:
				extra += " (poisoned)"
			if s["saved"]:
				extra += " (holds on with Last Stand)"
			add_log("%s hits %s for %d%s" % [by.display_name, to.display_name, s["dmg"], extra])
		else:
			add_log("%s misses %s" % [by.display_name, to.display_name])
	var dead: Array = [att, tgt]
	dead.append_array(splash_kills)
	for u in dead:
		if not u.is_alive():
			add_log("%s is defeated" % u.display_name)
	for lu in res["level_ups"]:
		var u := unit_by_id(int(lu["unit"]))
		add_log("%s reached level %d %s" % [u.display_name, lu["level"], _gains_text(lu["gains"])])
	res["killed"] = att.is_alive() and (not tgt.is_alive() or not splash_kills.is_empty())
	check_winner()
	return res


static func _gains_text(g: Dictionary) -> String:
	var parts: Array[String] = []
	for k in g:
		parts.append("%s+%d" % [UnitClassDef.STAT_NAMES.get(k, k), g[k]])
	return "(" + ", ".join(parts) + ")" if not parts.is_empty() else "(no gains)"


# --- Turn flow ---------------------------------------------------------------

func start_phase(team: int) -> void:
	phase_team = team
	for u in units:
		u.turn_uses.clear()
	for u in living_of(team):
		u.done = false
		u.moved = false
		u.move_spent = 0
		u.canto_move = -1
		u.turn_start_pos = u.pos
		u.revealed = false
		if u.has_status("poison") and u.is_on_map() and _cleansed(u, "poison"):
			u.statuses.erase("poison")
			add_log("%s is cured of poison" % u.display_name)
		if u.has_status("poison") and u.is_on_map():
			var dmg := mini(int(u.statuses["poison"].get("damage", 3)), u.hp - 1)
			if dmg > 0:
				u.hp -= dmg
				add_log("%s takes %d poison damage" % [u.display_name, dmg])
		var heal := terrain_at(u.pos).heal_pct
		if heal > 0 and u.hp < u.max_hp() and u.is_on_map():
			var amount := mini(u.max_hp() - u.hp, maxi(1, u.max_hp() * heal / 100))
			u.hp += amount
			add_log("%s recovers %d HP" % [u.display_name, amount])


## Sanctuary: an ally's aura next to `u` cures `status`.
func _cleansed(u: BattleUnit, status: String) -> bool:
	for o in units:
		if o == u or not o.is_on_map() or o.team != u.team:
			continue
		for d in o.defs_with_effect("aura"):
			if (d.get("cleanse", []) as Array).has(status) and HexGrid.distance(o.pos, u.pos) <= int(d.get("radius", 1)):
				return true
	return false


func end_phase() -> void:
	for u in living_of(phase_team):
		u.done = false
		u.moved = false
		u.canto_move = -1
		# Statuses last a number of their owner's turns.
		for st in u.statuses.keys():
			u.statuses[st]["turns"] = int(u.statuses[st]["turns"]) - 1
			if int(u.statuses[st]["turns"]) <= 0:
				u.statuses.erase(st)
				add_log("%s is no longer %s" % [u.display_name, str(GameData.statuses.get(st, {}).get("name", st)).to_lower()])
	var next := phase_team + 1
	if next >= team_count:
		next = 0
		turn += 1
	start_phase(next)


func all_done(team: int) -> bool:
	for u in units_of(team):
		if not u.done:
			return false
	return true


func check_winner() -> void:
	if units_of(ENEMY_TEAM).is_empty():
		winner = PLAYER_TEAM
	elif units_of(PLAYER_TEAM).is_empty():
		winner = ENEMY_TEAM


## Summary handed to the persistent world when the battle ends.
func result() -> Dictionary:
	var out := {"won": winner == PLAYER_TEAM, "turns": turn, "map": map_id, "units": [], "loot_gold": loot_gold}
	for u in units:
		if u.record != null:
			out["units"].append({"uid": u.record.uid, "survived": u.is_alive(), "xp": int(_xp_log.get(u.id, 0)),
				"record": u.record.to_dict()})
	return out


func add_log(text: String) -> void:
	log_added.emit(text)
