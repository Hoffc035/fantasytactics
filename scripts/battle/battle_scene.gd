extends Control
## Battle screen: wires player input and the enemy AI to BattleState, and builds the
## side panel UI in code (placeholder UI; swap for designed scenes later).
##
## Controls: left-click a blue unit to see its range, left-click a blue cell to move,
## then pick Attack, an ability, or Wait. Right-click (or Esc) cancels / undoes the move.

enum Mode { IDLE, SELECTED, MENU, TARGETING, ABILITY, CANTO, BUSY, OVER }

const STEP_TIME := 0.07   ## seconds per hex when a unit walks
const AI_PAUSE := 0.35

var state: BattleState
var mode: Mode = Mode.IDLE
var selected: BattleUnit = null
var reach: Dictionary = {}
var show_danger := false
var ability: StringName = &""   ## active ability being aimed (Mode.ABILITY)
var chosen: Array = []          ## unit targets picked so far (Volley picks two)

var board: BoardView
var title_label: Label
var turn_label: Label
var info_label: RichTextLabel
var forecast_label: RichTextLabel
var action_box: VBoxContainer
var log_label: RichTextLabel
var end_turn_btn: Button
var danger_btn: Button
var over_panel: PanelContainer
var over_label: RichTextLabel


func _ready() -> void:
	state = Session.build_battle()
	state.log_added.connect(_on_log)
	_build_ui()
	board.state = state
	title_label.text = state.map_name
	var map: Dictionary = GameData.maps.get(state.map_id, {})
	_on_log("[i]%s[/i]" % str(map.get("description", "")))
	if str(Session.pending_battle.get("challenge_id", "")) == "":
		_on_log("Test map: preset units, progress is not saved.")
	_refresh()


# --- UI construction ---------------------------------------------------------

func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.11, 0.13, 0.17)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var root := HBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	board = BoardView.new()
	board.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board.cell_clicked.connect(_on_cell_clicked)
	board.cell_hovered.connect(_on_cell_hovered)
	root.add_child(board)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(320, 0)
	root.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	panel.add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	margin.add_child(v)

	title_label = Label.new()
	title_label.add_theme_font_size_override("font_size", 22)
	v.add_child(title_label)
	turn_label = Label.new()
	v.add_child(turn_label)
	v.add_child(HSeparator.new())

	info_label = _rich(140)
	v.add_child(info_label)
	forecast_label = _rich(120)
	v.add_child(forecast_label)

	action_box = VBoxContainer.new()
	v.add_child(action_box)

	log_label = _rich(0)
	log_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_label.scroll_following = true
	v.add_child(log_label)

	var row := HBoxContainer.new()
	v.add_child(row)
	danger_btn = Button.new()
	danger_btn.text = "Enemy range"
	danger_btn.toggle_mode = true
	danger_btn.toggled.connect(_on_danger_toggled)
	danger_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(danger_btn)
	end_turn_btn = Button.new()
	end_turn_btn.text = "End turn"
	end_turn_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	end_turn_btn.pressed.connect(_end_player_phase)
	row.add_child(end_turn_btn)
	var back := Button.new()
	back.text = "Retreat to world map"
	back.pressed.connect(func(): Session.finish_battle({}))
	v.add_child(back)

	over_panel = PanelContainer.new()
	over_panel.set_anchors_preset(Control.PRESET_CENTER)
	over_panel.custom_minimum_size = Vector2(420, 260)
	over_panel.position = Vector2(-210, -130)
	over_panel.visible = false
	add_child(over_panel)
	var ov := VBoxContainer.new()
	over_panel.add_child(ov)
	over_label = _rich(200)
	ov.add_child(over_label)
	var cont := Button.new()
	cont.text = "Return to world map"
	cont.pressed.connect(func(): Session.finish_battle(state.result()))
	ov.add_child(cont)


func _on_danger_toggled(on: bool) -> void:
	show_danger = on
	_refresh()


func _rich(min_h: int) -> RichTextLabel:
	var l := RichTextLabel.new()
	l.bbcode_enabled = true
	l.fit_content = min_h > 0
	l.custom_minimum_size = Vector2(0, min_h)
	l.scroll_active = min_h == 0
	return l


