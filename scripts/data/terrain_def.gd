class_name TerrainDef
extends Resource
## One terrain type. Loaded from data/terrain.json by GameData.
## A move type missing from move_cost means that move type cannot enter.

@export var id: StringName
@export var display_name: String = ""
@export var symbol: String = "."
@export var color: Color = Color.WHITE
@export var defense: int = 0      ## added to the defender's Def/Res
@export var avoid: int = 0        ## added to the defender's avoid
@export var heal_pct: int = 0     ## % of max HP restored at the start of its owner's phase
@export var glyph: StringName = &"none"
@export var move_cost: Dictionary = {}  ## move type -> cost


func cost_for(move_type: StringName) -> int:
	return int(move_cost.get(String(move_type), Pathfinder.BLOCKED))


static func from_dict(d: Dictionary) -> TerrainDef:
	var t := TerrainDef.new()
	t.id = StringName(d.get("id", ""))
	t.display_name = str(d.get("name", t.id))
	t.symbol = str(d.get("symbol", "."))
	t.color = Color(str(d.get("color", "#ffffff")))
	t.defense = int(d.get("defense", 0))
	t.avoid = int(d.get("avoid", 0))
	t.heal_pct = int(d.get("heal", 0))
	t.glyph = StringName(d.get("glyph", "none"))
	var mc: Dictionary = d.get("cost", {})
	for k in mc:
		t.move_cost[str(k)] = int(mc[k])
	return t
