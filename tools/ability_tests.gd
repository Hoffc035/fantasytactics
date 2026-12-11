extends RefCounted
## Checks every skill tree ability in small hand-built battles. Run by tools/smoke_test.gd.

var _check: Callable
var checks := 0
var _row := "............"


func run(check: Callable) -> void:
	_check = check
	_test_data()
	_test_passive_range_and_terrain()
	_test_camouflage()
	_test_stand_firm_and_trample()
	_test_brace()
	_test_last_stand()
	_test_guardian()
	_test_cleave_and_rampage()
	_test_canto()
	_test_poison_and_assassinate()
	_test_attack_abilities()
	_test_heal_and_blink()
	_test_rescue()
	_test_steal_and_lockpick()
	_test_ai()
	print("ability checks run: %d" % checks)


func ok(cond: bool, what: String) -> void:
	checks += 1
	_check.call(cond, "ability: " + what)


## units: [[team, class, Vector2i, abilities]]
func make(units: Array, rows: Array = []) -> BattleState:
	if rows.is_empty():
		for i in range(8):
			rows.append(_row)
	var m := {"id": "t", "name": "t", "rows": rows, "player_units": [], "enemy_units": []}
	for e in units:
		var entry := {"class": e[0 + 1], "pos": [e[2].x, e[2].y], "level": 1, "abilities": e[3] if e.size() > 3 else []}
		if int(e[0]) == 0:
			m["player_units"].append(entry)
		else:
			entry["ai"] = "aggressive"
			m["enemy_units"].append(entry)
	var s := BattleState.from_map(m, [], 0, 42)
	return s


func unit(s: BattleState, i: int) -> BattleUnit:
	return s.units[i]


## Makes `u` hit every time.
func sure_hit(u: BattleUnit) -> void:
	u.stats["skl"] = 200
	u.stats["lck"] = 0


func _test_data() -> void:
	# Every ability a skill tree grants has a definition with a known effect.
	for cid in GameData.classes:
		var tree: SkillTree = GameData.classes[cid].skill_tree
		for n in tree.nodes:
			if n.ability != &"":
				var d := Abilities.def(n.ability)
				ok(not d.is_empty(), "%s has a definition" % n.ability)
				ok(d.get("effect", "") != "", "%s has an effect" % n.ability)
				ok(not n.description.contains("not implemented"), "%s description updated" % n.ability)
	# Record -> battle unit: learned abilities show up on the unit.
	var rec := UnitRecord.create(&"cavalry", "Rider", 10)
	rec.skill_points = 20
	var tree := rec.skill_tree()
	ok(tree.unlock(rec, &"cavalry.0.0.0") and tree.unlock(rec, &"cavalry.0.1.0"), "learn canto")
	var s := BattleState.from_map({"id": "t", "rows": [_row, _row], "player_units": [], "enemy_units": [
		{"class": "warrior", "pos": [10, 1]}], "player_spawns": [[0, 0]]}, [rec], 0, 1)
	ok(s.units[0].has_ability(&"canto"), "skill tree ability reaches the battle unit")


func _test_passive_range_and_terrain() -> void:
	var s := make([[0, "archer", Vector2i(1, 1), ["longshot", "close_quarters"]], [0, "spearman", Vector2i(1, 3), ["javelin"]],
		[0, "cavalry", Vector2i(1, 5), ["forester"]], [1, "warrior", Vector2i(10, 1)]],
		[_row, _row, _row, _row, _row, ".ff.........", _row, _row])
	ok(unit(s, 0).range_min() == 1 and unit(s, 0).range_max() == 3, "longshot + close quarters = range 1-3")
	ok(unit(s, 1).range_min() == 1 and unit(s, 1).range_max() == 2, "javelin = range 1-2")
	ok(s.move_cost(unit(s, 2), Vector2i(2, 5)) == 1, "forester: forest costs 1")
	ok(s.move_cost(unit(s, 3), Vector2i(2, 5)) == 2, "no forester: forest costs 2 on foot")


