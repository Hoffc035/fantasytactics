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
			s.add_unit_from_record(rec, PLAYER_TEAM, _vec(u["pos"]))
	else:
		var spawns: Array = map.get("player_spawns", [])
		for i in range(mini(roster.size(), spawns.size())):
			s.add_unit_from_record(roster[i], PLAYER_TEAM, _vec(spawns[i]))

	for u in map.get("enemy_units", []):
		var e := s.add_enemy(StringName(u["class"]), _vec(u["pos"]), int(u.get("level", 1)) + enemy_level_bonus)
		e.ai_mode = str(u.get("ai", "aggressive"))
		if u.has("name"):
			e.display_name = str(u["name"])
	s.start_phase(PLAYER_TEAM)
	return s


static func _vec(a: Variant) -> Vector2i:
	return Vector2i(int(a[0]), int(a[1]))


# --- Queries -----------------------------------------------------------------

func in_bounds(p: Vector2i) -> bool:
	return p.x >= 0 and p.y >= 0 and p.x < width and p.y < height


func terrain_at(p: Vector2i) -> TerrainDef:
	return terrain[p.y * width + p.x]


func unit_at(p: Vector2i) -> BattleUnit:
	for u in units:
		if u.pos == p and u.is_alive():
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
		if u.team == team and u.is_alive():
			res.append(u)
	return res


func is_enemy(a: BattleUnit, b: BattleUnit) -> bool:
	return a.team != b.team


func move_cost(unit: BattleUnit, p: Vector2i) -> int:
	return terrain_at(p).cost_for(unit.move_type())


func reachable(unit: BattleUnit) -> Dictionary:
	return Pathfinder.reachable(self, unit)


## Enemies `unit` could attack if it stood at `pos`.
func targets_from(unit: BattleUnit, pos: Vector2i) -> Array[BattleUnit]:
	var res: Array[BattleUnit] = []
	for o in units:
		if not o.is_alive() or not is_enemy(o, unit):
			continue
		var d := HexGrid.distance(pos, o.pos)
		if d >= unit.range_min() and d <= unit.range_max():
			res.append(o)
	return res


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
##   {"type": "move",   "unit": id, "to": Vector2i}
##   {"type": "undo_move", "unit": id}
##   {"type": "attack", "unit": id, "target": id}
##   {"type": "wait",   "unit": id}
##   {"type": "end_phase"}
func apply_action(a: Dictionary) -> Dictionary:
	if winner >= 0:
		return {"ok": false, "error": "battle over"}
	var kind := str(a.get("type", ""))
	if kind == "end_phase":
		end_phase()
		return {"ok": true}
	var u := unit_by_id(int(a.get("unit", -1)))
	if u == null or not u.is_alive() or u.done or u.team != phase_team:
		return {"ok": false, "error": "unit can't act"}
	match kind:
		"move":
			if u.moved:
				return {"ok": false, "error": "already moved"}
			var r := reachable(u)
			var to: Vector2i = a["to"]
			if not r["dest"].has(to):
				return {"ok": false, "error": "out of reach"}
			var path := Pathfinder.path_to(r["prev"], u.pos, to)
			u.pos = to
			u.moved = true
			return {"ok": true, "path": path}
		"undo_move":
			u.pos = u.turn_start_pos
			u.moved = false
			return {"ok": true}
		"wait":
			_finish(u)
			return {"ok": true}
		"attack":
			var t := unit_by_id(int(a.get("target", -1)))
			if t == null or not targets_from(u, u.pos).has(t):
				return {"ok": false, "error": "invalid target"}
			var res := _do_attack(u, t)
			_finish(u)
			res["ok"] = true
			return res
	return {"ok": false, "error": "unknown action %s" % kind}


func _finish(u: BattleUnit) -> void:
	u.moved = true
	u.done = true


func _do_attack(att: BattleUnit, tgt: BattleUnit) -> Dictionary:
	var res := Combat.resolve(self, att, tgt)
	var dealt := {att.id: false, tgt.id: false}
	for s in res["strikes"]:
		if int(s["dmg"]) > 0:
			dealt[int(s["by"])] = true
	res["level_ups"] = []
	for pair in [[att, tgt], [tgt, att]]:
		var u: BattleUnit = pair[0]
		var foe: BattleUnit = pair[1]
		if u.record == null or not u.is_alive():
			continue
		var xp := Combat.xp_for(u, foe, dealt[u.id], not foe.is_alive())
		_xp_log[u.id] = int(_xp_log.get(u.id, 0)) + xp
		var gains := u.record.add_xp(xp, rng)
		if not foe.is_alive():
			u.record.kills += 1
		for g in gains:
			res["level_ups"].append({"unit": u.id, "level": u.record.level, "gains": g})
		if not gains.is_empty():
			u.sync_from_record()
		res["xp_%d" % u.id] = xp
	for s in res["strikes"]:
		var by := unit_by_id(int(s["by"]))
		var to := unit_by_id(int(s["target"]))
		if s["hit"]:
			add_log("%s hits %s for %d%s" % [by.display_name, to.display_name, s["dmg"], " (critical!)" if s["crit"] else ""])
		else:
			add_log("%s misses %s" % [by.display_name, to.display_name])
	for u in [att, tgt]:
		if not u.is_alive():
			add_log("%s is defeated" % u.display_name)
	for lu in res["level_ups"]:
		var u := unit_by_id(int(lu["unit"]))
		add_log("%s reached level %d %s" % [u.display_name, lu["level"], _gains_text(lu["gains"])])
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
	for u in units_of(team):
		u.done = false
		u.moved = false
		u.turn_start_pos = u.pos
		var heal := terrain_at(u.pos).heal_pct
		if heal > 0 and u.hp < u.max_hp():
			var amount := mini(u.max_hp() - u.hp, maxi(1, u.max_hp() * heal / 100))
			u.hp += amount
			add_log("%s recovers %d HP" % [u.display_name, amount])


func end_phase() -> void:
	for u in units_of(phase_team):
		u.done = false
		u.moved = false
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
	var out := {"won": winner == PLAYER_TEAM, "turns": turn, "map": map_id, "units": []}
	for u in units:
		if u.record != null:
			out["units"].append({"uid": u.record.uid, "survived": u.is_alive(), "xp": int(_xp_log.get(u.id, 0)),
				"record": u.record.to_dict()})
	return out


func add_log(text: String) -> void:
	log_added.emit(text)
