class_name WorldMapView
extends Control
## The 3D world map: a low-poly island built from data/world_map.json (hills, peaks
## where the decor lists mountains, rivers and a lake cut below the water line, forest
## clumps), roads between places, a small model per place and the party walking
## between them. Handles clicking, panning (drag) and zooming (mouse wheel).
## Rules live in WorldMap; this is presentation only.
##
## Map positions in world_map.json are in "map pixels"; MAP_SCALE turns them into
## world units (x -> X, y -> Z).

signal node_selected(node_id: String)

const STEP_TIME := 0.32
const MAP_SCALE := 1.0 / 60.0
const GRID_STEP := 16.0            ## terrain resolution in map pixels
const NODE_PICK_PX := 40.0
const PLACE_SCALE := 1.4

const COL_ROAD := Color(0.55, 0.4, 0.24)
const COL_ROAD_FOG := Color(0.55, 0.4, 0.24, 0.45)
const COL_SAND := Color(0.78, 0.71, 0.5)
const COL_GRASS := Color(0.36, 0.55, 0.27)
const COL_GRASS2 := Color(0.44, 0.6, 0.29)
const COL_ROCK := Color(0.5, 0.46, 0.42)
const COL_SNOW := Color(0.95, 0.96, 0.98)
const COL_WATER := Color(0.2, 0.45, 0.72, 0.9)

var world: WorldState
var slot: int = 0
var selected: String = "":
	set(v):
		selected = v
		_update_rings()
var hovered: String = ""
var zoom: float = 1.25                  ## distance factor; smaller is closer
var party_pos: Vector2 = Vector2.ZERO   ## in map pixels
var walking := false

var _status: Dictionary = {}
var _dragging := false
var _drag_moved := 0.0
var _time := 0.0
var _target := Vector3.ZERO              ## camera look-at point (world)
var _target_goal := Vector3.ZERO
var _zoom_goal := 1.25

var _viewport: SubViewport
var _camera: Camera3D
var _terrain_root: Node3D
var _roads: MeshInstance3D
var _places_root: Node3D
var _party: Node3D
var _party_facing := 0.0
var _select_ring: MeshInstance3D
var _hover_ring: MeshInstance3D
var _places: Dictionary = {}             ## node id -> Node3D
var _noise: FastNoiseLite
var _heights := PackedFloat32Array()
var _grid_w := 0
var _grid_h := 0
var _party_sig := ""


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_viewport()


func setup(p_world: WorldState, p_slot: int) -> void:
	world = p_world
	slot = p_slot
	party_pos = WorldMap.pos(world.party_node(slot))
	if _heights.is_empty():
		_build_terrain()
	_party_sig = ""
	refresh()
	center_on(party_pos)
	_target = _target_goal


func refresh() -> void:
	if world == null:
		return
	_status = WorldMap.statuses(world)
	if _viewport == null:
		return
	_build_roads()
	_build_places()
	_build_party()
	_update_rings()


func status(id: String) -> String:
	return str(_status.get(id, WorldMap.HIDDEN))


func center_on(map_pos: Vector2) -> void:
	_target_goal = _to_world(map_pos)
	_clamp_target()


## World position (on the ground) of a map-pixel position.
func _to_world(map_pos: Vector2) -> Vector3:
	return Vector3(map_pos.x * MAP_SCALE, height_at(map_pos), map_pos.y * MAP_SCALE)


## Screen position of a map-pixel position (for tooltips / tests).
func to_screen(map_pos: Vector2) -> Vector2:
	if _camera == null:
		return Vector2.ZERO
	return _camera.unproject_position(_to_world(map_pos))


## Animates the party along a route of node ids, then calls on_done.
func walk(route: Array[String], on_done: Callable = Callable()) -> void:
	if route.size() < 2:
		if on_done.is_valid():
			on_done.call()
		return
	walking = true
	var tw := create_tween()
	for i in range(1, route.size()):
		var a := WorldMap.pos(route[i - 1])
		var b := WorldMap.pos(route[i])
		var steps := maxf(1.0, a.distance_to(b) / 260.0)
		tw.tween_method(_set_party_pos, a, b, STEP_TIME * steps)
	tw.tween_callback(func():
		walking = false
		if on_done.is_valid():
			on_done.call())


