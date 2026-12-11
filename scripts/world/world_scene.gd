extends Control
## World hub (placeholder for the persistent world map): roster with levels and skill
## trees, the challenge list, test maps, and save controls. UI is built in code.

var roster_box: VBoxContainer
var detail_label: RichTextLabel
var skills_box: VBoxContainer
var challenge_box: VBoxContainer
var header_label: Label
var selected_uid: String = ""


func _ready() -> void:
	_build_ui()
	if not Session.world.roster.is_empty():
		selected_uid = Session.world.roster[0].uid
	_refresh()


func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.1, 0.12, 0.16)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	add_child(margin)
	var outer := VBoxContainer.new()
	margin.add_child(outer)

	header_label = Label.new()
	header_label.add_theme_font_size_override("font_size", 24)
	outer.add_child(header_label)
	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 16)
	outer.add_child(cols)

	# Column 1: roster
	var c1 := _column(cols, "Roster", 230)
	roster_box = VBoxContainer.new()
	c1.add_child(roster_box)

	# Column 2: unit detail + skill tree
	var c2 := _column(cols, "Unit", 0)
	c2.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_label = RichTextLabel.new()
	detail_label.bbcode_enabled = true
	detail_label.fit_content = true
	c2.add_child(detail_label)
	var st := Label.new()
	st.text = "Skill tree (stub: stat boosts apply, abilities are not implemented yet)"
	st.add_theme_color_override("font_color", Color(1, 0.85, 0.4))
	c2.add_child(st)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c2.add_child(scroll)
	skills_box = VBoxContainer.new()
	skills_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(skills_box)

	# Column 3: challenges, test maps, save
	var c3 := _column(cols, "Challenges", 330)
	challenge_box = VBoxContainer.new()
	c3.add_child(challenge_box)
	c3.add_child(HSeparator.new())
	var tl := Label.new()
	tl.text = "Test maps (preset units, nothing saved)"
	c3.add_child(tl)
	for id in GameData.test_maps:
		var m: Dictionary = GameData.maps.get(id, {})
		var b := Button.new()
		b.text = str(m.get("name", id))
		b.tooltip_text = str(m.get("description", ""))
		b.pressed.connect(Session.start_test_map.bind(id))
		c3.add_child(b)
	c3.add_child(HSeparator.new())
	var save_row := HBoxContainer.new()
	c3.add_child(save_row)
	var sb := Button.new()
	sb.text = "Save"
	sb.pressed.connect(_on_save)
	save_row.add_child(sb)
	var nb := Button.new()
	nb.text = "New game (wipes save)"
	nb.pressed.connect(_on_new_game)
	save_row.add_child(nb)


func _column(parent: Control, title: String, min_w: int) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(min_w, 0)
	parent.add_child(panel)
	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 10)
	panel.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	m.add_child(v)
	var l := Label.new()
	l.text = title
	l.add_theme_font_size_override("font_size", 20)
	v.add_child(l)
	return v


func _refresh() -> void:
	var w := Session.world
	header_label.text = "World map (placeholder)   Day %d   Gold %d" % [w.world_day, w.gold]
	for c in roster_box.get_children():
		c.queue_free()
	for r in w.roster:
		var b := Button.new()
		b.text = "%s  %s  Lv %d%s" % [r.display_name, r.cls().display_name if r.cls() else "?", r.level,
			"  (%d SP)" % r.skill_points if r.skill_points > 0 else ""]
		b.toggle_mode = true
		b.button_pressed = r.uid == selected_uid
		b.pressed.connect(_on_pick_unit.bind(r.uid))
		roster_box.add_child(b)

	for c in challenge_box.get_children():
		c.queue_free()
	for ch in GameData.challenges:
		var cid := str(ch.get("id", ""))
		var b := Button.new()
		var prog: Dictionary = w.challenge_progress.get(cid, {})
		var mark := ""
		if w.is_cleared(cid):
			mark = "  [cleared, best %d turns]" % int(prog.get("best_turns", 0))
		b.text = "%s (Lv %d+)%s" % [str(ch.get("name", cid)), int(ch.get("recommended_level", 1)), mark]
		b.tooltip_text = str(ch.get("description", ""))
		b.disabled = not w.is_unlocked(ch)
		b.pressed.connect(Session.start_challenge.bind(cid))
		challenge_box.add_child(b)
	if not Session.last_result.is_empty():
		var res := Session.last_result
		var l := Label.new()
		l.text = "Last battle: %s in %d turns" % ["won" if res.get("won", false) else "lost", int(res.get("turns", 0))]
		challenge_box.add_child(l)
	_refresh_unit()


func _refresh_unit() -> void:
	for c in skills_box.get_children():
		c.queue_free()
	var r := Session.world.find_unit(selected_uid)
	if r == null:
		detail_label.text = ""
		return
	var c := r.cls()
	var eff := r.effective_stats()
	var per_level: int = int(GameData.rules.get("xp", {}).get("per_level", 100))
	var txt := "[b]%s[/b] - %s, level %d   XP %d/%d   Skill points %d\n" % [r.display_name, c.display_name, r.level, r.xp, per_level, r.skill_points]
	txt += "[i]%s[/i]\n" % c.description
	var parts: Array[String] = []
	for k in UnitClassDef.STAT_KEYS:
		var bonus := int(eff.get(k, 0)) - int(r.stats.get(k, 0))
		parts.append("%s %d%s" % [UnitClassDef.STAT_NAMES[k], int(eff.get(k, 0)), (" [color=#7dff7d](+%d)[/color]" % bonus) if bonus > 0 else ""])
	txt += "  ".join(parts) + "\n"
	txt += "Move %d (%s)   Weapon %s   Battles %d   Kills %d" % [c.move + r.move_bonus(), c.move_type, str(c.weapon_data().get("name", c.weapon)), r.battles, r.kills]
	var abil := r.abilities()
	if not abil.is_empty():
		txt += "\nAbilities: " + ", ".join(abil)
	detail_label.text = txt

	var tree := r.skill_tree()
	if tree == null:
		return
	for b in range(tree.branch_names.size()):
		var bl := Label.new()
		bl.text = tree.branch_names[b]
		bl.add_theme_font_size_override("font_size", 17)
		skills_box.add_child(bl)
		for n in tree.nodes:
			if n.branch != b:
				continue
			var btn := Button.new()
			var learned := r.unlocked.has(String(n.id))
			var why := tree.unlock_block_reason(r, n.id)
			btn.text = "T%d  %s%s - %s  [%d SP, Lv %d]" % [n.tier + 1, "* " if learned else "", n.display_name, n.description, n.cost, n.required_level]
			btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			btn.disabled = learned or why != ""
			btn.tooltip_text = "Learned" if learned else (why if why != "" else "Click to learn")
			btn.pressed.connect(_on_unlock.bind(String(n.id)))
			skills_box.add_child(btn)


func _on_pick_unit(uid: String) -> void:
	selected_uid = uid
	_refresh()


func _on_unlock(node_id: String) -> void:
	var r := Session.world.find_unit(selected_uid)
	if r and r.skill_tree() and r.skill_tree().unlock(r, StringName(node_id)):
		Session.save()
	_refresh()


func _on_save() -> void:
	Session.save()
	header_label.text += "   (saved)"


func _on_new_game() -> void:
	Session.new_game()
	selected_uid = Session.world.roster[0].uid if not Session.world.roster.is_empty() else ""
	Session.last_result = {}
	_refresh()
