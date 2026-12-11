class_name UnitRecord
extends RefCounted
## A persistent unit: everything about it that survives between battles.
## Lives in WorldState.roster and is saved to disk with it.

var uid: String = ""
var display_name: String = ""
var class_id: StringName = &"warrior"
var level: int = 1
var xp: int = 0
var stats: Dictionary = {}          ## permanent stats (class base + level-up gains)
var skill_points: int = 0
var unlocked: Array[String] = []    ## SkillNode ids
var kills: int = 0
var battles: int = 0
var injured: bool = false           ## set when defeated in a battle without permadeath


static func create(p_class_id: StringName, p_name: String, p_level: int = 1, rng: RandomNumberGenerator = null) -> UnitRecord:
	var r := UnitRecord.new()
	r.uid = "u%d_%d" % [Time.get_unix_time_from_system(), randi() % 1000000]
	r.display_name = p_name
	r.class_id = p_class_id
	var c := r.cls()
	for k in UnitClassDef.STAT_KEYS:
		r.stats[k] = int(c.base_stats.get(k, 0)) if c else 0
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	while r.level < p_level:
		r.level_up(rng)
	return r


func cls() -> UnitClassDef:
	return GameData.classes.get(class_id)


func skill_tree() -> SkillTree:
	var c := cls()
	return c.skill_tree if c else null


## Permanent stats plus skill tree bonuses (what the unit fights with).
func effective_stats() -> Dictionary:
	var out := stats.duplicate()
	var tree := skill_tree()
	if tree:
		var bonus := tree.stat_bonuses(unlocked)
		for k in bonus:
			out[k] = int(out.get(k, 0)) + int(bonus[k])
	return out


func move_bonus() -> int:
	var tree := skill_tree()
	return int(tree.stat_bonuses(unlocked).get("mov", 0)) if tree else 0


func abilities() -> Array[StringName]:
	var tree := skill_tree()
	if tree:
		return tree.abilities(unlocked)
	return []


func max_level() -> int:
	return int(GameData.rules.get("xp", {}).get("max_level", 20))


## Adds XP and returns one Dictionary of stat gains per level gained.
func add_xp(amount: int, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var gains: Array[Dictionary] = []
	if level >= max_level() or amount <= 0:
		return gains
	var per_level: int = int(GameData.rules.get("xp", {}).get("per_level", 100))
	xp += amount
	while xp >= per_level and level < max_level():
		xp -= per_level
		gains.append(level_up(rng))
	if level >= max_level():
		xp = 0
	return gains


## Rolls growths once. Returns {stat: gain} (only stats that went up).
func level_up(rng: RandomNumberGenerator) -> Dictionary:
	var c := cls()
	var gains := {}
	level += 1
	skill_points += int(GameData.rules.get("xp", {}).get("skill_points_per_level", 1))
	if c == null:
		return gains
	for k in UnitClassDef.STAT_KEYS:
		var g: int = int(c.growths.get(k, 0))
		var up := g / 100  # growths over 100% always give at least that much
		if rng.randi_range(0, 99) < g % 100:
			up += 1
		var newv := mini(int(stats.get(k, 0)) + up, c.cap(k))
		if newv > int(stats.get(k, 0)):
			gains[k] = newv - int(stats.get(k, 0))
			stats[k] = newv
	return gains


func to_dict() -> Dictionary:
	return {
		"uid": uid, "name": display_name, "class": String(class_id), "level": level, "xp": xp,
		"stats": stats, "skill_points": skill_points, "unlocked": unlocked,
		"kills": kills, "battles": battles, "injured": injured,
	}


static func from_dict(d: Dictionary) -> UnitRecord:
	var r := UnitRecord.new()
	r.uid = str(d.get("uid", ""))
	r.display_name = str(d.get("name", "Unit"))
	r.class_id = StringName(d.get("class", "warrior"))
	r.level = int(d.get("level", 1))
	r.xp = int(d.get("xp", 0))
	var st: Dictionary = d.get("stats", {})
	for k in UnitClassDef.STAT_KEYS:
		r.stats[k] = int(st.get(k, 0))
	r.skill_points = int(d.get("skill_points", 0))
	for id in d.get("unlocked", []):
		r.unlocked.append(str(id))
	r.kills = int(d.get("kills", 0))
	r.battles = int(d.get("battles", 0))
	r.injured = bool(d.get("injured", false))
	return r
