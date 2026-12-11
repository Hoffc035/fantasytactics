class_name LowPoly
extends RefCounted
## Small helpers for building procedural low-poly models out of Godot's primitive
## meshes. All art in the game is built in code from these (no imported assets), so
## there are no licences to track.

static var _mats: Dictionary = {}


## A cached flat-shaded material for a colour. Pass emission > 0 for glowing parts.
static func mat(col: Color, emission: float = 0.0, rough: float = 0.85, metal: float = 0.0) -> StandardMaterial3D:
	var key := "%s|%.2f|%.2f|%.2f" % [col.to_html(), emission, rough, metal]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	if col.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = emission
	_mats[key] = m
	return m


## Material for meshes that carry their own vertex colours.
static func vertex_mat(unshaded: bool = false, transparent: bool = false) -> StandardMaterial3D:
	var key := "vc|%s|%s" % [unshaded, transparent]
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.9
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if transparent:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.no_depth_test = false
	_mats[key] = m
	return m


## Adds a MeshInstance3D to parent. rot is in degrees (x, y, z).
static func part(parent: Node3D, mesh: Mesh, col: Color, pos: Vector3, rot := Vector3.ZERO,
		scl := Vector3.ONE, material: Material = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material if material else mat(col)
	mi.position = pos
	mi.rotation_degrees = rot
	mi.scale = scl
	parent.add_child(mi)
	return mi


static func box(x: float, y: float, z: float) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = Vector3(x, y, z)
	return m


static func cyl(top: float, bottom: float, h: float, seg: int = 8) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = h
	m.radial_segments = seg
	m.rings = 1
	return m


static func cone(r: float, h: float, seg: int = 8) -> CylinderMesh:
	return cyl(0.0, r, h, seg)


static func sphere(r: float, seg: int = 10, rings: int = 6) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = seg
	m.rings = rings
	return m


static func half_sphere(r: float, seg: int = 10) -> SphereMesh:
	var m := sphere(r, seg, 4)
	m.is_hemisphere = true
	m.height = r
	return m


static func capsule(r: float, h: float) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = r
	m.height = h
	m.radial_segments = 8
	m.rings = 2
	return m


static func prism(x: float, y: float, z: float) -> PrismMesh:
	var m := PrismMesh.new()
	m.size = Vector3(x, y, z)
	return m


## Sets material_overlay on every mesh under node (null clears it).
static func set_overlay(node: Node, m: Material) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).material_overlay = m
	for c in node.get_children():
		set_overlay(c, m)


## Hexagon corner on the XZ plane for a pointy-top hex (matches HexGrid.corners).
static func hex_corner(c: Vector3, r: float, k: int) -> Vector3:
	var a := deg_to_rad(60.0 * k - 30.0)
	return c + Vector3(cos(a) * r, 0.0, sin(a) * r)


## Deterministic 0..1 hash of a cell, for per-tile variation.
static func cell_rand(p: Vector2i, salt: int = 0) -> float:
	var h := (p.x * 73856093) ^ (p.y * 19349663) ^ (salt * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	return float(absi(h) % 10007) / 10007.0
