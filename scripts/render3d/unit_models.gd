class_name UnitModels
extends RefCounted
## Procedural low-poly figures for the six classes. Each model faces +Z, stands on
## the origin and is about 1.3 units tall (a battle hex is 2 units wide).
##
## Readability rules: every class has its own silhouette (horned helm + axe, robe +
## pointed hat, hood + bow, tall shield + lance, horse, crouched cloak + daggers), and
## the team colour is on the hex base, the tunic or robe, the cape and the shield.

const TEAM_COLORS: Array[Color] = [Color(0.2, 0.45, 0.95), Color(0.88, 0.2, 0.17), Color(0.3, 0.75, 0.35), Color(0.9, 0.75, 0.2)]

const SKIN := Color(0.93, 0.76, 0.6)
const STEEL := Color(0.72, 0.74, 0.78)
const DARK_STEEL := Color(0.4, 0.42, 0.47)
const WOOD := Color(0.48, 0.32, 0.18)
const LEATHER := Color(0.42, 0.28, 0.17)
const DARK_LEATHER := Color(0.22, 0.17, 0.14)
const GOLD := Color(0.95, 0.76, 0.25)
const BONE := Color(0.95, 0.92, 0.82)
const HORSE := Color(0.55, 0.36, 0.22)
const HORSE_DARK := Color(0.2, 0.15, 0.12)


static func team_color(team: int) -> Color:
	return TEAM_COLORS[team % TEAM_COLORS.size()]


## Builds a unit: a hex team base plus the class figure. The figure is the child
## named "Figure" (rotate / bob that one; the base stays put).
static func build(class_id: StringName, team: int) -> Node3D:
	var root := Node3D.new()
	root.name = "Unit_%s" % class_id
	var tc := team_color(team)
	# Hex base in team colour with a dark rim, readable from any camera angle.
	var rim := LowPoly.part(root, LowPoly.cyl(0.62, 0.66, 0.06, 6), tc.darkened(0.55), Vector3(0, 0.03, 0), Vector3(0, 30, 0))
	rim.name = "Base"
	LowPoly.part(rim, LowPoly.cyl(0.54, 0.54, 0.03, 6), tc, Vector3(0, 0.03, 0))
	var fig := Node3D.new()
	fig.name = "Figure"
	fig.position.y = 0.06
	root.add_child(fig)
	match String(class_id):
		"warrior": _warrior(fig, tc, team)
		"mage": _mage(fig, tc, team)
		"archer": _archer(fig, tc, team)
		"spearman": _spearman(fig, tc, team)
		"cavalry": _cavalry(fig, tc, team)
		"thief": _thief(fig, tc, team)
		_: _humanoid(fig, tc, {})
	return root


## Shared humanoid body. Returns anchors: "rhand", "lhand", "head", "back" (local positions).
static func _humanoid(p: Node3D, tunic: Color, o: Dictionary) -> Dictionary:
	var w: float = o.get("width", 1.0)
	var h0: float = o.get("hip", 0.42)     # hip height
	var legs: Color = o.get("legs", LEATHER)
	var arms: Color = o.get("arms", tunic)
	var boots: Color = o.get("boots", DARK_LEATHER)
	# legs + boots
	for sx in [-1.0, 1.0]:
		LowPoly.part(p, LowPoly.box(0.13, h0 - 0.1, 0.15), legs, Vector3(0.09 * sx * w, (h0 - 0.1) / 2.0 + 0.1, 0))
		LowPoly.part(p, LowPoly.box(0.15, 0.12, 0.2), boots, Vector3(0.09 * sx * w, 0.06, 0.02))
	# torso (slightly tapered) + belt
	LowPoly.part(p, LowPoly.cyl(0.2 * w, 0.17 * w, 0.42, 6), tunic, Vector3(0, h0 + 0.21, 0), Vector3(0, 30, 0), Vector3(1, 1, 0.75))
	LowPoly.part(p, LowPoly.cyl(0.18 * w, 0.18 * w, 0.06, 6), o.get("belt", DARK_LEATHER), Vector3(0, h0 + 0.04, 0), Vector3(0, 30, 0), Vector3(1, 1, 0.8))
	# arms
	var sh := h0 + 0.36
	for sx in [-1.0, 1.0]:
		LowPoly.part(p, LowPoly.capsule(0.055, 0.36), arms, Vector3(0.24 * sx * w, sh - 0.14, 0.02), Vector3(0, 0, 8 * sx))
		LowPoly.part(p, LowPoly.sphere(0.055, 6, 4), SKIN, Vector3(0.26 * sx * w, sh - 0.33, 0.04))
	# neck + head
	LowPoly.part(p, LowPoly.cyl(0.05, 0.06, 0.06, 6), SKIN, Vector3(0, sh + 0.06, 0))
	var head := Vector3(0, sh + 0.2, 0)
	LowPoly.part(p, LowPoly.sphere(0.13, 10, 6), SKIN, head)
	# eyes
	for sx in [-1.0, 1.0]:
		LowPoly.part(p, LowPoly.box(0.025, 0.03, 0.01), Color(0.1, 0.08, 0.08), head + Vector3(0.045 * sx, 0.01, 0.125))
	return {
		"rhand": Vector3(-0.26 * w, sh - 0.33, 0.04),
		"lhand": Vector3(0.26 * w, sh - 0.33, 0.04),
		"head": head,
		"back": Vector3(0, h0 + 0.24, -0.15),
		"shoulder": sh,
	}