func _test_camouflage() -> void:
	var s := make([[0, "archer", Vector2i(3, 3), ["camouflage"]], [1, "mage", Vector2i(5, 3)], [1, "warrior", Vector2i(4, 3)]],
		[_row, _row, _row, "...f........", _row])
	var archer := unit(s, 0)
	ok(not s.targets_from(unit(s, 1), unit(s, 1).pos).has(archer), "camouflaged archer can't be targeted from 2 hexes")
	ok(s.targets_from(unit(s, 2), unit(s, 2).pos).has(archer), "adjacent enemy can target it")


func _test_stand_firm_and_trample() -> void:
	var s := make([[0, "warrior", Vector2i(3, 3), ["stand_firm"]], [1, "warrior", Vector2i(4, 3)],
		[1, "cavalry", Vector2i(8, 3), ["trample"]]])
	var w := unit(s, 0)
	var e := unit(s, 1)
	var still := int(Combat.strike(s, e, w, w.pos)["dmg"])
	w.pos = Vector2i(3, 4)
	var moved := int(Combat.strike(s, e, w, w.pos)["dmg"])
	ok(still == maxi(0, moved - 2), "stand firm: +2 Def when it hasn't moved")
	w.pos = Vector2i(3, 3)
	var cav := unit(s, 2)
	s.end_phase()  # enemy phase: cavalry's turn_start_pos is (8, 3)
	var near := int(Combat.forecast(s, cav, w, Vector2i(8, 3))["att"]["dmg"])
	var far := int(Combat.forecast(s, cav, w, Vector2i(4, 4))["att"]["dmg"])
	ok(far == near + mini(5, HexGrid.distance(Vector2i(8, 3), Vector2i(4, 4))), "trample: +1 damage per hex moved")


func _test_brace() -> void:
	var s := make([[0, "cavalry", Vector2i(3, 3)], [1, "spearman", Vector2i(4, 3), ["brace"]]])
	var cav := unit(s, 0)
	cav.stats["hp"] = 99
	cav.hp = 99
	var res := s.apply_action({"type": "attack", "unit": cav.id, "target": unit(s, 1).id})
	ok(res.get("ok", false) and int(res["strikes"][0]["by"]) == unit(s, 1).id, "brace: spearman strikes first vs mounted")


func _test_last_stand() -> void:
	var s := make([[0, "warrior", Vector2i(3, 3), ["last_stand"]], [1, "warrior", Vector2i(9, 3)]])
	var w := unit(s, 0)
	var r := s.damage_unit(w, 999)
	ok(w.hp == 1 and r["saved"], "last stand: survives with 1 HP")
	s.damage_unit(w, 999)
	ok(not w.is_alive(), "last stand works once per battle")


func _test_guardian() -> void:
	var s := make([[0, "mage", Vector2i(3, 3)], [0, "spearman", Vector2i(3, 2), ["guardian"]], [1, "warrior", Vector2i(4, 3)]])
	s.end_phase()
	var mage := unit(s, 0)
	var sp := unit(s, 1)
	var foe := unit(s, 2)
	ok(s.guard_redirect(foe, mage) == sp, "guardian will intercept")
	var res := s.apply_action({"type": "attack", "unit": foe.id, "target": mage.id})
	ok(res.get("ok", false) and int(res["guarded_by"]) == sp.id, "guardian took the attack")
	ok(sp.pos == Vector2i(3, 3) and mage.pos == Vector2i(3, 2), "guardian swapped places")
	for st in res["strikes"]:
		ok(int(st["target"]) != mage.id, "mage was not hit")
	ok(s.guard_redirect(foe, mage) == null, "guardian works once per enemy phase")


func _test_cleave_and_rampage() -> void:
	var s := make([[0, "warrior", Vector2i(3, 3), ["cleave", "rampage"]], [1, "thief", Vector2i(4, 3)],
		[1, "thief", Vector2i(4, 2)], [1, "thief", Vector2i(9, 7)]])
	var w := unit(s, 0)
	sure_hit(w)
	w.stats["str"] = 40
	var t1 := unit(s, 1)
	var t2 := unit(s, 2)
	t1.stats["spd"] = 0
	t2.stats["spd"] = 0
	var res := s.apply_action({"type": "attack", "unit": w.id, "target": t1.id})
	ok(not t1.is_alive(), "warrior kills the target")
	ok(t2.hp < t2.max_hp(), "cleave: neighbour takes splash damage")
	ok(res.get("refresh", false) and not w.done and not w.moved, "rampage: acts again after a kill")
	if t2.is_alive():
		res = s.apply_action({"type": "attack", "unit": w.id, "target": t2.id})
		ok(not res.get("refresh", false) and w.done, "rampage only once per turn")