func _set_party_pos(p: Vector2) -> void:
	var d := p - party_pos
	if d.length() > 0.01:
		_party_facing = atan2(d.x, d.y)
	party_pos = p
	_target_goal = _to_world(p)
	_clamp_target()


# --- scene -------------------------------------------------------------------

func _build_viewport() -> void:
	var vpc := SubViewportContainer.new()
	vpc.stretch = true
	vpc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vpc.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(vpc)
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	vpc.add_child(_viewport)

	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.3, 0.5, 0.8)
	sm.sky_horizon_color = Color(0.72, 0.8, 0.88)
	sm.ground_horizon_color = Color(0.72, 0.8, 0.88)
	sm.ground_bottom_color = Color(0.2, 0.35, 0.5)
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
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.light_energy = 0.9
	sun.light_color = Color(1.0, 0.95, 0.85)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 60.0
	_viewport.add_child(sun)

	_camera = Camera3D.new()
	_camera.fov = 40.0
	_camera.far = 300.0
	_viewport.add_child(_camera)

	_terrain_root = Node3D.new()
	_viewport.add_child(_terrain_root)
	_roads = MeshInstance3D.new()
	_roads.material_override = LowPoly.vertex_mat(false, true)
	_roads.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_viewport.add_child(_roads)
	_places_root = Node3D.new()
	_viewport.add_child(_places_root)
	_party = Node3D.new()
	_viewport.add_child(_party)

	_select_ring = _ring(Color(1.0, 0.85, 0.25), 2.0)
	_hover_ring = _ring(Color(1, 1, 1, 0.8), 0.6)


func _ring(col: Color, glow: float) -> MeshInstance3D:
	var t := TorusMesh.new()
	t.inner_radius = 0.95
	t.outer_radius = 1.1
	t.rings = 28
	t.ring_segments = 6
	var mi := MeshInstance3D.new()
	mi.mesh = t
	mi.material_override = LowPoly.mat(col, glow)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	_viewport.add_child(mi)
	return mi


# --- terrain -----------------------------------------------------------------

func _decor(kind: String) -> Array:
	var out: Array = []
	for d in WorldMap.data().get("decor", []):
		if str(d.get("type", "")) == kind:
			out.append(d)
	return out


func _pts(d: Dictionary) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for p in d.get("points", []):
		pts.append(Vector2(float(p[0]), float(p[1])))
	return pts


static func _dist_to_polyline(p: Vector2, pts: PackedVector2Array) -> float:
	var best := INF
	for i in range(pts.size() - 1):
		var q := Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1])
		best = minf(best, p.distance_to(q))
	return best


## Raw terrain height at a map-pixel position (before grid sampling).
func _height_raw(p: Vector2, mountains: PackedVector2Array, rivers: Array, lakes: Array) -> float:
	var ms := WorldMap.size()
	var h := 0.2 + _noise.get_noise_2d(p.x, p.y) * 0.28
	for m in mountains:
		var d := p.distance_to(m)
		if d < 95.0:
			h += 2.1 * pow(1.0 - d / 95.0, 1.35)
	# keep places flat and dry
	for id in WorldMap.node_ids():
		var d := p.distance_to(WorldMap.pos(id))
		if d < 48.0:
			h = lerpf(0.16, h, smoothstep(26.0, 48.0, d))
	# rivers and lakes are cut below the water line
	for r in rivers:
		var half: float = float(r["width"]) / 2.0
		var d := _dist_to_polyline(p, r["pts"])
		if d < half + 16.0:
			h = lerpf(-0.3, h, smoothstep(half - 2.0, half + 16.0, d))
	for lk in lakes:
		var pts: PackedVector2Array = lk
		var d := _dist_to_polyline(p, pts + PackedVector2Array([pts[0]]))
		if Geometry2D.is_point_in_polygon(p, pts):
			d = -d
		if d < 16.0:
			h = lerpf(-0.35, h, smoothstep(-6.0, 16.0, d))
	# coast: the land drops into the sea near the map edge
	var edge := minf(minf(p.x, p.y), minf(ms.x - p.x, ms.y - p.y))
	if edge < 70.0:
		h = lerpf(-0.6, h, smoothstep(-10.0, 70.0, edge))
	return h


