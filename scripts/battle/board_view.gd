class_name BoardView
extends Control
## 3D hex battlefield. Renders the board, terrain props and unit models in a
## SubViewport, draws HP bars and floating combat text on a 2D layer on top, and turns
## mouse input into cell events. Pure presentation: it never changes the BattleState.
##
## The battle scene drives it the same way as the old 2D board: set the overlay
## dictionaries (move_cells, attack_cells, ...), path and selected_id, then call
## queue_redraw(). The 3D scene is synced from the state on every redraw.
##
## Camera: Q / E rotate, mouse wheel zooms, middle-drag orbits, WASD pans, R resets.

signal cell_clicked(cell: Vector2i, button: int)
signal cell_hovered(cell: Vector2i)

const TEAM_COLORS := UnitModels.TEAM_COLORS
const MOVE_COLOR := Color(0.3, 0.62, 1.0, 0.5)
const ATTACK_COLOR := Color(1.0, 0.18, 0.15, 0.5)
const TARGET_COLOR := Color(1.0, 0.85, 0.2, 0.62)
const DANGER_COLOR := Color(0.75, 0.1, 0.6, 0.3)
const HOVER_COLOR := Color(1.0, 1.0, 0.6, 0.95)
const PATH_COLOR := Color(1.0, 1.0, 1.0, 0.92)
const INK := Color(0.08, 0.09, 0.12)

const STEP_TIME := 0.11      ## seconds per hex when a unit walks
const HEX_W := TerrainModels.HEX_W
const UNIT_SCALE := 1.75

var state: BattleState:
	set(v):
		state = v
		_build_board()
var move_cells: Dictionary = {}
var attack_cells: Dictionary = {}
var target_cells: Dictionary = {}
var danger_cells: Dictionary = {}
var path: Array[Vector2i] = []
var selected_id: int = -1
var hover_cell := Vector2i(-1, -1)
## While true, units that left the map keep their model (set during combat so a
## defeated unit stays visible until its killing blow has played).
var hold_removals := false

# camera
var yaw := 0.0
var pitch := 54.0
var zoom := 1.0
var pan := Vector3.ZERO
var _yaw_t := 0.0
var _pitch_t := 54.0
var _zoom_t := 1.0
var _orbiting := false

var _viewport: SubViewport
var _container: SubViewportContainer
var _camera: Camera3D
var _board_root: Node3D
var _units_root: Node3D
var _overlay_mesh: MeshInstance3D
var _select_ring: MeshInstance3D
var _hud: Control
var _units: Dictionary = {}       ## unit id -> Node3D
var _facing: Dictionary = {}      ## unit id -> yaw (radians)
var _busy: Dictionary = {}        ## unit id -> true while a tween moves it
var _done_shown: Dictionary = {}  ## unit id -> bool (grey overlay applied)
var _terrain_sig: String = ""
var _floats: Array = []           ## floating combat text: {cell, text, color, t}
var _font: Font
var _time := 0.0
var _grey: StandardMaterial3D
var _dirty := false


func _ready() -> void:
	_font = ThemeDB.fallback_font
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	focus_mode = Control.FOCUS_CLICK
	_grey = StandardMaterial3D.new()
	_grey.albedo_color = Color(0.25, 0.25, 0.28, 0.55)
	_grey.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_grey.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_build_viewport()


# --- Scene setup -------------------------------------------------------------