static func _cape(p: Node3D, col: Color, top_y: float, length: float, width: float = 0.36) -> void:
	var cape := LowPoly.part(p, LowPoly.box(width, length, 0.03), col.darkened(0.15), Vector3(0, top_y - length / 2.0, -0.17), Vector3(-8, 0, 0))
	cape.name = "Cape"


static func _warrior(p: Node3D, tc: Color, team: int) -> void:
	var a := _humanoid(p, tc, {"width": 1.25, "legs": DARK_LEATHER, "arms": SKIN})
	var head: Vector3 = a["head"]
	var sh: float = a["shoulder"]
	# fur collar + pauldrons
	LowPoly.part(p, LowPoly.cyl(0.24, 0.27, 0.08, 7), Color(0.5, 0.4, 0.3), Vector3(0, sh + 0.01, 0))
	for sx in [-1.0, 1.0]:
		LowPoly.part(p, LowPoly.half_sphere(0.11, 8), DARK_STEEL if team != 0 else STEEL, Vector3(0.3 * sx, sh - 0.02, 0))
	# horned helmet
	LowPoly.part(p, LowPoly.half_sphere(0.145, 10), STEEL, head + Vector3(0, 0.02, 0))
	LowPoly.part(p, LowPoly.box(0.03, 0.14, 0.03), STEEL, head + Vector3(0, -0.02, 0.13))
	for sx in [-1.0, 1.0]:
		LowPoly.part(p, LowPoly.cone(0.04, 0.2, 6), BONE, head + Vector3(0.15 * sx, 0.1, 0), Vector3(0, 0, -50 * sx))
	# beard
	LowPoly.part(p, LowPoly.prism(0.16, 0.14, 0.05), Color(0.55, 0.3, 0.15), head + Vector3(0, -0.12, 0.1), Vector3(180, 0, 0))
	_cape(p, tc, sh, 0.5, 0.42)
	# big axe in right hand, held upright
	var rh: Vector3 = a["rhand"]
	var axe := Node3D.new()
	axe.position = rh
	axe.rotation_degrees = Vector3(15, 0, 10)
	p.add_child(axe)
	LowPoly.part(axe, LowPoly.cyl(0.025, 0.025, 1.0, 6), WOOD, Vector3(0, 0.25, 0))
	LowPoly.part(axe, LowPoly.prism(0.32, 0.3, 0.04), STEEL, Vector3(-0.12, 0.62, 0), Vector3(0, 0, 90), Vector3.ONE, LowPoly.mat(STEEL, 0.0, 0.35, 0.6))
	LowPoly.part(axe, LowPoly.prism(0.18, 0.16, 0.04), STEEL, Vector3(0.08, 0.62, 0), Vector3(0, 0, -90), Vector3.ONE, LowPoly.mat(STEEL, 0.0, 0.35, 0.6))