func _test_canto() -> void:
	var s := make([[0, "cavalry", Vector2i(1, 3), ["canto"]], [1, "warrior", Vector2i(5, 3)]])
	var cav := unit(s, 0)
	cav.stats["hp"] = 99
	cav.hp = 99
	ok(s.apply_action({"type": "move", "unit": cav.id, "to": Vector2i(4, 3)})["ok"], "cavalry moves 3")
	var res := s.apply_action({"type": "attack", "unit": cav.id, "target": unit(s, 1).id})
	if unit(s, 1).is_alive():
		ok(res.get("canto", false) and cav.canto_move == cav.cls.move - 3, "canto: leftover movement after attacking")
		ok(s.apply_action({"type": "attack", "unit": cav.id, "target": unit(s, 1).id}).get("ok", true) == false, "no second attack during canto")
		var r2 := s.apply_action({"type": "move", "unit": cav.id, "to": Vector2i(2, 3)})
		ok(r2.get("ok", false) and cav.done, "canto move ends the turn")


func _test_poison_and_assassinate() -> void:
	var s := make([[0, "thief", Vector2i(3, 3), ["poison"]], [1, "warrior", Vector2i(4, 3)]])
	var th := unit(s, 0)
	sure_hit(th)
	th.stats["hp"] = 99
	th.hp = 99
	var foe := unit(s, 1)
	foe.stats["hp"] = 99
	foe.hp = 99
	s.apply_action({"type": "attack", "unit": th.id, "target": foe.id})
	ok(foe.has_status("poison"), "poison blade poisons on hit")
	var before := foe.hp
	s.apply_action({"type": "end_phase"})
	ok(foe.hp == before - 3, "poison deals 3 at the start of its turn")
	foe.hp = 2
	s.apply_action({"type": "end_phase"})
	s.apply_action({"type": "end_phase"})
	ok(foe.hp == 1, "poison never kills")

	var s2 := make([[0, "thief", Vector2i(3, 3), ["assassinate"]], [1, "warrior", Vector2i(4, 3)]])
	var a := unit(s2, 0)
	sure_hit(a)
	a.stats["str"] = 0
	var big := unit(s2, 1)
	big.stats["hp"] = 99
	big.hp = 99
	big.stats["def"] = 50
	ok(Combat.lethal_chance(a) == 100, "assassinate chance from Skl")
	s2.apply_action({"type": "attack", "unit": a.id, "target": big.id})
	ok(not big.is_alive(), "assassinate defeats outright")


func _test_attack_abilities() -> void:
	# Impale
	var s := make([[0, "spearman", Vector2i(3, 3), ["impale"]], [1, "warrior", Vector2i(4, 3)]])
	var sp := unit(s, 0)
	var foe := unit(s, 1)
	foe.stats["def"] = 10
	var plain := int(Combat.forecast(s, sp, foe, sp.pos)["att"]["dmg"])
	var imp := int(Combat.forecast(s, sp, foe, sp.pos, Abilities.attack_opts(&"impale"))["att"]["dmg"])
	ok(imp == plain + 5, "impale ignores half of Def")
	sp.stats["hp"] = 99
	sp.hp = 99
	ok(s.apply_action({"type": "ability", "unit": sp.id, "ability": &"impale", "targets": [foe.id]})["ok"], "impale used")
	ok(sp.uses_left(&"impale") == 0, "impale once per battle")

	# Volley
	s = make([[0, "archer", Vector2i(3, 3), ["volley"]], [1, "warrior", Vector2i(5, 3)], [1, "warrior", Vector2i(4, 5)]])
	var ar := unit(s, 0)
	sure_hit(ar)
	var res := s.apply_action({"type": "ability", "unit": ar.id, "ability": &"volley", "targets": [unit(s, 1).id, unit(s, 2).id]})
	ok(res.get("ok", false), "volley ok: %s" % res.get("error", ""))
	var hit_ids := {}
	for st in res.get("strikes", []):
		ok(int(st["by"]) == ar.id, "volley: no counters")
		hit_ids[int(st["target"])] = int(hit_ids.get(int(st["target"]), 0)) + 1
	ok(hit_ids.size() == 2 and hit_ids.values().max() == 1, "volley: one shot at each of two targets")

	# Fireball and Meteor
	s = make([[0, "mage", Vector2i(2, 3), ["fireball", "meteor"]], [1, "warrior", Vector2i(4, 3)], [1, "warrior", Vector2i(5, 3)],
		[1, "warrior", Vector2i(7, 3)]])
	var m := unit(s, 0)
	sure_hit(m)
	m.stats["mag"] = 15
	var e2 := unit(s, 2)
	var mt: Array = Abilities.targets(s, m, &"meteor", m.pos)["units"]
	ok(mt.has(e2) and mt.has(unit(s, 3)) and not mt.has(unit(s, 1)), "meteor targets range 3-5")
	res = s.apply_action({"type": "ability", "unit": m.id, "ability": &"fireball", "targets": [unit(s, 1).id]})
	ok(res.get("ok", false) and e2.hp < e2.max_hp(), "fireball splashes the neighbour")
	ok(m.hp == m.max_hp(), "fireball: no counter")


