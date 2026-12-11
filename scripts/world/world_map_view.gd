class_name WorldMapView
extends Control
## Draws the world map (placeholder art: parchment, roads, shapes for places) and
## handles clicking, panning (drag) and zooming (mouse wheel). Rules live in WorldMap.

signal node_selected(node_id: String)

const NODE_RADIUS := 22.0
const STEP_TIME := 0.28

const COL_PARCHMENT := Color(0.84, 0.78, 0.62)
const COL_EDGE := Color(0.55, 0.46, 0.32)
const COL_ROAD := Color(0.45, 0.33, 0.2)
const COL_ROAD_FOG := Color(0.45, 0.33, 0.2, 0.35)
const COL_WATER := Color(0.36, 0.55, 0.72)
const COL_MOUNTAIN := Color(0.52, 0.47, 0.42)
const COL_SNOW := Color(0.95, 0.95, 0.97)
const COL_FOREST := Color(0.3, 0.48, 0.28)
const COL_TEXT := Color(0.15, 0.1, 0.06)

var world: WorldState
var slot: int = 0
var selected: String = ""
var hovered: String = ""
var zoom: float = 1.0
var offset: Vector2 = Vector2.ZERO   ## screen position of map point (0, 0)
var party_pos: Vector2 = Vector2.ZERO
var walking := false

var _status: Dictionary = {}
var _dragging := false
var _drag_moved := 0.0
var _time := 0.0


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	resized.connect(_clamp_offset)


func setup(p_world: WorldState, p_slot: int) -> void:
	world = p_world
	slot = p_slot
	party_pos = WorldMap.pos(world.party_node(slot))
	refresh()
	center_on.call_deferred(party_pos)


func refresh() -> void:
	_status = WorldMap.statuses(world)
	queue_redraw()


func status(id: String) -> String:
	return str(_status.get(id, WorldMap.HIDDEN))


func center_on(map_pos: Vector2) -> void:
	offset = size / 2.0 - map_pos * zoom
	_clamp_offset()


func to_screen(map_pos: Vector2) -> Vector2:
	return map_pos * zoom + offset


func to_map(screen_pos: Vector2) -> Vector2:
	return (screen_pos - offset) / zoom


## Animates the party token along a route of node ids, then calls on_done.
func walk(route: Array[String], on_done: Callable = Callable()) -> void:
	if route.size() < 2:
		if on_done.is_valid():
			on_done.call()
		return
	walking = true
	var tw := create_tween()
	for i in range(1, route.size()):
		tw.tween_method(_set_party_pos, WorldMap.pos(route[i - 1]), WorldMap.pos(route[i]), STEP_TIME)
	tw.tween_callback(func():
		walking = false
		if on_done.is_valid():
			on_done.call())


func _set_party_pos(p: Vector2) -> void:
	party_pos = p
	queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()  # the party banner and selection ring bob


# --- input -------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at(mb.position, 1.1)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at(mb.position, 1.0 / 1.1)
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
			offset += mm.relative
			_clamp_offset()
		var h := node_at(mm.position)
		if h != hovered:
			hovered = h
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if h != "" else Control.CURSOR_ARROW
			tooltip_text = str(WorldMap.node(h).get("name", "")) if h != "" and status(h) != WorldMap.UNKNOWN else ""


func _zoom_at(screen_pos: Vector2, factor: float) -> void:
	var before := to_map(screen_pos)
	zoom = clampf(zoom * factor, _min_zoom(), 2.0)
	offset = screen_pos - before * zoom
	_clamp_offset()


func _min_zoom() -> float:
	var ms := WorldMap.size()
	if size.x <= 0 or size.y <= 0:
		return 0.4
	return clampf(minf(size.x / ms.x, size.y / ms.y), 0.3, 1.0)


func _clamp_offset() -> void:
	var ms := WorldMap.size() * zoom
	for axis in [0, 1]:
		if ms[axis] <= size[axis]:
			offset[axis] = (size[axis] - ms[axis]) / 2.0
		else:
			offset[axis] = clampf(offset[axis], size[axis] - ms[axis], 0.0)
	queue_redraw()


