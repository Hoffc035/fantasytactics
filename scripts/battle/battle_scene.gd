extends Control
## Battle screen: wires player input and the enemy AI to BattleState, and builds the
## side panel UI in code (placeholder UI; swap for designed scenes later).
##
## Controls: left-click a blue unit to see its range, left-click a blue cell to move,
## then pick Attack or Wait. Right-click (or Esc) cancels / undoes the move.

enum Mode { IDLE, SELECTED, MENU, TARGETING, BUSY, OVER }

const STEP_TIME := 0.07   ## seconds per hex when a unit walks
const AI_PAUSE := 0.35

var state: BattleState
var mode: Mode = Mode.IDLE
var selected: BattleUnit = null
var reach: Dictionary = {}
var show_danger := false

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


func _on_cell_hovered(cell: Vector2i) -> void:
	_show_info(cell)
	if mode == Mode.SELECTED and reach["dest"].has(cell):
		board.path = Pathfinder.path_to(reach["prev"], selected.pos, cell)
		board.queue_redraw()
	elif mode == Mode.TARGETING:
		var t := state.unit_at(cell)
		if t and board.target_cells.has(cell):
			_show_forecast(selected, t)


func _cancel() -> void:
	match mode:
		Mode.SELECTED:
			_deselect()
		Mode.MENU:
			state.apply_action({"type": "undo_move", "unit": selected.id})
			_select(selected)
		Mode.TARGETING:
			_open_menu()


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
	_set_actions([])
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
		if not u.is_alive() or state.winner >= 0:
			continue
		var plan := EnemyAI.plan(state, u)
		var from := u.pos
		if plan["move_to"] != u.pos:
			var res := state.apply_action({"type": "move", "unit": u.id, "to": plan["move_to"]})
			if res.get("ok", false):
				await _animate_path(u, res["path"], from)
		if int(plan["target"]) >= 0:
			board.selected_id = u.id
			var res2 := state.apply_action({"type": "attack", "unit": u.id, "target": plan["target"]})
			await _show_combat(res2)
			board.selected_id = -1
		else:
			state.apply_action({"type": "wait", "unit": u.id})
		_refresh()
		if _check_over():
			return
	state.apply_action({"type": "end_phase"})
	end_turn_btn.disabled = false
	mode = Mode.IDLE
	_refresh()


# --- Presentation ------------------------------------------------------------

func _animate_path(u: BattleUnit, path: Array, _from: Vector2i) -> void:
	for p in path:
		board.anim_pos[u.id] = board.cell_center(p)
		board.queue_redraw()
		await get_tree().create_timer(STEP_TIME).timeout
	board.anim_pos.erase(u.id)
	board.queue_redraw()


func _show_combat(res: Dictionary) -> void:
	for s in res.get("strikes", []):
		var tgt := state.unit_by_id(int(s["target"]))
		if s["hit"]:
			board.add_float(tgt.pos, ("CRIT %d" if s["crit"] else "-%d") % s["dmg"], Color(1, 0.4, 0.3) if s["crit"] else Color.WHITE)
		else:
			board.add_float(tgt.pos, "Miss", Color(0.7, 0.85, 1.0))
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
	if u.team != BattleState.PLAYER_TEAM:
		txt += "\nAI: %s" % u.ai_mode
	return txt


func _show_forecast(att: BattleUnit, tgt: BattleUnit) -> void:
	var f := Combat.forecast(state, att, tgt, att.pos)
	var a: Dictionary = f["att"]
	var tri_txt := {1: " [color=#7dff7d](triangle +)[/color]", -1: " [color=#ff7d7d](triangle -)[/color]", 0: ""}
	var txt := "[b]Forecast[/b]\n"
	txt += "%s: Dmg %d%s  Hit %d%%  Crit %d%%%s%s\n" % [att.display_name, a["dmg"], " x2" if int(f["att_count"]) > 1 else "",
		a["hit"], a["crit"], tri_txt[int(a["tri"])], " [color=#ffd75e](effective)[/color]" if a["effective"] else ""]
	if f["counter"]:
		var d: Dictionary = f["def"]
		txt += "%s: Dmg %d%s  Hit %d%%  Crit %d%%%s%s\n" % [tgt.display_name, d["dmg"], " x2" if int(f["def_count"]) > 1 else "",
			d["hit"], d["crit"], tri_txt[int(d["tri"])], " [color=#ffd75e](effective)[/color]" if d["effective"] else ""]
	else:
		txt += "%s can't counter.\n" % tgt.display_name
	txt += "[i]Click the target to attack.[/i]"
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