func _set_actions(buttons: Array) -> void:
	for c in action_box.get_children():
		c.queue_free()
	for b in buttons:
		var btn := Button.new()
		btn.text = b[0]
		btn.pressed.connect(b[1])
		action_box.add_child(btn)


# --- Input -------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_cancel()


func _on_cell_clicked(cell: Vector2i, button: int) -> void:
	if button == MOUSE_BUTTON_RIGHT:
		_cancel()
		return
	if not state.in_bounds(cell):
		return
	match mode:
		Mode.IDLE:
			var u := state.unit_at(cell)
			if u and u.team == BattleState.PLAYER_TEAM and not u.done:
				_select(u)
		Mode.SELECTED:
			var u := state.unit_at(cell)
			if reach["dest"].has(cell):
				_move_selected(cell)
			elif u and u.team == BattleState.PLAYER_TEAM and not u.done and u != selected:
				_select(u)
			else:
				_deselect()
		Mode.TARGETING:
			var t := state.unit_at(cell)
			if t and board.target_cells.has(cell):
				_attack(t)
		Mode.ABILITY:
			if board.target_cells.has(cell):
				_pick_ability_target(cell)
		Mode.CANTO:
			if reach["dest"].has(cell):
				_canto_move(cell)


func _on_cell_hovered(cell: Vector2i) -> void:
	_show_info(cell)
	if (mode == Mode.SELECTED or mode == Mode.CANTO) and reach["dest"].has(cell):
		board.path = Pathfinder.path_to(reach["prev"], selected.pos, cell)
		board.queue_redraw()
	elif mode == Mode.TARGETING:
		var t := state.unit_at(cell)
		if t and board.target_cells.has(cell):
			_show_forecast(selected, t)
	elif mode == Mode.ABILITY:
		var t := state.unit_at(cell)
		if t and board.target_cells.has(cell):
			_show_ability_preview(t)


func _cancel() -> void:
	match mode:
		Mode.SELECTED:
			_deselect()
		Mode.MENU:
			state.apply_action({"type": "undo_move", "unit": selected.id})
			_select(selected)
		Mode.TARGETING:
			_open_menu()
		Mode.ABILITY:
			if selected.moved:
				_open_menu()
			else:
				_select(selected)
		Mode.CANTO:
			_wait()


# --- Player flow -------------------------------------------------------------

func _select(u: BattleUnit) -> void:
	selected = u
	mode = Mode.SELECTED
	reach = state.reachable(u)
	board.clear_overlays()
	board.selected_id = u.id
	board.move_cells = reach["dest"]
	board.attack_cells = Pathfinder.attack_cells(state, u, reach["dest"])
	forecast_label.text = ""
	# Abilities used instead of moving (Blink).
	var actions: Array = []
	for ab in u.active_abilities():
		if bool(Abilities.def(ab).get("pre_move", false)) and _ability_usable(u, ab):
			actions.append([_ability_label(u, ab), _begin_ability.bind(ab)])
	_set_actions(actions)
	_refresh()


func _deselect() -> void:
	selected = null
	mode = Mode.IDLE
	board.selected_id = -1
	board.clear_overlays()
	forecast_label.text = ""
	_set_actions([])
	_refresh()


func _move_selected(cell: Vector2i) -> void:
	var from := selected.pos
	var res := state.apply_action({"type": "move", "unit": selected.id, "to": cell})
	if not res.get("ok", false):
		return
	mode = Mode.BUSY
	board.clear_overlays()
	await _animate_path(selected, res["path"], from)
	_open_menu()


func _open_menu() -> void:
	mode = Mode.MENU
	board.clear_overlays()
	board.selected_id = selected.id
	forecast_label.text = ""
	var actions: Array = []
	var targets := state.targets_from(selected, selected.pos)
	if not targets.is_empty():
		actions.append(["Attack", _begin_targeting])
	for ab in selected.active_abilities():
		if not bool(Abilities.def(ab).get("pre_move", false)) and _ability_usable(selected, ab):
			actions.append([_ability_label(selected, ab), _begin_ability.bind(ab)])
	actions.append(["Wait", _wait])
	actions.append(["Cancel move", _cancel])
	_set_actions(actions)
	_refresh()