## The visible node under a screen position, or "".
func node_at(screen_pos: Vector2) -> String:
	var best := ""
	var best_d := (NODE_RADIUS + 6.0) * zoom
	for id in WorldMap.node_ids():
		if status(id) == WorldMap.HIDDEN:
			continue
		var d := to_screen(WorldMap.pos(id)).distance_to(screen_pos)
		if d < best_d:
			best_d = d
			best = id
	return best


# --- drawing -----------------------------------------------------------------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.18, 0.15, 0.12))
	var ms := WorldMap.size()
	draw_rect(Rect2(to_screen(Vector2.ZERO), ms * zoom), COL_PARCHMENT)
	draw_rect(Rect2(to_screen(Vector2.ZERO), ms * zoom), COL_EDGE, false, 4.0)
	_draw_decor()
	_draw_roads()
	for id in WorldMap.node_ids():
		_draw_node(id)
	_draw_party()


func _draw_decor() -> void:
	for d in WorldMap.data().get("decor", []):
		var pts := PackedVector2Array()
		for p in d.get("points", []):
			pts.append(to_screen(Vector2(float(p[0]), float(p[1]))))
		match str(d.get("type", "")):
			"river":
				draw_polyline(pts, COL_WATER, float(d.get("width", 20)) * zoom, true)
			"lake":
				if pts.size() >= 3:
					draw_colored_polygon(pts, COL_WATER)
			"mountains":
				for p in pts:
					var s := 26.0 * zoom
					draw_colored_polygon(PackedVector2Array([p + Vector2(-s, s * 0.6), p + Vector2(0, -s), p + Vector2(s, s * 0.6)]), COL_MOUNTAIN)
					draw_colored_polygon(PackedVector2Array([p + Vector2(-s * 0.3, -s * 0.47), p + Vector2(0, -s), p + Vector2(s * 0.3, -s * 0.47)]), COL_SNOW)
			"forest":
				for p in pts:
					for o in [Vector2(-14, 6), Vector2(12, 8), Vector2(0, -8)]:
						draw_circle(p + o * zoom, 14.0 * zoom, COL_FOREST)


func _draw_roads() -> void:
	for l in WorldMap.links():
		var a := str(l[0])
		var b := str(l[1])
		var sa := status(a)
		var sb := status(b)
		if sa == WorldMap.HIDDEN or sb == WorldMap.HIDDEN:
			continue
		var known := _is_known(sa) and _is_known(sb)
		var pa := to_screen(WorldMap.pos(a))
		var pb := to_screen(WorldMap.pos(b))
		if known:
			draw_line(pa, pb, COL_ROAD, 6.0 * zoom, true)
		else:
			draw_dashed_line(pa, pb, COL_ROAD_FOG, 4.0 * zoom, 12.0 * zoom, true, true)


func _is_known(s: String) -> bool:
	return s in [WorldMap.OPEN, WorldMap.CLEARED, WorldMap.PLACE]


func _draw_node(id: String) -> void:
	var st := status(id)
	if st == WorldMap.HIDDEN:
		return
	var c := to_screen(WorldMap.pos(id))
	var r := NODE_RADIUS * zoom
	var font := get_theme_default_font()
	var fs := int(clampf(15.0 * zoom, 9.0, 24.0))
	if id == selected:
		draw_arc(c, r + (7.0 + sin(_time * 4.0) * 2.0) * zoom, 0, TAU, 40, Color(1, 0.85, 0.2), 3.0 * zoom, true)
	elif id == hovered:
		draw_arc(c, r + 6.0 * zoom, 0, TAU, 40, Color(1, 1, 1, 0.7), 2.0 * zoom, true)
	if st == WorldMap.UNKNOWN:
		draw_circle(c, r * 0.8, Color(0.4, 0.36, 0.3))
		draw_string(font, c + Vector2(-fs * 0.3, fs * 0.35), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, COL_PARCHMENT)
		return
	var fill := _node_color(id, st)
	var outline := Color(0.12, 0.08, 0.05)
	var shape := _node_shape(WorldMap.node_type(id), c, r)
	draw_colored_polygon(shape, fill)
	shape.append(shape[0])
	draw_polyline(shape, outline, 2.0 * zoom, true)
	var glyph := _node_glyph(id, st)
	if glyph != "":
		var gw := font.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, c + Vector2(-gw / 2.0, fs * 0.35), glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	var label := str(WorldMap.node(id).get("name", id))
	var lw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var lp := c + Vector2(-lw / 2.0, r + fs + 4.0 * zoom)
	draw_rect(Rect2(lp + Vector2(-4, -fs), Vector2(lw + 8, fs + 6)), Color(0.95, 0.92, 0.82, 0.85))
	draw_string(font, lp, label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, COL_TEXT)


