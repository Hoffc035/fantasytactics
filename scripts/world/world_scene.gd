extends Control
## The persistent world map screen: the map itself (WorldMapView), a top bar, and a
## side panel for the selected place with its actions (travel, fight, recruit, test
## maps). The party screen opens as an overlay. UI is built in code.

var map_view: WorldMapView
var party_screen: PartyScreen
var header_label: Label
var info_title: Label
var info_sub: Label
var info_text: RichTextLabel
var actions_box: VBoxContainer
var news_label: RichTextLabel
var selected: String = ""


func _ready() -> void:
	_build_ui()
	selected = Session.world.party_node(Session.slot())
	map_view.selected = selected
	map_view.setup(Session.world, Session.slot())
	_show_last_result()
	_refresh()


func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.1, 0.12, 0.16)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var outer := VBoxContainer.new()
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.add_theme_constant_override("separation", 0)
	add_child(outer)

	# Top bar
	var barm := MarginContainer.new()
	for side in ["left", "right"]:
		barm.add_theme_constant_override("margin_" + side, 12)
	for side in ["top", "bottom"]:
		barm.add_theme_constant_override("margin_" + side, 6)
	outer.add_child(barm)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	barm.add_child(bar)
	header_label = Label.new()
	header_label.add_theme_font_size_override("font_size", 20)
	header_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(header_label)
	var pb := Button.new()
	pb.text = "Party (P)"
	pb.pressed.connect(_open_party)
	bar.add_child(pb)
	var hb := Button.new()
	hb.text = "Find party"
	hb.pressed.connect(func(): map_view.center_on(map_view.party_pos))
	bar.add_child(hb)
	var sb := Button.new()
	sb.text = "Save"
	sb.pressed.connect(_on_save)
	bar.add_child(sb)
	var nb := Button.new()
	nb.text = "New game"
	nb.tooltip_text = "Wipes the save"
	nb.pressed.connect(_on_new_game)
	bar.add_child(nb)

	# Map + side panel
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 0)
	outer.add_child(body)
	map_view = WorldMapView.new()
	map_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	map_view.node_selected.connect(_on_node_selected)
	body.add_child(map_view)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(340, 0)
	body.add_child(panel)
	var m := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 12)
	panel.add_child(m)
	var side := VBoxContainer.new()
	side.add_theme_constant_override("separation", 8)
	m.add_child(side)
	info_title = Label.new()
	info_title.add_theme_font_size_override("font_size", 22)
	info_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(info_title)
	info_sub = Label.new()
	info_sub.add_theme_color_override("font_color", Color(1, 0.85, 0.4))
	side.add_child(info_sub)
	info_text = RichTextLabel.new()
	info_text.bbcode_enabled = true
	info_text.fit_content = true
	side.add_child(info_text)
	side.add_child(HSeparator.new())
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side.add_child(scroll)
	actions_box = VBoxContainer.new()
	actions_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(actions_box)
	side.add_child(HSeparator.new())
	news_label = RichTextLabel.new()
	news_label.bbcode_enabled = true
	news_label.fit_content = true
	side.add_child(news_label)
	var hint := Label.new()
	hint.text = "Click a place to select it. Drag to pan, wheel to zoom."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", Color(0.65, 0.65, 0.65))
	hint.add_theme_font_size_override("font_size", 13)
	side.add_child(hint)

	party_screen = PartyScreen.new()
	party_screen.hide()
	party_screen.changed.connect(_refresh)
	party_screen.closed.connect(_refresh)
	add_child(party_screen)


func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k and k.pressed and not k.echo and k.keycode == KEY_P and not party_screen.visible:
		_open_party()


func _open_party() -> void:
	party_screen.show()
	party_screen.refresh()


func _on_node_selected(id: String) -> void:
	selected = id
	_refresh()


func _refresh() -> void:
	var w := Session.world
	var members := w.party_members(Session.slot())
	var avg := 0.0
	for r in members:
		avg += r.level
	if not members.is_empty():
		avg /= members.size()
	var here := w.party_node(Session.slot())
	header_label.text = "Day %d   Gold %d   Party %d/%d (avg Lv %.1f)   At %s" % [w.world_day, w.gold,
		members.size(), WorldMap.max_party(), avg, str(WorldMap.node(here).get("name", here))]
	map_view.selected = selected
	map_view.refresh()
	_refresh_panel()


