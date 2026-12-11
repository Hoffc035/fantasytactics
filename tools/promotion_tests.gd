extends RefCounted
## Checks promotion (classes, records, level caps, XP curve) and every promoted class's
## signature ability in small hand-built battles. Run by tools/smoke_test.gd.

var _check: Callable
var checks := 0
var _row := "............"


func run(check: Callable) -> void:
	_check = check
	_test_data()
	_test_promotion_record()
	_test_enemy_stats()
	_test_blood_rage_and_bloodthirst()
	_test_taunt()
	_test_light_mage()
	_test_dark_mage()
	_test_sniper_and_scout()
	_test_sentinel_and_dragoon()
	_test_dragon_rider_and_horse_archer()
	_test_assassin_and_samurai()
	_test_ai_promoted_battle()
	print("promotion checks run: %d" % checks)


func ok(cond: bool, what: String) -> void:
	checks += 1
	_check.call(cond, "promotion: " + what)


## units: [[team, class, Vector2i, level]]
func make(units: Array, rows: Array = []) -> BattleState:
	if rows.is_empty():
		for i in range(8):
			rows.append(_row)
	var m := {"id": "t", "name": "t", "rows": rows, "player_units": [], "enemy_units": []}
	for e in units:
		var entry := {"class": e[1], "pos": [e[2].x, e[2].y], "level": e[3] if e.size() > 3 else 20}
		if int(e[0]) == 0:
			m["player_units"].append(entry)
		else:
			entry["ai"] = "aggressive"
			m["enemy_units"].append(entry)
	return BattleState.from_map(m, [], 0, 42)


## First unit of class `cid` (player units are added before enemies, so list order differs).
func by(s: BattleState, cid: String, team: int = -1) -> BattleUnit:
	for u in s.units:
		if String(u.cls.id) == cid and (team < 0 or u.team == team):
			return u
	return null


func sure_hit(u: BattleUnit) -> void:
	u.stats["skl"] = 200
	u.stats["lck"] = 0


func _test_data() -> void:
	var tier1 := 0
	for id in GameData.classes:
		var c: UnitClassDef = GameData.classes[id]
		ok(c.skill_tree != null, "%s has a skill tree" % id)
		if c.tier == 1:
			tier1 += 1
			ok(c.promotes_to.size() == 2, "%s has two promotions" % id)
		else:
			ok(c.base_class() != null and c.base_class().tier == c.tier - 1, "%s promotes from a tier %d class" % [id, c.tier - 1])
			ok(not c.abilities.is_empty(), "%s has a signature ability" % id)
			ok(c.skill_tree.nodes.size() == 6, "%s tree has 6 nodes" % id)
			for a in c.abilities:
				ok(not Abilities.def(a).is_empty(), "%s signature %s defined" % [id, a])
			for n in c.skill_tree.nodes:
				if n.ability != &"":
					ok(not Abilities.def(n.ability).is_empty(), "%s tree ability %s defined" % [id, n.ability])
		ok(not c.weapon_data().is_empty(), "%s weapon" % id)
	ok(tier1 == 6 and GameData.class_order.size() == 6, "six recruitable base classes")
	ok(GameData.classes.size() == 18, "eighteen classes")


