class_name UnitClassDef
extends Resource
## A unit class (Warrior, Mage, ...). Loaded from data/classes.json by GameData.

const STAT_KEYS: Array[String] = ["hp", "str", "mag", "skl", "spd", "lck", "def", "res"]
const STAT_NAMES := {"hp": "HP", "str": "Str", "mag": "Mag", "skl": "Skl", "spd": "Spd",
	"lck": "Lck", "def": "Def", "res": "Res"}

@export var id: StringName
@export var display_name: String = ""
@export var letter: String = "?"           ## placeholder glyph drawn on the unit
@export var shape: StringName = &"circle"  ## placeholder shape drawn on the unit
@export var description: String = ""
@export var weapon: StringName = &"sword"  ## key into data/weapons.json
@export var move: int = 5
@export var move_type: StringName = &"foot"
@export var range_min: int = 1
@export var range_max: int = 1
@export var base_stats: Dictionary = {}    ## stat -> value at level 1
@export var growths: Dictionary = {}       ## stat -> % chance to gain 1 per level
@export var caps: Dictionary = {}          ## stat -> max value
@export var traits: Array[String] = []     ## e.g. "pass", "effective_vs_mounted"
@export var skill_tree: SkillTree


func weapon_data() -> Dictionary:
	return GameData.weapons.get(String(weapon), {})


func is_magic() -> bool:
	return str(weapon_data().get("damage", "physical")) == "magic"


func cap(stat: String) -> int:
	return int(caps.get(stat, 99))


## Stats an un-trained unit of this class has at `level`, using average growths.
## Used for enemies; roster units roll their own growths (see UnitRecord).
func stats_at_level(level: int) -> Dictionary:
	var out := {}
	for k in STAT_KEYS:
		var v: float = float(base_stats.get(k, 0)) + float(growths.get(k, 0)) / 100.0 * (level - 1)
		out[k] = mini(int(floor(v)), cap(k))
	return out


static func from_dict(d: Dictionary) -> UnitClassDef:
	var c := UnitClassDef.new()
	c.id = StringName(d.get("id", ""))
	c.display_name = str(d.get("name", c.id))
	c.letter = str(d.get("letter", "?"))
	c.shape = StringName(d.get("shape", "circle"))
	c.description = str(d.get("description", ""))
	c.weapon = StringName(d.get("weapon", "sword"))
	c.move = int(d.get("move", 5))
	c.move_type = StringName(d.get("move_type", "foot"))
	var rng: Array = d.get("range", [1, 1])
	c.range_min = int(rng[0])
	c.range_max = int(rng[1])
	for k in STAT_KEYS:
		c.base_stats[k] = int(d.get("base", {}).get(k, 0))
		c.growths[k] = int(d.get("growth", {}).get(k, 0))
		c.caps[k] = int(d.get("caps", {}).get(k, 60 if k == "hp" else 30))
	for t in d.get("traits", []):
		c.traits.append(str(t))
	var tree_path := "res://data/skill_trees/%s.tres" % c.id
	if ResourceLoader.exists(tree_path):
		c.skill_tree = load(tree_path)
	return c
