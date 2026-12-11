class_name PartyScreen
extends Control
## Overlay over the world map: the roster, who deploys in the party, unit stats and
## the skill tree. UI is built in code. Emits `changed` when the world was modified.

signal changed
signal closed

var roster_box: VBoxContainer
var party_label: Label
var detail_label: RichTextLabel
var skills_box: VBoxContainer
var selected_uid: String = ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.6)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 40)
	add_child(margin)
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.12, 0.14, 0.18)
	style.set_corner_radius_all(6)
	panel.add_theme_stylebox_override("panel", style)
	margin.add_child(panel)
	var pm := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pm.add_theme_constant_override("margin_" + side, 12)
	panel.add_child(pm)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 8)
	pm.add_child(outer)

	var top := HBoxContainer.new()
	outer.add_child(top)
	var title := Label.new()
	title.text = "Party and roster"
	title.add_theme_font_size_override("font_size", 22)
	top.add_child(title)
	party_label = Label.new()
	party_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	party_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	top.add_child(party_label)
	var close := Button.new()
	close.text = "Close (Esc)"
	close.pressed.connect(_close)
	top.add_child(close)

	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 16)
	outer.add_child(cols)

	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(300, 0)
	cols.add_child(left)
	var hint := Label.new()
	hint.text = "Tick units to deploy them. Deploy order = tick order."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	left.add_child(hint)
	var rs := ScrollContainer.new()
	rs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(rs)
	roster_box = VBoxContainer.new()
	roster_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rs.add_child(roster_box)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(right)
	detail_label = RichTextLabel.new()
	detail_label.bbcode_enabled = true
	detail_label.fit_content = true
	right.add_child(detail_label)
	var st := Label.new()
	st.text = "Skill tree"
	st.add_theme_color_override("font_color", Color(1, 0.85, 0.4))
	right.add_child(st)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(scroll)
	skills_box = VBoxContainer.new()
	skills_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(skills_box)

	if selected_uid == "" and not Session.world.roster.is_empty():
		selected_uid = Session.world.roster[0].uid
	refresh()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		_close()
		get_viewport().set_input_as_handled()


func _close() -> void:
	hide()
	closed.emit()


func refresh() -> void:
	var w := Session.world
	var members := w.party_members(Session.slot())
	party_label.text = "Party %d/%d   Gold %d" % [members.size(), WorldMap.max_party(), w.gold]
	for c in roster_box.get_children():
		c.queue_free()
	for r in w.roster:
		var row := HBoxContainer.new()
		roster_box.add_child(row)
		var cb := CheckBox.new()
		cb.button_pressed = w.in_party(r.uid, Session.slot())
		cb.tooltip_text = "Deploy in the party"
		cb.disabled = not cb.button_pressed and members.size() >= WorldMap.max_party()
		cb.toggled.connect(func(_on: bool): _on_toggle(r.uid))
		row.add_child(cb)
		var b := Button.new()
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var order := members.find(r)
		b.text = "%s%s  %s  Lv %d%s" % ["%d. " % (order + 1) if order >= 0 else "", r.display_name,
			r.cls().display_name if r.cls() else "?", r.level,
			"  (%d SP)" % r.skill_points if r.skill_points > 0 else ""]
		b.toggle_mode = true
		b.button_pressed = r.uid == selected_uid
		b.pressed.connect(_on_pick_unit.bind(r.uid))
		row.add_child(b)
	_refresh_unit()


func _on_toggle(uid: String) -> void:
	Session.world.toggle_party_member(uid, Session.slot())
	Session.save()
	refresh()
	changed.emit()


func _on_pick_unit(uid: String) -> void:
	selected_uid = uid
	refresh()


func _refresh_unit() -> void:
	for c in skills_box.get_children():
		c.queue_free()
	var r := Session.world.find_unit(selected_uid)
	if r == null or r.cls() == null:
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
		var names: Array[String] = []
		for a in abil:
			names.append(str(GameData.abilities.get(String(a), {}).get("name", a)))
		txt += "\nAbilities: " + ", ".join(names)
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


func _on_unlock(node_id: String) -> void:
	var r := Session.world.find_unit(selected_uid)
	if r and r.skill_tree() and r.skill_tree().unlock(r, StringName(node_id)):
		Session.save()
		changed.emit()
	refresh()