func _test_promotion_record() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var r := UnitRecord.create(&"archer", "Wren", 19, rng)
	ok(r.promote_block_reason(&"sniper") != "", "can't promote below level 20")
	ok(not r.promote(&"sniper"), "promote refused below level 20")
	ok(r.promote_block_reason(&"horse_archer") != "", "archer can't become a horse archer")
	r.skill_points = 30
	ok(r.skill_tree().unlock(r, &"archer.0.0.0"), "learn a base skill")
	r.add_xp(500, rng)
	ok(r.level == 20 and r.max_level() == 20, "tier 1 stops at level 20")
	ok(r.xp_to_next() == 100, "XP per level is flat up to 20")
	var before := r.stats.duplicate()
	var sp := r.skill_points
	ok(r.promote(&"sniper"), "promote at level 20")
	ok(r.class_id == &"sniper" and r.level == 20, "class changes, level kept")
	ok(int(r.stats["str"]) == mini(int(before["str"]) + 3, r.cls().cap("str")), "promotion bonus added")
	ok(r.skill_points == sp + 2, "promotion skill points")
	ok(r.unlocked.has("archer.0.0.0") and r.skill_trees().size() == 2, "base tree kept, promoted tree added")
	ok(int(r.effective_stats()["skl"]) == int(r.stats["skl"]) + 3, "base tree bonus still applies")
	ok(r.tree_for(&"sniper.0.0.0") != null and r.tree_for(&"archer.1.0.0") != null, "tree_for finds both trees")
	ok(r.skill_trees()[1].unlock_block_reason(r, &"sniper.0.0.0") == "Needs level 25", "promoted tree tier 1 needs level 25")
	r.add_xp(100, rng)
	ok(r.level == 21 and r.xp_to_next() == 105, "XP per level rises after 20")
	for i in range(80):
		r.add_xp(300, rng)
	ok(r.level == 50 and r.max_level() == 50, "tier 2 stops at level 50 (tier 3 unlocks there)")
	for k in UnitClassDef.STAT_KEYS:
		ok(int(r.stats[k]) <= r.cls().cap(k), "stat %s within cap" % k)
	ok(r.skill_trees()[1].unlock(r, &"sniper.0.0.1") and r.skill_trees()[1].unlock(r, &"sniper.0.1.0")
		and r.skill_trees()[1].unlock(r, &"sniper.0.2.0"), "learn the promoted tree")
	ok(r.abilities().has(&"pinning_shot") and r.abilities().has(&"headshot"), "promoted tree abilities")
	# Save round trip keeps the class.
	var back := UnitRecord.from_dict(r.to_dict())
	ok(back.class_id == &"sniper" and back.level == 50, "save round trip keeps the promotion")
	# Creating a promoted unit directly goes through its base class.
	var e := UnitRecord.create(&"samurai", "Kenji", 25, rng)
	ok(e.class_id == &"samurai" and e.level == 25, "create a promoted unit directly")
	var e1 := UnitRecord.create(&"samurai", "Low", 1, rng)
	ok(e1.class_id == &"samurai" and int(e1.stats["hp"]) > 0, "low-level promoted unit (test maps)")


func _test_enemy_stats() -> void:
	for id in GameData.classes:
		var c: UnitClassDef = GameData.classes[id]
		if c.tier < 2:
			continue
		var base := c.base_class().stats_at_level(20)
		var promo := c.stats_at_level(20)
		ok(int(promo["hp"]) >= int(base["hp"]), "%s at 20 keeps base HP" % id)
		var gain := 0
		for k in UnitClassDef.STAT_KEYS:
			gain += int(promo[k]) - int(base[k])
		ok(gain > 0, "%s promotion is a net gain" % id)
		ok(int(c.stats_at_level(40)["hp"]) > int(promo["hp"]), "%s grows after promotion" % id)


func _test_blood_rage_and_bloodthirst() -> void:
	var s := make([[0, "berserker", Vector2i(2, 2)], [1, "spearman", Vector2i(3, 2)]])
	var b := by(s, "berserker")
	var t := by(s, "spearman")
	var full := int(Combat.strike(s, b, t, t.pos)["dmg"])
	b.hp = b.max_hp() / 3
	var hurt: Dictionary = Combat.strike(s, b, t, t.pos)
	ok(int(hurt["dmg"]) == full + 4, "Blood Rage +4 damage when hurt")
	b.extra_abilities.append(&"bloodthirst")
	b.refresh_abilities()
	sure_hit(b)
	t.hp = 999
	t.stats["hp"] = 999
	var hp0 := b.hp
	s._do_attack(b, t, {})
	ok(b.hp > hp0 or not b.is_alive(), "Bloodthirst heals on hits")