func _build_viewport() -> void:
	_container = SubViewportContainer.new()
	_container.stretch = true
	_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_container)
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.handle_input_locally = false
	_container.add_child(_viewport)

	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.32, 0.52, 0.82)
	sm.sky_horizon_color = Color(0.75, 0.82, 0.9)
	sm.ground_bottom_color = Color(0.18, 0.2, 0.16)
	sm.ground_horizon_color = Color(0.55, 0.6, 0.55)
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.68, 0.8)
	env.ambient_light_energy = 0.55
	var we := WorldEnvironment.new()
	we.environment = env
	_viewport.add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -38, 0)
	sun.light_energy = 0.85
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 90.0
	_viewport.add_child(sun)

	_camera = Camera3D.new()
	_camera.fov = 38.0
	_camera.near = 0.2
	_camera.far = 400.0
	_viewport.add_child(_camera)

	_board_root = Node3D.new()
	_viewport.add_child(_board_root)
	_units_root = Node3D.new()
	_viewport.add_child(_units_root)

	_overlay_mesh = MeshInstance3D.new()
	_overlay_mesh.material_override = LowPoly.vertex_mat(true, true)
	_overlay_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_viewport.add_child(_overlay_mesh)

	var torus := TorusMesh.new()
	torus.inner_radius = 0.95
	torus.outer_radius = 1.08
	torus.rings = 24
	torus.ring_segments = 6
	_select_ring = MeshInstance3D.new()
	_select_ring.mesh = torus
	_select_ring.material_override = LowPoly.mat(Color(1.0, 0.9, 0.35), 2.0)
	_select_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_select_ring.visible = false
	_viewport.add_child(_select_ring)

	_hud = Control.new()
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud.draw.connect(_draw_hud)
	add_child(_hud)


func _build_board() -> void:
	if _board_root == null:
		return
	for c in _board_root.get_children():
		c.queue_free()
	for id in _units:
		_units[id].queue_free()
	_units = {}
	_done_shown = {}
	if state == null:
		return
	_terrain_sig = _signature()
	var tiles := MeshInstance3D.new()
	tiles.mesh = TerrainModels.build_tiles(state)
	tiles.material_override = LowPoly.vertex_mat()
	_board_root.add_child(tiles)
	var water_mesh := TerrainModels.build_water(state)
	if water_mesh:
		var water := MeshInstance3D.new()
		water.mesh = water_mesh
		var wm := LowPoly.vertex_mat(false, true).duplicate() as StandardMaterial3D
		wm.roughness = 0.15
		wm.metallic_specular = 0.8
		water.material_override = wm
		water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_board_root.add_child(water)
	var lines := MeshInstance3D.new()
	lines.mesh = TerrainModels.build_grid_lines(state)
	lines.material_override = LowPoly.vertex_mat(true, true)
	lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_board_root.add_child(lines)
	for y in range(state.height):
		for x in range(state.width):
			var p := Vector2i(x, y)
			var prop := TerrainModels.build_prop(state.terrain_at(p), p)
			if prop:
				prop.position = TerrainModels.world_center(p)
				_board_root.add_child(prop)
	# Ground around the board so it reads as a diorama on a field.
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(400, 400)
	ground.mesh = pm
	ground.material_override = LowPoly.mat(Color(0.33, 0.42, 0.28))
	ground.position = Vector3(_board_size().x / 2.0, TerrainModels.BASE_Y + 0.01, _board_size().y / 2.0)
	_board_root.add_child(ground)
	# Default facing: players look right (towards the enemy side), enemies left.
	for u in state.units:
		_facing[u.id] = PI / 2.0 if u.team == BattleState.PLAYER_TEAM else -PI / 2.0
	reset_camera(true)
	_sync()


func _signature() -> String:
	var s := PackedStringArray()
	for y in range(state.height):
		for x in range(state.width):
			s.append(String(state.terrain_at(Vector2i(x, y)).id))
	return ",".join(s)


func _board_size() -> Vector2:
	return HexGrid.board_size(state.width, state.height) * HEX_W if state else Vector2(10, 10)


# --- Public API used by the battle scene --------------------------------------

func clear_overlays() -> void:
	move_cells = {}
	attack_cells = {}
	target_cells = {}
	path = []
	queue_redraw()


## World-space point where a unit on cell p stands.
func cell_center(p: Vector2i) -> Vector3:
	var h := 0.3
	if state and state.in_bounds(p):
		h = TerrainModels.stand_height(state.terrain_at(p))
	return TerrainModels.world_center(p) + Vector3(0, h, 0)


