class_name BoardView
extends Control
## Draws the hex battlefield and placeholder units, and turns mouse input into cell
## events. Pure presentation: it never changes the BattleState.

signal cell_clicked(cell: Vector2i, button: int)
signal cell_hovered(cell: Vector2i)

const TEAM_COLORS: Array[Color] = [Color(0.25, 0.5, 0.95), Color(0.88, 0.25, 0.22), Color(0.3, 0.75, 0.35), Color(0.9, 0.75, 0.2)]
const MOVE_COLOR := Color(0.35, 0.65, 1.0, 0.42)
const ATTACK_COLOR := Color(1.0, 0.15, 0.15, 0.45)
const TARGET_COLOR := Color(1.0, 0.85, 0.2, 0.55)
const DANGER_COLOR := Color(0.75, 0.1, 0.6, 0.22)
const INK := Color(0.08, 0.09, 0.12)

var state: BattleState
var move_cells: Dictionary = {}
var attack_cells: Dictionary = {}
var target_cells: Dictionary = {}
var danger_cells: Dictionary = {}
var path: Array[Vector2i] = []
var selected_id: int = -1
var hover_cell := Vector2i(-1, -1)
var anim_pos: Dictionary = {}   ## unit id -> pixel position override while animating

var hex_w: float = 48.0         ## on-screen hex width in pixels
var origin := Vector2.ZERO
var _floats: Array = []         ## floating combat text: {pos, text, color, t}
var _font: Font


func _ready() -> void:
	_font = ThemeDB.fallback_font
	mouse_filter = Control.MOUSE_FILTER_STOP
	resized.connect(queue_redraw)


func clear_overlays() -> void:
	move_cells = {}
	attack_cells = {}
	target_cells = {}
	path = []
	queue_redraw()


func cell_center(p: Vector2i) -> Vector2:
	return origin + HexGrid.center(p) * hex_w


func cell_at_pixel(v: Vector2) -> Vector2i:
	return HexGrid.cell_at((v - origin) / hex_w)


func add_float(cell: Vector2i, text: String, col: Color) -> void:
	_floats.append({"pos": cell_center(cell), "text": text, "color": col, "t": 0.0})


func _process(delta: float) -> void:
	if _floats.is_empty():
		return
	for f in _floats:
		f["t"] += delta
	_floats = _floats.filter(func(f): return f["t"] < 1.2)
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if state == null:
		return
	if event is InputEventMouseMotion:
		var c := cell_at_pixel(event.position)
		if c != hover_cell:
			hover_cell = c
			cell_hovered.emit(c)
			queue_redraw()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT:
			var c := cell_at_pixel(event.position)
			cell_clicked.emit(c, event.button_index)
			accept_event()


func _layout() -> void:
	var bs := HexGrid.board_size(state.width, state.height)
	hex_w = maxf(8.0, floorf(minf((size.x - 16.0) / bs.x, (size.y - 16.0) / bs.y)))
	origin = ((size - bs * hex_w) / 2.0).floor()