func _test_taunt() -> void:
	var s := make([[0, "ironclad", Vector2i(3, 2)], [0, "mage", Vector2i(2, 4)], [1, "warrior", Vector2i(4, 3)],
		[1, "archer", Vector2i(9, 7)]])
	var ic := by(s, "ironclad")
	var mage := by(s, "mage")
	var w := by(s, "warrior")
	var tg := Abilities.targets(s, ic, &"taunt", ic.pos)
	ok(tg["cells"].size() == 1, "taunt targets its own hex when foes are near")
	var res := s.apply_action({"type": "ability", "unit": ic.id, "ability": &"taunt", "cell": ic.pos})
	ok(res.get("ok", false) and w.has_status("taunted"), "taunt applies")
	ok(not by(s, "archer").has_status("taunted"), "far enemies are not taunted")
	s.apply_action({"type": "end_phase"})
	ok(w.has_status("taunted"), "taunt lasts into the enemy turn")
	# Standing next to both, the warrior may only hit the Ironclad.
	w.pos = Vector2i(3, 3)
	mage.pos = Vector2i(2, 3)
	var targets := s.targets_from(w, w.pos)
	ok(targets.size() == 1 and targets[0] == ic, "taunted unit can only attack the taunter in reach")
	var plan := EnemyAI.plan(s, w)
	ok(int(plan["target"]) == ic.id, "AI goes for the taunter")


func _test_light_mage() -> void:
	var s := make([[0, "light_mage", Vector2i(2, 2)], [0, "warrior", Vector2i(5, 2)], [0, "spearman", Vector2i(3, 2)],
		[1, "mage", Vector2i(10, 7)]])
	var lm := by(s, "light_mage")
	var w := by(s, "warrior")
	var sp := by(s, "spearman")
	w.hp = 5
	ok(Abilities.targets(s, lm, &"mend", lm.pos)["units"].has(w), "Mend reaches 3 hexes")
	var res := s.apply_action({"type": "ability", "unit": lm.id, "ability": &"mend", "targets": [w.id]})
	ok(res.get("ok", false) and w.hp > 5 + 11, "Mend heals 12 + Mag/2")
	var foe := by(s, "mage")
	var with_aura := int(Combat.strike(s, foe, sp, sp.pos)["dmg"])
	lm.pos = Vector2i(8, 7)
	var without := int(Combat.strike(s, foe, sp, sp.pos)["dmg"])
	ok(with_aura == maxi(0, without - 3), "Sanctuary gives adjacent allies +3 Res")
	lm.pos = Vector2i(2, 2)
	s.add_status(sp, "poison", 3, {"damage": 3})
	s.apply_action({"type": "end_phase"})
	s.apply_action({"type": "end_phase"})
	ok(not sp.has_status("poison"), "Sanctuary cures poison at turn start")


func _test_dark_mage() -> void:
	var s := make([[0, "dark_mage", Vector2i(2, 2)], [1, "warrior", Vector2i(5, 2)]])
	var dm := by(s, "dark_mage")
	var w := by(s, "warrior")
	ok(dm.range_max() == 3 and s.targets_from(dm, dm.pos).has(w), "Dark Mage range 3")
	var plain: Dictionary = Combat.strike(s, dm, w, w.pos, {"initiator": true})
	var fire: Dictionary = Combat.strike(s, dm, w, w.pos, Abilities.attack_opts(&"fire_spell").merged({"initiator": true}))
	var thunder: Dictionary = Combat.strike(s, dm, w, w.pos, Abilities.attack_opts(&"thunder_spell").merged({"initiator": true}))
	ok(int(fire["dmg"]) == int(plain["dmg"]) + 3, "Fire +3 damage")
	ok(int(thunder["crit"]) == mini(100, int(plain["crit"]) + 15) or int(plain["crit"]) + 15 <= 0, "Thunder +15 crit")
	sure_hit(dm)
	w.stats["hp"] = 999
	w.hp = 999
	var mv := w.move()
	s.apply_action({"type": "ability", "unit": dm.id, "ability": &"ice_spell", "targets": [w.id]})
	ok(w.has_status("chilled") and w.move() == mv - 2, "Ice slows by 2")
	s.apply_action({"type": "end_phase"})
	ok(w.has_status("chilled"), "chill lasts through the enemy turn")
	s.apply_action({"type": "end_phase"})
	ok(not w.has_status("chilled"), "chill wears off")


