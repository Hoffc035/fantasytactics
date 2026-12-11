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
@export var tier: int = 1                  ## 1 = base class, 2 = promoted, 3 = (future) second promotion
@export var promotes_from: StringName      ## class this one is promoted from (empty for tier 1)
@export var promotion_bonus: Dictionary = {}  ## stat -> one-time bonus when a unit promotes into this class
@export var abilities: Array[StringName] = []  ## signature abilities every unit of the class has
var promotes_to: Array[StringName] = []    ## filled in by GameData from the other classes' promotes_from


func weapon_data() -> Dictionary:
	return GameData.weapons.get(String(weapon), {})


func is_magic() -> bool:
	return str(weapon_data().get("damage", "physical")) == "magic"


func cap(stat: String) -> int:
	return int(caps.get(stat, 99))


func base_class() -> UnitClassDef:
	return GameData.classes.get(promotes_from) if promotes_from != &"" else null


## The class line from the tier 1 class up to this one (e.g. [archer, sniper]).
func lineage() -> Array[UnitClassDef]:
	var out: Array[UnitClassDef] = [self]
	var c := base_class()
	while c != null and out.size() < 5:
		out.push_front(c)
		c = c.base_class()
	return out


## Level a unit needs to promote into this class (0 for tier 1).
func promotion_level() -> int:
	if tier <= 1:
		return 0
	return int(GameData.rules.get("promotion", {}).get("tiers", {}).get(str(tier), 20))


## Highest level a unit of this class can reach: the next tier's promotion level if one is
## defined in rules.json (it must promote to go further), otherwise the global max.
func level_cap() -> int:
	var cap_lv := int(GameData.rules.get("xp", {}).get("max_level", 20))
	var next: Variant = GameData.rules.get("promotion", {}).get("tiers", {}).get(str(tier + 1), null)
	if next != null:
		cap_lv = mini(cap_lv, int(next))
	return cap_lv


## Stats an un-trained unit of this class has at `level`, using average growths.
## Used for enemies; roster units roll their own growths (see UnitRecord).
## Promoted classes: the base class at the promotion level, plus the promotion bonus,
## plus this class's growths for the levels after it.
func stats_at_level(level: int) -> Dictionary:
	var out := {}
	var from := base_class()
	if from == null:
		for k in STAT_KEYS:
			var v: float = float(base_stats.get(k, 0)) + float(growths.get(k, 0)) / 100.0 * (level - 1)
			out[k] = mini(int(floor(v)), cap(k))
		return out
	var promo := promotion_level()
	var start := from.stats_at_level(mini(level, promo))
	for k in STAT_KEYS:
		var v: float = float(start[k]) + float(promotion_bonus.get(k, 0)) + float(growths.get(k, 0)) / 100.0 * maxi(0, level - promo)
		out[k] = clampi(int(floor(v)), 0, cap(k))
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
		c.growths[k] = int(d.get("growth", {}).get(k, 0))
		c.caps[k] = int(d.get("caps", {}).get(k, 60 if k == "hp" else 30))
	for t in d.get("traits", []):
		c.traits.append(str(t))
	c.tier = int(d.get("tier", 1))
	c.promotes_from = StringName(d.get("promotes_from", ""))
	for k in d.get("promotion_bonus", {}):
		c.promotion_bonus[str(k)] = int(d["promotion_bonus"][k])
	for a in d.get("abilities", []):
		c.abilities.append(StringName(a))
	if d.has("base"):
		for k in STAT_KEYS:
			c.base_stats[k] = int(d["base"].get(k, 0))
	var tree_path := "res://data/skill_trees/%s.tres" % c.id
	if ResourceLoader.exists(tree_path):
		c.skill_tree = load(tree_path)
	return c