## Terrain height (world units) at a map-pixel position, bilinear from the grid.
func height_at(p: Vector2) -> float:
	if _heights.is_empty():
		return 0.0
	var gx := clampf(p.x / GRID_STEP, 0.0, _grid_w - 1.001)
	var gy := clampf(p.y / GRID_STEP, 0.0, _grid_h - 1.001)
	var x0 := int(gx)
	var y0 := int(gy)
	var fx := gx - x0
	var fy := gy - y0
	var h00 := _heights[y0 * _grid_w + x0]
	var h10 := _heights[y0 * _grid_w + x0 + 1]
	var h01 := _heights[(y0 + 1) * _grid_w + x0]
	var h11 := _heights[(y0 + 1) * _grid_w + x0 + 1]
	return lerpf(lerpf(h00, h10, fx), lerpf(h01, h11, fx), fy)


func _build_terrain() -> void:
	_noise = FastNoiseLite.new()
	_noise.seed = 1337
	_noise.frequency = 0.006
	var ms := WorldMap.size()
	var mountains := PackedVector2Array()
	for d in _decor("mountains"):
		mountains.append_array(_pts(d))
	var rivers: Array = []
	for d in _decor("river"):
		rivers.append({"pts": _pts(d), "width": float(d.get("width", 20))})
	var lakes: Array = []
	for d in _decor("lake"):
		lakes.append(_pts(d))
	_grid_w = int(ceil(ms.x / GRID_STEP)) + 1
	_grid_h = int(ceil(ms.y / GRID_STEP)) + 1
	_heights.resize(_grid_w * _grid_h)
	for gy in range(_grid_h):
		for gx in range(_grid_w):
			_heights[gy * _grid_w + gx] = _height_raw(Vector2(gx, gy) * GRID_STEP, mountains, rivers, lakes)
	# faceted low-poly ground: flat-shaded triangles coloured by height
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for gy in range(_grid_h - 1):
		for gx in range(_grid_w - 1):
			var v := [_gv(gx, gy), _gv(gx + 1, gy), _gv(gx, gy + 1), _gv(gx + 1, gy + 1)]
			var alt := (gx + gy) % 2 == 0
			var tris := [[v[0], v[1], v[3]], [v[0], v[3], v[2]]] if alt else [[v[0], v[1], v[2]], [v[1], v[3], v[2]]]
			for t in tris:
				var c := _ground_color(t, gx, gy)
				TerrainModels.tri(st, t[0], t[1], t[2], c, c, c, Vector3.UP)
	# skirt down to the sea floor so the island edge looks solid
	st.generate_normals()
	var ground := MeshInstance3D.new()
	ground.mesh = st.commit()
	ground.material_override = LowPoly.vertex_mat()
	_terrain_root.add_child(ground)
	# sea / river / lake surface
	var water := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(ms.x * MAP_SCALE + 600.0, ms.y * MAP_SCALE + 600.0)
	water.mesh = pm
	var wm := LowPoly.mat(COL_WATER, 0.0, 0.12).duplicate() as StandardMaterial3D
	wm.metallic_specular = 0.9
	water.material_override = wm
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.position = Vector3(ms.x * MAP_SCALE / 2.0, 0.0, ms.y * MAP_SCALE / 2.0)
	_terrain_root.add_child(water)
	var floor_mi := MeshInstance3D.new()
	var fm := PlaneMesh.new()
	fm.size = pm.size
	floor_mi.mesh = fm
	floor_mi.material_override = LowPoly.mat(Color(0.12, 0.25, 0.35))
	floor_mi.position = water.position - Vector3(0, 0.7, 0)
	_terrain_root.add_child(floor_mi)
	_build_forests()


func _gv(gx: int, gy: int) -> Vector3:
	return Vector3(gx * GRID_STEP * MAP_SCALE, _heights[gy * _grid_w + gx], gy * GRID_STEP * MAP_SCALE)