func add_float(cell: Vector2i, text: String, col: Color) -> void:
	_floats.append({"cell": cell, "text": text, "color": col, "t": 0.0})


func reset_camera(instant: bool = false) -> void:
	_yaw_t = 0.0
	_pitch_t = 54.0
	_zoom_t = 1.0
	pan = Vector3.ZERO
	if instant:
		yaw = _yaw_t
		pitch = _pitch_t
		zoom = _zoom_t


## Walks a unit's model along a path of cells (with a little hop per hex).
func animate_path(u: BattleUnit, cells: Array) -> void:
	var node: Node3D = _units.get(u.id)
	if node == null or cells.is_empty():
		return
	_busy[u.id] = true
	var tw := create_tween()
	var prev := node.position
	for p in cells:
		var target := cell_center(p)
		var d := target - prev
		if Vector2(d.x, d.z).length() > 0.01:
			var face := atan2(d.x, d.z)
			tw.tween_callback(func(): _face(u.id, face))
		var a := prev
		var hop := 0.12 + maxf(0.0, target.y - a.y) * 0.6
		tw.tween_method(func(t: float): node.position = a.lerp(target, t) + Vector3(0, sin(t * PI) * hop, 0), 0.0, 1.0, STEP_TIME)
		prev = target
	await tw.finished
	_busy.erase(u.id)
	queue_redraw()


## Plays one combat strike: attacker turns and lunges (or shoots for range 2+),
## the target flinches on a hit. Returns once the blow lands.
func play_strike(s: Dictionary) -> void:
	if state == null:
		return
	var att := state.unit_by_id(int(s.get("by", -1)))
	var tgt := state.unit_by_id(int(s.get("target", -1)))
	if att == null or tgt == null:
		return
	var an: Node3D = _units.get(att.id)
	var tn: Node3D = _units.get(tgt.id)
	if an == null or tn == null:
		return
	var d := tn.position - an.position
	_face(att.id, atan2(d.x, d.z))
	_face(tgt.id, atan2(-d.x, -d.z))
	var fig: Node3D = an.get_node("Figure")
	var dist := HexGrid.distance(att.pos, tgt.pos)
	if dist >= 2:
		await _projectile(att, an.position + Vector3(0, 0.8, 0), tn.position + Vector3(0, 0.7, 0))
	else:
		var fwd := Vector3(d.x, 0, d.z).normalized() * 0.55
		var tw := create_tween()
		tw.tween_property(fig, "position", Vector3(0, 0.06, 0) + fwd, 0.1).set_ease(Tween.EASE_OUT)
		tw.tween_property(fig, "position", Vector3(0, 0.06, 0), 0.16).set_ease(Tween.EASE_IN_OUT)
		await get_tree().create_timer(0.1).timeout
	if s.get("hit", false):
		var tf: Node3D = tn.get_node("Figure")
		var back := Vector3(d.x, 0, d.z).normalized() * 0.18
		var tw2 := create_tween()
		tw2.tween_property(tf, "position", Vector3(0, 0.06, 0) + back, 0.05)
		tw2.tween_property(tf, "position", Vector3(0, 0.06, 0) - back * 0.4, 0.07)
		tw2.tween_property(tf, "position", Vector3(0, 0.06, 0), 0.08)


