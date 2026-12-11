extends Node
## Class balance simulator. Run from the project folder:
##   godot --headless --path . res://tools/balance_sim.tscn
## Optional user args after "--":  quick (fewer trials), base (base classes only),
##   promoted (promoted classes only)
##
## Prints:
##   1. Average stats per class at levels 1 / 10 / 20 (what enemies use).
##   2. Duel win rates: class vs class, equal level, open plain. Each side attacks on its
##      own turn from the range that denies a counter if it can; first strike alternates.
##      Each cell averages a band of three levels so single-level stat breakpoints
##      (one point of HP deciding a 2HKO) don't dominate the picture.
##   3. Level gap: how often a unit beats the same class 3, 5 and 10 levels below it.
##   4. Squad battles: 3 of class X vs 3 of class Y, AI vs AI on a mixed-terrain map,
##      sides swapped half the time so the first-move advantage cancels out.
##   5. Promoted classes (tier 2): the same duel and squad matrices at levels 20-50, and how
##      a freshly promoted unit does against base classes at level 20.
## Squad fights use EnemyAI.run_unit, so active abilities (class signatures) are used.
## All numbers come from data/*.json, so re-run this after every tuning pass.

const LEVELS := [1, 10, 20]
const BANDS := [[1, 2, 3], [9, 10, 11], [18, 19, 20]]
const PROMO_LEVELS := [20, 35, 50]
const PROMO_BANDS := [[20, 21, 22], [34, 35, 36], [48, 49, 50]]
var trials_duel := 400
var trials_squad := 40
var order: Array[String] = []

const SQUAD_MAP := {
	"id": "sim", "name": "Sim",
	"rows": [
		"................",
		"....f......f....",
		"..f...ff.......f",
		"......f...^.....",
		"................",
		".f.....ff....f..",
		"....^.......f...",
		"................",
	],
	"player_units": [], "enemy_units": [],
}


func _ready() -> void:
	if OS.get_cmdline_user_args().has("quick"):
		trials_duel = 120
		trials_squad = 12
	var args := OS.get_cmdline_user_args()
	if not args.has("promoted"):
		order.assign(GameData.class_order)
		_print_stats(LEVELS)
		for band in BANDS:
			_duel_matrix(band)
		_level_gap()
		_squad_matrix(1)
		_squad_matrix(10)
	if not args.has("base"):
		order.clear()
		for id in GameData.all_class_order:
			if GameData.classes[StringName(id)].tier == 2:
				order.append(id)
		print("\n\n######## Promoted classes ########")
		_print_stats(PROMO_LEVELS)
		for band in PROMO_BANDS:
			_duel_matrix(band)
		_promoted_vs_base()
		_squad_matrix(25)
		_squad_matrix(45)
	get_tree().quit(0)


# --- helpers -------------------------------------------------------------------

func _blank_state(rows: Array, seed_val: int) -> BattleState:
	return BattleState.from_map({"id": "sim", "rows": rows, "player_units": [], "enemy_units": []}, [], 0, seed_val)


func _spawn(s: BattleState, cid: String, team: int, pos: Vector2i, level: int) -> BattleUnit:
	var c: UnitClassDef = GameData.classes[StringName(cid)]
	var u := s._new_unit(c, team, pos)
	u.level = level
	u.stats = c.stats_at_level(level)
	u.hp = u.max_hp()
	u.display_name = c.display_name
	u.refresh_abilities()
	return u


func _pad(t: String, n: int) -> String:
	return t + " ".repeat(maxi(0, n - t.length()))


func _lpad(t: String, n: int) -> String:
	return " ".repeat(maxi(0, n - t.length())) + t


# --- 1. stats --------------------------------------------------------------------

func _print_stats(levels: Array) -> void:
	print("\n== Average stats (enemy formula) ==")
	var head := _pad("class", 11) + _lpad("lv", 4)
	for k in UnitClassDef.STAT_KEYS:
		head += _lpad(k, 5)
	head += _lpad("total", 7) + _lpad("growth%", 9)
	print(head)
	for cid in order:
		var c: UnitClassDef = GameData.classes[StringName(cid)]
		var gsum := 0
		for k in UnitClassDef.STAT_KEYS:
			gsum += int(c.growths[k])
		for lv in levels:
			var st := c.stats_at_level(lv)
			var line := _pad(cid.substr(0, 10), 11) + _lpad(str(lv), 4)
			var tot := 0
			for k in UnitClassDef.STAT_KEYS:
				line += _lpad(str(st[k]), 5)
				tot += int(st[k])
			line += _lpad(str(tot), 7) + _lpad(str(gsum) if lv == levels[0] else "", 9)
			print(line)


# --- 2/3. duels ------------------------------------------------------------------

## Returns 1 if a wins, -1 if b wins, 0 for a stalemate.
func _duel(cid_a: String, lv_a: int, cid_b: String, lv_b: int, a_first: bool, seed_val: int) -> int:
	var s := _blank_state(["..........", "..........", "..........", "..........", ".........."], seed_val)
	var a := _spawn(s, cid_a, 0, Vector2i(1, 2), lv_a)
	var b := _spawn(s, cid_b, 1, Vector2i(6, 2), lv_b)
	var turn := 0 if a_first else 1
	for _round in range(40):
		var att := a if turn == 0 else b
		var def := b if turn == 0 else a
		_place_for_attack(att, def)
		Combat.resolve(s, att, def)
		if not a.is_alive():
			return -1
		if not b.is_alive():
			return 1
		turn = 1 - turn
	return 0