func _draw() -> void:
	if state == null:
		return
	_layout()
	var r := hex_w * HexGrid.RADIUS
	for y in range(state.height):
		for x in range(state.width):
			var p := Vector2i(x, y)
			var t := state.terrain_at(p)
			var c := cell_center(p)
			var col := t.color
			if (x + y) % 2 == 0:
				col = col.lightened(0.04)
			draw_colored_polygon(HexGrid.corners(c, r), col)
			_draw_glyph(t.glyph, c, r)
	for p in danger_cells:
		draw_colored_polygon(HexGrid.corners(cell_center(p), r), DANGER_COLOR)
	for p in move_cells:
		draw_colored_polygon(HexGrid.corners(cell_center(p), r), MOVE_COLOR)
	for p in attack_cells:
		draw_colored_polygon(HexGrid.corners(cell_center(p), r), ATTACK_COLOR)
	for p in target_cells:
		draw_colored_polygon(HexGrid.corners(cell_center(p), r), TARGET_COLOR)
	# grid lines
	for y in range(state.height):
		for x in range(state.width):
			var pts := HexGrid.corners(cell_center(Vector2i(x, y)), r)
			pts.append(pts[0])
			draw_polyline(pts, Color(0, 0, 0, 0.18), 1.0)
	if path.size() > 1:
		var pts := PackedVector2Array()
		for p in path:
			pts.append(cell_center(p))
		draw_polyline(pts, Color(1, 1, 1, 0.85), maxf(2.0, hex_w * 0.08))
		draw_circle(pts[pts.size() - 1], hex_w * 0.09, Color.WHITE)
	if state.in_bounds(hover_cell):
		var hp := HexGrid.corners(cell_center(hover_cell), r * 0.94)
		hp.append(hp[0])
		draw_polyline(hp, Color(1, 1, 0.6, 0.9), 2.0)
	for u in state.units:
		if u.is_on_map():
			_draw_unit(u)
	for f in _floats:
		var a := 1.0 - float(f["t"]) / 1.2
		var fp: Vector2 = f["pos"] + Vector2(-hex_w * 0.3, -hex_w * 0.35 - float(f["t"]) * hex_w * 0.5)
		var fc: Color = f["color"]
		fc.a = a
		draw_string_outline(_font, fp, f["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, int(hex_w * 0.38), 4, Color(0, 0, 0, a))
		draw_string(_font, fp, f["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, int(hex_w * 0.38), fc)


func _draw_glyph(glyph: StringName, c: Vector2, r: float) -> void:
	match glyph:
		&"trees":
			for off in [Vector2(-0.28, 0.1), Vector2(0.22, 0.18), Vector2(0.0, -0.22)]:
				var b: Vector2 = c + off * r
				draw_colored_polygon(PackedVector2Array([b + Vector2(0, -0.32) * r, b + Vector2(0.22, 0.12) * r, b + Vector2(-0.22, 0.12) * r]), Color(0.12, 0.36, 0.17))
		&"peak":
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -0.6) * r, c + Vector2(0.62, 0.42) * r, c + Vector2(-0.62, 0.42) * r]), Color(0.47, 0.38, 0.3))
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -0.6) * r, c + Vector2(0.2, -0.26) * r, c + Vector2(-0.2, -0.26) * r]), Color(0.96, 0.95, 0.92))
		&"waves":
			for k in [-0.25, 0.2]:
				draw_arc(c + Vector2(-0.2, k) * r, 0.18 * r, PI * 1.1, PI * 1.9, 6, Color(1, 1, 1, 0.45), 1.5)
				draw_arc(c + Vector2(0.2, k) * r, 0.18 * r, PI * 1.1, PI * 1.9, 6, Color(1, 1, 1, 0.45), 1.5)
		&"planks":
			for k in [-0.3, 0.0, 0.3]:
				draw_line(c + Vector2(-0.6, k) * r, c + Vector2(0.6, k) * r, Color(0.4, 0.27, 0.15), 2.0)
		&"fort":
			draw_rect(Rect2(c - Vector2(0.45, 0.3) * r, Vector2(0.9, 0.65) * r), Color(0.36, 0.36, 0.4))
			for k in [-0.45, -0.1, 0.25]:
				draw_rect(Rect2(c + Vector2(k, -0.48) * r, Vector2(0.2, 0.2) * r), Color(0.36, 0.36, 0.4))
		&"house":
			draw_rect(Rect2(c + Vector2(-0.35, -0.05) * r, Vector2(0.7, 0.45) * r), Color(0.85, 0.75, 0.55))
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -0.5) * r, c + Vector2(0.48, -0.05) * r, c + Vector2(-0.48, -0.05) * r]), Color(0.7, 0.25, 0.2))
		&"bricks":
			for k in [-0.35, 0.0, 0.35]:
				draw_line(c + Vector2(-0.7, k) * r, c + Vector2(0.7, k) * r, Color(0, 0, 0, 0.25), 1.5)
		&"gate":
			draw_rect(Rect2(c - Vector2(0.3, 0.45) * r, Vector2(0.6, 0.9) * r), Color(0.45, 0.3, 0.16))
			draw_line(c + Vector2(0, -0.45) * r, c + Vector2(0, 0.45) * r, INK, 1.5)
		&"road":
			draw_circle(c, 0.12 * r, Color(0.7, 0.62, 0.45))
		&"door":
			draw_rect(Rect2(c - Vector2(0.32, 0.5) * r, Vector2(0.64, 1.0) * r), Color(0.42, 0.27, 0.14))
			draw_circle(c + Vector2(0.16, 0.05) * r, 0.07 * r, Color(0.95, 0.8, 0.3))
		&"chest":
			draw_rect(Rect2(c - Vector2(0.4, 0.22) * r, Vector2(0.8, 0.5) * r), Color(0.55, 0.33, 0.14))
			draw_rect(Rect2(c - Vector2(0.4, 0.22) * r, Vector2(0.8, 0.5) * r), INK, false, 1.5)
			draw_rect(Rect2(c - Vector2(0.07, 0.05) * r, Vector2(0.14, 0.16) * r), Color(0.95, 0.8, 0.3))