func _projectile(att: BattleUnit, from: Vector3, to: Vector3) -> void:
	var magic := att.cls.is_magic()
	var p := Node3D.new()
	if magic:
		LowPoly.part(p, LowPoly.sphere(0.16, 8, 6), Color(1.0, 0.5, 0.12), Vector3.ZERO, Vector3.ZERO, Vector3.ONE, LowPoly.mat(Color(1.0, 0.5, 0.12), 3.0))
		LowPoly.part(p, LowPoly.sphere(0.24, 8, 6), Color(1.0, 0.8, 0.3, 0.35), Vector3.ZERO, Vector3.ZERO, Vector3.ONE, LowPoly.mat(Color(1.0, 0.8, 0.3, 0.35), 1.5))
	else:
		LowPoly.part(p, LowPoly.cyl(0.015, 0.015, 0.6, 4), UnitModels.WOOD, Vector3.ZERO, Vector3(90, 0, 0))
		LowPoly.part(p, LowPoly.cone(0.04, 0.1, 4), UnitModels.STEEL, Vector3(0, 0, 0.33), Vector3(90, 0, 0))
	_viewport.add_child(p)
	p.position = from
	p.look_at_from_position(from, to, Vector3.UP)
	p.rotate_object_local(Vector3.UP, PI)  # models point +Z, look_at points -Z
	var arc := 0.3 if magic else 0.6
	var tw := create_tween()
	tw.tween_method(func(t: float): p.position = from.lerp(to, t) + Vector3(0, sin(t * PI) * arc, 0), 0.0, 1.0, 0.28)
	await tw.finished
	p.queue_free()


func _face(id: int, ang: float) -> void:
	_facing[id] = ang


# --- Input -------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if state == null:
		return
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _orbiting:
			_yaw_t -= mm.relative.x * 0.4
			_pitch_t = clampf(_pitch_t + mm.relative.y * 0.3, 25.0, 85.0)
			return
		var c := cell_at_screen(mm.position)
		if c != hover_cell:
			hover_cell = c
			cell_hovered.emit(c)
			queue_redraw()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			_orbiting = mb.pressed
			accept_event()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_t = clampf(_zoom_t / 1.1, 0.35, 1.6)
			accept_event()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_t = clampf(_zoom_t * 1.1, 0.35, 1.6)
			accept_event()
		elif mb.pressed and (mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT):
			grab_focus()
			var c := cell_at_screen(mb.position)
			cell_clicked.emit(c, mb.button_index)
			accept_event()


func _unhandled_key_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	match (event as InputEventKey).keycode:
		KEY_Q:
			_yaw_t += 60.0
		KEY_E:
			_yaw_t -= 60.0
		KEY_R:
			reset_camera()
		_:
			return
	get_viewport().set_input_as_handled()


## The board cell under a screen position (local to this control), or (-1, -1).
func cell_at_screen(pos: Vector2) -> Vector2i:
	if state == null or _camera == null:
		return Vector2i(-1, -1)
	var o := _camera.project_ray_origin(pos)
	var d := _camera.project_ray_normal(pos)
	if absf(d.y) < 0.0001:
		return Vector2i(-1, -1)
	var best := Vector2i(-1, -1)
	var best_t := INF
	for y in range(state.height):
		for x in range(state.width):
			var p := Vector2i(x, y)
			var t := state.terrain_at(p)
			var h := TerrainModels.top_height(t)
			if TerrainModels.WATER_LEVEL.has(String(t.id)):
				h = maxf(h, TerrainModels.WATER_LEVEL[String(t.id)])
			var k := (h - o.y) / d.y
			if k <= 0.0 or k >= best_t:
				continue
			var hit := o + d * k
			if HexGrid.cell_at(Vector2(hit.x, hit.z) / HEX_W) == p:
				best_t = k
				best = p
	return best


# --- Per frame -----------------------------------------------------------------