func _begin_targeting() -> void:
	mode = Mode.TARGETING
	board.target_cells = {}
	for t in state.targets_from(selected, selected.pos):
		board.target_cells[t.pos] = true
	board.attack_cells = {}
	for q in HexGrid.ring_range(selected.pos, selected.range_min(), selected.range_max()):
		if state.in_bounds(q) and not board.target_cells.has(q):
			board.attack_cells[q] = true
	forecast_label.text = "[color=#ffd75e]Pick a target (right-click to go back).[/color]"
	_set_actions([["Back", _open_menu]])
	board.queue_redraw()


func _wait() -> void:
	state.apply_action({"type": "wait", "unit": selected.id})
	_after_player_action()


func _attack(t: BattleUnit) -> void:
	var u := selected
	mode = Mode.BUSY
	_set_actions([])
	board.clear_overlays()
	var res := state.apply_action({"type": "attack", "unit": u.id, "target": t.id})
	await _show_combat(res)
	_after_offense(u, res)


# --- Abilities ---------------------------------------------------------------

func _ability_usable(u: BattleUnit, ab: StringName) -> bool:
	if Abilities.block_reason(state, u, ab) != "":
		return false
	var tg := Abilities.targets(state, u, ab, u.pos)
	return not (tg["units"].is_empty() and tg["cells"].is_empty())


func _ability_label(u: BattleUnit, ab: StringName) -> String:
	var left := u.uses_left(ab)
	return Abilities.display_name(ab) + ("  (%d left)" % left if left > 0 else "")


func _begin_ability(ab: StringName) -> void:
	ability = ab
	chosen = []
	mode = Mode.ABILITY
	_mark_ability_targets()
	var verb := "a hex" if Abilities.targets_cells(ab) else ("up to %d targets" % Abilities.target_count(ab) if Abilities.target_count(ab) > 1 else "a target")
	forecast_label.text = "[b]%s[/b]: %s\n[color=#ffd75e]Pick %s (right-click to go back).[/color]" % [
		Abilities.display_name(ab), Abilities.description(ab), verb]
	_set_actions([["Back", _cancel]])


func _mark_ability_targets() -> void:
	board.clear_overlays()
	board.selected_id = selected.id
	var tg := Abilities.targets(state, selected, ability, selected.pos)
	for t in tg["units"]:
		if not chosen.has(t):
			board.target_cells[t.pos] = true
	for c in tg["cells"]:
		board.target_cells[c] = true
	var rng := Abilities.range_of(selected, ability)
	if Abilities.effect(ability) != "teleport":
		for q in HexGrid.ring_range(selected.pos, rng.x, rng.y):
			if state.in_bounds(q) and not board.target_cells.has(q):
				board.attack_cells[q] = true
	board.queue_redraw()


func _pick_ability_target(cell: Vector2i) -> void:
	if Abilities.targets_cells(ability):
		_fire_ability({"cell": cell})
		return
	var t := state.unit_at(cell)
	if t == null or chosen.has(t):
		return
	chosen.append(t)
	var remaining := 0
	for o in Abilities.targets(state, selected, ability, selected.pos)["units"]:
		if not chosen.has(o):
			remaining += 1
	if chosen.size() >= Abilities.target_count(ability) or remaining == 0:
		_fire_ability({})
		return
	_mark_ability_targets()
	forecast_label.text = "[b]%s[/b]: %d of %d picked. Pick another, or fire now." % [
		Abilities.display_name(ability), chosen.size(), Abilities.target_count(ability)]
	_set_actions([["Fire now", _fire_ability.bind({})], ["Back", _cancel]])


func _fire_ability(extra: Dictionary) -> void:
	var u := selected
	var action := {"type": "ability", "unit": u.id, "ability": ability}
	var ids: Array = []
	for t in chosen:
		ids.append(t.id)
	action["targets"] = ids
	action["cell"] = extra.get("cell", Vector2i(-1, -1))
	var from := u.pos
	var res := state.apply_action(action)
	if not res.get("ok", false):
		_on_log("[color=#ff7d7d]%s[/color]" % res.get("error", "Can't do that"))
		return
	mode = Mode.BUSY
	_set_actions([])
	board.clear_overlays()
	if res.get("teleport", false):
		board.add_float(from, "Blink", Color(0.7, 0.85, 1.0))
		_refresh()
		await get_tree().create_timer(0.25).timeout
		_open_menu()
		return
	await _show_combat(res)
	_after_offense(u, res)