func _test_heal_and_blink() -> void:
	var s := make([[0, "mage", Vector2i(3, 3), ["heal", "blink"]], [0, "warrior", Vector2i(4, 3)], [1, "warrior", Vector2i(10, 7)]])
	var m := unit(s, 0)
	var w := unit(s, 1)
	w.hp = 5
	var res := s.apply_action({"type": "ability", "unit": m.id, "ability": &"heal", "targets": [w.id]})
	ok(res.get("ok", false) and w.hp == mini(w.max_hp(), 5 + 8 + m.stat("mag") / 2), "heal restores 8 + Mag/2")
	ok(m.done, "healing ends the turn")

	s = make([[0, "mage", Vector2i(3, 3), ["blink"]], [1, "warrior", Vector2i(10, 7)]], [_row, _row, _row, "....WWW.....", _row])
	m = unit(s, 0)
	ok(not Abilities.targets(s, m, &"blink", m.pos)["cells"].has(Vector2i(4, 3)), "blink can't land on walls")
	res = s.apply_action({"type": "ability", "unit": m.id, "ability": &"blink", "cell": Vector2i(7, 3)})
	ok(res.get("ok", false) and m.pos == Vector2i(7, 3) and m.moved and not m.done, "blink teleports past a wall and can still act")
	ok(not s.apply_action({"type": "ability", "unit": m.id, "ability": &"blink", "cell": Vector2i(8, 3)}).get("ok", false), "blink only before moving")
	s.apply_action({"type": "undo_move", "unit": m.id})
	ok(m.pos == Vector2i(3, 3) and not m.moved, "blink can be undone")


func _test_rescue() -> void:
	var s := make([[0, "cavalry", Vector2i(3, 3), ["rescue", "canto"]], [0, "mage", Vector2i(4, 3)], [1, "warrior", Vector2i(10, 7)]])
	var cav := unit(s, 0)
	var m := unit(s, 1)
	var res := s.apply_action({"type": "ability", "unit": cav.id, "ability": &"rescue", "targets": [m.id]})
	ok(res.get("ok", false) and m.carried_by == cav.id and not m.is_on_map(), "rescue picks the ally up")
	ok(s.unit_at(Vector2i(4, 3)) == null, "rescued ally leaves the board")
	ok(res.get("canto", false), "canto after rescue")
	s.apply_action({"type": "move", "unit": cav.id, "to": Vector2i(6, 3)})
	ok(m.pos == Vector2i(6, 3), "carried ally travels with the rider")
	s.apply_action({"type": "end_phase"})
	s.apply_action({"type": "end_phase"})
	ok(cav.active_abilities().has(&"drop"), "drop available while carrying")
	res = s.apply_action({"type": "ability", "unit": cav.id, "ability": &"drop", "cell": Vector2i(7, 3)})
	ok(res.get("ok", false) and m.is_on_map() and m.pos == Vector2i(7, 3), "drop sets the ally down")
	# Carrier defeated: the carried unit lands on its hex.
	s.apply_action({"type": "end_phase"})
	s.apply_action({"type": "end_phase"})
	s.apply_action({"type": "ability", "unit": cav.id, "ability": &"rescue", "targets": [m.id]})
	s.damage_unit(cav, 999)
	ok(m.is_on_map() and m.pos == cav.pos, "carried ally is dropped when the carrier falls")


