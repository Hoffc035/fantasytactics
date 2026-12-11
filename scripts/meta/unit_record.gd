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
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	var target: UnitClassDef = GameData.classes.get(p_class_id)
	if target != null and target.base_class() != null:
		# A promoted class: grow the base class to the promotion level, promote, keep going.
		var r0 := create(target.promotes_from, p_name, mini(p_level, target.promotion_level()), rng)
		r0.promote(p_class_id, true)
		while r0.level < p_level and r0.level < r0.max_level():
			r0.level_up(rng)
		return r0
	var r := UnitRecord.new()
	r.uid = "u%d_%d" % [Time.get_unix_time_from_system(), randi() % 1000000]
	r.display_name = p_name
	r.class_id = p_class_id
	var c := r.cls()
	for k in UnitClassDef.STAT_KEYS:
		r.stats[k] = int(c.base_stats.get(k, 0)) if c else 0
	while r.level < p_level and r.level < r.max_level():
		r.level_up(rng)
	return r


func cls() -> UnitClassDef:
	return GameData.classes.get(class_id)


## The current class's own skill tree (for a promoted unit, the promoted class's tree).
func skill_tree() -> SkillTree:
	var c := cls()
	return c.skill_tree if c else null


## Every skill tree the unit has, base class first. Promoting keeps the old trees and
## everything learned in them, and adds the new class's tree.
func skill_trees() -> Array[SkillTree]:
	var out: Array[SkillTree] = []
	var c := cls()
	if c == null:
		return out
	for lc in c.lineage():
		if lc.skill_tree != null:
			out.append(lc.skill_tree)
	return out


## The tree that holds `node_id`, or null.
func tree_for(node_id: StringName) -> SkillTree:
	for tree in skill_trees():
		if tree.find(node_id) != null:
			return tree
	return null


func skill_bonuses() -> Dictionary:
	var out := {}
	for tree in skill_trees():
		var b := tree.stat_bonuses(unlocked)
		for k in b:
			out[k] = int(out.get(k, 0)) + int(b[k])
	return out


## Permanent stats plus skill tree bonuses (what the unit fights with).
func effective_stats() -> Dictionary:
	var out := stats.duplicate()
	var bonus := skill_bonuses()
	for k in bonus:
		if k in UnitClassDef.STAT_KEYS:
			out[k] = int(out.get(k, 0)) + int(bonus[k])
	return out


func move_bonus() -> int:
	return int(skill_bonuses().get("mov", 0))


## Abilities learned in the skill trees (class signature abilities are added by BattleUnit).
func abilities() -> Array[StringName]:
	var out: Array[StringName] = []
	for tree in skill_trees():
		for a in tree.abilities(unlocked):
			if not out.has(a):
				out.append(a)
	return out


func max_level() -> int:
	var c := cls()
	return c.level_cap() if c else int(GameData.rules.get("xp", {}).get("max_level", 20))


## XP needed to go from the current level to the next. Flat until per_level_step_from,
## then a little more each level (rules.json xp).
func xp_to_next() -> int:
	var x: Dictionary = GameData.rules.get("xp", {})
	var per_level := int(x.get("per_level", 100))
	return per_level + maxi(0, level - int(x.get("per_level_step_from", 9999))) * int(x.get("per_level_step", 0))


# --- Promotion ---------------------------------------------------------------

## Why this unit can't promote into `to`, or "" if it can.
func promote_block_reason(to: StringName) -> String:
	var c := cls()
	var t: UnitClassDef = GameData.classes.get(to)
	if c == null or t == null:
		return "Unknown class"
	if t.promotes_from != class_id:
		return "%s doesn't promote into %s" % [c.display_name, t.display_name]
	if level < t.promotion_level():
		return "Needs level %d" % t.promotion_level()
	return ""


## Change class to `to`: stats get the promotion bonus (within the new caps), growths and
## caps come from the new class from now on, and the unit gets the promotion skill points.
## Level, XP, kills and every learned skill are kept. `force` skips the level check
## (used to build promoted units directly).
func promote(to: StringName, force: bool = false) -> bool:
	var why := promote_block_reason(to)
	if why != "" and not (force and why.begins_with("Needs level")):
		return false
	class_id = to
	var c := cls()
	for k in UnitClassDef.STAT_KEYS:
		stats[k] = clampi(int(stats.get(k, 0)) + int(c.promotion_bonus.get(k, 0)), 0, c.cap(k))
	skill_points += int(GameData.rules.get("promotion", {}).get("skill_points", 0))
	return true


## Adds XP and returns one Dictionary of stat gains per level gained.
func add_xp(amount: int, rng: RandomNumberGenerator) -> Array[Dictionary]:
	var gains: Array[Dictionary] = []
	if level >= max_level() or amount <= 0:
		return gains
	xp += amount
	while xp >= xp_to_next() and level < max_level():
		xp -= xp_to_next()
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