func _ground_color(t: Array, gx: int, gy: int) -> Color:
	var a: Vector3 = t[0]
	var b: Vector3 = t[1]
	var c: Vector3 = t[2]
	var h := (a.y + b.y + c.y) / 3.0
	var hmax := maxf(a.y, maxf(b.y, c.y))
	var n := (b - a).cross(c - a).normalized()
	var steep := 1.0 - absf(n.y)
	var jitter := (LowPoly.cell_rand(Vector2i(gx, gy), 5) - 0.5) * 0.06
	var col: Color
	if hmax < 0.04:
		col = COL_SAND.darkened(0.25) if h < -0.15 else COL_SAND
	elif h > 1.45:
		col = COL_SNOW
	elif h > 0.75 or steep > 0.5:
		col = COL_ROCK.lerp(COL_GRASS, clampf((0.95 - h) * 2.0, 0.0, 0.6))
	else:
		col = COL_GRASS.lerp(COL_GRASS2, LowPoly.cell_rand(Vector2i(gx / 3, gy / 3), 9))
	return col.lightened(jitter) if jitter > 0 else col.darkened(-jitter)


func _tree_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_cone_into(st, Vector3(0, 0, 0), 0.05, 0.05, 0.22, TerrainModels.WOOD_COL.darkened(0.2))
	_cone_into(st, Vector3(0, 0.15, 0), 0.3, 0.0, 0.45, TerrainModels.TREE_GREEN)
	_cone_into(st, Vector3(0, 0.38, 0), 0.22, 0.0, 0.38, TerrainModels.TREE_GREEN2)
	st.generate_normals()
	return st.commit()


func _cone_into(st: SurfaceTool, base: Vector3, r0: float, r1: float, h: float, col: Color) -> void:
	var seg := 7
	var apex := base + Vector3(0, h, 0)
	for k in range(seg):
		var a0 := TAU * k / seg
		var a1 := TAU * (k + 1) / seg
		var p0 := base + Vector3(cos(a0) * r0, 0, sin(a0) * r0)
		var p1 := base + Vector3(cos(a1) * r0, 0, sin(a1) * r0)
		var out := Vector3(cos((a0 + a1) / 2.0), 0.3, sin((a0 + a1) / 2.0))
		if r1 <= 0.0:
			TerrainModels.tri(st, p0, p1, apex, col, col, col.lightened(0.1), out)
		else:
			var q0 := apex + Vector3(cos(a0) * r1, 0, sin(a0) * r1)
			var q1 := apex + Vector3(cos(a1) * r1, 0, sin(a1) * r1)
			TerrainModels.tri(st, p0, p1, q1, col, col, col, out)
			TerrainModels.tri(st, p0, q1, q0, col, col, col, out)


func _build_forests() -> void:
	var spots: Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for d in _decor("forest"):
		for c in _pts(d):
			for i in range(14):
				var a := rng.randf() * TAU
				var r := sqrt(rng.randf()) * 62.0
				var p := c + Vector2(cos(a), sin(a)) * r
				if height_at(p) < 0.08 or _near_place(p, 36.0):
					continue
				spots.append([p, 0.8 + rng.randf() * 0.6, rng.randf() * TAU])
	# scattered single trees on open grass
	for i in range(160):
		var p := Vector2(rng.randf() * WorldMap.size().x, rng.randf() * WorldMap.size().y)
		var h := height_at(p)
		if h < 0.1 or h > 0.7 or _near_place(p, 45.0):
			continue
		spots.append([p, 0.6 + rng.randf() * 0.4, rng.randf() * TAU])
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _tree_mesh()
	mm.instance_count = spots.size()
	for i in range(spots.size()):
		var s: Array = spots[i]
		var p: Vector2 = s[0]
		var sc: float = s[1]
		var b := Basis(Vector3.UP, s[2]).scaled(Vector3.ONE * sc)
		mm.set_instance_transform(i, Transform3D(b, _to_world(p) - Vector3(0, 0.02, 0)))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = LowPoly.vertex_mat()
	_terrain_root.add_child(mmi)


