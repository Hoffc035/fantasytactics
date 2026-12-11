class_name TerrainModels
extends RefCounted
## 3D hex tiles for the battle board: one merged mesh of hex prisms (vertex coloured),
## plus low-poly props per terrain glyph (trees, rocks, houses, towers, bridge...).
## World units: a hex is HEX_W wide; HexGrid.center() * HEX_W gives X/Z.

const HEX_W := 2.0
const BASE_Y := -0.7     ## bottom of every tile prism

## Height of a tile's walkable top, by terrain id (units stand at this height).
const HEIGHTS := {
	"plain": 0.3, "road": 0.28, "forest": 0.34, "mountain": 0.95, "river": -0.12, "water": -0.35,
	"bridge": 0.32, "fort": 0.5, "village": 0.36, "wall": 1.35, "gate": 0.5, "floor": 0.42,
	"door": 0.42, "chest": 0.42,
}
const WATER_LEVEL := {"river": 0.06, "water": 0.04, "bridge": 0.06}
const BED_COLOR := {"river": Color(0.62, 0.58, 0.42), "water": Color(0.25, 0.32, 0.36), "bridge": Color(0.62, 0.58, 0.42)}

const TREE_GREEN := Color(0.16, 0.42, 0.2)
const TREE_GREEN2 := Color(0.22, 0.5, 0.22)
const ROCK := Color(0.52, 0.47, 0.42)
const SNOW := Color(0.96, 0.96, 0.98)
const STONE := Color(0.6, 0.6, 0.62)
const ROOF := Color(0.72, 0.26, 0.2)


static func top_height(t: TerrainDef) -> float:
	return float(HEIGHTS.get(String(t.id), 0.3))


## Height a unit stands at on this terrain (bridges carry units over the river).
static func stand_height(t: TerrainDef) -> float:
	if String(t.id) == "bridge":
		return 0.32
	return top_height(t)


static func world_center(p: Vector2i) -> Vector3:
	var c := HexGrid.center(p) * HEX_W
	return Vector3(c.x, 0.0, c.y)


static func tile_color(t: TerrainDef, p: Vector2i) -> Color:
	var col: Color = BED_COLOR.get(String(t.id), t.color).darkened(0.14)
	var v := LowPoly.cell_rand(p) - 0.5
	return col.lightened(v * 0.12) if v > 0 else col.darkened(-v * 0.12)


## Adds the hex prisms for every cell of the board to one SurfaceTool mesh.
static func build_tiles(state: BattleState) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := HEX_W * HexGrid.RADIUS
	for y in range(state.height):
		for x in range(state.width):
			var p := Vector2i(x, y)
			var t := state.terrain_at(p)
			var h := top_height(t)
			if String(t.id) == "bridge":
				h = HEIGHTS["river"]
			_add_prism(st, world_center(p), r * 0.985, BASE_Y, h, tile_color(t, p))
	st.generate_normals()
	return st.commit()


static func _add_prism(st: SurfaceTool, c: Vector3, r: float, y0: float, y1: float, col: Color) -> void:
	var top := c + Vector3(0, y1, 0)
	# top face plus a slightly lower, darker bevel ring for a chunky look
	var inner := r * 0.88
	var drop := Vector3(0, 0.05, 0)
	var bc := col.darkened(0.1)
	for k in range(6):
		var a := LowPoly.hex_corner(top, inner, k)
		var b := LowPoly.hex_corner(top, inner, (k + 1) % 6)
		tri(st, top, b, a, col, col, col, Vector3.UP)
		var ao := LowPoly.hex_corner(top - drop, r, k)
		var bo := LowPoly.hex_corner(top - drop, r, (k + 1) % 6)
		tri(st, a, b, bo, col, col, bc, Vector3.UP)
		tri(st, a, bo, ao, col, bc, bc, Vector3.UP)
	# sides, shaded darker towards the bottom
	var side := col.darkened(0.3)
	var low := side.darkened(0.45)
	for k in range(6):
		var a := LowPoly.hex_corner(top - drop, r, k)
		var b := LowPoly.hex_corner(top - drop, r, (k + 1) % 6)
		var a0 := Vector3(a.x, y0, a.z)
		var b0 := Vector3(b.x, y0, b.z)
		var outw := Vector3((a.x + b.x) / 2.0 - c.x, 0, (a.z + b.z) / 2.0 - c.z)
		tri(st, a, b, b0, side, side, low, outw)
		tri(st, a, b0, a0, side, low, low, outw)