## Put `att` at the range that denies a counter if possible, otherwise its max range.
func _place_for_attack(att: BattleUnit, def: BattleUnit) -> void:
	var best := att.range_max()
	for d in range(att.range_max(), att.range_min() - 1, -1):
		if d < def.range_min() or d > def.range_max():
			best = d
			break
	def.pos = Vector2i(6, 2)
	att.pos = Vector2i(def.pos.x - best, def.pos.y)
	att.turn_start_pos = att.pos  # attacks from where it stands (Steady Shot on, Trample off)
	def.turn_start_pos = def.pos


func _duel_rate(a: String, la: int, b: String, lb: int, trials: int) -> float:
	var score := 0.0
	for i in range(trials):
		var r := _duel(a, la, b, lb, i % 2 == 0, 1000 + i)
		score += 1.0 if r > 0 else (0.5 if r == 0 else 0.0)
	return score / trials


func _duel_matrix(band: Array) -> void:
	print("\n== Duel win %% (row vs column), levels %d-%d, plain ==" % [band[0], band[-1]])
	var head := _pad("", 13)
	for c in order:
		head += _lpad(c.substr(0, 6), 8)
	print(head + _lpad("avg", 8))
	for a in order:
		var line := _pad(a, 13)
		var tot := 0.0
		for b in order:
			var r := 0.0
			for lv in band:
				r += _duel_rate(a, lv, b, lv, trials_duel / band.size()) / band.size()
			if a != b:
				tot += r
			line += _lpad("%d" % roundi(r * 100), 8)
		print(line + _lpad("%d" % roundi(tot / (order.size() - 1) * 100), 8))


func _level_gap() -> void:
	print("\n== Level gap: win % vs same class N levels lower ==")
	print(_pad("class", 10) + _lpad("L4v1", 8) + _lpad("L6v1", 8) + _lpad("L11v1", 8) + _lpad("L15v10", 8) + _lpad("L20v10", 8))
	for c in order:
		var line := _pad(c, 10)
		for pair in [[4, 1], [6, 1], [11, 1], [15, 10], [20, 10]]:
			line += _lpad("%d" % roundi(_duel_rate(c, pair[0], c, pair[1], trials_duel / 2) * 100), 8)
		print(line)


# --- 4. squads -------------------------------------------------------------------

func _squad_battle(x: String, y: String, lv: int, x_is_player: bool, seed_val: int) -> int:
	var s := BattleState.from_map(SQUAD_MAP, [], 0, seed_val)
	var left := [Vector2i(1, 2), Vector2i(1, 4), Vector2i(1, 6)]
	var right := [Vector2i(14, 1), Vector2i(14, 3), Vector2i(14, 5)]
	for i in range(3):
		_spawn(s, x if x_is_player else y, 0, left[i], lv)
		_spawn(s, y if x_is_player else x, 1, right[i], lv)
	var guard := 0
	while s.winner < 0 and s.turn <= 25 and guard < 3000:
		guard += 1
		for u in s.units_of(s.phase_team):
			if s.winner >= 0:
				break
			if u.done:
				continue
			EnemyAI.run_unit(s, u)
		if s.winner < 0:
			s.apply_action({"type": "end_phase"})
	if s.winner < 0:
		return 0
	var x_team := 0 if x_is_player else 1
	return 1 if s.winner == x_team else -1


func _squad_matrix(lv: int) -> void:
	print("\n== Squad win %% (3 row vs 3 column), level %d, AI vs AI ==" % lv)
	var head := _pad("", 13)
	for c in order:
		head += _lpad(c.substr(0, 6), 8)
	print(head + _lpad("avg", 8))
	var res := {}
	for i in range(order.size()):
		for j in range(i + 1, order.size()):
			var x := order[i]
			var y := order[j]
			var score := 0.0
			for t in range(trials_squad):
				var r := _squad_battle(x, y, lv, t % 2 == 0, 500 + t)
				score += 1.0 if r > 0 else (0.5 if r == 0 else 0.0)
			res[x + ">" + y] = score / trials_squad
			res[y + ">" + x] = 1.0 - score / trials_squad
	for a in order:
		var line := _pad(a, 13)
		var tot := 0.0
		for b in order:
			if a == b:
				line += _lpad("-", 8)
				continue
			tot += float(res[a + ">" + b])
			line += _lpad("%d" % roundi(float(res[a + ">" + b]) * 100), 8)
		print(line + _lpad("%d" % roundi(tot / (order.size() - 1) * 100), 8))


## A freshly promoted unit (level 20) against each base class at level 20.
func _promoted_vs_base() -> void:
	print("\n== Promoted (lv 20) vs base class (lv 20), duel win % ==")
	var base: Array[String] = []
	base.assign(GameData.class_order)
	var head := _pad("", 13)
	for c in base:
		head += _lpad(c.substr(0, 6), 8)
	print(head + _lpad("avg", 8))
	for a in order:
		var line := _pad(a, 13)
		var tot := 0.0
		for b in base:
			var r := _duel_rate(a, 20, b, 20, trials_duel / 2)
			tot += r
			line += _lpad("%d" % roundi(r * 100), 8)
		print(line + _lpad("%d" % roundi(tot / base.size() * 100), 8))