func _process(delta: float) -> void:
	if state == null or _camera == null:
		return
	_time += delta
	if _dirty:
		_dirty = false
		_sync()
	# smooth camera
	var k := clampf(delta * 8.0, 0.0, 1.0)
	yaw = lerpf(yaw, _yaw_t, k)
	pitch = lerpf(pitch, _pitch_t, k)
	zoom = lerpf(zoom, _zoom_t, k)
	if has_focus() or get_viewport().gui_get_focus_owner() == null:
		var mv := Vector2.ZERO
		if Input.is_key_pressed(KEY_W): mv.y -= 1
		if Input.is_key_pressed(KEY_S): mv.y += 1
		if Input.is_key_pressed(KEY_A): mv.x -= 1
		if Input.is_key_pressed(KEY_D): mv.x += 1
		if mv != Vector2.ZERO:
			var r := deg_to_rad(yaw)
			var right := Vector3(cos(r), 0, -sin(r))
			var fwd := Vector3(sin(r), 0, cos(r))
			pan += (right * mv.x + fwd * mv.y) * delta * 14.0 * zoom
			var bs := _board_size()
			pan.x = clampf(pan.x, -bs.x * 0.6, bs.x * 0.6)
			pan.z = clampf(pan.z, -bs.y * 0.6, bs.y * 0.6)
	_place_camera()
	# units: facing, idle bob
	for id in _units:
		var n: Node3D = _units[id]
		var fig: Node3D = n.get_node_or_null("Figure")
		if fig == null:
			continue
		var want: float = _facing.get(id, 0.0)
		fig.rotation.y = lerp_angle(fig.rotation.y, want, clampf(delta * 12.0, 0.0, 1.0))
		var orb := fig.find_child("Orb", true, false)
		if orb:
			orb.scale = Vector3.ONE * (1.0 + sin(_time * 4.0 + id) * 0.12)
		var u := state.unit_by_id(id)
		if u and not u.done and not _busy.has(id):
			fig.scale = Vector3(1, 1.0 + sin(_time * 2.4 + id * 1.7) * 0.018, 1)
		else:
			fig.scale = Vector3.ONE
	if _select_ring.visible:
		_select_ring.rotation.y += delta * 1.5
		var s := 1.0 + sin(_time * 5.0) * 0.05
		_select_ring.scale = Vector3(s, 1, s)
		if _units.has(selected_id):
			var n: Node3D = _units[selected_id]
			_select_ring.position = n.position + Vector3(0, 0.08, 0)
	# floating text
	for f in _floats:
		f["t"] += delta
	_floats = _floats.filter(func(f): return f["t"] < 1.3)
	_hud.queue_redraw()


func _place_camera() -> void:
	var bs := _board_size()
	var center := Vector3(bs.x / 2.0, 0.3, bs.y / 2.0) + pan
	var vp_size := size if size.x > 1 and size.y > 1 else Vector2(1280, 720)
	var aspect := vp_size.x / vp_size.y
	var half_v := deg_to_rad(_camera.fov / 2.0)
	var half_h := atan(tan(half_v) * aspect)
	var p := deg_to_rad(pitch)
	# Fit the board's footprint for the current yaw.
	var r := deg_to_rad(yaw)
	var ext_x := absf(cos(r)) * bs.x + absf(sin(r)) * bs.y
	var ext_z := absf(sin(r)) * bs.x + absf(cos(r)) * bs.y
	var dist_w := (ext_x / 2.0) / tan(half_h) * 1.15
	var dist_d := (ext_z * sin(p) / 2.0 + 1.2) / tan(half_v) * 1.08
	var dist := maxf(dist_w, dist_d) * zoom
	var dir := Vector3(sin(r) * cos(p), sin(p), cos(r) * cos(p))
	_camera.position = center + dir * dist
	_camera.look_at(center, Vector3.UP)


# --- Sync from state ---------------------------------------------------------

func _draw() -> void:
	# Control redraw requests drive the 3D sync (the battle scene calls queue_redraw).
	# The sync itself runs in _process, since it adds and removes nodes.
	_dirty = true


func _sync() -> void:
	if state == null or _viewport == null:
		return
	if _signature() != _terrain_sig:
		var keep := [yaw, pitch, zoom, pan, _yaw_t, _pitch_t, _zoom_t]
		_build_board()
		yaw = keep[0]; pitch = keep[1]; zoom = keep[2]; pan = keep[3]
		_yaw_t = keep[4]; _pitch_t = keep[5]; _zoom_t = keep[6]
		return
	_sync_units()
	_rebuild_overlay()
	_select_ring.visible = _units.has(selected_id)