func _draw_unit(u: BattleUnit) -> void:
	var c: Vector2 = anim_pos.get(u.id, cell_center(u.pos))
	var s := hex_w * 0.32
	var col: Color = TEAM_COLORS[u.team % TEAM_COLORS.size()]
	if u.done:
		col = col.lerp(Color(0.45, 0.45, 0.45), 0.6)
	var pts := _shape_points(u.cls.shape, c, s)
	if pts.is_empty():
		draw_circle(c, s, col)
		draw_arc(c, s, 0, TAU, 24, INK, 2.0)
	else:
		draw_colored_polygon(pts, col)
		var outline := pts.duplicate()
		outline.append(pts[0])
		draw_polyline(outline, INK, 2.0)
	if u.id == selected_id:
		draw_arc(c, s * 1.35, 0, TAU, 32, Color(1, 1, 0.5), 2.5)
	var fs := int(hex_w * 0.32)
	var letter_pos := c + Vector2(-fs * 0.32, fs * 0.36)
	draw_string(_font, letter_pos, u.cls.letter, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	# HP bar
	var bw := hex_w * 0.62
	var bar := Rect2(c + Vector2(-bw / 2.0, s + 2.0), Vector2(bw, maxf(3.0, hex_w * 0.07)))
	draw_rect(bar, Color(0, 0, 0, 0.7))
	var frac := clampf(float(u.hp) / float(maxi(1, u.max_hp())), 0.0, 1.0)
	var hp_col := Color(0.3, 0.9, 0.35) if frac > 0.5 else (Color(0.95, 0.8, 0.2) if frac > 0.25 else Color(0.95, 0.3, 0.2))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), hp_col)
	# Status dots (poison, disarmed) above the unit, and a badge when carrying an ally.
	var k := 0
	for st in u.statuses:
		var sc := Color(str(GameData.statuses.get(st, {}).get("color", "#ffffff")))
		draw_circle(c + Vector2(-s + k * hex_w * 0.14, -s - 3.0), maxf(2.5, hex_w * 0.06), sc)
		k += 1
	if u.carrying >= 0:
		var bc := c + Vector2(s * 0.95, -s * 0.95)
		draw_circle(bc, maxf(4.0, hex_w * 0.12), TEAM_COLORS[u.team % TEAM_COLORS.size()].lightened(0.4))
		draw_arc(bc, maxf(4.0, hex_w * 0.12), 0, TAU, 16, INK, 1.5)


func _shape_points(shape: StringName, c: Vector2, s: float) -> PackedVector2Array:
	match shape:
		&"square":
			return PackedVector2Array([c + Vector2(-s, -s) * 0.85, c + Vector2(s, -s) * 0.85, c + Vector2(s, s) * 0.85, c + Vector2(-s, s) * 0.85])
		&"diamond":
			return PackedVector2Array([c + Vector2(0, -s * 1.1), c + Vector2(s, 0), c + Vector2(0, s * 1.1), c + Vector2(-s, 0)])
		&"triangle":
			return PackedVector2Array([c + Vector2(0, -s * 1.1), c + Vector2(s * 1.05, s * 0.8), c + Vector2(-s * 1.05, s * 0.8)])
		&"pentagon", &"hexagon", &"octagon":
			var n := 5 if shape == &"pentagon" else (6 if shape == &"hexagon" else 8)
			var pts := PackedVector2Array()
			for k in range(n):
				var a := -PI / 2.0 + TAU * k / n
				pts.append(c + Vector2(cos(a), sin(a)) * s)
			return pts
		&"star":
			var pts := PackedVector2Array()
			for k in range(10):
				var a := -PI / 2.0 + TAU * k / 10.0
				var rr := s * (1.1 if k % 2 == 0 else 0.5)
				pts.append(c + Vector2(cos(a), sin(a)) * rr)
			return pts
	return PackedVector2Array()  # circle