func _test_steal_and_lockpick() -> void:
	var s := make([[0, "thief", Vector2i(3, 3), ["steal", "lockpick"]], [1, "warrior", Vector2i(4, 3)], [1, "warrior", Vector2i(10, 7)]],
		[_row, _row, "...DC.......", _row, _row, _row, _row, _row])
	var th := unit(s, 0)
	var foe := unit(s, 1)
	var res := s.apply_action({"type": "ability", "unit": th.id, "ability": &"steal", "targets": [foe.id]})
	ok(res.get("ok", false) and s.loot_gold == 60, "steal takes gold")
	ok(foe.has_status("disarmed") and s.targets_from(foe, foe.pos).is_empty(), "stolen weapon: can't attack")
	ok(not Combat.can_counter(foe, th.pos), "stolen weapon: can't counter")
	s.apply_action({"type": "end_phase"})
	s.apply_action({"type": "end_phase"})
	ok(not foe.has_status("disarmed"), "disarm wears off after its turn")
	ok(s.result()["loot_gold"] == 60, "loot is reported to the world")
	var cells: Array = Abilities.targets(s, th, &"lockpick", th.pos)["cells"]
	ok(cells.has(Vector2i(3, 2)) and cells.has(Vector2i(4, 2)), "lockpick sees the door and chest")
	res = s.apply_action({"type": "ability", "unit": th.id, "ability": &"lockpick", "cell": Vector2i(3, 2)})
	ok(res.get("ok", false) and s.terrain_at(Vector2i(3, 2)).id == &"floor", "lockpick opens the door")
	s.apply_action({"type": "end_phase"})
	s.apply_action({"type": "end_phase"})
	s.apply_action({"type": "ability", "unit": th.id, "ability": &"lockpick", "cell": Vector2i(4, 2)})
	ok(s.loot_gold == 60 + 150 and s.terrain_at(Vector2i(4, 2)).id == &"plain", "lockpick opens the chest for gold")
	var w := WorldState.new_game()
	var g := w.gold
	w.apply_battle_result({}, {"won": false, "units": [], "loot_gold": 75})
	ok(w.gold == g + 75, "loot gold lands in the world purse")


func _test_ai() -> void:
	# A healer with nothing to hit heals its hurt friend.
	var s := make([[0, "warrior", Vector2i(0, 0)], [1, "mage", Vector2i(9, 5), ["heal"]], [1, "warrior", Vector2i(10, 5)]])
	unit(s, 0).stats["hp"] = 99
	unit(s, 0).hp = 99
	s.apply_action({"type": "end_phase"})
	var ally := unit(s, 2)
	ally.hp = 4
	var plan := EnemyAI.plan(s, unit(s, 1))
	ok(str(plan["action"].get("ability", "")) == "heal", "AI heals a hurt ally")
	# A mage picks Fireball on a cluster.
	s = make([[0, "warrior", Vector2i(4, 3)], [0, "warrior", Vector2i(5, 3)], [0, "warrior", Vector2i(4, 4)],
		[1, "mage", Vector2i(6, 5), ["fireball"]]])
	s.apply_action({"type": "end_phase"})
	plan = EnemyAI.plan(s, unit(s, 3))
	ok(str(plan["action"].get("ability", "")) == "fireball", "AI fireballs a cluster")
	# Canto: the rider retreats after attacking.
	s = make([[0, "archer", Vector2i(3, 3)], [0, "warrior", Vector2i(1, 1)], [1, "cavalry", Vector2i(6, 3), ["canto"]]])
	s.apply_action({"type": "end_phase"})
	var cav := unit(s, 2)
	cav.stats["hp"] = 99
	cav.hp = 99
	var results := EnemyAI.run_unit(s, cav)
	var all_ok := true
	for r in results:
		all_ok = all_ok and r.get("ok", false)
	ok(all_ok and cav.done, "AI turn with canto completes")