func _test_sniper_and_scout() -> void:
	var s := make([[0, "sniper", Vector2i(1, 2)], [1, "mage", Vector2i(5, 2)], [0, "scout", Vector2i(1, 5)],
		[1, "warrior", Vector2i(9, 5)]])
	var sn := by(s, "sniper")
	var mage := by(s, "mage")
	var sc := by(s, "scout")
	var war := by(s, "warrior")
	ok(s.targets_from(sn, sn.pos).has(mage), "Sniper hits at range 4")
	ok(not s.targets_from(sn, Vector2i(4, 2)).has(mage), "Sniper can't hit adjacent")
	var still: Dictionary = Combat.strike(s, sn, mage, mage.pos, {"initiator": true, "att_pos": sn.pos})
	var moved: Dictionary = Combat.strike(s, sn, mage, mage.pos, {"initiator": true, "att_pos": Vector2i(2, 2)})
	ok(int(still["dmg"]) == int(moved["dmg"]) + 3, "Steady Shot +3 damage when unmoved")
	ok(Combat.is_effective(sn, by(s, "sniper")) == false, "bows aren't effective vs foot")
	# Scout: hidden from 3+ hexes until it attacks.
	ok(s.is_hidden_from(sc, war.pos), "Scout hidden from far away")
	ok(not s.is_hidden_from(sc, Vector2i(3, 5)), "Scout visible from 2 hexes")
	sc.revealed = true
	ok(not s.is_hidden_from(sc, war.pos), "Scout revealed after attacking")
	ok(sc.has_trait("pass") and sc.move() == 7, "Scout moves 7 and slips past enemies")


func _test_sentinel_and_dragoon() -> void:
	var s := make([[0, "sentinel", Vector2i(5, 3)], [1, "cavalry", Vector2i(2, 3)], [0, "dragoon", Vector2i(9, 6)]])
	var cav := by(s, "cavalry")
	var dest: Dictionary = s.reachable(cav)["dest"]
	ok(dest.has(Vector2i(4, 3)), "enemy can step next to the Sentinel")
	var straight := HexGrid.distance(cav.pos, Vector2i(7, 3))
	ok(int(dest.get(Vector2i(7, 3), 99)) > straight, "Hold the Line: it can't walk through the Sentinel's reach")
	var dg := by(s, "dragoon")
	ok(dg.range_min() == 1 and dg.range_max() == 2, "Dragoon range 1-2")
	var cells: Array = Abilities.targets(s, dg, &"leap", dg.pos)["cells"]
	ok(cells.has(Vector2i(9, 3)) and not cells.has(Vector2i(9, 2)), "Leap up to 3 hexes")
	s.apply_action({"type": "ability", "unit": dg.id, "ability": &"leap", "cell": Vector2i(7, 4)})
	ok(dg.pos == Vector2i(7, 4) and dg.has_status("leaping") and dg.uses_left(&"leap") == 1, "Leap moves and empowers")
	s.apply_action({"type": "undo_move", "unit": dg.id})
	ok(not dg.has_status("leaping") and dg.uses_left(&"leap") == 2, "undoing a Leap refunds it")


