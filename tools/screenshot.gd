extends Node
## Saves screenshots of the 3D battle board and world map (needs a real renderer, not
## --headless). Usage:
##   godot --path . res://tools/screenshot.tscn -- <out_dir> [map_id]

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "user://shots"
	var map_id := args[1] if args.size() > 1 else "river_crossing"
	DirAccess.make_dir_recursive_absolute(out)
	get_window().size = Vector2i(1280, 720)
	await _lineup(out + "/units.png")
	# World map
	var world: Control = load("res://scenes/world.tscn").instantiate()
	add_child(world)
	await _frames(30)
	await _save(out + "/world-map.png")
	world.queue_free()
	await _frames(2)
	# Battle with a unit selected so the move / attack highlights show.
	Session.pending_battle = {"map_id": map_id}
	var battle: Control = load("res://scenes/battle.tscn").instantiate()
	add_child(battle)
	await _frames(30)
	await _save(out + "/battle-%s.png" % map_id)
	var u: BattleUnit = battle.state.units_of(0)[0]
	battle._select(u)
	var dests: Array = battle.reach["dest"].keys()
	dests.sort_custom(func(a, b): return a.x > b.x)
	battle.board.path = Pathfinder.path_to(battle.reach["prev"], u.pos, dests[0])
	battle.board.hover_cell = dests[0]
	battle.board.queue_redraw()
	await _frames(20)
	await _save(out + "/battle-%s-selected.png" % map_id)
	battle._deselect()
	battle.board._yaw_t = 60.0
	battle.board._zoom_t = 0.5
	battle.board.pan = Vector3(-6, 0, 0)
	await _frames(60)
	await _save(out + "/battle-%s-closeup.png" % map_id)
	# Let the enemy phase play out (exercises walking, strikes, projectiles, deaths).
	battle._end_player_phase()
	await _frames(90)
	await _save(out + "/battle-%s-enemy-phase.png" % map_id)
	var guard := 0
	while battle.mode != battle.Mode.IDLE and battle.mode != battle.Mode.OVER and guard < 3000:
		await get_tree().process_frame
		guard += 1
	print("enemy phase finished: mode=%d frames=%d" % [battle.mode, guard])
	# A few more rounds so combat (strikes, arrows, fireballs, defeats) plays.
	for _round in range(6):
		if battle.mode == battle.Mode.OVER:
			break
		battle._end_player_phase()
		guard = 0
		while battle.mode != battle.Mode.IDLE and battle.mode != battle.Mode.OVER and guard < 4000:
			await get_tree().process_frame
			guard += 1
	print("rounds done: turn=%d units=%d" % [battle.state.turn, battle.state.units.filter(func(u): return u.is_on_map()).size()])
	get_tree().quit()


func _frames(n: int) -> void:
	for i in range(n):
		await get_tree().process_frame


func _save(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)


## All six classes for both teams, side by side.
func _lineup(path: String) -> void:
	var vpc := SubViewportContainer.new()
	vpc.stretch = true
	vpc.size = Vector2(1280, 720)
	add_child(vpc)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vpc.add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.36, 0.45, 0.5)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.75, 0.8)
	env.ambient_light_energy = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, -30, 0)
	sun.shadow_enabled = true
	vp.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 30
	vp.add_child(cam)
	var ids := ["warrior", "mage", "archer", "spearman", "cavalry", "thief"]
	for team in range(2):
		for i in range(ids.size()):
			var m := UnitModels.build(StringName(ids[i]), team)
			m.position = Vector3((i - 2.5) * 1.35 + team * 0.5, 0, -team * 1.8)
			(m.get_node("Figure") as Node3D).rotation_degrees.y = 20.0
			vp.add_child(m)
	cam.position = Vector3(0.25, 3.0, 8.2)
	cam.look_at(Vector3(0, 0.6, -1.1))
	await _frames(10)
	await RenderingServer.frame_post_draw
	vp.get_texture().get_image().save_png(path)
	print("saved ", path)
	vpc.queue_free()