static func _mage(p: Node3D, tc: Color, _team: int) -> void:
	var robe := tc.darkened(0.1)
	# long robe instead of legs
	LowPoly.part(p, LowPoly.cyl(0.17, 0.32, 0.72, 8), robe, Vector3(0, 0.36, 0))
	LowPoly.part(p, LowPoly.cyl(0.33, 0.33, 0.04, 8), GOLD, Vector3(0, 0.03, 0))
	LowPoly.part(p, LowPoly.cyl(0.16, 0.17, 0.2, 8), robe.lightened(0.1), Vector3(0, 0.8, 0))
	LowPoly.part(p, LowPoly.cyl(0.175, 0.175, 0.05, 8), GOLD, Vector3(0, 0.66, 0))
	# sleeves
	for sx in [-1.0, 1.0]:
		LowPoly.part(p, LowPoly.cyl(0.07, 0.05, 0.36, 6), robe, Vector3(0.2 * sx, 0.72, 0.03), Vector3(0, 0, 14 * sx))
		LowPoly.part(p, LowPoly.sphere(0.05, 6, 4), SKIN, Vector3(0.25 * sx, 0.53, 0.05))
	var head := Vector3(0, 1.04, 0)
	LowPoly.part(p, LowPoly.sphere(0.12, 10, 6), SKIN, head)
	for sx in [-1.0, 1.0]:
		LowPoly.part(p, LowPoly.box(0.025, 0.03, 0.01), Color(0.1, 0.08, 0.08), head + Vector3(0.045 * sx, 0.01, 0.115))
	# white beard
	LowPoly.part(p, LowPoly.cone(0.09, 0.26, 6), Color(0.95, 0.95, 0.95), head + Vector3(0, -0.17, 0.07), Vector3(180, 0, 0))
	# wide brim + tall bent pointed hat
	LowPoly.part(p, LowPoly.cyl(0.26, 0.26, 0.03, 10), robe.darkened(0.3), head + Vector3(0, 0.09, 0))
	LowPoly.part(p, LowPoly.cone(0.15, 0.42, 8), robe.darkened(0.3), head + Vector3(0, 0.3, -0.03), Vector3(-12, 0, 0))
	LowPoly.part(p, LowPoly.cyl(0.152, 0.152, 0.04, 8), GOLD, head + Vector3(0, 0.12, 0))
	# staff with a glowing orb
	var staff := Node3D.new()
	staff.position = Vector3(0.27, 0.53, 0.06)
	staff.rotation_degrees = Vector3(0, 0, -4)
	p.add_child(staff)
	LowPoly.part(staff, LowPoly.cyl(0.022, 0.028, 1.25, 6), WOOD, Vector3(0, 0.15, 0))
	LowPoly.part(staff, LowPoly.cyl(0.05, 0.02, 0.1, 6), GOLD, Vector3(0, 0.79, 0))
	var orb := LowPoly.part(staff, LowPoly.sphere(0.075, 8, 6), Color(1.0, 0.55, 0.15), Vector3(0, 0.88, 0), Vector3.ZERO, Vector3.ONE, LowPoly.mat(Color(1.0, 0.55, 0.15), 2.5))
	orb.name = "Orb"