func _node_color(id: String, st: String) -> Color:
	match st:
		WorldMap.OPEN: return Color(0.78, 0.18, 0.15)
		WorldMap.CLEARED: return Color(0.25, 0.6, 0.3)
		WorldMap.LOCKED: return Color(0.45, 0.45, 0.45)
	match WorldMap.node_type(id):
		WorldMap.TYPE_TOWN: return Color(0.25, 0.42, 0.7)
		WorldMap.TYPE_CAMP: return Color(0.7, 0.55, 0.25)
		WorldMap.TYPE_LANDMARK:
			return Color(0.45, 0.4, 0.5) if world.flags.get("looted_" + id, false) else Color(0.55, 0.3, 0.7)
	return Color(0.5, 0.5, 0.5)


func _node_glyph(id: String, st: String) -> String:
	match st:
		WorldMap.OPEN: return "!"
		WorldMap.CLEARED: return "v"
		WorldMap.LOCKED: return "x"
	if WorldMap.node_type(id) == WorldMap.TYPE_TOWN and WorldMap.node(id).has("recruit_cost"):
		return "+"
	return ""


func _node_shape(type: String, c: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	match type:
		WorldMap.TYPE_BATTLE:  # diamond
			pts = PackedVector2Array([c + Vector2(0, -r * 1.15), c + Vector2(r * 1.15, 0), c + Vector2(0, r * 1.15), c + Vector2(-r * 1.15, 0)])
		WorldMap.TYPE_TOWN:  # house
			pts = PackedVector2Array([c + Vector2(-r, r * 0.8), c + Vector2(-r, -r * 0.2), c + Vector2(0, -r * 1.05), c + Vector2(r, -r * 0.2), c + Vector2(r, r * 0.8)])
		WorldMap.TYPE_CAMP:  # tent
			pts = PackedVector2Array([c + Vector2(-r * 1.1, r * 0.8), c + Vector2(0, -r), c + Vector2(r * 1.1, r * 0.8)])
		WorldMap.TYPE_LANDMARK:  # star
			for i in range(10):
				var rr := r * (1.1 if i % 2 == 0 else 0.5)
				var a := -PI / 2.0 + i * PI / 5.0
				pts.append(c + Vector2(cos(a), sin(a)) * rr)
		_:
			for i in range(16):
				pts.append(c + Vector2(cos(i * TAU / 16.0), sin(i * TAU / 16.0)) * r)
	return pts


func _draw_party() -> void:
	var base := to_screen(party_pos) + Vector2(NODE_RADIUS * 0.9, -NODE_RADIUS * 0.6) * zoom
	var bob := 0.0 if walking else sin(_time * 3.0) * 2.0
	var top := base + Vector2(0, (-34.0 + bob) * zoom)
	draw_line(base, top, Color(0.2, 0.15, 0.1), 3.0 * zoom, true)
	draw_colored_polygon(PackedVector2Array([top, top + Vector2(22, 6) * zoom, top + Vector2(0, 14) * zoom]), Color(0.2, 0.4, 0.9))
	draw_circle(base, 4.0 * zoom, Color(0.2, 0.15, 0.1))