func _sync_units() -> void:
	var alive := {}
	for u in state.units:
		if not u.is_on_map():
			continue
		alive[u.id] = true
		var n: Node3D = _units.get(u.id)
		if n == null:
			n = UnitModels.build(u.cls.id, u.team)
			n.scale = Vector3.ONE * UNIT_SCALE
			_units_root.add_child(n)
			_units[u.id] = n
			n.position = cell_center(u.pos)
			if not _facing.has(u.id):
				_facing[u.id] = PI / 2.0 if u.team == BattleState.PLAYER_TEAM else -PI / 2.0
			(n.get_node("Figure") as Node3D).rotation.y = _facing[u.id]
		elif not _busy.has(u.id):
			n.position = cell_center(u.pos)
		var dim := u.done and state.phase_team == u.team
		if _done_shown.get(u.id, false) != dim:
			_done_shown[u.id] = dim
			LowPoly.set_overlay(n.get_node("Figure"), _grey if dim else null)
	for id in _units.keys():
		if alive.has(id) or hold_removals:
			continue
		var n: Node3D = _units[id]
		_units.erase(id)
		_done_shown.erase(id)
		var tw := n.create_tween()
		tw.tween_property(n, "scale", Vector3(UNIT_SCALE, 0.05, UNIT_SCALE), 0.35).set_ease(Tween.EASE_IN)
		tw.tween_callback(n.queue_free)


func _cell_top(p: Vector2i) -> float:
	var t := state.terrain_at(p)
	var h := TerrainModels.top_height(t)
	if TerrainModels.WATER_LEVEL.has(String(t.id)):
		h = maxf(TerrainModels.stand_height(t), TerrainModels.WATER_LEVEL[String(t.id)])
	return h


func _rebuild_overlay() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := HEX_W * HexGrid.RADIUS
	var n := 0
	var layer := 0
	for pair in [[danger_cells, DANGER_COLOR], [move_cells, MOVE_COLOR], [attack_cells, ATTACK_COLOR], [target_cells, TARGET_COLOR]]:
		layer += 1
		var col: Color = pair[1]
		for p in pair[0]:
			if not state.in_bounds(p):
				continue
			var c := TerrainModels.world_center(p) + Vector3(0, _cell_top(p) + 0.03 + layer * 0.006, 0)
			_hex_fill(st, c, r * 0.9, col)
			_hex_ring(st, c + Vector3(0, 0.002, 0), r * 0.9, r * 0.8, Color(col.r, col.g, col.b, minf(1.0, col.a + 0.35)))
			n += 1
	if path.size() > 1:
		for i in range(path.size() - 1):
			var a := TerrainModels.world_center(path[i]) + Vector3(0, _cell_top(path[i]) + 0.09, 0)
			var b := TerrainModels.world_center(path[i + 1]) + Vector3(0, _cell_top(path[i + 1]) + 0.09, 0)
			_ribbon(st, a, b, 0.14, PATH_COLOR)
			_hex_fill(st, b, 0.09, PATH_COLOR)
			n += 1
		var end := path[path.size() - 1]
		var ec := TerrainModels.world_center(end) + Vector3(0, _cell_top(end) + 0.1, 0)
		_hex_ring(st, ec, r * 0.45, r * 0.32, PATH_COLOR)
	if state.in_bounds(hover_cell):
		var hc := TerrainModels.world_center(hover_cell) + Vector3(0, _cell_top(hover_cell) + 0.07, 0)
		_hex_ring(st, hc, r * 0.97, r * 0.86, HOVER_COLOR)
		n += 1
	_overlay_mesh.mesh = st.commit() if n > 0 else null


func _hex_fill(st: SurfaceTool, c: Vector3, r: float, col: Color) -> void:
	for k in range(6):
		TerrainModels.tri(st, c, LowPoly.hex_corner(c, r, (k + 1) % 6), LowPoly.hex_corner(c, r, k), col, col, col, Vector3.UP)