static func _archer(p: Node3D, tc: Color, _team: int) -> void:
	var a := _humanoid(p, tc, {"legs": Color(0.3, 0.36, 0.22), "arms": Color(0.36, 0.42, 0.25), "belt": LEATHER})
	var head: Vector3 = a["head"]
	var sh: float = a["shoulder"]
	# leather vest over the tunic + hood and short cape
	LowPoly.part(p, LowPoly.box(0.3, 0.2, 0.2), LEATHER, Vector3(0, sh - 0.1, 0.02))
	LowPoly.part(p, LowPoly.sphere(0.15, 10, 6), tc.darkened(0.2), head + Vector3(0, 0.03, -0.03), Vector3.ZERO, Vector3(1, 1, 1.05))
	LowPoly.part(p, LowPoly.cone(0.1, 0.18, 6), tc.darkened(0.2), head + Vector3(0, 0.08, -0.15), Vector3(-70, 0, 0))
	LowPoly.part(p, LowPoly.sphere(0.115, 10, 6), SKIN, head + Vector3(0, -0.005, 0.03))
	for sx in [-1.0, 1.0]:
		LowPoly.part(p, LowPoly.box(0.025, 0.03, 0.01), Color(0.1, 0.08, 0.08), head + Vector3(0.042 * sx, 0.005, 0.145))
	_cape(p, tc, sh + 0.02, 0.38, 0.3)
	# quiver on the back with arrows
	var q := Node3D.new()
	q.position = Vector3(0.08, sh - 0.12, -0.2)
	q.rotation_degrees = Vector3(0, 0, -25)
	p.add_child(q)
	LowPoly.part(q, LowPoly.cyl(0.06, 0.055, 0.36, 6), LEATHER, Vector3.ZERO)
	for k in range(3):
		LowPoly.part(q, LowPoly.cyl(0.008, 0.008, 0.2, 4), WOOD, Vector3(-0.025 + k * 0.025, 0.25, 0))
		LowPoly.part(q, LowPoly.box(0.03, 0.06, 0.005), Color(0.95, 0.95, 0.95), Vector3(-0.025 + k * 0.025, 0.33, 0))
	# longbow held in the left hand, as an arc of segments plus a string
	var bow := Node3D.new()
	bow.position = (a["lhand"] as Vector3) + Vector3(0.04, 0.1, 0.06)
	bow.rotation_degrees = Vector3(0, 90, 0)
	p.add_child(bow)
	var r := 0.5
	var seg := 7
	var prev := Vector3.ZERO
	for i in range(seg + 1):
		var ang := lerpf(-1.05, 1.05, float(i) / seg)
		var pt := Vector3(cos(ang) * r - r + 0.12, sin(ang) * r, 0)
		if i > 0:
			var mid := (pt + prev) / 2.0
			var d := pt - prev
			var mi := LowPoly.part(bow, LowPoly.cyl(0.018, 0.018, d.length() + 0.01, 5), WOOD.darkened(0.2), mid)
			mi.rotation = Vector3(0, 0, atan2(-d.x, d.y))
		prev = pt
	var tip_y := sin(1.05) * r
	var tip_x := cos(1.05) * r - r + 0.12
	LowPoly.part(bow, LowPoly.cyl(0.004, 0.004, tip_y * 2.0, 4), Color(0.95, 0.95, 0.9), Vector3(tip_x, 0, 0))


static func _spearman(p: Node3D, tc: Color, team: int) -> void:
	var armor := STEEL if team == 0 else DARK_STEEL
	var a := _humanoid(p, tc, {"width": 1.1, "legs": armor, "arms": armor, "boots": armor.darkened(0.3)})
	var head: Vector3 = a["head"]
	var sh: float = a["shoulder"]
	# breastplate + pauldrons
	LowPoly.part(p, LowPoly.cyl(0.2, 0.17, 0.26, 6), armor, Vector3(0, sh - 0.1, 0.02), Vector3(0, 30, 0), Vector3(1.05, 1, 0.8), LowPoly.mat(armor, 0.0, 0.35, 0.6))
	for sx in [-1.0, 1.0]:
		LowPoly.part(p, LowPoly.half_sphere(0.1, 8), armor, Vector3(0.27 * sx, sh - 0.02, 0), Vector3.ZERO, Vector3.ONE, LowPoly.mat(armor, 0.0, 0.35, 0.6))
	# tall closed helm with a team plume
	LowPoly.part(p, LowPoly.cyl(0.13, 0.14, 0.24, 8), armor, head + Vector3(0, 0.04, 0), Vector3.ZERO, Vector3.ONE, LowPoly.mat(armor, 0.0, 0.35, 0.6))
	LowPoly.part(p, LowPoly.box(0.2, 0.025, 0.02), Color(0.05, 0.05, 0.06), head + Vector3(0, 0.02, 0.13))
	LowPoly.part(p, LowPoly.box(0.04, 0.12, 0.26), tc, head + Vector3(0, 0.22, -0.04), Vector3(-15, 0, 0))
	# tower shield on the left arm
	var lh: Vector3 = a["lhand"]
	var shield := Node3D.new()
	shield.position = lh + Vector3(0.08, 0.2, 0.12)
	shield.rotation_degrees = Vector3(0, 20, 0)
	p.add_child(shield)
	LowPoly.part(shield, LowPoly.box(0.06, 0.62, 0.42), tc, Vector3.ZERO, Vector3(0, 90, 0), Vector3(1, 1, 1))
	LowPoly.part(shield, LowPoly.box(0.08, 0.66, 0.05), GOLD, Vector3(0, 0, 0.02), Vector3(0, 90, 0))
	LowPoly.part(shield, LowPoly.box(0.08, 0.05, 0.46), GOLD, Vector3(0, 0.1, 0.02), Vector3(0, 90, 0))
	# long lance, angled forward
	var rh: Vector3 = a["rhand"]
	var lance := Node3D.new()
	lance.position = rh
	lance.rotation_degrees = Vector3(28, 0, 0)
	p.add_child(lance)
	LowPoly.part(lance, LowPoly.cyl(0.022, 0.022, 1.7, 6), WOOD, Vector3(0, 0.45, 0))
	LowPoly.part(lance, LowPoly.cone(0.05, 0.24, 6), STEEL, Vector3(0, 1.4, 0), Vector3.ZERO, Vector3.ONE, LowPoly.mat(STEEL, 0.0, 0.3, 0.7))
	LowPoly.part(lance, LowPoly.box(0.005, 0.12, 0.09), tc, Vector3(0, 1.15, -0.05))