func _near_place(p: Vector2, r: float) -> bool:
	for id in WorldMap.node_ids():
		if p.distance_to(WorldMap.pos(id)) < r:
			return true
	for l in WorldMap.links():
		var q := Geometry2D.get_closest_point_to_segment(p, WorldMap.pos(str(l[0])), WorldMap.pos(str(l[1])))
		if p.distance_to(q) < 14.0:
			return true
	return false


# --- roads, places, party ----------------------------------------------------

func _is_known(s: String) -> bool:
	return s in [WorldMap.OPEN, WorldMap.CLEARED, WorldMap.PLACE]


func _build_roads() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 0
	for l in WorldMap.links():
		var a := str(l[0])
		var b := str(l[1])
		var sa := status(a)
		var sb := status(b)
		if sa == WorldMap.HIDDEN or sb == WorldMap.HIDDEN:
			continue
		var known := _is_known(sa) and _is_known(sb)
		var pa := WorldMap.pos(a)
		var pb := WorldMap.pos(b)
		var steps := int(ceil(pa.distance_to(pb) / 10.0))
		var dir := (pb - pa).normalized()
		var side := Vector2(-dir.y, dir.x) * (7.0 if known else 4.5)
		for i in range(steps):
			if not known and i % 3 == 2:
				continue
			var p0 := pa.lerp(pb, float(i) / steps)
			var p1 := pa.lerp(pb, float(i + 1) / steps)
			var col := COL_ROAD if known else COL_ROAD_FOG
			var q := [p0 - side, p0 + side, p1 + side, p1 - side]
			var w: Array = []
			for qq in q:
				var v := _to_world(qq)
				v.y = maxf(v.y, 0.06) + 0.05
				w.append(v)
			TerrainModels.tri(st, w[0], w[1], w[2], col, col, col, Vector3.UP)
			TerrainModels.tri(st, w[0], w[2], w[3], col, col, col, Vector3.UP)
			n += 1
	st.generate_normals()
	_roads.mesh = st.commit() if n > 0 else null


func _build_places() -> void:
	for c in _places_root.get_children():
		c.queue_free()
	_places = {}
	for id in WorldMap.node_ids():
		var st := status(id)
		if st == WorldMap.HIDDEN:
			continue
		var n := Node3D.new()
		n.position = _to_world(WorldMap.pos(id))
		n.scale = Vector3.ONE * PLACE_SCALE
		_places_root.add_child(n)
		_places[id] = n
		if st == WorldMap.UNKNOWN:
			_fog_model(n)
		else:
			match WorldMap.node_type(id):
				WorldMap.TYPE_TOWN: _town_model(n, id)
				WorldMap.TYPE_CAMP: _camp_model(n)
				WorldMap.TYPE_BATTLE: _battle_model(n, st)
				WorldMap.TYPE_LANDMARK: _shrine_model(n, world.flags.get("looted_" + id, false))
				_: LowPoly.part(n, LowPoly.cyl(0.4, 0.4, 0.2, 12), Color.GRAY, Vector3(0, 0.1, 0))
		_label(n, id, st)


func _label(n: Node3D, id: String, st: String) -> void:
	var l := Label3D.new()
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = true
	l.pixel_size = 0.0005
	l.font_size = 26
	l.outline_size = 9
	l.outline_modulate = Color(0.1, 0.07, 0.04, 0.9)
	l.position = Vector3(0, -0.1, 0.95)
	l.render_priority = 2
	if st == WorldMap.UNKNOWN:
		l.text = "?"
		l.font_size = 44
		l.position = Vector3(0, 1.4, 0)
	else:
		var name := str(WorldMap.node(id).get("name", id))
		var tag := ""
		match st:
			WorldMap.OPEN: tag = "  [battle]"
			WorldMap.CLEARED: tag = "  [cleared]"
			WorldMap.LOCKED: tag = "  [locked]"
		if WorldMap.node_type(id) == WorldMap.TYPE_TOWN and WorldMap.node(id).has("recruit_cost"):
			tag = "  [recruit]"
		l.text = name + tag
		match st:
			WorldMap.OPEN: l.modulate = Color(1.0, 0.72, 0.65)
			WorldMap.CLEARED: l.modulate = Color(0.75, 1.0, 0.75)
			WorldMap.LOCKED: l.modulate = Color(0.8, 0.8, 0.8)
			_: l.modulate = Color(1.0, 0.97, 0.88)
	n.add_child(l)