func _test_dragon_rider_and_horse_archer() -> void:
	var rows := ["....^^......", "....^^......", "....rr......", "............", "....ff......", "............"]
	var s := make([[0, "dragon_rider", Vector2i(2, 1)], [1, "archer", Vector2i(9, 3)], [0, "horse_archer", Vector2i(1, 4)],
		[1, "spearman", Vector2i(6, 5)]], rows)
	var dr := by(s, "dragon_rider")
	var arch := by(s, "archer")
	var dest: Dictionary = s.reachable(dr)["dest"]
	ok(dest.has(Vector2i(5, 1)) and dest.has(Vector2i(8, 1)), "Dragon Rider flies over mountains")
	ok(Combat.is_effective(arch, dr), "bows are effective vs fliers")
	ok(not Combat.is_effective(by(s, "spearman"), dr), "lances are not effective vs fliers")
	dr.pos = Vector2i(4, 0)
	var on_mtn: Dictionary = Combat.strike(s, arch, dr, Vector2i(4, 0))
	var on_plain: Dictionary = Combat.strike(s, arch, dr, Vector2i(2, 3))
	ok(on_mtn["dmg"] == on_plain["dmg"] and on_mtn["hit"] == on_plain["hit"], "fliers get no terrain cover")
	dr.pos = Vector2i(7, 3)
	var breath := Abilities.attack_opts(&"dragon_breath")
	var b: Dictionary = Combat.strike(s, dr, arch, arch.pos, breath)
	var expected := maxi(0, dr.stat("str") + int(dr.weapon()["might"]) - arch.stat("res"))
	ok(int(b["dmg"]) == expected, "Dragon Breath hits Res")
	ok(Abilities.targets(s, dr, &"dragon_breath", dr.pos)["units"].has(arch), "Breath reaches range 2")
	# Horse Archer: Hit and Run gives full movement back.
	var ha := by(s, "horse_archer")
	ha.pos = Vector2i(4, 5)
	ha.turn_start_pos = Vector2i(1, 4)
	ha.moved = true
	ha.move_spent = 5
	sure_hit(ha)
	var sp := by(s, "spearman")
	sp.stats["hp"] = 999
	sp.hp = 999
	var res := s.apply_action({"type": "attack", "unit": ha.id, "target": sp.id})
	ok(res.get("canto", false) and ha.canto_move == ha.cls.move, "Hit and Run: full move after attacking")


func _test_assassin_and_samurai() -> void:
	var s := make([[0, "assassin", Vector2i(2, 2)], [1, "mage", Vector2i(3, 2), 1], [1, "archer", Vector2i(6, 2), 1],
		[0, "samurai", Vector2i(2, 6)], [1, "warrior", Vector2i(3, 6)]])
	var a := by(s, "assassin")
	var m := by(s, "mage")
	sure_hit(a)
	m.hp = 1
	var res := s.apply_action({"type": "attack", "unit": a.id, "target": m.id})
	ok(res.get("killed", false) and a.has_status("vanished"), "Vanish after a kill")
	s.apply_action({"type": "end_phase"})
	ok(a.has_status("vanished") and s.is_hidden_from(a, Vector2i(3, 2)), "vanished through the enemy turn")
	ok(not s.targets_from(by(s, "archer"), Vector2i(4, 2)).has(a), "enemies can't target a vanished unit")
	s.apply_action({"type": "end_phase"})
	s.apply_action({"type": "end_phase"})
	ok(not a.has_status("vanished"), "Vanish wears off")
	var sam := by(s, "samurai")
	var w := by(s, "warrior")
	var f := Combat.forecast(s, w, sam, w.pos)
	ok(f["vantage"], "Counter Stance strikes first")
	var plain := Combat.strike(s, sam, w, w.pos, {"initiator": true})
	ok(int((f["def"] as Dictionary).get("crit", 0)) >= mini(100, int(plain["crit"]) + 15) or int(plain["crit"]) + 15 <= 0, "Counter Stance +15 crit on counters")
	ok(Combat.triangle(sam.weapon(), w.weapon()) == 1, "katana beats axes")


func _test_ai_promoted_battle() -> void:
	# Every promoted class plays a few AI turns without errors.
	var ids: Array[String] = []
	for id in GameData.all_class_order:
		if GameData.classes[StringName(id)].tier > 1:
			ids.append(id)
	var rows := ["............", "....f.......", "..^....f....", "............", "....r..f....", "............", "...f....^...", "............"]
	var units: Array = []
	for i in range(6):
		units.append([0, ids[i], Vector2i(1, i + 1), 25])
		units.append([1, ids[i + 6], Vector2i(10, i + 1), 25])
	var s := make(units, rows)
	var errors := 0
	for _t in range(10):
		if s.winner >= 0:
			break
		for u in s.units_of(s.phase_team):
			if s.winner >= 0:
				break
			if u.done:
				continue
			for r in EnemyAI.run_unit(s, u):
				if not r.get("ok", false):
					errors += 1
		if s.winner < 0:
			s.apply_action({"type": "end_phase"})
	ok(errors == 0, "AI plays every promoted class without invalid actions")