static func _cavalry(p: Node3D, tc: Color, team: int) -> void:
	var coat := HORSE if team == 0 else HORSE_DARK
	var mane := HORSE_DARK if team == 0 else Color(0.08, 0.07, 0.07)
	# horse
	LowPoly.part(p, LowPoly.capsule(0.17, 0.82), coat, Vector3(0, 0.56, -0.02), Vector3(90, 0, 0), Vector3(1, 1, 1.1))
	for lx in [-0.1, 0.1]:
		for lz in [-0.26, 0.24]:
			LowPoly.part(p, LowPoly.cyl(0.035, 0.045, 0.46, 6), coat, Vector3(lx, 0.23, lz))
			LowPoly.part(p, LowPoly.cyl(0.05, 0.05, 0.05, 6), Color(0.15, 0.12, 0.1), Vector3(lx, 0.025, lz))
	LowPoly.part(p, LowPoly.box(0.13, 0.38, 0.16), coat, Vector3(0, 0.82, 0.34), Vector3(28, 0, 0))
	LowPoly.part(p, LowPoly.box(0.12, 0.13, 0.3), coat, Vector3(0, 0.98, 0.47), Vector3(20, 0, 0))
	LowPoly.part(p, LowPoly.box(0.03, 0.3, 0.06), mane, Vector3(0, 0.88, 0.27), Vector3(28, 0, 0))
	for sx in [-1.0, 1.0]:
		LowPoly.part(p, LowPoly.cone(0.025, 0.08, 4), coat, Vector3(0.045 * sx, 1.1, 0.4))
	LowPoly.part(p, LowPoly.cyl(0.04, 0.015, 0.36, 5), mane, Vector3(0, 0.5, -0.5), Vector3(-30, 0, 0))
	# saddle blanket in team colour, with gold trim
	LowPoly.part(p, LowPoly.box(0.38, 0.22, 0.4), tc, Vector3(0, 0.62, -0.02))
	LowPoly.part(p, LowPoly.box(0.39, 0.03, 0.41), GOLD, Vector3(0, 0.52, -0.02))
	# rider
	var r := Node3D.new()
	r.position = Vector3(0, 0.52, -0.05)
	p.add_child(r)
	LowPoly.part(r, LowPoly.box(0.12, 0.12, 0.3), Color(0.25, 0.25, 0.3), Vector3(0.17, 0.22, 0.05), Vector3(0, 0, -10))
	LowPoly.part(r, LowPoly.box(0.12, 0.12, 0.3), Color(0.25, 0.25, 0.3), Vector3(-0.17, 0.22, 0.05), Vector3(0, 0, 10))
	LowPoly.part(r, LowPoly.cyl(0.17, 0.15, 0.36, 6), STEEL, Vector3(0, 0.46, 0), Vector3(0, 30, 0), Vector3(1, 1, 0.8), LowPoly.mat(STEEL, 0.0, 0.35, 0.6))
	LowPoly.part(r, LowPoly.box(0.2, 0.2, 0.05), tc, Vector3(0, 0.44, 0.12))
	var sh := 0.66
	for sx in [-1.0, 1.0]:
		LowPoly.part(r, LowPoly.half_sphere(0.085, 8), STEEL, Vector3(0.2 * sx, sh - 0.02, 0))
	LowPoly.part(r, LowPoly.capsule(0.05, 0.32), STEEL, Vector3(0.22, sh - 0.12, 0.05), Vector3(20, 0, 8))
	var head := Vector3(0, sh + 0.18, 0)
	LowPoly.part(r, LowPoly.sphere(0.115, 10, 6), SKIN, head)
	LowPoly.part(r, LowPoly.half_sphere(0.13, 10), STEEL, head + Vector3(0, 0.0, 0), Vector3.ZERO, Vector3.ONE, LowPoly.mat(STEEL, 0.0, 0.35, 0.6))
	LowPoly.part(r, LowPoly.box(0.03, 0.12, 0.2), tc, head + Vector3(0, 0.15, -0.02))
	_cape(r, tc, sh + 0.02, 0.42, 0.32)
	# raised sword in the right hand
	var sword := Node3D.new()
	sword.position = Vector3(-0.24, sh - 0.12, 0.08)
	sword.rotation_degrees = Vector3(35, 0, 20)
	r.add_child(sword)
	LowPoly.part(r, LowPoly.capsule(0.05, 0.32), STEEL, Vector3(-0.22, sh - 0.08, 0.05), Vector3(35, 0, -15))
	LowPoly.part(sword, LowPoly.box(0.04, 0.6, 0.012), STEEL, Vector3(0, 0.36, 0), Vector3.ZERO, Vector3.ONE, LowPoly.mat(Color(0.9, 0.92, 0.95), 0.0, 0.2, 0.8))
	LowPoly.part(sword, LowPoly.box(0.16, 0.03, 0.04), GOLD, Vector3(0, 0.06, 0))
	LowPoly.part(sword, LowPoly.cyl(0.018, 0.018, 0.1, 5), LEATHER, Vector3(0, 0.0, 0))