## Adds a triangle wound so its front face points along `want` (Godot treats
## clockwise triangles as front-facing).
static func tri(st: SurfaceTool, a: Vector3, b: Vector3, d: Vector3, ca: Color, cb: Color, cd: Color, want: Vector3) -> void:
	var n := (b - a).cross(d - a)
	if n.dot(want) > 0.0:
		var t := b
		b = d
		d = t
		var tc := cb
		cb = cd
		cd = tc
	st.set_color(ca)
	st.add_vertex(a)
	st.set_color(cb)
	st.add_vertex(b)
	st.set_color(cd)
	st.add_vertex(d)


## Translucent water surfaces for river / deep water / bridge cells, one mesh.
static func build_water(state: BattleState) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := HEX_W * HexGrid.RADIUS
	var any := false
	for y in range(state.height):
		for x in range(state.width):
			var p := Vector2i(x, y)
			var t := state.terrain_at(p)
			if not WATER_LEVEL.has(String(t.id)):
				continue
			any = true
			var c := world_center(p) + Vector3(0, WATER_LEVEL[String(t.id)], 0)
			var col: Color = t.color if String(t.id) != "bridge" else state.terrain_at(p).color
			if String(t.id) == "bridge":
				col = Color(0.29, 0.58, 0.84)
			col.a = 0.78
			for k in range(6):
				tri(st, c, LowPoly.hex_corner(c, r, (k + 1) % 6), LowPoly.hex_corner(c, r, k), col, col, col, Vector3.UP)
	if not any:
		return null
	st.generate_normals()
	return st.commit()


## Dark hex outlines on top of every tile.
static func build_grid_lines(state: BattleState) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_LINES)
	var r := HEX_W * HexGrid.RADIUS * 0.985
	for y in range(state.height):
		for x in range(state.width):
			var p := Vector2i(x, y)
			var t := state.terrain_at(p)
			var h := top_height(t) - 0.035
			if WATER_LEVEL.has(String(t.id)):
				h = WATER_LEVEL[String(t.id)] + 0.005
			var c := world_center(p) + Vector3(0, h + 0.01, 0)
			for k in range(6):
				st.set_color(Color(0, 0, 0, 0.28))
				st.add_vertex(LowPoly.hex_corner(c, r, k))
				st.add_vertex(LowPoly.hex_corner(c, r, (k + 1) % 6))
	return st.commit()


