extends Node
## Headless smoke test. Run from the project folder:
##   godot --headless --path . res://tools/smoke_test.tscn
## Plays every map AI-vs-AI, checks the hex math, skill trees and save/load round-trip.

var failures := 0


func _ready() -> void:
	_test_hex()
	_test_data()
	for id in GameData.maps:
		_play_map(id)
	_test_progression()
	print("SMOKE TEST %s (%d failure(s))" % ["PASSED" if failures == 0 else "FAILED", failures])
	get_tree().quit(1 if failures > 0 else 0)


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		push_error("FAIL: " + what)


func _test_hex() -> void:
	for y in range(6):
		for x in range(6):
			var p := Vector2i(x, y)
			check(HexGrid.from_cube(HexGrid.to_cube(p)) == p, "cube round trip %s" % p)
			check(HexGrid.cell_at(HexGrid.center(p)) == p, "cell_at(center) %s" % p)
			for n in HexGrid.neighbors(p):
				check(HexGrid.distance(p, n) == 1, "neighbour distance %s %s" % [p, n])
	check(HexGrid.within(Vector2i(3, 3), 2).size() == 19, "within radius 2 has 19 cells")
	check(HexGrid.distance(Vector2i(0, 0), Vector2i(3, 4)) == 5, "distance (0,0)-(3,4)")


func _test_data() -> void:
	check(GameData.classes.size() == 6, "six classes")
	for id in GameData.classes:
		var c: UnitClassDef = GameData.classes[id]
		check(c.skill_tree != null and c.skill_tree.nodes.size() == 12, "%s skill tree loaded" % id)
		check(not c.weapon_data().is_empty(), "%s weapon" % id)
	check(GameData.challenges.size() >= 4, "challenges")


func _play_map(id: String) -> void:
	var s := BattleState.from_map(GameData.maps[id], [], 0, 1234)
	var guard := 0
	while s.winner < 0 and s.turn <= 40 and guard < 5000:
		guard += 1
		var team := s.phase_team
		for u in s.units_of(team):
			if s.winner >= 0:
				break
			if u.done:
				continue
			var mode := u.ai_mode
			if team == BattleState.PLAYER_TEAM:
				u.ai_mode = "aggressive"
			var plan := EnemyAI.plan(s, u)
			u.ai_mode = mode
			if plan["move_to"] != u.pos:
				var r := s.apply_action({"type": "move", "unit": u.id, "to": plan["move_to"]})
				check(r.get("ok", false), "%s move ok" % id)
			if int(plan["target"]) >= 0:
				var r2 := s.apply_action({"type": "attack", "unit": u.id, "target": plan["target"]})
				check(r2.get("ok", false), "%s attack ok: %s" % [id, r2.get("error", "")])
			else:
				s.apply_action({"type": "wait", "unit": u.id})
		if s.winner < 0:
			s.apply_action({"type": "end_phase"})
	for u in s.units:
		check(u.hp >= 0 and u.hp <= u.max_hp(), "%s hp in range" % id)
	print("map %-16s winner=%d turns=%d units left: players %d enemies %d" % [id, s.winner, s.turn,
		s.units_of(0).size(), s.units_of(1).size()])


func _test_progression() -> void:
	var w := WorldState.new_game()
	check(w.roster.size() == 6, "starting roster")
	var r := w.roster[0]
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var gains := r.add_xp(250, rng)
	check(r.level == 3 and gains.size() == 2 and r.skill_points == 2, "level up via XP")
	var tree := r.skill_tree()
	var first := tree.nodes[0]
	check(tree.unlock(r, first.id), "unlock tier 1 node")
	var mate := tree.nodes[1]
	check(not tree.can_unlock(r, mate.id), "exclusive pair blocks the other node")
	var eff := r.effective_stats()
	for k in first.stat_bonus:
		check(int(eff[k]) == int(r.stats[k]) + int(first.stat_bonus[k]), "stat bonus applied")
	var doc := w.to_dict()
	var w2 := WorldState.from_dict(JSON.parse_string(JSON.stringify(doc)))
	check(w2.roster.size() == 6 and w2.roster[0].level == 3 and w2.roster[0].unlocked.has(String(first.id)), "save round trip")
	# Challenge result flows back into the roster.
	var ch := GameData.challenge("bandits")
	var copies: Array = []
	for rec in w.roster:
		copies.append(UnitRecord.from_dict(rec.to_dict()))
	var s := BattleState.from_map(GameData.maps[str(ch["map"])], copies, 0, 99)
	s.winner = BattleState.PLAYER_TEAM
	s.units[0].record.xp = 42
	w.apply_battle_result(ch, s.result())
	check(w.is_cleared("bandits") and w.roster[0].xp == 42 and w.gold > 500, "battle result applied")
	check(w.is_unlocked(GameData.challenge("hold_pass")), "next challenge unlocked")
	SaveSystem.save_world(w, 99)
	var w3 := SaveSystem.load_world(99)
	check(w3 != null and w3.is_cleared("bandits"), "save to disk and load")
	SaveSystem.delete_save(99)
	# Session builds challenge battles from roster copies.
	Session.pending_battle = {"map_id": "narrow_pass", "challenge_id": "hold_pass"}
	var sb := Session.build_battle()
	check(sb.units_of(0).size() == 6 and sb.units_of(0)[0].record != Session.world.roster[0], "challenge battle uses roster copies")
	check(sb.units_of(1)[0].level == 2, "enemy_level_bonus applied")
	Session.pending_battle = {}
