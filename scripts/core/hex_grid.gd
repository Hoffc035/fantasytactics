class_name HexGrid
extends RefCounted
## Pointy-top hex grid stored in "odd-r" offset coordinates: odd rows are shifted
## right by half a hex. Ported from Frontline Tactics (scripts/grid.gd); the square-grid
## fallback and the board-parity trick were dropped, so row 0 is always unshifted.
##
## Coordinates are Vector2i(col, row). Pixel helpers work in "hex widths": multiply by
## the on-screen hex width to get pixels.

const DIRS_EVEN: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(-1, -1), Vector2i(0, 1), Vector2i(-1, 1)]
const DIRS_ODD: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(1, -1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(0, 1)]

## Vertical distance between row centres, in hex widths (sqrt(3) / 2).
const ROW_H := 0.8660254
## Centre-to-corner radius of a hex, in hex widths (1 / sqrt(3)).
const RADIUS := 0.5773503


static func is_shifted(row: int) -> bool:
	return (row & 1) == 1


static func neighbors(p: Vector2i) -> Array[Vector2i]:
	var res: Array[Vector2i] = []
	var dirs: Array[Vector2i] = DIRS_ODD if is_shifted(p.y) else DIRS_EVEN
	for d in dirs:
		res.append(p + d)
	return res


## Offset -> cube coordinates (q, r, s) with q + r + s == 0.
static func to_cube(p: Vector2i) -> Vector3i:
	var q: int = p.x - (p.y - (p.y & 1)) / 2
	return Vector3i(q, p.y, -q - p.y)


static func from_cube(c: Vector3i) -> Vector2i:
	return Vector2i(c.x + (c.y - (c.y & 1)) / 2, c.y)


## Number of hex steps between two cells, ignoring terrain.
static func distance(a: Vector2i, b: Vector2i) -> int:
	var ca := to_cube(a)
	var cb := to_cube(b)
	return (absi(ca.x - cb.x) + absi(ca.y - cb.y) + absi(ca.z - cb.z)) / 2


## All cells within r steps of c (including c). May include out-of-bounds cells.
static func within(c: Vector2i, r: int) -> Array[Vector2i]:
	var res: Array[Vector2i] = []
	var cc := to_cube(c)
	for dq in range(-r, r + 1):
		for dr in range(maxi(-r, -dq - r), mini(r, -dq + r) + 1):
			res.append(from_cube(Vector3i(cc.x + dq, cc.y + dr, -(cc.x + dq) - (cc.y + dr))))
	return res


## Cells whose distance from c is between rmin and rmax inclusive.
static func ring_range(c: Vector2i, rmin: int, rmax: int) -> Array[Vector2i]:
	var res: Array[Vector2i] = []
	for p in within(c, rmax):
		if distance(c, p) >= rmin:
			res.append(p)
	return res


## Centre of a cell, in hex widths, relative to the board's top-left.
static func center(p: Vector2i) -> Vector2:
	var shift := 0.5 if is_shifted(p.y) else 0.0
	return Vector2(p.x + 0.5 + shift, p.y * ROW_H + RADIUS)


## Cell under a point given in hex widths (inverse of center()).
static func cell_at(v: Vector2) -> Vector2i:
	var row := int(round((v.y - RADIUS) / ROW_H))
	var best := Vector2i(-999, -999)
	var best_d := INF
	for r in [row - 1, row, row + 1]:
		var shift := 0.5 if is_shifted(r) else 0.0
		var col := int(round(v.x - 0.5 - shift))
		for c in [col - 1, col, col + 1]:
			var q := Vector2i(c, r)
			var d := center(q).distance_squared_to(v)
			if d < best_d:
				best_d = d
				best = q
	return best


## Size of a w x h board, in hex widths.
static func board_size(w: int, h: int) -> Vector2:
	return Vector2(w + 0.5, (h - 1) * ROW_H + 2.0 * RADIUS)


## Corner points of a hex centred at `c` (pixels) with corner radius `r` (pixels).
static func corners(c: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in range(6):
		var ang := deg_to_rad(60.0 * k - 30.0)
		pts.append(c + Vector2(cos(ang), sin(ang)) * r)
	return pts