## Props for one cell (trees, rocks, buildings). Returns null for bare terrain.
## Props sit near the hex edge so a unit standing in the middle stays visible.
static func build_prop(t: TerrainDef, p: Vector2i) -> Node3D:
	var n := Node3D.new()
	var y := top_height(t)
	var rr := HEX_W * HexGrid.RADIUS
	var rot := LowPoly.cell_rand(p, 3) * 60.0
	n.rotation_degrees.y = rot
	match String(t.glyph):
		"trees":
			for k in range(3):
				var a := deg_to_rad(120.0 * k + 30.0)
				var d := rr * (0.55 + LowPoly.cell_rand(p, k) * 0.15)
				_tree(n, Vector3(cos(a) * d, y, sin(a) * d), 0.8 + LowPoly.cell_rand(p, 10 + k) * 0.35)
		"peak":
			_rock(n, Vector3(rr * 0.55, y, -rr * 0.25), 0.95, true)
			_rock(n, Vector3(-rr * 0.5, y, rr * 0.3), 0.7, true)
			_rock(n, Vector3(-rr * 0.2, y, -rr * 0.6), 0.5, false)
		"planks":
			n.rotation_degrees.y = 0.0
			_bridge(n)
		"fort":
			for k in range(3):
				var a := deg_to_rad(120.0 * k - 90.0)
				_tower(n, Vector3(cos(a) * rr * 0.62, y, sin(a) * rr * 0.62))
			LowPoly.part(n, LowPoly.cyl(rr * 0.66, rr * 0.7, 0.18, 6), STONE.darkened(0.1), Vector3(0, y + 0.02, 0), Vector3(0, 30, 0))
		"house":
			_house(n, Vector3(rr * 0.5, y, -rr * 0.3), 1.0)
			_house(n, Vector3(-rr * 0.45, y, rr * 0.35), 0.75)
			LowPoly.part(n, LowPoly.cyl(0.12, 0.14, 0.3, 6), STONE, Vector3(-rr * 0.35, y + 0.15, -rr * 0.45))
		"bricks":
			for k in range(6):
				var a := deg_to_rad(60.0 * k)
				LowPoly.part(n, LowPoly.box(0.32, 0.25, 0.32), STONE.darkened(0.25), Vector3(cos(a) * rr * 0.62, y + 0.12, sin(a) * rr * 0.62), Vector3(0, -rad_to_deg(a), 0))
		"gate":
			n.rotation_degrees.y = 0.0
			for sx in [-1.0, 1.0]:
				LowPoly.part(n, LowPoly.box(0.42, 1.5, 0.5), STONE.darkened(0.15), Vector3(0, y + 0.75, sx * rr * 0.62))
				LowPoly.part(n, LowPoly.cone(0.34, 0.42, 4), Color(0.35, 0.3, 0.35), Vector3(0, y + 1.71, sx * rr * 0.62), Vector3(0, 45, 0))
			LowPoly.part(n, LowPoly.box(0.42, 0.3, rr * 1.7), STONE.darkened(0.2), Vector3(0, y + 1.45, 0))
			LowPoly.part(n, LowPoly.box(0.06, 0.5, rr * 0.9), WOOD_COL, Vector3(-0.15, y + 1.05, 0))
		"door":
			n.rotation_degrees.y = 0.0
			LowPoly.part(n, LowPoly.box(0.22, 1.2, 1.3), Color(0.42, 0.27, 0.14), Vector3(0, y + 0.6, 0))
			LowPoly.part(n, LowPoly.box(0.25, 0.08, 1.34), Color(0.25, 0.25, 0.28), Vector3(0, y + 0.95, 0))
			LowPoly.part(n, LowPoly.box(0.25, 0.08, 1.34), Color(0.25, 0.25, 0.28), Vector3(0, y + 0.3, 0))
			LowPoly.part(n, LowPoly.sphere(0.06, 6, 4), UnitModels.GOLD, Vector3(0.14, y + 0.6, 0.35))
			for sz in [-1.0, 1.0]:
				LowPoly.part(n, LowPoly.box(0.4, 1.5, 0.3), STONE.darkened(0.2), Vector3(0, y + 0.75, sz * 0.78))
		"chest":
			_chest(n, Vector3(rr * 0.42, y, rr * 0.2))
		"road":
			for k in range(4):
				var a := LowPoly.cell_rand(p, 20 + k) * TAU
				var d := rr * (0.2 + LowPoly.cell_rand(p, 30 + k) * 0.55)
				LowPoly.part(n, LowPoly.cyl(0.08, 0.1, 0.04, 5), Color(0.7, 0.66, 0.58), Vector3(cos(a) * d, y + 0.01, sin(a) * d))
		_:
			if String(t.id) == "plain":
				for k in range(3):
					if LowPoly.cell_rand(p, 40 + k) < 0.5:
						continue
					var a := LowPoly.cell_rand(p, 50 + k) * TAU
					var d := rr * (0.45 + LowPoly.cell_rand(p, 60 + k) * 0.3)
					_tuft(n, Vector3(cos(a) * d, y, sin(a) * d), LowPoly.cell_rand(p, 70 + k) < 0.15)
			else:
				n.free()
				return null
	return n


const WOOD_COL := Color(0.48, 0.32, 0.18)


static func _tree(n: Node3D, at: Vector3, s: float) -> void:
	LowPoly.part(n, LowPoly.cyl(0.05 * s, 0.07 * s, 0.3 * s, 5), WOOD_COL.darkened(0.2), at + Vector3(0, 0.15 * s, 0))
	LowPoly.part(n, LowPoly.cone(0.34 * s, 0.55 * s, 7), TREE_GREEN, at + Vector3(0, 0.5 * s, 0))
	LowPoly.part(n, LowPoly.cone(0.26 * s, 0.45 * s, 7), TREE_GREEN2, at + Vector3(0, 0.82 * s, 0))
	LowPoly.part(n, LowPoly.cone(0.16 * s, 0.32 * s, 7), TREE_GREEN2.lightened(0.1), at + Vector3(0, 1.08 * s, 0))


static func _rock(n: Node3D, at: Vector3, s: float, snow: bool) -> void:
	LowPoly.part(n, LowPoly.cyl(0.04, 0.42 * s, 0.9 * s, 5), ROCK, at + Vector3(0, 0.45 * s, 0), Vector3(0, 17, 4))
	if snow:
		LowPoly.part(n, LowPoly.cyl(0.0, 0.16 * s, 0.33 * s, 5), SNOW, at + Vector3(0.005, 0.76 * s, 0), Vector3(0, 17, 4))