func _town_model(n: Node3D, id: String) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(id)
	var spots := [Vector3(-0.35, 0, -0.2), Vector3(0.35, 0, -0.3), Vector3(0.0, 0, 0.3), Vector3(-0.45, 0, 0.35), Vector3(0.45, 0, 0.25)]
	for i in range(spots.size()):
		var h := Node3D.new()
		h.position = spots[i]
		h.rotation.y = rng.randf() * TAU
		n.add_child(h)
		TerrainModels._house(h, Vector3.ZERO, 0.75 + rng.randf() * 0.35)
	LowPoly.part(n, LowPoly.cyl(0.5, 0.75, 0.05, 10), Color(0.62, 0.55, 0.4), Vector3(0, 0.02, 0))
	if WorldMap.node(id).has("recruit_cost"):
		_flag(n, Vector3(0.05, 0, -0.55), UnitModels.TEAM_COLORS[0], 1.0)
	if id == "ardent_keep":
		TerrainModels._tower(n, Vector3(0.0, 0, -0.1))


func _camp_model(n: Node3D) -> void:
	for t in [[Vector3(-0.35, 0, -0.1), 0.0], [Vector3(0.3, 0, -0.25), 30.0]]:
		var tent := LowPoly.part(n, LowPoly.prism(0.55, 0.45, 0.6), Color(0.85, 0.78, 0.6), t[0] + Vector3(0, 0.22, 0), Vector3(0, t[1], 0))
		tent.name = "Tent"
	LowPoly.part(n, LowPoly.cyl(0.12, 0.14, 0.06, 7), Color(0.35, 0.33, 0.3), Vector3(0.05, 0.03, 0.3))
	LowPoly.part(n, LowPoly.cone(0.08, 0.2, 5), Color(1.0, 0.55, 0.15), Vector3(0.05, 0.14, 0.3), Vector3.ZERO, Vector3.ONE, LowPoly.mat(Color(1.0, 0.55, 0.15), 2.5))
	# practice target
	LowPoly.part(n, LowPoly.cyl(0.02, 0.02, 0.5, 5), TerrainModels.WOOD_COL, Vector3(0.5, 0.25, 0.25))
	LowPoly.part(n, LowPoly.cyl(0.16, 0.16, 0.04, 12), Color(0.95, 0.9, 0.8), Vector3(0.5, 0.42, 0.25), Vector3(90, 0, 0))
	LowPoly.part(n, LowPoly.cyl(0.08, 0.08, 0.045, 12), Color(0.85, 0.2, 0.15), Vector3(0.5, 0.42, 0.25), Vector3(90, 0, 0))


func _battle_model(n: Node3D, st: String) -> void:
	var col := Color(0.85, 0.18, 0.15)
	if st == WorldMap.CLEARED:
		col = Color(0.25, 0.7, 0.3)
	elif st == WorldMap.LOCKED:
		col = Color(0.5, 0.5, 0.5)
	# wooden palisade ring with a gap, and a war banner in the middle
	for k in range(11):
		var a := TAU * k / 13.0 + 0.6
		LowPoly.part(n, LowPoly.cyl(0.04, 0.05, 0.42, 5), TerrainModels.WOOD_COL, Vector3(cos(a) * 0.55, 0.21, sin(a) * 0.55))
		LowPoly.part(n, LowPoly.cone(0.05, 0.1, 5), TerrainModels.WOOD_COL.darkened(0.2), Vector3(cos(a) * 0.55, 0.47, sin(a) * 0.55))
	_flag(n, Vector3(0, 0, 0), col, 1.25)
	# crossed swords at the foot of the banner
	for sx in [-1.0, 1.0]:
		LowPoly.part(n, LowPoly.box(0.04, 0.5, 0.012), UnitModels.STEEL, Vector3(0.12 * sx, 0.3, 0.15), Vector3(0, 0, 35 * sx), Vector3.ONE, LowPoly.mat(UnitModels.STEEL, 0.0, 0.3, 0.7))
	if st == WorldMap.OPEN:
		var glow := LowPoly.part(n, LowPoly.cyl(0.62, 0.62, 0.02, 16), col, Vector3(0, 0.02, 0), Vector3.ZERO, Vector3.ONE, LowPoly.mat(Color(col.r, col.g, col.b, 0.45), 1.5))
		glow.name = "Glow"