func _show_ability_preview(t: BattleUnit) -> void:
	match Abilities.effect(ability):
		"attack":
			_show_forecast(selected, t, Abilities.attack_opts(ability))
		"heal":
			var d := Abilities.def(ability)
			var amount := int(d.get("base", 8)) + selected.stat(str(d.get("stat", "mag"))) * int(d.get("stat_pct", 50)) / 100
			forecast_label.text = "[b]Heal[/b] %s: +%d HP (%d/%d)" % [t.display_name, mini(amount, t.max_hp() - t.hp), t.hp, t.max_hp()]
		"steal":
			forecast_label.text = "[b]Steal[/b] from %s: +%d gold, and it can't attack or counter until its turn ends." % [
				t.display_name, int(Abilities.def(ability).get("gold", 0))]
		"rescue":
			forecast_label.text = "[b]Rescue[/b] %s: carry it until you Drop it." % t.display_name


## After an attack or ability: Rampage frees the unit again, Canto lets it move on.
func _after_offense(u: BattleUnit, res: Dictionary) -> void:
	if _check_over():
		return
	if res.get("refresh", false) and u.is_on_map():
		_deselect()
		_select(u)
		return
	if res.get("canto", false) and u.is_on_map():
		selected = u
		mode = Mode.CANTO
		reach = state.reachable(u)
		board.clear_overlays()
		board.selected_id = u.id
		board.move_cells = reach["dest"]
		forecast_label.text = "[color=#ffd75e]Canto: move %d more (right-click to stay).[/color]" % u.canto_move
		_set_actions([["Wait", _wait]])
		_refresh()
		return
	_after_player_action()


func _canto_move(cell: Vector2i) -> void:
	var u := selected
	var from := u.pos
	var res := state.apply_action({"type": "move", "unit": u.id, "to": cell})
	if not res.get("ok", false):
		return
	mode = Mode.BUSY
	board.clear_overlays()
	_set_actions([])
	await _animate_path(u, res["path"], from)
	_after_player_action()


func _after_player_action() -> void:
	_deselect()
	if _check_over():
		return
	if state.all_done(BattleState.PLAYER_TEAM):
		_end_player_phase()


func _end_player_phase() -> void:
	if mode == Mode.BUSY or mode == Mode.OVER:
		return
	if mode == Mode.MENU and selected:
		state.apply_action({"type": "wait", "unit": selected.id})
	_deselect()
	state.apply_action({"type": "end_phase"})
	await _run_enemy_phase()


# --- Enemy phase -------------------------------------------------------------

func _run_enemy_phase() -> void:
	mode = Mode.BUSY
	end_turn_btn.disabled = true
	_refresh()
	await get_tree().create_timer(AI_PAUSE).timeout
	for u in state.units_of(BattleState.ENEMY_TEAM):
		if not u.is_on_map() or state.winner >= 0:
			continue
		await _run_enemy_unit(u)
		_refresh()
		if _check_over():
			return
	state.apply_action({"type": "end_phase"})
	end_turn_btn.disabled = false
	mode = Mode.IDLE
	_refresh()


## One enemy's turn with animation; mirrors EnemyAI.run_unit().
func _run_enemy_unit(u: BattleUnit) -> void:
	for _i in range(6):  # Rampage can grant extra actions
		if state.winner >= 0 or not u.is_on_map() or u.done:
			return
		var plan := EnemyAI.plan(state, u)
		var from := u.pos
		if plan["blink"]:
			state.apply_action({"type": "ability", "unit": u.id, "ability": u.ability_with_effect("teleport"), "cell": plan["move_to"]})
			board.add_float(from, "Blink", Color(0.7, 0.85, 1.0))
			_refresh()
			await get_tree().create_timer(0.25).timeout
		elif plan["move_to"] != u.pos:
			var res := state.apply_action({"type": "move", "unit": u.id, "to": plan["move_to"]})
			if res.get("ok", false):
				await _animate_path(u, res["path"], from)
		if plan["action"].is_empty():
			state.apply_action({"type": "wait", "unit": u.id})
			return
		board.selected_id = u.id
		var res2 := state.apply_action(plan["action"])
		await _show_combat(res2)
		board.selected_id = -1
		if not res2.get("ok", false):
			state.apply_action({"type": "wait", "unit": u.id})
			return
		if res2.get("refresh", false):
			continue
		if res2.get("canto", false):
			var c := EnemyAI.plan_canto(state, u)
			if c["move_to"] != u.pos:
				var from2 := u.pos
				var res3 := state.apply_action({"type": "move", "unit": u.id, "to": c["move_to"]})
				if res3.get("ok", false):
					await _animate_path(u, res3["path"], from2)
			else:
				state.apply_action({"type": "wait", "unit": u.id})
		return