static func _tuft(n: Node3D, at: Vector3, flower: bool) -> void:
	for k in range(3):
		var a := TAU * k / 3.0
		LowPoly.part(n, LowPoly.cone(0.035, 0.18, 4), TREE_GREEN2.lightened(0.15), at + Vector3(cos(a) * 0.04, 0.09, sin(a) * 0.04), Vector3(cos(a) * 15, 0, sin(a) * 15))
	if flower:
		LowPoly.part(n, LowPoly.sphere(0.03, 6, 4), Color(0.95, 0.75, 0.2), at + Vector3(0, 0.18, 0))


static func _house(n: Node3D, at: Vector3, s: float) -> void:
	LowPoly.part(n, LowPoly.box(0.55 * s, 0.4 * s, 0.45 * s), Color(0.9, 0.82, 0.62), at + Vector3(0, 0.2 * s, 0))
	LowPoly.part(n, LowPoly.prism(0.66 * s, 0.32 * s, 0.52 * s), ROOF, at + Vector3(0, 0.56 * s, 0))
	LowPoly.part(n, LowPoly.box(0.12 * s, 0.2 * s, 0.02), WOOD_COL, at + Vector3(0, 0.1 * s, 0.23 * s))
	LowPoly.part(n, LowPoly.box(0.08 * s, 0.25 * s, 0.08 * s), STONE, at + Vector3(0.18 * s, 0.72 * s, -0.08 * s))


static func _tower(n: Node3D, at: Vector3) -> void:
	LowPoly.part(n, LowPoly.cyl(0.24, 0.27, 0.9, 7), STONE, at + Vector3(0, 0.45, 0))
	LowPoly.part(n, LowPoly.cyl(0.29, 0.29, 0.12, 7), STONE.darkened(0.15), at + Vector3(0, 0.94, 0))
	LowPoly.part(n, LowPoly.cone(0.3, 0.42, 7), Color(0.3, 0.33, 0.5), at + Vector3(0, 1.21, 0))
	LowPoly.part(n, LowPoly.box(0.025, 0.22, 0.025), WOOD_COL, at + Vector3(0, 1.5, 0))
	LowPoly.part(n, LowPoly.box(0.01, 0.1, 0.16), Color(0.95, 0.85, 0.3), at + Vector3(0, 1.56, 0.08))


static func _bridge(n: Node3D) -> void:
	var y := 0.32
	var rr := HEX_W * HexGrid.RADIUS
	var length := HEX_W * 1.02
	for k in range(9):
		var z := lerpf(-0.6, 0.6, k / 8.0)
		var c := WOOD_COL.lightened(0.08 if k % 2 == 0 else 0.0)
		LowPoly.part(n, LowPoly.box(length, 0.06, 0.13), c, Vector3(0, y - 0.03, z))
	for sz in [-1.0, 1.0]:
		LowPoly.part(n, LowPoly.box(length, 0.05, 0.05), WOOD_COL.darkened(0.25), Vector3(0, y + 0.25, sz * 0.66))
		for sx in [-1.0, 0.0, 1.0]:
			LowPoly.part(n, LowPoly.box(0.07, 0.75, 0.07), WOOD_COL.darkened(0.3), Vector3(sx * rr * 0.75, y - 0.1, sz * 0.66))


static func _chest(n: Node3D, at: Vector3) -> void:
	LowPoly.part(n, LowPoly.box(0.46, 0.26, 0.32), Color(0.55, 0.33, 0.14), at + Vector3(0, 0.13, 0))
	LowPoly.part(n, LowPoly.cyl(0.16, 0.16, 0.46, 8), Color(0.6, 0.37, 0.16), at + Vector3(0, 0.26, 0), Vector3(0, 0, 90), Vector3(1, 1, 1))
	LowPoly.part(n, LowPoly.box(0.48, 0.04, 0.34), UnitModels.GOLD, at + Vector3(0, 0.2, 0))
	LowPoly.part(n, LowPoly.box(0.08, 0.1, 0.02), UnitModels.GOLD, at + Vector3(0, 0.22, 0.17), Vector3.ZERO, Vector3.ONE, LowPoly.mat(UnitModels.GOLD, 0.6))