func _shrine_model(n: Node3D, looted: bool) -> void:
	var stone := Color(0.78, 0.76, 0.7)
	LowPoly.part(n, LowPoly.cyl(0.55, 0.62, 0.12, 8), stone.darkened(0.15), Vector3(0, 0.06, 0))
	for k in range(4):
		var a := TAU * k / 4.0 + PI / 4.0
		LowPoly.part(n, LowPoly.cyl(0.06, 0.07, 0.7, 6), stone, Vector3(cos(a) * 0.35, 0.47, sin(a) * 0.35))
	LowPoly.part(n, LowPoly.cyl(0.0, 0.62, 0.35, 4), Color(0.45, 0.35, 0.6), Vector3(0, 1.0, 0), Vector3(0, 45, 0))
	var gem_col := Color(0.6, 0.6, 0.65) if looted else Color(0.75, 0.45, 1.0)
	var gem := LowPoly.part(n, LowPoly.sphere(0.12, 6, 4), gem_col, Vector3(0, 0.45, 0), Vector3.ZERO, Vector3.ONE, LowPoly.mat(gem_col, 0.0 if looted else 2.5))
	gem.name = "Gem"


func _fog_model(n: Node3D) -> void:
	var fog := Color(0.82, 0.84, 0.88, 0.75)
	for o in [Vector3(-0.3, 0.3, 0), Vector3(0.25, 0.35, 0.1), Vector3(0, 0.55, -0.1), Vector3(0.05, 0.3, 0.3)]:
		LowPoly.part(n, LowPoly.sphere(0.38, 8, 5), fog, o, Vector3.ZERO, Vector3.ONE, LowPoly.mat(fog))


func _flag(n: Node3D, at: Vector3, col: Color, h: float) -> void:
	LowPoly.part(n, LowPoly.cyl(0.025, 0.03, h, 6), TerrainModels.WOOD_COL.darkened(0.2), at + Vector3(0, h / 2.0, 0))
	LowPoly.part(n, LowPoly.sphere(0.04, 6, 4), UnitModels.GOLD, at + Vector3(0, h + 0.02, 0))
	var f := LowPoly.part(n, LowPoly.box(0.02, 0.28, 0.42), col, at + Vector3(0, h - 0.18, 0.22))
	f.name = "Flag"


## The party: the first few party members' class models in a small group.
func _build_party() -> void:
	var members := world.party_members(slot)
	var sig := ""
	for m in members:
		sig += String(m.class_id) + ","
	if sig == _party_sig:
		return
	_party_sig = sig
	for c in _party.get_children():
		c.queue_free()
	var offsets := [Vector3(0, 0, 0.15), Vector3(-0.55, 0, -0.22), Vector3(0.55, 0, -0.22)]
	for i in range(mini(3, members.size())):
		var m := UnitModels.build(members[i].class_id, 0)
		m.scale = Vector3.ONE * 0.85
		m.position = offsets[i]
		_party.add_child(m)
	var banner := Node3D.new()
	banner.position = Vector3(0.0, 0, -0.45)
	_party.add_child(banner)
	_flag(banner, Vector3.ZERO, UnitModels.TEAM_COLORS[0], 1.1)


func _update_rings() -> void:
	if _select_ring == null:
		return
	_select_ring.visible = _places.has(selected)
	_select_ring.scale = Vector3.ONE * PLACE_SCALE
	_hover_ring.scale = Vector3.ONE * PLACE_SCALE
	_hover_ring.visible = _places.has(hovered) and hovered != selected


# --- per frame + input ----------------------------------------------------------