func _hex_ring(st: SurfaceTool, c: Vector3, ro: float, ri: float, col: Color) -> void:
	for k in range(6):
		var a0 := LowPoly.hex_corner(c, ro, k)
		var a1 := LowPoly.hex_corner(c, ro, (k + 1) % 6)
		var b0 := LowPoly.hex_corner(c, ri, k)
		var b1 := LowPoly.hex_corner(c, ri, (k + 1) % 6)
		TerrainModels.tri(st, a0, b1, a1, col, col, col, Vector3.UP)
		TerrainModels.tri(st, a0, b0, b1, col, col, col, Vector3.UP)


func _ribbon(st: SurfaceTool, a: Vector3, b: Vector3, w: float, col: Color) -> void:
	var d := b - a
	var side := Vector3(-d.z, 0, d.x).normalized() * (w / 2.0)
	TerrainModels.tri(st, a - side, b + side, b - side, col, col, col, Vector3.UP)
	TerrainModels.tri(st, a - side, a + side, b + side, col, col, col, Vector3.UP)


# --- 2D layer: HP bars, status, floating text ----------------------------------

func _draw_hud() -> void:
	if state == null or _camera == null:
		return
	for u in state.units:
		if not u.is_on_map() or not _units.has(u.id):
			continue
		var n: Node3D = _units[u.id]
		var head := n.position + Vector3(0, (1.62 if u.cls.move_type == &"mounted" else 1.5) * UNIT_SCALE, 0)
		if _camera.is_position_behind(head):
			continue
		var sp := _camera.unproject_position(head)
		var px := _px_per_unit(head)
		var bw := clampf(px * 0.9, 22.0, 70.0)
		var bh := clampf(px * 0.11, 4.0, 8.0)
		var tc: Color = TEAM_COLORS[u.team % TEAM_COLORS.size()]
		var bar := Rect2(sp + Vector2(-bw / 2.0, -bh), Vector2(bw, bh))
		_hud.draw_rect(bar.grow(1.5), tc.darkened(0.3))
		_hud.draw_rect(bar, Color(0, 0, 0, 0.75))
		var frac := clampf(float(u.hp) / float(maxi(1, u.max_hp())), 0.0, 1.0)
		var hp_col := Color(0.3, 0.9, 0.35) if frac > 0.5 else (Color(0.95, 0.8, 0.2) if frac > 0.25 else Color(0.95, 0.3, 0.2))
		_hud.draw_rect(Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), hp_col)
		var k := 0
		for st in u.statuses:
			var sc := Color(str(GameData.statuses.get(st, {}).get("color", "#ffffff")))
			var dc := bar.position + Vector2(4.0 + k * 9.0, -6.0)
			_hud.draw_circle(dc, 3.5, sc)
			_hud.draw_arc(dc, 3.5, 0, TAU, 10, INK, 1.0)
			k += 1
		if u.carrying >= 0:
			var bc := bar.position + Vector2(bar.size.x + 7.0, bh / 2.0)
			_hud.draw_circle(bc, 5.0, tc.lightened(0.4))
			_hud.draw_arc(bc, 5.0, 0, TAU, 12, INK, 1.5)
	var fs := 20
	for f in _floats:
		var wp := cell_center(f["cell"]) + Vector3(0, 1.75 + float(f["t"]) * 0.7, 0)
		if _camera.is_position_behind(wp):
			continue
		var sp := _camera.unproject_position(wp)
		var a := clampf(1.0 - (float(f["t"]) - 0.6) / 0.7, 0.0, 1.0)
		var fc: Color = f["color"]
		fc.a = a
		var tw := _font.get_string_size(f["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var pos := sp + Vector2(-tw / 2.0, 0)
		_hud.draw_string_outline(_font, pos, f["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(0, 0, 0, a))
		_hud.draw_string(_font, pos, f["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, fc)
	_hud.draw_string(_font, Vector2(10, size.y - 10), "Q/E rotate   Wheel zoom   Middle-drag orbit   WASD pan   R reset",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.55))


func _px_per_unit(at: Vector3) -> float:
	var a := _camera.unproject_position(at)
	var b := _camera.unproject_position(at + _camera.global_transform.basis.x)
	return a.distance_to(b)