# --- Presentation ------------------------------------------------------------

func _animate_path(u: BattleUnit, path: Array, _from: Vector2i) -> void:
	for p in path:
		board.anim_pos[u.id] = board.cell_center(p)
		board.queue_redraw()
		await get_tree().create_timer(STEP_TIME).timeout
	board.anim_pos.erase(u.id)
	board.queue_redraw()


func _show_combat(res: Dictionary) -> void:
	for e in res.get("events", []):
		if str(e.get("text", "")) in ["Guard!"]:
			board.add_float(e["cell"], e["text"], Color(str(e.get("color", "#ffffff"))))
			_refresh()
			await get_tree().create_timer(0.4).timeout
	for s in res.get("strikes", []):
		var tgt := state.unit_by_id(int(s["target"]))
		if s["hit"]:
			var txt: String = ("CRIT %d" if s["crit"] else "-%d") % s["dmg"]
			if s.get("lethal", false):
				txt = "ASSASSINATE"
			board.add_float(tgt.pos, txt, Color(1, 0.4, 0.3) if s["crit"] or s.get("lethal", false) else Color.WHITE)
		else:
			board.add_float(tgt.pos, "Miss", Color(0.7, 0.85, 1.0))
		_refresh()
		await get_tree().create_timer(0.3 if s.get("splash", false) else 0.45).timeout
		if s.get("saved", false):
			board.add_float(tgt.pos, "LAST STAND", Color(1, 0.85, 0.3))
			await get_tree().create_timer(0.45).timeout
		if s.get("poisoned", false):
			board.add_float(tgt.pos, "Poisoned", Color(0.7, 0.43, 0.9))
	for e in res.get("events", []):
		if not str(e.get("text", "")) in ["Guard!"]:
			board.add_float(e["cell"], e["text"], Color(str(e.get("color", "#ffffff"))))
			_refresh()
			await get_tree().create_timer(0.45).timeout
	for lu in res.get("level_ups", []):
		var u := state.unit_by_id(int(lu["unit"]))
		board.add_float(u.pos, "LEVEL UP!", Color(1, 0.85, 0.3))
		await get_tree().create_timer(0.6).timeout
	_refresh()


func _show_info(cell: Vector2i) -> void:
	if not state.in_bounds(cell):
		info_label.text = ""
		return
	var t := state.terrain_at(cell)
	var txt := "[b]%s[/b]  Def %+d  Avoid %+d%s\n" % [t.display_name, t.defense, t.avoid,
		("  Heal %d%%" % t.heal_pct) if t.heal_pct > 0 else ""]
	var u := state.unit_at(cell)
	if u:
		txt += _unit_text(u)
	info_label.text = txt


func _unit_text(u: BattleUnit) -> String:
	var team := "[color=#6fa0ff]Ally[/color]" if u.team == BattleState.PLAYER_TEAM else "[color=#ff6b5e]Enemy[/color]"
	var w := u.weapon()
	var txt := "[b]%s[/b] %s  %s Lv %d\n" % [u.display_name, team, u.cls.display_name, u.level]
	txt += "HP %d/%d   Mov %d   Rng %s\n" % [u.hp, u.max_hp(), u.move(),
		str(u.range_min()) if u.range_min() == u.range_max() else "%d-%d" % [u.range_min(), u.range_max()]]
	txt += "Str %d Mag %d Skl %d Spd %d\nLck %d Def %d Res %d\n" % [u.stat("str"), u.stat("mag"), u.stat("skl"),
		u.stat("spd"), u.stat("lck"), u.stat("def"), u.stat("res")]
	txt += "Weapon: %s (Mt %d Hit %d)" % [str(w.get("name", "?")), int(w.get("might", 0)), int(w.get("hit", 0))]
	if u.record:
		txt += "\nXP %d/%d" % [u.record.xp, int(GameData.rules.get("xp", {}).get("per_level", 100))]
	if not u.abilities.is_empty():
		var names: Array[String] = []
		for ab in u.abilities:
			var left := u.uses_left(ab)
			names.append(Abilities.display_name(ab) + (" (used)" if left == 0 else ""))
		txt += "\nAbilities: " + ", ".join(names)
	for st in u.statuses:
		var sd: Dictionary = GameData.statuses.get(st, {})
		txt += "\n[color=%s]%s (%d turn(s))[/color]" % [str(sd.get("color", "#ffffff")), str(sd.get("name", st)), int(u.statuses[st]["turns"])]
	if u.carrying >= 0:
		txt += "\nCarrying %s" % state.unit_by_id(u.carrying).display_name
	if u.team != BattleState.PLAYER_TEAM:
		txt += "\nAI: %s" % u.ai_mode
	return txt