func _process(delta: float) -> void:
	if world == null or _camera == null:
		return
	_time += delta
	var k := clampf(delta * 7.0, 0.0, 1.0)
	_target = _target.lerp(_target_goal, k)
	zoom = lerpf(zoom, _zoom_goal, k)
	_place_camera()
	# party: sits beside its node, walks along roads
	var pp := _to_world(party_pos) + Vector3(1.3, 0, 0.9)
	pp.y = maxf(height_at(party_pos + Vector2(78, 54)), 0.05)
	_party.position = pp
	for c in _party.get_children():
		if c.has_node("Figure"):
			var fig: Node3D = c.get_node("Figure")
			fig.rotation.y = lerp_angle(fig.rotation.y, _party_facing if walking else 0.0, k)
			fig.position.y = 0.06 + (absf(sin(_time * 10.0 + c.position.x * 3.0)) * 0.08 if walking else 0.0)
	# rings, banners
	if _select_ring.visible and _places.has(selected):
		_select_ring.position = (_places[selected] as Node3D).position + Vector3(0, 0.08 + sin(_time * 3.0) * 0.04, 0)
		_select_ring.rotation.y += delta
	if _hover_ring.visible and _places.has(hovered):
		_hover_ring.position = (_places[hovered] as Node3D).position + Vector3(0, 0.06, 0)
	for id in _places:
		var n: Node3D = _places[id]
		var flag := n.get_node_or_null("Flag") as Node3D
		if flag:
			flag.rotation.y = sin(_time * 2.5 + n.position.x) * 0.25
		var gem := n.get_node_or_null("Gem") as Node3D
		if gem:
			gem.position.y = 0.45 + sin(_time * 2.0) * 0.05
			gem.rotation.y += delta
		var glow := n.get_node_or_null("Glow") as Node3D
		if glow:
			var s := 1.0 + sin(_time * 3.0) * 0.08
			glow.scale = Vector3(s, 1, s)


func _cam_distance() -> float:
	return 16.0 * zoom


func _place_camera() -> void:
	var pitch := deg_to_rad(lerpf(42.0, 62.0, clampf((zoom - 0.35) / 1.4, 0.0, 1.0)))
	var dir := Vector3(0, sin(pitch), cos(pitch))
	_camera.position = _target + dir * _cam_distance()
	_camera.look_at(_target, Vector3.UP)


func _clamp_target() -> void:
	var ms := WorldMap.size() * MAP_SCALE
	_target_goal.x = clampf(_target_goal.x, 0.0, ms.x)
	_target_goal.z = clampf(_target_goal.z, 0.0, ms.y)
	_target_goal.y = 0.2


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_goal = clampf(_zoom_goal / 1.12, 0.35, 2.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_goal = clampf(_zoom_goal * 1.12, 0.35, 2.0)
		elif mb.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			if mb.pressed:
				_dragging = true
				_drag_moved = 0.0
			else:
				_dragging = false
				if mb.button_index == MOUSE_BUTTON_LEFT and _drag_moved < 6.0:
					var id := node_at(mb.position)
					if id != "":
						selected = id
						node_selected.emit(id)
		accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging:
			_drag_moved += mm.relative.length()
			# drag the ground: scale pixels to world units at the target distance
			var per_px := 2.0 * _cam_distance() * tan(deg_to_rad(_camera.fov / 2.0)) / maxf(1.0, size.y)
			_target_goal -= Vector3(mm.relative.x, 0, mm.relative.y * 1.3) * per_px
			_clamp_target()
		var h := node_at(mm.position)
		if h != hovered:
			hovered = h
			_update_rings()
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if h != "" else Control.CURSOR_ARROW
			tooltip_text = str(WorldMap.node(h).get("name", "")) if h != "" and status(h) != WorldMap.UNKNOWN else ""


## The visible place under a screen position, or "".
func node_at(screen_pos: Vector2) -> String:
	if _camera == null:
		return ""
	var best := ""
	var best_d := NODE_PICK_PX / clampf(zoom, 0.5, 1.5)
	for id in WorldMap.node_ids():
		if status(id) == WorldMap.HIDDEN:
			continue
		var wp := _to_world(WorldMap.pos(id)) + Vector3(0, 0.3, 0)
		if _camera.is_position_behind(wp):
			continue
		var d := _camera.unproject_position(wp).distance_to(screen_pos)
		if d < best_d:
			best_d = d
			best = id
	return best