static func _thief(p: Node3D, tc: Color, _team: int) -> void:
	var body := Node3D.new()
	body.rotation_degrees = Vector3(12, 0, 0)  # crouched, leaning forward
	body.position = Vector3(0, -0.04, 0)
	p.add_child(body)
	var a := _humanoid(body, DARK_LEATHER, {"width": 0.9, "legs": Color(0.2, 0.2, 0.22), "arms": DARK_LEATHER, "belt": tc})
	var head: Vector3 = a["head"]
	var sh: float = a["shoulder"]
	# hood + face mask + short cloak in team colour
	LowPoly.part(body, LowPoly.sphere(0.15, 10, 6), tc.darkened(0.25), head + Vector3(0, 0.03, -0.03))
	LowPoly.part(body, LowPoly.cone(0.12, 0.16, 6), tc.darkened(0.25), head + Vector3(0, 0.12, -0.08), Vector3(-35, 0, 0))
	LowPoly.part(body, LowPoly.sphere(0.115, 10, 6), SKIN, head + Vector3(0, 0, 0.035))
	LowPoly.part(body, LowPoly.box(0.2, 0.09, 0.05), Color(0.12, 0.12, 0.14), head + Vector3(0, -0.055, 0.12))
	for sx in [-1.0, 1.0]:
		LowPoly.part(body, LowPoly.box(0.03, 0.025, 0.01), Color(0.95, 0.9, 0.5), head + Vector3(0.045 * sx, 0.02, 0.148), Vector3.ZERO, Vector3.ONE, LowPoly.mat(Color(0.95, 0.9, 0.5), 0.8))
	LowPoly.part(body, LowPoly.cyl(0.14, 0.3, 0.44, 7), tc.darkened(0.15), Vector3(0, sh - 0.2, -0.06), Vector3(-10, 0, 0), Vector3(1, 1, 0.6))
	# scarf tail
	LowPoly.part(body, LowPoly.box(0.06, 0.24, 0.02), tc, Vector3(0.06, sh - 0.05, -0.2), Vector3(-30, 0, 10))
	# a dagger in each hand, reverse grip
	for hand in ["rhand", "lhand"]:
		var hp: Vector3 = a[hand]
		var d := Node3D.new()
		d.position = hp
		d.rotation_degrees = Vector3(70, 0, 0)
		body.add_child(d)
		LowPoly.part(d, LowPoly.box(0.03, 0.22, 0.01), STEEL, Vector3(0, 0.13, 0), Vector3.ZERO, Vector3.ONE, LowPoly.mat(Color(0.9, 0.92, 0.95), 0.0, 0.2, 0.8))
		LowPoly.part(d, LowPoly.box(0.08, 0.02, 0.03), GOLD, Vector3(0, 0.02, 0))
	# coin pouch
	LowPoly.part(body, LowPoly.sphere(0.06, 6, 4), LEATHER, Vector3(-0.15, 0.42, 0.08))