func _show_forecast(att: BattleUnit, tgt: BattleUnit, opts: Dictionary = {}) -> void:
	var o := opts.duplicate()
	var header := "[b]Forecast[/b]"
	if opts.has("ability"):
		header = "[b]%s[/b]" % Abilities.display_name(opts["ability"])
	var guard := state.guard_redirect(att, tgt)
	if guard != null:
		header += "\n[color=#9fd0ff]%s will step in to guard %s.[/color]" % [guard.display_name, tgt.display_name]
		o["tgt_pos"] = tgt.pos
		tgt = guard
	var f := Combat.forecast(state, att, tgt, att.pos, o)
	var a: Dictionary = f["att"]
	var tri_txt := {1: " [color=#7dff7d](triangle +)[/color]", -1: " [color=#ff7d7d](triangle -)[/color]", 0: ""}
	var txt := header + "\n"
	txt += "%s: Dmg %d%s  Hit %d%%  Crit %d%%%s%s%s\n" % [att.display_name, a["dmg"], " x2" if int(f["att_count"]) > 1 else "",
		a["hit"], a["crit"], tri_txt[int(a["tri"])], " [color=#ffd75e](effective)[/color]" if a["effective"] else "",
		("  Kill %d%%" % a["lethal"]) if int(a["lethal"]) > 0 else ""]
	if f["counter"]:
		var d: Dictionary = f["def"]
		txt += "%s: Dmg %d%s  Hit %d%%  Crit %d%%%s%s%s\n" % [tgt.display_name, d["dmg"], " x2" if int(f["def_count"]) > 1 else "",
			d["hit"], d["crit"], tri_txt[int(d["tri"])], " [color=#ffd75e](effective)[/color]" if d["effective"] else "",
			" [color=#ffd75e](strikes first)[/color]" if f["vantage"] else ""]
	else:
		txt += "%s can't counter.\n" % tgt.display_name
	if f["poison"]:
		txt += "[color=#b46ee6]Hits poison.[/color]\n"
	if int(o.get("splash_pct", 0)) > 0 or not att.defs_with_effect("splash_on_attack").is_empty():
		txt += "Splash hits enemies next to the target.\n"
	txt += "[i]Click the target to confirm.[/i]"
	forecast_label.text = txt


func _refresh() -> void:
	var phase := "Player phase" if state.phase_team == BattleState.PLAYER_TEAM else "Enemy phase"
	turn_label.text = "Turn %d - %s" % [state.turn, phase]
	board.danger_cells = state.threat_cells(BattleState.ENEMY_TEAM) if show_danger else {}
	board.queue_redraw()


func _on_log(text: String) -> void:
	if log_label:
		log_label.append_text(text + "\n")


func _check_over() -> bool:
	if state.winner < 0:
		return false
	mode = Mode.OVER
	end_turn_btn.disabled = true
	_set_actions([])
	var won := state.winner == BattleState.PLAYER_TEAM
	var txt := "[center][font_size=28]%s[/font_size][/center]\n" % ("Victory!" if won else "Defeat")
	txt += "Turns: %d\n\n" % state.turn
	for entry in state.result()["units"]:
		var r: Dictionary = entry["record"]
		txt += "%s  Lv %d  (+%d XP)%s\n" % [r["name"], r["level"], entry["xp"], "" if entry["survived"] else "  [color=#ff7d7d]fell[/color]"]
	if str(Session.pending_battle.get("challenge_id", "")) == "":
		txt += "\n[i]Test map: nothing is saved.[/i]"
	over_label.text = txt
	over_panel.visible = true
	return true