func _refresh_panel() -> void:
	for c in actions_box.get_children():
		c.queue_free()
	var w := Session.world
	var id := selected
	var n := WorldMap.node(id)
	var st := map_view.status(id)
	var here := w.party_node(Session.slot())
	if n.is_empty() or st == WorldMap.HIDDEN:
		info_title.text = ""
		info_sub.text = ""
		info_text.text = ""
		return
	if st == WorldMap.UNKNOWN:
		info_title.text = "Unexplored"
		info_sub.text = ""
		info_text.text = "[i]Clear the way to find out what lies here.[/i]"
		return

	info_title.text = str(n.get("name", id))
	var type := WorldMap.node_type(id)
	var txt := "[i]%s[/i]" % str(n.get("description", ""))
	match type:
		WorldMap.TYPE_BATTLE:
			var ch := WorldMap.challenge_of(id)
			var cid := str(ch.get("id", ""))
			var prog: Dictionary = w.challenge_progress.get(cid, {})
			info_sub.text = {WorldMap.OPEN: "Battle", WorldMap.CLEARED: "Battle (cleared)", WorldMap.LOCKED: "Battle (locked)"}.get(st, "Battle")
			var map: Dictionary = GameData.maps.get(str(ch.get("map", "")), {})
			txt += "\n\nMap: %s\nRecommended level: %d\nEnemy level bonus: +%d" % [str(map.get("name", ch.get("map", ""))),
				int(ch.get("recommended_level", 1)), int(ch.get("enemy_level_bonus", 0))]
			var reward := int(ch.get("reward_gold", 0))
			if w.is_cleared(cid):
				reward = int(ch.get("repeat_reward_gold", reward / 4))
				txt += "\nCleared %d time(s), best %d turns" % [int(prog.get("clears", 0)), int(prog.get("best_turns", 0))]
			txt += "\nReward: %d gold" % reward
			if st == WorldMap.LOCKED:
				var need: Array[String] = []
				for req in ch.get("requires", []):
					if not w.is_cleared(str(req)):
						need.append(str(GameData.challenge(str(req)).get("name", req)))
				txt += "\n[color=#ff8080]Clear first: %s[/color]" % ", ".join(need)
		WorldMap.TYPE_TOWN:
			info_sub.text = "Town"
		WorldMap.TYPE_CAMP:
			info_sub.text = "Camp"
		WorldMap.TYPE_LANDMARK:
			info_sub.text = "Landmark"
			if w.flags.get("looted_" + id, false):
				txt += "\n\n[color=#a0a0a0]Already searched.[/color]"
			elif int(n.get("loot_gold", 0)) > 0:
				txt += "\n\nSomething may be hidden here."
	if id == here:
		txt += "\n\n[color=#80b0ff]Your party is here.[/color]"
	info_text.text = txt

	if id != here:
		var route := WorldMap.path(w, here, id)
		if route.size() >= 2:
			var tb := Button.new()
			tb.text = "Travel here (%d step%s)" % [route.size() - 1, "" if route.size() == 2 else "s"]
			tb.pressed.connect(_on_travel.bind(id))
			actions_box.add_child(tb)
			if type == WorldMap.TYPE_BATTLE:
				var fb := Button.new()
				fb.text = "Travel and fight"
				fb.pressed.connect(_on_travel.bind(id, true))
				actions_box.add_child(fb)
		else:
			_note("No open road leads here yet.")
		return

	# Actions at the party's current node.
	match type:
		WorldMap.TYPE_BATTLE:
			var cid := WorldMap.challenge_id(id)
			var eb := Button.new()
			eb.text = "Replay battle" if w.is_cleared(cid) else "Enter battle"
			eb.disabled = w.party_members(Session.slot()).is_empty()
			eb.pressed.connect(Session.start_challenge.bind(cid))
			actions_box.add_child(eb)
			if eb.disabled:
				_note("Pick units for the party first.")
		WorldMap.TYPE_TOWN:
			if n.has("recruit_cost"):
				var cost := int(n["recruit_cost"])
				_note("Recruit a level %d unit for %d gold:" % [int(n.get("recruit_level", 1)), cost])
				for cid in GameData.class_order:
					var c: UnitClassDef = GameData.classes[StringName(cid)]
					var rb := Button.new()
					rb.text = "Hire %s (%d gold)" % [c.display_name, cost]
					rb.tooltip_text = c.description
					rb.disabled = w.gold < cost
					rb.pressed.connect(_on_recruit.bind(cid))
					actions_box.add_child(rb)
		WorldMap.TYPE_CAMP:
			if bool(n.get("test_maps", false)):
				_note("Test maps (preset units, nothing saved):")
				for mid in GameData.test_maps:
					var m: Dictionary = GameData.maps.get(mid, {})
					var b := Button.new()
					b.text = str(m.get("name", mid))
					b.tooltip_text = str(m.get("description", ""))
					b.pressed.connect(Session.start_test_map.bind(mid))
					actions_box.add_child(b)


func _note(text: String) -> void:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	actions_box.add_child(l)


func _on_travel(id: String, fight: bool = false) -> void:
	if map_view.walking:
		return
	var res := Session.travel(id)
	var route: Array[String] = []
	route.assign(res.get("path", []))
	if route.size() < 2:
		return
	var msgs: Array = res.get("messages", [])
	map_view.walk(route, func():
		_news("\n".join(msgs) if not msgs.is_empty() else "")
		_refresh()
		if fight and WorldMap.node_type(id) == WorldMap.TYPE_BATTLE and not Session.world.party_members(Session.slot()).is_empty():
			Session.start_challenge(WorldMap.challenge_id(id)))
	_refresh()


func _on_recruit(class_id: String) -> void:
	var r := Session.recruit(class_id)
	if r != null:
		var joined := Session.world.in_party(r.uid, Session.slot())
		_news("%s the %s joined the roster%s." % [r.display_name, r.cls().display_name, " and the party" if joined else " (party is full)"])
	_refresh()
	if party_screen.visible:
		party_screen.refresh()


func _news(text: String) -> void:
	news_label.text = text


func _show_last_result() -> void:
	var res := Session.last_result
	if res.is_empty():
		_news("")
		return
	var won := bool(res.get("won", false))
	var where := str(GameData.challenge(str(res.get("challenge_id", ""))).get("name", ""))
	var txt := "[b]%s[/b]%s in %d turns." % ["Victory" if won else "Defeat", (" at " + where) if where != "" else "", int(res.get("turns", 0))]
	if int(res.get("gold", 0)) > 0:
		txt += " +%d gold." % int(res["gold"])
	_news(txt)


func _on_save() -> void:
	Session.save()
	_news("Saved.")


func _on_new_game() -> void:
	Session.new_game()
	Session.last_result = {}
	selected = Session.world.party_node(Session.slot())
	map_view.setup(Session.world, Session.slot())
	party_screen.selected_uid = Session.world.roster[0].uid if not Session.world.roster.is_empty() else ""
	_news("New game started.")
	_refresh()
