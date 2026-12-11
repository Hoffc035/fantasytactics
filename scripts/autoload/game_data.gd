extends Node
## Autoload "GameData": static game data loaded from res://data.
## Edit the JSON files (or the skill tree .tres files) to tune the game; no code changes needed.

const DATA_DIR := "res://data/"

var rules: Dictionary = {}
var weapons: Dictionary = {}
var terrain: Dictionary = {}            ## id -> TerrainDef
var terrain_by_symbol: Dictionary = {}  ## map symbol -> TerrainDef
var move_types: Array = []
var classes: Dictionary = {}            ## StringName id -> UnitClassDef
var class_order: Array[String] = []    ## tier 1 classes only (recruitable, starting roster)
var all_class_order: Array[String] = []  ## every class, in file order
var maps: Dictionary = {}               ## id -> map Dictionary
var test_maps: Array[String] = []       ## map ids listed under "Test maps"
var challenges: Array = []              ## Array of challenge Dictionaries
var abilities: Dictionary = {}          ## ability id (String) -> definition (data/abilities.json)
var statuses: Dictionary = {}           ## status id (String) -> {name, color}


func _ready() -> void:
	reload()


func reload() -> void:
	rules = load_json("rules.json")
	weapons = load_json("weapons.json")
	_load_terrain()
	_load_classes()
	_load_maps()
	challenges = load_json("challenges.json").get("challenges", [])
	var ab := load_json("abilities.json")
	abilities = ab.get("abilities", {})
	statuses = ab.get("statuses", {})


func load_json(rel_path: String) -> Dictionary:
	var path := DATA_DIR + rel_path
	if not FileAccess.file_exists(path):
		push_error("Missing data file: " + path)
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("Bad JSON in " + path)
		return {}
	return parsed


func _load_terrain() -> void:
	terrain.clear()
	terrain_by_symbol.clear()
	var doc := load_json("terrain.json")
	move_types = doc.get("move_types", [])
	for d in doc.get("terrain", []):
		var t := TerrainDef.from_dict(d)
		terrain[t.id] = t
		terrain_by_symbol[t.symbol] = t


func _load_classes() -> void:
	classes.clear()
	class_order.clear()
	all_class_order.clear()
	for d in load_json("classes.json").get("classes", []):
		var c := UnitClassDef.from_dict(d)
		classes[c.id] = c
		all_class_order.append(String(c.id))
		if c.tier <= 1:
			class_order.append(String(c.id))
	for id in classes:
		var c: UnitClassDef = classes[id]
		if c.promotes_from != &"":
			if classes.has(c.promotes_from):
				classes[c.promotes_from].promotes_to.append(c.id)
			else:
				push_error("Class %s promotes from unknown class %s" % [id, c.promotes_from])


func _load_maps() -> void:
	maps.clear()
	test_maps.clear()
	# The index keeps an explicit order and works in exported builds, where listing
	# res:// folders is unreliable.
	var index := load_json("maps/index.json")
	for id in index.get("maps", []):
		var m := load_json("maps/%s.json" % id)
		if m.is_empty():
			continue
		m["id"] = str(id)
		maps[str(id)] = m
	for id in index.get("test_maps", []):
		test_maps.append(str(id))


func challenge(id: String) -> Dictionary:
	for c in challenges:
		if str(c.get("id", "")) == id:
			return c
	return {}
